import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/blocs/time_management/scenario_detail_bloc.dart';
import 'package:solducci/features/space/models/space_connection.dart';
import 'package:solducci/features/space/widgets/cross_space_create_overlay.dart';
import 'package:solducci/features/space/widgets/linked_space_summary_cards.dart';
import 'package:solducci/features/space/widgets/space_ring_icon.dart';
import 'package:solducci/features/time_management/widgets/edit_scenario_sheet.dart';
import 'package:solducci/features/time_management/widgets/scenario_detail_sections.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';

class EventDetailView extends StatelessWidget {
  final String scenarioId;
  final ScenarioDetailBloc? bloc;

  const EventDetailView({
    super.key,
    required this.scenarioId,
    this.bloc,
  });

  @override
  Widget build(BuildContext context) {
    if (bloc != null) {
      return BlocProvider<ScenarioDetailBloc>.value(
        value: bloc!,
        child: const _EventDetailBody(),
      );
    }
    return BlocProvider<ScenarioDetailBloc>(
      create: (_) => ScenarioDetailBloc()..add(LoadScenarioDetail(scenarioId)),
      child: const _EventDetailBody(),
    );
  }
}

class _EventDetailBody extends StatelessWidget {
  const _EventDetailBody();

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
              loaded?.scenario.title ?? 'Dettaglio Evento',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
            iconTheme: const IconThemeData(color: Colors.white),
            actions: [
              if (loaded != null)
                SpaceRingIconButton(
                  buttonKey: const Key('space_ring_header_btn'),
                  tooltip: 'Collega uno Spazio a questo evento',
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
                  tooltip: 'Modifica evento',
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
                  icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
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
        child: CircularProgressIndicator(color: Color(0xFF10B981)),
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
          accentColor: const Color(0xFF10B981),
          typeLabel: 'Evento',
          icon: Icons.event_rounded,
          onEditTap: () => showEditScenarioSheet(
            context,
            scenario: loaded.scenario,
            onSave: (updated) => context
                .read<ScenarioDetailBloc>()
                .add(UpdateScenarioRequested(updated)),
          ),
        ),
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
}
