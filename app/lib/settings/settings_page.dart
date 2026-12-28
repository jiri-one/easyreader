import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';
import '../l10n/app_localizations.dart';
import '../library/folder_page.dart';
import '../platform/host.dart';
import '../translate/easydict.dart';
import '../ui/button.dart';
import '../ui/header.dart';
import '../ui/paged_list.dart';
import '../ui/theme.dart';
import 'about_page.dart';
import 'font_page.dart';
import 'fonts.dart';
import 'sample.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.settings,
    required this.fonts,
    required this.easyDict,
    required this.defaultFolder,
    required this.root,
    this.host = const Host(),
  });

  final Settings settings;
  final Fonts fonts;
  final EasyDict easyDict;
  final String defaultFolder;
  final String root;
  final Host host;

  @override
  Widget build(BuildContext context) => Screen(
    title: AppLocalizations.of(context).settings,
    back: false,
    actions: [
      EinkIcon(
        icon: Icons.arrow_back,
        label: AppLocalizations.of(context).back,
        onPressed: () => Navigator.maybePop(context),
      ),
    ],
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: ListenableBuilder(
          listenable: settings,
          builder: (context, _) => _controls(context),
        ),
      ),
    ),
  );

  Widget _controls(BuildContext context) {
    final s = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    final number = NumberFormat('0.##', s.localeName);
    final folder = settings.libraryFolder ?? defaultFolder;
    final weights = [
      s.weightNormal,
      s.weightMedium,
      s.weightSemiBold,
      s.weightBold,
    ];
    final weight = Settings.fontWeights
        .indexOf(settings.fontWeight)
        .clamp(0, weights.length - 1);
    final rows = [
      _link(s.font, settings.fontFamily, () async {
        final next = await navigator.push<String>(
          instantRoute(
            (_) => FontPage(fonts: fonts, selected: settings.fontFamily),
          ),
        );
        if (next != null) settings.fontFamily = next;
      }),
      _step(
        s.fontSize,
        '${number.format(settings.fontSize)} pt',
        settings.fontSize,
        Settings.fontSizes,
        (v) => settings.fontSize = v,
      ),
      _step(s.fontWeight, weights[weight], weight.toDouble(), (
        min: 0.0,
        max: 3.0,
        step: 1.0,
      ), (v) => settings.fontWeight = Settings.fontWeights[v.toInt()]),
      _toggle(s.italic, settings.italic, (v) => settings.italic = v),
      _step(
        s.lineSpacing,
        number.format(settings.lineHeight),
        settings.lineHeight,
        Settings.lineHeights,
        (v) => settings.lineHeight = v,
      ),
      _step(
        s.margins,
        '${number.format(settings.margin)} mm',
        settings.margin,
        Settings.margins,
        (v) => settings.margin = v,
      ),
      _toggle(s.justify, settings.justify, (v) => settings.justify = v),
      _toggle(s.hyphenate, settings.hyphenate, (v) => settings.hyphenate = v),
      LayoutBuilder(
        builder: (_, constraints) => Row(
          children: [
            if (constraints.maxWidth >= 630)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Text(s.statusLine),
                ),
              ),
            Expanded(
              child: _toggle(
                s.clock,
                settings.showClock,
                (v) => settings.showClock = v,
              ),
            ),
            Expanded(
              child: _toggle(
                s.pages,
                settings.showPages,
                (v) => settings.showPages = v,
              ),
            ),
            Expanded(
              child: _toggle(
                s.percent,
                settings.showPercent,
                (v) => settings.showPercent = v,
              ),
            ),
          ],
        ),
      ),
      _link(
        s.booksFolder,
        folder == '/' ? folder : folder.split('/').last,
        () async {
          final next = await navigator.push<String>(
            instantRoute(
              (_) => FolderPage.choose(
                initialFolder: folder,
                root: root,
                host: host,
              ),
            ),
          );
          if (next != null) settings.libraryFolder = next;
        },
      ),
      _link(
        s.about,
        'EasyReader',
        () => navigator.push<void>(
          instantRoute((_) => AboutPage(easyDict: easyDict, host: host)),
        ),
      ),
    ];
    return LayoutBuilder(
      builder: (context, box) => Column(
        children: [
          SizedBox(
            height: (box.maxHeight * .2).clamp(96, 160),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Sample(settings),
            ),
          ),
          const Divider(),
          Expanded(
            child: PagedList(
              itemCount: rows.length,
              rowHeight: MediaQuery.textScalerOf(context)
                  .scale(42)
                  .clamp(54, 100),
              itemBuilder: (_, i) => rows[i],
            ),
          ),
        ],
      ),
    );
  }

  Widget _link(String title, String value, VoidCallback open) => EinkButton(
    onPressed: open,
    child: Row(
      spacing: 10,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const Icon(Icons.chevron_right),
      ],
    ),
  );

  Widget _toggle(String title, bool checked, ValueChanged<bool> change) =>
      Semantics(
        checked: checked,
        child: EinkButton(
          onPressed: () => change(!checked),
          child: Row(
            spacing: 4,
            children: [
              Expanded(
                child: FittedBox(
                  alignment: Alignment.centerLeft,
                  fit: BoxFit.scaleDown,
                  child: Text(title),
                ),
              ),
              Icon(
                checked
                    ? Icons.check_box_outlined
                    : Icons.check_box_outline_blank,
              ),
            ],
          ),
        ),
      );

  Widget _step(
    String title,
    String display,
    double value,
    ({double min, double max, double step}) range,
    ValueChanged<double> change,
  ) {
    Widget button(bool increase) {
      final enabled = increase ? value < range.max : value > range.min;
      return SizedBox.square(
        dimension: 48,
        child: EinkButton(
          label: "$title ${increase ? '+' : '−'}",
          onPressed: enabled
              ? () => change(value + (increase ? range.step : -range.step))
              : null,
          repeat: true,
          child: Icon(
            increase ? Icons.add : Icons.remove,
            color: enabled ? Colors.black : Colors.grey,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(left: 10),
      child: Row(
        children: [
          Expanded(child: Text(title, maxLines: 2)),
          button(false),
          SizedBox(
            width: 122,
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(display)),
          ),
          button(true),
        ],
      ),
    );
  }
}
