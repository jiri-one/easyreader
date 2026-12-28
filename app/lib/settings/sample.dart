import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';
import '../core/units.dart';
import '../epub/model.dart';
import '../l10n/app_localizations.dart';
import '../layout/page.dart';
import '../layout/page_style.dart';

class Sample extends StatelessWidget {
  const Sample(this.settings, {super.key});

  final Settings settings;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final margin = (10 + millimetres(settings.margin - 1.5)).clamp(
          0.0,
          box.maxWidth / 3,
        );
        final style = PageStyle(
          family: settings.fontFamily,
          fontSize: points(settings.fontSize),
          size: Size(box.maxWidth - 2 * margin, box.maxHeight),
          weight: settings.fontWeight,
          italic: settings.italic,
          lineHeight: settings.lineHeight,
          justify: settings.justify,
          hyphenate: settings.hyphenate,
        );
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: Semantics(
            label: s.sample,
            child: ClipRect(child: _Preview(style, s.sample, s.localeName)),
          ),
        );
      },
    );
  }
}

class _Preview extends StatefulWidget {
  const _Preview(this.style, this.text, this.language);

  final PageStyle style;
  final String text;
  final String language;

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  Paginator? _paginator;
  PageLayout? _page;

  @override
  void initState() {
    super.initState();
    _layout();
  }

  @override
  void didUpdateWidget(_Preview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.style != oldWidget.style || widget.text != oldWidget.text) {
      _layout();
    }
  }

  Future<void> _layout() async {
    _paginator?.dispose();
    final engine = _paginator = Paginator(
      _SampleBook(widget.text, widget.language),
      widget.style,
    );
    final start = await engine.pageStartAsync(BookPosition.start);
    if (!mounted || engine != _paginator) return;
    _page?.dispose();
    setState(() => _page = engine.page(start));
  }

  @override
  void dispose() {
    _paginator?.dispose();
    _page?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: widget.style.size, painter: _SamplePainter(_page));
}

class _SamplePainter extends CustomPainter {
  const _SamplePainter(this.page);
  final PageLayout? page;

  @override
  void paint(Canvas canvas, Size size) {
    final sample = page;
    if (sample == null) return;
    final lines = sample.boxes(TextRange(start: 0, end: sample.end));
    final height = lines.lastOrNull?.bottom ?? size.height;
    canvas.save();
    canvas.translate(0, ((size.height - height) / 2).clamp(0, size.height));
    sample.paint(canvas);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SamplePainter oldDelegate) => oldDelegate.page != page;
}

class _SampleBook implements Book {
  _SampleBook(this.text, this.language);

  final String text;
  @override
  final String language;
  @override
  String get title => '';
  @override
  String get id => 'sample';
  @override
  String? get author => null;
  @override
  List<TocEntry> get toc => const [];
  @override
  int get chapterCount => 1;
  @override
  int chapterWeight(int index) => text.length;
  @override
  Chapter chapter(int index) => Chapter(
    blocks: [
      TextBlock(
        0,
        const BlockStyle(),
        text: text,
        runs: [TextRun(text.length, const InlineStyle())],
      ),
    ],
  );
  @override
  Uint8List? resource(String path) => null;
  @override
  (int, int)? imageSize(String path) => null;
  @override
  void close() {}
}
