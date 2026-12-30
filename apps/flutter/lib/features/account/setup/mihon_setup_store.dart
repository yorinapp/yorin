/// `repo:mihon-apk:`, `ext:mihon-apk:`, `repo:aniyomi-apk:` and `ext:aniyomi-apk:` on Android: the Mihon and Aniyomi
/// extensions that run on this device, as native Android sets them up from the account
/// (apps/android/app/src/main/java/mihon/feature/account/setup/AndroidSetupDevice.kt: `collect` repos and extensions,
/// `addRepo`, `installExt`, `remove`). Extensions install into the app's private folder, so they install without
/// asking, as native's private installer does.
library;

import '../../../data/account/setup/setup_key.dart';
import '../../../data/account/setup/setup_row.dart';
import '../../../l10n/l10n.dart';
import '../../../sources/mihon/mihon_models.dart';
import '../../../sources/mihon/mihon_sources.dart';
import 'setup_device.dart';

/// What the store needs from the app, so tests can give fakes.
class MihonSetupDeps {
  const MihonSetupDeps({
    required this.extensions,
    required this.repositoryUrls,
    required this.rememberRepository,
    required this.forgetRepository,
  });

  final MihonExtensions extensions;

  /// The Mihon and Aniyomi repositories added on this device (`manga.localExtensions.repositories`).
  final List<String> Function() repositoryUrls;
  final Future<void> Function(String url) rememberRepository;
  final Future<void> Function(String url) forgetRepository;
}

class MihonSetupStore implements SetupStore {
  MihonSetupStore(this.deps);
  final MihonSetupDeps deps;

  static const formats = {'mihon-apk', 'aniyomi-apk'};

  MihonExtensions get _extensions => deps.extensions;

  @override
  bool handles(SetupKey key) =>
      (key is SetupRepo && formats.contains(key.format)) || (key is SetupExt && formats.contains(key.format));

  static String _format(bool anime) => anime ? 'aniyomi-apk' : 'mihon-apk';

  bool _added(String url) => deps.repositoryUrls().any((u) => setupNormalized(u) == setupNormalized(url));

  @override
  Future<void> collect(SetupGather gather) async {
    final listings = <String, MihonRepository>{};
    var allRead = true;
    for (final url in deps.repositoryUrls()) {
      try {
        final repository = await _extensions.repository(url);
        listings[url] = repository;
        final anime = repository.extensions.isNotEmpty && repository.extensions.every((e) => e.isAnime);
        final data = setupRepoData(url, anime ? 'anime' : 'manga');
        if (repository.name.isNotEmpty) data['name'] = repository.name;
        if (repository.signingKey case final key? when key.isNotEmpty) data['signing_key'] = key;
        gather.add(SetupRepo(_format(anime), url), data);
      } catch (_) {
        // Unreadable this time: nothing of this family is judged removed.
        allRead = false;
      }
    }
    // Native writes rows for extensions that come from a repository it has, loaded or not.
    for (final installed in await _extensions.installed()) {
      final anime = installed.family == MihonFamily.anime;
      final listed = listings.entries.where((e) => e.value.extensions.any((x) => x.pkg == installed.pkgName)).firstOrNull;
      if (listed == null) {
        gather.addPresent(SetupExt(_format(anime), installed.pkgName));
        continue;
      }
      gather.add(SetupExt(_format(anime), installed.pkgName), {
        'repo_url': setupNormalized(listed.key),
        'name': installed.displayName,
        'lang': installed.lang,
        'version': installed.versionName,
      });
    }
    if (allRead) gather.covered.addAll(['repo:mihon-apk:', 'ext:mihon-apk:', 'repo:aniyomi-apk:', 'ext:aniyomi-apk:']);
  }

  @override
  Future<Set<String>> installedSourceIds() async => {
        for (final ext in await _extensions.installed())
          for (final source in ext.sources) '${source.id}',
      };

  @override
  Future<SetupOutcome> install(SetupRow row, SetupKey key, {required bool updating, required Map<String, SetupRow> mirror}) async {
    switch (key) {
      // Native `addRepo`: the store is added and its index read.
      case SetupRepo(:final url):
        final text = row.text('url').isEmpty ? url : row.text('url');
        if (!_added(url)) {
          await _extensions.repository(text, fresh: true);
          await deps.rememberRepository(text);
        }
        return const SetupDone();
      // Native `installExt`: found in its repository's listing and installed from there.
      case SetupExt(:final format, :final pkg):
        if (updating) return const SetupDone();
        if ((await _extensions.installed()).any((e) => e.pkgName == pkg)) return const SetupDone();
        final repository = setupRepoUrl(format, setupNormalized(row.text('repo_url')), mirror) ??
            setupRepoUrl(format == 'mihon-apk' ? 'aniyomi-apk' : 'mihon-apk', setupNormalized(row.text('repo_url')), mirror);
        if (repository == null || row.text('repo_url').isEmpty) return SetupFailed(currentL10n().accountSetupRepoInvalid);
        final url = _matchingUrl(repository.toString());
        final listing = await _extensions.repository(url, fresh: true);
        final available = listing.extensions.where((e) => e.pkg == pkg).firstOrNull;
        if (available == null) return SetupFailed(currentL10n().accountSetupNoLongerInRepo);
        if (!_added(url)) await deps.rememberRepository(url);
        await _extensions.install(available, repository: listing);
        return const SetupDone();
      default:
        return const SetupFailed('unknown');
    }
  }

  /// The address as this device added it, when it has the repository already.
  String _matchingUrl(String url) =>
      deps.repositoryUrls().where((u) => setupNormalized(u) == setupNormalized(url)).firstOrNull ?? url;

  @override
  Future<bool> remove(SetupRow row, SetupKey key) async {
    switch (key) {
      case SetupRepo(:final url):
        for (final added in deps.repositoryUrls().where((u) => setupNormalized(u) == setupNormalized(url)).toList()) {
          await deps.forgetRepository(added);
        }
      // Native `uninstallPackage`: a shared extension goes through Android's uninstall.
      case SetupExt(:final pkg):
        if ((await _extensions.installed()).any((e) => e.pkgName == pkg)) await _extensions.uninstall(pkg);
      default:
        break;
    }
    return true;
  }
}
