-- Calm UI Task 5: combat-safe Objective Tracker hide/restore via pkg.InCombat.

local function loadChunk(path, ...)
  local chunk, err = loadfile(path)
  assert(chunk, "loadfile(" .. path .. "): " .. tostring(err))
  return chunk(...)
end

_G.MightiePackDB = nil
_G.SlashCmdList = {}
_G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }

local combat = false
_G.InCombatLockdown = function() return combat end

local hideCalls, showCalls = 0, 0
local hookedShow = nil
_G.hooksecurefunc = function(obj, method, fn)
  if obj == _G.ObjectiveTrackerFrame and method == "Show" then hookedShow = fn end
end
_G.ObjectiveTrackerFrame = {
  _shown = true,
  _alpha = 1,
  Hide = function(self) hideCalls = hideCalls + 1; self._shown = false end,
  Show = function(self) showCalls = showCalls + 1; self._shown = true end,
  IsShown = function(self) return self._shown end,
  SetAlpha = function(self, a) self._alpha = a end,
}

local pkg = {}
loadChunk("MightiePack/ErrorHandler.lua", "MightiePack", pkg)
loadChunk("MightiePack/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules.lua", "MightiePack", pkg)
loadChunk("MightiePack/Theme.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/ObjectiveTracker.lua", "MightiePack", pkg)

local fails = 0
local function check(cond, msg)
  if not cond then
    io.stderr:write("FAIL: " .. msg .. "\n")
    fails = fails + 1
  end
end

local C = pkg.CalmUI
local OT = assert(C.ObjectiveTracker, "CalmUI.ObjectiveTracker exported")

-- Master ON, objectiveTracker defaults OFF -> untouched.
pkg.SetModuleEnabled("CalmUI", true)
check(OT.Apply() == "shown" and hideCalls == 0, "default OFF leaves ObjectiveTrackerFrame untouched")

-- Enable out of combat -> hides cleanly and re-hides if Blizzard calls Show().
C.SetSubEnabled("objectiveTracker", true)
check(hideCalls == 1 and _G.ObjectiveTrackerFrame._shown == false, "out-of-combat enable hides tracker")
check(type(hookedShow) == "function", "ObjectiveTracker Show hooked")
if type(hookedShow) == "function" then
  _G.ObjectiveTrackerFrame._shown = true
  hookedShow(_G.ObjectiveTrackerFrame)
  check(hideCalls == 2 and _G.ObjectiveTrackerFrame._shown == false and _G.ObjectiveTrackerFrame._alpha == 0,
    "Show hook re-hides tracker and keeps alpha 0 out of combat")

  -- Blizzard calling Show() mid-combat (e.g. quest progress update) keeps tracker invisible via SetAlpha(0)
  -- and defers Hide() until combat ends with zero Hide() calls during combat lockdown.
  combat = true
  _G.ObjectiveTrackerFrame._shown = true
  _G.ObjectiveTrackerFrame._alpha = 1
  local prevHides = hideCalls
  hookedShow(_G.ObjectiveTrackerFrame)
  check(hideCalls == prevHides, "Show hook makes zero Hide() calls during combat")
  check(_G.ObjectiveTrackerFrame._alpha == 0, "Show hook keeps tracker invisible (alpha 0) during combat")
  check(OT._pending == true, "Show hook defers Hide() to PLAYER_REGEN_ENABLED")
  combat = false
  OT.OnCombatEnd()
  check(hideCalls == prevHides + 1 and _G.ObjectiveTrackerFrame._shown == false,
    "OnCombatEnd flushes deferred Hide() after combat")
end

-- Review Focus #3: toggle OFF during combat -> deferred, zero Show/Hide calls until combat ends.
combat = true
local nr = C.SetSubEnabled("objectiveTracker", false)
check(nr == false, "disabling ObjectiveTracker needs no reload")
check(showCalls == 0 and _G.ObjectiveTrackerFrame._shown == false, "zero Show calls during InCombatLockdown")
check(OT.Apply() == "deferred", "Apply() returns 'deferred' in combat")

-- Combat ends -> pending restore flushes immediately.
combat = false
OT.OnCombatEnd()
check(showCalls == 1 and _G.ObjectiveTrackerFrame._shown == true and _G.ObjectiveTrackerFrame._alpha == 1,
  "OnCombatEnd restores ObjectiveTrackerFrame and alpha 1")

-- B4-46: fail-closed InCombatLockdown fallback when pkg.InCombat is absent.
do
  local savedInCombat = pkg.InCombat
  pkg.InCombat = nil
  combat = true
  check(OT.Apply() == "deferred", "B4-46: ObjectiveTracker defers in combat without pkg.InCombat")
  _G.InCombatLockdown = function() error("lockdown boom") end
  check(OT.Apply() == "deferred", "B4-46: ObjectiveTracker fails closed when InCombatLockdown throws")
  _G.InCombatLockdown = function() return combat end
  combat = false
  pkg.InCombat = savedInCombat
end

if fails > 0 then
  io.stderr:write(string.format("calm_ui_tracker_spec: %d failure(s)\n", fails))
  os.exit(1)
end
print("calm_ui_tracker_spec: ok")
