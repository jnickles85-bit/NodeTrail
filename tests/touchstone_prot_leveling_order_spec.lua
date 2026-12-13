-- Protection Paladin LEVELING order (the owner's leveling list —
-- Dec 6, 2026, superseded Dec 13, 2026): the nested `leveling` lists
-- on the three PALADIN Protection packs (prot / prot_defensive /
-- prot_offensive) follow the amendment lines added to
-- docs/forever-l60-stat-priorities-2026-11-29.txt, which carry the
-- Dec 2026 Prot priorities review's leveling order, NOT the sheet's
-- compiled Protection line (Stamina > Defense > Expertise > Spell
-- Power > Block Chance / Armor > …).
--
-- The original defect, in the owner's words (Dec 6, 2026): on the
-- shipped path, Protection armour verdicts follow the tier lists, not
-- the weights, and the leveling list the three packs carried was the
-- compiled sheet's line — Defense 440 FIRST — so at leveling levels,
-- where no character is near 440, every +Defense point outranked
-- Stamina and Spell Power. The Dec 6 fix re-sourced the record to the
-- sheet's Protection LEVELING amendment line (Neo's order, Defense
-- last). The Dec 13, 2026 amendment replaced that line outright, on
-- the owner's word: Defense third and FLAT (no cap chase while
-- leveling — Gemini Neon's ruling), Armor ranked, Expertise holding
-- its place, Strength / Weapon Damage tied at the bottom. The record
-- is marked DIRECTIONAL; the divergence is logged in
-- docs/touchstone-divergences.md §6. StatOrders.lua is NOT touched:
-- its MO-pal-lvl row stays the published class claim of record
-- (ruling D1), and no shipped verdict reads the register.
--
-- The order as encoded: Stamina > Spell Damage > Defense (the sheet's
-- standing 440 cap text rides the tier; below level 60 the cap cannot
-- be reached — 440 needs 140 bonus at 60 — so the tier is inert in
-- practice and Defense compares on size) > Armor > Hit (5% same-level
-- melee cap) > Block Chance > Expertise (6.5% soft cap) > Intellect >
-- Parry = Dodge (tied) > Agility > Crit > Haste > Strength = Weapon
-- Damage (tied, bottom). Hit stands alone rather than tied with its
-- neighbours (the generator's standing rule: a capped stat tied with
-- others takes its own tier). Spirit, Healing and HP5 are not on the
-- line and stay unranked while leveling.
--
-- §3–§4 are measured live behaviour on this package's pin through the
-- shipped verdict path (Verdict.evaluate — the same entry point the
-- tooltip and Gear Radar use), at the level-41 paladin's recorded
-- totals: §3 is the Leveling context, §4 the same pairs through the
-- Dungeon handoff (profileFor resolves to the packs' nested dungeon
-- list at any level in Dungeon — new in this package, pinned by
-- touchstone_prot_dungeon_order_spec.lua; the Leveling context hands
-- over at 60). One read moved between the #212 pin and this one:
-- §3(a) was an Upgrade there and is a Trade-off here — Defense left
-- the bottom tiers, so losing it for Spell Power is a real trade now,
-- not a minor loss. §4's three reads are unchanged.
--
-- Run from the repo root:  lua5.1 tests/touchstone_prot_leveling_order_spec.lua


local here = (arg and arg[0] or "tests/touchstone_prot_leveling_order_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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
check(type(V) == "table" and type(V.profileFor) == "function",
  "Verdict.lua loads with profileFor")

local function names(p)
  local t = {}
  for _, x in ipairs(p and p.tiers or {}) do t[#t + 1] = x.name end
  return table.concat(t, ",")
end
local function tierWords(p)
  local seen = {}
  for _, t in ipairs(p and p.tiers or {}) do
    for _, w in ipairs(t.stats or {}) do seen[w] = true end
  end
  return seen
end

-- ===========================================================================
-- 1. The encoded row IS the Dec 13 amendment's order, on all three packs
-- ===========================================================================
local WANT = "Stamina,Spell Damage,Defense,Armor,Hit,Block Chance,Expertise,Intellect,Avoidance,Agility,Crit,Haste,Strength & Weapon DPS"
for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  local pack = V.WEIGHTS.PALADIN[key]
  local lv = V.profileFor({ class = "PALADIN", weightsKey = key,
    context = "leveling", level = 41 })
  check(lv == pack.leveling,
    "PALADIN." .. key .. " at Leveling below 60 resolves to its leveling list")
  check(names(lv) == WANT,
    "PALADIN." .. key .. " leveling order is the Dec 13 amendment's (got " .. names(lv) .. ")")
  -- Words the amendment does not name are unranked while leveling.
  -- (Armor, Expertise, Crit, Parry and Dodge ARE named now.)
  local words = tierWords(lv)
  for _, absent in ipairs({ "Spirit", "Healing", "HP5" }) do
    check(words[absent] == nil,
      "PALADIN." .. key .. " leveling does not rank " .. absent)
  end
  local hit, def, exp = lv.tiers[5], lv.tiers[3], lv.tiers[7]
  check(hit.name == "Hit" and hit.capPercent == 5 and hit.hitKind == "melee"
      and #hit.stats == 1,
    "PALADIN." .. key .. " leveling Hit stands alone at the 5% melee cap")
  check(def.name == "Defense" and def.capValue == 440 and def.capUnit == "raw"
      and #def.stats == 1,
    "PALADIN." .. key .. " leveling Defense is third, capped at 440")
  check(exp.name == "Expertise" and exp.capPercent == 6.5
      and exp.valueUnit == "percent" and #exp.stats == 1,
    "PALADIN." .. key .. " leveling Expertise carries the 6.5% soft cap")
  check(type(lv.source) == "string"
      and lv.source:find("Dec 13, 2026 amendment", 1, true) ~= nil
      and lv.source:find("DIRECTIONAL", 1, true) ~= nil,
    "PALADIN." .. key .. " leveling source names the amendment and its DIRECTIONAL mark")
end

-- ===========================================================================
-- 2. Holy, Retribution and Warrior keep their lists, byte for byte in shape
-- ===========================================================================
local holyLv = V.profileFor({ class = "PALADIN", weightsKey = "holy",
  context = "leveling", level = 41 })
-- RE-PINNED (Jeremy, Dec 13, 2026): the sheet's Holy line now mirrors the
-- spec's endgame order — crit above Intellect, Haste added, Stamina last.
check(names(holyLv) == "Healing Power,Crit,Intellect,MP5,Haste,Spirit,Stamina",
  "Holy leveling is the sheet's Holy line with the owner order (got " .. names(holyLv) .. ")")
check(holyLv.source:find("Neo amendment", 1, true) == nil,
  "Holy leveling does not carry the Protection amendment")
local retLv = V.profileFor({ class = "PALADIN", weightsKey = "ret",
  context = "leveling", level = 41 })
-- RE-PINNED (Jeremy, Dec 13, 2026): the owner append puts Stamina dead last on
-- the sheet's Retribution line; the rest of the line is unchanged.
check(names(retLv) == "Weapon DPS,Hit,Expertise,Strength & Spell Damage & Holy Damage,Intellect,Crit,Agility & Attack Power,Stamina",
  "Retribution leveling is the sheet's Retribution line with Stamina appended (got " .. names(retLv) .. ")")
check(retLv.source:find("Neo amendment", 1, true) == nil,
  "Retribution leveling does not carry the Protection amendment")
local warLv = V.profileFor({ class = "WARRIOR", weightsKey = "prot",
  context = "leveling", level = 41 })
check(names(warLv) == "Stamina,Defense,Hit,Expertise,Armor,Agility & Critical Strike Chance,Strength,Expertise,Parry & Dodge & Block Value",
  "Warrior Protection leveling is unchanged (got " .. names(warLv) .. ")")

-- ===========================================================================
-- 3. The four tasked pairs, through the shipped path, at leveling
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
local function ev(cand, worn, context)
  local v, _, d = V.evaluate({ canUse = true, line = cand }, { line = worn },
    protSpec(context), nil, "head", TOTALS41)
  return v, d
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
-- (s) +14 Spirit vs +10 Stamina, same Armor: Spirit is unranked for
-- Protection, so the Stamina piece wins on the top tier.
local S_CAND = { "Helm F", "Plate", "300 Armor", "+14 Spirit" }
local S_WORN = { "Helm G", "Plate", "300 Armor", "+10 Stamina" }
-- (c) the Gothic Plate Helmet of the Defender against a same-level
-- +spell-power/+Stamina plate helm: the Gothic gives up 13 spell power
-- for 5 Defense, and on the amendment's order that is the wrong
-- direction (Spell Power second, Defense third).
local GOTHIC = { "Gothic Plate Helmet of the Defender", "Head", "Plate",
  "362 Armor", "+14 Stamina", "Equip: Increased Defense +5.",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7." }
local SP_HELM = { "Helm E", "Plate", "362 Armor", "+14 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 20." }

local va, da = ev(A_CAND, A_WORN, "leveling")
check(va == "TRADE_OFF" and da ~= nil and da.decidedBy == "Spell Damage",
  "(a) leveling: spell power over Defense — Trade-off by Spell Damage (was Upgrade on the #212 pin), got "
    .. tostring(va) .. " / " .. tostring(da and da.decidedBy))
local vb, db = ev(B_CAND, B_WORN, "leveling")
check(vb == "UPGRADE" and db ~= nil and db.decidedBy == "Stamina",
  "(b) leveling: Stamina beats Defense — Upgrade by Stamina, got "
    .. tostring(vb) .. " / " .. tostring(db and db.decidedBy))
local vs, ds = ev(S_CAND, S_WORN, "leveling")
check(vs == "NOT_UPGRADE" and ds ~= nil and ds.decidedBy == "Stamina",
  "(s) leveling: Spirit is unranked, Stamina decides — Not an upgrade, got "
    .. tostring(vs) .. " / " .. tostring(ds and ds.decidedBy))
local vc, dc = ev(GOTHIC, SP_HELM, "leveling")
check(vc == "NOT_UPGRADE" and dc ~= nil and dc.decidedBy == "Spell Damage",
  "(c) leveling: the Gothic helm is NOT an upgrade over the +SP helm, got "
    .. tostring(vc) .. " / " .. tostring(dc and dc.decidedBy))

-- ===========================================================================
-- 4. The leveling-to-dungeon handoff: same pairs, dungeon list, old reads
-- ===========================================================================
local ha, hda = ev(A_CAND, A_WORN, "dungeon")
check(ha == "TRADE_OFF" and hda ~= nil and hda.decidedBy == "Spell Damage",
  "handoff (a): in Dungeon the pair keeps its read (Trade-off), got "
    .. tostring(ha))
local hb, hdb = ev(B_CAND, B_WORN, "dungeon")
check(hb == "UPGRADE" and hdb ~= nil and hdb.decidedBy == "Stamina",
  "handoff (b): in Dungeon the pair keeps its read (Upgrade by Stamina), got "
    .. tostring(hb))
local hc, hdc = ev(GOTHIC, SP_HELM, "dungeon")
check(hc == "NOT_UPGRADE" and hdc ~= nil and hdc.decidedBy == "Spell Damage",
  "handoff (c): in Dungeon the pair keeps its read (Not an upgrade), got "
    .. tostring(hc))
for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  check(V.profileFor({ class = "PALADIN", weightsKey = key,
      context = "leveling", level = 60 }) == V.WEIGHTS.PALADIN[key],
    "PALADIN." .. key .. " at level 60 in Leveling hands back the endgame list")
  check(V.profileFor({ class = "PALADIN", weightsKey = key,
      context = "dungeon", level = 41 }) == V.WEIGHTS.PALADIN[key].dungeon,
    "PALADIN." .. key .. " in Dungeon resolves to its dungeon list at any level")
end

if failed > 0 then
  io.stderr:write(("touchstone_prot_leveling_order_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("touchstone_prot_leveling_order_spec: ok")
