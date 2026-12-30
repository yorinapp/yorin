/// Smart categories (iOS `SmartCategories.swift`): categories the library fills on its own from rules, stored as JSON
/// under `library_smart_categories` (synced, as on iOS). Plain Dart logic plus the providers the Library reads.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../data/db/repositories/manga_repository.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../browse/browse_prefs.dart';
import '../library/library_logic.dart';
import '../library/library_providers.dart';
import 'settings_providers.dart';
import '../../l10n/l10n.dart';

abstract final class SmartCategoryKeys {
  static const categories = StringKey('library_smart_categories', SettingKind.string, '');

  /// A display preference of this device: not synced.
  static const hideCoveredDefault = BoolKey('library_hide_covered_default', SettingKind.bool, false, synced: false);

  /// Stored categories (Default included) switched off under "Show in library", as ids.
  static const hiddenCategories = StringsKey('library_hidden_categories', SettingKind.strings, [], synced: false);
}

/// The tracker statuses a rule can name (iOS `TrackStatusBadge`, raw values rank which wins).
enum SmartTrackStatus {
  planToRead,
  reading,
  onHold,
  dropped,
  completed;

  String titleIn(L10n l10n) => switch (this) {
    planToRead => l10n.settingsSmartTrackPlanToRead,
    reading => l10n.settingsSmartTrackReading,
    onHold => l10n.settingsSmartTrackOnHold,
    dropped => l10n.settingsSmartTrackDropped,
    completed => l10n.settingsSmartTrackCompleted,
  };

  /// [titleIn] in the device's language.
  String get title => titleIn(currentL10n());
}

enum SmartRuleKind {
  unreadAtLeast(10),
  hasUnread(0),
  genreIs(0),
  genreIsNot(0),
  sourceIs(0),
  trackerStatus(1),
  sourceStatus(1),
  updatedWithin(7),
  lastReadWithin(14),
  lastReadOlderThan(30),
  downloaded(0),
  inCategory(0);

  const SmartRuleKind(this.defaultValue);

  /// The rule picker's title.
  String titleIn(L10n l10n) => switch (this) {
    unreadAtLeast => l10n.settingsSmartKindUnreadAtLeast,
    hasUnread => l10n.settingsSmartKindHasUnread,
    genreIs => l10n.settingsSmartKindGenreIs,
    genreIsNot => l10n.settingsSmartKindGenreIsNot,
    sourceIs => l10n.settingsSmartKindSourceIs,
    trackerStatus => l10n.settingsSmartKindTrackerStatus,
    sourceStatus => l10n.settingsSmartKindPublishingStatus,
    updatedWithin => l10n.settingsSmartKindUpdatedWithin,
    lastReadWithin => l10n.settingsSmartKindLastReadWithin,
    lastReadOlderThan => l10n.settingsSmartKindLastReadMoreThan,
    downloaded => l10n.settingsSmartKindDownloaded,
    inCategory => l10n.settingsSmartKindInCategory,
  };

  /// [titleIn] in the device's language.
  String get title => titleIn(currentL10n());

  /// What a new rule of this kind starts with.
  final int defaultValue;

  bool get takesDays => this == updatedWithin || this == lastReadWithin || this == lastReadOlderThan;

  static SmartRuleKind? byName(String? name) {
    for (final k in values) {
      if (k.name == name) return k;
    }
    return null;
  }
}

/// One condition. [value] holds the number (count, days, source id or a raw status) and [text] the genre or category
/// name, depending on the kind.
class SmartRule {
  SmartRule(this.kind, {int? value, this.text = ''}) : value = value ?? kind.defaultValue;

  final SmartRuleKind kind;
  int value;
  String text;

  SmartRule copy() => SmartRule(kind, value: value, text: text);

  Map<String, Object?> toJson() => {'kind': kind.name, 'value': value, 'text': text};

  /// Null for a kind this build doesn't know (a newer build's rule is dropped).
  static SmartRule? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = SmartRuleKind.byName(json['kind'] as String?);
    if (kind == null) return null;
    return SmartRule(kind, value: (json['value'] as num?)?.toInt() ?? 0, text: (json['text'] as String?) ?? '');
  }

  @override
  bool operator ==(Object other) => other is SmartRule && other.kind == kind && other.value == value && other.text == text;

  @override
  int get hashCode => Object.hash(kind, value, text);

  /// Publishing statuses a source reports, in the picker's order.
  static const sourceStatusValues = [1, 2, 4, 6, 5, 3, 0];

  /// A publishing status's [select] name for the localized messages.
  static String sourceStatusName(int status) => switch (status) {
    1 => 'ongoing',
    2 => 'completed',
    4 => 'publishingFinished',
    6 => 'onHiatus',
    5 => 'cancelled',
    3 => 'licensed',
    _ => 'unknown',
  };

  /// Publishing statuses a source reports, for the picker.
  static List<(int, String)> sourceStatuses(L10n l10n) => [
    for (final s in sourceStatusValues) (s, l10n.settingsSmartPublishingStatus(sourceStatusName(s))),
  ];
}

class SmartCategory {
  SmartCategory({
    String? id,
    required this.name,
    this.matchAll = true,
    List<SmartRule>? rules,
    this.sort = '',
    this.hidden = false,
  }) : id = id ?? newSyncUuid(),
       rules = rules ?? [];

  final String id;
  String name;

  /// All rules must match, or any one of them.
  bool matchAll;
  List<SmartRule> rules;

  /// The category's own sort, as a J2K one-letter code; empty follows the library sort.
  String sort;

  /// Switched off in Settings > Library > Categories: kept, but not shown in the library.
  bool hidden;

  static const marker = '✨';

  String get displayName => '$marker $name';

  SmartCategory copy() => SmartCategory(
    id: id,
    name: name,
    matchAll: matchAll,
    rules: [for (final r in rules) r.copy()],
    sort: sort,
    hidden: hidden,
  );

  /// Smart categories show in the library as categories with negative ids, stable per category (an FNV-1a hash of
  /// its id, as iOS) so collapsed state and the selected tab survive reordering. Fits a JS-safe 48 bits.
  int get groupId {
    var hash = BigInt.parse('CBF29CE484222325', radix: 16);
    final prime = BigInt.parse('100000001B3', radix: 16);
    final mask = BigInt.parse('FFFFFFFFFFFFFFFF', radix: 16);
    for (final byte in utf8.encode(id.toUpperCase())) {
      hash = ((hash ^ BigInt.from(byte)) * prime) & mask;
    }
    return -(hash & BigInt.parse('FFFFFFFFFFFF', radix: 16)).toInt() - 1;
  }

  /// Older builds don't know `hidden`, so it is only written when on.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'matchAll': matchAll,
    'rules': [for (final r in rules) r.toJson()],
    'sort': sort,
    if (hidden) 'hidden': true,
  };

  static SmartCategory? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    if (id is! String || name is! String) return null;
    return SmartCategory(
      id: id,
      name: name,
      matchAll: (json['matchAll'] as bool?) ?? true,
      rules: [
        for (final r in (json['rules'] as List?) ?? const []) ?SmartRule.fromJson(r),
      ],
      sort: (json['sort'] as String?) ?? '',
      hidden: (json['hidden'] as bool?) ?? false,
    );
  }
}

/// What rules check besides the series.
class SmartRuleContext {
  const SmartRuleContext({
    required this.library,
    this.categoryNames = const {},
    this.trackStatuses = const {},
  });

  final LibraryContext library;

  /// Stored category names by id, for "In category".
  final Map<int, String> categoryNames;

  /// Tracker statuses by manga id ([SmartTrackStatus.index]).
  final Map<int, Set<int>> trackStatuses;
}

abstract final class SmartCategoryLogic {
  static const day = 86400000;

  static bool matches(LibraryManga item, SmartCategory category, SmartRuleContext context) {
    if (category.rules.isEmpty) return false;
    return category.matchAll
        ? category.rules.every((r) => matchesRule(item, r, context))
        : category.rules.any((r) => matchesRule(item, r, context));
  }

  static bool matchesRule(LibraryManga item, SmartRule rule, SmartRuleContext context) {
    switch (rule.kind) {
      case SmartRuleKind.unreadAtLeast:
        return item.unread >= rule.value;
      case SmartRuleKind.hasUnread:
        return item.unread > 0;
      case SmartRuleKind.genreIs:
        return _hasGenre(item, rule.text);
      case SmartRuleKind.genreIsNot:
        return !_hasGenre(item, rule.text);
      case SmartRuleKind.sourceIs:
        return item.manga.source == rule.value;
      case SmartRuleKind.trackerStatus:
        return (context.trackStatuses[item.manga.id] ?? const {}).contains(rule.value);
      case SmartRuleKind.sourceStatus:
        return item.manga.status == rule.value;
      case SmartRuleKind.updatedWithin:
      case SmartRuleKind.lastReadWithin:
      case SmartRuleKind.lastReadOlderThan:
        return _matchesDays(item, rule, context.library.now);
      case SmartRuleKind.downloaded:
        return item.manga.source == localSourceId || context.library.downloadedIds.contains(item.manga.id);
      case SmartRuleKind.inCategory:
        final wanted = _normalized(rule.text);
        return item.categoryIds.any((c) {
          final name = context.categoryNames[c];
          return name != null && _normalized(name) == wanted;
        });
    }
  }

  static bool _matchesDays(LibraryManga item, SmartRule rule, int now) {
    final span = rule.value * day;
    switch (rule.kind) {
      case SmartRuleKind.updatedWithin:
        final latest = item.manga.lastUpdate > item.latestFetch ? item.manga.lastUpdate : item.latestFetch;
        return latest > 0 && now - latest <= span;
      case SmartRuleKind.lastReadWithin:
        return item.lastRead > 0 && now - item.lastRead <= span;
      case SmartRuleKind.lastReadOlderThan:
        return item.lastRead > 0 && now - item.lastRead > span;
      default:
        return false;
    }
  }

  static String _normalized(String text) => text.trim().toLowerCase();

  static List<String> genres(LibraryManga item) => [
    for (final g in (item.manga.genre ?? '').split(','))
      if (_normalized(g).isNotEmpty) _normalized(g),
  ];

  static bool _hasGenre(LibraryManga item, String genre) {
    final wanted = _normalized(genre);
    return wanted.isNotEmpty && genres(item).contains(wanted);
  }

  /// The library groups for smart categories, after the stored ones, in the user's order.
  static List<LibraryGroup> groups(List<LibraryManga> items, List<SmartCategory> smart, SmartRuleContext context) => [
    for (var i = 0; i < smart.length; i++)
      LibraryGroup(
        CategoryRecord(id: smart[i].groupId, name: smart[i].displayName, order: 10000 + i, mangaOrder: smart[i].sort),
        [for (final item in items) if (matches(item, smart[i], context)) item],
      ),
  ];

  /// Whether Default hides: the setting is on, Default has series and every one of them is in a smart group.
  static bool hidesDefault({required bool enabled, required List<int> defaultItems, required List<List<int>> smartGroups}) {
    if (!enabled || defaultItems.isEmpty || smartGroups.isEmpty) return false;
    final covered = {for (final g in smartGroups) ...g};
    return defaultItems.every(covered.contains);
  }

  /// One line describing the rules, for lists.
  /// [l10n] defaults to [currentL10n].
  static String summary(SmartCategory category, {Map<int, String> sourceNames = const {}, L10n? l10n}) {
    final s = l10n ?? currentL10n();
    if (category.rules.isEmpty) return s.settingsSmartNoRules;
    return category.rules
        .map((r) => describe(r, sourceNames: sourceNames, l10n: s))
        .reduce((a, b) => category.matchAll ? s.settingsSmartAnd(a, b) : s.settingsSmartOr(a, b));
  }

  /// [l10n] defaults to [currentL10n].
  static String describe(SmartRule rule, {Map<int, String> sourceNames = const {}, L10n? l10n}) {
    final s = l10n ?? currentL10n();
    switch (rule.kind) {
      case SmartRuleKind.unreadAtLeast:
        return s.settingsSmartDescUnreadAtLeast(rule.value);
      case SmartRuleKind.hasUnread:
        return s.settingsSmartDescHasUnread;
      case SmartRuleKind.genreIs:
        return s.settingsSmartDescGenreIs(rule.text.isEmpty ? '…' : rule.text);
      case SmartRuleKind.genreIsNot:
        return s.settingsSmartDescGenreIsNot(rule.text.isEmpty ? '…' : rule.text);
      case SmartRuleKind.sourceIs:
        final name = sourceNames[rule.value];
        return name == null ? s.settingsSmartDescFromAnySource : s.settingsSmartDescFromSource(name);
      case SmartRuleKind.trackerStatus:
        final i = rule.value;
        final status = i >= 0 && i < SmartTrackStatus.values.length ? SmartTrackStatus.values[i].name : 'any';
        return s.settingsSmartDescOnTracker(status);
      case SmartRuleKind.sourceStatus:
        return s.settingsSmartDescPublishingStatus(SmartRule.sourceStatusName(rule.value));
      case SmartRuleKind.updatedWithin:
        return s.settingsSmartDescUpdatedWithin(rule.value);
      case SmartRuleKind.lastReadWithin:
        return s.settingsSmartDescReadWithin(rule.value);
      case SmartRuleKind.lastReadOlderThan:
        return s.settingsSmartDescNotReadFor(rule.value);
      case SmartRuleKind.downloaded:
        return s.settingsSmartDescDownloaded;
      case SmartRuleKind.inCategory:
        return rule.text.isEmpty ? s.settingsSmartDescInAnyCategory : s.settingsSmartDescInCategory(rule.text);
    }
  }

  /// Starting points offered when creating one.
  /// Named in [l10n]'s language ([currentL10n] by default); a created category keeps its name as user data.
  static List<SmartCategory> presets({int stalledDays = 30, L10n? l10n}) {
    final s = l10n ?? currentL10n();
    return [
      SmartCategory(name: s.settingsSmartPresetBingeReady, rules: [SmartRule(SmartRuleKind.unreadAtLeast, value: 10)]),
      SmartCategory(
        name: s.settingsSmartPresetFinished,
        rules: [SmartRule(SmartRuleKind.trackerStatus, value: SmartTrackStatus.completed.index)],
      ),
      SmartCategory(name: s.settingsSmartPresetUpdatedThisWeek, rules: [SmartRule(SmartRuleKind.updatedWithin, value: 7)]),
      SmartCategory(
        name: s.settingsSmartPresetStalled,
        rules: [SmartRule(SmartRuleKind.hasUnread), SmartRule(SmartRuleKind.lastReadOlderThan, value: stalledDays)],
      ),
    ];
  }

  /// The [presets]' descriptions, by their names in [l10n]'s language.
  static Map<String, String> presetDescriptions(L10n l10n) => {
    l10n.settingsSmartPresetBingeReady: l10n.settingsSmartPresetBingeReadyInfo,
    l10n.settingsSmartPresetFinished: l10n.settingsSmartPresetFinishedInfo,
    l10n.settingsSmartPresetUpdatedThisWeek: l10n.settingsSmartPresetUpdatedThisWeekInfo,
    l10n.settingsSmartPresetStalled: l10n.settingsSmartPresetStalledInfo,
  };

  static List<SmartCategory> decode(String? json) {
    if (json == null || json.isEmpty) return const [];
    try {
      final list = jsonDecode(json);
      if (list is! List) return const [];
      return [for (final c in list) ?SmartCategory.fromJson(c)];
    } on FormatException {
      return const [];
    }
  }

  static String encode(List<SmartCategory> categories) =>
      jsonEncode([for (final c in categories) c.toJson()]);
}

/// The user's smart categories, in order, following the settings store.
class SmartCategoryStore extends Notifier<List<SmartCategory>> {
  @override
  List<SmartCategory> build() => SmartCategoryLogic.decode(ref.watch(stringSettingProvider(SmartCategoryKeys.categories)));

  Future<void> _store(List<SmartCategory> list) async {
    state = list;
    await ref.read(stringSettingProvider(SmartCategoryKeys.categories).notifier).set(SmartCategoryLogic.encode(list));
  }

  /// Adds [category], or replaces the one with its id.
  Future<void> save(SmartCategory category) {
    final list = [...state];
    final index = list.indexWhere((c) => c.id == category.id);
    if (index >= 0) {
      list[index] = category;
    } else {
      list.add(category);
    }
    return _store(list);
  }

  Future<void> delete(String id) => _store([for (final c in state) if (c.id != id) c]);

  Future<void> setHidden(String id, bool hidden) =>
      _store([for (final c in state) if (c.id == id) (c.copy()..hidden = hidden) else c]);

  Future<void> move(int from, int to) {
    final list = [...state];
    final item = list.removeAt(from);
    list.insert(to > from ? to - 1 : to, item);
    return _store(list);
  }

  /// The ones the library shows, in order.
  List<SmartCategory> get visible => [for (final c in state) if (!c.hidden) c];

  /// A smart category's own sort, picked from its library header (iOS `setSort(_:groupID:)`).
  Future<void> setSort(String code, {required int groupId}) =>
      _store([for (final c in state) if (c.groupId == groupId) (c.copy()..sort = code) else c]);

  /// Every smart category follows the library sort again ("reset sorts").
  Future<void> clearSorts() async {
    if (state.every((c) => c.sort.isEmpty)) return;
    await _store([for (final c in state) c.sort.isEmpty ? c : (c.copy()..sort = '')]);
  }
}

final smartCategoryStoreProvider = NotifierProvider<SmartCategoryStore, List<SmartCategory>>(SmartCategoryStore.new);

/// Stored category ids switched off under "Show in library" on this device.
final hiddenCategoryIdsProvider = Provider<Set<int>>((ref) {
  final raw = ref.watch(stringsSettingProvider(SmartCategoryKeys.hiddenCategories));
  return {for (final s in raw) ?int.tryParse(s)};
});

Future<void> setCategoryHidden(WidgetRef ref, int id, bool hidden) {
  final notifier = ref.read(stringsSettingProvider(SmartCategoryKeys.hiddenCategories).notifier);
  final list = [...ref.read(stringsSettingProvider(SmartCategoryKeys.hiddenCategories))]..remove('$id');
  if (hidden) list.add('$id');
  return notifier.set(list);
}

/// Tracker statuses by manga id for the "Tracker status is" rule; the tracking feature overrides it.
final smartTrackStatusesProvider = Provider<Map<int, Set<int>>>((ref) => const {});

final smartRuleContextProvider = Provider<SmartRuleContext>((ref) {
  final categories = ref.watch(categoriesProvider).value ?? const <CategoryRecord>[];
  return SmartRuleContext(
    library: ref.watch(libraryContextProvider),
    categoryNames: {for (final c in categories) if (c.id != null) c.id!: c.name},
    trackStatuses: ref.watch(smartTrackStatusesProvider),
  );
});

/// The visible smart categories as library groups (negative ids) of the whole library, unfiltered.
final smartLibraryGroupsProvider = Provider<List<LibraryGroup>>((ref) {
  final items = ref.watch(libraryProvider).value ?? const <LibraryManga>[];
  return smartGroupsOf(ref, items);
});

/// The visible smart categories as library groups of [items] (the Library passes its filtered, searched series, as
/// iOS `LibraryModel.groups`).
List<LibraryGroup> smartGroupsOf(Ref ref, List<LibraryManga> items) {
  final smart = ref.watch(smartCategoryStoreProvider);
  return SmartCategoryLogic.groups(items, [for (final c in smart) if (!c.hidden) c], ref.watch(smartRuleContextProvider));
}

/// The stored groups and the smart ones for the library (iOS `LibraryModel.groups`): Default dropped when the smart
/// categories that have rules cover it and the setting is on.
({List<LibraryGroup> stored, List<LibraryGroup> smart}) decorateLibraryGroups(
  Ref ref,
  List<LibraryGroup> stored,
  List<LibraryManga> visible,
) {
  final categories = [for (final c in ref.watch(smartCategoryStoreProvider)) if (!c.hidden) c];
  if (categories.isEmpty) return (stored: stored, smart: const []);
  final smart = smartGroupsOf(ref, visible);
  final enabled = ref.watch(boolPrefProvider(SmartCategoryKeys.hideCoveredDefault));
  final withRules = [for (var i = 0; i < categories.length; i++) if (categories[i].rules.isNotEmpty) smart[i]];
  return (stored: droppingCoveredDefault(stored, withRules, enabled: enabled), smart: smart);
}

/// The stored groups without Default when the setting is on and the smart groups show every title in it.
List<LibraryGroup> droppingCoveredDefault(List<LibraryGroup> groups, List<LibraryGroup> smart, {required bool enabled}) {
  final index = groups.indexWhere((g) => g.id == CategoryRecord.defaultId);
  if (index < 0) return groups;
  final hides = SmartCategoryLogic.hidesDefault(
    enabled: enabled,
    defaultItems: [for (final i in groups[index].items) i.manga.id!],
    smartGroups: [for (final g in smart) [for (final i in g.items) i.manga.id!]],
  );
  return hides ? [for (var i = 0; i < groups.length; i++) if (i != index) groups[i]] : groups;
}

/// "2 smart" for the Library settings row; [l10n] defaults to [currentL10n].
String smartCategoriesSummary(List<SmartCategory> smart, [L10n? l10n]) {
  if (smart.isEmpty) return '';
  final shown = smart.where((c) => !c.hidden).length;
  return (l10n ?? currentL10n()).settingsSmartCount(shown);
}
