-- statorders_fury_ladder_spec.lua — the WH-fury ladder correction
-- (owner's ruling, Dec 22, 2026; docs/touchstone-divergences.md §10).
--
-- Pins:
--   A. ORDERS["WH-fury"] is exactly the corrected transcription against
--      Wowhead's Fury guide (W5, 2026-12-19): Weapon Skill until 305 ->
--      Hit Chance until 8% -> Expertise until 6.5% -> Critical Strike
--      Chance -> Strength -> Agility -> Stamina. The pin's "Hit Chance
--      until 9%" with no Expertise step must never come back.
--   B. Every OTHER published claim (36 of 37) keeps its exact pin
--      sequence — the correction moves one row and no other, except the
--      two Priest rows re-pinned by the owner's ladder ruling of
--      Dec 22, 2026 (docs/touchstone-divergences.md §11): WH-holy-pr and
--      WH-shadow carry the ruled sequences below, and every other row
--      still stands at its pin sequence, which is what keeps this
--      whole-table check meaningful.
--   C. The claim resolves through the public lookup in both endgame
--      contexts (Raid and Dungeon share the endgame regime).
--
-- Run from the repo root:  lua5.1 tests/statorders_fury_ladder_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$")
if root == nil or root == "" then root = "." end

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    print("FAIL: " .. msg)
  end
end

assert(loadfile(root .. "/MightiePack/Modules/Touchstone/ChestAdvisor/StatOrders.lua"))()
local SO = _G.StatOrders
check(type(SO) == "table" and type(SO.CLAIMS) == "table", "StatOrders loads and publishes CLAIMS")
check(#SO.CLAIMS == 37, "37 published claims (28 endgame + 9 leveling)")

local function seqEq(a, b)
  if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
  for i = 1, #a do if a[i] ~= b[i] then return false end end
  return true
end

-- A. The corrected Fury ladder, verbatim.
local FURY = {
  "Weapon Skill until 305", "Hit Chance until 8%", "Expertise until 6.5%",
  "Critical Strike Chance", "Strength", "Agility", "Stamina",
}
local furyOrder, furySource = SO.get("Raid", "WARRIOR", "Fury")
check(furySource == "WH-fury", "A. Fury raid claim carries the WH-fury provenance id")
check(seqEq(furyOrder, FURY), "A. WH-fury order is Weapon Skill 305 -> Hit 8% -> Expertise 6.5% -> Crit -> Str -> Agi -> Sta")
local dungOrder = SO.get("Dungeon", "WARRIOR", "Fury")
check(seqEq(dungOrder, FURY), "C. WH-fury order is the same in Dungeon (endgame regime)")

-- B. Every other claim, exactly as the pin shipped it (measured from the
-- pin blob at base 749d4b50, not remembered).
local EXPECTED = {
["endgame|WARRIOR|Arms"] = { "Hit Chance until 8%", "Expertise until 6.5%", "Critical Strike Chance", "Strength", "Agility", "Haste", "Hit Chance after 8%" },
["endgame|WARRIOR|Protection"] = { "Stamina", "Defense until 440", "Armor", "Agility", "Defense after 440", "Parry", "Dodge", "Expertise (6.5%) soft cap", "Block Chance", "Attack Power/Strength", "Hit (8%) melee cap", "Crit", "Expertise (14%) hard cap", "Haste" },
["endgame|PALADIN|Holy"] = { "Healing Power", "Intellect", "Critical Strike", "Spirit" },
["endgame|PALADIN|Protection"] = { "Stamina", "Defense until 440", "Armor", "Agility", "Block Chance", "Defense after 440", "Spell Power (still need some threat)", "Parry", "Dodge", "Strength", "Hit (8%) melee cap", "Expertise (6.5%)", "Crit", "Hit (17%) spell cap", "Expertise (14%)", "Haste", "Intellect" },
["endgame|PALADIN|Retribution"] = { "Weapon Skill", "Weapon DPS & Speed", "Hit Chance (9%)", "Expertise (6.5%)", "Spell Damage", "Intellect", "Strength & Attack Power", "Agility & Critical Strike Chance", "Stamina" },
["endgame|HUNTER|Beast Mastery"] = { "% Hit Chance until 9%", "% Critical Strike Chance", "Agility", "Intellect", "(Ranged) Attack Power", "Spirit", "Stamina" },
["endgame|HUNTER|Marksmanship"] = { "% Hit Chance until 9%", "% Critical Strike Chance", "Agility", "Intellect", "(Ranged) Attack Power", "Spirit", "Stamina" },
["endgame|HUNTER|Survival"] = { "% Hit Chance", "% Critical Strike Chance", "Agility", "Strength", "Attack Power", "Intellect", "Spirit", "Stamina" },
["endgame|ROGUE|Assassination"] = { "Hit Chance until 8% (Ability cap)", "Expertise to 6.5%", "Weapon skill to 308", "Hit to 17% (Poison cap)", "Agility", "Critical Strike Chance", "Haste Rating", "Strength", "Attack Power", "Stamina" },
["endgame|ROGUE|Combat"] = { "Hit Chance until 8% (Ability cap)", "Expertise to 6.5%", "Weapon skill to 308", "Hit to 17% (Poison cap)", "Agility", "Critical Strike Chance", "Haste Rating", "Strength", "Attack Power", "Stamina" },
["endgame|ROGUE|Subtlety"] = { "Hit Chance until 8% (Ability cap)", "Expertise to 6.5%", "Weapon skill to 308", "Hit to 17% (Poison cap)", "Agility", "Critical Strike Chance", "Haste Rating", "Strength", "Attack Power", "Stamina" },
["endgame|PRIEST|Discipline"] = { "Healing Power", "Intellect", "Spirit", "Critical Strike Chance", "Spell Damage", "Stamina" },
["endgame|PRIEST|Holy"] = { "Healing Power", "Intellect", "Spirit", "Mana per 5 seconds", "Spell Critical Strike Chance", "Haste", "Stamina" },
["endgame|PRIEST|Shadow"] = { "Hit Chance until 17%", "Haste", "Spell Damage (Shadow Damage)", "Spell Critical Strike Chance", "Intellect", "Spirit", "Stamina" },
["endgame|SHAMAN|Elemental"] = { "Spell Piercing", "Haste / Cast Speed", "Hit Chance until 17%", "Spell Damage", "Critical Strike Chance", "Nature Damage / Fire Damage", "Intellect", "Spirit", "Strength (Only while leveling)", "Stamina" },
["endgame|SHAMAN|Enhancement"] = { "Hit Chance to minimum 8%", "Expertise to 6.5%", "Intellect", "Spell Damage", "Strength", "Spell Piercing", "Haste", "Critical Strike Chance", "Agility", "Spirit", "Stamina" },
["endgame|SHAMAN|Restoration"] = { "Spell Healing", "Critical Strike Chance", "Haste / Cast Speed", "Intellect", "Spirit", "Mp5", "Spell Damage (Only while leveling)", "Hit Chance until 17% (Only while leveling)", "Spell Piercing (Only while leveling)", "Strength (Only while leveling)", "Stamina" },
["endgame|MAGE|Arcane"] = { "Hit Chance until 17%", "Spell Damage (+ Arcane Damage)", "Critical Strike Chance", "Spell Piercing", "Haste", "Intellect", "Spirit", "Stamina" },
["endgame|MAGE|Fire"] = { "Hit Chance until 17%", "Spell Damage (+ Fire Damage)", "Critical Strike Chance", "Spell Piercing", "Haste", "Intellect", "Spirit", "Stamina" },
["endgame|MAGE|Frost"] = { "Hit Chance until 11-12% (you'll get 5-6 from talents)", "Critical Strike Chance", "Spell Damage (+Frost and Arcane Damage)", "Intellect", "Spirit", "Stamina" },
["endgame|WARLOCK|Affliction"] = { "Spell Power / + Shadow Damage", "Crit Chance", "Hit Chance (up to 12% from gear with 5/5 Suppression)", "Haste", "Spell Pierce", "Intellect", "Spirit" },
["endgame|WARLOCK|Demonology"] = { "Spell Power / + Fire Damage or + Shadow Damage (matching your build)", "Hit Chance (17% from gear, minus 1% per point in Suppression)", "Crit Chance", "Haste", "Spell Pierce", "Intellect", "Spirit" },
["endgame|WARLOCK|Destruction"] = { "Spell Power / + Fire Damage", "Crit Chance", "Hit Chance (up to 12% from gear with 5/5 Suppression)", "Haste", "Spell Pierce", "Intellect", "Spirit" },
["endgame|DRUID|Balance"] = { "Hit Chance until 17%", "Spell Damage", "Spell Penetration", "Critical Strike Chance", "Haste", "Intellect", "Spirit", "Stamina" },
["endgame|DRUID|Feral (cat)"] = { "1% Critical Strike Chance", "1% Hit Chance (8% cap)", "1% Reduced Dodge/Parry Chance (6.5% cap)", "1% Haste", "Weapon DPS", "Agility = Strength", "Attack Power", "Intellect", "Spirit", "Stamina" },
["endgame|DRUID|Feral (bear)"] = { "Stamina", "Defense until 440", "Armor", "Agility", "Avoidance", "Defense after 440" },
["endgame|DRUID|Restoration"] = { "Spell Healing", "Critical Strike Chance", "Spell Haste", "Spirit", "Intellect", "MP5", "Stamina" },
["leveling|WARRIOR|"] = { "Spirit", "Strength", "Agility", "Stamina", "Intellect" },
["leveling|PALADIN|"] = { "Weapon Damage", "Stamina and Spirit", "Intellect (Level 40+)", "Strength and Spell Power", "Healing Power and Agility" },
["leveling|HUNTER|"] = { "Agility", "Attack Power", "Stamina", "Spirit", "Intellect" },
["leveling|ROGUE|"] = { "Agility", "Strength", "Attack Power", "Stamina" },
["leveling|PRIEST|"] = { "Spellpower", "Spirit", "Intellect", "Stamina", "Crit", "Hit", "Haste", "MP5" },
["leveling|SHAMAN|"] = { "Strength = Attack Power", "Intellect", "Spellpower = Agility", "Spirit" },
["leveling|MAGE|"] = { "Spell Hit Chance up to (17%) when available", "Spell Power or the spell damage of your spec", "Spell Critical Strike Chance", "Spell Haste", "Intellect", "Spirit", "Stamina" },
["leveling|WARLOCK|"] = { "Spell Power", "Hit Chance", "Intellect", "Stamina", "Critical Strike Chance", "Spirit", "Haste" },
["leveling|DRUID|"] = { "Weapon Damage", "Strength, Agility and Attack Power", "Stamina & Spirit", "Intellect, Spell Power and Healing Power" },
}

local seen = 0
for _, c in ipairs(SO.CLAIMS) do
  local key = c.phase .. "|" .. c.class .. "|" .. (c.spec or "")
  if key == "endgame|WARRIOR|Fury" then
    check(seqEq(c.order, FURY), "B. CLAIMS row for WH-fury carries the corrected order")
  else
    seen = seen + 1
    check(seqEq(c.order, EXPECTED[key]), "B. claim " .. key .. " (" .. tostring(c.source) .. ") is unchanged")
  end
end
check(seen == 36, "B. 36 non-Fury claims compared")

print(string.format("%d checks, %d failed", checks, failed))
os.exit(failed == 0 and 0 or 1)
