import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:solducci/blocs/time_management/scenario_detail_bloc.dart';
import 'package:solducci/features/space/models/space_connection.dart';
import 'package:solducci/features/space/widgets/cross_space_create_overlay.dart';
import 'package:solducci/features/space/widgets/linked_space_summary_cards.dart';
import 'package:solducci/features/space/widgets/space_ring_icon.dart';
import 'package:solducci/features/time_management/widgets/edit_scenario_sheet.dart';
import 'package:solducci/features/time_management/widgets/scenario_detail_sections.dart';
import 'package:solducci/features/time_management/widgets/scenario_responders_sheets.dart';
import 'package:solducci/models/time_scenario.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';

class OutingDetailView extends StatelessWidget {
  final String scenarioId;
  final ScenarioDetailBloc? bloc;

  const OutingDetailView({
    super.key,
    required this.scenarioId,
    this.bloc,
  });

  @override
  Widget build(BuildContext context) {
    if (bloc != null) {
      return BlocProvider<ScenarioDetailBloc>.value(
        value: bloc!,
        child: const _OutingDetailBody(),
      );
    }
    return BlocProvider<ScenarioDetailBloc>(
      create: (_) => ScenarioDetailBloc()..add(LoadScenarioDetail(scenarioId)),
      child: const _OutingDetailBody(),
    );
  }
}

class _OutingDetailBody extends StatelessWidget {
  const _OutingDetailBody();

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ScenarioDetailBloc, ScenarioDetailState>(
      listener: (context, state) {
        if (state is ScenarioDetailLoaded) {
          if (state.isDeleted) {
            Navigator.of(context).maybePop();
          } else if (state.actionError != null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Errore: ${state.actionError}')),
            );
          }
        }
      },
      builder: (context, state) {
        final loaded = state is ScenarioDetailLoaded ? state : null;
        return Scaffold(
          backgroundColor: const Color(0xFF09090B),
          appBar: SolducciAppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Text(
              loaded?.scenario.title ?? 'Dettaglio Uscita',
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.bold),
            ),
            iconTheme: const IconThemeData(color: Colors.white),
            actions: [
              if (loaded != null)
                SpaceRingIconButton(
                  buttonKey: const Key('space_ring_header_btn'),
                  tooltip: 'Collega uno Spazio a questa uscita',
                  onPressed: () async {
                    final created = await showCrossSpaceCreateOverlay(
                      context,
                      origin: SpaceOrigin.forTimeScenario(
                        sourceDocumentId: loaded.scenario.documentId,
                        scenarioType: loaded.scenario.scenarioType,
                        scenarioTitle: loaded.scenario.title,
                      ),
                    );
                    if (created != null && context.mounted) {
                      context
                          .read<ScenarioDetailBloc>()
                          .add(const RefreshLinkedDocumentsRequested());
                    }
                  },
                ),
              if (loaded != null)
                IconButton(
                  key: const Key('edit_scenario_appbar_btn'),
                  tooltip: 'Modifica uscita',
                  icon: const Icon(Icons.edit_outlined, color: Colors.white70),
                  onPressed: loaded.isActionBusy
                      ? null
                      : () => showEditScenarioSheet(
                            context,
                            scenario: loaded.scenario,
                            onSave: (updated) => context
                                .read<ScenarioDetailBloc>()
                                .add(UpdateScenarioRequested(updated)),
                          ),
                ),
              if (loaded != null)
                IconButton(
                  icon:
                      const Icon(Icons.delete_outline, color: Colors.redAccent),
                  onPressed: loaded.isActionBusy
                      ? null
                      : () async {
                          final ok = await confirmDeleteScenarioDialog(
                            context,
                            loaded.scenario.title,
                          );
                          if (ok && context.mounted) {
                            context
                                .read<ScenarioDetailBloc>()
                                .add(const DeleteCurrentScenarioRequested());
                          }
                        },
                ),
            ],
          ),
          body: _buildBody(context, state),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, ScenarioDetailState state) {
    if (state is ScenarioDetailLoading || state is ScenarioDetailInitial) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFFF43F5E)),
      );
    }
    if (state is ScenarioDetailNotFound) {
      return const ScenarioNotFoundBody();
    }
    if (state is ScenarioDetailError) {
      return Center(
        child: Text(
          'Errore: ${state.message}',
          style: const TextStyle(color: Colors.redAccent),
        ),
      );
    }

    final loaded = state as ScenarioDetailLoaded;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ScenarioHeaderCard(
          scenario: loaded.scenario,
          accentColor: const Color(0xFFF43F5E),
          typeLabel: 'Uscita',
          icon: Icons.local_bar_rounded,
          onEditTap: () => showEditScenarioSheet(
            context,
            scenario: loaded.scenario,
            onSave: (updated) => context
                .read<ScenarioDetailBloc>()
                .add(UpdateScenarioRequested(updated)),
          ),
        ),
        const SizedBox(height: 16),
        _buildPollsSection(context, loaded),
        const SizedBox(height: 16),
        ScenarioRsvpSection(
          currentStatus: loaded.myRsvpStatus,
          attendingCount: loaded.attendingCount,
          maybeCount: loaded.maybeCount,
          declinedCount: loaded.declinedCount,
          isBusy: loaded.isActionBusy,
          participants: loaded.participants,
          onSelectStatus: (status) {
            context.read<ScenarioDetailBloc>().add(UpdateRsvpRequested(status));
          },
        ),
        LinkedSpaceSummaryCards(
          linkedDocuments: loaded.linkedDocuments,
          onAddForSpace: (space) async {
            final created = await showCrossSpaceCreateOverlay(
              context,
              origin: SpaceOrigin.forTimeScenario(
                sourceDocumentId: loaded.scenario.documentId,
                scenarioType: loaded.scenario.scenarioType,
                scenarioTitle: loaded.scenario.title,
              ),
              preselectedSpace: space,
            );
            if (created != null && context.mounted) {
              context
                  .read<ScenarioDetailBloc>()
                  .add(const RefreshLinkedDocumentsRequested());
            }
          },
          onOpenDocument: (doc) => context.push(doc.detailRoute),
        ),
      ],
    );
  }

  Widget _buildPollsSection(BuildContext context, ScenarioDetailLoaded loaded) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF141417),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.poll_rounded,
                  color: Color(0xFFF43F5E), size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Sondaggi (Time Polling)',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              TextButton.icon(
                key: const Key('create_poll_btn'),
                onPressed: loaded.isActionBusy
                    ? null
                    : () => _showCreatePollSheet(context, loaded.scenario),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Nuovo'),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFF43F5E),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (loaded.polls.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Nessun sondaggio attivo. Proponi opzioni di orario o luogo per decidere insieme.',
                style: TextStyle(color: Colors.white54, fontSize: 13),
              ),
            )
          else
            ...loaded.polls.map(
              (pollBundle) => Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: _PollCard(
                  bundle: pollBundle,
                  currentUserId: loaded.currentUserId,
                  isBusy: loaded.isActionBusy,
                  onToggleVote: (optionId) {
                    HapticFeedback.lightImpact();
                    context
                        .read<ScenarioDetailBloc>()
                        .add(TogglePollVoteRequested(optionId));
                  },
                  onClosePoll: (winningOption) {
                    context.read<ScenarioDetailBloc>().add(
                          ClosePollRequested(
                            pollId: pollBundle.poll.id,
                            winningOption: winningOption,
                          ),
                        );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _showCreatePollSheet(BuildContext context, TimeScenario scenario) {
    final titleController = TextEditingController(text: 'Quando e dove?');
    final optionLabelController = TextEditingController();
    final List<({DateTime startTime, DateTime? endTime, String? label})>
        draftOptions = [];
    DateTime pickedDate = scenario.startDate.toLocal();
    TimeOfDay pickedTime = TimeOfDay.fromDateTime(scenario.startDate.toLocal());
    bool hasPickedSlotDateTime = false;
    final bloc = context.read<ScenarioDetailBloc>();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141417),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final fmt = DateFormat('dd MMM · HH:mm', 'it_IT');
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Nuovo Sondaggio',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: titleController,
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Domanda / Titolo',
                        labelStyle: TextStyle(color: Colors.white54),
                        filled: true,
                        fillColor: Color(0xFF1E1E22),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(12)),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: optionLabelController,
                            style: const TextStyle(color: Colors.white),
                            decoration: const InputDecoration(
                              hintText: 'Luogo o proposta (opzionale)',
                              hintStyle: TextStyle(color: Colors.white30),
                              filled: true,
                              fillColor: Color(0xFF1E1E22),
                              border: OutlineInputBorder(
                                borderRadius:
                                    BorderRadius.all(Radius.circular(12)),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (!hasPickedSlotDateTime)
                          IconButton(
                            key: const Key('poll_slot_time_icon_btn'),
                            tooltip: 'Data/Ora opzione',
                            icon: const Icon(Icons.schedule,
                                color: Color(0xFFF43F5E)),
                            onPressed: () async {
                              final d = await showDatePicker(
                                context: ctx,
                                initialDate: pickedDate,
                                firstDate: DateTime.now()
                                    .subtract(const Duration(days: 1)),
                                lastDate: DateTime.now()
                                    .add(const Duration(days: 365)),
                              );
                              if (d == null || !ctx.mounted) return;
                              final t = await showTimePicker(
                                context: ctx,
                                initialTime: pickedTime,
                              );
                              if (!ctx.mounted) return;
                              setSheetState(() {
                                pickedDate = d;
                                if (t != null) pickedTime = t;
                                hasPickedSlotDateTime = true;
                              });
                            },
                          )
                        else
                          InkWell(
                            key: const Key('poll_slot_two_line_btn'),
                            borderRadius: BorderRadius.circular(10),
                            onTap: () async {
                              final d = await showDatePicker(
                                context: ctx,
                                initialDate: pickedDate,
                                firstDate: DateTime.now()
                                    .subtract(const Duration(days: 1)),
                                lastDate: DateTime.now()
                                    .add(const Duration(days: 365)),
                              );
                              if (d == null || !ctx.mounted) return;
                              final t = await showTimePicker(
                                context: ctx,
                                initialTime: pickedTime,
                              );
                              if (!ctx.mounted) return;
                              setSheetState(() {
                                pickedDate = d;
                                if (t != null) pickedTime = t;
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    const Color(0xFFF43F5E).withOpacity(0.16),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFFF43F5E),
                                  width: 1.2,
                                ),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    DateFormat('dd MMM', 'it_IT')
                                        .format(pickedDate),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${pickedTime.hour.toString().padLeft(2, '0')}:${pickedTime.minute.toString().padLeft(2, '0')}',
                                    style: const TextStyle(
                                      color: Color(0xFFF43F5E),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        IconButton(
                          key: const Key('poll_add_option_btn'),
                          tooltip: hasPickedSlotDateTime
                              ? 'Aggiungi opzione'
                              : 'Scegli prima data e ora',
                          icon: Icon(
                            Icons.add_circle,
                            color: hasPickedSlotDateTime
                                ? const Color(0xFF10B981)
                                : Colors.white24,
                          ),
                          // An option always needs an explicitly chosen time:
                          // otherwise an "empty" proposal defaulting to the
                          // outing start could be added.
                          onPressed: !hasPickedSlotDateTime
                              ? null
                              : () {
                                  final slot = DateTime(
                                    pickedDate.year,
                                    pickedDate.month,
                                    pickedDate.day,
                                    pickedTime.hour,
                                    pickedTime.minute,
                                  );
                                  final label =
                                      optionLabelController.text.trim();
                                  setSheetState(() {
                                    draftOptions.add((
                                      startTime: slot,
                                      endTime: null,
                                      label: label.isEmpty ? null : label,
                                    ));
                                    optionLabelController.clear();
                                    hasPickedSlotDateTime = false;
                                  });
                                },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ...draftOptions.asMap().entries.map((entry) {
                      final opt = entry.value;
                      final display = opt.label != null
                          ? '${opt.label} · ${fmt.format(opt.startTime)}'
                          : fmt.format(opt.startTime);
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.radio_button_unchecked,
                            color: Color(0xFFF43F5E), size: 18),
                        title: Text(display,
                            style: const TextStyle(color: Colors.white)),
                        trailing: IconButton(
                          icon: const Icon(Icons.close,
                              color: Colors.white38, size: 18),
                          onPressed: () => setSheetState(
                              () => draftOptions.removeAt(entry.key)),
                        ),
                      );
                    }),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFF43F5E),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: draftOptions.length < 2
                            ? null
                            : () {
                                bloc.add(
                                  CreatePollRequested(
                                    title: titleController.text.trim().isEmpty
                                        ? 'Sondaggio'
                                        : titleController.text.trim(),
                                    options: List.of(draftOptions),
                                  ),
                                );
                                Navigator.pop(sheetCtx);
                              },
                        child: Text(
                          draftOptions.length < 2
                              ? 'Aggiungi almeno 2 opzioni'
                              : 'Crea Sondaggio',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _PollCard extends StatelessWidget {
  final TimePollWithOptions bundle;
  final String? currentUserId;
  final bool isBusy;
  final ValueChanged<String> onToggleVote;
  final ValueChanged<TimePollOption?> onClosePoll;

  const _PollCard({
    required this.bundle,
    required this.currentUserId,
    required this.isBusy,
    required this.onToggleVote,
    required this.onClosePoll,
  });

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('dd MMM · HH:mm', 'it_IT');
    final isClosed = bundle.poll.isClosed;
    final totalVotes = bundle.totalVotes;
    final leader = bundle.leadingOption;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E22),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isClosed
              ? Colors.white12
              : const Color(0xFFF43F5E).withOpacity(0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  bundle.poll.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isClosed
                      ? Colors.white10
                      : const Color(0xFF10B981).withOpacity(0.18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  isClosed ? 'CHIUSO' : 'APERTO',
                  style: TextStyle(
                    color: isClosed ? Colors.white54 : const Color(0xFF10B981),
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...bundle.options.map((opt) {
            final votes = bundle.voteCountFor(opt.id);
            final voted = bundle.hasUserVoted(opt.id, currentUserId);
            final ratio = totalVotes > 0 ? votes / totalVotes : 0.0;
            final isLeader = isClosed && leader != null && leader.id == opt.id;
            final labelText = (opt.label != null && opt.label!.isNotEmpty)
                ? '${opt.label} · ${fmt.format(opt.proposedStartTime.toLocal())}'
                : fmt.format(opt.proposedStartTime.toLocal());

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                key: Key('poll_opt_${opt.id}'),
                onTap: (isClosed || isBusy) ? null : () => onToggleVote(opt.id),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: voted
                        ? const Color(0xFFF43F5E).withOpacity(0.18)
                        : const Color(0xFF141417),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isLeader
                          ? const Color(0xFF10B981)
                          : (voted ? const Color(0xFFF43F5E) : Colors.white10),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            voted
                                ? Icons.check_circle
                                : Icons.radio_button_unchecked,
                            size: 16,
                            color: voted
                                ? const Color(0xFFF43F5E)
                                : Colors.white38,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              labelText,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 13),
                            ),
                          ),
                          Text(
                            '$votes',
                            style: TextStyle(
                              color: isLeader
                                  ? const Color(0xFF10B981)
                                  : Colors.white70,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: ratio,
                          minHeight: 4,
                          backgroundColor: Colors.white10,
                          color: isLeader
                              ? const Color(0xFF10B981)
                              : const Color(0xFFF43F5E),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          Row(
            children: [
              TextButton.icon(
                key: Key('poll_votes_${bundle.poll.id}'),
                onPressed: () => showPollVotesSheet(context, bundle: bundle),
                icon: const Icon(Icons.people_alt_outlined, size: 15),
                label: Text(
                  'Vedi voti ($totalVotes)',
                  style: const TextStyle(fontSize: 12),
                ),
                style: TextButton.styleFrom(foregroundColor: Colors.white70),
              ),
              const Spacer(),
              if (!isClosed)
                Flexible(
                  child: TextButton.icon(
                    key: Key('close_poll_${bundle.poll.id}'),
                    onPressed: isBusy ? null : () => onClosePoll(leader),
                    icon: const Icon(Icons.lock_outline, size: 15),
                    label: Text(
                      leader != null
                          ? 'Chiudi e applica vincitore'
                          : 'Chiudi sondaggio',
                      style: const TextStyle(fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                    style:
                        TextButton.styleFrom(foregroundColor: Colors.white70),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
