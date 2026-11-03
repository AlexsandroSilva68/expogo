import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Controle **neste processo** de quem está usando o banco do visitante.
///
/// - **Conexões de uso:** o coordenador registra a conexão que entrega ao
///   store; enquanto ela estiver aberta, nenhuma recuperação começa.
/// - **Recuperação em andamento:** uma trava por caminho impede duas
///   recuperações simultâneas.
///
/// Não enxerga outros processos. No Android, a pasta de bancos é privada do
/// app (sandbox), e o app tem um único processo; a conferência de hashes
/// estáveis na recuperação cobre o resto.
class UserDatabaseExclusivity {
  const UserDatabaseExclusivity._();

  static final Map<String, List<Database>> _connections = {};
  static final Set<String> _recovering = {};

  static String _key(String path) => p.normalize(p.absolute(path));

  /// Registra uma conexão de uso entregue a um consumidor.
  static void registerConnection(String path, Database db) {
    final list = _connections.putIfAbsent(_key(path), () => []);
    list.removeWhere((d) => !d.isOpen);
    list.add(db);
  }

  /// Há conexão de uso registrada e ainda aberta para [path].
  static bool hasOpenConnection(String path) {
    final list = _connections[_key(path)];
    if (list == null) return false;
    list.removeWhere((d) => !d.isOpen);
    return list.isNotEmpty;
  }

  /// Tenta reservar [path] para uma recuperação. `false` se já houver outra.
  static bool tryBeginRecovery(String path) => _recovering.add(_key(path));

  static void endRecovery(String path) => _recovering.remove(_key(path));
}
