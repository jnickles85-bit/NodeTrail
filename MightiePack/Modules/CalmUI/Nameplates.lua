-- MightiePack Calm UI — Calm Craft / Loud Alerts enemy nameplates (Interface 16001).
--
-- Zero-taint 16001 invariants:
--   * NEVER hooks global CompactUnitFrame_UpdateHealthColor (prevents secret-key taint
--     inside Blizzard_UnitFrame/Shared/CompactUnitFrame.lua).
--   * NEVER writes custom fields onto Blizzard's CompactUnitFrame (uf), healthBar, or
--     AurasFrame tables — all addon chrome references live in a private weak-keyed table.
--   * Enemy nameplates ONLY — recycled plates clear/hide all chrome when reused for
--     friendly town players or NPCs.
--   * Health bar ALWAYS drains live: tints Blizzard's native StatusBar fill directly via
--     healthBar:SetStatusBarColor(r, g, b) from our own private event frame (never placing
--     an opaque overlay texture over healthBar).
--   * All borders, aggro marker, interruptible cast glow (SetAlphaFromBoolean on Texture
--     regions), and MANA / ! badges sit OUTSIDE healthBar at hb level + 1.

local _, pkg = ...
local C = pkg.CalmUI
local T = pkg.Theme
if type(C) ~= "table" or type(T) ~= "table" then return end

local NP = {}
C.Nameplates = NP

local CHROME = setmetatable({}, { __mode = "k" })
local CHROME_BY_HB = setmetatable({}, { __mode = "k" })
local HOOKED_HB = setmetatable({}, { __mode = "k" })
local PAINTING_HB = false

NP._hooked = false
NP._eventFrame = nil
NP._deferredUnits = {}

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

function NP.GetChrome(uf)
  if type(uf) ~= "table" then return nil end
  return CHROME[uf]
end

function NP.ClassifyUnit(unit, cachedCaster)
  local state = {
    isEnemy = false,
    isNeutral = false,
    isCaster = false,
    casterKnown = false,
    isElite = false,
    isAggroAlert = false,
  }
  if not isEnemyUnit(unit) then
    return state
  end
  state.isEnemy = true

  local mobInCombat = false
  local okUac, uacVal = safeCall("UnitAffectingCombat", unit)
  if okUac and not isSecret(uacVal) and uacVal then
    mobInCombat = true
  end

  -- 0. Neutral reaction stays calm honey-ochre while unpulled; once engaged in
  -- combat it joins the active hostile/caster/aggro palette.
  -- Note: UnitReaction(unit, "player") measures the mob's reaction toward us (4 = neutral).
  -- Also check UnitIsEnemy("player", unit) == false as a fallback for neutral dungeon mobs.
  if not mobInCombat then
    local isNeutralReaction = false
    local okR, reaction = safeCall("UnitReaction", unit, "player")
    if okR and not isSecret(reaction) and type(reaction) == "number" and reaction == 4 then
      isNeutralReaction = true
    end
    if not isNeutralReaction then
      local okE, isHostile = safeCall("UnitIsEnemy", "player", unit)
      if okE and not isSecret(isHostile) and isHostile == false then
        isNeutralReaction = true
      end
    end
    if isNeutralReaction then
      state.isNeutral = true
    end
  end

  -- 1. Mana / Caster cue (non-secret UnitPowerType == 0, verified against UnitPowerMax when
  -- it IS readable).
  --
  -- LIVE EVIDENCE (Jeremy, Dec 26 2026, dungeon, out of combat, casters targeted):
  --   UnitPowerType("nameplateN") = 0 (a clean number, not secret);
  --   UnitPowerMax("nameplateN") = 1750 but issecretvalue() = true.
  -- Inside an instance UnitPowerMax is secret for a nameplate unit even OUT of
  -- combat, so the old rule — "confirm the caster with a non-secret UnitPowerMax
  -- > 0" — could never pass: isCaster stayed false, casterKnown never set, and
  -- every dungeon nameplate fell through to plateNormal terracotta (casters never
  -- showed blue + MANA, in or out of combat). That supersedes V31-03's in-combat
  -- reading of the same secret, and N-02's cache cannot rescue it either — in an
  -- instance there is never a non-secret pMax read to cache.
  -- The power type IS the caster signal and it is clean the whole time: when pMax
  -- is secret or unreadable, classify on the power type (caster). A readable pMax
  -- still decides (pMax > 0), so the zero-pool guard stays wherever the client
  -- lets us read it; a plate whose non-secret read was already cached keeps that
  -- answer (so a zero-pool mob read non-secretly before an instance keeps its
  -- non-caster answer there — a zero-pool mob FIRST seen inside the instance
  -- still paints caster, the card's trade); the pType-secret path below is
  -- unchanged.
  local okP, pType = safeCall("UnitPowerType", unit)
  if okP and not isSecret(pType) then
    if pType == 0 then
      local okM, pMax = safeCall("UnitPowerMax", unit, 0)
      if okM and not isSecret(pMax) and type(pMax) == "number" then
        state.isCaster = (pMax > 0)
        state.casterKnown = true
      elseif cachedCaster ~= nil then
        state.isCaster = (cachedCaster == true)
      else
        -- pMax secret or unreadable, nothing cached: the power type decides.
        state.isCaster = true
        state.casterKnown = true
      end
    else
      state.isCaster = false
      state.casterKnown = true
    end
  elseif okP and isSecret(pType) and cachedCaster ~= nil then
    state.isCaster = (cachedCaster == true)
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
  local chrome = CHROME[uf]
  if type(chrome) == "table" then
    chrome._barColor = nil
    chrome._isCaster = nil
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

local function ensureBarColorHook(hb)
  if type(hb) ~= "table" or HOOKED_HB[hb] then return end
  local hsf = rawget(_G, "hooksecurefunc")
  if type(hsf) == "function" and type(hb.SetStatusBarColor) == "function" then
    HOOKED_HB[hb] = true
    pcall(hsf, hb, "SetStatusBarColor", function(self)
      if PAINTING_HB or not C.IsSubEnabled("nameplates") then return end
      local chrome = CHROME_BY_HB[self]
      local col = chrome and chrome._barColor
      if type(col) == "table" then
        PAINTING_HB = true
        pcall(self.SetStatusBarColor, self, col[1], col[2], col[3])
        PAINTING_HB = false
      end
    end)
  end
end

local function ensureChrome(plate, uf, hb)
  if CHROME[uf] then return CHROME[uf] end
  local host = (type(plate) == "table" and type(plate.GetObjectType) == "function" and plate) or uf
  local chrome = {}
  -- Hollow outer border around healthBar (NEVER covers the moving fill interior).
  chrome._border = makeHollowBorder(host, hb, 1, 1)
  -- Separate warm-gold interruptible cast glow outside healthBar (driven via Texture SetAlphaFromBoolean).
  local kick = makeHollowBorder(host, hb, 3, 2)
  if kick then
    local kr, kg, kb, ka = T.R("plateKickGlow")
    kick:SetBorderColor(kr, kg, kb, ka)
    kick:SetEdgesAlpha(0)
  end
  chrome._kickGlow = kick

  if type(CreateFrame) == "function" then
    local okB, badgeHost = pcall(CreateFrame, "Frame", nil, host)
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

  CHROME[uf] = chrome
  CHROME_BY_HB[hb] = chrome
  ensureBarColorHook(hb)
  return chrome
end

local function updateCastHighlight(uf, unit)
  local chrome = CHROME[uf]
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
  local chrome = CHROME[uf]
  if chrome then
    if chrome._manaTag then F.ApplyFontString(chrome._manaTag, "plates", 9) end
    if chrome._aggroTag then F.ApplyFontString(chrome._aggroTag, "plates", 13) end
  end
end

function NP.ApplyUnitFrame(uf, unitOverride, plate, applyFonts)
  if not C.IsSubEnabled("nameplates") then return false end
  if type(uf) ~= "table" then return false end
  local unit = unitOverride or uf.displayedUnit or uf.unit
  if type(unit) ~= "string" or isSecret(unit) or not unit:match("^nameplate") then
    return false
  end

  local prevChrome = CHROME[uf]
  -- `or nil` used to erase a cached FALSE (a plate the client already read as a
  -- zero-pool non-caster), so the instance-time secret pMax could not tell
  -- "known non-caster" from "never read". Keep the cached boolean as it is.
  local cachedCaster = nil
  if type(prevChrome) == "table" then cachedCaster = prevChrome._isCaster end
  local state = NP.ClassifyUnit(unit, cachedCaster)
  if not state.isEnemy then
    hideChrome(uf)
    return false
  end

  local hb = getHealthBar(uf)
  if not hb then return false end

  local isNewChrome = (CHROME[uf] == nil)
  local chrome = ensureChrome(plate, uf, hb)
  if state.casterKnown then
    chrome._isCaster = state.isCaster
  end

  -- Pick live StatusBar fill colour & outer border colour by priority:
  -- Aggro Alert > Unpulled Neutral > Mana Caster > Normal Melee (Elite upgrades border to antique gold when calm).
  local barToken, borderToken = "plateNormal", "goldDim"
  if state.isAggroAlert then
    barToken = "plateAggro"
    borderToken = "plateAggro"
  elseif state.isNeutral then
    barToken = "plateNeutral"
    borderToken = state.isElite and "plateEliteEdge" or "goldDim"
  elseif state.isCaster then
    barToken = "plateCaster"
    borderToken = state.isElite and "plateEliteEdge" or "plateCasterEdge"
  elseif state.isElite then
    borderToken = "plateEliteEdge"
  end

  -- Paint the LIVE StatusBar fill directly and cache desired RGB in private CHROME
  -- so Blizzard's same-tick SetStatusBarColor repaints never strobe back to stock red.
  local r, g, b = T.R(barToken)
  CHROME_BY_HB[hb] = chrome
  ensureBarColorHook(hb)
  chrome._barColor = { r, g, b }
  if type(hb.SetStatusBarColor) == "function" then
    PAINTING_HB = true
    pcall(hb.SetStatusBarColor, hb, r, g, b)
    PAINTING_HB = false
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
  if isNewChrome or applyFonts then
    applyFontsIfEnabled(uf)
  end
  return true
end

function NP.ApplyPlate(plate, unitOverride, applyFonts)
  if type(plate) ~= "table" then return false end
  local uf = plate.UnitFrame
  if type(uf) ~= "table" then return false end
  return NP.ApplyUnitFrame(uf, unitOverride or plate.namePlateUnitToken or plate.unitToken, plate, applyFonts)
end

function NP.ApplyAll(applyFonts)
  if not C.IsSubEnabled("nameplates") then return false end
  local cnp = rawget(_G, "C_NamePlate")
  if type(cnp) == "table" and type(cnp.GetNamePlates) == "function" then
    local ok, plates = pcall(cnp.GetNamePlates)
    if ok and type(plates) == "table" then
      for _, plate in ipairs(plates) do
        NP.ApplyPlate(plate, nil, applyFonts)
      end
    end
  end
  return true
end

local function refreshUnitNextFrame(unit, applyFonts)
  local cnp = rawget(_G, "C_NamePlate")
  if type(cnp) ~= "table" or type(cnp.GetNamePlateForUnit) ~= "function" then return end
  local okP, plate = pcall(cnp.GetNamePlateForUnit, unit)
  if okP and type(plate) == "table" then
    NP.ApplyPlate(plate, unit, applyFonts)
  end
  -- Also repaint after Blizzard's same-tick untainted CompactUnitFrame_UpdateHealthColor finishes.
  local ct = rawget(_G, "C_Timer")
  if type(ct) == "table" and type(ct.After) == "function" and not NP._deferredUnits[unit] then
    NP._deferredUnits[unit] = true
    local ok = pcall(ct.After, 0, function()
      NP._deferredUnits[unit] = nil
      if not C.IsSubEnabled("nameplates") then return end
      local ok2, plate2 = pcall(cnp.GetNamePlateForUnit, unit)
      if ok2 and type(plate2) == "table" then
        NP.ApplyPlate(plate2, unit)
      end
    end)
    -- If C_Timer.After itself threw, the callback never runs — clear the flag
    -- here so this recycled nameplate token cannot latch for the session (N-04).
    if not ok then NP._deferredUnits[unit] = nil end
  end
end

local function ensureHooks()
  if NP._hooked then return end
  NP._hooked = true

  -- Pure event-driven updates on our own private frame: NEVER hooks global CompactUnitFrame_UpdateHealthColor.
  if type(CreateFrame) == "function" then
    local ok, ef = pcall(CreateFrame, "Frame")
    if ok and type(ef) == "table" then
      NP._eventFrame = ef
      -- N-05: ClassifyUnit never reads current health or current power, so
      -- UNIT_HEALTH and UNIT_POWER_UPDATE are omitted to avoid AoE tick storms;
      -- UNIT_DISPLAYPOWER covers power-type shifts.
      local events = {
        "NAME_PLATE_UNIT_ADDED",
        "NAME_PLATE_UNIT_REMOVED",
        "UNIT_FACTION",
        "UNIT_FLAGS",
        "UNIT_THREAT_LIST_UPDATE",
        "UNIT_THREAT_SITUATION_UPDATE",
        "UNIT_DISPLAYPOWER",
        "UNIT_SPELLCAST_START",
        "UNIT_SPELLCAST_STOP",
        "UNIT_SPELLCAST_INTERRUPTED",
        "UNIT_SPELLCAST_FAILED",
        "UNIT_SPELLCAST_CHANNEL_START",
        "UNIT_SPELLCAST_CHANNEL_STOP",
        "UNIT_SPELLCAST_INTERRUPTIBLE",
        "UNIT_SPELLCAST_NOT_INTERRUPTIBLE",
        "PLAYER_TARGET_CHANGED",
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
          if not C.IsSubEnabled("nameplates") then return end
          if event == "GROUP_ROSTER_UPDATE" or event == "UNIT_PET" or event == "PLAYER_TARGET_CHANGED" then
            NP.ApplyAll()
          elseif type(unit) == "string" and not isSecret(unit) and unit:match("^nameplate") then
            if event == "NAME_PLATE_UNIT_REMOVED" then
              local cnp = rawget(_G, "C_NamePlate")
              if type(cnp) == "table" and type(cnp.GetNamePlateForUnit) == "function" then
                local okP, plate = pcall(cnp.GetNamePlateForUnit, unit)
                if okP and type(plate) == "table" then
                  hideChrome(plate.UnitFrame)
                end
              end
            elseif event == "NAME_PLATE_UNIT_ADDED" then
              local cnp = rawget(_G, "C_NamePlate")
              if type(cnp) == "table" and type(cnp.GetNamePlateForUnit) == "function" then
                local okP, plate = pcall(cnp.GetNamePlateForUnit, unit)
                if okP and type(plate) == "table" and type(plate.UnitFrame) == "table" then
                  local ch = CHROME[plate.UnitFrame]
                  if type(ch) == "table" then ch._isCaster = nil end
                end
              end
              refreshUnitNextFrame(unit, true)
            else
              refreshUnitNextFrame(unit)
            end
          end
        end)
      end
    end
  end

  if type(C.Fonts) == "table" and type(C.Fonts.RegisterRefreshCallback) == "function" then
    C.Fonts.RegisterRefreshCallback(function()
      if C.IsSubEnabled("nameplates") then
        NP.ApplyAll(true)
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
