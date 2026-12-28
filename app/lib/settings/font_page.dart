import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../ui/header.dart';
import '../ui/paged_list.dart';
import 'fonts.dart';

class FontPage extends StatefulWidget {
  const FontPage({super.key, required this.fonts, required this.selected});

  final Fonts fonts;
  final String selected;

  @override
  State<FontPage> createState() => _FontPageState();
}

class _FontPageState extends State<FontPage> {
  late final _names = widget.fonts.families();
  String? _failed;

  Future<void> _select(String name) async {
    final loaded = await widget.fonts.load(name);
    if (!mounted) return;
    if (loaded) {
      Navigator.pop(context, name);
    } else {
      setState(() => _failed = name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Screen(
      title: s.font,
      child: FutureBuilder(
        future: _names,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Center(child: Text(s.loading));
          }
          final names = snapshot.data ?? bundledFonts;
          return PagedList(
            itemCount: names.length,
            initialIndex: names.indexOf(widget.selected),
            onOpen: (index) => _select(names[index]),
            itemBuilder: (_, index) {
              final name = names[index];
              return Row(
                children: [
                  SizedBox(
                    width: 42,
                    child: name == widget.selected
                        ? const Icon(Icons.check)
                        : null,
                  ),
                  Expanded(
                    child: FutureBuilder<bool>(
                      key: ValueKey(name),
                      future: widget.fonts.load(name),
                      builder: (_, loaded) => Text(
                        _failed == name ? s.fontUnavailable : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: loaded.data == true ? name : null,
                          fontSize: 20,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
