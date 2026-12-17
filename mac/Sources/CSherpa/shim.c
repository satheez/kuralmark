#include "kuralmark_shim.h"
#include "sherpa_c_api.h"

#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef const SherpaOnnxOfflineTts *(*CreateFn)(const SherpaOnnxOfflineTtsConfig *);
typedef void (*DestroyFn)(const SherpaOnnxOfflineTts *);
typedef int32_t (*SampleRateFn)(const SherpaOnnxOfflineTts *);
typedef const SherpaOnnxGeneratedAudio *(*GenerateFn)(const SherpaOnnxOfflineTts *, const char *, int32_t, float);
typedef void (*DestroyAudioFn)(const SherpaOnnxGeneratedAudio *);

static void *library = NULL;
static CreateFn create_fn = NULL;
static DestroyFn destroy_fn = NULL;
static SampleRateFn sample_rate_fn = NULL;
static GenerateFn generate_fn = NULL;
static DestroyAudioFn destroy_audio_fn = NULL;

int kt_load(const char *path, char *error, int error_length) {
  if (library != NULL) return 1;
  void *handle = dlopen(path, RTLD_NOW | RTLD_LOCAL);
  if (handle == NULL) {
    if (error != NULL && error_length > 0) snprintf(error, (size_t)error_length, "%s", dlerror());
    return 0;
  }
  create_fn = (CreateFn)dlsym(handle, "SherpaOnnxCreateOfflineTts");
  destroy_fn = (DestroyFn)dlsym(handle, "SherpaOnnxDestroyOfflineTts");
  sample_rate_fn = (SampleRateFn)dlsym(handle, "SherpaOnnxOfflineTtsSampleRate");
  generate_fn = (GenerateFn)dlsym(handle, "SherpaOnnxOfflineTtsGenerate");
  destroy_audio_fn = (DestroyAudioFn)dlsym(handle, "SherpaOnnxDestroyOfflineTtsGeneratedAudio");
  if (!create_fn || !destroy_fn || !sample_rate_fn || !generate_fn || !destroy_audio_fn) {
    if (error != NULL && error_length > 0)
      snprintf(error, (size_t)error_length, "The engine library is missing a function Kuralmark needs.");
    dlclose(handle);
    create_fn = NULL;
    return 0;
  }
  library = handle;
  return 1;
}

KTVoice *kt_create(const char *model, const char *tokens, const char *data_dir, float noise_scale,
                   float noise_scale_w, float length_scale, int32_t threads) {
  if (library == NULL) return NULL;
  SherpaOnnxOfflineTtsConfig config;
  memset(&config, 0, sizeof(config));
  config.model.vits.model = model;
  config.model.vits.lexicon = "";
  config.model.vits.tokens = tokens;
  config.model.vits.data_dir = data_dir;
  config.model.vits.dict_dir = "";
  config.model.vits.noise_scale = noise_scale;
  config.model.vits.noise_scale_w = noise_scale_w;
  config.model.vits.length_scale = length_scale;
  config.model.num_threads = threads > 0 ? threads : 1;
  config.model.debug = 0;
  config.model.provider = "cpu";
  config.rule_fsts = "";
  config.rule_fars = "";
  config.max_num_sentences = 1;
  config.silence_scale = 0.2f;
  return (KTVoice *)create_fn(&config);
}

int32_t kt_sample_rate(const KTVoice *voice) {
  if (library == NULL || voice == NULL) return 0;
  return sample_rate_fn((const SherpaOnnxOfflineTts *)voice);
}

int32_t kt_generate(const KTVoice *voice, const char *text, int32_t speaker, float speed, float **samples) {
  *samples = NULL;
  if (library == NULL || voice == NULL) return -1;
  const SherpaOnnxGeneratedAudio *audio = generate_fn((const SherpaOnnxOfflineTts *)voice, text, speaker, speed);
  if (audio == NULL) return -1;
  int32_t n = audio->n;
  if (n > 0 && audio->samples != NULL) {
    float *copy = (float *)malloc(sizeof(float) * (size_t)n);
    if (copy == NULL) {
      destroy_audio_fn(audio);
      return -1;
    }
    memcpy(copy, audio->samples, sizeof(float) * (size_t)n);
    *samples = copy;
  } else {
    n = 0;
  }
  destroy_audio_fn(audio);
  return n;
}

void kt_free_samples(float *samples) { free(samples); }

void kt_destroy(KTVoice *voice) {
  if (library != NULL && voice != NULL) destroy_fn((const SherpaOnnxOfflineTts *)voice);
}
