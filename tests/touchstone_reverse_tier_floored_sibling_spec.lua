-- touchstone_reverse_tier_floored_sibling_spec.lua — audit H2 (Neon, Dec 14,
-- 2026): the floored-sibling fallback reached the gain fence and stopped there.
--
-- THE DEFECT. PR #315 (67c681b) settled that flooring a tiny loss must never
-- hide another word's above-minimum loss measured through the same pool. It
-- fixed the GAIN FENCE and nothing else. fencePool is `pool` minus the words
-- the pool fence floored, and poolShare resolves a SpellPower read against the
-- SpellDamage pool — so flooring a 2-point SpellDamage loss deletes the very
-- entry an 18-point SpellPower loss is measured by. The gain fence learned to
-- fall back to the pool as it arrived (`pool`); computeReverseTier did not, and
-- it is the only mechanism left weighing a pair whose losses were set aside:
--
--   * a dominant gain over 10% of its pool keeps the gain fence out of the
--     pair entirely (`small` is false — measured > 0 and small is the fence's
--     own entry condition), and
--   * the SpellPower loss is set aside, not walked: the pool fence's
--     SpellPower fallback asks for SpellDamage in the SAME tier only when the
--     candidate is not losing SpellDamage (sdCand >= sdEq), and this pair
--     loses it — so the loss reads no pool, the fence raises no objection,
--     and the loss leaves the walk.
--
-- With those two true the pair is an UPGRADE on the dominant gain, and the
-- reverse tier is the last mechanism between it and the player. Reading
-- fencePool there, it found no pool for SpellPower either, produced no
-- deciding loss at all, and left the UPGRADE standing: an 18-point loss riding
-- unmeasured as a side effect of a floored sibling, one layer deeper than
-- #315's finding.
--
-- THE FIX. computeReverseTier takes a fourth argument — the pool as it
-- arrived — and both scans fall back to it: the loss scan only for a loss
-- ABOVE its own poolFenceMinLoss (a loss the floor believed unmeasured stays
-- unmeasured, #315's own limit), the two gain scans whenever the reduced pool
-- has no reading at all (a gain is never floored). Both call sites pass it,
-- the negated pair's probe through the same shift it already applied to its
-- own pool.
--
-- WHAT THIS PINS
--   1. THE MAIN PAIR, and the section that fails on HEAD: Shadow Priest,
--      Raid, a dominant +40 Haste (13.3% of its pool, too large
--      for the gain fence to run), −2 SpellDamage (floored: 2 <= minLoss 11)
--      and −18 SpellPower (60% of the 30-point damage pool, set aside). HEAD
--      reads UPGRADE; the tier now measures the SpellPower loss and the pair
--      reads TRADE_OFF, decided by Spell Power.
--   2. THE FLOOR'S OWN LIMIT, unchanged on both trees: the same pair with a
--      5-point SpellPower loss — at or below minLoss 11 — still reads
--      UPGRADE with no tier mark. The fallback is for a loss that must be
--      measured at all, never for every loss that lost its pool.
--   3. THE B-FLOOR'S SUM, the second mechanism the same erasure blinded (and
--      the second section that fails on HEAD): +18 SpellPower is a GAIN, and
--      its pool was erased by the floored SpellDamage loss too, so the sum
--      could not count it. HEAD reads TRADE_OFF (the deciding gain alone
--      against the loss); the sum now counts the spell-power gain and lifts
--      the pair to UPGRADE, naming it.
--   4. The fixture's premises, asserted rather than assumed: the floored
--      word's minimum at level 60 is 11, the gain is above the gain fence's
--      own threshold, and the loss is a set-aside one.
--
-- Run from the repo root:  lua5.1 tests/touchstone_reverse_tier_floored_sibling_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

_G.UnitLevel = function() return 60 end
local function load(name)
  local chunk, err = loadfile(TOUCH .. name)
  check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
  if not chunk then return nil end
  return chunk("MightiePack", {})
end
load("Constants.lua")
load("Weights.lua")
local V = load("ChestAdvisor/Verdict.lua")
check(type(V) == "table" and type(V.orderVerdict) == "function",
  "Verdict.lua loads with orderVerdict")

-- Shadow Priest: the dominant gain is Haste, and the damage words
-- sit BELOW it (tier 3). That is what makes the SpellPower loss a set-aside
-- one — a loss on a peer of the gaining stat would never be forgiven, and the
-- walk would answer before the tier was ever asked.
--
-- RE-PINNED (owner's ruling, Dec 22, 2026; Priest PR 2): the fixture's
-- dominant gain was Spell Penetration when Pen stood as Shadow's tier 2.
-- Pen is now named-unmeasured and unranked, so it can no longer carry a
-- dominant gain; the gain moves to Haste, the ranked tier directly above
-- the damage words, at the same 40/300 shape. The mechanism under test —
-- a floored sibling erasing the pool a set-aside loss is measured by —
-- is unchanged, and every expected answer below is the pre-ruling one,
-- re-measured on the new board.
-- RE-PINNED (Batch 4 PR 6, B4-71 / C2-7 / PRI-06, Wowhead 2026-12-08):
-- Crit now stands as Shadow's tier 2 directly above the damage words
-- (tier 3); Haste moved to tier 4. The dominant gain moves to Crit at the
-- same 40/300 shape so the floored-sibling fallback stays exercised identically.
local S = { class = "PRIEST", weightsKey = "shadow", level = 60, context = "raid" }
local PROF = V.profileFor(S)
check(type(PROF) == "table", "the Shadow profile resolves")

-- The damage pool the floored loss erases, and the pool the dominant gain is
-- measured against. 30 makes 2 a floored SpellDamage loss (minLoss 11) and 18
-- exactly 60% of the SpellPower read (which poolShare resolves here).
local POOL = { Intellect = 300, SpellDamage = 30, Crit = 300,
  Stamina = 200 }

local function verdict(cand, eq, pool)
  return V.orderVerdict(cand, eq, S, nil, PROF, nil, pool)
end

local function detailMark(d, key)
  return type(d) == "table" and d[key] or nil
end

-- ---- 1. the main pair: the loss the floored sibling took the pool from -----
local cand = { SpellDamage = 48, SpellPower = 32, Crit = 140,
  Intellect = 100 }
local eq = { SpellDamage = 50, SpellPower = 50, Crit = 100,
  Intellect = 100 }
do
  local v, r, d = verdict(cand, eq, POOL)
  check(v == "TRADE_OFF",
    "1: a floored SpellDamage loss cannot hide an 18-point SpellPower loss — "
      .. "the pair is a Trade-off (got " .. tostring(v) .. ")")
  local reversed = detailMark(d, "reverseTiered")
  check(type(reversed) == "table",
    "1: the reverse tier demoted it (no reverseTiered mark on the detail)")
  check(type(reversed) == "table" and reversed.lossWord == "SpellPower",
    "1: the loss the tier measured is SpellPower (got "
      .. tostring(type(reversed) == "table" and reversed.lossWord) .. ")")
  check(type(reversed) == "table" and reversed.loss == 18
      and reversed.lossPool == 30,
    "1: the loss is measured at 18 against the 30-point damage pool the "
      .. "floored sibling erased (got " .. tostring(type(reversed) == "table"
        and reversed.loss) .. " against " .. tostring(type(reversed) == "table"
        and reversed.lossPool) .. ")")
  check(type(r) == "string" and r:find("+Crit vs ", 1, true) ~= nil,
    "1: the line reads as a Trade-off (got: " .. tostring(r) .. ")")
end

-- ---- 2. the floor's own limit: a loss at or below its minimum stays unmeasured
do
  local smallCand = { SpellDamage = 48, SpellPower = 45, Crit = 140,
    Intellect = 100 }
  local v, r, d = verdict(smallCand, eq, POOL)
  check(v == "UPGRADE",
    "2: a 5-point SpellPower loss (at or below minLoss 11) is not believed "
      .. "against any pool, so the dominant gain still upgrades (got "
      .. tostring(v) .. ")")
  check(detailMark(d, "reverseTiered") == nil,
    "2: no reverse-tier demotion — the fallback is for a loss that must be "
      .. "measured at all")
end

-- ---- 3. the B-floor's sum: a GAIN whose pool the floored loss erased --------
do
  local POOL2 = { Intellect = 300, SpellDamage = 100, Crit = 100,
    Stamina = 200 }
  local gainCand = { SpellDamage = 98, SpellPower = 68, Crit = 103,
    Intellect = 80 }
  local gainEq = { SpellDamage = 100, SpellPower = 50, Crit = 100,
    Intellect = 100 }
  local v, r, d = verdict(gainCand, gainEq, POOL2)
  check(v == "UPGRADE",
    "3: the B-floor's sum counts the spell-power gain the reduced pool could "
      .. "not read, so the pair lifts to Upgrade (got " .. tostring(v) .. ")")
  local lifted = detailMark(d, "reverseTierLifted")
  check(type(lifted) == "table",
    "3: the lift is recorded on the detail (no reverseTierLifted mark)")
  check(type(lifted) == "table" and type(lifted.gains) == "table",
    "3: the lift names the gains it counted")
  local found = false
  if type(lifted) == "table" and type(lifted.gains) == "table" then
    for _, w in ipairs(lifted.gains) do
      if w == "SpellPower" then found = true end
    end
  end
  check(found, "3: SpellPower is one of the counted gains (the gain whose pool "
    .. "the floored SpellDamage loss erased)")
  check(type(d) == "table" and d.decidedBy == "Crit & Spell Power",
    "3: the pair is decided by the counted gain (got "
      .. tostring(type(d) == "table" and d.decidedBy) .. ")")
end

-- ---- 5. both call sites carry the raw pool -------------------------------------
-- The negated pair's probe is a wiring claim this spec cannot drive to a
-- verdict: the mirror fence's yield does not arm on either pair above, so
-- dropping the fourth argument there changes nothing this spec can see. It is
-- pinned as source instead — a re-cut that loses it silently reopens the same
-- hole in the mirror direction, which is exactly how the first one survived.
do
  local f = io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r")
  local text = f and f:read("*a") or ""
  if f then f:close() end
  check(text:find("computeReverseTier(candPre, eqPre, fencePool, pool)", 1, true) ~= nil,
    "5: the forward call passes the pool as it arrived")
  check(text:find("computeReverseTier(eqPre, candPre, negPool, rawNegPool)", 1, true) ~= nil,
    "5: the negated pair's probe passes its own shifted raw pool")
end

-- ---- 6. the fixture's premises -------------------------------------------------
do
  check(V.poolFenceMinLoss("SpellDamage", 60) == 11,
    "6: minLoss(SpellDamage, 60) is 11 — the floor's level-60 spell-family "
      .. "anchor (got " .. tostring(V.poolFenceMinLoss("SpellDamage", 60)) .. ")")
  check(2 <= V.poolFenceMinLoss("SpellDamage", 60),
    "6: premise — a 2-point SpellDamage loss is floored")
  check(18 > V.poolFenceMinLoss("SpellPower", 60),
    "6: premise — an 18-point SpellPower loss is above its own minimum")
  check(40 / 300 > 0.1,
    "6: premise — the dominant gain is over 10% of its pool, so the gain "
      .. "fence does not run on this pair")
end

if failed == 0 then
  print(("touchstone_reverse_tier_floored_sibling_spec: ok (%d checks)"):format(checks))
else
  io.stderr:write(("touchstone_reverse_tier_floored_sibling_spec: %d of %d check(s) failed\n")
    :format(failed, checks))
  os.exit(1)
end
