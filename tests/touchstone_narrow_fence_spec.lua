-- touchstone_narrow_fence_spec.lua — the mirror fence's narrow
-- catch (Jeremy, Dec 5, 2026, from live play on v0.3.52-beta).
--
-- THE LIVE CATCH. His Silkstream Cuffs against his equipped
-- Elder's Bracers of the Channeler read Downgrade in Dungeon
-- while he wore the sword Wolfsbane — and Upgrade with the Stone
-- Hammer of the Elder equipped. Nothing about the bracers
-- changed; his Healing pool did (62 with the hammer's folded
-- spell power, 32 without it), and the mirror fence's catch
-- turned on a share compare: the −2 Healing loss is 3.23% of 62
-- but 6.25% of 32, and at the smaller pool its share passes the
-- +5 Intellect gain's 4.10%, so test (b) failed, the fence never
-- armed, and the plain top-stat-loss Downgrade stood. His
-- principle, stated on the screenshot: a priced gain plus a
-- priced loss should never be Downgrade.
--
-- THE FIX. Test (b) — the share compare — no longer gates the
-- catch. The fence catches when (a) the deciding loss is
-- measured and no more than a tenth of its pool, and at least
-- one priced dominated gain was set aside under that loss,
-- measured or not. The second shape that forced the point: 184
-- corpus pairs whose set-aside gain sits in a word the pool
-- carries no number for at all (SpellPower on the Prot lists,
-- ArcanePower on Balance), where the compare could not even be
-- attempted. A caught pair reads Trade-off, never higher: the
-- upgrade tier's test (i) is the (b) compare against the named
-- pair — or the harder 3-to-1 multiple of it — and every gain a
-- narrow catch names has already failed that compare against
-- the loss it was set aside under; an unmeasured gain gives the
-- tier no share to run on at all. Section A pins the live pair
-- in both gear states; section B pins the unmeasured-gain
-- shape; section C pins the neighbour this fix must not touch —
-- the gain-orientation lopsided pair, whose Downgrade is the
-- pool fence's own merits answer, not the mirror fence's miss.
--
-- The grid acceptance for this change (the 82,656-case corpus,
-- both pool modes, against the v0.3.53 engine): exactly 2,404
-- conversions with the spell-damage pool and 2,572 without,
-- every one NOT_UPGRADE → TRADE_OFF, zero to Upgrade, zero
-- other movement — the set reconciled from the trace before the
-- build (2,220 measured-gain failures of (b) + 184 unmeasured).
--
-- This spec drives Verdict.orderVerdict directly, the seam the
-- mirror-fence spec uses.
--
-- Run from the repo root:  lua5.1 tests/touchstone_narrow_fence_spec.lua

local here = (arg and arg[0] or "tests/touchstone_narrow_fence_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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

local function spec(class, key, ctx, level)
  return { class = class, weightsKey = key, level = level, context = ctx }
end
local function verdictP(cand, eq, class, key, ctx, level, pool)
  local s = spec(class, key, ctx, level)
  return V.orderVerdict(cand, eq, s, nil, V.profileFor(s), nil, pool)
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. THE LIVE PAIR IN BOTH GEAR STATES. Silkstream Cuffs (cloth,
--    +4 Stamina, +5 Intellect, +4 Spirit) against Elder's Bracers
--    of the Channeler (+4 Stamina, +2 Spirit, +2 damage-and-
--    healing — SpellPower 2, folding to Healing). Holy Paladin,
--    Dungeon, 39. The totals are his two live snapshots: with
--    Wolfsbane worn the Healing pool is 32; with the Stone
--    Hammer worn it is 62.
-- ═══════════════════════════════════════════════════════════════════════════════
local SILK = { Stamina = 4, Intellect = 5, Spirit = 4, Armor = 22 }
local BRACERS = { Stamina = 4, Spirit = 2, SpellPower = 2, Armor = 19 }
local WOLFSBANE_TOTALS = { Intellect = 122, Spirit = 97, Stamina = 115,
  Healing = 32, SpellDamage = 24 }
local HAMMER_TOTALS = { Intellect = 123, Spirit = 105, Stamina = 117,
  Healing = 62, SpellDamage = 54 }

-- A1. Wolfsbane state: the −2 Healing loss is 6.25% of the 32
--     pool, the +5 Intellect gain 4.10% of 122 — test (b) fails
--     for every set-aside gain (Spirit's +2 is 2.06%), the old
--     catch never armed, and the pair read Downgrade on
--     v0.3.52-beta. The narrow catch hears it: Trade-off.
local a1, a1r, a1d = verdictP(SILK, BRACERS, "PALADIN", "holy",
  "dungeon", 39, WOLFSBANE_TOTALS)
print(("A. Silkstream, Dungeon, Wolfsbane totals: %s — %s")
  :format(tostring(a1), tostring(a1r)))
check(a1 == "TRADE_OFF", "A. Wolfsbane state: the narrow catch "
  .. "converts the Downgrade — Trade-off (got " .. tostring(a1) .. ")")
check(type(a1d) == "table" and type(a1d.mirrorFenced) == "table"
    and a1d.mirrorFenced.word == "Healing" and a1d.mirrorFenced.loss == 2
    and a1d.mirrorFenced.pool == 32
    and a1d.mirrorFenced.gainWord == "Intellect"
    and a1d.mirrorFenced.gain == 5
    and a1d.mirrorFenced.gainPool == 122
    and a1d.mirrorFenced.narrowCatch == true,
  "A. the detail records the narrow catch (the small loss on the "
  .. "shrunken pool, the gain whose share lost to it)")
check(type(a1d) == "table" and not a1d.mirrorUpgraded,
  "A. never higher: the tier does not convert the narrow catch")
check(type(a1r) == "string"
    and a1r:find("6% of the 32 Healing", 1, true) ~= nil
    and a1r:find("4% of the 122 Intellect", 1, true) ~= nil
    and a1r:find("does not settle it", 1, true) ~= nil,
  "A. the line prints both shares truthfully — the gain's the "
  .. "smaller one, and the fence's conclusion all the same (got "
  .. tostring(a1r) .. ")")

-- A2. Hammer state: unchanged. The gain's share beats the
--    loss's (4.07% against 3.23%), the fence catches on the old
--    path, and the Dungeon healer tier converts at 1-to-1.
local a2, a2r, a2d = verdictP(SILK, BRACERS, "PALADIN", "holy",
  "dungeon", 39, HAMMER_TOTALS)
print(("A. Silkstream, Dungeon, hammer totals: %s — %s")
  :format(tostring(a2), tostring(a2r)))
check(a2 == "UPGRADE", "A. hammer state: still the tier's "
  .. "Upgrade (got " .. tostring(a2) .. ")")
check(type(a2d) == "table" and type(a2d.mirrorFenced) == "table"
    and a2d.mirrorFenced.narrowCatch == nil
    and type(a2d.mirrorUpgraded) == "table",
  "A. the hammer-state catch is the old path's (no narrow mark), "
  .. "and the tier's conversion stands")

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. THE SPELLPOWER GAIN, MEASURED NOW (the reconciliation's bucket
--    B, sample 1 — re-pinned by audit S1-03, Dec 12, 2026). Prot
--    Paladin, Leveling: a −1 Stamina loss (0.77% of the 130 pool)
--    beside a +1 SpellPower gain. This section used to pin the
--    narrow catch here, on the premise that the pool carries no
--    number for SpellPower — poolFromTotals never sets one. S1-03
--    closed that asymmetry: every fence reads pools through
--    poolShare, and SpellPower falls back to the SpellDamage pool
--    (30 here), so the gain IS measured — 1/30 beats the loss's
--    1/130 at the (b) compare, and the mirror tier (Leveling 1:1)
--    converts the pair to UPGRADE. The narrow catch itself is
--    pinned by B2 below, on a word with no pool and no fallback.
-- ═══════════════════════════════════════════════════════════════════════════════
local BASEPOOL = { Strength = 150, Agility = 120, Stamina = 130,
  Intellect = 114, Spirit = 105, Armor = 2000,
  Healing = 100, SpellDamage = 30, Defense = 350,
  Crit = 140, MP5 = 40, Hit = 100, Haste = 100, ExpertiseRating = 100,
  AttackPower = 400, Block = 100, Dodge = 100, Parry = 100 }
local b1, b1r, b1d = verdictP({ Stamina = 50, SpellPower = 41 },
  { Stamina = 51, SpellPower = 40 }, "PALADIN", "prot",
  "leveling", 39, BASEPOOL)
print(("B. Prot pair, SpellPower gain measured via the damage pool: %s — %s")
  :format(tostring(b1), tostring(b1r)))
check(b1 == "UPGRADE", "B. the measured SpellPower gain converts — "
  .. "Upgrade (got " .. tostring(b1) .. ")")
check(type(b1d) == "table" and type(b1d.mirrorFenced) == "table"
    and b1d.mirrorFenced.word == "Stamina"
    and b1d.mirrorFenced.gainWord == "SpellPower"
    and b1d.mirrorFenced.gainPool == 30
    and b1d.mirrorFenced.narrowCatch == nil
    and type(b1d.mirrorUpgraded) == "table",
  "B. the detail records the (b) compare against the SpellDamage "
  .. "pool (30), no narrow mark, and the tier's conversion")

-- ═══════════════════════════════════════════════════════════════════════
-- B2. THE UNMEASURED GAIN (the narrow catch's surviving shape).
--     The same Prot pair with the gain in Holy Power — a priced
--     word the pool carries no number for and poolShare has no
--     fallback for. The compare cannot be attempted; the pair
--     reads Downgrade without the catch. The narrow catch needs
--     no share for the gain: Trade-off, with the absence named
--     on the line.
-- ═══════════════════════════════════════════════════════════════════════
local b2, b2r, b2d = verdictP({ Stamina = 50, HolyPower = 41 },
  { Stamina = 51, HolyPower = 40 }, "PALADIN", "prot",
  "leveling", 39, BASEPOOL)
print(("B2. Prot pair, unmeasured Holy Power gain: %s — %s")
  :format(tostring(b2), tostring(b2r)))
check(b2 == "TRADE_OFF", "B2. the unmeasured gain catches — "
  .. "Trade-off (got " .. tostring(b2) .. ")")
check(type(b2d) == "table" and type(b2d.mirrorFenced) == "table"
    and b2d.mirrorFenced.word == "Stamina"
    and b2d.mirrorFenced.gainWord == "HolyPower"
    and b2d.mirrorFenced.gainPool == nil
    and b2d.mirrorFenced.narrowCatch == true
    and not b2d.mirrorUpgraded,
  "B2. the detail records the narrow catch with the gain's pool "
  .. "absent, and no tier conversion")
check(type(b2r) == "string"
    and b2r:find("has no pool read to weigh it against", 1, true) ~= nil,
  "B2. the line names the gain's missing pool read (got "
  .. tostring(b2r) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. THE NEIGHBOUR THIS FIX MUST NOT TOUCH. The gain-orientation
--    lopsided pair from the trace: +1 Healing against −20
--    Intellect — 17.5% of the 114 pool, over the pool fence's
--    tenth, so the fence refuses to forgive it and the merits
--    walk calls the exchange lopsided: Downgrade. The candidate
--    GAINS the top stat here, so the mirror fence has nothing
--    to hear; the narrow catch changes none of it.
-- ═══════════════════════════════════════════════════════════════════════════════
local c1, c1r, c1d = verdictP({ Healing = 51, Intellect = 40 },
  { Healing = 50, Intellect = 60 }, "PALADIN", "holy",
  "leveling", 39, BASEPOOL)
print(("C. lopsided pair: %s — %s"):format(tostring(c1), tostring(c1r)))
check(c1 == "NOT_UPGRADE", "C. the lopsided pair still reads "
  .. "Downgrade (got " .. tostring(c1) .. ")")
check(type(c1d) == "table" and not c1d.mirrorFenced
    and type(c1d.poolFenced) == "table" and #c1d.poolFenced > 0,
  "C. the Downgrade is the pool fence's, with no mirror mark — "
  .. "the narrow catch did not reach across orientations")
check(type(c1r) == "string"
    and c1r:find("loses much more than it gains", 1, true) ~= nil,
  "C. the line keeps the merits wording (got " .. tostring(c1r) .. ")")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: a priced gain beside a small priced loss is a trade-off by shape, and never more than that"):format(checks))
