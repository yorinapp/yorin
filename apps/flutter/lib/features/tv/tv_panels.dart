/// A choice panel for the remote (Android `TvChoicePanel`): a title and a column of buttons over a dimmed page. Back
/// closes it.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/tokens.dart';
import '../../design/tv/tv.dart';
import 'tv_widgets.dart';

/// Opens the panel on the root navigator; the chosen value, or null when it is dismissed. The first choice has focus.
Future<T?> showTvChoicePanel<T>(
  BuildContext context, {
  required String title,
  required List<(T, String)> choices,
}) =>
    showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: title,
      barrierColor: const Color(0xB3000000),
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (context, _, _) => TvShortcuts(
        child: TvChoicePanel<T>(title: title, choices: choices, onChoose: (value) => Navigator.of(context).pop(value)),
      ),
    );

class TvChoicePanel<T> extends StatelessWidget {
  const TvChoicePanel({super.key, required this.title, required this.choices, required this.onChoose});

  final String title;
  final List<(T, String)> choices;
  final ValueChanged<T> onChoose;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return DefaultTextStyle(
      style: TextStyle(color: TvMetrics.text, fontSize: layout.px(TvRailMetrics.body), decoration: TextDecoration.none),
      child: Center(
        child: FocusScope(
          child: FocusTraversalGroup(
            child: Container(
              width: layout.px(820),
              padding: EdgeInsets.all(layout.px(48)),
              decoration: BoxDecoration(
                color: TvMetrics.surface,
                borderRadius: BorderRadius.circular(layout.px(TvRailMetrics.panelRadius)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: layout.px(20),
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: layout.px(TvSizes.rowTitle), fontWeight: FontWeight.w600),
                  ),
                  for (var i = 0; i < choices.length; i++)
                    TvButton(label: choices[i].$2, autofocus: i == 0, onSelect: () => onChoose(choices[i].$1)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
