-- Calm UI — Missing Buff Alerts (out-of-combat) unit tests.

local function loadChunk(path, ...)
  local chunk, err = loadfile(path)
  assert(chunk, "loadfile(" .. path .. "): " .. tostring(err))
  return chunk(...)
end

local fakeui = dofile("tests/support/fakeui.lua")
fakeui.install()

-- Enhance fakeui frames with SecureActionButton/drag/attribute support for this spec.
local origCreateFrame = _G.CreateFrame
local createdFrames = {}
_G.CreateFrame = function(ftype, name, parent, template)
  local f = origCreateFrame(ftype, name, parent, template)
  f._frameType = ftype
  f._template = template
  f._attrs = {}
  f._shown = true
  function f:SetAttribute(k, v) self._attrs[k] = v end
  function f:GetAttribute(k) return self._attrs[k] end
  function f:Show() self._shown = true end
  function f:Hide() self._shown = false end
  function f:IsShown() return self._shown == true end
  function f:SetMovable(v) self._movable = v end
  function f:SetClampedToScreen(v) self._clamped = v end
  function f:RegisterForClicks(...) self._clicks = { ... } end
  function f:RegisterForDrag(...) self._drags = { ... } end
  function f:StartMoving() self._moving = true end
  function f:StopMovingOrSizing() self._moving = false end
  function f:GetPoint() return "TOP", _G.UIParent, "TOP", 12, -140 end
  function f:ClearAllPoints() self._points = {} end
  function f:SetPoint(...)
    self._points = self._points or {}
    self._points[#self._points + 1] = { ... }
  end
  function f:SetFrameStrata(s) self._strata = s end
  function f:SetFrameLevel(l) self._level = l end
  function f:SetBackdrop() end
  function f:SetBackdropColor() end
  function f:SetBackdropBorderColor() end
  f._registeredEvents = {}
  function f:RegisterEvent(ev) self._registeredEvents[ev] = true end
  function f:UnregisterEvent(ev) self._registeredEvents[ev] = nil end
  function f:UnregisterAllEvents() self._registeredEvents = {} end
  function f:IsEventRegistered(ev) return self._registeredEvents[ev] == true end
  local origCreateTex = f.CreateTexture
  function f:CreateTexture(...)
    local tex = origCreateTex and origCreateTex(self, ...) or {}
    function tex:SetColorTexture(r, g, b, a) self._color = { r, g, b, a } end
    function tex:Show() self._shown = true end
    function tex:Hide() self._shown = false end
    return tex
  end
  createdFrames[#createdFrames + 1] = f
  return f
end

local stateDrivers = {}
_G.RegisterStateDriver = function(frame, state, values)
  stateDrivers[#stateDrivers + 1] = { frame = frame, state = state, values = values }
end
_G.UnregisterStateDriver = function(frame, state)
  for i = #stateDrivers, 1, -1 do
    if stateDrivers[i].frame == frame and stateDrivers[i].state == state then
      table.remove(stateDrivers, i)
    end
  end
end

_G.MightiePackDB = nil
_G.SlashCmdList = {}

-- Default mock world state (open world, out of combat, alive, not on taxi).
local state = {
  inCombat = false,
  encounter = false,
  resting = false,
  inInstance = false,
  dead = false,
  taxi = false,
  classTok = "PRIEST",
  isTank = false,
  inGroup = false,
  inRaid = false,
  groupUnits = {},
  spellbook = {},
  auras = {},
  auraThrow = false,
  weapons = { mh = false, oh = false, mhItem = nil, ohItem = nil, ohWeapon = false },
  bags = {},
}

local function makeSecret(kind)
  return setmetatable({ _secretKind = kind }, {
    __tostring = function() error("secret") end,
  })
end
_G.issecretvalue = function(v)
  return type(v) == "table" and rawget(v, "_secretKind") ~= nil
end

_G.InCombatLockdown = function() return state.inCombat end
_G.IsEncounterInProgress = function() return state.encounter end
_G.UnitAffectingCombat = function(u)
  if u == "player" then return state.inCombat end
  local info = state.groupUnits[u]
  return info and info.inCombat == true or false
end
_G.IsResting = function() return state.resting end
_G.IsInInstance = function() return state.inInstance, state.inInstance and "party" or "none" end
_G.UnitIsDeadOrGhost = function(u)
  if u == "player" then return state.dead end
  local info = state.groupUnits[u]
  return info and info.dead == true or false
end
_G.UnitOnTaxi = function() return state.taxi end
_G.UnitClass = function(u)
  if u == "player" then return state.classTok, state.classTok end
  local info = state.groupUnits[u]
  return info and info.class or "WARRIOR", info and info.class or "WARRIOR"
end
_G.UnitExists = function(u)
  if u == "player" then return true end
  return state.groupUnits[u] ~= nil
end
_G.UnitIsConnected = function(u)
  if u == "player" then return true end
  local info = state.groupUnits[u]
  return info and info.connected ~= false or false
end
_G.UnitIsVisible = function(u)
  if u == "player" then return true end
  local info = state.groupUnits[u]
  return info and info.visible ~= false or false
end
_G.UnitName = function(u)
  if u == "player" then return "PlayerMe" end
  local info = state.groupUnits[u]
  return info and info.name or u
end
_G.UnitPowerType = function(u)
  if u == "player" then return 0, "MANA" end
  local info = state.groupUnits[u]
  return info and info.powerType or 0
end
_G.UnitPowerMax = function(u)
  if u == "player" then return 1000 end
  local info = state.groupUnits[u]
  if info and info.powerMax ~= nil then return info.powerMax end
  return (info and info.powerType == 0 or info == nil) and 1000 or 0
end
_G.IsInGroup = function() return state.inGroup end
_G.IsInRaid = function() return state.inRaid end
_G.GetNumGroupMembers = function()
  local n = 1
  for _ in pairs(state.groupUnits) do n = n + 1 end
  return n
end
_G.GetNumSubgroupMembers = function()
  local n = 0
  for k in pairs(state.groupUnits) do
    if k:match("^party") then n = n + 1 end
  end
  return n
end
_G.Enum = {
  SpellBookSpellBank = { Player = 0 },
  SpellBookItemType = { Spell = 1, FutureSpell = 2 },
}
_G.C_SpellBook = {
  GetNumSpellBookSkillLines = function() return 1 end,
  GetSpellBookSkillLineInfo = function()
    return { itemIndexOffset = 0, numSpellBookItems = #state.spellbook, isGuild = false, offSpecID = nil }
  end,
  GetSpellBookItemInfo = function(slot)
    local sp = state.spellbook[slot]
    if not sp then return nil end
    local info = { itemType = sp.future and 2 or 1, spellID = sp.id or slot, iconID = sp.icon or 135987, name = sp.name }
    if sp.passive ~= nil then info.isPassive = sp.passive end
    return info
  end,
  GetSpellBookItemName = function(slot)
    local sp = state.spellbook[slot]
    return sp and sp.name or nil
  end,
  GetSpellBookItemTexture = function(slot)
    local sp = state.spellbook[slot]
    return sp and (sp.icon or 135987) or nil
  end,
}
_G.C_Spell = {
  GetSpellInfo = function(idOrName)
    for _, sp in ipairs(state.spellbook) do
      if sp.id == idOrName or sp.name == idOrName then
        return { name = sp.name, iconID = sp.icon or 135987, spellID = sp.id }
      end
    end
    return nil
  end,
}
_G.C_UnitAuras = {
  GetBuffDataByIndex = function(unit, idx)
    if state.auraThrow then
      error("Auras cannot be accessed when secret")
    end
    local list = state.auras[unit]
    if not list or not list[idx] then return nil end
    return { name = list[idx], sourceUnit = "player" }
  end,
}
_G.GetWeaponEnchantInfo = function()
  return state.weapons.mh, 600000, 10, 1, state.weapons.oh, 600000, 10, 1
end
_G.GetInventoryItemID = function(_, slot)
  if slot == 16 then return state.weapons.mhItem end
  if slot == 17 then return state.weapons.ohItem end
  return nil
end
_G.OffhandHasWeapon = function() return state.weapons.ohWeapon == true end
_G.NUM_BAG_SLOTS = 4
_G.C_Container = {
  GetContainerNumSlots = function(bag)
    local b = state.bags[bag]
    return b and #b or 0
  end,
  GetContainerItemInfo = function(bag, slot)
    local b = state.bags[bag]
    return b and b[slot] or nil
  end,
}
_G.GetItemInfo = function(idOrName)
  for _, b in pairs(state.bags) do
    for _, item in ipairs(b) do
      if item.itemID == idOrName or item.itemName == idOrName then
        return item.itemName, nil, 1, 1, 1, "Consumable", "Poison", 20, "", item.iconFileID
      end
    end
  end
  return nil
end

local pkg = {}
loadChunk("MightiePack/ErrorHandler.lua", "MightiePack", pkg)
loadChunk("MightiePack/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules.lua", "MightiePack", pkg)
loadChunk("MightiePack/Theme.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Fonts.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/BuffAlerts.lua", "MightiePack", pkg)

local fails = 0
local function check(cond, msg)
  if not cond then
    io.stderr:write("FAIL: " .. msg .. "\n")
    fails = fails + 1
  end
end

local C = pkg.CalmUI
local BA = C.BuffAlerts
check(type(BA) == "table", "pkg.CalmUI.BuffAlerts exported")
check(C.SUB_DEFAULTS.buffAlerts == true, "buffAlerts defaults ON when CalmUI is opted into")
check(BA.needsReloadOnDisable == false, "buffAlerts disables cleanly without reload")

-- Enable CalmUI so BuffAlerts runs.
pkg.SetModuleEnabled("CalmUI", true)
C.EnableAll()

-- 1. Quiet zone / combat / dead / taxi rules.
state.inCombat = false; state.resting = false; state.inInstance = false; state.dead = false; state.taxi = false
check(BA.IsQuietNow() == false, "active in open world out of combat")

state.inCombat = true
check(BA.IsQuietNow() == true, "quiet during combat")
state.inCombat = false

state.resting = true; state.inInstance = false
check(BA.IsQuietNow() == true, "quiet in rested city/inn outside instance")

state.resting = true; state.inInstance = true
check(BA.IsQuietNow() == false, "active inside dungeon/raid even if rested flag is set")
state.resting = false; state.inInstance = false

state.dead = true
check(BA.IsQuietNow() == true, "quiet while dead or ghost")
state.dead = false

state.taxi = true
check(BA.IsQuietNow() == true, "quiet while on a flight path")
state.taxi = false

-- 2. Priest: Fortitude (group) + Inner Fire (self) + Divine Spirit (mana-only).
state.classTok = "PRIEST"
state.spellbook = {
  { id = 1243, name = "Power Word: Fortitude", icon = 135987 },
  { id = 588, name = "Inner Fire", icon = 135926 },
  { id = 14752, name = "Divine Spirit", icon = 135898 },
  { id = 99999, name = "Shadowform", icon = 136200, future = true }, -- unlearned future spell must be skipped
}
state.inGroup = true
state.groupUnits = {
  party1 = { name = "TankGuy", class = "WARRIOR", powerType = 1, powerMax = 100, visible = true, connected = true },
  party2 = { name = "MagePal", class = "MAGE", powerType = 0, powerMax = 2000, visible = true, connected = true },
  party3 = { name = "FarAway", class = "MAGE", powerType = 0, powerMax = 2000, visible = false, connected = true },
  party4 = { name = "DeadDude", class = "PRIEST", powerType = 0, powerMax = 2000, visible = true, dead = true },
}
state.auras = {
  player = { "Prayer of Fortitude", "Inner Fire", "Divine Spirit" },
  party1 = {}, -- missing Fortitude; NOT mana user so must NOT need Divine Spirit
  party2 = { "Power Word: Fortitude" }, -- has Fortitude; missing Divine Spirit
}
BA.ScanSpellbook()
local missing = BA.ComputeMissing()
local byKey = {}
for _, m in ipairs(missing) do byKey[m.key] = m end

check(byKey["PRIEST_SHADOWFORM"] == nil, "FutureSpell in spellbook is ignored")
check(byKey["PRIEST_INNER_FIRE"] == nil, "Inner Fire satisfied when present on player")
check(byKey["PRIEST_FORTITUDE"] ~= nil and byKey["PRIEST_FORTITUDE"].count == 1
  and byKey["PRIEST_FORTITUDE"].targetUnit == "party1",
  "Fortitude flags only visible alive party1 (skips FarAway and DeadDude; Prayer satisfies player)")
check(byKey["PRIEST_SPIRIT"] ~= nil and byKey["PRIEST_SPIRIT"].count == 1
  and byKey["PRIEST_SPIRIT"].targetUnit == "party2",
  "Divine Spirit skips Warrior (rage) and flags only mana-using party2")

-- 3. Secure button rendering + RegisterStateDriver combat gate.
BA.Refresh()
local hasGate = false
for _, sd in ipairs(stateDrivers) do
  if sd.state == "visibility" and sd.values == "[combat] hide; show" then
    hasGate = true
  end
end
check(hasGate == true, "combatGate registered with [combat] hide; show state driver")
check(BA._bar ~= nil and BA._bar:IsShown() == true, "bar shown when buffs are missing out of combat")
local firstBtn = BA._buttons and BA._buttons[1]
check(firstBtn ~= nil and firstBtn._template == "SecureActionButtonTemplate", "pill uses SecureActionButtonTemplate")
check(type(firstBtn._clicks) == "table" and firstBtn._clicks[1] == "LeftButtonDown" and firstBtn._clicks[2] == "LeftButtonUp",
  "pill registers both LeftButtonDown and LeftButtonUp for ActionButtonUseKeyDown compatibility")
check(type(firstBtn._drags) == "table" and firstBtn._drags[1] == "RightButton",
  "pill uses RightButton drag so LeftButton clicks never conflict with drag threshold")
check(firstBtn:GetAttribute("type") == "spell" and firstBtn:GetAttribute("spell") == "Power Word: Fortitude"
  and firstBtn:GetAttribute("unit") == "party1",
  "click-to-cast button wired to spell + first missing party unit")
local bgc = firstBtn._bg and firstBtn._bg._color
check(type(bgc) == "table" and bgc[1] < 0.25 and bgc[1] > bgc[3],
  "pill backdrop paints Smoked Walnut (dark warm wood, not white fallback)")
local oc = firstBtn._outerEdges and firstBtn._outerEdges[1] and firstBtn._outerEdges[1]._color
check(type(oc) == "table" and oc[1] > 0.7 and oc[2] > 0.5 and oc[3] < 0.5,
  "pill outer border paints craft gold (not white fallback)")
local ic = firstBtn._innerEdges and firstBtn._innerEdges[1] and firstBtn._innerEdges[1]._color
check(type(ic) == "table" and ic[1] > 0.35 and ic[1] < 0.65 and ic[1] > ic[3],
  "pill inner border paints craft goldDim (Double Gold)")

-- 4. Paladin: Righteous Fury is Tank-only; Aura & Blessing remember last cast.
state.classTok = "PALADIN"
state.inGroup = false
state.groupUnits = {}
state.spellbook = {
  { id = 25780, name = "Righteous Fury", icon = 135962 },
  { id = 465, name = "Devotion Aura", icon = 135893 },
  { id = 7294, name = "Retribution Aura", icon = 135873 },
  { id = 19740, name = "Blessing of Might", icon = 135906 },
  { id = 20217, name = "Blessing of Kings", icon = 135995 },
}
state.auras = { player = {} }
C.IsTankRole = function() return false end
BA.ScanSpellbook()
missing = BA.ComputeMissing()
byKey = {}
for _, m in ipairs(missing) do byKey[m.key] = m end
check(byKey["PALADIN_RF"] == nil, "Righteous Fury skipped when not tank role")
check(byKey["PALADIN_AURA"] ~= nil and byKey["PALADIN_AURA"].castSpell == "Devotion Aura",
  "Paladin Aura defaults to Devotion Aura before any cast remembered")
check(byKey["PALADIN_BLESSING"] ~= nil and byKey["PALADIN_BLESSING"].castSpell == "Blessing of Kings",
  "Paladin Blessing defaults to highest-priority known (Kings) before cast remembered")

-- Record casts and flip to Tank role.
C.IsTankRole = function() return true end
BA.RecordCast("Retribution Aura")
BA.RecordCast("Blessing of Might")
missing = BA.ComputeMissing()
byKey = {}
for _, m in ipairs(missing) do byKey[m.key] = m end
check(byKey["PALADIN_RF"] ~= nil and byKey["PALADIN_RF"].castSpell == "Righteous Fury",
  "Righteous Fury alerts when IsTankRole() is true")
check(byKey["PALADIN_AURA"] ~= nil and byKey["PALADIN_AURA"].castSpell == "Retribution Aura",
  "Paladin Aura remembers last-cast Retribution Aura")
check(byKey["PALADIN_BLESSING"] ~= nil and byKey["PALADIN_BLESSING"].castSpell == "Blessing of Might",
  "Paladin Blessing remembers last-cast Blessing of Might")

-- Any Blessing / Aura satisfies the family.
state.auras = { player = { "Righteous Fury", "Devotion Aura", "Greater Blessing of Wisdom" } }
missing = BA.ComputeMissing()
check(#missing == 0, "Paladin fully buffed returns 0 missing items")

-- 5. Rogue: MH & OH weapon poisons only when weapon equipped AND poison in bags.
state.classTok = "ROGUE"
state.spellbook = {}
state.auras = { player = {} }
state.weapons = { mh = false, oh = false, mhItem = 1234, ohItem = 5678, ohWeapon = true }
state.bags = {}
BA.ScanSpellbook()
missing = BA.ComputeMissing()
check(#missing == 0, "Rogue with no poisons in bags gets no false poison nag")

state.bags = {
  [0] = { { itemID = 6947, itemName = "Instant Poison", iconFileID = 132273 } },
}
missing = BA.ComputeMissing()
byKey = {}
for _, m in ipairs(missing) do byKey[m.key] = m end
check(byKey["ROGUE_POISON_MH"] ~= nil and byKey["ROGUE_POISON_OH"] ~= nil,
  "Rogue with MH+OH weapons and poison in bags gets both MH and OH reminders")

state.weapons.mh = true
state.weapons.ohWeapon = false
missing = BA.ComputeMissing()
check(#missing == 0, "Rogue with MH poisoned and no OH weapon has 0 missing alerts")

-- 6. Shaman: MH Weapon Imbue remembers last cast + Lightning Shield.
state.classTok = "SHAMAN"
state.spellbook = {
  { id = 8232, name = "Windfury Weapon", icon = 136114 },
  { id = 8024, name = "Flametongue Weapon", icon = 135814 },
  { id = 324, name = "Lightning Shield", icon = 136051 },
}
state.weapons = { mh = false, mhItem = 4321, ohWeapon = false }
state.auras = { player = {} }
BA.ScanSpellbook()
BA.RecordCast("Flametongue Weapon")
missing = BA.ComputeMissing()
byKey = {}
for _, m in ipairs(missing) do byKey[m.key] = m end
check(byKey["SHAMAN_IMBUE"] ~= nil and byKey["SHAMAN_IMBUE"].castSpell == "Flametongue Weapon",
  "Shaman MH imbue uses remembered Flametongue Weapon")
check(byKey["SHAMAN_SHIELD"] ~= nil and byKey["SHAMAN_SHIELD"].castSpell == "Lightning Shield",
  "Shaman Lightning Shield alerts when missing")

-- 7. Boss pull / secret aura fail-closed safety (zero false missing-buff flashes).
state.classTok = "PRIEST"
state.inGroup = true
state.spellbook = {
  { id = 1243, name = "Power Word: Fortitude", icon = 135987 },
  { id = 588, name = "Inner Fire", icon = 135926 },
}
state.groupUnits = {
  party1 = { name = "TankPulling", class = "WARRIOR", powerType = 1, powerMax = 100, visible = true, connected = true, inCombat = true },
}
state.auras = { player = { "Power Word: Fortitude", "Inner Fire" }, party1 = {} }
BA.ScanSpellbook()
missing = BA.ComputeMissing()
check(#missing == 0, "party member already in combat (pulling boss) is skipped cleanly")

-- Secret aura name or throwing GetBuffDataByIndex fails CLOSED (never false-alerts).
state.groupUnits = {}
state.inGroup = false
state.auras = { player = { makeSecret("string") } }
missing = BA.ComputeMissing()
check(#missing == 0, "secret aura.name on boss pull fails closed with 0 false alerts")

state.auras = { player = {} }
state.auraThrow = true
missing = BA.ComputeMissing()
check(#missing == 0, "throwing C_UnitAuras.GetBuffDataByIndex fails closed with 0 false alerts")
state.auraThrow = false

state.encounter = true
check(BA.IsQuietNow() == true, "quiet during active boss encounter (IsEncounterInProgress)")
state.encounter = false

-- 8. Disable hides bar cleanly and ResetPosition restores default point.
state.classTok = "SHAMAN"
state.spellbook = { { id = 324, name = "Lightning Shield", icon = 136051 } }
state.auras = { player = {} }
BA.ScanSpellbook()
BA.Refresh()
check(BA._bar:IsShown() == true, "bar visible before disable")
C.SetSubEnabled("buffAlerts", false)
check(BA._bar:IsShown() == false, "bar hidden immediately when buffAlerts sub-toggle disabled")

BA.ResetPosition()
local cfg = C.GetConfig()
check(cfg.buffAlerts.pos == nil, "ResetPosition clears saved custom position")

-- ═══ V31-04 / V31-05: fresh module instances for the enable-path probes ═══
-- (Loaded into their own package tables so the sections above keep the
-- shared instance; the mock world below is the same one.)
local function freshBA()
  local p = {}
  loadChunk("MightiePack/ErrorHandler.lua", "MightiePack", p)
  loadChunk("MightiePack/Core.lua", "MightiePack", p)
  loadChunk("MightiePack/Modules.lua", "MightiePack", p)
  loadChunk("MightiePack/Theme.lua", "MightiePack", p)
  loadChunk("MightiePack/Modules/CalmUI/Core.lua", "MightiePack", p)
  loadChunk("MightiePack/Modules/CalmUI/Fonts.lua", "MightiePack", p)
  loadChunk("MightiePack/Modules/CalmUI/BuffAlerts.lua", "MightiePack", p)
  if type(p.SetModuleEnabled) == "function" then p.SetModuleEnabled("CalmUI", true) end
  return p.CalmUI.BuffAlerts, p.CalmUI
end

-- V31-04: Enable() in combat must not build the secure frames — creation
-- errors on this client and the failure would be silent. The first
-- out-of-combat Refresh builds them instead.
do
  local BA3, C3 = freshBA()
  -- The shared settings DB ends the sections above with this sub OFF;
  -- the recovery half needs it on. Written directly into the config —
  -- C.SetSubEnabled would fire the sub's Enable immediately, before the
  -- combat probe below. Restored at the end of the block.
  C3.GetConfig().subs.buffAlerts = true
  local before = #createdFrames
  state.inCombat = true
  BA3.Enable()
  local secure = 0
  for i = before + 1, #createdFrames do
    local t = createdFrames[i]._template or ""
    if t:find("Secure") then secure = secure + 1 end
  end
  check(secure == 0, "V31-04: Enable in combat builds no secure frames")
  check(BA3._bar == nil, "V31-04: buff bar not built in combat")
  state.inCombat = false
  BA3.Refresh()
  check(BA3._bar ~= nil, "V31-04: frames build on the first out-of-combat refresh")
  C3.GetConfig().subs.buffAlerts = false
end

-- V31-05: if C_Timer.After itself fails, scheduleRefresh must not latch
-- its _pending flag — the next event has to schedule again.
do
  local BA2 = freshBA()
  local afterCalls = 0
  _G.C_Timer = {
    After = function(_, fn)
      afterCalls = afterCalls + 1
      if afterCalls == 1 then error("timer unavailable") end
      fn()
    end,
    NewTicker = function() return { Cancel = function() end } end,
  }
  state.inCombat = false
  BA2.Enable()
  local ev = BA2._evFrame
  check(type(ev) == "table" and type(ev.scripts) == "table"
    and type(ev.scripts.OnEvent) == "function", "V31-05 setup: event frame live")
  ev.scripts.OnEvent(ev, "UNIT_AURA", "player")
  ev.scripts.OnEvent(ev, "UNIT_AURA", "player")
  check(afterCalls == 2, "V31-05: a failed C_Timer.After does not latch the refresh scheduler")
  _G.C_Timer = nil
end

-- ═══ N-01: 16001 findBagPoison without legacy GetItemInfo or info.itemName ═══
do
  local origGetItemInfo = _G.GetItemInfo
  local origCItem = _G.C_Item

  state.inCombat = false
  state.encounter = false
  state.resting = false
  state.inInstance = false
  state.dead = false
  state.taxi = false
  state.classTok = "ROGUE"
  state.spellbook = {}
  state.auras = { player = {} }
  state.weapons = { mh = false, oh = false, mhItem = 1234, ohItem = nil, ohWeapon = false }

  _G.GetItemInfo = nil

  -- Sub-check A: C_Item.GetItemInfo resolves itemID when info.itemName is absent.
  state.bags = {
    [0] = {
      {
        itemID = 8928,
        iconFileID = 134799,
        hyperlink = "|cffffffff|Hitem:8928::::::::60:::::::|h[Instant Poison VI]|h|r",
      },
    },
  }
  _G.C_Item = {
    GetItemInfo = function(id)
      if id == 8928 then
        return "Instant Poison VI", nil, 1, 1, 1, "Consumable", "Poison", 20, "", 134799
      end
    end,
  }
  local missingA = BA.ComputeMissing()
  local byKeyA = {}
  for _, m in ipairs(missingA) do byKeyA[m.key] = m end
  check(byKeyA["ROGUE_POISON_MH"] ~= nil and byKeyA["ROGUE_POISON_MH"].icon == 134799,
    "N-01A: findBagPoison uses C_Item.GetItemInfo when legacy GetItemInfo and info.itemName are nil")

  -- Sub-check B: both C_Item and GetItemInfo are nil; hyperlink bracket fallback finds [Deadly Poison V].
  _G.C_Item = nil
  state.bags = {
    [0] = {
      {
        itemID = 8985,
        iconFileID = 134799,
        hyperlink = "|cffffffff|Hitem:8985::::::::60:::::::|h[Deadly Poison V]|h|r",
      },
    },
  }
  local missingB = BA.ComputeMissing()
  local byKeyB = {}
  for _, m in ipairs(missingB) do byKeyB[m.key] = m end
  check(byKeyB["ROGUE_POISON_MH"] ~= nil and byKeyB["ROGUE_POISON_MH"].icon == 134799,
    "N-01B: findBagPoison falls back to hyperlink [Name] when both C_Item and GetItemInfo are nil")

  _G.GetItemInfo = origGetItemInfo
  _G.C_Item = origCItem
end

-- ═══ N-06: in-combat BA.Disable() defers bar hide to PLAYER_REGEN_ENABLED ═══
do
  state.inCombat = false
  state.encounter = false
  state.resting = false
  state.inInstance = false
  state.dead = false
  state.taxi = false
  state.classTok = "SHAMAN"
  state.spellbook = { { id = 324, name = "Lightning Shield", icon = 136051 } }
  state.auras = { player = {} }

  C.SetSubEnabled("buffAlerts", true)
  BA.ScanSpellbook()
  BA.Refresh()
  check(BA._bar ~= nil and BA._bar:IsShown() == true,
    "N-06 setup: bar is shown out of combat when a buff is missing")

  state.inCombat = true
  BA.Disable()
  check(BA._bar:IsShown() == true,
    "N-06: BA.Disable() in combat does not call protected Hide() on BA._bar")
  check(BA._evFrame ~= nil and BA._evFrame._registeredEvents["PLAYER_REGEN_ENABLED"] == true,
    "N-06: BA.Disable() in combat keeps PLAYER_REGEN_ENABLED registered on BA._evFrame")

  state.inCombat = false
  if BA._evFrame and BA._evFrame.scripts and type(BA._evFrame.scripts.OnEvent) == "function" then
    BA._evFrame.scripts.OnEvent(BA._evFrame, "PLAYER_REGEN_ENABLED")
  end
  check(BA._bar:IsShown() == false,
    "N-06: PLAYER_REGEN_ENABLED after combat hides BA._bar so state driver cannot re-show stale pills")
  check(BA._evFrame ~= nil and next(BA._evFrame._registeredEvents) == nil,
    "N-06: all events are unregistered once deferred hide completes out of combat")

  C.SetSubEnabled("buffAlerts", false)
end

-- ═══ Passive spells (owner report 2026-12-26): Missing Buff Alerts offered a passive
-- talent (Omen of Clarity) as a click-to-cast pill. Passives share the spellbook with the
-- castable buffs, so the scan must exclude them; the DRUID_OMEN rule for a passive talent
-- is gone too. A real, missing, castable buff still alerts. ═══
do
  state.inCombat = false
  state.encounter = false
  state.resting = false
  state.inInstance = false
  state.dead = false
  state.taxi = false
  state.inGroup = false
  state.groupUnits = {}
  state.auras = { player = {} }
  C.SetSubEnabled("buffAlerts", true)

  -- C-01: the Omen of Clarity case by name — a Resto druid whose spellbook carries the
  -- passive talent. No alert, and only the two real castable buffs are still missing.
  state.classTok = "DRUID"
  state.spellbook = {
    { id = 16864, name = "Omen of Clarity", icon = 136129, passive = true },
    { id = 1126,  name = "Mark of the Wild", icon = 136074 },
    { id = 467,   name = "Thorns", icon = 136104 },
  }
  BA.ScanSpellbook()
  check(BA._knownSpells["Omen of Clarity"] == nil,
    "C-01: Omen of Clarity is not a click-to-cast candidate")
  check((BA._passiveSpells or {})["Omen of Clarity"] == true,
    "C-01: Omen of Clarity is recorded as passive")
  missing = BA.ComputeMissing()
  byKey = {}
  for _, m in ipairs(missing) do byKey[m.key] = m end
  check(byKey["DRUID_OMEN"] == nil, "C-01: no DRUID_OMEN alert for a passive talent")
  local omenAlert = nil
  for _, m in ipairs(missing) do
    if m.fullName == "Omen of Clarity" or m.castSpell == "Omen of Clarity" then omenAlert = m end
  end
  check(omenAlert == nil, "C-01: Omen of Clarity appears in no alert item at all")
  check(byKey["DRUID_MARK"] ~= nil and byKey["DRUID_MARK"].castSpell == "Mark of the Wild",
    "C-01: genuinely missing Mark of the Wild still alerts")
  check(byKey["DRUID_THORNS"] ~= nil and byKey["DRUID_THORNS"].castSpell == "Thorns",
    "C-01: genuinely missing Thorns still alerts")
  check(#missing == 2, "C-01: exactly the two castable buffs are reported missing")

  -- C-02: the filter is general — a passive carrying a rule's buff name (synthetic: a
  -- passive 'Inner Fire') produces no alert, while a castable missing buff still does.
  state.classTok = "PRIEST"
  state.spellbook = {
    { id = 588,   name = "Inner Fire", icon = 135926, passive = true },
    { id = 1243,  name = "Power Word: Fortitude", icon = 135987 },
  }
  BA.ScanSpellbook()
  missing = BA.ComputeMissing()
  byKey = {}
  for _, m in ipairs(missing) do byKey[m.key] = m end
  check(byKey["PRIEST_INNER_FIRE"] == nil,
    "C-02: a passive spell named like a buff rule produces no alert")
  check(BA._knownSpells["Inner Fire"] == nil and (BA._passiveSpells or {})["Inner Fire"] == true,
    "C-02: passive Inner Fire is recorded passive, not castable")
  check(byKey["PRIEST_FORTITUDE"] ~= nil and byKey["PRIEST_FORTITUDE"].castSpell == "Power Word: Fortitude",
    "C-02: the castable missing Fortitude still alerts")

  -- C-03: struct without isPassive -> the classic-era global IsPassiveSpell(slot, "spell")
  -- is the fallback, and it excludes the passive there too.
  local origIsPassiveSpell = _G.IsPassiveSpell
  local origCsbItemInfo = _G.C_SpellBook.GetSpellBookItemInfo
  _G.IsPassiveSpell = function(slot, bookType)
    if bookType ~= "spell" then return false end
    local sp = state.spellbook[slot]
    return sp ~= nil and sp.passive == true
  end
  _G.C_SpellBook.GetSpellBookItemInfo = function(slot)
    local sp = state.spellbook[slot]
    if not sp then return nil end
    return { itemType = sp.future and 2 or 1, spellID = sp.id or slot, iconID = sp.icon or 135987, name = sp.name }
  end
  state.classTok = "DRUID"
  state.spellbook = {
    { id = 16864, name = "Omen of Clarity", icon = 136129, passive = true },
    { id = 467,   name = "Thorns", icon = 136104 },
  }
  BA.ScanSpellbook()
  missing = BA.ComputeMissing()
  byKey = {}
  for _, m in ipairs(missing) do byKey[m.key] = m end
  check(BA._knownSpells["Omen of Clarity"] == nil and (BA._passiveSpells or {})["Omen of Clarity"] == true,
    "C-03: IsPassiveSpell(slot, \"spell\") fallback excludes a passive when the struct omits isPassive")
  check(byKey["DRUID_THORNS"] ~= nil, "C-03: the castable buff still alerts under the fallback")
  _G.IsPassiveSpell = origIsPassiveSpell
  _G.C_SpellBook.GetSpellBookItemInfo = origCsbItemInfo

  -- C-04: legacy spellbook path (no C_SpellBook) honours IsPassiveSpell too.
  local origCSpellBook = _G.C_SpellBook
  _G.C_SpellBook = nil
  _G.IsPassiveSpell = function(slot, bookType)
    if bookType ~= "spell" then return false end
    local sp = state.spellbook[slot]
    return sp ~= nil and sp.passive == true
  end
  _G.GetNumSpellTabs = function() return 1 end
  _G.GetSpellTabInfo = function() return "Druid", 1, 0, #state.spellbook, 0, nil end
  _G.GetSpellBookItemInfo = function(slot, bookType)
    if bookType ~= "spell" then return nil end
    local sp = state.spellbook[slot]
    if not sp then return nil end
    return "SPELL", sp.id or slot
  end
  _G.GetSpellBookItemName = function(slot, bookType)
    if bookType ~= "spell" then return nil end
    local sp = state.spellbook[slot]
    return sp and sp.name or nil
  end
  _G.GetSpellBookItemTexture = function(slot, bookType)
    if bookType ~= "spell" then return nil end
    local sp = state.spellbook[slot]
    return sp and (sp.icon or 135987) or nil
  end
  BA.ScanSpellbook()
  check(BA._knownSpells["Omen of Clarity"] == nil and (BA._passiveSpells or {})["Omen of Clarity"] == true,
    "C-04: legacy spellbook path excludes the passive via IsPassiveSpell")
  check(BA._knownSpells["Thorns"] == true, "C-04: legacy spellbook path keeps the castable buff")
  _G.C_SpellBook = origCSpellBook
  _G.IsPassiveSpell = origIsPassiveSpell
  _G.GetNumSpellTabs = nil
  _G.GetSpellTabInfo = nil
  _G.GetSpellBookItemInfo = nil
  _G.GetSpellBookItemName = nil
  _G.GetSpellBookItemTexture = nil
end

-- ═══ B4-46: secret weapon/event reads + _pendingHide checks InCombatLockdown directly ═══
do
  state.inCombat = false
  state.encounter = false
  state.resting = false
  state.inInstance = false
  state.dead = false
  state.taxi = false
  state.classTok = "SHAMAN"
  state.spellbook = { { id = 8232, name = "Windfury Weapon", icon = 136114 } }
  state.auras = { player = {} }
  C.SetSubEnabled("buffAlerts", true)
  BA.ScanSpellbook()

  local origGwe = _G.GetWeaponEnchantInfo
  local origGinv = _G.GetInventoryItemID
  local origOh = _G.OffhandHasWeapon
  _G.GetWeaponEnchantInfo = function() return makeSecret("boolean"), 0, 0, 0, makeSecret("boolean") end
  _G.GetInventoryItemID = function() return makeSecret("number") end
  _G.OffhandHasWeapon = function() return makeSecret("boolean") end
  local okW, missW = pcall(BA.ComputeMissing)
  check(okW and #missW == 0, "B4-46: secret weapon enchant / inventory / offhand reads produce no error or false alert")
  _G.GetWeaponEnchantInfo = origGwe
  _G.GetInventoryItemID = origGinv
  _G.OffhandHasWeapon = origOh

  -- Secret arg1 on UNIT_AURA / UNIT_INVENTORY_CHANGED / UNIT_SPELLCAST_SUCCEEDED does not throw
  local ev = BA._evFrame
  check(pcall(ev.scripts.OnEvent, ev, "UNIT_AURA", makeSecret("string")),
    "B4-46: secret arg1 on UNIT_AURA is screened safely")
  check(pcall(ev.scripts.OnEvent, ev, "UNIT_INVENTORY_CHANGED", makeSecret("string")),
    "B4-46: secret arg1 on UNIT_INVENTORY_CHANGED is screened safely")
  check(pcall(ev.scripts.OnEvent, ev, "UNIT_SPELLCAST_SUCCEEDED", makeSecret("string"), nil, 8232),
    "B4-46: secret arg1 on UNIT_SPELLCAST_SUCCEEDED is screened safely")

  -- _pendingHide flushes on PLAYER_REGEN_ENABLED when InCombatLockdown()==false even if UnitAffectingCombat()==true
  local origUac = _G.UnitAffectingCombat
  local origLock = _G.InCombatLockdown
  state.inCombat = true
  BA.Disable()
  check(BA._pendingHide == true, "B4-46 setup: _pendingHide set by in-combat Disable")
  _G.InCombatLockdown = function() return false end
  _G.UnitAffectingCombat = function() return true end
  ev.scripts.OnEvent(ev, "PLAYER_REGEN_ENABLED")
  check(BA._pendingHide == false and BA._bar:IsShown() == false,
    "B4-46: _pendingHide flushes on PLAYER_REGEN_ENABLED when InCombatLockdown is false despite UnitAffectingCombat lag")
  _G.UnitAffectingCombat = origUac
  _G.InCombatLockdown = origLock
  state.inCombat = false
  C.SetSubEnabled("buffAlerts", false)
end

if fails > 0 then
  io.stderr:write(string.format("calm_ui_buffalerts_spec: %d failure(s)\n", fails))
  os.exit(1)
end
print("calm_ui_buffalerts_spec: ok")