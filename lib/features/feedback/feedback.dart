import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

enum FeedbackKind {
  problem(label: 'Malfunzionamento', icon: Icons.bug_report_outlined, color: Color(0xFFF87171)),
  idea(label: 'Idea', icon: Icons.lightbulb_outline_rounded, color: Color(0xFFF59E0B)),
  other(label: 'Altro', icon: Icons.chat_bubble_outline_rounded, color: Color(0xFF38BDF8));

  const FeedbackKind({required this.label, required this.icon, required this.color});

  final String label;
  final IconData icon;
  final Color color;
}

/// What is being written. Kept while the form is closed.
class FeedbackDraft {
  static const maxLength = 4000;

  /// The same when sent again, so that it is never stored twice.
  final String id;
  final FeedbackKind kind;
  final String message;

  const FeedbackDraft({required this.id, this.kind = FeedbackKind.problem, this.message = ''});

  FeedbackDraft.fresh() : this(id: const Uuid().v4());

  bool get isEmpty => message.trim().isEmpty;

  /// Changed, it is another one: the first may have arrived without us knowing.
  FeedbackDraft changed({FeedbackKind? kind, String? message}) => FeedbackDraft(
        id: const Uuid().v4(),
        kind: kind ?? this.kind,
        message: message ?? this.message,
      );
}

abstract interface class FeedbackSender {
  Future<void> send(FeedbackDraft feedback, Map<String, Object?> context);
}

/// Works with the app's client and with the bubble's, which has no `auth`: who
/// is sending is decided by the database.
class SupabaseFeedbackSender implements FeedbackSender {
  final SupabaseClient _client;
  const SupabaseFeedbackSender(this._client);

  @override
  Future<void> send(FeedbackDraft feedback, Map<String, Object?> context) async {
    try {
      // Without asking for the row back: whoever sends it cannot read it
      await _client.from('app_feedback').insert({
        'id': feedback.id,
        'kind': feedback.kind.name,
        'message': feedback.message.trim(),
        'context': context,
      });
    } on PostgrestException catch (e) {
      // Arrived the first time, only the answer was lost
      if (e.code != '23505') rethrow;
    }
  }
}

/// A feedback received.
class ReceivedFeedback {
  final String id;
  final String sender;
  final FeedbackKind kind;
  final String message;
  final Map<String, Object?> context;
  final DateTime createdAt;

  const ReceivedFeedback({
    required this.id,
    required this.sender,
    required this.kind,
    required this.message,
    required this.context,
    required this.createdAt,
  });

  factory ReceivedFeedback.fromRow(Map<String, dynamic> row) => ReceivedFeedback(
        id: row['id'] as String,
        sender: row['sender'] as String? ?? 'Sconosciuto',
        kind: FeedbackKind.values.asNameMap()[row['kind']] ?? FeedbackKind.other,
        message: row['message'] as String,
        context: (row['context'] as Map?)?.cast<String, Object?>() ?? const {},
        createdAt: DateTime.parse(row['created_at'] as String).toLocal(),
      );
}

abstract interface class FeedbackBoard {
  /// Whether this account can read it. The database checks it again anyway.
  Future<bool> canRead();

  /// The newest first, at most [limit].
  Future<List<ReceivedFeedback>> list({required bool resolved, required int limit});
  Future<void> setResolved(String id, bool resolved);
}

class SupabaseFeedbackBoard implements FeedbackBoard {
  final SupabaseClient _client;
  const SupabaseFeedbackBoard(this._client);

  @override
  Future<bool> canRead() async => await _client.rpc('can_read_app_feedback') == true;

  @override
  Future<List<ReceivedFeedback>> list({required bool resolved, required int limit}) async {
    final rows = await _client
        .from('app_feedback')
        .select('id, sender, kind, message, context, created_at')
        .eq('resolved', resolved)
        .order('created_at', ascending: false)
        .limit(limit);
    return rows.map(ReceivedFeedback.fromRow).toList();
  }

  @override
  Future<void> setResolved(String id, bool resolved) =>
      _client.from('app_feedback').update({'resolved': resolved}).eq('id', id);
}
