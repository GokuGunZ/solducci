import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';

/// What the capture window has not stored on the server yet.
class SavedCaptures {
  final CaptureDraft? draft;

  /// Unfinished `SeedFlowWriter` snapshots, by root seed id.
  final Map<String, Map<String, dynamic>> flows;

  const SavedCaptures({this.draft, this.flows = const {}});
}

/// Keeps the draft and the unfinished writes on the device, so that they survive
/// the process. Belongs to one user: anybody else's data is deleted, not shown.
///
/// The bubble's store ([CaptureStore.new]) is written only by the capture
/// engine; the app only reads and clears it. The app's own bar keeps its
/// things apart, in [CaptureStore.app].
class CaptureStore {
  static const _version = 1;

  final String _key;

  CaptureStore() : _key = 'life_os_external_capture';

  /// For the bar fixed at the bottom of the app.
  CaptureStore.app() : _key = 'life_os_fixed_capture';

  String? _userId;
  CaptureDraft? _draft;
  Map<String, Map<String, dynamic>> _flows = {};
  Future<void> _writing = Future.value();

  Future<SavedCaptures> load(String userId) async {
    await _writing;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    _userId = userId;
    _draft = null;
    _flows = {};
    final raw = prefs.getString(_key);
    if (raw != null) {
      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        if (json['version'] != _version || json['user_id'] != userId) {
          throw const FormatException('Not readable for this user');
        }
        final draft = json['draft'];
        _draft = draft == null ? null : CaptureDraft.fromJson(draft as Map<String, dynamic>);
        _flows = (json['flows'] as Map<String, dynamic>)
            .map((id, flow) => MapEntry(id, flow as Map<String, dynamic>));
      } catch (_) {
        _draft = null;
        _flows = {};
        await prefs.remove(_key);
      }
    }
    return SavedCaptures(draft: _draft, flows: Map.of(_flows));
  }

  /// Completes when the draft is on disk. An empty draft is removed.
  Future<void> saveDraft(CaptureDraft? draft) {
    _draft = draft == null || draft.isEmpty ? null : draft;
    return _write();
  }

  /// Completes when the snapshot is on disk. A null [flow] is finished.
  Future<void> saveFlow(String rootId, Map<String, dynamic>? flow) {
    if (flow == null) {
      _flows.remove(rootId);
    } else {
      _flows[rootId] = flow;
    }
    return _write();
  }

  Future<void> clear() {
    _draft = null;
    _flows = {};
    return _write();
  }

  Future<void> _write() {
    final content = _draft == null && _flows.isEmpty
        ? null
        : jsonEncode({
            'version': _version,
            'user_id': _userId,
            'draft': _draft?.toJson(),
            'flows': _flows,
          });
    final previous = _writing;
    return _writing = () async {
      await previous.catchError((_) {});
      final prefs = await SharedPreferences.getInstance();
      if (content == null) {
        await prefs.remove(_key);
      } else {
        await prefs.setString(_key, content);
      }
    }();
  }
}
