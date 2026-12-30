import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/capture/capture_plan.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';

const _muted = Color(0xFFA1A1AA);
const _card = Color(0xFF18181B);
const _violet = Color(0xFF8B5CF6);

/// What can be done with the lines of a capture, besides the symbols.
class GuideLine {
  final String title;
  final String written;
  final String result;

  const GuideLine(this.title, this.written, this.result);
}

/// The idea behind LifeOS and what each symbol does, on one page to scroll.
///
/// The symbols come from [LifeOsSymbol], and the result of the example from the
/// same reading that stores a capture: neither can drift from what the app does.
class LifeOsGuide extends StatelessWidget {
  /// For the dates of the example.
  final DateTime? now;

  const LifeOsGuide({super.key, this.now});

  static bool _isOpen = false;

  /// While it is read, the field below has no focus but is still being written.
  static bool get isOpen => _isOpen;

  /// Over the page of [context]; completes when it is closed.
  static Future<void> show(BuildContext context) async {
    _isOpen = true;
    try {
      await _show(context);
    } finally {
      _isOpen = false;
    }
  }

  static Future<void> _show(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: const Color(0xFF09090B),
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (context) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Guida a LifeOS',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('life_os_guide_close'),
                    tooltip: 'Torna a scrivere',
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Expanded(child: SingleChildScrollView(child: LifeOsGuide())),
          ],
        ),
      );

  static const structure = [
    GuideLine('Righe rientrate', 'Viaggio\n  Voli\n  Albergo',
        'Voli e Albergo diventano semi dentro Viaggio.'),
    GuideLine('Risposta', 'Viaggio\n?Dove andiamo\n  In Grecia',
        'Rientrata sotto la domanda, è la risposta: la domanda risulta risolta.'),
    GuideLine('Sotto-task', 'Viaggio\n[ ] Prenotare\n  [ ] Voli',
        'Rientrato sotto un task, è un suo passo.'),
    GuideLine('Più semi insieme', 'Spese\n---\nTempo',
        'Tre trattini da soli su una riga: due semi con una sola cattura.'),
    GuideLine('Aggiungere a ciò che c\'è', '@Solducci\n?Cosa manca',
        'Senza un titolo non nasce un seme: la domanda va dentro Solducci.'),
    GuideLine('Annullare un simbolo', r'\#1 in classifica',
        r'Con \ davanti, il simbolo resta testo. Anche un tocco sulla chip lo annulla.'),
  ];

  static const example = '@Solducci\n'
      '!progetto ~esecuzione ^2027-06\n'
      'Viaggio in Grecia #Importante\n'
      '?Quando partiamo\n'
      '  A giugno\n'
      '=Andiamo in traghetto\n'
      '[ ] Prenotare ^ven\n'
      '  [ ] Scegliere la cabina\n'
      'Tappe\n'
      '  Atene\n'
      '  Creta';

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Path(),
          const _Heading('I simboli', 'Tutti facoltativi. "In testa" vuol dire prima del titolo.'),
          for (final symbol in LifeOsSymbol.values) _SymbolRow(symbol),
          const _Heading('Le righe', 'A destra dei simboli, due tasti: rientra la riga e vai a capo. Invio salva.'),
          const _Note(Icons.keyboard_tab_rounded,
              'Rientra: due spazi all\'inizio della riga, ovunque sia il cursore. Se selezioni più righe, le rientra tutte.'),
          const _Note(Icons.keyboard_return_rounded,
              'A capo: la riga nuova parte con lo stesso rientro.'),
          const SizedBox(height: 8),
          for (final line in structure) _LineCard(line),
          _Commands(commands: CaptureReader.commands.keys.toList()),
          const _Heading('Tutto insieme', 'Quello che scrivi, e quello che diventa.'),
          const _Written(example),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Icon(Icons.arrow_downward_rounded, color: _violet, size: 22),
          ),
          _Result(CapturePlan.of(CaptureReader.read(example), now: now ?? DateTime.now())),
          const _Heading('Buono a sapersi', null),
          const _Note(Icons.search_rounded, 'Nella ricerca, i simboli della barra filtrano i risultati.'),
          const _Note(Icons.link_off_rounded,
              'Dopo @ serve il nome di qualcosa che esiste già. Un nome sconosciuto non crea nulla.'),
          const _Note(Icons.create_new_folder_outlined,
              'Una collezione nuova nasce quando salvi, dentro l\'entità scritta con @ se c\'è. Togli la chip "Nuova" per non crearla. Se il nome esiste in più posti, scegli quale prima di salvare.'),
          const _Note(Icons.check_box_outlined,
              'I task diventano veri task, collegati al seme, anche dalla bolla e dalla barra in basso.'),
          const _Note(Icons.wifi_off_rounded,
              'Se la rete manca a metà, il testo resta nella barra. Riprova: si aggiunge solo quello che manca.'),
          const _Note(Icons.all_inclusive_rounded,
              'I simboli valgono in tutti i campi in cui scrivi. Dentro un\'entità già aperta, quello che scrivi va su di lei.'),
          const _Note(Icons.edit_outlined,
              'Quando modifichi un testo, contano solo i simboli che scrivi in quel momento. Quelli che c\'erano già restano testo. In un blocco, ? = o " all\'inizio ne cambiano il tipo e [ ] lo trasforma in un task.'),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  final String title;
  final String? subtitle;
  const _Heading(this.title, this.subtitle);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 32, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(subtitle!, style: const TextStyle(color: _muted, fontSize: 13)),
            ),
        ],
      ),
    );
  }
}

/// The philosophy, as the way a thought grows.
class _Path extends StatelessWidget {
  const _Path();

  @override
  Widget build(BuildContext context) {
    final seed = LifeOsRoleStyle.roleColor(SemanticRole.seed);
    final steps = <(IconData, Color, String, String, List<LifeOsSymbol>)>[
      (
        Icons.eco_outlined,
        seed,
        'Parti da un seme',
        'Scrivi il pensiero com\'è. Va bene anche senza nessuna struttura.',
        const [],
      ),
      (
        Icons.tune_rounded,
        LifeOsSymbol.nature.color,
        'Struttura solo quando serve',
        'Decidi dopo se è un\'idea o un progetto. Un simbolo serve a dirlo subito, se lo sai già.',
        const [],
      ),
      (
        Icons.account_tree_outlined,
        LifeOsSymbol.question.color,
        'Il seme cresce',
        'Raccoglie domande, decisioni, task e altri semi.',
        const [LifeOsSymbol.question, LifeOsSymbol.decision, LifeOsSymbol.task],
      ),
      (
        LifeOsSymbol.collection.icon,
        LifeOsSymbol.collection.color,
        'Le collezioni raccolgono',
        'Tengono insieme cose simili. Se i membri condividono delle proprietà, '
            'puoi farne lo schema della collezione.',
        const [LifeOsSymbol.collection],
      ),
    ];
    return Column(
      children: [
        for (final (i, (icon, color, title, text, symbols)) in steps.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color.alphaBlend(color.withValues(alpha: 0.16), _card),
                        border: Border.all(color: color.withValues(alpha: 0.65)),
                      ),
                      child: Icon(icon, color: color, size: 20),
                    ),
                    if (i < steps.length - 1)
                      Expanded(child: Container(width: 2, color: Colors.white12)),
                  ],
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          text,
                          style: const TextStyle(color: _muted, fontSize: 13, height: 1.4),
                        ),
                        if (symbols.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Wrap(
                              spacing: 8,
                              children: [for (final s in symbols) SymbolBadge(s)],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SymbolRow extends StatelessWidget {
  final LifeOsSymbol symbol;
  _SymbolRow(this.symbol) : super(key: Key('guide_${symbol.name}'));

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 36,
            alignment: Alignment.center,
            decoration: symbol.neon(),
            child: Text(
              symbol.glyph,
              style: TextStyle(color: symbol.color, fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  symbol.label,
                  style: TextStyle(color: symbol.color, fontSize: 14.5, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 2),
                Text(
                  symbol.does,
                  style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.4),
                ),
                const SizedBox(height: 6),
                SymbolChip(symbol: symbol, text: symbol.example.substring(symbol.glyph.length)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A text as typed, its leading spaces made visible.
class _Written extends StatelessWidget {
  final String text;
  const _Written(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in text.split('\n'))
            Text.rich(
              TextSpan(children: [
                for (final _ in '  '.allMatches(line.substring(0, line.length - line.trimLeft().length)))
                  const TextSpan(text: '··  ', style: TextStyle(color: Colors.white38)),
                TextSpan(text: line.trimLeft()),
              ]),
              style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.5),
            ),
        ],
      ),
    );
  }
}

class _LineCard extends StatelessWidget {
  final GuideLine line;
  const _LineCard(this.line);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            line.title,
            style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(flex: 5, child: _Written(line.written)),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(Icons.arrow_forward_rounded, color: _violet, size: 18),
              ),
              Expanded(
                flex: 6,
                child: Text(
                  line.result,
                  style: const TextStyle(color: _muted, fontSize: 13, height: 1.4),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// `/domanda` and the others, each beside the symbol it stands for.
class _Commands extends StatelessWidget {
  final List<String> commands;
  const _Commands({required this.commands});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'A parole',
          style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 2),
        const Text(
          'A inizio riga, al posto del simbolo: /domanda Quando partiamo',
          style: TextStyle(color: _muted, fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final command in commands)
              SymbolChip(
                symbol: LifeOsSymbol.of(CaptureReader.commands[command]!.symbol),
                glyph: CaptureReader.commands[command]!.symbol,
                text: '  /$command',
              ),
          ],
        ),
      ],
    );
  }
}

/// What a capture becomes, drawn from its plan.
class _Result extends StatelessWidget {
  final CapturePlan plan;
  const _Result(this.plan);

  static String _day(DateTime d) => '${d.day}/${d.month}/${d.year}';

  @override
  Widget build(BuildContext context) {
    final day = DateTime(2000);
    final entity = plan.applyTo(LifeEntity(id: '', title: plan.title!, createdAt: day, updatedAt: day));
    final role = entity.semanticRole;
    final color = LifeOsRoleStyle.roleColor(role);
    final deadline = plan.deadline;
    return Container(
      key: const Key('guide_result'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Color.alphaBlend(color.withValues(alpha: 0.08), _card),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LifeOsRoleStyle.roleIcon(role), color: color, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  entity.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              LifeOsRoleStyle.roleLabel(role),
              if (plan.reading.owner != null) 'dentro ${plan.reading.owner!.name}',
              LifeOsRoleStyle.modeLabel(entity.currentMode).toLowerCase(),
              if (deadline != null) 'entro il ${_day(deadline)}',
              for (final p in entity.properties)
                if (p.key != CapturePlan.deadlineKey) '${p.label.toLowerCase()}: ${p.displayValue}',
            ].join(' · '),
            style: const TextStyle(color: _muted, fontSize: 12.5, height: 1.4),
          ),
          const SizedBox(height: 6),
          ..._items(plan.items, 0),
        ],
      ),
    );
  }

  List<Widget> _items(List<PlannedItem> items, int depth) => [
        for (final item in items)
          ...switch (item) {
            PlannedBlock() => [
                _row(
                  depth,
                  switch (item.kind) {
                    BlockKind.question => const SymbolBadge(LifeOsSymbol.question),
                    BlockKind.decision => const SymbolBadge(LifeOsSymbol.decision),
                    BlockKind.source => const SymbolBadge(LifeOsSymbol.source),
                    BlockKind.text => const Icon(Icons.notes_rounded, size: 16, color: _muted),
                  },
                  item.content,
                  item.answer == null ? null : 'Risolta: ${item.answer}',
                ),
              ],
            PlannedTask() => _task(item, depth),
            PlannedChild() => [
                _row(
                  depth,
                  Icon(
                    LifeOsRoleStyle.roleIcon(SemanticRole.seed),
                    size: 18,
                    color: LifeOsRoleStyle.roleColor(SemanticRole.seed),
                  ),
                  item.title,
                  null,
                ),
                ..._items(item.items, depth + 1),
              ],
          },
      ];

  List<Widget> _task(PlannedTask task, int depth) => [
        _row(
          depth,
          SymbolBadge(LifeOsSymbol.task, glyph: task.done ? '[x]' : null),
          task.title,
          task.dueDate == null ? null : 'entro il ${_day(task.dueDate!)}',
        ),
        for (final sub in task.subtasks) ..._task(sub, depth + 1),
      ];

  Widget _row(int depth, Widget mark, String text, String? detail) => Padding(
        padding: EdgeInsets.only(left: 26.0 * depth, top: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 26, child: Center(child: mark)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text, style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.4)),
                  if (detail != null)
                    Text(detail, style: const TextStyle(color: _muted, fontSize: 12.5)),
                ],
              ),
            ),
          ],
        ),
      );
}

class _Note extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Note(this.icon, this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: _muted),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.4)),
          ),
        ],
      ),
    );
  }
}
