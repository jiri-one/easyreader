import 'package:material_ui/material_ui.dart';

import '../epub/model.dart';
import '../epub/note.dart';
import '../l10n/app_localizations.dart';
import 'text_panel.dart';

class NotePanel extends StatelessWidget {
  const NotePanel({
    super.key,
    this.panel,
    required this.note,
    required this.onClose,
    required this.atTop,
  });

  final Key? panel;
  final Note note;
  final VoidCallback onClose;
  final bool atTop;

  @override
  Widget build(BuildContext context) => TextPanel(
    key: panel,
    title: [
      TextSpan(
        text: AppLocalizations.of(context).note(note.mark).trim(),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ],
    text: [
      for (final (text, style) in note.text)
        TextSpan(
          text: text,
          style: TextStyle(
            fontWeight: style.bold ? FontWeight.w700 : null,
            fontStyle: style.italic ? FontStyle.italic : null,
            fontSize: style.shift == TextShift.none
                ? null
                : TextPanel.fontSize * .75,
          ),
        ),
    ],
    atTop: atTop,
    onClose: onClose,
  );
}
