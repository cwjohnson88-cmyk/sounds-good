#include "sg/AudioCore.h"
#include <cstring>

namespace sg {

AudioCore::AudioCore(double sampleRate) {
    masterGain_.setTimeMs(12.0);
    modeMix_.setTimeMs(12.0);
    modeMix_.snapTo(0.0f); // starts on Binaural (see mode_)
    reverb_.setRoomSize(0.7f);
    reverb_.setDamping(0.5f);
    setSampleRate(sampleRate);
    masterGain_.snapTo(volumeGain(volumeLevel_)); // offline render starts at full level
}

void AudioCore::setSampleRate(double sr) {
    binaural_.setSampleRate(sr);
    iso_.setSampleRate(sr);
    spatial_.setSampleRate(sr);
    reverb_.setSampleRate(sr);
    masterGain_.setSampleRate(sr);
    modeMix_.setSampleRate(sr);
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

    rendered_ = true; // from here on, a mode change is mid-stream -> crossfade

    // Normally only the active generator runs. While the tone type is changing,
    // render both and crossfade so the switch is inaudible (see setMode).
    if (modeMix_.settled()) {
        if (mode_ == Mode::Binaural) binaural_.render(outL, outR, frames);
        else                         iso_.render(outL, outR, frames);
    } else {
        const size_t n = static_cast<size_t>(frames);
        if (mixL_.size() < n) { mixL_.assign(n, 0.0f); mixR_.assign(n, 0.0f); }
        std::memset(mixL_.data(), 0, sizeof(float) * n);
        std::memset(mixR_.data(), 0, sizeof(float) * n);
        binaural_.render(outL, outR, frames);          // the "0" end of the mix
        iso_.render(mixL_.data(), mixR_.data(), frames); // the "1" end
        for (int i = 0; i < frames; ++i) {
            const float m = modeMix_.next();
            outL[i] += (mixL_[static_cast<size_t>(i)] - outL[i]) * m;
            outR[i] += (mixR_[static_cast<size_t>(i)] - outR[i]) * m;
        }
    }

    // Spatial layer (exact passthrough when disabled), then master + limiter.
    spatial_.process(outL, outR, frames);

    // "Space" — gentle stereo widen + room reverb (same as My Music's Space).
    if (spaceOn_) {
        const float amt = spaceAmt_;
        if (static_cast<int>(spaceMono_.size()) < frames) spaceMono_.assign(static_cast<size_t>(frames), 0.0f);
        const float w = 1.0f + amt * 0.5f;
        for (int i = 0; i < frames; ++i) {
            spaceMono_[static_cast<size_t>(i)] = (outL[i] + outR[i]) * 0.5f;
            const float mid = (outL[i] + outR[i]) * 0.5f;
            const float side = (outL[i] - outR[i]) * 0.5f * w;
            outL[i] = mid + side; outR[i] = mid - side;
        }
        reverb_.processAdd(spaceMono_.data(), outL, outR, frames, amt * 0.55f);
    }

    for (int i = 0; i < frames; ++i) {
        const float m = masterGain_.next();
        outL[i] = limiter_.process(outL[i] * m);
        outR[i] = limiter_.process(outR[i] * m);
    }
}

} // namespace sg
