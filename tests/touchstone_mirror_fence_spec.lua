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
-- THE UPGRADE TIER (Mightie, Dec 3, 2026, later still: Pair B "is an
-- upgrade, not a trade-off"). Where the mirror fence has caught a
-- pair, the conversion goes one step further — Trade-off becomes
-- Upgrade — when the qualifying gain clears two tests: (i) its share
-- of its pool is at least 3-to-1 against the deciding loss's share
-- (the 3-to-1 held only against the top stat); and (ii) that share
-- strictly beats the COMBINED share of the candidate's other priced
-- losses, each against its own pool. Either test failed, the pair
-- stays the mirror fence's Trade-off. Section G pins the tier and
-- its boundaries; section A's proof pair now reads Upgrade under it.
--
-- THE LEVELING MULTIPLE (Mightie, Dec 4, 2026, from live play on the
-- shipped build). The 3-to-1 proved too steep for the road: two of
-- his own cuff pairs — Silkstream (a 1.26-to-1 ratio) and Windchaser
-- (2.27-to-1) against the same equipped bracers, pools Intellect
-- 123 / Healing 62 — stopped at Trade-off though each gain's share
-- beat the loss's share and cleared test (ii). His ruling: in the
-- Leveling context, below 60, test (i) stands at 1-to-1, STRICTLY
-- greater (gain * pool > loss * gainPool — the mirror fence's own
-- qualifying compare, so in Leveling the tier's real gate is test
-- (ii)). Dungeon and Raid keep 3-to-1, and 60 keeps it everywhere.
-- The converted line names the multiple it used. Section G now pins
-- the 3-to-1 boundaries in Dungeon, where they still rule; section H
-- pins the Leveling 1-to-1 on his two live pairs.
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
check(type(V.MIRROR_UPGRADE_NUM) == "number" and type(V.MIRROR_UPGRADE_DEN) == "number"
    and V.MIRROR_UPGRADE_NUM / V.MIRROR_UPGRADE_DEN == 3,
  "Verdict.MIRROR_UPGRADE_NUM/DEN exist and stand at 3-to-1 (the upgrade tier)")
check(type(V.MIRROR_UPGRADE_LEVELING_NUM) == "number"
    and type(V.MIRROR_UPGRADE_LEVELING_DEN) == "number"
    and V.MIRROR_UPGRADE_LEVELING_NUM / V.MIRROR_UPGRADE_LEVELING_DEN == 1,
  "Verdict.MIRROR_UPGRADE_LEVELING_NUM/DEN exist and stand at 1-to-1 "
  .. "(the Leveling multiple, Dec 4)")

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
check(lv == "UPGRADE", "A. Leveling: the upgrade tier — a −2 Healing loss "
  .. "does not settle the pair against +9 Intellect, and the gain clears "
  .. "both tier tests, so the pair is an Upgrade (got " .. tostring(lv) .. ")")
check(type(ld) == "table" and type(ld.mirrorFenced) == "table"
    and ld.mirrorFenced.word == "Healing" and ld.mirrorFenced.loss == 2
    and ld.mirrorFenced.pool == 100 and ld.mirrorFenced.gainWord == "Intellect"
    and ld.mirrorFenced.gain == 9 and ld.mirrorFenced.gainPool == 134,
  "A. Leveling: the detail records the mirror fence (the small loss and "
  .. "the bigger gain it caught)")
check(type(ld) == "table" and type(ld.mirrorUpgraded) == "table"
    and ld.mirrorUpgraded.word == "Healing" and ld.mirrorUpgraded.loss == 2
    and ld.mirrorUpgraded.gainWord == "Intellect" and ld.mirrorUpgraded.gain == 9
    and type(ld.mirrorUpgraded.others) == "table"
    and #ld.mirrorUpgraded.others == 2,
  "A. Leveling: the detail records the upgrade tier (the deciding loss, "
  .. "the qualifying gain, and the two other losses it outweighed)")
check(type(ld) == "table" and ld.orderOutcome == "upgrade",
  "A. Leveling: the detail's outcome is the upgrade it became")
check(not (type(ld) == "table" and ld.gainFenced),
  "A. Leveling: the gain fence is not blamed for the mirror's conversion")
-- The tier is named on the line itself, with all three percentages:
-- the ~2% Healing loss, the ~7% Intellect gain, and the ~5% the
-- Stamina and Spirit losses add up to.
check(type(lr) == "string" and lr:find("2% of the 100 Healing", 1, true) ~= nil
    and lr:find("7% of the 134 Intellect", 1, true) ~= nil
    and lr:find("more than the 5% the", 1, true) ~= nil
    and lr:find("the pair is an upgrade", 1, true) ~= nil,
  "A. Leveling: the reason names the tier with its percentages — the "
  .. "~2% Healing loss, the ~7% Intellect gain, the ~5% combined other "
  .. "losses (got " .. tostring(lr) .. ")")
check(type(lr) == "string" and lr:find("does not settle it", 1, true) ~= nil,
  "A. Leveling: the reason names the fence (got " .. tostring(lr) .. ")")

-- The same pair in Dungeon: the ruling carries no context gate.
local dv, _, dd = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "dungeon", 39, POOL)
print(("A. proof pair B, Dungeon: %s"):format(tostring(dv)))
check(dv == "UPGRADE", "A. Dungeon: no context gate — the mirror fence "
  .. "and its upgrade tier bind there too (got " .. tostring(dv) .. ")")
check(type(dd) == "table" and type(dd.mirrorFenced) == "table"
    and type(dd.mirrorUpgraded) == "table",
  "A. Dungeon: the detail records the mirror fence and its upgrade tier")

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. THE LOSS GATE: a loss of exactly a tenth of its pool converts;
--    anything more keeps the Downgrade. (Pair B, Healing pool varied:
--    the loss is 2. The Intellect pool is set to 80 so the +9 gain,
--    11.25%, clears the boundary loss's 10% — at the proof pair's
--    own 134 pool its 7% would not, which is condition (b) working,
--    not the gate. The Spirit pool is set to 20 so the tier's test
--    (ii) fails here — Stamina and Spirit together (~13%) outweigh
--    the gain — and the pair stops at the fence's Trade-off, which
--    is the conversion this section pins; without that, the Dec 4
--    Leveling 1-to-1 would carry it on to Upgrade.)
-- ═══════════════════════════════════════════════════════════════════════════════
local b20 = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "leveling", 39,
  { Healing = 20, Intellect = 80, Stamina = 117, Spirit = 20 })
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

-- ═══════════════════════════════════════════════════════════════════════════════
-- G. THE UPGRADE TIER'S BOUNDARIES AT 3-TO-1. Both tests must clear;
--    either one failed, the pair stays the mirror fence's Trade-off.
--    Since Dec 4 the 3-to-1 rules in Dungeon and Raid and at 60;
--    Leveling below 60 uses the 1-to-1 of section H. The section
--    splits by what each check pins: G1–G3 pin test (i) and run in
--    Dungeon (the Dungeon list does not rank Stamina, so the pair's
--    counted other loss there is Spirit alone — the verdicts and
--    the boundary are unchanged); G4/G5 pin test (ii)'s strictness
--    on a Stamina loss, which only the below-60 Leveling list ranks,
--    so they stay in Leveling at 39, where the multiple does not
--    touch what they measure.
-- ═══════════════════════════════════════════════════════════════════════════════
-- G1. The gain beats the loss but not 3-to-1: +9 Intellect on a 300
--     pool is 3%, against the same 2% Healing loss. The mirror fence
--     fires (3 > 2); the tier does not (3 < 3×2).
local g1, _, g1d = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "dungeon", 39,
  { Healing = 100, Intellect = 300, Stamina = 117, Spirit = 105 })
check(g1 == "TRADE_OFF" and type(g1d) == "table"
    and type(g1d.mirrorFenced) == "table" and not g1d.mirrorUpgraded,
  "G. a gain between 1-to-1 and 3-to-1 against the loss stays Trade-off "
  .. "(got " .. tostring(g1) .. ")")
-- G2. The gain clears 3-to-1 but the other losses outweigh it: Pair B
--     with a 20 Spirit pool — the −2 Spirit is 10% of it, which alone
--     beats the ~7% Intellect gain (in Dungeon Stamina is unranked
--     and uncounted; on the Leveling list the pair's ~13% combined
--     share failed it too, section H6's shape).
local g2, _, g2d = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "dungeon", 39,
  { Healing = 100, Intellect = 134, Stamina = 117, Spirit = 20 })
check(g2 == "TRADE_OFF" and type(g2d) == "table"
    and type(g2d.mirrorFenced) == "table" and not g2d.mirrorUpgraded,
  "G. 3-to-1 cleared but the combined other losses beat the gain: "
  .. "Trade-off (got " .. tostring(g2) .. ")")
-- G3. Exactly 3-to-1 converts: +9 Intellect on a 150 pool is 6%, the
--     2% loss three times over; the counted other loss (Spirit, ~2%
--     in Dungeon) stays under it.
local g3, _, g3d = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "dungeon", 39,
  { Healing = 100, Intellect = 150, Stamina = 117, Spirit = 105 })
check(g3 == "UPGRADE" and type(g3d) == "table"
    and type(g3d.mirrorUpgraded) == "table",
  "G. a gain of exactly 3-to-1 against the loss converts (got "
  .. tostring(g3) .. ")")
-- G4/G5. The combined test is strict: a pair whose only other loss is
--     −6 Stamina, the gain exactly 3-to-1 (Intellect pool 150, 6%).
--     On a 100 Stamina pool the other loss is also 6% — equal does not
--     beat. On a 120 pool it is 5% — beaten, and the pair upgrades.
--     These run in Leveling at 39, the only list that ranks Stamina;
--     test (ii)'s strictness is the same under either multiple.
local NOSPIRIT = { Stamina = 6, SpellPower = 2, Armor = 19 }
local g4, _, g4d = verdictP(CUFFS, NOSPIRIT, "PALADIN", "holy", "leveling", 39,
  { Healing = 100, Intellect = 150, Stamina = 100, Spirit = 105 })
check(g4 == "TRADE_OFF" and type(g4d) == "table" and not g4d.mirrorUpgraded,
  "G. other losses exactly equal to the gain do not beat: Trade-off "
  .. "(got " .. tostring(g4) .. ")")
local g5, _, g5d = verdictP(CUFFS, NOSPIRIT, "PALADIN", "holy", "leveling", 39,
  { Healing = 100, Intellect = 150, Stamina = 120, Spirit = 105 })
check(g5 == "UPGRADE" and type(g5d) == "table"
    and type(g5d.mirrorUpgraded) == "table",
  "G. other losses under the gain: Upgrade (got " .. tostring(g5) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- H. THE LEVELING 1-TO-1 (Mightie, Dec 4, 2026, live on the shipped
--    build). His two cuff pairs against the same equipped Elder's
--    Bracers of the Channeler, with his real pools of the day:
--    Intellect 123, Healing 62 (Stamina 117, Spirit 105 from his
--    sheet). Holy Paladin, Leveling, 38. Both stopped at Trade-off
--    under the flat 3-to-1; his ruling stands them at Upgrade in
--    Leveling and leaves them Trade-off in Raid.
-- ═══════════════════════════════════════════════════════════════════════════════
local SILK = { Intellect = 5, Spirit = 2, Armor = 22 }
local LPOOL = { Healing = 62, Intellect = 123, Stamina = 117, Spirit = 105 }

-- H1. Silkstream Cuffs: +5 Intellect (5/123 ≈ 4.07%) and +2 Spirit
--     against −2 Healing (2/62 ≈ 3.23%) — a 1.26-to-1 ratio. The
--     pair's only other priced loss is the −4 Stamina the bracers
--     carry (4/117 ≈ 3.42%), which the gain's share also beats.
local h1, h1r, h1d = verdictP(SILK, BRACERS, "PALADIN", "holy", "leveling", 38, LPOOL)
print(("H. Silkstream, Leveling: %s — %s"):format(tostring(h1), tostring(h1r)))
check(h1 == "UPGRADE", "H. Silkstream, Leveling: a 1.26-to-1 gain "
  .. "clears the Leveling 1-to-1 and the combined test — Upgrade (got "
  .. tostring(h1) .. ")")
check(type(h1d) == "table" and type(h1d.mirrorUpgraded) == "table"
    and h1d.mirrorUpgraded.gainWord == "Intellect" and h1d.mirrorUpgraded.gain == 5
    and type(h1d.mirrorUpgraded.others) == "table"
    and #h1d.mirrorUpgraded.others == 1
    and h1d.mirrorUpgraded.others[1].word == "Stamina",
  "H. Silkstream: the tier records the gain and its one other loss "
  .. "(the −4 Stamina), which its share beats")
check(type(h1r) == "string" and h1r:find("3% of the 62 Healing", 1, true) ~= nil
    and h1r:find("4% of the 123 Intellect", 1, true) ~= nil
    and h1r:find("more than the 3% the Stamina", 1, true) ~= nil
    and h1r:find("a bigger share than the top stat loses", 1, true) ~= nil
    and h1r:find("the pair is an upgrade", 1, true) ~= nil
    and h1r:find("three times", 1, true) == nil,
  "H. Silkstream: the line names the 1-to-1 truthfully — a bigger "
  .. "share, never three times (got " .. tostring(h1r) .. ")")

-- H2. Windchaser Cuffs: +9 Intellect (9/123 ≈ 7.32%) against the
--     same −2 Healing — a 2.27-to-1 ratio. The other losses are
--     −4 Stamina and −2 Spirit, ≈5.32% combined, under the gain.
local h2, h2r, h2d = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "leveling", 38, LPOOL)
print(("H. Windchaser, Leveling: %s — %s"):format(tostring(h2), tostring(h2r)))
check(h2 == "UPGRADE", "H. Windchaser, Leveling: a 2.27-to-1 gain "
  .. "clears the Leveling 1-to-1 and the combined test — Upgrade (got "
  .. tostring(h2) .. ")")
check(type(h2d) == "table" and type(h2d.mirrorUpgraded) == "table"
    and type(h2d.mirrorUpgraded.others) == "table"
    and #h2d.mirrorUpgraded.others == 2,
  "H. Windchaser: the tier records both other losses it outweighed")
check(type(h2r) == "string" and h2r:find("7% of the 123 Intellect", 1, true) ~= nil
    and h2r:find("more than the 5% the", 1, true) ~= nil
    and h2r:find("a bigger share than the top stat loses", 1, true) ~= nil
    and h2r:find("three times", 1, true) == nil,
  "H. Windchaser: the line names the 1-to-1 truthfully (got "
  .. tostring(h2r) .. ")")

-- H3. The same two pairs in Raid keep the 3-to-1: both ratios fall
--     short of it, so both stay the mirror fence's Trade-off.
local h3a, _, h3ad = verdictP(SILK, BRACERS, "PALADIN", "holy", "raid", 38, LPOOL)
local h3b, _, h3bd = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "raid", 38, LPOOL)
check(h3a == "TRADE_OFF" and type(h3ad) == "table"
    and type(h3ad.mirrorFenced) == "table" and not h3ad.mirrorUpgraded,
  "H. Silkstream, Raid: the 3-to-1 still rules — Trade-off (got "
  .. tostring(h3a) .. ")")
check(h3b == "TRADE_OFF" and type(h3bd) == "table"
    and type(h3bd.mirrorFenced) == "table" and not h3bd.mirrorUpgraded,
  "H. Windchaser, Raid: the 3-to-1 still rules — Trade-off (got "
  .. tostring(h3b) .. ")")

-- H4. The level gate: at 60 the Leveling context keeps the 3-to-1
--     too, so Windchaser's 2.27-to-1 stops at Trade-off there.
local h4, _, h4d = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "leveling", 60, LPOOL)
check(h4 == "TRADE_OFF" and type(h4d) == "table" and not h4d.mirrorUpgraded,
  "H. Windchaser, Leveling at 60: the 1-to-1 is a below-60 rule — "
  .. "Trade-off (got " .. tostring(h4) .. ")")

-- H5. Barely over 1-to-1, the Leveling gate is test (ii) alone:
--     Silkstream on a 140 Intellect pool — the gain's share (3.57%)
--     only just beats the −4 Stamina share (3.42%). Leveling reads
--     Upgrade; Dungeon, under 3-to-1, reads Trade-off.
local H5POOL = { Healing = 62, Intellect = 140, Stamina = 117, Spirit = 105 }
local h5 = verdictP(SILK, BRACERS, "PALADIN", "holy", "leveling", 38, H5POOL)
check(h5 == "UPGRADE", "H. a gain barely over 1-to-1 that beats the "
  .. "combined other losses upgrades in Leveling (got " .. tostring(h5) .. ")")
local h5d = verdictP(SILK, BRACERS, "PALADIN", "holy", "dungeon", 38, H5POOL)
check(h5d == "TRADE_OFF", "H. the same pair in Dungeon stays Trade-off "
  .. "under the 3-to-1 (got " .. tostring(h5d) .. ")")

-- H6. Test (ii) still gates in Leveling, and its failure is named:
--     Windchaser with a 20 Spirit pool — Stamina and Spirit together
--     (≈13.42%) outweigh the 7.32% gain, so the pair stays Trade-off
--     and the line says what failed it.
local h6, h6r, h6d = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "leveling", 38,
  { Healing = 62, Intellect = 123, Stamina = 117, Spirit = 20 })
check(h6 == "TRADE_OFF" and type(h6d) == "table"
    and type(h6d.mirrorFenced) == "table" and not h6d.mirrorUpgraded,
  "H. Windchaser with heavy other losses: test (ii) still gates in "
  .. "Leveling — Trade-off (got " .. tostring(h6) .. ")")
check(type(h6r) == "string" and h6r:find("adds up to 13%", 1, true) ~= nil
    and h6r:find("stays a Trade-off", 1, true) ~= nil,
  "H. the (ii) failure is named on the Leveling line (got "
  .. tostring(h6r) .. ")")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: a small top-stat loss no longer settles a pair against a bigger gain below it"):format(checks))
