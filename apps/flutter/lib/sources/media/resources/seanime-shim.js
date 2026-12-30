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
// Plugins, Go and TypeScript extensions are refused in words (TypeScript needs converting to
// JavaScript first; a host that can do that passes `transpiled: true`).
//
// The extension code gets what Seanime documents for providers: `fetch`, `LoadDoc(html)` (a
// cheerio document) and `$getUserPreference(name)` for its `userConfig`. Helpers Yorin does not have
// (CryptoJS, $habari, $torrentUtils, ChromeDP) throw in words when used.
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
    if (language === "typescript") return "TypeScript extensions need converting to JavaScript, which Yorin can't do yet";
    if (language !== "javascript") return "Seanime extensions in " + language + " are not supported in Yorin";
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

  function mangaFetch(M) {
    return function (input, opts) {
      var o = opts || {};
      return M.request({ url: str(input), method: o.method || "GET", headers: o.headers || {}, body: o.body }).then(function (r) {
        var headers = r.headers || {};
        return {
          status: r.status,
          statusText: "",
          ok: r.status >= 200 && r.status < 300,
          url: r.url,
          headers: {
            get: function (name) {
              for (var k in headers) if (hasOwn(headers, k) && k.toLowerCase() === str(name).toLowerCase()) return headers[k];
              return null;
            },
          },
          text: function () {
            return Promise.resolve(r.body);
          },
          json: function () {
            return Promise.resolve(JSON.parse(r.body));
          },
        };
      });
    };
  }

  function installGlobals(prefs) {
    if (typeof g.fetch !== "function" && g.__mangaShim) g.fetch = mangaFetch(g.__mangaShim);
    g.LoadDoc = function (html) {
      return cheerio().load(str(html));
    };
    g.$getUserPreference = function (name) {
      var v = prefs(str(name));
      return v === undefined || v === null ? undefined : String(v);
    };
    missing("CryptoJS", "CryptoJS");
    missing("$habari", "the $habari title parser");
    missing("$torrentUtils", "$torrentUtils");
    missing("ChromeDP", "a browser (ChromeDP)");
    missing("$chromedp", "a browser (ChromeDP)");
  }

  function evaluate(code) {
    var fn = new Function(str(code) + "\n;return typeof Provider !== 'undefined' ? Provider : undefined;");
    var Provider = fn.call(g);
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

  function mangaAdapter(provider, info) {
    var M = g.__mangaShim;
    var seen = {};
    var fields = info.settings;

    function pref(name) {
      var v = M.stateGet("seanime.pref." + name);
      if (v !== undefined && v !== null) return v;
      var f = fields.filter(function (x) { return x.key === name; })[0];
      return f ? f["default"] : undefined;
    }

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
      search: function (query, page) {
        var q = B.trim(query);
        if (!q || Number(page) > 1) return Promise.resolve([]);
        return Promise.resolve(provider.search({ query: q, dub: dub() })).then(function (list) {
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

  function torrentRuntime(provider, info) {
    var s = settingsOf(provider);
    var canSmart = s.canSmartSearch === true;
    var filters = Array.isArray(s.smartSearchFilters) ? s.smartSearchFilters.map(str) : [];

    function media(q, method) {
      var titles = (q.titles || []).map(str).filter(Boolean);
      return {
        id: Number(q.anilistId) || 0,
        idMal: q.malId ? Number(q.malId) : undefined,
        status: undefined,
        format: method === "movie" ? "MOVIE" : "TV",
        englishTitle: titles[1],
        romajiTitle: titles[0] || "",
        episodeCount: q.episodeCount !== undefined && q.episodeCount !== null ? Number(q.episodeCount) : undefined,
        absoluteSeasonOffset: 0,
        synonyms: titles.slice(2),
        isAdult: false,
      };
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
          job = Promise.resolve().then(function () { return run(method, q); }).then(function (list) { return offers(list, method, q); });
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

  g.__seanimeShim = {
    shimVersion: SHIM_VERSION,
    parseManifest: parseManifest,
    /** Loads one extension: entry `{manifest, manifestUrl?, transpiled?}`, code the payload. */
    load: function (entryJSON, codeText) {
      var entry = typeof entryJSON === "string" ? JSON.parse(entryJSON) : entryJSON || {};
      var raw = entry.manifest || {};
      var info = parseManifest(raw, entry.manifestUrl);
      if (!info.supported && !(entry.transpiled === true && info.language === "typescript" && KINDS[info.type])) throw new Error(info.reason);
      var code = codeText ? str(codeText) : str(raw.payload);
      if (!code) throw new Error("the extension has no code (payload or payloadURI)");
      if (info.context === "manga") {
        if (!g.__mangaShim) throw new Error("Seanime manga providers load in a manga source context (after manga-base.js)");
        var holder = {};
        installGlobals(function (name) { return holder.pref ? holder.pref(name) : undefined; });
        var provider = evaluate(code);
        var made = mangaAdapter(provider, info);
        holder.pref = made.pref;
        return g.__mangaShim.register(made.adapter);
      }
      if (!g.__mediaRuntime) throw new Error("Seanime " + info.kind + " providers load in a media source context (after media-prelude.js)");
      installGlobals(function (name) { return settingValue(info, name); });
      var p = evaluate(code);
      if (info.kind === "stream") {
        g.__mediaExtension = streamExtension(p, info);
        return g.__mediaExtension;
      }
      g.__seanimeRuntime = torrentRuntime(p, info);
      return g.__seanimeRuntime;
    },
  };
})(typeof globalThis !== "undefined" ? globalThis : this);
