// Builds ../ts-strip.js (an IIFE setting `__tsStrip`) and ../ts-strip-licenses.txt from the pinned sucrase.
// Run `npm ci --prefix contracts/source-shims/seanime/ts-strip` first, then
// `node contracts/source-shims/seanime/ts-strip/build.mjs`, then refresh shims.sha256 and every app copy.
//
// The output runs in the apps' bare engines (QuickJS, JavaScriptCore): no Node built-ins. sucrase's option
// validation and source maps are left out (two stub modules), which drops ts-interface-checker and the
// sourcemap packages from the bundle.
import { build } from "esbuild";
import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const out = resolve(here, "../ts-strip.js");

const stubs = {
  name: "stubs",
  setup(b) {
    b.onResolve({ filter: /^\.\/(Options|computeSourceMap)$/ }, (a) =>
      a.importer.endsWith(join("sucrase", "dist", "esm", "index.js")) ? { path: a.path, namespace: "stub" } : undefined,
    );
    b.onLoad({ filter: /.*/, namespace: "stub" }, (a) => ({
      contents:
        a.path === "./Options"
          ? "export function validateOptions() {}"
          : "export default function computeSourceMap() { throw new Error('ts-strip makes no source maps'); }",
    }));
  },
};

const result = await build({
  entryPoints: [join(here, "entry.js")],
  absWorkingDir: here,
  bundle: true,
  format: "iife",
  platform: "neutral",
  mainFields: ["module", "main"],
  target: "es2017",
  minify: true,
  legalComments: "none",
  metafile: true,
  write: false,
  plugins: [stubs],
  logLevel: "warning",
});

const packages = new Map();
for (const file of Object.keys(result.metafile.inputs)) {
  const parts = file.split("node_modules/");
  if (parts.length < 2) continue;
  const segs = parts[parts.length - 1].split("/");
  const name = segs[0].startsWith("@") ? segs[0] + "/" + segs[1] : segs[0];
  packages.set(name, join(here, parts.slice(0, -1).join("node_modules/") + "node_modules", name));
}
let licences = "Libraries bundled into contracts/source-shims/seanime/ts-strip.js\n(built by ts-strip/build.mjs from node_modules).\n";
let banner = "";
for (const name of [...packages.keys()].sort()) {
  const root = packages.get(name);
  const pkg = JSON.parse(readFileSync(join(root, "package.json"), "utf8"));
  if (pkg.license !== "MIT") throw new Error(`${name} is ${pkg.license}; only MIT is expected here`);
  const text = readFileSync(join(root, "LICENSE"), "utf8").trim();
  licences += "\n" + "=".repeat(72) + "\n" + name + " " + pkg.version + " (MIT)\n" + "=".repeat(72) + "\n\n" + text + "\n";
  banner += "//\n// " + name + " " + pkg.version + " (MIT):\n" + text.split("\n").map((l) => ("// " + l).trimEnd()).join("\n") + "\n";
}
const head =
  "// Yorin source shim helper: ts-strip.js, sucrase's TypeScript transform for Seanime TypeScript extensions.\n" +
  "// Built by contracts/source-shims/seanime/ts-strip/build.mjs (minified, unmodified library code); sets\n" +
  "// `__tsStrip.strip(code)`. Hosts load it before seanime-shim.js only for TypeScript extensions. Every app\n" +
  "// bundles this exact file and checks its SHA-256 (shims.sha256). Licences of the bundled code:\n" +
  banner;
const js = head + result.outputFiles[0].text;
writeFileSync(out, js);
writeFileSync(resolve(here, "../ts-strip-licenses.txt"), licences);
console.log("ts-strip.js " + js.length + " bytes; packages: " + [...packages.keys()].sort().join(", "));
