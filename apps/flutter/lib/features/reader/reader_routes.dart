import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../design/widgets/states.dart';
import '../../l10n/l10n.dart';
import 'reader_args.dart';
import 'reader_screen.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/yorin_page_route.dart';

/// The reader, full screen above the tabs, with a [ReaderArgs] as `extra`.
GoRoute readerRoute(GlobalKey<NavigatorState> rootKey) => GoRoute(
      path: Routes.reader,
      parentNavigatorKey: rootKey,
      pageBuilder: (context, state) => YorinPage(
        key: state.pageKey,
        child: switch (state.extra) {
          final ReaderArgs args when args.chapters.isNotEmpty => ReaderScreen(args: args),
          _ => const _MissingChapter(),
        },
      ),
    );

/// Opened without a chapter (a stale link): say so, with a way back.
class _MissingChapter extends StatelessWidget {
  const _MissingChapter();

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        navigationBar: YorinNavigationBar(middle: Text(context.l10n.readerTitle)),
        child: Center(
          child: EmptyStateView(
            icon: CupertinoIcons.book,
            title: context.l10n.readerMissingChapterTitle,
            message: context.l10n.readerMissingChapterMessage,
            actions: [
              CupertinoButton(
                onPressed: () => context.canPop() ? context.pop() : context.go(Routes.browse),
                child: Text(context.l10n.commonClose),
              ),
            ],
          ),
        ),
      );
}
