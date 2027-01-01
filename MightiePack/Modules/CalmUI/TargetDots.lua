-- MightiePack Calm UI — Target Frame enlarged player DoTs (Interface 16001).
-- Uses Blizzard's native TargetFrame:GetAuraContainer() Large/Small aura sizing
-- (verified in live 16001 probe: Large = player-cast debuffs, Small = others)
-- so zero C_UnitAuras calls occur in combat and Edit Mode placement stays intact.

local _, pkg = ...
local C = pkg.CalmUI
if type(C) ~= "table" then return end

local TD = {}
C.TargetDots = TD

TD.LARGE_SIZE = 28
TD.SMALL_SIZE = 16
TD.SPACING = 4

TD._pending = false
TD._hooked = false
TD._eventFrame = nil

local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) == "function" then
    local ok, v = pcall(fn)
    if not ok or v then return true end
  end
  return false
end

local styledCooldowns = setmetatable({}, { __mode = "k" })
local styledFontStrings = setmetatable({}, { __mode = "k" })

local function getContainer()
  local tf = rawget(_G, "TargetFrame")
  if type(tf) ~= "table" or type(tf.GetAuraContainer) ~= "function" then
    return nil
  end
  local ok, ac = pcall(tf.GetAuraContainer, tf)
  if ok and type(ac) == "table" then return ac end
  return nil
end

local function styleCooldown(cd, force)
  if type(cd) ~= "table" or type(cd.GetRegions) ~= "function" then return end
  if not force and styledCooldowns[cd] then return end
  local F = C.Fonts
  if type(F) ~= "table" then return end
  local ok, regions = pcall(function() return { cd:GetRegions() } end)
  if not ok or type(regions) ~= "table" then return end
  for _, reg in ipairs(regions) do
    if type(reg) == "table" and type(reg.GetObjectType) == "function" then
      if force or not styledFontStrings[reg] then
        local okT, ot = pcall(reg.GetObjectType, reg)
        if okT and ot == "FontString" then
          F.ApplyFontString(reg, "plates", 12)
          styledFontStrings[reg] = true
        end
      end
    end
  end
  styledCooldowns[cd] = true
end

function TD.StyleAuraCountdowns(force)
  if not C.IsSubEnabled("targetDots") or not C.IsSubEnabled("fonts") then return false end
  if inCombat() then return false end
  local ac = getContainer()
  if not ac or type(ac.GetChildren) ~= "function" then return false end
  local ok, children = pcall(function() return { ac:GetChildren() } end)
  if not ok or type(children) ~= "table" then return false end
  for _, child in ipairs(children) do
    if type(child) == "table" then
      local cd = child.Cooldown or child.cooldown
      if type(cd) == "table" then
        styleCooldown(cd, force)
      end
    end
  end
  return true
end

local function ensureHooks()
  if TD._hooked then return end
  TD._hooked = true
  if type(CreateFrame) == "function" then
    local ok, ef = pcall(CreateFrame, "Frame")
    if ok and type(ef) == "table" then
      TD._eventFrame = ef
      if type(ef.RegisterEvent) == "function" then
        pcall(ef.RegisterEvent, ef, "PLAYER_REGEN_ENABLED")
        pcall(ef.RegisterEvent, ef, "PLAYER_ENTERING_WORLD")
        pcall(ef.RegisterEvent, ef, "PLAYER_TARGET_CHANGED")
      end
      if type(ef.SetScript) == "function" then
        pcall(ef.SetScript, ef, "OnEvent", function(_, event)
          if event == "PLAYER_REGEN_ENABLED" then
            TD.OnCombatEnd()
          elseif event == "PLAYER_ENTERING_WORLD" and C.IsSubEnabled("targetDots") then
            TD.Apply()
          elseif event == "PLAYER_TARGET_CHANGED" and C.IsSubEnabled("targetDots") then
            TD.StyleAuraCountdowns()
          end
        end)
      end
    end
  end
  local tf = rawget(_G, "TargetFrame")
  local hsf = rawget(_G, "hooksecurefunc")
  if type(tf) == "table" and type(hsf) == "function" and type(tf.UpdateAuras) == "function" then
    pcall(hsf, tf, "UpdateAuras", function()
      if C.IsSubEnabled("targetDots") then
        TD.StyleAuraCountdowns()
      end
    end)
  end
  if type(C.Fonts) == "table" and type(C.Fonts.RegisterRefreshCallback) == "function" then
    C.Fonts.RegisterRefreshCallback(function()
      if C.IsSubEnabled("targetDots") then
        TD.StyleAuraCountdowns(true)
      end
    end)
  end
end

function TD.Apply()
  if not C.IsSubEnabled("targetDots") then
    return "disabled"
  end
  ensureHooks()
  if inCombat() then
    TD._pending = true
    return "deferred"
  end
  TD._pending = false
  local ac = getContainer()
  if not ac then
    return "no_container"
  end
  if type(ac.SetLargeAuraSize) == "function" then
    pcall(ac.SetLargeAuraSize, ac, TD.LARGE_SIZE)
  end
  if type(ac.SetSmallAuraSize) == "function" then
    pcall(ac.SetSmallAuraSize, ac, TD.SMALL_SIZE)
  end
  if type(ac.SetFlowLayoutSpacing) == "function" then
    pcall(ac.SetFlowLayoutSpacing, ac, TD.SPACING)
  end
  if type(ac.UpdateAllAuras) == "function" then
    pcall(ac.UpdateAllAuras, ac)
  end
  TD.StyleAuraCountdowns()
  return "applied"
end

function TD.OnCombatEnd()
  if not TD._pending then return false end
  TD.Apply()
  return true
end

C.RegisterSub("targetDots", {
  needsReloadOnDisable = true,
  Enable = TD.Apply,
  Apply = TD.Apply,
  Disable = function() end,
})
