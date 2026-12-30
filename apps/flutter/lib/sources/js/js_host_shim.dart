import 'dart:convert';

import 'js_models.dart';

/// Builds `__host` (host API level [jsHostApiLevel], `sdk/src/host.ts` of the extensions repo) for the extension with
/// [token], on top of the engine's `__yorinNative`. The same surface as the Android shim in `JsRuntime.kt`: HTML
/// elements are integer handles, and callbacks wait here until Dart delivers their result.
String hostShim(String token) => '''
(function (token) {
  "use strict";
  var n = function (op) { return __yorinNative(token, op, Array.prototype.slice.call(arguments, 1)); };
  var waiting = new Map();
  var nextRequest = 1;
  function HostElement(handle) { this.handle = handle; }
  var wrap = function (handle) { return handle < 0 ? null : new HostElement(handle); };
  var html = function (op, handle, arg) { return n("html", op, handle, arg === undefined ? null : arg); };
  var list = function (handles) { return handles.map(function (h) { return new HostElement(h); }); };
  HostElement.prototype = {
    select: function (css) { return list(html("select", this.handle, css)); },
    selectFirst: function (css) { return wrap(html("selectFirst", this.handle, css)); },
    text: function () { return html("text", this.handle); },
    ownText: function () { return html("ownText", this.handle); },
    wholeText: function () { return html("wholeText", this.handle); },
    html: function () { return html("html", this.handle); },
    outerHtml: function () { return html("outerHtml", this.handle); },
    attr: function (name) { return html("attr", this.handle, name); },
    hasAttr: function (name) { return html("hasAttr", this.handle, name); },
    absUrl: function (name) { return html("absUrl", this.handle, name); },
    tagName: function () { return html("tagName", this.handle); },
    id: function () { return html("id", this.handle); },
    hasClass: function (name) { return html("hasClass", this.handle, name); },
    data: function () { return html("data", this.handle); },
    val: function () { return html("val", this.handle); },
    parent: function () { return wrap(html("parent", this.handle)); },
    children: function () { return list(html("children", this.handle)); },
    nextElementSibling: function () { return wrap(html("nextElementSibling", this.handle)); },
    previousElementSibling: function () { return wrap(html("previousElementSibling", this.handle)); },
    location: function () { return html("location", this.handle); },
  };
  var request = function (op) {
    return function (payload, callback) {
      var id = nextRequest++;
      waiting.set(id, callback);
      try {
        n(op, id, payload);
      } catch (e) {
        waiting.delete(id);
        callback(String(e && e.message ? e.message : e), null);
      }
    };
  };
  var timers = new Map();
  var nextTimer = 1;
  var host = Object.freeze({
    setTimer: function (ms, fn) { var id = nextTimer++; timers.set(id, fn); n("setTimer", id, Number(ms) || 0); return id; },
    clearTimer: function (id) { if (timers.delete(id)) n("clearTimer", id); },
    apiLevel: $jsHostApiLevel,
    http: request("http"),
    webview: request("webview"),
    parseHtml: function (html, baseUri) { return new HostElement(n("parseHtml", String(html), String(baseUri || ""))); },
    prefGet: function (source, key) { return n("prefGet", source, key); },
    prefSet: function (source, key, json) { n("prefSet", source, key, json); },
    evaluate: function (script) { return n("evaluate", String(script)); },
    md5: function (text) { return n("md5", String(text)); },
    sha256: function (text) { return n("sha256", String(text)); },
    base64Encode: function (text) { return n("base64Encode", String(text)); },
    base64Decode: function (text) { return n("base64Decode", String(text)); },
    log: function (level, message) { n("log", String(level), String(message)); },
  });
  __yorinHosts[token] = {
    host: host,
    extension: null,
    deliver: function (id, error, result) {
      var callback = waiting.get(id);
      waiting.delete(id);
      if (callback) callback(error, result);
    },
    fire: function (id) {
      var fn = timers.get(id);
      timers.delete(id);
      if (fn) fn();
    },
    invoke: function (call, index, method, args) {
      this.extension.default.invoke(index, method, args, function (error, result) {
        n("complete", call, error === undefined ? null : error, result === undefined ? null : result);
      });
    },
  };
})(${jsonEncode(token)});
''';

/// Evaluates the extension [script] in a function scope whose `__host` is this extension's, so extensions sharing an
/// engine stay apart, and keeps the `__extension` it defines. A leading `"use strict"` stays the scope's directive.
/// The evaluation's value is `undefined`: QuickJS would otherwise convert the whole extension object to Dart, and the
/// function references that holds are never freed, which leaks them when the runtime closes.
String loadScript(String token, String script) => '''
__yorinHosts[${jsonEncode(token)}].extension = (function (__host) {
$script
;return typeof __extension === "undefined" ? null : __extension;
})(__yorinHosts[${jsonEncode(token)}].host);
void 0;
''';
