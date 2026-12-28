import 'dart:async';

import 'package:material_ui/material_ui.dart';

class EinkButton extends StatefulWidget {
  const EinkButton({
    super.key,
    required this.child,
    required this.onPressed,
    this.label,
    this.outlined = false,
    this.repeat = false,
  });

  final Widget child;
  final VoidCallback? onPressed;
  final String? label;
  final bool outlined;
  final bool repeat;

  @override
  State<EinkButton> createState() => _EinkButtonState();
}

class _EinkButtonState extends State<EinkButton> with WidgetsBindingObserver {
  bool _focus = false;
  Timer? _timer;

  late final _actions = {
    ActivateIntent: CallbackAction<ActivateIntent>(
      onInvoke: (_) {
        widget.onPressed?.call();
        return null;
      },
    ),
  };

  void _start(LongPressStartDetails details) {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(milliseconds: 125), (_) {
      widget.onPressed?.call();
    });
    widget.onPressed?.call();
  }

  void _stop() {
    if (_timer == null) return;
    WidgetsBinding.instance.removeObserver(this);
    _timer!.cancel();
    _timer = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _stop();
  }

  @override
  void didUpdateWidget(EinkButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.repeat || widget.onPressed == null) _stop();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: (value) => setState(() => _focus = value),
        actions: _actions,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          onLongPressStart: enabled && widget.repeat ? _start : null,
          onLongPressEnd: widget.repeat ? (_) => _stop() : null,
          onLongPressCancel: widget.repeat ? _stop : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            foregroundDecoration: _focus || widget.outlined
                ? BoxDecoration(border: Border.all(width: _focus ? 3 : 1.5))
                : null,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class EinkIcon extends StatelessWidget {
  const EinkIcon({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.repeat = false,
    this.size,
  });

  final bool repeat;
  final double? size;
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 48,
    child: EinkButton(
      label: label,
      onPressed: onPressed,
      repeat: repeat,
      child: Icon(
        icon,
        size: size,
        color: onPressed == null ? Colors.grey : Colors.black,
      ),
    ),
  );
}
