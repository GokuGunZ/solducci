import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Makes a touch on a text move the cursor even when Flutter wrongly believes
/// that Shift is held down.
///
/// After its on-screen Shift key is used, Gboard leaves Flutter with a Shift
/// that is never released (flutter/flutter#184744): every touch then counts as
/// a "Shift + click" and selects from the old cursor to the touched point.
///
/// Shift is hidden only while a finger or a stylus lands on the screen, and put
/// back right after: the keyboard's own ways to select text still need it, and
/// so does a mouse.
///
/// To be called in every entrypoint with text fields, after the binding is
/// initialized. Can go once the app uses a Flutter version without the bug.
void installTouchCursorFix() {
  final dispatcher = ServicesBinding.instance.platformDispatcher;
  final handlePointers = dispatcher.onPointerDataPacket;
  if (handlePointers == null) return;
  dispatcher.onPointerDataPacket = (packet) {
    if (defaultTargetPlatform != TargetPlatform.android || !packet.data.any(_isTouchDown)) {
      handlePointers(packet);
      return;
    }
    _withoutShift(() => handlePointers(packet));
  };
}

bool _isTouchDown(ui.PointerData data) =>
    data.change == ui.PointerChange.down &&
    (data.kind == ui.PointerDeviceKind.touch || data.kind == ui.PointerDeviceKind.stylus);

void _withoutShift(VoidCallback action) {
  final keyboard = HardwareKeyboard.instance;
  final held = <PhysicalKeyboardKey, LogicalKeyboardKey>{
    for (final key in keyboard.physicalKeysPressed)
      if (_shiftKeys.contains(keyboard.lookUpLayout(key))) key: keyboard.lookUpLayout(key)!,
  };
  for (final MapEntry(key: physical, value: logical) in held.entries) {
    keyboard.handleKeyEvent(KeyUpEvent(
      physicalKey: physical,
      logicalKey: logical,
      timeStamp: Duration.zero,
      synthesized: true,
    ));
  }
  try {
    action();
  } finally {
    // Flutter's Android side still counts them as held: the two must agree.
    for (final MapEntry(key: physical, value: logical) in held.entries) {
      keyboard.handleKeyEvent(KeyDownEvent(
        physicalKey: physical,
        logicalKey: logical,
        timeStamp: Duration.zero,
        synthesized: true,
      ));
    }
  }
}

final _shiftKeys = {LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.shiftRight};
