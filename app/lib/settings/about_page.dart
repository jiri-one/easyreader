import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../platform/host.dart';
import '../translate/easydict.dart';
import '../ui/button.dart';
import '../ui/header.dart';
import '../ui/theme.dart';
import 'licenses_page.dart';

class AboutPage extends StatefulWidget {
  const AboutPage({
    super.key,
    required this.easyDict,
    this.host = const Host(),
  });

  final Host host;

  final EasyDict easyDict;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  late final _status = _dictionary();

  Future<(EasyDictStatus?, bool)> _dictionary() async {
    final status = await widget.easyDict.status();
    return (status, status != null || await widget.host.easyDictInstalled());
  }

  late final _version = rootBundle
      .loadString('pubspec.yaml')
      .then(
        (text) => RegExp(
          r'^version:\s*([^\s+]+)',
          multiLine: true,
        ).firstMatch(text)?.group(1),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Screen(
      title: s.about,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                FutureBuilder(
                  future: _version,
                  builder: (_, version) => Text(
                    'EasyReader ${version.data ?? ''}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                const Text('GNU GPL 3.0'),
                EinkButton(
                  outlined: true,
                  onPressed: () => Navigator.push<void>(
                    context,
                    instantRoute((_) => const LicensesPage()),
                  ),
                  child: Text(s.licenses),
                ),
                const SizedBox(height: 8),
                FutureBuilder(
                  future: _status,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return Text(s.loading);
                    }
                    if (snapshot.hasError) return Text(s.translationFailed);
                    final (status, installed) = snapshot.requireData;
                    if (status == null) {
                      return Text(
                        installed ? s.easyDictOld : s.easyDictMissing,
                        textAlign: TextAlign.center,
                      );
                    }
                    return Column(
                      spacing: 8,
                      children: [
                        Text(
                          'EasyDict ${status.version}',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(s.translator),
                        for (final direction in ['en-cs', 'cs-en'])
                          Text(
                            '${direction.toUpperCase().replaceAll('-', ' → ')}   '
                            '${status.translation[direction] == true ? s.modelReady : s.modelMissing}',
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
