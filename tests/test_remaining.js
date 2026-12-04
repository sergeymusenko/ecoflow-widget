// Checks plasmoid/common/ui/remaining.js (the widget's time-left formula).
// Run: node tests/test_remaining.js
const fs = require("fs")
const path = require("path")
const src = fs.readFileSync(path.join(__dirname, "../plasmoid/common/ui/remaining.js"), "utf8")
    .replace(/^\.pragma library\s*$/m, "")
const minutesLeft = new Function(src + "; return minutesLeft")()

let failed = 0
function check(name, got, want) {
    const ok = got === want
    if (!ok) failed++
    console.log((ok ? "ok   " : "FAIL ") + name + ": " + got + (ok ? "" : " (want " + want + ")"))
}

// 1 % every 240 s on battery, last step to 77 % right now
const d = { est_soc: 77, est_at: 1000, est_steps: 2, est_span: 480, est_dir: "down" }
check("reserve 0 %", minutesLeft(d, 1000, 0), 77 * 4)
check("reserve 5 % (the default)", minutesLeft(d, 1000, 5), 72 * 4)
check("reserve 50 %", minutesLeft(d, 1000, 50), 27 * 4)
check("half a step later", minutesLeft(d, 1120, 5), Math.round((77 - 0.5 - 5) * 4))
check("below the reserve", minutesLeft({ ...d, est_soc: 4 }, 1000, 5), 0)
check("overdue step lowers the rate", minutesLeft(d, 1000 + 900, 5) > 72 * 4, true)
check("charging ignores the reserve", minutesLeft({ ...d, est_dir: "up", est_soc: 40 }, 1000, 5), 60 * 4)
check("no history", minutesLeft({ est_soc: 50 }, 1000, 5), -1)
check("missing data", minutesLeft(null, 1000, 5), -1)

process.exit(failed ? 1 : 0)
