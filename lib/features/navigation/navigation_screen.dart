import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../../domain/navigation/navigation_instruction.dart';
import '../../domain/navigation/navigation_instruction_type.dart';
import '../../domain/sensors/orientation_calibration.dart';
import '../../domain/sensors/step_session.dart';

/// Tela de navegação guiada: câmera em tela cheia como fundo, com um HUD 2D
/// (seta + texto) sobreposto indicando a instrução atual.
///
/// O avanço entre instruções continua manual, por botão "Próximo" — não há
/// avanço automático por confiança/checkpoint ainda (isso é Módulo 5). A
/// câmera é usada apenas como fundo visual, sem nenhum processamento de
/// imagem.
///
/// A partir do Módulo 4, a tela também recebe os fluxos de sensores já
/// calibrados (ver `lib/features/calibration/calibration_screen.dart`) e
/// exibe um painel de diagnóstico simples (ângulo relativo + distância
/// estimada) — só para validar visualmente que os sensores respondem
/// corretamente. Isso não antecipa nem substitui a heurística de confiança
/// do Módulo 5.
class NavigationScreen extends StatefulWidget {
  final List<NavigationInstruction> instructions;
  final Stream<double> orientationHeadingStream;
  final OrientationCalibration orientationCalibration;
  final Stream<int>? stepCountStream;
  final StepSession stepSession;

  const NavigationScreen({
    required this.instructions,
    required this.orientationHeadingStream,
    required this.orientationCalibration,
    required this.stepCountStream,
    required this.stepSession,
    super.key,
  });

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

enum _CameraState { loading, ready, error }

class _NavigationScreenState extends State<NavigationScreen> {
  CameraController? _controller;
  _CameraState _cameraState = _CameraState.loading;
  String? _cameraErrorMessage;

  int _currentIndex = 0;

  StreamSubscription<double>? _headingSub;
  double? _lastRawHeadingDegrees;
  bool _orientationUnavailable = false;

  StreamSubscription<int>? _stepsSub;
  int? _lastRawSteps;
  bool _stepsUnavailable = false;

  @override
  void initState() {
    super.initState();
    _initCamera();
    _listenDiagnostics();
  }

  void _listenDiagnostics() {
    _headingSub = widget.orientationHeadingStream.listen(
      (raw) => setState(() => _lastRawHeadingDegrees = raw),
      onError: (Object error) => setState(() => _orientationUnavailable = true),
    );

    final stepStream = widget.stepCountStream;
    if (stepStream == null) {
      _stepsUnavailable = true;
    } else {
      _stepsSub = stepStream.listen(
        (raw) {
          // Se a calibração não conseguiu registrar a baseline a tempo
          // (a primeira leitura do sensor pode demorar mais que o toque em
          // "Calibrar"), esta é a primeira leitura que este widget vê —
          // registra a baseline aqui em vez de ficar sem distância pelo
          // resto da sessão.
          if (!widget.stepSession.hasBaseline) {
            widget.stepSession.startSession(raw);
          }
          setState(() => _lastRawSteps = raw);
        },
        onError: (Object error) => setState(() => _stepsUnavailable = true),
      );
    }
  }

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        _failCamera('Nenhuma câmera disponível neste dispositivo.');
        return;
      }

      final camera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        camera,
        ResolutionPreset.medium,
        enableAudio: false,
      );

      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _controller = controller;
        _cameraState = _CameraState.ready;
      });
    } on CameraException catch (e) {
      _failCamera(_messageForCameraException(e));
    } catch (e) {
      _failCamera('Não foi possível iniciar a câmera: $e');
    }
  }

  void _failCamera(String message) {
    if (!mounted) return;
    setState(() {
      _cameraState = _CameraState.error;
      _cameraErrorMessage = message;
    });
  }

  String _messageForCameraException(CameraException e) {
    switch (e.code) {
      case 'CameraAccessDenied':
      case 'CameraAccessDeniedWithoutPrompt':
      case 'CameraAccessRestricted':
        return 'Permissão de câmera negada. Conceda acesso à câmera nas '
            'configurações do aparelho para usar a navegação guiada.';
      default:
        return 'Não foi possível iniciar a câmera (${e.code}).';
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    _headingSub?.cancel();
    _stepsSub?.cancel();
    super.dispose();
  }

  NavigationInstruction get _currentInstruction =>
      widget.instructions[_currentIndex];

  bool get _hasNextInstruction =>
      _currentIndex < widget.instructions.length - 1;

  void _advance() {
    if (!_hasNextInstruction) return;
    setState(() => _currentIndex++);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: const Text('ExpoGo — Navegação')),
      body: SafeArea(child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    switch (_cameraState) {
      case _CameraState.loading:
        return const Center(
          child: CircularProgressIndicator(color: Colors.white),
        );
      case _CameraState.error:
        return _CameraErrorView(message: _cameraErrorMessage!);
      case _CameraState.ready:
        return Stack(
          fit: StackFit.expand,
          children: [
            _CameraBackground(controller: _controller!),
            _NavigationHud(
              instruction: _currentInstruction,
              hasNext: _hasNextInstruction,
              onNext: _advance,
              onFinish: () => Navigator.of(context).pop(),
            ),
            _SensorDiagnosticsPanel(
              relativeAngleDegrees: _orientationUnavailable
                  ? null
                  : _lastRawHeadingDegrees == null
                      ? null
                      : widget.orientationCalibration.relativeAngleDegrees(
                          _lastRawHeadingDegrees!,
                        ),
              orientationUnavailable: _orientationUnavailable,
              estimatedDistanceMeters: _stepsUnavailable || _lastRawSteps == null
                  ? null
                  : widget.stepSession.estimatedDistanceMeters(_lastRawSteps!),
              stepsUnavailable: _stepsUnavailable,
            ),
          ],
        );
    }
  }
}

class _CameraErrorView extends StatelessWidget {
  final String message;

  const _CameraErrorView({required this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.videocam_off, color: Colors.white70, size: 48),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Voltar'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Preenche a tela com o preview da câmera, preservando a proporção
/// original (sem distorcer a imagem).
class _CameraBackground extends StatelessWidget {
  final CameraController controller;

  const _CameraBackground({required this.controller});

  @override
  Widget build(BuildContext context) {
    final previewSize = controller.value.previewSize;
    if (previewSize == null) {
      return const ColoredBox(color: Colors.black);
    }

    return ColoredBox(
      color: Colors.black,
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: previewSize.height,
          height: previewSize.width,
          child: CameraPreview(controller),
        ),
      ),
    );
  }
}

/// Painel de diagnóstico simples (Módulo 4, item 5): mostra em tempo real o
/// ângulo relativo desde a última calibração e a distância estimada por
/// passos. Serve só para validar visualmente que os sensores respondem —
/// não é a heurística de confiança do Módulo 5.
class _SensorDiagnosticsPanel extends StatelessWidget {
  final double? relativeAngleDegrees;
  final bool orientationUnavailable;
  final double? estimatedDistanceMeters;
  final bool stepsUnavailable;

  const _SensorDiagnosticsPanel({
    required this.relativeAngleDegrees,
    required this.orientationUnavailable,
    required this.estimatedDistanceMeters,
    required this.stepsUnavailable,
  });

  @override
  Widget build(BuildContext context) {
    final angleText = orientationUnavailable
        ? 'indisponível'
        : relativeAngleDegrees == null
            ? 'calibrando…'
            : '${relativeAngleDegrees!.toStringAsFixed(0)}°';

    final distanceText = stepsUnavailable
        ? 'indisponível'
        : estimatedDistanceMeters == null
            ? '—'
            : '${estimatedDistanceMeters!.toStringAsFixed(1)} m';

    return Positioned(
      top: 12,
      left: 12,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Diagnóstico de sensores',
              style: TextStyle(color: Colors.white70, fontSize: 11),
            ),
            Text(
              'Ângulo relativo: $angleText',
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
            Text(
              'Distância estimada: $distanceText',
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavigationHud extends StatelessWidget {
  final NavigationInstruction instruction;
  final bool hasNext;
  final VoidCallback onNext;
  final VoidCallback onFinish;

  const _NavigationHud({
    required this.instruction,
    required this.hasNext,
    required this.onNext,
    required this.onFinish,
  });

  static const _arrivedType = NavigationInstructionType.arrived;

  @override
  Widget build(BuildContext context) {
    final arrived = instruction.type == _arrivedType;

    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _InstructionArrow(type: instruction.type),
            const SizedBox(height: 12),
            Text(
              _instructionText(instruction.type),
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              instruction.node.name,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
            const SizedBox(height: 16),
            if (arrived)
              ElevatedButton(
                onPressed: onFinish,
                child: const Text('Encerrar navegação'),
              )
            else
              ElevatedButton(
                onPressed: hasNext ? onNext : null,
                child: const Text('Próximo'),
              ),
          ],
        ),
      ),
    );
  }
}

/// Deriva o texto exibido ao usuário a partir do tipo de instrução. Esta
/// tradução vive só na camada de apresentação — a lógica de domínio
/// (`NavigationInstructionDeriver`) nunca decide texto (ver
/// docs/prompts/03_camera_hud.md, item 3).
String _instructionText(NavigationInstructionType type) {
  return switch (type) {
    NavigationInstructionType.start => 'Siga em frente para iniciar',
    NavigationInstructionType.straight => 'Siga em frente',
    NavigationInstructionType.turnLeft => 'Vire à esquerda',
    NavigationInstructionType.turnRight => 'Vire à direita',
    NavigationInstructionType.arrived => 'Você chegou ao destino',
  };
}

class _InstructionArrow extends StatelessWidget {
  final NavigationInstructionType type;

  const _InstructionArrow({required this.type});

  @override
  Widget build(BuildContext context) {
    if (type == NavigationInstructionType.arrived) {
      return const Icon(Icons.flag, color: Colors.greenAccent, size: 56);
    }

    return Transform.rotate(
      angle: _rotationRadians(type),
      child: const Icon(
        Icons.arrow_upward,
        color: Colors.white,
        size: 56,
      ),
    );
  }

  double _rotationRadians(NavigationInstructionType type) {
    return switch (type) {
      NavigationInstructionType.turnLeft => -math.pi / 2,
      NavigationInstructionType.turnRight => math.pi / 2,
      NavigationInstructionType.start ||
      NavigationInstructionType.straight ||
      NavigationInstructionType.arrived =>
        0,
    };
  }
}
