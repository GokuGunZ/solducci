import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:solducci/models/time_scenario.dart';
import 'package:solducci/models/user_profile.dart';
import 'package:solducci/service/profile_service_cached.dart';
import 'package:solducci/widgets/common/user_profile_avatar.dart';

const _sheetBg = Color(0xFF141417);

/// RSVP buckets shown in the responders sheet, in chip order.
const rsvpResponderTabs = <({String status, String label, Color color})>[
  (status: 'attending', label: 'Confermati', color: Color(0xFF10B981)),
  (status: 'maybe', label: 'Forse', color: Color(0xFFF59E0B)),
  (status: 'declined', label: 'Assenti', color: Color(0xFFF43F5E)),
];

/// Opens a bottom sheet listing who answered what, with a sliding chip switch
/// (Confermati / Forse / Assenti) synced to a swipeable page per answer.
Future<void> showRsvpRespondersSheet(
  BuildContext context, {
  required List<TimeScenarioParticipant> participants,
  String initialStatus = 'attending',
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: _sheetBg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => RsvpRespondersSheet(
      participants: participants,
      initialStatus: initialStatus,
    ),
  );
}

class RsvpRespondersSheet extends StatefulWidget {
  final List<TimeScenarioParticipant> participants;
  final String initialStatus;

  const RsvpRespondersSheet({
    super.key,
    required this.participants,
    this.initialStatus = 'attending',
  });

  @override
  State<RsvpRespondersSheet> createState() => _RsvpRespondersSheetState();
}

class _RsvpRespondersSheetState extends State<RsvpRespondersSheet> {
  late int _index;
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    final i = rsvpResponderTabs.indexWhere((t) => t.status == widget.initialStatus);
    _index = i < 0 ? 0 : i;
    _pageController = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _select(int i) {
    setState(() => _index = i);
    _pageController.animateToPage(
      i,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height * 0.6;
    return SafeArea(
      child: SizedBox(
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SheetHandle(),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text(
                'Risposte RSVP',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (var i = 0; i < rsvpResponderTabs.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _StatusChip(
                        key: Key('rsvp_tab_${rsvpResponderTabs[i].status}'),
                        label:
                            '${rsvpResponderTabs[i].label} · ${_countFor(rsvpResponderTabs[i].status)}',
                        color: rsvpResponderTabs[i].color,
                        selected: i == _index,
                        onTap: () => _select(i),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: PageView(
                controller: _pageController,
                onPageChanged: (i) => setState(() => _index = i),
                children: [
                  for (final tab in rsvpResponderTabs)
                    _UserList(
                      userIds: widget.participants
                          .where((p) => p.rsvpStatus == tab.status)
                          .map((p) => p.userId)
                          .toList(),
                      emptyText: 'Nessuno in "${tab.label}"',
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  int _countFor(String status) =>
      widget.participants.where((p) => p.rsvpStatus == status).length;
}

/// Opens a bottom sheet with, for each poll, a titled separator per option
/// ("Proposta N" for labelled options, then "Orario N" for time-only ones)
/// followed by the users who voted it.
Future<void> showPollVotesSheet(
  BuildContext context, {
  required TimePollWithOptions bundle,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: _sheetBg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => PollVotesSheet(bundle: bundle),
  );
}

/// Orders poll options as the votes sheet shows them: labelled proposals
/// first ("Proposta N"), then time-only options ("Orario N").
List<({String title, TimePollOption option})> pollVoteSections(
  TimePollWithOptions bundle,
) {
  bool hasLabel(TimePollOption o) => o.label != null && o.label!.trim().isNotEmpty;
  final proposals = bundle.options.where(hasLabel).toList();
  final times = bundle.options.where((o) => !hasLabel(o)).toList();
  return [
    for (var i = 0; i < proposals.length; i++)
      (title: 'Proposta ${i + 1}', option: proposals[i]),
    for (var i = 0; i < times.length; i++)
      (title: 'Orario ${i + 1}', option: times[i]),
  ];
}

class PollVotesSheet extends StatelessWidget {
  final TimePollWithOptions bundle;

  const PollVotesSheet({super.key, required this.bundle});

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('EEE dd MMM · HH:mm', 'it_IT');
    final sections = pollVoteSections(bundle);
    final height = MediaQuery.of(context).size.height * 0.7;

    return SafeArea(
      child: SizedBox(
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
              child: Text(
                bundle.poll.title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                '${bundle.totalVotes} voti totali',
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 16),
                children: [
                  for (final s in sections) ...[
                    _SectionSeparator(
                      key: Key('poll_votes_section_${s.option.id}'),
                      title: s.title,
                      subtitle: [
                        if (s.option.label != null && s.option.label!.trim().isNotEmpty)
                          s.option.label!.trim(),
                        fmt.format(s.option.proposedStartTime.toLocal()),
                      ].join(' · '),
                      count: bundle.voteCountFor(s.option.id),
                    ),
                    _UserList(
                      userIds: (bundle.votesByOptionId[s.option.id] ?? const [])
                          .map((v) => v.userId)
                          .toList(),
                      emptyText: 'Nessun voto',
                      shrinkWrap: true,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 10),
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: Colors.white24,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _StatusChip({
    super.key,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? color.withOpacity(0.22) : const Color(0xFF1E1E22),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? color : Colors.white12),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? color : Colors.white70,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}

class _SectionSeparator extends StatelessWidget {
  final String title;
  final String subtitle;
  final int count;

  const _SectionSeparator({
    super.key,
    required this.title,
    required this.subtitle,
    required this.count,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title.toUpperCase(),
                  style: const TextStyle(
                    color: Color(0xFFF43F5E),
                    fontSize: 12,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
              ],
            ),
          ),
          Text(
            count == 1 ? '1 voto' : '$count voti',
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _UserList extends StatelessWidget {
  final List<String> userIds;
  final String emptyText;
  final bool shrinkWrap;

  const _UserList({
    required this.userIds,
    required this.emptyText,
    this.shrinkWrap = false,
  });

  @override
  Widget build(BuildContext context) {
    if (userIds.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Text(emptyText, style: const TextStyle(color: Colors.white38)),
      );
    }
    return ListView.builder(
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      itemCount: userIds.length,
      itemBuilder: (_, i) => _UserRow(userId: userIds[i]),
    );
  }
}

class _UserRow extends StatelessWidget {
  final String userId;

  const _UserRow({required this.userId});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<UserProfile?>(
      future: _loadProfile(userId),
      builder: (context, snapshot) {
        final name = snapshot.data?.nickname ?? '…';
        return ListTile(
          key: Key('responder_$userId'),
          dense: true,
          leading: UserProfileAvatar(
            userId: userId,
            displayName: snapshot.data?.nickname,
            radius: 16,
          ),
          title: Text(name, style: const TextStyle(color: Colors.white)),
        );
      },
    );
  }

  static Future<UserProfile?> _loadProfile(String userId) async {
    try {
      return await ProfileServiceCached().getCachedProfile(userId);
    } catch (_) {
      return null;
    }
  }
}
