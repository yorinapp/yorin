# Vendored: Bergamot translator (WebAssembly)

Source: npm package `@browsermt/bergamot-translator` 0.4.9, https://registry.npmjs.org/@browsermt/bergamot-translator/-/bergamot-translator-0.4.9.tgz
(integrity `sha512-bNuuCwM/JnsIYQCKXcYKFT4Qc5vLMoB8Nbvz8ReIgs7xzebK8Sa+R8iEK8mLvNBe/WaZ6zrPaUQilLsRT/ea8Q==`), upstream
https://github.com/browsermt/bergamot-translator. Licence: MPL-2.0 (`LICENSE-MPL-2.0.txt`, from https://www.mozilla.org/media/MPL/2.0/index.txt).

| File | Package path | sha256 | Changed |
| --- | --- | --- | --- |
| `bergamot-translator-worker.js` | `worker/bergamot-translator-worker.js` | `748b2418418a2ffc6e70721aeb10098d8e6fb589ea156b91f4ae8bc3490d8f7a` | no |
| `bergamot-translator-worker.wasm` | `worker/bergamot-translator-worker.wasm` | `95a2b58dd6773bf1b3f345d71f9149928b9f75f4ec9c9064c0b3e42c298671b2` | no |
| `translator-worker.js` | `worker/translator-worker.js` | package: `90257af9ee0758983501bdce77ca7ec168cd7360d4689298c20a81b0251d6b62`; here: `49e2a6ba6750ff94d170c064da48ec07537dfe5e1f96cb48b218e0b069d80dce` | yes, marked `Yorin`: loading the `.wasm` falls back to `WebAssembly.instantiate` when the protocol serves no mime type |

The models are not vendored: they are downloaded at run time from Mozilla's Remote Settings
(`translations-models`) with a SHA-256 check (`src-tauri/src/translation/device.rs`).
