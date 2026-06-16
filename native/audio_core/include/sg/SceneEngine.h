// Sounds Good — Meditation composer scene engine (architecture spec §5.12).
// A multi-layer mixer: each layer is a tone (Solfeggio/Chakra), a soundscape, or
// a decoded file (voice take / music), each with its own level. Layers play
// together, summed through master + limiter. (Timeline scheduling + per-layer
// fades are a later stage; v1 is the simultaneous layered mix.)
#pragma once
#include "sg/Dsp.h"
#include "sg/Generators.h"   // BinauralGenerator (binaural beat layer)
#include "sg/Element.h"      // built-in instrument elements
#include "sg/Soundscape.h"
#include "sg/HrtfSpatializer.h"
#include "sg/Reverb.h"
#include <vector>
#include <mutex>

namespace sg {

class SceneEngine {
public:
    explicit SceneEngine(double sampleRate = kDefaultSampleRate);
    ~SceneEngine();

    int  addTone(double hz, float level);              // returns layer id
    int  addElement(int kind, float level);            // built-in instrument (Element::Kind)
    int  addBinaural(double carrier, double beat, float level); // binaural beat (stereo, headphones)
    int  addSoundscape(int scape, float level);        // returns layer id
    int  addFile(const char* path, bool loop, float level); // decodes; returns id (0 on failure)
    void setLayerLevel(int id, float level);
    void setLayerBinaural(int id, double carrier, double beat); // retune a binaural layer
    // 3D placement (composer): position a layer on the sphere around the head.
    // azimuth 0=front,+right (radians); elevation +pi/2=above (radians);
    // distance 1=reference. Turns on spatial placement for that layer.
    void setLayerPosition(int id, double azimuth, double elevation, double distance);
    void setLayerSpatial(int id, bool on);
    void setLayerOrbit(int id, bool on, double revsPerSec); // auto-circle (bakes into export)
    // Timeline schedule for a track (shared playhead). stopSec=0 = until stopped.
    void setLayerSchedule(int id, double startSec, double fadeInSec, double stopSec, double fadeOutSec);
    void setLayerLoop(int id, bool on);   // file tracks: loop vs one-shot
    void removeLayer(int id);
    void clear();
    int  layerCount();
    void setReverbAmount(float amount); // 0 = dry, 1 = default room, up to ~2 = very spacious

    bool start();
    void stop();
    bool isPlaying() const { return playing_; }
    void setVolumeLevel(int level);

    void renderBlock(float* left, float* right, int frames);
    void renderInterleaved(float* out, int frames);

    double sampleRate() const { return sr_; }
    void   beginOffline(); // reset playheads + master to full for an offline export
    double positionSec();        // shared playhead position (for the timeline UI)
    void   seekSec(double sec);  // move the playhead (repositions file tracks)

private:
    enum LType { Tone = 0, Scape = 1, File = 2, Binaural = 3, Elem = 4 };
    struct Layer {
        int           id = 0;
        LType         type = Tone;
        SmoothedValue gain;
        Oscillator    osc;          // Tone
        BinauralGenerator bin;      // Binaural beat
        Element       elem;         // built-in instrument element
        Soundscape    scape;        // Scape
        std::vector<float> bufL, bufR; // File
        long long     pos = 0;
        bool          loop = true;
        // Timeline (shared playhead). level = base volume; the schedule fades the
        // layer in/out over the session clock. tStop=0 means "play until stopped".
        float         level = 0.5f;
        double        tStart = 0.0, tFadeIn = 0.0, tStop = 0.0, tFadeOut = 0.0; // seconds
        bool          spatial = false; // 3D placement on/off (N/A for Binaural)
        double        az = 0.0, el = 0.0, dist = 1.0; // current position (for orbit)
        bool          orbit = false;   // auto-circle around the head
        double        orbitRate = 0.0; // revolutions per second
        float         revSend = 0.15f; // reverb send (more when farther away)
        HrtfSpatializer hrtf;          // per-layer real-HRTF binaural placer
    };

    bool decodeFile(const char* path, std::vector<float>& outL, std::vector<float>& outR);
    void ensureTemp(int frames);
    float timelineGain(const Layer& l) const; // envelope from the schedule + session clock

    double sr_;
    std::mutex mtx_;
    std::vector<Layer> layers_;
    int nextId_ = 1;

    SoftLimiter   limiter_;
    SmoothedValue master_;
    Reverb        reverb_;          // shared room reverb for 3D externalization
    float reverbAmount_ = 1.0f;     // user "Space" control (scales the wet)
    bool offline_ = false;          // true during export -> engine self-advances orbit
    double sessionSec_ = 0.0;       // shared timeline playhead (advances while rendering)
    int  volumeLevel_ = 8;
    bool playing_ = false;
    void* device_ = nullptr;

    std::vector<float> tmpL_, tmpR_, tmpM_, revSend_, cbL_, cbR_;
};

} // namespace sg
