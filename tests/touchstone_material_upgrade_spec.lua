-- A RANKED-STAT UPGRADE IS NOT SOFTENED BY A WORSE ARMOR MATERIAL
-- (fk/verdict-material-upgrade, Mightie's Featherbead Bracers, 2026-11-29).
--
-- His Tauren resto druid (Gear-for Auto / Restoration, Context Leveling)
-- hovered Featherbead Bracers (Cloth wrist, 14 Armor, +3 Intellect) against
-- worn Handstitched Leather Bracers (Leather wrist, 21 Armor, no other stats).
-- Blizzard compare: "-7 Armor, +3 Intellect". RestedXP called it an upgrade.
-- Touchstone printed "Sidegrade — leveling healing, inside the band on
-- throughput". Mightie: "looks like this one is placing the value of armor
-- over gaining stats for the actual role."
--
-- Root cause: Verdict.orderVerdict already called this an Upgrade, decided
-- by Intellect. Armor is not on the Resto list (it only breaks ties). The
-- lower-armor-material rule then softened that Upgrade to Trade-off because
-- the hovered item is Cloth and the worn one is Leather. The TRADE_OFF seam
-- handed the pair to the healer throughput model — which is documented not
-- to arbitrate a material-softened pair. In the Leveling context (a 12-second
-- fight, usually time-bound) +3 Intellect only moves throughput via a tiny
-- crit change, under the 1% floor, so the model answered SIDEGRADE. The
-- tooltip used that state. Armor never entered the throughput score.
--
-- The rule now: a worse armor material does not block a ranked-stat Upgrade
-- (armor type, like armor value, only breaks a tie). A genuine Trade-off on
-- a worse material still becomes Not-an-upgrade. The 2026-11-03 "Upgrade
-- softens to Trade-off" step is the policy this changes; flagged in the PR.
--
-- Run from the repo root:  lua5.1 tests/touchstone_material_upgrade_spec.lua

local here = (arg and arg[0] or "tests/touchstone_material_upgrade_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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

local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
check(type(V) == "table", "Verdict.lua loads")
_G.Arbitration = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
check(type(_G.Arbitration) == "table" and _G.Arbitration.ENABLED == true,
  "Arbitration.lua loads and is enabled")

-- The druid as buildSpec resolves it: Restoration by talents, healer, Leveling.
local RESTO = {
  class = "DRUID", role = "spell", clientRole = "HEALER", weightsKey = "resto",
  profileSource = "talents", talentTree = "Restoration", level = 14,
  context = "leveling",
  order = V.classRoleOrder("DRUID", "spell"),
}
-- The same druid at Dungeon context: the Wowhead endgame list. The guards in
-- section 2 were written against that list, so they use this spec.
local RESTO_END = {}
for k, val in pairs(RESTO) do RESTO_END[k] = val end
RESTO_END.context = "dungeon"

local function tierNames(p)
  local names = {}
  for _, tier in ipairs(p.tiers) do names[#names + 1] = tier.name end
  return table.concat(names, ",")
end

-- Leveling below 60 reads the leveling list: since FIN-11 the Restoration
-- Druid line of Mightie's stat priority doc (Mightie, 2026-11-29 and 11-30).
local prof = V.profileFor(RESTO)
check(type(prof) == "table" and prof.name == "Restoration" and prof.kind == "order"
    and prof.context == "leveling",
  "the leveling Resto druid profile is the order-only leveling list")
if type(prof) == "table" and type(prof.tiers) == "table" then
  -- Maxroll Dec 2026 Resto Druid leveling ties Intellect & Stamina above none.
  local want = "Spirit & Healing Power,Intellect & Stamina"
  check(tierNames(prof) == want,
    "leveling Resto tiers include Intellect and not Armor (got " .. tierNames(prof) .. ")")
end
local profEnd = V.profileFor(RESTO_END)
check(type(profEnd) == "table" and profEnd.name == "Restoration" and profEnd.kind == "order"
    and profEnd.context == "dungeon",
  "the dungeon Resto druid profile is the healer Dungeon order-only list (Dec 13, 2026)")
if type(profEnd) == "table" and type(profEnd.tiers) == "table" then
  -- Batch 4 PR 6 (B4-68 / C2-4 / D-05): Maxroll 2026-12-30 exact 5-stat list.
  local want = "Spirit,Healing Power,MP5,Intellect,Stamina"
  check(tierNames(profEnd) == want,
    "Resto tiers include Intellect and not Armor (got " .. tierNames(profEnd) .. ")")
end

local FEATHER = {
  "Featherbead Bracers", "Soulbound", "Wrist  Cloth", "14 Armor",
  "+3 Intellect", "Durability 20 / 20",
}
local HANDSTITCHED = {
  "Handstitched Leather Bracers", "Wrist  Leather", "21 Armor",
  "Requires Level 4",
}
local FEATHER_LEATHER = {
  "Featherbead Bracers", "Soulbound", "Wrist  Leather", "14 Armor",
  "+3 Intellect", "Durability 20 / 20",
}
local WANT = "decided by Intellect & Stamina [Restoration (talents)]"

-- The §5a measured healer the arbitration battery uses. With these totals the
-- pre-fix path answered SIDEGRADE (margin ~0.04%, under the 1% floor) and the
-- tooltip printed "Sidegrade — leveling healing, inside the band on throughput".
local MID = {
  pool = 2060, regenCasting = 5.5885, crit = 6.38, bonusHealing = 36, level = 34,
  regenMeasured = true,
  spell = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 },
  stats = { Intellect = 101, Spirit = 80, Armor = 400 },
}

local function judge(cand, worn, spec, totals)
  return V.evaluate({ canUse = true, line = cand }, { line = worn }, spec or RESTO, nil, "wrist", totals)
end

local function isUpgrade(tag, cand, worn, totals)
  local v, r, d = judge(cand, worn, RESTO, totals)
  check(v == "UPGRADE", tag .. ": Upgrade (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
  check(r == WANT, tag .. ": reason (got " .. tostring(r) .. ")")
  check(type(d) == "table" and d.decidedBy == "Intellect & Stamina" and d.orderOutcome == "upgrade",
    tag .. ": decided by Intellect & Stamina (got " .. tostring(d and d.decidedBy) .. ")")
  local arb = type(d) == "table" and d.arbitration or nil
  check(arb == nil or arb.state ~= "SIDEGRADE",
    tag .. ": must not carry a SIDEGRADE (got " .. tostring(arb and arb.state) .. ")")
  return v, r, d
end

-- ---- 1. Mightie's exact pair -----------------------------------------------
isUpgrade("1a: Featherbead vs Handstitched, no totals", FEATHER, HANDSTITCHED, nil)
isUpgrade("1b: same pair with the totals that used to print Sidegrade", FEATHER, HANDSTITCHED, MID)
isUpgrade("1c: same stats, both Leather (material rule does not apply)", FEATHER_LEATHER, HANDSTITCHED, MID)

-- The order walk itself, stats only: +3 Int vs -7 Armor is already Upgrade.
local ov, or_, od = V.orderVerdict({ Intellect = 3, Armor = 14 }, { Armor = 21 }, RESTO, nil, prof)
check(ov == "UPGRADE" and type(od) == "table" and od.decidedBy == "Intellect & Stamina",
  "1d: orderVerdict +3 Int -7 Armor is Upgrade by Intellect & Stamina (got " .. tostring(ov) .. ": " .. tostring(or_) .. ")")

-- ---- 2. Guards -------------------------------------------------------------
-- 2a. Armor alone, no ranked gain: still not an Upgrade, cloth or leather.
local v, r = judge({ "Cand", "Wrist  Cloth", "14 Armor" }, HANDSTITCHED)
check(v == "NOT_UPGRADE",
  "2a: cloth vs leather, armor only, is not an Upgrade (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
v, r = judge({ "Cand", "Wrist  Leather", "14 Armor" }, HANDSTITCHED)
check(v == "NOT_UPGRADE",
  "2a: leather vs leather, armor only, is not an Upgrade (got " .. tostring(v) .. ")")

-- 2b. A genuine Trade-off on a worse material is still Not-an-upgrade.
-- Healing Power (tier 2) vs Intellect (tier 4) is a real non-dominant ranked trade
-- (Spirit is tier 1 dominant on Resto Druid after Batch 4 PR 6 / B4-68).
local TRADE_C = { "Cand", "Wrist  Cloth", "14 Armor", "Equip: Increases healing done by spells and effects by up to 3." }
local TRADE_E = { "Worn", "Wrist  Leather", "21 Armor", "+1 Intellect" }
v, r = judge(TRADE_C, TRADE_E, RESTO_END)
check(v == "NOT_UPGRADE" and type(r) == "string" and r:find("cloth: you're wearing leather", 1, true),
  "2b: a Healing Power vs Intellect trade on cloth vs leather stays Not-an-upgrade (got " .. tostring(v) .. ": " .. tostring(r) .. ")")

-- 2c. The same trade, same material, stays a Trade-off (material rule silent).
v, r, d = judge({ "Cand", "Wrist  Leather", "14 Armor", "Equip: Increases healing done by spells and effects by up to 3." },
  { "Worn", "Wrist  Leather", "21 Armor", "+1 Intellect" }, RESTO_END)
check(v == "TRADE_OFF" and type(d) == "table" and d.tradeOffText == "+Healing vs −Intellect",
  "2c: the same trade, both leather, stays Trade-off (got " .. tostring(v) .. ": " .. tostring(r) .. ")")

-- 2d. A first-tier loss on cloth vs leather is still a Downgrade.
v, r = judge({ "Cand", "Wrist  Cloth", "14 Armor", "+3 Intellect" },
  { "Worn", "Wrist  Leather", "21 Armor", "+2 Spirit" }, RESTO_END)
check(v == "NOT_UPGRADE",
  "2d: losing Spirit on cloth vs leather stays a Downgrade (got " .. tostring(v) .. ": " .. tostring(r) .. ")")

-- 2e. Filling an empty slot is still an Upgrade (emptySlot short-circuit).
v, r = V.evaluate({ canUse = true, line = FEATHER }, nil, RESTO, nil, "wrist")
check(v == "UPGRADE", "2e: empty wrist is still an Upgrade (got " .. tostring(v) .. ": " .. tostring(r) .. ")")

-- 2f. Policy flag: a paladin's clean Strength win on cloth vs worn mail is
-- now an Upgrade too (the 2026-11-03 softening no longer applies to Upgrades).
local RET = { class = "PALADIN", role = "melee", clientRole = "DAMAGER",
  order = V.classRoleOrder("PALADIN", "melee"), level = 20 }
v, r, d = judge({ "Cand", "Wrist  Cloth", "10 Armor", "+5 Strength" },
  { "Worn", "Wrist  Mail", "16 Armor" }, RET)
check(v == "UPGRADE" and type(d) == "table" and d.decidedBy == "Strength",
  "2f: paladin +5 Strength cloth vs mail is an Upgrade (got " .. tostring(v) .. ": " .. tostring(r) .. ")")

-- 2g. A paladin Trade-off on cloth vs mail is still Not-an-upgrade.
-- Strength (tier 7) vs Agility (tier 9) is a real ranked trade; Stamina is
-- the only minor-loss tier, so this does not get waved off as Upgrade.
v, r = judge({ "Cand", "Wrist  Cloth", "10 Armor", "+5 Strength" },
  { "Worn", "Wrist  Mail", "16 Armor", "+4 Agility" }, RET)
check(v == "NOT_UPGRADE" and type(r) == "string" and r:find("cloth: you're wearing mail", 1, true),
  "2g: paladin Strength vs Agility on cloth vs mail stays Not-an-upgrade (got " .. tostring(v) .. ": " .. tostring(r) .. ")")

-- 2h. The healer model still answers SIDEGRADE for a genuine (same-material)
-- Intellect-vs-Healing trade whose margin sits under the 1% floor.
local A = _G.Arbitration
local j = A.judge({ Intellect = 6, Healing = 38 }, { Intellect = 12, Healing = 15 },
  { role = "spell", class = "PALADIN", context = "raid" }, MID)
check(type(j) == "table" and j.state == "SIDEGRADE",
  "2h: a genuine under-floor healing trade is still a Sidegrade (got " .. tostring(j and j.state) .. ")")

print(failed == 0 and "touchstone_material_upgrade_spec: ok"
  or ("touchstone_material_upgrade_spec: " .. failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
