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
// Book sources (chapters sent as a `document`, an HTML or text file) run in the novel context instead:
// after prelude.js, vendor.js, runtime.js and shim-base.js, the host calls
// `__manaShim.loadNovel(entryJSON, codeText)`, which loads them into `__novelRuntime` as an LNReader-shaped
// plugin (novels list, details, chapters, chapter HTML). `__manaShim.isDocumentSource(code)` is the rule the
// apps use to tell the two apart when a source is installed (the repository index does not say).
//
// Written fresh for Yorin from Mana's published MIT types (`@mana-app/types` 0.1). No Mana code is
// copied. Every app bundles this exact file and checks its SHA-256 (shims.sha256).
(function (g) {
  "use strict";

  var SHIM = "mana";
  var SHIM_VERSION = 1;
  var B = g.__shimBase;
  // The host side: manga-base.js in a manga context, `novelBase()` in a novel context (set by the loaders).
  var M = g.__mangaShim || null;
  if (!B) throw new Error("mana shim: load shim-base.js first");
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
          if (d && d.document) throw new Error("This chapter is a text document: Yorin opens this Mana source in Novels. Remove it here and add it again from its repository");
          return ((d && d.pages) || []).map(function (p) {
            if (!p.url && p.raw) throw new Error("Pages sent as raw image data are not supported in Yorin yet");
            return { url: str(p.url) };
          });
        });
      },
      // A chapter as HTML for the novel reader: a document (HTML or text), or image pages as images.
      text: function (mangaId, chapterId) {
        return chapterOf(mangaId, chapterId).then(function (chapter) {
          return chapter && chapter.data && (chapter.data.document || chapter.data.pages) ? chapter.data : src.getChapterData(mangaId, chapterId, chapter);
        }).then(function (d) {
          if (d && d.document) return documentHtml(d.document);
          var parts = [];
          ((d && d.pages) || []).forEach(function (p) {
            if (p && p.url) parts.push('<img src="' + escapeHtml(p.url) + '">');
            else if (p && p.raw) parts.push('<img src="data:image/jpeg;base64,' + escapeHtml(p.raw) + '">');
          });
          if (!parts.length) throw new Error("This chapter has no text");
          return parts.join("\n");
        });
      },
      form: typeof src.getPreferenceMenu === "function" ? function () { return Promise.resolve(src.getPreferenceMenu()).then(formRows); } : undefined,
      cloudflareRequest: src.config && src.config.cloudflareResolutionURL
        ? function () { return { url: str(src.config.cloudflareResolutionURL), headers: {} }; }
        : undefined,
    };
  }

  // ── Documents (book chapters) → HTML ─────────────────────────────────────

  function escapeHtml(t) {
    return str(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
  }

  // A source that can send a chapter as `{document: …}` (an object key `document`, also minified or quoted).
  var DOCUMENT_KEY = /[{,]\s*["']?document["']?\s*:/;

  function isDocumentSource(code) {
    return DOCUMENT_KEY.test(str(code));
  }

  function documentType(doc) {
    var h = doc && doc.headers;
    var v = null;
    if (h && typeof h.get === "function") v = h.get("content-type");
    else if (h && typeof h === "object") for (var k in h) if (hasOwn(h, k) && k.toLowerCase() === "content-type") v = h[k];
    return str(v).toLowerCase();
  }

  function textHtml(text) {
    return str(text)
      .replace(/\r\n?/g, "\n")
      .split(/\n[ \t]*\n/)
      .map(function (block) { return B.trim(block); })
      .filter(function (block) { return block !== ""; })
      .map(function (block) { return "<p>" + escapeHtml(block).replace(/\n/g, "<br>") + "</p>"; })
      .join("\n");
  }

  function bodyHtml(html) {
    var s = str(html);
    var body = /<body[^>]*>([\s\S]*?)<\/body\s*>/i.exec(s);
    if (body) s = body[1];
    else s = s.replace(/<!DOCTYPE[^>]*>/i, "").replace(/<head[^>]*>[\s\S]*?<\/head\s*>/i, "").replace(/<\/?html[^>]*>/gi, "");
    return B.trim(s.replace(/<(script|style)[^>]*>[\s\S]*?<\/\1\s*>/gi, ""));
  }

  var BOOK_FILES = "EPUB and PDF chapters from Mana are not supported in Yorin yet";

  /** A chapter's `document` (an HttpResponse of the source's HTTP client) → HTML for the novel reader. */
  function documentHtml(doc) {
    var type = documentType(doc);
    if (/epub|pdf|zip/.test(type)) return Promise.reject(new Error(BOOK_FILES));
    if (!doc || typeof doc.text !== "function") return Promise.reject(new Error("This chapter's document could not be read"));
    return Promise.resolve(doc.text()).then(function (text) {
      var t = str(text);
      if (/^(PK\u0003\u0004|%PDF)/.test(t)) throw new Error(BOOK_FILES);
      var html = /html|xml/.test(type) || (!/text\/plain|markdown/.test(type) && /^\s*</.test(t));
      var out = html ? bodyHtml(t) : textHtml(t);
      if (!out) throw new Error("This chapter has no text");
      return out;
    });
  }

  // ── The novel context: the host side, and the adapter as an LNReader plugin ─

  function novelBase() {
    var H = g.__novelHost || {};
    return {
      request: function (o) {
        var init = { method: str(o.method || "GET"), headers: o.headers || {} };
        if (typeof o.body === "string") init.body = o.body;
        else if (o.bodyBase64) init.body = B.base64ToBytes(o.bodyBase64);
        return g.fetch(str(o.url), init).then(function (res) {
          return res.arrayBuffer().then(function (buffer) {
            var headers = {};
            if (res.headers && typeof res.headers.forEach === "function") res.headers.forEach(function (v, k) { headers[k] = v; });
            return { status: Number(res.status) || 0, url: str(res.url || o.url), headers: headers, body: B.bytesToBase64(new Uint8Array(buffer)) };
          });
        });
      },
      webview: function () {
        return Promise.reject(new Error("Mana sources that read the site in a WebView are not supported in Novels yet"));
      },
      stateGet: function (key) {
        var raw = typeof H.storageGet === "function" ? H.storageGet("shim." + key) : null;
        if (raw === null || raw === undefined || raw === "") return undefined;
        try {
          return JSON.parse(raw);
        } catch (e) {
          return undefined;
        }
      },
      stateSet: function (key, value) {
        if (typeof H.storageSet !== "function") return;
        H.storageSet("shim." + key, value === undefined || value === null ? "" : JSON.stringify(value));
      },
    };
  }

  // The adapter's status is Mihon's (shim-base `mangaStatus`).
  var NOVEL_STATUS = { 1: "Ongoing", 2: "Completed", 5: "Cancelled", 6: "On Hiatus" };

  function chapterName(c) {
    var parts = [];
    if (c.volume !== undefined && c.volume !== null && isFinite(Number(c.volume)) && Number(c.volume) > 0) parts.push("Vol. " + Number(c.volume));
    if (c.number !== undefined && c.number !== null && isFinite(Number(c.number)) && Number(c.number) >= 0) parts.push("Chapter " + Number(c.number));
    var base = parts.join(" ");
    var title = B.trim(c.title);
    if (!base) return title || "Chapter";
    return title && title !== base ? base + ": " + title : base;
  }

  // A chapter's path: both ids, each URL-encoded, so the path never holds a raw "/".
  function chapterPath(mangaId, chapterId) {
    return encodeURIComponent(str(mangaId)) + "/" + encodeURIComponent(str(chapterId));
  }

  function splitPath(path) {
    var p = str(path);
    var i = p.indexOf("/");
    if (i < 0) throw new Error("not a Mana chapter path: " + p);
    return { mangaId: decodeURIComponent(p.slice(0, i)), chapterId: decodeURIComponent(p.slice(i + 1)) };
  }

  function novelPlugin(a, pluginId) {
    var info = a.info;
    var started = Promise.resolve(a.ready).then(function () {}, function (e) {
      throw new Error("the source did not start: " + (e && e.message ? e.message : str(e)));
    });
    started.then(null, function () {});
    function ready(fn) {
      return function () {
        var args = arguments;
        return started.then(function () {
          return fn.apply(null, args);
        });
      };
    }
    function novels(r) {
      return ((r && r.items) || []).filter(function (i) { return i.id !== ""; }).map(function (i) {
        var out = { name: i.title, path: i.id };
        if (i.cover) out.cover = i.cover;
        return out;
      });
    }
    return {
      id: pluginId,
      name: info.name,
      icon: "",
      site: info.baseUrl,
      version: info.version || "1.0.0",
      lang: info.lang,
      shim: SHIM,
      shimVersion: SHIM_VERSION,
      popularNovels: ready(function (pageNo, options) {
        var page = Number(pageNo) || 1;
        var list = options && options.showLatestNovels
          ? a.latest(page).then(null, function () { return a.popular(page); })
          : a.popular(page);
        return list.then(novels);
      }),
      searchNovels: ready(function (term, pageNo) {
        return a.search(Number(pageNo) || 1, str(term), []).then(novels);
      }),
      parseNovel: ready(function (path) {
        var id = str(path);
        return a.details(id).then(function (d) {
          return a.chapters(id).then(function (chapters) {
            var novel = { path: id, name: d.title, status: NOVEL_STATUS[d.status] || "Unknown" };
            if (d.cover) novel.cover = d.cover;
            if (d.description) novel.summary = d.description;
            if (d.genres.length) novel.genres = d.genres.join(",");
            // The adapter lists newest first; LNReader lists oldest first.
            novel.chapters = chapters.slice().reverse().map(function (c) {
              var out = { name: chapterName(c), path: chapterPath(id, c.id) };
              var at = B.millis(c.date);
              if (at > 0) out.releaseTime = new Date(at).toISOString();
              if (c.number !== undefined && c.number !== null && isFinite(Number(c.number)) && Number(c.number) >= 0) out.chapterNumber = Number(c.number);
              return out;
            });
            return novel;
          });
        });
      }),
      parseChapter: ready(function (path) {
        var k = splitPath(path);
        return a.text(k.mangaId, k.chapterId);
      }),
    };
  }

  // dayjs's UTC mode (vendor.js has dayjs without its utc plugin): `dayjs.utc(value)` parses a time without a
  // zone as UTC and reads and formats in UTC; `.utc()`, `.local()`, `.isUTC()` on any value. dayjs core
  // already parses with `{utc: true}` and sets fields through the UTC setters when `$u` is on.
  function utcDays(days) {
    if (typeof days.utc === "function" || typeof days.extend !== "function") return;
    days.extend(function (option, Dayjs, d) {
      var proto = Dayjs.prototype;
      d.utc = function (value) {
        return d(value, { utc: true, args: arguments });
      };
      proto.utc = function () {
        return d(this.toDate(), { locale: this.$L, utc: true });
      };
      proto.local = function () {
        return d(this.toDate(), { locale: this.$L, utc: false });
      };
      proto.isUTC = function () {
        return !!this.$u;
      };
      var parse = proto.parse;
      proto.parse = function (cfg) {
        if (cfg && cfg.utc) this.$u = true;
        parse.call(this, cfg);
      };
      var init = proto.init;
      proto.init = function () {
        if (!this.$u) return init.call(this);
        var t = this.$d;
        this.$y = t.getUTCFullYear();
        this.$M = t.getUTCMonth();
        this.$D = t.getUTCDate();
        this.$W = t.getUTCDay();
        this.$H = t.getUTCHours();
        this.$m = t.getUTCMinutes();
        this.$s = t.getUTCSeconds();
        this.$ms = t.getUTCMilliseconds();
      };
      var offset = proto.utcOffset;
      proto.utcOffset = function () {
        return this.$u ? 0 : offset.apply(this, arguments);
      };
      var format = proto.format;
      proto.format = function (pattern) {
        return format.call(this, pattern || (this.$u ? "YYYY-MM-DDTHH:mm:ss[Z]" : undefined));
      };
    });
  }

  function evaluate(code) {
    // Some bundles leave `moment` to the app; dayjs (vendor.js) covers what they call.
    var days = g.__vendor && g.__vendor.dayjs;
    if (!g.moment && days) {
      utcDays(days);
      g.moment = function (value) { return days(value); };
      g.moment.ISO_8601 = "ISO_8601";
      g.moment.utc = function (value) { return days.utc(value); };
      g.moment.unix = function (seconds) { return days.unix(seconds); };
      g.moment.isMoment = function (value) { return days.isDayjs(value); };
      g.moment.isDate = function (value) { return value instanceof Date; };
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

  function create(entryJSON, codeText) {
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
    return { entry: entry, adapter: adapter(src, e, entry.repoUrl) };
  }

  g.__manaShim = {
    shimVersion: SHIM_VERSION,
    isDocumentSource: isDocumentSource,
    plugin: null,
    /** Loads one source into the manga context: entry `{source, repoUrl}`, code the bundle text. */
    load: function (entryJSON, codeText) {
      M = g.__mangaShim;
      if (!M) throw new Error("mana shim: load manga-base.js first");
      return M.register(create(entryJSON, codeText).adapter);
    },
    /**
     * Loads one book source into the novel runtime (after runtime.js): entry `{source, repoUrl, pluginId?}`;
     * returns what `__novelRuntime.load` returns. The plugin id is `mana.<source id>` unless the entry names one.
     */
    loadNovel: function (entryJSON, codeText) {
      if (!g.__novelRuntime || typeof g.fetch !== "function") throw new Error("mana shim: load after the novel runtime (runtime.js)");
      M = novelBase();
      var made = create(entryJSON, codeText);
      var id = str(made.entry.pluginId) || "mana." + made.adapter.info.key;
      g.__manaShim.plugin = novelPlugin(made.adapter, id);
      return g.__novelRuntime.load("exports.default = globalThis.__manaShim.plugin;", id);
    },
  };
})(typeof globalThis !== "undefined" ? globalThis : this);
