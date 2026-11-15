import 'package:flutter/material.dart';

import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../core/search/search_text.dart';
import '../../data/repositories/place_catalog.dart' show compareViaNames;
import '../../domain/catalog/crossing.dart';
import '../common/expogo_messages.dart';

/// Escolha de cruzamento **em duas etapas**, o padrão do app em todo lugar
/// que se escolhe rua e avenida:
///
/// 1. O visitante escolhe por onde começar — **Rua** ou **Avenida** — e
///    toca numa via da lista (ex.: Rua 1).
/// 2. Aparecem **só as vias do outro tipo que cruzam a escolhida** (ex.: as
///    avenidas que cruzam a Rua 1). Tocar numa delas escolhe o cruzamento.
///
/// Os cruzamentos vêm da estrutura da base (`rua` e `avenida` já
/// separados, `PlaceCatalog.crossingsByRua`): nenhum rótulo é interpretado
/// e nenhuma combinação inexistente é oferecida.

/// Por onde a escolha começa.
enum ViaKind { rua, avenida }

/// Os mesmos cruzamentos agrupados pela via de [kind]: por rua (como vêm)
/// ou por avenida. Vias em ordem natural (Rua 2 antes de Rua 10) e, dentro
/// de cada uma, as vias cruzadas também em ordem natural.
Map<String, List<Crossing>> crossingsByVia(
  Map<String, List<Crossing>> byRua,
  ViaKind kind,
) {
  final grouped = <String, List<Crossing>>{};
  for (final list in byRua.values) {
    for (final c in list) {
      grouped.putIfAbsent(kind == ViaKind.rua ? c.rua : c.avenida, () => []).add(c);
    }
  }
  for (final list in grouped.values) {
    list.sort((a, b) => kind == ViaKind.rua
        ? compareViaNames(a.avenida, b.avenida)
        : compareViaNames(a.rua, b.rua));
  }
  final keys = grouped.keys.toList()..sort(compareViaNames);
  return {for (final k in keys) k: grouped[k]!};
}

/// Primeira etapa: "Rua" ou "Avenida" e a lista das vias desse tipo.
///
/// [query] vem de fora quando a tela já tem uma busca própria (aba "Ruas e
/// Avenidas" do destino); sem ele, a lista mostra o próprio campo de busca.
class CrossingViaList extends StatefulWidget {
  const CrossingViaList({
    super.key,
    required this.load,
    required this.onVia,
    this.query,
    this.initialKind = ViaKind.rua,
  });

  /// Cruzamentos agrupados por rua (`PlaceCatalog.crossingsByRua`).
  final Future<Map<String, List<Crossing>>> Function() load;

  /// Uma via foi escolhida: [crossings] são só os cruzamentos dela.
  final void Function(
    BuildContext context,
    ViaKind kind,
    String via,
    List<Crossing> crossings,
  ) onVia;

  final String? query;
  final ViaKind initialKind;

  @override
  State<CrossingViaList> createState() => _CrossingViaListState();
}

class _CrossingViaListState extends State<CrossingViaList> {
  late ViaKind _kind = widget.initialKind;
  late final Future<Map<String, List<Crossing>>> _byRua = widget.load();
  String _ownQuery = '';

  String get _query => widget.query ?? _ownQuery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            ExpoGoSpacing.screen,
            ExpoGoSpacing.md,
            ExpoGoSpacing.screen,
            ExpoGoSpacing.sm,
          ),
          child: Text('Comece por', style: theme.textTheme.bodySmall),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: ExpoGoSpacing.screen),
          child: SegmentedButton<ViaKind>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: ViaKind.rua,
                icon: Icon(Icons.signpost_outlined, size: 18),
                label: Text('Rua', key: Key('via-rua')),
              ),
              ButtonSegment(
                value: ViaKind.avenida,
                icon: Icon(Icons.add_road_rounded, size: 18),
                label: Text('Avenida', key: Key('via-avenida')),
              ),
            ],
            selected: {_kind},
            onSelectionChanged: (s) => setState(() => _kind = s.first),
          ),
        ),
        if (widget.query == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ExpoGoSpacing.screen,
              ExpoGoSpacing.md,
              ExpoGoSpacing.screen,
              0,
            ),
            child: TextField(
              key: const Key('via-busca'),
              decoration: InputDecoration(
                hintText: _kind == ViaKind.rua ? 'Buscar rua…' : 'Buscar avenida…',
                prefixIcon: const Icon(Icons.search_rounded),
              ),
              onChanged: (v) => setState(() => _ownQuery = v),
            ),
          ),
        Expanded(
          child: FutureBuilder<Map<String, List<Crossing>>>(
            future: _byRua,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return const ExpoGoEmptyState(
                  icon: Icons.error_outline_rounded,
                  title: 'Não foi possível carregar as ruas e avenidas.',
                );
              }
              final grouped = crossingsByVia(snapshot.data!, _kind);
              final vias = [
                for (final via in grouped.keys)
                  if (matchesAnySearch([via], _query)) via,
              ];
              if (vias.isEmpty) {
                return ExpoGoEmptyState(
                  compact: true,
                  icon: Icons.signpost_outlined,
                  title: _kind == ViaKind.rua
                      ? 'Nenhuma rua encontrada.'
                      : 'Nenhuma avenida encontrada.',
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(
                  ExpoGoSpacing.screen,
                  ExpoGoSpacing.md,
                  ExpoGoSpacing.screen,
                  ExpoGoSpacing.lg,
                ),
                itemCount: vias.length,
                separatorBuilder: (_, _) => const SizedBox(height: ExpoGoSpacing.sm),
                itemBuilder: (context, i) {
                  final via = vias[i];
                  final n = grouped[via]!.length;
                  return _ViaTile(
                    key: Key('via-$via'),
                    icon: _kind == ViaKind.rua
                        ? Icons.signpost_outlined
                        : Icons.add_road_rounded,
                    title: via,
                    subtitle: n == 1 ? '1 cruzamento' : '$n cruzamentos',
                    onTap: () => widget.onVia(context, _kind, via, grouped[via]!),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Segunda etapa: só as vias do outro tipo que cruzam [via].
class CrossingSecondStepScreen extends StatefulWidget {
  const CrossingSecondStepScreen({
    super.key,
    required this.kind,
    required this.via,
    required this.crossings,
    required this.onCrossing,
    this.prompt,
  });

  /// Tipo da via já escolhida ([via]).
  final ViaKind kind;
  final String via;

  /// Cruzamentos válidos de [via], como vieram da estrutura.
  final List<Crossing> crossings;

  /// O cruzamento escolhido. Recebe o contexto desta tela.
  final Future<void> Function(BuildContext context, Crossing crossing) onCrossing;

  /// Pergunta do topo; por padrão, "Com qual avenida/rua?".
  final String? prompt;

  @override
  State<CrossingSecondStepScreen> createState() => _CrossingSecondStepScreenState();
}

class _CrossingSecondStepScreenState extends State<CrossingSecondStepScreen> {
  /// Um cruzamento por vez: dois toques não fazem duas escolhas.
  bool _busy = false;

  Future<void> _choose(Crossing c) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onCrossing(context, c);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final other = widget.kind == ViaKind.rua ? 'avenida' : 'rua';
    return Scaffold(
      appBar: AppBar(title: Text(widget.via)),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_busy) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(ExpoGoSpacing.screen),
                children: [
                  Text(
                    widget.prompt ?? 'Com qual $other?',
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: ExpoGoSpacing.xs),
                  Text(
                    'Só as ${other}s que cruzam a ${widget.via}.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: ExpoGoSpacing.lg),
                  if (widget.crossings.isEmpty)
                    const ExpoGoEmptyState(
                      compact: true,
                      icon: Icons.signpost_outlined,
                      title: 'Esta via não tem cruzamentos cadastrados.',
                    ),
                  for (final c in widget.crossings)
                    Padding(
                      padding: const EdgeInsets.only(bottom: ExpoGoSpacing.sm),
                      child: _ViaTile(
                        key: Key('cruzamento-${c.rua}-${c.avenida}'),
                        icon: widget.kind == ViaKind.rua
                            ? Icons.add_road_rounded
                            : Icons.signpost_outlined,
                        title: widget.kind == ViaKind.rua ? c.avenida : c.rua,
                        subtitle: c.displayName,
                        onTap: _busy ? null : () => _choose(c),
                      ),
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

/// Abre a escolha em duas etapas numa tela própria e devolve o cruzamento
/// escolhido (ou `null` se o visitante voltar). Para telas de busca que
/// oferecem "Rua e avenida" como atalho.
Future<Crossing?> pickCrossing(
  BuildContext context, {
  required Future<Map<String, List<Crossing>>> Function() load,
  String title = 'Rua e avenida',
}) {
  return Navigator.of(context).push<Crossing>(
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SafeArea(
          top: false,
          child: CrossingViaList(
            load: load,
            onVia: (listContext, kind, via, crossings) async {
              final chosen = await Navigator.of(listContext).push<Crossing>(
                MaterialPageRoute(
                  builder: (_) => CrossingSecondStepScreen(
                    kind: kind,
                    via: via,
                    crossings: crossings,
                    onCrossing: (stepContext, c) async =>
                        Navigator.of(stepContext).pop(c),
                  ),
                ),
              );
              if (chosen != null && listContext.mounted) {
                Navigator.of(listContext).pop(chosen);
              }
            },
          ),
        ),
      ),
    ),
  );
}

/// Linha de via: ícone, nome, detalhe e seta.
class _ViaTile extends StatelessWidget {
  const _ViaTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: ExpoGoColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        side: const BorderSide(color: ExpoGoColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ExpoGoSpacing.md,
            vertical: ExpoGoSpacing.md,
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: ExpoGoColors.primarySoft,
                  borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                ),
                child: Icon(icon, color: ExpoGoColors.primary, size: 22),
              ),
              const SizedBox(width: ExpoGoSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: ExpoGoColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(subtitle, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: ExpoGoColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
