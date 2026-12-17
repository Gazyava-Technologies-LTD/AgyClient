import 'package:flutter/services.dart';

bool isChatSendKey(KeyEvent event, String sendKeyMode) {
  if (event is! KeyDownEvent ||
      (event.logicalKey != LogicalKeyboardKey.enter &&
          event.logicalKey != LogicalKeyboardKey.numpadEnter)) {
    return false;
  }
  final keyboard = HardwareKeyboard.instance;
  return !keyboard.isShiftPressed &&
      (sendKeyMode != 'ctrl_enter' ||
          keyboard.isControlPressed ||
          keyboard.isMetaPressed);
}
