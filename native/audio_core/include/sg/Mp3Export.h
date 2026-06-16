// Sounds Good — offline mix bounce to MP3 (architecture spec §5.12 / export).
// Renders a mix to an MP3 file on disk so users can save finished creations to
// their phone and share/sell them. Uses the vendored `shine` encoder (LGPL).
#pragma once
#include <functional>

namespace sg {

// Renders `totalFrames` stereo frames by repeatedly calling `render(L, R, n)`
// (n frames into the L/R buffers) and encodes them to an MP3 at `path`.
// sampleRate must be one shine supports (32000/44100/48000). bitrateKbps e.g. 128/192/320.
// Returns false on encoder/config/file error.
bool writeMp3(const char* path, int sampleRate, int bitrateKbps, long long totalFrames,
              const std::function<void(float*, float*, int)>& render);

} // namespace sg
