// Writes the update feeds for a built nightly into build-out/nightly/<tag>/ (docs/RELEASING-NIGHTLY.md):
//   latest.json                       Tauri updater manifest, same shape as apps/desktop/scripts/release.mjs `latest-json`,
//                                     URLs under https://github.com/yorinapp/yorin-nightly/releases/download/<tag>/
//   sidestore/yorin-nightly-app.json  the Yorin Nightly app entry (a fragment), same shape as an app in
//                                     apps/ios/scripts/make_sidestore_source.py; publish.sh merges it into yorinapp/yorin-ios
//                                     sidestore/yorin.json, next to Yorin
//   sidestore/yorin-nightly-icon.png  the icon, committed to yorin-nightly's sidestore/ by publish.sh
//   notes.md                          a template, only when there is none yet (edit it, then run this again)
// Usage: node tools/nightly/feeds.mjs [--dir build-out/nightly/<tag>]   (default: the newest build)
// Signatures are read from the .sig files next to the .app.tar.gz / -setup.exe / .AppImage the Tauri build made.
import { copyFileSync, existsSync, mkdirSync, readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '../..');
const REPO = 'yorinapp/yorin-nightly';
const DESCRIPTION = 'Your nights, in one ring. Beta builds of Yorin for testers; installs next to the regular app.';

const args = process.argv.slice(2);
let dir = '';
for (let i = 0; i < args.length; i++) {
  if (args[i] === '--dir') dir = resolve(args[++i] ?? '');
  else fail(`unknown argument ${args[i]}`);
}
function fail(msg) {
  console.error(`feeds.mjs: ${msg}`);
  process.exit(1);
}
if (!dir) {
  const base = join(root, 'build-out/nightly');
  const tags = existsSync(base) ? readdirSync(base).filter((n) => n.startsWith('nightly-')).sort() : [];
  if (!tags.length) fail(`no build in ${base}; run tools/nightly/build.sh`);
  dir = join(base, tags[tags.length - 1]);
}
if (!existsSync(join(dir, 'version.env'))) fail(`${dir}/version.env missing`);
const v = Object.fromEntries(
  readFileSync(join(dir, 'version.env'), 'utf8')
    .split('\n')
    .filter((l) => l.includes('='))
    .map((l) => [l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1)]),
);
for (const k of ['NIGHTLY_VERSION', 'NIGHTLY_NEXT', 'NIGHTLY_VERSION_CODE', 'NIGHTLY_TAG']) if (!v[k]) fail(`${k} missing in version.env`);
const files = readdirSync(dir);
const base = `https://github.com/${REPO}/releases/download/${v.NIGHTLY_TAG}/`;

// Notes: a template the maintainer edits (plain words, no private paths, no Friends).
const notesFile = join(dir, 'notes.md');
if (!existsSync(notesFile)) {
  writeFileSync(
    notesFile,
    `Yorin Nightly ${v.NIGHTLY_VERSION}${v.NIGHTLY_COMMIT ? ` (${v.NIGHTLY_COMMIT})` : ''}. A beta build for testers; it installs next to the regular Yorin.

## What's new

- TODO: what changed since the last nightly, in plain words.

## Install

- **iPhone:** open the Yorin source in SideStore (the same one as the regular app) and install Yorin Nightly from it.
- **Android and Android TV:** install YorinNightly-${v.NIGHTLY_VERSION}-universal.apk (or the arm64 or armeabi-v7a one).
- **macOS, Windows, Linux:** the .dmg, .exe, .AppImage or .deb. The macOS build isn't notarised: right-click > Open the first time. Windows shows a SmartScreen warning.

Installed nightlies update themselves from here.
`,
  );
  console.log(`wrote ${notesFile} (edit it, then run this again)`);
}
const notes = readFileSync(notesFile, 'utf8');

// Desktop updater manifest. Tauri looks for {os}-{arch}-{bundle} first, then {os}-{arch}.
const PLATFORMS = [
  [/_macos_arm64\.app\.tar\.gz$/, ['darwin-aarch64', 'darwin-aarch64-app']],
  [/_macos_x64\.app\.tar\.gz$/, ['darwin-x86_64', 'darwin-x86_64-app']],
  [/_windows_x64-setup\.exe$/, ['windows-x86_64', 'windows-x86_64-nsis']],
  [/_windows_x64\.msi$/, ['windows-x86_64-msi']],
  [/_linux_x64\.AppImage$/, ['linux-x86_64', 'linux-x86_64-appimage']],
  [/_linux_x64\.deb$/, ['linux-x86_64-deb']],
];
const platforms = {};
for (const name of files.filter((f) => f.startsWith('YorinNightly_'))) {
  const rule = PLATFORMS.find(([re]) => re.test(name));
  if (!rule) continue;
  if (!files.includes(`${name}.sig`)) fail(`${name} has no ${name}.sig (was the updater key set for the build?)`);
  const signature = readFileSync(join(dir, `${name}.sig`), 'utf8').trim();
  for (const key of rule[1]) platforms[key] = { signature, url: base + encodeURIComponent(name) };
}
if (Object.keys(platforms).length) {
  const manifest = { version: v.NIGHTLY_VERSION, notes, pub_date: new Date().toISOString(), platforms };
  writeFileSync(join(dir, 'latest.json'), JSON.stringify(manifest, null, 2) + '\n');
  console.log(`latest.json: ${Object.keys(platforms).sort().join(', ')}`);
} else {
  console.log('no signed desktop bundles: latest.json not written');
}

// SideStore app entry.
const ipa = join(dir, 'YorinNightly.ipa');
if (existsSync(ipa)) {
  const iconName = 'yorin-nightly-icon.png';
  const icon = join(root, 'brand/nightly/app-icon-nightly-1024.png');
  mkdirSync(join(dir, 'sidestore'), { recursive: true });
  if (existsSync(icon)) copyFileSync(icon, join(dir, 'sidestore', iconName));
  const iconURL = `https://raw.githubusercontent.com/${REPO}/main/sidestore/${iconName}`;
  const app = {
    name: 'Yorin Nightly',
    bundleIdentifier: 'app.yorin.ios.nightly',
    developerName: 'Yorin',
    subtitle: DESCRIPTION,
    localizedDescription: DESCRIPTION,
    iconURL,
    tintColor: '#F5A94F',
    versions: [
      {
        // SideStore checks these against the IPA's CFBundleShortVersionString, CFBundleVersion and file size.
        version: v.NIGHTLY_NEXT,
        buildVersion: v.NIGHTLY_VERSION_CODE,
        date: new Date().toISOString(),
        localizedDescription: notes,
        downloadURL: base + 'YorinNightly.ipa',
        size: statSync(ipa).size,
        minOSVersion: '17.0',
      },
    ],
  };
  writeFileSync(join(dir, 'sidestore/yorin-nightly-app.json'), JSON.stringify(app, null, 2) + '\n');
  console.log('sidestore/yorin-nightly-app.json (the app entry publish.sh merges into yorin-ios sidestore/yorin.json)');
} else {
  console.log('no YorinNightly.ipa: SideStore entry not written');
}
