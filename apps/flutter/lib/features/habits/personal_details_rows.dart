/// The details page's personal rows, under the header: the reader's score and private note, the binge queue and top
/// lists (iOS `PersonalDetailsRows`). Page bookmarks are listed under them by the reader's `PageBookmarkRows`.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/records.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/detent_sheet.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../l10n/l10n.dart';
import 'binge_queue_screen.dart';
import 'personal_store.dart';
import 'top_lists_screen.dart';
import '../../design/widgets/yorin_menu.dart';

class PersonalDetailsRows extends ConsumerWidget {
  const PersonalDetailsRows({super.key, required this.manga, this.onScoreChanged});

  final MangaRecord manga;

  /// Called after the score changed, so trackers can follow it (iOS `tracking.personalScoreChanged`).
  final VoidCallback? onScoreChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final key = SeriesKey.manga(manga);
    final rating = ref.watch(personalProvider.select((p) => p.rating(key)));
    final notifier = ref.read(personalProvider.notifier);

    Widget pill(Widget child, VoidCallback onTap, {String? label}) => Semantics(
          button: true,
          label: label,
          child: CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            minimumSize: Size.zero,
            color: palette.primary.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(8),
            onPressed: onTap,
            child: child,
          ),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            spacing: 8,
            children: [
              pill(
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    Icon(rating.score == null ? CupertinoIcons.star : CupertinoIcons.star_fill, size: 14, color: palette.primary),
                    Text(rating.score == null ? context.l10n.habitsRate : context.l10n.habitsScoreOutOf10(rating.score!), style: IosType.footnote.semibold.copyWith(color: palette.primary)),
                  ],
                ),
                () => _pickScore(context, notifier, key, rating),
                label: rating.score == null ? context.l10n.habitsYourScoreNotRated : context.l10n.habitsYourScoreOutOf(rating.score!),
              ),
              pill(
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    Icon(CupertinoIcons.doc_text, size: 14, color: palette.primary),
                    Text(rating.note.isEmpty ? context.l10n.habitsAddNote : context.l10n.habitsEditNote, style: IosType.footnote.semibold.copyWith(color: palette.primary)),
                  ],
                ),
                () => _editNote(context, notifier, key, rating),
              ),
              BingeQueueButton(manga: manga),
              TopListMenuButton(manga: manga),
              const Spacer(),
            ],
          ),
          if (rating.note.isNotEmpty)
            GestureDetector(
              onTap: () => _editNote(context, notifier, key, rating),
              child: Semantics(
                label: context.l10n.habitsYourNote(rating.note),
                excludeSemantics: true,
                child: Text(rating.note, maxLines: 4, overflow: TextOverflow.ellipsis, style: IosType.footnote.copyWith(color: palette.secondaryText)),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _pickScore(BuildContext context, PersonalNotifier notifier, SeriesKey key, PersonalRating rating) {
    return showYorinMenu(context, [
      for (final score in PersonalRating.scores.reversed)
        YorinMenuAction(label: '$score', selected: rating.score == score, onTap: () { HapticFeedback.selectionClick();
      notifier.setRating(key, rating.copyWith(score: score));
      onScoreChanged?.call(); }),
      YorinMenuAction(label: context.l10n.habitsNoScore, onTap: () { notifier.setRating(key, rating.copyWith(clearScore: true));
      onScoreChanged?.call(); }),
    ]);
  }

  Future<void> _editNote(BuildContext context, PersonalNotifier notifier, SeriesKey key, PersonalRating rating) {
    // `.sheet { PersonalNoteEditor }` with `.presentationDetents([.medium])` (`PersonalDetailsRows.swift:56-59`).
    return showDetentSheet<void>(
      context,
      builder: (_) => PersonalNoteEditor(
        title: manga.title,
        rating: rating,
        onSave: (updated) => notifier.setRating(key, updated),
      ),
    );
  }
}

/// Edits the private note (and keeps the score): iOS `PersonalNoteEditor`, a `NavigationStack` `Form` with the
/// title inline, Cancel (`.cancellationAction`) and Save (`.confirmationAction`) on the sheet's toolbar, and a footer
/// that counts the note against its limit.
class PersonalNoteEditor extends StatefulWidget {
  const PersonalNoteEditor({super.key, required this.title, required this.rating, required this.onSave});

  final String title;
  final PersonalRating rating;
  final void Function(PersonalRating) onSave;

  /// The footer: "Private: only on your devices. N/limit".
  static String footer(int count) => currentL10n().habitsNoteFooter(count, PersonalRating.noteLimit);

  @override
  State<PersonalNoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<PersonalNoteEditor> {
  late final _controller = TextEditingController(text: widget.rating.note);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    widget.onSave(widget.rating.copyWith(note: _controller.text.trim()));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        automaticallyImplyLeading: false,
        backgroundColor: palette.background,
        middle: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel, style: IosType.body.copyWith(color: palette.onSurface)),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: _save,
          child: Text(context.l10n.commonSave, style: IosType.body.semibold.copyWith(color: palette.primary)),
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.only(top: Spacing.l),
        children: [
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _controller,
            builder: (context, value, _) => GroupedSection(
              footer: PersonalNoteEditor.footer(value.text.characters.length),
              children: [
                // `TextField(axis: .vertical).lineLimit(4 ... 10)`.
                CupertinoTextField.borderless(
                  controller: _controller,
                  placeholder: context.l10n.habitsNotePlaceholder,
                  padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 11),
                  minLines: 4,
                  maxLines: 10,
                  maxLength: PersonalRating.noteLimit,
                  style: IosType.body.copyWith(color: palette.onSurface),
                  textCapitalization: TextCapitalization.sentences,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
