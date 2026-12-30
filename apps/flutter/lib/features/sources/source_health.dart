/// Source health (iOS `SourceHealth.swift`, `SourceHealthMonitor`, `SourceHealthWords`): every source request's
/// outcome is recorded, a source's status comes from the recent ones, and Browse shows a dot and the health pages
/// say what went wrong. Pure logic first, then the monitor.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../sources/js/js_http.dart' show JsHttpStatusException;
import '../../sources/js/js_sources_provider.dart';
import '../../sources/manga_source.dart';
import '../../l10n/l10n.dart';

/// What a source request was for.
enum SourceOperation {
  libraryUpdate,
  browse,
  details,
  pages,
  healthCheck,

  /// A media source's stream lookup (`getVideoSources`).
  streams;

  String get title {
    final l10n = currentL10n();
    return switch (this) {
      libraryUpdate => l10n.browseOpLibraryUpdate,
      browse => l10n.browseOpBrowsing,
      details => l10n.browseOpDetails,
      pages => l10n.browseOpPages,
      healthCheck => l10n.browseOpHealthCheck,
      streams => l10n.browseOpStreams,
    };
  }
}

/// Why a source request failed, coarse enough to suggest what to do about it.
class SourceErrorKind {
  const SourceErrorKind._(this.name, [this.code]);

  static const network = SourceErrorKind._('network');
  static const cloudflare = SourceErrorKind._('cloudflare');
  static const parse = SourceErrorKind._('parse');
  static const timeout = SourceErrorKind._('timeout');
  static const other = SourceErrorKind._('other');
  static SourceErrorKind http(int code) => SourceErrorKind._('http', code);

  final String name;
  final int? code;

  /// The kind's name, in the device's language.
  String get title {
    final l10n = currentL10n();
    return switch (name) {
      'network' => l10n.browseErrNetwork,
      'cloudflare' => l10n.browseErrCloudflare,
      'parse' => l10n.browseErrParse,
      'timeout' => l10n.browseErrTimeout,
      'http' => l10n.browseErrHttp(code ?? 0),
      _ => l10n.browseErrOther,
    };
  }

  /// Sorts an error into a kind (iOS `SourceErrorKind.classify`).
  static SourceErrorKind classify(Object error) {
    if (error is JsHttpStatusException) return http(error.code);
    if (error is TimeoutException) return timeout;
    if (error is SocketException || error is HttpException) return network;
    final text = '$error'.toLowerCase();
    if (text.contains('cloudflare')) return cloudflare;
    if (text.contains('timed out') || text.contains('timeout')) return timeout;
    if (text.contains('socket') || text.contains('connection') || text.contains('network')) return network;
    if (text.contains('javascript') || text.contains('script') || text.contains('format') || text.contains('parse')) {
      return parse;
    }
    return other;
  }

  static SourceErrorKind fromJson(String name, int? code) => switch (name) {
        'network' => network,
        'cloudflare' => cloudflare,
        'parse' => parse,
        'timeout' => timeout,
        'http' => http(code ?? 0),
        _ => other,
      };

  @override
  bool operator ==(Object other) => other is SourceErrorKind && other.name == name && other.code == code;

  @override
  int get hashCode => Object.hash(name, code);
}

/// One request's outcome.
class SourceOutcome {
  const SourceOutcome({required this.date, required this.operation, this.error, this.message});

  final DateTime date;
  final SourceOperation operation;

  /// Null for a success.
  final SourceErrorKind? error;
  final String? message;

  bool get succeeded => error == null;

  Map<String, Object?> toJson() => {
        'date': date.millisecondsSinceEpoch,
        'operation': operation.name,
        if (error != null) 'error': error!.name,
        if (error?.code != null) 'code': error!.code,
        'message': ?message,
      };

  factory SourceOutcome.fromJson(Map<String, Object?> json) => SourceOutcome(
        date: DateTime.fromMillisecondsSinceEpoch((json['date']! as num).toInt()),
        operation: SourceOperation.values.firstWhere((o) => o.name == json['operation'], orElse: () => SourceOperation.browse),
        error: json['error'] == null ? null : SourceErrorKind.fromJson(json['error']! as String, (json['code'] as num?)?.toInt()),
        message: json['message'] as String?,
      );
}

/// A source's recent outcomes, newest last.
class SourceHealthRecord {
  const SourceHealthRecord({this.outcomes = const [], this.lastSuccess, this.failingSince});

  static const keptOutcomes = 20;

  final List<SourceOutcome> outcomes;
  final DateTime? lastSuccess;

  /// The first failure since the last success; kept apart because old outcomes are dropped.
  final DateTime? failingSince;

  SourceHealthRecord appended(SourceOutcome outcome) {
    final list = [...outcomes, outcome];
    if (list.length > keptOutcomes) list.removeRange(0, list.length - keptOutcomes);
    if (outcome.succeeded) {
      final previous = lastSuccess;
      return SourceHealthRecord(
        outcomes: list,
        lastSuccess: previous == null || outcome.date.isAfter(previous) ? outcome.date : previous,
      );
    }
    return SourceHealthRecord(outcomes: list, lastSuccess: lastSuccess, failingSince: failingSince ?? outcome.date);
  }

  SourceOutcome? get lastFailure => outcomes.where((o) => !o.succeeded).lastOrNull;

  /// Failures in a row at the end of the record.
  int get failureStreak {
    var count = 0;
    for (final outcome in outcomes.reversed) {
      if (outcome.succeeded) break;
      count++;
    }
    return count;
  }

  Map<String, Object?> toJson() => {
        'outcomes': [for (final o in outcomes) o.toJson()],
        if (lastSuccess != null) 'lastSuccess': lastSuccess!.millisecondsSinceEpoch,
        if (failingSince != null) 'failingSince': failingSince!.millisecondsSinceEpoch,
      };

  factory SourceHealthRecord.fromJson(Map<String, Object?> json) => SourceHealthRecord(
        outcomes: [for (final o in json['outcomes']! as List<Object?>) SourceOutcome.fromJson((o! as Map).cast())],
        lastSuccess: json['lastSuccess'] == null ? null : DateTime.fromMillisecondsSinceEpoch((json['lastSuccess']! as num).toInt()),
        failingSince: json['failingSince'] == null ? null : DateTime.fromMillisecondsSinceEpoch((json['failingSince']! as num).toInt()),
      );
}

enum SourceHealthStatus {
  unknown(1),
  healthy(0),
  degraded(2),
  failing(3),
  needsCloudflare(4),
  dead(5);

  const SourceHealthStatus(this.severity);

  /// The status's name, in the device's language.
  String get title {
    final l10n = currentL10n();
    return switch (this) {
      unknown => l10n.browseStatusUnknown,
      healthy => l10n.browseStatusHealthy,
      degraded => l10n.browseStatusDegraded,
      failing => l10n.browseStatusFailing,
      needsCloudflare => l10n.browseStatusNeedsCloudflare,
      dead => l10n.browseStatusDead,
    };
  }

  /// Worst first, for sorting.
  final int severity;

  /// Something the user should look at: badges and alerts count these.
  bool get isProblem => this == failing || this == needsCloudflare || this == dead;

  /// The dot Browse shows beside a source; null until it has been used.
  SourceHealthDot? get dot => switch (this) {
        unknown => null,
        healthy => SourceHealthDot.green,
        degraded || needsCloudflare => SourceHealthDot.amber,
        failing || dead => SourceHealthDot.red,
      };
}

enum SourceHealthDot {
  green,
  amber,
  red;

  /// The dot's spoken label, in the device's language.
  String get label => switch (this) {
        green => currentL10n().browseDotGreen,
        amber => currentL10n().browseDotAmber,
        red => currentL10n().browseDotRed,
      };
}

abstract final class SourceHealthLogic {
  /// Failing for longer than this is Dead.
  static const deadAfter = Duration(days: 7);

  /// Failures in a row that make a source Failing rather than Degraded.
  static const failingStreak = 2;

  /// The status of a record: a Cloudflare check on the last request, failures in a row since over a week ago
  /// (Dead), two or more in a row (Failing), the last one or a third of the recent ones (Degraded), else Healthy.
  static SourceHealthStatus status(SourceHealthRecord? record, {DateTime? now}) {
    if (record == null) return SourceHealthStatus.unknown;
    final outcomes = withoutOutdatedChecks(record.outcomes);
    final last = outcomes.lastOrNull;
    if (last == null) return SourceHealthStatus.unknown;
    if (last.error == SourceErrorKind.cloudflare) return SourceHealthStatus.needsCloudflare;
    var streak = 0;
    for (final outcome in outcomes.reversed) {
      if (outcome.succeeded) break;
      streak++;
    }
    if (streak >= failingStreak) {
      final since = record.failingSince;
      if (since != null && (now ?? DateTime.now()).difference(since) > deadAfter) return SourceHealthStatus.dead;
      return SourceHealthStatus.failing;
    }
    if (streak == 1) return SourceHealthStatus.degraded;
    final recent = outcomes.length > 10 ? outcomes.sublist(outcomes.length - 10) : outcomes;
    final failures = recent.where((o) => !o.succeeded).length;
    return failures * 3 >= recent.length && failures > 0 ? SourceHealthStatus.degraded : SourceHealthStatus.healthy;
  }

  /// A health check loads one request, which says little about the site: a failed check followed by a real request
  /// that worked (browsing, an update, reading) is outdated, so it no longer counts against the source (0.23.3).
  static List<SourceOutcome> withoutOutdatedChecks(List<SourceOutcome> outcomes) {
    final lastRealSuccess = outcomes.lastWhereOrNull((o) => o.succeeded && o.operation != SourceOperation.healthCheck)?.date;
    if (lastRealSuccess == null) return outcomes;
    return [
      for (final o in outcomes)
        if (o.succeeded || o.operation != SourceOperation.healthCheck || o.date.isAfter(lastRealSuccess)) o,
    ];
  }

  /// A short line about what went wrong last: "HTTP 503 · Library update".
  static String? errorSummary(SourceHealthRecord? record) {
    final failure = record?.lastFailure;
    final kind = failure?.error;
    if (failure == null || kind == null) return null;
    return currentL10n().browseErrorSummary(kind.title, failure.operation.title);
  }

  /// "23 installed · all working but 1".
  static String summary({required int installed, required int problems}) {
    final l10n = currentL10n();
    if (installed == 0) return l10n.browseNothingInstalledYet;
    return switch (problems) {
      0 => l10n.browseHealthInstalled(installed),
      1 => l10n.browseHealthAllButOne(installed),
      _ => l10n.browseHealthNeedLook(installed, problems),
    };
  }
}

/// The sentence on a Sources row (iOS `SourceHealthLine`).
enum HealthTone { ok, update, warn, bad, quiet }

enum HealthAction {
  retry,
  openSite,
  addLink,
  signIn,
  update,

  /// An untrusted extension (native `Extension.NotLoaded.Reason.Untrusted`): asks to trust it.
  trust;

  /// The action's button text, in the device's language.
  String get title {
    final l10n = currentL10n();
    return switch (this) {
      retry => l10n.browseActionRetry,
      openSite => l10n.browseActionOpenSite,
      addLink => l10n.browseActionAddLink,
      signIn => l10n.browseActionSignIn,
      update => l10n.browseActionUpdate,
      trust => l10n.browseActionTrust,
    };
  }
}

class SourceHealthLine {
  const SourceHealthLine(this.text, this.tone, [this.action]);
  final String text;
  final HealthTone tone;
  final HealthAction? action;

  static const none = SourceHealthLine('', HealthTone.quiet);

  /// Working, Update ready, Not loading (with the reason and an action such as Open site), Slow lately, Can't reach
  /// it · Retry, Needs its private link · Add link, Unverified repo. The most pressing wins (iOS
  /// `SourceHealthWords.line`). [needsLink]: an add-on that needs its private link on this device; [unreachable]: a
  /// server that did not answer; [signedOut]: a server that needs signing in again.
  static SourceHealthLine of({
    SourceHealthStatus status = SourceHealthStatus.unknown,
    String? reason,
    bool hasUpdate = false,
    String? brokenReason,
    bool unverified = false,
    bool needsLink = false,
    bool unreachable = false,
    bool signedOut = false,
    bool untrusted = false,
  }) {
    final l10n = currentL10n();
    if (untrusted) return SourceHealthLine(l10n.browseLineUntrusted, HealthTone.warn, HealthAction.trust);
    if (needsLink) return SourceHealthLine(l10n.browseLineNeedsLink, HealthTone.warn, HealthAction.addLink);
    if (brokenReason != null) return SourceHealthLine(l10n.browseLineNotLoading(brokenReason), HealthTone.bad, HealthAction.retry);
    if (unreachable) return SourceHealthLine(l10n.browseLineCantReach, HealthTone.bad, HealthAction.retry);
    if (signedOut) return SourceHealthLine(l10n.browseLineSignedOut, HealthTone.warn, HealthAction.signIn);
    switch (status) {
      case SourceHealthStatus.needsCloudflare:
        return SourceHealthLine(l10n.browseLineCloudflare, HealthTone.bad, HealthAction.openSite);
      case SourceHealthStatus.failing || SourceHealthStatus.dead:
        final why = reason ?? (status == SourceHealthStatus.dead ? l10n.browseLineFailingWeek : l10n.browseLineStoppedAnswering);
        return SourceHealthLine(l10n.browseLineNotLoading(why), HealthTone.bad, HealthAction.retry);
      default:
    }
    if (hasUpdate) return SourceHealthLine(l10n.browseLineUpdateReady, HealthTone.update, HealthAction.update);
    if (status == SourceHealthStatus.degraded) return SourceHealthLine(l10n.browseLineSlow, HealthTone.warn);
    if (unverified) return SourceHealthLine(l10n.browseUnverifiedRepo, HealthTone.warn);
    return status == SourceHealthStatus.healthy ? SourceHealthLine(l10n.browseLineWorking, HealthTone.ok) : none;
  }
}

/// iOS `SourcesPageModel.health(ids:facts:)`: the worst status of [ids] (by severity, Healthy below Not checked yet),
/// the first failure's reason while it is not healthy, and [signedOut] for a server that needs signing in again.
SourceHealthLine sourcesHealthLine(SourceHealthState health, Iterable<int> ids, {bool signedOut = false}) {
  SourceHealthStatus? found;
  for (final id in ids) {
    final status = health.status(id);
    if (found == null || status.severity > found.severity) found = status;
  }
  final worst = found ?? SourceHealthStatus.unknown;
  String? reason;
  if (worst != SourceHealthStatus.healthy && worst != SourceHealthStatus.unknown) {
    reason = ids.map((id) => SourceHealthLogic.errorSummary(health.records[id])).nonNulls.firstOrNull;
  }
  return SourceHealthLine.of(status: worst, reason: reason, signedOut: signedOut);
}

/// A health check that takes longer than this fails.
const sourceHealthCheckTimeout = Duration(seconds: 25);

class SourceHealthState {
  const SourceHealthState({this.records = const {}, this.checking = const {}, this.lastCheck});

  final Map<int, SourceHealthRecord> records;
  final Set<int> checking;
  final DateTime? lastCheck;

  SourceHealthStatus status(int sourceId) => SourceHealthLogic.status(records[sourceId]);

  /// Sources whose status is a problem.
  int get problemCount => records.keys.where((id) => status(id).isProblem).length;

  SourceHealthState copyWith({Map<int, SourceHealthRecord>? records, Set<int>? checking, DateTime? lastCheck}) =>
      SourceHealthState(records: records ?? this.records, checking: checking ?? this.checking, lastCheck: lastCheck ?? this.lastCheck);
}

/// Records outcomes, keeps them in `source-health.json` next to the extensions, and checks a source on demand by
/// fetching its first page of popular titles.
class SourceHealthNotifier extends Notifier<SourceHealthState> {
  File? _file;

  @override
  SourceHealthState build() {
    _load();
    return const SourceHealthState();
  }

  Future<void> _load() async {
    try {
      final root = await ref.read(jsStorageDirectoryProvider.future);
      _file = File(p.join(root.path, 'source-health.json'));
      if (!await _file!.exists()) return;
      final json = jsonDecode(await _file!.readAsString()) as Map;
      if (!ref.mounted) return;
      final loaded = {
        for (final MapEntry(:key, :value) in (json['records']! as Map).entries)
          int.parse('$key'): SourceHealthRecord.fromJson((value as Map).cast()),
      };
      // Outcomes recorded while it was loading win over older ones.
      state = state.copyWith(
        records: {...loaded, ...state.records},
        lastCheck: json['lastCheck'] == null ? null : DateTime.fromMillisecondsSinceEpoch((json['lastCheck']! as num).toInt()),
      );
    } on Object {
      // No stored health yet, or the storage is not available (tests): start empty.
    }
  }

  Future<void> _save() async {
    final file = _file;
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode({
        'records': {for (final MapEntry(:key, :value) in state.records.entries) '$key': value.toJson()},
        if (state.lastCheck != null) 'lastCheck': state.lastCheck!.millisecondsSinceEpoch,
      }));
    } on Object {
      // Health is advisory; a full disk must not break browsing.
    }
  }

  /// Records one request's outcome ([error] null for a success).
  void record(int sourceId, SourceOperation operation, {Object? error}) {
    final outcome = SourceOutcome(
      date: DateTime.now(),
      operation: operation,
      error: error == null ? null : SourceErrorKind.classify(error),
      message: error == null ? null : '$error',
    );
    final previous = state.records[sourceId] ?? const SourceHealthRecord();
    state = state.copyWith(records: {...state.records, sourceId: previous.appended(outcome)});
    _save();
  }

  /// Fetches the first page of popular titles from [source] and records the outcome.
  Future<void> check(MangaSource source) async {
    if (state.checking.contains(source.id)) return;
    state = state.copyWith(checking: {...state.checking, source.id});
    try {
      final page = await source.popular(1).timeout(sourceHealthCheckTimeout);
      if (page.mangas.isEmpty) throw StateError(currentL10n().browseNoTitlesReturned);
      if (ref.mounted) record(source.id, SourceOperation.healthCheck);
    } catch (error) {
      if (ref.mounted) record(source.id, SourceOperation.healthCheck, error: error);
    }
    if (!ref.mounted) return;
    state = state.copyWith(checking: {...state.checking}..remove(source.id), lastCheck: DateTime.now());
    await _save();
  }

  /// Checks [sources] one after another.
  Future<void> checkAll(Iterable<MangaSource> sources) async {
    for (final source in sources) {
      if (!ref.mounted) return;
      await check(source);
    }
  }
}

final sourceHealthProvider = NotifierProvider<SourceHealthNotifier, SourceHealthState>(SourceHealthNotifier.new);

/// A source's status, so rows rebuild only when it changes.
final sourceHealthStatusProvider = Provider.family<SourceHealthStatus, int>(
  (ref, id) => ref.watch(sourceHealthProvider.select((s) => s.status(id))),
);
