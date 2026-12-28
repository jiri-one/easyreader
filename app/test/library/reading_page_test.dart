import 'dart:io';

import 'package:easyreader/core/json_file.dart';
import 'package:easyreader/epub/model.dart';
import 'package:easyreader/library/book_store.dart';
import 'package:easyreader/library/reading_page.dart';
import 'package:easyreader/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/test_app.dart';

void main() {
  testWidgets('only books in progress are offered, the last read one first', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('reading-');
    addTearDown(() => root.deleteSync(recursive: true));
    final store = BookStore(JsonFile('${root.path}/progress.json'));
    File save(
      String name, {
      int offset = 1,
      double progress = 0.5,
      DateTime? read,
      String? title,
    }) {
      final file = File('${root.path}/$name.epub')..createSync();
      store.save(
        BookRecord(
          id: name,
          path: file.path,
          position: BookPosition(0, offset),
          progress: progress,
          title: title,
          read: read,
        ),
      );
      return file;
    }

    final now = DateTime.now();
    DateTime ago(int days) => DateTime(now.year, now.month, now.day - days, 9);
    save('Undated');
    save('Years ago', read: ago(800));
    save('Days ago', read: ago(5));
    save('Yesterday', read: ago(1));
    final today = save('Today', progress: 0.427, read: now);
    save('1', title: 'A copy');
    save('Finished', progress: 1);
    save('Untouched', offset: 0);
    save('Deleted').deleteSync();

    String? chosen;
    await tester.pumpWidget(
      testApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => chosen = await Navigator.push(
              context,
              instantRoute((_) => ReadingPage(store: store)),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    String day(int days) =>
        DateFormat(ago(days).year == now.year ? 'MMM d' : 'MMM d, y')
            .format(ago(days));
    expect(
      tester.widgetList<Text>(find.byType(Text)).map((text) => text.data),
      [
        'In progress',
        ...['A copy', '50%'],
        ...['Today', 'today', '42%'],
        ...['Yesterday', 'yesterday', '50%'],
        ...['Days ago', day(5), '50%'],
        ...['Years ago', day(800), '50%'],
        ...['Undated', '50%'],
      ],
    );
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(chosen, today.path);
  });
}
