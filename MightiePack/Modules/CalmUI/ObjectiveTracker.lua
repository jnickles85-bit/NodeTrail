-- MightiePack Calm UI — combat-safe Objective Tracker hide/restore.
-- Uses pkg.InCombat() and defers Show/Hide mutations to PLAYER_REGEN_ENABLED.

local _, pkg = ...
local C = pkg.CalmUI
if type(C) ~= "table" then return end

local OT = {}
C.ObjectiveTracker = OT

OT._pending = false
OT._hiddenByUs = false
OT._eventFrame = nil
OT._showHooked = false

local function getTracker()
  local f = rawget(_G, "ObjectiveTrackerFrame")
  if type(f) == "table" then return f end
  local q = rawget(_G, "QuestWatchFrame")
  if type(q) == "table" then return q end
  return nil
end

local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) == "function" then
    local ok, v = pcall(fn)
    if not ok or v then return true end
  end
  return false
end

local function ensureEventFrame()
  if OT._eventFrame then return end
  if type(CreateFrame) ~= "function" then return end
  local ok, f = pcall(CreateFrame, "Frame")
  if not ok or type(f) ~= "table" then return end
  OT._eventFrame = f
  if type(f.RegisterEvent) == "function" then
    pcall(f.RegisterEvent, f, "PLAYER_REGEN_ENABLED")
  end
  if type(f.SetScript) == "function" then
    pcall(f.SetScript, f, "OnEvent", function(_, event)
      if event == "PLAYER_REGEN_ENABLED" then
        OT.OnCombatEnd()
      end
    end)
  end
end

local function ensureShowHook(tracker)
  if OT._showHooked or type(tracker) ~= "table" then return end
  local hsf = rawget(_G, "hooksecurefunc")
  if type(hsf) == "function" and type(tracker.Show) == "function" then
    OT._showHooked = true
    pcall(hsf, tracker, "Show", function(self)
      if C.IsSubEnabled("objectiveTracker") then
        if type(self.SetAlpha) == "function" then
          pcall(self.SetAlpha, self, 0)
        end
        if inCombat() then
          OT._pending = true
          ensureEventFrame()
        elseif type(self.Hide) == "function" then
          pcall(self.Hide, self)
        end
      end
    end)
  end
end

function OT.Apply()
  local wantHide = C.IsSubEnabled("objectiveTracker")
  if inCombat() then
    OT._pending = true
    ensureEventFrame()
    return "deferred"
  end
  OT._pending = false
  local tracker = getTracker()
  if not tracker then
    return wantHide and "hidden" or "shown"
  end
  if wantHide then
    ensureShowHook(tracker)
    if type(tracker.SetAlpha) == "function" then
      pcall(tracker.SetAlpha, tracker, 0)
    end
    if type(tracker.Hide) == "function" then
      pcall(tracker.Hide, tracker)
    end
    OT._hiddenByUs = true
    return "hidden"
  end
  if OT._hiddenByUs then
    if type(tracker.SetAlpha) == "function" then
      pcall(tracker.SetAlpha, tracker, 1)
    end
    if type(tracker.Show) == "function" then
      pcall(tracker.Show, tracker)
    end
    OT._hiddenByUs = false
  end
  return "shown"
end

function OT.OnCombatEnd()
  if not OT._pending then return false end
  OT.Apply()
  return true
end

C.RegisterSub("objectiveTracker", {
  needsReloadOnDisable = false,
  Enable = OT.Apply,
  Apply = OT.Apply,
  Disable = OT.Apply,
})
