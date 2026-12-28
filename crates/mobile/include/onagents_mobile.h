#ifndef ONAGENTS_MOBILE_H
#define ONAGENTS_MOBILE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

enum {
    OA_MOBILE_MAX_PATH = 4096,
    OA_MOBILE_MAX_COMMAND = 64 * 1024,
    OA_MOBILE_MAX_REPLY = 1024 * 1024,
    OA_MOBILE_INVALID = -1,
    OA_MOBILE_INACTIVE = -2,
    OA_MOBILE_STOPPED = -3,
    OA_MOBILE_STORAGE = -4,
    OA_MOBILE_INTERNAL = -5
};

/* Serialize on a background queue. All calls are synchronous and borrow
 * buffers only until return. Negative results are transport errors.
 * Load one copy of the library per process. The active UI owns the token.
 *
 * Enter with an existing absolute app-private directory, UTF-8, no NUL.
 * Returns a fresh positive token. Invalidates earlier tokens without
 * opening a second writer. The directory stays fixed for the process.
 * Enter does not override a user STOP_HOST in the same process. */
int64_t oa_mobile_v1_enter(const uint8_t *directory, size_t directory_len);

/* Return 0 on success. Leave on last window hidden or engine detach.
 * Restart ONLY for an explicit user request from the current foreground. */
int32_t oa_mobile_v1_leave(int64_t owner);
int32_t oa_mobile_v1_restart(int64_t owner);

/* One v3 Command -> positive byte count of a v3 Reply, including command
 * errors. Provide non-overlapping buffers and at least OA_MOBILE_MAX_REPLY
 * writable bytes. Never retry an uncertain write to obtain its result. */
int32_t oa_mobile_v1_exchange(int64_t owner,
                              const uint8_t *body, size_t body_len,
                              uint8_t *output, size_t capacity);

#ifdef __cplusplus
}
#endif
#endif
