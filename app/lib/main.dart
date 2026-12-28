import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/json_file.dart';
import 'core/settings.dart';
import 'library/book_store.dart';
import 'platform/host.dart';
import 'settings/fonts.dart';
import 'translate/client.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(systemBars);
  const host = Host();
  final folders = await host.folders();
  final settings = Settings(JsonFile('${folders.data}/settings.json'));
  final store = BookStore(JsonFile('${folders.data}/progress.json'));
  final fonts = Fonts(host);
  if (!await fonts.load(settings.fontFamily)) {
    settings.fontFallback = bundledFonts.first;
  }
  final last = store.last?.path;
  final initial =
      await host.initialBook() ??
      (last != null && await File(last).exists() ? last : null);
  runApp(
    EasyReaderApp(
      host: host,
      folders: folders,
      settings: settings,
      fonts: fonts,
      store: store,
      easyDict: createEasyDict(),
      initialBook: initial,
    ),
  );
}
