import 'dart:io';
import 'dart:typed_data';

import 'package:expogo/app/navigation_session_controller.dart';
import 'package:expogo/app/navigation_session_status.dart';
import 'package:expogo/core/app_constants.dart';
import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/package/package_manifest.dart';
import 'package:expogo/data/package/package_source.dart';
import 'package:expogo/data/package/spatial_package.dart';
import 'package:expogo/domain/map/map_frame.dart';
import 'package:expogo/domain/spatial/spatial_coordinate_transform.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// ADR-F53-001, Fase 2: leitura espacial pelo pacote. A origem embutida
/// entrega os mesmos bytes de antes (dados, fingerprint e quadro iguais), e
/// a abertura do pacote reprova cada desvio de integridade antes de gravar
/// qualquer coisa. Só leitura: nenhum arquivo do projeto é alterado.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  const planPath = 'assets/map/planta_abcasa_2026.png';
  final temPlanta = File(planPath).existsSync();
  final semPlanta = temPlanta ? null : 'planta local ausente (fora do git)';

  Map<String, Uint8List> discFiles() => {
        kManifestPath: File(kManifestPath).readAsBytesSync(),
        for (final path in kPackageCsvPaths) path: File(path).readAsBytesSync(),
        if (temPlanta) planPath: File(planPath).readAsBytesSync(),
      };

  Future<SpatialPackage> open(PackageSource source, {int? app, int? schema}) =>
      SpatialPackage.open(
        source,
        appVersionCode: app ?? AppConstants.versionCode,
        supportedSchema: schema ?? AppDatabase.schemaVersion,
      );

  Matcher rejects(String fragment) => throwsA(isA<SpatialPackageException>().having(
        (e) => e.problems.join('\n'),
        'problemas',
        contains(fragment),
      ));

  group('pacote embutido (BundledPackageSource)', () {
    test('abre e confere o manifesto, os 6 CSVs e a planta do APK', () async {
      final package = await open(const BundledPackageSource());
      expect(package.manifest.editionId, 'abcasa-2026');
      expect(package.manifest.packageVersion, 1);
      expect(package.hasPlan, isTrue);
      expect(package.standSideUnverifiedNodeIds, {
        'P|PA0668', 'P|PA0029', 'P|PA0309', 'P|PA0391', 'P|PA0790',
      });
    });

    test('a planta é entregue pela origem, no caminho do manifesto', () async {
      final package = await open(const BundledPackageSource());
      final image = package.planImage as AssetImage;
      expect(image.assetName, package.manifest.planta.arquivo);
    }, skip: semPlanta);

    test('bytes embutidos = bytes do disco (mesmos arquivos do pacote)', () async {
      const source = BundledPackageSource();
      for (final entry in discFiles().entries) {
        expect(await source.read(entry.key), entry.value, reason: entry.key);
      }
      expect(await source.read('assets/base_espacial/nao_existe.csv'), isNull);
    });
  });

  group('integridade na abertura', () {
    test('pacote íntegro abre', () async {
      expect((await open(_MemorySource(discFiles()))).manifest.arquivos, hasLength(6));
    });

    test('manifesto ausente ou inválido', () async {
      await expectLater(open(_MemorySource(discFiles()..remove(kManifestPath))),
          rejects('manifesto ausente'));
      await expectLater(
          open(_MemorySource(discFiles()..[kManifestPath] = Uint8List.fromList('{}'.codeUnits))),
          rejects('falta a chave'));
    });

    test('CSV ausente', () async {
      await expectLater(
          open(_MemorySource(discFiles()..remove(BaseEspacialLoader.poisAssetPath))),
          rejects('arquivo ausente: ${BaseEspacialLoader.poisAssetPath}'));
    });

    test('CSV adulterado (mesmo tamanho) ou com tamanho diferente', () async {
      final files = discFiles();
      final nos = Uint8List.fromList(files[BaseEspacialLoader.nodesAssetPath]!);
      nos[nos.length - 4] = nos[nos.length - 4] == 0x31 ? 0x32 : 0x31;
      await expectLater(
          open(_MemorySource(files..[BaseEspacialLoader.nodesAssetPath] = nos)),
          rejects('nos.csv: SHA-256'));
      final maior = discFiles();
      maior[BaseEspacialLoader.edgesAssetPath] =
          Uint8List.fromList([...maior[BaseEspacialLoader.edgesAssetPath]!, 0x0A]);
      await expectLater(open(_MemorySource(maior)), rejects('arestas.csv:'));
    });

    test('planta obrigatória ausente: o pacote não abre', () async {
      await expectLater(open(_MemorySource(discFiles()..remove(planPath))),
          rejects('planta ausente'));
    });

    test('controlador: planta ausente cai em error, sem ativar nada', () async {
      var abriuBanco = false;
      final controller = NavigationSessionController(
        openDatabase: () async {
          abriuBanco = true;
          throw StateError('não deveria abrir');
        },
        packageSource: _MemorySource(discFiles()..remove(planPath)),
      );
      await controller.initialize();
      expect(controller.status, NavigationSessionStatus.error);
      expect(controller.error, isA<SpatialPackageException>());
      expect(abriuBanco, isFalse);
      expect(controller.graph, isNull);
      expect(controller.mapFrame, isNull);
      expect(controller.mapPlan, isNull);
    });

    test('planta adulterada não abre', () async {
      final files = discFiles();
      final plan = Uint8List.fromList(files[planPath]!);
      plan[plan.length - 1] ^= 0xFF;
      await expectLater(open(_MemorySource(files..[planPath] = plan)),
          rejects('planta: SHA-256'));
    }, skip: semPlanta);

    test('app abaixo do mínimo ou esquema incompatível', () async {
      await expectLater(open(_MemorySource(discFiles()), app: 0), rejects('abaixo do mínimo'));
      await expectLater(open(_MemorySource(discFiles()), schema: 5), rejects('schemaBase'));
    });
  });

  test('AppConstants.versionCode = versionCode do pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final code = RegExp(r'^version:\s*\S+\+(\d+)\s*$', multiLine: true)
        .firstMatch(pubspec)!
        .group(1)!;
    expect(AppConstants.versionCode, int.parse(code));
  });

  group('equivalência antes/depois', () {
    test('quadro do manifesto = quadro fixo anterior (2918 × 3040), mesma projeção', () async {
      final package = await open(const BundledPackageSource());
      const t = SpatialCoordinateTransform(maxImageY: 2795);
      final novo = package.frameFor(t);
      final antigo = MapFrame.abcasa(t);
      expect((novo.width, novo.height), (antigo.width, antigo.height));
      expect(novo.projectDomain(1234, 567).y, antigo.projectDomain(1234, 567).y);
    });

    test('mesmos nós, arestas, catálogo, coordenadas, pesos e fingerprint', () async {
      String disco(String path) => File(path).readAsStringSync();
      final antes = const BaseEspacialLoader().loadFromContents(
        nodesCsv: disco(BaseEspacialLoader.nodesAssetPath),
        edgesCsv: disco(BaseEspacialLoader.edgesAssetPath),
        expositoresCsv: disco(BaseEspacialLoader.expositoresAssetPath),
        poisCsv: disco(BaseEspacialLoader.poisAssetPath),
        referenciasCsv: disco(BaseEspacialLoader.referenciasAssetPath),
        edgeGeometryCsv: disco(BaseEspacialLoader.edgeGeometryAssetPath),
      );
      const loader = BaseEspacialLoader();
      final depois = await loader.loadFromAssets();
      expect(depois.isValid, isTrue);
      expect(depois.nodes, hasLength(1100));
      expect([for (final n in depois.nodes) (n.id, n.tipo, n.x, n.imageY)],
          [for (final n in antes.nodes) (n.id, n.tipo, n.x, n.imageY)]);
      expect([for (final e in depois.edges) (e.id, e.origemId, e.destinoId, e.peso)],
          [for (final e in antes.edges) (e.id, e.origemId, e.destinoId, e.peso)]);
      expect([for (final x in depois.expositores) x.idExpositor],
          [for (final x in antes.expositores) x.idExpositor]);
      expect([for (final x in depois.pois) x.idPoi], [for (final x in antes.pois) x.idPoi]);
      expect(depois.referencias.length, antes.referencias.length);
      expect(depois.transform.maxImageY, 2795);
      // Fingerprint: os mesmos 6 CSVs, mesmos bytes, mesma ordem.
      final bytesDisco = [
        for (final path in BaseEspacialLoader.canonicalAssetOrder)
          (path, File(path).readAsBytesSync().toList()),
      ];
      expect(await loader.computeAssetsFingerprint(),
          BaseEspacialLoader.fingerprintOf(bytesDisco));
    });
  });

  group('boot do controlador', () {
    test('pacote divergente cai em error antes de abrir o banco', () async {
      final files = discFiles();
      final nos = Uint8List.fromList(files[BaseEspacialLoader.nodesAssetPath]!);
      nos[10] ^= 0x01;
      var abriuBanco = false;
      final controller = NavigationSessionController(
        openDatabase: () async {
          abriuBanco = true;
          throw StateError('não deveria abrir');
        },
        packageSource: _MemorySource(files..[BaseEspacialLoader.nodesAssetPath] = nos),
      );
      await controller.initialize();
      expect(controller.status, NavigationSessionStatus.error);
      expect(controller.error, isA<SpatialPackageException>());
      expect(abriuBanco, isFalse, reason: 'nenhuma gravação antes de conferir o pacote');
      expect(controller.mapFrame, isNull);
      expect(controller.mapPlan, isNull);
      expect(controller.standSideUnverifiedNodeIds, isEmpty);
    });

    test('pacote íntegro: ready, com quadro, planta e regras do manifesto', () async {
      final dir = await Directory.systemTemp.createTemp('expogo_fase2_');
      addTearDown(() => dir.delete(recursive: true));
      final controller = NavigationSessionController(
        openDatabase: () => AppDatabase.open(p.join(dir.path, 'expogo.db')),
      );
      addTearDown(() => controller.database?.close());
      await controller.initialize();
      expect(controller.status, NavigationSessionStatus.ready, reason: '${controller.error}');
      expect((controller.mapFrame!.width, controller.mapFrame!.height), (2918.0, 3040.0));
      expect(identical(controller.mapFrame, controller.mapFrame), isTrue);
      expect(controller.spatialTransform!.maxImageY, 2795);
      expect(controller.mapPlan, isNotNull);
      expect(controller.standSideUnverifiedNodeIds, hasLength(5));
      expect(controller.graph!.nodes, hasLength(1100));
    });
  });
}

/// Origem em memória, para simular pacotes divergentes sem tocar em
/// arquivo nenhum.
class _MemorySource implements PackageSource {
  _MemorySource(this.files);

  final Map<String, Uint8List> files;

  @override
  Future<Uint8List?> read(String path) async => files[path];

  @override
  ImageProvider planImage(String path) => MemoryImage(files[path]!);
}
