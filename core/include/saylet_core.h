/* Saylet's shared core. Functions that return char* answer with a JSON object owned by the caller (free it with
 * saylet_string_free); on failure it is {"error": "..."}. Strings are UTF-8. An engine may be used from several
 * threads. Transcribing takes a while: call it off the UI thread, on a thread of high priority. */
#ifndef SAYLET_CORE_H
#define SAYLET_CORE_H
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct saylet_engine saylet_engine;

/* models_dir: a folder for the model files (made when needed). threads: the number of performance cores. */
saylet_engine *saylet_engine_new(const char *models_dir, uint32_t threads);
void saylet_engine_free(saylet_engine *e);
void saylet_string_free(char *s);

/* The languages to show: {"languages":[{"code":"en","name":"English","file":"en-ru-uk.tzf.gz","built_in":true},...]}.
 * The built-in ones come first. Several languages can share a file, so go by built_in and by what the person added,
 * not by which files are there, or languages that they never asked for show up as theirs. */
char *saylet_languages(void);

/* langs, here and below: comma-separated codes ("en" or "en,hi").
 * {"files":[{"name":"...","bytes":123,"url":"https://..."},...]}: what is still to download for langs. */
char *saylet_missing(const saylet_engine *e, const char *langs);
/* Checks a downloaded file (by its name above) against its known hash and unpacks it into models_dir. {} */
char *saylet_install(const saylet_engine *e, const char *name, const char *gz_path);
/* Loads the models of langs ahead of the first dictation, and lets go of others. {} */
char *saylet_prepare(const saylet_engine *e, const char *langs);

/* 1: keep only one language pack in memory (iPhone keyboards). */
void saylet_engine_set_low_memory(const saylet_engine *e, uint32_t on);

/* The optional larger model, for speech that mixes Hindi and English. It always writes Latin letters, and it can be
 * slow: say so before adding it. Only in builds of the core with the feature "large" (see engine/large).
 * status: {"available":true,"installed":false,"file":{"name":"...","bytes":123,"url":"https://..."}}. To add it:
 * download the file, saylet_install it by its name, then saylet_large_use(e, 1), which loads it (seconds) and makes
 * every later dictation in English or Hindi use it. use with 0 frees its memory; remove also deletes the file. */
char *saylet_large_status(const saylet_engine *e);
char *saylet_large_use(const saylet_engine *e, uint32_t on);
char *saylet_large_remove(const saylet_engine *e);

#define SAYLET_REMOVE_FILLERS 1  /* um, uh (English) */
#define SAYLET_SPOKEN_COMMANDS 2 /* "new line", "new paragraph", "scratch that" (English) */
#define SAYLET_LATIN 4           /* Hindi and Marathi in Latin letters: "main theek hoon" */

/* A dictation while it is spoken: sentences are recognized as they come, so the text is ready soon after the end.
 * begin, push as often as audio comes, then finish, which waits for the text; or free without finish to cancel.
 * begin and push return at once (they still copy memory: not for a real-time audio callback).
 * pcm: mono, 16 kHz, [-1, 1]. With several langs the spoken one is detected in the first seconds.
 * dictionary: may be NULL; one entry per line: a word to recognize ("Saylet"), or a replacement
 * ("my email => me@example.com"), which is also how snippets are given; \n in it is a line break.
 * finish: {"text":"...","lang":"en","undo":false}. text is "" when nothing was said. undo: the user only said
 * "scratch that", so take the last dictation back. */
typedef struct saylet_session saylet_session;
saylet_session *saylet_session_begin(const saylet_engine *e, const char *langs, const char *dictionary, uint32_t flags);
void saylet_session_push(const saylet_session *s, const float *pcm, size_t n);
char *saylet_session_finish(const saylet_session *s);
void saylet_session_free(saylet_session *s);

/* The same for a whole recording at once. */
char *saylet_transcribe(const saylet_engine *e, const float *pcm, size_t n, const char *langs, const char *dictionary,
                        uint32_t flags);

/* Past dictations, in one file on the device. Several processes may use the same file. */
typedef struct saylet_history saylet_history;
saylet_history *saylet_history_open(const char *path);
void saylet_history_free(saylet_history *h);
/* app: the name of the app it was typed into, or "". ms: how long was spoken. The entry: {"id":1,
 * "time":<ms since 1970>,"text":"...","lang":"en","app":"Notes","ms":2100} */
char *saylet_history_add(const saylet_history *h, const char *text, const char *lang, const char *app, uint64_t ms);
/* {"entries":[...]}, newest first; query "" for all. */
char *saylet_history_list(const saylet_history *h, const char *query, size_t skip, size_t limit);
char *saylet_history_delete(const saylet_history *h, uint64_t id); /* {} */
/* Deletes what is older than days; 0 deletes everything. {} */
char *saylet_history_prune(const saylet_history *h, uint32_t days);
/* {"words":13400,"wpm":134,"streak":8}, of what is in the history. */
char *saylet_history_stats(const saylet_history *h, int32_t utc_offset_minutes);

/* Updates. The app fetches https://api.github.com/repos/indianheisenberg/saylet/releases/latest and passes the answer
 * here with the name of its own file and its version ("0.1.0"). {} when there is nothing newer, else
 * {"version":"0.2.0","notes":"...","url":"https://...","signature_url":"https://...","bytes":123} */
char *saylet_update_find(const char *release_json, const char *asset, const char *current_version);
/* Checks the downloaded file against the content of its signature file. {} only when it is genuine. */
char *saylet_update_verify(const char *path, const char *signature);

#ifdef __cplusplus
}
#endif
#endif
