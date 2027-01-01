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

--- OFF BY DEFAULT, and it stays off until a live corpse says otherwise.
---
--- Some clients answer `GetLootSourceName()` with no argument, naming the thing
--- the whole window came from. Others answer the same call with the LOOTED ITEM's
--- name — which, recorded as a source, would make every drop its own origin: a
--- wrong answer wearing a citation, which is the one failure this layer exists to
--- prevent. Nothing in the client docs settles which shape Forever has, so the
--- fallback is a switch, not a guess. `/mp source probe` reads both shapes on an
--- open window without recording anything; flip this to true only after that
--- probe shows a name that is not an item in the window.
SRC.ALLOW_WINDOW_SOURCE_FALLBACK = false

-- ── Safety helpers ──────────────────────────────────────────────────────────
local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

--- A number safe to COMPARE (H8, Dec 14 2026). Secret FIRST, every time: on
--- this client a secret value reports type(v) == "number", and any relational
--- comparison on it throws -- so `type(v) ~= "number" or v <= 0` is not a
--- guard, it is the error it was meant to stop. NaN is refused too: it is a
--- number, it is not an ID, and it compares false against everything.
local function safeNum(v)
  if safeIsSecret(v) then return nil end
  if type(v) ~= "number" or v ~= v then return nil end
  return v
end

--- A positive ID from a possibly-secret read, or nil. Same order: secret
--- before any compare.
local function safePosID(v)
  local n = safeNum(v)
  if n ~= nil and n > 0 and n ~= math.huge and n == math.floor(n) then return n end
  return nil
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
-- A non-table sub-key gets the root stores' keep-and-say discipline
-- (audit F6 / Hark S3-08): the bad value is kept under the parent
-- store's _corrupt, keyed by its field name, one chat line says so,
-- and only then is the field reset. The old shape replaced seen /
-- observed / the sources table itself silently, and the facts
-- vanished without a trace. Kept values do not nest: corrupting
-- the same key twice overwrites the first kept value (true at
-- every _corrupt site; Ara's group-8 review note).
local function keepSubCorrupt(parent, key, bad, label)
  if type(parent._corrupt) == "table" then
    parent._corrupt[key] = bad
  elseif parent._corrupt == nil then
    parent._corrupt = { [key] = bad }
  else
    parent._corrupt = { kept = parent._corrupt, [key] = bad }
  end
  if type(pkg.Print) == "function" then
    pkg.Print(label .. " was not a table; the old value was kept under "
      .. "_corrupt." .. key .. " and the field was reset.")
  end
end

local function store()
  if type(MightiePackDB) ~= "table" then return nil end
  local s = MightiePackDB.sources
  if s ~= nil and type(s) ~= "table" then
    keepSubCorrupt(MightiePackDB, "sources", s, "MightiePackDB.sources")
    s = nil
  end
  if type(s) ~= "table" then
    s = { schema = SRC.SCHEMA, seen = {}, observed = {} }
    MightiePackDB.sources = s
  end
  if s.seen ~= nil and type(s.seen) ~= "table" then
    keepSubCorrupt(s, "seen", s.seen, "MightiePackDB.sources.seen")
    s.seen = {}
  end
  if type(s.seen) ~= "table" then s.seen = {} end
  if type(s.schema) ~= "number" then s.schema = SRC.SCHEMA end
  local o = s.observed
  if o ~= nil and type(o) ~= "table" then
    keepSubCorrupt(s, "observed", o, "MightiePackDB.sources.observed")
    o = {}
    s.observed = o
  end
  if type(o) ~= "table" then o = {} s.observed = o end
  for _, field in ipairs({ "events", "named", "unnamed", "no_api", "dropped", "refused_cap", "deduped" }) do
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
--
-- TWO CALLS, TWO SHAPES, and they are not alike. The client's own generated API
-- docs (Blizzard_APIDocumentationGenerated/ItemDocumentation.lua) say:
--
--   C_Item.GetItemInfoInstant(itemInfo) -> itemID, itemType, itemSubType,
--       itemEquipLoc, icon (fileID), classID, subClassID        -- seven values,
--       no name, no link, no quality, no levels, no price
--   C_Item.GetItemInfo(itemInfo) -> itemName, itemLink, itemQuality, itemLevel,
--       itemMinLevel, itemType, itemSubType, itemStackCount, itemEquipLoc,
--       itemTexture, sellPrice, classID, subclassID, bindType, ...
--
-- The first build of this file read the instant call in the GetItemInfo order,
-- which stored the itemType string ("Armor") as the item's link, the icon file
-- ID as its required level, and never set equipLoc at all — and because the link
-- was already "filled", the real link from GetItemInfo was skipped. Only
-- equipLoc, classID and subClassID are taken from the instant call now; every
-- other field comes from the full read, where it is defined.
function SRC.Item(itemID)
  -- Secret first: a secret value reports type(v) == "number", so the compare
  -- below would throw before the old guard could see it.
  if safeIsSecret(itemID) then return nil end
  if type(itemID) ~= "number" or itemID <= 0 then return nil end

  local facts = { itemID = itemID }

  local cinfo = rawget(_G, "C_Item")
  local instantFn = (type(cinfo) == "table" and type(cinfo.GetItemInfoInstant) == "function"
    and cinfo.GetItemInfoInstant) or rawget(_G, "GetItemInfoInstant")
  if type(instantFn) == "function" then
    -- pcall offsets: r[1] is ok, so itemType is 3, itemSubType 4, itemEquipLoc 5,
    -- icon 6, classID 7, subClassID 8.
    local r = { pcall(instantFn, itemID) }
    if r[1] then
      if not safeIsSecret(r[3]) and type(r[3]) == "string" and r[3] ~= "" then
        facts.itemType = r[3]
      end
      if not safeIsSecret(r[4]) and type(r[4]) == "string" and r[4] ~= "" then
        facts.subtype = r[4]
      end
      if not safeIsSecret(r[5]) and type(r[5]) == "string" and r[5] ~= "" then
        facts.equipLoc = r[5]
      end
      if facts.icon == nil and not safeIsSecret(r[6])
        and ((safeNum(r[6]) ~= nil and r[6] > 0) or (type(r[6]) == "string" and r[6] ~= "")) then
        facts.icon = r[6]
      end
      local c7, c8 = safeNum(r[7]), safeNum(r[8])
      if c7 ~= nil then facts.classID = c7 end
      if c8 ~= nil then facts.subclassID = c8 end
    end
  end

  -- The full read. Positions are the documented ones above, shifted by pcall's
  -- own ok: r[2] name, r[3] link, r[4] quality, r[5] itemLevel, r[6] reqLevel,
  -- r[7] itemType, r[8] subtype, r[10] equipLoc, r[12] sellPrice, r[13] classID,
  -- r[14] subclassID. A client that answers with fewer values leaves the tail
  -- nil, which reads as "the client did not say" rather than as a zero.
  local infoFn = (type(cinfo) == "table" and type(cinfo.GetItemInfo) == "function"
    and cinfo.GetItemInfo) or rawget(_G, "GetItemInfo")
  if type(infoFn) == "function" then
    local r = { pcall(infoFn, itemID) }
    if r[1] then
      if facts.name == nil and not safeIsSecret(r[2])
        and type(r[2]) == "string" and r[2] ~= "" then facts.name = r[2] end
      if facts.link == nil and not safeIsSecret(r[3])
        and type(r[3]) == "string" and r[3] ~= "" then facts.link = r[3] end
      local q, il, rl = safeNum(r[4]), safeNum(r[5]), safeNum(r[6])
      if facts.quality == nil and q ~= nil then facts.quality = q end
      if facts.itemLevel == nil and il ~= nil then facts.itemLevel = il end
      if facts.reqLevel == nil and rl ~= nil then facts.reqLevel = rl end
      if facts.equipLoc == nil and not safeIsSecret(r[10])
        and type(r[10]) == "string" and r[10] ~= "" then facts.equipLoc = r[10] end
      if facts.icon == nil and not safeIsSecret(r[11])
        and ((safeNum(r[11]) ~= nil and r[11] > 0) or (type(r[11]) == "string" and r[11] ~= "")) then
        facts.icon = r[11]
      end
      -- sellPrice is the client's own vendor value. It is NOT a vendor location
      -- and is never reported as one.
      local sp = safeNum(r[12])
      if sp ~= nil and sp > 0 then facts.sellPrice = sp end
      local c13, c14 = safeNum(r[13]), safeNum(r[14])
      if facts.classID == nil and c13 ~= nil then facts.classID = c13 end
      if facts.subclassID == nil and c14 ~= nil then facts.subclassID = c14 end
    end
  end

  return facts
end

--- Ask the client to load an item's full data, so the next read has a name.
--- Some clients answer GetItemInfo with name=nil until the item is cached, and
--- C_Item.RequestLoadItemDataByID (in this client's generated docs) is the
--- documented way to ask. A no-op where the client does not carry it.
function SRC.RequestItemData(itemID)
  if safeIsSecret(itemID) then return false end
  if type(itemID) ~= "number" or itemID <= 0 then return false end
  local cinfo = rawget(_G, "C_Item")
  local fn = (type(cinfo) == "table" and type(cinfo.RequestLoadItemDataByID) == "function"
    and cinfo.RequestLoadItemDataByID) or nil
  if type(fn) ~= "function" then return false end
  local ok = pcall(fn, itemID)
  return ok
end

-- ── Recording one observation ───────────────────────────────────────────────
--- Record that `itemID` was taken from `name` (a creature or an object), in
--- `zone`. Silent on anything it cannot trust; the counters say what happened.
--- sourceKind is "drop" (a creature) or "object" (a node, chest, or other
--- game object) or nil when the client would not say.
function SRC.Record(itemID, name, sourceKind, zone)
  if safeIsSecret(itemID) then return false end
  if type(itemID) ~= "number" or itemID <= 0 then return false end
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
      -- Evict the weakest record, and among equals the one nobody has seen for
      -- longest. `pairs` order is arbitrary — two sources seen once each would
      -- otherwise lose whichever the table happened to yield first, which is a
      -- coin toss deciding what the player's own history forgets.
      local weakestKey, weakestN, weakestLast
      for k, r in pairs(byKey) do
        local rn = (type(r) == "table" and type(r.n) == "number") and r.n or 0
        local rl = (type(r) == "table" and type(r.last) == "number") and r.last or 0
        if weakestKey == nil or rn < weakestN or (rn == weakestN and rl < weakestLast) then
          weakestKey, weakestN, weakestLast = k, rn, rl
        end
      end
      if weakestKey then byKey[weakestKey] = nil end
      s.observed.dropped = s.observed.dropped + 1
    end
    byKey[key] = { kind = kind, name = name, zone = zone, n = 1, first = t, last = t }
    if type(pkg.Planner) == "table" then pkg.Planner._dirty = true end
    return true
  end

  rec.n = (type(rec.n) == "number" and rec.n or 0) + 1
  rec.last = t
  if not rec.first then rec.first = t end
  if type(pkg.Planner) == "table" then pkg.Planner._dirty = true end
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
  -- Screened: the loot APIs are not in the client's generated docs at all, so a
  -- secret value here is unproven rather than impossible, and handing one to
  -- string operations is a hard error on this client.
  if safeIsSecret(a) then a = nil end
  if safeIsSecret(b) then b = nil end
  if type(a) == "string" and a ~= "" then return a, "api" end
  if type(b) == "string" and b ~= "" then return b, "api" end
  return nil, "empty"
end

local function lootSourceGuid(slot)
  local fn = rawget(_G, "GetLootSourceInfo")
  if type(fn) ~= "function" then return nil end
  local ok, first = pcall(fn, slot)
  if not ok then return nil end
  -- Identity, not a label: the GUID shapes are Creature-0-… for a corpse and
  -- GameObject-… for a node or chest. Anything else is used for neither identity
  -- nor kind — a number or a display name here would be a guess about what it is.
  if safeIsSecret(first) then return nil end
  if type(first) == "string" then
    if first:find("^Creature%-") or first:find("^GameObject%-") then return first end
  end
  return nil
end

local function kindFromGuid(guid)
  if type(guid) ~= "string" then return nil end
  if guid:find("^Creature%-") then return "drop" end
  if guid:find("^GameObject%-") then return "object" end
  return nil
end

-- One corpse, counted once. A reopened body with loot still on it — or a second
-- `/mp source loot` on the same open window — used to record the same items again
-- and bump `n`, which would have inflated the one number this layer exists to
-- make trustworthy.
--
-- Two session-only sets, never saved:
--   _seenByGuid     (guid .. ":" .. itemID) — a given source pays once per
--                    session, however many times the window is opened.
--   _seenThisWindow (itemID) — a client that will not name a GUID still gets one
--                    record per window, cleared when the window closes.
SRC.MAX_SEEN_KEYS = 5000
SRC._seenByGuid = {}
SRC._seenThisWindow = {}

local function alreadyRecorded(guid, itemID)
  if guid then
    local key = guid .. ":" .. tostring(itemID)
    if SRC._seenByGuid[key] then return true end
    -- Bounded: a long session that loots everything must not grow an ever-set.
    local n = 0
    for _ in pairs(SRC._seenByGuid) do n = n + 1 end
    if n >= SRC.MAX_SEEN_KEYS then SRC._seenByGuid = {} end
    SRC._seenByGuid[key] = true
    return false
  end
  local key = tostring(itemID)
  if SRC._seenThisWindow[key] then return true end
  SRC._seenThisWindow[key] = true
  return false
end

--- The window closed: the no-GUID set starts again. Public so a spec can drive
--- the same transition the event does.
function SRC.EndLootWindow()
  SRC._seenThisWindow = {}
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
  if type(numFn) ~= "function" or type(linkFn) ~= "function" then return 0, 0 end

  local okN, n = pcall(numFn)
  if not okN or type(n) ~= "number" or safeIsSecret(n) then return 0, 0 end
  -- No window is not an event: counting one made `observed.events` climb every
  -- time someone typed `/mp source loot` with nothing open.
  if n <= 0 then return 0, 0 end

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
    if safeIsSecret(link) then link = nil end
    local itemID = okL and itemIDFromLink(link) or nil
    if itemID then
      local guid = lootSourceGuid(i)
      if alreadyRecorded(guid, itemID) then
        -- The read is not repeated: the counters below count OBSERVATIONS, and a
        -- duplicate is not one. It is counted, though, so a window that keeps
        -- reopening is visible rather than silently ignored.
        if s then s.observed.deduped = s.observed.deduped + 1 end
      else
        local name, why = lootSourceName(i)
        if not name and SRC.ALLOW_WINDOW_SOURCE_FALLBACK then
          -- Off by default: see ALLOW_WINDOW_SOURCE_FALLBACK. On a client whose
          -- no-argument shape returns the looted item's own name, this line is
          -- what would record an item as its own source.
          name, why = lootSourceName()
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
        if SRC.Record(itemID, name, kindFromGuid(guid), zone) then
          recorded = recorded + 1
        end
      end
    end
  end
  return recorded, n
end

--- Read both loot-source shapes on the open window WITHOUT recording anything.
--- This is the instrument for the one question the code cannot answer: does
--- `GetLootSourceName()` with no argument name the source, or the item? It returns
--- the per-slot answers, the no-argument answer, and whether that answer matched an
--- item in the window — which is exactly the failure mode the switch guards.
function SRC.LootSourceReport()
  local report = { window = false, perSlot = "none", noArg = "none", rows = {}, matchesAnItem = false }
  local numFn = rawget(_G, "GetNumLootItems")
  local linkFn = rawget(_G, "GetLootSlotLink")
  local slotInfoFn = rawget(_G, "GetLootSlotInfo")
  if type(numFn) ~= "function" or type(linkFn) ~= "function" then return report end
  local okN, n = pcall(numFn)
  local nSafe = okN and safeNum(n) or nil
  if nSafe == nil or nSafe <= 0 then return report end
  n = nSafe
  report.window = true

  local itemNames = {}
  for i = 1, n do
    local okL, link = pcall(linkFn, i)
    if safeIsSecret(link) then link = nil end
    local itemName
    if type(slotInfoFn) == "function" then
      local okS, _, name = pcall(slotInfoFn, i)
      if safeIsSecret(name) then name = nil end
      if okS and type(name) == "string" and name ~= "" then itemName = name end
    end
    if itemName then itemNames[itemName] = true end
    local perSlot = lootSourceName(i)
    report.rows[#report.rows + 1] = {
      slot = i,
      itemID = okL and itemIDFromLink(link) or nil,
      itemName = itemName,
      perSlot = perSlot,
    }
    if perSlot then report.perSlot = "function" end
  end

  local nameFn = rawget(_G, "GetLootSourceName")
  if type(nameFn) ~= "function" then
    report.noArg = "no_api"
    return report
  end
  local okA, a, b = pcall(nameFn)
  if not okA then
    report.noArg = "error"
    return report
  end
  -- H8: both returns are read from the client; screen them before any
  -- compare or table index.
  if safeIsSecret(a) then a = nil end
  if safeIsSecret(b) then b = nil end
  local answer = (type(a) == "string" and a ~= "" and a) or (type(b) == "string" and b ~= "" and b) or nil
  if answer then
    report.noArg = "function"
    report.noArgValue = answer
    report.matchesAnItem = itemNames[answer] == true
  else
    report.noArg = "empty"
  end
  return report
end

-- ── Providers ──────────────────────────────────────────────────────────────
SRC.providers = {}

--- How many provider answers have been refused for having no basis. A counter,
--- not a store: it exists so a broken adapter is visible in `/mp status` and the
--- audit instead of quietly costing the chain its turn.
SRC.badBasisAnswers = 0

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
---
-- A provider that answers without a basis is COUNTED (SRC.badBasisAnswers) and the
-- chain keeps walking: a later provider may still have a cited answer, and
-- stopping at the first malformed one would let a broken registered adapter
-- silence a shipped row behind it. `provider_without_basis` is the answer only
-- when nothing further answered — and the answer itself is still never returned,
-- which is the rule that matters.
function SRC.For(itemID)
  -- Secret first: a secret value on this client is not a number, and calling it
  -- "no item" would hide the one reason the caller most needs to hear.
  if safeIsSecret(itemID) then return nil, "secret" end
  if type(itemID) ~= "number" or itemID <= 0 then return nil, "no_item" end

  local facts = SRC.Item(itemID)
  local sawBadBasis = false
  for _, p in ipairs(SRC.providers) do
    local ok, rec = pcall(p.fn, itemID, facts)
    if ok and type(rec) == "table" then
      if type(rec.basis) ~= "string" or rec.basis:match("^%s*$") then
        SRC.badBasisAnswers = SRC.badBasisAnswers + 1
        sawBadBasis = true
      else
        rec.provider = p.name
        return rec
      end
    end
  end
  if sawBadBasis then return nil, "provider_without_basis" end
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

-- ── Reverse slot query (Upgrade Planner Phase 4) ──────────────────────────
local COMBAT_EQUIP_LOCS = {
  INVTYPE_HEAD           = true,
  INVTYPE_NECK           = true,
  INVTYPE_SHOULDER       = true,
  INVTYPE_CLOAK          = true,
  INVTYPE_CHEST          = true,
  INVTYPE_ROBE           = true,
  INVTYPE_WRIST          = true,
  INVTYPE_HAND           = true,
  INVTYPE_WAIST          = true,
  INVTYPE_LEGS           = true,
  INVTYPE_FEET           = true,
  INVTYPE_FINGER         = true,
  INVTYPE_TRINKET        = true,
  INVTYPE_WEAPON         = true,
  INVTYPE_2HWEAPON       = true,
  INVTYPE_WEAPONMAINHAND = true,
  INVTYPE_SHIELD         = true,
  INVTYPE_HOLDABLE       = true,
  INVTYPE_WEAPONOFFHAND  = true,
  INVTYPE_RANGED         = true,
  INVTYPE_RANGEDRIGHT    = true,
  INVTYPE_THROWN         = true,
  INVTYPE_RELIC          = true,
}

local function isCombatEquipLoc(loc)
  if safeIsSecret(loc) or type(loc) ~= "string" or loc == "" then return false end
  local au = pkg.AuctionUpgrades
  if type(au) == "table" and type(au.IsCombatEquipLoc) == "function" then
    local ok, res = pcall(au.IsCombatEquipLoc, loc)
    if ok then return res == true end
  end
  return COMBAT_EQUIP_LOCS[loc] == true
end

local function nonEmptyStr(v)
  if safeIsSecret(v) or type(v) ~= "string" then return nil end
  if v:match("^%s*$") then return nil end
  return v
end

--- Reverse slot query returning truth-grounded drop candidates from:
---   1. Observed loot (`MightiePackDB.sources.seen`, named records only)
---   2. Validated drop rows (`pkg.SourceData.rows` via `SD.Validate`)
--- Never fabricates Classic tables and fails closed in combat.
function SRC.CandidateItemsForSlot(equipLoc, playerLevel)
  if inCombat() then return {} end

  local targetLoc = nil
  if equipLoc ~= nil then
    targetLoc = nonEmptyStr(equipLoc)
    if not targetLoc or not isCombatEquipLoc(targetLoc) then
      return {}
    end
  end

  local maxLevel = nil
  if playerLevel ~= nil then
    local lvl = safePosID(playerLevel)
    if lvl then maxLevel = math.floor(lvl) end
  end

  local byItem = {}
  local function addSource(id, entry)
    local list = byItem[id]
    if not list then
      list = {}
      byItem[id] = list
    end
    list[#list + 1] = entry
  end

  local s = store()
  if s and type(s.seen) == "table" then
    for rawID, byKey in pairs(s.seen) do
      local id = safePosID(rawID)
      if id and type(byKey) == "table" and not safeIsSecret(byKey) then
        id = math.floor(id)
        for _, rec in pairs(byKey) do
          if type(rec) == "table" and not safeIsSecret(rec) then
            local srcName = nonEmptyStr(rec.name)
            if srcName then
              local rawKind = nonEmptyStr(rec.kind)
              local kind = rawKind or "drop"
              local place = nonEmptyStr(rec.zone)
              local rawCount = safePosID(rec.n)
              local count = rawCount and math.floor(rawCount) or 1
              local basis = place
                and ("observed: looted %dx from %s (%s)"):format(count, srcName, place)
                or ("observed: looted %dx from %s"):format(count, srcName)
              addSource(id, {
                kind       = kind,
                sourceName = srcName,
                place      = place,
                chance     = nil,
                count      = count,
                last       = safeNum(rec.last) or 0,
                basis      = basis,
                origin     = "observed",
              })
            end
          end
        end
      end
    end
  end

  local SD = pkg.SourceData
  if type(SD) == "table" and type(SD.rows) == "table" and type(SD.Validate) == "function" then
    for rawID, rows in pairs(SD.rows) do
      local idKey = safePosID(rawID)
      if idKey and type(rows) == "table" and not safeIsSecret(rows) then
        for _, row in ipairs(rows) do
          if type(row) == "table" and not safeIsSecret(row)
            and not safeIsSecret(row.kind) and not safeIsSecret(row.basis)
            and not safeIsSecret(row.itemID) and not safeIsSecret(row.name)
            and not safeIsSecret(row.chance) then
            local okV, valid = pcall(SD.Validate, row)
            if okV and valid == true and row.kind == "drop" then
              local rowID = safePosID(row.itemID)
              if rowID then
                rowID = math.floor(rowID)
                local srcName = nonEmptyStr(row.name)
                local place = nonEmptyStr(row.place) or nonEmptyStr(row.zone)
                local chance = safeNum(row.chance)
                addSource(rowID, {
                  kind       = "drop",
                  sourceName = srcName,
                  place      = place,
                  chance     = chance,
                  count      = nil,
                  last       = 0,
                  basis      = row.basis,
                  origin     = "cited",
                })
              end
            end
          end
        end
      end
    end
  end

  local itemIDs = {}
  for id in pairs(byItem) do
    itemIDs[#itemIDs + 1] = id
  end
  table.sort(itemIDs)

  local out = {}
  for _, id in ipairs(itemIDs) do
    local facts = SRC.Item(id)
    local link = facts and nonEmptyStr(facts.link) or nil
    local loc = facts and nonEmptyStr(facts.equipLoc) or nil
    local minLvl = facts and safeNum(facts.reqLevel) or nil
    local slotOk = loc ~= nil and isCombatEquipLoc(loc) and (targetLoc == nil or loc == targetLoc)
    local levelOk = not (maxLevel ~= nil and minLvl ~= nil and minLvl > 0 and minLvl > maxLevel)
    if link and slotOk and levelOk then
      local sourceList = byItem[id]
      table.sort(sourceList, function(a, b)
        if a.origin ~= b.origin then
          return a.origin == "observed"
        end
        local ca = a.count or 0
        local cb = b.count or 0
        if ca ~= cb then return ca > cb end
        local la = a.last or 0
        local lb = b.last or 0
        if la ~= lb then return la > lb end
        local cha = a.chance or -1
        local chb = b.chance or -1
        if cha ~= chb then return cha > chb end
        if (a.sourceName or "") ~= (b.sourceName or "") then
          return (a.sourceName or "") < (b.sourceName or "")
        end
        return (a.basis or "") < (b.basis or "")
      end)
      local best = sourceList[1]
      local linkName = link:match("%[(.-)%]")
      local itemName = (facts and nonEmptyStr(facts.name))
        or (type(linkName) == "string" and linkName ~= "" and linkName)
        or ("Item #" .. tostring(id))
      out[#out + 1] = {
        itemID     = id,
        link       = link,
        name       = itemName,
        icon       = facts and facts.icon or nil,
        equipLoc   = loc,
        minLevel   = minLvl,
        sourceName = best.sourceName,
        place      = best.place,
        chance     = best.chance,
        count      = best.count,
        basis      = best.basis,
        origin     = best.origin,
        sources    = sourceList,
      }
    end
  end

  return out
end

SRC.ForSlot = SRC.CandidateItemsForSlot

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
---
--- NAMED vs UNNAMED. An observation the client would not name ("unnamed|unknown")
--- still proves the item was looted — but it cannot tell the player where to go,
--- and counting it as coverage made the headline flatter than the truth. The
--- headline percentage is now named-only; both halves are reported so the
--- difference stays visible. `SRC.For` is unchanged: an unnamed observation is
--- still a real answer to "have I seen this".
function SRC.Audit(itemIDs)
  local report = {
    asked = 0, sourced = 0, sourced_named = 0, sourced_unnamed = 0, refused = 0,
    byCode = {}, byKind = {}, byProvider = {}, providers = #SRC.providers,
  }
  if type(itemIDs) ~= "table" then return report end
  for _, itemID in ipairs(itemIDs) do
    local cleanID = safePosID(itemID)
    if cleanID ~= nil then
      report.asked = report.asked + 1
      local rec, code = SRC.For(cleanID)
      if rec then
        report.sourced = report.sourced + 1
        local named = type(rec.name) == "string" and rec.name ~= ""
        if named then
          report.sourced_named = report.sourced_named + 1
        else
          report.sourced_unnamed = report.sourced_unnamed + 1
        end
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
    local cleanID = safePosID(itemID)
    if cleanID ~= nil and not seen[cleanID] then
      seen[cleanID] = true
      ids[#ids + 1] = cleanID
    end
  end

  if inCombat() then return ids end

  local worn = rawget(_G, "GetInventoryItemID")
  if type(worn) == "function" then
    for slot = 1, 19 do
      local ok, id = pcall(worn, "player", slot)
      local wornID = ok and safePosID(id) or nil
      if wornID ~= nil then add(wornID) end
    end
  end

  local numBag = rawget(_G, "NUM_BAG_SLOTS")   -- a client constant, read rather than referenced
  local containerFn = rawget(_G, "C_Container")
  local getItemID, numSlotsFn
  if type(containerFn) == "table" and type(containerFn.GetContainerItemID) == "function" then
    getItemID = containerFn.GetContainerItemID
  elseif type(rawget(_G, "GetContainerItemID")) == "function" then
    getItemID = rawget(_G, "GetContainerItemID")
  end
  -- The bag's own size, not a guessed 20: a 16-slot bag read to 20 wastes four
  -- calls per bag, and a 24-slot one (or a bank bag) would be read short.
  if type(containerFn) == "table" and type(containerFn.GetContainerNumSlots) == "function" then
    numSlotsFn = containerFn.GetContainerNumSlots
  elseif type(rawget(_G, "GetContainerNumSlots")) == "function" then
    numSlotsFn = rawget(_G, "GetContainerNumSlots")
  end
  if type(getItemID) == "function" and type(numBag) == "number" then
    for bag = 0, numBag do
      local slots = 20   -- only when the client will not state a size
      if numSlotsFn then
        local okS, numSlots = pcall(numSlotsFn, bag)
        -- >= 0: an empty bag (0 slots) is an answer, not a missing one. `> 0`
        -- fell back to a hardcoded 20 and paid 20 pcalls to find nothing.
        local ns = okS and safeNum(numSlots) or nil
        if ns ~= nil and ns >= 0 then slots = ns end
      end
      for slot = 1, slots do
        local ok, id = pcall(getItemID, bag, slot)
        local bagID = ok and safePosID(id) or nil
        if bagID ~= nil then add(bagID) end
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
    .. "; loot source reads: %d named / %d unnamed / %d no-api; window fallback %s")
    :format(items, obs, shipped, total, o.named or 0, o.unnamed or 0, o.no_api or 0,
      SRC.ALLOW_WINDOW_SOURCE_FALLBACK and "on" or "off")
end

-- ── The console surface ────────────────────────────────────────────────────
-- `/mp source …`, dispatched from Core.lua. Console only for now: the source
-- line reaches a tooltip and the plan page in the next build, once the data is
-- worth showing there. The command exists first so the answers can be checked
-- before anything draws them.
local function itemIDFromArg(arg)
  if type(arg) ~= "string" then return nil end
  -- The hyperlink shape first (`|Hitem:1234:...`), then a plain pasted item
  -- string (`item:1234:0:0:...`, which is what /script and chat copy produce),
  -- then bare digits. A `|Hcurrency:` or `|Hquest:` link matches neither and is
  -- refused: those ids are not item ids, and recording one as a source would be a
  -- wrong answer with a citation.
  -- A positive id only: "0", "item:0" and "|Hitem:0:0|h[x]|h" parse to 0 and
  -- a 0 is not an item id. Returning it truthy recorded a "source" of id 0.
  local function positive(n)
    n = tonumber(n)
    if n ~= nil and n > 0 then return n end
    return nil
  end
  local fromLink = arg:match("%|Hitem:(%d+)")
  if fromLink then return positive(fromLink) end
  local pasted = arg:match("^%s*item:(%d+)")
  if pasted then return positive(pasted) end
  local bare = arg:match("^%s*(%d+)%s*$")
  if bare then return positive(bare) end
  return nil
end

local function sortedPairsText(map)
  local parts = {}
  for k, n in pairs(map or {}) do parts[#parts + 1] = tostring(k) .. " " .. tostring(n) end
  table.sort(parts)
  return table.concat(parts, ", ")
end

function SRC.HandleSlash(rest)
  rest = rest or ""
  -- THE FIRST TOKEN IS THE SUBCOMMAND; THE PAYLOAD IS NEVER SPLIT OR LOWERED.
  -- A shift-clicked link is `|Hitem:2589:0:0:0:0:0:0:0|h[Linen Cloth]|h|r` — it
  -- contains a space, so the old `^%s*(%S*)%s*(.-)$` cut it in half and the id
  -- ended up in the half that was then lowercased, which `%|Hitem:` does not
  -- match. `/mp source` advertised item links and refused every real one; only
  -- bare ids and pasted `item:` strings worked. The whole remainder goes to the
  -- parser now, untouched.
  local word = (rest:match("^%s*(%S*)") or ""):lower()

  if word == "" or word == "help" then
    pkg.Print("/mp source <item link or id> — where this client says the item comes from")
    pkg.Print("/mp source audit — how much of what you carry the pack can explain")
    pkg.Print("/mp source probe — read both loot-source call shapes on an open window, record nothing")
    pkg.Print("/mp source loot — read the open loot window now")
    return
  end

  if word == "probe" then
    -- The instrument for the one thing the code cannot settle: does the
    -- no-argument GetLootSourceName() name the source, or the item? Read-only.
    local rep = SRC.LootSourceReport()
    if not rep.window then
      pkg.Print("source probe: no loot window open — open a corpse or a node first")
      return
    end
    pkg.Print(("source probe: %d slot(s); per-slot answer: %s; no-argument answer: %s")
      :format(#rep.rows, rep.perSlot, rep.noArg))
    for _, row in ipairs(rep.rows) do
      pkg.Print(("  slot %d: %s (item %s) — per-slot source: %s")
        :format(row.slot, row.itemName or "?", tostring(row.itemID or "?"),
          row.perSlot or "none"))
    end
    if rep.noArgValue then
      pkg.Print(("  the no-argument call said: %q"):format(rep.noArgValue))
    end
    if rep.matchesAnItem then
      pkg.Print("  THAT IS AN ITEM'S NAME — the window-wide fallback would record the item "
        .. "as its own source. Leave ALLOW_WINDOW_SOURCE_FALLBACK off.")
    elseif rep.noArgValue then
      pkg.Print("  it names something that is not an item in this window — the fallback could "
        .. "be turned on, but only after a second corpse agrees.")
    end
    pkg.Print("  (read-only: nothing was recorded)")
    return
  end

  if word == "loot" then
    -- pcall'd here as well as in the event handler: this branch is reachable at
    -- any time, including combat, and a client read that throws must not throw
    -- out of a slash command into chat.
    local ok, recorded, slots = pcall(SRC.ObserveLoot)
    if not ok then
      pkg.Print("source: the loot read failed on this client (" .. tostring(recorded) .. ")")
      return
    end
    if (slots or 0) == 0 then
      pkg.Print("source: no loot window open — open a corpse or a node first")
    else
      pkg.Print(("source: read %d new item(s) from %d slot(s)"):format(recorded, slots))
    end
    return
  end

  if word == "audit" then
    local ids = SRC.CollectItemIDs()
    if #ids == 0 then
      pkg.Print("source audit: nothing to read (no bag API on this client, or in combat)")
      return
    end
    local r = SRC.Audit(ids)
    local pct = math.floor(r.sourced_named * 100 / math.max(r.asked, 1) + 0.5)
    pkg.Print(("source audit: %d item(s) asked, %d with a named source (%d%%), %d unnamed, %d refused")
      :format(r.asked, r.sourced_named, pct, r.sourced_unnamed, r.refused))
    if next(r.byKind) then pkg.Print("  by kind: " .. sortedPairsText(r.byKind)) end
    if next(r.byCode) then pkg.Print("  refused: " .. sortedPairsText(r.byCode)) end
    local names = {}
    for _, p in ipairs(SRC.providers) do names[#names + 1] = p.name end
    pkg.Print("  providers: " .. table.concat(names, ", "))
    local _, _, o = SRC.Stats()
    pkg.Print(("  loot reads: %d named, %d unnamed, %d no-api, %d duplicate(s) skipped, over %d event(s)")
      :format(o.named or 0, o.unnamed or 0, o.no_api or 0, o.deduped or 0, o.events or 0))
    if (SRC.badBasisAnswers or 0) > 0 then
      pkg.Print(("  %d provider answer(s) refused for having no basis"):format(SRC.badBasisAnswers))
    end
    return
  end

  local itemID = itemIDFromArg(rest)
  if not itemID then
    pkg.Print("source: give an item link or an item id (or `audit`, `loot`)")
    return
  end

  local facts = SRC.Item(itemID)
  -- Three different nothings, and they mean different things: a name the client
  -- has (fine), a cached item whose name has not loaded yet (ask for it, say so),
  -- and an id this client does not know at all. One label for all three told the
  -- player "unknown item" about an item the client could identify.
  local label
  if facts and facts.name then
    label = facts.name
  elseif facts and (facts.itemType or facts.equipLoc or facts.classID) then
    label = "not cached yet"
    SRC.RequestItemData(itemID)
  else
    label = "unknown item on this client"
  end
  pkg.Print(("source: %s (item %d)"):format(label, itemID))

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
      if event == "LOOT_OPENED" then
        pcall(SRC.ObserveLoot)
      elseif event == "LOOT_CLOSED" then
        -- The no-GUID half of the dedupe is per window; the GUID half is per
        -- session and deliberately survives the close.
        SRC.EndLootWindow()
      end
    end)
  end
  if type(events.RegisterEvent) == "function" then
    pcall(events.RegisterEvent, events, "LOOT_OPENED")
    pcall(events.RegisterEvent, events, "LOOT_CLOSED")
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
