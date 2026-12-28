import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../ui/page_direction.dart';

class PageKeys {
  PageKeys(this.turn);

  final Future<void> Function(int) turn;
  LogicalKeyboardKey? _held;
  int? _repeat;
  Future<void>? _painting;

  bool handle(KeyEvent event) {
    final key = event.logicalKey;
    final direction = key == LogicalKeyboardKey.space
        ? (HardwareKeyboard.instance.isShiftPressed ? -1 : 1)
        : pageKeyDirection(key);
    if (direction == null) return false;
    if (event is KeyUpEvent) {
      if (_held == key) stop();
    } else if (event is KeyDownEvent) {
      _held = key;
      _repeat = null;
      _turn(direction);
    } else if (key == _held) {
      if (_painting != null) {
        _repeat = direction;
      } else {
        _turn(direction);
      }
    }
    return true;
  }

  Future<void> _turn(int direction) async {
    final pending = _painting = turn(direction);
    await pending;
    final scheduler = SchedulerBinding.instance;
    if (scheduler.hasScheduledFrame) await scheduler.endOfFrame;
    if (_painting != pending) return;
    _painting = null;
    if (_repeat case final next?) {
      _repeat = null;
      _turn(next);
    }
  }

  void stop() {
    _held = null;
    _repeat = null;
  }
}
