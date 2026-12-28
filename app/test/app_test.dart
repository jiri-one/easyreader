import 'dart:convert';
import 'dart:io';

import 'package:easyreader/app.dart';
import 'package:easyreader/core/json_file.dart';
import 'package:easyreader/core/settings.dart';
import 'package:easyreader/epub/model.dart';
import 'package:easyreader/library/book_store.dart';
import 'package:easyreader/library/reading_page.dart';
import 'package:easyreader/main.dart' as reader;
import 'package:easyreader/platform/host.dart';
import 'package:easyreader/reader/reader_controller.dart';
import 'package:easyreader/reader/reader_page.dart';
import 'package:easyreader/settings/fonts.dart';
import 'package:easyreader/translate/client.dart';
import 'package:easyreader/translate/easydict.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'epub/fixture.dart';
import 'translate/fake_dictionary.dart';
import 'ui/test_app.dart';

class _Host extends Host {
  late final void Function(String?) open;
  int dropped = 0;
  final covers = <List<String?>?>[];

  @override
  Future<void> setSleepCover(String book, String? image, String title) async =>
      covers.add([book, image, title]);

  @override
  Future<void> clearSleepCover() async => covers.add(null);

  @override
  Future<void> dropPendingBook() async => dropped++;

  @override
  void onOpenBook(void Function(String?) open) => this.open = open;

  @override
  Future<bool> hasFileAccess() async => true;
}

String _folder() {
  final folder = Directory.systemTemp.createTempSync('reader-');
  addTearDown(() => folder.deleteSync(recursive: true));
  return folder.path;
}

EasyReaderApp _app(
  String root,
  Host host, {
  EasyDict? dictionary,
  String? initialBook,
}) => EasyReaderApp(
  settings: Settings(JsonFile('$root/settings.json')),
  host: host,
  folders: HostFolders(data: root, books: root),
  store: BookStore(JsonFile('$root/progress.json')),
  fonts: Fonts(host),
  easyDict: dictionary ?? FakeDictionary(),
  initialBook: initialBook,
);

File _book() => archive({
  'mimetype': 'application/epub+zip',
  'META-INF/container.xml': '<rootfile full-path="package.opf"/>',
  'package.opf': '''
        <package><metadata><title>First title</title></metadata>
          <manifest><item id="a" href="a.xhtml" media-type="application/xhtml+xml"/></manifest>
          <spine><itemref idref="a"/></spine>
        </package>''',
  'a.xhtml': '<html><body><p>The first page</p></body></html>',
});

String _novel(String root, String title) => archive({
  'META-INF/container.xml': '<rootfile full-path="package.opf"/>',
  'package.opf':
      '''
        <package><metadata><title>$title</title></metadata>
          <manifest><item id="a" href="a.xhtml" media-type="application/xhtml+xml"/></manifest>
          <spine><itemref idref="a"/><itemref idref="a"/><itemref idref="a"/></spine>
        </package>''',
  'a.xhtml': '<html><body><p>A page of $title</p></body></html>',
}).renameSync('$root/$title.epub').path;

const _channel = MethodChannel('easyreader/host');

Future<EasyReaderApp> _start(
  WidgetTester tester,
  String root, {
  Object? Function(List<Object?> kept)? initial,
}) async {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    _channel,
    (call) async => switch (call.method) {
      'folders' => {'data': root, 'books': root},
      'fontFamilies' => ['Georgia'],
      'initialBook' => initial?.call(call.arguments as List<Object?>),
      _ => null,
    },
  );
  addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
  await reader.main();
  await tester.pumpAndSettle();
  return tester.widget<EasyReaderApp>(find.byType(EasyReaderApp));
}

void main() {
  testWidgets('a missing font is replaced just for this run', (tester) async {
    final root = _folder();
    final file = JsonFile('$root/settings.json');
    Settings(file).fontFamily = 'Garamond';
    final app = await _start(tester, root);
    expect(app.settings.fontFamily, bundledFonts.first);
    app.settings.italic = true;
    expect(Settings(file).fontFamily, 'Garamond');
    expect(await app.fonts.load('Georgia'), isTrue);
  });

  testWidgets('a pending import skips the last book and reports a read error', (
    tester,
  ) async {
    final root = _folder();
    final last = File('$root/previous.epub')..createSync();
    final store = BookStore(JsonFile('$root/progress.json'));
    for (final (path, offset, progress) in [
      ('started', 7, .5),
      ('finished', 7, 1.0),
      ('untouched', 0, .1),
      (last.path, 0, .5),
    ]) {
      store.save(
        BookRecord(
          id: path,
          path: path,
          position: BookPosition(0, offset),
          progress: progress,
        ),
      );
    }
    List<Object?>? kept;
    final app = await _start(
      tester,
      root,
      initial: (paths) {
        kept = paths;
        return {'pending': true};
      },
    );
    expect(kept, [last.path, 'started']);
    expect(app.initialBook, isNull);
    await waitForFolder(tester);
    expect(find.text('previous'), findsOneWidget);

    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(const MethodCall('openBook')),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.text('This book cannot be opened.'), findsOneWidget);
    expect(app.store.last?.path, last.path);
  });

  testWidgets(
    'language changes immediately and fits the Leaf2 with system bars',
    (tester) async {
      // BOOX gives apps 350 dpi instead of the real 300.
      tester.view.physicalSize = const Size(1264, 1680);
      tester.view.devicePixelRatio = 350 / 160;
      tester.view.padding = const FakeViewPadding(top: 86);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final root = _folder();
      final file = JsonFile('$root/settings.json');
      await tester.pumpWidget(_app(root, _Host()));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      expect(find.text('System'), findsOneWidget);
      expect(find.text('Font'), findsOneWidget);
      expect(find.bySemanticsLabel('About'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward), findsNothing);
      await tester.tap(find.bySemanticsLabel('App language +'));
      await tester.pumpAndSettle();
      expect(find.text('Čeština'), findsOneWidget);
      expect(find.text('Písmo'), findsOneWidget);
      expect(find.bySemanticsLabel('O aplikaci'), findsOneWidget);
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

  testWidgets('lookup labels follow the saved, selected and system languages', (
    tester,
  ) async {
    const channel = MethodChannel('easyreader/easydict');
    final messenger = tester.binding.defaultBinaryMessenger;
    final locales = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'lookup') return null;
      final request =
          jsonDecode(call.arguments as String) as Map<String, dynamic>;
      locales.add(request['locale'] as String);
      return '{"text":"go","from":"en","to":"cs","groups":[]}';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final root = _folder();
    Settings(JsonFile('$root/settings.json')).appLanguage = 'cs';
    final dictionary = EasyDictClient.android();
    final app = _app(root, _Host(), dictionary: dictionary);
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    await dictionary.lookup('go');
    tester.platformDispatcher.localesTestValue = const [Locale('cs')];
    app.settings.appLanguage = 'en';
    await tester.pumpAndSettle();
    await dictionary.lookup('go');
    app.settings.appLanguage = null;
    await tester.pumpAndSettle();
    await dictionary.lookup('go');
    tester.platformDispatcher.localesTestValue = const [Locale('en')];
    await tester.pumpAndSettle();
    await dictionary.lookup('go');
    expect(locales, ['cs', 'en', 'cs', 'en']);
  });

  testWidgets('only a book that opens becomes the last one', (tester) async {
    final book = _book();
    final root = book.parent.path;
    final host = _Host();
    final app = _app(root, host);
    app.settings
      ..hyphenate = false
      ..showClock = false
      ..hintShown = true;
    await tester.pumpWidget(app);
    await waitForFolder(tester);
    host.open(book.path);
    await tester.pumpAndSettle();
    expect(app.store.last?.path, book.path);
    host.open((File('$root/broken.epub')..createSync()).path);
    await tester.pumpAndSettle();
    expect(app.store.last?.path, book.path);
    expect(host.dropped, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await waitForFolder(tester);
    await tester.tap(find.text('book'));
    expect(host.dropped, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('only a wanted sleep cover follows the open book', (
    tester,
  ) async {
    final book = _book();
    final root = book.parent.path;
    final host = _Host();
    final app = _app(root, host, initialBook: book.path);
    app.settings
      ..hyphenate = false
      ..showClock = false
      ..hintShown = true;
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    expect(host.covers, isEmpty);
    app.settings.sleepCover = true;
    app.settings.italic = true;
    expect(host.covers, [
      [book.path, null, 'First title'],
    ]);
    final next = _novel(root, 'Next');
    host.open(next);
    await tester.pumpAndSettle();
    expect(host.covers.skip(1), [
      [next, null, 'Next'],
    ]);
    app.settings.sleepCover = false;
    expect(host.covers.last, isNull);
    await tester.pumpAndSettle();
  });

  testWidgets('a file request replaces an open book and closes its panels', (
    tester,
  ) async {
    final book = _book();
    final root = book.parent.path;
    final host = _Host();
    final app = _app(root, host, initialBook: book.path);
    app.settings
      ..hyphenate = false
      ..showClock = false
      ..hintShown = true;
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    expect(app.store.last?.path, book.path);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.pumpAndSettle();
    expect(find.text('Contents'), findsOneWidget);
    host.open('$root/missing.epub');
    await tester.pumpAndSettle();
    expect(find.text('Contents'), findsNothing);
    expect(find.text('This book is no longer here.'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await waitForFolder(tester);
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

  testWidgets('started books switch from the reader and from the browser', (
    tester,
  ) async {
    final root = _folder();
    final [first, second] = [
      for (final title in ['First', 'Second']) _novel(root, title),
    ];
    final host = _Host();
    final app = _app(root, host, initialBook: first);
    app.settings
      ..hyphenate = false
      ..hintShown = true;
    Object? bars;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
        bars = call.arguments;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    ReaderController reader() =>
        tester.widget<ReaderPage>(find.byType(ReaderPage)).controller;
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    Future<void> choose(String title) async {
      expect(find.byType(ReadingPage), findsOneWidget);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.byType(ReadingPage), findsNothing);
    }

    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    await press(LogicalKeyboardKey.keyR);
    expect(find.text('No book is in progress.'), findsOneWidget);
    await press(LogicalKeyboardKey.escape);
    await press(LogicalKeyboardKey.pageDown);
    final opened = reader();
    await press(LogicalKeyboardKey.keyR);
    await choose('First');
    expect(reader(), opened);
    expect(host.dropped, 0);

    host.open(second);
    await tester.pumpAndSettle();
    await press(LogicalKeyboardKey.pageDown);
    await press(LogicalKeyboardKey.keyR);
    await choose('First');
    expect([reader().path, reader().pageNumber], [first, 2]);
    expect(host.dropped, 1);

    await press(LogicalKeyboardKey.escape);
    await waitForFolder(tester);
    await tester.tap(find.text('In progress'));
    await tester.pumpAndSettle();
    await choose('Second');
    expect([reader().path, reader().pageNumber], [second, 2]);
    await press(LogicalKeyboardKey.keyR);
    await choose('First');
    expect(reader().path, first);
    expect(bars, 'SystemUiMode.immersiveSticky');
    host.open(second);
    await tester.pumpAndSettle();
    expect(reader().path, second);
    expect(bars, 'SystemUiMode.immersiveSticky');
    await press(LogicalKeyboardKey.escape);
    expect(bars, 'SystemUiMode.edgeToEdge');
    await waitForFolder(tester);
    expect(find.byType(ReaderPage), findsNothing);
    expect(find.text('66%'), findsNWidgets(2));
  });
}
