-- MightiePack / Modules / TownList / TownList_Engine.lua
--
-- TownList storage model + rules + trigger state machine. Pure Lua 5.1, zero
-- WoW globals: every client fact (item counts, the clock, the zone, resting,
-- combat, taxi, reload, the Auto-open setting) is passed in by the caller —
-- the Card 2 adapter owns the client reads and passes fakes in the specs.
--
--   local E = pkg.TownList.Engine
--   local Trigger = pkg.TownList.Trigger
--
-- ── Storage ─────────────────────────────────────────────────────────────────
--
-- One SavedVariable, `MightiePack_TownListDB` (declared by Card 2 in the TOC):
--
--   {
--     schemaVersion = 1,
--     nextId        = <n>,              -- monotonic; entry ids are "tl_" .. n
--     account = {
--       settings  = { autoPopup = true },   -- 'Auto-open in rested zones'
--       nameCache = { [nameKey] = itemID }, -- learned typed-name resolutions
--       entries   = { <entry>, ... },       -- account-scope oneoff / note rows
--     },
--     chars = {
--       [charKey] = { entries = { <entry>, ... } },
--       -- char-scope oneoff / note rows AND every restock row (restock is
--       -- per-character ALWAYS — never account scope)
--     },
--   }
--
-- An entry:
--   id        "tl_<n>"   stable, unique across the whole db
--   kind      "oneoff" | "restock" | "note"
--   scope     "account" | "char"   (which partition it lives in; restock = char)
--   itemID    <number> or nil      nil while a typed name is unresolved
--   name      <string> or nil      display name (link text or the typed name)
--   nameKey   <string> or nil      Engine.NameKey(name) — case/space-folded
--   link      <string> or nil      raw item link, when the add came from one
--   target    <number>             oneoff / restock absolute owned target
--   done      boolean              oneoff LATCH (see below); notes: manual check
--   doneAt    <number> or nil      when the latch / manual check closed it
--   addedAt   <number>
--   text      <string>             notes only — the free text
--
-- ── Rules (settled 2026-12-27 — do not reopen) ──────────────────────────────
--
-- * oneoff LATCHES done=true when owned >= target and STAYS done even if the
--   bags drop below the target afterwards. Refresh/Add only ever set done,
--   never clear it — the one exception is the player explicitly re-adding the
--   item with a target above what they currently own (a deliberate "I need 20
--   now", not bags moving), which re-arms the entry.
-- * restock is STATELESS: it has no stored done flag and the shortfall is
--   computed from the current counts every time; restock is per-character
--   ALWAYS.
-- * note is free text with a manual `done` check.
-- * oneoff / note default to account scope; restock is always char scope.
-- * Dedupe on add: an add matching item + scope + kind updates the target of
--   the existing entry instead of creating a second row.
-- * ClearDone removes only done oneoff / note rows (account partition + the
--   current character's partition); restock rows are never removed.
-- * Counting: bags only; charges excluded (a 5-charge oil is ONE item) —
--   see Engine.StackOwned. target is the absolute owned total, not an
--   increment.
-- * Adding an already-satisfied oneoff adds it done and returns a `notice`
--   string for the caller to print.
-- * Typed names resolve lazily: learned nameCache → the adapter's GetItemInfo
--   / bag-scan name match → Engine.Promote / Engine.ResolveNames, which
--   promotes the entry to an itemID and learns the name. The engine itself
--   never asks the client anything.
--
-- ── Trigger state machine (T.Trigger) ───────────────────────────────────────
--
-- Pops the window when the player becomes rested (false→true) or logs in while
-- rested, ONLY when there is at least one actionable row. Suppressed by: reload,
-- taxi, combat, autoPopup off, and a dismiss latch keyed to the major zone.
-- Losing rested does NOT auto-hide. Combat auto-hides WITHOUT setting the
-- latch, and the popup comes back when combat ends if it is still eligible.
-- The dismiss latch clears on zone change or after a long un-rested cooldown.

local _, pkg = ...
pkg = pkg or {}
local T = pkg.TownList or {}
pkg.TownList = T

local Engine = {}
T.Engine = Engine

local Trigger = {}
T.Trigger = Trigger

Engine.SCHEMA_VERSION = 1
Engine.KINDS = { oneoff = true, restock = true, note = true }

-- The engine's clock fallback. `time()` is the client's clock (the WoW client
-- has no `os` table at all); os.time() is kept only as the headless-spec
-- fallback behind the time() check, the same guarded pattern as Adapter.Now.
-- A bare `or os.time()` here threw on the client the moment a caller passed no
-- `now` — the fault that killed the Whispers session stamp, found pack-wide
-- by tests/whispers_session_stamp_spec.lua.
local function clockNow()
  if type(pkg.ClockNow) == "function" then return pkg.ClockNow() end
  if type(_G.time) == "function" then
    local ok, value = pcall(_G.time)
    if ok and type(value) == "number" then return value end
  end
  local osTbl = rawget(_G, "os")
  if type(osTbl) == "table" and type(osTbl.time) == "function" then
    local ok, value = pcall(osTbl.time)
    if ok and type(value) == "number" then return value end
  end
  return 0
end

-- ── Small helpers ───────────────────────────────────────────────────────────

local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- The folded key the name cache and dedupe compare on.
function Engine.NameKey(name)
  if type(name) ~= "string" then
    return nil
  end
  local key = trim(name:gsub("%s+", " "))
  if key == "" then
    return nil
  end
  return key:lower()
end

-- "Name-Realm" — the chars[] partition key. The adapter passes UnitName /
-- GetRealmName; blank parts become "?" so a key is always a non-empty string.
function Engine.CharKey(name, realm)
  local n = type(name) == "string" and trim(name) or ""
  local r = type(realm) == "string" and trim(realm) or ""
  if n == "" then
    n = "?"
  end
  if r == "" then
    r = "?"
  end
  return n .. "-" .. r
end

local function seqOf(id)
  return tonumber(tostring(id):match("(%d+)$")) or 0
end

-- ── Storage ─────────────────────────────────────────────────────────────────

function Engine.NewDB()
  return {
    schemaVersion = Engine.SCHEMA_VERSION,
    nextId = 0,
    account = {
      settings = { autoPopup = true },
      nameCache = {},
      entries = {},
    },
    chars = {},
  }
end

-- Fills in anything missing (and repairs the shape of a damaged value) in
-- place, then returns the same table. Card 2 calls this on the SavedVariable
-- right after it loads. v1 is the first schema, so a missing/older
-- schemaVersion is simply filled up to v1 — there is no older layout to move.
function Engine.Ensure(db)
  if type(db) ~= "table" then
    return Engine.NewDB()
  end
  db.schemaVersion = Engine.SCHEMA_VERSION
  local rawNext = tonumber(db.nextId)
  if not rawNext or rawNext ~= rawNext or rawNext == math.huge or rawNext == -math.huge or rawNext < 0 then
    rawNext = 0
  end
  db.nextId = rawNext
  if type(db.account) ~= "table" then
    db.account = {}
  end
  local account = db.account
  if type(account.settings) ~= "table" then
    account.settings = {}
  end
  if account.settings.autoPopup == nil then
    account.settings.autoPopup = true
  end
  -- the window's saved position/size (settings.window): a hand-edited
  -- non-table value is dropped (the window then opens at its defaults)
  if account.settings.window ~= nil and type(account.settings.window) ~= "table" then
    account.settings.window = nil
  end
  if type(account.nameCache) ~= "table" then
    account.nameCache = {}
  end
  if type(account.entries) ~= "table" then
    account.entries = {}
  end
  if type(db.chars) ~= "table" then
    db.chars = {}
  end
  -- a damaged or hand-edited db must never hand out an id that is in use,
  -- and non-table entries are compacted out of every entries array
  local maxSeq = 0
  local function compactAndKeepHighest(rows)
    local write = 1
    for i = 1, #rows do
      local entry = rows[i]
      if type(entry) == "table" then
        if write ~= i then
          rows[write] = entry
        end
        write = write + 1
        if type(entry.id) == "string" then
          local seq = tonumber(entry.id:match("(%d+)$"))
          if seq and seq ~= math.huge and seq > maxSeq then
            maxSeq = seq
          end
        end
      end
    end
    for i = write, #rows do
      rows[i] = nil
    end
  end
  compactAndKeepHighest(account.entries)
  for _, store in pairs(db.chars) do
    if type(store) == "table" and type(store.entries) == "table" then
      compactAndKeepHighest(store.entries)
    end
  end
  if maxSeq > db.nextId then
    db.nextId = maxSeq
  end
  return db
end

function Engine.CharStore(db, charKey)
  db = Engine.Ensure(db)
  local key = charKey or "?"
  local store = db.chars[key]
  if type(store) ~= "table" then
    store = {}
    db.chars[key] = store
  end
  if type(store.entries) ~= "table" then
    store.entries = {}
  end
  return store
end

local function nextId(db)
  db.nextId = (tonumber(db.nextId) or 0) + 1
  return "tl_" .. db.nextId
end

-- ── Settings ────────────────────────────────────────────────────────────────

function Engine.AutoPopup(db)
  return Engine.Ensure(db).account.settings.autoPopup ~= false
end

function Engine.SetAutoPopup(db, on)
  Engine.Ensure(db).account.settings.autoPopup = on and true or false
  return Engine.AutoPopup(db)
end

-- ── Learned name cache ──────────────────────────────────────────────────────

function Engine.Learn(db, name, itemID)
  local key = Engine.NameKey(name)
  if not key or type(itemID) ~= "number" then
    return false
  end
  db = Engine.Ensure(db)
  db.account.nameCache[key] = itemID
  return true
end

function Engine.LookupName(db, name)
  local key = Engine.NameKey(name)
  if not key then
    return nil
  end
  return Engine.Ensure(db).account.nameCache[key]
end

-- ── Counting (bags only; charges excluded) ──────────────────────────────────

-- One bag stack's contribution to the owned total. A charge-bearing stack
-- (oil, poison, ...) contributes ONE item whatever its charge count — the
-- adapter sets `charges` only for charge-bearing items, and charges are never
-- added up into a quantity. Every other stack contributes its `count`.
function Engine.StackOwned(stack)
  if type(stack) ~= "table" then
    return 0
  end
  if stack.charges ~= nil then
    return 1
  end
  local count = tonumber(stack.count)
  if not count or count < 0 then
    count = 1
  end
  return count
end

-- stacks: { { itemID = <n>, count = <n>, charges = <n> or nil }, ... } (bag
-- slots only — the adapter's job). Returns counts[itemID] = owned total.
function Engine.BuildCounts(stacks)
  local counts = {}
  if type(stacks) ~= "table" then
    return counts
  end
  for _, stack in ipairs(stacks) do
    if type(stack) == "table" and stack.itemID then
      counts[stack.itemID] = (counts[stack.itemID] or 0) + Engine.StackOwned(stack)
    end
  end
  return counts
end

function Engine.Owned(entry, counts)
  if type(entry) ~= "table" or not entry.itemID or type(counts) ~= "table" then
    return 0
  end
  return tonumber(counts[entry.itemID]) or 0
end

-- ── Entry lookup ────────────────────────────────────────────────────────────

-- Finds an entry by id across the account partition and every character
-- partition. Returns entry, partitionKey ("account" or the charKey).
function Engine.Find(db, entryID)
  db = Engine.Ensure(db)
  for _, entry in ipairs(db.account.entries) do
    if entry.id == entryID then
      return entry, "account"
    end
  end
  for key, store in pairs(db.chars) do
    if type(store) == "table" and type(store.entries) == "table" then
      for _, entry in ipairs(store.entries) do
        if entry.id == entryID then
          return entry, key
        end
      end
    end
  end
  return nil
end

-- The partition a new row of this kind/scope belongs in.
local function partitionFor(db, charKey, kind, scope)
  if kind == "restock" or scope == "char" then
    return Engine.CharStore(db, charKey).entries, "char"
  end
  return db.account.entries, "account"
end

-- Same item? Two resolved ids compare by id; otherwise by folded name (this is
-- what lets a typed name dedupe onto a link-added row and vice versa).
local function sameItem(a, b)
  if a.itemID and b.itemID then
    return a.itemID == b.itemID
  end
  if a.nameKey and b.nameKey then
    return a.nameKey == b.nameKey
  end
  return false
end

local function satisfiedNotice(entry, owned)
  local label = entry.name or entry.text or ("item " .. tostring(entry.itemID or "?"))
  return ("%s: already have %d/%d — marked done"):format(label, owned, tonumber(entry.target) or 1)
end

-- ── Add / Remove / Clear Done ───────────────────────────────────────────────

-- Adds one parsed line (from Parse.Parse) to the character's view.
--
--   db      the SavedVariable (Engine.Ensure'd here)
--   charKey the current character (Engine.CharKey)
--   parsed  Parse.Parse's result
--   counts  Engine.BuildCounts output (for the already-satisfied latch)
--   now     clock (defaults to pkg.ClockNow() / time() / os.time(), or 0)
--
-- Returns a result table (or nil, err):
--   { action = "added" | "updated" | "unchanged",
--     entry  = <the stored row>,
--     notice = <string> or nil,        -- satisfied oneoff: caller prints this
--     latched = true or nil,           -- this add set the oneoff latch
--     rearmed = true or nil }          -- this add opened a latched oneoff again
function Engine.Add(db, charKey, parsed, counts, now)
  db = Engine.Ensure(db)
  if type(parsed) ~= "table" or not Engine.KINDS[parsed.kind] then
    return nil, "invalid parsed entry"
  end
  now = tonumber(now) or clockNow()
  counts = type(counts) == "table" and counts or {}
  local kind = parsed.kind

  if kind == "note" then
    local text = type(parsed.text) == "string" and trim(parsed.text) or ""
    if text == "" then
      return nil, "empty note"
    end
    local entries, noteScope = partitionFor(db, charKey, "note", parsed.scope)
    for _, entry in ipairs(entries) do
      if entry.kind == "note" and entry.text == text then
        return { action = "unchanged", entry = entry }
      end
    end
    local entry = {
      id = nextId(db),
      kind = "note",
      scope = noteScope,
      text = text,
      done = false,
      addedAt = now,
    }
    entries[#entries + 1] = entry
    return { action = "added", entry = entry }
  end

  -- oneoff / restock -------------------------------------------------------
  local scope = parsed.scope == "char" and "char" or "account"
  if kind == "restock" then
    scope = "char" -- restock is per-character ALWAYS
  end
  local target = tonumber(parsed.target) or 1
  if target < 1 then
    return nil, "target must be at least 1"
  end

  local name = type(parsed.name) == "string" and trim(parsed.name) or nil
  if name == "" then
    name = nil
  end
  local itemID = tonumber(parsed.itemID)
  if not itemID and name then
    itemID = Engine.LookupName(db, name)
  end
  local nameKey = Engine.NameKey(name)
  local incoming = { itemID = itemID, nameKey = nameKey }

  local entries = partitionFor(db, charKey, kind, scope)
  local existing
  for _, entry in ipairs(entries) do
    if entry.kind == kind and sameItem(entry, incoming) then
      existing = entry
      break
    end
  end

  local result
  if existing then
    result = { action = "updated", entry = existing }
    local changed = false
    local oldTarget = tonumber(existing.target)
    local targetRaised = false
    if existing.itemID == nil and itemID then
      existing.itemID = itemID
      changed = true
    end
    if existing.name == nil and name then
      existing.name = name
      existing.nameKey = nameKey
      changed = true
    end
    if existing.link == nil and parsed.link then
      existing.link = parsed.link
      changed = true
    end
    if existing.target ~= target then
      targetRaised = oldTarget == nil or target > oldTarget
      existing.target = target
      changed = true
    end
    if kind == "oneoff" then
      local owned = Engine.Owned(existing, counts)
      if existing.done then
        -- an explicit add that RAISES the target above what is currently
        -- owned re-arms a latched entry (a deliberate "I need 20 now").
        -- Re-adding the same target — or lowering it — never clears the latch:
        -- bags moving (or the same line typed twice) do not undo a done row.
        if targetRaised and target > owned then
          existing.done = false
          existing.doneAt = nil
          changed = true
          result.rearmed = true
        end
      elseif owned >= (tonumber(existing.target) or 1) then
        existing.done = true
        existing.doneAt = now
        changed = true
        result.latched = true
      end
      if existing.done and owned >= (tonumber(existing.target) or 1) and not result.rearmed then
        result.notice = satisfiedNotice(existing, owned)
      end
    end
    if not changed then
      result.action = "unchanged"
    end
  else
    local entry = {
      id = nextId(db),
      kind = kind,
      scope = scope,
      itemID = itemID,
      name = name,
      nameKey = nameKey,
      link = parsed.link,
      target = target,
      addedAt = now,
    }
    -- restock is stateless: it never carries a stored done flag
    if kind == "oneoff" then
      entry.done = false
    end
    result = { action = "added", entry = entry }
    if kind == "oneoff" then
      local owned = Engine.Owned(entry, counts)
      if owned >= target then
        entry.done = true
        entry.doneAt = now
        result.latched = true
        result.notice = satisfiedNotice(entry, owned)
      end
    end
    entries[#entries + 1] = entry
  end

  if itemID then
    Engine.Learn(db, name or result.entry.name, itemID)
  end
  return result
end

-- Removes one row by id, wherever it lives. Returns the removed entry (or nil).
function Engine.Remove(db, entryID)
  db = Engine.Ensure(db)
  local list = db.account.entries
  for i = 1, #list do
    if list[i].id == entryID then
      return table.remove(list, i)
    end
  end
  for _, store in pairs(db.chars) do
    if type(store) == "table" and type(store.entries) == "table" then
      local rows = store.entries
      for i = 1, #rows do
        if rows[i].id == entryID then
          return table.remove(rows, i)
        end
      end
    end
  end
  return nil
end

-- Clear Done: removes ONLY done oneoff / note rows, from the account partition
-- and the current character's partition. Restock rows are stateless and are
-- never removed here; other characters' partitions are left alone. Returns the
-- number of rows removed.
function Engine.ClearDone(db, charKey)
  db = Engine.Ensure(db)
  local removed = 0
  local function sweep(rows)
    local i = 1
    while i <= #rows do
      local entry = rows[i]
      if (entry.kind == "oneoff" or entry.kind == "note") and entry.done then
        table.remove(rows, i)
        removed = removed + 1
      else
        i = i + 1
      end
    end
  end
  sweep(db.account.entries)
  local store = db.chars[charKey or "?"]
  if type(store) == "table" and type(store.entries) == "table" then
    sweep(store.entries)
  end
  return removed
end

-- Manual check for a note row (the window's checkbox). Only notes toggle by
-- hand: oneoff `done` is the latch and belongs to the rules, restock is
-- stateless. Returns true when the row changed.
function Engine.SetNoteDone(db, entryID, done, now)
  db = Engine.Ensure(db)
  local entry = Engine.Find(db, entryID)
  if not entry or entry.kind ~= "note" then
    return false
  end
  done = done and true or false
  if (entry.done and true or false) == done then
    return false
  end
  entry.done = done
  entry.doneAt = done and (tonumber(now) or clockNow()) or nil
  return true
end

-- Edits a row's target (the window's restock target edit). Notes have no
-- target. A oneoff follows the same latch rule as an add: an explicit raise
-- (a target that CHANGED to a value above what is owned) re-arms a latched
-- row, and a target already covered latches it. Setting the SAME target
-- never clears the latch. Returns the entry (or nil, err).
function Engine.SetTarget(db, entryID, target, counts, now)
  db = Engine.Ensure(db)
  local entry = Engine.Find(db, entryID)
  if not entry then
    return nil, "no such entry"
  end
  if entry.kind == "note" then
    return nil, "notes have no target"
  end
  target = tonumber(target)
  if not target or target < 1 then
    return nil, "target must be at least 1"
  end
  now = tonumber(now) or clockNow()
  local oldTarget = tonumber(entry.target)
  entry.target = target
  if entry.kind == "oneoff" then
    local owned = Engine.Owned(entry, counts)
    if entry.done then
      -- Only a target RAISED above both oldTarget and what is owned re-arms a
      -- latched row. Re-setting the same target — or lowering it — never
      -- clears the latch.
      if (oldTarget == nil or target > oldTarget) and target > owned then
        entry.done = false
        entry.doneAt = nil
      end
    elseif owned >= target then
      entry.done = true
      entry.doneAt = now
    end
  end
  return entry
end

-- ── Evaluation / sorting ────────────────────────────────────────────────────

-- One entry against the current counts. Pure — never mutates the entry.
--   owned       bags-only owned total (0 while a typed name is unresolved)
--   target      absolute target
--   remaining   max(0, target - owned), nil for notes
--   shortfall   restock only: same as remaining
--   done        oneoff: the stored latch; note: the manual check;
--               restock: derived (remaining == 0), never stored
--   actionable  this row wants the player's attention
function Engine.Evaluate(entry, counts)
  local ev = { entry = entry, id = entry.id, kind = entry.kind }
  if entry.kind == "note" then
    ev.done = entry.done and true or false
    ev.actionable = not ev.done
    ev.owned = 0
    return ev
  end
  local owned = Engine.Owned(entry, counts)
  local target = tonumber(entry.target) or 1
  local remaining = target - owned
  if remaining < 0 then
    remaining = 0
  end
  ev.owned = owned
  ev.target = target
  ev.remaining = remaining
  if entry.kind == "restock" then
    ev.shortfall = remaining
    ev.done = remaining == 0 -- derived only — restock is stateless
    ev.actionable = remaining > 0
  else
    ev.done = entry.done and true or false
    ev.actionable = (not ev.done) and remaining > 0
  end
  return ev
end

-- The latch pass: every oneoff row (account + this character) whose target is
-- now owned becomes done=true — and stays done afterwards even if the bags
-- drop, because nothing here ever clears done. Returns the rows newly latched.
function Engine.Refresh(db, charKey, counts, now)
  db = Engine.Ensure(db)
  now = tonumber(now) or clockNow()
  counts = type(counts) == "table" and counts or {}
  local newlyDone = {}
  local function pass(rows)
    for _, entry in ipairs(rows) do
      if entry.kind == "oneoff" and not entry.done then
        local owned = Engine.Owned(entry, counts)
        if owned >= (tonumber(entry.target) or 1) then
          entry.done = true
          entry.doneAt = now
          newlyDone[#newlyDone + 1] = entry
        end
      end
    end
  end
  pass(db.account.entries)
  local store = db.chars[charKey or "?"]
  if type(store) == "table" and type(store.entries) == "table" then
    pass(store.entries)
  end
  return newlyDone
end

-- Display rank for the window's settled row order:
--   1 restock shortfalls → 2 oneoffs → 3 notes → 4 done / satisfied (dimmed)
local function rankOf(ev)
  if ev.kind == "restock" then
    return ev.actionable and 1 or 4
  elseif ev.kind == "oneoff" then
    return ev.actionable and 2 or 4
  end
  return ev.actionable and 3 or 4
end

-- Every row the current character sees (account partition + its own), each
-- evaluated, in the settled display order. Ties keep add order (ascending id).
function Engine.Rows(db, charKey, counts)
  db = Engine.Ensure(db)
  local rows = {}
  local function collect(rowsIn, partition)
    for _, entry in ipairs(rowsIn) do
      local ev = Engine.Evaluate(entry, counts)
      ev.partition = partition
      rows[#rows + 1] = ev
    end
  end
  collect(db.account.entries, "account")
  local store = db.chars[charKey or "?"]
  if type(store) == "table" and type(store.entries) == "table" then
    collect(store.entries, "char")
  end
  table.sort(rows, function(a, b)
    local ra, rb = rankOf(a), rankOf(b)
    if ra ~= rb then
      return ra < rb
    end
    return seqOf(a.id) < seqOf(b.id)
  end)
  return rows
end

-- How many rows are actionable right now — what the trigger machine's
-- "> = 1 actionable entry" gate reads.
function Engine.ActionableCount(db, charKey, counts)
  local count = 0
  for _, ev in ipairs(Engine.Rows(db, charKey, counts)) do
    if ev.actionable then
      count = count + 1
    end
  end
  return count
end

-- ── Name promotion (the adapter's lazy resolution lands here) ───────────────

-- Promotes one unresolved entry to an itemID once the adapter knows it (from
-- GetItemInfo or a bag-scan name match) and teaches the name cache. `name`
-- and `link` are optional extra facts from the client. Returns true when the
-- entry changed.
function Engine.Promote(db, entry, itemID, name, link)
  db = Engine.Ensure(db)
  if type(entry) ~= "table" or type(itemID) ~= "number" then
    return false
  end
  local changed = false
  if entry.itemID == nil then
    entry.itemID = itemID
    changed = true
  end
  if name and type(name) == "string" then
    if entry.name == nil and trim(name) ~= "" then
      entry.name = trim(name)
      entry.nameKey = Engine.NameKey(entry.name)
      changed = true
    end
    Engine.Learn(db, name, itemID)
  end
  if link and type(link) == "string" and entry.link == nil then
    entry.link = link
    changed = true
  end
  if entry.name then
    Engine.Learn(db, entry.name, itemID)
  end
  return changed
end

-- Bulk resolution pass: `nameMatches` is the adapter's map of folded bag-scan /
-- GetItemInfo names to item ids ({ [nameKey] = itemID }). Every unresolved item
-- row (account + this character) is promoted from the learned cache first, then
-- from `nameMatches`. Returns the number of entries promoted.
function Engine.ResolveNames(db, charKey, nameMatches)
  db = Engine.Ensure(db)
  local matches = type(nameMatches) == "table" and nameMatches or {}
  local promoted = 0
  local function pass(rows)
    for _, entry in ipairs(rows) do
      if (entry.kind == "oneoff" or entry.kind == "restock")
        and entry.itemID == nil and entry.nameKey then
        local itemID = db.account.nameCache[entry.nameKey] or matches[entry.nameKey]
        if itemID then
          Engine.Promote(db, entry, itemID)
          promoted = promoted + 1
        end
      end
    end
  end
  pass(db.account.entries)
  local store = db.chars[charKey or "?"]
  if type(store) == "table" and type(store.entries) == "table" then
    pass(store.entries)
  end
  return promoted
end

-- ── Trigger state machine ───────────────────────────────────────────────────

-- Seconds of NOT resting after which the dismiss latch clears. "Long": the
-- player has left the inn's zone and been out in the world a while; a doorway
-- crossing or a quick flight does not clear it.
Trigger.UNRESTED_COOLDOWN = 900

function Trigger.New()
  return {
    visible = false,
    lastResting = false,
    zone = "",
    dismissedZone = nil,
    unrestedSince = nil,
    inCombat = false,
  }
end

-- The user closed the window with × (or Escape): latch the dismiss to the
-- major zone, so nothing re-pops until the zone changes or the cooldown
-- lapses. Returns the action the caller should apply ("hide").
function Trigger.Dismiss(state, zone)
  state.dismissedZone = zone or state.zone or ""
  state.visible = false
  return "hide"
end

-- One step of the machine. `facts`:
--   resting      IsResting()               (false when nil)
--   zone         GetZoneText() — the MAJOR zone the latch is keyed to
--   actionable   Engine.ActionableCount(...)
--   autoPopup    the 'Auto-open in rested zones' setting (default true)
--   initialLogin PLAYER_ENTERING_WORLD's isInitialLogin
--   reloading    PLAYER_ENTERING_WORLD's isReloadingUi
--   onTaxi       UnitOnTaxi("player")
--   inCombat     InCombatLockdown()
--   now          clock
--   cooldown     override for Trigger.UNRESTED_COOLDOWN
--
-- Returns "show" (the caller opens the window), "hide" (the caller closes it)
-- or "none" (no change), and keeps state.visible in step.
function Trigger.Update(state, facts)
  facts = facts or {}
  local now = tonumber(facts.now) or clockNow()
  local zone = facts.zone or ""
  local resting = facts.resting and true or false
  local actionable = tonumber(facts.actionable) or 0
  local autoPopup = facts.autoPopup ~= false
  local reloading = facts.reloading and true or false
  local onTaxi = facts.onTaxi and true or false
  local inCombat = facts.inCombat and true or false
  local cooldown = tonumber(facts.cooldown) or Trigger.UNRESTED_COOLDOWN

  -- 1. zone change clears the dismiss latch (ignore transient empty zone)
  if zone ~= "" and zone ~= state.zone then
    state.zone = zone
    state.dismissedZone = nil
  end
  local activeZone = zone ~= "" and zone or state.zone

  -- 2. the long un-rested cooldown clears the latch too — checked before the
  --    un-rested timer is reset, so a long gap between two events (the player
  --    was un-rested the whole time) still counts
  if state.unrestedSince and (now - state.unrestedSince) >= cooldown then
    state.dismissedZone = nil
  end
  if resting then
    state.unrestedSince = nil
  elseif state.lastResting and not state.unrestedSince then
    state.unrestedSince = now
  end

  local wasVisible = state.visible
  local combatEnded = state.inCombat and not inCombat
  state.inCombat = inCombat

  -- 3. the pop conditions
  local eligible = resting and actionable > 0 and autoPopup and not inCombat
    and not onTaxi and not reloading and state.dismissedZone ~= activeZone
  local restedEdge = resting and not state.lastResting
  local loginWhileRested = facts.initialLogin and resting and not reloading

  if inCombat then
    -- combat auto-hides and does NOT set the latch
    state.visible = false
  elseif state.visible then
    -- losing rested does NOT auto-hide; only combat, Dismiss or the caller's
    -- own close do
    state.visible = true
  elseif eligible and (restedEdge or loginWhileRested or combatEnded) then
    state.visible = true
  end

  state.lastResting = resting

  if state.visible and not wasVisible then
    return "show"
  end
  if wasVisible and not state.visible then
    return "hide"
  end
  return "none"
end
