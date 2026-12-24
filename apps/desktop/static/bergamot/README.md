# Bergamot translator (WebAssembly)

`bergamot-translator-worker.js` / `.wasm` and `translator-worker.js` are the files of the npm package
`@browsermt/bergamot-translator` 0.4.9 (https://github.com/browsermt/bergamot-translator, MPL-2.0). The only change is in
`translator-worker.js`: loading the `.wasm` falls back to `WebAssembly.instantiate` when the protocol does not
serve it as `application/wasm` (marked "Yorin"). The models are Mozilla's Firefox Translations models, downloaded
by the app into its data folder (`src-tauri/src/translation/device.rs`); nothing here is a model.
