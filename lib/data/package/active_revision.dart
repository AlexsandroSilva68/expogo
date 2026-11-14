import 'package:sqflite/sqflite.dart';

/// A revisão do pacote espacial **efetivamente ativa** no `expogo.db`
/// (ADR-F53-001, Fase 3, decisão D7).
///
/// Três estados que não se confundem:
///
/// - **pacote disponível:** o que a origem (`PackageSource`) oferece;
/// - **pacote validado:** o `SpatialPackage` aberto e conferido;
/// - **revisão ativa:** este registro, gravado em `base_metadata` na mesma
///   transação da importação. Só ele diz o que o banco derivado contém.
///
/// [packageHash] identifica o **pacote completo**: é o SHA-256 dos bytes do
/// manifesto conferido, que fixa o hash e o tamanho de cada CSV e da planta.
/// Não é o `dataset_fingerprint` (só os 6 CSVs), que continua decidindo a
/// reimportação: um pacote novo com os mesmos dados espaciais muda o
/// registro sem reimportar nada.
class ActiveRevision {
  const ActiveRevision({
    required this.editionId,
    required this.packageVersion,
    required this.packageHash,
    required this.planSha256,
  });

  final String editionId;
  final int packageVersion;
  final String packageHash;
  final String planSha256;

  static const String editionIdKey = 'edition_id';
  static const String packageVersionKey = 'package_version';
  static const String packageHashKey = 'package_hash';
  static const String planSha256Key = 'plan_sha256';

  static const List<String> keys = [
    editionIdKey,
    packageVersionKey,
    packageHashKey,
    planSha256Key,
  ];

  Map<String, String> toMetadata() => {
        editionIdKey: editionId,
        packageVersionKey: '$packageVersion',
        packageHashKey: packageHash,
        planSha256Key: planSha256,
      };

  @override
  bool operator ==(Object other) =>
      other is ActiveRevision &&
      other.editionId == editionId &&
      other.packageVersion == packageVersion &&
      other.packageHash == packageHash &&
      other.planSha256 == planSha256;

  @override
  int get hashCode => Object.hash(editionId, packageVersion, packageHash, planSha256);

  @override
  String toString() => 'ActiveRevision($editionId v$packageVersion, '
      'pacote ${packageHash.substring(0, 12)}…)';
}

/// Registro incompleto ou ilegível: o banco não diz qual revisão contém.
class ActiveRevisionCorrupt implements Exception {
  const ActiveRevisionCorrupt(this.message);

  final String message;

  @override
  String toString() => 'Registro da revisão ativa inválido: $message';
}

/// O pacote validado não pode ser ativado sobre a revisão registrada.
class ActiveRevisionConflict implements Exception {
  const ActiveRevisionConflict(this.message);

  final String message;

  @override
  String toString() => 'Revisão do pacote recusada: $message';
}

/// Leitura e gravação do registro em `base_metadata`. Sem mudança de esquema
/// (a tabela é chave/valor).
class ActiveRevisionStore {
  const ActiveRevisionStore();

  /// O registro, `null` se nenhuma chave existe (banco novo ou anterior à
  /// Fase 3). Chaves só em parte, ou valor inválido: [ActiveRevisionCorrupt].
  Future<ActiveRevision?> read(DatabaseExecutor db) async {
    final rows = await db.query(
      'base_metadata',
      where: 'chave IN (${List.filled(ActiveRevision.keys.length, '?').join(', ')})',
      whereArgs: ActiveRevision.keys,
    );
    final values = {for (final r in rows) r['chave'] as String: r['valor'] as String};
    if (values.isEmpty) return null;
    final missing = ActiveRevision.keys.where((k) => !values.containsKey(k)).toList();
    if (missing.isNotEmpty) {
      throw ActiveRevisionCorrupt('faltam ${missing.join(", ")}');
    }
    final version = int.tryParse(values[ActiveRevision.packageVersionKey]!);
    if (version == null || version < 1) {
      throw ActiveRevisionCorrupt(
          'package_version "${values[ActiveRevision.packageVersionKey]}"');
    }
    return ActiveRevision(
      editionId: values[ActiveRevision.editionIdKey]!,
      packageVersion: version,
      packageHash: values[ActiveRevision.packageHashKey]!,
      planSha256: values[ActiveRevision.planSha256Key]!,
    );
  }

  /// Grava o registro inteiro. Chamado **dentro** da transação da importação
  /// (ou numa transação própria, quando os dados espaciais não mudam).
  Future<void> write(DatabaseExecutor txn, ActiveRevision revision) async {
    for (final entry in revision.toMetadata().entries) {
      await txn.insert(
        'base_metadata',
        {'chave': entry.key, 'valor': entry.value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }
}

/// O que fazer com o pacote validado [candidate] diante do registro
/// [active].
enum RevisionDecision {
  /// Nenhuma revisão registrada (primeiro boot, ou banco da Fase 2):
  /// registrar.
  register,

  /// A mesma revisão já está ativa: nada a gravar.
  unchanged,

  /// Revisão posterior da mesma edição: registrar a nova.
  upgrade,

  /// Outra edição, escolhida pelo comprador (app do comprador): registrar
  /// a revisão dela no lugar da ativa. Os dados do visitante são por
  /// edição; os da edição anterior ficam guardados.
  switchEdition,
}

/// Decide a ativação, sem gravar nada. Recusa ([ActiveRevisionConflict]):
///
/// - a **mesma edição e versão** com outro conteúdo (o pacote ou a planta
///   diferem): uma revisão nunca representa dois conteúdos; conteúdo novo
///   exige `packageVersion` nova;
/// - uma versão **anterior** à ativa na mesma edição;
/// - outra edição, salvo quando [switchTo] é exatamente a edição do
///   pacote: a troca **explícita** escolhida pelo comprador, feita só no
///   boot seguro e só com o pacote completo e validado dela.
RevisionDecision decideActivation(ActiveRevision? active, ActiveRevision candidate,
    {String? switchTo}) {
  if (active == null) return RevisionDecision.register;
  if (active.editionId != candidate.editionId) {
    if (switchTo != null && switchTo == candidate.editionId) {
      return RevisionDecision.switchEdition;
    }
    throw ActiveRevisionConflict('edição ativa ${active.editionId}, pacote '
        '${candidate.editionId}: troca de edição não pedida');
  }
  if (candidate.packageVersion == active.packageVersion) {
    if (candidate == active) return RevisionDecision.unchanged;
    throw ActiveRevisionConflict('${candidate.editionId} versão '
        '${candidate.packageVersion} já está ativa com outro conteúdo '
        '(pacote ${active.packageHash.substring(0, 12)}…, recebido '
        '${candidate.packageHash.substring(0, 12)}…); conteúdo novo exige '
        'packageVersion nova');
  }
  if (candidate.packageVersion < active.packageVersion) {
    throw ActiveRevisionConflict('versão ${candidate.packageVersion} é anterior '
        'à ativa (${active.packageVersion}) em ${candidate.editionId}');
  }
  return RevisionDecision.upgrade;
}
