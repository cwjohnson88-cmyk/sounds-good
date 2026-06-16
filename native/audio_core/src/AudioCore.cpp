#include "sg/AudioCore.h"
#include <cstring>

namespace sg {

AudioCore::AudioCore(double sampleRate) {
    masterGain_.setTimeMs(12.0);
    setSampleRate(sampleRate);
    masterGain_.snapTo(volumeGain(volumeLevel_)); // offline render starts at full level
}

void AudioCore::setSampleRate(double sr) {
    binaural_.setSampleRate(sr);
    iso_.setSampleRate(sr);
    spatial_.setSampleRate(sr);
    masterGain_.setSampleRate(sr);
}

void AudioCore::setCarrier(double hz) {
    binaural_.setCarrier(hz);
    iso_.setCarrier(hz);
}
void AudioCore::setBeat(double hz) {
    binaural_.setBeat(hz);
    iso_.setBeat(hz);
}
void AudioCore::setWaveform(Waveform w) {
    binaural_.setWaveform(w);
    iso_.setWaveform(w);
}
void AudioCore::setChannelGains(float l, float r) {
    binaural_.setChannelGains(l, r);
}
void AudioCore::setVolumeLevel(int level) {
    if (level < 0) level = 0;
    if (level > 11) level = 11;
    volumeLevel_ = level;
    if (active_) masterGain_.setTarget(volumeGain(level)); // smooth, no step
}

void AudioCore::beginFadeIn() {
    active_ = true;
    masterGain_.snapTo(0.0f);                  // start from silence...
    masterGain_.setTarget(volumeGain(volumeLevel_)); // ...ramp up to level
}
void AudioCore::beginFadeOut() {
    active_ = false;
    masterGain_.setTarget(0.0f);               // ramp down to silence
}

void AudioCore::render(float* outL, float* outR, int frames) {
    std::memset(outL, 0, sizeof(float) * static_cast<size_t>(frames));
    std::memset(outR, 0, sizeof(float) * static_cast<size_t>(frames));

    if (mode_ == Mode::Binaural) binaural_.render(outL, outR, frames);
    else                         iso_.render(outL, outR, frames);

    // Spatial layer (exact passthrough when disabled), then master + limiter.
    spatial_.process(outL, outR, frames);

    for (int i = 0; i < frames; ++i) {
        const float m = masterGain_.next();
        outL[i] = limiter_.process(outL[i] * m);
        outR[i] = limiter_.process(outR[i] * m);
    }
}

} // namespace sg
