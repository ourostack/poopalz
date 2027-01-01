#ifdef __ANDROID__
#include "ask.h"
uint8_t *play_room(int32_t count);
int32_t play_on(int32_t count);
uint8_t *play_reply(void);

JNIEXPORT jbyteArray JNICALL Java_com_poopalz_pages_ThrowingDoor_play(JNIEnv *env, jclass c, jbyteArray message) {
    return ask(env, message, play_room, play_on, play_reply);
}
#endif
