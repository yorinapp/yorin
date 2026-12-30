// Keeps the Rust library's C functions in the app binary: Dart finds them with dlsym (DynamicLibrary.process()), and
// the linker would otherwise drop the ones nothing in native code calls.
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

extern void yorin_torrent_init(const char *);
extern void yorin_torrent_configure(uint32_t, uint32_t);
extern uint64_t yorin_torrent_open(const char *, int64_t, const char *, const char *, uint32_t, uint32_t, const char *,
                                   char *, size_t);
extern void yorin_torrent_close(uint64_t);
extern void yorin_torrent_close_all(void);
extern void yorin_torrent_stop(void);
extern bool yorin_torrent_status(uint64_t, void *, char *, size_t);
extern void yorin_torrent_pause_all(void);
extern void yorin_torrent_resume_all(void);
extern uint32_t yorin_torrent_active(void);
extern uint64_t yorin_torrent_cache_bytes(void);
extern uint64_t yorin_torrent_clear_cache(void);

__attribute__((used)) static const void *const yorin_torrent_keep[] = {
    (const void *)yorin_torrent_init,       (const void *)yorin_torrent_configure,
    (const void *)yorin_torrent_open,       (const void *)yorin_torrent_close,
    (const void *)yorin_torrent_close_all,  (const void *)yorin_torrent_stop,
    (const void *)yorin_torrent_status,     (const void *)yorin_torrent_pause_all,
    (const void *)yorin_torrent_resume_all, (const void *)yorin_torrent_active,
    (const void *)yorin_torrent_cache_bytes, (const void *)yorin_torrent_clear_cache,
};

// A plain exported function so the pod always has an object file and the array above is linked.
__attribute__((visibility("default"), used)) const void *const *yorin_torrent_keep_symbols(void) {
  return yorin_torrent_keep;
}
