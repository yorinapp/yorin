/// This device's copy of the account's setup rows, plus the bookkeeping the sheet shows (iOS
/// `YorinAccount/Setup/SetupMirror.swift`). No Flutter imports.
library;

import 'dart:convert';
import 'dart:io';

import '../cloud_json.dart';
import '../cloud_row.dart';
import 'setup_row.dart';
import 'setup_skips.dart';

/// What became of one setup row on this device, for the sheet.
enum SetupStatus {
  /// Not looked at yet (a new or changed row).
  pending,

  /// Set up, or already here.
  done,
  needsUser,
  failed,

  /// This device can't run it (its format, or a kind it doesn't know).
  unavailable,

  /// A source's choices, waiting until the source is installed.
  later;

  static SetupStatus fromName(String? name) =>
      values.firstWhere((s) => s.name == name, orElse: () => SetupStatus.pending);
}

/// One mirror entry: the last row the account is known to hold (or this device wrote), and what this device did
/// with it.
class SetupMirrorEntry {
  SetupMirrorEntry(this.row);

  SetupRow row;

  /// The device had the item at the last look: only then does removing it write a tombstone.
  bool held = false;

  /// Changed here, still to push.
  bool dirty = false;

  /// The row's `updated_at` this device has dealt with (installed, or looked at and listed).
  Millis? appliedAt;
  SetupStatus status = SetupStatus.pending;
  String? reason;

  /// Set once the "not on this device" group has been shown, after which it is folded into a count.
  bool noticed = false;

  JsonMap toJson() => {
    'row': row.toStorage(),
    'held': held,
    'dirty': dirty,
    'appliedAt': appliedAt,
    'status': status.name,
    'reason': reason,
    'noticed': noticed,
  };

  static SetupMirrorEntry? fromJson(Object? json) {
    final map = Cj.object(json);
    final row = map == null ? null : SetupRow.fromStorage(map['row']);
    if (row == null) return null;
    return SetupMirrorEntry(row)
      ..held = Cj.boolean(map!['held']) ?? false
      ..dirty = Cj.boolean(map['dirty']) ?? false
      ..appliedAt = Cj.integer(map['appliedAt'])
      ..status = SetupStatus.fromName(Cj.string(map['status']))
      ..reason = Cj.string(map['reason'])
      ..noticed = Cj.boolean(map['noticed']) ?? false;
  }
}

/// One item of a local collection.
class SetupItem {
  const SetupItem({required this.key, required this.data});
  final String key;
  final JsonMap data;
}

/// What a local collection found: the items this device has now, and which keys it looked at completely (a key
/// outside [covers] is never tombstoned: its source couldn't be read this time).
class SetupCollection {
  SetupCollection({required this.items, this.present = const {}, bool Function(String key)? covers})
    : covers = covers ?? ((_) => true);

  final List<SetupItem> items;
  final bool Function(String key) covers;

  /// Keys the device has but has no row to write for: never tombstoned either.
  final Set<String> present;
}

/// Where the mirror keeps its JSON.
abstract interface class SetupMirrorStorage {
  String? read();
  void write(String text);
  void delete();
}

/// The mirror in one file (Application Support/setup-mirror.json).
class FileSetupMirrorStorage implements SetupMirrorStorage {
  FileSetupMirrorStorage(this.path);
  final String path;

  @override
  String? read() {
    final file = File(path);
    try {
      return file.existsSync() ? file.readAsStringSync() : null;
    } on FileSystemException {
      return null;
    }
  }

  @override
  void write(String text) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    final temp = File('$path.tmp')..writeAsStringSync(text, flush: true);
    temp.renameSync(path);
  }

  @override
  void delete() {
    final file = File(path);
    if (file.existsSync()) file.deleteSync();
  }
}

class MemorySetupMirrorStorage implements SetupMirrorStorage {
  String? text;
  @override
  String? read() => text;
  @override
  void write(String text) => this.text = text;
  @override
  void delete() => text = null;
}

/// This device's copy of the account's setup rows (`README`, "Setup").
///
/// Changes made on the device are found by comparing what it has now with the mirror when a sync runs. A row is
/// written only when its material fields differ ([SetupMaterial]).
class SetupMirror {
  SetupMirror(this._storage) {
    final text = _storage?.read();
    if (text != null && text.isNotEmpty) {
      try {
        final json = Cj.object(jsonDecode(text));
        for (final e in (Cj.object(json?['entries']) ?? const <String, Object?>{}).entries) {
          final entry = SetupMirrorEntry.fromJson(e.value);
          if (entry != null) _entries[e.key] = entry;
        }
        _lastChange = Cj.integer(json?['lastChange']);
      } on FormatException {
        // A damaged file starts over; the next sync collects again.
      }
    }
  }

  final SetupMirrorStorage? _storage;
  final _entries = <String, SetupMirrorEntry>{};
  Millis? _lastChange;

  Map<String, SetupMirrorEntry> get entries => Map.unmodifiable(_entries);

  /// When a sync last set something up on this device.
  Millis? get lastChange => _lastChange;

  void forget() {
    _entries.clear();
    _lastChange = null;
    _storage?.delete();
  }

  void _save() {
    _storage?.write(jsonEncode({
      'entries': {for (final e in _entries.entries) e.key: e.value.toJson()},
      'lastChange': _lastChange,
    }));
  }

  void commit() => _save();

  // Pull.

  /// Merges pulled rows by the contract's rule. Returns how many rows changed here.
  int merge(List<SetupRow> rows, {required bool firstSync, required Millis now}) {
    var changed = 0;
    for (final incoming in rows) {
      final local = _entries[incoming.key];
      switch (SetupMerge.resolve(local?.row, incoming, firstSync: firstSync)) {
        case SetupMergeOutcome.takeIncoming:
          final entry = local ?? SetupMirrorEntry(incoming);
          entry
            ..row = incoming
            ..dirty = false
            ..appliedAt = null
            ..status = SetupStatus.pending
            ..reason = null;
          _entries[incoming.key] = entry;
          changed++;
        case SetupMergeOutcome.keepAndRestamp:
          _entries[incoming.key]!
            ..row.updatedAt = now
            ..dirty = true;
        case SetupMergeOutcome.keepLocal:
          break;
      }
    }
    _save();
    return changed;
  }

  // Collect.

  /// Compares the device with the mirror and stamps what changed ([now] is on the server's clock). Returns how many
  /// rows it wrote.
  int collect(SetupCollection collection, {required Millis now}) {
    var written = 0;
    final seen = <String>{};
    for (final item in collection.items) {
      seen.add(item.key);
      final entry = _entries[item.key];
      if (entry == null) {
        _entries[item.key] = SetupMirrorEntry(SetupRow(key: item.key, data: Map.of(item.data), updatedAt: now))
          ..held = true
          ..dirty = true
          ..appliedAt = now
          ..status = SetupStatus.done;
        written++;
        continue;
      }
      entry.held = true;
      if (entry.row.deleted) {
        // A tombstone still waiting to be applied here is not a reinstall; anything else is.
        if (entry.appliedAt != entry.row.updatedAt) continue;
        entry
          ..row = SetupRow(key: item.key, data: Map.of(item.data), updatedAt: now)
          ..dirty = true
          ..appliedAt = now
          ..status = SetupStatus.done;
        written++;
      } else if (entry.appliedAt == entry.row.updatedAt &&
          SetupMaterial.differs(entry.row.kind, entry.row.data, item.data)) {
        // Unknown fields travel on; the device's fields overwrite theirs.
        entry.row.data = {...entry.row.data, ...item.data};
        entry.row.updatedAt = now;
        entry
          ..dirty = true
          ..appliedAt = now;
        written++;
      } else if (entry.appliedAt == entry.row.updatedAt && entry.status != SetupStatus.done) {
        entry
          ..status = SetupStatus.done
          ..reason = null;
      }
    }
    for (final MapEntry(:key, value: entry) in _entries.entries) {
      if (seen.contains(key)) continue;
      if (!entry.held || entry.row.deleted || collection.present.contains(key) || !collection.covers(key)) continue;
      // Held and gone: the user removed it here.
      entry
        ..row = SetupRow(key: key, kind: entry.row.kind, updatedAt: now, deleted: true)
        ..held = false
        ..dirty = true
        ..appliedAt = now
        ..status = SetupStatus.done;
      written++;
    }
    _save();
    return written;
  }

  // Push.

  List<SetupRow> dirtyRows() =>
      (_entries.values.where((e) => e.dirty).map((e) => e.row).toList()..sort((a, b) => a.updatedAt.compareTo(b.updatedAt)));

  /// Marks rows pushed, unless they changed again meanwhile.
  void recordPushed(List<SetupRow> rows) {
    for (final row in rows) {
      final entry = _entries[row.key];
      if (entry != null && entry.row.updatedAt == row.updatedAt) entry.dirty = false;
    }
    _save();
  }

  // Apply.

  /// The rows the plan looks at: new or changed ones, and the ones still waiting on the user or a source. Keys in
  /// [skipping], and what depends on a skipped repository, are never planned, even when listed in [including]; a
  /// tombstone is. [only] limits the plan to those keys.
  List<SetupRow> toPlan({Set<String> including = const {}, Set<String> skipping = const {}, Set<String>? only}) {
    final hidden = SetupSkips.effective(skipping, _entries.values.map((e) => e.row).toList());
    return _entries.values
        .where((e) => e.row.deleted || !hidden.contains(e.row.key))
        .where((e) => only?.contains(e.row.key) ?? true)
        .where(
          (e) =>
              e.appliedAt != e.row.updatedAt ||
              e.status == SetupStatus.later ||
              e.status == SetupStatus.needsUser ||
              including.contains(e.row.key),
        )
        .map((e) => e.row)
        .toList();
  }

  /// [skipped] without the keys whose row is deleted or gone.
  Set<String> prunedSkips(Set<String> skipped) =>
      SetupSkips.pruned(skipped, _entries.values.map((e) => e.row).toList());

  /// [key] and, when it is a repository, the rows that depend on it.
  Set<String> keysWithDependents(String key) =>
      {...SetupSkips.dependentsOf(key, _entries.values.map((e) => e.row).toList()), key};

  void record(String key, SetupStatus status, {String? reason, bool applied = true}) {
    final entry = _entries[key];
    if (entry == null) return;
    entry
      ..status = status
      ..reason = reason;
    if (applied) entry.appliedAt = entry.row.updatedAt;
  }

  /// A row's tombstone applied here: the device no longer holds it.
  void recordRemoved(String key) {
    final entry = _entries[key];
    if (entry == null) return;
    entry
      ..held = false
      ..status = SetupStatus.done
      ..appliedAt = entry.row.updatedAt;
  }

  void markNoticed() {
    for (final entry in _entries.values) {
      if (entry.status == SetupStatus.unavailable && !entry.noticed) entry.noticed = true;
    }
    _save();
  }

  void setLastChange(Millis? time) {
    _lastChange = time;
    _save();
  }

  /// Replaces the mirror with [entries] (a debug seed's sample setup).
  void debugFill(List<SetupMirrorEntry> entries, {Millis? lastChange}) {
    _entries
      ..clear()
      ..addEntries(entries.map((e) => MapEntry(e.row.key, e)));
    _lastChange = lastChange;
  }
}

/// The fields of a row's `data` that count as a change made on this device.
abstract final class SetupMaterial {
  static List<String> fields(String kind) => switch (kind) {
    'repo' => const ['url', 'kind', 'signing_key'],
    'ext' || 'plugin' => const ['repo_url'],
    'media' => const ['repo_url', 'key', 'settings'],
    'nuvio' => const ['repo_url', 'id', 'enabled'],
    'addon' => const ['transport_url', 'enabled', 'needs_secret'],
    'server' => const ['url', 'user'],
    'source' => const ['pinned', 'hidden', 'settings'],
    'langs' => const ['codes'],
    _ => const [],
  };

  static bool differs(String kind, JsonMap old, JsonMap fresh) =>
      fields(kind).any((f) => !Cj.equals(_normalized(old[f]), _normalized(fresh[f])));

  /// Missing, null and "empty" compare equal.
  static Object? _normalized(Object? value) {
    if (value == null) return null;
    if (value is Map && value.isEmpty) return null;
    if (value is List && value.isEmpty) return null;
    if (value is String && value.isEmpty) return null;
    if (value == false) return null;
    return value;
  }
}

/// Which settings never leave the device (`README`, "Setup › Secrets never appear").
abstract final class SetupSecrets {
  static const words = ['password', 'passwd', 'token', 'secret', 'apikey', 'api_key', 'cookie', 'session'];

  static bool isSecretKey(String key) {
    final lowered = key.toLowerCase();
    return words.any(lowered.contains);
  }

  /// [settings] without the secret ones.
  static JsonMap filter(JsonMap settings) =>
      {for (final e in settings.entries) if (!isSecretKey(e.key)) e.key: e.value};
}
