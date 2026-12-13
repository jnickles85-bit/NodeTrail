-- Prot Paladin repricing (v0.3.72-beta): PALADIN.tank follows the Forever
-- client, not the transferred Classic-era survival pack.
--
-- The defect, in the owner's words (Dec 6, 2026): the transferred table
-- (presets['paladin-prot'].survival) priced SPOW 0, SPHOLY 0, INT 0, WDN 0
-- and put DEF 1.3 on top, above STA 1.0 — but on this client a Protection
-- paladin's damage and threat are almost all Holy and scale off spell power
-- (Consecration, Judgement, Holy Strike, Holy Shield, Seal of Fury,
-- Retribution Aura), and Blizzard's Nov 17 Soulforge hotfix note says the
-- set is "leaning more into Paladin tanks favoring Spell Power as their
-- primary stat." Any user tanking on a paladin got +SP gear graded as no
-- gain anywhere the pack prices.
--
-- The reprice (Weights.lua.patch — the table is vendored, so the change
-- rides the patch lane): STA 1.0, SPOW 0.8, SPHOLY 0.8, STR 0.5, WDN 3.0
-- (half of Retribution's 6.0: a tank's weapon is the smaller half of its
-- threat), BLOCK 0.5, HIT 0.3, AGI 0.2, INT 0.2, DEF 0.4, DODGE 0.4,
-- PARRY 0.3, ARMOR 0.35. Defense is demoted, NOT zeroed: Weights carries
-- ONE table per class+spec (Verdict.weightsFor takes no context), so the
-- same table serves endgame, where Protection still climbs to the 440 cap
-- the tier lists carry. Spirit stays 0; Haste and spell penetration have
-- no key in the weights schema at all, so no table can price them. Every
-- moved key is declared in the table's `directional` set with a
-- DIRECTIONAL note, the convention HIT's override established, and the
-- table's `source` names the overrides as NOT sourced. No other table in
-- the file changes — section 2 pins the neighbours, including WARRIOR.tank,
-- whose rows are textually identical to the paladin's and must not move.
--
-- WHERE THE NUMBERS DECIDE — read before extending this spec. A paladin's
-- armour verdicts and weapon verdicts through the SHIPPED path are led by
-- the ORDER profiles (tier lists + fences): Verdict.evaluate delegates to
-- orderVerdict for every paladin spec, and compareWeapon's order branch
-- judges before its stat-led branch is reached. The pack's numbers decide
-- (a) the weighted seam — the comparator the repo keeps as its weights
-- instrument (LEGACY_DOMINANCE_DECIDES, the same switch
-- touchstone_weights_spec §1f pins), whose trade-off resolution
-- (weightedResolution) is the arithmetic the weapon path spends on
-- equal-claim pairs for the specs that reach it — and (b) the tank weapon
-- path's dominance vocabulary, Verdict.tankWeaponOrder, which is DERIVED
-- from the priced words. Sections 4 and 5 pin the three tasked pairs
-- through the seam that reads the pack; section 6 pins the same pairs
-- through the shipped path, where their reads do NOT move — that is the
-- architecture's boundary, pinned so a future widening of the pack's
-- reach is loud, not silent.
--
-- Fails on the pre-reprice tree in sections 1, 3 and 4 (the old table
-- answers SPOW 0 / DEF 1.3, the old vocabulary lacks SpellPower, and pair
-- (a) reads "worse on Defense" through the weighted seam); sections 2, 5's
-- neighbour checks and 6 pass on both trees, as they must.
--
-- Run from the repo root:  lua5.1 tests/touchstone_prot_paladin_reprice_spec.lua

local here = (arg and arg[0] or "tests/touchstone_prot_paladin_reprice_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

package.path = TOUCH .. "?.lua;" .. TOUCH .. "?/init.lua;" .. package.path
local function load(name)
  local chunk, err = loadfile(TOUCH .. name)
  check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
  if not chunk then return nil end
  return chunk("MightiePack", {})
end
load("Constants.lua")
load("Weights.lua")
local V = load("ChestAdvisor/Verdict.lua")
check(type(V) == "table" and type(V.weightsFor) == "function",
  "Verdict.lua loads with weightsFor")

-- ===========================================================================
-- 1. The resolved tank table IS the repriced table
-- ===========================================================================
local tank = V.weightsFor("PALADIN", nil, "TANK")
check(type(tank) == "table", "the tank table resolves")
local EXPECT = {
  STR = 0.5, AGI = 0.2, STA = 1.0, INT = 0.2, SPI = 0, ARMOR = 0.35,
  BLOCK = 0.5, HIT = 0.3, CRIT = 0, AP = 0, RAP = 0, MP5 = 0, HP5 = 0.3,
  DEF = 0.4, DODGE = 0.4, PARRY = 0.3, WDN = 3.0, FAP = 0, HEAL = 0,
  SPHOLY = 0.8, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0,
  SPARCANE = 0, SPOW = 0.8,
}
for key, want in pairs(EXPECT) do
  check(tank[key] == want,
    ("tank %s is %s (got %s)"):format(key, tostring(want), tostring(tank[key])))
end
-- Every moved key is declared directional; nothing else is.
local MOVED = { HIT = true, AGI = true, INT = true, BLOCK = true, DEF = true,
  DODGE = true, PARRY = true, WDN = true, SPHOLY = true, SPOW = true }
check(type(tank.directional) == "table", "the tank table declares a directional set")
if type(tank.directional) == "table" then
  for key in pairs(MOVED) do
    check(tank.directional[key] == true,
      "directional declares " .. key)
  end
  for key in pairs(tank.directional) do
    check(MOVED[key] == true,
      "directional declares nothing unmoved (found " .. tostring(key) .. ")")
  end
end
check(type(tank.source) == "string"
  and tank.source:find("presets%['paladin%-prot'%]%.survival") ~= nil
  and tank.source:find("DIRECTIONAL overrides, NOT sourced", 1, true) ~= nil,
  "the source keeps the pack cite and names the overrides as NOT sourced")

-- ===========================================================================
-- 2. The neighbours did not move
-- ===========================================================================
local holy = V.weightsFor("PALADIN", "spell", "HEALER")
-- RE-PINNED (combined spell-line fix, Dec 2026): Holy's SPOW is 0 now, by
-- that package's deliberate remedy, not by this reprice -- PALADIN.spell is
-- one of the four HEAL-bridged tables, and its SPOW was zeroed so the
-- weighted fold cannot spend a combined item's damage half twice (see
-- Weights.lua's bridge note). The neighbour guard's point stands: the
-- reprice itself never touched this table, and its Defense price is
-- still 0.
check(holy ~= nil and holy.SPOW == 0 and holy.DEF == 0,
  "Holy's table carries only its deliberate SPOW zero (no Defense price)")
local ret = V.weightsFor("PALADIN", "melee", "DAMAGER")
check(ret ~= nil and ret.WDN == 6.0 and ret.SPOW == 0.3,
  "Retribution's table is untouched (weaponDps 6.0, spellPower 0.3)")
local warriorTank = V.weightsFor("WARRIOR", nil, "TANK")
check(warriorTank ~= nil and warriorTank.DEF == 1.3 and warriorTank.DODGE == 1.1
  and warriorTank.PARRY == 0.9 and warriorTank.SPOW == 0 and warriorTank.WDN == 0,
  "WARRIOR.tank keeps the transferred prices (its rows read like the paladin's)")

-- ===========================================================================
-- 3. The tank weapon path's dominance vocabulary follows the prices
-- ===========================================================================
local order = V.tankWeaponOrder("PALADIN", nil, "TANK")
check(type(order) == "table", "tankWeaponOrder resolves")
local orderText = type(order) == "table" and table.concat(order, ",") or ""
check(orderText == "Strength,Agility,Stamina,Intellect,Hit,HP5,Defense,Dodge,Parry,WeaponDps,HolyPower,SpellPower",
  "the tank weapon vocabulary is the priced words in schema order (got "
    .. orderText .. ")")

-- ===========================================================================
-- The three tasked pairs, at the measured level-41 snapshot
-- ===========================================================================
local TOTALS41 = { stats = { Strength = 108, Agility = 45, Stamina = 140,
  Intellect = 89, Spirit = 83, Armor = 955, Defense = 205, Crit = 90,
  MP5 = 20, Hit = 40, AttackPower = 300 }, bonusHealing = 92,
  bonusDamage = 43, level = 41 }
local function protSpec(context)
  return { class = "PALADIN", weightsKey = "prot", level = 41,
    clientRole = "TANK", context = context,
    order = V.classRoleOrder("PALADIN", "spell") }
end
-- (a) +20 spell power vs +8 Defense, same Stamina, same Armor.
local A_CAND = { "Helm A", "Plate", "300 Armor", "+10 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 20." }
local A_WORN = { "Helm B", "Plate", "300 Armor", "+10 Stamina",
  "Equip: Increased Defense +8." }
-- (b) +14 Stamina vs +5 Defense, same Armor.
local B_CAND = { "Helm C", "Plate", "300 Armor", "+14 Stamina" }
local B_WORN = { "Helm D", "Plate", "300 Armor",
  "Equip: Increased Defense +5." }
-- (c) the Gothic Plate Helmet of the Defender against a same-level
-- +spell-power/+Stamina plate helm (the expected verdict from the new
-- weights: NOT an upgrade — the 13 spell power given up outweighs the
-- 5 Defense gained, 0.8 x 13 against 0.4 x 5).
local GOTHIC = { "Gothic Plate Helmet of the Defender", "Head", "Plate",
  "362 Armor", "+14 Stamina", "Equip: Increased Defense +5.",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7." }
local SP_HELM = { "Helm E", "Plate", "362 Armor", "+14 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 20." }

-- ===========================================================================
-- 4. Through the weighted seam, the pairs follow the new prices
-- ===========================================================================
V.LEGACY_DOMINANCE_DECIDES = true
local va, ra = V.evaluate({ canUse = true, line = A_CAND }, { line = A_WORN },
  protSpec("leveling"), nil, "head", TOTALS41)
check(va == "UPGRADE",
  "(a) spell power beats Defense through the weighted seam, got " .. tostring(va))
check(type(ra) == "string"
  and ra:find("the weighted gain outweighs the Defense loss", 1, true) ~= nil,
  "(a) the reason names the weighted resolution (got " .. tostring(ra) .. ")")
local vb, rb = V.evaluate({ canUse = true, line = B_CAND }, { line = B_WORN },
  protSpec("leveling"), nil, "head", TOTALS41)
check(vb == "UPGRADE",
  "(b) Stamina beats Defense through the weighted seam, got " .. tostring(vb))
check(type(rb) == "string"
  and rb:find("better on Stamina", 1, true) ~= nil,
  "(b) the reason names Stamina (got " .. tostring(rb) .. ")")
local vc, rc = V.evaluate({ canUse = true, line = GOTHIC }, { line = SP_HELM },
  protSpec("leveling"), nil, "head", TOTALS41)
check(vc == "NOT_UPGRADE",
  "(c) the Gothic helm is NOT an upgrade over the +SP helm under the new "
    .. "weights, got " .. tostring(vc))
check(type(rc) == "string"
  and rc:find("the weighted loss outweighs the Defense gain", 1, true) ~= nil,
  "(c) the reason names the weighted resolution (got " .. tostring(rc) .. ")")
V.LEGACY_DOMINANCE_DECIDES = false

-- ===========================================================================
-- 5. Through the shipped path, the same pairs keep their tier-led reads
-- ===========================================================================
local function shipped(cand, worn, context)
  local v, _, d = V.evaluate({ canUse = true, line = cand }, { line = worn },
    protSpec(context), nil, "head", TOTALS41)
  return v, d
end
local sa = shipped(A_CAND, A_WORN, "leveling")
check(sa == "UPGRADE",
  "(a) shipped, leveling: the #212 leveling order (Spell Power second, "
    .. "Defense last) reads Upgrade — it supersedes this pin's original "
    .. "Trade-off, which predated the leveling row, got " .. tostring(sa))
local sb, sbd = shipped(B_CAND, B_WORN, "dungeon")
check(sb == "UPGRADE" and sbd ~= nil and sbd.decidedBy == "Stamina",
  "(b) shipped, dungeon: Stamina's top tier decides an Upgrade, got "
    .. tostring(sb))
local sc, scd = shipped(GOTHIC, SP_HELM, "dungeon")
check(sc == "NOT_UPGRADE" and scd ~= nil and scd.decidedBy == "Spell Damage",
  "(c) shipped, dungeon: the spell-power tier refuses the Gothic helm, got "
    .. tostring(sc))

if failed > 0 then
  io.stderr:write(("touchstone_prot_paladin_reprice_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("touchstone_prot_paladin_reprice_spec: ok")
