#include "CSwiftUIAndroid.h"

#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <unistd.h>

#if defined(__ANDROID__)
#include <android/looper.h>
#include <android/native_window_jni.h>

extern int _dispatch_get_main_queue_handle_4CF(void);
extern void _dispatch_main_queue_callback_4CF(void *msg);

static pthread_once_t g_main_queue_looper_once = PTHREAD_ONCE_INIT;

static int swiftui_android_main_queue_looper_cb(int fd, int events, void *data) {
  (void)events;
  (void)data;
  uint64_t val = 0;
  while (read(fd, &val, sizeof(val)) > 0) {
  }
  _dispatch_main_queue_callback_4CF(NULL);
  return 1;
}

static void swiftui_android_install_main_queue_looper_once(void) {
  ALooper *looper = ALooper_forThread();
  int fd = _dispatch_get_main_queue_handle_4CF();
  if (!looper || fd < 0) return;
  ALooper_addFd(
      looper, fd, ALOOPER_POLL_CALLBACK, ALOOPER_EVENT_INPUT,
      swiftui_android_main_queue_looper_cb, NULL);
}
#endif

struct SwiftUIAndroidBridge {
  _Atomic int refcount;
  pthread_mutex_t lock;
  JavaVM *vm;
  jobject hostGlobalRef;
  jmethodID scheduleAsyncRenderMethod;
  jmethodID openURLMethod;
  jmethodID setOrientationMethod;
  jmethodID setSystemBarsHiddenMethod;
  jmethodID hideSoftKeyboardMethod;
  bool alive;
};

SwiftUIAndroidBridge *swiftui_android_bridge_create(JNIEnv *env, jobject host) {
  if (!env || !host) return NULL;
#if defined(__ANDROID__)
  pthread_once(&g_main_queue_looper_once, swiftui_android_install_main_queue_looper_once);
#endif
  JavaVM *vm = NULL;
  if ((*env)->GetJavaVM(env, &vm) != JNI_OK || !vm) return NULL;

  jobject globalHost = (*env)->NewGlobalRef(env, host);
  if (!globalHost) return NULL;

  jclass hostClass = (*env)->GetObjectClass(env, host);
  jmethodID scheduleMethod = NULL;
  jmethodID openURLMethod = NULL;
  jmethodID setOrientationMethod = NULL;
  jmethodID setSystemBarsHiddenMethod = NULL;
  jmethodID hideSoftKeyboardMethod = NULL;
  if (hostClass) {
    scheduleMethod = (*env)->GetMethodID(env, hostClass, "scheduleAsyncRender", "()V");
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      scheduleMethod = NULL;
    }
    openURLMethod = (*env)->GetMethodID(env, hostClass, "openURL", "(Ljava/lang/String;)V");
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      openURLMethod = NULL;
    }
    setOrientationMethod = (*env)->GetMethodID(env, hostClass, "setOrientation", "(I)V");
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      setOrientationMethod = NULL;
    }
    setSystemBarsHiddenMethod = (*env)->GetMethodID(env, hostClass, "setSystemBarsHidden", "(Z)V");
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      setSystemBarsHiddenMethod = NULL;
    }
    hideSoftKeyboardMethod = (*env)->GetMethodID(env, hostClass, "hideSoftKeyboard", "()V");
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
      hideSoftKeyboardMethod = NULL;
    }
    (*env)->DeleteLocalRef(env, hostClass);
  }

  SwiftUIAndroidBridge *bridge = (SwiftUIAndroidBridge *)calloc(1, sizeof(SwiftUIAndroidBridge));
  if (!bridge) {
    (*env)->DeleteGlobalRef(env, globalHost);
    return NULL;
  }
  atomic_init(&bridge->refcount, 1);
  pthread_mutex_init(&bridge->lock, NULL);
  bridge->vm = vm;
  bridge->hostGlobalRef = globalHost;
  bridge->scheduleAsyncRenderMethod = scheduleMethod;
  bridge->openURLMethod = openURLMethod;
  bridge->setOrientationMethod = setOrientationMethod;
  bridge->setSystemBarsHiddenMethod = setSystemBarsHiddenMethod;
  bridge->hideSoftKeyboardMethod = hideSoftKeyboardMethod;
  bridge->alive = true;
  return bridge;
}

void swiftui_android_bridge_retain(SwiftUIAndroidBridge *bridge) {
  if (!bridge) return;
  atomic_fetch_add_explicit(&bridge->refcount, 1, memory_order_relaxed);
}

void swiftui_android_bridge_release(SwiftUIAndroidBridge *bridge) {
  if (!bridge) return;
  if (atomic_fetch_sub_explicit(&bridge->refcount, 1, memory_order_acq_rel) == 1) {
    pthread_mutex_destroy(&bridge->lock);
    free(bridge);
  }
}

void swiftui_android_bridge_destroy(JNIEnv *env, SwiftUIAndroidBridge *bridge) {
  if (!bridge) return;
  pthread_mutex_lock(&bridge->lock);
  bridge->alive = false;
  jobject ref = bridge->hostGlobalRef;
  bridge->hostGlobalRef = NULL;
  bridge->scheduleAsyncRenderMethod = NULL;
  bridge->openURLMethod = NULL;
  bridge->setOrientationMethod = NULL;
  bridge->setSystemBarsHiddenMethod = NULL;
  bridge->hideSoftKeyboardMethod = NULL;
  pthread_mutex_unlock(&bridge->lock);

  if (env && ref) {
    (*env)->DeleteGlobalRef(env, ref);
  }
  swiftui_android_bridge_release(bridge);
}

static bool attach_env(JavaVM *vm, JNIEnv **outEnv, bool *outDidAttach) {
  *outEnv = NULL;
  *outDidAttach = false;
  if (!vm) return false;
  jint status = (*vm)->GetEnv(vm, (void **)outEnv, JNI_VERSION_1_6);
  if (status == JNI_OK && *outEnv) return true;
  if (status == JNI_EDETACHED) {
    if ((*vm)->AttachCurrentThread(vm, outEnv, NULL) == JNI_OK && *outEnv) {
      *outDidAttach = true;
      return true;
    }
  }
  return false;
}

void swiftui_android_bridge_schedule_render(SwiftUIAndroidBridge *bridge) {
  if (!bridge) return;
  pthread_mutex_lock(&bridge->lock);
  if (!bridge->alive || !bridge->vm || !bridge->hostGlobalRef || !bridge->scheduleAsyncRenderMethod) {
    pthread_mutex_unlock(&bridge->lock);
    return;
  }
  JavaVM *vm = bridge->vm;
  jobject host = bridge->hostGlobalRef;
  jmethodID method = bridge->scheduleAsyncRenderMethod;

  JNIEnv *env = NULL;
  bool didAttach = false;
  if (attach_env(vm, &env, &didAttach)) {
    (*env)->CallVoidMethod(env, host, method);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    }
    if (didAttach) {
      (*vm)->DetachCurrentThread(vm);
    }
  }
  pthread_mutex_unlock(&bridge->lock);
}

void swiftui_android_bridge_open_url(SwiftUIAndroidBridge *bridge, const char *url) {
  if (!bridge || !url) return;
  pthread_mutex_lock(&bridge->lock);
  if (!bridge->alive || !bridge->vm || !bridge->hostGlobalRef || !bridge->openURLMethod) {
    pthread_mutex_unlock(&bridge->lock);
    return;
  }
  JavaVM *vm = bridge->vm;
  jobject host = bridge->hostGlobalRef;
  jmethodID method = bridge->openURLMethod;

  JNIEnv *env = NULL;
  bool didAttach = false;
  if (attach_env(vm, &env, &didAttach)) {
    jstring jUrl = (*env)->NewStringUTF(env, url);
    if (jUrl) {
      (*env)->CallVoidMethod(env, host, method, jUrl);
      (*env)->DeleteLocalRef(env, jUrl);
      if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
      }
    }
    if (didAttach) {
      (*vm)->DetachCurrentThread(vm);
    }
  }
  pthread_mutex_unlock(&bridge->lock);
}

void swiftui_android_bridge_set_orientation(SwiftUIAndroidBridge *bridge, jint mode) {
  if (!bridge) return;
  pthread_mutex_lock(&bridge->lock);
  if (!bridge->alive || !bridge->vm || !bridge->hostGlobalRef || !bridge->setOrientationMethod) {
    pthread_mutex_unlock(&bridge->lock);
    return;
  }
  JavaVM *vm = bridge->vm;
  jobject host = bridge->hostGlobalRef;
  jmethodID method = bridge->setOrientationMethod;

  JNIEnv *env = NULL;
  bool didAttach = false;
  if (attach_env(vm, &env, &didAttach)) {
    (*env)->CallVoidMethod(env, host, method, mode);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    }
    if (didAttach) {
      (*vm)->DetachCurrentThread(vm);
    }
  }
  pthread_mutex_unlock(&bridge->lock);
}

void swiftui_android_bridge_set_system_bars_hidden(SwiftUIAndroidBridge *bridge, jboolean hidden) {
  if (!bridge) return;
  pthread_mutex_lock(&bridge->lock);
  if (!bridge->alive || !bridge->vm || !bridge->hostGlobalRef || !bridge->setSystemBarsHiddenMethod) {
    pthread_mutex_unlock(&bridge->lock);
    return;
  }
  JavaVM *vm = bridge->vm;
  jobject host = bridge->hostGlobalRef;
  jmethodID method = bridge->setSystemBarsHiddenMethod;

  JNIEnv *env = NULL;
  bool didAttach = false;
  if (attach_env(vm, &env, &didAttach)) {
    (*env)->CallVoidMethod(env, host, method, hidden);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    }
    if (didAttach) {
      (*vm)->DetachCurrentThread(vm);
    }
  }
  pthread_mutex_unlock(&bridge->lock);
}

void swiftui_android_bridge_hide_keyboard(SwiftUIAndroidBridge *bridge) {
  if (!bridge) return;
  pthread_mutex_lock(&bridge->lock);
  if (!bridge->alive || !bridge->vm || !bridge->hostGlobalRef || !bridge->hideSoftKeyboardMethod) {
    pthread_mutex_unlock(&bridge->lock);
    return;
  }
  JavaVM *vm = bridge->vm;
  jobject host = bridge->hostGlobalRef;
  jmethodID method = bridge->hideSoftKeyboardMethod;

  JNIEnv *env = NULL;
  bool didAttach = false;
  if (attach_env(vm, &env, &didAttach)) {
    (*env)->CallVoidMethod(env, host, method);
    if ((*env)->ExceptionCheck(env)) {
      (*env)->ExceptionClear(env);
    }
    if (didAttach) {
      (*vm)->DetachCurrentThread(vm);
    }
  }
  pthread_mutex_unlock(&bridge->lock);
}

uint64_t swiftui_android_window_from_surface(JNIEnv *env, jobject surface) {
#if defined(__ANDROID__)
  if (!env || !surface) return 0;
  ANativeWindow *win = ANativeWindow_fromSurface(env, surface);
  return (uint64_t)(uintptr_t)win;
#else
  (void)env;
  (void)surface;
  return 0;
#endif
}
