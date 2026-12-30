import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../l10n/l10n.dart';
import 'crash_log.dart';
import 'settings_keys.dart';
import 'settings_providers.dart';
import 'widgets/settings_controls.dart';
import 'widgets/settings_group.dart';
import 'widgets/settings_page.dart';

/// Android's `OpenSourceLicensesScreen`: every package linked into the app with its licence text, plus the Mihon
/// credit Yorin's Apache-2.0 licence requires.
class OpenSourceLicensesScreen extends StatelessWidget {
  const OpenSourceLicensesScreen({super.key});

  static Future<Map<String, List<String>>> _load() async {
    final out = <String, List<String>>{};
    await for (final entry in LicenseRegistry.licenses) {
      final text = entry.paragraphs.map((p) => '${'  ' * p.indent.clamp(0, 6)}${p.text}').join('\n');
      for (final package in entry.packages) {
        (out[package] ??= []).add(text);
      }
    }
    // Bundled without a Dart package of their own: llama.cpp (on-device AI models) and the provider logos.
    (out['llama.cpp'] ??= []).add(_llamaCppLicence);
    (out['Simple Icons'] ??= []).add(_simpleIconsLicence);
    return Map.fromEntries(out.entries.toList()..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase())));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SettingsPage(
      title: l10n.settingsLicensesTitle,
      children: [
        SettingsGroup(
          footer: '${l10n.settingsLicensesMihon}\n${l10n.settingsLicensesProviderLogos}',
          hasLeading: false,
          children: [
            FutureBuilder<Map<String, List<String>>>(
              future: _load(),
              builder: (context, snapshot) {
                final data = snapshot.data;
                if (data == null) return const Padding(padding: EdgeInsets.all(16), child: CupertinoActivityIndicator());
                return Column(
                  children: [
                    for (final entry in data.entries)
                      SettingsValueRow(
                        title: entry.key,
                        value: '${entry.value.length}',
                        onTap: () => pushSettingsPage(context, entry.key, _LicenseText(package: entry.key, texts: entry.value)),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _LicenseText extends StatelessWidget {
  const _LicenseText({required this.package, required this.texts});

  final String package;
  final List<String> texts;

  @override
  Widget build(BuildContext context) => SettingsPage(
        title: package,
        children: [
          for (final text in texts)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(text, style: TextStyle(fontSize: 12, color: settingsSecondaryLabel(context))),
            ),
        ],
      );
}

/// Android's `AppLanguageScreen`: follow the system language or pick one of the languages the app has strings for.
class AppLanguageScreen extends ConsumerWidget {
  const AppLanguageScreen({super.key});

  static String nameOf(Locale locale) => switch (locale.languageCode) {
        'en' => 'English',
        _ => locale.toLanguageTag(),
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final current = ref.watch(stringSettingProvider(AppSettingKeys.appLanguage));
    final notifier = ref.read(stringSettingProvider(AppSettingKeys.appLanguage).notifier);
    Widget row(String title, String tag) => SettingsRow(
          title: title,
          chevron: false,
          trailing: current == tag ? const Icon(CupertinoIcons.checkmark_alt, size: 18) : null,
          onTap: () => notifier.set(tag),
        );
    return SettingsPage(
      title: l10n.settingsLanguageTitle,
      children: [
        SettingsGroup(
          hasLeading: false,
          footer: l10n.settingsLanguageFooter,
          children: [
            row(l10n.settingsLanguageSystem, ''),
            for (final locale in l10nLocales) row(nameOf(locale), locale.toLanguageTag()),
          ],
        ),
      ],
    );
  }
}

/// Android's `DebugInfoScreen` and `CrashActivity`: the build, the device and the crash log, to copy or share.
class DebugInfoScreen extends StatefulWidget {
  const DebugInfoScreen({super.key, required this.appInfo});

  final String appInfo;

  @override
  State<DebugInfoScreen> createState() => _DebugInfoScreenState();
}

class _DebugInfoScreenState extends State<DebugInfoScreen> {
  late Future<String> _text = _build();

  Future<String> _build() async {
    String device = Platform.operatingSystemVersion;
    try {
      final info = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final a = await info.androidInfo;
        device = '${a.manufacturer} ${a.model}, Android ${a.version.release} (SDK ${a.version.sdkInt})';
      } else if (Platform.isIOS) {
        final i = await info.iosInfo;
        device = '${i.utsname.machine}, ${i.systemName} ${i.systemVersion}';
      }
    } catch (_) {}
    final crash = await CrashLog.read();
    return '${widget.appInfo}\nDevice: $device\nDart: ${Platform.version.split(' ').first}\n'
        '${crash.isEmpty ? '' : '\n--- Crash log ---\n$crash'}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SettingsPage(
      title: l10n.settingsDebugInfoTitle,
      children: [
        FutureBuilder<String>(
          future: _text,
          builder: (context, snapshot) {
            final text = snapshot.data;
            return Column(
              children: [
                SettingsGroup(
                  hasLeading: false,
                  children: [
                    SettingsButtonRow(
                      title: l10n.settingsDebugInfoCopy,
                      onTap: text == null ? null : () => Clipboard.setData(ClipboardData(text: text)),
                    ),
                    SettingsButtonRow(
                      title: l10n.settingsDebugInfoShare,
                      onTap: text == null ? null : () => SharePlus.instance.share(ShareParams(text: text, subject: 'Yorin debug info')),
                    ),
                    SettingsButtonRow(
                      title: l10n.settingsDebugInfoClearCrashLog,
                      destructive: true,
                      onTap: () async {
                        await CrashLog.clear();
                        setState(() => _text = _build());
                      },
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: text == null
                      ? const CupertinoActivityIndicator()
                      : Text(text, style: TextStyle(fontSize: 11, fontFamily: 'Menlo', color: settingsSecondaryLabel(context))),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

const _llamaCppLicence = '''
MIT License

Copyright (c) 2023-2026 The ggml authors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.''';

const _simpleIconsLicence =
    'Provider logos in Translation > My AI keys from Simple Icons 16.41.0 (https://simpleicons.org), CC0-1.0. '
    'Trademarks belong to their owners.';
