import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/widgets/common/user_profile_avatar.dart';

void main() {
  group('UserProfileAvatar Widget Tests', () {
    testWidgets('Renders MemoryImage when base64 data URI avatarUrl is provided',
        (tester) async {
      // 1x1 transparent PNG in base64
      const base64Png =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: UserProfileAvatar(
              avatarUrl: base64Png,
              displayName: 'Mario Rossi',
              radius: 16,
            ),
          ),
        ),
      );

      final avatar = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
      expect(avatar.backgroundImage, isA<MemoryImage>());
      expect(find.text('M'), findsNothing);
      expect(base64Decode(base64Png.split(',').last).isNotEmpty, isTrue);
    });

    testWidgets('Falls back to initials only when avatarUrl is null',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: UserProfileAvatar(
              displayName: 'Luigi Verdi',
              initials: 'LV',
              radius: 16,
            ),
          ),
        ),
      );

      final avatar = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
      expect(avatar.backgroundImage, isNull);
      expect(find.text('LV'), findsOneWidget);
    });
  });
}
