import 'dart:io';

import 'package:easyreader/core/json_file.dart';
import 'package:easyreader/epub/model.dart';
import 'package:easyreader/library/book_store.dart';
import 'package:easyreader/library/folder.dart';
import 'package:easyreader/library/folder_page.dart';
import 'package:easyreader/platform/host.dart';
import 'package:easyreader/ui/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/test_app.dart';

class _Host extends Host {
  bool allowed = true;
  @override
  Future<bool> hasFileAccess() async => allowed;
  @override
  Future<void> requestFileAccess() async => allowed = true;
}

void main() {
  late Directory root;
  late _Host host;
  late BookStore store;
  late List<String> opened;

  setUp(() {
    root = Directory.systemTemp.createTempSync('reader-');
    host = _Host();
    store = BookStore(JsonFile('${root.path}/progress.json'));
    opened = [];
  });
  tearDown(() => root.deleteSync(recursive: true));

  Widget browser([String? path]) => testApp(
    FolderPage(
      host: host,
      root: root.path,
      initialFolder: path ?? root.path,
      store: store,
      onOpenBook: (path) async => opened.add(path),
      onReading: () async => opened.add('reading'),
      onSettings: () => opened.add('settings'),
    ),
  );

  void record(String id, String path, double progress) {
    store.save(
      BookRecord(
        id: id,
        path: path,
        position: BookPosition.start,
        progress: progress,
      ),
    );
  }

  test('orders folders, Czech digraphs, diacritics and numbers without reading EPUBs', () async {
    for (final name in [
      'Cín',
      'Čáp',
      'Husa',
      'Chata',
      'Idea',
      'Čas',
      'Cukr',
      'Řeka',
      'Rok',
      'Zub',
      'Žába',
      'Kniha 11',
      'Kniha 2',
    ]) {
      File('${root.path}/$name.EpUb').createSync();
    }
    Directory('${root.path}/Žurnál').createSync();
    File('${root.path}/jiné.pdf').createSync();
    final list = await listFolder(root.path, foldersOnly: false);
    expect(list.map((x) => x.name), [
      'Žurnál',
      'Cín',
      'Cukr',
      'Čáp',
      'Čas',
      'Husa',
      'Chata',
      'Idea',
      'Kniha 2',
      'Kniha 11',
      'Rok',
      'Řeka',
      'Zub',
      'Žába',
    ]);
  });

  testWidgets(
    'permission, progress, callbacks and return to the same folder and page',
    (tester) async {
      host.allowed = false;
      final folder = Directory('${root.path}/Shelf')..createSync();
      for (var i = 1; i <= 25; i++) {
        File('${folder.path}/Title $i.epub').createSync();
      }
      for (final (id, progress) in const [(1, 0.29), (2, 1.0)]) {
        record('$id', '${folder.path}/Title $id.epub', progress);
      }
      await tester.pumpWidget(browser());
      await waitForFolder(tester);
      await tester.tap(find.text('Allow access to files'));
      await tester.pump();
      await waitForFolder(tester);
      expect(find.text('Shelf'), findsOneWidget);
      expect(find.text('29%'), findsOneWidget);
      expect(find.text('finished'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pump();
      await tester.tap(find.text('Title 25'));
      await waitForFolder(tester);
      expect(find.text('Title 25'), findsOneWidget);
      expect(opened, ['${folder.path}/Title 25.epub']);
      await tester.tap(find.byIcon(Icons.settings_outlined));
      expect(opened.last, 'settings');
      await tester.tap(find.byIcon(Icons.arrow_upward));
      await waitForFolder(tester);
      expect(find.text('Shelf'), findsOneWidget);
    },
  );

  testWidgets('started books are one tap away in a window of any width', (
    tester,
  ) async {
    final book = File('${root.path}/Title.epub')..createSync();
    addTearDown(tester.view.reset);
    for (final width in [360.0, 420.0]) {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = Size(width, 800);
      await tester.pumpWidget(browser());
      await waitForFolder(tester);
      record('book', book.path, width / 1000);
      await tester.tap(find.bySemanticsLabel('In progress'));
      final progress = find.text('${width ~/ 10}%');
      for (var i = 0; i < 100 && progress.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
      expect(progress, findsOneWidget);
    }
    expect(opened, ['reading', 'reading']);
  });

  testWidgets('restores a late book and the page that led to a subfolder', (
    tester,
  ) async {
    for (var i = 1; i <= 26; i++) {
      Directory('${root.path}/Shelf $i').createSync();
    }
    final last = File('${root.path}/Čítanka.epub')..createSync();
    record('last', last.path, 0.72);
    await tester.pumpWidget(browser());
    await waitForFolder(tester);
    expect(find.text('72%'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward), findsNothing);
    expect(find.text('Shelf 1'), findsNothing);
    await tester.tap(find.text('Shelf 26'));
    await waitForFolder(tester);
    expect(find.text('Shelf 26'), findsOneWidget);
    expect(find.text(root.path), findsNothing);
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await waitForFolder(tester);
    expect(find.text('72%'), findsOneWidget);
  });

  testWidgets('opening a book on startup remembers its parent page', (
    tester,
  ) async {
    for (var i = 1; i <= 26; i++) {
      Directory('${root.path}/Shelf $i').createSync();
    }
    final last = File('${root.path}/Shelf 26/Last.epub')..createSync();
    record('last', last.path, 0.6);
    await tester.pumpWidget(browser());
    await waitForFolder(tester);
    expect(find.text('Last'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await waitForFolder(tester);
    expect(find.text('Shelf 26'), findsOneWidget);
    expect(find.text('Shelf 1'), findsNothing);
  });

  testWidgets('distinguishes missing, unreadable and empty paths', (
    tester,
  ) async {
    final path = '${root.path}/nonexistent';
    await tester.pumpWidget(browser(path));
    await waitForFolder(tester);
    expect(find.text('This folder no longer exists.'), findsOneWidget);
    File(path).createSync();
    await tester.tap(find.text('Try again'));
    await waitForFolder(tester);
    expect(find.text('This folder cannot be read.'), findsOneWidget);
    await tester.pumpWidget(browser());
    await waitForFolder(tester);
    expect(
      find.text('There are no EPUB books in this folder.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'folder choice excludes files, stops at root and returns current path',
    (tester) async {
      final child = Directory('${root.path}/Test')..createSync();
      File('${root.path}/Book.epub').createSync();
      String? selected;
      await tester.pumpWidget(
        testApp(
          Builder(
            builder: (context) => GestureDetector(
              onTap: () async {
                selected = await Navigator.push<String>(
                  context,
                  instantRoute(
                    (_) => FolderPage.choose(
                      host: host,
                      root: root.path,
                      initialFolder: child.path,
                    ),
                  ),
                );
              },
              child: const Text('start'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('start'));
      await waitForFolder(tester);
      await tester.tap(find.byIcon(Icons.arrow_upward));
      await waitForFolder(tester);
      expect(find.text('Book'), findsNothing);
      expect(find.text('Test'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_upward));
      await waitForFolder(tester);
      await tester.tap(find.text('Use this folder'));
      await tester.pumpAndSettle();
      expect(selected, root.path);
    },
  );
}
