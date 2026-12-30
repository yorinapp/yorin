/// Search on TV (Android `TvSearchPage`, iOS `TVSearchView`): one field (the system keyboard opens on OK), scope
/// chips (Everything and the sections that are on), the recent searches and the scope's popular rows, then the
/// results split by type (In your library, Movies, TV shows, Anime). Manga on TV searches the library only.
///
/// It opens on the scope of the section it was opened from ([initialScope]), never on Everything, which stays the
/// first chip for a manual pick.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../design/tokens.dart';
import '../../design/tv/tv.dart';
import '../../l10n/l10n.dart';
import '../search/media_search_service.dart';
import '../search/search_hit.dart';
import '../search/search_logic.dart';
import '../search/search_preferences.dart';
import '../search/unified_search_model.dart';
import 'tv_items.dart';
import 'tv_models.dart';
import 'tv_rules.dart';
import 'tv_voice.dart';
import 'tv_widgets.dart';

/// The scopes the chips offer: All and the modes that are on, without Books (no TV page for them).
final tvSearchScopesProvider = Provider<List<SearchScope>>((ref) {
  final modes = ref.watch(searchModesProvider);
  return [for (final scope in SearchScope.available(modes)) if (scope != SearchScope.novels) scope];
});

class TvSearchPage extends ConsumerStatefulWidget {
  const TvSearchPage({super.key, required this.initialScope});

  final SearchScope initialScope;

  @override
  ConsumerState<TvSearchPage> createState() => _TvSearchPageState();
}

class _TvSearchPageState extends ConsumerState<TvSearchPage> {
  late SearchScope _scope = widget.initialScope;
  String _text = '';
  Timer? _debounce;
  Future<List<PopularRow>>? _popular;

  @override
  void initState() {
    super.initState();
    _loadPopular();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Set<SearchSection> _sections(SearchScope scope) =>
      scope.sections.difference({SearchSection.manga, SearchSection.books}).difference(
        SearchScope.hiddenSections(ref.read(searchModesProvider)),
      );

  /// The scope in effect: the chosen one while it is still offered.
  SearchScope get _effective {
    final offered = ref.read(tvSearchScopesProvider);
    return TvRules.validScope(_scope, offered, offered.length > 1 ? offered[1] : SearchScope.all);
  }

  void _loadPopular() {
    final wanted = _sections(_effective).intersection({SearchSection.movies, SearchSection.shows, SearchSection.anime});
    _popular = wanted.isEmpty ? Future.value(const <PopularRow>[]) : ref.read(mediaSearchServiceProvider).popular(wanted);
  }

  void _changed(String text) {
    setState(() => _text = text);
    _debounce?.cancel();
    if (text.trim().isEmpty) return _run(text, record: false);
    _debounce = Timer(searchDebounce, () => _run(text, record: false));
  }

  void _submit(String text) {
    _debounce?.cancel();
    setState(() => _text = text);
    _run(text, record: true);
  }

  void _run(String text, {required bool record}) {
    final scope = _effective;
    final query = text.trim();
    if (scope == SearchScope.manga) {
      if (record && query.isNotEmpty) unawaited(ref.read(searchPreferencesProvider.notifier).recordSearch(query));
      return;
    }
    final notifier = ref.read(unifiedSearchProvider(UnifiedSearchKey(scope)).notifier);
    query.isEmpty ? notifier.clear() : unawaited(notifier.start(query, record: record));
  }

  void _pick(SearchScope scope) {
    if (scope == _scope) return;
    setState(() => _scope = scope);
    _loadPopular();
    if (_text.trim().isNotEmpty) _run(_text, record: false);
  }

  /// The results of the scope as rows, a loading row for each section still asking.
  List<TvRowData> _results(TvItems items, SearchScope scope) {
    final query = _text.trim();
    if (scope == SearchScope.manga) {
      final hits = [
        for (final m in ref.watch(libraryProvider).value ?? const [])
          if (UnifiedSearch.libraryMatches(title: m.manga.title, query: query)) SearchHit.libraryManga(m.manga),
      ];
      return [
        if (hits.isNotEmpty)
          TvRowData(key: 'library', title: SearchSection.library.title, items: [for (final h in hits) items.hit(h)]),
      ];
    }
    final state = ref.watch(unifiedSearchProvider(UnifiedSearchKey(scope)));
    if (state.searched.isEmpty) return const [];
    final sections = _sections(scope);
    final found = {for (final row in state.rows(sections, const [])) row.section: row};
    final loading = state.loading(sections, mangaLoading: false);
    return [
      for (final section in SearchSection.values)
        if (found[section] != null)
          TvRowData(
            key: section.name,
            title: section.title,
            items: [for (final h in found[section]!.items.take(40)) items.hit(h)],
          )
        else if (loading.contains(section))
          TvRowData(key: section.name, title: section.title, items: const [], loading: true),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final items = TvItems(context, ref);
    final offered = ref.watch(tvSearchScopesProvider);
    final scope = _effective;
    final history = ref.watch(searchPreferencesProvider.select((p) => p.history));
    final searching = _text.trim().isNotEmpty;
    // Watched here, not in the builder below: `ref.watch` belongs to this widget's build.
    final results = searching ? _results(items, scope) : const <TvRowData>[];
    return FutureBuilder<List<PopularRow>>(
      future: _popular,
      builder: (context, snapshot) {
        final popular = snapshot.data ?? const <PopularRow>[];
        final rows = searching
            ? results
            : [
                for (final row in popular)
                  TvRowData(key: 'popular:${row.title}', title: row.title, items: [for (final h in row.hits) items.hit(h)]),
              ];
        return TvBrowse(
          rows: rows,
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TvSearchField(
                text: _text,
                onChanged: _changed,
                onSubmitted: _submit,
                voice: ref.watch(tvVoiceAvailableProvider).value ?? false,
                onListen: () => ref.read(tvVoiceListenProvider)(),
              ),
              if (TvRules.showsScopeChips(offered))
                TvScopeChips(scopes: offered, selected: scope, onSelect: _pick),
              if (!searching && history.isNotEmpty)
                TvRecentSearches(
                  history: history,
                  onPick: _submit,
                  onClear: () => ref.read(searchPreferencesProvider.notifier).clearHistory(),
                ),
            ],
          ),
          empty: searching ? TvEmpty(message: context.l10n.tvNoResults) : null,
        );
      },
    );
  }
}

/// The search field. The remote focuses its shell, never the text field (some TV keyboards open on any focused text
/// field, which would cover the screen whenever focus passes by); OK starts typing, Down or Back leaves it.
class TvSearchField extends StatefulWidget {
  const TvSearchField({
    super.key,
    required this.text,
    required this.onChanged,
    required this.onSubmitted,
    this.hint,
    this.voice = false,
    this.onListen,
  });

  final String text;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final String? hint;

  /// Whether the mic shows beside the field (a speech recogniser exists); [onListen] opens it. The phrase it hears
  /// goes straight to the search: no keyboard, and focus moves on to the results.
  final bool voice;
  final Future<String?> Function()? onListen;

  @override
  State<TvSearchField> createState() => _TvSearchFieldState();
}

class _TvSearchFieldState extends State<TvSearchField> {
  final _shell = FocusNode(debugLabel: 'TvSearch shell');
  final _mic = FocusNode(debugLabel: 'TvSearch mic');
  late final FocusNode _field = FocusNode(debugLabel: 'TvSearch field', onKeyEvent: _fieldKey);
  late final TextEditingController _controller = TextEditingController(text: widget.text);
  bool _editing = false;
  bool _shellFocused = false;

  @override
  void initState() {
    super.initState();
    _field.addListener(() {
      if (!_field.hasFocus && _editing && mounted) setState(() => _editing = false);
    });
  }

  @override
  void didUpdateWidget(TvSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != _controller.text) _controller.text = widget.text;
  }

  @override
  void dispose() {
    _shell.dispose();
    _mic.dispose();
    _field.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _startEditing() {
    if (_editing) return;
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _field.requestFocus();
    });
  }

  /// Back to the shell, then on in [direction] if any.
  void _stopEditing([TraversalDirection? direction]) {
    setState(() => _editing = false);
    _shell.requestFocus();
    if (direction != null) _shell.focusInDirection(direction);
  }

  Future<void> _listen() async {
    final spoken = await widget.onListen?.call();
    if (spoken == null || !mounted) return;
    widget.onChanged(spoken);
    widget.onSubmitted(spoken);
    _stopEditing(TraversalDirection.down);
  }

  KeyEventResult _fieldKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    // The text field keeps the arrows for its cursor; on a remote Down goes on to the chips and rows.
    if (key == LogicalKeyboardKey.arrowDown) {
      _stopEditing(TraversalDirection.down);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _stopEditing(TraversalDirection.up);
      return KeyEventResult.handled;
    }
    // Right goes on to the mic (the keyboard has its own cursor keys).
    if (key == LogicalKeyboardKey.arrowRight && widget.voice) {
      setState(() => _editing = false);
      _mic.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.goBack) {
      _stopEditing();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final focused = _shellFocused || _editing;
    final accent = TvAccent.of(context);
    final field = Semantics(
        textField: true,
        label: (widget.hint ?? context.l10n.tvSearchHint),
        child: Actions(
          actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _startEditing())},
          child: Focus(
            focusNode: _shell,
            canRequestFocus: !_editing,
            onFocusChange: (value) {
              setState(() => _shellFocused = value);
              if (value) {
                final box = context.findRenderObject();
                if (box is RenderBox && box.hasSize) box.showOnScreen(duration: TvMotion.scroll);
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _startEditing,
              child: AnimatedContainer(
                duration: TvMotion.focus,
                height: layout.px(88),
                padding: EdgeInsets.symmetric(horizontal: layout.px(32)),
                decoration: BoxDecoration(
                  color: focused ? TvMetrics.raised : TvMetrics.surface.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(layout.px(44)),
                  border: Border.all(color: focused ? accent : const Color(0x00000000), width: layout.px(4).clamp(2, 4)),
                ),
                child: Row(
                  spacing: layout.px(20),
                  children: [
                    Icon(CupertinoIcons.search, size: layout.px(36), color: TvMetrics.secondaryText),
                    Expanded(
                      child: _editing
                          ? CupertinoTextField(
                              controller: _controller,
                              focusNode: _field,
                              autofocus: true,
                              decoration: null,
                              padding: EdgeInsets.zero,
                              placeholder: (widget.hint ?? context.l10n.tvSearchHint),
                              placeholderStyle: TextStyle(fontSize: layout.px(34), color: TvMetrics.secondaryText),
                              style: TextStyle(fontSize: layout.px(34), color: TvMetrics.text),
                              cursorColor: accent,
                              textInputAction: TextInputAction.search,
                              onChanged: widget.onChanged,
                              onSubmitted: (value) {
                                widget.onSubmitted(value);
                                _stopEditing(TraversalDirection.down);
                              },
                            )
                          : Text(
                              widget.text.isEmpty ? (widget.hint ?? context.l10n.tvSearchHint) : widget.text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: layout.px(34),
                                color: widget.text.isEmpty ? TvMetrics.secondaryText : TvMetrics.text,
                              ),
                            ),
                    ),
                    if (widget.text.isNotEmpty)
                      Text(context.l10n.tvSearchOkToEdit, style: TextStyle(fontSize: layout.px(TvSizes.small), color: TvMetrics.secondaryText)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

    return Padding(
      padding: EdgeInsets.fromLTRB(layout.px(TvSizes.rowPad), 0, layout.px(TvMetrics.safeHorizontal), layout.px(12)),
      child: Row(
        spacing: layout.px(12),
        children: [
          Expanded(child: field),
          if (widget.voice) _TvMicButton(focusNode: _mic, onSelect: _listen),
        ],
      ),
    );
  }
}

/// A pill the remote can focus: grey, tinted when selected, white while focused.
class TvChip extends StatefulWidget {
  const TvChip({super.key, required this.label, required this.onSelect, this.selected = false, this.icon});

  final String label;
  final VoidCallback onSelect;
  final bool selected;
  final IconData? icon;

  @override
  State<TvChip> createState() => _TvChipState();
}

class _TvChipState extends State<TvChip> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final accent = TvAccent.of(context);
    final foreground = _focused ? const Color(0xFF000000) : TvMetrics.text;
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: Actions(
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onSelect())},
        child: Focus(
          onFocusChange: (value) {
            setState(() => _focused = value);
            if (value) {
              final box = context.findRenderObject();
              if (box is RenderBox && box.hasSize) box.showOnScreen(duration: TvMotion.scroll);
            }
          },
          child: GestureDetector(
            onTap: widget.onSelect,
            child: AnimatedContainer(
              duration: TvMotion.focus,
              padding: EdgeInsets.symmetric(horizontal: layout.px(28), vertical: layout.px(12)),
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: _focused
                    ? const Color(0xF2FFFFFF)
                    : widget.selected
                        ? accent.withValues(alpha: 0.35)
                        : const Color(0x26FFFFFF),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: layout.px(10),
                children: [
                  if (widget.icon != null) Icon(widget.icon, size: layout.px(26), color: foreground),
                  Text(widget.label, maxLines: 1, style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), color: foreground)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Everything first, then the sections.
class TvScopeChips extends StatelessWidget {
  const TvScopeChips({super.key, required this.scopes, required this.selected, required this.onSelect});

  final List<SearchScope> scopes;
  final SearchScope selected;
  final ValueChanged<SearchScope> onSelect;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(layout.px(TvSizes.rowPad), 0, layout.px(TvMetrics.safeHorizontal), layout.px(16)),
      child: FocusTraversalGroup(
        child: Wrap(
          spacing: layout.px(12),
          runSpacing: layout.px(12),
          children: [
            for (final scope in scopes)
              TvChip(label: scope == SearchScope.all ? context.l10n.tvSearchEverything : scope.title, selected: scope == selected, onSelect: () => onSelect(scope)),
          ],
        ),
      ),
    );
  }
}

/// The recent searches as chips: OK searches one again; the last chip clears them.
class TvRecentSearches extends StatelessWidget {
  const TvRecentSearches({super.key, required this.history, required this.onPick, required this.onClear});

  final List<String> history;
  final ValueChanged<String> onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(layout.px(TvSizes.rowPad), 0, layout.px(TvMetrics.safeHorizontal), layout.px(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: layout.px(10),
        children: [
          Text(context.l10n.tvRecentSearches, style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), color: TvMetrics.secondaryText)),
          FocusTraversalGroup(
            child: Wrap(
              spacing: layout.px(12),
              runSpacing: layout.px(12),
              children: [
                for (final text in history.take(8))
                  TvChip(label: text, icon: CupertinoIcons.clock, onSelect: () => onPick(text)),
                TvChip(label: context.l10n.tvClear, onSelect: onClear),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The mic beside the search field, as tall as the field: a round button, white while focused.
class _TvMicButton extends StatefulWidget {
  const _TvMicButton({required this.focusNode, required this.onSelect});

  final FocusNode focusNode;
  final VoidCallback onSelect;

  @override
  State<_TvMicButton> createState() => _TvMicButtonState();
}

class _TvMicButtonState extends State<_TvMicButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return Semantics(
      button: true,
      label: context.l10n.tvVoiceSearch,
      child: Actions(
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onSelect())},
        child: Focus(
          focusNode: widget.focusNode,
          onFocusChange: (value) => setState(() => _focused = value),
          child: GestureDetector(
            onTap: widget.onSelect,
            child: AnimatedContainer(
              duration: TvMotion.focus,
              width: layout.px(88),
              height: layout.px(88),
              decoration: ShapeDecoration(
                shape: const CircleBorder(),
                color: _focused ? const Color(0xF2FFFFFF) : TvMetrics.surface.withValues(alpha: 0.6),
              ),
              child: Icon(
                CupertinoIcons.mic_fill,
                size: layout.px(36),
                color: _focused ? const Color(0xFF000000) : TvMetrics.secondaryText,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
