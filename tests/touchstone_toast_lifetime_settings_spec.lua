-- touchstone_toast_lifetime_settings_spec.lua — B10 (Wonder audit Part B):
-- the toast lifetime is slash-only.
--
-- THE GAP. `/up toast lifetime <1-30>` is persisted, documented in the
-- main help list like a headline feature — and has no Settings control,
-- while its sibling (the toast on/off checkbox) sits right there. The
-- audit's verdict: a control beside the checkbox, or demote it in help;
-- the current state is the worst of both. This spec pins the control.
--
-- WHAT THIS FILE PINS, on the live hosted path (Settings sub-tab, the
-- real slash setter behind the slider):
--   1. a toast lifetime slider exists, ranged 1..30 like the setter;
--   2. it starts at the shipped default, 3.5, with the value shown;
--   3. a non-drag value change writes through the slash path:
--      ChestAdvisorDB.toast.lifetime moves and toastState agrees;
--   4. the setter's clamp is the slider's truth too: asking for 45
--      lands on 30, and the control reads back 30;
--   5. a drag updates only the label; the value applies on mouse-up
--      (the window-scale slider's contract, same reason: applying
--      mid-drag moves the control under the cursor);
--   6. a lifetime set by slash is what the slider shows after a
--      re-render.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

local pkg = {}
local function loadFile(path)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
local okEnable, errEnable = pcall(pkg.EnableModules)
check(okEnable, "the enabled modules start: " .. tostring(errEnable))

local W = pkg.Window
local SF = rawget(_G, "StatForge")
check(type(W) == "table" and type(SF) == "table", "the window and the vendored body exist")
if not (type(W) == "table" and type(SF) == "table") then
  io.stderr:write(failed .. " of " .. checks .. " check(s) failed\n")
  os.exit(1)
end

W.Open("touchstone")
SF.SelectTab("options")
local L = type(SF.OptionsTabLayout) == "function" and SF.OptionsTabLayout() or nil
check(type(L) == "table" and type(L.host) == "table", "the Settings tab rendered")
if type(L) ~= "table" or type(L.host) ~= "table" then
  io.stderr:write(failed .. " of " .. checks .. " check(s) failed\n")
  os.exit(1)
end
local host = L.host
local slider = host.toastLifeSlider
check(type(slider) == "table", "1. the toast lifetime slider exists on the Settings tab")
if type(slider) ~= "table" then
  io.stderr:write(failed .. " of " .. checks .. " check(s) failed\n")
  os.exit(1)
end
local lo, hi = slider:GetMinMaxValues()
check(lo == 1 and hi == 30, "1. its range is the setter's 1..30 (got " .. tostring(lo) .. ".." .. tostring(hi) .. ")")
check(math.abs((slider:GetValue() or 0) - 3.5) < 1e-9,
  "2. it starts at the 3.5s default (got " .. tostring(slider:GetValue()) .. ")")
check(type(host.toastLifeValue) == "table" and host.toastLifeValue:GetText() == "3.5s",
  "2. the value label shows 3.5s (got " .. tostring(type(host.toastLifeValue) == "table" and host.toastLifeValue:GetText()) .. ")")

local advisor = rawget(_G, "ChestAdvisor")
local function storedLife()
  return type(ChestAdvisorDB) == "table" and type(ChestAdvisorDB.toast) == "table"
    and ChestAdvisorDB.toast.lifetime or nil
end
local function fireValue(v)
  check(type(slider.scripts) == "table" and type(slider.scripts.OnValueChanged) == "function",
    "the slider has an OnValueChanged script")
  if type(slider.scripts) == "table" and type(slider.scripts.OnValueChanged) == "function" then
    slider.scripts.OnValueChanged(slider, v)
  end
end

fireValue(10)
check(storedLife() == 10, "3. a plain value change persists lifetime 10 (got " .. tostring(storedLife()) .. ")")
check(type(advisor.toastState) == "function" and advisor.toastState().lifetime == 10,
  "3. toastState agrees the next toast gets 10")
check(host.toastLifeValue:GetText() == "10s",
  "3. the label reads back 10s (got " .. tostring(host.toastLifeValue:GetText()) .. ")")

fireValue(45)
check(storedLife() == 30, "4. asking for 45 clamps to 30 (got " .. tostring(storedLife()) .. ")")
check(math.abs((slider:GetValue() or 0) - 30) < 1e-9,
  "4. the slider reads back the clamped 30 (got " .. tostring(slider:GetValue()) .. ")")

-- drag: label only, until mouse-up
if type(slider.scripts) == "table" and type(slider.scripts.OnMouseDown) == "function" then
  slider.scripts.OnMouseDown(slider)
end
fireValue(12)
check(storedLife() == 30, "5. mid-drag the stored value does not move (got " .. tostring(storedLife()) .. ")")
check(host.toastLifeValue:GetText() == "12s",
  "5. mid-drag the label follows (got " .. tostring(host.toastLifeValue:GetText()) .. ")")
if type(slider.scripts) == "table" and type(slider.scripts.OnMouseUp) == "function" then
  slider.scripts.OnMouseUp(slider)
end
check(storedLife() == 12, "5. mouse-up applies the dragged 12 (got " .. tostring(storedLife()) .. ")")

SlashCmdList.CHESTADVISOR("toast lifetime 7")
check(storedLife() == 7, "6. precondition: the slash setter stored 7")
SF.SelectTab("options")
check(math.abs((slider:GetValue() or 0) - 7) < 1e-9,
  "6. after re-render the slider shows the slash-set 7 (got " .. tostring(slider:GetValue()) .. ")")
check(host.toastLifeValue:GetText() == "7s",
  "6. and the label agrees (got " .. tostring(host.toastLifeValue:GetText()) .. ")")

io.stderr:write(checks .. " checks, " .. failed .. " failed\n")
os.exit(failed == 0 and 0 or 1)
