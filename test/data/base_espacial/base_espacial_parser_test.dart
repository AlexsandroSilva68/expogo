import 'package:flutter_test/flutter_test.dart';

import 'package:expogo/data/base_espacial/base_espacial_loader.dart';
import 'package:expogo/data/base_espacial/base_espacial_parser.dart';
import 'package:expogo/data/base_espacial/base_espacial_types.dart';

/// Testes do parser dos CSVs da base espacial.
///
/// O foco é a exigência da Fase 1: **linha malformada nunca é silenciada**.
/// Cada caso abaixo confirma que o problema vira um erro com arquivo, linha
/// e motivo — e que a validação inteira reprova por causa dele.
void main() {
  const parser = BaseEspacialParser();

  const nodeHeader = 'id,tipo,rotulo,x,y,rua,avenida,id_expositor,lado,modelo_wc,zona';
  const edgeHeader = 'id,origem,destino,peso,tipo,via,sentido';

  group('parseNodes — linhas válidas', () {
    test('lê os campos e preserva y como coordenada de imagem', () {
      final result = parser.parseNodes(
        '$nodeHeader\n'
        'X|A,CRUZAMENTO,Rua 1 × Avenida A,10.5,20,Rua 1,Avenida A,,,,FEIRA\n',
      );

      expect(result.errors, isEmpty);
      expect(result.rows, hasLength(1));

      final node = result.rows.single;
      expect(node.id, 'X|A');
      expect(node.tipo, BaseEspacialNodeType.cruzamento);
      expect(node.x, 10.5);
      expect(node.imageY, 20);
      expect(node.rua, 'Rua 1');
      expect(node.zona, 'FEIRA');
      expect(node.idExpositor, isNull, reason: 'campo vazio vira null');
    });

    test('campo entre aspas com vírgula não desalinha as colunas', () {
      final result = parser.parseNodes(
        '$nodeHeader\n'
        'I|P1,POI,Praça,1.0,2.0,,"Avenida H, Rua 15",,,,FEIRA\n',
      );

      expect(result.errors, isEmpty);
      expect(result.rows.single.avenida, 'Avenida H, Rua 15');
      expect(result.rows.single.zona, 'FEIRA');
    });
  });

  group('parseNodes — erros reportados com arquivo, linha e motivo', () {
    test('tipo de nó desconhecido', () {
      final result = parser.parseNodes(
        '$nodeHeader\n'
        'X|A,CRUZAMENTO,ok,1,2,,,,,,FEIRA\n'
        'X|B,ESCADA_ROLANTE,estranho,3,4,,,,,,FEIRA\n',
      );

      expect(result.rows, hasLength(1), reason: 'a linha boa é lida');
      expect(result.errors, hasLength(1));

      final error = result.errors.single;
      expect(error.file, 'nos.csv');
      expect(error.line, 3, reason: 'linha do arquivo, contando o cabeçalho');
      expect(error.reason, contains('ESCADA_ROLANTE'));
    });

    test('coordenada não numérica', () {
      final result = parser.parseNodes(
        '$nodeHeader\n'
        'X|A,CRUZAMENTO,ok,abc,2,,,,,,FEIRA\n',
      );

      expect(result.errors.single.line, 2);
      expect(result.errors.single.reason, contains('coordenada x inválida'));
    });

    test('número errado de colunas', () {
      final result = parser.parseNodes(
        '$nodeHeader\n'
        'X|A,CRUZAMENTO,faltando colunas\n',
      );

      expect(result.errors.single.reason, contains('esperava 11 colunas'));
      expect(result.errors.single.reason, contains('encontrou 3'));
    });

    test('id duplicado', () {
      final result = parser.parseNodes(
        '$nodeHeader\n'
        'X|A,CRUZAMENTO,ok,1,2,,,,,,FEIRA\n'
        'X|A,CRUZAMENTO,repetido,3,4,,,,,,FEIRA\n',
      );

      expect(result.errors.single.reason, contains('id duplicado'));
      expect(result.errors.single.line, 3);
    });

    test('cabeçalho inesperado reprova o arquivo inteiro', () {
      final result = parser.parseNodes(
        'id,tipo,x,y\n'
        'X|A,CRUZAMENTO,1,2\n',
      );

      expect(result.rows, isEmpty);
      expect(result.errors.single.line, 1);
      expect(result.errors.single.reason, contains('cabeçalho inesperado'));
    });
  });

  group('parseEdges — erros reportados com arquivo, linha e motivo', () {
    test('tipo de aresta desconhecido', () {
      final result = parser.parseEdges(
        '$edgeHeader\n'
        'E1,A,B,10,TUNEL,Rua 1,bidirecional\n',
      );

      expect(result.errors.single.file, 'arestas.csv');
      expect(result.errors.single.line, 2);
      expect(result.errors.single.reason, contains('TUNEL'));
    });

    test('peso não numérico', () {
      final result = parser.parseEdges(
        '$edgeHeader\n'
        'E1,A,B,mais ou menos,CORREDOR,Rua 1,bidirecional\n',
      );

      expect(result.errors.single.reason, contains('peso inválido'));
    });

    test('peso não positivo', () {
      final result = parser.parseEdges(
        '$edgeHeader\n'
        'E1,A,B,0,CORREDOR,Rua 1,bidirecional\n',
      );

      expect(result.errors.single.reason, contains('peso deve ser positivo'));
    });

    test('aresta ligando um nó a ele mesmo', () {
      final result = parser.parseEdges(
        '$edgeHeader\n'
        'E1,A,A,10,CORREDOR,Rua 1,bidirecional\n',
      );

      expect(result.errors.single.reason, contains('a ele mesmo'));
    });

    test('origem ou destino vazio', () {
      final result = parser.parseEdges(
        '$edgeHeader\n'
        'E1,A,,10,CORREDOR,Rua 1,bidirecional\n',
      );

      expect(result.errors.single.reason, contains('sem origem e/ou destino'));
    });

    test('via vazia é aceita e vira null (arestas de acesso não têm via)', () {
      final result = parser.parseEdges(
        '$edgeHeader\n'
        'E1,A,B,10,ACESSO,,bidirecional\n',
      );

      expect(result.errors, isEmpty);
      expect(result.rows.single.via, isNull);
      expect(result.rows.single.peso, 10);
    });
  });

  group('Validação completa reprova quando há erro de parsing', () {
    test('uma única linha malformada invalida a base inteira', () {
      final result = const BaseEspacialLoader().loadFromContents(
        nodesCsv: '$nodeHeader\n'
            'X|A,CRUZAMENTO,ok,1,2,,,,,,FEIRA\n'
            'X|B,TIPO_INVENTADO,ruim,3,4,,,,,,FEIRA\n',
        edgesCsv: '$edgeHeader\n'
            'E1,X|A,X|B,10,CORREDOR,Rua 1,bidirecional\n',
      );

      expect(result.isValid, isFalse);
      expect(result.report.parseErrors, hasLength(1));
      expect(result.report.format(), contains('base INVÁLIDA'));
    });
  });
}
