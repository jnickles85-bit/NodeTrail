-- MightiePack / Models / BestSet — Best in Bags v2 counterfactual set search.
--
-- Searches across all unlocked armour/jewelry/off-hand slots using the pack's
-- prepared counterfactual scorers (`Physical`, `Caster`, `Healer`, `Tank`,
-- `Threat` `.prepareScorer`) under the active authority's word-class rules,
-- beam search with regime diversity buckets (`K = 16`), downside-gated
-- whole-set perturbation verification, and marginal-loss pruning.

local _, pkg = ...
pkg = type(pkg) == "table" and pkg or {}
pkg.Models = pkg.Models or {}

local BS = {}
BS.name = "bestSet"
BS.FLOOR = 0.005
BS.DEFAULT_BEAM_WIDTH = 16
BS.DEFAULT_PRUNE_EPS = 0.001
BS.DEFAULT_PRUNE_BUDGET = 0.0025
BS.ENCHANT_NOTE = "New enchants/gems not counted (enchants already on your worn gear stay counted against bag pieces — the gain shown is a floor)."
BS.TANK_2H_NO_WEAPONS_NOTE = "Weapons weren't judged: you're wearing a two-hander and have no one-hander or shield in your bags"
BS.TANK_2H_NO_1H_NOTE = "Weapons weren't judged: you're wearing a two-hander and have no one-hander in your bags"

-- One canonical mode table for Best in Bags (mirrors TankAuthority's single
-- TANK_MODE constant so the S5 unmeasured-flag allow-list records BestSet.lua once).
local BEST_SET_MODE = { unmeasured = true }
local BEST_SET_TANK_MODE = { am1 = true, unmeasured = BEST_SET_MODE.unmeasured }
local BEST_SET_STAT_STICK_MODE = { unmeasured = BEST_SET_MODE.unmeasured, statStick = true }
local BEST_SET_MODELED_MODE = { unmeasured = BEST_SET_MODE.unmeasured, modeledWeapon = true }
local BEST_SET_MODELED_OH_MODE = { unmeasured = BEST_SET_MODE.unmeasured, modeledWeapon = true, weaponSlot = "oh" }
local BEST_SET_WAND_MODE = { unmeasured = BEST_SET_MODE.unmeasured, wand = true }
local BEST_SET_RANGED_STAT_STICK_MODE = { unmeasured = BEST_SET_MODE.unmeasured, rangedStatStick = true }
local BEST_SET_TANK_MODELED_MODE = { am1 = true, unmeasured = BEST_SET_MODE.unmeasured, modeledWeapon = true }
local BEST_SET_THREAT_MODELED_MODE = { modeledWeapon = true }
local BEST_SET_TANK_RANGED_STAT_STICK_MODE = { am1 = true, unmeasured = BEST_SET_MODE.unmeasured, rangedStatStick = true }
local BEST_SET_THREAT_RANGED_STAT_STICK_MODE = { rangedStatStick = true }

local RELIC_SUBTYPE_BY_CLASS = { PALADIN = "libram", DRUID = "idol", SHAMAN = "totem" }
local RANGED_STAT_STICK_PROFILES = {
  arms = true, fury = true,
  rogue_assassination = true, rogue_combat = true, rogue_subtlety = true,
  hunter_survival = true,
}

BS.SLOT_WORDS = {
  [1]  = "head",
  [2]  = "neck",
  [3]  = "shoulders",
  [5]  = "chest",
  [6]  = "waist",
  [7]  = "legs",
  [8]  = "feet",
  [9]  = "wrists",
  [10] = "hands",
  [11] = "finger",
  [12] = "finger",
  [13] = "trinket",
  [14] = "trinket",
  [15] = "back",
  [16] = "main hand",
  [17] = "off hand",
  [18] = "ranged",
}

BS.EQUIP_SLOTS = {
  INVTYPE_HEAD          = 1,
  INVTYPE_NECK          = 2,
  INVTYPE_SHOULDER      = 3,
  INVTYPE_CHEST         = 5,
  INVTYPE_ROBE          = 5,
  INVTYPE_WAIST         = 6,
  INVTYPE_LEGS          = 7,
  INVTYPE_FEET          = 8,
  INVTYPE_WRIST         = 9,
  INVTYPE_HAND          = 10,
  INVTYPE_FINGER        = 11,
  INVTYPE_TRINKET       = 13,
  INVTYPE_CLOAK         = 15,
  INVTYPE_SHIELD        = 17,
  INVTYPE_WEAPONOFFHAND = 17,
  INVTYPE_HOLDABLE      = 17,
  INVTYPE_WEAPON        = 16,
  INVTYPE_2HWEAPON      = 16,
  INVTYPE_WEAPONMAINHAND = 16,
  INVTYPE_RANGED        = 18,
  INVTYPE_RANGEDRIGHT   = 18,
  INVTYPE_THROWN        = 18,
  INVTYPE_RELIC         = 18,
}

BS.WEAPON_EQUIP_LOCS = {
  INVTYPE_WEAPON         = true,
  INVTYPE_2HWEAPON       = true,
  INVTYPE_WEAPONMAINHAND = true,
  INVTYPE_WEAPONOFFHAND  = true,
  INVTYPE_RANGED         = true,
  INVTYPE_RANGEDRIGHT    = true,
  INVTYPE_THROWN         = true,
  INVTYPE_RELIC          = true,
}

local SINGLE_SEARCH_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 15, 16, 17, 18 }
local PAIR_GROUPS = {
  { slots = { 11, 12 }, kind = "finger" },
  { slots = { 13, 14 }, kind = "trinket" },
}
local DEFAULT_BANK_BAGS = { -1, 5, 6, 7, 8, 9, 10, 11 }
local BEAR_FAIL_MSG = "Shift into Bear Form before searching — out-of-form armor would skew the set."

local function num(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function inCombat()
  if type(pkg.InCombat) == "function" then
    local ok, res = pcall(pkg.InCombat)
    if not ok or res then return true end
    return false
  end
  local icl = rawget(_G, "InCombatLockdown")
  if type(icl) == "function" then
    local ok, res = pcall(icl)
    if not ok or res then return true end
  end
  local uac = rawget(_G, "UnitAffectingCombat")
  if type(uac) == "function" then
    local ok, res = pcall(uac, "player")
    if not ok or res then return true end
  end
  return false
end

local function deColour(s)
  return s:gsub("%|c%x%x%x%x%x%x%x%x", "")
    :gsub("%|r(%A)", "%1")
    :gsub("%|r$", "")
    :gsub("%|", "")
end

local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function itemIDFromLink(link)
  if type(link) ~= "string" then return nil end
  return tonumber(link:match("item:(%d+)"))
end

local function itemNameFromLink(link)
  if type(link) ~= "string" then return nil end
  return link:match("%[(.-)%]")
end

--- True when tooltip lines carry a `Unique` or `Unique-Equipped` line.
function BS.IsUniqueEquipped(lines)
  if type(lines) ~= "table" then return false end
  for _, line in ipairs(lines) do
    if type(line) == "string" and not safeIsSecret(line) then
      local plain = trim(deColour(line)):lower()
      if plain:match("^unique$") or plain:match("^unique%-equipped$") then
        return true
      end
    end
  end
  return false
end

--- Probes shapeshift APIs for Bear Form (5) / Dire Bear Form (8), failing closed.
function BS.VerifyBearForm()
  local getFormID = rawget(_G, "GetShapeshiftFormID")
  if type(getFormID) == "function" then
    local ok, formID = pcall(getFormID)
    if not ok or safeIsSecret(formID) then
      return false, BEAR_FAIL_MSG
    end
    if formID ~= nil then
      if formID == 5 then return true, "Bear Form" end
      if formID == 8 then return true, "Dire Bear Form" end
      return false, BEAR_FAIL_MSG
    end
  end

  local getForm = rawget(_G, "GetShapeshiftForm")
  local getFormInfo = rawget(_G, "GetShapeshiftFormInfo")
  if type(getForm) == "function" and type(getFormInfo) == "function" then
    local okIdx, idx = pcall(getForm)
    if okIdx and not safeIsSecret(idx) and type(idx) == "number" and idx > 0 then
      local okInfo, icon, name, active = pcall(getFormInfo, idx)
      if okInfo and active ~= false then
        if type(name) == "string" and not safeIsSecret(name)
          and name:lower():find("bear", 1, true) then
          return true, name
        end
        if type(icon) == "string" and not safeIsSecret(icon)
          and icon:lower():find("bear", 1, true) then
          return true, "Bear Form"
        end
      end
    end
  end

  return false, BEAR_FAIL_MSG
end

-- ── Line helpers for weapon / 2H detection ───────────────────────────────────

local function linesHaveTwoHand(lines)
  if type(lines) ~= "table" then return false end
  for _, line in ipairs(lines) do
    if type(line) == "string" and not safeIsSecret(line) then
      local plain = trim(deColour(line)):lower()
      if plain:match("^two%-hand$") or plain:find("two-hand", 1, true) then
        return true
      end
    end
  end
  return false
end

local function linesHaveWeaponDps(lines)
  if type(lines) ~= "table" then return false end
  for _, line in ipairs(lines) do
    if type(line) == "string" and not safeIsSecret(line) then
      local plain = trim(deColour(line)):lower()
      if plain:find("damage per second", 1, true)
        or plain:match("speed%s+%d") then
        return true
      end
    end
  end
  return false
end

local function linesHaveWandOrThrown(lines)
  if type(lines) ~= "table" then return false end
  for _, line in ipairs(lines) do
    if type(line) == "string" and not safeIsSecret(line) then
      local plain = trim(deColour(line)):lower()
      if plain == "wand" or plain:match("^ranged%s+wand$") or plain:match("%swand$")
        or plain == "thrown" or plain:match("^ranged%s+thrown$") or plain:match("%sthrown$")
        or plain:find("wand damage", 1, true) then
        return true
      end
    end
  end
  return false
end

local function linesHaveWand(lines)
  if type(lines) ~= "table" then return false end
  for _, line in ipairs(lines) do
    if type(line) == "string" and not safeIsSecret(line) then
      local plain = trim(deColour(line)):lower()
      if plain == "wand" or plain:match("^ranged%s+wand$") or plain:match("%swand$")
        or plain:find("wand damage", 1, true) then
        return true
      end
    end
  end
  return false
end

local function linesHaveThrown(lines)
  if type(lines) ~= "table" then return false end
  for _, line in ipairs(lines) do
    if type(line) == "string" and not safeIsSecret(line) then
      local plain = trim(deColour(line)):lower()
      if plain == "thrown"
        or plain:match("^ranged%s+thrown$")
        or plain:match("^thrown%s+thrown$")
        or plain:match("%sthrown$") then
        return true
      end
    end
  end
  return false
end

local function relicSubtypeOf(lines)
  if type(lines) ~= "table" then return nil end
  local sub = nil
  for _, line in ipairs(lines) do
    if type(line) == "string" and not safeIsSecret(line) then
      local plain = trim(deColour(line)):lower()
      if plain == "wand" or plain:match("^ranged%s+wand$") or plain:match("%swand$")
        or plain:find("wand damage", 1, true)
        or plain == "thrown" or plain:match("^ranged%s+thrown$")
        or plain:match("^thrown%s+thrown$") or plain:match("%sthrown$")
        or plain == "bow" or plain:match("^ranged%s+bow$") or plain:match("%sbow$")
        or plain == "crossbow" or plain:match("^ranged%s+crossbow$") or plain:match("%scrossbow$")
        or plain == "gun" or plain:match("^ranged%s+gun$") or plain:match("%sgun$") then
        return nil
      end
      if plain == "libram" or plain:match("^relic%s+libram$") or plain:match("%slibram$") then
        sub = "libram"
      elseif plain == "idol" or plain:match("^relic%s+idol$") or plain:match("%sidol$") then
        sub = "idol"
      elseif plain == "totem" or plain:match("^relic%s+totem$") or plain:match("%stotem$") then
        sub = "totem"
      elseif plain == "relic" or plain:match("^relic%s+relic$") then
        if sub == nil then sub = "generic" end
      end
    end
  end
  return sub
end

local function isRelicItemForClass(raw, class)
  local wantSub = RELIC_SUBTYPE_BY_CLASS[class]
  if wantSub == nil or type(raw) ~= "table" then return false end
  if raw.equipLoc ~= nil and raw.equipLoc ~= "INVTYPE_RELIC" then
    return false
  end
  if linesHaveWand(raw.lines) or linesHaveThrown(raw.lines) or linesHaveWeaponDps(raw.lines) then
    return false
  end
  local sub = relicSubtypeOf(raw.lines)
  if sub == wantSub then
    return true
  end
  if sub == "generic" or (sub == nil and raw.equipLoc == "INVTYPE_RELIC" and raw.lines == nil) then
    return true
  end
  return false
end

local function rangedStatStickFamilyOf(raw)
  if type(raw) ~= "table" then return nil end
  local loc = raw.equipLoc
  if loc ~= nil and loc ~= "INVTYPE_THROWN" and loc ~= "INVTYPE_RANGED" and loc ~= "INVTYPE_RANGEDRIGHT" then
    return nil
  end
  if linesHaveWand(raw.lines) or (type(raw.stats) == "table" and num(raw.stats.WandDps)) then
    return nil
  end
  if relicSubtypeOf(raw.lines) ~= nil then
    return nil
  end
  local lineFamily = nil
  if type(raw.lines) == "table" then
    for _, line in ipairs(raw.lines) do
      if type(line) == "string" and not safeIsSecret(line) then
        local plain = trim(deColour(line)):lower()
        if plain == "thrown"
          or plain:match("^ranged%s+thrown$")
          or plain:match("^thrown%s+thrown$")
          or plain:match("%sthrown$") then
          lineFamily = "thrown"
        elseif plain == "crossbow"
          or plain:match("^ranged%s+crossbow$")
          or plain:match("%scrossbow$") then
          lineFamily = "crossbow"
        elseif plain == "bow"
          or plain:match("^ranged%s+bow$")
          or plain:match("%sbow$") then
          lineFamily = "bow"
        elseif plain == "gun"
          or plain:match("^ranged%s+gun$")
          or plain:match("%sgun$") then
          lineFamily = "gun"
        end
      end
    end
  end
  if loc == "INVTYPE_THROWN" then
    if lineFamily ~= nil and lineFamily ~= "thrown" then
      return nil
    end
    return "thrown"
  elseif loc == "INVTYPE_RANGED" or loc == "INVTYPE_RANGEDRIGHT" then
    if lineFamily == "bow" or lineFamily == "gun" or lineFamily == "crossbow" then
      return lineFamily
    end
    return nil
  end
  return lineFamily
end

local function linesHaveNonWandRanged(lines)
  if type(lines) ~= "table" then return false end
  for _, line in ipairs(lines) do
    if type(line) == "string" and not safeIsSecret(line) then
      local plain = trim(deColour(line)):lower()
      if plain == "thrown" or plain:match("^ranged%s+thrown$") or plain:match("^thrown%s+thrown$") or plain:match("%sthrown$")
        or plain == "bow" or plain:match("^ranged%s+bow$") or plain:match("%sbow$")
        or plain == "crossbow" or plain:match("^ranged%s+crossbow$") or plain:match("%scrossbow$")
        or plain == "gun" or plain:match("^ranged%s+gun$") or plain:match("%sgun$")
        or plain == "relic" or plain == "idol" or plain == "libram" or plain == "totem"
        or plain:match("^relic%s+libram$") or plain:match("^relic%s+idol$") or plain:match("^relic%s+totem$") then
        return true
      end
    end
  end
  return false
end

local function isWandItem(raw)
  if type(raw) ~= "table" then return false end
  local loc = raw.equipLoc
  if loc == "INVTYPE_THROWN" or loc == "INVTYPE_RELIC" then return false end
  if linesHaveNonWandRanged(raw.lines) then return false end
  if linesHaveWand(raw.lines) then return true end
  if type(raw.stats) == "table" and num(raw.stats.WandDps) then return true end
  return false
end

local function linesHaveDagger(lines)
  if type(lines) ~= "table" then return false end
  for _, line in ipairs(lines) do
    if type(line) == "string" and not safeIsSecret(line) then
      local plain = trim(deColour(line)):lower()
      if plain == "dagger"
        or plain:match("^one%-hand%s+dagger$")
        or plain:match("^main hand%s+dagger$")
        or plain:match("^off hand%s+dagger$") then
        return true
      end
    end
  end
  return false
end

-- ── Authority & Scorer Resolution ────────────────────────────────────────────

local function getModels()
  return type(pkg.Models) == "table" and pkg.Models or {}
end

local function authorityOwns(auth, model, spec)
  if type(auth) == "table" and type(auth.owns) == "function" then
    local ok, res = pcall(auth.owns, spec, "chest")
    return ok and res == true
  end
  if auth == nil and type(model) == "table" and type(model.applies) == "function" then
    local ok, res = pcall(model.applies, spec)
    return ok and res == true
  end
  return false
end

local function resolveAuthority(spec)
  local M = getModels()
  if authorityOwns(M.TankAuthority, M.Tank, spec) then return "tank" end
  if authorityOwns(M.HealerAuthority, M.Healer, spec) then return "healer" end
  if authorityOwns(M.CasterAuthority, M.Caster, spec) then return "caster" end
  if authorityOwns(M.PhysicalAuthority, M.Physical, spec) then return "physical" end
  return nil
end

local function resolveTankTotals(spec, totals)
  if type(totals) ~= "table" or totals.secret == true or type(totals.tank) == "table" then
    return totals
  end
  local M = getModels()
  local Tank = M.Tank
  if type(Tank) ~= "table" or type(Tank.ReadTotals) ~= "function" then
    return totals
  end
  local snap = Tank._cachedTank
  if type(snap) ~= "table" then
    local ok, res = pcall(Tank.ReadTotals, spec)
    if ok and type(res) == "table" then snap = res end
  end
  if type(snap) ~= "table" then return totals end
  local copy = {}
  for k, v in pairs(totals) do copy[k] = v end
  copy.tank = snap
  return copy
end

local function resolvePosture(Threat, spec, ctxKey)
  local raw = type(spec) == "table" and spec.tankPosture or nil
  if type(raw) == "string" and type(Threat.postureVerdict) == "function" then
    local ok, probe = pcall(Threat.postureVerdict, raw, 0, 0, ctxKey or "dungeon")
    if ok and type(probe) == "table" and type(probe.posture) == "string" then
      return probe.posture
    end
  end
  return (type(Threat.DEFAULT_POSTURE) == "string") and Threat.DEFAULT_POSTURE or "balanced"
end

-- ── Item Parsing & Per-Item Word-Class Gating (§4, §7) ───────────────────────

local function parseItem(raw, side, isWeaponSlot, isWandSlot)
  if type(raw) ~= "table" then return nil end
  if raw.secret == true then
    return {
      secret = true,
      equipSlot = raw.equipSlot or BS.EQUIP_SLOTS[raw.equipLoc],
      equipLoc = raw.equipLoc,
      link = raw.link,
      name = raw.name,
      id = raw.id or itemIDFromLink(raw.link),
    }
  end

  local V = rawget(_G, "Verdict")
  local stats, sup = nil, raw.sup
  local uniqueEq = raw.uniqueEquipped == true
  local lines = raw.lines

  if type(lines) == "table" then
    if #lines == 0 then
      return {
        unreadable = true,
        equipSlot = raw.equipSlot or BS.EQUIP_SLOTS[raw.equipLoc],
        equipLoc = raw.equipLoc,
        link = raw.link,
        name = raw.name,
        id = raw.id or itemIDFromLink(raw.link),
      }
    end
    if type(V) == "table" and type(V.statTable) == "function" then
      local parseLines = lines
      if isWeaponSlot and type(V.weaponStatLines) == "function" then
        parseLines = V.weaponStatLines(lines)
      end
      local pStats, pSup = V.statTable(parseLines, side, raw.api)
      stats = pStats
      sup = sup or pSup
      if isWeaponSlot and type(stats) == "table" and type(V.weaponNumbers) == "function" then
        local wn = V.weaponNumbers(lines)
        if type(wn) == "table" then
          if isWandSlot then
            local wdps = wn.dps or (type(V.weaponDPS) == "function" and V.weaponDPS(wn) or nil)
            if wdps and stats.WandDps == nil then stats.WandDps = wdps end
          else
            if wn.dps and stats.WeaponDps == nil then stats.WeaponDps = wn.dps end
            if wn.speed and stats.WeaponSpeed == nil then stats.WeaponSpeed = wn.speed end
          end
        end
        if isWandSlot then
          stats.WeaponDps = nil
        end
      end
    elseif type(raw.stats) == "table" then
      stats = raw.stats
    end
    if isWeaponSlot and sup == nil and type(V) == "table" and type(V.weaponOnHit) == "function" then
      for _, line in ipairs(lines) do
        if type(line) == "string" and not safeIsSecret(line) and V.weaponOnHit(line) then
          sup = line
          break
        end
      end
    end
    if not uniqueEq and BS.IsUniqueEquipped(lines) then
      uniqueEq = true
    end
  elseif type(raw.stats) == "table" then
    stats = raw.stats
  else
    return {
      unreadable = (raw.link ~= nil or raw.id ~= nil),
      equipSlot = raw.equipSlot or BS.EQUIP_SLOTS[raw.equipLoc],
      equipLoc = raw.equipLoc,
      link = raw.link,
      name = raw.name,
      id = raw.id or itemIDFromLink(raw.link),
    }
  end

  if isWandSlot and type(stats) == "table" and stats.WeaponDps ~= nil then
    local copy = {}
    for k, v in pairs(stats) do copy[k] = v end
    copy.WeaponDps = nil
    stats = copy
  end

  if type(stats) ~= "table" then
    return {
      unreadable = true,
      equipSlot = raw.equipSlot or BS.EQUIP_SLOTS[raw.equipLoc],
      equipLoc = raw.equipLoc,
      link = raw.link,
      name = raw.name,
      id = raw.id or itemIDFromLink(raw.link),
    }
  end

  local id = raw.id or itemIDFromLink(raw.link)
  local name = raw.name or itemNameFromLink(raw.link)
  if name == nil and type(lines) == "table" and type(lines[1]) == "string" and not safeIsSecret(lines[1]) then
    name = trim(deColour(lines[1]))
  end

  return {
    bag = raw.bag,
    slot = raw.slot,
    equipSlot = raw.equipSlot or BS.EQUIP_SLOTS[raw.equipLoc],
    equipLoc = raw.equipLoc,
    link = raw.link,
    name = name,
    id = id,
    icon = raw.icon,
    lines = lines,
    stats = stats,
    sup = sup,
    uniqueEquipped = uniqueEq,
    canUse = raw.canUse,
  }
end

local function makeWordClassifier(authority, spec, totals, primaryScorer, M)
  local level = 60
  if type(totals) == "table" and num(totals.level) then
    level = totals.level
  elseif type(spec) == "table" and num(spec.level) then
    level = spec.level
  end

  local unmeasuredOrder, unmeasuredIndex = nil, {}
  local prof = nil
  local MODE = BEST_SET_MODE
  local TANK_MODE = BEST_SET_TANK_MODE

  if authority == "physical" then
    local P = M.Physical
    prof = P.profileFor and P.profileFor(spec) or nil
    unmeasuredOrder = P.UNMEASURED_ORDER
  elseif authority == "caster" then
    local C = M.Caster
    prof = C.profileFor and C.profileFor(spec) or nil
    unmeasuredOrder = C.UNMEASURED_ORDER
  elseif authority == "healer" then
    local H = M.Healer
    unmeasuredOrder = H.UNMEASURED_ORDER
  elseif authority == "tank" then
    unmeasuredOrder = M.Tank.UNMEASURED_ORDER
  end

  if type(unmeasuredOrder) == "table" then
    for i, w in ipairs(unmeasuredOrder) do
      unmeasuredIndex[w] = i
    end
  end

  local function sortIgnored(list)
    if #list > 1 then
      table.sort(list, function(a, b)
        local ia, ib = unmeasuredIndex[a], unmeasuredIndex[b]
        if ia == nil and ib == nil then return a < b end
        if ia == nil then return false end
        if ib == nil then return true end
        return ia < ib
      end)
    end
    return list
  end

  local function effectiveValue(stats, word)
    local v = num(stats[word]) and stats[word] or 0
    if authority == "caster" and word == "Healing" then
      local sd = num(stats.SpellDamage) and stats.SpellDamage or 0
      return math.max(0, v - sd)
    elseif authority == "healer" and word == "SpellDamage" then
      local h = num(stats.Healing) and stats.Healing or 0
      return math.max(0, v - h)
    end
    return v
  end

  local spiritUnmeasured = type(primaryScorer) == "table" and primaryScorer.spiritUnmeasured == true
  local function setSpiritUnmeasured(v)
    spiritUnmeasured = (v == true)
  end

  local function classifyWord(word, slotKind)
    local mode = MODE
    if slotKind == "statStick" then
      mode = BEST_SET_STAT_STICK_MODE
    elseif slotKind == "rangedStatStick" or slotKind == "thrownStatStick" then
      mode = BEST_SET_RANGED_STAT_STICK_MODE
    elseif slotKind == "modeled" then
      mode = BEST_SET_MODELED_MODE
    elseif slotKind == "modeledOH" then
      mode = BEST_SET_MODELED_OH_MODE
    elseif slotKind == "wand" then
      mode = BEST_SET_WAND_MODE
    end
    if authority == "physical" then
      return M.Physical.wordClass(word, prof, mode)
    elseif authority == "caster" then
      return M.Caster.wordClass(word, prof, mode)
    elseif authority == "healer" then
      if word == "Spirit" and spiritUnmeasured then
        return "unmeasured"
      end
      return M.Healer.wordClass(word, mode)
    elseif authority == "tank" then
      local tMode = TANK_MODE
      local thMode = nil
      if slotKind == "modeled" then
        tMode = BEST_SET_TANK_MODELED_MODE
        thMode = BEST_SET_THREAT_MODELED_MODE
      elseif slotKind == "rangedStatStick" or slotKind == "thrownStatStick" then
        tMode = BEST_SET_TANK_RANGED_STAT_STICK_MODE
        thMode = BEST_SET_THREAT_RANGED_STAT_STICK_MODE
      end
      local sCls = M.Tank.wordClass(word, spec, level, tMode)
      if sCls == nil then return "refused" end
      local tCls = M.Threat.wordClass(word, level, spec, thMode)
      if tCls == "refused" then return "refused" end
      if sCls == "unmeasured" and tCls ~= "priced" then
        return "unmeasured"
      end
      if sCls == "priced" or tCls == "priced" then
        return "priced"
      end
      return "zero"
    end
    return "refused"
  end

  local function inspectItem(stats, slotKind)
    local unmeasured = {}
    for w, rawVal in pairs(stats) do
      if type(w) == "string" and num(rawVal) and rawVal ~= 0 then
        local eff = effectiveValue(stats, w)
        if eff ~= 0 then
          local cls = classifyWord(w, slotKind)
          if cls == "refused" or cls == nil then
            return false, w, unmeasured
          elseif cls == "unmeasured" then
            unmeasured[w] = eff
          end
        end
      end
    end
    return true, nil, unmeasured
  end

  local function swapIgnoredWords(candStats, wornStats, slotKind)
    local out, seen = {}, {}
    for _, side in ipairs({ candStats, wornStats }) do
      if type(side) == "table" then
        for w, rawVal in pairs(side) do
          if type(w) == "string" and not seen[w] and num(rawVal) then
            seen[w] = true
            local cv = effectiveValue(candStats or {}, w)
            local ev = effectiveValue(wornStats or {}, w)
            if cv ~= ev and classifyWord(w, slotKind) == "unmeasured" then
              out[#out + 1] = w
            end
          end
        end
      end
    end
    return sortIgnored(out)
  end

  return {
    inspectItem = inspectItem,
    swapIgnoredWords = swapIgnoredWords,
    sortIgnored = sortIgnored,
    setSpiritUnmeasured = setSpiritUnmeasured,
  }
end

-- ── Delta & Dominance Helpers ────────────────────────────────────────────────

local STAT_STICK_SKIP_WORDS = {
  WeaponDps = true,
  WeaponSpeed = true,
  RangedDps = true,
}

-- Dec 24, 2026: the Ret armoured skip of SpellPower/HolyPower/SpellDamage is
-- retired. The Physical model now prices Ret's spell component on armour pairs
-- (SoR + JoR + Holy Strike, Champion of the Light), so an armour spell-power
-- move is a real physical-DPS move and must count in the set search, exactly
-- as the verdict counts it. Leaving the skip would make BestSet blind to a gain
-- the Upgrades tab calls an upgrade.
local function buildPricedVec(stats, pricedList, isStatStickWeapon, isWand)
  local vec = {}
  if type(stats) ~= "table" then return vec end
  for _, w in ipairs(pricedList) do
    if not (isStatStickWeapon and STAT_STICK_SKIP_WORDS[w])
      and not (w == "WandDps" and not isWand) then
      local v = stats[w]
      if num(v) and v ~= 0 then vec[w] = v end
    end
  end
  return vec
end

local function diffPriced(candVec, wornVec, pricedList)
  local d = {}
  for _, w in ipairs(pricedList) do
    local dv = (candVec[w] or 0) - (wornVec[w] or 0)
    if dv ~= 0 then d[w] = dv end
  end
  return d
end

local function addDelta(base, delta)
  local out = {}
  for k, v in pairs(base) do
    if k ~= "_weaponCfg" then out[k] = v end
  end
  for k, v in pairs(delta) do
    if k ~= "_weaponCfg" then
      local nv = (out[k] or 0) + v
      if nv ~= 0 then out[k] = nv else out[k] = nil end
    end
  end
  if base._weaponCfg ~= nil then
    out._weaponCfg = base._weaponCfg
  end
  return out
end

local function subDelta(base, delta)
  local out = {}
  for k, v in pairs(base) do
    if k ~= "_weaponCfg" then out[k] = v end
  end
  for k, v in pairs(delta) do
    if k ~= "_weaponCfg" then
      local nv = (out[k] or 0) - v
      if nv ~= 0 then out[k] = nv else out[k] = nil end
    end
  end
  if base._weaponCfg ~= nil then
    out._weaponCfg = base._weaponCfg
  end
  return out
end

local function dominatesSingle(a, b, pricedList)
  -- Never let a Unique-Equipped item dominate a non-unique item or a different Unique-Equipped ID.
  if a.uniqueEquipped then
    if not b.uniqueEquipped or a.id == nil or a.id ~= b.id then
      return false
    end
  end
  if (a.isShield == true) ~= (b.isShield == true) then
    return false
  end
  local strictlyBetter = false
  for _, w in ipairs(pricedList) do
    local av = a.pricedVec[w] or 0
    local bv = b.pricedVec[w] or 0
    if w == "WeaponSpeed" then
      if av ~= bv then return false end
    else
      if av < bv then return false end
      if av > bv then strictlyBetter = true end
    end
  end
  return strictlyBetter
end

local function pruneSingleCandidates(cands, pricedList)
  local kept = {}
  for i = 1, #cands do
    local b = cands[i]
    local dominated = false
    for j = 1, #cands do
      if i ~= j and dominatesSingle(cands[j], b, pricedList) then
        dominated = true
        break
      end
    end
    if not dominated then
      kept[#kept + 1] = b
    end
  end
  return kept
end

local function uniqueIDsMatchSubset(subMap, supMap)
  for id in pairs(subMap) do
    if not supMap[id] then return false end
  end
  return true
end

local function dominatesPairOption(a, b, pricedList)
  if not uniqueIDsMatchSubset(a.uniqueIDs, b.uniqueIDs) then
    return false
  end
  local strictlyBetter = false
  for _, w in ipairs(pricedList) do
    local av = a.combinedVec[w] or 0
    local bv = b.combinedVec[w] or 0
    if w == "WeaponSpeed" then
      if av ~= bv then return false end
    else
      if av < bv then return false end
      if av > bv then strictlyBetter = true end
    end
  end
  return strictlyBetter and a.swapCount <= b.swapCount
end

local function prefilterPairCandidates(cands, pricedList, maxKeep)
  if #cands <= maxKeep then return cands end
  local remaining = {}
  for i = 1, #cands do remaining[i] = cands[i] end
  local picked = {}
  local pickedSet = {}

  -- Two Pareto peels preserve (best, second-best) pairs
  for _ = 1, 2 do
    local layer = {}
    local nextRem = {}
    for i = 1, #remaining do
      local b = remaining[i]
      local dom = false
      for j = 1, #remaining do
        if i ~= j and dominatesSingle(remaining[j], b, pricedList) then
          dom = true
          break
        end
      end
      if dom then
        nextRem[#nextRem + 1] = b
      else
        layer[#layer + 1] = b
      end
    end
    for _, item in ipairs(layer) do
      if not pickedSet[item] then
        pickedSet[item] = true
        picked[#picked + 1] = item
      end
    end
    remaining = nextRem
    if #remaining == 0 then break end
  end

  -- Also guarantee top-2 per priced axis
  for _, w in ipairs(pricedList) do
    local sorted = {}
    for i = 1, #cands do sorted[i] = cands[i] end
    table.sort(sorted, function(x, y)
      local vx, vy = x.pricedVec[w] or 0, y.pricedVec[w] or 0
      if vx ~= vy then return vx > vy end
      return (x.id or 0) < (y.id or 0)
    end)
    for k = 1, math.min(2, #sorted) do
      local item = sorted[k]
      if (item.pricedVec[w] or 0) > 0 and not pickedSet[item] then
        pickedSet[item] = true
        picked[#picked + 1] = item
      end
    end
  end

  return picked
end

local function prunePairOptions(options, pricedList)
  local baseline = options[1] -- always worn+worn
  local nonBaseline = {}
  for i = 2, #options do
    nonBaseline[#nonBaseline + 1] = options[i]
  end
  local pareto = {}
  local paretoSet = {}
  for i = 1, #nonBaseline do
    local b = nonBaseline[i]
    local dom = false
    for j = 1, #nonBaseline do
      if i ~= j and dominatesPairOption(nonBaseline[j], b, pricedList) then
        dom = true
        break
      end
    end
    if not dom then
      pareto[#pareto + 1] = b
      paretoSet[b] = true
    end
  end

  -- Top-2 per priced axis among pair options
  for _, w in ipairs(pricedList) do
    local sorted = {}
    for i = 1, #nonBaseline do sorted[i] = nonBaseline[i] end
    table.sort(sorted, function(x, y)
      local vx, vy = x.combinedVec[w] or 0, y.combinedVec[w] or 0
      if vx ~= vy then return vx > vy end
      if x.swapCount ~= y.swapCount then return x.swapCount < y.swapCount end
      return x.key < y.key
    end)
    for k = 1, math.min(2, #sorted) do
      local opt = sorted[k]
      if (opt.combinedVec[w] or 0) > 0 and not paretoSet[opt] then
        paretoSet[opt] = true
        pareto[#pareto + 1] = opt
      end
    end
  end

  local out = { baseline }
  for i = 1, #pareto do out[#out + 1] = pareto[i] end
  return out
end

-- ── Beam Diversity Pruning (K = 16, §5) ──────────────────────────────────────

local function betterState(a, b, primaryField)
  local sa, sb = a[primaryField], b[primaryField]
  if math.abs(sa - sb) > 1e-12 then
    return sa > sb
  end
  if a.swapCount ~= b.swapCount then
    return a.swapCount < b.swapCount
  end
  return a.swapKey < b.swapKey
end

local function extractTankFrontier(states)
  local n = #states
  if n == 0 then return {}, {} end
  if n == 1 then return { states[1] }, {} end

  local order = {}
  for i = 1, n do order[i] = states[i] end
  table.sort(order, function(a, b)
    if a.M_surv ~= b.M_surv then return a.M_surv > b.M_surv end
    if a.M_threat ~= b.M_threat then return a.M_threat > b.M_threat end
    if a.swapCount ~= b.swapCount then return a.swapCount < b.swapCount end
    return a.swapKey < b.swapKey
  end)

  local frontier = {}
  local nonFrontier = {}
  local eps = 1e-12
  local maxThreatStrict = -math.huge
  local lo = 1
  local hi = 1

  -- Two-pointer sweep over the descending M_surv order.
  -- `lo` maintains the max M_threat among states with M_surv > b.M_surv + eps.
  -- For the narrow band where |a.M_surv - b.M_surv| <= eps, exact-equal M_surv
  -- runs are resolved in O(1) using the previous item's running best; any
  -- epsilon-neighbor check stays exact against the original O(N^2) predicate.
  local runStart = 1
  local runMaxThreat = -math.huge
  local runBestSwap = math.huge
  local runBestKey = ""

  for i = 1, n do
    local b = order[i]
    while lo < i and order[lo].M_surv > b.M_surv + eps do
      if order[lo].M_threat > maxThreatStrict then
        maxThreatStrict = order[lo].M_threat
      end
      lo = lo + 1
    end
    while hi < n and order[hi + 1].M_surv >= b.M_surv - eps do
      hi = hi + 1
    end

    if i == 1 or b.M_surv ~= order[i - 1].M_surv then
      runStart = i
      runMaxThreat = -math.huge
      runBestSwap = math.huge
      runBestKey = ""
    end

    local dominated = false
    if maxThreatStrict >= b.M_threat - eps then
      dominated = true
    elseif runStart < i then
      if runMaxThreat > b.M_threat + eps then
        dominated = true
      elseif runMaxThreat >= b.M_threat - eps then
        if runBestSwap < b.swapCount or (runBestSwap == b.swapCount and runBestKey < b.swapKey) then
          dominated = true
        end
      end
    end

    -- Check remaining states in the |a.M_surv - b.M_surv| <= eps band whose
    -- exact M_surv differs from b.M_surv by a nonzero amount <= eps, or that
    -- sit later in the sorted order (j > i) with equal M_surv and M_threat
    -- within eps (where a better tie-breaker can still dominate b).
    if not dominated then
      for j = lo, hi do
        if j ~= i then
          local a = order[j]
          if a.M_surv ~= b.M_surv or j > i then
            if a.M_threat >= b.M_threat - eps then
              local gtSurv = a.M_surv > b.M_surv + eps
              local gtThreat = a.M_threat > b.M_threat + eps
              if gtSurv or gtThreat or a.swapCount < b.swapCount
                or (a.swapCount == b.swapCount and a.swapKey < b.swapKey) then
                dominated = true
                break
              end
            end
          end
        end
      end
    end

    if b.M_threat > runMaxThreat + eps then
      runMaxThreat = b.M_threat
      runBestSwap = b.swapCount
      runBestKey = b.swapKey
    elseif b.M_threat >= runMaxThreat - eps then
      if b.M_threat > runMaxThreat then runMaxThreat = b.M_threat end
      if b.swapCount < runBestSwap or (b.swapCount == runBestSwap and b.swapKey < runBestKey) then
        runBestSwap = b.swapCount
        runBestKey = b.swapKey
      end
    end

    if dominated then
      nonFrontier[#nonFrontier + 1] = b
    else
      frontier[#frontier + 1] = b
    end
  end
  return frontier, nonFrontier
end

local function selectTankBeam(candidates, K, posture)
  if #candidates <= K then return candidates end
  local primaryField = (posture == "threat-first") and "M_threat" or "M_surv"
  local frontier, nonFrontier = extractTankFrontier(candidates)

  local picked = {}
  local pickedSet = {}
  local function addState(st)
    if #picked >= K or pickedSet[st] then return false end
    pickedSet[st] = true
    picked[#picked + 1] = st
    return true
  end

  local function sortedCopy(list, cmp)
    local copy = {}
    for i = 1, #list do copy[i] = list[i] end
    table.sort(copy, cmp)
    return copy
  end

  -- 4 slots to defense-cap split: top 2 crit-capped (critTakenPct == 0) + top 2 uncapped (> 0)
  local function pickCapBucket(cappedWant, limit)
    local count = 0
    for _, pool in ipairs({ frontier, nonFrontier }) do
      local bucket = {}
      for _, st in ipairs(pool) do
        local capped = st.meta_surv and st.meta_surv.critTakenPct == 0
        if capped == cappedWant and not pickedSet[st] then
          bucket[#bucket + 1] = st
        end
      end
      table.sort(bucket, function(a, b) return betterState(a, b, primaryField) end)
      for _, st in ipairs(bucket) do
        if count >= limit or #picked >= K then break end
        if addState(st) then count = count + 1 end
      end
      if count >= limit or #picked >= K then break end
    end
  end

  local capQuota = (K >= 16) and 2 or math.max(1, math.floor(K / 8))
  pickCapBucket(true, capQuota)
  pickCapBucket(false, capQuota)

  -- Up to 12 spread across frontier (max M_surv, max M_threat, and quantile picks between)
  if #picked < K and #frontier > 0 then
    local bySurv = sortedCopy(frontier, function(a, b) return betterState(a, b, "M_surv") end)
    local byThreat = sortedCopy(frontier, function(a, b) return betterState(a, b, "M_threat") end)
    addState(bySurv[1])
    addState(byThreat[1])

    local targetFrontierTotal = math.min(K, #frontier + #picked)
    local n = #bySurv
    if n > 2 and #picked < targetFrontierTotal then
      local remainingSlots = targetFrontierTotal - #picked
      for slotIdx = 1, remainingSlots do
        local qIdx = math.floor(1 + (slotIdx * (n - 1)) / (remainingSlots + 1) + 0.5)
        if qIdx < 1 then qIdx = 1 elseif qIdx > n then qIdx = n end
        addState(bySurv[qIdx])
      end
      for _, st in ipairs(bySurv) do
        if #picked >= targetFrontierTotal then break end
        addState(st)
      end
    end
  end

  -- Backfill from remaining frontier, then nonFrontier by primary axis
  for _, pool in ipairs({ frontier, nonFrontier }) do
    if #picked >= K then break end
    local sorted = sortedCopy(pool, function(a, b) return betterState(a, b, primaryField) end)
    for _, st in ipairs(sorted) do
      if #picked >= K then break end
      addState(st)
    end
  end

  return picked
end

local function selectBucketedBeam(candidates, K, authority, isRanged)
  if #candidates <= K then return candidates end
  local picked = {}
  local pickedSet = {}

  local function addBucket(list, limit, scoreFn)
    if limit <= 0 or #picked >= K then return end
    local copy = {}
    for i = 1, #list do
      if not pickedSet[list[i]] then copy[#copy + 1] = list[i] end
    end
    table.sort(copy, function(a, b)
      local sa, sb = scoreFn(a), scoreFn(b)
      if math.abs(sa - sb) > 1e-12 then return sa > sb end
      if a.swapCount ~= b.swapCount then return a.swapCount < b.swapCount end
      return a.swapKey < b.swapKey
    end)
    local added = 0
    for _, st in ipairs(copy) do
      if added >= limit or #picked >= K then break end
      pickedSet[st] = true
      picked[#picked + 1] = st
      added = added + 1
    end
  end

  local function scale(q)
    if K == 16 then return q end
    return math.max(1, math.floor(q * K / 16 + 0.5))
  end

  local function filter(pred)
    local out = {}
    for i = 1, #candidates do
      if pred(candidates[i]) then out[#out + 1] = candidates[i] end
    end
    return out
  end

  if authority == "healer" then
    local manaBound = filter(function(st)
      local m = st.meta
      return m and m.cTime > 0 and (m.cMana / m.cTime) < 0.92
    end)
    local ridge = filter(function(st)
      local m = st.meta
      if not m or m.cTime <= 0 then return false end
      local r = m.cMana / m.cTime
      return r >= 0.92 and r <= 1.08
    end)
    local timeBound = filter(function(st)
      local m = st.meta
      return m and m.cTime > 0 and (m.cMana / m.cTime) > 1.08
    end)
    addBucket(manaBound, scale(4), function(st) return st.M end)
    addBucket(ridge, scale(3), function(st) return st.M end)
    addBucket(ridge, scale(3), function(st)
      local m = st.meta
      return m.healTerm * m.critTerm * math.max(m.cTime, m.cMana)
    end)
    addBucket(timeBound, scale(4), function(st) return st.M end)
    addBucket(candidates, K - #picked, function(st) return st.M end)
  elseif authority == "caster" then
    local capped = filter(function(st) return st.meta and st.meta.missPct == 0 end)
    local under  = filter(function(st) return st.meta and st.meta.missPct > 0 and st.meta.hitTerm > 0 end)
    addBucket(candidates, scale(6), function(st) return st.M end)
    addBucket(capped, scale(5), function(st) return st.M end)
    addBucket(under, scale(5), function(st) return st.M / st.meta.hitTerm end)
    addBucket(candidates, K - #picked, function(st) return st.M end)
  elseif authority == "physical" then
    local globalQ = isRanged and scale(9) or scale(6)
    local hitCap = filter(function(st) return st.meta and st.meta.yellowMiss == 0 end)
    local expCap = filter(function(st) return (not isRanged) and st.meta and st.meta.dodgePct == 0 end)
    local under  = filter(function(st)
      local m = st.meta
      return m and (m.yellowMiss > 0 or ((not isRanged) and m.dodgePct > 0))
    end)
    addBucket(candidates, globalQ, function(st) return st.M end)
    addBucket(hitCap, scale(4), function(st) return st.M end)
    if not isRanged then
      addBucket(expCap, scale(3), function(st) return st.M end)
    end
    addBucket(under, scale(3), function(st)
      local m = st.meta
      return m.baseDps * m.mCrit * m.mHaste
    end)
    addBucket(candidates, K - #picked, function(st) return st.M end)
  end

  return picked
end

-- ── Stage Construction ───────────────────────────────────────────────────────

local function buildEmptyWorn(slot)
  return {
    equipSlot = slot,
    stats = {},
    pricedVec = {},
    isEmpty = true,
  }
end

local function makeSingleStage(slot, wornItem, bagCands, pricedList)
  local wItem = wornItem or buildEmptyWorn(slot)
  local wVec = wItem.pricedVec or {}
  local options = {
    {
      key = tostring(slot) .. ":worn",
      swaps = {},
      swapCount = 0,
      delta = {},
      uniqueIDs = (wItem.uniqueEquipped and wItem.id) and { [wItem.id] = true } or {},
      bagKeys = {},
      isWornOnly = true,
    },
  }
  for _, cand in ipairs(bagCands) do
    local delta = diffPriced(cand.pricedVec, wVec, pricedList)
    local uids = (cand.uniqueEquipped and cand.id) and { [cand.id] = true } or {}
    options[#options + 1] = {
      key = tostring(slot) .. ":" .. cand.bagKey,
      swaps = { { equipSlot = slot, cand = cand, worn = wornItem, delta = delta } },
      swapCount = 1,
      delta = delta,
      uniqueIDs = uids,
      bagKeys = { [cand.bagKey] = true },
    }
  end
  return { kind = "single", slots = { slot }, options = options }
end

local function makePairStage(s1, s2, worn1, worn2, bagCands, pricedList)
  local w1 = worn1 or buildEmptyWorn(s1)
  local w2 = worn2 or buildEmptyWorn(s2)
  local w1Vec = w1.pricedVec or {}
  local w2Vec = w2.pricedVec or {}
  local wornComb = {}
  for _, w in ipairs(pricedList) do
    local s = (w1Vec[w] or 0) + (w2Vec[w] or 0)
    if s ~= 0 then wornComb[w] = s end
  end

  local preCands = prefilterPairCandidates(bagCands, pricedList, 14)

  local baselineUIDs = {}
  if w1.uniqueEquipped and w1.id then baselineUIDs[w1.id] = true end
  if w2.uniqueEquipped and w2.id then baselineUIDs[w2.id] = true end

  local options = {
    {
      key = tostring(s1) .. ":worn|" .. tostring(s2) .. ":worn",
      swaps = {},
      swapCount = 0,
      delta = {},
      combinedVec = wornComb,
      uniqueIDs = baselineUIDs,
      bagKeys = {},
      isWornOnly = true,
    },
  }

  local function addPairOpt(cand1, cand2)
    local item1 = cand1 or w1
    local item2 = cand2 or w2
    if item1.uniqueEquipped and item2.uniqueEquipped and item1.id ~= nil and item1.id == item2.id then
      return
    end
    local uids = {}
    if item1.uniqueEquipped and item1.id then uids[item1.id] = true end
    if item2.uniqueEquipped and item2.id then uids[item2.id] = true end

    local bagKeys = {}
    local swaps = {}
    local parts = {}
    if cand1 then
      bagKeys[cand1.bagKey] = true
      local d1 = diffPriced(cand1.pricedVec, w1Vec, pricedList)
      swaps[#swaps + 1] = { equipSlot = s1, cand = cand1, worn = worn1, delta = d1 }
      parts[#parts + 1] = tostring(s1) .. ":" .. cand1.bagKey
    else
      parts[#parts + 1] = tostring(s1) .. ":worn"
    end
    if cand2 then
      bagKeys[cand2.bagKey] = true
      local d2 = diffPriced(cand2.pricedVec, w2Vec, pricedList)
      swaps[#swaps + 1] = { equipSlot = s2, cand = cand2, worn = worn2, delta = d2 }
      parts[#parts + 1] = tostring(s2) .. ":" .. cand2.bagKey
    else
      parts[#parts + 1] = tostring(s2) .. ":worn"
    end

    local combVec, delta = {}, {}
    for _, w in ipairs(pricedList) do
      local c = (item1.pricedVec[w] or 0) + (item2.pricedVec[w] or 0)
      if c ~= 0 then combVec[w] = c end
      local d = c - (wornComb[w] or 0)
      if d ~= 0 then delta[w] = d end
    end

    options[#options + 1] = {
      key = table.concat(parts, "|"),
      swaps = swaps,
      swapCount = #swaps,
      delta = delta,
      combinedVec = combVec,
      uniqueIDs = uids,
      bagKeys = bagKeys,
    }
  end

  -- 1-swap into s1, 1-swap into s2
  for i = 1, #preCands do
    addPairOpt(preCands[i], nil)
    -- Only emit (nil, preCands[i]) separately when worn1 ~= worn2
    if worn1 ~= nil or worn2 ~= nil then
      addPairOpt(nil, preCands[i])
    end
  end

  -- 2-swap pairs (distinct physical bag items i < j)
  for i = 1, #preCands do
    for j = i + 1, #preCands do
      addPairOpt(preCands[i], preCands[j])
    end
  end

  if #options > 24 then
    options = prunePairOptions(options, pricedList)
  end

  return { kind = "pair", slots = { s1, s2 }, options = options }
end

-- Dual-wield pair stage (A7(d) Phase 0 Hunter melee stat sticks): enforces
-- MH/OH equipLoc legality (INVTYPE_WEAPONMAINHAND -> slot 16 only,
-- INVTYPE_WEAPONOFFHAND -> slot 17 only, INVTYPE_WEAPON -> either), distinct
-- bagKey across slots 16 & 17, and Unique-Equipped across both hands.
local function makeDualWieldPairStage(s1, s2, worn1, worn2, bagCands, pricedList)
  local w1 = worn1 or { pricedVec = {} }
  local w2 = worn2 or { pricedVec = {} }
  local w1Vec = w1.pricedVec or {}
  local w2Vec = w2.pricedVec or {}
  local wornComb = {}
  for _, w in ipairs(pricedList) do
    local s = (w1Vec[w] or 0) + (w2Vec[w] or 0)
    if s ~= 0 then wornComb[w] = s end
  end

  local function canMH(item)
    return item.equipLoc == "INVTYPE_WEAPON" or item.equipLoc == "INVTYPE_WEAPONMAINHAND"
  end
  local function canOH(item)
    return item.equipLoc == "INVTYPE_WEAPON" or item.equipLoc == "INVTYPE_WEAPONOFFHAND"
  end

  local preCands = prefilterPairCandidates(bagCands, pricedList, 14)

  local baselineUIDs = {}
  if w1.uniqueEquipped and w1.id then baselineUIDs[w1.id] = true end
  if w2.uniqueEquipped and w2.id then baselineUIDs[w2.id] = true end

  local options = {
    {
      key = tostring(s1) .. ":worn|" .. tostring(s2) .. ":worn",
      swaps = {},
      swapCount = 0,
      delta = {},
      combinedVec = wornComb,
      uniqueIDs = baselineUIDs,
      bagKeys = {},
      isWornOnly = true,
    },
  }

  local function addPairOpt(cand1, cand2)
    if cand1 and not canMH(cand1) then return end
    if cand2 and not canOH(cand2) then return end
    if cand1 and cand2 and cand1.bagKey == cand2.bagKey then return end
    local item1 = cand1 or w1
    local item2 = cand2 or w2
    if item1.uniqueEquipped and item2.uniqueEquipped and item1.id ~= nil and item1.id == item2.id then
      return
    end
    local uids = {}
    if item1.uniqueEquipped and item1.id then uids[item1.id] = true end
    if item2.uniqueEquipped and item2.id then uids[item2.id] = true end

    local bagKeys = {}
    local swaps = {}
    local parts = {}
    if cand1 then
      bagKeys[cand1.bagKey] = true
      local d1 = diffPriced(cand1.pricedVec, w1Vec, pricedList)
      swaps[#swaps + 1] = { equipSlot = s1, cand = cand1, worn = worn1, delta = d1 }
      parts[#parts + 1] = tostring(s1) .. ":" .. cand1.bagKey
    else
      parts[#parts + 1] = tostring(s1) .. ":worn"
    end
    if cand2 then
      bagKeys[cand2.bagKey] = true
      local d2 = diffPriced(cand2.pricedVec, w2Vec, pricedList)
      swaps[#swaps + 1] = { equipSlot = s2, cand = cand2, worn = worn2, delta = d2 }
      parts[#parts + 1] = tostring(s2) .. ":" .. cand2.bagKey
    else
      parts[#parts + 1] = tostring(s2) .. ":worn"
    end

    local combVec, delta = {}, {}
    for _, w in ipairs(pricedList) do
      local c = (item1.pricedVec[w] or 0) + (item2.pricedVec[w] or 0)
      if c ~= 0 then combVec[w] = c end
      local d = c - (wornComb[w] or 0)
      if d ~= 0 then delta[w] = d end
    end

    options[#options + 1] = {
      key = table.concat(parts, "|"),
      swaps = swaps,
      swapCount = #swaps,
      delta = delta,
      combinedVec = combVec,
      uniqueIDs = uids,
      bagKeys = bagKeys,
    }
  end

  for i = 1, #preCands do
    addPairOpt(preCands[i], nil)
    addPairOpt(nil, preCands[i])
  end
  for i = 1, #preCands do
    for j = 1, #preCands do
      if i ~= j then
        addPairOpt(preCands[i], preCands[j])
      end
    end
  end

  if #options > 24 then
    options = prunePairOptions(options, pricedList)
  end

  return { kind = "pair", slots = { s1, s2 }, options = options }
end

-- Cross-config & DW weapon bundle stage (A7(d) Phase 2): jointly searches
-- (16, 17) across 2H vs (1H + Holdable/Shield/OH-weapon) with equipLoc legality,
-- distinct bagKey, Unique-Equipped across hands, and non-numeric weaponCfg
-- propagation for modeled physical DPS specs.
local function dominatesWeaponCand(a, b, pricedList, isPhysical)
  if a.uniqueEquipped then
    if not b.uniqueEquipped or a.id == nil or a.id ~= b.id then
      return false
    end
  end
  local strictlyBetter = false
  if isPhysical then
    local as = a.stats and a.stats.WeaponSpeed or 0
    local bs = b.stats and b.stats.WeaponSpeed or 0
    if as ~= bs then return false end
    if (a.isDagger == true) ~= (b.isDagger == true) then return false end
    local ad = a.stats and a.stats.WeaponDps or 0
    local bd = b.stats and b.stats.WeaponDps or 0
    if ad < bd then return false end
    if ad > bd then strictlyBetter = true end
  end
  for _, w in ipairs(pricedList) do
    local av = a.pricedVec[w] or 0
    local bv = b.pricedVec[w] or 0
    if w == "WeaponSpeed" then
      if av ~= bv then return false end
    else
      if av < bv then return false end
      if av > bv then strictlyBetter = true end
    end
  end
  return strictlyBetter
end

local function prefilterWeaponPool(cands, pricedList, maxKeep, isPhysical)
  if #cands <= maxKeep then return cands end
  if not isPhysical then
    return prefilterPairCandidates(cands, pricedList, maxKeep)
  end
  local remaining = {}
  for i = 1, #cands do remaining[i] = cands[i] end
  local picked = {}
  local pickedSet = {}
  for _ = 1, 2 do
    local layer = {}
    local nextRem = {}
    for i = 1, #remaining do
      local b = remaining[i]
      local dom = false
      for j = 1, #remaining do
        if i ~= j and dominatesWeaponCand(remaining[j], b, pricedList, true) then
          dom = true
          break
        end
      end
      if dom then
        nextRem[#nextRem + 1] = b
      else
        layer[#layer + 1] = b
      end
    end
    for _, item in ipairs(layer) do
      if not pickedSet[item] then
        pickedSet[item] = true
        picked[#picked + 1] = item
      end
    end
    remaining = nextRem
    if #remaining == 0 then break end
  end
  local byDps = {}
  for i = 1, #cands do byDps[i] = cands[i] end
  table.sort(byDps, function(x, y)
    local dx = (x.stats and x.stats.WeaponDps) or 0
    local dy = (y.stats and y.stats.WeaponDps) or 0
    if dx ~= dy then return dx > dy end
    return (x.id or 0) < (y.id or 0)
  end)
  for k = 1, math.min(3, #byDps) do
    local item = byDps[k]
    if not pickedSet[item] then
      pickedSet[item] = true
      picked[#picked + 1] = item
    end
  end
  for _, w in ipairs(pricedList) do
    local sorted = {}
    for i = 1, #cands do sorted[i] = cands[i] end
    table.sort(sorted, function(x, y)
      local vx, vy = x.pricedVec[w] or 0, y.pricedVec[w] or 0
      if vx ~= vy then return vx > vy end
      return (x.id or 0) < (y.id or 0)
    end)
    for k = 1, math.min(2, #sorted) do
      local item = sorted[k]
      if (item.pricedVec[w] or 0) > 0 and not pickedSet[item] then
        pickedSet[item] = true
        picked[#picked + 1] = item
      end
    end
  end
  return picked
end

local function weaponCfgsCompatibleForDom(wa, wb)
  if wa == nil and wb == nil then return true end
  if wa == nil or wb == nil then return false end
  if (wa.is2H == true) ~= (wb.is2H == true) then return false end
  if (wa.isDagger == true) ~= (wb.isDagger == true) then return false end
  if (wa.hasOH == true) ~= (wb.hasOH == true) then return false end
  if (wa.activeDW == true) ~= (wb.activeDW == true) then return false end
  if (wa.ohIsShield == true) ~= (wb.ohIsShield == true) then return false end
  if wa.mhDps ~= wb.mhDps or wa.mhSpeed ~= wb.mhSpeed then return false end
  if wa.ohDps ~= wb.ohDps or wa.ohSpeed ~= wb.ohSpeed then return false end
  return true
end

local function dominatesBundleOption(a, b, pricedList)
  if not weaponCfgsCompatibleForDom(a.weaponCfg, b.weaponCfg) then
    return false
  end
  return dominatesPairOption(a, b, pricedList)
end

local function pruneBundleOptions(options, pricedList)
  local baseline = options[1]
  local nonBaseline = {}
  for i = 2, #options do
    nonBaseline[#nonBaseline + 1] = options[i]
  end
  local pareto = {}
  local paretoSet = {}
  for i = 1, #nonBaseline do
    local b = nonBaseline[i]
    local dom = false
    for j = 1, #nonBaseline do
      if i ~= j and dominatesBundleOption(nonBaseline[j], b, pricedList) then
        dom = true
        break
      end
    end
    if not dom then
      pareto[#pareto + 1] = b
      paretoSet[b] = true
    end
  end
  for _, w in ipairs(pricedList) do
    local sorted = {}
    for i = 1, #nonBaseline do sorted[i] = nonBaseline[i] end
    table.sort(sorted, function(x, y)
      local vx, vy = x.combinedVec[w] or 0, y.combinedVec[w] or 0
      if vx ~= vy then return vx > vy end
      if x.swapCount ~= y.swapCount then return x.swapCount < y.swapCount end
      return x.key < y.key
    end)
    for k = 1, math.min(2, #sorted) do
      local opt = sorted[k]
      if (opt.combinedVec[w] or 0) > 0 and not paretoSet[opt] then
        paretoSet[opt] = true
        pareto[#pareto + 1] = opt
      end
    end
  end
  for _, dpsField in ipairs({ "mhDps", "ohDps" }) do
    local sorted = {}
    for i = 1, #nonBaseline do
      if nonBaseline[i].weaponCfg and num(nonBaseline[i].weaponCfg[dpsField]) then
        sorted[#sorted + 1] = nonBaseline[i]
      end
    end
    if #sorted > 0 then
      table.sort(sorted, function(x, y)
        local vx, vy = x.weaponCfg[dpsField] or 0, y.weaponCfg[dpsField] or 0
        if vx ~= vy then return vx > vy end
        if x.swapCount ~= y.swapCount then return x.swapCount < y.swapCount end
        return x.key < y.key
      end)
      for k = 1, math.min(2, #sorted) do
        local opt = sorted[k]
        if not paretoSet[opt] then
          paretoSet[opt] = true
          pareto[#pareto + 1] = opt
        end
      end
    end
  end
  local out = { baseline }
  for i = 1, #pareto do out[#out + 1] = pareto[i] end
  return out
end

local function scanBagsForTank2H(rawBags)
  local hasAny1H, hasAnyOH = false, false
  if type(rawBags) ~= "table" then return false, false end
  for _, raw in ipairs(rawBags) do
    if type(raw) == "table" and raw.canUse ~= false then
      local loc = raw.equipLoc
      local slotHint = raw.equipSlot or (loc and BS.EQUIP_SLOTS[loc])
      local isRangedOrRelic = (loc == "INVTYPE_RANGED" or loc == "INVTYPE_RANGEDRIGHT"
        or loc == "INVTYPE_THROWN" or loc == "INVTYPE_RELIC" or slotHint == 18)
      if not isRangedOrRelic and not linesHaveWandOrThrown(raw.lines) then
        local candIs2H = (loc == "INVTYPE_2HWEAPON") or (loc == nil and linesHaveTwoHand(raw.lines))
        if (loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONMAINHAND")
          or (loc == nil and slotHint == 16 and not candIs2H) then
          hasAny1H = true
        elseif loc == "INVTYPE_HOLDABLE" or loc == "INVTYPE_SHIELD" then
          hasAnyOH = true
        end
      end
    end
  end
  return hasAny1H, hasAnyOH
end

local function makeWeaponBundleStage(
  worn16, worn17, worn16Is2H, worn17IsWeapon,
  bundle2H, bundle1HMH, bundleOHWeapon, bundleOHArmour,
  pricedList, isPhysicalBundle, allow2H, canDW, baseWeaponCfg, isTank2HBundle
)
  local w16 = worn16 or buildEmptyWorn(16)
  local w17 = worn17 or buildEmptyWorn(17)
  local w16Vec = w16.pricedVec or {}
  local w17Vec = w17.pricedVec or {}
  local wornComb = {}
  for _, w in ipairs(pricedList) do
    local s = (w16Vec[w] or 0) + (w17Vec[w] or 0)
    if s ~= 0 then wornComb[w] = s end
  end

  local baselineUIDs = {}
  if w16.uniqueEquipped and w16.id then baselineUIDs[w16.id] = true end
  if w17.uniqueEquipped and w17.id then baselineUIDs[w17.id] = true end

  local options = {
    {
      key = "16:worn|17:worn",
      swaps = {},
      swapCount = 0,
      delta = {},
      combinedVec = wornComb,
      uniqueIDs = baselineUIDs,
      bagKeys = {},
      isWornOnly = true,
      weaponCfg = baseWeaponCfg,
    },
  }
  local seenKeys = { ["16:worn|17:worn"] = true }

  local pre2H = allow2H and prefilterWeaponPool(bundle2H, pricedList, 10, isPhysicalBundle) or {}
  local pre1HMH = prefilterWeaponPool(bundle1HMH, pricedList, 10, isPhysicalBundle)
  local preOHWeapon = canDW and prefilterWeaponPool(bundleOHWeapon, pricedList, 10, isPhysicalBundle) or {}
  local preOHArmour = prefilterPairCandidates(bundleOHArmour, pricedList, 10)

  if allow2H then
    for _, cand2H in ipairs(pre2H) do
      local isCrossConfig = (not worn16Is2H)
      local d16 = diffPriced(cand2H.pricedVec, w16Vec, pricedList)
      local swaps = {
        { equipSlot = 16, cand = cand2H, worn = worn16, delta = d16, crossConfigBundle = isCrossConfig },
      }
      local key
      if worn17 ~= nil then
        local d17 = diffPriced({}, w17Vec, pricedList)
        swaps[2] = { equipSlot = 17, cand = nil, worn = worn17, unequip = true, delta = d17, crossConfigBundle = isCrossConfig }
        key = "16:" .. cand2H.bagKey .. "|17:unequip"
      else
        key = "16:" .. cand2H.bagKey .. "|17:worn"
      end
      if not seenKeys[key] then
        seenKeys[key] = true
        local combVec, delta = {}, {}
        for _, w in ipairs(pricedList) do
          local c = cand2H.pricedVec[w] or 0
          if c ~= 0 then combVec[w] = c end
          local d = c - (wornComb[w] or 0)
          if d ~= 0 then delta[w] = d end
        end
        local uids = (cand2H.uniqueEquipped and cand2H.id) and { [cand2H.id] = true } or {}
        local weaponCfg = nil
        if isPhysicalBundle then
          weaponCfg = {
            mhDps = cand2H.stats.WeaponDps,
            mhSpeed = cand2H.stats.WeaponSpeed,
            is2H = true,
            isDagger = false,
            hasOH = false,
            ohDps = nil,
            ohSpeed = nil,
            activeDW = false,
          }
        end
        options[#options + 1] = {
          key = key,
          swaps = swaps,
          swapCount = #swaps,
          delta = delta,
          combinedVec = combVec,
          uniqueIDs = uids,
          bagKeys = { [cand2H.bagKey] = true },
          isCrossConfig = isCrossConfig,
          weaponCfg = weaponCfg,
        }
      end
    end
  end

  local mhPool = {}
  if (not worn16Is2H) and worn16 ~= nil then
    mhPool[#mhPool + 1] = { isWorn = true, item = worn16 }
  end
  for _, c in ipairs(pre1HMH) do
    if c.equipLoc == "INVTYPE_WEAPON" or c.equipLoc == "INVTYPE_WEAPONMAINHAND" or c.equipLoc == nil then
      mhPool[#mhPool + 1] = { isWorn = false, item = c }
    end
  end

  local ohPool = {}
  if worn17 ~= nil then
    ohPool[#ohPool + 1] = { isWorn = true, item = worn17, isWeapon = worn17IsWeapon }
  else
    ohPool[#ohPool + 1] = { isEmpty = true, isWeapon = false }
  end
  for _, c in ipairs(preOHArmour) do
    ohPool[#ohPool + 1] = { isWorn = false, item = c, isWeapon = false }
  end
  for _, c in ipairs(preOHWeapon) do
    if c.equipLoc == "INVTYPE_WEAPON" or c.equipLoc == "INVTYPE_WEAPONOFFHAND" then
      ohPool[#ohPool + 1] = { isWorn = false, item = c, isWeapon = true }
    end
  end

  for _, mhEntry in ipairs(mhPool) do
    for _, ohEntry in ipairs(ohPool) do
      local isBaseline = mhEntry.isWorn and (ohEntry.isWorn or ohEntry.isEmpty)
      local sameBag = (not mhEntry.isWorn) and (not ohEntry.isWorn) and (not ohEntry.isEmpty)
        and (mhEntry.item.bagKey == ohEntry.item.bagKey)
      if not isBaseline and not sameBag then
        local item16 = mhEntry.item
        local item17 = (not ohEntry.isEmpty) and ohEntry.item or nil
        local uniqueConflict = item16.uniqueEquipped and item17 and item17.uniqueEquipped
          and item16.id ~= nil and item16.id == item17.id
        if not uniqueConflict then
          local isCrossConfig = (worn16Is2H == true)
          local uids = {}
          if item16.uniqueEquipped and item16.id then uids[item16.id] = true end
          if item17 and item17.uniqueEquipped and item17.id then uids[item17.id] = true end

          local bagKeys = {}
          local swaps = {}
          local p16, p17
          if not mhEntry.isWorn then
            bagKeys[item16.bagKey] = true
            local d16 = diffPriced(item16.pricedVec, w16Vec, pricedList)
            swaps[#swaps + 1] = { equipSlot = 16, cand = item16, worn = worn16, delta = d16, crossConfigBundle = isCrossConfig }
            p16 = "16:" .. item16.bagKey
          else
            p16 = "16:worn"
          end
          if ohEntry.isEmpty then
            p17 = "17:empty"
          elseif ohEntry.isWorn then
            p17 = "17:worn"
          else
            bagKeys[item17.bagKey] = true
            local d17 = diffPriced(item17.pricedVec, w17Vec, pricedList)
            swaps[#swaps + 1] = { equipSlot = 17, cand = item17, worn = worn17, delta = d17, crossConfigBundle = isCrossConfig }
            p17 = "17:" .. item17.bagKey
          end

          local key = p16 .. "|" .. p17
          if not seenKeys[key] and #swaps > 0 then
            seenKeys[key] = true
            local item17Vec = item17 and item17.pricedVec or {}
            local combVec, delta = {}, {}
            for _, w in ipairs(pricedList) do
              local c = (item16.pricedVec[w] or 0) + (item17Vec[w] or 0)
              if c ~= 0 then combVec[w] = c end
              local d = c - (wornComb[w] or 0)
              if d ~= 0 then delta[w] = d end
            end

            local weaponCfg = nil
            if isPhysicalBundle then
              local item17IsWeapon = ohEntry.isWeapon == true
              weaponCfg = {
                mhDps = item16.stats.WeaponDps,
                mhSpeed = item16.stats.WeaponSpeed,
                is2H = false,
                isDagger = item16.isDagger == true,
                hasOH = item17IsWeapon,
                ohDps = item17IsWeapon and item17.stats.WeaponDps or nil,
                ohSpeed = item17IsWeapon and item17.stats.WeaponSpeed or nil,
                activeDW = item17IsWeapon and canDW,
              }
            elseif isTank2HBundle then
              weaponCfg = {
                ohIsShield = (not ohEntry.isEmpty) and (ohEntry.item.isShield == true),
              }
            end

            options[#options + 1] = {
              key = key,
              swaps = swaps,
              swapCount = #swaps,
              delta = delta,
              combinedVec = combVec,
              uniqueIDs = uids,
              bagKeys = bagKeys,
              isCrossConfig = isCrossConfig,
              weaponCfg = weaponCfg,
            }
          end
        end
      end
    end
  end

  if #options > 24 then
    options = pruneBundleOptions(options, pricedList)
  end

  return { kind = "bundle", slots = { 16, 17 }, options = options }
end

-- ── Gate & Formatting Helpers ────────────────────────────────────────────────

local function evalPassesSingle(ev)
  return type(ev) == "table" and num(ev.minMargin) and ev.minMargin > BS.FLOOR
end

local function tankFlags(ev)
  local pos = num(ev.minMargin) and ev.minMargin > BS.FLOOR
  local neg = (num(ev.maxMargin) and ev.maxMargin < 0)
    or (num(ev.margin) and num(ev.band) and ev.margin < -ev.band)
  return pos, neg
end

local function evalPassesTank(posture, sEv, tEv, requirePass1Threat)
  if type(sEv) ~= "table" or type(tEv) ~= "table" then return false end
  local sPos, sNeg = tankFlags(sEv)
  local tPos, tNeg = tankFlags(tEv)
  if posture == "survival-first" then
    return sPos
  elseif posture == "balanced" then
    return sPos and not tNeg
  elseif requirePass1Threat then
    return tPos and not sNeg
  else
    return (tPos and not sNeg) or (sPos and not tNeg)
  end
end

local function formatSingleEval(ev)
  return {
    margin = ev.margin,
    minMargin = ev.minMargin,
    maxMargin = ev.maxMargin,
    band = ev.band,
    bandSource = ev.bandSource,
    minSource = ev.minSource,
    maxSource = ev.maxSource,
    cp = ev.cp,
    ep = ev.ep,
  }
end

local function formatGainText(authority, evOrSurv, tEv)
  if authority == "tank" then
    return string.format(
      "survival %+.1f%% (%+.1f%% to %+.1f%%) · threat %+.1f%% (%+.1f%% to %+.1f%%)",
      evOrSurv.margin * 100, evOrSurv.minMargin * 100, evOrSurv.maxMargin * 100,
      tEv.margin * 100, tEv.minMargin * 100, tEv.maxMargin * 100
    )
  end
  local label = (authority == "physical" and "physical DPS ")
    or (authority == "caster" and "caster DPS ")
    or "healing "
  return string.format(
    "%s%+.1f%% (%+.1f%% to %+.1f%%)",
    label, evOrSurv.margin * 100, evOrSurv.minMargin * 100, evOrSurv.maxMargin * 100
  )
end

local function orderStatLabel(w)
  local V = rawget(_G, "Verdict")
  if type(V) == "table" and type(V.orderStatLabel) == "function" then
    local ok, l = pcall(V.orderStatLabel, w)
    if ok and type(l) == "string" then return l end
  end
  return tostring(w)
end

local function makeBaseResult(authority, context, posture, lockedSlots)
  return {
    status = "about_even",
    cause = nil,
    reason = "",
    authority = authority,
    context = context,
    posture = (authority == "tank") and posture or nil,
    swaps = {},
    eval = nil,
    gainText = nil,
    ignored = {},
    ignoredText = nil,
    enchantNote = BS.ENCHANT_NOTE,
    weaponNote = nil,
    lockedSlots = lockedSlots or {},
    stats = { evaluatedStates = 0, rawSwapCount = 0, prunedSwaps = 0 },
    stale = false,
  }
end

-- ── Main Entry Point: BS.FindBestSet ─────────────────────────────────────────

function BS.FindBestSet(input)
  if type(input) ~= "table" then
    local r = makeBaseResult(nil, nil, nil, {})
    r.status, r.cause, r.reason = "blocked", "invalid_input", "BestSet input must be a table."
    return r
  end

  if input.inCombat == true then
    local r = makeBaseResult(nil, nil, nil, {})
    r.status, r.cause, r.reason = "blocked", "combat", "Best in Bags cannot search while in combat."
    return r
  end

  local spec = input.spec
  if type(spec) ~= "table" then
    local r = makeBaseResult(nil, nil, nil, {})
    r.status, r.cause, r.reason = "blocked", "no_spec", "No active specialization resolved."
    return r
  end

  local authority = resolveAuthority(spec)
  if authority == nil then
    local r = makeBaseResult(nil, spec.context, nil, {})
    r.status, r.cause, r.reason = "blocked", "no_authority", "This specialization uses the priority ladder and has no Best in Bags model."
    return r
  end

  local M = getModels()
  local totals = input.totals
  if authority == "tank" then
    totals = resolveTankTotals(spec, totals)
  end

  local posture = nil
  if authority == "tank" then
    posture = resolvePosture(M.Threat, spec, spec.context)
  end

  -- Feral Bear out-of-form check (§4)
  if authority == "tank" and spec.class == "DRUID"
    and (spec.weightsKey == "feral_bear" or spec.weightsKey == "feral_bear_offensive") then
    if input.bearFormVerified == false then
      local r = makeBaseResult(authority, spec.context, posture, {})
      r.status, r.cause, r.reason = "blocked", "bear_out_of_form", BEAR_FAIL_MSG
      return r
    elseif input.bearFormVerified == nil then
      local okBear, bearMsg = BS.VerifyBearForm()
      if not okBear then
        local r = makeBaseResult(authority, spec.context, posture, {})
        r.status, r.cause, r.reason = "blocked", "bear_out_of_form", bearMsg
        return r
      end
    end
  end

  -- Determine weapon slot capability & locks BEFORE prepareScorer (A7(d) Phase 0 + 1A + 1B + 2 + 3 + 4)
  local isRanged = false
  local isPhysical1A = false
  local isCrossConfigMelee = false
  local isRogueDW = false
  local isRangedStatStickProfile = false
  local canDW = false
  if authority == "physical" and type(M.Physical.profileFor) == "function" then
    local prof = M.Physical.profileFor(spec)
    isRanged = (type(prof) == "table" and prof.ranged == true)
    isPhysical1A = (type(prof) == "table" and not isRanged and prof.weapon1A == true)
    canDW = (type(prof) == "table" and prof.canDW == true)
    local wp = type(prof) == "table" and prof.weaponProfile or nil
    isCrossConfigMelee = (not isRanged) and (wp == "arms" or wp == "fury" or wp == "ret" or wp == "enhancement" or wp == "hunter_survival")
    isRogueDW = (not isRanged) and (wp == "rogue_assassination" or wp == "rogue_combat" or wp == "rogue_subtlety")
    isRangedStatStickProfile = (not isRanged) and (RANGED_STAT_STICK_PROFILES[wp] == true)
  elseif authority == "tank" and spec.class == "WARRIOR" then
    isRangedStatStickProfile = true
  end
  local isCrossConfigStatStick = (authority == "caster") or (authority == "healer")
  local isHunterRanged = (authority == "physical" and isRanged)
  local isStatStickProfile = isCrossConfigStatStick or isHunterRanged
  local isWandProfile = (authority == "caster" and type(M.Caster.WAND_CLASSES) == "table" and M.Caster.WAND_CLASSES[spec.class] == true)
    or (authority == "healer" and type(M.Healer.WAND_CLASSES) == "table" and M.Healer.WAND_CLASSES[spec.class] == true)
  local isRelicProfile = (RELIC_SUBTYPE_BY_CLASS[spec.class] ~= nil)

  local lockedSlots = {}
  local rawWorn = type(input.wornBySlot) == "table" and input.wornBySlot or {}
  local parsedWorn = {}

  local raw16 = rawWorn[16]
  local raw17 = rawWorn[17]
  local raw18 = rawWorn[18]
  local worn16Is2H = type(raw16) == "table"
    and (raw16.equipLoc == "INVTYPE_2HWEAPON" or linesHaveTwoHand(raw16.lines))
  local worn17IsWeapon = type(raw17) == "table"
    and (raw17.equipLoc == "INVTYPE_WEAPON" or raw17.equipLoc == "INVTYPE_WEAPONOFFHAND"
      or raw17.equipLoc == "INVTYPE_2HWEAPON" or linesHaveWeaponDps(raw17.lines))
  local worn18IsWandOrThrown = type(raw18) == "table"
    and (raw18.equipLoc == "INVTYPE_THROWN" or raw18.equipLoc == "INVTYPE_RELIC"
      or linesHaveWandOrThrown(raw18.lines))

  local slot16Mode = nil
  local hunterDW = false
  local modeledSlot16 = false
  local modeledSlot18 = false
  local wandSlot18 = false
  local relicSlot18 = false
  local rangedStatStickSlot18 = false
  local rangedStatStickFamily18 = nil
  local usePhysicalBundle = false
  local useTank2HBundle = false
  local weaponBlocker = nil
  local preParsedBundle16 = nil
  local preParsedBundle17 = nil
  local baseWeaponCfg = nil
  local wornWeapon = nil

  local classifier = makeWordClassifier(authority, spec, totals, nil, M)

  if isCrossConfigStatStick then
    if type(raw16) ~= "table" then
      -- Empty slot 16 stays locked (avoids cross-config ambiguity on naked slots).
      lockedSlots[16] = "weapon_locked"
      lockedSlots[17] = "weapon_locked"
    else
      slot16Mode = worn16Is2H and "2h" or "1h"
    end
  elseif isHunterRanged then
    if type(raw16) ~= "table" then
      lockedSlots[16] = "weapon_locked"
      lockedSlots[17] = "weapon_locked"
    elseif worn16Is2H then
      slot16Mode = "2h"
      lockedSlots[17] = "weapon_locked"
    else
      slot16Mode = "1h"
      if worn17IsWeapon then
        hunterDW = true
      elseif raw17 == nil then
        lockedSlots[17] = "weapon_locked"
      end
    end
  elseif isCrossConfigMelee or isRogueDW then
    if type(raw16) ~= "table" or (isRogueDW and worn16Is2H) then
      lockedSlots[16] = "weapon_locked"
      lockedSlots[17] = "weapon_locked"
    else
      local item16 = parseItem(raw16, "worn", true)
      if item16 == nil or item16.secret or item16.unreadable then
        lockedSlots[16] = "unreadable_worn"
        if worn16Is2H or worn17IsWeapon then lockedSlots[17] = "weapon_locked" end
      elseif item16.sup ~= nil then
        lockedSlots[16] = "suppressive_worn"
        if worn16Is2H or worn17IsWeapon then lockedSlots[17] = "weapon_locked" end
      elseif not num(item16.stats.WeaponDps) or item16.stats.WeaponDps <= 0
        or not num(item16.stats.WeaponSpeed) or item16.stats.WeaponSpeed <= 0 then
        lockedSlots[16] = "unreadable_worn"
        if worn16Is2H or worn17IsWeapon then lockedSlots[17] = "weapon_locked" end
      else
        local ok16 = classifier.inspectItem(item16.stats, "modeled")
        if not ok16 then
          lockedSlots[16] = "refused_worn"
          if worn16Is2H or worn17IsWeapon then lockedSlots[17] = "weapon_locked" end
        else
          item16.isDagger = linesHaveDagger(raw16.lines)
          preParsedBundle16 = item16
          if raw17 ~= nil then
            local item17 = parseItem(raw17, "worn", worn17IsWeapon)
            if item17 == nil or item17.secret or item17.unreadable then
              lockedSlots[17] = worn17IsWeapon and "weapon_locked" or "unreadable_worn"
            elseif item17.sup ~= nil then
              lockedSlots[17] = "suppressive_worn"
            elseif worn17IsWeapon and (not num(item17.stats.WeaponDps) or item17.stats.WeaponDps <= 0
              or not num(item17.stats.WeaponSpeed) or item17.stats.WeaponSpeed <= 0) then
              lockedSlots[17] = "weapon_locked"
            else
              local ok17 = classifier.inspectItem(item17.stats, worn17IsWeapon and "modeledOH" or "armour")
              if not ok17 then
                lockedSlots[17] = "refused_worn"
              else
                preParsedBundle17 = item17
              end
            end
          end
          if lockedSlots[17] == nil then
            usePhysicalBundle = true
            baseWeaponCfg = {
              mhDps = item16.stats.WeaponDps,
              mhSpeed = item16.stats.WeaponSpeed,
              is2H = worn16Is2H,
              isDagger = item16.isDagger,
              hasOH = worn17IsWeapon and (preParsedBundle17 ~= nil),
              ohDps = (worn17IsWeapon and preParsedBundle17) and preParsedBundle17.stats.WeaponDps or nil,
              ohSpeed = (worn17IsWeapon and preParsedBundle17) and preParsedBundle17.stats.WeaponSpeed or nil,
              activeDW = worn17IsWeapon and canDW and (preParsedBundle17 ~= nil),
            }
          elseif not worn16Is2H then
            modeledSlot16 = true
            slot16Mode = "1h"
          else
            lockedSlots[16] = "weapon_locked"
          end
        end
      end
    end
  elseif isPhysical1A then
    if type(raw16) == "table" then
      modeledSlot16 = true
      slot16Mode = worn16Is2H and "2h" or "1h"
    else
      lockedSlots[16] = "weapon_locked"
      lockedSlots[17] = "weapon_locked"
    end
    if worn16Is2H or worn17IsWeapon then
      lockedSlots[17] = "weapon_locked"
    end
  elseif authority == "tank" and spec.class == "DRUID" then
    if type(raw16) == "table" then
      modeledSlot16 = true
      slot16Mode = worn16Is2H and "2h" or "1h"
    else
      lockedSlots[16] = "weapon_locked"
    end
    if worn16Is2H or worn17IsWeapon then
      lockedSlots[17] = "weapon_locked"
    end
  elseif authority == "tank" and (spec.class == "WARRIOR" or spec.class == "PALADIN") then
    if type(raw16) == "table" and not worn16Is2H then
      modeledSlot16 = true
      slot16Mode = "1h"
      if worn17IsWeapon then
        lockedSlots[17] = "weapon_locked"
      end
    elseif type(raw16) == "table" and worn16Is2H then
      local item16 = parseItem(raw16, "worn", true)
      if item16 == nil or item16.secret or item16.unreadable then
        lockedSlots[16] = "unreadable_worn"
        lockedSlots[17] = "weapon_locked"
      elseif item16.sup ~= nil then
        lockedSlots[16] = "suppressive_worn"
        lockedSlots[17] = "weapon_locked"
      elseif not num(item16.stats.WeaponDps) or item16.stats.WeaponDps <= 0
        or not num(item16.stats.WeaponSpeed) or item16.stats.WeaponSpeed <= 0 then
        local hasAny1H, hasAnyOH = scanBagsForTank2H(input.bagItems)
        if not hasAny1H then
          lockedSlots[16] = "weapon_locked"
          lockedSlots[17] = "weapon_locked"
          weaponBlocker = hasAnyOH and BS.TANK_2H_NO_1H_NOTE or BS.TANK_2H_NO_WEAPONS_NOTE
        else
          lockedSlots[16] = "unreadable_worn"
          lockedSlots[17] = "weapon_locked"
        end
      elseif not classifier.inspectItem(item16.stats, "modeled") then
        lockedSlots[16] = "refused_worn"
        lockedSlots[17] = "weapon_locked"
      else
        preParsedBundle16 = item16
        useTank2HBundle = true
        baseWeaponCfg = { ohIsShield = false }
        wornWeapon = { dps = item16.stats.WeaponDps, speed = item16.stats.WeaponSpeed, is2H = true, isDagger = false }
      end
    else
      lockedSlots[16] = "weapon_locked"
      if worn16Is2H or worn17IsWeapon then
        lockedSlots[17] = "weapon_locked"
      end
    end
  else
    lockedSlots[16] = "weapon_locked"
    if worn16Is2H or worn17IsWeapon then
      lockedSlots[17] = "weapon_locked"
    end
  end

  if isHunterRanged then
    if type(raw18) == "table" and not worn18IsWandOrThrown then
      modeledSlot18 = true
    else
      lockedSlots[18] = "weapon_locked"
    end
  elseif isWandProfile then
    if type(raw18) == "table"
      and (isWandItem(raw18) or raw18.secret == true
        or (type(raw18.lines) == "table" and #raw18.lines == 0)
        or (raw18.lines == nil and raw18.stats == nil and raw18.equipLoc == "INVTYPE_RANGEDRIGHT")) then
      wandSlot18 = true
    else
      lockedSlots[18] = "weapon_locked"
    end
  elseif isRelicProfile then
    if type(raw18) == "table" and isRelicItemForClass(raw18, spec.class) then
      relicSlot18 = true
    else
      lockedSlots[18] = "weapon_locked"
    end
  elseif isRangedStatStickProfile then
    local fam18 = rangedStatStickFamilyOf(raw18)
    if type(raw18) == "table" and fam18 ~= nil then
      rangedStatStickSlot18 = true
      rangedStatStickFamily18 = fam18
    else
      lockedSlots[18] = "weapon_locked"
    end
  else
    lockedSlots[18] = "weapon_locked"
  end

  local preParsedModeled = nil
  local modeledSlot = modeledSlot16 and 16 or (modeledSlot18 and 18 or nil)
  if modeledSlot ~= nil then
    if modeledSlot == 16 and preParsedBundle16 ~= nil then
      preParsedModeled = preParsedBundle16
      wornWeapon = {
        dps = preParsedBundle16.stats.WeaponDps,
        speed = preParsedBundle16.stats.WeaponSpeed,
        is2H = worn16Is2H,
        isDagger = preParsedBundle16.isDagger == true,
      }
    else
      local rawM = rawWorn[modeledSlot]
      local item = parseItem(rawM, "worn", true)
      if item == nil or item.secret or item.unreadable then
        lockedSlots[modeledSlot] = "unreadable_worn"
        if modeledSlot == 16 then modeledSlot16 = false else modeledSlot18 = false end
      elseif item.sup ~= nil then
        lockedSlots[modeledSlot] = "suppressive_worn"
        if modeledSlot == 16 then modeledSlot16 = false else modeledSlot18 = false end
      elseif modeledSlot == 18 and item.stats.WandDps ~= nil then
        lockedSlots[18] = "weapon_locked"
        modeledSlot18 = false
      else
        local okWords = classifier.inspectItem(item.stats, "modeled")
        if not okWords then
          lockedSlots[modeledSlot] = "refused_worn"
          if modeledSlot == 16 then modeledSlot16 = false else modeledSlot18 = false end
        else
          preParsedModeled = item
          wornWeapon = {
            dps = item.stats.WeaponDps or item.stats.RangedDps,
            speed = item.stats.WeaponSpeed,
            is2H = (modeledSlot == 16) and worn16Is2H or false,
            isDagger = (modeledSlot == 16) and linesHaveDagger(rawM.lines) or false,
          }
        end
      end
    end
  end

  local preParsedWand = nil
  local wornWand = nil
  if wandSlot18 then
    local item18 = parseItem(raw18, "worn", true, true)
    if item18 == nil or item18.secret or item18.unreadable
      or not num(item18.stats.WandDps) or item18.stats.WandDps <= 0 then
      lockedSlots[18] = "unreadable_worn"
      wandSlot18 = false
    elseif item18.sup ~= nil then
      lockedSlots[18] = "suppressive_worn"
      wandSlot18 = false
    else
      local okWords = classifier.inspectItem(item18.stats, "wand")
      if not okWords then
        lockedSlots[18] = "refused_worn"
        wandSlot18 = false
      else
        preParsedWand = item18
        wornWand = { dps = item18.stats.WandDps }
      end
    end
  end

  -- Prepare scorer(s)
  local hasModeled = modeledSlot16 or modeledSlot18
  local primaryScorer, threatScorer, prepErr, prepCause
  if authority == "physical" then
    local physMode = BEST_SET_MODE
    if usePhysicalBundle then
      physMode = {
        unmeasured = BEST_SET_MODE.unmeasured,
        modeledWeapon = true,
        crossConfig = true,
        baseWeaponCfg = baseWeaponCfg,
      }
    elseif hasModeled then
      physMode = {
        unmeasured = BEST_SET_MODE.unmeasured,
        modeledWeapon = true,
        wornWeapon = wornWeapon,
        is2H = wornWeapon and wornWeapon.is2H or false,
        isDagger = wornWeapon and wornWeapon.isDagger or false,
      }
    end
    primaryScorer, prepErr, prepCause = M.Physical.prepareScorer(spec, totals, physMode)
    if primaryScorer == nil and usePhysicalBundle and prepCause == "incomplete_totals" then
      lockedSlots[16] = "unreadable_worn"
      if worn16Is2H or worn17IsWeapon then lockedSlots[17] = "weapon_locked" end
      usePhysicalBundle = false
      preParsedBundle16 = nil
      preParsedBundle17 = nil
      baseWeaponCfg = nil
      primaryScorer, prepErr, prepCause = M.Physical.prepareScorer(spec, totals, BEST_SET_MODE)
    elseif primaryScorer == nil and hasModeled and prepCause == "incomplete_totals" and modeledSlot ~= nil then
      -- Worn modeled weapon lacked readable speed/totals: lock that weapon slot
      -- and degrade cleanly to normal armour/stat-stick search rather than
      -- blocking the whole Best in Bags run.
      lockedSlots[modeledSlot] = "unreadable_worn"
      if modeledSlot == 16 then modeledSlot16 = false else modeledSlot18 = false end
      preParsedModeled = nil
      primaryScorer, prepErr, prepCause = M.Physical.prepareScorer(spec, totals, BEST_SET_MODE)
    end
  elseif authority == "caster" then
    local casterMode = wandSlot18
      and { unmeasured = BEST_SET_MODE.unmeasured, wand = true, wornWand = wornWand }
      or BEST_SET_MODE
    primaryScorer, prepErr, prepCause = M.Caster.prepareScorer(spec, totals, casterMode)
    if primaryScorer == nil and wandSlot18 and prepCause == "incomplete_totals" then
      lockedSlots[18] = "unreadable_worn"
      wandSlot18 = false
      preParsedWand = nil
      primaryScorer, prepErr, prepCause = M.Caster.prepareScorer(spec, totals, BEST_SET_MODE)
    end
  elseif authority == "healer" then
    local healerMode = wandSlot18
      and { unmeasured = BEST_SET_MODE.unmeasured, wand = true, wornWand = wornWand }
      or BEST_SET_MODE
    primaryScorer, prepErr, prepCause = M.Healer.prepareScorer(spec, totals, healerMode)
    if primaryScorer == nil and wandSlot18 and prepCause == "incomplete_totals" then
      lockedSlots[18] = "unreadable_worn"
      wandSlot18 = false
      preParsedWand = nil
      primaryScorer, prepErr, prepCause = M.Healer.prepareScorer(spec, totals, BEST_SET_MODE)
    end
  elseif authority == "tank" then
    local tankMode, threatMode
    if useTank2HBundle then
      tankMode = { am1 = true, unmeasured = BEST_SET_MODE.unmeasured, modeledWeapon = true, wornWeapon = wornWeapon, baseOhIsShield = false }
      threatMode = { modeledWeapon = true, wornWeapon = wornWeapon, baseOhIsShield = false }
    elseif hasModeled then
      tankMode = { am1 = true, unmeasured = BEST_SET_MODE.unmeasured, modeledWeapon = true, wornWeapon = wornWeapon }
      threatMode = { modeledWeapon = true, wornWeapon = wornWeapon }
    else
      tankMode = BEST_SET_TANK_MODE
      threatMode = nil
    end
    primaryScorer, prepErr, prepCause = M.Tank.prepareScorer(spec, totals, tankMode)
    if primaryScorer ~= nil then
      threatScorer, prepErr, prepCause = M.Threat.prepareScorer(spec, totals, threatMode)
    end
    if useTank2HBundle and (primaryScorer == nil or threatScorer == nil) and prepCause == "incomplete_totals" then
      lockedSlots[16] = "unreadable_worn"
      lockedSlots[17] = "weapon_locked"
      useTank2HBundle = false
      preParsedBundle16 = nil
      baseWeaponCfg = nil
      threatScorer = nil
      primaryScorer, prepErr, prepCause = M.Tank.prepareScorer(spec, totals, BEST_SET_TANK_MODE)
      if primaryScorer ~= nil then
        threatScorer, prepErr, prepCause = M.Threat.prepareScorer(spec, totals, nil)
      end
    elseif hasModeled and (primaryScorer == nil or threatScorer == nil)
      and prepCause == "incomplete_totals" and modeledSlot ~= nil then
      lockedSlots[modeledSlot] = "unreadable_worn"
      if modeledSlot == 16 then modeledSlot16 = false else modeledSlot18 = false end
      preParsedModeled = nil
      threatScorer = nil
      primaryScorer, prepErr, prepCause = M.Tank.prepareScorer(spec, totals, BEST_SET_TANK_MODE)
      if primaryScorer ~= nil then
        threatScorer, prepErr, prepCause = M.Threat.prepareScorer(spec, totals, nil)
      end
    end
  end

  if primaryScorer == nil or (authority == "tank" and threatScorer == nil) then
    local r = makeBaseResult(authority, spec.context, posture, lockedSlots)
    r.status = "blocked"
    r.cause = prepCause or "no_totals"
    r.reason = prepErr or "Character totals are unavailable."
    return r
  end

  if authority == "healer" then
    classifier.setSpiritUnmeasured(primaryScorer.spiritUnmeasured == true)
  end

  local ctxKey = primaryScorer.context

  -- Priced words union (for Tank, union of Tank + Threat pricedWords)
  local pricedWordsMap, pricedList = {}, {}
  for w in pairs(primaryScorer.pricedWords or {}) do
    pricedWordsMap[w] = true
  end
  if threatScorer then
    for w in pairs(threatScorer.pricedWords or {}) do
      pricedWordsMap[w] = true
    end
  end
  for w in pairs(pricedWordsMap) do pricedList[#pricedList + 1] = w end
  table.sort(pricedList)

  local searchableWornSlots = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }
  for _, s in ipairs(searchableWornSlots) do
    local raw = rawWorn[s]
    if raw ~= nil then
      if lockedSlots[s] == nil then
        local isWand = (s == 18 and wandSlot18)
        local isPhysB16 = (s == 16 and usePhysicalBundle)
        local isPhysB17 = (s == 17 and usePhysicalBundle)
        local isSSW = isStatStickProfile and (s == 16 or (s == 17 and (hunterDW or (isCrossConfigStatStick and worn17IsWeapon))))
        local isModeled = (s == 16 and modeledSlot16) or (s == 18 and modeledSlot18)
          or isPhysB16 or (isPhysB17 and worn17IsWeapon)
        if isPhysB16 and preParsedBundle16 ~= nil then
          local item = preParsedBundle16
          item.equipSlot = 16
          item.isModeledWeapon = true
          item.pricedVec = buildPricedVec(item.stats, pricedList, true, false)
          parsedWorn[16] = item
        elseif s == 16 and useTank2HBundle and preParsedBundle16 ~= nil then
          local item = preParsedBundle16
          item.equipSlot = 16
          item.isModeledWeapon = true
          item.pricedVec = buildPricedVec(item.stats, pricedList, false, false)
          parsedWorn[16] = item
        elseif isPhysB17 and preParsedBundle17 ~= nil then
          local item = preParsedBundle17
          item.equipSlot = 17
          item.isModeledWeapon = worn17IsWeapon
          item.pricedVec = buildPricedVec(item.stats, pricedList, worn17IsWeapon, false)
          parsedWorn[17] = item
        elseif isWand and preParsedWand ~= nil then
          local item = preParsedWand
          item.equipSlot = 18
          item.isWand = true
          item.pricedVec = buildPricedVec(item.stats, pricedList, false, true)
          parsedWorn[18] = item
        else
          local isRangedStatStick18 = (s == 18 and rangedStatStickSlot18)
          local slotKind = isRangedStatStick18 and "rangedStatStick"
            or (isSSW and "statStick" or (isModeled and "modeled" or "armour"))
          local item = (isModeled and preParsedModeled) or parseItem(raw, "worn", isSSW or isModeled or isRangedStatStick18)
          if item == nil or item.secret or item.unreadable then
            lockedSlots[s] = "unreadable_worn"
          elseif item.sup ~= nil then
            lockedSlots[s] = "suppressive_worn"
          else
            local okWords = isModeled and true or classifier.inspectItem(item.stats, slotKind)
            if not okWords then
              lockedSlots[s] = "refused_worn"
            else
              item.equipSlot = s
              item.isStatStickWeapon = isSSW
              item.isRangedStatStick = isRangedStatStick18
              item.isModeledWeapon = isModeled
              item.pricedVec = buildPricedVec(item.stats, pricedList, isSSW or isRangedStatStick18, false)
              parsedWorn[s] = item
            end
          end
        end
      end
    end
  end

  local useStatStickBundle = false
  if isCrossConfigStatStick and type(raw16) == "table" then
    if lockedSlots[16] ~= nil then
      if worn16Is2H and lockedSlots[17] == nil then
        lockedSlots[17] = "weapon_locked"
      end
    elseif lockedSlots[17] == nil then
      useStatStickBundle = true
    end
  end
  local useWeaponBundle = useStatStickBundle or usePhysicalBundle or useTank2HBundle

  -- Parse & filter bag candidates
  local rawBags = type(input.bagItems) == "table" and input.bagItems or {}
  local candsBySingleSlot = {}
  local candsByPair = { finger = {}, trinket = {} }
  local candsByDW = {}
  local bundle2H, bundle1HMH, bundleOHWeapon, bundleOHArmour = {}, {}, {}, {}

  for idx, raw in ipairs(rawBags) do
    if type(raw) == "table" and raw.canUse ~= false then
      local loc = raw.equipLoc
      local slotHint = raw.equipSlot or (loc and BS.EQUIP_SLOTS[loc])
      local isRangedOrRelic = (loc == "INVTYPE_RANGED" or loc == "INVTYPE_RANGEDRIGHT"
        or loc == "INVTYPE_THROWN" or loc == "INVTYPE_RELIC" or slotHint == 18)

      local acceptWand18 = wandSlot18 and lockedSlots[18] == nil
        and (loc == "INVTYPE_RANGEDRIGHT" or loc == "INVTYPE_RANGED" or slotHint == 18)
        and loc ~= "INVTYPE_THROWN" and loc ~= "INVTYPE_RELIC"
        and isWandItem(raw)
      local acceptRelic18 = relicSlot18 and lockedSlots[18] == nil
        and isRelicItemForClass(raw, spec.class)
      local acceptRangedStatStick18 = rangedStatStickSlot18 and lockedSlots[18] == nil
        and rangedStatStickFamilyOf(raw) == rangedStatStickFamily18

      local acceptStatStickSlot = nil
      local acceptHunterDW = false
      local acceptModeledSlot = nil

      if acceptWand18 then
        local item = parseItem(raw, "candidate", true, true)
        if item ~= nil and not item.secret and not item.unreadable and item.sup == nil
          and num(item.stats.WandDps) and item.stats.WandDps > 0 then
          local okWords = classifier.inspectItem(item.stats, "wand")
          if okWords then
            item.isWand = true
            item.pricedVec = buildPricedVec(item.stats, pricedList, false, true)
            item.bagKey = (raw.bag ~= nil and raw.slot ~= nil)
              and ("b" .. tostring(raw.bag) .. "s" .. tostring(raw.slot))
              or ("idx" .. tostring(idx))
            candsBySingleSlot[18] = candsBySingleSlot[18] or {}
            candsBySingleSlot[18][#candsBySingleSlot[18] + 1] = item
          end
        end
      elseif acceptRelic18 then
        local item = parseItem(raw, "candidate", false)
        if item ~= nil and not item.secret and not item.unreadable and item.sup == nil then
          local okWords = classifier.inspectItem(item.stats, "armour")
          if okWords then
            item.pricedVec = buildPricedVec(item.stats, pricedList, false, false)
            item.bagKey = (raw.bag ~= nil and raw.slot ~= nil)
              and ("b" .. tostring(raw.bag) .. "s" .. tostring(raw.slot))
              or ("idx" .. tostring(idx))
            candsBySingleSlot[18] = candsBySingleSlot[18] or {}
            candsBySingleSlot[18][#candsBySingleSlot[18] + 1] = item
          end
        end
      elseif acceptRangedStatStick18 then
        local item = parseItem(raw, "candidate", true)
        if item ~= nil and not item.secret and not item.unreadable and item.sup == nil then
          local okWords = classifier.inspectItem(item.stats, "rangedStatStick")
          if okWords then
            item.isRangedStatStick = true
            item.pricedVec = buildPricedVec(item.stats, pricedList, true, false)
            item.bagKey = (raw.bag ~= nil and raw.slot ~= nil)
              and ("b" .. tostring(raw.bag) .. "s" .. tostring(raw.slot))
              or ("idx" .. tostring(idx))
            candsBySingleSlot[18] = candsBySingleSlot[18] or {}
            candsBySingleSlot[18][#candsBySingleSlot[18] + 1] = item
          end
        end
      elseif useWeaponBundle and not isRangedOrRelic and not linesHaveWandOrThrown(raw.lines) then
        local candIs2H = (loc == "INVTYPE_2HWEAPON") or (loc == nil and linesHaveTwoHand(raw.lines))
        local candIs1HMH = (loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONMAINHAND")
          or (loc == nil and slotHint == 16 and not candIs2H)
        local candIsOHWeapon = (loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONOFFHAND")
        local candIsOHArmour = (loc == "INVTYPE_HOLDABLE" or loc == "INVTYPE_SHIELD")

        if candIs2H and (useStatStickBundle or isCrossConfigMelee) then
          local item = parseItem(raw, "candidate", true)
          if item ~= nil and not item.secret and not item.unreadable and item.sup == nil then
            if useStatStickBundle then
              if classifier.inspectItem(item.stats, "statStick") then
                item.isStatStickWeapon = true
                item.pricedVec = buildPricedVec(item.stats, pricedList, true, false)
                item.bagKey = (raw.bag ~= nil and raw.slot ~= nil)
                  and ("b" .. tostring(raw.bag) .. "s" .. tostring(raw.slot))
                  or ("idx" .. tostring(idx))
                bundle2H[#bundle2H + 1] = item
              end
            elseif num(item.stats.WeaponDps) and item.stats.WeaponDps > 0
              and num(item.stats.WeaponSpeed) and item.stats.WeaponSpeed > 0
              and classifier.inspectItem(item.stats, "modeled") then
              item.isModeledWeapon = true
              item.pricedVec = buildPricedVec(item.stats, pricedList, true, false)
              item.bagKey = (raw.bag ~= nil and raw.slot ~= nil)
                and ("b" .. tostring(raw.bag) .. "s" .. tostring(raw.slot))
                or ("idx" .. tostring(idx))
              bundle2H[#bundle2H + 1] = item
            end
          end
        elseif candIs1HMH or (canDW and candIsOHWeapon) then
          local item = parseItem(raw, "candidate", true)
          if item ~= nil and not item.secret and not item.unreadable and item.sup == nil then
            local bk = (raw.bag ~= nil and raw.slot ~= nil)
              and ("b" .. tostring(raw.bag) .. "s" .. tostring(raw.slot))
              or ("idx" .. tostring(idx))
            if useStatStickBundle then
              if candIs1HMH and classifier.inspectItem(item.stats, "statStick") then
                item.isStatStickWeapon = true
                item.pricedVec = buildPricedVec(item.stats, pricedList, true, false)
                item.bagKey = bk
                bundle1HMH[#bundle1HMH + 1] = item
              end
            elseif useTank2HBundle then
              if candIs1HMH and num(item.stats.WeaponDps) and item.stats.WeaponDps > 0
                and num(item.stats.WeaponSpeed) and item.stats.WeaponSpeed > 0
                and classifier.inspectItem(item.stats, "modeled") then
                item.isModeledWeapon = true
                item.pricedVec = buildPricedVec(item.stats, pricedList, false, false)
                item.bagKey = bk
                bundle1HMH[#bundle1HMH + 1] = item
              end
            elseif num(item.stats.WeaponDps) and item.stats.WeaponDps > 0
              and num(item.stats.WeaponSpeed) and item.stats.WeaponSpeed > 0 then
              local okMH = candIs1HMH and classifier.inspectItem(item.stats, "modeled")
              local okOH = canDW and candIsOHWeapon and classifier.inspectItem(item.stats, "modeledOH")
              if okMH or okOH then
                item.isModeledWeapon = true
                item.isDagger = linesHaveDagger(raw.lines)
                item.pricedVec = buildPricedVec(item.stats, pricedList, true, false)
                item.bagKey = bk
                if okMH then bundle1HMH[#bundle1HMH + 1] = item end
                if okOH then bundleOHWeapon[#bundleOHWeapon + 1] = item end
              end
            end
          end
        elseif candIsOHArmour then
          if useStatStickBundle or isCrossConfigMelee or useTank2HBundle then
            local item = parseItem(raw, "candidate", false)
            if item ~= nil and not item.secret and not item.unreadable and item.sup == nil then
              if classifier.inspectItem(item.stats, "armour") then
                item.isShield = (loc == "INVTYPE_SHIELD")
                item.pricedVec = buildPricedVec(item.stats, pricedList, false, false)
                item.bagKey = (raw.bag ~= nil and raw.slot ~= nil)
                  and ("b" .. tostring(raw.bag) .. "s" .. tostring(raw.slot))
                  or ("idx" .. tostring(idx))
                bundleOHArmour[#bundleOHArmour + 1] = item
              end
            end
          end
        else
          local isWeapon = (loc ~= nil and BS.WEAPON_EQUIP_LOCS[loc])
            or slotHint == 16 or slotHint == 17 or linesHaveWeaponDps(raw.lines)
          if not isWeapon and slotHint ~= nil then
            local item = parseItem(raw, "candidate", false)
            if item ~= nil and not item.secret and not item.unreadable and item.sup == nil then
              if classifier.inspectItem(item.stats, "armour") then
                item.pricedVec = buildPricedVec(item.stats, pricedList, false, false)
                item.bagKey = (raw.bag ~= nil and raw.slot ~= nil)
                  and ("b" .. tostring(raw.bag) .. "s" .. tostring(raw.slot))
                  or ("idx" .. tostring(idx))
                if slotHint == 11 or slotHint == 12 or loc == "INVTYPE_FINGER" then
                  candsByPair.finger[#candsByPair.finger + 1] = item
                elseif slotHint == 13 or slotHint == 14 or loc == "INVTYPE_TRINKET" then
                  candsByPair.trinket[#candsByPair.trinket + 1] = item
                elseif lockedSlots[slotHint] == nil and BS.SLOT_WORDS[slotHint] ~= nil then
                  candsBySingleSlot[slotHint] = candsBySingleSlot[slotHint] or {}
                  candsBySingleSlot[slotHint][#candsBySingleSlot[slotHint] + 1] = item
                end
              end
            end
          end
        end
      else
        if isStatStickProfile and not isRangedOrRelic then
          local candIs2H = (loc == "INVTYPE_2HWEAPON") or (loc == nil and linesHaveTwoHand(raw.lines))
          local candIs1HMH = (loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONMAINHAND")
          local candIs1HOH = (loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONOFFHAND")
          if slot16Mode == "2h" and lockedSlots[16] == nil and candIs2H then
            acceptStatStickSlot = 16
          elseif slot16Mode == "1h" then
            if hunterDW and (candIs1HMH or candIs1HOH) then
              acceptHunterDW = true
            elseif lockedSlots[16] == nil and candIs1HMH then
              acceptStatStickSlot = 16
            end
          end
        end

        if modeledSlot16 and lockedSlots[16] == nil and not isRangedOrRelic
          and not linesHaveWandOrThrown(raw.lines) then
          local candIs2H = (loc == "INVTYPE_2HWEAPON") or (loc == nil and linesHaveTwoHand(raw.lines))
          local candIs1HMH = (loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONMAINHAND")
            or (loc == nil and slotHint == 16 and not candIs2H)
          if slot16Mode == "2h" and candIs2H then
            acceptModeledSlot = 16
          elseif slot16Mode == "1h" and candIs1HMH then
            acceptModeledSlot = 16
          end
        elseif modeledSlot18 and lockedSlots[18] == nil
          and (loc == "INVTYPE_RANGED" or loc == "INVTYPE_RANGEDRIGHT" or slotHint == 18)
          and loc ~= "INVTYPE_THROWN" and loc ~= "INVTYPE_RELIC"
          and not linesHaveWandOrThrown(raw.lines) then
          acceptModeledSlot = 18
        end

        if acceptStatStickSlot ~= nil or acceptHunterDW then
          local item = parseItem(raw, "candidate", true)
          if item ~= nil and not item.secret and not item.unreadable and item.sup == nil then
            local okWords = classifier.inspectItem(item.stats, "statStick")
            if okWords then
              item.isStatStickWeapon = true
              item.pricedVec = buildPricedVec(item.stats, pricedList, true, false)
              item.bagKey = (raw.bag ~= nil and raw.slot ~= nil)
                and ("b" .. tostring(raw.bag) .. "s" .. tostring(raw.slot))
                or ("idx" .. tostring(idx))
              if acceptHunterDW then
                candsByDW[#candsByDW + 1] = item
              else
                candsBySingleSlot[acceptStatStickSlot] = candsBySingleSlot[acceptStatStickSlot] or {}
                candsBySingleSlot[acceptStatStickSlot][#candsBySingleSlot[acceptStatStickSlot] + 1] = item
              end
            end
          end
        elseif acceptModeledSlot ~= nil then
          local item = parseItem(raw, "candidate", true)
          if item ~= nil and not item.secret and not item.unreadable and item.sup == nil
            and item.stats.WandDps == nil then
            local okWords = classifier.inspectItem(item.stats, "modeled")
            if okWords then
              item.isModeledWeapon = true
              item.pricedVec = buildPricedVec(item.stats, pricedList, false, false)
              item.bagKey = (raw.bag ~= nil and raw.slot ~= nil)
                and ("b" .. tostring(raw.bag) .. "s" .. tostring(raw.slot))
                or ("idx" .. tostring(idx))
              candsBySingleSlot[acceptModeledSlot] = candsBySingleSlot[acceptModeledSlot] or {}
              candsBySingleSlot[acceptModeledSlot][#candsBySingleSlot[acceptModeledSlot] + 1] = item
            end
          end
        else
          local isWeapon = isRangedOrRelic
            or (loc ~= nil and BS.WEAPON_EQUIP_LOCS[loc])
            or slotHint == 16 or slotHint == 18
            or (slotHint == 17 and (lockedSlots[17] == "weapon_locked" or hunterDW or isRogueDW))
            or linesHaveWeaponDps(raw.lines)

          if not isWeapon and slotHint ~= nil then
            local item = parseItem(raw, "candidate", false)
            if item ~= nil and not item.secret and not item.unreadable and item.sup == nil then
              local okWords = classifier.inspectItem(item.stats, "armour")
              if okWords then
                item.pricedVec = buildPricedVec(item.stats, pricedList, false, false)
                item.bagKey = (raw.bag ~= nil and raw.slot ~= nil)
                  and ("b" .. tostring(raw.bag) .. "s" .. tostring(raw.slot))
                  or ("idx" .. tostring(idx))
                if slotHint == 11 or slotHint == 12 or loc == "INVTYPE_FINGER" then
                  candsByPair.finger[#candsByPair.finger + 1] = item
                elseif slotHint == 13 or slotHint == 14 or loc == "INVTYPE_TRINKET" then
                  candsByPair.trinket[#candsByPair.trinket + 1] = item
                elseif lockedSlots[slotHint] == nil and BS.SLOT_WORDS[slotHint] ~= nil then
                  candsBySingleSlot[slotHint] = candsBySingleSlot[slotHint] or {}
                  candsBySingleSlot[slotHint][#candsBySingleSlot[slotHint] + 1] = item
                end
              end
            end
          end
        end
      end
    end
  end

  -- Build active stages
  local stages = {}
  for _, s in ipairs(SINGLE_SEARCH_SLOTS) do
    if lockedSlots[s] == nil and not (hunterDW and (s == 16 or s == 17))
      and not (useWeaponBundle and (s == 16 or s == 17)) then
      local cands = candsBySingleSlot[s]
      if type(cands) == "table" and #cands > 0 then
        local pruned = pruneSingleCandidates(cands, pricedList)
        if #pruned > 0 then
          stages[#stages + 1] = makeSingleStage(s, parsedWorn[s], pruned, pricedList)
        end
      end
    end
  end

  if useWeaponBundle then
    if useTank2HBundle and #bundle1HMH == 0 then
      lockedSlots[16] = "weapon_locked"
      lockedSlots[17] = "weapon_locked"
      weaponBlocker = (#bundleOHArmour > 0) and BS.TANK_2H_NO_1H_NOTE or BS.TANK_2H_NO_WEAPONS_NOTE
    else
      local allow2H = useStatStickBundle or isCrossConfigMelee
      local bundleStage = makeWeaponBundleStage(
        parsedWorn[16], parsedWorn[17], worn16Is2H, worn17IsWeapon,
        bundle2H, bundle1HMH, bundleOHWeapon, bundleOHArmour,
        pricedList, usePhysicalBundle, allow2H, canDW, baseWeaponCfg, useTank2HBundle
      )
      if #bundleStage.options > 1 then
        stages[#stages + 1] = bundleStage
      end
    end
  end

  if hunterDW and #candsByDW > 0 then
    local l16, l17 = lockedSlots[16] ~= nil, lockedSlots[17] ~= nil
    if (not l16) and (not l17) then
      stages[#stages + 1] = makeDualWieldPairStage(16, 17, parsedWorn[16], parsedWorn[17], candsByDW, pricedList)
    elseif not l16 then
      local mhCands = {}
      for _, c in ipairs(candsByDW) do
        if c.equipLoc == "INVTYPE_WEAPON" or c.equipLoc == "INVTYPE_WEAPONMAINHAND" then
          mhCands[#mhCands + 1] = c
        end
      end
      local pruned = pruneSingleCandidates(mhCands, pricedList)
      if #pruned > 0 then stages[#stages + 1] = makeSingleStage(16, parsedWorn[16], pruned, pricedList) end
    elseif not l17 then
      local ohCands = {}
      for _, c in ipairs(candsByDW) do
        if c.equipLoc == "INVTYPE_WEAPON" or c.equipLoc == "INVTYPE_WEAPONOFFHAND" then
          ohCands[#ohCands + 1] = c
        end
      end
      local pruned = pruneSingleCandidates(ohCands, pricedList)
      if #pruned > 0 then stages[#stages + 1] = makeSingleStage(17, parsedWorn[17], pruned, pricedList) end
    end
  end

  for _, grp in ipairs(PAIR_GROUPS) do
    local s1, s2 = grp.slots[1], grp.slots[2]
    local cands = candsByPair[grp.kind]
    if #cands > 0 then
      local l1, l2 = lockedSlots[s1] ~= nil, lockedSlots[s2] ~= nil
      if (not l1) and (not l2) then
        stages[#stages + 1] = makePairStage(s1, s2, parsedWorn[s1], parsedWorn[s2], cands, pricedList)
      elseif (not l1) then
        local pruned = pruneSingleCandidates(cands, pricedList)
        if #pruned > 0 then
          stages[#stages + 1] = makeSingleStage(s1, parsedWorn[s1], pruned, pricedList)
        end
      elseif (not l2) then
        local pruned = pruneSingleCandidates(cands, pricedList)
        if #pruned > 0 then
          stages[#stages + 1] = makeSingleStage(s2, parsedWorn[s2], pruned, pricedList)
        end
      end
    end
  end

  if #stages == 0 then
    local r = makeBaseResult(authority, ctxKey, posture, lockedSlots)
    r.status = "nothing_searchable"
    r.cause = "no_bag_items"
    r.reason = weaponBlocker or "No equippable bag items found for searchable slots."
    r.weaponNote = weaponBlocker
    return r
  end

  -- ── Beam Search (K = 16, §5) ───────────────────────────────────────────────
  local K = (type(input.beamWidth) == "number" and input.beamWidth >= 1)
    and math.floor(input.beamWidth) or BS.DEFAULT_BEAM_WIDTH

  local initUniqueIDs = {}
  -- Seed Unique-Equipped IDs from locked worn slots (parsedWorn only holds unlocked slots)
  for s, raw in pairs(rawWorn) do
    if lockedSlots[s] ~= nil and type(raw) == "table" then
      local isUnique = raw.uniqueEquipped == true or BS.IsUniqueEquipped(raw.lines)
      local id = raw.id or itemIDFromLink(raw.link)
      if isUnique and id ~= nil and not safeIsSecret(id) then
        initUniqueIDs[id] = true
      end
    end
  end
  -- If a pair slot has one unlocked member and one locked member, the locked member is already in lockedSlots.
  -- If a pair slot has NO stage (zero bag cands), its worn items are also fixed, though they won't affect other slots.

  local evaluatedStates = 1
  local baseM, baseMeta = primaryScorer.baseM, primaryScorer.baseMeta
  if baseM == nil then
    baseM, baseMeta = primaryScorer.scoreDelta(nil)
  end
  local baseThreatM, baseThreatMeta = nil, nil
  if authority == "tank" then
    if threatScorer.baseM ~= nil then
      baseThreatM, baseThreatMeta = threatScorer.baseM, threatScorer.baseMeta
    else
      baseThreatM, baseThreatMeta = threatScorer.scoreDelta(nil)
    end
  end

  local initNet = {}
  if (usePhysicalBundle or useTank2HBundle) and baseWeaponCfg ~= nil then
    initNet._weaponCfg = baseWeaponCfg
  end

  local beam = {
    {
      swaps = {},
      swapCount = 0,
      swapKey = "",
      netDelta = initNet,
      usedUniqueIDs = initUniqueIDs,
      usedBagKeys = {},
      M = baseM,
      meta = baseMeta,
      M_surv = baseM,
      meta_surv = baseMeta,
      M_threat = baseThreatM,
      meta_threat = baseThreatMeta,
    },
  }

  -- (`isRanged` already computed above for Phase 0 stat-stick slot routing)

  for _, stage in ipairs(stages) do
    local nextCandidates = {}
    for _, st in ipairs(beam) do
      for _, opt in ipairs(stage.options) do
        -- Check Unique-Equipped and physical bag copy constraints
        local conflict = false
        for id in pairs(opt.uniqueIDs) do
          if st.usedUniqueIDs[id] then conflict = true; break end
        end
        if not conflict then
          for bk in pairs(opt.bagKeys) do
            if st.usedBagKeys[bk] then conflict = true; break end
          end
        end

        if not conflict then
          local newUIDs = {}
          for id in pairs(st.usedUniqueIDs) do newUIDs[id] = true end
          for id in pairs(opt.uniqueIDs) do newUIDs[id] = true end

          if opt.isWornOnly then
            local keptNet = st.netDelta
            if opt.weaponCfg ~= nil and keptNet._weaponCfg ~= opt.weaponCfg then
              keptNet = addDelta(st.netDelta, {})
              keptNet._weaponCfg = opt.weaponCfg
            end
            nextCandidates[#nextCandidates + 1] = {
              swaps = st.swaps,
              swapCount = st.swapCount,
              swapKey = st.swapKey,
              netDelta = keptNet,
              usedUniqueIDs = newUIDs,
              usedBagKeys = st.usedBagKeys,
              M = st.M,
              meta = st.meta,
              M_surv = st.M_surv,
              meta_surv = st.meta_surv,
              M_threat = st.M_threat,
              meta_threat = st.meta_threat,
            }
          else
            local newNet = addDelta(st.netDelta, opt.delta)
            if opt.weaponCfg ~= nil then
              newNet._weaponCfg = opt.weaponCfg
            end
            local m1, meta1 = primaryScorer.scoreDelta(newNet)
            local m2, meta2 = nil, nil
            if authority == "tank" and m1 ~= nil then
              m2, meta2 = threatScorer.scoreDelta(newNet)
            end
            evaluatedStates = evaluatedStates + 1

            if m1 ~= nil and (authority ~= "tank" or m2 ~= nil) then
              local newSwaps = {}
              for i = 1, #st.swaps do newSwaps[i] = st.swaps[i] end
              for i = 1, #opt.swaps do newSwaps[#newSwaps + 1] = opt.swaps[i] end

              local newBKs = {}
              for bk in pairs(st.usedBagKeys) do newBKs[bk] = true end
              for bk in pairs(opt.bagKeys) do newBKs[bk] = true end

              local newKey = (st.swapKey == "") and opt.key or (st.swapKey .. ";" .. opt.key)
              nextCandidates[#nextCandidates + 1] = {
                swaps = newSwaps,
                swapCount = #newSwaps,
                swapKey = newKey,
                netDelta = newNet,
                usedUniqueIDs = newUIDs,
                usedBagKeys = newBKs,
                M = m1,
                meta = meta1,
                M_surv = m1,
                meta_surv = meta1,
                M_threat = m2,
                meta_threat = meta2,
              }
            end
          end
        end
      end
    end

    if #nextCandidates > 0 then
      if authority == "tank" then
        beam = selectTankBeam(nextCandidates, K, posture)
      else
        beam = selectBucketedBeam(nextCandidates, K, authority, isRanged)
      end
    end
  end

  -- ── Set Gate (§6 — Downside-Gated Whole-Set Perturbation) ──────────────────
  local winner, winEv, winThreatEv = nil, nil, nil
  local tankPass1Won = false
  local bestFailedEv, bestFailedThreatEv = nil, nil

  if authority ~= "tank" then
    local ordered = {}
    for _, st in ipairs(beam) do
      if st.swapCount > 0 then ordered[#ordered + 1] = st end
    end
    table.sort(ordered, function(a, b) return betterState(a, b, "M") end)

    for _, st in ipairs(ordered) do
      local ev = primaryScorer.evaluateDelta(st.netDelta)
      if bestFailedEv == nil and type(ev) == "table" then bestFailedEv = ev end
      if evalPassesSingle(ev) then
        winner = st
        winEv = ev
        break
      end
    end
  else
    local frontier, nonFrontier = extractTankFrontier(beam)
    local evalCache = {}
    local function evalTankState(st)
      local c = evalCache[st]
      if c == nil then
        local sEv = primaryScorer.evaluateDelta(st.netDelta)
        local tEv = threatScorer.evaluateDelta(st.netDelta)
        c = { sEv = sEv or false, tEv = tEv or false }
        evalCache[st] = c
      end
      return c.sEv or nil, c.tEv or nil
    end

    local function tryPool(pool, sortField, requirePass1)
      local ordered = {}
      for _, st in ipairs(pool) do
        if st.swapCount > 0 then ordered[#ordered + 1] = st end
      end
      table.sort(ordered, function(a, b) return betterState(a, b, sortField) end)
      for _, st in ipairs(ordered) do
        local sEv, tEv = evalTankState(st)
        if bestFailedEv == nil and type(sEv) == "table" and type(tEv) == "table" then
          bestFailedEv, bestFailedThreatEv = sEv, tEv
        end
        if evalPassesTank(posture, sEv, tEv, requirePass1) then
          return st, sEv, tEv
        end
      end
      return nil
    end

    if posture == "threat-first" then
      winner, winEv, winThreatEv = tryPool(frontier, "M_threat", true)
      if winner ~= nil then
        tankPass1Won = true
      else
        winner, winEv, winThreatEv = tryPool(frontier, "M_surv", false)
      end
      if winner == nil and #nonFrontier > 0 then
        winner, winEv, winThreatEv = tryPool(nonFrontier, "M_threat", true)
        if winner ~= nil then
          tankPass1Won = true
        else
          winner, winEv, winThreatEv = tryPool(nonFrontier, "M_surv", false)
        end
      end
    else
      winner, winEv, winThreatEv = tryPool(frontier, "M_surv", false)
      if winner == nil and #nonFrontier > 0 then
        winner, winEv, winThreatEv = tryPool(nonFrontier, "M_surv", false)
      end
    end
  end

  if winner == nil then
    local r = makeBaseResult(authority, ctxKey, posture, lockedSlots)
    r.status = "about_even"
    r.cause = "under_gate"
    r.reason = "No swap set cleared the downside perturbation gate — keep what you're wearing."
    if weaponBlocker ~= nil then
      r.reason = r.reason .. " " .. weaponBlocker
    end
    r.weaponNote = weaponBlocker
    if authority == "tank" and bestFailedEv and bestFailedThreatEv then
      r.eval = {
        survival = formatSingleEval(bestFailedEv),
        threat = formatSingleEval(bestFailedThreatEv),
        posture = posture,
      }
    elseif bestFailedEv then
      r.eval = formatSingleEval(bestFailedEv)
    end
    r.stats = { evaluatedStates = evaluatedStates, rawSwapCount = 0, prunedSwaps = 0 }
    return r
  end

  -- ── Prune Pass on the Winner (§5) ──────────────────────────────────────────
  local rawSwapCount = #winner.swaps
  local prunedSwaps = 0

  if rawSwapCount >= 2 then
    local pruneEps = num(input.pruneEps) and input.pruneEps or BS.DEFAULT_PRUNE_EPS
    local pruneBudget = num(input.pruneBudget) and input.pruneBudget or BS.DEFAULT_PRUNE_BUDGET
    local useThreatPrimary = (authority == "tank" and tankPass1Won)
    local origPrimaryM = useThreatPrimary and winner.M_threat or winner.M
    local origCritCapped = (authority == "tank" and winner.meta_surv and winner.meta_surv.critTakenPct == 0)

    local function revertWeaponCfgForDrop(net, entry)
      if not (usePhysicalBundle or useTank2HBundle) or type(baseWeaponCfg) ~= "table" then return end
      if entry.isCrossConfigBundle then
        net._weaponCfg = baseWeaponCfg
        return
      end
      local curCfg = net._weaponCfg
      if type(curCfg) ~= "table" then return end
      local copy = {}
      for k, v in pairs(curCfg) do copy[k] = v end
      if entry.physSlot == 16 then
        copy.mhDps = baseWeaponCfg.mhDps
        copy.mhSpeed = baseWeaponCfg.mhSpeed
        copy.is2H = baseWeaponCfg.is2H
        copy.isDagger = baseWeaponCfg.isDagger
      elseif entry.physSlot == 17 then
        copy.hasOH = baseWeaponCfg.hasOH
        copy.ohDps = baseWeaponCfg.ohDps
        copy.ohSpeed = baseWeaponCfg.ohSpeed
        copy.activeDW = baseWeaponCfg.activeDW
        copy.ohIsShield = baseWeaponCfg.ohIsShield
      end
      net._weaponCfg = copy
    end

    local marginal = {}
    local crossIndices, crossSwaps = {}, {}
    for i, sw in ipairs(winner.swaps) do
      if sw.crossConfigBundle == true then
        crossIndices[#crossIndices + 1] = i
        crossSwaps[#crossSwaps + 1] = sw
      else
        local physSlot = ((usePhysicalBundle or useTank2HBundle) and (sw.equipSlot == 16 or sw.equipSlot == 17)) and sw.equipSlot or nil
        local entry = {
          indices = { i },
          delta = sw.delta,
          sortSlot = sw.equipSlot,
          physSlot = physSlot,
        }
        local minusNet = subDelta(winner.netDelta, entry.delta)
        revertWeaponCfgForDrop(minusNet, entry)
        local mMinus = useThreatPrimary
          and threatScorer.scoreDelta(minusNet)
          or primaryScorer.scoreDelta(minusNet)
        entry.loss = (mMinus ~= nil and origPrimaryM > 0)
          and ((origPrimaryM - mMinus) / origPrimaryM)
          or math.huge
        marginal[#marginal + 1] = entry
      end
    end
    if #crossIndices > 0 then
      local cDelta = {}
      local maxSlot = 0
      for _, sw in ipairs(crossSwaps) do
        cDelta = addDelta(cDelta, sw.delta)
        if sw.equipSlot > maxSlot then maxSlot = sw.equipSlot end
      end
      local entry = {
        indices = crossIndices,
        delta = cDelta,
        sortSlot = maxSlot,
        isCrossConfigBundle = true,
      }
      local minusNet = subDelta(winner.netDelta, entry.delta)
      revertWeaponCfgForDrop(minusNet, entry)
      local mMinus = useThreatPrimary
        and threatScorer.scoreDelta(minusNet)
        or primaryScorer.scoreDelta(minusNet)
      entry.loss = (mMinus ~= nil and origPrimaryM > 0)
        and ((origPrimaryM - mMinus) / origPrimaryM)
        or math.huge
      marginal[#marginal + 1] = entry
    end

    table.sort(marginal, function(a, b)
      if math.abs(a.loss - b.loss) > 1e-12 then return a.loss < b.loss end
      return a.sortSlot > b.sortSlot
    end)

    local activeSwaps = {}
    for i = 1, #winner.swaps do activeSwaps[i] = winner.swaps[i] end
    local curNet = winner.netDelta

    local dropped = {}
    for _, entry in ipairs(marginal) do
      local dropCount = #entry.indices
      if entry.loss <= pruneEps and (#activeSwaps - prunedSwaps) > dropCount then
        local trialNet = subDelta(curNet, entry.delta)
        revertWeaponCfgForDrop(trialNet, entry)
        local tSurvM, tSurvMeta = primaryScorer.scoreDelta(trialNet)
        local tThreatM = (authority == "tank") and threatScorer.scoreDelta(trialNet) or nil
        local trialPrimaryM = useThreatPrimary and tThreatM or tSurvM

        if trialPrimaryM ~= nil and (authority ~= "tank" or (tSurvM ~= nil and tThreatM ~= nil)) then
          local cumLoss = (origPrimaryM - trialPrimaryM) / origPrimaryM
          local breaksCap = origCritCapped and (tSurvMeta == nil or tSurvMeta.critTakenPct > 0)

          if cumLoss <= pruneBudget + 1e-12 and not breaksCap then
            if authority ~= "tank" then
              local trialEv = primaryScorer.evaluateDelta(trialNet)
              if evalPassesSingle(trialEv) then
                for _, idx in ipairs(entry.indices) do dropped[idx] = true end
                curNet = trialNet
                winEv = trialEv
                prunedSwaps = prunedSwaps + dropCount
              end
            else
              local trialSEv = primaryScorer.evaluateDelta(trialNet)
              local trialTEv = threatScorer.evaluateDelta(trialNet)
              if evalPassesTank(posture, trialSEv, trialTEv, tankPass1Won) then
                for _, idx in ipairs(entry.indices) do dropped[idx] = true end
                curNet = trialNet
                winEv = trialSEv
                winThreatEv = trialTEv
                prunedSwaps = prunedSwaps + dropCount
              end
            end
          end
        end
      end
    end

    if prunedSwaps > 0 then
      local keptSwaps = {}
      for i = 1, #activeSwaps do
        if not dropped[i] then keptSwaps[#keptSwaps + 1] = activeSwaps[i] end
      end
      winner = { swaps = keptSwaps, netDelta = curNet }
    end
  end

  -- ── Build Final Result ─────────────────────────────────────────────────────
  local swapsOut = {}
  local ignoredSeen, ignoredAll = {}, {}
  for _, sw in ipairs(winner.swaps) do
    local cand = sw.cand
    local worn = sw.worn
    if sw.unequip or cand == nil then
      local slotKind = (worn and worn.isRangedStatStick and "rangedStatStick")
        or (worn and worn.isStatStickWeapon and "statStick")
        or (worn and worn.isModeledWeapon and ((sw.equipSlot == 17) and "modeledOH" or "modeled"))
        or "armour"
      local swIgnored = classifier.swapIgnoredWords({}, worn and worn.stats or {}, slotKind)
      for _, w in ipairs(swIgnored) do
        if not ignoredSeen[w] then
          ignoredSeen[w] = true
          ignoredAll[#ignoredAll + 1] = w
        end
      end
      swapsOut[#swapsOut + 1] = {
        equipSlot = sw.equipSlot,
        slotWord = BS.SLOT_WORDS[sw.equipSlot] or "slot",
        unequip = true,
        bag = nil,
        slot = nil,
        link = nil,
        name = nil,
        id = nil,
        icon = nil,
        wornLink = worn and worn.link or nil,
        wornName = worn and worn.name or nil,
        wornId = worn and worn.id or nil,
        ignored = swIgnored,
      }
    else
      local slotKind = cand.isWand and "wand"
        or (cand.isRangedStatStick and "rangedStatStick")
        or (cand.isStatStickWeapon and "statStick")
        or (cand.isModeledWeapon and ((sw.equipSlot == 17) and "modeledOH" or "modeled"))
        or "armour"
      local swIgnored = classifier.swapIgnoredWords(cand.stats, worn and worn.stats or {}, slotKind)
      for _, w in ipairs(swIgnored) do
        if not ignoredSeen[w] then
          ignoredSeen[w] = true
          ignoredAll[#ignoredAll + 1] = w
        end
      end
      swapsOut[#swapsOut + 1] = {
        equipSlot = sw.equipSlot,
        slotWord = BS.SLOT_WORDS[sw.equipSlot] or "slot",
        bag = cand.bag,
        slot = cand.slot,
        link = cand.link,
        name = cand.name,
        id = cand.id,
        icon = cand.icon,
        wornLink = worn and worn.link or nil,
        wornName = worn and worn.name or nil,
        wornId = worn and worn.id or nil,
        ignored = swIgnored,
      }
    end
  end

  table.sort(swapsOut, function(a, b) return a.equipSlot < b.equipSlot end)
  classifier.sortIgnored(ignoredAll)

  local ignoredText = nil
  if #ignoredAll > 0 then
    local labels = {}
    for i, w in ipairs(ignoredAll) do labels[i] = orderStatLabel(w) end
    ignoredText = "Ignored (not measured): " .. table.concat(labels, ", ")
  end

  local res = makeBaseResult(authority, ctxKey, posture, lockedSlots)
  res.status = "proposal"
  res.reason = (#swapsOut == 1) and "Found 1 beneficial swap." or ("Found " .. tostring(#swapsOut) .. " beneficial swaps.")
  res.swaps = swapsOut
  res.ignored = ignoredAll
  res.ignoredText = ignoredText
  res.weaponNote = weaponBlocker
  res.stats = {
    evaluatedStates = evaluatedStates,
    rawSwapCount = rawSwapCount,
    prunedSwaps = prunedSwaps,
  }
  if authority == "tank" then
    res.eval = {
      survival = formatSingleEval(winEv),
      threat = formatSingleEval(winThreatEv),
      posture = posture,
    }
    res.gainText = formatGainText("tank", winEv, winThreatEv)
  else
    res.eval = formatSingleEval(winEv)
    res.gainText = formatGainText(authority, winEv)
  end
  local VE = type(pkg) == "table" and type(pkg.Models) == "table" and pkg.Models.VerdictEvidence or nil
  if type(VE) == "table" and type(VE.EvaluateBestSet) == "function" then
    local okE, ev = pcall(VE.EvaluateBestSet, res, spec, totals)
    if okE and type(ev) == "table" then
      res.evidence = ev
      if type(VE.FormatBestSetFooter) == "function" then
        local okF, footer = pcall(VE.FormatBestSetFooter, ev)
        if okF and type(footer) == "string" and footer ~= "" then
          res.confidenceText = footer
        end
      end
    end
  end
  return res
end

-- ── Live Client Reader: BS.SearchLive ────────────────────────────────────────

local function coerceField(v)
  if v == nil then return true, nil end
  if safeIsSecret(v) then return false, nil end
  if type(v) == "string" then
    return true, v
  end
  local ok, s = pcall(tostring, v)
  if not ok then return false, nil end
  return true, s
end

local function readItemLinesLive(link)
  local cTip = rawget(_G, "C_TooltipInfo")
  if type(cTip) == "table" and type(cTip.GetHyperlink) == "function" then
    local ok, data = pcall(cTip.GetHyperlink, link, nil, nil, true)
    if ok and not safeIsSecret(data) and type(data) == "table"
      and not safeIsSecret(data.lines) and type(data.lines) == "table" then
      local out = {}
      local n = math.min(#data.lines, 40)
      for i = 1, n do
        local ln = data.lines[i]
        local l = nil
        if safeIsSecret(ln) then
          l = nil
        elseif type(ln) == "table" then
          local lok, lt = coerceField(ln.leftText)
          local rok, rt = coerceField(ln.rightText)
          if lok and rok then
            l = lt or ""
            if rt ~= nil and rt ~= "" then l = l .. "  " .. rt end
          end
        elseif type(ln) == "string" then
          local sok, s = coerceField(ln)
          if sok then l = s end
        end
        if l then
          l = trim(l)
          if l ~= "" then out[#out + 1] = l end
        end
      end
      return out
    end
  end
  return nil
end

local function equipLocOf(id)
  if type(id) ~= "number" then return nil end
  local cItem = rawget(_G, "C_Item")
  if type(cItem) == "table" and type(cItem.GetItemInfoInstant) == "function" then
    local ok, _, _, _, loc = pcall(cItem.GetItemInfoInstant, id)
    if ok and not safeIsSecret(loc) then return loc end
  end
  local giii = rawget(_G, "GetItemInfoInstant")
  if type(giii) == "function" then
    local ok, _, _, _, loc = pcall(giii, id)
    if ok and not safeIsSecret(loc) then return loc end
  end
  return nil
end

local function itemNameLive(link, lines)
  local cItem = rawget(_G, "C_Item")
  if type(cItem) == "table" and type(cItem.GetItemInfo) == "function" then
    local ok, n = pcall(cItem.GetItemInfo, link)
    if ok and type(n) == "string" and n ~= "" and not safeIsSecret(n) then return n end
  end
  local bn = itemNameFromLink(link)
  if type(bn) == "string" and bn ~= "" then return bn end
  if type(lines) == "table" and type(lines[1]) == "string" and not safeIsSecret(lines[1]) then
    return trim(deColour(lines[1]))
  end
  return nil
end

local function itemIconLive(id, infoIcon)
  if infoIcon ~= nil and not safeIsSecret(infoIcon) then return infoIcon end
  if type(id) ~= "number" then return nil end
  local cItem = rawget(_G, "C_Item")
  if type(cItem) == "table" and type(cItem.GetItemIconByID) == "function" then
    local ok, ic = pcall(cItem.GetItemIconByID, id)
    if ok and not safeIsSecret(ic) then return ic end
  end
  local gi = rawget(_G, "GetItemIcon")
  if type(gi) == "function" then
    local ok, ic = pcall(gi, id)
    if ok and not safeIsSecret(ic) then return ic end
  end
  return nil
end

-- ── The live search's tooltip-line cache (audit R-29) ─────────────────────
-- `cachedLines` used to own a fresh table per SearchLive call, so every click
-- re-parsed the tooltip lines of every candidate in the bags — the most
-- expensive per-item work in the search, thrown away and redone each time.
-- The cache is the module's now, so a second search over the same bags reads
-- what the first one already parsed.
--
-- It is INVALIDATED, not trusted: bag and equipment changes mark it dirty
-- through the pack's own pkg.WatchEvents seam, and the flag is consumed by the
-- next search. A flag rather than a rebuild on each event is the coalescing —
-- a bag update fires once per slot, and one wipe before the next search is the
-- same answer as a hundred wipes during the burst.
local liveLineCache = {}
local liveLineCacheDirty = false

local function invalidateLiveLineCache()
  liveLineCacheDirty = true
end

--- Drop whatever the cache holds if anything has moved since it was filled.
local function refreshLiveLineCache()
  if liveLineCacheDirty then
    liveLineCache = {}
    liveLineCacheDirty = false
  end
  return liveLineCache
end

--- Live client search: refuses combat, reads equipped slots 1..18 and bags 0..NUM_BAG_SLOTS
--- (never bank bags), and runs `BS.FindBestSet`.
function BS.SearchLive(opts)
  opts = type(opts) == "table" and opts or {}

  if inCombat() then
    local r = makeBaseResult(nil, nil, nil, {})
    r.status, r.cause, r.reason = "blocked", "combat", "Best in Bags cannot search while in combat."
    return r
  end

  local CA = rawget(_G, "ChestAdvisor")
  local V = rawget(_G, "Verdict")

  local spec = opts.spec
  if spec == nil and type(CA) == "table" and type(CA.buildSpec) == "function" then
    local ok, s = pcall(CA.buildSpec)
    if ok then spec = s end
  end
  -- Live Efficient Strikes rank (rogues only; PlayerTraits, outside the
  -- pure model). EnrichSpec returns a copy and leaves the spec untouched
  -- on any failure, so Physical's baked fallback applies. Enriched once
  -- per search, before any prepareScorer call.
  local PTModels = type(pkg) == "table" and pkg.Models or nil
  local PT = type(PTModels) == "table" and PTModels.PlayerTraits or nil
  if type(spec) == "table" and type(PT) == "table" and type(PT.EnrichSpec) == "function" then
    local okE, enriched = pcall(PT.EnrichSpec, spec)
    if okE and type(enriched) == "table" then spec = enriched end
  end

  local totals = opts.totals
  if totals == nil and type(CA) == "table" and type(CA._totals) == "function" then
    local ok, t = pcall(CA._totals)
    if ok then totals = t end
  end

  local lineCache = refreshLiveLineCache()
  local function cachedLines(link)
    if type(link) ~= "string" then return nil end
    local hit = lineCache[link]
    if hit ~= nil then return hit end
    local ls = readItemLinesLive(link)
    if ls ~= nil then
      lineCache[link] = ls
    end
    return ls
  end

  local function apiStats(link)
    if type(CA) == "table" and type(CA._apiStatsOf) == "function" then
      local ok, a = pcall(CA._apiStatsOf, link)
      if ok then return a end
    elseif type(V) == "table" and type(V.apiStats) == "function" then
      local ok, words, _, unmapped = pcall(V.apiStats, link)
      if ok and type(words) == "table" then
        return { words = words, unmapped = unmapped }
      end
    end
    return nil
  end

  -- Scan worn slots 1..18
  local wornBySlot = {}
  local getInvLink = rawget(_G, "GetInventoryItemLink")
  local getInvID = rawget(_G, "GetInventoryItemID")
  for s = 1, 18 do
    local link = nil
    local sec = false
    if type(getInvLink) == "function" then
      local okL, l = pcall(getInvLink, "player", s)
      if not okL or safeIsSecret(l) then
        sec = true
      elseif type(l) == "string" and l ~= "" then
        link = l
      end
    end
    if sec then
      wornBySlot[s] = { equipSlot = s, secret = true }
    elseif link ~= nil then
      local id = itemIDFromLink(link)
      if id == nil and type(getInvID) == "function" then
        local okI, iv = pcall(getInvID, "player", s)
        if okI and not safeIsSecret(iv) and type(iv) == "number" then id = iv end
      end
      local lines = cachedLines(link)
      wornBySlot[s] = {
        equipSlot = s,
        equipLoc = equipLocOf(id),
        link = link,
        id = id,
        name = itemNameLive(link, lines),
        lines = lines,
        api = apiStats(link),
      }
    elseif type(getInvID) == "function" then
      local okI, iv = pcall(getInvID, "player", s)
      if not okI or safeIsSecret(iv) or type(iv) == "number" then
        wornBySlot[s] = { equipSlot = s, id = (not safeIsSecret(iv) and type(iv) == "number") and iv or nil, secret = true }
      end
    end
  end

  -- Build bank-bag exclusion set unconditionally
  local bankSet = {}
  local bankList = DEFAULT_BANK_BAGS
  if type(CA) == "table" and type(CA._bankBags) == "function" then
    local okB, b = pcall(CA._bankBags)
    if okB and type(b) == "table" then bankList = b end
  end
  for _, b in ipairs(bankList) do bankSet[b] = true end

  local numBagSlots = rawget(_G, "NUM_BAG_SLOTS")
  local maxBag = (type(numBagSlots) == "number" and numBagSlots >= 0 and numBagSlots <= 4) and numBagSlots or 4

  local cCont = rawget(_G, "C_Container")
  local cPlayer = rawget(_G, "C_PlayerInfo")
  local legNumSlots = rawget(_G, "GetContainerNumSlots")
  local legGetLink = rawget(_G, "GetContainerItemLink")

  local bagItems = {}
  for bag = 0, maxBag do
    if not bankSet[bag] then
      local count = 0
      if type(cCont) == "table" and type(cCont.GetContainerNumSlots) == "function" then
        local okN, n = pcall(cCont.GetContainerNumSlots, bag)
        if okN and not safeIsSecret(n) and type(n) == "number" then count = n end
      elseif type(legNumSlots) == "function" then
        local okN, n = pcall(legNumSlots, bag)
        if okN and not safeIsSecret(n) and type(n) == "number" then count = n end
      end

      for slot = 1, count do
        local link, id, iconFileID = nil, nil, nil
        if type(cCont) == "table" and type(cCont.GetContainerItemInfo) == "function" then
          local okI, res = pcall(cCont.GetContainerItemInfo, bag, slot)
          if okI and not safeIsSecret(res) and type(res) == "table" then
            if not safeIsSecret(res.hyperlink) and type(res.hyperlink) == "string" then
              link = res.hyperlink
            end
            if not safeIsSecret(res.itemID) and type(res.itemID) == "number" then
              id = res.itemID
            end
            if not safeIsSecret(res.iconFileID) then
              iconFileID = res.iconFileID
            end
          end
        elseif type(legGetLink) == "function" then
          local okL, l = pcall(legGetLink, bag, slot)
          if okL and not safeIsSecret(l) and type(l) == "string" then link = l end
        end

        if type(link) == "string" and link ~= "" then
          id = id or itemIDFromLink(link)
          local canUseV = nil
          if type(cPlayer) == "table" and type(cPlayer.CanUseItem) == "function" and type(id) == "number" then
            local okCU, cu = pcall(cPlayer.CanUseItem, id)
            if okCU and not safeIsSecret(cu) then canUseV = cu end
          end
          if canUseV ~= false then
            local lines = cachedLines(link)
            bagItems[#bagItems + 1] = {
              bag = bag,
              slot = slot,
              equipLoc = equipLocOf(id),
              link = link,
              id = id,
              name = itemNameLive(link, lines),
              icon = itemIconLive(id, iconFileID),
              lines = lines,
              api = apiStats(link),
              canUse = canUseV,
            }
          end
        end
      end
    end
  end

  return BS.FindBestSet({
    spec = spec,
    totals = totals,
    wornBySlot = wornBySlot,
    bagItems = bagItems,
    bearFormVerified = opts.bearFormVerified,
    beamWidth = opts.beamWidth,
    pruneEps = opts.pruneEps,
    pruneBudget = opts.pruneBudget,
  })
end

-- Bag and equipment changes invalidate the live search's line cache (audit
-- R-29). One registration, on the pack's own pkg.WatchEvents seam — never a
-- second hand-rolled event frame — and the handler only marks the flag: the
-- next search does the wiping, so a burst of BAG_UPDATEs costs one assignment
-- each instead of one rebuild each.
if type(pkg.WatchEvents) == "function" then
  pkg.WatchEvents({
    events = { "BAG_UPDATE", "PLAYER_EQUIPMENT_CHANGED" },
    onEvent = function(_, event)
      if event == "BAG_UPDATE" or event == "PLAYER_EQUIPMENT_CHANGED" then
        invalidateLiveLineCache()
      end
    end,
  })
end

pkg.Models.BestSet = BS
return BS
