/* Headless test driver for the same mobile archive used by Binder and Swift.
 * stdin/stdout framing is test-only. A zero frame simulates leave + re-enter. */
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "onagents_mobile.h"

static uint8_t body[OA_MOBILE_MAX_COMMAND], reply[OA_MOBILE_MAX_REPLY];

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    const uint8_t *path = (const uint8_t *)argv[1];
    size_t path_len = strlen(argv[1]);
    int64_t owner = oa_mobile_v1_enter(path, path_len);
    if (owner <= 0) return 3;
    uint8_t prefix[4];
    while (fread(prefix, 1, 4, stdin) == 4) {
        uint32_t len = 0;
        for (int i=0; i<4; ++i) len = (len << 8) | prefix[i];
        if (len > sizeof(body) || fread(body,1,len,stdin) != len) return 4;
        int32_t written = 0;
        if (len == 0) {
            if (oa_mobile_v1_leave(owner) != 0) return 5;
            owner = oa_mobile_v1_enter(path,path_len);
            if (owner <= 0) return 6;
        } else {
            written = oa_mobile_v1_exchange(owner,body,len,reply,sizeof(reply));
            if (written <= 0 || (size_t)written > sizeof(reply)) return 7;
        }
        for (int i=0; i<4; ++i) prefix[i] = (uint8_t)(written >> (24-8*i));
        if (fwrite(prefix,1,4,stdout)!=4 || fwrite(reply,1,(size_t)written,stdout)!=(size_t)written
            || fflush(stdout)!=0) return 8;
    }
    return oa_mobile_v1_leave(owner) == 0 ? 0 : 9;
}
