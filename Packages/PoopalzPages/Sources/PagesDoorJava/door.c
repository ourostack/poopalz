#include "PagesDoorJava.h"
#ifdef __ANDROID__
#include <jni.h>
#include <stdint.h>
uint8_t *pages_room(int32_t count);
int32_t pages_on(int32_t count);
uint8_t *pages_reply(void);

JNIEXPORT jbyteArray JNICALL Java_com_poopalz_pages_SwiftBrain_on(JNIEnv *env, jclass c, jbyteArray message) {
    jsize count = (*env)->GetArrayLength(env, message);
    (*env)->GetByteArrayRegion(env, message, 0, count, (jbyte *)pages_room(count));
    int32_t n = pages_on(count);
    if (n < 0) return 0;
    jbyteArray reply = (*env)->NewByteArray(env, n);
    if (reply) (*env)->SetByteArrayRegion(env, reply, 0, n, (const jbyte *)pages_reply());
    return reply;
}
#endif
