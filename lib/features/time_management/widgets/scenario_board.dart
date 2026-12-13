import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:solducci/features/time_management/models/scenario_preview.dart';
import 'package:solducci/features/time_management/utils/scenario_dates.dart';
import 'package:solducci/features/time_management/widgets/scenario_note.dart';
import 'package:solducci/models/time_scenario.dart';
import 'package:solducci/service/time_management_service.dart';

Future<bool> confirmDeleteScenario(BuildContext context, TimeScenario scenario) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      backgroundColor: const Color(0xFF1E1E1E),
      title: const Text('Togliere dalla bacheca?', style: TextStyle(color: Colors.white)),
      content: Text(
        'Vuoi eliminare "${scenario.title}"? Verranno rimossi anche RSVP e sondaggi collegati.',
        style: const TextStyle(color: Colors.white70),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('Annulla', style: TextStyle(color: Colors.white54)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: const Text('Elimina', style: TextStyle(color: Colors.redAccent)),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// The noticeboard: every programme as a pinned note, grouped in sections, with
/// the details that matter for its type.
class ScenarioBoard extends StatefulWidget {
  final List<TimeScenario> scenarios;
  final ValueChanged<TimeScenario> onOpen;
  final ValueChanged<TimeScenario> onDelete;

  /// Test seams.
  final Future<Map<String, ScenarioPreview>> Function(List<TimeScenario>)? loadPreviews;
  final DateTime Function() clock;

  const ScenarioBoard({
    super.key,
    required this.scenarios,
    required this.onOpen,
    required this.onDelete,
    this.loadPreviews,
    this.clock = DateTime.now,
  });

  @override
  State<ScenarioBoard> createState() => _ScenarioBoardState();
}

class _ScenarioBoardState extends State<ScenarioBoard> {
  Map<String, ScenarioPreview> _previews = const {};
  int _loadId = 0;
  bool _showPast = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// The list is emitted again after every change, votes and RSVPs included.
  @override
  void didUpdateWidget(ScenarioBoard old) {
    super.didUpdateWidget(old);
    _load();
  }

  Future<void> _load() async {
    final id = ++_loadId;
    try {
      final load = widget.loadPreviews ?? TimeManagementService().getScenarioPreviews;
      final previews = await load(widget.scenarios);
      if (mounted && id == _loadId) setState(() => _previews = previews);
    } catch (e) {
      debugPrint('ScenarioBoard previews error: $e');
    }
  }

  bool _isUndecided(TimeScenario s) =>
      s.scenarioType == 'outing' &&
      (s.isDateTentative || _previews[s.id]?.openPoll != null);

  @override
  Widget build(BuildContext context) {
    final now = widget.clock();
    final upcoming = upcomingScenarios(widget.scenarios, now);
    final ids = upcoming.map((s) => s.id).toSet();
    final past = widget.scenarios.where((s) => !ids.contains(s.id)).toList()
      ..sort((a, b) => b.startDate.compareTo(a.startDate));

    final undecided = upcoming.where(_isUndecided).toList();
    final decided = upcoming.where((s) => !_isUndecided(s)).toList();
    final next = decided.firstOrNull;
    final rest = decided.skip(1).toList();
    List<TimeScenario> ofType(String type) =>
        rest.where((s) => s.scenarioType == type).toList();

    if (upcoming.isEmpty && past.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'La bacheca è vuota: appendi il primo evento con il tasto +.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white54),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (next != null) ...[
          _header('In evidenza', Icons.star_rounded),
          _note(next, now, large: true),
        ],
        ..._section('Da decidere', Icons.how_to_vote, undecided, now),
        ..._section('Eventi', Icons.event, ofType('event'), now),
        ..._section('Viaggi', Icons.flight_takeoff, ofType('trip'), now, wide: true),
        ..._section('Uscite', Icons.local_bar, ofType('outing'), now),
        if (past.isNotEmpty) ...[
          const SizedBox(height: 16),
          TextButton.icon(
            key: const Key('board_past'),
            onPressed: () => setState(() => _showPast = !_showPast),
            icon: Icon(_showPast ? Icons.expand_less : Icons.history),
            label: Text(_showPast ? 'Nascondi i passati' : 'Passati (${past.length})'),
          ),
          if (_showPast)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Opacity(opacity: 0.6, child: _grid(past, now)),
            ),
        ],
      ],
    );
  }

  Widget _header(String title, IconData icon, [int? count]) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 14),
        child: Row(
          children: [
            Icon(icon, color: Colors.white54, size: 18),
            const SizedBox(width: 8),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 8),
              Text('$count', style: const TextStyle(color: Colors.white38)),
            ],
          ],
        ),
      );

  List<Widget> _section(
    String title,
    IconData icon,
    List<TimeScenario> scenarios,
    DateTime now, {
    bool wide = false,
  }) {
    if (scenarios.isEmpty) return const [];
    return [
      _header(title, icon, scenarios.length),
      if (wide)
        for (final s in scenarios)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: _note(s, now, large: true),
          )
      else
        _grid(scenarios, now),
    ];
  }

  Widget _grid(List<TimeScenario> scenarios, DateTime now) => MasonryGridView.extent(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        // The pins stick out of the notes.
        clipBehavior: Clip.none,
        physics: const NeverScrollableScrollPhysics(),
        maxCrossAxisExtent: 260,
        mainAxisSpacing: 16,
        crossAxisSpacing: 12,
        itemCount: scenarios.length,
        itemBuilder: (_, i) => _note(scenarios[i], now),
      );

  Widget _note(TimeScenario s, DateTime now, {bool large = false}) => ScenarioNote(
        key: Key('board_note_${s.id}'),
        scenario: s,
        preview: _previews[s.id],
        now: now,
        large: large,
        onTap: () => widget.onOpen(s),
        onDelete: () => widget.onDelete(s),
      );
}
