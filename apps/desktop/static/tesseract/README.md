# Vendored Tesseract.js

Offline text recognition for manga and comic pages in Japanese, Chinese and Korean
(`src/lib/translation/manga/ocr.ts`). Files copied unchanged from npm:

- `tesseract.esm.min.js`, `worker.min.js`: `tesseract.js` 6.0.1 (Apache-2.0, `LICENSE-tesseract.js.md`)
- `tesseract-core-simd-lstm.wasm.js`, `tesseract-core-lstm.wasm.js`: `tesseract.js-core` 6.1.2 (Apache-2.0,
  `LICENSE-tesseract.js-core`), the WebAssembly build of Tesseract, with and without SIMD.

The language data (`*.traineddata`, Tesseract's "fast" models, release 4.1.0) is not in the app: it is downloaded once
by `src-tauri/src/translation/ocr.rs`, checked against a pinned SHA-256 and served by the `yorin://tessdata/` route.
