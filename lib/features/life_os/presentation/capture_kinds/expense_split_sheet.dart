import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/expense_choices.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/expense_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/amount_reader.dart';
import 'package:solducci/models/split_type.dart';
import 'package:solducci/service/expense_split_rules.dart';

/// Who paid for an expense of the group, and who owes what. Amounts different
/// for each person stay in the full form.
class ExpenseSplitSheet extends StatefulWidget {
  final ExpenseChoices choices;
  final List<CaptureMember> members;
  final String me;
  final double? amount;

  const ExpenseSplitSheet._({
    required this.choices,
    required this.members,
    required this.me,
    required this.amount,
  });

  /// Null when closed without confirming.
  static Future<ExpenseChoices?> show(
    BuildContext context, {
    required ExpenseChoices choices,
    required List<CaptureMember> members,
    required String me,
    required double? amount,
  }) =>
      showModalBottomSheet<ExpenseChoices>(
        context: context,
        backgroundColor: const Color(0xFF18181B),
        isScrollControlled: true,
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        builder: (context) =>
            ExpenseSplitSheet._(choices: choices, members: members, me: me, amount: amount),
      );

  @override
  State<ExpenseSplitSheet> createState() => _ExpenseSplitSheetState();
}

class _ExpenseSplitSheetState extends State<ExpenseSplitSheet> {
  late String _payer = ExpenseRecipe.payer(widget.choices, widget.members, widget.me);
  late final _excluded = {
    for (final member in widget.members)
      if (widget.choices.excluded.contains(member.id)) member.id,
  };
  late SplitType _type = widget.choices.splitType;

  static final _color = CaptureKind.expense.color;

  String _name(CaptureMember member) => member.id == widget.me ? 'Io' : member.name;

  /// What each one has to pay in the end, to see it before sending.
  Map<String, double> get _shares => widget.amount == null
      ? const {}
      : ExpenseSplitRules.shares(
          amount: widget.amount!,
          splitType: _type,
          splitData: _excluded.isEmpty
              ? null
              : {
                  for (final member in widget.members)
                    member.id: _excluded.contains(member.id) ? 0 : 1,
                },
          paidBy: _payer,
          memberIds: [for (final member in widget.members) member.id],
        );

  void _toggle(String id) => setState(() {
        if (_excluded.remove(id)) return;
        // Somebody has to pay
        if (_excluded.length < widget.members.length - 1) _excluded.add(id);
      });

  void _confirm() => Navigator.of(context).pop(widget.choices.dividedBy(
        payerId: _payer == widget.me ? null : _payer,
        excluded: _type == SplitType.equal ? _excluded : const {},
        splitType: _type,
      ));

  @override
  Widget build(BuildContext context) {
    final shares = _shares;
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          _title('Chi ha pagato'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final member in widget.members)
                _choice(
                    _name(member), member.id == _payer, () => setState(() => _payer = member.id)),
            ],
          ),
          const SizedBox(height: 16),
          _title('Come si divide'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (type, label) in const [
                (SplitType.equal, 'Parti uguali'),
                (SplitType.lend, 'Presta'),
                (SplitType.offer, 'Offri'),
              ])
                _choice(label, type == _type, () => setState(() => _type = type)),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            switch (_type) {
              SplitType.lend => 'Chi ha pagato verrà rimborsato di tutto dagli altri.',
              SplitType.offer => 'Nessuno deve niente a chi ha pagato.',
              _ => 'Tocca un nome per escluderlo.',
            },
            style: const TextStyle(color: Colors.white60, fontSize: 12.5),
          ),
          for (final member in widget.members)
            if (_type == SplitType.equal)
              CheckboxListTile(
                key: ValueKey('sharer_${member.id}'),
                value: !_excluded.contains(member.id),
                onChanged: (_) => _toggle(member.id),
                activeColor: _color,
                contentPadding: EdgeInsets.zero,
                title: Text(_name(member), style: const TextStyle(color: Colors.white)),
                secondary: _share(shares[member.id]),
              )
            else if (_type == SplitType.lend && member.id != _payer)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_name(member), style: const TextStyle(color: Colors.white)),
                trailing: _share(shares[member.id]),
              ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _confirm,
            style: FilledButton.styleFrom(
              backgroundColor: _color,
              minimumSize: const Size.fromHeight(48),
            ),
            child: const Text('Fatto'),
          ),
        ],
      ),
    );
  }

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          text,
          style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
        ),
      );

  Widget _choice(String label, bool selected, VoidCallback onTap) => ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        materialTapTargetSize: MaterialTapTargetSize.padded,
        labelStyle: const TextStyle(color: Colors.white),
        checkmarkColor: Colors.white,
        backgroundColor: const Color(0xFF27272A),
        selectedColor: _color,
      );

  Widget? _share(double? amount) => amount == null
      ? null
      : Text(AmountReader.format(amount), style: const TextStyle(color: Colors.white70));
}
