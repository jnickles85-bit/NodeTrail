-- touchstone_totals_fingerprint_spec.lua — Batch 4 PR 2 (B4-25, Decision 2).
--
-- Covers the full totalsFingerprint / totalsFingerprintsEqual contract AND
-- slope-aware totalsFreshRead via ChestAdvisor._freshTotalsDecorators:
--   1. gearComplete tri-state (true / false / nil distinct; invalid type fails closed)
--   2. auras set semantics (nil vs {} distinct; order-independent; duplicate-invariant;
--      add/remove invalidates; secret/non-string buff fails closed)
--   3. spiritSlopeCasting invalidates when changed, and unchanged calibrated slope
--      via _freshTotalsDecorators preserves totalsProvablyUnchanged == true.
--
-- Run from the repo root:  lua5.1 tests/touchstone_totals_fingerprint_spec.lua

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
ChestAdvisorDB = { gearFor = "auto", context = "raid", role = {} }

InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b) return { GetRGB = function() return r, g, b end } end
C_Timer = nil -- make _invalidateTotals execute synchronously

local BUFFS = {}
local SECRET_BUFF = "SECRETAURA"
local SECRET_ON = false
function issecretvalue(v) return SECRET_ON and v == SECRET_BUFF end
function UnitBuff(unit, i)
  if unit ~= "player" then return nil end
  return BUFFS[i]
end
function UnitClass(unit) if unit == "player" then return "Priest", "PRIEST", 5 end end
function UnitLevel(unit) if unit == "player" then return 60 end end
function UnitName(unit) if unit == "player" then return "Fixturehealer" end end
function UnitStat() return 100, 100, 0, 0 end
function UnitPowerMax() return 4000 end
function UnitManaMax() return 4000 end
function GetManaRegen() return 10, 5 end
function GetSpellCritChance() return 10 end
function GetCritChance() return 5 end
function GetRangedCritChance() return 5 end
function GetSpellBonusHealing() return 200 end
function GetSpellBonusDamage() return 50 end
function GetInventoryItemLink() return nil end
function GetInventoryItemID() return nil end
C_Item = {
  GetItemInfoInstant = function(id) return id, "Item", nil, "INVTYPE_CHEST", 0, 14, 4 end,
  GetItemInfo = function() return nil end,
  GetItemStats = function() return {} end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function() return nil end }

local pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg
for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua", "ChestAdvisor/Arbitration.lua",
  "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua",
}) do
  local chunk, err = loadfile(TOUCH .. name)
  check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
  if chunk then
    local ok, e = pcall(chunk, "MightiePack", pkg)
    check(ok, "load " .. name .. ": " .. tostring(e))
  end
end

local CA = _G.ChestAdvisor
check(type(CA) == "table" and type(CA._invalidateTotals) == "function",
  "ChestAdvisor loaded with _invalidateTotals")

-- Disable real rescan side effects during fingerprint checks.
CA.scan = function() return {} end

-- Helper: capture a real baseline from readTotals() via _totals().
local function captureBase(mutate)
  CA._judgeEpoch = (CA._judgeEpoch or 0) + 1
  CA._totalsCache = nil
  local t = CA._totals()
  check(type(t) == "table" and not t.secret, "baseline readTotals succeeded")
  if type(mutate) == "function" then
    mutate(t)
  elseif type(mutate) == "table" then
    for k, v in pairs(mutate) do t[k] = v end
  end
  CA._totalsCache = { epoch = CA._judgeEpoch, value = t }
  return CA._judgeEpoch, t
end

-- Returns true if _invalidateTotals did NOT bump the epoch (i.e. totalsProvablyUnchanged == true).
local function unchangedAfter(why)
  local before = CA._judgeEpoch
  CA._invalidateTotals(why or "UNIT_AURA")
  return CA._judgeEpoch == before
end

-- ── 1. gearComplete tri-state ──────────────────────────────────────────────
BUFFS = {}
captureBase()
check(unchangedAfter() == true, "1a. identical read with gearComplete=true stays unchanged")

captureBase({ gearComplete = false })
check(unchangedAfter() == false, "1b. gearComplete false vs true invalidates")

captureBase(function(t) t.gearComplete = nil end)
check(unchangedAfter() == false, "1c. gearComplete nil vs true invalidates")

captureBase({ gearComplete = "yes" })
check(unchangedAfter() == false, "1d. invalid gearComplete type fails closed")

-- ── 2. auras set semantics ─────────────────────────────────────────────────
BUFFS = { "Blessing of Wisdom", "Inner Fire" }
captureBase()
check(unchangedAfter() == true, "2a. identical aura list stays unchanged")

-- Reordering invariance.
BUFFS = { "Inner Fire", "Blessing of Wisdom" }
check(unchangedAfter() == true, "2b. reordered aura list stays unchanged")

-- Duplicate invariance.
BUFFS = { "Inner Fire", "Blessing of Wisdom", "Inner Fire" }
check(unchangedAfter() == true, "2c. duplicate aura name stays unchanged")

-- Added aura invalidates.
BUFFS = { "Inner Fire", "Blessing of Wisdom", "Fortitude" }
check(unchangedAfter() == false, "2d. added aura invalidates")

-- Removed aura invalidates.
BUFFS = { "Inner Fire" }
captureBase()
BUFFS = {}
check(unchangedAfter() == false, "2e. removed aura invalidates")

-- nil vs {} distinction.
BUFFS = {}
captureBase(function(t) t.auras = nil end)
check(unchangedAfter() == false, "2f. auras nil vs {} invalidates")

-- Non-string / non-numeric key in base auras fails closed.
BUFFS = { "Inner Fire" }
captureBase({ auras = { 123 } })
check(unchangedAfter() == false, "2g. non-string aura fails closed")

captureBase({ auras = { badkey = "Inner Fire" } })
check(unchangedAfter() == false, "2h. non-numeric aura key fails closed")

-- Secret buff name in base auras fails closed.
SECRET_ON = true
captureBase({ auras = { SECRET_BUFF } })
check(unchangedAfter() == false, "2i. secret aura in base fails closed")

-- Secret buff name returned live from UnitBuff fails closed.
SECRET_ON = false
BUFFS = { "Inner Fire" }
captureBase()
SECRET_ON = true
BUFFS = { SECRET_BUFF }
check(unchangedAfter() == false, "2j. secret aura from live UnitBuff fails closed")
SECRET_ON = false

-- ── 3. spiritSlopeCasting + _freshTotalsDecorators ─────────────────────────
BUFFS = { "Inner Fire" }
local liveSlope = 0.25
CA._freshTotalsDecorators = {
  function(t)
    t.spiritSlopeCasting = liveSlope
  end,
}

captureBase({ spiritSlopeCasting = 0.25 })
check(unchangedAfter() == true,
  "3a. unchanged calibrated spiritSlopeCasting via _freshTotalsDecorators preserves unchanged")

liveSlope = 0.30
check(unchangedAfter() == false,
  "3b. changed spiritSlopeCasting invalidates")

CA._freshTotalsDecorators = nil
captureBase({ spiritSlopeCasting = 0.30 })
check(unchangedAfter() == false,
  "3c. missing decorator drops spiritSlopeCasting and invalidates")

-- ── 4. B4-H-07: throwing decorator & secret numeric/scalar screening ───────
-- 4a. A throwing decorator fails closed even when undecorated base and fresh
--     totals match, and clears totalsProof so a subsequent fallback read
--     against totalsProof (no matching _totalsCache) also returns false.
BUFFS = { "Inner Fire" }
CA._freshTotalsDecorators = nil
captureBase()
check(unchangedAfter() == true, "4a0. establish matching totalsProof before throwing decorator")

CA._freshTotalsDecorators = {
  function() error("decorator boom") end,
}
check(unchangedAfter() == false,
  "4a. throwing decorator returns false even when base and fresh totals match")

-- Remove the throwing decorator with no matching _totalsCache: if totalsProof
-- had not been cleared, this call would compare against the stale proof and
-- return true instead of failing closed and rebuilding proof.
CA._freshTotalsDecorators = nil
CA._totalsCache = nil
check(unchangedAfter() == false,
  "4b. throwing decorator cleared totalsProof (fallback read returns false)")
check(unchangedAfter() == true,
  "4c. subsequent read after proof rebuild returns true")

-- 4d-4e. Secret values in t.stats and TOTALS_SCALARS (spiritSlopeCasting)
--        must cause totalsFingerprint to return nil and
--        totalsProvablyUnchanged to return false, even when both base and
--        fresh carry the same numeric sentinel.
local SECRET_NUM = 1337.5
local SECRET_EQ_TABLE = setmetatable({}, {
  __eq = function() error("secret __eq must not be invoked") end,
})
local origIsSecret = issecretvalue
issecretvalue = function(v)
  if v == SECRET_NUM or v == SECRET_EQ_TABLE then return true end
  return origIsSecret(v)
end

BUFFS = { "Inner Fire" }
CA._freshTotalsDecorators = {
  function(t) t.stats.Intellect = SECRET_NUM end,
}
captureBase(function(t) t.stats.Intellect = SECRET_NUM end)
check(unchangedAfter() == false,
  "4d. secret numeric value in t.stats fails closed")

CA._freshTotalsDecorators = {
  function(t) t.spiritSlopeCasting = SECRET_NUM end,
}
captureBase({ spiritSlopeCasting = SECRET_NUM })
check(unchangedAfter() == false,
  "4e. secret numeric value in TOTALS_SCALARS (spiritSlopeCasting) fails closed")

CA._freshTotalsDecorators = {
  function(t) t.spiritSlopeCasting = SECRET_EQ_TABLE end,
}
captureBase({ spiritSlopeCasting = SECRET_EQ_TABLE })
local okEq, resEq = pcall(unchangedAfter)
check(okEq and resEq == false,
  "4f. secret table with throwing __eq in TOTALS_SCALARS fails closed without raising")

CA._freshTotalsDecorators = nil
issecretvalue = origIsSecret

print(("touchstone_totals_fingerprint_spec: %d checks, %d failed"):format(checks, failed))
if failed > 0 then os.exit(1) end
