import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/palette_extras.dart';
import '../settings_format.dart';
import '../settings_providers.dart';
import '../widgets/settings_group.dart';
import '../widgets/settings_icon.dart';
import 'app_updater.dart';
import 'update_rules.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/page_sheet.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../../l10n/l10n.dart';

/// The update sheet: version, release date, the notes, and the install, skip and later buttons (iOS `AppUpdateView`).
class AppUpdateSheet extends ConsumerWidget {
  const AppUpdateSheet({super.key, required this.update});

  final AppUpdate update;

  static Future<void> show(BuildContext context, WidgetRef ref, AppUpdate update) async {
    // `.sheet(item:) { AppUpdateView().formSheetSizing() }`: a large page sheet over the scaled-back app.
    await showPageSheet<void>(context, (_) => AppUpdateSheet(update: update));
    // "Later", a swipe or off to the installer: it does not come back on its own for a while.
    final updater = ref.read(appUpdaterProvider.notifier);
    await updater.snooze();
    updater.dismiss();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final info = ref.watch(appInfoProvider);
    final updater = ref.read(appUpdaterProvider.notifier);
    final ios = ref.watch(updatePlatformProvider) == 'ios';
    final date = update.release.publishedAt;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(context.l10n.settingsUpdateAvailable),
        backgroundColor: palette.background,
        automaticallyImplyLeading: false,
      ),
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(20).plusBottomInset(context),
                children: [
                  Text(
                    '${info.name} ${update.displayVersion}',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: palette.onSurface),
                  ),
                  if (date != null)
                    Text(
                      context.l10n.settingsUpdateReleased(formattedDate(date.toLocal(), '')),
                      style: TextStyle(fontSize: 15, color: palette.secondaryText),
                    ),
                  Text(
                    context.l10n.settingsUpdateInstalledShort(info.versionWithBuild),
                    style: TextStyle(fontSize: 15, color: palette.secondaryText),
                  ),
                  const SizedBox(height: Spacing.l),
                  Container(height: 0.5, color: palette.separator),
                  const SizedBox(height: Spacing.l),
                  ReleaseNotesText(markdown: update.notes),
                ],
              ),
            ),
            Container(
              color: palette.background,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: CupertinoButton.filled(
                      color: palette.primary,
                      borderRadius: BorderRadius.circular(Radii.button),
                      onPressed: () async {
                        await updater.install(update);
                        if (context.mounted) Navigator.of(context).pop();
                      },
                      child: Text(
                        ios ? context.l10n.settingsUpdateInstallSideStore : context.l10n.settingsUpdateDownload,
                        style: TextStyle(color: palette.onPrimary, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      CupertinoButton(
                        onPressed: () async {
                          await updater.skip(update);
                          if (context.mounted) Navigator.of(context).pop();
                        },
                        child: Text(context.l10n.settingsUpdateSkipVersion),
                      ),
                      CupertinoButton(onPressed: () => Navigator.of(context).pop(), child: Text(context.l10n.settingsUpdateLater)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// GitHub release notes: headings, bullet lists and paragraphs as blocks, with inline Markdown (bold, italics, code,
/// links as plain text) inside each.
class ReleaseNotesText extends StatelessWidget {
  const ReleaseNotesText({super.key, required this.markdown});

  final String markdown;

  /// Inline Markdown as spans: `**bold**`, `*italic*` / `_italic_`, `` `code` `` and `[text](url)` (as the text).
  static List<InlineSpan> inline(String text, TextStyle base) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'\*\*(.+?)\*\*|`(.+?)`|\[(.+?)\]\(.+?\)|\*(.+?)\*|_(.+?)_');
    var index = 0;
    for (final m in pattern.allMatches(text)) {
      if (m.start > index) spans.add(TextSpan(text: text.substring(index, m.start)));
      if (m[1] != null) {
        spans.add(
          TextSpan(
            text: m[1],
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        );
      } else if (m[2] != null) {
        spans.add(
          TextSpan(
            text: m[2],
            style: const TextStyle(fontFamily: 'Menlo', fontSize: 14),
          ),
        );
      } else if (m[3] != null) {
        spans.add(TextSpan(text: m[3]));
      } else {
        spans.add(
          TextSpan(
            text: m[4] ?? m[5],
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
        );
      }
      index = m.end;
    }
    if (index < text.length) spans.add(TextSpan(text: text.substring(index)));
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final base = TextStyle(fontSize: 17, color: palette.onSurface);
    if (markdown.trim().isEmpty) {
      return Text(context.l10n.settingsUpdateNoNotes, style: base.copyWith(color: palette.secondaryText));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final block in ReleaseNotesBlock.parse(markdown))
          Padding(
            padding: EdgeInsets.only(top: block is NotesHeading ? 14 : 8),
            child: switch (block) {
              NotesHeading(:final level, :final text) => Text.rich(
                TextSpan(children: inline(text, base)),
                style: base.copyWith(fontSize: level <= 2 ? 20 : 17, fontWeight: FontWeight.w600),
              ),
              NotesBullet(:final text) => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('•', style: base),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(TextSpan(children: inline(text, base)), style: base),
                  ),
                ],
              ),
              NotesParagraph(:final text) => Text.rich(TextSpan(children: inline(text, base)), style: base),
            },
          ),
      ],
    );
  }
}

/// Settings › About: the automatic check switch and a forced check with its result.
class AppUpdateSettingsSection extends ConsumerWidget {
  const AppUpdateSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final state = ref.watch(appUpdaterProvider);
    final updater = ref.read(appUpdaterProvider.notifier);
    final info = ref.watch(appInfoProvider);
    final configured = updater.isConfigured;
    final ios = ref.watch(updatePlatformProvider) == 'ios';
    final checking = state.kind == UpdateStatusKind.checking;
    final accent = palette.readableAccent(palette.surface);
    // iOS: these are list Buttons whose `.foregroundStyle(.primary)` titles resolve to the tint (grey when disabled).
    final buttonTint = palette.readableAccent(settingsCardColor(context));
    final checkEnabled = !checking && configured;

    final Widget? status = switch (state.kind) {
      UpdateStatusKind.idle => null,
      UpdateStatusKind.checking => const CupertinoActivityIndicator(),
      UpdateStatusKind.upToDate => Text(context.l10n.settingsUpdateUpToDate, style: TextStyle(color: palette.secondaryText)),
      UpdateStatusKind.available => Text(
        state.update?.displayVersion ?? '',
        style: TextStyle(color: palette.secondaryText),
      ),
      UpdateStatusKind.failed => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 160),
        child: Text(
          state.message ?? '',
          maxLines: 2,
          textAlign: TextAlign.end,
          style: const TextStyle(fontSize: 13, color: CupertinoColors.systemRed),
        ),
      ),
    };

    return SettingsGroup(
      footer: [
        context.l10n.settingsUpdateInstalled(info.versionWithBuild),
        if (ios) context.l10n.settingsUpdateSideStoreFooter(info.name),
      ].join(' '),
      children: [
        SettingsRow(
          title: context.l10n.settingsUpdateCheck,
          icon: CupertinoIcons.arrow_down_circle_fill,
          color: CupertinoColors.systemBlue,
          chevron: false,
          titleColor: checkEnabled ? buttonTint : CupertinoColors.tertiaryLabel.resolveFrom(context),
          onTap: checkEnabled ? () => updater.check(force: true) : null,
          trailing: status,
        ),
        SettingsSwitchRow(
          title: context.l10n.settingsUpdateAutomatic,
          // iOS `clock.arrow.circlepath` on SwiftUI's `.teal` (iOS 26; CupertinoColors.systemTeal is the paler
          // pre-iOS 15 teal, which read as faded).
          icon: CupertinoIcons.clock_fill,
          glyph: const ClockArrowCirclepathGlyph(),
          color: const CupertinoDynamicColor.withBrightness(color: Color(0xFF00C3D0), darkColor: Color(0xFF00D2E0)),
          value: updater.automaticEnabled,
          onChanged: updater.setAutomatic,
        ),
        if (configured && updater.sourceUri != null)
          SettingsRow(
            title: context.l10n.settingsUpdateAddToSideStore(info.name),
            icon: CupertinoIcons.add_circled_solid,
            color: CupertinoColors.systemPurple,
            chevron: false,
            titleColor: buttonTint,
            onTap: updater.addSource,
          ),
        // iOS has no install row: the update sheet presents itself. Elsewhere the row stays as the way back to it.
        if (!ios && state.kind == UpdateStatusKind.available && state.update != null)
          SettingsRow(
            title: context.l10n.settingsUpdateInstallVersion(state.update!.displayVersion),
            icon: CupertinoIcons.cloud_download_fill,
            color: accent,
            chevron: false,
            onTap: () => updater.present(state.update!),
          ),
      ],
    );
  }
}
