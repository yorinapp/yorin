//! On-device AI models for translation (`contracts/fixtures/translation/device-models.json`).
//!
//! - `catalogue`: the models, embedded from the contract.
//! - `download`: resumable HTTP download with a size and SHA-256 check.
//! - `prompt`: `/no_think`, `<think>` stripping and the token budget.
//! - `runtime` (feature `llama`): llama.cpp (GGUF) inference.
//!
//! llama.cpp is the official ggml-org/llama.cpp source as vendored by the `llama-cpp-sys-2` 0.1.161 crate
//! (pinned with `=` in Cargo.toml), built with Metal on macOS and on the CPU elsewhere.

pub mod catalogue;
pub mod download;
pub mod prompt;
#[cfg(feature = "llama")]
pub mod runtime;
pub mod sys;

pub use catalogue::{find, models, Model};
