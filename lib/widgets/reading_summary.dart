// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../format.dart';
import '../models.dart';
import '../services/billing.dart';
import '../services/stats.dart';
import 'fx.dart';

String _duration(Duration d) {
  if (d.inHours >= 48) return '${d.inDays} nap';
  if (d.inMinutes >= 90) return '${(d.inMinutes / 60).round()} óra';
  return '${max1(d.inMinutes)} perc';
}

int max1(int v) => v < 1 ? 1 : v;

String _signed(double v, int dec) => '${v >= 0 ? '+' : ''}${fmtNum(v, dec)}';

/// Statisztikai összefoglaló egy frissen mentett mérés után: mi változott az előző
/// méréshez képest, nőtt vagy csökkent-e a fogyasztás az utolsó napon, és hol tart az
/// elszámolási időszak.
Future<void> showReadingSummary(BuildContext context, AppState app, Reading r) {
  final meter = app.meterById(r.meterId);
  if (meter == null || r.value == null) return Future.value();
  final confirmed = app.confirmedFor(meter.id!);
  final stats = MeterStats(confirmed);
  final rows = _buildRows(context, app, meter, r, stats, confirmed);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.check_circle, size: 36),
      title: Text('${meter.name}: ${meter.format(r.value!)} ${meter.unit}'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < rows.length; i++) Appear(order: i + 1, child: rows[i]),
          ]),
        ),
      ),
      actions: [
        FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Rendben')),
      ],
    ),
  );
}

List<Widget> _buildRows(BuildContext context, AppState app, Meter meter, Reading r,
    MeterStats stats, List<Reading> confirmed) {
  final scheme = Theme.of(context).colorScheme;
  final u = meter.unit;
  final price = meter.unitPrice;
  final rows = <Widget>[];

  Widget row(IconData icon, String title, String main, {String? sub}) => _SummaryRow(
        icon: icon,
        title: title,
        main: main,
        sub: sub,
      );

  // a mérés helye az időrendben
  final idx = stats.pts.indexWhere((p) => p.id == r.id);
  final prev = idx > 0 ? stats.pts[idx - 1] : null;
  final prev2 = idx > 1 ? stats.pts[idx - 2] : null;

  if (prev == null) {
    rows.add(row(Icons.flag, 'Első mérés', 'Még nincs mihez hasonlítani',
        sub: 'A következő méréstől látszik, mennyit fogyasztottál és merre tart a fogyasztás.'));
  } else {
    final end = r.takenAt;
    final dur = end.difference(prev.takenAt);
    final delta = r.value! - prev.value!;
    final days = dur.inSeconds / 86400.0;
    rows.add(row(
      Icons.compare_arrows,
      'Az előző méréshez képest (${_duration(dur)})',
      '${_signed(delta, 3)} $u',
      sub: [
        if (days > 0) 'napi átlag: ${fmtNum(delta / days, 3)} $u',
        if (price != null) fmtSignedMoney(delta * price),
      ].join('  ·  '),
    ));

    // a két legutóbbi időköz üteme
    if (prev2 != null) {
      final d2 = prev.takenAt.difference(prev2.takenAt).inSeconds / 86400.0;
      final rate2 = d2 > 0 ? (prev.value! - prev2.value!) / d2 : 0.0;
      if (days > 0 && rate2 > 1e-9) {
        final change = ((delta / days) / rate2 - 1) * 100;
        final IconData ic;
        final String word;
        if (change.abs() < 3) {
          ic = Icons.trending_flat;
          word = 'nagyjából változatlan';
        } else if (change > 0) {
          ic = Icons.trending_up;
          word = 'nőtt';
        } else {
          ic = Icons.trending_down;
          word = 'csökkent';
        }
        rows.add(row(ic, 'A fogyasztás üteme az előző időközhöz képest',
            '$word (${_signed(change, 0)} %)',
            sub: 'előtte napi ${fmtNum(rate2, 3)} $u volt, most napi ${fmtNum(delta / days, 3)} $u'));
      }
    }

    // az utolsó nap (24 óra) és az előtte lévő nap
    final first = stats.first!.takenAt;
    final t1 = end.subtract(const Duration(hours: 24));
    final t2 = end.subtract(const Duration(hours: 48));
    if (!t1.isBefore(first)) {
      final last24 = stats.valueAt(end) - stats.valueAt(t1);
      final estimated = prev.takenAt.isBefore(t1);
      String? sub;
      IconData ic = Icons.today;
      if (!t2.isBefore(first)) {
        final before = stats.valueAt(t1) - stats.valueAt(t2);
        final diff = last24 - before;
        if (diff.abs() < 0.0005 * (before.abs() + 1)) {
          ic = Icons.trending_flat;
          sub = 'ugyanannyi, mint az előző napon (${fmtNum(before)} $u)';
        } else {
          ic = diff > 0 ? Icons.trending_up : Icons.trending_down;
          sub = '${diff > 0 ? 'több' : 'kevesebb'} az előző napnál (${fmtNum(before)} $u), '
              '${_signed(diff, 2)} $u';
        }
      }
      rows.add(row(
        ic,
        'Az utolsó 24 órában${estimated ? ' (becsült)' : ''}',
        '${fmtNum(last24)} $u${price != null ? '  ·  ${fmtMoney(last24 * price)}' : ''}',
        sub: [
          if (sub != null) sub,
          if (estimated) 'az előző mérések közötti értékeket egyenletesnek feltételezzük',
        ].join('\n'),
      ));
    }
  }

  // a beállított statisztikai időszak
  final days = app.settings.statDays;
  final w = stats.window(days);
  if (w != null) {
    final dq = w.deltaQty;
    rows.add(row(
      Icons.date_range,
      'Az utolsó $days nap${w.partial ? ' (${fmtNum(w.effectiveDays, 0)} napnyi adat)' : ''}',
      '${fmtNum(w.consumption)} $u${price != null ? '  ·  ${fmtMoney(w.consumption * price)}' : ''}',
      sub: dq == null
          ? 'napi átlag: ${fmtNum(w.perDay, 3)} $u'
          : 'napi átlag: ${fmtNum(w.perDay, 3)} $u  ·  az előző $days naphoz képest '
              '${_signed(dq, 2)} $u'
              '${w.deltaPercent != null ? ' (${_signed(w.deltaPercent!, 1)} %)' : ''}',
    ));
  }

  // elszámolási időszak
  final b = BillingStats.compute(meter, confirmed, DateTime.now());
  if (b != null) {
    rows.add(row(
      Icons.receipt_long,
      'Elszámolási időszak (még ${b.daysLeft} nap)',
      '${fmtNum(b.consumed)} $u eddig${b.cost != null ? '  ·  ${fmtMoney(b.cost!)}' : ''}',
      sub: [
        if (b.balance != null)
          '${b.balance! >= 0 ? 'túlfizetés' : 'hátralék'}: ${fmtMoney(b.balance!.abs())}',
        if (b.projected != null) 'várható a végére: ${fmtNum(b.projected!)} $u',
      ].join('  ·  '),
    ));
  }

  if (rows.isEmpty) {
    rows.add(Text('Nincs mit összehasonlítani.', style: TextStyle(color: scheme.outline)));
  }
  return rows;
}

class _SummaryRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String main;
  final String? sub;
  const _SummaryRow({required this.icon, required this.title, required this.main, this.sub});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: theme.colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.bodySmall),
                const SizedBox(height: 2),
                Text(main, style: theme.textTheme.titleSmall),
                if (sub != null && sub!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(sub!, style: theme.textTheme.bodySmall),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
