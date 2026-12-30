import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';

import 'reader_android_options.dart';

/// Android's e-ink flash (`pref_reader_flash`): a black or white sheet over the pages for a moment on every Nth page
/// turn, which clears ghosting on e-ink displays. [page] is any value that changes with each page turn.
class ReaderFlash extends StatefulWidget {
  const ReaderFlash({super.key, required this.page, required this.options});

  final Object page;
  final ReaderAndroidOptions options;

  @override
  State<ReaderFlash> createState() => _ReaderFlashState();
}

class _ReaderFlashState extends State<ReaderFlash> {
  int _turns = 0;
  Color? _colour;
  Timer? _timer;

  @override
  void didUpdateWidget(ReaderFlash old) {
    super.didUpdateWidget(old);
    if (old.page == widget.page || !widget.options.flash) return;
    _turns++;
    if (!widget.options.flashOn(_turns)) return;
    _timer?.cancel();
    final duration = Duration(milliseconds: widget.options.flashDuration);
    switch (widget.options.flashColor) {
      case FlashColor.black:
        _show(const Color(0xFF000000), duration);
      case FlashColor.white:
        _show(const Color(0xFFFFFFFF), duration);
      case FlashColor.whiteBlack:
        // White for half the time, then black for the rest.
        final half = Duration(milliseconds: duration.inMilliseconds ~/ 2);
        setState(() => _colour = const Color(0xFFFFFFFF));
        _timer = Timer(half, () {
          if (!mounted) return;
          setState(() => _colour = const Color(0xFF000000));
          _timer = Timer(half, () => mounted ? setState(() => _colour = null) : null);
        });
    }
  }

  void _show(Color colour, Duration duration) {
    setState(() => _colour = colour);
    _timer = Timer(duration, () => mounted ? setState(() => _colour = null) : null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      IgnorePointer(child: _colour == null ? const SizedBox.shrink() : ColoredBox(color: _colour!, child: const SizedBox.expand()));
}

/// Android's vertical navigator (`pref_vertical_navigator`): a slider down one edge that moves through the chapter's
/// pages, top to bottom. [height] is a share (percent) of the reader's height.
class ReaderVerticalNavigator extends StatelessWidget {
  const ReaderVerticalNavigator({
    super.key,
    required this.page,
    required this.count,
    required this.options,
    required this.onPage,
  });

  final int page;
  final int count;
  final ReaderAndroidOptions options;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    if (count < 2) return const SizedBox.shrink();
    return Align(
      alignment: options.navigatorOnLeft ? Alignment.centerLeft : Alignment.centerRight,
      child: FractionallySizedBox(
        heightFactor: options.navigatorHeight / 100,
        child: SizedBox(
          width: 36,
          child: RotatedBox(
            quarterTurns: 1,
            child: CupertinoSlider(
              value: page.clamp(0, count - 1).toDouble(),
              min: 0,
              max: (count - 1).toDouble(),
              divisions: count - 1,
              onChanged: (v) => onPage(v.round()),
            ),
          ),
        ),
      ),
    );
  }
}
