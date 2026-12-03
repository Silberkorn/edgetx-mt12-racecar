# EdgeTX MT12 Race Car Template + Dashboard

A ready-to-copy base model for 2-channel electric race cars on the **RadioMaster MT12** (EdgeTX 2.12, ExpressLRS), plus a driver dashboard and a drive aids page.

<img src="docs/mt12-dash.jpg" alt="dash telemetry script running on a RadioMaster MT12, throttle cut active" width="400">

*The dashboard on the MT12 with throttle cut active and SA up (expo 0). No receiver is connected, so TX power shows `--`.*

```
┌──────────────────────────────┐
│▓RACECAR         7.7V  14:32 ▓│  model name, TX battery, clock
│ST [▓▓▓▓▓|        ]     -38%  │  steering monitor (CH1)
│TH [     |▓▓▓▓    ]     +25%  │  throttle/brake monitor (CH2)
│┌▓STR▓┐┌▓THR▓┐┌▓BRK▓┐┌▓EXP▓┐ │  rate tiles (GV1–GV3) + steering expo
││ 100 ││ 100 ││  50 ││  10 │ │
││▬▬▬▬▬││▬▬▬▬▬││▬▬▬  ││▬    │ │  fill bar 0–100 %
│└─────┘└─────┘└─────┘└─────┘ │
│TX 250mW   ▓ARM▓      ▶ 03:21 │  TX power, arming state, session timer
└──────────────────────────────┘
```

## Model template (`MODELS/racecar.yml`)

- **Channels:** CH1 steering, CH2 throttle/brake. CH9–CH13 are internal helper channels for the drive aids (see below); the receiver only needs CH1 and CH2.
- **Inputs:** *GAS* (trigger forward, rate GV2), *ST* (steering, rate GV1, expo on SA), *BRK* (trigger back, rate GV3).
- **Rates via global variables, adjustable on the trims:**
  - GV1 *Str*: steering dual rate (100 %, T2)
  - GV2 *Thr*: forward throttle (100 %, T3)
  - GV3 *Brk*: brake/reverse (50 %, T4)
- **Steering expo on SA:** three lines in input *ST* with 0 % (SA up), 10 % (SA middle) and 20 % (SA down). The switch warning expects SA up at startup.
- **Safety:** SD toggles throttle cut (CH2 forced to neutral). The LED shows green when safe and red when armed. ELRS arming is on SD position 2.
- **Session:** SB starts and stops the run timer (RUN), the total timer (GES), telemetry logging and the start/stop voice calls.
  - Logging writes a CSV to `/LOGS` on the SD card every 0.2 s while the session is running.
  - It is independent of arming: it also logs while throttle cut is active, and it does not log when the car is armed without a running session.
- **Extras:** P2 sets the volume, SC takes a screenshot.
- **Display:** telemetry page 1 is the `dash` script, page 2 (PAGE>) the `aids` script.
- **Clean start:** timers are reset, no endpoints or trims are stored, receiver ID 5.

## Dashboard script (`SCRIPTS/TELEMETRY/dash.lua`)

Shows the model name, TX battery voltage (blinks below the radio's battery warning), clock, steering/throttle monitor, the three rate GVARs as tiles with a fill bar (a value of 0 blinks), the steering expo of the active line of input *ST* as a fourth tile, TX power (ELRS `TPWR` sensor), arming state (`ARM` inverted, `DISARM` while throttle cut is active) and the session timer with a play triangle while it runs and a pause sign while it is stopped. Settings (GVARs, channels, expo input, timer, cut switch) are at the top of the script.

## Drive aids (`SCRIPTS/TELEMETRY/aids.lua`)

Four drive aids, built from plain EdgeTX mixes in the model. There is no mixer script, so nothing stops working if Lua runs out of memory; the `aids` page only shows and sets the values. **All aids are off in the template.**

| Tile | GVAR | What it does | Range |
|---|---|---|---|
| LNCH | GV4 *Lch* | Soft launch: gas rises slower, lifting stays instant | OFF, 1 = 0.3 s, 2 = 0.6 s, 3 = 1.0 s to full gas |
| CUT | GV5 *Cut* | Steer cut: less gas with steering. **Also on T5** | 0–100 % reduction at full lock |
| CBRK | GV6 *CBk* | Corner brake: less brake with steering | 0–100 % reduction at full lock |
| SLIM | GV7 *SLm* | Steer limit: less steering with gas | 0–100 % reduction at full gas |

```
┌──────────────────────────────┐
│▓DRIVE AIDS            14:32 ▓│
│┌▓LNCH┐┌▓CUT▓┐┌▓CBRK┐┌▓SLIM┐ │  value, fill bar; the tile is inverted
││ OFF ││  30 ││  40 ││  25 │ │  while the aid is working right now
│└─────┘└─────┘└─────┘└─────┘ │
│          ▼                   │  selected tile
│Less gas when steering        │
│now -12%                      │  live effect of the selected aid
│Turn=select ENT=edit   T5=CUT │
└──────────────────────────────┘
```

**Controls:** turn the wheel to select a tile, ENTER to edit, turn to change the value, ENTER (or EXIT) to finish. PAGE< / PAGE> switch between dashboard and aids page.

**How it works:**

- CH9 = gas: input *GAS* through one of four mixer lines with *Slow up* 0 / 0.6 / 1.2 / 2.0 s, selected by L3–L6 (GV4 = 0…3). EdgeTX's slow time is for the full −100…+100 travel, so 0…100 % gas takes half of it. Slow can't be a GVAR in EdgeTX, hence the levels.
- CH10 = brake: input *BRK*. Gas and brake are separate inputs so the slow-up only affects the gas and never holds back releasing the brake.
- CH11–CH13 are factors (100 % = no effect): 100 % − GV5·|ST|, 100 % − GV6·|ST|, 100 % − GV7·TH(gas only).
- CH9 × CH11 → steer cut, CH10 × CH12 → corner brake, CH2 = CH9 + CH10, CH1 = steering × CH13.
- Throttle cut still overrides CH2, so it covers everything.

**Starting points:** steer cut 20–30, corner brake 20–40, steer limit 15–25, soft launch 1. Change one value at a time and test at low speed first.

## Installation

1. Connect the MT12 via USB in storage mode.
2. Copy `SCRIPTS/TELEMETRY/dash.lua` and `SCRIPTS/TELEMETRY/aids.lua` to the same path on the SD card.
3. Copy `MODELS/racecar.yml` to `MODELS/` on the SD card and **rename it to a free slot**, e.g. `model09.yml` (black-and-white EdgeTX radios only load files named `model00.yml` … `model59.yml`). Make sure not to overwrite an existing model.
4. Eject the radio, unplug, and select RACECAR.

**Upgrading from the version without drive aids:** the model file changed (new inputs, mixes, logical switches L3–L6, GV4–GV7, special function for T5). Copy it as a new model rather than editing an existing car by hand, then transfer your endpoints and receiver ID.

## Using it for a new car

Copy the model on the radio, rename it, set a new receiver ID, adjust the steering endpoints and bind the receiver.

## License

[MIT](LICENSE)
