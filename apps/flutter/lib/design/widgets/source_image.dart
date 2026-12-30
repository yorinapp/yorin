import 'dart:io' show File;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';
import '../../sources/local/local_paths.dart';
import '../../sources/mihon/mihon_cover_routing.dart';

/// The image provider for a source's image URL: `http(s)` through the disk-cached network loader with the source's
/// headers (Referer, cookies), `data:` URIs decoded in memory (the demo source, inline covers), `file:` from disk.
/// With [cacheWidth] the image is decoded at that pixel width, never at full size.
ImageProvider sourceImageProvider(String url, {Map<String, String> headers = const {}, int? cacheWidth}) {
  final ImageProvider base;
  if (url.startsWith('data:')) {
    base = _inline.get(url);
  } else if (url.startsWith('file://')) {
    base = FileImage(File(Uri.parse(url).toFilePath()));
  } else if (url.startsWith(LocalPaths.scheme)) {
    // A local source cover, stored relative to its folder (iOS `LocalCoverPath.resolve`).
    final resolved = LocalPaths.resolve(url);
    base = FileImage(File(resolved == null ? '' : Uri.parse(resolved).toFilePath()));
  } else if (MihonCoverRouting.shared.sourceFor(headers) case final source?) {
    // A Mihon extension's cover goes through its client (native iOS `LocalCoverRouting`).
    base = MihonCoverImage(url, source: source, headers: headers);
  } else {
    base = CachedNetworkImageProvider(url, headers: headers.isEmpty ? null : headers);
  }
  if (cacheWidth == null || cacheWidth <= 0) return base;
  return ResizeImage(base, width: cacheWidth, policy: ResizeImagePolicy.fit);
}

/// The decode width in physical pixels for a box [logicalWidth] wide.
int decodeWidth(BuildContext context, double logicalWidth) =>
    (logicalWidth * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(1, 4096);

/// `data:` providers are kept per URL, so the same URL gives the same provider and hits Flutter's image cache instead
/// of decoding again on every rebuild.
final _inline = _InlineImages(128);

class _InlineImages {
  _InlineImages(this.capacity);
  final int capacity;
  final _byUrl = <String, MemoryImage>{};

  MemoryImage get(String url) {
    final hit = _byUrl.remove(url);
    final image = hit ?? MemoryImage(UriData.parse(url).contentAsBytes());
    _byUrl[url] = image;
    if (_byUrl.length > capacity) _byUrl.remove(_byUrl.keys.first);
    return image;
  }
}
