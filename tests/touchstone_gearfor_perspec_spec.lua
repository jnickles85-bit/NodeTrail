-- touchstone_gearfor_perspec_spec.lua — the Gear-for pick is remembered
-- PER TALENT SPEC (UI/UX audit §4.4, owner's "worth it later", approved
-- 2026-12-01).
--
-- THE DEFECT THIS CLOSES. ChestAdvisorDB is per-character and held ONE
-- gearFor word. A paladin who picks "Gear for: Holy", then respecs to
-- Retribution, is still judged as Holy — gearForKey() validates the stored
-- word against the CLASS, and buildSpec lets a valid override win over
-- talents — until the player notices and re-picks by hand. That is the K3
-- failure class (another spec's answer served as current) arriving by the
-- calendar instead of by the memo.
--
-- THE FIX. The pick is stored per talent tree: ChestAdvisorDB.gearForBySpec
-- maps the Auto talent pick's registry key (holy / prot / ret / ...) to the
-- word chosen while that tree was the player's spec ("auto" included).
-- gearForKey() reads the CURRENT tree's bucket; a bucket never written
-- reads as Auto, never as a sibling tree's pick. The legacy ChestAdvisorDB
-- .gearFor word is still written on every set (an older build rolling back
-- reads the most recent pick) and is still the read when no talent pick
-- exists. An old save's single pick is seeded into the current tree's
-- bucket at the session's first talent observation, inside the talent
-- event handler — never on a judgement read (judgements write nothing,
-- the healer-weapon spec's section F contract). A save with no bucket
-- table at all reads exactly as it did before this change.
--
-- LEGS.
--   A. set as Holy: the pick lands in the holy bucket AND the legacy word.
--   B. respec to Retribution: gearForKey() is Auto — NO LEAK. (Red today:
--      the shipped read returns "holy".)
--   C. set as Ret, respec back to Holy: each tree's own pick is restored.
--   D. Auto is remembered per tree too: clearing Holy leaves Ret's pick.
--   E. migration: an old save's lone pick is honoured in its own tree,
--      seeded into that tree's bucket, and does not travel. (Red today.)
--   F. no talent read (API absent): the legacy word rules, exactly as
--      before this change.
--   G. buildSpec follows the bucket: weightsKey is the current tree's pick.
--
-- WHAT IS STUBBED: the client's talent reads (C_ClassTalents / C_Traits /
-- C_SpecializationInfo, the same shapes touchstone_talent_role_spec
-- installs), UnitClass / UnitLevel, and _totals. Everything between those
-- inputs and the answer — the pick cache, gearForKey, setGearFor,
-- buildSpec — is the vendored code, called as the picker calls it.
--
-- Run from the repo root:  lua5.1 tests/touchstone_gearfor_perspec_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 34 end end
function UnitName(unit) if unit == "player" then return "Testpaladin" end end

-- ── the pack's own loader ──────────────────────────────────────────────────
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
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
}) do
  loadFile(name)
end

local CA = _G.ChestAdvisor
check(type(CA) == "table", "the advisor loads")
if type(CA) ~= "table" then
  io.stderr:write("cannot continue without the vendored tree\n")
  os.exit(1)
end

local okEnable, enableErr = pcall(CA.Enable)
check(okEnable, "ChestAdvisor.Enable: " .. tostring(enableErr))
if type(CA._totals) == "function" then
  CA._totals = function() return nil end
end

-- ── the modelled client's talent trees (Paladin: Holy / Protection / Ret) ──
local TREES = { "Holy", "Protection", "Retribution" }
local function installTalents(points)
  C_SpecializationInfo = {
    GetSpecialization = function() return 1 end,
    GetSpecializationInfo = function() return 1486, "Paladin", "", 0, "DAMAGER" end,
  }
  C_ClassTalents = {
    GetActiveConfigID = function() return 7 end,
    GetTraitTreeForSpec = function(id) return id == 1486 and 860 or nil end,
  }
  C_Traits = {
    GetConfigInfo = function() return { treeIDs = { 860 } } end,
    GetGroupDisplayInfoByTreeID = function(t)
      local out = {}
      if t ~= 860 then return out end
      for i, n in ipairs(TREES) do
        out[#out + 1] = { groupID = 100 + i, treeID = t, orderIndex = i - 1,
          displayName = n, icon = 0, skillLineID = 0 }
      end
      return out
    end,
    GetGroupCurrencyInfo = function(_, ids)
      local out = {}
      for _, id in ipairs(ids) do
        out[#out + 1] = { traitNodeGroupID = id,
          currencyInfos = { { spent = points[id - 100] } } }
      end
      return out
    end,
  }
  CA._onTalentsChanged("spec")
end
local function uninstallTalents()
  C_SpecializationInfo, C_ClassTalents, C_Traits = nil, nil, nil
  CA._onTalentsChanged("spec")
end
local HOLY, RET = { 25, 0, 0 }, { 0, 0, 25 }

local function bySpec()
  return type(ChestAdvisorDB) == "table" and ChestAdvisorDB.gearForBySpec or nil
end

-- ── A. set as Holy: bucket AND legacy word ─────────────────────────────────
ChestAdvisorDB = {}
installTalents(HOLY)
check(CA.autoTalentPick("PALADIN") and CA.autoTalentPick("PALADIN").entry.key == "holy",
  "A. Auto picks the Holy tree from the stubbed talents")
local okA, errA = CA.setGearFor("holy")
check(okA == true, "A. setGearFor('holy') accepted: " .. tostring(errA))
check(CA.gearForKey() == "holy", "A. the Holy pick reads back (got " .. tostring(CA.gearForKey()) .. ")")
check(type(bySpec()) == "table" and bySpec().holy == "holy",
  "A. the pick is stored in the holy bucket (gearForBySpec.holy)")
check(ChestAdvisorDB.gearFor == "holy",
  "A. the legacy word is kept in sync for a rollback build (got " .. tostring(ChestAdvisorDB.gearFor) .. ")")

-- ── B. respec to Retribution: no leak ──────────────────────────────────────
installTalents(RET)
check(CA.autoTalentPick("PALADIN") and CA.autoTalentPick("PALADIN").entry.key == "ret",
  "B. Auto picks the Retribution tree after the respec")
check(CA.gearForKey() == nil,
  "B. NO LEAK: a Retribution character is not judged by the Holy pick (got "
    .. tostring(CA.gearForKey()) .. ")")

-- ── C. set as Ret, respec back: each tree keeps its own pick ───────────────
local okC, errC = CA.setGearFor("ret")
check(okC == true, "C. setGearFor('ret') accepted: " .. tostring(errC))
check(CA.gearForKey() == "ret", "C. the Ret pick reads back (got " .. tostring(CA.gearForKey()) .. ")")
check(type(bySpec()) == "table" and bySpec().ret == "ret" and bySpec().holy == "holy",
  "C. both buckets hold their own pick")
installTalents(HOLY)
check(CA.gearForKey() == "holy",
  "C. back in Holy talents, the Holy pick is restored without re-picking (got "
    .. tostring(CA.gearForKey()) .. ")")
installTalents(RET)
check(CA.gearForKey() == "ret",
  "C. and the Ret pick is still there on the way back (got " .. tostring(CA.gearForKey()) .. ")")

-- ── D. Auto is remembered per tree ─────────────────────────────────────────
installTalents(HOLY)
local okD = CA.setGearFor(nil)
check(okD == true, "D. setGearFor(nil) (Auto) accepted")
check(CA.gearForKey() == nil, "D. Holy reads Auto after the clear")
check(type(bySpec()) == "table" and bySpec().holy == "auto",
  "D. the Auto choice is stored in the holy bucket, not deleted")
installTalents(RET)
check(CA.gearForKey() == "ret",
  "D. clearing Holy did not touch the Ret pick (got " .. tostring(CA.gearForKey()) .. ")")

-- ── E. Decision 3 (B4-24): legacy gearFor is NOT migrated and NOT read ─────
-- Both doors are closed: observing a talent tree does NOT seed gearForBySpec
-- from a lone ChestAdvisorDB.gearFor word, and gearForStoredWord() returns nil
-- when a talent bucket is known and gearForBySpec is absent.
ChestAdvisorDB = { gearFor = "ret" }
uninstallTalents()
installTalents(RET)
check(CA.gearForKey() == nil,
  "E. with a talent tree observed and no bucket table, legacy gearFor is ignored (got "
    .. tostring(CA.gearForKey()) .. ")")
check(bySpec() == nil,
  "E. _onTalentsChanged does not migrate legacy gearFor into gearForBySpec")
installTalents(HOLY)
check(CA.gearForKey() == nil,
  "E. switching trees still reads Auto when no bucket table exists (got "
    .. tostring(CA.gearForKey()) .. ")")

-- ── F. no talent read: legacy rules, exactly as before ─────────────────────
ChestAdvisorDB = { gearFor = "holy" }
uninstallTalents()
check(CA.gearForKey() == "holy",
  "F. with no talent read, the legacy word decides (got " .. tostring(CA.gearForKey()) .. ")")
local okF, errF = CA.setGearFor("ret")
check(okF == true, "F. setGearFor still works with no talent read: " .. tostring(errF))
check(CA.gearForKey() == "ret" and ChestAdvisorDB.gearFor == "ret",
  "F. the unbucketed set lands on the legacy word (got " .. tostring(CA.gearForKey()) .. ")")

-- ── G. buildSpec follows the bucket ────────────────────────────────────────
ChestAdvisorDB = {}
installTalents(HOLY)
CA.setGearFor("holy")
local specHoly = CA.buildSpec()
check(type(specHoly) == "table" and specHoly.weightsKey == "holy",
  "G. buildSpec as Holy judges with the Holy profile (got "
    .. tostring(type(specHoly) == "table" and specHoly.weightsKey or nil) .. ")")
installTalents(RET)
CA.setGearFor("ret")
local specRet = CA.buildSpec()
check(type(specRet) == "table" and specRet.weightsKey == "ret",
  "G. buildSpec as Ret judges with the Retribution profile (got "
    .. tostring(type(specRet) == "table" and specRet.weightsKey or nil) .. ")")
installTalents(HOLY)
local specBack = CA.buildSpec()
check(type(specBack) == "table" and specBack.weightsKey == "holy",
  "G. buildSpec back in Holy is Holy again — no stale profile (got "
    .. tostring(type(specBack) == "table" and specBack.weightsKey or nil) .. ")")

if failed == 0 then
  print("touchstone_gearfor_perspec_spec: ok")
else
  print(("touchstone_gearfor_perspec_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
