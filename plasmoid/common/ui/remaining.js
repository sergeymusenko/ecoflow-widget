.pragma library
// Time left in battery-level-only mode, from the service's % step history
// (same logic as daemon/ecoflow_river/estimate.py, see tests/test_remaining.js).
//
// d: est_soc (% at the last step), est_at (its unix time, s), est_steps, est_span (s),
//    est_dir ("down" | "up")
// Returns minutes down to `reserve` % while discharging, or up to 100 % while charging;
// -1 when there is no estimate yet.
function minutesLeft(d, nowSec, reserve) {
    if (!d || !(d.est_steps > 0) || !(d.est_span > 0) || typeof d.est_soc !== "number")
        return -1
    var elapsed = Math.max(0, nowSec - d.est_at)
    var rate = d.est_steps / d.est_span                 // % per second
    if (elapsed > d.est_span / d.est_steps)             // next step is overdue: load dropped
        rate = d.est_steps / (d.est_span + elapsed)
    var moved = Math.min(1, rate * elapsed)             // part of a step since the last one
    var left = d.est_dir === "up"
        ? 100 - (d.est_soc + moved)
        : d.est_soc - moved - Math.max(0, reserve || 0)
    if (left <= 0)
        return 0
    return Math.min(5998, Math.round(left / rate / 60))
}
