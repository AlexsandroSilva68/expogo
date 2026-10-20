import 'package:flutter/material.dart';

/// Hospedeiro mínimo do painel da busca global para testes de widget: um
/// campo (o papel da barra da Home) e o painel logo abaixo. A integração
/// com a Home de verdade é coberta em `home_screen_test.dart`,
/// `app_shell_test.dart` e `global_search_flow_test.dart`.
class SearchHost extends StatefulWidget {
  final Widget Function(String query) panel;

  const SearchHost({super.key, required this.panel});

  @override
  State<SearchHost> createState() => _SearchHostState();
}

class _SearchHostState extends State<SearchHost> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          TextField(
            key: const Key('busca-global-campo'),
            onChanged: (value) => setState(() => _query = value),
          ),
          Expanded(child: widget.panel(_query)),
        ],
      ),
    );
  }
}
