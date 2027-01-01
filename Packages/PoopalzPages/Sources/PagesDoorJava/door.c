#include "PagesDoorJava.h"
#ifdef __ANDROID__
#include "ask.h"
uint8_t *pages_room(int32_t count);
int32_t pages_on(int32_t count);
uint8_t *pages_reply(void);

JNIEXPORT jbyteArray JNICALL Java_com_poopalz_pages_SwiftBrain_on(JNIEnv *env, jclass c, jbyteArray message) {
    return ask(env, message, pages_room, pages_on, pages_reply);
}
#endif
