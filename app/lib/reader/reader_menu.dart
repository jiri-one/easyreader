import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../ui/button.dart';
import '../ui/header.dart';

class ReaderMenu extends StatelessWidget {
  const ReaderMenu({
    super.key,
    required this.title,
    required this.onBack,
    required this.onBooks,
    required this.onReading,
    required this.onContents,
    required this.onSettings,
  });

  final String title;
  final VoidCallback? onBack;
  final VoidCallback onBooks;
  final VoidCallback onReading;
  final VoidCallback onContents;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final Size(:width, :height) = MediaQuery.sizeOf(context);
    Widget item(IconData icon, String name, VoidCallback onPressed) => Expanded(
      child: EinkButton(
        onPressed: onPressed,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 6, 0, 10),
          child: Column(
            children: [
              Icon(icon, size: 32),
              const SizedBox(height: 4),
              Text(name, style: const TextStyle(fontSize: 18)),
            ],
          ),
        ),
      ),
    );

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(width: 1.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: WindowTitle(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                    child: Text(
                      title,
                      // Leaves room for the buttons in a low window.
                      maxLines: height ~/ 60,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ),
              ),
              if (width >= 300) const WindowButtons(),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: min(600, width)),
              child: IntrinsicWidth(
                child: Row(
                  children: [
                    if (onBack case final onBack?)
                      item(Icons.undo, s.back, onBack),
                    item(Icons.library_books_outlined, s.books, onBooks),
                    item(Icons.history, s.reading, onReading),
                    item(Icons.format_list_bulleted, s.contents, onContents),
                    item(Icons.settings_outlined, s.settings, onSettings),
                  ],
                ),
              ),
            ),
          ),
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
