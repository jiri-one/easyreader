import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';
import '../core/units.dart';
import '../l10n/app_localizations.dart';
import '../layout/page.dart';
import '../layout/page_style.dart';
import '../platform/host.dart';
import '../translate/client.dart';
import '../translate/easydict.dart';
import '../translate/translation_panel.dart';
import '../ui/button.dart';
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
    required this.onContents,
    required this.onSettings,
    this.host = const Host(),
    this.easyDict,
  });

  final ReaderController controller;
  final VoidCallback onBooks;
  final Future<void> Function(ReaderController) onContents;
  final Future<void> Function() onSettings;
  final Host host;
  final EasyDict? easyDict;

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> with WidgetsBindingObserver {
  final _focus = FocusNode(skipTraversal: true);
  final _panel = GlobalKey<TranslationPanelState>();
  late final _keys = PageKeys(_turn);
  late EasyDict _dict;
  ReaderController get _reader => widget.controller;
  Settings get _settings => _reader.settings;
  Size _size = Size.zero;
  double _margin = 0;
  double _statusHeight = 0;
  ReaderSelection? _selection;
  bool _active = true;
  bool _opened = false;
  bool _menu = false;
  bool _hint = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attach();
    _immersive(true);
  }

  void _attach() {
    _dict = widget.easyDict ?? createEasyDict();
    _reader.addListener(_changed);
    _settings.addListener(_settingsChanged);
    if (_reader.page != null) _firstPage();
  }

  void _detach(ReaderPage old) {
    old.controller.removeListener(_changed);
    old.controller.settings.removeListener(_settingsChanged);
    _keys.stop();
    _clearSelection();
    if (_opened) _warm(false);
    if (old.easyDict == null) _dict.dispose();
    _opened = _menu = _hint = false;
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

  void _immersive(bool reading) {
    if (defaultTargetPlatform == TargetPlatform.android) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          reading ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        ),
      );
    }
  }

  void _warm(bool active) {
    if (_dict case final EasyDictClient client) {
      unawaited(client.setReading(active));
    }
  }

  void _apply() {
    if (!_active || _size.isEmpty) return;
    final s = _settings;
    _margin = min(millimetres(s.margin), _size.shortestSide / 3);
    _statusHeight = StatusLine.heightFor(s);
    final textSize = Size(
      _size.width - _margin * 2,
      _size.height - _margin * 2 - _statusHeight,
    );
    if (textSize.isEmpty) return;
    unawaited(
      _reader.layout(
        PageStyle(
          family: s.fontFamily,
          fontSize: points(s.fontSize),
          weight: s.fontWeight,
          italic: s.italic,
          lineHeight: s.lineHeight,
          justify: s.justify,
          hyphenate: s.hyphenate,
          size: textSize,
        ),
      ),
    );
  }

  void _settingsChanged() {
    if (_active) setState(_apply);
  }

  void _firstPage() {
    _opened = true;
    _warm(true);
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
      _warm(false);
      _opened = false;
    }
    if (_selection?.page != _reader.page) _clearSelection();
    setState(() {});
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
      _menu = _hint = false;
      _clearSelection();
    });
  }

  void _books() {
    _keys.stop();
    _reader.flush();
    widget.onBooks();
  }

  void _back() {
    if (_hint || _menu || _selection != null) {
      _dismiss();
    } else if (_reader.canGoBack && _reader.failure == null) {
      unawaited(_reader.back());
    } else {
      _books();
    }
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

  void _showMenu() {
    if (_selection != null || _hint) return;
    setState(() => _menu = true);
  }

  Future<void> _turn(int direction) async {
    if (_hint) {
      _dismiss();
      return;
    }
    if (_selection?.panel != null) {
      if (_panel.currentState?.turn(direction) != true) {
        _keys.stop();
        _dismiss();
      }
      return;
    }
    if (_selection != null) return;
    if (_menu) _dismiss();
    await _reader.turn(direction);
  }

  void _edge(bool first) {
    if (_selection?.panel != null) {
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
    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.goBack) {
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
          _menu ? _dismiss() : _showMenu();
        case LogicalKeyboardKey.keyT:
          _contents();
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
    if (_selection != null || _menu) {
      _dismiss();
    } else if (point.dy < _size.height / 10) {
      _showMenu();
    } else if (_reader.page?.linkAt(_local(point), slop: 6)
        case final target?) {
      unawaited(_reader.jump(target));
    } else {
      unawaited(_turn(point.dx < _size.width / 2 ? -1 : 1));
    }
  }

  bool _hold(Offset point) {
    final page = _reader.page;
    if (page == null || _menu || _hint) return false;
    final range = page.wordAt(_local(point));
    if (range == null || page.text(range).trim().isEmpty) return false;
    setState(() {
      _clearSelection();
      _selection = ReaderSelection(
        page,
        range,
        _dict,
        _reader.book?.language,
        widget.host,
      );
    });
    return true;
  }

  void _extend(Offset point) {
    if (_selection?.extend(_local(point)) ?? false) setState(() {});
  }

  void _scroll(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      final delta = event.scrollDelta;
      final amount = delta.dy.abs() >= delta.dx.abs() ? delta.dy : delta.dx;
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
          body: switch (_reader.failure) {
            final error? => _error(error),
            null =>
              _reader.page == null
                  ? const SizedBox.expand()
                  : _body(_reader.page!),
          },
        ),
      ),
    );
  }

  Widget _body(PageLayout page) {
    final selection = _selection;
    final panel = selection?.panel;
    final top =
        panel != null &&
        selection!.inLowerHalf(_size.height - 2 * _margin - _statusHeight);
    return Listener(
      onPointerSignal: _scroll,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ReaderGestures(
            onTap: _tap,
            onTurn: _turn,
            onMenu: _showMenu,
            onHold: _menu ? null : _hold,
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
                      child: ClipRect(
                        child: CustomPaint(
                          painter: _BookPainter(
                            page,
                            selection?.range ?? TextRange.empty,
                            _reader.imagesReady,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_statusHeight > 0)
                    StatusLine(controller: _reader, active: _active),
                ],
              ),
            ),
          ),
          if (_menu)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: ReaderMenu(
                title: _reader.book!.title,
                onBooks: _books,
                onContents: _contents,
                onSettings: () => _open(widget.onSettings),
              ),
            ),
          if (panel != null)
            Positioned(
              left: 0,
              right: 0,
              top: top ? 0 : null,
              bottom: top ? null : 0,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: _size.height * .45),
                child: TranslationPanel(
                  key: _panel,
                  translation: panel,
                  onClose: _dismiss,
                  atTop: top,
                ),
              ),
            ),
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
  const _BookPainter(this.page, this.selection, this.imagesReady);
  final PageLayout page;
  final TextRange selection;
  final bool imagesReady;

  @override
  void paint(Canvas canvas, Size size) =>
      page.paint(canvas, selection: selection);

  @override
  bool shouldRepaint(_BookPainter oldDelegate) =>
      oldDelegate.page != page ||
      oldDelegate.selection != selection ||
      oldDelegate.imagesReady != imagesReady;
}
