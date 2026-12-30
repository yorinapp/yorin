/// What the Add sheet does to a pasted address before reading it (iOS `MediaRepoInput.normalize`,
/// MangaCore `RepositorySiblings`, `AppModel.repositoryLabel`). Pure: the sheet does the probing.
library;

import 'source_links.dart';

/// iOS `MediaRepoInput.normalize`: trimmed, `https://` added when there is no scheme, http(s) only, with a host
/// that has a dot. Null otherwise.
Uri? normalizeRepoAddress(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty || trimmed.contains(' ')) return null;
  final withScheme = trimmed.contains('://') ? trimmed : 'https://$trimmed';
  final url = Uri.tryParse(withScheme);
  if (url == null) return null;
  final scheme = url.scheme.toLowerCase();
  if (scheme != 'https' && scheme != 'http') return null;
  if (!url.host.contains('.')) return null;
  return url;
}

/// iOS `AppModel.repositoryLabel`: a short name for a repository address. The GitHub repository for
/// raw.githubusercontent links, the account for github.io pages, else the host without `www.`.
String repositoryLabel(Uri url) {
  final host = url.host.isEmpty ? url.toString() : url.host;
  final parts = url.pathSegments.where((s) => s.isNotEmpty).toList();
  if (host == 'raw.githubusercontent.com' && parts.length >= 2) return parts[1];
  if (host.endsWith('.github.io')) return host.substring(0, host.length - '.github.io'.length);
  return host.startsWith('www.') ? host.substring(4) : host;
}

/// One kind of repository to look for, with the addresses to try in order (the first that answers wins).
class SiblingCandidate {
  const SiblingCandidate(this.kind, this.urls);
  final SourceLinkKind kind;
  final List<Uri> urls;

  @override
  bool operator ==(Object other) =>
      other is SiblingCandidate && other.kind == kind && other.urls.length == urls.length && _same(other.urls, urls);

  static bool _same(List<Uri> a, List<Uri> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(kind, Object.hashAll(urls));

  @override
  String toString() => 'SiblingCandidate($kind, $urls)';
}

/// A `github.com/<owner>/<repo>` page link.
class GitHubRepo {
  const GitHubRepo({required this.owner, required this.repo, this.branch, this.path = ''});
  final String owner;
  final String repo;

  /// The branch of a `/tree/<branch>` link; null for the repository's front page.
  final String? branch;

  /// The folder under the branch, without slashes at the ends.
  final String path;
}

/// MangaCore `RepositorySiblings`: a repository link often has siblings. A repo that publishes `index.json` for manga
/// extensions usually also publishes `index.min.json` (Aidoku), `media.json` and `plugins.json` beside it.
abstract final class RepositorySiblings {
  /// The index file names of each repository kind, preferred first, in the order kinds are offered.
  static const indexFiles = <(SourceLinkKind, List<String>)>[
    (SourceLinkKind.mangaRepo, ['index.json']),
    (SourceLinkKind.aidokuList, ['index.min.json']),
    (SourceLinkKind.mediaRepo, ['media.json']),
    (SourceLinkKind.novelRepo, ['plugins.json', 'plugins.min.json']),
  ];

  /// Mihon's protobuf store index (`index.pb`, `MihonStoreIndex`): many Mihon repositories publish only this file.
  /// Probed on repository pages and raw folders after the other kinds; when it answers it names the repository (its
  /// `index.json`, if any, is the same store in JSON).
  static const mihonStoreFile = 'index.pb';

  /// The default branch is `HEAD` in a raw link; a branch named `repo` is where many index-only repos keep theirs.
  static const rawBranches = ['HEAD', 'repo'];

  static const _reservedOwners = {
    'orgs', 'settings', 'marketplace', 'topics', 'sponsors', 'features', 'about', 'login', 'pricing', 'search', //
    'explore', 'notifications', 'pulls', 'issues', 'apps',
  };

  /// The kind whose index file is [name] (case-insensitive).
  static SourceLinkKind? kindOfIndexFile(String name) {
    final lower = name.toLowerCase();
    for (final (kind, names) in indexFiles) {
      if (names.contains(lower)) return kind;
    }
    return null;
  }

  /// The other kinds' index files in the same folder as [url], when [url] itself is an index file; empty otherwise.
  static List<SiblingCandidate> siblingsOf(Uri url) {
    final segments = url.pathSegments;
    if (segments.isEmpty) return const [];
    final kind = kindOfIndexFile(segments.last);
    if (kind == null) return const [];
    final folder = url.replace(pathSegments: segments.sublist(0, segments.length - 1), query: null, fragment: null);
    return [
      for (final (other, names) in indexFiles)
        if (other != kind) SiblingCandidate(other, [for (final n in names) _child(folder, n)]),
    ];
  }

  static Uri _child(Uri folder, String name) {
    final base = folder.toString();
    return Uri.parse(base.endsWith('/') ? '$base$name' : '$base/$name');
  }

  /// Every kind's index files for a GitHub repository page: on its default branch (`HEAD`) and on a branch named
  /// `repo`, or on the branch and folder the link names. Empty when [url] is not such a page.
  ///
  /// A raw GitHub folder (`raw.githubusercontent.com/<owner>/<repo>/<branch>[/folder]`) gets the same files in that
  /// folder. Mihon's `index.pb` comes last, as [SourceLinkKind.unsupported] (an APK repository).
  static List<SiblingCandidate> candidatesForGitHubPage(Uri url) {
    final repo = githubRepo(url);
    final List<String> bases;
    if (repo != null) {
      final branch = repo.branch;
      bases = branch != null ? [_rawBase(repo, branch)] : [for (final b in rawBranches) _rawBase(repo, b)];
    } else if (rawFolder(url) case final folder?) {
      bases = [folder];
    } else {
      return const [];
    }
    return [
      for (final (kind, names) in [
        ...indexFiles,
        (SourceLinkKind.unsupported, const [mihonStoreFile]),
      ])
        SiblingCandidate(kind, [
          for (final base in bases)
            for (final n in names) Uri.parse('$base$n'),
        ]),
    ];
  }

  /// `https://raw.githubusercontent.com/<owner>/<repo>/<branch>[/folder]/` for a raw folder link; null for a file (its
  /// last part has a dot) or another host.
  static String? rawFolder(Uri url) {
    if (url.host.toLowerCase() != 'raw.githubusercontent.com') return null;
    final parts = url.path.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.length < 3 || (parts.length > 3 && parts.last.contains('.'))) return null;
    return 'https://raw.githubusercontent.com/${parts.join('/')}/';
  }

  /// `github.com/<owner>/<repo>[/tree/<branch>[/folder]]` as its parts; null for other addresses, a file link
  /// (`/blob/…`, see [rawUrlForGitHubBlob]) or GitHub's own pages.
  static GitHubRepo? githubRepo(Uri url) {
    final host = url.host.toLowerCase();
    if (host != 'github.com' && host != 'www.github.com') return null;
    final parts = url.path.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.length < 2 || _reservedOwners.contains(parts[0].toLowerCase())) return null;
    final repo = parts[1].endsWith('.git') ? parts[1].substring(0, parts[1].length - 4) : parts[1];
    if (repo.isEmpty) return null;
    if (parts.length == 2) return GitHubRepo(owner: parts[0], repo: repo);
    if (parts[2] != 'tree' || parts.length < 4) return null;
    return GitHubRepo(owner: parts[0], repo: repo, branch: parts[3], path: parts.skip(4).join('/'));
  }

  /// The raw file behind a `github.com/<owner>/<repo>/blob/<branch>/<path>` link, so the file link can be read.
  static Uri? rawUrlForGitHubBlob(Uri url) {
    final host = url.host.toLowerCase();
    if (host != 'github.com' && host != 'www.github.com') return null;
    final parts = url.path.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.length < 5 || parts[2] != 'blob' || _reservedOwners.contains(parts[0].toLowerCase())) return null;
    return Uri.tryParse('https://raw.githubusercontent.com/${parts[0]}/${parts[1]}/${parts[3]}/${parts.skip(4).join('/')}');
  }

  static String _rawBase(GitHubRepo repo, String branch) {
    var base = 'https://raw.githubusercontent.com/${repo.owner}/${repo.repo}/$branch/';
    if (repo.path.isNotEmpty) base += '${repo.path}/';
    return base;
  }
}
