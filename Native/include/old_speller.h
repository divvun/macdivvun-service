#ifndef OLD_SPELLER_H
#define OLD_SPELLER_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// A speller archive (.zhfst or .bhfst) from before the proofing bundles.
// Native/src/lib.rs documents these.
typedef struct OldSpeller OldSpeller;

typedef void (*old_speller_reply)(const uint8_t *_Nonnull answer, size_t length, void *_Nullable context);

OldSpeller *_Nullable old_speller_open(const uint8_t *_Nonnull path, size_t length, old_speller_reply _Nonnull reply, void *_Nullable context);
bool old_speller_check(const OldSpeller *_Nonnull speller, const uint8_t *_Nonnull text, size_t length, bool suggest, old_speller_reply _Nonnull reply, void *_Nullable context);
void old_speller_free(OldSpeller *_Nonnull speller);

#endif
