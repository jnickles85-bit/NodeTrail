-- MightiePack / Modules / GearRadar — Weakest-Slot Gear Radar (Phase 4 PR #1).
--
-- Scans all combat equipment slots out of combat, flags real, objective
-- upgrade targets (empty slots, armor material below your class's best,
-- outleveled item level or white/grey quality, and missing enchants), and
-- ranks your weakest slots to the top so you know what to target next.
--
-- Forever client boundaries:
--   * Out-of-combat live reader (`Scan`); serves cached snapshot during
--     `InCombatLockdown()`.
--   * Every client return screened with `issecretvalue` + `pcall`.
--   * Zero addon comms, zero NodeTrailDB access, zero vendored-file edits.
--   * Event invalidation arms on `ADDON_LOADED` (zero work before load).

local _, pkg = ...

local GR = {}
pkg.GearRadar = GR

GR.OUTLEVELED_GAP = 10      -- flag when playerLevel - ilvl >= 10
GR.ENCHANT_MIN_LEVEL = 20   -- only flag missing enchants at L20+
GR.QUALITY_MIN_LEVEL = 15   -- flag Poor/Common (white/grey) gear at L15+

-- Armor hierarchy matching Verdict.ARMOR_RANK (higher = heavier).
GR.ARMOR_RANK = { Cloth = 1, Leather = 2, Mail = 3, Plate = 4 }

-- Classes that use a Ranged weapon (vs Paladin/Shaman/Druid endgame relics).
local RANGED_WEAPON_CLASS = {
  HUNTER = true, WARRIOR = true, ROGUE = true,
  MAGE = true, WARLOCK = true, PRIEST = true,
}

-- 17 combat equipment slots in standard character-sheet order.
-- minEmptyLevel: minimum player level before an empty slot is flagged.
-- armorCheck: true on armor slots where class best-armor material applies (never Back).
-- enchantable: true when an enchant is expected at L20+.
GR.SLOTS = {
  { id = 1,  key = "Head",     label = "Head",      armorCheck = true,  enchantable = false, minEmptyLevel = 25 },
  { id = 2,  key = "Neck",     label = "Neck",      armorCheck = false, enchantable = false, minEmptyLevel = 25 },
  { id = 3,  key = "Shoulder", label = "Shoulder",  armorCheck = true,  enchantable = false, minEmptyLevel = 22 },
  { id = 15, key = "Back",     label = "Back",      armorCheck = false, enchantable = true,  minEmptyLevel = 10 },
  { id = 5,  key = "Chest",    label = "Chest",     armorCheck = true,  enchantable = true,  minEmptyLevel = 1  },
  { id = 9,  key = "Wrist",    label = "Wrist",     armorCheck = true,  enchantable = true,  minEmptyLevel = 5  },
  { id = 10, key = "Hands",    label = "Hands",     armorCheck = true,  enchantable = true,  minEmptyLevel = 8  },
  { id = 6,  key = "Waist",    label = "Waist",     armorCheck = true,  enchantable = false, minEmptyLevel = 5  },
  { id = 7,  key = "Legs",     label = "Legs",      armorCheck = true,  enchantable = false, minEmptyLevel = 1  },
  { id = 8,  key = "Feet",     label = "Feet",      armorCheck = true,  enchantable = true,  minEmptyLevel = 5  },
  { id = 11, key = "Finger1",  label = "Finger 1",  armorCheck = false, enchantable = false, minEmptyLevel = 18 },
  { id = 12, key = "Finger2",  label = "Finger 2",  armorCheck = false, enchantable = false, minEmptyLevel = 22 },
  { id = 13, key = "Trinket1", label = "Trinket 1", armorCheck = false, enchantable = false, minEmptyLevel = 35 },
  { id = 14, key = "Trinket2", label = "Trinket 2", armorCheck = false, enchantable = false, minEmptyLevel = 42 },
  { id = 16, key = "MainHand", label = "Main Hand", armorCheck = false, enchantable = true,  minEmptyLevel = 1  },
  { id = 17, key = "OffHand",  label = "Off Hand",  armorCheck = false, enchantable = false, minEmptyLevel = 15, offHand = true },
  { id = 18, key = "Ranged",   label = "Ranged",    armorCheck = false, enchantable = false, minEmptyLevel = 15, ranged = true },
}

-- ── Phase 4 PR #3: Gear Radar -> Forager bridge tables ────────────────────
-- Armor-slot identity lookup, built once from GR.SLOTS: only the slots whose
-- `armorCheck` is true (Head, Shoulder, Chest, Wrist, Hands, Waist, Legs,
-- Feet) can ever name a crafting material. Back, Neck, the rings, trinkets
-- and every weapon slot are deliberately absent.
local ARMOR_SLOT_IDS = {}
local ARMOR_SLOT_KEYS = {}
do
  for _, def in ipairs(GR.SLOTS) do
    if def.armorCheck == true then
      ARMOR_SLOT_IDS[def.id] = true
      if type(def.key) == "string" then ARMOR_SLOT_KEYS[def.key] = true end
    end
  end
end

-- Level bands per material family, using the exact material names the
-- Forager data table indexes by name (MightiePack/Modules/Forager/Data.lua).
local CRAFT_BANDS = {
  cloth = {
    { max = 19, name = "Linen Cloth" },
    { max = 29, name = "Wool Cloth" },
    { max = 39, name = "Silk Cloth" },
    { max = 49, name = "Mageweave Cloth" },
    { max = math.huge, name = "Runecloth" },
  },
  leather = {
    { max = 19, name = "Light Leather" },
    { max = 29, name = "Medium Leather" },
    { max = 39, name = "Heavy Leather" },
    { max = 49, name = "Thick Leather" },
    { max = math.huge, name = "Rugged Leather" },
  },
  ore = {
    { max = 19, name = "Copper Ore" },
    { max = 29, name = "Tin Ore" },
    { max = 39, name = "Iron Ore" },
    { max = 49, name = "Mithril Ore" },
    { max = math.huge, name = "Thorium Ore" },
  },
}

-- Fallback best-armor table if Verdict.bestArmor is not loaded yet.
local function bestArmorFor(classToken, level)
  local V = rawget(_G, "Verdict")
  if type(V) == "table" and type(V.bestArmor) == "function" then
    local ok, mat = pcall(V.bestArmor, classToken, level)
    if ok and type(mat) == "string" and GR.ARMOR_RANK[mat] then return mat end
  end
  local lvl = tonumber(level) or 1
  if classToken == "WARRIOR" or classToken == "PALADIN" then
    return (lvl >= 40) and "Plate" or "Mail"
  elseif classToken == "HUNTER" or classToken == "SHAMAN" then
    return (lvl >= 40) and "Mail" or "Leather"
  elseif classToken == "ROGUE" or classToken == "DRUID" then
    return "Leather"
  elseif classToken == "MAGE" or classToken == "WARLOCK" or classToken == "PRIEST" then
    return "Cloth"
  end
  return nil
end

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

-- Combat read (S4-01): delegates to the pack's one fail-closed helper,
-- pkg.InCombat (Core.lua). The local body below answers only when Core.lua
-- never loaded (a bare spec harness); it keeps the same fail-closed
-- polarity -- a throwing read counts as combat.
local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn)
  if not ok or res then return true end
  return false
end

--- Parse the enchant ID (2nd field of `item:<id>:<enchantId>:...`) from an item link.
--- Returns 0 when unenchanted or unreadable.
function GR.ParseEnchantId(link)
  if type(link) ~= "string" then return 0 end
  local ench = link:match("item:%-?%d+:(%-?%d*)")
  local n = tonumber(ench)
  if num(n) and n > 0 then return n end
  return 0
end

--- Normalize a WoW itemSubType string into a known armor material, or nil.
function GR.ArmorMaterial(subType)
  if type(subType) ~= "string" then return nil end
  local low = subType:lower()
  if low == "cloth" then return "Cloth" end
  if low == "leather" then return "Leather" end
  if low == "mail" then return "Mail" end
  if low == "plate" then return "Plate" end
  return nil
end

local function isOffHandEnchantable(equipLoc, subType)
  if equipLoc == "INVTYPE_SHIELD" or equipLoc == "INVTYPE_WEAPON"
    or equipLoc == "INVTYPE_WEAPONOFFHAND" then
    return true
  end
  if type(subType) == "string" and subType:lower() == "shields" then
    return true
  end
  return false
end

local HEALER_SPEC_KEYS = {
  holy = true, restoration = true, resto = true, discipline = true, healer = true,
  disc = true,   -- Touchstone / Healer.lua's weightsKey for Discipline
}

--- True when the active spec is a Healer (Holy Paladin, Resto Shaman/Druid,
--- Holy/Disc Priest). Classic/Forever healers routinely wear Cloth/Leather/Mail
--- healing pieces, so Gear Radar skips "Wrong armor" warnings for healers.
function GR.IsHealerSpec(spec)
  if spec == true then return true end
  if type(spec) == "string" then
    return HEALER_SPEC_KEYS[spec:lower()] == true
  end
  if type(spec) ~= "table" then return false end
  if spec.clientRole == "HEALER" then return true end
  if type(spec.role) == "string" and spec.role:lower() == "healer" then return true end
  if type(spec.weightsKey) == "string" and HEALER_SPEC_KEYS[spec.weightsKey:lower()] then return true end
  if type(spec.key) == "string" and HEALER_SPEC_KEYS[spec.key:lower()] then return true end
  return false
end

local function detectHealer()
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) == "table" and type(ca.buildSpec) == "function" then
    local ok, spec = pcall(ca.buildSpec)
    if ok and GR.IsHealerSpec(spec) then return true end
  end
  return false
end

--- Pure audit function: scores and sorts a character snapshot into ranked gear
--- radar entries (weakest slots first).
--- snapshot: { level, classToken, isHealer, spec, slots = { [slotId] = { link, name, quality, ilvl, subType, equipLoc, icon, enchantId } } }
function GR.Audit(snapshot)
  if type(snapshot) ~= "table" then return nil end
  local level = num(snapshot.level) and snapshot.level or 1
  local classToken = type(snapshot.classToken) == "string" and snapshot.classToken or nil
  local isHealer = (snapshot.isHealer == true) or GR.IsHealerSpec(snapshot.spec)
  local bestArmor = bestArmorFor(classToken, level)
  local bestRank = bestArmor and GR.ARMOR_RANK[bestArmor] or nil
  local rawSlots = type(snapshot.slots) == "table" and snapshot.slots or {}

  local mh = rawSlots[16]
  local wearing2H = type(mh) == "table" and mh.equipLoc == "INVTYPE_2HWEAPON"

  local rows = {}
  local ilvlSum, ilvlCount = 0, 0
  local emptyCount, wrongArmorCount, outleveledCount, unenchantedCount, cleanCount = 0, 0, 0, 0, 0

  for orderIdx, def in ipairs(GR.SLOTS) do
    local item = rawSlots[def.id]
    local hasItem = type(item) == "table" and (type(item.link) == "string" or type(item.name) == "string")

    -- Off-hand covered by a 2H weapon and non-weapon relics are not empty-slot warnings.
    local skip = (def.offHand and not hasItem and wearing2H)
      or (def.ranged and not hasItem and not RANGED_WEAPON_CLASS[classToken or ""])
    if not skip then
      local flags = {}
      local score = 0
      local severity = "ok"
      local primaryTag = "OK"
      local detail

      if not hasItem then
        if level >= def.minEmptyLevel then
          flags[#flags + 1] = "empty"
          score = 100
          severity = "critical"
          primaryTag = "Empty"
          detail = "Empty slot — anything here is a free upgrade."
          emptyCount = emptyCount + 1
        else
          detail = "Empty (unlocks higher up)"
          cleanCount = cleanCount + 1
        end
      else
        local ilvl = num(item.ilvl) and item.ilvl or nil
        if ilvl and ilvl > 0 then
          ilvlSum = ilvlSum + ilvl
          ilvlCount = ilvlCount + 1
        end
        local quality = num(item.quality) and item.quality or nil
        local mat = GR.ArmorMaterial(item.subType)
        local matRank = mat and GR.ARMOR_RANK[mat] or nil
        local enchId = num(item.enchantId) and item.enchantId or GR.ParseEnchantId(item.link)

        local notes = {}

        -- 1. Wrong armor material (below class best for level; skipped for Healers
        -- who legitimately wear Cloth/Leather/Mail healing gear in Classic/Forever)
        if def.armorCheck and not isHealer and bestRank and matRank and matRank < bestRank then
          flags[#flags + 1] = "wrong_armor"
          score = score + 70 + (bestRank - matRank) * 10
          severity = "warn"
          primaryTag = "Wrong armor"
          notes[#notes + 1] = mat .. " (can wear " .. bestArmor .. ")"
          wrongArmorCount = wrongArmorCount + 1
        end

        -- 2. Low quality (white/grey at L15+) or outleveled ilvl (lag >= 10)
        local lag = (ilvl and ilvl > 0) and (level - ilvl) or 0
        if quality ~= nil and quality <= 1 and level >= GR.QUALITY_MIN_LEVEL then
          flags[#flags + 1] = "outleveled"
          score = score + 55
          if severity == "ok" then severity = "warn"; primaryTag = "Low quality" end
          notes[#notes + 1] = (quality == 0 and "Poor" or "Common") .. " quality"
          outleveledCount = outleveledCount + 1
        elseif ilvl and ilvl > 0 and lag >= GR.OUTLEVELED_GAP then
          flags[#flags + 1] = "outleveled"
          score = score + 40 + math.min(lag, 30)
          if severity == "ok" then severity = "warn"; primaryTag = "Outleveled" end
          notes[#notes + 1] = ("ilvl %d (-%d vs L%d)"):format(ilvl, lag, level)
          outleveledCount = outleveledCount + 1
        end

        -- 3. Missing enchant on enchantable slots (L20+)
        local wantEnchant = def.enchantable
          or (def.offHand and isOffHandEnchantable(item.equipLoc, item.subType))
        if wantEnchant and level >= GR.ENCHANT_MIN_LEVEL and enchId == 0 then
          flags[#flags + 1] = "no_enchant"
          score = score + 15
          if severity == "ok" then severity = "info"; primaryTag = "No enchant" end
          notes[#notes + 1] = "unenchanted"
          unenchantedCount = unenchantedCount + 1
        end

        if #notes == 0 then
          cleanCount = cleanCount + 1
          if ilvl and ilvl > 0 then
            detail = ("ilvl %d%s"):format(ilvl, mat and (" · " .. mat) or "")
          elseif mat then
            detail = mat
          else
            detail = "Equipped"
          end
        else
          detail = table.concat(notes, " · ")
        end
      end

      rows[#rows + 1] = {
        slotId = def.id,
        slotKey = def.key,
        slotLabel = def.label,
        orderIdx = orderIdx,
        empty = not hasItem,
        link = hasItem and item.link or nil,
        name = hasItem and (item.name or def.label) or ("Empty " .. def.label),
        icon = hasItem and item.icon or nil,
        ilvl = hasItem and (num(item.ilvl) and item.ilvl or nil) or nil,
        quality = hasItem and (num(item.quality) and item.quality or nil) or nil,
        severity = severity,
        tag = primaryTag,
        flags = flags,
        score = score,
        detail = detail,
      }
    end
  end

  local SEV_RANK = { critical = 4, warn = 3, info = 2, ok = 1 }
  table.sort(rows, function(a, b)
    local sa, sb = SEV_RANK[a.severity] or 0, SEV_RANK[b.severity] or 0
    if sa ~= sb then return sa > sb end
    if a.score ~= b.score then return a.score > b.score end
    local ai, bi = a.ilvl or 999, b.ilvl or 999
    if ai ~= bi then return ai < bi end
    return a.orderIdx < b.orderIdx
  end)

  return {
    level = level,
    classToken = classToken,
    isHealer = isHealer,
    bestArmor = bestArmor,
    wearing2H = wearing2H,
    totalSlots = #rows,
    avgIlvl = (ilvlCount > 0) and (ilvlSum / ilvlCount) or 0,
    emptyCount = emptyCount,
    wrongArmorCount = wrongArmorCount,
    outleveledCount = outleveledCount,
    unenchantedCount = unenchantedCount,
    cleanCount = cleanCount,
    flaggedCount = #rows - cleanCount,
    slots = rows,
  }
end

-- ── Phase 4 PR #3: Gear Radar -> Forager bridge ───────────────────────────
--- Name the Forager material that would craft this flagged armor slot, or nil.
--- Pure and defensive: never touches the client, never raises, and stays silent
--- whenever the Forager module is absent, disabled, or the character cannot
--- actually use the material (no required profession, or the material is not
--- one the Forager tracks/covers).
--- slotRow: a radar row from `GR.Audit` (needs slotId/slotKey/flags).
--- playerLevel: character level (number or anything readable as one).
--- targetArmor: "Cloth" | "Leather" | "Mail" | "Plate".
--- classToken: e.g. "HUNTER" — decides whether Mail means leather or ore.
--- profs: optional cached profession table; read from the Forager when absent.
function GR.CraftingMaterialForSlot(slotRow, playerLevel, targetArmor, classToken, profs)
  -- (a) The Forager must be loaded, and enabled when the pack says so.
  local F = pkg.Forager
  if type(F) ~= "table" then return nil end
  if type(pkg.IsModuleEnabled) == "function" then
    local ok, on = pcall(pkg.IsModuleEnabled, "Forager")
    if not (ok and on == true) then return nil end
  end

  -- (b) Only real armor-check slots can name a crafting material.
  if type(slotRow) ~= "table" then return nil end
  local slotId, slotKey = slotRow.slotId, slotRow.slotKey
  local isArmorSlot = (type(slotId) == "number" and ARMOR_SLOT_IDS[slotId] == true)
    or (type(slotKey) == "string" and ARMOR_SLOT_KEYS[slotKey] == true)
  if not isArmorSlot then return nil end

  -- (c) Only slots the radar actually flagged as an upgrade target.
  local flags = slotRow.flags
  if type(flags) ~= "table" then return nil end
  local flagged = false
  for _, flag in ipairs(flags) do
    if flag == "empty" or flag == "wrong_armor" or flag == "outleveled" then
      flagged = true
      break
    end
  end
  if not flagged then return nil end

  -- (d) The target armor material must be one we know how to rank.
  if type(targetArmor) ~= "string" or GR.ARMOR_RANK[targetArmor] == nil then return nil end

  -- (targetArmor, classToken) -> (family, requiredProf).
  local family, requiredProf
  if targetArmor == "Cloth" then
    family, requiredProf = "cloth", "Tailoring"
  elseif targetArmor == "Leather" then
    family, requiredProf = "leather", "Leatherworking"
  elseif targetArmor == "Mail" then
    -- Hunters and Shamans craft Mail via Leatherworking; Warriors and
    -- Paladins (and unspecified classes) craft Mail via Blacksmithing.
    local cls = type(classToken) == "string" and classToken:upper() or nil
    if cls == "HUNTER" or cls == "SHAMAN" then
      family, requiredProf = "leather", "Leatherworking"
    else
      family, requiredProf = "ore", "Blacksmithing"
    end
  else -- "Plate"
    family, requiredProf = "ore", "Blacksmithing"
  end

  -- Profession gate: the character must actually hold the crafting trade.
  local P = profs
  if type(P) ~= "table" then
    local profFn = F.Professions
    if type(profFn) == "function" then
      local ok, res = pcall(profFn)
      if ok and type(res) == "table" then P = res end
    end
  end
  if type(P) ~= "table" or P[requiredProf] == nil then return nil end

  -- Level band -> exact material name from the Forager data table.
  local lvl = num(playerLevel) and playerLevel or 1
  local bands = CRAFT_BANDS[family]
  if type(bands) ~= "table" then return nil end
  local matName
  for _, band in ipairs(bands) do
    if lvl <= band.max then
      matName = band.name
      break
    end
  end
  if matName == nil then return nil end

  -- The material must be one the Forager knows and covers.
  local FD = pkg.ForagerData
  if type(FD) ~= "table" or type(FD.ByName) ~= "table" then return nil end
  if FD.ByName[matName] == nil then return nil end
  if type(F.Covered) == "function" then
    local ok, cov = pcall(F.Covered, matName)
    if not (ok and cov == true) then return nil end
  end

  return matName
end

-- ── Out-of-combat live equipment scanner ──────────────────────────────────
GR._cachedAudit = nil

local function getItemInfoSafe(link)
  local ci = rawget(_G, "C_Item")
  local fn = (type(ci) == "table" and type(ci.GetItemInfo) == "function")
    and ci.GetItemInfo or rawget(_G, "GetItemInfo")
  if type(fn) ~= "function" then return nil end
  local ok, name, _, quality, ilvl, _, _, subType, _, equipLoc, icon = pcall(fn, link)
  if not ok then return nil end
  -- M8 (Dec 14 2026): an item whose armour subtype or equip location is
  -- secret cannot be audited (subType:lower() and the 2H-weapon test both
  -- read them), and a secret icon is simply no icon.
  if safeIsSecret(name) or safeIsSecret(quality) or safeIsSecret(ilvl)
    or safeIsSecret(subType) or safeIsSecret(equipLoc) then return nil end
  local detFn = rawget(_G, "GetDetailedItemLevelInfo")
  if type(detFn) == "function" then
    local okD, effIlvl = pcall(detFn, link)
    if okD and not safeIsSecret(effIlvl) and num(effIlvl) and effIlvl > 0 then
      ilvl = effIlvl
    end
  end
  return {
    link = link,
    name = type(name) == "string" and name or nil,
    quality = num(quality) and quality or nil,
    ilvl = num(ilvl) and ilvl or nil,
    subType = type(subType) == "string" and subType or nil,
    equipLoc = type(equipLoc) == "string" and equipLoc or nil,
    icon = (not safeIsSecret(icon)) and icon or nil,
    enchantId = GR.ParseEnchantId(link),
  }
end

--- Scan the player's equipped slots out of combat and return a sorted audit report.
--- During combat lockdown, returns the cached audit report without touching APIs.
function GR.Scan()
  if inCombat() then return GR._cachedAudit end

  local level = nil
  local lvlFn = rawget(_G, "UnitLevel")
  if type(lvlFn) == "function" then
    local ok, v = pcall(lvlFn, "player")
    if ok and not safeIsSecret(v) and num(v) and v > 0 then level = v end
  end

  local classToken = nil
  local clsFn = rawget(_G, "UnitClass")
  if type(clsFn) == "function" then
    local ok, _, tok = pcall(clsFn, "player")
    if ok and not safeIsSecret(tok) and type(tok) == "string" and tok ~= "" then
      classToken = tok
    end
  end

  local linkFn = rawget(_G, "GetInventoryItemLink")
  local texFn = rawget(_G, "GetInventoryItemTexture")
  if type(linkFn) ~= "function" or level == nil then
    return GR._cachedAudit
  end

  local slots = {}
  for _, def in ipairs(GR.SLOTS) do
    local okL, link = pcall(linkFn, "player", def.id)
    if okL and not safeIsSecret(link) and type(link) == "string" and link ~= "" then
      local info = getItemInfoSafe(link)
      if type(info) == "table" then
        if info.icon == nil and type(texFn) == "function" then
          local okT, tex = pcall(texFn, "player", def.id)
          if okT and not safeIsSecret(tex) then info.icon = tex end
        end
        if info.name == nil then
          info.name = link:match("%[(.-)%]") or def.label
        end
        slots[def.id] = info
      else
        -- Link exists but item info not yet cached by client; preserve link + name
        local tex = nil
        if type(texFn) == "function" then
          local okT, t = pcall(texFn, "player", def.id)
          if okT and not safeIsSecret(t) then tex = t end
        end
        slots[def.id] = {
          link = link,
          name = link:match("%[(.-)%]") or def.label,
          icon = tex,
          enchantId = GR.ParseEnchantId(link),
        }
      end
    end
  end

  local report = GR.Audit({
    level = level,
    classToken = classToken,
    isHealer = detectHealer(),
    slots = slots,
  })
  GR._cachedAudit = report
  return report
end

--- One-line diagnostic summary for `/mp status`.
function pkg.GearRadarProbeLine()
  local r = GR.Scan()
  if type(r) ~= "table" then
    return "gear radar: ready (no scan yet)"
  end
  return ("gear radar: %d slots, avg ilvl %.1f (%d empty, %d wrong armor, %d outleveled, %d unenchanted)")
    :format(r.totalSlots, r.avgIlvl, r.emptyCount, r.wrongArmorCount, r.outleveledCount, r.unenchantedCount)
end

GR._bootFrame = nil
GR._eventFrame = nil
GR.DEBOUNCE_SECONDS = 0.3
GR._refreshPending = false

-- The debounced repaint (audit C08 / R-16): PLAYER_EQUIPMENT_CHANGED
-- fires once per slot, so a full gear swap repainted the radar a dozen
-- times in a burst. Hearth already debounces the same events; this
-- module now keeps the same machinery — the cache invalidation stays
-- immediate (it is one nil assignment), only the repaint coalesces.
local function flushRefresh()
  GR._refreshPending = false
  if inCombat() then return end
  local W = pkg.Window
  if type(W) == "table" and W._packPage == "radar"
    and type(W.GearRadarTab) == "table"
    and type(W.GearRadarTab.Refresh) == "function" then
    local ok, err = pcall(W.GearRadarTab.Refresh)
    if not ok and type(pkg.ReportCaughtError) == "function" then
      pkg.ReportCaughtError("the Gear Radar repaint", err)
    end
  end
end

-- Cache invalidation & debounced live repaint hook (self-armed on
-- ADDON_LOADED; zero work before load) — the shared skeleton is
-- pkg.WatchEvents (audit Bruce-P4); this module states only its events
-- and its handler.
if type(pkg.WatchEvents) == "function" then
  pkg.WatchEvents({
    events = {
      -- PLAYER_REGEN_ENABLED is load-bearing here, not bookkeeping:
      -- flushRefresh drops its repaint while in combat, and this event
      -- is what re-invalidates the cache and reschedules the repaint
      -- when combat ends. Removing it would silently reintroduce a
      -- stale radar after every fight (audit C08 / R-16).
      "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED",
      "SKILL_LINES_CHANGED",
      -- M10 (Dec 14 2026). A spec change toggles the healer armour rule
      -- (detectHealer) without moving a single item, and item data that
      -- arrives after a scan leaves a partial slot entry — both left a
      -- stale radar until an unrelated gear swap.
      "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT",
      "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED",
      "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_SPECIALIZATION_CHANGED",
    },
    onBoot = function(boot) GR._bootFrame = boot end,
    onArmed = function(evf) GR._eventFrame = evf end,
    onEvent = function(evf)
      if inCombat() then return end
      GR._cachedAudit = nil
      if GR._refreshPending then return end
      GR._refreshPending = true
      -- M10: the same latch Hearth had (M3). A scheduling failure used to
      -- leave _refreshPending true for the rest of the session, and every
      -- later event returned at the guard above — no radar updates, ever.
      local ct = rawget(_G, "C_Timer")
      local hasTimer = type(ct) == "table" and type(ct.After) == "function"
      local hasScript = type(evf) == "table" and type(evf.SetScript) == "function"
      local scheduled = false
      if hasTimer then
        scheduled = pcall(ct.After, GR.DEBOUNCE_SECONDS, flushRefresh)
      end
      if not scheduled and hasScript then
        local elapsed = 0
        scheduled = pcall(evf.SetScript, evf, "OnUpdate", function(self, dt)
          elapsed = elapsed + (num(dt) and dt or 0)
          if elapsed >= GR.DEBOUNCE_SECONDS then
            pcall(self.SetScript, self, "OnUpdate", nil)
            flushRefresh()
          end
        end)
      end
      if not scheduled then
        if not hasTimer and not hasScript then
          -- No timer surface AT ALL: repaint now rather than never. This is
          -- the contract audit_group9 Section A pins — do not turn it into a
          -- silent skip.
          flushRefresh()
        else
          -- A surface existed and threw: clear the flag so it can never latch.
          GR._refreshPending = false
        end
      end
    end,
  })
end

return GR
