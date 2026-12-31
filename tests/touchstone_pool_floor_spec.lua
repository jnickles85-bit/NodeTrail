-- touchstone_pool_floor_spec.lua — the POOL FLOOR (Jeremy, Dec 5,
-- 2026, adopted with three amendments after the grid work; build
-- OK'd 13:40 ET, shipped as v0.3.55-beta from the branch).
--
-- THE DEFECT. A pool share is only as honest as the snapshot behind
-- it. The owner's weapon swap (Stone Hammer -> Wolfsbane) moved his
-- Healing pool 62 -> 32 without changing any item being judged, and
-- verdicts flipped on arithmetic alone: Silkstream Cuffs, an Upgrade
-- in the hammer state, fell to Trade-off/Downgrade in the Wolfsbane
-- state because the same -2 Healing loss doubled its pool share.
--
-- THE RULE. Every pool the verdicts measure against is floored per
-- word at the best pool this character has been SEEN carrying for
-- the spec in force: pool = max(live, floor). Floors are
-- SELF-OBSERVED (learned only from unbuffed totals snapshots — no
-- per-level table exists and inventing one would break the
-- no-unsourced-numbers doctrine), keyed character -> spec -> level
-- -> word (Amendment 1: a Retribution best must never floor a Holy
-- judgement), warmed up across a level-up by inheriting the previous
-- level's table until the new level's own reads replace entries per
-- word (Amendment 2), and DISCLOSED when one decides a verdict
-- (Amendment 3): the Shift/Full detail line names it, "Healing pool:
-- 62 (your best at 39), live 32."
--
-- THE GRID RECEIPT. Against the .54 tree, the 82,656-case corpus in
-- both pool modes: floors learned from the standard state (live ==
-- best) reproduce the .54 verdicts exactly, and swapped pools with
-- those floors restore the standard verdicts 82,656/82,656.
--
-- WHAT THIS PINS:
--   1. Silkstream two-state WITH LEARNING: the hammer-state unbuffed
--      snapshot teaches Healing 62 at 39/Holy; Silkstream judged on
--      Wolfsbane live totals then reads UPGRADE in Dungeon, the
--      detail's poolFloor names Healing, and the rendered tooltip
--      line says "Healing pool: 62 (your best at 39), live 32."
--      A BUFFED snapshot teaches nothing (the 999 test).
--   2. The Zweihander second pin: Wolfsbane live totals + the
--      learned floor -> Dungeon TRADE_OFF, the reverse tier's
--      demotion naming Spirit, the attribution naming Healing.
--      (The .53 hammer-state pin stands in the reverse-tier spec.)
--   3. Per-spec keying: a Ret floor carrying Stamina 150 on the same
--      character does NOT touch a Holy judgement — the Holy
--      Leveling pair {+1 Healing vs -13 Stamina} stays NOT_UPGRADE
--      at Holy's own Stamina floor (117 -> the loss is 11.11%).
--   4. Warm-up: a fresh level inheriting L34's {Healing 36} — the
--      +7 Intellect Silkstream variant (gain share 5.74% vs floored
--      loss share 5.56%) reads UPGRADE on the inherited floor alone,
--      and a Wolfsbane-state snapshot at the new level (Healing 32)
--      does NOT lower the inherited floor (stays 36).
--   5. Probe/reset: the floor table renders for the fixture
--      character, and the per-spec reset clears only that profile.
--
-- Run from the repo root:  lua5.1 tests/touchstone_pool_floor_spec.lua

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
ChestAdvisorDB = { gearFor = "holy", context = "dungeon", role = {} }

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
function UnitLevel(unit) if unit == "player" then return 39 end end
function UnitName(unit) if unit == "player" then return "Fixturechar" end end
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

for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua", "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua",
}) do
  loadFile(name)
end

local CA, V = _G.ChestAdvisor, _G.Verdict
check(type(CA) == "table", "the vendored tree loads (ChestAdvisor)")
check(type(V) == "table", "the vendored tree loads (Verdict)")
if type(CA) ~= "table" or type(V) ~= "table" then
  io.stderr:write("cannot continue without the vendored tree\n")
  os.exit(1)
end
local okEnable, enableErr = pcall(CA.Enable)
check(okEnable, "ChestAdvisor.Enable: " .. tostring(enableErr))
check(type(V.poolFloorProvider) == "function",
  "the advisor registered the pool-floor provider on the comparator")
check(type(CA._learnPoolFloors) == "function"
    and type(CA._poolFloorEntries) == "function"
    and type(CA._poolFloorLines) == "function"
    and type(CA._resetPoolFloors) == "function",
  "the floor surface is published (learn / entries / lines / reset)")

-- The owner's two live snapshots at 39 (the Dec 5 trace), in totals
-- shape: stats carry the primaries, the bonus reads carry the pools.
local HAMMER_TOTALS = {
  bonusHealing = 62, bonusDamage = 54, level = 39,
  stats = { Intellect = 123, Spirit = 105, Stamina = 117 },
}
local WOLF_TOTALS = {
  bonusHealing = 32, bonusDamage = 24, level = 39,
  stats = { Intellect = 122, Spirit = 97, Stamina = 115 },
}

local holy = CA.buildSpec()
check(type(holy) == "table" and holy.weightsKey == "holy"
    and holy.class == "PALADIN",
  "buildSpec resolves the Holy spec (got "
    .. tostring(type(holy) == "table" and holy.weightsKey or holy) .. ")")
holy.context = "dungeon"

-- ════════════════════════════════════════════════════════════════════
-- 1. SILKSTREAM TWO-STATE, WITH LEARNING.
-- ════════════════════════════════════════════════════════════════════
CA._learnPoolFloors(HAMMER_TOTALS, holy)
local e39 = CA._poolFloorEntries("PALADIN", "holy", 39)
check(type(e39) == "table" and type(e39.Healing) == "table"
    and e39.Healing.value == 62 and e39.Healing.level == 39,
  "1: the hammer-state snapshot teaches Healing 62 at 39/Holy")
check(type(e39) == "table" and e39.Intellect ~= nil
    and e39.Intellect.value == 123 and e39.Stamina ~= nil
    and e39.Stamina.value == 117,
  "1: the primaries learn alongside (Intellect 123, Stamina 117)")

-- A buffed snapshot teaches nothing, however large it reads.
CA._learnPoolFloors({
  buffed = true, bonusHealing = 999, bonusDamage = 999, level = 39,
  stats = { Intellect = 999, Spirit = 999, Stamina = 999 },
}, holy)
local e39b = CA._poolFloorEntries("PALADIN", "holy", 39)
check(type(e39b) == "table" and e39b.Healing.value == 62
    and e39b.Intellect.value == 123,
  "1: a buffed snapshot teaches nothing (the 999 read is refused)")

CA._totals = function()
  local t = {}
  for k, v in pairs(WOLF_TOTALS) do t[k] = v end
  t.stats = {}
  for k, v in pairs(WOLF_TOTALS.stats) do t.stats[k] = v end
  return t
end

check(type(CA._judgeQuestReward) == "function", "1: the quest judge is published")
if type(CA._judgeQuestReward) == "function" then
  local v, reason, row = CA._judgeQuestReward(
    SILK, "INVTYPE_WRIST", 9501, holy, { [9] = ELDERS }, holy, nil, nil)
  print(("1. Silkstream on Wolfsbane totals, floor learned: %s — %s")
    :format(tostring(v), tostring(reason)))
  check(v == "UPGRADE",
    "1: Silkstream reads UPGRADE on the floored pool (got " .. tostring(v) .. ")")
  check(type(row) == "table" and type(row.poolFloor) == "table"
      and row.poolFloor[1] ~= nil and row.poolFloor[1].word == "Healing"
      and row.poolFloor[1].floor == 62 and row.poolFloor[1].live == 32
      and row.poolFloor[1].level == 39,
    "1: the row's attribution names Healing (62 best at 39, live 32)")
  ChestAdvisorDB.tooltip = { detail = "full" }
  local lines = CA.tooltipLines(row)
  local found = false
  if type(lines) == "table" then
    for _, l in ipairs(lines) do
      if type(l) == "table" and type(l.text) == "string"
        and l.text:find("Healing pool: 62 (your best at 39), live 32.", 1, true) then
        found = true
      end
    end
  end
  check(found, "1: the tooltip detail line reads "
    .. "\"Healing pool: 62 (your best at 39), live 32.\"")
  ChestAdvisorDB.tooltip = nil
end

-- ════════════════════════════════════════════════════════════════════
-- 2. THE ZWEIHANDER SECOND PIN (Wolfsbane totals + the learned floor).
-- ════════════════════════════════════════════════════════════════════
local ZWEI = { "Polished ZweiHander of Healing", "Two-Hand  Sword",
  "37 - 57 Damage  Speed 3.60", "(13.1 damage per second)", "+9 Intellect",
  "Equip: Increases healing done by up to 34 and damage done by up to 11"
    .. " for all magical spells and effects" }
local HAMMER = { "Stone Hammer of the Elder", "One-Hand  Mace",
  "40 - 75 Damage  Speed 2.90", "(19.8 damage per second)", "+11 Intellect",
  "+8 Spirit",
  "Equip: Increases damage and healing done by magical spells and effects"
    .. " by up to 30" }
do
  local totals = {}
  for k, v in pairs(WOLF_TOTALS) do totals[k] = v end
  totals.stats = {}
  for k, v in pairs(WOLF_TOTALS.stats) do totals.stats[k] = v end
  local v, r, d = V.compareWeapon(ZWEI, HAMMER, true, holy, true, nil, nil, totals)
  print(("2. Zweihander on Wolfsbane totals, floor learned: %s — %s")
    :format(tostring(v), tostring(r)))
  check(v == "TRADE_OFF",
    "2: the Zweihander demotes to TRADE_OFF on the floored pool (got "
      .. tostring(v) .. ")")
  check(type(r) == "string" and r:find("doesn't outweigh", 1, true) ~= nil
      and r:find("Spirit", 1, true) ~= nil,
    "2: the demotion names the loss that beat the gain (Spirit)")
  check(type(d) == "table" and type(d.reverseTiered) == "table",
    "2: the detail records the reverse tier's demotion")
  check(type(d) == "table" and type(d.poolFloor) == "table"
      and d.poolFloor[1] ~= nil and d.poolFloor[1].word == "Healing"
      and d.poolFloor[1].floor == 62 and d.poolFloor[1].live == 32,
    "2: the attribution names Healing")
end

-- ════════════════════════════════════════════════════════════════════
-- 3. PER-SPEC KEYING: a Ret best never floors a Holy judgement.
-- ════════════════════════════════════════════════════════════════════
do
  local ret = { class = "PALADIN", weightsKey = "ret", level = 39,
    context = "leveling" }
  CA._learnPoolFloors({
    bonusHealing = 12, bonusDamage = 8, level = 39,
    stats = { Intellect = 90, Spirit = 60, Stamina = 150 },
  }, ret)
  local er = CA._poolFloorEntries("PALADIN", "ret", 39)
  check(type(er) == "table" and er.Stamina ~= nil and er.Stamina.value == 150,
    "3: the Ret floor learns its own Stamina 150")
  local holyLev = { class = "PALADIN", weightsKey = "holy", level = 39,
    context = "leveling" }
  local pool = V.poolFromTotals({
    bonusHealing = 62, bonusDamage = 54, level = 39,
    stats = { Intellect = 123, Spirit = 105, Stamina = 117 },
  }, holyLev)
  check(type(pool) == "table" and pool.Stamina == 117,
    "3: the Holy pool floors Stamina at Holy's own 117, not Ret's 150 (got "
      .. tostring(type(pool) == "table" and pool.Stamina or pool) .. ")")
  local holyDg = { class = "PALADIN", weightsKey = "holy", level = 39,
    context = "dungeon" }
  local v = V.orderVerdict({ Healing = 51, Stamina = 30 },
    { Healing = 50, Stamina = 43 }, holyDg, nil, V.profileFor(holyDg),
    nil, pool)
  check(v == "NOT_UPGRADE",
    "3: the +1 Healing / -13 Stamina pair stays NOT_UPGRADE at 11.11% "
      .. "(got " .. tostring(v) .. ")")
end

-- ════════════════════════════════════════════════════════════════════
-- 4. WARM-UP: inheritance across the level-up, and no lowering.
-- ════════════════════════════════════════════════════════════════════
do
  local holy34 = { class = "PALADIN", weightsKey = "holy", level = 34,
    context = "dungeon" }
  CA._learnPoolFloors({
    bonusHealing = 36, bonusDamage = 20, level = 34,
    stats = { Intellect = 110, Spirit = 95, Stamina = 108 },
  }, holy34)
  local e35 = CA._poolFloorEntries("PALADIN", "holy", 35)
  check(type(e35) == "table" and e35.Healing ~= nil
      and e35.Healing.value == 36 and e35.Healing.level == 34,
    "4: level 35 inherits L34's Healing 36, learned at 34")

  local holy35 = { class = "PALADIN", weightsKey = "holy", level = 35,
    context = "dungeon" }
  local wolf35 = {
    bonusHealing = 32, bonusDamage = 24, level = 35,
    stats = { Intellect = 122, Spirit = 97, Stamina = 115 },
  }
  local pool = V.poolFromTotals(wolf35, holy35)
  check(type(pool) == "table" and pool.Healing == 36,
    "4: the Wolfsbane read at 35 floors Healing to the inherited 36 (got "
      .. tostring(type(pool) == "table" and pool.Healing or pool) .. ")")
  local SILK7 = { Armor = 22, Stamina = 4, Intellect = 7, Spirit = 4 }
  local ELD = { Armor = 19, Stamina = 4, Spirit = 2, SpellPower = 2 }
  local vf = V.orderVerdict(SILK7, ELD, holy35, nil, V.profileFor(holy35),
    nil, pool)
  check(vf == "UPGRADE",
    "4: the +7 Intellect variant converts on the inherited floor alone "
      .. "(5.74% beats 5.56%) — UPGRADE (got " .. tostring(vf) .. ")")
  local livePool = { Intellect = 122, Spirit = 97, Stamina = 115,
    Healing = 32, SpellDamage = 24 }
  local vl = V.orderVerdict(SILK7, ELD, holy35, nil, V.profileFor(holy35),
    nil, livePool)
  check(vl ~= "UPGRADE",
    "4: control — the same pair on the live pool does not convert (got "
      .. tostring(vl) .. ")")

  CA._learnPoolFloors(wolf35, holy35)
  local e35b = CA._poolFloorEntries("PALADIN", "holy", 35)
  check(type(e35b) == "table" and e35b.Healing ~= nil
      and e35b.Healing.value == 36 and e35b.Healing.level == 34,
    "4: the Wolfsbane-state snapshot does not lower the inherited floor "
      .. "(Healing stays 36, learned at 34)")
  check(type(e35b) == "table" and e35b.Intellect ~= nil
      and e35b.Intellect.value == 122 and e35b.Intellect.level == 35,
    "4: a word the new level beats still replaces (Intellect 122 at 35)")
end

-- ════════════════════════════════════════════════════════════════════
-- 5. PROBE / RESET: the table renders; the reset is per-spec.
-- ════════════════════════════════════════════════════════════════════
do
  local lines = CA._poolFloorLines()
  local joined = type(lines) == "table" and table.concat(lines, "\n") or ""
  check(joined:find("PALADIN:holy", 1, true) ~= nil
      and joined:find("Healing 62 (at 39)", 1, true) ~= nil,
    "5: the Probe table renders the learned floors")
  check(joined:find("PALADIN:ret", 1, true) ~= nil,
    "5: the Ret table renders alongside")
  local msg = CA._resetPoolFloors("ret")
  check(type(msg) == "table" and (msg[1] or ""):find("PALADIN:ret", 1, true) ~= nil,
    "5: the reset names the profile it cleared")
  check(CA._poolFloorEntries("PALADIN", "ret", 39) == nil,
    "5: the Ret floors are gone after the reset")
  local eh = CA._poolFloorEntries("PALADIN", "holy", 39)
  check(type(eh) == "table" and eh.Healing ~= nil and eh.Healing.value == 62,
    "5: the Holy floors survive the Ret reset")
  local msg2 = CA._resetPoolFloors("ret")
  check(type(msg2) == "table"
      and (msg2[1] or ""):find("nothing learned", 1, true) ~= nil,
    "5: a second reset reports nothing to clear")
end

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: the pool floor learns per spec from "
  .. "unbuffed snapshots, warms up across a level-up without ever "
  .. "lowering, floors the pools the verdicts measure against, names "
  .. "itself when it decides, and resets per spec"):format(checks))
