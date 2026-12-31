/// Finds the index behind a pasted page (iOS `RepoPageResolver`, desktop `resolveLink`; the cases are
/// `contracts/fixtures/sources/format-links.json`, `pages`). A Pages-site folder is asked for its index files; a GitHub,
/// GitLab or Codeberg repository page asks its raw files, Pages site, the forge API's project site, the README and the
/// latest release (a `.jar` asset is a Kotatsu parsers file). At most [RepoPageResolver.maxRequests] addresses, in
/// parallel; an answer of 403 or 429 only leaves less to go on.
library;

import 'dart:convert';

import 'repo_branch_index.dart';
import 'source_formats.dart';

/// What a pasted page leads to: the index file inside it, or a message.
sealed class PageHit {
  const PageHit();
}

class PageIndex extends PageHit {
  const PageIndex(this.format, this.url, this.body);
  final String format;
  final String url;
  final String body;
}

class PageNotice extends PageHit {
  const PageNotice(this.message);
  final String message;
}

/// The words shown for what is no source repository (the same on every platform, in the shared fixture).
abstract final class SourceNotices {
  static const noIndex =
      "That page isn't a source repository: Yorin found no index on it. "
      "Paste the repository's index link (the .json file) instead.";
  static const kotatsuSites =
      'That is a list of Kotatsu sites, not a parsers file. '
      'Paste a Kotatsu parsers link: the .jar file, or the GitHub page of the parsers.';
  static const kotatsuCatalog =
      'That is a catalog of Kotatsu parser repositories, not one repository. '
      'Open one of them and paste its link.';
  static const kotatsuNoFile =
      'That repository publishes no parsers file Yorin can install. '
      'Paste a link to a Kotatsu parsers .jar file instead.';
  static const kotatsuTsuki =
      "That repository's parsers are built for Usagi (Tsuki), which Yorin can't run. "
      'Paste a link to a Kotatsu parsers .jar file instead.';
  static const addonList =
      'That page lists several add-ons, not one. '
      'Open the add-on you want and paste its manifest link.';

  /// A JSON body that is a Kotatsu list of sites or a catalog of parser repositories.
  static String? forBody(String? body) {
    if (body == null) return null;
    final Object? v;
    try {
      v = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (v is! Map) return null;
    if (v['repos'] is List && v.containsKey('generatedAt')) {
      return kotatsuCatalog;
    }
    if (v['sites'] is List && !v.containsKey('sources')) return kotatsuSites;
    return null;
  }
}

typedef PageFetch = Future<String?> Function(String url);

abstract final class RepoPageResolver {
  static const maxRequests = 32;

  static const _folderFiles = [
    'versioning.json',
    'sources.json',
    'runners.json',
    'index.json',
    'index.min.json',
    'manifest.json',
    'marketplace.json',
    'Marketplace/Main.json',
    'marketplace/main.json',
    'repo.json',
    'plugins.min.json',
  ];

  static final _forgePattern = RegExp(
    r'^https?://(?:www\.)?(github\.com|gitlab\.com|codeberg\.org|codefloe\.com)/([^/?#]+)/([^/?#]+?)(?:\.git)?/?(?:[?#].*)?$',
    caseSensitive: false,
  );

  static ({
    String owner,
    String repo,
    String head,
    String Function(String) raw,
    String pages,
    String api,
    String release,
    String siteKey,
  })?
  _forge(String link) {
    final m = _forgePattern.firstMatch(link.trim());
    if (m == null) return null;
    final owner = m.group(2)!, repo = m.group(3)!, lower = owner.toLowerCase();
    switch (m.group(1)!.toLowerCase()) {
      case 'github.com':
        return (
          owner: owner,
          repo: repo,
          head: 'HEAD',
          raw: (b) => 'https://raw.githubusercontent.com/$owner/$repo/$b/',
          pages: 'https://$lower.github.io/$repo',
          api: 'https://api.github.com/repos/$owner/$repo',
          release: 'https://api.github.com/repos/$owner/$repo/releases/latest',
          siteKey: 'homepage',
        );
      case 'gitlab.com':
        return (
          owner: owner,
          repo: repo,
          head: 'HEAD',
          raw: (b) => 'https://gitlab.com/$owner/$repo/-/raw/$b/',
          pages: 'https://$lower.gitlab.io/$repo',
          api: 'https://gitlab.com/api/v4/projects/$owner%2F$repo',
          release:
              'https://gitlab.com/api/v4/projects/$owner%2F$repo/releases/permalink/latest',
          siteKey: '',
        );
      default:
        // Codeberg and other Forgejo or Gitea hosts share their addresses; only Codeberg has a Pages domain.
        final host = m.group(1)!.toLowerCase();
        return (
          owner: owner,
          repo: repo,
          head: 'main',
          raw: (b) => 'https://$host/$owner/$repo/raw/branch/$b/',
          pages: host == 'codeberg.org'
              ? 'https://$lower.codeberg.page/$repo'
              : '',
          api: 'https://$host/api/v1/repos/$owner/$repo',
          release: 'https://$host/api/v1/repos/$owner/$repo/releases/latest',
          siteKey: 'website',
        );
    }
  }

  /// A file's body: a format hit (never Mihon or Aniyomi, whose index files are read elsewhere), a notice, or nothing.
  static PageHit? judge(String url, String? body) {
    // A template still naming `<your-username>` is not a repository; the built index is elsewhere.
    if (body == null || body.toLowerCase().contains('https://<your')) {
      return null;
    }
    final found = SourceFormats.detect(
      'https://probe.invalid/index',
      fetched: body,
    );
    final format = found.format;
    // A Paperback repository's source metadata (`websiteBaseURL`) reads like an Aidoku list.
    final metadata = format == 'aidoku' && body.contains('"websiteBaseURL"');
    if (format != null &&
        !metadata &&
        !const {'mihon', 'aniyomi', 'server'}.contains(format)) {
      return PageIndex(format, url, body);
    }
    final notice = SourceNotices.forBody(body);
    return notice == null ? null : PageNotice(notice);
  }

  static RegExp _ci(String pattern) => RegExp(pattern, caseSensitive: false);

  static final _linkPattern = _ci(
    r'''https?(?::\/\/|%3A%2F%2F)[^\s"'<>)\]\\`]+''',
  );
  static final _deepLink = _ci(
    r'''(?:paperback|mana|mihon|tachiyomi|aniyomi|aidoku|cloudstreamrepo):\/\/[^\s"'<>)\]\\`]*?[?&](?:amp;)?(?:url|repo)=(https?[^\s"'<>)\]\\`&]+)''',
  );
  static final _nested = _ci(r'=(?=https?(?::|%3A))');
  static final _skipPattern = _ci(
    r'shields\.io|badge|\.(svg|png|jpe?g|gif|webp|md|js|ts|css)$',
  );
  static final _pagesHost = _ci(
    r'\.github\.io$|\.gitlab\.io$|\.codeberg\.page$',
  );
  static final _hostPattern = _ci(
    r'raw\.githubusercontent\.com|\.github\.io|\.gitlab\.io|\.codeberg\.page|gitlab\.com|codeberg\.org|githubusercontent',
  );
  static final _hint = _ci(
    r'index|plugins|manifest|sources|versioning|repo|marketplace|runners',
  );
  static final _forgeOwner = _ci(
    r'^https?://(?:raw\.githubusercontent\.com|github\.com|gitlab\.com|codeberg\.org)/([^/]+)/',
  );
  static final _pagesOwner = _ci(r'^https?://([^./]+)\.(?:github|gitlab)\.io/');
  static final _releasesPage = _ci(
    r'^https?://github\.com/([^/]+/[^/]+)/releases/?$',
  );
  static final _rawFile = _ci(r'^https?://github\.com/[^/]+/[^/]+/raw/');
  static final _jarPath = _ci(r'/(releases/download|raw)/');
  static final _manifestFile = _ci(r'(package|tsconfig|composer|lock)\.json$');

  /// A Mihon or Aniyomi extension's own `.jar`: never a parsers file.
  static final _appJar = _ci(r'(^|/)(tachiyomi|aniyomi)-[^/]*\.jar$');
  static final _bundle = _ci(r'^(parsers|sources)[-_].*\.zip$');
  static final _kotatsuRepo = _ci(
    r'(kotatsu|kototoro)[-_ ]?(multi[-_ ])?parsers|manga parsers library',
  );
  static final _tsukiRepo = _ci(r'\btsuki\b|\busagi app\b|\bfor usagi\b');

  static String _trimSlashes(String url) =>
      url.replaceFirst(RegExp(r'/+$'), '');

  static String? _tidy(String raw) {
    var url = raw.replaceFirst(RegExp(r'[.,;:*]+$'), '');
    if (_ci('%2F').hasMatch(url)) {
      try {
        url = Uri.decodeComponent(url).split('&').first;
      } on ArgumentError {
        return null;
      }
    }
    return url.split(RegExp(r'[?#]')).first;
  }

  static String? _ownerOf(String url) =>
      (_forgeOwner.firstMatch(url) ?? _pagesOwner.firstMatch(url))
          ?.group(1)
          ?.toLowerCase();

  /// Links in a README, a homepage or a page that point at an index file or a Pages site. An APK index is only followed
  /// to the page's own [owner] (a fork's README often still links the project it came from).
  static DerivedLinks derivedLinks(
    String? text, {
    List<String> skip = const [],
    String? owner,
  }) {
    final links = DerivedLinks();
    if (text == null) return links;
    final named = {
      for (final m in _deepLink.allMatches(text))
        if (_tidy(m.group(1)!) case final String u) _trimSlashes(u),
    };
    final seen = {...skip};
    final files = <String>[];
    // A link inside another link's parameter (`…?r=aniyomi://add-repo?url=https://…`) is a link of its own.
    for (final m in _linkPattern.allMatches(text.replaceAll(_nested, '= '))) {
      final url = _tidy(m.group(0)!);
      if (url == null || !seen.add(url) || _skipPattern.hasMatch(url)) continue;
      final host = url.split('://').last.split('/').first.toLowerCase();
      final lower = url.toLowerCase();
      final their = _ownerOf(url);
      final own =
          owner == null || their == null || their == owner.toLowerCase();
      final releases = _releasesPage.firstMatch(url)?.group(1);
      if (releases != null) {
        if (own) links.releases.add(releases);
      } else if (lower.endsWith('.jar') && _jarPath.hasMatch(url)) {
        if (!_appJar.hasMatch(url)) links.jars.add(url);
      } else if (lower.endsWith('/index.pb')) {
        if (own) links.stores.add(url);
      } else if (lower.endsWith('.json')) {
        if (_manifestFile.hasMatch(url) ||
            (lower.endsWith('/index.min.json') && !own)) {
          continue;
        }
        if (_rawFile.hasMatch(url) ||
            named.contains(url) ||
            _hostPattern.hasMatch(host)) {
          files.add(url);
        }
      } else if (named.contains(_trimSlashes(url))) {
        links.deep.add(_trimSlashes(url));
      } else if (_pagesHost.hasMatch(host)) {
        links.folders.add(_trimSlashes(url));
      }
    }
    links.files.addAll([
      ...files.where(_hint.hasMatch),
      ...files.where((f) => !_hint.hasMatch(f)),
    ]);
    return links;
  }

  static Map<Object?, Object?>? _object(String? body) {
    try {
      final v = body == null ? null : jsonDecode(body);
      return v is Map ? v : null;
    } on FormatException {
      return null;
    }
  }

  static List<({String name, num size, String url})> _assets(String? body) {
    final list = _object(body)?['assets'];
    if (list is! List) return const [];
    return [
      for (final a in list)
        if (a is Map && a['browser_download_url'] is String)
          (
            name: a['name'] is String
                ? a['name'] as String
                : (a['browser_download_url'] as String).split('/').last,
            size: a['size'] is num ? a['size'] as num : 0,
            url: a['browser_download_url'] as String,
          ),
    ];
  }

  /// The `.jar` asset a forge's latest-release answer lists: the largest when it has several.
  static String? releaseJar(String? body) {
    final jars = _assets(body).where(
      (a) => a.name.toLowerCase().endsWith('.jar') && !_appJar.hasMatch(a.name),
    );
    if (jars.isNotEmpty) {
      return jars.reduce((best, a) => a.size > best.size ? a : best).url;
    }
    if (body == null) return null;
    return _ci(r"""https?:[^"'\s]+?\.jar""")
        .allMatches(body)
        .map((m) => m.group(0)!.replaceAll(r'\/', '/'))
        .where((u) => !_appJar.hasMatch(u))
        .firstOrNull;
  }

  /// A parsers library published as a zip of `classes.dex` (`parsers-*.zip`, `sources-*.zip`): the newest, by the
  /// numbers in its name. The host loads it like a `.jar`.
  static String? releaseBundle(String? body) {
    String key(String name) => name.toLowerCase().replaceAllMapped(
      RegExp(r'\d+'),
      (m) => m[0]!.padLeft(20, '0'),
    );
    final zips = _assets(body).where((a) => _bundle.hasMatch(a.name)).toList()
      ..sort((a, b) => key(a.name).compareTo(key(b.name)));
    return zips.lastOrNull?.url;
  }

  static String folderOf(String link) {
    var folder = link.trim().split(RegExp(r'[?#]')).first;
    for (final name in const [
      'versioning',
      'sources',
      'runners',
      'index',
      'index.min',
      'manifest',
      'marketplace',
      'repo',
      'plugins.min',
    ]) {
      if (folder.toLowerCase().endsWith('/$name.json')) {
        folder = folder.substring(0, folder.length - name.length - 6);
      }
    }
    return folder.replaceFirst(RegExp(r'/+$'), '');
  }

  /// The pages of a documentation site that hold its "add the repository" links.
  static const _docPages = [
    'add-repo',
    'add-anime-repo',
    'add-manga-repo',
    'docs/guides/getting-started',
    'installation',
  ];

  /// Folders Paperback builds publish their `versioning.json` in.
  static const _buildFolders = ['0.9/stable', '0.8/stable'];

  /// The `index_v2` address of a Mihon `repo.json`.
  static String? _storeOf(String? body) {
    final url = _object(body)?['index_v2'];
    return url is String && url.toLowerCase().startsWith('http') ? url : null;
  }

  /// A Mihon or Aniyomi APK list: the store it names (`repo.json`'s `index_v2`), else the list itself.
  static Future<PageHit?> _apkIndex(
    String url,
    String? body,
    PageFetch get,
  ) async {
    if (body == null || !_ci(r'"apk"\s*:').hasMatch(body)) return null;
    final family = SourceFormats.detect(url, fetched: body).format;
    if (family != 'mihon' && family != 'aniyomi') return null;
    if (family == 'mihon' && url.toLowerCase().endsWith('/index.min.json')) {
      final repo = url.substring(0, url.length - 'index.min.json'.length);
      final store = _storeOf(await get('${repo}repo.json'));
      if (store != null) return PageIndex(family!, store, '');
    }
    return PageIndex(family!, url, body);
  }

  /// [pageBody] is what the link itself already answered; without it a non-forge page is asked.
  static Future<PageHit?> resolve(
    String link,
    PageFetch fetch, {
    String? pageBody,
  }) async {
    var used = 0;
    Future<String?> get(String url) async {
      if (++used > maxRequests) return null;
      try {
        return await fetch(url);
      } on Object {
        return null;
      }
    }

    Future<PageHit?> first(Iterable<Future<PageHit?>> jobs) async {
      final hits = (await Future.wait(jobs.toList())).nonNulls;
      return hits.whereType<PageIndex>().firstOrNull ?? hits.firstOrNull;
    }

    Future<PageHit?> probe(String url) async => judge(url, await get(url));

    Future<PageHit?> derived(
      DerivedLinks links,
      List<String> home,
      List<String> extra,
    ) async {
      if (links.jars.isNotEmpty) {
        return PageIndex('kotatsu', links.jars.first, '');
      }
      const quick = ['versioning.json', 'index.min.json'];
      // Each job starts only when it is among the eight asked.
      final jobs = <Future<PageHit?> Function()>[
        for (final f in links.deep.take(2))
          for (final q in const [
            'versioning.json',
            'sources.json',
            'index.min.json',
          ])
            () => probe('$f/$q'),
        for (final f in home)
          for (final q in quick) () => probe('$f/$q'),
        for (final u in links.files.take(3))
          () async {
            final body = await get(u);
            return judge(u, body) ?? await _apkIndex(u, body, get);
          },
        for (final f in [
          ...extra.where((f) => !home.contains(f)),
          ...links.folders.take(2),
        ])
          for (final q in quick) () => probe('$f/$q'),
      ];
      final hit = jobs.isEmpty
          ? null
          : await first(jobs.take(8).map((job) => job()));
      if (hit != null) return hit;
      final store = links.stores.firstOrNull;
      return store == null ? null : PageIndex('mihon', store, '');
    }

    final forge = _forge(link);
    if (forge == null) {
      final folder = folderOf(link);
      final hit = await first([
        for (final f in _folderFiles) probe('$folder/$f'),
      ]);
      if (hit != null) return hit;
      final address = link.trim();
      final rest = address.split('://').last.split(RegExp(r'[?#]')).first;
      final host = rest.split('/').first.toLowerCase();
      final path = rest.substring(host.length);
      final isPages = _pagesHost.hasMatch(host);
      final owner = isPages ? host.split('.').first : null;
      final page = pageBody ?? await get(address);
      final linked = await derived(
        derivedLinks(page, skip: [folder], owner: owner),
        [folder],
        const [],
      );
      if (linked != null) return linked;
      if (isPages && (path.isEmpty || path == '/')) {
        final pages = await Future.wait([
          for (final name in _docPages) get('$folder/$name'),
        ]);
        final found = await derived(
          derivedLinks(pages.nonNulls.join('\n'), skip: [folder], owner: owner),
          const [],
          const [],
        );
        if (found != null) return found;
      }
      final manifests = {
        for (final m in _ci(
          r"""(https|stremio)://[^\s"'<>]+/manifest\.json""",
        ).allMatches(page ?? ''))
          m.group(0),
      };
      return manifests.length >= 3
          ? const PageNotice(SourceNotices.addonList)
          : null;
    }

    final guesses = [
      for (final f in const [
        'index.min.json',
        'index.json',
        'manifest.json',
        'marketplace.json',
        'Marketplace/Main.json',
        'marketplace/main.json',
      ])
        forge.raw(forge.head) + f,
      for (final f in _buildFolders)
        '${forge.raw(forge.head)}$f/versioning.json',
      '${forge.raw('gh-pages')}0.9/stable/versioning.json',
    ];
    final sites = [
      if (forge.pages.isNotEmpty)
        for (final f in const [
          'index.min.json',
          'sources.json',
          'versioning.json',
          'main/sources.json',
          '0.9/stable/versioning.json',
        ])
          '${forge.pages}/$f',
    ];
    // A source-code repository (`…-source`, `fonte-…`) publishes its index in a sibling's `repo` branch.
    final sibling = forge.repo
        .replaceFirst(_ci(r'-source$'), '')
        .replaceFirst(_ci(r'^fonte-'), '');
    Future<PageHit?> published() async {
      if (sibling == forge.repo || !forge.api.contains('github.com')) {
        return null;
      }
      final repo =
          'https://raw.githubusercontent.com/${forge.owner}/$sibling/repo';
      final store = _storeOf(await get('$repo/repo.json'));
      return store == null ? null : PageIndex('mihon', store, '');
    }

    // The repository's own published branch: a Mihon or Aniyomi list with no `index.pb` beside it is only there.
    final publishedList = '${forge.raw('repo')}index.min.json';
    final publishedF = get(publishedList);
    final apiF = get(forge.api);
    final readmeF = get('${forge.raw(forge.head)}README.md');
    final hit = await first([
      for (final u in guesses) probe(u),
      publishedF.then((body) => judge(publishedList, body)),
      for (final u in sites) probe(u),
      // A published branch with `index.json` and `index.pb` but no `index.min.json`: its `repo.json` names the store.
      get('${forge.raw('repo')}repo.json').then((body) {
        final store = _storeOf(body);
        return store == null ? null : PageIndex('mihon', store, '');
      }),
      published(),
    ]);
    if (hit != null) return hit;
    final apks = await _apkIndex(publishedList, await publishedF, get);
    if (apks != null) return apks;
    final api = _object(await apiF);
    final readme = await readmeF ?? '';
    final value = forge.siteKey.isEmpty ? null : api?[forge.siteKey];
    final site = value is String && value.toLowerCase().startsWith('http')
        ? _trimSlashes(value)
        : null;
    // The project's own site: its links lead to an index too.
    final homeBody = site == null ? null : await get(site);
    final links = derivedLinks(
      '$readme\n${homeBody ?? ''}',
      skip: [...guesses, publishedList, forge.pages],
      owner: forge.owner,
    );
    final about = api?['description'];
    final words = '${forge.repo}\n${about is String ? about : ''}\n$readme';
    final kotatsu = _kotatsuRepo.hasMatch(words);
    // Usagi's Tsuki parsers have another API: a file that can't load is never offered.
    final tsuki = _tsukiRepo.hasMatch(words);
    PageHit parsers(String url) => tsuki
        ? const PageNotice(SourceNotices.kotatsuTsuki)
        : PageIndex('kotatsu', url, '');
    final home = [?site];
    final found = await derived(links, home, home);
    if (found != null) {
      return found is PageIndex && found.format == 'kotatsu'
          ? parsers(found.url)
          : found;
    }
    if (forge.api.contains('github.com')) {
      final branch = await publishedBranchIndex(
        owner: forge.owner,
        repo: forge.repo,
        raw: forge.raw,
        get: get,
        first: first,
      );
      if (branch != null) return branch;
    }
    // A source-code repository of Kotatsu parsers ships its parsers as a release asset.
    final release = await get(forge.release);
    final file =
        releaseJar(release) ?? (kotatsu ? releaseBundle(release) : null);
    if (file != null) return parsers(file);
    // Or its README points at the releases of the owner's build repository.
    final own = '${forge.owner}/${forge.repo}'.toLowerCase();
    final other = links.releases
        .where((r) => r.toLowerCase() != own)
        .firstOrNull;
    if (other != null && (kotatsu || tsuki)) {
      final jar = releaseJar(
        await get('https://api.github.com/repos/$other/releases/latest'),
      );
      if (jar != null) return parsers(jar);
    }
    if (tsuki && (kotatsu || other != null)) {
      return const PageNotice(SourceNotices.kotatsuTsuki);
    }
    return kotatsu ? const PageNotice(SourceNotices.kotatsuNoFile) : null;
  }
}

/// What a page's text links to.
class DerivedLinks {
  /// Index files to ask.
  final files = <String>[];

  /// Pages sites the text links to.
  final folders = <String>[];

  /// The folders a format deep link names, ahead of the others.
  final deep = <String>[];

  /// Mihon's protobuf indexes (`index.pb`), which are not text: taken as they are.
  final stores = <String>[];
  final jars = <String>[];

  /// Other repositories of the same owner whose releases page is linked (`owner/repo`).
  final releases = <String>[];
}
