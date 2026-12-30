/// How the Add sheet reads a pasted link before it shows anything (iOS `SourcesAddSheet.detect`, `fetchText`,
/// `probeRepositories`, `looksLikeIndex`, `probeServer`): the address is normalised, a GitHub file link becomes its
/// raw file, a GitHub repository page is probed for index files, a bare server root is asked whether it is Jellyfin
/// or Emby, and the other index files beside a repository are found. Nothing is added here.
library;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sources/js/js_http.dart';
import '../../sources/js/js_sources_provider.dart';
import 'repo_page_resolver.dart';
import 'mihon_store_index.dart';
import 'repository_siblings.dart';
import 'source_format_status.dart';
import 'source_formats.dart';
import 'source_links.dart';
import '../../l10n/l10n.dart';

/// A link's text, or null when it can't be fetched.
typedef LinkTextFetcher = Future<String?> Function(Uri url);

/// Whether an address answers like an index (JSON).
typedef LinkIndexProbe = Future<bool> Function(Uri url);

/// What a pasted link is, and where to read it.
class LinkDetection {
  const LinkDetection({required this.kind, required this.text, this.target, this.siblings = const [], this.body, this.format, this.notice});

  /// Not a web address (and not a `stremio://` or `cloudstreamrepo:` link): iOS "That doesn't look like a web
  /// address."
  const LinkDetection.notAnAddress(this.text)
      : kind = SourceLinkKind.unknown,
        target = null,
        siblings = const [],
        body = null,
        format = null,
        notice = null;

  /// A message instead of an add: a Kotatsu list of sites or catalog, or a page with no index (the contract's words).
  final String? notice;

  final SourceLinkKind kind;

  /// The foreign format the link is (`format-links.json`), when it is one: `sora`, `hayase`, `paperback`…
  final String? format;

  /// What this build does with [format]: its row of the contract's table, null for a format the table lacks.
  SourceFormatInfo? get formatInfo => format == null ? null : sourceFormats[format];

  /// Whether [format] is one that doesn't run here, so the Add sheet says its message and adds nothing. Mihon, Aniyomi
  /// and CloudStream keep their own flows.
  bool get formatMissing {
    final info = formatInfo;
    if (info == null || const {'mihon', 'aniyomi', 'cloudstream'}.contains(format)) return false;
    final state = defaultTargetPlatform == TargetPlatform.iOS ? info.flutterIos : info.flutterAndroid;
    return state == SourceFormatState.missing || state == SourceFormatState.never;
  }

  /// The pasted text (an add-repo link already unwrapped).
  final String text;

  /// The address to read: normalised, a GitHub blob's raw file, or the index file a GitHub page has.
  final Uri? target;

  /// The other repositories that may sit beside [target].
  final List<SiblingCandidate> siblings;

  /// What [target] answered, when it was fetched.
  final String? body;

  bool get isAddress => target != null || _special(text);

  static bool _special(String text) {
    final lower = text.toLowerCase();
    return lower.startsWith('stremio://') || lower.startsWith('cloudstreamrepo:');
  }
}

class AddLinkDetector {
  const AddLinkDetector({required this.fetchText, required this.looksLikeIndex});

  final LinkTextFetcher fetchText;
  final LinkIndexProbe looksLikeIndex;

  /// iOS "Links that work".
  static String works(L10n l10n) => l10n.browseLinksThatWork;

  Future<LinkDetection> detect(String pasted) async {
    var text = pasted.trim();
    // `tachiyomi://add-repo?url=…` and friends carry the repository's address.
    final unwrapped = SourceLinks.repositoryUrlFrom(text);
    if (unwrapped != null) text = unwrapped;
    // `aidoku://addSourceList?url=…`, `hayase://extension?url=…` and the other formats' deep links.
    final deep = SourceFormats.detect(text);
    String? deepFormat;
    if (unwrapped == null && deep.format != null && !text.toLowerCase().startsWith('http')) {
      deepFormat = deep.format;
      final repo = deep.repoUrl;
      if (repo == null || repo.isEmpty) {
        return LinkDetection(kind: SourceLinkKind.unknown, text: text, format: deepFormat);
      }
      text = repo;
    }
    final special = LinkDetection._special(text);
    var address = special ? null : normalizeRepoAddress(text);
    if (address != null) address = RepositorySiblings.rawUrlForGitHubBlob(address) ?? address;
    if (!special && address == null) return LinkDetection.notAnAddress(text);
    final body = address == null ? null : await fetchText(address);
    var kind = SourceLinks.detectLink(address?.toString() ?? text, fetched: body);
    // The shim formats: a Sora module and a Hayase manifest are read by the media repository flow.
    var format = deepFormat;
    if (address != null) {
      final found = SourceFormats.detect(address.toString(), fetched: body);
      format ??= found.format;
      final shimFormat = format ?? found.format;
      if (const {'sora', 'hayase', 'paperback', 'mana', 'suwatte', 'seanime'}.contains(shimFormat)) kind = SourceLinkKind.mediaRepo;
      if (shimFormat == 'ireader') kind = SourceLinkKind.novelRepo;
    }
    var siblings = address == null ? const <SiblingCandidate>[] : RepositorySiblings.siblingsOf(address);
    var target = address;
    String? targetBody = body;
    // A Kotatsu list of sites or catalog of parser repositories is no repository: say so.
    final bodyNotice = SourceNotices.forBody(body);
    if (bodyNotice != null) return LinkDetection(kind: SourceLinkKind.unknown, text: text, target: address, notice: bodyNotice);
    // A repository shared as its folder or its page (which may answer HTML or 404): the index file inside it, found by
    // its JSON shape (iOS `RepoPageResolver`).
    if (address != null && format == null && address.scheme.startsWith('http') && SourceFormats.detect(address.toString(), fetched: body).format == null) {
      final hit = await RepoPageResolver.resolve(address.toString(), (u) => fetchText(Uri.parse(u)), pageBody: body);
      if (hit is PageNotice) return LinkDetection(kind: SourceLinkKind.unknown, text: text, target: address, notice: hit.message);
      if (hit is PageIndex) {
        final index = Uri.parse(hit.url);
        const shim = {'sora', 'hayase', 'paperback', 'mana', 'suwatte', 'seanime'};
        // Mihon's `index.pb` is taken by its address alone.
        final via = SourceFormats.detect(hit.url, fetched: hit.body.isEmpty ? null : hit.body);
        return LinkDetection(
          kind: shim.contains(hit.format)
              ? SourceLinkKind.mediaRepo
              : hit.format == 'ireader'
                  ? SourceLinkKind.novelRepo
                  : SourceLinks.detectLink(hit.url, fetched: hit.body.isEmpty ? null : hit.body),
          text: text,
          target: index,
          siblings: const [],
          body: hit.body.isEmpty ? null : hit.body,
          // A format the usual flow reads by its link kind (Aidoku, Nuvio, CloudStream, LNReader) keeps that flow.
          format: hit.format != 'mihon' && hit.format != 'aniyomi' && (via.via == null || hit.format == 'kotatsu') ? hit.format : null,
        );
      }
    }
    if (kind == SourceLinkKind.unknown && address != null) {
      // A GitHub repository page: its raw index files on the default branch and on a branch named `repo`.
      final found = await probeRepositories(RepositorySiblings.candidatesForGitHubPage(address));
      if (found.isNotEmpty) {
        // Mihon's `index.pb` names the repository when it answers: an `index.json` beside it is the same store.
        final first = found.where((f) => f.$1 == SourceLinkKind.unsupported).firstOrNull ?? found.first;
        kind = first.$1;
        target = first.$2;
        targetBody = null;
        siblings = [
          for (final (k, u) in found)
            if (u != first.$2) SiblingCandidate(k, [u]),
        ];
      } else if (defaultTargetPlatform == TargetPlatform.android && DeviceRepositoryLink.isFolder(address)) {
        // Android runs Mihon's and Aniyomi's extensions: a repository given as its folder has its `index.min.json`
        // (or `repo.json`, or only Mihon's protobuf `index.pb`) in it.
        for (final name in const ['index.min.json', 'repo.json', RepositorySiblings.mihonStoreFile]) {
          final file = Uri.parse(DeviceRepositoryLink.normalise(address.toString()).replaceFirst(RegExp(r'index\.min\.json$'), name));
          if (name == RepositorySiblings.mihonStoreFile) {
            // Not text: the address and its first bytes say it.
            if (!await looksLikeIndex(file)) continue;
            kind = SourceLinkKind.unsupported;
            target = file;
            targetBody = null;
            siblings = const [];
            break;
          }
          final fileBody = await fetchText(file);
          if (fileBody == null) continue;
          final fileKind = SourceLinks.detectLink(file.toString(), fetched: fileBody);
          if (fileKind != SourceLinkKind.unsupported) continue;
          kind = fileKind;
          target = file;
          targetBody = fileBody;
          siblings = const [];
          break;
        }
        if (kind == SourceLinkKind.unknown) kind = await probeServer(address) ?? kind;
      } else if (await probeServer(address) case final probed?) {
        kind = probed;
      }
    }
    return LinkDetection(kind: kind, text: text, target: target, siblings: siblings, body: targetBody, format: format);
  }

  /// The first address of each candidate that answers like an index, in the candidates' order, probed in parallel.
  Future<List<(SourceLinkKind, Uri)>> probeRepositories(List<SiblingCandidate> candidates) async {
    final found = await Future.wait([
      for (final candidate in candidates)
        () async {
          for (final url in candidate.urls) {
            if (await looksLikeIndex(url)) return url;
          }
          return null;
        }(),
    ]);
    return [
      for (var i = 0; i < candidates.length; i++)
        if (found[i] case final url?) (candidates[i].kind, url),
    ];
  }

  /// A server's root address does not say what it is; Jellyfin and Emby answer a public info page.
  Future<SourceLinkKind?> probeServer(Uri address) async {
    final probe = Uri(
      scheme: address.scheme,
      userInfo: address.userInfo,
      host: address.host,
      port: address.hasPort ? address.port : null,
      path: '/System/Info/Public',
    );
    final body = await fetchText(probe);
    if (body == null) return null;
    final kind = SourceLinks.detectLink(address.toString(), fetched: body);
    return kind == SourceLinkKind.jellyfinServer ? kind : null;
  }
}

/// iOS `fetchText`: what a link answers, as text; null when it can't be fetched, fails or is over 8 MB.
Future<String?> fetchLinkText(JsHttpTransport transport, Uri url) async {
  try {
    final response = await transport
        .send(JsHttpRequest(url: url, headers: {'Accept': 'application/json, application/atom+xml, */*', 'Cache-Control': 'no-cache'}))
        .timeout(const Duration(seconds: 12));
    if (!response.isSuccessful || response.bytes.length >= 8000000) return null;
    return response.text;
  } catch (_) {
    return null;
  }
}

/// iOS `looksLikeIndex`: a ranged GET of the first bytes, answered 200 or 206, whose first non-space byte opens JSON
/// (for Mihon's `index.pb`, whose first bytes are a protobuf store index, gzipped or not).
Future<bool> linkLooksLikeIndex(JsHttpTransport transport, Uri url) async {
  try {
    final response = await transport
        .send(JsHttpRequest(url: url, headers: {'Range': 'bytes=0-255', 'Accept': 'application/json, */*'}))
        .timeout(const Duration(seconds: 6));
    if (response.status != 200 && response.status != 206) return false;
    if (url.pathSegments.lastOrNull?.toLowerCase() == RepositorySiblings.mihonStoreFile) {
      return MihonStoreIndex.looksLikeStore(response.bytes);
    }
    for (final byte in response.bytes) {
      if (byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09) continue;
      return byte == 0x5B || byte == 0x7B;
    }
    return false;
  } catch (_) {
    return false;
  }
}

final addLinkDetectorProvider = Provider<AddLinkDetector>((ref) {
  final transport = ref.watch(jsRepoTransportProvider);
  return AddLinkDetector(
    fetchText: (url) => fetchLinkText(transport, url),
    looksLikeIndex: (url) => linkLooksLikeIndex(transport, url),
  );
});
