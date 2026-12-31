-- touchstone_net_sized_text_spec.lua — the sized trade-off segment
-- speaks NET (Jeremy's ruling, Dec 4, 2026, 22:31 ET: "Yes to the +34
-- net fix as its own PR").
--
-- THE DEFECT. The Polished Zweihander of Healing line on the owner's
-- own Holy Paladin read "+34 Healing Power" in its summary segment and
-- "the 4 Healing you'd gain" in its gain-fence clause — two numbers
-- for one fact, in one line. The verdict maths (orderVerdict) folds
-- the equipped Stone Hammer's +30 Spell Power into Healing before it
-- judges, so the gain it weighed was 34 − 30 = +4, and the fence
-- clause printed that. The sized segment (Verdict.sizedTradeOffText,
-- substituted by the healer weapon seam's keepWithCause) read the
-- UNFOLDED healer view — Holy ranks "Healing Power" and never names
-- Spell Power, so the view showed candidate Healing 34 against
-- equipped Healing 0 and printed the candidate's gross word.
--
-- THE FIX. sizedTradeOffText differences FOLDED copies of its two
-- tables whenever the profile reads Spell Power as Healing — the same
-- predicate (Verdict.healingAbsorbsSpellPower) and the same fold
-- orderVerdict applies. Text only: the fold copies, the tables the
-- model ranked on are untouched, no ranking or verdict moves, and a
-- list that ranks Spell Power itself never folds, here or there.
--
-- WHAT THIS PINS.
--   A. THE OWNER'S FULL LINE, through Verdict.compareWeapon on his
--      pair (Zweihander vs Stone Hammer of the Elder, Holy talents,
--      Leveling, level 39, his pools: Int 123, Spirit 105, Healing 62,
--      spell damage 54) with the model's spirit slope unmeasured, so
--      the seam keeps the pair and substitutes the sized segment —
--      the line his Dec 4 screenshot showed, with +4 for +34 and
--      every other byte unchanged, verdict still TRADE_OFF.
--   B. THE SEGMENT ITSELF, through Verdict.sizedTradeOffText on
--      healer-view tables: B1 the owner's stat tables (+4, not +34);
--      B2 the candidate-side fold (a +30 Spell Power candidate against
--      +20 Healing worn is a +10 gain, not a −20 loss standing alone);
--      B3 no Spell Power on either side — the text is the pre-fix
--      bytes; B4 a profile that ranks Spell Power itself keeps the
--      word where the page put it (no fold).
--   C. NO MUTATION: the fold copies, so the caller's tables keep
--      their Spell Power and their Healing after the call.
--
-- Fails-first: on the pre-fix Verdict.lua, A, B1 and B2 fail in the
-- reported shape (+34 printed for a +4 gain); B3, B4 and C pass on
-- both, as they must — they pin what the fix may not change.
-- TS_VERDICT_SRC points the spec at another Verdict.lua copy.
--
-- Run from the repo root:  lua5.1 tests/touchstone_net_sized_text_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local VERDICT_SRC = os.getenv("TS_VERDICT_SRC") or (TOUCH .. "ChestAdvisor/Verdict.lua")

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
ChestAdvisorDB = { gearFor = "holy", context = "leveling", role = {} }
local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

-- Use PRIEST.holy (PR #401 preserves Spirit on Holy Priest leveling; Maxroll
-- PALADIN.holy leveling omits Spirit) so the keepWithCause spirit-slope decline
-- path and net +4 Healing Power fold stay 100% live and non-vacuous.
function UnitClass(unit) if unit == "player" then return "Priest", "PRIEST", 5 end end
function UnitLevel(unit) if unit == "player" then return 39 end end
function UnitName(unit) if unit == "player" then return "Fixturechar" end end
function GetInventoryItemLink() return nil end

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
loadPath(VERDICT_SRC, "Verdict.lua")
loadPath(TOUCH .. "ChestAdvisor/StatOrders.lua", "StatOrders.lua")
loadPath(TOUCH .. "ChestAdvisor/Arbitration.lua", "Arbitration.lua")
loadPath(TOUCH .. "ChestAdvisor/ChestAdvisor.lua", "ChestAdvisor.lua")

local CA, V = _G.ChestAdvisor, _G.Verdict
if type(CA) ~= "table" or type(V) ~= "table" then
  io.stderr:write("FAIL: the vendored tree did not load\n")
  os.exit(1)
end
pcall(CA.Enable)

-- Auto talents, the owner's shape: Holy 27 / Protection 0 /
-- Retribution 0, no Gear-for pick — the tree names the spec, so the
-- line reads [Holy (talents)] as it did in game.
C_SpecializationInfo = {
  GetSpecialization = function() return 2 end,
  GetSpecializationInfo = function() return 257, "Priest", "", 0, "DAMAGER" end,
}
C_ClassTalents = {
  GetActiveConfigID = function() return 7 end,
  GetTraitTreeForSpec = function(id) return id == 257 and 860 or nil end,
}
C_Traits = {
  GetGroupDisplayInfoByTreeID = function(t)
    local names = { "Discipline", "Holy", "Shadow" }
    local out = {}
    for i, n in ipairs(names) do
      out[i] = { groupID = 100 + i, treeID = t, orderIndex = i - 1, displayName = n }
    end
    return out
  end,
  GetGroupCurrencyInfo = function(_, ids)
    local points = { 0, 27, 0 }
    local out = {}
    for i, id in ipairs(ids) do
      out[i] = { traitNodeGroupID = id, currencyInfos = { { spent = points[id - 100] } } }
    end
    return out
  end,
}
CA._onTalentsChanged("spec")
ChestAdvisorDB.gearFor, ChestAdvisorDB.context, ChestAdvisorDB.role = nil, "leveling", {}
ChestAdvisorDB.gearForBySpec = nil

-- ════════════════════════════════════════════════════════════════════
-- A. THE OWNER'S FULL LINE
-- ════════════════════════════════════════════════════════════════════
local ZWEI = { "Polished Zweihander of Healing", "Soulbound", "Two-Hand  Sword",
  "37 - 57 Damage  Speed 3.60", "(13.1 damage per second)", "+9 Intellect",
  "Equip: Increases healing done by up to 34 and damage done by up to 11"
    .. " for all magical spells and effects" }
local HAMMER = { "Stone Hammer of the Elder", "Soulbound", "Two-Hand  Mace",
  "47 - 72 Damage  Speed 3.00", "(19.8 damage per second)", "+11 Intellect", "+8 Spirit",
  "Equip: Increases damage and healing done by magical spells and effects by up to 30" }

-- His Dec 4 totals shape: the snapshot's pools, +62 healing, +54 spell
-- damage — and no measured spirit slope, so the model declines and the
-- seam keeps the pair with its cause, the path that substitutes the
-- sized segment.
local TOTALS = {
  pool = 2500, crit = 6.38, bonusHealing = 62, bonusDamage = 54, level = 39,
  regenCasting = 5.5885, regenMeasured = false,
  spell = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 },
  stats = { Intellect = 123, Spirit = 105, Stamina = 117 },
}

local EXPECTED_LINE = "decided by Healing Power [Holy (talents)]"
  .. " — +4 Healing Power vs −2 Intellect, −8 Spirit"
  .. " — the 4 Healing you'd gain is only a small part of the 62 Healing you have,"
  .. " and the Intellect, Spirit, Spell Damage, Weapon DPS you'd give up adds up"
  .. " to more than a tenth of what you have — the biggest loss is the Spell"
  .. " Damage, 35% of what you have — so the top-stat rule does not forgive it."
  .. " Healer model: Spirit moves and the regen slope is unmeasured"

local spec = CA.buildSpec()
check(spec.weightsKey == "holy" and spec.profileSource == "talents",
  "A: the talents path resolved Holy (got " .. tostring(spec.weightsKey)
    .. "/" .. tostring(spec.profileSource) .. ")")
check(V.healingContext(spec) == true, "A: Leveling on the tree pick is a healing evaluation")
local v, r, d = V.compareWeapon(ZWEI, HAMMER, true, spec, true, nil, nil, TOTALS)
print("A. owner's line: " .. tostring(v) .. " — " .. tostring(r))
check(v == "TRADE_OFF", "A: the verdict is unchanged (got " .. tostring(v) .. ")")
check(type(d) == "table" and type(d.arbitration) == "table"
    and d.arbitration.declined == true and d.arbitration.cause == "spirit_slope_unmeasured",
  "A: the model declined on the unmeasured spirit slope (the keepWithCause path)")
check(r == EXPECTED_LINE,
  "A: the full line — the segment nets to +4 and agrees with its own fence clause (got "
    .. tostring(r) .. ")")
check(type(r) == "string" and r:find("+34 Healing", 1, true) == nil,
  "A: no gross +34 anywhere in the line")

-- ════════════════════════════════════════════════════════════════════
-- B. THE SEGMENT ITSELF
-- ════════════════════════════════════════════════════════════════════
local prof = V.profileFor(spec)
check(V.healingAbsorbsSpellPower(prof) == true,
  "B: Holy's list reads Spell Power as Healing (the fold's predicate)")

-- B1. The owner's stat tables, through the healing view the seam builds.
local b1c, b1e = V.healerView(
  { Intellect = 9, Healing = 34, SpellDamage = 11, WeaponDps = 13.1 },
  { Intellect = 11, Spirit = 8, SpellPower = 30, WeaponDps = 19.8 }, prof)
check(V.sizedTradeOffText(b1c, b1e, prof) == "+4 Healing Power vs −2 Intellect, −8 Spirit",
  "B1: the owner's tables size to the net +4 (got "
    .. tostring(V.sizedTradeOffText(b1c, b1e, prof)) .. ")")

-- B2. The candidate-side fold: Spell Power on the HOVERED item is
-- healing the swap gains, measured against the worn side's Healing.
local b2c, b2e = V.healerView(
  { SpellPower = 30, Intellect = 12 },
  { Healing = 20, Spirit = 8, Intellect = 10 }, prof)
check(V.sizedTradeOffText(b2c, b2e, prof) == "+10 Healing Power, +2 Intellect vs −8 Spirit",
  "B2: candidate Spell Power folds before the difference (got "
    .. tostring(V.sizedTradeOffText(b2c, b2e, prof)) .. ")")

-- B3. No Spell Power on either side: gross IS net, bytes unchanged.
local b3c, b3e = V.healerView(
  { Healing = 34, Intellect = 9 },
  { Intellect = 10, Stamina = 9 }, prof)
check(V.sizedTradeOffText(b3c, b3e, prof) == "+34 Healing Power vs −1 Intellect, −9 Stamina",
  "B3: a pair with no Spell Power sizes exactly as before (got "
    .. tostring(V.sizedTradeOffText(b3c, b3e, prof)) .. ")")

-- B4. A list that ranks Spell Power itself: no fold, the word stays
-- where the page put it — the same rule orderVerdict judges by.
local spProfile = { tiers = {
  { name = "Healing Power", stats = { "Healing" } },
  { name = "Spell Power", stats = { "SpellPower" } },
  { name = "Intellect", stats = { "Intellect" } },
} }
check(V.healingAbsorbsSpellPower(spProfile) == false,
  "B4: a list ranking Spell Power does not absorb it")
check(V.sizedTradeOffText(
    { Healing = 34, Intellect = 9 },
    { SpellPower = 30, Intellect = 11 }, spProfile)
  == "+34 Healing Power vs −30 Spell Power, −2 Intellect",
  "B4: the unabsorbed pair keeps both words at their gross sizes (got "
    .. tostring(V.sizedTradeOffText(
      { Healing = 34, Intellect = 9 },
      { SpellPower = 30, Intellect = 11 }, spProfile)) .. ")")

-- ════════════════════════════════════════════════════════════════════
-- C. NO MUTATION — the fold copies
-- ════════════════════════════════════════════════════════════════════
local c1, c2 = { Healing = 34, SpellPower = 5 }, { SpellPower = 30, Intellect = 11 }
V.sizedTradeOffText(c1, c2, prof)
check(c1.Healing == 34 and c1.SpellPower == 5 and c2.SpellPower == 30 and c2.Healing == nil,
  "C: the caller's tables keep their own numbers (the model's view is not rewritten)")

print(("touchstone_net_sized_text_spec: %d check(s), %d failed"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
