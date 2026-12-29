import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/life_os/domain/capture/capture_preview.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/collection_schema.dart';

/// One symbol of the bar above the keyboard.
class CaptureSymbol {
  final String symbol;
  final String help;

  /// Written at the start of the line rather than at the cursor.
  final bool atLineStart;

  const CaptureSymbol(this.symbol, this.help, {this.atLineStart = false});
}

/// Edits of the capture text made by the symbol bar and the chips. Pure.
class CaptureSymbols {
  const CaptureSymbols._();

  static const all = [
    CaptureSymbol('@', 'Collegamento. In testa: dentro a (figlio di). @~ semplice, @! blocca'),
    CaptureSymbol('#', 'Proprietà o etichetta: #Importante, #Priorità:Alta, #InCorso'),
    CaptureSymbol('<', 'Collezione casa, in testa: <Moduli'),
    CaptureSymbol('!', 'Natura, in testa: !idea, !progetto'),
    CaptureSymbol('~', 'Postura, in testa: ~esplorazione, ~esecuzione'),
    CaptureSymbol('?', 'Domanda aperta, a inizio riga', atLineStart: true),
    CaptureSymbol('=', 'Decisione, a inizio riga: il testo è la motivazione', atLineStart: true),
    CaptureSymbol('[ ]', 'Task, a inizio riga', atLineStart: true),
    CaptureSymbol('^', 'Data: ^domani, ^ven, ^+3g, ^2027-01'),
  ];

  /// The same symbols in a search, where they filter.
  static const search = [
    CaptureSymbol('@', 'Dentro a: @Solducci. @~ collegati, @! bloccati da'),
    CaptureSymbol('<', 'Membri di una collezione: <Moduli'),
    CaptureSymbol('#', 'Stato, proprietà o etichetta: #InCorso, #Priorità:Alta'),
    CaptureSymbol('!', 'Natura: !idea, !progetto'),
    CaptureSymbol('~', 'Postura: ~esplorazione, ~esecuzione'),
    CaptureSymbol('?', 'Domande aperte'),
    CaptureSymbol('=', 'Decisioni'),
    CaptureSymbol('[ ]', 'Task da fare; [x] quelli fatti'),
    CaptureSymbol('"', 'Fonti; "due parole" cerca il testo esatto'),
    CaptureSymbol('^', 'Scadenza entro: ^ven, ^2027-01'),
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
  /// lines of its fields not written yet.
  static ({LifeEntity collection, List<String> lines})? schemaLinesFor(
    String text,
    List<LifeEntity> collections,
  ) {
    final reading = CaptureReader.read(text);
    final ref = reading.collections.firstOrNull;
    if (ref == null) return null;
    final key = TagResolver.normalize(ref.name);
    final matches = collections.where((c) => TagResolver.normalize(c.title) == key).toList();
    if (matches.length != 1) return null;
    final schema = CollectionSchema.of(matches.single);
    final lines = schema.captureLines(writtenKeys: [
      for (final t in reading.tags)
        if (t.key != null) t.key!,
    ]);
    return lines.isEmpty ? null : (collection: matches.single, lines: lines);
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

/// The symbols of the capture syntax, above the keyboard. Holding one shows
/// what it does.
class CaptureSymbolBar extends StatelessWidget {
  final ValueChanged<CaptureSymbol> onInsert;

  final List<CaptureSymbol> symbols;

  static const height = 34.0;

  const CaptureSymbolBar({super.key, required this.onInsert, this.symbols = CaptureSymbols.all});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const Key('capture_symbol_bar'),
      height: height,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final s in symbols)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Tooltip(
                message: s.help,
                triggerMode: TooltipTriggerMode.longPress,
                child: InkWell(
                  key: Key('capture_symbol_${s.symbol}'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onInsert(s);
                  },
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 36),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                    ),
                    child: Text(
                      s.symbol,
                      style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// While writing: one line on what will be created and a chip for every
/// symbol read; tapping a chip turns that symbol back into text.
class CaptureFeedback extends StatelessWidget {
  final String text;
  final String? ownerName;
  final ValueChanged<int> onEscape;
  final DateTime? now;

  /// Collections whose schema can be offered after `<Name`.
  final List<LifeEntity> collections;

  /// Writes the given capture lines (the fields of a schema).
  final ValueChanged<List<String>>? onAddLines;

  const CaptureFeedback({
    super.key,
    required this.text,
    required this.onEscape,
    this.ownerName,
    this.now,
    this.collections = const [],
    this.onAddLines,
  });

  @override
  Widget build(BuildContext context) {
    if (text.trim().isEmpty) return const SizedBox.shrink();
    final summary = CapturePreview.describe(text, ownerName: ownerName, now: now ?? DateTime.now());
    final marks = CapturePreview.marks(text);
    final schema = onAddLines == null ? null : CaptureSymbols.schemaLinesFor(text, collections);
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
              child: InkWell(
                key: const Key('capture_schema_fields'),
                borderRadius: BorderRadius.circular(10),
                onTap: () => onAddLines!(schema.lines),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF14B8A6).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '+ Campi di ${schema.collection.title} (${schema.lines.length})',
                    style: const TextStyle(color: Colors.white, fontSize: 11.5),
                  ),
                ),
              ),
            ),
          if (marks.isNotEmpty)
            SizedBox(
              height: 26,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final m in marks)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InkWell(
                        key: Key('capture_mark_${m.offset}'),
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => onEscape(m.offset),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF8B5CF6).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(m.label, style: const TextStyle(color: Colors.white, fontSize: 11.5)),
                              const SizedBox(width: 4),
                              const Icon(Icons.close_rounded, size: 12, color: Colors.white54),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
