import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'core/settings.dart';
import 'epub/epub.dart';
import 'epub/model.dart';
import 'l10n/app_localizations.dart';
import 'library/book_store.dart';
import 'library/folder_page.dart';
import 'library/reading_page.dart';
import 'platform/host.dart';
import 'reader/contents_page.dart';
import 'reader/reader_controller.dart';
import 'reader/reader_page.dart';
import 'settings/fonts.dart';
import 'settings/settings_page.dart';
import 'translate/client.dart';
import 'translate/easydict.dart';
import 'ui/theme.dart';

class EasyReaderApp extends StatefulWidget {
  const EasyReaderApp({
    super.key,
    required this.host,
    required this.folders,
    required this.settings,
    required this.store,
    required this.fonts,
    required this.easyDict,
    this.initialBook,
  });

  final Host host;
  final HostFolders folders;
  final Settings settings;
  final BookStore store;
  final Fonts fonts;
  final EasyDict easyDict;
  final String? initialBook;

  @override
  State<EasyReaderApp> createState() => _EasyReaderAppState();
}

class _EasyReaderAppState extends State<EasyReaderApp> {
  final _key = GlobalKey<NavigatorState>();
  final _theme = einkTheme();
  late String? _language = widget.settings.appLanguage;
  NavigatorState get _navigator => _key.currentState!;
  ReaderController? _initial;
  late bool _sleepCover = widget.settings.sleepCover;
  ReaderController? _opened;

  String get _root =>
      Platform.isAndroid ? Directory(widget.folders.books).parent.path : '/';

  @override
  void initState() {
    super.initState();
    widget.settings.addListener(_settingsChanged);
    if (widget.initialBook case final path?) _initial = _controller(path);
    widget.host.onOpenBook((path) {
      if (mounted) _switchBook(path);
    });
  }

  Future<void> _switchBook(String? path) async {
    _navigator.popUntil((route) => route.isFirst);
    if (_initial != null) {
      _replaceInitial(_controller(path));
    } else {
      await _openBook(path);
    }
  }

  void _settingsChanged() {
    final next = widget.settings.appLanguage;
    if (next != _language) setState(() => _language = next);
    if (_sleepCover != widget.settings.sleepCover) {
      _sleepCover = !_sleepCover;
      _sleepCover ? _setCover() : unawaited(widget.host.clearSleepCover());
    }
  }

  void _setCover() {
    if (_opened?.book case final EpubBook book when _sleepCover) {
      unawaited(
        widget.host.setSleepCover(
          _opened!.path,
          book.cover,
          [book.title, ?book.author].join('\n\n'),
        ),
      );
    }
  }

  ReaderController _controller(String? path) => ReaderController(
    path: path ?? '',
    openBook: path == null
        ? (_) => throw const EpubException('Cannot read book')
        : EpubBook.open,
    settings: widget.settings,
    store: widget.store,
    dataDirectory: widget.folders.data,
  );

  void _replaceInitial(ReaderController? next) {
    final old = _initial;
    setState(() => _initial = next);
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  Future<void> _openBook(String? path) async {
    final controller = _controller(path);
    final route = instantRoute<void>(
      (_) => _reader(controller, () => _navigator.pop()),
    );
    await _navigator.push<void>(route);
    await route.completed;
    controller.dispose();
    if (mounted) setState(() {});
  }

  Future<void> _reading({String? current}) async {
    final path = await _navigator.push<String>(
      instantRoute((_) => ReadingPage(store: widget.store)),
    );
    if (path == null || path == current) return;
    unawaited(widget.host.dropPendingBook());
    await _switchBook(path);
  }

  Future<void> _settings() async {
    final before = widget.settings.libraryFolder;
    final sleepCover = await widget.host.sleepCoverState();
    if (!mounted) return;
    await _navigator.push<void>(
      instantRoute(
        (_) => SettingsPage(
          settings: widget.settings,
          fonts: widget.fonts,
          easyDict: widget.easyDict,
          host: widget.host,
          defaultFolder: widget.folders.books,
          root: _root,
          sleepCover: sleepCover,
        ),
      ),
    );
    if (mounted && widget.settings.libraryFolder != before) setState(() {});
  }

  Future<void> _contents(ReaderController reader) async {
    final book = reader.book;
    if (book == null) return;
    final here = reader.position;
    final entries = book.toc;
    final sections = entries.where((e) => e.target.chapter == here.chapter);
    final anchors = here.offset != 0 && sections.skip(1).isNotEmpty
        ? book.chapter(here.chapter).anchors
        : const <String, int>{};
    final target = await _navigator.push<LinkTarget>(
      instantRoute(
        (_) => ListenableBuilder(
          listenable: reader,
          builder: (_, _) => ContentsPage(
            entries: entries,
            position: here,
            anchors: anchors,
            pageOf: reader.pageOf,
          ),
        ),
      ),
    );
    if (target != null) await reader.jump(target);
  }

  Widget _reader(ReaderController controller, VoidCallback back) => ReaderPage(
    controller: controller,
    onBooks: back,
    onReading: () => _reading(current: controller.path),
    onContents: _contents,
    onSettings: _settings,
    onOpened: () {
      _opened = controller;
      _setCover();
    },
    host: widget.host,
    easyDict: widget.easyDict,
  );

  @override
  void dispose() {
    widget.settings.removeListener(_settingsChanged);
    _initial?.dispose();
    widget.easyDict.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
    locale: _language == null ? null : Locale(_language!),
    builder: (context, navigator) {
      if (widget.easyDict case final EasyDictClient client) {
        client.locale = Localizations.localeOf(context).languageCode;
      }
      return navigator!;
    },
    navigatorKey: _key,
    debugShowCheckedModeBanner: false,
    theme: _theme,
    themeAnimationDuration: Duration.zero,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: _initial != null
        ? _reader(_initial!, () => _replaceInitial(null))
        : FolderPage(
            initialFolder:
                widget.settings.libraryFolder ?? widget.folders.books,
            root: _root,
            host: widget.host,
            store: widget.store,
            onOpenBook: (path) {
              unawaited(widget.host.dropPendingBook());
              return _openBook(path);
            },
            onReading: _reading,
            onSettings: _settings,
          ),
  );
}
