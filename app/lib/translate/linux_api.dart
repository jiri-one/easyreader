part of 'client.dart';

class _LinuxApi {
  _LinuxApi(this.executable, this.idle);

  final String executable;
  final Duration idle;
  Future<Process>? _starting;
  Process? _process;
  final _pending = <int, Completer<Map<String, dynamic>>>{};
  Timer? _timer;
  int _serial = 0;
  bool _disposed = false;

  Future<Process> _start() async {
    try {
      final process = await Process.start(executable, []);
      process.stderr.drain<void>().ignore();
      process.stdin.done.catchError((Object error) => _lost(process));
      process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            (line) => _receive(process, line),
            onError: (Object error) => _lost(process),
            onDone: () => _lost(process),
          );
      if (_disposed) {
        _close(process);
        throw const EasyDictException(EasyDictFailure.cancelled);
      }
      return _process = process;
    } on ProcessException catch (error) {
      throw EasyDictException(
        error.errorCode == 2
            ? EasyDictFailure.notInstalled
            : EasyDictFailure.failed,
        error.message,
      );
    } finally {
      _starting = null;
    }
  }

  void _receive(Process process, String line) {
    if (process != _process) return;
    try {
      final response = jsonDecode(line) as Map<String, dynamic>;
      final answer = _pending[response['id']];
      if (answer == null || answer.isCompleted) return;
      if (response['error'] case {'code': final String code}) {
        answer.completeError(
          EasyDictException(
            _failureForCode(code),
            response['error']['message'] as String?,
          ),
        );
      } else {
        answer.complete(response['result'] as Map<String, dynamic>);
      }
    } catch (_) {
      _lost(process);
    }
  }

  void _lost(Process process) {
    if (_process != process) return;
    _process = null;
    _timer?.cancel();
    for (final answer in _pending.values) {
      if (!answer.isCompleted) answer.completeError(const _Disconnected());
    }
    _pending.clear();
    _close(process);
  }

  void _close(Process process) {
    process.stdin.close().ignore();
    process.exitCode
        .timeout(
          const Duration(seconds: 1),
          onTimeout: () {
            process.kill();
            return -1;
          },
        )
        .ignore();
  }

  Future<Map<String, dynamic>> request(
    String method,
    Map<String, String> params, {
    bool Function()? cancelled,
  }) async {
    void checkActive() {
      if (_disposed || cancelled?.call() == true) {
        throw const EasyDictException(EasyDictFailure.cancelled);
      }
    }

    for (var attempt = 0; attempt < 2; attempt++) {
      checkActive();
      _timer?.cancel();
      final process = _process ?? await (_starting ??= _start());
      checkActive();
      if (process != _process) continue;
      final id = ++_serial;
      final answer = Completer<Map<String, dynamic>>();
      _pending[id] = answer;
      try {
        process.stdin.writeln(
          jsonEncode({'id': id, 'method': method, 'params': params}),
        );
      } on StateError {
        _lost(process);
      }
      try {
        return await answer.future;
      } on _Disconnected {
        if (method == 'cancel') return {};
      } finally {
        _pending.remove(id);
        if (process == _process && _pending.isEmpty) {
          _timer = Timer(idle, () => _lost(process));
        }
      }
    }
    throw const EasyDictException(EasyDictFailure.failed);
  }

  void dispose({bool force = false}) {
    _disposed = true;
    if (_process case final process?) {
      if (force) process.kill(ProcessSignal.sigkill);
      _lost(process);
    }
  }
}

class _Disconnected implements Exception {
  const _Disconnected();
}
