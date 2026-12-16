import adapter from '@sveltejs/adapter-static';
import { sveltekit } from '@sveltejs/kit/vite';
import { svelteTesting } from '@testing-library/svelte/vite';
import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vitest/config';

// Tauri expects a fixed port and must not have Vite clear its Rust logs.
const host = process.env.TAURI_DEV_HOST;

export default defineConfig({
  plugins: [
    sveltekit({
      // A client-only SPA inside Tauri: every route falls back to index.html (plan §2.11).
      adapter: adapter({ fallback: 'index.html' }),
    }),
  ],
  // `$lib` as before SvelteKit 3 (mirrored in tsconfig `paths`).
  resolve: { alias: { $lib: fileURLToPath(new URL('./src/lib', import.meta.url)) } },
  // Set by tools/nightly/build.sh ("2026-12-09 · abc1234"); empty in the regular app.
  define: { __YORIN_NIGHTLY__: JSON.stringify(process.env.YORIN_NIGHTLY_LABEL ?? '') },
  clearScreen: false,
  server: {
    port: 5174,
    strictPort: true,
    // The browser build inlines the shared novel reader (`../../shared/novel-reader/dist`).
    fs: { allow: ['.', '../../shared/novel-reader', '../../contracts'] },
    host: host || false,
    hmr: host ? { protocol: 'ws', host, port: 5175 } : undefined,
    watch: { ignored: ['**/src-tauri/**', '**/crates/**', '**/target/**'] },
  },
  envPrefix: ['VITE_', 'TAURI_ENV_'],
  build: {
    target: process.env.TAURI_ENV_PLATFORM === 'windows' ? 'chrome111' : 'safari16',
    minify: !process.env.TAURI_ENV_DEBUG,
    sourcemap: !!process.env.TAURI_ENV_DEBUG,
  },
  test: {
    projects: [
      {
        extends: true,
        plugins: [svelteTesting()],
        test: {
          name: 'unit',
          environment: 'jsdom',
          include: ['src/**/*.test.ts'],
        },
      },
    ],
  },
});
