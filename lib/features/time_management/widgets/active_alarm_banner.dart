import 'package:flutter/material.dart';
import 'package:solducci/features/time_management/services/alarm_platform.dart';

/// Red banner shown while an alarm is ringing, with stop / snooze and a tap
/// to open the full-screen alarm page. Hidden when nothing rings.
class ActiveAlarmBanner extends StatefulWidget {
  const ActiveAlarmBanner({super.key, this.padding = const EdgeInsets.only(bottom: 16)});

  final EdgeInsetsGeometry padding;

  @override
  State<ActiveAlarmBanner> createState() => _ActiveAlarmBannerState();
}

class _ActiveAlarmBannerState extends State<ActiveAlarmBanner> with WidgetsBindingObserver {
  static const _platform = AlarmPlatform();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _platform.refreshRinging();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _platform.refreshRinging();
  }

  @override
  Widget build(BuildContext context) {
    if (!AlarmPlatform.isSupported) return const SizedBox.shrink();
    return ValueListenableBuilder<RingingAlarm?>(
      valueListenable: _platform.ringing,
      builder: (context, alarm, _) =>
          alarm == null ? const SizedBox.shrink() : _buildBanner(context, alarm),
    );
  }

  Widget _buildBanner(BuildContext context, RingingAlarm alarm) {
    final title = alarm.title.isEmpty ? 'Sveglia' : alarm.title;
    return Padding(
      padding: widget.padding,
      child: Material(
        key: const Key('active_alarm_banner'),
        color: const Color(0xFFEF4444),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _platform.openRinging,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.alarm, color: Colors.white),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Sveglia in corso: $title',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          if (alarm.label.isNotEmpty)
                            Text(alarm.label, style: const TextStyle(color: Colors.white70)),
                        ],
                      ),
                    ),
                    const Icon(Icons.open_in_full, color: Colors.white70, size: 18),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      key: const Key('active_alarm_snooze'),
                      style: TextButton.styleFrom(foregroundColor: Colors.white),
                      onPressed: () => _platform.snoozeRinging(),
                      child: Text('Posticipa ${alarm.snoozeMinutes} min'),
                    ),
                    const SizedBox(width: 4),
                    FilledButton.icon(
                      key: const Key('active_alarm_dismiss'),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFFB91C1C),
                      ),
                      onPressed: _platform.dismissRinging,
                      icon: const Icon(Icons.alarm_off),
                      label: const Text('Spegni'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
