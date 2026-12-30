// Yorin source shim: IReader JS sources (shim 1).
//
// IReader has two kinds of sources: Kotlin extensions shipped as APK/JAR (JVM engine, plan step 4)
// and the same sources compiled to JavaScript with Kotlin/JS: one shared `runtime.js` plus one
// `<source>.js` per source, which registers itself with the runtime's `SourceBridge` from
// `initSource(httpClient)`. This shim runs the JavaScript kind in Yorin's novel runtime (the
// LNReader host every app already has), so a source shows up and reads like any LNReader plugin.
// (LNReader plugins listed by IReader are plain LNReader plugins: format `lnreader`.)
//
// Load order in a novel engine context: prelude.js, vendor.js, runtime.js (the novel runtime, with
// its `__novelHost`), then ireader-shim.js. The host then calls
// `__ireaderShim.load(entryJSON, runtimeCode, sourceCode)` with one index entry
// (`{id, name, lang, version, ...}`), the source list's shared runtime and the source's bundle; it
// returns what `__novelRuntime.load` returns, and the source is driven through
// `__novelRuntime.describe()` / `invoke()` from then on.
//
// The bridge calls (`getSourceInfo`, `search`, `getBookDetails`, `getChapters`, `getContent`) and
// the JSON they return follow IReader's published design for its JavaScript sources; they are marked
// `confirm` in format-links.json and must be checked against a real bundle before the format ships.
//
// Written fresh for Yorin; no IReader code is copied. Every app bundles this exact file and checks
// its SHA-256 (shims.sha256).
(function (g) {
  "use strict";

  var SHIM = "ireader";
  var SHIM_VERSION = 1;

  function str(v) {
    return v === undefined || v === null ? "" : String(v);
  }

  function hasOwn(o, k) {
    return Object.prototype.hasOwnProperty.call(o, k);
  }

  // ── Index ────────────────────────────────────────────────────────────────

  /**
   * An IReader repository index (an array of Mihon-style entries) → entries with `kinds` and
   * `supported`: an entry with a JavaScript bundle (`js`) runs here; APK/JAR-only entries need the
   * JVM host and say so.
   */
  function parseIndex(text, indexUrl) {
    var list = typeof text === "string" ? JSON.parse(text) : text;
    if (!Array.isArray(list)) throw new Error("not an IReader repository index");
    var base = str(indexUrl).replace(/[^\/]*$/, "");
    function resolve(file, dir) {
      if (!file) return null;
      if (/^https?:\/\//i.test(file)) return str(file);
      return base + (dir ? dir + "/" : "") + str(file);
    }
    return list.map(function (e) {
      var js = e.js || e.jsFile || null;
      return {
        id: str(e.id !== undefined ? e.id : e.pkg),
        pkg: str(e.pkg),
        name: str(e.name).replace(/^IReader:\s*/, ""),
        lang: str(e.lang || "all"),
        version: str(e.version),
        nsfw: e.nsfw === true || e.nsfw === 1,
        jsUrl: resolve(js, "js"),
        runtimeUrl: js ? resolve(e.runtime || "runtime.js", "js") : null,
        supported: !!js,
        reason: js ? null : "IReader APK and JAR extensions need the JVM host, which is not in Yorin yet",
      };
    });
  }

  // ── Finding the bridge in Kotlin/JS output ───────────────────────────────

  function findDeep(name, kind) {
    var seen = [];
    function walk(o, depth) {
      if (!o || (typeof o !== "object" && typeof o !== "function") || depth > 5) return null;
      if (seen.indexOf(o) >= 0) return null;
      seen.push(o);
      var direct;
      try {
        direct = o[name];
      } catch (e) {
        direct = undefined;
      }
      if (direct && (kind === "function" ? typeof direct === "function" : typeof direct === "object" || typeof direct === "function")) return direct;
      var keys;
      try {
        keys = Object.keys(o);
      } catch (e) {
        return null;
      }
      for (var i = 0; i < keys.length; i++) {
        var k = keys[i];
        if (k.charAt(0) === "_" || k === "window" || k === "self" || k === "globalThis" || k === "__vendor") continue;
        var v;
        try {
          v = o[k];
        } catch (e) {
          continue;
        }
        var found = walk(v, depth + 1);
        if (found) return found;
      }
      return null;
    }
    return walk(g, 0);
  }

  // ── The HTTP client the source is built with ─────────────────────────────

  function httpClient() {
    function request(r) {
      var o = { method: str(r.method || "GET").toUpperCase(), headers: r.headers || {} };
      if (r.body !== undefined && r.body !== null) o.body = typeof r.body === "string" ? r.body : JSON.stringify(r.body);
      return g.fetch(str(r.url), o).then(function (res) {
        return res.text().then(function (body) {
          var headers = {};
          if (res.headers && typeof res.headers.forEach === "function") res.headers.forEach(function (v, k) { headers[k] = v; });
          return { status: res.status, url: res.url, headers: headers, body: body };
        });
      });
    }
    return {
      request: request,
      get: function (url, headers) {
        return request({ url: url, method: "GET", headers: headers });
      },
      post: function (url, body, headers) {
        return request({ url: url, method: "POST", headers: headers, body: body });
      },
    };
  }

  // ── IReader models → LNReader plugin results ─────────────────────────────

  var STATUS = ["Unknown", "Ongoing", "Completed", "Licensed", "Publishing Finished", "Cancelled", "On Hiatus"];

  function parsed(v) {
    return Promise.resolve(v).then(function (x) {
      return typeof x === "string" ? JSON.parse(x) : x;
    });
  }

  function escapeHtml(t) {
    return str(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  }

  function novels(page) {
    return ((page && page.mangas) || []).map(function (m) {
      return { name: str(m.title), path: str(m.key), cover: m.cover ? str(m.cover) : undefined };
    });
  }

  function plugin(bridge, entry, info) {
    var id = str(entry.sourceId || entry.id);
    return {
      id: str(entry.id),
      name: str(entry.name || info.name),
      icon: str(entry.icon || ""),
      site: str(info.baseUrl || entry.baseUrl || ""),
      version: str(entry.version || "1.0.0"),
      lang: str(info.lang || entry.lang || ""),
      shim: SHIM,
      shimVersion: SHIM_VERSION,
      popularNovels: function (pageNo) {
        return parsed(bridge.search(id, "", Number(pageNo) || 1)).then(novels);
      },
      searchNovels: function (term, pageNo) {
        return parsed(bridge.search(id, str(term), Number(pageNo) || 1)).then(novels);
      },
      parseNovel: function (path) {
        var book = JSON.stringify({ key: str(path), title: "" });
        return Promise.all([parsed(bridge.getBookDetails(id, book)), parsed(bridge.getChapters(id, book))]).then(function (both) {
          var b = both[0] || {};
          var chapters = (both[1] || []).map(function (c) {
            var out = { name: str(c.name), path: str(c.key) };
            if (Number(c.dateUpload) > 0) out.releaseTime = new Date(Number(c.dateUpload)).toISOString();
            if (isFinite(Number(c.number)) && Number(c.number) >= 0) out.chapterNumber = Number(c.number);
            return out;
          });
          return {
            path: str(path),
            name: str(b.title),
            cover: b.cover ? str(b.cover) : undefined,
            author: b.author ? str(b.author) : undefined,
            artist: b.artist ? str(b.artist) : undefined,
            summary: b.description ? str(b.description) : undefined,
            genres: Array.isArray(b.genres) ? b.genres.map(str).join(",") : undefined,
            status: STATUS[Number(b.status)] || "Unknown",
            chapters: chapters,
          };
        });
      },
      parseChapter: function (path) {
        return parsed(bridge.getContent(id, JSON.stringify({ key: str(path), name: "" }))).then(function (pages) {
          var parts = [];
          (pages || []).forEach(function (p) {
            if (p === null || p === undefined) return;
            if (typeof p === "string") parts.push("<p>" + escapeHtml(p) + "</p>");
            else if (p.text !== undefined) parts.push("<p>" + escapeHtml(p.text) + "</p>");
            else if (p.url) parts.push('<img src="' + escapeHtml(p.url) + '">');
          });
          return parts.join("\n");
        });
      },
    };
  }

  g.__ireaderShim = {
    shimVersion: SHIM_VERSION,
    parseIndex: parseIndex,
    plugin: null,
    /** Runs the shared runtime and the source, then loads the result into the novel runtime. */
    load: function (entryJSON, runtimeCode, sourceCode) {
      var entry = typeof entryJSON === "string" ? JSON.parse(entryJSON) : entryJSON || {};
      if (!g.__novelRuntime) throw new Error("ireader shim: load after the novel runtime (runtime.js)");
      if (typeof g.fetch !== "function") throw new Error("ireader shim: the novel runtime's fetch is missing");
      var indirect = eval;
      if (runtimeCode) indirect(str(runtimeCode));
      indirect(str(sourceCode));
      var init = findDeep("initSource", "function");
      var bridge = findDeep("SourceBridge", "object");
      if (!init) throw new Error("not an IReader JS source: initSource is missing");
      if (!bridge || typeof bridge.search !== "function") throw new Error("not an IReader JS source: SourceBridge is missing (load the source list's runtime.js too)");
      init(httpClient());
      var info = {};
      try {
        var raw = typeof bridge.getSourceInfo === "function" ? bridge.getSourceInfo(str(entry.sourceId || entry.id)) : null;
        info = (typeof raw === "string" ? JSON.parse(raw) : raw) || {};
      } catch (e) {
        info = {};
      }
      g.__ireaderShim.plugin = plugin(bridge, entry, info);
      return g.__novelRuntime.load("exports.default = globalThis.__ireaderShim.plugin;", str(entry.id));
    },
  };
  if (!hasOwn(g, "__ireaderShim")) throw new Error("ireader shim: could not install");
})(typeof globalThis !== "undefined" ? globalThis : this);
