// A small bridge to the Tesseract text-recognition library that is built into Kuralmark.app
// (mac/scripts/build-tesseract.sh). It is opened at run time (dlopen), like the speech engine, so the
// Swift package builds and tests without it.

#ifndef KURALMARK_OCR_H_
#define KURALMARK_OCR_H_

#ifdef __cplusplus
extern "C" {
#endif

typedef struct KOReader KOReader;

/// Opens libtesseract at `path`. Returns 1 when it's ready, 0 with a reason in `error`.
int ko_load(const char *path, char *error, int error_length);

/// The library's version, or "" before ko_load.
const char *ko_version(void);

/// Starts a reader for `languages` (like "tam+eng"), with the .traineddata files in `data_folder`.
/// Returns NULL when the library isn't loaded or the language data can't be read.
KOReader *ko_create(const char *data_folder, const char *languages);

/// Reads the text in one page of 8-bit grey pixels (`bytes_per_line` bytes per row), scanned at `dpi`.
/// Returns UTF-8 text that the caller frees with ko_free_text, or NULL when reading failed.
char *ko_read(KOReader *reader, const unsigned char *pixels, int width, int height, int bytes_per_line, int dpi);

void ko_free_text(char *text);

void ko_destroy(KOReader *reader);

#ifdef __cplusplus
}
#endif

#endif  // KURALMARK_OCR_H_
