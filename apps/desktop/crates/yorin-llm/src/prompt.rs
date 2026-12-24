//! What the model is told and how its answer is cleaned. The prompt itself and the JSON reply are the engine's
//! (`yorin-translate`, "LLM prompt and reply"); this only adds what a local model needs.

use crate::catalogue::Model;

/// The system prompt for `model`: Qwen 3 gets `/no_think` so it answers without a reasoning phase.
pub fn system_for(model: &Model, system: &str) -> String {
    if model.no_think {
        format!("{system}\n/no_think")
    } else {
        system.to_string()
    }
}

/// The reply without `<think>…</think>` blocks (and an unclosed one at the end), trimmed.
pub fn strip_think(reply: &str) -> String {
    let mut out = String::with_capacity(reply.len());
    let mut rest = reply;
    while let Some(start) = rest.find("<think>") {
        out.push_str(&rest[..start]);
        match rest[start..].find("</think>") {
            Some(end) => rest = &rest[start + end + "</think>".len()..],
            None => {
                rest = "";
                break;
            }
        }
    }
    out.push_str(rest);
    // A reply that only has the closing tag (the opening one was in the prompt).
    if let Some(end) = out.find("</think>") {
        out = out[end + "</think>".len()..].to_string();
    }
    out.trim().to_string()
}

/// How many tokens the answer may take: about twice the input, at least 256, and what is left of the context.
pub fn max_new_tokens(user_tokens: usize, prompt_tokens: usize, context: usize) -> usize {
    let want = (user_tokens * 2 + 64).max(256);
    want.min(context.saturating_sub(prompt_tokens))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalogue::find;

    #[test]
    fn no_think_only_for_qwen() {
        let q = find("qwen3-1.7b").unwrap();
        let g = find("gemma-3-1b").unwrap();
        assert_eq!(system_for(&q, "S"), "S\n/no_think");
        assert_eq!(system_for(&g, "S"), "S");
    }

    #[test]
    fn strips_thinking() {
        assert_eq!(strip_think("<think>\n\n</think>\n\n{\"t\":[]}"), "{\"t\":[]}");
        assert_eq!(strip_think("a<think>x</think>b<think>y</think>c"), "abc");
        assert_eq!(strip_think("<think>never closed"), "");
        assert_eq!(strip_think("reasoning</think>answer"), "answer");
        assert_eq!(strip_think("  plain  "), "plain");
    }

    #[test]
    fn token_budget() {
        assert_eq!(max_new_tokens(100, 300, 4096), 264);
        assert_eq!(max_new_tokens(10, 300, 4096), 256);
        assert_eq!(max_new_tokens(3000, 300, 4096), 3796);
        assert_eq!(max_new_tokens(1000, 4000, 4096), 96);
        assert_eq!(max_new_tokens(1, 5000, 4096), 0);
    }
}
