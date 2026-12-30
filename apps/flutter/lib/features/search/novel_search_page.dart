/// "Search elsewhere" and an author tap on a book's page (iOS `NovelSearchView(initialQuery:)`): a page titled
/// Search with its "Search novels" field filled in, searching the library, the book catalogues and every installed
/// novel source.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart';
import '../../design/widgets/search_field.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import 'novel_search_view.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

class NovelSearchPage extends StatefulWidget {
  const NovelSearchPage({super.key, this.initialQuery = ''});
  final String initialQuery;

  /// Pushes the page on the current stack.
  static Future<void> open(BuildContext context, String query) =>
      Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => NovelSearchPage(initialQuery: query)));

  @override
  State<NovelSearchPage> createState() => _NovelSearchPageState();
}

class _NovelSearchPageState extends State<NovelSearchPage> {
  late final _controller = TextEditingController(text: widget.initialQuery);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        backgroundColor: context.palette.background,
        navigationBar: YorinNavigationBar(middle: Text(context.l10n.browseSearch)),
        child: SafeArea(
          bottom: false,
          child: Column(children: [
            SearchFieldRow(
              controller: _controller,
              placeholder: context.l10n.browseSearchNovels,
              onChanged: (_) => setState(() {}),
            ),
            Expanded(child: NovelSearchView(query: _controller.text)),
          ]),
        ),
      );
}
