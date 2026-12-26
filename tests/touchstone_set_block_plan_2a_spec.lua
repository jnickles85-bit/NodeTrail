-- touchstone_set_block_plan_2a_spec.lua — set-block planner, Phase 2A
-- (zero-delta set swaps, Dec 25 2026).
--
-- Phase 1 admitted only a (0/M) candidate block. Phase 2A generalises
-- into Verdict.extractSetBlock (one side) + Verdict.setBlockPlan (the
-- pair) and admits a pair ONLY when #crossingTiers == 0: a (0/M)
-- candidate, a worn (1/M) piece against a non-set candidate (the
-- owner's live case), and same-set swaps whose count is unchanged.
-- Every tier-crossing pair stays REFUSED — pricing + disclosure are
-- Phase 2B. Verdict.setBlockCarveOut is the Phase 1 shim over the
-- planner.
--
-- Run from the repo root:  lua5.1 tests/touchstone_set_block_plan_2a_spec.lua

local here = (arg and arg[0] or "tests/touchstone_set_block_plan_2a_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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

local SP = { class = "PRIEST", weightsKey = "holy", context = "dungeon", level = 28 }

local function copy(t) local o = {} for i = 1, #t do o[i] = t[i] end return o end
local function withHeader(base, header, needle)
  local c = copy(base)
  for i, l in ipairs(c) do
    if type(l) == "string" and l:find(needle or "(0/5)", 1, true) ~= nil then c[i] = header; break end
  end
  return c
end

local SANDALS = {
  "Violet Sorcerer's Sandals", "Cloth", "23 Armor", "+5 Intellect", "+4 Spirit",
  "Violet Sorcerer's Vestments (0/5)",
  "Violet Sorcerer's Collar", "Violet Sorcerer's Mantle",
  "Violet Sorcerer's Robes", "Violet Sorcerer's Leggings",
  "(2) Set: +5 Shadow Resistance", "(3) Set: +10 Intellect",
  "(4) Set: Restores 40 mana over 10 sec.", "(5) Set: Increases healing done by up to 30.",
}
local SLIPPERS = { "Glinteye Slippers", "Cloth", "20 Armor", "+3 Intellect", "+2 Spirit" }
local MANTLE_25 = {
  "Violet Sorcerer's Mantle", "Cloth", "20 Armor", "+3 Intellect", "+2 Spirit",
  "Violet Sorcerer's Vestments (2/5)",
  "Violet Sorcerer's Collar", "Violet Sorcerer's Mantle",
  "Violet Sorcerer's Robes", "Violet Sorcerer's Leggings",
  "(2) Set: +5 Shadow Resistance", "(3) Set: +10 Intellect",
  "(4) Set: Restores 40 mana over 10 sec.", "(5) Set: Increases healing done by up to 30.",
}
local SASH = {
  "Rotmender's Sash", "Waist", "27 Armor", "+5 Intellect", "+3 Spirit",
  "Rotmender's Raiment (1/5)",
  "Rotmender's Cowl", "Rotmender's Mantle", "Rotmender's Robes",
  "Rotmender's Sash", "Rotmender's Sandals",
  "(2) Set: +10 Intellect", "(3) Set: Restores 30 mana over 10 sec.",
  "(4) Set: Increases healing done by up to 20.", "(5) Set: +5 Spirit",
}
-- The owner's live case: Belt of Arugal hovered, Rotmender's Sash worn.
local ARUGAL = { "Belt of Arugal", "Leather", "22 Armor", "+6 Intellect", "+2 Spirit" }
local PLAIN_WAIST = { "Plain Belt", "Waist", "20 Armor", "+4 Intellect", "+2 Spirit" }

check(type(V.extractSetBlock) == "function", "A0. Verdict.extractSetBlock exists")
check(type(V.setBlockPlan) == "function", "A0. Verdict.setBlockPlan exists")

-- Safe wrappers so a build WITHOUT the planner fails every planner check
-- instead of aborting on the first nil call (red-on-base evidence).
local function ex(lines)
  if type(V.extractSetBlock) ~= "function" then return { __missing = true } end
  return V.extractSetBlock(lines)
end
local function plan(cand, worn)
  if type(V.setBlockPlan) ~= "function" then
    return { allowed = false, crossingTiers = {}, __missing = true }
  end
  return V.setBlockPlan(cand, worn)
end

-- ═══ A. extractSetBlock — one side ═══════════════════════════════════════
do
  local b = ex(SANDALS)
  check(type(b) == "table" and b.malformed == nil and b.name == "violet sorcerer's vestments"
    and b.count == 0 and b.size == 5,
    "A1. a well-formed block records name/count/size (got " .. tostring(b and b.name) .. ")")
  check(type(b) == "table" and b.span and b.span.first == 6 and b.span.last == #SANDALS,
    "A2. span runs header..last tier")
  check(type(b) == "table" and b.pieces and #b.pieces == 4 and b.pieces[1] == "violet sorcerer's collar"
    and b.pieces[4] == "violet sorcerer's leggings",
    "A3. piece names are an ordered list in tooltip order")
  check(type(b) == "table" and b.tiers and #b.tiers == 4 and b.tiers[1].k == 2 and b.tiers[4].k == 5
    and b.tiers[2].line == "(3) Set: +10 Intellect",
    "A4. tiers are an ordered list with k and raw line")
  local s = ex(SASH)
  check(type(s) == "table" and s.count == 1 and s.pieces and #s.pieces == 5,
    "A5. the worn (1/5) block parses (its own name is in the piece list)")
  check(ex(SLIPPERS) == nil, "A6. a non-set side yields nil, not malformed")
  check(ex(nil).malformed == true and ex({}).malformed == true,
    "A7. nil/empty sides are malformed (unreadable)")
  check(ex({ "Plain Boots", "Cloth", "(2) Set: +5 Intellect" }).malformed == true,
    "A8. a stray tier line with no header is malformed (AC-E8 preserved)")
  local before = copy(SANDALS)
  table.insert(before, 6, "(2) Set: +5 Intellect")
  check(ex(before).malformed == true, "A9. a tier line before the header is malformed")
  local two = copy(SANDALS)
  two[#two + 1] = "Other Raiment (0/3)"; two[#two + 1] = "Other Piece"
  check(ex(two).malformed == true, "A10. two headers are malformed")
  local noTier = { "Probe", "Cloth", "20 Armor", "Probe Set (0/3)", "Probe Piece" }
  check(ex(noTier).malformed == true, "A11. a header with no numbered tier is malformed")
  local bare = { "Probe", "Cloth", "20 Armor", "Probe Set (0/3)", "Probe Piece", "Set: +5 Intellect" }
  check(ex(bare).malformed == true, "A12. a bare 'Set:' line is not a numbered tier")
  local low = copy(SANDALS); low[#low] = "(1) Set: +5 Intellect"
  check(ex(low).malformed == true, "A13. tier (1) is out of range (bonuses start at 2)")
  local high = copy(SANDALS); high[#high] = "(6) Set: +5 Intellect"
  check(ex(high).malformed == true, "A14. tier (6) exceeds size 5")
  local dup = copy(SANDALS); dup[#dup] = "(2) Set: +9 Intellect"
  check(ex(dup).malformed == true, "A15. a duplicate tier k is malformed")
end

-- ═══ B. setBlockPlan — the #crossingTiers == 0 gate ══════════════════════
do
  local p = plan(SANDALS, SLIPPERS)
  check(p ~= nil and p.allowed == true and #p.crossingTiers == 0 and p.pre == 0 and p.post == 1,
    "B1. Phase 1 (0/5) candidate: allowed, 0 -> 1, no crossing")
  p = plan(ARUGAL, SASH)
  check(p ~= nil and p.allowed == true and #p.crossingTiers == 0 and p.pre == 1 and p.post == 0
    and p.worn ~= nil and p.cand == nil,
    "B2. owner's live case: worn (1/5) vs non-set candidate allowed, 1 -> 0")
  p = plan(ARUGAL, withHeader(SASH, "Rotmender's Raiment (2/5)", "(1/5)"))
  check(p ~= nil and p.allowed == true and #p.crossingTiers == 1 and p.crossingTiers[1] == 2
    and #p.pricedTiers == 1 and p.pricedTiers[1].k == 2
    and p.pricedTiers[1].direction == "lost",
    "B3. worn (2/5) vs non-set PRICES crossing tier (2) (Phase 2B; 2A refused it)")
  p = plan(ARUGAL, withHeader(SASH, "Rotmender's Raiment (3/5)", "(1/5)"))
  check(p ~= nil and p.allowed == false and #p.crossingTiers == 1 and p.crossingTiers[1] == 3
    and p.blockingTier ~= nil and p.blockingTier.k == 3
    and tostring(p.blockingTier.line):find("Restores 30 mana", 1, true) ~= nil,
    "B4. worn (3/5) crosses tier (3) — an effect — so it refuses naming that tier line")
  p = plan(withHeader(SANDALS, "Violet Sorcerer's Vestments (1/5)"), SLIPPERS)
  check(p ~= nil and p.allowed == true and #p.crossingTiers == 1 and p.crossingTiers[1] == 2
    and #p.pricedTiers == 0 and #p.namedTiers == 1 and p.namedTiers[1].k == 2,
    "B5. candidate (1/5) crosses tier (2) — named-not-priced — and judges on stats (Phase 2B)")
  p = plan(withHeader(SANDALS, "Violet Sorcerer's Vestments (2/5)"), SLIPPERS)
  check(p ~= nil and p.allowed == true and #p.crossingTiers == 2
    and p.crossingTiers[1] == 2 and p.crossingTiers[2] == 3
    and #p.pricedTiers == 1 and p.pricedTiers[1].k == 3
    and #p.namedTiers == 1 and p.namedTiers[1].k == 2,
    "B6. candidate (2/5) crosses tiers (2),(3): (2) named-not-priced, (3) priced")
  p = plan(withHeader(SANDALS, "Violet Sorcerer's Vestments (2/5)"), MANTLE_25)
  check(p ~= nil and p.allowed == true and #p.crossingTiers == 0 and p.pre == 2 and p.post == 2,
    "B7. same-set (2/5) vs (2/5): count unchanged, allowed")
  p = plan(withHeader(SANDALS, "Violet Sorcerer's Vestments (1/5)"), MANTLE_25)
  check(p ~= nil and p.allowed == false,
    "B8. same-set headers disagreeing on the count refuse")
  p = plan(withHeader(SANDALS, "Violet Sorcerer's Vestments (2/4)"), MANTLE_25)
  check(p ~= nil and p.allowed == false, "B9. same name, different set sizes refuse")
  p = plan(SANDALS, SASH)
  check(p ~= nil and p.allowed == false, "B10. different sets on the two sides refuse")
  p = plan(SANDALS, withHeader(SASH, "Rotmender's Raiment (0/5)", "(1/5)"))
  check(p ~= nil and p.allowed == false, "B11. a worn (0/M) header refuses (impossible: worn piece counts)")
  p = plan(SLIPPERS, ARUGAL)
  check(p ~= nil and p.allowed == true and p.cand == nil and p.worn == nil,
    "B12. an ordinary non-set pair is allowed with no blocks")
  check(plan(nil, SASH) == nil and plan(SANDALS, {}) == nil,
    "B13. an unreadable side yields plan == nil (caller fails closed)")
  p = plan(ARUGAL, { "Rotmender's Sash", "Waist", "27 Armor", "(2) Set: +10 Intellect" })
  check(p ~= nil and p.allowed == false, "B14. a malformed worn block (headerless tier) refuses")
  local candPieceWorn = { "Violet Sorcerer's Robes", "Cloth", "20 Armor", "+3 Intellect" }
  p = plan(SANDALS, candPieceWorn)
  check(p ~= nil and p.allowed == false,
    "B15. a (0/M) candidate against a worn piece of that set refuses")
end

-- ═══ C. The shim ═════════════════════════════════════════════════════════
do
  local q = V.setBlockCarveOut(SANDALS, SLIPPERS)
  check(q ~= nil and q.name == "violet sorcerer's vestments" and q.size == 5 and q.count == 0
    and q.side == "candidate",
    "C1. the shim still returns the Phase 1 candidate descriptor")
  check(V.setBlockCarveOut(ARUGAL, SASH) == nil,
    "C2. the shim returns nil for a worn-only allowed pair (no candidate block)")
  check(V.setBlockCarveOut(ARUGAL, withHeader(SASH, "Rotmender's Raiment (2/5)", "(1/5)")) == nil,
    "C3. the shim returns nil for a refused crossing pair")
end

-- ═══ D. Verdicts: zero-delta judges, crossing still refuses ══════════════
do
  local v, r = V.evaluate(ARUGAL, SASH, SP, nil, "Waist")
  check(v ~= "UNKNOWN" and type(r) == "string" and not r:find("cannot classify", 1, true),
    "D1. worn (1/5) Sash vs Belt of Arugal judges (got " .. tostring(v) .. " | " .. tostring(r) .. ")")
  local bare = { "Rotmender's Sash", "Waist", "27 Armor", "+5 Intellect", "+3 Spirit" }
  local vb, rb = V.evaluate(ARUGAL, bare, SP, nil, "Waist")
  check(vb == v and rb == r, "D2. TEETH: the block-less worn twin lands on the same verdict")
  -- SUPERSEDED (Phase 2B, Dec 25 2026): the worn (2/5) pair crosses tier (2)
  -- ("+10 Intellect"), which PRICES — so it judges with the lost tier added
  -- into the equipped side instead of refusing naming the header.
  local v2, r2, d2 = V.evaluate(PLAIN_WAIST, withHeader(SASH, "Rotmender's Raiment (2/5)", "(1/5)"), SP, nil, "Waist")
  check(v2 == "NOT_UPGRADE" and type(r2) == "string"
    and r2:find("cannot classify", 1, true) == nil
    and type(d2) == "table" and type(d2.setBonus) == "table"
    and d2.setBonus.tier == 2 and d2.setBonus.direction == "lost"
    and d2.setBonus.statText == "-10 Int"
    and d2.setBonus.fromCount == 2 and d2.setBonus.toCount == 1,
    "D3. worn (2/5) vs non-set prices the lost tier (2) instead of refusing (got "
      .. tostring(v2) .. " | " .. tostring(r2) .. ")")
  local v3, r3 = V.evaluate(withHeader(SANDALS, "Violet Sorcerer's Vestments (2/5)"), MANTLE_25, SP, nil, "Feet")
  check(v3 ~= "UNKNOWN" and type(r3) == "string" and not r3:find("cannot classify", 1, true),
    "D4. same-set (2/5) swap judges (got " .. tostring(v3) .. " | " .. tostring(r3) .. ")")
  local bareCand = { "Violet Sorcerer's Sandals", "Cloth", "23 Armor", "+5 Intellect", "+4 Spirit" }
  local bareWorn = { "Violet Sorcerer's Mantle", "Cloth", "20 Armor", "+3 Intellect", "+2 Spirit" }
  local v4, r4 = V.evaluate(bareCand, bareWorn, SP, nil, "Feet")
  check(v4 == v3 and r4 == r3, "D5. TEETH: the block-less same-set twin lands on the same verdict")
  local ign = V.ignoredLines(ARUGAL, SASH)
  local seen = {}
  for _, l in ipairs(ign or {}) do seen[l] = true end
  check(seen["Rotmender's Raiment (1/5)"] == true and seen["(2) Set: +10 Intellect"] == true,
    "D6. the zero-delta worn block is disclosed as ignored")
  check(seen["+5 Intellect"] == nil and seen["27 Armor"] == nil,
    "D7. the worn item's own stat lines are not disclosed as ignored")
end

if failed == 0 then
  print(string.format("touchstone_set_block_plan_2a_spec: %d check(s), 0 failed", checks))
  print("touchstone_set_block_plan_2a_spec: ok")
else
  print(string.format("touchstone_set_block_plan_2a_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
