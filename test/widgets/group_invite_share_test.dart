import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/models/group_invite.dart';
import 'package:solducci/utils/share_text.dart';
import 'package:solducci/views/groups/invite_member_page.dart';

GroupInvite _invite(String id, String group, {required int expiresInDays}) => GroupInvite(
      id: id,
      groupId: group,
      inviterId: 'u',
      inviteeEmail: 'anna@example.com',
      status: InviteStatus.pending,
      createdAt: DateTime.now(),
      expiresAt: DateTime.now().add(Duration(days: expiresInDays)),
    );

void main() {
  test('an expired invite is hidden only once a valid one replaces it', () {
    final kept = GroupInvite.hideReplaced([
      _invite('old', 'home', expiresInDays: -1),
      _invite('new', 'home', expiresInDays: 6),
      _invite('alone', 'trip', expiresInDays: -1),
    ]);
    expect(kept.map((i) => i.id), ['new', 'alone']);
  });

  testWidgets('sharing sends link and address, or copies them where there is no menu',
      (tester) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const channel = MethodChannel('com.gokugunz.solducci/intent');
    final messenger = tester.binding.defaultBinaryMessenger;
    String? shared, copied;
    messenger.setMockMethodCallHandler(channel, (call) async {
      shared = call.arguments as String;
      return null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: InviteReady(invite: _invite('i', 'home', expiresInDays: 7), groupName: 'Casa'),
      ),
    ));
    await tester.tap(find.text('Condividi invito'));
    await tester.pumpAndSettle();
    expect(shared, allOf(contains(appPageUrl), contains('anna@example.com'), contains('Casa')));
    expect(copied, isNull);

    messenger.setMockMethodCallHandler(channel, (_) async => throw MissingPluginException());
    await tester.tap(find.text('Condividi invito'));
    await tester.pumpAndSettle();
    expect(copied, shared);
    expect(find.textContaining('Invito copiato'), findsOneWidget);
  });
}
