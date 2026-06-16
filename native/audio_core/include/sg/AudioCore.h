// Sounds Good — top-level audio engine (architecture spec §4).
// A thin host over the generators that adds the master volume (1..11) and the
// master soft limiter. This is the object the Dart FFI layer drives; every
// module is a UI over an engine like this one.
#pragma once
#include "sg/Generators.h"
#include "sg/Spatializer.h"

namespace sg {

enum class Mode { Binaural = 0, Isochronic = 1 };

class AudioCore {
public:
    explicit AudioCore(double sampleRate = kDefaultSampleRate);

    void setSampleRate(double sr);
    void setMode(Mode m)            { mode_ = m; }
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
    SoftLimiter         limiter_;
    SmoothedValue       masterGain_; // smoothed volume + start/stop fade
    Mode   mode_         = Mode::Binaural;
    int    volumeLevel_  = 7;
    bool   active_       = true;      // default true so offline render is full-level
};

} // namespace sg
