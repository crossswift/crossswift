#pragma once

#include <stddef.h>
#include <stdint.h>

typedef struct SwiftComposeRefreshListener SwiftComposeRefreshListener;

#if defined(__ANDROID__)
#include <jni.h>

typedef JNIEnv *SwiftComposeJNIEnv;
typedef jobject SwiftComposeJObject;
typedef jstring SwiftComposeJString;
typedef jlong SwiftComposeJLong;
typedef jdouble SwiftComposeJDouble;
typedef jboolean SwiftComposeJBoolean;

static inline SwiftComposeJString sc_jni_new_string_utf16(
    SwiftComposeJNIEnv env,
    const uint16_t *chars,
    int32_t length
) {
  if (!env) return NULL;
  if (!chars || length <= 0) {
    static const jchar empty = 0;
    return (*env)->NewString(env, &empty, 0);
  }
  return (*env)->NewString(env, (const jchar *)chars, (jsize)length);
}

static inline const uint16_t *sc_jni_get_string_utf16(
    SwiftComposeJNIEnv env,
    SwiftComposeJString str,
    int32_t *outLength
) {
  if (!env || !str) {
    if (outLength) *outLength = 0;
    return NULL;
  }
  if (outLength) {
    *outLength = (int32_t)(*env)->GetStringLength(env, str);
  }
  return (const uint16_t *)(*env)->GetStringChars(env, str, NULL);
}

static inline void sc_jni_release_string_utf16(
    SwiftComposeJNIEnv env,
    SwiftComposeJString str,
    const uint16_t *chars
) {
  if (env && str && chars) {
    (*env)->ReleaseStringChars(env, str, (const jchar *)chars);
  }
}
#else
typedef void *SwiftComposeJNIEnv;
typedef void *SwiftComposeJObject;
typedef void *SwiftComposeJString;
typedef int64_t SwiftComposeJLong;
typedef double SwiftComposeJDouble;
typedef uint8_t SwiftComposeJBoolean;

static inline SwiftComposeJString sc_jni_new_string_utf16(
    SwiftComposeJNIEnv env,
    const uint16_t *chars,
    int32_t length
) {
  (void)env;
  (void)chars;
  (void)length;
  return NULL;
}

static inline const uint16_t *sc_jni_get_string_utf16(
    SwiftComposeJNIEnv env,
    SwiftComposeJString str,
    int32_t *outLength
) {
  (void)env;
  (void)str;
  if (outLength) *outLength = 0;
  return NULL;
}

static inline void sc_jni_release_string_utf16(
    SwiftComposeJNIEnv env,
    SwiftComposeJString str,
    const uint16_t *chars
) {
  (void)env;
  (void)str;
  (void)chars;
}
#endif

SwiftComposeRefreshListener *sc_jni_create_refresh_listener(
    SwiftComposeJNIEnv env,
    SwiftComposeJObject runnable
);
void sc_jni_invoke_refresh_listener(SwiftComposeRefreshListener *listener);
void sc_jni_destroy_refresh_listener(
    SwiftComposeJNIEnv env,
    SwiftComposeRefreshListener *listener
);
