/// URLs other apps and the system open Yorin with, parsed as the native apps do: `yorin://login?code=`
/// (iOS `DeviceLoginStart.code(from:)`), `yorin://auth-callback`, `tachiyomi://add-repo?url=` and
/// `mihon://extension-store?url=` (Android `MainActivity.isAddExtensionStoreIntent`), the tracker OAuth
/// callbacks and archives or books opened from Files (iOS `onOpenURL`).
library;

import 'package:flutter/foundation.dart';

/// The URL scheme of this build: `yorin`, `yorin-nightly` on the Nightly build (`YORIN_URL_SCHEME`).
const defaultUrlScheme = 'yorin';

/// What an opened URL asks for.
@immutable
sealed class ExternalLink {
  const ExternalLink();
}

/// `yorin://login?code=`: approve another device's sign-in.
class DeviceLoginLink extends ExternalLink {
  const DeviceLoginLink(this.code);
  final String code;

  @override
  bool operator ==(Object other) => other is DeviceLoginLink && other.code == code;
  @override
  int get hashCode => code.hashCode;
}

/// `yorin://auth-callback...`: the sign-in provider returned; the whole URL goes to the account code.
class AuthCallbackLink extends ExternalLink {
  const AuthCallbackLink(this.uri);
  final Uri uri;

  @override
  bool operator ==(Object other) => other is AuthCallbackLink && other.uri == uri;
  @override
  int get hashCode => uri.hashCode;
}

/// `tachiyomi://add-repo?url=` or `mihon://extension-store?url=`: add an extension repository.
class AddRepoLink extends ExternalLink {
  const AddRepoLink(this.repoUrl);
  final String repoUrl;

  @override
  bool operator ==(Object other) => other is AddRepoLink && other.repoUrl == repoUrl;
  @override
  int get hashCode => repoUrl.hashCode;
}

/// `<scheme>://open?link=manga/12`: an in-app page opened from outside (the Updates home screen widget).
class OpenAppLink extends ExternalLink {
  const OpenAppLink(this.link);
  final String link;

  @override
  bool operator ==(Object other) => other is OpenAppLink && other.link == link;
  @override
  int get hashCode => link.hashCode;
}

/// `<scheme>://search?q=`: a search another app asked for (Assistant, shared text; Android `DeepLinkActivity`).
class SearchLink extends ExternalLink {
  const SearchLink(this.query);
  final String query;

  @override
  bool operator ==(Object other) => other is SearchLink && other.query == query;
  @override
  int get hashCode => query.hashCode;
}

/// `<scheme>://settings`: the system's app settings entry (`APPLICATION_PREFERENCES`) opens Settings.
class AppSettingsLink extends ExternalLink {
  const AppSettingsLink();

  @override
  bool operator ==(Object other) => other is AppSettingsLink;
  @override
  int get hashCode => 0;
}

/// A tracker's OAuth redirect: [service] is the host (`anilist-auth`, `myanimelist-auth`...). The tracker code
/// takes the whole [uri].
class TrackerCallbackLink extends ExternalLink {
  const TrackerCallbackLink(this.service, this.uri);
  final String service;
  final Uri uri;

  @override
  bool operator ==(Object other) => other is TrackerCallbackLink && other.service == service && other.uri == uri;
  @override
  int get hashCode => Object.hash(service, uri);
}

/// A comic archive (`cbz`, `zip`) opened from Files or "Copy to": the local source's import.
class ImportArchiveLink extends ExternalLink {
  const ImportArchiveLink(this.path);
  final String path;

  @override
  bool operator ==(Object other) => other is ImportArchiveLink && other.path == path;
  @override
  int get hashCode => path.hashCode;
}

/// A backup (`.tachibk`) opened from a file manager or another app: asks, then restores it (Android `MainActivity`'s
/// "Open backup files" filter; the content URI is copied to a file first, `MainActivity.kt`).
class RestoreBackupLink extends ExternalLink {
  const RestoreBackupLink(this.path);
  final String path;

  @override
  bool operator ==(Object other) => other is RestoreBackupLink && other.path == path;
  @override
  int get hashCode => path.hashCode;
}

/// A book (`epub`, `pdf`) opened from Files: the novel importer.
class ImportBookLink extends ExternalLink {
  const ImportBookLink(this.path);
  final String path;

  @override
  bool operator ==(Object other) => other is ImportBookLink && other.path == path;
  @override
  int get hashCode => path.hashCode;
}

/// `LocalSource.archiveExtensions`.
const archiveExtensions = {'cbz', 'zip'};

/// The novel importer's extensions (`NovelImporter`).
const bookExtensions = {'epub', 'pdf'};

/// Backups a file open restores (Mihon's `.tachibk`).
const backupExtensions = {'tachibk'};

/// Hosts of the tracker redirects the Android manifest registers on `mihon://` (plus `tachiyomi://` for
/// MyAnimeList, iOS `MyAnimeList.redirectScheme`, and `app.mihon://comick-auth`).
const trackerHosts = {
  'anilist-auth',
  'bangumi-auth',
  'mangabaka-auth',
  'myanimelist-auth',
  'shikimori-auth',
  'hikka-auth',
  'trakt-auth',
  'comick-auth',
};

/// The code in a `yorin://login?code=` link (scanned or opened); null for anything else. Text is trimmed, scheme
/// and host compare case-insensitively, the code is 20 to 64 characters (`DeviceLoginStart.code(from:)`).
String? deviceLoginCode(String text, {String scheme = defaultUrlScheme}) {
  final uri = Uri.tryParse(text.trim());
  if (uri == null || !uri.hasScheme) return null;
  if (uri.scheme.toLowerCase() != scheme.toLowerCase() || uri.host.toLowerCase() != 'login') return null;
  final code = uri.queryParameters['code'];
  if (code == null || code.length < 20 || code.length > 64) return null;
  return code;
}

/// Parses an opened [uri]; null when Yorin has nothing to do with it. [scheme] is this build's own scheme.
ExternalLink? parseExternalLink(Uri uri, {String scheme = defaultUrlScheme}) {
  final uriScheme = uri.scheme.toLowerCase();
  final host = uri.host.toLowerCase();

  if (uriScheme == 'file') {
    final extension = _extension(uri.path);
    final path = uri.toFilePath();
    if (archiveExtensions.contains(extension)) return ImportArchiveLink(path);
    if (bookExtensions.contains(extension)) return ImportBookLink(path);
    if (backupExtensions.contains(extension)) return RestoreBackupLink(path);
    return null;
  }

  if (uriScheme == scheme.toLowerCase()) {
    if (host == 'auth-callback') return AuthCallbackLink(uri);
    if (host == 'search') {
      final query = uri.queryParameters['q'];
      return query == null || query.isEmpty ? null : SearchLink(query);
    }
    if (host == 'settings') return const AppSettingsLink();
    if (host == 'open') {
      final link = uri.queryParameters['link'];
      return link == null || link.isEmpty ? null : OpenAppLink(link);
    }
    final code = deviceLoginCode(uri.toString(), scheme: scheme);
    return code == null ? null : DeviceLoginLink(code);
  }

  // Android: the repository link needs its `url` parameter; without one it does nothing.
  if ((uriScheme == 'tachiyomi' && host == 'add-repo') || (uriScheme == 'mihon' && host == 'extension-store')) {
    final url = uri.queryParameters['url'];
    return url == null ? null : AddRepoLink(url);
  }

  if ((uriScheme == 'mihon' || uriScheme == 'tachiyomi' || uriScheme == 'app.mihon') && trackerHosts.contains(host)) {
    return TrackerCallbackLink(host, uri);
  }
  return null;
}

String _extension(String path) {
  final name = path.split('/').last;
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}
