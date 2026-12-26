-- touchstone_worn_completeness_named_families_spec.lua — worn-side
-- completeness for named-not-priced families (Dec 25 2026).
--
-- THE LIVE DEFECT. `/mp cal status` on the owner's priest reads "gear
-- incomplete" whenever he wears a set piece or the Cursed Murloc Eye:
--   * Rotmender's Sash worn -> statTable's note is the set header
--     "Rotmender's Raiment (1/5)" (digits, no clause), with "(k) Set:"
--     tier lines behind it — so the _totals completeness gate fails
--     every slot the set touches;
--   * Cursed Murloc Eye worn -> note is the whole "Equip: Spells and
--     attacks deal 2 Shadow damage. Deals 4 times as much damage to
--     Murlocs." sentence — a proc/effect line, not a priced stat.
-- Strip both and the priest calibrates for real.
--
-- THE FIX (completeness ONLY, worn side ONLY). A worn read whose only
-- unplaced note belongs to a KNOWN named-not-priced family is complete:
--   (1) set-block chrome — a well-formed set block (exactly one
--       "<name> (n/m)" header, 0 <= n <= m, piece names and "(k) Set:"
--       tiers behind it); and
--   (2) proc/effect "Equip:" sentences — an "Equip:" line that carries
--       no priced-stat assignment ("by N", "up to N", "+N <word>",
--       "Restores N ...", ...). The parser already prices the "Equip:"
--       sentences it understands; what reaches the gate unplaced is
--       effect prose, never a missed stat.
-- A genuinely unknown worn line STILL fails closed, naming slot and
-- line. This card's completeness helper does not itself move pair
-- verdicts — but Phase 2A (Dec 25) now does, deliberately, for
-- zero-delta pairs only: a worn (1/M) piece against a non-set
-- candidate judges on its own stats. A worn piece whose swap crosses
-- a bonus tier (2/M and up against a non-set candidate) still
-- refuses a pair, exactly as before.
--
-- HINGING QUESTION (answered in code, see ChestAdvisor.lua note at
-- the gate): apiStatsOf reads C_Item.GetItemStats on the BARE item id
-- — the base template, no set bonus. gearStats is summed from
-- statTable's stats only, so tier stats are never attributed (today
-- nor after this card). The consumers stay fail-closed without them:
-- learnPoolFloorsImpl subtracts gearStats from UnitStat columns and
-- a missing active bonus leaves a POSITIVE residue, which holds the
-- floor back; SpiritCal / TruthLayer read gearStats.MP5 / Crit only
-- behind gearComplete. Completeness-only therefore loses nothing a
-- consumer currently receives.
--
-- Run from the repo root:
--   lua5.1 tests/touchstone_worn_completeness_named_families_spec.lua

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

local SASH = {
  "Rotmender's Sash", "Waist", "27 Armor", "+5 Intellect", "+3 Spirit",
  "Rotmender's Raiment (1/5)",
  "Rotmender's Cowl", "Rotmender's Mantle", "Rotmender's Robes",
  "Rotmender's Sash", "Rotmender's Sandals",
  "(2) Set: +10 Intellect",
  "(3) Set: Restores 30 mana over 10 sec.",
  "(4) Set: Increases healing done by up to 20.",
  "(5) Set: +5 Spirit",
  "Requires Level 28",
}
local SASH_HEADER = "Rotmender's Raiment (1/5)"
local SASH_TIER = "(2) Set: +10 Intellect"

local MURLOC_LINE =
  "Equip: Spells and attacks deal 2 Shadow damage. Deals 4 times as much damage to Murlocs."
local MURLOC = {
  "Cursed Murloc Eye", "Trinket", "+3 Spirit", MURLOC_LINE,
  "Requires Level 20",
}

local function copy(t) local o = {} for i = 1, #t do o[i] = t[i] end return o end
local function withHeader(base, header)
  local c = copy(base)
  for i, l in ipairs(c) do
    if type(l) == "string" and l:find("(1/5)", 1, true) ~= nil then c[i] = header; break end
  end
  return c
end

-- ── 1. Verdict helper (standalone load, no client) ─────────────────────
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
check(type(V.wornNoteIsNamedNotPriced) == "function",
  "Verdict.wornNoteIsNamedNotPriced exists")

local function ok(lines, note)
  if type(V.wornNoteIsNamedNotPriced) ~= "function" then return false end
  return V.wornNoteIsNamedNotPriced(lines, note)
end
do
  check(ok(SASH, SASH_HEADER) == true,
    "positive: the well-formed set header note is named-not-priced")
  check(ok(SASH, SASH_TIER) == true,
    "positive: a tier line behind a well-formed header is named-not-priced")
  check(ok({ "Probe", "Trinket", "Equip: +5 Spirit" }, "Equip:Spirit") == true,
    "positive: the single-word proc token is named-not-priced")
  check(ok(MURLOC, MURLOC_LINE) == true,
    "positive: the Cursed Murloc Eye sentence is named-not-priced")
  check(ok({ "Probe", "Trinket", "Equip: 2% chance on hit to gain 1 extra attack." },
    "Equip: 2% chance on hit to gain 1 extra attack.") == true,
    "positive: a chance-on-hit proc sentence is named-not-priced")
  check(ok({ "Probe", "Trinket", "Equip: Chance on hit to strike for 50 fire damage." },
    "Equip: Chance on hit to strike for 50 fire damage.") == true,
    "positive: a chance-on-hit damage sentence is named-not-priced")
end

do
  check(ok(withHeader(SASH, "Rotmender's Raiment (6/5)"), "Rotmender's Raiment (6/5)") == false,
    "negative: a malformed header (n > m) still fails closed")
  check(ok(withHeader(SASH, "Rotmender's Raiment (x/5)"), "Rotmender's Raiment (x/5)") == false,
    "negative: a malformed header (non-numeric count) still fails closed")
  check(ok(withHeader(SASH, "Rotmender's Raiment (1)"), "Rotmender's Raiment (1)") == false,
    "negative: a malformed header (no /m) still fails closed")
  check(ok({ "Probe", "Waist", "(2) Set: +10 Intellect" }, "(2) Set: +10 Intellect") == false,
    "negative: a 'Set:' line with no header at all still fails closed (AC-E8)")
  check(ok(withHeader(SASH, "Rotmender's Raiment (x/5)"), SASH_TIER) == false,
    "negative: a tier line behind a malformed header still fails closed")
  local two = copy(SASH)
  two[#two + 1] = "Other Raiment (1/3)"; two[#two + 1] = "(2) Set: +5 Spirit"
  check(ok(two, SASH_HEADER) == false,
    "negative: two set headers is ambiguous and still fails closed")
  check(ok(SASH, "+99 Frobnicate") == false,
    "negative: a digit-bearing unknown line is not named-not-priced")
  check(ok({ "Probe", "Waist", "+99 Frobnicate" }, "+99 Frobnicate") == false,
    "negative: a digit-bearing unknown line fails closed on its own")
  check(ok({ "Probe", "Trinket", "Equip: Increases Strength by 99." },
    "Equip: Increases Strength by 99.") == false,
    "negative: a near-miss Equip: sentence pricing a stat still fails closed")
  check(ok({ "Probe", "Trinket", "Equip: Restores 99 Mana per 5 sec." },
    "Equip: Restores 99 Mana per 5 sec.") == false,
    "negative: a near-miss Equip: sentence pricing MP5 still fails closed")
  check(ok(SASH, MURLOC_LINE) == false,
    "negative: a note that is not one of the item's lines fails closed")
  check(ok(nil, MURLOC_LINE) == false and ok(MURLOC, nil) == false,
    "negative: nil inputs fail closed")
end

-- ── 2. statTable itself is untouched: the notes still surface ───────────
do
  local _, note = V.statTable(SASH, "worn", nil)
  check(note == SASH_HEADER,
    "confinement: statTable still reports the set header note (got "
    .. tostring(note) .. ")")
  local _, mnote = V.statTable(MURLOC, "worn", nil)
  check(mnote == MURLOC_LINE,
    "confinement: statTable still reports the Murloc sentence note (got "
    .. tostring(mnote) .. ")")
  local stats = V.statTable(SASH, "worn", nil)
  check(type(stats) == "table" and stats.Intellect == 5 and stats.Spirit == 3,
    "completeness-only: tier stats are NOT attributed (Intellect="
    .. tostring(stats and stats.Intellect) .. ", Spirit="
    .. tostring(stats and stats.Spirit) .. ")")
end

-- ── 3. Pair verdicts: zero-delta only (Phase 2A) ─────────────────────────
do
  local SP = { class = "PRIEST", weightsKey = "holy", context = "dungeon", level = 28 }
  local plainWaist = { "Plain Belt", "Waist", "20 Armor", "+4 Intellect", "+2 Spirit" }
  local v, r = V.evaluate(plainWaist, SASH, SP, nil, "Waist")
  check(v ~= "UNKNOWN" and type(r) == "string"
    and r:find("cannot classify", 1, true) == nil,
    "Phase 2A: a worn (1/5) piece against a non-set candidate now judges "
      .. "(zero-delta: 1 -> 0 crosses no bonus tier) (got "
      .. tostring(v) .. " | " .. tostring(r) .. ")")
  -- TEETH: the same pair with the worn set block removed lands on the
  -- same verdict — the block is inert chrome, nothing priced.
  local bareSash = { "Rotmender's Sash", "Waist", "27 Armor", "+5 Intellect", "+3 Spirit" }
  local vb, rb = V.evaluate(plainWaist, bareSash, SP, nil, "Waist")
  check(vb == v and rb == r,
    "Phase 2A TEETH: the block-less worn twin lands on the same verdict "
      .. "(got " .. tostring(vb) .. " | " .. tostring(rb) .. ")")
  -- SUPERSEDED (Phase 2B, Dec 25 2026): a worn (2/5) piece moves 2 -> 1,
  -- crossing tier (2) = "+10 Intellect". That tier PRICES, so the pair is
  -- judged with the lost tier added into the equipped side — it no longer
  -- refuses naming the header. The disclosure says which tier it priced.
  local v2, r2, d2 = V.evaluate(plainWaist, withHeader(SASH, "Rotmender's Raiment (2/5)"), SP, nil, "Waist")
  check(v2 == "NOT_UPGRADE" and type(r2) == "string"
    and r2:find("cannot classify", 1, true) == nil
    and type(d2) == "table" and type(d2.setBonus) == "table"
    and d2.setBonus.tier == 2 and d2.setBonus.direction == "lost"
    and d2.setBonus.statText == "-10 Int" and d2.setBonus.tipped == false
    and type(d2.setBonus.baseVerdict) == "string",
    "Phase 2B: a worn (2/5) piece prices the lost tier (2) and discloses it (got "
    .. tostring(v2) .. " | " .. tostring(r2) .. ")")
  local plainTrinket = { "Plain Charm", "Trinket", "+4 Spirit" }
  local v3, r3 = V.evaluate(plainTrinket, MURLOC, SP, nil, "Trinket")
  check(v3 == "UNKNOWN" and type(r3) == "string"
    and r3:find("cannot classify", 1, true) ~= nil
    and r3:find("Murlocs", 1, true) ~= nil,
    "confinement: a worn Murloc trinket still refuses a PAIR verdict (got "
    .. tostring(v3) .. " | " .. tostring(r3) .. ")")
end

-- ── 4 + 5. ChestAdvisor._totals + SpiritCal /mp cal status ──────────────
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

local SASH_ID, MURLOC_ID = 9601, 9602
local LINES = {
  [SASH_ID] = SASH,
  [MURLOC_ID] = MURLOC,
}
local slotState = { [6] = SASH_ID, [13] = MURLOC_ID }
function GetInventoryItemLink(unit, slot)
  if unit ~= "player" then return nil end
  local id = slotState[slot]
  if id == nil then return nil end
  return ("item:%d:0:0:0:0:0:0:0:28:0:0:0:0"):format(id)
end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, "INVTYPE_WAIST", 0, 4, 4
  end,
  GetItemInfo = function() return nil end,
  GetItemStats = function() return {} end,  -- bare-id template: no set bonus
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function(link)
  local id = tonumber(tostring(link):match("item:(%d+)") or "")
  local lines = LINES[id]
  if lines == nil then return nil end
  return { lines = lines }
end }

function UnitClass(unit) if unit == "player" then return "Priest", "PRIEST", 5 end end
function UnitLevel(unit) if unit == "player" then return 28 end end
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
  local function freshTotals()
    CA._totalsCache = nil
    return CA._totals()
  end
  -- Both named-not-priced families worn at once: the owner's priest case.
  local t = freshTotals()
  check(type(t) == "table" and t.gearComplete == true,
    "totals: Sash AND Murloc worn reads gearComplete=true (got "
    .. tostring(t and t.gearComplete) .. ", why="
    .. tostring(t and t.gearIncompleteWhy) .. ")")
  check(type(t) == "table" and t.gearIncompleteWhy == nil,
    "totals: no gearIncompleteWhy is recorded for the named-not-priced read")
  check(type(t) == "table" and type(t.gearStats) == "table"
    and t.gearStats.Intellect == 5 and t.gearStats.Spirit == 6
    and t.gearStats.Armor == 27,
    "totals: base stats attributed, tier stats not (Intellect="
    .. tostring(t and t.gearStats and t.gearStats.Intellect) .. ", Spirit="
    .. tostring(t and t.gearStats and t.gearStats.Spirit) .. ")")

  -- Malformed set header still fails closed, naming slot and line.
  LINES[SASH_ID] = withHeader(SASH, "Rotmender's Raiment (6/5)")
  local bad = freshTotals()
  check(type(bad) == "table" and bad.gearComplete == false,
    "totals guard: a malformed set header still reads gearComplete=false")
  local why = type(bad) == "table" and bad.gearIncompleteWhy or nil
  check(type(why) == "string" and why:find("waist slot", 1, true) ~= nil
    and why:find("(6/5)", 1, true) ~= nil,
    "totals guard: the reason names the waist slot and the malformed line (got "
    .. tostring(why) .. ")")
  LINES[SASH_ID] = SASH

  -- Near-miss Equip: sentence still fails closed, naming slot and line.
  LINES[MURLOC_ID] = { "Cursed Murloc Eye", "Trinket", "+3 Spirit",
    "Equip: Increases Strength by 99.", "Requires Level 20" }
  local bad2 = freshTotals()
  check(type(bad2) == "table" and bad2.gearComplete == false,
    "totals guard: a near-miss Equip: sentence still reads gearComplete=false")
  local why2 = type(bad2) == "table" and bad2.gearIncompleteWhy or nil
  check(type(why2) == "string" and why2:find("trinket slot", 1, true) ~= nil
    and why2:find("Increases Strength by 99", 1, true) ~= nil,
    "totals guard: the reason names the trinket slot and the near-miss line (got "
    .. tostring(why2) .. ")")
  LINES[MURLOC_ID] = MURLOC

  -- A digit-bearing unknown line ahead of the set block still fails.
  local digitBad = copy(SASH)
  table.insert(digitBad, 6, "+99 Frobnicate")
  LINES[SASH_ID] = digitBad
  local bad3 = freshTotals()
  check(type(bad3) == "table" and bad3.gearComplete == false,
    "totals guard: a digit-bearing unknown line still reads gearComplete=false")
  local why3 = type(bad3) == "table" and bad3.gearIncompleteWhy or nil
  check(type(why3) == "string" and why3:find("waist slot", 1, true) ~= nil
    and why3:find("Frobnicate", 1, true) ~= nil,
    "totals guard: the reason names the waist slot and the unknown word (got "
    .. tostring(why3) .. ")")
  LINES[SASH_ID] = SASH
end

if type(SC) == "table" and type(SC.HandleSlash) == "function" then
  local function statusLines()
    messages = {}
    SC.HandleSlash("status")
    return messages
  end
  if type(CA) == "table" then CA._totalsCache = nil end
  local okMsgs = statusLines()
  local okLive = okMsgs[2] or ""
  check(okLive:find("gear ok", 1, true) ~= nil,
    "/mp cal status: Sash + Murloc worn shows gear ok (got: " .. okLive .. ")")
  check(okLive:find("gear incomplete", 1, true) == nil,
    "/mp cal status: it does not say incomplete")

  LINES[SASH_ID] = withHeader(SASH, "Rotmender's Raiment (6/5)")
  if type(CA) == "table" then CA._totalsCache = nil end
  local badMsgs = statusLines()
  local badLive = badMsgs[2] or ""
  check(badLive:find("gear incomplete", 1, true) ~= nil,
    "/mp cal status: a malformed set header shows gear incomplete (got: " .. badLive .. ")")
  check(badLive:find("the item in the waist slot", 1, true) ~= nil,
    "/mp cal status: the incomplete status line carries the reason (got: " .. badLive .. ")")
  LINES[SASH_ID] = SASH
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " checks failed\n")
  os.exit(1)
end
print("touchstone_worn_completeness_named_families_spec: " .. tostring(checks) .. " checks ok")
