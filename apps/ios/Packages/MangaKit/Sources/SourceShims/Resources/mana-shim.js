// Yorin source shim: Mana sources (shim 1).
//
// Loaded into a manga JS source context after shim-base.js and manga-base.js (Mana sources bundle
// their own libraries, so vendor.js is not needed). The host then calls
// `__manaShim.load(entryJSON, codeText)`: `entry` is `{source, repoUrl}` (one item of the
// repository's sources.json and the repository address), `code` the bundle
// (`<repo>/sources/<path>.mana`). That sets `__extension.default`, so the source runs through the
// existing manga loader (manga-base.js).
//
// It provides what a Mana source expects from the app: `__manaHTTPBridge` (the message bridge the
// source's bundled HTTP client talks to), `ObjectStore` and `SecureStore`, and `WebViewPage` on the
// host's hidden WebView. Content sources map onto browse (sort options), search (the search form
// as filters), the series page, chapters and image pages; the preference menu onto settings rows.
//
// Written fresh for Yorin from Mana's published MIT types (`@mana-app/types` 0.1). No Mana code is
// copied. Every app bundles this exact file and checks its SHA-256 (shims.sha256).
(function (g) {
  "use strict";

  var SHIM = "mana";
  var SHIM_VERSION = 1;
  var B = g.__shimBase;
  var M = g.__mangaShim;
  if (!B || !M) throw new Error("mana shim: load shim-base.js and manga-base.js first");
  var str = B.str;
  var F = B.forms;

  function hasOwn(o, k) {
    return Object.prototype.hasOwnProperty.call(o, k);
  }

  // ── The HTTP bridge (`__manaHTTPBridge.send(message)`) ───────────────────

  var OP = { Fetch: 0, Read: 1, Release: 2, Cancel: 3, CreateBody: 4, RetainBody: 5, Invalidate: 6, BeginOperation: 7, EndOperation: 8, Decrypt: 9, DeriveKey: 10 };
  var METHODS = ["GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"];
  var bodies = {};
  var nextBody = 1;

  function headerObject(h) {
    var out = {};
    if (Array.isArray(h)) {
      for (var i = 0; i < h.length; i++) if (h[i] && h[i].length >= 2) out[str(h[i][0])] = str(h[i][1]);
    } else if (h && typeof h === "object") {
      for (var k in h) if (hasOwn(h, k)) out[k] = Array.isArray(h[k]) ? h[k].join(", ") : str(h[k]);
    }
    return out;
  }

  g.__manaHTTPBridge = {
    metadataOnly: false,
    requiresOperation: false,
    binary: false,
    crypto: [],
    now: function () {
      return Date.now();
    },
    send: function (m) {
      var op = m && m.operation;
      if (op === OP.Fetch) {
        var o = {
          url: str(m.url),
          method: typeof m.method === "number" ? METHODS[m.method] || "GET" : str(m.method || "GET").toUpperCase(),
          headers: headerObject(m.headers),
          // Always bytes: a body can be binary (encrypted answers), which text decoding would destroy.
          responseType: "base64",
        };
        if (typeof m.body === "string") o.body = m.body;
        else if (m.bytes) o.bodyBase64 = B.bytesToBase64(m.bytes);
        return M.request(o).then(function (r) {
          var id = "b" + nextBody++;
          bodies[id] = r.body;
          return { bodyID: id, sessionID: "yorin", status: r.status, url: r.url, headers: headerObject(r.headers) };
        });
      }
      if (op === OP.Read) {
        if (!hasOwn(bodies, m.bodyID)) return Promise.reject(new Error("Response body is no longer available"));
        // Readers: 0 text, 1 base64, 2 bytes.
        var b64 = bodies[m.bodyID];
        return Promise.resolve({ value: m.reader === 1 ? b64 : m.reader === 2 ? B.base64ToBytes(b64) : B.utf8Decode(B.base64ToBytes(b64)) });
      }
      if (op === OP.CreateBody) {
        var bid = "b" + nextBody++;
        // A body handed back by the source: `bytes`, or base64 in `value`.
        bodies[bid] = m.bytes ? B.bytesToBase64(m.bytes) : str(m.value !== undefined ? m.value : m.base64 !== undefined ? m.base64 : B.bytesToBase64(B.utf8Encode(str(m.text))));
        return Promise.resolve({ bodyID: bid });
      }
      if (op === OP.Release) {
        delete bodies[m.bodyID];
        return Promise.resolve({});
      }
      if (op === OP.Cancel || op === OP.RetainBody || op === OP.Invalidate || op === OP.BeginOperation || op === OP.EndOperation) return Promise.resolve({});
      return Promise.reject(new Error("Mana bridge operation " + op + " is not supported in Yorin yet"));
    },
  };

  // ── Stores ───────────────────────────────────────────────────────────────

  function store(prefix) {
    function get(k) {
      var v = M.stateGet(prefix + str(k));
      return v === undefined ? null : v;
    }
    function typed(check, name) {
      return function (k) {
        var v = get(k);
        if (v === null) return Promise.resolve(null);
        if (!check(v)) return Promise.reject(new Error("the stored value for " + k + " is not a " + name));
        return Promise.resolve(v);
      };
    }
    return {
      get: function (k) {
        return Promise.resolve(get(k));
      },
      set: function (k, v) {
        M.stateSet(prefix + str(k), v);
        return Promise.resolve();
      },
      remove: function (k) {
        M.stateSet(prefix + str(k), null);
        return Promise.resolve();
      },
      string: typed(function (v) { return typeof v === "string"; }, "string"),
      boolean: typed(function (v) { return typeof v === "boolean"; }, "boolean"),
      number: typed(function (v) { return typeof v === "number"; }, "number"),
      stringArray: typed(function (v) { return Array.isArray(v) && v.every(function (x) { return typeof x === "string"; }); }, "string list"),
    };
  }

  g.ObjectStore = store("mana.");
  g.SecureStore = store("manasecure.");

  // ── WebViewPage on the hidden WebView ────────────────────────────────────

  function pollFor(script) {
    return (
      "(function(){var w=window;if(w.__yorinMana!==undefined)return w.__yorinMana;if(!w.__yorinManaStarted){w.__yorinManaStarted=true;" +
      "var done=function(o){w.__yorinMana=JSON.stringify(o)};try{Promise.resolve((0,eval)(" + JSON.stringify(script) + "))" +
      ".then(function(v){done({ok:true,value:v===undefined?null:v})},function(e){done({ok:false,error:String(e&&e.message||e)})})}" +
      "catch(e){done({ok:false,error:String(e&&e.message||e)})}}return w.__yorinMana===undefined?'':w.__yorinMana})()"
    );
  }

  g.WebViewPage = {
    create: function (options) {
      var url = null;
      var timeoutMs = Math.round((Number(options && options.timeout) || 30) * 1000);
      function run(script) {
        if (!url) return Promise.reject(new Error("WebViewPage: call goto(url) first"));
        return M.webview({ url: url, pollScript: pollFor(script), timeoutMs: timeoutMs }).then(function (r) {
          var out;
          try {
            out = JSON.parse(str(r && r.result));
          } catch (e) {
            throw new Error(r && r.timedOut ? "the page did not finish in time" : "the page sent back no result");
          }
          if (!out.ok) throw new Error(out.error || "the page script failed");
          return out.value;
        });
      }
      return Promise.resolve({
        goto: function (u) {
          url = str(u);
          return Promise.resolve();
        },
        evaluate: function (fn) {
          var args = Array.prototype.slice.call(arguments, 1);
          return run("(" + String(fn) + ").apply(null," + JSON.stringify(args) + ")");
        },
        evaluateScript: function (script, args) {
          return run("(function(){" + str(script) + "}).apply(null," + JSON.stringify(args || []) + ")");
        },
        close: function () {
          url = null;
          return Promise.resolve();
        },
      });
    },
  };

  // ── Settings: the preference menu ────────────────────────────────────────

  // UIComponentType: 0 select, 1 multi-select, 2 stepper, 3 toggle, 4 text field, 5 button,
  // 6 date picker, 7 include/exclude multi-select.
  function formRows(form) {
    var sections = [];
    ((form && form.sections) || []).forEach(function (s) {
      var rows = [];
      var children = (s.children || []).slice();
      children.forEach(function (c) {
        if (!c) return;
        if (c.kind === "group") {
          (c.children || []).forEach(function (x) { children.push(x); });
          return;
        }
        var set = function (v) {
          return typeof c.didChange === "function" ? c.didChange(v) : undefined;
        };
        var r;
        if (c.type === 0) r = F.select(c.id, c.title, c.value, c.options, c.subtitle);
        else if (c.type === 1) r = F.multiSelect(c.id, c.title, c.value, c.options, c.minSelectionCount, c.maxSelectionCount, c.subtitle);
        else if (c.type === 2) r = F.stepper(c.id, c.title, c.value, c.lowerBound, c.upperBound, c.step, c.subtitle);
        else if (c.type === 3) r = F.toggle(c.id, c.title, c.value, c.subtitle);
        else if (c.type === 4) r = F.text(c.id, c.title, c.value, c.secure === true, c.placeholder, c.subtitle);
        else r = F.unsupported(c.id, c.title);
        if (r.type !== "unsupported") r.set = set;
        rows.push(r);
      });
      if (rows.length) sections.push(F.section(s.header, rows, s.footer));
    });
    return { sections: sections };
  }

  // ── Filters: the search form → the manga loader's filters, and back ──────

  // FilterType: 0 toggle, 1 select, 2 multi-select, 3 include/exclude, 4 text, 5 stepper, 6 date.
  function searchFields(form) {
    var out = [];
    ((form && form.sections) || []).forEach(function (s) {
      if (s.type === 1 && s.field) out.push(s.field);
      (s.children || []).forEach(function (c) {
        if (c && c.kind === "group") (c.children || []).forEach(function (x) { out.push(x); });
        else if (c) out.push(c);
      });
    });
    return out;
  }

  function filterList(fields, sorts) {
    var list = [];
    if (sorts.length) list.push({ type: "sort", name: "Sort", values: sorts.map(function (o) { return str(o.title); }), state: { index: Math.max(0, sorts.findIndex(function (o) { return o.isDefault; })), ascending: false } });
    fields.forEach(function (f) {
      var opts = f.options || [];
      if (f.type === 0) list.push({ type: "checkbox", name: str(f.title), state: false });
      else if (f.type === 1) list.push({ type: "select", name: str(f.title), values: ["Any"].concat(opts.map(function (o) { return str(o.title); })), state: 0 });
      else if (f.type === 2) list.push({ type: "group", name: str(f.title), state: opts.map(function (o) { return { type: "checkbox", name: str(o.title), state: false }; }) });
      else if (f.type === 3) list.push({ type: "group", name: str(f.title), state: opts.map(function (o) { return { type: "tristate", name: str(o.title), state: 0 }; }) });
      else if (f.type === 4 || f.type === 5) list.push({ type: "text", name: str(f.title), state: "" });
      else list.push({ type: "header", name: str(f.title) + ": " + F.UNSUPPORTED });
    });
    return list;
  }

  function filterValues(fields, sorts, states) {
    var out = {};
    var sort;
    (states || []).forEach(function (st) {
      if (!st) return;
      if (st.type === "sort" && sorts.length && st.state && typeof st.state.index === "number") {
        var o = sorts[st.state.index];
        if (o) sort = { id: str(o.id), ascending: st.state.ascending === true };
        return;
      }
      var f = fields.filter(function (x) { return str(x.title) === st.name; })[0];
      if (!f) return;
      var opts = f.options || [];
      if (f.type === 0 && st.state === true) out[f.id] = true;
      else if (f.type === 1 && Number(st.state) > 0 && opts[st.state - 1]) out[f.id] = { id: str(opts[st.state - 1].id), title: str(opts[st.state - 1].title) };
      else if (f.type === 2 && Array.isArray(st.state)) {
        var picked = opts.filter(function (o, i) { return st.state[i] && st.state[i].state === true; }).map(function (o) { return { id: str(o.id), title: str(o.title) }; });
        if (picked.length) out[f.id] = picked;
      } else if (f.type === 3 && Array.isArray(st.state)) {
        var inc = [];
        var exc = [];
        opts.forEach(function (o, i) {
          var s = st.state[i] && st.state[i].state;
          if (s === 1) inc.push({ id: str(o.id), title: str(o.title) });
          if (s === 2) exc.push({ id: str(o.id), title: str(o.title) });
        });
        if (inc.length || exc.length) out[f.id] = { included: inc, excluded: exc };
      } else if (f.type === 4 && B.trim(st.state)) out[f.id] = B.trim(st.state);
      else if (f.type === 5 && B.trim(st.state) && isFinite(Number(st.state))) out[f.id] = Number(st.state);
    });
    return { filters: out, sort: sort };
  }

  // ── The adapter ──────────────────────────────────────────────────────────

  var POPULAR = /popular|views|trending|top|rating|follow/i;
  var LATEST = /latest|update|recent|new|date/i;

  function adapter(src, entry, repoUrl) {
    var info = src.info || {};
    var e = entry || {};
    var langs = info.supportedLanguages || e.supportedLanguages || [];
    var sortsP = null;
    var fieldsP = null;
    var contentCache = {};

    function sorts() {
      if (!sortsP) sortsP = typeof src.getSortOptions === "function" ? Promise.resolve(src.getSortOptions()).then(function (l) { return l || []; }, function () { return []; }) : Promise.resolve([]);
      return sortsP;
    }

    function fields() {
      if (!fieldsP) fieldsP = typeof src.getSearchForm === "function" ? Promise.resolve(src.getSearchForm()).then(searchFields, function () { return []; }) : Promise.resolve([]);
      return fieldsP;
    }

    function results(r) {
      return {
        items: ((r && r.results) || []).map(function (h) { return { id: str(h.id), title: str(h.title), cover: h.cover ? str(h.cover) : null }; }),
        hasNext: !!(r && r.isLastPage === false),
      };
    }

    function bySort(re, fallback) {
      return function (page) {
        return sorts().then(function (list) {
          var o = list.filter(function (x) { return re.test(str(x.id)) || re.test(str(x.title)); })[0];
          if (!o && fallback) o = list.filter(function (x) { return x.isDefault; })[0] || list[0];
          if (!o && !fallback) throw new Error("This source has no Latest list");
          var request = { page: page };
          if (o) request.sort = { id: str(o.id), ascending: o.defaultAscending === true };
          return Promise.resolve(src.search(request)).then(results);
        });
      };
    }

    // `getChapterData` takes the chapter object as a third argument, which some sources need.
    var chapterObjects = {};
    function remember(mangaId, chapters) {
      var byId = (chapterObjects[mangaId] = {});
      (chapters || []).forEach(function (c) { byId[str(c.chapterId)] = c; });
    }
    function chapterOf(mangaId, chapterId) {
      var known = chapterObjects[mangaId] && chapterObjects[mangaId][chapterId];
      if (known || src.getChapterData.length < 3 || typeof src.getChapters !== "function") return Promise.resolve(known);
      return Promise.resolve(src.getChapters(mangaId)).then(function (chapters) {
        remember(mangaId, chapters);
        return chapterObjects[mangaId][chapterId];
      });
    }

    function content(id) {
      return Promise.resolve(src.getContent(id)).then(function (c) {
        contentCache[id] = c;
        return c;
      });
    }

    return {
      info: {
        shim: SHIM,
        shimVersion: SHIM_VERSION,
        key: str(info.id || e.id),
        name: str(info.name || e.name),
        lang: langs.length === 1 ? B.langCode(langs[0]) : "all",
        baseUrl: str(info.website || e.website || ""),
        version: str(info.version || e.version),
        nsfw: Number(info.rating) === 2,
      },
      ready: typeof src.onEnvironmentLoaded === "function" ? src.onEnvironmentLoaded() : null,
      popular: bySort(POPULAR, true),
      latest: bySort(LATEST, false),
      search: function (page, query, states) {
        return Promise.all([fields(), sorts()]).then(function (both) {
          var v = filterValues(both[0], both[1], states);
          var request = { page: page };
          if (B.trim(query)) request.query = B.trim(query);
          if (v.sort) request.sort = v.sort;
          if (Object.keys(v.filters).length) request.filters = v.filters;
          return Promise.resolve(src.search(request)).then(results);
        });
      },
      filters: function () {
        return Promise.all([fields(), sorts()]).then(function (both) {
          return filterList(both[0], both[1]);
        });
      },
      details: function (id) {
        return content(id).then(function (c) {
          return {
            title: str(c.title),
            cover: c.cover ? str(c.cover) : null,
            author: null,
            artist: null,
            description: c.summary ? str(c.summary) : null,
            genres: (c.tags || []).map(function (t) { return str(t.title); }),
            status: B.mangaStatus(Number(c.status) || 0),
            webUrl: /^https?:\/\//i.test(str(c.webUrl)) ? str(c.webUrl) : null,
          };
        });
      },
      chapters: function (id) {
        var cached = contentCache[id];
        var list = cached && Array.isArray(cached.chapters)
          ? Promise.resolve(cached.chapters)
          : typeof src.getChapters === "function"
          ? Promise.resolve(src.getChapters(id))
          : content(id).then(function (c) { return c.chapters || []; });
        return list.then(function (chapters) {
          remember(id, chapters);
          return (chapters || [])
            .slice()
            .sort(function (a, b) { return (Number(b.index) || 0) - (Number(a.index) || 0); })
            .map(function (c) {
              return {
                id: str(c.chapterId),
                number: c.number,
                volume: c.volume,
                title: c.title,
                scanlator: c.provider && c.provider.name ? str(c.provider.name) : null,
                date: c.date,
              };
            });
        });
      },
      pages: function (mangaId, chapterId) {
        return chapterOf(mangaId, chapterId).then(function (chapter) {
          return src.getChapterData(mangaId, chapterId, chapter);
        }).then(function (d) {
          if (d && d.document) throw new Error("Document chapters from Mana are not supported in Yorin yet");
          return ((d && d.pages) || []).map(function (p) {
            if (!p.url && p.raw) throw new Error("Pages sent as raw image data are not supported in Yorin yet");
            return { url: str(p.url) };
          });
        });
      },
      form: typeof src.getPreferenceMenu === "function" ? function () { return Promise.resolve(src.getPreferenceMenu()).then(formRows); } : undefined,
      cloudflareRequest: src.config && src.config.cloudflareResolutionURL
        ? function () { return { url: str(src.config.cloudflareResolutionURL), headers: {} }; }
        : undefined,
    };
  }

  function evaluate(code) {
    // Some bundles leave `moment` to the app; dayjs (vendor.js) covers what they call.
    var days = g.__vendor && g.__vendor.dayjs;
    if (!g.moment && days) {
      g.moment = function (value) { return days(value); };
      g.moment.ISO_8601 = "ISO_8601";
    }
    var module = { exports: {} };
    var fn = new Function(
      "exports",
      "module",
      code + "\n;return typeof _ManaPackage !== 'undefined' ? _ManaPackage : (this && this.ManaPackage);"
    );
    // Some toolchains end the bundle with `globalThis.Target = ...` and export no package.
    var before = g.Target;
    g.Target = undefined;
    var pkg = fn.call(g, module.exports, module) || g.ManaPackage || module.exports;
    if (!(pkg && pkg.Target) && typeof g.Target === "function") pkg = { Target: g.Target };
    g.Target = before;
    return pkg;
  }

  g.__manaShim = {
    shimVersion: SHIM_VERSION,
    /** Loads one source: entry `{source, repoUrl}`, code the bundle text. */
    load: function (entryJSON, codeText) {
      var entry = typeof entryJSON === "string" ? JSON.parse(entryJSON) : entryJSON || {};
      var e = entry.source || {};
      if (e.environment !== undefined && e.environment !== null && String(e.environment).toLowerCase() !== "source" && Number(e.environment) !== 0) {
        throw new Error("Mana trackers are not supported in Yorin yet");
      }
      var pkg = evaluate(str(codeText));
      var Target = pkg && pkg.Target;
      if (!Target) throw new Error("not a Mana source: the bundle has no Target");
      var src = typeof Target === "function" ? new Target() : Target;
      if (typeof src.getContent !== "function" || typeof src.search !== "function") {
        throw new Error("not a Mana content source: getContent or search missing");
      }
      if (typeof src.getChapterData !== "function") throw new Error("Mana sources without chapters are not supported in Yorin yet");
      return M.register(adapter(src, e, entry.repoUrl));
    },
  };
})(typeof globalThis !== "undefined" ? globalThis : this);
