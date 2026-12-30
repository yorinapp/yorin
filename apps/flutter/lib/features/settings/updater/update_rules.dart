/// The release convention and the rules of the in-app update check, ported from iOS `UpdateRules.swift` (and the
/// Android `ShioriRelease`): tag `v<marketingVersion>-<build>`, e.g. `v0.21.3-51`; Yorin Nightly's tags
/// `nightly-20261209[-2]`. Only the build number decides whether a release is newer, and a release is offered only
/// when it carries this build's own asset. Pure Dart.
library;

import 'dart:convert';

/// Where releases are published. `OWNER/REPO` or an empty string turns the update check off.
abstract final class UpdateConfig {
  static const placeholderRepo = 'OWNER/REPO';

  /// The automatic check on a return to the foreground runs at most this often.
  static const throttle = Duration(hours: 6);

  /// A cold launch checks sooner (24 unauthenticated requests a day, far below GitHub's 60 an hour).
  static const launchThrottle = Duration(hours: 1);

  /// "Later" keeps a known update off screen this long.
  static const snooze = Duration(hours: 6);

  /// The SideStore source files of the iOS releases.
  static const sideStoreBase = 'https://raw.githubusercontent.com/yorinapp/yorin-ios/main/sidestore/';

  static bool isConfigured(String repo) => repo.trim().isNotEmpty && repo != placeholderRepo;

  static Uri? releasesUri(String repo) => Uri.tryParse('https://api.github.com/repos/$repo/releases?per_page=20');
}

/// A file attached to a release.
class ReleaseAsset {
  const ReleaseAsset({required this.name, required this.downloadUrl});

  factory ReleaseAsset.fromJson(Map<String, Object?> json) =>
      ReleaseAsset(name: json['name'] as String? ?? '', downloadUrl: json['browser_download_url'] as String? ?? '');

  final String name;
  final String downloadUrl;

  Map<String, Object?> toJson() => {'name': name, 'browser_download_url': downloadUrl};
}

/// A GitHub release, as `GET /repos/{owner}/{repo}/releases` lists it.
class GitHubRelease {
  const GitHubRelease({
    required this.tagName,
    this.name,
    this.body,
    this.draft = false,
    this.prerelease = false,
    this.htmlUrl,
    this.publishedAt,
    this.assets = const [],
  });

  factory GitHubRelease.fromJson(Map<String, Object?> json) => GitHubRelease(
    tagName: json['tag_name'] as String? ?? '',
    name: json['name'] as String?,
    body: json['body'] as String?,
    draft: json['draft'] as bool? ?? false,
    prerelease: json['prerelease'] as bool? ?? false,
    htmlUrl: json['html_url'] as String?,
    publishedAt: DateTime.tryParse(json['published_at'] as String? ?? ''),
    assets: [
      for (final a in (json['assets'] as List<Object?>? ?? const []))
        if (a is Map<String, Object?>) ReleaseAsset.fromJson(a),
    ],
  );

  final String tagName;
  final String? name;
  final String? body;
  final bool draft;
  final bool prerelease;
  final String? htmlUrl;
  final DateTime? publishedAt;
  final List<ReleaseAsset> assets;

  Map<String, Object?> toJson() => {
    'tag_name': tagName,
    'name': name,
    'body': body,
    'draft': draft,
    'prerelease': prerelease,
    'html_url': htmlUrl,
    'published_at': publishedAt?.toUtc().toIso8601String(),
    'assets': [for (final a in assets) a.toJson()],
  };

  static List<GitHubRelease> decodeList(String text) {
    final json = jsonDecode(text);
    if (json is! List) throw const FormatException('The release list is not a list.');
    return [
      for (final r in json)
        if (r is Map<String, Object?>) GitHubRelease.fromJson(r),
    ];
  }
}

/// An update this build can install: the release and this build's own asset in it.
class AppUpdate {
  const AppUpdate({required this.release, required this.asset, this.installAsset, required this.notes});

  factory AppUpdate.fromJson(Map<String, Object?> json) => AppUpdate(
    release: GitHubRelease.fromJson(json['release'] as Map<String, Object?>),
    asset: ReleaseAsset.fromJson(json['asset'] as Map<String, Object?>),
    installAsset: json['installAsset'] is Map<String, Object?>
        ? ReleaseAsset.fromJson(json['installAsset'] as Map<String, Object?>)
        : null,
    notes: json['notes'] as String? ?? '',
  );

  final GitHubRelease release;

  /// This build's asset, which identifies the variant.
  final ReleaseAsset asset;

  /// iOS: the same IPA named `<bundle id>.ipa`, which SideStore's `install?url=` needs.
  final ReleaseAsset? installAsset;

  /// The notes of every newer release carrying this build's asset, newest first.
  final String notes;

  String get tag => release.tagName;
  int get build => UpdateRules.build(tag) ?? 0;

  /// "0.21.4 (52)" from the tag `v0.21.4-52`.
  String get displayVersion {
    final version = UpdateRules.marketingVersion(tag);
    return version == null ? tag : '$version ($build)';
  }

  String encode() => jsonEncode(toJson());

  Map<String, Object?> toJson() => {
    'release': release.toJson(),
    'asset': asset.toJson(),
    'installAsset': installAsset?.toJson(),
    'notes': notes,
  };

  static AppUpdate? decode(String text) {
    if (text.isEmpty) return null;
    try {
      return AppUpdate.fromJson(jsonDecode(text) as Map<String, Object?>);
    } catch (_) {
      return null;
    }
  }
}

/// Which file of a release this build installs.
typedef AssetMatcher = bool Function(String assetName);

abstract final class UpdateVariant {
  static const friendsBundleIdIos = 'app.yorin.ios.friends';
  static const friendsApplicationIdAndroid = 'app.yorin.friends';

  /// iOS: `Yorin-Friends.ipa` for the Friends bundle id, `Yorin.ipa` otherwise.
  static String iosAssetName(String bundleId) => bundleId == friendsBundleIdIos ? 'Yorin-Friends.ipa' : 'Yorin.ipa';

  /// The matcher for [platform] (`ios`, `android`, or anything else for the desktop installers).
  static AssetMatcher matcher({required String platform, required String bundleId, required bool social}) {
    switch (platform) {
      case 'ios':
        final name = iosAssetName(bundleId);
        return (asset) => asset == name;
      case 'android':
        // `Yorin*.apk` and `Yorin-Friends*.apk`: the plain build must not take the Friends file.
        return (asset) {
          final lower = asset.toLowerCase();
          if (!lower.endsWith('.apk')) return false;
          final friends = lower.startsWith('yorin-friends') || lower.startsWith('yorinfriends');
          return lower.startsWith('yorin') && friends == social;
        };
      default:
        return (asset) => false;
    }
  }

  /// This variant's SideStore source: `Yorin-Friends.ipa` to `.../sidestore/yorin-friends.json`.
  static Uri? sideStoreSource(String assetName, {String? source, String base = UpdateConfig.sideStoreBase}) {
    final slug = source ?? assetName.toLowerCase().replaceAll('.ipa', '');
    return Uri.tryParse('$base$slug.json');
  }
}

/// The URLs "Install with SideStore" tries, in order: SideStore, AltStore, then the release page.
abstract final class SideStoreLink {
  static final _unreserved = RegExp(r'[A-Za-z0-9\-._~]');

  /// Everything but unreserved characters is escaped, so the download URL's own `?`, `&` and `=` stay inside.
  static String _escape(String text) => [
    for (final unit in utf8.encode(text))
      _unreserved.hasMatch(String.fromCharCode(unit)) ? String.fromCharCode(unit) : '%${unit.toRadixString(16).toUpperCase().padLeft(2, '0')}',
  ].join();

  static Uri link(String scheme, String action, String url) => Uri.parse('$scheme://$action?url=${_escape(url)}');

  static List<Uri> candidates(AppUpdate update) {
    final page = Uri.tryParse(update.release.htmlUrl ?? update.asset.downloadUrl);
    final install = update.installAsset;
    // Without the `<bundle id>.ipa` copy (an older release) only the release page is offered.
    if (install == null) return [?page];
    return [link('sidestore', 'install', install.downloadUrl), link('altstore', 'install', install.downloadUrl), ?page];
  }

  static List<Uri> sourceCandidates(Uri source) => [
    link('sidestore', 'source', source.toString()),
    link('altstore', 'source', source.toString()),
    source,
  ];
}

abstract final class UpdateRules {
  static final _tag = RegExp(r'^v(.+?)-(\d+)$');
  static final _nightly = RegExp(r'^nightly-(\d{2})(\d{2})(\d{2})(\d{2})(?:-(\d+))?$');

  static String tag(String marketingVersion, int build) => 'v$marketingVersion-$build';

  /// The build number in [tag], or null when the tag does not follow the convention. A nightly tag is a date and
  /// the build of the day: `nightly-20261209` is 26120901, `-2` is 26120902.
  static int? build(String tag) {
    final text = tag.trim();
    final nightly = _nightly.firstMatch(text);
    if (nightly != null) {
      final year = int.parse(nightly[2]!), month = int.parse(nightly[3]!), day = int.parse(nightly[4]!);
      final sequence = nightly[5] == null ? 1 : int.parse(nightly[5]!);
      return year * 1000000 + month * 10000 + day * 100 + sequence;
    }
    final match = _tag.firstMatch(text);
    return match == null ? null : int.parse(match[2]!);
  }

  static String? marketingVersion(String tag) => _tag.firstMatch(tag.trim())?[1];

  static bool isNewer(String tag, int installedBuild) {
    final b = build(tag);
    return b != null && b > installedBuild;
  }

  /// Published (not draft, not pre-release), newer, and carrying a matching asset, newest first.
  static List<(GitHubRelease, ReleaseAsset)> candidates(
    List<GitHubRelease> releases, {
    required AssetMatcher matches,
    required int installedBuild,
  }) {
    final found = <(GitHubRelease, ReleaseAsset)>[];
    for (final release in releases) {
      if (release.draft || release.prerelease || !isNewer(release.tagName, installedBuild)) continue;
      for (final asset in release.assets) {
        if (matches(asset.name)) {
          found.add((release, asset));
          break;
        }
      }
    }
    found.sort((a, b) => (build(b.$1.tagName) ?? 0).compareTo(build(a.$1.tagName) ?? 0));
    return found;
  }

  /// The newest qualifying release, unless its tag was skipped: skipping hides only that tag.
  static AppUpdate? pick(
    List<GitHubRelease> releases, {
    required AssetMatcher matches,
    required int installedBuild,
    String? installAssetName,
    Set<String> skipped = const {},
  }) {
    final newer = candidates(releases, matches: matches, installedBuild: installedBuild);
    if (newer.isEmpty) return null;
    final (release, asset) = newer.first;
    if (skipped.contains(release.tagName)) return null;
    ReleaseAsset? install;
    for (final a in release.assets) {
      if (installAssetName != null && a.name == installAssetName) install = a;
    }
    return AppUpdate(
      release: release,
      asset: asset,
      installAsset: install,
      notes: combinedNotes([for (final (r, _) in newer) r]),
    );
  }

  static String combinedNotes(List<GitHubRelease> newestFirst) {
    if (newestFirst.length <= 1) return newestFirst.isEmpty ? '' : newestFirst.first.body ?? '';
    return newestFirst.map((r) => '### ${r.tagName}\n${r.body ?? ''}').join('\n\n');
  }

  /// Whether an automatic check is due: always when forced, never when switched off, otherwise at most once per
  /// [throttle]. A clock set back counts as due.
  static bool shouldCheck({
    required DateTime now,
    required DateTime? lastCheck,
    required bool force,
    required bool automaticEnabled,
    Duration throttle = UpdateConfig.throttle,
  }) {
    if (force) return true;
    if (!automaticEnabled) return false;
    if (lastCheck == null) return true;
    return now.difference(lastCheck) >= throttle || now.isBefore(lastCheck);
  }

  /// Whether a known update may show without being asked for: newer than this build, not skipped, and not put off
  /// with "Later" (a snooze left by a clock set back does not count).
  static bool shouldPresent(
    AppUpdate update, {
    required int installedBuild,
    required Set<String> skipped,
    required DateTime? snoozedUntil,
    required DateTime now,
    Duration snooze = UpdateConfig.snooze,
  }) {
    if (update.build <= installedBuild || skipped.contains(update.tag)) return false;
    if (snoozedUntil == null) return true;
    return !now.isBefore(snoozedUntil) || snoozedUntil.difference(now) > snooze;
  }
}

/// A block of GitHub release notes (iOS `ReleaseNotesBlock`): headings, bullet items and paragraphs.
sealed class ReleaseNotesBlock {
  const ReleaseNotesBlock();

  static List<ReleaseNotesBlock> parse(String markdown) {
    final blocks = <ReleaseNotesBlock>[];
    final paragraph = <String>[];
    void flush() {
      if (paragraph.isNotEmpty) {
        blocks.add(NotesParagraph(paragraph.join(' ')));
        paragraph.clear();
      }
    }

    for (final raw in markdown.replaceAll('\r\n', '\n').split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) {
        flush();
      } else if (line.startsWith('#')) {
        flush();
        final level = line.length - line.replaceFirst(RegExp('^#+'), '').length;
        blocks.add(NotesHeading(level, line.substring(level).trim()));
      } else if (line.startsWith('- ') || line.startsWith('* ') || line.startsWith('+ ')) {
        flush();
        blocks.add(NotesBullet(line.substring(2)));
      } else {
        paragraph.add(line);
      }
    }
    flush();
    return blocks;
  }
}

class NotesHeading extends ReleaseNotesBlock {
  const NotesHeading(this.level, this.text);
  final int level;
  final String text;
}

class NotesBullet extends ReleaseNotesBlock {
  const NotesBullet(this.text);
  final String text;
}

class NotesParagraph extends ReleaseNotesBlock {
  const NotesParagraph(this.text);
  final String text;
}
