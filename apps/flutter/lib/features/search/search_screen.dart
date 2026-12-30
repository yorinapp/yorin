import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/glass.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import 'global_search_model.dart';
import 'global_search_screen.dart';
import 'media_search_service.dart';
import 'search_logic.dart';
import 'search_preferences.dart';
import 'search_tab_view.dart';
import 'search_widgets.dart';
import 'unified_search_model.dart';
import 'unified_search_view.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/palette_extras.dart';
import '../library/library_modes.dart' show LibraryMode, modeProvider;
import '../recents/row_swipe_actions.dart';
import '../settings/widgets/settings_icon.dart' show ClockArrowCirclepathGlyph;
import 'novel_search_view.dart';
import 'search_open_signal.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

/// Opens a section's own search over the current tab (iOS `ModernMediaSearchPage`: Modern Browse's search field):
/// the Search page locked to [mode]'s kind, without capsules, already searching [query].
void openSectionSearch(BuildContext context, LibraryMode mode, String query) {
  Navigator.of(context).push(
    YorinPageRoute<void>(builder: (_) => SearchScreen(initialQuery: query, lockedMode: mode)),
  );
}

/// The Search tab (iOS `ScopedSearchView`): the mode chip, one field and the scope capsules All, Manga, Anime,
/// Movies & TV and Books. Manga searches every enabled source at once (`SearchTabView`, then the global results
/// page); Books searches the library, the book catalogues and every novel plugin (`NovelSearchView`); the other
/// scopes split the results by type (`UnifiedSearchView`).
///
/// It opens on the app's current mode; the capsule picked by hand lasts for the visit (iOS `SearchOpenSignal`). With
/// only Manga on there are no capsules (the plain manga search, iOS `SearchTabView()` without scopes).
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, this.initialQuery, this.lockedMode});

  /// A query to search at once (`/search?q=`: the suggestions; a section's search).
  final String? initialQuery;

  /// A section's own search (iOS `ScopedSearchView(section: true)`): locked to this mode's kind, no capsules, a
  /// pushed page with a back button.
  final LibraryMode? lockedMode;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  static const _barDuration = Duration(milliseconds: 220);

  /// How much lower the page sits while the field is active than right under it (iOS: 54 points of bar go, the
  /// content moves up 19).
  static const _activeContentDrop = NavBarMetrics.button + 10 - 19;

  /// Locked searches each have their own results, apart from the tab's.
  static int _lockedCount = 0;

  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  late final String _instance =
      widget.lockedMode == null ? UnifiedSearchKey.tab : 'section-${_lockedCount++}';
  late SearchScope _scope =
      widget.lockedMode != null ? searchScopeOf(widget.lockedMode!) : searchScopeOf(ref.read(modeProvider).mode);

  bool get _locked => widget.lockedMode != null;

  /// Only the manga and Books scopes are insetGrouped Lists (iOS `SearchTabView`, `NovelSearchView`) whose first
  /// section keeps its spacing under the active field; the unified scopes are a plain ScrollView whose chips move up
  /// right under it (`UnifiedSearchView.swift:40-41`).
  bool get _keepsSectionSpacing => !_unified;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
    if (!_locked) SearchOpenSignal.instance.addListener(_opened);
    _applyInitial(widget.initialQuery);
  }

  @override
  void didUpdateWidget(SearchScreen old) {
    super.didUpdateWidget(old);
    if (widget.initialQuery != old.initialQuery) _applyInitial(widget.initialQuery);
  }

  /// Opens already searching [query] (iOS `ScopedSearchView(query:)`): the field holds it and the scope searches it as
  /// its debounced start does, without adding it to the history.
  void _applyInitial(String? query) {
    final text = query?.trim() ?? '';
    if (text.isEmpty) return;
    _controller.text = text;
    _controller.selection = TextSelection.collapsed(offset: text.length);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_unified) {
        _unifiedModel.start(text, record: false);
      } else if (_scope == SearchScope.manga) {
        _submit(text);
      } else {
        setState(() {});
      }
    });
  }

  void _focusChanged() {
    if (mounted) setState(() {});
  }

  /// The Search tab was selected: a hand-picked kind lasted only for that visit.
  void _opened() {
    if (!mounted) return;
    _selectScope(searchScopeOf(ref.read(modeProvider).mode));
  }

  /// Another mode: iOS rebuilds the tab for it (`.id(mode)`), so the field empties, the scope is the mode's own, and
  /// the pages pushed over Search in the old mode go.
  void _modeChanged(LibraryMode mode) {
    _debounce?.cancel();
    _controller.clear();
    FocusManager.instance.primaryFocus?.unfocus();
    for (final scope in SearchScope.values) {
      final provider = unifiedSearchProvider(UnifiedSearchKey(scope, _instance));
      if (ref.read(provider.exists)) ref.read(provider.notifier).clear();
    }
    Navigator.maybeOf(context)?.popUntil((route) => route.isFirst);
    setState(() => _scope = searchScopeOf(mode));
  }

  @override
  void dispose() {
    SearchOpenSignal.instance.removeListener(_opened);
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _unified => _scope != SearchScope.manga && _scope != SearchScope.novels;

  UnifiedSearchKey get _key => UnifiedSearchKey(_scope, _instance);

  UnifiedSearchNotifier get _unifiedModel => ref.read(unifiedSearchProvider(_key).notifier);

  /// Typing searches once it pauses, from two characters (iOS `.task(id: scopes.query)`); Books runs its own 400 ms
  /// debounce.
  void _onChanged(String value) {
    setState(() {});
    _debounce?.cancel();
    if (!_unified) return;
    final text = value.trim();
    if (text.isEmpty) {
      _unifiedModel.clear();
      return;
    }
    if (text.length < 2 || text == ref.read(unifiedSearchProvider(_key)).searched) return;
    _debounce = Timer(searchDebounce, () {
      if (mounted) _unifiedModel.start(text, record: false);
    });
  }

  void _submit(String value) {
    _debounce?.cancel();
    final text = value.trim();
    if (text.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (_scope == SearchScope.novels) return;
    if (_unified) {
      _unifiedModel.start(text);
    } else {
      ref.read(searchPreferencesProvider.notifier).recordSearch(text);
      openGlobalSearch(context, text);
    }
  }

  void _searchAgain(String query) {
    _controller.text = query;
    _controller.selection = TextSelection.collapsed(offset: query.length);
    _submit(query);
  }

  void _selectScope(SearchScope scope) {
    if (scope == _scope || _locked) return;
    _debounce?.cancel();
    setState(() => _scope = scope);
    // The new scope searches what is in the field once it pauses, as its view starts.
    if (_unified) _onChanged(_controller.text);
  }

  String _prompt({required bool scoped}) => switch (_scope) {
        SearchScope.manga when !scoped => context.l10n.browseSearchAllSources,
        SearchScope.moviesTV => context.l10n.browseSearchMoviesAndShows,
        SearchScope.anime => context.l10n.browseSearchAnime,
        SearchScope.manga => context.l10n.browseSearchManga,
        SearchScope.all => context.l10n.browseSearchEverything,
        SearchScope.novels => context.l10n.browseSearchNovels,
      };

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final modes = ref.watch(searchModesProvider);
    final mode = ref.watch(modeProvider.select((s) => s.mode));
    if (!_locked) {
      ref.listen(modeProvider.select((s) => s.mode), (previous, next) {
        if (previous != next) _modeChanged(next);
      });
    }
    // The searches live as long as the page: nothing else may be listening when a search is started.
    ref.listen(globalSearchProvider(_key.mangaScope), (_, _) {});
    ref.listen(unifiedSearchProvider(_key), (_, _) {});
    // iOS: the Manga tab shows the plain manga search while only Manga is on (`chipEnabled`); every other mode's
    // Search is always scoped (`ScopedSearchView(mode:)`), with the capsules All and its own kind at least.
    final scoped = _locked || modes.length > 1 || mode != LibraryMode.manga;
    final available = SearchScope.available(modes.isEmpty ? [searchScopeOf(mode)] : modes);
    final history = ref.watch(searchPreferencesProvider).history;
    final suggestions = SearchHistory.suggestions(_controller.text, history);
    // iOS `searchSuggestions`: while the field is active, the matching recent searches replace the page (not in
    // Books, whose search keeps no history), even after the debounced search has run.
    final showSuggestions = _focus.hasFocus && _scope != SearchScope.novels && suggestions.isNotEmpty;
    final safeTop = MediaQuery.paddingOf(context).top;
    final active = _focus.hasFocus;
    final capsules = scoped && !_locked
        ? ScopeCapsules(
            scopes: available,
            selected: _scope,
            onSelected: _selectScope,
            // In the manga and novel searches the capsules are a row of their inset list, 16 further in.
            padding: EdgeInsets.symmetric(horizontal: _unified ? Spacing.l : Spacing.xxl),
          )
        : null;
    final field = GlassSearchField(
      controller: _controller,
      focusNode: _focus,
      placeholder: _prompt(scoped: scoped),
      onChanged: _onChanged,
      onSubmitted: _submit,
    );
    final page = AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: showSuggestions
          ? SearchSuggestions(
              key: const ValueKey('suggestions'),
              suggestions: suggestions,
              showClear: _controller.text.trim().isEmpty,
              onPick: _searchAgain,
              onRemove: ref.read(searchPreferencesProvider.notifier).removeSearch,
              onClear: ref.read(searchPreferencesProvider.notifier).clearHistory,
            )
          : switch (_scope) {
              SearchScope.manga =>
                SearchTabView(key: const ValueKey('manga'), header: capsules, onSearch: _submit),
              SearchScope.novels =>
                NovelSearchView(key: const ValueKey('novels'), header: capsules, query: _controller.text),
              _ => UnifiedSearchView(key: ValueKey(_scope), searchKey: _key, header: capsules, onSearchAgain: _searchAgain),
            },
    );
    if (_locked) {
      // `ModernMediaSearchPage`: an inline "Search" title over the scoped search, pushed in the tab.
      return CupertinoPageScaffold(
        backgroundColor: palette.background,
        navigationBar: YorinNavigationBar(middle: Text(context.l10n.browseSearchTitle)),
        child: SafeArea(
          bottom: false,
          child: Column(children: [field, Expanded(child: page)]),
        ),
      );
    }
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      child: Column(
        children: [
          SizedBox(height: safeTop),
          // The bar: the mode chip leading, the inline title "Search" (iOS `.navigationTitle("Search")`). While the
          // field is active iOS moves it up into the bar: the chip and title give way and the field sits on top.
          ClipRect(
            child: AnimatedAlign(
              duration: _barDuration,
              curve: Curves.easeOut,
              alignment: Alignment.bottomCenter,
              heightFactor: active ? 0 : 1,
              child: AnimatedOpacity(
                duration: _barDuration,
                opacity: active ? 0 : 1,
                child: IgnorePointer(
                  ignoring: active,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, 10),
                    child: SizedBox(
                      height: NavBarMetrics.button,
                      child: CustomMultiChildLayout(
                        delegate: _BarTitleLayout(),
                        children: [
                          LayoutId(id: _BarSlot.chip, child: const ModeChip()),
                          LayoutId(
                            id: _BarSlot.title,
                            child: Semantics(
                              header: true,
                              child: Text(
                                context.l10n.browseSearchTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: IosType.headline.copyWith(color: palette.onSurface),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          field,
          // With the field in the bar, iOS keeps the page lower than the field moved: the capsules rise by 19 of
          // the bar's 54 points (measured on design-reference/ios-sim/search-typed-dark).
          AnimatedContainer(
            duration: _barDuration,
            curve: Curves.easeOut,
            height: active && !showSuggestions && _keepsSectionSpacing ? _activeContentDrop : 0,
          ),
          Expanded(child: page),
        ],
      ),
    );
  }
}

enum _BarSlot { chip, title }

/// The bar's chip and inline title as UIKit lays them out: the title is centred on the bar, unless the leading
/// chip reaches it (the wide "Movies & TV" chip), then it starts 12 points after the chip
/// (design-reference/ios-sim/search-moviestv-light).
class _BarTitleLayout extends MultiChildLayoutDelegate {
  _BarTitleLayout();

  static const double _gap = 12;

  @override
  void performLayout(Size size) {
    final chip = layoutChild(_BarSlot.chip, BoxConstraints.loose(size));
    positionChild(_BarSlot.chip, Offset(0, (size.height - chip.height) / 2));
    final minLeft = chip.width > 0 ? chip.width + _gap : 0.0;
    final title = layoutChild(_BarSlot.title, BoxConstraints.loose(Size(size.width - minLeft, size.height)));
    final centred = (size.width - title.width) / 2;
    final left = centred < minLeft ? minLeft : centred;
    positionChild(_BarSlot.title, Offset(left, (size.height - title.height) / 2));
  }

  @override
  bool shouldRelayout(_BarTitleLayout oldDelegate) => false;
}

/// The search field of the bar (iOS 26 `.searchable(placement: .navigationBarDrawer(displayMode: .always))`): a
/// 44-point glass capsule with the magnifier in the text colour; while it is active a round glass close button
/// beside it ends the search.
class GlassSearchField extends StatefulWidget {
  const GlassSearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.placeholder,
    this.onChanged,
    this.onSubmitted,
    this.filled = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String placeholder;

  /// A List's `.searchable` field in the navigation bar's drawer (Settings): a flat capsule in
  /// `tertiarySystemFill` rather than glass, so it stands apart from the white cards under it.
  final bool filled;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<GlassSearchField> createState() => _GlassSearchFieldState();
}

class _GlassSearchFieldState extends State<GlassSearchField> {
  /// Keeps the field (and its focus) when the background changes under it.
  final _textKey = GlobalKey(debugLabel: 'GlassSearchField.text');

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_changed);
  }

  @override
  void didUpdateWidget(GlassSearchField old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      old.focusNode.removeListener(_changed);
      widget.focusNode.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  /// The clear button inside the field (`CupertinoSearchTextField`'s default suffix tap).
  void _clear() {
    widget.controller.clear();
    widget.onChanged?.call('');
  }

  void _close() {
    widget.controller.clear();
    widget.onChanged?.call('');
    widget.focusNode.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final active = widget.focusNode.hasFocus;
    final iconSize = MediaQuery.textScalerOf(context).scale(20);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 44,
              // A plain text field dressed like `CupertinoSearchTextField`, which cannot pass a capitalisation: iOS's
              // search bar starts a sentence (the keyboard opens in upper case).
              child: _FieldBackground(
                filled: widget.filled,
                child: CupertinoTextField(
                  key: _textKey,
                  controller: widget.controller,
                  focusNode: widget.focusNode,
                  placeholder: widget.placeholder,
                  onChanged: widget.onChanged,
                  onSubmitted: widget.onSubmitted,
                  // The live search bar shows no predictive bar on its keyboard (design-reference/ios-sim/search-focused-light).
                  // iOS also greys the Search key while the field is empty (`enablesReturnKeyAutomatically`), which
                  // Flutter's text input cannot ask for; an empty submit does nothing, as there.
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.search,
                  style: IosType.body.copyWith(color: palette.onSurface),
                  placeholderStyle: IosType.body.copyWith(color: palette.secondaryText),
                  prefix: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(13, 0, 3, 1),
                    child: Icon(CupertinoIcons.search, size: iconSize, color: palette.onSurface),
                  ),
                  suffix: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(0, 0, 10, 0),
                    child: CupertinoButton(
                      onPressed: _clear,
                      minimumSize: Size.zero,
                      padding: EdgeInsets.zero,
                      child: Icon(
                        CupertinoIcons.xmark_circle_fill,
                        size: iconSize,
                        color: palette.secondaryText.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                  suffixMode: OverlayVisibilityMode.editing,
                  padding: const EdgeInsetsDirectional.fromSTEB(2, 0, 8, 0),
                  decoration: const BoxDecoration(),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            child: active
                ? Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Semantics(
                      button: true,
                      label: context.l10n.commonCancel,
                      excludeSemantics: true,
                      child: GestureDetector(
                        onTap: _close,
                        child: SizedBox.square(
                          dimension: 44,
                          child: LiquidGlass(
                            shape: const CircleBorder(),
                            // SF Symbols' `xmark` as the bar draws it: 16.7 points across, 2-point strokes (the
                            // Cupertino glyph is smaller and thinner).
                            child: Center(
                              child: CustomPaint(
                                size: const Size.square(16.7),
                                painter: _XmarkPainter(color: palette.onSurface),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : const SizedBox(height: 44),
          ),
        ],
      ),
    );
  }
}

/// Glass, or the drawer's flat `tertiarySystemFill` capsule.
class _FieldBackground extends StatelessWidget {
  const _FieldBackground({required this.filled, required this.child});

  final bool filled;
  final Widget child;

  @override
  Widget build(BuildContext context) => filled
      ? DecoratedBox(
          decoration: ShapeDecoration(
            color: CupertinoColors.tertiarySystemFill.resolveFrom(context),
            shape: const StadiumBorder(),
          ),
          child: child,
        )
      : LiquidGlass(child: child);
}

/// SF Symbols' `xmark`: two 2-point strokes with round caps, corner to corner of [size] less the caps.
class _XmarkPainter extends CustomPainter {
  const _XmarkPainter({required this.color});
  final Color color;

  static const _stroke = 2.0;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = _stroke / 2;
    final paint = Paint()
      ..color = color
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(const Offset(inset, inset), Offset(size.width - inset, size.height - inset), paint)
      ..drawLine(Offset(size.width - inset, inset), Offset(inset, size.height - inset), paint);
  }

  @override
  bool shouldRepaint(_XmarkPainter old) => old.color != color;
}

/// Recent searches matching what is typed, in place of the page while the field is active (iOS
/// `searchHistorySuggestions`): tap to search, swipe or long-press to remove; with an empty field, "Clear search
/// history".
class SearchSuggestions extends StatelessWidget {
  const SearchSuggestions({
    super.key,
    required this.suggestions,
    required this.showClear,
    required this.onPick,
    required this.onRemove,
    required this.onClear,
  });
  final List<String> suggestions;
  final bool showClear;
  final ValueChanged<String> onPick;
  final ValueChanged<String> onRemove;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ListView(
      padding: const EdgeInsets.only(top: 20, bottom: 24).plusBottomInset(context),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        InsetSection(
          header: context.l10n.browseRecentSearches,
          separatorIndent: Spacing.l + 29 + 14,
          children: [
            for (final query in suggestions)
              RowSwipeActions(
                key: ValueKey('suggestion-$query'),
                trailing: [
                  RowSwipeAction(
                    label: context.l10n.commonRemove,
                    icon: CupertinoIcons.trash,
                    color: CupertinoColors.destructiveRed,
                    onTap: () => onRemove(query),
                  ),
                ],
                child: ColoredBox(
                  color: palette.card(dark: context.isDark),
                  child: YorinContextMenu(
                    cornerRadius: 0,
                    onTap: () => onPick(query),
                    entries: () => [
                      YorinMenuAction(
                        label: context.l10n.browseRemoveFromHistory,
                        icon: CupertinoIcons.trash,
                        destructive: true,
                        onTap: () => onRemove(query),
                      ),
                    ],
                    child: PressableRow(
                      onTap: () => onPick(query),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 29,
                            child: Center(
                              child: SizedBox.square(dimension: 20, child: ClockArrowCirclepathGlyph(color: palette.primary)),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(query, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (showClear)
              PressableRow(
                onTap: onClear,
                child: Text(context.l10n.browseClearSearchHistory, style: IosType.body.copyWith(color: CupertinoColors.destructiveRed)),
              ),
          ],
        ),
      ],
    );
  }
}
