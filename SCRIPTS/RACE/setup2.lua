-- setup2.lua - Race Setup, steps 3-8: steering, throttle, failsafe, profile
-- Part of MT12 PitBox (MIT license)
-- Loaded by /SCRIPTS/TOOLS/RaceSetup.lua, not started on its own.
-- Changes take effect live (model.setOutput), wheels up!
--
-- Note: model.setOutput clears all fields it is not given, so always the
-- full table from model.getOutput is written back.

local SETUP_GV = 8
local ST, TH = 0, 1           -- output channels CH1 steering, CH2 throttle
local CENTER_STEP, CENTER_MAX = 5, 300    -- 0.5 %, max 30 %
local EP_STEP, EP_MIN = 10, 200           -- 1 %, at least 20 % travel
local HOLD = 700              -- wheel counts as "held to a side" beyond this

-- Drive aids start values: name, GV4 Lch, GV5 Cut, GV6 CBk, GV7 SLm
-- Starting points only, tune them on the track (DRIVE AIDS page, T5)
local PROFILES = {
  { "None",    0, 0,  0,  0 },
  { "Carpet",  0, 10, 10, 20 },
  { "Asphalt", 1, 20, 20, 15 },
  { "Offroad", 2, 30, 40, 10 },
}

local step = 3
local yes = true          -- Yes/No questions
local reversed = false    -- show "reversed, check again"
local profile = 1

local function out(ch) return model.getOutput(ch) end

local function setOut(ch, key, v)
  local o = model.getOutput(ch)
  o[key] = v
  model.setOutput(ch, o)
end

local function pct(v)
  return string.format("%d%%", math.floor(math.abs(v) / 10 + 0.5))
end

local function title(t)
  lcd.clear()
  lcd.drawText(0, 0, t, INVERS)
  if step <= 8 then lcd.drawText(LCD_W - 1, 0, step .. "/8", SMLSIZE + RIGHT) end
end

local function lines(y, t)
  for i, l in ipairs(t) do lcd.drawText(0, y + (i - 1) * 8, l, SMLSIZE) end
end

local function goStep(n)
  step = n
  yes = true
  reversed = false
  model.setGlobalVariable(SETUP_GV, 0, (n <= 8) and n or 0)
end

local function drawYesNo(y)
  lcd.drawText(20, y, "Yes", yes and INVERS or 0)
  lcd.drawText(60, y, "No", yes and 0 or INVERS)
end

-- Yes/No question; No reverses the channel and asks again
local function direction(event, ch, head, text)
  if event == EVT_VIRTUAL_NEXT or event == EVT_VIRTUAL_PREV then yes = not yes
  elseif event == EVT_VIRTUAL_ENTER then
    if yes then goStep(step + 1); return end
    setOut(ch, "revert", out(ch).revert == 1 and 0 or 1)
    reversed = true
    yes = true
  end
  title(head)
  lines(10, text)
  if reversed then lcd.drawText(0, 36, "Reversed. Check again:", SMLSIZE) end
  drawYesNo(45)
  lcd.drawText(0, 57, "Turn=choose ENTER=ok", SMLSIZE)
end

local function center(event)
  local o = out(ST)
  if event == EVT_VIRTUAL_NEXT or event == EVT_VIRTUAL_PREV then
    local d = (event == EVT_VIRTUAL_NEXT) and CENTER_STEP or -CENTER_STEP
    o.offset = math.max(-CENTER_MAX, math.min(CENTER_MAX, o.offset + d))
    model.setOutput(ST, o)
  elseif event == EVT_VIRTUAL_ENTER then
    goStep(step + 1); return
  end
  title("STEERING CENTER")
  lines(10, { "Let go of the wheel.", "Turn the rotary until the", "wheels point straight." })
  lcd.drawText(0, 38, string.format("Center: %+.1f%%", o.offset / 10), 0)
  lcd.drawText(0, 57, "ENTER = next", SMLSIZE)
end

local function endpoints(event)
  local o = out(ST)
  local ste = getValue("ste") or 0
  local side = (ste < -HOLD and "min") or (ste > HOLD and "max") or nil
  if event == EVT_VIRTUAL_ENTER then goStep(step + 1); return end
  if side and (event == EVT_VIRTUAL_NEXT or event == EVT_VIRTUAL_PREV) then
    local more = event == EVT_VIRTUAL_NEXT        -- right = more travel
    if side == "min" then
      o.min = more and math.max(-1000, o.min - EP_STEP) or math.min(-EP_MIN, o.min + EP_STEP)
    else
      o.max = more and math.min(1000, o.max + EP_STEP) or math.max(EP_MIN, o.max - EP_STEP)
    end
    model.setOutput(ST, o)
  end
  title("STEER ENDPOINTS")
  lines(10, { "Hold the wheel fully to one", "side. Turn the rotary until", "the wheels just reach the", "stop. Then the other side." })
  lcd.drawText(4, 44, "L " .. pct(o.min), side == "min" and INVERS or 0)
  lcd.drawText(64, 44, "R " .. pct(o.max), side == "max" and INVERS or 0)
  lcd.drawText(0, 57, side and "Turn right = more travel" or "ENTER = next", SMLSIZE)
end

local function failsafe(event)
  if event == EVT_VIRTUAL_ENTER then goStep(step + 1); return end
  title("FAILSAFE CHECK")
  lines(10, { "After the setup, wheels up:", "arm (SD), a little throttle,", "then switch the radio off.", "The wheels must stop. If not,", "set failsafe (receiver/ESC)." })
  lcd.drawText(0, 57, "ENTER = next", SMLSIZE)
end

local function chooseProfile(event)
  if event == EVT_VIRTUAL_NEXT then profile = profile % #PROFILES + 1
  elseif event == EVT_VIRTUAL_PREV then profile = (profile - 2) % #PROFILES + 1
  elseif event == EVT_VIRTUAL_ENTER then
    local p = PROFILES[profile]
    for i = 1, 4 do model.setGlobalVariable(2 + i, 0, p[i + 1]) end
    goStep(step + 1); return
  end
  title("TRACK SURFACE")
  lcd.drawText(0, 10, "Drive aids start values:", SMLSIZE)
  for i, p in ipairs(PROFILES) do
    local y = 18 + (i - 1) * 9
    lcd.drawText(4, y, p[1], i == profile and INVERS or 0)
    if i > 1 then
      lcd.drawText(48, y + 1, "L" .. p[2] .. " C" .. p[3] .. " B" .. p[4] .. " S" .. p[5], SMLSIZE)
    end
  end
  lcd.drawText(0, 57, "Turn=choose ENTER=ok", SMLSIZE)
end

local function done(event)
  if event == EVT_VIRTUAL_ENTER or event == EVT_VIRTUAL_EXIT then return "exit" end
  local s, t = out(ST), out(TH)
  title("SETUP DONE")
  lines(10, {
    "Steer: " .. (s.revert == 1 and "reversed" or "normal") .. string.format(", ctr %+.1f%%", s.offset / 10),
    "End points: L " .. pct(s.min) .. "  R " .. pct(s.max),
    "Throttle: " .. (t.revert == 1 and "reversed" or "normal"),
    "Aids: " .. PROFILES[profile][1],
    "Fine-tune: DRIVE AIDS page.",
  })
  lcd.drawText(0, 57, "ENTER = quit", SMLSIZE)
  return nil
end

local function init()
  step = model.getGlobalVariable(SETUP_GV, 0) or 3
  if step < 3 or step > 8 then step = 3 end
end

local function run(event)
  if step > 8 then return done(event) end
  if event == EVT_VIRTUAL_EXIT then return "exit" end
  if step == 3 then
    direction(event, ST, "STEERING DIRECTION",
      { "Wheels up! Turn the wheel", "to the right. Do the wheels", "steer to the right?" })
  elseif step == 4 then center(event)
  elseif step == 5 then endpoints(event)
  elseif step == 6 then
    direction(event, TH, "THROTTLE DIRECTION",
      { "Wheels up! Arm (SD), give a", "little throttle. Do the", "wheels turn forward?" })
  elseif step == 7 then failsafe(event)
  else chooseProfile(event) end
  return nil
end

return { init = init, run = run }
