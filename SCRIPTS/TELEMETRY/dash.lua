-- dash.lua - Driver dashboard for the RadioMaster MT12 (128x64, EdgeTX 2.12)
-- Location on the SD card: /SCRIPTS/TELEMETRY/dash.lua
--
-- Layout (inspired by Sanwa M17 / Futaba 10PX / Flysky Noble home screens):
--   +----------------------------------+
--   | RACECAR              7.7V  14:32 |  Header: model name, TX battery, clock
--   | ST [=====|      ]          +38%  |  Channel monitor CH1 (steering)
--   | TH [     |====  ]          +25%  |  Channel monitor CH2 (throttle/brake)
--   | [STR] | [THR] | [BRK] | [EXP]    |  Tiles: 3 GVARs + steering expo, name in
--   |  100  |  100  |   50  |   10     |  a black band, large value (in %),
--   | ===== | ===== | ==    | =        |  fill bar below
--   EXP = expo of the currently active line of input "ST" (switched with SA)
--   | TX 250mW   ARMED      RUN  03:21 |  Footer: TX power, arming, session timer
--   With throttle cut active (L1 on) the TH bar is replaced by
--   "THROTTLE CUT" and the footer shows "SAFE".
--   +----------------------------------+

-- Settings: which GVARs (0 = GV1) and which channels are shown
local GVARS = {
  { idx = 0, label = "STR", sub = "D/R" },
  { idx = 1, label = "THR", sub = "FWD" },
  { idx = 2, label = "BRK", sub = "" },
}
local CHANNELS = {
  { src = "ch1", label = "ST" },
  { src = "ch2", label = "TH" },
}

-- Expo tile: the input with this name is looked up (fallback: input index below)
local EXPO_INPUT_NAME = "ST"
local EXPO_INPUT_FALLBACK = 1  -- 0 = I1, 1 = I2
local EXPO_LABEL = "EXP"

-- Session timer: 0 = timer 1 ("GES", total), 1 = timer 2 ("RUN")
local SESSION_TIMER = 1

-- Throttle cut / arming: logical switch L1 (toggled with SD).
-- L1 on  = CH2 held at 0 by a special function (throttle cut, LED green)
-- L1 off = armed, throttle live (LED red)
local CUT_SWITCH = "ls1"
local CUT_CHANNEL = 2  -- row of the channel monitor covered during cut

local function isCut()
  return (getValue(CUT_SWITCH) or 0) > 0
end

local modelName = "?"
local expoInput = EXPO_INPUT_FALLBACK

-- Find the input index by name (input names in EdgeTX: "inputName")
local function findExpoInput()
  for i = 0, 31 do
    local n = model.getInputsCount(i)
    if n and n > 0 then
      local line = model.getInput(i, 0)
      if line and line.inputName == EXPO_INPUT_NAME then return i end
    end
  end
  return EXPO_INPUT_FALLBACK
end

-- Expo of the active line: EdgeTX uses the first line whose switch is on.
-- Returns a number in %, or nil if the line has no expo curve (e.g. custom curve)
local CURVE_EXPO = 1
local function steerExpo()
  local n = model.getInputsCount(expoInput) or 0
  for l = 0, n - 1 do
    local line = model.getInput(expoInput, l)
    if line then
      local sw = line.switch or 0
      if sw == 0 or (getSwitchValue and getSwitchValue(sw)) then
        if line.curveType == CURVE_EXPO then
          local v = line.curveValue or 0
          if v >= -100 and v <= 100 then return v end
        end
        return nil
      end
    end
  end
  return nil
end

-- Seconds as mm:ss or h:mm:ss, negative once a countdown has expired
local function fmtTime(s)
  local sign = ""
  if s < 0 then sign = "-"; s = -s end
  s = math.floor(s)
  local h = math.floor(s / 3600)
  local m = math.floor((s % 3600) / 60)
  local sec = s % 60
  if h > 0 then
    return string.format("%s%d:%02d:%02d", sign, h, m, sec)
  end
  return string.format("%s%02d:%02d", sign, m, sec)
end

-- Voltage as "7.4V", "--" when there is no value
local function fmtVolt(v)
  if not v or v <= 0 then return "--" end
  return string.format("%.1fV", v)
end

local function init()
  local info = model.getInfo()
  if info and info.name and info.name ~= "" then
    modelName = info.name
  end
  expoInput = findExpoInput()
end

-- Convert -1024..1024 to whole percent (symmetric rounding)
local function toPct(v)
  local p = v * 100 / 1024
  if p >= 0 then return math.floor(p + 0.5) end
  return -math.floor(-p + 0.5)
end

-- Bar with centre line, filled from the centre to the left/right
local function drawBar(x, y, w, h, v)
  lcd.drawRectangle(x, y, w, h)
  local mid = x + math.floor(w / 2)
  local half = math.floor(w / 2) - 1
  local len = math.floor(math.abs(v) * half / 1024 + 0.5)
  if len > half then len = half end
  if len > 0 then
    if v > 0 then
      lcd.drawFilledRectangle(mid + 1, y + 1, len, h - 2)
    else
      lcd.drawFilledRectangle(mid - len, y + 1, len, h - 2)
    end
  end
  lcd.drawLine(mid, y - 1, mid, y + h, SOLID, FORCE)
end

local function drawHeader()
  lcd.drawFilledRectangle(0, 0, LCD_W, 9)
  lcd.drawText(2, 1, modelName, INVERS)
  local t = getDateTime()
  local sep = (t.sec % 2 == 0) and ":" or " "
  lcd.drawText(LCD_W - 2, 1, string.format("%02d%s%02d", t.hour, sep, t.min), INVERS + RIGHT)
  -- TX battery left of the clock, blinks below the radio's battery warning
  local tx = getValue("tx-voltage")
  local flags = INVERS + RIGHT
  local warn = getGeneralSettings().battWarn or 0
  if tx and tx > 0 and tx < warn then flags = flags + BLINK end
  lcd.drawText(LCD_W - 36, 1, fmtVolt(tx), flags)
end

local function drawChannels()
  local cut = isCut()
  for i, ch in ipairs(CHANNELS) do
    local y = 11 + (i - 1) * 9
    local v = getValue(ch.src) or 0
    lcd.drawText(0, y, ch.label, SMLSIZE)
    if cut and i == CUT_CHANNEL then
      -- Throttle locked: replace the bar with an inverted box
      lcd.drawFilledRectangle(12, y, 86, 7)
      lcd.drawText(31, y + 1, "THROTTLE CUT", SMLSIZE + INVERS)
    else
      drawBar(12, y, 86, 7, v)
    end
    local p = toPct(v)
    local txt = (p > 0 and "+" or "") .. p .. "%"
    lcd.drawText(LCD_W - 1, y, txt, SMLSIZE + RIGHT)
  end
end

-- One tile: name in a black band, large centred value, fill bar.
-- val = nil shows "--". With 4 tiles (31 px) there is no room for a % sign.
local function drawTile(x, y, w, h, label, val, blink)
  lcd.drawRectangle(x, y, w, h)
  lcd.drawFilledRectangle(x, y, w, 8)
  lcd.drawText(x + math.floor((w - #label * 5) / 2) + 1, y + 1, label, SMLSIZE + INVERS)
  local txt = val and tostring(val) or "--"
  local flags = MIDSIZE
  if blink then flags = flags + BLINK end
  -- MIDSIZE digits are about 8 px wide
  lcd.drawText(x + math.floor((w - #txt * 8) / 2) + 1, y + 10, txt, flags)
  -- Fill bar 0..100 %
  local len = math.floor(math.min(math.abs(val or 0), 100) * (w - 4) / 100 + 0.5)
  if len > 0 then
    lcd.drawFilledRectangle(x + 2, y + h - 3, len, 2)
  end
end

-- Tiles: 3 GVARs + steering expo
local function drawGvars()
  local fm = getFlightMode()
  local n = #GVARS + 1
  local y, h = 29, 25
  local w = math.floor((LCD_W - (n - 1)) / n)
  for i, g in ipairs(GVARS) do
    local val = model.getGlobalVariable(g.idx, fm) or 0
    -- 0 % blinks: steering/throttle would be dead
    drawTile((i - 1) * (w + 1), y, w, h, g.label, val, val == 0)
  end
  -- Expo never blinks: 0 % is a deliberate setting
  drawTile(#GVARS * (w + 1), y, w, h, EXPO_LABEL, steerExpo(), false)
end

local function drawFooter()
  local txt = "TX --"
  if getRSSI() > 0 then
    local pwr = getValue("TPWR") or 0
    if pwr >= 1000 then
      txt = string.format("TX %.1fW", pwr / 1000)
    else
      txt = string.format("TX %dmW", math.floor(pwr))
    end
  end
  lcd.drawText(0, 57, txt, SMLSIZE)
  -- Arming state in the middle: SAFE plain, ARMED inverted as a warning
  if isCut() then
    lcd.drawText(49, 57, "SAFE", SMLSIZE)
  else
    lcd.drawFilledRectangle(45, 56, 25, 8)
    lcd.drawText(47, 57, "ARMED", SMLSIZE + INVERS)
  end
  local tm = model.getTimer(SESSION_TIMER)
  if tm then
    local label = (tm.name and tm.name ~= "") and tm.name or ("T" .. (SESSION_TIMER + 1))
    local t = fmtTime(tm.value)
    lcd.drawText(LCD_W - 1, 56, t, RIGHT)
    -- Normal font is ~6 px per character: place the label left of the time
    lcd.drawText(LCD_W - 3 - #t * 6, 57, label, SMLSIZE + RIGHT)
  end
end

local function run(event)
  lcd.clear()
  drawHeader()
  drawChannels()
  drawGvars()
  drawFooter()
  return 0
end

return { init = init, run = run }
