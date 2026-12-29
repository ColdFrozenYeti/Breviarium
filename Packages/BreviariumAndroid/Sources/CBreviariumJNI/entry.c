// The entry points of com.epavone.breviarium.Engine (Engine.kt). Texts cross as UTF-8 byte
// arrays: JNI's own strings use a modified UTF-8.
#ifdef __ANDROID__
#include <android/asset_manager_jni.h>
#include <jni.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// BreviariumJNI/Exports.swift
extern char *breviarium_load(const uint8_t *bytes, intptr_t count);
extern char *breviarium_hour(int32_t year, int32_t month, int32_t day, int32_t hour);
extern int32_t breviarium_sweep_count(void);
extern char *breviarium_sweep_line(int32_t index);

static jbyteArray take(JNIEnv *env, char *text) {
    if (text == NULL) return NULL;
    jsize length = (jsize)strlen(text);
    jbyteArray array = (*env)->NewByteArray(env, length);
    if (array != NULL) (*env)->SetByteArrayRegion(env, array, 0, length, (const jbyte *)text);
    free(text);
    return array;
}

// The data file is read here and not in Kotlin, because it is 15 MB and Android limits
// how much an app's Java objects may hold, on some devices to little more than that.
JNIEXPORT jbyteArray JNICALL
Java_com_epavone_breviarium_Engine_load(JNIEnv *env, jobject self, jobject assets, jstring name) {
    const char *path = (*env)->GetStringUTFChars(env, name, NULL);
    if (path == NULL) return NULL; // an OutOfMemoryError is pending
    AAsset *asset = AAssetManager_open(AAssetManager_fromJava(env, assets), path, AASSET_MODE_BUFFER);
    (*env)->ReleaseStringUTFChars(env, name, path);
    if (asset == NULL) return take(env, strdup("the file is missing"));
    const void *bytes = AAsset_getBuffer(asset);
    char *failure = bytes == NULL
        ? strdup("the file could not be read")
        : breviarium_load(bytes, (intptr_t)AAsset_getLength64(asset));
    AAsset_close(asset);
    return take(env, failure);
}

JNIEXPORT jbyteArray JNICALL
Java_com_epavone_breviarium_Engine_hour(JNIEnv *env, jobject self, jint year, jint month, jint day, jint hour) {
    return take(env, breviarium_hour(year, month, day, hour));
}

JNIEXPORT jint JNICALL
Java_com_epavone_breviarium_Engine_sweepCount(JNIEnv *env, jobject self) {
    return breviarium_sweep_count();
}

JNIEXPORT jbyteArray JNICALL
Java_com_epavone_breviarium_Engine_sweepLine(JNIEnv *env, jobject self, jint index) {
    return take(env, breviarium_sweep_line(index));
}
#endif
