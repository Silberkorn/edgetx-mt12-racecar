-- setup1.lua - Race Setup, phase 1: create a new car model
-- Part of MT12 PitBox (MIT license)
-- Loaded by /SCRIPTS/TOOLS/RaceSetup.lua, not started on its own.
--
-- 1. Reads all /MODELS/modelNN.yml: collects used names and receiver IDs
-- 2. Suggests the name "CAR nn" (editable) and the smallest free ID
-- 3. Copies /SCRIPTS/RACE/template.yml to the first free slot with the
--    new name and receiver ID. The template has GV9 = 1 (setup pending).
-- 4. The radio must be restarted before the new model shows up in the
--    model list (128x64 radios read the model names only at boot).

local TEMPLATE = "/SCRIPTS/RACE/template.yml"
local MAX_SLOTS = 60
local NAME_LEN = 10
local CHUNK = 512
local CHARS = " ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.#"

local state = "scan"     -- scan | confirm | edit | done | error
local slot = 0           -- next file to scan
local freeSlot = nil
local usedIds, usedNames = {}, {}
local name, rxId = "", nil
local sel = 1            -- confirm: 1 = Create, 2 = Edit name
local cursor = 1         -- edit: character position
local msg = ""

local function slotPath(i)
  return string.format("/MODELS/model%02d.yml", i)
end

-- Header lines are at the very start of the file, the first chunk is enough
local function scanOne(i)
  local f = io.open(slotPath(i), "r")
  if not f then
    if not freeSlot then freeSlot = i end
    return
  end
  local s = io.read(f, CHUNK) or ""
  io.close(f)
  local n = string.match(s, '\n   name: "([^"]*)"')
  if n then usedNames[n] = true end
  local id = string.match(s, "modelId: ?\r?\n%s+0:%s*\r?\n%s+val: (%d+)")
  if id then usedIds[tonumber(id)] = true end
end

local function suggest()
  for n = 1, 99 do
    local s = string.format("CAR %02d", n)
    if not usedNames[s] then name = s break end
  end
  for id = 1, 63 do
    if not usedIds[id] then rxId = id break end
  end
end

local function trim(s)
  return string.match(s, "^%s*(.-)%s*$")
end

local function patchHeader(s)
  -- EdgeTX strings have no methods (s:gsub fails), use string.gsub
  local n
  s, n = string.gsub(s, '(\n   name: ")[^"]*(")', "%1" .. name .. "%2", 1)
  if n ~= 1 then return nil end
  s, n = string.gsub(s, "(modelId: ?\r?\n%s+0:%s*\r?\n%s+val: )%d+", "%1" .. rxId, 1)
  if n ~= 1 then return nil end
  return s
end

local function writeModel()
  name = trim(name)
  if name == "" then return false, "Name is empty" end
  local fin = io.open(TEMPLATE, "r")
  if not fin then return false, "Missing " .. TEMPLATE end
  -- Patch the first chunk BEFORE creating the target file, so an error
  -- never leaves an empty model file behind
  local data = io.read(fin, CHUNK)
  data = data and patchHeader(data)
  if not data then io.close(fin) return false, "Template header not found" end
  local fout = io.open(slotPath(freeSlot), "w")
  if not fout then io.close(fin) return false, "Cannot write model file" end
  while data and #data > 0 do
    io.write(fout, data)
    data = io.read(fin, CHUNK)
  end
  io.close(fin)
  io.close(fout)
  return true
end

-- Name editing: character under the cursor
local function charAt(pos)
  local c = string.sub(name, pos, pos)
  return c == "" and " " or c
end

local function setChar(pos, c)
  while #name < pos do name = name .. " " end
  name = string.sub(name, 1, pos - 1) .. c .. string.sub(name, pos + 1)
end

local function stepChar(dir)
  local i = string.find(CHARS, charAt(cursor), 1, true) or 1
  i = (i - 1 + dir) % #CHARS + 1
  setChar(cursor, string.sub(CHARS, i, i))
end

local function title(t)
  lcd.clear()
  lcd.drawText(0, 0, t, INVERS)
end

local function run(event)
  if state == "scan" then
    -- one file per cycle, stays well below the script time limit
    scanOne(slot)
    slot = slot + 1
    if slot >= MAX_SLOTS then
      suggest()
      if not freeSlot then state = "error"; msg = "No free model slot"
      elseif not rxId then state = "error"; msg = "No free receiver ID"
      else state = "confirm" end
    end
    title("NEW CAR")
    lcd.drawText(0, 12, "Reading models " .. slot .. "/" .. MAX_SLOTS, SMLSIZE)
    return nil
  end

  if state == "confirm" then
    if event == EVT_VIRTUAL_EXIT then return "exit" end
    if event == EVT_VIRTUAL_NEXT or event == EVT_VIRTUAL_PREV then sel = 3 - sel
    elseif event == EVT_VIRTUAL_ENTER then
      if sel == 2 then
        state = "edit"; cursor = 1
      else
        local ok, m = writeModel()
        state = ok and "done" or "error"
        msg = m or ""
      end
    end
    title("NEW CAR")
    lcd.drawText(0, 12, "Name:", SMLSIZE)
    lcd.drawText(30, 11, name, 0)
    lcd.drawText(0, 24, "Receiver ID: " .. rxId, SMLSIZE)
    lcd.drawText(0, 32, "Slot: " .. string.format("model%02d", freeSlot), SMLSIZE)
    lcd.drawText(4, 44, "Create", sel == 1 and INVERS or 0)
    lcd.drawText(50, 44, "Edit name", sel == 2 and INVERS or 0)
    lcd.drawText(0, 57, "ENTER = select  EXIT = quit", SMLSIZE)
    return nil
  end

  if state == "edit" then
    if event == EVT_VIRTUAL_NEXT then stepChar(1)
    elseif event == EVT_VIRTUAL_PREV then stepChar(-1)
    elseif event == EVT_VIRTUAL_ENTER then
      cursor = cursor + 1
      if cursor > NAME_LEN then state = "confirm"; name = trim(name) end
    elseif event == EVT_VIRTUAL_EXIT then
      state = "confirm"; name = trim(name)
    end
    title("CAR NAME")
    -- one box per character, the one under the cursor inverted
    for i = 1, NAME_LEN do
      local x = 4 + (i - 1) * 12
      lcd.drawRectangle(x, 14, 11, 12)
      local c = (state == "edit") and charAt(i) or " "
      lcd.drawText(x + 3, 17, c, (i == cursor) and INVERS or 0)
    end
    lcd.drawText(0, 34, "Turn = change letter", SMLSIZE)
    lcd.drawText(0, 42, "ENTER = next letter", SMLSIZE)
    lcd.drawText(0, 50, "EXIT = name done", SMLSIZE)
    return nil
  end

  if state == "done" then
    if event == EVT_VIRTUAL_EXIT or event == EVT_VIRTUAL_ENTER then return "exit" end
    title("CAR CREATED")
    lcd.drawText(0, 11, name .. "  (ID " .. rxId .. ")", 0)
    lcd.drawText(0, 24, "1. Restart the radio", SMLSIZE)
    lcd.drawText(0, 32, "2. Select model " .. name, SMLSIZE)
    lcd.drawText(0, 40, "3. SYS > Tools > Race Setup", SMLSIZE)
    lcd.drawText(0, 57, "ENTER = quit", SMLSIZE)
    return nil
  end

  -- error
  if event == EVT_VIRTUAL_EXIT or event == EVT_VIRTUAL_ENTER then return "exit" end
  title("NEW CAR")
  lcd.drawText(0, 12, "ERROR:", SMLSIZE)
  lcd.drawText(0, 20, msg, SMLSIZE)
  lcd.drawText(0, 57, "ENTER = quit", SMLSIZE)
  return nil
end

return { run = run }
