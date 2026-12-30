/// An SF Symbol drawn by iOS itself (`UIImage(systemName:)`), for the symbols CupertinoIcons does not have, such as
/// `books.vertical.fill`, `safari.fill` or `externaldrive.fill`. The host renders the symbol once per name, size and
/// weight as a template image (channel `app.yorin/symbols`); Flutter tints it. Until it arrives, and where there is no
/// host (Android, tests), [SfSymbol.fallback] is drawn instead.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture, TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';

/// The rendered symbol: PNG bytes at the screen scale and its size in points.
class SfSymbolImage {
  const SfSymbolImage(this.bytes, this.width, this.height);
  final Uint8List bytes;
  final double width;
  final double height;
}

/// Renders symbols through the host. Tests replace [render].
abstract final class SfSymbols {
  static const _channel = MethodChannel('app.yorin/symbols');
  static final Map<String, SfSymbolImage?> _cache = {};
  static final Map<String, Future<SfSymbolImage?>> _pending = {};

  /// Asks the host for one symbol; null when it can't draw it.
  static Future<SfSymbolImage?> Function(String name, double size, int weight, double scale) render = _render;

  static Future<SfSymbolImage?> _render(String name, double size, int weight, double scale) async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return null;
    try {
      final reply = await _channel.invokeMapMethod<String, Object?>('render', {
        'name': name,
        'size': size,
        'weight': weight,
        'scale': scale,
      });
      final bytes = reply?['png'];
      if (bytes is! Uint8List) return null;
      return SfSymbolImage(bytes, (reply!['width'] as num).toDouble(), (reply['height'] as num).toDouble());
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static String _key(String name, double size, int weight, double scale) => '$name@$size/$weight/$scale';

  /// The symbol when it is already rendered.
  static SfSymbolImage? cached(String name, double size, int weight, double scale) => _cache[_key(name, size, weight, scale)];

  static bool isKnown(String name, double size, int weight, double scale) => _cache.containsKey(_key(name, size, weight, scale));

  static Future<SfSymbolImage?> load(String name, double size, int weight, double scale) {
    final key = _key(name, size, weight, scale);
    if (_cache.containsKey(key)) return SynchronousFuture(_cache[key]);
    return _pending[key] ??= render(name, size, weight, scale).then((image) {
      _cache[key] = image;
      _pending.remove(key);
      return image;
    });
  }

  /// SwiftUI's font weights as `UIImage.SymbolWeight` raw values (1 ultraLight … 9 black).
  static int weightOf(FontWeight weight) => switch (weight) {
        FontWeight.w100 => 1,
        FontWeight.w200 => 2,
        FontWeight.w300 => 3,
        FontWeight.w400 => 4,
        FontWeight.w500 => 5,
        FontWeight.w600 => 6,
        FontWeight.w700 => 7,
        FontWeight.w800 => 8,
        _ => 9,
      };
}

/// `Image(systemName:)` at [size] points (the symbol font's point size) and [weight], tinted [color] (the icon
/// colour by default).
class SfSymbol extends StatefulWidget {
  const SfSymbol(
    this.name, {
    super.key,
    required this.size,
    this.weight = FontWeight.w400,
    this.color,
    this.fallback,
    this.placeholder,
  });

  final String name;
  final double size;
  final FontWeight weight;
  final Color? color;

  /// Drawn while the symbol loads and where the host can't draw it.
  final IconData? fallback;

  /// Drawn instead of [fallback] (a hand-drawn glyph for a symbol CupertinoIcons lacks).
  final Widget? placeholder;

  @override
  State<SfSymbol> createState() => _SfSymbolState();
}

class _SfSymbolState extends State<SfSymbol> {
  SfSymbolImage? _image;
  String? _loaded;

  void _load(double scale) {
    final weight = SfSymbols.weightOf(widget.weight);
    final key = '${widget.name}@${widget.size}/$weight/$scale';
    if (_loaded == key) return;
    _loaded = key;
    _image = SfSymbols.cached(widget.name, widget.size, weight, scale);
    if (SfSymbols.isKnown(widget.name, widget.size, weight, scale)) return;
    unawaited(SfSymbols.load(widget.name, widget.size, weight, scale).then((image) {
      if (mounted && _loaded == key) setState(() => _image = image);
    }));
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.maybeDevicePixelRatioOf(context) ?? 3;
    _load(scale);
    final color = widget.color ?? IconTheme.of(context).color ?? const Color(0xFF000000);
    final image = _image;
    if (image == null) {
      if (widget.placeholder != null) return widget.placeholder!;
      return widget.fallback == null
          ? SizedBox.square(dimension: widget.size)
          : Icon(widget.fallback, size: widget.size, color: color);
    }
    return Image.memory(
      image.bytes,
      width: image.width,
      height: image.height,
      scale: scale,
      color: color,
      colorBlendMode: BlendMode.srcIn,
      gaplessPlayback: true,
      excludeFromSemantics: true,
    );
  }
}
