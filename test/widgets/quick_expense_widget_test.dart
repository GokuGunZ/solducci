import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/blocs/dashboard/dashboard_bloc.dart';
import 'package:solducci/models/dashboard_config.dart';
import 'package:solducci/widgets/dashboard/dashboard_widget_factory.dart';
import 'package:solducci/widgets/dashboard/gallery/bento_widget_preview_factory.dart';
import 'package:solducci/widgets/dashboard/widgets/quick_expense_widget.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _sizes = DashboardWidgetFactory.getAllowedSizes('quick_expense');

final _inserted = <Map<String, dynamic>>[];

String _segment(Map<String, dynamic> json) =>
    base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');

/// Size of the tile on a 360 dp phone: 4 columns of 70 dp, gaps of 16 dp,
/// rows of 0.75 columns.
Size _tile(BentoWidgetSize size) {
  final rows = size.mainAxisCellCount * 0.75;
  return Size(
    size.crossAxisCellCount * 70 + (size.crossAxisCellCount - 1) * 16,
    rows * 70 + (rows - 1) * 16,
  );
}

Future<void> _pump(WidgetTester tester, BentoWidgetSize size) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox.fromSize(
          size: _tile(size),
          child: QuickExpenseWidget(
            def: BentoWidgetDef(id: 'w', type: 'quick_expense', size: size),
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

/// Lets the real asynchronous work of the save finish.
Future<void> _save(WidgetTester tester) async {
  await tester.runAsync(() async {
    await tester.tap(find.byIcon(Icons.check_circle));
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // The default test font is far wider than the real one.
    final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    for (final (family, file) in [
      ('Roboto', 'Roboto-Regular.ttf'),
      ('Inter', 'Roboto-Regular.ttf'),
      ('MaterialIcons', 'MaterialIcons-Regular.otf'),
    ]) {
      final bytes = File('$fonts/$file').readAsBytesSync();
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://localhost',
      anonKey: 'test-anon-key-placeholder',
      httpClient: MockClient((request) async {
        Object body = <Object>[];
        if (request.method == 'POST' && request.url.path.endsWith('/expenses')) {
          final row = jsonDecode(request.body) as Map<String, dynamic>;
          _inserted.add(row);
          body = {...row, 'id': 7};
        }
        return http.Response(jsonEncode(body), 200,
            request: request, headers: {'content-type': 'application/json'});
      }),
    );
    final expiry = DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;
    final token = '${_segment({'alg': 'HS256'})}.${_segment({'sub': 'me', 'exp': expiry})}.c2ln';
    await Supabase.instance.client.auth.recoverSession(jsonEncode({
      'access_token': token,
      'token_type': 'bearer',
      'refresh_token': 'r',
      'user': {
        'id': 'me',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'aud': '',
        'created_at': '2026-01-01',
      },
    }));
  });

  setUp(_inserted.clear);

  testWidgets('every size fits its tile, and only the keypad has the description', (tester) async {
    for (final size in _sizes) {
      await _pump(tester, size);
      expect(tester.takeException(), isNull, reason: '$size');
      expect(find.byType(TextField), size.mainAxisCellCount > 2 ? findsOneWidget : findsNothing);
    }
  });

  test('loading keeps the sizes the user can pick and grows the old keypads', () {
    for (final size in _sizes) {
      expect(DashboardBloc.migrateQuickExpenseSize(size), size);
    }
    expect(DashboardBloc.migrateQuickExpenseSize(const BentoWidgetSize(2, 3)), const BentoWidgetSize(2, 5));
    expect(DashboardBloc.migrateQuickExpenseSize(const BentoWidgetSize(2, 4)), const BentoWidgetSize(2, 5));
    expect(DashboardBloc.migrateQuickExpenseSize(const BentoWidgetSize(3, 4)), const BentoWidgetSize(3, 5));
  });

  testWidgets('the gallery preview fits', (tester) async {
    for (final size in _sizes) {
      await tester.pumpWidget(MaterialApp(
        home: Material(
          child: Center(
            child: SizedBox.fromSize(
              size: BentoWidgetPreviewFactory.getPreviewSize(size, 300),
              child: BentoWidgetPreviewFactory.buildPreview(
                type: 'quick_expense',
                size: size,
                accentColor: Colors.red,
              ),
            ),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the typed description is saved, then cleared', (tester) async {
    await _pump(tester, const BentoWidgetSize(2, 5));
    await tester.enterText(find.byType(TextField), '  Pizza con Anna ');
    await tester.tap(find.text('5'));
    await tester.pump();
    expect(find.text('5 €'), findsOneWidget);

    await _save(tester);

    expect(_inserted.single['description'], 'Pizza con Anna');
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
  });

  testWidgets('without a description the default one is used', (tester) async {
    await _pump(tester, const BentoWidgetSize(2, 5));
    await tester.tap(find.text('8'));
    await tester.pump();

    await _save(tester);

    expect(_inserted.single['description'], 'Spesa Rapida');
  });
}
