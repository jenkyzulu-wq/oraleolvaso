import '../models.dart';

class MonthStat {
  final DateTime month;
  final double consumption;
  final bool partial;
  MonthStat(this.month, this.consumption, this.partial);
}

/// Egy időszak (ablak) statisztikája: az utolsó mérésig visszafelé [days] nap.
class WindowStats {
  final int days; // kért ablak
  final DateTime start;
  final DateTime end;
  final double effectiveDays; // ténylegesen lefedett napok (ha kevesebb adat van)
  final double consumption;
  final double? prevConsumption; // az előző, azonos hosszú időszak (ha van rá adat)
  final double? prevEffectiveDays;

  const WindowStats({
    required this.days,
    required this.start,
    required this.end,
    required this.effectiveDays,
    required this.consumption,
    this.prevConsumption,
    this.prevEffectiveDays,
  });

  bool get partial => effectiveDays < days - 0.5;
  double get perDay => consumption / effectiveDays;
  double? get prevPerDay =>
      (prevConsumption == null || prevEffectiveDays == null || prevEffectiveDays! <= 0)
          ? null
          : prevConsumption! / prevEffectiveDays!;

  /// Változás az előző időszakhoz képest egy teljes ablakra vetítve (mennyiség).
  double? get deltaQty => prevPerDay == null ? null : (perDay - prevPerDay!) * days;

  /// Változás százalékban az előző időszak napi átlagához képest.
  double? get deltaPercent {
    final p = prevPerDay;
    if (p == null || p.abs() < 1e-9) return null;
    return (perDay / p - 1) * 100;
  }
}

/// Egy szakasz (nap / hét / 30 nap) fogyasztása a diagramhoz.
class BucketStat {
  final DateTime start;
  final DateTime end;
  final double consumption;
  final bool partial;
  const BucketStat(this.start, this.end, this.consumption, this.partial);
}

/// Statisztika a jóváhagyott mérésekből (időrendben, legalább 1 elem).
class MeterStats {
  final List<Reading> pts; // csak confirmed, value != null, növekvő idő

  MeterStats(List<Reading> confirmed)
      : pts = (confirmed.where((r) => r.confirmed && r.value != null).toList()
          ..sort((a, b) => a.takenAt.compareTo(b.takenAt)));

  bool get hasData => pts.length >= 2;
  Reading? get first => pts.isEmpty ? null : pts.first;
  Reading? get last => pts.isEmpty ? null : pts.last;

  double? get total => hasData ? last!.value! - first!.value! : null;

  /// Az utolsó mérés növekménye az utolsó, korábbi napon rögzített méréshez képest, és hogy az
  /// hány naptári nappal korábbi. Ha minden korábbi mérés ugyanarra a napra esik, az előzőhöz
  /// képest számol (days = 0).
  ({double delta, int days})? get sinceEarlierDay {
    if (!hasData) return null;
    // UTC dátumok: a nyári időszámítás váltása ne csúsztassa el a napok számát
    DateTime day(DateTime t) => DateTime.utc(t.year, t.month, t.day);
    final lastDay = day(last!.takenAt);
    var base = pts[pts.length - 2];
    for (var i = pts.length - 2; i >= 0; i--) {
      if (day(pts[i].takenAt).isBefore(lastDay)) {
        base = pts[i];
        break;
      }
    }
    return (delta: last!.value! - base.value!, days: lastDay.difference(day(base.takenAt)).inDays);
  }

  double? get spanDays =>
      hasData ? last!.takenAt.difference(first!.takenAt).inSeconds / 86400.0 : null;

  double? get avgPerDay {
    final s = spanDays;
    if (s == null || s <= 0) return null;
    return total! / s;
  }

  double? get avgLast30Days {
    if (!hasData) return null;
    final s = spanDays!;
    if (s < 30) return null;
    final end = last!.takenAt;
    final start = end.subtract(const Duration(days: 30));
    return (valueAt(end) - valueAt(start)) / 30.0;
  }

  /// Az utolsó mérésig visszafelé [days] napos ablak statisztikája. A mérések közötti
  /// értékeket lineárisan interpolálja. Ha kevesebb adat van, a meglévőt használja.
  WindowStats? window(int days) {
    if (!hasData) return null;
    final end = last!.takenAt;
    var start = end.subtract(Duration(days: days));
    if (start.isBefore(first!.takenAt)) start = first!.takenAt;
    final eff = end.difference(start).inSeconds / 86400.0;
    if (eff <= 0) return null;

    double? prevCons;
    double? prevEff;
    final pEnd = end.subtract(Duration(days: days));
    if (pEnd.isAfter(first!.takenAt)) {
      var pStart = pEnd.subtract(Duration(days: days));
      if (pStart.isBefore(first!.takenAt)) pStart = first!.takenAt;
      final pe = pEnd.difference(pStart).inSeconds / 86400.0;
      if (pe >= days / 2) {
        prevEff = pe;
        prevCons = valueAt(pEnd) - valueAt(pStart);
      }
    }
    return WindowStats(
      days: days,
      start: start,
      end: end,
      effectiveDays: eff,
      consumption: valueAt(end) - valueAt(start),
      prevConsumption: prevCons,
      prevEffectiveDays: prevEff,
    );
  }

  /// Az ablak szakaszai a diagramhoz: rövid ablaknál napok, közepesnél hetek,
  /// hosszúnál 30 napos szakaszok (az utolsó méréstől visszafelé, időrendben).
  ({int stepDays, List<BucketStat> items}) buckets(int days) {
    if (!hasData) return (stepDays: 1, items: <BucketStat>[]);
    final step = days <= 31 ? 1 : (days <= 120 ? 7 : 30);
    final end = last!.takenAt;
    final n = (days / step).ceil();
    final out = <BucketStat>[];
    for (var i = 0; i < n; i++) {
      final bEnd = end.subtract(Duration(days: i * step));
      var bStart = bEnd.subtract(Duration(days: step));
      if (!bEnd.isAfter(first!.takenAt)) break;
      var partial = false;
      if (bStart.isBefore(first!.takenAt)) {
        bStart = first!.takenAt;
        partial = true;
      }
      out.add(BucketStat(bStart, bEnd, valueAt(bEnd) - valueAt(bStart), partial));
    }
    return (stepDays: step, items: out.reversed.toList());
  }

  double? get yearlyEstimate => avgPerDay == null ? null : avgPerDay! * 365;

  /// Lineáris interpoláció a mérések között.
  double valueAt(DateTime t) {
    if (pts.isEmpty) return 0;
    if (!t.isAfter(pts.first.takenAt)) return pts.first.value!;
    if (!t.isBefore(pts.last.takenAt)) return pts.last.value!;
    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1];
      final b = pts[i];
      if (!t.isAfter(b.takenAt)) {
        final span = b.takenAt.difference(a.takenAt).inSeconds;
        if (span <= 0) return b.value!;
        final f = t.difference(a.takenAt).inSeconds / span;
        return a.value! + (b.value! - a.value!) * f;
      }
    }
    return pts.last.value!;
  }

  /// Havi fogyasztás az első és az utolsó mérés közötti hónapokra.
  List<MonthStat> months() {
    if (!hasData) return [];
    final out = <MonthStat>[];
    var m = DateTime(first!.takenAt.year, first!.takenAt.month);
    final lastT = last!.takenAt;
    while (!m.isAfter(lastT)) {
      final next = DateTime(m.year, m.month + 1);
      final s = m.isBefore(first!.takenAt) ? first!.takenAt : m;
      final e = next.isAfter(lastT) ? lastT : next;
      final cons = valueAt(e) - valueAt(s);
      final partial = s != m || e != next;
      out.add(MonthStat(m, cons, partial));
      m = next;
    }
    return out;
  }
}
