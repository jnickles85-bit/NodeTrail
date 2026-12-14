-- touchstone_postcombat_epoch_spec.lua — S4-02 (v0.4.9-beta code
-- audit, Hark): THE POST-COMBAT SCAN MUST NOT JUDGE AGAINST THE
-- IN-COMBAT REFUSAL.
--
-- THE DEFECT. _totals() caches every result per judgement epoch, the
-- in-combat refusal included. By the Bruce-P2 ruling, a totals event
-- in combat bumps the epoch — so any judge during the fight (a
-- LootRoll refresh, a tooltip hover) caches the "in combat" refusal
-- under the NEW epoch. The PLAYER_REGEN_ENABLED arm then ran the
-- deferred scan WITHOUT bumping the epoch or clearing the cache, so
-- the scan read the cached refusal, memoized answers judged against
-- it, and every later verdict kept the refusal until some unrelated
-- totals/equip/level event happened to arrive. That breaks the
-- totals invariant: a reading must never outlive the judgements it
-- produced.
--
-- THE FIX (patch lane, ChestAdvisor__ChestAdvisor.lua.patch): the
-- regen arm invalidates first — ChestAdvisor._invalidateJudgements(
-- "combat ended") — when THIS epoch's totals cache holds a refusal
-- (no value, or the secret sentinel), so the deferred scan re-reads
-- the totals out of combat. A cache holding a real reading is left
-- alone: combat ending is no evidence the numbers moved.
--
-- WHAT THIS DRIVES (the real file, the real seams):
--   A  out of combat, _totals() reads once and caches per epoch.
--   B  combat: a totals event bumps the epoch (the P2 pass's own
--      action), a judge caches the refusal under it, a scan defers.
--   C  PLAYER_REGEN_ENABLED on the real frame: the epoch must move,
--      the invalidation must name "combat ended", the deferred scan
--      must run, and the next _totals() must answer REAL numbers.
--      Every C leg about the epoch/value FAILS on the old code.
--   D  a healthy cache survives a regen untouched (no blanket
--      invalidation, no re-read).
--   E  a NON-combat refusal is still cached per epoch — repeated
--      requests do not re-read — and is retired only when the
--      regen arm next runs (the arm fires at combat end only,
--      never per request; its test is the cached VALUE, per the
--      audit's fix shape).
--   F  the secret sentinel is a refusal too: cached in the epoch,
--      retired at regen, re-read clean afterwards.
--   G  placement: the invalidation lands BEFORE the deferred scan —
--      a scan stub records the epoch at its entry and must see one
--      already past the refusal's. (The harness's scan reads no
--      totals — there are no containers to judge — so the scan's own
--      re-read is not observable here; the ORDER is, and is pinned.)
--   H  the guard: a refusal cached under a STALE epoch is not the
--      arm's business. An unrelated bump already retires it by
--      keying (it can never be served again), and the regen arm must
--      not bump on its account; the next read is fresh, on the
--      counter. Drop the tc.epoch == _judgeEpoch test and H3 fails.
--
-- Run from the repo root:  lua5.1 tests/touchstone_postcombat_epoch_spec.lua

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
ChestAdvisorDB = { gearFor = "holy", context = "dungeon" }

local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

-- The switchable world. COMBAT drives both combat reads; READS counts
-- UnitStat calls (one full totals read is exactly five — one per
-- stat index), so a cache hit and a fresh read are distinguishable.
local COMBAT = false
local READS = 0
local SECRET_MODE = false
local SECRET_EFF = 42.125001   -- a number only issecretvalue knows
function issecretvalue(v) return SECRET_MODE and v == SECRET_EFF end

InCombatLockdown = function() return COMBAT end
UnitAffectingCombat = function() return COMBAT end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end

function GetInventoryItemLink() return nil end
function GetInventoryItemID() return nil end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 41 end end
function UnitName(unit) if unit == "player" then return "Testpally" end end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, "INVTYPE_CHEST", 0, 4, 1
  end,
  GetItemInfo = function() return nil end,
  GetItemStats = function() return nil end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_Container = {
  GetContainerNumSlots = function() return 0 end,
  GetContainerItemInfo = function() return nil end,
}
C_SpecializationInfo = {
  GetSpecialization = function() return 1 end,
  GetSpecializationInfo = function(idx)
    return 1484, "Paladin", "", 0, "HEALER", "HEALER"
  end,
}

local EFF = { [1] = 110, [2] = 85, [3] = 117, [4] = 123, [5] = 105 }
local realUnitStat = function(unit, i)
  READS = READS + 1
  if SECRET_MODE and i == 1 then return EFF[i] - 10, SECRET_EFF, 0, 0 end
  return EFF[i] - 10, EFF[i], 0, 0
end
UnitStat = realUnitStat
function UnitPowerMax() return 3000 end
function GetManaRegen() return 20, 6 end
function GetSpellCritChance() return 5 end
function GetSpellBonusHealing() return 62 end
function GetSpellBonusDamage() return 54 end
function UnitSpellHaste() return 0 end
function UnitHPPerStamina() return 10 end
function UnitArmor() return 520, 520 end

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
check(type(CA) == "table" and type(CA._totals) == "function"
    and type(CA._invalidateJudgements) == "function",
  "the advisor loads with its totals cache and its invalidation")
if type(CA) ~= "table" or type(CA._totals) ~= "function" then
  io.stderr:write("cannot continue without the advisor\n")
  os.exit(1)
end
local okEnable, enableErr = pcall(CA.Enable)
check(okEnable, "ChestAdvisor.Enable: " .. tostring(enableErr))
local frame = _G.ChestAdvisor_Frame
check(type(frame) == "table" and type(frame.scripts) == "table"
    and type(frame.scripts.OnEvent) == "function",
  "the scan frame exists with its OnEvent handler")
if type(frame) ~= "table" then
  io.stderr:write("cannot continue without the scan frame\n")
  os.exit(1)
end
local function regen()
  C.FireScript(frame, "OnEvent", "PLAYER_REGEN_ENABLED")
end

-- ════════════════════════════════════════════════════════════════════
-- A. OUT OF COMBAT: ONE READ PER EPOCH.
-- ════════════════════════════════════════════════════════════════════
COMBAT = false
local v1 = CA._totals()
check(type(v1) == "table" and not v1.secret,
  "A1: out of combat, _totals() answers a real reading")
check(READS == 5, "A2: the read cost exactly one pass over the five stats (got "
  .. tostring(READS) .. ")")
local v1b = CA._totals()
check(v1b == v1 and READS == 5,
  "A3: a second request in the epoch is the cached table, no re-read")
local epochA = CA._judgeEpoch

-- ════════════════════════════════════════════════════════════════════
-- B. COMBAT: THE REFUSAL IS CACHED UNDER THE P2-BUMPED EPOCH.
-- ════════════════════════════════════════════════════════════════════
COMBAT = true
-- A totals event lands during the fight. The debounced pass's
-- in-combat action is exactly this call (ChestAdvisor._invalidateTotals'
-- combat branch); the debounce timer is not the seam under test.
CA._invalidateJudgements("spec: totals event in combat")
local epochB = CA._judgeEpoch
check(epochB == epochA + 1, "B1: the in-combat totals event bumped the epoch")
local vB, whyB = CA._totals()
check(vB == nil and type(whyB) == "string" and whyB:find("in combat", 1, true) ~= nil,
  "B2: in combat, _totals() refuses (got " .. tostring(vB) .. ", "
  .. tostring(whyB) .. ")")
check(READS == 5, "B3: the refusal costs no stat reads")
local vB2 = CA._totals()
check(vB2 == nil and READS == 5,
  "B4: the refusal is cached for the epoch, not re-attempted per request")
local okScan, scanErr = pcall(CA.scan)
check(okScan, "B5: a scan requested in combat survives: " .. tostring(scanErr))
check(CA._scanDeferred == true, "B6: the in-combat scan defers")

-- ════════════════════════════════════════════════════════════════════
-- C. COMBAT ENDS: THE REGEN ARM RETIRES THE REFUSAL BEFORE THE SCAN.
-- ════════════════════════════════════════════════════════════════════
COMBAT = false
regen()
check(CA._judgeEpoch > epochB,
  "C1: the regen arm bumped the epoch (still " .. tostring(CA._judgeEpoch)
  .. ", the refusal's epoch was " .. tostring(epochB) .. ")")
check(CA._lastInvalidation == "combat ended",
  "C2: the invalidation names its cause (got "
  .. tostring(CA._lastInvalidation) .. ")")
check(CA._scanDeferred == nil or CA._scanDeferred == false,
  "C3: the deferred scan ran at regen")
local vC, whyC = CA._totals()
check(type(vC) == "table" and not vC.secret,
  "C4: the next totals request answers real numbers, not the cached refusal (got "
  .. tostring(vC) .. ", " .. tostring(whyC) .. ")")
check(READS > 5,
  "C5: a fresh read happened after combat ended (UnitStat calls: "
  .. tostring(READS) .. ")")
local readsAfterC = READS
local vC2 = CA._totals()
check(vC2 == vC and READS == readsAfterC,
  "C6: the fresh reading is itself cached — no re-read per request")

-- ════════════════════════════════════════════════════════════════════
-- D. A HEALTHY CACHE SURVIVES A REGEN UNTOUCHED.
-- ════════════════════════════════════════════════════════════════════
local epochD = CA._judgeEpoch
regen()
check(CA._judgeEpoch == epochD,
  "D1: regen with a real reading cached does not bump the epoch")
local vD = CA._totals()
check(vD == vC and READS == readsAfterC,
  "D2: the cached reading is still the one served, no re-read")

-- ════════════════════════════════════════════════════════════════════
-- E. A NON-COMBAT REFUSAL: CACHED PER EPOCH LIKE ANY OTHER.
-- ════════════════════════════════════════════════════════════════════
CA._invalidateJudgements("spec: new epoch")
UnitStat = nil
local vE, whyE = CA._totals()
check(vE == nil and type(whyE) == "string"
    and whyE:find("no UnitStat", 1, true) ~= nil,
  "E1: with no UnitStat the read refuses for its own reason (got "
  .. tostring(whyE) .. ")")
UnitStat = realUnitStat
local readsE = READS
local vE2 = CA._totals()
check(vE2 == nil and READS == readsE,
  "E2: the refusal is served from the cache — restoring the client does "
  .. "not re-read within the epoch")
-- The regen arm's test is the cached VALUE (the audit's fix shape):
-- a refusal cached under this epoch is retired when combat next
-- ends, whatever its cause. The arm runs at PLAYER_REGEN_ENABLED
-- only — never per request (E2 is the per-request pin).
local epochE = CA._judgeEpoch
regen()
check(CA._judgeEpoch > epochE,
  "E3: the next regen retires the cached refusal")
local vE3 = CA._totals()
check(type(vE3) == "table" and not vE3.secret,
  "E4: after that regen the read answers real numbers again")

-- ════════════════════════════════════════════════════════════════════
-- F. THE SECRET SENTINEL IS A REFUSAL TOO.
-- ════════════════════════════════════════════════════════════════════
CA._invalidateJudgements("spec: new epoch")
SECRET_MODE = true
local vF = CA._totals()
check(type(vF) == "table" and vF.secret == true,
  "F1: a secret stat read caches as the secret sentinel")
SECRET_MODE = false
local epochF = CA._judgeEpoch
regen()
check(CA._judgeEpoch > epochF,
  "F2: the regen arm retires a cached secret sentinel too")
local vF2 = CA._totals()
check(type(vF2) == "table" and not vF2.secret,
  "F3: after regen the read answers a clean reading")

-- ════════════════════════════════════════════════════════════════════
-- G. PLACEMENT: THE INVALIDATION LANDS BEFORE THE DEFERRED SCAN.
-- ════════════════════════════════════════════════════════════════════
-- Section C proves the refusal is gone after regen; it cannot prove
-- WHEN it went, because this harness's scan reads no totals (no
-- containers), so a scan running ahead of the invalidation would
-- still leave C's legs green. The order is observable another way:
-- swap scan() for a stub that records the epoch at entry. If the
-- invalidation ran after the scan block, the stub would see the
-- refusal's own epoch; on the fix it must see a later one.
COMBAT = true
CA._invalidateJudgements("spec: totals event in combat")
local epochG = CA._judgeEpoch
local vG = CA._totals()
check(vG == nil,
  "G1: in combat, the refusal is cached under epoch "
  .. tostring(epochG))
local okScanG = pcall(CA.scan)
check(okScanG and CA._scanDeferred == true,
  "G2: the in-combat scan defers again")
local realScan = CA.scan
local scanSawEpoch = nil
CA.scan = function()
  scanSawEpoch = CA._judgeEpoch
  CA._scanDeferred = nil   -- clearing the flag is the scan's own job
end
COMBAT = false
regen()
CA.scan = realScan
check(scanSawEpoch ~= nil, "G3: the deferred scan ran at regen")
check(scanSawEpoch ~= nil and scanSawEpoch > epochG,
  "G4: when the scan started, the epoch had already moved past the "
  .. "refusal's (scan saw " .. tostring(scanSawEpoch)
  .. ", the refusal was cached under " .. tostring(epochG) .. ")")
local vG2 = CA._totals()
check(type(vG2) == "table" and not vG2.secret,
  "G5: the next totals request answers real numbers")

-- ════════════════════════════════════════════════════════════════════
-- H. THE GUARD: THE ARM TESTS THIS EPOCH'S ENTRY, NOT ANY REFUSAL.
-- ════════════════════════════════════════════════════════════════════
-- A refusal cached under an epoch the world has already moved past
-- can never be served again (_totals keys the cache by epoch), so it
-- needs no retiring — and the regen arm must not bump on its account.
-- Bump the epoch between the refusal and the regen, and the arm has
-- to stay its hand; the next read is fresh on the counter.
COMBAT = true
CA._invalidateJudgements("spec: totals event in combat")
local epochH = CA._judgeEpoch
local vH = CA._totals()
check(vH == nil,
  "H1: in combat, the refusal is cached under epoch "
  .. tostring(epochH))
CA._invalidateJudgements("spec: an unrelated event")
check(CA._judgeEpoch == epochH + 1,
  "H2: the unrelated event moved the epoch past the refusal's")
COMBAT = false
local readsH = READS
regen()
check(CA._judgeEpoch == epochH + 1,
  "H3: the regen arm does not bump for a stale epoch's refusal "
  .. "(epoch " .. tostring(CA._judgeEpoch) .. ")")
local vH2 = CA._totals()
check(type(vH2) == "table" and not vH2.secret,
  "H4: the next read answers real numbers — the stale refusal is "
  .. "never served")
check(READS > readsH,
  "H5: the fresh answer cost a real read (UnitStat calls: "
  .. tostring(READS) .. ")")

-- ════════════════════════════════════════════════════════════════════
-- I. THE ORPHANED-ROW RESCAN (H4). Bumping the epoch retires every row
-- stamped with the old one (_judgement and servedRow both refuse a stale
-- __epoch), so the invalidation arm has to request a scan even when no
-- bag or totals event fired during the fight and _scanDeferred is nil.
-- ════════════════════════════════════════════════════════════════════
COMBAT = true
CA._invalidateJudgements("spec I: totals event in combat")
local epochI = CA._judgeEpoch
local vI = CA._totals()
check(vI == nil, "I1: in combat the totals refuse (got " .. tostring(vI) .. ")")
local tcI = CA._totalsCache
check(type(tcI) == "table" and tcI.epoch == epochI and tcI.value == nil,
  "I2: the refusal is cached under this epoch")
check(CA._scanDeferred == nil,
  "I3: nothing deferred a scan during the fight (got "
  .. tostring(CA._scanDeferred) .. ")")

-- A judged row already exists under the epoch about to be retired.
local LINK_I = "|cffa335ee|Hitem:1|h[Spec Orphan Row]|h|r"
CA._judgements = CA._judgements or {}
CA._judgements[LINK_I] = { verdict = "UPGRADE", __epoch = epochI }
check(CA._judgement(LINK_I) ~= nil, "I4: the row serves before the bump")

COMBAT = false
local origScanI = CA.scan
local ranI, sawEpochI = false, nil
CA.scan = function(...)
  ranI = true
  sawEpochI = CA._judgeEpoch
  return origScanI(...)
end
regen()
CA.scan = origScanI

check(CA._judgeEpoch > epochI,
  "I5: the regen arm bumped the epoch (still " .. tostring(CA._judgeEpoch) .. ")")
check(ranI, "I6: a scan ran although _scanDeferred was nil before the regen")
check(sawEpochI == CA._judgeEpoch,
  "I7: the scan entered at the bumped epoch (saw " .. tostring(sawEpochI)
  .. ", now " .. tostring(CA._judgeEpoch) .. ")")
check(CA._scanDeferred == nil or CA._scanDeferred == false,
  "I8: the scan cleared the deferred flag (got " .. tostring(CA._scanDeferred) .. ")")
check(CA._judgement(LINK_I) == nil,
  "I9: the pre-bump row no longer serves")

-- I10. THE HEALTHY-CACHE CONTROL: a real reading in this epoch neither
-- invalidates nor scans. Combat ending is no evidence the numbers moved.
COMBAT = false
CA._invalidateJudgements("spec I: control setup")
local vHealthy = CA._totals()
check(type(vHealthy) == "table" and not vHealthy.secret,
  "I10: a real reading exists before the control regen")
check(CA._scanDeferred == nil, "I11: still nothing deferred")
local epochJ = CA._judgeEpoch
local origScanJ = CA.scan
local ranJ = false
CA.scan = function(...) ranJ = true; return origScanJ(...) end
regen()
CA.scan = origScanJ
check(not ranJ, "I12: a healthy cache does not trigger a scan")
check(CA._judgeEpoch == epochJ,
  "I13: a healthy cache does not bump the epoch ("
  .. tostring(CA._judgeEpoch) .. " vs " .. tostring(epochJ) .. ")")

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("touchstone_postcombat_epoch_spec: ok (" .. tostring(checks) .. " checks)")
