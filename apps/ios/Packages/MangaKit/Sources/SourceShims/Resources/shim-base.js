// Yorin source shims: shared base (shim-base 1).
//
// Loaded once into any JS context that runs a step-3 shim (manga, media or novel context), before the
// format's shim. It installs the Web APIs bare engines lack (URL, URLSearchParams, TextEncoder,
// TextDecoder, atob, btoa, console), each only when missing, and `__shimBase`: small helpers and the
// settings-form mapper every format shares (contracts/source-shims/README.md, "Settings rows").
//
// Written for Yorin; no third-party code. Every app bundles this exact file and checks its SHA-256
// (shims.sha256).
(function (g) {
  "use strict";

  function str(v) {
    return v === undefined || v === null ? "" : String(v);
  }

  function trim(v) {
    return str(v).replace(/^\s+|\s+$/g, "");
  }

  function define(name, value) {
    if (typeof g[name] === "undefined") Object.defineProperty(g, name, { value: value, writable: true, configurable: true });
  }

  // ── console ──────────────────────────────────────────────────────────────

  if (typeof g.console === "undefined") {
    var log = function (level) {
      return function () {
        var parts = [];
        for (var i = 0; i < arguments.length; i++) {
          var a = arguments[i];
          try {
            parts.push(typeof a === "string" ? a : a instanceof Error ? a.message : JSON.stringify(a));
          } catch (e) {
            parts.push(String(a));
          }
        }
        var h = g.__host || g.__mediaHost || g.__novelHost;
        if (h && typeof h.log === "function") h.log(level, parts.join(" "));
      };
    };
    define("console", { log: log("info"), info: log("info"), debug: log("debug"), warn: log("warn"), error: log("error") });
  }

  // ── UTF-8 and base64 ─────────────────────────────────────────────────────

  function utf8Encode(text) {
    var s = str(text);
    var out = [];
    for (var i = 0; i < s.length; i++) {
      var c = s.charCodeAt(i);
      if (c >= 0xd800 && c < 0xdc00 && i + 1 < s.length) {
        var d = s.charCodeAt(i + 1);
        if (d >= 0xdc00 && d < 0xe000) {
          c = 0x10000 + ((c - 0xd800) << 10) + (d - 0xdc00);
          i++;
        }
      }
      if (c < 0x80) out.push(c);
      else if (c < 0x800) out.push(0xc0 | (c >> 6), 0x80 | (c & 63));
      else if (c < 0x10000) out.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
      else out.push(0xf0 | (c >> 18), 0x80 | ((c >> 12) & 63), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
    }
    return new Uint8Array(out);
  }

  function utf8Decode(bytes) {
    var b = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes || []);
    var out = "";
    for (var i = 0; i < b.length; ) {
      var c = b[i++];
      if (c >= 0xf0) {
        c = ((c & 7) << 18) | ((b[i++] & 63) << 12) | ((b[i++] & 63) << 6) | (b[i++] & 63);
        c -= 0x10000;
        out += String.fromCharCode(0xd800 + (c >> 10), 0xdc00 + (c & 1023));
        continue;
      }
      if (c >= 0xe0) c = ((c & 15) << 12) | ((b[i++] & 63) << 6) | (b[i++] & 63);
      else if (c >= 0xc0) c = ((c & 31) << 6) | (b[i++] & 63);
      out += String.fromCharCode(c);
    }
    return out;
  }

  var B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

  function bytesToBase64(bytes) {
    var b = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes || []);
    var out = "";
    for (var i = 0; i < b.length; i += 3) {
      var n = (b[i] << 16) | ((b[i + 1] || 0) << 8) | (b[i + 2] || 0);
      out += B64.charAt(n >> 18) + B64.charAt((n >> 12) & 63);
      out += i + 1 < b.length ? B64.charAt((n >> 6) & 63) : "=";
      out += i + 2 < b.length ? B64.charAt(n & 63) : "=";
    }
    return out;
  }

  function base64ToBytes(text) {
    var s = str(text).replace(/[\s=]/g, "").replace(/-/g, "+").replace(/_/g, "/");
    var out = [];
    var buffer = 0;
    var bits = 0;
    for (var i = 0; i < s.length; i++) {
      var v = B64.indexOf(s.charAt(i));
      if (v < 0) throw new Error("invalid base64");
      buffer = (buffer << 6) | v;
      bits += 6;
      if (bits >= 8) {
        bits -= 8;
        out.push((buffer >> bits) & 255);
      }
    }
    return new Uint8Array(out);
  }

  define("TextEncoder", function TextEncoder() {
    this.encoding = "utf-8";
    this.encode = function (text) {
      return utf8Encode(text);
    };
  });
  define("TextDecoder", function TextDecoder() {
    this.encoding = "utf-8";
    this.decode = function (bytes) {
      if (bytes && bytes.buffer instanceof ArrayBuffer && !(bytes instanceof Uint8Array)) bytes = new Uint8Array(bytes.buffer);
      return utf8Decode(bytes instanceof ArrayBuffer ? new Uint8Array(bytes) : bytes);
    };
  });
  define("btoa", function (text) {
    var s = str(text);
    var b = new Uint8Array(s.length);
    for (var i = 0; i < s.length; i++) b[i] = s.charCodeAt(i) & 255;
    return bytesToBase64(b);
  });
  define("atob", function (text) {
    var b = base64ToBytes(text);
    var out = "";
    for (var i = 0; i < b.length; i++) out += String.fromCharCode(b[i]);
    return out;
  });

  // ── URL and URLSearchParams ──────────────────────────────────────────────

  function encodeParam(v) {
    return encodeURIComponent(v).replace(/%20/g, "+");
  }

  function decodeParam(v) {
    try {
      return decodeURIComponent(v.replace(/\+/g, " "));
    } catch (e) {
      return v;
    }
  }

  function SearchParams(init, owner) {
    this._list = [];
    this._owner = owner || null;
    if (typeof init === "string") {
      var s = init.charAt(0) === "?" ? init.slice(1) : init;
      if (s) {
        var parts = s.split("&");
        for (var i = 0; i < parts.length; i++) {
          if (!parts[i]) continue;
          var eq = parts[i].indexOf("=");
          this._list.push(eq < 0 ? [decodeParam(parts[i]), ""] : [decodeParam(parts[i].slice(0, eq)), decodeParam(parts[i].slice(eq + 1))]);
        }
      }
    } else if (Array.isArray(init)) {
      for (var j = 0; j < init.length; j++) this._list.push([str(init[j][0]), str(init[j][1])]);
    } else if (init && typeof init === "object") {
      for (var k in init) if (Object.prototype.hasOwnProperty.call(init, k)) this._list.push([k, str(init[k])]);
    }
  }
  SearchParams.prototype = {
    _sync: function () {
      if (this._owner) {
        var q = this.toString();
        this._owner._search = q ? "?" + q : "";
      }
    },
    append: function (k, v) {
      this._list.push([str(k), str(v)]);
      this._sync();
    },
    set: function (k, v) {
      var key = str(k);
      var found = false;
      var out = [];
      for (var i = 0; i < this._list.length; i++) {
        if (this._list[i][0] !== key) out.push(this._list[i]);
        else if (!found) {
          out.push([key, str(v)]);
          found = true;
        }
      }
      if (!found) out.push([key, str(v)]);
      this._list = out;
      this._sync();
    },
    get: function (k) {
      for (var i = 0; i < this._list.length; i++) if (this._list[i][0] === str(k)) return this._list[i][1];
      return null;
    },
    getAll: function (k) {
      return this._list.filter(function (p) { return p[0] === str(k); }).map(function (p) { return p[1]; });
    },
    has: function (k) {
      return this.get(k) !== null;
    },
    delete: function (k) {
      this._list = this._list.filter(function (p) { return p[0] !== str(k); });
      this._sync();
    },
    forEach: function (fn, self) {
      for (var i = 0; i < this._list.length; i++) fn.call(self, this._list[i][1], this._list[i][0], this);
    },
    keys: function () {
      return this._list.map(function (p) { return p[0]; })[Symbol.iterator]();
    },
    values: function () {
      return this._list.map(function (p) { return p[1]; })[Symbol.iterator]();
    },
    entries: function () {
      return this._list.map(function (p) { return [p[0], p[1]]; })[Symbol.iterator]();
    },
    toString: function () {
      return this._list.map(function (p) { return encodeParam(p[0]) + "=" + encodeParam(p[1]); }).join("&");
    },
  };
  if (typeof Symbol !== "undefined" && Symbol.iterator) SearchParams.prototype[Symbol.iterator] = SearchParams.prototype.entries;

  var URL_RE = /^([a-zA-Z][a-zA-Z0-9+.-]*:)(?:\/\/(?:([^:@\/?#]*)(?::([^@\/?#]*))?@)?(\[[^\]]*\]|[^:\/?#]*)(?::(\d*))?)?([^?#]*)(\?[^#]*)?(#.*)?$/;
  var DEFAULT_PORTS = { "http:": "80", "https:": "443", "ws:": "80", "wss:": "443", "ftp:": "21" };

  function normalizePath(path) {
    var parts = path.split("/");
    var out = [];
    for (var i = 0; i < parts.length; i++) {
      var p = parts[i];
      if (p === "..") {
        if (out.length > 1) out.pop();
      } else if (p !== ".") out.push(p);
      if ((p === "." || p === "..") && i === parts.length - 1) out.push("");
    }
    var joined = out.join("/");
    return joined.charAt(0) === "/" ? joined : "/" + joined;
  }

  function Url(input, base) {
    var s = trim(input instanceof Url ? input.href : input);
    var m = URL_RE.exec(s);
    if (!m) {
      if (base === undefined || base === null) throw new TypeError("Invalid URL: " + s);
      var b = base instanceof Url ? base : new Url(base);
      if (s.slice(0, 2) === "//") m = URL_RE.exec(b.protocol + s);
      else {
        var rest = /^([^?#]*)(\?[^#]*)?(#.*)?$/.exec(s);
        var path = rest[1];
        var search = rest[2];
        var hash = rest[3];
        if (!path) {
          path = b.pathname;
          if (search === undefined) search = b.search;
        } else if (path.charAt(0) !== "/") {
          path = b.pathname.replace(/[^\/]*$/, "") + path;
        }
        m = URL_RE.exec(b.protocol + "//" + b.host + normalizePath(path) + (search || "") + (hash || ""));
      }
      if (!m) throw new TypeError("Invalid URL: " + s);
    }
    this._protocol = m[1].toLowerCase();
    this.username = m[2] || "";
    this.password = m[3] || "";
    this._hostname = (m[4] || "").toLowerCase();
    this._port = m[5] && m[5] !== DEFAULT_PORTS[this._protocol] ? m[5] : "";
    var p = m[6] || "";
    this._pathname = m[4] !== undefined ? normalizePath(p || "/") : p;
    this._search = m[7] && m[7] !== "?" ? m[7] : "";
    this.hash = m[8] && m[8] !== "#" ? m[8] : "";
    this._params = null;
  }
  Url.prototype = {
    get protocol() { return this._protocol; },
    set protocol(v) { this._protocol = str(v).replace(/:?$/, ":").toLowerCase(); },
    get hostname() { return this._hostname; },
    set hostname(v) { this._hostname = str(v).toLowerCase(); },
    get port() { return this._port; },
    set port(v) { this._port = str(v); },
    get host() { return this._hostname + (this._port ? ":" + this._port : ""); },
    set host(v) {
      var parts = str(v).split(":");
      this._hostname = parts[0].toLowerCase();
      this._port = parts[1] || "";
    },
    get origin() { return this._protocol + "//" + this.host; },
    get pathname() { return this._pathname; },
    set pathname(v) { var p = str(v); this._pathname = p.charAt(0) === "/" ? p : "/" + p; },
    get search() { return this._search; },
    set search(v) {
      var q = str(v);
      this._search = q && q !== "?" ? (q.charAt(0) === "?" ? q : "?" + q) : "";
      this._params = null;
    },
    get searchParams() {
      if (!this._params) this._params = new SearchParams(this._search, this);
      return this._params;
    },
    get href() {
      var auth = this.username ? this.username + (this.password ? ":" + this.password : "") + "@" : "";
      var authority = this._hostname || this._protocol === "file:" ? "//" + auth + this.host : "";
      return this._protocol + authority + this._pathname + this._search + this.hash;
    },
    set href(v) {
      var u = new Url(v);
      for (var k in u) if (Object.prototype.hasOwnProperty.call(u, k)) this[k] = u[k];
    },
    toString: function () { return this.href; },
    toJSON: function () { return this.href; },
  };

  define("URL", Url);
  define("URLSearchParams", SearchParams);

  // ── Small shared helpers ─────────────────────────────────────────────────

  var LANGS = {
    english: "en", japanese: "ja", spanish: "es", french: "fr", german: "de", italian: "it", portuguese: "pt",
    arabic: "ar", russian: "ru", turkish: "tr", hindi: "hi", indonesian: "id", vietnamese: "vi", korean: "ko",
    chinese: "zh", polish: "pl", thai: "th", dutch: "nl", persian: "fa", hungarian: "hu", czech: "cs",
    multi: "all", multilanguage: "all", universal: "all", all: "all",
  };

  /** "English", "en", "en_US", "pt-BR", "UNIVERSAL" → "en", "en", "en", "pt-BR", "all". */
  function langCode(text) {
    var t = trim(text);
    if (!t) return "all";
    var word = LANGS[t.toLowerCase()];
    if (word) return word;
    var m = /^([a-zA-Z]{2,3})(?:[-_]([a-zA-Z]{2,4}))?$/.exec(t);
    if (m) {
      var base = m[1].toLowerCase();
      if (!m[2] || base === "en" || base === "ja" || base === "ko" || base === "fr" || base === "es" || base === "de" || base === "it") return base;
      return base + "-" + m[2].toUpperCase();
    }
    var first = /^([A-Za-z]+)/.exec(t);
    return (first && LANGS[first[1].toLowerCase()]) || "all";
  }

  /** Mihon's SManga status: 0 unknown, 1 ongoing, 2 completed, 5 cancelled, 6 on hiatus. */
  function mangaStatus(value) {
    if (typeof value === "number") return { 1: 1, 2: 2, 3: 5, 4: 6 }[value] || 0;
    var t = trim(value).toLowerCase();
    if (/hiatus|paused/.test(t)) return 6;
    if (/cancel|dropped|discontinued/.test(t)) return 5;
    if (/complete|finished|ended/.test(t)) return 2;
    if (/ongoing|releasing|publishing|airing/.test(t)) return 1;
    return 0;
  }

  /** A Date, an ISO string or milliseconds → milliseconds, or 0. */
  function millis(value) {
    if (value === undefined || value === null || value === "") return 0;
    if (typeof value === "number") return isFinite(value) ? value : 0;
    if (value instanceof Date) return isFinite(value.getTime()) ? value.getTime() : 0;
    var t = Date.parse(str(value));
    return isFinite(t) ? t : 0;
  }

  // ── Settings rows ────────────────────────────────────────────────────────
  //
  // Every format's settings form becomes `{sections: [{title, footer, rows}]}` with these rows:
  //   select       {key, title, subtitle?, value: string, options: [{value, label}]}
  //   multiSelect  {key, title, subtitle?, value: [string], options, minCount, maxCount}
  //   toggle       {key, title, subtitle?, value: boolean}
  //   text         {key, title, subtitle?, value: string, secret: boolean, placeholder?}
  //   stepper      {key, title, subtitle?, value: number, min, max, step}
  //   label        {key, title, subtitle?, value: string}          read-only
  //   unsupported  {key, title, message: "Not supported in Yorin yet"}
  // `key` is unique in the form; the app sends a change back as `setSetting [key, value]`.

  var UNSUPPORTED = "Not supported in Yorin yet";

  function options(list) {
    var out = [];
    for (var i = 0; i < (list || []).length; i++) {
      var o = list[i];
      if (o === null || o === undefined) continue;
      if (typeof o !== "object") out.push({ value: str(o), label: str(o) });
      else out.push({ value: str(o.id !== undefined ? o.id : o.value), label: str(o.title !== undefined ? o.title : o.label !== undefined ? o.label : o.id !== undefined ? o.id : o.value) });
    }
    return out;
  }

  function row(type, key, title, extra) {
    var r = { type: type, key: str(key), title: str(title) };
    for (var k in extra || {}) if (Object.prototype.hasOwnProperty.call(extra, k) && extra[k] !== undefined) r[k] = extra[k];
    return r;
  }

  var forms = {
    UNSUPPORTED: UNSUPPORTED,
    options: options,
    select: function (key, title, value, opts, subtitle) {
      return row("select", key, title, { subtitle: subtitle || undefined, value: str(value), options: options(opts) });
    },
    multiSelect: function (key, title, value, opts, minCount, maxCount, subtitle) {
      var list = options(opts);
      return row("multiSelect", key, title, {
        subtitle: subtitle || undefined,
        value: (Array.isArray(value) ? value : []).map(str),
        options: list,
        minCount: Number(minCount) > 0 ? Number(minCount) : 0,
        maxCount: Number(maxCount) > 0 ? Number(maxCount) : list.length,
      });
    },
    toggle: function (key, title, value, subtitle) {
      return row("toggle", key, title, { subtitle: subtitle || undefined, value: value === true || value === "true" });
    },
    text: function (key, title, value, secret, placeholder, subtitle) {
      return row("text", key, title, { subtitle: subtitle || undefined, value: str(value), secret: secret === true, placeholder: placeholder ? str(placeholder) : undefined });
    },
    stepper: function (key, title, value, min, max, step, subtitle) {
      var lo = isFinite(Number(min)) && min !== null && min !== undefined ? Number(min) : 0;
      var hi = isFinite(Number(max)) && max !== null && max !== undefined ? Number(max) : 100;
      var v = isFinite(Number(value)) && value !== null && value !== undefined ? Number(value) : lo;
      return row("stepper", key, title, { subtitle: subtitle || undefined, value: v, min: lo, max: hi, step: Number(step) > 0 ? Number(step) : 1 });
    },
    label: function (key, title, value, subtitle) {
      return row("label", key, title, { subtitle: subtitle || undefined, value: str(value) });
    },
    unsupported: function (key, title) {
      return row("unsupported", key, title, { message: UNSUPPORTED });
    },
    section: function (title, rows, footer) {
      return { title: title ? str(title) : null, footer: footer ? str(footer) : null, rows: rows || [] };
    },
    /** A value from the app, coerced to what the row expects. */
    coerce: function (r, value) {
      if (!r) return value;
      if (r.type === "toggle") return value === true || value === "true";
      if (r.type === "stepper") {
        var n = Number(value);
        if (!isFinite(n)) return r.value;
        return Math.min(r.max, Math.max(r.min, n));
      }
      if (r.type === "multiSelect") return (Array.isArray(value) ? value : []).map(str);
      return str(value);
    },
  };

  g.__shimBase = {
    version: 1,
    str: str,
    trim: trim,
    utf8Encode: utf8Encode,
    utf8Decode: utf8Decode,
    bytesToBase64: bytesToBase64,
    base64ToBytes: base64ToBytes,
    langCode: langCode,
    mangaStatus: mangaStatus,
    millis: millis,
    forms: forms,
  };
})(typeof globalThis !== "undefined" ? globalThis : this);
