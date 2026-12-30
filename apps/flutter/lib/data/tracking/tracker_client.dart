/// One tracker's service: its login, search, linking, and reading and writing of a list entry. The manager
/// ([TrackingManager]) owns one client per tracker; screens only see this interface.
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../db/records.dart';
import 'tracker_config.dart';
import 'tracker_credentials.dart';
import 'tracker_http.dart';
import 'tracker_id.dart';
import 'tracker_models.dart';
import '../../l10n/l10n.dart';

/// What every client needs.
class TrackerDeps {
  const TrackerDeps({required this.http, required this.store, required this.config, required this.onExpired});

  final TrackerHttp http;
  final CredentialStore store;
  final TrackerConfig config;

  /// The tracker rejected its saved login: the manager logs it out and remembers to ask for a new one.
  final void Function(TrackerId tracker) onExpired;
}

enum LoginKeyboard { text, email, url }

/// A field of the in-app login form.
class LoginField {
  const LoginField(this.key, this.label, {this.secret = false, this.keyboard = LoginKeyboard.text, this.hint, this.optional = false});
  final String key;
  final String label;
  final bool secret;
  final LoginKeyboard keyboard;
  final String? hint;

  /// May stay empty.
  final bool optional;
}

abstract class TrackerClient {
  TrackerClient(this.deps);

  final TrackerDeps deps;

  TrackerId get id;
  TrackerHttp get http => deps.http;
  TrackerConfig get config => deps.config;
  String get name => id.title;

  // MARK: Session

  String _key(String field) => 'tracker.${id.name}.$field';

  Future<String?> readValue(String field) => deps.store.read(_key(field));
  Future<void> writeValue(String field, String? value) => deps.store.write(_key(field), value);

  Future<Map<String, dynamic>?> readJson(String field) async {
    final text = await readValue(field);
    if (text == null) return null;
    try {
      final value = jsonDecode(text);
      return value is Map ? Map<String, dynamic>.from(value) : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> writeJson(String field, Map<String, dynamic>? value) =>
      writeValue(field, value == null ? null : jsonEncode(value));

  /// Reads the saved login; called once at start.
  Future<void> load();

  bool get isLoggedIn;

  /// What Settings shows under the name: "Logged in as ...".
  String? get accountName;

  /// Forgets the login.
  Future<void> logOut();

  /// A valid access token for other packages that call the same service (the anime and show tracking): refreshed
  /// when expired, or always with [forceRefresh]. Throws [TrackerException] when logged out or the login expired.
  Future<String> accessToken({bool forceRefresh = false}) =>
      throw TrackerException.api('$name does not share its token.', tracker: id);

  /// The logged-in user's id on the service, when it has one.
  String? get userId => null;

  /// Throws the way a rejected login does: logs out through the manager and asks for a new login.
  Never expire() {
    deps.onExpired(id);
    throw TrackerException.loginExpired(id);
  }

  // MARK: Login

  /// The in-app form's fields (password, token and server trackers).
  List<LoginField> get loginFields => const [];

  /// Why this tracker cannot be logged in to here (a missing client id), or null.
  String? get loginProblem => null;

  /// Logs in from the form's values; throws a [TrackerException] with a reason.
  Future<void> logInWithFields(Map<String, String> values) =>
      throw TrackerException.api('$name does not use a form login.', tracker: id);

  /// The page to open in a browser for the browser trackers; remembers whatever the callback must check.
  Uri authorizeUri() => throw TrackerException.api('$name does not use a browser login.', tracker: id);

  /// Finishes the browser login with the redirect link.
  Future<void> completeOAuth(Uri callback) =>
      throw TrackerException.api('$name does not use a browser login.', tracker: id);

  // MARK: Scores

  /// The score choices, J2K's `getScoreList`; empty when the tracker has no scores.
  List<String> get scoreChoices => [for (var i = 0; i <= 10; i++) '$i'];
  int scoreIndex(double score) => score.round().clamp(0, scoreChoices.length - 1);
  double scoreForIndex(int index) => index.toDouble();

  /// A line for Settings under the connected tracker ("10 point"), when the tracker has a score format.
  String? get scoreFormatLabel => null;

  bool get supportsDates => true;

  // MARK: Entries

  Future<List<TrackerMedia>> search(String query, {bool novel = false});

  /// Links [media] to the title [ownerId] (manga or novel id): reuses the user's list entry, otherwise adds it as
  /// Reading. Returns the record without a row id.
  Future<TrackRecord> bind(TrackerMedia media, int ownerId);

  /// The tracker's copy of an entry, or null when it is no longer on the user's list.
  Future<TrackRecord?> remoteEntry(TrackRecord track);

  /// Sends a changed entry; returns what to store (the tracker's dates and ids filled in).
  Future<TrackRecord> update(TrackRecord track);

  Future<void> remove(TrackRecord track);

  /// Whether the title's source url is one of this server tracker's own ([TrackerId.isEnhanced]).
  bool acceptsUrl(String url) => false;

  /// Links a title from its own source url without a search (server trackers).
  Future<TrackRecord?> match(String url, int ownerId) async => null;
}

// MARK: Shared helpers

final _random = Random.secure();

/// A random url-safe string of [bytes] random bytes (PKCE verifiers and OAuth state).
String randomUrlSafe(int bytes) =>
    base64Url.encode([for (var i = 0; i < bytes; i++) _random.nextInt(256)]).replaceAll('=', '');

/// PKCE S256 challenge for [verifier].
String pkceS256(String verifier) => base64Url.encode(sha256.convert(utf8.encode(verifier)).bytes).replaceAll('=', '');

/// Throws the tracker's message when the response is not a success; 401 is [TrackerUnauthorized], 429 a rate limit.
void checkResponse(TrackerResponse response, TrackerId tracker, {Set<int> allowing = const {}, String Function(TrackerResponse)? detail}) {
  if (response.ok || allowing.contains(response.status)) return;
  if (response.status == 401) throw const TrackerUnauthorized();
  if (response.status == 429) throw TrackerException.rateLimited(tracker, retryAfter: response.retryAfter);
  final extra = detail?.call(response);
  throw TrackerException.api(
    extra == null || extra.isEmpty
        ? currentL10n().coreTrackerHttpStatusPlain(tracker.title, response.status)
        : currentL10n().coreTrackerHttpStatusDetail(tracker.title, response.status, extra),
    tracker: tracker,
  );
}

String? stringOf(Object? value) => value == null ? null : '$value';

String capitalizedWords(String text) => text
    .replaceAll('_', ' ')
    .split(' ')
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
    .join(' ');

/// A query string for [fields].
String formEncode(Map<String, String> fields) =>
    fields.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&');

/// The value of [name] in a redirect's query string or, failing that, its fragment.
String? redirectParameter(Uri uri, String name) {
  final fromQuery = uri.queryParameters[name];
  if (fromQuery != null) return fromQuery;
  if (uri.fragment.isEmpty) return null;
  try {
    return Uri.splitQueryString(uri.fragment)[name];
  } on FormatException {
    return null;
  }
}
