abstract interface class EasyDict {
  Future<void> setReading(bool reading);

  Future<EasyDictStatus?> status();

  Future<Lookup> lookup(String text, {String? from});

  Future<String> translate(String text, {String? from});

  void cancelTranslation();

  Future<void> openWord(String word);

  Future<void> openTranslator(String text);

  void dispose();
}

class EasyDictStatus {
  const EasyDictStatus({required this.version, required this.translation});

  final String version;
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
