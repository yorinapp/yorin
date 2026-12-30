/// Library update errors: the failures of the last update run, kept so the "Update errors" screen can list them
/// (title, cover, source, reason) and retry or migrate them (iOS `MangaCore.UpdateFailures`, Android
/// `UpdateErrors.kt`). Pure rules and JSON; the store, the screen and the updaters are elsewhere.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

/// Thrown when a title's source is not installed (the message is what the screen shows as the cause).
class UpdateSourceMissing implements Exception {
  const UpdateSourceMissing([this.message = 'extension not installed']);
  final String message;

  @override
  String toString() => message;
}

/// Why a title could not be updated, as the screen groups and words it.
enum UpdateFailureReason {
  /// The source answered too late or with a server error.
  sourceNoResponse,

  /// The device had no usable connection.
  network,

  /// The source no longer has the title (HTTP 404/410, "not found").
  notFound,

  /// The extension or source that carried the title is not installed.
  sourceMissing,

  /// Anything else; the message says what.
  other;

  /// "Migrate" instead of "Retry": retrying a title the source no longer has cannot work.
  bool get offersMigrate => this == notFound;

  /// Reads the cause out of an update error: connection errors by type, HTTP statuses and phrases by the message the
  /// source runtimes raise ("HTTP 404 from host").
  static UpdateFailureReason classify(Object error) {
    if (error is UpdateSourceMissing) return sourceMissing;
    if (error is TimeoutException) return sourceNoResponse;
    if (error is SocketException || error is HandshakeException || error is TlsException) return network;
    if (error is DioException) {
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          return sourceNoResponse;
        case DioExceptionType.connectionError:
          return network;
        case DioExceptionType.badResponse:
          final status = error.response?.statusCode;
          if (status != null) return _ofStatus(status);
        default:
      }
    }
    return classifyMessage('$error');
  }

  static UpdateFailureReason _ofStatus(int status) => switch (status) {
    404 || 410 => notFound,
    408 || 429 || >= 500 && <= 599 => sourceNoResponse,
    _ => other,
  };

  static UpdateFailureReason classifyMessage(String message) {
    final text = message.toLowerCase();
    final status = _httpStatus(text);
    if (status != null) return _ofStatus(status);
    if (text.contains('timed out') || text.contains('timeout') || text.contains('did not respond') || text.contains('no response')) {
      return sourceNoResponse;
    }
    if (text.contains('offline') ||
        text.contains('internet connection') ||
        text.contains('network connection') ||
        text.contains('socketexception') ||
        text.contains('failed host lookup')) {
      return network;
    }
    if (text.contains('not installed') || text.contains("isn't installed") || text.contains('extension not found')) {
      return sourceMissing;
    }
    if (text.contains('not found') || text.contains('no longer available') || text.contains('does not exist')) {
      return notFound;
    }
    return other;
  }

  /// The code after "http " ("HTTP 404 from example.org").
  static int? _httpStatus(String text) {
    final at = text.indexOf('http ');
    if (at < 0) return null;
    final digits = RegExp(r'^\d+').stringMatch(text.substring(at + 5));
    return digits != null && digits.length == 3 ? int.parse(digits) : null;
  }
}

/// Which library a failed title belongs to.
enum UpdateFailureKind { manga, media, novel }

/// One title the last update could not refresh.
class UpdateFailure {
  const UpdateFailure({
    required this.kind,
    required this.titleId,
    required this.title,
    this.coverUrl,
    required this.sourceId,
    required this.sourceName,
    required this.reason,
    this.message,
  });

  /// A failure from the error an update raised.
  factory UpdateFailure.fromError({
    required UpdateFailureKind kind,
    required int titleId,
    required String title,
    String? coverUrl,
    required int sourceId,
    required String sourceName,
    required Object error,
  }) {
    final reason = UpdateFailureReason.classify(error);
    return UpdateFailure(
      kind: kind,
      titleId: titleId,
      title: title,
      coverUrl: coverUrl,
      sourceId: sourceId,
      sourceName: sourceName,
      reason: reason,
      message: reason == UpdateFailureReason.other ? describe(error) : null,
    );
  }

  factory UpdateFailure.fromJson(Map<String, Object?> json) => UpdateFailure(
    kind: UpdateFailureKind.values.byName(json['kind'] as String),
    titleId: (json['titleID'] as num).toInt(),
    title: json['title'] as String,
    coverUrl: json['coverURL'] as String?,
    sourceId: (json['sourceID'] as num).toInt(),
    sourceName: json['sourceName'] as String? ?? '',
    reason: UpdateFailureReason.values.byName(json['reason'] as String),
    message: json['message'] as String?,
  );

  final UpdateFailureKind kind;

  /// The library row (manga, media or novel id).
  final int titleId;
  final String title;
  final String? coverUrl;
  final int sourceId;
  final String sourceName;
  final UpdateFailureReason reason;

  /// The error text, shown for [UpdateFailureReason.other].
  final String? message;

  String get id => '${kind.name}-$titleId';

  /// An error's own words: no `Exception: ` prefix.
  static String describe(Object error) {
    final text = '$error';
    return text.startsWith('Exception: ') ? text.substring('Exception: '.length) : text;
  }

  UpdateFailure withSourceName(String name) => UpdateFailure(
    kind: kind,
    titleId: titleId,
    title: title,
    coverUrl: coverUrl,
    sourceId: sourceId,
    sourceName: name,
    reason: reason,
    message: message,
  );

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'titleID': titleId,
    'title': title,
    'coverURL': coverUrl,
    'sourceID': sourceId,
    'sourceName': sourceName,
    'reason': reason.name,
    'message': message,
  };

  @override
  bool operator ==(Object other) =>
      other is UpdateFailure &&
      other.kind == kind &&
      other.titleId == titleId &&
      other.title == title &&
      other.coverUrl == coverUrl &&
      other.sourceId == sourceId &&
      other.sourceName == sourceName &&
      other.reason == reason &&
      other.message == message;

  @override
  int get hashCode => Object.hash(kind, titleId, title, coverUrl, sourceId, sourceName, reason, message);
}

/// The failures of the last update run, with when it ended.
class UpdateFailureLog {
  const UpdateFailureLog({this.finishedAt = 0, this.failures = const []});

  factory UpdateFailureLog.decode(String? text) {
    if (text == null || text.isEmpty) return const UpdateFailureLog();
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      return UpdateFailureLog(
        finishedAt: (json['finishedAt'] as num?)?.toInt() ?? 0,
        failures: [for (final f in (json['failures'] as List).cast<Map<String, Object?>>()) UpdateFailure.fromJson(f)],
      );
    } catch (_) {
      return const UpdateFailureLog();
    }
  }

  /// When the run ended, ms; 0 before any run.
  final int finishedAt;
  final List<UpdateFailure> failures;

  int get count => failures.length;

  String encode() => jsonEncode({'finishedAt': finishedAt, 'failures': [for (final f in failures) f.toJson()]});

  /// A finished run replaces the failures of the libraries it updated ([kinds]) and keeps the others (the manga run,
  /// the media run and the novel run are separate); a title listed twice keeps its last entry.
  UpdateFailureLog finished(Set<UpdateFailureKind> kinds, List<UpdateFailure> added, {required int at}) {
    final latest = <String, UpdateFailure>{for (final f in added) f.id: f};
    return UpdateFailureLog(
      finishedAt: at,
      failures: [for (final f in failures) if (!kinds.contains(f.kind)) f, ...latest.values],
    );
  }

  /// The next run of [kinds] starts: their old failures no longer describe the last run.
  UpdateFailureLog starting(Set<UpdateFailureKind> kinds) =>
      UpdateFailureLog(finishedAt: finishedAt, failures: [for (final f in failures) if (!kinds.contains(f.kind)) f]);

  /// A retry that worked removes that title; the run's time stays.
  UpdateFailureLog resolving(Set<String> ids) =>
      UpdateFailureLog(finishedAt: finishedAt, failures: [for (final f in failures) if (!ids.contains(f.id)) f]);

  /// A retry that fails again swaps the entry (a new one is appended).
  UpdateFailureLog replacing(UpdateFailure failure) {
    final next = [...failures];
    final at = next.indexWhere((f) => f.id == failure.id);
    if (at >= 0) {
      next[at] = failure;
    } else {
      next.add(failure);
    }
    return UpdateFailureLog(finishedAt: finishedAt, failures: next);
  }

  List<UpdateFailure> failuresOf(UpdateFailureKind kind) => [for (final f in failures) if (f.kind == kind) f];

  @override
  bool operator ==(Object other) =>
      other is UpdateFailureLog &&
      other.finishedAt == finishedAt &&
      other.failures.length == failures.length &&
      [for (var i = 0; i < failures.length; i++) failures[i] == other.failures[i]].every((e) => e);

  @override
  int get hashCode => Object.hash(finishedAt, Object.hashAll(failures));
}

/// Where an update run reports its failures: [starting] when it begins (its libraries' old failures leave),
/// [finished] when it ends, [add] for a partial run (one category).
abstract interface class UpdateFailureSink {
  void starting(Set<UpdateFailureKind> kinds);
  void finished(Set<UpdateFailureKind> kinds, List<UpdateFailure> failures);
  void add(List<UpdateFailure> failures);
}
