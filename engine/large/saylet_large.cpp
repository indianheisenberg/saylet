#include "saylet_large.h"

#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "whisper.h"

void *saylet_large_load(const char *path) {
    whisper_log_set([](ggml_log_level, const char *, void *) {}, nullptr);
    whisper_context_params p = whisper_context_default_params();
    p.flash_attn = true;
    return whisper_init_from_file_with_params(path, p);
}

char *saylet_large_run(void *model, const float *pcm, int n, int threads) {
    auto *ctx = static_cast<whisper_context *>(model);
    if (ctx == nullptr) return nullptr;
    // whisper leaves out what is shorter than a second
    std::vector<float> audio(pcm, pcm + n);
    if (audio.size() < 16000 + 1600) audio.resize(16000 + 1600, 0.0f);

    whisper_full_params p = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    p.language = "en"; // the model writes Hindi in Latin letters only when told it is English
    p.n_threads = threads;
    p.no_timestamps = true;
    p.no_context = true;
    // It would always listen for 30 seconds. Hearing what was said and 5 seconds more gives the same text in a quarter
    // of the time; with only 1 second more, short sentences came out wrong.
    p.audio_ctx = static_cast<int>(std::min<size_t>(1500, audio.size() / 320 + 256));
    p.suppress_blank = true;
    p.suppress_nst = true;
    p.print_progress = p.print_realtime = p.print_special = p.print_timestamps = false;
    if (whisper_full(ctx, p, audio.data(), static_cast<int>(audio.size())) != 0) return nullptr;
    std::string text;
    for (int i = 0; i < whisper_full_n_segments(ctx); i++) text += whisper_full_get_segment_text(ctx, i);
    char *out = static_cast<char *>(std::malloc(text.size() + 1));
    if (out != nullptr) std::memcpy(out, text.c_str(), text.size() + 1);
    return out;
}

void saylet_large_free_text(char *text) { std::free(text); }
void saylet_large_free(void *model) { whisper_free(static_cast<whisper_context *>(model)); }
