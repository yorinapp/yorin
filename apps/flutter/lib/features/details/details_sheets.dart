/// The sheets of the details page: sort and filter chapters (with the scanlator filter), the category picker, the
/// edit-info sheet and the chapter menu. Pickers are bottom sheets in the page's palette, as the iOS ones.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'dart:typed_data';
import 'dart:ui' show instantiateImageCodec;

import '../../data/db/custom_info.dart';
import '../../data/db/records.dart';
import '../../design/haptics.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/glass.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../domain/manga.dart';
import '../../l10n/l10n.dart';
import 'details_model.dart';
import 'share_card.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/sheet_insets.dart';
import '../../design/widgets/sheet_swipe_dismiss.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/cover_image.dart';
import 'manga_header.dart' show statusIcon, statusTitle;
import '../../design/widgets/yorin_alert.dart';

/// A sheet as iOS 26 presents one: at the medium detent ([height] under 0.9) it floats 6 points in from the screen's
/// edges with the screen's rounded corners; taller it is a page sheet with 38-point top corners. The grouped page
/// colour, a grabber-free top with the inline title.
Future<T?> _sheet<T>(BuildContext context, WidgetBuilder builder, {double height = 0.72, bool form = false}) =>
    showCupertinoModalPopup<T>(
      context: context,
      // iOS dims the page under a sheet more in dark mode, where the title and metadata turn grey.
      barrierColor: context.isDark ? const Color(0x7A000000) : const Color(0x33000000),
      builder: (sheet) {
        final palette = sheet.palette;
        final dark = sheet.isDark;
        final floating = height < 0.9;
        final shape = RoundedSuperellipseBorder(
          borderRadius: floating
              ? BorderRadius.circular(SheetInsets.radius)
              : const BorderRadius.vertical(top: Radius.circular(SheetInsets.radius)),
        );
        final content = DefaultTextStyle(
          style: CupertinoTheme.of(sheet).textTheme.textStyle.merge(IosType.body.copyWith(color: palette.onSurface)),
          child: SafeArea(top: false, bottom: !form, child: builder(sheet)),
        );
        final sheetHeight = MediaQuery.sizeOf(sheet).height * height;
        // A `Form` at a medium detent is iOS 26 glass: the page (the Start reading capsule, the tab bar) blurs
        // through a light grey wash, and its rows sit on darker translucent groups.
        final Widget body = form && floating
            ? SizedBox(
                height: sheetHeight,
                child: LiquidGlass(
                  shape: shape,
                  blurSigma: GlassTokens.menuBlurSigma,
                  fill: dark ? const Color(0xC72C2C2E) : const Color(0xC7EDEDED),
                  child: content,
                ),
              )
            : Container(
                height: sheetHeight,
                clipBehavior: Clip.antiAlias,
                decoration: ShapeDecoration(
                  // A `Form` in a page sheet: a little greyer than the page, its rows on darker rounded groups.
                  color: form ? Color.lerp(palette.background, palette.onSurface, 0.06) : palette.background,
                  shape: shape,
                  shadows: [BoxShadow(color: const Color(0xFF000000).withValues(alpha: 0.12), blurRadius: 30)],
                ),
                child: content,
              );
        return SheetSwipeToDismiss(child: floating ? Padding(padding: const EdgeInsets.fromLTRB(6, 0, 6, 6), child: body) : body);
      },
    );

/// The sheet's inline navigation bar: the title centred, the actions on glass as iOS 26 toolbars draw them
/// ([SheetToolbar], shared with every sheet that draws its own bar).
class _SheetBar extends StatelessWidget {
  const _SheetBar({required this.title, this.leading, this.trailing});
  final String title;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => SheetToolbar(title: title, leading: leading, trailing: trailing);
}

/// A sheet toolbar button: a glass capsule, the confirming one (`.confirmationAction`) filled with the accent.
class _TextButton extends StatelessWidget {
  const _TextButton(this.label, this.onPressed, {this.bold = false});
  final String label;
  final VoidCallback? onPressed;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onPressed,
      child: SizedBox(
        height: 44,
        child: LiquidGlass(
          fill: bold ? palette.primary : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              widthFactor: 1,
              child: Text(label,
                  style: (bold ? IosType.body.semibold : IosType.body)
                      .copyWith(color: bold ? palette.onPrimary : palette.onSurface)),
            ),
          ),
        ),
      ),
    );
  }
}

// Share as image ------------------------------------------------------------------------------------------------------

/// "Share as image" (iOS `ShareCardSheet`): a page sheet titled "Share as image" with Done.
Future<void> showShareCardSheet(
  BuildContext context, {
  required SourceManga manga,
  required int? mangaId,
  required List<ChapterRecord> chapters,
  required String sourceName,
  required String? language,
  required Uri? url,
  required String? coverUrl,
  required Map<String, String> headers,
}) =>
    _sheet<void>(
      context,
      (sheet) => ShareCardSheetBody(
        manga: manga,
        mangaId: mangaId,
        chapters: chapters,
        sourceName: sourceName,
        language: language,
        url: url,
        coverUrl: coverUrl,
        headers: headers,
        bar: _SheetBar(title: sheet.l10n.detailsShareAsImage, leading: _TextButton(sheet.l10n.commonDone, () => Navigator.pop(sheet))),
      ),
      height: 0.94,
    );

// Sort and filter ---------------------------------------------------------------------------------------------------

String _triTitle(L10n l10n, TriFilter value, String only, String exclude) => switch (value) {
      TriFilter.all => l10n.detailsFilterAll,
      TriFilter.only => only,
      TriFilter.exclude => exclude,
    };

String _sortingTitle(L10n l10n, ChapterSorting sorting) => switch (sorting) {
      ChapterSorting.source => l10n.detailsSortBySource,
      ChapterSorting.number => l10n.detailsSortByNumber,
      ChapterSorting.uploadDate => l10n.detailsSortByUploadDate,
    };

/// Sort, filter and display of the chapter list (iOS `ChapterOptionsSheet`), plus the scanlator filter. Changes are
/// stored at once; the sheet reads the live state from [read].
Future<void> showChapterOptions(
  BuildContext context, {
  required DetailsState Function() read,
  required void Function(ChapterFlags) setFlags,
  required void Function(Set<String>) setExcluded,
  required bool downloadsAvailable,
  Future<void> Function({required bool applyToLibrary})? setAsDefault,
  VoidCallback? resetToDefault,
}) =>
    _sheet<void>(
      context,
      (sheet) => _ChapterOptions(
        read: read,
        setFlags: setFlags,
        setExcluded: setExcluded,
        downloadsAvailable: downloadsAvailable,
        setAsDefault: setAsDefault,
        resetToDefault: resetToDefault,
      ),
      // `.presentationDetents([.medium])`: on a 874-point iPhone the sheet's top sits at 415 points.
      height: 0.518,
      form: true,
    );

class _ChapterOptions extends StatefulWidget {
  const _ChapterOptions({
    required this.read,
    required this.setFlags,
    required this.setExcluded,
    required this.downloadsAvailable,
    this.setAsDefault,
    this.resetToDefault,
  });
  final DetailsState Function() read;

  /// Android's "Set as default" and "Reset" (Mihon's overflow menu of the chapter settings); null elsewhere.
  final Future<void> Function({required bool applyToLibrary})? setAsDefault;
  final VoidCallback? resetToDefault;
  final void Function(ChapterFlags) setFlags;
  final void Function(Set<String>) setExcluded;
  final bool downloadsAvailable;

  @override
  State<_ChapterOptions> createState() => _ChapterOptionsState();
}

class _ChapterOptionsState extends State<_ChapterOptions> {
  late ChapterFlags _flags = widget.read().flags;
  late Set<String> _excluded = widget.read().excludedScanlators;

  void _apply(ChapterFlags flags) {
    setState(() => _flags = flags);
    widget.setFlags(flags);
  }

  /// Mihon `SetAsDefaultDialog`: the confirmation with "Also apply to all entries in my library".
  Future<void> _confirmDefault() async {
    var everywhere = false;
    final l10n = context.l10n;
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDialog) => YorinAlertDialog(
          title: Text(l10n.detailsChapterSettingsTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.detailsSetAsDefaultConfirm),
              const SizedBox(height: 12),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setDialog(() => everywhere = !everywhere),
                child: Row(
                  children: [
                    Icon(everywhere ? CupertinoIcons.checkmark_square_fill : CupertinoIcons.square, size: 22, color: dialog.palette.primary),
                    const SizedBox(width: 10),
                    Expanded(child: Text(l10n.detailsSetAsDefaultApplyAll)),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            CupertinoDialogAction(onPressed: () => Navigator.pop(dialog, false), child: Text(l10n.commonCancel)),
            CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(dialog, true), child: Text(l10n.commonOk)),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    await widget.setAsDefault!(applyToLibrary: everywhere);
    if (!mounted) return;
    await showCupertinoDialog<void>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(l10n.detailsChapterSettingsTitle),
        content: Text(l10n.detailsDefaultSettingsUpdated),
        actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(l10n.commonOk))],
      ),
    );
  }

  void _toggle(String scanlator, bool shown) {
    Haptics.play(HapticEvent.toggle);
    final next = {..._excluded};
    shown ? next.remove(scanlator) : next.add(scanlator);
    setState(() => _excluded = next);
    widget.setExcluded(next);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = widget.read();
    // iOS `ScanlatorFilterSection(scanlators: model.scanlators)`: only the series' scanlators.
    final scanlators = state.scanlators;
    final hidden = _excluded.where(scanlators.contains).length;
    Widget check(String label, bool on, VoidCallback onTap) => _FormRow(
          onTap: onTap,
          child: Row(children: [
            Expanded(child: Text(label, style: IosType.body.copyWith(color: palette.onSurface))),
            if (on) Icon(CupertinoIcons.checkmark, size: 20, weight: 600, color: palette.primary),
          ]),
        );
    final l10n = context.l10n;
    return Column(
      children: [
        _SheetBar(title: l10n.readerShortcutChapters),
        Expanded(
          child: ListView(
            // The `Form` starts 5 points further below the inline title than the bar's own height leaves.
            padding: const EdgeInsets.only(top: 5, bottom: 24).plusBottomInset(context),
            children: [
              _FormSection(header: l10n.detailsSortByHeader, children: [
                for (final s in ChapterSorting.values)
                  check(_sortingTitle(l10n, s), _flags.sorting == s, () => _apply(_flags.withSorting(s))),
                _FormToggleRow(label: l10n.detailsSortNewestFirst, value: _flags.sortDescending, onChanged: (d) => _apply(_flags.withSortDescending(d))),
              ]),
              _FormSection(header: l10n.readerFilterHeader, children: [
                _FormPickerRow<TriFilter>(
                  label: l10n.detailsStatsUnread,
                  value: _flags.unreadFilter,
                  options: TriFilter.values,
                  titleOf: (f) => _triTitle(l10n, f, l10n.detailsFilterUnread, l10n.detailsFilterRead),
                  onChanged: (f) => _apply(_flags.withUnreadFilter(f)),
                ),
                _FormPickerRow<TriFilter>(
                  label: l10n.detailsFilterBookmarked,
                  value: _flags.bookmarkedFilter,
                  options: TriFilter.values,
                  titleOf: (f) => _triTitle(l10n, f, l10n.detailsFilterBookmarked, l10n.detailsFilterNotBookmarked),
                  onChanged: (f) => _apply(_flags.withBookmarkedFilter(f)),
                ),
              ]),
              if (scanlators.isNotEmpty)
                _FormSection(
                  header: l10n.detailsScanlatorsHeader,
                  footer: _excluded.isNotEmpty
                      ? Row(children: [
                          Expanded(
                            child: Text(l10n.detailsScanlatorsHidden(hidden),
                                style: IosType.footnote.copyWith(color: palette.secondaryText)),
                          ),
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(44, 24),
                            onPressed: () {
                              setState(() => _excluded = {});
                              widget.setExcluded({});
                            },
                            child: Text(l10n.detailsScanlatorsShowAll, style: IosType.footnote.semibold.copyWith(color: palette.primary)),
                          ),
                        ])
                      : null,
                  children: [
                    for (final name in scanlators)
                      _FormRow(
                        onTap: () => _toggle(name, _excluded.contains(name)),
                        child: Row(children: [
                          Icon(
                            _excluded.contains(name) ? CupertinoIcons.square : CupertinoIcons.checkmark_square_fill,
                            size: 22,
                            color: _excluded.contains(name) ? palette.secondaryText : palette.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                          ),
                        ]),
                      ),
                  ],
                ),
              _FormSection(header: l10n.readerDisplayHeader, children: [
                _FormPickerRow<bool>(
                  label: l10n.detailsDisplayShow,
                  value: _flags.displayNumber,
                  options: const [false, true],
                  titleOf: (n) => n ? l10n.detailsDisplayChapterNumber : l10n.detailsDisplaySourceTitle,
                  onChanged: (n) => _apply(_flags.withDisplayNumber(n)),
                ),
              ]),
              if (widget.setAsDefault != null || widget.resetToDefault != null)
                _FormSection(children: [
                  if (widget.setAsDefault != null)
                    check(l10n.detailsSetAsDefault, false, _confirmDefault),
                  if (widget.resetToDefault != null)
                    check(l10n.detailsResetToDefault, false, () {
                      widget.resetToDefault!();
                      setState(() => _flags = widget.read().flags);
                    }),
                ]),
            ],
          ),
        ),
      ],
    );
  }
}

// Form pieces (a SwiftUI `Form` in an iOS 26 sheet) ---------------------------------------------------------------

/// A `Form` section as iOS 26 draws it in a sheet: a title-case header in the secondary colour (17 points,
/// semibold) over a rounded group of 50-point rows, hairline separators inset on both sides, an optional footer.
class _FormSection extends StatelessWidget {
  const _FormSection({this.header, this.footer, required this.children});
  final String? header;
  final Widget? footer;
  final List<Widget> children;

  static const radius = 26.0;
  static const inset = 18.0;
  static const rowPadding = 16.0;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final group = palette.onSurface.withValues(alpha: context.isDark ? 0.1 : 0.07);
    return Padding(
      padding: const EdgeInsets.fromLTRB(inset, 0, inset, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(rowPadding, 2, rowPadding, 10),
              child: Semantics(
                header: true,
                child: Text(header!, style: IosType.headline.copyWith(color: palette.secondaryText)),
              ),
            ),
          ClipRSuperellipse(
            borderRadius: BorderRadius.circular(radius),
            child: ColoredBox(
              color: group,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: rowPadding),
                        child: Container(height: 0.5, color: palette.separator),
                      ),
                    children[i],
                  ],
                ],
              ),
            ),
          ),
          if (footer != null) Padding(padding: const EdgeInsets.fromLTRB(rowPadding, 8, rowPadding, 0), child: footer),
        ],
      ),
    );
  }
}

/// A row of a [_FormSection]: 50 points tall at least, 16 in from the group's edges, highlighted while pressed.
class _FormRow extends StatelessWidget {
  const _FormRow({required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => PressableRow(
        onTap: onTap,
        minHeight: 50,
        padding: const EdgeInsets.symmetric(horizontal: _FormSection.rowPadding, vertical: 8),
        child: child,
      );
}

class _FormToggleRow extends StatelessWidget {
  const _FormToggleRow({required this.label, required this.value, required this.onChanged});
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return MergeSemantics(
      child: _FormRow(
        child: Row(children: [
          Expanded(child: Text(label, style: IosType.body.copyWith(color: palette.onSurface))),
          CupertinoSwitch(value: value, onChanged: onChanged, activeTrackColor: palette.primary),
        ]),
      ),
    );
  }
}

/// A menu `Picker` row: the label, then at the trailing edge the current value with the accent's up-down chevrons;
/// a tap opens the choices as a menu from the value.
class _FormPickerRow<T> extends StatelessWidget {
  const _FormPickerRow({
    required this.label,
    required this.value,
    required this.options,
    required this.titleOf,
    required this.onChanged,
  });
  final String label;
  final T value;
  final List<T> options;
  final String Function(T) titleOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    BuildContext? anchor;
    return _FormRow(
      onTap: () async {
        final from = anchor != null && anchor!.mounted ? anchor! : context;
        final pick = await showYorinPicker<T>(from, options: options, titleOf: titleOf, current: value, alignEnd: true);
        if (pick != null && pick != value) onChanged(pick);
      },
      child: Row(children: [
        Text(label, style: IosType.body.copyWith(color: palette.onSurface)),
        const SizedBox(width: 12),
        Expanded(
          child: Builder(builder: (context) {
            anchor = context;
            return Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(
                child: Text(titleOf(value),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: IosType.body.copyWith(color: palette.onSurface)),
              ),
              const SizedBox(width: 5),
              Icon(CupertinoIcons.chevron_up_chevron_down, size: 15, weight: 600, color: palette.primary),
            ],
          );
          }),
        ),
      ]),
    );
  }
}

// Categories --------------------------------------------------------------------------------------------------------

/// The category picker (iOS `CategoryPicker`): the library's categories with check marks and "New category". Returns
/// the chosen ids, or null when dismissed.
Future<Set<int>?> showCategoryPicker(
  BuildContext context, {
  required List<CategoryRecord> categories,
  required Set<int> chosen,
  required CategoryRecord Function(String name) create,
  String? confirm,
}) =>
    _sheet<Set<int>>(
      context,
      (sheet) => _CategoryPicker(categories: categories, chosen: chosen, create: create, confirm: confirm),
      height: 0.5,
    );

/// iOS `CategoryPicker.existing`: the category named [name], ignoring case and surrounding spaces.
CategoryRecord? existingCategory(String name, List<CategoryRecord> categories) {
  final trimmed = name.trim().toLowerCase();
  for (final c in categories) {
    if (c.name.toLowerCase() == trimmed) return c;
  }
  return null;
}

class _CategoryPicker extends StatefulWidget {
  const _CategoryPicker({required this.categories, required this.chosen, required this.create, required this.confirm});
  final List<CategoryRecord> categories;
  final Set<int> chosen;
  final CategoryRecord Function(String) create;
  final String? confirm;

  @override
  State<_CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<_CategoryPicker> {
  late final List<CategoryRecord> _categories = [...widget.categories];
  late final Set<int> _chosen = {...widget.chosen};

  Future<void> _new() async {
    final controller = TextEditingController();
    final name = await showCupertinoDialog<String>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(dialog.l10n.detailsNewCategory),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: CupertinoTextField(controller: controller, placeholder: dialog.l10n.detailsCategoryName, autofocus: true),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(dialog.l10n.commonCancel)),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(dialog, controller.text.trim()),
            child: Text(dialog.l10n.detailsCreate),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    // A name already in use (ignoring case, as J2K) checks that category instead (iOS `CategoryPicker.create`).
    if (existingCategory(name, _categories) case final existing?) {
      setState(() => _chosen.add(existing.id!));
      return;
    }
    final made = widget.create(name);
    setState(() {
      _categories.add(made);
      _chosen.add(made.id!);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      children: [
        _SheetBar(
          title: context.l10n.detailsCategoriesTitle,
          leading: _TextButton(context.l10n.commonCancel, () => Navigator.pop(context)),
          trailing: _TextButton(widget.confirm ?? context.l10n.commonDone, () => Navigator.pop(context, _chosen), bold: true),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(top: 8, bottom: 24).plusBottomInset(context),
            children: [
              GroupedSection(children: [
                for (final category in _categories.where((c) => c.id != CategoryRecord.defaultId))
                  PressableRow(
                    onTap: () => setState(() => _chosen.contains(category.id) ? _chosen.remove(category.id) : _chosen.add(category.id!)),
                    child: Row(
                      children: [
                        Expanded(child: Text(category.name, style: IosType.body.copyWith(color: palette.onSurface))),
                        if (_chosen.contains(category.id)) Icon(CupertinoIcons.checkmark, size: 18, color: palette.primary),
                      ],
                    ),
                  ),
                PressableRow(
                  onTap: _new,
                  child: Row(
                    children: [
                      Icon(CupertinoIcons.plus, size: 20, color: palette.primary),
                      const SizedBox(width: 10),
                      Text(context.l10n.detailsNewCategory, style: IosType.body.copyWith(color: palette.primary)),
                    ],
                  ),
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }
}

// Edit info ---------------------------------------------------------------------------------------------------------

/// The Edit sheet (iOS `EditMangaSheet`): the cover with Photos, Files and Reset cover; Title, Author, Artist (the
/// source's values as placeholders) and Status; the description; the genres as removable chips with an Add genre
/// field; and "Reset to source info" while anything differs from the source. Fields equal to the source's are not
/// stored as edits.
Future<void> showEditInfo(
  BuildContext context, {
  required MangaRecord manga,
  required MangaRecord source,
  required bool canPickCover,
  required bool hasCustomCover,
  required bool canChangeCover,
  required Future<List<int>?> Function({bool fromFiles}) pickCover,
  required Future<void> Function(MangaInfoEdit edit, CoverChange cover) onSave,
  String? coverUrl,
  String? sourceCoverUrl,
  Map<String, String> headers = const {},
  bool local = false,
}) =>
    _sheet<void>(
      context,
      (sheet) => _EditInfo(
        manga: manga,
        source: source,
        canPickCover: canPickCover && canChangeCover,
        hasCustomCover: hasCustomCover,
        pickCover: pickCover,
        onSave: onSave,
        coverUrl: coverUrl,
        sourceCoverUrl: sourceCoverUrl,
        headers: headers,
        local: local,
      ),
      height: 0.88,
    );

/// J2K's genre capitalisation (iOS `addTag`): each comma-separated genre trimmed, its first letter upper-cased, and
/// ones already there (any case) skipped.
List<String> addGenres(List<String> tags, String typed) {
  final next = [...tags];
  for (final part in typed.split(',')) {
    final t = part.trim();
    if (t.isEmpty) continue;
    final tag = t.substring(0, 1).toUpperCase() + t.substring(1);
    if (!next.any((e) => e.toLowerCase() == tag.toLowerCase())) next.add(tag);
  }
  return next;
}

class _EditInfo extends StatefulWidget {
  const _EditInfo({
    required this.manga,
    required this.source,
    required this.canPickCover,
    required this.hasCustomCover,
    required this.pickCover,
    required this.onSave,
    this.coverUrl,
    this.sourceCoverUrl,
    this.headers = const {},
    this.local = false,
  });
  final MangaRecord manga;
  final MangaRecord source;
  final bool canPickCover;
  final bool hasCustomCover;
  final Future<List<int>?> Function({bool fromFiles}) pickCover;
  final Future<void> Function(MangaInfoEdit, CoverChange) onSave;
  final String? coverUrl;
  final String? sourceCoverUrl;
  final Map<String, String> headers;
  final bool local;

  @override
  State<_EditInfo> createState() => _EditInfoState();
}

class _EditInfoState extends State<_EditInfo> {
  late final _title = TextEditingController(text: widget.manga.title);
  late final _author = TextEditingController(text: widget.manga.author ?? '');
  late final _artist = TextEditingController(text: widget.manga.artist ?? '');
  late final _description = TextEditingController(text: widget.manga.description ?? '');
  late final _newTag = TextEditingController();
  final _tagFocus = FocusNode();
  late List<String> _tags = [...widget.manga.genres];
  late MangaStatus _status = MangaStatus.fromCode(widget.manga.status);
  CoverChange _cover = const KeepCover();

  @override
  void initState() {
    super.initState();
    for (final c in [_title, _author, _artist, _description, _newTag]) {
      c.addListener(_changed);
    }
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    for (final c in [_title, _author, _artist, _description, _newTag]) {
      c.dispose();
    }
    _tagFocus.dispose();
    super.dispose();
  }

  MangaInfoEdit get _edit => MangaInfoEdit(
        title: _title.text,
        author: _author.text,
        artist: _artist.text,
        description: _description.text,
        genres: _tags,
        status: _status,
      );

  bool get _differsFromSource => !_edit.changesFrom(widget.source).isEmpty;

  /// Whether the preview shows a cover of the user's, which "Reset cover" undoes.
  bool get _showsCustomCover => switch (_cover) {
        SetCover() => true,
        ResetCover() => false,
        _ => widget.hasCustomCover,
      };

  void _addTag() {
    if (_newTag.text.trim().isEmpty) return;
    setState(() {
      _tags = addGenres(_tags, _newTag.text);
      _newTag.clear();
    });
  }

  void _reset() {
    final s = widget.source;
    setState(() {
      _title.text = s.title;
      _author.text = s.author ?? '';
      _artist.text = s.artist ?? '';
      _description.text = s.description ?? '';
      _tags = [...s.genres];
      _status = MangaStatus.fromCode(s.status);
      _newTag.clear();
    });
  }

  Future<void> _pick({required bool fromFiles}) async {
    List<int>? bytes;
    try {
      bytes = await widget.pickCover(fromFiles: fromFiles);
    } on Object catch (e) {
      if (mounted) await _imageError('$e');
      return;
    }
    if (bytes == null || !mounted) return;
    // iOS `use`: only a picture the system can decode is kept.
    try {
      final codec = await instantiateImageCodec(Uint8List.fromList(bytes));
      codec.dispose();
    } on Object {
      if (mounted) await _imageError(context.l10n.detailsImageUnreadable);
      return;
    }
    if (mounted) setState(() => _cover = SetCover(bytes!));
  }

  Future<void> _imageError(String message) => showCupertinoDialog<void>(
        context: context,
        builder: (c) => YorinAlertDialog(
          title: Text(c.l10n.detailsImageErrorTitle),
          content: Text(message),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(c), child: Text(c.l10n.commonOk))],
        ),
      );

  Future<void> _save() async {
    _addTag();
    final navigator = Navigator.of(context);
    await widget.onSave(_edit, _cover);
    navigator.pop();
  }

  Widget _field(String label, TextEditingController controller, {required String placeholder}) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: IosType.caption.copyWith(color: palette.secondaryText)),
          const SizedBox(height: 2),
          CupertinoTextField.borderless(
            controller: controller,
            padding: EdgeInsets.zero,
            placeholder: placeholder,
            textCapitalization: TextCapitalization.words,
            style: IosType.body.copyWith(color: palette.onSurface),
          ),
        ],
      ),
    );
  }

  Widget _coverPreview() {
    final cover = _cover;
    final Widget image = switch (cover) {
      SetCover(:final bytes) => ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: AspectRatio(aspectRatio: 2 / 3, child: Image.memory(Uint8List.fromList(bytes), fit: BoxFit.cover)),
        ),
      ResetCover() => CoverImage(url: widget.sourceCoverUrl, headers: widget.headers, radius: 8),
      _ => CoverImage(url: widget.coverUrl ?? widget.sourceCoverUrl, headers: widget.headers, radius: 8),
    };
    return DecoratedBox(
      decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 3))]),
      child: image,
    );
  }

  Widget _coverRow() {
    final palette = context.palette;
    Widget action(String label, IconData icon, VoidCallback onTap, {bool destructive = false}) {
      final color = destructive ? const Color(0xFFFF3B30) : palette.primary;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Text(label, style: IosType.subheadline.copyWith(color: color)),
          ]),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        SizedBox(width: 92, child: _coverPreview()),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(context.l10n.detailsEditCover, style: IosType.headline.copyWith(color: palette.onSurface)),
            const SizedBox(height: 4),
            if (widget.canPickCover) ...[
              action(context.l10n.detailsEditChooseFromPhotos, CupertinoIcons.photo_on_rectangle, () => _pick(fromFiles: false)),
              action(context.l10n.detailsEditChooseFromFiles, CupertinoIcons.folder, () => _pick(fromFiles: true)),
            ],
            if (widget.canPickCover && _showsCustomCover)
              action(
                context.l10n.detailsEditResetCover,
                CupertinoIcons.arrow_uturn_left,
                () => setState(() => _cover = widget.hasCustomCover ? const ResetCover() : const KeepCover()),
                destructive: true,
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _statusRow() {
    final palette = context.palette;
    return YorinMenuButton(
      semanticLabel: context.l10n.detailsEditStatusLabel(_statusName(context.l10n, _status)),
      alignEnd: true,
      entries: () => [
        for (final status in MangaStatus.values)
          YorinMenuAction(
            label: _statusName(context.l10n, status),
            icon: statusIcon(status),
            selected: status == _status,
            onTap: () => setState(() => _status = status),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 11),
        child: Row(children: [
          Expanded(child: Text(context.l10n.detailsEditStatus, style: IosType.body.copyWith(color: palette.onSurface))),
          Text(_statusName(context.l10n, _status), style: IosType.body.copyWith(color: palette.secondaryText)),
          const SizedBox(width: 4),
          Icon(CupertinoIcons.chevron_up_chevron_down, size: 13, color: palette.secondaryText),
        ]),
      ),
    );
  }

  Widget _genreEditor() {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (_tags.isEmpty)
          Text(context.l10n.detailsEditNoGenres, style: IosType.subheadline.copyWith(color: palette.secondaryText))
        else
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final tag in _tags)
              Semantics(
                button: true,
                label: context.l10n.detailsEditRemoveGenre(tag),
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: () => setState(() => _tags = [for (final t in _tags) if (t != tag) t]),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: ShapeDecoration(shape: const StadiumBorder(), color: palette.primary.withValues(alpha: 0.12)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(tag, style: IosType.caption.copyWith(color: palette.onSurface)),
                      const SizedBox(width: 4),
                      Icon(CupertinoIcons.xmark, size: 9, weight: 700, color: palette.secondaryText),
                    ]),
                  ),
                ),
              ),
          ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: CupertinoTextField.borderless(
              controller: _newTag,
              focusNode: _tagFocus,
              padding: EdgeInsets.zero,
              placeholder: context.l10n.detailsEditAddGenre,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              style: IosType.body.copyWith(color: palette.onSurface),
              onSubmitted: (_) {
                _addTag();
                _tagFocus.requestFocus();
              },
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            button: true,
            label: context.l10n.detailsAdd,
            excludeSemantics: true,
            child: GestureDetector(
              onTap: _newTag.text.trim().isEmpty ? null : _addTag,
              child: Icon(
                CupertinoIcons.plus_circle_fill,
                size: 22,
                color: _newTag.text.trim().isEmpty ? palette.primary.withValues(alpha: 0.35) : palette.primary,
              ),
            ),
          ),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final source = widget.source;
    return Column(
      children: [
        _SheetBar(
          title: context.l10n.commonEdit,
          leading: _TextButton(context.l10n.commonCancel, () => Navigator.pop(context)),
          trailing: _TextButton(context.l10n.commonSave, _save, bold: true),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(top: 8, bottom: 24).plusBottomInset(context),
            children: [
              GroupedSection(children: [_coverRow()]),
              GroupedSection(header: context.l10n.detailsEditDetailsHeader, children: [
                _field(context.l10n.detailsEditTitle, _title, placeholder: source.title),
                _field(context.l10n.detailsEditAuthor, _author, placeholder: source.author ?? context.l10n.detailsEditUnknown),
                _field(context.l10n.detailsEditArtist, _artist, placeholder: source.artist ?? context.l10n.detailsEditUnknown),
                _statusRow(),
              ]),
              GroupedSection(header: context.l10n.detailsShareDescription, children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 10),
                  child: CupertinoTextField.borderless(
                    controller: _description,
                    minLines: 3,
                    maxLines: 12,
                    padding: EdgeInsets.zero,
                    placeholder: source.description ?? context.l10n.detailsEditNoDescription,
                    style: IosType.body.copyWith(color: palette.onSurface),
                  ),
                ),
              ]),
              GroupedSection(header: context.l10n.detailsEditGenres, children: [_genreEditor()]),
              if (_differsFromSource)
                GroupedSection(
                  footer: context.l10n.detailsEditResetFooter(widget.local ? 'local' : 'other'),
                  children: [
                    PressableRow(
                      onTap: _reset,
                      child: Row(children: [
                        Icon(CupertinoIcons.arrow_counterclockwise, size: 18, color: palette.primary),
                        const SizedBox(width: 8),
                        Text(context.l10n.detailsEditResetToSource, style: IosType.body.copyWith(color: palette.primary)),
                      ]),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// `MangaStatus.title`, as the header shows it ("Unknown status" for unknown).
String _statusName(L10n l10n, MangaStatus status) => statusTitle(status, l10n: l10n);

// Menus -------------------------------------------------------------------------------------------------------------

class MenuAction {
  const MenuAction(this.title, this.onPressed, {this.destructive = false});
  final String title;
  final VoidCallback onPressed;
  final bool destructive;
}

/// An action sheet of [actions] (the ⋯ menu, a chapter's menu).
Future<void> showActionMenu(BuildContext context, {String? title, required List<MenuAction> actions}) =>
    showYorinMenu(context, [for (final action in actions) YorinMenuAction(label: action.title, selected: false, onTap: () { action.onPressed(); })]);
