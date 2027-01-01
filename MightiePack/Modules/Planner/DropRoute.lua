-- MightiePack / Modules / Planner — Drop Route (Observed & Cited Sources Lane, Phase 4).
--
-- Queries truth-grounded drop candidates from pkg.Sources.CandidateItemsForSlot
-- (player-observed loot in MightiePackDB.sources.seen plus validated drop rows
-- in SourceData.rows), judges each candidate strictly through Touchstone's single
-- judge (pkg.Planner.JudgeLink), enforces non-empty basis provenance at the
-- boundary, and registers the "drop" route provider with pkg.Planner.
--
-- Guardrails (Forever / Midnight client):
--   1. ZERO FABRICATED DROP TABLES: Sources/Data.lua stays empty; every record
--      must carry a non-empty validated basis string.
--   2. CONTRACT 1 (REFUSALS STAY REFUSALS): UNKNOWN/BLOCKED go to refused with
--      route = "drop"; only UPGRADE ranks.
--   3. CONTRACT 7 (NO % PER GOLD): zero buyout/price fields; Touchstone rank only.
--   4. COMBAT & SECRET SAFE: delegates combat check to pkg.InCombat() with
--      fail-closed fallback; screens every WoW API return with pcall + issecretvalue.
--   5. PURE LOGIC: zero frame creation, zero colour literals, zero NodeTrailDB.

local _, pkg = ...

local DOT = "\194\183"

local DR = {}

pkg.PlannerDrop = DR
if type(pkg.Planner) == "table" then
  pkg.Planner.Drop = DR
end

-- ── Safety & client helpers ───────────────────────────────────────────────
local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function num(v)
  return not safeIsSecret(v) and type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function safeStr(v)
  if safeIsSecret(v) or type(v) ~= "string" then return nil end
  if v:match("^%s*$") then return nil end
  return v
end

local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn)
  if not ok or res then return true end
  return false
end

local function linkItemName(link)
  if safeIsSecret(link) or type(link) ~= "string" then return nil end
  local bracket = link:match("%[(.-)%]")
  if type(bracket) == "string" and bracket ~= "" then return bracket end
  return nil
end

-- ── Slot & icon helpers (AU fallback when AuctionUpgrades absent) ─────────
local EQUIP_LOC_SLOTS = {
  INVTYPE_HEAD           = { 1 },
  INVTYPE_NECK           = { 2 },
  INVTYPE_SHOULDER       = { 3 },
  INVTYPE_CLOAK          = { 15 },
  INVTYPE_CHEST          = { 5 },
  INVTYPE_ROBE           = { 5 },
  INVTYPE_WRIST          = { 9 },
  INVTYPE_HAND           = { 10 },
  INVTYPE_WAIST          = { 6 },
  INVTYPE_LEGS           = { 7 },
  INVTYPE_FEET           = { 8 },
  INVTYPE_FINGER         = { 11, 12 },
  INVTYPE_TRINKET        = { 13, 14 },
  INVTYPE_WEAPON         = { 16, 17 },
  INVTYPE_2HWEAPON       = { 16 },
  INVTYPE_WEAPONMAINHAND = { 16 },
  INVTYPE_SHIELD         = { 17 },
  INVTYPE_HOLDABLE       = { 17 },
  INVTYPE_WEAPONOFFHAND  = { 17 },
  INVTYPE_RANGED         = { 18 },
  INVTYPE_RANGEDRIGHT    = { 18 },
  INVTYPE_THROWN         = { 18 },
  INVTYPE_RELIC          = { 18 },
}

local EQUIP_LOC_LABELS = {
  INVTYPE_HEAD           = "Head",
  INVTYPE_NECK           = "Neck",
  INVTYPE_SHOULDER       = "Shoulder",
  INVTYPE_CLOAK          = "Back",
  INVTYPE_CHEST          = "Chest",
  INVTYPE_ROBE           = "Chest",
  INVTYPE_WRIST          = "Wrist",
  INVTYPE_HAND           = "Hands",
  INVTYPE_WAIST          = "Waist",
  INVTYPE_LEGS           = "Legs",
  INVTYPE_FEET           = "Feet",
  INVTYPE_FINGER         = "Finger",
  INVTYPE_TRINKET        = "Trinket",
  INVTYPE_WEAPON         = "One-Hand",
  INVTYPE_2HWEAPON       = "Two-Hand",
  INVTYPE_WEAPONMAINHAND = "Main Hand",
  INVTYPE_SHIELD         = "Shield",
  INVTYPE_HOLDABLE       = "Off-Hand",
  INVTYPE_WEAPONOFFHAND  = "Off-Hand",
  INVTYPE_RANGED         = "Ranged",
  INVTYPE_RANGEDRIGHT    = "Ranged",
  INVTYPE_THROWN         = "Thrown",
  INVTYPE_RELIC          = "Relic",
}

local function equipLocToSlots(equipLoc)
  local au = pkg.AuctionUpgrades
  if type(au) == "table" and type(au.EquipLocToSlots) == "function" then
    return au.EquipLocToSlots(equipLoc)
  end
  if safeIsSecret(equipLoc) or type(equipLoc) ~= "string" then return nil end
  local mapped = EQUIP_LOC_SLOTS[equipLoc]
  if type(mapped) ~= "table" then return nil end
  local out = {}
  for i = 1, #mapped do out[i] = mapped[i] end
  return out
end

local function slotLabelForLoc(equipLoc)
  local au = pkg.AuctionUpgrades
  if type(au) == "table" and type(au.SlotLabelForLoc) == "function" then
    return au.SlotLabelForLoc(equipLoc)
  end
  if safeIsSecret(equipLoc) or type(equipLoc) ~= "string" then return "Gear" end
  return EQUIP_LOC_LABELS[equipLoc] or "Gear"
end

local function getItemIcon(id)
  if not num(id) or id <= 0 then return nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemIconByID) == "function" then
    local ok, ic = pcall(ci.GetItemIconByID, id)
    if ok and not safeIsSecret(ic) and (num(ic) or safeStr(ic)) then return ic end
  end
  if type(ci) == "table" and type(ci.GetItemInfoInstant) == "function" then
    local ok, _, _, _, _, ic = pcall(ci.GetItemInfoInstant, id)
    if ok and not safeIsSecret(ic) and (num(ic) or safeStr(ic)) then return ic end
  end
  local fn = rawget(_G, "GetItemInfoInstant")
  if type(fn) == "function" then
    local ok, _, _, _, _, ic = pcall(fn, id)
    if ok and not safeIsSecret(ic) and (num(ic) or safeStr(ic)) then return ic end
  end
  return nil
end

local function readPlayerLevel(ctx)
  if type(ctx) == "table" and not safeIsSecret(ctx) then
    if num(ctx.level) and ctx.level > 0 then
      return math.floor(ctx.level)
    end
    if type(ctx.spec) == "table" and not safeIsSecret(ctx.spec)
      and num(ctx.spec.level) and ctx.spec.level > 0 then
      return math.floor(ctx.spec.level)
    end
  end
  local ul = rawget(_G, "UnitLevel")
  if type(ul) == "function" then
    local ok, lvl = pcall(ul, "player")
    if ok and num(lvl) and lvl > 0 then
      return math.floor(lvl)
    end
  end
  return nil
end

-- ── Formatting helpers ────────────────────────────────────────────────────
local function truncateSourceName(s, maxLen)
  if #s <= maxLen then return s end
  if maxLen <= 3 then return s:sub(1, maxLen) end
  local cut = maxLen - 3
  while cut > 0 do
    local b = s:byte(cut + 1)
    if not b or b < 0x80 or b >= 0xC0 then break end
    cut = cut - 1
  end
  return s:sub(1, cut) .. "..."
end

--- Compact factual effort chip for the Home-tab row.
function DR.FormatEffort(cand)
  if type(cand) ~= "table" or safeIsSecret(cand) then
    return "DROP " .. DOT .. " Observed"
  end
  local srcName = safeStr(cand.sourceName)
  if not srcName then
    return "DROP " .. DOT .. " Observed"
  end
  local short = truncateSourceName(srcName, 16)
  local cnt = (num(cand.count) and cand.count >= 2) and math.floor(cand.count)
    or ((num(cand.observedCount) and cand.observedCount >= 2) and math.floor(cand.observedCount) or nil)
  if cnt then
    return ("DROP %s %s (%dx)"):format(DOT, short, cnt)
  end
  return ("DROP %s %s"):format(DOT, short)
end

--- Honest factual provenance string for tooltip and click output.
function DR.FormatDetail(cand)
  if type(cand) ~= "table" or safeIsSecret(cand) then
    return "Observed drop"
  end
  local srcName = safeStr(cand.sourceName) or "Observed drop"
  local place = safeStr(cand.place)
  local head = place and (srcName .. " in " .. place) or srcName

  local origin = safeStr(cand.origin)
  local cnt = (num(cand.count) and cand.count > 0) and math.floor(cand.count)
    or ((num(cand.observedCount) and cand.observedCount > 0) and math.floor(cand.observedCount) or nil)
  local chance = num(cand.chance) and cand.chance or nil

  local prov
  if origin == "observed" or (origin == nil and cnt ~= nil and chance == nil) then
    prov = ("observed %dx"):format(cnt or 1)
  elseif chance ~= nil then
    prov = ("%.0f%%"):format(chance * 100)
  else
    prov = "chance not stated"
  end

  local basis = safeStr(cand.basis)
  if basis then
    return ("%s %s %s %s %s"):format(head, DOT, prov, DOT, basis)
  end
  return ("%s %s %s"):format(head, DOT, prov)
end

-- ── Route Collector ───────────────────────────────────────────────────────
function DR.Collect(ctx)
  local candidates, refused = {}, {}
  if inCombat() then
    return { candidates = candidates, refused = refused }
  end

  local src = pkg.Sources
  local pl = pkg.Planner
  if type(src) ~= "table" or type(src.CandidateItemsForSlot) ~= "function"
    or type(pl) ~= "table" or type(pl.JudgeLink) ~= "function" then
    return { candidates = candidates, refused = refused }
  end

  local playerLevel = readPlayerLevel(ctx)
  local okList, list = pcall(src.CandidateItemsForSlot, nil, playerLevel)
  if not okList or safeIsSecret(list) or type(list) ~= "table" then
    return { candidates = candidates, refused = refused }
  end

  local seenItemIDs = {}
  for _, cand in ipairs(list) do
    if type(cand) == "table" and not safeIsSecret(cand) then
      local basis = safeStr(cand.basis)
      local id = (num(cand.itemID) and cand.itemID > 0) and math.floor(cand.itemID) or nil
      local link = safeStr(cand.link)
      local loc = safeStr(cand.equipLoc)
      if basis and id and link and loc and not seenItemIDs[id] then
        seenItemIDs[id] = true
        local verdict, reason, qrow, rank, gainText, judgedSlots, slotLabel =
          pl.JudgeLink(link, id, loc, ctx)
        local itemName = safeStr(cand.name) or linkItemName(link) or ("Item #" .. tostring(id))
        if verdict == "UNKNOWN" or verdict == "BLOCKED" then
          refused[#refused + 1] = {
            link = link,
            name = itemName,
            itemID = id,
            route = "drop",
            verdict = verdict,
            reason = safeStr(reason) or "",
          }
        elseif verdict == "UPGRADE" then
          local icon = (not safeIsSecret(cand.icon) and (num(cand.icon) or safeStr(cand.icon)))
            and cand.icon or getItemIcon(id)
          candidates[#candidates + 1] = {
            route = "drop",
            isImmediate = false,
            action = "drop",
            effortText = DR.FormatEffort(cand),
            detail = DR.FormatDetail(cand),
            sourceName = safeStr(cand.sourceName),
            place = safeStr(cand.place),
            basis = basis,
            origin = safeStr(cand.origin),
            chance = num(cand.chance) and cand.chance or nil,
            observedCount = (num(cand.count) and cand.count > 0) and math.floor(cand.count) or nil,
            itemID = id,
            link = link,
            name = itemName,
            icon = icon,
            equipLoc = loc,
            slotIds = judgedSlots or equipLocToSlots(loc),
            slotLabel = slotLabel or slotLabelForLoc(loc),
            verdict = "UPGRADE",
            reason = safeStr(reason) or "",
            qrow = qrow,
            rank = rank,
            gainText = gainText,
          }
        end
      end
    end
  end

  return { candidates = candidates, refused = refused }
end

if type(pkg.Planner) == "table" and type(pkg.Planner.RegisterRoute) == "function" then
  pkg.Planner.RegisterRoute("drop", DR.Collect)
end

return DR
