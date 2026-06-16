// Single translation unit that compiles the miniaudio implementation.
// Decoding is ENABLED (WAV/MP3/FLAC via the bundled dr_libs) for "Tune Your Own
// Music" file import. Encoding/generation stay off; capture stays on for the
// future Voice module.
#define MINIAUDIO_IMPLEMENTATION
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#include "miniaudio.h"
