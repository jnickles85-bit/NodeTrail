-- touchstone_mirror_fence_spec.lua — the mirror fence (Mightie,
-- Dec 3, 2026: "when the top-stat loss is a tenth of its pool or less
-- and a priced stat below it gains more, in pool terms, than the top
-- stat lost, the pair reads Trade-off, not Downgrade").
--
-- THE GAP IT CLOSES. The top-stat rule has no sense of proportion in
-- the loss direction either: a loss on the deciding stat, however
-- small, settles the pair as a Downgrade, and no gain below it — however
-- large against its own pool — is heard. Mightie's own Pair B showed
-- it: Windchaser Cuffs (+9 Intellect) against his equipped Elder's
-- Bracers of the Channeler read Downgrade, decided by Healing Power,
-- over a −2 Healing loss — about −1.6 HP on a Holy Light — against
-- +9 Intellect, nearly 8% of his whole Intellect pool. The gain fence
-- (touchstone_gain_fence_spec.lua) fenced the mirror image the same
-- evening: a small top-stat GAIN no longer forgives big losses. This
-- fence is the other direction, under the same discipline: exact
-- compares, profile-derived dominance only (the named Warrior map is
-- not mirror-fenced), no context gate, and no damage term — weapon
-- DPS is not a priced stat and never qualifies as the bigger gain.
--
-- THE RULE. Where a candidate would read Downgrade by profile
-- dominance because it loses the deciding (top) stat, the pair reads
-- Trade-off instead when BOTH: (a) the deciding stat's loss is a
-- tenth or less of its pool (no pool read — no conversion: there is
-- nothing to measure the loss against); and (b) at least one priced
-- stat below it gains, in pool terms (gain ÷ its pool), strictly
-- more than the deciding stat lost (loss ÷ its pool). A gaining stat
-- with no pool cannot qualify. The verdict line names the veto with
-- its pool percentages, so the decisive numbers are on the line
-- itself.
--
-- This spec drives Verdict.orderVerdict directly, the seam the
-- dominance and gain-fence specs use.
--
-- Run from the repo root:  lua5.1 tests/touchstone_mirror_fence_spec.lua

local here = (arg and arg[0] or "tests/touchstone_mirror_fence_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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
check(type(V.MIRROR_FENCE_NUM) == "number" and type(V.MIRROR_FENCE_DEN) == "number",
  "Verdict.MIRROR_FENCE_NUM/DEN exist (the mirror fence's fraction)")

local function spec(class, key, ctx, level)
  return { class = class, weightsKey = key, level = level, context = ctx }
end
local function verdictP(cand, eq, class, key, ctx, level, pool)
  local s = spec(class, key, ctx, level)
  return V.orderVerdict(cand, eq, s, nil, V.profileFor(s), nil, pool)
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. THE PROOF PAIR B (Mightie's own, Dec 3, 2026). Holy Paladin, 39.
--    Candidate: Windchaser Cuffs (+9 Intellect, +6 Armor, +2 Agility).
--    Equipped: Elder's Bracers of the Channeler (+4 Stamina, +2
--    Spirit, +2 damage-and-healing — SpellPower 2, which folds to
--    Healing, as the hammer did in the gain-fence spec).
--    Pools from his character sheet: Intellect 134, Stamina 117,
--    Spirit 105; Healing 100 stubbed, as in the gain-fence spec.
--    The swap: −2 Healing (2% of its pool) against +9 Intellect
--    (≈7% of its pool), with −4 Stamina and −2 Spirit the real costs.
-- ═══════════════════════════════════════════════════════════════════════════════
local CUFFS = { Intellect = 9, Armor = 25, Agility = 2 }
local BRACERS = { Stamina = 4, Spirit = 2, SpellPower = 2, Armor = 19 }
local POOL = { Healing = 100, Intellect = 134, Stamina = 117, Spirit = 105 }

local lv, lr, ld = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "leveling", 39, POOL)
print(("A. proof pair B, Leveling: %s — %s"):format(tostring(lv), tostring(lr)))
check(lv == "TRADE_OFF", "A. Leveling: a −2 Healing loss does not settle "
  .. "the pair against +9 Intellect (got " .. tostring(lv) .. ")")
check(type(ld) == "table" and type(ld.mirrorFenced) == "table"
    and ld.mirrorFenced.word == "Healing" and ld.mirrorFenced.loss == 2
    and ld.mirrorFenced.pool == 100 and ld.mirrorFenced.gainWord == "Intellect"
    and ld.mirrorFenced.gain == 9 and ld.mirrorFenced.gainPool == 134,
  "A. Leveling: the detail records the mirror fence (the small loss and "
  .. "the bigger gain it caught)")
check(type(ld) == "table" and ld.orderOutcome == "trade-off",
  "A. Leveling: the detail's outcome is the trade-off it became")
check(not (type(ld) == "table" and ld.gainFenced),
  "A. Leveling: the gain fence is not blamed for the mirror's conversion")
-- The veto is named on the line itself, with pool percentages.
check(type(lr) == "string" and lr:find("2% of the 100 Healing", 1, true) ~= nil
    and lr:find("7% of the 134 Intellect", 1, true) ~= nil,
  "A. Leveling: the reason names the veto with pool percentages — the "
  .. "~2% Healing loss and the ~7% Intellect gain (got " .. tostring(lr) .. ")")
check(type(lr) == "string" and lr:find("does not settle it", 1, true) ~= nil,
  "A. Leveling: the reason names the fence (got " .. tostring(lr) .. ")")

-- The same pair in Dungeon: the ruling carries no context gate.
local dv, _, dd = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "dungeon", 39, POOL)
print(("A. proof pair B, Dungeon: %s"):format(tostring(dv)))
check(dv == "TRADE_OFF", "A. Dungeon: no context gate — the mirror fence "
  .. "binds there too (got " .. tostring(dv) .. ")")
check(type(dd) == "table" and type(dd.mirrorFenced) == "table",
  "A. Dungeon: the detail records the mirror fence")

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. THE LOSS GATE: a loss of exactly a tenth of its pool converts;
--    anything more keeps the Downgrade. (Pair B, Healing pool varied:
--    the loss is 2. The Intellect pool is set to 60 so the +9 gain,
--    15%, clears even the boundary loss's 10% — at the proof pair's
--    own 134 pool its 7% would not, which is condition (b) working,
--    not the gate.)
-- ═══════════════════════════════════════════════════════════════════════════════
local b20 = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "leveling", 39,
  { Healing = 20, Intellect = 60, Stamina = 117, Spirit = 105 })
check(b20 == "TRADE_OFF", "B. a loss of exactly a tenth (2 on 20) converts "
  .. "(got " .. tostring(b20) .. ")")
local b19 = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "leveling", 39,
  { Healing = 19, Intellect = 60, Stamina = 117, Spirit = 105 })
check(b19 == "NOT_UPGRADE", "B. a loss over a tenth (2 on 19) keeps the "
  .. "Downgrade (got " .. tostring(b19) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. NO POOL, NO CONVERSION: an unmeasured loss cannot be called
--    small, and an unmeasured gain cannot qualify.
-- ═══════════════════════════════════════════════════════════════════════════════
local c1 = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "leveling", 39,
  { Intellect = 134, Stamina = 117, Spirit = 105 })
check(c1 == "NOT_UPGRADE", "C. no Healing pool read: the plain rule stands "
  .. "(got " .. tostring(c1) .. ")")
local c2 = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "leveling", 39,
  { Healing = 100, Stamina = 117, Spirit = 105 })
check(c2 == "NOT_UPGRADE", "C. no Intellect pool read: the gain cannot "
  .. "qualify (got " .. tostring(c2) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. NO QUALIFYING GAIN: the bigger gain must be bigger IN POOL
--    TERMS, strictly.
-- ═══════════════════════════════════════════════════════════════════════════════
-- +2 Intellect on a 134 pool (≈1.5%) against the same −2 Healing (2%).
local d1 = verdictP({ Intellect = 2, Armor = 25, Agility = 2 }, BRACERS,
  "PALADIN", "holy", "leveling", 39, POOL)
check(d1 == "NOT_UPGRADE", "D. a lower gain smaller in pool terms than the "
  .. "loss does not convert (got " .. tostring(d1) .. ")")
-- +2 Intellect on a 100 pool is exactly the loss's fraction (2%):
-- strictly more is required.
local d2 = verdictP({ Intellect = 2, Armor = 25, Agility = 2 }, BRACERS,
  "PALADIN", "holy", "leveling", 39,
  { Healing = 100, Intellect = 100, Stamina = 117, Spirit = 105 })
check(d2 == "NOT_UPGRADE", "D. a lower gain equal in pool terms to the loss "
  .. "does not convert (got " .. tostring(d2) .. ")")
-- Weapon DPS is not a priced stat: a pair whose only candidate gain
-- is DPS (both sides carrying a WeaponDps value, on a non-weapon
-- pair) gains nothing the fence can hear. DPS terms belong to weapon
-- swaps, judged on the weapon path — never to this fence.
local d3, _, d3d = verdictP({ WeaponDps = 20.0 }, { SpellPower = 2, WeaponDps = 10.0 },
  "PALADIN", "holy", "leveling", 39, POOL)
check(d3 == "NOT_UPGRADE", "D. a WeaponDps gain alone never qualifies — "
  .. "not a priced stat (got " .. tostring(d3) .. ")")
check(not (type(d3d) == "table" and d3d.mirrorFenced),
  "D. no mirror fence recorded on the DPS-only pair")

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. A BIG TOP-STAT LOSS keeps the Downgrade, whatever is gained
--    below it: −30 Healing on a 100 pool against the same +9
--    Intellect.
-- ═══════════════════════════════════════════════════════════════════════════════
local ev = verdictP({ Intellect = 9 }, { SpellPower = 30 },
  "PALADIN", "holy", "leveling", 39, POOL)
check(ev == "NOT_UPGRADE", "E. a −30 Healing loss is no small loss — "
  .. "Downgrade stands (got " .. tostring(ev) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- F. THE NEIGHBOURS ARE UNAFFECTED.
-- ═══════════════════════════════════════════════════════════════════════════════
-- Pair A (the gain fence's proof pair) still reads as the gain fence
-- left it, and the mirror fence is not blamed for it.
local ZWEI = { Intellect = 9, Healing = 34, SpellDamage = 11, WeaponDps = 13.1 }
local HAMMER = { Intellect = 11, Spirit = 8, SpellPower = 30, WeaponDps = 19.8 }
local APOOL = { Intellect = 114, Spirit = 105, Healing = 100, SpellDamage = 30 }
local av, _, ad = verdictP(ZWEI, HAMMER, "PALADIN", "holy", "leveling", 39, APOOL)
check(av == "TRADE_OFF" and type(ad) == "table" and type(ad.gainFenced) == "table"
    and not ad.mirrorFenced,
  "F. Pair A: still the gain fence's Trade-off, mirror not blamed (got "
  .. tostring(av) .. ")")
local adv = verdictP(ZWEI, HAMMER, "PALADIN", "holy", "dungeon", 39, APOOL)
check(adv == "UPGRADE", "F. Pair A, Dungeon: still an Upgrade (got "
  .. tostring(adv) .. ")")
-- A uniformly worse pair has no set-aside gain, so there is nothing
-- for the mirror fence to hear: plain Downgrade.
local fv, _, fd = verdictP({ Healing = 30 }, { Healing = 34, Intellect = 11 },
  "PALADIN", "holy", "leveling", 39, POOL)
check(fv == "NOT_UPGRADE" and not (type(fd) == "table" and fd.mirrorFenced),
  "F. uniformly worse: plain Downgrade, no mirror fence (got "
  .. tostring(fv) .. ")")
-- Mightie's Prot pair: the LOSS fence's Trade-off, not the mirror's.
local gv, _, gd = verdictP({ Stamina = 10 }, { Strength = 20 },
  "WARRIOR", "prot", "dungeon", 60, { Strength = 150, Stamina = 100 })
check(gv == "TRADE_OFF" and type(gd) == "table" and type(gd.poolFenced) == "table"
    and not gd.mirrorFenced,
  "F. Prot: the loss-fenced pair still blames the loss fence (got "
  .. tostring(gv) .. ")")
-- The named Warrior pair, reversed: Strength lost, Agility gained,
-- both with pools that would pass the mirror's tests — but the
-- set-aside is the NAMED map's, and the mirror fence reads only the
-- profile-derived one. Plain Downgrade.
local wv, _, wd = verdictP({ Agility = 50 }, { Strength = 5 },
  "WARRIOR", "arms", "dungeon", 60, { Strength = 100, Agility = 100 })
check(wv == "NOT_UPGRADE" and not (type(wd) == "table" and wd.mirrorFenced),
  "F. Arms reversed: the named pair is not mirror-fenced (got "
  .. tostring(wv) .. ")")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: a small top-stat loss no longer settles a pair against a bigger gain below it"):format(checks))
