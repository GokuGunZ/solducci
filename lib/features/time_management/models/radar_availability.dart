import 'package:flutter/material.dart';
import 'package:solducci/models/time_scenario.dart';

/// Canonical activity descriptor for Radar availability items.
class RadarActivityOption {
  final String label;
  final IconData icon;
  final Color color;

  const RadarActivityOption({
    required this.label,
    required this.icon,
    required this.color,
  });

  static const List<RadarActivityOption> catalog = [
    RadarActivityOption(label: 'Caffè', icon: Icons.local_cafe_rounded, color: Color(0xFFD97706)),
    RadarActivityOption(label: 'Birretta', icon: Icons.sports_bar_rounded, color: Color(0xFFF59E0B)),
    RadarActivityOption(label: 'Cena', icon: Icons.restaurant_rounded, color: Color(0xFFF97316)),
    RadarActivityOption(label: 'Gaming', icon: Icons.sports_esports_rounded, color: Color(0xFF8B5CF6)),
    RadarActivityOption(label: 'Studio', icon: Icons.menu_book_rounded, color: Color(0xFF38BDF8)),
    RadarActivityOption(label: 'Passeggiata', icon: Icons.directions_walk_rounded, color: Color(0xFF10B981)),
  ];

  static RadarActivityOption resolve(String label) {
    for (final opt in catalog) {
      if (opt.label.toLowerCase() == label.toLowerCase()) return opt;
    }
    return RadarActivityOption(
      label: label,
      icon: Icons.radar_rounded,
      color: const Color(0xFF8B5CF6),
    );
  }
}

/// A proposed time slot inside a Radar availability modal.
class RadarProposedSlot {
  final String id;
  final String label;
  final String? proposedBy;
  final List<String> voterIds;

  const RadarProposedSlot({
    required this.id,
    required this.label,
    this.proposedBy,
    this.voterIds = const [],
  });

  factory RadarProposedSlot.fromMap(Map<String, dynamic> map) {
    final rawVotes = map['votes'];
    final votes = rawVotes is List
        ? rawVotes.map((e) => e.toString()).toList()
        : <String>[];
    return RadarProposedSlot(
      id: (map['id'] as String?) ?? 'slot',
      label: (map['label'] as String?) ?? '',
      proposedBy: map['proposed_by'] as String?,
      voterIds: votes,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'label': label,
      if (proposedBy != null) 'proposed_by': proposedBy,
      'votes': voterIds,
    };
  }
}

/// Structured view model over a Radar (`scenarioType == 'availability'`) [TimeScenario].
class RadarAvailabilityData {
  final TimeScenario scenario;
  final List<String> activities;
  final String timeframeLabel;
  final String? creatorUserId;
  final String creatorName;
  final String? creatorAvatarUrl;
  final Map<String, List<String>> activityVotes;
  final List<RadarProposedSlot> proposedSlots;

  const RadarAvailabilityData({
    required this.scenario,
    required this.activities,
    required this.timeframeLabel,
    this.creatorUserId,
    required this.creatorName,
    this.creatorAvatarUrl,
    required this.activityVotes,
    required this.proposedSlots,
  });

  factory RadarAvailabilityData.fromScenario(TimeScenario scenario) {
    final meta = scenario.metadata;

    // Activities: support both new list metadata['activities'] and legacy single title
    final rawActivities = meta['activities'];
    final activities = <String>[];
    if (rawActivities is List && rawActivities.isNotEmpty) {
      for (final item in rawActivities) {
        final s = item.toString().trim();
        if (s.isNotEmpty) activities.add(s);
      }
    }
    if (activities.isEmpty) {
      final fallback = (meta['title'] as String?)?.trim();
      activities.add((fallback != null && fallback.isNotEmpty) ? fallback : 'Caffè');
    }

    final timeframe = (meta['timeframe_label'] as String?)?.trim();
    final effectiveTimeframe = (timeframe != null && timeframe.isNotEmpty)
        ? timeframe
        : '${scenario.startDate.toLocal().hour.toString().padLeft(2, '0')}:${scenario.startDate.toLocal().minute.toString().padLeft(2, '0')}';

    final creatorNameRaw = (meta['userName'] as String?)?.trim();
    final creatorName =
        (creatorNameRaw != null && creatorNameRaw.isNotEmpty) ? creatorNameRaw : 'Utente';

    // Activity votes
    final activityVotes = <String, List<String>>{};
    final rawActVotes = meta['activity_votes'];
    if (rawActVotes is Map) {
      for (final entry in rawActVotes.entries) {
        final list = entry.value is List
            ? (entry.value as List).map((e) => e.toString()).toSet().toList()
            : <String>[];
        activityVotes[entry.key.toString()] = list;
      }
    }

    // Proposed time slots
    final proposedSlots = <RadarProposedSlot>[];
    final rawSlots = meta['proposed_slots'];
    if (rawSlots is List && rawSlots.isNotEmpty) {
      for (final item in rawSlots) {
        if (item is Map) {
          proposedSlots.add(
            RadarProposedSlot.fromMap(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    if (proposedSlots.isEmpty) {
      final creatorId = meta['user_id'] as String?;
      proposedSlots.add(
        RadarProposedSlot(
          id: 'initial',
          label: effectiveTimeframe,
          proposedBy: creatorId,
          voterIds: creatorId != null ? [creatorId] : const [],
        ),
      );
    }

    return RadarAvailabilityData(
      scenario: scenario,
      activities: activities,
      timeframeLabel: effectiveTimeframe,
      creatorUserId: meta['user_id'] as String?,
      creatorName: creatorName,
      creatorAvatarUrl: meta['userAvatarUrl'] as String?,
      activityVotes: activityVotes,
      proposedSlots: proposedSlots,
    );
  }

  int voteCountForActivity(String activity) =>
      activityVotes[activity]?.length ?? 0;

  bool hasUserVotedActivity(String activity, String? userId) {
    if (userId == null) return false;
    return activityVotes[activity]?.contains(userId) ?? false;
  }

  String? selectedSlotIdForUser(String? userId) {
    if (userId == null) return null;
    for (final slot in proposedSlots) {
      if (slot.voterIds.contains(userId)) return slot.id;
    }
    return null;
  }

  /// Pure function producing updated `scenario.metadata` after a user confirms
  /// their activity votes and selected/proposed time slot.
  Map<String, dynamic> applyUserResponse({
    required String userId,
    required Set<String> selectedActivities,
    String? selectedSlotId,
    String? newProposedSlotLabel,
    String? newSlotId,
  }) {
    final updatedMeta = Map<String, dynamic>.from(scenario.metadata);

    // 1. Update activity_votes for this user
    final nextActVotes = <String, List<String>>{};
    for (final activity in activities) {
      final voters = Set<String>.from(activityVotes[activity] ?? const []);
      if (selectedActivities.contains(activity)) {
        voters.add(userId);
      } else {
        voters.remove(userId);
      }
      nextActVotes[activity] = voters.toList();
    }
    updatedMeta['activity_votes'] = nextActVotes;

    // 2. Update proposed_slots (append new slot if provided, move user's vote to target slot)
    final nextSlots = proposedSlots
        .map(
          (s) => RadarProposedSlot(
            id: s.id,
            label: s.label,
            proposedBy: s.proposedBy,
            voterIds: s.voterIds.where((id) => id != userId).toList(),
          ),
        )
        .toList();

    String? effectiveSlotId = selectedSlotId;
    final cleanNewLabel = newProposedSlotLabel?.trim();
    if (cleanNewLabel != null && cleanNewLabel.isNotEmpty) {
      final createdId = newSlotId ?? 'slot_${DateTime.now().millisecondsSinceEpoch}';
      nextSlots.add(
        RadarProposedSlot(
          id: createdId,
          label: cleanNewLabel,
          proposedBy: userId,
          voterIds: [userId],
        ),
      );
      effectiveSlotId = null; // Already voted on newly proposed slot
    }

    if (effectiveSlotId != null) {
      for (int i = 0; i < nextSlots.length; i++) {
        if (nextSlots[i].id == effectiveSlotId) {
          final updatedVoters = {...nextSlots[i].voterIds, userId}.toList();
          nextSlots[i] = RadarProposedSlot(
            id: nextSlots[i].id,
            label: nextSlots[i].label,
            proposedBy: nextSlots[i].proposedBy,
            voterIds: updatedVoters,
          );
          break;
        }
      }
    }

    updatedMeta['proposed_slots'] = nextSlots.map((s) => s.toMap()).toList();
    return updatedMeta;
  }
}
