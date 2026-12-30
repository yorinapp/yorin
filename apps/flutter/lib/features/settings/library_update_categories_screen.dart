import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../design/theme.dart';
import '../../design/widgets/palette_extras.dart';
import '../browse/browse_prefs.dart';
import '../recents/library_update/library_updater.dart';
import 'widgets/settings_group.dart';
import 'widgets/settings_page.dart';
import '../../l10n/l10n.dart';

/// "Categories to update" (iOS `UpdateCategoriesView`): tap to include, again to exclude, again to clear.
class LibraryUpdateCategoriesScreen extends ConsumerWidget {
  const LibraryUpdateCategoriesScreen({super.key});

  /// The categories row's value: "All", or the included ones and the excluded ones.
  static String summary(Set<String> included, Set<String> excluded, [L10n? l10n]) {
    final s = l10n ?? currentL10n();
    String names(Set<String> keys) =>
        ([for (final k in keys) k == defaultCategoryKey ? s.settingsDefaultCategory : k]..sort()).join(', ');
    final parts = [included.isEmpty ? s.settingsCategoriesAll : names(included)];
    if (excluded.isNotEmpty) parts.add(s.settingsCategoriesNot(names(excluded)));
    return parts.join('; ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final included = ref.watch(stringsSettingProvider(includedCategoriesKey)).toSet();
    final excluded = ref.watch(stringsSettingProvider(excludedCategoriesKey)).toSet();
    final categories = ref.watch(categoriesProvider).value ?? const <CategoryRecord>[];
    final keys = [defaultCategoryKey, for (final c in categories) if (c.id != CategoryRecord.defaultId) c.name];

    Future<void> cycle(String key) async {
      final inc = {...included};
      final exc = {...excluded};
      if (exc.contains(key)) {
        exc.remove(key);
      } else if (inc.contains(key)) {
        inc.remove(key);
        exc.add(key);
      } else {
        inc.add(key);
      }
      await ref.read(stringsSettingProvider(includedCategoriesKey).notifier).set(inc.toList()..sort());
      await ref.read(stringsSettingProvider(excludedCategoriesKey).notifier).set(exc.toList()..sort());
    }

    return SettingsPage(
      title: context.l10n.settingsLibraryCategoriesToUpdate,
      children: [
        SettingsGroup(
          hasLeading: false,
          footer: context.l10n.settingsCategoriesToUpdateFooter,
          children: [
            for (final key in keys)
              SettingsRow(
                title: key == defaultCategoryKey ? context.l10n.settingsDefaultCategory : key,
                chevron: false,
                onTap: () => cycle(key),
                // `.foregroundStyle(.tint)` (the theme's accent) and `.secondary`, each with its label.
                trailing: excluded.contains(key)
                    ? Icon(
                        CupertinoIcons.minus_circle_fill,
                        color: CupertinoColors.systemRed,
                        semanticLabel: context.l10n.settingsCategoriesExcluded,
                      )
                    : included.contains(key)
                    ? Icon(CupertinoIcons.checkmark_circle_fill, color: context.palette.readableAccent(settingsCardColor(context)), semanticLabel: context.l10n.settingsCategoriesIncluded)
                    : Icon(CupertinoIcons.circle, color: settingsSecondaryLabel(context), semanticLabel: context.l10n.settingsCategoriesNotChosen),
              ),
          ],
        ),
      ],
    );
  }
}
