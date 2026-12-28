import 'package:easyreader/ui/paged_list.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

void main() {
  Widget list(int count, {ValueChanged<int>? open, int initialIndex = 0}) =>
      testApp(
        Center(
          child: SizedBox(
            width: 400,
            height: 306,
            child: PagedList(
              itemCount: count,
              initialIndex: initialIndex,
              rowHeight: 50,
              onOpen: open,
              itemBuilder: (_, i) => Text('Row $i'),
            ),
          ),
        ),
      );

  testWidgets('reserves the footer only when a whole row cannot fit', (
    tester,
  ) async {
    await tester.pumpWidget(list(6));
    expect(find.text('Row 5'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward), findsNothing);
    await tester.pumpWidget(list(7));
    expect(find.text('Row 4'), findsOneWidget);
    expect(find.text('Row 5'), findsNothing);
    expect(find.text('1/2'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_forward));
    await tester.pump();
    expect(find.text('Row 5'), findsOneWidget);
    expect(find.text('Row 4'), findsNothing);
    expect(find.text('2/2'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pump();
    expect(find.text('1/2'), findsOneWidget);
  });

  testWidgets('swipes and wheel move once in both directions', (tester) async {
    await tester.pumpWidget(list(11));
    for (final (offset, page) in const [
      (Offset(-100, 0), 2),
      (Offset(0, -100), 3),
      (Offset(100, 0), 2),
      (Offset(0, 100), 1),
    ]) {
      await tester.drag(find.byType(PagedList), offset);
      await tester.pump();
      expect(find.text('$page/3'), findsOneWidget);
    }
    for (final dy in [120.0, -120.0]) {
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(find.byType(PagedList)),
          scrollDelta: Offset(0, dy),
        ),
      );
      await tester.pump();
      expect(find.text(dy > 0 ? '2/3' : '1/3'), findsOneWidget);
    }
  });

  testWidgets('keys move pages and open a focused row', (tester) async {
    int? opened;
    await tester.pumpWidget(list(13, open: (i) => opened = i, initialIndex: 6));
    await tester.pump();
    for (final (key, page) in const [
      (LogicalKeyboardKey.pageDown, 3),
      (LogicalKeyboardKey.pageUp, 2),
      (LogicalKeyboardKey.audioVolumeDown, 3),
      (LogicalKeyboardKey.audioVolumeUp, 2),
      (LogicalKeyboardKey.arrowRight, 3),
      (LogicalKeyboardKey.arrowLeft, 2),
      (LogicalKeyboardKey.arrowUp, 1),
      (LogicalKeyboardKey.arrowDown, 2),
      (LogicalKeyboardKey.end, 3),
      (LogicalKeyboardKey.home, 1),
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
      expect(find.text('$page/3'), findsOneWidget, reason: key.keyLabel);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(opened, 1);
  });
}
