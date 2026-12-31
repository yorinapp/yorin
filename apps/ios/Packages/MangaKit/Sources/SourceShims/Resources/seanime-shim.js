// Yorin source shim: Seanime extensions (shim 1): manga providers, online-streaming providers and
// anime torrent providers.
//
// One file for the three kinds; the host loads it into the context the kind needs
// (`__seanimeShim.parseManifest` says which):
// - manga-provider → a manga JS source context, after shim-base.js, the novel runtime's vendor.js
//   (cheerio, for `LoadDoc`) and manga-base.js. `load` sets `__extension.default` (manga-base.js).
// - onlinestream-provider → a media context, after media-prelude.js, vendor.js and shim-base.js.
//   `load` sets `__mediaExtension`, so `__mediaRuntime` drives it like any media source.
// - anime-torrent-provider → a media context, same files. `load` sets `__seanimeRuntime`
//   (`describe`, `invoke`), the same protocol and offer shape as `__hayaseRuntime`.
// TypeScript payloads are converted to JavaScript first by ts-strip.js (the host loads it into the
// context before `load` only when the manifest's `language` is "typescript"; a payload already
// converted comes with `transpiled: true`). Plugins and Go extensions are refused in words.
//
// The extension code gets what Seanime documents for providers (its published type definitions):
// `fetch` whose response has synchronous `text()`/`json()` and a plain `headers` object,
// `LoadDoc(html)` → `$` with Seanime's DocSelection API (on cheerio), `$habari.parse(name)` (a small
// release-name parser written for Yorin), `$getUserPreference(name)` for its `userConfig` (whose
// `{{fieldName}}` placeholders in the payload are filled with the values first, as Seanime does), and
// `__isOffline__`. Helpers Yorin does not have (CryptoJS, $torrentUtils, ChromeDP) throw in words.
//
// Written fresh for Yorin from Seanime's published extension documentation (manifest, userConfig and
// the provider interfaces). Seanime is GPL-3.0: none of its code is copied or bundled. Every app
// bundles this exact file and checks its SHA-256 (shims.sha256).
(function (g) {
  "use strict";

  var SHIM = "seanime";
  var SHIM_VERSION = 1;
  var B = g.__shimBase;
  if (!B) throw new Error("seanime shim: load shim-base.js first");
  var str = B.str;
  var F = B.forms;

  function hasOwn(o, k) {
    return Object.prototype.hasOwnProperty.call(o, k);
  }

  var KINDS = {
    "manga-provider": { kind: "manga", context: "manga" },
    "onlinestream-provider": { kind: "stream", context: "media" },
    "anime-torrent-provider": { kind: "torrent", context: "media" },
  };

  // ── Manifest ─────────────────────────────────────────────────────────────

  /** Seanime `userConfig.fields` → media settings rows (`text`, `bool`, `enum`). */
  function mediaSettings(config) {
    var out = [];
    ((config && config.fields) || []).forEach(function (f) {
      if (!f || !f.name) return;
      var row = { key: str(f.name), label: str(f.label || f.name), type: "text", default: f["default"] === undefined ? "" : f["default"] };
      if (f.type === "switch") {
        row.type = "bool";
        row["default"] = f["default"] === true || f["default"] === "true";
      } else if (f.type === "select") {
        row.type = "enum";
        row.options = (f.options || []).map(function (o) {
          return typeof o === "object" ? { value: str(o.value), label: str(o.label || o.value) } : { value: str(o), label: str(o) };
        });
      }
      out.push(row);
    });
    return out;
  }

  function reasonFor(m) {
    var type = str(m.type);
    var language = str(m.language || "javascript").toLowerCase();
    if (type === "plugin") return "Seanime plugins are not supported in Yorin";
    if (!KINDS[type]) return "This kind of Seanime extension (" + (type || "unknown") + ") is not supported in Yorin yet";
    if (language === "go") return "Seanime extensions written in Go are not supported in Yorin";
    if (language !== "javascript" && language !== "typescript") return "Seanime extensions in " + language + " are not supported in Yorin";
    return null;
  }

  function parseManifest(text, manifestUrl) {
    var m = typeof text === "string" ? JSON.parse(text) : text;
    if (!m || typeof m !== "object" || !m.id) throw new Error("not a Seanime extension manifest");
    var k = KINDS[str(m.type)] || { kind: str(m.type) === "plugin" ? "plugin" : "unknown", context: null };
    var reason = reasonFor(m);
    var payloadUrl = m.payloadURI ? str(m.payloadURI) : null;
    if (payloadUrl && manifestUrl && typeof g.URL === "function") {
      try {
        payloadUrl = new g.URL(payloadUrl, manifestUrl).href;
      } catch (e) {
        payloadUrl = str(m.payloadURI);
      }
    }
    return {
      id: str(m.id),
      name: str(m.name || m.id),
      version: str(m.version),
      type: str(m.type),
      kind: k.kind,
      context: k.context,
      language: str(m.language || "javascript").toLowerCase(),
      lang: B.langCode(m.lang || "en"),
      author: m.author ? str(m.author) : null,
      icon: m.icon ? str(m.icon) : null,
      website: m.website ? str(m.website) : null,
      nsfw: m.isNsfw === true,
      supported: !reason,
      reason: reason,
      hasPayload: typeof m.payload === "string" && m.payload.length > 0,
      payloadUrl: payloadUrl,
      settings: mediaSettings(m.userConfig),
    };
  }

  // ── The globals extension code expects ───────────────────────────────────

  function cheerio() {
    var v = g.__vendor;
    if (!v || !v.cheerio) throw new Error("this extension needs an HTML parser: load the novel runtime's vendor.js first");
    return v.cheerio;
  }

  /** A stand-in for a helper Yorin lacks: any use of it throws in words. */
  function missing(name, what) {
    if (typeof g[name] !== "undefined") return;
    var fail = function () {
      throw new Error("This extension needs " + what + ", which Yorin does not have yet");
    };
    g[name] = typeof Proxy !== "undefined" ? new Proxy(fail, { get: fail, apply: fail, construct: fail }) : { missing: what };
  }

  // ── fetch, as Seanime's providers get it ─────────────────────────────────
  // Seanime's FetchResponse reads synchronously (`res.text()` is the string, `res.json()` the value),
  // so code written for it calls them without `await`; awaiting them works too. `headers` is a plain
  // object (lower-case names, with a `get(name)` helper), `rawHeaders` lists every value.

  function seanimeResponse(r, method) {
    var headers = {};
    var raw = {};
    var given = r.headers || {};
    for (var k in given) {
      if (!hasOwn(given, k)) continue;
      headers[k.toLowerCase()] = str(given[k]);
      raw[k.toLowerCase()] = [str(given[k])];
    }
    Object.defineProperty(headers, "get", {
      enumerable: false,
      value: function (name) {
        var v = headers[str(name).toLowerCase()];
        return v === undefined ? null : v;
      },
    });
    var cookies = {};
    (Array.isArray(r.setCookie) ? r.setCookie : headers["set-cookie"] ? [headers["set-cookie"]] : []).forEach(function (c) {
      var pair = str(c).split(";")[0];
      var i = pair.indexOf("=");
      if (i > 0) cookies[B.trim(pair.slice(0, i))] = B.trim(pair.slice(i + 1));
    });
    var body = typeof r.body === "string" ? r.body : "";
    var status = Number(r.status) || 0;
    return {
      status: status,
      statusText: str(r.statusText),
      method: method,
      rawHeaders: raw,
      ok: status >= 200 && status < 300,
      url: str(r.url),
      headers: headers,
      cookies: cookies,
      redirected: r.redirected === true,
      contentType: headers["content-type"] || "",
      contentLength: body.length,
      text: function () {
        return body;
      },
      json: function () {
        return JSON.parse(body);
      },
    };
  }

  /** `fetch(url, {method, headers, body, redirect, timeout (seconds)})` on `send(request)`, which answers `{status, url, headers, body}`. */
  function seanimeFetch(send) {
    return function (input, opts) {
      var o = opts || {};
      var method = str(o.method || "GET").toUpperCase();
      var headers = {};
      var given = o.headers || {};
      for (var k in given) if (hasOwn(given, k) && given[k] !== undefined && given[k] !== null) headers[k] = str(given[k]);
      var body = o.body === undefined || o.body === null ? null : o.body;
      if (body !== null && typeof body !== "string") {
        body = JSON.stringify(body);
        var typed = false;
        for (var h in headers) if (h.toLowerCase() === "content-type") typed = true;
        if (!typed) headers["Content-Type"] = "application/json";
      }
      var timeout = Number(o.timeout) > 0 ? Number(o.timeout) * 1000 : undefined;
      return Promise.resolve()
        .then(function () {
          return send({ url: str(input), method: method, headers: headers, body: body, timeoutMs: timeout, manual: o.redirect === "manual" });
        })
        .then(function (r) {
          return seanimeResponse(r, method);
        });
    };
  }

  /** The context's own transport: the manga host's request, else the media prelude's fetch. */
  function transport() {
    var M = g.__mangaShim;
    if (M) {
      return function (req) {
        return M.request({ url: req.url, method: req.method, headers: req.headers, body: req.body });
      };
    }
    return function (req) {
      if (typeof g.fetch !== "function") throw new Error("no fetch in this context");
      return g.fetch(req.url, { method: req.method, headers: req.headers, body: req.body, timeoutMs: req.timeoutMs, followRedirects: !req.manual });
    };
  }

  // ── LoadDoc: Seanime's DocSelection on cheerio ───────────────────────────
  // `LoadDoc(html)` → `$(selector)`; every selection, and every element handed to `each`, `map`,
  // `filter`, `is` and `not` callbacks, is a DocSelection (goquery-shaped: `length()` is a method,
  // `map` gives a plain array, `html()` is null for nothing). Older code written for cheerio still
  // runs: `$(element)` takes a selection, `map(...).get()` gives the array, `length` compares as a number.

  function docFactory(c$) {
    var proto = {};
    function wrap(sel, prev) {
      var w = Object.create(proto);
      w._sel = sel;
      w._prev = prev || null;
      var n = sel.length;
      var len = function () { return n; };
      len.valueOf = len;
      len.toString = function () { return String(n); };
      w.length = len;
      return w;
    }
    function raw(x) {
      return x && x._sel ? x._sel : x;
    }
    function one(el) {
      return wrap(c$(el));
    }
    function cb(fn) {
      return function (i, el) { return fn(i, one(el)); };
    }
    function pick(fn) {
      return typeof fn === "function" ? cb(fn) : raw(fn);
    }
    function nav(name) {
      return function (a, b) {
        var sel = this._sel;
        var out = a === undefined ? sel[name]() : b === undefined ? sel[name](raw(a)) : sel[name](raw(a), raw(b));
        return wrap(out, this);
      };
    }
    ["children", "contents", "find", "first", "last", "has", "next", "nextAll", "nextUntil", "parent", "parents", "parentsUntil",
      "prev", "prevAll", "prevUntil", "siblings"].forEach(function (name) {
      proto[name] = nav(name);
    });
    proto.attr = function (name) {
      var v = this._sel.attr(str(name));
      return v === undefined || v === null ? undefined : str(v);
    };
    proto.attrs = function () {
      var a = this._sel.length ? this._sel.attr() : null;
      var out = {};
      for (var k in a || {}) if (hasOwn(a, k)) out[k] = str(a[k]);
      return out;
    };
    proto.closest = function (selector) {
      return wrap(selector === undefined ? this._sel.first() : this._sel.closest(raw(selector)), this);
    };
    proto.contentsFiltered = function (selector) {
      return wrap(this._sel.contents().filter(raw(selector)), this);
    };
    proto.data = function (name) {
      var a = this.attrs();
      if (name !== undefined && name !== null) return a["data-" + str(name)];
      var out = {};
      for (var k in a) if (k.indexOf("data-") === 0) out[k.slice(5)] = a[k];
      return out;
    };
    proto.each = function (fn) {
      this._sel.each(cb(fn));
      return this;
    };
    proto.end = function () {
      return this._prev || this;
    };
    proto.eq = function (i) {
      return wrap(this._sel.eq(Number(i) || 0), this);
    };
    proto.filter = function (x) {
      return wrap(this._sel.filter(pick(x)), this);
    };
    proto.not = function (x) {
      return wrap(this._sel.not(pick(x)), this);
    };
    proto.is = function (x) {
      if (typeof x !== "function") return this._sel.is(raw(x));
      var f = cb(x);
      return this._sel.toArray().some(function (el, i) { return !!f(i, el); });
    };
    proto.text = function () {
      return str(this._sel.text());
    };
    proto.html = function () {
      if (!this._sel.length) return null;
      var h = this._sel.html();
      return h === undefined || h === null ? null : str(h);
    };
    proto.map = function (fn) {
      var f = cb(fn);
      var out = this._sel.toArray().map(function (el, i) { return f(i, el); });
      Object.defineProperty(out, "get", { enumerable: false, value: function (i) { return i === undefined ? out.slice() : out[i]; } });
      return out;
    };
    proto.hasClass = function (name) {
      return this._sel.hasClass(str(name));
    };
    proto.toArray = function () {
      return this._sel.toArray().map(one);
    };
    proto.get = function (i) {
      return i === undefined ? this.toArray() : this.toArray()[i];
    };
    return function (x) {
      return wrap(typeof x === "string" ? c$(x) : c$(raw(x)));
    };
  }

  function loadDoc(html) {
    var c$ = cheerio().load(str(html));
    var $ = docFactory(c$);
    return $;
  }

  // ── $habari: release names → metadata ────────────────────────────────────
  // Seanime's providers read release names with `$habari.parse(name)`. This is a small parser
  // written for Yorin from the Metadata fields Seanime documents: release group, title, season,
  // part, episode (and ranges), resolution, version, year, checksum, extension and common terms.

  var HABARI_TERMS = {
    video_term: /^(HEVC|H\.?26[45]|x26[45]|AVC|AV1|10[- ]?bit|8[- ]?bit|Hi10P?|HDR|DV|VP9)$/i,
    audio_term: /^(AAC(?:2\.0)?|FLAC|OPUS|AC3|E-?AC-?3|DTS(?:-HD)?|DDP?(?:\d\.\d)?|MP3|Dual[- ]?Audio|2\.0|5\.1)$/i,
    source: /^(BD|BDRip|BluRay|Blu-Ray|WEB|WEB-?DL|WEB-?Rip|HDTV|TV|DVD|DVDRip|CR|AMZN|NF|DSNP|HIDI|B-Global|ADN)$/i,
    subtitles: /^(Multi-?Subs?|Multiple Subtitle|Eng(?:lish)? ?Subs?|Subs?|Softsubs?|Hardsubs?|Dual-?Subs?)$/i,
    anime_type: /^(OVA|ONA|OAD|Movie|Special|Specials|SP|TV|NCOP|NCED)$/i,
    release_information: /^(Batch|Complete|Fin(?:al)?|Uncensored|Remux)$/i,
    language: /^(ENG|English|JAP|JPN|Japanese|Multi)$/i,
  };

  function habariParse(name) {
    var m = {};
    var s = B.trim(name);
    function add(key, v) {
      (m[key] = m[key] || []).push(str(v));
    }
    var ext = /\.(mkv|mp4|avi|webm|m4v|ts|wmv|flv)$/i.exec(s);
    if (ext) {
      m.file_extension = ext[1].toLowerCase();
      s = s.slice(0, ext.index);
    }
    m.file_name = str(name);
    var group = /^\s*[\[(]([^\])]+)[\])]\s*/.exec(s);
    if (group) {
      m.release_group = B.trim(group[1]);
      s = s.slice(group[0].length);
    }
    // Bracketed tags: resolution, checksum, year and terms, then out of the title.
    s = s.replace(/[\[(]([^\])]*)[\])]/g, function (all, inner) {
      inner.split(/[\s,_\]\[]+|(?=\b)\s*-\s*/).forEach(function (tok) {
        var t = B.trim(tok);
        if (!t) return;
        if (/^[0-9A-F]{8}$/i.test(t) && !/^\d{8}$/.test(t)) m.file_checksum = t.toUpperCase();
        else if (/^(\d{3,4}p|\d{3,4}x\d{3,4}|4K|2160p)$/i.test(t)) m.video_resolution = m.video_resolution || t;
        else if (/^(19|20)\d\d$/.test(t)) m.year = m.year || t;
        else if (/^v\d$/i.test(t)) add("release_version", t.slice(1));
        else {
          for (var key in HABARI_TERMS) if (HABARI_TERMS[key].test(t)) { add(key, t); break; }
        }
      });
      if (/multiple subtitle/i.test(inner)) add("subtitles", "Multiple Subtitle");
      return " ";
    });
    s = s.replace(/_/g, " ").replace(/\.(?=\S)(?!\d)/g, " ");
    var res = /\b(\d{3,4}p|\d{3,4}x\d{3,4}|4K)\b/i.exec(s);
    if (res) {
      m.video_resolution = m.video_resolution || res[1];
      s = s.slice(0, res.index) + " " + s.slice(res.index + res[0].length);
    }
    var titleEnd = s.length;
    var epEnd = -1;
    function cut(at) {
      if (at >= 0 && at < titleEnd) titleEnd = at;
    }
    function blank(match) {
      // Keep the indices: the matched marker becomes spaces, so the episode search does not read it.
      s = s.slice(0, match.index) + new Array(match[0].length + 1).join(" ") + s.slice(match.index + match[0].length);
    }
    var se = /\bS(\d{1,2})\s*E(\d{1,4})(?:v(\d))?\b/i.exec(s);
    if (se) {
      add("season_number", se[1]);
      add("episode_number", se[2]);
      if (se[3]) add("release_version", se[3]);
      cut(se.index);
      epEnd = se.index + se[0].length;
    }
    var season = se ? null : /\b(?:Season\s*(\d{1,2})|(\d{1,2})(?:st|nd|rd|th)\s+Season|S(\d{1,2}))\b/i.exec(s);
    if (season) {
      add("season_number", season[1] || season[2] || season[3]);
      cut(season.index);
      blank(season);
    }
    var part = /\b(?:Part|Cour)\s*(\d{1,2}|I{1,3}|IV)\b/i.exec(s);
    if (part) {
      var roman = { I: "1", II: "2", III: "3", IV: "4" };
      add("part_number", roman[part[1].toUpperCase()] || part[1]);
      cut(part.index);
      blank(part);
    }
    if (!se) {
      var range = /(?:^|\s)-?\s*(?:E|EP|Ep|Episode\s*)?(\d{1,4})(?:v(\d))?\s*(?:-|~|to)\s*(\d{1,4})(?:v\d)?(?=\s|$)/.exec(s);
      var single = /(?:\s-\s+|\s#|\bE|\bEP|\bEp\.?\s?|\bEpisode\s+)(\d{1,4}(?:\.\d)?)(?:v(\d))?(?=\s|$|[^\w])/.exec(s);
      var trailing = /\s(\d{1,4})(?:v(\d))?\s*$/.exec(s);
      var hit = null;
      if (range && Number(range[3]) > Number(range[1])) {
        add("episode_number", range[1]);
        add("episode_number", range[3]);
        if (range[2]) add("release_version", range[2]);
        hit = range;
      } else if (single) {
        add("episode_number", single[1]);
        if (single[2]) add("release_version", single[2]);
        hit = single;
      } else if (trailing && !/^(19|20)\d\d$/.test(trailing[1])) {
        add("episode_number", trailing[1]);
        if (trailing[2]) add("release_version", trailing[2]);
        hit = trailing;
      }
      if (hit) {
        cut(hit.index);
        epEnd = hit.index + hit[0].length;
      }
    }
    var epTitle = epEnd >= 0 ? /^\s*-\s+(.*?)\s*$/.exec(s.slice(epEnd)) : null;
    if (epTitle && /[A-Za-z]/.test(epTitle[1])) m.episode_title = B.trim(epTitle[1]);
    var y = /\b((?:19|20)\d\d)\b/.exec(s.slice(0, titleEnd));
    if (y && !m.year && B.trim(s.slice(0, y.index))) {
      m.year = y[1];
    }
    var title = B.trim(s.slice(0, titleEnd).replace(/\s+/g, " ").replace(/[\s\-–:|]+$/, ""));
    if (title) {
      m.title = title;
      m.formatted_title = title;
    }
    return m;
  }

  function installGlobals(prefs) {
    if (typeof g.fetch !== "function" && g.__mangaShim) g.fetch = seanimeFetch(transport());
    g.LoadDoc = loadDoc;
    g.Doc = function (html) {
      return loadDoc(html)(":root");
    };
    g.$habari = { parse: habariParse };
    if (typeof g.__isOffline__ === "undefined") g.__isOffline__ = false;
    g.$getUserPreference = function (name) {
      var v = prefs(str(name));
      return v === undefined || v === null ? undefined : String(v);
    };
    missing("CryptoJS", "CryptoJS");
    missing("$torrentUtils", "$torrentUtils");
    missing("ChromeDP", "a browser (ChromeDP)");
    missing("$chromedp", "a browser (ChromeDP)");
  }

  // ── userConfig placeholders ──────────────────────────────────────────────
  // Seanime replaces `{{name}}` in the payload with the user's value for each `userConfig` field (else
  // its default) before the code runs, so `fetch(`{{domain}}/search`)` asks the chosen domain.
  // Placeholders that name no field stay as they are. A changed setting rebuilds the provider from
  // the original payload with the new values on its next call.

  function placeholderValue(v) {
    return v === undefined || v === null ? "" : String(v);
  }

  /** The `userConfig` keys whose `{{key}}` appears in `code`. */
  function placeholderKeys(info, code) {
    return info.settings
      .map(function (f) { return f.key; })
      .filter(function (k) { return code.indexOf("{{" + k + "}}") >= 0; });
  }

  function substitute(code, keys, values) {
    keys.forEach(function (k, i) {
      code = code.split("{{" + k + "}}").join(values[i]);
    });
    return code;
  }

  /**
   * The extension's provider, its payload's placeholders filled from `valueOf(key)` (`prepare` turns
   * the filled payload into JavaScript). Without placeholders it is the provider itself; with them, an
   * object with the provider's methods that rebuilds it when a value changed since the last build.
   */
  function liveProvider(info, code, valueOf, prepare) {
    var keys = placeholderKeys(info, code);
    var built = null;
    var signature = null;
    function current() {
      var values = keys.map(function (k) { return placeholderValue(valueOf(k)); });
      var sig = JSON.stringify(values);
      if (built && sig === signature) return built;
      var next = evaluate(prepare(substitute(code, keys, values)));
      built = next;
      signature = sig;
      return built;
    }
    var first = current();
    if (!keys.length) return first;
    var live = {};
    var names = {};
    for (var o = first; o && o !== Object.prototype; o = Object.getPrototypeOf(o)) {
      Object.getOwnPropertyNames(o).forEach(function (n) {
        if (n === "constructor" || hasOwn(names, n)) return;
        var d = Object.getOwnPropertyDescriptor(o, n);
        if (d && typeof d.value === "function") names[n] = true;
      });
    }
    Object.keys(names).forEach(function (n) {
      live[n] = function () {
        var p = current();
        return p[n].apply(p, arguments);
      };
    });
    return live;
  }

  /** Runs the payload with Seanime's `fetch` in scope and makes its `Provider`. */
  function evaluate(code) {
    var fn = new Function("fetch", str(code) + "\n;return typeof Provider !== 'undefined' ? Provider : undefined;");
    var Provider = fn.call(g, seanimeFetch(transport()));
    if (typeof Provider !== "function") throw new Error("not a Seanime extension: no Provider class");
    return new Provider();
  }

  function settingsOf(provider) {
    try {
      return (typeof provider.getSettings === "function" && provider.getSettings()) || {};
    } catch (e) {
      return {};
    }
  }

  // ── Manga providers (manga context) ──────────────────────────────────────

  /** A manga provider's preference: the stored value (its settings form), else the field's default. */
  function mangaPref(info) {
    return function (name) {
      var v = g.__mangaShim.stateGet("seanime.pref." + name);
      if (v !== undefined && v !== null) return v;
      var f = info.settings.filter(function (x) { return x.key === name; })[0];
      return f ? f["default"] : undefined;
    };
  }

  function mangaAdapter(provider, info) {
    var M = g.__mangaShim;
    var seen = {};
    var fields = info.settings;
    var pref = mangaPref(info);

    return {
      pref: pref,
      adapter: {
        info: { shim: SHIM, shimVersion: SHIM_VERSION, key: info.id, name: info.name, lang: info.lang, baseUrl: info.website || "", version: info.version, nsfw: info.nsfw },
        search: function (page, query) {
          var q = B.trim(query);
          if (page > 1 || !q) return { items: [], hasNext: false };
          return Promise.resolve(provider.search({ query: q })).then(function (list) {
            return {
              items: (list || []).map(function (r) {
                seen[str(r.id)] = { title: str(r.title), cover: r.image ? str(r.image) : null };
                return { id: str(r.id), title: str(r.title), cover: r.image ? str(r.image) : null };
              }),
              hasNext: false,
            };
          });
        },
        details: function (id, manga) {
          var s = seen[id] || {};
          return { title: s.title || str(manga && manga.title), cover: s.cover || (manga && manga.thumbnail_url) || null, author: null, artist: null, description: null, genres: [], status: 0 };
        },
        chapters: function (id) {
          return Promise.resolve(provider.findChapters(id)).then(function (list) {
            return (list || [])
              .slice()
              .sort(function (a, b) { return (Number(b.index) || 0) - (Number(a.index) || 0); })
              .map(function (c) {
                var n = parseFloat(str(c.chapter));
                return { id: str(c.id), number: isFinite(n) ? n : -1, title: c.title, scanlator: c.scanlator || null, date: c.updatedAt || 0 };
              });
          });
        },
        pages: function (mangaId, chapterId) {
          return Promise.resolve(provider.findChapterPages(chapterId)).then(function (list) {
            return (list || [])
              .slice()
              .sort(function (a, b) { return (Number(a.index) || 0) - (Number(b.index) || 0); })
              .map(function (p) { return { url: str(p.url), headers: p.headers || null }; });
          });
        },
        form: fields.length
          ? function () {
              var rows = fields.map(function (f) {
                var v = pref(f.key);
                var r = f.type === "bool" ? F.toggle(f.key, f.label, v) : f.type === "enum" ? F.select(f.key, f.label, v, (f.options || []).map(function (o) { return { id: o.value, title: o.label }; })) : F.text(f.key, f.label, v, false);
                r.set = function (x) { M.stateSet("seanime.pref." + f.key, x); };
                return r;
              });
              return { sections: [F.section(null, rows)] };
            }
          : undefined,
      },
    };
  }

  // ── Seanime's Media (what search and smart search get as `media`) ───────
  // Every field is present: numbers and strings the app does not know are null (`format`/`status`
  // are "" so string calls still work), `synonyms` is an array and `startDate` always an object
  // `{year, month, day}`. An ani.zip mapping, when the shim read one, fills what the app left out.

  function num(v) {
    var n = Number(v);
    return v === undefined || v === null || v === "" || !isFinite(n) ? null : n;
  }

  function fuzzyDate(d) {
    if (d && typeof d === "object") return { year: num(d.year), month: num(d.month), day: num(d.day) };
    var m = /^(\d{4})(?:-(\d{1,2})(?:-(\d{1,2}))?)?/.exec(str(d));
    return m ? { year: num(m[1]), month: num(m[2]), day: num(m[3]) } : { year: null, month: null, day: null };
  }

  function mediaObject(f, anizip) {
    var z = anizip && typeof anizip === "object" ? anizip : {};
    var zm = z.mappings || {};
    var zt = z.titles || {};
    var first = z.episodes && (z.episodes["1"] || z.episodes[1]);
    var english = f.englishTitle || zt.en || null;
    var romaji = f.romajiTitle || zt["x-jat"] || english || "";
    var start = fuzzyDate(f.startDate);
    if (start.year === null && first) start = fuzzyDate(first.airDate || first.airdate);
    var type = str(f.format || zm.type || "").toUpperCase();
    return {
      id: num(f.id) || 0,
      idMal: num(f.idMal) !== null ? num(f.idMal) : num(zm.mal_id),
      status: str(f.status || ""),
      format: type === "TV SHORT" ? "TV_SHORT" : type,
      englishTitle: english ? str(english) : null,
      romajiTitle: str(romaji),
      episodeCount: num(f.episodeCount) !== null ? num(f.episodeCount) : num(z.episodeCount),
      absoluteSeasonOffset: num(f.absoluteSeasonOffset) || 0,
      synonyms: (Array.isArray(f.synonyms) ? f.synonyms : []).map(str).filter(Boolean),
      isAdult: f.isAdult === true,
      startDate: start,
    };
  }

  // ── Online-streaming providers (media context) ───────────────────────────

  var EPISODE = "seanime-episode:";

  function settingValue(info, key) {
    var bag = (g.__settings && g.__settings[str(g.__SOURCE_ID)]) || {};
    if (hasOwn(bag, key)) return bag[key];
    var f = info.settings.filter(function (x) { return x.key === key; })[0];
    return f ? f["default"] : undefined;
  }

  function streamExtension(provider, info) {
    var s = settingsOf(provider);
    var servers = Array.isArray(s.episodeServers) && s.episodeServers.length ? s.episodeServers.map(str) : ["default"];
    var supportsDub = s.supportsDub === true;
    var seen = {};
    var rows = info.settings.slice();
    if (supportsDub) rows.unshift({ key: "dub", label: "Dubbed episodes", type: "bool", default: false });

    function dub() {
      return supportsDub && settingValue(info, "dub") === true;
    }

    function episodes(id) {
      return Promise.resolve(provider.findEpisodes(id)).then(function (list) {
        return (list || []).map(function (e, i) {
          var n = Number(e.number);
          var ep = { url: EPISODE + JSON.stringify({ id: str(e.id), number: isFinite(n) ? n : i + 1, url: str(e.url), title: e.title ? str(e.title) : undefined }), number: isFinite(n) ? n : i + 1 };
          if (e.title) ep.title = str(e.title);
          return ep;
        });
      });
    }

    function episodeOf(url) {
      var u = str(url);
      if (u.indexOf(EPISODE) === 0) return JSON.parse(u.slice(EPISODE.length));
      return { id: u, number: 0, url: u };
    }

    return {
      mediaApi: 1,
      getInfo: function () {
        return {
          name: info.name,
          lang: info.lang,
          baseUrl: info.website || "",
          logo: info.icon,
          type: "anime",
          version: info.version,
          shim: SHIM,
          shimVersion: SHIM_VERSION,
          author: info.author,
          servers: servers,
          dub: supportsDub,
        };
      },
      getSettings: function () {
        return rows;
      },
      search: function (query, page, options) {
        var q = B.trim(query);
        if (!q || Number(page) > 1) return Promise.resolve([]);
        // A host that knows the AniList entry passes it as `options.media` (Seanime's fields); a plain
        // text search makes a Media of the query alone.
        var given = options && typeof options === "object" && options.media && typeof options.media === "object" ? options.media : {};
        var m = mediaObject({
          id: given.id, idMal: given.idMal, status: given.status, format: given.format,
          englishTitle: given.englishTitle, romajiTitle: given.romajiTitle || q, episodeCount: given.episodeCount,
          absoluteSeasonOffset: given.absoluteSeasonOffset, synonyms: given.synonyms, isAdult: given.isAdult, startDate: given.startDate,
        });
        var opts = { media: m, query: q, dub: dub() };
        if (m.startDate.year !== null) opts.year = m.startDate.year;
        return Promise.resolve(provider.search(opts)).then(function (list) {
          return (list || []).map(function (r) {
            seen[str(r.id)] = str(r.title);
            return { id: str(r.id), url: str(r.id), title: str(r.title), cover: null, type: "anime", sourceId: str(g.__SOURCE_ID), subOrDub: r.subOrDub ? str(r.subOrDub) : null };
          });
        });
      },
      getDetail: function (id) {
        return episodes(str(id)).then(function (eps) {
          return { title: seen[str(id)] || "", url: str(id), cover: null, description: "", altTitles: [], episodes: eps };
        });
      },
      getEpisodes: function (id) {
        return episodes(str(id));
      },
      getVideoSources: function (url) {
        var episode = episodeOf(url);
        var errors = [];
        var kind = dub() ? "dub" : "sub";
        var work = servers.map(function (server) {
          return Promise.resolve()
            .then(function () { return provider.findEpisodeServer(episode, server); })
            .then(
              function (es) {
                var headers = (es && es.headers) || {};
                return ((es && es.videoSources) || []).map(function (v) {
                  var subs = (v.subtitles || []).map(function (t) {
                    return { url: str(t.url), lang: B.langCode(t.language) === "all" ? "en" : B.langCode(t.language), label: str(t.language || "Subtitles"), default: t.isDefault === true };
                  });
                  var out = { url: str(v.url), quality: str(v.quality || "auto"), kind: kind, label: str((es && es.server) || server) + (v.quality ? " " + str(v.quality) : ""), headers: headers, subtitles: subs };
                  if (str(v.type) === "m3u8") out.container = "hls";
                  else if (str(v.type) === "mp4") out.container = "mp4";
                  return out;
                });
              },
              function (e) {
                errors.push(server + ": " + (e && e.message ? e.message : str(e)));
                return [];
              }
            );
        });
        return Promise.all(work).then(function (lists) {
          var all = [].concat.apply([], lists);
          if (!all.length && errors.length) throw new Error("no server answered (" + errors.join("; ") + ")");
          return all;
        });
      },
    };
  }

  // ── Anime torrent providers (media context) ──────────────────────────────

  var B32 = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

  function infoHash(raw) {
    var v = B.trim(raw).replace(/^urn:btih:/i, "");
    if (/^[0-9a-fA-F]{40}$/.test(v)) return v.toLowerCase();
    if (/^[A-Za-z2-7]{32}$/.test(v)) {
      var bits = 0;
      var value = 0;
      var hex = "";
      var up = v.toUpperCase();
      for (var i = 0; i < up.length; i++) {
        value = (value << 5) | B32.indexOf(up.charAt(i));
        bits += 5;
        if (bits >= 8) {
          bits -= 8;
          var byte = (value >> bits) & 0xff;
          hex += (byte < 16 ? "0" : "") + byte.toString(16);
        }
      }
      return hex;
    }
    return null;
  }

  function magnetParams(link) {
    var out = { xt: null, tr: [], ws: [] };
    var m = /^magnet:\?(.*)$/i.exec(str(link));
    if (!m) return out;
    m[1].split("&").forEach(function (part) {
      var kv = part.split("=");
      var val;
      try {
        val = decodeURIComponent(kv.slice(1).join("=").replace(/\+/g, " "));
      } catch (e) {
        val = kv.slice(1).join("=");
      }
      if (kv[0] === "xt" && !out.xt) out.xt = val;
      else if (kv[0] === "tr") out.tr.push(val);
      else if (kv[0] === "ws") out.ws.push(val);
    });
    return out;
  }

  function isoDate(d) {
    if (d === undefined || d === null || d === "") return null;
    var t = d instanceof Date ? d : new Date(typeof d === "number" ? d : str(d));
    return isNaN(t.getTime()) ? null : t.toISOString();
  }

  function count(n) {
    var v = Number(n);
    return isFinite(v) && v >= 0 ? Math.floor(v) : 0;
  }

  // ── AniDB ids from the ani.zip mapping ───────────────────────────────────
  // Torrent providers' smart search takes AniDB anime and episode ids (`anidbAID`, `anidbEID`). The
  // apps send an AniList id; as in hayase-shim.js, the shim then reads the public ani.zip mapping for
  // it and fills `anidbAid` and `anidbEid` (the episode's) when the app sent none. One lookup per
  // AniList id in this context; a failed lookup is retried after five minutes and leaves the ids out.
  var ANIZIP = "https://api.ani.zip/mappings?anilist_id=";
  var mappings = {};
  var mappingCount = 0;

  function aniMapping(anilistId) {
    var key = String(anilistId);
    var hit = mappings[key];
    if (hit && (hit.value || Date.now() - hit.at < 300000)) return hit.promise;
    if (++mappingCount > 200) {
      mappings = {};
      mappingCount = 1;
    }
    var entry = { at: Date.now(), value: null };
    entry.promise = Promise.resolve()
      .then(function () {
        return g.fetch(ANIZIP + encodeURIComponent(key), { timeoutMs: 10000 });
      })
      .then(function (res) {
        return res && res.status >= 200 && res.status < 300 ? res.json() : null;
      })
      .then(
        function (data) {
          entry.value = data && typeof data === "object" ? data : null;
          return entry.value;
        },
        function () {
          return null;
        },
      );
    mappings[key] = entry;
    return entry.promise;
  }

  /** The app's query with `anidbAid` and `anidbEid` filled from ani.zip where it sent none. */
  function withAniDB(q) {
    var r = q || {};
    var id = Number(r.anilistId) || 0;
    var none = function (v) { return v === undefined || v === null || v === ""; };
    var needAid = none(r.anidbAid);
    var needEid = none(r.anidbEid) && !none(r.episode);
    if (id <= 0 || (!needAid && !needEid) || typeof g.fetch !== "function") return Promise.resolve(r);
    return aniMapping(id).then(function (m) {
      if (!m) return r;
      var out = {};
      for (var k in r) if (Object.prototype.hasOwnProperty.call(r, k)) out[k] = r[k];
      var aid = m.mappings ? Number(m.mappings.anidb_id) : 0;
      if (needAid && aid > 0) out.anidbAid = aid;
      var ep = m.episodes ? m.episodes[String(Number(r.episode))] : null;
      var eid = ep ? Number(ep.anidbEid) : 0;
      if (needEid && eid > 0) out.anidbEid = eid;
      Object.defineProperty(out, "anizip", { enumerable: false, value: m });
      return out;
    });
  }

  function torrentRuntime(provider, info) {
    var s = settingsOf(provider);
    var canSmart = s.canSmartSearch === true;
    var filters = Array.isArray(s.smartSearchFilters) ? s.smartSearchFilters.map(str) : [];

    function media(q, method) {
      var titles = (q.titles || []).map(str).filter(Boolean);
      return mediaObject({
        id: q.anilistId,
        idMal: q.malId,
        format: q.format || (method === "movie" ? "MOVIE" : null),
        status: q.status,
        englishTitle: titles[1],
        romajiTitle: titles[0],
        episodeCount: q.episodeCount,
        synonyms: titles.slice(2),
        isAdult: q.isAdult,
        startDate: q.startDate,
      }, q.anizip);
    }

    function pad(n) {
      return n < 10 ? "0" + n : String(n);
    }

    function run(method, q) {
      var m = media(q, method);
      var res = str(q.resolution).replace(/p$/i, "");
      var title = m.romajiTitle;
      if (canSmart) {
        return provider.smartSearch({
          media: m,
          query: title,
          batch: method === "batch",
          episodeNumber: method === "single" ? Number(q.episode) || 0 : 0,
          resolution: filters.indexOf("resolution") >= 0 || !filters.length ? res : "",
          anidbAID: Number(q.anidbAid) || 0,
          anidbEID: Number(q.anidbEid) || 0,
          bestReleases: false,
        });
      }
      var text = title;
      if (method === "single" && q.episode) text += " " + pad(Number(q.episode));
      if (res) text += " " + res + "p";
      return provider.search({ media: m, query: text });
    }

    function hashFor(t) {
      var magnet = magnetParams(t.magnetLink || t.link);
      var hash = infoHash(t.infoHash) || infoHash(magnet.xt);
      if (hash || typeof provider.getTorrentInfoHash !== "function") return Promise.resolve({ hash: hash, magnet: magnet });
      return Promise.resolve(provider.getTorrentInfoHash(t)).then(
        function (h) { return { hash: infoHash(h), magnet: magnet }; },
        function () { return { hash: null, magnet: magnet }; }
      );
    }

    function offers(list, method, q) {
      var exclusions = (q.exclusions || []).map(function (x) { return str(x).toLowerCase(); }).filter(Boolean);
      var items = (list || []).filter(function (t) {
        var name = str(t && t.name).toLowerCase();
        return t && !exclusions.some(function (x) { return name.indexOf(x) >= 0; });
      });
      return Promise.all(items.map(hashFor)).then(function (hashes) {
        var out = [];
        var skipped = [];
        var seen = {};
        items.forEach(function (t, i) {
          var h = hashes[i];
          var title = str(t.name);
          if (!h.hash) {
            skipped.push({ title: title, reason: "no info hash" });
            return;
          }
          if (seen[h.hash]) return;
          seen[h.hash] = true;
          var link = str(t.magnetLink || t.link);
          out.push({
            title: title,
            url: /^magnet:/i.test(link) ? link : "magnet:?xt=urn:btih:" + h.hash,
            infoHash: h.hash,
            fileIdx: null,
            sources: h.magnet.tr.map(function (x) { return "tracker:" + x; }),
            webSeeds: h.magnet.ws.slice(),
            torrentUrl: t.downloadUrl ? str(t.downloadUrl) : null,
            seeders: count(t.seeders),
            leechers: count(t.leechers),
            downloads: count(t.downloadCount),
            size: count(t.size),
            date: isoDate(t.date),
            accuracy: t.confirmed === true ? "high" : "medium",
            batch: method === "batch" || t.isBatch === true,
            best: t.isBestRelease === true,
            sourceId: str(g.__SOURCE_ID),
          });
        });
        return { offers: out, skipped: skipped };
      });
    }

    var methods = ["test", "single", "batch", "movie"];
    if (typeof provider.getLatest === "function") methods.push("latest");

    return {
      describe: function () {
        return JSON.stringify({
          shim: SHIM,
          shimVersion: SHIM_VERSION,
          info: { id: info.id, name: info.name, version: info.version, kind: "torrent", type: s.type === "special" ? "special" : "main", canSmartSearch: canSmart, smartSearchFilters: filters, supportsAdult: s.supportsAdult === true, lang: info.lang },
          methods: methods,
          settings: info.settings,
        });
      },
      invoke: function (method, argsJSON, callback) {
        var args;
        try {
          args = JSON.parse(argsJSON || "[]");
        } catch (e) {
          callback("bad arguments for " + method, null);
          return;
        }
        var q = args[0] || {};
        var job;
        if (method === "test") job = Promise.resolve(true);
        else if (method === "single" || method === "batch" || method === "movie") {
          job = withAniDB(q).then(function (full) { return run(method, full); }).then(function (list) { return offers(list, method, q); });
        } else if (method === "latest" && typeof provider.getLatest === "function") {
          job = Promise.resolve(provider.getLatest()).then(function (list) { return offers(list, "latest", {}); });
        } else {
          callback("Unknown call " + method, null);
          return;
        }
        job.then(
          function (v) { callback(null, JSON.stringify(v)); },
          function (e) { callback(info.name + " " + method + " failed: " + (e && e.message ? e.message : str(e)), null); }
        );
      },
    };
  }

  // ── Loading ──────────────────────────────────────────────────────────────

  /**
   * A TypeScript payload → JavaScript: its types stripped by `__tsStrip` (ts-strip.js, the bundled
   * sucrase TypeScript transform), which the host loads before `load` for TypeScript extensions.
   */
  function toJavaScript(code) {
    var ts = g.__tsStrip;
    if (!ts || typeof ts.strip !== "function") throw new Error("TypeScript extensions load after ts-strip.js, which this app did not load");
    try {
      return str(ts.strip(code));
    } catch (e) {
      throw new Error("This TypeScript extension could not be converted to JavaScript: " + (e && e.message ? e.message : str(e)));
    }
  }

  g.__seanimeShim = {
    shimVersion: SHIM_VERSION,
    parseManifest: parseManifest,
    habari: habariParse,
    /** Loads one extension: entry `{manifest, manifestUrl?, transpiled?}`, code the payload (JavaScript or TypeScript). */
    load: function (entryJSON, codeText) {
      var entry = typeof entryJSON === "string" ? JSON.parse(entryJSON) : entryJSON || {};
      var raw = entry.manifest || {};
      var info = parseManifest(raw, entry.manifestUrl);
      if (!info.supported) throw new Error(info.reason);
      var code = codeText ? str(codeText) : str(raw.payload);
      if (!code) throw new Error("the extension has no code (payload or payloadURI)");
      var prepare = function (c) {
        return info.language === "typescript" && entry.transpiled !== true ? toJavaScript(c) : c;
      };
      if (info.context === "manga") {
        if (!g.__mangaShim) throw new Error("Seanime manga providers load in a manga source context (after manga-base.js)");
        var pref = mangaPref(info);
        installGlobals(pref);
        var provider = liveProvider(info, code, pref, prepare);
        return g.__mangaShim.register(mangaAdapter(provider, info).adapter);
      }
      if (!g.__mediaRuntime) throw new Error("Seanime " + info.kind + " providers load in a media source context (after media-prelude.js)");
      var value = function (name) { return settingValue(info, name); };
      installGlobals(value);
      var p = liveProvider(info, code, value, prepare);
      if (info.kind === "stream") {
        g.__mediaExtension = streamExtension(p, info);
        return g.__mediaExtension;
      }
      g.__seanimeRuntime = torrentRuntime(p, info);
      return g.__seanimeRuntime;
    },
  };
})(typeof globalThis !== "undefined" ? globalThis : this);
