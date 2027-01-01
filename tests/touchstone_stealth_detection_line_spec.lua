-- touchstone_stealth_detection_line_spec.lua — THE STEALTH-DETECTION EQUIP LINE
-- (card 2026-12-26, from Bruce's live report on the owner's L26 druid).
--
-- THE LIVE DEFECT. The hovered Girdle of the Blindwatcher prints:
--   "Equip: Increases your effective stealth detection level by 1."
-- The parser could not place it, so the pair read UNKNOWN:
--   "Can't judge — cannot classify: Equip: Increases your effective stealth
--    detection level by 1. (on the hovered item)"
-- over one flavor line, refusing a real healer trade (+7 spell damage/healing
-- vs +5 Int and +5 Spi on the worn Scaled Leather Belt of the Owl).
-- The line is a named-not-priced effect (no client stat API carries a
-- stealth-detection level, no profile prices one): CLASSIFIED, NAMED, NOT
-- PRICED — the same family PR #412 taught the classifier for the status-resist
-- sentences. After the fix it is set aside (ignored) and disclosed, never
-- folded into a stat and never a suppression.
--
-- WHAT THIS PINS:
--   1. The line and its sibling integer levels (1, 2, 3) classify, carry no
--      fabricated stat, return note nil and land in the ignored disclosure;
--      near misses still fail closed (note = the line); the "Use:" variant and
--      the Classic wording keep today's read.
--   2. The Blindwatcher pair by name judges (no UNKNOWN, no "cannot classify")
--      with the line disclosed as ignored, in both directions.
--   3. A priced line sitting next to the stealth line is unaffected.
--   4. ChestAdvisor._totals on a character wearing an item that carries the
--      line reads gearComplete == true, and a genuinely unplaceable line on
--      the same slot still reads false with gearIncompleteWhy naming the slot.
--
-- Run from the repo root:
--   lua5.1 tests/touchstone_stealth_detection_line_spec.lua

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

local STEALTH = "Equip: Increases your effective stealth detection level by 1."
local STEALTH_2 = "Equip: Increases your effective stealth detection level by 2."
local STEALTH_3 = "Equip: Increases your effective stealth detection level by 3."
local NEAR_PERCENT = "Equip: Increases your effective stealth detection level by 1%."
local NEAR_DURATION = "Equip: Increases your effective stealth detection level by 1 for 10 sec."
local NEAR_NO_LEVEL = "Equip: Increases your stealth detection by 1."
local CLASSIC_WORDING = "Equip: Slightly increases your stealth detection."
local USE_LINE = "Use: Increases your effective stealth detection level by 4 for 10 sec."

local GIRDLE = { "Girdle of the Blindwatcher", "Waist", "Leather", "54 Armor",
  "+5 Stamina", "Equip: +7 Spell Power", STEALTH, "Requires Level 21" }

-- ── 1. Verdict classifier (standalone load, no client) ──────────────────
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()

do
  local stats, note, ignored, foreign = V.statTable(GIRDLE, "candidate", nil)
  check(note == nil,
    "the stealth-detection line leaves no unplaced note (note=" .. tostring(note) .. ")")
  check(type(stats) == "table" and stats.Stamina == 5 and stats.SpellPower == 7,
    "the item's real stats still read (Stamina=" .. tostring(stats and stats.Stamina)
    .. ", SpellPower=" .. tostring(stats and stats.SpellPower) .. ")")
  local found = false
  for _, l in ipairs(ignored or {}) do if l == STEALTH then found = true end end
  check(found, "the line is set aside in the ignored disclosure list")
  check(type(foreign) == "table" and #foreign == 0, "no foreign lines invented")

  -- The stealth line alone contributes no stat.
  local s1, n1, ig1 = V.statTable({ "Probe", "Waist", STEALTH }, "candidate", nil)
  check(n1 == nil, "the stealth line alone classifies (note=" .. tostring(n1) .. ")")
  check(type(s1) == "table" and next(s1) == nil, "the stealth line alone folds no stat")
  local named1 = false
  for _, l in ipairs(ig1 or {}) do if l == STEALTH then named1 = true end end
  check(named1, "the stealth line alone is disclosed in the ignored list")

  -- Sibling integer levels seen in Forever's item pool (2, 3).
  local s2, n2 = V.statTable({ "Probe", "Waist", STEALTH_2 }, "candidate", nil)
  check(n2 == nil, "the level-2 sibling classifies (note=" .. tostring(n2) .. ")")
  check(type(s2) == "table" and next(s2) == nil, "the level-2 sibling folds no stat")
  local s3, n3 = V.statTable({ "Probe", "Waist", STEALTH_3 }, "candidate", nil)
  check(n3 == nil, "the level-3 sibling classifies (note=" .. tostring(n3) .. ")")
  check(type(s3) == "table" and next(s3) == nil, "the level-3 sibling folds no stat")

  -- A priced line sitting next to it is unaffected.
  local s4, n4 = V.statTable({ "Probe", "Waist", "+10 Spirit", STEALTH }, "candidate", nil)
  check(n4 == nil and type(s4) == "table" and s4.Spirit == 10,
    "a priced line next to the stealth line still reads (Spirit="
    .. tostring(s4 and s4.Spirit) .. ", note=" .. tostring(n4) .. ")")

  -- Near misses still fail closed (note = the line), unchanged.
  local s5, n5 = V.statTable({ "Probe", "Waist", NEAR_PERCENT }, "candidate", nil)
  check(n5 == NEAR_PERCENT and type(s5) == "table" and next(s5) == nil,
    "a percent near miss still fails closed (note=" .. tostring(n5) .. ")")
  local s6, n6 = V.statTable({ "Probe", "Waist", NEAR_DURATION }, "candidate", nil)
  check(n6 == NEAR_DURATION and type(s6) == "table" and next(s6) == nil,
    "a trailing-clause near miss still fails closed (note=" .. tostring(n6) .. ")")
  local s7, n7 = V.statTable({ "Probe", "Waist", NEAR_NO_LEVEL }, "candidate", nil)
  check(n7 == NEAR_NO_LEVEL and type(s7) == "table" and next(s7) == nil,
    "a shorter wording near miss still fails closed (note=" .. tostring(n7) .. ")")

  -- The Classic wording and the "Use:" line keep today's read (no stat, no
  -- note) — the clause does not claim them.
  local s8, n8 = V.statTable({ "Probe", "Waist", CLASSIC_WORDING }, "candidate", nil)
  check(n8 == nil and type(s8) == "table" and next(s8) == nil,
    "the Classic phraseless wording keeps its existing read (note=" .. tostring(n8) .. ")")
  local s9, n9 = V.statTable({ "Probe", "Trinket", USE_LINE }, "candidate", nil)
  check(n9 == nil and type(s9) == "table" and next(s9) == nil,
    "the Use: variant keeps its existing read (note=" .. tostring(n9) .. ")")
end

-- ── 2. The Blindwatcher pair by name (both directions) ──────────────────
do
  local WORN = { "Scaled Leather Belt of the Owl", "Waist", "Leather", "63 Armor",
    "+5 Intellect", "+5 Spirit", "Requires Level 21" }
  local spec = { class = "DRUID", role = "spell", clientRole = "HEALER",
    weightsKey = "resto", profileSource = "talents", talentTree = "Restoration",
    level = 26 }
  local v, r = V.evaluate({ canUse = true, line = GIRDLE }, { line = WORN }, spec, nil)
  check(v ~= "UNKNOWN", "the Blindwatcher pair no longer refuses (got "
    .. tostring(v) .. ": " .. tostring(r) .. ")")
  -- Batch 4 PR 6 (B4-68 / C2-4 / D-05): Resto Druid uses Maxroll 2026-12-30
  -- (Spirit > Healing Power > MP5 > Intellect > Stamina), so losing Spirit
  -- on Blindwatcher reads NOT_UPGRADE decided by Spirit.
  check(v == "NOT_UPGRADE" and type(r) == "string" and r:find("Spirit", 1, true) ~= nil,
    "the pair is judged on its real stats (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
  check(not (type(r) == "string" and r:find("cannot classify", 1, true) ~= nil),
    "the reason carries no 'cannot classify'")
  local ign = V.ignoredLines(GIRDLE, WORN, nil)
  local named = false
  for _, l in ipairs(ign or {}) do if l == STEALTH then named = true end end
  check(named, "ignoredLines names the stealth-detection line for disclosure")
  local pnote = V.partialNote(ign)
  check(type(pnote) == "string" and pnote:find("partial read:", 1, true) ~= nil,
    "the partial-read disclosure is emitted (got: " .. tostring(pnote) .. ")")
  local gnote = V.partialNote({ STEALTH })
  check(type(gnote) == "string"
    and gnote:find("Increases your effective stealth", 1, true) ~= nil,
    "a lone stealth line is named by the disclosure (got: " .. tostring(gnote) .. ")")

  local v2, r2 = V.evaluate({ canUse = true, line = WORN }, { line = GIRDLE }, spec, nil)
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

local BELT_OK = 9401
local BELT_BAD = 9402
local beltID = BELT_OK
local BELT_LINES = {
  [BELT_OK] = GIRDLE,
  [BELT_BAD] = { "Girdle of the Blindwatcher", "Waist", "Leather", "54 Armor",
    "+5 Stamina", NEAR_DURATION, "Requires Level 21" },
}
function GetInventoryItemLink(unit, slot)
  if unit ~= "player" or slot ~= 6 then return nil end
  return ("item:%d:0:0:0:0:0:0:0:26:0:0:0:0"):format(beltID)
end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, "INVTYPE_WAIST", 0, 4, 4
  end,
  GetItemInfo = function() return nil end,
  GetItemStats = function(arg)
    local id = tonumber(tostring(arg):match("item:(%d+)") or "")
    if id == BELT_OK or id == BELT_BAD then
      return { ITEM_MOD_STAMINA_SHORT = 5 }
    end
    return {}
  end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function(link)
  local id = tonumber(tostring(link):match("item:(%d+)") or "")
  local lines = BELT_LINES[id]
  if lines == nil then return nil end
  return { lines = lines }
end }

function UnitClass(unit) if unit == "player" then return "Druid", "DRUID", 11 end end
function UnitLevel(unit) if unit == "player" then return 26 end end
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
    return 1, "Druid", "", 0, "HEALER", "HEALER"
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
    "totals: the stealth-detection belt reads gearComplete=true (got "
    .. tostring(t and t.gearComplete) .. ", why="
    .. tostring(t and t.gearIncompleteWhy) .. ")")
  check(type(t) == "table" and t.gearIncompleteWhy == nil,
    "totals: no gearIncompleteWhy is recorded (got "
    .. tostring(t and t.gearIncompleteWhy) .. ")")
  check(type(t) == "table" and type(t.gearStats) == "table"
    and t.gearStats.Stamina == 5,
    "totals: the belt's own stats are attributed (Stamina="
    .. tostring(t and t.gearStats and t.gearStats.Stamina) .. ")")

  beltID = BELT_BAD
  CA._totalsCache = nil
  local bad = CA._totals()
  check(type(bad) == "table" and bad.gearComplete == false,
    "totals guard: an unplaceable line on the same belt still reads gearComplete=false")
  local why = type(bad) == "table" and bad.gearIncompleteWhy or nil
  check(type(why) == "string" and why:find("waist slot", 1, true) ~= nil,
    "totals guard: the reason names the slot (got " .. tostring(why) .. ")")
  beltID = BELT_OK
  CA._totalsCache = nil
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " checks failed\n")
  os.exit(1)
end
print("touchstone_stealth_detection_line_spec: " .. tostring(checks) .. " checks ok")
