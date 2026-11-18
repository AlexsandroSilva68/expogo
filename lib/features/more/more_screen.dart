import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/app_constants.dart';
import '../../core/design/expogo_card.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../core/design/expogo_wordmark.dart';
import '../../data/account/buyer_account.dart';
import '../../data/api/api_client.dart';
import '../../data/sync/package_updater.dart';
import '../account/account_screen.dart';
import '../common/expogo_messages.dart';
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
          // Mesmo fundo do Perfil: os cartões das páginas se destacam.
          backgroundColor: ExpoGoColors.background,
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
            if (controller != null) _AccountCard(controller: controller!),
            if (store != null || controller?.activeRevision != null) ...[
              const ExpoGoSectionTitle('Aplicativo'),
              _Group(
                children: [
                  if (store != null)
                    ListenableBuilder(
                      listenable: store,
                      builder: (context, _) => SwitchListTile(
                        key: const Key('mais-orientacao-voz'),
                        secondary: const _ItemIcon(Icons.volume_up_rounded),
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
                  if (controller?.activeRevision != null) ...[
                    _Item(
                      icon: Icons.event_rounded,
                      title: 'Edição da feira',
                      subtitle: controller!.activeEditionName,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => EditionScreen(controller: controller!))),
                    ),
                    _FairData(controller: controller!),
                  ],
                ],
              ),
            ],
            const ExpoGoSectionTitle('Ajuda e informações'),
            _Group(
              children: [
                _Item(
                  icon: Icons.help_outline_rounded,
                  title: 'Como funciona',
                  onTap: () =>
                      _open(context, 'Como funciona', const _HowItWorks()),
                ),
                _Item(
                  icon: Icons.accessibility_new_rounded,
                  title: 'Acessibilidade',
                  onTap: () => _open(
                    context,
                    'Acessibilidade',
                    const _Accessibility(),
                  ),
                ),
                _Item(
                  icon: Icons.info_outline_rounded,
                  title: 'Sobre o ExpoGo',
                  onTap: () =>
                      _open(context, 'Sobre o ExpoGo', const _About()),
                ),
              ],
            ),
            const SizedBox(height: ExpoGoSpacing.xl),
            Center(
              child: Column(
                children: [
                  const ExpoGoWordmark(fontSize: 20),
                  const SizedBox(height: ExpoGoSpacing.xs),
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
        const wide = Size.fromHeight(48);
        if (!account.signedIn) {
          return ExpoGoCard(
            key: const Key('perfil-conta'),
            padding: const EdgeInsets.all(ExpoGoSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const CircleAvatar(
                    radius: 26,
                    backgroundColor: ExpoGoColors.primarySoft,
                    child: Icon(Icons.person_outline_rounded,
                        size: 28, color: ExpoGoColors.primary),
                  ),
                  const SizedBox(width: ExpoGoSpacing.md),
                  Expanded(
                    child: Text('Você está usando sem conta',
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                ]),
                const SizedBox(height: ExpoGoSpacing.md),
                Text(account.available
                    ? 'Entre para curtir e comentar as novidades. Expositores entram com a '
                        'conta do convite e publicam pelo app.'
                    : 'Este aplicativo não está ligado a um servidor: a conta não está '
                        'disponível. Mapa, rotas e Minha Feira funcionam sem conta.'),
                if (account.available) ...[
                  const SizedBox(height: ExpoGoSpacing.lg),
                  FilledButton(
                    key: const Key('perfil-entrar'),
                    style: FilledButton.styleFrom(minimumSize: wide),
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
        final seller = sellers.isNotEmpty;
        return ExpoGoCard(
          key: const Key('perfil-conta'),
          padding: const EdgeInsets.all(ExpoGoSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: ExpoGoColors.navy,
                  child: Text(name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(),
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w800, fontSize: 20)),
                ),
                const SizedBox(width: ExpoGoSpacing.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
                    if (account.email != null)
                      Text(account.email!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall),
                  ]),
                ),
              ]),
              const SizedBox(height: ExpoGoSpacing.md),
              Container(
                key: const Key('perfil-papel'),
                padding: const EdgeInsets.symmetric(
                    horizontal: ExpoGoSpacing.md, vertical: ExpoGoSpacing.xs + 2),
                decoration: BoxDecoration(
                  color: seller ? ExpoGoColors.primarySoft : ExpoGoColors.background,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: ExpoGoColors.border),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(seller ? Icons.storefront_rounded : Icons.shopping_bag_outlined,
                      size: 16,
                      color: seller ? ExpoGoColors.primary : ExpoGoColors.textSecondary),
                  const SizedBox(width: ExpoGoSpacing.xs),
                  Flexible(
                    child: Text(
                      seller
                          ? 'Vendedor · ${sellers.map((l) => l.exhibitorName).join(', ')}'
                          : 'Comprador',
                      style: theme.textTheme.labelMedium,
                    ),
                  ),
                ]),
              ),
              for (final company in account.joined)
                Padding(
                  key: Key('perfil-novo-vendedor-$company'),
                  padding: const EdgeInsets.only(top: ExpoGoSpacing.md),
                  child: _NewSellerNotice(account: account, company: company),
                ),
              if (!seller && expired.isEmpty && account.otherEditionSellerLinks(controller.activeEditionId).isNotEmpty)
                Padding(
                  key: const Key('perfil-vendedor-outra-edicao'),
                  padding: const EdgeInsets.only(top: ExpoGoSpacing.md),
                  child: ExpoGoInlineMessage(
                    tone: MessageTone.info,
                    text: 'Esta conta é vendedora de '
                        '${account.otherEditionSellerLinks(controller.activeEditionId).map((l) => '${l.exhibitorName} (edição ${l.edition})').join(', ')}, '
                        'mas o app está na feira ${controller.activeEditionId ?? 'atual'}. '
                        'Para publicar aqui, o acesso precisa ser liberado nesta feira.',
                  ),
                ),
              if (!seller && expired.isNotEmpty)
                Padding(
                  key: const Key('perfil-acesso-expirado'),
                  padding: const EdgeInsets.only(top: ExpoGoSpacing.md),
                  child: ExpoGoInlineMessage(
                    tone: MessageTone.warning,
                    text: 'O acesso de vendedor (${expired.map((l) => l.exhibitorName).join(', ')}) '
                        'terminou nesta edição. Fale com a organização do evento para prorrogar.',
                  ),
                ),
              const SizedBox(height: ExpoGoSpacing.lg),
              if (seller) ...[
                FilledButton.icon(
                  key: const Key('perfil-publicacoes'),
                  style: FilledButton.styleFrom(minimumSize: wide),
                  onPressed: () => openSellerPublications(context, controller),
                  icon: const Icon(Icons.campaign_rounded),
                  label: const Text('Minhas publicações'),
                ),
                const SizedBox(height: ExpoGoSpacing.sm),
              ],
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: wide),
                onPressed: () => _openAccount(context),
                icon: const Icon(Icons.manage_accounts_outlined),
                label: const Text('Minha conta'),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Aviso de uma vez: a empresa cadastrou o e-mail desta conta como
/// vendedor, e o servidor ligou a conta ao confirmar o e-mail (ou ao
/// entrar). Dá para continuar ou sair da equipe.
class _NewSellerNotice extends StatelessWidget {
  final BuyerAccount account;
  final String company;

  const _NewSellerNotice({required this.account, required this.company});

  Future<void> _leave(BuildContext context) async {
    ExhibitorLink? link;
    for (final l in account.links) {
      if (l.exhibitorName == company) link = l;
    }
    if (link == null) return account.dismissJoined();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sair da equipe?'),
        content: Text('Você deixa de ser vendedor(a) de $company e não poderá mais '
            'publicar por ela. Para voltar, a empresa precisa cadastrar você de novo.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sair')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await account.leaveTeam(link);
      messenger.showSnackBar(SnackBar(content: Text('Você saiu da equipe de $company.')));
    } on ApiException {
      messenger.showSnackBar(
          const SnackBar(content: Text('Não foi possível sair agora. Tente novamente.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ExpoGoInlineMessage(
        tone: MessageTone.success,
        text: 'Você agora é vendedor(a) de $company. Já pode publicar no feed da feira.',
      ),
      const SizedBox(height: ExpoGoSpacing.xs),
      Wrap(spacing: ExpoGoSpacing.sm, children: [
        TextButton(
          key: const Key('novo-vendedor-ok'),
          onPressed: account.dismissJoined,
          child: const Text('Entendi'),
        ),
        TextButton(
          key: const Key('novo-vendedor-sair'),
          onPressed: () => _leave(context),
          child: const Text('Sair da equipe'),
        ),
      ]),
    ]);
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
        leading: const _ItemIcon(Icons.sync_rounded),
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
  final String? subtitle;
  final VoidCallback onTap;

  const _Item({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: _ItemIcon(icon),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        color: ExpoGoColors.textSecondary,
      ),
      onTap: onTap,
    );
  }
}

/// Ícone dos itens do Perfil num quadrado suave, como nos atalhos da Home.
class _ItemIcon extends StatelessWidget {
  final IconData icon;

  const _ItemIcon(this.icon);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: ExpoGoColors.primarySoft,
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
      ),
      child: Icon(icon, color: ExpoGoColors.primary, size: 22),
    );
  }
}

/// Grupo de itens num cartão, separados por linhas finas.
class _Group extends StatelessWidget {
  final List<Widget> children;

  const _Group({required this.children});

  @override
  Widget build(BuildContext context) {
    return ExpoGoCard(
      padding: const EdgeInsets.symmetric(vertical: ExpoGoSpacing.xs),
      // Material próprio: o efeito de toque dos itens aparece sobre o
      // cartão.
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 72),
              children[i],
            ],
          ],
        ),
      ),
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
                _ItemIcon(icon),
                const SizedBox(width: ExpoGoSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleMedium),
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

/// "Sobre o ExpoGo": cartão de destaque com a marca, os três diferenciais
/// do projeto, o estudo de caso e a origem acadêmica. Só afirmações
/// verdadeiras sobre o app (sem números do evento, `CLAUDE.md` §1).
class _About extends StatelessWidget {
  const _About();

  static const List<(IconData, String, String)> _pillars = [
    (
      Icons.gps_off_rounded,
      'Sem GPS, QR Code ou beacon',
      'Você confirma cada ponto do caminho com "Cheguei aqui". O app nunca '
          'finge saber a sua posição exata.',
    ),
    (
      Icons.phone_android_rounded,
      'A rota é calculada no celular',
      'Com os dados da feira no aparelho, a navegação continua mesmo sem '
          'internet.',
    ),
    (
      Icons.map_outlined,
      'Sobre a planta real da feira',
      'Ruas, avenidas e estandes da planta oficial, com rotas que preferem '
          'menos curvas e instruções por etapa.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExpoGoCard(
          color: ExpoGoColors.navy,
          showBorder: false,
          padding: const EdgeInsets.all(ExpoGoSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const ExpoGoWordmark(fontSize: 30, onDark: true),
              const SizedBox(height: ExpoGoSpacing.xs),
              Text(
                AppConstants.tagline,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: ExpoGoColors.primarySoft,
                ),
              ),
              const SizedBox(height: ExpoGoSpacing.lg),
              Text(
                'Navegação por etapas para feiras de grande porte: do ponto '
                'onde você está até o expositor que você procura.',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: Colors.white,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        const ExpoGoSectionTitle('Como o ExpoGo funciona'),
        ExpoGoCard(
          child: Column(
            children: [
              for (final (i, (icon, title, text)) in _pillars.indexed) ...[
                if (i > 0) const Divider(height: ExpoGoSpacing.xl),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ItemIcon(icon),
                    const SizedBox(width: ExpoGoSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: theme.textTheme.titleSmall),
                          const SizedBox(height: 2),
                          Text(text, style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const ExpoGoSectionTitle('Estudo de caso'),
        ExpoGoCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _ItemIcon(Icons.storefront_outlined),
              const SizedBox(width: ExpoGoSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('ABCasa Fair', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      'Feira de negócios com centenas de expositores em '
                      'pavilhões extensos, onde achar um estande pelo mapa '
                      'impresso toma tempo da visita.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: ExpoGoSpacing.xl),
        const Center(child: ExpoGoWordmark(fontSize: 18, showSymbol: false)),
        const SizedBox(height: ExpoGoSpacing.xs),
        Text(
          'Trabalho de Conclusão de Curso\nSistemas de Informação · UNIP',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: ExpoGoColors.textSecondary,
          ),
        ),
      ],
    );
  }
}
