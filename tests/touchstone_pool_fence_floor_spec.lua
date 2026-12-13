-- touchstone_pool_fence_floor_spec.lua — the pool fence's floor
-- (Jeremy, Dec 13, 2026, on Gemini Neon's design: "tiny losses
-- should be ignored by the 10% safety check").
--
-- THE DEFECT. The Nov 30 pool fence is purely proportional: a
-- dominated loss is forgiven only while it is a tenth or less of the
-- character's pool for that stat. A pure percentage breaks down
-- whenever a stat lives on one or two items — the boundary check
-- (workspace/audit/expertise-tiny-pool-check-2026-12-13.md) drove a
-- leveling Prot whose whole Defense pool was one +5 piece: the +10
-- Stamina swap read Trade-off, "100% of the 5 Defense you have",
-- though 5 Defense is 0.2% crit reduction and nowhere near worth
-- turning down +10 Stamina.
--
-- THE RULE. The fence triggers only when the loss clears BOTH
-- tests: loss > pool / 10 AND loss > minLoss(word, level). A loss at
-- or below the minimum is treated as UNMEASURED — forgiven at the
-- fence, and kept unmeasured for the two mechanisms that re-weigh a
-- forgiven loss against its pool (the gain fence's sum and the
-- reverse tier), which would otherwise re-impose the same 100%
-- share through the back door. The mirror fence, the leveling veto,
-- the fence extension and the walk keep the pool as it arrived.
--
-- THE MINIMUMS. Per family, in the word's own pool unit, stated at
-- level 60 and scaled: minLoss = max(1, round(anchor * scaler /
-- 10)), scaler = max(3, floor(level / 6)) capped at 10. Defense 9;
-- primaries 7; spell family 11; Armor 100; Expertise and WeaponDps
-- 1 (their own ~1-unit grain); the rating family's anchor is the
-- parser's own PERCENT_TO_RATING multiplier (Hit 10, Crit 14, Haste
-- 10, Dodge 12, Parry 15, BlockChance 5 — ~1% of the stat); any
-- other word takes the primary anchor, 7.
--
-- THE CAP QUESTION, answered in the drives below (§G): no mechanism
-- in the fence path consults a cap today, and the floor cannot
-- create a cap-line case for Defense — floor-forgiveness needs a
-- pool under ten times a loss of at most 9, i.e. a bonus-Defense
-- pool under 90, a character under 390 total Defense, far below the
-- 435/440 crit-immunity line. The pair that lives AT the line
-- (442 → 438) is demoted today by the reverse tier on a 2.8% share,
-- a measurement the floor never touches (the loss was forgiven by
-- the proportional arm, not the floor), and §G pins that the floor
-- leaves it exactly as it stands.
--
-- Legs marked [pin] hold on the old code too — they fence the
-- floor's edges (it must not over-forgive, and it must not move
-- behaviour it does not own). Every other leg fails on the old
-- code, each at the assertion named in its section.
--
-- This spec drives Verdict.orderVerdict directly, the seam the
-- gain fence spec uses, plus Verdict.setAsideProfileDominance and
-- Verdict.poolFenceMinLoss themselves.
--
-- Run from the repo root:  lua5.1 tests/touchstone_pool_fence_floor_spec.lua

local here = (arg and arg[0] or "tests/touchstone_pool_fence_floor_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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

_G.UnitLevel = function() return 60 end
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
check(type(V) == "table", "Verdict loads")

local function spec(class, key, ctx, level, extra)
  local s = { class = class, weightsKey = key, level = level, context = ctx }
  if extra then for k, x in pairs(extra) do s[k] = x end end
  return s
end
local function verdictP(cand, eq, s, pool)
  return V.orderVerdict(cand, eq, s, nil, V.profileFor(s), nil, pool)
end

-- ═══════════════════════════════════════════════════════════════
-- A. THE CONSTANTS. The anchors at 60, the scaler on the road, the
--    rating family read through the parser's own multipliers, the
--    default for an unnamed word, and the fail-closed level read.
--    (Fails on the old code: poolFenceMinLoss does not exist.)
-- ═══════════════════════════════════════════════════════════════
check(type(V.poolFenceMinLoss) == "function", "A: Verdict.poolFenceMinLoss exists")
if type(V.poolFenceMinLoss) == "function" then
  local ml = V.poolFenceMinLoss
  check(ml("Defense", 60) == 9, "A: Defense anchor at 60 is 9")
  check(ml("Defense", 41) == 5, "A: Defense at 41 scales to 5 (scaler 6)")
  check(ml("Defense", 18) == 3, "A: Defense at 18 scales to 3 (scaler 3)")
  check(ml("Defense", 15) == 3, "A: Defense at 15 is 3 (the scaler's floor)")
  check(ml("Defense", nil) == 3, "A: an unreadable level takes the smallest scaler")
  check(ml("Stamina", 60) == 7 and ml("Strength", 60) == 7
    and ml("Agility", 60) == 7 and ml("Intellect", 60) == 7
    and ml("Spirit", 60) == 7, "A: the primaries anchor at 7")
  check(ml("SpellPower", 60) == 11 and ml("SpellDamage", 60) == 11
    and ml("Healing", 60) == 11, "A: the spell family anchors at 11")
  check(ml("Hit", 60) == 10 and ml("Crit", 60) == 14 and ml("Haste", 60) == 10
    and ml("Dodge", 60) == 12 and ml("Parry", 60) == 15
    and ml("BlockChance", 60) == 5,
    "A: the rating family's anchors are PERCENT_TO_RATING's own multipliers")
  check(ml("Armor", 60) == 100, "A: Armor anchors at 100")
  check(ml("Armor", 41) == 60, "A: Armor at 41 scales to 60")
  check(ml("Expertise", 60) == 1, "A: Expertise anchors at 1 (its pool is percents)")
  check(ml("WeaponDps", 60) == 1, "A: WeaponDps anchors at 1 (DPS points)")
  check(ml("AttackPower", 60) == 7, "A: an unnamed word takes the primary anchor")
end

-- ═══════════════════════════════════════════════════════════════
-- B. THE BOUNDARY CASE (the boundary check's drive 3). Leveling
--    Prot, 41: the only +5 Defense piece (pool 5) against +10
--    Stamina (pool 150). Old code: Trade-off, pool-fenced on a 100%
--    share. The floor at 41 is 5, and 5 is not more than 5 — the
--    loss is unmeasured, and neither the gain fence's sum nor the
--    reverse tier may re-weigh it: the pair is an Upgrade.
-- ═══════════════════════════════════════════════════════════════
do
  local s = spec("PALADIN", "prot", "leveling", 41)
  local v, _, d = verdictP({ Stamina = 20 }, { Stamina = 10, Defense = 5 }, s,
    { Stamina = 150, Defense = 5 })
  check(v == "UPGRADE", "B: the boundary pair reads UPGRADE (got " .. tostring(v) .. ")")
  check(type(d) == "table" and d.poolFenced == nil, "B: nothing is pool-fenced")
  check(type(d) == "table" and d.gainFenced == nil, "B: the gain fence does not re-weigh the floored loss")
  check(type(d) == "table" and d.reverseTiered == nil, "B: the reverse tier does not re-weigh the floored loss")
  -- The seam itself: the fifth return names the floored word.
  local _, _, _, blocked, floored = V.setAsideProfileDominance(
    { Stamina = 20 }, { Stamina = 10, Defense = 5 }, V.profileFor(s), 41,
    { Stamina = 150, Defense = 5 })
  check(blocked == nil, "B: the set-aside blocks nothing")
  check(type(floored) == "table" and floored.Defense == true,
    "B: the set-aside's fifth return names Defense as floored")
end

-- ═══════════════════════════════════════════════════════════════
-- C. [pin] ONE HUGE PIECE. The same shape at 30 Defense (pool 30):
--    30 clears the floor at any level, so the fence still protects
--    it — the pair is a Trade-off on both codes, pool-fenced.
-- ═══════════════════════════════════════════════════════════════
do
  local s = spec("PALADIN", "prot", "leveling", 41)
  local v, _, d = verdictP({ Stamina = 20 }, { Stamina = 10, Defense = 30 }, s,
    { Stamina = 150, Defense = 30 })
  check(v == "TRADE_OFF", "C: [pin] the huge piece still reads TRADE_OFF (got " .. tostring(v) .. ")")
  check(type(d) == "table" and type(d.poolFenced) == "table",
    "C: [pin] the loss is pool-fenced, not floored")
end

-- ═══════════════════════════════════════════════════════════════
-- D. [pin] ENDGAME SMOOTHNESS. Pool 120 at 60: the floor is 9, the
--    tenth is 12 — a loss of 15 is fenced by the proportional arm
--    (no cliff at the floor), and a loss of 11 was already forgiven
--    by that arm and stays forgiven, an Upgrade on both codes.
-- ═══════════════════════════════════════════════════════════════
do
  local s = spec("PALADIN", "prot", "dungeon", 60)
  local v1, _, d1 = verdictP({ Stamina = 40, Defense = 25 }, { Stamina = 30, Defense = 40 }, s,
    { Stamina = 100, Defense = 120 })
  check(v1 == "TRADE_OFF", "D: [pin] loss 15 of pool 120 still reads TRADE_OFF (got " .. tostring(v1) .. ")")
  check(type(d1) == "table" and type(d1.poolFenced) == "table",
    "D: [pin] loss 15 is pool-fenced by the proportional arm")
  local v2 = verdictP({ Stamina = 40, Defense = 29 }, { Stamina = 30, Defense = 40 }, s,
    { Stamina = 100, Defense = 120 })
  check(v2 == "UPGRADE", "D: [pin] loss 11 of pool 120 still reads UPGRADE (got " .. tostring(v2) .. ")")
end

-- ═══════════════════════════════════════════════════════════════
-- E. [pin] LOW LEVELS STAY HONEST. At 15 the Defense floor is 3,
--    so the boundary shape at 15 — a 5 loss on a 5 pool — still
--    fences: +5 is a real loss at 15, and the pair is a Trade-off
--    on both codes.
-- ═══════════════════════════════════════════════════════════════
do
  local s = spec("PALADIN", "prot", "leveling", 15)
  local v, _, d = verdictP({ Stamina = 12 }, { Stamina = 6, Defense = 5 }, s,
    { Stamina = 60, Defense = 5 })
  check(v == "TRADE_OFF", "E: [pin] at 15 the same shape still reads TRADE_OFF (got " .. tostring(v) .. ")")
  check(type(d) == "table" and type(d.poolFenced) == "table",
    "E: [pin] at 15 the loss is pool-fenced (floor 3 < loss 5)")
end

-- ═══════════════════════════════════════════════════════════════
-- F. THE RATING FAMILY. Hit at 60, anchor 10 (the parser's x10):
--    the only +Hit piece, 10 rating on a 10 pool, against +10
--    Stamina — 10 is not more than the floor's 10, so the loss is
--    unmeasured and the pair is an Upgrade (old code: Trade-off,
--    pool-fenced on the 100% share). A 14 loss on a 100 pool
--    clears both tests and still fences [pin].
-- ═══════════════════════════════════════════════════════════════
do
  local s = spec("PALADIN", "prot", "dungeon", 60)
  local v, _, d = verdictP({ Stamina = 40 }, { Stamina = 30, Hit = 10 }, s,
    { Stamina = 200, Hit = 10 })
  check(v == "UPGRADE", "F: Hit 10 of pool 10 reads UPGRADE (got " .. tostring(v) .. ")")
  check(type(d) == "table" and d.poolFenced == nil, "F: the Hit loss is floored, not fenced")
  local v2, _, d2 = verdictP({ Stamina = 40 }, { Stamina = 30, Hit = 14 }, s,
    { Stamina = 200, Hit = 100 })
  check(v2 == "TRADE_OFF", "F: [pin] Hit 14 of pool 100 still reads TRADE_OFF (got " .. tostring(v2) .. ")")
  check(type(d2) == "table" and type(d2.poolFenced) == "table",
    "F: [pin] Hit 14 clears the floor (10) and the tenth (10) and fences")
end

-- ═══════════════════════════════════════════════════════════════
-- G. [pin] THE CAP LINE IS NOT THE FLOOR'S BUSINESS. A raid Prot
--    at 442 Defense swapping to 438 — under the 440 crit-immunity
--    line — on a +10 Stamina gain. The 4-point loss is 2.8% of the
--    142 bonus pool: forgiven by the proportional arm on both
--    codes, never the floor's (a floored Defense loss needs a pool
--    under 90). What demotes the pair today is the reverse tier,
--    and the floor does not reach it: Trade-off on both codes,
--    reverse-tiered, never pool-fenced.
-- ═══════════════════════════════════════════════════════════════
do
  local s = spec("PALADIN", "prot", "raid", 60, { playerDefense = 442 })
  local v, _, d = verdictP({ Stamina = 40, Defense = 16 }, { Stamina = 30, Defense = 20 }, s,
    { Stamina = 400, Defense = 142 })
  check(v == "TRADE_OFF", "G: [pin] 442 -> 438 still reads TRADE_OFF (got " .. tostring(v) .. ")")
  check(type(d) == "table" and type(d.reverseTiered) == "table",
    "G: [pin] the demotion is the reverse tier's, as today")
  check(type(d) == "table" and d.poolFenced == nil,
    "G: [pin] the pool fence never bound this pair, floor or no floor")
end

-- ═══════════════════════════════════════════════════════════════
-- G2. THE CEILING, MEASURED (Ara's review of PR #310 asked for the
--    line or a leg; both are here). The line: poolFromTotals builds
--    the Defense pool as the BONUS above the naked base —
--    Verdict.lua, `local bonusDef = defSkill - (5 * lvl)`, folded
--    into the pool as out.Defense — so a pool under 90 IS a total
--    under 390 at 60, and the under-390 proof in the header holds
--    as written. The legs: just under the ceiling (total 388, bonus
--    pool 88) a 9-point loss clears the tenth (8.8) but not the
--    floor (9), so the floor forgives it and the pair is an Upgrade
--    — the floor's whole reach, spent on a character 47 points
--    under the dungeon cap line. At the cap itself (total 440,
--    bonus pool 140) a 15-point loss clears BOTH tests and still
--    fences [pin]: the floor cannot rescue a capped tank's real
--    Defense loss, on either code.
-- ═══════════════════════════════════════════════════════════════
do
  local s = spec("PALADIN", "prot", "raid", 60, { playerDefense = 388 })
  local v, _, d = verdictP({ Stamina = 40 }, { Stamina = 30, Defense = 9 }, s,
    { Stamina = 400, Defense = 88 })
  check(v == "UPGRADE", "G2: total 388, loss 9 of bonus pool 88 reads UPGRADE (got " .. tostring(v) .. ")")
  check(type(d) == "table" and d.poolFenced == nil,
    "G2: the loss just under the ceiling is floored, not fenced")
  local _, _, _, blocked, floored = V.setAsideProfileDominance(
    { Stamina = 40 }, { Stamina = 30, Defense = 9 }, V.profileFor(s), 60,
    { Stamina = 400, Defense = 88 })
  check(blocked == nil, "G2: the set-aside blocks nothing just under the ceiling")
  check(type(floored) == "table" and floored.Defense == true,
    "G2: the set-aside's fifth return names Defense as floored")
  local s2 = spec("PALADIN", "prot", "raid", 60, { playerDefense = 440 })
  local v2, _, d2 = verdictP({ Stamina = 40, Defense = 5 }, { Stamina = 30, Defense = 20 }, s2,
    { Stamina = 400, Defense = 140 })
  check(v2 == "TRADE_OFF", "G2: [pin] at the 440 cap, loss 15 of bonus pool 140 still reads TRADE_OFF (got " .. tostring(v2) .. ")")
  check(type(d2) == "table" and type(d2.poolFenced) == "table",
    "G2: [pin] the capped loss is pool-fenced — the floor (9) cannot reach it")
end

-- ═══════════════════════════════════════════════════════════════
-- H. THE GAIN FENCE STILL FIRES — ON THE REAL LOSSES ONLY. The
--    boundary pair plus two proportionally-forgiven losses whose
--    shares sum past a tenth (Strength 15/200, Agility 10/150):
--    the gain fence converts the pair, and its counted losses are
--    Strength and Agility — the floored Defense is not in the sum.
--    (Old code: the pair is pool-fenced on Defense first, and the
--    fence's data, when it is built, counts all three losses.)
-- ═══════════════════════════════════════════════════════════════
do
  local s = spec("PALADIN", "prot", "leveling", 41)
  local v, _, d = verdictP({ Stamina = 20 },
    { Stamina = 10, Defense = 5, Strength = 15, Agility = 10 }, s,
    { Stamina = 150, Defense = 5, Strength = 200, Agility = 150 })
  check(v == "TRADE_OFF", "H: the pair still reads TRADE_OFF (got " .. tostring(v) .. ")")
  check(type(d) == "table" and d.poolFenced == nil,
    "H: nothing is pool-fenced (Defense is floored, the rest forgiven)")
  check(type(d) == "table" and type(d.gainFenced) == "table",
    "H: the gain fence is what converts the pair")
  local losses = type(d) == "table" and type(d.gainFenced) == "table"
    and d.gainFenced.losses or {}
  local words = {}
  for _, t in ipairs(losses) do words[t.word] = true end
  check(words.Strength == true and words.Agility == true and words.Defense == nil
    and #losses == 2,
    "H: the gain fence's counted losses are Strength and Agility only")
end

io.write(("touchstone_pool_fence_floor_spec: %d checks, %d failed\n"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
