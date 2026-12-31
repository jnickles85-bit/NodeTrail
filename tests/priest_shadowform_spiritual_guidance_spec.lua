-- priest_shadowform_spiritual_guidance_spec.lua — Priest live model fixes
-- (owner ruling Dec 22, 2026, Priest reference dossier Dec 22, 2026):
--
--   1. Caster PRIEST.shadow critMult 1.50 -> 2.00. Shadowform (Forever
--      1.60.1) grants +100% crit damage, so a Shadow crit deals 200% —
--      the same value Caster already gives Frost (Ice Shards) and
--      Affliction (Pandemic + Ruin) for their crit-damage talents.
--      Shadowform's separate +10% Shadow damage is deliberately NOT a
--      term: the model answers with a ratio under identical totals and
--      the profile's spell output is 100% Shadow, so a flat x1.10
--      multiplies both sides and cancels (see the profile comment in
--      Caster.lua, including the wand-mode edge). Baked assumption, as
--      with every talent assumption in Caster: the shadow profile is
--      judged in Shadowform, across leveling/dungeon/raid.
--   2. Healer PRIEST.holy spPerSpirit 0.20 -> 0.25. Spiritual Guidance's
--      live tooltip is 25% of Spirit as +Healing. Disc stays 0.0 (its
--      profile carries Meditation only); the talent's 8%-of-Spirit
--      damage leg is NOT priced (not a healer-model term).
--
-- Red-on-base contract: on unmodified main this spec fails on EXACTLY
-- the Priest assertions — A1, B1, B2, B3, B5, C1, D1, D2, D5 (9 checks).
-- Every no-movement pin (pure-SpellPower Shadow pair, dSpirit = 0 Holy
-- pair, Disc Spirit pair, all other profiles) passes on BOTH base and
-- head: they are the confinement proof, not filler.
--
-- Run from the repo root:  lua5.1 tests/priest_shadowform_spiritual_guidance_spec.lua

local here = (arg and arg[0] or "tests/priest_shadowform_spiritual_guidance_spec.lua")
  :match("^(.*)[/\\][^/\\]*$") or "."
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
local function near(a, b, eps)
  return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-9)
end

_G.UnitLevel = function() return 60 end
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
_G.Arbitration = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()

local pkg = {}
assert(loadfile(root .. "/MightiePack/Modules/Models/Physical.lua"))("MightiePack", pkg)
assert(loadfile(root .. "/MightiePack/Modules/Models/Tank.lua"))("MightiePack", pkg)
local C = assert(loadfile(root .. "/MightiePack/Modules/Models/Caster.lua"))("MightiePack", pkg)
local H = assert(loadfile(root .. "/MightiePack/Modules/Models/Healer.lua"))("MightiePack", pkg)
check(type(C) == "table" and type(C.judge) == "function", "setup: Caster model loads")
check(type(H) == "table" and type(H.judge) == "function", "setup: Healer model loads")

local profShadow = C.SPEC_PROFILES.PRIEST.shadow

-- ── A. Caster profile shape ─────────────────────────────────────────────
check(profShadow.critMult == 2.00,
  "A1. PRIEST.shadow critMult == 2.00 (Shadowform +100% crit damage)")
check(C.SPEC_PROFILES.MAGE.frost.critMult == 2.00
  and C.SPEC_PROFILES.WARLOCK.affliction.critMult == 2.00
  and C.SPEC_PROFILES.WARLOCK.destruction.critMult == 2.00,
  "A2. the in-file 2.00 precedents are unchanged (frost / affliction / destruction)")
check(C.SPEC_PROFILES.SHAMAN.elemental.critMult == 2.00
  and C.SPEC_PROFILES.DRUID.balance.critMult == 1.95
  and C.SPEC_PROFILES.MAGE.arcane.critMult == 2.00
  and C.SPEC_PROFILES.MAGE.fire.critMult == 2.10
  and C.SPEC_PROFILES.WARLOCK.demonology.critMult == 1.90,
  "A3. every other Caster profile's critMult matches (SHM-10 ele 2.00, B3-19 arcane 2.00 / fire 2.10, demo 1.90)")
check(profShadow.dotFrac == 0.55 and profShadow.intPerCrit60 == 59.5
  and profShadow.baseDmg60 == 500 and profShadow.coeff == 0.80,
  "A4. shadow's other fields are unchanged (dotFrac / intPerCrit60 held at 59.5 / base / coeff)")
check(C.PERTURB.critMultDelta == 0.15,
  "A5. the shared critMult perturbation delta stays 0.15 (band recentres on 2.00 by itself)")

-- ── B. Shadow margins: the crit leg doubles, nothing else moves ─────────
-- Totals: SP 400, crit 15%, hit 16% (raid). Equipped critFactor at
-- critMult m is 1 + 0.15 x (m - 1). At m = 2.00: eq = 1.15.
--   +28 Crit rating = +2% crit: cand 1.17 -> margin 1.17/1.15 - 1.
--     (At the old 1.50 the same pair read 1.085/1.075 - 1 = +0.9302%,
--     under the 1% floor: SIDEGRADE. At 2.00 it is decisive.)
--   +59.5 Intellect = +1% crit at 59.5 Int/crit: cand 1.16 -> 1.16/1.15 - 1.
--   +30 SpellPower: hitDmg 820 -> 844, critFactor cancels: 844/820 - 1,
--     identical at ANY critMult — the no-movement pin.
local function makeCasterTotals()
  return {
    level = 60, pool = 6500, regenCasting = 40,
    crit = 15.0, bonusHealing = 0, bonusDamage = 400, haste = 0,
    stats = { Strength = 40, Agility = 50, Stamina = 260, Intellect = 360, Spirit = 210, Armor = 900 },
    caster = { spellPower = 400, crit = 15.0, hit = 16.0, haste = 0, level = 60 },
  }
end
local SHADOW_RAID = { class = "PRIEST", weightsKey = "shadow", context = "raid", level = 60, playerHit = 16 }

do
  local tot = makeCasterTotals()
  local rCrit = C.judge({ Crit = 28 }, {}, SHADOW_RAID, tot)
  check(type(rCrit) == "table" and near(rCrit.margin, 1.17 / 1.15 - 1, 1e-9),
    "B1. shadow +28 Crit margin is the 2.00 identity 1.17/1.15 - 1 (got "
      .. tostring(rCrit and rCrit.margin) .. ")")
  check(type(rCrit) == "table" and rCrit.state == "UPGRADE",
    "B2. shadow +28 Crit is a decisive UPGRADE at 2.00 (was SIDEGRADE under the floor at 1.50)")
  local rInt = C.judge({ Intellect = 59.5 }, {}, SHADOW_RAID, tot)
  check(type(rInt) == "table" and near(rInt.margin, 1.16 / 1.15 - 1, 1e-9),
    "B3. shadow +59.5 Intellect margin is the 2.00 identity 1.16/1.15 - 1 (got "
      .. tostring(rInt and rInt.margin) .. ")")
  local rSP = C.judge({ SpellPower = 30 }, {}, SHADOW_RAID, tot)
  check(type(rSP) == "table" and near(rSP.margin, 844 / 820 - 1, 1e-9),
    "B4. shadow +30 SpellPower margin is 844/820 - 1 at any critMult (no-movement pin; got "
      .. tostring(rSP and rSP.margin) .. ")")
  local rDown = C.judge({}, { Crit = 28 }, SHADOW_RAID, tot)
  check(type(rDown) == "table" and near(rDown.margin, 1.13 / 1.15 - 1, 1e-9),
    "B5. shadow -28 Crit margin is the 2.00 identity 1.13/1.15 - 1 (got "
      .. tostring(rDown and rDown.margin) .. ")")
end

-- ── C. Healer profile shape ─────────────────────────────────────────────
check(H.SPEC_PROFILES.PRIEST.holy.spPerSpirit == 0.25,
  "C1. PRIEST.holy spPerSpirit == 0.25 (Spiritual Guidance, 25% of Spirit)")
check(H.SPEC_PROFILES.PRIEST.disc.spPerSpirit == 0.0
  and H.SPEC_PROFILES.PALADIN.holy.spPerSpirit == 0.0
  and H.SPEC_PROFILES.SHAMAN.resto.spPerSpirit == 0.0
  and H.SPEC_PROFILES.DRUID.resto.spPerSpirit == 0.0,
  "C2. disc and every other healer profile keep spPerSpirit == 0.0")

-- ── D. Holy Spirit margins: the Guidance leg scales x1.25, Disc is still ─
-- Totals (the healer fixture shape): bonusHealing 450, crit 14%, measured
-- slope 0. Equipped perCast = 1550 + 450 x 0.857 = 1935.65. A +40 Spirit
-- pair adds 40 x spPerSpirit x 0.857 to perCast; casts, critFactor and
-- the regen leg (slope 0) are identical on both sides, so the margin is
-- exactly (40 x spPerSpirit x 0.857) / 1935.65 — 0.00442745 at 0.25,
-- 0.00354196 at the old 0.20.
local function makeHealerTotals()
  return {
    level = 60, pool = 6200, bonusHealing = 450, bonusDamage = 0,
    crit = 14.0, haste = 0, regenCasting = 35, spiritSlope = 0,
    stats = { Strength = 50, Agility = 50, Stamina = 280, Intellect = 340, Spirit = 240, Armor = 1200 },
  }
end
local HOLY_RAID = { class = "PRIEST", weightsKey = "holy", context = "raid", level = 60 }
local DISC_RAID = { class = "PRIEST", weightsKey = "disc", context = "raid", level = 60 }
local PERCAST0 = 1550 + 450 * 0.857

do
  local tot = makeHealerTotals()
  local rSpi = H.judge({ Spirit = 40 }, {}, HOLY_RAID, tot)
  check(type(rSpi) == "table" and near(rSpi.margin, (40 * 0.25 * 0.857) / PERCAST0, 1e-9),
    "D1. holy +40 Spirit margin is the 0.25 identity (got " .. tostring(rSpi and rSpi.margin) .. ")")
  local scorer = H.prepareScorer(HOLY_RAID, tot, nil)
  check(type(scorer) == "table", "D0. prepareScorer succeeds for holy raid totals")
  if type(scorer) == "table" then
    check(near(scorer.scoreDelta({ Spirit = 40 }) - scorer.baseM,
        (40 * 0.25 * 0.857) * (scorer.baseM / PERCAST0), 1e-6),
      "D2. scorer numerator for +40 Spirit carries the 0.25 Guidance leg")
    check(near(scorer.scoreDelta({ Healing = 40 }) - scorer.baseM,
        (40 * 0.857) * (scorer.baseM / PERCAST0), 1e-6),
      "D3. scorer numerator for +40 Healing (dSpirit = 0) is the plain coefficient leg (no-movement pin)")
  end
  local rDn = H.judge({}, { Spirit = 40 }, HOLY_RAID, tot)
  check(type(rDn) == "table" and near(rDn.margin, -(40 * 0.25 * 0.857) / PERCAST0, 1e-9),
    "D5. holy -40 Spirit margin is the negative 0.25 identity (got " .. tostring(rDn and rDn.margin) .. ")")
  local rDisc = H.judge({ Spirit = 40 }, {}, DISC_RAID, tot)
  check(type(rDisc) == "table" and near(rDisc.margin, 0, 1e-12),
    "D4. disc +40 Spirit at slope 0 has margin exactly 0 (no Guidance leg, no-movement pin)")
end

io.stdout:write(string.format("priest_shadowform_spiritual_guidance_spec: %d checks, %d failed\n", checks, failed))
os.exit(failed == 0 and 0 or 1)
