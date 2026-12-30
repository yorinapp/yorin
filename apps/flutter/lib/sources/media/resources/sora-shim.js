// Yorin source shim: Sora modules as Yorin media sources (shim 1, mediaApi 1).
//
// Loaded into a media source's JavaScript context after media-prelude.js, the module's JSON
// (`globalThis.__soraModule = {...}`) and the module's own script, in that order
// (contracts/source-shims/README.md). It reads the Sora functions the script defined
// (searchResults, extractDetails, extractEpisodes, extractStreamUrl) and registers a mediaApi 1
// source through `__mediaExtension`, so the apps' existing `__mediaRuntime.describe()` and
// `invoke()` drive it with no new host code.
//
// Written fresh for Yorin from Sora's published module documentation (module JSON fields, the
// four functions, normal and async modes, fetchv2, softsub and multi-stream results). No Sora
// code is copied. Every app bundles this exact file and checks its SHA-256 (shims.sha256).
(function (g) {
  "use strict";

  var SHIM = "sora";
  var SHIM_VERSION = 1;

  var m = g.__soraModule;
  if (typeof m === "string") m = JSON.parse(m);
  if (!m || typeof m !== "object") throw new Error("sora shim: __soraModule is missing");
  if (!m.sourceName) throw new Error("sora shim: the module has no sourceName");

  function fn(name) {
    return typeof g[name] === "function" ? g[name] : null;
  }

  var searchResults = fn("searchResults");
  var extractDetails = fn("extractDetails");
  var extractEpisodes = fn("extractEpisodes");
  var extractStreamUrl = fn("extractStreamUrl");
  var missing = [];
  if (!searchResults) missing.push("searchResults");
  if (!extractDetails) missing.push("extractDetails");
  if (!extractEpisodes) missing.push("extractEpisodes");
  if (!extractStreamUrl) missing.push("extractStreamUrl");
  if (missing.length) throw new Error("not a Sora module: " + missing.join(", ") + " missing");

  var asyncAll = m.asyncJS === true;
  var asyncStream = asyncAll || m.streamAsyncJS === true;
  var baseUrl = String(m.baseUrl || "");
  var preludeFetch = g.fetch;

  // ── Sora's fetch globals ─────────────────────────────────────────────────

  function splitOptions(a, b, c, d) {
    // fetchv2(url, headers, method, body) and fetch(url, headers) or fetch(url, {method, headers, body}).
    var headers = a || {};
    var method = b;
    var body = c;
    if (a && typeof a === "object" && (a.headers || a.method || a.body !== undefined) && b === undefined) {
      headers = a.headers || {};
      method = a.method;
      body = a.body;
    }
    var opts = { headers: headers, method: method || "GET" };
    if (body !== undefined && body !== null) opts.body = typeof body === "string" ? body : JSON.stringify(body);
    if (d === false) opts.followRedirects = false;
    return opts;
  }

  /** fetchv2(url, headers, method, body, redirect): a response with status, headers, text() and json(). */
  g.fetchv2 = function (url, headers, method, body, redirect) {
    return preludeFetch(String(url), splitOptions(headers, method, body, redirect));
  };

  /**
   * Sora's older fetch(url, headers) resolved to the body text. Modules use it both ways
   * (`JSON.parse(await fetch(u))` and `(await fetch(u)).text()`), so it resolves to a String object
   * that also has text(), json(), status, ok and headers.
   */
  g.fetch = function (url, options) {
    return preludeFetch(String(url), splitOptions(options)).then(function (r) {
      var s = new String(r.body);
      s.status = r.status;
      s.ok = r.ok;
      s.headers = r.headers;
      s.url = r.url;
      s.text = function () {
        return Promise.resolve(r.body);
      };
      s.json = function () {
        return r.json();
      };
      return s;
    });
  };

  // ── Helpers ──────────────────────────────────────────────────────────────

  var LANGS = {
    english: "en", japanese: "ja", spanish: "es", french: "fr", german: "de", italian: "it", portuguese: "pt",
    arabic: "ar", russian: "ru", turkish: "tr", hindi: "hi", indonesian: "id", vietnamese: "vi", korean: "ko",
    chinese: "zh", polish: "pl", thai: "th", dutch: "nl", persian: "fa", hungarian: "hu", czech: "cs",
  };

  /** "English (DUB)" → "en"; an unknown or missing language → "all". */
  function langCode(text) {
    var word = /^[\s]*([A-Za-z]+)/.exec(String(text || ""));
    var code = word && LANGS[word[1].toLowerCase()];
    if (code) return code;
    return /^[a-z]{2}$/i.test(String(text || "")) ? String(text).toLowerCase() : "all";
  }

  /** The kind a label or the module's language names: "dub", "raw" or "sub". */
  function kindOf(text, fallback) {
    var t = String(text || "");
    if (/\bdub/i.test(t)) return "dub";
    if (/\braw\b/i.test(t)) return "raw";
    if (/\bsub/i.test(t)) return "sub";
    return fallback;
  }

  /** "anime" → "anime", "movies" → "movie", "shows"/"tv"/"series" → "tv"; combinations become a list. */
  function typesOf(text) {
    var t = String(text || "anime").toLowerCase();
    var out = [];
    if (/anime/.test(t)) out.push("anime");
    if (/movie|film/.test(t)) out.push("movie");
    if (/show|tv|series|drama/.test(t)) out.push("tv");
    if (!out.length) out.push("anime");
    return out.length === 1 ? out[0] : out;
  }

  /** Sora async functions return JSON text; some return the value itself. */
  function parsed(value) {
    if (typeof value !== "string") return value;
    var t = value.replace(/^\s+|\s+$/g, "");
    if (t.charAt(0) === "{" || t.charAt(0) === "[") {
      try {
        return JSON.parse(t);
      } catch (e) {
        return value;
      }
    }
    return value;
  }

  function list(value) {
    var v = parsed(value);
    return Array.isArray(v) ? v : [];
  }

  function abs(href) {
    return g.absUrl(String(href || ""), baseUrl);
  }

  function textOf(response, url) {
    return response.text().then(function (body) {
      if (!response.ok) throw new Error("HTTP " + response.status + " for " + url);
      return body;
    });
  }

  /** Normal mode: the shim fetches the page and hands the HTML to the module's function. */
  function page(url) {
    return preludeFetch(url, { headers: m.headers || {} }).then(function (r) {
      return textOf(r, url);
    });
  }

  function isUrl(text) {
    return typeof text === "string" && /^(https?:)?\/\//i.test(text.replace(/^\s+/, ""));
  }

  // Titles and covers seen in search, so a detail page (which Sora does not title) has them.
  var seen = {};

  function sid() {
    return String(g.__SOURCE_ID || "");
  }

  // ── mediaApi methods ─────────────────────────────────────────────────────

  function getInfo() {
    return {
      name: String(m.sourceName),
      lang: langCode(m.language),
      baseUrl: baseUrl,
      logo: m.iconUrl ? String(m.iconUrl) : null,
      type: typesOf(m.type),
      version: String(m.version || "1.0.0"),
      shim: SHIM,
      shimVersion: SHIM_VERSION,
      author: m.author && m.author.name ? String(m.author.name) : null,
      quality: m.quality ? String(m.quality) : null,
      downloads: m.downloadSupport === true,
    };
  }

  function search(query, pageNo) {
    var q = String(query === undefined || query === null ? "" : query).replace(/^\s+|\s+$/g, "");
    if (!q || Number(pageNo) > 1) return Promise.resolve([]);
    var run;
    if (asyncAll) run = Promise.resolve(searchResults(q));
    else {
      var template = String(m.searchBaseUrl || "");
      if (template.indexOf("%s") < 0) return Promise.reject(new Error("the module has no searchBaseUrl with %s"));
      var url = template.split("%s").join(encodeURIComponent(q));
      run = page(url).then(function (html) {
        return searchResults(html);
      });
    }
    return run.then(function (value) {
      var out = [];
      var items = list(value);
      for (var i = 0; i < items.length; i++) {
        var r = items[i];
        if (!r || !r.href) continue;
        var href = abs(r.href);
        var title = String(r.title || "").replace(/^\s+|\s+$/g, "");
        var cover = r.image ? abs(r.image) : null;
        seen[href] = { title: title, cover: cover };
        var t = typesOf(m.type);
        out.push({ id: href, url: href, title: title, cover: cover, type: Array.isArray(t) ? t[0] : t, sourceId: sid() });
      }
      return out;
    });
  }

  function pageTitle(html) {
    var og = /<meta[^>]+property=["']og:title["'][^>]+content=["']([^"']*)["']/i.exec(html || "");
    if (og) return g.htmlText(og[1]);
    var t = /<title[^>]*>([\s\S]*?)<\/title>/i.exec(html || "");
    return t ? g.htmlText(t[1]) : "";
  }

  function episodesFrom(value) {
    var out = [];
    var items = list(value);
    for (var i = 0; i < items.length; i++) {
      var e = items[i];
      if (!e || !e.href) continue;
      var n = Number(e.number);
      var ep = { url: abs(e.href), number: isFinite(n) ? n : i + 1 };
      if (e.title) ep.title = String(e.title);
      if (e.image) ep.thumbnail = abs(e.image);
      out.push(ep);
    }
    return out;
  }

  function detailFrom(url, detailsValue, episodesValue, html) {
    var d = list(detailsValue)[0] || parsed(detailsValue) || {};
    if (typeof d !== "object") d = {};
    var known = seen[url] || {};
    var aliases = String(d.aliases || "").replace(/^\s+|\s+$/g, "");
    var aired = String(d.airdate || "").replace(/^\s+|\s+$/g, "");
    var year = /\b(19|20)\d{2}\b/.exec(aired);
    return {
      title: known.title || (html ? pageTitle(html) : "") || "",
      url: url,
      cover: known.cover || null,
      description: d.description ? String(d.description).replace(/^\s+|\s+$/g, "") : "",
      altTitles: aliases && aliases !== "N/A" ? aliases.split(/\s*,\s*/) : [],
      aired: aired && aired !== "N/A" ? aired : null,
      year: year ? year[0] : null,
      episodes: episodesFrom(episodesValue),
    };
  }

  function getDetail(url) {
    var u = abs(url);
    if (asyncAll) {
      return Promise.all([extractDetails(u), extractEpisodes(u)]).then(function (both) {
        return detailFrom(u, both[0], both[1], null);
      });
    }
    return page(u).then(function (html) {
      return Promise.all([extractDetails(html), extractEpisodes(html)]).then(function (both) {
        return detailFrom(u, both[0], both[1], html);
      });
    });
  }

  function getEpisodes(url) {
    var u = abs(url);
    if (asyncAll) return Promise.resolve(extractEpisodes(u)).then(episodesFrom);
    return page(u).then(function (html) {
      return Promise.resolve(extractEpisodes(html)).then(episodesFrom);
    });
  }

  /** Sora subtitles: a URL, a list of URLs, label/URL pairs, or objects. */
  function subtitlesFrom(value) {
    var v = parsed(value);
    var fallbackLang = langCode(m.language) === "all" ? "en" : langCode(m.language);
    if (!v) return [];
    if (typeof v === "string") return isUrl(v) ? [{ url: abs(v), lang: fallbackLang, label: "Subtitles", default: true }] : [];
    if (!Array.isArray(v)) v = [v];
    var out = [];
    for (var i = 0; i < v.length; i++) {
      var s = v[i];
      if (typeof s === "string") {
        if (isUrl(s)) out.push({ url: abs(s), lang: fallbackLang, label: "Subtitles" });
        else if (isUrl(v[i + 1])) {
          out.push({ url: abs(v[i + 1]), lang: langCode(s) === "all" ? fallbackLang : langCode(s), label: s });
          i++;
        }
      } else if (s && (s.url || s.file)) {
        var label = String(s.label || s.title || s.lang || s.language || "Subtitles");
        out.push({ url: abs(s.url || s.file), lang: langCode(s.lang || s.language || label) === "all" ? fallbackLang : langCode(s.lang || s.language || label), label: label });
      }
    }
    if (out.length) out[0]["default"] = true;
    return out;
  }

  /** extractStreamUrl results in mediaApi video sources (the prelude then normalises containers). */
  function sourcesFrom(value) {
    var v = parsed(value);
    var moduleKind = kindOf(m.language, "sub");
    var quality = m.quality ? String(m.quality) : "auto";
    if (!v) return [];
    if (typeof v === "string") {
      return isUrl(v) ? [{ url: abs(v), quality: quality, kind: moduleKind, label: String(m.sourceName), subtitles: [] }] : [];
    }
    if (Array.isArray(v)) v = { streams: v };
    var subtitles = subtitlesFrom(v.subtitles || v.subtitle);
    var headers = v.headers || {};
    var out = [];
    function add(url, label, hdrs) {
      if (!isUrl(url)) return;
      out.push({
        url: abs(url),
        quality: quality,
        kind: kindOf(label, moduleKind),
        label: label ? String(label) : String(m.sourceName),
        headers: hdrs || headers,
        subtitles: subtitles,
      });
    }
    if (v.stream) add(v.stream, v.title || null, v.headers);
    var streams = Array.isArray(v.streams) ? v.streams : [];
    for (var i = 0; i < streams.length; i++) {
      var s = streams[i];
      if (typeof s === "string") {
        if (isUrl(s)) add(s, null);
        else if (isUrl(streams[i + 1])) {
          add(streams[i + 1], s);
          i++;
        }
      } else if (s && typeof s === "object") {
        add(s.streamUrl || s.url || s.stream, s.title || s.label || s.name || null, s.headers);
      }
    }
    return out;
  }

  function getVideoSources(episodeUrl) {
    var u = abs(episodeUrl);
    var run = asyncStream
      ? Promise.resolve(extractStreamUrl(u))
      : page(u).then(function (html) {
          return extractStreamUrl(html);
        });
    return run.then(sourcesFrom);
  }

  g.__mediaExtension = {
    mediaApi: 1,
    getInfo: getInfo,
    search: search,
    getDetail: getDetail,
    getEpisodes: getEpisodes,
    getVideoSources: getVideoSources,
  };
})(typeof globalThis !== "undefined" ? globalThis : this);
