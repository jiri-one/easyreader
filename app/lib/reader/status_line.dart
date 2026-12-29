import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';
import '../core/units.dart';
import 'reader_controller.dart';

class StatusLine extends StatelessWidget {
  const StatusLine({
    super.key,
    required this.controller,
    required this.active,
    this.size = 8,
  });

  final ReaderController controller;
  final bool active;
  final double size;

  static bool wanted(Settings settings) =>
      settings.showClock ||
      settings.showChapter ||
      settings.bookProgress != BookProgress.none;

  static double heightFor(Settings settings) =>
      wanted(settings) && !settings.statusOnTap ? _height(8) : 0;

  static double _height(double size) => points(size) * 1.3;

  @override
  Widget build(BuildContext context) {
    final s = controller.settings;
    final prefix = controller.counted ? '' : '~';
    final chapter = controller.inChapter;
    final progress = switch (s.bookProgress) {
      BookProgress.percent => '${controller.percent}%',
      BookProgress.pages => '${controller.pageNumber}/${controller.pageCount}',
      BookProgress.none => null,
    };
    return SizedBox(
      height: _height(size),
      child: MediaQuery.withNoTextScaling(
        child: DefaultTextStyle(
          style: DefaultTextStyle.of(context).style.copyWith(
            fontSize: points(size),
            height: 1.15,
            color: Colors.black,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (s.showClock && active)
                const Align(
                  alignment: Alignment.centerLeft,
                  child: RepaintBoundary(child: _Clock()),
                ),
              if (s.showChapter)
                Text('$prefix${chapter.number}/${chapter.count}'),
              if (progress != null)
                Align(
                  alignment: Alignment.centerRight,
                  child: Text('$prefix$progress'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Clock extends StatefulWidget {
  const _Clock();
  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> with WidgetsBindingObserver {
  final _format = DateFormat('HH:mm');
  late String _time;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _time = _readClock();
  }

  String _readClock() {
    final now = DateTime.now();
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      const minute = Duration.millisecondsPerMinute;
      final remaining = minute - now.millisecondsSinceEpoch % minute;
      _timer = Timer(Duration(milliseconds: remaining), _tick);
    }
    return _format.format(now);
  }

  void _tick() {
    final time = _readClock();
    if (time != _time) setState(() => _time = time);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _timer?.cancel();
    if (state == AppLifecycleState.resumed) _tick();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(_time);
}
