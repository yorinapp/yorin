import adapter from '@sveltejs/adapter-static';
import { sveltekit } from '@sveltejs/kit/vite';
import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vite';

const here = (path: string) => fileURLToPath(new URL(path, import.meta.url));

export default defineConfig({
  plugins: [sveltekit({ adapter: adapter({ fallback: 'index.html' }) })],
  resolve: {
    alias: {
      $lib: here('./src/lib'),
      // The desktop design system (`scripts/assets.mjs`).
      $ds: here('./src/design/lib/ds'),
    },
  },
  build: { chunkSizeWarningLimit: 700 },
  server: {
    port: 5181,
    // `pnpm dev` against a running server.
    proxy: {
      '/api': { target: 'http://localhost:5180', changeOrigin: true },
      '/proxy': { target: 'http://localhost:5180', changeOrigin: true },
    },
  },
});
