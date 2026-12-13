-- tests/touchstone_batch1_advisor_totals_spec.lua — PR 1, the ChestAdvisor seam.
--
-- WHY THIS IS ITS OWN FILE. The engine spec (`touchstone_batch1_engine_fixes_spec.lua`)
-- drives the vendored files on a BARE VM: Constants/Weights/StatOrders/Verdict/
-- Arbitration/patch-lane Lua, no client. `readTotals` is the point where the
-- advisor reads the CLIENT, so proving it needs the installed fake client
-- (`tests/support/wowclient.lua`) and the real pack load — a different world from
-- the bare VM, and one Lua VM can only be one of them. Same rule as
-- `touchstone_class_spell_spec.lua`, which splits its class legs into child
-- processes for the same reason.
--
-- WHAT IT PINS (behaviour, through the shipped `ChestAdvisor._totals()`):
--   A. The snapshot carries the MELEE and RANGED crit percentages read from
--      GetCritChance / GetRangedCritChance, next to the spell crit in `totals.crit`.
--      Before PR 1 the advisor read only GetSpellCritChance, so every physical
--      spec's Crit pool was unmeasurable (Verdict.poolFromTotals could not find
--      a number to divide a Crit loss by) and a Crit loss under an uncapped #1
--      tier was never fenced.
--   B. Both reads go through the same `numOf` secret screen as every sibling
--      read: a secret melee crit fails the WHOLE snapshot closed rather than
--      being cached as a healthy number.
--   C. A client that does not answer GetRangedCritChance leaves `rangedCrit`
--      absent — the module does not invent a value.
--
-- Run from the repo root:  lua5.1 tests/touchstone_batch1_advisor_totals_spec.lua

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
ChestAdvisorDB = { gearFor = "fury", context = "raid", role = {} }
local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

local player = { className = "Warrior", token = "WARRIOR", id = 1, level = 60, name = "Testfury" }

function UnitClass(unit)
  if unit ~= "player" then return nil end
  if player.token == nil then return player.className or nil end
  return player.className, player.token, player.id
end
function UnitLevel(unit) if unit == "player" then return player.level end end
function UnitName(unit) if unit == "player" then return player.name end end
function GetInventoryItemLink() return nil end
function InCombatLockdown() return false end
function UnitStat(unit, i)
  local v = ({ 320, 180, 400, 45, 60 })[i]
  if v == nil then return nil end
  return v, v, 0, 0
end
function UnitPowerMax(unit, kind, unmodified) return 0 end
function GetManaRegen() return 12.0, 4.0 end
function GetSpellBonusHealing() return 0 end
function UnitSpellHaste(unit) return 0 end
function UnitArmor(unit) return 9000, 9000 end
function UnitAttackPower(unit) return 1500, 0, 0 end
function UnitDamage(unit) return 120, 260 end
function UnitAttackSpeed(unit) return 2.6 end
_G.Enum = { PowerType = { Mana = 0 } }
_G.C_PaperDollInfo = { GetArmorEffectiveness = function(armor, level) return 0.05 end }

-- The three crit reads PR 1 is about. Each is individually assignable so a leg
-- can watch one of them move without touching the other two.
local critReads = { spell = 6.38, melee = 22.0, ranged = 18.0, secretMelee = false }
function GetSpellCritChance() return critReads.spell end
function GetCritChance() return critReads.melee end
function GetRangedCritChance() return critReads.ranged end
_G.issecretvalue = function(v) return critReads.secretMelee and v == critReads.melee end

local function loadPath(path, label)
  local chunk, err = loadfile(path)
  check(chunk ~= nil, "loadfile " .. label .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. label .. ": " .. tostring(e))
end
for _, name in ipairs({ "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua", "ChestAdvisor/Marks.lua" }) do
  loadPath(TOUCH .. name, name)
end
loadPath(TOUCH .. "ChestAdvisor/Verdict.lua", "Verdict.lua")
loadPath(TOUCH .. "ChestAdvisor/StatOrders.lua", "StatOrders.lua")
loadPath(TOUCH .. "ChestAdvisor/Arbitration.lua", "Arbitration.lua")
loadPath(TOUCH .. "ChestAdvisor/ChestAdvisor.lua", "ChestAdvisor.lua")

local CA = _G.ChestAdvisor
if type(CA) ~= "table" then
  io.stderr:write("FAIL: the vendored tree did not load\n")
  os.exit(1)
end
pcall(CA.Enable)
check(type(CA._totals) == "function", "setup: ChestAdvisor._totals is the shipped read edge")

local function freshTotals()
  CA._totalsCache, CA._totalsWhy = nil, nil
  return CA._totals()
end

-- ── A. both physical crit reads land on the snapshot ─────────────────────────
do
  critReads.melee, critReads.ranged, critReads.spell = 22.0, 18.0, 6.38
  local totals, why = freshTotals()
  print(("A. totals=%s why=%s meleeCrit=%s rangedCrit=%s crit=%s"):format(
    type(totals), tostring(why),
    tostring(type(totals) == "table" and totals.meleeCrit),
    tostring(type(totals) == "table" and totals.rangedCrit),
    tostring(type(totals) == "table" and totals.crit)))
  check(type(totals) == "table", "A1. the shipped totals read answers a table (why " .. tostring(why) .. ")")
  check(type(totals) == "table" and totals.meleeCrit == 22.0,
    "A2. totals.meleeCrit is the client's melee crit (got "
      .. tostring(type(totals) == "table" and totals.meleeCrit) .. ")")
  check(type(totals) == "table" and totals.rangedCrit == 18.0,
    "A3. totals.rangedCrit is the client's ranged crit (got "
      .. tostring(type(totals) == "table" and totals.rangedCrit) .. ")")
  check(type(totals) == "table" and totals.crit == 6.38,
    "A4. totals.crit stays the SPELL crit, unmixed with the physical reads (got "
      .. tostring(type(totals) == "table" and totals.crit) .. ")")
end

-- ── B. a secret physical crit fails the whole snapshot closed ────────────────
do
  critReads.melee, critReads.ranged, critReads.spell = 22.0, 18.0, 6.38
  critReads.secretMelee = true
  local totals, why = freshTotals()
  critReads.secretMelee = false
  print(("B. totals=%s why=%s"):format(type(totals), tostring(why)))
  check(type(totals) == "table" and totals.secret == true,
    "B1. a secret melee crit marks the snapshot secret (got " .. tostring(type(totals) == "table" and totals.secret) .. ")")
  check(type(why) == "string" and why:lower():find("secret", 1, true) ~= nil,
    "B2. and the read explains itself (got " .. tostring(why) .. ")")
  check(type(totals) ~= "table" or totals.meleeCrit == nil,
    "B3. the secret value itself never lands on the snapshot")
end

-- ── C. an absent ranged read stays absent ────────────────────────────────────
do
  critReads.melee, critReads.ranged, critReads.spell = 22.0, 18.0, 6.38
  local saved = GetRangedCritChance
  GetRangedCritChance = nil
  local totals, why = freshTotals()
  GetRangedCritChance = saved
  print(("C. totals=%s why=%s rangedCrit=%s"):format(type(totals), tostring(why),
    tostring(type(totals) == "table" and totals.rangedCrit)))
  check(type(totals) == "table" and totals.rangedCrit == nil,
    "C1. no ranged reader leaves rangedCrit absent, never invented (got "
      .. tostring(type(totals) == "table" and totals.rangedCrit) .. ")")
  check(type(totals) == "table" and totals.meleeCrit == 22.0,
    "C2. and the melee read still lands")
end

if failed == 0 then
  print(string.format("touchstone_batch1_advisor_totals_spec: %d check(s), 0 failed", checks))
  print("touchstone_batch1_advisor_totals_spec: ok")
else
  print(string.format("touchstone_batch1_advisor_totals_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
