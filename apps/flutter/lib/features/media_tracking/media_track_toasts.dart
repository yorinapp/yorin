/// The tracking toasts: "AniList updated · Episode 5 · Undo", a failure that stays until dismissed, the Ask mode's
/// "Update AniList to episode 5?", or the first-play "Track on AniList?" (ports of `MediaTrackToastCenter.swift`
/// and `MediaTrackToasts.swift`).
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/glass.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../l10n/l10n.dart';

enum MediaTrackToastStyle { success, failure, question }

class MediaTrackToast {
  const MediaTrackToast({
    required this.id,
    required this.message,
    required this.style,
    this.actionTitle,
    required this.persistent,
  });

  final int id;
  final String message;
  final MediaTrackToastStyle style;

  /// The button ("Undo", "Update", "Track", "Retry", "Log in again"), null for none.
  final String? actionTitle;

  /// Stays until dismissed (failures, questions).
  final bool persistent;
}

/// The toasts the player and the app show, newest last; at most three at a time.
class MediaTrackToastCenter extends ChangeNotifier {
  MediaTrackToastCenter({this.successDuration = const Duration(seconds: 6)});

  final Duration successDuration;
  final List<MediaTrackToast> _toasts = [];
  final Map<int, Future<void> Function()> _actions = {};
  final Map<int, VoidCallback> _dismissals = {};
  int _next = 1;

  List<MediaTrackToast> get toasts => List.unmodifiable(_toasts);

  int show(
    String message, {
    required MediaTrackToastStyle style,
    String? actionTitle,
    Future<void> Function()? action,
    VoidCallback? onDismiss,
  }) {
    final toast = MediaTrackToast(
      id: _next++,
      message: message,
      style: style,
      actionTitle: actionTitle,
      persistent: style != MediaTrackToastStyle.success,
    );
    _toasts.add(toast);
    if (_toasts.length > 3) _forget(_toasts.removeAt(0).id);
    if (action != null) _actions[toast.id] = action;
    if (onDismiss != null) _dismissals[toast.id] = onDismiss;
    notifyListeners();
    if (!toast.persistent) {
      final id = toast.id;
      Timer(successDuration, () => _remove(id));
    }
    return toast.id;
  }

  /// The toast's button.
  Future<void> perform(int id) async {
    final action = _actions[id];
    _remove(id);
    await action?.call();
  }

  /// The close button.
  void dismiss(int id) {
    final onDismiss = _dismissals[id];
    _remove(id);
    onDismiss?.call();
  }

  void _remove(int id) {
    final before = _toasts.length;
    _toasts.removeWhere((t) => t.id == id);
    _forget(id);
    if (_toasts.length != before) notifyListeners();
  }

  void _forget(int id) {
    _actions.remove(id);
    _dismissals.remove(id);
  }
}

/// Shows [center]'s toasts at the top: over the player, and over the app's tabs. Each slides in from the top as it
/// fades in, and back out as it fades out (`.transition(.move(edge: .top).combined(with: .opacity))` with the
/// `.snappy` animation); with Reduce Motion they appear and go at once.
class MediaTrackToastOverlay extends StatefulWidget {
  const MediaTrackToastOverlay({super.key, required this.center, this.topPadding = 8});

  final MediaTrackToastCenter center;
  final double topPadding;

  /// SwiftUI's `.snappy`: about a quarter second, settling quickly.
  static const duration = Duration(milliseconds: 300);

  @override
  State<MediaTrackToastOverlay> createState() => _MediaTrackToastOverlayState();
}

class _ToastEntry {
  _ToastEntry(this.toast, this.controller);
  final MediaTrackToast toast;
  final AnimationController controller;
  bool leaving = false;
}

class _MediaTrackToastOverlayState extends State<MediaTrackToastOverlay> with TickerProviderStateMixin {
  final _entries = <_ToastEntry>[];

  @override
  void initState() {
    super.initState();
    widget.center.addListener(_sync);
    _sync(animate: false);
  }

  @override
  void didUpdateWidget(MediaTrackToastOverlay old) {
    super.didUpdateWidget(old);
    if (!identical(old.center, widget.center)) {
      old.center.removeListener(_sync);
      widget.center.addListener(_sync);
      _sync();
    }
  }

  @override
  void dispose() {
    widget.center.removeListener(_sync);
    for (final entry in _entries) {
      entry.controller.dispose();
    }
    super.dispose();
  }

  bool get _reduceMotion => mounted && (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  void _sync({bool animate = true}) {
    if (!mounted) return;
    final now = widget.center.toasts;
    final ids = {for (final t in now) t.id};
    final instant = !animate || _reduceMotion;
    // Gone from the center: animate out, then drop.
    for (final entry in _entries.toList()) {
      if (ids.contains(entry.toast.id) || entry.leaving) continue;
      entry.leaving = true;
      if (instant) {
        entry.controller.value = 0;
        _drop(entry);
      } else {
        entry.controller.reverse().whenComplete(() => _drop(entry));
      }
    }
    // New in the center: animate in, in the center's order.
    final known = {for (final e in _entries) e.toast.id};
    for (final toast in now) {
      if (known.contains(toast.id)) continue;
      final controller = AnimationController(vsync: this, duration: MediaTrackToastOverlay.duration);
      _entries.add(_ToastEntry(toast, controller));
      if (instant) {
        controller.value = 1;
      } else {
        controller.forward();
      }
    }
    setState(() {});
  }

  void _drop(_ToastEntry entry) {
    if (!mounted) return;
    setState(() => _entries.remove(entry));
    entry.controller.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(12, widget.topPadding, 12, 0),
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in _entries)
              _AnimatedToast(
                key: ValueKey(entry.toast.id),
                animation: entry.controller,
                child: IgnorePointer(
                  ignoring: entry.leaving,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: Spacing.s),
                    child: _ToastRow(toast: entry.toast, center: widget.center),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// `.move(edge: .top).combined(with: .opacity)`: slides down from above its place while fading in; the rows below
/// make room as it grows.
class _AnimatedToast extends StatelessWidget {
  const _AnimatedToast({super.key, required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return SizeTransition(
      sizeFactor: curved,
      alignment: Alignment.bottomCenter,
      child: FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, -1), end: Offset.zero).animate(curved),
          child: child,
        ),
      ),
    );
  }
}

class _ToastRow extends StatelessWidget {
  const _ToastRow({required this.toast, required this.center});

  final MediaTrackToast toast;
  final MediaTrackToastCenter center;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final (icon, tint) = switch (toast.style) {
      MediaTrackToastStyle.success => (CupertinoIcons.checkmark_circle_fill, const Color(0xFF34C759)),
      MediaTrackToastStyle.failure => (CupertinoIcons.exclamationmark_triangle_fill, const Color(0xFFFF9500)),
      MediaTrackToastStyle.question => (CupertinoIcons.link, palette.primary),
    };
    return Semantics(
      container: true,
      liveRegion: true,
      label: toast.message,
      // `.glassBackground(in: RoundedRectangle(cornerRadius: 14, style: .continuous))` with
      // `.shadow(color: .black.opacity(0.15), radius: 8, y: 3)`.
      child: DecoratedBox(
        decoration: const ShapeDecoration(
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
          shadows: [BoxShadow(color: Color(0x26000000), blurRadius: 8, offset: Offset(0, 3))],
        ),
        child: LiquidGlass(
          shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
          shadow: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(icon, size: 18, color: tint),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    toast.message,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.subheadline.medium.copyWith(color: palette.onSurface),
                  ),
                ),
                if (toast.actionTitle != null)
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: Size.zero,
                    onPressed: () => center.perform(toast.id),
                    child: Text(
                      toast.actionTitle!,
                      style: IosType.subheadline.semibold.copyWith(
                        color: palette.readableAccent(palette.card(dark: context.isDark)),
                      ),
                    ),
                  ),
                if (toast.persistent)
                  Semantics(
                    label: context.l10n.mediaDismiss,
                    button: true,
                    child: GestureDetector(
                      onTap: () => center.dismiss(toast.id),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Icon(CupertinoIcons.xmark, size: 13, color: palette.secondaryText),
                      ),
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
