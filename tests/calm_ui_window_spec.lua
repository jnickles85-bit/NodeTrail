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

-- Build and open the Calm UI tab.
W.Open("calm_ui")
local tab = assert(W.CalmUITab, "Window.CalmUITab exported")
check(tab._built == true, "CalmUITab built on open")
check(tab._enableBtn ~= nil, "Master Enable button rendered while CalmUI is OFF")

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

if fails > 0 then
  io.stderr:write(string.format("calm_ui_window_spec: %d failure(s)\n", fails))
  os.exit(1)
end
print("calm_ui_window_spec: ok")
