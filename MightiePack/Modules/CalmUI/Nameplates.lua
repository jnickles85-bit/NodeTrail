-- MightiePack Calm UI — Calm Craft / Loud Alerts enemy nameplates (Interface 16001).
--
-- Key 16001 invariants (verified from live SavedVariables probe + whole-branch review):
--   * Enemy nameplates ONLY — recycled enemy plates clear/hide all chrome when reused
--     for friendly town players or NPCs.
--   * Zero global hooks or events registered while CalmUI is OFF (opt-in invariant).
--   * Health bar ALWAYS drains live: tints Blizzard's native StatusBar fill via
--     healthBar:SetStatusBarColor(r, g, b) inside CompactUnitFrame_UpdateHealthColor
--     (never placing an opaque overlay over healthBar and never mutating r/g/b cache).
--   * All borders, aggro pulse, interruptible cast glow (SetAlphaFromBoolean called on
--     Texture regions), and MANA / ! badges sit OUTSIDE healthBar at hb level + 1.
--   * Every unit read checks issecretvalue() BEFORE any comparison or tostring() and
--     fails CLOSED on secrets. AurasFrame scaling defers out of pkg.InCombat().

local _, pkg = ...
local C = pkg.CalmUI
local T = pkg.Theme
if type(C) ~= "table" or type(T) ~= "table" then return end

local NP = {}
C.Nameplates = NP

NP._hooked = false
NP._eventFrame = nil
NP._pendingAuraFrames = {}

local ELITE_CLASSES = {
  elite = true,
  rareelite = true,
  rare = true,
  worldboss = true,
}

local function isSecret(v)
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function inCombat()
  if type(pkg.InCombat) == "function" then
    return pkg.InCombat() == true
  end
  return false
end

local function safeCall(globalName, ...)
  local fn = rawget(_G, globalName)
  if type(fn) ~= "function" then return false, nil end
  return pcall(fn, ...)
end

-- Fails CLOSED when UnitIsFriend/UnitCanAttack return secrets or fail.
local function isEnemyUnit(unit)
  if type(unit) ~= "string" or isSecret(unit) or unit == "" then
    return false
  end
  local okF, isFriend = safeCall("UnitIsFriend", "player", unit)
  if not okF or isSecret(isFriend) or isFriend then
    return false
  end
  local okA, canAttack = safeCall("UnitCanAttack", "player", unit)
  if okA and not isSecret(canAttack) then
    return canAttack == true
  end
  return false
end

local function aggroContextActive()
  local okG, inGroup = safeCall("IsInGroup")
  if okG and not isSecret(inGroup) and inGroup then
    return true
  end
  local okP, hasPet = safeCall("UnitExists", "pet")
  if okP and not isSecret(hasPet) and hasPet then
    return true
  end
  return false
end

function NP.ClassifyUnit(unit)
  local state = {
    isEnemy = false,
    isCaster = false,
    isElite = false,
    isAggroAlert = false,
  }
  if not isEnemyUnit(unit) then
    return state
  end
  state.isEnemy = true

  -- 1. Mana / Caster cue (non-secret UnitPowerType == 0, verified against UnitPowerMax if non-secret).
  local okP, pType = safeCall("UnitPowerType", unit)
  if okP and not isSecret(pType) and pType == 0 then
    local okM, pMax = safeCall("UnitPowerMax", unit, 0)
    if okM and not isSecret(pMax) and type(pMax) == "number" then
      state.isCaster = (pMax > 0)
    else
      state.isCaster = true
    end
  end

  -- 2. Elite / Rare cue (non-secret UnitClassification).
  local okC, cls = safeCall("UnitClassification", unit)
  if okC and not isSecret(cls) and type(cls) == "string" then
    state.isElite = (ELITE_CLASSES[cls] == true)
  end

  -- 3. Role-aware Aggro Alert (only active in group or with active pet).
  if aggroContextActive() then
    local okT, threat = safeCall("UnitThreatSituation", "player", unit)
    if okT and not isSecret(threat) then
      local isTank = type(C.IsTankRole) == "function" and C.IsTankRole() == true
      if isTank then
        local uacFn = rawget(_G, "UnitAffectingCombat")
        local mobInCombat = false
        if type(uacFn) == "function" then
          local okU, v = pcall(uacFn, unit)
          if okU and not isSecret(v) and v then mobInCombat = true end
        end
        if mobInCombat and (threat == nil or (type(threat) == "number" and threat < 2)) then
          state.isAggroAlert = true
        end
      else
        if type(threat) == "number" and threat >= 2 then
          state.isAggroAlert = true
        end
      end
    end
  end

  return state
end

local function syncAboveBar(frame, hb, delta)
  if type(frame) ~= "table" or type(hb) ~= "table" then return end
  if type(hb.GetFrameLevel) == "function" and type(frame.SetFrameLevel) == "function" then
    local okL, lvl = pcall(hb.GetFrameLevel, hb)
    if okL and type(lvl) == "number" then
      pcall(frame.SetFrameLevel, frame, lvl + (delta or 1))
    end
  end
end

local function makeHollowBorder(parent, anchorTo, outset, thickness)
  if type(CreateFrame) ~= "function" then return nil end
  local ok, f = pcall(CreateFrame, "Frame", nil, parent)
  if not ok or type(f) ~= "table" then return nil end
  syncAboveBar(f, anchorTo, 1)
  if type(f.SetPoint) == "function" then
    pcall(f.SetPoint, f, "TOPLEFT", anchorTo, "TOPLEFT", -outset, outset)
    pcall(f.SetPoint, f, "BOTTOMRIGHT", anchorTo, "BOTTOMRIGHT", outset, -outset)
  end
  local edges = {}
  local function mkEdge()
    if type(f.CreateTexture) ~= "function" then return nil end
    local okT, tex = pcall(f.CreateTexture, f, nil, "OVERLAY")
    if not okT or type(tex) ~= "table" then return nil end
    edges[#edges + 1] = tex
    return tex
  end
  local top, bot, left, right = mkEdge(), mkEdge(), mkEdge(), mkEdge()
  if top and type(top.SetPoint) == "function" then
    pcall(top.SetPoint, top, "TOPLEFT", f, "TOPLEFT", 0, 0)
    pcall(top.SetPoint, top, "TOPRIGHT", f, "TOPRIGHT", 0, 0)
    if type(top.SetHeight) == "function" then pcall(top.SetHeight, top, thickness) end
  end
  if bot and type(bot.SetPoint) == "function" then
    pcall(bot.SetPoint, bot, "BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    pcall(bot.SetPoint, bot, "BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    if type(bot.SetHeight) == "function" then pcall(bot.SetHeight, bot, thickness) end
  end
  if left and type(left.SetPoint) == "function" then
    pcall(left.SetPoint, left, "TOPLEFT", f, "TOPLEFT", 0, 0)
    pcall(left.SetPoint, left, "BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    if type(left.SetWidth) == "function" then pcall(left.SetWidth, left, thickness) end
  end
  if right and type(right.SetPoint) == "function" then
    pcall(right.SetPoint, right, "TOPRIGHT", f, "TOPRIGHT", 0, 0)
    pcall(right.SetPoint, right, "BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    if type(right.SetWidth) == "function" then pcall(right.SetWidth, right, thickness) end
  end
  f._edges = edges
  function f:SetBorderColor(r, g, b, a)
    for _, tex in ipairs(self._edges) do
      if type(tex.SetColorTexture) == "function" then
        pcall(tex.SetColorTexture, tex, r, g, b, a or 1)
      end
    end
  end
  function f:SetEdgesAlpha(alpha)
    for _, tex in ipairs(self._edges) do
      if type(tex.SetAlpha) == "function" then pcall(tex.SetAlpha, tex, alpha) end
    end
    if type(self.SetAlpha) == "function" then pcall(self.SetAlpha, self, alpha) end
  end
  function f:SetEdgesAlphaFromBoolean(secretBool, trueAlpha, falseAlpha)
    local usedRegion = false
    for _, tex in ipairs(self._edges) do
      if type(tex.SetAlphaFromBoolean) == "function" then
        pcall(tex.SetAlphaFromBoolean, tex, secretBool, trueAlpha, falseAlpha)
        usedRegion = true
      end
    end
    if usedRegion then
      if type(self.SetAlpha) == "function" then pcall(self.SetAlpha, self, 1) end
    elseif type(self.SetAlphaFromBoolean) == "function" then
      pcall(self.SetAlphaFromBoolean, self, secretBool, trueAlpha, falseAlpha)
    end
  end
  return f
end

local function getHealthBar(uf)
  if type(uf) ~= "table" then return nil end
  if type(uf.HealthBarsContainer) == "table" and type(uf.HealthBarsContainer.healthBar) == "table" then
    return uf.HealthBarsContainer.healthBar
  end
  if type(uf.healthBar) == "table" then return uf.healthBar end
  return nil
end

local function getCastBar(uf)
  if type(uf) ~= "table" then return nil end
  if type(uf.CastBarsContainer) == "table" and type(uf.CastBarsContainer.castBar) == "table" then
    return uf.CastBarsContainer.castBar
  end
  if type(uf.castBar) == "table" then return uf.castBar end
  return nil
end

local function hideChrome(uf)
  if type(uf) ~= "table" then return end
  local chrome = uf._calmChrome
  if type(chrome) == "table" then
    if chrome._border and type(chrome._border.Hide) == "function" then
      pcall(chrome._border.Hide, chrome._border)
    end
    if chrome._kickGlow then
      chrome._kickGlow:SetEdgesAlpha(0)
    end
    if chrome._manaTag and type(chrome._manaTag.Hide) == "function" then
      pcall(chrome._manaTag.Hide, chrome._manaTag)
    end
    if chrome._aggroTag and type(chrome._aggroTag.Hide) == "function" then
      pcall(chrome._aggroTag.Hide, chrome._aggroTag)
    end
  end
end

local function ensureChrome(uf, hb)
  if uf._calmChrome then return uf._calmChrome end
  local chrome = {}
  -- Hollow outer border around healthBar (NEVER covers the moving fill interior).
  chrome._border = makeHollowBorder(uf, hb, 1, 1)
  -- Separate warm-gold interruptible cast glow outside healthBar (driven via Texture SetAlphaFromBoolean).
  local kick = makeHollowBorder(uf, hb, 3, 2)
  if kick then
    local kr, kg, kb, ka = T.R("plateKickGlow")
    kick:SetBorderColor(kr, kg, kb, ka)
    kick:SetEdgesAlpha(0)
  end
  chrome._kickGlow = kick

  if type(CreateFrame) == "function" then
    local okB, badgeHost = pcall(CreateFrame, "Frame", nil, uf)
    if okB and type(badgeHost) == "table" then
      syncAboveBar(badgeHost, hb, 2)
      if type(badgeHost.CreateFontString) == "function" then
        local okM, manaTag = pcall(badgeHost.CreateFontString, badgeHost, nil, "OVERLAY")
        if okM and type(manaTag) == "table" then
          if type(manaTag.SetText) == "function" then pcall(manaTag.SetText, manaTag, "MANA") end
          local mr, mg, mb, ma = T.R("plateCasterEdge")
          if type(manaTag.SetTextColor) == "function" then pcall(manaTag.SetTextColor, manaTag, mr, mg, mb, ma) end
          if type(manaTag.SetPoint) == "function" then
            pcall(manaTag.SetPoint, manaTag, "BOTTOMRIGHT", hb, "TOPRIGHT", 0, 2)
          end
          if type(manaTag.Hide) == "function" then pcall(manaTag.Hide, manaTag) end
          chrome._manaTag = manaTag
        end
        local okA, aggroTag = pcall(badgeHost.CreateFontString, badgeHost, nil, "OVERLAY")
        if okA and type(aggroTag) == "table" then
          if type(aggroTag.SetText) == "function" then pcall(aggroTag.SetText, aggroTag, "!") end
          local ar, ag, ab, aa = T.R("plateAggro")
          if type(aggroTag.SetTextColor) == "function" then pcall(aggroTag.SetTextColor, aggroTag, ar, ag, ab, aa) end
          if type(aggroTag.SetPoint) == "function" then
            pcall(aggroTag.SetPoint, aggroTag, "RIGHT", hb, "LEFT", -4, 0)
          end
          if type(aggroTag.Hide) == "function" then pcall(aggroTag.Hide, aggroTag) end
          chrome._aggroTag = aggroTag
        end
      end
    end
  end

  uf._calmChrome = chrome
  return chrome
end

local function updateCastHighlight(uf, unit)
  local chrome = uf._calmChrome
  if not chrome or not chrome._kickGlow then return end
  local kick = chrome._kickGlow
  local notInt = nil
  local casting = false

  local okC, cName, _, _, _, _, _, _, cNotInt = safeCall("UnitCastingInfo", unit)
  if okC and (isSecret(cName) or cName ~= nil) then
    casting = true
    notInt = cNotInt
  else
    local okCh, chName, _, _, _, _, _, chNotInt = safeCall("UnitChannelInfo", unit)
    if okCh and (isSecret(chName) or chName ~= nil) then
      casting = true
      notInt = chNotInt
    end
  end

  if not casting then
    kick:SetEdgesAlpha(0)
    return
  end

  -- Secret-safe sink on Texture regions: notInterruptible true -> alpha 0, false (interruptible!) -> alpha 1.
  if notInt ~= nil then
    kick:SetEdgesAlphaFromBoolean(notInt, 0, 1)
  else
    kick:SetEdgesAlpha(1)
  end

  -- Only tint castbar amber if notInterruptible is not known-true (avoids tinting uninterruptible casts).
  local knownUninterruptible = (not isSecret(notInt)) and (notInt == true)
  local cb = getCastBar(uf)
  if cb and not knownUninterruptible and type(cb.SetStatusBarColor) == "function" then
    local r, g, b = T.R("plateCastBar")
    pcall(cb.SetStatusBarColor, cb, r, g, b)
  end
end

local function applyFontsIfEnabled(uf)
  local F = C.Fonts
  if type(F) ~= "table" or not C.IsSubEnabled("fonts") then return end
  if type(uf.name) == "table" then
    F.ApplyFontString(uf.name, "plates", 12)
  end
  local hb = getHealthBar(uf)
  if hb then
    for _, key in ipairs({ "TextString", "LeftText", "RightText", "Text" }) do
      if type(hb[key]) == "table" then
        F.ApplyFontString(hb[key], "plates", 10)
      end
    end
  end
  local chrome = uf._calmChrome
  if chrome then
    if chrome._manaTag then F.ApplyFontString(chrome._manaTag, "plates", 9) end
    if chrome._aggroTag then F.ApplyFontString(chrome._aggroTag, "plates", 13) end
  end
end

local function applyAuraScaleNow(af)
  if type(af) ~= "table" or af._calmScaled then return end
  af.auraItemScale = 1.25
  if type(af.UpdateAuraScale) == "function" then
    local ok = pcall(af.UpdateAuraScale, af)
    if ok then af._calmScaled = true end
  else
    af._calmScaled = true
  end
end

local function scalePlateAuras(uf)
  local af = uf.AurasFrame
  if type(af) ~= "table" or af._calmScaled then return end
  if inCombat() then
    NP._pendingAuraFrames[af] = true
    return
  end
  applyAuraScaleNow(af)
end

function NP.OnCombatEnd()
  if inCombat() then return false end
  for af in pairs(NP._pendingAuraFrames) do
    applyAuraScaleNow(af)
    NP._pendingAuraFrames[af] = nil
  end
  return true
end

function NP.ApplyUnitFrame(uf, unitOverride)
  if not C.IsSubEnabled("nameplates") then return false end
  if type(uf) ~= "table" then return false end
  local unit = unitOverride or uf.displayedUnit or uf.unit
  if type(unit) ~= "string" or isSecret(unit) or not unit:match("^nameplate") then
    return false
  end

  local state = NP.ClassifyUnit(unit)
  if not state.isEnemy then
    hideChrome(uf)
    return false
  end

  local hb = getHealthBar(uf)
  if not hb then return false end

  local chrome = ensureChrome(uf, hb)

  -- Pick live StatusBar fill colour & outer border colour by priority:
  -- Aggro Alert > Mana Caster > Normal Melee (Elite upgrades border to antique gold when calm).
  local barToken, borderToken = "plateNormal", "goldDim"
  if state.isAggroAlert then
    barToken = "plateAggro"
    borderToken = "plateAggro"
  elseif state.isCaster then
    barToken = "plateCaster"
    borderToken = state.isElite and "plateEliteEdge" or "plateCasterEdge"
  elseif state.isElite then
    borderToken = "plateEliteEdge"
  end

  -- Paint the LIVE StatusBar fill directly (never touches Blizzard's internal r/g/b cache).
  if type(hb.SetStatusBarColor) == "function" then
    local r, g, b = T.R(barToken)
    pcall(hb.SetStatusBarColor, hb, r, g, b)
  end

  if chrome._border then
    local br, bg, bb, ba = T.R(borderToken)
    if borderToken == "goldDim" then br, bg, bb, ba = T.Craft("goldDim", 1) end
    chrome._border:SetBorderColor(br, bg, bb, ba)
    if type(chrome._border.Show) == "function" then pcall(chrome._border.Show, chrome._border) end
  end

  if chrome._manaTag then
    if state.isCaster then
      if type(chrome._manaTag.Show) == "function" then pcall(chrome._manaTag.Show, chrome._manaTag) end
    else
      if type(chrome._manaTag.Hide) == "function" then pcall(chrome._manaTag.Hide, chrome._manaTag) end
    end
  end

  if chrome._aggroTag then
    if state.isAggroAlert then
      if type(chrome._aggroTag.Show) == "function" then pcall(chrome._aggroTag.Show, chrome._aggroTag) end
    else
      if type(chrome._aggroTag.Hide) == "function" then pcall(chrome._aggroTag.Hide, chrome._aggroTag) end
    end
  end

  updateCastHighlight(uf, unit)
  scalePlateAuras(uf)
  applyFontsIfEnabled(uf)
  return true
end

function NP.ApplyPlate(plate, unitOverride)
  if type(plate) ~= "table" then return false end
  local uf = plate.UnitFrame
  if type(uf) ~= "table" then return false end
  return NP.ApplyUnitFrame(uf, unitOverride or plate.namePlateUnitToken or plate.unitToken)
end

function NP.ApplyAll()
  if not C.IsSubEnabled("nameplates") then return false end
  local cnp = rawget(_G, "C_NamePlate")
  if type(cnp) == "table" and type(cnp.GetNamePlates) == "function" then
    local ok, plates = pcall(cnp.GetNamePlates)
    if ok and type(plates) == "table" then
      for _, plate in ipairs(plates) do
        NP.ApplyPlate(plate)
      end
    end
  end
  return true
end

local function ensureHooks()
  if NP._hooked then return end
  NP._hooked = true

  -- Re-apply our live StatusBar tint right after Blizzard paints its own health color.
  local hsf = rawget(_G, "hooksecurefunc")
  if type(hsf) == "function" and type(rawget(_G, "CompactUnitFrame_UpdateHealthColor")) == "function" then
    pcall(hsf, "CompactUnitFrame_UpdateHealthColor", function(frame)
      if C.IsSubEnabled("nameplates") then
        NP.ApplyUnitFrame(frame)
      end
    end)
  end

  if type(CreateFrame) == "function" then
    local ok, ef = pcall(CreateFrame, "Frame")
    if ok and type(ef) == "table" then
      NP._eventFrame = ef
      local events = {
        "NAME_PLATE_UNIT_ADDED",
        "NAME_PLATE_UNIT_REMOVED",
        "PLAYER_REGEN_ENABLED",
        "UNIT_THREAT_LIST_UPDATE",
        "UNIT_THREAT_SITUATION_UPDATE",
        "UNIT_POWER_UPDATE",
        "UNIT_SPELLCAST_START",
        "UNIT_SPELLCAST_STOP",
        "UNIT_SPELLCAST_INTERRUPTED",
        "UNIT_SPELLCAST_FAILED",
        "UNIT_SPELLCAST_CHANNEL_START",
        "UNIT_SPELLCAST_CHANNEL_STOP",
        "UNIT_SPELLCAST_INTERRUPTIBLE",
        "UNIT_SPELLCAST_NOT_INTERRUPTIBLE",
        "GROUP_ROSTER_UPDATE",
        "UNIT_PET",
      }
      if type(ef.RegisterEvent) == "function" then
        for _, ev in ipairs(events) do
          pcall(ef.RegisterEvent, ef, ev)
        end
      end
      if type(ef.SetScript) == "function" then
        pcall(ef.SetScript, ef, "OnEvent", function(_, event, unit)
          if event == "PLAYER_REGEN_ENABLED" then
            NP.OnCombatEnd()
            return
          end
          if not C.IsSubEnabled("nameplates") then return end
          if event == "GROUP_ROSTER_UPDATE" or event == "UNIT_PET" then
            NP.ApplyAll()
          elseif type(unit) == "string" and not isSecret(unit) and unit:match("^nameplate") then
            local cnp = rawget(_G, "C_NamePlate")
            if type(cnp) == "table" and type(cnp.GetNamePlateForUnit) == "function" then
              local okP, plate = pcall(cnp.GetNamePlateForUnit, unit)
              if okP and type(plate) == "table" then
                if event == "NAME_PLATE_UNIT_REMOVED" then
                  hideChrome(plate.UnitFrame)
                else
                  NP.ApplyPlate(plate, unit)
                end
              end
            end
          end
        end)
      end
    end
  end

  if type(C.Fonts) == "table" and type(C.Fonts.RegisterRefreshCallback) == "function" then
    C.Fonts.RegisterRefreshCallback(function()
      if C.IsSubEnabled("nameplates") then
        NP.ApplyAll()
      end
    end)
  end
end

C.RegisterSub("nameplates", {
  needsReloadOnDisable = true,
  Enable = function()
    ensureHooks()
    NP.ApplyAll()
  end,
  Apply = NP.ApplyAll,
  Disable = function() end,
})
