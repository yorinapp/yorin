// The design system is the desktop app's, used unchanged. It is copied in before dev, build and check (never edited,
// never committed): built from its own folder it would need the desktop's node_modules and Svelte config.
import { cpSync, mkdirSync, rmSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const desktop = fileURLToPath(new URL('../../desktop/', import.meta.url));
const app = fileURLToPath(new URL('../', import.meta.url));

rmSync(app + 'src/design', { recursive: true, force: true });
cpSync(desktop + 'src/lib/ds', app + 'src/design/lib/ds', {
  recursive: true,
  // These reach into the desktop shell (keyboard scopes, toasts) and aren't used here.
  filter: (path) => !path.endsWith('.test.ts') && !/(Kbd|ContextMenuHost|Sheet|Toasts|TooltipHost)\.svelte$/.test(path),
});
cpSync(desktop + 'src/app.css', app + 'src/design/app.css');

mkdirSync(app + 'static/fonts', { recursive: true });
for (const file of [
  'favicon.svg',
  'fonts/Outfit-Variable.ttf',
  'fonts/ZenKakuGothicNew-Regular.ttf',
  'fonts/ZenKakuGothicNew-Medium.ttf',
]) {
  cpSync(desktop + 'static/' + file, app + 'static/' + file);
}
cpSync(desktop + 'static/fonts/licenses', app + 'static/fonts/licenses', { recursive: true });
