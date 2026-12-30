import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// One element of a native menu: an action, an inline section, or a submenu.
@immutable
sealed class NativeMenuElement {
  const NativeMenuElement();
}

/// A row (`UIAction`): [title], an optional [subtitle] under it, an SF Symbol [symbol] on the leading side, a check
/// when [checked] (`state = .on`), red when [destructive], greyed when [disabled].
class NativeMenuAction extends NativeMenuElement {
  const NativeMenuAction({
    required this.title,
    required this.onSelected,
    this.subtitle,
    this.symbol,
    this.checked = false,
    this.destructive = false,
    this.disabled = false,
  });

  final String title;
  final String? subtitle;
  final String? symbol;
  final bool checked;
  final bool destructive;
  final bool disabled;
  final VoidCallback onSelected;
}

/// A group of rows with a divider around it (`UIMenu(options: .displayInline)`), with an optional small [title]
/// over it, as SwiftUI's `Section("Sort by") { … }` inside a `Menu`.
class NativeMenuSection extends NativeMenuElement {
  const NativeMenuSection({this.title, required this.children});
  final String? title;
  final List<NativeMenuElement> children;
}

/// A nested menu (`UIMenu`), as SwiftUI's `Menu` inside a `Menu`: a row that opens [children].
class NativeSubmenu extends NativeMenuElement {
  const NativeSubmenu({required this.title, required this.children, this.symbol, this.subtitle});
  final String title;
  final String? subtitle;
  final String? symbol;
  final List<NativeMenuElement> children;
}

/// The system's own pull-down and context menus (`UIMenu`, Liquid Glass on iOS 26), presented over the Flutter view
/// from a rectangle of it. iOS only: elsewhere [isSupported] is false and the callers draw their own menu.
///
/// The menu is attached to a transparent UIKit view placed exactly over [anchor] (global logical coordinates, which
/// are UIKit points), so it opens from there like a SwiftUI `Menu` or `.contextMenu` would from the tapped view.
abstract final class NativeMenu {
  static const _channel = MethodChannel('yorin_native_chrome/menu');
  static final _open = <int, _OpenMenu>{};
  static var _token = 0;
  static var _listening = false;

  /// Turns the native path off in tests and captures (the Flutter menu is drawn instead).
  @visibleForTesting
  static bool debugForceFallback = false;

  /// True on iOS.
  static bool get isSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS && !debugForceFallback;

  /// Shows a pull-down menu from [anchor] (a SwiftUI `Menu`). Completes when the menu is gone: true once it was
  /// shown, false when it could not be (then show a Flutter menu instead). A chosen action's callback runs as soon as it
  /// is tapped, while the menu closes.
  /// [iconTint] draws the rows' symbols in that colour (SwiftUI's `.tint` on a `Menu`); destructive and disabled rows
  /// keep the system's colours. Null keeps the system's label colour.
  static Future<bool> show({required Rect anchor, required List<NativeMenuElement> items, String? title, Color? iconTint}) =>
      _present('show', anchor, items, title: title, extra: {'iconTint': iconTint?.toARGB32()});

  /// Shows a context menu from [anchor] (SwiftUI `.contextMenu`): [preview] (PNG bytes of the pressed view at the
  /// screen's scale) is lifted out of the page, the page blurs, and the menu opens beside it. [cornerRadius] rounds
  /// the lifted preview. Completes when it is dismissed; false when it could not be shown.
  static Future<bool> showContextMenu({
    required Rect anchor,
    required List<NativeMenuElement> items,
    Uint8List? preview,
    double cornerRadius = 12,
    String? title,
    Color? iconTint,
    Offset? location,
  }) => _present(
        'showContextMenu',
        anchor,
        items,
        title: title,
        extra: {
          'preview': preview,
          'cornerRadius': cornerRadius,
          'iconTint': iconTint?.toARGB32(),
          // Where the press began inside [anchor]: UIKit lines the menu up with that side. Null presses its centre.
          if (location != null) 'location': {'x': location.dx, 'y': location.dy},
        },
      );

  static Future<bool> _present(
    String method,
    Rect anchor,
    List<NativeMenuElement> items, {
    String? title,
    Map<String, Object?> extra = const {},
  }) async {
    if (!isSupported || items.isEmpty) return false;
    _listen();
    final token = ++_token;
    final actions = <String, VoidCallback>{};
    final encoded = _encodeAll(items, actions);
    final open = _OpenMenu(actions);
    _open[token] = open;
    bool shown;
    try {
      shown = await _channel.invokeMethod<bool>(method, {
            'token': token,
            'anchor': {'x': anchor.left, 'y': anchor.top, 'width': anchor.width, 'height': anchor.height},
            'title': title,
            'items': encoded,
            ...extra,
          }) ??
          false;
    } on MissingPluginException {
      shown = false;
    } on PlatformException catch (error) {
      debugPrint('native menu: $error');
      shown = false;
    }
    if (!shown) {
      _open.remove(token);
      return false;
    }
    await open.closed.future;
    return true;
  }

  static List<Map<String, Object?>> _encodeAll(List<NativeMenuElement> items, Map<String, VoidCallback> actions) =>
      [for (final item in items) _encode(item, actions)];

  static Map<String, Object?> _encode(NativeMenuElement item, Map<String, VoidCallback> actions) {
    switch (item) {
      case NativeMenuAction():
        final id = '${actions.length}';
        actions[id] = item.onSelected;
        return {
          'type': 'action',
          'id': id,
          'title': item.title,
          'subtitle': item.subtitle,
          'symbol': item.symbol,
          'checked': item.checked,
          'destructive': item.destructive,
          'disabled': item.disabled,
        };
      case NativeMenuSection():
        return {'type': 'section', 'title': item.title, 'children': _encodeAll(item.children, actions)};
      case NativeSubmenu():
        return {
          'type': 'submenu',
          'title': item.title,
          'subtitle': item.subtitle,
          'symbol': item.symbol,
          'children': _encodeAll(item.children, actions),
        };
    }
  }

  static void _listen() {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      final args = (call.arguments as Map?)?.cast<String, Object?>() ?? const {};
      final open = _open[args['token']];
      if (open == null) return;
      switch (call.method) {
        case 'onAction':
          open.actions[args['id']]?.call();
        case 'onDismiss':
          _open.remove(args['token']);
          open.finish();
      }
    });
  }
}

class _OpenMenu {
  _OpenMenu(this.actions);
  final Map<String, VoidCallback> actions;
  final closed = Completer<void>();

  void finish() {
    if (!closed.isCompleted) closed.complete();
  }
}
