import 'package:easyreader/l10n/app_localizations.dart';
import 'package:easyreader/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

Widget testApp(Widget home, {String language = 'en'}) => MaterialApp(
  theme: einkTheme(),
  locale: Locale(language),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: home,
);
