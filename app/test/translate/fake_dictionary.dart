import 'dart:async';

import 'package:easyreader/translate/easydict.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeDictionary extends Fake implements EasyDict {
  final lookups = <(String, String?)>[];
  final translations = <(String, String?)>[];
  final openedWords = <String>[];
  final openedTranslators = <String>[];
  int cancelled = 0;
  Completer<Lookup>? pending;
  Future<String> Function(String)? onTranslate;
  Lookup answer = const Lookup(
    text: 'whispered',
    from: 'en',
    to: 'cs',
    baseForms: ['whisper'],
    groups: [
      LookupGroup('whisper', [
        LookupEntry('pošeptat'),
        LookupEntry('šepot', labels: ['noun']),
        LookupEntry('šeptat', labels: ['verb']),
        LookupEntry('šuškat', labels: ['verb']),
        LookupEntry('zašeptat', labels: ['verb']),
      ]),
    ],
  );
  EasyDictFailure? failure;

  @override
  Future<void> setReading(bool reading) async {}

  @override
  Future<Lookup> lookup(String text, {String? from}) async {
    lookups.add((text, from));
    if (failure case final failure?) throw EasyDictException(failure);
    return pending?.future ?? answer;
  }

  @override
  Future<String> translate(String text, {String? from}) async {
    translations.add((text, from));
    if (failure case final failure?) throw EasyDictException(failure);
    return onTranslate?.call(text) ?? 'Překlad $text';
  }

  @override
  void cancelTranslation() => cancelled++;

  @override
  Future<void> openWord(String word) async => openedWords.add(word);

  @override
  Future<void> openTranslator(String text) async => openedTranslators.add(text);

  @override
  void dispose() {}
}
