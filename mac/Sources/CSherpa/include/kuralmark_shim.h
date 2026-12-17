// A small bridge to the sherpa-onnx engine library. Kuralmark downloads the library on first launch,
// so it is opened at run time (dlopen) rather than linked when the app is built.

#ifndef KURALMARK_SHIM_H_
#define KURALMARK_SHIM_H_

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct KTVoice KTVoice;

/// Opens the engine library at `path`. Returns 1 when it's ready, 0 with a reason in `error`.
int kt_load(const char *path, char *error, int error_length);

/// Loads a Piper voice. Returns NULL when the engine isn't loaded or the voice files can't be read.
KTVoice *kt_create(const char *model, const char *tokens, const char *data_dir, float noise_scale,
                   float noise_scale_w, float length_scale, int32_t threads);

int32_t kt_sample_rate(const KTVoice *voice);

/// Speaks `text` (UTF-8). On success returns the number of samples and sets `*samples` to a buffer
/// that the caller frees with kt_free_samples. Returns -1 on failure.
int32_t kt_generate(const KTVoice *voice, const char *text, int32_t speaker, float speed, float **samples);

void kt_free_samples(float *samples);

void kt_destroy(KTVoice *voice);

#ifdef __cplusplus
}
#endif

#endif  // KURALMARK_SHIM_H_
