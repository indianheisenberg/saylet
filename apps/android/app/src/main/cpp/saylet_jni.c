/* Core.kt's native side: core/include/saylet_core.h. Text crosses as UTF-8 byte arrays, because JNI's own strings
 * can't carry emoji and other rare characters unchanged. */
#include <jni.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include "saylet_core.h"

#define FN(type, name) JNIEXPORT type JNICALL Java_app_saylet_Core_##name
#define ENGINE ((saylet_engine *)(intptr_t)engine)
#define SESSION ((saylet_session *)(intptr_t)session)
#define HISTORY ((saylet_history *)(intptr_t)history)

static char *take(JNIEnv *env, jbyteArray a) {
    jsize n = a ? (*env)->GetArrayLength(env, a) : 0;
    char *s = malloc((size_t)n + 1);
    if (!s) abort();
    if (n) (*env)->GetByteArrayRegion(env, a, 0, n, (jbyte *)s);
    s[n] = 0;
    return s;
}

static jbyteArray give(JNIEnv *env, char *s) {
    jsize n = (jsize)strlen(s);
    jbyteArray a = (*env)->NewByteArray(env, n);
    if (a) (*env)->SetByteArrayRegion(env, a, 0, n, (const jbyte *)s);
    saylet_string_free(s);
    return a;
}

FN(jlong, open)(JNIEnv *env, jclass c, jbyteArray dir, jint threads) {
    (void)c;
    char *d = take(env, dir);
    saylet_engine *e = saylet_engine_new(d, (uint32_t)threads);
    free(d);
    return (jlong)(intptr_t)e;
}

FN(jbyteArray, languages)(JNIEnv *env, jclass c) {
    (void)c;
    return give(env, saylet_languages());
}

FN(jbyteArray, missing)(JNIEnv *env, jclass c, jlong engine, jbyteArray langs) {
    (void)c;
    char *l = take(env, langs);
    char *r = saylet_missing(ENGINE, l);
    free(l);
    return give(env, r);
}

FN(jbyteArray, install)(JNIEnv *env, jclass c, jlong engine, jbyteArray name, jbyteArray path) {
    (void)c;
    char *n = take(env, name), *p = take(env, path);
    char *r = saylet_install(ENGINE, n, p);
    free(n);
    free(p);
    return give(env, r);
}

FN(jbyteArray, prepare)(JNIEnv *env, jclass c, jlong engine, jbyteArray langs) {
    (void)c;
    char *l = take(env, langs);
    char *r = saylet_prepare(ENGINE, l);
    free(l);
    return give(env, r);
}

FN(jlong, begin)(JNIEnv *env, jclass c, jlong engine, jbyteArray langs, jbyteArray dictionary, jint flags) {
    (void)c;
    char *l = take(env, langs), *d = take(env, dictionary);
    saylet_session *s = saylet_session_begin(ENGINE, l, d, (uint32_t)flags);
    free(l);
    free(d);
    return (jlong)(intptr_t)s;
}

/* At most PUSH_MAX samples at a time. */
#define PUSH_MAX 4096
FN(void, push)(JNIEnv *env, jclass c, jlong session, jshortArray pcm, jint n) {
    (void)c;
    jshort in[PUSH_MAX];
    float f[PUSH_MAX];
    if (n < 0 || n > PUSH_MAX) return;
    (*env)->GetShortArrayRegion(env, pcm, 0, n, in);
    if ((*env)->ExceptionCheck(env)) return;
    for (jint i = 0; i < n; i++) f[i] = (float)in[i] / 32768.0f;
    saylet_session_push(SESSION, f, (size_t)n);
}

FN(jbyteArray, finish)(JNIEnv *env, jclass c, jlong session) {
    (void)c;
    return give(env, saylet_session_finish(SESSION));
}

FN(void, end)(JNIEnv *env, jclass c, jlong session) {
    (void)env, (void)c;
    saylet_session_free(SESSION);
}

FN(jlong, historyOpen)(JNIEnv *env, jclass c, jbyteArray path) {
    (void)c;
    char *p = take(env, path);
    saylet_history *h = saylet_history_open(p);
    free(p);
    return (jlong)(intptr_t)h;
}

FN(jbyteArray, historyAdd)(JNIEnv *env, jclass c, jlong history, jbyteArray text, jbyteArray lang, jbyteArray app, jlong ms) {
    (void)c;
    char *t = take(env, text), *l = take(env, lang), *a = take(env, app);
    char *r = saylet_history_add(HISTORY, t, l, a, (uint64_t)ms);
    free(t);
    free(l);
    free(a);
    return give(env, r);
}

FN(jbyteArray, historyList)(JNIEnv *env, jclass c, jlong history, jbyteArray query, jint limit) {
    (void)c;
    char *q = take(env, query);
    char *r = saylet_history_list(HISTORY, q, 0, (size_t)limit);
    free(q);
    return give(env, r);
}

FN(jbyteArray, historyDelete)(JNIEnv *env, jclass c, jlong history, jlong id) {
    (void)c;
    return give(env, saylet_history_delete(HISTORY, (uint64_t)id));
}

FN(jbyteArray, historyClear)(JNIEnv *env, jclass c, jlong history) {
    (void)c;
    return give(env, saylet_history_prune(HISTORY, 0));
}

FN(jbyteArray, historyStats)(JNIEnv *env, jclass c, jlong history, jint offset) {
    (void)c;
    return give(env, saylet_history_stats(HISTORY, offset));
}

FN(jbyteArray, updateFind)(JNIEnv *env, jclass c, jbyteArray release, jbyteArray asset, jbyteArray version) {
    (void)c;
    char *r = take(env, release), *a = take(env, asset), *v = take(env, version);
    char *found = saylet_update_find(r, a, v);
    free(r);
    free(a);
    free(v);
    return give(env, found);
}

FN(jbyteArray, updateVerify)(JNIEnv *env, jclass c, jbyteArray path, jbyteArray signature) {
    (void)c;
    char *p = take(env, path), *s = take(env, signature);
    char *r = saylet_update_verify(p, s);
    free(p);
    free(s);
    return give(env, r);
}
