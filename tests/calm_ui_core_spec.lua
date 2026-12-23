-- Calm UI Task 2: opt-in CalmUI module scaffold, _corrupt guard, 6 sub-toggles, role helper.

local function loadChunk(path, ...)
  local chunk, err = loadfile(path)
  assert(chunk, "loadfile(" .. path .. "): " .. tostring(err))
  return chunk(...)
end

local printed = {}
_G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) printed[#printed + 1] = tostring(msg) end }
_G.MightiePackDB = nil
_G.SlashCmdList = {}

local pkg = {}
loadChunk("MightiePack/ErrorHandler.lua", "MightiePack", pkg)
loadChunk("MightiePack/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules.lua", "MightiePack", pkg)
loadChunk("MightiePack/Theme.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Core.lua", "MightiePack", pkg)

local fails = 0
local function check(cond, msg)
  if not cond then
    io.stderr:write("FAIL: " .. msg .. "\n")
    fails = fails + 1
  end
end

local C = pkg.CalmUI
check(type(C) == "table", "pkg.CalmUI exported")
check(pkg.moduleDefaults.CalmUI == false, "pkg.moduleDefaults.CalmUI is explicitly false (opt-in)")

local s = pkg.GetSettings()
check(s.modules.CalmUI == false, "fresh install has CalmUI disabled")
check(C.IsMasterEnabled() == false, "IsMasterEnabled() false initially")
check(C.IsSubEnabled("fonts") == false, "IsSubEnabled('fonts') false while master is OFF")
check(C.IsSubEnabled("nameplates") == false, "IsSubEnabled('nameplates') false while master is OFF")

-- Opt-in: turning master ON exposes sub defaults (5 visual/combat ON, objectiveTracker OFF).
pkg.SetModuleEnabled("CalmUI", true)
check(C.IsMasterEnabled() == true, "IsMasterEnabled() true after opt-in")
check(C.IsSubEnabled("fonts") == true, "fonts defaults ON after master opt-in")
check(C.IsSubEnabled("tooltips") == true, "tooltips defaults ON after master opt-in")
check(C.IsSubEnabled("chat") == true, "chat defaults ON after master opt-in")
check(C.IsSubEnabled("targetDots") == true, "targetDots defaults ON after master opt-in")
check(C.IsSubEnabled("nameplates") == true, "nameplates defaults ON after master opt-in")
check(C.IsSubEnabled("objectiveTracker") == false, "objectiveTracker defaults OFF after master opt-in")

-- Review Focus #1: corrupt MightiePackDB.calmUI preserved under _corrupt.calmUI and reset cleanly.
printed = {}
_G.MightiePackDB.calmUI = "corrupt_string"
local cfg = C.GetConfig()
check(type(cfg) == "table", "corrupt calmUI reset to table")
check(type(_G.MightiePackDB._corrupt) == "table" and _G.MightiePackDB._corrupt.calmUI == "corrupt_string",
  "corrupt calmUI value preserved under MightiePackDB._corrupt.calmUI")
check(#printed >= 1, "corrupt calmUI printed a warning once")
check(cfg.subs.fonts == true and cfg.subs.objectiveTracker == false, "repaired defaults valid")

-- Sub-module registry & reload-on-disable contract.
local enabledCount, disabledCount = 0, 0
C.RegisterSub("tooltips", {
  needsReloadOnDisable = true,
  Enable = function() enabledCount = enabledCount + 1 end,
  Disable = function() disabledCount = disabledCount + 1 end,
})
local needsReload = C.SetSubEnabled("tooltips", false)
check(needsReload == true, "disabling hooked sub returns needsReload=true")
check(C.IsSubEnabled("tooltips") == false, "tooltips now disabled")
check(disabledCount == 1, "Disable hook invoked")
local needsReloadOn = C.SetSubEnabled("tooltips", true)
check(needsReloadOn == false, "enabling sub returns needsReload=false")
check(enabledCount == 1, "Enable hook invoked")

-- Role helper: reads UnitGroupRolesAssigned or Touchstone role, safe fallback false.
_G.UnitGroupRolesAssigned = function() return "TANK" end
check(C.IsTankRole() == true, "IsTankRole true when group role is TANK")
_G.UnitGroupRolesAssigned = function() return "DAMAGER" end
check(C.IsTankRole() == false, "IsTankRole false when group role is DAMAGER")
_G.UnitGroupRolesAssigned = function() return "NONE" end
_G.UnitClass = function() return "Warrior", "WARRIOR" end
_G.ChestAdvisorDB = { spec = { WARRIOR = "protection" } }
check(C.IsTankRole() == true, "IsTankRole falls back to Touchstone tank spec")
_G.ChestAdvisorDB = { spec = { WARRIOR = "arms" } }
check(C.IsTankRole() == false, "IsTankRole false for non-tank Touchstone spec")
_G.ChestAdvisorDB = nil
check(C.IsTankRole() == false, "IsTankRole safely false when Touchstone unset")

-- Slash routing: /mp ui and /mp uiprobe
local openedTab, probed = nil, false
pkg.Window = { Open = function(tab) openedTab = tab end }
C.Probe = { Run = function() probed = true end }
_G.SlashCmdList.MIGHTIEPACK("ui")
check(openedTab == "calm_ui", "/mp ui opens calm_ui tab")
_G.SlashCmdList.MIGHTIEPACK("uiprobe")
check(probed == true, "/mp uiprobe triggers CalmUI.Probe.Run")

if fails > 0 then
  io.stderr:write(string.format("calm_ui_core_spec: %d failure(s)\n", fails))
  os.exit(1)
end
print("calm_ui_core_spec: ok")
