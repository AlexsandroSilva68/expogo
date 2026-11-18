import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/api_client.dart';

/// Onde o token da sessão do app fica guardado entre execuções.
abstract interface class TokenStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> delete();

  /// A tela de boas-vindas (entrar, criar conta ou continuar sem conta) já
  /// foi respondida neste aparelho.
  Future<bool> welcomeSeen();
  Future<void> markWelcomeSeen();
}

/// Armazenamento seguro do sistema (Android Keystore / iOS Keychain).
class SecureTokenStore implements TokenStore {
  const SecureTokenStore();

  static const _key = 'expogo_sessao_app';
  static const _welcomeKey = 'expogo_boas_vindas';
  static const _storage = FlutterSecureStorage();

  @override
  Future<bool> welcomeSeen() async => await _storage.read(key: _welcomeKey) == '1';

  @override
  Future<void> markWelcomeSeen() => _storage.write(key: _welcomeKey, value: '1');

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String token) => _storage.write(key: _key, value: token);

  @override
  Future<void> delete() => _storage.delete(key: _key);
}

/// Só para testes.
class MemoryTokenStore implements TokenStore {
  String? token;
  bool welcome = false;

  @override
  Future<bool> welcomeSeen() async => welcome;

  @override
  Future<void> markWelcomeSeen() async => welcome = true;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String value) async => token = value;

  @override
  Future<void> delete() async => token = null;
}

/// Vínculo da conta com um expositor (`GET /me/exhibitors`). Quem decide o
/// que a conta pode fazer é sempre o backend, a cada chamada; isto só
/// orienta a interface.
class ExhibitorLink {
  const ExhibitorLink({
    required this.spaceId,
    required this.exhibitorName,
    required this.edition,
    required this.role,
    required this.active,
    required this.permissions,
    this.expired = false,
  });

  final String spaceId;
  final String exhibitorName;
  final String edition;
  final String role;

  /// Empresa habilitada, vínculo ativo e acesso dentro da validade.
  final bool active;
  final Set<String> permissions;

  /// O prazo do acesso empresarial nesta edição terminou (o servidor
  /// recusa as operações de vendedor com `access_expired`).
  final bool expired;

  bool get canPublish =>
      permissions.contains('publicacoes.publicar') || permissions.contains('publicacoes.gerir');

  static ExhibitorLink? parse(Object? raw) {
    if (raw is! Map) return null;
    final space = raw['space_id'], name = raw['exhibitor_name'], edition = raw['edition'];
    if (space is! String || name is! String || edition is! String) return null;
    final perms = raw['permissions'];
    final expired = raw['access_expired'] == true;
    return ExhibitorLink(
      spaceId: space,
      exhibitorName: name,
      edition: edition,
      role: raw['role'] is String ? raw['role'] as String : '',
      active: raw['status'] == 'ativo' && raw['space_status'] == 'ativo' && !expired,
      permissions: {if (perms is List) ...perms.whereType<String>()},
      expired: expired,
    );
  }
}

/// A conta do comprador, pela identidade e sessão `mobile` que o backend
/// já tem (F6.1, `/api/v1/auth/...`). Nada é inventado no app:
///
/// - **Entrar**: `POST /auth/login` com uma conta de e-mail **verificado**
///   (o backend recusa a não verificada). A sessão vale 30 dias.
/// - **Criar conta**: `POST /auth/register`; a verificação chega por
///   e-mail e é confirmada com o código (`POST /auth/email/verify`). Sem
///   provedor de e-mail no servidor, o cadastro responde 503 e a tela diz
///   isso: o app nunca marca um e-mail como verificado.
/// - **Sair**: `POST /auth/logout` e o token apagado.
///
/// O token fica só no armazenamento seguro e em memória: nunca em log,
/// mensagem ou URL. Um 401 de qualquer chamada encerra a sessão local.
/// Ler o feed, navegar e usar o Minha Feira **não** exigem conta.
class BuyerAccount extends ChangeNotifier {
  BuyerAccount(this.api, {TokenStore? store}) : _store = store ?? const SecureTokenStore();

  final ApiClient? api;
  final TokenStore _store;

  String? _token;
  String? _name;
  String? _email;
  bool _restored = false;
  List<ExhibitorLink> _links = const [];
  List<String> _joined = const [];

  bool get available => api != null;

  /// Só para testes de tela: uma conta já logada, sem servidor.
  @visibleForTesting
  void debugSignIn({required String email, String name = 'Pessoa'}) {
    _token = 'token-de-teste';
    _email = email;
    _name = name;
    notifyListeners();
  }

  /// Empresas em que a conta acabou de virar vendedora (pré-cadastro do
  /// responsável, ligado pelo servidor ao confirmar o e-mail ou ao entrar).
  /// O app mostra o aviso uma vez; [dismissJoined] o retira.
  List<String> get joined => _joined;

  void _addJoined(Object? raw) {
    if (raw is! List) return;
    final names = raw.whereType<String>().where((n) => !_joined.contains(n));
    if (names.isEmpty) return;
    _joined = [..._joined, ...names];
  }

  void dismissJoined() {
    if (_joined.isEmpty) return;
    _joined = const [];
    notifyListeners();
  }

  /// O próprio vendedor sai da equipe da empresa [link] (o servidor revoga
  /// o vínculo; o responsável pode cadastrá-lo de novo).
  Future<void> leaveTeam(ExhibitorLink link) async {
    await _api.postJson(['me', 'exhibitors', link.spaceId, 'leave'], null, token: _token);
    _joined = [for (final n in _joined) if (n != link.exhibitorName) n];
    await refreshLinks();
    notifyListeners();
  }
  bool get signedIn => _token != null;
  String? get name => _name;
  String? get email => _email;
  bool get restored => _restored;

  /// O token, para quem chama a API em nome do comprador.
  String? get token => _token;

  /// Vínculos com expositores (vazio para o comprador).
  List<ExhibitorLink> get links => _links;

  /// Empresas da [editionId] em que a conta pode publicar (vendedor).
  List<ExhibitorLink> sellerLinks(String? editionId) => [
        for (final l in _links)
          if (l.active && l.canPublish && l.edition == editionId) l,
      ];

  /// Empresas de **outras** edições em que a conta pode publicar: para o
  /// Perfil explicar por que o "Publicar" não aparece nesta feira.
  List<ExhibitorLink> otherEditionSellerLinks(String? editionId) => [
        for (final l in _links)
          if (l.active && l.canPublish && l.edition != editionId) l,
      ];

  /// Empresas da [editionId] em que a conta publicava, mas o prazo do
  /// acesso terminou (para explicar por que o "Publicar" sumiu).
  List<ExhibitorLink> expiredSellerLinks(String? editionId) => [
        for (final l in _links)
          if (l.expired && l.canPublish && l.edition == editionId) l,
      ];

  /// A tela de boas-vindas deve aparecer: há servidor, ninguém entrou e
  /// ela ainda não foi respondida.
  Future<bool> shouldWelcome() async {
    if (!available || signedIn) return false;
    try {
      return !await _store.welcomeSeen();
    } on Object {
      return false;
    }
  }

  Future<void> markWelcomeSeen() async {
    try {
      await _store.markWelcomeSeen();
    } on Object {
      // sem armazenamento: a tela pode voltar a aparecer
    }
  }

  /// Retoma a sessão guardada, conferida no servidor (`GET /me`). Offline,
  /// mantém a sessão para tentar depois; 401, apaga.
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    final saved = await _readSafely();
    if (saved == null || api == null) {
      notifyListeners();
      return;
    }
    _token = saved;
    try {
      await _loadProfile();
    } on ApiException catch (e) {
      if (e.unauthorized || e.code == 'email_not_verified') await _clear();
    }
    notifyListeners();
  }

  Future<String?> _readSafely() async {
    try {
      return await _store.read();
    } on Object {
      return null; // armazenamento indisponível: sem sessão
    }
  }

  Future<void> _loadProfile() async {
    final me = await api!.getJson(const ['me'], token: _token);
    if (me is! Map || me['email_verified'] != true) {
      throw const ApiException('conta sem e-mail verificado', status: 403,
          code: 'email_not_verified');
    }
    _name = (me['public_name'] as String?) ?? me['name'] as String?;
    _email = me['email'] as String?;
    await refreshLinks();
  }

  /// Relê os vínculos com expositores. Uma falha que não seja de sessão
  /// mantém os anteriores (o backend confere tudo de novo ao publicar).
  Future<void> refreshLinks() async {
    if (_token == null || api == null) return;
    try {
      final json = await api!.getJson(const ['me', 'exhibitors'], token: _token);
      final list = json is Map ? json['exhibitors'] : null;
      if (json is Map) _addJoined(json['joined']);
      _links = [
        if (list is List)
          for (final raw in list) ?ExhibitorLink.parse(raw),
      ];
    } on ApiException catch (e) {
      if (e.unauthorized) rethrow;
    }
  }

  Future<void> signIn(String email, String password) async {
    final response = await _api.postJson(const ['auth', 'login'],
        {'email': email.trim(), 'password': password});
    final token = response is Map ? response['access_token'] : null;
    if (token is! String || token.isEmpty) {
      throw const ApiException('resposta de login inválida');
    }
    if (response is Map) _addJoined(response['seller_of']);
    _token = token;
    try {
      await _loadProfile();
    } on Object {
      _token = null;
      rethrow;
    }
    await _store.write(token);
    notifyListeners();
  }

  /// Cadastro. Devolve normalmente quando o servidor aceitou (202); a
  /// conta só entra depois da verificação do e-mail.
  Future<void> register({required String name, String? publicName,
      required String email, required String password}) async {
    await _api.postJson(const ['auth', 'register'], {
      'name': name.trim(),
      if (publicName != null && publicName.trim().isNotEmpty) 'public_name': publicName.trim(),
      'email': email.trim(),
      'password': password,
    });
  }

  Future<void> verifyEmail(String code) async {
    final response =
        await _api.postJson(const ['auth', 'email', 'verify'], {'token': code.trim()});
    if (response is Map) _addJoined(response['seller_of']);
  }

  Future<void> resendVerification(String email) =>
      _api.postJson(const ['auth', 'email', 'resend'], {'email': email.trim()});

  Future<void> signOut() async {
    final token = _token;
    if (token != null && api != null) {
      try {
        await api!.postJson(const ['auth', 'logout'], null, token: token);
      } on ApiException {
        // Offline ou sessão já encerrada: a local é apagada mesmo assim.
      }
    }
    await _clear();
    notifyListeners();
  }

  /// Chamado por quem recebeu 401 com o token desta conta.
  Future<void> sessionRejected() async {
    await _clear();
    notifyListeners();
  }

  Future<void> _clear() async {
    _token = null;
    _name = null;
    _email = null;
    _links = const [];
    _joined = const [];
    try {
      await _store.delete();
    } on Object {
      // nada a fazer
    }
  }

  ApiClient get _api {
    final a = api;
    if (a == null) {
      throw const ApiException('o app não está ligado a um servidor', unavailable: true);
    }
    return a;
  }
}
