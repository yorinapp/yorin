// yorin_llama: load a GGUF model and run one chat turn, after llama.cpp's examples/simple-chat (same release).
#include "yorin_llama.h"

// iOS links llama.framework (tool/build-ios.sh); Android builds the source tree.
#if __has_include(<llama/llama.h>)
#include <llama/llama.h>
#else
#include "llama.h"
#endif

#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#ifndef YORIN_LLAMA_TAG
#define YORIN_LLAMA_TAG "unknown"
#endif

struct yl_model {
    llama_model * model = nullptr;
    llama_context * ctx = nullptr;
    std::atomic<bool> cancel{false};
    std::mutex busy;
};

static std::once_flag g_init;

static void yl_quiet_log(enum ggml_log_level level, const char * text, void *) {
    if (level >= GGML_LOG_LEVEL_ERROR) fputs(text, stderr);
}

static bool yl_abort(void * data) {
    return static_cast<yl_model *>(data)->cancel.load(std::memory_order_relaxed);
}

static void yl_set_error(char * err, int32_t err_len, const char * message) {
    if (err && err_len > 0) {
        snprintf(err, (size_t) err_len, "%s", message);
    }
}

extern "C" const char * yl_version(void) { return YORIN_LLAMA_TAG; }

extern "C" yl_model * yl_load(const char * path, int32_t n_ctx, int32_t n_gpu_layers, int32_t n_threads, char * err,
                              int32_t err_len) {
    std::call_once(g_init, [] {
        llama_log_set(yl_quiet_log, nullptr);
        llama_backend_init();
    });

    llama_model_params mp = llama_model_default_params();
    mp.n_gpu_layers = n_gpu_layers < 0 ? 999 : n_gpu_layers;
    llama_model * model = llama_model_load_from_file(path, mp);
    if (!model) {
        yl_set_error(err, err_len, "The model could not be loaded");
        return nullptr;
    }

    auto * m = new yl_model();
    m->model = model;

    llama_context_params cp = llama_context_default_params();
    cp.n_ctx = (uint32_t) std::max(512, n_ctx);
    cp.n_batch = cp.n_ctx;
    if (n_threads > 0) {
        cp.n_threads = n_threads;
        cp.n_threads_batch = n_threads;
    }
    cp.abort_callback = yl_abort;
    cp.abort_callback_data = m;
    m->ctx = llama_init_from_model(model, cp);
    if (!m->ctx) {
        yl_set_error(err, err_len, "The model's context could not be made (not enough memory?)");
        llama_model_free(model);
        delete m;
        return nullptr;
    }
    return m;
}

extern "C" void yl_free(yl_model * m) {
    if (!m) return;
    m->cancel.store(true);
    std::lock_guard<std::mutex> lock(m->busy);
    if (m->ctx) llama_free(m->ctx);
    if (m->model) llama_model_free(m->model);
    delete m;
}

extern "C" void yl_cancel(yl_model * m) {
    if (m) m->cancel.store(true);
}

extern "C" void yl_cancel_reset(yl_model * m) {
    if (m) m->cancel.store(false);
}

extern "C" void yl_string_free(char * s) { free(s); }

static int32_t yl_count_tokens(const llama_vocab * vocab, const std::string & text) {
    return -llama_tokenize(vocab, text.c_str(), (int32_t) text.size(), nullptr, 0, false, false);
}

// The length of [s] without an unfinished UTF-8 sequence at its end (generation stopped inside a character).
static size_t yl_utf8_complete(const std::string & s) {
    const size_t n = s.size();
    for (size_t back = 1; back <= 4 && back <= n; ++back) {
        const unsigned char c = (unsigned char) s[n - back];
        if ((c & 0xC0) == 0x80) continue;  // a continuation byte: look further back
        const size_t need = c >= 0xF0 ? 4 : c >= 0xE0 ? 3 : c >= 0xC0 ? 2 : 1;
        return back < need ? n - back : n;
    }
    return n;
}

static char * yl_copy(const std::string & s) {
    char * out = static_cast<char *>(malloc(s.size() + 1));
    if (out) memcpy(out, s.c_str(), s.size() + 1);
    return out;
}

extern "C" char * yl_chat(yl_model * m, const char * system, const char * user, int32_t max_tokens, float temperature,
                          int32_t * status) {
    const char * roles[2] = {"system", "user"};
    const char * texts[2] = {system, user};
    const bool has_system = system && *system;
    return yl_chat_turns(m, has_system ? roles : roles + 1, has_system ? texts : texts + 1, has_system ? 2 : 1,
                         max_tokens, temperature, status);
}

extern "C" char * yl_chat_turns(yl_model * m, const char * const * roles, const char * const * texts, int32_t n,
                                int32_t max_tokens, float temperature, int32_t * status) {
    int32_t ignored = 0;
    if (!status) status = &ignored;
    *status = -1;
    if (!m || !roles || !texts || n < 1) return nullptr;
    for (int32_t i = 0; i < n; ++i) {
        if (!roles[i] || !texts[i]) return nullptr;
    }
    std::lock_guard<std::mutex> lock(m->busy);
    // The cancel flag is not cleared here: a yl_cancel sent before this call took the lock would be lost. The caller
    // clears it with yl_cancel_reset before it starts a chat.
    if (m->cancel.load()) {
        *status = 1;
        return nullptr;
    }

    llama_context * ctx = m->ctx;
    const llama_vocab * vocab = llama_model_get_vocab(m->model);
    llama_memory_clear(llama_get_memory(ctx), true);

    // The chat template: the model's own (Gemma folds the system message into the first user turn).
    std::vector<llama_chat_message> messages;
    size_t total = 0;
    const char * user = "";
    for (int32_t i = 0; i < n; ++i) {
        messages.push_back({roles[i], texts[i]});
        total += strlen(texts[i]);
        if (strcmp(roles[i], "user") == 0) user = texts[i];
    }
    const char * tmpl = llama_model_chat_template(m->model, nullptr);
    std::vector<char> formatted(2 * total + 1024);
    int32_t len = llama_chat_apply_template(tmpl, messages.data(), messages.size(), true, formatted.data(),
                                            (int32_t) formatted.size());
    if (len > (int32_t) formatted.size()) {
        formatted.resize((size_t) len);
        len = llama_chat_apply_template(tmpl, messages.data(), messages.size(), true, formatted.data(),
                                        (int32_t) formatted.size());
    }
    if (len < 0) return nullptr;
    const std::string prompt(formatted.data(), (size_t) len);

    const int32_t n_prompt = -llama_tokenize(vocab, prompt.c_str(), (int32_t) prompt.size(), nullptr, 0, true, true);
    // add_special: the model's BOS (Gemma needs <bos>, and llama.cpp's built-in Gemma template does not write it).
    std::vector<llama_token> tokens((size_t) std::max(1, n_prompt));
    if (n_prompt <= 0 || llama_tokenize(vocab, prompt.c_str(), (int32_t) prompt.size(), tokens.data(),
                                        (int32_t) tokens.size(), true, true) < 0) {
        return nullptr;
    }
    // A template that writes the BOS text itself would give it twice: keep one.
    int32_t n_tokens = n_prompt;
    const llama_token bos = llama_vocab_bos(vocab);
    if (bos != LLAMA_TOKEN_NULL && n_tokens >= 2 && tokens[0] == bos && tokens[1] == bos) {
        tokens.erase(tokens.begin());
        --n_tokens;
    }
    const int32_t n_ctx = (int32_t) llama_n_ctx(ctx);
    if (max_tokens <= 0) max_tokens = std::max(64, 2 * yl_count_tokens(vocab, user));
    if (n_tokens + 16 > n_ctx) {
        *status = 2;
        return nullptr;
    }
    max_tokens = std::min(max_tokens, n_ctx - n_tokens);

    llama_sampler * smpl = llama_sampler_chain_init(llama_sampler_chain_default_params());
    // A light repetition penalty: small models otherwise loop on one word ("uvek, uvek, uvek, ...").
    llama_sampler_chain_add(smpl, llama_sampler_init_penalties(llama_vocab_n_tokens(vocab), 64, 1.1f, 0.0f, 0.0f));
    if (temperature <= 0.0f) {
        llama_sampler_chain_add(smpl, llama_sampler_init_greedy());
    } else {
        llama_sampler_chain_add(smpl, llama_sampler_init_top_k(40));
        llama_sampler_chain_add(smpl, llama_sampler_init_top_p(0.95f, 1));
        llama_sampler_chain_add(smpl, llama_sampler_init_temp(temperature));
        llama_sampler_chain_add(smpl, llama_sampler_init_dist(1234));
    }
    llama_batch_ext * batch = llama_batch_ext_init(ctx);

    std::string out;
    int32_t pos = 0;
    int32_t result = 0;
    const uint32_t n_batch = llama_n_batch(ctx);

    // The prompt, in chunks of n_batch, logits for its last token only.
    for (int32_t start = 0; start < n_tokens && result == 0; start += (int32_t) n_batch) {
        const int32_t n = std::min((int32_t) n_batch, n_tokens - start);
        llama_batch_ext_clear(batch);
        for (int32_t i = 0; i < n; ++i) {
            const int32_t idx = llama_batch_ext_add_token(batch, 0, tokens[(size_t) (start + i)]);
            const llama_pos p = pos + i;
            llama_batch_ext_set_pos(batch, idx, &p);
        }
        if (start + n == n_tokens) llama_batch_ext_set_output_logits(batch, n - 1, true);
        const int32_t ret = llama_process(ctx, LLAMA_PROCESS_TYPE_DECODE, batch);
        if (ret == 2 || m->cancel.load()) {
            result = 1;
        } else if (ret != 0) {
            result = -1;
        }
        pos += n;
    }

    for (int32_t produced = 0; result == 0 && produced < max_tokens; ++produced) {
        if (m->cancel.load()) {
            result = 1;
            break;
        }
        llama_token next = llama_sampler_sample(smpl, ctx, -1);
        if (llama_vocab_is_eog(vocab, next)) break;
        // The piece's raw bytes: a token may end inside a multi-byte character, which the next token finishes.
        char buf[256];
        int32_t n = llama_token_to_piece(vocab, next, buf, sizeof(buf), 0, false);
        if (n < 0) {
            std::vector<char> big((size_t) -n);
            n = llama_token_to_piece(vocab, next, big.data(), (int32_t) big.size(), 0, false);
            if (n < 0) {
                result = -1;
                break;
            }
            out.append(big.data(), (size_t) n);
        } else {
            out.append(buf, (size_t) n);
        }
        if (pos + 1 >= n_ctx) break;
        llama_batch_ext_clear(batch);
        const int32_t idx = llama_batch_ext_add_token(batch, 0, next);
        const llama_pos p = pos;
        llama_batch_ext_set_pos(batch, idx, &p);
        llama_batch_ext_set_output_logits(batch, idx, true);
        const int32_t ret = llama_process(ctx, LLAMA_PROCESS_TYPE_DECODE, batch);
        if (ret == 2 || m->cancel.load()) {
            result = 1;
        } else if (ret != 0) {
            result = -1;
        }
        pos += 1;
    }

    llama_batch_ext_free(batch);
    llama_sampler_free(smpl);
    *status = result;
    if (result != 0) return nullptr;
    out.resize(yl_utf8_complete(out));
    return yl_copy(out);
}
