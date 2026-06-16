#include "sg/Soundscape.h"

namespace sg {

static float onePoleCoeff(double cutoffHz, double sr) {
    return static_cast<float>(1.0 - std::exp(-kTwoPi * cutoffHz / sr));
}

void Soundscape::setSampleRate(double sr) {
    sr_ = sr;
    aRainHP_  = onePoleCoeff(400.0, sr);
    aRainLP_  = onePoleCoeff(1900.0, sr);
    aOceanLP_ = onePoleCoeff(650.0, sr);
    aDroneLP_ = onePoleCoeff(500.0, sr);
    aRiverHP_    = onePoleCoeff(120.0, sr);   // trim deep rumble
    aRiverLP_    = onePoleCoeff(2300.0, sr);  // rush, softened (less harsh high hiss)
    aRiverSubLP_ = onePoleCoeff(150.0, sr);   // low roar / power
    aBrookHP_    = onePoleCoeff(180.0, sr);   // calm flowing stream: dark & mellow,
    aBrookLP_    = onePoleCoeff(900.0, sr);    // low LP rolls off rain's bright "static"

    static const double freqs[4] = {55.0, 82.5, 110.0, 164.5};
    for (int i = 0; i < 4; ++i) {
        drone_[i].setSampleRate(sr);
        drone_[i].setWaveform(Waveform::Sine);
        drone_[i].setFrequency(freqs[i] * (1.0 + i * 0.0008)); // slight detune
    }
}

void Soundscape::render(float* outL, float* outR, int frames) {
    switch (scape_) {
        case Scape::Rain: {
            for (int i = 0; i < frames; ++i) {
                // white -> high-pass (x - lp) -> low-pass, per channel
                float nL = white(rngL_), nR = white(rngR_);
                rainHpL_ += aRainHP_ * (nL - rainHpL_);
                rainHpR_ += aRainHP_ * (nR - rainHpR_);
                float hL = nL - rainHpL_, hR = nR - rainHpR_;
                rainLpL_ += aRainLP_ * (hL - rainLpL_);
                rainLpR_ += aRainLP_ * (hR - rainLpR_);
                outL[i] += rainLpL_ * 0.6f;
                outR[i] += rainLpR_ * 0.6f;
            }
            break;
        }
        case Scape::Ocean: {
            for (int i = 0; i < frames; ++i) {
                const float swell = 0.55f + 0.4f * static_cast<float>(std::sin(kTwoPi * oceanPhase_));
                float nL = white(rngL_), nR = white(rngR_);
                oceanLpL_ += aOceanLP_ * (nL - oceanLpL_);
                oceanLpR_ += aOceanLP_ * (nR - oceanLpR_);
                outL[i] += oceanLpL_ * swell * 0.9f;
                outR[i] += oceanLpR_ * swell * 0.9f;
                oceanPhase_ += 0.09 / sr_; // ~0.09 Hz swell
                if (oceanPhase_ >= 1.0) oceanPhase_ -= 1.0;
            }
            break;
        }
        case Scape::Drone: {
            static const float w[4] = {0.18f, 0.13f, 0.10f, 0.07f};
            for (int i = 0; i < frames; ++i) {
                float s = 0.0f;
                for (int k = 0; k < 4; ++k) s += drone_[k].next() * w[k];
                droneLpL_ += aDroneLP_ * (s - droneLpL_);
                // tiny channel offset for a touch of width
                droneLpR_ += aDroneLP_ * (s - droneLpR_) * 0.999f;
                outL[i] += droneLpL_;
                outR[i] += droneLpR_;
            }
            break;
        }
        case Scape::RagingRiver: {
            // Powerful broadband rush + a low roar, gently surging in intensity.
            for (int i = 0; i < frames; ++i) {
                riverPhaseA_ += 0.07 / sr_; if (riverPhaseA_ >= 1.0) riverPhaseA_ -= 1.0;
                riverPhaseB_ += 0.17 / sr_; if (riverPhaseB_ >= 1.0) riverPhaseB_ -= 1.0;
                const float surge = 0.82f
                    + 0.18f * static_cast<float>(std::sin(kTwoPi * riverPhaseA_))
                    + 0.06f * static_cast<float>(std::sin(kTwoPi * riverPhaseB_));
                float nL = white(rngL_), nR = white(rngR_);
                // main rush: high-pass (x - lp) then low-pass
                riverHpL_ += aRiverHP_ * (nL - riverHpL_);
                riverHpR_ += aRiverHP_ * (nR - riverHpR_);
                float mL = nL - riverHpL_, mR = nR - riverHpR_;
                riverLpL_ += aRiverLP_ * (mL - riverLpL_);
                riverLpR_ += aRiverLP_ * (mR - riverLpR_);
                // low roar for power
                riverSubL_ += aRiverSubLP_ * (nL - riverSubL_);
                riverSubR_ += aRiverSubLP_ * (nR - riverSubR_);
                outL[i] += (riverLpL_ * 0.8f + riverSubL_ * 0.6f) * surge;
                outR[i] += (riverLpR_ * 0.8f + riverSubR_ * 0.6f) * surge;
            }
            break;
        }
        case Scape::BabblingBrook: {
            // Calm, gently flowing stream: dark/mellow band-limited water that
            // undulates with two slow LFOs so it flows rather than hisses like
            // rain. No discrete drips. The double low-pass softens it further.
            for (int i = 0; i < frames; ++i) {
                brookPhaseA_ += 0.07 / sr_; if (brookPhaseA_ >= 1.0) brookPhaseA_ -= 1.0;
                brookPhaseB_ += 0.13 / sr_; if (brookPhaseB_ >= 1.0) brookPhaseB_ -= 1.0;
                const float flow = 0.78f
                    + 0.16f * static_cast<float>(std::sin(kTwoPi * brookPhaseA_))
                    + 0.08f * static_cast<float>(std::sin(kTwoPi * brookPhaseB_));
                float nL = white(rngL_), nR = white(rngR_);
                brookHpL_ += aBrookHP_ * (nL - brookHpL_);
                brookHpR_ += aBrookHP_ * (nR - brookHpR_);
                float bL = nL - brookHpL_, bR = nR - brookHpR_;
                // two cascaded one-pole low-passes -> steeper roll-off, less hiss
                brookLpL_ += aBrookLP_ * (bL - brookLpL_);
                brookLpR_ += aBrookLP_ * (bR - brookLpR_);
                brookLp2L_ += aBrookLP_ * (brookLpL_ - brookLp2L_);
                brookLp2R_ += aBrookLP_ * (brookLpR_ - brookLp2R_);
                outL[i] += brookLp2L_ * 0.7f * flow;
                outR[i] += brookLp2R_ * 0.7f * flow;
            }
            break;
        }
    }
}

} // namespace sg
