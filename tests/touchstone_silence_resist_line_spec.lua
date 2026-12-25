-- touchstone_silence_resist_line_spec.lua — THE SILENCE-RESIST EQUIP LINE
-- (card 2026-12-24, from Bruce's live diagnosis on priest Mightie L29 Disc).
--
-- THE LIVE DEFECT. A worn neck prints:
--   "Equip: Reduces the hit chance of Silence effects against you by 4%."
-- The parser could not place it, so:
--   * ChestAdvisor's totals walk (gearComplete) read the worn slot as
--     incomplete — "the item in the neck slot: a line on it could not be
--     placed (...)" — and SpiritCal refuses every point whose gearComplete
--     is false, so Spirit was never calibrated for the character;
--   * every PAIR verdict carrying the item (worn gate 8 or hovered gate 5)
--     refused with "cannot classify: Equip: Reduces the hit chance …".
-- The line family is a status-resist sentence with no client stat behind
-- it: CLASSIFIED, NAMED, NOT PRICED (the doctrine seat procs and
-- resistances sit in). After the fix it is set aside (ignored) and
-- disclosed, never folded and never a suppression.
--
-- WHAT THIS PINS:
--   1. The line and its sibling shapes (duration / on you) classify, carry
--      no fabricated stat, return note nil and land in the ignored
--      disclosure; near misses still fail closed (note = the line).
--   2. A pair with the line on the WORN side no longer refuses — it is
--      judged — and the ignored disclosure names the line.
--   3. ChestAdvisor._totals on a character wearing such a neck reports
--      gearComplete == true (and a genuinely unplaceable line on the same
--      neck still reports false with gearIncompleteWhy naming the slot).
--   4. SpiritCal's /mp cal status line appends gearIncompleteWhy when the
--      read is incomplete, and shows "gear ok" for the silence-resist neck.
--
-- Run from the repo root:
--   lua5.1 tests/touchstone_silence_resist_line_spec.lua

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

local SILENCE = "Equip: Reduces the hit chance of Silence effects against you by 4%."
local DURATION_ON = "Equip: Reduces the duration of Stun and Charm effects on you by 10%."
local DURATION_AGAINST = "Equip: Reduces the duration of Silence effects against you by 20%."
local NEAR_MISS = "Equip: Reduces the hit chance of Silence effects against you by 4% for 5 sec."

-- ── 1. Verdict classifier (standalone load, no client) ──────────────────
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()

local NECK = { "Pendant of the Owl", "Neck", "+5 Stamina", "+4 Spirit",
  SILENCE, "Requires Level 29" }
do
  local stats, note, ignored, foreign = V.statTable(NECK, "worn", nil)
  check(note == nil,
    "the silence-resist line leaves no unplaced note (note=" .. tostring(note) .. ")")
  check(type(stats) == "table" and stats.Stamina == 5 and stats.Spirit == 4,
    "the item's real stats still read (Stamina=" .. tostring(stats and stats.Stamina)
    .. ", Spirit=" .. tostring(stats and stats.Spirit) .. ")")
  local found = false
  for _, l in ipairs(ignored or {}) do if l == SILENCE then found = true end end
  check(found, "the line is set aside in the ignored disclosure list")
  check(type(foreign) == "table" and #foreign == 0, "no foreign lines invented")

  local s2, n2 = V.statTable({ "Probe", "Neck", DURATION_ON }, "candidate", nil)
  check(n2 == nil, "the duration/on-you sibling classifies (note=" .. tostring(n2) .. ")")
  check(type(s2) == "table" and next(s2) == nil, "the duration sibling folds no stat")
  local s3, n3 = V.statTable({ "Probe", "Neck", DURATION_AGAINST }, "candidate", nil)
  check(n3 == nil, "the duration/against-you sibling classifies (note=" .. tostring(n3) .. ")")
  check(type(s3) == "table" and next(s3) == nil, "it folds no stat either")
  local s3b, n3b = V.statTable({ "Probe", "Neck",
    "Equip: Reduces the duration of Stun, Fear, and Silence effects inflicted on you by 15%." },
    "candidate", nil)
  check(n3b == nil, "the duration/inflicted-on-you sibling classifies (note=" .. tostring(n3b) .. ")")
  check(type(s3b) == "table" and next(s3b) == nil, "it folds no stat either")

  local s4, n4 = V.statTable({ "Probe", "Neck", NEAR_MISS }, "candidate", nil)
  check(n4 == NEAR_MISS and type(s4) == "table" and next(s4) == nil,
    "a near miss still fails closed (note=" .. tostring(n4) .. ")")
end

-- ── 2. Pair verdict (worn side) ─────────────────────────────────────────
do
  local CAND = { "Pendant of the Owl", "Neck", "+5 Stamina", "+7 Spirit" }
  local spec = { class = "PRIEST", role = "spell", clientRole = "HEALER",
    weightsKey = "disc", profileSource = "talents", talentTree = "Discipline",
    level = 29 }
  local v, r = V.evaluate({ canUse = true, line = CAND }, { line = NECK }, spec, nil)
  check(v ~= "UNKNOWN", "worn-side silence line no longer refuses the pair (got "
    .. tostring(v) .. ": " .. tostring(r) .. ")")
  check(v == "UPGRADE" and type(r) == "string" and r:find("Spirit", 1, true) ~= nil,
    "the pair is judged on its real stats (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
  local ign = V.ignoredLines(CAND, NECK, nil)
  local named = false
  for _, l in ipairs(ign or {}) do if l == SILENCE then named = true end end
  check(named, "ignoredLines names the worn silence-resist line for disclosure")
  local note = V.partialNote(ign)
  check(type(note) == "string" and note:find("partial read:", 1, true) ~= nil
    and note:find("Reduces the hit chance", 1, true) ~= nil,
    "the disclosure names the line (got: " .. tostring(note) .. ")")

  local v2, r2 = V.evaluate({ canUse = true, line = NECK }, { line = CAND }, spec, nil)
  check(v2 ~= "UNKNOWN", "candidate-side silence line no longer refuses either (got "
    .. tostring(v2) .. ": " .. tostring(r2) .. ")")
end

-- ── 3 + 4. ChestAdvisor totals + SpiritCal /mp cal status ───────────────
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

local NECK_BAD = 9302
local NECK_OK = 9301
local neckID = NECK_OK
local LINES = {
  [NECK_OK] = NECK,
  [NECK_BAD] = { "Pendant of the Owl", "Neck", "+5 Stamina", "+4 Spirit",
    NEAR_MISS, "Requires Level 29" },
}
function GetInventoryItemLink(unit, slot)
  if unit ~= "player" or slot ~= 2 then return nil end
  return ("item:%d:0:0:0:0:0:0:0:29:0:0:0:0"):format(neckID)
end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, "INVTYPE_NECK", 0, 4, 4
  end,
  GetItemInfo = function() return nil end,
  GetItemStats = function(arg)
    local id = tonumber(tostring(arg):match("item:(%d+)") or "")
    if id == NECK_OK or id == NECK_BAD then
      return { ITEM_MOD_STAMINA_SHORT = 5, ITEM_MOD_SPIRIT_SHORT = 4 }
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

function UnitClass(unit) if unit == "player" then return "Priest", "PRIEST", 5 end end
function UnitLevel(unit) if unit == "player" then return 29 end end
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
    return 1, "Priest", "", 0, "HEALER", "HEALER"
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
loadFile(root .. "/MightiePack/Modules/Models/SpiritCal.lua")

local CA = _G.ChestAdvisor
local SC = (type(pkg.Models) == "table" and pkg.Models.SpiritCal) or nil
check(type(CA) == "table", "the vendored ChestAdvisor loaded")
check(type(SC) == "table" and type(SC.HandleSlash) == "function",
  "SpiritCal loaded")

if type(CA) == "table" then
  local t = CA._totals()
  check(type(t) == "table" and t.gearComplete == true,
    "totals: the silence-resist neck reads gearComplete=true (got "
    .. tostring(t and t.gearComplete) .. ", why="
    .. tostring(t and t.gearIncompleteWhy) .. ")")
  check(type(t) == "table" and t.gearIncompleteWhy == nil,
    "totals: no gearIncompleteWhy is recorded (got "
    .. tostring(t and t.gearIncompleteWhy) .. ")")
  check(type(t) == "table" and type(t.gearStats) == "table"
    and t.gearStats.Spirit == 4 and t.gearStats.Stamina == 5,
    "totals: the neck's own stats are attributed (Spirit="
    .. tostring(t and t.gearStats and t.gearStats.Spirit) .. ")")

  neckID = NECK_BAD
  CA._totalsCache = nil
  local bad = CA._totals()
  check(type(bad) == "table" and bad.gearComplete == false,
    "totals guard: an unplaceable line on the same neck still reads "
    .. "gearComplete=false")
  local why = type(bad) == "table" and bad.gearIncompleteWhy or nil
  check(type(why) == "string" and why:find("neck slot", 1, true) ~= nil,
    "totals guard: the reason names the slot (got " .. tostring(why) .. ")")
end

if type(SC) == "table" and type(SC.HandleSlash) == "function" then
  local function statusLines()
    messages = {}
    SC.HandleSlash("status")
    return messages
  end
  neckID = NECK_OK
  if type(CA) == "table" then CA._totalsCache = nil end
  local okMsgs = statusLines()
  local okLive = okMsgs[2] or ""
  check(okLive:find("gear ok", 1, true) ~= nil,
    "/mp cal status: silence-resist neck shows gear ok (got: " .. okLive .. ")")
  check(okLive:find("gear incomplete", 1, true) == nil,
    "/mp cal status: it does not say incomplete")

  neckID = NECK_BAD
  if type(CA) == "table" then CA._totalsCache = nil end
  local badMsgs = statusLines()
  local badLive = badMsgs[2] or ""
  check(badLive:find("gear incomplete", 1, true) ~= nil,
    "/mp cal status: the bad neck shows gear incomplete (got: " .. badLive .. ")")
  check(badLive:find("the item in the neck slot", 1, true) ~= nil,
    "/mp cal status: the incomplete status line carries the reason (got: "
    .. badLive .. ")")
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " checks failed\n")
  os.exit(1)
end
print("touchstone_silence_resist_line_spec: " .. tostring(checks) .. " checks ok")
