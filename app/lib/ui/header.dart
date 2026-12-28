import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../platform/host.dart';
import 'button.dart';

class WindowTitle extends StatelessWidget {
  const WindowTitle({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.linux) return child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => const Host().moveWindow(),
      onDoubleTap: const Host().maximizeWindow,
      child: child,
    );
  }
}

class WindowButtons extends StatelessWidget {
  const WindowButtons({super.key});

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.linux) {
      return const SizedBox.shrink();
    }
    final s = AppLocalizations.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        EinkIcon(
          icon: Icons.remove,
          label: s.minimizeWindow,
          onPressed: const Host().minimizeWindow,
        ),
        EinkIcon(
          icon: Icons.crop_square,
          label: s.maximizeWindow,
          onPressed: const Host().maximizeWindow,
        ),
        EinkIcon(
          icon: Icons.close,
          label: s.close,
          onPressed: const Host().closeWindow,
        ),
      ],
    );
  }
}

class Screen extends StatefulWidget {
  const Screen({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.back = true,
  });

  final String title;
  final Widget child;
  final List<Widget> actions;
  final bool back;

  @override
  State<Screen> createState() => ScreenState();
}

class ScreenState extends State<Screen> {
  FocusOnKeyEventCallback? pageKeys;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Scaffold(
      body: SafeArea(
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.maybePop(context),
            if (defaultTargetPlatform == TargetPlatform.linux)
              const SingleActivator(LogicalKeyboardKey.f11):
                  const Host().toggleFullScreen,
          },
          child: FocusScope(
            autofocus: true,
            skipTraversal: true,
            onKeyEvent: (node, event) =>
                pageKeys?.call(node, event) ?? KeyEventResult.ignored,
            child: Column(
              children: [
                SizedBox(
                  height: 54,
                  child: Row(
                    children: [
                      if (widget.back)
                        EinkIcon(
                          icon: Icons.arrow_back,
                          label: s.back,
                          onPressed: () => Navigator.maybePop(context),
                        ),
                      Expanded(
                        child: WindowTitle(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                widget.title,
                                style: Theme.of(context).textTheme.titleLarge,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      ),
                      ...widget.actions,
                      const WindowButtons(),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(child: widget.child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
