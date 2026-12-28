import 'dart:convert';
import 'dart:io';

import 'package:easyreader/app.dart';
import 'package:easyreader/core/json_file.dart';
import 'package:easyreader/core/settings.dart';
import 'package:easyreader/epub/model.dart';
import 'package:easyreader/library/book_store.dart';
import 'package:easyreader/main.dart' as reader;
import 'package:easyreader/platform/host.dart';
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
  final imports = <(String, bool)>[];

  @override
  Future<void> finishImport(String path, bool opened) async {
    imports.add((path, opened));
  }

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

const _channel = MethodChannel('easyreader/host');

Future<EasyReaderApp> _start(
  WidgetTester tester,
  String root, {
  Object? initial,
}) async {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    _channel,
    (call) async => switch (call.method) {
      'folders' => {'data': root, 'books': root},
      'fontFamilies' => ['Georgia'],
      'initialBook' => initial,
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
    BookStore(JsonFile('$root/progress.json')).save(
      BookRecord(
        id: 'previous',
        path: last.path,
        position: BookPosition.start,
        progress: .5,
        opened: DateTime.now(),
      ),
    );
    final app = await _start(tester, root, initial: {'pending': true});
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
      tester.view.physicalSize = const Size(674, 896);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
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

  testWidgets('only a working import can replace the last copy', (
    tester,
  ) async {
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
    final imports = Directory('$root/imports')..createSync();
    final copy = book.copySync('${imports.path}/copy.epub');
    final broken = File('${imports.path}/broken.epub')..createSync();
    host.open(copy.path);
    await tester.pumpAndSettle();
    expect(app.store.last?.path, copy.path);
    host.open(broken.path);
    await tester.pumpAndSettle();
    expect(host.imports, [(copy.path, true), (broken.path, false)]);
    expect(app.store.last?.path, copy.path);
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
}
