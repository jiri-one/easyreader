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

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.settings,
    required this.fonts,
    required this.easyDict,
    required this.defaultFolder,
    required this.root,
    required this.host,
    this.sleepCover = SleepCoverState.unsupported,
  });

  final Settings settings;
  final Fonts fonts;
  final EasyDict easyDict;
  final String defaultFolder;
  final String root;
  final Host host;
  final SleepCoverState sleepCover;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late var _sleepCover = widget.sleepCover;
  late final AppLifecycleListener _lifecycle;
  Settings get settings => widget.settings;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () async =>
          _showSleepCover(await widget.host.sleepCoverState()),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _showSleepCover(SleepCoverState state) {
    if (mounted) setState(() => _sleepCover = state);
  }

  Future<void> _setSleepCover(bool on) async {
    settings.sleepCover = on;
    if (on) _showSleepCover(await widget.host.allowSleepCover());
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final number = NumberFormat('0.##', s.localeName);
    return Screen(
      title: s.settings,
      actions: [
        EinkIcon(
          icon: Icons.info_outline,
          label: s.about,
          onPressed: () => Navigator.of(context).push<void>(
            instantRoute(
              (_) => AboutPage(easyDict: widget.easyDict, host: widget.host),
            ),
          ),
        ),
      ],
      child: Center(
        child: SizedBox(
          width: 880,
          child: ListenableBuilder(
            listenable: settings,
            builder: (context, _) => _controls(context, number),
          ),
        ),
      ),
    );
  }

  Widget _controls(BuildContext context, NumberFormat number) {
    final s = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    final folder = settings.libraryFolder ?? widget.defaultFolder;
    final rows = [
      _link(s.font, settings.fontFamily, () async {
        final next = await navigator.push<String>(
          instantRoute(
            (_) => FontPage(fonts: widget.fonts, selected: settings.fontFamily),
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
      _choice(s.fontWeight, settings.fontWeight, Settings.fontWeights, [
        s.weightNormal,
        s.weightMedium,
        s.weightSemiBold,
        s.weightBold,
      ], (v) => settings.fontWeight = v),
      _toggle(s.italic, settings.italic, (v) => settings.italic = v),
      _step(
        s.lineSpacing,
        number.format(settings.lineHeight),
        settings.lineHeight,
        Settings.lineHeights,
        (v) => settings.lineHeight = v,
      ),
      _step(
        s.wordSpacing,
        NumberFormat.percentPattern(s.localeName).format(settings.wordSpacing),
        settings.wordSpacing,
        Settings.wordSpacings,
        (v) => settings.wordSpacing = v,
      ),
      _step(
        s.margins,
        '${number.format(settings.margin)} mm',
        settings.margin,
        Settings.margins,
        (v) => settings.margin = v,
      ),
      Row(
        children: [
          Expanded(
            child: _toggle(
              s.justify,
              settings.justify,
              (v) => settings.justify = v,
            ),
          ),
          Expanded(
            child: _toggle(
              s.hyphenate,
              settings.hyphenate,
              (v) => settings.hyphenate = v,
            ),
          ),
        ],
      ),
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
                s.chapter,
                settings.showChapter,
                (v) => settings.showChapter = v,
              ),
            ),
            for (final (title, value) in [
              (s.percent, BookProgress.percent),
              (s.pages, BookProgress.pages),
            ])
              Expanded(
                child: _toggle(
                  title,
                  settings.bookProgress == value,
                  (v) => settings.bookProgress = v ? value : BookProgress.none,
                  radio: true,
                ),
              ),
          ],
        ),
      ),
      Row(
        children: [
          Expanded(
            child: _toggle(
              s.statusOnTap,
              settings.statusOnTap,
              (v) => settings.statusOnTap = v,
            ),
          ),
          if (_sleepCover != SleepCoverState.unsupported)
            Expanded(
              child: _toggle(
                switch (_sleepCover) {
                  SleepCoverState.stopped when settings.sleepCover =>
                    s.sleepCoverStopped,
                  SleepCoverState.denied when settings.sleepCover =>
                    s.sleepCoverDenied,
                  _ => s.sleepCover,
                },
                settings.sleepCover,
                _setSleepCover,
              ),
            ),
        ],
      ),
      _link(
        s.booksFolder,
        folder == '/' ? folder : folder.split('/').last,
        () async {
          final next = await navigator.push<String>(
            instantRoute(
              (_) => FolderPage.choose(
                initialFolder: folder,
                root: widget.root,
                host: widget.host,
              ),
            ),
          );
          if (next != null) settings.libraryFolder = next;
        },
      ),
      _choice<String?>(
        s.appLanguage,
        settings.appLanguage,
        const [null, 'cs', 'en'],
        [s.systemLanguage, s.czechLanguage, s.englishLanguage],
        (v) => settings.appLanguage = v,
      ),
    ];
    final rowHeight = MediaQuery.textScalerOf(context)
        .scale(36)
        .clamp(48.0, 100.0);
    return LayoutBuilder(
      builder: (context, box) {
        final preview = (box.maxHeight * .2).clamp(96.0, 160.0);
        final room = (box.maxHeight - rows.length * rowHeight - 1)
            .floorToDouble();
        return Column(
          children: [
            SizedBox(
              height: room >= 96 && room < preview ? room : preview,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Sample(settings),
              ),
            ),
            const Divider(),
            Expanded(
              child: PagedList(
                itemCount: rows.length,
                rowHeight: rowHeight,
                itemBuilder: (_, i) => rows[i],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _link(String title, String value, VoidCallback open) => EinkButton(
    onPressed: open,
    child: Row(
      spacing: 10,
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

  Widget _toggle(
    String title,
    bool checked,
    ValueChanged<bool> change, {
    bool radio = false,
  }) => Semantics(
    checked: checked,
    inMutuallyExclusiveGroup: radio,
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
          Icon(switch ((radio, checked)) {
            (true, true) => Icons.radio_button_checked,
            (true, false) => Icons.radio_button_unchecked,
            (false, true) => Icons.check_box_outlined,
            (false, false) => Icons.check_box_outline_blank,
          }),
        ],
      ),
    ),
  );

  Widget _choice<T>(
    String title,
    T value,
    List<T> values,
    List<String> names,
    ValueChanged<T> change,
  ) {
    final index = values.indexOf(value).clamp(0, values.length - 1);
    return _step(title, names[index], index.toDouble(), (
      min: 0.0,
      max: (values.length - 1).toDouble(),
      step: 1.0,
    ), (next) => change(values[next.toInt()]));
  }

  Widget _step(
    String title,
    String display,
    double value,
    ({double min, double max, double step}) range,
    ValueChanged<double> change,
  ) {
    Widget button(bool increase) {
      final enabled = increase ? value < range.max : value > range.min;
      return EinkIcon(
        icon: increase ? Icons.add : Icons.remove,
        label: "$title ${increase ? '+' : '−'}",
        onPressed: enabled
            ? () => change(value + (increase ? range.step : -range.step))
            : null,
        repeat: true,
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
