import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/units.dart';
import '../l10n/app_localizations.dart';
import '../ui/button.dart';
import 'reader_gestures.dart';

class TextPanel extends StatefulWidget {
  const TextPanel({
    super.key,
    required this.title,
    required this.text,
    required this.atTop,
    required this.onClose,
    this.action,
  });

  final List<TextSpan> title;
  final List<TextSpan> text;
  final bool atTop;
  final VoidCallback onClose;
  final Widget? action;

  static double get fontSize => points(9.5).clamp(16.0, 23.0);

  @override
  State<TextPanel> createState() => TextPanelState();
}

class TextPanelState extends State<TextPanel> {
  final _page = ValueNotifier(0);
  int _count = 1;

  bool turn(int by) {
    final next = (_page.value + by).clamp(0, _count - 1);
    if (_page.value == next) return false;
    _page.value = next;
    return true;
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const line = BorderSide(width: 1.5);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        border: widget.atTop
            ? const Border(bottom: line)
            : const Border(top: line),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 2, 10, 12),
        child: LayoutBuilder(builder: _content),
      ),
    );
  }

  Widget _content(BuildContext context, BoxConstraints box) {
    final span = TextSpan(
      style: DefaultTextStyle.of(context).style.copyWith(
        color: Colors.black,
        fontSize: TextPanel.fontSize,
        height: 1.26,
      ),
      children: widget.text,
    );
    final painter = TextPainter(text: span, textDirection: TextDirection.ltr)
      ..layout(maxWidth: box.maxWidth);
    final space = max(1.0, box.maxHeight - 48);
    final edges = [0.0];
    for (final line in painter.computeLineMetrics()) {
      final bottom = line.baseline + line.descent;
      final top = bottom - line.height;
      if (bottom - edges.last > space && top > edges.last + 1) edges.add(top);
    }
    edges.add(painter.height);
    painter.dispose();
    _count = edges.length - 1;
    _page.value = min(_page.value, _count - 1);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _header(AppLocalizations.of(context), box.maxWidth),
        ReaderGestures(
          onTap: (point) => turn(point.dx < box.maxWidth / 2 ? -1 : 1),
          onTurn: turn,
          child: ValueListenableBuilder(
            valueListenable: _page,
            child: RichText(text: span),
            builder: (_, number, text) {
              final start = edges[number];
              return SizedBox(
                height: min(space, edges[number + 1] - start),
                width: box.maxWidth,
                child: Stack(
                  children: [
                    Positioned(left: 0, right: 0, top: -start, child: text!),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _header(AppLocalizations s, double width) => SizedBox(
    height: 48,
    child: Row(
      children: [
        Expanded(
          child: Text.rich(
            TextSpan(children: widget.title),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: TextPanel.fontSize,
              height: 1.2,
              color: Colors.black,
            ),
          ),
        ),
        if (_count > 1)
          ValueListenableBuilder(
            valueListenable: _page,
            builder: (_, number, _) => Row(
              children: [
                if (width > 360)
                  EinkIcon(
                    icon: Icons.chevron_left,
                    label: s.previousPage,
                    onPressed: number == 0 ? null : () => turn(-1),
                  ),
                Text(
                  '${number + 1}/$_count',
                  style: TextStyle(fontSize: TextPanel.fontSize * .85),
                ),
                if (width > 360)
                  EinkIcon(
                    icon: Icons.chevron_right,
                    label: s.nextPage,
                    onPressed: number + 1 < _count ? () => turn(1) : null,
                  ),
              ],
            ),
          ),
        ?widget.action,
        EinkIcon(icon: Icons.close, label: s.close, onPressed: widget.onClose),
      ],
    ),
  );
}
