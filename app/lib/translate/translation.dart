import 'dart:async';

import 'package:flutter/foundation.dart';

import 'easydict.dart';

class Translation extends ChangeNotifier {
  Translation(
    this.client,
    this.source, {
    required this.single,
    required String from,
  }) {
    unawaited(_translate(from));
  }

  final EasyDict client;
  final String source;
  final bool single;
  Lookup? lookup;
  final paragraphs = <String>[];
  EasyDictFailure? failure;
  bool busy = true;
  bool machine = false;
  bool _closed = false;

  Future<void> _translate(String from) async {
    try {
      if (single) {
        final answer = await client.lookup(source, from: from);
        if (_closed) return;
        if (answer.groups.any((g) => g.entries.isNotEmpty)) {
          lookup = answer;
          return;
        }
      }
      machine = true;
      for (final paragraph in source.split('\n')) {
        if (paragraph.trim().isEmpty) continue;
        final translated = await client.translate(paragraph.trim(), from: from);
        if (_closed) return;
        paragraphs.add(translated);
        notifyListeners();
        if (_closed) return;
      }
    } on EasyDictException catch (error) {
      failure = error.failure;
    } catch (_) {
      failure = EasyDictFailure.failed;
    } finally {
      busy = false;
      if (!_closed) notifyListeners();
    }
  }

  Future<void> open() async {
    try {
      if (machine || !single) {
        await client.openTranslator(source);
      } else {
        await client.openWord(source);
      }
    } on EasyDictException catch (error) {
      if (!_closed) {
        failure = error.failure;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    if (busy && machine) client.cancelTranslation();
    super.dispose();
  }
}
