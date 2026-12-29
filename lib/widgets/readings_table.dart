// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../format.dart';
import '../models.dart';
import '../control_style.dart';

final DateFormat _tsFmt = DateFormat('yyyy.MM.dd HH:mm');

/// Egy óra méréseinek lapozható táblázata: időpont, mérőállás, az előző jóváhagyott
/// méréshez képesti változás és a napi átlag. Lapozó: előző/következő, első/utolsó oldal,
/// és állítható oldalméret.
class ReadingsTable extends StatefulWidget {
  final Meter meter;
  final List<Reading> readings; // tetszőleges sorrendben
  final void Function(Reading) onOpen;

  const ReadingsTable({super.key, required this.meter, required this.readings, required this.onOpen});

  @override
  State<ReadingsTable> createState() => _ReadingsTableState();
}

class _Row {
  final Reading r;
  final double? delta;
  final double? days;
  const _Row(this.r, this.delta, this.days);
}

class _ReadingsTableState extends State<ReadingsTable> {
  static const List<int> _sizes = [10, 25, 50, 100];
  int _size = 10;
  int _page = 0;

  List<_Row> _rows() {
    final all = [...widget.readings]..sort((a, b) => b.takenAt.compareTo(a.takenAt));
    // a változás az időben előző jóváhagyott méréshez képest
    final confirmed = all.where((r) => r.confirmed && r.value != null).toList()
      ..sort((a, b) => a.takenAt.compareTo(b.takenAt));
    final delta = <int, (double, double)>{};
    for (var i = 1; i < confirmed.length; i++) {
      final cur = confirmed[i], prev = confirmed[i - 1];
      if (cur.id == null) continue;
      delta[cur.id!] = (
        cur.value! - prev.value!,
        cur.takenAt.difference(prev.takenAt).inMinutes / 1440.0,
      );
    }
    return [
      for (final r in all)
        _Row(r, delta[r.id]?.$1, delta[r.id]?.$2),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final m = widget.meter;
    final rows = _rows();
    final total = rows.length;
    final pages = total == 0 ? 1 : ((total + _size - 1) ~/ _size);
    if (_page >= pages) _page = pages - 1;
    final from = _page * _size;
    final to = (from + _size) > total ? total : from + _size;
    final visible = rows.sublist(from, to);

    if (total == 0) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text('Még nincs mérés.'),
      );
    }

    DataCell cellText(String t, {TextStyle? style}) => DataCell(Text(t, style: style));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StyledCard(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              showCheckboxColumn: false,
              columnSpacing: 18,
              horizontalMargin: 12,
              headingRowHeight: 40,
              dataRowMinHeight: 44,
              dataRowMaxHeight: 52,
              columns: [
                const DataColumn(label: Text('Időpont')),
                DataColumn(label: Text('Állás (${m.unit})'), numeric: true),
                DataColumn(label: Text('Változás (${m.unit})'), numeric: true),
                const DataColumn(label: Text('Napi átlag'), numeric: true),
              ],
              rows: [
                for (final row in visible)
                  DataRow(
                    onSelectChanged: (_) => widget.onOpen(row.r),
                    cells: [
                      DataCell(Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            row.r.matchMethod == 'p1'
                                ? Icons.sensors
                                : (row.r.confirmed ? Icons.check_circle : Icons.pending_outlined),
                            size: 16,
                            color: row.r.confirmed ? Colors.green : scheme.outline,
                            semanticLabel: row.r.matchMethod == 'p1'
                                ? 'P1 mérő'
                                : (row.r.confirmed ? 'jóváhagyva' : 'nincs jóváhagyva'),
                          ),
                          const SizedBox(width: 6),
                          Text(_tsFmt.format(row.r.takenAt)),
                        ],
                      )),
                      row.r.value != null
                          ? cellText(m.format(row.r.value!), style: const TextStyle(fontWeight: FontWeight.w600))
                          : cellText('nincs jóváhagyva',
                              style: TextStyle(fontStyle: FontStyle.italic, color: scheme.outline)),
                      row.delta == null
                          ? cellText('–')
                          : cellText('${row.delta! >= 0 ? '+' : ''}${m.format(row.delta!)}'),
                      (row.delta == null || row.days == null || row.days! < 0.01)
                          ? cellText('–')
                          : cellText('${fmtNum(row.delta! / row.days!, 2)} /nap'),
                    ],
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Sor/oldal:', style: theme.textTheme.bodySmall),
                const SizedBox(width: 6),
                DropdownButton<int>(
                  value: _size,
                  isDense: true,
                  underline: const SizedBox.shrink(),
                  items: [for (final s in _sizes) DropdownMenuItem(value: s, child: Text('$s'))],
                  onChanged: (v) => setState(() {
                    _size = v ?? _size;
                    _page = 0;
                  }),
                ),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${from + 1}–$to / $total', style: theme.textTheme.bodySmall),
                IconButton(
                  tooltip: 'Első oldal',
                  icon: const Icon(Icons.first_page),
                  onPressed: _page > 0 ? () => setState(() => _page = 0) : null,
                ),
                IconButton(
                  tooltip: 'Előző oldal',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: _page > 0 ? () => setState(() => _page--) : null,
                ),
                Text('${_page + 1} / $pages', style: theme.textTheme.labelLarge),
                IconButton(
                  tooltip: 'Következő oldal',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: _page < pages - 1 ? () => setState(() => _page++) : null,
                ),
                IconButton(
                  tooltip: 'Utolsó oldal',
                  icon: const Icon(Icons.last_page),
                  onPressed: _page < pages - 1 ? () => setState(() => _page = pages - 1) : null,
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
