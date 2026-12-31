// Reference runner for the JS shims' fixtures (contracts/fixtures/sources/<format>/cases.json).
//
// It plays the app: a fresh context per case with a fake host (HTTP answered only from the case file's
// routes), the real preludes, then the shims, exactly as the README's load order says: the media
// context (`__mediaHost`, media-prelude.js) for Sora, Hayase and Seanime streams and torrents; the
// manga context (`__host`, host API 2) for Paperback, Mana, Suwatte and Seanime manga; the novel
// context (`__novelHost`, the novel runtime) for IReader JS and Mana book sources. The apps' own tests must give the same
// results; this runner keeps the fixtures honest.
//
//   node contracts/source-shims/test/run.mjs                 # run every case, exit 1 on a failure
//   node contracts/source-shims/test/run.mjs --print         # print each case's actual result
//   node contracts/source-shims/test/run.mjs --only paperback
import { readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import vm from "node:vm";
import { isDeepStrictEqual } from "node:util";
import { createHash } from "node:crypto";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../../..");
const fixtures = join(root, "contracts/fixtures/sources");
const shims = join(root, "contracts/source-shims");
const PRELUDE = join(root, "apps/desktop/crates/yorin-media-src/src/media-prelude.js");
const NOVEL = join(root, "shared/novel-runtime/dist");
const print = process.argv.includes("--print");
const only = process.argv.includes("--only") ? process.argv[process.argv.indexOf("--only") + 1] : null;

const read = (p) => readFileSync(p, "utf8");
const readJSON = (p) => JSON.parse(read(p));

function context(spec, dir, settings, sourceId) {
  const requests = [];
  const host = {
    http(requestJSON, callback) {
      const req = JSON.parse(requestJSON);
      const url = req.url.split("#")[0];
      requests.push(`${req.method} ${url}`);
      const route = (spec.routes || []).find(
        (r) => (r.match === "prefix" ? url.startsWith(r.url) : url === r.url) && (!r.method || r.method === req.method),
      );
      setTimeout(() => {
        if (!route) return callback(null, JSON.stringify({ status: 404, headers: {}, body: "not found", url }));
        const body = route.file ? read(join(dir, route.file)) : typeof route.body === "string" ? route.body : JSON.stringify(route.body ?? "");
        callback(null, JSON.stringify({ status: route.status ?? 200, headers: route.headers ?? {}, body, url }));
      }, 0);
    },
    setTimer(ms, fn) {
      return setTimeout(fn, ms);
    },
    clearTimer(id) {
      clearTimeout(id);
    },
    log() {},
    parseHtml() {
      throw new Error("no HTML parser in the reference runner");
    },
  };
  const g = { __mediaHost: host, __SOURCE_ID: sourceId, __settings: { [sourceId]: settings || {} } };
  vm.createContext(g);
  vm.runInContext(read(PRELUDE), g, { filename: "media-prelude.js" });
  return { g, requests };
}

function route(spec, req) {
  const url = req.url.split("#")[0];
  return (spec.routes || []).find(
    (r) =>
      (r.match === "prefix" ? url.startsWith(r.url) : url === r.url) &&
      (!r.method || r.method === req.method) &&
      (r.requestBody === undefined || r.requestBody === req.body),
  );
}

function routeBody(r, dir, responseType) {
  if (responseType === "base64") {
    return (r.file ? readFileSync(join(dir, r.file)) : Buffer.from(routeBody(r, dir), "utf8")).toString("base64");
  }
  return r.file ? read(join(dir, r.file)) : typeof r.body === "string" ? r.body : JSON.stringify(r.body ?? "");
}

function logLine(req, spec) {
  let line = `${req.method} ${req.url.split("#")[0]}`;
  for (const h of spec.logHeaders || []) {
    const k = Object.keys(req.headers || {}).find((x) => x.toLowerCase() === h.toLowerCase());
    if (k) line += ` ${h}=${req.headers[k]}`;
  }
  if (req.body) line += ` body=${req.body}`;
  return line;
}

/** A page the fake WebView "loads": the poll script runs in its own context until it answers. */
function fakeWebview(payloadJSON, callback, requests) {
  const p = JSON.parse(payloadJSON);
  requests.push(`WEBVIEW ${p.url}${p.html !== undefined ? " (html)" : ""}`);
  const page = vm.createContext({});
  vm.runInContext("var window = this; var self = this;", page);
  let tries = 0;
  const poll = () => {
    let result = "";
    try {
      result = p.pollScript ? vm.runInContext(p.pollScript, page) : "";
    } catch (e) {
      return callback(String(e.message || e), null);
    }
    if (typeof result === "string" && result) {
      return callback(null, JSON.stringify({ payloads: [], result, html: p.html || "", url: p.url, timedOut: false }));
    }
    if (++tries > 20) return callback(null, JSON.stringify({ payloads: [], result: null, html: "", url: p.url, timedOut: true }));
    setImmediate(poll);
  };
  setImmediate(poll);
}

/** The manga JS source context (host API 2): `__host` like the apps' manga prelude builds it. */
function mangaContext(spec, dir, prefs) {
  const requests = [];
  const store = new Map(Object.entries(prefs || {}).map(([k, v]) => [k, JSON.stringify(JSON.stringify(v))]));
  const host = {
    apiLevel: 2,
    http(payloadJSON, callback) {
      const req = JSON.parse(payloadJSON);
      requests.push(logLine(req, spec));
      const r = route(spec, req);
      setTimeout(() => {
        const base64 = req.responseType === "base64";
        if (!r) return callback(null, JSON.stringify({ status: 404, url: req.url, headers: {}, body: base64 ? Buffer.from("not found").toString("base64") : "not found" }));
        if (r.headers && r.headers["cf-mitigated"] === "challenge") return callback(`Blocked by a Cloudflare check at ${req.url}`, null);
        callback(null, JSON.stringify({ status: r.status ?? 200, url: req.url, headers: r.headers ?? {}, body: routeBody(r, dir, req.responseType) }));
      }, 0);
    },
    webview(payloadJSON, callback) {
      fakeWebview(payloadJSON, callback, requests);
    },
    parseHtml() {
      throw new Error("no __host.parseHtml in the reference runner");
    },
    prefGet: (source, key) => (store.has(key) ? store.get(key) : null),
    prefSet: (source, key, json) => store.set(key, json),
    md5: (text) => createHash("md5").update(String(text)).digest("hex"),
    sha256: (text) => createHash("sha256").update(String(text)).digest("hex"),
    base64Encode: (text) => Buffer.from(String(text), "utf8").toString("base64"),
    base64Decode: (text) => Buffer.from(String(text), "base64").toString("utf8"),
    evaluate: () => null,
    log() {},
  };
  const g = { __host: host };
  vm.createContext(g);
  for (const f of ["prelude.js", "vendor.js"]) vm.runInContext(read(join(NOVEL, f)), g, { filename: f });
  for (const f of ["common/shim-base.js", "common/manga-base.js"]) vm.runInContext(read(join(shims, f)), g, { filename: f });
  return { g, requests, store };
}

function invoke(runtime, method, args) {
  return new Promise((resolveCall) => {
    runtime.invoke(method, JSON.stringify(args), (error, json) => resolveCall({ error, value: error === null ? JSON.parse(json) : null }));
  });
}

function check(name, expect, got, failures) {
  if (print) console.log(`--- ${name}\n${JSON.stringify(got.error !== undefined && got.error !== null ? { error: got.error } : got.value)}`);
  if (expect.error) {
    if (!got.error || !String(got.error).includes(expect.error.contains)) failures.push(`${name}: expected an error with "${expect.error.contains}", got ${JSON.stringify(got)}`);
    return;
  }
  if (got.error) return failures.push(`${name}: ${got.error}`);
  if ("equals" in expect && !isDeepStrictEqual(got.value, expect.equals)) {
    failures.push(`${name}: result differs\n  expected ${JSON.stringify(expect.equals)}\n  actual   ${JSON.stringify(got.value)}`);
  }
}

async function runSora(failures) {
  const dir = join(fixtures, "sora");
  const spec = readJSON(join(dir, "cases.json"));
  const shim = read(join(shims, "sora/sora-shim.js"));
  for (const c of spec.cases) {
    const mod = spec.modules[c.module];
    const { g, requests } = context(spec, dir, c.settings, mod.sourceId);
    let got;
    try {
      g.__soraModule = read(join(dir, mod.manifest));
      vm.runInContext(read(join(dir, mod.script)), g, { filename: mod.script });
      vm.runInContext(shim, g, { filename: "sora-shim.js" });
      if (c.call === "describe") got = { error: null, value: JSON.parse(g.__mediaRuntime.describe()) };
      else {
        for (const pre of c.before || []) await invoke(g.__mediaRuntime, pre.call, pre.args);
        got = await invoke(g.__mediaRuntime, c.call, c.args);
      }
    } catch (e) {
      got = { error: String(e && e.message ? e.message : e), value: null };
    }
    check(`sora: ${c.name}`, c.expect, got, failures);
    if (c.expect.requests && !isDeepStrictEqual(requests, c.expect.requests)) {
      failures.push(`sora: ${c.name}: requests differ\n  expected ${JSON.stringify(c.expect.requests)}\n  actual   ${JSON.stringify(requests)}`);
    }
  }
  return spec.cases.length;
}

async function runHayase(failures) {
  const dir = join(fixtures, "hayase");
  const spec = readJSON(join(dir, "cases.json"));
  const shim = read(join(shims, "hayase/hayase-shim.js"));
  for (const c of spec.cases) {
    const { g, requests } = context(spec, dir, c.settings, c.sourceId || "hayase.example");
    let got;
    try {
      vm.runInContext(shim, g, { filename: "hayase-shim.js" });
      if (c.call === "parseManifest") {
        got = { error: null, value: JSON.parse(JSON.stringify(g.__hayaseShim.parseManifest(read(join(dir, c.manifest)), c.manifestUrl))) };
      } else {
        const manifest = g.__hayaseShim.parseManifest(read(join(dir, spec.manifest.file)), spec.manifest.url);
        const entry = manifest.extensions.find((e) => e.id === c.extension);
        if (!entry) throw new Error(`no extension ${c.extension} in the manifest`);
        const file = spec.code[c.extension];
        g.__hayaseShim.load(JSON.stringify(entry), file ? read(join(dir, file)) : "");
        if (c.call === "describe") got = { error: null, value: JSON.parse(g.__hayaseRuntime.describe()) };
        else got = await invoke(g.__hayaseRuntime, c.call, c.args);
      }
    } catch (e) {
      got = { error: String(e && e.message ? e.message : e), value: null };
    }
    check(`hayase: ${c.name}`, c.expect, got, failures);
    if (c.expect.requests && !isDeepStrictEqual(requests, c.expect.requests)) {
      failures.push(`hayase: ${c.name}: requests differ\n  expected ${JSON.stringify(c.expect.requests)}\n  actual   ${JSON.stringify(requests)}`);
    }
  }
  return spec.cases.length;
}

function mangaInvoke(g, method, args) {
  return new Promise((resolveCall) => {
    g.__extension.default.invoke(0, method, JSON.stringify(args ?? []), (error, json) =>
      resolveCall({ error, value: error === null ? JSON.parse(json) : null }),
    );
  });
}

/** Seanime TypeScript extensions: the context loads ts-strip.js before the shim (README, "Seanime"). */
function loadTsStrip(g, format, src, dir) {
  if (format !== "seanime" || !src || !src.manifest) return;
  if (String(readJSON(join(dir, src.manifest)).language || "").toLowerCase() !== "typescript") return;
  vm.runInContext(read(join(shims, "seanime/ts-strip.js")), g, { filename: "ts-strip.js" });
}

/** What the host hands the format's `load(entry, code)`, from the repository file the Add sheet read. */
const ENTRY = {
  paperback(src, dir) {
    const repo = readJSON(join(dir, src.versioning));
    return { source: repo.sources.find((s) => s.id === src.id), builtWith: repo.builtWith, repoUrl: src.repoUrl };
  },
  mana(src, dir) {
    const repo = readJSON(join(dir, src.list));
    return { source: repo.sources.find((s) => s.id === src.id), repoUrl: src.repoUrl };
  },
  suwatte(src, dir) {
    const list = readJSON(join(dir, src.list));
    return { runner: list.runners.find((r) => r.id === src.id), listUrl: src.repoUrl };
  },
  seanime(src, dir) {
    const e = { manifest: readJSON(join(dir, src.manifest)), manifestUrl: src.manifestUrl };
    if (src.transpiled) e.transpiled = true;
    return e;
  },
};

async function runMangaFormat(format, failures) {
  const dir = join(fixtures, format);
  const spec = readJSON(join(dir, "cases.json"));
  let count = 0;
  for (const c of spec.cases.filter((x) => (x.context || "manga") === "manga")) {
    count++;
    const src = spec.sources[c.source];
    const { g, requests } = mangaContext(spec, dir, c.prefs);
    let got;
    try {
      loadTsStrip(g, format, src, dir);
      vm.runInContext(read(join(shims, spec.shim)), g, { filename: spec.shim });
      const entry = ENTRY[format](src, dir);
      const code = src.code ? read(join(dir, src.code)) : "";
      if (c.call === "load") {
        g[spec.loader].load(JSON.stringify(entry), code);
        got = { error: null, value: true };
      } else {
        g[spec.loader].load(JSON.stringify(entry), code);
        if (c.call === "describe") got = { error: null, value: JSON.parse(g.__extension.default.describe(0)) };
        else {
          for (const pre of c.before || []) {
            const r = await mangaInvoke(g, pre.call, pre.args);
            if (pre.expectError && !r.error) throw new Error(`before ${pre.call} should have failed`);
          }
          got = await mangaInvoke(g, c.call, c.args);
        }
      }
    } catch (e) {
      got = { error: String(e && e.message ? e.message : e), value: null };
    }
    check(`${format}: ${c.name}`, c.expect, got, failures);
    if (c.expect.requests && !isDeepStrictEqual(requests, c.expect.requests)) {
      failures.push(`${format}: ${c.name}: requests differ\n  expected ${JSON.stringify(c.expect.requests)}\n  actual   ${JSON.stringify(requests)}`);
    }
  }
  return count;
}

/** Seanime streams and torrents (and manifest parsing) in the media context. */
async function runSeanimeMedia(failures) {
  const format = "seanime";
  const dir = join(fixtures, format);
  const spec = readJSON(join(dir, "cases.json"));
  let count = 0;
  for (const c of spec.cases.filter((x) => x.context === "media" || x.context === "manifest")) {
    count++;
    const src = spec.sources[c.source] || {};
    const { g, requests } = context(spec, dir, c.settings, src.sourceId || "seanime.example");
    let got;
    try {
      for (const f of ["prelude.js", "vendor.js"]) vm.runInContext(read(join(NOVEL, f)), g, { filename: f });
      vm.runInContext(read(join(shims, "common/shim-base.js")), g, { filename: "shim-base.js" });
      if (c.context !== "manifest") loadTsStrip(g, format, src, dir);
      vm.runInContext(read(join(shims, spec.shim)), g, { filename: spec.shim });
      if (c.context === "manifest") {
        got = { error: null, value: JSON.parse(JSON.stringify(g.__seanimeShim.parseManifest(read(join(dir, c.manifest)), c.manifestUrl))) };
      } else {
        g.__seanimeShim.load(JSON.stringify(ENTRY.seanime(src, dir)), src.code ? read(join(dir, src.code)) : "");
        const runtime = c.runtime === "torrent" ? g.__seanimeRuntime : g.__mediaRuntime;
        if (c.call === "load") got = { error: null, value: true };
        else if (c.call === "describe") got = { error: null, value: JSON.parse(runtime.describe()) };
        else {
          for (const pre of c.before || []) {
            // A `settings` step replaces the stored values, as a host does when the user changes one.
            if (pre.settings) g.__settings = { [src.sourceId || "seanime.example"]: pre.settings };
            else await invoke(runtime, pre.call, pre.args);
          }
          got = await invoke(runtime, c.call, c.args);
        }
      }
    } catch (e) {
      got = { error: String(e && e.message ? e.message : e), value: null };
    }
    check(`${format}: ${c.name}`, c.expect, got, failures);
    if (c.expect.requests && !isDeepStrictEqual(requests, c.expect.requests)) {
      failures.push(`${format}: ${c.name}: requests differ\n  expected ${JSON.stringify(c.expect.requests)}\n  actual   ${JSON.stringify(requests)}`);
    }
  }
  return count;
}

/** A fresh novel engine context (`__novelHost`, the novel runtime: prelude.js, vendor.js, runtime.js). */
function novelContext(spec, dir) {
  const requests = [];
  const storage = new Map();
  const timers = new Map();
  let g;
  const host = {
    http(requestJSON, cb) {
      const req = JSON.parse(requestJSON);
      requests.push(logLine(req, spec));
      const r = route(spec, req);
      setImmediate(() => cb(r ? { status: r.status ?? 200, url: req.url, headers: r.headers ?? {}, bodyBase64: routeBody(r, dir, "base64") } : { status: 404, url: req.url, headers: {}, body: "not found" }));
    },
    setTimer(id, ms) {
      timers.set(id, setTimeout(() => { timers.delete(id); g.__fireTimer(id); }, ms));
    },
    clearTimer(id) {
      clearTimeout(timers.get(id));
      timers.delete(id);
    },
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
    storageSet: (k, json) => (json === "" ? storage.delete(k) : storage.set(k, json)),
    storageKeys: () => [...storage.keys()],
    storageClear: () => storage.clear(),
    log() {},
  };
  g = vm.createContext({ __novelHost: host });
  for (const f of ["prelude.js", "vendor.js", "runtime.js"]) vm.runInContext(read(join(NOVEL, f)), g, { filename: f });
  return { g, requests };
}

function novelInvoke(g, method, args) {
  return new Promise((ok) => g.__novelRuntime.invoke(method, JSON.stringify(args ?? []), (json) => ok(JSON.parse(json)))).then((value) =>
    value && value.error ? { error: JSON.stringify(value.error), value: null } : { error: null, value },
  );
}

/** Mana book sources in the novel context, and the install rule (`context` novel and install). */
async function runManaNovel(failures) {
  const format = "mana";
  const dir = join(fixtures, format);
  const spec = readJSON(join(dir, "cases.json"));
  let count = 0;
  for (const c of spec.cases.filter((x) => x.context === "novel" || x.context === "install")) {
    count++;
    const src = spec.sources[c.source];
    const code = read(join(dir, src.code));
    let got;
    let requests = [];
    try {
      if (c.context === "install") {
        const g = vm.createContext({});
        vm.runInContext(read(join(shims, "common/shim-base.js")), g, { filename: "shim-base.js" });
        vm.runInContext(read(join(shims, spec.shim)), g, { filename: spec.shim });
        got = { error: null, value: g.__manaShim.isDocumentSource(code) };
      } else {
        const made = novelContext(spec, dir);
        const g = made.g;
        requests = made.requests;
        vm.runInContext(read(join(shims, "common/shim-base.js")), g, { filename: "shim-base.js" });
        vm.runInContext(read(join(shims, spec.shim)), g, { filename: spec.shim });
        const loaded = JSON.parse(g.__manaShim.loadNovel(JSON.stringify(ENTRY.mana(src, dir)), code));
        if (c.call === "load") got = { error: null, value: loaded };
        else if (loaded.error) got = { error: JSON.stringify(loaded.error), value: null };
        else if (c.call === "describe") got = { error: null, value: JSON.parse(g.__novelRuntime.describe()) };
        else got = await novelInvoke(g, c.call, c.args);
      }
    } catch (e) {
      got = { error: String(e && e.message ? e.message : e), value: null };
    }
    check(`${format} (${c.context}): ${c.name}`, c.expect, got, failures);
    if (c.expect.requests && !isDeepStrictEqual(requests, c.expect.requests)) {
      failures.push(`${format}: ${c.name}: requests differ\n  expected ${JSON.stringify(c.expect.requests)}\n  actual   ${JSON.stringify(requests)}`);
    }
  }
  return count;
}

/** IReader JS in the novel engine context (`__novelHost`, the novel runtime). */
async function runIReader(failures) {
  const format = "ireader";
  const dir = join(fixtures, format);
  const spec = readJSON(join(dir, "cases.json"));
  for (const c of spec.cases) {
    const requests = [];
    const storage = new Map();
    const timers = new Map();
    let g;
    const host = {
      http(requestJSON, cb) {
        const req = JSON.parse(requestJSON);
        requests.push(logLine(req, spec));
        const r = route(spec, req);
        setImmediate(() => cb(r ? { status: r.status ?? 200, url: req.url, headers: r.headers ?? {}, body: routeBody(r, dir) } : { status: 404, url: req.url, headers: {}, body: "not found" }));
      },
      setTimer(id, ms) {
        timers.set(id, setTimeout(() => { timers.delete(id); g.__fireTimer(id); }, ms));
      },
      clearTimer(id) {
        clearTimeout(timers.get(id));
        timers.delete(id);
      },
      storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
      storageSet: (k, json) => (json === "" ? storage.delete(k) : storage.set(k, json)),
      storageKeys: () => [...storage.keys()],
      storageClear: () => storage.clear(),
      log() {},
    };
    g = vm.createContext({ __novelHost: host });
    let got;
    try {
      for (const f of ["prelude.js", "vendor.js", "runtime.js"]) vm.runInContext(read(join(NOVEL, f)), g, { filename: f });
      vm.runInContext(read(join(shims, spec.shim)), g, { filename: spec.shim });
      if (c.call === "parseIndex") {
        got = { error: null, value: JSON.parse(JSON.stringify(g.__ireaderShim.parseIndex(read(join(dir, c.index)), c.indexUrl))) };
      } else {
        const src = spec.sources[c.source];
        const index = JSON.parse(JSON.stringify(g.__ireaderShim.parseIndex(read(join(dir, src.index)), src.indexUrl)));
        const entry = index.find((e) => e.id === src.id);
        const loaded = JSON.parse(g.__ireaderShim.load(JSON.stringify(entry), src.runtime ? read(join(dir, src.runtime)) : "", read(join(dir, src.code))));
        if (c.call === "load") got = { error: null, value: loaded };
        else if (c.call === "describe") got = { error: null, value: JSON.parse(g.__novelRuntime.describe()) };
        else {
          const value = await new Promise((ok) => g.__novelRuntime.invoke(c.call, JSON.stringify(c.args ?? []), (json) => ok(JSON.parse(json))));
          got = value && value.error ? { error: JSON.stringify(value.error), value: null } : { error: null, value };
        }
      }
    } catch (e) {
      got = { error: String(e && e.message ? e.message : e), value: null };
    }
    check(`${format}: ${c.name}`, c.expect, got, failures);
    if (c.expect.requests && !isDeepStrictEqual(requests, c.expect.requests)) {
      failures.push(`${format}: ${c.name}: requests differ\n  expected ${JSON.stringify(c.expect.requests)}\n  actual   ${JSON.stringify(requests)}`);
    }
  }
  return spec.cases.length;
}

const RUNNERS = {
  sora: runSora,
  hayase: runHayase,
  paperback: (f) => runMangaFormat("paperback", f),
  mana: async (f) => (await runMangaFormat("mana", f)) + (await runManaNovel(f)),
  suwatte: (f) => runMangaFormat("suwatte", f),
  seanime: async (f) => (await runMangaFormat("seanime", f)) + (await runSeanimeMedia(f)),
  ireader: runIReader,
};

const failures = [];
let n = 0;
for (const [name, run] of Object.entries(RUNNERS)) if (!only || only === name) n += await run(failures);
if (failures.length) {
  console.error(failures.join("\n"));
  console.error(`${failures.length} of ${n} cases failed`);
  process.exit(1);
}
console.log(`${n} cases passed`);
