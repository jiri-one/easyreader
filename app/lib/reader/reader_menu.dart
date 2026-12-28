import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../ui/button.dart';
import '../ui/header.dart';

class ReaderMenu extends StatelessWidget {
  const ReaderMenu({
    super.key,
    required this.title,
    required this.onBooks,
    required this.onContents,
    required this.onSettings,
  });

  final String title;
  final VoidCallback onBooks;
  final VoidCallback onContents;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final desktop = defaultTargetPlatform == TargetPlatform.linux;
    Widget item(IconData icon, String name, VoidCallback onPressed) {
      if (width < (desktop ? 700 : 560)) {
        return EinkIcon(icon: icon, label: name, onPressed: onPressed);
      }
      return EinkButton(
        onPressed: onPressed,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [Icon(icon), const SizedBox(width: 6), Text(name)],
        ),
      );
    }

    return Container(
      height: 50,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(width: 1.5)),
      ),
      child: Row(
        children: [
          item(Icons.library_books_outlined, s.books, onBooks),
          item(Icons.format_list_bulleted, s.contents, onContents),
          item(Icons.text_fields, s.font, onSettings),
          Expanded(
            child: WindowTitle(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ),
          if (width >= 300) const WindowButtons(),
        ],
      ),
    );
  }
}

class ReaderHint extends StatelessWidget {
  const ReaderHint({super.key, required this.close});
  final VoidCallback close;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: close,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Container(
              width: (MediaQuery.sizeOf(context).width - 48)
                  .clamp(260, 480)
                  .toDouble(),
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(width: 2),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    s.hint,
                    style: const TextStyle(fontSize: 20, height: 1.3),
                  ),
                  const SizedBox(height: 12),
                  EinkButton(
                    outlined: true,
                    onPressed: close,
                    child: Text(s.close),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
