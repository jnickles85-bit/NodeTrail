-- touchstone_reverse_tier_spec.lua — THE REVERSE TIER (change 2;
-- Jeremy's ruling, Dec 5, 2026, as REDEFINED after the breakdown).
--
-- The rule: an Upgrade the dominance path produced — the candidate
-- gained the profile's top stat and lost only on lower stats — stands
-- only if the gain's share of its pool strictly beats the largest
-- single priced loss's share of its own pool. FLAT 1-to-1 in every
-- context, NO combined-losses test. The mirror tier's own conversions
-- are exempt (the tier already weighed those pairs by its own bar),
-- and so are pairs whose gain is unmeasured or which lose nothing
-- priced: the unmeasured neither binds nor excuses.
--
-- Why flat: the first prototype ran the reverse tier at the forward
-- tier's context bars (3-to-1 in Dungeon and Raid) and flipped 2,094
-- corpus pairs — Jeremy held it on sight. The breakdown showed the
-- BAR was the aggressor, not any stat: at 3-to-1, even a gain share
-- LARGER than the loss share demoted. His redefinition (Dec 5,
-- 12:47): "the 3:1 bar exists to stop a lesser stat outvoting a
-- top-stat loss. In the reverse tier the top stat is the gain, so it
-- shouldn't have to clear 3x." Re-run at flat 1-to-1: 1,364 flips
-- with the SpellDamage pool, 1,421 without, every one Upgrade →
-- Trade-off, nothing else — the set this build's grid acceptance
-- reproduces. Approved for all profiles the same day (12:54), with
-- the four fixtures below pinned by name and the reason required to
-- name the loss that beat the gain, in his shape: "Trade-off:
-- +4 Healing Power doesn't outweigh −8 Spirit."
--
-- The Stamina case (fixture 4) is the extension's showcase: Stamina
-- demotions are real but narrow — they exist only where Stamina is a
-- priced, NON-dominant loss next to a small top-stat gain (offensive
-- Prot Warrior in Dungeon/Raid). For the true tank profiles Stamina
-- is the top stat itself and the ordinary fences refuse its losses
-- before this tier ever sees them.
--
-- Run from the repo root:  lua5.1 tests/touchstone_reverse_tier_spec.lua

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
local function eq(a, b, msg)
  check(a == b, ("%s (got %s, want %s)"):format(msg, tostring(a), tostring(b)))
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "holy", context = "dungeon" }

local pkg = { PackVersion = function() return "dev" end }
_G.MightiePack = pkg

InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end

local function loadFile(name)
  local chunk, err = loadfile(TOUCH .. name)
  assert(chunk, "loadfile " .. name .. ": " .. tostring(err))
  local ok, e = pcall(chunk, "MightiePack", pkg)
  assert(ok, "load " .. name .. ": " .. tostring(e))
end
for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua", "ChestAdvisor/Arbitration.lua",
  "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua",
}) do loadFile(name) end

local CA = _G.ChestAdvisor
local V = _G.Verdict
check(type(CA) == "table" and type(V) == "table", "advisor and verdict loaded")
assert(pcall(CA.Enable), "advisor enables")
_G.UnitLevel = function() return 60 end

local MINUS = "\226\136\146"  -- U+2212, the engine's own minus sign

-- The measured paladin snapshot, the spec corpus's own (the
-- zweihander fixture's TOTALS through Verdict.poolFromTotals).
local TOTALS = {
  pool = 2500, crit = 6.38, bonusHealing = 62, bonusDamage = 54, level = 39,
  regenCasting = 5.5885, regenMeasured = false,
  spell = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 },
  stats = { Intellect = 123, Spirit = 105, Stamina = 117 },
}
local POOL = V.poolFromTotals(TOTALS)

local function judge(cls, key, level, ctx, cand, eq, pool)
  local s = { class = cls, weightsKey = key, level = level, context = ctx }
  return V.orderVerdict(cand, eq, s, nil, V.profileFor(s), nil, pool)
end

-- ── Fixture 1: the Zweihander, Holy Paladin, Dungeon ─────────────
-- The folded gain is +4 net Healing (34 against the hammer's 30
-- Spell Power folded in) = 6.45% of the 62 pool; the deciding priced
-- loss is Spirit −8 = 7.62% of 105. The gain does not beat it, so
-- the pair demotes — on the Spirit loss alone (Intellect's 1.63%
-- passes). Until change 2 landed this read UPGRADE; the before/after
-- fixture file (touchstone_zweihander_fixture_spec.lua) carries the
-- flip.
local ZWEI   = { Intellect = 9, Healing = 34, SpellDamage = 11, WeaponDps = 13.1 }
local HAMMER = { Intellect = 11, Spirit = 8, SpellPower = 30, WeaponDps = 19.8 }
local zv, zr, zd = judge("PALADIN", "holy", 39, "dungeon", ZWEI, HAMMER, POOL)
eq(zv, "TRADE_OFF",
  "fixture 1: Zweihander vs Stone Hammer, Dungeon, demotes to Trade-off")
check(type(zd) == "table" and type(zd.reverseTiered) == "table",
  "fixture 1: the demotion carries the reverseTiered mark")
if type(zd) == "table" and type(zd.reverseTiered) == "table" then
  local d = zd.reverseTiered
  eq(d.gainWord, "Healing", "fixture 1: the gain is Healing")
  eq(d.gain, 4, "fixture 1: the gain is the NET +4 (folded), not +34")
  eq(d.gainLabel, "Healing Power", "fixture 1: the gain's label is the tier's name")
  eq(d.lossWord, "Spirit", "fixture 1: the deciding loss is Spirit, not the first loss in tier order (Intellect)")
  eq(d.loss, 8, "fixture 1: the deciding loss is 8 Spirit")
  eq(d.lossLabel, "Spirit", "fixture 1: the loss's label")
end
check(type(zd) == "table" and type(zd.decidingLoss) == "table"
    and zd.decidingLoss.word == "Spirit" and zd.decidingLoss.loss == 8,
  "fixture 1: detail.decidingLoss names the Spirit loss the tier turned on")
check(type(zr) == "string"
    and zr:find("doesn't outweigh", 1, true) ~= nil
    and zr:find(MINUS .. "8 Spirit", 1, true) ~= nil,
  "fixture 1: the reason names the loss that beat the gain (got: " .. tostring(zr) .. ")")

-- The headline is Jeremy's sentence, verbatim, from the detail the
-- scan carries (the judgement sub-table's fields, fabricated here
-- from the real detail exactly as ChestAdvisor copies them).
local row = { verdict = zv, judgement = {
  decidedBy = zd.decidedBy, orderOutcome = zd.orderOutcome,
  tradeOffText = zd.tradeOffText, reverseTiered = zd.reverseTiered,
  sized = zd.sized } }
local headline, rowDetail = CA.tooltipUI.rowText(row)
eq(headline, "Trade-off: +4 Healing Power doesn't outweigh " .. MINUS .. "8 Spirit.",
  "fixture 1: the row headline is Jeremy's sentence")
check(type(rowDetail) == "string"
    and rowDetail:find(MINUS .. "2 Intellect", 1, true) ~= nil,
  "fixture 1: the full sized trade (incl. the Intellect loss) rides beneath the headline")

-- ── Fixture 2: Arms Warrior, Dungeon — the gain beats the loss ───
-- +4 Crit = 2.86% of 140 against −2 Strength = 1.33% of 150. At the
-- old 3-to-1 reverse bar this demoted (the breakdown's sample 1);
-- at flat 1-to-1 it stays Upgrade — Jeremy's acceptance check.
local av, _, ad = judge("WARRIOR", "arms", 60, "dungeon",
  { Crit = 54, Strength = 40 }, { Crit = 50, Strength = 42 },
  { Crit = 140, Strength = 150 })
eq(av, "TRADE_OFF", "fixture 2: Arms +4 Crit vs −2 Strength trades off — with the owner-adopted "
  .. "Weapon DPS placement (Jeremy, Dec 13, 2026) WeaponDps dominates, so Crit is a dominated stat")
check(type(ad) == "table" and ad.reverseTiered == nil,
  "fixture 2: the ORDINARY top-stat rule demotes it, not the reverse tier — with Weapon "
  .. "DPS dominant a Crit gain is a gain on a dominated stat")

-- ── Fixture 3: Elemental Shaman, Dungeon — a true loss-beats-gain ─
-- +4 Haste = 4.00% of 100 against −5 Hit = 5.00% of 100. The one
-- sample of the five that still demotes at 1-to-1, because the loss
-- genuinely outweighs the gain — not a bar artifact.
local ev, _, ed = judge("SHAMAN", "elemental", 60, "dungeon",
  { Haste = 54, Hit = 40 }, { Haste = 50, Hit = 45 },
  { Haste = 100, Hit = 100 })
-- RE-PINNED (Jeremy, Dec 13, 2026): the owner caster order lifts Hit to tier 1 on
-- Elemental, so the Hit loss is decided by the ordinary walk and the reverse tier
-- never arms on this pair (measured: no reverseTiered mark). The tier itself is
-- still pinned by fixtures 1 and 2.
eq(ev, "TRADE_OFF", "fixture 3: Elemental +4% Haste vs −5% Hit demotes by the walk")
check(type(ed) == "table" and ed.reverseTiered == nil,
  "fixture 3: the walk decides it, no reverse-tier mark")

-- ── Fixture 4: offensive Prot Warrior, Dungeon — Stamina demotes ─
-- +1 Crit = 0.71% of 140 against −10 Stamina = 7.69% of 130: the
-- extension's showcase. A tiny gain against a real loss is exactly
-- what the tier exists to catch; the larger Stamina losses (15%+)
-- never reach it — the pool fence refuses them first.
local pv, _, pd = judge("WARRIOR", "prot_offensive", 60, "dungeon",
  { Crit = 51, Stamina = 40 }, { Crit = 50, Stamina = 50 },
  { Crit = 140, Stamina = 130 })
eq(pv, "TRADE_OFF", "fixture 4: Prot (offensive) +1 Crit vs −10 Stamina demotes")
check(type(pd) == "table" and type(pd.reverseTiered) == "table"
    and pd.reverseTiered.lossWord == "Stamina" and pd.reverseTiered.loss == 10,
  "fixture 4: the demotion names the Stamina loss")

-- ── The guards ────────────────────────────────────────────────────
-- Flat means flat: the same pairs in Raid answer as in Dungeon.
eq(judge("WARRIOR", "arms", 60, "raid",
    { Crit = 54, Strength = 40 }, { Crit = 50, Strength = 42 },
    { Crit = 140, Strength = 150 }), "TRADE_OFF",
  "guard: the Arms pair in Raid trades off too — the dominance, not the context, moved it")
eq(judge("SHAMAN", "elemental", 60, "raid",
    { Haste = 54, Hit = 40 }, { Haste = 50, Hit = 45 },
    { Haste = 100, Hit = 100 }), "TRADE_OFF",
  "guard: the Elemental pair in Raid demotes, same as Dungeon")

-- A mirror-tier conversion is exempt: the Windchaser pair converts
-- through the tier in Dungeon (change 1) and the reverse tier must
-- not reach it — the tier already weighed it by its own bar.
local wv, _, wd = judge("PALADIN", "holy", 39, "dungeon",
  { Intellect = 9, Agility = 2, Armor = 25 },
  { Stamina = 4, Spirit = 2, SpellPower = 2 }, POOL)
eq(wv, "UPGRADE", "guard: Windchaser still converts to Upgrade in Dungeon")
check(type(wd) == "table" and wd.mirrorUpgraded ~= nil
    and wd.reverseTiered == nil,
  "guard: a mirror-tier Upgrade carries no reverse-tier mark")

-- An unmeasured gain cannot be weighed, so it cannot demote: the
-- Arms pair with no Crit pool read stands.
local uv, _, ud = judge("WARRIOR", "arms", 60, "dungeon",
  { Crit = 54, Strength = 40 }, { Crit = 50, Strength = 42 },
  { Strength = 150 })
eq(uv, "TRADE_OFF", "guard: with Weapon DPS dominant an unmeasured Crit gain does not rescue the pair")
check(type(ud) == "table" and ud.reverseTiered == nil,
  "guard: still the ordinary rule, no reverse-tier mark")

-- A pair that loses nothing priced cannot demote: Healing gained,
-- only Armor lost, and Holy prices no Armor.
local nv, _, nd = judge("PALADIN", "holy", 39, "dungeon",
  { Healing = 40 }, { Healing = 30, Armor = 25 }, POOL)
eq(nv, "UPGRADE", "guard: a gain with no priced loss stands")
check(type(nd) == "table" and nd.reverseTiered == nil,
  "guard: no reverse-tier mark when nothing priced is lost")

print(("touchstone_reverse_tier_spec: %d check(s), %d failed"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
