// JNI wrapper around the pinned official llama.cpp: load a GGUF, run one chat completion, cancel, free.
#include <android/log.h>
#include <jni.h>

#include <algorithm>
#include <atomic>
#include <cstring>
#include <string>
#include <vector>

#include <unistd.h>

#include "chat.h"
#include "common.h"
#include "llama.h"
#include "sampling.h"

namespace {

constexpr int BATCH = 512;

struct Engine {
    llama_model * model = nullptr;
    llama_context * ctx = nullptr;
    int n_ctx = 0;
    std::atomic<bool> cancel{false};
};

void log_cb(ggml_log_level level, const char * text, void *) {
    if (level >= GGML_LOG_LEVEL_WARN) __android_log_print(ANDROID_LOG_WARN, "YorinLlama", "%s", text);
}

void throw_java(JNIEnv * env, const char * msg) {
    jclass c = env->FindClass("java/lang/IllegalStateException");
    if (c) env->ThrowNew(c, msg);
}

/** Length of the UTF-8 sequence at the start of [s]: >0 when complete, 0 when more bytes may complete it, -1 when invalid. */
int utf8_seq(const std::string & s) {
    const auto b0 = static_cast<unsigned char>(s[0]);
    int n;
    if ((b0 & 0x80) == 0x00) n = 1;
    else if (b0 >= 0xC2 && b0 <= 0xDF) n = 2;
    else if ((b0 & 0xF0) == 0xE0) n = 3;
    else if (b0 >= 0xF0 && b0 <= 0xF4) n = 4;
    else return -1;
    for (int i = 1; i < n; i++) {
        if (i >= (int) s.size()) return 0;
        if ((static_cast<unsigned char>(s[i]) & 0xC0) != 0x80) return -1;
    }
    return n;
}

/** Moves the complete sequences of [pending] to [out]; an invalid byte becomes U+FFFD, a cut-off tail waits. */
void flush_utf8(std::string & pending, std::string & out) {
    while (!pending.empty()) {
        const int n = utf8_seq(pending);
        if (n == 0) return;
        if (n < 0) {
            out += "\xEF\xBF\xBD";
            pending.erase(0, 1);
        } else {
            out.append(pending, 0, n);
            pending.erase(0, n);
        }
    }
}

/** The bytes are UTF-8: JNI's own string functions use modified UTF-8, which breaks emoji. */
std::string bytes(JNIEnv * env, jbyteArray a) {
    const jsize n = env->GetArrayLength(a);
    std::string out(n, '\0');
    if (n > 0) env->GetByteArrayRegion(a, 0, n, reinterpret_cast<jbyte *>(&out[0]));
    return out;
}

} // namespace

extern "C" JNIEXPORT jlong JNICALL
Java_mihon_llama_LlamaNative_nativeLoad(JNIEnv * env, jclass, jbyteArray jpath, jint n_ctx, jint threads) {
    static bool inited = false;
    if (!inited) {
        llama_log_set(log_cb, nullptr);
        llama_backend_init();
        inited = true;
    }
    llama_model_params mp = llama_model_default_params();
    mp.n_gpu_layers = 0;
    const std::string path = bytes(env, jpath);
    llama_model * model = llama_model_load_from_file(path.c_str(), mp);
    if (!model) { throw_java(env, "The model file could not be loaded"); return 0; }
    llama_context_params cp = llama_context_default_params();
    cp.n_ctx = n_ctx;
    cp.n_batch = BATCH;
    cp.n_ubatch = BATCH;
    cp.n_threads = threads;
    cp.n_threads_batch = threads;
    llama_context * ctx = llama_init_from_model(model, cp);
    if (!ctx) {
        llama_model_free(model);
        throw_java(env, "Not enough memory for the model");
        return 0;
    }
    auto * e = new Engine();
    e->model = model;
    e->ctx = ctx;
    e->n_ctx = n_ctx;
    return reinterpret_cast<jlong>(e);
}

extern "C" JNIEXPORT void JNICALL
Java_mihon_llama_LlamaNative_nativeReset(JNIEnv *, jclass, jlong h) {
    if (h) reinterpret_cast<Engine *>(h)->cancel = false;
}

extern "C" JNIEXPORT void JNICALL
Java_mihon_llama_LlamaNative_nativeCancel(JNIEnv *, jclass, jlong h) {
    if (h) reinterpret_cast<Engine *>(h)->cancel = true;
}

extern "C" JNIEXPORT void JNICALL
Java_mihon_llama_LlamaNative_nativeFree(JNIEnv *, jclass, jlong h) {
    auto * e = reinterpret_cast<Engine *>(h);
    if (!e) return;
    llama_free(e->ctx);
    llama_model_free(e->model);
    delete e;
}

/**
 * One chat (turns with roles "system"/"user"/"assistant") through the model's own chat template; the reply text,
 * greedy, with a repeat penalty over the last penalty_window generated tokens, up to max_tokens.
 */
extern "C" JNIEXPORT jbyteArray JNICALL
Java_mihon_llama_LlamaNative_nativeComplete(
        JNIEnv * env, jclass, jlong h, jobjectArray jroles, jobjectArray jtexts, jint max_tokens,
        jfloat repeat_penalty, jint penalty_window) {
    auto * e = reinterpret_cast<Engine *>(h);
    if (!e) { throw_java(env, "No model is loaded"); return nullptr; }
    // The caller resets the cancel flag (nativeReset) before this call, so a cancel in between is not lost.
    const jsize n_msgs = env->GetArrayLength(jroles);
    std::vector<std::string> roles, texts;
    for (jsize i = 0; i < n_msgs; i++) {
        jbyteArray r = (jbyteArray) env->GetObjectArrayElement(jroles, i);
        jbyteArray t = (jbyteArray) env->GetObjectArrayElement(jtexts, i);
        roles.push_back(bytes(env, r));
        texts.push_back(bytes(env, t));
        env->DeleteLocalRef(r);
        env->DeleteLocalRef(t);
    }

    const char * tmpl = llama_model_chat_template(e->model, nullptr);
    std::vector<llama_chat_message> msgs;
    size_t total = 512;
    for (size_t i = 0; i < roles.size(); i++) {
        msgs.push_back({roles[i].c_str(), texts[i].c_str()});
        total += 2 * (roles[i].size() + texts[i].size()) + 32;
    }
    std::vector<char> buf(total);
    int n = llama_chat_apply_template(tmpl, msgs.data(), msgs.size(), true, buf.data(), (int32_t) buf.size());
    if (n > (int) buf.size()) {
        buf.resize(n);
        n = llama_chat_apply_template(tmpl, msgs.data(), msgs.size(), true, buf.data(), (int32_t) buf.size());
    }
    if (n < 0) { throw_java(env, "The model has no usable chat template"); return nullptr; }
    const std::string prompt(buf.data(), n);

    // The built-in templates (Gemma's) do not write BOS, so the tokenizer adds it where the vocab wants one; a
    // template that already starts with the BOS text would get it twice, so then it is left alone.
    const llama_vocab * vocab = llama_model_get_vocab(e->model);
    const llama_token bos = llama_vocab_bos(vocab);
    const char * bos_text = bos >= 0 ? llama_vocab_get_text(vocab, bos) : nullptr;
    const bool has_bos = bos_text && *bos_text && prompt.compare(0, strlen(bos_text), bos_text) == 0;
    std::vector<llama_token> tokens = common_tokenize(e->ctx, prompt, !has_bos, true);
    if ((int) tokens.size() + 8 >= e->n_ctx) { throw_java(env, "The text is too long for the model"); return nullptr; }
    const int room = e->n_ctx - (int) tokens.size() - 4;
    const int limit = std::min((int) max_tokens, room);

    llama_memory_clear(llama_get_memory(e->ctx), false);
    common_params_sampling sp;
    sp.temp = 0.0f; // greedy
    sp.penalty_repeat = repeat_penalty;
    sp.penalty_last_n = penalty_window;
    common_sampler * sampler = common_sampler_init(e->model, sp);
    common_batch batch(e->ctx);

    for (int i = 0; i < (int) tokens.size(); i += BATCH) {
        if (e->cancel) { common_sampler_free(sampler); return nullptr; }
        const int cur = std::min((int) tokens.size() - i, BATCH);
        batch.clear();
        for (int j = 0; j < cur; j++) batch.add(tokens[i + j], i + j, 0, i + j == (int) tokens.size() - 1);
        if (llama_process(e->ctx, LLAMA_PROCESS_TYPE_DECODE, batch.get()) != 0) {
            common_sampler_free(sampler);
            throw_java(env, "The model failed to read the text");
            return nullptr;
        }
    }

    std::string out, pending;
    int pos = (int) tokens.size();
    for (int i = 0; i < limit && !e->cancel; i++) {
        const llama_token id = common_sampler_sample(sampler, e->ctx, -1);
        common_sampler_accept(sampler, id, true);
        if (llama_vocab_is_eog(vocab, id)) break;
        pending += common_token_to_piece(e->ctx, id);
        flush_utf8(pending, out);
        batch.clear();
        batch.add(id, pos++, 0, true);
        if (llama_process(e->ctx, LLAMA_PROCESS_TYPE_DECODE, batch.get()) != 0) break;
    }
    common_sampler_free(sampler);
    if (e->cancel) return nullptr;
    out += pending; // a cut-off tail; the Kotlin decoder replaces it
    jbyteArray result = env->NewByteArray((jsize) out.size());
    if (result) env->SetByteArrayRegion(result, 0, (jsize) out.size(), reinterpret_cast<const jbyte *>(out.data()));
    return result;
}
