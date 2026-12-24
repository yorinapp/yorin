//! Yorin's translation engine over the pure rules of `yorin-translate`: one service that takes texts (a subtitle
//! cue, a book paragraph, a manga balloon), a source and a target language, and returns the same number of texts in
//! the same order, with Online (Google free), My AI key (OpenAI, Anthropic, Gemini, DeepL, OpenAI-compatible
//! servers such as Ollama and LM Studio) or an on-device engine behind [`DeviceEngine`].
//!
//! Keys are passed in by the caller and never logged or stored here. Every result is cached on disk by
//! `cache_key`; a failed batch is retried once; a failure keeps what was translated before it (see [`Outcome`]).

pub mod book;
mod cache;
mod engine;
pub mod page;
mod transport;

pub use cache::Cache;
pub use engine::{
    Config, DeviceEngine, Engine, Failure, FailureCode, Mode, Outcome, Request, DEVICE_BATCH, ONLINE_PARALLEL,
};
pub use transport::{BoxFuture, Call, NetTransport, Reply, Transport};
