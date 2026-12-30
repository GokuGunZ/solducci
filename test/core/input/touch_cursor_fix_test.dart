import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/core/input/touch_cursor_fix.dart';

const _text = 'uno due tre quattro';

void main() {
  late TextEditingController controller;

  /// A field with the cursor at the end and the Shift that Gboard leaves held.
  Future<void> openField(WidgetTester tester, {required bool fixed}) async {
    final dispatcher = tester.binding.platformDispatcher;
    final original = dispatcher.onPointerDataPacket;
    addTearDown(() => dispatcher.onPointerDataPacket = original);
    if (fixed) installTouchCursorFix();
    controller = TextEditingController(text: _text);
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: TextField(controller: controller, autofocus: true)),
    ));
    await tester.pump();
    controller.selection = const TextSelection.collapsed(offset: _text.length);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftRight);
  }

  /// Taps near the start the way the system does: through the dispatcher.
  Future<void> tapStart(
    WidgetTester tester, {
    ui.PointerDeviceKind kind = ui.PointerDeviceKind.touch,
  }) async {
    final at = (tester.getTopLeft(find.byType(EditableText)) + const Offset(2, 8)) *
        tester.view.devicePixelRatio;
    void send(ui.PointerChange change, int buttons) =>
        tester.binding.platformDispatcher.onPointerDataPacket!(ui.PointerDataPacket(data: [
          ui.PointerData(
            viewId: tester.view.viewId,
            change: change,
            kind: kind,
            physicalX: at.dx,
            physicalY: at.dy,
            buttons: buttons,
          ),
        ]));
    send(ui.PointerChange.add, 0);
    send(ui.PointerChange.down, 1);
    await tester.pump(const Duration(milliseconds: 50));
    send(ui.PointerChange.up, 0);
    send(ui.PointerChange.remove, 0);
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('without the fix a touch selects up to the old cursor', (tester) async {
    await openField(tester, fixed: false);
    await tapStart(tester);
    // If this fails Flutter has changed: the fix may not be needed any more
    expect(controller.selection.isCollapsed, isFalse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftRight);
  });

  testWidgets('a touch moves the cursor, and Shift is still held after it', (tester) async {
    await openField(tester, fixed: true);
    await tapStart(tester);
    expect(controller.selection, const TextSelection.collapsed(offset: 0));
    expect(HardwareKeyboard.instance.isShiftPressed, isTrue);

    // Selecting with the arrows of the keyboard goes on working
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(controller.selection, const TextSelection(baseOffset: 0, extentOffset: 1));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftRight);
    expect(HardwareKeyboard.instance.isShiftPressed, isFalse);
  });

  testWidgets('Shift and a mouse click still select', (tester) async {
    await openField(tester, fixed: true);
    await tapStart(tester, kind: ui.PointerDeviceKind.mouse);
    expect(controller.selection.isCollapsed, isFalse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftRight);
  });
}
