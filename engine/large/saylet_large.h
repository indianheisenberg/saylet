#pragma once
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
/* NULL when the file can't be loaded. */
void *saylet_large_load(const char *path);
/* pcm: mono, 16 kHz. The text (free it with saylet_large_free_text),
 * or NULL on failure. One call at a time. */
char *saylet_large_run(void *model, const float *pcm, int n, int threads);
void saylet_large_free_text(char *text);
void saylet_large_free(void *model);
#ifdef __cplusplus
}
#endif
