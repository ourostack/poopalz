#include "PagesDoorJava.h"
#ifdef __ANDROID__
#include <jni.h>
#include <stdint.h>
uint8_t *pages_room(int32_t count);
int32_t pages_on(int32_t count);
uint8_t *pages_reply(void);
uint8_t *poo_room(int32_t count);
int32_t poo_on(int32_t count);
uint8_t *poo_reply(void);
uint8_t *play_room(int32_t count);
int32_t play_on(int32_t count);
uint8_t *play_reply(void);

static jbyteArray ask(JNIEnv *env, jbyteArray message, uint8_t *(*room)(int32_t), int32_t (*on)(int32_t), uint8_t *(*reply)(void)) {
    jsize count = (*env)->GetArrayLength(env, message);
    (*env)->GetByteArrayRegion(env, message, 0, count, (jbyte *)room(count));
    int32_t n = on(count);
    if (n < 0) return 0;
    jbyteArray answer = (*env)->NewByteArray(env, n);
    if (answer) (*env)->SetByteArrayRegion(env, answer, 0, n, (const jbyte *)reply());
    return answer;
}

JNIEXPORT jbyteArray JNICALL Java_com_poopalz_pages_SwiftBrain_on(JNIEnv *env, jclass c, jbyteArray message) {
    return ask(env, message, pages_room, pages_on, pages_reply);
}

JNIEXPORT jbyteArray JNICALL Java_com_poopalz_pages_PooDoor_on(JNIEnv *env, jclass c, jbyteArray message) {
    return ask(env, message, poo_room, poo_on, poo_reply);
}

JNIEXPORT jbyteArray JNICALL Java_com_poopalz_pages_ThrowingDoor_play(JNIEnv *env, jclass c, jbyteArray message) {
    return ask(env, message, play_room, play_on, play_reply);
}
#endif
