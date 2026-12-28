/// The client of the EasyDict API, version 1. EasyDict is a separate app: a
/// content provider on Android and the program `easydict-api` on Linux.
abstract interface class EasyDict {
  /// Null when EasyDict is not installed or too old to answer.
  Future<EasyDictStatus?> status();

  /// [from] is the expected language, `en` or `cs`. EasyDict tries the other
  /// one when it finds nothing.
  Future<Lookup> lookup(String text, {String? from});

  /// Only one translation runs at a time: a new one cancels the previous.
  Future<String> translate(String text, {String? from});

  void cancelTranslation();

  Future<void> openWord(String word);

  /// Also where the user downloads the model.
  Future<void> openTranslator(String text);

  void dispose();
}

class EasyDictStatus {
  const EasyDictStatus({required this.version, required this.translation});

  final String version;

  /// Whether the model of a direction such as `en-cs` is on the device.
  final Map<String, bool> translation;
}

class Lookup {
  const Lookup({
    required this.text,
    required this.from,
    required this.to,
    this.baseForms = const [],
    this.groups = const [],
  });

  final String text;
  final String from;
  final String to;
  final List<String> baseForms;
  final List<LookupGroup> groups;
}

class LookupGroup {
  const LookupGroup(this.headword, this.entries);

  final String headword;
  final List<LookupEntry> entries;
}

class LookupEntry {
  const LookupEntry(this.text, {this.labels = const [], this.note});

  final String text;
  final List<String> labels;
  final String? note;
}

enum EasyDictFailure { notInstalled, modelMissing, cancelled, tooLong, failed }

class EasyDictException implements Exception {
  const EasyDictException(this.failure, [this.message]);

  final EasyDictFailure failure;
  final String? message;

  @override
  String toString() => 'EasyDictException: ${message ?? failure.name}';
}
