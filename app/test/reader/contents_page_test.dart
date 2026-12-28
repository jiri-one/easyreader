import 'package:easyreader/epub/model.dart';
import 'package:easyreader/reader/contents_page.dart';
import 'package:easyreader/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/test_app.dart';

void main() {
  testWidgets(
    'starts at the current chapter, shows known pages and returns a target',
    (tester) async {
      LinkTarget? selected;
      final entries = List.generate(
        35,
        (i) => TocEntry('Chapter $i', LinkTarget(i), depth: i % 2),
      );
      await tester.pumpWidget(
        testApp(
          Builder(
            builder: (context) => GestureDetector(
              onTap: () async {
                selected = await Navigator.push<LinkTarget>(
                  context,
                  instantRoute(
                    (_) => ContentsPage(
                      entries: entries,
                      position: const BookPosition(22, 0),
                      currentPage: 23,
                      pageOf: (target) =>
                          target.chapter == 23 ? null : target.chapter + 1,
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Chapter 0'), findsNothing);
      expect(find.text('23'), findsOneWidget);
      expect(find.text('24'), findsNothing);
      expect(
        tester.widget<Text>(find.text('Chapter 22')).style?.fontWeight,
        FontWeight.w700,
      );
      await tester.tap(find.text('Chapter 23'));
      await tester.pumpAndSettle();
      expect(selected, const LinkTarget(23));
    },
  );
}
