import 'rate_pause.dart';

/// The parts of an answer the resilience rules read.
class ResponseView {
  const ResponseView({required this.status, this.headers = const {}, this.body = const []});
  final int status;

  /// Any case; looked up without case.
  final Map<String, String> headers;

  /// The start of the body (only the first 16 KB count); empty when the body is streamed.
  final List<int> body;
}

/// Wraps one source HTTP call with the shared rules: the per-host rate-limit pause, the challenge gate (hidden
/// WebView first, then the sheet), a block page's message and one retry for a download. Data and domain code take it
/// as an optional parameter (no Flutter there); `SourceResilience` implements it.
abstract interface class ResilientCaller {
  /// Runs [send] under the rules. [send] gets the WebView's User-Agent for the host when one is known (a retry after a
  /// check must send it) and must build its cookies afresh. [view] reads the answer. With [throwOnFailure] false a
  /// failed answer is returned (the caller reads the status itself); a pause or a dismissed check still throws.
  Future<R> call<R>(
    Uri url,
    RequestKind kind,
    Future<R> Function(String? browserUserAgent) send,
    ResponseView Function(R response) view, {
    String userAgent = '',
    bool throwOnFailure = true,
  });
}

/// No rules: sends once.
class UnguardedCaller implements ResilientCaller {
  const UnguardedCaller();

  @override
  Future<R> call<R>(
    Uri url,
    RequestKind kind,
    Future<R> Function(String? browserUserAgent) send,
    ResponseView Function(R response) view, {
    String userAgent = '',
    bool throwOnFailure = true,
  }) =>
      send(null);
}
