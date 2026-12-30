/// The setup stores this build has (iOS `AppSetupDevice` collect and apply paths): JS manga extensions and their
/// repositories, media sources and their repositories, LNReader plugins and their repositories, and the source
/// choices and languages in the settings store.
library;

import 'dart:ui' show PlatformDispatcher;

import '../../../data/account/cloud_json.dart';
import '../../../data/account/setup/setup_key.dart';
import '../../../data/account/setup/setup_mirror.dart';
import '../../../data/account/setup/setup_row.dart';
import '../../../data/db/media_records.dart';
import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/settings_store.dart';
import '../../../l10n/l10n.dart';
import '../../../sources/js/js_extension_manager.dart';
import '../../../sources/media/media_source_manager.dart';
import '../../../sources/novel/novel_source_manager.dart';
import 'setup_device.dart';

bool _sameUrl(String text, String normalized) => SetupUrl.normalize(text) == normalized;

/// `repo:yorin-js:` and `ext:yorin-js:` through the JS extension manager.
class JsSetupStore implements SetupStore {
  JsSetupStore(this.manager);
  final JsExtensionManager manager;

  @override
  bool handles(SetupKey key) =>
      (key is SetupRepo && key.format == 'yorin-js') || (key is SetupExt && key.format == 'yorin-js');

  @override
  Future<void> collect(SetupGather gather) async {
    final state = manager.state;
    if (!state.loaded) return;
    gather.covered.addAll(['repo:yorin-js:', 'ext:yorin-js:']);
    for (final url in state.repositories) {
      gather.add(SetupRepo('yorin-js', url), setupRepoData(url, 'manga'));
    }
    for (final installed in state.installed.values) {
      gather.add(SetupExt('yorin-js', installed.info.pkg), {
        'repo_url': setupNormalized(installed.repository),
        'name': installed.info.name,
        'lang': installed.info.lang,
        'version': installed.info.versionName,
      });
    }
    for (final pkg in state.broken.keys) {
      gather.addPresent(SetupExt('yorin-js', pkg));
    }
  }

  @override
  Future<Set<String>> installedSourceIds() async => {for (final s in manager.state.sources) '${s.id}'};

  @override
  Future<SetupOutcome> install(SetupRow row, SetupKey key, {required bool updating, required Map<String, SetupRow> mirror}) async {
    switch (key) {
      case SetupRepo(:final url):
        final text = row.text('url').isEmpty ? url : row.text('url');
        if (!manager.state.repositories.any((r) => _sameUrl(r, url))) await manager.addRepository(text);
        return const SetupDone();
      case SetupExt(:final pkg):
        if (updating) return const SetupDone();
        final repository = setupRepoUrl('yorin-js', SetupUrl.normalize(row.text('repo_url')) ?? '', mirror);
        if (repository == null) return SetupFailed(currentL10n().accountSetupRepoInvalid);
        final index = await manager.fetchIndex(repository.toString());
        final info = index.where((i) => i.pkg == pkg).firstOrNull;
        if (info == null) return SetupFailed(currentL10n().accountSetupNoLongerInRepo);
        if (!manager.state.repositories.any((r) => _sameUrl(r, setupNormalized(repository.toString())))) {
          await manager.addRepository(repository.toString());
        } else {
          try {
            await manager.refresh();
          } catch (_) {
            // Another repository failing doesn't stop this install.
          }
        }
        await manager.install(info);
        return const SetupDone();
      default:
        return const SetupFailed('unknown');
    }
  }

  @override
  Future<bool> remove(SetupRow row, SetupKey key) async {
    switch (key) {
      case SetupRepo(:final url):
        for (final repo in manager.state.repositories.where((r) => _sameUrl(r, url)).toList()) {
          await manager.removeRepository(repo);
        }
      case SetupExt(:final pkg):
        if (manager.state.installed.containsKey(pkg)) await manager.uninstall(pkg);
      default:
        break;
    }
    return true;
  }
}

/// `repo:shiori:`, `repo:zangetsu:` and `media:` through the media source manager.
class MediaSetupStore implements SetupStore {
  MediaSetupStore(this.manager);
  final MediaSourceManager manager;

  @override
  bool handles(SetupKey key) =>
      (key is SetupRepo && (key.format == 'shiori' || key.format == 'zangetsu')) || key is SetupMedia;

  @override
  Future<void> collect(SetupGather gather) async {
    final repos = await manager.repositories();
    gather.covered.addAll(['repo:shiori:', 'repo:zangetsu:']);
    for (final repo in repos) {
      final data = setupRepoData(repo.url, 'media')..['name'] = repo.name;
      if (repo.signingKey != null && repo.signingKey!.isNotEmpty) data['signing_key'] = repo.signingKey;
      gather.add(SetupRepo(repo.kind, repo.url), data);
    }
    // A source that is installed but won't load can't be keyed, so with one around nothing is judged removed.
    if (manager.brokenSources().isEmpty) gather.covered.add('media:');
    for (final installed in manager.installedSources()) {
      final entry = installed.entry;
      final definitions = manager.settingDefinitions(installed.id);
      final secret = {for (final d in definitions) if (d.isSecret) d.key};
      final values = await manager.settingValues(installed.id);
      gather.add(SetupMedia(entry.repository.toString(), entry.scriptId), {
        'repo_url': setupNormalized(entry.repository.toString()),
        'key': entry.scriptId,
        'name': entry.name,
        'settings': SetupSecrets.filter({
          for (final e in values.entries)
            if (!secret.contains(e.key)) e.key: e.value,
        }),
      });
    }
  }

  @override
  Future<Set<String>> installedSourceIds() async => {for (final s in manager.installedSources()) '${s.id}'};

  @override
  Future<SetupOutcome> install(SetupRow row, SetupKey key, {required bool updating, required Map<String, SetupRow> mirror}) async {
    switch (key) {
      case SetupRepo(:final format, :final url):
        final text = row.text('url').isEmpty ? url : row.text('url');
        final repos = await manager.repositories();
        if (!repos.any((r) => _sameUrl(r.url, url))) {
          await manager.store.saveMediaSourceRepo(MediaSourceRepoRecord(
            url: text,
            name: row.text('name'),
            kind: format,
            signingKey: Cj.string(row.data['signing_key']),
          ));
        }
        return const SetupDone();
      case SetupMedia(:final repoUrl, :final id):
        int? sourceId;
        if (updating) {
          sourceId = manager
              .installedSources()
              .where((s) => s.entry.scriptId == id && setupNormalized(s.entry.repository.toString()) == repoUrl)
              .firstOrNull
              ?.id;
        } else {
          final format = ['shiori', 'zangetsu'].firstWhere(
            (f) => mirror[SetupRepo(f, repoUrl).string ?? ''] != null,
            orElse: () => 'shiori',
          );
          final url = setupRepoUrl(format, repoUrl, mirror);
          if (url == null) return SetupFailed(currentL10n().accountSetupRepoInvalid);
          final index = await manager.fetchIndex(url);
          final entry = index.entries.where((e) => e.scriptId == id).firstOrNull;
          if (entry == null) return SetupFailed(currentL10n().accountSetupNoLongerInRepo);
          sourceId = (await manager.install(entry))?.id;
        }
        final settings = Cj.object(row.data['settings']);
        if (sourceId != null && settings != null) {
          for (final e in SetupSecrets.filter(settings).entries) {
            try {
              await manager.setSetting(e.value, key: e.key, id: sourceId);
            } catch (_) {}
          }
        }
        return const SetupDone();
      default:
        return const SetupFailed('unknown');
    }
  }

  @override
  Future<bool> remove(SetupRow row, SetupKey key) async {
    switch (key) {
      case SetupRepo(:final url):
        for (final repo in await manager.repositories()) {
          if (_sameUrl(repo.url, url)) await manager.store.removeMediaSourceRepo(repo.url);
        }
      case SetupMedia(:final repoUrl, :final id):
        final source = manager
            .installedSources()
            .where((s) => s.entry.scriptId == id && _sameUrl(s.entry.repository.toString(), repoUrl))
            .firstOrNull;
        if (source != null) await manager.uninstall(source.id);
      default:
        break;
    }
    return true;
  }
}

/// `repo:lnreader:` and `plugin:lnreader:` through the novel source manager.
class NovelSetupStore implements SetupStore {
  NovelSetupStore(this.manager);
  final NovelSourceManager manager;

  @override
  bool handles(SetupKey key) => (key is SetupRepo && key.format == 'lnreader') || key is SetupPluginKey;

  @override
  Future<void> collect(SetupGather gather) async {
    gather.covered.add('repo:lnreader:');
    for (final repo in await manager.repositories()) {
      gather.add(SetupRepo('lnreader', repo.url), setupRepoData(repo.url, 'novel')..['name'] = repo.name);
    }
    final scan = manager.installed();
    gather.covered.add('plugin:lnreader:');
    for (final plugin in scan.valid) {
      gather.add(SetupPluginKey('lnreader', plugin.pluginId), {
        'repo_url': setupNormalized(plugin.repository),
        'name': plugin.name,
        'version': plugin.version,
      });
    }
    for (final plugin in scan.corrupt) {
      gather.addPresent(SetupPluginKey('lnreader', plugin.pluginId));
    }
  }

  @override
  Future<Set<String>> installedSourceIds() async => {for (final p in manager.installed().valid) '${p.id}'};

  @override
  Future<SetupOutcome> install(SetupRow row, SetupKey key, {required bool updating, required Map<String, SetupRow> mirror}) async {
    switch (key) {
      case SetupRepo(:final url):
        final text = row.text('url').isEmpty ? url : row.text('url');
        final repos = await manager.repositories();
        if (!repos.any((r) => _sameUrl(r.url, url))) {
          final uri = Uri.tryParse(text);
          if (uri == null) return SetupFailed(currentL10n().accountSetupRepoInvalid);
          await manager.addRepository(uri);
        }
        return const SetupDone();
      case SetupPluginKey(:final id):
        if (updating) return const SetupDone();
        final url = setupRepoUrl('lnreader', SetupUrl.normalize(row.text('repo_url')) ?? '', mirror);
        if (url == null) return SetupFailed(currentL10n().accountSetupRepoInvalid);
        final index = await manager.fetchIndex(url);
        final entry = index.entries.where((e) => e.pluginId == id).firstOrNull;
        if (entry == null) return SetupFailed(currentL10n().accountSetupNoLongerInRepo);
        await manager.install(entry);
        return const SetupDone();
      default:
        return const SetupFailed('unknown');
    }
  }

  @override
  Future<bool> remove(SetupRow row, SetupKey key) async {
    switch (key) {
      case SetupRepo(:final url):
        for (final repo in await manager.repositories()) {
          if (_sameUrl(repo.url, url)) {
            final uri = Uri.tryParse(repo.url);
            if (uri != null) await manager.removeRepository(uri);
          }
        }
      case SetupPluginKey(:final id):
        final plugin = manager.installed().valid.where((p) => p.pluginId == id).firstOrNull;
        if (plugin != null) manager.uninstall(plugin);
      default:
        break;
    }
    return true;
  }
}

/// Reads and writes the settings of an extension source (its own SharedPreferences), without secrets.
abstract interface class SourceSettingsAccess {
  Future<Map<String, Object?>> read(String id);
  Future<void> write(String id, Map<String, Object?> settings);
}

/// Pinned and hidden sources and the enabled languages, in the settings store. Written only for what the user
/// chose: a new device's default languages must not overwrite the account's.
class ChoicesSetupStore implements SetupStore {
  ChoicesSetupStore(this.settings, {required this.installedKinds, required this.mirrorKeys, this.sourceSettings});

  /// The extension sources' own settings (Android): a `source:<id>` row's `settings`, as native
  /// `AndroidSetupDevice.sourcePrefs` reads them and `writeSourcePrefs` writes them back. Null where there are none.
  final SourceSettingsAccess? sourceSettings;

  final SettingsStore settings;

  /// Every installed source id on this device (from the other stores and the built-in sources) with its row kind:
  /// `manga`, `media` or `novel`.
  final Future<Map<String, String>> Function() installedKinds;

  /// The keys the mirror holds, so a source whose choices were reset still writes its row.
  final Iterable<String> Function() mirrorKeys;

  @override
  bool handles(SetupKey key) => key is SetupSource || key is SetupLangs;

  @override
  Future<void> collect(SetupGather gather) async {
    final choseEvery = settings.isSet(SettingKeys.showEveryLanguage);
    if (choseEvery || settings.isSet(SettingKeys.enabledLanguages)) {
      gather.add(const SetupLangs(), {
        'codes': settings.isSet(SettingKeys.enabledLanguages)
            ? settings.get(SettingKeys.enabledLanguages)
            : SettingKeys.defaultLanguages(PlatformDispatcher.instance.locale.languageCode),
        if (choseEvery) 'show_every': settings.get(SettingKeys.showEveryLanguage),
      });
    }
    final pinned = settings.get(SettingKeys.pinnedSources).toSet();
    final hidden = settings.get(SettingKeys.hiddenSources).toSet();
    final known = <String>{
      for (final key in mirrorKeys())
        if (SetupKey.parse(key) case SetupKeyParsed(key: SetupSource(:final id))) id,
    };
    final installed = await installedKinds();
    for (final id in {...pinned, ...hidden, ...known}) {
      final kind = installed[id];
      if (kind == null) continue;
      var values = <String, Object?>{};
      try {
        values = await sourceSettings?.read(id) ?? values;
      } catch (_) {
        // A host that does not answer leaves the row without settings, as for a source with none.
      }
      gather.add(SetupSource(id), {
        'pinned': pinned.contains(id),
        'hidden': hidden.contains(id),
        'settings': values,
        'kind': kind,
      });
    }
  }

  @override
  Future<Set<String>> installedSourceIds() async => const {};

  @override
  Future<SetupOutcome> install(SetupRow row, SetupKey key, {required bool updating, required Map<String, SetupRow> mirror}) async {
    switch (key) {
      case SetupSource(:final id):
        final pinned = Cj.boolean(row.data['pinned']);
        if (pinned != null) await _toggle(SettingKeys.pinnedSources, id, pinned);
        final hidden = Cj.boolean(row.data['hidden']);
        if (hidden != null) await _toggle(SettingKeys.hiddenSources, id, hidden);
        final values = Cj.object(row.data['settings']);
        if (values != null && values.isNotEmpty && sourceSettings != null) {
          try {
            await sourceSettings!.write(id, {...values});
          } catch (_) {
            // The source is not installed yet: its settings arrive with the next sync, once it is.
          }
        }
        return const SetupDone();
      case SetupLangs():
        final codes = (Cj.array(row.data['codes']) ?? const []).map(Cj.string).whereType<String>().toSet();
        if (codes.isNotEmpty) await settings.set(SettingKeys.enabledLanguages, codes.toList());
        final every = Cj.boolean(row.data['show_every']);
        if (every != null) await settings.set(SettingKeys.showEveryLanguage, every);
        return const SetupDone();
      default:
        return const SetupFailed('unknown');
    }
  }

  Future<void> _toggle(SettingKey<List<String>> key, String id, bool on) async {
    final current = settings.get(key).toSet();
    final changed = on ? current.add(id) : current.remove(id);
    if (changed) await settings.set(key, current.toList());
  }

  @override
  Future<bool> remove(SetupRow row, SetupKey key) async => true;
}
