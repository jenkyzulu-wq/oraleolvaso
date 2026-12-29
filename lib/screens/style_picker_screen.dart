// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../control_style.dart';
import '../theme.dart';

/// Formaválasztó: minden sor a saját formájában rajzolt előnézet, a jelenlegi színekkel.
class StylePickerScreen extends StatelessWidget {
  const StylePickerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.settings;
    final brightness = Theme.of(context).brightness;
    final own = themeById(s.themeId).style;
    // null: a téma saját formája
    const options = <ControlStyle?>[null, ...ControlStyle.values];

    return Scaffold(
      appBar: AppBar(title: const Text('Forma')),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        itemCount: options.length,
        itemBuilder: (context, i) {
          final option = options[i];
          final selected = s.styleId == (option?.name ?? '');
          final label = option?.label ?? 'A téma szerint (${own.label})';
          return Theme(
            data: buildTheme(s, brightness, style: option ?? own),
            child: _Preview(
              label: label,
              selected: selected,
              onTap: () {
                s.styleId = option?.name ?? '';
                app.saveSettings();
              },
            ),
          );
        },
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _Preview({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        child: StyledCard(
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: Row(
                children: [
                  Icon(selected ? Icons.check_circle : Icons.circle_outlined,
                      color: selected ? scheme.primary : scheme.outline),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(label,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 8),
                  // csak minta: a koppintás az egész sorra vonatkozik
                  ExcludeSemantics(
                    child: ExcludeFocus(
                      child: IgnorePointer(
                        child: FilledButton(onPressed: () {}, child: const Text('Gomb')),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
