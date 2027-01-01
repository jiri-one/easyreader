import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_cs.dart';
import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('cs'),
    Locale('en'),
  ];

  /// No description provided for @about.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get about;

  /// No description provided for @allowFileAccess.
  ///
  /// In en, this message translates to:
  /// **'Allow access to files'**
  String get allowFileAccess;

  /// No description provided for @appLanguage.
  ///
  /// In en, this message translates to:
  /// **'App language'**
  String get appLanguage;

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'EasyReader'**
  String get appTitle;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @bookBroken.
  ///
  /// In en, this message translates to:
  /// **'This book cannot be opened.'**
  String get bookBroken;

  /// No description provided for @bookMissing.
  ///
  /// In en, this message translates to:
  /// **'This book is no longer here.'**
  String get bookMissing;

  /// No description provided for @bookProtected.
  ///
  /// In en, this message translates to:
  /// **'This book is protected against copying (DRM) and cannot be opened.'**
  String get bookProtected;

  /// No description provided for @books.
  ///
  /// In en, this message translates to:
  /// **'Books'**
  String get books;

  /// No description provided for @booksFolder.
  ///
  /// In en, this message translates to:
  /// **'Folder with books'**
  String get booksFolder;

  /// No description provided for @chapter.
  ///
  /// In en, this message translates to:
  /// **'Chapter'**
  String get chapter;

  /// No description provided for @chooseFolder.
  ///
  /// In en, this message translates to:
  /// **'Use this folder'**
  String get chooseFolder;

  /// No description provided for @clock.
  ///
  /// In en, this message translates to:
  /// **'Clock'**
  String get clock;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @contents.
  ///
  /// In en, this message translates to:
  /// **'Contents'**
  String get contents;

  /// No description provided for @czechLanguage.
  ///
  /// In en, this message translates to:
  /// **'Čeština'**
  String get czechLanguage;

  /// No description provided for @easyDictMissing.
  ///
  /// In en, this message translates to:
  /// **'Translations need the EasyDict app, which is not installed.'**
  String get easyDictMissing;

  /// No description provided for @easyDictOld.
  ///
  /// In en, this message translates to:
  /// **'EasyDict is installed. Update it to enable translation in EasyReader.'**
  String get easyDictOld;

  /// No description provided for @emptyFolder.
  ///
  /// In en, this message translates to:
  /// **'There are no EPUB books in this folder.'**
  String get emptyFolder;

  /// No description provided for @englishLanguage.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get englishLanguage;

  /// No description provided for @fileAccessNeeded.
  ///
  /// In en, this message translates to:
  /// **'EasyReader needs access to files to show your books.'**
  String get fileAccessNeeded;

  /// No description provided for @finished.
  ///
  /// In en, this message translates to:
  /// **'finished'**
  String get finished;

  /// No description provided for @folderMissing.
  ///
  /// In en, this message translates to:
  /// **'This folder no longer exists.'**
  String get folderMissing;

  /// No description provided for @folderUnreadable.
  ///
  /// In en, this message translates to:
  /// **'This folder cannot be read.'**
  String get folderUnreadable;

  /// No description provided for @font.
  ///
  /// In en, this message translates to:
  /// **'Font'**
  String get font;

  /// No description provided for @fontSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get fontSize;

  /// No description provided for @fontUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This font cannot be loaded.'**
  String get fontUnavailable;

  /// No description provided for @fontWeight.
  ///
  /// In en, this message translates to:
  /// **'Weight'**
  String get fontWeight;

  /// No description provided for @getTranslator.
  ///
  /// In en, this message translates to:
  /// **'Download in EasyDict'**
  String get getTranslator;

  /// No description provided for @hint.
  ///
  /// In en, this message translates to:
  /// **'Tap the right half to turn the page, the left half to go back.\n\nHold a word to translate it. Keep holding and drag to translate more text.\n\nTap the top edge for books, contents and settings.'**
  String get hint;

  /// No description provided for @hyphenate.
  ///
  /// In en, this message translates to:
  /// **'Hyphenate words'**
  String get hyphenate;

  /// No description provided for @hyphenation.
  ///
  /// In en, this message translates to:
  /// **'Hyphenation patterns'**
  String get hyphenation;

  /// No description provided for @italic.
  ///
  /// In en, this message translates to:
  /// **'Italic'**
  String get italic;

  /// No description provided for @justify.
  ///
  /// In en, this message translates to:
  /// **'Justify text'**
  String get justify;

  /// No description provided for @licenses.
  ///
  /// In en, this message translates to:
  /// **'Licences'**
  String get licenses;

  /// No description provided for @lineSpacing.
  ///
  /// In en, this message translates to:
  /// **'Line spacing'**
  String get lineSpacing;

  /// No description provided for @loading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get loading;

  /// No description provided for @machineTranslation.
  ///
  /// In en, this message translates to:
  /// **'Machine translation'**
  String get machineTranslation;

  /// No description provided for @margins.
  ///
  /// In en, this message translates to:
  /// **'Margins'**
  String get margins;

  /// No description provided for @maximizeWindow.
  ///
  /// In en, this message translates to:
  /// **'Maximise or restore the window'**
  String get maximizeWindow;

  /// No description provided for @minimizeWindow.
  ///
  /// In en, this message translates to:
  /// **'Minimise the window'**
  String get minimizeWindow;

  /// No description provided for @modelMissing.
  ///
  /// In en, this message translates to:
  /// **'Model missing'**
  String get modelMissing;

  /// No description provided for @modelReady.
  ///
  /// In en, this message translates to:
  /// **'Model installed'**
  String get modelReady;

  /// No description provided for @nextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get nextPage;

  /// No description provided for @noContents.
  ///
  /// In en, this message translates to:
  /// **'This book has no table of contents.'**
  String get noContents;

  /// No description provided for @noSubfolders.
  ///
  /// In en, this message translates to:
  /// **'There are no subfolders here.'**
  String get noSubfolders;

  /// No description provided for @note.
  ///
  /// In en, this message translates to:
  /// **'Note {mark}'**
  String note(String mark);

  /// No description provided for @notFound.
  ///
  /// In en, this message translates to:
  /// **'The dictionary has nothing for this word.'**
  String get notFound;

  /// No description provided for @nothingRead.
  ///
  /// In en, this message translates to:
  /// **'No book is in progress.'**
  String get nothingRead;

  /// No description provided for @openEasyDict.
  ///
  /// In en, this message translates to:
  /// **'Open in EasyDict'**
  String get openEasyDict;

  /// No description provided for @pages.
  ///
  /// In en, this message translates to:
  /// **'Pages'**
  String get pages;

  /// No description provided for @parentFolder.
  ///
  /// In en, this message translates to:
  /// **'Parent folder'**
  String get parentFolder;

  /// No description provided for @percent.
  ///
  /// In en, this message translates to:
  /// **'Percent'**
  String get percent;

  /// No description provided for @previousPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get previousPage;

  /// No description provided for @reading.
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get reading;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get retry;

  /// No description provided for @sample.
  ///
  /// In en, this message translates to:
  /// **'The evening train was late again. She closed the book, looked out of the window and wondered how far the road could lead.'**
  String get sample;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @sleepCover.
  ///
  /// In en, this message translates to:
  /// **'Cover while asleep'**
  String get sleepCover;

  /// No description provided for @sleepCoverDenied.
  ///
  /// In en, this message translates to:
  /// **'Cover: allow in Shizuku'**
  String get sleepCoverDenied;

  /// No description provided for @sleepCoverStopped.
  ///
  /// In en, this message translates to:
  /// **'Cover: start Shizuku'**
  String get sleepCoverStopped;

  /// No description provided for @statusLine.
  ///
  /// In en, this message translates to:
  /// **'Bottom line'**
  String get statusLine;

  /// No description provided for @statusOnTap.
  ///
  /// In en, this message translates to:
  /// **'Bottom line only on tap'**
  String get statusOnTap;

  /// No description provided for @systemLanguage.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get systemLanguage;

  /// No description provided for @today.
  ///
  /// In en, this message translates to:
  /// **'today'**
  String get today;

  /// No description provided for @translating.
  ///
  /// In en, this message translates to:
  /// **'Translating…'**
  String get translating;

  /// No description provided for @translationFailed.
  ///
  /// In en, this message translates to:
  /// **'The translation failed.'**
  String get translationFailed;

  /// No description provided for @translator.
  ///
  /// In en, this message translates to:
  /// **'Text translation'**
  String get translator;

  /// No description provided for @translatorMissing.
  ///
  /// In en, this message translates to:
  /// **'The text translator is not downloaded yet.'**
  String get translatorMissing;

  /// No description provided for @weightBold.
  ///
  /// In en, this message translates to:
  /// **'Bold'**
  String get weightBold;

  /// No description provided for @weightMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get weightMedium;

  /// No description provided for @weightNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get weightNormal;

  /// No description provided for @weightSemiBold.
  ///
  /// In en, this message translates to:
  /// **'Semi-bold'**
  String get weightSemiBold;

  /// No description provided for @wordSpacing.
  ///
  /// In en, this message translates to:
  /// **'Word spacing'**
  String get wordSpacing;

  /// No description provided for @yesterday.
  ///
  /// In en, this message translates to:
  /// **'yesterday'**
  String get yesterday;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['cs', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'cs':
      return AppLocalizationsCs();
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
