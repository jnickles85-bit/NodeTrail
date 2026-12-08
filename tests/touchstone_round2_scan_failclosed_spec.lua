-- touchstone_round2_scan_failclosed_spec.lua — Jia round-2 audit VB-1.
--
-- THE SCAN'S COMBAT GUARD MUST FAIL CLOSED, LIKE THE OTHER TWO GUARDS.
--
-- ChestAdvisor.lua carries three InCombatLockdown reads. Two of them treat a
-- THROWING read as combat (the toast click's toastClickInCombat and
-- readTotals' inCombat: `if not ok then return true end`) — because the cost
-- of a wrong "not combat" is exactly the protected call / secret read the
-- guard exists to prevent. The scan's own guard was the odd one out:
-- `if ok and v then inCombat = true end` treats a throw as NOT combat, so on
-- a client whose lockdown API raises, the scan ran mid-fight and read the
-- very combat-secret numbers the deferral exists to keep it away from.
--
-- This spec drives the REAL ChestAdvisor.scan with switchable lockdown APIs:
--   S1 both APIs answer false      -> the scan runs (runs counter moves).
--   S2 InCombatLockdown THROWS     -> the scan defers (_scanDeferred set,
--                                     runs counter unmoved). FAILS pre-fix.
--   S3 UnitAffectingCombat THROWS  -> the scan defers. FAILS pre-fix.
--   S4 InCombatLockdown true       -> the scan defers (unchanged behaviour).
--
-- Run from the repo root:  lua5.1 tests/touchstone_round2_scan_failclosed_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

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
ChestAdvisorDB = { gearFor = "holy", context = "raid" }

local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

-- The lockdown world, switchable between scans: the scan reads both globals
-- at call time, so reassigning them re-shapes the client it sees.
local LOCKDOWN = function() return false end
local AFFECTING = function() return false end
InCombatLockdown = function() return LOCKDOWN() end
UnitAffectingCombat = function(unit) return AFFECTING(unit) end

function GetInventoryItemLink() return nil end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 41 end end
function UnitName(unit) if unit == "player" then return "Testpally" end end
C_Item = {
  GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_CHEST", 0, 4, 1 end,
  GetItemInfo = function() return nil end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_Container = {
  GetContainerNumSlots = function() return 0 end,
  GetContainerItemInfo = function() return nil end,
}

local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local function loadFile(name)
  local chunk, err = loadfile(TOUCH .. name)
  check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. name .. ": " .. tostring(e))
end

for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua", "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua",
}) do
  loadFile(name)
end

local CA = _G.ChestAdvisor
check(type(CA) == "table" and type(CA.scan) == "function", "the advisor loads with its scan")
if type(CA) ~= "table" or type(CA.scan) ~= "function" then
  io.stderr:write("cannot continue without the advisor\n")
  os.exit(1)
end
local okEnable, enableErr = pcall(CA.Enable)
check(okEnable, "ChestAdvisor.Enable: " .. tostring(enableErr))

local function runs() return CA._scanRuns or 0 end

-- S1: no combat anywhere — the scan runs.
LOCKDOWN = function() return false end
AFFECTING = function() return false end
local before = runs()
local okScan, scanErr = pcall(CA.scan)
check(okScan, "S1 scan runs out of combat: " .. tostring(scanErr))
check(CA._scanDeferred == nil, "S1 the scan is not deferred out of combat")
check(runs() == before + 1, "S1 the runs counter moved (" .. tostring(runs()) .. ")")

-- S2: the lockdown API throws — the scan must defer, not run.
LOCKDOWN = function() error("lockdown read exploded") end
AFFECTING = function() return false end
before = runs()
okScan, scanErr = pcall(CA.scan)
check(okScan, "S2 scan survives a throwing lockdown API: " .. tostring(scanErr))
check(CA._scanDeferred == true,
  "S2 a throwing InCombatLockdown defers the scan (fail closed)")
check(runs() == before, "S2 the deferred scan did not run the bag walk")

-- S3: lockdown answers false, the affecting-combat read throws — defer.
LOCKDOWN = function() return false end
AFFECTING = function() error("affecting read exploded") end
before = runs()
okScan, scanErr = pcall(CA.scan)
check(okScan, "S3 scan survives a throwing UnitAffectingCombat: " .. tostring(scanErr))
check(CA._scanDeferred == true,
  "S3 a throwing UnitAffectingCombat defers the scan (fail closed)")
check(runs() == before, "S3 the deferred scan did not run the bag walk")

-- S4: plain combat — still defers, exactly as before the fix.
LOCKDOWN = function() return true end
AFFECTING = function() return false end
before = runs()
pcall(CA.scan)
check(CA._scanDeferred == true, "S4 ordinary combat still defers the scan")
check(runs() == before, "S4 the deferred scan did not run the bag walk")

-- And back out of combat the deferral clears and the scan runs again.
LOCKDOWN = function() return false end
AFFECTING = function() return false end
pcall(CA.scan)
check(CA._scanDeferred == nil, "S5 the deferral clears when combat ends")
check(runs() == before + 1, "S5 the scan runs again after combat")

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("touchstone_round2_scan_failclosed_spec: ok (" .. tostring(checks) .. " checks)")
