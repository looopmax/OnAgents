// Link from an actual C caller, using only the header distributed with the SDK.
#include "onagents_mobile.h"
#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const uint8_t sync_command[] = {8, 3};
// Command { version: 3, command_id: "s", operation: STOP_HOST }
static const uint8_t stop_command[] = {8, 3, 18, 1, 's', 24, 12};
static const uint8_t stopping[] = {8, 3, 32, 1};

struct attempt {
    const char *path;
    int64_t owner;
};

static int64_t enter(const char *path) {
    return oa_mobile_v1_enter((const uint8_t *)path, strlen(path));
}

static void *compete(void *arg) {
    struct attempt *attempt = arg;
    attempt->owner = enter(attempt->path);
    return NULL;
}

static int32_t read_view(int64_t owner, uint8_t *reply) {
    return oa_mobile_v1_exchange(owner, sync_command, sizeof(sync_command),
                                 reply, OA_MOBILE_MAX_REPLY);
}

int main(int argc, char **argv) {
    assert(argc == 2);
    uint8_t *reply = malloc(OA_MOBILE_MAX_REPLY);
    assert(reply);
    assert(oa_mobile_v1_enter(NULL, 1) == OA_MOBILE_INVALID);
    assert(oa_mobile_v1_enter((const uint8_t *)"a", 0) == OA_MOBILE_INVALID);
    assert(oa_mobile_v1_enter((const uint8_t *)"/a\0b", 4) == OA_MOBILE_INVALID);
    assert(oa_mobile_v1_enter((const uint8_t *)"\xff", 1) == OA_MOBILE_INVALID);
    const uint8_t *path = (const uint8_t *)argv[1];
    size_t len = strlen(argv[1]);
    assert(oa_mobile_v1_enter_with_device_name(path, len, NULL, 1) == OA_MOBILE_INVALID);
    assert(oa_mobile_v1_enter_with_device_name(path, len, (const uint8_t *)"a\0b", 3)
           == OA_MOBILE_INVALID);
    assert(oa_mobile_v1_enter_with_device_name(path, len, (const uint8_t *)"\xff", 1)
           == OA_MOBILE_INVALID);
    assert(oa_mobile_v1_restart_with_device_name(0, path, OA_MOBILE_MAX_DEVICE_NAME + 1)
           == OA_MOBILE_INVALID);
    assert(oa_mobile_v1_leave(0) == OA_MOBILE_INACTIVE);
    assert(read_view(0, reply) == OA_MOBILE_INACTIVE);

    // Even parallel first attach calls can only leave one current owner.
    enum { N = 12 };
    struct attempt attempts[N];
    pthread_t threads[N];
    for (int i = 0; i < N; i++) {
        attempts[i].path = argv[1];
        assert(pthread_create(&threads[i], NULL, compete, &attempts[i]) == 0);
    }
    int64_t owner = 0;
    for (int i = 0; i < N; i++) {
        assert(pthread_join(threads[i], NULL) == 0);
        assert(attempts[i].owner > 0);
        if (attempts[i].owner > owner) owner = attempts[i].owner;
    }
    int active = 0;
    for (int i = 0; i < N; i++) {
        int64_t candidate = attempts[i].owner;
        if (candidate == owner) {
            active++;
        } else {
            assert(oa_mobile_v1_leave(candidate) == OA_MOBILE_INACTIVE);
            assert(oa_mobile_v1_restart(candidate) == OA_MOBILE_INACTIVE);
            assert(read_view(candidate, reply) == OA_MOBILE_INACTIVE);
        }
    }
    assert(active == 1);
    assert(oa_mobile_v1_exchange(owner, NULL, 2, reply, OA_MOBILE_MAX_REPLY) == OA_MOBILE_INVALID);
    assert(oa_mobile_v1_exchange(owner, stop_command, sizeof(stop_command), NULL,
                                 OA_MOBILE_MAX_REPLY) == OA_MOBILE_INVALID);
    assert(oa_mobile_v1_exchange(owner, stop_command, sizeof(stop_command), reply,
                                 OA_MOBILE_MAX_REPLY - 1) == OA_MOBILE_INVALID);
    assert(read_view(owner, reply) > 3);
    assert(reply[0] == 8 && reply[1] == 3 && reply[2] == 26); // Reply.snapshot
    int32_t size = oa_mobile_v1_exchange(owner, stop_command, sizeof(stop_command),
                                         reply, OA_MOBILE_MAX_REPLY);
    assert(size == sizeof(stopping) && memcmp(reply, stopping, sizeof(stopping)) == 0);
    assert(oa_mobile_v1_leave(owner) == 0);
    owner = enter(argv[1]);
    assert(read_view(owner, reply) == OA_MOBILE_STOPPED);
    assert(oa_mobile_v1_restart(owner) == 0);
    assert(read_view(owner, reply) > 3);
    assert(oa_mobile_v1_leave(owner) == 0);
    assert(read_view(owner, reply) == OA_MOBILE_INACTIVE);
    free(reply);
    puts("PASS  Mobile C ABI, bounded exchange, concurrent owners and explicit restart");
    return 0;
}
