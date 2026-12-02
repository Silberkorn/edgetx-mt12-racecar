# EdgeTX MT12 Race Car Template + Dashboard

A ready-to-copy base model for 2-channel electric race cars on the **RadioMaster MT12** (EdgeTX 2.12, ExpressLRS), plus a driver dashboard telemetry script.

<img src="docs/mt12-dash.jpg" alt="dash telemetry script running on a RadioMaster MT12, throttle cut active" width="400">

*The dashboard on the MT12 with throttle cut active (no receiver connected, so TX power shows `--`).*

```
┌──────────────────────────────┐
│▓RACECAR         7.7V  14:32 ▓│  model name, TX battery, clock
│ST [▓▓▓▓▓|        ]     -38%  │  steering monitor (CH1)
│TH [     |▓▓▓▓    ]     +25%  │  throttle/brake monitor (CH2)
│┌▓▓STR▓▓┐┌▓▓THR▓▓┐┌▓▓BRK▓▓┐   │  rate tiles (GV1–GV3)
││  100% ││  100% ││   50% │   │
││▬▬▬▬▬▬ ││▬▬▬▬▬▬ ││▬▬▬    │   │  fill bar 0–100 %
│└───────┘└───────┘└───────┘   │
│TX 250mW  ▓ARMED▓   RUN 03:21 │  TX power, arming state, session timer
└──────────────────────────────┘
```

## Model template (`MODELS/racecar.yml`)

- **Channels:** CH1 steering, CH2 throttle/brake
- **Rates via global variables, adjustable on the trims:**
  - GV1 *Str*: steering dual rate (100 %, T2)
  - GV2 *Thr*: forward throttle (100 %, T3)
  - GV3 *Brk*: brake/reverse (50 %, T4)
- **Safety:** SD toggles throttle cut (CH2 forced to neutral). The LED shows green when safe and red when armed. ELRS arming is on SD position 2.
- **Session:** SB starts and stops the run timer (RUN), the total timer (GES), telemetry logging and the start/stop voice calls.
- **Extras:** P2 sets the volume, SC takes a screenshot.
- **Display:** telemetry page 1 is the `dash` script.
- **Clean start:** timers are reset, no endpoints or trims are stored, receiver ID 5.

> The GVARs are set by special functions in **Src** mode from trims T2–T4. The trim position then *is* the rate (centre = 0 %). Switch these special functions to **Inc** mode if you prefer the trims to step the stored values (100/100/50).

## Dashboard script (`SCRIPTS/TELEMETRY/dash.lua`)

Shows the model name, TX battery voltage (blinks below the radio's battery warning), clock, steering/throttle monitor, the three rate GVARs as tiles with a fill bar (a value of 0 blinks), TX power (ELRS `TPWR` sensor), arming state and the session timer. Settings (GVARs, channels, timer, cut switch) are at the top of the script.

## Installation

1. Connect the MT12 via USB in storage mode.
2. Copy `SCRIPTS/TELEMETRY/dash.lua` to the same path on the SD card.
3. Copy `MODELS/racecar.yml` to `MODELS/` on the SD card and **rename it to a free slot**, e.g. `model09.yml` (black-and-white EdgeTX radios only load files named `model00.yml` … `model59.yml`). Make sure not to overwrite an existing model.
4. Eject the radio, unplug, and select RACECAR.

## Using it for a new car

Copy the model on the radio, rename it, set a new receiver ID, adjust the steering endpoints and bind the receiver.

## License

[MIT](LICENSE)
