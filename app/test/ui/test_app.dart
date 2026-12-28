import 'package:easyreader/l10n/app_localizations.dart';
import 'package:easyreader/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget testApp(Widget home, {String language = 'en'}) => MaterialApp(
  theme: einkTheme(),
  locale: Locale(language),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: home,
);

Future<void> waitForFolder(WidgetTester tester) async {
  for (int i = 0; i < 100; i++) {
    await tester.pump();
    if (find.text('Loading…').evaluate().isEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  fail('Folder listing hung');
}
