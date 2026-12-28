import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

class ReaderGestures extends StatefulWidget {
  const ReaderGestures({
    super.key,
    required this.child,
    required this.onTap,
    required this.onTurn,
    this.onMenu,
    this.onHold,
    this.onExtend,
    this.onRelease,
    this.onCancel,
  });

  final Widget child;
  final ValueChanged<Offset> onTap;
  final ValueChanged<int> onTurn;
  final VoidCallback? onMenu;
  final bool Function(Offset)? onHold;
  final ValueChanged<Offset>? onExtend;
  final VoidCallback? onRelease;
  final VoidCallback? onCancel;

  @override
  State<ReaderGestures> createState() => _ReaderGesturesState();
}

enum _Gesture { tap, drag, selection, done }

class _ReaderGesturesState extends State<ReaderGestures> {
  final _fingers = <int>{};
  Offset _origin = Offset.zero;
  Timer? _timer;
  _Gesture _gesture = _Gesture.done;

  void _down(PointerDownEvent event) {
    _fingers.add(event.pointer);
    if (_fingers.length != 1 || event.buttons != kPrimaryButton) {
      _cancel();
      return;
    }
    _origin = event.localPosition;
    _gesture = _Gesture.tap;
    if (widget.onHold != null) {
      _timer = Timer(const Duration(milliseconds: 350), () {
        _gesture = widget.onHold?.call(_origin) == true
            ? _Gesture.selection
            : _Gesture.done;
      });
    }
  }

  void _move(PointerMoveEvent event) {
    if (_gesture == _Gesture.done) return;
    if (_gesture == _Gesture.selection) {
      widget.onExtend?.call(event.localPosition);
      return;
    }
    final delta = event.localPosition - _origin;
    if (_gesture == _Gesture.tap) {
      if (delta.distanceSquared <= kTouchSlop * kTouchSlop) return;
      _gesture = _Gesture.drag;
      _timer?.cancel();
    }
    if (delta.dx.abs() >= 24 && delta.dx.abs() > delta.dy.abs()) {
      _gesture = _Gesture.done;
      widget.onTurn(delta.dx < 0 ? 1 : -1);
    } else if (delta.dy >= 24 && delta.dy > delta.dx.abs()) {
      _gesture = _Gesture.done;
      widget.onMenu?.call();
    }
  }

  void _up(PointerUpEvent event) {
    _fingers.remove(event.pointer);
    _timer?.cancel();
    if (_gesture == _Gesture.selection) {
      widget.onRelease?.call();
    } else if (_gesture == _Gesture.tap) {
      widget.onTap(event.localPosition);
    }
    _gesture = _Gesture.done;
  }

  void _cancel() {
    _timer?.cancel();
    if (_gesture == _Gesture.selection) widget.onCancel?.call();
    _gesture = _Gesture.done;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: _down,
    onPointerMove: _move,
    onPointerUp: _up,
    onPointerCancel: (event) {
      _fingers.remove(event.pointer);
      _cancel();
    },
    child: widget.child,
  );
}
