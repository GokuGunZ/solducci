/// Represents a saved Focus Mode session in `public.focus_sessions`,
/// designed to align with Life OS `Session` semantics.
class FocusSession {
  final String id;
  final String userId;
  final String? groupId;
  final String label;
  final int plannedMinutes;
  final int actualSeconds;
  final String status; // 'completed' | 'abandoned'
  final DateTime startedAt;
  final DateTime completedAt;
  final DateTime createdAt;

  const FocusSession({
    required this.id,
    required this.userId,
    this.groupId,
    required this.label,
    required this.plannedMinutes,
    required this.actualSeconds,
    this.status = 'completed',
    required this.startedAt,
    required this.completedAt,
    required this.createdAt,
  });

  bool get isCompleted => status == 'completed';

  int get actualMinutes => (actualSeconds / 60).round();

  factory FocusSession.fromMap(Map<String, dynamic> map) {
    return FocusSession(
      id: map['id'] as String? ?? '',
      userId: map['user_id'] as String? ?? '',
      groupId: map['group_id'] as String?,
      label: map['label'] as String? ?? 'Focus',
      plannedMinutes: map['planned_minutes'] as int? ?? 25,
      actualSeconds: map['actual_seconds'] as int? ?? 0,
      status: map['status'] as String? ?? 'completed',
      startedAt: DateTime.parse(map['started_at'] as String),
      completedAt: DateTime.parse(map['completed_at'] as String),
      createdAt: map['created_at'] != null
          ? DateTime.parse(map['created_at'] as String)
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toInsertMap() {
    return {
      'user_id': userId,
      'group_id': groupId,
      'label': label.trim().isEmpty ? 'Focus' : label.trim(),
      'planned_minutes': plannedMinutes,
      'actual_seconds': actualSeconds,
      'status': status,
      'started_at': startedAt.toUtc().toIso8601String(),
      'completed_at': completedAt.toUtc().toIso8601String(),
    };
  }
}
