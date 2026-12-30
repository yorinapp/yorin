/// A mode with no sources (iOS `BrowseSourcesEmpty`): the puzzle piece, "No Manga sources yet", the paste card,
/// the "Copy from your other devices" card when the account has sources, and "What is a repository?".
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../library/library_modes.dart';
import '../settings/widgets/settings_icon.dart' show PuzzlePieceGlyph;
import '../sources/source_widgets.dart' show secondaryLabel;
import '../../l10n/l10n.dart';

/// What the Sources page's account row and the first-run card ask setup sync for (iOS `SourcesAccountSetup`): the
/// summary and how to open "Set up from your account". Null (the default, and while there is nothing in the
/// account) hides the card and leaves the row opening the account page; setup sync overrides it
/// (`setup_sync_sources_slot.dart`).
class SourcesAccountSetup {
  const SourcesAccountSetup({required this.subtitle, required this.count, required this.needsYou, required this.open});

  /// "14 of 17 set up · 2 need you".
  final String subtitle;

  /// What the first-run card says: "17 sources in your Yorin account".
  final int count;
  final bool needsYou;

  /// Opens the "Set up from your account" sheet.
  final Future<void> Function(BuildContext context) open;
}

final sourcesAccountSetupProvider = Provider<SourcesAccountSetup?>((ref) => null);

/// iOS `Brand.sourcesGuide`.
final sourcesGuideUrl = Uri.parse('https://yorin.app/guides');

/// How many first-run cards are on screen: Browse hides its floating Add while one shows (iOS `BrowseSourcesView`
/// adds it only `if !empty || !loadedOnce`).
class BrowseEmptyShown extends Notifier<int> {
  @override
  int build() => 0;

  void add(int delta) {
    // The card's dispose reports after the frame; the scope may be gone by then.
    if (!ref.mounted) return;
    state = (state + delta).clamp(0, 1 << 20);
  }
}

final browseEmptyShownProvider = NotifierProvider<BrowseEmptyShown, int>(BrowseEmptyShown.new);

class BrowseSourcesEmpty extends ConsumerStatefulWidget {
  const BrowseSourcesEmpty({super.key, required this.mode, required this.onAdd});
  final LibraryMode mode;

  /// Opens the add sheet with a link (empty to type one).
  final void Function(String link) onAdd;

  static bool looksLikeLink(String text) {
    final trimmed = text.trim().toLowerCase();
    return !trimmed.contains(' ') &&
        (trimmed.contains('://') || trimmed.startsWith('stremio:') || trimmed.startsWith('cloudstreamrepo:'));
  }

  @override
  ConsumerState<BrowseSourcesEmpty> createState() => _BrowseSourcesEmptyState();
}

class _BrowseSourcesEmptyState extends ConsumerState<BrowseSourcesEmpty> {
  late final BrowseEmptyShown _shown = ref.read(browseEmptyShownProvider.notifier);

  LibraryMode get mode => widget.mode;
  void Function(String link) get onAdd => widget.onAdd;

  @override
  void initState() {
    super.initState();
    final shown = _shown;
    Future.microtask(() => shown.add(1));
  }

  @override
  void dispose() {
    final shown = _shown;
    Future.microtask(() => shown.add(-1));
    super.dispose();
  }

  String get _cardTitle => switch (mode) {
        LibraryMode.manga => context.l10n.browseEmptyAddRepoOrServer,
        LibraryMode.novels => context.l10n.browseEmptyAddPluginRepo,
        _ => context.l10n.browseEmptyAddRepoOrAddOn,
      };

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
    onAdd(BrowseSourcesEmpty.looksLikeLink(text) ? text : '');
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    final card = palette.card(dark: context.isDark);
    final secondary = secondaryLabel(context);
    final setup = ref.watch(sourcesAccountSetupProvider);
    final cardShape = RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(16));
    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 76),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 28),
            child: Column(
              children: [
                // SF `puzzlepiece.extension` (no CupertinoIcons glyph: drawn).
                SizedBox.square(dimension: 44, child: PuzzlePieceGlyph(color: accent, outline: true)),
                const SizedBox(height: 8),
                Text(context.l10n.browseEmptyTitle(mode.title), textAlign: TextAlign.center, style: IosType.title3.semibold.copyWith(fontWeight: FontWeight.w700, color: palette.onSurface)),
                const SizedBox(height: 8),
                Text(
                  context.l10n.browseEmptyMessage,
                  textAlign: TextAlign.center,
                  style: IosType.subheadline.copyWith(color: secondary),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: ShapeDecoration(color: card, shape: cardShape),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_cardTitle, style: IosType.subheadline.bold.copyWith(color: palette.onSurface)),
                      const SizedBox(height: 2),
                      Text(
                        context.l10n.browseEmptyCardMessage(mode.title),
                        style: IosType.caption.copyWith(color: secondary),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              button: true,
                              label: context.l10n.browseTypeOrPasteLink,
                              excludeSemantics: true,
                              child: GestureDetector(
                                onTap: () => onAdd(''),
                                child: Container(
                                  height: 44,
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  decoration: BoxDecoration(
                                    color: palette.onSurface.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(CupertinoIcons.link, size: 17, color: secondary),
                                      const SizedBox(width: 8),
                                      Text('https://…', style: IosType.body.copyWith(color: secondary)),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: _paste,
                            child: Container(
                              height: 44,
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              alignment: Alignment.center,
                              decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder()),
                              child: Text(context.l10n.browsePaste, style: IosType.subheadline.bold.copyWith(color: palette.onPrimary)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (setup != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: ShapeDecoration(color: card, shape: cardShape),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(color: palette.primary.withValues(alpha: 0.16), shape: BoxShape.circle),
                          child: Icon(CupertinoIcons.arrow_2_circlepath, size: 17, color: accent),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(context.l10n.browseCopyFromOtherDevices, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                              const SizedBox(height: 1),
                              Text(context.l10n.browseAccountSourcesCount(setup.count), style: IosType.caption.copyWith(color: secondary)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () => setup.open(context),
                          child: Container(
                            height: 34,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            alignment: Alignment.center,
                            decoration: ShapeDecoration(color: palette.primary.withValues(alpha: 0.16), shape: const StadiumBorder()),
                            child: Text(context.l10n.browseCopy, style: IosType.subheadline.bold.copyWith(color: accent)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          CupertinoButton(
            minimumSize: const Size(44, 44),
            onPressed: () => launchUrl(sourcesGuideUrl, mode: LaunchMode.externalApplication),
            child: Text(context.l10n.browseWhatIsRepository, style: IosType.subheadline.semibold.copyWith(color: accent)),
          ),
        ],
      ),
    );
  }
}
