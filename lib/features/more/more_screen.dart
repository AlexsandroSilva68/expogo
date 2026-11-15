import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/app_constants.dart';
import '../../core/design/expogo_card.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../core/design/expogo_wordmark.dart';
import '../../data/sync/package_updater.dart';
import '../account/account_screen.dart';
import '../common/store_feedback.dart';
import '../seller/seller_screens.dart';
import 'edition_screen.dart';
import '../shell/app_shell.dart';

/// Perfil — aberto pelo ícone no canto superior direito das abas (não é
/// aba): a conta (comprador ou vendedor), as configurações do app
/// (orientação por voz, edição da feira) e as informações (como funciona,
/// acessibilidade, dados da feira e sobre o ExpoGo). Favoritos, visitas e
/// gastos ficam em "Minha feira". Nenhum item sem conteúdo real.
class ProfileScreen extends StatelessWidget {
  /// Conta, edição e dados da feira (Fase 8). Sem ele, só as informações.
  final NavigationSessionController? controller;

  const ProfileScreen({super.key, this.controller});

  void _open(BuildContext context, String title, Widget body) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: ListView(
            padding: const EdgeInsets.all(ExpoGoSpacing.screen),
            children: [body],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final store = ExpoGoAppScope.storeOf(context);
    return Scaffold(
      backgroundColor: ExpoGoColors.background,
      appBar: AppBar(title: const Text('Perfil')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(ExpoGoSpacing.screen),
          children: [
            if (controller != null) ...[
              _AccountCard(controller: controller!),
              const SizedBox(height: ExpoGoSpacing.lg),
            ],
            ExpoGoCard(
              child: Row(
                children: [
                  const Icon(
                    Icons.near_me_outlined,
                    color: ExpoGoColors.primary,
                    size: 32,
                  ),
                  const SizedBox(width: ExpoGoSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const ExpoGoWordmark(fontSize: 24, showSymbol: false),
                        Text(
                          'Navegação indoor para feiras e eventos.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: ExpoGoSpacing.lg),
            ExpoGoCard(
              padding: EdgeInsets.zero,
              // Material próprio: o efeito de toque dos itens aparece sobre o
              // cartão.
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [
                    _Item(
                      icon: Icons.help_outline_rounded,
                      title: 'Como funciona',
                      onTap: () =>
                          _open(context, 'Como funciona', const _HowItWorks()),
                    ),
                    const Divider(height: 1),
                    _Item(
                      icon: Icons.accessibility_new_rounded,
                      title: 'Acessibilidade',
                      onTap: () => _open(
                        context,
                        'Acessibilidade',
                        const _Accessibility(),
                      ),
                    ),
                    const Divider(height: 1),
                    if (store != null)
                      ListenableBuilder(
                        listenable: store,
                        builder: (context, _) => SwitchListTile(
                          key: const Key('mais-orientacao-voz'),
                          secondary: const Icon(
                            Icons.volume_up_rounded,
                            color: ExpoGoColors.primary,
                          ),
                          title: const Text('Orientação por voz'),
                          subtitle: const Text(
                            'Ler as instruções em voz alta ao navegar',
                          ),
                          value: store.voiceGuidance,
                          onChanged: store.isLoaded
                              ? (on) => saveWithFeedback(
                                  context,
                                  () => store.setVoiceGuidance(on),
                                )
                              : null,
                        ),
                      ),
                    if (store != null) const Divider(height: 1),
                    if (controller?.activeRevision != null) ...[
                      _Item(
                        icon: Icons.event_rounded,
                        title: 'Edição da feira',
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => EditionScreen(controller: controller!))),
                      ),
                      const Divider(height: 1),
                      _FairData(controller: controller!),
                      const Divider(height: 1),
                    ],
                    _Item(
                      icon: Icons.info_outline_rounded,
                      title: 'Sobre o ExpoGo',
                      onTap: () =>
                          _open(context, 'Sobre o ExpoGo', const _About()),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A conta no topo do Perfil: comprador ou vendedor, com as ações de cada
/// um. Quem decide as permissões é o backend; isto só mostra o que ele
/// informou nos vínculos da conta.
class _AccountCard extends StatelessWidget {
  final NavigationSessionController controller;

  const _AccountCard({required this.controller});

  void _openAccount(BuildContext context) => Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => AccountScreen(account: controller.account)));

  @override
  Widget build(BuildContext context) {
    final account = controller.account;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: account,
      builder: (context, _) {
        if (!account.signedIn) {
          return ExpoGoCard(
            key: const Key('perfil-conta'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Icon(Icons.account_circle_outlined, size: 40, color: ExpoGoColors.primary),
                  const SizedBox(width: ExpoGoSpacing.md),
                  Expanded(
                    child: Text('Você está usando sem conta',
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                ]),
                const SizedBox(height: ExpoGoSpacing.sm),
                Text(account.available
                    ? 'Entre para curtir e comentar as novidades. Expositores entram com a '
                        'conta do convite e publicam pelo app.'
                    : 'Este aplicativo não está ligado a um servidor: a conta não está '
                        'disponível. Mapa, rotas e Minha Feira funcionam sem conta.'),
                if (account.available) ...[
                  const SizedBox(height: ExpoGoSpacing.md),
                  FilledButton(
                    key: const Key('perfil-entrar'),
                    onPressed: () => _openAccount(context),
                    child: const Text('Entrar ou criar conta'),
                  ),
                ],
              ],
            ),
          );
        }
        final sellers = account.sellerLinks(controller.activeEditionId);
        final expired = account.expiredSellerLinks(controller.activeEditionId);
        final name = account.name ?? account.email ?? 'Conta do ExpoGo';
        return ExpoGoCard(
          key: const Key('perfil-conta'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: ExpoGoColors.navy,
                  child: Text(name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: ExpoGoSpacing.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
                    if (account.email != null)
                      Text(account.email!, style: theme.textTheme.bodySmall),
                  ]),
                ),
              ]),
              const SizedBox(height: ExpoGoSpacing.sm),
              Chip(
                key: const Key('perfil-papel'),
                avatar: Icon(sellers.isEmpty ? Icons.shopping_bag_outlined : Icons.storefront_rounded,
                    size: 18),
                label: Text(sellers.isEmpty
                    ? 'Comprador'
                    : 'Vendedor · ${sellers.map((l) => l.exhibitorName).join(', ')}'),
              ),
              if (sellers.isEmpty && expired.isNotEmpty)
                Padding(
                  key: const Key('perfil-acesso-expirado'),
                  padding: const EdgeInsets.only(top: ExpoGoSpacing.xs),
                  child: Text(
                    'O acesso de vendedor (${expired.map((l) => l.exhibitorName).join(', ')}) '
                    'terminou nesta edição. Fale com a organização do evento para prorrogar.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              if (sellers.isNotEmpty) ...[
                const SizedBox(height: ExpoGoSpacing.sm),
                FilledButton.icon(
                  key: const Key('perfil-publicacoes'),
                  onPressed: () => openSellerPublications(context, controller),
                  icon: const Icon(Icons.campaign_rounded),
                  label: const Text('Minhas publicações'),
                ),
              ],
              const SizedBox(height: ExpoGoSpacing.xs),
              OutlinedButton(
                onPressed: () => _openAccount(context),
                child: const Text('Minha conta'),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Dados da feira: a revisão em uso e, discretamente, o estado da
/// atualização (Fase 8). Nunca abre diálogo: a navegação segue normalmente
/// em qualquer estado.
class _FairData extends StatelessWidget {
  final NavigationSessionController controller;

  const _FairData({required this.controller});

  static String? _status(PackageUpdateState? state) => switch (state) {
        PackageUpdateState.checking => 'Verificando atualização…',
        PackageUpdateState.preparing => 'Atualização disponível: preparando…',
        PackageUpdateState.prepared =>
          'Atualização pronta: será aplicada na próxima abertura',
        PackageUpdateState.applied => 'Atualização aplicada',
        PackageUpdateState.upToDate => 'Dados atualizados',
        PackageUpdateState.unavailable =>
          'Sem conexão com o servidor: usando os dados atuais',
        PackageUpdateState.failed =>
          'Não foi possível atualizar: usando os dados atuais',
        PackageUpdateState.idle || null => null,
      };

  @override
  Widget build(BuildContext context) {
    final updater = controller.packageUpdater;
    Widget tile() {
      final revision = controller.activeRevision!;
      final status = _status(updater?.state);
      return ListTile(
        key: const Key('mais-dados-da-feira'),
        leading: const Icon(Icons.sync_rounded, color: ExpoGoColors.primary),
        title: const Text('Dados da feira'),
        subtitle: Text([
          'Revisão ${revision.packageVersion}',
          ?status,
        ].join(' · ')),
      );
    }

    return updater == null
        ? tile()
        : ListenableBuilder(listenable: updater, builder: (context, _) => tile());
  }
}

class _Item extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  const _Item({required this.icon, required this.title, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: ExpoGoColors.primary),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }
}

class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  static const List<(IconData, String, String)> _steps = [
    (
      Icons.search_rounded,
      'Diga para onde quer ir',
      'Busque um expositor, uma rua ou avenida, ou um ponto de interesse.',
    ),
    (
      Icons.place_outlined,
      'Diga de onde vai começar',
      'Um estande e o lado em que você está, um cruzamento ou um ponto de '
          'interesse.',
    ),
    (
      Icons.map_outlined,
      'Veja a rota na planta',
      'A rota recomendada aparece na planta real da feira, com as '
          'instruções por etapa.',
    ),
    (
      Icons.check_circle_outline_rounded,
      'Siga por etapas',
      'Uma instrução por vez. Ao chegar a cada ponto indicado, toque em '
          '"Cheguei aqui". O ExpoGo não usa GPS: o marcador azul mostra o '
          'último ponto que você confirmou.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        for (final (icon, title, text) in _steps)
          Padding(
            padding: const EdgeInsets.only(bottom: ExpoGoSpacing.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: ExpoGoColors.primary),
                const SizedBox(width: ExpoGoSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleSmall),
                      const SizedBox(height: 2),
                      Text(text, style: theme.textTheme.bodyMedium),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Accessibility extends StatelessWidget {
  const _Accessibility();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('O que o ExpoGo oferece hoje', style: theme.textTheme.titleMedium),
        const SizedBox(height: ExpoGoSpacing.sm),
        Text(
          '• Leitura em voz alta das instruções durante a navegação.\n'
          '• Botões e listas com descrição para leitores de tela (TalkBack).\n'
          '• Textos que acompanham o tamanho de fonte do aparelho.\n'
          '• Vibração ao confirmar um ponto do caminho.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: ExpoGoSpacing.lg),
        Text('Limites', style: theme.textTheme.titleMedium),
        const SizedBox(height: ExpoGoSpacing.sm),
        Text(
          'O ExpoGo é um protótipo de apoio à orientação. Ele não detecta '
          'sua posição: a navegação avança quando você confirma cada ponto. '
          'Ele não substitui bengala, cão-guia ou a ajuda de outra pessoa, e '
          'ainda não oferece navegação autônoma completa para pessoas cegas.',
          style: theme.textTheme.bodyMedium,
        ),
      ],
    );
  }
}

class _About extends StatelessWidget {
  const _About();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ExpoGoWordmark(fontSize: 28),
        const SizedBox(height: ExpoGoSpacing.xs),
        Text(AppConstants.tagline, style: theme.textTheme.bodySmall),
        const SizedBox(height: ExpoGoSpacing.lg),
        Text(
          'Navegação indoor por etapas para feiras de grande porte, com estudo '
          'de caso na ABCasa Fair. A rota é calculada no próprio aparelho, '
          'sobre a planta da feira, sem GPS, QR Codes ou beacons.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: ExpoGoSpacing.md),
        Text(
          'Trabalho de Conclusão de Curso — Sistemas de Informação (UNIP).',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}
