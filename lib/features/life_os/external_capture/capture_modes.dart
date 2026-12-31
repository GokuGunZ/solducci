import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_input.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/feedback_form.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/capture_kind_grid.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';

/// What the floating icon opens on, in the order of the wheel.
enum CaptureMode {
  capture(
    name: 'Cattura',
    icon: Icons.edit_note_rounded,
    color: Color(0xFF8B5CF6),
    purpose: 'Metti al sicuro un pensiero',
    explanation: 'Scrivi e invia, senza decidere subito che cosa sia. '
        'La forma arriva dopo, se serve.',
  ),
  recent(
    name: 'Recenti',
    icon: Icons.history_rounded,
    color: Color(0xFF3B82F6),
    purpose: 'Riprendi il filo',
    explanation: 'Le ultime cose che hai toccato. Toccane una e continua a scriverci '
        'dentro, come se l\'avessi appena annotata.',
  ),
  favorites(
    name: 'Preferiti',
    icon: Icons.star_rounded,
    color: Color(0xFFF59E0B),
    purpose: 'Torna a ciò che hai scelto',
    explanation: 'Le entità che hai segnato come importanti, a portata di mano da '
        'qualsiasi app. Toccane una per aggiungerci un pensiero.',
  ),
  review(
    name: 'Raccolta',
    icon: Icons.eco_outlined,
    color: Color(0xFF10B981),
    purpose: 'Dai uno sguardo ai semi',
    explanation: 'Pochi semi alla volta: collegali, falli crescere o lasciali riposare. '
        'Nessuna scadenza, nessun arretrato.',
  ),
  resume(
    name: 'Riprendi da qui',
    icon: Icons.bookmark_outline_rounded,
    color: Color(0xFFEC4899),
    purpose: 'Lascia un segno prima di staccare',
    explanation: 'Annota dove sei arrivato in un progetto: '
        'sarà la prima cosa che vedi quando lo riapri.',
  ),
  week(
    name: 'Settimana',
    icon: Icons.calendar_view_week_rounded,
    color: Color(0xFF6366F1),
    purpose: 'Ricorda la direzione',
    explanation: 'I due o tre fuochi che hai scelto per la settimana: '
        'binari da seguire, non un\'agenda da rispettare. Sono gli stessi del Weekly Rail.',
  ),
  feedback(
    name: 'Invia feedback',
    icon: Icons.feedback_outlined,
    color: Color(0xFF38BDF8),
    purpose: 'Aiuta a migliorare Solducci',
    explanation: 'Racconta un\'idea o qualcosa che non va. Con il messaggio partono anche '
        'la pagina in cui sei e i dati tecnici che servono a capire.',
  );

  const CaptureMode({
    required this.name,
    required this.icon,
    required this.color,
    required this.purpose,
    required this.explanation,
  });

  final String name;
  final IconData icon;
  final Color color;
  final String purpose;
  final String explanation;
}

/// A mode's face on the wheel, shaped like the capture bar it takes the place of.
class CaptureModeCard extends StatelessWidget {
  final CaptureMode mode;
  final bool isFront;
  final VoidCallback onTap;

  const CaptureModeCard({
    super.key,
    required this.mode,
    required this.isFront,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isFront,
      label: 'Modalità ${mode.name}',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: const Color(0xFF18181B),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: mode.color.withOpacity(isFront ? 0.85 : 0.4),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(color: mode.color.withOpacity(isFront ? 0.25 : 0.08), blurRadius: 14),
            ],
          ),
          child: Row(
            children: [
              Icon(mode.icon, color: mode.color, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  mode.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What a mode is for, then its content, which follows the controller.
class CaptureModePanel extends StatefulWidget {
  final CaptureMode mode;
  final CaptureController controller;

  /// Opens an entity in the flow, to write under it.
  final ValueChanged<LifeEntity> onOpen;

  /// Chooses what the bar creates.
  final ValueChanged<CaptureKind> onKind;
  final KindPointer? kindPointer;

  const CaptureModePanel({
    super.key,
    required this.mode,
    required this.controller,
    required this.onOpen,
    required this.onKind,
    this.kindPointer,
  });

  @override
  State<CaptureModePanel> createState() => _CaptureModePanelState();
}

class _CaptureModePanelState extends State<CaptureModePanel> {
  /// How many seeds the Raccolta shows at once: a few, never a backlog.
  static const _seedsAtOnce = 3;

  int _seedsFrom = 0;
  final Set<String> _working = {};
  String? _failure;

  /// Riprendi da qui: the entity whose note is being written.
  LifeEntity? _noting;
  SymbolInput? _note;

  /// Settimana: choosing a new focus.
  bool _choosingFocus = false;

  CaptureController get _controller => widget.controller;
  CaptureMode get _mode => widget.mode;
  final _feedbackForm = GlobalKey();

  @override
  void dispose() {
    _note?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF18181B),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _mode.color.withOpacity(0.35)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ListenableBuilder(
          listenable: _controller,
          builder: (context, _) => ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: [
              if (!_writingFeedback) _buildExplanation(),
              if (_failure != null) _message(_failure!, color: const Color(0xFFF87171)),
              ..._buildContent(),
            ],
          ),
        ),
      ),
    );
  }

  /// On a folded phone the keyboard leaves room for the form only.
  bool get _writingFeedback =>
      _mode == CaptureMode.feedback && View.of(context).viewInsets.bottom > 0;

  Widget _buildExplanation() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_mode.icon, color: _mode.color, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _mode.purpose,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (_mode == CaptureMode.capture && _controller.hasKinds)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: CaptureKindGrid(
                selected: _controller.kind,
                onSelected: widget.onKind,
                pointer: widget.kindPointer,
              ),
            )
          else
            Text(
              _mode.explanation,
              style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.4),
            ),
        ],
      ),
    );
  }

  List<Widget> _buildContent() => switch (_mode) {
        CaptureMode.capture => const [],
        CaptureMode.recent => _listOr(
            _controller.recentEntities,
            'Ancora niente in "${_controller.destinationName}".',
          ),
        CaptureMode.favorites => _listOr(
            _controller.favoriteEntities,
            'Nessun preferito in "${_controller.destinationName}". Segnane uno con la stella, nell\'app.',
          ),
        CaptureMode.review => _buildReview(),
        CaptureMode.resume => _buildResume(),
        CaptureMode.week => _buildWeek(),
        CaptureMode.feedback => [
            FeedbackForm(
              // The same one when what is above it comes and goes
              key: _feedbackForm,
              controller: _controller,
              color: _mode.color,
              typing: _writingFeedback,
            ),
          ],
      };

  /// [entities], or why there are none.
  List<Widget> _listOr(List<LifeEntity> entities, String empty, {_Row? row}) {
    if (entities.isNotEmpty) {
      return [for (final entity in entities) (row ?? _openRow)(entity)];
    }
    return switch (_controller.entitiesStatus) {
      LoadStatus.loading => [_message('Carico…')],
      LoadStatus.failed => [
          _message('Non riesco a caricare l\'elenco.'),
          _retry(_controller.reloadEntities),
        ],
      LoadStatus.ready => [_message(empty)],
    };
  }

  // --- Raccolta -------------------------------------------------------------

  List<Widget> _buildReview() {
    final seeds = _controller.seedsToTend;
    if (seeds.isEmpty) {
      return _listOr(const [], 'Nessun seme in attesa in "${_controller.destinationName}". Tutto a posto.');
    }
    final from = _seedsFrom % seeds.length;
    final shown = [
      for (var i = 0; i < math.min(_seedsAtOnce, seeds.length); i++) seeds[(from + i) % seeds.length],
    ];
    return [
      for (final seed in shown)
        _entityRow(
          seed,
          subtitle: 'Fermo da ${_since(seed.updatedAt)}',
          trailing: _action(
            seed,
            icon: Icons.bedtime_outlined,
            tooltip: 'Lascia riposare "${seed.title}"',
            run: () => _controller.letRest(seed),
            failure: 'Non sono riuscito a metterlo a riposo.',
          ),
        ),
      if (seeds.length > _seedsAtOnce)
        _footer('Altri semi', Icons.autorenew_rounded,
            () => setState(() => _seedsFrom = from + _seedsAtOnce)),
    ];
  }

  // --- Riprendi da qui ------------------------------------------------------

  List<Widget> _buildResume() {
    final noting = _noting;
    if (noting != null) return [_buildNoteEditor(noting)];
    return _listOr(
      _controller.resumable,
      'Ancora nessun progetto o idea in "${_controller.destinationName}".',
      row: (entity) {
        final note = ResumeNote.readFrom(entity.customMetadata);
        return _entityRow(
          entity,
          subtitle: note == null ? 'Nessun segno' : '“${note.text}”',
          onTap: () => setState(() {
            _noting = entity;
            _note?.dispose();
            _note = SymbolInput.edit(
              _controller.symbolsFor(entity),
              CaptureField.note,
              note?.text ?? '',
            );
            _failure = null;
          }),
        );
      },
    );
  }

  Widget _buildNoteEditor(LifeEntity entity) {
    final hadNote = ResumeNote.readFrom(entity.customMetadata) != null;
    final busy = _working.contains(entity.id);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            entity.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: _mode.color, fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          SymbolField(
            fieldKey: const Key('resume_note_field'),
            input: _note!,
            targetName: entity.title,
            autofocus: true,
            minLines: 2,
            maxLines: 4,
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Dove sei arrivato? Qual è il prossimo passo?',
              hintStyle: const TextStyle(color: Colors.white38),
              filled: true,
              fillColor: Colors.white.withOpacity(0.05),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton(
                onPressed: busy ? null : () => setState(() => _noting = null),
                child: const Text('Indietro'),
              ),
              if (hadNote)
                TextButton(
                  onPressed: busy ? null : () => _storeNote(entity, () => _controller.removeResumeNote(entity)),
                  child: const Text('Togli il segno'),
                ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _mode.color),
                onPressed: busy ? null : () => _saveNote(entity),
                child: Text(busy ? 'Salvo…' : 'Lascia il segno'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _saveNote(LifeEntity entity) {
    final note = _note!;
    return _storeNote(
      entity,
      () async =>
          note.isUnchanged ||
          await note.send((submission) => _controller.saveResumeNote(entity, submission)),
    );
  }

  Future<void> _storeNote(LifeEntity entity, Future<bool> Function() store) async {
    setState(() {
      _working.add(entity.id);
      _failure = null;
    });
    final saved = await store();
    if (!mounted) return;
    setState(() {
      _working.remove(entity.id);
      if (saved) {
        _noting = null;
      } else if (!(_note?.mustChoose ?? false)) {
        _failure = 'Segno non salvato: controlla la connessione. Il testo è ancora qui.';
      }
    });
  }

  // --- Settimana ------------------------------------------------------------

  List<Widget> _buildWeek() {
    if (_choosingFocus) {
      final chosen = _controller.weekFocus.map((e) => e.id).toSet();
      return [
        ..._listOr(
          _controller.resumable.where((e) => !chosen.contains(e.id)).toList(),
          'Niente da aggiungere in "${_controller.destinationName}".',
          row: (entity) => _entityRow(
            entity,
            onTap: () async {
              if (await _run(entity, () => _controller.toggleWeek(entity),
                  'Non sono riuscito ad aggiungerlo.')) {
                if (mounted) setState(() => _choosingFocus = false);
              }
            },
          ),
        ),
        _footer('Fatto', Icons.check_rounded, () => setState(() => _choosingFocus = false)),
      ];
    }
    final focus = _controller.weekFocus;
    return [
      ...switch (_controller.weekStatus) {
        LoadStatus.loading when focus.isEmpty => [_message('Carico…')],
        LoadStatus.failed => [
            _message('Non riesco a leggere i fuochi della settimana.'),
            _retry(_controller.reloadWeek),
          ],
        _ when focus.isEmpty => [_message('Nessun fuoco per questa settimana.')],
        _ => [
            for (final entity in focus)
              _entityRow(
                entity,
                trailing: _action(
                  entity,
                  icon: Icons.remove_circle_outline_rounded,
                  tooltip: 'Togli "${entity.title}" dai fuochi',
                  run: () => _controller.toggleWeek(entity),
                  failure: 'Non sono riuscito a toglierlo.',
                ),
              ),
          ],
      },
      if (_controller.weekStatus != LoadStatus.failed)
        _footer(
          focus.length >= 3 ? 'Aggiungi un fuoco (ne bastano due o tre)' : 'Aggiungi un fuoco',
          Icons.add_rounded,
          () => setState(() => _choosingFocus = true),
        ),
    ];
  }

  // --- Pieces ---------------------------------------------------------------

  Widget _openRow(LifeEntity entity) => _entityRow(
        entity,
        trailing: IconButton(
          icon: const Icon(Icons.open_in_new_rounded, color: Colors.white54, size: 18),
          tooltip: 'Apri "${entity.title}" nell\'app',
          onPressed: () => _controller.openEntity(entity),
        ),
      );

  Widget _entityRow(
    LifeEntity entity, {
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      leading: Icon(
        LifeOsRoleStyle.roleIcon(entity.semanticRole),
        color: LifeOsRoleStyle.roleColor(entity.semanticRole),
        size: 20,
      ),
      title: Text(
        entity.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white, fontSize: 14),
      ),
      subtitle: Text(
        subtitle ?? LifeOsRoleStyle.roleLabel(entity.semanticRole),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white38, fontSize: 11),
      ),
      onTap: onTap ?? () => widget.onOpen(entity),
      trailing: trailing,
    );
  }

  Widget _action(
    LifeEntity entity, {
    required IconData icon,
    required String tooltip,
    required Future<bool> Function() run,
    required String failure,
  }) {
    final busy = _working.contains(entity.id);
    return IconButton(
      icon: busy
          ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(icon, color: Colors.white54, size: 20),
      tooltip: tooltip,
      onPressed: busy ? null : () => _run(entity, run, failure),
    );
  }

  Future<bool> _run(LifeEntity entity, Future<bool> Function() run, String failure) async {
    setState(() {
      _working.add(entity.id);
      _failure = null;
    });
    final done = await run();
    if (mounted) {
      setState(() {
        _working.remove(entity.id);
        if (!done) _failure = failure;
      });
    }
    return done;
  }

  Widget _footer(String label, IconData icon, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: TextButton.icon(
          onPressed: onTap,
          icon: Icon(icon, size: 18, color: _mode.color),
          label: Text(label, style: TextStyle(color: _mode.color)),
        ),
      );

  Widget _retry(Future<void> Function() reload) => Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 8, bottom: 8),
          child: TextButton(onPressed: reload, child: const Text('Riprova')),
        ),
      );

  Widget _message(String text, {Color color = Colors.white54}) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Text(text, style: TextStyle(color: color, fontSize: 13)),
      );

  static String _since(DateTime when) {
    final days = DateTime.now().difference(when).inDays;
    return switch (days) {
      0 => 'oggi',
      1 => 'ieri',
      < 14 => '$days giorni',
      < 60 => '${days ~/ 7} settimane',
      _ => '${days ~/ 30} mesi',
    };
  }
}

typedef _Row = Widget Function(LifeEntity entity);
