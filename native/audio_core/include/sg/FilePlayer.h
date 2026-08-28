// Sounds Good — "Tune Your Own Music" player (architecture spec §5.4 / §5.9).
// Decodes a local audio file into memory and plays it through the full effects
// chain: PitchShifter (true time-stretch tuning) -> parametric EQ -> spatial ->
// + binaural tone bed -> master + limiter. Local/non-DRM files only.
#pragma once
#include "sg/Eq.h"
#include "sg/PitchShifter.h"
#include "sg/Reverb.h"
#include "sg/VinylFx.h"
#include "sg/Spatializer.h" // 8D orbit for music
#include "sg/Generators.h" // BinauralGenerator for the tone bed
#include "sg/Dsp.h"
#include <vector>
#include <mutex>
#include <atomic>
#include <string>

namespace sg {

class FilePlayer {
public:
    explicit FilePlayer(double sampleRate = kDefaultSampleRate);
    ~FilePlayer();

    bool   loadFile(const char* path);   // decode to memory (WAV/MP3/FLAC), synchronous
    // Decode on a background thread and start playing when ready; the current
    // track keeps playing until the swap, so there's no UI freeze and no gap.
    // Stale requests (rapid skipping) cancel themselves.
    void   loadAsyncAndPlay(const char* path);
    void   silenceNow();   // instantly mute current playback (device keeps running)
    // Gapless: pre-decode (+pitch-render) the NEXT track while this one plays, so
    // it can swap in sample-accurately with no decode delay.
    void   preloadNext(const char* path);
    void   clearPreload();
    bool   advanceToPreloaded();        // swap the preloaded next in now (manual skip); false if none ready
    bool   takeAdvanced();              // true once if the render thread auto-advanced into the preload
    bool   isLoaded() const { return loaded_; }
    // True while a progressive (432) render is still filling the buffer for
    // the CURRENT track. Callers must not start another heavy render (e.g.
    // the next-track gapless preload) until this clears, or the two FFT
    // renders starve each other and playback hits the silence-wait path.
    bool isRendering() const { return rendering_.load(); }
    double durationSeconds() const;
    double positionSeconds();

    bool start();              // open device + play from current position
    void pause();              // stop device, keep position
    void seekSeconds(double s);
    bool isPlaying() const { return playing_; }

    void setTuning(double targetA);
    void setCents(double cents);
    void setEqBandGain(int index, float dB);
    void setToneBed(bool on, double carrier, double beat, float level);
    void setSpatial(bool on);          // toggles the clean "Space" effect (room + width)
    void setSpatialMovement(float amount); // repurposed: Space amount 0..1
    void setEightD(bool on, float rate);   // orbiting "8D" effect (headphones)
    void setVinyl(bool on, float amount);
    void setVolumeLevel(int level);

    // Pure DSP block — used by the device callback and by offline tests/export.
    void renderBlock(float* left, float* right, int frames);
    // Interleaved stereo for the miniaudio callback.
    void renderInterleaved(float* out, int frames);

private:
    void ensureTemp(int frames);
    // Decode `path` to deinterleaved L/R. Aborts (returns false) if `gen` is no
    // longer the latest request — so superseded background loads stop fast.
    bool decodeFile(const char* path, int gen, std::atomic<int>& genRef,
                    std::vector<float>& outL, std::vector<float>& outR, long long& frames);
    // Apply the pitch (tuning) shift to a whole buffer OFFLINE — done on the load
    // thread so realtime playback carries zero pitch-shifter cost (no stutter).
    // Offline pitch-shift. Optionally cancellable: if genRef is given and its
    // value moves away from gen mid-render, it bails and RELEASES its output
    // buffers immediately, so a superseded worker stops holding ~174 MB within a
    // chunk instead of for the whole multi-second render. Returns true if it ran
    // to completion, false if it was cancelled.
    bool renderPitchOffline(const std::vector<float>& inL, const std::vector<float>& inR,
                            std::vector<float>& outL, std::vector<float>& outR, double factor,
                            int gen = 0, std::atomic<int>* genRef = nullptr);
    double currentFactor() const;        // tuning -> transpose factor (1.0 = no shift)
    void   spawnLoad(const std::string& path, bool preservePos); // decode (+pitch) -> swap, on a thread
    // Re-pitch the CURRENT buffer in place, starting at the live playhead so a
    // tuning change is heard immediately (then backfills the earlier part). Used
    // for 432/440/444 switches mid-song instead of a full off-to-the-side render.
    void   spawnRetuneInPlace();
    // Render the track forward FROM a seek point on demand. When the user drags
    // the timeline past the part that's been progressively rendered (common on
    // long 432 songs that render slower than they play), this cancels the slow
    // sequential render and fills [startAt, total) so audio resumes right away at
    // the seek position instead of waiting for the render to crawl there.
    void   spawnSeekRender(long long startAt);

    double             sampleRate_;
    std::mutex         mtx_;
    std::atomic<int>   loadGen_{0};       // bumped per load request; cancels stale decodes
    std::string        curPath_;          // last loaded file (re-rendered when tuning changes)
    std::vector<float> bufL_, bufR_;     // playback buffer (pitch already baked in)
    long long          total_    = 0;    // full track length in frames
    // The contiguous rendered/playable window is [renderedLo_, rendered_). It's
    // [0, rendered_) for a normal load; a seek past the rendered point re-anchors
    // it at the seek position (see spawnSeekRender) so playback resumes quickly.
    long long          renderedLo_ = 0;  // low edge of the ready window
    long long          rendered_ = 0;    // high edge (frames ready); == total_ when fully loaded
    std::atomic<bool>  rendering_{false};// a progressive render is filling the buffer
    long long          playhead_ = 0;
    bool               loaded_   = false;
    bool               playing_  = false;
    void*              device_   = nullptr; // ma_device*

    // Gapless preload of the next track (rendered ahead of time on a worker).
    std::atomic<int>    nextGen_{0};
    std::atomic<bool>   nextReady_{false};
    std::atomic<bool>   justAdvanced_{false};
    std::vector<float>  nextL_, nextR_;
    long long           nextTotal_ = 0;

    double            tuningA_ = 440.0, cents_ = 0.0;
    ParametricEq      eq_;
    VinylFx           vinyl_;
    Reverb            reverb_;          // clean "Space" effect (room + width)
    bool              spaceOn_  = false;
    float             spaceAmt_ = 0.5f; // 0..1
    Spatializer       eightD_;          // orbiting "8D" effect
    bool              eightDOn_ = false;
    BinauralGenerator bed_;
    SoftLimiter       limiter_;
    SmoothedValue     masterGain_;
    int               volumeLevel_ = 9;
    bool              bedOn_    = false;
    float             bedLevel_ = 0.18f;

    std::vector<float> srcL_, srcR_, spaceMono_, cbL_, cbR_; // scratch
};

} // namespace sg
