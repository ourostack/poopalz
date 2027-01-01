// Passes a message from Java through one of the doors in PagesDoor. Each door has a file of its own beside this one.
#include <jni.h>
#include <stdint.h>

static jbyteArray ask(JNIEnv *env, jbyteArray message, uint8_t *(*room)(int32_t), int32_t (*on)(int32_t), uint8_t *(*reply)(void)) {
    jsize count = (*env)->GetArrayLength(env, message);
    (*env)->GetByteArrayRegion(env, message, 0, count, (jbyte *)room(count));
    int32_t n = on(count);
    if (n < 0) return 0;
    jbyteArray answer = (*env)->NewByteArray(env, n);
    if (answer) (*env)->SetByteArrayRegion(env, answer, 0, n, (const jbyte *)reply());
    return answer;
}
