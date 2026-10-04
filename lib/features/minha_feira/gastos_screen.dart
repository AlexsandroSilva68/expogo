import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_card.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/user/minha_feira_store.dart';
import '../../domain/catalog/place.dart';
import '../common/navy_header.dart';
import '../common/place_visuals.dart';
import '../common/store_feedback.dart';
import '../shell/app_shell.dart';
import 'minha_feira_screen.dart';

/// "Meus gastos" — controle simples: um orçamento, o total gasto, o que
/// resta e a lista de registros. Um gasto é feito num expositor **real** da
/// base ou numa categoria livre (ex.: "Alimentação"). Guardado só no
/// aparelho.
class GastosScreen extends StatelessWidget {
  final NavigationSessionController controller;

  const GastosScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final store = ExpoGoAppScope.storeOf(context);
    return Scaffold(
      backgroundColor: ExpoGoColors.background,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const NavyHeader(title: 'Meus gastos'),
          if (store == null)
            const Expanded(child: StoreUnavailableNotice())
          else
            Expanded(
              child: ListenableBuilder(
                listenable: store,
                builder: (context, _) =>
                    _GastosBody(store: store, controller: controller),
              ),
            ),
        ],
      ),
    );
  }
}

class _GastosBody extends StatelessWidget {
  final MinhaFeiraStore store;
  final NavigationSessionController controller;

  const _GastosBody({required this.store, required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final budget = store.budgetCents;
    final spent = store.spentCents;
    final remaining = budget == null ? null : budget - spent;

    return ListView(
      padding: const EdgeInsets.all(ExpoGoSpacing.screen),
      children: [
        ExpoGoCard(
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: ExpoGoColors.primarySoft,
                  borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                ),
                child: const Icon(
                  Icons.account_balance_wallet_rounded,
                  color: ExpoGoColors.primary,
                ),
              ),
              const SizedBox(width: ExpoGoSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Orçamento da feira',
                      style: theme.textTheme.bodySmall,
                    ),
                    Text(
                      budget == null ? 'Não definido' : formatBrl(budget),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('gastos-editar-orcamento'),
                tooltip: 'Definir orçamento',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _editBudget(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: ExpoGoSpacing.md),
        Row(
          children: [
            Expanded(
              child: _Amount(label: 'Gasto', value: formatBrl(spent)),
            ),
            const SizedBox(width: ExpoGoSpacing.md),
            Expanded(
              child: _Amount(
                label: 'Restante',
                value: remaining == null ? '—' : formatBrl(remaining),
                color: remaining == null
                    ? null
                    : remaining < 0
                    ? ExpoGoColors.error
                    : ExpoGoColors.success,
              ),
            ),
          ],
        ),
        if (budget != null && budget > 0) ...[
          const SizedBox(height: ExpoGoSpacing.md),
          ClipRRect(
            borderRadius: BorderRadius.circular(ExpoGoRadius.sm),
            child: LinearProgressIndicator(
              value: (spent / budget).clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: ExpoGoColors.border,
              color: spent > budget ? ExpoGoColors.error : ExpoGoColors.success,
            ),
          ),
        ],
        const SizedBox(height: ExpoGoSpacing.xl),
        if (store.expenses.isEmpty)
          Text(
            'Nenhum gasto registrado.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          )
        else
          for (final e in store.expenses)
            Padding(
              padding: const EdgeInsets.only(bottom: ExpoGoSpacing.sm),
              child: Dismissible(
                key: ValueKey(e.id),
                direction: DismissDirection.endToStart,
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: ExpoGoSpacing.lg),
                  decoration: BoxDecoration(
                    color: ExpoGoColors.error,
                    borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                  ),
                  child: const Icon(Icons.delete_outline, color: Colors.white),
                ),
                // Só some da lista se o banco removeu de fato; numa falha
                // o item volta ao lugar (e o visitante é avisado).
                confirmDismiss: (_) =>
                    saveWithFeedback(context, () => store.removeExpense(e.id)),
                child: _ExpenseTile(expense: e, store: store),
              ),
            ),
        const SizedBox(height: ExpoGoSpacing.md),
        OutlinedButton.icon(
          key: const Key('gastos-adicionar'),
          onPressed: () => _addExpense(context),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Adicionar gasto'),
        ),
      ],
    );
  }

  Future<void> _editBudget(BuildContext context) async {
    final text = TextEditingController(
      text: store.budgetCents == null
          ? ''
          : formatBrl(store.budgetCents!).replaceAll('R\$ ', ''),
    );
    final result = await showDialog<int?>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Orçamento da feira'),
        content: TextField(
          controller: text,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(prefixText: 'R\$ '),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(-1),
            child: const Text('Remover'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(parseBrl(text.text)),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (result == null || !context.mounted) return;
    await saveWithFeedback(
      context,
      () => store.setBudget(result == -1 ? null : result),
    );
  }

  Future<void> _addExpense(BuildContext context) async {
    final result = await showModalBottomSheet<(int, String?, Place?)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AddExpenseSheet(controller: controller),
    );
    if (result == null || !context.mounted) return;
    final (cents, description, expositor) = result;
    await saveWithFeedback(
      context,
      () => store.addExpense(
        valueCents: cents,
        description: description,
        expositor: expositor == null ? null : savedExpositor(expositor),
      ),
    );
  }
}

class _Amount extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;

  const _Amount({required this.label, required this.value, this.color});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExpoGoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpenseTile extends StatelessWidget {
  final ExpenseItem expense;
  final MinhaFeiraStore store;

  const _ExpenseTile({required this.expense, required this.store});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ex = expense.expositor;
    final d = expense.createdAt;
    final date =
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
    return Material(
      color: ExpoGoColors.surface,
      borderRadius: BorderRadius.circular(ExpoGoRadius.md),
      child: Padding(
        padding: const EdgeInsets.all(ExpoGoSpacing.md),
        child: Row(
          children: [
            if (ex != null)
              PlaceBadge(
                size: 40,
                place: Place(
                  id: 'expositor:${ex.id}',
                  type: PlaceType.expositor,
                  displayName: ex.name,
                  technicalId: ex.id,
                ),
              )
            else
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: ExpoGoColors.primarySoft,
                  borderRadius: BorderRadius.circular(ExpoGoRadius.sm),
                ),
                child: const Icon(
                  Icons.receipt_long_outlined,
                  color: ExpoGoColors.primary,
                ),
              ),
            const SizedBox(width: ExpoGoSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ex?.name ?? expense.description,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (ex != null) Text(ex.id, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatBrl(expense.valueCents),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(date, style: theme.textTheme.bodySmall),
              ],
            ),
            IconButton(
              tooltip: 'Excluir gasto',
              icon: const Icon(
                Icons.delete_outline,
                color: ExpoGoColors.textSecondary,
              ),
              onPressed: () => saveWithFeedback(
                context,
                () => store.removeExpense(expense.id),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Folha "Adicionar gasto": valor, e onde — num expositor real ou numa
/// categoria livre.
class _AddExpenseSheet extends StatefulWidget {
  final NavigationSessionController controller;

  const _AddExpenseSheet({required this.controller});

  @override
  State<_AddExpenseSheet> createState() => _AddExpenseSheetState();
}

class _AddExpenseSheetState extends State<_AddExpenseSheet> {
  final _value = TextEditingController();
  final _description = TextEditingController(text: 'Alimentação');
  bool _atExpositor = true;
  Place? _expositor;

  @override
  void dispose() {
    _value.dispose();
    _description.dispose();
    super.dispose();
  }

  bool get _valid {
    final cents = parseBrl(_value.text);
    if (cents == null) return false;
    return _atExpositor
        ? _expositor != null
        : _description.text.trim().isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        ExpoGoSpacing.screen,
        ExpoGoSpacing.lg,
        ExpoGoSpacing.screen,
        MediaQuery.viewInsetsOf(context).bottom + ExpoGoSpacing.lg,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Adicionar gasto', style: theme.textTheme.titleLarge),
            const SizedBox(height: ExpoGoSpacing.lg),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Expositor')),
                ButtonSegment(value: false, label: Text('Outro')),
              ],
              selected: {_atExpositor},
              onSelectionChanged: (s) => setState(() => _atExpositor = s.first),
            ),
            const SizedBox(height: ExpoGoSpacing.md),
            if (_atExpositor)
              OutlinedButton.icon(
                onPressed: () async {
                  final p = await pickExpositor(context, widget.controller);
                  if (p != null) setState(() => _expositor = p);
                },
                icon: const Icon(Icons.storefront_outlined),
                label: Text(
                  _expositor == null
                      ? 'Escolher expositor'
                      : '${_expositor!.displayName} (${_expositor!.technicalId})',
                ),
              )
            else
              TextField(
                controller: _description,
                decoration: const InputDecoration(
                  labelText: 'Descrição (ex.: Alimentação)',
                ),
                onChanged: (_) => setState(() {}),
              ),
            const SizedBox(height: ExpoGoSpacing.md),
            TextField(
              key: const Key('gasto-valor'),
              controller: _value,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Valor',
                prefixText: 'R\$ ',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: ExpoGoSpacing.lg),
            ElevatedButton(
              onPressed: _valid
                  ? () => Navigator.of(context).pop((
                      parseBrl(_value.text)!,
                      _atExpositor ? null : _description.text.trim(),
                      _atExpositor ? _expositor : null,
                    ))
                  : null,
              child: const Text('Salvar gasto'),
            ),
          ],
        ),
      ),
    );
  }
}
