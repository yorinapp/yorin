import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/social_features.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../sources/manga_source.dart';
import '../account/account_settings_screen.dart';
import '../backup/backup_settings_screen.dart';
import '../downloads/download_settings_screen.dart';
import '../library/library_modes.dart';
import '../onboarding/finish_update.dart';
import '../habits/reading_habits_settings.dart' show habitsRowValueProvider;
import '../reader/reader_settings_screen.dart';
import 'about_screen.dart';
import 'contributors/contributors.dart' show contributorsProvider;
import 'advanced_settings_screen.dart';
import 'appearance_settings_screen.dart';
import 'browse_settings_screen.dart';
import 'discord/discord_settings.dart';
import 'general_settings_screen.dart';
import 'library_settings_screen.dart';
import 'modes_settings_screen.dart';
import 'security_settings_screen.dart';
import 'settings_counts.dart';
import 'settings_destinations.dart';
import 'settings_keys.dart';
import 'settings_providers.dart';
import 'settings_sections.dart' hide SettingsPage;
import 'settings_sections.dart' as sections show SettingsPage;
import 'widgets/settings_group.dart';
import 'widgets/settings_icon.dart';
import 'widgets/settings_page.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../search/search_screen.dart' show GlassSearchField;
import '../../l10n/l10n.dart';

/// The Settings tab, ported from iOS `SettingsView`: the account, Sources, incognito mode, Modes, the download
/// manager and stats, then J2K's settings sections in J2K's order, and Help and About. A search field filters every
/// setting by name (J2K's settings search). Pages other features own open through [settingsPagesProvider].
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  /// iOS 26 `.searchable`'s field: a 44-pt glass capsule ([GlassSearchField]) in the navigation bar's search drawer,
  /// which is 54 pt with the space under it (as Recents' drawer, measured on the iPhone).
  static const searchFieldHeight = 44.0;
  static const searchGap = 10.5;
  static const _searchExtent = searchFieldHeight + searchGap;

  /// The large title's height: past it (and the field) the field is under the bar, out of sight.
  static const _largeTitleExtent = 52.0;

  final _query = TextEditingController();
  final _scroll = ScrollController();

  /// iOS 26 keeps `.searchable`'s field out of sight at the top of the list until the list is pulled down, and tucks
  /// it away again once the list scrolls on while it is empty and not being typed in.
  bool _searchShown = false;
  bool _hiding = false;
  final _searchFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    // iOS `ContributorsStore.init` reads the cached or bundled list synchronously, so Contributors and the Discord
    // credit are filled on their first frame. Flutter reads assets asynchronously: start the read with Settings.
    ref.read(contributorsProvider);
    _searchFocus.addListener(_focusChanged);
  }

  @override
  void dispose() {
    _searchFocus.removeListener(_focusChanged);
    _searchFocus.dispose();
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String get _text => _query.text;

  /// Whether the search is in use: iOS then hides the navigation bar and its large title, and the field moves up to
  /// the top with the round close button beside it (`hidesNavigationBarDuringPresentation`).
  bool get _active => _searchFocus.hasFocus || _text.isNotEmpty;

  void _focusChanged() {
    final changed = _active != _activeShown;
    // Back from the search, the field stays in the drawer under the large title.
    setState(() => _searchShown = _searchShown || !_active);
    if (changed && _scroll.hasClients) {
      // The bar changes above the list: start the results (or the list again) from the top.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(0);
      });
    }
  }

  /// [_active] as of the last build.
  bool _activeShown = false;

  bool _onScroll(ScrollNotification n) {
    if (_active) return false;
    if (n.metrics.axis != Axis.vertical || n.depth != 0) return false;
    if (!_searchShown && n.metrics.pixels < -36) {
      setState(() => _searchShown = true);
    } else if (_searchShown &&
        n is ScrollEndNotification &&
        _text.isEmpty &&
        !_searchFocus.hasFocus &&
        n.metrics.pixels > _searchExtent + _largeTitleExtent) {
      // Scrolled on with the field out of sight: drop it, and move the list by as much so nothing on screen moves.
      final pixels = n.metrics.pixels;
      setState(() {
        _searchShown = false;
        _hiding = true;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo((pixels - _searchExtent).clamp(0, _scroll.position.maxScrollExtent));
        if (mounted) setState(() => _hiding = false);
      });
    }
    return false;
  }

  /// Keeps the field (and its focus) when it moves between the drawer and the active bar.
  final _fieldKey = GlobalKey(debugLabel: 'settings.search');

  Widget _field() => KeyedSubtree(
    key: _fieldKey,
    child: GlassSearchField(
      key: const ValueKey('settings.search'),
      controller: _query,
      focusNode: _searchFocus,
      placeholder: context.l10n.settingsSearchPlaceholder,
      // In the drawer under the large title the field is the flat grey capsule (measured on the iPhone: #E3E3E4 on
      // the #F2F2F2 page), not glass; it stands 10.5 pt above the account card. Active, it moves into the glass bar.
      filled: !_active,
      onChanged: (_) => setState(() {}),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final active = _active;
    _activeShown = active;
    // iOS checks the raw query (`query.isEmpty`): a space alone already shows the search results.
    final query = _text;
    final l10n = context.l10n;
    final empty = query.isNotEmpty &&
        searchSettings(query, discordAvailable: ref.watch(discordAvailableProvider), l10n: l10n).isEmpty &&
        searchSettingsPages(query, l10n: l10n).isEmpty;
    final groups = query.isEmpty ? _rootGroups(context) : (empty ? const <Widget>[] : _searchResults(context));
    final searching = _searchShown || active;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: CustomScrollView(
          controller: _scroll,
          // A `List` always pulls down, however short, so the search field can be revealed.
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          slivers: [
            if (active)
              SliverPersistentHeader(
                pinned: true,
                delegate: SettingsActiveSearchBar(top: MediaQuery.paddingOf(context).top, field: _field(), palette: palette),
              )
            else ...[
              // Once rows scroll under it, the bar is the frosted bar material with a hairline (a large-title List
              // with `.searchable`), not the light veil of other bars.
              YorinSliverNavigationBar(
                largeTitle: Text(l10n.settingsTitle),
                scrollEdgeStyle: ScrollEdgeStyle.bar,
                hairline: true,
              ),
              SliverToBoxAdapter(
                child: AnimatedSize(
                  duration: _hiding ? Duration.zero : const Duration(milliseconds: 250),
                  curve: Curves.easeOut,
                  alignment: Alignment.topCenter,
                  child: searching
                      ? Padding(padding: const EdgeInsets.only(bottom: searchGap), child: _field())
                      : const SizedBox(width: double.infinity),
                ),
              ),
            ],
            if (empty)
              // `ContentUnavailableView.search(text:)` over the list, centred.
              SliverFillRemaining(hasScrollBody: false, child: Center(child: _noResults(context, query)))
            else ...[
              SliverList.list(
                children: [
                  for (var i = 0; i < groups.length; i++)
                    // Under the large title or the search drawer the first card sits right below them; under the
                    // active search bar a List's first section keeps its usual top gap.
                    i == 0 && !active ? SettingsFirstSection(gap: 0, headerGap: 0, child: groups[i]) : groups[i],
                ],
              ),
              const SliverBottomInset(extra: Spacing.xxl),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _rootGroups(BuildContext context) {
    final palette = context.palette;
    final sourceCount = ref.watch(installedSourcesProvider).length;
    final storeReady = ref.watch(settingsStoreProvider).hasValue;
    final incognito = ref.watch(boolSettingProvider(SettingKeys.incognitoMode));
    final modes = ref.watch(modeProvider);
    final info = ref.watch(appInfoProvider);
    void open(SettingsDestination d) => openSettingsDestination(context, ref, d);
    final l10n = context.l10n;
    return [
      if (ref.watch(finishUpdateProvider).isNotEmpty) FinishUpdateSettingsGroup(trailing: (n) => _count(context, n)),
      SettingsGroup(
        children: [
          AccountSettingsRow(onTap: () => open(SettingsDestination.account)),
          const AccountFriendsSettingsRow(),
        ],
      ),
      SettingsGroup(
        footer: l10n.settingsSourcesFooter,
        children: [
          SettingsRow(
            title: l10n.settingsSources,
            subtitle: l10n.settingsSourcesSubtitle(sourceCount),
            icon: CupertinoIcons.cube_box_fill,
            glyph: const PuzzlePieceGlyph(),
            symbol: 'puzzlepiece.extension.fill',
            color: CupertinoColors.systemPurple,
            // `.listRowBackground(Color.accentColor.opacity(0.14))`: the accent over the page, not over the card.
            background: Color.alphaBlend(palette.primary.withValues(alpha: 0.14), palette.background),
            identifier: 'settings.sources.row',
            onTap: () => open(SettingsDestination.sources),
          ),
        ],
      ),
      SettingsGroup(
        children: [
          SettingsSwitchRow(
            title: l10n.settingsIncognitoMode,
            subtitle: l10n.settingsIncognitoSubtitle,
            icon: CupertinoIcons.eyeglasses,
            symbol: 'eyeglasses',
            color: const Color(0xFF4D4D4D),
            value: incognito,
            onChanged: storeReady
                ? (on) => ref.read(boolSettingProvider(SettingKeys.incognitoMode).notifier).set(on)
                : null,
          ),
          // Android's More > Downloaded only (`label_downloaded_only`), under Incognito mode.
          if (defaultTargetPlatform == TargetPlatform.android)
            SettingsSwitchRow(
              title: l10n.settingsDownloadedOnly,
              subtitle: l10n.settingsDownloadedOnlySubtitle,
              icon: CupertinoIcons.cloud,
              symbol: 'icloud.slash',
              color: CupertinoColors.systemGrey,
              value: ref.watch(boolSettingProvider(AppSettingKeys.downloadedOnly)),
              onChanged: storeReady
                  ? (on) => ref.read(boolSettingProvider(AppSettingKeys.downloadedOnly).notifier).set(on)
                  : null,
            ),
        ],
      ),
      SettingsGroup(
        footer: l10n.settingsModesFooter,
        children: [
          SettingsRow(
            title: l10n.settingsModesTitle,
            subtitle: modes.visible.map((m) => m.title).join(', '),
            icon: CupertinoIcons.square_grid_2x2_fill,
            symbol: 'square.grid.2x2.fill',
            color: CupertinoColors.systemPink,
            identifier: 'settings.modes.row',
            onTap: () => pushSettingsPage(context, l10n.settingsModesTitle, const ModesSettingsScreen()),
          ),
        ],
      ),
      SettingsGroup(
        children: [
          SettingsRow(
            title: l10n.settingsDownloadManager,
            icon: CupertinoIcons.tray_arrow_down_fill,
            symbol: 'tray.and.arrow.down.fill',
            color: CupertinoColors.systemBlue,
            trailing: _count(context, ref.watch(settingsDownloadQueueCountProvider)),
            onTap: () => open(SettingsDestination.downloadManager),
          ),
          if (modes.flags.media)
            SettingsRow(
              title: l10n.settingsVideoDownloads,
              icon: CupertinoIcons.arrow_down_circle_fill,
              symbol: 'arrow.down.circle.fill',
              color: CupertinoColors.systemPurple,
              trailing: _count(context, ref.watch(settingsVideoDownloadCountProvider)),
              onTap: () => open(SettingsDestination.videoDownloads),
            ),
          SettingsRow(
            title: l10n.settingsStatistics,
            icon: CupertinoIcons.chart_bar_fill,
            symbol: 'chart.bar.xaxis',
            color: CupertinoColors.systemPink,
            onTap: () => open(SettingsDestination.stats),
          ),
          SettingsRow(
            title: l10n.settingsSendToTv,
            subtitle: l10n.settingsSendToTvSubtitle,
            icon: CupertinoIcons.tv,
            symbol: 'tv',
            color: CupertinoColors.systemIndigo,
            onTap: () => open(SettingsDestination.sendToTv),
          ),
          // The Friends build's rows (iOS `Social.features?.settingsRows()`), in this card; nothing in the plain build.
          ...?ref.watch(socialFeaturesProvider)?.settingsRows(),
        ],
      ),
      for (final group in SettingsSection.shownGroups(discordAvailable: ref.watch(discordAvailableProvider)))
        SettingsGroup(children: [for (final section in group) _sectionRow(context, section)]),
      SettingsGroup(
        children: [
          // A Button whose label is `.foregroundStyle(.primary)` and `arrow.up.right` `.tertiary`: inside a list
          // Button both resolve against the button's tint, as About's links do (`design-reference/ios-sim`).
          SettingsLinkRow(
            title: l10n.settingsHelp,
            icon: CupertinoIcons.question,
            symbol: 'questionmark',
            color: CupertinoColors.systemBlue,
            url: AppLinks.help,
            tinted: true,
          ),
          SettingsRow(
            title: SettingsSection.about.titleIn(l10n),
            detail: 'v${info.version}',
            icon: SettingsSection.about.icon,
            symbol: SettingsSection.about.symbol,
            color: SettingsSection.about.color,
            onTap: () => openSettingsSection(context, ref, SettingsSection.about),
          ),
        ],
      ),
    ];
  }

  /// iOS `ContentUnavailableView.search(text:)`: the magnifier, No Results for “query” and the hint.
  Widget _noResults(BuildContext context, String query) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(CupertinoIcons.search, size: 44, color: palette.secondaryText),
          const SizedBox(height: Spacing.m),
          Text(
            context.l10n.settingsSearchNoResults(query),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: palette.onSurface),
          ),
          const SizedBox(height: Spacing.xs),
          Text(
            context.l10n.settingsSearchNoResultsHint,
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.secondaryText),
          ),
        ],
      ),
    );
  }

  List<Widget> _searchResults(BuildContext context) {
    final l10n = context.l10n;
    final matches = searchSettings(_text, discordAvailable: ref.watch(discordAvailableProvider), l10n: l10n);
    final pageMatches = searchSettingsPages(_text, l10n: l10n);
    return [
      SettingsGroup(
        children: [
          for (final match in matches)
            SettingsRow(
              title: match.term,
              subtitle: match.section.titleIn(l10n),
              icon: match.section.icon,
              symbol: match.section.symbol,
              color: match.section.color,
              onTap: () => openSettingsSection(context, ref, match.section),
            ),
          for (final entry in pageMatches)
            SettingsRow(
              title: entry.title,
              subtitle: entry.location,
              icon: entry.icon,
              symbol: entry.symbol,
              color: entry.color,
              onTap: () => _openPage(context, entry.page),
            ),
        ],
      ),
    ];
  }

  Widget _sectionRow(BuildContext context, SettingsSection section) => SettingsRow(
    title: section.titleIn(context.l10n),
    icon: section.icon,
    symbol: section.symbol,
    color: section.color,
    // iOS `HabitsSettingsRowLabel`: "Off", "Queue" or "<n> a day".
    detail: section == SettingsSection.habits ? ref.watch(habitsRowValueProvider) : null,
    identifier: section == SettingsSection.habits ? 'settings.habits.row' : null,
    onTap: () => openSettingsSection(context, ref, section),
  );

  /// The count after Download manager and Video downloads while something is queued: footnote, semibold,
  /// monospaced digits, secondary.
  Widget? _count(BuildContext context, int count) => count == 0
      ? null
      : Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: settingsSecondaryLabel(context),
                ),
              ),
              const SettingsChevron(),
            ],
          ),
        );

  void _openPage(BuildContext context, sections.SettingsPage page) => switch (page) {
    sections.SettingsPage.modes => pushSettingsPage(context, context.l10n.settingsModesTitle, const ModesSettingsScreen()),
    sections.SettingsPage.watching => openSettingsDestination(context, ref, SettingsDestination.watching),
    sections.SettingsPage.torrentStreaming => openSettingsDestination(context, ref, SettingsDestination.torrentStreaming),
    sections.SettingsPage.torbox => openSettingsDestination(context, ref, SettingsDestination.torbox),
  };
}

/// Opens a section's page on the Settings tab's stack.
Future<void> openSettingsSection(BuildContext context, WidgetRef ref, SettingsSection section) {
  if (section == SettingsSection.habits) return openSettingsDestination(context, ref, SettingsDestination.habits);
  if (section == SettingsSection.sync) return openSettingsDestination(context, ref, SettingsDestination.sync);
  if (section == SettingsSection.tracking) return openSettingsDestination(context, ref, SettingsDestination.tracking);
  return pushSettingsPage(
    context,
    section.titleIn(context.l10n),
    switch (section) {
      SettingsSection.general => const GeneralSettingsScreen(),
      SettingsSection.appearance => const AppearanceSettingsScreen(),
      SettingsSection.library => const LibrarySettingsScreen(),
      SettingsSection.reader => const ReaderSettingsScreen(),
      SettingsSection.downloads => const DownloadSettingsScreen(),
      SettingsSection.browse => const BrowseSettingsScreen(),
      SettingsSection.backup => const BackupSettingsScreen(),
      SettingsSection.security => const SecuritySettingsScreen(),
      SettingsSection.advanced => const AdvancedSettingsScreen(),
      SettingsSection.about => const AboutScreen(),
      SettingsSection.discord => const DiscordSettingsScreen(),
      _ => const SizedBox.shrink(),
    },
  );
}

/// The navigation bar while the search is in use: only the field (and its close button) under the status bar, the
/// large title gone; rows scroll under it behind the scroll-edge band.
class SettingsActiveSearchBar extends SliverPersistentHeaderDelegate {
  SettingsActiveSearchBar({required this.top, required this.field, required this.palette});

  final double top;
  final Widget field;
  final Object palette;

  @override
  double get minExtent => top + NavBarMetrics.height;
  @override
  double get maxExtent => minExtent;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => Stack(
    clipBehavior: Clip.none,
    fit: StackFit.expand,
    children: [
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        // Over the plain page it shows nothing; rows scrolling under it fade into it.
        child: ScrollEdgeEffect(visible: true, height: minExtent, style: ScrollEdgeStyle.hard),
      ),
      // The field's top at the status bar's bottom edge (design-reference/ios-sim/search-focused-light).
      Positioned(left: 0, right: 0, top: top, child: field),
    ],
  );

  @override
  bool shouldRebuild(SettingsActiveSearchBar old) => old.top != top || old.field != field || old.palette != palette;
}
