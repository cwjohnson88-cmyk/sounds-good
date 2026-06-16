#!/usr/bin/env python3
"""
Cross-check WAVs rendered by the COMPILED C++ core (tests/render_wav.cpp) against
the same expectations the numpy reference asserts. This is the step that proves
the real C++ output matches the verified reference (not just that the math is right).

Usage:  python verify_wav.py <dir-containing-rendered-wavs>
Expects: binaural_200_10.wav, isochronic_200_10.wav
"""
import sys
import os
import wave
import numpy as np

def load(path):
    with wave.open(path, "rb") as w:
        sr = w.getframerate()
        n = w.getnframes()
        a = np.frombuffer(w.readframes(n), dtype="<i2").astype(float) / 32768.0
        a = a.reshape(-1, w.getnchannels())
        return sr, a[:, 0], a[:, 1]

def peak_freq(sig, sr):
    w = np.hanning(len(sig))
    mag = np.abs(np.fft.rfft(sig * w))
    freqs = np.fft.rfftfreq(len(sig), 1 / sr)
    mag[0] = 0
    return freqs[int(np.argmax(mag))]

def mod_freq(sig, sr, lo=1, hi=40):
    p = sig ** 2
    p -= p.mean()
    mag = np.abs(np.fft.rfft(p))
    freqs = np.fft.rfftfreq(len(p), 1 / sr)
    band = (freqs >= lo) & (freqs <= hi)
    idx = np.where(band)[0]
    return freqs[idx[int(np.argmax(mag[idx]))]]

def mag_at(sig, sr, freq):
    """Magnitude at a specific frequency via a Hann-windowed rFFT bin."""
    w = np.hanning(len(sig))
    mag = np.abs(np.fft.rfft(sig * w))
    freqs = np.fft.rfftfreq(len(sig), 1 / sr)
    return float(mag[int(np.argmin(np.abs(freqs - freq)))])

def main():
    d = sys.argv[1] if len(sys.argv) > 1 else "."
    fails = []
    def check(ok, what, detail=""):
        print(f"  [{'PASS' if ok else 'FAIL'}] {what}" + (f"  ({detail})" if detail else ""))
        if not ok:
            fails.append(what)

    print(f"Cross-checking compiled C++ output in: {d}\n")

    bpath = os.path.join(d, "binaural_200_10.wav")
    sr, L, R = load(bpath)
    pL, pR = peak_freq(L, sr), peak_freq(R, sr)
    check(abs(pL - 195.0) < 1.5, "binaural L peak ~ 195 Hz", f"{pL:.1f}")
    check(abs(pR - 205.0) < 1.5, "binaural R peak ~ 205 Hz", f"{pR:.1f}")
    check(not np.array_equal(L, R), "binaural L != R (true channel separation)")

    ipath = os.path.join(d, "isochronic_200_10.wav")
    sr2, iL, iR = load(ipath)
    check(np.array_equal(iL, iR), "steady tone L == R (speaker-safe)")
    pf2 = peak_freq(iL, sr2)
    check(abs(pf2 - 200.0) < 1.5, "steady tone ~ 200 Hz carrier", f"{pf2:.1f}")
    # Flat (un-pulsed): the rectified envelope never dips toward silence — measure
    # per-window peaks across a steady second; a gated tone would trough to ~0.
    seg = iL[sr2:sr2 * 2]
    win = max(1, sr2 // 100)
    peaks = np.array([np.max(np.abs(seg[k:k + win])) for k in range(0, len(seg) - win, win)])
    ratio = float(peaks.min() / peaks.max()) if peaks.max() > 0 else 0.0
    check(ratio > 0.8, "steady tone is NOT pulsed (flat envelope)", f"{ratio:.2f}")

    # --- pitch shift (Signalsmith): carrier shifted, tempo preserved ---
    ptune = os.path.join(d, "pitch_tune_432.wav")
    if os.path.exists(ptune):
        s, L, _ = load(ptune)
        seg = L[s:s * 3]  # middle 2s, skip warmup latency + tail
        pf = peak_freq(seg, s)
        check(abs(pf - 432.0) < 4.0, "pitch-tune: 440 -> ~432 Hz carrier", f"{pf:.1f}")

    poct = os.path.join(d, "pitch_stretch_octave.wav")
    if os.path.exists(poct):
        s, L, _ = load(poct)
        seg = L[s:s * 3]
        pf = peak_freq(seg, s)
        mf = mod_freq(seg, s)
        check(abs(pf - 880.0) < 6.0, "pitch-stretch: carrier -> ~880 Hz (octave up)", f"{pf:.1f}")
        check(abs(mf - 4.0) < 0.6, "pitch-stretch: tremolo stays ~4 Hz (time-stretch, NOT resample)", f"{mf:.2f}")

    # --- file player: decoded a 440 file, retuned it to ~432 ---
    pplayer = os.path.join(d, "player_tuned_432.wav")
    if os.path.exists(pplayer):
        s, L, _ = load(pplayer)
        seg = L[s:2 * s]  # middle 1s
        pf = peak_freq(seg, s)
        check(abs(pf - 432.0) < 5.0, "file player: 440 file decoded + tuned to ~432 Hz", f"{pf:.1f}")

    # --- voice rumble cut: 30 Hz strongly attenuated, 200 Hz preserved ---
    von = os.path.join(d, "voice_rumble_on.wav")
    voff = os.path.join(d, "voice_rumble_off.wav")
    if os.path.exists(von) and os.path.exists(voff):
        s, onL, _ = load(von)
        _, offL, _ = load(voff)
        on30, off30 = mag_at(onL, s, 30), mag_at(offL, s, 30)
        on200, off200 = mag_at(onL, s, 200), mag_at(offL, s, 200)
        check(on30 < 0.35 * off30, "voice rumble cut: 30 Hz attenuated", f"{on30/max(off30,1e-9):.2f}x")
        check(on200 > 0.7 * off200, "voice rumble cut: 200 Hz preserved", f"{on200/max(off200,1e-9):.2f}x")

    # --- composer scene: a tone layer renders at its pitch ---
    stone = os.path.join(d, "scene_tone.wav")
    if os.path.exists(stone):
        s, L, _ = load(stone)
        pf = peak_freq(L[s // 2:], s)
        check(abs(pf - 440.0) < 2.0, "scene tone layer ~ 440 Hz", f"{pf:.1f}")

    print()
    if fails:
        print(f"{len(fails)} CHECK(S) FAILED — compiled C++ does NOT match the reference")
        raise SystemExit(1)
    print("ALL CHECKS PASSED — compiled C++ matches the numpy reference")

if __name__ == "__main__":
    main()
