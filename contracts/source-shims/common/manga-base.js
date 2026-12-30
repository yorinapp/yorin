// Yorin source shims: manga base (manga-base 1).
//
// Loaded into a manga JS source context (the one that runs Yorin JS manga sources: host API 2,
// `__host` with http, webview, parseHtml, prefGet/prefSet, md5, base64, log) after shim-base.js and
// before a manga format's shim (Paperback, Mana, Suwatte, Seanime manga providers). It gives the
// format shims one way to fetch, keep state and register, and turns a small adapter into the
// `__extension.default` object the apps' existing manga loader already reads (api 2: describe,
// invoke, rateLimitFor, cookiesFor). So the apps need no new call sites for browse, search, the
// series page, chapters and pages; settings and the Cloudflare step add four optional invoke calls
// (contracts/source-shims/README.md, "Manga formats").
//
// Written for Yorin; no third-party code. Every app bundles this exact file and checks its SHA-256.
(function (g) {
  "use strict";

  var H = g.__host;
  var B = g.__shimBase;
  if (!H || typeof H.http !== "function") throw new Error("manga shim: __host is missing (load after the manga host prelude)");
  if (!B) throw new Error("manga shim: load shim-base.js first");
  var str = B.str;

  // ── Timers ───────────────────────────────────────────────────────────────
  // The manga host has no timers. With `__host.setTimer(ms, fn)` / `__host.clearTimer(id)` (optional,
  // the media host's calls) they are real. Without them, a delay under a second runs on the next
  // turn and a longer one never fires: those are request deadlines, and the host's own HTTP timeout
  // stands in for them.

  if (typeof g.setTimeout === "undefined") {
    var timers = {};
    var nextTimer = 1;
    var LONG_MS = 1000;
    g.setTimeout = function (fn, ms) {
      var args = Array.prototype.slice.call(arguments, 2);
      var id = nextTimer++;
      var delay = Number(ms) || 0;
      var run = function () {
        if (!(id in timers)) return;
        delete timers[id];
        if (typeof fn === "function") fn.apply(null, args);
      };
      if (typeof H.setTimer === "function") {
        timers[id] = { host: H.setTimer(delay, run) };
      } else if (delay < LONG_MS) {
        timers[id] = {};
        Promise.resolve().then(function () {
          return Promise.resolve();
        }).then(run);
      } else {
        timers[id] = { never: true };
      }
      return id;
    };
    g.clearTimeout = function (id) {
      var t = timers[id];
      if (!t) return;
      if (t.host !== undefined && typeof H.clearTimer === "function") H.clearTimer(t.host);
      delete timers[id];
    };
    g.setInterval = function () {
      return nextTimer++;
    };
    g.clearInterval = function () {};
  }
  if (typeof g.queueMicrotask === "undefined") {
    g.queueMicrotask = function (fn) {
      Promise.resolve().then(fn);
    };
  }

  // ── HTTP over __host.http ────────────────────────────────────────────────

  /**
   * request({url, method, headers, body, bodyBase64, responseType}) → {status, url, headers, body}.
   * Resolves for every HTTP status (the format decides); rejects on network errors and Cloudflare
   * checks, which the host already turns into its WebView step.
   */
  function request(o) {
    var headers = {};
    var given = o.headers || {};
    for (var k in given) {
      if (Object.prototype.hasOwnProperty.call(given, k) && given[k] !== undefined && given[k] !== null) headers[k] = str(given[k]);
    }
    var body = null;
    if (o.body !== undefined && o.body !== null) {
      if (typeof o.body === "string") body = o.body;
      else {
        body = JSON.stringify(o.body);
        var typed = false;
        for (var h in headers) if (h.toLowerCase() === "content-type") typed = true;
        if (!typed) headers["Content-Type"] = "application/json";
      }
    }
    var payload = {
      source: 0,
      url: str(o.url),
      method: str(o.method || "GET").toUpperCase(),
      headers: headers,
      body: body,
      bodyBase64: o.bodyBase64 || null,
      fetch: null,
      initiator: null,
      cookies: [],
      rateLimit: null,
      ensureSuccess: false,
      responseType: o.responseType === "base64" ? "base64" : "text",
    };
    return new Promise(function (resolve, reject) {
      H.http(JSON.stringify(payload), function (error, json) {
        if (error !== null && error !== undefined) return reject(new Error(str(error)));
        try {
          var r = JSON.parse(json);
          resolve({ status: Number(r.status) || 0, url: str(r.url || payload.url), headers: r.headers || {}, body: str(r.body) });
        } catch (e) {
          reject(new Error("the host sent an unreadable response for " + payload.url));
        }
      });
    });
  }

  /** The host's hidden WebView (`__host.webview`, host API 2): {url, script, timeoutMs, ...} → result. */
  function webview(payload) {
    if (typeof H.webview !== "function") return Promise.reject(new Error("This app has no WebView for extensions."));
    return new Promise(function (resolve, reject) {
      H.webview(JSON.stringify(payload), function (error, json) {
        if (error !== null && error !== undefined) return reject(new Error(str(error)));
        try {
          resolve(JSON.parse(json));
        } catch (e) {
          reject(new Error("the host sent an unreadable WebView result"));
        }
      });
    });
  }

  // ── State (prefs), kept as JSON text so every host's string prefs hold any value ─────────────

  function stateGet(key) {
    var raw = typeof H.prefGet === "function" ? H.prefGet(0, "shim." + key) : null;
    if (raw === null || raw === undefined) return undefined;
    try {
      var text = JSON.parse(raw);
      return typeof text === "string" ? JSON.parse(text) : text;
    } catch (e) {
      return undefined;
    }
  }

  function stateSet(key, value) {
    if (typeof H.prefSet !== "function") return;
    H.prefSet(0, "shim." + key, value === undefined ? "null" : JSON.stringify(JSON.stringify(value)));
  }

  // ── Mihon's source id from a stable key (md5, first 8 bytes, sign bit cleared) ───────────────

  function sourceId(key) {
    if (typeof H.md5 !== "function" || typeof BigInt === "undefined") return null;
    var hex = str(H.md5(key));
    if (!/^[0-9a-f]{16}/i.test(hex)) return null;
    // eslint-disable-next-line no-undef
    return (BigInt("0x" + hex.slice(0, 16)) & ((BigInt(1) << BigInt(63)) - BigInt(1))).toString();
  }

  // ── Shapes the manga loader reads ────────────────────────────────────────

  function number(n) {
    var v = Number(n);
    return isFinite(v) ? v : -1;
  }

  function chapterName(c) {
    var parts = [];
    if (c.volume !== undefined && c.volume !== null && isFinite(Number(c.volume)) && Number(c.volume) > 0) parts.push("Vol. " + Number(c.volume));
    if (c.number !== undefined && c.number !== null && isFinite(Number(c.number)) && Number(c.number) >= 0) parts.push("Chapter " + Number(c.number));
    var base = parts.join(" ");
    var title = B.trim(c.title);
    if (!base) return title || "Chapter";
    return title && title !== base ? base + ": " + title : base;
  }

  function smanga(item) {
    return {
      url: str(item.id),
      title: str(item.title),
      thumbnail_url: item.cover ? str(item.cover) : null,
      status: 0,
      update_strategy: 0,
      initialized: false,
    };
  }

  function listPage(r) {
    var items = (r && r.items) || [];
    return { mangas: items.filter(function (i) { return i && i.id !== undefined && i.id !== null && i.id !== ""; }).map(smanga), hasNextPage: !!(r && r.hasNext && items.length) };
  }

  var KEY_SEP = "\t";

  function chapterKey(mangaId, chapterId) {
    return str(mangaId) + KEY_SEP + str(chapterId);
  }

  function splitChapterKey(url) {
    var u = str(url);
    var i = u.indexOf(KEY_SEP);
    return i < 0 ? { mangaId: "", chapterId: u } : { mangaId: u.slice(0, i), chapterId: u.slice(i + 1) };
  }

  // ── Registration ─────────────────────────────────────────────────────────

  /**
   * adapter: {
   *   info: {key, name, lang, baseUrl, version, nsfw, userAgent?, headers?, rateLimits?},
   *   ready?: Promise, popular?(page), latest?(page), search(page, query, filters),
   *   filters?(), details(mangaId, manga), chapters(mangaId, manga), pages(mangaId, chapterId),
   *   imageRequest?(imageUrl, pageContext), form?(), cloudflareRequest?(), saveCookies?(cookies)
   * }
   * Lists resolve to {items: [{id, title, cover}], hasNext}; details to {title, cover, author, artist,
   * description, genres, status}; chapters to [{id, number, volume, title, scanlator, date}] newest
   * first; pages to [{url, headers?}]. A form resolves to {sections: [{title, footer, rows}]} with
   * shim-base rows, each with an optional `set(value)` that applies a change.
   */
  function register(adapter) {
    var info = adapter.info;
    var shim = str(info.shim);
    var formRows = {};
    var ready = Promise.resolve(adapter.ready).then(function () {}, function (e) {
      throw new Error("the source did not start: " + (e && e.message ? e.message : str(e)));
    });

    function describe() {
      return JSON.stringify({
        name: str(info.name),
        lang: str(info.lang || "all"),
        baseUrl: str(info.baseUrl),
        supportsLatest: !!adapter.latest,
        versionId: 1,
        id: sourceId(shim + ":" + str(info.key)),
        client: { userAgent: info.userAgent || null, headers: info.headers || {}, rateLimits: info.rateLimits || [] },
        preferences: [],
        hasImageTransform: false,
        shim: shim,
        shimVersion: info.shimVersion || 1,
        version: str(info.version),
        nsfw: info.nsfw === true,
        settingsForm: !!adapter.form,
        cloudflare: !!adapter.cloudflareRequest,
      });
    }

    function form() {
      if (!adapter.form) return Promise.resolve({ sections: [] });
      return Promise.resolve(adapter.form()).then(function (f) {
        formRows = {};
        var sections = ((f && f.sections) || []).map(function (s) {
          return {
            title: s.title === undefined ? null : s.title,
            footer: s.footer === undefined ? null : s.footer,
            rows: (s.rows || []).map(function (r) {
              formRows[r.key] = r;
              var out = {};
              for (var k in r) if (Object.prototype.hasOwnProperty.call(r, k) && k !== "set") out[k] = r[k];
              return out;
            }),
          };
        });
        return { sections: sections };
      });
    }

    var calls = {
      getPopularManga: function (a) {
        if (!adapter.popular) throw new Error("This source has no Popular list; search it instead");
        return Promise.resolve(adapter.popular(Number(a[0]) || 1)).then(listPage);
      },
      getLatestUpdates: function (a) {
        if (!adapter.latest) throw new Error("This source has no Latest list");
        return Promise.resolve(adapter.latest(Number(a[0]) || 1)).then(listPage);
      },
      getSearchManga: function (a) {
        return Promise.resolve(adapter.search(Number(a[0]) || 1, str(a[1]), Array.isArray(a[2]) ? a[2] : [])).then(listPage);
      },
      getFilterList: function () {
        return adapter.filters ? Promise.resolve(adapter.filters()) : [];
      },
      getMangaUpdate: function (a) {
        var manga = a[0] || {};
        var id = str(manga.url);
        var wantDetails = a[2] !== false;
        var wantChapters = a[3] === true;
        var details = wantDetails ? Promise.resolve(adapter.details(id, manga)) : Promise.resolve(null);
        var chapters = wantChapters ? Promise.resolve(adapter.chapters(id, manga)) : Promise.resolve([]);
        return Promise.all([details, chapters]).then(function (both) {
          var d = both[0];
          var out = {
            manga: {
              url: id,
              title: str((d && d.title) || manga.title),
              artist: d && d.artist ? str(d.artist) : manga.artist || null,
              author: d && d.author ? str(d.author) : manga.author || null,
              description: d && d.description ? str(d.description) : manga.description || null,
              genre: d && d.genres && d.genres.length ? d.genres.map(str).join(", ") : manga.genre || null,
              status: d ? Number(d.status) || 0 : Number(manga.status) || 0,
              thumbnail_url: (d && d.cover) || manga.thumbnail_url || null,
              update_strategy: 0,
              initialized: !!d,
            },
            chapters: (both[1] || []).map(function (c) {
              return {
                url: chapterKey(id, c.id),
                name: chapterName(c),
                date_upload: B.millis(c.date),
                chapter_number: number(c.number),
                scanlator: c.scanlator ? str(c.scanlator) : null,
              };
            }),
          };
          // The title's own page on the site (Paperback `shareUrl`), only when the source knows one.
          if (d && d.webUrl) out.manga.web_url = str(d.webUrl);
          return out;
        });
      },
      getPageList: function (a) {
        var key = splitChapterKey(a[0] && a[0].url);
        return Promise.resolve(adapter.pages(key.mangaId, key.chapterId)).then(function (pages) {
          return (pages || []).map(function (p, i) {
            var headers = p.headers && Object.keys(p.headers).length ? p.headers : null;
            return { index: i, url: headers ? JSON.stringify({ headers: headers }) : "", imageUrl: str(p.url) };
          });
        });
      },
      getImageUrl: function (a) {
        return str(a[0] && (a[0].imageUrl || a[0].url));
      },
      getImageRequest: function (a) {
        var page = a[0] || {};
        var ctx = {};
        try {
          ctx = page.url ? JSON.parse(page.url) : {};
        } catch (e) {
          ctx = {};
        }
        var url = str(page.imageUrl);
        var base = { url: url, headers: (ctx && ctx.headers) || {} };
        if (!adapter.imageRequest) return base;
        return Promise.resolve(adapter.imageRequest(url, base)).then(function (r) {
          return { url: str((r && r.url) || url), headers: (r && r.headers) || base.headers };
        });
      },
      getSettingsForm: function () {
        return form();
      },
      setSetting: function (a) {
        var r = formRows[str(a[0])];
        var go = r ? Promise.resolve() : form();
        return go.then(function () {
          r = formRows[str(a[0])];
          if (!r) throw new Error("no setting " + str(a[0]));
          if (r.type === "unsupported" || r.type === "label" || typeof r.set !== "function") throw new Error(B.forms.UNSUPPORTED);
          return Promise.resolve(r.set(B.forms.coerce(r, a[1]))).then(form);
        });
      },
      getCloudflareRequest: function () {
        return adapter.cloudflareRequest ? Promise.resolve(adapter.cloudflareRequest()) : null;
      },
      saveCloudflareCookies: function (a) {
        return adapter.saveCookies ? Promise.resolve(adapter.saveCookies(Array.isArray(a[0]) ? a[0] : [])).then(function () { return null; }) : null;
      },
    };

    g.__extension = {
      default: {
        api: 2,
        sources: [{ name: str(info.name), lang: str(info.lang || "all"), headers: info.headers || {} }],
        describe: function () {
          return describe();
        },
        invoke: function (index, method, argumentsJSON, callback) {
          var call = calls[method];
          if (index !== 0 || !call) {
            callback("Unknown call " + method + " on source " + index, null);
            return;
          }
          ready
            .then(function () {
              return call(JSON.parse(argumentsJSON || "[]"));
            })
            .then(
              function (result) {
                callback(null, JSON.stringify(result === undefined ? null : result));
              },
              function (error) {
                callback(str(info.name) + " " + method + " failed: " + (error && error.message ? error.message : str(error)), null);
              }
            );
        },
        rateLimitFor: function () {
          return null;
        },
        cookiesFor: function () {
          return "[]";
        },
      },
    };
    return g.__extension;
  }

  /** cheerio from the novel runtime's vendor.js (`__vendor.cheerio`), loaded before the shims. */
  function cheerio() {
    var v = g.__vendor;
    if (!v || !v.cheerio) throw new Error("this source needs an HTML parser: load the novel runtime's vendor.js first");
    return v.cheerio;
  }

  g.__mangaShim = {
    version: 1,
    request: request,
    webview: webview,
    stateGet: stateGet,
    stateSet: stateSet,
    register: register,
    cheerio: cheerio,
    chapterKey: chapterKey,
    splitChapterKey: splitChapterKey,
  };
})(typeof globalThis !== "undefined" ? globalThis : this);
