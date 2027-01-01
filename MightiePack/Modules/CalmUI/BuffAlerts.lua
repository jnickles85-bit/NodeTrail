-- MightiePack Calm UI — Out-of-Combat Missing Buff Alerts.
-- Watches known class self buffs, party/raid buffs, and weapon poisons/imbues
-- strictly out of combat (zero 16001 Secret Values taint). Uses a Blizzard
-- RegisterStateDriver("[combat] hide; show") parent gate so secure click-to-cast
-- pills vanish automatically the instant combat starts with zero blocked calls.

local _, pkg = ...
local C = pkg.CalmUI
local T = pkg.Theme
if type(C) ~= "table" or type(T) ~= "table" then return end

local BA = {}
BA.needsReloadOnDisable = false
C.BuffAlerts = BA

local MAX_PILLS = 6
local PILL_W = 148
local PILL_H = 44
local PILL_GAP = 8
local ICON_SIZE = 28
local DEFAULT_Y = -110

-- Short, readable pill captions for common Classic/Forever buff names.
local SHORT_LABELS = {
  ["Power Word: Fortitude"] = "Fortitude",
  ["Divine Spirit"]         = "Spirit",
  ["Inner Fire"]            = "Inner Fire",
  ["Shadowform"]            = "Shadowform",
  ["Arcane Intellect"]      = "Intellect",
  ["Ice Armor"]             = "Ice Armor",
  ["Frost Armor"]           = "Frost Armor",
  ["Mage Armor"]            = "Mage Armor",
  ["Mark of the Wild"]      = "Mark",
  ["Thorns"]                = "Thorns",
  ["Righteous Fury"]        = "Right. Fury",
  ["Devotion Aura"]         = "Devo Aura",
  ["Retribution Aura"]      = "Ret Aura",
  ["Concentration Aura"]    = "Conc Aura",
  ["Sanctity Aura"]         = "Sanc Aura",
  ["Shadow Resistance Aura"] = "Shadow Aura",
  ["Frost Resistance Aura"] = "Frost Aura",
  ["Fire Resistance Aura"]  = "Fire Aura",
  ["Blessing of Kings"]     = "BoK",
  ["Blessing of Might"]     = "BoM",
  ["Blessing of Wisdom"]    = "BoW",
  ["Blessing of Salvation"] = "BoSalv",
  ["Blessing of Sanctuary"] = "BoSanc",
  ["Blessing of Light"]     = "BoL",
  ["Lightning Shield"]      = "Shield",
  ["Windfury Weapon"]       = "Windfury",
  ["Flametongue Weapon"]    = "Flametongue",
  ["Frostbrand Weapon"]     = "Frostbrand",
  ["Rockbiter Weapon"]      = "Rockbiter",
  ["Demon Armor"]           = "Demon Armor",
  ["Demon Skin"]            = "Demon Skin",
  ["Aspect of the Hawk"]    = "Hawk",
  ["Aspect of the Monkey"]  = "Monkey",
  ["Aspect of the Cheetah"] = "Cheetah",
  ["Aspect of the Pack"]    = "Pack",
  ["Aspect of the Wild"]    = "Wild",
  ["Aspect of the Beast"]   = "Beast",
  ["Trueshot Aura"]         = "Trueshot",
}

local function makeSet(list)
  local s = {}
  for _, v in ipairs(list) do s[v] = true end
  return s
end

-- Class buff definitions. Checked in order per class.
-- kind = "group" | "self" | "weapon_imbue" | "rogue_poison"
-- spells = priority-ordered castable spell names; satisfiedBy = aura names that count as active.
local CLASS_RULES = {
  PRIEST = {
    {
      key = "PRIEST_FORTITUDE",
      kind = "group",
      spells = { "Power Word: Fortitude" },
      satisfiedBy = makeSet({ "Power Word: Fortitude", "Prayer of Fortitude" }),
    },
    {
      key = "PRIEST_SPIRIT",
      kind = "group",
      manaOnly = true,
      spells = { "Divine Spirit" },
      satisfiedBy = makeSet({ "Divine Spirit", "Prayer of Spirit" }),
    },
    {
      key = "PRIEST_INNER_FIRE",
      kind = "self",
      spells = { "Inner Fire" },
      satisfiedBy = makeSet({ "Inner Fire" }),
    },
    {
      key = "PRIEST_SHADOWFORM",
      kind = "self",
      spells = { "Shadowform" },
      satisfiedBy = makeSet({ "Shadowform" }),
    },
  },
  MAGE = {
    {
      key = "MAGE_INTELLECT",
      kind = "group",
      manaOnly = true,
      spells = { "Arcane Intellect" },
      satisfiedBy = makeSet({ "Arcane Intellect", "Arcane Brilliance" }),
    },
    {
      key = "MAGE_ARMOR",
      kind = "self",
      family = "MAGE_ARMOR",
      spells = { "Ice Armor", "Mage Armor", "Frost Armor" },
      satisfiedBy = makeSet({ "Ice Armor", "Mage Armor", "Frost Armor" }),
    },
  },
  DRUID = {
    {
      key = "DRUID_MARK",
      kind = "group",
      spells = { "Mark of the Wild" },
      satisfiedBy = makeSet({ "Mark of the Wild", "Gift of the Wild" }),
    },
    {
      key = "DRUID_THORNS",
      kind = "self",
      spells = { "Thorns" },
      satisfiedBy = makeSet({ "Thorns" }),
    },
  },
  PALADIN = {
    {
      key = "PALADIN_RF",
      kind = "self",
      tankOnly = true,
      spells = { "Righteous Fury" },
      satisfiedBy = makeSet({ "Righteous Fury" }),
    },
    {
      key = "PALADIN_AURA",
      kind = "self",
      family = "PALADIN_AURA",
      checkShapeshift = true,
      spells = {
        "Devotion Aura", "Retribution Aura", "Concentration Aura",
        "Sanctity Aura", "Shadow Resistance Aura", "Frost Resistance Aura",
        "Fire Resistance Aura",
      },
      satisfiedBy = makeSet({
        "Devotion Aura", "Retribution Aura", "Concentration Aura",
        "Sanctity Aura", "Shadow Resistance Aura", "Frost Resistance Aura",
        "Fire Resistance Aura",
      }),
    },
    {
      key = "PALADIN_BLESSING",
      kind = "group",
      family = "PALADIN_BLESSING",
      spells = {
        "Blessing of Kings", "Blessing of Might", "Blessing of Wisdom",
        "Blessing of Salvation", "Blessing of Sanctuary", "Blessing of Light",
      },
      satisfiedBy = makeSet({
        "Blessing of Kings", "Blessing of Might", "Blessing of Wisdom",
        "Blessing of Salvation", "Blessing of Sanctuary", "Blessing of Light",
        "Greater Blessing of Kings", "Greater Blessing of Might",
        "Greater Blessing of Wisdom", "Greater Blessing of Salvation",
        "Greater Blessing of Sanctuary", "Greater Blessing of Light",
      }),
    },
  },
  SHAMAN = {
    {
      key = "SHAMAN_IMBUE",
      kind = "weapon_imbue",
      family = "SHAMAN_IMBUE",
      spells = { "Windfury Weapon", "Flametongue Weapon", "Frostbrand Weapon", "Rockbiter Weapon" },
    },
    {
      key = "SHAMAN_SHIELD",
      kind = "self",
      spells = { "Lightning Shield" },
      satisfiedBy = makeSet({ "Lightning Shield", "Water Shield", "Earth Shield" }),
    },
  },
  WARLOCK = {
    {
      key = "WARLOCK_ARMOR",
      kind = "self",
      spells = { "Demon Armor", "Demon Skin" },
      satisfiedBy = makeSet({ "Demon Armor", "Demon Skin" }),
    },
  },
  HUNTER = {
    {
      key = "HUNTER_ASPECT",
      kind = "self",
      family = "HUNTER_ASPECT",
      spells = {
        "Aspect of the Hawk", "Aspect of the Monkey", "Aspect of the Cheetah",
        "Aspect of the Pack", "Aspect of the Wild", "Aspect of the Beast",
      },
      satisfiedBy = makeSet({
        "Aspect of the Hawk", "Aspect of the Monkey", "Aspect of the Cheetah",
        "Aspect of the Pack", "Aspect of the Wild", "Aspect of the Beast",
      }),
    },
    {
      key = "HUNTER_TRUESHOT",
      kind = "self",
      spells = { "Trueshot Aura" },
      satisfiedBy = makeSet({ "Trueshot Aura" }),
    },
  },
  ROGUE = {
    {
      key = "ROGUE_POISON",
      kind = "rogue_poison",
    },
  },
}

-- Map spell name -> pick-one family key (and normalize Greater Blessing -> single Blessing).
local SPELL_TO_FAMILY = {}
local GREATER_TO_SINGLE = {
  ["Greater Blessing of Kings"]     = "Blessing of Kings",
  ["Greater Blessing of Might"]     = "Blessing of Might",
  ["Greater Blessing of Wisdom"]    = "Blessing of Wisdom",
  ["Greater Blessing of Salvation"] = "Blessing of Salvation",
  ["Greater Blessing of Sanctuary"] = "Blessing of Sanctuary",
  ["Greater Blessing of Light"]     = "Blessing of Light",
}

for _, rules in pairs(CLASS_RULES) do
  for _, rule in ipairs(rules) do
    if rule.family and rule.spells then
      for _, sp in ipairs(rule.spells) do
        SPELL_TO_FAMILY[sp] = rule.family
      end
    end
  end
end
for gName in pairs(GREATER_TO_SINGLE) do
  SPELL_TO_FAMILY[gName] = "PALADIN_BLESSING"
end

local POISON_PREFIXES = {
  "instant poison",
  "deadly poison",
  "crippling poison",
  "mind-numbing poison",
  "wound poison",
}

BA._knownSpells = {}
BA._knownIcons = {}
BA._passiveSpells = {}
BA._enabled = false
BA._pending = false
BA._pendingHide = false
BA._ticker = nil

local function call(obj, name, ...)
  local f = type(obj) == "table" and obj[name]
  if type(f) ~= "function" then return false end
  local ok, a, b, c, d = pcall(f, obj, ...)
  if not ok then return false end
  return true, a, b, c, d
end

local function isSecret(v)
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn)
  if not ok or res then return true end
  return false
end

local function ensureCfg()
  local cfg = C.GetConfig()
  if type(cfg.buffAlerts) ~= "table" then
    cfg.buffAlerts = {}
  end
  if type(cfg.buffAlerts.lastCast) ~= "table" then
    cfg.buffAlerts.lastCast = {}
  end
  return cfg.buffAlerts
end

local function getPlayerClass()
  local uc = rawget(_G, "UnitClass")
  if type(uc) ~= "function" then return nil end
  local ok, _, tok = pcall(uc, "player")
  if ok and not isSecret(tok) and type(tok) == "string" then
    return tok
  end
  return nil
end

function BA.IsQuietNow()
  if inCombat() then return true end

  local uacFn = rawget(_G, "UnitAffectingCombat")
  if type(uacFn) == "function" then
    local ok, comb = pcall(uacFn, "player")
    if ok and not isSecret(comb) and comb then return true end
  end

  local encFn = rawget(_G, "IsEncounterInProgress")
  if type(encFn) == "function" then
    local ok, enc = pcall(encFn)
    if ok and not isSecret(enc) and enc then return true end
  end

  local deadFn = rawget(_G, "UnitIsDeadOrGhost")
  if type(deadFn) == "function" then
    local ok, dead = pcall(deadFn, "player")
    if ok and not isSecret(dead) and dead then return true end
  end

  local taxiFn = rawget(_G, "UnitOnTaxi")
  if type(taxiFn) == "function" then
    local ok, taxi = pcall(taxiFn, "player")
    if ok and not isSecret(taxi) and taxi then return true end
  end

  local restFn = rawget(_G, "IsResting")
  if type(restFn) == "function" then
    local okR, resting = pcall(restFn)
    if okR and not isSecret(resting) and resting then
      local instFn = rawget(_G, "IsInInstance")
      local inInst = false
      if type(instFn) == "function" then
        local okI, inst = pcall(instFn)
        if okI and not isSecret(inst) and inst then inInst = true end
      end
      if not inInst then return true end
    end
  end

  return false
end

local function resolveSpellNameAndIcon(spellID)
  if type(spellID) ~= "number" then return nil, nil end
  local cs = rawget(_G, "C_Spell")
  if type(cs) == "table" and type(cs.GetSpellInfo) == "function" then
    local ok, info = pcall(cs.GetSpellInfo, spellID)
    if ok and type(info) == "table" and not isSecret(info.name) then
      return info.name, info.iconID
    end
  end
  local gsi = rawget(_G, "GetSpellInfo")
  if type(gsi) == "function" then
    local ok, name, _, icon = pcall(gsi, spellID)
    if ok and not isSecret(name) then
      return name, icon
    end
  end
  return nil, nil
end

-- Passive spells (talents like Omen of Clarity) sit in the spellbook next to the castable
-- ones, but a passive can never be satisfied by a click — it must never become an alert
-- candidate. 16001 answers on the item struct this file already reads:
-- C_SpellBook.GetSpellBookItemInfo(slot, bank).isPassive (the same field shipped addons
-- read on this client — Mastercraft Fishing.lua, Zygor Skills-RankUpgrade.lua). The
-- classic-era global IsPassiveSpell(slot, "spell") is the fallback for the legacy
-- spellbook path (or a client that omits the field). If neither answers, the item counts
-- as castable — the pre-existing behaviour, never a silently hidden real buff.
local function spellItemIsPassive(info, slot)
  if type(info) == "table" then
    local flag = info.isPassive
    if flag ~= nil and not isSecret(flag) then return flag == true end
  end
  local fn = rawget(_G, "IsPassiveSpell")
  if type(fn) == "function" then
    local ok, res = pcall(fn, slot, "spell")
    if ok and not isSecret(res) then return res == true end
  end
  return false
end

function BA.ScanSpellbook()
  local known = {}
  local icons = {}
  local passive = {}

  local csb = rawget(_G, "C_SpellBook")
  local enumTbl = rawget(_G, "Enum")
  local bank = type(enumTbl) == "table" and type(enumTbl.SpellBookSpellBank) == "table"
    and enumTbl.SpellBookSpellBank.Player or 0
  local spellEnum = type(enumTbl) == "table" and type(enumTbl.SpellBookItemType) == "table"
    and enumTbl.SpellBookItemType.Spell or 1

  if type(csb) == "table" and type(csb.GetNumSpellBookSkillLines) == "function"
    and type(csb.GetSpellBookSkillLineInfo) == "function" then
    local okN, numLines = pcall(csb.GetNumSpellBookSkillLines)
    if okN and type(numLines) == "number" then
      for i = 1, numLines do
        local okL, line = pcall(csb.GetSpellBookSkillLineInfo, i)
        if okL and type(line) == "table" and not line.isGuild and line.offSpecID == nil then
          local offset = tonumber(line.itemIndexOffset) or 0
          local count = tonumber(line.numSpellBookItems) or 0
          for slot = offset + 1, offset + count do
            local okI, info = pcall(csb.GetSpellBookItemInfo, slot, bank)
            if okI and type(info) == "table" then
              local it = info.itemType
              local isSpell = (it == spellEnum or it == "SPELL")
              if isSpell then
                local name = not isSecret(info.name) and info.name or nil
                local icon = not isSecret(info.iconID) and info.iconID or nil
                if (not name or name == "") and type(csb.GetSpellBookItemName) == "function" then
                  local okNm, nm = pcall(csb.GetSpellBookItemName, slot, bank)
                  if okNm and not isSecret(nm) then name = nm end
                end
                if not icon and type(csb.GetSpellBookItemTexture) == "function" then
                  local okIc, ic = pcall(csb.GetSpellBookItemTexture, slot, bank)
                  if okIc and not isSecret(ic) then icon = ic end
                end
                if (not name or not icon) and type(info.spellID) == "number" then
                  local rn, ri = resolveSpellNameAndIcon(info.spellID)
                  if not name then name = rn end
                  if not icon then icon = ri end
                end
                if type(name) == "string" and name ~= "" then
                  if spellItemIsPassive(info, slot) then
                    passive[name] = true
                  else
                    known[name] = true
                    if icon and not icons[name] then icons[name] = icon end
                  end
                end
              end
            end
          end
        end
      end
    end
  else
    -- Legacy spellbook fallback.
    local numTabsFn = rawget(_G, "GetNumSpellTabs")
    local tabInfoFn = rawget(_G, "GetSpellTabInfo")
    local itemInfoFn = rawget(_G, "GetSpellBookItemInfo")
    local itemNameFn = rawget(_G, "GetSpellBookItemName")
    local itemTexFn = rawget(_G, "GetSpellBookItemTexture")
    if type(numTabsFn) == "function" and type(tabInfoFn) == "function"
      and type(itemInfoFn) == "function" and type(itemNameFn) == "function" then
      local okT, nTabs = pcall(numTabsFn)
      if okT and type(nTabs) == "number" then
        for t = 1, nTabs do
          local okI, _, _, offset, numSlots, _, offspecID = pcall(tabInfoFn, t)
          if okI and offspecID == nil and type(offset) == "number" and type(numSlots) == "number" then
            for slot = offset + 1, offset + numSlots do
              local okB, bookType = pcall(itemInfoFn, slot, "spell")
              if okB and bookType == "SPELL" then
                local okNm, nm = pcall(itemNameFn, slot, "spell")
                if okNm and type(nm) == "string" and nm ~= "" then
                  if spellItemIsPassive(nil, slot) then
                    passive[nm] = true
                  else
                    known[nm] = true
                    if type(itemTexFn) == "function" and not icons[nm] then
                      local okIc, ic = pcall(itemTexFn, slot, "spell")
                      if okIc and ic then icons[nm] = ic end
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
  end

  BA._knownSpells = known
  BA._knownIcons = icons
  BA._passiveSpells = passive
  return known
end

function BA.RecordCast(spellName)
  if type(spellName) ~= "string" or spellName == "" then return false end
  local family = SPELL_TO_FAMILY[spellName]
  if not family then return false end
  local canonical = GREATER_TO_SINGLE[spellName] or spellName
  local cfg = ensureCfg()
  cfg.lastCast[family] = canonical
  return true
end

local function hasActiveShapeshiftInSet(nameSet)
  local nFn = rawget(_G, "GetNumShapeshiftForms")
  local iFn = rawget(_G, "GetShapeshiftFormInfo")
  if type(nFn) ~= "function" or type(iFn) ~= "function" then return false end
  local okN, count = pcall(nFn)
  if not okN or type(count) ~= "number" then return false end
  for i = 1, count do
    local okI, _, active, _, spellID = pcall(iFn, i)
    if okI and active and type(spellID) == "number" then
      local name = resolveSpellNameAndIcon(spellID)
      if type(name) == "string" and nameSet[name] then
        return true
      end
    end
  end
  return false
end

function BA.UnitHasAnyAura(unit, nameSet, checkShapeshift)
  if inCombat() then return true end
  if type(nameSet) ~= "table" then return false end

  local cua = rawget(_G, "C_UnitAuras")
  if type(cua) == "table" and type(cua.GetBuffDataByIndex) == "function" then
    for i = 1, 40 do
      local ok, aura = pcall(cua.GetBuffDataByIndex, unit, i)
      -- Fail CLOSED if 16001 locks auras behind Secret Values (e.g. boss pull
      -- or encounter start before player enters combat) so we never flash false alerts.
      if not ok then return true end
      if aura == nil then break end
      if isSecret(aura) then return true end
      if type(aura) == "table" then
        local nm = aura.name
        if isSecret(nm) then return true end
        if type(nm) == "string" and nameSet[nm] then
          return true
        end
      end
    end
  else
    local ub = rawget(_G, "UnitBuff")
    if type(ub) == "function" then
      for i = 1, 40 do
        local ok, nm = pcall(ub, unit, i)
        if not ok then return true end
        if nm == nil then break end
        if isSecret(nm) then return true end
        if type(nm) == "string" and nameSet[nm] then
          return true
        end
      end
    end
  end

  if checkShapeshift and unit == "player" and hasActiveShapeshiftInSet(nameSet) then
    return true
  end

  return false
end

local function unitNameSafe(unit)
  local fn = rawget(_G, "UnitName")
  if type(fn) ~= "function" then return unit end
  local ok, name = pcall(fn, unit)
  if ok and not isSecret(name) and type(name) == "string" and name ~= "" then
    return name
  end
  return unit
end

local function unitIsEligible(unit, manaOnly)
  local existsFn = rawget(_G, "UnitExists")
  if type(existsFn) == "function" then
    local ok, ex = pcall(existsFn, unit)
    if not ok or isSecret(ex) or not ex then return false end
  end

  local connFn = rawget(_G, "UnitIsConnected")
  if type(connFn) == "function" then
    local ok, conn = pcall(connFn, unit)
    if ok and not isSecret(conn) and not conn then return false end
  end

  local deadFn = rawget(_G, "UnitIsDeadOrGhost")
  if type(deadFn) == "function" then
    local ok, dead = pcall(deadFn, unit)
    if ok and not isSecret(dead) and dead then return false end
  end

  local visFn = rawget(_G, "UnitIsVisible")
  if type(visFn) == "function" then
    local ok, vis = pcall(visFn, unit)
    if ok and not isSecret(vis) and not vis then return false end
  end

  local uacFn = rawget(_G, "UnitAffectingCombat")
  if type(uacFn) == "function" then
    local ok, comb = pcall(uacFn, unit)
    if ok and not isSecret(comb) and comb then return false end
  end

  if manaOnly then
    local ptFn = rawget(_G, "UnitPowerType")
    if type(ptFn) == "function" then
      local ok, pt = pcall(ptFn, unit)
      if ok and not isSecret(pt) and pt ~= 0 then return false end
    end
    local pmFn = rawget(_G, "UnitPowerMax")
    if type(pmFn) == "function" then
      local ok, pm = pcall(pmFn, unit, 0)
      if ok and not isSecret(pm) and type(pm) == "number" and pm <= 0 then return false end
    end
  end

  return true
end

local function collectGroupUnits()
  local units = { "player" }
  local inRaidFn = rawget(_G, "IsInRaid")
  local inGroupFn = rawget(_G, "IsInGroup")
  local uiuFn = rawget(_G, "UnitIsUnit")
  local isRaid = false
  if type(inRaidFn) == "function" then
    local ok, r = pcall(inRaidFn)
    if ok and not isSecret(r) and r then isRaid = true end
  end

  if isRaid then
    local nFn = rawget(_G, "GetNumGroupMembers")
    local n = 0
    if type(nFn) == "function" then
      local ok, v = pcall(nFn)
      if ok and type(v) == "number" then n = v end
    end
    for i = 1, math.min(40, n) do
      local u = "raid" .. i
      local isMe = false
      if type(uiuFn) == "function" then
        local ok, same = pcall(uiuFn, u, "player")
        if ok and not isSecret(same) and same then isMe = true end
      end
      if not isMe then units[#units + 1] = u end
    end
  else
    local isGrp = false
    if type(inGroupFn) == "function" then
      local ok, g = pcall(inGroupFn)
      if ok and not isSecret(g) and g then isGrp = true end
    end
    if isGrp then
      local subFn = rawget(_G, "GetNumSubgroupMembers")
      local n = 4
      if type(subFn) == "function" then
        local ok, v = pcall(subFn)
        if ok and type(v) == "number" and v > 0 then n = v end
      end
      for i = 1, math.min(4, n) do
        units[#units + 1] = "party" .. i
      end
    end
  end

  return units
end

local function pickKnownSpell(rule)
  if type(rule.spells) ~= "table" then return nil end
  if rule.family then
    local cfg = ensureCfg()
    local remembered = cfg.lastCast[rule.family]
    if type(remembered) == "string" and BA._knownSpells[remembered] then
      return remembered
    end
  end
  for _, sp in ipairs(rule.spells) do
    if BA._knownSpells[sp] then
      return sp
    end
  end
  return nil
end

local function isPoisonName(name)
  if type(name) ~= "string" then return false end
  local low = name:lower()
  for _, prefix in ipairs(POISON_PREFIXES) do
    if low:sub(1, #prefix) == prefix then
      return true
    end
  end
  return false
end

local function itemNameFromHyperlink(link)
  if type(link) ~= "string" or isSecret(link) then return nil end
  return link:match("%[(.-)%]")
end

local function queryItemInfo(fn, query)
  if type(fn) ~= "function" or query == nil then return nil, nil end
  local ok, nm, _, _, _, _, _, _, _, _, ic = pcall(fn, query)
  if not ok then return nil, nil end
  local name = (not isSecret(nm) and type(nm) == "string" and nm ~= "") and nm or nil
  local icon = (not isSecret(ic)) and ic or nil
  return name, icon
end

local function findBagPoison()
  local cc = rawget(_G, "C_Container")
  local ci = rawget(_G, "C_Item")
  local cGetItemInfo = (type(ci) == "table" and type(ci.GetItemInfo) == "function") and ci.GetItemInfo or nil
  local numBags = tonumber(rawget(_G, "NUM_BAG_SLOTS")) or 4
  local legacyGii = rawget(_G, "GetItemInfo")

  for bag = 0, numBags do
    local numSlots = 0
    if type(cc) == "table" and type(cc.GetContainerNumSlots) == "function" then
      local ok, n = pcall(cc.GetContainerNumSlots, bag)
      if ok and type(n) == "number" then numSlots = n end
    else
      local legacySlots = rawget(_G, "GetContainerNumSlots")
      if type(legacySlots) == "function" then
        local ok, n = pcall(legacySlots, bag)
        if ok and type(n) == "number" then numSlots = n end
      end
    end

    for slot = 1, numSlots do
      local itemName, icon = nil, nil
      if type(cc) == "table" and type(cc.GetContainerItemInfo) == "function" then
        local ok, info = pcall(cc.GetContainerItemInfo, bag, slot)
        if ok and type(info) == "table" then
          icon = not isSecret(info.iconFileID) and info.iconFileID or nil
          local link = (not isSecret(info.hyperlink) and type(info.hyperlink) == "string") and info.hyperlink or nil
          local itemID = (not isSecret(info.itemID)) and info.itemID or nil
          local query = itemID or link
          -- N-01: resolve via C_Item.GetItemInfo first (Forever 16001 omits
          -- legacy GetItemInfo and does not guarantee info.itemName), then
          -- parse hyperlink brackets, then legacy GetItemInfo last.
          if cGetItemInfo and query ~= nil then
            local nm, ic = queryItemInfo(cGetItemInfo, query)
            if nm then itemName = nm end
            if not icon and ic then icon = ic end
          end
          if not itemName and link then
            itemName = itemNameFromHyperlink(link)
          end
          if (not itemName or not icon) and legacyGii and query ~= nil then
            local nm, ic = queryItemInfo(legacyGii, query)
            if not itemName and nm then itemName = nm end
            if not icon and ic then icon = ic end
          end
          if not itemName and not isSecret(info.itemName) and type(info.itemName) == "string" then
            itemName = info.itemName
          end
        end
      else
        local legacyLink = rawget(_G, "GetContainerItemLink")
        if type(legacyLink) == "function" then
          local okL, link = pcall(legacyLink, bag, slot)
          if okL and not isSecret(link) and type(link) == "string" then
            if cGetItemInfo then
              itemName, icon = queryItemInfo(cGetItemInfo, link)
            end
            if not itemName then
              itemName = itemNameFromHyperlink(link)
            end
            if (not itemName or not icon) and legacyGii then
              local nm, ic = queryItemInfo(legacyGii, link)
              if not itemName and nm then itemName = nm end
              if not icon and ic then icon = ic end
            end
          end
        end
      end

      if isPoisonName(itemName) then
        return true, icon, itemName
      end
    end
  end
  return false, nil, nil
end

function BA.ComputeMissing()
  if BA.IsQuietNow() then return {} end

  local classTok = getPlayerClass()
  local rules = classTok and CLASS_RULES[classTok]
  if type(rules) ~= "table" then return {} end

  local out = {}
  local groupUnits = nil

  for _, rule in ipairs(rules) do
    if rule.kind == "rogue_poison" then
      local hasPoison, poisonIcon = findBagPoison()
      if hasPoison then
        local gwe = rawget(_G, "GetWeaponEnchantInfo")
        local ginv = rawget(_G, "GetInventoryItemID")
        local ohFn = rawget(_G, "OffhandHasWeapon")
        local hasMH, hasOH = false, false
        if type(gwe) == "function" then
          local ok, mh, _, _, _, oh = pcall(gwe)
          if ok then
            if not isSecret(mh) then hasMH = mh == true end
            if not isSecret(oh) then hasOH = oh == true end
          end
        end
        local mhEquipped = false
        if type(ginv) == "function" then
          local okM, mhId = pcall(ginv, "player", 16)
          if okM and not isSecret(mhId) and mhId ~= nil then mhEquipped = true end
        end
        local ohEquipped = false
        if type(ohFn) == "function" then
          local okO, ohW = pcall(ohFn)
          if okO and not isSecret(ohW) and ohW == true then ohEquipped = true end
        end
        if mhEquipped and not hasMH then
          out[#out + 1] = {
            key = "ROGUE_POISON_MH",
            kind = "rogue_poison",
            label = "MH Poison",
            fullName = "Main Hand Poison Missing",
            icon = poisonIcon,
            openBags = true,
          }
        end
        if ohEquipped and not hasOH then
          out[#out + 1] = {
            key = "ROGUE_POISON_OH",
            kind = "rogue_poison",
            label = "OH Poison",
            fullName = "Off Hand Poison Missing",
            icon = poisonIcon,
            openBags = true,
          }
        end
      end
    elseif rule.kind == "weapon_imbue" then
      local spell = pickKnownSpell(rule)
      if spell then
        local ginv = rawget(_G, "GetInventoryItemID")
        local mhEquipped = false
        if type(ginv) == "function" then
          local okM, mhId = pcall(ginv, "player", 16)
          if okM and not isSecret(mhId) and mhId ~= nil then mhEquipped = true end
        end
        local gwe = rawget(_G, "GetWeaponEnchantInfo")
        local hasMH = false
        if type(gwe) == "function" then
          local ok, mh = pcall(gwe)
          if ok and not isSecret(mh) and mh == true then hasMH = true end
        end
        if mhEquipped and not hasMH then
          out[#out + 1] = {
            key = rule.key,
            kind = "weapon_imbue",
            castSpell = spell,
            targetUnit = "player",
            label = SHORT_LABELS[spell] or spell,
            fullName = spell,
            icon = BA._knownIcons[spell],
            count = 1,
          }
        end
      end
    elseif rule.kind == "self" then
      local allowed = true
      if rule.tankOnly and not C.IsTankRole() then
        allowed = false
      end
      local spell = allowed and pickKnownSpell(rule) or nil
      if spell and not BA.UnitHasAnyAura("player", rule.satisfiedBy, rule.checkShapeshift) then
        out[#out + 1] = {
          key = rule.key,
          kind = "self",
          castSpell = spell,
          targetUnit = "player",
          label = SHORT_LABELS[spell] or spell,
          fullName = spell,
          icon = BA._knownIcons[spell],
          count = 1,
        }
      end
    elseif rule.kind == "group" then
      local spell = pickKnownSpell(rule)
      if spell then
        if not groupUnits then groupUnits = collectGroupUnits() end
        local missingUnits = {}
        local missingNames = {}
        for _, u in ipairs(groupUnits) do
          if unitIsEligible(u, rule.manaOnly)
            and not BA.UnitHasAnyAura(u, rule.satisfiedBy, false) then
            missingUnits[#missingUnits + 1] = u
            missingNames[#missingNames + 1] = unitNameSafe(u)
          end
        end
        if #missingUnits > 0 then
          local baseLabel = SHORT_LABELS[spell] or spell
          local isGroupCount = (#missingUnits > 1) or (missingUnits[1] ~= "player")
          out[#out + 1] = {
            key = rule.key,
            kind = "group",
            castSpell = spell,
            targetUnit = missingUnits[1],
            label = isGroupCount and (baseLabel .. " (" .. #missingUnits .. ")") or baseLabel,
            fullName = spell,
            icon = BA._knownIcons[spell],
            count = #missingUnits,
            missingNames = missingNames,
          }
        end
      end
    end
  end

  return out
end

-- ── UI Construction (Smoked Walnut & Double Gold, combat-gated) ─────────────

local function applySavedPosition(bar)
  if type(bar) ~= "table" then return end
  local cfg = ensureCfg()
  call(bar, "ClearAllPoints")
  local pos = cfg.pos
  if type(pos) == "table" and type(pos.point) == "string" then
    call(bar, "SetPoint", pos.point, rawget(_G, "UIParent"), pos.relPoint or pos.point,
      tonumber(pos.x) or 0, tonumber(pos.y) or DEFAULT_Y)
  else
    call(bar, "SetPoint", "TOP", rawget(_G, "UIParent"), "TOP", 0, DEFAULT_Y)
  end
end

local function savePosition(bar)
  if type(bar) ~= "table" then return end
  local ok, point, _, relPoint, x, y = call(bar, "GetPoint", 1)
  if not ok or type(point) ~= "string" then return end
  local cfg = ensureCfg()
  cfg.pos = {
    point = point,
    relPoint = type(relPoint) == "string" and relPoint or point,
    x = math.floor((tonumber(x) or 0) + 0.5),
    y = math.floor((tonumber(y) or DEFAULT_Y) + 0.5),
  }
end

local function paintEdges(edges, r, g, b, a)
  if type(edges) ~= "table" then return end
  for _, edge in ipairs(edges) do
    call(edge, "SetColorTexture", r, g, b, a)
  end
end

local function paintPillState(btn, hovered)
  if type(btn) ~= "table" then return end
  if hovered then
    local or1, og1, ob1, oa1 = T.Craft("goldBright", 1)
    paintEdges(btn._outerEdges, or1, og1, ob1, oa1)
    local ir1, ig1, ib1, ia1 = T.Craft("gold", 1)
    paintEdges(btn._innerEdges, ir1, ig1, ib1, ia1)
    if btn._hoverWash then call(btn._hoverWash, "Show") end
  else
    local or1, og1, ob1, oa1 = T.Craft("gold", 0.85)
    paintEdges(btn._outerEdges, or1, og1, ob1, oa1)
    local ir1, ig1, ib1, ia1 = T.Craft("goldDim", 0.90)
    paintEdges(btn._innerEdges, ir1, ig1, ib1, ia1)
    if btn._hoverWash then call(btn._hoverWash, "Hide") end
  end
end

local function makeBorderEdges(frame, inset)
  local edges = {}
  local ins = inset or 0
  local top = select(2, call(frame, "CreateTexture", nil, "BORDER"))
  if type(top) == "table" then
    call(top, "SetPoint", "TOPLEFT", frame, "TOPLEFT", ins, -ins)
    call(top, "SetPoint", "TOPRIGHT", frame, "TOPRIGHT", -ins, -ins)
    call(top, "SetHeight", 1)
    edges[#edges + 1] = top
  end
  local bot = select(2, call(frame, "CreateTexture", nil, "BORDER"))
  if type(bot) == "table" then
    call(bot, "SetPoint", "BOTTOMLEFT", frame, "BOTTOMLEFT", ins, ins)
    call(bot, "SetPoint", "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -ins, ins)
    call(bot, "SetHeight", 1)
    edges[#edges + 1] = bot
  end
  local left = select(2, call(frame, "CreateTexture", nil, "BORDER"))
  if type(left) == "table" then
    call(left, "SetPoint", "TOPLEFT", frame, "TOPLEFT", ins, -ins)
    call(left, "SetPoint", "BOTTOMLEFT", frame, "BOTTOMLEFT", ins, ins)
    call(left, "SetWidth", 1)
    edges[#edges + 1] = left
  end
  local right = select(2, call(frame, "CreateTexture", nil, "BORDER"))
  if type(right) == "table" then
    call(right, "SetPoint", "TOPRIGHT", frame, "TOPRIGHT", -ins, -ins)
    call(right, "SetPoint", "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -ins, ins)
    call(right, "SetWidth", 1)
    edges[#edges + 1] = right
  end
  return edges
end

local function showPillTooltip(btn)
  local item = btn and btn._item
  local gt = rawget(_G, "GameTooltip")
  if type(item) ~= "table" or type(gt) ~= "table" then return end
  call(gt, "SetOwner", btn, "ANCHOR_BOTTOM")
  local hr, hg, hb = T.R("hearthCream")
  call(gt, "AddLine", item.fullName or item.label or "Missing Buff", hr, hg, hb)

  local gr, gg, gb = T.Craft("gold", 1)
  if item.openBags then
    call(gt, "AddLine", "Click to open bags and apply poison", gr, gg, gb)
  elseif item.castSpell then
    if item.targetUnit and item.targetUnit ~= "player" then
      local targetName = item.missingNames and item.missingNames[1] or item.targetUnit
      call(gt, "AddLine", "Click to cast " .. item.castSpell .. " on " .. targetName, gr, gg, gb)
    else
      call(gt, "AddLine", "Click to cast " .. item.castSpell, gr, gg, gb)
    end
  end

  if type(item.missingNames) == "table" and #item.missingNames > 0 then
    local mr, mg, mb = T.R("ledgerMuted")
    local shown = {}
    local cap = math.min(8, #item.missingNames)
    for i = 1, cap do shown[#shown + 1] = item.missingNames[i] end
    local suffix = (#item.missingNames > cap) and (" +" .. (#item.missingNames - cap) .. " more") or ""
    call(gt, "AddLine", "Missing: " .. table.concat(shown, ", ") .. suffix, mr, mg, mb, true)
  end

  local dr, dg, db = T.R("ledgerDim")
  call(gt, "AddLine", "Right-drag to move", dr, dg, db)
  call(gt, "Show")
end

local function createPill(bar, index)
  local cf = rawget(_G, "CreateFrame")
  if type(cf) ~= "function" then return nil end
  local btn = cf("Button", "MightiePackCalmBuffPill" .. index, bar, "SecureActionButtonTemplate")
  if type(btn) ~= "table" then return nil end

  call(btn, "SetSize", PILL_W, PILL_H)
  call(btn, "RegisterForClicks", "LeftButtonDown", "LeftButtonUp")
  call(btn, "RegisterForDrag", "RightButton")

  local okBg, bg = call(btn, "CreateTexture", nil, "BACKGROUND")
  if okBg and type(bg) == "table" then
    local r, g, b, a = T.Craft("woodDeep", 0.94)
    call(bg, "SetColorTexture", r, g, b, a)
    call(bg, "SetAllPoints", btn)
  end
  btn._bg = bg

  local okHw, hw = call(btn, "CreateTexture", nil, "BACKGROUND")
  if okHw and type(hw) == "table" then
    local r, g, b, a = T.Craft("gold", 0.14)
    call(hw, "SetColorTexture", r, g, b, a)
    call(hw, "SetPoint", "TOPLEFT", btn, "TOPLEFT", 3, -3)
    call(hw, "SetPoint", "BOTTOMRIGHT", btn, "BOTTOMRIGHT", -3, 3)
    call(hw, "Hide")
  end
  btn._hoverWash = hw

  btn._outerEdges = makeBorderEdges(btn, 0)
  btn._innerEdges = makeBorderEdges(btn, 3)
  paintPillState(btn, false)

  local okSlot, slotBg = call(btn, "CreateTexture", nil, "BORDER")
  if okSlot and type(slotBg) == "table" then
    local r, g, b, a = T.Craft("barCavity", 1)
    call(slotBg, "SetColorTexture", r, g, b, a)
    call(slotBg, "SetSize", ICON_SIZE + 2, ICON_SIZE + 2)
    call(slotBg, "SetPoint", "LEFT", btn, "LEFT", 7, 0)
  end

  local okIc, icon = call(btn, "CreateTexture", nil, "ARTWORK")
  if okIc and type(icon) == "table" then
    call(icon, "SetSize", ICON_SIZE, ICON_SIZE)
    call(icon, "SetPoint", "LEFT", btn, "LEFT", 8, 0)
    local crop = type(T.tex) == "table" and T.tex.iconCrop
    if type(crop) == "table" then
      call(icon, "SetTexCoord", crop[1], crop[2], crop[3], crop[4])
    end
  end
  btn._icon = icon

  local lbl = T.Label(btn, T.font.body or "GameFontHighlight", "")
  if type(lbl) == "table" then
    local r, g, b, a = T.R("hearthCream")
    call(lbl, "SetTextColor", r, g, b, a)
    call(lbl, "SetPoint", "TOPLEFT", btn, "TOPLEFT", 44, -8)
    call(lbl, "SetPoint", "TOPRIGHT", btn, "TOPRIGHT", -8, -8)
    call(lbl, "SetJustifyH", "LEFT")
    call(lbl, "SetWordWrap", false)
    if type(T.TextShadow) == "function" then pcall(T.TextShadow, lbl, true) end
    if type(C.Fonts) == "table" and type(C.Fonts.ApplyFontString) == "function" then
      pcall(C.Fonts.ApplyFontString, lbl, "ui", 12)
    end
  end
  btn._label = lbl

  local sub = T.Label(btn, T.font.small or "GameFontHighlightSmall", "")
  if type(sub) == "table" then
    local r, g, b, a = T.R("ledgerMuted")
    call(sub, "SetTextColor", r, g, b, a)
    call(sub, "SetPoint", "BOTTOMLEFT", btn, "BOTTOMLEFT", 44, 8)
    call(sub, "SetPoint", "BOTTOMRIGHT", btn, "BOTTOMRIGHT", -8, 8)
    call(sub, "SetJustifyH", "LEFT")
    call(sub, "SetWordWrap", false)
    if type(T.TextShadow) == "function" then pcall(T.TextShadow, sub, false) end
    if type(C.Fonts) == "table" and type(C.Fonts.ApplyFontString) == "function" then
      pcall(C.Fonts.ApplyFontString, sub, "ui", 10)
    end
  end
  btn._subLabel = sub

  call(btn, "SetScript", "OnEnter", function(self)
    paintPillState(self, true)
    showPillTooltip(self)
  end)
  call(btn, "SetScript", "OnLeave", function(self)
    paintPillState(self, false)
    local gt = rawget(_G, "GameTooltip")
    if type(gt) == "table" then call(gt, "Hide") end
  end)
  call(btn, "SetScript", "OnDragStart", function()
    if not inCombat() then
      call(bar, "StartMoving")
    end
  end)
  call(btn, "SetScript", "OnDragStop", function()
    if not inCombat() then
      call(bar, "StopMovingOrSizing")
      savePosition(bar)
    end
  end)
  call(btn, "SetScript", "PostClick", function(self, _, down)
    if down then return end
    local item = self._item
    if type(item) == "table" and item.openBags and not inCombat() then
      local openFn = rawget(_G, "OpenAllBags")
      if type(openFn) == "function" then pcall(openFn) end
    end
  end)

  call(btn, "Hide")
  return btn
end

local function ensureFrames()
  if BA._bar then return BA._bar end
  local cf = rawget(_G, "CreateFrame")
  if type(cf) ~= "function" then return nil end

  local parent = rawget(_G, "UIParent")
  local gate = cf("Frame", "MightiePackCalmBuffGate", parent, "SecureHandlerStateTemplate")
  if type(gate) ~= "table" then return nil end
  call(gate, "SetAllPoints", parent)

  local regDriver = rawget(_G, "RegisterStateDriver")
  if type(regDriver) == "function" then
    pcall(regDriver, gate, "visibility", "[combat] hide; show")
  end
  BA._combatGate = gate

  local bar = cf("Frame", "MightiePackCalmBuffBar", gate)
  if type(bar) ~= "table" then return nil end
  call(bar, "SetFrameStrata", "MEDIUM")
  call(bar, "SetMovable", true)
  call(bar, "SetClampedToScreen", true)
  call(bar, "SetSize", PILL_W, PILL_H)
  applySavedPosition(bar)
  call(bar, "Hide")
  BA._bar = bar

  BA._buttons = {}
  for i = 1, MAX_PILLS do
    BA._buttons[i] = createPill(bar, i)
  end

  return bar
end

function BA.Refresh()
  if inCombat() then return end
  if not BA._enabled or not C.IsSubEnabled("buffAlerts") then
    if BA._bar then call(BA._bar, "Hide") end
    return
  end

  local bar = ensureFrames()
  if not bar then return end

  local missing = BA.ComputeMissing()
  local count = math.min(#missing, MAX_PILLS)
  if count == 0 then
    call(bar, "Hide")
    for i = 1, MAX_PILLS do
      local btn = BA._buttons[i]
      if btn then
        btn._item = nil
        call(btn, "Hide")
      end
    end
    return
  end

  local totalW = (count * PILL_W) + ((count - 1) * PILL_GAP)
  call(bar, "SetSize", totalW, PILL_H)

  for i = 1, MAX_PILLS do
    local btn = BA._buttons[i]
    if btn then
      local item = i <= count and missing[i] or nil
      if item then
        btn._item = item
        call(btn, "ClearAllPoints")
        local x = (i - 1) * (PILL_W + PILL_GAP)
        call(btn, "SetPoint", "LEFT", bar, "LEFT", x, 0)
        if btn._icon and item.icon then
          call(btn._icon, "SetTexture", item.icon)
        end
        if btn._label then
          call(btn._label, "SetText", item.label or "")
          if type(C.Fonts) == "table" and type(C.Fonts.ApplyFontString) == "function" then
            pcall(C.Fonts.ApplyFontString, btn._label, "ui", 12)
          end
        end
        if btn._subLabel then
          local hint = item.openBags and "Click for bags"
            or (item.kind == "group" and "Click to buff" or "Click to cast")
          call(btn._subLabel, "SetText", hint)
          if type(C.Fonts) == "table" and type(C.Fonts.ApplyFontString) == "function" then
            pcall(C.Fonts.ApplyFontString, btn._subLabel, "ui", 10)
          end
        end
        if item.castSpell then
          call(btn, "SetAttribute", "type", "spell")
          call(btn, "SetAttribute", "spell", item.castSpell)
          call(btn, "SetAttribute", "unit", item.targetUnit or "player")
        else
          call(btn, "SetAttribute", "type", "")
          call(btn, "SetAttribute", "spell", nil)
          call(btn, "SetAttribute", "unit", nil)
        end
        call(btn, "Show")
      else
        btn._item = nil
        call(btn, "SetAttribute", "type", "")
        call(btn, "SetAttribute", "spell", nil)
        call(btn, "SetAttribute", "unit", nil)
        call(btn, "Hide")
      end
    end
  end

  call(bar, "Show")
end

local function scheduleRefresh()
  if not BA._enabled or inCombat() then return end
  if BA._pending then return end
  local ct = rawget(_G, "C_Timer")
  if type(ct) == "table" and type(ct.After) == "function" then
    BA._pending = true
    local ok = pcall(ct.After, 0.12, function()
      BA._pending = false
      BA.Refresh()
    end)
    -- If the timer call itself failed, the callback never runs — clear
    -- the flag here or it latches and every later event-driven refresh
    -- returns early for the rest of the session (V31-05).
    if not ok then BA._pending = false end
  else
    BA.Refresh()
  end
end

local function inCombatLockdown()
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) ~= "function" then return false end
  local ok, v = pcall(fn)
  if not ok or v then return true end
  return false
end

local function ensureEventFrame()
  if BA._evFrame then return BA._evFrame end
  local cf = rawget(_G, "CreateFrame")
  if type(cf) ~= "function" then return nil end
  local f = cf("Frame")
  if type(f) ~= "table" then return nil end
  call(f, "SetScript", "OnEvent", function(_, ev, arg1, _, arg3)
    if not BA._enabled then
      -- N-06: an in-combat Disable defers bar:Hide() here so Blizzard's
      -- [combat] hide; show state driver cannot re-show stale pills on regen.
      -- Check InCombatLockdown directly so UnitAffectingCombat lag on
      -- PLAYER_REGEN_ENABLED cannot stall the pending hide.
      if BA._pendingHide and ev == "PLAYER_REGEN_ENABLED" and not inCombatLockdown() then
        BA._pendingHide = false
        if BA._bar then call(BA._bar, "Hide") end
        if BA._evFrame then call(BA._evFrame, "UnregisterAllEvents") end
      end
      return
    end
    if ev == "UNIT_SPELLCAST_SUCCEEDED" then
      if not isSecret(arg1) and arg1 == "player" and not isSecret(arg3) and type(arg3) == "number" then
        local name = resolveSpellNameAndIcon(arg3)
        if name then BA.RecordCast(name) end
      end
      return
    end
    if ev == "PLAYER_ENTERING_WORLD" or ev == "SPELLS_CHANGED" then
      BA.ScanSpellbook()
      scheduleRefresh()
      return
    end
    if ev == "UNIT_AURA" then
      if isSecret(arg1) or type(arg1) ~= "string" then return end
      if arg1 == "player" or arg1:sub(1, 5) == "party" or arg1:sub(1, 4) == "raid" then
        scheduleRefresh()
      end
      return
    end
    if ev == "UNIT_INVENTORY_CHANGED" then
      if not isSecret(arg1) and arg1 == "player" then scheduleRefresh() end
      return
    end
    scheduleRefresh()
  end)
  BA._evFrame = f
  return f
end

local EVENTS = {
  "PLAYER_ENTERING_WORLD",
  "SPELLS_CHANGED",
  "PLAYER_REGEN_ENABLED",
  "PLAYER_UPDATE_RESTING",
  "ENCOUNTER_START",
  "ENCOUNTER_END",
  "UNIT_AURA",
  "GROUP_ROSTER_UPDATE",
  "UNIT_INVENTORY_CHANGED",
  "BAG_UPDATE_DELAYED",
  "UPDATE_SHAPESHIFT_FORM",
  "PLAYER_ALIVE",
  "PLAYER_UNGHOST",
  "PLAYER_DEAD",
  "UNIT_SPELLCAST_SUCCEEDED",
}

function BA.ResetPosition()
  local cfg = ensureCfg()
  cfg.pos = nil
  if BA._bar and not inCombat() then
    applySavedPosition(BA._bar)
  end
end

function BA.Enable()
  BA._enabled = true
  BA._pendingHide = false
  ensureCfg()
  -- Secure frames cannot be built in combat on this client, and a failure
  -- here would be silent (EnableAll pcalls each sub) — so the build waits
  -- for the first out-of-combat Refresh, which the 5s ticker and the event
  -- path both reach, instead of erroring now (V31-04).
  if not inCombat() then ensureFrames() end
  local f = ensureEventFrame()
  if f then
    for _, ev in ipairs(EVENTS) do
      call(f, "RegisterEvent", ev)
    end
  end
  if not BA._ticker then
    local ct = rawget(_G, "C_Timer")
    if type(ct) == "table" and type(ct.NewTicker) == "function" then
      local ok, tk = pcall(ct.NewTicker, 5, function()
        if BA._enabled and not inCombat() then
          BA.Refresh()
        end
      end)
      if ok then BA._ticker = tk end
    end
  end
  BA.ScanSpellbook()
  if not inCombat() then
    BA.Refresh()
  end
end

function BA.Disable()
  BA._enabled = false
  if BA._ticker and type(BA._ticker.Cancel) == "function" then
    pcall(BA._ticker.Cancel, BA._ticker)
    BA._ticker = nil
  end
  if BA._bar and inCombat() then
    -- Cannot Hide() parent of SecureActionButtonTemplate pills in combat;
    -- keep only PLAYER_REGEN_ENABLED to hide and finish cleanup after combat (N-06).
    BA._pendingHide = true
    local f = ensureEventFrame()
    if f then
      call(f, "UnregisterAllEvents")
      call(f, "RegisterEvent", "PLAYER_REGEN_ENABLED")
    end
    return
  end
  BA._pendingHide = false
  if BA._evFrame then
    call(BA._evFrame, "UnregisterAllEvents")
  end
  if BA._bar then
    call(BA._bar, "Hide")
  end
end

C.RegisterSub("buffAlerts", BA)
