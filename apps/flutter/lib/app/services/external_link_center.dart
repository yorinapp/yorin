import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'deep_links.dart';
import 'external_links.dart';

/// The URL scheme of this build; the Nightly build overrides it with `yorin-nightly`.
final urlSchemeProvider = Provider<String>((ref) => buildUrlScheme);

/// This build's own link scheme: `yorin`, or `yorinnightly` in Yorin Nightly (`--dart-define=YORIN_URL_SCHEME=...`,
/// matching the Android `nightly` flavor's manifest).
const buildUrlScheme = String.fromEnvironment('YORIN_URL_SCHEME', defaultValue: defaultUrlScheme);

/// The build's social link resolver (`Social.features?.linkDestination`); the plain build has none.
final socialLinkResolverProvider = Provider<SocialLinkResolver?>((ref) => null);

/// An opened URL waiting for the screen that handles it (the add-repo sheet, the approve-sign-in sheet...). The
/// handler calls [consume] once it has taken it.
class ExternalLinkCenter extends Notifier<ExternalLink?> {
  @override
  ExternalLink? build() => null;

  /// Takes a URL from the system (app_links' initial and stream events); returns whether Yorin handles it.
  bool open(Uri uri) {
    final link = parseExternalLink(uri, scheme: ref.read(urlSchemeProvider));
    if (link == null) return false;
    state = link;
    return true;
  }

  void consume() => state = null;
}

final externalLinkCenterProvider = NotifierProvider<ExternalLinkCenter, ExternalLink?>(ExternalLinkCenter.new);

/// A tapped notification: its payload text (`AppLink.userInfoKey`) opens the link it names, if it is one.
void openNotificationPayload(Ref ref, String? text) {
  if (text == null) return;
  final link = AppLink.parse(text, social: ref.read(socialLinkResolverProvider));
  if (link != null) ref.read(deepLinkCenterProvider.notifier).open(link);
}
