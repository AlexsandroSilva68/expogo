import 'package:flutter/material.dart';

import '../../core/design/expogo_dimensions.dart';
import '../../data/account/buyer_account.dart';
import '../../data/api/api_client.dart';

/// Conta do comprador: entrar, criar conta, confirmar o e-mail e sair.
///
/// Usa só o que o backend oferece (F6.1). O cadastro e a confirmação
/// dependem do envio de e-mail pelo servidor: sem provedor configurado, o
/// servidor responde 503 e a tela diz isso — o app nunca dá um e-mail como
/// verificado por conta própria.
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

class _AccountScreenState extends State<AccountScreen> {
  late _Mode _mode = widget.initialMode;
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _info;

  BuyerAccount get a => widget.account;

  @override
  void dispose() {
    for (final c in [_email, _password, _name, _code]) {
      c.dispose();
    }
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: a,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Minha conta')),
        body: ListView(
          padding: const EdgeInsets.all(ExpoGoSpacing.screen),
          children: a.signedIn ? _signedIn(context) : _form(context),
        ),
      ),
    );
  }

  List<Widget> _signedIn(BuildContext context) => [
        ListTile(
          leading: const Icon(Icons.verified_user_outlined),
          title: Text(a.name ?? 'Conta do ExpoGo'),
          subtitle: Text(a.email ?? ''),
        ),
        const Text('Com a conta, você pode curtir e comentar as novidades dos expositores. '
            'Os registros de rotas e visitas desta edição são enviados de forma anônima para '
            'os indicadores dos expositores; seus gastos nunca são enviados.'),
        const SizedBox(height: ExpoGoSpacing.lg),
        OutlinedButton(
          onPressed: _busy ? null : () => _run(a.signOut),
          child: const Text('Sair da conta'),
        ),
      ];

  List<Widget> _form(BuildContext context) {
    if (!a.available) {
      return const [
        Text('Este aplicativo não está ligado a um servidor: a conta não está disponível. '
            'Navegação, mapa, busca e Minha Feira funcionam sem conta.'),
      ];
    }
    return [
      SegmentedButton<_Mode>(
        segments: const [
          ButtonSegment(value: _Mode.signIn, label: Text('Entrar')),
          ButtonSegment(value: _Mode.register, label: Text('Criar conta')),
          ButtonSegment(value: _Mode.verify, label: Text('Confirmar')),
        ],
        selected: {_mode},
        onSelectionChanged: (s) => setState(() {
          _mode = s.first;
          _error = null;
          _info = null;
        }),
      ),
      const SizedBox(height: ExpoGoSpacing.lg),
      if (_mode == _Mode.register)
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Seu nome')),
      if (_mode != _Mode.verify || _code.text.isEmpty)
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(labelText: 'E-mail'),
        ),
      if (_mode != _Mode.verify)
        TextField(
          controller: _password,
          obscureText: true,
          decoration: InputDecoration(
            labelText: 'Senha',
            helperText: _mode == _Mode.register ? 'Mínimo de 12 caracteres.' : null,
          ),
        ),
      if (_mode == _Mode.verify)
        TextField(
          controller: _code,
          decoration: const InputDecoration(
              labelText: 'Código de confirmação',
              helperText: 'O código chega no e-mail enviado depois do cadastro.'),
        ),
      const SizedBox(height: ExpoGoSpacing.md),
      if (_error != null)
        Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if (_info != null) Text(_info!),
      const SizedBox(height: ExpoGoSpacing.md),
      FilledButton(
        onPressed: _busy
            ? null
            : switch (_mode) {
                _Mode.signIn => () {
                    final navigator = Navigator.of(context);
                    _run(() async {
                      await a.signIn(_email.text, _password.text);
                      await a.markWelcomeSeen();
                      if (widget.closeOnSignIn && mounted) navigator.pop();
                    });
                  },
                _Mode.register => () => _run(
                    () => a.register(name: _name.text, email: _email.text,
                        password: _password.text),
                    success: 'Cadastro recebido. Confirme o e-mail com o código enviado.',
                    next: _Mode.verify),
                _Mode.verify => () => _run(() => a.verifyEmail(_code.text),
                    success: 'E-mail confirmado. Agora é só entrar.', next: _Mode.signIn),
              },
        child: Text(switch (_mode) {
          _Mode.signIn => 'Entrar',
          _Mode.register => 'Criar conta',
          _Mode.verify => 'Confirmar e-mail',
        }),
      ),
      if (_mode == _Mode.verify)
        TextButton(
          onPressed: _busy || _email.text.trim().isEmpty
              ? null
              : () => _run(() => a.resendVerification(_email.text),
                  success: 'Se houver cadastro pendente, um novo código foi enviado.'),
          child: const Text('Enviar código'),
        ),
      const SizedBox(height: ExpoGoSpacing.lg),
      const Text('A conta é opcional: serve para curtir e comentar. O mapa, a busca, as rotas '
          'e o Minha Feira funcionam sem conta.'),
    ];
  }
}
