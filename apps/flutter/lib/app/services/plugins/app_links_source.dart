// Needs `app_links: ^6.4.1` in pubspec.yaml and the URL schemes registered natively: iOS Info.plist
// CFBundleURLTypes (yorin, plus tachiyomi and mihon on the plain build), Android intent filters as in
// apps/android AndroidManifest.xml. Rename to .dart when wired. Not compiled yet.
import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../external_link_center.dart';

/// Feeds the URL that launched the app and every later one into [ExternalLinkCenter]. Call once from bootstrap
/// with the container, and cancel the returned subscription on dispose.
Future<StreamSubscription<Uri>> listenForExternalLinks(ProviderContainer container, {AppLinks? links}) async {
  final appLinks = links ?? AppLinks();
  final center = container.read(externalLinkCenterProvider.notifier);
  final initial = await appLinks.getInitialLink();
  if (initial != null) center.open(initial);
  return appLinks.uriLinkStream.listen(center.open);
}
