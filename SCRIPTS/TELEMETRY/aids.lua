-- aids.lua - Drive aids page for the RadioMaster MT12 (128x64, EdgeTX 2.12)
-- Part of MT12 PitBox (MIT license)
-- Location on the SD card: /SCRIPTS/TELEMETRY/aids.lua
-- Second telemetry page of the RACECAR model (PAGE> from the dashboard).
--
--   +----------------------------------+
--   | DRIVE AIDS                 14:32 |  Header
--   | [LNCH] | [CUT] | [CBRK] | [SLIM] |  Tiles: value in a box, fill bar,
--   |  OFF   |  30   |   40   |  25    |  box inverted while the aid
--   |  ===   | ===   | ====   | ==     |  is working right now
--   |          ^                       |  Marker under the selected tile
--   | Less gas when steering           |  What the selected aid does
--   | now -12%                         |  Its live effect
--   | Turn=select ENT=edit      T5=CUT |  Help line
--   +----------------------------------+
--
-- Controls: rotary selects a tile, ENTER starts/ends editing, rotary
-- changes the value while editing, EXIT ends editing.
--
-- The aids themselves are plain EdgeTX mixes in the model (no mixer
-- script), this page only shows and sets their global variables:
--   GV4 Lch  Soft launch, level 0..3 (0 / 0.3 / 0.6 / 1.0 s to full gas)
--   GV5 Cut  Steer cut: less gas with steering, 0..100 %   (also on T5)
--   GV6 CBk  Corner brake: less brake with steering, 0..100 %
--   GV7 SLm  Steer limit: less steering with gas, 0..100 %
-- Factor channels in the model: CH11 steer cut, CH12 corner brake,
-- CH13 steer limit (100 % = no effect). CH9 = gas, CH10 = brake.

local AIDS = {
  { gv = 3, label = "LNCH", max = 3,   step = 1, info = "Soft launch: gas rises slower" },
  { gv = 4, label = "CUT",  max = 100, step = 5, info = "Less gas when steering", factor = "ch11" },
  { gv = 5, label = "CBRK", max = 100, step = 5, info = "Less brake when steering", factor = "ch12" },
  { gv = 6, label = "SLIM", max = 100, step = 5, info = "Less steering at high gas", factor = "ch13" },
}
local LAUNCH_TIME = { "0.3s", "0.6s", "1.0s" }
local TRIM_HINT = "T5=CUT"

local selected = 1
local editing = false
local ids = {}

local function resolve(name)
  local f = getFieldInfo(name)
  return f and f.id or nil
end

local function value(name)
  local id = ids[name]
  if id == nil then
    id = resolve(name) or false
    ids[name] = id
  end
  if not id then return 0 end
  return getValue(id) or 0
end

local function getGv(a)
  return model.getGlobalVariable(a.gv, getFlightMode()) or 0
end

local function setGv(a, v)
  if v < 0 then v = 0 elseif v > a.max then v = a.max end
  model.setGlobalVariable(a.gv, getFlightMode(), v)
end

-- Reduction of an aid right now in whole percent (0 = no effect)
local function reduction(a)
  if not a.factor then return 0 end
  local f = value(a.factor)
  local r = math.floor((1024 - f) * 100 / 1024 + 0.5)
  if r < 0 then r = 0 end
  return r
end

-- Is the aid working right now?
local function isActive(a, val)
  if val <= 0 then return false end
  if a.label == "LNCH" then
    -- Ramp holds back: gas channel below the requested gas (input GAS
    -- after the THR rate, times the steer cut factor)
    local want = value("input1") * value("ch11") / 1024
    return value("ch9") < want - 20
  elseif a.label == "CUT" then
    return value("ch9") > 0 and reduction(a) > 0
  elseif a.label == "CBRK" then
    return value("ch10") < 0 and reduction(a) > 0
  end
  return reduction(a) > 0
end

local function drawHeader()
  lcd.drawFilledRectangle(0, 0, LCD_W, 9)
  lcd.drawText(2, 1, "DRIVE AIDS", INVERS)
  local t = getDateTime()
  local sep = (t.sec % 2 == 0) and ":" or " "
  lcd.drawText(LCD_W - 2, 1, string.format("%02d%s%02d", t.hour, sep, t.min), INVERS + RIGHT)
end

-- Tile like on the dashboard. Active aid: body inverted.
local function drawTile(x, y, w, h, a, val, active, blink)
  local cx = x + math.floor(w / 2)
  lcd.drawRectangle(x, y, w, h)
  lcd.drawFilledRectangle(x, y, w, 8)
  lcd.drawText(cx, y + 1, a.label, SMLSIZE + INVERS + CENTER)
  local txt = (val == 0) and "OFF" or tostring(val)
  local flags = MIDSIZE + CENTER
  if active then
    lcd.drawFilledRectangle(x + 1, y + 8, w - 2, h - 9)
    flags = flags + INVERS
  end
  if blink then flags = flags + BLINK end
  lcd.drawText(cx, y + 10, txt, flags)
  local len = math.floor(val * (w - 4) / a.max + 0.5)
  if len > 0 then
    lcd.drawFilledRectangle(x + 2, y + h - 3, len, 2, active and ERASE or 0)
  end
end

local function drawTiles()
  local n = #AIDS
  local y, h = 11, 25
  local w = math.floor((LCD_W - (n - 1)) / n)
  for i, a in ipairs(AIDS) do
    local x = (i - 1) * (w + 1)
    local val = getGv(a)
    drawTile(x, y, w, h, a, val, isActive(a, val), editing and i == selected)
    if i == selected then
      -- Marker: small triangle under the selected tile
      local cx = x + math.floor(w / 2)
      lcd.drawLine(cx - 3, y + h + 1, cx + 3, y + h + 1, SOLID, FORCE)
      lcd.drawLine(cx - 2, y + h + 2, cx + 2, y + h + 2, SOLID, FORCE)
      lcd.drawPoint(cx, y + h + 3)
    end
  end
end

local function drawInfo()
  local a = AIDS[selected]
  local val = getGv(a)
  lcd.drawText(0, 40, a.info, SMLSIZE)
  local txt
  if val == 0 then
    txt = "off"
  elseif a.label == "LNCH" then
    txt = "0 to full gas in " .. LAUNCH_TIME[val]
  else
    txt = "now -" .. reduction(a) .. "%"
  end
  lcd.drawText(0, 48, txt, SMLSIZE)
end

local function drawHelp()
  local txt = editing and "Turn=value  ENT=ok" or "Turn=select ENT=edit"
  lcd.drawText(0, 57, txt, SMLSIZE)
  if not editing then
    lcd.drawText(LCD_W - 1, 57, TRIM_HINT, SMLSIZE + RIGHT)
  end
end

local function handle(event)
  if event == nil or event == 0 then return end
  local a = AIDS[selected]
  if event == EVT_VIRTUAL_ENTER then
    editing = not editing
  elseif event == EVT_VIRTUAL_EXIT then
    editing = false
  elseif event == EVT_VIRTUAL_NEXT or event == EVT_VIRTUAL_NEXT_REPT then
    if editing then
      setGv(a, getGv(a) + a.step)
    else
      selected = selected % #AIDS + 1
    end
  elseif event == EVT_VIRTUAL_PREV or event == EVT_VIRTUAL_PREV_REPT then
    if editing then
      setGv(a, getGv(a) - a.step)
    else
      selected = (selected - 2) % #AIDS + 1
    end
  end
end

local function run(event)
  handle(event)
  lcd.clear()
  drawHeader()
  drawTiles()
  drawInfo()
  drawHelp()
  return 0
end

return { run = run }
