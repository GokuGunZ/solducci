import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/life_os/external_capture/capture_bridge.dart';

/// The last pages visited in the app, the newest last. Only addresses and
/// times, never what is on the pages. Kept on the device too, because the
/// bubble runs in another engine.
class AppTrail {
  static const _key = 'feedback_trail';
  static const _length = 8;
  static final instance = AppTrail();

  List<Map<String, Object?>> _steps = const [];

  /// The tab of the home page, which has no address of its own.
  String _homeTab = 'feed';

  List<Map<String, Object?>> get steps => _steps;

  void visit(String place) {
    if (place.isEmpty) return;
    final full = place == '/home' ? '/home ($_homeTab)' : place;
    if (_steps.isNotEmpty && _steps.last['place'] == full) return;
    _steps = [
      ..._steps.skip(_steps.length >= _length ? 1 : 0),
      {'place': full, 'at': DateTime.now().toUtc().toIso8601String()},
    ];
    _write(jsonEncode(_steps));
  }

  void homeTab(String name) {
    _homeTab = name;
    visit('/home');
  }

  Future<void> clear() {
    _steps = const [];
    return _write(null);
  }

  Future<void> _write(String? content) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      content == null ? await prefs.remove(_key) : await prefs.setString(_key, content);
    } catch (e) {
      debugPrint('Trail not kept: $e');
    }
  }

  /// As left by the app, read from another engine.
  static Future<List<Map<String, Object?>>> stored() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final raw = prefs.getString(_key);
      if (raw == null) return const [];
      return [for (final step in jsonDecode(raw) as List) (step as Map).cast<String, Object?>()];
    } catch (_) {
      return const [];
    }
  }
}

/// Where a feedback is being written from, for whoever has to understand it.
abstract class FeedbackOrigin {
  const FeedbackOrigin();

  Future<Map<String, Object?>> describe();

  /// The version of the app and the device.
  static Future<Map<String, Object?>> device() async {
    final info = await const CaptureBridge()
        .appInfo()
        .timeout(const Duration(seconds: 2), onTimeout: () => const {});
    final dispatcher = WidgetsBinding.instance.platformDispatcher;
    final view = dispatcher.views.firstOrNull;
    final size = view == null ? null : view.physicalSize / view.devicePixelRatio;
    return {
      'app': {'version': info['version'], 'package': info['package']},
      'device': {
        'model': info['device'],
        'system': info['system'] ?? (kIsWeb ? 'web' : defaultTargetPlatform.name),
        if (size != null) 'screen': '${size.width.round()} × ${size.height.round()}',
        'text_scale': double.parse(dispatcher.textScaleFactor.toStringAsFixed(2)),
        'locale': dispatcher.locale.toLanguageTag(),
      },
    };
  }
}

/// From inside the app: the page under the capture, and how one got there.
class AppFeedbackOrigin extends FeedbackOrigin {
  /// The personal space or the group shown by the app.
  final Map<String, Object?> Function() activeContext;
  AppFeedbackOrigin({required this.activeContext});

  List<String> _screens = const [];

  /// To be called before anything of ours covers the page.
  void look(BuildContext page) => _screens = visibleScreens(page as Element);

  @override
  Future<Map<String, Object?>> describe() async => {
        'source': 'app',
        'path': AppTrail.instance.steps.lastOrNull?['place'],
        'screens': _screens,
        'trail': AppTrail.instance.steps,
        'context': activeContext(),
        ...await FeedbackOrigin.device(),
      };
}

/// From the bubble: which app is under it is not known, only what was last
/// open in Solducci.
class BubbleFeedbackOrigin extends FeedbackOrigin {
  const BubbleFeedbackOrigin();

  @override
  Future<Map<String, Object?>> describe() async => {
        'source': 'bubble',
        'trail': await AppTrail.stored(),
        ...await FeedbackOrigin.device(),
      };
}

final _screenName = RegExp(r'^[A-Z]\w*(Page|View|Screen|Hub|Sheet|Dialog|Modal|WithNav)$');

/// Flutter's own, which say nothing of where one is.
const _notScreens = {
  'AnimatedGridView', 'BottomSheet', 'BoxScrollView', 'CustomScrollView', 'Dialog', 'GridView',
  'ListView', 'ListWheelScrollView', 'NestedScrollView', 'PageView', 'RawView',
  'ReorderableListView', 'SingleChildScrollView', 'TabBarView', 'View',
};

/// The names of the pages on screen, from the outermost: also those without an
/// address, such as a tab or a sheet.
List<String> visibleScreens(Element root) {
  final names = <String>{};
  void visit(Element element) {
    if (names.length >= 12) return;
    final name = '${element.widget.runtimeType}';
    if (_screenName.hasMatch(name) && !_notScreens.contains(name)) names.add(name);
    element.debugVisitOnstageChildren(visit);
  }

  visit(root);
  return names.toList();
}

/// The same details in words, for who sends them and for who reads them.
/// Anything missing or not understood is left out.
List<(String, String)> feedbackDetails(Map<String, Object?> context) {
  Map<Object?, Object?> part(String key) => switch (context[key]) { final Map m => m, _ => const {} };
  String join(Iterable<Object?> values) =>
      values.where((v) => v != null && '$v'.isNotEmpty).join(' · ');

  final active = part('context');
  final capture = part('capture');
  final app = part('app');
  final device = part('device');
  final trail = switch (context['trail']) { final List l => l.whereType<Map>(), _ => const <Map>[] };
  final all = [
    (
      'Da dove',
      switch (context['source']) {
        'app' => 'Dentro l\'app',
        'bubble' => 'Bolla, fuori dall\'app',
        _ => '',
      },
    ),
    ('Pagina', '${context['path'] ?? ''}'),
    ('Schermate', switch (context['screens']) { final List l => l.join(' › '), _ => '' }),
    ('Spazio attivo', join([active['name'], active['group_id']])),
    (
      'Nella cattura',
      join([
        capture['kind'],
        capture['destination'],
        if (capture['has_draft'] == true) 'testo in sospeso',
      ]),
    ),
    (
      'Ultime pagine',
      trail.map((step) => '${_time(step['at'])} ${step['place']}'.trim()).join('\n'),
    ),
    ('Versione', join([app['version'], app['package']])),
    ('Dispositivo', join([device['model'], device['system']])),
    (
      'Schermo',
      join([
        device['screen'],
        if (device['text_scale'] case final num scale when scale != 1) 'testo × $scale',
        device['locale'],
      ]),
    ),
  ];
  return all.where((row) => row.$2.isNotEmpty).toList();
}

String _time(Object? iso) {
  final at = DateTime.tryParse('$iso')?.toLocal();
  if (at == null) return '';
  String two(int n) => '$n'.padLeft(2, '0');
  return '${two(at.day)}/${two(at.month)} ${two(at.hour)}:${two(at.minute)}';
}
