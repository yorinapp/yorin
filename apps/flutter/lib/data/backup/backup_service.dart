/// Making and restoring `.tachibk` files: the database part ([BackupExporter], [BackupRestorer]) plus what the
/// app keeps elsewhere (settings, the Binge queue, manga repo lists, CloudStream repositories), as iOS
/// `BackupSettingsView.exportBackup` / `restore(from:)` and `NovelBackupPreferences.options` wire them.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../db/off_main_read.dart';
import '../db/yorin_database.dart';
import '../settings/setting_keys.dart';
import '../settings/settings_store.dart';
import 'backup.dart';
import '../../sources/mihon/repository_keys.dart';
import 'backup_codec.dart';
import 'backup_export.dart';
import 'backup_merge.dart';
import 'backup_parts.dart';
import 'backup_restore.dart';
import 'backup_settings.dart';

/// J2K's file name for a backup made at [date] (local time): `tachiyomi_2026-11-10_22-30.tachibk`.
String backupFileName([DateTime? date]) {
  final d = date ?? DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return 'tachiyomi_${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}_${two(d.hour)}-${two(d.minute)}.tachibk';
}

/// The Binge queue (top-level 7704), held by the reading-plan feature (iOS `PersonalStore`).
abstract interface class BingeQueueStore {
  /// The queue in order, for a backup.
  List<BackupQueueEntry> backupQueue();

  /// Replaces the queue with [queue] (already merged with the device's own by [mergeBingeQueue]).
  Future<void> saveQueue(List<BackupQueueEntry> queue);
}

/// The device's manga source repo lists (`ShioriExtras.mangaRepos`; iOS `MangaRepoBackup`).
abstract interface class MangaRepoLists {
  /// The kinds this app runs; repos of other kinds in a backup are skipped.
  Set<String> get runs;

  /// Every repo the device has, by kind.
  List<BackupMangaSourceRepo> current();

  /// Appends [repos] (already filtered by [mangaReposToRestore]) to the lists of their kinds.
  Future<void> add(List<BackupMangaSourceRepo> repos);
}

/// The repos of the kinds this app keeps in its database (shim repos with the media repos, IReader indexes with the
/// novel repos): [BackupExporter] writes them and [BackupRestorer] restores them, so the settings lists treat them as
/// run and leave them alone.
const databaseMangaRepoKinds = {...BackupMangaSourceRepo.shimKinds, BackupMangaSourceRepo.kindIReader};

/// Backup repos of kinds this build doesn't run ([SettingKeys.keptMangaRepos]), kept as they came.
List<BackupMangaSourceRepo> keptMangaRepos(SettingsStore store) => [
  for (final line in store.get(SettingKeys.keptMangaRepos)) ?_keptRow(line),
];

BackupMangaSourceRepo? _keptRow(String line) {
  try {
    final json = jsonDecode(line);
    if (json is! Map || json['url'] is! String || json['kind'] is! String) return null;
    return BackupMangaSourceRepo(
      url: json['url'] as String,
      name: json['name'] as String? ?? '',
      kind: json['kind'] as String,
    );
  } on FormatException {
    return null;
  }
}

Future<void> keepMangaRepos(SettingsStore store, List<BackupMangaSourceRepo> repos) async {
  if (repos.isEmpty) return;
  await store.set(SettingKeys.keptMangaRepos, [
    ...store.get(SettingKeys.keptMangaRepos),
    for (final r in repos) jsonEncode({'url': r.url, 'name': r.name, 'kind': r.kind}),
  ]);
}

/// The JavaScript repositories in the settings store (`extension_repos`, iOS `AppPreferences.extensionRepositories`).
/// Aidoku source lists come in through [aidoku] ([SettingsAidokuLists]) where that runtime runs.
///
/// [hosted] are the Shosetsu and IReader repositories of the JVM host (Android, [SettingsHostedLists]); the kinds kept
/// in the database ([databaseMangaRepoKinds]) count as run here and are restored with the database.
class SettingsMangaRepoLists implements MangaRepoLists {
  SettingsMangaRepoLists(this.store, {this.aidoku, this.hosted});

  final SettingsStore store;
  final MangaRepoLists? aidoku;
  final MangaRepoLists? hosted;

  @override
  Set<String> get runs => {
    BackupMangaSourceRepo.kindYorinJs,
    ...databaseMangaRepoKinds,
    ...?aidoku?.runs,
    ...?hosted?.runs,
  };

  @override
  List<BackupMangaSourceRepo> current() => [
    for (final url in store.get(SettingKeys.extensionRepositories))
      BackupMangaSourceRepo(url: url, kind: BackupMangaSourceRepo.kindYorinJs),
    ...?aidoku?.current(),
    ...?hosted?.current(),
  ];

  @override
  Future<void> add(List<BackupMangaSourceRepo> repos) async {
    final js = [
      for (final r in repos)
        if (r.kind == BackupMangaSourceRepo.kindYorinJs) r.url,
    ];
    if (js.isNotEmpty) {
      await store.set(SettingKeys.extensionRepositories, [
        ...store.get(SettingKeys.extensionRepositories),
        ...js,
      ]);
    }
    final others = [
      for (final r in repos)
        if (r.kind != BackupMangaSourceRepo.kindYorinJs) r,
    ];
    if (others.isNotEmpty) {
      await aidoku?.add(others);
      await hosted?.add(others);
    }
  }
}

/// The Shosetsu and IReader repositories of the JVM host, `<format>|<address>` lines in
/// [SettingKeys.hostedSourceRepositories] (Android). An IReader index here is the same repo as the one in the novel
/// repos, so the writer lists it once ([distinctMangaRepos]) and a restore puts it in both.
class SettingsHostedLists implements MangaRepoLists {
  SettingsHostedLists(this.store);

  final SettingsStore store;

  @override
  Set<String> get runs => {BackupMangaSourceRepo.kindShosetsu, BackupMangaSourceRepo.kindIReader};

  @override
  List<BackupMangaSourceRepo> current() => [
    for (final line in store.get(SettingKeys.hostedSourceRepositories))
      if (line.indexOf('|') case final bar when bar > 0 && runs.contains(line.substring(0, bar)))
        BackupMangaSourceRepo(url: line.substring(bar + 1), kind: line.substring(0, bar)),
  ];

  @override
  Future<void> add(List<BackupMangaSourceRepo> repos) async {
    final lines = store.get(SettingKeys.hostedSourceRepositories);
    final added = [
      for (final r in repos)
        if (runs.contains(r.kind) && !lines.contains('${r.kind}|${r.url}')) '${r.kind}|${r.url}',
    ];
    if (added.isNotEmpty) await store.set(SettingKeys.hostedSourceRepositories, [...lines, ...added]);
  }
}

/// The Aidoku source lists in the settings store ([key] is `aidokuSourceLists`; iOS `MangaRepoBackup`'s
/// `AidokuSourceLists`), for [SettingsMangaRepoLists.aidoku] where Aidoku sources run.
class SettingsAidokuLists implements MangaRepoLists {
  SettingsAidokuLists(this.store, this.key);

  final SettingsStore store;
  final StringsKey key;

  @override
  Set<String> get runs => {BackupMangaSourceRepo.kindAidoku};

  @override
  List<BackupMangaSourceRepo> current() => [
    for (final url in store.get(key)) BackupMangaSourceRepo(url: url, kind: BackupMangaSourceRepo.kindAidoku),
  ];

  @override
  Future<void> add(List<BackupMangaSourceRepo> repos) async {
    final urls = [
      for (final r in repos)
        if (r.kind == BackupMangaSourceRepo.kindAidoku) r.url,
    ];
    if (urls.isNotEmpty) await store.set(key, [...store.get(key), ...urls]);
  }
}

/// Yorin's saved CloudStream repositories (Android only; top-level 7705).
abstract interface class CloudStreamRepoStore {
  List<CloudStreamRepoState> current();

  /// Replaces the saved list with [repos] (already merged by [mergeCloudStreamRepos]); the add-on reconciles next.
  Future<void> save(List<CloudStreamRepoState> repos);
}

/// What a restore did, in the database and outside it.
class BackupRestoreOutcome {
  BackupRestoreOutcome(
    this.result, {
    this.settingsApplied = const {},
    this.mangaReposAdded = 0,
    this.queueAdded = 0,
    this.cloudStreamReposAdded = 0,
  });

  /// The database part (counts, sources, errors) and the backup's extras.
  final RestoreResult result;

  /// Setting keys applied to the settings store.
  final Set<String> settingsApplied;
  final int mangaReposAdded;

  /// Series appended to the Binge queue.
  final int queueAdded;
  final int cloudStreamReposAdded;
}

/// The backup feature's entry point. Stores the app doesn't have yet (no Binge queue, no CloudStream) are null and
/// their part of a backup is skipped on export and left in [RestoreResult] on restore.
class BackupService {
  BackupService({
    required this.db,
    required this.codec,
    this.settings,
    this.queue,
    this.mangaRepos,
    this.cloudStream,
    this.restoresExtensionRepos = false,
    this.restoreSourcePreferences,
  });

  final YorinDatabase db;
  final BackupCodec codec;
  final SettingsStore? settings;
  final BingeQueueStore? queue;
  final MangaRepoLists? mangaRepos;
  final CloudStreamRepoStore? cloudStream;

  /// Android, where Mihon and Aniyomi APK extensions run: a restore adds the backup's extension repos (106) to the
  /// device's (`manga.localExtensions.repositories`), as native's `ExtensionStoreRestorer` upserts its stores.
  final bool restoresExtensionRepos;

  /// Android: applies the backup's per-source preferences (105) to the extension sources, as native's
  /// `PreferenceRestorer.restoreSource` writes them into each source's SharedPreferences. Null elsewhere.
  final Future<void> Function(List<BackupSourcePreferences> sources)? restoreSourcePreferences;

  /// The backup of this device. [extraSettings] are settings kept outside the store (the novel reader's
  /// `novels.*` keys); the source names come from the installed sources. `extensionRepos` (106) stays empty,
  /// as on iOS; `cloudStreamRepos` (7705) is the Android add-on's repositories (empty on iOS).
  Backup build({
    Map<int, String> sourceNames = const {},
    Map<int, String> mediaSourceNames = const {},
    Map<int, String> novelSourceNames = const {},
    bool includeNovels = true,
    bool fullChapterLists = false,
    bool fullEpisodeLists = false,
    List<BackupSetting> extraSettings = const [],
    BackupParts? parts,
  }) => BackupExporter(db, appId: codec.appId).build(
    _options(
      sourceNames: sourceNames,
      mediaSourceNames: mediaSourceNames,
      novelSourceNames: novelSourceNames,
      includeNovels: includeNovels,
      fullChapterLists: fullChapterLists,
      fullEpisodeLists: fullEpisodeLists,
      extraSettings: extraSettings,
      parts: parts,
    ),
  );

  BackupExportOptions _options({
    required Map<int, String> sourceNames,
    required Map<int, String> mediaSourceNames,
    required Map<int, String> novelSourceNames,
    required bool includeNovels,
    required bool fullChapterLists,
    required bool fullEpisodeLists,
    required List<BackupSetting> extraSettings,
    BackupParts? parts,
  }) {
    final store = settings;
    return BackupExportOptions(
      sourceNames: sourceNames,
      mediaSourceNames: mediaSourceNames,
      novelSourceNames: novelSourceNames,
      includeNovels: includeNovels,
      fullChapterLists: fullChapterLists,
      fullEpisodeLists: fullEpisodeLists,
      settings: store == null ? extraSettings : backupSettingsFrom(store, extra: extraSettings),
      queue: queue?.backupQueue() ?? const [],
      // The lists, then the kept rows; the exporter adds the database kinds and lists each address once.
      mangaRepos: [...?mangaRepos?.current(), if (store != null) ...keptMangaRepos(store)],
      cloudStreamRepos: cloudStreamReposToBackup(cloudStream?.current() ?? const []),
      parts: parts,
    );
  }

  /// [export] read and encoded on a background isolate, against its own read-only connection: a big library (tens
  /// of thousands of chapters) took seconds, and automatic backups run at launch and when the app goes to the
  /// background, where on Android a busy UI isolate is a busy main thread ("isn't responding").
  Future<Uint8List> exportOffMain({
    Map<int, String> sourceNames = const {},
    Map<int, String> mediaSourceNames = const {},
    Map<int, String> novelSourceNames = const {},
    bool includeNovels = true,
    bool fullChapterLists = false,
    bool fullEpisodeLists = false,
    List<BackupSetting> extraSettings = const [],
    BackupParts? parts,
  }) {
    final options = _options(
      sourceNames: sourceNames,
      mediaSourceNames: mediaSourceNames,
      novelSourceNames: novelSourceNames,
      includeNovels: includeNovels,
      fullChapterLists: fullChapterLists,
      fullEpisodeLists: fullEpisodeLists,
      extraSettings: extraSettings,
      parts: parts,
    );
    return readOffMainIsolate(db, databaseFilePath(db), (options: options, codec: codec), _exportBytes);
  }

  /// The gzipped `.tachibk` bytes of [build].
  Uint8List export({
    Map<int, String> sourceNames = const {},
    Map<int, String> mediaSourceNames = const {},
    Map<int, String> novelSourceNames = const {},
    bool includeNovels = true,
    bool fullChapterLists = false,
    bool fullEpisodeLists = false,
    List<BackupSetting> extraSettings = const [],
    BackupParts? parts,
  }) => codec.encode(
    build(
      sourceNames: sourceNames,
      mediaSourceNames: mediaSourceNames,
      novelSourceNames: novelSourceNames,
      includeNovels: includeNovels,
      fullChapterLists: fullChapterLists,
      fullEpisodeLists: fullEpisodeLists,
      extraSettings: extraSettings,
      parts: parts,
    ),
  );

  /// Reads a `.tachibk` (or bare protobuf) and restores it. Throws `BackupFormatException` when it isn't one.
  Future<BackupRestoreOutcome> restoreFile(
    List<int> file, {
    bool includeNovels = true,
    int? now,
    RestoreParts? parts,
  }) async {
    // Decoded and written on a background isolate: a big library took seconds, and on Android the UI isolate is the
    // main thread ("isn't responding", and the Restore button looked dead while it ran).
    final result = await writeOffMainIsolate(
      db,
      restoreTables,
      (file: file, codec: codec, now: now, includeNovels: includeNovels && (parts?.novels ?? true), parts: parts),
      _decodeAndRestore,
    );
    return _finish(result);
  }

  /// Restores [backup]: the database in one transaction, then the settings the store knows, the manga repos (a
  /// union), the Binge queue (merged after the settings, as docs/media-backup-format.md asks) and the CloudStream
  /// repositories. Nothing on the device is removed.
  Future<BackupRestoreOutcome> restore(
    Backup backup, {
    bool includeNovels = true,
    int? now,
    RestoreParts? parts,
  }) async {
    final result = await writeOffMainIsolate(
      db,
      restoreTables,
      (backup: backup, now: now, includeNovels: includeNovels && (parts?.novels ?? true), parts: parts),
      _restoreDecoded,
    );
    return _finish(result);
  }

  /// What a restore does after the database: settings, repos, the Binge queue and CloudStream's repos.
  Future<BackupRestoreOutcome> _finish(RestoreResult result) async {
    final store = settings;
    final applied = store == null || result.settings.isEmpty
        ? const <String>{}
        : await restoreSettingsInto(store, result.settings);

    var reposAdded = 0;
    final lists = mangaRepos;
    if (lists != null && result.mangaRepos.isNotEmpty) {
      final kept = store == null ? const <BackupMangaSourceRepo>[] : keptMangaRepos(store);
      final merged = mangaReposMerge(
        result.mangaRepos,
        local: [for (final r in [...lists.current(), ...kept]) (url: r.url, kind: r.kind)],
        runs: lists.runs,
      );
      // The database kinds were restored with the database; the rest join their lists, or are kept unrun.
      final added = merged.added;
      final toLists = [
        for (final r in added)
          if (!databaseMangaRepoKinds.contains(r.kind) || r.kind == BackupMangaSourceRepo.kindIReader) r,
      ];
      if (toLists.isNotEmpty) await lists.add(toLists);
      if (store != null) await keepMangaRepos(store, merged.kept);
      reposAdded = added.length;
    }

    var extensionReposAdded = 0;
    if (restoresExtensionRepos && store != null && result.extensionRepos.isNotEmpty) {
      final current = store.get(SettingKeys.localExtensionRepositories);
      final added = extensionReposToRestore(result.extensionRepos, current);
      if (added.isNotEmpty) await store.set(SettingKeys.localExtensionRepositories, [...current, ...added]);
      extensionReposAdded = added.length;
      // The store row carries its signing key (`BackupExtensionStore.signingKey`): kept beside the address, so the
      // repository trusts its extensions before its index has been read.
      final keyLines = extensionRepositoryKeysToRestore(result.extensionRepos, store.get(SettingKeys.localExtensionRepositoryKeys));
      if (keyLines != null) await store.set(SettingKeys.localExtensionRepositoryKeys, keyLines);
    }

    final applySourcePreferences = restoreSourcePreferences;
    if (applySourcePreferences != null && result.sourcePreferences.isNotEmpty) {
      try {
        await applySourcePreferences(result.sourcePreferences);
      } catch (_) {
        // Native logs a preference it can't restore and goes on; a host that is not there restores none.
      }
    }

    var queueAdded = 0;
    final queueStore = queue;
    if (queueStore != null && result.queue.isNotEmpty) {
      final local = queueStore.backupQueue();
      final merged = mergeBingeQueue(local: local, backup: result.queue);
      queueAdded = merged.length - local.length;
      await queueStore.saveQueue(merged);
    }

    var cloudStreamAdded = 0;
    final cs = cloudStream;
    if (cs != null && result.cloudStreamRepos.isNotEmpty) {
      final local = cs.current();
      final merged = mergeCloudStreamRepos(
        local: local,
        backup: result.cloudStreamRepos,
      );
      cloudStreamAdded = merged.length - local.length;
      await cs.save(merged);
    }

    return BackupRestoreOutcome(
      result,
      settingsApplied: applied,
      mangaReposAdded: reposAdded + extensionReposAdded,
      queueAdded: queueAdded,
      cloudStreamReposAdded: cloudStreamAdded,
    );
  }
}

RestoreResult _decodeAndRestore(
  YorinDatabase db,
  ({List<int> file, BackupCodec codec, int? now, bool includeNovels, RestoreParts? parts}) args,
) {
  final backup = args.codec.decode(args.file);
  return BackupRestorer(db).restore(
    args.parts == null ? backup : restrictedTo(backup, args.parts!),
    now: args.now,
    includeNovels: args.includeNovels,
  );
}

RestoreResult _restoreDecoded(YorinDatabase db, ({Backup backup, int? now, bool includeNovels, RestoreParts? parts}) args) =>
    BackupRestorer(db).restore(
      args.parts == null ? args.backup : restrictedTo(args.backup, args.parts!),
      now: args.now,
      includeNovels: args.includeNovels,
    );

Uint8List _exportBytes(YorinDatabase db, ({BackupExportOptions options, BackupCodec codec}) args) =>
    args.codec.encode(BackupExporter(db, appId: args.codec.appId).build(args.options));

/// The backup's extension repos (106) this device lacks, in the backup's order, each once (compared without a
/// trailing slash or case in the host).
List<String> extensionReposToRestore(List<BackupExtensionRepo> backup, List<String> local) {
  String key(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return url.trim();
    final path = uri.path.endsWith('/') ? uri.path.substring(0, uri.path.length - 1) : uri.path;
    return '${uri.scheme}://${uri.host.toLowerCase()}${uri.hasPort ? ':${uri.port}' : ''}$path${uri.hasQuery ? '?${uri.query}' : ''}';
  }

  final seen = {for (final url in local) key(url)};
  return [
    for (final repo in backup)
      if (repo.indexUrl.trim().isNotEmpty && seen.add(key(repo.indexUrl))) repo.indexUrl.trim(),
  ];
}

/// The key lines after the backup's repos (106) bring their signing keys, or null when nothing changes. A key the
/// backup holds replaces the stored one for the same address, as native's store upsert does.
List<String>? extensionRepositoryKeysToRestore(List<BackupExtensionRepo> backup, List<String> current) {
  var lines = current;
  for (final repo in backup) {
    final key = repo.signingKey.trim();
    if (repo.indexUrl.trim().isEmpty || key.isEmpty) continue;
    lines = withRepositoryKey(lines, repo.indexUrl.trim(), key);
  }
  return lines.join('\n') == current.join('\n') ? null : lines;
}
