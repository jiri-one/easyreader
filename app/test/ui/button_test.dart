import 'package:easyreader/ui/button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

void main() {
  testWidgets('a held button stops repeating when the app loses focus', (
    tester,
  ) async {
    var presses = 0;
    await tester.pumpWidget(
      testApp(
        EinkButton(
          repeat: true,
          onPressed: () => presses++,
          child: const Text('+'),
        ),
      ),
    );
    final g = await tester.startGesture(tester.getCenter(find.text('+')));
    await tester.pump(const Duration(milliseconds: 520));
    expect(presses, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 500));
    await g.up();
    expect(presses, 1);
  });
}
