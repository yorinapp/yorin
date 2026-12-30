import 'dart:async';
import 'dart:io' show HttpException;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../runtime/user_ca_trust.dart';
import 'mihon_source.dart';

/// Which Mihon extension source fetches a cover (native iOS `LocalCoverRouting`): the extension's client adds the
/// headers, cookies and interceptors its site wants, so its covers go through the host (`cover`), like its pages, and
/// not through a plain request. Covers are asked for with the source's site as `Referer` ([MihonSource.headers]),
/// which is the key here.
class MihonCoverRouting {
  MihonCoverRouting();

  /// The app's routing, kept current by `mihonSourcesProvider`.
  static final shared = MihonCoverRouting();

  var _byReferer = const <String, MihonSource>{};

  /// Replaces the sources covers can be fetched through.
  void set(Iterable<MihonSource> sources) => _byReferer = {
        for (final source in sources)
          if ((source.baseUrl ?? '').isNotEmpty) '${source.baseUrl}/': source,
      };

  /// The source whose site [headers] name as `Referer`, if one of the installed extensions'.
  MihonSource? sourceFor(Map<String, String> headers) {
    if (_byReferer.isEmpty) return null;
    final referer = headers['Referer'] ?? headers['referer'];
    return referer == null ? null : _byReferer[referer];
  }
}

/// A cover fetched through [source]'s host (`cover`), or the plain way with [headers] when the host can't (native
/// `LocalCoverRouting.fetch` returning nil). Keyed by source id and address, so a rebuilt source list keeps the
/// decoded image in Flutter's image cache.
@immutable
class MihonCoverImage extends ImageProvider<MihonCoverImage> {
  const MihonCoverImage(this.url, {required this.source, this.headers = const {}, this.plain});

  final String url;
  final MihonSource source;
  final Map<String, String> headers;

  /// The plain download (tests); defaults to a GET with [headers].
  final Future<Uint8List> Function(String url, Map<String, String> headers)? plain;

  @override
  Future<MihonCoverImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(MihonCoverImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1, debugLabel: url);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await loadBytes();
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  /// The cover's bytes: the host's first, the plain way when it fails.
  Future<Uint8List> loadBytes() async {
    try {
      return await source.coverBytes(url);
    } on Object {
      return (plain ?? _get)(url, headers);
    }
  }

  static Future<Uint8List> _get(String url, Map<String, String> headers) async {
    final client = UserCaTrust.newClient();
    try {
      final request = await client.getUrl(Uri.parse(url));
      headers.forEach(request.headers.set);
      final response = await request.close();
      if (response.statusCode >= 400) throw HttpException('HTTP ${response.statusCode}', uri: Uri.parse(url));
      return await consolidateHttpClientResponseBytes(response);
    } finally {
      client.close();
    }
  }

  @override
  bool operator ==(Object other) => other is MihonCoverImage && other.url == url && other.source.id == source.id;

  @override
  int get hashCode => Object.hash(url, source.id);
}
