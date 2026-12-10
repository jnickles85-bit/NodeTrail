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

local addonName, pkg = ...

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

local function inCombat()
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn)
  return ok and res == true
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

--- Pure audit function: scores and sorts a character snapshot into ranked gear
--- radar entries (weakest slots first).
--- snapshot: { level, classToken, slots = { [slotId] = { link, name, quality, ilvl, subType, equipLoc, icon, enchantId } } }
function GR.Audit(snapshot)
  if type(snapshot) ~= "table" then return nil end
  local level = num(snapshot.level) and snapshot.level or 1
  local classToken = type(snapshot.classToken) == "string" and snapshot.classToken or nil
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

        -- 1. Wrong armor material (below class best for level)
        if def.armorCheck and bestRank and matRank and matRank < bestRank then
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

-- ── Out-of-combat live equipment scanner ──────────────────────────────────
GR._cachedAudit = nil

local function getItemInfoSafe(link)
  local ci = rawget(_G, "C_Item")
  local fn = (type(ci) == "table" and type(ci.GetItemInfo) == "function")
    and ci.GetItemInfo or rawget(_G, "GetItemInfo")
  if type(fn) ~= "function" then return nil end
  local ok, name, _, quality, ilvl, _, _, subType, _, equipLoc, icon = pcall(fn, link)
  if not ok then return nil end
  if safeIsSecret(name) or safeIsSecret(quality) or safeIsSecret(ilvl) then return nil end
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
    icon = icon,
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

  local report = GR.Audit({ level = level, classToken = classToken, slots = slots })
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

-- Cache invalidation & live repaint hook (self-armed on ADDON_LOADED; zero work before load)
do
  local cf = rawget(_G, "CreateFrame")
  if type(cf) == "function" then
    local okB, boot = pcall(cf, "Frame")
    if okB and type(boot) == "table" then
      if type(boot.RegisterEvent) == "function" then
        pcall(boot.RegisterEvent, boot, "ADDON_LOADED")
      end
      if type(boot.SetScript) == "function" then
        pcall(boot.SetScript, boot, "OnEvent", function(_, event, arg1)
          if event == "ADDON_LOADED" and arg1 == addonName then
            local okE, evf = pcall(cf, "Frame")
            if okE and type(evf) == "table" and type(evf.RegisterEvent) == "function" then
              for _, ev in ipairs({
                "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED",
              }) do
                pcall(evf.RegisterEvent, evf, ev)
              end
              if type(evf.SetScript) == "function" then
                pcall(evf.SetScript, evf, "OnEvent", function()
                  if not inCombat() then
                    GR._cachedAudit = nil
                    local W = pkg.Window
                    if type(W) == "table" and W._packPage == "radar"
                      and type(W.GearRadarTab) == "table"
                      and type(W.GearRadarTab.Refresh) == "function" then
                      pcall(W.GearRadarTab.Refresh)
                    end
                  end
                end)
              end
            end
            if type(boot.UnregisterEvent) == "function" then
              pcall(boot.UnregisterEvent, boot, "ADDON_LOADED")
            end
          end
        end)
      end
    end
  end
end

return GR
