-- MightiePack / Sources — "where does this item actually come from?"
--
-- The first half of the 100x roadmap's M1. Today the advisor answers "is this
-- better than what I have?" and stops: every upgrade it names is a dead end,
-- because nothing in the pack knows whether the item is reachable. This module
-- is the beginning of the answer, and it answers the only way this pack is
-- allowed to — from what the client actually said, or not at all.
--
-- THREE SOURCES OF TRUTH, IN THIS ORDER
--
--   1. `observed` — what this client told us at LOOT_OPENED, recorded per item
--      with a count, a first date and a last date. This costs nothing, needs no
--      database, and cannot be wrong about the player's own experience: "you
--      have taken this from a Defias Pillager three times, most recently on the
--      10th" is a fact, not an inference.
--
--   2. `pack` — rows the pack SHIPS, each carrying its citation
--      (Modules/Sources/Data.lua). Empty today, on purpose: a source without a
--      checkable basis is a guess, and a wrong source is worse than silence
--      because it sends the player somewhere that never had the item.
--
--   3. any provider another file registers through SRC.AddProvider — the seam
--      for the vendor / quest / craft / drop-table adapters that follow. It is
--      the same shape as Verdict.models: one registration point, no edits here.
--
-- THE DOCTRINE, ENFORCED HERE
--
-- A record that reaches a caller MUST carry a `basis` string. SRC.For refuses a
-- provider answer without one (`provider_without_basis`) rather than printing
-- it — the refusal is the feature. An empty answer is `no_source_known`, never
-- a fabricated "probably a drop".
--
-- WHAT THIS FILE DOES NOT DO
--
-- It does not scan the auction house, it does not read another addon's database,
-- and it does not guess from an item's name. GetLootSourceName is asked only if
-- the client exposes it, and a missing answer is COUNTED (observed.unnamed) so
-- the player can see how much of the world this client is willing to explain.
-- That count is the number the next phase is built on, so it is reported, not
-- hidden.
--
-- SAFETY. Every client read is pcall'd and screened with issecretvalue where the
-- client exposes it. The store is one key of MightiePackDB (`sources`, add-only,
-- schema'd); nothing else is touched, and no new SavedVariables global is added.

local addonName, pkg = ...

local SRC = {}
pkg.Sources = SRC

SRC.SCHEMA = 1
-- Bounds, in the shape Forager's memory uses: a hard cap per item and a hard cap
-- on items. Hitting either is counted, never silent.
SRC.MAX_PER_ITEM = 6
SRC.MAX_ITEMS = 3000

-- ── Safety helpers ──────────────────────────────────────────────────────────
local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function now()
  local fn = rawget(_G, "time")
  if type(fn) ~= "function" then return 0 end
  local ok, t = pcall(fn)
  if ok and type(t) == "number" then return t end
  return 0
end

local function shortDate(epoch)
  if type(epoch) ~= "number" or epoch <= 0 then return "unknown" end
  local fn = rawget(_G, "date")
  if type(fn) ~= "function" then return "unknown" end
  local ok, text = pcall(fn, "%m/%d", epoch)
  if ok and type(text) == "string" and text ~= "" then return text end
  return "unknown"
end

-- ── The store ───────────────────────────────────────────────────────────────
-- MightiePackDB.sources = {
--   schema = 1,
--   seen = { [itemID] = { [sourceKey] = { kind, name, zone, n, first, last } } },
--   observed = { events, named, unnamed, no_api, dropped, refused_cap },
-- }
-- Add-only: a missing field is filled in, an existing one is never restructured,
-- so an older build reading a newer store keeps its facts.
local function store()
  if type(MightiePackDB) ~= "table" then return nil end
  local s = MightiePackDB.sources
  if type(s) ~= "table" then
    s = { schema = SRC.SCHEMA, seen = {}, observed = {} }
    MightiePackDB.sources = s
  end
  if type(s.seen) ~= "table" then s.seen = {} end
  if type(s.schema) ~= "number" then s.schema = SRC.SCHEMA end
  local o = s.observed
  if type(o) ~= "table" then o = {} s.observed = o end
  for _, field in ipairs({ "events", "named", "unnamed", "no_api", "dropped", "refused_cap" }) do
    if type(o[field]) ~= "number" then o[field] = 0 end
  end
  return s
end

--- How many items carry at least one observation, and how many observations
--- stand behind them. The status line and the audit both read this.
function SRC.Stats()
  local s = store()
  local items, obs = 0, 0
  if s then
    for _, byKey in pairs(s.seen) do
      if type(byKey) == "table" then
        local any = false
        for _, rec in pairs(byKey) do
          if type(rec) == "table" then
            any = true
            obs = obs + (type(rec.n) == "number" and rec.n or 0)
          end
        end
        if any then items = items + 1 end
      end
    end
  end
  return items, obs, s and s.observed or {}
end

-- ── The item's own facts, as the client will tell them ──────────────────────
-- Not a source: reachability facts. Used by Describe, by the audit, and by any
-- provider that needs the item's level/quality/slot to reason about it.
function SRC.Item(itemID)
  if type(itemID) ~= "number" or itemID <= 0 then return nil end
  if safeIsSecret(itemID) then return nil end

  local facts = { itemID = itemID }

  local instant = rawget(_G, "GetItemInfoInstant")
  if type(instant) == "function" then
    local ok, name, link, quality, itemLevel, reqLevel, classID, subclassID, _, equipLoc =
      pcall(instant, itemID)
    if ok then
      if not safeIsSecret(name) and type(name) == "string" and name ~= "" then facts.name = name end
      if not safeIsSecret(link) and type(link) == "string" and link ~= "" then facts.link = link end
      if type(quality) == "number" then facts.quality = quality end
      if type(itemLevel) == "number" then facts.itemLevel = itemLevel end
      if type(reqLevel) == "number" then facts.reqLevel = reqLevel end
      if type(classID) == "number" then facts.classID = classID end
      if type(subclassID) == "number" then facts.subclassID = subclassID end
      if type(equipLoc) == "string" then facts.equipLoc = equipLoc end
    end
  end

  -- sellPrice is the client's own vendor value (the 11th return of the 3.3.5
  -- GetItemInfo shape — r[12] below, because r[1] is pcall's own ok). It is NOT a
  -- vendor location and is never reported as one.
  local cinfo = rawget(_G, "C_Item")
  local infoFn = (type(cinfo) == "table" and type(cinfo.GetItemInfo) == "function" and cinfo.GetItemInfo)
    or rawget(_G, "GetItemInfo")
  if type(infoFn) == "function" then
    -- Read by position into a table rather than a long return list: a client that
    -- answers with fewer values leaves the tail nil, which reads as "the client
    -- did not say", and the positions stay legible.
    local r = { pcall(infoFn, itemID) }
    if r[1] then
      if facts.name == nil and not safeIsSecret(r[2])
        and type(r[2]) == "string" and r[2] ~= "" then facts.name = r[2] end
      if facts.link == nil and not safeIsSecret(r[3])
        and type(r[3]) == "string" and r[3] ~= "" then facts.link = r[3] end
      if type(r[8]) == "string" and r[8] ~= "" then facts.subtype = r[8] end
      if type(r[12]) == "number" and r[12] > 0 then facts.sellPrice = r[12] end
    end
  end

  return facts
end

-- ── Recording one observation ───────────────────────────────────────────────
--- Record that `itemID` was taken from `name` (a creature or an object), in
--- `zone`. Silent on anything it cannot trust; the counters say what happened.
--- sourceKind is "drop" (a creature) or "object" (a node, chest, or other
--- game object) or nil when the client would not say.
function SRC.Record(itemID, name, sourceKind, zone)
  if type(itemID) ~= "number" or itemID <= 0 or safeIsSecret(itemID) then return false end
  if safeIsSecret(name) then name = nil end
  if safeIsSecret(zone) then zone = nil end
  if name ~= nil and (type(name) ~= "string" or name == "") then name = nil end
  if zone ~= nil and (type(zone) ~= "string" or zone == "") then zone = nil end

  local s = store()
  if not s then return false end

  local kind = (sourceKind == "drop" or sourceKind == "object") and sourceKind or "unknown"
  local key = kind .. "|" .. (name or "unnamed") .. "|" .. (zone or "")

  local byKey = s.seen[itemID]
  if type(byKey) ~= "table" then
    -- The item cap is on ITEMS, not observations: once full, new items are
    -- refused and counted, so the store cannot grow without bound in a session
    -- that loots a thousand different things.
    local count = 0
    for _ in pairs(s.seen) do count = count + 1 end
    if count >= SRC.MAX_ITEMS then
      s.observed.refused_cap = s.observed.refused_cap + 1
      return false
    end
    byKey = {}
    s.seen[itemID] = byKey
  end

  local rec = byKey[key]
  local t = now()
  if type(rec) ~= "table" then
    -- Per-item cap: drop the weakest existing record rather than refuse the new
    -- one, and count the eviction. A source seen once losing to a source seen
    -- nine times is the right trade; losing silently would not be.
    local n = 0
    for _ in pairs(byKey) do n = n + 1 end
    if n >= SRC.MAX_PER_ITEM then
      local weakestKey, weakestN = nil, math.huge
      for k, r in pairs(byKey) do
        local rn = (type(r) == "table" and type(r.n) == "number") and r.n or 0
        if rn < weakestN then weakestKey, weakestN = k, rn end
      end
      if weakestKey then byKey[weakestKey] = nil end
      s.observed.dropped = s.observed.dropped + 1
    end
    byKey[key] = { kind = kind, name = name, zone = zone, n = 1, first = t, last = t }
    return true
  end

  rec.n = (type(rec.n) == "number" and rec.n or 0) + 1
  rec.last = t
  if not rec.first then rec.first = t end
  return true
end

-- ── The loot hook ───────────────────────────────────────────────────────────
-- One read per LOOT_OPENED. GetLootSourceName is asked per slot when the client
-- has it, then without an argument (some clients answer per window). Neither
-- shape is proven on Forever, so every outcome is counted: `no_api` when the
-- function does not exist at all, `unnamed` when it exists and would not say.
local function lootSourceName(slot)
  local fn = rawget(_G, "GetLootSourceName")
  if type(fn) ~= "function" then return nil, "no_api" end
  local ok, a, b = pcall(fn, slot)
  if not ok then return nil, "error" end
  if type(a) == "string" and a ~= "" then return a, "api" end
  if type(b) == "string" and b ~= "" then return b, "api" end
  return nil, "empty"
end

local function lootSourceKind(slot)
  local fn = rawget(_G, "GetLootSourceInfo")
  if type(fn) ~= "function" then return nil end
  local ok, first = pcall(fn, slot)
  if not ok then return nil end
  -- The classic GUID shapes: Creature-0-… for a corpse, GameObject-… for a node
  -- or chest. Anything else is not interpreted.
  if type(first) == "string" then
    if first:find("^Creature%-") then return "drop" end
    if first:find("^GameObject%-") then return "object" end
  end
  return nil
end

local function itemIDFromLink(link)
  if type(link) ~= "string" then return nil end
  -- Anchored on the ITEM hyperlink shape (`|Hitem:1234:...`). A looser "item:"
  -- search also matches `|Hcitem:` (currency) and `|Hquest:` payloads, and a
  -- currency id recorded as an item source is a wrong answer with a citation.
  local id = link:match("%|Hitem:(%d+)")
  if id then return tonumber(id) end
  return nil
end

--- Read the open loot window and record every item it carries. Public so
--- `/mp source` can run it on demand and so the spec can drive it directly.
function SRC.ObserveLoot()
  local numFn = rawget(_G, "GetNumLootItems")
  local linkFn = rawget(_G, "GetLootSlotLink")
  if type(numFn) ~= "function" or type(linkFn) ~= "function" then return 0 end

  local okN, n = pcall(numFn)
  if not okN or type(n) ~= "number" then return 0 end

  local s = store()
  if s then s.observed.events = s.observed.events + 1 end

  local zoneFn = rawget(_G, "GetRealZoneText")
  local zone
  if type(zoneFn) == "function" then
    local okZ, z = pcall(zoneFn)
    if okZ and not safeIsSecret(z) and type(z) == "string" and z ~= "" then zone = z end
  end

  local recorded = 0
  for i = 1, n do
    local okL, link = pcall(linkFn, i)
    local itemID = okL and itemIDFromLink(link) or nil
    if itemID then
      local name, why = lootSourceName(i)
      if not name then
        name, why = lootSourceName()   -- the no-argument shape
      end
      if s then
        if why == "no_api" then
          s.observed.no_api = s.observed.no_api + 1
        elseif name then
          s.observed.named = s.observed.named + 1
        else
          s.observed.unnamed = s.observed.unnamed + 1
        end
      end
      if SRC.Record(itemID, name, lootSourceKind(i), zone) then
        recorded = recorded + 1
      end
    end
  end
  return recorded
end

-- ── Providers ──────────────────────────────────────────────────────────────
SRC.providers = {}

--- Register a provider. `fn(itemID, facts)` returns a record with a `basis`,
--- or nil. Registering the same name twice replaces it, so a reload or a test
--- cannot double-register.
function SRC.AddProvider(name, fn)
  if type(name) ~= "string" or name == "" or type(fn) ~= "function" then return false end
  for _, p in ipairs(SRC.providers) do
    if p.name == name then
      p.fn = fn
      return true
    end
  end
  SRC.providers[#SRC.providers + 1] = { name = name, fn = fn }
  return true
end

--- The best observation for one item: highest count, most recent as tiebreak.
local function observedBest(itemID, facts)
  local s = store()
  if not s then return nil end
  local byKey = s.seen[itemID]
  if type(byKey) ~= "table" then return nil end
  local best
  for _, rec in pairs(byKey) do
    if type(rec) == "table" then
      if not best
        or (rec.n or 0) > (best.n or 0)
        or ((rec.n or 0) == (best.n or 0) and (rec.last or 0) > (best.last or 0)) then
        best = rec
      end
    end
  end
  if not best then return nil end
  return {
    kind = best.kind or "unknown",
    name = best.name,
    place = best.zone,
    n = best.n or 1,
    first = best.first,
    last = best.last,
    basis = "observed",
    itemID = itemID,
    itemName = facts and facts.name or nil,
  }
end

local function packRow(itemID, facts)
  local SD = pkg.SourceData
  if type(SD) ~= "table" or type(SD.For) ~= "function" then return nil end
  -- The first validated row is the answer. (This was a `for` loop that returned
  -- on its first iteration; luacheck read that correctly as a loop that runs at
  -- most once, which is a table lookup wearing a loop's clothes.)
  local row = SD.For(itemID)[1]
  if type(row) ~= "table" then return nil end
  return {
    kind = row.kind,
    name = row.name,
    place = row.place or row.zone,
    questID = row.questID,
    price = row.price,
    profession = row.profession,
    reagents = row.reagents,
    chance = row.chance,
    basis = row.basis,
    itemID = itemID,
    itemName = facts and facts.name or nil,
  }
end

-- Order matters and is deliberate: what the player has seen beats what the pack
-- ships, because the observation is about THIS client.
SRC.AddProvider("observed", observedBest)
SRC.AddProvider("pack", packRow)

--- The one answer for one item: a record with a basis, or nil + the reason.
function SRC.For(itemID)
  -- Secret first: a secret value on this client is not a number, and calling it
  -- "no item" would hide the one reason the caller most needs to hear.
  if safeIsSecret(itemID) then return nil, "secret" end
  if type(itemID) ~= "number" or itemID <= 0 then return nil, "no_item" end

  local facts = SRC.Item(itemID)
  for _, p in ipairs(SRC.providers) do
    local ok, rec = pcall(p.fn, itemID, facts)
    if ok and type(rec) == "table" then
      -- THE DOCTRINE. A provider answer without a checkable basis is refused
      -- here, at the one seam every caller passes through.
      if type(rec.basis) ~= "string" or rec.basis:match("^%s*$") then
        return nil, "provider_without_basis"
      end
      rec.provider = p.name
      return rec
    end
  end
  return nil, "no_source_known"
end

--- Every observation the store holds for one item, best first. Used by the
--- console command; the UI reads only SRC.For.
function SRC.All(itemID)
  local out = {}
  local s = store()
  if not s or type(itemID) ~= "number" then return out end
  local byKey = s.seen[itemID]
  if type(byKey) ~= "table" then return out end
  for _, rec in pairs(byKey) do
    if type(rec) == "table" then
      out[#out + 1] = {
        kind = rec.kind, name = rec.name, place = rec.zone,
        n = rec.n or 1, first = rec.first, last = rec.last, basis = "observed",
      }
    end
  end
  table.sort(out, function(a, b)
    if (a.n or 0) ~= (b.n or 0) then return (a.n or 0) > (b.n or 0) end
    return (a.last or 0) > (b.last or 0)
  end)
  return out
end

-- ── Plain words ────────────────────────────────────────────────────────────
--- One line, in the words a player uses. Never states a chance it was not given.
function SRC.Describe(rec)
  if type(rec) ~= "table" then return "no source" end
  local kind = rec.kind or "unknown"
  if kind == "drop" then
    local where = rec.place and (" in " .. tostring(rec.place)) or ""
    local chance = rec.chance and (" — chance " .. math.floor(rec.chance * 100 + 0.5) .. "%")
      or ""
    local seen = rec.n and (" (" .. rec.n .. " seen)") or ""
    return ("drops from %s%s%s%s"):format(rec.name or "an unnamed creature", where, chance, seen)
  elseif kind == "object" then
    local where = rec.place and (" in " .. tostring(rec.place)) or ""
    return ("from %s%s%s"):format(rec.name or "a node or chest", where,
      rec.n and (" (" .. rec.n .. " seen)") or "")
  elseif kind == "quest" then
    return ("quest reward: %s%s"):format(rec.name or tostring(rec.questID or "?"),
      rec.place and (" (" .. tostring(rec.place) .. ")") or "")
  elseif kind == "vendor" then
    local price = rec.price and (" — %dg %02ds %02dc"):format(
      math.floor(rec.price / 10000), math.floor(rec.price / 100) % 100, rec.price % 100) or ""
    return ("sold by %s%s%s"):format(rec.name or "a vendor",
      rec.place and (" in " .. tostring(rec.place)) or "", price)
  elseif kind == "craft" then
    return ("crafted by %s%s"):format(rec.profession or "a profession",
      rec.name and (" (" .. tostring(rec.name) .. ")") or "")
  end
  local where = rec.place and (" in " .. tostring(rec.place)) or ""
  return ("seen at %s%s%s"):format(rec.name or "an unnamed source", where,
    rec.n and (" (" .. rec.n .. " seen)") or "")
end

-- ── The audit ──────────────────────────────────────────────────────────────
--- Ask the chain about a list of item ids and count the answers. This is the
--- number the source layer's gate is written against: of everything the pack can
--- see, how much of it can the pack explain?
function SRC.Audit(itemIDs)
  local report = {
    asked = 0, sourced = 0, refused = 0,
    byCode = {}, byKind = {}, byProvider = {}, providers = #SRC.providers,
  }
  if type(itemIDs) ~= "table" then return report end
  for _, itemID in ipairs(itemIDs) do
    if type(itemID) == "number" and itemID > 0 then
      report.asked = report.asked + 1
      local rec, code = SRC.For(itemID)
      if rec then
        report.sourced = report.sourced + 1
        local kind = rec.kind or "unknown"
        report.byKind[kind] = (report.byKind[kind] or 0) + 1
        local p = rec.provider or "?"
        report.byProvider[p] = (report.byProvider[p] or 0) + 1
      else
        report.refused = report.refused + 1
        local c = code or "unknown"
        report.byCode[c] = (report.byCode[c] or 0) + 1
      end
    end
  end
  return report
end

--- Every item the pack can see right now: worn slots 1..19 plus the bags.
--- Read-only; returns an empty list in combat rather than a partial one.
function SRC.CollectItemIDs()
  local ids, seen = {}, {}
  local function add(itemID)
    if type(itemID) == "number" and itemID > 0 and not seen[itemID] then
      seen[itemID] = true
      ids[#ids + 1] = itemID
    end
  end

  local combat = rawget(_G, "InCombatLockdown")
  if type(combat) == "function" then
    local okC, locked = pcall(combat)
    if okC and locked then return ids end
  end

  local worn = rawget(_G, "GetInventoryItemID")
  if type(worn) == "function" then
    for slot = 1, 19 do
      local ok, id = pcall(worn, "player", slot)
      if ok and type(id) == "number" and id > 0 and not safeIsSecret(id) then add(id) end
    end
  end

  local numBag = rawget(_G, "NUM_BAG_SLOTS")   -- a client constant, read rather than referenced
  local containerFn = rawget(_G, "C_Container")
  local getItemID
  if type(containerFn) == "table" and type(containerFn.GetContainerItemID) == "function" then
    getItemID = containerFn.GetContainerItemID
  elseif type(rawget(_G, "GetContainerItemID")) == "function" then
    getItemID = rawget(_G, "GetContainerItemID")
  end
  if type(getItemID) == "function" and type(numBag) == "number" then
    for bag = 0, numBag do
      for slot = 1, 20 do
        local ok, id = pcall(getItemID, bag, slot)
        if ok and type(id) == "number" and id > 0 and not safeIsSecret(id) then add(id) end
      end
    end
  end
  return ids
end

--- One line for `/mp status`.
function SRC.ProbeLine()
  local items, obs, o = SRC.Stats()
  local shipped, total = 0, 0
  local SD = pkg.SourceData
  if type(SD) == "table" and type(SD.Count) == "function" then
    shipped, total = SD.Count()
  end
  return ("sources: %d item(s) with an observation, %d observation(s); %d shipped row(s) of %d"
    .. "; loot source reads: %d named / %d unnamed / %d no-api")
    :format(items, obs, shipped, total, o.named or 0, o.unnamed or 0, o.no_api or 0)
end

-- ── The console surface ────────────────────────────────────────────────────
-- `/mp source …`, dispatched from Core.lua. Console only for now: the source
-- line reaches a tooltip and the plan page in the next build, once the data is
-- worth showing there. The command exists first so the answers can be checked
-- before anything draws them.
local function itemIDFromArg(arg)
  if type(arg) ~= "string" then return nil end
  local fromLink = arg:match("item:(%d+)")
  if fromLink then return tonumber(fromLink) end
  local bare = arg:match("^%s*(%d+)%s*$")
  if bare then return tonumber(bare) end
  return nil
end

local function sortedPairsText(map)
  local parts = {}
  for k, n in pairs(map or {}) do parts[#parts + 1] = tostring(k) .. " " .. tostring(n) end
  table.sort(parts)
  return table.concat(parts, ", ")
end

function SRC.HandleSlash(rest)
  local word, arg = (rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
  word = (word or ""):lower()

  if word == "" or word == "help" then
    pkg.Print("/mp source <item link or id> — where this client says the item comes from")
    pkg.Print("/mp source audit — how much of what you carry the pack can explain")
    pkg.Print("/mp source loot — read the open loot window now")
    return
  end

  if word == "loot" then
    pkg.Print(("source: read %d item(s) from the open loot window"):format(SRC.ObserveLoot()))
    return
  end

  if word == "audit" then
    local ids = SRC.CollectItemIDs()
    if #ids == 0 then
      pkg.Print("source audit: nothing to read (no bag API on this client, or in combat)")
      return
    end
    local r = SRC.Audit(ids)
    local pct = math.floor(r.sourced * 100 / math.max(r.asked, 1) + 0.5)
    pkg.Print(("source audit: %d item(s) asked, %d with a known source (%d%%), %d refused")
      :format(r.asked, r.sourced, pct, r.refused))
    if next(r.byKind) then pkg.Print("  by kind: " .. sortedPairsText(r.byKind)) end
    if next(r.byCode) then pkg.Print("  refused: " .. sortedPairsText(r.byCode)) end
    local names = {}
    for _, p in ipairs(SRC.providers) do names[#names + 1] = p.name end
    pkg.Print("  providers: " .. table.concat(names, ", "))
    local _, _, o = SRC.Stats()
    pkg.Print(("  loot reads: %d named, %d unnamed, %d no-api, over %d event(s)")
      :format(o.named or 0, o.unnamed or 0, o.no_api or 0, o.events or 0))
    return
  end

  local itemID = itemIDFromArg(arg ~= "" and arg or word)
  if not itemID then
    pkg.Print("source: give an item link or an item id (or `audit`, `loot`)")
    return
  end

  local facts = SRC.Item(itemID)
  pkg.Print(("source: %s (item %d)"):format(
    (facts and facts.name) or "unknown item on this client", itemID))

  local rec, code = SRC.For(itemID)
  if rec then
    pkg.Print("  " .. SRC.Describe(rec))
    pkg.Print(("  basis: %s, via %s"):format(rec.basis, rec.provider or "?"))
    if type(rec.last) == "number" and rec.last > 0 then
      pkg.Print("  last seen " .. shortDate(rec.last))
    end
  else
    pkg.Print("  no source known on this client (" .. tostring(code) .. ")")
    if facts and facts.sellPrice then
      pkg.Print(("  vendor value %s — the client states a price, not a seller")
        :format((("%dg %02ds %02dc"):format(
          math.floor(facts.sellPrice / 10000),
          math.floor(facts.sellPrice / 100) % 100,
          facts.sellPrice % 100))))
    end
  end

  local all = SRC.All(itemID)
  if #all > 1 then
    for i = 2, math.min(#all, 4) do
      pkg.Print("  also: " .. SRC.Describe(all[i]))
    end
  end
end

pkg.SourcesProbeLine = function() return SRC.ProbeLine() end

-- ── Self-arm ───────────────────────────────────────────────────────────────
-- LOOT_OPENED only, one frame, created after the addon loads. There is nothing
-- to unregister: the frame lives as long as the session, exactly like the
-- pack's other feature frames.
function SRC.EnableRuntime()
  if SRC._runtime then return true end
  local cf = rawget(_G, "CreateFrame")
  if type(cf) ~= "function" then return false end
  local okE, events = pcall(cf, "Frame")
  if not okE or type(events) ~= "table" then return false end
  SRC.events = events
  if type(events.SetScript) == "function" then
    pcall(events.SetScript, events, "OnEvent", function(_, event)
      if event == "LOOT_OPENED" then pcall(SRC.ObserveLoot) end
    end)
  end
  if type(events.RegisterEvent) == "function" then
    pcall(events.RegisterEvent, events, "LOOT_OPENED")
  end
  SRC._runtime = true
  return true
end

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
            pcall(SRC.EnableRuntime)
            if type(boot.UnregisterEvent) == "function" then
              pcall(boot.UnregisterEvent, boot, "ADDON_LOADED")
            end
          end
        end)
      end
    end
  end
end
