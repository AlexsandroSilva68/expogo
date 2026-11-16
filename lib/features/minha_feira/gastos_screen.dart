import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../core/design/expogo_card.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../data/user/minha_feira_store.dart';
import '../../domain/catalog/place.dart';
import '../common/expogo_messages.dart';
import '../common/navy_header.dart';
import '../common/place_visuals.dart';
import '../common/store_feedback.dart';
import '../shell/app_shell.dart';
import 'minha_feira_screen.dart';
import 'minha_feira_status.dart';

/// Faixa do orçamento já usado, por `percentual = gasto / orçamento × 100`.
enum BudgetLevel {
  /// Menos de 60%.
  ok,

  /// De 60% a menos de 85%.
  attention,

  /// De 85% a 100%.
  critical,

  /// Acima de 100%.
  exceeded,
}

/// Faixa de [spentCents] sobre [budgetCents], ou `null` sem orçamento
/// definido (ou igual a zero) — sem divisão por zero. Comparações em
/// centavos inteiros: os limites exatos (85%, 100%) não sofrem arredondamento.
BudgetLevel? budgetLevel(int spentCents, int? budgetCents) {
  if (budgetCents == null || budgetCents <= 0) return null;
  if (spentCents > budgetCents) return BudgetLevel.exceeded;
  if (spentCents * 100 >= budgetCents * 85) return BudgetLevel.critical;
  if (spentCents * 100 >= budgetCents * 60) return BudgetLevel.attention;
  return BudgetLevel.ok;
}

/// Vermelho-escuro do orçamento ultrapassado (o tema não tem um tom próprio).
const Color _budgetExceededColor = Color(0xFF7A1712);

/// Cor da barra para cada faixa: verde, amarelo, vermelho e vermelho-escuro.
Color budgetLevelColor(BudgetLevel level) => switch (level) {
  BudgetLevel.ok => ExpoGoColors.success,
  BudgetLevel.attention => ExpoGoColors.warning,
  BudgetLevel.critical => ExpoGoColors.error,
  BudgetLevel.exceeded => _budgetExceededColor,
};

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
                builder: (context, _) => MinhaFeiraStatus.blocksSubscreen(store)
                    ? MinhaFeiraStatusView(store: store)
                    : _GastosBody(store: store, controller: controller),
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
        // Resumo num cartão só: orçamento, barra de consumo, gasto e
        // restante. Os cálculos e as faixas são os de sempre
        // ([budgetLevel]); aqui só muda a apresentação.
        ExpoGoCard(
          padding: const EdgeInsets.all(ExpoGoSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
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
              if (budget != null && budget > 0) ...[
                const SizedBox(height: ExpoGoSpacing.lg),
                ClipRRect(
                  borderRadius: BorderRadius.circular(ExpoGoRadius.sm),
                  child: LinearProgressIndicator(
                    key: const Key('gastos-barra-orcamento'),
                    // Acima de 100% a barra fica cheia; a cor mostra o excesso.
                    value: (spent / budget).clamp(0.0, 1.0),
                    minHeight: 10,
                    backgroundColor: ExpoGoColors.border,
                    color: budgetLevelColor(budgetLevel(spent, budget)!),
                  ),
                ),
                const SizedBox(height: ExpoGoSpacing.xs),
                Text(
                  '${(spent * 100 / budget).floor()}% do orçamento usado',
                  style: theme.textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: ExpoGoSpacing.lg),
              const Divider(height: 1),
              const SizedBox(height: ExpoGoSpacing.md),
              IntrinsicHeight(
                child: Row(
                  children: [
                    Expanded(
                      child: _Amount(label: 'Gasto', value: formatBrl(spent)),
                    ),
                    const VerticalDivider(width: ExpoGoSpacing.xl),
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
              ),
            ],
          ),
        ),
        const SizedBox(height: ExpoGoSpacing.lg),
        FilledButton.icon(
          key: const Key('gastos-adicionar'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(ExpoGoTouch.minHeight),
          ),
          onPressed: () => _addExpense(context),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Adicionar gasto'),
        ),
        const ExpoGoSectionTitle('Gastos registrados'),
        if (store.expenses.isEmpty)
          const ExpoGoEmptyState(
            compact: true,
            icon: Icons.receipt_long_outlined,
            title: 'Nenhum gasto registrado.',
            message: 'Registre o que comprar na feira para acompanhar o orçamento.',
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
    // A folha confirma o excesso **antes** de devolver o gasto: "Voltar"
    // mantém o formulário preenchido (ver `_AddExpenseSheet`).
    final result = await showModalBottomSheet<(int, String?, Place?)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _AddExpenseSheet(
        controller: controller,
        spentCents: store.spentCents,
        budgetCents: store.budgetCents,
      ),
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
    return Column(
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
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        side: const BorderSide(color: ExpoGoColors.border),
      ),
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
                  // Só o nome do expositor (ou a descrição do gasto). O
                  // código interno (`ex.id`, ex.: EXP094) continua sendo o
                  // vínculo do gasto, mas não aparece na tela.
                  Text(
                    ex?.name ?? expense.description,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: ExpoGoColors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatBrl(expense.valueCents),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: ExpoGoColors.textPrimary,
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

  /// Total já gasto e orçamento no momento de abrir a folha — para
  /// confirmar, antes de salvar, um gasto que ultrapasse o orçamento.
  final int spentCents;
  final int? budgetCents;

  const _AddExpenseSheet({
    required this.controller,
    required this.spentCents,
    required this.budgetCents,
  });

  @override
  State<_AddExpenseSheet> createState() => _AddExpenseSheetState();
}

class _AddExpenseSheetState extends State<_AddExpenseSheet> {
  final _value = TextEditingController();
  final _description = TextEditingController(text: 'Alimentação');
  bool _atExpositor = true;
  Place? _expositor;

  /// Trava de uma tentativa de salvar por vez (ver [_save]).
  bool _saving = false;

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

  /// Devolve o gasto. Se ele levar o total acima do orçamento, pergunta
  /// antes — o orçamento é referência, não bloqueio. "Voltar" não salva e
  /// deixa o formulário como está, para o visitante ajustar o valor.
  ///
  /// Uma tentativa por vez: a trava [_saving] é conferida e ligada antes de
  /// qualquer espera, então uma segunda chamada (antes de a tela reconstruir)
  /// não abre outro diálogo nem dá outro `pop`. Ela só é liberada quando a
  /// tentativa termina **sem** fechar a folha ("Voltar"), permitindo tentar
  /// de novo; depois do `pop`, fica ligada — a folha está saindo.
  Future<void> _save() async {
    if (_saving) return;
    _saving = true;
    var closing = false;
    try {
      final cents = parseBrl(_value.text)!;
      final after = budgetLevel(widget.spentCents + cents, widget.budgetCents);
      if (after == BudgetLevel.exceeded) {
        // A resposta do diálogo é consumida uma única vez: um segundo
        // acionamento de "Voltar"/"Confirmar despesa" daria outro `pop`,
        // fechando a folha (ou a tela) que está por baixo.
        var answered = false;
        void answer(BuildContext dialogContext, bool value) {
          if (answered) return;
          answered = true;
          Navigator.of(dialogContext).pop(value);
        }

        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            key: const Key('gastos-confirmar-excedente'),
            title: const Text('Ultrapassar orçamento?'),
            content: const Text(
              'Essa despesa fará você ultrapassar o orçamento definido para a '
              'feira. Deseja continuar?',
            ),
            actions: [
              TextButton(
                key: const Key('gastos-excedente-voltar'),
                onPressed: () => answer(dialogContext, false),
                child: const Text('Voltar'),
              ),
              ElevatedButton(
                key: const Key('gastos-excedente-confirmar'),
                onPressed: () => answer(dialogContext, true),
                child: const Text('Confirmar despesa'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
      }
      closing = true;
      Navigator.of(context).pop((
        cents,
        _atExpositor ? null : _description.text.trim(),
        _atExpositor ? _expositor : null,
      ));
    } finally {
      if (!closing) _saving = false;
    }
  }

  /// Atalhos de descrição para "Outro": só preenchem o campo.
  static const _quickDescriptions = ['Alimentação', 'Transporte', 'Estacionamento'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cents = parseBrl(_value.text);
    final budget = widget.budgetCents;
    // Quanto sobra do orçamento depois deste gasto (só informa; o excesso
    // continua sendo confirmado ao salvar).
    final remainingAfter = budget == null || budget <= 0 || cents == null
        ? null
        : budget - widget.spentCents - cents;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        ExpoGoSpacing.screen,
        0,
        ExpoGoSpacing.screen,
        MediaQuery.viewInsetsOf(context).bottom + ExpoGoSpacing.lg,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Adicionar gasto', style: theme.textTheme.titleLarge),
            const SizedBox(height: 2),
            Text('Registre uma compra da feira.', style: theme.textTheme.bodySmall),
            const SizedBox(height: ExpoGoSpacing.lg),
            // O valor em destaque, como nos apps de pagamento.
            TextField(
              key: const Key('gasto-valor'),
              controller: _value,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontSize: 28,
                fontWeight: FontWeight.w800,
              ),
              decoration: InputDecoration(
                labelText: 'Valor',
                prefixText: 'R\$ ',
                prefixStyle: theme.textTheme.headlineSmall?.copyWith(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: ExpoGoColors.textSecondary,
                ),
                hintText: '0,00',
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (remainingAfter != null) ...[
              const SizedBox(height: ExpoGoSpacing.xs),
              Text(
                remainingAfter < 0
                    ? 'Passa ${formatBrl(-remainingAfter)} do orçamento.'
                    : 'Sobram ${formatBrl(remainingAfter)} do orçamento.',
                key: const Key('gasto-restante'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: remainingAfter < 0
                      ? ExpoGoColors.error
                      : ExpoGoColors.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: ExpoGoSpacing.lg),
            Text('Onde foi?', style: theme.textTheme.labelMedium),
            const SizedBox(height: ExpoGoSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: _KindTile(
                    icon: Icons.storefront_rounded,
                    label: 'Expositor',
                    selected: _atExpositor,
                    onTap: () => setState(() => _atExpositor = true),
                  ),
                ),
                const SizedBox(width: ExpoGoSpacing.sm),
                Expanded(
                  child: _KindTile(
                    icon: Icons.receipt_long_rounded,
                    label: 'Outro',
                    selected: !_atExpositor,
                    onTap: () => setState(() => _atExpositor = false),
                  ),
                ),
              ],
            ),
            const SizedBox(height: ExpoGoSpacing.md),
            if (_atExpositor)
              _ExpositorField(
                expositor: _expositor,
                onTap: () async {
                  final p = await pickExpositor(context, widget.controller);
                  if (p != null) setState(() => _expositor = p);
                },
              )
            else ...[
              TextField(
                controller: _description,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Descrição (ex.: Alimentação)',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: ExpoGoSpacing.sm),
              Wrap(
                spacing: ExpoGoSpacing.sm,
                runSpacing: ExpoGoSpacing.xs,
                children: [
                  for (final d in _quickDescriptions)
                    ChoiceChip(
                      label: Text(d),
                      selected: _description.text.trim() == d,
                      onSelected: (_) => setState(() => _description.text = d),
                    ),
                ],
              ),
            ],
            const SizedBox(height: ExpoGoSpacing.xl),
            FilledButton.icon(
              key: const Key('gasto-salvar'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(ExpoGoTouch.minHeight),
              ),
              onPressed: _valid ? _save : null,
              icon: const Icon(Icons.check_rounded),
              label: const Text('Salvar gasto'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Escolha entre "Expositor" e "Outro": dois cartões lado a lado, o
/// escolhido realçado (ícone, cor e contorno).
class _KindTile extends StatelessWidget {
  const _KindTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? ExpoGoColors.primarySoft : ExpoGoColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ExpoGoRadius.md),
          side: BorderSide(
            color: selected ? ExpoGoColors.primary : ExpoGoColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(ExpoGoRadius.md),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: ExpoGoSpacing.md),
            child: Column(
              children: [
                Icon(
                  icon,
                  color: selected ? ExpoGoColors.primary : ExpoGoColors.textSecondary,
                ),
                const SizedBox(height: ExpoGoSpacing.xs),
                Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: selected ? ExpoGoColors.primaryDark : ExpoGoColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// O expositor do gasto: "Escolher expositor" ou o escolhido, com "Trocar".
class _ExpositorField extends StatelessWidget {
  const _ExpositorField({required this.expositor, required this.onTap});

  final Place? expositor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chosen = expositor;
    return Material(
      color: ExpoGoColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        side: const BorderSide(color: ExpoGoColors.borderStrong),
      ),
      child: InkWell(
        key: const Key('gasto-expositor'),
        borderRadius: BorderRadius.circular(ExpoGoRadius.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(ExpoGoSpacing.md),
          child: Row(
            children: [
              if (chosen == null)
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: ExpoGoColors.primarySoft,
                    borderRadius: BorderRadius.circular(ExpoGoRadius.md),
                  ),
                  child: const Icon(Icons.storefront_outlined, color: ExpoGoColors.primary),
                )
              else
                PlaceBadge(place: chosen, size: 40),
              const SizedBox(width: ExpoGoSpacing.md),
              Expanded(
                child: Text(
                  chosen == null ? 'Escolher expositor' : chosen.displayName,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: chosen == null ? ExpoGoColors.primary : ExpoGoColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                chosen == null ? '' : 'Trocar',
                style: theme.textTheme.labelMedium?.copyWith(color: ExpoGoColors.primary),
              ),
              const Icon(Icons.chevron_right_rounded, color: ExpoGoColors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}
