-- touchstone_inactive_set_carveout_spec.lua — the inactive-set carve-out (Phase 1).
--
-- Jeremy's ruling, Dec 24 2026, 22:24 ET. The owner's priest Mightie (L28)
-- hovering Violet Sorcerer's Sandals against the equipped Glinteye Slippers
-- read "Can't judge — cannot classify: Violet Sorcerer's Vestments (0/5)":
-- the set header carries digits and matches no structural or stat clause, the
-- piece names under it were digit-free chrome (already ignored), and the
-- "(k) Set: …" lines are suppressive BY DESIGN (AC-E8; no set API on this
-- client) — so teaching the header alone would not unlock the pair.
--
-- The carve-out (v1, deliberately narrow): a set block on the CANDIDATE side
-- is inert chrome — header line, piece names and "(k) Set: …" lines all
-- recorded as ignored (disclosed, never classified) — ONLY when BOTH hold:
--   (1) the candidate's own set header reads (0/M) (zero equipped; wearing one
--       piece reaches at most 1/M and no bonus starts below 2) AND the worn
--       item being replaced provably is not a piece of that set; and
--   (2) the WORN side carries no set block at all.
-- Everything else keeps today's answer: candidate (1/M)+ refuses; any set
-- block on the worn side refuses; a "Set:" line outside a qualified block
-- still suppresses (AC-E8 untouched); a missing/malformed header refuses; an
-- unreadable worn side refuses. Bonus lines are only ignored AS PART of a
-- qualified block — there is no global "(k) Set:" structural clause.
--
-- Run from the repo root:  lua5.1 tests/touchstone_inactive_set_carveout_spec.lua

local here = (arg and arg[0] or "tests/touchstone_inactive_set_carveout_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

_G.UnitLevel = function() return 28 end
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
local A = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
_G.Arbitration = A

-- The owner's screenshot pair (L28 priest). The set block is the shape the
-- client prints: header with the equipped count, the set's piece names, then
-- the tier lines. Tiers (2) and (3) are stat-shaped, (4) and (5) are effects —
-- the carve-out ignores the whole block because it is provably INACTIVE (0/5).
local SANDALS = {
  "Violet Sorcerer's Sandals",
  "Cloth",
  "23 Armor",
  "+5 Intellect",
  "+4 Spirit",
  "Violet Sorcerer's Vestments (0/5)",
  "Violet Sorcerer's Collar",
  "Violet Sorcerer's Mantle",
  "Violet Sorcerer's Robes",
  "Violet Sorcerer's Leggings",
  "(2) Set: +5 Shadow Resistance",
  "(3) Set: +10 Intellect",
  "(4) Set: Restores 40 mana over 10 sec.",
  "(5) Set: Increases healing done by up to 30.",
}
local SLIPPERS = {
  "Glinteye Slippers",
  "Cloth",
  "20 Armor",
  "+3 Intellect",
  "+2 Spirit",
}
local SP = { class = "PRIEST", weightsKey = "holy", context = "dungeon", level = 28 }

local function copy(t) local o = {} for i = 1, #t do o[i] = t[i] end return o end
local function withHeader(base, header)
  local c = copy(base)
  for i, l in ipairs(c) do
    if type(l) == "string" and l:find("(0/5)", 1, true) ~= nil then
      c[i] = header
      break
    end
  end
  return c
end
local function carve(cand, worn)
  if type(V.setBlockCarveOut) ~= "function" then return nil end
  return V.setBlockCarveOut(cand, worn)
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. THE PAIR-LEVEL QUALIFICATION (Verdict.setBlockCarveOut)
-- ═══════════════════════════════════════════════════════════════════════════════
check(type(V.setBlockCarveOut) == "function", "A0. Verdict.setBlockCarveOut exists")
do
  local q = carve(SANDALS, SLIPPERS)
  check(q ~= nil and q.name == "violet sorcerer's vestments" and q.size == 5,
    "A1. the (0/5) candidate block against a non-set worn side qualifies (got "
      .. tostring(q and q.name) .. ")")
  check(carve(SLIPPERS, SANDALS) == nil,
    "A2. the same pair REVERSED does not qualify — the worn side carries the set block (v1 out of scope)")
  check(carve(withHeader(SANDALS, "Violet Sorcerer's Vestments (1/5)"), SLIPPERS) ~= nil,
    "A3. candidate at (1/5) now qualifies — Phase 2B prices crossing tier (2) "
      .. "(a named-not-priced resistance, judged on stats and disclosed in the partial-read note)")
  check(carve(withHeader(SANDALS, "Violet Sorcerer's Vestments (2/5)"), SLIPPERS) ~= nil,
    "A4. candidate at (2/5) now qualifies — Phase 2B prices crossing tiers (2) and (3)")
  check(carve(withHeader(SANDALS, "Violet Sorcerer's Vestments (0)"), SLIPPERS) == nil,
    "A5. a malformed header (no /M) does not qualify")
  check(carve(withHeader(SANDALS, "Violet Sorcerer's Vestments (x/5)"), SLIPPERS) == nil,
    "A6. a malformed header (non-numeric count) does not qualify")
  local wornSet = copy(SLIPPERS)
  wornSet[#wornSet + 1] = "Glinteye Raiment (1/5)"
  wornSet[#wornSet + 1] = "Glinteye Boots"
  wornSet[#wornSet + 1] = "(2) Set: +5 Intellect"
  check(carve(SANDALS, wornSet) == nil,
    "A7. a worn side carrying ANY set block does not qualify")
  check(carve(SANDALS, { "Violet Sorcerer's Robes", "Cloth", "20 Armor", "+3 Intellect" }) == nil,
    "A8. a worn item that IS one of the candidate set's pieces does not qualify")
  check(carve(SANDALS, nil) == nil, "A9. an unreadable worn side (nil) does not qualify")
  check(carve(SANDALS, {}) == nil, "A10. an empty worn side does not qualify")
  local two = copy(SANDALS)
  two[#two + 1] = "Other Raiment (0/3)"
  two[#two + 1] = "Other Piece"
  check(carve(two, SLIPPERS) == nil, "A11. two set headers on the candidate do not qualify")
  check(carve({ "Plain A", "Cloth", "20 Armor", "+3 Intellect" },
    { "Plain B", "Cloth", "21 Armor", "+2 Intellect" }) == nil,
    "A12. an ordinary non-set pair does not qualify")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. THE SCREENSHOT PAIR JUDGES ON ITS OWN STATS (the defect, fixed)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local v, r, d = V.evaluate(SANDALS, SLIPPERS, SP, nil, "Feet")
  check(v ~= "UNKNOWN",
    "B1. the screenshot pair is judged, not refused (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
  check(type(r) == "string" and not r:find("cannot classify", 1, true),
    "B2. the reason no longer names the set header (got " .. tostring(r) .. ")")
  check(v == "UPGRADE" and r == "decided by Intellect [Holy]",
    "B3. the verdict is the one the pair's own stats decide (got " .. tostring(v) .. " | " .. tostring(r) .. ")")
  -- TEETH: the same item with the whole set block removed lands on the same
  -- verdict — the block is inert chrome, nothing priced, nothing lost.
  local bare = { "Violet Sorcerer's Sandals", "Cloth", "23 Armor", "+5 Intellect", "+4 Spirit" }
  local vb, rb = V.evaluate(bare, SLIPPERS, SP, nil, "Feet")
  check(vb == v and rb == r,
    "B4. TEETH: the block-less twin lands on the same verdict (" .. tostring(vb) .. " | " .. tostring(rb) .. ")")
  -- And the refused reversal proves the asymmetry is the worn-side rule, not a
  -- general relaxation.
  local vrev, rrev = V.evaluate(SLIPPERS, SANDALS, SP, nil, "Feet")
  check(vrev == "UNKNOWN" and type(rrev) == "string"
    and rrev:find("cannot classify: Violet Sorcerer's Vestments (0/5)", 1, true) ~= nil,
    "B5. reversed (set piece worn) stays refused naming the header (got " .. tostring(vrev) .. " | " .. tostring(rrev) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. NEGATIVE PINS — everything else keeps today's answer
-- ═══════════════════════════════════════════════════════════════════════════════
local function refused(label, cand, worn, needle)
  local v, r = V.evaluate(cand, worn, SP, nil, "Feet")
  check(v == "UNKNOWN" and type(r) == "string" and r:find(needle, 1, true) ~= nil,
    label .. " (got " .. tostring(v) .. " | " .. tostring(r) .. ")")
end

-- SUPERSEDED (Phase 2B, Dec 25 2026): a candidate at (1/5) crosses tier (2)
-- ("+5 Shadow Resistance" — named, not priced) and a candidate at (2/5)
-- crosses tiers (2) and (3) ("+10 Intellect" — priced). Both now JUDGE: the
-- priced tier folds into the candidate's stats, the named one is disclosed in
-- the partial-read note. The old pins demanded "cannot classify: <header>".
do
  local v1, r1 = V.evaluate(withHeader(SANDALS, "Violet Sorcerer's Vestments (1/5)"), SLIPPERS, SP, nil, "Feet")
  check(v1 == "UPGRADE" and r1 == "decided by Intellect [Holy]",
    "C1. candidate (1/5) judges on stats — crossing tier (2) is named-not-priced (got "
      .. tostring(v1) .. " | " .. tostring(r1) .. ")")
  local v2, r2, d2 = V.evaluate(withHeader(SANDALS, "Violet Sorcerer's Vestments (2/5)"), SLIPPERS, SP, nil, "Feet")
  check(v2 == "UPGRADE" and r2 == "decided by Intellect [Holy]",
    "C2. candidate (2/5) judges — crossing tier (3) prices +10 Intellect (got "
      .. tostring(v2) .. " | " .. tostring(r2) .. ")")
  check(type(d2) == "table" and type(d2.setBonus) == "table"
    and d2.setBonus.tier == 3 and d2.setBonus.direction == "gained"
    and d2.setBonus.statText == "+10 Int" and d2.setBonus.tipped == false
    and d2.setBonus.fromCount == 0 and d2.setBonus.toCount == 3,
    "C2b. the priced tier rides d.setBonus (not tipped: the verdict is unchanged)")
end
do
  local wornSet = copy(SLIPPERS)
  wornSet[#wornSet + 1] = "Glinteye Raiment (1/5)"
  wornSet[#wornSet + 1] = "Glinteye Boots"
  wornSet[#wornSet + 1] = "(2) Set: +5 Intellect"
  refused("C3. worn side with any set block refuses (even with a (0/5) candidate)",
    SANDALS, wornSet, "cannot classify: Violet Sorcerer's Vestments (0/5)")
end
refused("C4. a 'Set:' line with no qualified header still suppresses (AC-E8)",
  { "Plain Boots", "Cloth", "20 Armor", "+3 Intellect", "(2) Set: +5 Intellect" }, SLIPPERS,
  "cannot classify: (2) Set: +5 Intellect")
check(V.reconciliationSafe ~= nil and V.reconciliationSafe("Set: +5 Spirit") == false
    and V.reconciliationSafe("Set: +10 Intellect") == false,
  "C5. AC-E8 untouched: a bare 'Set:' line is still never explainable by the API read (the carve-out does not rewrite the rule)")
refused("C6. a malformed header (no /M) refuses",
  withHeader(SANDALS, "Violet Sorcerer's Vestments (0)"), SLIPPERS,
  "cannot classify: Violet Sorcerer's Vestments (0)")
refused("C7. a malformed header (non-numeric count) refuses",
  withHeader(SANDALS, "Violet Sorcerer's Vestments (x/5)"), SLIPPERS,
  "cannot classify: Violet Sorcerer's Vestments (x/5)")
refused("C8. an unreadable worn side (nil) refuses", SANDALS, nil,
  "cannot classify: Violet Sorcerer's Vestments (0/5)")
refused("C9. an empty worn side refuses", SANDALS, {},
  "cannot classify: Violet Sorcerer's Vestments (0/5)")
refused("C10. a worn item that is a piece of the candidate set refuses",
  SANDALS, { "Violet Sorcerer's Robes", "Cloth", "20 Armor", "+3 Intellect" },
  "cannot classify: Violet Sorcerer's Vestments (0/5)")

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. DISCLOSURE — the ignored block is named, never silently dropped
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local ign = V.ignoredLines(SANDALS, SLIPPERS)
  local seen = {}
  for _, l in ipairs(ign or {}) do seen[l] = true end
  check(seen["Violet Sorcerer's Vestments (0/5)"] == true, "D1. the header is disclosed as ignored")
  check(seen["Violet Sorcerer's Collar"] == true, "D2. the piece names are disclosed as ignored")
  check(seen["(3) Set: +10 Intellect"] == true, "D3. the tier lines are disclosed as ignored")
  check(seen["(5) Set: Increases healing done by up to 30."] == true,
    "D4. even an effect tier line is ignored WITH the inactive block (it cannot activate at 0/5)")
  check(seen["+5 Intellect"] == nil and seen["23 Armor"] == nil,
    "D5. the item's OWN stat lines are not disclosed as ignored")
  local note = V.partialNote(ign, nil)
  check(type(note) == "string" and note:find("Violet Sorcerer's Vestments (0/5)", 1, true) ~= nil,
    "D6. the partial-read note names the ignored set block (got " .. tostring(note) .. ")")
  -- The carve is what makes statTable read the block as chrome: without the
  -- qualified descriptor the same call still reports the header as unplaced.
  local _, noteNoCarve = V.statTable(SANDALS, "candidate")
  check(noteNoCarve == "Violet Sorcerer's Vestments (0/5)",
    "D7. statTable without the qualified descriptor leaves the header unplaced (got "
      .. tostring(noteNoCarve) .. ")")
  local q = carve(SANDALS, SLIPPERS)
  local st, noteCarve, ignCarve = V.statTable(SANDALS, "candidate", nil, q)
  check(noteCarve == nil and type(st) == "table" and st.Intellect == 5 and st.Spirit == 4,
    "D8. statTable with the descriptor reads the item's own stats and no unplaced line")
  check(type(ignCarve) == "table" and #ignCarve >= 10,
    "D9. statTable with the descriptor returns the ignored block")
  -- The worn side never carves, even if a caller hands it a descriptor.
  local _, noteWorn = V.statTable(SANDALS, "worn", nil, q)
  check(noteWorn == "Violet Sorcerer's Vestments (0/5)",
    "D10. the carve-out never applies to the worn side (got " .. tostring(noteWorn) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. CONFINEMENT — non-set pairs move by nothing
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local a = { "Boots A", "Cloth", "20 Armor", "+3 Intellect" }
  local b = { "Boots B", "Cloth", "21 Armor", "+2 Intellect" }
  local v, r = V.evaluate(a, b, SP, nil, "Feet")
  check(v == "UPGRADE" and r == "decided by Intellect [Holy]",
    "E1. an ordinary pair's verdict is unchanged (got " .. tostring(v) .. " | " .. tostring(r) .. ")")
  local ia = V.ignoredLines(a, b)
  check(#(ia or {}) == 2 and ia[1] == "Cloth" and ia[2] == "Cloth",
    "E2. an ordinary pair's ignored list is unchanged (Cloth x2)")
  -- SUPERSEDED (Phase 2B): the (2/5) pair is no longer refused — tier (3)
  -- PRICES (+10 Intellect), so its line is EXCLUDED from ignoredLines (never
  -- claim ignored what you priced), while the named-not-priced crossing tier
  -- (2) and the inert tiers stay disclosed. The (1/5) pair crosses only the
  -- named tier, so its whole block is still disclosed as ignored.
  local ign2 = V.ignoredLines(withHeader(SANDALS, "Violet Sorcerer's Vestments (2/5)"), SLIPPERS)
  local seen2 = {}
  for _, l in ipairs(ign2 or {}) do seen2[l] = true end
  check(seen2["(3) Set: +10 Intellect"] == nil,
    "E3. a PRICED crossing tier line is NOT disclosed as ignored (tier (3), +10 Intellect)")
  check(seen2["(2) Set: +5 Shadow Resistance"] == true
    and seen2["Violet Sorcerer's Vestments (2/5)"] == true,
    "E4. the named-not-priced crossing tier and the header stay disclosed (the partial-read note)")
  local ign1 = V.ignoredLines(withHeader(SANDALS, "Violet Sorcerer's Vestments (1/5)"), SLIPPERS)
  local seen1 = {}
  for _, l in ipairs(ign1 or {}) do seen1[l] = true end
  check(seen1["Violet Sorcerer's Vestments (1/5)"] == true
    and seen1["(2) Set: +5 Shadow Resistance"] == true
    and seen1["(3) Set: +10 Intellect"] == true,
    "E4b. the (1/5) pair prices nothing, so its crossed named tier and inert tiers are all disclosed")
end

if failed == 0 then
  print(string.format("touchstone_inactive_set_carveout_spec: %d check(s), 0 failed", checks))
  print("touchstone_inactive_set_carveout_spec: ok")
else
  print(string.format("touchstone_inactive_set_carveout_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
