import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/service/expense_access.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Expense _expense({String? userId = 'writer', String? paidBy = 'payer'}) => Expense(
      id: 7,
      description: 'Cena',
      amount: 10,
      date: DateTime(2026),
      type: Tipologia.values.first,
      userId: userId,
      groupId: 'g',
      paidBy: paidBy,
    );

/// [written] rows changed by the write, [left] rows a later read finds.
SupabaseClient _server({required int written, int left = 0}) => SupabaseClient(
      'http://localhost',
      'key',
      accessToken: () async => 'token',
      httpClient: MockClient((request) async {
        final n = request.method == 'GET' ? left : written;
        return http.Response(
          jsonEncode([for (var i = 0; i < n; i++) {'id': 7}]),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

void main() {
  final refused = throwsA(isA<ExpenseAccessException>());

  test('only who wrote or paid an expense can edit it', () {
    ExpenseAccess.checkCanEdit(_expense(), 'writer');
    ExpenseAccess.checkCanEdit(_expense(), 'payer');
    expect(() => ExpenseAccess.checkCanEdit(_expense(), 'member'), refused);
    expect(() => ExpenseAccess.checkCanEdit(_expense(userId: null, paidBy: null), null), refused);
  });

  test('an update that changes no row is an error', () async {
    await ExpenseAccess.update(_server(written: 1), _expense());
    await expectLater(ExpenseAccess.update(_server(written: 0), _expense()), refused);
  });

  test('a delete is an error only if the expense is still there', () async {
    await ExpenseAccess.delete(_server(written: 1), 7);
    await ExpenseAccess.delete(_server(written: 0), 7);
    await expectLater(ExpenseAccess.delete(_server(written: 0, left: 1), 7), refused);
  });
}
