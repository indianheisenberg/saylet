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

/* {"languages":[{"code":"en","name":"English","file":"en-ru-uk.tzf.gz"},...]} */
char *saylet_languages(void);

/* langs, here and below: comma-separated codes ("en" or "en,hi").
 * {"files":[{"name":"...","bytes":123,"url":"https://..."},...]}: what is still to download for langs. */
char *saylet_missing(const saylet_engine *e, const char *langs);
/* Checks a downloaded file (by its name above) against its known hash and unpacks it into models_dir. {} */
char *saylet_install(const saylet_engine *e, const char *name, const char *gz_path);
/* Loads the models of langs ahead of the first dictation, and lets go of others. {} */
char *saylet_prepare(const saylet_engine *e, const char *langs);

#define SAYLET_REMOVE_FILLERS 1 /* um, uh (English) */
#define SAYLET_SPOKEN_BREAKS 2  /* "new line", "new paragraph" (English) */
/* pcm: mono, 16 kHz, [-1, 1]. With several langs the spoken one is detected. dictionary: one entry per line, a
 * word to recognize ("Saylet") or a replacement ("my email => me@example.com"); may be NULL.
 * {"text":"...","lang":"en"}; text is "" when nothing was said. */
char *saylet_transcribe(const saylet_engine *e, const float *pcm, size_t n, const char *langs, const char *dictionary,
                        uint32_t flags);

#ifdef __cplusplus
}
#endif
#endif
