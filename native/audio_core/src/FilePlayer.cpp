#include "sg/FilePlayer.h"
#include "miniaudio.h"
#include "sg/AudioBuffer.h"
#include <algorithm>
#include <thread>
#include <chrono>
#include <cmath>
#ifdef __ANDROID__
#include <sys/resource.h>
#endif

namespace sg {

FilePlayer::FilePlayer(double sampleRate) : sampleRate_(sampleRate) {
    eq_.setSampleRate(sampleRate_);
    vinyl_.setSampleRate(sampleRate_);
    reverb_.setSampleRate(sampleRate_);
    reverb_.setRoomSize(0.7f);
    reverb_.setDamping(0.5f);
    eightD_.setSampleRate(sampleRate_);
    eightD_.setMovement(0.3f);
    bed_.setSampleRate(sampleRate_);
    bed_.setCarrier(200.0);
    bed_.setBeat(10.0);
    masterGain_.setSampleRate(sampleRate_);
    masterGain_.setTimeMs(12.0);
    masterGain_.snapTo(volumeGain(volumeLevel_)); // full level for offline render
}

FilePlayer::~FilePlayer() { pause(); }

void FilePlayer::ensureTemp(int frames) {
    if (static_cast<int>(srcL_.size()) < frames) {
        srcL_.assign(frames, 0.0f);
        srcR_.assign(frames, 0.0f);
        spaceMono_.assign(frames, 0.0f);
    }
}

// Decode straight into deinterleaved L/R. Reserves from the known length to
// avoid reallocation churn, and bails fast if a newer load request supersedes us.
bool FilePlayer::decodeFile(const char* path, int gen, std::atomic<int>& genRef,
                            std::vector<float>& outL, std::vector<float>& outR, long long& frames) {
    ma_decoder_config cfg = ma_decoder_config_init(ma_format_f32, 2, static_cast<ma_uint32>(sampleRate_));
    ma_decoder dec;
    if (ma_decoder_init_file(path, &cfg, &dec) != MA_SUCCESS) return false;
    ma_uint64 lenFrames = 0;
    if (ma_decoder_get_length_in_pcm_frames(&dec, &lenFrames) == MA_SUCCESS && lenFrames > 0) {
        outL.reserve(static_cast<size_t>(lenFrames));
        outR.reserve(static_cast<size_t>(lenFrames));
    }
    const ma_uint64 chunk = 8192;
    std::vector<float> tmp(static_cast<size_t>(chunk) * 2);
    long long total = 0;
    for (;;) {
        ma_uint64 got = 0;
        ma_result r = ma_decoder_read_pcm_frames(&dec, tmp.data(), chunk, &got);
        for (ma_uint64 i = 0; i < got; ++i) {
            outL.push_back(tmp[static_cast<size_t>(i) * 2]);
            outR.push_back(tmp[static_cast<size_t>(i) * 2 + 1]);
        }
        total += static_cast<long long>(got);
        if (gen != genRef.load()) { ma_decoder_uninit(&dec); return false; } // superseded
        if (r != MA_SUCCESS || got < chunk) break;
    }
    ma_decoder_uninit(&dec);
    frames = total;
    return total > 0;
}

double FilePlayer::currentFactor() const {
    return (tuningA_ / 440.0) * std::pow(2.0, cents_ / 1200.0);
}

// Offline pitch shift of a whole buffer using a local stretch instance (so it
// never races the audio thread). Skips the shifter's latency so the start lines up.
bool FilePlayer::renderPitchOffline(const std::vector<float>& iL, const std::vector<float>& iR,
                                    std::vector<float>& oL, std::vector<float>& oR, double factor,
                                    int gen, std::atomic<int>* genRef) {
    const long long N = static_cast<long long>(iL.size());
    oL.assign(static_cast<size_t>(N), 0.0f);
    oR.assign(static_cast<size_t>(N), 0.0f);
    PitchShifter ps;
    ps.prepare(sampleRate_, 2);
    ps.setFactor(factor);
    const long long lat = ps.latencySamples();
    const int chunk = 8192;
    std::vector<float> inL(chunk), inR(chunk), outL(chunk), outR(chunk);
    long long inPos = 0, produced = 0, written = 0;
    const long long guard = N + lat + 8LL * chunk;
    while (written < N && produced < guard) {
        // Superseded (user skipped, retuned again, changed track)? Stop now and
        // hand back the ~174 MB immediately rather than grinding through the
        // remaining seconds of a render nobody will use.
        if (genRef && gen != genRef->load()) {
            std::vector<float>().swap(oL);
            std::vector<float>().swap(oR);
            return false;
        }
        for (int k = 0; k < chunk; ++k) {
            const long long idx = inPos + k;
            if (idx < N) { inL[k] = iL[static_cast<size_t>(idx)]; inR[k] = iR[static_cast<size_t>(idx)]; }
            else { inL[k] = 0.0f; inR[k] = 0.0f; }
        }
        const float* inP[2] = { inL.data(), inR.data() };
        float* outP[2] = { outL.data(), outR.data() };
        ps.process(inP, outP, chunk);
        for (int k = 0; k < chunk && written < N; ++k) {
            const long long gp = produced + k;
            if (gp >= lat) { oL[static_cast<size_t>(written)] = outL[k]; oR[static_cast<size_t>(written)] = outR[k]; ++written; }
        }
        produced += chunk;
        inPos += chunk;
        // Sleep (not just yield) between chunks so this background full-song render
        // never saturates a CPU core mid-playback and starves the audio thread —
        // that was the cause of the occasional "blurb" in the middle of a song.
        // This path is only the next-track preload / a tuning change, both of which
        // have plenty of time, so spreading the work out costs nothing audible.
        std::this_thread::sleep_for(std::chrono::milliseconds(2));
    }
    // Short fade in/out (~30 ms) to mask any warm-up/tail transient from the
    // pitch shifter so retuned tracks don't "blip" at the very start or end.
    const long long F = std::min<long long>(static_cast<long long>(0.03 * sampleRate_), N / 4);
    for (long long i = 0; i < F; ++i) {
        const float g = static_cast<float>(i) / static_cast<float>(F);
        oL[static_cast<size_t>(i)] *= g;            oR[static_cast<size_t>(i)] *= g;
        oL[static_cast<size_t>(N - 1 - i)] *= g;    oR[static_cast<size_t>(N - 1 - i)] *= g;
    }
    return true;
}

// Decode (and, if retuning, pitch-render) on a background thread, then swap in.
// preservePos=true (a tuning change) keeps the current track playing untouched
// and swaps to the retuned buffer at the LIVE position — no silence, no reset.
void FilePlayer::spawnLoad(const std::string& path, bool preservePos) {
    if (path.empty()) return;
    const int gen = ++loadGen_;
    const double factor = currentFactor();
    if (!preservePos) {
        // New track / skip: silence instantly so the new one slots in when ready.
        std::lock_guard<std::mutex> lk(mtx_);
        loaded_ = false; playhead_ = 0; total_ = 0; rendered_ = 0; rendering_.store(false);
    }
    std::string p(path);
    std::thread([this, p, gen, factor, preservePos]() {
#ifdef __ANDROID__
        setpriority(PRIO_PROCESS, 0, 5); // a bit below the audio thread
#endif
        // ---- tuning change (preservePos): decode fully, render off to the side,
        //      then swap at the live position so the old track plays gap-free ----
        if (preservePos) {
            std::vector<float> dL, dR;
            long long n = 0;
            if (!decodeFile(p.c_str(), gen, loadGen_, dL, dR, n)) return;
            std::vector<float> L, R;
            if (std::fabs(factor - 1.0) < 1e-4) { L = std::move(dL); R = std::move(dR); }
            else { if (!renderPitchOffline(dL, dR, L, R, factor, gen, &loadGen_)) return; }
            bool startNeeded = false;
            {
                std::lock_guard<std::mutex> lk(mtx_);
                if (gen != loadGen_.load()) return;
                const long long nt = static_cast<long long>(L.size());
                bufL_ = std::move(L); bufR_ = std::move(R);
                total_ = nt; renderedLo_ = 0; rendered_ = nt; rendering_.store(false);
                playhead_ = std::min(playhead_, nt); loaded_ = true;
                startNeeded = !playing_;
            }
            if (gen == loadGen_.load() && startNeeded) start();
            return;
        }

        // ---- new track: PROGRESSIVE decode (+ pitch render) — playback begins as
        //      soon as the first chunk is ready, the rest streams in behind the
        //      playhead. This is what makes first-play / skip / album-switch snappy
        //      even at 432 (no waiting for the whole file to decode up front).
        ma_decoder_config dcfg = ma_decoder_config_init(ma_format_f32, 2, static_cast<ma_uint32>(sampleRate_));
        ma_decoder dec;
        if (ma_decoder_init_file(p.c_str(), &dcfg, &dec) != MA_SUCCESS) return;
        ma_uint64 lenFrames = 0;
        ma_decoder_get_length_in_pcm_frames(&dec, &lenFrames);
        const long long n = static_cast<long long>(lenFrames); // est. length (0 if unknown)
        {
            std::lock_guard<std::mutex> lk(mtx_);
            if (gen != loadGen_.load()) { ma_decoder_uninit(&dec); return; }
            bufL_.clear(); bufR_.clear();
            if (n > 0) { bufL_.reserve(static_cast<size_t>(n)); bufR_.reserve(static_cast<size_t>(n)); }
            total_ = n > 0 ? n : 1; renderedLo_ = 0; rendered_ = 0; rendering_.store(true);
            playhead_ = 0; loaded_ = true;
            eq_.reset(); reverb_.reset(); eightD_.reset();
        }
        if (gen == loadGen_.load() && !playing_) start(); // device runs; renderBlock waits on rendered_

        const bool retune = std::fabs(factor - 1.0) >= 1e-4;
        const ma_uint64 chunk = 8192;
        std::vector<float> tmp(static_cast<size_t>(chunk) * 2);
        long long written = 0;

        if (!retune) {
            // Straight progressive decode — append each decoded chunk as it arrives.
            for (;;) {
                if (gen != loadGen_.load()) { ma_decoder_uninit(&dec); return; }
                ma_uint64 got = 0;
                ma_result r = ma_decoder_read_pcm_frames(&dec, tmp.data(), chunk, &got);
                {
                    std::lock_guard<std::mutex> lk(mtx_);
                    if (gen != loadGen_.load()) { ma_decoder_uninit(&dec); return; }
                    for (ma_uint64 i = 0; i < got; ++i) {
                        bufL_.push_back(tmp[static_cast<size_t>(i) * 2]);
                        bufR_.push_back(tmp[static_cast<size_t>(i) * 2 + 1]);
                        ++written;
                    }
                    rendered_ = written;
                }
                if (r != MA_SUCCESS || got < chunk) break;
                std::this_thread::yield();
            }
        } else {
            // Progressive pitch render: feed decoded chunks (then zeros past EOF to
            // flush the shifter tail) and append the shifted output as it's produced.
            PitchShifter ps; ps.prepare(sampleRate_, 2); ps.setFactor(factor);
            const long long lat = ps.latencySamples();
            const long long target = n > 0 ? n : 0; // pitch shift preserves duration
            const long long fadeF = n > 0 ? std::min<long long>(static_cast<long long>(0.03 * sampleRate_), n / 4)
                                          : static_cast<long long>(0.03 * sampleRate_);
            std::vector<float> inL(chunk), inR(chunk), outCL(chunk), outCR(chunk);
            long long produced = 0;
            const long long guard = (n > 0 ? n : 0) + lat + 64LL * chunk;
            bool decEof = false;
            while ((target == 0 ? !decEof : written < target) && produced < guard) {
                if (gen != loadGen_.load()) { ma_decoder_uninit(&dec); return; }
                ma_uint64 got = 0;
                if (!decEof) {
                    ma_result r = ma_decoder_read_pcm_frames(&dec, tmp.data(), chunk, &got);
                    if (r != MA_SUCCESS || got < chunk) decEof = true;
                }
                for (ma_uint64 k = 0; k < chunk; ++k) {
                    if (k < got) { inL[k] = tmp[static_cast<size_t>(k) * 2]; inR[k] = tmp[static_cast<size_t>(k) * 2 + 1]; }
                    else { inL[k] = 0.0f; inR[k] = 0.0f; }
                }
                const float* inP[2] = { inL.data(), inR.data() };
                float* outP[2] = { outCL.data(), outCR.data() };
                ps.process(inP, outP, static_cast<int>(chunk));
                {
                    std::lock_guard<std::mutex> lk(mtx_);
                    if (gen != loadGen_.load()) { ma_decoder_uninit(&dec); return; }
                    for (ma_uint64 k = 0; k < chunk; ++k) {
                        if (target != 0 && written >= target) break;
                        const long long gp = produced + static_cast<long long>(k);
                        if (gp < lat) continue;
                        float gl = outCL[k], gr = outCR[k];
                        if (written < fadeF) { const float g = static_cast<float>(written) / static_cast<float>(fadeF); gl *= g; gr *= g; }
                        else if (target != 0 && written >= target - fadeF) {
                            float g = static_cast<float>(target - 1 - written) / static_cast<float>(fadeF);
                            if (g < 0.0f) g = 0.0f; gl *= g; gr *= g;
                        }
                        bufL_.push_back(gl); bufR_.push_back(gr); ++written;
                    }
                    rendered_ = written;
                }
                produced += chunk;
                std::this_thread::yield();
            }
        }
        ma_decoder_uninit(&dec);
        {
            std::lock_guard<std::mutex> lk(mtx_);
            if (gen == loadGen_.load()) {
                total_ = written > 0 ? written : total_;
                rendered_ = written;
                rendering_.store(false);
            }
        }
    }).detach();
}

// Re-pitch the current buffer IN PLACE so a tuning change is heard immediately.
// We render from the live playhead forward first (the audible part), then backfill
// [0, startAt) so seeking back is also retuned. The buffer stays full-length and
// playable throughout (rendering_ stays false), so there's no stall — only the
// brief, expected "stretch" at the moment of the switch.
void FilePlayer::spawnRetuneInPlace() {
    std::string path;
    long long startAt = 0, totalAtStart = 0;
    double factor = 1.0;
    bool busy = false;
    {
        std::lock_guard<std::mutex> lk(mtx_);
        path = curPath_;
        if (path.empty() || !loaded_ || total_ <= 0) return;
        if (rendering_.load()) busy = true; // a progressive load is still streaming in
        startAt = playhead_;
        totalAtStart = total_;
        factor = currentFactor();
        // The retune re-renders the WHOLE buffer from the file (audible region
        // then backfill), so the full track becomes playable again — reset the
        // ready window to the whole buffer (it may have been re-anchored by a seek).
        renderedLo_ = 0; rendered_ = totalAtStart;
    }
    // Edge case: the track is still buffering its first seconds — fall back to the
    // safe full render-and-swap path rather than racing the in-flight loader.
    if (busy) { spawnLoad(path, true); return; }

    const int gen = ++loadGen_;
    std::thread([this, path, gen, factor, startAt, totalAtStart]() {
#ifdef __ANDROID__
        setpriority(PRIO_PROCESS, 0, 4); // just under the audio thread — finish fast
#endif
        const bool retune = std::fabs(factor - 1.0) >= 1e-4;
        const long long fadeF = static_cast<long long>(0.015 * sampleRate_); // 15 ms boundary mask

        auto renderRegion = [&](long long from, long long to, bool isEnd) -> bool {
            if (from >= to) return true;
            ma_decoder_config dcfg = ma_decoder_config_init(ma_format_f32, 2, static_cast<ma_uint32>(sampleRate_));
            ma_decoder dec;
            if (ma_decoder_init_file(path.c_str(), &dcfg, &dec) != MA_SUCCESS) return false;
            ma_decoder_seek_to_pcm_frame(&dec, static_cast<ma_uint64>(from));
            const ma_uint64 chunk = 8192;
            std::vector<float> tmp(static_cast<size_t>(chunk) * 2);
            if (!retune) {
                long long w = from;
                for (;;) {
                    if (gen != loadGen_.load()) { ma_decoder_uninit(&dec); return false; }
                    ma_uint64 got = 0;
                    ma_result r = ma_decoder_read_pcm_frames(&dec, tmp.data(), chunk, &got);
                    {
                        std::lock_guard<std::mutex> lk(mtx_);
                        if (gen != loadGen_.load()) { ma_decoder_uninit(&dec); return false; }
                        for (ma_uint64 i = 0; i < got && w < to && w < static_cast<long long>(bufL_.size()); ++i, ++w) {
                            float gl = tmp[static_cast<size_t>(i) * 2], gr = tmp[static_cast<size_t>(i) * 2 + 1];
                            const long long d = w - from;
                            if (d < fadeF) { const float g = static_cast<float>(d) / static_cast<float>(fadeF); gl *= g; gr *= g; }
                            else if (isEnd && w >= to - fadeF) { float g = static_cast<float>(to - 1 - w) / static_cast<float>(fadeF); if (g < 0) g = 0; gl *= g; gr *= g; }
                            bufL_[static_cast<size_t>(w)] = gl; bufR_[static_cast<size_t>(w)] = gr;
                        }
                    }
                    if (r != MA_SUCCESS || got < chunk || w >= to) break;
                    std::this_thread::yield();
                }
                ma_decoder_uninit(&dec);
                return true;
            }
            PitchShifter ps; ps.prepare(sampleRate_, 2); ps.setFactor(factor);
            const long long lat = ps.latencySamples();
            std::vector<float> inL(chunk), inR(chunk), outCL(chunk), outCR(chunk);
            long long produced = 0, w = from;
            bool decEof = false;
            const long long guard = (to - from) + lat + 64LL * chunk;
            while (w < to && produced < guard) {
                if (gen != loadGen_.load()) { ma_decoder_uninit(&dec); return false; }
                ma_uint64 got = 0;
                if (!decEof) { ma_result r = ma_decoder_read_pcm_frames(&dec, tmp.data(), chunk, &got); if (r != MA_SUCCESS || got < chunk) decEof = true; }
                for (ma_uint64 k = 0; k < chunk; ++k) {
                    if (k < got) { inL[k] = tmp[static_cast<size_t>(k) * 2]; inR[k] = tmp[static_cast<size_t>(k) * 2 + 1]; }
                    else { inL[k] = 0.0f; inR[k] = 0.0f; }
                }
                const float* inP[2] = { inL.data(), inR.data() };
                float* outP[2] = { outCL.data(), outCR.data() };
                ps.process(inP, outP, static_cast<int>(chunk));
                {
                    std::lock_guard<std::mutex> lk(mtx_);
                    if (gen != loadGen_.load()) { ma_decoder_uninit(&dec); return false; }
                    for (ma_uint64 k = 0; k < chunk; ++k) {
                        const long long gp = produced + static_cast<long long>(k);
                        if (gp < lat) continue;
                        if (w >= to || w >= static_cast<long long>(bufL_.size())) break;
                        float gl = outCL[k], gr = outCR[k];
                        const long long d = w - from;
                        if (d < fadeF) { const float g = static_cast<float>(d) / static_cast<float>(fadeF); gl *= g; gr *= g; }
                        else if (isEnd && w >= to - fadeF) { float g = static_cast<float>(to - 1 - w) / static_cast<float>(fadeF); if (g < 0) g = 0; gl *= g; gr *= g; }
                        bufL_[static_cast<size_t>(w)] = gl; bufR_[static_cast<size_t>(w)] = gr; ++w;
                    }
                }
                produced += chunk;
                std::this_thread::yield();
            }
            ma_decoder_uninit(&dec);
            return true;
        };

        if (!renderRegion(startAt, totalAtStart, true)) return; // audible region first
        if (gen != loadGen_.load()) return;
        renderRegion(0, startAt, false);                         // backfill earlier part
    }).detach();
}

bool FilePlayer::loadFile(const char* path) {
    const int gen = ++loadGen_;
    std::vector<float> L, R;
    long long n = 0;
    if (!decodeFile(path, gen, loadGen_, L, R, n)) return false;
    bool needsRetune;
    {
        std::lock_guard<std::mutex> lk(mtx_);
        curPath_ = path;            // so a later tuning change can re-render this file too
        bufL_ = std::move(L);
        bufR_ = std::move(R);
        total_ = n;
        renderedLo_ = 0;
        rendered_ = n;
        rendering_.store(false);
        playhead_ = 0;
        loaded_ = true;
        eq_.reset();
        reverb_.reset();
        eightD_.reset();
        needsRetune = std::fabs(currentFactor() - 1.0) > 1e-4;
    }
    // The buffer we just decoded is at its ORIGINAL pitch, so a tuning that is
    // already in effect has to be applied here. Callers cannot be relied on to
    // re-assert it: setTuning() deliberately early-outs when the value is
    // unchanged, and tuningA_ lives on the process-wide singleton — so loading a
    // second track at the same tuning would silently leave it at 440 while the
    // UI still showed "432 · Corrected". The async paths (spawnLoad,
    // preloadNext) already capture currentFactor(); this makes all three agree.
    if (needsRetune) spawnRetuneInPlace();
    return true;
}

void FilePlayer::silenceNow() {
    std::lock_guard<std::mutex> lk(mtx_);
    loaded_ = false; playhead_ = 0; total_ = 0; renderedLo_ = 0; rendered_ = 0; rendering_.store(false);
    // Actually RELEASE the ~87 MB per channel, don't just leave it allocated.
    // loaded_ is now false and the callback reads bufL_ only under this same lock
    // while loaded_ is true, so freeing here is safe. swap-with-empty because
    // std::vector::clear() keeps capacity — the whole point is to give the RAM
    // back when another module takes over the shared player.
    std::vector<float>().swap(bufL_);
    std::vector<float>().swap(bufR_);
}

void FilePlayer::loadAsyncAndPlay(const char* path) {
    if (!path || !*path) return;
    { std::lock_guard<std::mutex> lk(mtx_); curPath_ = path; }
    spawnLoad(path, false);
}

void FilePlayer::clearPreload() {
    ++nextGen_;
    std::lock_guard<std::mutex> lk(mtx_);
    nextReady_.store(false);
    // Release the preloaded track's ~87 MB per channel instead of clear()ing it
    // (which keeps capacity). This is called on every track change and every
    // module switch, so a retained preload buffer is dead weight the rest of the
    // time.
    std::vector<float>().swap(nextL_);
    std::vector<float>().swap(nextR_);
    nextTotal_ = 0;
}

void FilePlayer::preloadNext(const char* path) {
    if (!path || !*path) { clearPreload(); return; }
    const int g = ++nextGen_;
    const double factor = currentFactor();
    { std::lock_guard<std::mutex> lk(mtx_); nextReady_.store(false); }
    std::string p(path);
    std::thread([this, p, g, factor]() {
        // Lower priority so rendering the next track never starves the audio thread.
#ifdef __ANDROID__
        setpriority(PRIO_PROCESS, 0, 10);
#endif
        std::vector<float> dL, dR;
        long long n = 0;
        if (!decodeFile(p.c_str(), g, nextGen_, dL, dR, n)) return;
        std::vector<float> L, R;
        if (std::fabs(factor - 1.0) < 1e-4) { L = std::move(dL); R = std::move(dR); }
        else { if (!renderPitchOffline(dL, dR, L, R, factor, g, &nextGen_)) return; }
        std::lock_guard<std::mutex> lk(mtx_);
        if (g != nextGen_.load()) return;
        nextL_ = std::move(L); nextR_ = std::move(R);
        nextTotal_ = static_cast<long long>(nextL_.size());
        nextReady_.store(true);
    }).detach();
}

bool FilePlayer::advanceToPreloaded() {
    bool startNeeded = false;
    {
        std::lock_guard<std::mutex> lk(mtx_);
        if (!nextReady_.load()) return false;
        bufL_ = std::move(nextL_); bufR_ = std::move(nextR_);
        total_ = nextTotal_; renderedLo_ = 0; rendered_ = nextTotal_; rendering_.store(false);
        playhead_ = 0; loaded_ = true;
        nextReady_.store(false);
        startNeeded = !playing_;
    }
    if (startNeeded) start();
    return true;
}

bool FilePlayer::takeAdvanced() { return justAdvanced_.exchange(false); }

double FilePlayer::durationSeconds() const { return total_ / sampleRate_; }
double FilePlayer::positionSeconds() {
    std::lock_guard<std::mutex> lk(mtx_);
    return playhead_ / sampleRate_;
}

void FilePlayer::renderBlock(float* L, float* R, int frames) {
    std::lock_guard<std::mutex> lk(mtx_);
    ensureTemp(frames);
    if (!loaded_) {
        for (int i = 0; i < frames; ++i) { L[i] = 0.0f; R[i] = 0.0f; }
        return;
    }
    // Fill the block sample-accurately. Read only the part rendered so far; if a
    // progressive render hasn't caught up yet, output brief silence and wait. When
    // the track ends and a preloaded next is ready, swap it in — TRUE gapless.
    for (int i = 0; i < frames; ) {
        if (playhead_ >= renderedLo_ && playhead_ < rendered_) {
            srcL_[i] = bufL_[static_cast<size_t>(playhead_)];
            srcR_[i] = bufR_[static_cast<size_t>(playhead_)];
            ++playhead_; ++i;
        } else if (rendering_.load() && playhead_ < total_) {
            srcL_[i] = 0.0f; srcR_[i] = 0.0f; ++i; // render catching up (forward or after a seek) — wait
        } else if (playhead_ >= total_ && nextReady_.load()) {
            bufL_ = std::move(nextL_); bufR_ = std::move(nextR_);
            total_ = nextTotal_; renderedLo_ = 0; rendered_ = nextTotal_; rendering_.store(false);
            playhead_ = 0;
            nextReady_.store(false);
            justAdvanced_.store(true); // tell the UI to update the now-playing info
        } else {
            srcL_[i] = 0.0f; srcR_[i] = 0.0f; ++i; // truly ended (no next)
        }
    }

    // The tuning/pitch shift is baked into the buffer at load time, so playback
    // does NO realtime pitch work — keeps 432 retunes glitch-free.
    for (int i = 0; i < frames; ++i) { L[i] = srcL_[i]; R[i] = srcR_[i]; }
    eq_.process(L, R, frames);           // tone shaping
    vinyl_.process(L, R, frames);        // vinyl color (passthrough when off)
    eightD_.process(L, R, frames);       // 8D orbit (passthrough when off)
    if (spaceOn_) {                      // clean "Space": stereo widen + room (no delay warble)
        const float amt = spaceAmt_;
        for (int i = 0; i < frames; ++i) spaceMono_[i] = (L[i] + R[i]) * 0.5f;
        const float w = 1.0f + amt * 0.5f; // gentle mid/side widening
        for (int i = 0; i < frames; ++i) {
            const float mid = (L[i] + R[i]) * 0.5f;
            const float side = (L[i] - R[i]) * 0.5f * w;
            L[i] = mid + side; R[i] = mid - side;
        }
        reverb_.processAdd(spaceMono_.data(), L, R, frames, amt * 0.55f);
    }
    if (bedOn_) {
        bed_.setChannelGains(bedLevel_, bedLevel_);
        bed_.render(L, R, frames);        // adds binaural tone bed under the track
    }
    for (int i = 0; i < frames; ++i) {
        const float m = masterGain_.next();
        L[i] = limiter_.process(L[i] * m);
        R[i] = limiter_.process(R[i] * m);
    }
}

void FilePlayer::renderInterleaved(float* out, int frames) {
    if (static_cast<int>(cbL_.size()) < frames) { cbL_.assign(frames, 0.0f); cbR_.assign(frames, 0.0f); }
    renderBlock(cbL_.data(), cbR_.data(), frames);
    for (int i = 0; i < frames; ++i) { out[2 * i] = cbL_[i]; out[2 * i + 1] = cbR_[i]; }
}

static void fpCallback(ma_device* dev, void* out, const void* /*in*/, ma_uint32 n) {
    auto* self = static_cast<FilePlayer*>(dev->pUserData);
    if (self) self->renderInterleaved(static_cast<float*>(out), static_cast<int>(n));
}

bool FilePlayer::start() {
    if (playing_) return true;
    ma_device_config cfg = ma_device_config_init(ma_device_type_playback);
    cfg.playback.format   = ma_format_f32;
    cfg.playback.channels = 2;
    cfg.sampleRate        = static_cast<ma_uint32>(sampleRate_);
    cfg.dataCallback      = fpCallback;
    cfg.pUserData         = this;
    cfg.performanceProfile       = ma_performance_profile_conservative;
    // Music has no realtime interaction, so trade a little latency for a deeper
    // buffer — extra headroom rides out the odd CPU spike (e.g. a background
    // preload render) without the audio dropping out mid-song. Deepened 6→8
    // periods (~240 ms) after skip reports on a budget phone (Redmi 14C):
    // period SIZE stays 30 ms so callback cadence and start latency are
    // unchanged; the extra periods are pure underrun cushion.
    cfg.periodSizeInMilliseconds = 30;
    cfg.periods = 8;
    // Put output on Android's MEDIA stream so the phone's volume buttons control
    // it (and it ducks/pauses correctly). Ignored on desktop.
    cfg.aaudio.usage     = ma_aaudio_usage_media;
    cfg.opensl.streamType = ma_opensl_stream_type_media;

    auto* device = new ma_device();
    if (ma_device_init(nullptr, &cfg, device) != MA_SUCCESS) { delete device; return false; }
    { std::lock_guard<std::mutex> lk(mtx_); masterGain_.snapTo(0.0f); masterGain_.setTarget(volumeGain(volumeLevel_)); }
    if (ma_device_start(device) != MA_SUCCESS) { ma_device_uninit(device); delete device; return false; }
    device_  = device;
    playing_ = true;
    return true;
}

void FilePlayer::pause() {
    if (!device_) { playing_ = false; return; }
    { std::lock_guard<std::mutex> lk(mtx_); masterGain_.setTarget(0.0f); }
    std::this_thread::sleep_for(std::chrono::milliseconds(60));
    auto* device = static_cast<ma_device*>(device_);
    ma_device_uninit(device);
    delete device;
    device_  = nullptr;
    playing_ = false;
}

void FilePlayer::seekSeconds(double s) {
    bool needRender = false;
    long long target = 0;
    {
        std::lock_guard<std::mutex> lk(mtx_);
        target = std::max(0LL, std::min(static_cast<long long>(s * sampleRate_), total_));
        playhead_ = target;
        eq_.reset();
        reverb_.reset();
        eightD_.reset();
        // In the ready window -> instant. Otherwise the buffer hasn't been
        // rendered there yet (a long 432 song still rendering, or seeking back
        // out of a re-anchored window): render from the seek point so audio
        // resumes right away instead of waiting for the sequential render.
        if (!(target >= renderedLo_ && target < rendered_) && loaded_ && total_ > 0 && !curPath_.empty()) {
            needRender = true;
        }
    }
    if (needRender) spawnSeekRender(target);
}

// Cancel any in-flight load and render the track forward from `startAt`, growing
// the ready window so playback resumes at the seek point within a fraction of a
// second (one decode chunk, +pitch-shifter latency at 432) rather than after the
// whole rest of the track is sequentially rendered.
void FilePlayer::spawnSeekRender(long long startAt) {
    std::string path;
    long long tot = 0;
    double factor = 1.0;
    {
        std::lock_guard<std::mutex> lk(mtx_);
        path = curPath_;
        tot = total_;
        if (path.empty() || !loaded_ || tot <= 0) return;
        if (startAt < 0) startAt = 0;
        if (startAt > tot) startAt = tot;
        factor = currentFactor();
        // Make the buffer full-length so we can write at absolute indices from
        // the seek point (a still-streaming load may have only grown part-way).
        if (static_cast<long long>(bufL_.size()) < tot) {
            bufL_.resize(static_cast<size_t>(tot), 0.0f);
            bufR_.resize(static_cast<size_t>(tot), 0.0f);
        }
        renderedLo_ = startAt;       // window re-anchors at the seek point
        rendered_   = startAt;       // nothing past it is ready yet
        playhead_   = std::min(playhead_, tot);
        rendering_.store(true);
    }
    const int gen = ++loadGen_;      // cancels the in-flight sequential load
    std::thread([this, path, gen, factor, startAt, tot]() {
#ifdef __ANDROID__
        setpriority(PRIO_PROCESS, 0, 4); // just under the audio thread — finish fast
#endif
        const bool retune = std::fabs(factor - 1.0) >= 1e-4;
        const long long fadeF = static_cast<long long>(0.015 * sampleRate_); // 15ms fade-in at the seek edge
        ma_decoder_config dcfg = ma_decoder_config_init(ma_format_f32, 2, static_cast<ma_uint32>(sampleRate_));
        ma_decoder dec;
        if (ma_decoder_init_file(path.c_str(), &dcfg, &dec) != MA_SUCCESS) {
            std::lock_guard<std::mutex> lk(mtx_); if (gen == loadGen_.load()) rendering_.store(false); return;
        }
        ma_decoder_seek_to_pcm_frame(&dec, static_cast<ma_uint64>(startAt));
        const ma_uint64 chunk = 8192;
        std::vector<float> tmp(static_cast<size_t>(chunk) * 2);

        if (!retune) {
            long long w = startAt;
            for (;;) {
                if (gen != loadGen_.load()) { ma_decoder_uninit(&dec); return; }
                ma_uint64 got = 0;
                ma_result r = ma_decoder_read_pcm_frames(&dec, tmp.data(), chunk, &got);
                {
                    std::lock_guard<std::mutex> lk(mtx_);
                    if (gen != loadGen_.load()) { ma_decoder_uninit(&dec); return; }
                    for (ma_uint64 i = 0; i < got && w < tot && w < static_cast<long long>(bufL_.size()); ++i, ++w) {
                        float gl = tmp[static_cast<size_t>(i) * 2], gr = tmp[static_cast<size_t>(i) * 2 + 1];
                        const long long d = w - startAt;
                        if (d < fadeF) { const float g = static_cast<float>(d) / static_cast<float>(fadeF); gl *= g; gr *= g; }
                        bufL_[static_cast<size_t>(w)] = gl; bufR_[static_cast<size_t>(w)] = gr;
                    }
                    rendered_ = w;
                }
                if (r != MA_SUCCESS || got < chunk || w >= tot) break;
                std::this_thread::yield();
            }
        } else {
            PitchShifter ps; ps.prepare(sampleRate_, 2); ps.setFactor(factor);
            const long long lat = ps.latencySamples();
            std::vector<float> inL(chunk), inR(chunk), outCL(chunk), outCR(chunk);
            long long produced = 0, w = startAt;
            bool decEof = false;
            const long long guard = (tot - startAt) + lat + 64LL * chunk;
            while (w < tot && produced < guard) {
                if (gen != loadGen_.load()) { ma_decoder_uninit(&dec); return; }
                ma_uint64 got = 0;
                if (!decEof) { ma_result r = ma_decoder_read_pcm_frames(&dec, tmp.data(), chunk, &got); if (r != MA_SUCCESS || got < chunk) decEof = true; }
                for (ma_uint64 k = 0; k < chunk; ++k) {
                    if (k < got) { inL[k] = tmp[static_cast<size_t>(k) * 2]; inR[k] = tmp[static_cast<size_t>(k) * 2 + 1]; }
                    else { inL[k] = 0.0f; inR[k] = 0.0f; }
                }
                const float* inP[2] = { inL.data(), inR.data() };
                float* outP[2] = { outCL.data(), outCR.data() };
                ps.process(inP, outP, static_cast<int>(chunk));
                {
                    std::lock_guard<std::mutex> lk(mtx_);
                    if (gen != loadGen_.load()) { ma_decoder_uninit(&dec); return; }
                    for (ma_uint64 k = 0; k < chunk; ++k) {
                        const long long gp = produced + static_cast<long long>(k);
                        if (gp < lat) continue;
                        if (w >= tot || w >= static_cast<long long>(bufL_.size())) break;
                        float gl = outCL[k], gr = outCR[k];
                        const long long d = w - startAt;
                        if (d < fadeF) { const float g = static_cast<float>(d) / static_cast<float>(fadeF); gl *= g; gr *= g; }
                        bufL_[static_cast<size_t>(w)] = gl; bufR_[static_cast<size_t>(w)] = gr; ++w;
                    }
                    rendered_ = w;
                }
                produced += chunk;
                std::this_thread::yield();
            }
        }
        ma_decoder_uninit(&dec);
        { std::lock_guard<std::mutex> lk(mtx_); if (gen == loadGen_.load()) rendering_.store(false); }
    }).detach();
}

// Changing the tuning re-renders the loaded track (offline, on a thread) at the
// current playhead — the old audio keeps playing until the retuned buffer is ready.
void FilePlayer::setTuning(double targetA) {
    std::string path;
    {
        std::lock_guard<std::mutex> lk(mtx_);
        if (std::fabs(targetA - tuningA_) < 1e-6) return; // unchanged -> no re-render (e.g. EQ-only edits)
        tuningA_ = targetA; path = curPath_;
    }
    if (!path.empty()) spawnRetuneInPlace(); // immediate in-place re-tune from the playhead
}
void FilePlayer::setCents(double cents) {
    std::string path;
    {
        std::lock_guard<std::mutex> lk(mtx_);
        if (std::fabs(cents - cents_) < 1e-6) return;
        cents_ = cents; path = curPath_;
    }
    if (!path.empty()) spawnRetuneInPlace(); // immediate in-place re-tune from the playhead
}
void FilePlayer::setEqBandGain(int i, float dB) { std::lock_guard<std::mutex> lk(mtx_); eq_.setBandGain(i, dB); }
void FilePlayer::setToneBed(bool on, double carrier, double beat, float level) {
    std::lock_guard<std::mutex> lk(mtx_);
    bedOn_ = on; bedLevel_ = level;
    bed_.setCarrier(carrier); bed_.setBeat(beat);
}
void FilePlayer::setSpatial(bool on)              { std::lock_guard<std::mutex> lk(mtx_); spaceOn_ = on; if (!on) reverb_.reset(); }
void FilePlayer::setSpatialMovement(float amount) { std::lock_guard<std::mutex> lk(mtx_); spaceAmt_ = amount < 0 ? 0 : (amount > 1 ? 1 : amount); }
void FilePlayer::setEightD(bool on, float rate) {
    std::lock_guard<std::mutex> lk(mtx_);
    eightDOn_ = on;
    eightD_.setEnabled(on);
    eightD_.setMovement(rate < 0 ? 0 : (rate > 1 ? 1 : rate));
}
void FilePlayer::setVinyl(bool on, float amount) { std::lock_guard<std::mutex> lk(mtx_); vinyl_.setEnabled(on); vinyl_.setAmount(amount); }
void FilePlayer::setVolumeLevel(int level) {
    std::lock_guard<std::mutex> lk(mtx_);
    if (level < 0) level = 0; if (level > 11) level = 11;
    volumeLevel_ = level;
    if (playing_) masterGain_.setTarget(volumeGain(level));
}

} // namespace sg
