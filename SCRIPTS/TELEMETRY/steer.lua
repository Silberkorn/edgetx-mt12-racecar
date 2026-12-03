-- steer.lua - Steering page for the RadioMaster MT12 (128x64, EdgeTX 2.12)
-- Part of MT12 PitBox (MIT license)
-- Location on the SD card: /SCRIPTS/TELEMETRY/steer.lua
-- Third telemetry page of the RACECAR model (PAGE> from the drive aids).
--
--   +----------------------------------+
--   | STEERING                   14:32 |  Header
--   | [  L  ] | [ CTR ] | [  R  ]      |  CH1 output: left end point,
--   |   92%   |  +1.5   |   88%        |  center, right end point
--   | [EXP UP]|[EXP MD]*|[EXP DN]      |  Steering expo for SA up / middle /
--   |    0    |   10    |   20         |  down (* = SA position now)
--   | [=====|          ]   -92%        |  CH1 output live
--   | Wheel=side  ENT=edit             |  Help line
--   +----------------------------------+
--
-- Turning the steering wheel to one side selects that end point (it stays
-- selected when the wheel is released) as long as L, CTR or R is selected.
-- The rotary selects any value while not editing. ENTER starts/ends
-- editing, then the rotary changes the value (right = more travel / more
-- expo). EXIT ends editing.
--
-- End points and center are the CH1 output limits (Model > Outputs),
-- written with model.setOutput. The expo values are the curve values of
-- the three lines of input "ST" (switched with SA). There is no Lua call
-- to change an input line, so the line is read, deleted and inserted again
-- with the new value (same position, all other fields unchanged).

local CH = 0                  -- CH1 steering
local EP_STEP, EP_MIN = 10, 200           -- 1 %, at least 20 % travel
local CENTER_STEP, CENTER_MAX = 5, 300    -- 0.5 %, max 30 %
local EXPO_STEP, EXPO_MAX = 5, 100        -- expo 0..100 %
local HOLD = 600              -- wheel beyond this selects a side
local EXPO_INPUT_NAME = "ST"
local EXPO_INPUT_FALLBACK = 1 -- 0 = I1, 1 = I2
local CURVE_EXPO = 1

local LABELS = { "L", "CTR", "R", "EXP UP", "EXP MD", "EXP DN" }
local KEYS = { "min", "offset", "max" }
local selected = 1
local editing = false
local steId
local expoInput = EXPO_INPUT_FALLBACK

local function resolve(name)
  local f = getFieldInfo(name)
  return f and f.id or nil
end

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

local function init()
  steId = resolve("ste")
  expoInput = findExpoInput()
end

-- Expo line k (1..3) of input ST, nil if it does not exist
local function expoLine(k)
  local n = model.getInputsCount(expoInput) or 0
  if k > n then return nil end
  return model.getInput(expoInput, k - 1)
end

local function expoValue(line)
  if not line then return nil end
  if line.curveType ~= CURVE_EXPO and (line.curveValue or 0) ~= 0 then return nil end
  local v = line.curveValue or 0
  if v < -100 or v > 100 then return nil end   -- GVAR / source, not a number
  return v
end

local function isActive(line)
  local sw = line and line.switch or 0
  return sw == 0 or (getSwitchValue ~= nil and getSwitchValue(sw))
end

local function txt(i, o)
  if i == 2 then return string.format("%+.1f", o.offset / 10) end
  if i <= 3 then return string.format("%d%%", math.floor(math.abs(o[KEYS[i]]) / 10 + 0.5)) end
  local v = expoValue(expoLine(i - 3))
  return v and tostring(v) or "--"
end

local function changeExpo(k, more)
  local line = expoLine(k)
  local v = expoValue(line)
  if not v then return end
  v = more and math.min(EXPO_MAX, v + EXPO_STEP) or math.max(0, v - EXPO_STEP)
  line.curveType = CURVE_EXPO
  line.curveValue = v
  line.name = "Ex" .. v
  model.deleteInput(expoInput, k - 1)
  model.insertInput(expoInput, k - 1, line)
end

local function change(o, more)
  if selected > 3 then changeExpo(selected - 3, more) return end
  local k = KEYS[selected]
  if k == "min" then
    o.min = more and math.max(-1000, o.min - EP_STEP) or math.min(-EP_MIN, o.min + EP_STEP)
  elseif k == "max" then
    o.max = more and math.min(1000, o.max + EP_STEP) or math.max(EP_MIN, o.max - EP_STEP)
  else
    local d = more and CENTER_STEP or -CENTER_STEP
    o.offset = math.max(-CENTER_MAX, math.min(CENTER_MAX, o.offset + d))
  end
  -- setOutput clears fields it is not given: write the full table back
  model.setOutput(CH, o)
end

local function handle(event, o)
  -- The wheel picks the side (only in the end point row)
  if selected <= 3 then
    local ste = steId and getValue(steId) or 0
    if ste < -HOLD then selected = 1 elseif ste > HOLD then selected = 3 end
  end
  if event == nil or event == 0 then return end
  if event == EVT_VIRTUAL_ENTER then
    editing = not editing
  elseif event == EVT_VIRTUAL_EXIT then
    editing = false
  elseif event == EVT_VIRTUAL_NEXT or event == EVT_VIRTUAL_PREV then
    local more = event == EVT_VIRTUAL_NEXT
    if editing then change(o, more)
    elseif more then selected = selected % #LABELS + 1
    else selected = (selected - 2) % #LABELS + 1 end
  end
end

local function drawHeader()
  lcd.drawFilledRectangle(0, 0, LCD_W, 9)
  lcd.drawText(2, 1, "STEERING", INVERS)
  local t = getDateTime()
  local sep = (t.sec % 2 == 0) and ":" or " "
  lcd.drawText(LCD_W - 2, 1, string.format("%02d%s%02d", t.hour, sep, t.min), INVERS + RIGHT)
end

-- Compact tile: label in a black band, value below. Selected value
-- inverted, blinking while editing.
local function drawTile(i, x, y, w, o, mark)
  local cx = x + math.floor(w / 2)
  lcd.drawRectangle(x, y, w, 18)
  lcd.drawFilledRectangle(x, y, w, 8)
  lcd.drawText(cx, y + 1, LABELS[i] .. (mark and "*" or ""), SMLSIZE + INVERS + CENTER)
  local flags = CENTER
  if i == selected then
    lcd.drawFilledRectangle(x + 1, y + 8, w - 2, 9)
    flags = flags + INVERS
    if editing then flags = flags + BLINK end
  end
  lcd.drawText(cx, y + 9, txt(i, o), flags)
end

local function drawTiles(o)
  local w = math.floor((LCD_W - 2) / 3)
  for i = 1, 3 do
    drawTile(i, (i - 1) * (w + 1), 10, w, o, false)
  end
  for k = 1, 3 do
    local line = expoLine(k)
    drawTile(k + 3, (k - 1) * (w + 1), 29, w, o, line ~= nil and isActive(line))
  end
end

-- CH1 output as a bar from the middle: the real output after end points
-- and center (getOutputValue; getValue("ch1") would be before the limits),
-- turned back if CH1 is reversed so the wheel side matches the bar side
local function drawOutput(o)
  local v = getOutputValue(CH) or 0
  if o.revert == 1 then v = -v end
  local x, y, w, h = 0, 49, 96, 6
  local mid = x + math.floor(w / 2)
  lcd.drawRectangle(x, y, w, h)
  local len = math.min(math.floor(math.abs(v) * (w / 2 - 1) / 1024 + 0.5), w / 2 - 1)
  if v > 0 then lcd.drawFilledRectangle(mid, y + 1, len, h - 2)
  elseif v < 0 then lcd.drawFilledRectangle(mid - len, y + 1, len, h - 2) end
  lcd.drawLine(mid, y - 1, mid, y + h, SOLID, FORCE)
  lcd.drawText(LCD_W - 1, y, string.format("%+d%%", math.floor(v * 100 / 1024 + 0.5)), SMLSIZE + RIGHT)
end

local function drawHelp()
  local t
  if editing then t = "Turn=value  ENT=ok"
  elseif selected <= 3 then t = "Wheel=side  ENT=edit"
  else t = "Turn=select ENT=edit" end
  lcd.drawText(0, 57, t, SMLSIZE)
end

local function run(event)
  local o = model.getOutput(CH)
  handle(event, o)
  lcd.clear()
  drawHeader()
  drawTiles(o)
  drawOutput(o)
  drawHelp()
  return 0
end

return { init = init, run = run }
