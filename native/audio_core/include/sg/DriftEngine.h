// Sounds Good — Sleep / Drift-off engine (architecture spec §5.6).
// A soundscape + optional low delta tone bed, with a slow sleep-timer taper to
// silence. Its own audio device, like FilePlayer. No file I/O.
#pragma once
#include "sg/Soundscape.h"
#include "sg/Generators.h" // BinauralGenerator for the delta bed
#include "sg/Reverb.h"      // "Space" room reverb
#include "sg/Dsp.h"
#include <mutex>
#include <vector>

namespace sg {

class DriftEngine {
public:
    explicit DriftEngine(double sampleRate = kDefaultSampleRate);
    ~DriftEngine();

    void setScape(int scape);                       // 0=rain 1=ocean 2=drone 3=river 4=brook (-1=none)
    void setBed(bool on, double beat, float level); // binaural bed, selectable beat (Delta/Theta/Alpha)
    void setTone(double hz, float level);           // optional Solfeggio/Chakra tone layer (hz<=0 = off)
    void setScapeLevel(float level);                // 0..1 independent soundscape volume
    void setSpaceEnabled(bool on);                  // "Space" room reverb + width (whole mix)
    void setSpaceAmount(float amount);              // 0..1
    bool loadFile(const char* path);                // drop in your own track (decoded to memory); returns false on fail
    void setFileLevel(float level);                 // 0..1 mix level for the dropped file (0 = muted)
    void clearFile();                               // remove the dropped file
    void setVolumeLevel(int level);

    bool start();
    void stop();
    bool isPlaying() const { return playing_; }

    // Slow exponential taper to silence over ~seconds (sleep timer).
    void beginSleepFade(double seconds);

    void renderBlock(float* left, float* right, int frames);
    void renderInterleaved(float* out, int frames);

    double sampleRate() const { return sr_; }
    void   beginOffline(); // reset playheads + master to full for an offline export

private:
    double            sr_;
    std::mutex        mtx_;
    Soundscape        scape_;
    SmoothedValue     scapeGain_;     // independent soundscape volume (0..1)
    BinauralGenerator bed_;
    Oscillator        tone_;          // optional Solfeggio/Chakra tone layer
    SmoothedValue     toneGain_;
    Reverb            reverb_;        // "Space" room reverb
    bool              spaceOn_  = false;
    float             spaceAmt_ = 0.5f;
    std::vector<float> spaceMono_, sbL_, sbR_; // scratch: reverb send + scape buffer
    SoftLimiter       limiter_;
    SmoothedValue     master_;
    bool              scapeOn_ = true;  // false = no soundscape (just the dropped track / bed / tone)
    int               volumeLevel_ = 7;
    bool              playing_ = false;
    void*             device_  = nullptr;
    std::vector<float> cbL_, cbR_;

    // optional dropped-in track (your own meditation audio), decoded to memory
    std::vector<float> fileL_, fileR_;
    long long          fileLen_ = 0, filePos_ = 0;
    bool               fileOn_  = false;
    bool               fileLoop_ = true;
    SmoothedValue      fileGain_;
};

} // namespace sg
