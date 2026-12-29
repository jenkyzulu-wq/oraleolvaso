import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Kompakt napszám-állító: beírható szám, mellette − / + gomb (nyomva tartva egyre
/// gyorsabban lép) és egy menü az gyakori értékekkel meg az "összes adat" lehetőséggel.
/// Az érték mindig 1 és [max] nap között van.
class DaysField extends StatefulWidget {
  final int value;
  final int max;
  final ValueChanged<int> onChanged;

  const DaysField({super.key, required this.value, required this.max, required this.onChanged});

  @override
  State<DaysField> createState() => _DaysFieldState();
}

class _DaysFieldState extends State<DaysField> {
  late final TextEditingController _ctrl;
  final _focus = FocusNode();
  Timer? _repeat;
  int _ticks = 0;

  int get _max => widget.max < 1 ? 1 : widget.max;
  int _clamp(int v) => v.clamp(1, _max).toInt();

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: '${_clamp(widget.value)}');
    _focus.addListener(() {
      if (!_focus.hasFocus) _commitText();
    });
  }

  @override
  void didUpdateWidget(DaysField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus) _ctrl.text = '${_clamp(widget.value)}';
  }

  @override
  void dispose() {
    _repeat?.cancel();
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _set(int v) {
    final c = _clamp(v);
    _ctrl.text = '$c';
    if (c != widget.value) widget.onChanged(c);
  }

  void _commitText() {
    final v = int.tryParse(_ctrl.text);
    _set(v ?? widget.value);
  }

  int _step() => _ticks < 8 ? 1 : (_ticks < 20 ? 5 : (_ticks < 40 ? 10 : 30));

  void _startRepeat(int dir) {
    _repeat?.cancel();
    _ticks = 0;
    _set(_clamp(int.tryParse(_ctrl.text) ?? widget.value) + dir);
    _repeat = Timer.periodic(const Duration(milliseconds: 110), (_) {
      _ticks++;
      _set(_clamp(int.tryParse(_ctrl.text) ?? widget.value) + dir * _step());
    });
  }

  void _stopRepeat() {
    _repeat?.cancel();
    _repeat = null;
  }

  Widget _stepButton(IconData icon, String tip, int dir) => Listener(
        onPointerDown: (_) => _startRepeat(dir),
        onPointerUp: (_) => _stopRepeat(),
        onPointerCancel: (_) => _stopRepeat(),
        child: Tooltip(
          message: tip,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, size: 20, semanticLabel: tip),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final presets = <int>[1, 7, 14, 30, 90, 180, 365].where((d) => d < _max).toList();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _stepButton(Icons.remove, 'Kevesebb nap', -1),
        SizedBox(
          width: 52,
          child: TextField(
            controller: _ctrl,
            focusNode: _focus,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: Theme.of(context).textTheme.titleSmall,
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(vertical: 8),
            ),
            onSubmitted: (_) => _commitText(),
            onTapOutside: (_) => _focus.unfocus(),
          ),
        ),
        _stepButton(Icons.add, 'Több nap', 1),
        const Text('nap'),
        PopupMenuButton<int>(
          tooltip: 'Gyakori időszakok',
          icon: const Icon(Icons.arrow_drop_down),
          padding: EdgeInsets.zero,
          onSelected: _set,
          itemBuilder: (_) => [
            for (final d in presets) PopupMenuItem(value: d, child: Text('$d nap')),
            PopupMenuItem(value: _max, child: Text('Összes adat ($_max nap)')),
          ],
        ),
      ],
    );
  }
}
