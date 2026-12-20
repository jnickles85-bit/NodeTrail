-- touchstone_healer_wand_dominance_spec.lua — Owner ruling, Dec 20, 2026:
-- a WandDps-only gain must not trigger Healer strict dominance.
--
-- The bug (owner-found in game on v0.4.27): Sizzle Stick vs Greater Magic
-- Wand — identical +2 damage-and-healing lines, the only difference +0.1
-- WandDps (17.5 -> 17.6, from the faster 1.70 vs 1.80 speed) — read
-- "Upgrade — healing +0.1%". WandDps is priced into the healer output
-- scalar (Shoot damage is real output for a leveling priest), but it is
-- not a healing gain, so on its own it cannot cause dominance. A WandDps
-- LOSS still blocks dominance, a healing-word gain still causes it, and a
-- large WandDps gain still upgrades through the normal gate.
--
-- Run from the worktree root:
--   lua5.1 tests/touchstone_healer_wand_dominance_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local MODELS = root .. "/MightiePack/Modules/Models/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function eq(a, b, msg)
  check(a == b, tostring(msg) .. " (expected " .. tostring(b) .. ", got " .. tostring(a) .. ")")
end

local function fmt(v, r)
  return tostring(v) .. " | " .. tostring(r):sub(1, 140)
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
ChestAdvisorDB = { gearFor = "auto", context = "dungeon", role = {}, tooltip = { detail = "full" } }
InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b) return { GetRGB = function() return r, g, b end } end
function GetInventoryItemID() return nil end
function UnitClass(unit) if unit == "player" then return "Warrior", "WARRIOR", 1 end end
function UnitLevel(unit) if unit == "player" then return 60 end end
function UnitName(unit) if unit == "player" then return "Mightie" end end
C_Item = {
  GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_WEAPON", 0, 2, 10 end,
  GetItemInfo = function() return nil end,
  GetItemStats = function() return {} end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function() return nil end }

local TOUCH_FILES = {
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
  "GearAPI.lua",
}
local function loadFile(path, label, pkg)
  local chunk, err = loadfile(path)
  check(chunk ~= nil, "loadfile " .. label .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. label .. ": " .. tostring(e))
end

local pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg
for _, name in ipairs(TOUCH_FILES) do loadFile(TOUCH .. name, name, pkg) end
loadFile(MODELS .. "Healer.lua", "Healer.lua", pkg)
loadFile(MODELS .. "HealerAuthority.lua", "HealerAuthority.lua", pkg)

local HAuth = pkg.Models.HealerAuthority
check(type(HAuth) == "table" and type(HAuth.decide) == "function",
  "HealerAuthority loaded")

local function healerSpec(class, wk, ctx, lv, tree)
  return {
    class = class, weightsKey = wk, context = ctx or "dungeon", level = lv or 60,
    role = "spell", clientRole = "HEALER", profileSource = "talents",
    talentTree = tree or "Holy", recordedRole = "spell",
    order = _G.Verdict.classRoleOrder(class, "spell"),
  }
end

local function healerTotals(bh, crit, regen, manaPool, opts)
  local o = opts or {}
  local lvl = o.level or 60
  return {
    level = lvl,
    pool = manaPool or 5200,
    regenCasting = regen or 35,
    bonusHealing = bh or 320,
    crit = crit or 8,
    haste = o.haste or 0,
    intellect = o.intellect or 260,
    spiritSlope = o.spiritSlope,
    wandDps = o.wandDps,
  }
end

-- ── 1. Acceptance: the owner's pair (leveling priest, ~L20) ─────────────
-- Identical +2 damage-and-healing lines; the ONLY difference is +0.1
-- WandDps from the faster speed. Before the fix: UPGRADE via dominance.
do
  local sp = healerSpec("PRIEST", "holy", "leveling", 20, "Holy")
  local tot = healerTotals(30, 5, 10, 900, { level = 20 })
  local tok, clause, det = HAuth.decide(
    { WandDps = 17.6, WeaponSpeed = 1.70, Healing = 2, SpellDamage = 2 },
    { WandDps = 17.5, WeaponSpeed = 1.80, Healing = 2, SpellDamage = 2 },
    sp, tot, "wand"
  )
  eq(tok, "NOT_UPGRADE",
    "1. WandDps-only +0.1 step is not an upgrade: " .. fmt(tok, clause))
  check(type(det) == "table" and det.healerAuthority.dominance == nil,
    "1. WandDps-only gain does not fire dominance")
  check(type(det) == "table" and det.healerAuthority.state == "neu",
    "1. Pair stays about even")
end

-- ── 2. A healing-word gain alongside still causes dominance ─────────────
do
  local sp = healerSpec("PRIEST", "holy", "dungeon", 60, "Holy")
  local tot = healerTotals(400, 8, 35, 5200)
  local tok, clause, det = HAuth.decide(
    { WandDps = 30.5, WeaponSpeed = 1.8, Armor = 10, Healing = 1 },
    { WandDps = 30.0, WeaponSpeed = 1.5, Armor = 10, Healing = 0 },
    sp, tot, "wand"
  )
  eq(tok, "UPGRADE",
    "2. WandDps gain + Healing gain still upgrades: " .. fmt(tok, clause))
  check(type(det) == "table" and det.healerAuthority.dominance == "upgrade",
    "2. Dominance fires when a healing word gains")
end

-- ── 3. WandDps-only loss: no dominance downgrade either ─────────────────
do
  local sp = healerSpec("PRIEST", "holy", "dungeon", 60, "Holy")
  local tot = healerTotals(400, 8, 35, 5200)
  local tok, clause, det = HAuth.decide(
    { WandDps = 30.0, WeaponSpeed = 1.5, Armor = 10 },
    { WandDps = 30.5, WeaponSpeed = 1.8, Armor = 10 },
    sp, tot, "wand"
  )
  eq(tok, "NOT_UPGRADE",
    "3. WandDps-only loss is not an upgrade: " .. fmt(tok, clause))
  check(type(det) == "table" and det.healerAuthority.dominance == nil,
    "3. WandDps-only loss does not fire dominance downgrade")
  -- The state is the GATE's own call, not dominance: the A2 loss side has
  -- no 0.5% floor (a loss is decisive iff margin < -band), so this small
  -- negative margin reads "neg" through the gate alone.
  check(type(det) == "table" and det.healerAuthority.state == "neg",
    "3. State comes from the gate's loss rule, not dominance")
end

-- ── 4. A large WandDps gain still upgrades through the normal gate ──────
do
  local sp = healerSpec("PRIEST", "holy", "leveling", 40, "Holy")
  local tot = healerTotals(50, 8, 20, 2500, { level = 40 })
  local tok, clause, det = HAuth.decide(
    { WandDps = 30.0, WeaponSpeed = 1.5 },
    { WandDps = 20.0, WeaponSpeed = 1.5 },
    sp, tot, "wand"
  )
  eq(tok, "UPGRADE",
    "4. Wand 20 -> 30 DPS in leveling still upgrades: " .. fmt(tok, clause))
  check(type(det) == "table" and det.healerAuthority.dominance == nil,
    "4. The gate decided it, not dominance")
end

-- ── 5. A WandDps loss still BLOCKS dominance ────────────────────────────
do
  local sp = healerSpec("PRIEST", "holy", "dungeon", 60, "Holy")
  local tot = healerTotals(400, 8, 35, 5200)
  local _, clause, det = HAuth.decide(
    { WandDps = 29.0, WeaponSpeed = 1.5, Healing = 1 },
    { WandDps = 30.0, WeaponSpeed = 1.5, Healing = 0 },
    sp, tot, "wand"
  )
  check(type(det) == "table" and det.healerAuthority.dominance == nil,
    "5. Healing gain + WandDps loss: dominance blocked: " .. fmt(nil, clause))
end

io.stdout:write(string.format("touchstone_healer_wand_dominance_spec: %d checks, %d failures\n", checks, failed))
os.exit(failed == 0 and 0 or 1)
