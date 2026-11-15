import 'package:flutter/material.dart';

import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/account/buyer_account.dart';
import '../../data/api/api_client.dart';
import '../common/expogo_messages.dart';

/// Conta do comprador: entrar, criar conta, confirmar o e-mail e sair.
///
/// Usa só o que o backend oferece (F6.1). O cadastro e a confirmação
/// dependem do envio de e-mail pelo servidor: sem provedor configurado, o
/// servidor responde 503 e a tela diz isso — o app nunca dá um e-mail como
/// verificado por conta própria.
///
/// As validações locais (e-mail com "@", senha preenchida, mínimo de 12
/// caracteres no cadastro, código preenchido) só evitam viagens inúteis ao
/// servidor: as regras continuam sendo as dele.
class AccountScreen extends StatefulWidget {
  const AccountScreen({
    super.key,
    required this.account,
    this.initialMode = AccountMode.signIn,
    this.closeOnSignIn = false,
  });

  final BuyerAccount account;
  final AccountMode initialMode;

  /// Fecha a tela ao entrar (boas-vindas).
  final bool closeOnSignIn;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

/// Entrar, criar conta ou confirmar o e-mail.
enum AccountMode { signIn, register, verify }

typedef _Mode = AccountMode;

/// Tamanho mínimo da senha no cadastro (o mesmo exigido pelo servidor).
const int _minPassword = 12;

class _AccountScreenState extends State<AccountScreen> {
  late _Mode _mode = widget.initialMode;
  /// Um formulário por modo: trocar de modo começa sem os avisos de
  /// validação do anterior, mantendo o que foi digitado.
  final _forms = {for (final m in _Mode.values) m: GlobalKey<FormState>()};
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _code = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _busy = false;
  bool _showPassword = false;
  String? _error;
  String? _info;

  BuyerAccount get a => widget.account;

  @override
  void initState() {
    super.initState();
    // "Enviar código" depende do e-mail preenchido.
    _email.addListener(_onEmailChanged);
  }

  void _onEmailChanged() {
    if (_mode == _Mode.verify && mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final c in [_email, _password, _name, _code]) {
      c.dispose();
    }
    _passwordFocus.dispose();
    super.dispose();
  }

  String _message(ApiException e) {
    if (e.code == 'mail_failed') return e.message;
    if (e.code == 'email_not_verified') {
      return 'Seu e-mail ainda não foi confirmado. Toque em "Enviar código", veja o e-mail '
          'e cole o código aqui.';
    }
    if (e.unavailable && e.status == 503) {
      return 'O servidor ainda não envia e-mails, então o cadastro e a confirmação estão '
          'indisponíveis. Quem já tem conta confirmada pode entrar.';
    }
    if (e.unavailable) return 'Sem conexão com o servidor. Tente de novo com internet.';
    return e.message;
  }

  Future<void> _run(Future<void> Function() action, {String? success, _Mode? next}) async {
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await action();
      if (!mounted) return;
      setState(() {
        _info = success;
        if (next != null) _mode = next;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = _message(e);
          // Conta ainda não confirmada (ex.: expositor que aceitou o convite
          // pelo portal): leva à confirmação, com o e-mail preenchido.
          if (e.code == 'email_not_verified') _mode = _Mode.verify;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _switchMode(_Mode mode) {
    if (_busy) return;
    setState(() {
      _mode = mode;
      _error = null;
      _info = null;
    });
  }

  /// Envia o formulário do modo atual, depois de validar os campos.
  void _submit() {
    if (_busy) return;
    if (!(_forms[_mode]!.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    switch (_mode) {
      case _Mode.signIn:
        final navigator = Navigator.of(context);
        _run(() async {
          await a.signIn(_email.text, _password.text);
          await a.markWelcomeSeen();
          if (widget.closeOnSignIn && mounted) navigator.pop();
        });
      case _Mode.register:
        _run(
            () => a.register(name: _name.text, email: _email.text,
                password: _password.text),
            success: 'Cadastro recebido. Confirme o e-mail com o código enviado.',
            next: _Mode.verify);
      case _Mode.verify:
        _run(() => a.verifyEmail(_code.text),
            success: 'E-mail confirmado. Agora é só entrar.', next: _Mode.signIn);
    }
  }

  void _resend() {
    if (_busy || _email.text.trim().isEmpty) return;
    _run(() => a.resendVerification(_email.text),
        success: 'Se houver cadastro pendente, um novo código foi enviado.');
  }

  String? _validateEmail(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Informe o seu e-mail.';
    if (!t.contains('@') || t.startsWith('@') || t.endsWith('@')) {
      return 'Confira o e-mail: ele precisa ter "@".';
    }
    return null;
  }

  String? _validatePassword(String? v) {
    if ((v ?? '').isEmpty) return 'Informe a senha.';
    if (_mode == _Mode.register && v!.length < _minPassword) {
      return 'A senha precisa ter pelo menos $_minPassword caracteres.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: a,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Minha conta')),
        body: SafeArea(
          top: false,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(ExpoGoSpacing.screen, ExpoGoSpacing.xl,
                ExpoGoSpacing.screen, ExpoGoSpacing.xxl),
            children: a.signedIn ? _signedIn(context) : _signedOut(context),
          ),
        ),
      ),
    );
  }

  List<Widget> _signedIn(BuildContext context) {
    final theme = Theme.of(context);
    final name = (a.name ?? '').trim();
    final initial = name.isEmpty ? null : name[0].toUpperCase();
    return [
      Center(
        child: CircleAvatar(
          radius: 40,
          backgroundColor: ExpoGoColors.primarySoft,
          child: initial == null
              ? const Icon(Icons.person_rounded, size: 40, color: ExpoGoColors.primary)
              : Text(initial,
                  style: theme.textTheme.headlineSmall
                      ?.copyWith(color: ExpoGoColors.primaryDark, fontSize: 32)),
        ),
      ),
      const SizedBox(height: ExpoGoSpacing.md),
      Text(name.isEmpty ? 'Conta do ExpoGo' : name,
          textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
      if (a.email != null) ...[
        const SizedBox(height: ExpoGoSpacing.xs),
        Text(a.email!, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
      ],
      const SizedBox(height: ExpoGoSpacing.sm),
      const Center(child: _VerifiedBadge()),
      const SizedBox(height: ExpoGoSpacing.xl),
      const ExpoGoInlineMessage(
        text: 'Com a conta, você pode curtir e comentar as novidades dos expositores. '
            'Os registros de rotas e visitas desta edição são enviados de forma anônima para '
            'os indicadores dos expositores; seus gastos nunca são enviados.',
      ),
      if (_error != null) ...[
        const SizedBox(height: ExpoGoSpacing.md),
        ExpoGoInlineMessage(text: _error!, tone: MessageTone.error),
      ],
      const SizedBox(height: ExpoGoSpacing.xl),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: ExpoGoColors.error,
          minimumSize: const Size.fromHeight(ExpoGoTouch.minHeight),
        ),
        onPressed: _busy ? null : () => _run(a.signOut),
        icon: const Icon(Icons.logout_rounded),
        label: const Text('Sair da conta'),
      ),
    ];
  }

  List<Widget> _signedOut(BuildContext context) {
    final theme = Theme.of(context);
    if (!a.available) {
      return const [
        ExpoGoEmptyState(
          icon: Icons.cloud_off_rounded,
          title: 'Conta indisponível',
          message: 'Este aplicativo não está ligado a um servidor: a conta não está '
              'disponível. Navegação, mapa, busca e Minha Feira funcionam sem conta.',
        ),
      ];
    }
    final (title, subtitle) = switch (_mode) {
      _Mode.signIn => ('Entrar na sua conta', 'Use o e-mail e a senha cadastrados.'),
      _Mode.register => (
          'Criar conta',
          'Depois do cadastro, enviamos um código para confirmar o seu e-mail.'
        ),
      _Mode.verify => (
          'Confirmar e-mail',
          'Cole o código que chegou no e-mail enviado depois do cadastro.'
        ),
    };
    return [
      Semantics(
        header: true,
        child: Text(title, style: theme.textTheme.headlineSmall),
      ),
      const SizedBox(height: ExpoGoSpacing.xs),
      Text(subtitle, style: theme.textTheme.bodyMedium),
      const SizedBox(height: ExpoGoSpacing.xl),
      AutofillGroup(
        child: Form(
          key: _forms[_mode],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _fields(),
          ),
        ),
      ),
      if (_error != null) ...[
        const SizedBox(height: ExpoGoSpacing.lg),
        ExpoGoInlineMessage(text: _error!, tone: MessageTone.error),
      ],
      if (_info != null) ...[
        const SizedBox(height: ExpoGoSpacing.lg),
        ExpoGoInlineMessage(text: _info!, tone: MessageTone.success),
      ],
      const SizedBox(height: ExpoGoSpacing.xl),
      FilledButton(
        key: const Key('conta-enviar'),
        style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(ExpoGoTouch.minHeight)),
        onPressed: _busy ? null : _submit,
        child: _busy
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                    strokeWidth: 2.4, color: ExpoGoColors.textSecondary),
              )
            : Text(switch (_mode) {
                _Mode.signIn => 'Entrar',
                _Mode.register => 'Criar conta',
                _Mode.verify => 'Confirmar e-mail',
              }),
      ),
      if (_mode == _Mode.verify) ...[
        const SizedBox(height: ExpoGoSpacing.sm),
        TextButton(
          onPressed: _busy || _email.text.trim().isEmpty ? null : _resend,
          child: const Text('Enviar código'),
        ),
      ],
      const SizedBox(height: ExpoGoSpacing.lg),
      // Uma tela por vez; os outros caminhos ficam como links simples.
      ...switch (_mode) {
        _Mode.signIn => [
            _ModeLink(
                key: const Key('conta-ir-criar'),
                question: 'Não tem conta?',
                action: 'Criar conta',
                onTap: () => _switchMode(_Mode.register)),
            _ModeLink(
                key: const Key('conta-ir-confirmar'),
                question: 'Recebeu um código por e-mail?',
                action: 'Confirmar e-mail',
                onTap: () => _switchMode(_Mode.verify)),
          ],
        _Mode.register => [
            _ModeLink(
                key: const Key('conta-ir-entrar'),
                question: 'Já tem conta?',
                action: 'Entrar',
                onTap: () => _switchMode(_Mode.signIn)),
          ],
        _Mode.verify => [
            _ModeLink(
                key: const Key('conta-ir-entrar'),
                question: 'Já confirmou?',
                action: 'Entrar',
                onTap: () => _switchMode(_Mode.signIn)),
          ],
      },
    ];
  }

  List<Widget> _fields() {
    const gap = SizedBox(height: ExpoGoSpacing.md);
    return [
      if (_mode == _Mode.register) ...[
        TextFormField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.name],
          decoration: const InputDecoration(
            labelText: 'Seu nome',
            prefixIcon: Icon(Icons.person_outline_rounded),
          ),
          validator: (v) => (v ?? '').trim().isEmpty ? 'Informe o seu nome.' : null,
        ),
        gap,
      ],
      TextFormField(
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        autocorrect: false,
        textInputAction:
            _mode == _Mode.verify ? TextInputAction.done : TextInputAction.next,
        autofillHints: const [AutofillHints.email],
        decoration: InputDecoration(
          labelText: 'E-mail',
          prefixIcon: const Icon(Icons.mail_outline_rounded),
          helperText: _mode == _Mode.verify ? 'Usado para reenviar o código.' : null,
        ),
        validator: _mode == _Mode.verify ? null : _validateEmail,
        onFieldSubmitted: (_) {
          if (_mode != _Mode.verify) _passwordFocus.requestFocus();
        },
      ),
      if (_mode != _Mode.verify) ...[
        gap,
        TextFormField(
          controller: _password,
          focusNode: _passwordFocus,
          obscureText: !_showPassword,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          autofillHints: [
            _mode == _Mode.register ? AutofillHints.newPassword : AutofillHints.password
          ],
          decoration: InputDecoration(
            labelText: 'Senha',
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            helperText: _mode == _Mode.register
                ? 'Mínimo de $_minPassword caracteres.'
                : null,
            suffixIcon: IconButton(
              tooltip: _showPassword ? 'Ocultar senha' : 'Mostrar senha',
              icon: Icon(_showPassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined),
              onPressed: () => setState(() => _showPassword = !_showPassword),
            ),
          ),
          validator: _validatePassword,
          onFieldSubmitted: (_) => _submit(),
        ),
      ],
      if (_mode == _Mode.verify) ...[
        gap,
        TextFormField(
          controller: _code,
          autocorrect: false,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.oneTimeCode],
          decoration: const InputDecoration(
            labelText: 'Código de confirmação',
            prefixIcon: Icon(Icons.pin_outlined),
            helperText: 'O código chega no e-mail enviado depois do cadastro.',
          ),
          validator: (v) =>
              (v ?? '').trim().isEmpty ? 'Cole o código recebido por e-mail.' : null,
          onFieldSubmitted: (_) => _submit(),
        ),
      ],
    ];
  }
}

/// "Não tem conta? **Criar conta**": troca de modo por um link discreto.
class _ModeLink extends StatelessWidget {
  const _ModeLink({
    super.key,
    required this.question,
    required this.action,
    required this.onTap,
  });

  final String question;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // A linha inteira é o alvo de toque (pergunta + ação).
    return Semantics(
      button: true,
      label: '$question $action',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: '$question '),
                TextSpan(
                  text: action,
                  style: const TextStyle(
                      color: ExpoGoColors.primary, fontWeight: FontWeight.w700),
                ),
              ]),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ),
      ),
    );
  }
}

/// Selo "Conta confirmada": só aparece com a sessão aberta, e o servidor
/// só abre sessão para e-mail confirmado.
class _VerifiedBadge extends StatelessWidget {
  const _VerifiedBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: ExpoGoSpacing.md, vertical: ExpoGoSpacing.xs),
      decoration: BoxDecoration(
        color: ExpoGoColors.successSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.verified_rounded, size: 16, color: ExpoGoColors.success),
          const SizedBox(width: ExpoGoSpacing.xs),
          Text('Conta confirmada',
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: ExpoGoColors.success)),
        ],
      ),
    );
  }
}
