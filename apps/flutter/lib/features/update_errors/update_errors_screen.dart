/// "Update errors" (iOS `UpdateErrorsView`): the titles the last library update could not refresh, each with its
/// source and why, and a Retry (or Migrate for a title its source no longer has). Reached from the library banner,
/// the update menu and the notification.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/db/providers.dart';
import '../../design/haptics.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/large_title_page.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';
import '../../sources/manga_source.dart';
import '../media_show/library/media_library_slivers.dart' show mediaTargetOf;
import '../media_show/detail/media_detail_screen.dart' show pushTitle;
import '../novels/novels_routes.dart';
import '../recents/recents_logic.dart' show RelativeDateText;
import '../sources/migration_screens.dart' show pushMigration;
import 'update_errors_store.dart';
import 'update_failures.dart';

/// Opens the page on [context]'s navigator.
Future<void> openUpdateErrors(BuildContext context) =>
    Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => const UpdateErrorsScreen()));

/// How the screen words a failure.
abstract final class UpdateErrorsText {
  static String reason(L10n l10n, UpdateFailure failure) => switch (failure.reason) {
    UpdateFailureReason.sourceNoResponse => l10n.updateErrorsReasonNoResponse,
    UpdateFailureReason.network => l10n.updateErrorsReasonNetwork,
    UpdateFailureReason.notFound => l10n.updateErrorsReasonNotFound,
    UpdateFailureReason.sourceMissing => l10n.updateErrorsReasonSourceMissing,
    UpdateFailureReason.other =>
      (failure.message?.isNotEmpty ?? false) ? failure.message! : l10n.updateErrorsReasonOther,
  };

  static IconData icon(UpdateFailureReason reason) => switch (reason) {
    UpdateFailureReason.sourceNoResponse => CupertinoIcons.timer,
    UpdateFailureReason.network => CupertinoIcons.wifi_slash,
    UpdateFailureReason.notFound => CupertinoIcons.search_circle,
    UpdateFailureReason.sourceMissing => CupertinoIcons.square_stack_3d_up,
    UpdateFailureReason.other => CupertinoIcons.exclamationmark_circle,
  };

  /// "Last update 10 minutes ago".
  static String? lastUpdate(L10n l10n, DateTime? date, {DateTime? now}) =>
      date == null ? null : l10n.updateErrorsLastUpdate(RelativeDateText.format(date, now ?? DateTime.now(), rounded: true, l10n: l10n));

  /// The button's title for [failure]: Retry, Migrate (manga) or Open.
  static String action(L10n l10n, UpdateFailure failure) => failure.reason.offersMigrate
      ? (failure.kind == UpdateFailureKind.manga ? l10n.updateErrorsMigrate : l10n.updateErrorsOpen)
      : l10n.updateErrorsRetry;
}

class UpdateErrorsScreen extends ConsumerStatefulWidget {
  const UpdateErrorsScreen({super.key});

  @override
  ConsumerState<UpdateErrorsScreen> createState() => _UpdateErrorsScreenState();
}

class _UpdateErrorsScreenState extends ConsumerState<UpdateErrorsScreen> {
  bool _retryingAll = false;

  @override
  void initState() {
    super.initState();
    // Titles that left the library since are dropped, and the banner is spent.
    Future.microtask(() {
      if (!mounted) return;
      final errors = ref.read(updateErrorsProvider.notifier)..prune();
      errors.markSeen();
    });
  }

  Future<void> _retryAll() async {
    setState(() => _retryingAll = true);
    final done = await ref.read(updateErrorsProvider.notifier).retryAll();
    Haptics.play(done ? HapticEvent.success : HapticEvent.failure);
    if (mounted) setState(() => _retryingAll = false);
  }

  void _act(UpdateFailure failure) {
    if (!failure.reason.offersMigrate) {
      ref.read(updateErrorsProvider.notifier).retry(failure);
      return;
    }
    switch (failure.kind) {
      case UpdateFailureKind.manga:
        final manga = ref.read(mangaRepositoryProvider).byId(failure.titleId);
        if (manga != null) pushMigration(context, ref, manga);
      case UpdateFailureKind.novel:
        context.push(NovelRoutes.details(failure.titleId));
      case UpdateFailureKind.media:
        final media = ref.read(mediaRepositoryProvider).byId(failure.titleId);
        if (media != null) pushTitle(context, mediaTargetOf(media));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final errors = ref.watch(updateErrorsProvider);
    final palette = context.palette;
    return InlineTitlePage(
      title: l10n.updateErrorsTitle,
      trailing: errors.failures.isEmpty
          ? null
          : CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              onPressed: _retryingAll ? null : _retryAll,
              child: Semantics(
                identifier: 'update-errors-retry-all',
                child: Text(
                  l10n.updateErrorsRetryAll,
                  style: IosType.body.copyWith(
                    color: _retryingAll ? palette.secondaryText : palette.readableAccent(palette.background),
                  ),
                ),
              ),
            ),
      child: SafeArea(
        bottom: false,
        child: errors.failures.isEmpty ? _empty(context, errors) : _list(context, errors),
      ),
    );
  }

  Widget _list(BuildContext context, UpdateErrorsState errors) {
    final l10n = context.l10n;
    final palette = context.palette;
    final last = UpdateErrorsText.lastUpdate(l10n, errors.finishedAt);
    return ListView(
      padding: EdgeInsets.only(top: Spacing.m, bottom: MediaQuery.paddingOf(context).bottom + Spacing.xl),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.l, 8),
          child: Semantics(
            header: true,
            child: Text(
              [l10n.updateErrorsHeadline(errors.count), ?last].join(' · '),
              style: IosType.subheadline.copyWith(color: palette.secondaryText),
            ),
          ),
        ),
        GroupedSection(
          separatorIndent: Spacing.l + 48 + 12,
          footer: l10n.updateErrorsFooter,
          children: [for (final f in errors.failures) _row(context, f, retrying: errors.retrying.contains(f.id))],
        ),
      ],
    );
  }

  Widget _row(BuildContext context, UpdateFailure failure, {required bool retrying}) {
    final l10n = context.l10n;
    final palette = context.palette;
    final reason = UpdateErrorsText.reason(l10n, failure);
    final action = UpdateErrorsText.action(l10n, failure);
    final headers = failure.kind == UpdateFailureKind.manga
        ? ref.watch(sourceByIdProvider(failure.sourceId))?.headers ?? const <String, String>{}
        : const <String, String>{};
    return Semantics(
      container: true,
      label: '${failure.title}, ${failure.sourceName}, $reason',
      customSemanticsActions: {CustomSemanticsAction(label: action): () => _act(failure)},
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 10),
        child: Row(
          children: [
            SizedBox(width: 48, child: CoverImage(url: failure.coverUrl, headers: headers, radius: 6)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    failure.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.headline.copyWith(color: palette.onSurface),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    failure.sourceName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.subheadline.copyWith(color: palette.secondaryText),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2, right: 5),
                        child: Icon(UpdateErrorsText.icon(failure.reason), size: 13, color: palette.secondaryText),
                      ),
                      Expanded(
                        child: Text(
                          reason,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: IosType.footnote.copyWith(color: palette.secondaryText),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (retrying)
              const SizedBox(width: 64, height: 44, child: CupertinoActivityIndicator())
            else
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _act(failure),
                child: Container(
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: palette.primary.withValues(alpha: 0.16),
                    shape: const StadiumBorder(),
                  ),
                  child: Text(
                    action,
                    style: IosType.body.semibold.copyWith(color: palette.readableAccent(palette.card(dark: context.isDark))),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _empty(BuildContext context, UpdateErrorsState errors) {
    final l10n = context.l10n;
    final palette = context.palette;
    final last = UpdateErrorsText.lastUpdate(l10n, errors.finishedAt);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Semantics(
          container: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Icon(CupertinoIcons.checkmark_circle, size: 52, color: palette.readableAccent(palette.background)),
              ),
              const SizedBox(height: 10),
              Text(
                l10n.updateErrorsEmptyTitle,
                textAlign: TextAlign.center,
                style: IosType.title3.bold.copyWith(color: palette.onSurface),
              ),
              const SizedBox(height: 10),
              Text(
                last == null ? l10n.updateErrorsEmptyDetail : l10n.updateErrorsEmptyDetailWhen(last),
                textAlign: TextAlign.center,
                style: IosType.subheadline.copyWith(color: palette.secondaryText),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The library's "N couldn't update · View" banner, shown after an update with failures until the screen has been
/// opened (or the next update starts). Put it at the bottom of a library's body.
class UpdateErrorsBanner extends ConsumerWidget {
  const UpdateErrorsBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final errors = ref.watch(updateErrorsProvider);
    if (!errors.showsBanner) return const SizedBox.shrink();
    final l10n = context.l10n;
    final palette = context.palette;
    final text = l10n.updateErrorsBanner(errors.count);
    void open() {
      ref.read(updateErrorsProvider.notifier).markSeen();
      openUpdateErrors(context);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, 8),
      child: Semantics(
        container: true,
        button: true,
        label: text,
        onTap: open,
        excludeSemantics: true,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: palette.card(dark: context.isDark),
            shape: const StadiumBorder(),
            shadows: const [BoxShadow(color: Color(0x26000000), blurRadius: 12, offset: Offset(0, 2))],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
            child: Row(
              children: [
                Icon(CupertinoIcons.exclamationmark_triangle, size: 20, color: palette.secondaryText),
                const SizedBox(width: 12),
                Expanded(child: Text(text, style: IosType.headline.copyWith(color: palette.onSurface))),
                const SizedBox(width: 8),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: open,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder()),
                    child: Text(l10n.updateErrorsView, style: IosType.headline.copyWith(color: palette.onPrimary)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
