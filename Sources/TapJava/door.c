#include "TapJava.h"
#ifdef __ANDROID__
#define _GNU_SOURCE
#include <jni.h>
#include <sched.h>
#include <stdint.h>
int32_t tap_on(const uint8_t *message, int32_t count, const uint8_t *bytes, int32_t bytes_count, int32_t beside);
const uint8_t *tap_reply(void);
const uint8_t *tap_beside(void);
int32_t tap_beside_count(void);
int32_t tap_saving(void);
int32_t tap_saves(void);

JNIEXPORT jbyteArray JNICALL Java_com_poopalz_speed_SwiftBrain_on(JNIEnv *env, jclass c, jbyteArray message, jbyteArray file, jboolean beside) {
    jbyte *bytes = (*env)->GetByteArrayElements(env, message, 0);
    jbyte *more = file ? (*env)->GetByteArrayElements(env, file, 0) : 0;
    int32_t n = tap_on((const uint8_t *)bytes, (*env)->GetArrayLength(env, message), (const uint8_t *)more, file ? (*env)->GetArrayLength(env, file) : 0, beside);
    if (more) (*env)->ReleaseByteArrayElements(env, file, more, JNI_ABORT);
    (*env)->ReleaseByteArrayElements(env, message, bytes, JNI_ABORT);
    jbyteArray reply = (*env)->NewByteArray(env, n);
    if (reply) (*env)->SetByteArrayRegion(env, reply, 0, n, (const jbyte *)tap_reply());
    return reply;
}
/* The bytes that go beside the last reply, or null. */
JNIEXPORT jbyteArray JNICALL Java_com_poopalz_speed_SwiftBrain_beside(JNIEnv *env, jclass c) {
    int32_t n = tap_beside_count();
    if (n < 0) return 0;
    jbyteArray out = (*env)->NewByteArray(env, n);
    if (out) (*env)->SetByteArrayRegion(env, out, 0, n, (const jbyte *)tap_beside());
    return out;
}
JNIEXPORT jboolean JNICALL Java_com_poopalz_speed_SwiftBrain_saving(JNIEnv *env, jclass c) { return tap_saving() != 0; }
JNIEXPORT jint JNICALL Java_com_poopalz_speed_SwiftBrain_saves(JNIEnv *env, jclass c) { return tap_saves(); }
JNIEXPORT jint JNICALL Java_com_poopalz_speed_SwiftBrain_core(JNIEnv *env, jclass c) { return sched_getcpu(); }
#endif
