import 'package:flutter/material.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/widgets/common/view_group_picker_sheet.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Resolved ownership destination for creating a Time Management scenario.
class ResolvedScenarioTarget {
  final String? userId;
  final String? groupId;

  const ResolvedScenarioTarget({this.userId, this.groupId});
}

/// Resolves the target `(userId, groupId)` for creating a TimeScenario.
///
/// When the active context is a Multi-Group View (`isView == true`), prompts
/// the user with [ViewGroupPickerSheet]. Returns `null` if unauthenticated or
/// if the user dismisses the picker.
Future<ResolvedScenarioTarget?> resolveScenarioCreationTarget(
  BuildContext context, {
  required String title,
  required String subtitle,
}) async {
  final currentUserId = Supabase.instance.client.auth.currentUser?.id;
  if (currentUserId == null) return null;

  final currentContext = ContextManager().currentContext;
  if (currentContext.isPersonal) {
    return ResolvedScenarioTarget(userId: currentUserId, groupId: null);
  }
  if (currentContext.isGroup) {
    return ResolvedScenarioTarget(userId: null, groupId: currentContext.groupId);
  }

  final choice = await ViewGroupPickerSheet.show(
    context,
    title: title,
    subtitle: subtitle,
  );
  if (choice == null) return null;

  if (choice.isPersonal) {
    return ResolvedScenarioTarget(userId: currentUserId, groupId: null);
  }
  return ResolvedScenarioTarget(userId: null, groupId: choice.groupId);
}
