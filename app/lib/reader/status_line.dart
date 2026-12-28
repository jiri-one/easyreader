import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';
import '../core/units.dart';
import 'reader_controller.dart';

class StatusLine extends StatelessWidget {
  const StatusLine({super.key, required this.controller, required this.active});

  final ReaderController controller;
  final bool active;

  static double heightFor(Settings settings) =>
      settings.showClock || settings.showPages || settings.showPercent
      ? points(8) * 1.3
      : 0;

  @override
  Widget build(BuildContext context) {
    final s = controller.settings;
    final prefix = controller.counted ? '' : '~';
    return SizedBox(
      height: heightFor(s),
      child: MediaQuery.withNoTextScaling(
        child: DefaultTextStyle(
          style: DefaultTextStyle.of(context).style
              .copyWith(fontSize: points(8), height: 1.15, color: Colors.black),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (s.showClock && active)
                const Align(
                  alignment: Alignment.centerLeft,
                  child: RepaintBoundary(child: _Clock()),
                ),
              if (s.showPages)
                Text('$prefix${controller.pageNumber}/${controller.pageCount}'),
              if (s.showPercent)
                Align(
                  alignment: Alignment.centerRight,
                  child: Text('$prefix${controller.percent}%'),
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
