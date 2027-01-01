-- sources_spec.lua — the source layer (M1 of the 100x roadmap).
--
-- Pins, in the order the file proves them:
--
--   P1  Loading: Data.lua then Core.lua publish `pkg.SourceData` and
--       `pkg.Sources`; their schema numbers agree; the two providers that ship
--       are registered in the order that decides the answer.
--   P2  THE DOCTRINE: no record without a basis. A provider that answers without
--       one is refused by name (`provider_without_basis`) at the single seam
--       every caller passes through — it never reaches a caller to be printed.
--   P3  Refusals: no_item, secret, no_source_known. A refusal is a result, not an
--       error, and every one of them is distinguishable.
--   P4  Cited rows: Data.Validate drops a row with no basis, an unknown kind, a
--       missing required field, or a chance that is not a fraction; a valid row
--       is used; Count() reports what survived of what was carried.
--   P5  Provider order: observation beats shipped row; a registered provider is
--       appended after both and is asked only when the first two decline;
--       re-registering a name replaces it rather than duplicating it.
--   P6  The store: counts repeats, keeps first/last, caps per item by dropping
--       the weakest and COUNTING the eviction, refuses a new item at the item
--       cap and counts that too. Nothing is dropped silently.
--   P7  The loot hook: reads the window once per event, records creature vs
--       object from the GUID shape, and counts named / unnamed / no-api answers
--       so the player can see how much this client is willing to explain.
--   P8  Plain words: Describe never prints a chance it was not given, and never
--       prints a vendor price the client did not state.
--   P9  The audit: asked / sourced / refused / byKind / byCode / byProvider.
--   P10 SavedVariables discipline: one key (`sources`) of MightiePackDB, no new
--       SavedVariables global in the TOC, and every read additive.
--
-- Run from the repo root:  lua5.1 tests/sources_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    print("FAIL: " .. tostring(msg))
  end
end

-- ── The client, as much of it as this spec needs ───────────────────────────
-- Every client function the module can call is defined here, deliberately, so a
-- read the spec did not expect shows up as a missing-global error rather than a
-- silent nil.
_G.MightiePackDB = {}

local NOW = 1000000000
_G.time = function() return NOW end
_G.date = function(fmt, t) return os.date(fmt, t) end

local lootWindow = nil          -- { {link=, source=, guid=}, ... }
local sourceApi = "function"    -- "function" | "none"
_G.GetNumLootItems = function() return lootWindow and #lootWindow or 0 end
_G.GetLootSlotLink = function(i) return lootWindow and lootWindow[i] and lootWindow[i].link or nil end
_G.GetRealZoneText = function() return "Westfall" end
_G.GetLootSourceInfo = function(i)
  local w = lootWindow and lootWindow[i]
  return w and w.guid or nil
end
_G.GetLootSourceName = function(...)
  local f = rawget(_G, "GetLootSourceName_impl")
  if type(f) ~= "function" then error("no implementation") end
  -- Forward the arguments: the whole point of P7b is that the per-slot call and
  -- the no-argument call can answer differently, and a wrapper that swallowed the
  -- slot made every case look like the no-argument shape.
  return f(...)
end

local function withSourceApi(fn)
  if sourceApi == "function" then
    _G.GetLootSourceName_impl = fn
  else
    _G.GetLootSourceName_impl = nil
  end
end

local SECRET = setmetatable({}, { __tostring = function() return "secret" end })
_G.issecretvalue = function(v) return v == SECRET end

local pkg = {}
local printed = {}
pkg.Print = function(line) printed[#printed + 1] = tostring(line) end

local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

loadFile("Modules/Sources/Data.lua")
loadFile("Modules/Sources/Core.lua")

local SD, SRC = pkg.SourceData, pkg.Sources

-- ── P1: loading and registration order ─────────────────────────────────────
check(type(SD) == "table", "P1: pkg.SourceData loads")
check(type(SRC) == "table", "P1: pkg.Sources loads")
check(type(SD.Validate) == "function" and type(SD.For) == "function"
  and type(SD.Count) == "function", "P1: the row table publishes Validate/For/Count")
check(SD.SCHEMA == SRC.SCHEMA, ("P1: the schema numbers agree (%s vs %s)")
  :format(tostring(SD.SCHEMA), tostring(SRC.SCHEMA)))
check(#SRC.providers == 2, ("P1: two providers ship — got %d"):format(#SRC.providers))
check(SRC.providers[1] and SRC.providers[1].name == "observed",
  "P1: the observation store answers first")
check(SRC.providers[2] and SRC.providers[2].name == "pack",
  "P1: the shipped rows answer second")
check((SRC.badBasisAnswers or 0) == 0, "P1: the bad-basis counter starts at zero")

-- ── P1b: the two item reads have DIFFERENT shapes ───────────────────────────
-- The client's generated docs (Blizzard_APIDocumentationGenerated/ItemDocumentation.lua):
--   GetItemInfoInstant -> itemID, itemType, itemSubType, itemEquipLoc, icon,
--                         classID, subClassID                       (seven, no name)
--   GetItemInfo        -> name, link, quality, itemLevel, reqLevel, type, subType,
--                         stack, equipLoc, icon, sellPrice, classID, subclassID, …
-- The first build read the instant call in the full read's order, which put
-- "Armor" in facts.link, the icon file ID in reqLevel, and left equipLoc unset.
local instantCalls, infoCalls = 0, 0
_G.GetItemInfoInstant = function(id)
  instantCalls = instantCalls + 1
  return id, "Armor", "Plate", "INVTYPE_CHEST", 135008, 4, 4
end
_G.GetItemInfo = function(id)
  infoCalls = infoCalls + 1
  return "Bronze Cuirass", "|Hitem:2851:0:0:0:0:0:0|h[Bronze Cuirass]|h|r", 2, 42, 37,
    "Armor", "Plate", 1, "INVTYPE_CHEST", 135008, 4500, 4, 4, 1
end
local facts = SRC.Item(2851)
check(type(facts) == "table", "P1b: Item() answers for a known id")
check(facts and type(facts.link) == "string" and facts.link:find("%|Hitem:2851", 1) ~= nil,
  "P1b: the link is the real link, not the itemType — got: " .. tostring(facts and facts.link))
check(facts and facts.link ~= "Armor",
  "P1b: 'Armor' is never stored as the link")
check(facts and facts.reqLevel == 37,
  ("P1b: reqLevel is the required level (37), not the icon file ID — got %s")
    :format(tostring(facts and facts.reqLevel)))
check(facts and facts.equipLoc == "INVTYPE_CHEST",
  "P1b: equipLoc is set at all — got " .. tostring(facts and facts.equipLoc))
check(facts and facts.classID == 4 and facts.subclassID == 4,
  "P1b: classID and subclassID come through")
check(facts and facts.itemType == "Armor" and facts.subtype == "Plate",
  "P1b: itemType and subtype are kept apart")
check(facts and facts.quality == 2 and facts.itemLevel == 42 and facts.sellPrice == 4500,
  "P1b: quality, itemLevel and sellPrice come from the full read")
check(instantCalls >= 1 and infoCalls >= 1,
  ("P1b: both reads were actually made (%d instant, %d full)"):format(instantCalls, infoCalls))

-- ── P3 (before P2 needs a clean chain): the refusal vocabulary ─────────────
local rec, code = SRC.For(nil)
check(rec == nil and code == "no_item", "P3: a nil id refuses as no_item (got " .. tostring(code) .. ")")
rec, code = SRC.For(0)
check(rec == nil and code == "no_item", "P3: a zero id refuses as no_item")
rec, code = SRC.For(SECRET)
check(rec == nil and code == "secret", "P3: a secret id refuses as secret (got " .. tostring(code) .. ")")
rec, code = SRC.For(99999)
check(rec == nil and code == "no_source_known",
  "P3: an unknown item refuses as no_source_known (got " .. tostring(code) .. ")")

-- ── P2: the doctrine ───────────────────────────────────────────────────────
-- A provider that answers a bare table is refused by name, and the refusal is
-- what the caller sees. This is the one rule the whole layer rests on.
SRC.AddProvider("bare", function() return { kind = "drop", name = "something" } end)
rec, code = SRC.For(4242)
check(rec == nil and code == "provider_without_basis",
  "P2: a provider answer with no basis is refused (got " .. tostring(code) .. ", rec "
    .. tostring(rec) .. ")")
-- ...and an empty-string basis is the same failure, not a pass.
SRC.AddProvider("emptybasis", function() return { kind = "drop", basis = "  " } end)
rec, code = SRC.For(4243)
check(rec == nil and code == "provider_without_basis",
  "P2: a whitespace-only basis is refused (got " .. tostring(code) .. ")")

-- A malformed answer no longer STOPS the chain: a later provider with a real
-- citation still answers, and the malformed one is counted on the module. (The
-- old behaviour returned at once, so one broken registered adapter could silence
-- a shipped row behind it.)
local badBefore = SRC.badBasisAnswers
SRC.AddProvider("goodlast", function(id)
  if id ~= 4242 then return nil end
  return { kind = "drop", name = "Good Source", basis = "spec:goodlast" }
end)
rec, code = SRC.For(4242)
check(rec ~= nil and rec.provider == "goodlast",
  "P2: a compliant answer after a malformed one is the answer (got "
    .. tostring(rec and rec.provider) .. ", " .. tostring(code) .. ")")
check(SRC.badBasisAnswers > badBefore,
  ("P2: the malformed answer is counted (%d -> %d)"):format(badBefore, SRC.badBasisAnswers))

-- ── P5: order, append, replace ─────────────────────────────────────────────
-- The bare providers registered above are now ahead of nothing: they were
-- appended after observed and pack, so a pack row still wins over a later
-- provider, and an observation wins over both.
SD.rows[500] = { { kind = "vendor", itemID = 500, basis = "spec:fixture", name = "Test Vendor",
  zone = "Westfall", price = 120000 } }
local calls = {}
SRC.AddProvider("late", function(id)
  calls[#calls + 1] = id
  -- Gated on one id: a provider that answered everything would make the
  -- "declines fall through" order untestable, and P9's refusal leg impossible.
  if id ~= 4244 then return nil end
  return { kind = "drop", name = "Late Source", basis = "spec:late" }
end)
-- "bare" and "emptybasis" are neutralised here: they exist to prove the doctrine
-- in P2, and a provider that answers every id would make the fall-through order
-- untestable. Registering the same name again replaces the function in place.
SRC.AddProvider("bare", function() return nil end)
SRC.AddProvider("emptybasis", function() return nil end)

rec, code = SRC.For(500)
check(rec ~= nil and rec.provider == "pack",
  "P5: a shipped row answers when nothing is observed (got " .. tostring(rec and rec.provider) .. ")")
check(rec and rec.basis == "spec:fixture", "P5: the pack answer carries the row's own basis")

SRC.Record(500, "Defias Pillager", "drop", "Westfall")
rec = SRC.For(500)
check(rec ~= nil and rec.provider == "observed",
  "P5: an observation outranks a shipped row (got " .. tostring(rec and rec.provider) .. ")")
check(rec and rec.name == "Defias Pillager", "P5: the observation names the creature")

local before = #SRC.providers
-- Re-registering the SAME name replaces the function in place: no duplicate row.
SRC.AddProvider("late", function(id)
  calls[#calls + 1] = id
  if id ~= 4244 then return nil end
  return { kind = "drop", name = "Late Source", basis = "spec:late" }
end)
check(#SRC.providers == before, "P5: re-registering a name replaces it, never duplicates")
rec, code = SRC.For(4244)
check(rec ~= nil and rec.provider == "late",
  "P5: an appended provider answers when the first two decline (got "
    .. tostring(rec and rec.provider) .. ", " .. tostring(code) .. ")")
check(#calls >= 1, "P5: the appended provider was actually asked")

-- ── P4: cited rows ─────────────────────────────────────────────────────────
local cases = {
  { row = { kind = "drop", itemID = 1 }, want = "no_basis", why = "no basis" },
  { row = { kind = "drop", itemID = 1, basis = "x" }, want = "missing_name", why = "no name" },
  { row = { kind = "spell", itemID = 1, basis = "x", name = "n" }, want = "unknown_kind", why = "unknown kind" },
  { row = { kind = "drop", itemID = 0, basis = "x", name = "n" }, want = "no_item_id", why = "no item id" },
  { row = { kind = "drop", itemID = 1, basis = "x", name = "n", chance = 40 }, want = "chance_not_fraction", why = "chance as a percent" },
  { row = { kind = "drop", itemID = 1, basis = "x", name = "n", chance = 0.2 }, want = true, why = "a valid drop row" },
  { row = { kind = "quest", itemID = 1, basis = "x", name = "n", questID = 7 }, want = true, why = "a valid quest row" },
  { row = { kind = "craft", itemID = 1, basis = "x", profession = "Alchemy" }, want = true, why = "a valid craft row" },
}
for _, c in ipairs(cases) do
  local ok, why = SD.Validate(c.row)
  if c.want == true then
    check(ok == true, "P4: " .. c.why .. " validates (got " .. tostring(why) .. ")")
  else
    check(ok == false and why == c.want,
      ("P4: %s is refused as %s (got %s)"):format(c.why, c.want, tostring(why)))
  end
end

SD.rows[501] = {
  { kind = "drop", itemID = 501, basis = "spec:bad" },                    -- no name
  { kind = "drop", itemID = 501, basis = "spec:good", name = "Defias Pillager" },
}
local rows = SD.For(501)
check(#rows == 1 and rows[1].basis == "spec:good",
  ("P4: For drops the invalid row and returns the valid one (got %d)"):format(#rows))
local okCount, totalCount = SD.Count()
check(totalCount >= 3 and okCount == totalCount - 1,
  ("P4: Count reports what survived of what is carried (%d of %d)"):format(okCount, totalCount))

-- ── P6: the store ──────────────────────────────────────────────────────────
local s = MightiePackDB.sources
check(type(s) == "table" and s.schema == SRC.SCHEMA, "P6: the store exists and is schema'd")
check(type(s.seen[500]) == "table", "P6: the first observation created the item entry")

SRC.Record(500, "Defias Pillager", "drop", "Westfall")
local rec500 = s.seen[500]["drop|Defias Pillager|Westfall"]
check(rec500 and rec500.n == 2, ("P6: a repeat counts (n=%s, want 2)")
  :format(tostring(rec500 and rec500.n)))
check(rec500 and rec500.first == NOW and rec500.last == NOW, "P6: first and last are stamped")

NOW = NOW + 3600
SRC.Record(500, "Defias Pillager", "drop", "Westfall")
rec500 = s.seen[500]["drop|Defias Pillager|Westfall"]
check(rec500.n == 3 and rec500.first == NOW - 3600 and rec500.last == NOW,
  "P6: a later observation advances last and leaves first alone")
NOW = 1000000000

-- Per-item cap: fill past MAX_PER_ITEM with single sightings, then add one more.
for i = 1, SRC.MAX_PER_ITEM + 1 do
  SRC.Record(600, "Source " .. i, "drop", "Zone")
end
local perItem = 0
for _ in pairs(s.seen[600]) do perItem = perItem + 1 end
check(perItem == SRC.MAX_PER_ITEM,
  ("P6: the per-item cap holds (%d, want %d)"):format(perItem, SRC.MAX_PER_ITEM))
check(s.observed.dropped == 1,
  ("P6: the eviction is counted (%d)"):format(s.observed.dropped))

-- Item cap: fill the store to its cap exactly, then prove a new item is refused
-- and counted. The cap is on ITEMS, so it is set from what is already there.
local saved = SRC.MAX_ITEMS
local storedItems = 0
for _ in pairs(s.seen) do storedItems = storedItems + 1 end
SRC.MAX_ITEMS = storedItems
local capBefore = s.observed.refused_cap
SRC.Record(7000, "A Creature", "drop", "Elsewhere")
check(s.seen[7000] == nil, "P6: at the item cap a new item is refused")
check(s.observed.refused_cap == capBefore + 1,
  ("P6: the refusal is counted (%d -> %d)"):format(capBefore, s.observed.refused_cap))
SRC.MAX_ITEMS = saved

-- Among EQUAL counts the eviction takes the record nobody has seen for longest.
-- `pairs` order is arbitrary, so the old rule could forget the newer of two
-- single sightings on a coin toss.
NOW = NOW + 100
SRC.Record(610, "Old Source", "drop", "Zone")          -- n=1, last = T+100
NOW = NOW + 100
SRC.Record(610, "New Source", "drop", "Zone")          -- n=1, last = T+200
for i = 1, SRC.MAX_PER_ITEM - 2 do
  NOW = NOW + 100
  SRC.Record(610, "Strong " .. i, "drop", "Zone")      -- n=1 ...
  NOW = NOW + 100
  SRC.Record(610, "Strong " .. i, "drop", "Zone")      -- ... then n=2, seen twice
end
NOW = NOW + 100
SRC.Record(610, "Newest Source", "drop", "Zone")       -- forces one eviction
check(s.seen[610]["drop|Old Source|Zone"] == nil,
  "P6: among equal counts the oldest last-seen is the one evicted")
check(s.seen[610]["drop|New Source|Zone"] ~= nil,
  "P6: the more recently seen equal-count record survives")
check(s.seen[610]["drop|Newest Source|Zone"] ~= nil, "P6: the new record is kept")
NOW = 1000000000

-- ── P7: the loot hook ──────────────────────────────────────────────────────
lootWindow = {
  { link = "|Hitem:1234:0:0:0:0:0:0:0|h[Linen Cloth]|h|r", source = "Defias Pillager", guid = "Creature-0-1-2-3-4-5" },
  { link = "|Hcitem:5678|h[Some Quest Item]|h|r", source = nil, guid = nil },
  { link = nil, source = "Peacebloom", guid = "GameObject-0-1-2-3" },   -- no link: skipped
}
withSourceApi(function() return "Defias Pillager" end)
local got = SRC.ObserveLoot()
check(got == 1, ("P7: one item recorded from a three-slot window (got %d)"):format(got))
check(type(s.seen[1234]) == "table", "P7: the looted item is in the store")
local rec1234 = s.seen[1234]["drop|Defias Pillager|Westfall"]
check(rec1234 ~= nil, "P7: creature loot records kind=drop with the zone")
check(s.observed.events >= 1, "P7: the event is counted")

-- One corpse, counted once. The window read twice (LOOT_OPENED and then
-- `/mp source loot`), and the same corpse reopened, both used to bump `n`.
local dedupeBefore = s.observed.deduped
local nBefore = rec1234.n
check(SRC.ObserveLoot() == 0, "P7: re-reading the same open window records nothing")
check(s.observed.deduped == dedupeBefore + 1,
  ("P7: the duplicate is counted (%d -> %d)"):format(dedupeBefore, s.observed.deduped))
check(rec1234.n == nBefore, ("P7: n does not move on a duplicate (still %d)"):format(rec1234.n))
printed = {}
SRC.HandleSlash("loot")
check(s.observed.deduped >= dedupeBefore + 2,
  "P7: /mp source loot obeys the same dedupe as the event")
check(rec1234.n == nBefore, "P7: the console command does not inflate n either")

-- Same body, reopened later in the session: still one observation.
SRC.EndLootWindow()
lootWindow = {
  { link = "|Hitem:1234:0:0:0:0:0:0:0|h[Linen Cloth]|h|r", guid = "Creature-0-1-2-3-4-5" },
}
check(SRC.ObserveLoot() == 0, "P7: a reopened corpse with the same GUID records nothing")
check(rec1234.n == nBefore, "P7: the reopened corpse leaves n alone")

-- A source API that answers nothing: the observation is still recorded (the item
-- and the zone are facts), and the miss is counted rather than dropped.
lootWindow = {
  { link = "|Hitem:4321:0:0:0:0:0:0:0|h[Copper Ore]|h|r", source = nil, guid = "GameObject-0-9" },
}
withSourceApi(function() return nil end)
got = SRC.ObserveLoot()
check(got == 1, "P7: an unnamed source still records the item")
check(s.seen[4321] ~= nil, "P7: the item lands in the store")
check(s.observed.unnamed >= 1, "P7: the unnamed answer is counted")
local unnamedKeys = 0
for k in pairs(s.seen[4321]) do if k:find("unnamed", 1, true) then unnamedKeys = unnamedKeys + 1 end end
check(unnamedKeys == 1, "P7: an unnamed source is its own key, not merged into a name")

-- ── P7b: the window-wide fallback is a switch, off, with a probe ────────────
-- A client whose no-argument GetLootSourceName() answers with the LOOTED ITEM's
-- name would make every drop its own origin. Nothing in the docs settles which
-- shape Forever has, so the call is gated and the gate is off.
check(SRC.ALLOW_WINDOW_SOURCE_FALLBACK == false,
  "P7b: the window-wide fallback ships off")
printed = {}
SRC.HandleSlash("")
check(table.concat(printed, "\n"):find("probe", 1, true) ~= nil, "P7b: the help names the probe")

_G.GetLootSlotInfo = function(i)
  local w = lootWindow and lootWindow[i]
  return "Interface\\Icons\\INV_Misc_QuestionMark", (w and w.itemName) or nil, 1, 1, false
end

-- Per-slot answers nothing; the no-argument call answers the item's own name.
withSourceApi(function(slot)
  if slot == nil then return "Odd Thing" end
  return nil
end)
lootWindow = {
  { link = "|Hitem:6001:0:0:0:0:0:0:0|h[Odd Thing]|h|r",
    itemName = "Odd Thing", guid = "Creature-0-9-9-1" },
}
local probe = SRC.LootSourceReport()
check(probe.window == true, "P7b: the probe sees the open window")
check(probe.noArgValue == "Odd Thing",
  "P7b: the probe reads the no-argument answer — got " .. tostring(probe.noArgValue))
check(probe.matchesAnItem == true,
  "P7b: the probe spots an answer that is an item's own name")
printed = {}
SRC.HandleSlash("probe")
local probeText = table.concat(printed, "\n")
check(probeText:find("read%-only"), "P7b: the probe says it records nothing")
check(probeText:find("THAT IS AN ITEM") ~= nil,
  "P7b: the probe names the failure out loud — got: " .. probeText)
check(s.seen[6001] == nil, "P7b: the probe recorded nothing")

-- With the gate off, that window records an UNNAMED observation.
SRC.ObserveLoot()
check(s.seen[6001] ~= nil, "P7b: the window still records the item")
local unnamedOnly = true
for k in pairs(s.seen[6001]) do
  if not k:find("unnamed", 1, true) then unnamedOnly = false end
end
check(unnamedOnly, "P7b: with the fallback off the answer is not used as a name")

-- Flipped on, the same call is used — which is why it is not on by default.
SRC.ALLOW_WINDOW_SOURCE_FALLBACK = true
lootWindow = {
  { link = "|Hitem:6002:0:0:0:0:0:0:0|h[Odd Thing]|h|r",
    itemName = "Odd Thing", guid = "Creature-0-9-9-2" },
}
SRC.ObserveLoot()
check(s.seen[6002] ~= nil and s.seen[6002]["drop|Odd Thing|Westfall"] ~= nil,
  "P7b: with the fallback on the no-argument answer is recorded as the source")
SRC.ALLOW_WINDOW_SOURCE_FALLBACK = false
_G.GetLootSlotInfo = nil

-- No API at all: one read, one count, no error.
local hadName = _G.GetLootSourceName
_G.GetLootSourceName = nil
local noApiBefore = s.observed.no_api
lootWindow = { { link = "|Hitem:999:0:0:0:0:0:0:0|h[Thing]|h|r", guid = nil } }
SRC.ObserveLoot()
check(s.observed.no_api > noApiBefore, "P7: a client with no source API is counted, not crashed")
_G.GetLootSourceName = hadName

-- A closed window (no loot API): nothing happens.
lootWindow = nil
check(SRC.ObserveLoot() == 0, "P7: an empty window records nothing")

-- ── P8: plain words ────────────────────────────────────────────────────────
local words = SRC.Describe({ kind = "drop", name = "Defias Pillager", place = "Westfall", n = 3 })
check(words:find("Defias Pillager", 1, true) and words:find("Westfall", 1, true),
  "P8: a drop names the creature and the zone — got: " .. words)
check(words:find("chance", 1, true) == nil,
  "P8: a drop with no stated chance says nothing about chance — got: " .. words)
check(words:find("3 seen", 1, true) ~= nil, "P8: the count is in the sentence")
local withChance = SRC.Describe({ kind = "drop", name = "X", chance = 0.04 })
check(withChance:find("4%", 1, true) ~= nil, "P8: a stated chance is printed as a percent")
local vendor = SRC.Describe({ kind = "vendor", name = "Test Vendor", price = 120000 })
check(vendor:find("12g 00s 00c", 1, true) ~= nil, "P8: a price prints as gold/silver/copper — got: " .. vendor)
local obj = SRC.Describe({ kind = "object", name = "Peacebloom", place = "Elwynn" })
check(obj:find("Peacebloom", 1, true) ~= nil and obj:find("node or chest", 1, true) == nil,
  "P8: an object source names the object — got: " .. obj)

-- ── P9: the audit ──────────────────────────────────────────────────────────
-- 500 is observed, 501 has a valid shipped row and no observation, 4244 is
-- answered only by the appended provider, 99999 by none.
local report = SRC.Audit({ 500, 501, 4244, 99999, 0, "not a number" })
check(report.asked == 4, ("P9: only real ids are asked (%d)"):format(report.asked))
check(report.sourced == 3 and report.refused == 1,
  ("P9: sourced %d, refused %d"):format(report.sourced, report.refused))
check(report.sourced_named == 3 and report.sourced_unnamed == 0,
  ("P9: three named answers split as named %d / unnamed %d")
    :format(report.sourced_named, report.sourced_unnamed))
check(report.byProvider.observed == 1, "P9: the observation is attributed")
check(report.byProvider.pack == 1, "P9: the shipped row is attributed")
check(report.byProvider.late == 1, "P9: the appended provider is attributed")
check(report.byCode.no_source_known == 1, "P9: the refusal is attributed by code")

-- The unnamed observation from P7 (item 4321) is a real answer, but NOT coverage:
-- it cannot tell anyone where to go. One named + one unnamed = 50%, not 100%.
local split = SRC.Audit({ 500, 4321 })
check(split.asked == 2 and split.sourced == 2,
  ("P9: both are answered (%d asked, %d sourced)"):format(split.asked, split.sourced))
check(split.sourced_named == 1 and split.sourced_unnamed == 1,
  ("P9: named %d / unnamed %d"):format(split.sourced_named, split.sourced_unnamed))
check(math.floor(split.sourced_named * 100 / split.asked + 0.5) == 50,
  "P9: the headline is 50% — named only, not the 100% an unnamed sighting would claim")

-- B4-47: SRC.Audit rejects NaN, +huge, and fractional ids via safePosID
local badReport = SRC.Audit({ 0 / 0, math.huge, 1.5, -3, 500 })
check(badReport.asked == 1,
  ("B4-47: Audit asks only valid positive integers (got %d)"):format(badReport.asked))

-- ── P10: SavedVariables discipline ─────────────────────────────────────────
local toc = io.open(root .. "/MightiePack/MightiePack.toc", "r")
local tocText = toc and toc:read("*a") or ""
if toc then toc:close() end
local declared = tocText:match("## SavedVariables: ([^\r\n]+)") or ""
check(declared:find("sources", 1, true) == nil,
  "P10: no new SavedVariables global — the store is a key of MightiePackDB")
for _, name in ipairs({ "MightiePackDB", "StatForgeDB", "ForagerDB", "NodeTrailDB" }) do
  check(declared:find(name, 1, true) ~= nil, "P10: " .. name .. " is still declared")
end
local extra = 0
for k in pairs(MightiePackDB) do
  if k ~= "sources" then extra = extra + 1 end
end
check(extra == 0, ("P10: the module wrote nothing but `sources` (%d other key(s))"):format(extra))

-- ── The console surface ────────────────────────────────────────────────────
printed = {}
SRC.HandleSlash("")
check(#printed >= 3, "console: bare /mp source prints its three commands")
printed = {}
SRC.HandleSlash("audit")
local auditLine = printed[1] or ""
check(auditLine:find("source audit:", 1, true) ~= nil,
  "console: /mp source audit leads with its own name — got: " .. auditLine)
printed = {}
SRC.HandleSlash("1234")
check((printed[1] or ""):find("item 1234", 1, true) ~= nil,
  "console: an item id is answered by id — got: " .. tostring(printed[1]))
printed = {}
SRC.HandleSlash("notanitem")
check((printed[1] or ""):find("give an item link", 1, true) ~= nil,
  "console: junk is refused in words — got: " .. tostring(printed[1]))
-- Item ids are read from the ITEM hyperlink shape, a pasted item string, or bare
-- digits; a currency or quest link is not an item and is refused rather than
-- silently answered with the wrong thing.
printed = {}
SRC.HandleSlash("|Hcurrency:392|h[Some Token]|h")
check((printed[1] or ""):find("give an item link", 1, true) ~= nil,
  "console: a currency link is not an item — got: " .. tostring(printed[1]))
printed = {}
SRC.HandleSlash("|Hquest:55:0|h[Quest]|h")
check((printed[1] or ""):find("give an item link", 1, true) ~= nil,
  "console: a quest link is not an item — got: " .. tostring(printed[1]))
printed = {}
SRC.HandleSlash("item:1234:0:0:0:0:0:0")
check((printed[1] or ""):find("item 1234", 1, true) ~= nil,
  "console: a pasted item string still answers — got: " .. tostring(printed[1]))

-- ── P11: the input shape the help text ADVERTISES ──────────────────────────
-- `/mp source <item link or id>` is what the command says it takes. The spec only
-- ever exercised ids, a pasted `item:` string, junk, and currency/quest links —
-- never a real shift-clicked link, which is the shape a player actually pastes.
-- A link contains a space ("[Linen Cloth]"), the old parser split on whitespace
-- and lowercased the first half, and every real link was refused. This is the
-- leg that would have caught it.
local CLOTH = "|Hitem:2589:0:0:0:0:0:0:0|h[Linen Cloth]|h|r"
printed = {}
SRC.HandleSlash(CLOTH)
check((printed[1] or ""):find("item 2589", 1, true) ~= nil,
  "P11: a shift-clicked link with a space in the name resolves — got: " .. tostring(printed[1]))
check((printed[1] or ""):find("give an item link", 1, true) == nil,
  "P11: ...and is not refused")
printed = {}
SRC.HandleSlash("|Hitem:2589:0:0:0:0:0:0:0|h[Linen]|h|r")
check((printed[1] or ""):find("item 2589", 1, true) ~= nil,
  "P11: a link whose name has no space resolves too")
printed = {}
SRC.HandleSlash(CLOTH .. " please")
check((printed[1] or ""):find("item 2589", 1, true) ~= nil,
  "P11: a link with trailing words still resolves")

-- A cached-but-unnamed item is not an unknown one.
local hadInfo, hadInstant = _G.GetItemInfo, _G.GetItemInfoInstant
_G.GetItemInfoInstant = function(id) return id, "Armor", "Plate", "INVTYPE_CHEST", 1, 4, 4 end
_G.GetItemInfo = function() return nil end
local requested = {}
_G.C_Item = { RequestLoadItemDataByID = function(id) requested[#requested + 1] = id end }
printed = {}
SRC.HandleSlash("4242")
check((printed[1] or ""):find("not cached yet", 1, true) ~= nil,
  "P11: an uncached item says so instead of 'unknown' — got: " .. tostring(printed[1]))
check(requested[1] == 4242, "P11: the client was asked to load it")
_G.GetItemInfo, _G.GetItemInfoInstant = hadInfo, hadInstant

check(SRC.RequestItemData(2589) == true, "P11: RequestItemData uses C_Item when present")
_G.C_Item = nil
check(SRC.RequestItemData(2589) == false, "P11: RequestItemData is a no-op without it")

-- An empty bag is an answer, not a reason to scan a hardcoded 20 slots.
local bagCalls = 0
_G.NUM_BAG_SLOTS = 2
_G.C_Container = {
  GetContainerNumSlots = function(bag) if bag == 0 then return 0 end return 4 end,
  GetContainerItemID = function() bagCalls = bagCalls + 1 return nil end,
}
-- NUM_BAG_SLOTS = 2 means bags 0, 1 and 2 (backpack plus two). Bag 0 reports 0
-- slots, bags 1 and 2 report 4, so a correct scan makes 8 calls and not 60.
SRC.CollectItemIDs()
check(bagCalls == 8,
  ("P11: a 0-slot bag is not scanned to 20 (calls %d, want 8 = 0 + 4 + 4)"):format(bagCalls))
_G.C_Container, _G.NUM_BAG_SLOTS = nil, nil

-- No window is not a loot event.
local eventsBefore = s.observed.events
local got0, slots0 = SRC.ObserveLoot()
check(got0 == 0 and (slots0 or 0) == 0, "P11: no window returns no slots")
check(s.observed.events == eventsBefore,
  "P11: no window does not count an event")
printed = {}
SRC.HandleSlash("loot")
check((printed[1] or ""):find("no loot window open", 1, true) ~= nil,
  "P11: /mp source loot says there is no window — got: " .. tostring(printed[1]))

-- A secret value in the loot window is skipped, not fed to string operations.
local SECRET_LINK = setmetatable({}, { __tostring = function() return "secret" end })
_G.issecretvalue = function(v) return v == SECRET or v == SECRET_LINK end
lootWindow = { { link = SECRET_LINK, guid = "Creature-0-7-7-7" } }
local okSecret = pcall(SRC.ObserveLoot)
check(okSecret, "P11: a secret link does not throw out of the loot read")
_G.issecretvalue = function(v) return v == SECRET end
lootWindow = nil
-- Whatever the providers do, nothing without a basis may reach a caller.
for _, id in ipairs({ 4242, 4243, 500, 501, 1234, 4321, 99999 }) do
  local r = SRC.For(id)
  if r ~= nil then
    check(type(r.basis) == "string" and r.basis:match("^%s*$") == nil,
      "P2: no answer reaches a caller without a basis (item " .. id .. ")")
  end
end

if failed == 0 then
  print(("sources_spec: ok (%d checks)"):format(checks))
else
  print(("sources_spec: %.0f failure(s) of %d checks"):format(failed, checks))
  os.exit(1)
end
