/// Native iPhone chrome for the Flutter app: the UIKit tab bar (`UITabBarController`, Liquid Glass on the iOS 26+
/// SDK) and the system menus (`UIMenu` pull-down and context menus, see [NativeMenu]).
///
/// On iOS the bar is a real UIKit view over the Flutter view: Flutter content scrolls under it and the glass
/// refracts it. Everywhere else [NativeTabBar.isSupported] is false and [NativeTabBarScaffold] shows the Flutter
/// fallback bar it is given.
library;

export 'src/native_menu.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// One tab: a title and SF Symbol names (`books.vertical.fill`, `clock.fill`...).
@immutable
class NativeTabBarItem {
  const NativeTabBarItem({required this.title, required this.symbol, this.selectedSymbol, this.badge});

  final String title;
  final String symbol;

  /// The symbol while selected; [symbol] when null.
  final String? selectedSymbol;

  /// Badge text; none when null or empty. `NativeTabBarItem.count` turns 0 into no badge.
  final String? badge;

  Map<String, Object?> _toMap() => {
    'title': title,
    'symbol': symbol,
    'selectedSymbol': selectedSymbol,
    if (badge != null && badge!.isNotEmpty) 'badge': badge,
  };

  @override
  bool operator ==(Object other) =>
      other is NativeTabBarItem &&
      other.title == title &&
      other.symbol == symbol &&
      other.selectedSymbol == selectedSymbol &&
      other.badge == badge;

  @override
  int get hashCode => Object.hash(title, symbol, selectedSymbol, badge);
}

/// Space the native bar covers at the bottom of the screen, in logical pixels (its top edge to the screen's bottom
/// edge, home indicator included). 0 while hidden or unsupported.
@immutable
class NativeTabBarInsets {
  const NativeTabBarInsets(this.bottom);
  static const zero = NativeTabBarInsets(0);
  final double bottom;

  @override
  bool operator ==(Object other) => other is NativeTabBarInsets && other.bottom == bottom;
  @override
  int get hashCode => bottom.hashCode;
  @override
  String toString() => 'NativeTabBarInsets(bottom: $bottom)';
}

/// Drives the one native tab bar. All calls are no-ops when [isSupported] is false.
abstract final class NativeTabBar {
  static const _channel = MethodChannel('yorin_native_chrome/tab_bar');
  static final _selections = StreamController<int>.broadcast();
  static final _insets = ValueNotifier<NativeTabBarInsets>(NativeTabBarInsets.zero);
  static bool _listening = false;

  /// True on iOS (the native bar exists); false on Android, desktop and the web.
  static bool get isSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS && !debugForceFallback;

  /// Turns the native bar off in tests and parity captures, which run as iOS but cannot show a UIKit view: the
  /// scaffold draws its fallback bar instead.
  @visibleForTesting
  static bool debugForceFallback = false;

  /// How many [NativeTabBarCover]s are mounted; the scaffold hides the bar while any is.
  static final ValueNotifier<int> covers = ValueNotifier<int>(0);

  /// Every tap on a tab, the already selected one included (so the shell can pop it to its root). The bar has
  /// already moved its selection.
  static Stream<int> get onSelect {
    _listen();
    return _selections.stream;
  }

  /// The bar's bottom inset; pad scroll views by it (or use [NativeTabBarScaffold], which does it for you).
  static ValueListenable<NativeTabBarInsets> get insets {
    _listen();
    return _insets;
  }

  /// [insets] as a plain double.
  static ValueListenable<double> get bottomInset => _BottomInset(insets);

  /// Shows the bar (adding it on first call) with [items]. Calling it again updates titles, symbols, badges, tint
  /// and appearance in place. [tint] is the selected tab colour (the theme's primary); [brightness] forces light or
  /// dark (null follows the system, like the app's "System" theme).
  static Future<void> configure({
    required List<NativeTabBarItem> items,
    int selectedIndex = 0,
    Color? tint,
    Brightness? brightness,
  }) async {
    if (!isSupported) return;
    _listen();
    await _channel.invokeMethod<void>('configure', {
      'items': [for (final item in items) item._toMap()],
      'selectedIndex': selectedIndex,
      'tint': tint?.toARGB32(),
      'brightness': brightness?.name,
    });
  }

  /// Selects tab [index] from Dart (no [onSelect] event).
  static Future<void> select(int index) async {
    if (!isSupported) return;
    await _channel.invokeMethod<void>('select', {'index': index});
  }

  /// Hides or shows the bar, sliding it off the bottom (the reader and the player hide it).
  static Future<void> setHidden(bool hidden, {bool animated = true}) async {
    if (!isSupported) return;
    await _channel.invokeMethod<void>('setHidden', {'hidden': hidden, 'animated': animated});
  }

  /// Dims the bar and lets touches through it while an alert is up: UIKit's alert dims the tab bar with the rest
  /// of the screen, where Flutter's barrier cannot reach the UIKit bar.
  static Future<void> setDimmed(bool dimmed) async {
    if (!isSupported) return;
    await _channel.invokeMethod<void>('setDimmed', {'dimmed': dimmed});
  }

  /// Removes the bar.
  static Future<void> dispose() async {
    if (!isSupported) return;
    await _channel.invokeMethod<void>('dispose');
    _insets.value = NativeTabBarInsets.zero;
  }

  static void _listen() {
    if (_listening || !isSupported) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      final args = (call.arguments as Map?)?.cast<String, Object?>() ?? const {};
      switch (call.method) {
        case 'onSelect':
          _selections.add(args['index']! as int);
        case 'onInsets':
          _insets.value = NativeTabBarInsets((args['bottom']! as num).toDouble());
      }
    });
  }
}

class _BottomInset extends ValueListenable<double> {
  _BottomInset(this._source);
  final ValueListenable<NativeTabBarInsets> _source;
  @override
  double get value => _source.value.bottom;
  @override
  void addListener(VoidCallback listener) => _source.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => _source.removeListener(listener);
}

/// A shell for the root tabs.
///
/// On iOS: [child] fills the screen, the native bar floats over it, and the bar's inset is added to
/// `MediaQuery.padding.bottom` (and `viewPadding`), so `ListView`s, `CustomScrollView`s with a primary scroll
/// controller, `SafeArea` and Cupertino scaffolds leave room for it while their content still scrolls under the
/// glass. Elsewhere: [child] above [fallbackBar] (the Flutter `CupertinoTabBar`).
class NativeTabBarScaffold extends StatefulWidget {
  const NativeTabBarScaffold({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    required this.child,
    required this.fallbackBar,
    this.tint,
    this.brightness,
    this.hidden = false,
    this.dimmed = false,
    this.fallbackInset,
    this.standIn = false,
    this.native = true,
  });

  /// False draws [fallbackBar] even where the native bar exists (an app setting that picks a bar drawn by Flutter);
  /// the native bar is removed while it is false and added again when it turns true.
  final bool native;

  final List<NativeTabBarItem> items;
  final int selectedIndex;

  /// A tap on a tab, the selected one included.
  final ValueChanged<int> onSelect;
  final Widget child;

  /// Built under [child] where the native bar is not supported.
  final Widget fallbackBar;
  final Color? tint;
  final Brightness? brightness;

  /// Hides the bar (animated); the reader and player set it.
  final bool hidden;

  /// Dims the native bar in place (an alert is up). The fallback bar is under Flutter's barrier already.
  final bool dimmed;

  /// Swaps the native bar, in place and without animation, for [fallbackBar] drawn by Flutter at the same spot: the
  /// UIKit bar is above all of Flutter, so a sheet drawn by Flutter would go under it, where under a SwiftUI sheet
  /// the bar stays behind the sheet and its dim. A large sheet then covers the stand-in, as it covers the bar on iOS.
  /// Needs [fallbackInset].
  final bool standIn;

  /// When set, [fallbackBar] floats over [child] like the native bar (content scrolls under it) and this gives the
  /// space it covers for the screen's view padding, added to the bottom padding as on iOS. When null the fallback
  /// bar sits under [child].
  final double Function(EdgeInsets viewPadding)? fallbackInset;

  @override
  State<NativeTabBarScaffold> createState() => _NativeTabBarScaffoldState();
}

class _NativeTabBarScaffoldState extends State<NativeTabBarScaffold> {
  /// The scaffold that owns the bar now, so an old one being disposed after a new one mounted leaves it alone.
  static _NativeTabBarScaffoldState? _owner;
  StreamSubscription<int>? _subscription;

  /// Keeps [NativeTabBarScaffold.child]'s state when the scaffold swaps between the native and the fallback layout.
  final _childKey = GlobalKey(debugLabel: 'NativeTabBarScaffold.child');

  Widget get _child => KeyedSubtree(key: _childKey, child: widget.child);

  /// The native bar is in use: supported here and not turned off by [NativeTabBarScaffold.native].
  bool get _usesNative => NativeTabBar.isSupported && widget.native;

  @override
  void initState() {
    super.initState();
    if (_usesNative) _attach();
  }

  void _attach() {
    _owner = this;
    _subscription ??= NativeTabBar.onSelect.listen((index) {
      if (identical(_owner, this) && widget.native) widget.onSelect(index);
    });
    _configure();
    _covered = NativeTabBar.covers.value > 0;
    if (widget.hidden || _covered || widget.standIn) NativeTabBar.setHidden(true, animated: false);
    if (widget.dimmed) NativeTabBar.setDimmed(true);
  }

  void _detach() {
    if (!identical(_owner, this)) return;
    _owner = null;
    NativeTabBar.dispose();
  }

  @override
  void didUpdateWidget(NativeTabBarScaffold old) {
    super.didUpdateWidget(old);
    if (!NativeTabBar.isSupported) return;
    if (old.native != widget.native) {
      widget.native ? _attach() : _detach();
      return;
    }
    if (!widget.native) return;
    if (!listEquals(old.items, widget.items) || old.tint != widget.tint || old.brightness != widget.brightness) {
      _configure();
    } else if (old.selectedIndex != widget.selectedIndex) {
      NativeTabBar.select(widget.selectedIndex);
    }
    if (old.standIn != widget.standIn && !widget.hidden && NativeTabBar.covers.value == 0) {
      // The swap is instant: the stand-in is drawn in this frame.
      NativeTabBar.setHidden(widget.standIn, animated: false);
    } else if (old.hidden != widget.hidden) {
      NativeTabBar.setHidden(widget.hidden || widget.standIn || NativeTabBar.covers.value > 0);
    }
    if (old.dimmed != widget.dimmed) NativeTabBar.setDimmed(widget.dimmed);
  }

  void _configure() => NativeTabBar.configure(
    items: widget.items,
    selectedIndex: widget.selectedIndex,
    tint: widget.tint,
    brightness: widget.brightness,
  );

  @override
  void dispose() {
    _subscription?.cancel();
    if (NativeTabBar.isSupported) _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: NativeTabBar.covers,
      builder: (context, covers, _) => _usesNative ? _native(context, covers > 0) : _fallback(context, covers > 0),
    );
  }

  bool _covered = false;

  Widget _native(BuildContext context, bool covered) {
    if (covered != _covered) {
      _covered = covered;
      final hide = widget.hidden || covered || widget.standIn;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) NativeTabBar.setHidden(hide);
      });
    }
    final standIn = widget.standIn && !widget.hidden && !covered && widget.fallbackInset != null;
    return ValueListenableBuilder<NativeTabBarInsets>(
      valueListenable: NativeTabBar.insets,
      builder: (context, insets, child) {
        // One shape either way, so the swap keeps the content's state. A plain alignment: no Directionality needed.
        return Stack(
          alignment: Alignment.topLeft,
          children: [
            Positioned.fill(child: _withInset(context, insets.bottom, child!)),
            if (standIn) Positioned(left: 0, right: 0, bottom: 0, child: widget.fallbackBar),
          ],
        );
      },
      child: _child,
    );
  }

  Widget _fallback(BuildContext context, bool covered) {
    final inset = widget.fallbackInset;
    if (inset == null) {
      return Column(children: [Expanded(child: _child), if (!widget.hidden && !covered) widget.fallbackBar]);
    }
    final shown = !widget.hidden && !covered;
    final bottom = shown ? inset(MediaQuery.viewPaddingOf(context)) : 0.0;
    return Stack(
      children: [
        Positioned.fill(child: _withInset(context, bottom, _child)),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: IgnorePointer(
            ignoring: !shown,
            child: AnimatedSlide(
              offset: shown ? Offset.zero : const Offset(0, 1.6),
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInOut,
              child: widget.fallbackBar,
            ),
          ),
        ),
      ],
    );
  }

  /// [child] with [bottom] (the bar's inset) as its bottom padding when larger than the screen's own.
  static Widget _withInset(BuildContext context, double bottom, Widget child) {
    final media = MediaQuery.of(context);
    double grow(double value) => value > bottom ? value : bottom;
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(bottom: grow(media.padding.bottom)),
        viewPadding: media.viewPadding.copyWith(bottom: grow(media.viewPadding.bottom)),
      ),
      child: child,
    );
  }
}

/// Hides the tab bar while it is mounted: for full-screen flows drawn over the shell rather than pushed as routes
/// (onboarding, the app lock, the launch animation). On iOS the bar is a UIKit view above all of Flutter, so
/// anything that must cover it has to hide it.
class NativeTabBarCover extends StatefulWidget {
  const NativeTabBarCover({super.key, required this.child, this.active = true});

  final Widget child;

  /// False lets the bar show again without unmounting [child].
  final bool active;

  @override
  State<NativeTabBarCover> createState() => _NativeTabBarCoverState();
}

class _NativeTabBarCoverState extends State<NativeTabBarCover> {
  bool _counted = false;

  void _sync(bool active) {
    if (active == _counted) return;
    _counted = active;
    // Counted after the frame: the scaffold rebuilds from the notifier, which must not happen during this build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      NativeTabBar.covers.value += active ? 1 : -1;
    });
  }

  @override
  void initState() {
    super.initState();
    _sync(widget.active);
  }

  @override
  void didUpdateWidget(NativeTabBarCover old) {
    super.didUpdateWidget(old);
    _sync(widget.active);
  }

  @override
  void dispose() {
    _sync(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
