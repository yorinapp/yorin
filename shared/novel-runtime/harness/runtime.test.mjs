import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";
import { join } from "node:path";
import { createRuntime, exampleDir, replayer } from "./harness.mjs";

const http = JSON.parse(readFileSync(join(exampleDir, "http.json"), "utf8"));

function exampleRuntime(misses = []) {
    return createRuntime({ http: replayer(http.recordings, exampleDir, misses) });
}

// ---------------------------------------------------------------- example plugins on recorded HTTP
for (const [file, expectedFile] of [["plugin.js", "expected.json"], ["plugin-paged.js", "expected-paged.json"], ["plugin-bookfiles.js", "expected-bookfiles.json"]]) {
    const expected = JSON.parse(readFileSync(join(exampleDir, expectedFile), "utf8"));
    test(`${file}: describe`, () => {
        const rt = exampleRuntime();
        assert.deepEqual(rt.loadFile(join(exampleDir, file), expected.describe.id), { ok: true });
        assert.deepEqual(rt.describe(), expected.describe);
    });
    for (const call of expected.calls) {
        test(`${file}: ${call.name}`, async () => {
            const misses = [];
            const rt = exampleRuntime(misses);
            assert.deepEqual(rt.loadFile(join(exampleDir, file), expected.describe.id), { ok: true });
            const result = await rt.invoke(call.method, call.args);
            assert.deepEqual(result, call.expected);
            assert.deepEqual(misses, [], "every request has a recording");
        });
    }
}

test("popularNovels merges given filter values over the defaults", async () => {
    const rt = exampleRuntime();
    rt.loadFile(join(exampleDir, "plugin.js"), "example-novels");
    const out = await rt.invoke("popularNovels", [1, { filters: { genre: { type: "Picker", value: "fantasy" }, completedOnly: true, tags: { type: "XCheckbox", value: { include: ["magic"] } } } }]);
    assert.deepEqual(out.map((n) => n.name), ["A Short Tale"]);
});

// ---------------------------------------------------------------- errors
test("a plugin requiring an unknown module at load gets kind missingModule", () => {
    const rt = createRuntime();
    const out = rt.loadFile(join(exampleDir, "plugin-missing-module.js"), "needs-module");
    assert.equal(out.error.kind, "missingModule");
    assert.equal(out.error.message, "needs @libs/protoFetch");
    assert.equal(rt.describe().error.kind, "plugin", "nothing is loaded");
});

test("a plugin requiring an unknown module lazily gets kind missingModule", async () => {
    const rt = createRuntime();
    assert.deepEqual(rt.loadFile(join(exampleDir, "plugin-lazy-missing-module.js"), "lazy"), { ok: true });
    const out = await rt.invoke("parseChapter", ["chapter/x/1"]);
    assert.deepEqual(out, { error: { message: "needs @libs/webviewFetch", kind: "missingModule" } });
});

test("fetchProto is not provided", () => {
    const rt = createRuntime();
    const out = rt.load(`const f = require("@libs/fetch"); if (f.fetchProto) throw new Error("has proto"); exports.default = {};`);
    assert.equal(out.error.kind, "plugin", "not a plugin, but no 'has proto'");
    assert.match(out.error.message, /not an LNReader plugin/);
});

test("an HTTP 404 gives kind http, a browser check gives kind challenge", async () => {
    const rt = exampleRuntime();
    rt.loadFile(join(exampleDir, "plugin.js"), "example-novels");
    assert.equal((await rt.invoke("parseNovel", ["novel/gone"])).error.kind, "http");
    const blocked = (await rt.invoke("parseNovel", ["novel/blocked"])).error;
    assert.equal(blocked.kind, "challenge");
    // The host opens its challenge window at the URL that showed the check, not at the plugin's `site`.
    assert.match(blocked.url, /^https:\/\/novels\.example\/novel\/blocked/);
    // Cloudflare's refusal page ("Sorry, you have been blocked") is no check: kind blocked, and a plain 403 is http.
    assert.equal((await rt.invoke("parseNovel", ["novel/refused"])).error.kind, "blocked");
    assert.equal((await rt.invoke("parseNovel", ["novel/forbidden"])).error.kind, "http");
});

test("a 403/503 web page is a check at its own address; an API error stays http and names the address", async () => {
    // A plugin whose declared site is a placeholder and whose real base URL comes from a setting.
    const plugin = `const f = require("@libs/fetch"); exports.default = { id: "p", name: "P", site: "https://example.invalid", version: "1",
        popularNovels: async () => { await f.fetchText("https://books.example.org/popular"); return []; },
        searchNovels: async () => { await f.fetchText("https://books.example.org/api/search"); return []; },
        parseNovel: async () => ({}), parseChapter: async () => "" };`;
    const answers = {
        "https://books.example.org/popular": { status: 503, url: "https://books.example.org/popular", headers: { "content-type": "text/html; charset=utf-8" },
            body: "<!doctype html><html><head><title>Please wait</title></head><body><script>/* check */</script></body></html>" },
        "https://books.example.org/api/search": { status: 503, url: "https://books.example.org/api/search", headers: { "content-type": "application/json" },
            body: '{"error":"maintenance"}' },
    };
    const http = (json, cb) => setImmediate(() => cb(answers[JSON.parse(json).url]));
    let rt = createRuntime({ http });
    rt.load(plugin);
    const check = (await rt.invoke("popularNovels", [1, {}])).error;
    assert.equal(check.kind, "challenge");
    assert.equal(check.url, "https://books.example.org/popular");
    rt = createRuntime({ http });
    rt.load(plugin);
    const down = (await rt.invoke("searchNovels", ["x", 1])).error;
    assert.equal(down.kind, "http");
    assert.equal(down.url, "https://books.example.org/api/search");
});

// contracts/fixtures/novels/cloudflare: a check opens the browser, a block page is a refusal, anything else is http.
const cloudflare = JSON.parse(readFileSync(join(exampleDir, "../../cloudflare/check-cases.json"), "utf8"));
for (const c of cloudflare.cases) {
    test(`cloudflare check cases: ${c.name}`, async () => {
        const plugin = `const f = require("@libs/fetch"); exports.default = { id: "p", name: "P", site: "https://books.example.org", version: "1",
            popularNovels: async () => { await f.fetchText(${JSON.stringify(cloudflare.url)}); return []; },
            searchNovels: async () => [], parseNovel: async () => ({}), parseChapter: async () => "" };`;
        const http = (json, cb) => setImmediate(() => cb({ status: c.status, url: cloudflare.url, headers: c.headers, body: c.body }));
        const rt = createRuntime({ http });
        rt.load(plugin);
        const error = (await rt.invoke("popularNovels", [1, {}])).error;
        assert.equal(error.kind, { challenge: "challenge", blocked: "blocked", none: "http" }[c.expected]);
        assert.equal(error.url, cloudflare.url);
        if (c.expected === "blocked") assert.equal(error.message, "The site refused the request.");
    });
}

test("a plugin's own error after a block page is blocked; @libs/pluginError never calls a block page a check", async () => {
    const block = readFileSync(join(exampleDir, "responses/block-1020.html"), "utf8");
    const plugin = `const f = require("@libs/fetch"); const pe = require("@libs/pluginError");
        exports.default = { id: "p", name: "P", site: "https://books.example.org", version: "1",
        popularNovels: async () => { const r = await f.fetchApi("https://books.example.org/popular"); pe.checkResponse(r); return []; },
        searchNovels: async () => { const r = await f.fetchApi("https://books.example.org/popular"); return [{ name: String(pe.isChallengeHtml(await r.text())), path: "x" }]; },
        parseNovel: async () => ({}), parseChapter: async () => "" };`;
    const http = (json, cb) => setImmediate(() => cb({ status: 403, url: "https://books.example.org/popular",
        headers: { "content-type": "text/html", server: "cloudflare" }, body: block }));
    const rt = createRuntime({ http });
    rt.load(plugin);
    assert.deepEqual(await rt.invoke("popularNovels", [1, {}]),
        { error: { message: "The site refused the request.", kind: "blocked", url: "https://books.example.org/popular" } });
    assert.deepEqual(await rt.invoke("searchNovels", ["x", 1]), [{ name: "false", path: "x" }]);
});

test("a network failure gives kind http; no recording is reported", async () => {
    const misses = [];
    const rt = exampleRuntime(misses);
    rt.loadFile(join(exampleDir, "plugin.js"), "example-novels");
    const out = await rt.invoke("parseNovel", ["novel/unrecorded"]);
    assert.equal(out.error.kind, "http");
    assert.deepEqual(misses, ["GET https://novels.example/novel/unrecorded"]);
});

test("a thrown plugin error gives kind plugin; unknown methods fail cleanly", async () => {
    const rt = createRuntime();
    rt.load(`exports.default = { id: "p", name: "P", site: "https://novels.example", version: "1",
        popularNovels: async () => { throw new Error("boom"); }, searchNovels: async () => [], parseNovel: async () => ({}),
        parseChapter: () => { throw new TypeError("sync boom"); } };`);
    assert.deepEqual(await rt.invoke("popularNovels", [1, {}]), { error: { message: "boom", kind: "plugin" } });
    assert.deepEqual(await rt.invoke("parseChapter", ["x"]), { error: { message: "sync boom", kind: "plugin" } });
    assert.equal((await rt.invoke("parsePage", ["x", "2"])).error.kind, "plugin");
    assert.equal((await rt.invoke("nope", [])).error.kind, "plugin");
    assert.equal(rt.describe().hasPages, false);
});

test("customJS is never run", () => {
    const rt = createRuntime();
    rt.load(`exports.default = { id: "p", name: "P", site: "s", version: "1", customJS: "globalThis.ran = 1",
        popularNovels: async () => [], searchNovels: async () => [], parseNovel: async () => ({}), parseChapter: async () => "" };`);
    assert.equal(rt.eval("typeof ran"), "undefined");
});

// ---------------------------------------------------------------- web APIs and polyfills
function probe(rt, body) {
    const out = rt.load(`exports.default = { id: "probe", name: "Probe", site: "https://novels.example", version: "1",
        popularNovels: async () => [], searchNovels: async () => [], parseNovel: async () => ({}),
        parseChapter: async (arg) => { ${body} } };`);
    assert.deepEqual(out, { ok: true });
    return rt.invoke("parseChapter", ["x"]);
}

test("URL and URLSearchParams", async () => {
    const out = await probe(createRuntime(), `
        const u = new URL("../b/c d?x=1&y=a+b#frag", "https://User:pw@Novels.Example:443/a/z/q");
        u.searchParams.append("z", "é&");
        const rel = new URL("//cdn.example/img.png?w=1", "https://novels.example/p/");
        return {
            href: u.href, origin: u.origin, host: u.host, pathname: u.pathname, y: u.searchParams.get("y"),
            rel: rel.href, sameDir: new URL("next", "https://novels.example/novel/a").href,
            query: new URL("?page=2", "https://novels.example/list?x=1").href, root: new URL("/r", "https://novels.example/a/b").href,
            canParse: [URL.canParse("nope"), URL.canParse("/x", "https://a.example")],
            sorted: (() => { const p = new URLSearchParams("b=2&a=1&b=3"); p.sort(); return [p.toString(), p.getAll("b")]; })(),
        };`);
    assert.deepEqual(out, {
        href: "https://User:pw@novels.example/a/b/c%20d?x=1&y=a+b&z=%C3%A9%26#frag",
        origin: "https://novels.example", host: "novels.example", pathname: "/a/b/c%20d", y: "a b",
        rel: "https://cdn.example/img.png?w=1", sameDir: "https://novels.example/novel/next",
        query: "https://novels.example/list?page=2", root: "https://novels.example/r",
        canParse: [false, true], sorted: ["a=1&b=2&b=3", ["2", "3"]],
    });
});

test("Headers, FormData, AbortController, TextEncoder/Decoder, atob/btoa", async () => {
    const out = await probe(createRuntime(), `
        const h = new Headers({ "Content-Type": "text/html" }); h.append("X-A", "1"); h.append("x-a", "2");
        const fd = new FormData(); fd.append("a", "1"); fd.set("a", "2");
        const c = new AbortController(); let fired = 0; c.signal.addEventListener("abort", () => fired++); c.abort(); c.abort();
        const bytes = new TextEncoder().encode("héllo 夜輪 😀");
        return {
            ct: h.get("content-type"), xa: h.get("X-A"), has: h.has("nope"), fd: [...fd.entries()],
            aborted: c.signal.aborted, fired,
            bytes: Array.from(bytes.slice(0, 3)), back: new TextDecoder().decode(bytes),
            latin: new TextDecoder("windows-1252").decode(new Uint8Array([0xe9, 0x80])),
            badLabel: (() => { try { new TextDecoder("klingon"); } catch (e) { return e.name; } })(),
            b64: [btoa("Hello, 世".slice(0, 7)), atob("SGVsbG8="), atob(btoa("\\u00ff\\u0000a"))],
        };`);
    assert.deepEqual(out, {
        ct: "text/html", xa: "1, 2", has: false, fd: [["a", "2"]], aborted: true, fired: 1,
        bytes: [104, 195, 169], back: "héllo 夜輪 😀", latin: "é€", badLabel: "RangeError",
        b64: ["SGVsbG8sIA==", "Hello", "ÿ\u0000a"],
    });
});

test("timers, storage, polyfills, dayjs, aes", async () => {
    const rt = createRuntime();
    const out = await probe(rt, `
        const { storage } = require("@libs/storage");
        storage.set("k", { a: 1 }); storage.set("gone", 1, Date.now() - 1000);
        const order = [];
        await new Promise((resolve) => {
            const iv = setInterval(() => { order.push("iv"); if (order.length === 3) { clearInterval(iv); resolve(); } }, 5);
            const t = setTimeout(() => order.push("never"), 1); clearTimeout(t);
            setTimeout((a) => order.push("t" + a), 8, 1);
        });
        const dayjs = require("dayjs");
        const { gcm } = require("@libs/aes");
        const key = new Uint8Array(16), nonce = new Uint8Array(12), text = new TextEncoder().encode("secret");
        const sealed = gcm(key, nonce).encrypt(text);
        return {
            stored: storage.get("k"), expired: storage.get("gone") === undefined, keys: storage.getAllKeys(),
            order: order.slice(0, 3), day: dayjs("2026-03-04").format("YYYY/MM/DD"),
            aes: new TextDecoder().decode(gcm(key, nonce).decrypt(sealed)),
            poly: [[1, [2, [3]]].flat(Infinity), [1, 2, 3].at(-1), "a-b-c".replaceAll("-", "+"), Object.fromEntries([["a", 1]]), [1, 2, 3].findLast((x) => x < 3)],
            gt: globalThis === self && self === window, clone: structuredClone({ a: [1] }),
            status: require("@libs/novelStatus").NovelStatus.OnHiatus, abs: [require("@libs/isAbsoluteUrl").isUrlAbsolute("https://a.example/x"), require("@libs/isAbsoluteUrl").isUrlAbsolute("/x")],
            web: require("@libs/storage").localStorage.get(),
        };`);
    assert.deepEqual(out.stored, { a: 1 });
    assert.equal(out.expired, true);
    assert.deepEqual(out.keys, ["k"]);
    assert.equal(out.order.length, 3);
    assert.equal(out.order.filter((x) => x === "t1").length <= 1, true);
    assert.equal(out.day, "2026/03/04");
    assert.equal(out.aes, "secret");
    assert.deepEqual(out.poly, [[1, 2, 3], 3, "a+b+c", { a: 1 }, 2]);
    assert.equal(out.gt, true);
    assert.deepEqual(out.clone, { a: [1] });
    assert.equal(out.status, "On Hiatus");
    assert.deepEqual(out.abs, [true, false]);
    assert.deepEqual(out.web, {});
    assert.deepEqual([...rt.storage.keys()], ["k"], "expired key was deleted in the host");
});

test("cheerio and htmlparser2 are the pinned builds", async () => {
    const out = await probe(createRuntime(), `
        const { load } = require("cheerio");
        const $ = load("<p class='a'>Hi <b>there</b></p><p>Two &amp; three</p>");
        const events = [];
        const parser = new (require("htmlparser2").Parser)({ onopentag: (n) => events.push(n) });
        parser.write("<div><i>x</i></div>"); parser.end();
        return { text: $("p").map((_, p) => $(p).text()).get(), cls: $("p").first().attr("class"), events };`);
    assert.deepEqual(out, { text: ["Hi there", "Two & three"], cls: "a", events: ["div", "i"] });
});

test("fetch: POST bodies, redirects, headers and bodies as bytes", async () => {
    const seen = [];
    const rt = createRuntime({ http: (json, cb) => {
        const req = JSON.parse(json);
        seen.push(req);
        setImmediate(() => cb({ status: 200, url: req.url + "/final", headers: { "content-type": "application/json" }, body: JSON.stringify({ ok: true }) }));
    } });
    const out = await probe(rt, `
        const { fetchApi } = require("@libs/fetch");
        const r1 = await fetchApi("https://novels.example/a", { method: "post", headers: { "X-T": "1", skip: undefined }, body: JSON.stringify({ a: 1 }) });
        const r2 = await fetch("https://novels.example/b", { method: "POST", body: new Uint8Array([1, 2, 3]) });
        const f = new FormData(); f.append("k", "v");
        await fetch("https://novels.example/c", { method: "POST", body: f });
        return { json: await r1.json(), redirected: r1.redirected, url: r1.url, ok: r1.ok, ct: r1.headers.get("Content-Type") };`);
    assert.deepEqual(out, { json: { ok: true }, redirected: true, url: "https://novels.example/a/final", ok: true, ct: "application/json" });
    assert.equal(seen[0].method, "POST");
    assert.deepEqual(seen[0].headers, { "x-t": "1", accept: "*/*", "accept-language": "*", "sec-fetch-mode": "cors" });
    assert.deepEqual(seen[1].headers, {});
    assert.equal(seen[1].bodyBase64, "AQID");
    assert.match(seen[2].headers["content-type"], /^multipart\/form-data; boundary=/);
    assert.match(seen[2].body, /name="k"\r\n\r\nv\r\n/);
});

test("@libs/fetch adds LNReader's default headers; the plugin's own win and global fetch adds none", async () => {
    const seen = [];
    const rt = createRuntime({ http: (json, cb) => {
        seen.push(JSON.parse(json).headers);
        setImmediate(() => cb({ status: 200, url: "https://novels.example/x", headers: {}, body: "{}" }));
    } });
    await probe(rt, `
        const { fetchApi, fetchText, fetchFile } = require("@libs/fetch");
        await fetchApi("https://novels.example/1");
        await fetchApi("https://novels.example/2", { headers: { "Accept-Language": "de", "X-A": "1" } });
        await fetchApi("https://novels.example/3", { headers: new Headers({ Accept: "application/json" }) });
        await fetchText("https://novels.example/4");
        await fetchFile("https://novels.example/5");
        await fetch("https://novels.example/6");
        return 1;`);
    const defaults = { accept: "*/*", "accept-language": "*", "sec-fetch-mode": "cors" };
    assert.deepEqual(seen[0], defaults);
    assert.deepEqual(seen[1], { ...defaults, "accept-language": "de", "x-a": "1" });
    assert.deepEqual(seen[2], { ...defaults, accept: "application/json" });
    assert.deepEqual(seen[3], defaults);
    assert.deepEqual(seen[4], defaults);
    assert.deepEqual(seen[5], {});
});

test("resolveUrl, describe and logs", async () => {
    const rt = exampleRuntime();
    rt.loadFile(join(exampleDir, "plugin.js"), "example-novels");
    assert.equal(await rt.invoke("resolveUrl", ["novel/short-tale", true]), "https://novels.example/novel/short-tale");
    rt.load(`exports.default = { id: "p", name: "P", site: "https://novels.example/", version: "1", popularNovels: async () => [], searchNovels: async () => [],
        parseNovel: async () => ({}), parseChapter: async () => { console.log("hi", { a: 1 }); console.error("bad"); return ""; } };`);
    assert.equal(await rt.invoke("resolveUrl", ["x/y"]), "https://novels.example/x/y");
    await rt.invoke("parseChapter", ["x"]);
    assert.deepEqual(rt.logs, [["info", 'hi {"a":1}'], ["error", "bad"]]);
});

test("describe returns imageRequestInit only when the plugin declares one", () => {
    const rt = createRuntime();
    const base = `id: "p", name: "P", site: "https://novels.example/", version: "1", popularNovels: async () => [], searchNovels: async () => [],
        parseNovel: async () => ({}), parseChapter: async () => ""`;
    rt.load(`exports.default = { ${base}, imageRequestInit: { method: "GET", headers: { Referer: "https://novels.example/", "X-Token": "t" } } };`);
    assert.deepEqual(rt.describe().imageRequestInit, { method: "GET", headers: { Referer: "https://novels.example/", "X-Token": "t" } });
    rt.load(`exports.default = { ${base} };`);
    assert.equal("imageRequestInit" in rt.describe(), false);
});

// ---------------------------------------------------------------- book files
test("getBookFiles on a plugin without it is a plugin error; describe has no bookFiles", async () => {
    const expected = JSON.parse(readFileSync(join(exampleDir, "expected-bookfiles.json"), "utf8")).withoutBookFiles;
    const rt = exampleRuntime();
    rt.loadFile(join(exampleDir, expected.plugin), expected.id);
    assert.equal("bookFiles" in rt.describe(), false);
    assert.deepEqual(await rt.invoke(expected.method, expected.args), expected.expected);
    assert.deepEqual(expected.expected, { error: { message: "This source has no book files.", kind: "plugin" } });
});

test("getBookFiles validation edge cases", async () => {
    const rt = createRuntime();
    const load = (body, site = "https://novels.example/sub/") => assert.deepEqual(rt.load(`exports.default = { id: "b", name: "B", site: ${JSON.stringify(site)}, version: "1",
        popularNovels: async () => [], searchNovels: async () => [], parseNovel: async () => ({}), parseChapter: async () => "",
        getBookFiles: ${body} };`), { ok: true });
    load(`async () => ({ not: "a list" })`);
    assert.deepEqual(await rt.invoke("getBookFiles", ["x"]), []);
    load(`async () => null`);
    assert.deepEqual(await rt.invoke("getBookFiles", ["x"]), []);
    load(`async () => { throw new Error("no files today"); }`);
    assert.deepEqual(await rt.invoke("getBookFiles", ["x"]), { error: { message: "no files today", kind: "plugin" } });
    load(`(path) => [
        { url: "a b.epub", format: "epub", name: "C:\\\\books\\\\Tale\u0007.epub", size: 0 },
        { url: "/root.pdf", format: "PDF", name: ".." , headers: { "X-Ok": "1", "HOST": "x", "cookie": "y", "content-length": "1" } },
        { url: "https://", format: "epub" },
        { url: "http://files.example.org:8080/" + path + ".pdf", format: "pdf", size: 1.5e3, name: 7 },
        { url: "mailto:someone@example.org", format: "pdf" },
        { url: "https://files.example.org/x.epub", format: "epub", headers: { "Set-Cookie": "ok-but-odd", "X-Num": 1 } },
        { url: "https://files.example.org/y.azw3", format: " AZW3 " },
        { url: "https://files.example.org/z.bin", format: "zip", name: "z.bin" },
        { url: "https://files.example.org/w", format: null },
    ]`);
    assert.deepEqual(await rt.invoke("getBookFiles", ["tale"]), [
        { url: "https://novels.example/sub/a%20b.epub", format: "epub", name: "Tale.epub", size: 0 },
        { url: "https://novels.example/sub/root.pdf", format: "pdf", headers: { "x-ok": "1" } },
        { url: "http://files.example.org:8080/tale.pdf", format: "pdf", size: 1500 },
        { url: "https://files.example.org/x.epub", format: "epub", headers: { "set-cookie": "ok-but-odd" } },
        { url: "https://files.example.org/y.azw3", format: "azw3" },
        { url: "https://files.example.org/z.bin", name: "z.bin" },
        { url: "https://files.example.org/w" },
    ]);
    assert.equal(rt.describe().bookFiles, true);
});

// ---------------------------------------------------------------- resolveBookFile
{
    const expected = JSON.parse(readFileSync(join(exampleDir, "expected-resolve.json"), "utf8"));
    const recorded = JSON.parse(readFileSync(join(exampleDir, expected.http), "utf8"));
    const resolveRuntime = (misses) => {
        const rt = createRuntime({ http: replayer(recorded.recordings, exampleDir, misses) });
        assert.deepEqual(rt.loadFile(join(exampleDir, expected.plugin), expected.describe.id), { ok: true });
        return rt;
    };
    test(`${expected.plugin}: describe`, () => {
        assert.deepEqual(resolveRuntime([]).describe(), expected.describe);
    });
    for (const call of expected.calls) {
        test(`${expected.plugin}: ${call.name}`, async () => {
            const misses = [];
            const rt = resolveRuntime(misses);
            assert.deepEqual(await rt.invoke(call.method, call.args), call.expected);
            assert.deepEqual(misses, [], "every request has a recording");
        });
    }
    for (const seq of expected.sequences) {
        test(`${expected.plugin}: ${seq.name}`, async () => {
            const misses = [];
            const rt = resolveRuntime(misses);
            for (const step of seq.steps) assert.deepEqual(await rt.invoke(step.method, step.args), step.expected);
            assert.deepEqual(misses, [], "every request has a recording");
        });
    }
    test("resolveBookFile on a plugin without it is a plugin error; describe has no resolveBookFile", async () => {
        const w = expected.withoutResolve;
        const rt = exampleRuntime();
        rt.loadFile(join(exampleDir, w.plugin), w.id);
        assert.equal("resolveBookFile" in rt.describe(), false);
        assert.deepEqual(await rt.invoke(w.method, w.args), w.expected);
    });
}

test("resolveBookFile edge cases", async () => {
    const rt = createRuntime();
    const load = (body) => assert.deepEqual(rt.load(`exports.default = { id: "r", name: "R", site: "https://example.test", version: "1",
        popularNovels: async () => [], searchNovels: async () => [], parseNovel: async () => ({}), parseChapter: async () => "",
        resolveBookFile: ${body} };`), { ok: true });
    const failed = { error: { message: "The source could not resolve this file.", kind: "plugin" } };
    load(`async (c, p) => ({ url: "/x/" + p + "/" + c.url, format: c.format })`);
    assert.equal(rt.describe().resolveBookFile, true);
    assert.equal("bookFiles" in rt.describe(), false, "resolveBookFile alone does not offer book files");
    assert.deepEqual(await rt.invoke("resolveBookFile", [{ url: "a", format: "mobi" }, "n"]), { url: "https://example.test/x/n/a", format: "mobi" });
    assert.deepEqual(await rt.invoke("resolveBookFile", ["not an object", "n"]), { url: "https://example.test/x/n/undefined" }, "a non-object candidate arrives as {}");
    for (const bad of [`null`, `[]`, `"https://example.test/a.epub"`, `[{ url: "https://example.test/a.epub" }]`, `{ url: "ftp://example.test/a" }`, `{ format: "epub" }`, `{ url: "https://" }`]) {
        load(`async () => (${bad})`);
        assert.deepEqual(await rt.invoke("resolveBookFile", [{ url: "https://example.test/a" }, "n"]), failed, bad);
    }
    load(`async () => { throw new Error("token expired"); }`);
    assert.deepEqual(await rt.invoke("resolveBookFile", [{ url: "https://example.test/a" }, "n"]), { error: { message: "token expired", kind: "plugin" } });
});

// ---------------------------------------------------------------- waiting pages, fresh links, progress, cancel
{
    const expected = JSON.parse(readFileSync(join(exampleDir, "expected-waiting.json"), "utf8"));
    const recorded = JSON.parse(readFileSync(join(exampleDir, expected.http), "utf8"));
    // A replayer that also lists the plugin's own requests; timers run 100x faster (a 3 s wait takes 30 ms).
    const waitingRuntime = (options = {}) => {
        const misses = [], requests = [];
        const replay = replayer(recorded.recordings, exampleDir, misses);
        const http = (json, cb) => { requests.push(JSON.parse(json).url); replay(json, cb); };
        const rt = createRuntime({ http, timerScale: 0.01, ...options });
        assert.deepEqual(rt.loadFile(join(exampleDir, expected.plugin), expected.describe.id), { ok: true });
        return { rt, misses, requests };
    };
    test(`${expected.plugin}: describe`, () => {
        assert.deepEqual(waitingRuntime().rt.describe(), expected.describe);
    });
    for (const call of expected.calls) {
        test(`${expected.plugin}: ${call.name}`, async () => {
            const { rt, misses, requests } = waitingRuntime();
            assert.deepEqual(await rt.invoke(call.method, call.args), call.expected);
            assert.deepEqual(rt.events, call.events);
            assert.deepEqual(requests, call.requests);
            assert.deepEqual(misses, [], "every request has a recording");
            assert.equal(rt.timers.size, 0, "no timer is left");
        });
        test(`${expected.plugin}: ${call.name} (a host without the progress hook)`, async () => {
            const { rt } = waitingRuntime({ progress: false });
            assert.deepEqual(await rt.invoke(call.method, call.args), call.expected);
            assert.deepEqual(rt.events, []);
        });
    }
    for (const seq of expected.sequences) {
        test(`${expected.plugin}: ${seq.name}`, async () => {
            const { rt, misses } = waitingRuntime();
            for (const step of seq.steps) assert.deepEqual(await rt.invoke(step.method, step.args), step.expected);
            assert.deepEqual(misses, []);
        });
    }
    test(`${expected.plugin}: ${expected.cancel.name}`, async () => {
        const { rt, requests } = waitingRuntime();
        let settled = false;
        rt.invoke("resolveBookFile", expected.cancel.args).then(() => { settled = true; });
        while (rt.events.length < expected.cancel.afterEvents) await new Promise((r) => setTimeout(r, 2));
        rt.cancel();
        assert.equal(rt.timers.size, 0, "the pending timers are cleared");
        // Time passes: nothing is reported, nothing is requested, the call never answers.
        await new Promise((r) => setTimeout(r, 120));
        assert.deepEqual(rt.events, expected.cancel.events);
        assert.deepEqual(requests, expected.cancel.requests);
        assert.equal(settled, false);
        // A plugin that kept a reference cannot report after the cancel.
        rt.eval(`require("@libs/progress").reportProgress({ phase: "waiting", remainingSeconds: 1 })`);
        assert.equal(rt.events.length, expected.cancel.events.length);
        // The runtime is usable again: a later call is not affected by the cancelled one.
        assert.deepEqual(await rt.invoke("resolveBookFile", expected.calls[0].args), expected.calls[0].expected);
    });
}

test("@libs/progress: sanitised, clamped, scoped to resolveBookFile", async () => {
    const rt = createRuntime({ timerScale: 0.01 });
    rt.load(String.raw`const { reportProgress } = require("@libs/progress");
        exports.default = { id: "p", name: "P", site: "https://example.test", version: "1",
        popularNovels: async () => { reportProgress({ phase: "waiting", remainingSeconds: 5 }); return []; },
        searchNovels: async () => [], parseNovel: async () => ({}), parseChapter: async () => "",
        resolveBookFile: async (c) => {
            reportProgress({ phase: "waiting", message: "  a\u0000b\n\tc  ", remainingSeconds: 99.6 });
            reportProgress({ phase: "WAITING", remainingSeconds: -4 });
            reportProgress({ phase: "resolving", message: "x".repeat(300), remainingSeconds: "7" });
            reportProgress({ phase: "downloading", remainingSeconds: NaN });
            reportProgress({ phase: "open-url", message: "javascript:alert(1)" });
            reportProgress({ message: "no phase" });
            reportProgress(null); reportProgress("waiting"); reportProgress([]);
            reportProgress({ phase: "checking", message: 42, remainingSeconds: null });
            setTimeout(() => reportProgress({ phase: "waiting", message: "late" }), 5);
            return c;
        } };`);
    // Outside resolveBookFile it does nothing.
    await rt.invoke("popularNovels", [1, {}]);
    assert.deepEqual(rt.events, []);
    assert.deepEqual(await rt.invoke("resolveBookFile", [{ url: "https://example.test/a" }, "n"]), { url: "https://example.test/a" });
    assert.deepEqual(rt.events, [
        { phase: "waiting", message: "a b c", remainingSeconds: 60 },
        { phase: "waiting", remainingSeconds: 0 },
        { phase: "resolving", message: "x".repeat(120), remainingSeconds: 7 },
        { phase: "downloading" },
        { phase: "checking" },
    ]);
    // After the call ended, a timer it left behind reports nothing.
    await new Promise((r) => setTimeout(r, 60));
    assert.equal(rt.events.length, 5);
});

test("@libs/progress can be required anywhere and a host without the hook ignores it", async () => {
    const rt = createRuntime({ progress: false });
    rt.load(`const p = require("@libs/progress"); if (typeof p.reportProgress !== "function") throw new Error("missing");
        exports.default = { id: "p", name: "P", site: "https://example.test", version: "1",
        popularNovels: async () => [], searchNovels: async () => [], parseNovel: async () => ({}), parseChapter: async () => "",
        resolveBookFile: async (c) => { p.reportProgress({ phase: "waiting", remainingSeconds: 3 }); return c; } };`);
    assert.deepEqual(await rt.invoke("resolveBookFile", [{ url: "https://example.test/a" }, "n"]), { url: "https://example.test/a" });
    assert.deepEqual(rt.events, []);
});

test("the replayer answers repeated requests in turn", async () => {
    const misses = [];
    const http = replayer([
        { method: "GET", url: "https://example.test/a", status: 200, bodyFile: "responses/resolve-landing-7.html" },
        { method: "GET", url: "https://example.test/a", status: 200, bodyFile: "responses/resolve-landing-8.html" },
    ], exampleDir, misses);
    const get = () => new Promise((ok) => http(JSON.stringify({ method: "GET", url: "https://example.test/a" }), ok));
    const bodies = [];
    for (let i = 0; i < 3; ++i) bodies.push(/ready|no longer/.exec(Buffer.from((await get()).bodyBase64, "base64").toString())[0]);
    assert.deepEqual(bodies, ["ready", "no longer", "no longer"]);
    assert.deepEqual(misses, []);
});

test("dist/SHA256SUMS matches the files", async () => {
    const { createHash } = await import("node:crypto");
    const { distDir } = await import("./harness.mjs");
    const sums = readFileSync(join(distDir, "SHA256SUMS"), "utf8").trim().split("\n");
    assert.equal(sums.length >= 4, true);
    for (const line of sums) {
        const [sum, name] = line.split(/\s+/);
        assert.equal(createHash("sha256").update(readFileSync(join(distDir, name))).digest("hex"), sum, name);
    }
});

test("plugin settings: storage.get falls back to the declared default; saved values win", async () => {
    const expected = JSON.parse(readFileSync(join(exampleDir, "expected-settings.json"), "utf8"));
    for (const c of expected.cases) {
        const rt = createRuntime();
        for (const [k, v] of Object.entries(c.storage)) rt.storage.set(k, v);
        assert.deepEqual(rt.loadFile(join(exampleDir, expected.plugin), expected.describe.id), { ok: true });
        assert.deepEqual(rt.describe(), expected.describe);
        assert.deepEqual(await rt.invoke(c.method, c.args), c.expected, c.name);
    }
});
