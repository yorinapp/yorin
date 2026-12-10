import test from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { exampleDir } from "./harness.mjs";
import { detectBookFormat, BOOK_FORMATS } from "./detect.mjs";
import { downloadBookFile, isPrivateHost } from "./download.mjs";

const bookfilesDir = resolve(exampleDir, "../../bookfiles");
const read = (name) => readFileSync(join(bookfilesDir, name));

// ---------------------------------------------------------------- detection (signature-cases.json)
const signatures = JSON.parse(read("signature-cases.json"));
for (const c of signatures.cases) {
    test(`detect ${c.file} (hint ${c.hint}) -> ${c.expected}`, () => {
        const bytes = read(c.file);
        assert.equal(createHash("sha256").update(bytes).digest("hex"), c.sha256, "the committed file matches its sha256");
        assert.ok(c.hint === null || BOOK_FORMATS.includes(c.hint), "a hint is a known format or null");
        assert.equal(detectBookFormat(bytes), c.expected);
    });
}

test("every detected format and every reject kind has a case", () => {
    const seen = new Set(signatures.cases.map((c) => c.expected));
    for (const f of ["epub", "pdf", "mobi", "azw", "djvu", "rtf", "cbr", "fb2.zip", "docx", "cbz", "fb2", "txt",
                     "reject:html", "reject:archive", "reject:unknown"]) assert.ok(seen.has(f), f);
});

test("detection edge cases", () => {
    const b = (s) => Buffer.from(s, "latin1");
    assert.equal(detectBookFormat(b("\n\t <HTML lang=en>")), "reject:html");
    assert.equal(detectBookFormat(b("<head><title>x</title></head>")), "reject:html");
    assert.equal(detectBookFormat(b("<!doctype htmlx")), "reject:html", "a prefix test, as specified");
    assert.equal(detectBookFormat(b("<p>just a fragment</p>")), "txt", "other markup is text");
    assert.equal(detectBookFormat(b(" ".repeat(1019) + "%PDF-1.7")), "pdf");
    assert.equal(detectBookFormat(b("x".repeat(1020) + "%PDF-1.7")), "txt", "%PDF- must end inside the first 1024 bytes");
    assert.equal(detectBookFormat(b("TPZ0abc")), "azw");
    assert.equal(detectBookFormat(b("Rar!\x1a\x07\x00rest")), "cbr", "RAR 4 too");
    assert.equal(detectBookFormat(b("PK\x03\x04 truncated")), "reject:archive", "an unreadable ZIP");
    assert.equal(detectBookFormat(Buffer.concat([Buffer.alloc(60, 0x41), b("BOOKMOBI")])), "mobi");
    assert.equal(detectBookFormat(b("a\x00b")), "reject:unknown");
});

// ---------------------------------------------------------------- native downloader (download-cases.json)
const downloads = JSON.parse(read("download-cases.json"));
for (const c of downloads.cases) {
    test(`download: ${c.name}`, async () => {
        const requests = [];
        const fetchOne = async (url, headers) => {
            requests.push({ url, headers });
            const r = c.responses.find((x) => x.url === url);
            assert.ok(r, "no response for " + url);
            const body = r.bodyFile ? read(r.bodyFile) : Buffer.from(r.body || "", "utf8");
            return { status: r.status, headers: r.headers, body };
        };
        const out = await downloadBookFile(c.start, { headers: c.headers || {}, fetchOne });
        assert.equal(out.result, c.expected);
        assert.deepEqual(requests.map((r) => r.url), c.requests.map((r) => r.url));
        c.requests.forEach((want, i) => {
            for (const [k, v] of Object.entries(want.headers || {})) assert.equal(requests[i].headers[k], v === null ? undefined : v, `${want.url} ${k}`);
        });
        if (c.final) assert.deepEqual(out.final, c.final);
    });
}

test("private address guard", () => {
    for (const h of ["localhost", "127.0.0.1", "127.9.9.9", "10.0.0.1", "172.16.0.1", "172.31.255.255", "192.168.1.2", "169.254.1.1",
                     "0.0.0.0", "100.64.0.1", "224.0.0.1", "[::1]", "[::]", "[fd00::1]", "[fe80::1]", "[ff02::1]", "[::ffff:7f00:1]", "[::ffff:192.168.1.2]"]) {
        assert.equal(isPrivateHost(h), true, h);
    }
    for (const h of ["example.test", "172.32.0.1", "100.128.0.1", "8.8.8.8", "[2001:db8::1]", "[::ffff:808:808]"]) assert.equal(isPrivateHost(h), false, h);
});
