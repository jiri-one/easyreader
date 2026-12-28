import 'package:flutter/services.dart';

/// What the app needs from Android or from the Linux desktop.
class Host {
  const Host();

  static const _channel = MethodChannel('easyreader/host');

  Future<HostFolders> folders() async {
    final folders = (await _channel.invokeMapMethod<String, String>(
      'folders',
    ))!;
    return HostFolders(data: folders['data']!, books: folders['books']!);
  }

  /// Android shows books in shared storage only with a permission.
  Future<bool> hasFileAccess() async =>
      await _channel.invokeMethod<bool>('hasFileAccess') ?? false;

  /// Opens the system page with the permission. The answer comes when the
  /// app is resumed.
  Future<void> requestFileAccess() =>
      _channel.invokeMethod('requestFileAccess');

  /// The font files of the system. Empty on Linux, where Flutter finds
  /// installed families by name, see [fontFamilies].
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

  /// The book that another app or the command line asked for. Asked once at
  /// the start; later requests come to [onOpenBook].
  Future<String?> initialBook() => _channel.invokeMethod('initialBook');

  void onOpenBook(void Function(String path) open) =>
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'openBook') open(call.arguments as String);
      });
}

class HostFolders {
  const HostFolders({required this.data, required this.books});

  /// Private files of the app: settings, progress, page counts.
  final String data;

  /// Where the browser starts until the user picks another folder.
  final String books;
}
