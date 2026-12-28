import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easyreader/translate/client.dart';
import 'package:easyreader/translate/easydict.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Matcher failsWith(EasyDictFailure failure) => throwsA(
  isA<EasyDictException>().having((e) => e.failure, 'failure', failure),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('JSON lines', () {
    EasyDictClient client({Duration idle = const Duration(minutes: 1)}) {
      final dict = EasyDictClient.linux(
        executable: File('test/translate/fake_api.py').absolute.path,
        idle: idle,
      );
      addTearDown(dict.dispose);
      return dict;
    }

    test(
      'a lookup can overtake a translation and a new one cancels it',
      () async {
        final dict = client();
        final cancelled = expectLater(
          dict.translate('wait'),
          failsWith(EasyDictFailure.cancelled),
        );
        final lookup = await dict.lookup('šeptal', from: 'cs');
        expect(lookup.text, 'šeptal');
        expect(lookup.from, 'cs');
        expect(lookup.baseForms, ['whisper']);
        final entry = lookup.groups.single.entries.single;
        expect(entry.text, 'šeptat');
        expect(entry.note, 'tiše');
        expect(entry.labels, ['sloveso']);
        expect(await dict.translate('Hi\nthere'), 'Překlad\nHi\nthere');
        await cancelled;
        await expectLater(
          dict.translate('missing'),
          failsWith(EasyDictFailure.modelMissing),
        );
      },
    );

    for (final text in ['startup', 'crash']) {
      test('drops a cancelled translation during helper $text', () async {
        final dict = client();
        final old = expectLater(
          dict.translate(text),
          failsWith(EasyDictFailure.cancelled),
        );
        if (text == 'crash') {
          expect((await dict.lookup('translations')).text, text);
        }
        expect(await dict.translate('new'), 'Překlad\nnew');
        await old;
        expect((await dict.lookup('translations')).text, 'new');
      });
    }

    testWidgets('a lookup timeout stops the helper and allows a fresh call', (
      tester,
    ) async {
      final dict = client();
      final first = await tester.runAsync(
        () async => (await dict.status())!.version,
      );
      final failed = expectLater(
        dict.lookup('silent'),
        failsWith(EasyDictFailure.failed),
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.runAsync(() async {
        expect((await dict.status())!.version, isNot(first));
        expect(Directory('/proc/$first').existsSync(), isFalse);
      });
      await failed;
    });

    test('retries once after a helper dies', () async {
      final dict = client();
      expect((await dict.lookup('retry')).text, 'retry');
      await expectLater(dict.lookup('die'), failsWith(EasyDictFailure.failed));
      expect((await dict.status())?.translation, {'en-cs': true});
    });

    test(
      'keeps a busy helper alive, closes an idle one and stops on dispose',
      () async {
        final dict = client(idle: const Duration(milliseconds: 80));
        final first = (await dict.status())!.version;
        final cancelled = expectLater(
          dict.translate('wait'),
          failsWith(EasyDictFailure.cancelled),
        );
        await Future<void>.delayed(const Duration(milliseconds: 240));
        expect((await dict.status())?.version, first);
        dict.cancelTranslation();
        await cancelled;
        await Future<void>.delayed(const Duration(milliseconds: 240));
        expect(Directory('/proc/$first').existsSync(), isFalse);
        final second = (await dict.status())!.version;
        expect(second, isNot(first));
        dict.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(Directory('/proc/$second').existsSync(), isFalse);
      },
    );

    test('missing executable', () async {
      final dict = EasyDictClient.linux(executable: 'easyreader-no-such-api');
      addTearDown(dict.dispose);
      expect(await dict.status(), isNull);
      await expectLater(
        dict.lookup('test'),
        failsWith(EasyDictFailure.notInstalled),
      );
    });

    test('closing a book stops the helper and allows a fresh lookup', () async {
      final dict = client();
      await dict.setReading(true);
      final process = (await dict.status())!.version;
      final cancelled = expectLater(
        dict.translate('wait'),
        failsWith(EasyDictFailure.cancelled),
      );
      await dict.setReading(false);
      await cancelled;
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(Directory('/proc/$process').existsSync(), isFalse);
      await dict.setReading(true);
      expect((await dict.lookup('go')).text, 'go');
    });
  }, skip: !Platform.isLinux);

  testWidgets('Android allows 5 seconds for lookups and 60 for translations', (
    tester,
  ) async {
    const channel = MethodChannel('easyreader/easydict');
    final messenger = tester.binding.defaultBinaryMessenger;
    final reply = Completer<String>();
    messenger.setMockMethodCallHandler(channel, (_) => reply.future);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final dict = EasyDictClient.android();
    addTearDown(dict.dispose);
    final failures = <String>[];
    Future<void> check(String name, Future<Object?> call) async {
      await expectLater(call, failsWith(EasyDictFailure.failed));
      failures.add(name);
    }

    try {
      final requests = [
        check('lookup', dict.lookup('word')),
        check('status', dict.status()),
        check('translate', dict.translate('some text')),
      ];
      await tester.pump(const Duration(seconds: 4));
      expect(failures, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      expect(failures, unorderedEquals(['lookup', 'status']));
      await tester.pump(const Duration(seconds: 54));
      expect(failures, hasLength(2));
      await tester.pump(const Duration(seconds: 1));
      expect(failures.last, 'translate');
      await Future.wait(requests);
    } finally {
      reply.complete('{}');
      await tester.pump();
    }
  });

  test('Android calls the provider with JSON and opens both screens', () async {
    const channel = MethodChannel('easyreader/easydict');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'lookup' => '{"text":"go","from":"en","to":"cs","groups":[]}',
        'status' => throw PlatformException(code: 'not_installed'),
        'translate' => throw PlatformException(code: 'too_long'),
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final dict = EasyDictClient.android();
    await dict.setReading(true);
    expect(await dict.status(), isNull);
    expect((await dict.lookup('go', from: 'en')).groups, isEmpty);
    expect(
      jsonDecode(calls.last.arguments as String),
      containsPair('from', 'en'),
    );
    await expectLater(dict.translate('go'), failsWith(EasyDictFailure.tooLong));
    await dict.openWord('go');
    await dict.openTranslator('let’s go');
    dict.dispose();
    expect(calls.map((call) => call.method), [
      'reading',
      'status',
      'lookup',
      'translate',
      'openWord',
      'openTranslator',
      'reading',
    ]);
    expect(calls.first.arguments, true);
    expect(calls.last.arguments, false);
  });
}
