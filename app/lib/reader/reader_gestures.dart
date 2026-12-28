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

class _ReaderGesturesState extends State<ReaderGestures> {
  final _fingers = <int>{};
  Offset _origin = Offset.zero;
  Timer? _timer;
  bool _consumed = false;
  bool _selecting = false;
  bool _moved = false;

  void _down(PointerDownEvent event) {
    _fingers.add(event.pointer);
    if (_fingers.length != 1 || event.buttons != kPrimaryButton) {
      _cancel();
      return;
    }
    _origin = event.localPosition;
    _consumed = false;
    _moved = false;
    if (widget.onHold != null) {
      _timer = Timer(const Duration(milliseconds: 350), () {
        _consumed = true;
        _selecting = widget.onHold?.call(_origin) ?? false;
      });
    }
  }

  void _move(PointerMoveEvent event) {
    if (_selecting) {
      widget.onExtend?.call(event.localPosition);
      return;
    }
    if (_consumed) return;
    final delta = event.localPosition - _origin;
    if (delta.distanceSquared > kTouchSlop * kTouchSlop) {
      _moved = true;
      _timer?.cancel();
    }
    if (delta.dx.abs() >= 24 && delta.dx.abs() > delta.dy.abs()) {
      _consumed = true;
      widget.onTurn(delta.dx < 0 ? 1 : -1);
    } else if (delta.dy >= 24 && delta.dy > delta.dx.abs()) {
      _consumed = true;
      widget.onMenu?.call();
    }
  }

  void _up(PointerUpEvent event) {
    _fingers.remove(event.pointer);
    _timer?.cancel();
    if (_selecting) {
      _selecting = false;
      widget.onRelease?.call();
    } else if (!_consumed && !_moved) {
      widget.onTap(event.localPosition);
    }
    _consumed = true;
  }

  void _cancel() {
    _timer?.cancel();
    _consumed = true;
    if (_selecting) widget.onCancel?.call();
    _selecting = false;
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
