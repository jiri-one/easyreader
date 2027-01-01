import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/units.dart';
import '../l10n/app_localizations.dart';
import '../reader/reader_gestures.dart';
import '../ui/button.dart';
import 'easydict.dart';
import 'translation.dart';

class TranslationPanel extends StatefulWidget {
  const TranslationPanel({
    super.key,
    required this.translation,
    required this.onClose,
    required this.atTop,
  });

  final Translation translation;
  final VoidCallback onClose;
  final bool atTop;

  @override
  State<TranslationPanel> createState() => TranslationPanelState();
}

class TranslationPanelState extends State<TranslationPanel> {
  final _page = ValueNotifier(0);
  int _count = 1;

  bool turn(int by) {
    final next = (_page.value + by).clamp(0, _count - 1);
    if (_page.value == next) return false;
    _page.value = next;
    return true;
  }

  @override
  void didUpdateWidget(TranslationPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.translation != widget.translation) _page.value = 0;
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
        child: ListenableBuilder(
          listenable: widget.translation,
          builder: (context, _) => LayoutBuilder(builder: _content),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, BoxConstraints box) {
    final t = widget.translation;
    final s = AppLocalizations.of(context);
    final font = points(9.5).clamp(16.0, 23.0);
    final span = _body(t, s, DefaultTextStyle.of(context).style, font);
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
        _header(s, t, box.maxWidth, font),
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

  Widget _header(AppLocalizations s, Translation t, double width, double font) {
    final bases =
        t.lookup?.baseForms
            .where((base) => base.toLowerCase() != t.source.toLowerCase())
            .toSet() ??
        {};
    final missing = t.failure == EasyDictFailure.modelMissing;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  if (t.single)
                    TextSpan(
                      text: t.source,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  if (bases.isNotEmpty)
                    TextSpan(text: ' → ${bases.join(', ')}'),
                  if (t.machine)
                    TextSpan(
                      text: '${t.single ? ' · ' : ''}${s.machineTranslation}',
                    ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: font,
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
                    style: TextStyle(fontSize: font * .85),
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
          if (t.failure != EasyDictFailure.notInstalled)
            if (missing && width > 400)
              EinkButton(
                onPressed: t.open,
                child: Text(
                  s.getTranslator,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.underline,
                  ),
                ),
              )
            else
              EinkIcon(
                icon: missing ? Icons.download : Icons.open_in_new,
                label: missing ? s.getTranslator : s.openEasyDict,
                onPressed: t.open,
              ),
          EinkIcon(
            icon: Icons.close,
            label: s.close,
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
  }
}

TextSpan _body(
  Translation t,
  AppLocalizations s,
  TextStyle style,
  double font,
) {
  final children = <TextSpan>[];
  if (t.lookup case final lookup?) {
    for (final group in lookup.groups) {
      if (group.entries.isEmpty) continue;
      final repeatsTitle =
          children.isEmpty &&
          group.headword.toLowerCase() == t.source.toLowerCase();
      if (lookup.groups.length > 1 && !repeatsTitle) {
        children.add(
          TextSpan(
            text: '${children.isEmpty ? '' : '\n'}${group.headword}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        );
      }
      final grouped = <String, List<LookupEntry>>{};
      for (final entry in group.entries) {
        grouped.putIfAbsent(entry.labels.join(', '), () => []).add(entry);
      }
      for (final MapEntry(key: label, value: entries) in grouped.entries) {
        if (children.isNotEmpty) children.add(const TextSpan(text: '\n'));
        if (label.isNotEmpty) {
          children.add(
            TextSpan(
              text: '$label  ',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: font * .9,
              ),
            ),
          );
        }
        for (final (i, entry) in entries.indexed) {
          children.add(TextSpan(text: '${i == 0 ? '' : ', '}${entry.text}'));
          if (entry.note case final note? when note.isNotEmpty) {
            children.add(
              TextSpan(
                text: ' ($note)',
                style: TextStyle(
                  fontSize: font * .9,
                  fontStyle: FontStyle.italic,
                ),
              ),
            );
          }
        }
      }
    }
  } else if (t.paragraphs.isNotEmpty) {
    children.add(TextSpan(text: t.paragraphs.join('\n')));
  }
  final status = switch (t.failure) {
    EasyDictFailure.notInstalled =>
      t.outdated ? s.easyDictOld : s.easyDictMissing,
    EasyDictFailure.modelMissing => s.translatorMissing,
    null when t.busy => s.translating,
    null when children.isNotEmpty => null,
    null => s.notFound,
    _ => s.translationFailed,
  };
  if (status != null) {
    children.add(TextSpan(text: '${children.isEmpty ? '' : '\n'}$status'));
  }
  return TextSpan(
    style: style.copyWith(color: Colors.black, fontSize: font, height: 1.26),
    children: children,
  );
}
