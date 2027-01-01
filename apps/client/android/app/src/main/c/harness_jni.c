// Android-only marshaling. Business data remains a bounded v3 byte array.
#include "onagents_mobile.h"
#include <jni.h>
#include <stdlib.h>

#define OA_JNI(name) Java_dev_looopmax_onagents_NativeHarness_##name

JNIEXPORT jlong JNICALL OA_JNI(enter)(JNIEnv *env, jobject self, jobject application, jbyteArray path) {
    (void)self;
    if (!path || !application) return OA_MOBILE_INVALID;
#ifdef __ANDROID__
    // The service passes its process-wide application context, never an activity.
    JavaVM *vm = NULL;
    if ((*env)->GetJavaVM(env, &vm) != JNI_OK) return OA_MOBILE_INTERNAL;
    jobject global = (*env)->NewGlobalRef(env, application);
    if (!global) return OA_MOBILE_INTERNAL;
    int32_t retained = oa_mobile_v1_android_context(vm, global);
    if (retained != 1) (*env)->DeleteGlobalRef(env, global);
    if (retained < 0) return OA_MOBILE_INTERNAL;
#endif
    jsize size = (*env)->GetArrayLength(env, path);
    if (size <= 0 || size > OA_MOBILE_MAX_PATH) return OA_MOBILE_INVALID;
    uint8_t bytes[OA_MOBILE_MAX_PATH];
    (*env)->GetByteArrayRegion(env, path, 0, size, (jbyte *)bytes);
    if ((*env)->ExceptionCheck(env)) return OA_MOBILE_INTERNAL;
    return oa_mobile_v1_enter(bytes, (size_t)size);
}

JNIEXPORT jint JNICALL OA_JNI(leave)(JNIEnv *env, jobject self, jlong owner) {
    (void)env;
    (void)self;
    return oa_mobile_v1_leave(owner);
}

JNIEXPORT jint JNICALL OA_JNI(restart)(JNIEnv *env, jobject self, jlong owner) {
    (void)env;
    (void)self;
    return oa_mobile_v1_restart(owner);
}

JNIEXPORT jint JNICALL OA_JNI(exchange)(JNIEnv *env, jobject self, jlong owner,
                                       jbyteArray command, jbyteArray reply) {
    (void)self;
    if (!command || !reply) return OA_MOBILE_INVALID;
    jsize size = (*env)->GetArrayLength(env, command);
    if (size <= 0 || size > OA_MOBILE_MAX_COMMAND ||
        (*env)->GetArrayLength(env, reply) < OA_MOBILE_MAX_REPLY) {
        return OA_MOBILE_INVALID;
    }

    // Never hold a pinned Java buffer during SQLite work. Allocate the
    // reply before submitting a command, then copy only the encoded bytes.
    uint8_t *buffers = malloc((size_t)size + OA_MOBILE_MAX_REPLY);
    if (!buffers) return OA_MOBILE_INTERNAL;
    (*env)->GetByteArrayRegion(env, command, 0, size, (jbyte *)buffers);
    jint count = OA_MOBILE_INTERNAL;
    if (!(*env)->ExceptionCheck(env)) {
        uint8_t *output = buffers + size;
        count = oa_mobile_v1_exchange(owner, buffers, (size_t)size,
                                      output, OA_MOBILE_MAX_REPLY);
        if (count > 0 && count <= OA_MOBILE_MAX_REPLY) {
            (*env)->SetByteArrayRegion(env, reply, 0, count, (const jbyte *)output);
        }
    }
    free(buffers);
    return count;
}
