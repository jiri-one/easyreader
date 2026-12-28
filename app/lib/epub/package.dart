import 'encoding.dart';
import 'entities.dart';
import 'markup.dart';
import 'model.dart';
import 'navigation.dart';
import 'zip.dart';

final _space = RegExp(r'\s+');
String _label(String text) =>
    text.replaceAll('\u00ad', '').trim().replaceAll(_space, ' ');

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
        final candidate = zip.find(resolvePath('', path));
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
  String? title;
  String? author;
  String? language;
  String? _nav;
  String? _ncx;

  String document(String path) => decodeDocument(zip.read(path));

  void _checkEncryption(String xml) {
    var entries = 0;
    var methods = 0;
    const protected = EpubException('Encrypted EPUB', drm: true);
    scanMarkup(
      xml,
      open: (tag, attrs) {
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
    if (methods == 0 || methods < entries) throw protected;
  }

  void _readPackage(String opf) {
    final manifest = <String, String>{};
    final spine = <(String, bool)>[];
    final authors = <String>[];
    String? tocId;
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
            final path = zip.find(resolvePath(opf, href.split('#').first));
            if (path == null) return;
            manifest[id] = path;
            if (attrs['properties']?.split(_space).contains('nav') ?? false) {
              _nav = path;
            }
            if (attrs['media-type'] == 'application/x-dtbncx+xml' ||
                path.toLowerCase().endsWith('.ncx')) {
              _ncx ??= path;
            }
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
    _nav ??=
        zip.find(resolvePath(opf, 'nav.xhtml')) ??
        zip.find(resolvePath(opf, 'toc.xhtml'));
    _ncx = manifest[tocId] ?? _ncx ?? zip.find(resolvePath(opf, 'toc.ncx'));
    final linear = <String>{};
    final all = <String>[];
    for (final (ref, include) in spine) {
      final path = manifest[ref];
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

  // Positions need stable indices before the first chapter reaches the paginator.
  void _includeLinked(Set<String> included, Set<String> remaining) {
    final queue = [?_nav, ?_ncx, ...included];
    final href = RegExp(
      r'''\b(?:href|src)\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s>]+))''',
      caseSensitive: false,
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
        final url = decodeEntities(match[1] ?? match[2] ?? match[3]!).trim();
        final path = zip.find(resolvePath(base, url.split('#').first));
        if (path != null && remaining.remove(path)) {
          included.add(path);
          queue.add(path);
          if (remaining.isEmpty) return;
        }
      }
    }
  }

  LinkTarget? target(String base, String href) {
    final hash = href.indexOf('#');
    final file = hash < 0 ? href : href.substring(0, hash);
    final path = file.isEmpty ? base : zip.find(resolvePath(base, file));
    final index = _indices[path];
    if (index == null) return null;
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
