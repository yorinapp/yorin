import 'dom.dart';
import 'html_parser.dart';
import 'selector.dart';

/// Parsed elements handed to scripts as integer handles, behind the SDK's `HostElement` (Android's `JsHtmlHandles`):
/// the engine can't hold Dart objects, so the shim keeps the handle and calls back with an operation name.
class HtmlHandles {
  final _elements = <int, HtmlElement>{};
  var _next = 0;

  int parse(String html, String baseUri) => _add(parseHtml(html, baseUri: baseUri));

  /// Runs element operation [op]; element results are handles, -1 when there is none.
  Object call(String op, int handle, String? arg) {
    final element = _elements[handle] ?? (throw StateError('This HTML element is no longer available'));
    final a = arg ?? '';
    return switch (op) {
      'select' => [for (final e in select(element, a)) _add(e)],
      'selectFirst' => _addOrNone(selectFirst(element, a)),
      'text' => element.text(),
      'ownText' => element.ownText(),
      'wholeText' => element.wholeText(),
      'html' => element.html(),
      'outerHtml' => element.outerHtml(),
      'attr' => element.attr(a),
      'hasAttr' => element.hasAttr(a),
      'absUrl' => element.absUrl(a),
      'tagName' => element.tag,
      'id' => element.id,
      'hasClass' => element.hasClass(a),
      'data' => element.data(),
      'val' => element.val(),
      'parent' => _addOrNone(element.parent),
      'children' => [for (final e in element.children) _add(e)],
      'nextElementSibling' => _addOrNone(element.nextElementSibling),
      'previousElementSibling' => _addOrNone(element.previousElementSibling),
      'location' => element.document?.location ?? element.baseUri,
      _ => throw ArgumentError('Unknown HTML operation $op'),
    };
  }

  /// Handles only live while a call runs: scripts don't keep parsed pages between calls.
  void clear() => _elements.clear();

  int get length => _elements.length;

  int _addOrNone(HtmlElement? element) => element == null ? -1 : _add(element);

  int _add(HtmlElement element) {
    final handle = _next++;
    _elements[handle] = element;
    return handle;
  }
}
