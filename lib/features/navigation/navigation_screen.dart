import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../../domain/confidence/checkpoint_tracker.dart';
import '../../domain/confidence/confidence_level.dart';
import '../../domain/navigation/navigation_instruction.dart';
import '../../domain/navigation/navigation_instruction_type.dart';
import '../../domain/sensors/heading_convention.dart';
import '../../domain/sensors/orientation_calibration.dart';
import '../../domain/sensors/step_session.dart';

/// Tela de navegação guiada: câmera em tela cheia como fundo, com um HUD 2D
/// (seta + texto) sobreposto indicando a instrução atual.
///
/// A partir do Módulo 5, o avanço entre instruções é conduzido pela
/// heurística de confiança (`CheckpointTracker`), consumindo continuamente
/// os sensores calibrados no Módulo 4. O botão "Próximo" continua
/// disponível como reforço manual (RF19) — nunca foi removido. A câmera
/// segue sendo usada apenas como fundo visual, sem nenhum processamento de
/// imagem.
class NavigationScreen extends StatefulWidget {
  final List<NavigationInstruction> instructions;
  final List<double> expectedLegDistances;
  final Stream<double> orientationHeadingStream;
  final OrientationCalibration orientationCalibration;
  final Stream<int>? stepCountStream;
  final StepSession stepSession;

  const NavigationScreen({
    required this.instructions,
    required this.expectedLegDistances,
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

  late final CheckpointTracker _tracker;

  StreamSubscription<double>? _headingSub;
  double? _lastRawHeadingDegrees;
  bool _orientationUnavailable = false;

  StreamSubscription<int>? _stepsSub;
  int? _lastRawSteps;
  bool _stepsUnavailable = false;

  bool _isApproachingNext = false;
  bool _showIntermediateConfirmation = false;
  bool _showLowConfidenceAlert = false;
  ConfidenceLevel? _lastConfidenceLevel;

  @override
  void initState() {
    super.initState();
    _tracker = CheckpointTracker(
      instructions: widget.instructions,
      expectedLegDistances: widget.expectedLegDistances,
    );
    _initCamera();
    _listenDiagnostics();
  }

  void _listenDiagnostics() {
    _headingSub = widget.orientationHeadingStream.listen(
      (raw) => setState(() {
        _lastRawHeadingDegrees = raw;
        _evaluateCheckpoint();
      }),
      onError: (Object error) => setState(() => _orientationUnavailable = true),
    );

    final stepStream = widget.stepCountStream;
    if (stepStream == null) {
      _stepsUnavailable = true;
    } else {
      _stepsSub = stepStream.listen(
        (raw) => setState(() {
          // Se a calibração não conseguiu registrar a baseline a tempo,
          // esta é a primeira leitura que este widget vê — registra a
          // baseline aqui em vez de ficar sem distância pelo resto da
          // sessão (mesma lógica do Módulo 4).
          if (!widget.stepSession.hasBaseline) {
            widget.stepSession.startSession(raw);
          }
          _lastRawSteps = raw;
          _evaluateCheckpoint();
        }),
        onError: (Object error) => setState(() => _stepsUnavailable = true),
      );
    }
  }

  /// Recalcula distância/ângulo de sessão a partir das leituras mais
  /// recentes e avalia a confiança do trecho atual. Chamado dentro de um
  /// `setState`, então pode mutar livremente os campos lidos no `build`.
  ///
  /// Nunca chama `OrientationCalibration.calibrate` — só o
  /// `CalibrationScreen` (Módulo 4) faz isso, em resposta a uma ação
  /// explícita do usuário (RN18).
  void _evaluateCheckpoint() {
    if (_orientationUnavailable || !widget.orientationCalibration.isCalibrated) {
      return;
    }
    final rawHeading = _lastRawHeadingDegrees;
    if (rawHeading == null) return;

    final relative = widget.orientationCalibration.relativeAngleDegrees(rawHeading);
    if (relative == null) return;
    final mathAngle = compassAngleToMathAngle(relative);
    final sessionDistance = _sessionDistanceMeters();

    if (!_tracker.hasLegBaseline) {
      _tracker.startLeg(
        sessionDistanceMeters: sessionDistance,
        mathAngleDegrees: mathAngle,
      );
      return;
    }

    if (!_tracker.hasNextLeg) return;

    final result = _tracker.tick(
      sessionDistanceMeters: sessionDistance,
      mathAngleDegrees: mathAngle,
    );
    _lastConfidenceLevel = result.evaluation?.level;
    _isApproachingNext = result.evaluation?.isApproachingExpectedDistance ?? false;

    if (result.autoAdvanced) {
      _showIntermediateConfirmation = false;
      _showLowConfidenceAlert = false;
      _isApproachingNext = false;
    }
    if (result.shouldShowIntermediateConfirmation) {
      _showIntermediateConfirmation = true;
    }
    if (result.shouldShowLowConfidenceAlert) {
      _showLowConfidenceAlert = true;
    }
  }

  double _sessionDistanceMeters() {
    if (_stepsUnavailable || _lastRawSteps == null) return 0;
    return widget.stepSession.estimatedDistanceMeters(_lastRawSteps!);
  }

  double _currentMathAngleDegrees() {
    final rawHeading = _lastRawHeadingDegrees;
    if (rawHeading == null) return 0;
    final relative = widget.orientationCalibration.relativeAngleDegrees(rawHeading);
    if (relative == null) return 0;
    return compassAngleToMathAngle(relative);
  }

  /// Avanço manual — usado tanto pelo botão "Próximo" (sempre disponível,
  /// RF19) quanto pela resposta "Sim" ao diálogo de confiança
  /// intermediária. Mesmo efeito de um avanço automático no estado da
  /// navegação; nunca mexe na calibração absoluta.
  void _advanceManually() {
    if (!_tracker.hasNextLeg) return;
    setState(() {
      _tracker.advance(
        reason: CheckpointAdvanceReason.manual,
        sessionDistanceMeters: _sessionDistanceMeters(),
        mathAngleDegrees: _currentMathAngleDegrees(),
      );
      _showIntermediateConfirmation = false;
      _showLowConfidenceAlert = false;
      _isApproachingNext = false;
    });
  }

  void _dismissIntermediateConfirmation() {
    setState(() {
      _tracker.dismissPrompt();
      _showIntermediateConfirmation = false;
    });
  }

  void _dismissLowConfidenceAlert() {
    setState(() {
      _tracker.dismissPrompt();
      _showLowConfidenceAlert = false;
    });
  }

  /// RF18/RF40 — atualização manual de localização: reaproveita a tela de
  /// origem/destino já existente (Módulo 1/2), voltando até ela para que o
  /// usuário escolha de onde está partindo agora e recalcule a rota.
  void _updateLocationManually() {
    Navigator.of(context).popUntil((route) => route.isFirst);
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
        final hasNext = _tracker.hasNextLeg;
        return Stack(
          fit: StackFit.expand,
          children: [
            _CameraBackground(controller: _controller!),
            _NavigationHud(
              instruction: _tracker.currentInstruction,
              hasNext: hasNext,
              onNext: _advanceManually,
              onFinish: () => Navigator.of(context).pop(),
              isApproaching: hasNext && _isApproachingNext,
              upcomingInstruction: hasNext ? _tracker.nextInstruction : null,
              autoAdvancedBadge:
                  _tracker.lastAdvanceReason == CheckpointAdvanceReason.automatic,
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
              confidenceLevel: _lastConfidenceLevel,
            ),
            if (_showIntermediateConfirmation && hasNext)
              _IntermediateConfirmationBanner(
                checkpointName: _tracker.nextInstruction.node.name,
                onYes: _advanceManually,
                onNotYet: _dismissIntermediateConfirmation,
              ),
            if (_showLowConfidenceAlert && hasNext)
              _LowConfidenceAlertBanner(
                onUpdateLocation: _updateLocationManually,
                onDismiss: _dismissLowConfidenceAlert,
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

/// Painel de diagnóstico simples (Módulo 4/5): ângulo relativo, distância
/// estimada e o nível de confiança da última avaliação. Serve só para
/// validar visualmente o comportamento dos sensores e da heurística — a
/// decisão em si é sempre tomada pelo `CheckpointTracker`, nunca por esta
/// tela olhando o painel.
class _SensorDiagnosticsPanel extends StatelessWidget {
  final double? relativeAngleDegrees;
  final bool orientationUnavailable;
  final double? estimatedDistanceMeters;
  final bool stepsUnavailable;
  final ConfidenceLevel? confidenceLevel;

  const _SensorDiagnosticsPanel({
    required this.relativeAngleDegrees,
    required this.orientationUnavailable,
    required this.estimatedDistanceMeters,
    required this.stepsUnavailable,
    required this.confidenceLevel,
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

    final confidenceText = switch (confidenceLevel) {
      null => '—',
      ConfidenceLevel.high => 'alta',
      ConfidenceLevel.intermediate => 'intermediária',
      ConfidenceLevel.low => 'baixa',
    };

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
            Text(
              'Confiança do trecho: $confidenceText',
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

/// Confiança intermediária (item 6/7 do Módulo 5): pergunta simples de
/// confirmação, sem repetir enquanto estiver pendente.
class _IntermediateConfirmationBanner extends StatelessWidget {
  final String checkpointName;
  final VoidCallback onYes;
  final VoidCallback onNotYet;

  const _IntermediateConfirmationBanner({
    required this.checkpointName,
    required this.onYes,
    required this.onNotYet,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.center,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 32),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Chegou a $checkpointName?',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: onNotYet,
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                  child: const Text('Ainda não'),
                ),
                const SizedBox(width: 12),
                ElevatedButton(onPressed: onYes, child: const Text('Sim')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Confiança baixa (item 6/7 do Módulo 5): alerta claro pedindo atualização
/// manual da localização — a rede de segurança final, sempre disponível
/// (RF18/RF19/RF40).
class _LowConfidenceAlertBanner extends StatelessWidget {
  final VoidCallback onUpdateLocation;
  final VoidCallback onDismiss;

  const _LowConfidenceAlertBanner({
    required this.onUpdateLocation,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.center,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 32),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.red.shade900.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.warning_amber_rounded, color: Colors.white, size: 32),
            const SizedBox(height: 8),
            const Text(
              'Não conseguimos confirmar sua posição na rota.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: onDismiss,
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                  child: const Text('Fechar'),
                ),
                const SizedBox(width: 12),
                ElevatedButton(
                  onPressed: onUpdateLocation,
                  child: const Text('Atualizar localização'),
                ),
              ],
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
  final bool isApproaching;
  final NavigationInstruction? upcomingInstruction;
  final bool autoAdvancedBadge;

  const _NavigationHud({
    required this.instruction,
    required this.hasNext,
    required this.onNext,
    required this.onFinish,
    required this.isApproaching,
    required this.upcomingInstruction,
    required this.autoAdvancedBadge,
  });

  static const _arrivedType = NavigationInstructionType.arrived;

  @override
  Widget build(BuildContext context) {
    final arrived = instruction.type == _arrivedType;
    final showUpcoming = isApproaching && upcomingInstruction != null;
    final displayType = showUpcoming ? upcomingInstruction!.type : instruction.type;
    final displayText = showUpcoming
        ? _upcomingInstructionText(upcomingInstruction!.type)
        : _instructionText(instruction.type);
    final displayNodeName =
        showUpcoming ? upcomingInstruction!.node.name : instruction.node.name;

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
            _InstructionArrow(type: displayType),
            const SizedBox(height: 12),
            Text(
              displayText,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              displayNodeName,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
            if (!showUpcoming && autoAdvancedBadge && !arrived) ...[
              const SizedBox(height: 4),
              const Text(
                '(avançou automaticamente)',
                style: TextStyle(color: Colors.greenAccent, fontSize: 12),
              ),
            ],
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

/// Variante "prepare-se para..." (RF41), mostrada quando a distância
/// percorrida no trecho já está perto da esperada, antes da instrução
/// definitiva ser confirmada.
String _upcomingInstructionText(NavigationInstructionType type) {
  return switch (type) {
    NavigationInstructionType.start => 'Prepare-se para iniciar',
    NavigationInstructionType.straight => 'Prepare-se: continue em frente',
    NavigationInstructionType.turnLeft => 'Prepare-se para virar à esquerda',
    NavigationInstructionType.turnRight => 'Prepare-se para virar à direita',
    NavigationInstructionType.arrived => 'Prepare-se: você está perto do destino',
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
