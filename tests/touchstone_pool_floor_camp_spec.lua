-- touchstone_pool_floor_camp_spec.lua — CAMP ATTRIBUTION FOR THE
-- POOL FLOOR LEARNER (v0.3.57-beta; Jeremy's ruling, Dec 5, 2026,
-- from his live .56 session).
--
-- THE LIVE FACTS. The .56 learner's gate — any UnitStat positive-
-- buff column > 0 refuses the snapshot — could never pass on his
-- client: the columns carry the character's GEAR sums (his probe:
-- Stamina column +63, Intellect +86, Spirit +78, while the only
-- buff up was Camp Benefits: Enchanted Lute +9 all attributes,
-- Faction Banner +19 Spirit — the rest is his equipped gear). And
-- camp benefits cannot be cancelled and refresh in towns, so even
-- a corrected gate that merely skipped buffed reads would rarely
-- learn at all. His ruling: treat known flat buffs like gear —
-- subtract them by aura when present, then judge the residue, PER
-- WORD: Healing comes from GetSpellBonusHealing, which no
-- attribute buff touches, so the Holy Healing floor must learn
-- with camp up.
--
-- THE WORLD THIS SPEC MODELS (his numbers, decomposed):
--   gear: a hammer (+30 Spell Power), bracers (+32 Healing, +24
--     Spell Damage), a chest (589 Armor) — and no primary stats on
--     any piece, so the primary columns below are buff-only.
--     Attribution: Healing 32+30 = 62 = the bonus read; SpellDamage
--     24+30 = 54 = the damage read; Armor column 589 = the chest.
--   camp: POS columns { Str 9, Agi 9, Sta 9, Int 9, Spi 28 },
--     effective stats raised by the same, armor +211.
--
-- WHAT THIS PINS:
--   0. Control: a clean read learns with NO attribution clause.
--   1. Jeremy's fixture: Holy paladin, aura up + Camp Benefits
--      (Lute + Banner as two auras), no other buffs → the Healing
--      floor LEARNS, and the attempt line shows camp attributed,
--      not skipped — on a snapshot the old flag calls buffed.
--   2. The primary words learn at their DE-BUFFED values (the
--      camp flats taken back off): Intellect 123, not the buffed
--      132; Armor 864, not 1075. Attribution never bakes a buff
--      into a floor.
--   3. The combined shape: the same camp exposed as ONE aura
--      named "Camp Benefits" attributes the same flat set, and
--      the line names both benefits.
--   4. An UNKNOWN flat buff (an elixir the table does not know):
--      its stat's residue remains → Intellect held back and
--      named; Healing still learns (per-word gate).
--   5. A modified SPELL read (bonus healing far above what the
--      gear explains): Healing held back by its own residue;
--      the clean primaries still learn.
--   6. A worn item whose stats cannot be read: the attribution
--      is incomplete and NOTHING learns — the line says why.
--
-- ── v0.3.59 ADDENDUM ─────────────────────────────────────────────
-- The attribution rides the comparator's own worn read now (tooltip
-- lines through Verdict.statTable; the C_Item read is the parse's
-- explainer input only) — Jeremy's .57 session proved the API-only
-- sums explain about half the columns they claim to, because the
-- read is keyed by the bare item id and answers for the BASE
-- TEMPLATE: suffix stats and enchants never reach it. This world's
-- items therefore carry their LINES with the same sums the .57
-- world put in C_Item, and §6's broken mechanism moves from the API
-- read to the lines, with its line re-pinned to the distinct
-- "attribution incomplete" outcome. The live-number fixtures are
-- in touchstone_pool_floor_attribution_spec.lua.
--
-- Run from the repo root:  lua5.1 tests/touchstone_pool_floor_camp_spec.lua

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

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "auto", context = "dungeon", role = {} }

local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

local COMBAT = false
InCombatLockdown = function() return COMBAT end
UnitAffectingCombat = function() return COMBAT end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end

function GetInventoryItemID() return nil end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 40 end end
function UnitName(unit) if unit == "player" then return "Mightie Stank" end end

-- The worn side: slot 16 the hammer, slot 9 the bracers, slot 5
-- the chest. SWAPPED puts the stronger healing piece in hand;
-- BROKEN makes the bracers' tooltip lines unreadable (v0.3.59).
local SWAPPED, BROKEN = false, false
function GetInventoryItemLink(unit, slot)
  if unit ~= "player" then return nil end
  if slot == 16 then return SWAPPED and "item:9003" or "item:9001" end
  if slot == 9 then return "item:9002" end
  if slot == 5 then return "item:9004" end
  return nil
end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, "INVTYPE_WRIST", 0, 14, 4
  end,
  GetItemInfo = function() return nil end,
  GetItemStats = function(arg)
    if arg == "item:9001" then
      return { ITEM_MOD_SPELL_POWER_SHORT = 30 }
    end
    if arg == "item:9002" then
      if BROKEN then return nil end
      return { ITEM_MOD_SPELL_HEALING_DONE_SHORT = 32,
        ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 24 }
    end
    if arg == "item:9003" then
      return { ITEM_MOD_SPELL_POWER_SHORT = 30,
        ITEM_MOD_SPELL_HEALING_DONE_SHORT = 8 }
    end
    if arg == "item:9004" then
      return { RESISTANCE0_NAME = 589 }
    end
    return nil
  end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
-- (v0.3.59) The attribution reads the TOOLTIP LINES (the
-- comparator's own read), so the world carries them — the same sums
-- the .57 world modelled through C_Item alone: the hammer's
-- combined sentence is Spell Power 30, the bracers' two-number
-- sentence Healing 32 + Spell Damage 24, the chest's own line is
-- its 589 Armor. BROKEN (§6) now empties the bracers' LINES: the
-- structured read answers with nothing on it — the unreadable
-- shape — where the .57 world broke the API read instead.
local ITEM_LINES = {
  [9001] = { "Stone Hammer", "One-Hand  Mace",
    "43 - 79 Damage  Speed 2.70", "(19.8 damage per second)",
    "Equip: Increases damage and healing done by magical spells"
      .. " and effects by up to 30.",
    "Durability 96 / 100", "Requires Level 38" },
  [9002] = { "Elder's Bracers", "Wrist  Cloth",
    "Equip: Increases healing done by up to 32 and damage done by"
      .. " up to 24 for all magical spells and effects.",
    "Durability 20 / 25", "Requires Level 26" },
  [9003] = { "Healing Mace", "One-Hand  Mace",
    "40 - 74 Damage  Speed 2.60", "(21.9 damage per second)",
    "Equip: Increases damage and healing done by magical spells"
      .. " and effects by up to 30.",
    "Equip: Increases healing done by spells and effects by up to 8.",
    "Durability 90 / 100", "Requires Level 38" },
  [9004] = { "Chestpiece", "Chest  Cloth", "589 Armor",
    "Durability 80 / 80", "Requires Level 30" },
}
C_TooltipInfo = { GetHyperlink = function(link)
  local id = tonumber(tostring(link):match("item:(%d+)") or "")
  if BROKEN and id == 9002 then return { lines = {} } end
  local lines = ITEM_LINES[id]
  if lines == nil then return nil end
  return { lines = lines }
end }

-- The stat read, in three modes: NONE (no camp), TWO (camp as two
-- auras), ONE (camp as the combined aura). EFF/POS are recomputed
-- by applyMode from the base read plus the mode's flats.
local BASE_EFF = { [1] = 110, [2] = 85, [3] = 117, [4] = 123, [5] = 105 }
local CAMP_FLAT = { [1] = 9, [2] = 9, [3] = 9, [4] = 9, [5] = 28 }
local EFF, POS = {}, {}
local MODE, ELIXIR = "NONE", false
local ARMOR_EFF = 864
local function applyMode()
  for i = 1, 5 do
    local f = (MODE ~= "NONE") and CAMP_FLAT[i] or 0
    EFF[i] = BASE_EFF[i] + f
    POS[i] = f
  end
  if ELIXIR then POS[4] = POS[4] + 12; EFF[4] = EFF[4] + 12 end
  ARMOR_EFF = (MODE ~= "NONE") and 1075 or 864
end
applyMode()
function UnitStat(unit, i) return EFF[i] - 10, EFF[i], POS[i], 0 end
function UnitPowerMax() return 3000 end
function GetManaRegen() return 20, 6 end
function GetSpellCritChance() return 5 end
local HEAL_BONUS = 62
function GetSpellBonusHealing() return HEAL_BONUS end
function GetSpellBonusDamage() return 54 end
function UnitSpellHaste() return 0 end
function UnitHPPerStamina() return 10 end
function UnitArmor() return 275, ARMOR_EFF end

C_SpecializationInfo = {
  GetSpecialization = function() return 1 end,
  GetSpecializationInfo = function(idx)
    return 1484, "Paladin", "", 0, "HEALER", "HEALER"
  end,
}

-- The aura list per mode: the paladin's own aura and seal always;
-- camp as two auras, as one combined aura, or not at all; the
-- elixir rides only in section 4.
function UnitBuff(unit, i)
  local auras = { "Devotion Aura", "Seal of Righteousness" }
  if MODE == "TWO" then
    auras[#auras + 1] = "Enchanted Lute"
    auras[#auras + 1] = "Faction Banner"
  elseif MODE == "ONE" then
    auras[#auras + 1] = "Camp Benefits"
  end
  if ELIXIR then auras[#auras + 1] = "Elixir of Intellect" end
  local a = auras[i]
  if a then return a, "", 0, nil, 0, 0, "player" end
  return nil
end

local function loadFile(name)
  local chunk, err = loadfile(TOUCH .. name)
  check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. name .. ": " .. tostring(e))
end

for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua", "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua",
}) do
  loadFile(name)
end

local CA, V = _G.ChestAdvisor, _G.Verdict
check(type(CA) == "table" and type(V) == "table", "the vendored tree loads")
if type(CA) ~= "table" or type(V) ~= "table" then
  io.stderr:write("cannot continue without the vendored tree\n")
  os.exit(1)
end
local okEnable, enableErr = pcall(CA.Enable)
check(okEnable, "ChestAdvisor.Enable: " .. tostring(enableErr))
local spec = CA.buildSpec()
check(type(spec) == "table" and V.weightsKeyFor(spec) == "holy",
  "precondition: the fallback spec prices Holy (the .56 world)")

local function freshRead()
  CA._invalidateJudgements("pool floor camp spec")
  return CA._totals()
end
local function diagHas(needle)
  local d = CA._poolFloorDiag()
  return type(d) == "string" and d:find(needle, 1, true) ~= nil
end
local function entries()
  return CA._poolFloorEntries("PALADIN", "holy", 40)
end
local function reset()
  CA._resetPoolFloors("holy")
end

-- ════════════════════════════════════════════════════════════════════
-- 0. CONTROL: a clean read learns, with no attribution clause.
-- ════════════════════════════════════════════════════════════════════
MODE, ELIXIR = "NONE", false
applyMode()
local t0 = freshRead()
check(type(t0) == "table" and t0.buffed == nil,
  "0: the clean snapshot is unflagged")
local e = entries()
check(type(e) == "table" and e.Healing ~= nil and e.Healing.value == 62
    and e.Intellect ~= nil and e.Intellect.value == 123,
  "0: the clean read learns (Healing 62, Intellect 123)")
check(diagHas("learned for PALADIN:holy @40")
    and not diagHas("camp benefits attributed")
    and not diagHas("held back"),
  "0: the attempt line is the plain learned line (got: "
    .. tostring(CA._poolFloorDiag()) .. ")")

-- ════════════════════════════════════════════════════════════════════
-- 1. JEREMY'S FIXTURE: aura up + Camp Benefits (two auras), no
--    other buffs → the Healing floor learns, camp attributed.
-- ════════════════════════════════════════════════════════════════════
reset()
MODE = "TWO"
applyMode()
local t1 = freshRead()
check(type(t1) == "table" and t1.buffed == true,
  "1: the camp snapshot IS flagged buffed by the old column test "
    .. "(the gate the learner no longer uses wholesale)")
e = entries()
check(type(e) == "table" and e.Healing ~= nil and e.Healing.value == 62,
  "1: the Healing floor learns 62 with camp up (got "
    .. tostring(type(e) == "table" and e.Healing and e.Healing.value or e) .. ")")
check(diagHas("learned for PALADIN:holy @40")
    and diagHas("camp benefits attributed (Enchanted Lute, Faction Banner)")
    and not diagHas("skipped"),
  "1: the attempt line shows camp attributed, not skipped (got: "
    .. tostring(CA._poolFloorDiag()) .. ")")

-- ════════════════════════════════════════════════════════════════════
-- 2. THE PRIMARIES LEARN DE-BUFFED: attribution subtracts, it
--    does not bake the buff into the floor.
-- ════════════════════════════════════════════════════════════════════
check(type(e) == "table" and e.Intellect ~= nil and e.Intellect.value == 123,
  "2: Intellect learns at 123, not the camp-buffed 132 (got "
    .. tostring(type(e) == "table" and e.Intellect and e.Intellect.value or e) .. ")")
check(type(e) == "table" and e.Spirit ~= nil and e.Spirit.value == 105,
  "2: Spirit learns at 105, not the camp-buffed 133")
check(type(e) == "table" and e.Stamina ~= nil and e.Stamina.value == 117
    and e.Strength ~= nil and e.Strength.value == 110
    and e.Agility ~= nil and e.Agility.value == 85,
  "2: Stamina 117, Strength 110, Agility 85 — the flats taken back off")
check(type(e) == "table" and e.Armor ~= nil and e.Armor.value == 864,
  "2: Armor learns at 864, not the camp-buffed 1075 (got "
    .. tostring(type(e) == "table" and e.Armor and e.Armor.value or e) .. ")")
check(type(e) == "table" and e.SpellDamage ~= nil and e.SpellDamage.value == 54,
  "2: SpellDamage learns at 54")

-- ════════════════════════════════════════════════════════════════════
-- 3. THE COMBINED SHAPE: one aura named "Camp Benefits" attributes
--    the same set, and the line names both benefits.
-- ════════════════════════════════════════════════════════════════════
reset()
MODE = "ONE"
applyMode()
freshRead()
e = entries()
check(type(e) == "table" and e.Healing ~= nil and e.Healing.value == 62
    and e.Intellect ~= nil and e.Intellect.value == 123,
  "3: the combined aura attributes the same flats (Healing 62, Intellect 123)")
check(diagHas("camp benefits attributed (Enchanted Lute, Faction Banner)"),
  "3: the attempt line names both benefits (got: "
    .. tostring(CA._poolFloorDiag()) .. ")")

-- ════════════════════════════════════════════════════════════════════
-- 4. AN UNKNOWN FLAT BUFF: its stat is held back by name, and
--    Healing still learns (the per-word gate).
-- ════════════════════════════════════════════════════════════════════
MODE, ELIXIR = "NONE", true
applyMode()
SWAPPED = true
HEAL_BONUS = 70
freshRead()
SWAPPED = false
HEAL_BONUS = 62
ELIXIR = false
applyMode()
e = entries()
check(type(e) == "table" and e.Healing ~= nil and e.Healing.value == 70,
  "4: Healing still learns (rose to 70) beside the unknown buff")
check(type(e) == "table" and e.Intellect ~= nil and e.Intellect.value == 123,
  "4: Intellect does NOT learn the elixir's 135 (floor stays 123)")
check(diagHas("learned for PALADIN:holy @40")
    and diagHas("held back")
    and diagHas("Intellect residue +12 after gear and known auras"),
  "4: the attempt line names the held-back residue (got: "
    .. tostring(CA._poolFloorDiag()) .. ")")

-- ════════════════════════════════════════════════════════════════════
-- 5. A MODIFIED SPELL READ: Healing is held back by its own
--    residue; the clean primaries still learn.
-- ════════════════════════════════════════════════════════════════════
reset()
HEAL_BONUS = 999
freshRead()
HEAL_BONUS = 62
e = entries()
check(type(e) == "table" and e.Healing == nil,
  "5: the inflated Healing read teaches no Healing floor")
check(type(e) == "table" and e.Intellect ~= nil and e.Intellect.value == 123,
  "5: the clean primaries still learn (Intellect 123)")
check(diagHas("learned for PALADIN:holy @40")
    and diagHas("Healing residue +937 after gear and known auras"),
  "5: the attempt line names the Healing residue (got: "
    .. tostring(CA._poolFloorDiag()) .. ")")

-- ════════════════════════════════════════════════════════════════════
-- 6. INCOMPLETE ATTRIBUTION: a worn item's stats cannot be read —
--    nothing learns, and the line says why.
-- (v0.3.59 re-pin, in the open: the mechanism is the item's LINES
-- being unreadable — the read the attribution now rides — and the
-- refusal is the DISTINCT "attribution incomplete" outcome, not
-- "stats modified": the snapshot may be clean; the attribution
-- failed. What the section proves is unchanged.)
-- ════════════════════════════════════════════════════════════════════
reset()
BROKEN = true
freshRead()
BROKEN = false
check(entries() == nil,
  "6: with a worn item unreadable, no floor is learned at all")
check(diagHas("skipped — attribution incomplete")
    and diagHas("the item in the wrists slot: its tooltip could not be read"),
  "6: the attempt line names the incomplete attribution (got: "
    .. tostring(CA._poolFloorDiag()) .. ")")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: camp benefits are attributed like gear "
  .. "— subtracted by aura, per word, on residue — the Healing floor "
  .. "learns with camp up, the primaries learn de-buffed, an unknown "
  .. "buff holds only its own word back by name, and an unreadable "
  .. "worn item stops the lesson entirely"):format(checks))
