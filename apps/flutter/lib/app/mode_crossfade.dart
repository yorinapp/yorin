/// iOS `TabContent`'s `.id(mode).transition(.opacity)`: a tab's first page fades when the media mode changes.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/library/library_modes.dart' show LibraryMode, modeProvider;

/// Fades [child] in when the mode changes, as SwiftUI's default animation crossfades the old mode's page into the
/// new one (the old page is already gone in Flutter, which rebuilds in place, so the new one fades in over the
/// background).
class ModeCrossfade extends ConsumerStatefulWidget {
  const ModeCrossfade({super.key, required this.child});

  final Widget child;

  /// SwiftUI's default animation.
  static const duration = Duration(milliseconds: 350);

  @override
  ConsumerState<ModeCrossfade> createState() => _ModeCrossfadeState();
}

class _ModeCrossfadeState extends ConsumerState<ModeCrossfade> with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(vsync: this, duration: ModeCrossfade.duration, value: 1);
  late final _opacity = CurvedAnimation(parent: _fade, curve: Curves.easeInOut);

  @override
  void dispose() {
    _opacity.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<LibraryMode>(modeProvider.select((s) => s.mode), (previous, next) {
      if (previous != null && previous != next && !MediaQuery.disableAnimationsOf(context)) _fade.forward(from: 0);
    });
    return FadeTransition(opacity: _opacity, child: widget.child);
  }
}
