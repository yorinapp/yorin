// Reference native book-file downloader (docs/NOVELS_PLAN.md, "Book files" > "Download" and "Resolving a file at
// download time"): what every app's downloader must decide for one entry. It follows redirects by hand (at most 5,
// http(s) only), refuses private addresses on every hop before requesting them, drops `authorization` on a hop to
// another origin, caps the size, then detects the format from the bytes (detect.mjs). The address guard here checks
// literal addresses and `localhost` only; the apps also check each resolved/connected address.
// Pinned by contracts/fixtures/novels/bookfiles/download-cases.json (download.test.mjs).
import { isIP } from "node:net";
import { detectBookFormat } from "./detect.mjs";

export const MAX_REDIRECTS = 5;
export const MAX_BYTES = 524288000;

/** The runtime's browser-check test for a non-2xx answer (src/runtime.js, looksLikeChallenge). */
export function looksLikeChallenge(status, headers, text) {
    if (status !== 403 && status !== 429 && status !== 503) return false;
    if (headers["cf-mitigated"]) return true;
    const server = String(headers.server || "").toLowerCase();
    const head = String(text || "").slice(0, 4000).toLowerCase();
    return /just a moment|cf-chl|challenge-platform|attention required|captcha|ddos-guard|enable javascript and cookies/.test(head) ||
        (server.includes("cloudflare") && status !== 429);
}

function ipv4Blocked(a, b) {
    return a === 127 || a === 10 || (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168) ||
        (a === 169 && b === 254) || (a === 100 && b >= 64 && b <= 127) || a >= 224 || a === 0;
}

/** Expands an IPv6 literal to eight 16-bit groups. */
function ipv6Groups(text) {
    let s = text;
    const v4 = /(\d+)\.(\d+)\.(\d+)\.(\d+)$/.exec(s);
    if (v4) {
        const [a, b, c, d] = v4.slice(1).map(Number);
        s = s.slice(0, v4.index) + ((a << 8) | b).toString(16) + ":" + ((c << 8) | d).toString(16);
    }
    const [left, right] = s.split("::");
    const l = left ? left.split(":") : [], r = right !== undefined && right ? right.split(":") : [];
    const fill = s.includes("::") ? new Array(8 - l.length - r.length).fill("0") : [];
    return [...l, ...fill, ...r].map((g) => parseInt(g, 16));
}

/** localhost, or a literal loopback / private / link-local / unspecified / shared (100.64/10) / multicast address. */
export function isPrivateHost(hostname) {
    const host = hostname.replace(/^\[|\]$/g, "").toLowerCase();
    if (host === "localhost" || host.endsWith(".localhost")) return true;
    if (isIP(host) === 4) {
        const [a, b] = host.split(".").map(Number);
        return ipv4Blocked(a, b);
    }
    if (isIP(host) === 6) {
        const g = ipv6Groups(host);
        // IPv4-mapped ::ffff:a.b.c.d is checked as IPv4.
        if (g.slice(0, 5).every((x) => x === 0) && g[5] === 0xffff) return ipv4Blocked(g[6] >> 8, g[6] & 0xff);
        if (g.every((x) => x === 0)) return true; // ::
        if (g.slice(0, 7).every((x) => x === 0) && g[7] === 1) return true; // ::1
        return (g[0] & 0xfe00) === 0xfc00 || (g[0] & 0xffc0) === 0xfe80 || (g[0] & 0xff00) === 0xff00;
    }
    return false;
}

/**
 * Downloads `start` with the entry's `headers` through `fetchOne(url, headers) -> Promise<{status, headers, body}>`
 * (lower-case response header names, body a Buffer). Returns `{result, final?}`: `result` is the detected format or
 * `reject:<reason>`; `final` ({host, status}) is set when the last answer was read.
 */
export async function downloadBookFile(start, { headers = {}, fetchOne }) {
    const entryHeaders = Object.fromEntries(Object.entries(headers).map(([k, v]) => [k.toLowerCase(), v]));
    const startOrigin = new URL(start).origin;
    let url = start;
    for (let redirects = 0; ; ) {
        const u = new URL(url);
        if (u.protocol !== "http:" && u.protocol !== "https:") return { result: "reject:bad-scheme" };
        if (isPrivateHost(u.hostname)) return { result: "reject:private-address" };
        const sent = { ...entryHeaders };
        if (u.origin !== startOrigin) delete sent.authorization;
        const res = await fetchOne(u.href, sent);
        const final = { host: u.hostname, status: res.status };
        if (res.status >= 300 && res.status < 400 && res.headers.location) {
            if (++redirects > MAX_REDIRECTS) return { result: "reject:too-many-redirects" };
            url = new URL(res.headers.location, u.href).href;
            continue;
        }
        if (res.status < 200 || res.status >= 300) {
            const text = res.body.subarray(0, 4000).toString("utf8");
            return { result: looksLikeChallenge(res.status, res.headers, text) ? "reject:challenge" : "reject:http", final };
        }
        if (Number(res.headers["content-length"]) > MAX_BYTES) return { result: "reject:too-large", final };
        if (res.body.length > MAX_BYTES) return { result: "reject:too-large", final };
        return { result: detectBookFormat(res.body), final };
    }
}
