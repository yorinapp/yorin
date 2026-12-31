/// A GitHub repository whose index sits where no fixed guess looks (desktop `publishedBranch`): in the `gh-pages`
/// branch's root or one folder down (`generic/sources.json`, `0.8/versioning.json`), or in the newest `plugins/v…`
/// branch (`.dist/plugins.min.json`, LNReader). Asks the GitHub API for the listings: at most four folders.
library;

import 'dart:convert';

import 'repo_page_resolver.dart';

const _indexFiles = [
  'index.min.json',
  'index.json',
  'sources.json',
  'versioning.json',
  'plugins.min.json',
  'main.json',
  'marketplace.json',
];

/// `gh-pages` folders that hold assets, never an index.
final _assetFolder = RegExp(
  r'^(\.|icons?$|assets?$|images?$|sources$|static$|_)',
  caseSensitive: false,
);

typedef _Entry = ({String name, bool dir});

Object? _json(String? body) {
  try {
    return body == null ? null : jsonDecode(body);
  } on FormatException {
    return null;
  }
}

List<_Entry> _listing(String? body) {
  final v = _json(body);
  if (v is! List) return const [];
  return [
    for (final e in v)
      if (e case {'name': final String name, 'type': final String type})
        (name: name, dir: type == 'dir'),
  ];
}

Future<PageHit?> publishedBranchIndex({
  required String owner,
  required String repo,
  required String Function(String branch) raw,
  required PageFetch get,
  required Future<PageHit?> Function(Iterable<Future<PageHit?>> jobs) first,
}) async {
  final api = 'https://api.github.com/repos/$owner/$repo';
  // The API, else GitHub's own tree page (the API allows 60 requests an hour without a sign-in).
  Future<List<_Entry>> entriesAt(String path) async {
    final q = path.isEmpty
        ? ''
        : '/${path.split('/').map(Uri.encodeComponent).join('/')}';
    final viaApi = _listing(await get('$api/contents$q?ref=gh-pages'));
    if (viaApi.isNotEmpty) return viaApi;
    final page =
        await get('https://github.com/$owner/$repo/tree/gh-pages$q') ?? '';
    final seen = <String, bool>{
      for (final m in RegExp(
        r'"name":"([^"]+)","path":"[^"]*","contentType":"(file|directory)"',
      ).allMatches(page))
        m.group(1)!: m.group(2) == 'directory',
    };
    return [for (final e in seen.entries) (name: e.key, dir: e.value)];
  }

  String? indexIn(List<_Entry> entries) => _indexFiles
      .where((n) => entries.any((e) => !e.dir && e.name == n))
      .firstOrNull;
  Future<PageHit?> probe(String branch, String path) async {
    final url = '${raw(branch)}$path';
    return RepoPageResolver.judge(url, await get(url));
  }

  final root = await entriesAt('');
  final top = indexIn(root);
  final atRoot = top == null ? null : await probe('gh-pages', top);
  if (atRoot != null) return atRoot;
  final folders = root
      .where((e) => e.dir && !_assetFolder.hasMatch(e.name))
      .take(4);
  final inFolder = await first(
    folders.map((d) async {
      final file = indexIn(await entriesAt(d.name));
      return file == null ? null : probe('gh-pages', '${d.name}/$file');
    }),
  );
  if (inFolder != null) return inFolder;

  // A rate-limit answer is no list.
  final listed = _json(await get('$api/branches?per_page=100'));
  var names = [
    if (listed is List)
      for (final b in listed)
        if (b case {'name': final String name}) name,
  ];
  if (names.isEmpty) {
    final page = await get(
      'https://github.com/$owner/$repo/branches/all?query=plugins%2Fv',
    );
    names = RegExp(r'plugins/v\d+(?:\.\d+)*')
        .allMatches(page ?? '')
        .map((m) => m.group(0)!)
        .toSet()
        .toList();
  }
  final versioned = names.where(RegExp(r'^plugins/v\d+(\.\d+)*$').hasMatch);
  if (versioned.isEmpty) return null;
  final newest = versioned.reduce(
    (a, b) => _compareVersions(a, b) >= 0 ? a : b,
  );
  return probe(newest, '.dist/plugins.min.json');
}

int _compareVersions(String a, String b) {
  List<int> parts(String s) => [
    for (final n in s.split('/v').last.split('.')) int.tryParse(n) ?? 0,
  ];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < x.length || i < y.length; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}
