// yorin_llama: the few llama.cpp calls the translator needs, behind a C API with no structs, so Dart's FFI never
// depends on the layout of llama.cpp's parameter structs (they change between releases).
#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32)
#define YL_API __declspec(dllexport)
#else
#define YL_API __attribute__((visibility("default"))) __attribute__((used))
#endif

typedef struct yl_model yl_model;

// The llama.cpp release this library was built from ("b13649").
YL_API const char * yl_version(void);

// Loads a GGUF model and makes a context of n_ctx tokens. n_gpu_layers: 0 = CPU only, -1 = all (Metal).
// NULL on failure, with the reason in err.
YL_API yl_model * yl_load(const char * path, int32_t n_ctx, int32_t n_gpu_layers, int32_t n_threads, char * err,
                          int32_t err_len);

YL_API void yl_free(yl_model * model);

// One chat from a fresh context: the model's chat template over n turns (roles "system", "user", "assistant"; a
// first "system" turn is the system prompt, earlier user/assistant pairs act as examples, the last is "user"), then
// sampling until an end-of-generation token, max_tokens (<= 0: twice the last user turn's tokens, at least 64) or the
// context's end. Sampling: a 1.1 penalty on tokens among the last 64 generated, then greedy (temperature <= 0) or
// top-k/top-p at that temperature. The prompt starts with the model's BOS token (once). Returns a malloc'd UTF-8
// string without an unfinished character at its end (free it with yl_string_free), or NULL with *status set. status:
// 0 done, 1 cancelled (also by a yl_cancel sent before the call), 2 the prompt does not fit the context, -1 error.
YL_API char * yl_chat_turns(yl_model * model, const char * const * roles, const char * const * texts, int32_t n,
                            int32_t max_tokens, float temperature, int32_t * status);

// yl_chat_turns over [system, user] (no system turn when system is NULL or empty).
YL_API char * yl_chat(yl_model * model, const char * system, const char * user, int32_t max_tokens, float temperature,
                      int32_t * status);

// Stops the running yl_chat (from any thread). The flag stays set, so a cancel sent just before a chat starts stops it
// too (status 1): clear it with yl_cancel_reset before each new chat.
YL_API void yl_cancel(yl_model * model);

// Clears the cancel flag; call it before a chat, never while one runs.
YL_API void yl_cancel_reset(yl_model * model);

YL_API void yl_string_free(char * s);

#ifdef __cplusplus
}
#endif
