import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/expense_choices.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/expense_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/income_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/amount_reader.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/capture_chip.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/expense_split_sheet.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/models/income_category.dart';
import 'package:solducci/models/split_type.dart';
import 'package:solducci/service/expense_split_rules.dart';

enum _Choosing { category, day, wallet }

/// Everything about an expense beyond its text: how much, what for, when, from
/// which wallet and, in a group, between whom. Of an income, all but the last. Nothing is decided out of sight.
class ExpenseChips extends StatefulWidget {
  final CaptureController controller;
  final ExpenseReading reading;

  /// After trying to send without an amount.
  final bool amountNeeded;

  /// Among several numbers, the one paid.
  final ValueChanged<AmountMatch> onAmount;

  /// This piece of the text is ordinary text.
  final ValueChanged<String> onIgnore;

  /// Null goes back to what the text says.
  final ValueChanged<DateTime?> onDay;

  /// After a sheet, which takes the keyboard away.
  final VoidCallback onBack;

  const ExpenseChips({
    super.key,
    required this.controller,
    required this.reading,
    required this.amountNeeded,
    required this.onAmount,
    required this.onIgnore,
    required this.onDay,
    required this.onBack,
  });

  @override
  State<ExpenseChips> createState() => _ExpenseChipsState();
}

class _ExpenseChipsState extends State<ExpenseChips> {
  _Choosing? _choosing;

  CaptureController get _controller => widget.controller;
  ExpenseReading get _reading => widget.reading;
  ExpenseChoices get _choices => _controller.entity.expense;
  ExpenseSurroundings? get _around => _controller.surroundings;
  bool get _isIncome => _controller.kind == CaptureKind.income;
  Color get _color => _controller.kind.color;

  void _choose(ExpenseChoices choices) {
    setState(() => _choosing = null);
    _controller.chooseForExpense(choices);
  }

  void _chooseDay(DateTime? day) {
    setState(() => _choosing = null);
    widget.onDay(day);
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _reading.day.isAfter(now) ? now : _reading.day,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (!mounted) return;
    if (day != null) _chooseDay(day);
    widget.onBack();
  }

  Future<void> _divide() async {
    final choices = await ExpenseSplitSheet.show(
      context,
      choices: _choices,
      members: _around!.members!,
      me: _controller.userId!,
      amount: _reading.amount,
    );
    if (!mounted) return;
    if (choices != null) _choose(choices);
    widget.onBack();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      // Its own position for each row
      key: ValueKey('capture_chips_${_choosing?.name}'),
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 8,
        children: switch (_choosing) {
          null => _buildChips(),
          _Choosing.category => _buildCategories(),
          _Choosing.day => _buildDays(),
          _Choosing.wallet => _buildWallets(),
        },
      ),
    );
  }

  List<Widget> _buildChips() => [
        ..._buildAmounts(),
        _buildCategory(),
        _buildDay(),
        if (_controller.groupId != null && !_isIncome) _buildSplit(),
        if (_paysMe) _buildWallet(),
      ];

  // --- What is known ----------------------------------------------------------

  List<Widget> _buildAmounts() {
    final amounts = _reading.amounts;
    if (amounts.isEmpty) {
      return [
        CaptureChip(
          key: const Key('amount_chip_empty'),
          icon: Icons.euro_rounded,
          label: 'Importo',
          description: 'Importo, vuoto. Scrivilo nel testo',
          state: widget.amountNeeded ? CaptureChipState.needed : CaptureChipState.empty,
          color: _color,
          onTap: widget.onBack,
        ),
      ];
    }
    final clear = amounts.length == 1;
    return [
      for (final (i, amount) in amounts.indexed)
        CaptureChip(
          key: ValueKey('amount_chip_$i'),
          icon: Icons.euro_rounded,
          label: '${AmountReader.format(amount.value)}${clear ? '' : '?'}',
          description: clear
              ? 'Importo ${AmountReader.format(amount.value)}'
              : 'Importo da scegliere: ${AmountReader.format(amount.value)}',
          state: clear ? CaptureChipState.filled : CaptureChipState.needed,
          color: _color,
          onTap: clear ? null : () => widget.onAmount(amount),
          onRemove: clear ? () => widget.onIgnore(amount.raw) : null,
          removeTooltip: 'Non è l\'importo: ${amount.raw}',
        ),
    ];
  }

  Widget _buildCategory() {
    if (_isIncome) {
      final category = IncomeRecipe.category(_reading, _choices, _around);
      return _categoryChip(category.label, category.icon, _choices.incomeCategory == null);
    }
    final category = ExpenseRecipe.category(_reading, _choices, _around);
    return _categoryChip(category.label, _categoryIcon(category), _choices.category == null);
  }

  Widget _categoryChip(String label, IconData icon, bool usual) => CaptureChip(
        key: const Key('category_chip'),
        icon: icon,
        label: label,
        description: 'Categoria $label${usual ? ', predefinita' : ''}. Tocca per cambiare',
        state: usual ? CaptureChipState.preset : CaptureChipState.filled,
        color: _color,
        onTap: () => setState(() => _choosing = _Choosing.category),
      );

  Widget _buildDay() {
    final read = _reading.date;
    final chosen = _choices.day != null;
    final label = _dayLabel(_reading.day);
    return CaptureChip(
      key: const Key('day_chip'),
      icon: Icons.event_rounded,
      label: label,
      description: 'Data: $label${chosen || read != null ? '' : ', predefinita'}. '
          'Tocca per cambiare',
      state: chosen || read != null ? CaptureChipState.filled : CaptureChipState.preset,
      color: _color,
      onTap: () => setState(() => _choosing = _Choosing.day),
      onRemove: read != null
          ? () => widget.onIgnore(read.raw)
          : chosen
              ? () => _chooseDay(null)
              : null,
      removeTooltip: read != null ? 'Non è la data: ${read.raw}' : 'Torna a oggi',
    );
  }

  bool get _loading => _around == null;

  bool get _paysMe {
    if (_controller.groupId == null || _isIncome) return true;
    final members = _around?.members;
    final me = _controller.userId!;
    return members == null || ExpenseRecipe.payer(_choices, members, me) == me;
  }

  Widget _buildWallet() {
    final wallets = _around?.wallets;
    final wallet = _around?.wallet(_choices.walletId);
    if (wallets == null) {
      return CaptureChip(
        key: const Key('wallet_chip'),
        icon: _loading ? Icons.account_balance_wallet_outlined : Icons.cloud_off_rounded,
        label: _loading ? 'Portafoglio…' : 'Portafogli non disponibili',
        description: _loading
            ? 'Carico i portafogli'
            : 'Portafogli non disponibili: ${_isIncome ? 'l\'entrata' : 'la spesa'} si salva senza. Tocca per riprovare',
        state: CaptureChipState.empty,
        color: _color,
        onTap: _loading ? null : _controller.reloadLists,
      );
    }
    final usual = _choices.walletId == null;
    return CaptureChip(
      key: const Key('wallet_chip'),
      icon: Icons.account_balance_wallet_outlined,
      label: wallet?.name ?? 'Nessun portafoglio',
      description: wallet == null
          ? 'Nessun portafoglio'
          : 'Portafoglio ${wallet.name}${usual ? ', predefinito' : ''}. Tocca per cambiare',
      state: wallet == null
          ? CaptureChipState.empty
          : usual
              ? CaptureChipState.preset
              : CaptureChipState.filled,
      color: _color,
      onTap: wallets.isEmpty ? null : () => setState(() => _choosing = _Choosing.wallet),
    );
  }

  Widget _buildSplit() {
    final members = _around?.members;
    if (members == null) {
      return CaptureChip(
        key: const Key('split_chip'),
        icon: _loading ? Icons.group_outlined : Icons.cloud_off_rounded,
        label: _loading ? 'Divisione…' : 'Membri non disponibili',
        description: _loading
            ? 'Carico i membri del gruppo'
            : 'Membri non disponibili: la spesa non può partire. Tocca per riprovare',
        state: _loading ? CaptureChipState.empty : CaptureChipState.needed,
        color: _color,
        onTap: _loading ? null : _controller.reloadLists,
      );
    }
    final me = _controller.userId!;
    final payer = ExpenseRecipe.payer(_choices, members, me);
    final name = payer == me ? 'Io' : members.firstWhere((m) => m.id == payer).name;
    final how = switch (_choices.splitType) {
      SplitType.lend => 'presta',
      SplitType.offer => 'offre',
      _ => _equally(members, me),
    };
    final untouched = _choices.payerId == null &&
        _choices.excluded.isEmpty &&
        _choices.splitType == SplitType.equal;
    return CaptureChip(
      key: const Key('split_chip'),
      icon: Icons.group_outlined,
      label: '$name · $how',
      description: 'Paga $name, $how${untouched ? ', predefinito' : ''}. Tocca per cambiare',
      state: untouched ? CaptureChipState.preset : CaptureChipState.filled,
      color: _color,
      onTap: _divide,
    );
  }

  String _equally(List<CaptureMember> members, String me) {
    final sharers = ExpenseRecipe.sharers(_choices, members);
    final amount = _reading.amount;
    if (amount == null || sharers.isEmpty) return 'in ${sharers.length}';
    final shares = ExpenseSplitRules.equalShares(amount, sharers);
    return 'in ${sharers.length} · ${AmountReader.format(shares[me] ?? shares.values.first)}';
  }

  // --- Choosing, in the place of the chips so that the keyboard stays open -------

  Widget _back() => IconButton(
        onPressed: () => setState(() => _choosing = null),
        tooltip: 'Indietro',
        icon: const Icon(Icons.chevron_left_rounded, color: Colors.white),
        style: IconButton.styleFrom(backgroundColor: const Color(0xFF18181B)),
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        padding: EdgeInsets.zero,
      );

  Widget _option(String label, IconData icon, bool selected, VoidCallback onTap) => CaptureChip(
        icon: icon,
        label: label,
        description: selected ? '$label, scelto' : label,
        state: selected ? CaptureChipState.filled : CaptureChipState.preset,
        color: _color,
        onTap: onTap,
      );

  List<Widget> _buildCategories() {
    if (_isIncome) {
      final now = IncomeRecipe.category(_reading, _choices, _around);
      return [
        _back(),
        for (final category in IncomeCategory.values)
          _option(category.label, category.icon, category == now,
              () => _choose(_choices.copyWith(incomeCategory: category))),
      ];
    }
    final now = ExpenseRecipe.category(_reading, _choices, _around);
    return [
      _back(),
      for (final category in Tipologia.values)
        // It needs assets and quantities: only in the full form
        if (category != Tipologia.investimento)
          _option(category.label, _categoryIcon(category), category == now,
              () => _choose(_choices.copyWith(category: category))),
    ];
  }

  List<Widget> _buildDays() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final day = _reading.day;
    return [
      _back(),
      _option('Oggi', Icons.today_rounded, day == today, () => _chooseDay(today)),
      _option('Ieri', Icons.history_rounded, day == yesterday, () => _chooseDay(yesterday)),
      _option(
          'Altro giorno', Icons.calendar_month_rounded, day != today && day != yesterday, _pickDay),
    ];
  }

  List<Widget> _buildWallets() {
    final now = _around?.wallet(_choices.walletId);
    return [
      _back(),
      for (final wallet in _around?.wallets ?? const <CaptureWallet>[])
        _option(wallet.name, Icons.account_balance_wallet_outlined, wallet.id == now?.id,
            () => _choose(_choices.copyWith(walletId: wallet.id))),
      _option('Nessuno', Icons.money_off_rounded, now == null,
          () => _choose(_choices.copyWith(walletId: ExpenseChoices.noWallet))),
    ];
  }

  static String _dayLabel(DateTime day) {
    final now = DateTime.now();
    if (day == DateTime(now.year, now.month, now.day)) return 'Oggi';
    if (day == DateTime(now.year, now.month, now.day - 1)) return 'Ieri';
    return '${day.day}/${day.month}${day.year == now.year ? '' : '/${day.year}'}';
  }

  static IconData _categoryIcon(Tipologia category) => switch (category) {
        Tipologia.affitto => Icons.home_outlined,
        Tipologia.cibo => Icons.local_grocery_store_outlined,
        Tipologia.utenze => Icons.bolt_outlined,
        Tipologia.prodottiCasa => Icons.cleaning_services_outlined,
        Tipologia.ristorante => Icons.restaurant_rounded,
        Tipologia.tempoLibero => Icons.sports_esports_outlined,
        Tipologia.altro => Icons.category_outlined,
        Tipologia.investimento => Icons.trending_up_rounded,
      };
}
