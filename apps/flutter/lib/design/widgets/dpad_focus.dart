/// Makes a tappable row usable with a remote's D-pad: it takes focus, OK does what a tap does, the menu key or a held
/// OK does what a long press does, and the focused row shows an outline. Touch and mouse are untouched: the outline
/// shows only while focus was moved with keys or a remote.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

class DpadFocus extends StatefulWidget {
  const DpadFocus({super.key, required this.child, this.onSelect, this.onMenu, this.radius = 10});

  final Widget child;
  final VoidCallback? onSelect;

  /// The menu key, or OK held: what a long press does.
  final VoidCallback? onMenu;
  final double radius;

  static const holdAfter = Duration(milliseconds: 550);

  @override
  State<DpadFocus> createState() => _DpadFocusState();
}

class _DpadFocusState extends State<DpadFocus> {
  bool _focused = false;
  Timer? _timer;
  bool _held = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static bool _isSelect(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.select || key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter;

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final menu = widget.onMenu;
    if (menu != null && key == LogicalKeyboardKey.contextMenu) {
      if (event is KeyDownEvent) menu();
      return KeyEventResult.handled;
    }
    if (menu == null || !_isSelect(key)) return KeyEventResult.ignored;
    if (event is KeyDownEvent) {
      _held = false;
      _timer?.cancel();
      _timer = Timer(DpadFocus.holdAfter, () {
        _timer = null;
        _held = true;
        menu();
      });
    } else if (event is KeyUpEvent) {
      final pending = _timer != null;
      _timer?.cancel();
      _timer = null;
      if (pending && !_held) widget.onSelect?.call();
      _held = false;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final shown = _focused && FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    return Actions(
      actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onSelect?.call())},
      child: Focus(
        canRequestFocus: widget.onSelect != null,
        onKeyEvent: _key,
        onFocusChange: (focused) {
          setState(() => _focused = focused);
          if (focused) {
            final box = context.findRenderObject();
            if (box is RenderBox && box.hasSize) {
              box.showOnScreen(rect: (Offset.zero & box.size).inflate(16), duration: const Duration(milliseconds: 160));
            }
          }
        },
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            border: Border.all(color: shown ? CupertinoColors.activeBlue : const Color(0x00000000), width: 3),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
