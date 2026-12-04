-- touchstone_sd_pool_spec.lua — the SpellDamage pool and the fences
-- (Jeremy, Dec 4, 2026, 07:26 ET: "Ship the full fold. Nobody ruled
-- spell-damage losses forgivable. The snapshot just couldn't see
-- them, and the Nov 30 doctrine covers them.")
--
-- THE GAP IT CLOSES. Every priced stat's losses were measured
-- against the character's pool by the Nov 30 pool fence — except
-- spell damage, because the totals snapshot never read it: no
-- GetSpellBonusDamage call existed, so totals carried no
-- bonusDamage, poolFromTotals could fold no SpellDamage pool, and a
-- priced spell-damage loss of ANY size was forgiven by the top-stat
-- rule. StatForge PR #141 taught readTotals the read (the minimum
-- across schools 2-7, screened like bonusHealing); the poolFromTotals
-- fold shipped in v0.3.45-beta; the v0.3.46 re-pin puts the two
-- together, and from then on the snapshot's pool carries
-- SpellDamage like any other priced stat's pool.
--
-- WHAT THESE PINS LOCK — stated precisely. This spec drives
-- Verdict.orderVerdict directly, the seam every fence spec uses,
-- handing the engine a pool WITH a SpellDamage entry against the
-- identical pool WITHOUT one. It locks the ENGINE's behaviour at
-- that seam: with the pool present, the pool fence and the mirror
-- fence measure priced spell damage; without it, they cannot and
-- the old forgiveness stands. It does not lock the client read
-- itself (that is upstream leg 160's pin) nor the fold (a file-local
-- with no spec surface, as the leveling-veto build recorded). The
-- engine is unchanged by the re-pin — Verdict.lua's blob is
-- identical — so these pins pass on the v0.3.45 tag tree too; what
-- the re-pin changes is which pool production hands the engine.
-- The full-corpus statement of the same ruling is the re-scoped
-- neutrality pin (workspace/repin-neutrality/pin.lua): 82,656 grid
-- cases, every with/without difference inside the Option A classes.
--
-- THE TWO CASES. §A is the pool fence on a profile that prices
-- spell damage (Frost Mage): a dominant-stat gain forgiving a
-- spell-damage loss of two-thirds of the pool reads Upgrade without
-- the pool and Trade-off with it, the line naming the loss and its
-- share. §B is the mirror fence where the DECIDING stat is spell
-- damage (Arcane Mage): a small spell-damage loss against a bigger
-- gain below it reads Downgrade without the pool and Trade-off
-- with it, the line naming both shares.
--
-- Run from the repo root:  lua5.1 tests/touchstone_sd_pool_spec.lua

local here = (arg and arg[0] or "tests/touchstone_sd_pool_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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
check(type(V.POOL_FENCE_NUM) == "number" and type(V.POOL_FENCE_DEN) == "number"
    and V.POOL_FENCE_NUM / V.POOL_FENCE_DEN == 1 / 10,
  "Verdict.POOL_FENCE_NUM/DEN exist and stand at a tenth")
check(type(V.MIRROR_FENCE_NUM) == "number" and type(V.MIRROR_FENCE_DEN) == "number"
    and V.MIRROR_FENCE_NUM / V.MIRROR_FENCE_DEN == 1 / 10,
  "Verdict.MIRROR_FENCE_NUM/DEN exist and stand at a tenth")

local function spec(class, key, ctx, level)
  return { class = class, weightsKey = key, level = level, context = ctx }
end
local function verdictP(cand, eq, class, key, ctx, level, pool)
  local s = spec(class, key, ctx, level)
  return V.orderVerdict(cand, eq, s, nil, V.profileFor(s), nil, pool)
end

-- The grid's base pool (the neutrality corpus's), so these cases
-- speak the same numbers as the pin: a 30 Spell Damage pool, 140
-- Crit, and the rest of the sheet around them.
local POOL = { Strength = 150, Agility = 120, Stamina = 130,
  Intellect = 114, Spirit = 105, Armor = 2000,
  Healing = 100, SpellDamage = 30, Defense = 350,
  Crit = 140, MP5 = 40, Hit = 100, Haste = 100, ExpertiseRating = 100,
  AttackPower = 400, Block = 100, Dodge = 100, Parry = 100 }
local POOL_NOSD = {}
for k, v in pairs(POOL) do POOL_NOSD[k] = v end
POOL_NOSD.SpellDamage = nil

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. THE POOL FENCE ON A PRICED SPELL-DAMAGE LOSS (Frost Mage,
--    Dungeon, 60). Frost's dominant stat is Crit; Spell Damage sits
--    below it. The candidate gains +10 Crit and gives up 20 Spell
--    Damage — two-thirds of the 30 pool. Without a SpellDamage pool
--    the loss is forgiven whole: Upgrade. With it, the loss is over
--    a tenth, the pool fence blocks the forgiveness, and the walk
--    answers Trade-off, naming the loss and its share.
-- ═══════════════════════════════════════════════════════════════════════════════
local A_CAND = { Crit = 60, SpellDamage = 5 }
local A_EQ = { Crit = 50, SpellDamage = 25 }

local av, ar, ad = verdictP(A_CAND, A_EQ, "MAGE", "frost", "dungeon", 60, POOL)
print(("A. Frost pool fence, with the pool: %s — %s"):format(tostring(av), tostring(ar)))
check(av == "TRADE_OFF", "A. with the pool: a 20 Spell Damage loss on a 30 "
  .. "pool is not forgiven (got " .. tostring(av) .. ")")
check(type(ad) == "table" and type(ad.poolFenced) == "table"
    and #ad.poolFenced == 1 and ad.poolFenced[1].word == "SpellDamage"
    and ad.poolFenced[1].loss == 20 and ad.poolFenced[1].pool == 30,
  "A. with the pool: the detail records the pool fence (Spell Damage, 20 of 30)")
check(type(ad) == "table" and ad.orderOutcome == "trade-off",
  "A. with the pool: the detail's outcome is the trade-off it became")
check(type(ar) == "string"
    and ar:find("67% of the 30 Spell Damage you have, more than a tenth", 1, true) ~= nil
    and ar:find("does not forgive it", 1, true) ~= nil,
  "A. with the pool: the line names the veto — the loss with its pool "
  .. "share (got " .. tostring(ar) .. ")")

local bv, _, bd = verdictP(A_CAND, A_EQ, "MAGE", "frost", "dungeon", 60, POOL_NOSD)
print(("A. Frost pool fence, without the pool: %s"):format(tostring(bv)))
check(bv == "UPGRADE", "A. without the pool: the identical pair is the "
  .. "forgiven Upgrade it always was (got " .. tostring(bv) .. ")")
check(not (type(bd) == "table" and bd.poolFenced),
  "A. without the pool: no pool fence is recorded — nothing measured the loss")

-- The line itself, exactly: a loss of exactly a tenth (3 on 30) is
-- still forgiven — the fence's compare is strict.
local cv = verdictP({ Crit = 60, SpellDamage = 22 }, { Crit = 50, SpellDamage = 25 },
  "MAGE", "frost", "dungeon", 60, POOL)
check(cv == "UPGRADE", "A. a loss of exactly a tenth (3 on 30) stays "
  .. "forgiven (got " .. tostring(cv) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. THE MIRROR FENCE WHERE THE DECIDING STAT IS SPELL DAMAGE
--    (Arcane Mage, Dungeon, 60). Arcane's top tier is Spell Damage /
--    Spell Power. The candidate gives up 2 Spell Damage and gains
--    +10 Crit below it. The shares, computed exactly: the loss is
--    2/30 of its pool; the gain is 10/140 of its own — and
--    10 x 30 > 2 x 140, so the gain's share is strictly the larger,
--    though both print as 7%. The loss is under the mirror's tenth
--    (2 x 10 <= 30), and the gain clears neither upgrade-tier test
--    (its share is nowhere near 3-to-1 against the loss's), so the
--    conversion is the mirror fence's Trade-off. Without a
--    SpellDamage pool the loss cannot be measured at all: no
--    conversion, and the pair stays the Downgrade the top stat
--    settled it as.
-- ═══════════════════════════════════════════════════════════════════════════════
local B_CAND = { SpellDamage = 48, Crit = 50 }
local B_EQ = { SpellDamage = 50, Crit = 40 }

local mv, mr, md = verdictP(B_CAND, B_EQ, "MAGE", "arcane", "dungeon", 60, POOL)
print(("B. Arcane mirror fence, with the pool: %s — %s"):format(tostring(mv), tostring(mr)))
check(mv == "TRADE_OFF", "B. with the pool: the small deciding loss does "
  .. "not settle the pair (got " .. tostring(mv) .. ")")
check(type(md) == "table" and type(md.mirrorFenced) == "table"
    and md.mirrorFenced.word == "SpellDamage" and md.mirrorFenced.loss == 2
    and md.mirrorFenced.pool == 30 and md.mirrorFenced.gainWord == "Crit"
    and md.mirrorFenced.gain == 10 and md.mirrorFenced.gainPool == 140,
  "B. with the pool: the detail records the mirror fence (the 2-of-30 "
  .. "loss and the 10-of-140 gain it caught)")
check(not (type(md) == "table" and md.mirrorUpgraded),
  "B. with the pool: the upgrade tier does not fire — the gain's share "
  .. "is no 3-to-1 against the loss's")
check(type(mr) == "string"
    and mr:find("only 7% of the 30 Spell Damage you have", 1, true) ~= nil
    and mr:find("the 10 Crit you'd gain is 7% of the 140 Crit you have", 1, true) ~= nil
    and mr:find("does not settle it", 1, true) ~= nil,
  "B. with the pool: the line names both shares (got " .. tostring(mr) .. ")")

local nv, _, nd = verdictP(B_CAND, B_EQ, "MAGE", "arcane", "dungeon", 60, POOL_NOSD)
print(("B. Arcane mirror fence, without the pool: %s"):format(tostring(nv)))
check(nv == "NOT_UPGRADE", "B. without the pool: the identical pair stays "
  .. "the Downgrade the top stat settled (got " .. tostring(nv) .. ")")
check(type(nd) == "table" and nd.orderOutcome == "downgrade"
    and not nd.mirrorFenced,
  "B. without the pool: no mirror fence is recorded — the loss was "
  .. "never measured")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: the SpellDamage pool is measured by the fences like any priced stat's"):format(checks))
