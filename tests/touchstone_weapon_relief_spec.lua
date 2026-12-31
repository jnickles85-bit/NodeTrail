-- touchstone_weapon_relief_spec.lua — THE WEAPON RELIEF
-- (Jeremy's ruling, Dec 5, 2026: "Go B, with guardrails", and the
-- same-afternoon tightening of the tank carve-out).
--
-- ═══ COVERAGE NOTE (Jeremy, Dec 13, 2026) — READ BEFORE TRUSTING THE MARK ═══
-- The owner-adopted Weapon DPS placement (caps -> Weapon DPS -> crit/stats) ranks
-- Weapon DPS ABOVE the minor losses these fixtures were built to forgive. On
-- Retribution that makes the carve-out unreachable: a weapon pair is decided by
-- Weapon DPS directly, so the relief mark does not appear and its losses are
-- carried by the ORDINARY fences (the pool fence and the reverse tier) instead.
-- Relief's coverage on Ret is therefore SMALLER than when this rule was written.
-- That is accepted and recorded here, not papered over: fixture 1 below is pinned
-- to the new mechanism, and the rule itself still guards every profile where
-- Weapon DPS sits below the deciding tier.
-- ═════════════════════════════════════════════════════════════════════════
--
-- The Ret report that bought the rule: in the endgame lists, a
-- weapon pair decided by Weapon DPS read Trade-off for EVERY minor
-- loss standing below the deciding tier — 636 of 1,836 melee grid
-- cells, Ret dungeon/raid 108 of 108, a −5 Intellect loss stopping
-- a +100% weapon — because the minor-loss relief is gated
-- `not strict` and the weapon path (compareWeapon) passes strict.
-- The rule, on the weapon path only (strict), only when Weapon DPS
-- itself is the deciding gain:
--   (A) a priced loss in a tier strictly below the deciding tier is
--       forgiven when unmeasured or within a tenth of its pool;
--   (B) when the Weapon DPS gain is 25% or more, a lower-tier loss
--       past the fence is forgiven too.
-- Guardrails: a tied-tier loss is never forgiven (a bundled deciding
-- tier reads as an intra-tier conflict, never a clean gain); a loss
-- at or above the deciding tier is never forgiven; when any other
-- stat decides, the rule does not exist; and on a tank profile
-- (Prot variants, Bear, Warrior tank) a Stamina, Armor or Defense
-- loss is NEVER forgiven — inside the fence or past it, by A or by
-- B (the tightening: the carve-out first bound only the override) —
-- it keeps the pair a Trade-off and the reason names it.
--
-- No shipped tank profile prices WeaponDps (Prot and Bear lists
-- carry no Weapon DPS tier), so the carve-out fixtures drive a
-- CONSTRUCTED bear-shaped profile — a non-WeaponDps dominant (Crit,
-- ungained, so no dominance set-aside can reach the loss first)
-- over a Weapon DPS tier, with Stamina / Armor / Intellect below —
-- under the real DRUID feral_bear spec key. The grid evidence for
-- the carve-out's reach (and the tightening's zero grid delta)
-- is in the v0.3.58-beta PR.
--
-- The pairs below are driven at the shipped weapon seam:
-- orderVerdict with strict = true, the call compareWeapon makes.
--
-- Run from the repo root:  lua5.1 tests/touchstone_weapon_relief_spec.lua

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

-- The weapon seam: strict = true, as compareWeapon calls it.
local function judge(cls, key, level, ctx, cand, eq, pool, prof)
  local s = { class = cls, weightsKey = key, level = level, context = ctx }
  return V.orderVerdict(cand, eq, s, nil, prof or V.profileFor(s), true, pool)
end

-- Jeremy's live pools (his Dec 5 probe: Str 78, Agi 58, Sta 131,
-- Int 133, Spi 135, Healing 62, SpellDamage 55).
local JPOOL = { Strength = 78, Agility = 58, Stamina = 131, Intellect = 133,
  Spirit = 135, Healing = 62, SpellDamage = 55 }

-- ── Fixture 1: Headstriker vs Stone Hammer, Ret ──────────────────
-- The pair Jeremy caught live: +12.7 weapon DPS (19.8 -> 32.5,
-- +64%), +12 Str, +12 Sta against −11 Int, −8 Spi (unpriced),
-- −30 Spell Power. Dungeon read Trade-off on the .57 engine.
local HEADSTRIKER = { WeaponDps = 32.5, Strength = 12, Stamina = 12 }
local HAMMER = { Intellect = 11, Spirit = 8, SpellPower = 30, WeaponDps = 19.8 }

local dv, dr, dd = judge("PALADIN", "ret", 40, "dungeon",
  HEADSTRIKER, HAMMER, JPOOL)
eq(dv, "UPGRADE", "fixture 1: Headstriker vs Stone Hammer, Dungeon, is still an Upgrade")
-- RE-PINNED (Jeremy, ruling Dec 13, 2026). The owner-adopted Weapon DPS placement puts
-- Weapon DPS at tier 3 on Retribution — ABOVE the −30 Spell Power and −11 Intellect
-- losses this fixture exists to forgive. So the pair is now decided by Weapon DPS
-- directly and the weapon-relief carve-out is NOT engaged: no relief mark, and the
-- reason names the decider instead of the forgiven losses.
--
-- ON THE RECORD: relief's coverage on Retribution is SMALLER than it was. Those losses
-- are now carried by the ORDINARY fences — the pool fence and the reverse tier — rather
-- than by the weapon carve-out. This is lost coverage, recorded, not silently kept.
eq(dd.decidedBy, "Weapon DPS", "fixture 1: Weapon DPS decides directly")
eq(dd.weaponRelief, nil, "fixture 1: the relief carve-out is not engaged")
check(type(dr) == "string" and dr:find("Weapon DPS", 1, true) ~= nil,
  "fixture 1: the reason names Weapon DPS as the decider (got: " .. tostring(dr) .. ")")

-- The row headline is Jeremy's sentence, from the detail the scan
-- carries (the judgement sub-table fabricated from the real detail
-- exactly as ChestAdvisor copies it).
local row = { verdict = dv, judgement = {
  decidedBy = dd.decidedBy, orderOutcome = dd.orderOutcome,
  tradeOffText = dd.tradeOffText, weaponRelief = dd.weaponRelief,
  sized = dd.sized } }
local headline = CA.tooltipUI.rowText(row)
eq(headline, "decided by Weapon DPS.",
  "fixture 1: the row headline names the decider — with the owner-adopted Weapon DPS "
  .. "placement the carve-out is not engaged, so nothing was forgiven to name")

-- Maxroll Ret leveling omits SpellDamage, so the −30 Spell Power loss (55% of
-- the 55 pool, unpriced) triggers the leveling veto -> TRADE_OFF.
eq(judge("PALADIN", "ret", 40, "leveling", HEADSTRIKER, HAMMER, JPOOL),
  "TRADE_OFF", "fixture 1: Headstriker vs Stone Hammer, Leveling, is vetoed (unpriced Spell Damage loss)")

-- ── Fixture 2: the same pair, Leveling, a melee-flavoured pool ───
-- With SpellDamage unpriced on Maxroll Ret leveling, the −30 Spell Damage loss
-- (55% of 55) trips the leveling veto; the B override applies to priced losses,
-- so drive the B-override invariant with a priced Intellect loss (SpellDamage omitted).
local p2 = {}
for k, x in pairs(JPOOL) do p2[k] = x end
p2.Intellect = 60
local HAMMER_PRICED = { Intellect = 11, WeaponDps = 19.8 }
local bv, br, bd = judge("PALADIN", "ret", 40, "leveling",
  HEADSTRIKER, HAMMER_PRICED, p2)
eq(bv, "UPGRADE", "fixture 2: the B override forgives the past-fence Intellect loss")
check(type(bd) == "table" and type(bd.weaponRelief) == "table"
    and #bd.weaponRelief.forgiven == 1
    and bd.weaponRelief.forgiven[1].word == "Intellect"
    and bd.weaponRelief.forgiven[1].by == "B",
  "fixture 2: the mark names Intellect, forgiven by B")
check(type(br) == "string"
    and br:find(MINUS .. "11 Intellect (18% of pool)", 1, true) ~= nil,
  "fixture 2: the reason names the loss with its 18% share (got: " .. tostring(br) .. ")")

-- ── Fixture 3: the strictly-below boundary ───────────────────────
-- (a) A loss in the tier immediately below the deciding tier
-- forgives: Ret dungeon decides at tier 6 (Weapon DPS); Strength
-- sits at tier 7.
local av, _, ad = judge("PALADIN", "ret", 60, "dungeon",
  { WeaponDps = 25.0, Strength = 40 }, { WeaponDps = 20.0, Strength = 50 },
  { Strength = 260 })
eq(av, "UPGRADE", "fixture 3a: a loss in the tier immediately below forgives")
-- RE-PINNED (Jeremy, Dec 13, 2026): with Weapon DPS ranked at tier 3 the pair is
-- decided by Weapon DPS directly and relief is not engaged; the Strength loss is
-- carried by the ordinary fences, not the carve-out.
check(type(ad) == "table" and ad.decidedBy == "Weapon DPS" and ad.weaponRelief == nil,
  "fixture 3a: decided by Weapon DPS, carve-out not engaged (got "
  .. tostring(type(ad) == "table" and ad.decidedBy) .. ")")
-- (b) A loss AT the deciding tier's own level never forgives. No
-- shipped profile bundles WeaponDps with another word, so the tie
-- is pinned on a constructed profile whose deciding tier carries
-- both: the walk reads it as an intra-tier conflict (never a clean
-- gain), the relief never arms, and the pair keeps its .57 answer.
local bundled = { name = "Bundled (constructed)", kind = "order", tiers = {
  { name = "Weapon DPS", stats = { "WeaponDps", "Strength" } },
  { name = "Intellect", stats = { "Intellect" } },
} }
local tv, _, td = judge("PALADIN", "ret", 39, "leveling",
  { WeaponDps = 30.0, Strength = 40 }, { WeaponDps = 20.0, Strength = 50 },
  { Strength = 260 }, bundled)
eq(tv, "TRADE_OFF", "fixture 3b: a loss tied with the deciding tier is not forgiven")
check(type(td) == "table" and td.weaponRelief == nil,
  "fixture 3b: no relief mark on the tied-tier pair")

-- ── Fixture 4: the tank carve-out (binds A and B alike) ──────────
-- Constructed bear-shaped profile under the real feral_bear key
-- (see the header): Crit dominant (ungained), Weapon DPS tier 2,
-- Stamina / Armor / Intellect below.
local bear = { name = "Bear (constructed)", kind = "order", tiers = {
  { name = "Crit", stats = { "Crit" } },
  { name = "Weapon DPS", stats = { "WeaponDps" } },
  { name = "Stamina", stats = { "Stamina" } },
  { name = "Armor", stats = { "Armor" } },
  { name = "Intellect", stats = { "Intellect" } },
} }
local function bearJudge(cand, eq, pool)
  local s = { class = "DRUID", weightsKey = "feral_bear", level = 60, context = "dungeon" }
  return V.orderVerdict(cand, eq, s, nil, bear, true, pool)
end
-- (a) A Stamina loss WITHIN a tenth (5 of 100): A would forgive it;
-- the carve-out holds the pair at Trade-off and names the loss.
local cv, cr, cd = bearJudge(
  { WeaponDps = 30.0, Stamina = 45 }, { WeaponDps = 20.0, Stamina = 50 },
  { Stamina = 100 })
eq(cv, "TRADE_OFF", "fixture 4a: a within-fence Stamina loss on a tank stays a Trade-off")
check(type(cd) == "table" and type(cd.weaponReliefHeld) == "table"
    and cd.weaponReliefHeld.word == "Stamina"
    and cd.weaponReliefHeld.loss == 5,
  "fixture 4a: the held mark names the Stamina loss")
check(type(cr) == "string"
    and cr:find("the 5 Stamina you'd give up (5% of the 100 Stamina you have) "
      .. "is never forgiven on a tank profile", 1, true) ~= nil,
  "fixture 4a: the reason names the carve-out loss (got: " .. tostring(cr) .. ")")
-- (b) An Armor loss within a tenth: same hold, Armor named.
local wv, wr, wd = bearJudge(
  { WeaponDps = 30.0, Armor = 1900 }, { WeaponDps = 20.0, Armor = 2000 },
  { Armor = 2000 })
eq(wv, "TRADE_OFF", "fixture 4b: a within-fence Armor loss on a tank stays a Trade-off")
check(type(wd) == "table" and type(wd.weaponReliefHeld) == "table"
    and wd.weaponReliefHeld.word == "Armor",
  "fixture 4b: the held mark names Armor")
check(type(wr) == "string"
    and wr:find("never forgiven on a tank profile", 1, true) ~= nil,
  "fixture 4b: the reason carries the carve-out clause")
-- (c) A Stamina loss PAST the fence under a +50% gain: B would
-- forgive it; the carve-out holds it too.
local pv, pr, pd = bearJudge(
  { WeaponDps = 30.0, Stamina = 20 }, { WeaponDps = 20.0, Stamina = 50 },
  { Stamina = 100 })
eq(pv, "TRADE_OFF", "fixture 4c: a past-fence Stamina loss on a tank stays a Trade-off under B")
check(type(pd) == "table" and type(pd.weaponReliefHeld) == "table"
    and pd.weaponReliefHeld.word == "Stamina",
  "fixture 4c: the held mark names the Stamina loss")
-- (d) The companion pin: the carve-out is stat-scoped, not
-- profile-wide — the same tank profile forgives a NON-carve-out
-- minor loss (Intellect) within a tenth under A.
local uv, _, ud = bearJudge(
  { WeaponDps = 30.0, Intellect = 45 }, { WeaponDps = 20.0, Intellect = 50 },
  { Intellect = 200 })
eq(uv, "UPGRADE", "fixture 4d: a non-carve-out loss on a tank profile still forgives under A")
check(type(ud) == "table" and type(ud.weaponRelief) == "table"
    and ud.weaponRelief.forgiven[1].word == "Intellect"
    and ud.weaponRelief.forgiven[1].by == "A",
  "fixture 4d: the Intellect loss is forgiven by A on the tank profile")

-- ── Fixture 5: guardrail 1 — a spell stat decides ────────────────
-- Holy, Dungeon: Healing decides (tier 1) while the weapon DPS
-- doubles below it and an Intellect loss stands past the fence.
-- The relief does not exist when a spell stat decides: the pair
-- keeps its .57 Trade-off.
local sv, _, sd2 = judge("PALADIN", "holy", 40, "dungeon",
  { Healing = 50, WeaponDps = 30.0, Intellect = 20 },
  { Healing = 30, WeaponDps = 20.0, Intellect = 30 },
  { Healing = 62, Intellect = 60 })
eq(sv, "TRADE_OFF", "fixture 5: a Healing-decided pair is untouched by the relief")
check(type(sd2) == "table" and sd2.weaponRelief == nil,
  "fixture 5: no relief mark when a spell stat decides")

print(("touchstone_weapon_relief_spec: %d check(s), %d failed"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
