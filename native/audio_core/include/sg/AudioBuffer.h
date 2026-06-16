// Sounds Good — shared output-device buffering config.
// Deliberately generous so real-time playback never underruns, ESPECIALLY on
// higher-latency Bluetooth earbuds (the common listening case). Latency is
// irrelevant for a meditation / music app, so we trade it for rock-solid,
// pop-free playback. Tune these once here and every engine picks them up.
#pragma once

namespace sg {
constexpr int kOutPeriodMs = 50; // per-period size in ms
constexpr int kOutPeriods  = 5;  // number of periods -> ~250 ms total buffering
}
