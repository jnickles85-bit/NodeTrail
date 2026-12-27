-- touchstone_creature_conditional_damage_spec.lua — THE CREATURE-CONDITIONAL
-- DAMAGE SENTENCES (card 2026-12-26, from Bruce's live report on a paladin).
--
-- THE LIVE DEFECT. Hovering Courier's Clasp against the worn Swamp Pendant of
-- the Knight read:
--   "Can't judge — cannot classify: Equip: Increases damage done to Humanoids
--    by magical spells and effects by up to 10. (on the hovered item)"
-- over a line that carries a real number but is conditional on the TARGET's
-- creature type — the pack has no target-type context, so the value cannot be
-- honestly priced. The same refusal hit two sibling families that also print
-- on Forever: "Equip: Increases your damage against Undead by 1%." (Tenets of
-- the Silver Hand) and "Equip: +33 Attack Power against Beasts."
-- (Beastslayer's Trident, which the "Equip: +N Word" proc clause filed as the
-- bare Equip:Attack token and the pair still refused).
-- All three are named-not-priced now (the #412 / #427 doctrine seat): set
-- aside into the ignored channel and disclosed, never weighted, never folded
-- into spell power or any stat.
--
-- WHAT THIS PINS:
--   1. The three sentence families classify, mint no stat, return note nil
--      and land in the ignored disclosure — across the creature types the
--      pool prints, including the two-type "Undead and Demons" list.
--   2. The Courier's Clasp pair by name judges (no UNKNOWN, no "cannot
--      classify") with the conditional line disclosed as ignored.
--   3. A priced line next to it is unaffected (unconditional spell damage,
--      a flat stat, unconditional Attack Power).
--   4. Near misses still fail closed — the Classic "when fighting <type>"
--      wording, the beta "Attack power against <type> increased by N", a
--      percent on the spell sentence, a trailing clause.
--   5. ChestAdvisor._totals on a character wearing an item that carries the
--      line reads gearComplete == true; a genuinely unplaceable line on the
--      same slot still reads false with gearIncompleteWhy naming the slot.
--
-- Run from the repo root:
--   lua5.1 tests/touchstone_creature_conditional_damage_spec.lua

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

local HUMANOIDS = "Equip: Increases damage done to Humanoids by magical spells and effects by up to 10."
local UNDEAD_SPELL = "Equip: Increases damage done to Undead by magical spells and effects by up to 30."
local BEASTS_SPELL = "Equip: Increases damage done to Beasts by magical spells and effects by up to 26."
local ELEM_SPELL = "Equip: Increases damage done to Elementals by magical spells and effects by up to 35."
local TWO_TYPE = "Equip: Increases damage done to Undead and Demons by magical spells and effects by up to 85."
local DMG_PCT = "Equip: Increases your damage against Undead by 1%."
local AP_UNDEAD = "Equip: +51 Attack Power against Undead."
local AP_BEASTS = "Equip: +33 Attack Power against Beasts."
local AP_ELEM = "Equip: +30 Attack Power against Elementals."
local NEAR_PCT = "Equip: Increases damage done to Humanoids by magical spells and effects by up to 10%."
local NEAR_TRAIL = "Equip: Increases damage done to Humanoids by magical spells and effects by up to 10 for 5 sec."
local NEAR_FIGHTING = "Equip: 150 Attack Power when fighting Undead."
local NEAR_BETA = "Equip: Attack power against demons increased by 150."

local CLASP = { "Courier's Clasp", "Neck", "+10 Intellect", "+7 Spirit",
  "Equip: Increases damage and healing done by magical spells and effects by up to 8.",
  HUMANOIDS }

-- ── 1. Verdict classifier (standalone load, no client) ──────────────────
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()

do
  local stats, note, ignored, foreign = V.statTable(CLASP, "candidate", nil)
  check(note == nil,
    "the creature-conditional line leaves no unplaced note (note=" .. tostring(note) .. ")")
  check(type(stats) == "table" and stats.Intellect == 10 and stats.Spirit == 7
    and stats.Healing == 8 and stats.SpellDamage == 8,
    "the Clasp's real stats still read (Int=" .. tostring(stats and stats.Intellect)
    .. ", Spirit=" .. tostring(stats and stats.Spirit)
    .. ", Healing=" .. tostring(stats and stats.Healing) .. ")")
  local found = false
  for _, l in ipairs(ignored or {}) do if l == HUMANOIDS then found = true end end
  check(found, "the line is set aside in the ignored disclosure list")
  check(type(foreign) == "table" and #foreign == 0, "no foreign lines invented")

  -- 2. Each family alone mints no stat.
  local cases = {
    { HUMANOIDS, "spell / Humanoids" },
    { UNDEAD_SPELL, "spell / Undead" },
    { BEASTS_SPELL, "spell / Beasts" },
    { ELEM_SPELL, "spell / Elementals" },
    { TWO_TYPE, "spell / Undead and Demons" },
    { DMG_PCT, "damage % against Undead" },
    { AP_UNDEAD, "Attack Power against Undead" },
    { AP_BEASTS, "Attack Power against Beasts" },
    { AP_ELEM, "Attack Power against Elementals" },
  }
  for _, c in ipairs(cases) do
    local s, n, ig = V.statTable({ "Probe", "Neck", c[1] }, "candidate", nil)
    check(n == nil, c[2] .. ": classifies (note=" .. tostring(n) .. ")")
    check(type(s) == "table" and next(s) == nil, c[2] .. ": mints no stat")
    local named = false
    for _, l in ipairs(ig or {}) do if l == c[1] then named = true end end
    check(named, c[2] .. ": disclosed in the ignored list")
  end

  -- 3. A priced line next to the conditional line is unaffected.
  local s1, n1 = V.statTable({ "Probe", "Neck", "+10 Spirit", HUMANOIDS }, "candidate", nil)
  check(n1 == nil and type(s1) == "table" and s1.Spirit == 10,
    "a flat stat next to the conditional line still reads (Spirit="
    .. tostring(s1 and s1.Spirit) .. ", note=" .. tostring(n1) .. ")")
  local s2, n2 = V.statTable({ "Probe", "Neck",
    "Equip: Increases damage done by Frost spells and effects by up to 10.", HUMANOIDS }, "candidate", nil)
  check(n2 == nil and type(s2) == "table" and s2.FrostPower == 10,
    "an unconditional spell-damage sentence next to it still prices (FrostPower="
    .. tostring(s2 and s2.FrostPower) .. ", note=" .. tostring(n2) .. ")")
  local s3, n3 = V.statTable({ "Probe", "Neck", "Equip: +30 Attack Power.", AP_UNDEAD }, "candidate", nil)
  check(n3 == nil and type(s3) == "table" and s3.AttackPower == 30,
    "unconditional Attack Power still reads next to an AP-against line (AttackPower="
    .. tostring(s3 and s3.AttackPower) .. ", note=" .. tostring(n3) .. ")")

  -- 4. Near misses still fail closed; unobserved wordings are not claimed.
  for _, c in ipairs({
    { NEAR_PCT, "a percent on the spell sentence" },
    { NEAR_TRAIL, "a trailing clause" },
    { NEAR_FIGHTING, "the Classic 'when fighting' wording" },
    { NEAR_BETA, "the beta 'increased by N' wording" },
  }) do
    local s, n = V.statTable({ "Probe", "Neck", c[1] }, "candidate", nil)
    check(n == c[1] and type(s) == "table" and next(s) == nil,
      c[2] .. " still fails closed (note=" .. tostring(n) .. ")")
  end
end

-- ── 2. The Courier's Clasp pair by name (both directions) ───────────────
do
  local WORN = { "Swamp Pendant of the Knight", "Neck", "+5 Intellect", "+5 Spirit",
    "Requires Level 30" }
  local spec = { class = "PALADIN", role = "spell", clientRole = "HEALER",
    weightsKey = "holy", profileSource = "talents", talentTree = "Holy", level = 30 }
  local v, r = V.evaluate({ canUse = true, line = CLASP }, { line = WORN }, spec, nil)
  check(v ~= "UNKNOWN", "the Clasp pair no longer refuses (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
  check(v == "UPGRADE" and type(r) == "string" and r:find("Healing Power", 1, true) ~= nil,
    "the pair is judged on its stats (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
  check(not (type(r) == "string" and r:find("cannot classify", 1, true) ~= nil),
    "the reason carries no 'cannot classify'")
  local ign = V.ignoredLines(CLASP, WORN, nil)
  local named = false
  for _, l in ipairs(ign or {}) do if l == HUMANOIDS then named = true end end
  check(named, "ignoredLines names the creature-conditional line for disclosure")
  local pnote = V.partialNote(ign)
  check(type(pnote) == "string" and pnote:find("partial read:", 1, true) ~= nil,
    "the partial-read disclosure is emitted (got: " .. tostring(pnote) .. ")")

  local v2, r2 = V.evaluate({ canUse = true, line = WORN }, { line = CLASP }, spec, nil)
  check(v2 ~= "UNKNOWN", "the worn-side direction no longer refuses either (got "
    .. tostring(v2) .. ": " .. tostring(r2) .. ")")
  check(not (type(r2) == "string" and r2:find("cannot classify", 1, true) ~= nil),
    "the worn-side reason carries no 'cannot classify'")
end

-- ── 3. ChestAdvisor totals: the worn read stays complete ────────────────
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "auto", context = "dungeon", role = {} }

local messages = {}
local pkg = { PackVersion = function() return "0.5.0" end,
  Print = function(msg) messages[#messages + 1] = tostring(msg) end }
_G.MightiePack = pkg

InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end

local NECK_OK = 9501
local NECK_BAD = 9502
local neckID = NECK_OK
local LINES = {
  [NECK_OK] = CLASP,
  [NECK_BAD] = { "Courier's Clasp", "Neck", "+10 Intellect", "+7 Spirit", NEAR_TRAIL },
}
function GetInventoryItemLink(unit, slot)
  if unit ~= "player" or slot ~= 2 then return nil end
  return ("item:%d:0:0:0:0:0:0:0:30:0:0:0:0"):format(neckID)
end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, "INVTYPE_NECK", 0, 4, 4
  end,
  GetItemInfo = function() return nil end,
  GetItemStats = function(arg)
    local id = tonumber(tostring(arg):match("item:(%d+)") or "")
    if id == NECK_OK or id == NECK_BAD then
      return { ITEM_MOD_INTELLECT_SHORT = 10, ITEM_MOD_SPIRIT_SHORT = 7 }
    end
    return {}
  end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function(link)
  local id = tonumber(tostring(link):match("item:(%d+)") or "")
  local lines = LINES[id]
  if lines == nil then return nil end
  return { lines = lines }
end }

function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 30 end end
function UnitName(unit) if unit == "player" then return "Mightie" end end
function UnitStat(unit, i)
  if i == 4 then return 60, 60, 20, 0 end
  if i == 5 then return 104, 104, 24, 0 end
  return 0, 0, 0, 0
end
function UnitArmor() return 100, 200 end
function GetSpellBonusHealing() return 40 end
function GetSpellBonusDamage() return 30 end
function UnitPowerMax() return 1500 end
function GetManaRegen() return 80, 4.5 end
function GetSpellCritChance() return 5 end
function UnitSpellHaste() return 0 end
function UnitHPPerStamina() return 10 end
function UnitBuff() return nil end
C_SpecializationInfo = {
  GetSpecialization = function() return 1 end,
  GetSpecializationInfo = function()
    return 1, "Paladin", "", 0, "HEALER", "HEALER"
  end,
}

local function loadFile(path)
  local chunk, err = loadfile(path)
  check(chunk ~= nil, "loadfile " .. tostring(path) .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. tostring(path) .. ": " .. tostring(e))
end
for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
  "GearAPI.lua",
}) do loadFile(TOUCH .. name) end

local CA = _G.ChestAdvisor
check(type(CA) == "table", "the vendored ChestAdvisor loaded")

if type(CA) == "table" then
  local t = CA._totals()
  check(type(t) == "table" and t.gearComplete == true,
    "totals: the conditional-line neck reads gearComplete=true (got "
    .. tostring(t and t.gearComplete) .. ", why="
    .. tostring(t and t.gearIncompleteWhy) .. ")")
  check(type(t) == "table" and t.gearIncompleteWhy == nil,
    "totals: no gearIncompleteWhy is recorded (got "
    .. tostring(t and t.gearIncompleteWhy) .. ")")
  check(type(t) == "table" and type(t.gearStats) == "table"
    and t.gearStats.Intellect == 10 and t.gearStats.Spirit == 7,
    "totals: the neck's own stats are attributed (Intellect="
    .. tostring(t and t.gearStats and t.gearStats.Intellect) .. ")")

  neckID = NECK_BAD
  CA._totalsCache = nil
  local bad = CA._totals()
  check(type(bad) == "table" and bad.gearComplete == false,
    "totals guard: an unplaceable line on the same neck still reads gearComplete=false")
  local why = type(bad) == "table" and bad.gearIncompleteWhy or nil
  check(type(why) == "string" and why:find("neck slot", 1, true) ~= nil,
    "totals guard: the reason names the slot (got " .. tostring(why) .. ")")
  neckID = NECK_OK
  CA._totalsCache = nil
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " checks failed\n")
  os.exit(1)
end
print("touchstone_creature_conditional_damage_spec: " .. tostring(checks) .. " checks ok")
