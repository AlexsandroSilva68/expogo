import 'package:flutter/material.dart';

import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/user/minha_feira_store.dart';
import '../../data/user/user_database_coordinator.dart';
import '../common/navy_header.dart';

/// Situação do Minha Feira, do ponto de vista do visitante.
enum MinhaFeiraStatus {
  /// Dados disponíveis.
  pronto,

  /// Abrindo ou preparando os dados. No fluxo v1, o painel fica até a
  /// preparação terminar ou falhar, sem prazo prometido ao visitante.
  preparando,

  /// Algo passageiro impediu a abertura (por exemplo, o aparelho ocupado).
  /// A próxima abertura do app tenta de novo; o visitante pode tentar já.
  falhaTemporaria,

  /// A preparação foi interrompida mais de uma vez, ou não deu certo da
  /// última vez: só continua com uma ação explícita do visitante.
  tentativaManual,

  /// Os dados estão guardados, mas o Minha Feira não pode ser aberto neste
  /// aparelho sem ajuda (estado não reconhecido). Sem botão.
  bloqueado,

  /// Fluxo atual (legado): a abertura falhou. Mantém o aviso de sempre.
  indisponivel;

  /// Classifica o store. Nunca altera nada.
  static MinhaFeiraStatus of(MinhaFeiraStore store) {
    if (store.isLoaded) return pronto;
    final error = store.error;
    if (error == null) return preparando;
    if (error is! UserDatabaseUnavailable) return indisponivel;
    final block = error.block;
    if (!block.manualRetryAllowed) return bloqueado;
    if (_manualCodes.contains(block.codigo)) return tentativaManual;
    return falhaTemporaria;
  }

  /// Bloqueios que pedem a confirmação do visitante (política de
  /// tentativas: interrupções seguidas ou falha determinística).
  static const Set<String> _manualCodes = {
    'interrupcoesRepetidas',
    'falhaEstrutural',
  };

  /// Se o conteúdo do Minha Feira deve dar lugar ao painel de situação.
  /// No fluxo atual, só num erro (como antes). No v1, também durante a
  /// preparação.
  static bool blocksContent(MinhaFeiraStore store) {
    final status = of(store);
    if (status == pronto) return false;
    if (status == preparando) return store.editionId != null;
    return true;
  }

  /// Para as subtelas (favoritos, visitas, gastos): só no fluxo v1. No
  /// fluxo atual elas continuam como sempre foram (a gravação avisa).
  static bool blocksSubscreen(MinhaFeiraStore store) =>
      store.editionId != null && blocksContent(store);
}

/// Painel do Minha Feira para quando os dados não estão disponíveis.
///
/// Mensagens simples, sem detalhe técnico. O botão "Tentar novamente" só
/// aparece quando o protocolo permite ([MinhaFeiraStore.canRetry]) e só
/// chama [MinhaFeiraStore.retry], que não ignora nenhuma verificação nem
/// apaga dados. O resto do app não depende deste painel.
class MinhaFeiraStatusView extends StatefulWidget {
  final MinhaFeiraStore store;

  const MinhaFeiraStatusView({super.key, required this.store});

  @override
  State<MinhaFeiraStatusView> createState() => _MinhaFeiraStatusViewState();
}

class _MinhaFeiraStatusViewState extends State<MinhaFeiraStatusView> {
  bool _retrying = false;

  Future<void> _retry() async {
    setState(() => _retrying = true);
    try {
      await widget.store.retry();
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final status = MinhaFeiraStatus.of(store);
    // Fluxo atual: exatamente o aviso de sempre.
    if (status == MinhaFeiraStatus.indisponivel) {
      return const StoreUnavailableNotice();
    }
    final theme = Theme.of(context);
    final (IconData icon, String title, String body) = switch (status) {
      MinhaFeiraStatus.pronto || MinhaFeiraStatus.preparando => (
        Icons.hourglass_top_rounded,
        'Preparando seus dados',
        'Estamos organizando seus favoritos, visitas e gastos. '
            'Mapa, rotas e expositores continuam funcionando enquanto isso.',
      ),
      MinhaFeiraStatus.falhaTemporaria => (
        Icons.cloud_off_rounded,
        'Não foi possível abrir agora',
        'Seus dados continuam guardados neste aparelho. '
            'Tente novamente em instantes.',
      ),
      MinhaFeiraStatus.tentativaManual => (
        Icons.replay_rounded,
        'Falta só uma confirmação',
        'A preparação dos seus dados não terminou. Eles continuam '
            'guardados neste aparelho. Toque em "Tentar novamente" para '
            'continuar.',
      ),
      MinhaFeiraStatus.bloqueado => (
        Icons.lock_outline_rounded,
        'Minha feira está indisponível neste aparelho',
        'Seus dados continuam guardados e nada foi apagado. Mapa, rotas e '
            'expositores continuam funcionando normalmente.',
      ),
      MinhaFeiraStatus.indisponivel => (
        Icons.info_outline_rounded,
        'Dados indisponíveis',
        'Seus dados pessoais ainda não estão disponíveis neste aparelho.',
      ),
    };
    final showButton = !_retrying && store.canRetry;
    return Center(
      child: Padding(
        key: Key('minha-feira-status-${status.name}'),
        padding: const EdgeInsets.all(ExpoGoSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (status == MinhaFeiraStatus.preparando || _retrying)
              const CircularProgressIndicator()
            else
              Icon(icon, size: 48, color: ExpoGoColors.primary),
            const SizedBox(height: ExpoGoSpacing.md),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: ExpoGoSpacing.sm),
            Text(body, textAlign: TextAlign.center),
            if (showButton) ...[
              const SizedBox(height: ExpoGoSpacing.lg),
              FilledButton.icon(
                key: const Key('minha-feira-tentar-novamente'),
                onPressed: _retry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Tentar novamente'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
