#include "CSwiftComposeAndroid.h"

#include <stdlib.h>

#if defined(__ANDROID__)
struct SwiftComposeRefreshListener {
  JavaVM *vm;
  jobject runnableGlobalRef;
  jmethodID runMethod;
};

SwiftComposeRefreshListener *sc_jni_create_refresh_listener(
    SwiftComposeJNIEnv env,
    SwiftComposeJObject runnable
) {
  if (!env || !runnable) return NULL;
  JavaVM *vm = NULL;
  if ((*env)->GetJavaVM(env, &vm) != JNI_OK || !vm) return NULL;

  jclass runnableClass = (*env)->GetObjectClass(env, runnable);
  if (!runnableClass) return NULL;
  jmethodID runMethod = (*env)->GetMethodID(env, runnableClass, "run", "()V");
  (*env)->DeleteLocalRef(env, runnableClass);
  if (!runMethod) {
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    return NULL;
  }

  jobject globalRef = (*env)->NewGlobalRef(env, runnable);
  if (!globalRef) return NULL;

  SwiftComposeRefreshListener *listener =
      (SwiftComposeRefreshListener *)malloc(sizeof(SwiftComposeRefreshListener));
  if (!listener) {
    (*env)->DeleteGlobalRef(env, globalRef);
    return NULL;
  }
  listener->vm = vm;
  listener->runnableGlobalRef = globalRef;
  listener->runMethod = runMethod;
  return listener;
}

void sc_jni_invoke_refresh_listener(SwiftComposeRefreshListener *listener) {
  if (!listener || !listener->vm || !listener->runnableGlobalRef || !listener->runMethod) {
    return;
  }
  JNIEnv *env = NULL;
  int didAttach = 0;
  jint envStatus = (*listener->vm)->GetEnv(listener->vm, (void **)&env, JNI_VERSION_1_6);
  if (envStatus == JNI_EDETACHED) {
    if ((*listener->vm)->AttachCurrentThread(listener->vm, &env, NULL) != JNI_OK || !env) {
      return;
    }
    didAttach = 1;
  } else if (envStatus != JNI_OK || !env) {
    return;
  }

  (*env)->CallVoidMethod(env, listener->runnableGlobalRef, listener->runMethod);
  if ((*env)->ExceptionCheck(env)) {
    (*env)->ExceptionClear(env);
  }
  if (didAttach) {
    (*listener->vm)->DetachCurrentThread(listener->vm);
  }
}

void sc_jni_destroy_refresh_listener(
    SwiftComposeJNIEnv env,
    SwiftComposeRefreshListener *listener
) {
  if (!listener) return;
  if (listener->runnableGlobalRef) {
    if (env) {
      (*env)->DeleteGlobalRef(env, listener->runnableGlobalRef);
    } else if (listener->vm) {
      JNIEnv *attachedEnv = NULL;
      int didAttach = 0;
      jint status = (*listener->vm)->GetEnv(listener->vm, (void **)&attachedEnv, JNI_VERSION_1_6);
      if (status == JNI_EDETACHED) {
        if ((*listener->vm)->AttachCurrentThread(listener->vm, &attachedEnv, NULL) == JNI_OK && attachedEnv) {
          didAttach = 1;
        }
      }
      if (attachedEnv) {
        (*attachedEnv)->DeleteGlobalRef(attachedEnv, listener->runnableGlobalRef);
      }
      if (didAttach) {
        (*listener->vm)->DetachCurrentThread(listener->vm);
      }
    }
  }
  free(listener);
}
#else
SwiftComposeRefreshListener *sc_jni_create_refresh_listener(
    SwiftComposeJNIEnv env,
    SwiftComposeJObject runnable
) {
  (void)env;
  (void)runnable;
  return NULL;
}

void sc_jni_invoke_refresh_listener(SwiftComposeRefreshListener *listener) {
  (void)listener;
}

void sc_jni_destroy_refresh_listener(
    SwiftComposeJNIEnv env,
    SwiftComposeRefreshListener *listener
) {
  (void)env;
  (void)listener;
}
#endif
