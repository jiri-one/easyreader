import 'dart:io';

import 'package:easyreader/core/json_file.dart';
import 'package:easyreader/core/settings.dart';
import 'package:easyreader/platform/host.dart';
import 'package:easyreader/settings/about_page.dart';
import 'package:easyreader/settings/fonts.dart';
import 'package:easyreader/settings/sample.dart';
import 'package:easyreader/settings/settings_page.dart';
import 'package:easyreader/translate/easydict.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/test_app.dart';

class _Dict extends Fake implements EasyDict {
  _Dict({this.present = true});
  final bool present;
  @override
  Future<EasyDictStatus?> status() async => present
      ? const EasyDictStatus(
          version: '2.0',
          translation: {'en-cs': true, 'cs-en': false},
        )
      : null;
}

class _Host extends Host {
  _Host({this.installed = false, this.allowed = SleepCoverState.ready});
  final bool installed;
  final SleepCoverState allowed;
  int asked = 0;

  @override
  Future<SleepCoverState> allowSleepCover() async {
    asked++;
    return allowed;
  }

  @override
  Future<SleepCoverState> sleepCoverState() async => allowed;

  @override
  Future<bool> easyDictInstalled() async => installed;

  @override
  Future<List<String>> fontFamilies() async => ['Roboto', 'Literata', 'ABC'];
}

void main() {
  late Directory folder;
  late Settings settings;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('settings-');
    settings = Settings(JsonFile('${folder.path}/settings.json'));
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<void> start(
    WidgetTester tester, {
    double width = 674,
    double height = 896,
    String language = 'en',
    SleepCoverState sleepCover = SleepCoverState.unsupported,
    _Host? host,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    host ??= _Host();
    await tester.pumpWidget(
      testApp(
        SettingsPage(
          settings: settings,
          fonts: Fonts(host),
          easyDict: _Dict(),
          defaultFolder: folder.path,
          root: folder.path,
          host: host,
          sleepCover: sleepCover,
        ),
        language: language,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'sets the reader style and status line, updates the sample, repeats only while held',
    (tester) async {
      await start(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.add).first),
      );
      await tester.pump(const Duration(milliseconds: 540));
      await tester.pump(const Duration(milliseconds: 400));
      await gesture.up();
      final size = settings.fontSize;
      expect(size, greaterThan(12.5));
      await tester.pump(const Duration(milliseconds: 500));
      expect(settings.fontSize, size);
      expect(
        tester.widget<Sample>(find.byType(Sample)).settings.fontSize,
        size,
      );
      for (final index in [1, 2, 3, 4]) {
        await tester.tap(find.byIcon(Icons.add).at(index));
        await tester.pump();
      }
      for (final title in [
        'Italic',
        'Justify text',
        'Hyphenate words',
        'Clock',
        'Chapter',
        'Pages',
        'Bottom line only on tap',
      ]) {
        await tester.tap(find.text(title));
        await tester.pump();
      }
      final saved = Settings(JsonFile('${folder.path}/settings.json'));
      expect(saved.fontWeight, 500);
      expect(saved.lineHeight, 1.35);
      expect(saved.wordSpacing, 1.1);
      expect(saved.margin, 2);
      expect(saved.italic, isTrue);
      expect(saved.justify, isFalse);
      expect(saved.hyphenate, isFalse);
      expect(saved.showClock || saved.showChapter, isFalse);
      expect(saved.bookProgress, BookProgress.pages);
      expect(saved.statusOnTap, isTrue);
    },
  );

  testWidgets('the bottom line shows percent, pages or neither', (
    tester,
  ) async {
    await start(tester);
    expect(settings.bookProgress, BookProgress.percent);
    for (final (title, progress, selected) in [
      ('Pages', BookProgress.pages, 1),
      ('Percent', BookProgress.percent, 1),
      ('Percent', BookProgress.none, 0),
      ('Pages', BookProgress.pages, 1),
    ]) {
      await tester.tap(find.text(title));
      await tester.pump();
      expect(settings.bookProgress, progress);
      expect(find.byIcon(Icons.radio_button_checked), findsNWidgets(selected));
    }
  });

  testWidgets('the sleep cover asks for access and says what it lacks', (
    tester,
  ) async {
    const states = {
      SleepCoverState.ready: 'Cover while asleep',
      SleepCoverState.denied: 'Cover: allow in Shizuku',
      SleepCoverState.stopped: 'Cover: start Shizuku',
    };
    await start(tester);
    expect(find.text(states[SleepCoverState.ready]!), findsNothing);
    for (final MapEntry(key: allowed, value: label) in states.entries) {
      settings.sleepCover = false;
      final host = _Host(allowed: allowed);
      await tester.pumpWidget(const SizedBox());
      await start(tester, sleepCover: SleepCoverState.denied, host: host);
      await tester.tap(find.text(states[SleepCoverState.ready]!));
      await tester.pumpAndSettle();
      expect(settings.sleepCover, isTrue);
      expect(host.asked, 1);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(settings.sleepCover, isFalse);
      expect(host.asked, 1);
      expect(find.text(states[SleepCoverState.ready]!), findsOneWidget);
    }
  });

  testWidgets('the sleep cover notices access given in Shizuku', (
    tester,
  ) async {
    settings.sleepCover = true;
    final host = _Host();
    await start(tester, sleepCover: SleepCoverState.denied, host: host);
    expect(find.text('Cover: allow in Shizuku'), findsOneWidget);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Cover while asleep'), findsOneWidget);
    expect(host.asked, 0);
  });

  testWidgets('combines installed and packaged fonts and applies a selection', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.text('Font'));
    await tester.pumpAndSettle();
    for (final name in [...bundledFonts, 'ABC', 'Roboto']) {
      expect(find.text(name), findsOneWidget);
      expect(tester.widget<Text>(find.text(name)).style?.fontFamily, name);
    }
    await tester.tap(find.text('Bitter'));
    await tester.pumpAndSettle();
    expect(settings.fontFamily, 'Bitter');
    expect(find.text('Bitter'), findsOneWidget);
  });

  testWidgets(
    'Czech controls are reachable on a narrow screen, with one status per direction',
    (tester) async {
      await start(tester, width: 400, height: 600, language: 'cs');
      expect(find.text('Velikost'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pump();
      expect(find.text('Jazyk aplikace'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('O aplikaci'));
      await tester.pumpAndSettle();
      expect(find.text('EasyDict 2.0'), findsOneWidget);
      expect(find.textContaining('Model chybí'), findsOneWidget);
      expect(find.textContaining('Model je stažený'), findsOneWidget);
      await tester.tap(find.text('Licence'));
      await tester.pumpAndSettle();
      for (final name in [
        ...bundledFonts,
        'EasyReader',
        'Vzory pro dělení slov',
        'Shizuku',
      ]) {
        expect(find.text(name), findsOneWidget);
      }
      await tester.tap(find.text('Literata'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
    },
  );

  for (final (installed, message) in [
    (true, 'Update it'),
    (false, 'not installed'),
  ]) {
    testWidgets('reports EasyDict as "$message" when status is unavailable', (
      tester,
    ) async {
      await tester.pumpWidget(
        testApp(
          AboutPage(
            easyDict: _Dict(present: false),
            host: _Host(installed: installed),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(message), findsOneWidget);
    });
  }
}
