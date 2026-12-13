-- touchstone_pool_floor_attribution_spec.lua — THE POOL FLOOR
-- LEARNS FROM REAL ITEMS (v0.3.59-beta; the fix for the defect
-- Jeremy's live .57 session caught, Dec 5, 2026).
--
-- THE LIVE FAILURE, THIRD ACT. .55 never learned (the key). .56
-- fixed the key; the learner attempted and recorded — and still
-- never learned, because .57's gear attribution under-counted.
-- Jeremy's Probe B (Dec 5 17:07, Ret, no camp, Stone Hammer in
-- hand) recorded: "skipped — stats modified (Agility residue +4 …,
-- Stamina residue +77 …, …)" — every word held on a CLEAN read.
-- The implied attributed sums were Str 7, Agi 5, Sta 24, Int 42,
-- Spi 26, spell-power family 13, against columns of 14, 9, 101,
-- 89, 71 and bonus reads of 62/55: about half or less of the gear
-- he was actually wearing. And the gearComplete guard never
-- tripped.
--
-- THE DIAGNOSIS (proven, not suspected — the fixture below
-- reproduces Jeremy's attempt line BYTE-IDENTICALLY against the
-- .58 code before this fix):
--   1. THE READ. The attribution summed C_Item.GetItemStats
--      keyed by the BARE ITEM ID (apiStatsOf's argument is
--      normalised to "item:<id>" — the argument form is part of
--      the read, card t_8575389a). The bare id names the item's
--      BASE TEMPLATE: every stat a random suffix carries ("of
--      the Elder", "of the Owl") and every enchant is invisible
--      to it — the Stone Hammer's base template carries NO stats
--      at all. The read is also partial BY DESIGN (the Defect-2
--      note at apiStatsOf: the owner's worn shield reads Block 9
--      on the tooltip and NOTHING for Block from the API; the
--      read "never replaces the text read").
--   2. THE GUARD. gearComplete tested only that a read EXISTED
--      per filled slot — presence, never coverage. An EMPTY stat
--      table (a stat-less base template) counted as "read", so
--      the guard held while the sums explained half the columns.
--   3. THE HARNESS. The .56/.57 specs mocked GetItemStats
--      returning tidy per-item sums and asserted on them; the
--      seam between the mock and the shipped read was never
--      exercised against realistic item reads.
--
-- THE FIX. The attribution rides THE COMPARATOR'S OWN WORN READ —
-- the extraction the verdict engine has priced worn items from,
-- correctly, all along: the tooltip lines (itemLines) through
-- Verdict.statTable, with the client's API read as the parse's
-- explainer input, and a weapon side read through compareWeapon's
-- own strips first (damage chrome out, then the named-not-priced
-- proc and enchant lines out). The words summed are the words the
-- comparator credits the item with; the two can never diverge.
-- COMPLETENESS is judged by coverage, not presence: a filled slot
-- whose lines cannot be read, or whose parse leaves a stat line
-- unplaced, makes the attribution INCOMPLETE, and the attempt
-- line reports that distinct outcome — "skipped — attribution
-- incomplete: <slot and cause>" — never a false "stats modified".
-- (One channel is deliberately NOT a completeness test: the API
-- read's unverified keys. apiStatsOf captures apiStats' second
-- return — the named-word set — into its `unmapped` field, not
-- the third, the unverified-key array its header documents; that
-- field feeds evaluate()'s AC-C gates, so repairing the capture
-- moves verdict behaviour and is carded separately. An
-- unverified key is invisible to the comparator's read too, so
-- it is not this sum's gap to claim.)
--
-- WHAT THIS PINS (all numbers are Jeremy's live probes):
--   A. PROBE B (Ret, no camp): learns EVERY word at its live
--      value under PALADIN:ret @40 — Str 83, Agi 53, Sta 169,
--      Int 136, Spi 128, Healing 62, SpellDamage 55, Armor 765 —
--      with the item worlds modelled the diagnosed way: tooltip
--      lines carrying the full as-worn sums, GetItemStats
--      returning base-template-only tables (the Stone Hammer's
--      is EMPTY). The attribution sums are asserted directly.
--   B. PROBE A (Holy, camp up): learns with the camp flats
--      attributed — Healing 62, the primaries at their de-camped
--      pools (Sta 122, Int 124, Spi 107, Str 69, Agi 49), Armor
--      at 653 (864 − the Lute's 211).
--   C. THE STRAY-AGILITY SHAPE: an unknown +20 Sta / +12 Int
--      elixir holds ONLY those words (residues named), Agility
--      and the clean words learn, Armor rides the snapshot.
--   D. THE HONESTY GUARDS: an unreadable item and an unplaceable
--      stat line each refuse the whole snapshot as "attribution
--      incomplete" with the slot and cause named; a proc-bearing
--      weapon with an unparseable enchant (Wolfsbane's own
--      shape) attributes cleanly and learns.
--   E. (v0.3.64) THE ROOGUG TRINKET — Jeremy's live blocker,
--      verbatim: a "Use:" line with NO stat payload (flavour
--      digits, no word of the shipped vocabulary named) is
--      activated prose; the snapshot learns whole (D4). A
--      "Use:" line that DOES carry a payload still refuses —
--      the spell-power sentence (D5) and a line naming Attack
--      Power in a shape the grammar cannot parse (D6) — while
--      a bare "damage", which names no word of the vocabulary,
--      is prose and learns (D7). Section E pins the same
--      boundary at Verdict.statTable, the read the coverage
--      check consumes.
--
-- Run from the repo root:  lua5.1 tests/touchstone_pool_floor_attribution_spec.lua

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

InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end
function GetInventoryItemID() return nil end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 40 end end
function UnitName(unit) if unit == "player" then return "Mightie Stank" end end

-- ── The mutable world ─────────────────────────────────────────────
-- MODE "B": Probe B (Ret, no camp). MODE "A": Probe A (Holy,
-- camp up). ELIXIR: Probe B plus an unknown +20 Sta / +12 Int.
-- UNREADABLE: the bracers' structured read answers with no lines.
-- FROST: an extra finger item carries an unplaceable stat line.
-- WOLFSBANE: the main hand is the proc weapon instead of the
-- hammer (and the Intellect and Spirit reads drop by what the
-- swap costs: the Wolfsbane carries neither the hammer's +8
-- Spirit nor 1 of its 11 Intellect).
-- ROOGUG / USESTAT / USEAP / USEDMG (v0.3.64): a trinket in
-- slot 13 whose only content line is a "Use:" line — Jeremy's
-- verbatim stat-less line, the spell-power sentence, an
-- attack-power sentence, and a bare-"damage" sentence.
local MODE, ELIXIR, UNREADABLE, FROST, WOLFSBANE =
  "B", false, false, false, false
local ROOGUG, USESTAT, USEAP, USEDMG = false, false, false, false

local STATS = {
  B = { eff = { 83, 53, 169, 136, 128 }, pos = { 14, 9, 101, 89, 71 },
    base = { 69, 44, 68, 47, 57 } },
  A = { eff = { 78, 58, 131, 133, 135 }, pos = { 9, 14, 63, 86, 78 },
    base = { 69, 44, 68, 47, 57 } },
}
function UnitStat(unit, i)
  local s = STATS[MODE]
  local eff, pos = s.eff[i], s.pos[i]
  if ELIXIR and i == 3 then eff, pos = 189, 121 end
  if ELIXIR and i == 4 then eff, pos = 148, 101 end
  if WOLFSBANE and i == 4 then eff, pos = 135, 88 end
  if WOLFSBANE and i == 5 then eff, pos = 120, 63 end
  return eff - pos, eff, pos, 0
end
function UnitArmor()
  if MODE == "A" then return 275, 864 end
  return 56, 765
end
function GetSpellBonusHealing() return 62 end
function GetSpellBonusDamage(school) return 55 end
function UnitPowerMax() return 3000 end
function GetManaRegen() return 20, 6 end
function GetSpellCritChance() return 5 end
function UnitSpellHaste() return 0 end
function UnitHPPerStamina() return 10 end
function UnitBuff(unit, i)
  local auras = MODE == "A"
    and { "Devotion Aura", "Enchanted Lute", "Faction Banner" }
    or (ELIXIR and { "Devotion Aura", "Greater Arcane Elixir" }
      or { "Devotion Aura" })
  local a = auras[i]
  if a then return a, "", 0, nil, 0, 0, "player" end
  return nil
end
C_SpecializationInfo = {
  GetSpecialization = function() return 1 end,
  GetSpecializationInfo = function(idx)
    if MODE == "A" then
      return 1484, "Paladin", "", 0, "HEALER", "HEALER"
    end
    return 1485, "Paladin", "", 0, "DAMAGER", "DAMAGER"
  end,
}

-- ── The gear: LINES carry the as-worn sums; the API read answers
-- for the BASE TEMPLATE only (the diagnosed live shape). ──────────
local COMBINED = "Equip: Increases damage and healing done by"
  .. " magical spells and effects by up to %d."
local LINES = {
  -- Probe B set (Ret).
  [9101] = { "Stone Hammer of the Elder", "One-Hand  Mace",
    "43 - 79 Damage  Speed 2.70", "(19.8 damage per second)",
    "+11 Intellect", "+8 Spirit", COMBINED:format(30),
    "Durability 96 / 100", "Requires Level 38" },
  [9102] = { "Elder's Bracers of the Channeler", "Wrist  Cloth",
    "19 Armor", "+4 Stamina", "+2 Spirit", COMBINED:format(2),
    "Durability 20 / 25", "Requires Level 26" },
  [9103] = { "Darkmist Wizard Hat", "Head  Cloth", "80 Armor",
    "+14 Stamina", "+28 Intellect", "+13 Spirit",
    "Durability 45 / 45", "Requires Level 35" },
  [9104] = { "Pendant of the Owl", "Amulet",
    "+6 Intellect", "+5 Spirit", "Requires Level 30" },
  [9105] = { "Mantle of the Prophet", "Shoulder  Cloth", "50 Armor",
    "+15 Stamina", "+13 Spirit",
    "Equip: Increases damage done by spells and effects by up to 10.",
    "Durability 50 / 50", "Requires Level 34" },
  [9106] = { "Robes of the Channeler", "Chest  Cloth", "150 Armor",
    "+24 Stamina", "+18 Intellect", "+12 Spirit",
    "Equip: Increases healing done by spells and effects by up to 17.",
    "Durability 80 / 80", "Requires Level 36" },
  [9107] = { "Cord of the Eagle", "Waist  Cloth", "40 Armor",
    "+12 Stamina", "+9 Intellect",
    "Durability 35 / 35", "Requires Level 33" },
  [9108] = { "Leggings of the Prophet", "Legs  Cloth", "200 Armor",
    "+20 Stamina", "+10 Intellect", "+10 Spirit",
    "Durability 65 / 65", "Requires Level 37" },
  [9109] = { "Boots of the Owl", "Feet  Cloth", "110 Armor",
    "+12 Stamina", "+7 Intellect", "+8 Spirit",
    "Durability 55 / 55", "Requires Level 36" },
  [9110] = { "Gloves of the Wolf", "Hands  Leather", "60 Armor",
    "+14 Strength", "+9 Agility",
    "Durability 40 / 40", "Requires Level 35" },
  [9111] = { "Ring of the Archmage", "Finger", COMBINED:format(13),
    "Requires Level 30" },
  -- The near-miss spelling: the full "+15 Frost Resistance" became
  -- placeable with audit S2-03's resistance clause (Dec 12, 2026);
  -- D2's point is a line the parser cannot place at all.
  [9112] = { "Band of the North", "Finger", "+15 Frost Resist",
    "Requires Level 30" },
  [9113] = { "Wolfsbane", "Two-Hand  Sword",
    "69 - 105 Damage  Speed 3.40", "(25.6 damage per second)",
    "+9 Stamina", "+10 Intellect", COMBINED:format(30),
    "Chance on hit: Sear the target with a vortex of blazing wind,"
      .. " dealing 41 to 63 Holystorm damage.",
    "Enchanted: Weapon Damage +5",
    "Durability 96 / 100", "Classes: Paladin", "Requires Level 38" },
  -- (v0.3.64) The slot-13 trinkets: one content line each.
  [9114] = { "Severed Head of Roogug", "Trinket",
    "Use: Raise the severed head of Roogug, Horrifying and "
      .. "Silencing all Swine within 15 yds for 5 sec. "
      .. "(5 |4Min:Min; Cooldown)",
    "Requires Level 38" },
  [9115] = { "Ember Charm", "Trinket",
    "Use: Increases damage and healing done by magical spells "
      .. "and effects by up to 11.",
    "Requires Level 38" },
  [9116] = { "Charm of the Bear", "Trinket",
    "Use: Increases attack power by 20 for 10 sec.",
    "Requires Level 38" },
  [9117] = { "Cinder Charm", "Trinket",
    "Use: Increases damage by 5.",
    "Requires Level 38" },
  -- Probe A set (Holy).
  [9201] = { "Consecrated Hammer", "One-Hand  Mace",
    "43 - 79 Damage  Speed 2.70", "(19.8 damage per second)",
    "+12 Intellect", "+9 Spirit", COMBINED:format(25),
    "Durability 96 / 100", "Requires Level 38" },
  [9202] = { "Bracers of the Light", "Wrist  Cloth", "19 Armor",
    "+6 Stamina", "+4 Intellect", "+3 Spirit",
    "Equip: Increases healing done by up to 37 and damage done by"
      .. " up to 30 for all magical spells and effects.",
    "Durability 20 / 25", "Requires Level 26" },
  [9203] = { "Cowl of the Owl", "Head  Cloth", "85 Armor",
    "+16 Stamina", "+24 Intellect", "+14 Spirit",
    "Durability 45 / 45", "Requires Level 35" },
  [9204] = { "Pendant of the Eagle", "Amulet",
    "+10 Stamina", "+11 Intellect", "Requires Level 30" },
  [9205] = { "Mantle of the Owl", "Shoulder  Cloth", "45 Armor",
    "+13 Stamina", "+15 Intellect", "+11 Spirit",
    "Durability 50 / 50", "Requires Level 34" },
  [9206] = { "Robes of the Prophet", "Chest  Cloth", "140 Armor",
    "+22 Stamina", "+17 Intellect", "+13 Spirit",
    "Durability 80 / 80", "Requires Level 36" },
  [9207] = { "Cord of the Owl", "Waist  Cloth", "35 Armor",
    "+11 Stamina", "+12 Intellect", "+9 Spirit",
    "Durability 35 / 35", "Requires Level 33" },
  [9208] = { "Leggings of the Eagle", "Legs  Cloth", "30 Armor",
    "+20 Stamina", "+10 Intellect", "+8 Spirit",
    "Durability 65 / 65", "Requires Level 37" },
  [9209] = { "Boots of the Owl", "Feet  Cloth", "14 Armor",
    "+9 Stamina", "+8 Intellect", "+6 Spirit",
    "Durability 55 / 55", "Requires Level 36" },
  [9210] = { "Gloves of the Wolf", "Hands  Leather", "10 Armor",
    "+7 Strength", "+5 Agility",
    "Durability 40 / 40", "Requires Level 35" },
}
local SLOTS_B = { [16] = 9101, [9] = 9102, [1] = 9103, [2] = 9104,
  [3] = 9105, [5] = 9106, [6] = 9107, [7] = 9108, [8] = 9109,
  [10] = 9110, [11] = 9111 }
local SLOTS_A = { [16] = 9201, [9] = 9202, [1] = 9203, [2] = 9204,
  [3] = 9205, [5] = 9206, [6] = 9207, [7] = 9208, [8] = 9209,
  [10] = 9210 }
function GetInventoryItemLink(unit, slot)
  if unit ~= "player" then return nil end
  local id
  if MODE == "A" then id = SLOTS_A[slot]
  else
    id = SLOTS_B[slot]
    if WOLFSBANE and slot == 16 then id = 9113 end
    if FROST and slot == 12 then id = 9112 end
    if ROOGUG and slot == 13 then id = 9114 end
    if USESTAT and slot == 13 then id = 9115 end
    if USEAP and slot == 13 then id = 9116 end
    if USEDMG and slot == 13 then id = 9117 end
  end
  if id == nil then return nil end
  return ("item:%d:0:0:0:0:0:0:0:40:0:0:0:0"):format(id)
end
-- The base-template read: EMPTY for the suffix items (their base
-- carries no stats at all — the live Stone Hammer shape), partial
-- for the rest. These are the sums that starved the .57 learner.
local API = {
  [9103] = { ITEM_MOD_ARMOR_SHORT = 80, ITEM_MOD_STAMINA_SHORT = 14,
    ITEM_MOD_INTELLECT_SHORT = 28, ITEM_MOD_SPIRIT_SHORT = 13 },
  [9104] = { ITEM_MOD_INTELLECT_SHORT = 6, ITEM_MOD_SPIRIT_SHORT = 5 },
  [9105] = { ITEM_MOD_ARMOR_SHORT = 50 },
  [9106] = { ITEM_MOD_ARMOR_SHORT = 150, ITEM_MOD_STAMINA_SHORT = 10,
    ITEM_MOD_INTELLECT_SHORT = 8, ITEM_MOD_SPIRIT_SHORT = 8 },
  [9110] = { ITEM_MOD_ARMOR_SHORT = 60, ITEM_MOD_STRENGTH_SHORT = 7,
    ITEM_MOD_AGILITY_SHORT = 5 },
  [9111] = { ITEM_MOD_SPELL_POWER_SHORT = 13 },
  [9203] = { ITEM_MOD_ARMOR_SHORT = 85, ITEM_MOD_STAMINA_SHORT = 16,
    ITEM_MOD_INTELLECT_SHORT = 24, ITEM_MOD_SPIRIT_SHORT = 14 },
  [9206] = { ITEM_MOD_ARMOR_SHORT = 140, ITEM_MOD_STAMINA_SHORT = 10 },
  [9210] = { ITEM_MOD_ARMOR_SHORT = 10, ITEM_MOD_STRENGTH_SHORT = 7,
    ITEM_MOD_AGILITY_SHORT = 5 },
}
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, "INVTYPE_BODY", 0, 14, 4
  end,
  GetItemInfo = function() return nil end,
  GetItemStats = function(arg)
    local id = tonumber(tostring(arg):match("item:(%d+)") or "")
    return API[id] or {}
  end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function(link)
  local id = tonumber(tostring(link):match("item:(%d+)") or "")
  if UNREADABLE and id == 9102 then return { lines = {} } end
  local lines = LINES[id]
  if lines == nil then return nil end
  return { lines = lines }
end }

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
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
  "GearAPI.lua",
}) do loadFile(name) end

local CA, V = _G.ChestAdvisor, _G.Verdict
check(type(CA) == "table" and type(V) == "table", "the vendored tree loads")
if type(CA) ~= "table" or type(V) ~= "table" then
  io.stderr:write("cannot continue without the vendored tree\n")
  os.exit(1)
end

local function freshRead()
  CA._invalidateJudgements("pool floor attribution spec")
  return CA._totals()
end
local function diagHas(needle)
  local d = CA._poolFloorDiag()
  return type(d) == "string" and d:find(needle, 1, true) ~= nil
end
local function resetStore() ChestAdvisorDB.poolFloors = nil end
local function val(key, word)
  local e = CA._poolFloorEntries("PALADIN", key, 40)
  if type(e) ~= "table" or e[word] == nil then return nil end
  return e[word].value
end

-- ════════════════════════════════════════════════════════════════════
-- A. PROBE B: THE CLEAN RET READ LEARNS EVERY WORD AT ITS LIVE
--    VALUE — the state that starved for three releases.
-- ════════════════════════════════════════════════════════════════════
MODE = "B"
resetStore()
local t = freshRead()
check(type(t) == "table" and t.gearComplete == true,
  "A: the attribution is complete on the real gear")
local g = (type(t) == "table" and t.gearStats) or {}
check(g.Strength == 14 and g.Agility == 9 and g.Stamina == 101
    and g.Intellect == 89 and g.Spirit == 71 and g.Armor == 709
    and (g.Healing or 0) + (g.SpellPower or 0)
      + (g.SpellDamage or 0) >= 62,
  "A: the attribution sums are the comparator's (Str 14, Agi 9, "
    .. "Sta 101, Int 89, Spi 71, Armor 709, spell family covers 62; "
    .. "got Str " .. tostring(g.Strength) .. ", Sta "
    .. tostring(g.Stamina) .. ", Int " .. tostring(g.Intellect)
    .. ", Armor " .. tostring(g.Armor) .. ")")
check(diagHas("learned for PALADIN:ret @40"),
  "A: the attempt line records the learn (got: "
    .. tostring(CA._poolFloorDiag()) .. ")")
for word, want in pairs({ Strength = 83, Agility = 53, Stamina = 169,
    Intellect = 136, Spirit = 128, Healing = 62, SpellDamage = 55,
    Armor = 765 }) do
  check(val("ret", word) == want,
    "A: " .. word .. " learns at its live value " .. want
      .. " (got " .. tostring(val("ret", word)) .. ")")
end

-- ════════════════════════════════════════════════════════════════════
-- B. PROBE A: HOLY WITH CAMP UP — the camp flats are attributed,
--    the primaries learn de-camped, Healing learns whole.
-- ════════════════════════════════════════════════════════════════════
MODE = "A"
resetStore()
freshRead()
check(diagHas("learned for PALADIN:holy @40")
    and diagHas("camp benefits attributed (Enchanted Lute, Faction Banner)"),
  "B: the attempt line learns with the camp attributed (got: "
    .. tostring(CA._poolFloorDiag()) .. ")")
for word, want in pairs({ Strength = 69, Agility = 49, Stamina = 122,
    Intellect = 124, Spirit = 107, Healing = 62, SpellDamage = 55,
    Armor = 653 }) do
  check(val("holy", word) == want,
    "B: " .. word .. " learns at " .. want
      .. " (got " .. tostring(val("holy", word)) .. ")")
end

-- ════════════════════════════════════════════════════════════════════
-- C. THE STRAY-AGILITY SHAPE: an unknown elixir holds only its
--    own words; the clean words — Agility among them — learn.
-- ════════════════════════════════════════════════════════════════════
MODE = "B"
ELIXIR = true
resetStore()
freshRead()
ELIXIR = false
check(val("ret", "Agility") == 53 and val("ret", "Strength") == 83
    and val("ret", "Spirit") == 128 and val("ret", "Healing") == 62
    and val("ret", "SpellDamage") == 55,
  "C: the clean words learn under the elixir (Agility 53 among them)")
check(val("ret", "Stamina") == nil and val("ret", "Intellect") == nil
    and val("ret", "Armor") == nil,
  "C: Stamina and Intellect are held, and Armor rides the snapshot")
check(diagHas("Stamina residue +20 after gear and known auras")
    and diagHas("Intellect residue +12 after gear and known auras")
    and diagHas("Armor held back with the snapshot"),
  "C: the attempt line names the held words and their residues "
    .. "(got: " .. tostring(CA._poolFloorDiag()) .. ")")

-- ════════════════════════════════════════════════════════════════════
-- D1. AN UNREADABLE ITEM: nothing learns, and the line says
--     "attribution incomplete" — not "stats modified".
-- ════════════════════════════════════════════════════════════════════
UNREADABLE = true
resetStore()
freshRead()
UNREADABLE = false
check(CA._poolFloorEntries("PALADIN", "ret", 40) == nil,
  "D1: with a worn item unreadable, no floor is learned at all")
check(diagHas("skipped — attribution incomplete")
    and diagHas("the item in the wrists slot: its tooltip could not be read"),
  "D1: the attempt line names the attribution failure and the slot "
    .. "(got: " .. tostring(CA._poolFloorDiag()) .. ")")

-- ════════════════════════════════════════════════════════════════════
-- D2. AN UNPLACEABLE STAT LINE: the same distinct refusal.
-- ════════════════════════════════════════════════════════════════════
FROST = true
resetStore()
freshRead()
FROST = false
check(CA._poolFloorEntries("PALADIN", "ret", 40) == nil,
  "D2: an unplaceable stat line refuses the snapshot whole")
check(diagHas("skipped — attribution incomplete")
    and diagHas("could not be placed (+15 Frost Resist)"),
  "D2: the attempt line names the unplaced line (got: "
    .. tostring(CA._poolFloorDiag()) .. ")")

-- ════════════════════════════════════════════════════════════════════
-- D3. WOLFSBANE'S OWN SHAPE: a proc line and an unparseable
--     enchant on the worn weapon are the comparator's disclosed
--     shapes, NOT an attribution gap — the read learns.
-- ════════════════════════════════════════════════════════════════════
WOLFSBANE = true
resetStore()
freshRead()
WOLFSBANE = false
check(val("ret", "Intellect") == 135 and val("ret", "Stamina") == 169
    and val("ret", "Spirit") == 120 and val("ret", "Healing") == 62
    and val("ret", "Armor") == 765,
  "D3: the proc weapon attributes cleanly and learns")
check(diagHas("learned for PALADIN:ret @40")
    and not diagHas("attribution incomplete"),
  "D3: the attempt line is a learn, not an attribution failure "
    .. "(got: " .. tostring(CA._poolFloorDiag()) .. ")")

-- ════════════════════════════════════════════════════════════════════
-- D4. (v0.3.64) THE ROOGUG TRINKET, VERBATIM: a "Use:" line with
--     NO stat payload is activated prose, not an attribution
--     gap — the snapshot learns whole, at Probe B's own values.
--     This is the exact line that blocked Jeremy's live learn
--     twice on .63, |4 escape included.
-- ════════════════════════════════════════════════════════════════════
ROOGUG = true
resetStore()
freshRead()
ROOGUG = false
check(diagHas("learned for PALADIN:ret @40")
    and not diagHas("attribution incomplete"),
  "D4: the Roogug trinket does not block the learn (got: "
    .. tostring(CA._poolFloorDiag()) .. ")")
check(val("ret", "Intellect") == 136 and val("ret", "Armor") == 765
    and val("ret", "Healing") == 62,
  "D4: the floor values are Probe B's own (Int 136, Armor 765, "
    .. "Healing 62)")

-- ════════════════════════════════════════════════════════════════════
-- D5. A "Use:" LINE THAT CARRIES A STAT PAYLOAD still refuses:
--     the clean-snapshot proof is NOT loosened.
-- ════════════════════════════════════════════════════════════════════
USESTAT = true
resetStore()
freshRead()
USESTAT = false
check(CA._poolFloorEntries("PALADIN", "ret", 40) == nil,
  "D5: a stat-carrying Use: line refuses the snapshot whole")
check(diagHas("skipped — attribution incomplete")
    and diagHas("the item in the trinket slot: a line on it could "
      .. "not be placed (Use: Increases damage and healing"),
  "D5: the attempt line names the payload line (got: "
    .. tostring(CA._poolFloorDiag()) .. ")")

-- ════════════════════════════════════════════════════════════════════
-- D6. THE SAME, NAMED BUT UNPARSED: "attack power" is a word of
--     the shipped vocabulary in a sentence shape the grammar
--     cannot parse — the line still refuses.
-- ════════════════════════════════════════════════════════════════════
USEAP = true
resetStore()
freshRead()
USEAP = false
check(CA._poolFloorEntries("PALADIN", "ret", 40) == nil,
  "D6: a Use: line naming a priced word refuses the snapshot whole")
check(diagHas("could not be placed (Use: Increases attack power by 20"),
  "D6: the attempt line names the line (got: "
    .. tostring(CA._poolFloorDiag()) .. ")")

-- ════════════════════════════════════════════════════════════════════
-- D7. THE BOUNDARY'S OTHER SIDE: a bare "damage" names no word
--     of the vocabulary (SpellDamage's spellings are its
--     "damage done by …" phrases), so the line is prose and
--     the snapshot learns.
-- ════════════════════════════════════════════════════════════════════
USEDMG = true
resetStore()
freshRead()
USEDMG = false
check(diagHas("learned for PALADIN:ret @40")
    and not diagHas("attribution incomplete"),
  "D7: a Use: line naming no vocabulary word does not block "
    .. "the learn (got: " .. tostring(CA._poolFloorDiag()) .. ")")

-- ════════════════════════════════════════════════════════════════════
-- E. THE CLASSIFIER BOUNDARY AT Verdict.statTable — the read
--    the coverage check consumes: a payload-free "Use:" line is
--    set aside and DISCLOSED (the ignored list), never a note;
--    a payload line keeps its note.
-- ════════════════════════════════════════════════════════════════════
local ROOGUG_LINE = "Use: Raise the severed head of Roogug, "
  .. "Horrifying and Silencing all Swine within 15 yds for 5 sec. "
  .. "(5 |4Min:Min; Cooldown)"
local _, noteR, ignR = V.statTable(
  { "Severed Head of Roogug", "Trinket", ROOGUG_LINE }, "worn", nil)
check(noteR == nil and type(ignR) == "table" and ignR[1] == ROOGUG_LINE,
  "E: the verbatim Roogug line is set aside and disclosed, "
    .. "not a suppression (note: " .. tostring(noteR) .. ")")
local _, noteA = V.statTable({ "X", "Trinket",
  "Use: Increases attack power by 20 for 10 sec." }, "worn", nil)
check(noteA == "Use: Increases attack power by 20 for 10 sec.",
  "E: a Use: line naming Attack Power keeps its suppression note")
local _, noteD, ignD = V.statTable({ "X", "Trinket",
  "Use: Increases damage by 5." }, "worn", nil)
check(noteD == nil and type(ignD) == "table"
    and ignD[1] == "Use: Increases damage by 5.",
  "E: a bare 'damage' names no vocabulary word — prose, set aside")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: the pool floor learns from real items "
  .. "— Probe B whole, Probe A with camp attributed, the elixir "
  .. "holding only its own words, an attribution that cannot "
  .. "cover the gear saying so instead of blaming the buffs, and "
  .. "a stat-less Use: line read as the prose it is while a "
  .. "stat-carrying one still refuses")
  :format(checks))
