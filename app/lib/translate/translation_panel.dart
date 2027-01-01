import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../reader/text_panel.dart';
import '../ui/button.dart';
import 'easydict.dart';
import 'translation.dart';

class TranslationPanel extends StatelessWidget {
  const TranslationPanel({
    super.key,
    this.panel,
    required this.translation,
    required this.onClose,
    required this.atTop,
  });

  final Key? panel;
  final Translation translation;
  final VoidCallback onClose;
  final bool atTop;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: translation,
    builder: (context, _) {
      final s = AppLocalizations.of(context);
      return TextPanel(
        key: panel,
        title: _title(translation, s),
        text: _text(translation, s),
        atTop: atTop,
        onClose: onClose,
        action: _action(translation, s, MediaQuery.sizeOf(context).width),
      );
    },
  );
}

List<TextSpan> _title(Translation t, AppLocalizations s) {
  final bases =
      t.lookup?.baseForms
          .where((base) => base.toLowerCase() != t.source.toLowerCase())
          .toSet() ??
      {};
  return [
    if (t.single)
      TextSpan(
        text: t.source,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    if (bases.isNotEmpty) TextSpan(text: ' → ${bases.join(', ')}'),
    if (t.machine)
      TextSpan(text: '${t.single ? ' · ' : ''}${s.machineTranslation}'),
  ];
}

Widget? _action(Translation t, AppLocalizations s, double width) {
  if (t.failure == EasyDictFailure.notInstalled) return null;
  final missing = t.failure == EasyDictFailure.modelMissing;
  if (missing && width > 424) {
    return EinkButton(
      onPressed: t.open,
      child: Text(
        s.getTranslator,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          decoration: TextDecoration.underline,
        ),
      ),
    );
  }
  return EinkIcon(
    icon: missing ? Icons.download : Icons.open_in_new,
    label: missing ? s.getTranslator : s.openEasyDict,
    onPressed: t.open,
  );
}

List<TextSpan> _text(Translation t, AppLocalizations s) {
  final small = TextPanel.fontSize * .9;
  final children = <TextSpan>[];
  if (t.lookup case final lookup?) {
    for (final group in lookup.groups) {
      if (group.entries.isEmpty) continue;
      final repeatsTitle =
          children.isEmpty &&
          group.headword.toLowerCase() == t.source.toLowerCase();
      if (lookup.groups.length > 1 && !repeatsTitle) {
        children.add(
          TextSpan(
            text: '${children.isEmpty ? '' : '\n'}${group.headword}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        );
      }
      final grouped = <String, List<LookupEntry>>{};
      for (final entry in group.entries) {
        grouped.putIfAbsent(entry.labels.join(', '), () => []).add(entry);
      }
      for (final MapEntry(key: label, value: entries) in grouped.entries) {
        if (children.isNotEmpty) children.add(const TextSpan(text: '\n'));
        if (label.isNotEmpty) {
          children.add(
            TextSpan(
              text: '$label  ',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: small),
            ),
          );
        }
        for (final (i, entry) in entries.indexed) {
          children.add(TextSpan(text: '${i == 0 ? '' : ', '}${entry.text}'));
          if (entry.note case final note? when note.isNotEmpty) {
            children.add(
              TextSpan(
                text: ' ($note)',
                style: TextStyle(fontSize: small, fontStyle: FontStyle.italic),
              ),
            );
          }
        }
      }
    }
  } else if (t.paragraphs.isNotEmpty) {
    children.add(TextSpan(text: t.paragraphs.join('\n')));
  }
  final status = switch (t.failure) {
    EasyDictFailure.notInstalled =>
      t.outdated ? s.easyDictOld : s.easyDictMissing,
    EasyDictFailure.modelMissing => s.translatorMissing,
    null when t.busy => s.translating,
    null when children.isNotEmpty => null,
    null => s.notFound,
    _ => s.translationFailed,
  };
  if (status != null) {
    children.add(TextSpan(text: '${children.isEmpty ? '' : '\n'}$status'));
  }
  return children;
}
