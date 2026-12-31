// Yorin source shim: Suwatte runners (shim 1).
//
// Loaded into a manga JS source context after shim-base.js, the novel runtime's vendor.js (cheerio:
// Suwatte runners leave it out of their bundle and `require` it from the app) and manga-base.js.
// The host then calls `__suwatteShim.load(entryJSON, codeText)`: `entry` is `{runner, listUrl}` (one
// item of the list's runners.json and the list address), `code` the bundle
// (`<list>/runners/<path>.stt`). That sets `__extension.default`, so the runner runs through the
// existing manga loader (manga-base.js).
//
// The newer catalog (`sources.json`, `sources/<path>.stt`) is a second bundle shape: `var SourcePackage`
// with `bootstrap()` and `SourceMetadata` (toolchain `@suwatte/toolchain`), a source with
// `getSearchResults`/`getChapterPages`, and `HttpClient` beside `NetworkClient`. Both are served here.
//
// It provides what a runner expects from the app: `NetworkClient`, `ObjectStore`, `SecureStore`
// and `require` for the modules the toolchain leaves out (cheerio and he; others say so in words).
// Content sources map onto browse (the directory's sort options), search (directory filters), the
// series page, chapters and image pages; the preference menu onto settings rows. Trackers are not
// supported.
//
// Written fresh for Yorin from Suwatte's published MIT types (`@suwatte/daisuke` 3). No Suwatte
// code is copied. Every app bundles this exact file and checks its SHA-256 (shims.sha256).
(function (g) {
  "use strict";

  var SHIM = "suwatte";
  var SHIM_VERSION = 1;
  var B = g.__shimBase;
  var M = g.__mangaShim;
  if (!B || !M) throw new Error("suwatte shim: load shim-base.js and manga-base.js first");
  var str = B.str;
  var F = B.forms;

  function hasOwn(o, k) {
    return Object.prototype.hasOwnProperty.call(o, k);
  }

  // ── NetworkClient ────────────────────────────────────────────────────────

  // Query strings and form bodies the way the Suwatte app sends them (URL encoding with bracket arrays):
  // an array is `k[]=a&k[]=b` (brackets escaped, `k%5B%5D`), an object `k[sub]=v`. Some APIs refuse the
  // repeated `k=a&k=b` form.
  function encodePairs(key, v, parts) {
    if (v === undefined || v === null) return;
    if (Array.isArray(v)) {
      v.forEach(function (x) { encodePairs(key + "[]", x, parts); });
    } else if (typeof v === "object" && !(v instanceof Date)) {
      for (var k in v) if (hasOwn(v, k)) encodePairs(key + "[" + k + "]", v[k], parts);
    } else {
      parts.push(encodeURIComponent(key) + "=" + encodeURIComponent(str(v)));
    }
  }

  function query(params) {
    var parts = [];
    for (var k in params || {}) {
      if (!hasOwn(params, k) || params[k] === undefined || params[k] === null) continue;
      encodePairs(k, params[k], parts);
    }
    return parts.join("&");
  }

  // ── Errors the app defines for sources ───────────────────────────────────

  // The page a Cloudflare check is passed on: the source's resolution URL, else the last page asked for.
  var lastRequestUrl = "";

  function CloudflareError(url) {
    var e = new Error(typeof url === "string" && url ? "The requested resource is blocked by Cloudflare: " + url : "The requested resource is blocked by Cloudflare");
    if (typeof url === "string" && url) e.resolutionURL = url;
    Object.setPrototypeOf(e, CloudflareError.prototype);
    return e;
  }
  CloudflareError.prototype = Object.create(Error.prototype, { constructor: { value: CloudflareError, writable: true, configurable: true } });
  CloudflareError.prototype.name = "CloudflareError";

  function NetworkError(name, message, request, response) {
    // `new NetworkError(name, message, req, res)` as the types declare; a lone argument is the message.
    var one = arguments.length < 2;
    var e = new Error(one ? str(name) : str(message));
    e.name = one ? "NetworkError" : str(name) || "NetworkError";
    e.req = request;
    e.res = response;
    if (response && response.status !== undefined) e.status = response.status;
    Object.setPrototypeOf(e, NetworkError.prototype);
    return e;
  }
  NetworkError.prototype = Object.create(Error.prototype, { constructor: { value: NetworkError, writable: true, configurable: true } });
  NetworkError.prototype.name = "NetworkError";

  g.CloudflareError = CloudflareError;
  g.NetworkError = NetworkError;

  function isCloudflare(e) {
    return !!e && (e instanceof CloudflareError || e.name === "CloudflareError");
  }

  function sendRequest(o) {
    lastRequestUrl = o.url;
    return M.request(o);
  }

  function formBody(body) {
    return query(body);
  }

  function NetworkClient(builder) {
    this.builder = builder || {};
  }

  NetworkClient.prototype.request = function (req) {
    var self = this;
    var transforms = [].concat(this.builder.transformRequest || [], this.builder.requestTransformers || [], req.transformRequest || []);
    var chain = Promise.resolve(req);
    transforms.forEach(function (t) {
      if (typeof t === "function") chain = chain.then(function (r) { return Promise.resolve(t(r)).then(function (out) { return out || r; }); });
    });
    return chain.then(function (r) {
      var url = str(r.url);
      var q = query(r.params);
      if (q) url += (url.indexOf("?") < 0 ? "?" : "&") + q;
      var headers = {};
      var merged = [self.builder.headers || {}, r.headers || {}];
      if ((self.builder.cookies || []).length) r.cookies = self.builder.cookies.concat(r.cookies || []);
      merged.forEach(function (h) {
        for (var k in h) if (hasOwn(h, k)) headers[k] = str(h[k]);
      });
      if (Array.isArray(r.cookies) && r.cookies.length) {
        headers.Cookie = r.cookies.map(function (c) { return c.name + "=" + str(c.value); }).join("; ");
      }
      var body = r.body;
      var ct = "";
      for (var hk in headers) if (hk.toLowerCase() === "content-type") ct = headers[hk];
      if (body !== undefined && body !== null && typeof body !== "string") {
        if (/x-www-form-urlencoded/i.test(ct)) body = formBody(body);
        else {
          body = JSON.stringify(body);
          if (!ct) headers["Content-Type"] = "application/json";
        }
      }
      var o = { url: url, method: str(r.method || "GET").toUpperCase(), headers: headers };
      if (body !== undefined && body !== null) o.body = body;
      return sendRequest(o).then(function (res) {
        var response = { data: res.body, status: res.status, headers: res.headers || {}, request: r };
        var check = r.validateStatus || self.builder.statusValidator;
        var valid = typeof check === "function" ? check(res.status) : res.status >= 200 && res.status < 300;
        if (!valid) {
          var e = new Error("Request failed with status " + res.status);
          e.res = response;
          e.status = res.status;
          throw e;
        }
        var after = [].concat(self.builder.transformResponse || [], self.builder.responseTransformers || [], r.transformResponse || []);
        var out = Promise.resolve(response);
        after.forEach(function (t) {
          if (typeof t === "function") out = out.then(function (x) { return Promise.resolve(t(x)).then(function (y) { return y || x; }); });
        });
        return out;
      });
    });
  };

  NetworkClient.prototype.get = function (url, config) {
    var r = {};
    for (var k in config || {}) if (hasOwn(config, k)) r[k] = config[k];
    r.url = url;
    r.method = "GET";
    return this.request(r);
  };

  NetworkClient.prototype.post = function (url, config) {
    var r = {};
    for (var k in config || {}) if (hasOwn(config, k)) r[k] = config[k];
    r.url = url;
    r.method = "POST";
    return this.request(r);
  };

  g.NetworkClient = NetworkClient;
  // Older runners build a client with `new NetworkClientBuilder().setHeaders(...).build()`.
  g.NetworkClientBuilder = function () {
    var b = {};
    this.setHeaders = function (h) { b.headers = h; return this; };
    this.addRequestTransformer = function (t) { b.transformRequest = [].concat(b.transformRequest || [], t); return this; };
    this.addResponseTransformer = function (t) { b.transformResponse = [].concat(b.transformResponse || [], t); return this; };
    this.setTimeout = function () { return this; };
    this.setRetries = function () { return this; };
    this.build = function () { return new NetworkClient(b); };
  };

  // ── HttpClient (newer toolchain) ─────────────────────────────────────────

  function HttpHeaders(init) {
    this.map = {};
    for (var k in init || {}) if (hasOwn(init, k) && init[k] !== undefined && init[k] !== null) this.set(k, init[k]);
  }
  HttpHeaders.prototype.get = function (name) {
    var e = this.map[str(name).toLowerCase()];
    return e ? e[1] : null;
  };
  HttpHeaders.prototype.has = function (name) {
    return !!this.map[str(name).toLowerCase()];
  };
  HttpHeaders.prototype.set = function (name, value) {
    this.map[str(name).toLowerCase()] = [str(name), str(value)];
  };
  HttpHeaders.prototype["delete"] = function (name) {
    delete this.map[str(name).toLowerCase()];
  };
  HttpHeaders.prototype.entries = function () {
    var map = this.map;
    return Object.keys(map).map(function (k) { return [map[k][0], map[k][1]]; });
  };
  HttpHeaders.prototype.toJSON = function () {
    var out = {};
    this.entries().forEach(function (e) { out[e[0]] = e[1]; });
    return out;
  };

  function HttpError(message, request, response) {
    var e = new Error(message);
    e.name = "HttpError";
    e.request = request;
    e.response = response;
    e.status = response ? response.status : undefined;
    return e;
  }

  function HttpResponse(status, url, headers, body, request) {
    this.status = status;
    this.url = url;
    this.headers = headers instanceof HttpHeaders ? headers : new HttpHeaders(headers);
    this.request = request;
    this.ok = status >= 200 && status < 300;
    this.body = body;
    this.data = body;
  }
  HttpResponse.prototype.text = function () {
    var b = this.body;
    return Promise.resolve(typeof b === "string" ? b : new g.TextDecoder().decode(b));
  };
  HttpResponse.prototype.json = function () {
    return this.text().then(function (t) { return JSON.parse(t); });
  };
  HttpResponse.prototype.bytes = function () {
    var b = this.body;
    return Promise.resolve(typeof b === "string" ? new g.TextEncoder().encode(b) : b);
  };
  HttpResponse.prototype.arrayBuffer = function () {
    return this.bytes().then(function (b) { return b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength); });
  };
  HttpResponse.prototype.replaceBody = function (body) {
    return new HttpResponse(this.status, this.url, this.headers, body, this.request);
  };
  HttpResponse.prototype.rebuild = function (patch) {
    var p = patch || {};
    return new HttpResponse(p.status || this.status, this.url, p.headers ? new HttpHeaders(p.headers) : this.headers, p.body !== undefined ? p.body : this.body, this.request);
  };
  HttpResponse.prototype.deferImageTransform = function () {
    throw new Error("This source scrambles its images, which Yorin does not support for Suwatte yet");
  };

  function HttpClient(config) {
    var self = this;
    this.config = config || {};
    this.before = [];
    this.after = [];
    this.interceptors = {
      request: { use: function (fn) { self.before.push(fn); } },
      response: { use: function (fn) { self.after.push(fn); } },
    };
    if (this.config.cloudflareResolutionURL) g.__suwatteCloudflare = str(this.config.cloudflareResolutionURL);
  }
  function assign() {
    var out = {};
    for (var i = 0; i < arguments.length; i++) for (var k in arguments[i] || {}) if (hasOwn(arguments[i], k)) out[k] = arguments[i][k];
    return out;
  }
  HttpClient.prototype.request = function (c) {
    var self = this;
    var config = this.config;
    var url = str(c.url);
    if (config.baseUrl && !/^https?:\/\//i.test(url)) url = str(config.baseUrl).replace(/\/$/, "") + "/" + url.replace(/^\//, "");
    var request = {
      url: url,
      method: str(c.method || "GET").toUpperCase(),
      headers: new HttpHeaders(assign(config.headers, c.headers)),
      params: assign(config.params, c.params),
      cookies: [].concat(config.cookies || [], c.cookies || []),
      body: c.body,
      context: c.context,
    };
    var chain = Promise.resolve(request);
    this.before.forEach(function (fn) {
      chain = chain.then(function (r) { return Promise.resolve(fn(r)).then(function (out) { return out || r; }); });
    });
    return chain.then(function (r) {
      var target = r.url;
      var q = query(r.params);
      if (q) target += (target.indexOf("?") < 0 ? "?" : "&") + q;
      var headers = r.headers.toJSON();
      if (r.cookies.length) headers.Cookie = r.cookies.map(function (x) { return x.name + "=" + str(x.value); }).join("; ");
      var o = { url: target, method: r.method, headers: headers };
      var body = r.body;
      if (body !== undefined && body !== null) {
        if (body instanceof Uint8Array) {
          var binary = "";
          for (var i = 0; i < body.length; i++) binary += String.fromCharCode(body[i]);
          o.bodyBase64 = g.btoa(binary);
        } else if (typeof body !== "string" && /x-www-form-urlencoded/i.test(str(r.headers.get("content-type")))) {
          o.body = formBody(body);
        } else o.body = body;
      }
      return sendRequest(o).then(function (res) {
        var response = Promise.resolve(new HttpResponse(res.status, res.url, res.headers, res.body, r));
        self.after.forEach(function (fn) {
          response = response.then(function (x) { return Promise.resolve(fn(x)).then(function (y) { return y || x; }); });
        });
        return response.then(function (x) {
          var check = c.validateStatus || config.validateStatus;
          if (typeof check === "function" ? !check(x.status) : !x.ok) throw HttpError("Request failed with status " + x.status, r, x);
          return x;
        });
      });
    });
  };
  ["get", "delete", "head"].forEach(function (method) {
    HttpClient.prototype[method] = function (url, config) {
      return this.request(assign(config, { url: url, method: method.toUpperCase() }));
    };
  });
  ["post", "put", "patch"].forEach(function (method) {
    HttpClient.prototype[method] = function (url, body, config) {
      return this.request(assign(config, { url: url, method: method.toUpperCase(), body: body }));
    };
  });

  g.HttpClient = HttpClient;
  g.HttpHeaders = HttpHeaders;
  g.HttpError = HttpError;
  g.HttpResponse = HttpResponse;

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
      get: function (k) { return Promise.resolve(get(k)); },
      set: function (k, v) { M.stateSet(prefix + str(k), v); return Promise.resolve(); },
      remove: function (k) { M.stateSet(prefix + str(k), null); return Promise.resolve(); },
      string: typed(function (v) { return typeof v === "string"; }, "string"),
      boolean: typed(function (v) { return typeof v === "boolean"; }, "boolean"),
      number: typed(function (v) { return typeof v === "number"; }, "number"),
      stringArray: typed(function (v) { return Array.isArray(v) && v.every(function (x) { return typeof x === "string"; }); }, "string list"),
    };
  }

  g.ObjectStore = store("stt.");
  g.SecureStore = store("sttsecure.");

  // ── require for the modules the toolchain leaves out ─────────────────────

  var he = {
    decode: function (text) {
      return str(text).replace(/&(#x[0-9a-f]+|#\d+|amp|lt|gt|quot|apos|nbsp);/gi, function (all, n) {
        var l = n.toLowerCase();
        if (l.charAt(0) === "#") {
          var code = l.charAt(1) === "x" ? parseInt(l.slice(2), 16) : parseInt(l.slice(1), 10);
          return isFinite(code) ? String.fromCodePoint(code) : all;
        }
        return { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: "\u00a0" }[l];
      });
    },
    encode: function (text) {
      return str(text).replace(/[&<>"']/g, function (c) {
        return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
      });
    },
  };
  he.unescape = he.decode;
  he.escape = he.encode;

  var previousRequire = typeof g.require === "function" ? g.require : null;
  g.require = function (name) {
    if (name === "cheerio") return M.cheerio();
    if (name === "he") return he;
    if (previousRequire) return previousRequire(name);
    var e = new Error("This runner needs " + name + ", which Yorin does not provide yet");
    e.code = "MODULE_NOT_FOUND";
    throw e;
  };

  // ── Settings: the preference menu ────────────────────────────────────────

  // UIComponentType: 0 select, 1 multi-select, 2 stepper, 3 toggle, 4 text field, 5 button, 6 date.
  function formRows(form) {
    var sections = [];
    ((form && form.sections) || []).forEach(function (s) {
      var rows = [];
      (s.children || []).forEach(function (c) {
        if (!c) return;
        var r;
        if (c.type === 0) r = F.select(c.id, c.title, c.value, c.options);
        else if (c.type === 1) r = F.multiSelect(c.id, c.title, c.value, c.options, c.minSelectionCount, c.maxSelectionCount);
        else if (c.type === 2) r = F.stepper(c.id, c.title, c.value, c.lowerBound, c.upperBound, c.step);
        else if (c.type === 3) r = F.toggle(c.id, c.title, c.value);
        else if (c.type === 4) r = F.text(c.id, c.title, c.value, c.secure === true, c.placeholder);
        else r = F.unsupported(c.id, c.title);
        if (r.type !== "unsupported") {
          r.set = function (v) {
            return typeof c.didChange === "function" ? c.didChange(v) : undefined;
          };
        }
        rows.push(r);
      });
      if (rows.length) sections.push(F.section(s.header, rows, s.footer));
    });
    return { sections: sections };
  }

  // ── Directory filters → the manga loader's filters, and back ─────────────

  // FilterType: 0 toggle, 1 select, 2 multi-select, 3 include/exclude, 4 text, 5 info.
  function filterList(config) {
    var list = [];
    var sort = config.sort && config.sort.options ? config.sort : null;
    if (sort && sort.options.length) {
      var d = sort["default"] || {};
      var index = Math.max(0, sort.options.findIndex(function (o) { return o.id === d.id; }));
      list.push({ type: "sort", name: "Sort", values: sort.options.map(function (o) { return str(o.title); }), state: { index: index, ascending: d.ascending === true } });
    }
    (config.filters || []).forEach(function (f) {
      var opts = f.options || [];
      if (f.type === 0) list.push({ type: "checkbox", name: str(f.title), state: false });
      else if (f.type === 1) list.push({ type: "select", name: str(f.title), values: ["Any"].concat(opts.map(function (o) { return str(o.title); })), state: 0 });
      else if (f.type === 2) list.push({ type: "group", name: str(f.title), state: opts.map(function (o) { return { type: "checkbox", name: str(o.title), state: false }; }) });
      else if (f.type === 3) list.push({ type: "group", name: str(f.title), state: opts.map(function (o) { return { type: "tristate", name: str(o.title), state: 0 }; }) });
      else if (f.type === 4) list.push({ type: "text", name: str(f.title), state: "" });
      else if (f.type === 5) list.push({ type: "header", name: str(f.title) });
    });
    return list;
  }

  function filterValues(config, states) {
    var out = {};
    var sort;
    var sortOpts = (config.sort && config.sort.options) || [];
    (states || []).forEach(function (st) {
      if (!st) return;
      if (st.type === "sort" && st.state && typeof st.state.index === "number" && sortOpts[st.state.index]) {
        sort = { id: str(sortOpts[st.state.index].id), ascending: st.state.ascending === true };
        return;
      }
      var f = (config.filters || []).filter(function (x) { return str(x.title) === st.name; })[0];
      if (!f) return;
      var opts = f.options || [];
      if (f.type === 0 && st.state === true) out[f.id] = true;
      else if (f.type === 1 && Number(st.state) > 0 && opts[st.state - 1]) out[f.id] = str(opts[st.state - 1].id);
      else if (f.type === 2 && Array.isArray(st.state)) {
        var picked = opts.filter(function (o, i) { return st.state[i] && st.state[i].state === true; }).map(function (o) { return str(o.id); });
        if (picked.length) out[f.id] = picked;
      } else if (f.type === 3 && Array.isArray(st.state)) {
        var inc = [];
        var exc = [];
        opts.forEach(function (o, i) {
          var s = st.state[i] && st.state[i].state;
          if (s === 1) inc.push(str(o.id));
          if (s === 2) exc.push(str(o.id));
        });
        if (inc.length || exc.length) out[f.id] = { included: inc, excluded: exc };
      } else if (f.type === 4 && B.trim(st.state)) out[f.id] = B.trim(st.state);
    });
    return { filters: out, sort: sort };
  }

  // ── The adapter ──────────────────────────────────────────────────────────

  var POPULAR = /popular|views|trending|top|rating|follow/i;
  var LATEST = /latest|update|recent|new|date/i;

  function adapter(src, runner, listUrl) {
    var info = src.info || {};
    var r = runner || {};
    var langs = info.supportedLanguages || r.supportedLanguages || [];
    var configP = null;

    function config() {
      if (!configP) configP = Promise.resolve(src.getDirectoryConfig()).then(function (c) { return c || {}; }, function () { return {}; });
      return configP;
    }

    function results(res) {
      return {
        items: ((res && res.results) || []).map(function (h) { return { id: str(h.id), title: str(h.title), cover: h.cover ? str(h.cover) : null }; }),
        hasNext: !!(res && res.isLastPage === false),
      };
    }

    function bySort(re, fallback) {
      return function (page) {
        return config().then(function (c) {
          var opts = (c.sort && c.sort.options) || [];
          var o = opts.filter(function (x) { return re.test(str(x.id)) || re.test(str(x.title)); })[0];
          if (!o && fallback) {
            var d = c.sort && c.sort["default"];
            o = d ? { id: d.id, ascending: d.ascending } : opts[0];
          }
          if (!o && !fallback) throw new Error("This source has no Latest list");
          var request = { page: page };
          if (o) request.sort = { id: str(o.id), ascending: o.ascending === true };
          return Promise.resolve(src.getDirectory(request)).then(results);
        });
      };
    }

    var a = {
      info: {
        shim: SHIM,
        shimVersion: SHIM_VERSION,
        key: str(info.id || r.id),
        name: str(info.name || r.name),
        lang: langs.length === 1 ? B.langCode(langs[0]) : "all",
        baseUrl: str(info.website || r.website || ""),
        version: str(info.version !== undefined ? info.version : r.version),
        nsfw: Number(info.rating) === 2,
      },
      ready: typeof src.onEnvironmentLoaded === "function" ? src.onEnvironmentLoaded() : null,
      popular: bySort(POPULAR, true),
      latest: bySort(LATEST, false),
      search: function (page, q, states) {
        return config().then(function (c) {
          var v = filterValues(c, states);
          var request = { page: page };
          if (B.trim(q)) request.query = B.trim(q);
          if (v.sort) request.sort = v.sort;
          if (Object.keys(v.filters).length) request.filters = v.filters;
          return Promise.resolve(src.getDirectory(request)).then(results);
        });
      },
      filters: function () {
        return config().then(filterList);
      },
      details: function (id) {
        return Promise.resolve(src.getContent(id)).then(function (c) {
          var genres = [];
          (c.properties || []).forEach(function (p) {
            (p.tags || []).forEach(function (t) { genres.push(str(t.title)); });
          });
          var creators = (c.creators || []).map(str);
          return {
            title: str(c.title),
            cover: c.cover ? str(c.cover) : null,
            author: creators.length ? creators.join(", ") : null,
            artist: null,
            description: c.summary ? str(c.summary) : null,
            genres: genres,
            status: B.mangaStatus(Number(c.status) || 0),
          };
        });
      },
      chapters: function (id) {
        return Promise.resolve(src.getChapters(id)).then(function (chapters) {
          return (chapters || [])
            .slice()
            .sort(function (x, y) { return (Number(y.index) || 0) - (Number(x.index) || 0); })
            .map(function (c) {
              var providers = (c.providers || []).map(function (p) { return str(p.name); }).filter(Boolean);
              return { id: str(c.chapterId), number: c.number, volume: c.volume, title: c.title, scanlator: providers.length ? providers.join(", ") : null, date: c.date };
            });
        });
      },
      pages: function (mangaId, chapterId) {
        return Promise.resolve(src.getChapterData(mangaId, chapterId)).then(function (d) {
          return ((d && d.pages) || []).map(function (p) {
            if (!p.url && p.raw) throw new Error("Pages sent as raw image data are not supported in Yorin yet");
            return { url: str(p.url) };
          });
        });
      },
    };
    if (typeof src.willRequestImage === "function") {
      a.imageRequest = function (url) {
        return Promise.resolve(src.willRequestImage(url)).then(function (req) {
          var headers = {};
          for (var k in (req && req.headers) || {}) if (hasOwn(req.headers, k)) headers[k] = str(req.headers[k]);
          return { url: str((req && req.url) || url), headers: headers };
        });
      };
    }
    if (typeof src.getPreferenceMenu === "function") {
      a.form = function () {
        return Promise.resolve(src.getPreferenceMenu()).then(formRows);
      };
    }
    if (src.config && src.config.cloudflareResolutionURL) {
      a.cloudflareRequest = function () {
        return { url: str(src.config.cloudflareResolutionURL), headers: {} };
      };
    }
    return a;
  }

  // ── The newer toolchain's adapter ────────────────────────────────────────

  // Its filters (`{toggle|picker|select|text: {props}}`) → the config shape `filterList` reads.
  function catalogFilter(f) {
    var kind = f.kind || {};
    var out = { id: str(f.id), title: str(f.title) };
    if (kind.toggle) out.type = 0;
    else if (kind.picker) {
      out.type = 1;
      out.options = kind.picker.props || [];
    } else if (kind.select) {
      var p = kind.select.props || {};
      out.type = p.exclude ? 3 : 2;
      out.options = p.options || [];
    } else if (kind.text) out.type = 4;
    else return null;
    return out;
  }

  function catalogAdapter(src, meta, config) {
    var info = meta || (src.constructor && src.constructor.info) || {};
    var langs = info.languages || info.supportedLanguages || [];
    var referer = config && config.imageReferer;
    var sortsP = null;
    var configP = null;

    function sorts() {
      if (!sortsP) sortsP = typeof src.getSortOptions !== "function" ? Promise.resolve([]) : Promise.resolve(src.getSortOptions()).then(function (s) { return (s && s.options) || []; }, function () { return []; });
      return sortsP;
    }

    function filterConfig() {
      if (!configP) {
        var filters = typeof src.getSearchFilters !== "function" ? Promise.resolve([]) : Promise.resolve(src.getSearchFilters()).then(function (f) { return f || []; }, function () { return []; });
        configP = Promise.all([sorts(), filters]).then(function (both) {
          return { sort: { options: both[0] }, filters: both[1].map(catalogFilter).filter(Boolean) };
        });
      }
      return configP;
    }

    function results(res) {
      return {
        items: ((res && res.items) || []).map(function (h) { return { id: str(h.id), title: str(h.title), cover: h.coverImage ? str(h.coverImage) : null }; }),
        hasNext: !!(res && res.isLastPage === false),
      };
    }

    function search(request, page) {
      return Promise.resolve(src.getSearchResults(request, page)).then(results);
    }

    var hasFeeds = typeof src.getHomePage === "function" && typeof src.getItemList === "function";
    var homeP = null;

    function feeds() {
      if (!homeP) {
        homeP = hasFeeds ? Promise.resolve(src.getHomePage()).then(function (h) { return (h && h.feeds) || []; }) : Promise.resolve([]);
        homeP.catch(function () { homeP = null; });
      }
      return homeP;
    }

    function named(list, re) {
      return list.filter(function (x) { return re.test(str(x.id)) || re.test(str(x.title)); })[0];
    }

    // A matching sort option first, then a matching home feed; Popular falls back to the first feed or a bare search.
    function sorted(re, isPopular) {
      return function (page) {
        return sorts().then(function (options) {
          var o = named(options, re);
          if (o) return search({ sort: { key: str(o.id), ascending: false } }, page);
          return feeds().then(function (list) {
            var f = named(list, re) || (isPopular ? list[0] : undefined);
            if (f) {
              var key = f.content && f.content.list ? f.content.list.key : f.id;
              return Promise.resolve(src.getItemList({ key: key }, page)).then(results);
            }
            if (!isPopular) throw new Error("This source has no Latest list");
            return search({}, page);
          });
        });
      };
    }

    function headersFor(url) {
      var headers = referer ? { Referer: str(referer) } : {};
      return { url: url, headers: headers };
    }

    var a = {
      info: {
        shim: SHIM,
        shimVersion: SHIM_VERSION,
        key: str(info.id),
        name: str(info.name),
        lang: langs.length === 1 ? B.langCode(langs[0]) : "all",
        baseUrl: str(info.website || ""),
        version: str(info.version),
        nsfw: Number(info.rating) === 2,
      },
      popular: sorted(POPULAR, true),
      latest: typeof src.getSortOptions === "function" || hasFeeds ? sorted(LATEST, false) : undefined,
      search: function (page, q, states) {
        return filterConfig().then(function (c) {
          var v = filterValues(c, states);
          var request = {};
          if (B.trim(q)) request.query = B.trim(q);
          if (v.sort) request.sort = { key: v.sort.id, ascending: v.sort.ascending };
          if (Object.keys(v.filters).length) {
            for (var k in v.filters) {
              var x = v.filters[k];
              if (x && x.included) v.filters[k] = { include: x.included, exclude: x.excluded };
              else if (Array.isArray(x)) v.filters[k] = { include: x, exclude: [] };
            }
            request.filters = v.filters;
          }
          return search(request, page);
        });
      },
      filters: function () {
        return filterConfig().then(filterList);
      },
      details: function (id) {
        return Promise.resolve(src.getContent(id)).then(function (c) {
          var genres = (c.genres || []).map(function (t) { return str(t.title); });
          (c.properties || []).forEach(function (p) {
            (p.tags || []).forEach(function (t) { genres.push(str(t.title)); });
          });
          function credited(role) {
            var names = (c.credits || []).filter(function (x) { return role.test(str(x.role)); }).map(function (x) { return str(x.name); });
            return names.length ? names.join(", ") : null;
          }
          return {
            title: str(c.title),
            cover: c.coverImage ? str(c.coverImage) : null,
            author: credited(/author|writer|story/i),
            artist: credited(/artist|art\b/i),
            description: c.summary ? str(c.summary) : null,
            genres: genres,
            status: B.mangaStatus(Number(c.status) || 0),
            webUrl: c.webUrl ? str(c.webUrl) : null,
          };
        });
      },
      chapters: function (id) {
        var list = typeof src.getChapters === "function"
          ? Promise.resolve(src.getChapters(id))
          : Promise.resolve(src.getContent(id)).then(function (c) { return c.chapters; });
        return list.then(function (chapters) {
          return (chapters || [])
            .filter(function (c) { return !c.isLocked; })
            // `index` counts from the newest chapter.
            .sort(function (x, y) { return (Number(x.index) || 0) - (Number(y.index) || 0); })
            .map(function (c) {
              var providers = (c.providers || []).map(function (p) { return str(p.name); }).filter(Boolean);
              return { id: str(c.id), number: c.number, volume: c.volume, title: c.title, scanlator: providers.length ? providers.join(", ") : null, date: c.date };
            });
        });
      },
      pages: function (mangaId, chapterId) {
        if (typeof src.getChapterPages !== "function") throw new Error("Suwatte novel sources are not supported in Yorin yet");
        return Promise.resolve(src.getChapterPages(mangaId, chapterId)).then(function (pages) {
          return (pages || []).map(function (p) {
            if (!p.url) throw new Error("Pages sent as raw image data are not supported in Yorin yet");
            return { url: str(p.url) };
          });
        });
      },
      imageRequest: function (url) {
        var base = headersFor(url);
        if (typeof src.willRequestImage !== "function") return base;
        return Promise.resolve(src.willRequestImage({ url: url, headers: base.headers })).then(function (req) {
          var headers = {};
          for (var k in (req && req.headers) || base.headers) if (hasOwn((req && req.headers) || base.headers, k)) headers[k] = str(((req && req.headers) || base.headers)[k]);
          return { url: str((req && req.url) || url), headers: headers };
        });
      },
    };
    if (g.__suwatteCloudflare) {
      var challenge = g.__suwatteCloudflare;
      a.cloudflareRequest = function () {
        return { url: challenge, headers: {} };
      };
    }
    return a;
  }

  // A CloudflareError thrown by the source becomes the Cloudflare step: getCloudflareRequest names the
  // source's resolution URL, else the error's own URL, else the page that was asked for last.
  function cloudflareAware(a) {
    lastRequestUrl = "";
    var fixed = !!a.cloudflareRequest;
    ["popular", "latest", "search", "details", "chapters", "pages", "imageRequest"].forEach(function (name) {
      var f = a[name];
      if (typeof f !== "function") return;
      a[name] = function () {
        return Promise.resolve(f.apply(a, arguments)).catch(function (e) {
          if (!isCloudflare(e)) throw e;
          if (!fixed) {
            var page = (e && e.resolutionURL) || g.__suwatteCloudflare || lastRequestUrl || a.info.baseUrl;
            a.cloudflareRequest = function () {
              return { url: str(page), headers: {} };
            };
          }
          throw new Error("Cloudflare check: open the source in the WebView (" + (e && e.message ? e.message : str(e)) + ")");
        });
      };
    });
    return a;
  }

  function evaluate(code) {
    // Browserify's standalone wrapper: CommonJS when `module` exists, else a global STTPackage.
    var module = { exports: {} };
    var fn = new Function("exports", "module", "require", code + "\n;return typeof SourcePackage !== 'undefined' ? SourcePackage : typeof STTPackage !== 'undefined' ? STTPackage : undefined;");
    var out = fn.call(g, module.exports, module, g.require);
    if (module.exports && module.exports.Target) return module.exports;
    return out || g.STTPackage || module.exports;
  }

  g.__suwatteShim = {
    shimVersion: SHIM_VERSION,
    /** Loads one runner: entry `{runner, listUrl}`, code the bundle text. */
    load: function (entryJSON, codeText) {
      var entry = typeof entryJSON === "string" ? JSON.parse(entryJSON) : entryJSON || {};
      var r = entry.runner || {};
      if (r.environment !== undefined && r.environment !== null && ["source", "jsc"].indexOf(String(r.environment).toLowerCase()) < 0 && Number(r.environment) !== 0) {
        throw new Error("Suwatte trackers are not supported in Yorin yet");
      }
      g.__suwatteCloudflare = null;
      var pkg = evaluate(str(codeText));
      var src;
      // The current toolchain (@suwatte/toolchain 1.x) exports `bootstrap()` and the metadata beside it instead of a class.
      if (pkg && !pkg.Target && typeof pkg.bootstrap === "function") {
        src = pkg.bootstrap();
        if (typeof src.getDirectory !== "function") {
          if (typeof src.getSearchResults !== "function" || typeof src.getContent !== "function") {
            throw new Error("not a Suwatte content source: getSearchResults or getContent missing");
          }
          var config = pkg.SourceConfiguration || (typeof src.getConfiguration === "function" ? src.getConfiguration() : null);
          return M.register(cloudflareAware(catalogAdapter(src, pkg.SourceMetadata, config)));
        }
        // Such a bundle can still carry a directory source, which the adapter below reads.
        if (!src.info) src.info = pkg.SourceMetadata;
        if (!src.config && pkg.SourceConfiguration) src.config = pkg.SourceConfiguration;
      } else {
        var Target = pkg && pkg.Target;
        if (!Target) throw new Error("not a Suwatte runner: the bundle has no Target");
        src = typeof Target === "function" ? new Target() : Target;
      }
      if (typeof src.getDirectory !== "function" && typeof src.getChapterPages === "function") src = modern(src);
      var missing = ["getContent", "getChapters", "getChapterData", "getDirectory", "getDirectoryConfig"].filter(function (n) {
        return typeof src[n] !== "function";
      });
      if (missing.length) throw new Error("not a Suwatte content source: " + missing.join(", ") + " missing");
      return M.register(cloudflareAware(adapter(src, r, entry.listUrl)));
    },
  };
})(typeof globalThis !== "undefined" ? globalThis : this);
