// Compile exactly what each native caller would import. Keep the function
// pointer types explicit so a change in the public header fails this probe.
#ifdef __OBJC__
@import OnAgentsMobile;
#else
#include "onagents_mobile.h"
#endif

struct MobileV1 {
    int64_t (*enter)(const uint8_t *, size_t);
    int32_t (*exchange)(int64_t, const uint8_t *, size_t, uint8_t *, size_t);
    int32_t (*leave)(int64_t);
    int32_t (*restart)(int64_t);
};

struct MobileV1 imported_mobile_v1 = {
    oa_mobile_v1_enter,
    oa_mobile_v1_exchange,
    oa_mobile_v1_leave,
    oa_mobile_v1_restart,
};
