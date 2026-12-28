import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../ui/header.dart';
import '../ui/paged_list.dart';
import 'book_row.dart';
import 'book_store.dart';
import 'folder.dart';

class ReadingPage extends StatefulWidget {
  const ReadingPage({super.key, required this.store});

  final BookStore store;

  @override
  State<ReadingPage> createState() => _ReadingPageState();
}

class _ReadingPageState extends State<ReadingPage> {
  late final _books = [
    for (final book in widget.store.recent)
      if (book.inProgress && File(book.path).existsSync()) book,
  ];

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Screen(
      title: s.reading,
      child: _books.isEmpty
          ? Center(child: Text(s.nothingRead))
          : PagedList(
              itemCount: _books.length,
              rowHeight: MediaQuery.textScalerOf(context)
                  .scale(54)
                  .clamp(66, 120),
              onOpen: (index) => Navigator.pop(context, _books[index].path),
              itemBuilder: (_, index) {
                final book = _books[index];
                return BookRow(
                  book.title ?? bookName(book.path),
                  progress: book.progress,
                  date: book.read,
                );
              },
            ),
    );
  }
}
