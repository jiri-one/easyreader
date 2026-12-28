import 'package:material_ui/material_ui.dart';

import '../epub/model.dart';
import '../l10n/app_localizations.dart';
import '../ui/header.dart';
import '../ui/paged_list.dart';

class ContentsPage extends StatelessWidget {
  const ContentsPage({
    super.key,
    required this.entries,
    required this.position,
    required this.pageOf,
    this.anchors = const {},
  });

  final List<TocEntry> entries;
  final BookPosition position;
  final int? Function(LinkTarget) pageOf;
  final Map<String, int> anchors;

  int get _current {
    int index = -1;
    for (final (i, entry) in entries.indexed) {
      final target = entry.target;
      if (target.chapter > position.chapter) continue;
      if (target.chapter == position.chapter && target.anchor != null) {
        final offset = anchors[target.anchor];
        if (offset == null || offset > position.offset) {
          if (index < 0 || entries[index].target.chapter < position.chapter) {
            index = i;
          }
          continue;
        }
      }
      index = i;
    }
    return index;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final current = _current;
    return Screen(
      title: s.contents,
      child: entries.isEmpty
          ? Center(child: Text(s.noContents))
          : PagedList(
              itemCount: entries.length,
              initialIndex: current,
              rowHeight: MediaQuery.textScalerOf(context)
                  .scale(44)
                  .clamp(54, 100),
              onOpen: (index) => Navigator.pop(context, entries[index].target),
              itemBuilder: (_, index) {
                final entry = entries[index];
                final selected = current == index;
                return Semantics(
                  selected: selected,
                  child: Row(
                    spacing: 8,
                    children: [
                      SizedBox(
                        width: 26,
                        child: selected
                            ? const Icon(Icons.arrow_forward)
                            : null,
                      ),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            left: 14.0 * entry.depth.clamp(0, 5),
                          ),
                          child: Text(
                            entry.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                      if (pageOf(entry.target) case final page?) Text('$page'),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
