/// The in-app update check (iOS `AppUpdater`, the Android `AppUpdateChecker`): lists the releases repo on launch (at
/// most hourly) and on every return to the foreground (at most every six hours), and offers the newest release
/// carrying this build's file. Rate limits and being offline are silent unless the check was asked for.
///
/// An update found by a check stays known (`pending`, kept across launches) until it is installed, skipped or
/// replaced, so it still shows once the screen is free even when no check is due.
library;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/settings/settings_providers.dart';
import '../../../data/settings/settings_store.dart';
import '../settings_keys.dart';
import '../settings_providers.dart';
import 'update_rules.dart';
import '../../../l10n/l10n.dart';

enum UpdateStatusKind { idle, checking, upToDate, available, failed }

@immutable
class UpdaterState {
  const UpdaterState({this.kind = UpdateStatusKind.idle, this.update, this.message, this.presented, this.pending});

  final UpdateStatusKind kind;

  /// The update an `available` status is about.
  final AppUpdate? update;

  /// The failure text of a `failed` status.
  final String? message;

  /// The update on show in the sheet, or null.
  final AppUpdate? presented;

  /// The newest update the last check found, waiting to be shown when the screen is free.
  final AppUpdate? pending;

  UpdaterState copyWith({
    UpdateStatusKind? kind,
    AppUpdate? update,
    String? message,
    Object? presented = _keep,
    Object? pending = _keep,
  }) => UpdaterState(
    kind: kind ?? this.kind,
    update: update ?? this.update,
    message: message ?? this.message,
    presented: identical(presented, _keep) ? this.presented : presented as AppUpdate?,
    pending: identical(pending, _keep) ? this.pending : pending as AppUpdate?,
  );
}

const _keep = Object();

/// Gets a URL's status code and body; tests replace it. The default uses `dio`.
typedef UpdateFetch = Future<(int status, String body)> Function(Uri uri);

final updateFetchProvider = Provider<UpdateFetch>((ref) {
  final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 20), receiveTimeout: const Duration(seconds: 20)));
  return (uri) async {
    final response = await dio.getUri<String>(
      uri,
      options: Options(
        responseType: ResponseType.plain,
        validateStatus: (_) => true,
        headers: {'Accept': 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28'},
      ),
    );
    return (response.statusCode ?? 0, response.data ?? '');
  };
});

/// `ios`, `android` or the desktop name; overridden in tests.
final updatePlatformProvider = Provider<String>((ref) => switch (defaultTargetPlatform) {
  TargetPlatform.iOS => 'ios',
  TargetPlatform.android => 'android',
  TargetPlatform.macOS => 'macos',
  TargetPlatform.windows => 'windows',
  _ => 'linux',
});

/// Opens the first URL an installed app can open, the last one (a web page) always.
typedef UrlOpener = Future<void> Function(List<Uri> candidates);

final updateUrlOpenerProvider = Provider<UrlOpener>((ref) => (urls) async {
  if (urls.isEmpty) return;
  for (final url in urls.take(urls.length - 1)) {
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
      return;
    }
  }
  await launchUrl(urls.last, mode: LaunchMode.externalApplication);
});

class AppUpdater extends Notifier<UpdaterState> {
  SettingsStore? get _store => ref.read(settingsStoreProvider).value;

  @override
  UpdaterState build() {
    final store = ref.watch(settingsStoreProvider).value;
    final installed = ref.watch(appInfoProvider).build;
    if (store == null) return const UpdaterState();
    // A stored update this build already has (it was installed) is dropped.
    final stored = AppUpdate.decode(store.get(AppSettingKeys.updatePending));
    if (stored != null && stored.build > installed) {
      return UpdaterState(kind: UpdateStatusKind.available, update: stored, pending: stored);
    }
    store.reset(AppSettingKeys.updatePending);
    return const UpdaterState();
  }

  DateTime Function() clock = DateTime.now;

  bool get automaticEnabled => _store?.get(AppSettingKeys.updateAutomatic) ?? true;

  Future<void> setAutomatic(bool on) async {
    await _store?.set(AppSettingKeys.updateAutomatic, on);
    ref.notifyListeners();
  }

  DateTime? get lastCheck {
    final ms = _store?.get(AppSettingKeys.updateLastCheck) ?? 0;
    return ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
  }

  Set<String> get skippedTags => _store?.get(AppSettingKeys.updateSkippedTags).toSet() ?? const {};

  DateTime? get snoozedUntil {
    final ms = _store?.get(AppSettingKeys.updateSnoozedUntil) ?? 0;
    return ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
  }

  AppInfo get _info => ref.read(appInfoProvider);

  bool get isConfigured => UpdateConfig.isConfigured(_info.updateRepo);

  AssetMatcher get _matcher =>
      UpdateVariant.matcher(platform: ref.read(updatePlatformProvider), bundleId: _info.bundleId, social: _info.social);

  /// This variant's SideStore source, iOS only.
  Uri? get sourceUri {
    if (ref.read(updatePlatformProvider) != 'ios') return null;
    return UpdateVariant.sideStoreSource(UpdateVariant.iosAssetName(_info.bundleId));
  }

  /// The known update, when it may show without being asked for: automatic checks on, not skipped and not put off.
  AppUpdate? get presentable {
    final pending = state.pending;
    if (!automaticEnabled || pending == null) return null;
    final ok = UpdateRules.shouldPresent(
      pending,
      installedBuild: _info.build,
      skipped: skippedTags,
      snoozedUntil: snoozedUntil,
      now: clock(),
    );
    return ok ? pending : null;
  }

  /// Checks when due (or always when [force]). Returns the update found, if any; an automatic check leaves it in
  /// `pending` for the presenter, a forced one shows it straight away.
  Future<AppUpdate?> check({bool force = false, Duration throttle = UpdateConfig.throttle}) async {
    final uri = UpdateConfig.releasesUri(_info.updateRepo);
    if (!isConfigured || state.kind == UpdateStatusKind.checking || uri == null) return null;
    if (!UpdateRules.shouldCheck(
      now: clock(),
      lastCheck: lastCheck,
      force: force,
      automaticEnabled: automaticEnabled,
      throttle: throttle,
    )) {
      return null;
    }
    final previous = state;
    state = state.copyWith(kind: UpdateStatusKind.checking);
    UpdaterState restored() => previous.kind == UpdateStatusKind.available ? previous : previous.copyWith(kind: UpdateStatusKind.idle);
    try {
      final (code, body) = await ref.read(updateFetchProvider)(uri);
      // Counted as a check even when rate limited, so the next foreground does not hit it again.
      await _store?.set(AppSettingKeys.updateLastCheck, clock().millisecondsSinceEpoch);
      if (code < 200 || code >= 300) {
        final strings = currentL10n();
        final text = code == 403 || code == 429 ? strings.settingsUpdateRateLimited : strings.settingsUpdateServerError(code);
        state = force ? state.copyWith(kind: UpdateStatusKind.failed, message: text) : restored();
        return null;
      }
      final releases = GitHubRelease.decodeList(body);
      final update = UpdateRules.pick(
        releases,
        matches: _matcher,
        installedBuild: _info.build,
        installAssetName: ref.read(updatePlatformProvider) == 'ios' ? '${_info.bundleId}.ipa' : null,
        skipped: force ? const {} : skippedTags,
      );
      await _store?.set(AppSettingKeys.updatePending, update?.encode() ?? '');
      if (update == null) {
        state = UpdaterState(kind: UpdateStatusKind.upToDate, presented: state.presented);
      } else {
        state = UpdaterState(
          kind: UpdateStatusKind.available,
          update: update,
          pending: update,
          presented: force ? update : state.presented,
        );
      }
      return update;
    } catch (error) {
      state = force ? state.copyWith(kind: UpdateStatusKind.failed, message: describe(error)) : restored();
      return null;
    }
  }

  /// "Skip this version": hides only this tag; a later tag is offered again.
  Future<void> skip(AppUpdate update) async {
    await _store?.set(AppSettingKeys.updateSkippedTags, [...skippedTags, update.tag]..sort());
    await _store?.set(AppSettingKeys.updatePending, '');
    state = UpdaterState(kind: UpdateStatusKind.idle, presented: null, pending: null);
  }

  void present(AppUpdate update) => state = state.copyWith(presented: update);

  void dismiss() => state = state.copyWith(presented: null);

  /// The sheet went away ("Later", a swipe, or off to the installer): it does not come back on its own for
  /// [UpdateConfig.snooze].
  Future<void> snooze() => _store?.set(AppSettingKeys.updateSnoozedUntil, clock().add(UpdateConfig.snooze).millisecondsSinceEpoch) ?? Future.value();

  /// iOS: SideStore, else AltStore, else the release page. Elsewhere the release's download.
  Future<void> install(AppUpdate update) {
    final urls = ref.read(updatePlatformProvider) == 'ios'
        ? SideStoreLink.candidates(update)
        : [Uri.parse(update.asset.downloadUrl)];
    return ref.read(updateUrlOpenerProvider)(urls);
  }

  /// Adds this variant's source to SideStore (else AltStore), which then lists and updates Yorin.
  Future<void> addSource() {
    final source = sourceUri;
    if (source == null) return Future.value();
    return ref.read(updateUrlOpenerProvider)(SideStoreLink.sourceCandidates(source));
  }

  /// [error] for the Check for updates row, in [l10n]'s language ([currentL10n] by default).
  static String describe(Object error, [L10n? l10n]) {
    final s = l10n ?? currentL10n();
    if (error is DioException) {
      switch (error.type) {
        case DioExceptionType.connectionError:
          return s.settingsUpdateOffline;
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.sendTimeout:
          return s.settingsUpdateTimeout;
        default:
          return error.message ?? '$error';
      }
    }
    if (error is FormatException) return s.settingsUpdateUnreadable;
    return '$error';
  }
}

final appUpdaterProvider = NotifierProvider<AppUpdater, UpdaterState>(AppUpdater.new);
