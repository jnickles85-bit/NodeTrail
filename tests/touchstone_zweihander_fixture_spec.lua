-- touchstone_zweihander_fixture_spec.lua — THE BEFORE/AFTER FIXTURE
-- FOR THE REVERSE TIER (change 2, HELD by Jeremy, Dec 5, 2026).
-- This file is re-run when the reverse tier lands.
--
-- The pair (the owner's own, from his Dec 3–5 screenshots):
--
--     candidate  Polished Zweihander of Healing
--                13.1 DPS, +9 Intellect, +34 Healing, +11 Spell Damage
--     worn       Stone Hammer of the Elder
--                19.8 DPS, +11 Intellect, +8 Spirit,
--                +30 damage-and-healing (Spell Power 30)
--
-- judged for his Holy Paladin at 39 on his measured snapshot (the
-- spec corpus's TOTALS through Verdict.poolFromTotals: Intellect
-- 123, Spirit 105, Stamina 117, Healing 62, SpellDamage 54).
--
-- CURRENT BEHAVIOUR PINNED HERE (change 2 is NOT built): in Dungeon
-- the pair reads UPGRADE — Healing is the top stat, its folded gain
-- is +4 net (34 against the hammer's 30 Spell Power folded in), and
-- the losses sit on lower stats inside every fence. In Leveling it
-- reads TRADE_OFF, the Dec 3 pinned behaviour (the gain fence and
-- the Leveling damage accounting catch it there). Change 1, the
-- Dungeon-healer tier arm shipped alongside this fixture, does not
-- touch the pair: it is not a mirror-fence conversion, and its
-- Dungeon verdict here is the shipped one.
--
-- POST-CHANGE-2 EXPECTATION — A COMMENT, NOT AN ASSERTION. The
-- reverse tier (Jeremy, Dec 5, 2026: "if the top-stat gain doesn't
-- beat the other priced losses by the bar, it's a Trade-off") would
-- demote the Dungeon reading to TRADE_OFF: the gain's share is
-- 4/62 = 6.45% of his Healing pool, and the deciding priced loss is
-- Spirit −8 = 7.62% of his 105 pool, so test (i) at the 1-to-1
-- Dungeon-healer bar fails on the Spirit loss alone (the grid
-- prototype, Dec 5, measured exactly this). Jeremy HELD the change
-- the same day — 2,094 corpus flips was too big to approve on three
-- healer pairs — pending a per-class/spec breakdown and non-healer
-- samples. Whoever lands it re-runs this file and updates the
-- pinned Dungeon verdict deliberately, in the open; the Leveling
-- TRADE_OFF must NOT move (the reverse tier only ever demotes an
-- Upgrade). The fixture exists so that change is a decision, not a
-- drift. Its sibling is the Topaz fixture
-- (touchstone_pair_fold_topaz_spec.lua), the same pattern for the
-- Strength fold.
--
-- Run from the repo root:  lua5.1 tests/touchstone_zweihander_fixture_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local VERDICT_SRC = os.getenv("TS_VERDICT_SRC") or (TOUCH .. "ChestAdvisor/Verdict.lua")

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

_G.UnitLevel = function() return 60 end
local V = assert(loadfile(VERDICT_SRC))()
_G.Verdict = V
check(type(V) == "table", "Verdict loads")

local TOTALS = {
  pool = 2500, crit = 6.38, bonusHealing = 62, bonusDamage = 54, level = 39,
  regenCasting = 5.5885, regenMeasured = false,
  spell = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 },
  stats = { Intellect = 123, Spirit = 105, Stamina = 117 },
}
local POOL = V.poolFromTotals(TOTALS)
check(POOL.Intellect == 123 and POOL.Spirit == 105 and POOL.Stamina == 117
    and POOL.Healing == 62 and POOL.SpellDamage == 54,
  "the measured snapshot: Int 123, Spirit 105, Stamina 117, Healing 62, SpellDamage 54")

local ZWEI   = { Intellect = 9, Healing = 34, SpellDamage = 11, WeaponDps = 13.1 }
local HAMMER = { Intellect = 11, Spirit = 8, SpellPower = 30, WeaponDps = 19.8 }

local function verdict(ctx)
  local s = { class = "PALADIN", weightsKey = "holy", level = 39, context = ctx }
  return V.orderVerdict(ZWEI, HAMMER, s, nil, V.profileFor(s), nil, POOL)
end

local dv = verdict("dungeon")
print("Zweihander vs Stone Hammer, Dungeon: " .. tostring(dv))
check(dv == "UPGRADE",
  "Dungeon reads UPGRADE today — the +4 net Healing gain stands over "
    .. "−2 Intellect / −8 Spirit inside every fence (got " .. tostring(dv) .. "). "
    .. "Change 2, when it lands, demotes exactly this reading to TRADE_OFF.")

local lv = verdict("leveling")
print("Zweihander vs Stone Hammer, Leveling: " .. tostring(lv))
check(lv == "TRADE_OFF",
  "Leveling reads TRADE_OFF — the Dec 3 pinned behaviour, which change 2 "
    .. "must not move (got " .. tostring(lv) .. ")")

print(("touchstone_zweihander_fixture_spec: %d check(s), %d failed"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
