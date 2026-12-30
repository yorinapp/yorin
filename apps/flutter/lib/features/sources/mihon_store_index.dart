import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

/// MangaCore `MihonStoreIndex`: Mihon's protobuf store index (`index.pb`, the `index_v2` of a `repo.json`; Mihon 0.20.1
/// and later). Many repositories publish only this file now, with no `index.min.json` beside it.
///
/// A small hand-written protobuf reader (varints and length-delimited fields; other fields skipped). Field numbers:
/// `contracts/fixtures/extension-host/README.md`, "The index_v2 schema"; golden cases in `repo-index-v2.json` there
/// (the ones Android's `ExtensionIndex` passes). The extensions run in the Kotlin extension host; this is what the app
/// reads to name, count and recognise a repository before handing it over.
class MihonStoreIndex {
  MihonStoreIndex._();

  String name = '';
  String badgeLabel = '';
  String signingKey = '';
  String website = '';
  String? discord;
  String? iconUrl;

  /// The extensions when the store carries them inline (field 101); null when they are at [extensionListUrl].
  List<MihonStoreExtension>? extensions;
  String? extensionListUrl;

  /// A store index from the bytes an address answered: gunzipped when they start `1f 8b`, then protobuf. Throws
  /// [FormatException] for a JSON body (`[` or `{` first; read it as JSON instead), broken gzip or a protobuf body that
  /// doesn't decode.
  static MihonStoreIndex decode(List<int> data) {
    final body = _gunzip(data);
    if (_looksLikeJson(body)) throw const FormatException('A JSON index, not protobuf');
    final store = MihonStoreIndex._();
    final r = _Reader(body);
    while (r.more) {
      final (field, wire) = r.key();
      switch ((field, wire)) {
        case (1, 2):
          store.name = r.string();
        case (2, 2):
          store.badgeLabel = r.string();
        case (3, 2):
          store.signingKey = r.string();
        case (4, 2):
          final c = _Reader(r.bytes());
          while (c.more) {
            final (f, w) = c.key();
            switch ((f, w)) {
              case (1, 2):
                store.website = c.string();
              case (2, 2):
                store.discord = c.string();
              default:
                c.skip(f, w, const {1, 2});
            }
          }
        case (5, 2):
          store.iconUrl = r.string();
        case (101, 2):
          store.extensions = _extensionList(r.bytes());
        case (102, 2):
          store.extensionListUrl = r.string();
        default:
          r.skip(field, wire, const {1, 2, 3, 4, 5, 101, 102});
      }
    }
    return store;
  }

  /// A store's separate extension list in protobuf (`ExtensionList`), gzipped or not.
  static List<MihonStoreExtension> decodeList(List<int> data) {
    final body = _gunzip(data);
    if (_looksLikeJson(body)) throw const FormatException('A JSON list, not protobuf');
    return _extensionList(body);
  }

  /// Whether the first bytes of an answer can be a protobuf store index: gzip, or field 1 (the store's name).
  static bool looksLikeStore(List<int> prefix) =>
      prefix.length >= 2 && ((prefix[0] == 0x1f && prefix[1] == 0x8b) || prefix[0] == 0x0a);

  static List<MihonStoreExtension> _extensionList(Uint8List data) {
    final list = <MihonStoreExtension>[];
    final r = _Reader(data);
    while (r.more) {
      final (field, wire) = r.key();
      if (field == 1 && wire == 2) {
        list.add(_extension(r.bytes()));
      } else {
        r.skip(field, wire, const {1});
      }
    }
    return list;
  }

  static MihonStoreExtension _extension(Uint8List data) {
    final e = MihonStoreExtension();
    final r = _Reader(data);
    while (r.more) {
      final (field, wire) = r.key();
      switch ((field, wire)) {
        case (1, 2):
          e.name = r.string();
        case (2, 2):
          e.packageName = r.string();
        case (3, 2):
          final res = _Reader(r.bytes());
          while (res.more) {
            final (f, w) = res.key();
            switch ((f, w)) {
              case (1, 2):
                e.apkUrl = res.string();
              case (2, 2):
                e.iconUrl = res.string();
              default:
                res.skip(f, w, const {1, 2});
            }
          }
        case (4, 2):
          e.extensionLib = r.string();
        case (5, 0):
          e.versionCode = r.varint().toSigned(64).toInt();
        case (6, 2):
          e.versionName = r.string();
        case (7, 0):
          e.contentWarning = r.varint().toSigned(64).toInt();
        case (8, 2):
          e.sources.add(_source(r.bytes()));
        default:
          r.skip(field, wire, const {1, 2, 3, 4, 5, 6, 7, 8});
      }
    }
    return e;
  }

  static MihonStoreSource _source(Uint8List data) {
    final s = MihonStoreSource();
    final r = _Reader(data);
    while (r.more) {
      final (field, wire) = r.key();
      switch ((field, wire)) {
        case (1, 0):
          s.id = r.varint().toSigned(64);
        case (2, 2):
          s.name = r.string();
        case (3, 2):
          s.language = r.string();
        case (4, 2):
          s.homeUrl = r.string();
        default:
          // Mirrors (5) and the message (7) are not read here; field 6 is reserved upstream.
          r.skip(field, wire, const {1, 2, 3, 4});
      }
    }
    return s;
  }

  static Uint8List _gunzip(List<int> data) {
    if (data.length >= 2 && data[0] == 0x1f && data[1] == 0x8b) {
      try {
        return Uint8List.fromList(gzip.decode(data));
      } on Object {
        throw const FormatException('Broken gzip body');
      }
    }
    return data is Uint8List ? data : Uint8List.fromList(data);
  }

  static bool _looksLikeJson(List<int> data) {
    var i = data.length >= 3 && data[0] == 0xef && data[1] == 0xbb && data[2] == 0xbf ? 3 : 0;
    while (i < data.length && (data[i] == 0x20 || data[i] == 0x09 || data[i] == 0x0a || data[i] == 0x0d)) {
      i++;
    }
    return i < data.length && (data[i] == 0x5b || data[i] == 0x7b);
  }
}

class MihonStoreExtension {
  String name = '';
  String packageName = '';
  String apkUrl = '';
  String iconUrl = '';

  /// The extension library, `"1.4"` or `"1.6"`.
  String extensionLib = '';
  int versionCode = 0;
  String versionName = '';

  /// 0 unspecified, 1 safe, 2 mixed, 3 NSFW.
  int contentWarning = 0;
  final List<MihonStoreSource> sources = [];

  /// The one language of its sources, else `all` (Mihon's `toAvailableExtensions`).
  String get language {
    final languages = {for (final s in sources) s.language};
    return languages.length == 1 ? languages.first : 'all';
  }

  /// `SAFE`, `MIXED` or `NSFW`; an unspecified warning counts as safe, as in Mihon.
  String get contentWarningName => switch (contentWarning) {
    2 => 'MIXED',
    3 => 'NSFW',
    _ => 'SAFE',
  };
}

class MihonStoreSource {
  /// Int64 (source ids exceed 2^53, so not a JS-safe number).
  BigInt id = BigInt.zero;
  String name = '';
  String language = '';
  String homeUrl = '';
}

class _Reader {
  _Reader(this.data);

  final Uint8List data;
  int index = 0;

  bool get more => index < data.length;

  (int, int) key() {
    final key = varint();
    final field = (key >> 3).toInt();
    if (field <= 0) throw const FormatException('Bad protobuf field');
    return (field, (key & BigInt.from(7)).toInt());
  }

  /// A varint as an unsigned 64-bit value.
  BigInt varint() {
    var result = BigInt.zero;
    var shift = 0;
    while (index < data.length && shift < 64) {
      final byte = data[index++];
      result |= BigInt.from(byte & 0x7f) << shift;
      if (byte < 0x80) return result;
      shift += 7;
    }
    throw const FormatException('Truncated protobuf varint');
  }

  Uint8List bytes() {
    final length = varint();
    if (length > BigInt.from(data.length - index)) throw const FormatException('Truncated protobuf field');
    final end = index + length.toInt();
    final out = Uint8List.sublistView(data, index, end);
    index = end;
    return out;
  }

  String string() => utf8.decode(bytes());

  /// Skips a field this reader doesn't read; a known field of the wrong wire type is an error.
  void skip(int field, int wire, Set<int> known) {
    if (known.contains(field)) throw const FormatException('Protobuf field of the wrong type');
    switch (wire) {
      case 0:
        varint();
      case 1:
        _advance(8);
      case 2:
        bytes();
      case 5:
        _advance(4);
      default:
        throw const FormatException('Unknown protobuf wire type');
    }
  }

  void _advance(int count) {
    if (count > data.length - index) throw const FormatException('Truncated protobuf field');
    index += count;
  }
}
