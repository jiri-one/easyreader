import 'encoding.dart';
import 'entities.dart';
import 'markup.dart';
import 'model.dart';
import 'navigation.dart';
import 'zip.dart';

String _label(String text) =>
    text.replaceAll('\u00ad', '').trim().replaceAll(whitespace, ' ');

typedef _Item = ({String? path, String? type, String? fallback});

const _markupTypes = {'application/xhtml+xml', 'text/html', 'image/svg+xml'};
final _markupPath = RegExp(r'\.(?:x?html?|xht|svg)$', caseSensitive: false);
final _html = RegExp(r'<(?:\w+:)?(?:html|svg)\b', caseSensitive: false);
final _tag = RegExp(r'^\s*<');

class EpubPackage {
  EpubPackage(this.zip) {
    final encrypted = zip.find('META-INF/encryption.xml');
    if (encrypted != null) _checkEncryption(document(encrypted));
    final container = zip.find('META-INF/container.xml');
    if (container == null) throw const EpubException('Missing EPUB container');
    String? opf;
    String? fallback;
    scanMarkup(
      document(container),
      open: (name, attrs) {
        if (name != 'rootfile') return;
        final path = attrs['full-path'];
        if (path == null) return;
        final candidate = zip.resolve('', path);
        if (attrs['media-type'] == 'application/oebps-package+xml' ||
            path.toLowerCase().endsWith('.opf')) {
          opf ??= candidate;
        } else {
          fallback ??= candidate;
        }
      },
    );
    final package = opf ?? fallback;
    if (package == null) throw const EpubException('Missing EPUB package');
    _readPackage(package);
  }

  final EpubArchive zip;
  final paths = <String>[];
  final _indices = <String, int>{};
  final _fallbacks = <String, String>{};
  String? title;
  String? author;
  String? language;
  String? cover;
  String? _nav;
  String? _ncx;

  String document(String path) => decodeDocument(zip.read(path));

  void _checkEncryption(String xml) {
    var container = false;
    var entries = 0;
    var methods = 0;
    const protected = EpubException('Encrypted EPUB', drm: true);
    scanMarkup(
      xml,
      open: (tag, attrs) {
        if (tag == 'encryption') container = true;
        if (tag == 'encrypteddata') entries++;
        if (tag == 'encryptionmethod') {
          final algorithm = attrs['algorithm'];
          if (algorithm != 'http://www.idpf.org/2008/embedding' &&
              algorithm != 'http://ns.adobe.com/pdf/enc#RC') {
            throw protected;
          }
          methods++;
        }
      },
    );
    if (methods < entries) throw protected;
    if (!container) throw const EpubException('Invalid encryption metadata');
  }

  void _readPackage(String opf) {
    final manifest = <String, _Item>{};
    final spine = <(String, bool)>[];
    final authors = <String>[];
    String? tocId;
    String? coverId;
    String? field;
    final value = StringBuffer();
    scanMarkup(
      document(opf),
      open: (tag, attrs) {
        switch (tag) {
          case 'title' || 'creator' || 'language':
            field = tag;
            value.clear();
          case 'item':
            final id = attrs['id'];
            final href = attrs['href'];
            if (id == null || href == null) return;
            final path = zip.resolve(opf, href);
            final type = attrs['media-type']
                ?.split(';')
                .first
                .trim()
                .toLowerCase();
            manifest[id] = (
              path: path,
              type: type,
              fallback: attrs['fallback'],
            );
            if (path == null) return;
            final properties =
                attrs['properties']?.split(whitespace) ?? const [];
            if (properties.contains('nav')) _nav = path;
            if (properties.contains('cover-image')) cover = path;
            if (type == 'application/x-dtbncx+xml' ||
                path.toLowerCase().endsWith('.ncx')) {
              _ncx ??= path;
            }
          case 'meta' when attrs['name']?.toLowerCase() == 'cover':
            coverId = attrs['content'];
          case 'spine':
            tocId = attrs['toc'];
          case 'itemref':
            final ref = attrs['idref'];
            if (ref != null) {
              spine.add((ref, attrs['linear']?.toLowerCase() != 'no'));
            }
        }
      },
      text: (s) {
        if (field != null) value.write(s);
      },
      close: (tag) {
        if (field != tag) return;
        field = null;
        final label = _label(value.toString());
        if (label.isEmpty) return;
        switch (tag) {
          case 'title':
            title ??= label;
          case 'language':
            language ??= label.toLowerCase();
          case 'creator':
            authors.add(label);
        }
      },
    );
    if (authors.isNotEmpty) author = authors.join(', ');
    _nav ??= zip.resolve(opf, 'nav.xhtml') ?? zip.resolve(opf, 'toc.xhtml');
    _ncx = manifest[tocId]?.path ?? _ncx ?? zip.resolve(opf, 'toc.ncx');
    if (manifest[coverId] case final item?
        when item.type?.startsWith('image/') ?? false) {
      cover ??= item.path;
    }
    final linear = <String>{};
    final all = <String>[];
    for (final (ref, include) in spine) {
      final path = _chapter(manifest[ref], manifest);
      if (path == null) continue;
      all.add(path);
      if (include) linear.add(path);
    }
    if (all.isEmpty) throw const EpubException('No readable chapters');
    if (linear.isEmpty) linear.addAll(all);
    if (linear.length < all.length) {
      _includeLinked(linear, all.toSet()..removeAll(linear));
    }
    for (final path in all) {
      if (linear.contains(path)) {
        _indices[path] = paths.length;
        paths.add(path);
      }
    }
  }

  String? _chapter(_Item? item, Map<String, _Item> manifest) {
    final chain = <_Item>{};
    while (item != null && chain.add(item)) {
      item = manifest[item.fallback];
    }
    final chapter =
        chain.where(_isMarkup).firstOrNull ??
        chain.where((item) => _contains(item, _html)).firstOrNull ??
        chain.where((item) => _contains(item, _tag)).firstOrNull;
    if (chapter == null) return null;
    for (final skipped in chain.takeWhile((item) => item != chapter)) {
      if (skipped.path != null) _fallbacks[skipped.path!] = chapter.path!;
    }
    return chapter.path;
  }

  static bool _isMarkup(_Item item) =>
      item.path != null &&
      (_markupTypes.contains(item.type) || _markupPath.hasMatch(item.path!));

  bool _contains(_Item item, RegExp markup) {
    try {
      return item.path != null && markup.hasMatch(document(item.path!));
    } on Exception {
      return false;
    }
  }

  String? _chapterPath(String base, String href) {
    final path = zip.resolve(base, href);
    return _fallbacks[path] ?? path;
  }

  // Positions need stable indices before the first chapter reaches the paginator.
  void _includeLinked(Set<String> included, Set<String> remaining) {
    final queue = [?_nav, ?_ncx, ...included];
    final href = RegExp(
      r'''<!--.*?(?:-->|$)|\b(?:href|src)\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s>]+))''',
      caseSensitive: false,
      dotAll: true,
    );
    for (var i = 0; i < queue.length && remaining.isNotEmpty; i++) {
      final base = queue[i];
      String xml;
      try {
        xml = document(base);
      } on Exception {
        continue;
      }
      for (final match in href.allMatches(xml)) {
        if (xml.startsWith('<!--', match.start)) continue;
        final url = decodeEntities(match[1] ?? match[2] ?? match[3]!).trim();
        final path = _chapterPath(base, url);
        if (path != null && remaining.remove(path)) {
          included.add(path);
          queue.add(path);
          if (remaining.isEmpty) return;
        }
      }
    }
  }

  LinkTarget? target(String base, String href) {
    final index = _indices[_chapterPath(base, href)];
    if (index == null) return null;
    final hash = href.indexOf('#');
    final fragment = hash < 0 || hash == href.length - 1
        ? null
        : unescapePath(href.substring(hash + 1));
    return LinkTarget(index, fragment);
  }

  List<TocEntry> contents() {
    for (final path in [_nav, _ncx]) {
      if (path == null) continue;
      final result = <TocEntry>[];
      try {
        final xml = document(path);
        final entries = path == _nav ? readNav(xml) : readNcx(xml);
        for (final entry in entries) {
          if (entry.href == null) continue;
          final link = target(path, entry.href!.trim());
          final title = _label(entry.title.toString());
          if (link != null && title.isNotEmpty) {
            result.add(TocEntry(title, link, depth: entry.depth));
          }
        }
      } on Exception {
        continue;
      }
      if (result.isNotEmpty) return result;
    }
    return [
      for (var i = 0; i < paths.length; i++)
        TocEntry(
          unescapePath(paths[i].split('/').last)
              .replaceFirst(RegExp(r'\.[^.]*$'), ''),
          LinkTarget(i),
        ),
    ];
  }
}
