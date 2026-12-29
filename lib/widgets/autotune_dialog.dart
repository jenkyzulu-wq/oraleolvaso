// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/ocr_autotune.dart';

/// Felugró ablak az automatikus hangolás élő naplójával. A "Leállítás" a legjobb eddigi
/// beállítást hagyja meg; az ablak bezárásakor a hívó ezt tölti be.
class AutoTuneDialog extends StatelessWidget {
  final AutoTuneSession session;
  /// Az eredmény (beállítás, kép, napló) megosztása e-mailben.
  final Future<void> Function()? onShare;
  const AutoTuneDialog({super.key, required this.session, this.onShare});

  Color _c(BuildContext ctx, double s) {
    if (s >= 1 - 1e-9) return Colors.green;
    if (s >= 0.6) return Colors.orange;
    return Theme.of(ctx).colorScheme.error;
  }

  String _pct(double s) => '${(s * 100).round()}%';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        session.stop();
        await session.done;
        if (context.mounted) Navigator.of(context).pop();
      },
      child: Dialog(
        insetPadding: const EdgeInsets.all(10),
        child: ListenableBuilder(
          listenable: session,
          builder: (ctx, _) {
            final lines = session.lines;
            return Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Automatikus hangolás', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Row(children: [
                    Text(_pct(session.bestScore),
                        style: theme.textTheme.displaySmall?.copyWith(color: _c(ctx, session.bestScore))),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'a legjobb eddig${session.bestEngine.isEmpty ? '' : ' (${session.bestEngine})'}\n'
                        '${session.trials} próba · ${session.phase}',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  if (session.running) const LinearProgressIndicator() else const SizedBox(height: 4),
                  const SizedBox(height: 4),
                  Text(
                    '100%-os beállítások: ${session.perfectMin}/${AutoTuneSession.wantPerfect}',
                    style: theme.textTheme.labelLarge?.copyWith(
                        color: session.perfectMin >= AutoTuneSession.wantPerfect ? Colors.green : null),
                  ),
                  if (session.lastPng != null) ...[
                    const SizedBox(height: 6),
                    Container(
                      height: 70,
                      color: Colors.grey.shade300,
                      alignment: Alignment.center,
                      child: Image.memory(session.lastPng!, fit: BoxFit.contain, gaplessPlayback: true),
                    ),
                    Text('Éppen próbált kép: ${session.lastLabel}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                  ],
                  if (session.milestones.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 110),
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.5),
                      ),
                      child: SingleChildScrollView(
                        reverse: true,
                        child: Text(session.milestones.join('\n'), style: theme.textTheme.bodySmall),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Expanded(
                    child: lines.isEmpty
                        ? const Center(child: Text('Az első próbák futnak…'))
                        : ListView.builder(
                            reverse: true,
                            itemCount: lines.length,
                            itemBuilder: (_, i) => _lineTile(ctx, lines[lines.length - 1 - i]),
                          ),
                  ),
                  if (session.notes.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(session.notes.join('\n'), style: theme.textTheme.bodySmall),
                    ),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, children: [
                    if (session.running)
                      FilledButton.icon(
                        onPressed: session.stop,
                        icon: const Icon(Icons.stop),
                        label: const Text('Leállítás'),
                      )
                    else ...[
                      OutlinedButton.icon(
                        onPressed: session.lines.isEmpty ? null : session.startOptimize,
                        icon: const Icon(Icons.compress),
                        label: const Text('Optimalizálás'),
                      ),
                    ],
                    if (onShare != null)
                      OutlinedButton.icon(
                        onPressed: session.lines.isEmpty ? null : onShare,
                        icon: const Icon(Icons.ios_share),
                        label: const Text('Megosztás'),
                      ),
                    FilledButton.tonal(
                      onPressed: () async {
                        session.stop();
                        await session.done;
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      },
                      child: Text(session.running ? 'Leállítás és bezárás' : 'Bezárás, a legjobb betöltése'),
                    ),
                  ]),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _lineTile(BuildContext ctx, TuneLine l) {
    final theme = Theme.of(ctx);
    Widget row(String tool, String digits, double score, {String? err}) => Row(
          children: [
            SizedBox(width: 68, child: Text(tool, style: theme.textTheme.bodySmall)),
            Expanded(
              child: Text(
                err != null ? 'hiba: $err' : (digits.isEmpty ? '(nincs olvasat)' : '"$digits"'),
                style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(_pct(score), style: theme.textTheme.bodySmall?.copyWith(color: _c(ctx, score), fontWeight: FontWeight.w700)),
          ],
        );
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: l.newBest ? Colors.green.withValues(alpha: 0.12) : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('#${l.n} · ${_region(l.region)} · ${l.change}${l.newBest ? '  ★ új legjobb' : ''}',
              style: theme.textTheme.labelMedium),
          row('ML Kit', l.mlText, l.mlScore),
          if (l.tessScore != null) row('Tesseract', l.tessText ?? '', l.tessScore!, err: l.tessError),
        ],
      ),
    );
  }

  String _region(String r) => switch (r) {
        'int' => 'egész rész',
        'dec' => 'tizedes rész',
        _ => 'teljes sor',
      };
}
