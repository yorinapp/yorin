/// Settings › Library › Library sections: which rows sit above the categories and in what order, each with a small
/// drawing of what it shows, under a live preview of the result (iOS `LibrarySectionsView`, `LibrarySection` and
/// `LibrarySectionsStore`). The library screen reads [librarySectionsProvider] to lay out its top rows.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/social_features.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../design/widgets/palette_extras.dart';
import 'settings_keys.dart';
import 'widgets/settings_controls.dart';
import 'widgets/settings_group.dart';
import 'widgets/settings_page.dart';
import '../../l10n/l10n.dart';

/// A row above the library's categories. [league] is the Friends build's Arena card; the raw value stays
/// `league` so saved orders keep it.
enum LibrarySection {
  league('league', CupertinoIcons.person_2),
  summary('summary', CupertinoIcons.text_alignleft),
  continueReading('continueReading', CupertinoIcons.book),
  upNext('upNext', CupertinoIcons.sparkles),
  queue('queue', CupertinoIcons.text_append),
  caughtUp('caughtUp', CupertinoIcons.check_mark_circled),
  newChapters('newChapters', CupertinoIcons.bell),
  untouched('untouched', CupertinoIcons.moon_zzz),
  almostFinished('almostFinished', CupertinoIcons.flag);

  const LibrarySection(this.rawValue, this.icon);

  final String rawValue;
  final IconData icon;

  /// The section's name in [l10n]'s language.
  String titleIn(L10n l10n) => switch (this) {
    league => l10n.settingsLibrarySectionLeague,
    summary => l10n.settingsLibrarySectionSummary,
    continueReading => l10n.settingsLibrarySectionContinueReading,
    upNext => l10n.settingsLibrarySectionUpNext,
    queue => l10n.settingsLibrarySectionQueue,
    caughtUp => l10n.settingsLibrarySectionCaughtUp,
    newChapters => l10n.settingsLibrarySectionNewChapters,
    untouched => l10n.settingsLibrarySectionUntouched,
    almostFinished => l10n.settingsLibrarySectionAlmostFinished,
  };

  /// What the section shows, in [l10n]'s language.
  String explanationIn(L10n l10n) => switch (this) {
    league => l10n.settingsLibrarySectionLeagueInfo,
    summary => l10n.settingsLibrarySectionSummaryInfo,
    continueReading => l10n.settingsLibrarySectionContinueReadingInfo,
    upNext => l10n.settingsLibrarySectionUpNextInfo,
    queue => l10n.settingsLibrarySectionQueueInfo,
    caughtUp => l10n.settingsLibrarySectionCaughtUpInfo,
    newChapters => l10n.settingsLibrarySectionNewChaptersInfo,
    untouched => l10n.settingsLibrarySectionUntouchedInfo,
    almostFinished => l10n.settingsLibrarySectionAlmostFinishedInfo,
  };

  /// [titleIn] in the device's language.
  String get title => titleIn(currentL10n());

  /// [explanationIn] in the device's language.
  String get explanation => explanationIn(currentL10n());

  /// The summary, continue reading and the queue start on; up next and the shelves off, so a new library stays calm.
  bool get enabledByDefault => this == summary || this == continueReading || this == queue || this == league;

  static LibrarySection? fromRaw(String raw) {
    for (final s in values) {
      if (s.rawValue == raw) return s;
    }
    return null;
  }

  /// The sections this build offers, in their default order: the league only in the Friends build.
  static List<LibrarySection> offered({required bool social}) => [
    for (final s in values)
      if (social || s != league) s,
  ];

  /// The stored order without unknown names, with sections added since: the league at the top, others at the end.
  static List<LibrarySection> parseOrder(String stored, {required bool social}) {
    final all = offered(social: social);
    final order = <LibrarySection>[];
    for (final name in stored.split(',')) {
      final section = fromRaw(name.trim());
      if (section != null && all.contains(section) && !order.contains(section)) order.add(section);
    }
    final missing = [for (final s in all) if (!order.contains(s)) s];
    return [...missing.where((s) => s == league), ...order, ...missing.where((s) => s != league)];
  }
}

/// The sections shown and their order, plus the up-next window.
class LibrarySectionsState {
  const LibrarySectionsState({required this.order, required this.enabled, required this.upNextDays});

  final List<LibrarySection> order;
  final Set<LibrarySection> enabled;
  final int upNextDays;

  /// The enabled sections, in order.
  List<LibrarySection> get visible => [for (final s in order) if (enabled.contains(s)) s];

  bool isOn(LibrarySection s) => enabled.contains(s);

  /// "None" or "3 shown": the value next to the link to this page.
  String summaryIn(L10n l10n) => visible.isEmpty ? l10n.settingsNone : l10n.settingsLibrarySectionsShown(visible.length);

  /// [summaryIn] in the device's language.
  String get summary => summaryIn(currentL10n());
}

const libraryUpNextDayChoices = [3, 7, 14, 30];

class LibrarySectionsNotifier extends Notifier<LibrarySectionsState> {
  /// The Friends build offers the league section (`SocialFeatures`).
  bool get _social => ref.read(socialEnabledProvider);

  @override
  LibrarySectionsState build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store != null) {
      final names = {
        AppSettingKeys.librarySectionsOrder.name,
        AppSettingKeys.librarySectionsEnabled.name,
        AppSettingKeys.upNextDays.name,
      };
      final subscription = store.changes.where(names.contains).listen((_) => state = _load());
      ref.onDispose(subscription.cancel);
      return _load();
    }
    return _defaults();
  }

  LibrarySectionsState _defaults() => LibrarySectionsState(
    order: LibrarySection.offered(social: _social),
    enabled: {for (final s in LibrarySection.offered(social: _social)) if (s.enabledByDefault) s},
    upNextDays: AppSettingKeys.upNextDays.defaultValue,
  );

  LibrarySectionsState _load() {
    final store = ref.read(settingsStoreProvider).value!;
    final order = LibrarySection.parseOrder(store.get(AppSettingKeys.librarySectionsOrder), social: _social);
    final Set<LibrarySection> enabled;
    if (store.isSet(AppSettingKeys.librarySectionsEnabled)) {
      final offered = LibrarySection.offered(social: _social);
      enabled = {
        for (final name in store.get(AppSettingKeys.librarySectionsEnabled).split(','))
          if (LibrarySection.fromRaw(name.trim()) case final s? when offered.contains(s)) s,
      };
    } else {
      enabled = _defaults().enabled;
    }
    final days = store.get(AppSettingKeys.upNextDays);
    return LibrarySectionsState(order: order, enabled: enabled, upNextDays: days > 0 ? days : 14);
  }

  Future<void> setOn(LibrarySection section, bool on) async {
    final enabled = {...state.enabled};
    on ? enabled.add(section) : enabled.remove(section);
    state = LibrarySectionsState(order: state.order, enabled: enabled, upNextDays: state.upNextDays);
    await ref
        .read(settingsStoreProvider)
        .value
        ?.set(AppSettingKeys.librarySectionsEnabled, [
          for (final s in LibrarySection.offered(social: _social))
            if (enabled.contains(s)) s.rawValue,
        ].join(','));
  }

  Future<void> setOrder(List<LibrarySection> order) async {
    state = LibrarySectionsState(order: order, enabled: state.enabled, upNextDays: state.upNextDays);
    await ref
        .read(settingsStoreProvider)
        .value
        ?.set(AppSettingKeys.librarySectionsOrder, order.map((s) => s.rawValue).join(','));
  }

  Future<void> setUpNextDays(int days) async {
    state = LibrarySectionsState(order: state.order, enabled: state.enabled, upNextDays: days);
    await ref.read(settingsStoreProvider).value?.set(AppSettingKeys.upNextDays, days);
  }

  Future<void> resetToDefaults() async {
    final all = LibrarySection.offered(social: _social);
    state = LibrarySectionsState(
      order: all,
      enabled: {for (final s in all) if (s.enabledByDefault) s},
      upNextDays: 14,
    );
    final store = ref.read(settingsStoreProvider).value;
    if (store == null) return;
    await store.set(AppSettingKeys.librarySectionsOrder, all.map((s) => s.rawValue).join(','));
    await store.set(
      AppSettingKeys.librarySectionsEnabled,
      [for (final s in all) if (s.enabledByDefault) s.rawValue].join(','),
    );
    await store.set(AppSettingKeys.upNextDays, 14);
  }
}

final librarySectionsProvider = NotifierProvider<LibrarySectionsNotifier, LibrarySectionsState>(
  LibrarySectionsNotifier.new,
);

class LibrarySectionsScreen extends ConsumerWidget {
  const LibrarySectionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(librarySectionsProvider);
    final notifier = ref.read(librarySectionsProvider.notifier);
    final social = ref.watch(socialFeaturesProvider);
    // `ForEach(store.order)`: every section this build offers, the league too in the Friends build.
    final sections = [for (final s in state.order) if (social != null || s != LibrarySection.league) s];
    final card = settingsCardColor(context);
    final l10n = context.l10n;
    // The standard inline bar (`.navigationBarTitleDisplayMode(.inline)`), as every other settings page.
    return SettingsPage(
      title: l10n.settingsLibrarySections,
      children: [
        // `.listRowInsets(top: 4, leading: 0, bottom: 4, trailing: 0)` on a clear row.
        SettingsGroup(
          background: const Color(0x00000000),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: LibrarySectionsPreview(sections: state.visible),
            ),
          ],
        ),
        SettingsGroup(
          header: l10n.settingsLibrarySectionsHeader,
          footer: l10n.settingsLibrarySectionsFooter,
          hasLeading: false,
          children: [
            ReorderableList(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: sections.length,
              onReorderItem: (from, to) {
                final reordered = [...sections];
                reordered.insert(to, reordered.removeAt(from));
                notifier.setOrder([
                  ...reordered,
                  for (final s in state.order)
                    if (!reordered.contains(s)) s,
                ]);
              },
              itemBuilder: (context, index) {
                final section = sections[index];
                return _LibrarySectionRow(
                  key: ValueKey(section),
                  index: index,
                  section: section,
                  separated: index > 0,
                  color: card,
                  isOn: state.isOn(section),
                  onChanged: (on) => notifier.setOn(section, on),
                );
              },
            ),
          ],
        ),
        SettingsGroup(
          header: l10n.settingsLibrarySectionUpNext,
          footer: l10n.settingsLibraryUpNextFooter,
          hasLeading: false,
          children: [
            SettingsSegmented<int>(
              value: libraryUpNextDayChoices.contains(state.upNextDays) ? state.upNextDays : 14,
              options: [for (final d in libraryUpNextDayChoices) (d, l10n.settingsLibraryDays(d))],
              onChanged: notifier.setUpNextDays,
            ),
          ],
        ),
        SettingsGroup(
          hasLeading: false,
          children: [SettingsButtonRow(title: l10n.settingsRestoreDefaults, onTap: notifier.resetToDefaults)],
        ),
      ],
    );
  }
}

/// One section (iOS `LibrarySectionRow`): its drawing, name and explanation, the switch, and the drag handle the
/// always-on edit mode shows.
class _LibrarySectionRow extends ConsumerWidget {
  const _LibrarySectionRow({
    super.key,
    required this.index,
    required this.section,
    required this.separated,
    required this.color,
    required this.isOn,
    required this.onChanged,
  });

  final int index;
  final LibrarySection section;
  final bool separated;
  final Color color;
  final bool isOn;
  final ValueChanged<bool> onChanged;

  /// Where the hairline starts: under the title, after the drawing (a List row's separator follows its text).
  static const separatorInset = SettingsMetrics.inset + 64 + 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final secondary = settingsSecondaryLabel(context);
    final label = CupertinoColors.label.resolveFrom(context);
    final info = section == LibrarySection.league ? ref.watch(socialFeaturesProvider)?.leagueSection : null;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: color),
      child: Stack(
        children: [
          Padding(
            // The List row's insets plus `.padding(.vertical, 2)`.
            padding: const EdgeInsets.fromLTRB(SettingsMetrics.inset, 11 + 2, 0, 11 + 2),
            child: Row(
              children: [
                // `.opacity(isOn ? 1 : 0.45).saturation(isOn ? 1 : 0)`, animated with the switch (`.snappy`).
                TweenAnimationBuilder<double>(
                  tween: Tween(end: isOn ? 1 : 0),
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOut,
                  builder: (context, t, child) => Opacity(
                    opacity: 0.45 + 0.55 * t,
                    child: ColorFiltered(colorFilter: _saturation(t), child: child),
                  ),
                  child: SizedBox(
                    width: 64,
                    height: 44,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: LibrarySectionIllustration(section: section),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // `.subheadline.weight(.semibold)` and `.caption`.
                      Text(
                        info?.title ?? section.titleIn(context.l10n),
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: label, letterSpacing: -0.23),
                      ),
                      const SizedBox(height: 2),
                      Text(info?.explanation ?? section.explanationIn(context.l10n), style: TextStyle(fontSize: 12, color: secondary)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                SettingsSwitch(value: isOn, onChanged: onChanged),
                ReorderableDragStartListener(
                  index: index,
                  child: Semantics(
                    label: context.l10n.settingsReorder,
                    child: SizedBox(
                      width: 52,
                      height: 44,
                      child: Icon(
                        CupertinoIcons.line_horizontal_3,
                        size: 20,
                        color: CupertinoColors.tertiaryLabel.resolveFrom(context),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (separated)
            Positioned(
              left: separatorInset,
              right: SettingsMetrics.inset,
              top: 0,
              child: Container(height: 1 / dpr, color: CupertinoColors.separator.resolveFrom(context)),
            ),
        ],
      ),
    );
  }

  /// SwiftUI `.saturation(t)`: [t] 1 leaves the colours, 0 is grey (Rec. 709 luminance).
  static ColorFilter _saturation(double t) {
    const r = 0.2126, g = 0.7152, b = 0.0722;
    final i = 1 - t;
    return ColorFilter.matrix([
      r * i + t, g * i, b * i, 0, 0, //
      r * i, g * i + t, b * i, 0, 0, //
      r * i, g * i, b * i + t, 0, 0, //
      0, 0, 0, 1, 0, //
    ]);
  }
}

/// A miniature of the top of the library with the chosen sections, then a few covers standing in for the
/// categories (iOS `LibrarySectionsPreview`). Sections that turn on scale in from 0.9 at the top and fade in.
class LibrarySectionsPreview extends StatefulWidget {
  const LibrarySectionsPreview({super.key, required this.sections});

  final List<LibrarySection> sections;

  @override
  State<LibrarySectionsPreview> createState() => _LibrarySectionsPreviewState();
}

class _LibrarySectionsPreviewState extends State<LibrarySectionsPreview> {
  /// What was shown at the last build: only sections added after that animate in.
  late Set<LibrarySection> _shown = widget.sections.toSet();
  Set<LibrarySection> _inserted = const {};

  @override
  void didUpdateWidget(LibrarySectionsPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    _inserted = widget.sections.toSet().difference(_shown);
    _shown = widget.sections.toSet();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = YorinTheme.isDark(context);
    final card = palette.card(dark: dark);
    final sections = widget.sections;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40),
      child: Semantics(
        container: true,
        label: context.l10n.settingsLibrarySectionsPreview,
        value: sections.isEmpty
            ? context.l10n.settingsLibraryNoSections
            : sections.map((s) => s.titleIn(context.l10n)).join(', '),
        child: ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: ShapeDecoration(
              color: card,
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(22),
                side: BorderSide(color: palette.onSurface.withValues(alpha: 0.08)),
              ),
            ),
            // `.animation(.snappy(duration: 0.3), value: sections)`.
            child: AnimatedSize(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // `.font(.headline.weight(.bold))`.
                  Text(context.l10n.settingsSectionLibrary, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: palette.onSurface)),
                  for (final section in sections)
                    Padding(
                      key: ValueKey(section),
                      padding: const EdgeInsets.only(top: 10),
                      child: _Insertion(
                        animate: _inserted.contains(section),
                        child: SizedBox(
                          height: section == LibrarySection.summary ? 10 : (section == LibrarySection.league ? 30 : 58),
                          child: LibrarySectionIllustration(section: section, large: true),
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 50,
                    child: Stack(
                      children: [
                        Row(
                          children: [
                            for (var i = 0; i < 5; i++) ...[
                              if (i > 0) const SizedBox(width: 6),
                              Expanded(child: _MiniCover(seed: i + 3)),
                            ],
                          ],
                        ),
                        // The covers fade into the card at the bottom.
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: 24,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [card.withValues(alpha: 0), card],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// `.transition(.asymmetric(insertion: .scale(scale: 0.9, anchor: .top).combined(with: .opacity), …))`.
class _Insertion extends StatelessWidget {
  const _Insertion({required this.animate, required this.child});

  final bool animate;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!animate) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.scale(scale: 0.9 + 0.1 * t, alignment: Alignment.topCenter, child: child),
      ),
      child: child,
    );
  }
}

/// A drawing of what a section shows, in the theme's colours (iOS `LibrarySectionIllustration`). The league's comes
/// from the Friends build (`SocialFeatures.leagueSectionIllustration`).
class LibrarySectionIllustration extends ConsumerWidget {
  const LibrarySectionIllustration({super.key, required this.section, this.large = false});

  final LibrarySection section;
  final bool large;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    const white = Color(0xFFFFFFFF);
    return switch (section) {
      LibrarySection.league =>
        ref.watch(socialFeaturesProvider)?.leagueSectionIllustration(large: large) ?? const SizedBox.shrink(),
      LibrarySection.summary => Row(
        children: [
          Container(
            width: large ? 46 : 20,
            height: large ? 6 : 5,
            decoration: ShapeDecoration(color: palette.onSurface.withValues(alpha: 0.35), shape: const StadiumBorder()),
          ),
          const SizedBox(width: 4),
          Container(
            width: 3,
            height: 3,
            decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.25), shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Container(
            width: large ? 38 : 16,
            height: large ? 6 : 5,
            decoration: ShapeDecoration(color: palette.primary.withValues(alpha: 0.7), shape: const StadiumBorder()),
          ),
        ],
      ),
      _ => Row(
        children: [
          for (var i = 0; i < (large ? 5 : 3); i++) ...[
            if (i > 0) SizedBox(width: large ? 6 : 3),
            Expanded(
              child: Stack(
                children: [
                  _MiniCover(seed: i + _seedOffset(social: ref.watch(socialEnabledProvider))),
                  if (section == LibrarySection.continueReading)
                    // A white 0.35 capsule track with the progress over it.
                    Positioned(
                      left: 3,
                      right: 3,
                      bottom: 3,
                      height: 2.5,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(color: white.withValues(alpha: 0.35), shape: const StadiumBorder()),
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: const [0.7, 0.4, 0.85][i % 3],
                          child: const DecoratedBox(decoration: ShapeDecoration(color: white, shape: StadiumBorder())),
                        ),
                      ),
                    )
                  else if (section == LibrarySection.upNext)
                    Positioned(
                      left: 2,
                      top: 2,
                      child: Container(
                        width: large ? 9 : 7,
                        height: large ? 9 : 7,
                        decoration: BoxDecoration(
                          color: palette.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: white.withValues(alpha: 0.8)),
                        ),
                      ),
                    )
                  else
                    Positioned(
                      right: 2,
                      top: 2,
                      child: Icon(section.icon, size: large ? 8 : 6, color: white),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    };
  }

  /// iOS seeds: continue reading `index`, up next `index + 6`, the shelves `index + allCases.firstIndex` (the plain
  /// build's `allCases` has no league).
  int _seedOffset({required bool social}) => switch (section) {
    LibrarySection.continueReading => 0,
    LibrarySection.upNext => 6,
    _ => section.index - (social ? 0 : 1),
  };
}

/// A stand-in cover: a rounded rectangle in a tint of the theme colour.
class _MiniCover extends StatelessWidget {
  const _MiniCover({required this.seed});

  final int seed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final shade = const [0.55, 0.3, 0.75, 0.4, 0.65][seed % 5];
    return AspectRatio(
      aspectRatio: 0.7,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(3)),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [palette.primary.withValues(alpha: shade), palette.primary.withValues(alpha: shade * 0.55)],
          ),
        ),
      ),
    );
  }
}
