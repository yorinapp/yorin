/// Servers (P18): Jellyfin and Emby, shared folders (WebDAV, SMB), Library's server strip, Suwayomi and Yorin Server,
/// and the saved-server store. Import this file; see the report's wiring for what the app overrides.
library;

import 'package:flutter/widgets.dart' show WidgetBuilder;
import 'package:flutter_riverpod/misc.dart' show Override;

import '../sources/sources_catalog.dart' show SourcesTab;
import 'server_sources.dart';
import 'server_store.dart';

export 'add_server_sheet.dart';
export 'jellyfin_client.dart';
export 'jellyfin_hub.dart';
export 'jellyfin_models.dart';
export 'jellyfin_resolver.dart';
export 'jellyfin_screens.dart';
export 'lan_crypto.dart' show AesGcm, md4;
export 'lan_discovery.dart';
export 'library_servers.dart';
export 'library_servers_ui.dart';
export 'server_entries.dart';
export 'server_records.dart';
export 'server_sources.dart';
export 'server_status.dart';
export 'server_store.dart';
export 'server_widgets.dart' show LibraryServerBadge, LibraryServerIcon, ServerRemovalKind, ServerRemovalTarget, confirmServerRemoval, showServerRowMenu;
export 'servers_browse_sections.dart';
export 'servers_sections.dart';
export 'share_hub.dart';
export 'share_models.dart';
export 'share_screens.dart';
export 'smb2_client.dart' show Smb2Connection, SmbException;
export 'smb_backend.dart';
export 'smb_dart_backend.dart';
export 'suwayomi_hub.dart';
export 'suwayomi_screens.dart';
export 'tv_transfer.dart';
export 'tv_transfer_screen.dart';
export 'webdav_client.dart';
export 'yorin_server_hub.dart';
export 'yorin_server_screens.dart';
export 'yorin_server_text.dart';

/// The overrides the app's bootstrap adds: the saved-server storage and the saved servers as manga sources. Optional
/// pieces (SMB, discovery, QR scanning, the add-on store, the show page) are overridden separately, see the report.
Future<List<Override>> serverOverrides() async {
  final prefs = await SharedServerPrefs.open();
  return [
    serverPrefsProvider.overrideWithValue(prefs),
    serverSourcesProviderOverride,
  ];
}

/// Merges per-type rows from several features into the one map `sourcesTabExtrasProvider` takes.
Map<SourcesTab, List<WidgetBuilder>> mergeSourcesTabExtras(Iterable<Map<SourcesTab, List<WidgetBuilder>>> maps) {
  final out = <SourcesTab, List<WidgetBuilder>>{};
  for (final map in maps) {
    for (final entry in map.entries) {
      out.putIfAbsent(entry.key, () => []).addAll(entry.value);
    }
  }
  return out;
}
