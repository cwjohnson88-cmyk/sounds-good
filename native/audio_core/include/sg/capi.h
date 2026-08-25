// Sounds Good — C ABI for the audio core (architecture spec §3: Dart FFI boundary).
// Flutter/Dart calls these via dart:ffi. Keep this surface flat (opaque handle +
// plain C types) so it binds cleanly from Dart and stays ABI-stable.
#ifndef SG_CAPI_H
#define SG_CAPI_H

#if defined(_WIN32)
  #define SG_EXPORT __declspec(dllexport)
#else
  #define SG_EXPORT __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef struct sg_engine sg_engine;

// Lifecycle
SG_EXPORT sg_engine* sg_create(double sample_rate);
SG_EXPORT void       sg_destroy(sg_engine* e);

// Parameters
SG_EXPORT void sg_set_mode(sg_engine* e, int mode);              // 0=binaural, 1=isochronic
SG_EXPORT void sg_set_carrier(sg_engine* e, double hz);
SG_EXPORT void sg_set_beat(sg_engine* e, double hz);
SG_EXPORT void sg_set_waveform(sg_engine* e, int wave);          // 0=sine,1=tri,2=sqr,3=saw
SG_EXPORT void sg_set_channel_gains(sg_engine* e, float l, float r);
SG_EXPORT void sg_set_volume_level(sg_engine* e, int level);     // 1..11

// Spatial / "8D" layer (headphones). on = 0/1; movement = orbit speed 0..1.
SG_EXPORT void sg_set_spatial(sg_engine* e, int on);
SG_EXPORT void sg_set_spatial_movement(sg_engine* e, float rate);

// "Space" room reverb + width. on = 0/1; amount = 0..1.
SG_EXPORT void sg_set_space(sg_engine* e, int on);
SG_EXPORT void sg_set_space_amount(sg_engine* e, float amount);

// Readouts (for the live L / center-beat / R display)
SG_EXPORT double sg_left_freq(sg_engine* e);
SG_EXPORT double sg_right_freq(sg_engine* e);
SG_EXPORT double sg_beat(sg_engine* e);

// Real-time playback to the system audio device.
SG_EXPORT int  sg_start(sg_engine* e);      // 1 on success, 0 if the device couldn't open
SG_EXPORT void sg_stop(sg_engine* e);
SG_EXPORT int  sg_is_playing(sg_engine* e);

// Render `frames` stereo samples into caller-owned planar buffers (offline path).
SG_EXPORT void sg_render(sg_engine* e, float* out_l, float* out_r, int frames);

// Pure tuning helper (no engine needed): cents of target A vs A=440.
SG_EXPORT double sg_cents_from_a(double target_a);

// ---------------------------------------------------------------------------
// Module 2.4 — "Tune Your Own Music" file player (separate handle).
// ---------------------------------------------------------------------------
typedef struct sg_music sg_music;

SG_EXPORT sg_music* sg_music_create(double sample_rate);
SG_EXPORT void      sg_music_destroy(sg_music* m);

SG_EXPORT int    sg_music_load(sg_music* m, const char* path); // 1 on success
SG_EXPORT void   sg_music_load_play_async(sg_music* m, const char* path); // background decode + play
SG_EXPORT void   sg_music_silence(sg_music* m);      // instant mute of current playback
SG_EXPORT void   sg_music_preload(sg_music* m, const char* path);   // pre-render next track (gapless)
SG_EXPORT void   sg_music_clear_preload(sg_music* m);
SG_EXPORT int    sg_music_advance_preloaded(sg_music* m);           // 1 if it swapped the preload in
SG_EXPORT int    sg_music_take_advanced(sg_music* m);               // 1 once after an auto-advance
SG_EXPORT double sg_music_duration(sg_music* m);               // seconds
SG_EXPORT double sg_music_position(sg_music* m);               // seconds
SG_EXPORT int    sg_music_play(sg_music* m);                   // 1 if device opened
SG_EXPORT void   sg_music_pause(sg_music* m);
SG_EXPORT void   sg_music_seek(sg_music* m, double seconds);
SG_EXPORT int    sg_music_is_playing(sg_music* m);
SG_EXPORT int    sg_music_is_rendering(sg_music* m); // 1 while the 432 render is still filling

SG_EXPORT void sg_music_set_tuning(sg_music* m, double target_a);
SG_EXPORT void sg_music_set_cents(sg_music* m, double cents);
SG_EXPORT void sg_music_set_eq_band(sg_music* m, int index, float db);
SG_EXPORT void sg_music_set_tonebed(sg_music* m, int on, double carrier, double beat, float level);
SG_EXPORT void sg_music_set_spatial(sg_music* m, int on);
SG_EXPORT void sg_music_set_spatial_movement(sg_music* m, float rate);
SG_EXPORT void sg_music_set_eightd(sg_music* m, int on, float rate);
SG_EXPORT void sg_music_set_vinyl(sg_music* m, int on, float amount);
SG_EXPORT void sg_music_set_volume(sg_music* m, int level);

// Offline render (tests / future export). Planar stereo, advances the playhead.
SG_EXPORT void sg_music_render_offline(sg_music* m, float* out_l, float* out_r, int frames);

// ---------------------------------------------------------------------------
// Module 2.9 — Sleep / Drift-off (separate handle).
// ---------------------------------------------------------------------------
typedef struct sg_drift sg_drift;

SG_EXPORT sg_drift* sg_drift_create(double sample_rate);
SG_EXPORT void      sg_drift_destroy(sg_drift* d);
SG_EXPORT void      sg_drift_set_scape(sg_drift* d, int scape);   // 0=rain,1=ocean,2=drone
SG_EXPORT void      sg_drift_set_bed(sg_drift* d, int on, double beat, float level); // binaural bed
SG_EXPORT void      sg_drift_set_tone(sg_drift* d, double hz, float level);          // tone layer (hz<=0 off)
SG_EXPORT void      sg_drift_set_scape_level(sg_drift* d, float level);              // soundscape volume 0..1
SG_EXPORT void      sg_drift_set_space(sg_drift* d, int on);                         // room reverb on/off
SG_EXPORT void      sg_drift_set_space_amount(sg_drift* d, float amount);            // room reverb amount 0..1
SG_EXPORT int       sg_drift_load_file(sg_drift* d, const char* path);               // drop in your own track (1 ok, 0 fail)
SG_EXPORT void      sg_drift_set_file_level(sg_drift* d, float level);               // dropped-file mix level
SG_EXPORT void      sg_drift_clear_file(sg_drift* d);
SG_EXPORT void      sg_drift_set_volume(sg_drift* d, int level);
SG_EXPORT int       sg_drift_play(sg_drift* d);
SG_EXPORT void      sg_drift_stop(sg_drift* d);
SG_EXPORT int       sg_drift_is_playing(sg_drift* d);
SG_EXPORT void      sg_drift_begin_sleep_fade(sg_drift* d, double seconds);
SG_EXPORT void      sg_drift_render_offline(sg_drift* d, float* out_l, float* out_r, int frames);

// ---------------------------------------------------------------------------
// Module 2.10 — Voice recorder (separate handle). On-device only.
// ---------------------------------------------------------------------------
typedef struct sg_voice sg_voice;

SG_EXPORT sg_voice* sg_voice_create(double sample_rate);
SG_EXPORT void      sg_voice_destroy(sg_voice* v);

SG_EXPORT int    sg_voice_start_record(sg_voice* v);      // 1 if mic opened
SG_EXPORT void   sg_voice_stop_record(sg_voice* v);
SG_EXPORT int    sg_voice_is_recording(sg_voice* v);
SG_EXPORT double sg_voice_recorded_seconds(sg_voice* v);
SG_EXPORT int    sg_voice_take_frames(sg_voice* v);
SG_EXPORT int    sg_voice_copy_take(sg_voice* v, float* out, int max_frames);
SG_EXPORT int    sg_voice_load_file(sg_voice* v, const char* path);

SG_EXPORT int    sg_voice_play(sg_voice* v);
SG_EXPORT void   sg_voice_stop(sg_voice* v);
SG_EXPORT int    sg_voice_is_playing(sg_voice* v);
SG_EXPORT void   sg_voice_begin_sleep_fade(sg_voice* v, double seconds);

SG_EXPORT void   sg_voice_set_rumble(sg_voice* v, int on);
SG_EXPORT void   sg_voice_set_gate(sg_voice* v, int on);
SG_EXPORT void   sg_voice_set_gate_depth(sg_voice* v, float d);
SG_EXPORT void   sg_voice_set_eq(sg_voice* v, int band, float db);
SG_EXPORT void   sg_voice_set_voice_volume(sg_voice* v, float vol);
SG_EXPORT void   sg_voice_set_loop(sg_voice* v, int on);
SG_EXPORT void   sg_voice_set_background(sg_voice* v, int scape, float level); // scape<0 = off
SG_EXPORT void   sg_voice_set_tone(sg_voice* v, double hz, float level);       // tone layer (hz<=0 off)
SG_EXPORT void   sg_voice_set_binaural(sg_voice* v, double carrier, double beat, float level); // binaural bed (level<=0 off)
SG_EXPORT void   sg_voice_set_volume(sg_voice* v, int level);

SG_EXPORT void   sg_voice_render_offline(sg_voice* v, float* out_l, float* out_r, int frames);

// ---------------------------------------------------------------------------
// Module 5.12 — Meditation composer scene (multi-layer mixer).
// ---------------------------------------------------------------------------
typedef struct sg_scene sg_scene;

SG_EXPORT sg_scene* sg_scene_create(double sample_rate);
SG_EXPORT void      sg_scene_destroy(sg_scene* s);
SG_EXPORT int       sg_scene_add_tone(sg_scene* s, double hz, float level);          // -> layer id
SG_EXPORT int       sg_scene_add_element(sg_scene* s, int kind, float level);        // built-in instrument (0..7)
SG_EXPORT int       sg_scene_add_binaural(sg_scene* s, double carrier, double beat, float level); // -> layer id (binaural beat)
SG_EXPORT int       sg_scene_add_soundscape(sg_scene* s, int scape, float level);    // -> layer id
SG_EXPORT int       sg_scene_add_file(sg_scene* s, const char* path, int loop, float level); // -> id (0 fail)
SG_EXPORT void      sg_scene_set_layer_level(sg_scene* s, int id, float level);
SG_EXPORT void      sg_scene_set_layer_position(sg_scene* s, int id, double az, double el, double dist); // 3D place (az 0=front +right, el +pi/2=above, dist 1=ref)
SG_EXPORT void      sg_scene_set_layer_spatial(sg_scene* s, int id, int on);
SG_EXPORT void      sg_scene_set_layer_orbit(sg_scene* s, int id, int on, double revs_per_sec);
SG_EXPORT void      sg_scene_set_layer_schedule(sg_scene* s, int id, double start, double fade_in, double stop, double fade_out);
/* Clips: several placements of one track's source on the timeline. A track with
   no clips falls back to the single schedule above. len<=0 = runs to the end. */
SG_EXPORT int  sg_scene_clip_add(sg_scene* s, int layer_id, double start, double len,
                                 double src_offset, double fade_in, double fade_out, float gain);
SG_EXPORT int  sg_scene_clip_update(sg_scene* s, int layer_id, int index, double start, double len,
                                    double src_offset, double fade_in, double fade_out, float gain);
SG_EXPORT int  sg_scene_clip_remove(sg_scene* s, int layer_id, int index);
SG_EXPORT void sg_scene_clip_clear(sg_scene* s, int layer_id);
SG_EXPORT int  sg_scene_clip_count(sg_scene* s, int layer_id);
/* 1 = an empty clip list means SILENT (the arrangement view's model). */
SG_EXPORT void sg_scene_set_layer_clip_mode(sg_scene* s, int layer_id, int on);
/* Atomic whole-lane rewrite: stage_begin, N x stage_add, stage_commit. Replaces
   clear + N adds, which let the audio callback see a momentarily EMPTY lane. */
SG_EXPORT void sg_scene_clips_stage_begin(sg_scene* s);
SG_EXPORT void sg_scene_clips_stage_add(sg_scene* s, double start, double len,
                                        double src_offset, double fade_in, double fade_out, float gain);
SG_EXPORT void sg_scene_clips_stage_commit(sg_scene* s, int layer_id);
/* Reset the scene for an offline render (what export does internally): playhead
   to 0, effects cleared, each layer's gain snapped to the envelope at t=0. */
SG_EXPORT void sg_scene_begin_offline(sg_scene* s);
SG_EXPORT double    sg_scene_position(sg_scene* s);
SG_EXPORT void      sg_scene_seek(sg_scene* s, double sec);
SG_EXPORT void      sg_scene_set_layer_loop(sg_scene* s, int id, int on);
SG_EXPORT void      sg_scene_set_layer_binaural(sg_scene* s, int id, double carrier, double beat);
SG_EXPORT void      sg_scene_remove_layer(sg_scene* s, int id);
SG_EXPORT void      sg_scene_clear(sg_scene* s);
SG_EXPORT int       sg_scene_layer_count(sg_scene* s);
SG_EXPORT int       sg_scene_play(sg_scene* s);
SG_EXPORT void      sg_scene_stop(sg_scene* s);
SG_EXPORT int       sg_scene_is_playing(sg_scene* s);
SG_EXPORT void      sg_scene_set_volume(sg_scene* s, int level);
SG_EXPORT void      sg_scene_set_reverb(sg_scene* s, float amount); // 0=dry .. 1=default .. 2=spacious
SG_EXPORT void      sg_scene_render_offline(sg_scene* s, float* out_l, float* out_r, int frames);

// Export the configured mix to an MP3 file (1 ok, 0 fail). seconds = length to render.
SG_EXPORT int       sg_scene_export_mp3(sg_scene* s, const char* path, double seconds, int bitrate_kbps);
SG_EXPORT int       sg_drift_export_mp3(sg_drift* d, const char* path, double seconds, int bitrate_kbps);
SG_EXPORT int       sg_voice_export_mp3(sg_voice* v, const char* path, double seconds, int bitrate_kbps);

// ---- Sound Amplifier (live mic -> earbuds boost; HearEngine) ----
typedef struct sg_hear sg_hear;
SG_EXPORT sg_hear* sg_hear_create(double sample_rate);
SG_EXPORT void     sg_hear_destroy(sg_hear* h);
SG_EXPORT int      sg_hear_start(sg_hear* h);              // 1 if the duplex device opened
SG_EXPORT void     sg_hear_stop(sg_hear* h);
SG_EXPORT int      sg_hear_is_running(sg_hear* h);
SG_EXPORT void     sg_hear_set_boost(sg_hear* h, int level);      // 0..11 (3 dB/step)
SG_EXPORT void     sg_hear_set_balance(sg_hear* h, float balance); // -1..+1
SG_EXPORT void     sg_hear_set_eq(sg_hear* h, int band, float db);
SG_EXPORT void     sg_hear_set_gate(sg_hear* h, int on);
// Offline chain render for tests: mono in -> stereo out.
SG_EXPORT void     sg_hear_process_offline(sg_hear* h, const float* mono_in,
                                           float* out_l, float* out_r, int frames);

#ifdef __cplusplus
}
#endif
#endif // SG_CAPI_H
