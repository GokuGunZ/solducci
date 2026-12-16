import 'package:solducci/widgets/solducci_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/blocs/time_management/time_management_bloc.dart';
import 'package:solducci/blocs/time_management/time_management_event.dart';
import 'package:solducci/blocs/time_management/time_management_state.dart';
import 'package:solducci/features/time_management/models/radar_availability.dart';
import 'package:solducci/features/time_management/utils/scenario_dates.dart';
import 'package:solducci/features/time_management/widgets/radar_availability_modal.dart';
import 'package:solducci/features/time_management/widgets/radar_mosaic_tile.dart';
import 'package:solducci/features/time_management/widgets/scenario_board.dart';
import 'package:solducci/models/time_scenario.dart';

class TimeManagementHub extends StatelessWidget {
  const TimeManagementHub({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => TimeManagementBloc()..add(SubscribeToTimeScenarios()),
      child: const _TimeManagementHubView(),
    );
  }
}

class _TimeManagementHubView extends StatelessWidget {
  const _TimeManagementHubView();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212), // Deep dark mode
      appBar: SolducciAppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Bacheca',
          style: TextStyle(
            fontFamily: 'Inter',
            fontWeight: FontWeight.w700,
            fontSize: 24,
            color: Colors.white,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.add, color: Colors.white),
            onPressed: () => _showCreationBottomSheet(context),
          ),
          IconButton(
            tooltip: 'Abitudini',
            icon: const Icon(Icons.check_circle_outline, color: Colors.white70),
            onPressed: () => context.push('/habits'),
          ),
          IconButton(
            tooltip: 'Sveglie',
            icon: const Icon(Icons.alarm, color: Colors.white70),
            onPressed: () {
              context.push('/space/time_management/routines');
            },
          ),
        ],
      ),
      body: BlocBuilder<TimeManagementBloc, TimeManagementState>(
        builder: (context, state) {
          if (state is TimeManagementLoading || state is TimeManagementInitial) {
            return const Center(child: CircularProgressIndicator(color: Colors.pinkAccent));
          }

          if (state is TimeManagementError) {
            return Center(child: Text('Errore: ${state.message}', style: const TextStyle(color: Colors.red)));
          }

          if (state is TimeManagementLoaded) {
            return _buildContent(context, state);
          }

          return const SizedBox.shrink();
        },
      ),
    );
  }

  void _showCreationBottomSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Cosa vuoi organizzare?', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 24),
              _buildCreationOption(context, 'Viaggio', 'Pianifica con RSVP e Dispensa', Icons.flight_takeoff, const Color(0xFF6366F1), 'trip'),
              _buildCreationOption(context, 'Evento', 'Appuntamenti fissi e scadenze', Icons.event, const Color(0xFF10B981), 'event'),
              _buildCreationOption(context, 'Uscita Leggera', 'Sondaggi su dove e quando', Icons.local_bar, const Color(0xFFF43F5E), 'outing'),
              _buildCreationOption(context, 'Radar', 'Segnala che sei libero', Icons.radar, const Color(0xFF8B5CF6), 'availability'),
            ],
          ),
        );
      }
    );
  }

  Widget _buildCreationOption(BuildContext context, String title, String subtitle, IconData icon, Color color, String type) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: color.withOpacity(0.2), shape: BoxShape.circle),
        child: Icon(icon, color: color),
      ),
      title: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      subtitle: Text(subtitle, style: const TextStyle(color: Colors.white54)),
      onTap: () {
        context.pop(); // close bottom sheet
        context.push('/space/time_management/create/$type');
      },
    );
  }

  Widget _buildContent(BuildContext context, TimeManagementLoaded state) {
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Radar Section
            const Text(
              'Radar Disponibilità',
              style: TextStyle(
                fontFamily: 'Inter',
                fontWeight: FontWeight.w600,
                fontSize: 18,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 12),
            _buildRadarRow(state.radarScenarios),
            ScenarioBoard(
              scenarios: state.eventScenarios,
              onOpen: (s) => context.push(scenarioRoute(s)),
              onDelete: (s) async {
                final confirmed = await confirmDeleteScenario(context, s);
                if (confirmed && context.mounted) {
                  context.read<TimeManagementBloc>().add(DeleteTimeScenarioRequested(s.id));
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRadarRow(List<TimeScenario> radarScenarios) {
    return SizedBox(
      height: 124,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: radarScenarios.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            // Button to add my own availability
            return GestureDetector(
              onTap: () {
                context.push('/space/time_management/create/availability');
              },
              child: Container(
                width: 76,
                margin: const EdgeInsets.only(right: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white30, width: 2),
                      ),
                      child: const Icon(Icons.add, color: Colors.white54),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Nuovo',
                      style: TextStyle(color: Colors.white54, fontSize: 11),
                    ),
                  ],
                ),
              ),
            );
          }

          final scenario = radarScenarios[index - 1];
          final radarData = RadarAvailabilityData.fromScenario(scenario);
          return RadarMosaicTile(
            data: radarData,
            onTap: () => showRadarAvailabilityModal(
              context,
              data: radarData,
            ),
          );
        },
      ),
    );
  }
}
