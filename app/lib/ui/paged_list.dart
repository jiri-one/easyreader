import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import 'button.dart';

class PagedList extends StatefulWidget {
  const PagedList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.onOpen,
    this.initialIndex = 0,
    this.rowHeight = 56,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final ValueChanged<int>? onOpen;
  final int initialIndex;
  final double rowHeight;

  @override
  State<PagedList> createState() => _PagedListState();
}

class _PagedListState extends State<PagedList> {
  late int _anchor = widget.initialIndex;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final needsFooter = widget.itemCount * widget.rowHeight > box.maxHeight;
      final height = needsFooter
          ? box.maxHeight - PageTurns.footerHeight
          : box.maxHeight;
      final rows = math.max(1, height ~/ widget.rowHeight);
      final pages = math.max(1, (widget.itemCount + rows - 1) ~/ rows);
      final page = (_anchor ~/ rows).clamp(0, pages - 1);
      final start = page * rows;
      final end = math.min(start + rows, widget.itemCount);
      return PageTurns(
        page: page,
        pageCount: pages,
        onPage: (index) => setState(() => _anchor = index * rows),
        onEnter: widget.onOpen == null || start == end
            ? null
            : () => widget.onOpen!(start),
        child: Column(
          children: [
            for (int i = start; i < end; i++)
              SizedBox(
                height: height / rows,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(width: 0.6)),
                  ),
                  child: widget.onOpen == null
                      ? widget.itemBuilder(context, i)
                      : EinkButton(
                          onPressed: () => widget.onOpen!(i),
                          child: widget.itemBuilder(context, i),
                        ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class PageTurns extends StatefulWidget {
  const PageTurns({
    super.key,
    required this.page,
    required this.pageCount,
    required this.onPage,
    required this.child,
    this.onEnter,
  });

  static const footerHeight = 56.0;

  final int page;
  final int pageCount;
  final ValueChanged<int> onPage;
  final VoidCallback? onEnter;
  final Widget child;

  @override
  State<PageTurns> createState() => _PageTurnsState();
}

class _PageTurnsState extends State<PageTurns> {
  Offset _drag = Offset.zero;

  void _turn(int next) {
    if (next != widget.page && next >= 0 && next < widget.pageCount) {
      widget.onPage(next);
    }
  }

  void _move(bool forward) => _turn(widget.page + (forward ? 1 : -1));

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.pageDown:
      case LogicalKeyboardKey.audioVolumeDown:
      case LogicalKeyboardKey.arrowRight:
      case LogicalKeyboardKey.arrowDown:
        _move(true);
      case LogicalKeyboardKey.pageUp:
      case LogicalKeyboardKey.audioVolumeUp:
      case LogicalKeyboardKey.arrowLeft:
      case LogicalKeyboardKey.arrowUp:
        _move(false);
      case LogicalKeyboardKey.home:
        _turn(0);
      case LogicalKeyboardKey.end:
        _turn(widget.pageCount - 1);
      case LogicalKeyboardKey.enter:
      case LogicalKeyboardKey.numpadEnter:
        if (!node.hasPrimaryFocus || widget.onEnter == null) {
          return KeyEventResult.ignored;
        }
        widget.onEnter!();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  double _direction(Offset delta) =>
      delta.dx.abs() > delta.dy.abs() ? delta.dx : delta.dy;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Focus(
      autofocus: true,
      skipTraversal: true,
      onKeyEvent: _key,
      child: Listener(
        onPointerSignal: (event) {
          if (event is PointerScrollEvent) {
            _move(_direction(event.scrollDelta) > 0);
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanDown: (_) => _drag = Offset.zero,
          onPanUpdate: (details) => _drag += details.delta,
          onPanEnd: (details) {
            final distance = _direction(_drag);
            final speed = _direction(details.velocity.pixelsPerSecond);
            if (distance.abs() >= 24 || speed.abs() >= 300) {
              _move((distance.abs() >= 24 ? distance : speed) < 0);
            }
          },
          child: Column(
            children: [
              Expanded(child: widget.child),
              if (widget.pageCount > 1)
                SizedBox(
                  height: PageTurns.footerHeight,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _button(
                        Icons.arrow_back,
                        s.previousPage,
                        widget.page - 1,
                      ),
                      SizedBox(
                        width: 112,
                        child: Text(
                          '${widget.page + 1}/${widget.pageCount}',
                          textAlign: TextAlign.center,
                        ),
                      ),
                      _button(Icons.arrow_forward, s.nextPage, widget.page + 1),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _button(IconData icon, String label, int target) {
    final enabled = target >= 0 && target < widget.pageCount;
    return SizedBox(
      width: 84,
      child: EinkButton(
        label: label,
        onPressed: enabled ? () => _turn(target) : null,
        child: Icon(
          icon,
          size: 30,
          color: enabled ? Colors.black : Colors.grey,
        ),
      ),
    );
  }
}
