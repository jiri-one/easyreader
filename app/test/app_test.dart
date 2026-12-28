import 'dart:io';

import 'package:easyreader/app.dart';
import 'package:easyreader/core/json_file.dart';
import 'package:easyreader/core/settings.dart';
import 'package:easyreader/library/book_store.dart';
import 'package:easyreader/platform/host.dart';
import 'package:easyreader/reader/reader_page.dart';
import 'package:easyreader/settings/fonts.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'epub/fixture.dart';
import 'translate/fake_dictionary.dart';

class _Host extends Host {
  late final void Function(String) open;

  @override
  void onOpenBook(void Function(String) open) => this.open = open;

  @override
  Future<bool> hasFileAccess() async => true;
}

void main() {
  testWidgets(
    'language changes immediately and fits the Leaf2 with system bars',
    (tester) async {
      tester.view.physicalSize = const Size(674, 896);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final root = Directory.systemTemp.createTempSync('reader-');
      addTearDown(() => root.deleteSync(recursive: true));
      final file = JsonFile('${root.path}/settings.json');
      final host = _Host();
      await tester.pumpWidget(
        EasyReaderApp(
          settings: Settings(file),
          host: host,
          folders: HostFolders(data: root.path, books: root.path),
          store: BookStore(JsonFile('${root.path}/progress.json')),
          fonts: Fonts(host),
          easyDict: FakeDictionary(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      expect(find.text('System'), findsOneWidget);
      expect(find.text('Font'), findsOneWidget);
      expect(find.text('About'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward), findsNothing);
      await tester.tap(find.bySemanticsLabel('App language +'));
      await tester.pumpAndSettle();
      expect(find.text('Čeština'), findsOneWidget);
      expect(find.text('Písmo'), findsOneWidget);
      expect(find.text('O aplikaci'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward), findsNothing);
      expect(Settings(file).appLanguage, 'cs');
      await tester.tap(find.bySemanticsLabel('Jazyk aplikace +'));
      await tester.pumpAndSettle();
      expect(find.text('English'), findsOneWidget);
      expect(Settings(file).appLanguage, 'en');
      await tester.tap(find.bySemanticsLabel('App language −'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Jazyk aplikace −'));
      await tester.pumpAndSettle();
      expect(find.text('System'), findsOneWidget);
      expect(Settings(file).appLanguage, isNull);
    },
  );

  testWidgets('a file request replaces an open book and closes its panels', (
    tester,
  ) async {
    final book = archive({
      'mimetype': 'application/epub+zip',
      'META-INF/container.xml': '<rootfile full-path="package.opf"/>',
      'package.opf': '''
        <package><metadata><title>First title</title></metadata>
          <manifest><item id="a" href="a.xhtml" media-type="application/xhtml+xml"/></manifest>
          <spine><itemref idref="a"/></spine>
        </package>''',
      'a.xhtml': '<html><body><p>The first page</p></body></html>',
    });
    final root = book.parent.path;
    final host = _Host();
    final settings = Settings(JsonFile('$root/settings.json'))
      ..hyphenate = false
      ..showClock = false
      ..hintShown = true;
    final store = BookStore(JsonFile('$root/progress.json'));
    await tester.pumpWidget(
      EasyReaderApp(
        settings: settings,
        host: host,
        folders: HostFolders(data: root, books: root),
        store: store,
        fonts: Fonts(host),
        easyDict: FakeDictionary(),
        initialBook: book.path,
      ),
    );
    await tester.pumpAndSettle();
    expect(store.last?.path, book.path);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.pumpAndSettle();
    expect(find.text('Contents'), findsOneWidget);
    host.open('$root/missing.epub');
    await tester.pumpAndSettle();
    expect(find.text('Contents'), findsNothing);
    expect(find.text('This book is no longer here.'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    for (var i = 0; i < 100 && find.text('book').evaluate().isEmpty; i++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    expect(find.byType(ReaderPage), findsNothing);
    await tester.tap(find.text('book'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.pumpAndSettle();
    expect(find.text('First title'), findsOneWidget);
    host.open('$root/missing.epub');
    await tester.pumpAndSettle();
    expect(find.text('This book is no longer here.'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('book'), findsOneWidget);
  });
}
