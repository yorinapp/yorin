import 'dart:convert';

import '../media/source_shims.dart';
import '../runtime/js_sandbox.dart';

/// The foreign formats that run as manga JS sources through a shim (contracts/source-shims/README.md, "Manga
/// context"): the loader global and the shim file each uses.
enum MangaShimFormat {
  paperback('paperback', '__paperbackShim', SourceShim.paperback),
  mana('mana', '__manaShim', SourceShim.mana),
  suwatte('suwatte', '__suwatteShim', SourceShim.suwatte),
  seanime('seanime', '__seanimeShim', SourceShim.seanime);

  const MangaShimFormat(this.id, this.loader, this.shim);
  final String id;
  final String loader;
  final SourceShim shim;

  static MangaShimFormat? byId(String? id) => values.where((f) => f.id == id).firstOrNull;
}

/// The verified scripts a manga shim extension is built from: the novel runtime's `prelude.js` and `vendor.js`
/// (cheerio), the shared bases and the format's shim (and `ts-strip.js` for a Seanime TypeScript extension). [compose]
/// makes the one script the JS extension loader runs.
class JsShimScripts {
  const JsShimScripts({required this.shims, required this.novelPrelude, required this.novelVendor});

  final SourceShims shims;
  final String novelPrelude;
  final String novelVendor;

  /// The extension script for [format] with [entry] (the format's entry JSON, see the README) and the downloaded
  /// [code]: every shim script runs in one private global (a [JsSandbox.inline] scope, so extensions sharing an
  /// engine stay apart), then `<loader>.load(entry, code)`. The scope's `__host` is the extension's own.
  String compose(MangaShimFormat format, Map<String, Object?> entry, String code) => JsSandbox.inline(
        [
          (file: 'prelude.js', script: novelPrelude, exports: const []),
          (file: 'vendor.js', script: novelVendor, exports: const ['__vendor', '__vendorExports']),
          (file: 'shim-base.js', script: shims.need(SourceShim.shimBase), exports: const []),
          (file: 'manga-base.js', script: shims.need(SourceShim.mangaBase), exports: const []),
          (file: '${format.id}-shim.js', script: shims.need(format.shim), exports: const []),
          if (format == MangaShimFormat.seanime && SourceShims.seanimeIsTypeScript(entry))
            (file: 'ts-strip.js', script: shims.need(SourceShim.tsStrip), exports: const []),
          (
            file: '${format.id}-load.js',
            script: '${format.loader}.load(${jsonEncode(jsonEncode(entry))}, ${jsonEncode(code)});',
            exports: const [],
          ),
        ],
        globals: const {'__host': '__host'},
      );
}
