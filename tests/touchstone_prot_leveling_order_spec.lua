-- Protection Paladin LEVELING order (v0.3.73-beta): the shipped path's
-- leveling list for Protection follows Neo's Forever order, not the
-- compiled priority sheet's Protection line.
--
-- The defect, in the owner's words (Dec 6, 2026): on the shipped path,
-- Protection armour verdicts follow the tier lists, not the weights (the
-- v0.3.72-beta weight reprice moved 0 of 4,320 armour verdicts). The
-- leveling list the three Protection packs carried was the compiled
-- sheet's Protection line — Defense 440 FIRST — so at leveling levels,
-- where no character is near 440, every +Defense point outranked Stamina
-- and Spell Power: a +spell-power plate piece graded behind a +Defense
-- piece, and Stamina lost to Defense the same way.
--
-- The fix is a re-source, not a new mechanism. Verdict.profileFor is
-- already spec-scoped: a Protection paladin in the Leveling context below
-- 60 is handed PALADIN.prot's nested `leveling` list. The one Protection
-- record in data/leveling_stat_priorities.json (emitted into prot,
-- prot_defensive and prot_offensive alike) now points at the sheet's
-- Protection LEVELING amendment line (added to
-- docs/forever-l60-stat-priorities-2026-11-29.txt Dec 6, 2026), which
-- carries Neo's order (Forever research, build 71309), marked
-- DIRECTIONAL with Blizzard's Nov 17, 2026 Soulforge hotfix note as the
-- supporting primary source. The divergence is logged in
-- docs/touchstone-divergences.md. StatOrders.lua is NOT touched: its
-- MO-pal-lvl row stays the published class claim of record (ruling D1),
-- and no shipped verdict reads the register.
--
-- The order as encoded: Stamina > Spell Power > Weapon Damage / Strength
-- (tied) > Block Chance > Hit (5% same-level melee cap) > Agility >
-- Intellect > Defense (440 cap, last). Two of the amendment's notes ride
-- in the line as notes only — weapon damage and Strength lead at levels
-- 1-19, Block Chance is a damage stat from 40 — because the tier format
-- has no level-band field. Hit stands alone ahead of Agility rather than
-- tied with it (the generator's standing rule: a capped stat tied with
-- others takes its own tier). Spirit is not on the line (dead for
-- Protection: mana comes from Shield Specialization block procs), and
-- neither is Armor — both are unranked for Protection while leveling.
--
-- Measured against the pre-change tree: the four pairs in section 3 read
-- TRADE_OFF / TRADE_OFF / NOT_UPGRADE / TRADE_OFF there (the first,
-- second and fourth decided by Defense); a fixed-input sweep of 4,320
-- single-word gain/loss pairs through orderVerdict flips 1,308 verdicts,
-- every one of them PALADIN Protection at leveling, and none for Holy,
-- Retribution or Warrior. The standard 82,656-case corpus is
-- byte-identical in both pool modes — its per-profile cases are built
-- from one dominance pair per profile, and Protection leveling's picked
-- pair (a Stamina-over-Spell-Power shape) has the same relative order on
-- both lists, so the corpus cannot see this change; the sweep and this
-- spec are the measurement.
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
-- 1. The encoded row IS Neo's order, on all three Protection packs
-- ===========================================================================
local WANT = "Stamina,Spell Damage,Weapon DPS & Strength,Block Chance,Hit,Agility,Intellect,Defense"
for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  local pack = V.WEIGHTS.PALADIN[key]
  local lv = V.profileFor({ class = "PALADIN", weightsKey = key,
    context = "leveling", level = 41 })
  check(lv == pack.leveling,
    "PALADIN." .. key .. " at Leveling below 60 resolves to its leveling list")
  check(names(lv) == WANT,
    "PALADIN." .. key .. " leveling order is Neo's (got " .. names(lv) .. ")")
  local words = tierWords(lv)
  for _, absent in ipairs({ "Spirit", "Armor", "Expertise", "Crit",
      "Dodge", "Parry" }) do
    check(words[absent] == nil,
      "PALADIN." .. key .. " leveling does not rank " .. absent)
  end
  local hit, def = lv.tiers[5], lv.tiers[8]
  check(hit.name == "Hit" and hit.capPercent == 5 and hit.hitKind == "melee"
      and #hit.stats == 1,
    "PALADIN." .. key .. " leveling Hit stands alone at the 5% melee cap")
  check(def.name == "Defense" and def.capValue == 440 and def.capUnit == "raw"
      and #def.stats == 1,
    "PALADIN." .. key .. " leveling Defense is last, capped at 440")
  check(type(lv.source) == "string"
      and lv.source:find("Neo amendment", 1, true) ~= nil
      and lv.source:find("DIRECTIONAL", 1, true) ~= nil,
    "PALADIN." .. key .. " leveling source names the amendment and its DIRECTIONAL mark")
end

-- ===========================================================================
-- 2. Holy, Retribution and Warrior keep their lists, byte for byte in shape
-- ===========================================================================
local holyLv = V.profileFor({ class = "PALADIN", weightsKey = "holy",
  context = "leveling", level = 41 })
check(names(holyLv) == "Healing Power,Intellect,Crit,MP5,Spirit,Stamina",
  "Holy leveling is the sheet's Holy line, unchanged (got " .. names(holyLv) .. ")")
check(holyLv.source:find("Neo amendment", 1, true) == nil,
  "Holy leveling does not carry the Protection amendment")
local retLv = V.profileFor({ class = "PALADIN", weightsKey = "ret",
  context = "leveling", level = 41 })
check(names(retLv) == "Weapon DPS,Hit,Expertise,Strength & Spell Damage & Holy Damage,Intellect,Crit,Agility & Attack Power",
  "Retribution leveling is the sheet's Retribution line, unchanged (got " .. names(retLv) .. ")")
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
-- for 5 Defense, and on Neo's order that is the wrong direction.
local GOTHIC = { "Gothic Plate Helmet of the Defender", "Head", "Plate",
  "362 Armor", "+14 Stamina", "Equip: Increased Defense +5.",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7." }
local SP_HELM = { "Helm E", "Plate", "362 Armor", "+14 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 20." }

local va, da = ev(A_CAND, A_WORN, "leveling")
check(va == "UPGRADE" and da ~= nil and da.decidedBy == "Spell Damage",
  "(a) leveling: spell power beats Defense — Upgrade by Spell Damage, got "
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
-- 4. The leveling-to-dungeon handoff: same pairs, endgame list, old reads
-- ===========================================================================
local ha, hda = ev(A_CAND, A_WORN, "dungeon")
check(ha == "TRADE_OFF" and hda ~= nil and hda.decidedBy == "Spell Damage",
  "handoff (a): in Dungeon the pair keeps its endgame read (Trade-off), got "
    .. tostring(ha))
local hb, hdb = ev(B_CAND, B_WORN, "dungeon")
check(hb == "UPGRADE" and hdb ~= nil and hdb.decidedBy == "Stamina",
  "handoff (b): in Dungeon the pair keeps its endgame read (Upgrade by Stamina), got "
    .. tostring(hb))
local hc, hdc = ev(GOTHIC, SP_HELM, "dungeon")
check(hc == "NOT_UPGRADE" and hdc ~= nil and hdc.decidedBy == "Spell Damage",
  "handoff (c): in Dungeon the pair keeps its endgame read (Not an upgrade), got "
    .. tostring(hc))
for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  check(V.profileFor({ class = "PALADIN", weightsKey = key,
      context = "leveling", level = 60 }) == V.WEIGHTS.PALADIN[key],
    "PALADIN." .. key .. " at level 60 in Leveling hands back the endgame list")
  check(V.profileFor({ class = "PALADIN", weightsKey = key,
      context = "dungeon", level = 41 }) == V.WEIGHTS.PALADIN[key],
    "PALADIN." .. key .. " in Dungeon resolves to the endgame list at any level")
end

if failed > 0 then
  io.stderr:write(("touchstone_prot_leveling_order_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("touchstone_prot_leveling_order_spec: ok")
