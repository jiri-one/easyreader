import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../platform/host.dart';
import '../ui/button.dart';
import '../ui/header.dart';
import '../ui/paged_list.dart';
import 'book_store.dart';
import 'folder.dart';

class FolderPage extends StatefulWidget {
  const FolderPage({
    super.key,
    required this.initialFolder,
    required this.root,
    required BookStore this.store,
    required Future<void> Function(String) this.onOpenBook,
    required VoidCallback this.onSettings,
    required this.host,
  });

  const FolderPage.choose({
    super.key,
    required this.initialFolder,
    required this.root,
    required this.host,
  }) : store = null,
       onOpenBook = null,
       onSettings = null;

  final String initialFolder;
  final String root;
  final BookStore? store;
  final Future<void> Function(String)? onOpenBook;
  final VoidCallback? onSettings;
  final Host host;

  @override
  State<FolderPage> createState() => _FolderPageState();
}

enum _Problem { permission, missing, unreadable }

class _FolderPageState extends State<FolderPage> {
  late String _path;
  final _anchor = <String, String>{};
  List<FolderEntry>? _items;
  _Problem? _problem;
  int _request = 0;
  bool get _choosing => widget.onOpenBook == null;

  @override
  void initState() {
    super.initState();
    _path = widget.initialFolder;
    final last = widget.store?.last?.path;
    final prefix = _path == '/' ? '/' : '$_path/';
    if (last != null &&
        last.startsWith(prefix) &&
        !last.substring(prefix.length).split('/').contains('..')) {
      _path = File(last).parent.path;
      _anchor[_path] = last;
    }
    _read();
  }

  @override
  void didUpdateWidget(FolderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialFolder != widget.initialFolder) {
      _anchor.clear();
      _go(widget.initialFolder);
    }
  }

  void _go(String path) {
    if (path == Directory(_path).parent.path) _anchor[path] = _path;
    setState(() {
      _path = path;
      _items = null;
      _problem = null;
    });
    _read();
  }

  Future<void> _read({bool ask = false}) async {
    final request = ++_request;
    if (_problem != null) setState(() => _problem = null);
    final path = _path;
    List<FolderEntry>? items;
    _Problem? problem;
    try {
      if (ask) await widget.host.requestFileAccess();
      if (await widget.host.hasFileAccess()) {
        items = await listFolder(path, foldersOnly: _choosing);
      } else {
        problem = _Problem.permission;
      }
    } on PathNotFoundException {
      problem = _Problem.missing;
    } on FileSystemException {
      problem = _Problem.unreadable;
    } on PlatformException {
      problem = _Problem.permission;
    }
    if (!mounted || request != _request) return;
    setState(() {
      _items = items;
      _problem = problem;
    });
  }

  Future<void> _open(FolderEntry entry) async {
    _anchor[_path] = entry.path;
    if (entry.folder) {
      _go(entry.path);
    } else {
      await widget.onOpenBook!(entry.path);
      if (mounted) _read();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final parent = Directory(_path).parent.path;
    final up =
        _path != widget.root &&
        parent != _path &&
        (widget.root == '/' ||
            parent == widget.root ||
            parent.startsWith('${widget.root}/'));
    final canGoBack = up && !_choosing && _path != widget.initialFolder;
    return PopScope(
      canPop: !canGoBack,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && canGoBack) _go(parent);
      },
      child: Screen(
        title: _choosing ? s.booksFolder : s.books,
        back: _choosing,
        actions: [
          if (widget.onSettings case final open?)
            EinkIcon(
              icon: Icons.settings_outlined,
              label: s.settings,
              onPressed: open,
            ),
        ],
        child: Column(
          children: [
            if (_problem != _Problem.permission &&
                (_choosing || canGoBack)) ...[
              Row(
                children: [
                  EinkIcon(
                    icon: Icons.arrow_upward,
                    label: s.parentFolder,
                    onPressed: up ? () => _go(parent) : null,
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.none,
                          alignment: Alignment.centerRight,
                          clipBehavior: Clip.hardEdge,
                          child: Text(
                            _choosing ? _path : _path.split('/').last,
                            style: const TextStyle(fontSize: 15),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(),
            ],
            Expanded(child: _body(s)),
            if (_choosing && _items != null)
              Padding(
                padding: const EdgeInsets.all(10),
                child: EinkButton(
                  outlined: true,
                  onPressed: () => Navigator.pop(context, _path),
                  child: Text(
                    s.chooseFolder,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _body(AppLocalizations s) {
    final items = _items;
    final problem = _problem;
    if (problem != null) {
      final permission = problem == _Problem.permission;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 18,
            children: [
              Text(switch (problem) {
                _Problem.permission => s.fileAccessNeeded,
                _Problem.missing => s.folderMissing,
                _Problem.unreadable => s.folderUnreadable,
              }, textAlign: TextAlign.center),
              SizedBox(
                height: 56,
                child: EinkButton(
                  outlined: true,
                  onPressed: () => _read(ask: permission),
                  child: Text(
                    permission ? s.allowFileAccess : s.retry,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (items == null) return Center(child: Text(s.loading));
    if (items.isEmpty) {
      return Center(child: Text(_choosing ? s.noSubfolders : s.emptyFolder));
    }
    final anchor = _anchor[_path];
    return PagedList(
      key: ValueKey(_path),
      itemCount: items.length,
      initialIndex: anchor == null
          ? 0
          : items.indexWhere((item) => item.path == anchor),
      rowHeight: MediaQuery.textScalerOf(context).scale(37).clamp(50, 100),
      onOpen: (index) => _open(items[index]),
      itemBuilder: (_, index) {
        final entry = items[index];
        return _Row(entry, widget.store?.byPath(entry.path)?.progress);
      },
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.entry, this.progress);

  final FolderEntry entry;
  final double? progress;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 12,
    children: [
      Icon(entry.folder ? Icons.folder_outlined : Icons.menu_book_outlined),
      Expanded(
        child: Text(
          entry.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15.5,
            height: 1.15,
            fontWeight: entry.folder ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
      if (progress case final value?)
        if (value >= 1)
          Text(
            AppLocalizations.of(context).finished,
            style: const TextStyle(fontSize: 15),
          )
        else
          SizedBox(
            width: 68,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Text(
                  '${(value * 100 + 1e-6).floor().clamp(0, 99)}%',
                  style: const TextStyle(fontSize: 15),
                ),
                Container(
                  height: 5,
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(border: Border.all()),
                  child: FractionallySizedBox(
                    widthFactor: value.clamp(0.0, 1.0),
                    heightFactor: 1,
                    child: const ColoredBox(color: Colors.black),
                  ),
                ),
              ],
            ),
          ),
    ],
  );
}
