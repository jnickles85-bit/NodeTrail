-- forager_otg_toggle_spec.lua — the On the Grind checkbox in the Forager
-- tab's header row (owner request, Dec 16, 2026).
--
-- What this pins:
--   1. the tab builds the checkbox beside the coverage line, labelled
--      "On the Grind", starting unticked while the ledger window is shut;
--   2. ticking it opens the ledger window, unticking closes it — the
--      click goes through the window's own Open/Close;
--   3. the checkbox READS the window's state on every Render: opening or
--      closing the window any other way (its close button, /otg) is
--      reflected the next time the tab renders;
--   4. with the On the Grind module itself off, a tick is refused: the
--      window stays shut and the box snaps back to unticked (Pack
--      Settings stays the one place modules are switched on).
--
-- Run from the repo root:  lua5.1 tests/forager_otg_toggle_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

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

-- ── Client surfaces the two modules touch ─────────────────────────────
GetRealZoneText = function() return "Westfall" end
GetSubZoneText = function() return "" end
C_Map.GetMapInfo = function() return { name = "Westfall" } end
C_Map.GetPlayerMapPosition = function()
  return { GetXY = function() return 0.40, 0.60 end }
end
GetItemInfo = function() return nil end
C_Item = { GetItemInfo = GetItemInfo }
LOOT_ITEM_SELF = "You loot: %s."
LOOT_ITEM_SELF_MULTIPLE = "You loot: %sx%d."
time = function() return 1700000000 end

-- ── Load the stack ────────────────────────────────────────────────────
local pkg = {}
pkg.Print = function() end

local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

MightiePackDB = { modules = { OnTheGrind = true, Forager = true } }
OnTheGrindDB = nil
ForagerDB = nil

loadFile("Theme.lua")
loadFile("Modules/Forager/Data.lua")
loadFile("Modules/Forager/Core.lua")
loadFile("Modules/OnTheGrind/PriceSources.lua")
loadFile("Modules/OnTheGrind/Core.lua")
loadFile("Modules/OnTheGrind/Window.lua")

local T = pkg.Theme
local FG = pkg.Forager
local O = pkg.OnTheGrind
local W = pkg.OnTheGrindWindow
check(type(FG) == "table" and type(O) == "table" and type(W) == "table",
  "Forager, OnTheGrind and its window loaded")

local enabled = { Forager = true, OnTheGrind = true }
pkg.IsModuleEnabled = function(name) return enabled[name] == true end

local host = C.NewFrame("Frame", nil, UIParent)
host:SetSize(928, 576)
pkg.Window = {
  UI = T,
  hosts = { forager = host },
  MODULE_OFF_TEXT = { forager = "Forager is off." },
  OnSelect = function() end,
}
loadFile("Window/ForagerTab.lua")
local TAB = pkg.Window.ForagerTab
check(type(TAB) == "table", "the Forager tab registered")

FG._profs = { Herbalism = 100 }
check(O.Enable() == true, "On the Grind enables")

-- ── 1. The checkbox exists, labelled, unticked ────────────────────────
check(TAB.Render() == true, "the tab renders")
local w = TAB.widgets
check(type(w) == "table" and type(w.otgCheck) == "table",
  "the header checkbox is built")
check(type(w.otgCheckLabel) == "table"
  and w.otgCheckLabel.text == "On the Grind",
  "the checkbox is labelled 'On the Grind'")
check(w.otgCheck:GetChecked() == false, "unticked while the window is shut")
check(W.IsShown() == false, "the ledger window starts shut")

local function clickCheckbox(checked)
  w.otgCheck:SetChecked(checked)
  local fn = w.otgCheck:GetScript("OnClick")
  check(type(fn) == "function", "the checkbox has an OnClick handler")
  if type(fn) == "function" then fn(w.otgCheck) end
end

-- ── 2. Tick opens, untick closes ──────────────────────────────────────
clickCheckbox(true)
check(W.IsShown() == true, "ticking the box opens the ledger window")
check(w.otgCheck:GetChecked() == true, "the box stays ticked while open")
clickCheckbox(false)
check(W.IsShown() == false, "unticking the box closes the ledger window")
check(w.otgCheck:GetChecked() == false, "the box stays unticked while shut")

-- ── 3. Render reflects changes made elsewhere ─────────────────────────
W.Open()
check(W.IsShown() == true, "window opened directly")
TAB.Render()
check(w.otgCheck:GetChecked() == true,
  "Render ticks the box for a window opened elsewhere")
W.Close()
TAB.Render()
check(w.otgCheck:GetChecked() == false,
  "Render unticks the box for a window closed elsewhere")

-- ── 4. Module off: a tick is refused and snaps back ───────────────────
enabled.OnTheGrind = false
TAB.Render()
clickCheckbox(true)
check(W.IsShown() == false, "module off: the window stays shut")
check(w.otgCheck:GetChecked() == false, "module off: the box snaps back")
enabled.OnTheGrind = true
TAB.Render()
clickCheckbox(true)
check(W.IsShown() == true, "module back on: the box opens the window again")
W.Close()

if failed == 0 then
  print(string.format("forager_otg_toggle_spec: %d check(s), 0 failed", checks))
  print("forager_otg_toggle_spec: ok")
else
  print(string.format("forager_otg_toggle_spec: %d of %d check(s) failed",
    failed, checks))
  os.exit(1)
end
