-- Prot Paladin repricing (v0.3.72-beta; repriced again Dec 13, 2026):
-- PALADIN.tank follows the Forever client, not the transferred
-- Classic-era survival pack.
--
-- The original defect, in the owner's words (Dec 6, 2026): the
-- transferred table (presets['paladin-prot'].survival) priced SPOW 0,
-- SPHOLY 0, INT 0, WDN 0 and put DEF 1.3 on top, above STA 1.0 — but
-- on this client a Protection paladin's damage and threat are almost
-- all Holy and scale off spell power (Consecration, Judgement, Holy
-- Strike, Holy Shield, Seal of Fury, Retribution Aura), and Blizzard's
-- Nov 17 Soulforge hotfix note said the set is "leaning more into
-- Paladin tanks favoring Spell Power as their primary stat." The
-- Dec 6 reprice fixed the shape: STA 1.0, SPOW 0.8, SPHOLY 0.8,
-- STR 0.5, WDN 3.0, BLOCK 0.5, HIT 0.3, AGI 0.2, INT 0.2, DEF 0.4,
-- DODGE 0.4, PARRY 0.3, ARMOR 0.35, HP5 0.3.
--
-- The Dec 13, 2026 reprice (the Dec 2026 Prot priorities review —
-- Wowhead's and Maxroll's Forever Protection guides lead,
-- ForeverUpgrades and the WoWForeverBiSList EP sets publish numbers,
-- Gemini Neon ruled the open questions; the owner's word) corrects
-- the levels: STA 1.0, DEF 1.2 (the published floor — pre-cap crit
-- immunity is a binary threshold, so no rescale), SPOW 0.8, SPHOLY
-- 0.8, HIT 0.8 (the published range, on the rating scale the parser
-- already speaks), DODGE 0.65, PARRY 0.6, BLOCK 0.5, AGI 0.35,
-- INT 0.2, STR 0.15, ARMOR 0.35, WDN 0, HP5 0. Dodge, Parry and
-- Agility are DIRECTIONAL rescaled values (the Dec 1, 2026 Stamina
-- change, 10 -> 15 health per point, and the lead guides' own
-- placement); weapon damage and HP5 are unsourced cleanup. Armor
-- keeps the Dec 6 price: this reprice's first cut dropped it to
-- 0.08 as inert cleanup, but the reverse tier spends the price,
-- the cut flipped the Dec 8, 2026 ruled Sash/Chain reads, and the
-- owner's Dec 13, 2026 ruling kept 0.35. The Dec 6 table's Blizzard Nov 17 citation is RETIRED:
-- the note names a direction, not a weight, and the table's source
-- string says so. Weights carries ONE table per class+spec
-- (Verdict.weightsFor takes no context), so the same table serves
-- endgame, where the tier lists carry the Defense caps themselves
-- (435 dungeon, 440 raid) as caps rather than weights. Spirit stays
-- 0; Expertise and Haste have no key in the weights schema at all,
-- so no table can price them (their tier placement carries them).
-- Every moved key is declared in the table's `directional` set with
-- a DIRECTIONAL note, the convention HIT's override established, and
-- the table's `source` names the overrides as NOT sourced. No other
-- table in the file changes — section 2 pins the neighbours,
-- including WARRIOR.tank, whose rows read like the paladin's and
-- must not move.
--
-- WHERE THE NUMBERS DECIDE — read before extending this spec. A
-- paladin's armour verdicts and weapon verdicts through the SHIPPED
-- path are led by the ORDER profiles (tier lists + fences):
-- Verdict.evaluate delegates to orderVerdict for every paladin spec,
-- and compareWeapon's order branch judges before its stat-led branch
-- is reached. The pack's numbers decide (a) the weighted seam — the
-- comparator the repo keeps as its weights instrument
-- (LEGACY_DOMINANCE_DECIDES, the same switch touchstone_weights_spec
-- §1f pins), whose trade-off resolution (weightedResolution) is the
-- arithmetic the weapon path spends on equal-claim pairs for the
-- specs that reach it — and (b) the tank weapon path's dominance
-- vocabulary, Verdict.tankWeaponOrder, which is DERIVED from the
-- priced words. Section 4 pins the tasked pairs through the seam
-- that reads the pack; section 5 pins the same pairs through the
-- shipped path. Two reads moved in this package, both pinned where
-- they live: §4's three seam pairs (at DEF 1.2 none of their margins
-- clears the seam's 3:1 weighted bar any more — the arithmetic is in
-- §4's comments — while a Hit pair added there still resolves,
-- proving the seam reads the new prices) and §5(a) (the leveling
-- order's own change — Defense third, not last — makes the pair a
-- Trade-off on the shipped path; the weights are not what moved it).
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
  STR = 0.15, AGI = 0.35, STA = 1.0, INT = 0.2, SPI = 0, ARMOR = 0.35,
  BARM = 0.35, BLOCK = 0.5, BLC = 0.5, HIT = 0.8, CRIT = 0, AP = 0, RAP = 0,
  MP5 = 0, HP5 = 0,
  DEF = 1.2, DODGE = 0.65, PARRY = 0.6, WDN = 0, FAP = 0, HEAL = 0,
  SPHOLY = 0.8, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0,
  SPARCANE = 0, SPOW = 0.8,
}
for key, want in pairs(EXPECT) do
  check(tank[key] == want,
    ("tank %s is %s (got %s)"):format(key, tostring(want), tostring(tank[key])))
end
-- Every moved key is declared directional; nothing else is.
local MOVED = { STR = true, AGI = true, INT = true, ARMOR = true, BLOCK = true,
  BARM = true, BLC = true,
  HIT = true, HP5 = true, DEF = true, DODGE = true, PARRY = true, WDN = true,
  SPHOLY = true, SPOW = true }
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
check(orderText == "Strength,Agility,Stamina,Intellect,Hit,Defense,Dodge,Parry,HolyPower,SpellPower",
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
-- 5 Defense gained, 0.8 x 13 against 1.2 x 5).
local GOTHIC = { "Gothic Plate Helmet of the Defender", "Head", "Plate",
  "362 Armor", "+14 Stamina", "Equip: Increased Defense +5.",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7." }
local SP_HELM = { "Helm E", "Plate", "362 Armor", "+14 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 20." }

-- ===========================================================================
-- 4. Through the weighted seam, the pairs follow the new prices
-- ===========================================================================
-- The seam resolves a mixed pair only when one side's weighted total
-- clears 3x the other's (weightedResolution). At the Dec 6 prices
-- (DEF 0.4) all three pairs cleared it; at DEF 1.2 none does — the
-- Defense side of each pair is three times heavier than it was:
--   (a) gain 20 SP x 0.8 = 16.0 against loss 8 Def x 1.2 = 9.6 (bar 28.8)
--   (b) gain 14 Sta x 1.0 = 14.0 against loss 5 Def x 1.2 = 6.0 (bar 18.0)
--   (c) loss 13 SP x 0.8 = 10.4 against gain 5 Def x 1.2 = 6.0 (bar 18.0)
-- so all three stay plain Trade-offs through the seam. That IS the
-- new prices deciding: Defense at the published floor is heavy
-- enough that these swaps are genuine trades under the seam's bar
-- too. The Hit pair below proves the seam still resolves where a
-- margin does clear: +3% Hit (30 rating x 0.8 = 24.0) against +5
-- Stamina (5.0, bar 15.0) — at the old HIT 0.3 the gain was 9.0 and
-- the pair stayed a Trade-off, so this leg fails on the old table.
V.LEGACY_DOMINANCE_DECIDES = true
local va, ra = V.evaluate({ canUse = true, line = A_CAND }, { line = A_WORN },
  protSpec("leveling"), nil, "head", TOTALS41)
check(va == "TRADE_OFF",
  "(a) spell power against Defense stays a Trade-off through the weighted "
    .. "seam at DEF 1.2, got " .. tostring(va))
check(type(ra) == "string"
  and ra:find("better on some stats, worse on others", 1, true) ~= nil,
  "(a) the reason is the unresolved trade-off (got " .. tostring(ra) .. ")")
local vb, rb = V.evaluate({ canUse = true, line = B_CAND }, { line = B_WORN },
  protSpec("leveling"), nil, "head", TOTALS41)
check(vb == "TRADE_OFF",
  "(b) Stamina against Defense stays a Trade-off through the weighted "
    .. "seam at DEF 1.2, got " .. tostring(vb))
check(type(rb) == "string"
  and rb:find("better on some stats, worse on others", 1, true) ~= nil,
  "(b) the reason is the unresolved trade-off (got " .. tostring(rb) .. ")")
local vc, rc = V.evaluate({ canUse = true, line = GOTHIC }, { line = SP_HELM },
  protSpec("leveling"), nil, "head", TOTALS41)
check(vc == "TRADE_OFF",
  "(c) the Gothic helm stays a Trade-off against the +SP helm through the "
    .. "weighted seam at DEF 1.2, got " .. tostring(vc))
check(type(rc) == "string"
  and rc:find("better on some stats, worse on others", 1, true) ~= nil,
  "(c) the reason is the unresolved trade-off (got " .. tostring(rc) .. ")")
local HIT_CAND = { "Helm H", "Plate", "300 Armor",
  "Equip: Improves your chance to hit by 3%." }
local HIT_WORN = { "Helm I", "Plate", "300 Armor", "+5 Stamina" }
local vh, rh = V.evaluate({ canUse = true, line = HIT_CAND },
  { line = HIT_WORN }, protSpec("leveling"), nil, "head", TOTALS41)
check(vh == "UPGRADE",
  "(d) +3% Hit resolves to an Upgrade through the weighted seam at HIT "
    .. "0.8, got " .. tostring(vh))
check(type(rh) == "string"
  and rh:find("the weighted gain outweighs the Stamina loss", 1, true) ~= nil,
  "(d) the reason names the weighted resolution (got " .. tostring(rh) .. ")")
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
check(sa == "TRADE_OFF",
  "(a) shipped, leveling: the Dec 13 leveling order (Spell Power second, "
    .. "Defense third) reads Trade-off — Defense is no minor loss now; "
    .. "this pin's #212-era read was Upgrade, got " .. tostring(sa))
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
