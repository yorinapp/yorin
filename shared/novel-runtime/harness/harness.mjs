// Evaluates dist/{prelude,vendor,runtime}.js in a fresh vm context with a fake __novelHost whose
// http replays recorded fixtures (no network), the way a native app embeds them.
import vm from "node:vm";
import { readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
export const distDir = resolve(here, "../dist");
export const exampleDir = resolve(here, "../../../contracts/fixtures/novels/plugins/example");

export function readDist(name) {
    return readFileSync(join(distDir, name), "utf8");
}

/**
 * Replays `{recordings: [{method, url, body?, status, headers, bodyFile|body}]}` from `baseDir`. Several recordings
 * that match the same request are answered in turn (the n-th request gets the n-th one, the last one repeats).
 */
export function replayer(recordings, baseDir, misses) {
    const served = new Map();
    return (requestJSON, cb) => {
        const req = JSON.parse(requestJSON);
        const matches = recordings.filter((r) => r.method === req.method && r.url === req.url && (r.body === undefined || r.body === req.body));
        const key = `${req.method} ${req.url} ${req.body || ""}`;
        const n = served.get(key) || 0;
        served.set(key, n + 1);
        const hit = matches[Math.min(n, matches.length - 1)];
        if (!hit) {
            misses.push(`${req.method} ${req.url}${req.body ? " " + req.body : ""}`);
            setImmediate(() => cb({ error: "no recording for " + req.method + " " + req.url }));
            return;
        }
        const body = hit.bodyFile ? readFileSync(join(baseDir, hit.bodyFile)) : Buffer.from(hit.body || "");
        // Alternate between the two body shapes a host may use.
        const res = { status: hit.status, url: hit.url, headers: hit.headers || {} };
        if (hit.bodyFile && hit.bodyFile.endsWith(".json")) res.body = body.toString("utf8");
        else res.bodyBase64 = body.toString("base64");
        setImmediate(() => cb(res));
    };
}

/** A fresh engine context. `http(requestJSON, cb)` defaults to failing every request. */
export function createRuntime({ http, files = ["prelude.js", "vendor.js", "runtime.js"], progress = true, timerScale = 1 } = {}) {
    const logs = [];
    const events = [];
    const storage = new Map();
    const timers = new Map();
    let context;
    const host = {
        http: http || ((req, cb) => setImmediate(() => cb({ error: "offline" }))),
        setTimer(id, ms) { timers.set(id, setTimeout(() => { timers.delete(id); context.__fireTimer(id); }, ms * timerScale)); },
        clearTimer(id) { clearTimeout(timers.get(id)); timers.delete(id); },
        storageGet: (key) => (storage.has(key) ? storage.get(key) : null),
        storageSet: (key, json) => { if (json === "") storage.delete(key); else storage.set(key, json); },
        storageKeys: () => [...storage.keys()],
        storageClear: () => storage.clear(),
        log: (level, msg) => logs.push([level, msg]),
    };
    // Optional hook: `progress: false` is a host that predates it.
    if (progress) host.progress = (json) => events.push(JSON.parse(json));
    // Only the host object crosses in: the engine under test has no Node globals.
    context = vm.createContext({ __novelHost: host });
    for (const f of files) vm.runInContext(readDist(f), context, { filename: f });

    const rt = context.__novelRuntime;
    const unwrap = (json) => JSON.parse(json);
    return {
        context, logs, storage, events, timers,
        cancel: () => rt.cancel(),
        eval: (code) => vm.runInContext(code, context),
        load: (source, id = "test") => unwrap(rt.load(source, id)),
        describe: () => unwrap(rt.describe()),
        invoke: (method, args = []) => new Promise((ok) => rt.invoke(method, JSON.stringify(args), (json) => ok(unwrap(json)))),
        loadFile: (path, id) => unwrap(rt.load(readFileSync(path, "utf8"), id)),
    };
}
