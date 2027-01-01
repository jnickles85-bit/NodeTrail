-- MightiePack / Modules / Planner — Craft Route (Observed Known Recipes, Phase 3).
--
-- Passively observes learned combat-gear recipes from the player's own open
-- profession window (C_TradeSkillUI with Classic GetTradeSkill* fallback),
-- persists them per-character in MightiePackCharDB.plannerCrafts, evaluates
-- bag-only reagent availability (Contract 6), estimates missing-reagent cost
-- honestly from AH price sources only when every reagent prices > 0 (Contract 7
-- & 13), bridges missing materials to Forager Lookup, and registers the
-- "craft" route provider with pkg.Planner.
--
-- Guardrails (Forever / Midnight client):
--   1. ZERO FABRICATED RECIPES: strictly live-observed known recipes only.
--   2. CONTRACT 1 (REFUSALS STAY REFUSALS): every recipe judges through
--      pkg.Planner.JudgeLink; UNKNOWN/BLOCKED go to refused with route="craft".
--   3. CONTRACT 6 (BAGS ONLY): counts reagents via GetItemCount(id, false).
--   4. CONTRACT 7 & 13 (NO % PER GOLD / HONEST OTG PRICING): missing-mat gold
--      estimate never enters Touchstone ranking and never uses VendorValue or
--      partial totals when any reagent returns 0.
--   5. COMBAT & SECRET SAFE: delegates combat check to pkg.InCombat() with
--      fail-closed fallback; screens every WoW API return with pcall + issecretvalue.
--   6. PURE LOGIC: zero frame creation, zero colour literals, zero NodeTrailDB.

local _, pkg = ...

local DOT = "\194\183"

local CR = {}
CR.SCHEMA = 1
CR.MAX_RECIPES = 400

pkg.PlannerCraft = CR
if type(pkg.Planner) == "table" then
  pkg.Planner.Craft = CR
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
  if safeIsSecret(v) or type(v) ~= "string" or v == "" then return nil end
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

local function nowSec()
  local tf = rawget(_G, "time")
  if type(tf) == "function" then
    local ok, t = pcall(tf)
    if ok and num(t) and t > 0 then
      return math.floor(t)
    end
  end
  local osTbl = rawget(_G, "os")
  if type(osTbl) == "table" and type(osTbl.time) == "function" then
    local ok, t = pcall(osTbl.time)
    if ok and num(t) and t > 0 then
      return math.floor(t)
    end
  end
  return 0
end

local function itemIDOf(link)
  if safeIsSecret(link) or type(link) ~= "string" then return nil end
  local id = link:match("item:(%d+)")
  return id and tonumber(id) or nil
end

local function linkItemName(link)
  if safeIsSecret(link) or type(link) ~= "string" then return nil end
  local bracket = link:match("%[(.-)%]")
  if type(bracket) == "string" and bracket ~= "" then return bracket end
  return nil
end

local function formatCompactMoney(copper)
  local total = num(copper) and math.floor(math.max(0, copper)) or 0
  if total >= 10000 then
    return tostring(math.floor(total / 10000)) .. "g"
  elseif total >= 100 then
    return tostring(math.floor(total / 100)) .. "s"
  end
  return tostring(total) .. "c"
end

-- ── Slot & item metadata helpers ──────────────────────────────────────────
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

local function isCombatEquipLoc(equipLoc)
  local au = pkg.AuctionUpgrades
  if type(au) == "table" and type(au.IsCombatEquipLoc) == "function" then
    return au.IsCombatEquipLoc(equipLoc)
  end
  if safeIsSecret(equipLoc) or type(equipLoc) ~= "string" then return false end
  return EQUIP_LOC_SLOTS[equipLoc] ~= nil
end

local function slotLabelForLoc(equipLoc)
  local au = pkg.AuctionUpgrades
  if type(au) == "table" and type(au.SlotLabelForLoc) == "function" then
    return au.SlotLabelForLoc(equipLoc)
  end
  if safeIsSecret(equipLoc) or type(equipLoc) ~= "string" then return "Gear" end
  return EQUIP_LOC_LABELS[equipLoc] or "Gear"
end

local function equipLocation(id)
  if not num(id) or id <= 0 then return nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemInfoInstant) == "function" then
    local ok, _, _, _, loc = pcall(ci.GetItemInfoInstant, id)
    if ok then
      local s = safeStr(loc)
      if s then return s end
    end
  end
  local fn = rawget(_G, "GetItemInfoInstant")
  if type(fn) == "function" then
    local ok, _, _, _, loc = pcall(fn, id)
    if ok then
      local s = safeStr(loc)
      if s then return s end
    end
  end
  return nil
end

local function getItemInfoFields(idOrLink)
  if safeIsSecret(idOrLink) or idOrLink == nil then return nil, nil, nil, nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemInfo) == "function" then
    local ok, name, link, _, _, _, _, _, _, loc, icon = pcall(ci.GetItemInfo, idOrLink)
    if ok then
      local nm = safeStr(name)
      local lnk = safeStr(link)
      local eloc = safeStr(loc)
      local ic = (num(icon) or safeStr(icon)) and icon or nil
      if nm or lnk or eloc or ic then return nm, lnk, eloc, ic end
    end
  end
  local gii = rawget(_G, "GetItemInfo")
  if type(gii) == "function" then
    local ok, name, link, _, _, _, _, _, _, loc, icon = pcall(gii, idOrLink)
    if ok then
      local nm = safeStr(name)
      local lnk = safeStr(link)
      local eloc = safeStr(loc)
      local ic = (num(icon) or safeStr(icon)) and icon or nil
      if nm or lnk or eloc or ic then return nm, lnk, eloc, ic end
    end
  end
  return nil, nil, nil, nil
end

local function getItemIcon(id)
  if not num(id) or id <= 0 then return nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemIconByID) == "function" then
    local ok, ic = pcall(ci.GetItemIconByID, id)
    if ok and (num(ic) or safeStr(ic)) then return ic end
  end
  if type(ci) == "table" and type(ci.GetItemInfoInstant) == "function" then
    local ok, _, _, _, _, ic = pcall(ci.GetItemInfoInstant, id)
    if ok and (num(ic) or safeStr(ic)) then return ic end
  end
  local fn = rawget(_G, "GetItemInfoInstant")
  if type(fn) == "function" then
    local ok, _, _, _, _, ic = pcall(fn, id)
    if ok and (num(ic) or safeStr(ic)) then return ic end
  end
  return nil
end

-- ── Per-Character Store (MightiePackCharDB.plannerCrafts) ─────────────────
local function preserveCorrupt(root, key, bad)
  if type(root._corrupt) == "table" then
    root._corrupt[key] = bad
  elseif root._corrupt ~= nil then
    root._corrupt = { _root = root._corrupt, [key] = bad }
  else
    root._corrupt = { [key] = bad }
  end
  if type(pkg.Print) == "function" then
    pkg.Print("MightiePackCharDB." .. key .. " was not a table; the old value was kept under "
      .. "MightiePackCharDB._corrupt." .. key .. " and the store was reset.")
  end
end

local function ensureStore(create)
  local db = rawget(_G, "MightiePackCharDB")
  if db == nil and not create then return nil end
  if type(db) ~= "table" then
    local repaired = (db ~= nil) and { _corrupt = db } or {}
    rawset(_G, "MightiePackCharDB", repaired)
    if db ~= nil and type(pkg.Print) == "function" then
      pkg.Print("MightiePackCharDB was not a table; the old value was kept under "
        .. "MightiePackCharDB._corrupt and the store was reset.")
    end
    db = repaired
  end

  local pc = db.plannerCrafts
  if pc ~= nil and type(pc) ~= "table" then
    local bad = pc
    pc = { schema = CR.SCHEMA, recipes = {} }
    db.plannerCrafts = pc
    preserveCorrupt(db, "plannerCrafts", bad)
    return pc
  end

  if pc == nil then
    if not create then return nil end
    pc = {
      schema = CR.SCHEMA,
      recipes = {},
    }
    db.plannerCrafts = pc
  else
    if pc.schema == nil then pc.schema = CR.SCHEMA end
    if pc.recipes ~= nil and type(pc.recipes) ~= "table" then
      local badRec = pc.recipes
      pc.recipes = {}
      preserveCorrupt(db, "plannerCraftsRecipes", badRec)
    elseif type(pc.recipes) ~= "table" then
      pc.recipes = {}
    end
  end
  return pc
end

local function countTable(tbl)
  if type(tbl) ~= "table" then return 0 end
  local n = 0
  for _ in pairs(tbl) do n = n + 1 end
  return n
end

local function storeRecipe(recipes, key, entry)
  local maxCap = num(CR.MAX_RECIPES) and math.floor(CR.MAX_RECIPES) or 400
  if maxCap <= 0 then return false end
  if recipes[key] == nil then
    local current = countTable(recipes)
    while current >= maxCap do
      local oldestKey, oldestAt = nil, nil
      for k, rec in pairs(recipes) do
        local ts = (type(rec) == "table" and num(rec.observedAt)) and rec.observedAt or 0
        if oldestKey == nil or ts < oldestAt or (ts == oldestAt and tostring(k) < tostring(oldestKey)) then
          oldestKey = k
          oldestAt = ts
        end
      end
      if oldestKey == nil then break end
      recipes[oldestKey] = nil
      current = current - 1
    end
  end
  recipes[key] = entry
  return true
end

function CR.GetRecipes()
  local pc = ensureStore(false)
  if type(pc) ~= "table" or type(pc.recipes) ~= "table" then
    return {}
  end
  return pc.recipes
end

function CR.ClearRecipes()
  local pc = ensureStore(false)
  if type(pc) == "table" then
    pc.recipes = {}
  end
  if type(pkg.Planner) == "table" then
    pkg.Planner._dirty = true
  end
  return true
end

function CR.CountRecipes()
  return countTable(CR.GetRecipes())
end

-- ── Passive Profession-Window Observer ────────────────────────────────────
local function readModernProfessionName(cts)
  for _, methodName in ipairs({ "GetBaseProfessionInfo", "GetChildProfessionInfo" }) do
    local fn = cts[methodName]
    if type(fn) == "function" then
      local ok, info = pcall(fn)
      if ok and type(info) == "table" and not safeIsSecret(info) then
        local nm = safeStr(info.professionName) or safeStr(info.name) or safeStr(info.parentProfessionName)
        if nm then return nm end
      end
    end
  end
  return "Profession"
end

local function resolveReagentName(itemID, fallbackName, link)
  local nm = safeStr(fallbackName)
  if nm then return nm end
  if link then
    nm = linkItemName(link)
    if nm then return nm end
  end
  if num(itemID) and itemID > 0 then
    local infoName = getItemInfoFields(itemID)
    if infoName then return infoName end
    return "Item #" .. tostring(math.floor(itemID))
  end
  return "Material"
end

local function readModernReagents(cts, recipeID, sch)
  local reagents = {}
  if type(sch) == "table" and type(sch.reagentSlotSchematics) == "table"
    and not safeIsSecret(sch.reagentSlotSchematics) then
    for _, slot in ipairs(sch.reagentSlotSchematics) do
      if type(slot) == "table" and not safeIsSecret(slot)
        and not safeIsSecret(slot.required) and slot.required ~= false then
        local qty = slot.quantityRequired
        local first = (type(slot.reagents) == "table" and not safeIsSecret(slot.reagents))
          and slot.reagents[1] or nil
        if num(qty) and qty > 0 and type(first) == "table" and not safeIsSecret(first) then
          local rid = first.itemID
          if num(rid) and rid > 0 then
            local cleanID = math.floor(rid)
            reagents[#reagents + 1] = {
              itemID = cleanID,
              name = resolveReagentName(cleanID, first.name, nil),
              required = math.floor(qty),
            }
          end
        end
      end
    end
    return reagents
  end

  local numFn = cts.GetRecipeNumReagents
  local infoFn = cts.GetRecipeReagentInfo
  local linkFn = cts.GetRecipeReagentItemLink
  if type(numFn) == "function" and type(infoFn) == "function" then
    local okN, cnt = pcall(numFn, recipeID)
    if okN and num(cnt) and cnt > 0 then
      for idx = 1, math.floor(cnt) do
        local okR, rName, _, rReq = pcall(infoFn, recipeID, idx)
        if okR and num(rReq) and rReq > 0 then
          local rLink = nil
          if type(linkFn) == "function" then
            local okL, rl = pcall(linkFn, recipeID, idx)
            if okL then rLink = safeStr(rl) end
          end
          local rID = itemIDOf(rLink)
          if rID and rID > 0 then
            local cleanID = math.floor(rID)
            reagents[#reagents + 1] = {
              itemID = cleanID,
              name = resolveReagentName(cleanID, rName, rLink),
              required = math.floor(rReq),
            }
          end
        end
      end
    end
  end
  return reagents
end

local function scanModernTradeSkill(cts)
  if type(cts) ~= "table" or type(cts.GetAllRecipeIDs) ~= "function" then
    return false, 0
  end
  local okIDs, ids = pcall(cts.GetAllRecipeIDs)
  if not okIDs or safeIsSecret(ids) or type(ids) ~= "table" or #ids == 0 then
    return false, 0
  end

  local profName = readModernProfessionName(cts)
  local store = ensureStore(true)
  local recipes = store.recipes
  local ts = nowSec()
  local observed = 0

  for _, rawRID in ipairs(ids) do
    if num(rawRID) and rawRID > 0 then
      local rid = math.floor(rawRID)
      local info = nil
      if type(cts.GetRecipeInfo) == "function" then
        local okInfo, resInfo = pcall(cts.GetRecipeInfo, rid)
        if okInfo and type(resInfo) == "table" and not safeIsSecret(resInfo) then
          info = resInfo
        end
      end
      if info and not safeIsSecret(info.learned) and info.learned == true
        and not safeIsSecret(info.isRecraft) and info.isRecraft ~= true then
        local sch = nil
        if type(cts.GetRecipeSchematic) == "function" then
          local okSch, resSch = pcall(cts.GetRecipeSchematic, rid, false)
          if okSch and type(resSch) == "table" and not safeIsSecret(resSch) then
            sch = resSch
          end
        end

        local link = nil
        if type(cts.GetRecipeItemLink) == "function" then
          local okL, rawLink = pcall(cts.GetRecipeItemLink, rid)
          if okL then link = safeStr(rawLink) end
        end
        if not link then link = safeStr(info.hyperlink) end

        local outItemID = itemIDOf(link)
        if not outItemID and num(info.outputItemID) and info.outputItemID > 0 then
          outItemID = math.floor(info.outputItemID)
        end
        if not outItemID and sch and num(sch.outputItemID) and sch.outputItemID > 0 then
          outItemID = math.floor(sch.outputItemID)
        end

        if outItemID and outItemID > 0 then
          local iName, iLink, iLoc, iIcon = getItemInfoFields(link or outItemID)
          if not link then link = iLink end
          local eloc = equipLocation(outItemID) or iLoc
          if link and isCombatEquipLoc(eloc) then
            local name = iName or linkItemName(link) or safeStr(info.name)
              or ("Item #" .. tostring(outItemID))
            local icon = iIcon or getItemIcon(outItemID)
              or ((num(info.icon) or safeStr(info.icon)) and info.icon or nil)
            local reagents = readModernReagents(cts, rid, sch)
            storeRecipe(recipes, rid, {
              recipeID = rid,
              itemID = outItemID,
              link = link,
              name = name,
              icon = icon,
              equipLoc = eloc,
              profession = profName,
              reagents = reagents,
              observedAt = ts,
            })
            observed = observed + 1
          end
        end
      end
    end
  end
  return true, observed
end

local function scanClassicTradeSkill()
  local numSkillsFn = rawget(_G, "GetNumTradeSkills")
  local infoFn = rawget(_G, "GetTradeSkillInfo")
  local linkFn = rawget(_G, "GetTradeSkillItemLink")
  if type(numSkillsFn) ~= "function" or type(infoFn) ~= "function" or type(linkFn) ~= "function" then
    return 0
  end

  local okN, total = pcall(numSkillsFn)
  if not okN or not num(total) or total <= 0 then
    return 0
  end

  local profName = "Profession"
  local lineFn = rawget(_G, "GetTradeSkillLine")
  if type(lineFn) == "function" then
    local okLine, lineName = pcall(lineFn)
    if okLine then
      profName = safeStr(lineName) or profName
    end
  end

  local iconFn = rawget(_G, "GetTradeSkillIcon")
  local numReagFn = rawget(_G, "GetTradeSkillNumReagents")
  local reagInfoFn = rawget(_G, "GetTradeSkillReagentInfo")
  local reagLinkFn = rawget(_G, "GetTradeSkillReagentItemLink")

  local store = ensureStore(true)
  local recipes = store.recipes
  local ts = nowSec()
  local observed = 0

  for i = 1, math.floor(total) do
    local okI, rawName, skillType = pcall(infoFn, i)
    if okI and not safeIsSecret(skillType) and skillType ~= "header" and skillType ~= "subheader" then
      local okL, rawLink = pcall(linkFn, i)
      local link = okL and safeStr(rawLink) or nil
      local outItemID = itemIDOf(link)
      if link and outItemID and outItemID > 0 then
        local iName, _, iLoc, iIcon = getItemInfoFields(link or outItemID)
        local eloc = equipLocation(outItemID) or iLoc
        if isCombatEquipLoc(eloc) then
          local name = iName or safeStr(rawName) or linkItemName(link)
            or ("Item #" .. tostring(outItemID))
          local icon = iIcon or getItemIcon(outItemID)
          if not icon and type(iconFn) == "function" then
            local okIc, ic = pcall(iconFn, i)
            if okIc and (num(ic) or safeStr(ic)) then icon = ic end
          end

          local reagents = {}
          if type(numReagFn) == "function" and type(reagInfoFn) == "function" then
            local okNR, nr = pcall(numReagFn, i)
            if okNR and num(nr) and nr > 0 then
              for j = 1, math.floor(nr) do
                local okRI, rName, _, rReq = pcall(reagInfoFn, i, j)
                if okRI and num(rReq) and rReq > 0 then
                  local rLink = nil
                  if type(reagLinkFn) == "function" then
                    local okRL, rl = pcall(reagLinkFn, i, j)
                    if okRL then rLink = safeStr(rl) end
                  end
                  local rID = itemIDOf(rLink)
                  if rID and rID > 0 then
                    local cleanID = math.floor(rID)
                    reagents[#reagents + 1] = {
                      itemID = cleanID,
                      name = resolveReagentName(cleanID, rName, rLink),
                      required = math.floor(rReq),
                    }
                  end
                end
              end
            end
          end

          local skillName = (safeStr(rawName) or name):lower():gsub("%s+", " ")
          local key = ("item:%d:%s"):format(math.floor(outItemID), skillName)
          storeRecipe(recipes, key, {
            recipeID = nil,
            itemID = math.floor(outItemID),
            link = link,
            name = name,
            icon = icon,
            equipLoc = eloc,
            profession = profName,
            reagents = reagents,
            observedAt = ts,
          })
          observed = observed + 1
        end
      end
    end
  end

  return observed
end

function CR.ScanOpenProfession()
  if inCombat() then return 0, "in combat" end
  local cts = rawget(_G, "C_TradeSkillUI")
  local active, observed = scanModernTradeSkill(cts)
  if not active then
    observed = scanClassicTradeSkill()
  end
  if observed > 0 and type(pkg.Planner) == "table" then
    pkg.Planner._dirty = true
  end
  return observed
end

-- ── Bag Reagent Accounting, Honest OTG Pricing & Forager Bridge ───────────
function CR.CountBagItem(itemID)
  if inCombat() then return 0 end
  if not num(itemID) or itemID <= 0 then return 0 end
  local cleanID = math.floor(itemID)

  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemCount) == "function" then
    local ok, cnt = pcall(ci.GetItemCount, cleanID, false)
    if ok and num(cnt) and cnt >= 0 then
      return math.floor(cnt)
    end
  end
  local fn = rawget(_G, "GetItemCount")
  if type(fn) == "function" then
    local ok, cnt = pcall(fn, cleanID, false)
    if ok and num(cnt) and cnt >= 0 then
      return math.floor(cnt)
    end
  end
  return 0
end

function CR.EvaluateMaterials(reagents)
  local needTotal = 0
  local haveCapped = 0
  local missing = {}

  if type(reagents) == "table" and not safeIsSecret(reagents) then
    for _, r in ipairs(reagents) do
      if type(r) == "table" and not safeIsSecret(r) and num(r.required) and r.required > 0 then
        local req = math.floor(r.required)
        local have = (num(r.itemID) and r.itemID > 0) and CR.CountBagItem(r.itemID) or 0
        needTotal = needTotal + req
        haveCapped = haveCapped + math.min(have, req)
        if have < req then
          missing[#missing + 1] = {
            itemID = (num(r.itemID) and r.itemID > 0) and math.floor(r.itemID) or nil,
            name = safeStr(r.name)
              or (num(r.itemID) and ("Item #" .. tostring(math.floor(r.itemID))) or "Material"),
            required = req,
            have = have,
            missing = req - have,
          }
        end
      end
    end
  end

  return {
    needTotal = needTotal,
    haveCapped = haveCapped,
    missing = missing,
    craftableNow = (needTotal > 0 and #missing == 0),
  }
end

local function isAHDef(def)
  return type(def) == "table" and (def.kind == "auctionator" or def.kind == "tsm")
end

local function chooseAHPriceSource(ps)
  if type(ps) ~= "table" or type(ps.Available) ~= "function" then return nil end
  local okA, avail = pcall(ps.Available)
  if not okA or type(avail) ~= "table" then return nil end

  local availAH = {}
  local firstAH = nil
  for _, def in ipairs(avail) do
    if isAHDef(def) and safeStr(def.key) then
      availAH[def.key] = true
      if firstAH == nil then firstAH = def.key end
    end
  end
  if firstAH == nil then return nil end

  local otg = pkg.OnTheGrind
  if type(otg) == "table" and type(otg.EffectiveSourceKey) == "function" then
    local okE, eff = pcall(otg.EffectiveSourceKey)
    local effKey = okE and safeStr(eff) or nil
    if effKey and effKey ~= "VendorValue" and availAH[effKey] then
      return effKey
    end
  end
  return firstAH
end

function CR.EstimateMissingCost(missing)
  if type(missing) ~= "table" or #missing == 0 then return nil, nil end
  local ps = pkg.OnTheGrindPriceSources
  if type(ps) ~= "table" or type(ps.GetValue) ~= "function" then return nil, nil end

  local sourceKey = chooseAHPriceSource(ps)
  if not sourceKey then return nil, nil end

  local total = 0
  for _, entry in ipairs(missing) do
    if type(entry) ~= "table" or not num(entry.itemID) or entry.itemID <= 0
      or not num(entry.missing) or entry.missing <= 0 then
      return nil, nil
    end
    local okV, unitPrice = pcall(ps.GetValue, math.floor(entry.itemID), sourceKey)
    if not okV or not num(unitPrice) or unitPrice <= 0 then
      return nil, nil
    end
    total = total + math.floor(unitPrice) * math.floor(entry.missing)
  end
  return total, sourceKey
end

local BAR_TO_ORE = {
  ["Copper Bar"]            = "Copper Ore",
  ["Bronze Bar"]            = { "Copper Ore", "Tin Ore" },
  ["Tin Bar"]               = "Tin Ore",
  ["Silver Bar"]            = "Silver Ore",
  ["Iron Bar"]              = "Iron Ore",
  ["Steel Bar"]             = "Iron Ore",
  ["Gold Bar"]              = "Gold Ore",
  ["Mithril Bar"]           = "Mithril Ore",
  ["Truesilver Bar"]        = "Truesilver Ore",
  ["Thorium Bar"]           = "Thorium Ore",
  ["Enchanted Thorium Bar"] = "Thorium Ore",
  ["Dark Iron Bar"]         = "Dark Iron Ore",
}

function CR.FindForagerMaterial(missing)
  if type(missing) ~= "table" or #missing == 0 then return nil end
  local fg = pkg.Forager
  if type(fg) ~= "table" or type(fg.Answer) ~= "function" then return nil end

  for _, entry in ipairs(missing) do
    local matName = type(entry) == "table" and safeStr(entry.name) or nil
    if matName then
      local okDirect, ansDirect = pcall(fg.Answer, matName)
      if okDirect and type(ansDirect) == "table" and not safeIsSecret(ansDirect) then
        return matName
      end
      local oreEntry = BAR_TO_ORE[matName]
      if type(oreEntry) == "string" then
        local okOre, ansOre = pcall(fg.Answer, oreEntry)
        if okOre and type(ansOre) == "table" and not safeIsSecret(ansOre) then
          return oreEntry
        end
      elseif type(oreEntry) == "table" then
        for _, oreName in ipairs(oreEntry) do
          local okOre, ansOre = pcall(fg.Answer, oreName)
          if okOre and type(ansOre) == "table" and not safeIsSecret(ansOre) then
            return oreName
          end
        end
      end
    end
  end
  return nil
end

-- ── Route Provider ────────────────────────────────────────────────────────
function CR.Collect(ctx)
  local candidates, refused = {}, {}
  if inCombat() then
    return { candidates = candidates, refused = refused }
  end
  local PL = pkg.Planner
  if type(PL) ~= "table" or type(PL.JudgeLink) ~= "function" then
    return { candidates = candidates, refused = refused }
  end

  local recipes = CR.GetRecipes()
  local keys = {}
  for k in pairs(recipes) do
    keys[#keys + 1] = k
  end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)

  for _, key in ipairs(keys) do
    local rec = recipes[key]
    if type(rec) == "table" and not safeIsSecret(rec) then
      local link = safeStr(rec.link)
      local id = num(rec.itemID) and rec.itemID > 0 and math.floor(rec.itemID) or itemIDOf(link)
      local loc = safeStr(rec.equipLoc) or (id and equipLocation(id))
      if link and id and isCombatEquipLoc(loc) then
        local verdict, reason, qrow, rank, gainText, judgedSlots, slotLabel =
          PL.JudgeLink(link, id, loc, ctx)
        local itemName = safeStr(rec.name) or linkItemName(link) or ("Item #" .. tostring(id))
        if verdict == "UNKNOWN" or verdict == "BLOCKED" then
          refused[#refused + 1] = {
            link = link,
            name = itemName,
            itemID = id,
            route = "craft",
            verdict = verdict,
            reason = safeStr(reason) or "",
          }
        elseif verdict == "UPGRADE" then
          local mats = CR.EvaluateMaterials(rec.reagents)
          local estCost, priceSource, foragerMat = nil, nil, nil
          if not mats.craftableNow then
            estCost, priceSource = CR.EstimateMissingCost(mats.missing)
            foragerMat = CR.FindForagerMaterial(mats.missing)
          end

          local effortText
          if mats.craftableNow then
            effortText = "CRAFT " .. DOT .. " Now"
          elseif estCost ~= nil then
            effortText = "CRAFT " .. DOT .. " " .. tostring(mats.haveCapped) .. "/"
              .. tostring(mats.needTotal) .. " (~" .. formatCompactMoney(estCost) .. ")"
          else
            effortText = "CRAFT " .. DOT .. " " .. tostring(mats.haveCapped) .. "/"
              .. tostring(mats.needTotal) .. " mats"
          end

          local prof = safeStr(rec.profession) or "Craft"
          local detail
          if mats.craftableNow then
            detail = "Craftable now (" .. prof .. ")"
          elseif #mats.missing > 0 then
            local parts = {}
            for i = 1, math.min(3, #mats.missing) do
              local m = mats.missing[i]
              parts[#parts + 1] = tostring(m.missing) .. "x " .. tostring(m.name)
            end
            if #mats.missing > 3 then
              parts[#parts + 1] = "..."
            end
            detail = "Need " .. table.concat(parts, ", ")
          else
            detail = "Craft via " .. prof
          end

          local icon = (num(rec.icon) or safeStr(rec.icon)) and rec.icon or getItemIcon(id)
          candidates[#candidates + 1] = {
            route = "craft",
            action = (not mats.craftableNow and foragerMat) and "forager" or "craft",
            isImmediate = mats.craftableNow,
            effortText = effortText,
            material = foragerMat,
            profession = prof,
            recipeID = num(rec.recipeID) and math.floor(rec.recipeID) or nil,
            craftableNow = mats.craftableNow,
            missingMats = mats.missing,
            estMatCost = estCost,
            estPriceSource = priceSource,
            detail = detail,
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
  pkg.Planner.RegisterRoute("craft", CR.Collect)
end

if type(pkg.WatchEvents) == "function" then
  local listUpdatePending = false
  local function runProfessionScan()
    if inCombat() then return end
    local count = CR.ScanOpenProfession()
    if num(count) and count > 0 and type(pkg.Planner) == "table" then
      pkg.Planner._dirty = true
    end
  end
  pkg.WatchEvents({
    events = {
      "TRADE_SKILL_SHOW",
      "TRADE_SKILL_LIST_UPDATE",
      "TRADE_SKILL_DATA_SOURCE_CHANGED",
    },
    onBoot = function(boot) CR._bootFrame = boot end,
    onArmed = function(evf) CR._eventFrame = evf end,
    onEvent = function(_, ev)
      if inCombat() then return end
      if ev == "TRADE_SKILL_LIST_UPDATE" then
        if listUpdatePending then return end
        local ct = rawget(_G, "C_Timer")
        if type(ct) == "table" and type(ct.After) == "function" then
          listUpdatePending = true
          local ok = pcall(ct.After, 0.2, function()
            listUpdatePending = false
            runProfessionScan()
          end)
          if ok then return end
          listUpdatePending = false
        end
      end
      runProfessionScan()
    end,
  })
end

return CR
