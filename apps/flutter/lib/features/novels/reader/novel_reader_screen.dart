/// Opens a chapter in the right reader (iOS `NovelReaderView`): a PDF book in the PDF reader, everything else in the web
/// reader. [novelReaderBuilder] is what the router passes as `NovelRouteBuilders.reader`.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/providers.dart';
import '../../../design/theme.dart';
import '../../habits/reading_lock.dart' show ReadingLockGate;
import '../../habits/reading_time_scope.dart';
import '../novels_routes.dart';
import 'novel_pdf_screen.dart';
import 'novel_web_reader_screen.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../../l10n/l10n.dart';

class NovelReaderScreen extends ConsumerWidget {
  const NovelReaderScreen({super.key, required this.novelId, required this.chapterId, this.args = const NovelReaderArgs()});
  final int novelId;
  final int chapterId;
  final NovelReaderArgs args;

  /// A PDF book is one chapter whose url ends in `.pdf`.
  static bool isPdf(String? chapterUrl) => chapterUrl != null && chapterUrl.toLowerCase().endsWith('.pdf');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chapter = ref.read(novelRepositoryProvider).chapter(chapterId);
    if (chapter == null) {
      return CupertinoPageScaffold(
        backgroundColor: context.palette.background,
        navigationBar: const YorinNavigationBar(),
        child: Center(child: Text(context.l10n.novelsReaderChapterMissing)),
      );
    }
    return ReadingTimeScope(
      // iOS: `NovelPDFReaderView(…).readingLock(chapter: chapterID)`; the web reader locks on its current chapter.
      child: isPdf(chapter.url)
          ? ReadingLockGate(
              chapter: chapterId,
              onClose: () => Navigator.of(context).maybePop(),
              child: NovelPdfScreen(novelId: novelId, chapterId: chapterId, args: args),
            )
          : NovelWebReaderScreen(novelId: novelId, chapterId: chapterId, args: args),
    );
  }
}

/// `NovelRouteBuilders(reader: novelReaderBuilder)`.
Widget novelReaderBuilder(BuildContext context, int novelId, int chapterId, NovelReaderArgs args) =>
    NovelReaderScreen(novelId: novelId, chapterId: chapterId, args: args);
