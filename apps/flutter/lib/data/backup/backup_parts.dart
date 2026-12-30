/// Which parts a backup is made of, and which parts of a backup a restore applies: Android's "Create backup" and
/// "Restore backup" screens (`BackupOptions.kt`, `RestoreOptions.kt`).
///
/// A backup made without these options (an automatic one, a desktop export) is the whole library as before; the
/// screens pass them. The model never decides what is possible on the device: it only says what to leave out.
library;

import 'backup.dart';

/// What goes into a new backup (native `BackupOptions`). The defaults are native's.
class BackupParts {
  const BackupParts({
    this.libraryEntries = true,
    this.categories = true,
    this.chapters = true,
    this.tracking = true,
    this.history = true,
    this.readEntries = true,
    this.appSettings = true,
    this.extensionStores = true,
    this.sourceSettings = true,
    this.privateSettings = false,
    this.media = true,
    this.novels = true,
  });

  /// Library series.
  final bool libraryEntries;
  final bool categories;
  final bool chapters;
  final bool tracking;
  final bool history;

  /// "All read entries": series outside the library that have read chapters (native `readEntries`).
  final bool readEntries;
  final bool appSettings;

  /// Extension stores: the manga source repositories and the CloudStream repositories.
  final bool extensionStores;

  /// The sources' own preferences (native 105). Yorin has none of its own to write: a backup made here carries none.
  final bool sourceSettings;

  /// Sensitive settings such as tracker login tokens. Yorin keeps those in the system's secure storage and never
  /// writes them to a backup, so this changes nothing here; it is kept so the choice survives a round trip.
  final bool privateSettings;

  /// Episodes and films (native `media`; not a switch on the native screen).
  final bool media;
  final bool novels;

  /// Native `canCreate`: something that makes a backup is switched on.
  bool get canCreate => libraryEntries || novels || categories || appSettings || extensionStores || sourceSettings;

  BackupParts copyWith({
    bool? libraryEntries,
    bool? categories,
    bool? chapters,
    bool? tracking,
    bool? history,
    bool? readEntries,
    bool? appSettings,
    bool? extensionStores,
    bool? sourceSettings,
    bool? privateSettings,
    bool? media,
    bool? novels,
  }) => BackupParts(
    libraryEntries: libraryEntries ?? this.libraryEntries,
    categories: categories ?? this.categories,
    chapters: chapters ?? this.chapters,
    tracking: tracking ?? this.tracking,
    history: history ?? this.history,
    readEntries: readEntries ?? this.readEntries,
    appSettings: appSettings ?? this.appSettings,
    extensionStores: extensionStores ?? this.extensionStores,
    sourceSettings: sourceSettings ?? this.sourceSettings,
    privateSettings: privateSettings ?? this.privateSettings,
    media: media ?? this.media,
    novels: novels ?? this.novels,
  );
}

/// What a restore applies (native `RestoreOptions`). The defaults are native's.
class RestoreParts {
  const RestoreParts({
    this.libraryEntries = true,
    this.categories = true,
    this.appSettings = true,
    this.extensionStores = true,
    this.sourceSettings = true,
    this.media = true,
    this.novels = true,
  });

  final bool libraryEntries;
  final bool categories;
  final bool appSettings;
  final bool extensionStores;
  final bool sourceSettings;
  final bool media;
  final bool novels;

  /// Native `canRestore`.
  bool get canRestore => libraryEntries || novels || categories || appSettings || extensionStores || sourceSettings;

  RestoreParts copyWith({
    bool? libraryEntries,
    bool? categories,
    bool? appSettings,
    bool? extensionStores,
    bool? sourceSettings,
    bool? media,
    bool? novels,
  }) => RestoreParts(
    libraryEntries: libraryEntries ?? this.libraryEntries,
    categories: categories ?? this.categories,
    appSettings: appSettings ?? this.appSettings,
    extensionStores: extensionStores ?? this.extensionStores,
    sourceSettings: sourceSettings ?? this.sourceSettings,
    media: media ?? this.media,
    novels: novels ?? this.novels,
  );
}

/// [backup] with only what [parts] applies, native's `RestoreOptions` before the restorers run: a part switched off
/// is left out, so the restore never sees it.
Backup restrictedTo(Backup backup, RestoreParts parts) {
  final extras = backup.extras;
  final keepsExtras = extras != null;
  return Backup(
    manga: parts.libraryEntries ? backup.manga : const [],
    sources: parts.libraryEntries ? backup.sources : const [],
    categories: parts.categories ? backup.categories : const [],
    sourcePreferences: parts.sourceSettings ? backup.sourcePreferences : const [],
    extensionRepos: parts.extensionStores ? backup.extensionRepos : const [],
    anime: parts.media ? backup.anime : const [],
    animeCategories: parts.media && parts.categories ? backup.animeCategories : const [],
    animeSources: parts.media ? backup.animeSources : const [],
    extras: !keepsExtras
        ? null
        : ShioriExtras(
            formatVersion: extras.formatVersion,
            appId: extras.appId,
            stremioAddons: parts.media ? extras.stremioAddons : const [],
            mediaSourceRepos: parts.media ? extras.mediaSourceRepos : const [],
            settings: parts.appSettings ? extras.settings : const [],
            novelRepos: parts.novels ? extras.novelRepos : const [],
            mangaRepos: parts.extensionStores ? extras.mangaRepos : const [],
          ),
    novels: parts.novels ? backup.novels : const [],
    novelCategories: parts.novels && parts.categories ? backup.novelCategories : const [],
    novelSources: parts.novels ? backup.novelSources : const [],
    queue: parts.libraryEntries ? backup.queue : const [],
    cloudStreamRepos: parts.extensionStores ? backup.cloudStreamRepos : const [],
  );
}
