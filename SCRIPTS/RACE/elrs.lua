-- elrs.lua - Race Setup, steps 1-2: ELRS settings and receiver link
-- Part of MT12 PitBox (MIT license)
-- Loaded by /SCRIPTS/TOOLS/RaceSetup.lua, not started on its own.
--
-- Step 1: sets the ELRS TX parameters for this model (the TX stores them
--         per receiver ID): Packet Rate 500Hz, Switch Mode Wide,
--         Telem Ratio 1:32, Max Power 100mW (EU) / 250mW (FCC), Dynamic.
-- Step 2: shows whether the receiver is connected and has the right ID.
--         Model Match is NOT switched here (that did not work by Lua);
--         the driver does it in the ExpressLRS tool and comes back.
--
-- CRSF frames (same as the official ELRS Lua, src/lua/elrs.lua):
--   0x28 ping devices        {0x00, 0xEA}           -> 0x29 device info
--   0x2C read parameter      {0xEE, 0xEA, id, chunk} -> 0x2B parameter
--   0x2D write parameter     {0xEE, 0xEA, id, value}
--   0x2D linkstat request    {0xEE, 0xEA, 0, 0}     -> 0x2E flags
--     flags bit 0 = connected, bit 2 = model mismatch

local SETUP_GV = 8
local DEV, HANDSET = 0xEE, 0xEA
local REGIONS = { { "EU", "100" }, { "FCC", "250" } }   -- name, Max Power mW
local WANTED = { ["Packet Rate"] = true, ["Switch Mode"] = true, ["Telem Ratio"] = true,
                 ["Max Power"] = true, ["Dynamic"] = true }
local OPS = {
  { "write", "Packet Rate", "500Hz" }, { "wait", 150 },
  { "read", "Switch Mode" },          -- its options depend on the rate
  { "write", "Switch Mode", "Wide" }, { "wait", 100 },
  { "write", "Telem Ratio", "1:32" },
  { "write", "Max Power", "POWER" },  -- from the chosen region
  { "write", "Dynamic", "Dyn" }, { "wait", 100 },
  { "read", "Packet Rate" }, { "read", "Switch Mode" }, { "read", "Telem Ratio" },
  { "read", "Max Power" }, { "read", "Dynamic" },
}

local step = 1
local state = "ping"       -- step 1: ping | scan | ready | busy | done | none
local pingStart = 0
local devName, fieldCount = nil, 0
local scanId = 1
local fields = {}          -- name -> { id, opts (list), value, unit }
local timeout = 0
local note = ""
local rd = nil             -- running parameter read
local pc, opStart, opSent = 0, 0, false
local region = 1
local flags = nil          -- step 2: link flags
local linkTimeout = 0

local function push(cmd, payload)
  return crossfireTelemetryPush(cmd, payload)
end

local function bit(v, n)
  return v and math.floor(v / (2 ^ n)) % 2 == 1
end

local function getStr(data, offset)
  local s = ""
  while data[offset] and data[offset] ~= 0 do
    s = s .. string.char(data[offset])
    offset = offset + 1
  end
  return s, offset + 1
end

-- "a;b;;c" -> { "a", "b", "", "c" } (empty entries keep the indices)
local function split(s)
  local t, pos = {}, 1
  while true do
    local semi = string.find(s, ";", pos, true)
    t[#t + 1] = string.sub(s, pos, (semi or 0) - 1)
    if not semi then return t end
    pos = semi + 1
  end
end

-- 0-based index of the option that is exactly v or starts with "v("
-- ("500Hz" finds "500Hz(-105dBm)" but not "D500"; "100" not "1000")
local function optIndex(list, v)
  for i = 1, #list do
    local o = list[i]
    if o == v or string.sub(o, 1, #v + 1) == v .. "(" then return i - 1 end
  end
  return nil
end

local function optText(name, unit)
  local f = fields[name]
  if not f or not f.value then return "?" end
  local t = f.opts[f.value + 1]
  return (t and t ~= "" and t or tostring(f.value)) .. (unit and f.unit or "")
end

-- A complete parameter (all chunks joined). Layout from byte 1:
-- parent, type, name\0, options\0, value, min, max, default, unit\0
local function onField(id, buf)
  local name, off = getStr(buf, 3)
  if WANTED[name] then
    local opts, o2 = getStr(buf, off)
    fields[name] = { id = id, opts = split(opts), value = buf[o2], unit = getStr(buf, o2 + 4) }
  end
  if state == "scan" then scanId = scanId + 1 end
end

local function startRead(id)
  rd = { id = id, chunk = 0, buf = {}, remain = nil, t = 0, tries = 0 }
end

local function onChunk(data)
  if not rd or data[2] ~= DEV or data[3] ~= rd.id then return end
  local remain = data[4]
  if rd.remain and remain ~= rd.remain - 1 then return end  -- repeated answer
  for i = 5, #data do rd.buf[#rd.buf + 1] = data[i] end
  if remain > 0 then
    rd.remain = remain
    rd.chunk = rd.chunk + 1
    rd.t = 0; rd.tries = 0
  else
    local id, buf = rd.id, rd.buf
    rd = nil
    onField(id, buf)
  end
end

local function poll()
  while true do
    local cmd, data = crossfireTelemetryPop()
    if cmd == nil then break end
    if cmd == 0x29 and data[2] == DEV and state == "ping" then
      local name, off = getStr(data, 3)
      devName = name
      fieldCount = data[off + 12] or 0
      state = "scan"
    elseif cmd == 0x2B then
      onChunk(data)
    elseif cmd == 0x2E and data[2] == DEV then
      flags = data[6]
    end
  end
end

local function nextOp()
  pc = pc + 1; opStart = getTime(); opSent = false
end

local function runOps(now)
  if pc > #OPS then state = "done"; return end
  local op = OPS[pc]
  local f = op[2] and fields[op[2]]
  if op[1] == "write" then
    if not f then note = op[2] .. " missing"; nextOp(); return end
    local want = op[3]
    if want == "POWER" then want = REGIONS[region][2] end
    local v = optIndex(f.opts, want)
    if not v then note = want .. " n/a"; nextOp(); return end
    if push(0x2D, { DEV, HANDSET, f.id, v }) then
      f.value = v
      nextOp()
    end
  elseif op[1] == "wait" then
    if now - opStart >= op[2] then nextOp() end
  elseif op[1] == "read" then
    if not f then nextOp()
    elseif not opSent then startRead(f.id); opSent = true
    elseif not rd then nextOp() end
  end
end

local function work()
  local now = getTime()
  if step == 2 then
    if now > linkTimeout and push(0x2D, { DEV, HANDSET, 0, 0 }) then linkTimeout = now + 50 end
    return
  end
  if state == "ping" then
    if now - pingStart > 500 then state = "none"   -- no ELRS module answered
    elseif now > timeout then push(0x28, { 0x00, HANDSET }); timeout = now + 100 end
  elseif state == "scan" and not rd then
    if scanId > fieldCount then
      state = "ready"
      if not fields["Packet Rate"] then note = "ELRS fields not found" end
    else
      startRead(scanId)
    end
  elseif state == "busy" then
    runOps(now)
  end
  if rd and now > rd.t then
    if rd.tries >= 10 then
      note = "read " .. rd.id .. " failed"
      local id = rd.id
      rd = nil
      if state == "scan" and id == scanId then scanId = scanId + 1 end
    elseif push(0x2C, { DEV, HANDSET, rd.id, rd.chunk }) then
      rd.t = now + 50; rd.tries = rd.tries + 1
    end
  end
end

local function title(t, n)
  lcd.clear()
  lcd.drawText(0, 0, t, INVERS)
  lcd.drawText(LCD_W - 1, 0, n .. "/8", SMLSIZE + RIGHT)
end

local function lines(y, t)
  for i, l in ipairs(t) do lcd.drawText(0, y + (i - 1) * 8, l, SMLSIZE) end
end

local function goStep(n)
  step = n
  model.setGlobalVariable(SETUP_GV, 0, n)
end

local function runStep1(event)
  local idle = state == "ready" or state == "done" or state == "none"
  if event == EVT_VIRTUAL_EXIT then return "exit" end
  if state == "ready" then
    if event == EVT_VIRTUAL_NEXT or event == EVT_VIRTUAL_PREV then
      region = region % #REGIONS + 1
    elseif event == EVT_VIRTUAL_ENTER then
      pc = 0; note = ""; state = "busy"; nextOp()
    end
  elseif (state == "done" or state == "none") and event == EVT_VIRTUAL_ENTER then
    goStep(2)
    return nil
  end

  title("ELRS SETTINGS", 1)
  if state == "ping" then
    lines(12, { "Searching ELRS module..." })
  elseif state == "none" then
    lines(12, { "No ELRS module found.", "Set it later in the", "ExpressLRS tool.", "ENTER = skip" })
  elseif state == "scan" then
    lines(12, { "Reading settings " .. scanId .. "/" .. fieldCount })
  else
    lines(10, {
      "Rate: " .. optText("Packet Rate") .. " " .. optText("Switch Mode"),
      "Telem: " .. optText("Telem Ratio"),
      "Power: " .. optText("Max Power", true) .. " " .. optText("Dynamic"),
    })
    if state == "ready" then
      lcd.drawText(0, 36, "Region:", SMLSIZE)
      local x = 32
      for i, rg in ipairs(REGIONS) do
        lcd.drawText(x, 36, rg[1] .. " " .. rg[2] .. "mW", SMLSIZE + (i == region and INVERS or 0))
        x = x + 42
      end
      lcd.drawText(0, 57, "Turn=region ENTER=set", SMLSIZE)
    elseif state == "busy" then
      lcd.drawText(0, 36, "Setting " .. pc .. "/" .. #OPS .. "...", SMLSIZE)
    else
      lcd.drawText(0, 36, "Done. " .. note, SMLSIZE)
      lcd.drawText(0, 57, "ENTER = next", SMLSIZE)
    end
  end
  if idle and note ~= "" and state ~= "done" then lcd.drawText(0, 46, note, SMLSIZE) end
  return nil
end

local function runStep2(event)
  if event == EVT_VIRTUAL_EXIT then return "exit" end
  if event == EVT_VIRTUAL_ENTER then
    goStep(3)
    return "next"
  end
  title("RECEIVER", 2)
  local conn, wrong
  if flags then
    conn, wrong = bit(flags, 0), bit(flags, 2)
  else
    conn = (getRSSI() or 0) > 0
  end
  lcd.drawText(0, 10, "Switch on the car.", SMLSIZE)
  if wrong then
    lcd.drawText(0, 19, "WRONG RECEIVER ID", INVERS)
    lines(29, { "EXIT, SYS>Tools>ExpressLRS:", "Model Match Off, wait for", "link, On. Then Race Setup." })
  elseif conn then
    lcd.drawText(0, 19, "LINK OK", INVERS)
  else
    lcd.drawText(0, 19, "NO LINK", INVERS + BLINK)
    lines(29, { "Receiver on? Same binding", "phrase as the radio?", "Wait a few seconds." })
  end
  lcd.drawText(0, 57, "ENTER = next  EXIT = later", SMLSIZE)
  return nil
end

local function init()
  step = model.getGlobalVariable(SETUP_GV, 0) or 1
  if step < 1 or step > 2 then step = 1 end
  pingStart = getTime()
end

local function run(event)
  poll()
  work()
  if step == 1 then return runStep1(event) end
  return runStep2(event)
end

return { init = init, run = run }
