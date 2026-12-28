import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'easydict.dart';

part 'linux_api.dart';

EasyDict createEasyDict() =>
    Platform.isAndroid ? EasyDictClient.android() : EasyDictClient.linux();

EasyDictFailure _failureForCode(String code) => switch (code) {
  'not_installed' => EasyDictFailure.notInstalled,
  'model_missing' => EasyDictFailure.modelMissing,
  'too_long' => EasyDictFailure.tooLong,
  'cancelled' => EasyDictFailure.cancelled,
  _ => EasyDictFailure.failed,
};

class EasyDictClient implements EasyDict {
  EasyDictClient.android() : _createLinux = null;

  EasyDictClient.linux({
    String executable = 'easydict-api',
    Duration idle = const Duration(minutes: 3),
  }) : _createLinux = (() => _LinuxApi(executable, idle));

  static const _channel = MethodChannel('easyreader/easydict');
  final _LinuxApi Function()? _createLinux;
  _LinuxApi? _linux;
  String locale = 'en';
  int _serial = 0;
  String? _current;
  bool _disposed = false;

  @override
  Future<void> setReading(bool reading) async {
    if (_disposed) return;
    if (!reading) {
      cancelTranslation();
      _linux?.dispose();
      _linux = null;
    }
    if (_createLinux != null) return;
    try {
      await _channel.invokeMethod<void>('reading', reading);
    } on PlatformException {
      // A lookup can still acquire the provider on demand.
    } on MissingPluginException {
      return;
    }
  }

  Future<T> _call<T>(
    String method,
    Map<String, String> params,
    T Function(Map<String, dynamic>) decode,
  ) async {
    if (_disposed) throw const EasyDictException(EasyDictFailure.cancelled);
    final timeout = Duration(seconds: method == 'translate' ? 60 : 5);
    try {
      if (_createLinux != null) {
        final api = _linux ??= _createLinux();
        final response = api.request(
          method,
          params,
          cancelled: method == 'translate'
              ? () => _current != params['request']
              : null,
        );
        final result = await response.timeout(
          timeout,
          onTimeout: () {
            if (_linux == api) _linux = null;
            api.dispose(force: true);
            throw const EasyDictException(EasyDictFailure.failed);
          },
        );
        return decode(result);
      }
      final result = await _channel
          .invokeMethod<String>(method, jsonEncode(params))
          .timeout(timeout);
      return decode(jsonDecode(result!) as Map<String, dynamic>);
    } on EasyDictException {
      rethrow;
    } on PlatformException catch (error) {
      throw EasyDictException(_failureForCode(error.code), error.message);
    } on MissingPluginException {
      throw const EasyDictException(EasyDictFailure.notInstalled);
    } catch (error) {
      throw EasyDictException(EasyDictFailure.failed, error.toString());
    }
  }

  @override
  Future<EasyDictStatus?> status() async {
    try {
      return await _call('status', {}, (data) {
        if (data['api'] != 1) return null;
        return EasyDictStatus(
          version: data['version'] as String,
          translation: Map<String, bool>.from(data['translation'] as Map),
        );
      });
    } on EasyDictException catch (error) {
      if (error.failure == EasyDictFailure.notInstalled) return null;
      rethrow;
    }
  }

  @override
  Future<Lookup> lookup(String text, {String? from}) => _call(
    'lookup',
    {'text': text, 'from': ?from, 'locale': locale},
    (data) => Lookup(
      text: data['text'] as String,
      from: data['from'] as String,
      to: data['to'] as String,
      baseForms: List<String>.from(data['baseForms'] as List? ?? const []),
      groups: [
        for (final group in data['groups'] as List)
          LookupGroup(group['headword'] as String, [
            for (final entry in group['entries'] as List)
              LookupEntry(
                entry['text'] as String,
                labels: List<String>.from(entry['labels'] as List? ?? const []),
                note: entry['note'] as String?,
              ),
          ]),
      ],
    ),
  );

  @override
  Future<String> translate(String text, {String? from}) async {
    cancelTranslation();
    final request = (++_serial).toString();
    _current = request;
    try {
      final result = await _call('translate', {
        'text': text,
        'from': ?from,
        'request': request,
      }, (data) => data['text'] as String);
      if (_current != request) {
        throw const EasyDictException(EasyDictFailure.cancelled);
      }
      return result;
    } finally {
      if (_current == request) _current = null;
    }
  }

  @override
  void cancelTranslation() {
    final request = _current;
    if (request == null) return;
    _current = null;
    _call<void>('cancel', {'request': request}, (_) {}).ignore();
  }

  Future<void> _open(String text, {required bool translator}) async {
    try {
      if (_createLinux == null) {
        await _channel.invokeMethod<void>(
          translator ? 'openTranslator' : 'openWord',
          text,
        );
      } else {
        await Process.start('easydict', [
          if (translator) '--translate',
          text,
        ], mode: ProcessStartMode.detached);
      }
    } on PlatformException catch (error) {
      throw EasyDictException(_failureForCode(error.code), error.message);
    } on MissingPluginException {
      throw const EasyDictException(EasyDictFailure.notInstalled);
    } on ProcessException {
      throw const EasyDictException(EasyDictFailure.notInstalled);
    }
  }

  @override
  Future<void> openTranslator(String text) => _open(text, translator: true);

  @override
  Future<void> openWord(String word) => _open(word, translator: false);

  @override
  void dispose() {
    if (_disposed) return;
    unawaited(setReading(false));
    _disposed = true;
  }
}
