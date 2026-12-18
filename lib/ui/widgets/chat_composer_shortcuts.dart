import 'package:flutter/services.dart';

bool isImeComposing(TextEditingValue value) =>
    value.isComposingRangeValid && !value.composing.isCollapsed;

bool isChatSendKey(
  KeyEvent event,
  String sendKeyMode, {
  TextEditingValue? value,
  bool isComposing = false,
}) {
  if (isComposing || (value != null && isImeComposing(value))) {
    return false;
  }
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
