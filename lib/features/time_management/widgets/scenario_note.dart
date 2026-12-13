import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:solducci/features/time_management/models/scenario_preview.dart';
import 'package:solducci/features/time_management/utils/scenario_dates.dart';
import 'package:solducci/models/time_scenario.dart';

/// A note pinned on the Bacheca.
class ScenarioNote extends StatelessWidget {
  static const _warning = Color(0xFFF59E0B);

  final TimeScenario scenario;

  /// Null while loading.
  final ScenarioPreview? preview;
  final DateTime now;
  final bool large;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const ScenarioNote({
    super.key,
    required this.scenario,
    required this.preview,
    required this.now,
    this.large = false,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final style = scenarioStyle(scenario.scenarioType);
    final paper = Color.alphaBlend(style.color.withOpacity(0.13), const Color(0xFF1E1E1E));
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Material(
          color: paper,
          elevation: 4,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: style.color.withOpacity(0.35)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.fromLTRB(14, 18, 14, large ? 16 : 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildTop(style.label, style.color),
                  const SizedBox(height: 10),
                  Text(
                    scenario.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: large ? 20 : 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  _line(Icons.schedule, describeScenarioDate(scenario, now: now)),
                  if (scenario.location?.isNotEmpty ?? false)
                    _line(Icons.place_outlined, scenario.location!),
                  if (preview case final p?) ..._details(p, style.color),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          top: -8,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Center(
              child: Icon(
                Icons.push_pin,
                size: 22,
                color: style.color,
                shadows: const [Shadow(blurRadius: 4, offset: Offset(0, 2))],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTop(String label, Color color) {
    final countdown = _countdown;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _dateLeaf(color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label.toUpperCase(),
                style: TextStyle(
                  color: color,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.6,
                ),
              ),
              if (countdown != null)
                Text(
                  countdown,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          width: 28,
          height: 28,
          child: PopupMenuButton<void>(
            padding: EdgeInsets.zero,
            iconSize: 18,
            tooltip: 'Altro',
            icon: const Icon(Icons.more_vert, color: Colors.white38),
            itemBuilder: (_) => [
              PopupMenuItem(onTap: onDelete, child: const Text('Elimina')),
            ],
          ),
        ),
      ],
    );
  }

  static int _daysBetween(DateTime a, DateTime b) =>
      DateTime.utc(b.year, b.month, b.day)
          .difference(DateTime.utc(a.year, a.month, a.day))
          .inDays;

  bool get _isPast => scenarioDays(scenario).last.isBefore(DateUtils.dateOnly(now));

  String? get _countdown {
    if (scenario.isDateTentative || _isPast) return null;
    return switch (_daysBetween(now, scenarioDays(scenario).first)) {
      0 => 'Oggi',
      1 => 'Domani',
      final left when left > 1 => 'Tra $left giorni',
      _ => 'In corso',
    };
  }

  /// A tear-off calendar page, or a question mark while the date is open.
  Widget _dateLeaf(Color color) {
    final first = scenarioDays(scenario).first;
    final open = scenario.isDateTentative;
    return Container(
      width: 40,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            color: color,
            padding: const EdgeInsets.symmetric(vertical: 1),
            child: Text(
              open ? '· · ·' : DateFormat('MMM', 'it_IT').format(first).toUpperCase(),
              textAlign: TextAlign.center,
              maxLines: 1,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text(
              open ? '?' : '${first.day}',
              style: const TextStyle(
                color: Colors.black87,
                fontSize: 18,
                height: 1.1,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _line(IconData icon, String text, {Color color = Colors.white70}) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 14, color: color),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontSize: 13),
              ),
            ),
          ],
        ),
      );

  List<Widget> _details(ScenarioPreview p, Color color) {
    final answers = [
      if (p.attending > 0)
        '${p.attending} ${p.attending == 1 ? 'partecipa' : 'partecipano'}',
      if (p.maybe > 0) '${p.maybe} forse',
      if (p.declined > 0) '${p.declined} no',
    ];
    return [
      if (scenario.scenarioType == 'trip') ...[
        _line(Icons.nights_stay_outlined, _nights),
        if (p.expensesCount > 0)
          _line(
            Icons.payments_outlined,
            '${NumberFormat.currency(locale: 'it_IT', symbol: '€').format(p.expensesTotal)}'
            ' in ${p.expensesCount} ${p.expensesCount == 1 ? 'spesa' : 'spese'}',
          ),
        if (p.pantryItems case final count?)
          _line(
            Icons.shopping_basket_outlined,
            count == 0 ? 'Dispensa vuota' : 'Dispensa: $count ${count == 1 ? 'cosa' : 'cose'}',
          ),
      ],
      if (answers.isNotEmpty) _line(Icons.group_outlined, answers.join(' · ')),
      if (p.openPoll case final poll?) ..._poll(poll, p, color),
      if (!_isPast)
        switch (p.myRsvp) {
          'attending' =>
            _line(Icons.check_circle, 'Ci sei', color: const Color(0xFF10B981)),
          'maybe' => _line(Icons.help_outline, 'Hai risposto forse', color: _warning),
          'declined' =>
            _line(Icons.cancel_outlined, 'Non ci sei', color: Colors.white38),
          _ => _line(
              Icons.mark_email_unread_outlined,
              'Devi ancora rispondere',
              color: _warning,
            ),
        },
    ];
  }

  String get _nights {
    final days = scenarioDays(scenario);
    final nights = _daysBetween(days.first, days.last);
    return nights == 0 ? 'In giornata' : '$nights ${nights == 1 ? 'notte' : 'notti'}';
  }

  List<Widget> _poll(TimePollWithOptions poll, ScenarioPreview p, Color color) {
    final ranked = [...poll.options]
      ..sort((a, b) => poll.voteCountFor(b.id).compareTo(poll.voteCountFor(a.id)));
    final total = poll.totalVotes;
    return [
      const SizedBox(height: 8),
      _line(
        Icons.how_to_vote,
        '${poll.poll.title} · ${p.voters} ${p.voters == 1 ? 'votante' : 'votanti'}',
      ),
      for (final option in ranked.take(3))
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      (option.label?.isNotEmpty ?? false)
                          ? option.label!
                          : DateFormat('EEE d MMM · HH:mm', 'it_IT')
                              .format(option.proposedStartTime.toLocal()),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ),
                  Text(
                    '${poll.voteCountFor(option.id)}',
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              LinearProgressIndicator(
                value: total == 0 ? 0 : poll.voteCountFor(option.id) / total,
                minHeight: 4,
                borderRadius: BorderRadius.circular(2),
                color: color,
                backgroundColor: Colors.white10,
              ),
            ],
          ),
        ),
      if (poll.options.isNotEmpty && !p.hasVoted)
        _line(Icons.touch_app_outlined, 'Non hai ancora votato', color: _warning),
    ];
  }
}
