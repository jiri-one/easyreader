import 'dart:async';

import 'package:flutter/foundation.dart';

import '../platform/host.dart';
import 'easydict.dart';

class Translation extends ChangeNotifier {
  Translation(
    this.client,
    this.source, {
    required this.single,
    String? from,
    this.host = const Host(),
  }) {
    unawaited(_translate(from));
  }

  final EasyDict client;
  final Host host;
  final String source;
  final bool single;
  Lookup? lookup;
  final paragraphs = <String>[];
  EasyDictFailure? failure;
  bool outdated = false;
  bool busy = true;
  bool machine = false;
  bool _closed = false;

  Future<void> _translate(String? from) async {
    try {
      if (single) {
        from ??= 'en';
        final answer = await client.lookup(source, from: from);
        if (_closed) return;
        if (answer.groups.any((g) => g.entries.isNotEmpty)) {
          lookup = answer;
          return;
        }
      }
      machine = true;
      if (single) notifyListeners();
      for (final part in source.split('\n')) {
        final paragraph = part.trim();
        if (paragraph.isEmpty) continue;
        if (paragraphs.isNotEmpty) notifyListeners();
        final translated = await client.translate(paragraph, from: from);
        if (_closed) return;
        paragraphs.add(translated);
      }
    } on EasyDictException catch (error) {
      failure = error.failure;
      if (!_closed && error.failure == EasyDictFailure.notInstalled) {
        try {
          outdated = await host.easyDictInstalled();
        } on Exception {
          outdated = false;
        }
      }
    } catch (_) {
      failure = EasyDictFailure.failed;
    } finally {
      busy = false;
      if (!_closed) notifyListeners();
    }
  }

  Future<void> open() async {
    try {
      if (machine) {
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
