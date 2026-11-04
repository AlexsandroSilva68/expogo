import 'dart:convert';
import 'dart:io';

import 'package:expogo/core/fair_edition.dart';
import 'package:expogo/data/db/app_database.dart';
import 'package:expogo/data/package/package_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

/// ADR-F53-001, Fase 1: o manifesto descreve fielmente o pacote embutido
/// (revisão 1 de `abcasa-2026`) e o parser/validador reprovam cada desvio
/// do contrato D8. Lê os arquivos reais do projeto; nada é alterado.
void main() {
  const manifestPath = 'assets/base_espacial/manifest.json';
  final manifestText = File(manifestPath).readAsStringSync();
  final Map<String, List<int>> files = {
    for (final path in kPackageCsvPaths) path: File(path).readAsBytesSync(),
  };
  final planFile = File('assets/map/planta_abcasa_2026.png');
  final semPlanta = planFile.existsSync() ? null : 'planta local ausente (fora do git)';
  List<int>? plan() => planFile.existsSync() ? planFile.readAsBytesSync() : null;

  Map<String, dynamic> json() => jsonDecode(manifestText) as Map<String, dynamic>;
  PackageManifest parse(Map<String, dynamic> j) => PackageManifest.parse(jsonEncode(j));

  List<String> problemsOf(Map<String, dynamic> j) {
    try {
      parse(j);
      return const [];
    } on PackageManifestException catch (e) {
      return e.problems;
    }
  }

  PackageVerification verify(
    PackageManifest m, {
    Map<String, List<int>>? withFiles,
    List<int>? planBytes,
    bool usePlan = true,
    int app = 1,
    int schema = AppDatabase.schemaVersion,
  }) =>
      verifyPackage(
        m,
        files: withFiles ?? files,
        planBytes: usePlan ? (planBytes ?? plan()) : null,
        appVersionCode: app,
        supportedSchema: schema,
      );

  Matcher hasProblem(String fragment) =>
      contains(predicate<String>((p) => p.contains(fragment), 'problema com "$fragment"'));

  group('pacote atual', () {
    test('o manifesto real é válido e o pacote embutido confere com ele', () {
      final m = PackageManifest.parse(manifestText);
      final r = verify(m);
      expect(r.problems, isEmpty, reason: '$r');
      expect(m.editionId, 'abcasa-2026');
      expect(m.packageVersion, 1);
      expect(m.arquivos.map((f) => f.caminho).toSet(), kPackageCsvPaths);
    }, skip: semPlanta);

    test('hashes dos 4 CSVs espaciais e da planta = F5.1C.2 (cabeçalho do ADR)', () {
      final m = PackageManifest.parse(manifestText);
      final byPath = {for (final f in m.arquivos) f.caminho: f.sha256Hex};
      expect(byPath['assets/base_espacial/nos.csv'],
          '36663124a98284ad736b2a6e865fe68c6251a0d73e258febc11968c91710c1bb');
      expect(byPath['assets/base_espacial/arestas.csv'],
          'c58d92ef56caebc81af696a728a7af36bcf1bca478160939156f99e1950a2533');
      expect(byPath['assets/base_espacial/arestas_geometria.csv'],
          'fd11dfa78ed8111790025d1dd28e43bddf9f13e4a05c014e2f856ffb73277061');
      expect(byPath['assets/base_espacial/referencias_ponto.csv'],
          '79e2cf7cca554c19a1295d3dae244ec662f51bfb3fdcaaebbdaa6a47d582da4d');
      expect(m.planta.sha256Hex,
          '29eaa2b9871f6e7e56bffa5edbb9a4351bf86052b310906d80c78e77ecc81e08');
    });

    test('a planta real tem o quadro declarado (2918 × 3040), o mesmo do mapa', () {
      final m = PackageManifest.parse(manifestText);
      expect(pngDimensions(plan()!), (2918, 3040));
      expect((m.planta.largura, m.planta.altura), (2918, 3040));
      expect(m.maxImageY, 2795);
    }, skip: semPlanta);

    test('coerente com o app de hoje: edição, esquema, versão e regras locais', () {
      final m = PackageManifest.parse(manifestText);
      expect(m.editionId, FairEdition.currentId);
      expect(m.schemaBase, AppDatabase.schemaVersion);
      final versionCode = int.parse(RegExp(r'^version:\s*\S+\+(\d+)\s*$', multiLine: true)
          .firstMatch(File('pubspec.yaml').readAsStringSync())!
          .group(1)!);
      expect(m.appMinimo, lessThanOrEqualTo(versionCode));
      // Os 5 pontos que eram `kStandSideUnverifiedNodeIds` no código até a
      // Fase 2: agora só o manifesto os declara.
      expect(m.pontosLadoNaoConfirmado.toSet(), {
        'P|PA0668', 'P|PA0029', 'P|PA0309', 'P|PA0391', 'P|PA0790',
      });
      expect(m.idsRetirados, isEmpty);
      expect(m.idsReativados, isEmpty);
    });
  });

  group('estrutura (parse estrito)', () {
    test('JSON inválido', () {
      expect(() => PackageManifest.parse('{'), throwsA(isA<PackageManifestException>()));
    });

    test('chave desconhecida, chave faltando e tipo errado', () {
      expect(problemsOf(json()..['extra'] = 1), hasProblem('chave desconhecida "extra"'));
      expect(problemsOf(json()..remove('planta')), hasProblem('falta a chave "planta"'));
      expect(problemsOf(json()..['packageVersion'] = '1'), hasProblem('packageVersion precisa ser um inteiro'));
      expect(problemsOf(json()..['packageVersion'] = 1.5), hasProblem('packageVersion precisa ser um inteiro'));
      expect(problemsOf(json()..['formatoPacote'] = 2), hasProblem('formatoPacote 2'));
    });

    test('edição inválida', () {
      for (final id in ['ABCasa-2026', 'abcasa_2026', 'abcasa-', '']) {
        expect(problemsOf(json()..['editionId'] = id), isNotEmpty, reason: id);
      }
    });

    test('versão inválida', () {
      expect(problemsOf(json()..['packageVersion'] = 0), hasProblem('packageVersion'));
      expect(problemsOf(json()..['packageVersion'] = -1), hasProblem('packageVersion'));
    });

    test('data de publicação inválida', () {
      for (final d in ['2026-13-01', '2026-02-30', '20/10/2026', '2026-10-20T00:00:00Z']) {
        expect(problemsOf(json()..['publicadoEm'] = d), hasProblem('publicadoEm'), reason: d);
      }
    });

    test('dimensões inválidas', () {
      for (final campo in ['largura', 'altura']) {
        for (final v in [0, -1]) {
          final j = json();
          (j['planta'] as Map)[campo] = v;
          expect(problemsOf(j), hasProblem('$campo precisa ser > 0'), reason: '$campo=$v');
        }
      }
    });

    test('SHA-256 fora do formato e caminho repetido', () {
      final j = json();
      final arquivos = j['arquivos'] as List;
      (arquivos[0] as Map)['sha256'] = ((arquivos[0] as Map)['sha256'] as String).toUpperCase();
      expect(problemsOf(j), hasProblem('SHA-256'));
      final k = json();
      (k['arquivos'] as List).add((k['arquivos'] as List).first);
      expect(problemsOf(k), hasProblem('repetido'));
    });

    test('convenção espacial diferente da declarada, maxImageY não positivo', () {
      final j = json();
      (j['convencaoEspacial'] as Map)['eixoY'] = 'imagem_y_para_cima';
      expect(problemsOf(j), hasProblem('eixoY'));
      final k = json();
      (k['convencaoEspacial'] as Map)['maxImageY'] = 0;
      expect(problemsOf(k), hasProblem('maxImageY'));
    });

    test('ids retirados ou reativados inválidos', () {
      expect(problemsOf(json()..['idsRetirados'] = ['exp001']), hasProblem('não é um id de lugar'));
      expect(problemsOf(json()..['idsRetirados'] = ['EXP900', 'EXP900']), hasProblem('repetido'));
      expect(
        problemsOf(json()..['idsReativados'] = [{'id': 'EXP900', 'justificativa': 'volta'}]),
        hasProblem('não está em idsRetirados'),
      );
      expect(
        problemsOf(json()
          ..['idsRetirados'] = ['EXP900']
          ..['idsReativados'] = [{'id': 'EXP900', 'justificativa': ''}]),
        hasProblem('justificativa'),
      );
      expect(
        problemsOf(json()
          ..['idsRetirados'] = ['EXP900']
          ..['idsReativados'] = [{'id': 'EXP900'}]),
        hasProblem('falta a chave "justificativa"'),
      );
    });

    test('regras locais inválidas', () {
      Map<String, dynamic> com(Object pontos) =>
          json()..['regrasLocais'] = {'pontosLadoNaoConfirmado': pontos};
      expect(problemsOf(com(['PA0668'])), hasProblem('não é um ponto de aproximação'));
      expect(problemsOf(com(['P|PA0668', 'P|PA0668'])), hasProblem('repetido'));
      expect(problemsOf(com('P|PA0668')), hasProblem('precisa ser uma lista'));
      expect(problemsOf(json()..['regrasLocais'] = {'outraRegra': []}), hasProblem('chave desconhecida'));
    });
  });

  group('conteúdo (verifyPackage)', () {
    final m = PackageManifest.parse(manifestText);

    test('arquivo ausente', () {
      final semNos = Map.of(files)..remove('assets/base_espacial/nos.csv');
      expect(verify(m, withFiles: semNos).problems, hasProblem('arquivo ausente: assets/base_espacial/nos.csv'));
    }, skip: semPlanta);

    test('CSV do pacote não listado no manifesto', () {
      final j = json();
      (j['arquivos'] as List).removeWhere((f) => (f as Map)['caminho'] == 'assets/base_espacial/pois.csv');
      expect(verify(parse(j)).problems, hasProblem('manifesto não lista assets/base_espacial/pois.csv'));
    }, skip: semPlanta);

    test('arquivo adicional não permitido', () {
      final mais = Map.of(files)..['assets/base_espacial/extra.csv'] = utf8.encode('x\n');
      expect(verify(m, withFiles: mais).problems, hasProblem('arquivo a mais'));
    }, skip: semPlanta);

    test('hash divergente (mesmo tamanho)', () {
      final bytes = List<int>.of(files['assets/base_espacial/arestas_geometria.csv']!);
      bytes[bytes.length - 3] = bytes[bytes.length - 3] == 0x31 ? 0x32 : 0x31;
      final alterado = Map.of(files)..['assets/base_espacial/arestas_geometria.csv'] = bytes;
      final p = verify(m, withFiles: alterado).problems;
      expect(p, hasProblem('arestas_geometria.csv: SHA-256'));
      // Mesmo tamanho: só o hash denuncia a alteração.
      expect(p.where((x) => x.contains('arestas_geometria.csv') && x.contains('bytes')), isEmpty);
    }, skip: semPlanta);

    test('tamanho divergente', () {
      final j = json();
      final nos = (j['arquivos'] as List).firstWhere((f) => (f as Map)['caminho'] == 'assets/base_espacial/nos.csv') as Map;
      nos['bytes'] = (nos['bytes'] as int) + 1;
      expect(verify(parse(j)).problems, hasProblem('nos.csv: 108224 bytes, manifesto declara 108225'));
    }, skip: semPlanta);

    test('dimensões declaradas diferentes da imagem', () {
      final j = json();
      (j['planta'] as Map)['largura'] = 2917;
      expect(verify(parse(j)).problems, hasProblem('imagem 2918 × 3040, manifesto declara 2917 × 3040'));
    }, skip: semPlanta);

    test('nó fora do quadro declarado', () {
      final j = json();
      (j['planta'] as Map)['altura'] = 2000;
      expect(verify(parse(j)).problems, hasProblem('fora do quadro 2918 × 2000'));
    }, skip: semPlanta);

    test('planta ausente, com hash ou tamanho divergente, ou não PNG', () {
      expect(verify(m, usePlan: false).problems, hasProblem('planta ausente'));
      final outra = List<int>.of(plan()!)..[plan()!.length - 1] ^= 0xFF;
      expect(verify(m, planBytes: outra).problems, hasProblem('planta: SHA-256'));
      expect(verify(m, planBytes: utf8.encode('não é png')).problems, hasProblem('não é um PNG'));
      expect(pngDimensions(utf8.encode('GIF89a......................')), isNull);
    }, skip: semPlanta);

    test('maxImageY divergente do derivado', () {
      final j = json();
      (j['convencaoEspacial'] as Map)['maxImageY'] = 2820;
      expect(verify(parse(j)).problems, hasProblem('maxImageY declarado 2820, derivado dos nós 2795'));
    }, skip: semPlanta);

    test('esquema incompatível', () {
      expect(verify(m, schema: AppDatabase.schemaVersion + 1).problems, hasProblem('schemaBase'));
    }, skip: semPlanta);

    test('aplicativo abaixo da versão mínima', () {
      final j = json();
      (j['compatibilidade'] as Map)['appMinimo'] = 2;
      expect(verify(parse(j), app: 1).problems, hasProblem('abaixo do mínimo 2'));
      expect(verify(parse(j), app: 2).problems, isEmpty);
    }, skip: semPlanta);

    test('id retirado reaparece no catálogo: só com confirmação', () {
      final retirado = json()..['idsRetirados'] = ['EXP001'];
      expect(verify(parse(retirado)).problems, hasProblem('EXP001 reaparece no catálogo sem confirmação'));
      final confirmado = json()
        ..['idsRetirados'] = ['EXP001']
        ..['idsReativados'] = [{'id': 'EXP001', 'justificativa': 'mesmo expositor de volta'}];
      expect(verify(parse(confirmado)).problems, isEmpty);
      final ausente = json()..['idsRetirados'] = ['EXP999'];
      expect(verify(parse(ausente)).problems, isEmpty);
    }, skip: semPlanta);

    test('regra local apontando para ponto inexistente', () {
      final j = json()..['regrasLocais'] = {'pontosLadoNaoConfirmado': ['P|PA9999']};
      expect(verify(parse(j)).problems, hasProblem('P|PA9999 não é um ponto de aproximação da base'));
    }, skip: semPlanta);
  });
}
