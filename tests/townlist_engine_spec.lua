-- townlist_engine_spec.lua — TownList storage model, rules and evaluation
-- (pkg.TownList.Engine).
--
-- Pins:
--   E1  the SavedVariable shape (Engine.NewDB / Engine.Ensure) — one db,
--       account / chars[charKey] partitions, settings + nameCache + entries;
--       Ensure repairs a damaged table in place and keeps the id counter ahead
--       of any id already in use;
--   E2  partitions: account oneoff/note live in db.account.entries, restock and
--       char-scope rows in chars[charKey].entries; scope is forced to char for
--       restock;
--   E3  dedupe on add: same item + scope + kind updates the target on the one
--       row (typed name matches a link row by folded name and vice versa);
--   E4  the oneoff latch: Refresh sets done at target, stays done when the bags
--       drop, and nothing but an explicit raised target re-arms it;
--   E5  restock is stateless: no stored done, shortfall computed every time;
--   E6  adding an already-satisfied oneoff adds it done, with a notice, and it
--       is not actionable;
--   E7  Clear Done removes only done oneoff / note rows (account + this
--       character), never restock, never another character's partition;
--   E8  counting: bags only, charges excluded (a 5-charge oil = 1), target is
--       the absolute owned total;
--   E9  typed-name resolution: learned nameCache first, then the adapter's
--       bag-scan match (ResolveNames / Promote) promoting the row to an itemID;
--   E10 row order (restock shortfalls → oneoffs → notes → done dimmed),
--       Evaluate's numbers, ActionableCount;
--   E11 Add / SetNoteDone validation and the note manual check;
--   E12 zero WoW globals: both files load and run under a bare stdlib
--       environment (tests/support/townlist.lua SandboxEnv).
--   E13 SetTarget (the window's target edit): restock target edit is stateless,
--       a oneoff follows the same latch/re-arm rule as an add (the SAME
--       target never re-arms a latched row), notes have no target.
--
-- Run from the repo root:  lua5.1 tests/townlist_engine_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local H = dofile(root .. "/tests/support/townlist.lua")
local _, T = H.Load(root)
local Parse = T.Parse
local Engine = T.Engine
local Trigger = T.Trigger

local CHAR_A = Engine.CharKey("Mightie", "Uldum")
local CHAR_B = Engine.CharKey("Alt", "Uldum")
local CLOTH = 2589
local OIL = 3820

local RAW = "|cffffffff|Hitem:2589::::::::1::::|h[Linen Cloth]|h|r"

local function linkOf(id, name)
  return ("|cffffffff|Hitem:%d::::::::1::::|h[%s]|h|r"):format(id, name)
end

local function add(db, charKey, text, counts, now)
  local parsed, err = Parse.Parse(text)
  assert(parsed, "parse " .. tostring(text) .. ": " .. tostring(err))
  local result, addErr = Engine.Add(db, charKey, parsed, counts, now)
  assert(result, "add " .. tostring(text) .. ": " .. tostring(addErr))
  return result
end

local function countsOf(...)
  local stacks = {}
  for _, pair in ipairs({ ... }) do
    stacks[#stacks + 1] = { itemID = pair[1], count = pair[2], charges = pair[3] }
  end
  return Engine.BuildCounts(stacks)
end

-- ── E1: the SavedVariable shape ─────────────────────────────────────────────
local fresh = Engine.NewDB()
check(fresh.schemaVersion == 1, "E1: fresh db carries schemaVersion 1")
check(fresh.nextId == 0, "E1: fresh db starts the id counter at 0")
check(type(fresh.account) == "table", "E1: fresh db has an account partition")
check(fresh.account.settings.autoPopup == true, "E1: autoPopup defaults ON")
check(type(fresh.account.nameCache) == "table", "E1: account has a nameCache")
check(type(fresh.account.entries) == "table" and #fresh.account.entries == 0, "E1: account has entries")
check(type(fresh.chars) == "table" and next(fresh.chars) == nil, "E1: chars starts empty")

check(Engine.Ensure(nil).schemaVersion == 1, "E1: Ensure(nil) hands back a fresh db")
check(Engine.Ensure("garbage").schemaVersion == 1, "E1: Ensure repairs a non-table")

local damaged = { account = { settings = { autoPopup = false } } }
local repaired = Engine.Ensure(damaged)
check(repaired == damaged, "E1: Ensure repairs in place and returns the same table")
check(repaired.account.settings.autoPopup == false, "E1: an explicit autoPopup=false survives Ensure")
check(type(repaired.account.nameCache) == "table", "E1: Ensure fills nameCache")
check(type(repaired.account.entries) == "table", "E1: Ensure fills account.entries")
check(type(repaired.chars) == "table", "E1: Ensure fills chars")

local withRows = {
  nextId = 2,
  account = { entries = { { id = "tl_9" } } },
  chars = { [CHAR_A] = { entries = { { id = "tl_4" } } } },
}
Engine.Ensure(withRows)
check(withRows.nextId == 9, "E1: Ensure keeps nextId ahead of ids already in use")

-- ── E2: partitions + scope ──────────────────────────────────────────────────
local db = Engine.NewDB()
local oneoff = add(db, CHAR_A, RAW .. " 5", {}, 1000)
check(oneoff.action == "added", "E2: a new row reports added")
local row = oneoff.entry
check(row.id == "tl_1", "E2: ids are tl_<n>")
check(row.kind == "oneoff" and row.scope == "account", "E2: oneoff is account scope")
check(row.itemID == CLOTH, "E2: link itemID stored")
check(row.name == "Linen Cloth" and row.nameKey == "linen cloth", "E2: name + folded nameKey stored")
check(row.target == 5 and row.done == false, "E2: target stored, not done")
check(row.addedAt == 1000, "E2: addedAt is the injected clock")
check(#db.account.entries == 1 and next(db.chars) == nil, "E2: an account row never touches chars")
check(db.account.nameCache["linen cloth"] == CLOTH, "E2: adding via a link teaches the name cache")

local restock = add(db, CHAR_A, "restock 10 Linen Cloth", {}, 1001)
check(restock.entry.scope == "char", "E2: restock is char scope")
check(restock.entry.kind == "restock", "E2: restock kind")
check(#db.account.entries == 1, "E2: a restock row does not land in the account partition")
check(#db.chars[CHAR_A].entries == 1, "E2: a restock row lands in chars[charKey]")

local note = add(db, CHAR_A, "buy potions from the AH", {}, 1002)
check(note.entry.kind == "note" and note.entry.scope == "account", "E2: notes default to account scope")
check(note.entry.text == "buy potions from the AH", "E2: note text stored")
check(#db.account.entries == 2, "E2: the note lands in the account partition")
check(note.entry.id ~= row.id and note.entry.id ~= restock.entry.id, "E2: ids are unique")

-- restock forced to char even if a parsed line says account
local forced, forcedErr = Engine.Add(db, CHAR_A, {
  kind = "restock", scope = "account", name = "Copper Bar", target = 3,
}, {}, 1003)
check(forced ~= nil and forcedErr == nil, "E2: a hand-made restock parsed entry is accepted")
check(forced.entry.scope == "char", "E2: restock is forced to char scope no matter what the parsed line says")
check(#db.account.entries == 2, "E2: the forced restock did not land in the account partition")

-- account vs char oneoff of the same item coexist
local acctOneoff = add(db, CHAR_A, RAW .. " 2", {}, 1004)
local charOneoff = Engine.Add(db, CHAR_A, {
  kind = "oneoff", scope = "char", itemID = CLOTH, name = "Linen Cloth", target = 2,
}, {}, 1005)
check(charOneoff.entry.scope == "char", "E2: a char-scope oneoff is stored as char scope")
check(acctOneoff.entry.id ~= charOneoff.entry.id, "E2: account and char oneoffs are separate rows")
check(#db.chars[CHAR_A].entries == 3, "E2: char partition now holds restock + char oneoff (+ forced restock)")

-- ── E3: dedupe on add ───────────────────────────────────────────────────────
local ddb = Engine.NewDB()
local first = add(ddb, CHAR_A, RAW .. " 5", {}, 2000)
local second = add(ddb, CHAR_A, RAW .. " 8", {}, 2001)
check(second.action == "updated", "E3: a repeat add reports updated")
check(second.entry == first.entry, "E3: the repeat add edits the same row")
check(#ddb.account.entries == 1, "E3: dedupe never creates a second row")
check(first.entry.target == 8, "E3: dedupe updates the target")

-- typed name dedupes onto the link row (folded name), and the link row wins
local third = add(ddb, CHAR_A, "  linen   CLOTH 12", {}, 2002)
check(third.action == "updated" and third.entry == first.entry, "E3: a typed name dedupes onto the link row")
check(first.entry.target == 12, "E3: typed dedupe updates the target")
check(first.entry.itemID == CLOTH, "E3: the resolved link itemID survives")
check(#ddb.account.entries == 1, "E3: still one row")

-- the other way round: a typed row resolves when a link add arrives
local tdb = Engine.NewDB()
local typed = add(tdb, CHAR_A, "Linen Cloth 5", {}, 2100)
check(typed.entry.itemID == nil, "E3: a typed name starts unresolved")
local linked = add(tdb, CHAR_A, RAW .. " 6", {}, 2101)
check(linked.entry == typed.entry, "E3: the link add dedupes onto the typed row")
check(typed.entry.itemID == CLOTH, "E3: the typed row is promoted to the link itemID")
check(typed.entry.target == 6, "E3: the link add updated the target")
check(#tdb.account.entries == 1, "E3: one row for one item")

-- different kind = a different row (oneoff account vs restock char)
local kdb = Engine.NewDB()
add(kdb, CHAR_A, RAW .. " 5", {}, 2200)
add(kdb, CHAR_A, "restock 5 Linen Cloth", {}, 2201)
check(#kdb.account.entries == 1 and #kdb.chars[CHAR_A].entries == 1,
  "E3: oneoff and restock of the same item are two rows (one per kind)")

-- restock dedupe updates the target and never touches the account partition
local r2 = add(kdb, CHAR_A, "keep 12 Linen Cloth", {}, 2202)
check(r2.action == "updated", "E3: restock dedupe updates")
check(#kdb.chars[CHAR_A].entries == 1, "E3: restock dedupe keeps one row")
check(kdb.chars[CHAR_A].entries[1].target == 12, "E3: restock target updated by keep")

-- ── E4: the oneoff latch ────────────────────────────────────────────────────
local ldb = Engine.NewDB()
local latched = add(ldb, CHAR_A, RAW .. " 5", countsOf({ CLOTH, 3 }), 3000).entry
check(latched.done == false, "E4: not done below target")
local newly = Engine.Refresh(ldb, CHAR_A, countsOf({ CLOTH, 5 }), 3001)
check(#newly == 1 and newly[1] == latched, "E4: Refresh reports the row it latched")
check(latched.done == true and latched.doneAt == 3001, "E4: Refresh latches done at target")

-- the module's most important rule: bags drop, the latch holds
local again = Engine.Refresh(ldb, CHAR_A, countsOf({ CLOTH, 2 }), 3002)
check(#again == 0, "E4: dropping below target latches nothing new")
check(latched.done == true, "E4: done STAYS done when the bags drop")
local ev = Engine.Evaluate(latched, countsOf({ CLOTH, 2 }))
check(ev.done == true and ev.actionable == false, "E4: a latched row is never actionable")
check(ev.remaining == 3, "E4: Evaluate still reports the gap honestly")

-- re-adding the SAME target does not undo the latch
local same = add(ldb, CHAR_A, RAW .. " 5", countsOf({ CLOTH, 2 }), 3003)
check(same.action == "unchanged", "E4: re-adding the same target changes nothing")
check(latched.done == true, "E4: re-adding the same target keeps the latch")

-- an explicit RAISED target above what is owned re-arms the row
local raised = add(ldb, CHAR_A, RAW .. " 20", countsOf({ CLOTH, 2 }), 3004)
check(raised.action == "updated", "E4: raising the target updates the row")
check(raised.rearmed == true, "E4: raising above owned re-arms the latch")
check(latched.done == false and latched.doneAt == nil, "E4: the re-armed row is open again")
check(latched.target == 20, "E4: the target is the raised one")

-- raising to a target that is still satisfied does NOT re-arm
Engine.Refresh(ldb, CHAR_A, countsOf({ CLOTH, 25 }), 3005)
check(latched.done == true, "E4: latch re-set at 25")
local lowerButOwned = add(ldb, CHAR_A, RAW .. " 10", countsOf({ CLOTH, 25 }), 3006)
check(lowerButOwned.rearmed == nil, "E4: lowering the target does not re-arm")
check(latched.done == true, "E4: a satisfied row stays latched")
check(lowerButOwned.notice ~= nil, "E4: a satisfied add carries the chat notice")

-- Refresh never touches restock or notes
local lrd = Engine.NewDB()
local rest = add(lrd, CHAR_A, "restock 5 Linen Cloth", countsOf({ CLOTH, 9 }), 3100).entry
local noted = add(lrd, CHAR_A, "some note", countsOf({ CLOTH, 9 }), 3101).entry
Engine.Refresh(lrd, CHAR_A, countsOf({ CLOTH, 9 }), 3102)
check(rest.done == nil, "E4: Refresh never stores a done flag on a restock")
check(noted.done == false, "E4: Refresh never touches a note's manual check")

-- ── E5: restock is stateless ────────────────────────────────────────────────
local sdb = Engine.NewDB()
local short = add(sdb, CHAR_A, "restock 10 " .. RAW, {}, 4000).entry
check(short.done == nil, "E5: a restock row has no stored done")
local evShort = Engine.Evaluate(short, countsOf({ CLOTH, 4 }))
check(evShort.shortfall == 6 and evShort.remaining == 6, "E5: shortfall is target - owned")
check(evShort.actionable == true, "E5: a shortfall is actionable")
check(evShort.done == false, "E5: derived done is false while short")
local evDone = Engine.Evaluate(short, countsOf({ CLOTH, 10 }))
check(evDone.shortfall == 0 and evDone.done == true, "E5: restock satisfied derives done (not stored)")
check(evDone.actionable == false, "E5: a satisfied restock is not actionable")
check(short.done == nil, "E5: Evaluate did not mutate the restock row")
local evOver = Engine.Evaluate(short, countsOf({ CLOTH, 15 }))
check(evOver.shortfall == 0, "E5: over-target clamps the shortfall to 0")

-- ── E6: adding an already-satisfied oneoff ──────────────────────────────────
local adb = Engine.NewDB()
local satisfied = add(adb, CHAR_A, RAW .. " 5", countsOf({ CLOTH, 20 }), 5000)
check(satisfied.action == "added", "E6: an already-satisfied oneoff is still added")
check(satisfied.latched == true, "E6: it is added latched")
check(satisfied.entry.done == true and satisfied.entry.doneAt == 5000, "E6: added done")
check(type(satisfied.notice) == "string" and satisfied.notice:find("already have 20/5", 1, true) ~= nil,
  "E6: it carries a chat notice naming the owned/target")
check(Engine.ActionableCount(adb, CHAR_A, countsOf({ CLOTH, 20 })) == 0,
  "E6: a done row is not actionable")
check(Engine.ActionableCount(adb, CHAR_A, countsOf({})) == 0,
  "E6: an already-done row is not actionable even when the bags are empty")

-- an unresolved typed name can never be satisfied (owned reads 0)
local udb = Engine.NewDB()
local unresolved = add(udb, CHAR_A, "Linen Cloth 1", countsOf({ CLOTH, 99 }), 5100)
check(unresolved.entry.done == false and unresolved.notice == nil,
  "E6: an unresolved typed name is never added done")

-- ── E7: Clear Done ──────────────────────────────────────────────────────────
local cdb = Engine.NewDB()
local c7 = countsOf({ 101, 1 }, { 102, 1 }, { 103, 1 }, { 104, 1 }, { 105, 1 })
local acctDone = add(cdb, CHAR_A, linkOf(101, "Cloth A") .. " 1", c7, 6000).entry
local acctOpen = add(cdb, CHAR_A, linkOf(102, "Cloth B") .. " 5", c7, 6001).entry
local acctNote = add(cdb, CHAR_A, "done note", {}, 6002).entry
Engine.SetNoteDone(cdb, acctNote.id, true, 6003)
local openNote = add(cdb, CHAR_A, "open note", {}, 6004).entry
local restockRow = add(cdb, CHAR_A, "restock 5 " .. linkOf(103, "Cloth C"), c7, 6005).entry
local charDone = Engine.Add(cdb, CHAR_A, {
  kind = "oneoff", scope = "char", itemID = 104, name = "Cloth D", target = 1,
}, c7, 6006).entry
local otherCharDone = Engine.Add(cdb, CHAR_B, {
  kind = "oneoff", scope = "char", itemID = 105, name = "Cloth E", target = 1,
}, c7, 6007).entry

check(acctDone.done == true, "E7: setup — account oneoff latched")
check(charDone.done == true, "E7: setup — char oneoff latched")
check(otherCharDone.done == true, "E7: setup — other char row latched")
check(#cdb.account.entries == 4, "E7: setup — four account rows (three entries + one note)")
check(#cdb.chars[CHAR_B].entries == 1, "E7: setup — CHAR_B holds its own oneoff")

local removed = Engine.ClearDone(cdb, CHAR_A)
check(removed == 3, "E7: Clear Done removes the done account + this char's rows (got " .. tostring(removed) .. ")")
check(Engine.Find(cdb, acctDone.id) == nil, "E7: the done account oneoff is gone")
check(Engine.Find(cdb, acctNote.id) == nil, "E7: the checked account note is gone")
check(Engine.Find(cdb, charDone.id) == nil, "E7: the done char oneoff is gone")
check(Engine.Find(cdb, acctOpen.id) ~= nil, "E7: an open oneoff survives")
check(Engine.Find(cdb, openNote.id) ~= nil, "E7: an unchecked note survives")
check(Engine.Find(cdb, restockRow.id) ~= nil, "E7: a restock row is never removed by Clear Done")
check(Engine.Find(cdb, otherCharDone.id) ~= nil, "E7: another character's char partition is untouched")
check(#cdb.account.entries == 2 and #cdb.chars[CHAR_A].entries == 1,
  "E7: exactly the open rows are left in each partition")
check(Engine.ClearDone(Engine.NewDB(), CHAR_A) == 0, "E7: Clear Done on an empty db removes nothing")

-- ── E8: counting ────────────────────────────────────────────────────────────
check(Engine.StackOwned({ itemID = CLOTH, count = 20 }) == 20, "E8: a normal stack counts its count")
check(Engine.StackOwned({ itemID = OIL, count = 1, charges = 5 }) == 1, "E8: a 5-charge oil is ONE item")
check(Engine.StackOwned({ itemID = OIL, count = 5, charges = 5 }) == 1,
  "E8: charges are never summed into the quantity, whatever count says")
check(Engine.StackOwned({ itemID = CLOTH, count = 0 }) == 0, "E8: an explicit zero count counts zero")
check(Engine.StackOwned({ itemID = CLOTH }) == 1, "E8: a stack with no count counts one")

local counts = Engine.BuildCounts({
  { itemID = CLOTH, count = 20 },
  { itemID = CLOTH, count = 7 },
  { itemID = OIL, count = 1, charges = 5 },
})
check(counts[CLOTH] == 27, "E8: stacks of the same item sum")
check(counts[OIL] == 1, "E8: charged stacks sum as one each")

local absdb = Engine.NewDB()
local absRow = add(absdb, CHAR_A, RAW .. " 20", counts, 7000).entry
local absEv = Engine.Evaluate(absRow, counts)
check(absEv.owned == 27, "E8: owned is the bag total")
check(absEv.remaining == 0, "E8: the target is absolute — 20 needed, 27 owned, nothing left")

-- ── E9: typed-name resolution ───────────────────────────────────────────────
local ndb = Engine.NewDB()
check(Engine.Learn(ndb, "  Linen   Cloth ", CLOTH) == true, "E9: Learn accepts a messy name")
check(Engine.LookupName(ndb, "linen cloth") == CLOTH, "E9: LookupName folds case and spaces")
check(Engine.LookupName(ndb, "mystery thing") == nil, "E9: unknown names read nil")
check(Engine.Learn(ndb, "bad", "not a number") == false, "E9: Learn rejects a non-numeric id")

-- a learned name resolves the next add (dedupe promotes the typed row)
local pdb = Engine.NewDB()
local typedRow = add(pdb, CHAR_A, "Linen Cloth 5", {}, 8000).entry
check(typedRow.itemID == nil, "E9: typed row unresolved before resolution")
Engine.Learn(pdb, "Linen Cloth", CLOTH)
local resolved = add(pdb, CHAR_A, "linen cloth 7", countsOf({ CLOTH, 7 }), 8001)
check(resolved.entry == typedRow, "E9: the cached name dedupes onto the typed row")
check(typedRow.itemID == CLOTH, "E9: the cached name promotes the row to an itemID")
check(typedRow.target == 7, "E9: and the target updates")

-- the adapter's bag-scan name match resolves unresolved rows in bulk
local mdb = Engine.NewDB()
local bar = add(mdb, CHAR_A, "Copper Bar 4", {}, 8100).entry
local barRestock = add(mdb, CHAR_A, "restock 2 Copper Bar", {}, 8101).entry
local other = add(mdb, CHAR_A, "Ghost Item 1", {}, 8102).entry
local promoted = Engine.ResolveNames(mdb, CHAR_A, { ["copper bar"] = 2840 })
check(promoted == 2, "E9: ResolveNames promotes every unresolved row it has a match for (got " .. tostring(promoted) .. ")")
check(bar.itemID == 2840 and barRestock.itemID == 2840, "E9: both rows promoted")
check(other.itemID == nil, "E9: a row with no match stays unresolved")
check(mdb.account.nameCache["copper bar"] == 2840, "E9: the match is learned")
check(Engine.ResolveNames(mdb, CHAR_A, { ["copper bar"] = 2840 }) == 0, "E9: a second pass promotes nothing")

-- Promote carries the client's name/link back onto the row and learns it
local xdb = Engine.NewDB()
local xrow = add(xdb, CHAR_A, "Copper Bar 3", {}, 8200).entry
check(Engine.Promote(xdb, xrow, 2840, "Copper Bar", "|Hitem:2840|h[Copper Bar]|h") == true,
  "E9: Promote reports a change")
check(xrow.itemID == 2840, "E9: Promote sets the itemID")
check(xrow.link == "|Hitem:2840|h[Copper Bar]|h", "E9: Promote fills the link")
check(Engine.Promote(xdb, xrow, 2840) == false, "E9: Promote on an already-resolved row is a no-op")

-- ── E10: row order, Evaluate numbers, ActionableCount ───────────────────────
local odb = Engine.NewDB()
local c10 = countsOf({ 201, 4 }, { 202, 9 }, { 203, 4 }, { 204, 1 })
local restShort = add(odb, CHAR_A, "restock 10 " .. linkOf(201, "Restock Short"), c10, 9000).entry
local offOpen = add(odb, CHAR_A, linkOf(203, "Oneoff Open") .. " 5", c10, 9001).entry
local noteOpen = add(odb, CHAR_A, "open note", {}, 9002).entry
local offDone = add(odb, CHAR_A, linkOf(204, "Oneoff Done") .. " 1", c10, 9003).entry
local noteChecked = add(odb, CHAR_A, "checked note", {}, 9004).entry
Engine.SetNoteDone(odb, noteChecked.id, true)
local restSatisfied = add(odb, CHAR_A, "restock 3 " .. linkOf(202, "Restock Full"), c10, 9005).entry

local rows = Engine.Rows(odb, CHAR_A, c10)
check(#rows == 6, "E10: Rows returns the account rows and this character's rows")
check(rows[1].id == restShort.id, "E10: a restock shortfall ranks first")
check(rows[2].id == offOpen.id, "E10: an open oneoff ranks next")
check(rows[3].id == noteOpen.id, "E10: an unchecked note ranks next")
-- the last three are the dimmed rank, in add order
check(rows[4].id == offDone.id, "E10: dimmed rank keeps add order (oneoff done)")
check(rows[5].id == noteChecked.id, "E10: dimmed rank keeps add order (note checked)")
check(rows[6].id == restSatisfied.id, "E10: a satisfied restock is dimmed, not actionable")
check(rows[1].partition == "char" and rows[2].partition == "account", "E10: rows carry their partition")
check(rows[1].shortfall == 6, "E10: the shortfall row carries its shortfall")
check(rows[2].remaining == 1, "E10: the oneoff row carries its remaining (4 owned, 5 target)")
check(rows[3].actionable == true and rows[3].done == false, "E10: an open note is actionable")
check(rows[6].done == true and rows[6].actionable == false, "E10: a satisfied restock reads done, not actionable")
check(Engine.ActionableCount(odb, CHAR_A, c10) == 3, "E10: three rows are actionable")
check(Engine.ActionableCount(odb, CHAR_B, c10) == 2, "E10: another character sees only the account rows")

-- ── E11: validation + the note manual check ─────────────────────────────────
local vdb = Engine.NewDB()
local bad, badErr = Engine.Add(vdb, CHAR_A, { kind = "nonsense" }, {}, 1)
check(bad == nil and type(badErr) == "string", "E11: an unknown kind is rejected")
local noText, noTextErr = Engine.Add(vdb, CHAR_A, { kind = "note", text = "   " }, {}, 1)
check(noText == nil and noTextErr == "empty note", "E11: an empty note is rejected")
local noTarget, noTargetErr = Engine.Add(vdb, CHAR_A, { kind = "oneoff", name = "X", target = 0 }, {}, 1)
check(noTarget == nil and noTargetErr == "target must be at least 1", "E11: a zero target is rejected")

local n1 = add(vdb, CHAR_A, "buy potions", {}, 9500)
local n2 = add(vdb, CHAR_A, "  buy potions  ", {}, 9501)
check(n2.action == "unchanged" and n2.entry == n1.entry, "E11: an identical note dedupes")
check(#vdb.account.entries == 1, "E11: still one note row")

check(Engine.SetNoteDone(vdb, n1.entry.id, true, 9502) == true, "E11: a note can be checked by hand")
check(n1.entry.done == true and n1.entry.doneAt == 9502, "E11: the manual check is stamped")
check(Engine.SetNoteDone(vdb, n1.entry.id, true, 9503) == false, "E11: checking an already-checked note is a no-op")
check(Engine.Evaluate(n1.entry, {}).actionable == false, "E11: a checked note is not actionable")
check(Engine.SetNoteDone(vdb, n1.entry.id, false, 9504) == true and n1.entry.done == false,
  "E11: a note can be unchecked")
check(Engine.SetNoteDone(vdb, "tl_999", true) == false, "E11: an unknown id is a no-op")
local oneoffId = add(vdb, CHAR_A, RAW .. " 1", {}, 9505).entry.id
check(Engine.SetNoteDone(vdb, oneoffId, false) == false, "E11: the manual check never touches a oneoff latch")

-- Remove works from either partition
local rdb2 = Engine.NewDB()
local accRow = add(rdb2, CHAR_A, RAW .. " 1", {}, 9600).entry
local chRow = add(rdb2, CHAR_A, "restock 1 Linen Cloth", {}, 9601).entry
check(Engine.Remove(rdb2, accRow.id) == accRow, "E11: Remove pulls an account row")
check(Engine.Remove(rdb2, chRow.id) == chRow, "E11: Remove pulls a char row")
check(Engine.Remove(rdb2, "tl_999") == nil, "E11: Remove on an unknown id returns nil")
check(#rdb2.account.entries == 0 and #rdb2.chars[CHAR_A].entries == 0, "E11: both partitions are empty")

-- settings
local sdb2 = Engine.NewDB()
check(Engine.AutoPopup(sdb2) == true, "E11: autoPopup defaults on")
check(Engine.SetAutoPopup(sdb2, false) == false, "E11: SetAutoPopup(false) sticks")
check(Engine.AutoPopup(sdb2) == false, "E11: autoPopup reads back off")
check(Engine.SetAutoPopup(sdb2, true) == true, "E11: SetAutoPopup(true) turns it back on")

-- ── E13: SetTarget ──────────────────────────────────────────────────────────
local tdb2 = Engine.NewDB()
local restEdit = add(tdb2, CHAR_A, "restock 10 " .. RAW, {}, 9700).entry
local edited = Engine.SetTarget(tdb2, restEdit.id, 4, countsOf({ CLOTH, 4 }), 9701)
check(edited == restEdit and restEdit.target == 4, "E13: a restock target edit lands")
check(Engine.Evaluate(restEdit, countsOf({ CLOTH, 4 })).shortfall == 0,
  "E13: the edited restock recalculates from the counts (stateless)")
check(restEdit.done == nil, "E13: a restock target edit never stores a done flag")

local oneoffEdit = add(tdb2, CHAR_A, linkOf(2840, "Copper Bar") .. " 3", {}, 9702).entry
check(Engine.SetTarget(tdb2, oneoffEdit.id, 5, countsOf({ 2840, 5 }), 9703) == oneoffEdit,
  "E13: a oneoff target edit that is already covered latches it")
check(oneoffEdit.done == true and oneoffEdit.doneAt == 9703, "E13: the covered oneoff is done")
Engine.SetTarget(tdb2, oneoffEdit.id, 9, countsOf({ 2840, 5 }), 9704)
check(oneoffEdit.done == false and oneoffEdit.doneAt == nil,
  "E13: raising a latched oneoff above what is owned re-arms it")

-- E13 (F1 pin — Ruth's audit t_ba924e04): SetTarget with the SAME target must
-- not re-arm a latched oneoff, exactly like Add with the same target. RED on
-- base 4ca1560: SetTarget re-armed on `target > owned` alone.
local f1db = Engine.NewDB()
local latchFix = add(f1db, CHAR_A, linkOf(2840, "Copper Bar") .. " 5", countsOf({ 2840, 5 }), 9710).entry
check(latchFix.done == true and latchFix.doneAt == 9710, "E13: a oneoff added at its target latches (F1 setup)")
Engine.Refresh(f1db, CHAR_A, countsOf({ 2840, 2 }), 9711)
check(latchFix.done == true and latchFix.doneAt == 9710, "E13: the latch holds when the bags drop")
local sameAdd = add(f1db, CHAR_A, linkOf(2840, "Copper Bar") .. " 5", countsOf({ 2840, 2 }), 9712)
check(sameAdd.action == "unchanged" and sameAdd.rearmed == nil and latchFix.done == true
  and latchFix.doneAt == 9710, "E13: Add with the same target still holds the latch (control)")
local sameEdit2 = Engine.SetTarget(f1db, latchFix.id, 5, countsOf({ 2840, 2 }), 9713)
check(sameEdit2 == latchFix and latchFix.target == 5, "E13: an unchanged SetTarget still returns the entry")
check(latchFix.done == true and latchFix.doneAt == 9710,
  "E13: SetTarget with the SAME target does not re-arm a latched oneoff")
Engine.SetTarget(f1db, latchFix.id, 9, countsOf({ 2840, 2 }), 9714)
check(latchFix.done == false and latchFix.doneAt == nil and latchFix.target == 9,
  "E13: a real target raise still re-arms the latched oneoff")
-- control: Add re-arms when the target really changes to a value above owned
local f1b = Engine.NewDB()
local addRearm = add(f1b, CHAR_A, linkOf(2840, "Copper Bar") .. " 5", countsOf({ 2840, 5 }), 9720).entry
check(addRearm.done == true, "E13: the Add control row latches (F1 setup)")
local raised = add(f1b, CHAR_A, linkOf(2840, "Copper Bar") .. " 20", countsOf({ 2840, 2 }), 9721)
check(raised.rearmed == true and addRearm.target == 20 and addRearm.done == false and addRearm.doneAt == nil,
  "E13: Add re-arms on a real target raise (control, unchanged)")

-- B4-37: lowering a latched oneoff when owned < newTarget must NOT re-arm (both Add and SetTarget)
local lowDb = Engine.NewDB()
local lowEntry = add(lowDb, CHAR_A, linkOf(2840, "Copper Bar") .. " 10", countsOf({ 2840, 10 }), 9730).entry
check(lowEntry.done == true and lowEntry.doneAt == 9730, "B4-37 setup: latched at 10")
local lowAdd = add(lowDb, CHAR_A, linkOf(2840, "Copper Bar") .. " 6", countsOf({ 2840, 2 }), 9731)
check(lowAdd.rearmed == nil and lowEntry.target == 6 and lowEntry.done == true and lowEntry.doneAt == 9730,
  "B4-37: Add lowering target (owned < newTarget) does not re-arm a latched oneoff")
Engine.SetTarget(lowDb, lowEntry.id, 4, countsOf({ 2840, 1 }), 9732)
check(lowEntry.target == 4 and lowEntry.done == true and lowEntry.doneAt == 9730,
  "B4-37: SetTarget lowering target (owned < newTarget) does not re-arm a latched oneoff")

-- B4-39: Engine.Ensure rejects NaN / non-finite nextId and compacts non-table entries
local corruptDb = {
  nextId = 0 / 0,
  account = { entries = { "bad", { id = "tl_7", kind = "note", text = "ok", done = false }, 42 } },
  chars = { [CHAR_A] = { entries = { true, { id = "tl_12", kind = "note", text = "ch", done = false } } } },
}
Engine.Ensure(corruptDb)
check(corruptDb.nextId == 12, "B4-39: NaN nextId resets to max surviving seq (got " .. tostring(corruptDb.nextId) .. ")")
check(#corruptDb.account.entries == 1 and corruptDb.account.entries[1].id == "tl_7",
  "B4-39: non-table entries compacted from account.entries")
check(#corruptDb.chars[CHAR_A].entries == 1 and corruptDb.chars[CHAR_A].entries[1].id == "tl_12",
  "B4-39: non-table entries compacted from chars[k].entries")
local hugeDb = { nextId = math.huge, account = { entries = {} }, chars = {} }
Engine.Ensure(hugeDb)
check(hugeDb.nextId == 0, "B4-39: +huge nextId resets to 0")
local hugeSeqDb = {
  nextId = 0,
  account = { entries = { { id = "tl_" .. string.rep("9", 400), kind = "note", text = "ovf", done = false } } },
  chars = {},
}
Engine.Ensure(hugeSeqDb)
check(hugeSeqDb.nextId == 0, "H-15: overflowing entry id sequence (math.huge) is ignored")

-- B4-38: engine clock fallback returns 0 when time and os are absent
do
  local savedTime, savedOs = rawget(_G, "time"), rawget(_G, "os")
  rawset(_G, "time", nil)
  rawset(_G, "os", nil)
  local noClockDb = Engine.NewDB()
  local r0 = Engine.Add(noClockDb, CHAR_A, { kind = "note", text = "clockless" }, {})
  rawset(_G, "time", savedTime)
  rawset(_G, "os", savedOs)
  check(r0 and r0.entry.addedAt == 0, "B4-38: Engine clock fallback returns 0 without time/os")
end

local noteRow = add(tdb2, CHAR_A, "just a note", {}, 9705).entry
local noteEdit, noteEditErr = Engine.SetTarget(tdb2, noteRow.id, 2, {}, 9706)
check(noteEdit == nil and noteEditErr == "notes have no target", "E13: notes have no target")
local missingEdit, missingErr = Engine.SetTarget(tdb2, "tl_999", 2, {}, 9707)
check(missingEdit == nil and missingErr == "no such entry", "E13: an unknown id is rejected")
local zeroEdit, zeroErr = Engine.SetTarget(tdb2, restEdit.id, 0, {}, 9708)
check(zeroEdit == nil and zeroErr == "target must be at least 1", "E13: a zero target is rejected")
check(restEdit.target == 4, "E13: a rejected edit leaves the target alone")

-- ── E12: zero WoW globals ───────────────────────────────────────────────────
-- Both files loaded under a bare stdlib environment (no WoW globals at all —
-- a missing global is nil, so any client read would raise here).
local _, ST = H.Load(root, { sandbox = true })
local sdb3 = ST.Engine.NewDB()
local parsed = assert(ST.Parse.Parse(RAW .. " 3"))
local added = assert(ST.Engine.Add(sdb3, CHAR_A, parsed, ST.Engine.BuildCounts({ { itemID = CLOTH, count = 3 } }), 1))
check(added.entry.done == true, "E12: the engine latches under a bare stdlib environment")
check(#ST.Engine.Rows(sdb3, CHAR_A, ST.Engine.BuildCounts({})) == 1, "E12: Rows runs with no client globals")
local st = ST.Trigger.New()
check(ST.Trigger.Update(st, { resting = true, zone = "Duskwood", actionable = 1, now = 10 }) == "show",
  "E12: the trigger machine runs with no client globals")

if failed == 0 then
  print(("townlist_engine_spec: ok (%d checks)"):format(checks))
else
  print(("townlist_engine_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
