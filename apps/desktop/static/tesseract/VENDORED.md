# Vendored: Tesseract.js and its WebAssembly core

All files are unchanged copies from the official npm packages. Licence of both: Apache-2.0
(`LICENSE-tesseract.js.md`, `LICENSE-tesseract.js-core`).

| File | Package | sha256 |
| --- | --- | --- |
| `tesseract.esm.min.js` | `tesseract.js` 6.0.1, `dist/tesseract.esm.min.js`, https://registry.npmjs.org/tesseract.js/-/tesseract.js-6.0.1.tgz (integrity `sha512-/sPvMvrCtgxnNRCjbTYbr7BRu0yfWDsMZQ2a/T5aN/L1t8wUQN6tTWv6p6FwzpoEBA0jrN2UD2SX4QQFRdoDbA==`), upstream https://github.com/naptha/tesseract.js | `da6267cfe5036ae718a59eece3b5744a4655b0b8faa9f16259362b783d74c9bb` |
| `worker.min.js` | same, `dist/worker.min.js` | `38645599043239c0eb6db08a6504a92dcdc292200535f3e9339cd77c4443b842` |
| `tesseract-core-simd-lstm.wasm.js` | `tesseract.js-core` 6.1.2, https://registry.npmjs.org/tesseract.js-core/-/tesseract.js-core-6.1.2.tgz (integrity `sha512-pv4GjmramjdObhDyR1q85Td8X60Puu/lGQn7Kw2id05LLgHhAcWgnz6xSdMCSxBMWjQDmMyDXPTC2aqADdpiow==`), upstream https://github.com/naptha/tesseract.js-core | `9d7c43fb206dc9f48475228b46bf35f888fa9e6259da2e67d5a75c77049f2dc7` |
| `tesseract-core-lstm.wasm.js` | same | `775a35df6f2ae100e02609443e6bd5cafcd07983dd6175454ca4a432a7730687` |

Language data (`*.traineddata`) is not vendored: `src-tauri/src/translation/ocr.rs` downloads Tesseract's "fast"
models from https://github.com/tesseract-ocr/tessdata_fast (tag 4.1.0, Apache-2.0) with pinned SHA-256s.
