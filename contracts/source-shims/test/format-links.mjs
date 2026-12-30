// Reference check of contracts/fixtures/sources/format-links.json: the rules in that file, written once in JS,
// with the desktop's detectLink (apps/desktop/src/lib/sources/detect.ts) as the fallback. Keeps the cases
// consistent with their own rules; each app implements detectFormat in its own language and reads the same cases.
//
//   node contracts/source-shims/test/format-links.mjs
import { readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { isDeepStrictEqual } from "node:util";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "../../..");
const { detectLink, apkFamily } = await import(join(root, "apps/desktop/src/lib/sources/detect.ts"));
const spec = JSON.parse(readFileSync(join(root, "contracts/fixtures/sources/format-links.json"), "utf8"));

const FORMAT_SCHEMES = ["aidoku", "paperback", "mana", "suwatte", "hayase", "shosetsu", "lnreader", "aniyomi"];
const UNWRAP_SCHEMES = ["tachiyomi", "mihon", "yorin"];
const KIND_FORMAT = {
  aidokuList: "aidoku", novelRepo: "lnreader", nuvioRepo: "nuvio", stremioAddon: "stremio", skystreamRepo: "cloudstream",
  mangaRepo: "yorin-js", mediaRepo: "yorin-js", jellyfinServer: "server", opdsServer: "server", suwayomiServer: "server",
};

function urlParam(url) {
  const q = url.indexOf("?");
  if (q < 0) return null;
  for (const part of url.slice(q + 1).split("&")) {
    const [k, ...v] = part.split("=");
    if (k === "url") return decodeURIComponent(v.join("="));
  }
  return null;
}

function byBody(body) {
  let v;
  try {
    v = JSON.parse(body);
  } catch {
    return null;
  }
  if (Array.isArray(v)) {
    if (v.length && v.every((e) => e && typeof e === "object" && "type" in e && "code" in e)) return "hayase";
    const mihonStyle = v.filter((e) => e && typeof e === "object" && "pkg" in e && "apk" in e);
    if (mihonStyle.length) {
      if (mihonStyle.some((e) => "jar" in e || /^IReader:/.test(e.name || ""))) return "ireader";
      if (mihonStyle.some((e) => /^Tsundoku:/.test(e.name || "") || (e.sources || []).some((s) => s && s.isNovelSource === true))) return "tsundoku";
    }
    return null;
  }
  if (!v || typeof v !== "object") return null;
  if ("sourceName" in v && ("scriptUrl" in v || "searchBaseUrl" in v)) return "sora";
  if (Array.isArray(v.extensions) && "manifestVersion" in v) return "hayase";
  if ("builtWith" in v && Array.isArray(v.sources)) return "paperback";
  if (Array.isArray(v.sources) && "repositoryName" in v) return "mana";
  if ("manifestURI" in v && /-provider$/.test(String(v.type || ""))) return "seanime";
  if (Array.isArray(v.runners)) return "suwatte";
  if (Array.isArray(v.sources) && ("listName" in v || "catalogVersion" in v)) return "suwatte";
  if (Array.isArray(v.scripts) && Array.isArray(v.libraries)) return "shosetsu";
  return null;
}

function detectFormat(url, fetched) {
  const scheme = /^([a-zA-Z][a-zA-Z0-9+.-]*):/.exec(url)?.[1].toLowerCase();
  if (scheme && FORMAT_SCHEMES.includes(scheme)) return { format: scheme, repoUrl: urlParam(url) };
  let link = url;
  if (scheme && UNWRAP_SCHEMES.includes(scheme)) link = urlParam(url) ?? url;
  else {
    const path = link.split(/[?#]/)[0];
    if (/\.jar$/i.test(path)) return { format: "kotatsu", repoUrl: link };
    if (/\.eapk$/i.test(path)) return { format: "echo", repoUrl: link };
    if (/\/versioning\.json$/i.test(path)) return { format: "paperback", repoUrl: path.replace(/\/versioning\.json$/i, "") };
    if (fetched) {
      const f = byBody(fetched);
      if (f) return { format: f, repoUrl: link };
    }
  }
  const kind = detectLink(link, fetched ?? null);
  const format = kind === "unsupported" ? apkFamily(link, fetched ?? null) : KIND_FORMAT[kind] ?? null;
  return { format, repoUrl: format ? link : null, via: "detectLink" };
}

const failures = [];
for (const c of spec.cases) {
  const got = detectFormat(c.url, c.fetched);
  if (!isDeepStrictEqual(got, c.expect)) failures.push(`${c.name}\n  expected ${JSON.stringify(c.expect)}\n  actual   ${JSON.stringify(got)}`);
  if (c.expect.format && !(c.expect.format in spec.formats) && c.expect.format !== "server") failures.push(`${c.name}: no format ${c.expect.format}`);
}
for (const [id, f] of Object.entries(spec.formats)) {
  for (const p of spec.platforms) if (!["works", "server", "missing", "never"].includes(f.status[p])) failures.push(`${id}: bad status for ${p}`);
}
if (failures.length) {
  console.error(failures.join("\n"));
  process.exit(1);
}
console.log(`${spec.cases.length} format-link cases passed`);
