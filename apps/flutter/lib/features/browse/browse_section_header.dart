/// What a Browse › Sources section header offers on the right (iOS `sectionHeader`): Hide for Last used and Pinned,
/// your languages (and the way to change them) for the installed sources; and the note under the rows.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart' show BoolKey;
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../domain/sources/source_language_groups.dart';
import '../../l10n/l10n.dart';
import '../sources/source_group_rows.dart' show openSourceLanguages;
import '../sources/source_widgets.dart';
import 'browse_prefs.dart';
import 'source_sections.dart' show BrowseSection, BrowseSectionKind, languageName;

Widget? browseSectionTrailing(BuildContext context, WidgetRef ref, BrowseSection<Object?> section) {
  Widget hide(BoolKey key) => SectionHeaderButton(
        label: context.l10n.browseHide,
        semanticLabel: context.l10n.browseHideSection(section.title),
        onTap: () => ref.read(boolPrefProvider(key).notifier).set(false),
      );
  switch (section.kind) {
    case BrowseSectionKind.lastUsed:
      return hide(BrowseKeys.showLastUsed);
    case BrowseSectionKind.pinned:
      return hide(BrowseKeys.showPinned);
    case BrowseSectionKind.server:
      return null;
    case BrowseSectionKind.installed:
      final codes = [for (final c in ref.watch(languageOrderProvider)) if (SourceLanguageGroups.code(c) != 'all') c];
      final title = ref.watch(showEveryLanguageProvider) || codes.isEmpty ? context.l10n.browseAllLanguages : codes.map(languageName).join(', ');
      final palette = context.palette;
      return Semantics(
        button: true,
        label: title,
        hint: context.l10n.browseSourceLanguagesTitle,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => openSourceLanguages(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: IosType.footnote.semibold.copyWith(color: palette.readableAccent(palette.background)),
            ),
          ),
        ),
      );
  }
}

/// "One row per source…", under the list when a source has several languages.
class BrowseRowsFooter extends StatelessWidget {
  const BrowseRowsFooter({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.l),
        child: Text(context.l10n.browseOneRowFooter, style: IosType.footnote.copyWith(color: context.palette.secondaryText)),
      );
}
