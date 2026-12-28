import 'dart:io';

import 'package:flutter/services.dart';

class Host {
  const Host();

  static const _channel = MethodChannel('easyreader/host');

  Future<HostFolders> folders() async {
    final folders = (await _channel.invokeMapMethod<String, String>(
      'folders',
    ))!;
    return HostFolders(data: folders['data']!, books: folders['books']!);
  }

  Future<bool> hasFileAccess() async =>
      !Platform.isAndroid ||
      await _channel.invokeMethod<bool>('hasFileAccess') == true;

  Future<void> requestFileAccess() =>
      _channel.invokeMethod('requestFileAccess');

  Future<List<String>> fontFiles() async =>
      await _channel.invokeListMethod<String>('fontFiles') ?? const [];

  Future<List<String>> fontFamilies() async =>
      await _channel.invokeListMethod<String>('fontFamilies') ?? const [];

  Future<bool> easyDictInstalled() async =>
      await _channel.invokeMethod<bool>('easyDictInstalled') ?? false;

  Future<void> toggleFullScreen() => _channel.invokeMethod('toggleFullScreen');

  Future<void> moveWindow() => _channel.invokeMethod('moveWindow');
  Future<void> minimizeWindow() => _channel.invokeMethod('minimizeWindow');
  Future<void> maximizeWindow() => _channel.invokeMethod('maximizeWindow');
  Future<void> closeWindow() => _channel.invokeMethod('closeWindow');

  /// The last book comes first. Android deletes its copies of any others.
  Future<String?> initialBook(List<String> kept) async {
    final last = kept.firstOrNull;
    return switch (await _channel.invokeMethod<Object>('initialBook', kept)) {
      {'pending': true} => null,
      String path => path,
      _ => last != null && await File(last).exists() ? last : null,
    };
  }

  Future<SleepCoverState> sleepCoverState() async => _sleepCoverState(
    Platform.isAndroid ? await _channel.invokeMethod('sleepCoverState') : null,
  );

  /// Asks the user to let the app control the display through Shizuku.
  Future<SleepCoverState> allowSleepCover() async =>
      _sleepCoverState(await _channel.invokeMethod('allowSleepCover'));

  static SleepCoverState _sleepCoverState(String? name) =>
      SleepCoverState.values.asNameMap()[name] ?? SleepCoverState.unsupported;

  /// Without an [image] the sleeping screen shows the [title].
  Future<void> setSleepCover(String book, String? image, String title) =>
      _channel.invokeMethod('setSleepCover', {
        'book': book,
        'image': image,
        'title': title,
      });

  Future<void> clearSleepCover() => _channel.invokeMethod('setSleepCover', {});

  void onOpenBook(void Function(String? path) open) =>
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'openBook') open(call.arguments as String?);
      });

  /// Forgets a book from another app that has not arrived yet.
  Future<void> dropPendingBook() async {
    if (Platform.isAndroid) await _channel.invokeMethod('dropPendingBook');
  }
}

enum SleepCoverState { unsupported, stopped, denied, ready }

class HostFolders {
  const HostFolders({required this.data, required this.books});

  final String data;
  final String books;
}
