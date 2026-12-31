import 'dart:convert';

/// Cloudflare check detection, as J2K's interceptor and MangaKit's `CloudflareChallenge`.
abstract final class CloudflareChallenge {
  static const clearanceCookie = 'cf_clearance';

  /// 403 or 503 from a Cloudflare server, or any answer marked `cf-mitigated: challenge`. [headers] by lower-case name.
  static bool isChallengeResponse(int status, Map<String, String> headers) {
    if (status != 403 && status != 503) return false;
    if (_header(headers, 'cf-mitigated')?.toLowerCase() == 'challenge') return true;
    final server = (_header(headers, 'server') ?? '').toLowerCase();
    return server == 'cloudflare' || server == 'cloudflare-nginx';
  }

  /// A check, and not a hard block: [isChallengeResponse], unless the body is Cloudflare's own refusal page.
  static bool isChallenge(int status, Map<String, String> headers, List<int> body) {
    if (!isChallengeResponse(status, headers)) return false;
    final mitigated = _header(headers, 'cf-mitigated');
    return !isBlockPage({'cf-mitigated': ?mitigated}, body);
  }

  /// Words only a refusal page has: "Sorry, you have been blocked" (error 1020 and its siblings), which is a 403 from
  /// a Cloudflare server like a check but has no script, no clearance and no way past.
  static const blockMarkers = [
    'sorry, you have been blocked',
    'you are unable to access',
    'cf-error-details',
    'error code: 1020',
    'access denied | ',
  ];

  /// Whether an answer is a hard block: no `cf-mitigated: challenge` header, no check script, and a block page's
  /// wording. A real check (`just a moment`, `challenge-platform`) is never a block.
  static bool isBlockPage(Map<String, String> headers, List<int> body) {
    if (_header(headers, 'cf-mitigated')?.toLowerCase() == 'challenge') return false;
    final head = bodyHead(body, 16384);
    if (const ['just a moment', 'cf-chl', 'challenge-platform', 'turnstile'].any(head.contains)) return false;
    return blockMarkers.any(head.contains);
  }

  /// The first [limit] bytes of [body] as lower-case text.
  static String bodyHead(List<int> body, int limit) =>
      utf8.decode(body.length > limit ? body.sublist(0, limit) : body, allowMalformed: true).toLowerCase();

  static String? _header(Map<String, String> headers, String name) {
    for (final MapEntry(:key, :value) in headers.entries) {
      if (key.toLowerCase() == name) return value;
    }
    return null;
  }
}

/// How a page answered, for script sources that name a check (novel plugins, repository downloads).
enum CheckKind {
  /// A browser check: offer the in-app check browser.
  challenge,

  /// A refusal no check passes: offer "Try again" and "Open in browser".
  blocked,

  /// An ordinary answer or HTTP error.
  none,
}

/// The classifier of `contracts/fixtures/novels/cloudflare/check-cases.json` (MangaKit's
/// `NovelSourceManager.checkError`): a 520–527 is `none`; a block page is `blocked`; a 403/429/503 with a check marker or
/// `cf-mitigated: challenge` is `challenge`; everything else `none`.
CheckKind classifyCheck(int status, Map<String, String> headers, List<int> body) {
  // Cloudflare's 520–527 pages (the site is down) carry the block page's `cf-error-details`.
  if (status >= 520 && status <= 527) return CheckKind.none;
  if (CloudflareChallenge.isBlockPage(headers, body)) return CheckKind.blocked;
  final head = CloudflareChallenge.bodyHead(body, 4000);
  const marks = ['just a moment', 'cf-chl', 'challenge-platform', 'attention required', 'ddos-guard'];
  final marked = marks.any(head.contains);
  final mitigated = headers.entries.any((e) => e.key.toLowerCase() == 'cf-mitigated' && e.value.toLowerCase() == 'challenge');
  if (const {403, 429, 503}.contains(status) && (marked || mitigated)) return CheckKind.challenge;
  return CheckKind.none;
}
