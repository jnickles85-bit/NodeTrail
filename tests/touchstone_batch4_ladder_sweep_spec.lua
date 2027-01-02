-- touchstone_batch4_ladder_sweep_spec.lua — Positive pins for Batch 4 PR 6
-- (B4-65..B4-75 ladder sweep).
--
-- Run from the repo root:  lua tests/touchstone_batch4_ladder_sweep_spec.lua

local here = (arg and arg[0] or "tests/touchstone_batch4_ladder_sweep_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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

local function readFile(rel)
  local f = assert(io.open(root .. "/" .. rel, "rb"))
  local s = f:read("*a")
  f:close()
  return s
end

_G.UnitLevel = function() return 60 end
assert(loadfile(TOUCH .. "Constants.lua"))()
local W = assert(loadfile(TOUCH .. "Weights.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
check(type(W) == "table" and type(V) == "table", "Weights and Verdict load")

local function statSeq(p)
  local out = {}
  for _, t in ipairs(p and p.tiers or {}) do
    out[#out + 1] = table.concat(t.stats or {}, "+")
  end
  return table.concat(out, ",")
end

local function hasWord(p, word)
  for _, t in ipairs(p and p.tiers or {}) do
    for _, w in ipairs(t.stats or {}) do
      if w == word then return true, t end
    end
  end
  return false, nil
end

local function tierIndex(p, word)
  for i, t in ipairs(p and p.tiers or {}) do
    for _, w in ipairs(t.stats or {}) do
      if w == word then return i end
    end
  end
  return nil
end

-- 1. Rogue Combat & Subtlety Dec 27 ordering (no WeaponSkill, no 17% poison hit)
for _, key in ipairs({ "combat", "subtlety" }) do
  local p = V.WEIGHTS.ROGUE[key]
  check(p.updated == "2026-12-27" and p.fetched == "2026-12-31",
    "ROGUE." .. key .. " carries 2026-12-27 / 2026-12-31 dates")
  check(statSeq(p) == "Hit,Expertise,WeaponDps,Agility,Crit,Haste,Strength,AttackPower,Stamina",
    "ROGUE." .. key .. " raid order matches Dec 27 (got " .. statSeq(p) .. ")")
  check(statSeq(p.dungeon) == "Hit,Expertise,WeaponDps,Agility,Crit,Haste,Strength,AttackPower,Stamina",
    "ROGUE." .. key .. " dungeon order matches Dec 27 (got " .. statSeq(p.dungeon) .. ")")
  check(not hasWord(p, "WeaponSkill") and not hasWord(p.dungeon, "WeaponSkill"),
    "ROGUE." .. key .. " has no WeaponSkill")
  local hasPoison = false
  for _, t in ipairs(p.tiers) do
    if t.stats[1] == "Hit" and t.capPercent == 17 then hasPoison = true end
  end
  check(not hasPoison, "ROGUE." .. key .. " has no 17% poison hit window")
end
check(V.WEIGHTS.ROGUE.assassination.updated == "2026-12-27"
    and V.WEIGHTS.ROGUE.assassination.fetched == "2026-12-31",
  "ROGUE.assassination dates refreshed")

-- 2. Resto Shaman Dec 27 ordering
do
  local p = V.WEIGHTS.SHAMAN.resto
  check(p.updated == "2026-12-27" and p.fetched == "2026-12-31",
    "SHAMAN.resto carries 2026-12-27 / 2026-12-31 dates")
  check(statSeq(p) == "Healing,Crit,Haste,Intellect,Spirit,MP5,Stamina",
    "SHAMAN.resto raid order matches Dec 27 (got " .. statSeq(p) .. ")")
  check(statSeq(p.dungeon) == "Healing,Crit,Haste,Intellect,Spirit,MP5,Stamina",
    "SHAMAN.resto dungeon order matches Dec 27 (got " .. statSeq(p.dungeon) .. ")")
end

-- 3. Hunter BM/MM Intellect bundled beside AP/RAP + Survival no Expertise + caveat
for _, key in ipairs({ "beast_mastery", "marksmanship" }) do
  local p = V.WEIGHTS.HUNTER[key]
  check(statSeq(p) == "Hit,WeaponDps,Agility,AttackPower+RangedAttackPower+Intellect,Crit,Haste,Spirit,Stamina",
    "HUNTER." .. key .. " raid bundles Intellect beside AP/RAP (got " .. statSeq(p) .. ")")
  check(statSeq(p.dungeon) == "Hit,WeaponDps,Agility,AttackPower+RangedAttackPower+Intellect,Crit,Haste,Spirit,Stamina",
    "HUNTER." .. key .. " dungeon bundles Intellect beside AP/RAP (got " .. statSeq(p.dungeon) .. ")")
end
check(V.WEIGHTS.HUNTER.beast_mastery.updated == "2026-12-13", "HUNTER.beast_mastery updated 2026-12-13")
check(V.WEIGHTS.HUNTER.marksmanship.updated == "2026-12-17", "HUNTER.marksmanship updated 2026-12-17")
do
  local surv = V.WEIGHTS.HUNTER.survival
  check(surv.updated == "2026-12-19" and surv.fetched == "2026-12-31",
    "HUNTER.survival carries 2026-12-19 / 2026-12-31 dates")
  check(not hasWord(surv, "Expertise") and not hasWord(surv.dungeon, "Expertise"),
    "HUNTER.survival drops Expertise in raid and dungeon (Ruling 4)")
  local wantCav = "Careful Aim (when talented) converts Intellect into Attack Power, lifting Intellect alongside Strength and Attack Power in the live physical model; the static ladder keeps Intellect at its untalented rank."
  check(surv.caveat == wantCav and surv.dungeon.caveat == wantCav and surv.leveling.caveat == nil,
    "HUNTER.survival caveat present on raid/dungeon and nil on leveling")
end

-- 4. Feral Cat & Bear Off WeaponDps Tier 1 + zero FeralAttackPower + Weights FAP == 0 (28 keys)
do
  local cat = V.WEIGHTS.DRUID.feral_cat
  check(cat.updated == "2026-12-04" and cat.fetched == "2026-12-31", "DRUID.feral_cat dates")
  check(cat.tiers[1].stats[1] == "WeaponDps" and cat.dungeon.tiers[1].stats[1] == "WeaponDps",
    "DRUID.feral_cat elevates WeaponDps to Tier 1 in raid and dungeon")
  local bo = V.WEIGHTS.DRUID.feral_bear_offensive
  check(bo.updated == "2026-12-31" and bo.fetched == "2026-12-31", "DRUID.feral_bear_offensive dates")
  check(bo.tiers[1].stats[1] == "WeaponDps" and bo.dungeon.tiers[1].stats[1] == "WeaponDps",
    "DRUID.feral_bear_offensive elevates WeaponDps to Tier 1 in raid and dungeon")
  for _, key in ipairs({ "feral_cat", "feral_bear", "feral_bear_offensive" }) do
    local p = V.WEIGHTS.DRUID[key]
    check(not hasWord(p, "FeralAttackPower") and not hasWord(p.dungeon, "FeralAttackPower"),
      "DRUID." .. key .. " carries zero FeralAttackPower in raid/dungeon")
  end
  check(W.DRUID.melee.FAP == 0, "Weights DRUID.melee.FAP == 0")
  check(W.DRUID.tank.FAP == 0, "Weights DRUID.tank.FAP == 0")
  check(not (W.DRUID.tank.directional and W.DRUID.tank.directional.FAP),
    "Weights DRUID.tank.directional no longer marks FAP")
  for _, sk in ipairs({ "melee", "tank" }) do
    local n = 0
    for _, v in pairs(W.DRUID[sk]) do if type(v) == "number" then n = n + 1 end end
    check(n == 28, "Weights DRUID." .. sk .. " keeps 28-key schema (got " .. n .. ")")
  end
end

-- 5. Resto Druid exact 5-stat Spirit > Healing > MP5 > Intellect > Stamina (no Crit/Haste)
do
  local rd = V.WEIGHTS.DRUID.resto
  check(rd.updated == "2026-12-30" and rd.fetched == "2026-12-31", "DRUID.resto dates")
  check(statSeq(rd) == "Spirit,Healing,MP5,Intellect,Stamina",
    "DRUID.resto raid is exact 5-stat Maxroll list (got " .. statSeq(rd) .. ")")
  check(statSeq(rd.dungeon) == "Spirit,Healing,MP5,Intellect,Stamina",
    "DRUID.resto dungeon is exact 5-stat Maxroll list (got " .. statSeq(rd.dungeon) .. ")")
  check(not hasWord(rd, "Crit") and not hasWord(rd, "Haste")
      and not hasWord(rd.dungeon, "Crit") and not hasWord(rd.dungeon, "Haste"),
    "DRUID.resto drops Crit and Haste from ranked tiers")
end

-- 6. Shadow Priest Hit > Crit > Spell/Shadow > Haste
do
  local sp = V.WEIGHTS.PRIEST.shadow
  check(sp.updated == "2026-12-08" and sp.fetched == "2026-12-31", "PRIEST.shadow dates")
  check(statSeq(sp) == "Hit,Crit,SpellDamage+SpellPower+ShadowPower,Haste,Intellect,Spirit,Stamina",
    "PRIEST.shadow raid order matches Dec 8 (got " .. statSeq(sp) .. ")")
  check(statSeq(sp.dungeon) == "Hit,Crit,SpellDamage+SpellPower+ShadowPower,Haste,Intellect,Spirit,Stamina",
    "PRIEST.shadow dungeon order matches Dec 8 (got " .. statSeq(sp.dungeon) .. ")")
end

-- 7. Demo Warlock Crit > Hit
do
  local dl = V.WEIGHTS.WARLOCK.demonology
  check(dl.updated == "2026-12-23" and dl.fetched == "2026-12-31", "WARLOCK.demonology dates")
  check(tierIndex(dl, "Crit") < tierIndex(dl, "Hit"),
    "WARLOCK.demonology raid ranks Crit above Hit")
  check(tierIndex(dl.dungeon, "Crit") < tierIndex(dl.dungeon, "Hit"),
    "WARLOCK.demonology dungeon ranks Crit above Hit")
end

-- 8. Mage Fire/Frost Haste > Intellect and Arcane Intellect > Haste
do
  local arc = V.WEIGHTS.MAGE.arcane
  local fire = V.WEIGHTS.MAGE.fire
  local frost = V.WEIGHTS.MAGE.frost
  check(arc.updated == "2026-12-05" and fire.updated == "2026-12-05" and frost.updated == "2026-12-15",
    "Mage updated dates refreshed")
  check(tierIndex(arc, "Intellect") < tierIndex(arc, "Haste"), "MAGE.arcane keeps Intellect above Haste")
  check(tierIndex(fire, "Haste") < tierIndex(fire, "Intellect")
      and tierIndex(fire.dungeon, "Haste") < tierIndex(fire.dungeon, "Intellect"),
    "MAGE.fire ranks Haste above Intellect in raid and dungeon")
  check(tierIndex(frost, "Haste") < tierIndex(frost, "Intellect")
      and tierIndex(frost.dungeon, "Haste") < tierIndex(frost.dungeon, "Intellect"),
    "MAGE.frost ranks Haste above Intellect in raid and dungeon")
end

-- 9. Enhancement updated == 2026-12-06, Spell Damage alone, B4-74 note text
do
  local enh = V.WEIGHTS.SHAMAN.enhancement
  check(enh.updated == "2026-12-06" and enh.fetched == "2026-12-31",
    "SHAMAN.enhancement carries 2026-12-06 / 2026-12-31 dates")
  check(enh.tiers[8].name == "Spell Damage" and not hasWord(enh, "NaturePower") and not hasWord(enh, "FirePower"),
    "SHAMAN.enhancement raid tier 8 is Spell Damage alone")
  check(enh.dungeon.tiers[8].name == "Spell Damage"
      and not hasWord(enh.dungeon, "NaturePower") and not hasWord(enh.dungeon, "FirePower"),
    "SHAMAN.enhancement dungeon tier 8 is Spell Damage alone")
  local wantNote = "Batch 4 (Dec 31, 2026, N-505-3): Spell Piercing — item #8 on the 2026-12-06 page, formerly #6 — removed from ranked tiers (PR #401 pattern); named as unmeasured in data/wowhead_profile_caveats.json."
  check(readFile("data/wowhead_stat_priorities.json"):find(wantNote, 1, true) ~= nil,
    "wowhead_stat_priorities.json carries exact B4-74 note text")
  check(readFile("data/dungeon_stat_priorities.json"):find(wantNote, 1, true) ~= nil,
    "dungeon_stat_priorities.json carries exact B4-74 note text")
end

print(string.format("touchstone_batch4_ladder_sweep_spec: %d checks, %d failed", checks, failed))
os.exit(failed == 0 and 0 or 1)
