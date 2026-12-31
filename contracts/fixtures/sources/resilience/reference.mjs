// Reference implementation of the source-resilience rules (README.md), checked against every case file here.
// Run: node contracts/fixtures/sources/resilience/reference.mjs
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import assert from "node:assert/strict";

const here = dirname(fileURLToPath(import.meta.url));
const load = (f) => JSON.parse(readFileSync(join(here, f), "utf8"));
const T = load("timings.json");

const CHECK_MARKS = ["just a moment", "cf-chl", "challenge-platform", "turnstile"];
const BLOCK_MARKS = ["sorry, you have been blocked", "you are unable to access", "cf-error-details", "error code: 1020", "access denied | "];
const CHALLENGE_STATUSES = [403, 429, 503];

const header = (headers, name) => {
  for (const [k, v] of Object.entries(headers)) if (k.toLowerCase() === name) return String(v).trim();
  return undefined;
};

export function retryAfterSeconds(value, nowMs) {
  let s = T.defaultRetryAfterSeconds;
  if (value !== undefined) {
    const v = value.trim();
    if (/^\d+$/.test(v)) s = Number(v);
    else if (/^[A-Za-z]{3}, \d{2} [A-Za-z]{3} \d{4} \d{2}:\d{2}:\d{2} GMT$/.test(v) && !Number.isNaN(Date.parse(v)))
      s = Math.ceil((Date.parse(v) - nowMs) / 1000);
  }
  return Math.min(T.maxRetryAfterSeconds, Math.max(T.minRetryAfterSeconds, s));
}

export function classify({ status, headers, body }, nowMs) {
  if (status >= 100 && status < 400) return { kind: "ok" };
  if (status >= 520 && status <= 527) return { kind: "httpError", status };
  const head = body.slice(0, T.bodySniffBytes).toLowerCase();
  const checkMark = CHECK_MARKS.some((m) => head.includes(m));
  const blockPage = !checkMark && BLOCK_MARKS.some((m) => head.includes(m));
  if (CHALLENGE_STATUSES.includes(status) && header(headers, "cf-mitigated")?.toLowerCase() === "challenge") return { kind: "challenge" };
  if (blockPage) return { kind: "blocked" };
  if (CHALLENGE_STATUSES.includes(status) && checkMark) return { kind: "challenge" };
  if ((status === 403 || status === 503) && header(headers, "server")?.toLowerCase().includes("cloudflare") &&
      header(headers, "content-type")?.toLowerCase().includes("text/html")) return { kind: "challenge" };
  const ra = header(headers, "retry-after");
  if (status === 429 || (status === 503 && ra !== undefined)) return { kind: "rateLimited", retryAfterSeconds: retryAfterSeconds(ra, nowMs) };
  return { kind: "httpError", status };
}

export function challengeSolved(cookies, url, before, now) {
  const host = new URL(url).hostname.toLowerCase();
  return cookies.some((c) => {
    if (c.name !== "cf_clearance" || !c.value || c.value === before) return false;
    if (c.expires !== undefined && c.expires <= now) return false;
    const d = c.domain.toLowerCase().replace(/^\./, "");
    return host === d || host.endsWith("." + d);
  });
}

export function newGate() {
  const hosts = new Map();
  const st = (h) => hosts.get(h) ?? (hosts.set(h, { phase: "idle", queue: [] }), hosts.get(h));
  const cool = (s, t) => {
    const ids = s.queue;
    Object.assign(s, { phase: "cooldown", until: t + T.dismissCooldownSeconds, queue: [] });
    return { action: "failQueued", ids, error: "challengeDismissed", cooldownUntil: s.until };
  };
  return (e) => {
    const s = st(e.host);
    if (s.phase === "cooldown" && e.t >= s.until) Object.assign(s, { phase: "idle", queue: [] });
    switch (e.op) {
      case "request":
        if (s.phase === "idle") return { action: "send" };
        if (s.phase === "cooldown") return { action: "fail", error: "challengeDismissed" };
        s.queue.push(e.id);
        return { action: "wait" };
      case "challenge":
        if (s.phase === "cooldown") return { action: "fail", error: "challengeDismissed" };
        s.queue.push(e.id);
        if (e.retried) return cool(s, e.t);
        if (s.phase === "idle") { Object.assign(s, { phase: "hidden", startedAt: e.t }); return { action: "startHidden" }; }
        return { action: "wait" };
      case "tick":
        if (s.phase === "hidden" && e.t - s.startedAt >= T.hiddenAttemptSeconds) { s.phase = "visible"; return { action: "showSheet" }; }
        return { action: "none" };
      case "cleared": {
        const ids = s.queue;
        Object.assign(s, { phase: "idle", queue: [] });
        return { action: "retry", ids };
      }
      case "dismissed":
      case "unsolved":
        return s.phase === "visible" ? cool(s, e.t) : { action: "none" };
    }
    throw new Error("unknown op " + e.op);
  };
}

export function newPause() {
  const until = new Map();
  const fail = (h, t) => ({ action: "fail", error: "rateLimited", pausedUntil: until.get(h),
    message: { key: "source.error.rateLimited", seconds: Math.ceil(until.get(h) - t) } });
  return (e) => {
    const u = until.get(e.host);
    if (e.op === "request") {
      if (u === undefined || e.t >= u) return { action: "send" };
      return e.kind === "download" ? { action: "waitUntil", until: u } : fail(e.host, e.t);
    }
    const c = classify({ status: e.status, headers: e.headers, body: "" }, 0);
    if (c.kind !== "rateLimited") return { action: "done" };
    until.set(e.host, Math.max(u ?? -Infinity, e.t + c.retryAfterSeconds));
    if (e.kind === "download" && e.attempt <= T.downloadRetriesAfterPause) return { action: "retryAt", at: until.get(e.host) };
    return fail(e.host, e.t);
  };
}

export function listState({ page, itemCount, hasSite }) {
  if (itemCount > 0) return { state: "results", actions: [] };
  if (page > 1) return { state: "endOfList", actions: [] };
  return hasSite ? { state: "emptyFirstPage", actions: ["retry", "openInWebView"], hint: "source.empty.checkInWebView" }
                 : { state: "empty", actions: ["retry"] };
}

let n = 0;
const C = load("classify-cases.json");
for (const c of C.cases) { assert.deepEqual(classify(c, Date.parse(C.now)), c.expected, c.name); n++; }
const S = load("solved-cases.json");
for (const c of S.cases) { assert.equal(challengeSolved(c.cookies, c.url, c.before, S.now), c.expected, c.name); n++; }
for (const c of load("gate-cases.json").cases) { const g = newGate(); for (const e of c.events) assert.deepEqual(g(e), e.expected, `${c.name} @${e.t}`); n++; }
for (const c of load("rate-limit-cases.json").cases) { const p = newPause(); for (const e of c.events) assert.deepEqual(p(e), e.expected, `${c.name} @${e.t}`); n++; }
for (const c of load("empty-cases.json").cases) { assert.deepEqual(listState(c), c.expected, c.name); n++; }
console.log(`resilience: ${n} cases pass`);
