/// What the media Extensions page lists, from `MediaSourceManager.catalog`: updates, installed, and what the repos offer,
/// by language, filtered by a type chip (port of `MediaExtensionsModel.swift`).
library;

import 'dart:io' show HandshakeException, SocketException;

import 'package:dio/dio.dart' show DioException, DioExceptionType;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/media_records.dart';
import '../../domain/media/media_language.dart';
import '../../sources/media/media_providers.dart';
import '../../sources/media/media_repo.dart';
import '../../l10n/l10n.dart';
import '../sources/source_format_status.dart';

class ExtensionRow {
  const ExtensionRow({required this.entry, required this.installed, required this.hasUpdate});

  final MediaRepoEntry entry;
  final bool installed;
  final bool hasUpdate;

  int get id => entry.id;
}

class LanguageSection {
  const LanguageSection({required this.lang, required this.rows});

  final String lang;
  final List<ExtensionRow> rows;

  String get title => lang == 'all' || lang == 'multi' ? currentL10n().mediaLangMulti : MediaLanguage.displayName(lang);
}

class MediaExtensionsState {
  const MediaExtensionsState({
    this.rows = const [],
    this.failures = const [],
    this.repoRecords = const [],
    this.loading = false,
    this.busy = const {},
    this.error,
    this.typeFilter = 'all',
  });

  final List<ExtensionRow> rows;
  final List<String> failures;

  /// The repositories added, for the Sources page's repo rows.
  final List<MediaSourceRepoRecord> repoRecords;
  final bool loading;
  final Set<int> busy;
  final String? error;
  final String typeFilter;

  /// The type chips offered: "all" plus each type a listed source declares.
  List<String> get types => [
    'all',
    ...({for (final r in rows) ...r.entry.types.map((t) => t.toLowerCase())}.toList()..sort()),
  ];

  List<ExtensionRow> get _filtered => MediaExtensions.filter(rows, type: typeFilter);
  List<ExtensionRow> get updates => _filtered.where((r) => r.hasUpdate).toList();
  List<ExtensionRow> get installed => _filtered.where((r) => r.installed && !r.hasUpdate).toList();
  List<LanguageSection> get available => MediaExtensions.sections(_filtered.where((r) => !r.installed).toList());

  MediaExtensionsState copyWith({
    List<ExtensionRow>? rows,
    List<String>? failures,
    List<MediaSourceRepoRecord>? repoRecords,
    bool? loading,
    Set<int>? busy,
    Object? error = _keep,
    String? typeFilter,
  }) => MediaExtensionsState(
    rows: rows ?? this.rows,
    failures: failures ?? this.failures,
    repoRecords: repoRecords ?? this.repoRecords,
    loading: loading ?? this.loading,
    busy: busy ?? this.busy,
    error: identical(error, _keep) ? this.error : error as String?,
    typeFilter: typeFilter ?? this.typeFilter,
  );

  static const _keep = Object();
}

abstract final class MediaExtensions {
  static List<ExtensionRow> filter(List<ExtensionRow> rows, {required String type}) {
    if (type == 'all') return rows;
    return rows.where((r) => r.entry.types.any((t) => t.toLowerCase() == type)).toList();
  }

  /// One section per language, English first, then by name; rows by name.
  static List<LanguageSection> sections(List<ExtensionRow> rows) {
    final byLang = <String, List<ExtensionRow>>{};
    for (final row in rows) {
      byLang.putIfAbsent(row.entry.lang.toLowerCase(), () => []).add(row);
    }
    final sections = [
      for (final e in byLang.entries)
        LanguageSection(
          lang: e.key,
          rows: e.value..sort((a, b) => a.entry.name.toLowerCase().compareTo(b.entry.name.toLowerCase())),
        ),
    ];
    sections.sort((a, b) {
      if ((a.lang == 'en') != (b.lang == 'en')) return a.lang == 'en' ? -1 : 1;
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return sections;
  }

  /// "Added Name: 3 sources."
  static String addedLine(String name, int count) => currentL10n().mediaAddedSources(name, count);
}

/// A pasted address as a repo URL (port of `MediaRepoInput`).
sealed class RepoInputResult {
  const RepoInputResult();
}

class RepoInputOk extends RepoInputResult {
  const RepoInputOk(this.url);
  final Uri url;
}

enum RepoInputProblem {
  empty,
  invalid,
  duplicate;

  String get message => switch (this) {
        empty => currentL10n().mediaRepoEmpty,
        invalid => currentL10n().mediaRepoInvalid,
        duplicate => currentL10n().mediaRepoDuplicate,
      };
}

class RepoInputFailed extends RepoInputResult {
  const RepoInputFailed(this.problem);
  final RepoInputProblem problem;
}

abstract final class MediaRepoInput {
  /// Trimmed, `https://` added when there is no scheme, http(s) only, with a host that has a dot.
  static Uri? normalize(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || trimmed.contains(' ')) return null;
    final withScheme = trimmed.contains('://') ? trimmed : 'https://$trimmed';
    final url = Uri.tryParse(withScheme);
    if (url == null) return null;
    final scheme = url.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') return null;
    if (!url.host.contains('.')) return null;
    return url;
  }

  static RepoInputResult validate(String text, {required List<String> existing}) {
    if (text.trim().isEmpty) return const RepoInputFailed(RepoInputProblem.empty);
    final url = normalize(text);
    if (url == null) return const RepoInputFailed(RepoInputProblem.invalid);
    final key = _comparable(url.toString());
    if (existing.any((e) => _comparable(e) == key)) return const RepoInputFailed(RepoInputProblem.duplicate);
    return RepoInputOk(url);
  }

  /// "Shiori · verified" / "Zangetsu format · unverified" for a repo row.
  static String formatLabel(String kind) {
    // A foreign format's repository (Sora, Hayase, Paperback, Mana, Suwatte, Seanime) is named after the format.
    final foreign = sourceFormats[kind];
    if (foreign != null && kind != MediaRepoFormat.shiori.name) return foreign.name;
    return kind == MediaRepoFormat.zangetsu.name ? currentL10n().mediaRepoZangetsu : currentL10n().mediaRepoShiori;
  }

  /// iOS `catch let error as URLError` → `error.localizedDescription`: the system's line for a transport failure,
  /// null for anything else (a bad status or a body that isn't a repository, which the caller explains).
  static String? networkErrorText(Object error) {
    final t = currentL10n();
    if (error is SocketException) {
      return error.message.contains('host lookup') || (error.osError?.message.contains('nodename') ?? false)
          ? t.mediaNetHostNotFound
          : t.mediaNetCannotConnect;
    }
    if (error is HandshakeException) return t.mediaNetSsl;
    if (error is! DioException) return null;
    return switch (error.type) {
      DioExceptionType.connectionTimeout || DioExceptionType.sendTimeout || DioExceptionType.receiveTimeout =>
        t.mediaNetTimedOut,
      DioExceptionType.badCertificate => t.mediaNetSsl,
      DioExceptionType.cancel => 'cancelled',
      DioExceptionType.connectionError || DioExceptionType.unknown =>
        error.error is Object ? (networkErrorText(error.error!) ?? t.mediaNetCannotConnect) : t.mediaNetCannotConnect,
      _ => null,
    };
  }

  static String _comparable(String text) {
    var value = text.toLowerCase();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value.replaceFirst('http://', 'https://');
  }
}

class MediaExtensionsNotifier extends Notifier<MediaExtensionsState> {
  @override
  MediaExtensionsState build() => const MediaExtensionsState();

  void setTypeFilter(String type) => state = state.copyWith(typeFilter: type);

  Future<void> refresh({bool reload = false}) async {
    state = state.copyWith(loading: true);
    try {
      final manager = await ref.read(mediaSourceManagerProvider.future);
      final catalog = await manager.catalog(reload: reload);
      final installedIds = {for (final s in manager.installedSources()) s.id};
      final seen = <int>{};
      final rows = <ExtensionRow>[
        for (final a in catalog.available)
          if (seen.add(a.entry.id))
            ExtensionRow(
              entry: a.entry,
              installed: a.installed != null || installedIds.contains(a.entry.id),
              hasUpdate: a.hasUpdate,
            ),
      ];
      List<MediaSourceRepoRecord> records;
      try {
        records = await manager.repositories();
      } catch (_) {
        records = const [];
      }
      state = state.copyWith(
        rows: rows,
        repoRecords: records,
        failures: [for (final f in catalog.failures) '${f.repository.host}: ${f.message}'],
        error: null,
        loading: false,
      );
    } catch (e) {
      state = state.copyWith(error: '$e', loading: false);
    }
  }

  Future<void> install(MediaRepoEntry entry) async {
    state = state.copyWith(busy: {...state.busy, entry.id});
    try {
      final manager = await ref.read(mediaSourceManagerProvider.future);
      await manager.install(entry);
      state = state.copyWith(busy: {...state.busy}..remove(entry.id));
      await refresh();
    } catch (e) {
      state = state.copyWith(busy: {...state.busy}..remove(entry.id), error: '$e');
    }
  }

  Future<void> uninstall(int id) async {
    try {
      final manager = await ref.read(mediaSourceManagerProvider.future);
      await manager.uninstall(id);
      await refresh();
    } catch (e) {
      state = state.copyWith(error: '$e');
    }
  }
}

final mediaExtensionsProvider = NotifierProvider<MediaExtensionsNotifier, MediaExtensionsState>(MediaExtensionsNotifier.new);
