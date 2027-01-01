-- Calm UI Task 8: Target Frame enlarged player DoTs via native 16001 TargetFrame:GetAuraContainer().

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

-- Confirm TargetDots NEVER touches C_UnitAuras (which throws in combat on 16001).
local unitAuraCalls = 0
_G.C_UnitAuras = {
  GetAuraDataByIndex = function() unitAuraCalls = unitAuraCalls + 1; error("secret") end,
  GetAuraSlots = function() unitAuraCalls = unitAuraCalls + 1; error("secret") end,
}

local largeSize, smallSize, spacing, updateCalls = 21, 17, 3, 0
local setFontCalls = 0
local mockCountdownFS = {
  GetObjectType = function() return "FontString" end,
  GetFont = function() return "Fonts\\FRIZQT__.TTF", 11, "" end,
  SetFont = function(self, p, s, f)
    self._path, self._size, self._flags = p, s, f
    setFontCalls = setFontCalls + 1
  end,
}
local mockAuraFrame = {
  Cooldown = {
    GetRegions = function() return mockCountdownFS end,
  },
}
local mockAuraContainer = {
  GetLargeAuraSize = function() return largeSize end,
  SetLargeAuraSize = function(_, v) largeSize = v end,
  GetSmallAuraSize = function() return smallSize end,
  SetSmallAuraSize = function(_, v) smallSize = v end,
  GetFlowLayoutSpacing = function() return spacing end,
  SetFlowLayoutSpacing = function(_, v) spacing = v end,
  UpdateAllAuras = function() updateCalls = updateCalls + 1 end,
  GetChildren = function() return mockAuraFrame end,
}
local tfMoved = false
_G.TargetFrame = {
  GetAuraContainer = function() return mockAuraContainer end,
  SetPoint = function() tfMoved = true end,
  ClearAllPoints = function() tfMoved = true end,
}

local pkg = {}
loadChunk("MightiePack/ErrorHandler.lua", "MightiePack", pkg)
loadChunk("MightiePack/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules.lua", "MightiePack", pkg)
loadChunk("MightiePack/Theme.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Fonts.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/TargetDots.lua", "MightiePack", pkg)

local fails = 0
local function check(cond, msg)
  if not cond then
    io.stderr:write("FAIL: " .. msg .. "\n")
    fails = fails + 1
  end
end

local C = pkg.CalmUI
local TD = assert(C.TargetDots, "CalmUI.TargetDots exported")

-- Master OFF -> leaves AuraContainer untouched.
check(TD.Apply() == "disabled", "Apply returns 'disabled' when master OFF")
check(largeSize == 21 and smallSize == 17, "AuraContainer untouched while master OFF")

-- Enable master + Fonts OFF -> enlarges player DoTs to 28px, shrinks others to 16px, ZERO SetFont calls!
pkg.SetModuleEnabled("CalmUI", true)
C.SetSubEnabled("fonts", false)
setFontCalls = 0
local status = TD.Apply()
check(status == "applied", "Apply succeeds out of combat")
check(largeSize == 28 and smallSize == 16, "player DoTs enlarged to 28px and others to 16px")
check(tfMoved == false, "TargetFrame Edit Mode position untouched")
check(unitAuraCalls == 0, "never calls C_UnitAuras (safe on 16001)")
check(setFontCalls == 0, "Fonts OFF makes zero SetFont calls on DoT countdowns")

-- Fonts ON -> styles countdown FontString with plates slot (Nunito + OUTLINE).
C.SetSubEnabled("fonts", true)
TD.StyleAuraCountdowns()
check(setFontCalls >= 1 and mockCountdownFS._path:find("Nunito-Bold.ttf", 1, true) ~= nil,
  "Fonts ON styles TargetFrame DoT countdown text with Nunito")

-- Combat deferral: calling Apply() during combat defers cleanly.
combat = true
largeSize = 21
check(TD.Apply() == "deferred" and largeSize == 21, "combat Apply() defers without touching AuraContainer")
combat = false
TD.OnCombatEnd()
check(largeSize == 28, "OnCombatEnd flushes deferred AuraContainer sizing")

-- B4-46 / B4-52: fail-closed fallback, skip StyleAuraCountdowns in combat, avoid re-styling cached cooldowns.
do
  local savedInCombat = pkg.InCombat
  pkg.InCombat = nil
  combat = true
  check(TD.Apply() == "deferred", "B4-46: TargetDots.Apply defers in combat without pkg.InCombat")
  check(TD.StyleAuraCountdowns() == false, "B4-52: StyleAuraCountdowns skips in combat")
  _G.InCombatLockdown = function() error("lockdown boom") end
  check(TD.Apply() == "deferred", "B4-46: TargetDots fails closed when InCombatLockdown throws")
  _G.InCombatLockdown = function() return combat end
  combat = false
  pkg.InCombat = savedInCombat

  local regionCalls = 0
  local origGetRegions = mockAuraFrame.Cooldown.GetRegions
  mockAuraFrame.Cooldown.GetRegions = function() regionCalls = regionCalls + 1 return mockCountdownFS end
  TD.StyleAuraCountdowns()
  check(regionCalls == 0, "B4-52: already-styled cooldown does not re-allocate GetRegions() table")
  TD.StyleAuraCountdowns(true)
  check(regionCalls == 1, "B4-52: forced font refresh re-styles cooldown regions")
  mockAuraFrame.Cooldown.GetRegions = origGetRegions
end

if fails > 0 then
  io.stderr:write(string.format("calm_ui_targetdots_spec: %d failure(s)\n", fails))
  os.exit(1)
end
print("calm_ui_targetdots_spec: ok")
