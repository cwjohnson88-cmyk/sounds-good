// Sounds Good — top-level audio engine (architecture spec §4).
// A thin host over the generators that adds the master volume (1..11) and the
// master soft limiter. This is the object the Dart FFI layer drives; every
// module is a UI over an engine like this one.
#pragma once
#include "sg/Generators.h"
#include "sg/Spatializer.h"
#include "sg/Reverb.h"
#include <vector>

namespace sg {

enum class Mode { Binaural = 0, Isochronic = 1 };

class AudioCore {
public:
    explicit AudioCore(double sampleRate = kDefaultSampleRate);

    void setSampleRate(double sr);
    // The Tuner can flip tone type while sounding. The two generators run at
    // independent phases, so swapping outright would step the waveform and
    // click; instead we crossfade (see render()). Setting the mode BEFORE any
    // audio has been rendered is just configuration — snap, so the first block
    // is purely the requested generator (a fade there would leak the other one
    // into the opening milliseconds).
    void setMode(Mode m) {
        if (m == mode_) return;
        mode_ = m;
        const float t = (m == Mode::Isochronic) ? 1.0f : 0.0f;
        if (rendered_) modeMix_.setTarget(t); else modeMix_.snapTo(t);
    }
    void setCarrier(double hz);
    void setBeat(double hz);
    void setWaveform(Waveform w);
    void setChannelGains(float l, float r); // binaural per-channel level
    void setVolumeLevel(int level1to11);    // spec §7

    // Click-free start/stop: ramp the master from 0 -> level (in) or -> 0 (out).
    // Real-time playback uses these; offline rendering leaves the master at full.
    void beginFadeIn();
    void beginFadeOut();

    // Spatial / "8D" layer (headphones). Toggle + orbit speed (0..1).
    void setSpatialEnabled(bool on) { spatial_.setEnabled(on); }
    void setSpatialMovement(float r) { spatial_.setMovement(r); }

    // "Space" — room reverb + gentle stereo width (same effect as My Music's
    // Space control). Independent of the orbit layer above.
    void setSpaceEnabled(bool on) { spaceOn_ = on; if (!on) reverb_.reset(); }
    void setSpaceAmount(float a)  { spaceAmt_ = a < 0 ? 0 : (a > 1 ? 1 : a); }

    Mode   mode() const      { return mode_; }
    double leftFreq() const  { return binaural_.leftFreq(); }
    double rightFreq() const { return binaural_.rightFreq(); }
    double beat() const      { return mode_ == Mode::Binaural ? binaural_.beat() : iso_.beat(); }

    // Renders `frames` stereo samples into outL/outR. Clears the buffers first,
    // sums the active generator, applies master gain, then the soft limiter.
    void render(float* outL, float* outR, int frames);

private:
    BinauralGenerator   binaural_;
    IsochronicGenerator iso_;
    Spatializer         spatial_;
    Reverb              reverb_;          // "Space" room reverb
    bool                spaceOn_  = false;
    float               spaceAmt_ = 0.5f; // 0..1
    std::vector<float>  spaceMono_;       // scratch for the reverb send
    std::vector<float>  mixL_, mixR_;     // scratch for the mode crossfade
    SoftLimiter         limiter_;
    SmoothedValue       masterGain_; // smoothed volume + start/stop fade
    SmoothedValue       modeMix_;    // 0 = binaural, 1 = flat tone
    Mode   mode_         = Mode::Binaural;
    int    volumeLevel_  = 7;
    bool   active_       = true;      // default true so offline render is full-level
    bool   rendered_     = false;     // any audio produced yet? (see setMode)
};

} // namespace sg
