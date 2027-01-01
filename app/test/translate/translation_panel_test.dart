import 'dart:async';

import 'package:easyreader/translate/easydict.dart';
import 'package:easyreader/translate/translation.dart';
import 'package:easyreader/translate/translation_panel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/test_app.dart';
import 'fake_dictionary.dart';

const empty = Lookup(text: 'whispered', from: 'en', to: 'cs');

Future<void> show(WidgetTester tester, Translation translation) async {
  await tester.pumpWidget(
    testApp(
      Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 674, maxHeight: 403.2),
            child: TranslationPanel(
              translation: translation,
              onClose: () {},
              atTop: false,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Finder includes(String text) => find.textContaining(text, findRichText: true);

void main() {
  testWidgets('lookup groups translations by labels in a compact panel', (
    tester,
  ) async {
    final dict = FakeDictionary()..pending = Completer<Lookup>();
    final t = Translation(dict, 'whispered', single: true, from: 'en');
    addTearDown(t.dispose);
    await show(tester, t);
    expect(includes('Translating…'), findsOneWidget);
    dict.pending!.complete(dict.answer);
    await tester.pumpAndSettle();
    expect(includes('whispered → whisper'), findsOneWidget);
    expect(includes('verb  šeptat, šuškat, zašeptat'), findsOneWidget);
    expect(tester.getSize(find.byType(TranslationPanel)).height, lessThan(220));
    await tester.tap(find.byIcon(Icons.open_in_new));
    expect(dict.openedWords, ['whispered']);
    expect(dict.translations, isEmpty);
  });

  testWidgets('a first headword matching the title appears only once', (
    tester,
  ) async {
    final dict = FakeDictionary()
      ..answer = const Lookup(
        text: 'burden',
        from: 'en',
        to: 'cs',
        groups: [
          LookupGroup('burden', [LookupEntry('břemeno')]),
          LookupGroup('burdened', [LookupEntry('zatížený')]),
        ],
      );
    final t = Translation(dict, 'burden', single: true, from: 'en');
    addTearDown(t.dispose);
    await show(tester, t);
    expect(find.text('burden', findRichText: true), findsOneWidget);
    expect(
      find.text('břemeno\nburdened\nzatížený', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('an unknown word uses the translator and shows the label', (
    tester,
  ) async {
    final dict = FakeDictionary()..answer = empty;
    final t = Translation(dict, 'whispered', single: true, from: 'en');
    addTearDown(t.dispose);
    await show(tester, t);
    expect(includes('Machine translation'), findsOneWidget);
    expect(includes('Překlad whispered'), findsOneWidget);
    expect(dict.translations, [('whispered', 'en')]);
    await tester.tap(find.byIcon(Icons.open_in_new));
    expect(dict.openedTranslators, ['whispered']);
  });

  testWidgets(
    'a partial translation stays visible while waiting, closing cancels the rest',
    (tester) async {
      final pause = Completer<String>();
      final dict = FakeDictionary()
        ..onTranslate = (text) async => text == 'two' ? pause.future : 'první';
      final t = Translation(
        dict,
        'one\n\ntwo\nthree',
        single: false,
        from: 'en',
      );
      await show(tester, t);
      expect(includes('první\nTranslating…'), findsOneWidget);
      expect(dict.translations, [('one', 'en'), ('two', 'en')]);
      await tester.pumpWidget(const SizedBox());
      t.dispose();
      expect(dict.cancelled, 1);
      pause.complete('druhý');
      await tester.pump();
      expect(dict.translations.length, 2);
    },
  );

  testWidgets('a dismissed lookup cannot start a late fallback', (
    tester,
  ) async {
    final dict = FakeDictionary()..pending = Completer<Lookup>();
    Translation(dict, 'word', single: true, from: 'en').dispose();
    dict.pending!.complete(empty);
    await tester.pump();
    expect(dict.translations, isEmpty);
  });

  testWidgets('missing translation model offers the EasyDict download screen', (
    tester,
  ) async {
    final dict = FakeDictionary()..failure = EasyDictFailure.modelMissing;
    final t = Translation(dict, 'a word', single: false, from: 'en');
    addTearDown(t.dispose);
    await show(tester, t);
    expect(includes('not downloaded'), findsOneWidget);
    await tester.tap(find.text('Download in EasyDict'));
    expect(dict.openedTranslators, ['a word']);
  });

  testWidgets('no EasyDict installed', (tester) async {
    final dict = FakeDictionary()..failure = EasyDictFailure.notInstalled;
    final t = Translation(dict, 'run', single: true, from: 'en');
    addTearDown(t.dispose);
    await show(tester, t);
    expect(includes('not installed'), findsOneWidget);
    expect(find.byIcon(Icons.open_in_new), findsNothing);
  });

  testWidgets(
    'long entries page inside the panel with swipes, taps and buttons',
    (tester) async {
      final dict = FakeDictionary()
        ..onTranslate = (text) async => 'word ' * 500;
      final t = Translation(dict, 'many words', single: false, from: 'en');
      addTearDown(t.dispose);
      await show(tester, t);
      final panel = find.byType(TranslationPanel);
      expect(tester.getSize(panel).height, lessThanOrEqualTo(403.2));
      expect(find.textContaining(RegExp('^1/')), findsOneWidget);
      await tester.drag(panel, const Offset(-180, 0));
      await tester.pump();
      expect(find.textContaining(RegExp('^2/')), findsOneWidget);
      await tester.tapAt(tester.getCenter(panel) + const Offset(100, 0));
      await tester.pump();
      expect(find.textContaining(RegExp('^3/')), findsOneWidget);
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pump();
      expect(find.textContaining(RegExp('^2/')), findsOneWidget);
    },
  );
}
