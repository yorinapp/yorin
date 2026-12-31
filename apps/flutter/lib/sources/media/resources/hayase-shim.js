// Yorin source shim: Hayase extensions (shim 1).
//
// Loaded into a source's JavaScript context after media-prelude.js (for fetch, timers and base64).
// The host then calls `__hayaseShim.load(entry, code)` with one manifest entry and the extension's
// code, and talks to it through `__hayaseRuntime.describe()` and `__hayaseRuntime.invoke(method,
// argsJSON, callback)`, the same protocol as `__mediaRuntime` (contracts/source-shims/README.md).
//
// - Torrent sources (`single`, `batch`, `movie`, `test`) become stream offers for Yorin's torrent
//   engine: `{infoHash, fileIdx, sources, seeders, ...}`, the TorrentRef shape every app has.
// - Subtitle sources become subtitle tracks `{url, lang, label, format, default}`.
// - Web-seed sources become offers with `webSeeds` (or direct HTTP offers when there is no hash).
// - Usenet (NZB) sources are not supported (owner, 2026-12-29) and say so.
// - `anidbAid`/`anidbEid` the app does not send come from the public ani.zip mapping of the
//   AniList id, as in Hayase.
//
// Written fresh for Yorin from Hayase's published extension interfaces (the manifest entry, the
// TorrentQuery and TorrentResult types). No Hayase code is copied. Every app bundles this exact
// file and checks its SHA-256 (shims.sha256).
(function (g) {
  "use strict";

  // Hayase runs extensions in a web worker, and they ask it whether the device is online.
  if (!g.navigator) g.navigator = { onLine: true, language: "en-US", languages: ["en-US", "en"], userAgent: "Yorin" };

  // Extensions build their queries with URLSearchParams, which a bare engine lacks.
  if (typeof g.URLSearchParams === "undefined") {
    var Params = function (init) {
      var self = this;
      this.list = [];
      if (typeof init === "string") {
        init.replace(/^\?/, "").split("&").forEach(function (part) {
          if (!part) return;
          var i = part.indexOf("=");
          var decode = function (v) { return decodeURIComponent(v.replace(/\+/g, " ")); };
          self.append(decode(i < 0 ? part : part.slice(0, i)), i < 0 ? "" : decode(part.slice(i + 1)));
        });
      } else if (Array.isArray(init)) {
        init.forEach(function (pair) { self.append(pair[0], pair[1]); });
      } else {
        for (var k in init || {}) if (Object.prototype.hasOwnProperty.call(init, k)) self.append(k, init[k]);
      }
    };
    Params.prototype.append = function (k, v) { this.list.push([String(k), String(v)]); };
    Params.prototype["delete"] = function (k) { this.list = this.list.filter(function (p) { return p[0] !== String(k); }); };
    Params.prototype.set = function (k, v) { this["delete"](k); this.append(k, v); };
    Params.prototype.getAll = function (k) { return this.list.filter(function (p) { return p[0] === String(k); }).map(function (p) { return p[1]; }); };
    Params.prototype.get = function (k) { var all = this.getAll(k); return all.length ? all[0] : null; };
    Params.prototype.has = function (k) { return this.getAll(k).length > 0; };
    Params.prototype.forEach = function (fn) { this.list.forEach(function (p) { fn(p[1], p[0]); }); };
    Params.prototype.toString = function () {
      var encode = function (v) { return encodeURIComponent(v).replace(/%20/g, "+"); };
      return this.list.map(function (p) { return encode(p[0]) + "=" + encode(p[1]); }).join("&");
    };
    g.URLSearchParams = Params;
  }

  var SHIM = "hayase";
  var SHIM_VERSION = 1;
  var NZB_REASON = "Usenet (NZB) sources are not supported in Yorin";

  // ── Manifest ─────────────────────────────────────────────────────────────

  var KINDS = {
    torrent: "torrent",
    subtitle: "subtitle",
    subtitles: "subtitle",
    url: "webseed",
    webseed: "webseed",
    nzb: "nzb",
    usenet: "nzb",
  };

  function str(v) {
    return v === undefined || v === null ? "" : String(v);
  }

  function absUrl(href, base) {
    return typeof g.absUrl === "function" ? g.absUrl(href, base) : href;
  }

  /** Hayase `options` → Yorin settings rows (`text`, `bool`, `enum`). */
  function settingsFrom(options) {
    var out = [];
    if (!options || typeof options !== "object") return out;
    for (var key in options) {
      if (!Object.prototype.hasOwnProperty.call(options, key)) continue;
      var o = options[key] || {};
      var row = { key: key, label: str(o.description || o.label || key), type: "text", default: o["default"] === undefined ? "" : o["default"] };
      if (o.type === "boolean") {
        row.type = "bool";
        row["default"] = o["default"] === true;
      } else if (Array.isArray(o.values) || Array.isArray(o.options)) {
        row.type = "enum";
        row.options = (o.values || o.options).map(function (v) {
          return typeof v === "object" ? { value: str(v.value), label: str(v.label || v.value) } : { value: str(v), label: str(v) };
        });
      }
      out.push(row);
    }
    return out;
  }

  /** One manifest entry → what the Add sheet and the loader need. */
  function entryFrom(e, manifestUrl) {
    var type = str(e.type).toLowerCase();
    var kind = KINDS[type] || "unknown";
    var supported = kind === "torrent" || kind === "subtitle" || kind === "webseed";
    var reason = null;
    if (kind === "nzb") reason = NZB_REASON;
    else if (!supported) reason = "This Hayase source type (" + (type || "none") + ") is not supported in Yorin";
    else if (!e.code) {
      supported = false;
      reason = "The manifest entry has no code";
    }
    return {
      id: str(e.id || e.name),
      name: str(e.name || e.id),
      version: str(e.version),
      kind: kind,
      supported: supported,
      reason: reason,
      code: e.code ? absUrl(str(e.code), manifestUrl || "") : null,
      icon: e.icon ? absUrl(str(e.icon), manifestUrl || "") : null,
      update: e.update ? absUrl(str(e.update), manifestUrl || "") : null,
      languages: Array.isArray(e.languages) ? e.languages.map(str) : [],
      media: str(e.media || "both"),
      accuracy: str(e.accuracy || "medium"),
      nsfw: e.nsfw === true,
      settings: settingsFrom(e.options),
    };
  }

  /**
   * A Hayase manifest: version 2 is `{manifestVersion: 2, name?, extensions: [...]}`; the older form is a
   * bare array of entries. Returns `{manifestVersion, name, extensions}`; throws on anything else.
   */
  function parseManifest(json, manifestUrl) {
    var v = typeof json === "string" ? JSON.parse(json) : json;
    var version;
    var name = null;
    var entries;
    if (Array.isArray(v)) {
      version = 1;
      entries = v;
    } else if (v && typeof v === "object" && Array.isArray(v.extensions)) {
      version = Number(v.manifestVersion) || 1;
      if (version > 2) throw new Error("this Hayase manifest is version " + version + "; Yorin reads 1 and 2");
      name = v.name ? str(v.name) : null;
      entries = v.extensions;
    } else if (v && typeof v === "object" && v.code && v.type) {
      version = 1;
      entries = [v];
    } else {
      throw new Error("not a Hayase manifest");
    }
    return {
      manifestVersion: version,
      name: name,
      extensions: entries
        .filter(function (e) {
          return e && typeof e === "object";
        })
        .map(function (e) {
          return entryFrom(e, manifestUrl);
        }),
    };
  }

  // ── Loading an extension's code ──────────────────────────────────────────

  /** The base class extensions import (`import AbstractSource from './abstract.js'`). */
  function AbstractSource() {}
  AbstractSource.prototype.test = function () {
    return Promise.resolve(true);
  };
  AbstractSource.prototype.single = function () {
    return Promise.resolve([]);
  };
  AbstractSource.prototype.batch = function () {
    return Promise.resolve([]);
  };
  AbstractSource.prototype.movie = function () {
    return Promise.resolve([]);
  };

  /** ES module text → a function body: the abstract import, `export default` and `export { x as default }`. */
  function rewrite(code) {
    var src = String(code);
    src = src.replace(/^\s*import\s+([A-Za-z_$][\w$]*)\s+from\s+['"][^'"]*abstract(?:\.js)?['"]\s*;?/gm, "var $1 = __shim.AbstractSource;");
    var other = /^\s*import\s[^\n]*$/m.exec(src);
    if (other) throw new Error("this extension imports other files, which Yorin cannot load: " + other[0].replace(/^\s+/, ""));
    src = src.replace(/(^|[;\s])export\s+default\s+/, "$1__module.default = ");
    src = src.replace(/(^|[;\s])export\s*\{\s*([A-Za-z_$][\w$]*)\s+as\s+default\s*\}\s*;?/, "$1__module.default = $2;");
    src = src.replace(/(^|[;\s])export\s+(?=(const|let|var|class|function|async)\b)/g, "$1");
    return src;
  }

  var loaded = null;

  function load(entry, code) {
    var e = typeof entry === "string" ? JSON.parse(entry) : entry;
    var info = e && e.kind && "supported" in e ? e : entryFrom(e || {}, "");
    loaded = { info: info, impl: null };
    if (!info.supported) return info;
    var module = {};
    new Function("__module", "__shim", rewrite(code))(module, { AbstractSource: AbstractSource });
    var impl = module["default"];
    if (typeof impl === "function") impl = new impl();
    if (!impl || typeof impl !== "object") throw new Error("the extension has no default export");
    loaded.impl = impl;
    return info;
  }

  // ── Queries and results ──────────────────────────────────────────────────

  function sid() {
    return String(g.__SOURCE_ID || "");
  }

  function settingValues(info) {
    var bag = (g.__settings && g.__settings[sid()]) || {};
    var out = {};
    for (var i = 0; i < info.settings.length; i++) {
      var row = info.settings[i];
      out[row.key] = Object.prototype.hasOwnProperty.call(bag, row.key) ? bag[row.key] : row["default"];
    }
    return out;
  }

  /** The host's request → Hayase's TorrentQuery (with `fetch`). */
  function queryFrom(q, info) {
    var r = q || {};
    var res = str(r.resolution).replace(/p$/i, "");
    var out = {
      anilistId: Number(r.anilistId) || 0,
      titles: Array.isArray(r.titles) ? r.titles.map(str) : [],
      resolution: /^(2160|1080|720|540|480)$/.test(res) ? res : "",
      exclusions: Array.isArray(r.exclusions) ? r.exclusions.map(str) : [],
      fetch: g.fetch,
      settings: settingValues(info),
    };
    if (r.anidbAid !== undefined && r.anidbAid !== null) out.anidbAid = Number(r.anidbAid);
    if (r.anidbEid !== undefined && r.anidbEid !== null) out.anidbEid = Number(r.anidbEid);
    if (r.episode !== undefined && r.episode !== null) out.episode = Number(r.episode);
    if (r.episodeCount !== undefined && r.episodeCount !== null) out.episodeCount = Number(r.episodeCount);
    if (r.type === "sub" || r.type === "dub") out.type = r.type;
    if (r.tvdbId !== undefined && r.tvdbId !== null) out.tvdbId = Number(r.tvdbId);
    if (r.imdbId) out.imdbId = str(r.imdbId);
    return out;
  }

  // ── AniDB ids from the ani.zip mapping ───────────────────────────────────
  // Some extensions search by AniDB anime and episode id ("No anidbEid provided" otherwise). The
  // apps send an AniList id; like Hayase, the shim then reads the public ani.zip mapping for it and
  // fills `anidbAid` and `anidbEid` (the episode's) when the app sent none. One lookup per AniList id
  // in this context; a failed lookup is retried after five minutes and leaves the ids out.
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
      return out;
    });
  }

  var B32 = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

  /** 40 hex (any case) or 32 base32 characters, with or without urn:btih: → lower-case hex, else null. */
  function infoHash(raw) {
    var v = str(raw).replace(/^\s+|\s+$/g, "").replace(/^urn:btih:/i, "");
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
    var parts = m[1].split("&");
    for (var i = 0; i < parts.length; i++) {
      var kv = parts[i].split("=");
      var k = kv[0];
      var val;
      try {
        val = decodeURIComponent(kv.slice(1).join("=").replace(/\+/g, " "));
      } catch (e) {
        val = kv.slice(1).join("=");
      }
      if (k === "xt" && !out.xt) out.xt = val;
      else if (k === "tr") out.tr.push(val);
      else if (k === "ws") out.ws.push(val);
    }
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

  /** TorrentResult[] → {offers, skipped}. Duplicates by info hash keep the first. */
  function offersFrom(results, method, info) {
    var offers = [];
    var skipped = [];
    var seen = {};
    var items = Array.isArray(results) ? results : [];
    for (var i = 0; i < items.length; i++) {
      var r = items[i];
      if (!r || typeof r !== "object") continue;
      var title = str(r.title);
      var link = str(r.link);
      var magnet = magnetParams(link);
      var hash = infoHash(r.hash) || infoHash(magnet.xt);
      var webSeeds = magnet.ws.slice();
      if (info.kind === "webseed" && /^https?:\/\//i.test(link)) webSeeds.push(link);
      if (!hash) {
        if (info.kind === "webseed" && webSeeds.length) {
          offers.push({ title: title, url: webSeeds[0], infoHash: null, direct: true, size: count(r.size), date: isoDate(r.date), accuracy: str(r.accuracy || info.accuracy), sourceId: sid() });
        } else {
          skipped.push({ title: title, reason: "no info hash" });
        }
        continue;
      }
      if (seen[hash]) continue;
      seen[hash] = true;
      var sources = magnet.tr.map(function (t) {
        return "tracker:" + t;
      });
      offers.push({
        title: title,
        url: /^magnet:/i.test(link) ? link : "magnet:?xt=urn:btih:" + hash,
        infoHash: hash,
        fileIdx: null,
        sources: sources,
        webSeeds: webSeeds,
        torrentUrl: /^https?:\/\/.*\.torrent(?:[?#]|$)/i.test(link) ? link : null,
        seeders: count(r.seeders),
        leechers: count(r.leechers),
        downloads: count(r.downloads),
        size: count(r.size),
        date: isoDate(r.date),
        accuracy: /^(high|medium|low)$/.test(str(r.accuracy)) ? str(r.accuracy) : info.accuracy,
        batch: method === "batch" || r.type === "batch",
        best: r.type === "best",
        sourceId: sid(),
      });
    }
    return { offers: offers, skipped: skipped };
  }

  function guessSubtitleFormat(url, given) {
    var f = str(given).toLowerCase();
    if (f === "srt" || f === "ass" || f === "vtt") return f;
    if (f === "ssa") return "ass";
    if (/\.srt(?:[?#]|$)/i.test(url)) return "srt";
    if (/\.(ass|ssa)(?:[?#]|$)/i.test(url)) return "ass";
    return "vtt";
  }

  /** SubtitleResult[] → the subtitle tracks the players take. */
  function tracksFrom(results) {
    var out = [];
    var items = Array.isArray(results) ? results : [];
    for (var i = 0; i < items.length; i++) {
      var s = items[i];
      if (!s || typeof s !== "object") continue;
      var url = str(s.url || s.link);
      if (!/^https?:\/\//i.test(url)) continue;
      var lang = str(s.language || s.lang || "und");
      out.push({
        url: url,
        lang: lang,
        label: str(s.name || s.title || s.label || lang),
        format: guessSubtitleFormat(url, s.format || s.type),
        default: false,
      });
    }
    return out;
  }

  // ── The host-facing runtime ──────────────────────────────────────────────

  var TORRENT_METHODS = ["test", "single", "batch", "movie"];
  var SUBTITLE_METHODS = ["test", "subtitles"];

  function methodsOf(info, impl) {
    if (!info.supported || !impl) return [];
    var names = info.kind === "subtitle" ? SUBTITLE_METHODS : TORRENT_METHODS;
    return names.filter(function (n) {
      return n === "test" || typeof impl[n] === "function";
    });
  }

  function errorText(error) {
    if (error instanceof Error) return error.message;
    return str(error);
  }

  g.__hayaseShim = {
    shimVersion: SHIM_VERSION,
    parseManifest: parseManifest,
    load: load,
    infoHash: infoHash,
    AbstractSource: AbstractSource,
  };

  g.__hayaseRuntime = {
    /** JSON: {shim, shimVersion, info, methods, settings}. */
    describe: function () {
      if (!loaded) throw new Error("hayase shim: nothing loaded");
      return JSON.stringify({
        shim: SHIM,
        shimVersion: SHIM_VERSION,
        info: loaded.info,
        methods: methodsOf(loaded.info, loaded.impl),
        settings: loaded.info.settings,
      });
    },

    /**
     * `test` → true; `single`/`batch`/`movie` with [query] → {offers, skipped}; `subtitles` with [query] →
     * tracks. `callback(error, resultJSON)` runs once.
     */
    invoke: function (method, argsJSON, callback) {
      var finished = false;
      function finish(error, value) {
        if (finished) return;
        finished = true;
        callback(error, error === null ? JSON.stringify(value === undefined ? null : value) : null);
      }
      Promise.resolve()
        .then(function () {
          if (!loaded) throw new Error("nothing loaded");
          var info = loaded.info;
          if (!info.supported) throw new Error(info.reason);
          var impl = loaded.impl;
          if (methodsOf(info, impl).indexOf(method) < 0) throw new Error(method + " is not supported by this source");
          var args = JSON.parse(argsJSON || "[]");
          if (!Array.isArray(args)) throw new Error("arguments must be a JSON array");
          if (method === "test") {
            return Promise.resolve(typeof impl.test === "function" ? impl.test() : true).then(function (ok) {
              if (ok === false) throw new Error("the source's test failed");
              return true;
            });
          }
          return withAniDB(args[0]).then(function (q) {
            return Promise.resolve(impl[method](queryFrom(q, info))).then(function (results) {
              return method === "subtitles" ? tracksFrom(results) : offersFrom(results, method, info);
            });
          });
        })
        .then(
          function (value) {
            finish(null, value);
          },
          function (error) {
            var name = loaded ? loaded.info.name : "source";
            finish(loaded && !loaded.info.supported ? errorText(error) : name + " " + method + " failed: " + errorText(error), null);
          },
        );
    },
  };
})(typeof globalThis !== "undefined" ? globalThis : this);
