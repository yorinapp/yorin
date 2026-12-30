/// The iPad reader's side panel (iOS `ReaderSidePanel`, `ReaderPanelDivider`): the quick settings and the chapter
/// list beside the pages instead of over them, behind a divider that is dragged to resize the panel.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../l10n/l10n.dart';
import 'auto_scroll.dart';
import 'reader_args.dart';
import 'reader_chrome.dart';
import 'reader_quick_settings.dart';
import 'reader_settings.dart';
import 'reader_sheets.dart';

/// The panel's tabs.
enum ReaderPanelTab {
  controls,
  chapters;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        controls => l10n.readerPanelTabControls,
        chapters => l10n.readerPanelTabChapters,
      };
}

/// iOS `Color(white: 0.09)`, the panel's and the divider's background.
const _panelBackground = Color(0xFF171717);

class ReaderSidePanel extends StatefulWidget {
  const ReaderSidePanel({
    super.key,
    required this.args,
    required this.autoScroll,
    required this.currentChapter,
    required this.onAllSettings,
    required this.onOpenChapter,
    required this.onClose,
  });

  final ReaderArgs args;
  final ReaderAutoScroll autoScroll;
  final int currentChapter;
  final VoidCallback onAllSettings;
  final ValueChanged<int> onOpenChapter;
  final VoidCallback onClose;

  @override
  State<ReaderSidePanel> createState() => _ReaderSidePanelState();
}

class _ReaderSidePanelState extends State<ReaderSidePanel> {
  var _tab = ReaderPanelTab.controls;

  @override
  Widget build(BuildContext context) => Semantics(
        identifier: 'reader-side-panel',
        child: ColoredBox(
          color: _panelBackground,
          child: SafeArea(
            left: false,
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: ReaderSegmented<ReaderPanelTab>(
                          value: _tab,
                          options: [for (final t in ReaderPanelTab.values) (t, t.label(context.l10n))],
                          onChanged: (t) => setState(() => _tab = t),
                        ),
                      ),
                      SizedBox.square(
                        dimension: 36,
                        child: Center(
                          child: Transform.scale(
                            scale: 0.85,
                            child: ReaderControl(icon: CupertinoIcons.sidebar_right, label: context.l10n.readerPanelHide, onPressed: widget.onClose),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: switch (_tab) {
                    ReaderPanelTab.controls => ReaderQuickSettings(
                        args: widget.args,
                        autoScroll: widget.autoScroll,
                        embedded: true,
                        onAllSettings: widget.onAllSettings,
                        onClose: widget.onClose,
                      ),
                    ReaderPanelTab.chapters => ReaderChapterListView(
                        args: widget.args,
                        current: widget.currentChapter,
                        onPick: widget.onOpenChapter,
                      ),
                  },
                ),
              ],
            ),
          ),
        ),
      );
}

/// The line between the pages and the side panel (iOS `ReaderPanelDivider`): dragged to resize the panel, and
/// adjustable by 20 points with VoiceOver.
class ReaderPanelDivider extends StatefulWidget {
  const ReaderPanelDivider({super.key, required this.width, required this.total, required this.onResize, required this.onCommit});

  final double width;
  final double total;
  final ValueChanged<double> onResize;
  final VoidCallback onCommit;

  @override
  State<ReaderPanelDivider> createState() => _ReaderPanelDividerState();
}

class _ReaderPanelDividerState extends State<ReaderPanelDivider> {
  double? _start;
  double _dragged = 0;

  void _step(double step) {
    widget.onResize(ReaderPanelLayout.clampedWidth(widget.width + step, widget.total));
    widget.onCommit();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: context.l10n.readerPanelWidth,
        value: context.l10n.readerPanelWidthValue(widget.width.toInt()),
        // Flutter asserts a value with increase and decrease actions also has the values they lead to.
        increasedValue: context.l10n.readerPanelWidthValue(ReaderPanelLayout.clampedWidth(widget.width + 20, widget.total).toInt()),
        decreasedValue: context.l10n.readerPanelWidthValue(ReaderPanelLayout.clampedWidth(widget.width - 20, widget.total).toInt()),
        onIncrease: () => _step(20),
        onDecrease: () => _step(-20),
        excludeSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeLeftRight,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) => setState(() {
              _start = widget.width;
              _dragged = 0;
            }),
            onHorizontalDragUpdate: (d) {
              _dragged += d.delta.dx;
              // Dragging left widens the panel on the right.
              widget.onResize(ReaderPanelLayout.clampedWidth((_start ?? widget.width) - _dragged, widget.total));
            },
            onHorizontalDragEnd: (_) {
              setState(() => _start = null);
              widget.onCommit();
            },
            onHorizontalDragCancel: () => setState(() => _start = null),
            child: SizedBox(
              width: 12,
              child: ColoredBox(
                color: _panelBackground,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(width: 1, color: const Color(0x1FFFFFFF)),
                    Container(
                      width: 4,
                      height: 44,
                      decoration: ShapeDecoration(
                        color: Color.fromRGBO(255, 255, 255, _start == null ? 0.35 : 0.7),
                        shape: const StadiumBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
