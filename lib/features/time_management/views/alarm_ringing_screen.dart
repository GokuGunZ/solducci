import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// Root of the `alarmMain` entrypoint: only the ringing page, no login needed.
class AlarmRingingApp extends StatelessWidget {
  const AlarmRingingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const AlarmRingingScreen(),
    );
  }
}

/// Immersive page opened by the native alarm: time, what it is for, snooze, stop.
class AlarmRingingScreen extends StatefulWidget {
  const AlarmRingingScreen({super.key});

  static const channel = MethodChannel('com.gokugunz.solducci/alarm_screen');

  @override
  State<AlarmRingingScreen> createState() => _AlarmRingingScreenState();
}

class _AlarmRingingScreenState extends State<AlarmRingingScreen>
    with SingleTickerProviderStateMixin {
  static const _accent = Color(0xFFF59E0B);

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  )..repeat();
  late final Timer _ticker;
  DateTime _now = DateTime.now();
  String _title = '';
  String _label = '';
  int _snoozeMinutes = 10;
  bool _answered = false;

  @override
  void initState() {
    super.initState();
    // Not `immersive`: Android would cover the alarm with its "viewing full
    // screen" hint the first time.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ));
    _ticker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() => _now = DateTime.now()),
    );
    AlarmRingingScreen.channel.setMethodCallHandler((call) async {
      if (call.method == 'ringing') _show(call.arguments as Map);
    });
    _load();
  }

  Future<void> _load() async {
    final ringing =
        await AlarmRingingScreen.channel.invokeMapMethod<String, dynamic>('getRinging');
    if (ringing != null) _show(ringing);
  }

  void _show(Map<dynamic, dynamic> ringing) {
    if (!mounted) return;
    setState(() {
      _title = ringing['title'] as String? ?? '';
      _label = ringing['label'] as String? ?? '';
      _snoozeMinutes = ringing['snoozeMinutes'] as int? ?? 10;
    });
  }

  @override
  void dispose() {
    _ticker.cancel();
    _pulse.dispose();
    AlarmRingingScreen.channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _answer(String method, [Object? argument]) async {
    if (_answered) return;
    setState(() => _answered = true);
    HapticFeedback.mediumImpact();
    await AlarmRingingScreen.channel.invokeMethod(method, argument);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Leaving the page must not look like stopping the alarm.
      canPop: false,
      child: Scaffold(
        body: Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF1E1B4B), Color(0xFF3B0764), Color(0xFF09090B)],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
              child: Column(
                children: [
                  Text(
                    toBeginningOfSentenceCase(
                      DateFormat('EEEE d MMMM', 'it_IT').format(_now),
                    ),
                    style: const TextStyle(color: Colors.white70, fontSize: 18),
                  ),
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildPulsingBell(),
                            const SizedBox(height: 28),
                            Text(
                              DateFormat('HH:mm').format(_now),
                              key: const Key('alarm_time'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 104,
                                height: 1,
                                fontWeight: FontWeight.w200,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(height: 20),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 340),
                              child: Text(
                                _title.isEmpty ? 'Sveglia' : _title,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (_label.isNotEmpty)
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 340),
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    _label,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: Colors.white70, fontSize: 18),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _buildSnooze(),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 64,
                    child: OutlinedButton.icon(
                      key: const Key('alarm_dismiss_btn'),
                      onPressed: _answered ? null : () => _answer('dismiss'),
                      icon: const Icon(Icons.alarm_off),
                      label: const Text(
                        'Spegni',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white54, width: 1.5),
                        shape: const StadiumBorder(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPulsingBell() {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) => Container(
        width: 96,
        height: 96,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: _accent.withOpacity(0.18),
          boxShadow: [
            BoxShadow(
              color: _accent.withOpacity(0.45 * (1 - _pulse.value)),
              spreadRadius: 36 * _pulse.value,
              blurRadius: 12,
            ),
          ],
        ),
        child: child,
      ),
      child: const Icon(Icons.alarm, color: _accent, size: 48),
    );
  }

  Widget _buildSnooze() {
    void change(int delta) => setState(
          () => _snoozeMinutes = (_snoozeMinutes + delta).clamp(1, 60),
        );
    return Row(
      children: [
        IconButton.filledTonal(
          key: const Key('alarm_snooze_less'),
          tooltip: 'Posticipa di meno',
          onPressed: _answered ? null : () => change(_snoozeMinutes > 5 ? -5 : -1),
          icon: const Icon(Icons.remove),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SizedBox(
            height: 72,
            child: FilledButton(
              key: const Key('alarm_snooze_btn'),
              onPressed: _answered ? null : () => _answer('snooze', _snoozeMinutes),
              style: FilledButton.styleFrom(
                backgroundColor: _accent,
                foregroundColor: Colors.black,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              child: FittedBox(
                child: Text(
                  'Posticipa $_snoozeMinutes min',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          key: const Key('alarm_snooze_more'),
          tooltip: 'Posticipa di più',
          onPressed: _answered ? null : () => change(_snoozeMinutes >= 5 ? 5 : 1),
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }
}
