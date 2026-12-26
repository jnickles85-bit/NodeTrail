-- touchstone_active_set_tier_gearstats_spec.lua — Truth Layer card t_0a571ca5:
-- an ACTIVE worn set tier's priced stats are attributed into gearStats, once
-- per set; active tiers that do not price fail the completeness read by name.
--
-- THE GAP. ChestAdvisor._totals builds gearStats from the worn items' own
-- tooltip lines. A worn set piece's tooltip also carries its set block, whose
-- ACTIVE tiers (the (k) lines the header's equipped count has reached) are
-- stats the character sheet includes — while the client's bare-id item read
-- (apiStatsOf) carries no set bonus. gearStats therefore undercounted the real
-- equipped baseline, leaving unexplained residue against the sheet and noisy
-- calibration attribution (learnPoolFloorsImpl fails closed on positive
-- residue). PR #414 (worn-completeness named families) deliberately settled
-- this the other way — completeness only, set-block lines as named-not-priced
-- chrome. This card REOPENS that one point, for ACTIVE tiers only.
--
-- THE FIX. Verdict.wornSetTierAttribution reads one worn item's set block via
-- the Phase 2A Verdict.extractSetBlock and prices each ACTIVE tier with the
-- Phase 2B tier reader (parseLine_ with the narrow "Equip: " retry). _totals
-- folds a set's priced active tiers into gearStats ONCE PER SET (every piece
-- carries the same block; per piece would double-count); an active tier that
-- does not price (resistance / Haste word, proc or activated sentence) makes
-- the completeness read false and names the tier line; a malformed worn set
-- block fails closed. Inactive tiers stay chrome; live totals, apiStatsOf, the
-- pair-verdict path and the fail-closed posture for genuinely unknown lines
-- are untouched.
--
-- Run from the repo root:
--   lua5.1 tests/touchstone_active_set_tier_gearstats_spec.lua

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

local function copy(t) local o = {} for i = 1, #t do o[i] = t[i] end return o end

-- The Rotmender five-piece set as the worn tooltips spell it.
local SET_PIECES = {
  "Rotmender's Cowl", "Rotmender's Mantle", "Rotmender's Robes",
  "Rotmender's Sash", "Rotmender's Sandals",
}
local SET_TIERS = {
  "(2) Set: +10 Intellect",
  "(3) Set: +5 Spirit",
  "(4) Set: Restores 30 mana over 10 sec.",
  "(5) Set: +5 Intellect",
}
local function withBlock(base, header, tiers)
  local o = copy(base)
  o[#o + 1] = header
  for _, n in ipairs(SET_PIECES) do o[#o + 1] = n end
  for _, l in ipairs(tiers or SET_TIERS) do o[#o + 1] = l end
  o[#o + 1] = "Requires Level 28"
  return o
end

local SASH = withBlock({
  "Rotmender's Sash", "Waist", "27 Armor", "+5 Intellect", "+3 Spirit",
}, "Rotmender's Raiment (3/5)")
local SANDALS = withBlock({
  "Rotmender's Sandals", "Feet", "20 Armor", "+4 Intellect", "+2 Spirit",
}, "Rotmender's Raiment (3/5)")
local ROBES = withBlock({
  "Rotmender's Robes", "Chest", "40 Armor", "+6 Intellect", "+4 Spirit",
}, "Rotmender's Raiment (3/5)")

-- ── 1. Verdict.wornSetTierAttribution (standalone, no client) ────────────
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
check(type(V.wornSetTierAttribution) == "function",
  "Verdict.wornSetTierAttribution exists")
local function attr(lines)
  if type(V.wornSetTierAttribution) ~= "function" then return nil end
  return V.wornSetTierAttribution(lines)
end
if type(V.wornSetTierAttribution) == "function" then
  local a = attr(ROBES)
  check(type(a) == "table" and not a.malformed,
    "helper: a well-formed worn set block returns an attribution record")
  check(type(a) == "table" and a.name == "rotmender's raiment"
    and a.count == 3 and a.size == 5
    and a.displayName == "Rotmender's Raiment",
    "helper: the record names the set and its header count/size")
  check(type(a) == "table" and #a.priced == 2
    and a.priced[1].k == 2 and a.priced[1].stats.Intellect == 10
    and a.priced[2].k == 3 and a.priced[2].stats.Spirit == 5,
    "helper: active priced tiers (2) +10 Intellect and (3) +5 Spirit are priced")
  check(type(a) == "table" and #a.unpriced == 0,
    "helper: the inactive (4) effect tier is not flagged")
  do
    local k5 = false
    for _, p in ipairs(a.priced or {}) do
      if p.k == 5 or p.k == 4 then k5 = true end
    end
    check(not k5, "helper: inactive tiers are NOT in the priced list")
  end

  -- Count 2: only tier (2) is active; (3) is priced but inactive, (4) is an
  -- inactive effect — neither attributed nor flagged.
  local a2 = attr(withBlock({ "Rotmender's Sash", "Waist", "27 Armor",
    "+5 Intellect", "+3 Spirit" }, "Rotmender's Raiment (2/5)"))
  check(type(a2) == "table" and #a2.priced == 1 and a2.priced[1].k == 2
    and #a2.unpriced == 0,
    "helper: count 2 prices only tier (2); inactive (3)/(4) stay out")

  -- Count 1: no active tier at all.
  local a1 = attr(withBlock({ "Rotmender's Sash", "Waist", "27 Armor",
    "+5 Intellect", "+3 Spirit" }, "Rotmender's Raiment (1/5)"))
  check(type(a1) == "table" and #a1.priced == 0 and #a1.unpriced == 0,
    "helper: count 1 has no active tier — nothing priced or flagged")

  -- Named-not-priced active tier (resistance family).
  local aRes = attr(withBlock({ "Rotmender's Sash", "Waist", "27 Armor",
    "+5 Intellect", "+3 Spirit" }, "Rotmender's Raiment (2/5)",
    { "(2) Set: +5 Shadow Resistance", "(3) Set: +10 Intellect",
      "(4) Set: Restores 30 mana over 10 sec.", "(5) Set: +5 Spirit" }))
  check(type(aRes) == "table" and #aRes.priced == 0 and #aRes.unpriced == 1
    and aRes.unpriced[1].k == 2 and aRes.unpriced[1].kind == "named"
    and aRes.unpriced[1].line == "(2) Set: +5 Shadow Resistance",
    "helper: an active resistance tier is reported unpriced (named), never omitted")

  -- Effect active tier (proc / activated sentence).
  local aEff = attr(withBlock({ "Rotmender's Sash", "Waist", "27 Armor",
    "+5 Intellect", "+3 Spirit" }, "Rotmender's Raiment (2/5)",
    { "(2) Set: Restores 30 mana over 10 sec.", "(3) Set: +10 Intellect",
      "(4) Set: +5 Spirit", "(5) Set: +5 Intellect" }))
  check(type(aEff) == "table" and #aEff.priced == 0 and #aEff.unpriced == 1
    and aEff.unpriced[1].k == 2 and aEff.unpriced[1].kind == "effect",
    "helper: an active effect tier is reported unpriced (effect)")

  -- Malformed block (duplicate tier) fails closed.
  local aMal = attr(withBlock({ "Rotmender's Sash", "Waist", "27 Armor",
    "+5 Intellect", "+3 Spirit" }, "Rotmender's Raiment (2/5)",
    { "(2) Set: +10 Intellect", "(2) Set: +5 Spirit" }))
  check(type(aMal) == "table" and aMal.malformed == true
    and type(aMal.reason) == "string",
    "helper: a malformed worn set block is reported malformed, never priced")

  -- No set block at all.
  check(attr({ "Plain Belt", "Waist", "20 Armor", "+4 Intellect" }) == nil,
    "helper: no set block returns nil")
end

-- ── 2. ChestAdvisor._totals integration (stub client) ─────────────────────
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

local LINES = {}
local slotState = {}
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

local function setWorn(map, lines)
  slotState, LINES = {}, {}
  for slot, id in pairs(map) do slotState[slot] = id end
  for id, l in pairs(lines) do LINES[id] = l end
end
local function freshTotals()
  if type(CA) == "table" then CA._totalsCache = nil end
  return CA._totals()
end

if type(CA) == "table" then
  local SASH_ID, SANDALS_ID, ROBES_ID = 9701, 9702, 9703

  -- A. THREE pieces of one set worn, header (3/5): active (2) +10 Intellect
  -- and (3) +5 Spirit attributed ONCE PER SET; inactive (4)/(5) out.
  setWorn({ [5] = ROBES_ID, [6] = SASH_ID, [8] = SANDALS_ID },
    { [SASH_ID] = SASH, [SANDALS_ID] = SANDALS, [ROBES_ID] = ROBES })
  local t = freshTotals()
  check(type(t) == "table" and t.gearComplete == true,
    "A. three-piece worn set reads gearComplete=true (got "
      .. tostring(t and t.gearComplete) .. ", why="
      .. tostring(t and t.gearIncompleteWhy) .. ")")
  check(type(t) == "table" and t.gearIncompleteWhy == nil,
    "A. no gearIncompleteWhy for a clean active priced set")
  check(type(t) == "table" and type(t.gearStats) == "table"
    and t.gearStats.Intellect == 25 and t.gearStats.Spirit == 14
    and t.gearStats.Armor == 87,
    "A. gearStats = base (15 Int / 9 Spi / 87 Armor) + active tier (10 Int / 5 Spi)"
      .. " ONCE per set (got Int="
      .. tostring(t and t.gearStats and t.gearStats.Intellect)
      .. ", Spi=" .. tostring(t and t.gearStats and t.gearStats.Spirit)
      .. ", Armor=" .. tostring(t and t.gearStats and t.gearStats.Armor) .. ")")
  -- TEETH: the once-per-set delta is exactly 10 Int / 5 Spi — per-piece
  -- attribution would have added 30 Int / 15 Spi.
  check(type(t) == "table" and type(t.gearStats) == "table"
    and t.gearStats.Intellect ~= 45 and t.gearStats.Spirit ~= 24,
    "A. TEETH: tier stats are not counted once per piece")
  -- Totals / apiStatsOf untouched: the live columns are the client's own
  -- reads, the bare-id item read carries no set bonus.
  check(type(t) == "table" and type(t.stats) == "table"
    and t.stats.Intellect == 60 and t.statColumns.Intellect == 20,
    "A. live totals untouched: stats/statColumns still the UnitStat read (got "
      .. tostring(t and t.stats and t.stats.Intellect) .. "/"
      .. tostring(t and t.statColumns and t.statColumns.Intellect) .. ")")
  do
    local api = CA._apiStatsOf and CA._apiStatsOf("item:9701:0:0:0:0:0:0:0:28:0:0:0:0")
    check(type(api) == "table" and type(api.words) == "table"
      and next(api.words) == nil,
      "A. apiStatsOf untouched: the bare-id read carries no set-bonus words")
  end

  -- A2. TWO different sets worn at once: each set attributes its own active
  -- priced tiers exactly once, and neither set's count key collides.
  do
    local B1, B2 = 9741, 9742
    local function ashenPiece(name, slotType, armor, int)
      return {
        name, slotType, armor, "+" .. int .. " Intellect",
        "Ashen Raiment (2/3)", "Ashen Gloves", "Ashen Leggings", "Ashen Boots",
        "(2) Set: +6 Intellect",
        "(3) Set: Restores 40 mana over 10 sec.",
        "Requires Level 28",
      }
    end
    local savedState, savedLines = slotState, LINES
    setWorn({ [5] = ROBES_ID, [6] = SASH_ID, [8] = SANDALS_ID,
      [7] = B2, [10] = B1 }, {
      [SASH_ID] = SASH, [SANDALS_ID] = SANDALS, [ROBES_ID] = ROBES,
      [B1] = ashenPiece("Ashen Gloves", "Hands", "15 Armor", 2),
      [B2] = ashenPiece("Ashen Leggings", "Legs", "25 Armor", 3),
    })
    local a2 = freshTotals()
    check(type(a2) == "table" and a2.gearComplete == true
      and a2.gearIncompleteWhy == nil
      and type(a2.gearStats) == "table"
      and a2.gearStats.Intellect == 36 and a2.gearStats.Spirit == 14
      and a2.gearStats.Armor == 127,
      "A2. two sets worn at once: Rotmender (+10 Int / +5 Spi) and Ashen (+6 Int)"
        .. " each attributed once (got Int="
        .. tostring(a2 and a2.gearStats and a2.gearStats.Intellect)
        .. ", Spi=" .. tostring(a2 and a2.gearStats and a2.gearStats.Spirit)
        .. ", Armor=" .. tostring(a2 and a2.gearStats and a2.gearStats.Armor) .. ")")
    slotState, LINES = savedState, savedLines
  end

  -- B. ONE piece, header (1/5): no active tier, nothing attributed.
  setWorn({ [6] = SASH_ID }, {
    [SASH_ID] = withBlock({ "Rotmender's Sash", "Waist", "27 Armor",
      "+5 Intellect", "+3 Spirit" }, "Rotmender's Raiment (1/5)"),
  })
  local b = freshTotals()
  check(type(b) == "table" and b.gearComplete == true
    and b.gearStats.Intellect == 5 and b.gearStats.Spirit == 3
    and b.gearStats.Armor == 27,
    "B. one piece at (1/5): base stats only, no tier attributed (got Int="
      .. tostring(b and b.gearStats and b.gearStats.Intellect) .. ")")

  -- C. TWO pieces, header (2/5): active (2) +10 Intellect once; priced tier
  -- (3) and effect tier (4) are INACTIVE — not attributed, not flagged.
  setWorn({ [6] = SASH_ID, [8] = SANDALS_ID }, {
    [SASH_ID] = withBlock({ "Rotmender's Sash", "Waist", "27 Armor",
      "+5 Intellect", "+3 Spirit" }, "Rotmender's Raiment (2/5)"),
    [SANDALS_ID] = withBlock({ "Rotmender's Sandals", "Feet", "20 Armor",
      "+4 Intellect", "+2 Spirit" }, "Rotmender's Raiment (2/5)"),
  })
  local c = freshTotals()
  check(type(c) == "table" and c.gearComplete == true
    and c.gearIncompleteWhy == nil
    and c.gearStats.Intellect == 19 and c.gearStats.Spirit == 5
    and c.gearStats.Armor == 47,
    "C. two pieces at (2/5): only active tier (2) (+10 Int) attributed once;"
      .. " inactive (3)/(4) stay out and unflagged (got Int="
      .. tostring(c and c.gearStats and c.gearStats.Intellect)
      .. ", Spi=" .. tostring(c and c.gearStats and c.gearStats.Spirit) .. ")")

  -- D. Active NAMED (resistance) tier: completeness fails closed by name.
  local V1, V2 = 9711, 9712
  local VEST_TIERS = { "(2) Set: +5 Shadow Resistance",
    "(3) Set: +10 Intellect", "(4) Set: Restores 30 mana over 10 sec.",
    "(5) Set: +5 Spirit" }
  local function vestPiece(name, slotType, armor, int, spi)
    local o = { name, slotType, armor, "+" .. int .. " Intellect" }
    if spi then o[#o + 1] = "+" .. spi .. " Spirit" end
    o[#o + 1] = "Violet Sorcerer's Vestments (2/5)"
    for _, n in ipairs(SET_PIECES) do o[#o + 1] = n end
    for _, l in ipairs(VEST_TIERS) do o[#o + 1] = l end
    o[#o + 1] = "Requires Level 28"
    return o
  end
  setWorn({ [3] = V1, [8] = V2 }, {
    [V1] = vestPiece("Violet Sorcerer's Mantle", "Shoulder", "18 Armor", 3),
    [V2] = vestPiece("Violet Sorcerer's Sandals", "Feet", "20 Armor", 4, 2),
  })
  local d = freshTotals()
  check(type(d) == "table" and d.gearComplete == false,
    "D. an active resistance tier reads gearComplete=false (got "
      .. tostring(d and d.gearComplete) .. ")")
  local dw = type(d) == "table" and d.gearIncompleteWhy or nil
  check(type(dw) == "string" and dw:find("could not be priced", 1, true) ~= nil
    and dw:find("+5 Shadow Resistance", 1, true) ~= nil
    and dw:find("Violet Sorcerer's Vestments", 1, true) ~= nil,
    "D. the reason names the unpriced active tier and its set (got "
      .. tostring(dw) .. ")")
  check(type(d) == "table" and type(d.gearStats) == "table"
    and d.gearStats.Intellect == 7 and d.gearStats.Spirit == 2
    and d.gearStats.Armor == 38 and d.gearStats.ShadowResistance == nil,
    "D. the unpriced tier adds nothing to gearStats; inactive (3) not attributed"
      .. " (got Int=" .. tostring(d and d.gearStats and d.gearStats.Intellect) .. ")")

  if type(SC) == "table" and type(SC.HandleSlash) == "function" then
    local saved = messages
    messages = {}
    CA._totalsCache = nil
    SC.HandleSlash("status")
    local st = messages[2] or ""
    check(st:find("gear incomplete", 1, true) ~= nil
      and st:find("could not be priced", 1, true) ~= nil
      and st:find("gear ok", 1, true) == nil,
      "/mp cal status: an unpriced active set tier shows gear incomplete with the reason"
        .. " (got: " .. st .. ")")
    messages = saved
  end

  -- E. Active EFFECT tier (activated sentence): completeness fails closed too.
  local E1 = 9721
  local ashen = {
    "Ashen Gloves", "Hands", "15 Armor", "+2 Intellect",
    "Ashen Raiment (2/3)", "Ashen Gloves", "Ashen Leggings", "Ashen Boots",
    "(2) Set: Restores 30 mana over 10 sec.",
    "(3) Set: +10 Intellect",
    "Requires Level 28",
  }
  setWorn({ [10] = E1 }, { [E1] = ashen })
  local e = freshTotals()
  check(type(e) == "table" and e.gearComplete == false,
    "E. an active effect tier reads gearComplete=false (got "
      .. tostring(e and e.gearComplete) .. ")")
  local ew = type(e) == "table" and e.gearIncompleteWhy or nil
  check(type(ew) == "string" and ew:find("could not be priced", 1, true) ~= nil
    and ew:find("Restores 30 mana over 10 sec.", 1, true) ~= nil,
    "E. the reason names the effect tier line (got " .. tostring(ew) .. ")")
  check(type(e) == "table" and e.gearStats.Intellect == 2
    and e.gearStats.Armor == 15,
    "E. the effect tier adds nothing to gearStats (got Int="
      .. tostring(e and e.gearStats and e.gearStats.Intellect) .. ")")

  -- F. Malformed worn set block (duplicate tier) fails closed even when the
  -- note path alone would read complete: the attribution reports malformed.
  local F1 = 9731
  local dup = {
    "Dup Belt", "Waist", "12 Armor", "+1 Intellect",
    "Dup Raiment (2/3)", "Dup Belt", "Dup Robe", "Dup Boots",
    "(2) Set: +10 Intellect", "(2) Set: +5 Spirit",
    "Requires Level 28",
  }
  setWorn({ [6] = F1 }, { [F1] = dup })
  local f = freshTotals()
  check(type(f) == "table" and f.gearComplete == false,
    "F. a malformed worn set block reads gearComplete=false (got "
      .. tostring(f and f.gearComplete) .. ")")
  local fw = type(f) == "table" and f.gearIncompleteWhy or nil
  check(type(fw) == "string" and fw:find("set block could not be read", 1, true) ~= nil
    and fw:find("duplicate tier", 1, true) ~= nil,
    "F. the reason names the malformed block (got " .. tostring(fw) .. ")")
  check(type(f) == "table" and f.gearStats.Intellect == 1
    and f.gearStats.Armor == 12,
    "F. a malformed block attributes no tier stats (got Int="
      .. tostring(f and f.gearStats and f.gearStats.Intellect) .. ")")

  -- G. Pair-verdict path untouched (non-regression pin, green on the base):
  -- Phase 2B still prices the crossing tier (2) into the equipped side.
  do
    local SP = { class = "PRIEST", weightsKey = "holy", context = "dungeon", level = 28 }
    local plainWaist = { "Plain Belt", "Waist", "20 Armor", "+4 Intellect", "+2 Spirit" }
    local worn2 = withBlock({ "Rotmender's Sash", "Waist", "27 Armor",
      "+5 Intellect", "+3 Spirit" }, "Rotmender's Raiment (2/5)")
    local v, r, det = V.evaluate(plainWaist, worn2, SP, nil, "Waist")
    check(v == "NOT_UPGRADE" and type(r) == "string"
      and type(det) == "table" and type(det.setBonus) == "table"
      and det.setBonus.tier == 2 and det.setBonus.direction == "lost"
      and det.setBonus.statText == "-10 Int",
      "G. pair verdict untouched: a worn (2/5) piece still prices the lost"
        .. " tier (2) via Phase 2B (got " .. tostring(v) .. " | "
        .. tostring(r) .. ")")
  end
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " checks failed\n")
  os.exit(1)
end
print("touchstone_active_set_tier_gearstats_spec: " .. tostring(checks) .. " checks ok")
