#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct FSRecognizer FSRecognizer;
FSRecognizer *fs_asr_load(const char *weights);
void fs_asr_free(FSRecognizer *model);
// Mono 16 kHz PCM, one utterance. Returns the token count, or -1 on failure.
int fs_asr_decode(FSRecognizer *model, const float *samples, int count,
                  const int32_t *language, int languageCount, int32_t *output, int capacity);
#ifdef __cplusplus
}
#endif
