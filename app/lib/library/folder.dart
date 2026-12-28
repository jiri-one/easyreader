import 'dart:io';
import 'dart:isolate';

class FolderEntry implements Comparable<FolderEntry> {
  FolderEntry(this.path, this.name, this.folder) : _order = _sortKey(name);

  final String path;
  final String name;
  final bool folder;
  final String _order;

  @override
  int compareTo(FolderEntry other) {
    if (folder != other.folder) return folder ? -1 : 1;
    final primary = _order.compareTo(other._order);
    return primary != 0
        ? primary
        : name.toLowerCase().compareTo(other.name.toLowerCase());
  }
}

// Czech sorts ch after h and uses vowel length only to break ties.
String _sortKey(String name) {
  const special = {
    'á': 'a',
    'č': 'c{',
    'ď': 'd',
    'é': 'e',
    'ě': 'e',
    'ch': 'h{',
    'í': 'i',
    'ň': 'n',
    'ó': 'o',
    'ř': 'r{',
    'š': 's{',
    'ť': 't',
    'ú': 'u',
    'ů': 'u',
    'ý': 'y',
    'ž': 'z{',
  };
  return name.toLowerCase().replaceAllMapped(_parts, (match) {
    final part = match[0]!;
    if (special[part] case final key?) return key;
    final number = part.replaceFirst(_zeroes, '');
    return '0${number.length.toString().padLeft(3, '0')}$number';
  });
}

final _parts = RegExp(r'ch|[áčďéěíňóřšťúůýž]|\d+');
final _zeroes = RegExp(r'^0+');

String bookName(String path) {
  final name = path.substring(path.lastIndexOf('/') + 1);
  return name.toLowerCase().endsWith('.epub')
      ? name.substring(0, name.length - 5)
      : name;
}

Future<List<FolderEntry>> listFolder(
  String path, {
  required bool foldersOnly,
}) => Isolate.run(() {
  final entries = <FolderEntry>[];
  for (final entity in Directory(path).listSync(followLinks: false)) {
    final name = entity.path.substring(entity.path.lastIndexOf('/') + 1);
    if (entity is Directory) {
      entries.add(FolderEntry(entity.path, name, true));
    } else if (!foldersOnly &&
        entity is File &&
        name.toLowerCase().endsWith('.epub') &&
        name.length > 5) {
      entries.add(FolderEntry(entity.path, bookName(name), false));
    }
  }
  return entries..sort();
});
