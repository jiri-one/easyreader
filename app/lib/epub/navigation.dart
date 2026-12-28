import 'markup.dart';

class NavigationItem {
  NavigationItem(this.depth, [this.href]);

  final int depth;
  String? href;
  final title = StringBuffer();
}

List<NavigationItem> readNav(String source) {
  final toc = <NavigationItem>[];
  final unmarked = <NavigationItem>[];
  List<NavigationItem>? section;
  NavigationItem? current;
  var depth = 0;
  scanMarkup(
    source,
    html: true,
    open: (tag, attrs) {
      if (tag == 'nav') {
        final type = (attrs['epub:type'] ?? attrs['type'] ?? '').trim();
        final role = attrs['role'];
        if (type.split(whitespace).contains('toc') ||
            role == 'doc-toc' ||
            attrs['id'] == 'toc') {
          section = toc;
        } else if (type.isEmpty && role == null && unmarked.isEmpty) {
          section = unmarked;
        }
      } else if (section != null) {
        if (tag == 'ol' || tag == 'ul') depth++;
        if (tag == 'a' && attrs['href'] != null) {
          current = NavigationItem(depth > 0 ? depth - 1 : 0, attrs['href']);
          section!.add(current!);
        }
        if (tag == 'img') current?.title.write(attrs['alt'] ?? '');
        if (tag == 'br') current?.title.write(' ');
      }
    },
    text: (s) => current?.title.write(s),
    close: (tag) {
      if (tag == 'a') current = null;
      if (section != null && (tag == 'ol' || tag == 'ul')) depth--;
      if (tag == 'nav') section = null;
    },
  );
  return toc.isEmpty ? unmarked : toc;
}

List<NavigationItem> readNcx(String source) {
  final items = <NavigationItem>[];
  final stack = <NavigationItem>[];
  var label = false;
  scanMarkup(
    source,
    open: (tag, attrs) {
      if (tag == 'navpoint') {
        final item = NavigationItem(stack.length);
        items.add(item);
        stack.add(item);
      } else if (stack.isNotEmpty) {
        if (tag == 'navlabel') label = true;
        if (tag == 'content') stack.last.href = attrs['src'];
      }
    },
    text: (s) {
      if (label && stack.isNotEmpty) stack.last.title.write(s);
    },
    close: (tag) {
      if (tag == 'navlabel') label = false;
      if (tag == 'navpoint') stack.removeLast();
    },
  );
  return items;
}
