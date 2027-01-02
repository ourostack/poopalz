#ifdef __ANDROID__
#include "ask.h"
uint8_t *poo_room(int32_t count);
int32_t poo_on(int32_t count);
uint8_t *poo_reply(void);

JNIEXPORT jbyteArray JNICALL Java_com_poopalz_pages_PooDoor_on(JNIEnv *env, jclass c, jbyteArray message) {
    return ask(env, message, poo_room, poo_on, poo_reply);
}
#endif
