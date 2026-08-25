#include "sg/capi.h"
#include "sg/AudioOutput.h"
#include "sg/FilePlayer.h"
#include "sg/DriftEngine.h"
#include "sg/VoiceEngine.h"
#include "sg/HearEngine.h"
#include "sg/SceneEngine.h"
#include "sg/Mp3Export.h"
#include <mutex>

using namespace sg;

// The opaque handle owns an AudioOutput (which owns the AudioCore + device).
struct sg_engine {
    AudioOutput out;
    explicit sg_engine(double sr) : out(sr) {}
};

// Parameter changes must be serialized with the audio callback.
#define SG_LOCK(e) std::lock_guard<std::mutex> _lk((e)->out.mutex())

extern "C" {

sg_engine* sg_create(double sample_rate) {
    if (sample_rate <= 0.0) sample_rate = kDefaultSampleRate;
    return new sg_engine(sample_rate);
}
void sg_destroy(sg_engine* e) { delete e; }

void sg_set_mode(sg_engine* e, int mode) {
    if (!e) return; SG_LOCK(e);
    e->out.core().setMode(mode == 1 ? Mode::Isochronic : Mode::Binaural);
}
void sg_set_carrier(sg_engine* e, double hz) { if (!e) return; SG_LOCK(e); e->out.core().setCarrier(hz); }
void sg_set_beat(sg_engine* e, double hz)    { if (!e) return; SG_LOCK(e); e->out.core().setBeat(hz); }
void sg_set_waveform(sg_engine* e, int wave) {
    if (!e) return;
    if (wave < 0) wave = 0; if (wave > 3) wave = 3;
    SG_LOCK(e);
    e->out.core().setWaveform(static_cast<Waveform>(wave));
}
void sg_set_channel_gains(sg_engine* e, float l, float r) { if (!e) return; SG_LOCK(e); e->out.core().setChannelGains(l, r); }
void sg_set_volume_level(sg_engine* e, int level)         { if (!e) return; SG_LOCK(e); e->out.core().setVolumeLevel(level); }
void sg_set_spatial(sg_engine* e, int on)                 { if (!e) return; SG_LOCK(e); e->out.core().setSpatialEnabled(on != 0); }
void sg_set_spatial_movement(sg_engine* e, float rate)    { if (!e) return; SG_LOCK(e); e->out.core().setSpatialMovement(rate); }
void sg_set_space(sg_engine* e, int on)                   { if (!e) return; SG_LOCK(e); e->out.core().setSpaceEnabled(on != 0); }
void sg_set_space_amount(sg_engine* e, float amount)      { if (!e) return; SG_LOCK(e); e->out.core().setSpaceAmount(amount); }

double sg_left_freq(sg_engine* e)  { if (!e) return 0.0; SG_LOCK(e); return e->out.core().leftFreq(); }
double sg_right_freq(sg_engine* e) { if (!e) return 0.0; SG_LOCK(e); return e->out.core().rightFreq(); }
double sg_beat(sg_engine* e)       { if (!e) return 0.0; SG_LOCK(e); return e->out.core().beat(); }

int  sg_start(sg_engine* e)      { return (e && e->out.start()) ? 1 : 0; }
void sg_stop(sg_engine* e)       { if (e) e->out.stop(); }
int  sg_is_playing(sg_engine* e) { return (e && e->out.isPlaying()) ? 1 : 0; }

void sg_render(sg_engine* e, float* out_l, float* out_r, int frames) {
    if (!e || !out_l || !out_r || frames <= 0) return;
    SG_LOCK(e);
    e->out.core().render(out_l, out_r, frames);
}

double sg_cents_from_a(double target_a) { return centsFromA(target_a); }

// ---- Music file player (FilePlayer methods lock internally) ----------------
struct sg_music { FilePlayer fp; explicit sg_music(double sr) : fp(sr) {} };

// Process-wide singleton. On Android the UI (FlutterActivity) can be torn down
// and recreated while the process — and the audio thread — keep running, so a
// naive `new` per UI launch would leave the old player running with no on-screen
// controls (a "ghost" track) and stack a second one on top. Reusing one instance
// guarantees there is only ever ONE music stream, and lets a relaunched UI
// reconnect to whatever is already playing instead of starting over.
static sg_music* g_music = nullptr;

sg_music* sg_music_create(double sr) {
    if (sr <= 0.0) sr = kDefaultSampleRate;
    if (!g_music) g_music = new sg_music(sr);
    return g_music;
}
// Intentionally does NOT free the singleton: keeping it alive is what lets audio
// continue in the background and be reconnected on relaunch. The OS reclaims it
// when the process is actually killed.
void   sg_music_destroy(sg_music* /*m*/)             { /* singleton — keep alive */ }
int    sg_music_load(sg_music* m, const char* path)  { return (m && path && m->fp.loadFile(path)) ? 1 : 0; }
void   sg_music_load_play_async(sg_music* m, const char* path) { if (m && path) m->fp.loadAsyncAndPlay(path); }
void   sg_music_silence(sg_music* m)                 { if (m) m->fp.silenceNow(); }
void   sg_music_preload(sg_music* m, const char* path) { if (m) m->fp.preloadNext(path); }
void   sg_music_clear_preload(sg_music* m)           { if (m) m->fp.clearPreload(); }
int    sg_music_advance_preloaded(sg_music* m)       { return (m && m->fp.advanceToPreloaded()) ? 1 : 0; }
int    sg_music_take_advanced(sg_music* m)           { return (m && m->fp.takeAdvanced()) ? 1 : 0; }
double sg_music_duration(sg_music* m)                { return m ? m->fp.durationSeconds() : 0.0; }
double sg_music_position(sg_music* m)                { return m ? m->fp.positionSeconds() : 0.0; }
int    sg_music_play(sg_music* m)                    { return (m && m->fp.start()) ? 1 : 0; }
void   sg_music_pause(sg_music* m)                   { if (m) m->fp.pause(); }
void   sg_music_seek(sg_music* m, double seconds)    { if (m) m->fp.seekSeconds(seconds); }
int    sg_music_is_playing(sg_music* m)              { return (m && m->fp.isPlaying()) ? 1 : 0; }
int    sg_music_is_rendering(sg_music* m)            { return (m && m->fp.isRendering()) ? 1 : 0; }

void sg_music_set_tuning(sg_music* m, double a)              { if (m) m->fp.setTuning(a); }
void sg_music_set_cents(sg_music* m, double c)              { if (m) m->fp.setCents(c); }
void sg_music_set_eq_band(sg_music* m, int i, float db)     { if (m) m->fp.setEqBandGain(i, db); }
void sg_music_set_tonebed(sg_music* m, int on, double carrier, double beat, float level) {
    if (m) m->fp.setToneBed(on != 0, carrier, beat, level);
}
void sg_music_set_spatial(sg_music* m, int on)             { if (m) m->fp.setSpatial(on != 0); }
void sg_music_set_spatial_movement(sg_music* m, float r)   { if (m) m->fp.setSpatialMovement(r); }
void sg_music_set_eightd(sg_music* m, int on, float rate)  { if (m) m->fp.setEightD(on != 0, rate); }
void sg_music_set_vinyl(sg_music* m, int on, float amount) { if (m) m->fp.setVinyl(on != 0, amount); }
void sg_music_set_volume(sg_music* m, int level)           { if (m) m->fp.setVolumeLevel(level); }

void sg_music_render_offline(sg_music* m, float* out_l, float* out_r, int frames) {
    if (m && out_l && out_r && frames > 0) m->fp.renderBlock(out_l, out_r, frames);
}

// ---- Sleep / Drift (DriftEngine methods lock internally) -------------------
struct sg_drift { DriftEngine d; explicit sg_drift(double sr) : d(sr) {} };

sg_drift* sg_drift_create(double sr) { if (sr <= 0.0) sr = kDefaultSampleRate; return new sg_drift(sr); }
void sg_drift_destroy(sg_drift* d)                  { delete d; }
void sg_drift_set_scape(sg_drift* d, int scape)     { if (d) d->d.setScape(scape); }
void sg_drift_set_bed(sg_drift* d, int on, double beat, float level) { if (d) d->d.setBed(on != 0, beat, level); }
void sg_drift_set_tone(sg_drift* d, double hz, float level) { if (d) d->d.setTone(hz, level); }
void sg_drift_set_scape_level(sg_drift* d, float level)     { if (d) d->d.setScapeLevel(level); }
void sg_drift_set_space(sg_drift* d, int on)               { if (d) d->d.setSpaceEnabled(on != 0); }
void sg_drift_set_space_amount(sg_drift* d, float amount)  { if (d) d->d.setSpaceAmount(amount); }
int  sg_drift_load_file(sg_drift* d, const char* path) { return (d && path && d->d.loadFile(path)) ? 1 : 0; }
void sg_drift_set_file_level(sg_drift* d, float level) { if (d) d->d.setFileLevel(level); }
void sg_drift_clear_file(sg_drift* d) { if (d) d->d.clearFile(); }
void sg_drift_set_volume(sg_drift* d, int level)    { if (d) d->d.setVolumeLevel(level); }
int  sg_drift_play(sg_drift* d)                     { return (d && d->d.start()) ? 1 : 0; }
void sg_drift_stop(sg_drift* d)                     { if (d) d->d.stop(); }
int  sg_drift_is_playing(sg_drift* d)               { return (d && d->d.isPlaying()) ? 1 : 0; }
void sg_drift_begin_sleep_fade(sg_drift* d, double s){ if (d) d->d.beginSleepFade(s); }
void sg_drift_render_offline(sg_drift* d, float* l, float* r, int frames) {
    if (d && l && r && frames > 0) d->d.renderBlock(l, r, frames);
}

// ---- Voice recorder (VoiceEngine methods lock internally) ------------------
struct sg_voice { VoiceEngine v; explicit sg_voice(double sr) : v(sr) {} };

sg_voice* sg_voice_create(double sr) { if (sr <= 0.0) sr = kDefaultSampleRate; return new sg_voice(sr); }
void   sg_voice_destroy(sg_voice* v)             { delete v; }
int    sg_voice_start_record(sg_voice* v)        { return (v && v->v.startRecord()) ? 1 : 0; }
void   sg_voice_stop_record(sg_voice* v)         { if (v) v->v.stopRecord(); }
int    sg_voice_is_recording(sg_voice* v)        { return (v && v->v.isRecording()) ? 1 : 0; }
double sg_voice_recorded_seconds(sg_voice* v)    { return v ? v->v.recordedSeconds() : 0.0; }
int    sg_voice_take_frames(sg_voice* v)         { return v ? v->v.takeFrames() : 0; }
int    sg_voice_copy_take(sg_voice* v, float* out, int max) { return (v && out) ? v->v.copyTake(out, max) : 0; }
int    sg_voice_load_file(sg_voice* v, const char* p) { return (v && p && v->v.loadTakeFile(p)) ? 1 : 0; }

int    sg_voice_play(sg_voice* v)                { return (v && v->v.play()) ? 1 : 0; }
void   sg_voice_stop(sg_voice* v)                { if (v) v->v.stop(); }
int    sg_voice_is_playing(sg_voice* v)          { return (v && v->v.isPlaying()) ? 1 : 0; }
void   sg_voice_begin_sleep_fade(sg_voice* v, double s) { if (v) v->v.beginSleepFade(s); }

void   sg_voice_set_rumble(sg_voice* v, int on)      { if (v) v->v.setRumbleCut(on != 0); }
void   sg_voice_set_gate(sg_voice* v, int on)        { if (v) v->v.setGate(on != 0); }
void   sg_voice_set_gate_depth(sg_voice* v, float d) { if (v) v->v.setGateDepth(d); }
void   sg_voice_set_eq(sg_voice* v, int band, float db) { if (v) v->v.setVoiceEqGain(band, db); }
void   sg_voice_set_voice_volume(sg_voice* v, float vol) { if (v) v->v.setVoiceVolume(vol); }
void   sg_voice_set_loop(sg_voice* v, int on)        { if (v) v->v.setLoop(on != 0); }
void   sg_voice_set_background(sg_voice* v, int scape, float level) { if (v) v->v.setBackground(scape, level); }
void   sg_voice_set_tone(sg_voice* v, double hz, float level) { if (v) v->v.setTone(hz, level); }
void   sg_voice_set_binaural(sg_voice* v, double carrier, double beat, float level) { if (v) v->v.setBinaural(carrier, beat, level); }
void   sg_voice_set_volume(sg_voice* v, int level)   { if (v) v->v.setVolumeLevel(level); }
void   sg_voice_render_offline(sg_voice* v, float* l, float* r, int frames) {
    if (v && l && r && frames > 0) v->v.renderBlock(l, r, frames);
}

// ---- Meditation composer scene --------------------------------------------
struct sg_scene { SceneEngine s; explicit sg_scene(double sr) : s(sr) {} };

sg_scene* sg_scene_create(double sr) { if (sr <= 0.0) sr = kDefaultSampleRate; return new sg_scene(sr); }
void sg_scene_destroy(sg_scene* s) { delete s; }
int  sg_scene_add_tone(sg_scene* s, double hz, float level)       { return s ? s->s.addTone(hz, level) : 0; }
int  sg_scene_add_element(sg_scene* s, int kind, float level)     { return s ? s->s.addElement(kind, level) : 0; }
int  sg_scene_add_binaural(sg_scene* s, double carrier, double beat, float level) { return s ? s->s.addBinaural(carrier, beat, level) : 0; }
int  sg_scene_add_soundscape(sg_scene* s, int scape, float level) { return s ? s->s.addSoundscape(scape, level) : 0; }
int  sg_scene_add_file(sg_scene* s, const char* path, int loop, float level) { return (s && path) ? s->s.addFile(path, loop != 0, level) : 0; }
void sg_scene_set_layer_level(sg_scene* s, int id, float level)   { if (s) s->s.setLayerLevel(id, level); }
void sg_scene_set_layer_position(sg_scene* s, int id, double az, double el, double dist) { if (s) s->s.setLayerPosition(id, az, el, dist); }
void sg_scene_set_layer_spatial(sg_scene* s, int id, int on)      { if (s) s->s.setLayerSpatial(id, on != 0); }
void sg_scene_set_layer_orbit(sg_scene* s, int id, int on, double revs_per_sec) { if (s) s->s.setLayerOrbit(id, on != 0, revs_per_sec); }
void sg_scene_set_layer_schedule(sg_scene* s, int id, double start, double fade_in, double stop, double fade_out) { if (s) s->s.setLayerSchedule(id, start, fade_in, stop, fade_out); }
int  sg_scene_clip_add(sg_scene* s, int layer_id, double start, double len, double src_offset, double fade_in, double fade_out, float gain) {
    return s ? s->s.addClip(layer_id, start, len, src_offset, fade_in, fade_out, gain) : -1;
}
int  sg_scene_clip_update(sg_scene* s, int layer_id, int index, double start, double len, double src_offset, double fade_in, double fade_out, float gain) {
    return (s && s->s.updateClip(layer_id, index, start, len, src_offset, fade_in, fade_out, gain)) ? 1 : 0;
}
int  sg_scene_clip_remove(sg_scene* s, int layer_id, int index) { return (s && s->s.removeClip(layer_id, index)) ? 1 : 0; }
void sg_scene_clip_clear(sg_scene* s, int layer_id) { if (s) s->s.clearClips(layer_id); }
int  sg_scene_clip_count(sg_scene* s, int layer_id) { return s ? s->s.clipCount(layer_id) : 0; }
void sg_scene_set_layer_clip_mode(sg_scene* s, int layer_id, int on) { if (s) s->s.setLayerClipMode(layer_id, on != 0); }
void sg_scene_clips_stage_begin(sg_scene* s) { if (s) s->s.stageBegin(); }
void sg_scene_clips_stage_add(sg_scene* s, double start, double len, double src_offset, double fade_in, double fade_out, float gain) {
    if (s) s->s.stageAdd(start, len, src_offset, fade_in, fade_out, gain);
}
void sg_scene_clips_stage_commit(sg_scene* s, int layer_id) { if (s) s->s.commitStaged(layer_id); }
void sg_scene_begin_offline(sg_scene* s) { if (s) s->s.beginOffline(); }
double sg_scene_position(sg_scene* s)                             { return s ? s->s.positionSec() : 0.0; }
void sg_scene_seek(sg_scene* s, double sec)                       { if (s) s->s.seekSec(sec); }
void sg_scene_set_layer_loop(sg_scene* s, int id, int on)        { if (s) s->s.setLayerLoop(id, on != 0); }
void sg_scene_set_layer_binaural(sg_scene* s, int id, double carrier, double beat) { if (s) s->s.setLayerBinaural(id, carrier, beat); }
void sg_scene_remove_layer(sg_scene* s, int id)                   { if (s) s->s.removeLayer(id); }
void sg_scene_clear(sg_scene* s)                                  { if (s) s->s.clear(); }
int  sg_scene_layer_count(sg_scene* s)                            { return s ? s->s.layerCount() : 0; }
int  sg_scene_play(sg_scene* s)                                   { return (s && s->s.start()) ? 1 : 0; }
void sg_scene_stop(sg_scene* s)                                   { if (s) s->s.stop(); }
int  sg_scene_is_playing(sg_scene* s)                             { return (s && s->s.isPlaying()) ? 1 : 0; }
void sg_scene_set_volume(sg_scene* s, int level)                  { if (s) s->s.setVolumeLevel(level); }
void sg_scene_set_reverb(sg_scene* s, float amount)               { if (s) s->s.setReverbAmount(amount); }
void sg_scene_render_offline(sg_scene* s, float* l, float* r, int frames) {
    if (s && l && r && frames > 0) s->s.renderBlock(l, r, frames);
}

// ---- Export the configured mix to an MP3 file (save-to-phone) -------------
int sg_scene_export_mp3(sg_scene* s, const char* path, double seconds, int bitrate) {
    if (!s || !path || seconds <= 0) return 0;
    s->s.stop(); s->s.beginOffline();
    const long long total = static_cast<long long>(seconds * s->s.sampleRate());
    return writeMp3(path, static_cast<int>(s->s.sampleRate()), bitrate, total,
                    [&](float* L, float* R, int n){ s->s.renderBlock(L, R, n); }) ? 1 : 0;
}
int sg_drift_export_mp3(sg_drift* d, const char* path, double seconds, int bitrate) {
    if (!d || !path || seconds <= 0) return 0;
    d->d.stop(); d->d.beginOffline();
    const long long total = static_cast<long long>(seconds * d->d.sampleRate());
    return writeMp3(path, static_cast<int>(d->d.sampleRate()), bitrate, total,
                    [&](float* L, float* R, int n){ d->d.renderBlock(L, R, n); }) ? 1 : 0;
}
int sg_voice_export_mp3(sg_voice* v, const char* path, double seconds, int bitrate) {
    if (!v || !path || seconds <= 0) return 0;
    v->v.stop(); v->v.beginOffline();
    const long long total = static_cast<long long>(seconds * v->v.sampleRate());
    return writeMp3(path, static_cast<int>(v->v.sampleRate()), bitrate, total,
                    [&](float* L, float* R, int n){ v->v.renderBlock(L, R, n); }) ? 1 : 0;
}

// ---- Sound Amplifier ----
struct sg_hear { HearEngine h; explicit sg_hear(double sr) : h(sr) {} };

sg_hear* sg_hear_create(double sr) { if (sr <= 0.0) sr = kDefaultSampleRate; return new sg_hear(sr); }
void     sg_hear_destroy(sg_hear* h) { delete h; }
int      sg_hear_start(sg_hear* h) { return (h && h->h.start()) ? 1 : 0; }
void     sg_hear_stop(sg_hear* h) { if (h) h->h.stop(); }
int      sg_hear_is_running(sg_hear* h) { return (h && h->h.isRunning()) ? 1 : 0; }
void     sg_hear_set_boost(sg_hear* h, int level) { if (h) h->h.setBoost(level); }
void     sg_hear_set_balance(sg_hear* h, float b) { if (h) h->h.setBalance(b); }
void     sg_hear_set_eq(sg_hear* h, int band, float db) { if (h) h->h.setEqBand(band, db); }
void     sg_hear_set_gate(sg_hear* h, int on) { if (h) h->h.setGate(on != 0); }
void     sg_hear_process_offline(sg_hear* h, const float* in, float* L, float* R, int frames) {
    if (h && in && L && R && frames > 0) h->h.processBlock(in, L, R, frames);
}

} // extern "C"
