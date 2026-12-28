import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import 'button.dart';
import 'header.dart';
import 'page_direction.dart';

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
  late final _screen = context.findAncestorStateOfType<ScreenState>();
  late int _page = widget.page;
  Offset _drag = Offset.zero;

  @override
  void initState() {
    super.initState();
    _screen?.pageKeys = _key;
  }

  @override
  void dispose() {
    if (_screen?.pageKeys == _key) _screen?.pageKeys = null;
    super.dispose();
  }

  @override
  void didUpdateWidget(PageTurns oldWidget) {
    super.didUpdateWidget(oldWidget);
    _page = widget.page;
  }

  void _turn(int next) {
    if (next != _page && next >= 0 && next < widget.pageCount) {
      _page = next;
      widget.onPage(next);
    }
  }

  void _move(bool forward) => _turn(_page + (forward ? 1 : -1));

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (pageKeyDirection(event.logicalKey) case final direction?) {
      if (event is! KeyRepeatEvent || _page == widget.page) {
        _turn(_page + direction);
      }
      return KeyEventResult.handled;
    }
    switch (event.logicalKey) {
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
            _move(dominantDelta(event.scrollDelta) > 0);
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onPanDown: (_) => _drag = Offset.zero,
          onPanUpdate: (details) => _drag += details.delta,
          onPanEnd: (details) {
            final distance = dominantDelta(_drag);
            final speed = dominantDelta(details.velocity.pixelsPerSecond);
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
                      _button(Icons.arrow_back, s.previousPage, -1),
                      SizedBox(
                        width: 112,
                        child: Text(
                          '${widget.page + 1}/${widget.pageCount}',
                          textAlign: TextAlign.center,
                        ),
                      ),
                      _button(Icons.arrow_forward, s.nextPage, 1),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _button(IconData icon, String label, int direction) {
    final target = widget.page + direction;
    final enabled = target >= 0 && target < widget.pageCount;
    return SizedBox(
      width: 84,
      height: PageTurns.footerHeight,
      child: EinkIcon(
        icon: icon,
        size: 30,
        label: label,
        onPressed: enabled ? () => _turn(_page + direction) : null,
      ),
    );
  }
}
