// Builds dist/: copies src/{prelude,runtime}.js, runs vendor/build.mjs (vendor.js and
// vendor-licenses.txt) and writes dist/SHA256SUMS. Run `npm ci --prefix vendor` first.
import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const dist = join(root, "dist");
mkdirSync(dist, { recursive: true });

execFileSync(process.execPath, [join(root, "vendor/build.mjs")], { stdio: "inherit" });
for (const f of ["prelude.js", "runtime.js"]) copyFileSync(join(root, "src", f), join(dist, f));

const names = ["prelude.js", "runtime.js", "vendor.js", "vendor-licenses.txt"];
const sums = names.map((n) => createHash("sha256").update(readFileSync(join(dist, n))).digest("hex") + "  " + n);
writeFileSync(join(dist, "SHA256SUMS"), sums.join("\n") + "\n");
console.log(sums.join("\n"));
