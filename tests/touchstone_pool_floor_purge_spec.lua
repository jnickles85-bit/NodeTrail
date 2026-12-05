-- touchstone_pool_floor_purge_spec.lua — THE ONE-TIME PURGE OF
-- THE PRE-FIX FLOORS (v0.3.60-beta; Jeremy's order, Dec 5, 2026).
--
-- THE STATE THIS CLOSES. v0.3.59 fixed the gear attribution (the
-- comparator's own worn read replaced the base-template read whose
-- sums explained about half the columns they claimed to) — but it
-- did NOT purge the store. Every floor learned under v0.3.57/.58
-- was learned through the broken sums, so a word can sit in
-- ChestAdvisorDB.poolFloors at a value the character never carried,
-- and nothing in the store can tell a sound entry from a poisoned
-- one. Jeremy's own character carries the proof: a stray
-- PALADIN:ret Agility 49, learned under the broken attribution.
--
-- THE ORDER. On load, if the one-time purge flag is absent, clear
-- ALL of poolFloors (every character profile table in this
-- per-character DB), record the purge persistently — the version,
-- the date, how many profile tables and words were cleared — and
-- never purge again. The Probe's floor section notes the purge
-- from that record. Floors learned after the purge are learned
-- through the fixed read and must survive relogs untouched.
--
-- THE SEAM. The purge runs from the PLAYER_LOGIN arm, and ONLY
-- there. Not at file scope: SavedVariables replace the load-time
-- default table (on the author's client, after the files finish
-- and before ADDON_LOADED), so a file-scope purge could run
-- against the default table and be replaced along with it. And
-- never from the store's readers: the floor provider is consulted
-- INSIDE judgements, and a judgement must write nothing (the
-- healer-weapon seam's law, pinned by its spec's section F) — a
-- first-touch hook in the store would write the purge record in
-- the middle of a judgement. Login precedes every scan, learn and
-- judgement the client can make, so no path reaches the old
-- floors first. Fixture 1 pins exactly that: the seeded store is
-- intact after the files load, and gone once login fires.
--
-- WHAT THIS PINS:
--   1. THE PURGE. A store seeded the way Jeremy's really is —
--      PALADIN:ret @40 {Agility 49} (his stray entry) plus
--      PALADIN:holy @39 {Healing 62, Intellect 123} and @40
--      {Healing 62}: 2 profile tables, 4 words — survives the
--      file load untouched, and PLAYER_LOGIN clears it whole:
--      poolFloors nil, the record standing with both counts and
--      the date, and the Probe rendering "none learned yet", the
--      purge note verbatim, and the attempt line.
--   2. NO SECOND PURGE. A floor learned after the purge (the
--      hammer-state Holy read at 40) survives a RE-LOAD of the
--      advisor (the relog): the provider still serves it, the
--      record still stands with the ORIGINAL counts, the Probe
--      shows the new floor AND the purge note, and the purged
--      Ret table never comes back.
--   3. THE FRESH INSTALL. A DB with no floors at all: login sets
--      the record with zero removed, poolFloors stays absent, the
--      Probe shows NO purge note (a clear of nothing is not news),
--      and nothing errors.
--
-- Run from the repo root:  lua5.1 tests/touchstone_pool_floor_purge_spec.lua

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

-- The purge record's date, pinned: the shipped stamp reads the
-- client's date/time globals, so the spec hands it a fixed clock
-- and expects the note to carry exactly that stamp.
local EPOCH = 1765050123
date = os.date
time = function() return EPOCH end
local STAMP = os.date("%Y-%m-%d %H:%M:%S", EPOCH)

-- Jeremy's store, seeded the way .57/.58 left it: the stray Ret
-- Agility 49 his live probe reported, and Holy tables learned in
-- the same broken-attribution sessions.
ChestAdvisorDB = {
  gearFor = "holy", context = "dungeon", role = {},
  poolFloors = {
    ["PALADIN:ret"] = {
      [40] = { Agility = { v = 49, at = 40 } },
    },
    ["PALADIN:holy"] = {
      [39] = { Healing = { v = 62, at = 39 }, Intellect = { v = 123, at = 39 } },
      [40] = { Healing = { v = 62, at = 40 } },
    },
  },
}

local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

local COMBAT = false
InCombatLockdown = function() return COMBAT end
UnitAffectingCombat = function() return COMBAT end

local postCall = nil
TooltipDataProcessor = {
  AddTooltipPostCall = function(kind, fn) postCall = fn end,
}
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end

local function link(id, name)
  return ("|cnIQ3:|Hitem:%d::::::::70:1::::::|h[%s]|h|r"):format(id, name)
end

local SILK = link(9501, "Silkstream Cuffs")
local ELDERS = link(9502, "Elder's Bracers of the Channeler")

local LINES = {
  [SILK] = { "Silkstream Cuffs", "Wrist", "22 Armor",
    "+4 Stamina", "+5 Intellect", "+4 Spirit" },
  [ELDERS] = { "Elder's Bracers of the Channeler", "Wrist", "19 Armor",
    "+4 Stamina", "+2 Spirit", "+2 Spell Power" },
}
local TOKEN = { [9501] = "INVTYPE_WRIST", [9502] = "INVTYPE_WRIST" }

function GetInventoryItemLink() return nil end
function GetInventoryItemID() return nil end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 40 end end
function UnitName(unit) if unit == "player" then return "Mightie Stank" end end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, TOKEN[id] or "INVTYPE_WRIST", 0, 14, 4
  end,
  GetItemInfo = function(l)
    local lines = LINES[l]
    local id = l and tonumber(l:match("item:(%d+)")) or nil
    return lines and lines[1] or nil, l, 3, 70, 1, "Armor", "Cloth",
      1, (id and TOKEN[id]) or "INVTYPE_WRIST", nil, 500
  end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = {
  GetHyperlink = function(l)
    local lines = LINES[l]
    if lines == nil then return nil end
    return { lines = lines }
  end,
}

local function loadFile(name)
  local chunk, err = loadfile(TOUCH .. name)
  check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. name .. ": " .. tostring(e))
end

local LOADSET = {
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua", "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua",
}
for _, name in ipairs(LOADSET) do loadFile(name) end

local CA, V = _G.ChestAdvisor, _G.Verdict
check(type(CA) == "table", "the vendored tree loads (ChestAdvisor)")
check(type(V) == "table", "the vendored tree loads (Verdict)")
if type(CA) ~= "table" or type(V) ~= "table" then
  io.stderr:write("cannot continue without the vendored tree\n")
  os.exit(1)
end
local okEnable, enableErr = pcall(CA.Enable)
check(okEnable, "ChestAdvisor.Enable: " .. tostring(enableErr))
check(type(CA._purgePoolFloorsOnce) == "function",
  "the purge is published (the PLAYER_LOGIN arm's call)")

local EXPECTED_NOTE = "pool floors: cleared once by v0.3.60-beta "
  .. "(floors learned before the attribution fix were unreliable)"
  .. " — 4 entries in 2 profile tables removed on " .. STAMP

local function linesText(lines)
  return table.concat(lines or {}, "\n")
end

-- ════════════════════════════════════════════════════════════════════
-- 1. THE PURGE: seeded store intact at load, cleared at login.
-- ════════════════════════════════════════════════════════════════════
check(type(ChestAdvisorDB.poolFloors) == "table"
    and ChestAdvisorDB.poolFloors["PALADIN:ret"][40].Agility.v == 49
    and ChestAdvisorDB.poolFloorPurge == nil,
  "1: the seeded store survives the file load untouched — "
    .. "the purge is not a file-scope accident")

local frame = _G.ChestAdvisor_Frame
check(type(frame) == "table" and type(frame.scripts) == "table"
    and type(frame.scripts.OnEvent) == "function",
  "1: the scan frame carries the OnEvent handler login fires on")
C.FireScript(frame, "OnEvent", "PLAYER_LOGIN")

check(ChestAdvisorDB.poolFloors == nil,
  "1: PLAYER_LOGIN clears the whole store (poolFloors is gone)")
local rec = ChestAdvisorDB.poolFloorPurge
check(type(rec) == "table" and rec.by == "v0.3.60-beta"
    and rec.profiles == 2 and rec.words == 4 and rec.when == STAMP,
  "1: the record stands — version, both counts, the date (got "
    .. tostring(type(rec) == "table" and rec.words) .. " words, "
    .. tostring(type(rec) == "table" and rec.when) .. ")")
local lines1 = CA._poolFloorLines()
check(lines1[1] == "pool floors: none learned yet — verdicts use live pools",
  "1: the Probe leads with the empty store")
check(lines1[2] == EXPECTED_NOTE,
  "1: the Probe notes the purge, verbatim (got: " .. tostring(lines1[2]) .. ")")
check(type(lines1[3]) == "string"
    and lines1[3]:find("pool floor, last learn attempt", 1, true) ~= nil,
  "1: the attempt line still tails the floor section")

-- ════════════════════════════════════════════════════════════════════
-- 2. NO SECOND PURGE: a floor learned after the purge survives a
--    relog (a re-load of the advisor against the same DB).
-- ════════════════════════════════════════════════════════════════════
local holy = CA.buildSpec()
check(type(holy) == "table" and holy.weightsKey == "holy"
    and holy.class == "PALADIN",
  "2: buildSpec resolves the Holy spec")
holy.context = "dungeon"
CA._learnPoolFloors({
  bonusHealing = 62, bonusDamage = 54, level = 40,
  stats = { Intellect = 123, Spirit = 105, Stamina = 117 },
}, holy)
local e40 = CA._poolFloorEntries("PALADIN", "holy", 40)
check(type(e40) == "table" and type(e40.Healing) == "table"
    and e40.Healing.value == 62,
  "2: the post-purge read learns Healing 62 at 40/Holy")

loadFile("ChestAdvisor/ChestAdvisor.lua")  -- the relog
CA = _G.ChestAdvisor
C.FireScript(_G.ChestAdvisor_Frame, "OnEvent", "PLAYER_LOGIN")  -- its login
local e40b = CA._poolFloorEntries("PALADIN", "holy", 40)
check(type(e40b) == "table" and type(e40b.Healing) == "table"
    and e40b.Healing.value == 62,
  "2: the learned floor survives the relog — no second purge")
check(type(ChestAdvisorDB.poolFloors) == "table"
    and ChestAdvisorDB.poolFloors["PALADIN:ret"] == nil
    and type(ChestAdvisorDB.poolFloors["PALADIN:holy"]) == "table",
  "2: the store holds only what was learned after the purge")
local rec2 = ChestAdvisorDB.poolFloorPurge
check(type(rec2) == "table" and rec2.words == 4 and rec2.profiles == 2
    and rec2.when == STAMP,
  "2: the record stands unchanged — the purge did not run again")
local lines2 = linesText(CA._poolFloorLines())
check(lines2:find("pool floors PALADIN:holy @40", 1, true) ~= nil,
  "2: the Probe shows the new floor table")
check(lines2:find(EXPECTED_NOTE, 1, true) ~= nil,
  "2: and the purge note still renders beside it")

-- ════════════════════════════════════════════════════════════════════
-- 3. THE FRESH INSTALL: no floors, no note, no error — the record
--    still stands (zero removed), which is what keeps it one-time.
-- ════════════════════════════════════════════════════════════════════
ChestAdvisorDB = { gearFor = "holy", context = "dungeon", role = {} }
loadFile("ChestAdvisor/ChestAdvisor.lua")
CA = _G.ChestAdvisor
C.FireScript(_G.ChestAdvisor_Frame, "OnEvent", "PLAYER_LOGIN")
local lines3 = CA._poolFloorLines()
local rec3 = ChestAdvisorDB.poolFloorPurge
check(type(rec3) == "table" and rec3.words == 0 and rec3.profiles == 0,
  "3: the fresh install records the purge with zero removed")
check(ChestAdvisorDB.poolFloors == nil,
  "3: no store is materialised by the purge")
check(linesText(lines3):find("cleared once", 1, true) == nil,
  "3: the Probe stays silent — a clear of nothing is not news")
check(lines3[1] == "pool floors: none learned yet — verdicts use live pools",
  "3: the Probe still leads with the empty store")
CA._purgePoolFloorsOnce()
check(ChestAdvisorDB.poolFloorPurge.words == 0
    and ChestAdvisorDB.poolFloors == nil,
  "3: a second call is a no-op — the record is the flag")

if failed > 0 then
  io.stderr:write(failed .. " of " .. checks .. " check(s) failed\n")
  os.exit(1)
end
print(("\n%d check(s) passed: the pre-fix floors are purged once, on load, "
  .. "with the record standing in the Probe — and never again"):format(checks))
