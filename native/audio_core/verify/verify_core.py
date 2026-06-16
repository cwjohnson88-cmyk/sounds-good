#!/usr/bin/env python3
"""
Sounds Good — DSP reference verifier.

Implements the SAME formulas as the C++ audio core (native/audio_core/src,
include/sg) in numpy, renders proof WAVs, and asserts the core properties:

  * binaural channel separation  (L peak == carrier - beat/2, R == carrier + beat/2)
  * isochronic gating            (amplitude modulated at the beat rate; L == R)
  * tuning cents math            (432 -> -31.77, 444 -> +15.67, 440 -> 0)
  * volume scale 1..11           (10 -> unity, 11 -> 1.35)
  * soft limiter                 (|out| < ceiling for any input; ~linear near 0)

This runs today with only Python + numpy — no C++ toolchain needed. It is the
ground truth the compiled C++ test (tests/render_wav.cpp) is cross-checked against
once a compiler is installed. Keep the two in lockstep.

Run:  python verify_core.py
"""
import math
import os
import wave
import struct
import numpy as np

SR = 48000
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "out")
os.makedirs(OUT, exist_ok=True)

_failures = []
def check(ok, what, detail=""):
    tag = "PASS" if ok else "FAIL"
    print(f"  [{tag}] {what}" + (f"  ({detail})" if detail else ""))
    if not ok:
        _failures.append(what)

# ---------------------------------------------------------------------------
# DSP — mirrors sg/Dsp.h and sg/Generators.h exactly.
# ---------------------------------------------------------------------------
def osc(freq, n, wave="sine"):
    t = np.arange(n) / SR
    p = (freq * t) % 1.0
    if wave == "sine":     return np.sin(2 * np.pi * p)
    if wave == "triangle": return 2 * np.abs(2 * (p - np.floor(p + 0.5))) - 1
    if wave == "square":   return np.where(p < 0.5, 1.0, -1.0)
    if wave == "sawtooth": return 2 * p - 1
    raise ValueError(wave)

def binaural(carrier, beat, n, gain_l=0.5, gain_r=0.5, wave="sine"):
    left_f  = max(20.0, carrier - beat / 2)
    right_f = carrier + beat / 2
    return osc(left_f, n, wave) * gain_l, osc(right_f, n, wave) * gain_r, left_f, right_f

def isochronic(carrier, beat, n, gain=0.5, wave="sine"):
    t = np.arange(n) / SR
    gate = 0.5 - 0.5 * np.cos(2 * np.pi * beat * t)   # raised cosine, 0..1
    s = osc(carrier, n, wave) * gate * gain
    return s, s  # identical on both channels

def cents_from_a(target_a, ref_a=440.0):
    return 1200.0 * math.log2(target_a / ref_a)

def volume_gain(level):
    return level / 10.0 if level <= 10 else 1.0 + (level - 10) * 0.35

def soft_limit(x, ceiling=0.98):
    return ceiling * np.tanh(np.asarray(x, dtype=float) / ceiling)

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------
def peak_freq(sig):
    """Dominant non-DC frequency via Hann-windowed FFT."""
    n = len(sig)
    w = np.hanning(n)
    mag = np.abs(np.fft.rfft(sig * w))
    freqs = np.fft.rfftfreq(n, 1 / SR)
    mag[0] = 0.0
    return freqs[int(np.argmax(mag))]

def modulation_freq(sig, lo=1.0, hi=40.0):
    """Detect amplitude-modulation rate via the spectrum of instantaneous power."""
    p = sig.astype(float) ** 2
    p -= p.mean()
    mag = np.abs(np.fft.rfft(p))
    freqs = np.fft.rfftfreq(len(p), 1 / SR)
    band = (freqs >= lo) & (freqs <= hi)
    idx = np.where(band)[0]
    return freqs[idx[int(np.argmax(mag[idx]))]]

def write_wav(path, l, r):
    l = np.clip(l, -1, 1); r = np.clip(r, -1, 1)
    inter = np.empty(l.size + r.size, dtype="<i2")
    inter[0::2] = np.round(l * 32767).astype("<i2")
    inter[1::2] = np.round(r * 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(inter.tobytes())

# ---------------------------------------------------------------------------
# tests
# ---------------------------------------------------------------------------
def main():
    print(f"Sounds Good DSP reference verifier (numpy {np.__version__}, sr={SR})\n")

    # Binaural separation: carrier 200, beat 10 -> L 195, R 205
    n = SR * 1
    L, R, lf, rf = binaural(200.0, 10.0, n)
    check(abs(lf - 195.0) < 1e-9, "binaural leftFreq == 195")
    check(abs(rf - 205.0) < 1e-9, "binaural rightFreq == 205")
    pL, pR = peak_freq(L), peak_freq(R)
    check(abs(pL - 195.0) < 1.5, "binaural L spectral peak ~ 195 Hz", f"{pL:.1f}")
    check(abs(pR - 205.0) < 1.5, "binaural R spectral peak ~ 205 Hz", f"{pR:.1f}")
    check(abs((rf - lf) - 10.0) < 1e-9, "perceived beat |R-L| == 10")
    # full master path through the engine equivalent (master + limiter)
    m = volume_gain(7)
    write_wav(os.path.join(OUT, "binaural_200_10.wav"), soft_limit(L * m), soft_limit(R * m))

    # Isochronic gating: amplitude modulated at the beat rate; L == R
    n2 = SR * 2
    iL, iR = isochronic(200.0, 10.0, n2)
    check(np.array_equal(iL, iR), "isochronic L == R (mono, speaker-safe)")
    fm = modulation_freq(iL)
    check(abs(fm - 10.0) < 0.7, "isochronic modulation rate ~ 10 Hz", f"{fm:.2f}")
    write_wav(os.path.join(OUT, "isochronic_200_10.wav"), soft_limit(iL * m), soft_limit(iR * m))

    # Tuning math
    check(abs(cents_from_a(432.0) - (-31.766654)) < 0.01, "cents(432) ~= -31.77", f"{cents_from_a(432.0):.4f}")
    check(abs(cents_from_a(444.0) - ( 15.667422)) < 0.01, "cents(444) ~= +15.67", f"{cents_from_a(444.0):.4f}")
    check(abs(cents_from_a(440.0)) < 1e-12, "cents(440) == 0")

    # Volume scale
    check(abs(volume_gain(10) - 1.00) < 1e-9, "volumeGain(10) == 1.00")
    check(abs(volume_gain(11) - 1.35) < 1e-9, "volumeGain(11) == 1.35")
    check(abs(volume_gain(1)  - 0.10) < 1e-9, "volumeGain(1)  == 0.10")

    # Soft limiter
    xs = np.arange(-3.0, 3.0001, 0.001)
    out = soft_limit(xs, 0.98)
    check(np.all(np.abs(out) < 0.98), "soft limiter keeps |out| < ceiling (|in| up to 3.0)",
          f"max |out|={np.max(np.abs(out)):.4f}")
    check(abs(float(soft_limit(0.1, 0.98)) - 0.1) < 0.002, "limiter ~linear near 0")

    print()
    if _failures:
        print(f"{len(_failures)} CHECK(S) FAILED")
        raise SystemExit(1)
    print("ALL CHECKS PASSED")
    print(f"Proof WAVs written to: {OUT}")

if __name__ == "__main__":
    main()
