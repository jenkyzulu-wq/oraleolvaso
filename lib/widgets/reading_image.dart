import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';

/// A leolvasás adatbázisban tárolt képe. Betöltés közben vagy kép nélkül helyettesítő jelet mutat.
class ReadingImage extends StatefulWidget {
  final Reading reading;
  final double? width;
  final double? height;
  final BoxFit fit;
  const ReadingImage({super.key, required this.reading, this.width, this.height, this.fit = BoxFit.cover});

  @override
  State<ReadingImage> createState() => _ReadingImageState();
}

class _ReadingImageState extends State<ReadingImage> {
  Future<Uint8List?>? _f;
  int? _id;

  @override
  Widget build(BuildContext context) {
    final r = widget.reading;
    if (_f == null || _id != r.id) {
      _id = r.id;
      _f = context.read<AppState>().imageBytes(r);
    }
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder<Uint8List?>(
      future: _f,
      builder: (context, snap) {
        final b = snap.data;
        if (b == null) {
          return Container(
            width: widget.width,
            height: widget.height,
            color: scheme.surfaceContainerHighest,
            child: Icon(Icons.image_not_supported_outlined, color: scheme.outline),
          );
        }
        return Image.memory(b,
            width: widget.width, height: widget.height, fit: widget.fit, gaplessPlayback: true);
      },
    );
  }
}

/// Az óra bélyegképe (referencia fotó vagy a legutóbbi leolvasás képe), ennek hiányában ikon.
class MeterThumb extends StatefulWidget {
  final int meterId;
  final double size;
  final IconData icon;
  const MeterThumb({super.key, required this.meterId, required this.icon, this.size = 84});

  @override
  State<MeterThumb> createState() => _MeterThumbState();
}

class _MeterThumbState extends State<MeterThumb> {
  Future<Uint8List?>? _f;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    _f ??= app.thumbnailBytes(widget.meterId);
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder<Uint8List?>(
      future: _f,
      builder: (context, snap) {
        final b = snap.data;
        if (b != null) {
          return Image.memory(b, width: widget.size, height: widget.size, fit: BoxFit.cover, gaplessPlayback: true);
        }
        return Container(
          width: widget.size,
          height: widget.size,
          color: scheme.surfaceContainerHighest,
          child: Icon(widget.icon, size: widget.size * 0.43),
        );
      },
    );
  }
}
