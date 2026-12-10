// Builds ../dist/vendor.js (IIFE exposing `__vendor`) and ../dist/vendor-licenses.txt.
import { build } from "esbuild";
import { readFileSync, writeFileSync, mkdirSync, existsSync } from "node:fs";
import { dirname, join, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const dist = resolve(here, "../dist");
mkdirSync(dist, { recursive: true });

const result = await build({
    entryPoints: [join(here, "entry.js")],
    absWorkingDir: here,
    bundle: true,
    format: "iife",
    globalName: "__vendorExports",
    platform: "browser",
    target: "es2019",
    minify: true,
    legalComments: "none",
    metafile: true,
    write: false,
    // The engines have no Node built-ins; the browser build of cheerio needs none.
    footer: { js: "var __vendor = __vendorExports.vendor;" },
    logLevel: "warning",
});
const out = result.outputFiles[0].text;
writeFileSync(join(dist, "vendor.js"), out);

// Licences of every package that ended up in the bundle.
const seen = new Map();
for (const file of Object.keys(result.metafile.inputs)) {
    const parts = file.split("node_modules/");
    if (parts.length < 2) continue;
    const segs = parts[parts.length - 1].split("/");
    const name = segs[0].startsWith("@") ? segs[0] + "/" + segs[1] : segs[0];
    const root = join(here, parts.slice(0, -1).join("node_modules/") + "node_modules", name);
    seen.set(name, root);
}
let text = "Libraries bundled into dist/vendor.js for LNReader plugins\n(built by shared/novel-runtime/vendor/build.mjs from node_modules).\n";
for (const name of [...seen.keys()].sort()) {
    const root = seen.get(name);
    const pkg = JSON.parse(readFileSync(join(root, "package.json"), "utf8"));
    const candidates = ["LICENSE", "LICENSE.md", "LICENSE.txt", "license", "License.md", "LICENCE"];
    const found = candidates.map((c) => join(root, c)).find((p) => existsSync(p));
    const licence = typeof pkg.license === "string" ? pkg.license : JSON.stringify(pkg.license);
    let body;
    if (found) body = readFileSync(found, "utf8").trim();
    else if (licence === "ISC") {
        // Some packages (boolbase) declare ISC without shipping the text.
        const author = typeof pkg.author === "string" ? pkg.author : (pkg.author && pkg.author.name) || "the authors";
        body = "ISC licence text for " + name + " (the package ships no licence file; author: " + author + ").\n\n" +
            "Permission to use, copy, modify, and/or distribute this software for any purpose with or without fee is hereby granted, " +
            "provided that the above copyright notice and this permission notice appear in all copies.\n\n" +
            "THE SOFTWARE IS PROVIDED \"AS IS\" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED " +
            "WARRANTIES OF MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT, INDIRECT, OR " +
            "CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, " +
            "NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.";
    } else throw new Error("No licence file for " + name);
    text += "\n" + "=".repeat(72) + "\n" + name + " " + pkg.version + " (" + licence + ")\n" + "=".repeat(72) + "\n\n";
    text += body + "\n";
}
writeFileSync(join(dist, "vendor-licenses.txt"), text);
console.log("vendor.js " + out.length + " bytes; packages: " + [...seen.keys()].sort().join(", "));
