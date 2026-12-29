import 'package:fl_chart/fl_chart.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Jól olvasható tooltip a diagramokhoz: a háttér a téma "inverz" felülete, a szöveg
/// az ehhez tartozó szín, így világos és sötét témában is megfelelő a kontraszt.
class ChartTooltip {
  static Color _bg(BuildContext c) => Theme.of(c).colorScheme.inverseSurface;
  static Color _fg(BuildContext c) => Theme.of(c).colorScheme.onInverseSurface;

  /// [text] a pont szövege (többsoros is lehet), a null kihagyja a pontot.
  static LineTouchData line(BuildContext context, String? Function(LineBarSpot s) text) {
    final fg = _fg(context);
    return LineTouchData(
      handleBuiltInTouches: true,
      touchTooltipData: LineTouchTooltipData(
        getTooltipColor: (_) => _bg(context),
        tooltipRoundedRadius: 10,
        tooltipPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        fitInsideHorizontally: true,
        fitInsideVertically: true,
        getTooltipItems: (spots) => [
          for (final s in spots)
            (() {
              final t = text(s);
              if (t == null) return null;
              return LineTooltipItem(
                t,
                TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600, height: 1.3),
              );
            })(),
        ],
      ),
    );
  }

  static BarTouchData bar(BuildContext context, String Function(int groupIndex, double y) text) {
    final fg = _fg(context);
    return BarTouchData(
      touchTooltipData: BarTouchTooltipData(
        getTooltipColor: (_) => _bg(context),
        tooltipRoundedRadius: 10,
        tooltipPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        fitInsideHorizontally: true,
        fitInsideVertically: true,
        getTooltipItem: (group, groupIndex, rod, rodIndex) => BarTooltipItem(
          text(groupIndex, rod.toY),
          TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600, height: 1.3),
        ),
      ),
    );
  }
}
