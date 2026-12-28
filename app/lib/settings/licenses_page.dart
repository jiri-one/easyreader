import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../ui/header.dart';
import '../ui/paged_list.dart';
import '../ui/theme.dart';
import 'fonts.dart';

class LicensesPage extends StatefulWidget {
  const LicensesPage({super.key});

  @override
  State<LicensesPage> createState() => _LicensesPageState();
}

class _LicensesPageState extends State<LicensesPage> {
  Map<String, List<LicenseEntry>> _packages = const {};

  @override
  void initState() {
    super.initState();
    _index();
  }

  Future<void> _index() async {
    final packages = <String, List<LicenseEntry>>{};
    await for (final entry in LicenseRegistry.licenses) {
      if (!mounted) return;
      for (final name in entry.packages) {
        packages.putIfAbsent(name, () => []).add(entry);
      }
    }
    if (mounted) setState(() => _packages = packages);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final assets = {
      s.appTitle: 'GPL-3.0',
      for (final font in bundledFonts) font: font.replaceAll(' ', ''),
      s.hyphenation: 'Hyphenation',
      'Shizuku': 'Shizuku',
    };
    final names = [...assets.keys, ..._packages.keys.toList()..sort()];
    return Screen(
      title: s.licenses,
      child: PagedList(
        itemCount: names.length,
        itemBuilder: (_, i) => Row(
          children: [
            Expanded(
              child: Text(
                names[i],
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
        onOpen: (index) async {
          final title = names[index];
          final asset = assets[title];
          final text = asset != null
              ? await rootBundle.loadString('assets/licenses/$asset.txt')
              : _packages[title]!
                    .expand((entry) => entry.paragraphs)
                    .map((p) => p.text)
                    .join('\n\n');
          if (context.mounted) {
            Navigator.push<void>(
              context,
              instantRoute((_) => _License(title, text)),
            );
          }
        },
      ),
    );
  }
}

class _License extends StatefulWidget {
  const _License(this.title, this.text);
  final String title;
  final String text;

  @override
  State<_License> createState() => _LicenseState();
}

class _LicenseState extends State<_License> {
  final _painter = TextPainter(textDirection: TextDirection.ltr);
  int _page = 0;
  Size? _size;
  final _offsets = <double>[0];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _painter
      ..textScaler = MediaQuery.textScalerOf(context)
      ..text = TextSpan(
        style: const TextStyle(fontSize: 16, height: 1.3, color: Colors.black),
        text: widget.text,
      );
    _size = null;
  }

  void _paginate(Size size) {
    if (_size == size) return;
    _size = size;
    _painter.layout(maxWidth: size.width);
    _offsets.length = 1;
    if (_painter.height > size.height) {
      final height = size.height - PageTurns.footerHeight;
      for (final line in _painter.computeLineMetrics()) {
        final top = line.baseline - line.ascent;
        if (top + line.height > _offsets.last + height) _offsets.add(top);
      }
    }
    _page = _page.clamp(0, _offsets.length - 1);
  }

  @override
  void dispose() {
    _painter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Screen(
    title: widget.title,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: LayoutBuilder(
        builder: (_, box) {
          _paginate(box.biggest);
          final top = _offsets[_page];
          final end = _page + 1 == _offsets.length
              ? _painter.height
              : _offsets[_page + 1];
          return PageTurns(
            page: _page,
            pageCount: _offsets.length,
            onPage: (page) => setState(() => _page = page),
            child: Align(
              alignment: Alignment.topLeft,
              child: ClipRect(
                child: CustomPaint(
                  size: Size(box.maxWidth, end - top),
                  painter: _LicensePainter(_painter, top),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

class _LicensePainter extends CustomPainter {
  const _LicensePainter(this.text, this.offset);
  final TextPainter text;
  final double offset;

  @override
  void paint(Canvas canvas, Size size) =>
      text.paint(canvas, Offset(0, -offset));

  @override
  bool shouldRepaint(_LicensePainter oldDelegate) => true;
}
