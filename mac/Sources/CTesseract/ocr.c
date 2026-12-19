#include "kuralmark_ocr.h"

#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// The few functions of Tesseract's C API (tesseract/capi.h) that Kuralmark uses.
typedef void *(*CreateFn)(void);
typedef void (*DeleteFn)(void *);
typedef int (*Init3Fn)(void *, const char *, const char *);
typedef int (*SetVariableFn)(void *, const char *, const char *);
typedef void (*SetImageFn)(void *, const unsigned char *, int, int, int, int);
typedef void (*SetResolutionFn)(void *, int);
typedef char *(*GetTextFn)(void *);
typedef void (*DeleteTextFn)(const char *);
typedef void (*ClearFn)(void *);
typedef void (*EndFn)(void *);
typedef const char *(*VersionFn)(void);
typedef void (*SeverityFn)(int);

static void *library = NULL;
static CreateFn create_fn;
static DeleteFn delete_fn;
static Init3Fn init_fn;
static SetVariableFn set_variable_fn;
static SetImageFn set_image_fn;
static SetResolutionFn set_resolution_fn;
static GetTextFn get_text_fn;
static DeleteTextFn delete_text_fn;
static ClearFn clear_fn;
static EndFn end_fn;
static VersionFn version_fn;

int ko_load(const char *path, char *error, int error_length) {
  if (library != NULL) return 1;
  void *handle = dlopen(path, RTLD_NOW | RTLD_LOCAL);
  if (handle == NULL) {
    if (error != NULL && error_length > 0) snprintf(error, (size_t)error_length, "%s", dlerror());
    return 0;
  }
  create_fn = (CreateFn)dlsym(handle, "TessBaseAPICreate");
  delete_fn = (DeleteFn)dlsym(handle, "TessBaseAPIDelete");
  init_fn = (Init3Fn)dlsym(handle, "TessBaseAPIInit3");
  set_variable_fn = (SetVariableFn)dlsym(handle, "TessBaseAPISetVariable");
  set_image_fn = (SetImageFn)dlsym(handle, "TessBaseAPISetImage");
  set_resolution_fn = (SetResolutionFn)dlsym(handle, "TessBaseAPISetSourceResolution");
  get_text_fn = (GetTextFn)dlsym(handle, "TessBaseAPIGetUTF8Text");
  delete_text_fn = (DeleteTextFn)dlsym(handle, "TessDeleteText");
  clear_fn = (ClearFn)dlsym(handle, "TessBaseAPIClear");
  end_fn = (EndFn)dlsym(handle, "TessBaseAPIEnd");
  version_fn = (VersionFn)dlsym(handle, "TessVersion");
  if (!create_fn || !delete_fn || !init_fn || !set_variable_fn || !set_image_fn || !set_resolution_fn ||
      !get_text_fn || !delete_text_fn || !clear_fn || !end_fn || !version_fn) {
    if (error != NULL && error_length > 0)
      snprintf(error, (size_t)error_length, "The text-reading library is missing a function Kuralmark needs.");
    dlclose(handle);
    return 0;
  }
  // Leptonica, inside the library, prints notes about picture formats it wasn't built with. Kuralmark
  // only hands it pixels, so those notes mean nothing here.
  SeverityFn severity_fn = (SeverityFn)dlsym(handle, "setMsgSeverity");
  if (severity_fn != NULL) severity_fn(6);  // L_SEVERITY_NONE
  library = handle;
  return 1;
}

const char *ko_version(void) { return library != NULL ? version_fn() : ""; }

KOReader *ko_create(const char *data_folder, const char *languages) {
  if (library == NULL) return NULL;
  void *api = create_fn();
  if (api == NULL) return NULL;
  if (init_fn(api, data_folder, languages) != 0) {
    delete_fn(api);
    return NULL;
  }
  set_variable_fn(api, "debug_file", "/dev/null");
  return (KOReader *)api;
}

char *ko_read(KOReader *reader, const unsigned char *pixels, int width, int height, int bytes_per_line, int dpi) {
  if (library == NULL || reader == NULL || pixels == NULL || width <= 0 || height <= 0) return NULL;
  set_image_fn(reader, pixels, width, height, 1, bytes_per_line);
  set_resolution_fn(reader, dpi > 0 ? dpi : 300);
  char *text = get_text_fn(reader);
  char *copy = NULL;
  if (text != NULL) {
    copy = strdup(text);
    delete_text_fn(text);
  }
  clear_fn(reader);
  return copy;
}

void ko_free_text(char *text) { free(text); }

void ko_destroy(KOReader *reader) {
  if (library != NULL && reader != NULL) {
    end_fn(reader);
    delete_fn(reader);
  }
}
