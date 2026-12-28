import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';

class BookRow extends StatelessWidget {
  const BookRow(
    this.name, {
    super.key,
    this.folder = false,
    this.progress,
    this.date,
  });

  final String name;
  final bool folder;
  final double? progress;
  final DateTime? date;

  @override
  Widget build(BuildContext context) {
    const small = TextStyle(fontSize: 15);
    final s = AppLocalizations.of(context);
    return Row(
      spacing: 12,
      children: [
        Icon(folder ? Icons.folder_outlined : Icons.menu_book_outlined),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15.5,
                  height: 1.15,
                  fontWeight: folder ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              if (date case final date?)
                Text(
                  _day(date, s, MaterialLocalizations.of(context)),
                  style: const TextStyle(fontSize: 13),
                ),
            ],
          ),
        ),
        if (progress case final value?)
          if (value >= 1)
            Text(s.finished, style: small)
          else
            SizedBox(
              width: 68,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  Text(
                    '${(value * 100 + 1e-6).floor().clamp(0, 99)}%',
                    style: small,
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

  static String _day(
    DateTime date,
    AppLocalizations s,
    MaterialLocalizations dates,
  ) {
    final now = DateTime.now();
    DateTime day(int ago) => DateTime(now.year, now.month, now.day - ago);
    if (!date.isBefore(day(0))) return s.today;
    if (!date.isBefore(day(1))) return s.yesterday;
    return date.year == now.year
        ? dates.formatShortMonthDay(date)
        : dates.formatShortDate(date);
  }
}
