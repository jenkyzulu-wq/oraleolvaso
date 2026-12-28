/// Szám magyar tizedesvesszővel.
String fmtNum(double v, [int decimals = 2]) => v.toStringAsFixed(decimals).replaceAll('.', ',');

/// Pénzösszeg ezres tagolással, pl. 12 345 Ft.
String fmtMoney(double v) {
  final r = v.round();
  final digits = r.abs().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ');
  return '${r < 0 ? '-' : ''}$digits Ft';
}

/// Előjeles pénzösszeg: +1 200 Ft / -3 400 Ft.
String fmtSignedMoney(double v) => v >= 0 ? '+${fmtMoney(v)}' : fmtMoney(v);

/// Legfeljebb [decimals] tizedes, a felesleges záró nullák nélkül: 5 · 5,25 · 0,412.
String fmtShort(double v, [int decimals = 3]) {
  var s = v.toStringAsFixed(decimals);
  if (s.contains('.')) s = s.replaceFirst(RegExp(r'\.?0+$'), '');
  return s.replaceAll('.', ',');
}
