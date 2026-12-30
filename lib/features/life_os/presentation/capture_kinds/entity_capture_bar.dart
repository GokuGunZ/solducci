import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/entity_draft.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/capture_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/event_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/expense_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/note_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/task_choices.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/amount_reader.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/link_reader.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/product_reader.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/task_reader.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/capture_chip.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/capture_list_sheet.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/capture_receipt_strip.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/event_chips.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/expense_chips.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/quantity_stepper.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/reading_text_controller.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/task_chain.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/task_chips.dart';
import 'package:solducci/theme/app_theme.dart';

/// The capture bar for everything but seeds: a text, and right above it a chip
/// for each thing that can be said about it. Stays ready for the next one.
///
/// Links leave the text for their chip. The quantities of the products stay
/// where they are written, underlined, and their chips only show them. So do
/// the amount and the day of an expense.
class EntityCaptureBar extends StatefulWidget {
  final CaptureController controller;
  final FocusNode focusNode;

  /// Puts chips and messages under the field, where there is no room above it.
  final bool below;

  /// Closes a chain of tasks.
  final VoidCallback? onDone;

  const EntityCaptureBar({
    super.key,
    required this.controller,
    required this.focusNode,
    this.below = false,
    this.onDone,
  });

  @override
  State<EntityCaptureBar> createState() => _EntityCaptureBarState();
}

class _EntityCaptureBarState extends State<EntityCaptureBar> {
  late final ReadingTextController _text;
  late List<String> _links = List.of(_controller.entity.links);
  late List<String> _ignored = List.of(_controller.entity.ignored);

  /// The text before and after each link left it, to put it back in its place.
  final Map<String, (String, String)> _cuts = {};
  late String _previous;
  bool _moving = false;
  String? _problem;

  /// The product whose quantity is being changed, by its place in the text.
  int? _editing;

  CaptureController get _controller => widget.controller;
  CaptureKind get _kind => _controller.kind;

  /// What is missing before it can be sent.
  String? get _missing => CaptureRecipe.problem(
        _text.text,
        EntityDraft(
          kind: _kind,
          links: _links,
          ignored: _ignored,
          expense: _controller.entity.expense,
          event: _controller.entity.event,
        ),
      );
  List<ProductMatch> get _products => ProductReader.read(_text.text, _ignored);
  EventReading get _event =>
      EventRecipe.read(_text.text, _ignored, _controller.entity.event, DateTime.now());
  List<TaskLine> get _tasks => TaskReader.read(_text.text, DateTime.now(), _ignored);
  ExpenseReading get _expense =>
      ExpenseRecipe.read(_text.text, _ignored, _controller.entity.expense, DateTime.now());

  @override
  void initState() {
    super.initState();
    _previous = _controller.draft.text;
    _text = ReadingTextController(
      color: _kind.color,
      read: () => switch (_kind) {
        CaptureKind.product => [
            for (final product in _products)
              if (product.hasQuantity)
                TextRange(start: product.quantityStart, end: product.quantityEnd),
          ],
        CaptureKind.expense || CaptureKind.income => [
            for (final amount in _expense.amounts) TextRange(start: amount.start, end: amount.end),
            if (_expense.date case final date?) TextRange(start: date.start, end: date.end),
          ],
        CaptureKind.event => _momentRanges(),
        CaptureKind.task => [
            for (final task in _tasks)
              if (task.due case final due?) TextRange(start: due.start, end: due.end),
          ],
        _ => const [],
      },
    )
      ..value = TextEditingValue(
        text: _previous,
        selection: TextSelection.collapsed(offset: _previous.length),
      )
      ..addListener(_changed);
    // A text started as something else may already hold a link
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _takeLinks(all: true);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  // --- Reading the text ----------------------------------------------------

  void _changed() {
    if (_moving) return;
    final before = _previous;
    final now = _text.text;
    _previous = now;
    _takeLinks(typedFrom: before);
    if (now == before) return; // only the cursor
    _ignored = _ignored.where(_text.text.contains).toList();
    setState(() {
      _problem = null;
      _editing = null;
    });
    _report();
  }

  /// Moves finished links to their chips: pasted ones at once, written ones
  /// when a space follows, or [all] of them when there is nothing more to wait for.
  void _takeLinks({bool all = false, String? typedFrom}) {
    if (_controller.isStoring || _kind != CaptureKind.resource) return;
    final inserted = typedFrom == null ? null : _inserted(typedFrom, _text.text);
    final composing = _text.value.composing;
    var pastedUntil = inserted == null || inserted.length < 2 ? -1 : inserted.end;
    var moved = false;
    while (true) {
      final text = _text.text;
      final match = LinkReader.find(text).where((m) {
        if (_ignored.contains(m.raw)) return false;
        if (all) return true;
        final followed = text.substring(m.end).contains(RegExp(r'\s'));
        final pasted = inserted != null && inserted.start <= m.start && m.end <= pastedUntil;
        final beingWritten =
            composing.isValid && composing.start < m.end && composing.end > m.start;
        return (followed || pasted) && !beingWritten;
      }).firstOrNull;
      if (match == null) break;
      moved = true;
      _move(match);
      pastedUntil -= text.length - _text.text.length;
    }
    if (!moved) return;
    HapticFeedback.lightImpact();
    setState(() => _problem = null);
    _report();
  }

  void _move(LinkMatch match) {
    final text = _text.text;
    final left = LinkReader.cut(text, match.start, match.end);
    final cursor = _text.selection.isValid ? _text.selection.extentOffset : text.length;
    final moved = cursor <= match.start
        ? cursor
        : math.max(match.start, cursor - (text.length - left.length));
    _set(left, moved);
    if (_links.contains(match.raw)) return;
    _links.add(match.raw);
    _cuts[match.raw] = (text, left);
  }

  /// What was written between two texts, as a range of the second.
  static ({int start, int end, int length}) _inserted(String before, String now) {
    final shorter = math.min(before.length, now.length);
    var start = 0;
    while (start < shorter && before[start] == now[start]) {
      start++;
    }
    var tail = 0;
    while (
        tail < shorter - start && before[before.length - 1 - tail] == now[now.length - 1 - tail]) {
      tail++;
    }
    return (start: start, end: now.length - tail, length: now.length - tail - start);
  }

  void _set(String text, int cursor) {
    _moving = true;
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: cursor.clamp(0, text.length)),
    );
    _moving = false;
    _previous = text;
  }

  void _report() => _controller.entityChanged(text: _text.text, links: _links, ignored: _ignored);

  // --- Actions --------------------------------------------------------------

  /// "It is ordinary text": back where it was, and there it stays.
  void _putBack(String link) {
    if (_controller.isStoring) return;
    final cut = _cuts.remove(link);
    final text = _text.text;
    final restored = cut != null && cut.$2 == text
        ? cut.$1
        : text.isEmpty || text.endsWith(' ') || text.endsWith('\n')
            ? '$text$link'
            : '$text $link';
    setState(() {
      _links = _links.where((l) => l != link).toList();
      _ignored = [..._ignored, link];
      _problem = null;
    });
    _set(restored, restored.length);
    _report();
    widget.focusNode.requestFocus();
  }

  Future<void> _paste() async {
    final pasted = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
    if (!mounted || _controller.isStoring) return;
    if (LinkReader.find(pasted).isEmpty) {
      setState(() => _problem = 'Negli appunti non c\'è un link.');
      return;
    }
    // Refused earlier, asked for now
    _ignored = _ignored.where((raw) => !pasted.contains(raw)).toList();
    final text = _text.text;
    final gap = text.isEmpty || text.endsWith(' ') || text.endsWith('\n') ? '' : ' ';
    _text.value = TextEditingValue(
      text: '$text$gap$pasted',
      selection: TextSelection.collapsed(offset: text.length + gap.length + pasted.length),
    );
    widget.focusNode.requestFocus();
  }

  void _describe() {
    if (_controller.isStoring) return;
    final text = '${_text.text}\n';
    _text.value =
        TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
    widget.focusNode.requestFocus();
  }

  /// Writes the quantity in the text, the only place where it is kept.
  void _setAmount(ProductMatch product, double quantity, String? unit) {
    if (_controller.isStoring) return;
    HapticFeedback.selectionClick();
    final written = ProductReader.write(product.name, quantity, unit);
    final text = _text.text.replaceRange(product.start, product.end, written);
    setState(() => _problem = null);
    _set(text, text.length);
    _report();
  }

  /// "It is ordinary text": it stays there, and is no longer read.
  void _ignore(String raw) {
    if (_controller.isStoring) return;
    setState(() {
      _ignored = [..._ignored, raw];
      _problem = null;
    });
    _report();
  }

  /// Among several numbers this is the amount: the others are ordinary text.
  void _pickAmount(AmountMatch amount) {
    if (_controller.isStoring) return;
    HapticFeedback.selectionClick();
    setState(() {
      _ignored = [
        ..._ignored,
        for (final other in _expense.amounts)
          if (other.raw != amount.raw) other.raw,
      ];
      _problem = null;
    });
    _report();
  }

  /// A day chosen by hand takes the place of the one written, if any.
  void _pickDay(DateTime? day) {
    if (_controller.isStoring) return;
    final written = _expense.date;
    if (day != null && written != null) {
      final text = LinkReader.cut(_text.text, written.start, written.end);
      _set(text, text.length);
      _report();
    }
    _controller.chooseForExpense(_controller.entity.expense.copyWith(day: () => day));
  }

  /// What says when the event is, in the order of the text.
  List<TextRange> _momentRanges() {
    final event = _event;
    return [
      if (event.writtenDay case final day?) TextRange(start: day.start, end: day.end),
      if (event.writtenTime case final time?) TextRange(start: time.start, end: time.end),
    ]..sort((a, b) => a.start.compareTo(b.start));
  }

  /// A day or an hour chosen by hand takes the place of the one written.
  void _pickMoment({DateTime? day, int? time}) {
    if (_controller.isStoring) return;
    final event = _event;
    final written = day != null
        ? (event.writtenDay?.start, event.writtenDay?.end)
        : (event.writtenTime?.start, event.writtenTime?.end);
    if (written case (final int start, final int end)) {
      final text = LinkReader.cut(_text.text, start, end);
      _set(text, text.length);
      _report();
    }
    setState(() => _problem = null);
    _controller.chooseForEvent(_controller.entity.event.copyWith(
      day: day == null ? null : () => day,
      time: time == null ? null : () => time,
    ));
  }

  /// As above, for the deadline of a task.
  void _pickDue(DateTime? day) {
    if (_controller.isStoring) return;
    final written = [
      for (final task in _tasks)
        if (task.due case final due?) due,
    ];
    if (written.length == 1) {
      final text = LinkReader.cut(_text.text, written.single.start, written.single.end);
      _set(text, text.length);
      _report();
    }
    _controller.chooseForTask(_controller.entity.task.copyWith(due: () => day));
  }

  Future<void> _chooseList() async {
    if (_controller.isStoring) return;
    final list = await CaptureListSheet.show(context, _controller);
    if (list != null) await _controller.chooseList(list);
    if (mounted) widget.focusNode.requestFocus();
  }

  Future<void> _submit() async {
    if (_controller.isStoring) return;
    _takeLinks(all: true);
    if (_missing case final missing?) {
      setState(() => _problem = missing);
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() => _editing = null);
    _report();
    if (!await _controller.storeEntity() || !mounted) return;
    setState(() {
      _links = [];
      _ignored = [];
      _cuts.clear();
      _problem = null;
    });
    _set('', 0);
  }

  // --- Layout ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_controller, widget.focusNode]),
      builder: (context, _) {
        final receipt = _controller.receipt;
        final failure = _controller.entityFailure;
        final problem = _problem ?? failure;
        final parts = [
          if (receipt != null) CaptureReceiptStrip(controller: _controller, receipt: receipt),
          if (problem != null) _buildProblem(problem, canRetry: _problem == null),
          if (_kind == CaptureKind.task && _controller.tasks.isNotEmpty)
            TaskChain(
              controller: _controller,
              onBack: widget.focusNode.requestFocus,
              onDone: widget.onDone,
            ),
          if (_controller.entity.task.parent case final parent? when _kind == CaptureKind.task)
            _buildInside(parent),
          _buildChips(),
          _buildField(),
        ];
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: widget.below ? parts.reversed.toList() : parts,
        );
      },
    );
  }

  Widget _buildProblem(String text, {required bool canRetry}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Color.alphaBlend(AppTheme.error.withOpacity(0.15), const Color(0xFF18181B)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.error.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(text, style: const TextStyle(color: AppTheme.error, fontSize: 12)),
            ),
          ),
          if (canRetry)
            TextButton(
              onPressed: _submit,
              child: const Text('Riprova', style: TextStyle(color: Colors.white, fontSize: 12)),
            ),
        ],
      ),
    );
  }

  /// Where the next tasks go, until it is taken away.
  Widget _buildInside(TaskParent parent) => Align(
        alignment: Alignment.centerLeft,
        child: CaptureChip(
          key: const Key('task_parent_chip'),
          icon: Icons.subdirectory_arrow_right_rounded,
          label: 'Dentro: ${parent.title}',
          description: 'Le prossime vanno dentro ${parent.title}',
          state: CaptureChipState.filled,
          color: _kind.color,
          onRemove: () =>
              _controller.chooseForTask(_controller.entity.task.copyWith(parent: () => null)),
          removeTooltip: 'Aggiungi fuori da ${parent.title}',
        ),
      );

  Widget _buildChips() {
    final color = _kind.color;
    if (_kind == CaptureKind.task) {
      return TaskChips(
        controller: _controller,
        lines: _tasks,
        listChip: _buildListChip(color, _controller.entity.list != null),
        onDue: _pickDue,
        onIgnore: _ignore,
        onBack: widget.focusNode.requestFocus,
      );
    }
    if (_kind == CaptureKind.event) {
      return EventChips(
        controller: _controller,
        reading: _event,
        needed: _problem != null,
        onDay: (day) => _pickMoment(day: day),
        onTime: (time) => _pickMoment(time: time),
        onIgnore: _ignore,
        onBack: widget.focusNode.requestFocus,
      );
    }
    if (_kind.isMovement) {
      final reading = _expense;
      return ExpenseChips(
        controller: _controller,
        reading: reading,
        amountNeeded: _problem != null,
        onAmount: _pickAmount,
        onIgnore: _ignore,
        onDay: _pickDay,
        onBack: widget.focusNode.requestFocus,
      );
    }
    final products = _kind == CaptureKind.product ? _products : const <ProductMatch>[];
    if (_editing case final i? when i < products.length) {
      final product = products[i];
      return QuantityStepper(
        product: product,
        color: color,
        onChanged: (quantity, unit) => _setAmount(product, quantity, unit),
        onDone: () => setState(() => _editing = null),
      );
    }
    final list = _controller.captureList;
    final chosen = _controller.entity.list != null;
    return SingleChildScrollView(
      key: const Key('capture_chips'),
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 8,
        children: [
          for (final link in _links)
            _Arriving(
              key: ValueKey('link:$link'),
              child: CaptureChip(
                icon: Icons.link_rounded,
                label: LinkReader.display(link),
                description: 'Link ${LinkReader.display(link)}',
                state: CaptureChipState.filled,
                color: color,
                onRemove: () => _putBack(link),
                removeTooltip: 'Rimetti nel testo ${LinkReader.display(link)}',
              ),
            ),
          if (_kind == CaptureKind.resource && _links.isEmpty)
            CaptureChip(
              key: const Key('link_chip_empty'),
              icon: Icons.link_off_rounded,
              label: 'Nessun link',
              description: 'Link, vuoto. Tocca per incollare',
              state: _problem != null && _missing != null
                  ? CaptureChipState.needed
                  : CaptureChipState.empty,
              color: color,
              onTap: _paste,
            ),
          _buildListChip(color, chosen),
          if (list == null && _controller.listsStatus == LoadStatus.failed)
            TextButton(onPressed: _controller.reloadLists, child: const Text('Riprova')),
          for (final (i, product) in products.indexed) _buildProductChip(i, product),
          if (_kind == CaptureKind.resource && !_text.text.contains('\n'))
            CaptureChip(
              key: const Key('add_description'),
              icon: Icons.notes_rounded,
              label: '+ Descrizione',
              description: 'Aggiungi una descrizione',
              state: CaptureChipState.empty,
              color: color,
              onTap: _describe,
            ),
        ],
      ),
    );
  }

  Widget _buildProductChip(int index, ProductMatch product) {
    final amount = ProductReader.amount(product.quantity, product.unit);
    final there = _controller.isToBuy(product.name);
    return CaptureChip(
      key: ValueKey('product_chip_$index'),
      icon: there ? Icons.playlist_add_check_rounded : _kind.icon,
      label: '${NoteRecipe.shorten(product.name, 16)} $amount${there ? ' · già in lista' : ''}',
      description: '${product.name}, quantità ${ProductReader.number(product.quantity)}'
          '${product.unit == null ? '' : ' ${product.unit}'}'
          '${there ? ', già in lista' : ''}. Tocca per cambiare',
      state: product.hasQuantity ? CaptureChipState.filled : CaptureChipState.preset,
      color: _kind.color,
      onTap: () => setState(() => _editing = index),
      onRemove: product.hasQuantity ? () => _ignore(product.raw) : null,
      removeTooltip: 'Il numero fa parte del nome: ${product.raw}',
    );
  }

  Widget _buildListChip(Color color, bool chosen) {
    final list = _controller.captureList;
    final (label, description) = switch (list) {
      CaptureList.noFolder => ('Nessuna cartella', 'Cartella, nessuna. Tocca per scegliere'),
      _ when _kind.hasFolder => (
          '${list!.id == null ? 'Nuova: ' : ''}${list.title}',
          '${list.id == null ? 'Nuova cartella' : 'Cartella'} ${list.title}'
              '${chosen ? '' : ', predefinita'}',
        ),
      null when _controller.listsStatus == LoadStatus.loading => ('Lista…', 'Carico le liste'),
      null => ('Liste non disponibili', 'Liste non disponibili. Tocca per scegliere'),
      _ when list.id == null => ('Nuova: ${list.title}', 'Nuova lista ${list.title}'),
      _ => (list.title, 'Lista ${list.title}${chosen ? '' : ', predefinita'}'),
    };
    return CaptureChip(
      key: const Key('list_chip'),
      icon: list == null && _controller.listsStatus == LoadStatus.failed
          ? Icons.cloud_off_rounded
          : Icons.folder_outlined,
      label: label,
      description: description,
      state: list == null || list == CaptureList.noFolder
          ? CaptureChipState.empty
          : chosen
              ? CaptureChipState.filled
              : CaptureChipState.preset,
      color: color,
      onTap: _chooseList,
    );
  }

  bool get _writesLines => _kind == CaptureKind.note;

  String get _hint => switch (_kind) {
        CaptureKind.task => _controller.entity.task.parent != null
            ? 'Sottotask'
            : _controller.tasks.isEmpty
                ? 'Chiamare Marco domani'
                : 'Prossima task',
        CaptureKind.product => 'latte, 2 uova, 500 g farina',
        CaptureKind.expense => '12,50 pizza',
        CaptureKind.income => '1200 stipendio',
        CaptureKind.event => 'Cena con Marco venerdì alle 20:30',
        CaptureKind.note => 'Titolo, poi a capo il testo',
        CaptureKind.asterisk => 'Di cosa bisogna parlare?',
        _ => _links.isEmpty ? 'Incolla un link o scrivi un titolo' : 'Titolo',
      };

  Widget _buildField() {
    final color = _kind.color;
    final focused = widget.focusNode.hasFocus;
    return Container(
      key: const ValueKey('entity_capture_container'),
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF18181B),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: focused ? color : Colors.white12, width: 1.2),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _text,
              focusNode: widget.focusNode,
              autofocus: true,
              minLines: 1,
              maxLines: 6,
              // As in the seed bar: the send key always sends. Not in a note, made of lines
              keyboardType: _writesLines ? TextInputType.multiline : TextInputType.text,
              textInputAction: _writesLines ? TextInputAction.newline : TextInputAction.send,
              textCapitalization:
                  _writesLines ? TextCapitalization.sentences : TextCapitalization.none,
              // Read-only would close the keyboard at every send
              inputFormatters: [
                TextInputFormatter.withFunction((old, now) => _controller.isStoring ? old : now),
              ],
              onEditingComplete: () {},
              onSubmitted: _writesLines ? null : (_) => _submit(),
              style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4),
              decoration: InputDecoration(
                hintText: _hint,
                hintStyle: const TextStyle(color: Colors.white30, fontSize: 14),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
              ),
            ),
          ),
          const SizedBox(width: 6),
          if (_controller.isStoring)
            SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            )
          else
            Opacity(
              opacity: _missing != null ? 0.4 : 1,
              child: IconButton(
                key: const Key('entity_send'),
                onPressed: _submit,
                tooltip: 'Salva ${_kind.label}',
                icon: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(color: color.withOpacity(0.2), shape: BoxShape.circle),
                  child: Icon(Icons.arrow_upward_rounded, color: color, size: 20),
                ),
                style: IconButton.styleFrom(
                  fixedSize: const Size.square(44),
                  minimumSize: const Size.square(44),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: EdgeInsets.zero,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A chip that has just been read in the text comes up from it.
class _Arriving extends StatelessWidget {
  final Widget child;
  const _Arriving({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 16 * (1 - t)), child: child),
      ),
      child: child,
    );
  }
}
