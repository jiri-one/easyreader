import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/reading_style.dart';
import '../core/settings.dart';
import '../core/units.dart';
import '../l10n/app_localizations.dart';
import '../layout/page.dart';
import '../platform/host.dart';
import '../translate/easydict.dart';
import '../translate/translation_panel.dart';
import '../ui/button.dart';
import '../ui/page_direction.dart';
import 'note_panel.dart';
import 'page_keys.dart';
import 'reader_controller.dart';
import 'reader_gestures.dart';
import 'reader_menu.dart';
import 'reader_selection.dart';
import 'status_line.dart';

class ReaderPage extends StatefulWidget {
  const ReaderPage({
    super.key,
    required this.controller,
    required this.onBooks,
    required this.onReading,
    required this.onContents,
    required this.onSettings,
    required this.onOpened,
    this.host = const Host(),
    required this.easyDict,
  });

  final ReaderController controller;
  final VoidCallback onBooks;
  final Future<void> Function() onReading;
  final Future<void> Function(ReaderController) onContents;
  final Future<void> Function() onSettings;
  final VoidCallback onOpened;
  final Host host;
  final EasyDict easyDict;

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

enum _Bar { menu, status }

class _ReaderPageState extends State<ReaderPage> with WidgetsBindingObserver {
  final _focus = FocusNode(skipTraversal: true);
  late final _keys = PageKeys(_turn);
  ReaderController get _reader => widget.controller;
  Settings get _settings => _reader.settings;
  Size _size = Size.zero;
  double _margin = 0;
  double _statusHeight = 0;
  ReaderSelection? _selection;
  bool _active = true;
  bool _opened = false;
  bool _hint = false;
  _Bar? _bar;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attach();
    _immersive(true);
  }

  void _attach() {
    _reader.addListener(_changed);
    _settings.addListener(_settingsChanged);
    if (_reader.page != null) _firstPage();
  }

  void _detach(ReaderPage old) {
    old.controller.removeListener(_changed);
    old.controller.settings.removeListener(_settingsChanged);
    _keys.stop();
    _clearSelection();
    if (_opened) unawaited(old.easyDict.setReading(false));
    _opened = _hint = false;
    _bar = null;
  }

  @override
  void didUpdateWidget(ReaderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != _reader ||
        oldWidget.easyDict != widget.easyDict) {
      _detach(oldWidget);
      _attach();
      _apply();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _size = MediaQuery.sizeOf(context);
    _apply();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_active) _immersive(true);
    } else {
      _keys.stop();
      _reader.flush();
    }
  }

  // Another book can open before this one is disposed.
  static _ReaderPageState? _fullScreen;

  void _immersive(bool reading) {
    if (!reading && _fullScreen != this) return;
    _fullScreen = reading ? this : null;
    if (defaultTargetPlatform == TargetPlatform.android) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          reading ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        ),
      );
    }
  }

  void _apply() {
    if (!_active || _size.isEmpty) return;
    _keys.stop();
    final s = _settings;
    _margin = min(millimetres(s.margin), _size.shortestSide / 3);
    _statusHeight = StatusLine.heightFor(s);
    final textSize = Size(
      _size.width - _margin * 2,
      _size.height - _margin * 2 - _statusHeight,
    );
    if (textSize.isEmpty) return;
    unawaited(_reader.layout(pageStyle(s, textSize)));
  }

  void _settingsChanged() {
    if (_active) setState(_apply);
  }

  void _firstPage() {
    _opened = true;
    unawaited(widget.easyDict.setReading(true));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onOpened();
    });
    if (!_settings.hintShown) {
      _hint = true;
      final settings = _settings;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && settings == _settings) settings.hintShown = true;
      });
    }
  }

  void _changed() {
    if (_reader.page != null && !_opened) _firstPage();
    if (_reader.failure != null && _opened) {
      unawaited(widget.easyDict.setReading(false));
      _opened = false;
    }
    if (_selection != null && _selection!.page != _reader.page) {
      _clearSelection();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _detach(widget);
    _focus.dispose();
    _immersive(false);
    super.dispose();
  }

  void _clearSelection() {
    _selection?.dispose();
    _selection = null;
  }

  void _dismiss() {
    _focus.requestFocus();
    setState(() {
      _hint = false;
      _bar = null;
      _clearSelection();
    });
  }

  void _books() {
    _keys.stop();
    _reader.flush();
    widget.onBooks();
  }

  void _back() {
    if (_hint || _bar != null || _selection != null) {
      _dismiss();
    } else if (_reader.jumped && _reader.failure == null) {
      _return();
    } else {
      _books();
    }
  }

  void _return() {
    _keys.stop();
    if (_bar != null) _dismiss();
    unawaited(_reader.back());
  }

  Future<void> _open(Future<void> Function() action) async {
    _keys.stop();
    _dismiss();
    _active = false;
    _immersive(false);
    try {
      await action();
    } finally {
      if (mounted) {
        _active = true;
        _immersive(true);
        _focus.requestFocus();
        setState(_apply);
      }
    }
  }

  void _contents() => _open(() => widget.onContents(_reader));

  void _show(_Bar bar) {
    if (_selection == null && !_hint) setState(() => _bar = bar);
  }

  bool get _statusHidden =>
      _settings.statusOnTap && StatusLine.wanted(_settings);

  Future<void> _turn(int direction) async {
    if (_hint) {
      _keys.stop();
      _dismiss();
      return;
    }
    if (_selection case final selection?) {
      if (selection.bounds != null &&
          selection.panel.currentState?.turn(direction) != true) {
        _keys.stop();
        _dismiss();
      }
      return;
    }
    if (_bar != null) _dismiss();
    await _reader.turn(direction);
  }

  void _edge(bool first) {
    _keys.stop();
    if (_selection?.bounds != null) {
      unawaited(_turn(first ? -0x7fffffff : 0x7fffffff));
    } else {
      _dismiss();
      if (first) {
        unawaited(_reader.home());
      } else {
        unawaited(_reader.end());
      }
    }
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (!_active) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.space && !node.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    if (_keys.handle(event)) return KeyEventResult.handled;
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _back();
    } else if (key == LogicalKeyboardKey.f11 &&
        defaultTargetPlatform == TargetPlatform.linux) {
      unawaited(widget.host.toggleFullScreen());
    } else if (_hint && key == LogicalKeyboardKey.enter) {
      _dismiss();
    } else if (_reader.page != null && !_hint) {
      switch (key) {
        case LogicalKeyboardKey.home:
          _edge(true);
        case LogicalKeyboardKey.end:
          _edge(false);
        case LogicalKeyboardKey.f10:
        case LogicalKeyboardKey.keyM:
          _bar == _Bar.menu ? _dismiss() : _show(_Bar.menu);
        case LogicalKeyboardKey.keyI when _statusHidden:
          _bar == _Bar.status ? _dismiss() : _show(_Bar.status);
        case LogicalKeyboardKey.keyT:
          _contents();
        case LogicalKeyboardKey.keyR:
          _open(widget.onReading);
        case LogicalKeyboardKey.add:
        case LogicalKeyboardKey.numpadAdd:
        case LogicalKeyboardKey.equal:
          _settings.fontSize += Settings.fontSizes.step;
        case LogicalKeyboardKey.minus:
        case LogicalKeyboardKey.numpadSubtract:
          _settings.fontSize -= Settings.fontSizes.step;
        default:
          return KeyEventResult.ignored;
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Offset _local(Offset point) => point - Offset(_margin, _margin);

  void _tap(Offset point) {
    if (_selection != null || _bar != null) {
      _dismiss();
      return;
    }
    final edge = _size.height / 10;
    final bar = point.dy < edge
        ? _Bar.menu
        : point.dy >= _size.height - edge && _statusHidden
        ? _Bar.status
        : null;
    PageLink? link(double slop, [bool Function(PageLink)? where]) => _reader
        .page
        ?.linkAt(_local(point), slop: bar == null ? slop : 0, where: where);
    // A mark is small, and a note opened by mistake costs less than a jump.
    final near = link(6) ?? link(16, (link) => _reader.note(link) != null);
    final note = near == null ? null : _reader.note(near);
    if (note != null) {
      _keys.stop();
      setState(() => _selection = NoteSelection(_reader.page!, note));
    } else if (near != null) {
      _keys.stop();
      unawaited(_reader.jump(near.target));
    } else if (bar != null) {
      _show(bar);
    } else {
      unawaited(_turn(point.dx < _size.width / 2 ? -1 : 1));
    }
  }

  bool _hold(Offset point) {
    final page = _reader.page;
    if (page == null || _bar != null || _hint) return false;
    final range = page.wordAt(_local(point), slop: 16);
    if (range == null) return false;
    setState(() {
      _clearSelection();
      _selection = WordSelection(
        page,
        range,
        widget.easyDict,
        _reader.book?.language,
        widget.host,
      );
    });
    return true;
  }

  void _extend(Offset point) {
    final selection = _selection;
    if (selection is WordSelection && selection.extend(_local(point))) {
      setState(() {});
    }
  }

  void _scroll(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      final amount = dominantDelta(event.scrollDelta);
      if (amount != 0) unawaited(_turn(amount > 0 ? 1 : -1));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _key,
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          body: ListenableBuilder(
            listenable: _reader,
            builder: (_, _) => switch (_reader.failure) {
              final error? => _error(error),
              null =>
                _reader.page == null
                    ? const SizedBox.expand()
                    : _body(_reader.page!),
            },
          ),
        ),
      ),
    );
  }

  Widget _book(PageLayout page) => ReaderGestures(
    onTap: _tap,
    onTurn: _turn,
    onMenu: () => _show(_Bar.menu),
    onHold: _bar == null ? _hold : null,
    onExtend: _extend,
    onRelease: () => setState(() => _selection?.release()),
    onCancel: _dismiss,
    child: Padding(
      padding: EdgeInsets.all(_margin),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _BookPainter(
                  page,
                  _selection?.range ?? TextRange.empty,
                  _reader.imagesReady,
                  _margin,
                ),
              ),
            ),
          ),
          if (_statusHeight > 0)
            StatusLine(controller: _reader, active: _active),
        ],
      ),
    ),
  );

  Widget _panel(ReaderSelection selection, Rect bounds) {
    final above = _margin + bounds.top;
    final below = _size.height - _margin - bounds.bottom;
    final top = above > below - _statusHeight;
    final space = max(_size.height * .3, top ? above : below);
    const line = BorderSide(width: 1.5);
    return Positioned(
      left: 0,
      right: 0,
      top: top ? 0 : null,
      bottom: top ? null : 0,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: min(_size.height * .45, space)),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white,
            border: top ? const Border(bottom: line) : const Border(top: line),
          ),
          child: switch (selection) {
            NoteSelection(:final note) => NotePanel(
              panel: selection.panel,
              note: note,
              onClose: _dismiss,
            ),
            WordSelection(:final translation) => TranslationPanel(
              panel: selection.panel,
              translation: translation!,
              onClose: _dismiss,
            ),
          },
        ),
      ),
    );
  }

  Widget _body(PageLayout page) {
    return Listener(
      onPointerSignal: _scroll,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _book(page),
          if (_bar == _Bar.menu)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: ReaderMenu(
                title: _reader.book!.title,
                onBack: _reader.canGoBack ? _return : null,
                onBooks: _books,
                onReading: () => _open(widget.onReading),
                onContents: _contents,
                onSettings: () => _open(widget.onSettings),
              ),
            ),
          if (_bar == _Bar.status)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(top: BorderSide(width: 1.5)),
                  ),
                  child: StatusLine(
                    controller: _reader,
                    active: _active,
                    size: 11,
                  ),
                ),
              ),
            ),
          if (_selection
              case ReaderSelection(:final bounds?) && final selection)
            _panel(selection, bounds),
          if (_hint) ReaderHint(close: _dismiss),
        ],
      ),
    );
  }

  Widget _error(ReaderFailure failure) {
    final s = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(switch (failure) {
              ReaderFailure.protected => s.bookProtected,
              ReaderFailure.missing => s.bookMissing,
              ReaderFailure.broken => s.bookBroken,
            }, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            EinkButton(onPressed: _books, outlined: true, child: Text(s.books)),
          ],
        ),
      ),
    );
  }
}

class _BookPainter extends CustomPainter {
  const _BookPainter(this.page, this.selection, this.imagesReady, this.margin);
  final PageLayout page;
  final TextRange selection;
  final bool imagesReady;
  final double margin;

  @override
  void paint(Canvas canvas, Size size) =>
      page.paint(canvas, selection: selection, origin: Offset(margin, margin));

  @override
  bool shouldRepaint(_BookPainter oldDelegate) =>
      oldDelegate.page != page ||
      oldDelegate.margin != margin ||
      oldDelegate.selection != selection ||
      oldDelegate.imagesReady != imagesReady;
}
