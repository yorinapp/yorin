import '../runtime/cloudflare.dart';
import 'novel_models.dart';
import '../../l10n/l10n.dart';

/// The site a plugin's addresses really belong to. A plugin whose base address is a setting declares a placeholder
/// (`https://example.invalid`); Open in browser, the check window's fallback, image and download `Referer`s and the
/// cookie scope must use the real one (docs/NOVELS_PLAN.md "Browser mode"; MangaKit `NovelEffectiveSite`).
abstract final class NovelEffectiveSite {
  /// A host that never resolves (`*.invalid`, `*.example`, `*.test`, `*.localhost`).
  static bool isPlaceholder(String host) {
    final lower = host.toLowerCase();
    return const ['.invalid', '.example', '.test', '.localhost'].any(lower.endsWith) ||
        const {'invalid', 'example', 'test', 'localhost'}.contains(lower);
  }

  /// The declared site unless it is a placeholder; else the origin of the first real absolute address in [known];
  /// else the first real host the plugin used; else the declared one.
  static String site({required String declared, List<String> known = const [], List<String> usedHosts = const []}) {
    final url = Uri.tryParse(declared);
    if (url != null && _isReal(url)) return declared;
    for (final address in known) {
      final candidate = Uri.tryParse(address);
      if (candidate == null || !const {'http', 'https'}.contains(candidate.scheme.toLowerCase())) continue;
      if (_isReal(candidate)) {
        final host = candidate.host.contains(':') ? '[${candidate.host}]' : candidate.host;
        return '${candidate.scheme.toLowerCase()}://$host${candidate.hasPort ? ':${candidate.port}' : ''}';
      }
    }
    for (final host in usedHosts) {
      if (host.isNotEmpty && !isPlaceholder(host)) return 'https://$host';
    }
    return declared;
  }

  static bool _isReal(Uri url) => url.host.isNotEmpty && !isPlaceholder(url.host);
}

/// A repository or script address that answered with a browser check is a `challenge` at that address (the app offers
/// the in-app browser), one that answered with a site block page is `blocked`; any other status is a plain answer
/// (null). The rules are `contracts/fixtures/novels/cloudflare/check-cases.json`.
NovelRuntimeException? novelCheckError({
  required int status,
  required Map<String, String> headers,
  required List<int> body,
  required Uri address,
}) {
  final place = address.host.isEmpty ? address.toString() : address.host;
  return switch (classifyCheck(status, headers, body)) {
    CheckKind.blocked =>
      NovelRuntimeException(NovelFailure.blocked, currentL10n().coreSiteRefused(place), url: address.toString()),
    CheckKind.challenge => NovelRuntimeException(
        NovelFailure.challenge,
        currentL10n().coreSiteBrowserCheck('$address'),
        url: address.toString(),
      ),
    CheckKind.none => null,
  };
}

/// Whether a native answer is a check page that is not a Cloudflare one (desktop `is_check_page`): a 403/429/503 with a
/// check header or marker, or (403/503 only) any web page. Used right after the user passed a check, to tell "the
/// cookie did not carry over" from a plain answer.
bool isNovelCheckPage(int status, Map<String, String> headers, List<int> body) {
  if (!const {403, 429, 503}.contains(status)) return false;
  String? header(String name) {
    for (final MapEntry(:key, :value) in headers.entries) {
      if (key.toLowerCase() == name) return value.toLowerCase();
    }
    return null;
  }

  final mitigated = header('cf-mitigated');
  if (mitigated != null && mitigated.isNotEmpty) return true;
  if (CloudflareChallenge.isBlockPage(headers, body)) return false;
  final head = CloudflareChallenge.bodyHead(body, 4000);
  const marks = [
    'just a moment', 'cf-chl', 'challenge-platform', 'attention required', 'captcha', 'ddos-guard',
    'enable javascript and cookies',
  ];
  if (marks.any(head.contains) || ((header('server')?.contains('cloudflare') ?? false) && status != 429)) return true;
  if (status == 429) return false;
  final trimmed = head.trimLeft();
  return (header('content-type')?.contains('text/html') ?? false) ||
      trimmed.startsWith('<!doctype html') ||
      trimmed.startsWith('<html');
}

/// How one source's search stands, for ordering the rows of the global search.
enum NovelSearchStanding { loading, results, needsCheck, failed, empty }

/// The source ids in row order: sources with results first (in the order their answers arrived), then those still
/// loading, then those needing a check, then other failures, and last the ones with no results. Ties keep the
/// installed order.
List<int> novelSearchOrder(List<({int id, NovelSearchStanding standing})> rows, List<int> arrival) {
  int rank(NovelSearchStanding standing) => switch (standing) {
        NovelSearchStanding.results => 0,
        NovelSearchStanding.loading => 1,
        NovelSearchStanding.needsCheck => 2,
        NovelSearchStanding.failed => 3,
        NovelSearchStanding.empty => 4,
      };
  int arrived(int id) {
    final index = arrival.indexOf(id);
    return index < 0 ? 1 << 62 : index;
  }

  final indexed = rows.indexed.toList()
    ..sort((first, second) {
      final (leftIndex, left) = first;
      final (rightIndex, right) = second;
      final byRank = rank(left.standing).compareTo(rank(right.standing));
      if (byRank != 0) return byRank;
      if (left.standing == NovelSearchStanding.results && arrived(left.id) != arrived(right.id)) {
        return arrived(left.id).compareTo(arrived(right.id));
      }
      return leftIndex.compareTo(rightIndex);
    });
  return [for (final (_, row) in indexed) row.id];
}
