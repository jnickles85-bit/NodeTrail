-- Calm UI Task 9: Calm Craft / Loud Alerts enemy nameplates (Interface 16001).
-- Pins: live-draining SetStatusBarColor (never a frozen static overlay over healthBar),
-- mana-caster cue, elite trim, solo/pet-guarded role-aware aggro, SetAlphaFromBoolean
-- interruptible glow, secret-value fail-closed safety, and Fonts=OFF zero-SetFont rule.

local function loadChunk(path, ...)
  local chunk, err = loadfile(path)
  assert(chunk, "loadfile(" .. path .. "): " .. tostring(err))
  return chunk(...)
end

_G.MightiePackDB = nil
_G.SlashCmdList = {}
_G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }

local function makeSecret(kind)
  return setmetatable({ _secretKind = kind }, {
    __tostring = function() error("FORBIDDEN tostring on secret value!") end,
    __eq = function() error("FORBIDDEN eq on secret value!") end,
    __lt = function() error("FORBIDDEN lt on secret value!") end,
  })
end
_G.issecretvalue = function(v)
  return type(v) == "table" and rawget(v, "_secretKind") ~= nil
end

local setFontCalls = 0
local function makeFS()
  local fs = { _text = "" }
  function fs:SetText(t) self._text = t end
  function fs:GetText() return self._text end
  function fs:SetTextColor(r, g, b, a) self._r, self._g, self._b, self._a = r, g, b, a end
  function fs:SetPoint(...) end
  function fs:Show() self._shown = true end
  function fs:Hide() self._shown = false end
  function fs:GetFont() return "Fonts\\FRIZQT__.TTF", 12, "" end
  function fs:SetFont(p, s, f) self._path, self._size, self._flags = p, s, f; setFontCalls = setFontCalls + 1 end
  return fs
end

local function makeFrame(parent)
  local f = { _parent = parent, _textures = {}, _alpha = 1, _shown = true, _alphaBoolCalls = {}, _registeredEvents = {} }
  function f:SetFrameLevel(l) self._level = l end
  function f:GetFrameLevel() return self._level or 10 end
  function f:SetAllPoints(target) self._allPoints = target end
  function f:SetPoint(...) end
  function f:ClearAllPoints() end
  function f:SetSize(w, h) self._w, self._h = w, h end
  function f:SetHeight(h) self._h = h end
  function f:SetWidth(w) self._w = w end
  function f:Show() self._shown = true end
  function f:Hide() self._shown = false end
  function f:SetAlpha(a) self._alpha = a end
  function f:SetAlphaFromBoolean(b, tVal, fVal)
    self._alphaBoolCalls[#self._alphaBoolCalls + 1] = { b = b, t = tVal, f = fVal }
  end
  function f:RegisterEvent(ev)
    if ev ~= nil then self._registeredEvents[ev] = true end
  end
  function f:SetScript(ev, fn) self._scripts = self._scripts or {}; self._scripts[ev] = fn end
  function f:CreateTexture(_, layer)
    local t = { _layer = layer }
    function t:SetColorTexture(r, g, b, a) t._r, t._g, t._b, t._a = r, g, b, a end
    function t:SetAllPoints(target) t._allPoints = target end
    function t:SetPoint(...) end
    function t:SetHeight(h) t._h = h end
    function t:SetWidth(w) t._w = w end
    function t:Show() t._shown = true end
    function t:Hide() t._shown = false end
    f._textures[#f._textures + 1] = t
    return t
  end
  function f:CreateFontString() return makeFS() end
  return f
end

_G.CreateFrame = function(_, _, parent) return makeFrame(parent) end

local hookedUpdateHealthColor = nil
_G.hooksecurefunc = function(a, b, c)
  if a == "CompactUnitFrame_UpdateHealthColor" then
    hookedUpdateHealthColor = b
  elseif type(a) == "table" and type(b) == "string" and type(c) == "function" then
    local orig = a[b]
    a[b] = function(...)
      local res = orig and orig(...)
      c(...)
      return res
    end
  end
end
_G.CompactUnitFrame_UpdateHealthColor = function() end

local function makeMockPlate(unit)
  local hb = makeFrame(nil)
  hb._colorCalls = 0
  hb._fillOverlays = 0
  local origCreateTex = hb.CreateTexture
  function hb:CreateTexture(...)
    hb._fillOverlays = hb._fillOverlays + 1
    return origCreateTex(self, ...)
  end
  function hb:SetStatusBarColor(r, g, b, a)
    self._barR, self._barG, self._barB, self._barA = r, g, b, a
    self._colorCalls = self._colorCalls + 1
  end
  local cb = makeFrame(nil)
  function cb:SetStatusBarColor(r, g, b, a)
    self._barR, self._barG, self._barB, self._barA = r, g, b, a
  end
  local uf = {
    unit = unit,
    displayedUnit = unit,
    HealthBarsContainer = { healthBar = hb },
    healthBar = hb,
    CastBarsContainer = { castBar = cb },
    AurasFrame = { auraItemScale = 1, UpdateAuraScale = function(self) self._scaled = true end },
    name = makeFS(),
  }
  return { UnitFrame = uf, unitToken = unit }
end

local env = {
  isFriend = false,
  canAttack = true,
  isEnemy = true,
  reaction = 2,
  powerType = 1,
  powerMax = 0,
  classification = "normal",
  threat = nil,
  inCombatUnit = true,
  inGroup = false,
  hasPet = false,
  castName = nil,
  castNotInt = nil,
}

_G.UnitIsFriend = function() return env.isFriend end
_G.UnitCanAttack = function() return env.canAttack end
_G.UnitIsEnemy = function() return env.isEnemy end
_G.UnitReaction = function(u, other)
  -- Pin exact WoW argument order: subject unit FIRST, "player" SECOND.
  if u == "player" then return 2 end
  if other == "player" then return env.reaction end
  return nil
end
_G.UnitPowerType = function() return env.powerType end
_G.UnitPowerMax = function() return env.powerMax end
_G.UnitClassification = function() return env.classification end
_G.UnitThreatSituation = function() return env.threat end
_G.UnitAffectingCombat = function(u)
  if u == "player" then return false end
  return env.inCombatUnit
end
_G.IsInGroup = function() return env.inGroup end
_G.UnitExists = function(u) return u == "pet" and env.hasPet or false end
_G.UnitCastingInfo = function()
  if not env.castName then return nil end
  return env.castName, nil, nil, nil, nil, nil, nil, env.castNotInt
end
_G.UnitChannelInfo = function() return nil end
_G.UnitGroupRolesAssigned = function() return "DAMAGER" end
_G.C_NamePlate = { GetNamePlates = function() return {} end }

local pkg = {}
loadChunk("MightiePack/ErrorHandler.lua", "MightiePack", pkg)
loadChunk("MightiePack/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules.lua", "MightiePack", pkg)
loadChunk("MightiePack/Theme.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Fonts.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Nameplates.lua", "MightiePack", pkg)

local fails = 0
local function check(cond, msg)
  if not cond then
    io.stderr:write("FAIL: " .. msg .. "\n")
    fails = fails + 1
  end
end

local C = pkg.CalmUI
local NP = assert(C.Nameplates, "CalmUI.Nameplates exported")
local T = pkg.Theme

-- Review #4 & 16001 zero-taint: NEVER hook global CompactUnitFrame_UpdateHealthColor!
check(hookedUpdateHealthColor == nil, "no global CompactUnitFrame_UpdateHealthColor hook while OFF")

pkg.SetModuleEnabled("CalmUI", true)
C.EnableAll()
C.SetSubEnabled("fonts", false)
check(hookedUpdateHealthColor == nil, "NEVER hooks global CompactUnitFrame_UpdateHealthColor even when ON (prevents 16001 secret-key taint)")

-- 1. Friendly town unit is skipped untouched!
env.isFriend = true; env.canAttack = false
local friendlyPlate = makeMockPlate("nameplate1")
check(NP.ApplyPlate(friendlyPlate, "nameplate1") == false, "friendly unit skipped")
check(friendlyPlate.UnitFrame.healthBar._colorCalls == 0, "friendly healthBar untouched")

-- 2. Normal enemy melee mob: paints live StatusBar via SetStatusBarColor (plateNormal), ZERO fill overlays!
env.isFriend = false; env.canAttack = true; env.powerType = 1; env.powerMax = 0; env.classification = "normal"; env.threat = 3
local meleePlate = makeMockPlate("nameplate1")
setFontCalls = 0
check(NP.ApplyPlate(meleePlate, "nameplate1") == true, "enemy melee plate applied")
local nr, ng, nb = T.R("plateNormal")
local hb = meleePlate.UnitFrame.healthBar
check(hb._colorCalls >= 1 and math.abs(hb._barR - nr) < 0.005 and math.abs(hb._barG - ng) < 0.005,
  "normal melee paints live StatusBar with plateNormal")
check(hb._fillOverlays == 0, "ZERO static textures created directly on healthBar (bar always drains live!)")
check(hb.r == nil and hb.g == nil and hb.b == nil, "never writes Blizzard internal healthBar.r/g/b cache fields")
check(meleePlate.UnitFrame._calmChrome == nil, "NEVER writes _calmChrome onto Blizzard CompactUnitFrame table (uses weak table)")
check(meleePlate.UnitFrame.AurasFrame._calmScaled == nil and meleePlate.UnitFrame.AurasFrame.auraItemScale == 1,
  "NEVER mutates Blizzard AurasFrame fields")
check(setFontCalls == 0, "Fonts=OFF makes ZERO SetFont calls on nameplates")

-- 3. Mana-using caster mob (powerType=0 and powerMax>0): paints plateCaster + shows MANA tag!
env.powerType = 0; env.powerMax = 2400
local casterPlate = makeMockPlate("nameplate2")
NP.ApplyPlate(casterPlate, "nameplate2")
local cr, cg, cb2 = T.R("plateCaster")
check(math.abs(casterPlate.UnitFrame.healthBar._barR - cr) < 0.005
  and math.abs(casterPlate.UnitFrame.healthBar._barB - cb2) < 0.005,
  "mana caster paints live StatusBar with plateCaster")
local casterChrome = NP.GetChrome(casterPlate.UnitFrame)
check(casterChrome and casterChrome._manaTag._shown == true, "mana caster shows MANA badge outside bar")

-- Anti-flicker: if Blizzard repaints the caster's healthBar stock red (1, 0, 0) on the same tick,
-- the post-hook immediately restores plateCaster blue with zero red strobe!
casterPlate.UnitFrame.healthBar:SetStatusBarColor(1, 0, 0)
check(math.abs(casterPlate.UnitFrame.healthBar._barR - cr) < 0.005
  and math.abs(casterPlate.UnitFrame.healthBar._barB - cb2) < 0.005,
  "Blizzard stock-red repaint immediately snaps back to plateCaster blue (zero red/blue flicker)")

-- Review #1: Recycled enemy plate reused for a friendly town unit MUST hide enemy chrome & badges
-- and clear cached _barColor so Blizzard's friendly green sticks untouched!
env.isFriend = true; env.canAttack = false
NP.ApplyPlate(casterPlate, "nameplate2")
check(casterChrome._manaTag._shown == false, "recycled friendly plate hides MANA badge")
check(casterChrome._border._shown == false, "recycled friendly plate hides enemy border")
casterPlate.UnitFrame.healthBar:SetStatusBarColor(0, 1, 0)
check(casterPlate.UnitFrame.healthBar._barG == 1 and casterPlate.UnitFrame.healthBar._barR == 0,
  "recycled friendly plate allows Blizzard friendly green untouched")
env.isFriend = false; env.canAttack = true

-- (b) powerType=0 with a READABLE powerMax=0 (e.g. a zero-pool mob) is not a
-- caster — the zero-pool guard holds wherever the client lets us read it.
env.powerType = 0; env.powerMax = 0
local stateFakeMana = NP.ClassifyUnit("nameplate2")
check(stateFakeMana.isCaster == false, "powerType=0 with powerMax=0 is NOT misclassified as caster")
check(stateFakeMana.casterKnown == true, "powerType=0 with powerMax=0 is a KNOWN non-caster")

-- (a) THE LIVE DUNGEON CASE (Jeremy, Dec 26 2026): powerType=0 (clean number,
-- not secret) with a SECRET powerMax — in an instance UnitPowerMax is secret
-- for a nameplate unit even out of combat, so the old "confirm with a
-- non-secret UnitPowerMax > 0" rule could never pass and every dungeon plate
-- fell to plateNormal. The power type decides: caster, known.
env.powerType = 0; env.powerMax = makeSecret("number")
local stateSecretMana = NP.ClassifyUnit("nameplate2")
check(stateSecretMana.isCaster == true,
  "powerType=0 with SECRET powerMax classifies as caster on the power type alone")
check(stateSecretMana.casterKnown == true,
  "powerType=0 with SECRET powerMax sets casterKnown (so the MANA tag shows and the cache records it)")
check(stateSecretMana.isEnemy == true and stateSecretMana.isNeutral == false
  and stateSecretMana.isAggroAlert == false,
  "the live-evidence classifier state: isEnemy true, neutral false, aggro alert false")
env.powerMax = 0

-- (c) powerType non-zero (rage/focus/energy...) is a KNOWN non-caster.
env.powerType = 1; env.powerMax = 0
local stateRage = NP.ClassifyUnit("nameplate2")
check(stateRage.isCaster == false and stateRage.casterKnown == true,
  "powerType non-zero -> not a caster, known")
check(NP.ClassifyUnit("nameplate2", true).isCaster == false,
  "powerType non-zero is not a caster even with a true cached caster")
env.powerType = 0

-- 4. Review Focus #4: Solo non-Tank vs. Solo with Pet vs. Group DPS vs. Group Tank aggro!
env.powerType = 1; env.powerMax = 0; env.threat = 3; env.inGroup = false; env.hasPet = false
check(NP.ClassifyUnit("nameplate1").isAggroAlert == false, "solo non-Tank without pet: NO aggro alert")
env.hasPet = true
check(NP.ClassifyUnit("nameplate1").isAggroAlert == true, "solo non-Tank WITH pet: aggro alert ON when threat=3")
env.hasPet = false; env.inGroup = true
check(NP.ClassifyUnit("nameplate1").isAggroAlert == true, "group DPS: aggro alert ON when threat>=2")
_G.UnitGroupRolesAssigned = function() return "TANK" end
check(NP.ClassifyUnit("nameplate1").isAggroAlert == false, "group Tank: calm when tanking (threat=3)")
env.threat = 0; env.inCombatUnit = true
check(NP.ClassifyUnit("nameplate1").isAggroAlert == true, "group Tank: aggro alert ON when not tanking engaged mob")

-- 5. Review #6: isEnemyUnit fails CLOSED when UnitIsFriend & UnitCanAttack return secrets!
env.isFriend = makeSecret("boolean")
env.canAttack = makeSecret("boolean")
check(NP.ClassifyUnit("nameplate1").isEnemy == false, "isEnemyUnit fails CLOSED on secret friend/attack values")
env.isFriend = false; env.canAttack = true

-- 6. Review Focus #5 & Review #7: Secret values fail closed; notInterruptible calls SetAlphaFromBoolean on Texture regions!
_G.UnitGroupRolesAssigned = function() return "DAMAGER" end
env.threat = makeSecret("number")
env.powerType = makeSecret("number")
env.classification = makeSecret("string")
env.castName = "Heal"
env.castNotInt = makeSecret("boolean")
local secretPlate = makeMockPlate("nameplate3")
-- Add SetAlphaFromBoolean to edge textures (matching real WoW Region/Texture API).
local origCreateFrame = _G.CreateFrame
local secretTexCalls = 0
_G.CreateFrame = function(_, _, parent)
  local fr = origCreateFrame(_, _, parent)
  local origCT = fr.CreateTexture
  function fr:CreateTexture(...)
    local t = origCT(self, ...)
    function t:SetAlphaFromBoolean(b, tv, fv)
      if b == env.castNotInt and tv == 0 and fv == 1 then secretTexCalls = secretTexCalls + 1 end
    end
    return t
  end
  return fr
end
local okSecret = pcall(NP.ApplyPlate, secretPlate, "nameplate3")
_G.CreateFrame = origCreateFrame
check(okSecret == true, "ApplyPlate succeeds with ZERO errors when threat/power/class/notInt are secrets")
check(secretTexCalls >= 4, "secret notInterruptible passed directly to SetAlphaFromBoolean on all 4 edge Textures (got " .. secretTexCalls .. ")")

-- 7. Party/raid frames are ignored cleanly if passed to ApplyUnitFrame.
local partyUF = makeMockPlate("party1").UnitFrame
check(NP.ApplyUnitFrame(partyUF) == false, "ApplyUnitFrame ignores party1 unit frame")
check(partyUF.healthBar._colorCalls == 0, "party1 healthBar untouched")

-- 8. Neutral (reaction == 4 or UnitIsEnemy == false) mob paints calm honey-ochre while unpulled,
-- then switches to active hostile/caster palette once pulled into combat!
env.isFriend = false; env.canAttack = true; env.isEnemy = false; env.reaction = 4
env.powerType = 1; env.powerMax = 0; env.classification = "normal"
env.threat = nil; env.inGroup = false; env.hasPet = false
env.inCombatUnit = false
local neutralPlate = makeMockPlate("nameplate4")
NP.ApplyPlate(neutralPlate, "nameplate4")
local neur, neug, neub = T.R("plateNeutral")
check(math.abs(neutralPlate.UnitFrame.healthBar._barR - neur) < 0.005
  and math.abs(neutralPlate.UnitFrame.healthBar._barG - neug) < 0.005
  and math.abs(neutralPlate.UnitFrame.healthBar._barB - neub) < 0.005,
  "unpulled neutral mob (UnitReaction(unit,'player') == 4) paints calm honey-ochre plateNeutral")

-- Even if UnitReaction returns nil/secret inside an instance, UnitIsEnemy == false still catches neutral!
env.reaction = makeSecret("number")
env.isEnemy = false
local neutralFallback = makeMockPlate("nameplate5")
NP.ApplyPlate(neutralFallback, "nameplate5")
check(math.abs(neutralFallback.UnitFrame.healthBar._barR - neur) < 0.005
  and math.abs(neutralFallback.UnitFrame.healthBar._barG - neug) < 0.005,
  "UnitIsEnemy('player', unit) == false fallback catches neutral mob when UnitReaction is secret")
env.reaction = 4

env.inCombatUnit = true
NP.ApplyPlate(neutralPlate, "nameplate4")
check(math.abs(neutralPlate.UnitFrame.healthBar._barR - nr) < 0.005
  and math.abs(neutralPlate.UnitFrame.healthBar._barG - ng) < 0.005,
  "neutral mob engaged in combat transitions to hostile plateNormal")

-- ═══ N-02: per-plate non-secret isCaster cache survives combat-secret UnitPowerMax ═══
do
  env.isFriend = false; env.canAttack = true; env.isEnemy = true; env.reaction = 2
  env.classification = "normal"; env.threat = nil; env.inGroup = false; env.hasPet = false
  env.castName = nil; env.castNotInt = nil

  -- Out of combat: powerType=0 and powerMax=2400 -> plateCaster blue + MANA tag shown.
  env.powerType = 0; env.powerMax = 2400; env.inCombatUnit = false
  local casterCombatPlate = makeMockPlate("nameplate6")
  NP.ApplyPlate(casterCombatPlate, "nameplate6")
  local casterCombatChrome = NP.GetChrome(casterCombatPlate.UnitFrame)
  check(math.abs(casterCombatPlate.UnitFrame.healthBar._barR - cr) < 0.005
    and math.abs(casterCombatPlate.UnitFrame.healthBar._barB - cb2) < 0.005
    and casterCombatChrome and casterCombatChrome._manaTag._shown == true,
    "N-02 setup: out-of-combat mana caster paints plateCaster and shows MANA tag")

  -- Combat begins: UnitPowerMax becomes secret -> must KEEP plateCaster blue + MANA tag!
  env.powerMax = makeSecret("number"); env.inCombatUnit = true
  NP.ApplyPlate(casterCombatPlate, "nameplate6")
  check(math.abs(casterCombatPlate.UnitFrame.healthBar._barR - cr) < 0.005
    and math.abs(casterCombatPlate.UnitFrame.healthBar._barB - cb2) < 0.005
    and casterCombatChrome._manaTag._shown == true,
    "N-02: cached mana caster keeps plateCaster blue and MANA tag when UnitPowerMax turns secret in combat")

  -- Never-seen MANA mob (powerType 0) with a secret UnitPowerMax: the power
  -- type decides (owner-live Dec 26 2026) — plateCaster blue + MANA tag, even
  -- with no cache to fall back on (the dungeon case: there is never a
  -- non-secret pMax read in an instance to cache).
  local neverSeenPlate = makeMockPlate("nameplate7")
  NP.ApplyPlate(neverSeenPlate, "nameplate7")
  local neverSeenChrome = NP.GetChrome(neverSeenPlate.UnitFrame)
  check(math.abs(neverSeenPlate.UnitFrame.healthBar._barR - cr) < 0.005
    and math.abs(neverSeenPlate.UnitFrame.healthBar._barB - cb2) < 0.005
    and neverSeenChrome and neverSeenChrome._manaTag._shown == true,
    "live fix: a MANA mob with secret UnitPowerMax paints plateCaster and shows MANA with no cache")

  -- A zero-pool mob whose non-secret read WAS cached (powerType 0, powerMax 0)
  -- stays a known non-caster when the same plate later reads a secret pMax.
  local zeroPoolPlate = makeMockPlate("nameplate8")
  env.powerMax = 0; env.inCombatUnit = false
  NP.ApplyPlate(zeroPoolPlate, "nameplate8")
  local zeroPoolChrome = NP.GetChrome(zeroPoolPlate.UnitFrame)
  check(zeroPoolChrome and zeroPoolChrome._manaTag._shown == false,
    "zero-pool setup: powerMax 0 out of combat -> no MANA tag")
  env.powerMax = makeSecret("number"); env.inCombatUnit = true
  NP.ApplyPlate(zeroPoolPlate, "nameplate8")
  check(math.abs(zeroPoolPlate.UnitFrame.healthBar._barR - nr) < 0.005
    and math.abs(zeroPoolPlate.UnitFrame.healthBar._barG - ng) < 0.005
    and zeroPoolChrome._manaTag._shown == false,
    "zero-pool guard: a cached non-caster stays plateNormal when its pMax turns secret")

  -- Recycling to a friendly clears the chrome; read again as a MANA enemy with
  -- secret powerMax, the power type decides — plateCaster blue + MANA again.
  env.isFriend = true; env.canAttack = false
  NP.ApplyPlate(casterCombatPlate, "nameplate6")
  env.isFriend = false; env.canAttack = true; env.isEnemy = true
  env.powerType = 0; env.powerMax = makeSecret("number"); env.inCombatUnit = true
  NP.ApplyPlate(casterCombatPlate, "nameplate6")
  check(math.abs(casterCombatPlate.UnitFrame.healthBar._barR - cr) < 0.005
    and math.abs(casterCombatPlate.UnitFrame.healthBar._barB - cb2) < 0.005
    and casterCombatChrome._manaTag._shown == true,
    "live fix: a recycled plate read as a MANA enemy with secret powerMax paints plateCaster again")

  -- Also verify NAME_PLATE_UNIT_REMOVED clears the cache.
  env.powerType = 0; env.powerMax = 2400; env.inCombatUnit = false
  NP.ApplyPlate(casterCombatPlate, "nameplate6")
  check(casterCombatChrome._manaTag._shown == true,
    "N-02 setup: re-verified caster plate before NAME_PLATE_UNIT_REMOVED")
  local origGetNamePlateForUnit = _G.C_NamePlate.GetNamePlateForUnit
  _G.C_NamePlate.GetNamePlateForUnit = function(u)
    if u == "nameplate6" then return casterCombatPlate end
  end
  if NP._eventFrame and NP._eventFrame._scripts and type(NP._eventFrame._scripts.OnEvent) == "function" then
    NP._eventFrame._scripts.OnEvent(NP._eventFrame, "NAME_PLATE_UNIT_REMOVED", "nameplate6")
  end
  _G.C_NamePlate.GetNamePlateForUnit = origGetNamePlateForUnit
  env.powerType = 0; env.powerMax = makeSecret("number"); env.inCombatUnit = true
  NP.ApplyPlate(casterCombatPlate, "nameplate6")
  check(math.abs(casterCombatPlate.UnitFrame.healthBar._barR - cr) < 0.005
    and math.abs(casterCombatPlate.UnitFrame.healthBar._barB - cb2) < 0.005
    and casterCombatChrome._manaTag._shown == true,
    "live fix: after NAME_PLATE_UNIT_REMOVED a MANA mob with secret powerMax still paints plateCaster")
end

-- ═══ N-04: refreshUnitNextFrame does not latch NP._deferredUnits[unit] if C_Timer.After throws ═══
do
  env.isFriend = false; env.canAttack = true; env.isEnemy = true; env.reaction = 2
  env.powerType = 1; env.powerMax = 0; env.classification = "normal"; env.threat = nil
  local origTimer = _G.C_Timer
  local origGetNamePlateForUnit = _G.C_NamePlate.GetNamePlateForUnit

  _G.C_NamePlate.GetNamePlateForUnit = function(u)
    if u == "nameplate1" then return meleePlate end
  end
  _G.C_Timer = { After = function() error("timer boom") end }

  NP._eventFrame._scripts.OnEvent(NP._eventFrame, "UNIT_FLAGS", "nameplate1")
  check(NP._deferredUnits["nameplate1"] == nil,
    "N-04: throwing C_Timer.After does not latch NP._deferredUnits['nameplate1']")

  local afterCalls = 0
  local scheduledFn = nil
  _G.C_Timer = {
    After = function(_, fn)
      afterCalls = afterCalls + 1
      scheduledFn = fn
    end,
  }
  NP._eventFrame._scripts.OnEvent(NP._eventFrame, "UNIT_FLAGS", "nameplate1")
  check(afterCalls == 1 and type(scheduledFn) == "function",
    "N-04: working C_Timer.After schedules deferred callback after prior throw")
  if type(scheduledFn) == "function" then
    local okCb = pcall(scheduledFn)
    check(okCb == true and NP._deferredUnits["nameplate1"] == nil,
      "N-04: deferred callback runs cleanly and clears _deferredUnits")
  end

  _G.C_Timer = origTimer
  _G.C_NamePlate.GetNamePlateForUnit = origGetNamePlateForUnit
end

-- ═══ N-05: event list drops UNIT_HEALTH / UNIT_POWER_UPDATE, adds UNIT_DISPLAYPOWER, and ApplyPlate skips repeat SetFont ═══
do
  local reg = NP._eventFrame and NP._eventFrame._registeredEvents or {}
  check(reg["UNIT_HEALTH"] == nil,
    "N-05: UNIT_HEALTH is NOT registered on NP._eventFrame")
  check(reg["UNIT_POWER_UPDATE"] == nil,
    "N-05: UNIT_POWER_UPDATE is NOT registered on NP._eventFrame")
  check(reg["UNIT_DISPLAYPOWER"] == true,
    "N-05: UNIT_DISPLAYPOWER IS registered on NP._eventFrame")
  check(reg["UNIT_THREAT_SITUATION_UPDATE"] == true
    and reg["UNIT_SPELLCAST_START"] == true
    and reg["NAME_PLATE_UNIT_ADDED"] == true
    and reg["NAME_PLATE_UNIT_REMOVED"] == true,
    "N-05: threat, cast, and plate add/remove events remain registered")

  env.isFriend = false; env.canAttack = true; env.isEnemy = true; env.reaction = 2
  env.powerType = 1; env.powerMax = 0; env.classification = "normal"; env.threat = nil
  C.SetSubEnabled("fonts", true)
  local fontPlate = makeMockPlate("nameplate8")
  setFontCalls = 0
  NP.ApplyPlate(fontPlate, "nameplate8")
  check(setFontCalls > 0,
    "N-05 setup: Fonts=ON applies SetFont on first ApplyPlate for a new enemy plate")
  setFontCalls = 0
  NP.ApplyPlate(fontPlate, "nameplate8")
  check(setFontCalls == 0,
    "N-05: repeated ApplyPlate on same plate does NOT re-call SetFont")
  C.SetSubEnabled("fonts", false)
end

if fails > 0 then
  io.stderr:write(string.format("calm_ui_nameplates_spec: %d failure(s)\n", fails))
  os.exit(1)
end
print("calm_ui_nameplates_spec: ok")
