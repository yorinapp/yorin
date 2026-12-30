/// The restore merges that run outside the database: the Binge queue (7704), manga source repos
/// (`ShioriExtras.mangaRepos`, field 7) and CloudStream repositories (7705). Pure functions, checked against
/// `contracts/fixtures/backup/manga_repos_cases.json` and `cloudstream_cases.json`. No Flutter imports.
library;

import 'backup.dart';

/// A restore keeps the union of both queues: the device's own first, in its order, then the backup's others in
/// theirs. A count fills in only where the device has none (iOS `BackupQueueEntry.merged`).
List<BackupQueueEntry> mergeBingeQueue({
  required List<BackupQueueEntry> local,
  required List<BackupQueueEntry> backup,
}) {
  final result = [...local];
  final index = <String, int>{};
  for (var i = 0; i < result.length; i++) {
    index['${result[i].source}\n${result[i].url}'] = i;
  }
  for (final entry in backup) {
    if (entry.url.isEmpty) continue;
    final key = '${entry.source}\n${entry.url}';
    final position = index[key];
    if (position != null) {
      final mine = result[position];
      if (mine.dailyCount < 1 && entry.dailyCount >= 1) {
        result[position] = BackupQueueEntry(
          source: mine.source,
          url: mine.url,
          dailyCount: entry.dailyCount,
        );
      }
    } else {
      index[key] = result.length;
      result.add(entry);
    }
  }
  return result;
}

/// The setup-key URL normalisation (`contracts/fixtures/sync/README.md`, "URL normalisation"; iOS
/// `SetupURL.normalize`): trimmed, scheme and host lowercased, user info, default port, fragment, empty query and
/// trailing slashes dropped. Null when [input] isn't `<scheme>://<authority>…`.
String? normalizeSetupUrl(String input) {
  final text = input.trim();
  final separator = text.indexOf('://');
  if (separator < 0) return null;
  final scheme = text.substring(0, separator).toLowerCase();
  if (scheme.isEmpty || !RegExp(r'^[a-z0-9+\-.]+$').hasMatch(scheme)) {
    return null;
  }
  var rest = text.substring(separator + 3);
  final hash = rest.indexOf('#');
  if (hash >= 0) rest = rest.substring(0, hash);
  var query = '';
  final mark = rest.indexOf('?');
  if (mark >= 0) {
    query = rest.substring(mark + 1);
    rest = rest.substring(0, mark);
  }
  var authority = rest;
  var path = '';
  final slash = rest.indexOf('/');
  if (slash >= 0) {
    authority = rest.substring(0, slash);
    path = rest.substring(slash);
  }
  final at = authority.lastIndexOf('@');
  if (at >= 0) authority = authority.substring(at + 1);
  authority = authority.toLowerCase();
  var host = authority;
  var port = '';
  final colon = authority.lastIndexOf(':');
  if (colon >= 0 && !authority.substring(colon).contains(']')) {
    host = authority.substring(0, colon);
    port = authority.substring(colon + 1);
  }
  if (host.isEmpty) return null;
  if ((scheme == 'https' && port == '443') ||
      (scheme == 'http' && port == '80')) {
    port = '';
  }
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  final out = StringBuffer('$scheme://$host');
  if (port.isNotEmpty) out.write(':$port');
  out.write(path);
  if (query.isNotEmpty) out.write('?$query');
  return out.toString();
}

/// The key manga repos match on: the normalised URL, or the trimmed text when it doesn't parse (iOS
/// `MangaRepoBackup.restore`).
String mangaRepoKey(String url) => normalizeSetupUrl(url) ?? url.trim();

/// A manga source repo the device has, by kind.
typedef LocalMangaRepo = ({String url, String kind});

/// What a restore does with a backup's repos: [added] go to the lists of their kinds, [kept] are kept unrun.
/// An older backup's layout read as today's (`contracts/fixtures/backup/repo_layout_cases.json`, `lift`): field 4
/// rows of a shim kind (an older build of this app wrote them there) follow the field 7 rows as manga repos and are
/// no media repos. This app keeps both in `media_source_repo`, so the restore stores them the same either way.
({List<BackupMangaSourceRepo> mangaRepos, List<BackupMediaSourceRepo> mediaSourceRepos}) liftMangaRepos(
  List<BackupMangaSourceRepo> mangaRepos,
  List<BackupMediaSourceRepo> mediaSourceRepos,
) {
  bool shim(BackupMediaSourceRepo r) => BackupMangaSourceRepo.shimKinds.contains(r.kind);
  return (
    mangaRepos: [
      ...mangaRepos,
      for (final r in mediaSourceRepos.where(shim)) BackupMangaSourceRepo(url: r.url, name: r.name, kind: r.kind),
    ],
    mediaSourceRepos: [...mediaSourceRepos.where((r) => !shim(r))],
  );
}

typedef MangaReposMerged = ({List<BackupMangaSourceRepo> added, List<BackupMangaSourceRepo> kept});

/// The repos of [backup] for a device that has [local] (kept rows included) and runs the kinds in [runs], in backup
/// order, with their URL trimmed. A repo is skipped when its URL is empty or its key (the normalised URL) matches one
/// already there under any kind, or one before it: one address is one repo, the first row wins. The rest are `added`
/// when their kind is run here, else `kept`. Nothing is removed (iOS `BackupMangaSourceRepo.merge`,
/// `contracts/fixtures/backup/manga_repos_cases.json`).
MangaReposMerged mangaReposMerge(
  List<BackupMangaSourceRepo> backup, {
  required List<LocalMangaRepo> local,
  required Set<String> runs,
  String Function(String url) key = mangaRepoKey,
}) {
  final seen = {for (final repo in local) key(repo.url)};
  final added = <BackupMangaSourceRepo>[];
  final kept = <BackupMangaSourceRepo>[];
  for (final repo in backup) {
    final url = repo.url.trim();
    if (url.isEmpty || !seen.add(key(url))) continue;
    (runs.contains(repo.kind) ? added : kept).add(
      BackupMangaSourceRepo(url: url, name: repo.name, kind: repo.kind),
    );
  }
  return (added: added, kept: kept);
}

/// The repos of [backup] to add to the lists this device runs ([mangaReposMerge]'s `added`).
List<BackupMangaSourceRepo> mangaReposToRestore(
  List<BackupMangaSourceRepo> backup, {
  required List<LocalMangaRepo> local,
  required Set<String> runs,
  String Function(String url) key = mangaRepoKey,
}) =>
    mangaReposMerge(backup, local: local, runs: runs, key: key).added;

/// [repos] with each address once (by [key]), the first row kept: a repo held in two stores is one row.
List<BackupMangaSourceRepo> distinctMangaRepos(
  List<BackupMangaSourceRepo> repos, {
  String Function(String url) key = mangaRepoKey,
}) {
  final seen = <String>{};
  return [for (final r in repos) if (seen.add(key(r.url))) r];
}

/// An extension of a saved CloudStream repository; [installed] when the add-on has it (or should install it).
class CloudStreamExtensionState {
  const CloudStreamExtensionState({
    required this.internalName,
    this.name = '',
    this.installed = false,
  });

  final String internalName;
  final String name;
  final bool installed;

  CloudStreamExtensionState markedInstalled() => CloudStreamExtensionState(
    internalName: internalName,
    name: name,
    installed: true,
  );

  @override
  bool operator ==(Object other) =>
      other is CloudStreamExtensionState &&
      other.internalName == internalName &&
      other.name == name &&
      other.installed == installed;

  @override
  int get hashCode => Object.hash(internalName, name, installed);

  @override
  String toString() =>
      'CloudStreamExtensionState($internalName, installed: $installed)';
}

/// A CloudStream repository saved on the device (Android's `CloudStreamRepo`).
class CloudStreamRepoState {
  const CloudStreamRepoState({
    required this.url,
    this.name = '',
    this.extensions = const [],
  });

  final String url;
  final String name;
  final List<CloudStreamExtensionState> extensions;

  /// The internal names of the installed extensions, in list order.
  List<String> get installed => [
    for (final e in extensions)
      if (e.installed) e.internalName,
  ];

  @override
  String toString() => 'CloudStreamRepoState($url, $name, $installed)';
}

/// What a device's saved CloudStream repositories put in a backup (top-level 7705): every repository with only
/// its installed extensions (Android `CloudStreamBackup.toBackup`). iOS never writes 7705.
List<BackupCloudStreamRepo> cloudStreamReposToBackup(
  List<CloudStreamRepoState> repos,
) => [
  for (final repo in repos)
    BackupCloudStreamRepo(
      url: repo.url,
      name: repo.name,
      extensions: [
        for (final e in repo.extensions)
          if (e.installed)
            BackupCloudStreamExtension(
              internalName: e.internalName,
              name: e.name,
            ),
      ],
    ),
];

/// Whether [url] is an http(s) address with a host, and not a `cloudstreamrepo://` link.
bool _isHttpUrl(String url) {
  if (url.toLowerCase().startsWith('cloudstreamrepo:')) return false;
  final uri = Uri.tryParse(url);
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty &&
      !url.contains(' ');
}

/// [local] with [backup] merged in, a union (Android `CloudStreamBackup.merge`): a repository whose URL (trimmed)
/// is already here keeps its place and name, and the backup's extensions are marked installed (listed ones) or
/// added (unlisted ones). Other repositories are appended in backup order. URLs that aren't http(s) and empty
/// internal names are skipped. Nothing is removed.
List<CloudStreamRepoState> mergeCloudStreamRepos({
  required List<CloudStreamRepoState> local,
  required List<BackupCloudStreamRepo> backup,
}) {
  final result = [...local];
  for (final entry in backup) {
    final url = entry.url.trim();
    if (!_isHttpUrl(url)) continue;
    final index = result.indexWhere((r) => r.url == url);
    final repo = index >= 0
        ? result[index]
        : CloudStreamRepoState(url: url, name: entry.name);
    final extensions = [...repo.extensions];
    for (final e in entry.extensions) {
      final internalName = e.internalName.trim();
      if (internalName.isEmpty) continue;
      final at = extensions.indexWhere((x) => x.internalName == internalName);
      if (at < 0) {
        extensions.add(
          CloudStreamExtensionState(
            internalName: internalName,
            name: e.name.trim().isEmpty ? internalName : e.name,
            installed: true,
          ),
        );
      } else if (!extensions[at].installed) {
        extensions[at] = extensions[at].markedInstalled();
      }
    }
    final merged = CloudStreamRepoState(
      url: repo.url,
      name: repo.name,
      extensions: extensions,
    );
    if (index >= 0) {
      result[index] = merged;
    } else {
      result.add(merged);
    }
  }
  return result;
}
