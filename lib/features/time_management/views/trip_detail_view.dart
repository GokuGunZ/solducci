import 'package:flutter/material.dart';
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
import 'package:solducci/widgets/solducci_app_bar.dart';

class TripDetailView extends StatelessWidget {
  final String scenarioId;
  final ScenarioDetailBloc? bloc;

  const TripDetailView({
    super.key,
    required this.scenarioId,
    this.bloc,
  });

  @override
  Widget build(BuildContext context) {
    if (bloc != null) {
      return BlocProvider<ScenarioDetailBloc>.value(
        value: bloc!,
        child: const _TripDetailBody(),
      );
    }
    return BlocProvider<ScenarioDetailBloc>(
      create: (_) => ScenarioDetailBloc()..add(LoadScenarioDetail(scenarioId)),
      child: const _TripDetailBody(),
    );
  }
}

class _TripDetailBody extends StatelessWidget {
  const _TripDetailBody();

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ScenarioDetailBloc, ScenarioDetailState>(
      listener: (context, state) {
        if (state is ScenarioDetailLoaded) {
          if (state.isDeleted) {
            Navigator.of(context).maybePop();
          } else if (state.openedGhostPantryDocId != null) {
            context.push('/space/pantry/detail/${state.openedGhostPantryDocId}');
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
              loaded?.scenario.title ?? 'Dettaglio Viaggio',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
            iconTheme: const IconThemeData(color: Colors.white),
            actions: [
              if (loaded != null)
                SpaceRingIconButton(
                  buttonKey: const Key('space_ring_header_btn'),
                  tooltip: 'Collega uno Spazio a questo viaggio',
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
                  tooltip: 'Modifica viaggio',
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
        child: CircularProgressIndicator(color: Color(0xFF6366F1)),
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
          accentColor: const Color(0xFF6366F1),
          typeLabel: 'Viaggio',
          icon: Icons.flight_takeoff_rounded,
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
        const SizedBox(height: 16),
        _buildTripExpensesSection(context, loaded),
        const SizedBox(height: 16),
        _buildGhostPantrySection(context, loaded),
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

  Widget _buildTripExpensesSection(BuildContext context, ScenarioDetailLoaded loaded) {
    final currencyFmt = NumberFormat.currency(locale: 'it_IT', symbol: '€');
    final dateFmt = DateFormat('dd MMM', 'it_IT');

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
              const Icon(Icons.account_balance_wallet_outlined, color: Color(0xFF6366F1), size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Spese Viaggio',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                currencyFmt.format(loaded.totalLinkedExpenses),
                style: const TextStyle(
                  color: Color(0xFF6366F1),
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              IconButton(
                key: const Key('trip_add_expense_btn'),
                tooltip: 'Aggiungi spesa al viaggio',
                icon: const Icon(Icons.add_circle_outline, color: Color(0xFF6366F1), size: 20),
                onPressed: loaded.isActionBusy
                    ? null
                    : () => _showAddTripExpenseSheet(context),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (loaded.linkedExpenses.isEmpty)
            const Text(
              'Nessuna spesa ancora collegata a questo viaggio.',
              style: TextStyle(color: Colors.white54, fontSize: 13),
            )
          else
            ...loaded.linkedExpenses.take(5).map(
              (exp) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            exp.description,
                            style: const TextStyle(color: Colors.white, fontSize: 14),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            dateFmt.format(exp.date.toLocal()),
                            style: const TextStyle(color: Colors.white38, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      currencyFmt.format(exp.amount.abs()),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _showAddTripExpenseSheet(BuildContext context) {
    final descController = TextEditingController();
    final amountController = TextEditingController();
    final bloc = context.read<ScenarioDetailBloc>();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141417),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(sheetCtx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Aggiungi spesa al viaggio',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const Key('trip_expense_desc_field'),
                controller: descController,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Descrizione (es. Volo A/R, Hotel)',
                  labelStyle: TextStyle(color: Colors.white54),
                  filled: true,
                  fillColor: Color(0xFF1E1E22),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('trip_expense_amount_field'),
                controller: amountController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Importo (€)',
                  labelStyle: TextStyle(color: Colors.white54),
                  prefixText: '€ ',
                  prefixStyle: TextStyle(color: Color(0xFF6366F1), fontWeight: FontWeight.bold),
                  filled: true,
                  fillColor: Color(0xFF1E1E22),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const Key('trip_expense_save_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF6366F1),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () {
                    final desc = descController.text.trim();
                    final parsed = double.tryParse(
                      amountController.text.trim().replaceAll(',', '.'),
                    );
                    if (desc.isEmpty || parsed == null || parsed <= 0) return;
                    bloc.add(
                      AddLinkedExpenseRequested(description: desc, amount: parsed),
                    );
                    Navigator.pop(sheetCtx);
                  },
                  child: const Text(
                    'Salva Spesa',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildGhostPantrySection(BuildContext context, ScenarioDetailLoaded loaded) {
    final hasPantryDoc = loaded.scenario.ghostPantryDocumentId != null &&
        loaded.scenario.ghostPantryDocumentId!.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF141417),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF10B981).withOpacity(0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.kitchen_outlined, color: Color(0xFF10B981), size: 20),
              SizedBox(width: 8),
              Text(
                'Dispensa Viaggio (Ghost Pantry)',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            hasPantryDoc
                ? 'Dispensa dedicata pronta per gestire scorte e cosa portare.'
                : 'Crea una dispensa isolata dedicata a questo viaggio senza mischiarla con quella di casa.',
            style: const TextStyle(color: Colors.white60, fontSize: 13),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              key: const Key('ghost_pantry_action_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: loaded.isActionBusy
                  ? null
                  : () {
                      context
                          .read<ScenarioDetailBloc>()
                          .add(const OpenOrCreateGhostPantryRequested());
                    },
              icon: Icon(hasPantryDoc ? Icons.open_in_new_rounded : Icons.add_rounded, size: 18),
              label: Text(
                hasPantryDoc ? 'Apri Dispensa Viaggio' : 'Attiva Dispensa Viaggio',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
