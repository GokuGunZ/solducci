import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/life_os/domain/capture/capture_preview.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/collection_match.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/collection_schema.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';

/// One symbol of the bar above the keyboard.
class CaptureSymbol {
  final String symbol;
  final String? _help;

  /// What it does here; by default, in a capture.
  String get help => _help ?? LifeOsSymbol.of(symbol).does;

  /// Written at the start of the line rather than at the cursor.
  final bool atLineStart;

  const CaptureSymbol(this.symbol, {String? help, this.atLineStart = false}) : _help = help;
}

/// Edits of the capture text made by the symbol bar and the chips. Pure.
class CaptureSymbols {
  const CaptureSymbols._();

  static const all = [
    CaptureSymbol('@'),
    CaptureSymbol('#'),
    CaptureSymbol('<'),
    CaptureSymbol('!'),
    CaptureSymbol('~'),
    CaptureSymbol('?', atLineStart: true),
    CaptureSymbol('=', atLineStart: true),
    CaptureSymbol('[ ]', atLineStart: true),
    CaptureSymbol('^'),
  ];

  /// In a title, which has no lines of its own.
  static final title = [
    for (final s in all)
      if (!s.atLineStart) s,
  ];

  /// The same symbols in a search, where they filter.
  static const search = [
    CaptureSymbol('@', help: 'Dentro a: @Solducci. @~ collegati, @! bloccati da'),
    CaptureSymbol('<', help: 'Membri di una collezione: <Moduli'),
    CaptureSymbol('#', help: 'Stato, proprietà o etichetta: #InCorso, #Priorità:Alta'),
    CaptureSymbol('!', help: 'Natura: !idea, !progetto'),
    CaptureSymbol('~', help: 'Postura: ~esplorazione, ~esecuzione'),
    CaptureSymbol('?', help: 'Domande aperte'),
    CaptureSymbol('=', help: 'Decisioni'),
    CaptureSymbol('[ ]', help: 'Task da fare; [x] quelli fatti'),
    CaptureSymbol('"', help: 'Fonti; "due parole" cerca il testo esatto'),
    CaptureSymbol('^', help: 'Scadenza entro: ^ven, ^2027-01'),
  ];

  /// [value] with [symbol] written: at the cursor (after a space when needed)
  /// or, for line symbols, at the start of the cursor's line.
  static TextEditingValue insert(TextEditingValue value, CaptureSymbol symbol) {
    final text = value.text;
    final selection = value.selection;
    final cursor = selection.isValid ? selection.start.clamp(0, text.length) : text.length;
    final end = selection.isValid ? selection.end.clamp(0, text.length) : text.length;

    if (symbol.atLineStart) {
      var lineStart = text.lastIndexOf('\n', cursor == 0 ? 0 : cursor - 1);
      lineStart = cursor == 0 ? 0 : lineStart + 1;
      var at = lineStart;
      while (at < text.length && (text[at] == ' ' || text[at] == '\t')) {
        at++;
      }
      final insert = symbol.symbol == '[ ]' ? '[ ] ' : symbol.symbol;
      final updated = text.replaceRange(at, at, insert);
      final newCursor = (end >= at ? end : at) + insert.length;
      return TextEditingValue(
        text: updated,
        selection: TextSelection.collapsed(offset: newCursor),
      );
    }

    final needsSpace = cursor > 0 && !const [' ', '\n', '\t', '('].contains(text[cursor - 1]);
    final insert = '${needsSpace ? ' ' : ''}${symbol.symbol}';
    final updated = text.replaceRange(cursor, end, insert);
    return TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: cursor + insert.length),
    );
  }

  /// [value] with a new line at the cursor, in place of what is selected. It
  /// starts as deep as the line it leaves, to go on with children and sub-tasks.
  static TextEditingValue newLine(TextEditingValue value) {
    final text = value.text;
    final selection = value.selection;
    final start = selection.isValid ? selection.start.clamp(0, text.length) : text.length;
    final end = selection.isValid ? selection.end.clamp(0, text.length) : text.length;
    final before = text.substring(0, start);
    final line = before.substring(before.lastIndexOf('\n') + 1);
    final insert = '\n${RegExp(r'^[ \t]*').stringMatch(line)!}';
    return TextEditingValue(
      text: text.replaceRange(start, end, insert),
      selection: TextSelection.collapsed(offset: start + insert.length),
    );
  }

  /// [value] with the line of the cursor, or every line selected, one step (two
  /// spaces) further right. Cursor and selection stay on the same characters.
  static TextEditingValue indent(TextEditingValue value) {
    const step = '  ';
    final text = value.text;
    final selection =
        value.selection.isValid ? value.selection : TextSelection.collapsed(offset: text.length);
    final starts = [selection.start == 0 ? 0 : text.lastIndexOf('\n', selection.start - 1) + 1];
    // A line the selection only reaches the start of has nothing selected
    for (var i = selection.start; i < selection.end - 1; i++) {
      if (text[i] == '\n') starts.add(i + 1);
    }
    var out = text;
    for (final at in starts.reversed) {
      out = out.replaceRange(at, at, step);
    }
    int shift(int offset) => offset + step.length * starts.where((at) => at <= offset).length;
    return TextEditingValue(
      text: out,
      selection: TextSelection(
        baseOffset: shift(selection.baseOffset),
        extentOffset: shift(selection.extentOffset),
      ),
    );
  }

  /// [value] with [lines] added at the end, each on its own line; the
  /// cursor goes after the first `:` added, ready for its value.
  static TextEditingValue appendLines(TextEditingValue value, List<String> lines) {
    if (lines.isEmpty) return value;
    final text = value.text;
    final prefix = text.isEmpty || text.endsWith('\n') ? '' : '\n';
    final added = '$prefix${lines.join('\n')}';
    return TextEditingValue(
      text: '$text$added',
      selection: TextSelection.collapsed(offset: text.length + prefix.length + lines.first.length),
    );
  }

  /// The collection named by the first `<` of [text], among [collections],
  /// when exactly one has that title and it has a schema; with the capture
  /// lines of its fields not written yet. One already [chosen] comes first.
  static ({LifeEntity collection, List<String> lines})? schemaLinesFor(
    String text,
    List<LifeEntity> collections, {
    LifeEntity? chosen,
  }) {
    final reading = CaptureReader.read(text);
    final ref = reading.collections.firstOrNull;
    if (ref == null && chosen == null) return null;
    final matches = chosen != null ? [chosen] : CollectionMatch.named(ref!.name, collections);
    if (matches.length != 1) return null;
    final schema = CollectionSchema.of(matches.single);
    final lines = schema.captureLines(writtenKeys: [
      for (final t in reading.tags)
        if (t.key != null) t.key!,
    ]);
    return lines.isEmpty ? null : (collection: matches.single, lines: lines);
  }

  /// [value] without [ref]: all of `<Name`, or only the `/Name` of
  /// `@Owner/Name`. A line left empty goes too.
  static TextEditingValue withoutCollection(TextEditingValue value, CaptureCollectionRef ref) {
    final text = value.text;
    var start = ref.start;
    var end = ref.end;
    if (start < 0 || end > text.length) return value;
    if (text[start] == '@') {
      start = text.indexOf('/', start);
      if (start < 0 || start >= end) return value;
    } else {
      while (end < text.length && text[end] == ' ') {
        end++;
      }
      final lineStart = start == 0 || text[start - 1] == '\n';
      if (lineStart && end < text.length && text[end] == '\n') end++;
    }
    final cursor = value.selection.isValid ? value.selection.end : text.length;
    return TextEditingValue(
      text: text.replaceRange(start, end, ''),
      selection: TextSelection.collapsed(
        offset: cursor >= end ? cursor - (end - start) : math.min(cursor, start),
      ),
    );
  }

  /// [value] with `\` written at [offset]: the symbol there becomes text.
  static TextEditingValue escape(TextEditingValue value, int offset) {
    final text = value.text;
    if (offset < 0 || offset > text.length) return value;
    final selection = value.selection;
    int shift(int i) => i >= offset ? i + 1 : i;
    return TextEditingValue(
      text: text.replaceRange(offset, offset, r'\'),
      selection: selection.isValid
          ? TextSelection(baseOffset: shift(selection.baseOffset), extentOffset: shift(selection.extentOffset))
          : selection,
    );
  }
}

/// The symbols of the capture syntax, as a row of keys on top of the keyboard
/// (see `KeyboardDock`). Holding one shows what it does.
class CaptureSymbolBar extends StatelessWidget {
  final ValueChanged<CaptureSymbol> onInsert;

  final List<CaptureSymbol> symbols;

  /// Starts a new line. Without it there is no key for it, as in a search.
  final VoidCallback? onNewLine;

  /// Moves the line to the right; without it, no key either.
  final VoidCallback? onIndent;

  /// Opens the guide. Here only where there is no room for it above the bar.
  final VoidCallback? onGuide;

  static const height = 48.0;

  /// The room of each symbol. When they do not all fit, a little more, so that
  /// the last one in sight is cut in half: there is more to scroll to.
  double _pitch(double width) {
    const least = 38.0;
    final fitting = width / least;
    if (fitting >= symbols.length) return least;
    return width / (math.max(1, (fitting - 0.5).floor()) + 0.5);
  }

  const CaptureSymbolBar({
    super.key,
    required this.onInsert,
    this.symbols = CaptureSymbols.all,
    this.onNewLine,
    this.onIndent,
    this.onGuide,
  });

  @override
  Widget build(BuildContext context) {
    final sides = MediaQuery.paddingOf(context);
    return Material(
      key: const Key('capture_symbol_bar'),
      color: const Color(0xFF18181B),
      shape: const Border(top: BorderSide(color: Colors.white12)),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Row(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  key: const Key('capture_symbols_scroll'),
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.only(left: sides.left + 5, right: 5),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: math.max(0, constraints.maxWidth - sides.left - 10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (final s in symbols)
                          Tooltip(
                            message: s.help,
                            triggerMode: TooltipTriggerMode.longPress,
                            child: _SymbolKey(
                              key: Key('capture_symbol_${s.symbol}'),
                              symbol: LifeOsSymbol.of(s.symbol),
                              width: _pitch(constraints.maxWidth - sides.left - 10),
                              onTap: () => onInsert(s),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Always there, however the symbols are scrolled
            if (onGuide != null)
              _FixedKey(
                key: const Key('capture_guide'),
                icon: Icons.info_outline_rounded,
                label: 'Guida ai simboli',
                onTap: onGuide!,
              ),
            if (onIndent != null)
              _FixedKey(
                key: const Key('capture_indent'),
                icon: Icons.keyboard_tab_rounded,
                label: 'Rientra la riga',
                onTap: onIndent!,
              ),
            if (onNewLine != null)
              _FixedKey(
                key: const Key('capture_new_line'),
                icon: Icons.keyboard_return_rounded,
                label: 'A capo',
                onTap: onNewLine!,
              ),
            SizedBox(width: sides.right),
          ],
        ),
      ),
    );
  }
}

class _FixedKey extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _FixedKey({super.key, required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(left: BorderSide(color: Colors.white12)),
      ),
      child: IconButton(
        icon: Icon(icon, size: 21, color: Colors.white),
        tooltip: label,
        constraints: const BoxConstraints.tightFor(
          width: CaptureSymbolBar.height,
          height: CaptureSymbolBar.height,
        ),
        onPressed: () {
          HapticFeedback.selectionClick();
          onTap();
        },
      ),
    );
  }
}

/// A key: as tall as the bar to the finger, smaller to the eye.
class _SymbolKey extends StatefulWidget {
  final LifeOsSymbol symbol;
  final double width;
  final VoidCallback onTap;

  const _SymbolKey({super.key, required this.symbol, required this.width, required this.onTap});

  @override
  State<_SymbolKey> createState() => _SymbolKeyState();
}

class _SymbolKeyState extends State<_SymbolKey> {
  bool _pressed = false;

  void _press(bool pressed) => setState(() => _pressed = pressed);

  @override
  Widget build(BuildContext context) {
    final symbol = widget.symbol;
    return Semantics(
      button: true,
      label: symbol.label,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _press(true),
        onTapUp: (_) => _press(false),
        onTapCancel: () => _press(false),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: (widget.width - 32) / 2, vertical: 7),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            constraints: const BoxConstraints(minWidth: 32),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 5),
            decoration: symbol.neon(strong: _pressed),
            child: Text(
              symbol.glyph,
              style: TextStyle(color: symbol.color, fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }
}

/// While writing: one line on what will be created and a chip for every
/// symbol read; tapping a chip turns that symbol back into text.
class CaptureFeedback extends StatelessWidget {
  final String text;

  /// How [text] is read and what it will do, when it is not a capture of its
  /// own: an addition to an open entity, or a change to a saved text.
  final CaptureReading? reading;
  final String? summary;

  /// The names chosen in the text.
  final List<SeedMention> mentions;
  final String? ownerName;

  /// What is created when the text does not say.
  final SemanticRole role;
  final ValueChanged<int> onEscape;
  final DateTime? now;

  /// Collections whose schema can be offered after `<Name`.
  final List<LifeEntity> collections;

  /// Writes the given capture lines (the fields of a schema).
  final ValueChanged<List<String>>? onAddLines;

  /// What `<Name` stands for; null when there is none or it is not known.
  final CollectionMatch? match;

  /// Where the new collection of [match] goes.
  final String? matchOwner;

  /// The collection already picked among several.
  final LifeEntity? chosenCollection;

  /// Tells apart collections of the same name: what each is part of.
  final String? Function(LifeEntity collection)? ownerNameOf;

  /// Picks one of the options of [match].
  final ValueChanged<LifeEntity>? onChooseCollection;

  /// Takes the collection out of the text.
  final VoidCallback? onRemoveCollection;

  /// The user tried to go on without choosing.
  final bool mustChoose;

  const CaptureFeedback({
    super.key,
    required this.text,
    required this.onEscape,
    this.reading,
    this.summary,
    this.mentions = const [],
    this.ownerName,
    this.role = SemanticRole.seed,
    this.now,
    this.collections = const [],
    this.onAddLines,
    this.match,
    this.matchOwner,
    this.chosenCollection,
    this.ownerNameOf,
    this.onChooseCollection,
    this.onRemoveCollection,
    this.mustChoose = false,
  });

  @override
  Widget build(BuildContext context) {
    if (text.trim().isEmpty) return const SizedBox.shrink();
    final match = this.match;
    final creates = match?.kind == CollectionMatchKind.creates;
    final reading = this.reading ?? CaptureReader.read(text);
    final summary = this.reading != null ? this.summary : CapturePreview.describe(
      text,
      ownerName: ownerName,
      homeName: chosenCollection?.title,
      newCollection: creates ? match!.name : null,
      newCollectionOwner: matchOwner,
      role: role,
      now: now ?? DateTime.now(),
    );
    final newRef = creates ? reading.collections.firstOrNull : null;
    final marks = [
      for (final m in CapturePreview.marksOf(reading, text, mentions: mentions))
        // Its place is taken by the chip of the new collection
        if (m.symbol != '<' || m.offset != newRef?.start) m,
    ];
    final schema = onAddLines == null
        ? null
        : CaptureSymbols.schemaLinesFor(text, collections, chosen: chosenCollection);
    if (summary == null && marks.isEmpty && schema == null) return const SizedBox.shrink();
    return Padding(
      key: const Key('capture_feedback'),
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (summary != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                summary,
                key: const Key('capture_preview'),
                style: const TextStyle(color: Colors.white70, fontSize: 12),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (schema != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: SymbolChip(
                key: const Key('capture_schema_fields'),
                symbol: LifeOsSymbol.collection,
                glyph: '+',
                text: ' Campi di ${schema.collection.title} (${schema.lines.length})',
                onTap: () => onAddLines!(schema.lines),
              ),
            ),
          if (match != null && match.options.isNotEmpty) _buildOptions(match),
          if (marks.isNotEmpty || newRef != null)
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                // Room for the glow
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                children: [
                  if (newRef != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 9),
                      child: SymbolChip(
                        key: const Key('capture_new_collection'),
                        symbol: LifeOsSymbol.collection,
                        text: ' Nuova: ${match!.name}',
                        trailing: const Icon(Icons.close_rounded, size: 12, color: Colors.white54),
                        onTap: text[newRef.start] == '@'
                            ? onRemoveCollection
                            : () => onEscape(newRef.start),
                      ),
                    ),
                  for (final m in marks)
                    Padding(
                      padding: const EdgeInsets.only(right: 9),
                      child: SymbolChip(
                        key: Key('capture_mark_${m.offset}'),
                        symbol: LifeOsSymbol.of(m.symbol),
                        glyph: m.written,
                        text: m.text,
                        // The value keeps the color it has everywhere
                        leading: switch (m) {
                          CaptureMark(:final nature?) => Icon(
                              LifeOsRoleStyle.roleIcon(nature),
                              size: 13,
                              color: LifeOsRoleStyle.roleColor(nature),
                            ),
                          CaptureMark(:final posture?) => Icon(
                              LifeOsRoleStyle.modeIcon(posture),
                              size: 13,
                              color: LifeOsRoleStyle.modeColor(posture),
                            ),
                          _ => null,
                        },
                        trailing: const Icon(Icons.close_rounded, size: 12, color: Colors.white54),
                        onTap: () => onEscape(m.offset),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// The existing collections the name may stand for, before a new one.
  Widget _buildOptions(CollectionMatch match) {
    final choosing = match.kind == CollectionMatchKind.ambiguous;
    return Padding(
      key: const Key('capture_collection_options'),
      padding: const EdgeInsets.only(bottom: 4),
      child: SizedBox(
        height: 32,
        child: Row(
          children: [
            Text(
              choosing ? 'In quale?' : 'Esiste già:',
              style: TextStyle(
                color: mustChoose && choosing ? LifeOsSymbol.collection.color : Colors.white70,
                fontSize: 12,
                fontWeight: mustChoose && choosing ? FontWeight.bold : FontWeight.normal,
              ),
            ),
            Expanded(
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                children: [
                  for (final option in match.options)
                    Padding(
                      padding: const EdgeInsets.only(right: 9),
                      child: SymbolChip(
                        key: Key('capture_collection_${option.id}'),
                        symbol: LifeOsSymbol.collection,
                        text: ' ${option.title}${_place(option, match)}',
                        onTap: () => onChooseCollection?.call(option),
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

  String _place(LifeEntity option, CollectionMatch match) {
    final owner = ownerNameOf?.call(option);
    if (owner != null) return ' · $owner';
    return match.kind == CollectionMatchKind.ambiguous ? ' · primo livello' : '';
  }
}
