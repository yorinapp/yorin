// Yorin source shim: Paperback extensions, 0.9 and 0.8 (shim 1).
//
// Loaded into a manga JS source context after shim-base.js, the novel runtime's vendor.js (cheerio,
// for 0.8 sources, which get it from the app) and manga-base.js. The host then calls
// `__paperbackShim.load(entryJSON, codeText)`: `entry` is `{source, builtWith, repoUrl}` (one item of
// the repository's versioning.json `sources`, its `builtWith`, and the repository address), `code`
// is the bundle (0.9: `<repo>/<id>/index.js`; 0.8: `<repo>/<id>/source.js`). That sets
// `__extension.default`, so the source runs through the existing manga loader (manga-base.js).
//
// - 0.9 (`@paperback/types` 1.0 alphas): the `Application` global (requests, interceptors, state,
//   selectors, discover sections, executeInWebView), the extension object from the `source` bundle.
// - 0.8: the `App` global (createX builders, request manager, state manager, DUI forms), the
//   `Sources` bundle with `<Id>` (a class built with cheerio) and `<Id>Info`.
//
// Written fresh for Yorin from Paperback's published MIT types (`@paperback/types` 1.0.0-alpha and
// 0.8). No Paperback app code is copied. Every app bundles this exact file and checks its SHA-256.
(function (g) {
  "use strict";

  var SHIM = "paperback";
  var SHIM_VERSION = 1;
  var B = g.__shimBase;
  var M = g.__mangaShim;
  if (!B || !M) throw new Error("paperback shim: load shim-base.js and manga-base.js first");
  var str = B.str;
  var F = B.forms;
  var UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1";

  function hasOwn(o, k) {
    return Object.prototype.hasOwnProperty.call(o, k);
  }

  function message(e) {
    return e && e.message ? e.message : str(e);
  }

  // ── Bytes ────────────────────────────────────────────────────────────────

  function toBuffer(text) {
    var b = B.utf8Encode(text);
    return b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength);
  }

  function bytesBuffer(b) {
    return b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength);
  }

  var B64_INDEX = (function () {
    var t = new Int16Array(256).fill(-1);
    var abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    for (var i = 0; i < abc.length; i++) t[abc.charCodeAt(i)] = i;
    t[45] = 62; // -
    t[95] = 63; // _
    return t;
  })();

  // The host's base64 body → bytes (a table, not shim-base's per-character search: pages can be large).
  function decodeBase64(text) {
    var s = str(text);
    var out = new Uint8Array(Math.floor((s.length * 3) / 4) + 3);
    var n = 0;
    var buffer = 0;
    var bits = 0;
    for (var i = 0; i < s.length; i++) {
      var c = s.charCodeAt(i);
      var v = c < 256 ? B64_INDEX[c] : -1;
      if (v < 0) continue; // padding, line breaks
      buffer = ((buffer << 6) | v) & 0xffffff;
      bits += 6;
      if (bits >= 8) {
        bits -= 8;
        out[n++] = (buffer >> bits) & 255;
      }
    }
    return out.subarray(0, n);
  }

  function charsetOf(headers) {
    var ct = "";
    for (var k in headers || {}) if (hasOwn(headers, k) && k.toLowerCase() === "content-type") ct = str(headers[k]);
    var m = /charset\s*=\s*"?([^";\s]+)/i.exec(ct);
    return m ? m[1].toLowerCase() : "utf-8";
  }

  // Bytes → text in the answer's charset (UTF-8 unless the Content-Type names another), as the app reads it.
  function decodeText(bytes, charset) {
    var cs = str(charset || "utf-8").toLowerCase();
    var utf8 = cs === "utf-8" || cs === "utf8";
    if (typeof g.TextDecoder === "function") {
      try {
        return new g.TextDecoder(utf8 ? "utf-8" : cs).decode(bytes);
      } catch (e) {
        // an encoding this engine does not know: fall through
      }
    }
    if (!utf8 && /^(iso-8859-1|latin1|us-ascii|ascii|windows-1252|cp1252)$/.test(cs)) {
      var parts = [];
      for (var i = 0; i < bytes.length; i += 8192) parts.push(String.fromCharCode.apply(null, bytes.subarray(i, i + 8192)));
      return parts.join("");
    }
    return utf8Text(bytes);
  }

  // UTF-8 → text in chunks (fast on large pages); a broken sequence becomes U+FFFD, as hosts decode it.
  function utf8Text(b) {
    var parts = [];
    var units = [];
    var i = 0;
    while (i < b.length) {
      var c = b[i];
      var need = c < 0x80 ? 0 : c >= 0xc2 && c < 0xe0 ? 1 : c >= 0xe0 && c < 0xf0 ? 2 : c >= 0xf0 && c < 0xf5 ? 3 : -1;
      var cp = need === 0 ? c : need === 1 ? c & 31 : need === 2 ? c & 15 : c & 7;
      var ok = need >= 0;
      var good = 0;
      for (var j = 1; ok && j <= need; j++) {
        var x = i + j < b.length ? b[i + j] : -1;
        if (x < 0 || (x & 0xc0) !== 0x80) ok = false;
        else {
          cp = (cp << 6) | (x & 63);
          good++;
        }
      }
      if (ok && ((need === 2 && (cp < 0x800 || (cp >= 0xd800 && cp < 0xe000))) || (need === 3 && (cp < 0x10000 || cp > 0x10ffff)))) {
        ok = false;
        good = 0;
      }
      if (!ok) {
        units.push(0xfffd);
        i += 1 + good;
      } else {
        if (cp >= 0x10000) {
          cp -= 0x10000;
          units.push(0xd800 + (cp >> 10), 0xdc00 + (cp & 1023));
        } else units.push(cp);
        i += need + 1;
      }
      if (units.length >= 8192) {
        parts.push(String.fromCharCode.apply(null, units));
        units = [];
      }
    }
    if (units.length) parts.push(String.fromCharCode.apply(null, units));
    return parts.join("");
  }

  function fromBuffer(buf) {
    if (typeof buf === "string") return buf;
    if (buf instanceof ArrayBuffer) return B.utf8Decode(new Uint8Array(buf));
    if (buf && buf.buffer instanceof ArrayBuffer) return B.utf8Decode(new Uint8Array(buf.buffer, buf.byteOffset, buf.byteLength));
    return str(buf);
  }

  var ENTITIES = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: "\u00a0", hellip: "\u2026", mdash: "\u2014", ndash: "\u2013", rsquo: "\u2019", lsquo: "\u2018", rdquo: "\u201d", ldquo: "\u201c", copy: "\u00a9" };

  function decodeEntities(text) {
    return str(text).replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, function (all, name) {
      if (name.charAt(0) === "#") {
        var code = name.charAt(1).toLowerCase() === "x" ? parseInt(name.slice(2), 16) : parseInt(name.slice(1), 10);
        return isFinite(code) ? String.fromCodePoint(code) : all;
      }
      return hasOwn(ENTITIES, name.toLowerCase()) ? ENTITIES[name.toLowerCase()] : all;
    });
  }

  function sleep(seconds) {
    return new Promise(function (resolve) {
      g.setTimeout(resolve, Math.max(0, Number(seconds) || 0) * 1000);
    });
  }

  function cookieHeader(cookies) {
    var parts = [];
    if (Array.isArray(cookies)) {
      for (var i = 0; i < cookies.length; i++) if (cookies[i] && cookies[i].name) parts.push(cookies[i].name + "=" + str(cookies[i].value));
    } else if (cookies && typeof cookies === "object") {
      for (var k in cookies) if (hasOwn(cookies, k)) parts.push(k + "=" + str(cookies[k]));
    }
    return parts.join("; ");
  }

  function bodyOf(body) {
    if (body === undefined || body === null) return undefined;
    if (typeof body === "string") return body;
    if (body instanceof ArrayBuffer) return { base64: B.bytesToBase64(new Uint8Array(body)) };
    if (ArrayBuffer.isView(body)) return { base64: B.bytesToBase64(new Uint8Array(body.buffer, body.byteOffset, body.byteLength)) };
    return JSON.stringify(body);
  }

  function send(url, method, headers, body, cookies) {
    var h = {};
    for (var k in headers || {}) if (hasOwn(headers, k)) h[k] = str(headers[k]);
    var c = cookieHeader(cookies);
    if (c) h.Cookie = h.Cookie ? h.Cookie + "; " + c : c;
    var b = bodyOf(body);
    lastRequestUrl = url;
    // Always bytes: an answer can be binary (protobuf APIs), which the host's text decoding would destroy.
    // `bytes` are the answer as sent, `body` its text.
    var o = { url: url, method: method || "GET", headers: h, responseType: "base64" };
    if (b && typeof b === "object") o.bodyBase64 = b.base64;
    else if (b !== undefined) o.body = b;
    return M.request(o).then(function (res) {
      var bytes = decodeBase64(res.body);
      return { status: res.status, url: res.url, headers: res.headers, bytes: bytes, body: decodeText(bytes, charsetOf(res.headers)) };
    }).catch(function (e) {
      // The host turns a Cloudflare check into a rejected request: remember which page it was.
      if (isCloudflareText(message(e))) lastCloudflare = { url: url, method: "GET", headers: {} };
      throw e;
    });
  }

  function isCloudflareText(text) {
    var lower = str(text).toLowerCase();
    return lower.indexOf("cloudflare") >= 0 || lower.indexOf("just a moment") >= 0 || lower.indexOf("cf-chl") >= 0;
  }

  function originOf(url) {
    var m = /^(https?:\/\/[^\/?#]+)/i.exec(str(url));
    return m ? m[1] : "";
  }

  // ── Selectors (0.9) ──────────────────────────────────────────────────────

  var registry = {};

  function selector(obj, key) {
    var f = function () {
      var target = obj[key];
      if (typeof target !== "function") throw new Error("selector " + str(key) + " is not a function");
      return target.apply(obj, arguments);
    };
    f.__selector = str(key);
    return f;
  }

  function callSel(sel, args) {
    if (typeof sel === "function") return Promise.resolve(sel.apply(null, args || []));
    if (typeof sel === "string" && registry[sel]) return Promise.resolve(registry[sel].apply(null, args || []));
    return Promise.resolve(undefined);
  }

  // ── Application (0.9) ────────────────────────────────────────────────────

  var interceptors = [];
  var registeredSections = [];
  var lastCloudflare = null;
  var lastShareUrl = "";
  var lastRequestUrl = "";

  function rememberShare(url) {
    if (/^https?:\/\//i.test(url)) {
      lastShareUrl = url;
      return url;
    }
    return null;
  }

  function interceptRequest(request) {
    var chain = Promise.resolve(request);
    interceptors.forEach(function (i) {
      chain = chain.then(function (r) {
        return callSel(i.request, [r]).then(function (out) {
          return out || r;
        });
      });
    });
    return chain;
  }

  function interceptResponse(request, response, data) {
    var chain = Promise.resolve(data);
    interceptors.forEach(function (i) {
      chain = chain.then(function (d) {
        return callSel(i.response, [request, response, d]).then(function (out) {
          return out === undefined ? d : out;
        });
      });
    });
    return chain;
  }

  function webviewRun(ctx) {
    var source = (ctx && ctx.source) || {};
    var inject = str(ctx && ctx.inject);
    var poll =
      "(function(){var w=window;if(w.__yorinPB!==undefined)return w.__yorinPB;if(!w.__yorinPBStarted){w.__yorinPBStarted=true;" +
      "var done=function(o){w.__yorinPB=JSON.stringify(o)};try{Promise.resolve((0,eval)(" + JSON.stringify(inject) + "))" +
      ".then(function(v){done({ok:true,value:v===undefined?null:v})},function(e){done({ok:false,error:String(e&&e.message||e)})})}" +
      "catch(e){done({ok:false,error:String(e&&e.message||e)})}}return w.__yorinPB===undefined?'':w.__yorinPB})()";
    var payload = {
      url: str(source.baseUrl),
      html: source.html === undefined ? undefined : str(source.html),
      userAgent: source.userAgent || null,
      pollScript: poll,
      timeoutMs: 30000,
      loadImages: source.loadImages === true,
    };
    return M.webview(payload).then(function (r) {
      var out = {};
      try {
        out = JSON.parse(str(r && r.result));
      } catch (e) {
        throw new Error(r && r.timedOut ? "the page did not finish in time" : "the page sent back no result");
      }
      if (!out.ok) throw new Error(out.error || "the page script failed");
      return { result: out.value, storage: { cookies: [] } };
    });
  }

  g.Application = {
    isResourceLimited: false,
    filterAdultTitles: false,
    filterMatureTitles: false,
    decodeHTMLEntities: decodeEntities,
    sleep: sleep,
    registerDiscoverSection: function (section, sel) {
      registeredSections = registeredSections.filter(function (s) { return s.section.id !== section.id; });
      registeredSections.push({ section: section, selector: sel });
    },
    unregisterDiscoverSection: function (id) {
      registeredSections = registeredSections.filter(function (s) { return s.section.id !== id; });
    },
    registeredDiscoverSections: function () {
      return registeredSections.map(function (s) { return s.section; });
    },
    invalidateDiscoverSections: function () {},
    registerInterceptor: function (id, request, response) {
      interceptors = interceptors.filter(function (i) { return i.id !== id; });
      interceptors.push({ id: id, request: request, response: response });
    },
    unregisterInterceptor: function (id) {
      interceptors = interceptors.filter(function (i) { return i.id !== id; });
    },
    setRedirectHandler: function () {},
    getDefaultUserAgent: function () {
      return Promise.resolve(UA);
    },
    scheduleRequest: function (request) {
      return interceptRequest(request).then(function (r) {
        return send(str(r.url), str(r.method || "GET").toUpperCase(), r.headers, r.body, r.cookies).then(function (res) {
          var headers = res.headers || {};
          var response = {
            url: res.url,
            headers: headers,
            status: res.status,
            mimeType: str(headers["content-type"] || headers["Content-Type"]).split(";")[0] || undefined,
            cookies: [],
          };
          return interceptResponse(r, response, bytesBuffer(res.bytes)).then(function (data) {
            return [response, data];
          });
        });
      });
    },
    arrayBufferToUTF8String: fromBuffer,
    arrayBufferToASCIIString: function (buf) {
      var b = new Uint8Array(buf instanceof ArrayBuffer ? buf : toBuffer(str(buf)));
      var out = "";
      for (var i = 0; i < b.length; i++) out += String.fromCharCode(b[i] & 127);
      return out;
    },
    arrayBufferToUTF16String: function (buf) {
      var b = new Uint8Array(buf instanceof ArrayBuffer ? buf : toBuffer(str(buf)));
      var out = "";
      for (var i = 0; i + 1 < b.length; i += 2) out += String.fromCharCode(b[i] | (b[i + 1] << 8));
      return out;
    },
    base64Encode: function (value) {
      if (value instanceof ArrayBuffer) return toBuffer(B.bytesToBase64(new Uint8Array(value)));
      return B.bytesToBase64(B.utf8Encode(value));
    },
    base64Decode: function (value) {
      if (value instanceof ArrayBuffer) {
        var bytes = B.base64ToBytes(fromBuffer(value));
        return bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      }
      return B.utf8Decode(B.base64ToBytes(value));
    },
    crypto_md5Hash: function (value) {
      if (!g.__host || typeof g.__host.md5 !== "function") throw new Error("this app has no md5 for sources");
      return str(g.__host.md5(fromBuffer(value)));
    },
    getState: function (key) {
      return M.stateGet("pb." + str(key));
    },
    setState: function (value, key) {
      M.stateSet("pb." + str(key), value);
    },
    getSecureState: function (key) {
      return M.stateGet("pbsecure." + str(key));
    },
    setSecureState: function (value, key) {
      M.stateSet("pbsecure." + str(key), value);
    },
    resetAllState: function () {},
    executeInWebView: webviewRun,
    formDidChange: function () {},
    SelectorRegistry: {
      registerSelector: function (id, obj, key) {
        registry[str(id)] = selector(obj, key);
      },
      unregisterSelector: function (id) {
        delete registry[str(id)];
      },
      selector: function (id) {
        return typeof id === "function" ? id : registry[str(id)];
      },
    },
    Selector: selector,
  };

  // ── App (0.8) ────────────────────────────────────────────────────────────

  function tagged(kind) {
    return function (info) {
      var o = {};
      for (var k in info || {}) if (hasOwn(info, k)) o[k] = info[k];
      o.__kind = kind;
      return o;
    };
  }

  var APP_KINDS = [
    "SourceManga", "MangaInfo", "Chapter", "ChapterDetails", "PartialSourceManga", "PagedResults", "HomeSection",
    "Tag", "TagSection", "Cookie", "MangaProgress", "SearchField", "MangaUpdates", "IconText", "DUIHeader",
    "DUIMultilineLabel", "DUIOAuthButton", "DUILabel", "DUISwitch", "DUIStepper", "DUINavigationButton",
    "DUISecureInputField", "DUIButton", "DUIInputField", "DUILink", "DUISelect", "DUIForm", "DUIBinding", "DUISection",
    "Request",
  ];

  function state8(prefix) {
    return {
      store: function (key, value) {
        M.stateSet(prefix + str(key), value);
        return Promise.resolve();
      },
      retrieve: function (key) {
        return Promise.resolve(M.stateGet(prefix + str(key)));
      },
    };
  }

  var App = {};
  APP_KINDS.forEach(function (k) {
    App["create" + k] = tagged(k);
  });
  App.createRequest = function (info) {
    var o = tagged("Request")(info);
    if (!o.headers) o.headers = {};
    if (!o.cookies) o.cookies = [];
    return o;
  };
  App.createRequestObject = App.createRequest;
  // 0.8 RawData and ByteArray are both the bytes here (Uint8Array).
  App.createRawData = function (bytes) {
    if (bytes instanceof Uint8Array) return bytes;
    if (bytes instanceof ArrayBuffer) return new Uint8Array(bytes);
    return new Uint8Array(bytes || []);
  };
  App.createByteArray = App.createRawData;
  App.createSourceStateManager = function () {
    var s = state8("pb8.");
    s.keychain = state8("pb8secure.");
    return s;
  };
  App.createRequestManager = function (info) {
    var i = info || {};
    return {
      interceptor: i.interceptor,
      requestsPerSecond: Number(i.requestsPerSecond) || 0,
      requestTimeout: Number(i.requestTimeout) || 20000,
      getDefaultUserAgent: function () {
        return Promise.resolve(UA);
      },
      schedule: function (request) {
        var before = i.interceptor && typeof i.interceptor.interceptRequest === "function" ? Promise.resolve(i.interceptor.interceptRequest(request)) : Promise.resolve(request);
        return before.then(function (r) {
          var url = str(r.url) + (r.param ? str(r.param) : "");
          return send(url, str(r.method || "GET").toUpperCase(), r.headers, r.data, r.cookies).then(function (res) {
            // `rawData` is the answer's bytes (a Uint8Array, the 0.8 RawData) for binary APIs.
            var response = { data: res.body, rawData: res.bytes, status: res.status, headers: res.headers || {}, request: r };
            return i.interceptor && typeof i.interceptor.interceptResponse === "function" ? i.interceptor.interceptResponse(response) : response;
          });
        });
      },
    };
  };
  if (typeof Proxy !== "undefined") {
    App = new Proxy(App, {
      get: function (target, name) {
        if (name in target) return target[name];
        if (typeof name === "string" && name.slice(0, 6) === "create") return tagged(name.slice(6));
        return undefined;
      },
    });
  }
  g.App = App;

  // ── Shared adapter pieces ────────────────────────────────────────────────

  function lang(entry, info) {
    return B.langCode((entry && (entry.language || entry.lang)) || (info && info.language) || "en");
  }

  function cursorPager() {
    var cursors = {};
    return function (key, page, run) {
      var c = cursors[key] || (cursors[key] = {});
      if (page > 1 && !hasOwn(c, page)) return Promise.resolve({ items: [], hasNext: false });
      return Promise.resolve(run(page > 1 ? c[page] : undefined)).then(function (r) {
        var hasNext = r.metadata !== undefined && r.metadata !== null && r.items.length > 0;
        if (hasNext) c[page + 1] = r.metadata;
        else delete c[page + 1];
        return { items: r.items, hasNext: hasNext };
      });
    };
  }

  var POPULAR = /popular|trending|top|hot|featured/i;
  var LATEST = /latest|update|recent|new/i;

  function pick(sections, re, fallbackFirst, exclude) {
    var usable = sections.filter(function (s) { return !exclude || !exclude(s); });
    for (var i = 0; i < usable.length; i++) if (re.test(str(usable[i].id)) || re.test(str(usable[i].title))) return usable[i];
    return fallbackFirst ? usable[0] || null : null;
  }

  // ── 0.9 ──────────────────────────────────────────────────────────────────

  function findExtension(bundle, id) {
    function usable(v) {
      if (!v) return null;
      if (typeof v === "object" && typeof v.getMangaDetails === "function") return v;
      if (typeof v === "function" && v.prototype && typeof v.prototype.getMangaDetails === "function") return new v();
      return null;
    }
    var direct = usable(bundle);
    if (direct) return direct;
    if (!bundle || typeof bundle !== "object") return null;
    if (id && usable(bundle[id])) return usable(bundle[id]);
    for (var k in bundle) {
      var u = usable(bundle[k]);
      if (u) return u;
    }
    if (bundle["default"]) return findExtension(bundle["default"], id);
    return null;
  }

  function mapForm09(form, prefix, depth, sections, title) {
    var list;
    try {
      list = form && typeof form.getSections === "function" ? form.getSections() : [];
    } catch (e) {
      sections.push(F.section(title, [F.unsupported((prefix || "") + "error", "This settings page failed: " + message(e))]));
      return;
    }
    (list || []).forEach(function (s) {
      var rows = [];
      var nested = [];
      (s.items || []).forEach(function (r) {
        if (!r || r.isHidden) return;
        var key = (prefix || "") + str(r.id);
        var t = str(r.title);
        var row;
        if (r.type === "toggleRow") {
          row = F.toggle(key, t, r.value, r.subtitle);
          row.set = function (v) { return callSel(r.onValueChange, [v]); };
        } else if (r.type === "inputRow") {
          row = F.text(key, t, r.value, r.isSecureEntry === true);
          row.set = function (v) { return callSel(r.onValueChange, [v]); };
        } else if (r.type === "stepperRow") {
          row = F.stepper(key, t, r.value, r.minValue, r.maxValue, r.stepValue, r.subtitle);
          row.set = function (v) { return callSel(r.onValueChange, [v]); };
        } else if (r.type === "menuRow" && r.value !== undefined) {
          row = F.select(key, t, r.value, r.items, r.subtitle);
          row.set = function (v) { return callSel(r.onSelect, [v]); };
        } else if (r.type === "navigationRow" && r.form && r.form.params && Array.isArray(r.form.params.value)) {
          var p = r.form.params;
          var opts = p.items || p.options || [];
          if (Number(p.maxItemCount) === 1) {
            row = F.select(key, t, p.value[0], opts, r.subtitle);
            row.set = function (v) { return callSel(p.onValueChange, [[v]]); };
          } else {
            row = F.multiSelect(key, t, p.value, opts, p.minItemCount, p.maxItemCount, r.subtitle);
            row.set = function (v) { return callSel(p.onValueChange, [v]); };
          }
        } else if (r.type === "navigationRow" && r.form && typeof r.form.getSections === "function" && !(r.form.params && r.form.params.allowExclusion !== undefined) && depth < 3) {
          nested.push({ form: r.form, prefix: key + "/", title: t });
          return;
        } else if (r.type === "labelRow") {
          var v = r.value && typeof r.value === "object" ? r.value.text || "" : r.value;
          row = F.label(key, t, v, r.subtitle);
        } else {
          row = F.unsupported(key, t);
        }
        rows.push(row);
      });
      if (rows.length) sections.push(F.section(s.header || title, rows, s.footer));
      nested.forEach(function (n) {
        mapForm09(n.form, n.prefix, depth + 1, sections, n.title);
      });
    });
  }

  function adapter09(ext, entry, repoUrl) {
    var src = entry || {};
    var mangaCache = {};
    var chapterCache = {};
    var sortOptions = null;
    var page = cursorPager();
    var discover = null;
    var settings = null;

    function sections() {
      if (!discover) {
        discover = Promise.resolve(typeof ext.getDiscoverSections === "function" ? ext.getDiscoverSections() : []).then(function (list) {
          var all = (list || []).slice();
          registeredSections.forEach(function (r) {
            if (!all.some(function (s) { return s.id === r.section.id; })) all.push(r.section);
          });
          return all;
        });
      }
      return discover;
    }

    function items(list) {
      return (list || [])
        .filter(function (i) { return i && i.mangaId !== undefined; })
        .map(function (i) { return { id: str(i.mangaId), title: str(i.title), cover: i.imageUrl ? str(i.imageUrl) : null }; });
    }

    function sectionList(which, re, first) {
      return function (n) {
        return sections().then(function (all) {
          var s = which === "latest"
            ? all.filter(function (x) { return x.type === 3; })[0] || pick(all, re, false, function (x) { return x.type === 4; })
            : pick(all, re, first, function (x) { return x.type === 4 || x.type === 3; });
          if (!s) {
            if (which === "popular" && typeof ext.getSearchResults === "function") return search(n, "", []);
            throw new Error(which === "latest" ? "This source has no Latest list" : "This source has no Popular list; search it instead");
          }
          var reg = registeredSections.filter(function (r) { return r.section.id === s.id && r.selector; })[0];
          return page("section:" + s.id, n, function (metadata) {
            var run = reg ? callSel(reg.selector, [s, metadata]) : Promise.resolve(ext.getDiscoverSectionItems(s, metadata));
            return run.then(function (r) {
              return { items: items(r && r.items), metadata: r ? r.metadata : undefined };
            });
          });
        });
      };
    }

    function sortingOptions() {
      if (!sortOptions) {
        sortOptions = typeof ext.getSortingOptions === "function"
          ? Promise.resolve(ext.getSortingOptions({ title: "", filters: [] })).then(function (l) { return l || []; }, function () { return []; })
          : Promise.resolve([]);
      }
      return sortOptions;
    }

    function search(n, query, filters) {
      return sortingOptions().then(function (opts) {
        var sort;
        var f = (filters || []).filter(function (x) { return x && x.type === "select" && x.name === "Sort by"; })[0];
        if (opts.length) sort = opts[f && typeof f.state === "number" ? f.state : 0];
        // 0.9 queries always carry `filters`; some sources loop over it.
        var q = { title: query, filters: [] };
        return page("search:" + query + ":" + (sort ? sort.id : ""), n, function (metadata) {
          return Promise.resolve(ext.getSearchResults(q, metadata, sort)).then(function (r) {
            return {
              items: ((r && r.items) || []).map(function (i) { return { id: str(i.mangaId), title: str(i.title), cover: i.imageUrl ? str(i.imageUrl) : null }; }),
              metadata: r ? r.metadata : undefined,
            };
          });
        });
      });
    }

    function sourceManga(id) {
      if (mangaCache[id]) return Promise.resolve(mangaCache[id]);
      return Promise.resolve(ext.getMangaDetails(id)).then(function (m) {
        mangaCache[id] = m;
        return m;
      });
    }

    var a = {
      info: {
        shim: SHIM,
        shimVersion: SHIM_VERSION,
        key: str(src.id),
        name: str(src.name || src.id),
        lang: lang(src),
        // Never the repository address: it is not the source's site (the title link and the Cloudflare page come from it).
        baseUrl: str(src.websiteBaseURL || src.website || ""),
        version: str(src.version),
        nsfw: src.contentRating === "ADULT",
      },
      ready: typeof ext.initialise === "function" ? ext.initialise() : null,
      search: search,
      filters: function () {
        return sortingOptions().then(function (opts) {
          if (!opts.length) return [];
          return [{ type: "select", name: "Sort by", values: opts.map(function (o) { return str(o.label); }), state: 0 }];
        });
      },
      details: function (id) {
        delete mangaCache[id];
        return sourceManga(id).then(function (m) {
          var i = (m && m.mangaInfo) || {};
          var genres = [];
          (i.tagGroups || []).forEach(function (t) {
            (t.tags || []).forEach(function (x) { genres.push(str(x.title)); });
          });
          return {
            title: str(i.primaryTitle),
            cover: i.thumbnailUrl ? str(i.thumbnailUrl) : null,
            author: i.author || null,
            artist: i.artist || null,
            description: i.synopsis ? str(i.synopsis) : null,
            genres: genres,
            status: B.mangaStatus(i.status),
            webUrl: i.shareUrl ? rememberShare(str(i.shareUrl)) : null,
          };
        });
      },
      chapters: function (id) {
        if (typeof ext.getChapters !== "function") throw new Error("This source has no chapters");
        return sourceManga(id).then(function (m) {
          return Promise.resolve(ext.getChapters(m)).then(function (list) {
            var all = (list || []).slice();
            if (all.length && all.every(function (c) { return typeof c.sortingIndex === "number"; })) {
              all.sort(function (x, y) { return y.sortingIndex - x.sortingIndex; });
            }
            return all.map(function (c) {
              chapterCache[M.chapterKey(id, c.chapterId)] = c;
              return {
                id: str(c.chapterId),
                number: c.chapNum,
                volume: c.volume,
                title: c.title,
                scanlator: c.version || null,
                date: c.publishDate || c.creationDate || 0,
              };
            });
          });
        });
      },
      pages: function (mangaId, chapterId) {
        var cached = chapterCache[M.chapterKey(mangaId, chapterId)];
        var chapter = cached
          ? Promise.resolve(cached)
          : sourceManga(mangaId).then(function (m) {
              return { chapterId: chapterId, sourceManga: m, langCode: "", chapNum: -1 };
            });
        return chapter.then(function (c) {
          return Promise.resolve(ext.getChapterDetails(c)).then(function (d) {
            if (d && d.type === "html") throw new Error("Text chapters from Paperback are not supported in Yorin yet");
            if (d && d.type === "file") throw new Error("File chapters (" + str(d.format) + ") from Paperback are not supported in Yorin yet");
            return ((d && d.pages) || []).map(function (u) { return { url: str(u) }; });
          });
        });
      },
      imageRequest: function (url, base) {
        return interceptRequest({ url: url, method: "GET", headers: base.headers || {} }).then(function (r) {
          return { url: str(r.url), headers: r.headers || {} };
        });
      },
      cloudflareRequest: function () {
        var r = lastCloudflare || (a.info.baseUrl ? { url: a.info.baseUrl } : lastShareUrl ? { url: originOf(lastShareUrl) } : null);
        return r && r.url ? { url: str(r.url), headers: r.headers || {} } : null;
      },
      saveCookies: function (cookies) {
        if (typeof ext.saveCloudflareBypassCookies === "function") return ext.saveCloudflareBypassCookies(cookies);
        if (typeof ext.cloudflareBypassCompleted === "function") return ext.cloudflareBypassCompleted(lastCloudflare || { url: a.info.baseUrl || originOf(lastShareUrl), method: "GET" }, cookies, {});
        return null;
      },
    };
    if (typeof ext.getDiscoverSections === "function" || typeof ext.getSearchResults === "function") a.popular = sectionList("popular", POPULAR, true);
    if (typeof ext.getDiscoverSections === "function") a.latest = sectionList("latest", LATEST, false);
    if (typeof ext.getSettingsForm === "function") {
      a.form = function () {
        if (!settings) settings = Promise.resolve(ext.getSettingsForm());
        return settings.then(function (f) {
          var out = [];
          mapForm09(f, "", 0, out, null);
          return { sections: out };
        });
      };
    }
    if (typeof ext.saveCloudflareBypassCookies !== "function" && typeof ext.cloudflareBypassCompleted !== "function") {
      delete a.cloudflareRequest;
      delete a.saveCookies;
    }
    return a;
  }

  // ── 0.8 ──────────────────────────────────────────────────────────────────

  function rows8(section, prefix, depth, out) {
    if (!section || section.isHidden) return Promise.resolve();
    return Promise.resolve(typeof section.rows === "function" ? section.rows() : section.rows || []).then(function (list) {
      var rows = [];
      var nested = [];
      var work = (list || []).map(function (r) {
        var key = (prefix || "") + str(r.id);
        var t = str(r.label || r.title || r.id);
        var k = r.__kind;
        var get = r.value && typeof r.value.get === "function" ? Promise.resolve(r.value.get()) : Promise.resolve(r.value);
        var set = function (v) {
          return r.value && typeof r.value.set === "function" ? r.value.set(v) : undefined;
        };
        if (k === "DUISwitch") return get.then(function (v) { var x = F.toggle(key, t, v); x.set = set; return x; });
        if (k === "DUIInputField" || k === "DUISecureInputField") return get.then(function (v) { var x = F.text(key, t, v, k === "DUISecureInputField"); x.set = set; return x; });
        if (k === "DUIStepper") return get.then(function (v) { var x = F.stepper(key, t, v, r.min, r.max, r.step); x.set = set; return x; });
        if (k === "DUISelect") {
          return get.then(function (v) {
            var values = Array.isArray(v) ? v : v === undefined || v === null ? [] : [v];
            var labels = (r.options || []).map(function (o) {
              return typeof r.labelResolver === "function" ? Promise.resolve(r.labelResolver(o)) : Promise.resolve(o);
            });
            return Promise.all(labels).then(function (ls) {
              var opts = (r.options || []).map(function (o, i) { return { id: str(o), title: str(ls[i]) }; });
              var x;
              if (r.allowsMultiselect) {
                x = F.multiSelect(key, t, values, opts, 0, opts.length);
                x.set = set;
              } else {
                x = F.select(key, t, values[0], opts);
                x.set = function (val) { return set([val]); };
              }
              return x;
            });
          });
        }
        if (k === "DUILabel" || k === "DUIMultilineLabel" || k === "DUILink") return F.label(key, t, r.value);
        if (k === "DUIHeader") return F.label(key, str(r.title), r.subtitle);
        if (k === "DUINavigationButton" && r.form && depth < 3) {
          nested.push({ form: r.form, prefix: key + "/", title: t });
          return null;
        }
        return F.unsupported(key, t);
      });
      return Promise.all(work).then(function (made) {
        made.forEach(function (x) { if (x) rows.push(x); });
        if (rows.length) out.push(F.section(section.header || null, rows, section.footer));
        var chain = Promise.resolve();
        nested.forEach(function (n) {
          chain = chain.then(function () {
            return Promise.resolve(typeof n.form.sections === "function" ? n.form.sections() : n.form.sections || []).then(function (secs) {
              var inner = Promise.resolve();
              (secs || []).forEach(function (s) {
                inner = inner.then(function () {
                  if (!s.header) s.header = n.title;
                  return rows8(s, n.prefix, depth + 1, out);
                });
              });
              return inner;
            });
          });
        });
        return chain;
      });
    });
  }

  function adapter08(src, infoObj, entry, repoUrl) {
    var e = entry || {};
    var info = infoObj || {};
    var page = cursorPager();
    var tags = null;
    var home = null;

    function tagSections() {
      if (!tags) {
        tags = typeof src.getSearchTags === "function" ? Promise.resolve(src.getSearchTags()).then(function (l) { return l || []; }, function () { return []; }) : Promise.resolve([]);
      }
      return tags;
    }

    function exclusion() {
      return typeof src.supportsTagExclusion === "function" ? Promise.resolve(src.supportsTagExclusion()) : Promise.resolve(false);
    }

    function partials(list) {
      return (list || []).map(function (p) {
        return { id: str(p.mangaId || p.id), title: str(p.title && typeof p.title === "object" ? p.title.text : p.title), cover: p.image ? str(p.image) : null };
      });
    }

    function homeSections() {
      if (!home) {
        home = new Promise(function (resolve, reject) {
          var found = {};
          var order = [];
          Promise.resolve(
            src.getHomePageSections(function (s) {
              if (!s) return;
              if (!found[s.id]) order.push(s.id);
              found[s.id] = s;
            })
          ).then(function () {
            resolve(order.map(function (id) { return found[id]; }));
          }, reject);
        });
      }
      return home;
    }

    function sectionList(which, re, first) {
      return function (n) {
        return homeSections().then(function (all) {
          var s = pick(all, re, first);
          if (!s) {
            if (which === "popular") return search(n, "", []);
            throw new Error("This source has no Latest list");
          }
          if (s.containsMoreItems && typeof src.getViewMoreItems === "function") {
            return page("home:" + s.id, n, function (metadata) {
              return Promise.resolve(src.getViewMoreItems(s.id, metadata)).then(function (r) {
                return { items: partials(r && r.results), metadata: r ? r.metadata : undefined };
              });
            });
          }
          return n > 1 ? { items: [], hasNext: false } : { items: partials(s.items), hasNext: false };
        });
      };
    }

    function search(n, query, filters) {
      return tagSections().then(function (sections) {
        var included = [];
        var excluded = [];
        (filters || []).forEach(function (f) {
          if (!f || f.type !== "group" || !Array.isArray(f.state)) return;
          var section = sections.filter(function (s) { return str(s.label) === f.name; })[0];
          if (!section) return;
          f.state.forEach(function (child, i) {
            var tag = section.tags[i];
            if (!tag) return;
            if (child.state === 1 || child.state === true) included.push(tag);
            else if (child.state === 2) excluded.push(tag);
          });
        });
        var request = { title: query, includedTags: included, excludedTags: excluded, parameters: {} };
        var key = "search:" + query + ":" + included.map(function (t) { return t.id; }).join(",") + ":" + excluded.map(function (t) { return t.id; }).join(",");
        return page(key, n, function (metadata) {
          return Promise.resolve(src.getSearchResults(request, metadata)).then(function (r) {
            return { items: partials(r && r.results), metadata: r ? r.metadata : undefined };
          });
        });
      });
    }

    function shareUrl08(id) {
      try {
        var u = typeof src.getMangaShareUrl === "function" ? src.getMangaShareUrl(id) : "";
        return u ? rememberShare(str(u)) : null;
      } catch (err) {
        return null;
      }
    }

    var a = {
      info: {
        shim: SHIM,
        shimVersion: SHIM_VERSION,
        key: str(e.id),
        name: str(e.name || info.name || e.id),
        lang: lang(e, info),
        baseUrl: str(e.websiteBaseURL || info.websiteBaseURL || ""),
        version: str(e.version || info.version),
        nsfw: str(e.contentRating || info.contentRating).toUpperCase() === "ADULT",
      },
      search: search,
      filters: function () {
        return Promise.all([tagSections(), exclusion()]).then(function (both) {
          return both[0].map(function (s) {
            return {
              type: "group",
              name: str(s.label),
              state: (s.tags || []).map(function (t) {
                return both[1] ? { type: "tristate", name: str(t.label), state: 0 } : { type: "checkbox", name: str(t.label), state: false };
              }),
            };
          });
        });
      },
      details: function (id) {
        return Promise.resolve(src.getMangaDetails(id)).then(function (m) {
          var i = (m && m.mangaInfo) || m || {};
          var genres = [];
          (i.tags || []).forEach(function (t) {
            (t.tags || []).forEach(function (x) { genres.push(str(x.label)); });
          });
          return {
            title: str((i.titles || [])[0]),
            cover: i.image ? str(i.image) : null,
            author: i.author || null,
            artist: i.artist || null,
            description: i.desc ? str(i.desc) : null,
            genres: genres,
            status: B.mangaStatus(i.status),
            webUrl: shareUrl08(id),
          };
        });
      },
      chapters: function (id) {
        return Promise.resolve(src.getChapters(id)).then(function (list) {
          var all = (list || []).slice();
          if (all.length && all.every(function (c) { return typeof c.sortingIndex === "number"; })) {
            all.sort(function (x, y) { return y.sortingIndex - x.sortingIndex; });
          }
          return all.map(function (c) {
            return { id: str(c.id), number: c.chapNum, volume: c.volume, title: c.name, scanlator: c.group || null, date: c.time || 0 };
          });
        });
      },
      pages: function (mangaId, chapterId) {
        return Promise.resolve(src.getChapterDetails(mangaId, chapterId)).then(function (d) {
          return ((d && d.pages) || []).map(function (u) { return { url: str(u) }; });
        });
      },
      imageRequest: function (url, base) {
        var interceptor = src.requestManager && src.requestManager.interceptor;
        if (!interceptor || typeof interceptor.interceptRequest !== "function") return base;
        return Promise.resolve(interceptor.interceptRequest(App.createRequest({ url: url, method: "GET", headers: base.headers || {} }))).then(function (r) {
          return { url: str(r.url) + (r.param ? str(r.param) : ""), headers: r.headers || {} };
        });
      },
    };
    if (typeof src.getHomePageSections === "function") {
      a.popular = sectionList("popular", POPULAR, true);
      a.latest = sectionList("latest", LATEST, false);
    } else {
      a.popular = function (n) {
        return search(n, "", []);
      };
    }
    if (typeof src.getSourceMenu === "function") {
      a.form = function () {
        return Promise.resolve(src.getSourceMenu()).then(function (menu) {
          var out = [];
          var list = Array.isArray(menu) ? menu : menu && menu.__kind === "DUIForm" ? null : [menu];
          var run = list
            ? Promise.all([]).then(function () {
                var chain = Promise.resolve();
                list.forEach(function (s) { chain = chain.then(function () { return rows8(s, "", 0, out); }); });
                return chain;
              })
            : Promise.resolve(menu.sections()).then(function (secs) {
                var chain = Promise.resolve();
                (secs || []).forEach(function (s) { chain = chain.then(function () { return rows8(s, "", 0, out); }); });
                return chain;
              });
          return run.then(function () {
            return { sections: out };
          });
        });
      };
    }
    var cf = src.getCloudflareBypassRequestAsync || src.getCloudflareBypassRequest;
    if (typeof cf === "function") {
      a.cloudflareRequest = function () {
        return Promise.resolve(cf.call(src)).then(function (r) {
          return r ? { url: str(r.url) + (r.param ? str(r.param) : ""), headers: r.headers || {} } : null;
        });
      };
    }
    return a;
  }

  // ── Loading ──────────────────────────────────────────────────────────────

  function evaluate(code, exportName) {
    // A bundle is a script: 0.9 declares `var source`, 0.8 sets `this.Sources` (or `Sources`).
    var fn = new Function(
      "exports",
      "module",
      code + "\n;return typeof " + exportName + " !== 'undefined' ? " + exportName + " : (this && this." + exportName + ");"
    );
    var module = { exports: {} };
    var out = fn.call(g, module.exports, module);
    if (out) return out;
    if (g[exportName]) return g[exportName];
    var keys = Object.keys(module.exports);
    return keys.length ? module.exports : undefined;
  }

  function version(entry) {
    var built = (entry && entry.builtWith) || {};
    var types = str(built.types || built.toolchain);
    return /^0\.[0-8]\./.test(types) ? "0.8" : types ? "0.9" : "";
  }

  g.__paperbackShim = {
    shimVersion: SHIM_VERSION,
    /** Loads one source: entry `{source, builtWith, repoUrl}`, code the bundle text. */
    load: function (entryJSON, codeText) {
      var entry = typeof entryJSON === "string" ? JSON.parse(entryJSON) : entryJSON || {};
      var src = entry.source || {};
      if (!src.id) throw new Error("paperback shim: the entry has no source id");
      var v = version(entry);
      var code = str(codeText);
      var adapter;
      if (v === "0.8" || (!v && /\bSources\b/.test(code) && !/\bvar source\b/.test(code))) {
        var bundle = evaluate(code, "Sources");
        if (!bundle) throw new Error("not a Paperback 0.8 bundle: no Sources");
        var Klass = bundle[src.id];
        if (typeof Klass !== "function") throw new Error("not a Paperback 0.8 bundle: no source class " + src.id);
        var cheerio = null;
        try {
          cheerio = M.cheerio();
        } catch (e) {
          cheerio = null;
        }
        var instance = new Klass(cheerio);
        adapter = adapter08(instance, bundle[src.id + "Info"], src, entry.repoUrl);
      } else {
        var ext = findExtension(evaluate(code, "source"), src.id);
        if (!ext) throw new Error("not a Paperback 0.9 bundle: no extension with getMangaDetails");
        adapter = adapter09(ext, src, entry.repoUrl);
      }
      adapter.info.paperback = v || "0.9";
      var wrapped = adapter;
      // A CloudflareError from a 0.9 source names the page to open; keep it for getCloudflareRequest.
      ["popular", "latest", "search", "details", "chapters", "pages", "imageRequest"].forEach(function (name) {
        var f = wrapped[name];
        if (typeof f !== "function") return;
        wrapped[name] = function () {
          return Promise.resolve(f.apply(wrapped, arguments)).catch(function (e) {
            if (e && (e.type === "cloudflareError" || e.name === "CloudflareError")) {
              // The error's own request when it carries one, else the page the source asked for last.
              lastCloudflare = e.resolutionRequest || e.request || (lastRequestUrl ? { url: lastRequestUrl, method: "GET", headers: {} } : lastCloudflare);
              throw new Error("Cloudflare check: open the source in the WebView (" + message(e) + ")");
            }
            throw e;
          });
        };
      });
      return M.register(wrapped);
    },
  };
})(typeof globalThis !== "undefined" ? globalThis : this);
