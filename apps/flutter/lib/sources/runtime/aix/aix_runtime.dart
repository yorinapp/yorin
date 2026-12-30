/// Aidoku WASM sources (`.aix` packages), behind the same plugin pattern as Mihon extensions.
///
/// iOS runs them in MangaKit's `AixRuntime` (WasmKit). In Flutter the iOS side keeps them in Swift behind the
/// `yorin_aix` plugin (docs/flutter-rewrite.md section 5; `MethodChannelAixRuntime`). On Android the same channel is
/// answered by `AidokuChannel` in `yorin_extensions`: the native app's Rust engine (`libyorin_aidoku_jni.so`, the
/// desktop's `yorin-aidoku` crate) with the network and settings in Kotlin. This file is the Dart-side contract that plugin implements, so Browse, Sources
/// and the reader treat Aidoku sources like any other [MangaSource]. Elsewhere [UnavailableAixRuntime] reports them
/// as unsupported.
library;

import '../../manga_source.dart';
import '../../../l10n/l10n.dart';

/// One source of an installed `.aix` package (its `source.json`).
class AixSourceInfo {
  const AixSourceInfo({
    required this.id,
    required this.name,
    required this.lang,
    required this.version,
    this.iconUrl,
    this.nsfw = false,
    this.baseUrl,
    this.appId,
    this.languages = const [],
    this.supportsLatest = false,
    this.listUrl,
  });

  /// Aidoku's source id (`en.example`).
  final String id;
  final String name;
  final String lang;
  final int version;
  final String? iconUrl;
  final bool nsfw;
  final String? baseUrl;

  /// The app's source id (MangaKit `AixSource.appID`, from [id] only), once installed.
  final int? appId;
  final List<String> languages;
  final bool supportsLatest;

  /// The list it was installed from; null when side-loaded.
  final String? listUrl;
}

/// What is installed: the loaded sources, and the ones that are installed but cannot load (`id`, `reason`).
class AixInstalled {
  const AixInstalled({this.sources = const [], this.broken = const []});
  final List<AixSourceInfo> sources;
  final List<({String id, String reason})> broken;
}

/// An entry of an Aidoku source list (`index.min.json`).
class AixListEntry {
  const AixListEntry({
    required this.info,
    required this.packageUrl,
    this.sha256,
    this.listUrl,
    this.listName,
    this.json = const {},
  });
  final AixSourceInfo info;
  final Uri packageUrl;
  final String? sha256;

  /// The list (`index.min.json`) the entry is in, and that list's name.
  final Uri? listUrl;
  final String? listName;

  /// The entry exactly as the list has it (MangaKit `AixSourceList.Entry`), sent back to install it.
  final Map<String, Object?> json;
}

/// The Aidoku runtime: lists, installs and loads `.aix` packages and hands out their sources.
abstract interface class AixRuntime {
  /// Whether this platform can run Aidoku sources at all.
  bool get isSupported;

  /// The sources an Aidoku source list offers.
  Future<List<AixListEntry>> fetchList(Uri url);

  /// Downloads, verifies and installs a package; returns the sources it brings. [onProgress] gets the download's
  /// progress, 0 to 1 (MangaKit `install(_:from:progress:)`).
  Future<List<AixSourceInfo>> install(AixListEntry entry, {void Function(double fraction)? onProgress});

  Future<void> uninstall(String sourceId);

  /// Installed sources, loaded, as manga sources.
  Future<List<MangaSource>> loadInstalled();

  /// What is installed, with the sources that cannot load.
  Future<AixInstalled> installed();
}

/// The runtime until `yorin_aix` exists: nothing installed, every install refused with a clear message.
class UnavailableAixRuntime implements AixRuntime {
  const UnavailableAixRuntime();

  @override
  bool get isSupported => false;

  @override
  Future<List<AixListEntry>> fetchList(Uri url) => Future.error(const AixUnsupportedException());

  @override
  Future<List<AixSourceInfo>> install(AixListEntry entry, {void Function(double fraction)? onProgress}) =>
      Future.error(const AixUnsupportedException());

  @override
  Future<void> uninstall(String sourceId) async {}

  @override
  Future<List<MangaSource>> loadInstalled() async => const [];

  @override
  Future<AixInstalled> installed() async => const AixInstalled();
}

class AixUnsupportedException implements Exception {
  const AixUnsupportedException();

  @override
  String toString() => currentL10n().coreAidokuUnsupported;
}
