-- Calm UI Task 6: Calm UI sidebar tab (INTERFACE -> Calm UI) with 6 sub-toggles and 3 font slots.

local function loadChunk(path, ...)
  local chunk, err = loadfile(path)
  assert(chunk, "loadfile(" .. path .. "): " .. tostring(err))
  return chunk(...)
end

local fakeui = dofile("tests/support/fakeui.lua")
fakeui.install()

_G.MightiePackDB = nil
_G.SlashCmdList = {}

local pkg = {}
loadChunk("MightiePack/ErrorHandler.lua", "MightiePack", pkg)
loadChunk("MightiePack/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules.lua", "MightiePack", pkg)
loadChunk("MightiePack/Theme.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Fonts.lua", "MightiePack", pkg)
loadChunk("MightiePack/Window.lua", "MightiePack", pkg)
loadChunk("MightiePack/Window/CalmUITab.lua", "MightiePack", pkg)

local fails = 0
local function check(cond, msg)
  if not cond then
    io.stderr:write("FAIL: " .. msg .. "\n")
    fails = fails + 1
  end
end

local W = pkg.Window
local C = pkg.CalmUI

-- Sidebar includes INTERFACE -> Calm UI tab.
check(W.NAV_BY_KEY.calm_ui ~= nil and W.NAV_BY_KEY.calm_ui.tab == "calm_ui",
  "Window.NAV includes calm_ui entry")
check(W.TAB_LABELS.calm_ui == "Calm UI", "TAB_LABELS.calm_ui is 'Calm UI'")

local T = pkg.Theme
local buttonBuilds = 0
local origButton = T.Button
T.Button = function(...)
  buttonBuilds = buttonBuilds + 1
  return origButton(...)
end

-- Build and open the Calm UI tab.
W.Open("calm_ui")
local tab = assert(W.CalmUITab, "Window.CalmUITab exported")
check(tab._built == true, "CalmUITab built on open")
check(tab._enableBtn ~= nil, "Master Enable button rendered while CalmUI is OFF")
check(buttonBuilds == 14, "all 14 CalmUITab buttons built through T.Button (got " .. buttonBuilds .. ")")
check(tab._enableBtn:GetScript("OnEnter") ~= nil
  and tab._enableBtn:GetScript("OnMouseDown") ~= nil
  and tab._enableBtn:GetScript("OnDisable") ~= nil,
  "header button carries T.Button hover/pushed/disabled handlers")
check(tab._enableBtn._label and tab._enableBtn._label:GetText() == "Enable Calm UI",
  "header button reads 'Enable Calm UI' while CalmUI is OFF")

-- Clicking header button toggles Calm UI ON -> keeps button shown as 'Disable Calm UI'.
tab._enableBtn:GetScript("OnClick")(tab._enableBtn)
check(C.IsMasterEnabled() == true, "clicking header button enables Calm UI")
check(pkg.modules and pkg.modules.CalmUI and pkg.modules.CalmUI.loaded == true,
  "enabling via header button marks pkg.modules.CalmUI.loaded = true")
check(tab._enableBtn:IsShown() == true, "header button remains visible when Calm UI is ON")
check(tab._enableBtn._label and tab._enableBtn._label:GetText() == "Disable Calm UI",
  "header button reads 'Disable Calm UI' while CalmUI is ON")

-- Clicking header button again toggles Calm UI OFF -> 'Enable Calm UI'.
tab._enableBtn:GetScript("OnClick")(tab._enableBtn)
check(C.IsMasterEnabled() == false, "clicking header button again disables Calm UI")
check(pkg.modules and pkg.modules.CalmUI and pkg.modules.CalmUI.loaded == false,
  "disabling via header button marks pkg.modules.CalmUI.loaded = false")
check(tab._enableBtn._label and tab._enableBtn._label:GetText() == "Enable Calm UI",
  "header button returns to 'Enable Calm UI' after disabling")

-- Re-enabling through EnableModules flips loaded back to true cleanly.
pkg.SetModuleEnabled("CalmUI", true)
pkg.EnableModules()
check(pkg.modules and pkg.modules.CalmUI and pkg.modules.CalmUI.loaded == true,
  "EnableModules re-enables CalmUI after tab disable")
-- Return to OFF state for subsequent checks expecting toggle parity.
tab._enableBtn:GetScript("OnClick")(tab._enableBtn)
check(pkg.modules and pkg.modules.CalmUI and pkg.modules.CalmUI.loaded == false,
  "second disable via header button marks pkg.modules.CalmUI.loaded = false")

-- Static hygiene pins (audit N-09): no hand-rolled makeButton or dead cb._mark branch.
local fh = assert(io.open("MightiePack/Window/CalmUITab.lua", "r"))
local src = fh:read("*a")
fh:close()
check(src:find("makeButton", 1, true) == nil, "CalmUITab.lua removes hand-rolled makeButton")
check(src:find("cb._mark", 1, true) == nil, "CalmUITab.lua removes dead cb._mark branch")

-- Count the 7 sub-toggle checkboxes and 3 font slot controls.
local subCount = 0
for _, k in ipairs(C.SUB_ORDER) do
  if tab._subChecks and tab._subChecks[k] then subCount = subCount + 1 end
end
check(subCount == 7, "all 7 sub-toggle checkboxes rendered (got " .. subCount .. ")")
check(tab._resetBuffBarBtn ~= nil, "Reset Bar button rendered beside buffAlerts toggle")

local slotCount = 0
for _, s in ipairs(C.Fonts.SLOT_ORDER) do
  if tab._fontControls and tab._fontControls[s] then slotCount = slotCount + 1 end
end
check(slotCount == 3, "all 3 font slot control rows rendered (got " .. slotCount .. ")")

-- Clicking a font cycle button advances font and calls Fonts.ApplyAll.
pkg.SetModuleEnabled("CalmUI", true)
local applyCount = 0
local origApply = C.Fonts.ApplyAll
C.Fonts.ApplyAll = function(...) applyCount = applyCount + 1; return origApply(...) end
local prevFont = C.GetConfig().fonts.ui.font
tab.CycleFont("ui")
check(C.GetConfig().fonts.ui.font ~= prevFont, "CycleFont updates ui font in SavedVariables")
check(applyCount == 1, "CycleFont invokes Fonts.ApplyAll")

-- H-09: failed sub Enable returns false from EnableAll and leaves loaded=false;
-- subsequent success sets loaded=true and clears stale loadError/refused.
do
  pkg.modules.CalmUI.loaded = false
  pkg.modules.CalmUI.loadError = "stale error"
  pkg.modules.CalmUI.refused = "stale refusal"
  local savedSub = C._subs.fonts
  local failOnce = true
  C._subs.fonts = {
    Enable = function()
      if failOnce then error("boom enable") end
    end,
    Disable = function() end,
  }
  pkg.SetModuleEnabled("CalmUI", false)
  tab._enableBtn:GetScript("OnClick")(tab._enableBtn)
  check(pkg.modules.CalmUI.loaded == false,
    "H-09: failing sub Enable leaves pkg.modules.CalmUI.loaded = false")
  check(pkg.modules.CalmUI.loadError == "stale error" and pkg.modules.CalmUI.refused == "stale refusal",
    "H-09: failing sub Enable does not clear stale loadError/refused")
  failOnce = false
  pkg.SetModuleEnabled("CalmUI", false)
  tab._enableBtn:GetScript("OnClick")(tab._enableBtn)
  check(pkg.modules.CalmUI.loaded == true,
    "H-09: succeeding EnableAll marks pkg.modules.CalmUI.loaded = true")
  check(pkg.modules.CalmUI.loadError == nil and pkg.modules.CalmUI.refused == nil,
    "H-09: succeeding EnableAll clears loadError and refused")
  C._subs.fonts = savedSub
end

if fails > 0 then
  io.stderr:write(string.format("calm_ui_window_spec: %d failure(s)\n", fails))
  os.exit(1)
end
print("calm_ui_window_spec: ok")
