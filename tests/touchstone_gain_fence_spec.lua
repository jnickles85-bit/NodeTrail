-- touchstone_gain_fence_spec.lua — the gain-side fence (Mightie,
-- Dec 3, 2026, on Bruce's recommendation: "lets go with your
-- recommendation" — the gain fence plus the Leveling damage accounting).
--
-- THE GAP IT CLOSES. The Nov 30 pool fence weighs a single forgiven
-- LOSS against its pool; it never weighs the GAIN that does the
-- forgiving, and it never adds the forgiven losses together. Mightie's
-- own pair showed both holes at once: his +34 Healing Power sword
-- against his equipped +30 hammer read Upgrade on a +4 Healing gain
-- while giving up Intellect, Spirit, spell damage and weapon DPS —
-- no single loss tripped the pool fence (Spirit −8 is 7.6% of his
-- pool), and the +4 gain (about +3 HP on a Holy Light) was treated
-- as if it were +40.
--
-- THE RULE. When the top-stat gain that set a loss aside is itself
-- small — a tenth or less of the character's pool for that stat —
-- the forgiven losses are added up, each against its own pool, and
-- if the total comes to more than a tenth the pair is a Trade-off,
-- not an Upgrade. Same exact-compare discipline and same scope as
-- the pool fence: profile-derived dominance only (the named Warrior
-- map is not gain-fenced), and the fence binds only where a loss was
-- actually forgiven. A dominant gain with no pool read is not
-- measured, and an unmeasured gain is never small.
--
-- THE LEVELING ADDITION (the same ruling). In the Leveling context
-- only, and only for a profile that prices neither, spell damage and
-- weapon DPS count as losses in the fence's sum — a leveling healer
-- kills things with them. They still never WIN a verdict: in Dungeon
-- and Raid the same pair keeps the pure role pricing.
--
-- THE VETO NAMING (Jeremy, Dec 3, later the same evening: "make
-- the verdict line name what vetoed it (like 'Trade-off, loses 34%
-- weapon DPS') so you can audit it at a glance"). The converted
-- line names the counted loss with the largest share of its pool,
-- with that share: the biggest single thing the small gain failed
-- to forgive. Reason text only — no verdict changes.
--
-- This spec drives Verdict.orderVerdict directly, the seam the
-- dominance spec's §G uses for the pool fence.
--
-- Run from the repo root:  lua5.1 tests/touchstone_gain_fence_spec.lua

local here = (arg and arg[0] or "tests/touchstone_gain_fence_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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
check(type(V.GAIN_FENCE_NUM) == "number" and type(V.GAIN_FENCE_DEN) == "number",
  "Verdict.GAIN_FENCE_NUM/DEN exist (the gain fence's fraction)")

local function spec(class, key, ctx, level)
  return { class = class, weightsKey = key, level = level, context = ctx }
end
local function verdictP(cand, eq, class, key, ctx, level, pool)
  local s = spec(class, key, ctx, level)
  return V.orderVerdict(cand, eq, s, nil, V.profileFor(s), nil, pool)
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. THE PROOF PAIR (Mightie's own, Dec 3, 2026). Holy Paladin, 39.
--    Candidate: Polished Zweihander of Healing (+9 Intellect, +34
--    Healing, +11 Spell Damage, 13.1 dps). Equipped: Stone Hammer of
--    the Elder (+11 Intellect, +8 Spirit, +30 damage-and-healing —
--    SpellPower 30, which folds to Healing — 19.8 dps).
--    Pools from his character sheet: Intellect 114, Spirit 105;
--    Healing 100 and Spell Damage 30 stubbed.
-- ═══════════════════════════════════════════════════════════════════════════════
local ZWEI = { Intellect = 9, Healing = 34, SpellDamage = 11, WeaponDps = 13.1 }
local HAMMER = { Intellect = 11, Spirit = 8, SpellPower = 30, WeaponDps = 19.8 }
local POOL = { Intellect = 114, Spirit = 105, Healing = 100, SpellDamage = 30 }

local lv, lr, ld = verdictP(ZWEI, HAMMER, "PALADIN", "holy", "leveling", 39, POOL)
print(("A. proof pair, Leveling: %s — %s"):format(tostring(lv), tostring(lr)))
check(lv == "TRADE_OFF", "A. Leveling: a +4 Healing gain does not forgive "
  .. "Int + Spirit + spell damage + weapon DPS (got " .. tostring(lv) .. ")")
check(type(ld) == "table" and type(ld.gainFenced) == "table"
    and ld.gainFenced.word == "Healing" and ld.gainFenced.gain == 4
    and ld.gainFenced.pool == 100,
  "A. Leveling: the detail records the gain fence (the small gain it caught)")
check(type(ld) == "table" and ld.orderOutcome == "trade-off",
  "A. Leveling: the detail's outcome is the trade-off it became")
check(type(lr) == "string" and lr:find("does not forgive it", 1, true) ~= nil
    and lr:find("Spell Damage", 1, true) ~= nil,
  "A. Leveling: the reason names the fence and the counted losses (got "
  .. tostring(lr) .. ")")
-- The veto, named: with this stubbed pool the counted losses are
-- Intellect (2 of 114), Spirit (8 of 105), Spell Damage (19 of 30)
-- and Weapon DPS (6.7 of 19.8) — the largest share is the spell
-- damage, 63% of its pool.
check(type(lr) == "string"
    and lr:find("the biggest loss is the Spell Damage, 63% of what you have",
      1, true) ~= nil,
  "A. Leveling: the reason names the veto — the largest counted loss "
  .. "with its pool share (got " .. tostring(lr) .. ")")

-- The production shape of the same pair: the client's snapshot has
-- no spell-damage pool read, so spell damage is never counted and
-- the veto is the weapon DPS — 6.7 of the equipped 19.8, 34%. This
-- is the line Jeremy's example named.
local pv2, pr2 = verdictP(ZWEI, HAMMER, "PALADIN", "holy", "leveling", 39,
  { Intellect = 114, Spirit = 105, Healing = 100 })
print(("A. proof pair, Leveling, no spell-damage pool: %s — %s")
  :format(tostring(pv2), tostring(pr2)))
check(pv2 == "TRADE_OFF", "A. no spell-damage pool: the pair still converts "
  .. "on the priced losses plus weapon DPS (got " .. tostring(pv2) .. ")")
check(type(pr2) == "string"
    and pr2:find("the biggest loss is the Weapon DPS, 34% of what you have",
      1, true) ~= nil,
  "A. no spell-damage pool: the reason names the veto — the weapon DPS "
  .. "at 34% (got " .. tostring(pr2) .. ")")

-- The same pair in Dungeon: damage counts for nothing, and the priced
-- losses (Int 1.75% + Spirit 7.6% = 9.4%) sum under the line — the
-- gain fence does not bind here, and this section's pin on THAT is
-- unchanged. The verdict itself moved when the REVERSE TIER landed
-- (change 2, Jeremy, Dec 5, 2026, as redefined flat 1-to-1): the
-- folded +4 Healing gain is 4% of its pool and the largest single
-- priced loss, Spirit −8, is 7.6% of its own, so the gain does not
-- beat it and the pair demotes. The demotion is the tier's, not the
-- fence's — the marks below say which.
local dv, _, dd = verdictP(ZWEI, HAMMER, "PALADIN", "holy", "dungeon", 39, POOL)
print(("A. proof pair, Dungeon: %s"):format(tostring(dv)))
check(dv == "TRADE_OFF", "A. Dungeon: the reverse tier demotes the pair "
  .. "the role pricing kept (got " .. tostring(dv) .. ")")
check(not (type(dd) == "table" and dd.gainFenced),
  "A. Dungeon: no gain fence on the pair the role pricing keeps")
check(type(dd) == "table" and type(dd.reverseTiered) == "table"
    and dd.reverseTiered.lossWord == "Spirit",
  "A. Dungeon: the demotion is the reverse tier's, on the Spirit loss")

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. THE GAIN GATE: a gain of exactly a tenth of its pool is small;
--    anything more is not. (The proof pair, Leveling, Healing pool
--    varied: the gain is 4.)
-- ═══════════════════════════════════════════════════════════════════════════════
local b40 = verdictP(ZWEI, HAMMER, "PALADIN", "holy", "leveling", 39,
  { Intellect = 114, Spirit = 105, Healing = 40, SpellDamage = 30 })
check(b40 == "TRADE_OFF", "B. a gain of exactly a tenth (4 on 40) is small — "
  .. "the fence binds (got " .. tostring(b40) .. ")")
local b39, _, b39d = verdictP(ZWEI, HAMMER, "PALADIN", "holy", "leveling", 39,
  { Intellect = 114, Spirit = 105, Healing = 39, SpellDamage = 30 })
-- The gain fence does not bind here — but since the leveling veto
-- shipped (Dec 3, late evening), the pair no longer keeps the plain
-- rule in Leveling: the veto does not measure the gain at all, and
-- the −19 spell damage is 63% of its pool. The fence's own gate is
-- what this section pins: no gainFenced mark.
check(b39 == "TRADE_OFF", "B. a gain over a tenth (4 on 39) is not small — "
  .. "the gain fence does not bind; the leveling veto answers the pair "
  .. "instead (got " .. tostring(b39) .. ")")
check(type(b39d) == "table" and not b39d.gainFenced
    and type(b39d.levelingVetoed) == "table",
  "B. the detail credits the veto, not the gain fence")

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. NO POOL FOR THE DOMINANT STAT: the gain is not measured, and an
--    unmeasured gain is never small — the plain rule stands.
-- ═══════════════════════════════════════════════════════════════════════════════
local cv, _, cvd = verdictP(ZWEI, HAMMER, "PALADIN", "holy", "leveling", 39,
  { Intellect = 114, Spirit = 105, SpellDamage = 30 })
-- The gain fence still cannot measure this gain — but the leveling
-- veto measures only the LOSSES, and the spell damage has a pool:
-- the pair converts on the veto, with no gainFenced mark.
check(cv == "TRADE_OFF", "C. no Healing pool read: the gain fence cannot "
  .. "measure the gain, but the veto does not measure gains — the pair "
  .. "converts on its spell-damage loss (got " .. tostring(cv) .. ")")
check(type(cvd) == "table" and not cvd.gainFenced
    and type(cvd.levelingVetoed) == "table",
  "C. the detail credits the veto, not the gain fence")

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. A BIG GAIN and the gain fence: +30 Healing on a 100 pool is
--    not small, so the fence never engages, whatever is given up
--    below it. In DUNGEON the pair is the Upgrade it always was.
--    In LEVELING it is now the leveling veto's canonical case (the
--    veto spec's §A): the unpriced damage losses — spell damage at
--    63% of its pool, weapon DPS at 34% — veto the big gain there.
-- ═══════════════════════════════════════════════════════════════════════════════
local BIG = { Intellect = 9, Healing = 60, SpellDamage = 11, WeaponDps = 13.1 }
local dv2, _, dv2d = verdictP(BIG, HAMMER, "PALADIN", "holy", "dungeon", 39, POOL)
check(dv2 == "UPGRADE", "D. Dungeon: a +30 Healing gain is an Upgrade over "
  .. "the same losses (got " .. tostring(dv2) .. ")")
check(type(dv2d) == "table" and not dv2d.gainFenced,
  "D. Dungeon: no gain fence on the big gain")
local dv3, _, dv3d = verdictP(BIG, HAMMER, "PALADIN", "holy", "leveling", 39, POOL)
check(dv3 == "TRADE_OFF", "D. Leveling: the same big gain is vetoed on its "
  .. "unpriced damage losses (got " .. tostring(dv3) .. ")")
check(type(dv3d) == "table" and not dv3d.gainFenced
    and type(dv3d.levelingVetoed) == "table",
  "D. Leveling: the detail credits the veto, not the gain fence")

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. SMALL GAIN, TINY LOSSES: the fence adds the losses up, and a
--    total under the line still forgives. (−1 Intellect on a 114
--    pool is the only loss; the gain is the same +4.)
-- ═══════════════════════════════════════════════════════════════════════════════
local ev, _, ed = verdictP({ Healing = 34, Intellect = 10 },
  { Healing = 30, Intellect = 11 }, "PALADIN", "holy", "leveling", 39, POOL)
check(ev == "UPGRADE", "E. small gain, losses under a tenth in total: "
  .. "Upgrade stands (got " .. tostring(ev) .. ")")
check(not (type(ed) == "table" and ed.gainFenced),
  "E. no gain fence recorded when the total stays under the line")

-- The line itself, exactly: two priced losses of a twentieth each
-- sum to exactly a tenth, and exactly a tenth does not convert —
-- the GAIN FENCE still does not convert this pair (first check
-- below). The verdict moved when the REVERSE TIER landed (change 2,
-- Jeremy, Dec 5, 2026): the tier runs no combined-losses test, only
-- the largest single loss against the gain — the +4 Healing gain is
-- 4% of its pool, each single loss is 5% of its own, so the gain
-- beats neither and the pair demotes on the tier's test, not the
-- fence's sum.
local xv, _, xd = verdictP({ Healing = 34, Intellect = 9, Spirit = 0 },
  { Healing = 30, Intellect = 11, Spirit = 8 }, "PALADIN", "holy", "dungeon", 39,
  { Intellect = 40, Spirit = 160, Healing = 100 })
check(xv == "TRADE_OFF", "E. priced losses summing to exactly a tenth: "
  .. "the reverse tier demotes where the gain fence does not convert (got "
  .. tostring(xv) .. ")")
check(not (type(xd) == "table" and xd.gainFenced),
  "E. exactly a tenth still does not convert via the gain fence")
check(type(xd) == "table" and type(xd.reverseTiered) == "table",
  "E. the demotion is the reverse tier's")
-- One point less of Spirit pool and the same losses cross it.
local yv = verdictP({ Healing = 34, Intellect = 9, Spirit = 0 },
  { Healing = 30, Intellect = 11, Spirit = 8 }, "PALADIN", "holy", "dungeon", 39,
  { Intellect = 40, Spirit = 159, Healing = 100 })
check(yv == "TRADE_OFF", "E. the same losses on a 159 Spirit pool cross the "
  .. "line (got " .. tostring(yv) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- F. NO SET-ASIDE, NO FENCE: the gain fence's Leveling extras count
--    only when the fence is already engaged. The proof pair minus
--    its Intellect and Spirit differences forgives nothing, so the
--    spell damage and DPS losses are never the FENCE's to weigh —
--    no gainFenced mark. The leveling veto needs no set-aside, only
--    a dominant gain, so the pair still converts on the veto: the
--    +4 Healing gain carries a 63% spell-damage loss.
-- ═══════════════════════════════════════════════════════════════════════════════
local fv, _, fvd = verdictP({ Healing = 34, SpellDamage = 11, WeaponDps = 13.1 },
  { SpellPower = 30, WeaponDps = 19.8 },
  "PALADIN", "holy", "leveling", 39, POOL)
check(fv == "TRADE_OFF", "F. with nothing set aside, the gain fence does "
  .. "not engage — the leveling veto converts the pair instead (got "
  .. tostring(fv) .. ")")
check(type(fvd) == "table" and not fvd.gainFenced
    and type(fvd.levelingVetoed) == "table",
  "F. the detail credits the veto, not the gain fence")

-- ═══════════════════════════════════════════════════════════════════════════════
-- G. THE TWO FENCES STAY DISTINCT, and the named Warrior rule is
--    not gain-fenced.
-- ═══════════════════════════════════════════════════════════════════════════════
-- Mightie's Prot pair with a Stamina pool in hand: the LOSS fence
-- blocks the −20 Strength, the walk answers Trade-off itself, and
-- the gain fence has nothing to convert.
local gv, _, gd = verdictP({ Stamina = 10 }, { Strength = 20 },
  "WARRIOR", "prot", "dungeon", 60, { Strength = 150, Stamina = 100 })
check(gv == "TRADE_OFF", "G. Prot: the loss-fenced pair still reads Trade-off "
  .. "(got " .. tostring(gv) .. ")")
check(type(gd) == "table" and type(gd.poolFenced) == "table"
    and not gd.gainFenced,
  "G. Prot: the detail blames the loss fence, not the gain fence")
-- The named pair (Strength over Agility) is a separate ruling: even
-- with pools for both stats, no profile set-aside happens, so the
-- gain fence cannot engage.
local wv = verdictP({ Strength = 1 }, { Agility = 50 },
  "WARRIOR", "arms", "dungeon", 60, { Strength = 1000, Agility = 100 })
check(wv == "UPGRADE", "G. Arms: the named pair is not gain-fenced (got "
  .. tostring(wv) .. ")")

-- H. B4-18 Option A: nil candStats / eqStats must not raise in leveling
--    context with a SpellDamage pool, and must still keep pre-fold
--    SpellPower intact for healingAbsorbsSpellPower profiles (verified by A/F).
local okNilCand, nilCandV = pcall(verdictP, nil, HAMMER,
  "PALADIN", "holy", "leveling", 39, POOL)
check(okNilCand and type(nilCandV) == "string",
  "H. nil candStats in leveling context does not throw (got " .. tostring(nilCandV) .. ")")
local okNilEq, nilEqV = pcall(verdictP, ZWEI, nil,
  "PALADIN", "holy", "leveling", 39, POOL)
check(okNilEq and type(nilEqV) == "string",
  "H. nil eqStats in leveling context does not throw (got " .. tostring(nilEqV) .. ")")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: a small top-stat gain no longer forgives real losses"):format(checks))
