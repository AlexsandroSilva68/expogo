import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/sensors/native_orientation_source.dart';
import '../../data/sensors/pedometer_source.dart';
import '../../domain/navigation/navigation_instruction.dart';
import '../../domain/sensors/orientation_calibration.dart';
import '../../domain/sensors/step_session.dart';
import '../navigation/navigation_screen.dart';

/// Tela de calibração inicial explícita (RF11): o usuário aponta o aparelho
/// para uma direção de referência conhecida do grafo (ex.: o nó de origem
/// da rota) e confirma. A leitura do sensor naquele momento vira a
/// referência zero — nunca é calibrado automaticamente.
///
/// Também aproveita o momento da calibração para registrar a baseline do
/// pedômetro (Módulo 4, item 3), já que os dois acontecem juntos, uma única
/// vez, antes da navegação começar.
class CalibrationScreen extends StatefulWidget {
  final String referenceName;
  final List<NavigationInstruction> instructions;
  final List<double> expectedLegDistances;

  const CalibrationScreen({
    required this.referenceName,
    required this.instructions,
    required this.expectedLegDistances,
    super.key,
  });

  @override
  State<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState extends State<CalibrationScreen> {
  final NativeOrientationSource _orientationSource = NativeOrientationSource();
  final PedometerSource _pedometerSource = PedometerSource();
  final OrientationCalibration _orientationCalibration = OrientationCalibration();
  final StepSession _stepSession = StepSession();

  StreamSubscription<double>? _orientationSub;
  StreamSubscription<int>? _stepSub;

  double? _lastRawHeading;
  String? _orientationErrorMessage;

  int? _lastRawSteps;
  // Permissão concedida (independente de já ter chegado alguma leitura do
  // sensor) — é isso que decide se vale a pena passar o stream adiante para
  // a tela de navegação. Não usar "já recebi uma leitura" para essa decisão:
  // a primeira leitura do sensor de passos pode demorar mais que o tempo que
  // o usuário leva para tocar em "Calibrar", e isso não deveria desativar o
  // painel de diagnóstico pelo resto da sessão (bug encontrado na validação
  // manual — ver docs/log_desenvolvimento.md, Módulo 4).
  bool _stepsPermissionGranted = false;
  String? _stepsStatusMessage;

  @override
  void initState() {
    super.initState();
    _listenOrientation();
    _initPedometer();
  }

  void _listenOrientation() {
    _orientationSub = _orientationSource.headingDegrees.listen(
      (raw) => setState(() => _lastRawHeading = raw),
      onError: (Object error) {
        setState(() {
          _orientationErrorMessage =
              'Sensor de orientação indisponível neste aparelho.';
        });
      },
    );
  }

  Future<void> _initPedometer() async {
    final granted = await _pedometerSource.requestPermission();
    if (!mounted) return;
    if (!granted) {
      setState(() {
        _stepsStatusMessage = 'Permissão de contagem de passos negada.';
      });
      return;
    }

    // A permissão concedida já é suficiente para repassar o stream adiante
    // (ver comentário no campo _stepsPermissionGranted) — não espera a
    // primeira leitura chegar.
    setState(() => _stepsPermissionGranted = true);

    _stepSub = _pedometerSource.rawStepCountStream.listen(
      (raw) => setState(() => _lastRawSteps = raw),
      onError: (Object error) {
        setState(() {
          _stepsStatusMessage = 'Sensor de passos indisponível neste aparelho.';
          _stepsPermissionGranted = false;
        });
      },
    );
  }

  @override
  void dispose() {
    _orientationSub?.cancel();
    _stepSub?.cancel();
    super.dispose();
  }

  void _onCalibrate() {
    final rawHeading = _lastRawHeading;
    if (rawHeading != null) {
      _orientationCalibration.calibrate(rawHeading);
    }
    // Otimização: se já chegou alguma leitura de passos até agora, a
    // baseline começa exatamente no momento da calibração. Se não, a tela
    // de navegação registra a baseline sozinha assim que a primeira leitura
    // chegar (ver NavigationScreen._listenDiagnostics) — nunca fica
    // travada em "indisponível" só por a leitura ter demorado mais que o
    // toque no botão.
    final rawSteps = _lastRawSteps;
    if (rawSteps != null) {
      _stepSession.startSession(rawSteps);
    }
    _goToNavigation();
  }

  void _skipCalibration() => _goToNavigation();

  void _goToNavigation() {
    // Cancela antes de navegar: o EventChannel nativo só suporta um
    // assinante por vez, e a próxima tela abre a sua própria assinatura.
    _orientationSub?.cancel();
    _stepSub?.cancel();

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => NavigationScreen(
          instructions: widget.instructions,
          expectedLegDistances: widget.expectedLegDistances,
          orientationHeadingStream: _orientationSource.headingDegrees,
          orientationCalibration: _orientationCalibration,
          stepCountStream: _stepsPermissionGranted
              ? _pedometerSource.rawStepCountStream
              : null,
          stepSession: _stepSession,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canCalibrate = _lastRawHeading != null;

    return Scaffold(
      appBar: AppBar(title: const Text('ExpoGo — Calibração')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          // Column encolhe até a largura do filho mais largo por padrão
          // (crossAxisAlignment.center só centraliza DENTRO dessa largura
          // encolhida) — sem o Center envolvendo, o Padding ancora esse
          // bloco mais estreito à esquerda em vez de centralizá-lo na tela
          // (bug encontrado na validação manual — ver
          // docs/log_desenvolvimento.md, Módulo 4).
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.explore, size: 64),
                const SizedBox(height: 24),
                Text(
                  'Aponte o celular na direção de:',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  widget.referenceName,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 32),
                if (_orientationErrorMessage != null) ...[
                  Text(
                    _orientationErrorMessage!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                  const SizedBox(height: 16),
                ],
                if (_stepsStatusMessage != null) ...[
                  Text(
                    _stepsStatusMessage!,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                ],
                ElevatedButton(
                  onPressed: canCalibrate ? _onCalibrate : null,
                  child: const Text('Calibrar'),
                ),
                if (_orientationErrorMessage != null)
                  TextButton(
                    onPressed: _skipCalibration,
                    child: const Text('Continuar sem calibrar'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
