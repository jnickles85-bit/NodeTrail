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
-- THE DUNGEON HEALER ARM (Mightie, Dec 5, 2026, from live play on
-- v0.3.51). The same two cuff pairs stopped at Trade-off in Dungeon
-- on the same numbers that convert in Leveling, and his ruling
-- moved the 1-to-1 there too — for HEALER lists only (a profile
-- that ranks Healing): Intellect is worth more to a healer in a
-- dungeon than on the road (mana for long pulls, no drinking
-- between packs). Raid keeps 3-to-1 for every list, and Dungeon
-- keeps it for lists that do not rank Healing. The arm itself is
-- pinned in touchstone_dungeon_healer_tier_spec.lua; here, the two
-- pins it deliberately supersedes are updated in the open: G1 (a
-- gain between 1-to-1 and 3-to-1 on a Holy pair) now runs in Raid,
-- where that boundary still lives for a healer, and H5's Dungeon
-- leg now reads Upgrade, with a new Raid leg keeping the contrast
-- H5 was written to pin.
--
-- THE VETO ON THE TIER'S UPGRADE (Mightie, Dec 4, 2026, on the
-- 1-to-1 grid audit). The leveling veto's funnel comment always
-- claimed it catches an Upgrade "whatever exit produced it", but
-- its computation armed only on a dominant-stat gain — and a
-- mirror pair gains the dominated word by construction, so a
-- tier-converted pair rode past it carrying an unpriced damage
-- loss of any size. The audit counted 145 Leveling corpus pairs
-- the tier had upgraded over a −20 spell damage / −6 weapon DPS
-- loss nothing weighed (51 of them new at the 1-to-1; the other
-- 94 the tier had already converted at 3-to-1). His ruling: the
-- veto arms on the tier's Upgrade too — same arms, same
-- thresholds, same naming — and section H's live pairs stay
-- pinned with his full pools, spell damage included: their −2
-- loss is 2 of 54, under the veto's tenth, so both stand.
-- Section I pins the arming; the dominance path is untouched.
--
-- THE NARROW CATCH (Jeremy, Dec 5, 2026, from live play on
-- v0.3.52-beta). The catch as written above required BOTH (a) and
-- (b) — and his Silkstream Cuffs on Wolfsbane failed (b) alone:
-- the weapon swap halved his Healing pool (62 → 32), the −2
-- loss's share doubled past the +5 Intellect's, and the pair read
-- Downgrade beside a priced gain. His principle: a priced gain
-- plus a priced loss should never be Downgrade. The catch is
-- narrowed in the open: (b) no longer gates it — the fence
-- catches on (a) plus any set-aside gain, measured or not (a gain
-- in a word the pool carries no number for — SpellPower on a
-- Prot list, ArcanePower on Balance — could never even attempt
-- the compare; 184 corpus pairs sat in that bucket). The tier is
-- untouched and cannot convert a narrow catch: its test (i) is
-- the (b) compare against the named pair, which every such gain
-- has already failed, and an unmeasured gain gives the tier no
-- share to run on. Sections C and D are re-pinned below: the
-- pairs they kept at Downgrade for failing (b) now stop at the
-- fence's Trade-off, never higher. The live fixtures themselves
-- (the Wolfsbane pair, its hammer-state twin, the bucket-B Prot
-- pair, and the lopsided gain-orientation pair this fix must not
-- touch) are pinned in touchstone_narrow_fence_spec.lua.
--
-- THE RANK GATE AND THE COMBINED-TEST MARGIN (Jeremy, Dec 13,
-- 2026, from live play on v0.4.12-beta — three Prot pairs reading
-- "Upgrade — decided by Agility", Agility tenth of thirteen on
-- that list). The tier now converts only when (a) the qualifying
-- gain ranks in the TOP HALF of the profile's tier list, and
-- (b) test (ii)'s combined share is beaten by 5/4, not edged past
-- (Verdict.MIRROR_UPGRADE_COMBINED_NUM/DEN). The behaviour pins
-- live in touchstone_mirror_tier_gate_spec.lua; this spec's own
-- legs moved where the new fences reach: H1 Silkstream (1.19-to-1
-- against its combined losses) now stops at Trade-off — the
-- margin's named cost, accepted when 5/4 was chosen with
-- Windchaser (1.37-to-1, H2, still Upgrade) named as the pair
-- that had to stand; G5's boundary pair moved to a 150 Stamina
-- pool so its combined share clears the margin as well as the
-- old strict beat; H5's barely-over pair now stops at Trade-off
-- in Leveling (its Dungeon leg, where test (ii) has nothing to
-- weigh, still converts on test (i) alone).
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

-- Use PRIEST.holy (PR #401 preserves Spirit & Stamina below Healing Power
-- and Intellect; Maxroll PALADIN.holy leveling omits Spirit) so the 2-other-
-- losses mirror-fence invariant stays live.
local lv, lr, ld = verdictP(CUFFS, BRACERS, "PRIEST", "holy", "leveling", 39, POOL)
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
--    not the gate. (Since the narrow catch, Dec 5, the fence
--    reaches the pair either way — the catch no longer turns on
--    (b) — and the tier still stops it at Trade-off, so the gate
--    this section pins is unchanged.) The Spirit pool is set to 20 so the tier's test
--    (ii) fails here — Stamina and Spirit together (~13%) outweigh
--    the gain — and the pair stops at the fence's Trade-off, which
--    is the conversion this section pins; without that, the Dec 4
--    Leveling 1-to-1 would carry it on to Upgrade.)
-- ═══════════════════════════════════════════════════════════════════════════════
local b20 = verdictP(CUFFS, BRACERS, "PRIEST", "holy", "leveling", 39,
  { Healing = 20, Intellect = 80, Stamina = 117, Spirit = 20 })
check(b20 == "TRADE_OFF", "B. a loss of exactly a tenth (2 on 20) converts "
  .. "(got " .. tostring(b20) .. ")")
local b19 = verdictP(CUFFS, BRACERS, "PRIEST", "holy", "leveling", 39,
  { Healing = 19, Intellect = 60, Stamina = 117, Spirit = 105 })
check(b19 == "NOT_UPGRADE", "B. a loss over a tenth (2 on 19) keeps the "
  .. "Downgrade (got " .. tostring(b19) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. NO POOL READ ON THE LOSS, NO CONVERSION: an unmeasured loss
--    cannot be called small. An unmeasured gain is a different
--    matter since the narrow catch (Dec 5): it cannot qualify
--    for the tier — there is no share to run the tier's tests
--    on — but it no longer bars the catch, and the pair stops
--    at Trade-off with the gain's missing measure named.
-- ═══════════════════════════════════════════════════════════════════════════════
local c1 = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "leveling", 39,
  { Intellect = 134, Stamina = 117, Spirit = 105 })
check(c1 == "NOT_UPGRADE", "C. no Healing pool read: the plain rule stands "
  .. "(got " .. tostring(c1) .. ")")
local c2, c2r, c2d = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "leveling", 39,
  { Healing = 100, Stamina = 117, Spirit = 105 })
check(c2 == "TRADE_OFF", "C. no Intellect pool read: the narrow catch "
  .. "hears the gain anyway — Trade-off (got " .. tostring(c2) .. ")")
check(type(c2d) == "table" and type(c2d.mirrorFenced) == "table"
    and c2d.mirrorFenced.gainWord == "Intellect"
    and c2d.mirrorFenced.gain == 9
    and c2d.mirrorFenced.gainPool == nil
    and c2d.mirrorFenced.narrowCatch == true
    and not c2d.mirrorUpgraded,
  "C. the detail records the narrow catch (the unmeasured gain, "
  .. "no pool) and no tier conversion")
check(type(c2r) == "string"
    and c2r:find("has no pool read to weigh it against", 1, true) ~= nil,
  "C. the line names the gain's missing pool read (got "
  .. tostring(c2r) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. NO QUALIFYING GAIN: no priced gain below beats the loss in
--    pool terms — one smaller, one exactly equal. Before the
--    narrow catch (Dec 5) these pairs kept the Downgrade; now
--    the fence hears them and they stop at its Trade-off. The
--    tier still cannot convert them: its test (i) is the
--    compare both gains just failed.
-- ═══════════════════════════════════════════════════════════════════════════════
-- +2 Intellect on a 134 pool (≈1.5%) against the same −2 Healing (2%).
local d1, _, d1d = verdictP({ Intellect = 2, Armor = 25, Agility = 2 }, BRACERS,
  "PALADIN", "holy", "leveling", 39, POOL)
check(d1 == "TRADE_OFF", "D. a lower gain smaller in pool terms than "
  .. "the loss converts at the fence, and no higher (got "
  .. tostring(d1) .. ")")
check(type(d1d) == "table" and type(d1d.mirrorFenced) == "table"
    and d1d.mirrorFenced.narrowCatch == true
    and not d1d.mirrorUpgraded,
  "D. the detail records the narrow catch, not the tier")
-- +2 Intellect on a 100 pool is exactly the loss's fraction (2%):
-- strictly more is required for the tier, and it is not there.
local d2, _, d2d = verdictP({ Intellect = 2, Armor = 25, Agility = 2 }, BRACERS,
  "PALADIN", "holy", "leveling", 39,
  { Healing = 100, Intellect = 100, Stamina = 117, Spirit = 105 })
check(d2 == "TRADE_OFF", "D. a lower gain equal in pool terms to the "
  .. "loss converts at the fence, and no higher (got "
  .. tostring(d2) .. ")")
check(type(d2d) == "table" and type(d2d.mirrorFenced) == "table"
    and d2d.mirrorFenced.narrowCatch == true
    and not d2d.mirrorUpgraded,
  "D. the equal-share pair is likewise the narrow catch's, "
  .. "not the tier's")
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
-- Pair A in Dungeon read Upgrade here until the REVERSE TIER
-- landed (change 2, Jeremy, Dec 5, 2026, flat 1-to-1): the folded
-- +4 Healing gain is 4% of its pool, the Spirit −8 loss is 7.6% of
-- its own, so the gain does not beat the loss and the pair demotes.
-- The mirror fence is still not blamed for it — the demotion is the
-- reverse tier's mark, and there is no mirror mark.
local adv, _, add = verdictP(ZWEI, HAMMER, "PALADIN", "holy", "dungeon", 39, APOOL)
check(adv == "TRADE_OFF", "F. Pair A, Dungeon: the reverse tier demotes "
  .. "the old Upgrade (got " .. tostring(adv) .. ")")
check(type(add) == "table" and not add.mirrorFenced
    and type(add.reverseTiered) == "table"
    and add.reverseTiered.lossWord == "Spirit",
  "F. Pair A, Dungeon: the demotion is the reverse tier's (Spirit), "
  .. "mirror not blamed")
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
-- profile-derived one, so the mirror fence does not catch it: that
-- is this check's point, and it stands. RE-ADJUDICATED at
-- v0.3.62-beta (Jeremy's ruling, Dec 5, 2026): the pair read plain
-- Downgrade until the fence extension landed; the extension hears
-- exactly this shape — a plain-walk Downgrade the mirror fence did
-- not convert, its deciding loss (Strength −5, 5% of its pool)
-- within a tenth, every priced loss within a tenth, a priced gain
-- (Agility) present — so the pair now converts under the extension,
-- with the extension's paper and still no mirror mark.
local wv, _, wd = verdictP({ Agility = 50 }, { Strength = 5 },
  "WARRIOR", "arms", "dungeon", 60, { Strength = 100, Agility = 100 })
check(wv == "TRADE_OFF" and not (type(wd) == "table" and wd.mirrorFenced)
    and type(wd) == "table" and type(wd.fenceExtended) == "table",
  "F. Arms reversed: not mirror-fenced; the fence extension converts "
  .. "it instead (got " .. tostring(wv) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- G. THE UPGRADE TIER'S BOUNDARIES AT 3-TO-1. Both tests must clear;
--    either one failed, the pair stays the mirror fence's Trade-off.
--    Since Dec 4 the 3-to-1 rules in Dungeon and Raid and at 60;
--    Leveling below 60 uses the 1-to-1 of section H. Since Dec 5 a
--    Dungeon HEALER list uses that 1-to-1 too (the header's arm), so
--    the section splits by what each check pins: G1 pins test (i)'s
--    3-to-1 boundary and now runs in Raid, the one context where it
--    still binds a healer; G2 pins test (ii) and stays in Dungeon —
--    its gate is the combined other losses, which the arm does not
--    touch, and its pair clears either multiple; G3 pins the
--    conversion itself in Dungeon, which either multiple reaches;
--    G4/G5 pin test (ii)'s strictness on a Stamina loss, which only
--    the below-60 Leveling list ranks, so they stay in Leveling at
--    39, where the multiple does not touch what they measure.
-- ═══════════════════════════════════════════════════════════════════════════════
-- G1. The gain beats the loss but not 3-to-1: +9 Intellect on a 300
--     pool is 3%, against the same 2% Healing loss. The mirror fence
--     fires (3 > 2); the tier does not (3 < 3×2).
local g1, _, g1d = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "raid", 39,
  { Healing = 100, Intellect = 300, Stamina = 117, Spirit = 105 })
check(g1 == "TRADE_OFF" and type(g1d) == "table"
    and type(g1d.mirrorFenced) == "table" and not g1d.mirrorUpgraded,
  "G. a gain between 1-to-1 and 3-to-1 against the loss stays Trade-off "
  .. "where the 3-to-1 still rules a healer — Raid (got " .. tostring(g1) .. ")")
-- G2. The gain clears the multiple but the other losses outweigh
--     it: Pair B
--     with a 20 Spirit pool — the −2 Spirit is 10% of it, which alone
--     beats the ~7% Intellect gain (since PR 2 the Dungeon healer
--     list ranks Stamina last, so the pair's −6 Stamina counts
--     there too; on the Leveling list the pair's ~13% combined
--     share failed it too, section H6's shape).
local g2, _, g2d = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "dungeon", 39,
  { Healing = 100, Intellect = 134, Stamina = 117, Spirit = 20 })
check(g2 == "TRADE_OFF" and type(g2d) == "table"
    and type(g2d.mirrorFenced) == "table" and not g2d.mirrorUpgraded,
  "G. the multiple cleared but the combined other losses beat the gain: "
  .. "Trade-off (got " .. tostring(g2) .. ")")
-- G3. Exactly 3-to-1 converts: +9 Intellect on a 150 pool is 6%, the
--     2% loss three times over; the counted other losses stay under
--     it with the margin to spare (Spirit ~2%; since PR 2 the
--     Dungeon list ranks Stamina too, so the Stamina pool stands
--     at 300 here — the −6 is 2%, and the combined ~4% clears
--     6 / 5/4; at the old 117 pool the combined ~7% would fail
--     test (ii) outright and the leg would pin the wrong test).
local g3, _, g3d = verdictP(CUFFS, BRACERS, "PALADIN", "holy", "dungeon", 39,
  { Healing = 100, Intellect = 150, Stamina = 300, Spirit = 105 })
check(g3 == "UPGRADE" and type(g3d) == "table"
    and type(g3d.mirrorUpgraded) == "table",
  "G. a gain of exactly 3-to-1 against the loss converts (got "
  .. tostring(g3) .. ")")
-- G4/G5. The combined test is strict: a pair whose only other loss is
--     −6 Stamina, the gain exactly 3-to-1 (Intellect pool 150, 6%).
--     On a 100 Stamina pool the other loss is also 6% — equal does not
--     beat. On a 150 pool it is 4% — beaten by half again, clear of
--     the 5/4 margin (Dec 13, 2026) as well as the old strict beat,
--     and the pair upgrades. (A 120 pool — 5%, a 1.20-to-1 edge —
--     converted before the margin; it now stops at Trade-off, the
--     margin's whole point.) These run in Leveling at 39, the only
--     list that ranks Stamina; test (ii)'s strictness is the same
--     under either multiple.
local NOSPIRIT = { Stamina = 6, SpellPower = 2, Armor = 19 }
local g4, _, g4d = verdictP(CUFFS, NOSPIRIT, "PALADIN", "holy", "leveling", 39,
  { Healing = 100, Intellect = 150, Stamina = 100, Spirit = 105 })
check(g4 == "TRADE_OFF" and type(g4d) == "table" and not g4d.mirrorUpgraded,
  "G. other losses exactly equal to the gain do not beat: Trade-off "
  .. "(got " .. tostring(g4) .. ")")
local g5, _, g5d = verdictP(CUFFS, NOSPIRIT, "PALADIN", "holy", "leveling", 39,
  { Healing = 100, Intellect = 150, Stamina = 150, Spirit = 105 })
check(g5 == "UPGRADE" and type(g5d) == "table"
    and type(g5d.mirrorUpgraded) == "table",
  "G. other losses under the gain: Upgrade (got " .. tostring(g5) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- H. THE LEVELING 1-TO-1 (Mightie, Dec 4, 2026, live on the shipped
--    build). His two cuff pairs against the same equipped Elder's
--    Bracers of the Channeler, with his real pools of the day:
--    Intellect 123, Healing 62 (Stamina 117, Spirit 105 from his
--    sheet; SpellDamage 54 from the same snapshot — the pool his
--    Zweihander line measures its 19-point loss against and calls
--    35%). Holy Paladin, Leveling, 38. Both stopped at Trade-off
--    under the flat 3-to-1; his ruling stands them at Upgrade in
--    Leveling and leaves them Trade-off in Raid. (Dec 13, 2026:
--    the combined-test margin took Silkstream back to Trade-off —
--    its gain beats the combined Stamina loss only 1.19-to-1
--    against the demanded 5/4 — while Windchaser, 1.37-to-1,
--    stands; H1 below is pinned at its new read.) The spell-damage
--    pool rides along because the veto now arms on the tier (see
--    the header): both pairs lose the bracers' 2 spell damage, and
--    2 of 54 (≈4%) is under the veto's tenth, so both Upgrades
--    stand — pinned below, not just expected.
-- ═══════════════════════════════════════════════════════════════════════════════
local SILK = { Intellect = 5, Spirit = 2, Armor = 22 }
local LPOOL = { Healing = 62, Intellect = 123, Stamina = 117, Spirit = 105,
  SpellDamage = 54 }

-- H1. Silkstream Cuffs: +5 Intellect (5/123 ≈ 4.07%) and +2 Spirit
--     against −2 Healing (2/62 ≈ 3.23%) — a 1.26-to-1 ratio against
--     the deciding loss. The pair's only other priced loss is the
--     −4 Stamina the bracers carry (4/117 ≈ 3.42%), which the gain's
--     share also beats — but only 1.19-to-1, and since Dec 13, 2026
--     test (ii) demands 5/4: the pair now stops at Trade-off, the
--     margin's named cost (see the header). It converted from the
--     Dec 4 ruling until the margin; H2 below (1.37-to-1 against
--     its combined losses) still stands.
local h1, h1r, h1d = verdictP(SILK, BRACERS, "PALADIN", "holy", "leveling", 38, LPOOL)
print(("H. Silkstream, Leveling: %s — %s"):format(tostring(h1), tostring(h1r)))
check(h1 == "TRADE_OFF", "H. Silkstream, Leveling: the gain clears "
  .. "the Leveling 1-to-1 but beats the combined other loss only "
  .. "1.19-to-1, under the 5/4 margin — Trade-off (got "
  .. tostring(h1) .. ")")
check(type(h1d) == "table" and type(h1d.mirrorFenced) == "table"
    and h1d.mirrorFenced.gainWord == "Intellect" and h1d.mirrorFenced.gain == 5
    and not h1d.mirrorUpgraded,
  "H. Silkstream: the fence records the gain and the tier does "
  .. "not convert it")
check(type(h1d) == "table" and not h1d.levelingVetoed,
  "H. Silkstream: no veto — the veto arms only on a conversion "
  .. "the tier no longer makes")
check(type(h1r) == "string" and h1r:find("3% of the 62 Healing", 1, true) ~= nil
    and h1r:find("4% of the 123 Intellect", 1, true) ~= nil
    and h1r:find("but you'd give up 3% of your Stamina, so the pair is not an upgrade", 1, true) ~= nil
    and h1r:find("the pair is an upgrade", 1, true) == nil,
  "H. Silkstream: the line names the combined loss that failed "
  .. "the margin (got " .. tostring(h1r) .. ")")

-- H2. Windchaser Cuffs: +9 Intellect (9/123 ≈ 7.32%) against the
--     same −2 Healing — a 2.27-to-1 ratio. The other losses are
--     −4 Stamina and −2 Spirit, ≈5.32% combined, under the gain.
local h2, h2r, h2d = verdictP(CUFFS, BRACERS, "PRIEST", "holy", "leveling", 38, LPOOL)
print(("H. Windchaser, Leveling: %s — %s"):format(tostring(h2), tostring(h2r)))
check(h2 == "UPGRADE", "H. Windchaser, Leveling: a 2.27-to-1 gain "
  .. "clears the Leveling 1-to-1 and the combined test — Upgrade (got "
  .. tostring(h2) .. ")")
check(type(h2d) == "table" and type(h2d.mirrorUpgraded) == "table"
    and type(h2d.mirrorUpgraded.others) == "table"
    and #h2d.mirrorUpgraded.others == 2,
  "H. Windchaser: the tier records both other losses it outweighed")
check(type(h2d) == "table" and not h2d.levelingVetoed,
  "H. Windchaser: no veto — the same −2 spell damage on the same "
  .. "54 pool (≈4%) is under the veto's tenth, so the tier's "
  .. "Upgrade stands")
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

-- H5. Barely over 1-to-1: Silkstream on a 140 Intellect pool — the
--     gain's share (3.57%) only just beats the −4 Stamina share
--     (3.42%), a 1.04-to-1 edge against the combined loss. Before
--     Dec 13, 2026 that edge converted in Leveling; the 5/4 margin
--     now stops it there — the margin's textbook case. Dungeon
--     read Upgrade until PR 2 (Dec 13, 2026): the old Dungeon list
--     ranked no Stamina, so test (ii) had nothing to weigh and
--     test (i) at 1-to-1 (the Dec 5 healer arm) was the whole
--     gate. PR 2's Dungeon healer lists rank Stamina last, so the
--     −4 Stamina counts there now and the same margin stops the
--     pair in Dungeon too. Raid keeps the 3-to-1 and the pair
--     stays Trade-off there.
local H5POOL = { Healing = 62, Intellect = 140, Stamina = 117, Spirit = 105 }
local h5 = verdictP(SILK, BRACERS, "PALADIN", "holy", "leveling", 38, H5POOL)
check(h5 == "TRADE_OFF", "H. a gain barely over 1-to-1 that edges "
  .. "the combined other losses stops at Trade-off in Leveling "
  .. "under the 5/4 margin (got " .. tostring(h5) .. ")")
local h5d = verdictP(SILK, BRACERS, "PALADIN", "holy", "dungeon", 38, H5POOL)
check(h5d == "TRADE_OFF", "H. the same pair in Dungeon now stops "
  .. "too — PR 2 ranks Stamina on the Dungeon healer list, so "
  .. "test (ii) weighs it there (got " .. tostring(h5d) .. ")")
local h5r = verdictP(SILK, BRACERS, "PALADIN", "holy", "raid", 38, H5POOL)
check(h5r == "TRADE_OFF", "H. the same pair in Raid stays Trade-off "
  .. "under the 3-to-1 (got " .. tostring(h5r) .. ")")

-- H6. Test (ii) still gates in Leveling, and its failure is named:
--     Windchaser with a 20 Spirit pool — Stamina and Spirit together
--     (≈13.42%) outweigh the 7.32% gain, so the pair stays Trade-off
--     and the line says what failed it.
local h6, h6r, h6d = verdictP(CUFFS, BRACERS, "PRIEST", "holy", "leveling", 38,
  { Healing = 62, Intellect = 123, Stamina = 117, Spirit = 20 })
check(h6 == "TRADE_OFF" and type(h6d) == "table"
    and type(h6d.mirrorFenced) == "table" and not h6d.mirrorUpgraded,
  "H. Windchaser with heavy other losses: test (ii) still gates in "
  .. "Leveling — Trade-off (got " .. tostring(h6) .. ")")
check(type(h6r) == "string" and h6r:find("adds up to 13%", 1, true) ~= nil
    and h6r:find("so the pair is not an upgrade", 1, true) ~= nil,
  "H. the (ii) failure is named on the Leveling line (got "
  .. tostring(h6r) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- I. THE LEVELING VETO ON THE TIER'S UPGRADE (Mightie, Dec 4, 2026,
--    on the 1-to-1 grid audit). The corpus's damage arm bolted onto
--    the Windchaser pair: the candidate carries 5 spell damage and
--    10.0 weapon DPS against the equipped side's 25 and 16.0 (the
--    bracers' own +2 rides on top of the 25, so the spell-damage
--    loss the veto measures is 22). On his real pools that is 22 of
--    54 (41%) and 6.0 of the equipped 16.0 (38%) — both arms over
--    the tenth, neither priced by Holy. The tier converts the pair
--    exactly as in H2; the veto now converts it back, naming the
--    larger share. On the pre-fix branch head this section's I1/I2
--    read Upgrade — the hole, in the reported shape.
-- ═══════════════════════════════════════════════════════════════════════════════
local CUFFS_SD = { Intellect = 9, Armor = 25, Agility = 2,
  SpellDamage = 5, WeaponDps = 10.0 }
local BRACERS_SD = { Stamina = 4, Spirit = 2, SpellPower = 2, Armor = 19,
  SpellDamage = 25, WeaponDps = 16.0 }

local i1, i1r, i1d = verdictP(CUFFS_SD, BRACERS_SD, "PALADIN", "holy",
  "leveling", 38, LPOOL)
print(("I. cuffs with the damage arm, Leveling: %s — %s")
  :format(tostring(i1), tostring(i1r)))
check(i1 == "TRADE_OFF", "I. a tier Upgrade carrying a 41% "
  .. "spell-damage loss is vetoed back to Trade-off in Leveling "
  .. "(got " .. tostring(i1) .. ")")
check(type(i1d) == "table" and type(i1d.levelingVetoed) == "table"
    and i1d.levelingVetoed.word == "SpellDamage"
    and i1d.levelingVetoed.loss == 22 and i1d.levelingVetoed.pool == 54,
  "I. the detail records the veto (the spell damage, 22 of 54 — "
  .. "the larger of the two tripping shares)")
check(type(i1d) == "table" and type(i1d.mirrorFenced) == "table"
    and not i1d.mirrorUpgraded,
  "I. the mirror fence is still credited; the tier's Upgrade is "
  .. "not — the veto, not the tier, has the last word")
check(type(i1r) == "string"
    and i1r:find("41% of the 54 Spell Damage", 1, true) ~= nil
    and i1r:find("more than a tenth", 1, true) ~= nil
    and i1r:find("this spec does not price it", 1, true) ~= nil,
  "I. the converted line names the veto in the veto's own style — "
  .. "the loss, its share, its pool (got " .. tostring(i1r) .. ")")
check(type(i1d) == "table" and type(i1d.tradeOffText) == "string"
    and i1d.tradeOffText:find("+Intellect", 1, true) ~= nil
    and i1d.tradeOffText:find("Spell Damage", 1, true) ~= nil,
  "I. the sized text names the tier's gain against the damage loss")

-- I2. A gain no multiple argues with — +30 Intellect, 24% of its
--     pool against the same −2 Healing — is still vetoed in
--     Leveling, and still an Upgrade in Dungeon, where the veto
--     does not bind: the conversion is the veto's, not the tier's.
local BIGCUFFS_SD = { Intellect = 30, Armor = 25, Agility = 2,
  SpellDamage = 5, WeaponDps = 10.0 }
local i2, _, i2d = verdictP(BIGCUFFS_SD, BRACERS_SD, "PALADIN", "holy",
  "leveling", 38, LPOOL)
check(i2 == "TRADE_OFF" and type(i2d) == "table"
    and type(i2d.levelingVetoed) == "table",
  "I. the big-gain pair in Leveling: vetoed (got " .. tostring(i2) .. ")")
local i2b, _, i2bd = verdictP(BIGCUFFS_SD, BRACERS_SD, "PALADIN", "holy",
  "dungeon", 38, LPOOL)
check(i2b == "UPGRADE" and type(i2bd) == "table"
    and type(i2bd.mirrorUpgraded) == "table" and not i2bd.levelingVetoed,
  "I. the same pair in Dungeon: the tier's Upgrade stands, no veto "
  .. "(got " .. tostring(i2b) .. ")")

-- I3. A PROFILE THAT PRICES DAMAGE keeps its current handling:
--    Arcane's deciding word is spell damage itself, so the pair is
--    the tier's own business and the veto never arms — the −2 loss
--    (7% of 30) against +10 Crit (7% of 140) converts at the
--    Leveling 1-to-1, unvetoed, exactly as before this fix.
-- Use ROGUE.combat leveling (WeaponDps > Agility > ...): Maxroll Mage Arcane
-- leveling puts Spirit in the bottom half, so mirror_tier_gate stops it.
-- On Combat Rogue leveling, WeaponDps is a priced damage word and Agility sits
-- in the top half, so the 1-to-1 tier Upgrade stands unvetoed.
local i3, _, i3d = verdictP({ WeaponDps = 48, Agility = 50 },
  { WeaponDps = 50, Agility = 40 }, "ROGUE", "combat", "leveling", 39,
  { WeaponDps = 30, Agility = 100 })
check(i3 == "UPGRADE" and type(i3d) == "table"
    and type(i3d.mirrorUpgraded) == "table" and not i3d.levelingVetoed,
  "I. Arcane: a pricing profile's tier Upgrade is not vetoed (got "
  .. tostring(i3) .. ")")

-- I4. RAID: the veto is a Leveling rule. The I1 pair there stops
--     at the mirror fence's own Trade-off under the 3-to-1, and
--     the veto neither fires nor lends the pair its wording.
local i4, i4r, i4d = verdictP(CUFFS_SD, BRACERS_SD, "PALADIN", "holy",
  "raid", 38, LPOOL)
check(i4 == "TRADE_OFF" and type(i4d) == "table"
    and type(i4d.mirrorFenced) == "table" and not i4d.levelingVetoed
    and type(i4r) == "string"
    and i4r:find("this spec does not price it", 1, true) == nil,
  "I. Raid: the mirror fence's Trade-off, unvetoed and unrenamed "
  .. "(got " .. tostring(i4) .. ")")

-- I5. CONVERSIONS ONLY: a pair the tier itself stops — Windchaser
--     with a 20 Spirit pool, where test (ii) fails as in H6 —
--     keeps the mirror fence's line even with the damage arm
--     attached. The veto names only the Upgrades it converts.
local i5, i5r, i5d = verdictP(CUFFS_SD, BRACERS_SD, "PRIEST", "holy",
  "leveling", 38,
  { Healing = 62, Intellect = 123, Stamina = 117, Spirit = 20,
    SpellDamage = 54 })
check(i5 == "TRADE_OFF" and type(i5d) == "table"
    and type(i5d.mirrorFenced) == "table" and not i5d.levelingVetoed
    and type(i5r) == "string"
    and i5r:find("so the pair is not an upgrade", 1, true) ~= nil
    and i5r:find("this spec does not price it", 1, true) == nil,
  "I. a pair already at Trade-off is not re-worded by the veto "
  .. "(got " .. tostring(i5) .. ")")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: a small top-stat loss no longer settles a pair against a bigger gain below it"):format(checks))
