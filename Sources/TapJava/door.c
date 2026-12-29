#include "TapJava.h"
#ifdef __ANDROID__
#define _GNU_SOURCE
#include <jni.h>
#include <sched.h>
#include <stdint.h>
int32_t tap_on(const uint8_t *message, int32_t count);
const uint8_t *tap_reply(void);
int32_t tap_saving(void);
int32_t tap_saves(void);

JNIEXPORT jbyteArray JNICALL Java_com_poopalz_speed_SwiftBrain_on(JNIEnv *env, jclass c, jbyteArray message) {
    jbyte *bytes = (*env)->GetByteArrayElements(env, message, 0);
    int32_t n = tap_on((const uint8_t *)bytes, (*env)->GetArrayLength(env, message));
    (*env)->ReleaseByteArrayElements(env, message, bytes, JNI_ABORT);
    jbyteArray reply = (*env)->NewByteArray(env, n);
    if (reply) (*env)->SetByteArrayRegion(env, reply, 0, n, (const jbyte *)tap_reply());
    return reply;
}
JNIEXPORT jboolean JNICALL Java_com_poopalz_speed_SwiftBrain_saving(JNIEnv *env, jclass c) { return tap_saving() != 0; }
JNIEXPORT jint JNICALL Java_com_poopalz_speed_SwiftBrain_saves(JNIEnv *env, jclass c) { return tap_saves(); }
JNIEXPORT jint JNICALL Java_com_poopalz_speed_SwiftBrain_core(JNIEnv *env, jclass c) { return sched_getcpu(); }
#endif
