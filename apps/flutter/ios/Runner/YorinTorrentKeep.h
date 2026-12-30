// The torrent engine's C API (packages/yorin_torrent, apps/ios/TorrentCore) for Dart's dlsym through
// DynamicLibrary.process(). Nothing in native code calls it, so the linker would leave the static library out:
// AppDelegate calls yorin_torrent_keep_list() once, which references every function, and -l"yorin_torrent_core"
// (the pod's user_target_xcconfig) supplies them. The native app calls them from Swift, so it needs nothing like this.
#pragma once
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

/// Every function of the engine (12 addresses). The library is built for arm64 only (YorinTorrent.xcframework), while
/// Flutter's Generated.xcconfig also builds an x86_64 simulator slice: that slice has no engine (NULL), and Dart
/// then offers no torrents, as on any build without it.
static inline const void *const *yorin_torrent_keep_list(void) {
#if !defined(__arm64__) && !defined(__aarch64__)
  return NULL;
#else
  static const void *const keep[] = {
      (const void *)yorin_torrent_init,        (const void *)yorin_torrent_configure,
      (const void *)yorin_torrent_open,        (const void *)yorin_torrent_close,
      (const void *)yorin_torrent_close_all,   (const void *)yorin_torrent_stop,
      (const void *)yorin_torrent_status,      (const void *)yorin_torrent_pause_all,
      (const void *)yorin_torrent_resume_all,  (const void *)yorin_torrent_active,
      (const void *)yorin_torrent_cache_bytes, (const void *)yorin_torrent_clear_cache,
  };
  return keep;
#endif
}
