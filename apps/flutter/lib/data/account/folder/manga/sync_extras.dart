/// What folder sync carries besides the database (iOS `AppSyncExtras`, `SyncedSettings`, `SyncSettingsLedger`): the
/// synced settings, and custom covers as small JPEGs in `<folder>/Shiori Sync/covers/<name>.jpg`, named by the first
/// sixteen bytes of their SHA-256 in hex. The JSON is `SyncExtras` (`st`, `cv`) of `sync_model.dart`, the format of
/// `contracts/fixtures/folder-sync`. No Flutter imports.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../db/yorin_database.dart';
import '../../../settings/setting_keys.dart';
import '../../../settings/setting_value.dart';
import '../../../settings/settings_store.dart';
import 'sync_model.dart';
import 'sync_storage.dart';

/// The folder every cover is kept in.
const syncCoversDirectory = 'covers';

/// A synced setting's JSON: `{"b": true}`, `{"i": 2}`, `{"d": 1.5}`, `{"s": "dark"}` or `{"a": ["x"]}`.
SyncSettingValue settingToSync(SettingValue value) => switch (value) {
  BoolSetting(:final value) => {'b': value},
  IntSetting(:final value) => {'i': value},
  DoubleSetting(:final value) => {'d': value},
  StringSetting(:final value) => {'s': value},
  StringsSetting(:final value) => {'a': value},
};

/// The setting a synced JSON value stands for; null when its tag is not one this build knows.
SettingValue? settingFromSync(SyncSettingValue json) {
  if (json['b'] is bool) return BoolSetting(json['b']! as bool);
  if (json['i'] is int) return IntSetting(json['i']! as int);
  if (json['d'] is num) return DoubleSetting((json['d']! as num).toDouble());
  if (json['s'] is String) return StringSetting(json['s']! as String);
  final a = json['a'];
  if (a is List && a.every((e) => e is String)) return StringsSetting(a.cast<String>());
  return null;
}

bool _same<T>(Stamped<T> a, Stamped<T> b) => a.at == b.at && a.canonical == b.canonical;

/// This device's settings as last seen, each with when it changed (iOS `SyncSettingsLedger`). `note` records what
/// changed since; `adopt` takes in a merge and says what to write back.
class SyncSettingsLedger {
  SyncSettingsLedger({Map<String, Stamped<SyncSettingValue>>? entries, this.started = false}) : entries = entries ?? {};

  final Map<String, Stamped<SyncSettingValue>> entries;

  /// False until the first `note`: values from before sync was tracking carry time 0, so a real change on any device
  /// beats them. This is what keeps an updated phone, whose settings were just written from the old app's defaults,
  /// from overwriting another device's newer choice.
  bool started;

  /// Records the current values. Returns whether anything changed.
  bool note(Map<String, SyncSettingValue> current, {required Millis now}) {
    var changed = false;
    current.forEach((key, value) {
      final known = entries[key];
      if (known != null && swiftJson(known.value) == swiftJson(value)) return;
      entries[key] = Stamped(value, started ? now : 0);
      changed = true;
    });
    if (!started) {
      started = true;
      changed = true;
    }
    return changed;
  }

  /// Takes in merged settings and returns the values to write here: those that differ from what this device has.
  /// [accepts] filters out keys or values this build does not use.
  Map<String, SyncSettingValue> adopt(
    Map<String, Stamped<SyncSettingValue>> merged,
    bool Function(String key, SyncSettingValue value) accepts,
  ) {
    final writes = <String, SyncSettingValue>{};
    merged.forEach((key, stamped) {
      if (!accepts(key, stamped.value)) return;
      final local = entries[key];
      if (local != null && _same(local, stamped)) return;
      if (local != null && _same(local.merged(stamped), local)) return;
      if (local == null || local.canonical != stamped.canonical) writes[key] = stamped.value;
      entries[key] = stamped;
    });
    return writes;
  }

  Object? toJson() => {
    'started': started,
    'entries': {for (final e in entries.entries) e.key: e.value.toJson()},
  };

  static SyncSettingsLedger read(String text) {
    if (text.isEmpty) return SyncSettingsLedger();
    try {
      final json = jsonDecode(text);
      if (json is! Map) return SyncSettingsLedger();
      final ledger = SyncSettingsLedger(started: json['started'] == true);
      final entries = json['entries'];
      if (entries is Map) {
        entries.forEach((k, v) {
          if (k is String && v is List && v.length >= 2 && v[0] is Map) {
            ledger.entries[k] = Stamped(Map<String, Object?>.from(v[0] as Map), (v[1] as num).toInt());
          }
        });
      }
      return ledger;
    } on Object {
      return SyncSettingsLedger();
    }
  }
}

/// When a custom cover last changed (milliseconds) and the name of its copy in the sync folder: null until it has
/// been published, and for a reset cover (iOS `CoverSyncEntry`).
class CoverSyncEntry {
  const CoverSyncEntry(this.changedAt, this.name);

  final Millis changedAt;
  final String? name;

  Map<String, Object?> toJson() => {'changedAt': changedAt, if (name != null) 'name': name};

  static CoverSyncEntry? read(Object? json) {
    if (json is! Map || json['changedAt'] is! num) return null;
    return CoverSyncEntry((json['changedAt']! as num).toInt(), json['name'] as String?);
  }
}

/// The app's custom covers, as folder sync needs them (iOS `CustomCovers`).
abstract interface class SyncCoverPort {
  /// The manga ids that have a custom cover now.
  Future<Set<int>> withCover();

  /// The sync log: when each cover was last set or reset, and its name in the folder.
  Future<Map<int, CoverSyncEntry>> log();

  /// When the cover file last changed (milliseconds), for covers set before the log existed.
  Future<Millis> version(int mangaId);

  /// A small JPEG of the cover, or null when it cannot be read.
  Future<Uint8List?> syncCopy(int mangaId);

  Future<void> logChange(CoverSyncEntry entry, int mangaId);

  /// Another device's cover ([data]) or reset (null). Throws a [FormatException] when [data] is not an image.
  Future<void> applySynced(Uint8List? data, {required String? name, required Millis changedAt, required int mangaId});
}

/// A manga's id and its key in the sync files.
abstract interface class SyncMangaLookup {
  SyncMangaKey? keyOf(int mangaId);
  int? idOf(SyncMangaKey key);
}

/// The manga table as a [SyncMangaLookup].
class DatabaseMangaLookup implements SyncMangaLookup {
  const DatabaseMangaLookup(this.database);

  final YorinDatabase database;

  @override
  SyncMangaKey? keyOf(int mangaId) {
    final rows = database.raw.select('SELECT source, url FROM mangas WHERE _id = ?', [mangaId]);
    if (rows.isEmpty) return null;
    return SyncMangaKey((rows.first['source']! as num).toInt(), rows.first['url']! as String);
  }

  @override
  int? idOf(SyncMangaKey key) {
    final rows = database.raw.select('SELECT _id FROM mangas WHERE source = ? AND url = ?', [key.source, key.url]);
    return rows.isEmpty ? null : (rows.first['_id']! as num).toInt();
  }
}

/// The settings and covers a folder sync reads and writes (iOS `SyncExtrasStore`).
abstract interface class SyncExtrasStore {
  Future<SyncExtras> localExtras(SyncStorage storage);

  /// Writes what the merge says to this device and returns how many things changed with the extras to publish.
  Future<({int changed, SyncExtras extras})> apply(SyncExtras merged, SyncStorage storage);
}

class AppSyncExtras implements SyncExtrasStore {
  AppSyncExtras({required this.settings, required this.covers, required this.manga, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final SettingsStore settings;
  final SyncCoverPort covers;
  final SyncMangaLookup manga;
  final DateTime Function() _clock;

  /// Where the ledger lives, next to the settings it describes.
  static const ledgerKey = StringKey('sync_settings_ledger', SettingKind.string, '', synced: false);

  /// The days the reading goal was met only grow: a device keeps its own and adds the others'.
  static const unionKeys = {'habits_met_days'};

  // MARK: Settings

  /// What this device syncs and has set (iOS `SyncedSettings.values`).
  Map<String, SyncSettingValue> currentSettings() => {
    for (final e in settings.backupSettings().entries) e.key: settingToSync(e.value),
  };

  /// Whether this build syncs [key] and [value] has the type it stores under it.
  static bool accepts(String key, SyncSettingValue value) {
    final known = SettingKeys.byName[key];
    final parsed = settingFromSync(value);
    return known != null && known.synced && parsed != null && parsed.kind == known.kind;
  }

  SyncSettingsLedger _ledger() => SyncSettingsLedger.read(settings.get(ledgerKey));

  Future<void> _save(SyncSettingsLedger ledger) => settings.set(ledgerKey, swiftJson(ledger.toJson()));

  /// Stamps settings that changed since last time with now (iOS `noteSettings`). The first time, everything is
  /// stamped 0, the oldest time, so a real change anywhere beats what this device had before sync.
  Future<SyncSettingsLedger> noteSettings() async => (await _note()).ledger;

  /// [noteSettings] for the settings watcher: whether a setting changed since the last note.
  Future<bool> noteChanged() async => (await _note()).changed;

  Future<({SyncSettingsLedger ledger, bool changed})> _note() async {
    final ledger = _ledger();
    final changed = ledger.note(currentSettings(), now: _clock().millisecondsSinceEpoch);
    if (changed) await _save(ledger);
    return (ledger: ledger, changed: changed);
  }

  Future<void> _write(Map<String, SyncSettingValue> writes) async {
    final values = <String, SettingValue>{};
    writes.forEach((key, json) {
      var value = settingFromSync(json);
      if (value == null) return;
      if (unionKeys.contains(key) && value is StringsSetting) {
        value = StringsSetting(({..._ownStrings(key), ...value.value}.toList()..sort()));
      }
      values[key] = value;
    });
    await settings.restoreSettings(values);
  }

  List<String> _ownStrings(String key) {
    final mine = settings.backupSettings()[key];
    return mine is StringsSetting ? mine.value : const [];
  }

  // MARK: SyncExtrasStore

  @override
  Future<SyncExtras> localExtras(SyncStorage storage) async {
    final ledger = await noteSettings();
    return SyncExtras(settings: {...ledger.entries}, covers: await _localCovers(storage));
  }

  @override
  Future<({int changed, SyncExtras extras})> apply(SyncExtras merged, SyncStorage storage) async {
    final ledger = await noteSettings();
    final writes = ledger.adopt(merged.settings, accepts);
    // The ledger first, so what watches the settings sees nothing new when the values land.
    await _save(ledger);
    await _write(writes);
    var changed = writes.length;
    final local = await _localCovers(storage);
    final keys = merged.covers.keys.toList()..sort();
    for (final key in keys) {
      final stamped = merged.covers[key]!;
      final mine = local[key];
      if (mine != null && (_same(mine, stamped) || _same(mine.merged(stamped), mine))) continue;
      if (await _applyCover(stamped, key, mine, storage)) changed++;
    }
    return (changed: changed, extras: await localExtras(storage));
  }

  // MARK: Covers

  static String coverName(List<int> jpeg) =>
      sha256.convert(jpeg).bytes.take(16).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static String coverFile(String name) => '$name.jpg';

  Future<Map<String, Stamped<String?>>> _localCovers(SyncStorage storage) async {
    final result = <String, Stamped<String?>>{};
    final with_ = await covers.withCover();
    final log = await covers.log();
    final ids = {...with_, ...log.keys}.toList()..sort();
    for (final id in ids) {
      final key = manga.keyOf(id);
      if (key == null) continue;
      final entry = log[id];
      final changedAt = entry?.changedAt ?? await covers.version(id);
      if (!with_.contains(id)) {
        if (entry != null) result[key.stored] = Stamped<String?>(null, changedAt);
        continue;
      }
      final known = entry?.name;
      if (known != null && await storage.exists(syncCoversDirectory, coverFile(known))) {
        result[key.stored] = Stamped<String?>(known, changedAt);
        continue;
      }
      final jpeg = await covers.syncCopy(id);
      if (jpeg == null) continue;
      final name = known ?? coverName(jpeg);
      if (!await storage.exists(syncCoversDirectory, coverFile(name))) {
        await storage.write(syncCoversDirectory, coverFile(name), jpeg);
      }
      if (known == null) await covers.logChange(CoverSyncEntry(changedAt, name), id);
      result[key.stored] = Stamped<String?>(name, changedAt);
    }
    return result;
  }

  /// Takes another device's cover (or reset) for one manga. False when there is nothing to do yet: the manga is not
  /// here, or the cover is still downloading.
  Future<bool> _applyCover(Stamped<String?> stamped, String key, Stamped<String?>? mine, SyncStorage storage) async {
    final mangaKey = _parseKey(key);
    final id = mangaKey == null ? null : manga.idOf(mangaKey);
    if (id == null) return false;
    if (mine != null && mine.canonical == stamped.canonical) {
      // The same cover, changed later elsewhere: only the time moves on.
      await covers.logChange(CoverSyncEntry(stamped.at, stamped.value), id);
      return false;
    }
    final name = stamped.value;
    if (name == null) {
      await covers.applySynced(null, name: null, changedAt: stamped.at, mangaId: id);
      return mine != null;
    }
    final data = await storage.read(syncCoversDirectory, coverFile(name));
    if (data == null) return false;
    try {
      await covers.applySynced(Uint8List.fromList(data), name: name, changedAt: stamped.at, mangaId: id);
    } on FormatException {
      // Not an image: leave this device's cover as it is.
      return false;
    }
    return true;
  }

  static SyncMangaKey? _parseKey(String key) {
    final split = key.indexOf('\n');
    if (split < 0) return null;
    final source = int.tryParse(key.substring(0, split));
    return source == null ? null : SyncMangaKey(source, key.substring(split + 1));
  }
}
