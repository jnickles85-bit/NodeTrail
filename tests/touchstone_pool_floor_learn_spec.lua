-- touchstone_pool_floor_learn_spec.lua — THE POOL FLOOR LEARNS IN
-- GAME (v0.3.56-beta; the fix for the defect Jeremy's live .55 test
-- caught, Dec 5, 2026).
--
-- THE LIVE FAILURE. Jeremy's .55 session (Holy paladin, Dungeon,
-- level 40, Stone Hammer equipped, a full session of verdicts all
-- reading correctly) ended with /sf probe reporting "pool floors:
-- none learned yet", and probe reset holy answering "nothing learned
-- for PALADIN:holy". The learner never wrote once.
--
-- THE DIAGNOSIS (three suspects, each settled on evidence):
--   1. THE UNBUFFED CHECK — CLEARED as framed. No UnitBuff / UnitAura
--      call exists anywhere in the shipped tree; the only writer of
--      totals.buffed is readTotals, from the UnitStat POSITIVE-BUFF
--      COLUMNS on Stamina / Intellect / Spirit — already the
--      stat-modification test, never a buff-list scan. A paladin's
--      aura or seal moves no UnitStat column and cannot set it, and
--      Jeremy's own probe read all columns 0. Fixture 1 pins the
--      outcome under his exact condition anyway: aura up, columns 0,
--      the floor MUST learn.
--   2. THE SNAPSHOT NEVER FIRES — CLEARED. PLAYER_EQUIPMENT_CHANGED
--      invalidates judgements (epoch bump), so the next judgement
--      fresh-reads totals, and the learner rides that one fresh-read
--      path. Jeremy's Wolfsbane verdicts quoted the shrunken 32
--      Healing pool — proof post-swap fresh reads happened, each one
--      a learn attempt. The attempts were not starved; they were
--      refused, silently, at the key.
--   3. THE KEY — CONFIRMED, the defect. buildSpec's FALLBACK return
--      carries no weightsKey at all: a character with no Gear-for
--      pick whose talent read does not resolve prices through the
--      client-role / folded aliases in Verdict.profileFor — Holy
--      verdicts, correctly — while the spec it hands the floor names
--      no key. The learner derived its store key from
--      spec.weightsKey, got nil, and returned on every snapshot of
--      the session. The reader (poolFromTotals) derived the same
--      nil. Only the reset, building "PALADIN:holy" from the word
--      Jeremy typed, ever produced the key — and reported the store
--      the writer could never have written to as empty.
--
-- THE FIX. ONE derivation for writer and reader:
-- Verdict.weightsKeyFor(spec) walks profileFor's own ladder (named
-- key, then the client-role alias, then the folded alias, then a
-- direct key), silence included. The learner writes by it and
-- poolFromTotals reads by it. And every learn attempt now records
-- its outcome — learned, or skipped with the specific reason — on a
-- Probe line, so the next failure is diagnosable from a screenshot
-- instead of silent.
--
-- WHAT THIS PINS:
--   1. Jeremy's fixture: a paladin with an AURA UP (UnitBuff answers
--      aura entries) and UnitStat positive-buff columns ALL ZERO,
--      on the fallback spec path (no Gear-for pick, no talent API),
--      learns a floor through the REAL _totals() read — under
--      PALADIN:holy, the key his verdicts price by and his reset
--      names. Learning also survives UnitBuff being ABSENT entirely:
--      the buff list is never consulted.
--   2. A positive buff column on a priced stat teaches nothing, and
--      the attempt line names the stat and its column.
--   3. The attempt line: "none yet" before any read; the learned
--      outcome after fixture 1; the skipped outcome with its reason
--      after fixture 2; and a refused read (in combat) recorded with
--      the read's own reason.
--   4. Writer and reader agree: the fallback spec that taught the
--      floor reads its own judgements back floored through
--      poolFromTotals, and probe reset holy clears exactly what the
--      writer wrote.
--   5. weightsKeyFor itself: the ladder, and its silences.
--
-- The .55 spec (touchstone_pool_floor_spec.lua) pins the verdict
-- side and stays untouched: floors learned from a state still
-- reproduce that state's verdicts.
--
-- Run from the repo root:  lua5.1 tests/touchstone_pool_floor_learn_spec.lua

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
-- No Gear-for pick: "auto". The .55 spec ran gearFor = "holy" (the
-- chosen path, which carries a weightsKey) — this spec runs the path
-- Jeremy's character actually resolved through.
ChestAdvisorDB = { gearFor = "auto", context = "dungeon", role = {} }

local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

local COMBAT = false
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
function UnitLevel(unit) if unit == "player" then return 40 end end
function UnitName(unit) if unit == "player" then return "Mightie Stank" end end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, "INVTYPE_WRIST", 0, 14, 4
  end,
  GetItemInfo = function() return nil end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function() return nil end }

-- The stat read, mutable per section: base, effective, posBuff,
-- negBuff per UnitStat index (1 Str, 2 Agi, 3 Sta, 4 Int, 5 Spi).
local EFF = { [1] = 110, [2] = 85, [3] = 117, [4] = 123, [5] = 105 }
local POS = { [1] = 0, [2] = 0, [3] = 0, [4] = 0, [5] = 0 }
function UnitStat(unit, i) return EFF[i] - 10, EFF[i], POS[i], 0 end
function UnitPowerMax() return 3000 end
function GetManaRegen() return 20, 6 end
function GetSpellCritChance() return 5 end
local HEAL_BONUS = 62
function GetSpellBonusHealing() return HEAL_BONUS end
function GetSpellBonusDamage() return 54 end
function UnitSpellHaste() return 0 end
function UnitHPPerStamina() return 10 end
function UnitArmor() return 500, 520 end

-- The camelot spec read: one spec per class, GetSpecialization = 1
-- (Jeremy's probe). The role it answers for his Holy-talented
-- paladin is the one his verdicts prove: they priced Holy all
-- session (the Dungeon healer tier converted his cuffs pairs; the
-- mirror fence caught on a priced Healing loss).
C_SpecializationInfo = {
  GetSpecialization = function() return 1 end,
  GetSpecializationInfo = function(idx)
    return 1484, "Paladin", "", 0, "HEALER", "HEALER"
  end,
}
-- NO C_ClassTalents / C_Traits in this spec: the talent read cannot
-- resolve, so buildSpec takes its fallback return — the return that
-- carries no weightsKey. (The classic GetNumTalentTabs / GetTalentInfo
-- are likewise absent on Jeremy's client, as he probed.)

-- Fixture 1's condition: the aura is UP.
function UnitBuff(unit, i)
  local auras = { "Devotion Aura", "Seal of Righteousness" }
  local a = auras[i]
  if a then return a, "", 0, nil, 0, 0, "player" end
  return nil
end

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
check(type(CA) == "table" and type(V) == "table", "the vendored tree loads")
if type(CA) ~= "table" or type(V) ~= "table" then
  io.stderr:write("cannot continue without the vendored tree\n")
  os.exit(1)
end
local okEnable, enableErr = pcall(CA.Enable)
check(okEnable, "ChestAdvisor.Enable: " .. tostring(enableErr))
check(type(CA._poolFloorDiag) == "function"
    and type(V.weightsKeyFor) == "function",
  "the .56 surface is published (attempt line + shared key derivation)")

local function freshRead()
  CA._invalidateJudgements("pool floor learn spec")
  return CA._totals()
end
local function diagHas(needle)
  if type(CA._poolFloorDiag) ~= "function" then return false end
  local d = CA._poolFloorDiag()
  return type(d) == "string" and d:find(needle, 1, true) ~= nil
end

-- ════════════════════════════════════════════════════════════════════
-- 3 (first, while it is still true). NO ATTEMPT YET.
-- ════════════════════════════════════════════════════════════════════
check(diagHas("last learn attempt: none yet this session"),
  "3: before any read, the attempt line says none yet this session")

-- The precondition of the whole defect: the spec in force is the
-- fallback build — Holy-priced, and carrying NO weightsKey.
local spec = CA.buildSpec()
check(type(spec) == "table" and spec.weightsKey == nil,
  "precondition: the fallback spec carries no weightsKey (got "
    .. tostring(type(spec) == "table" and spec.weightsKey or spec) .. ")")
check(type(spec) == "table" and V.profileFor(spec) == V.WEIGHTS.PALADIN.holy,
  "precondition: the same spec still prices by the Holy profile")

-- ════════════════════════════════════════════════════════════════════
-- 1. AURA UP, BUFF COLUMNS ALL ZERO: THE FLOOR LEARNS.
-- ════════════════════════════════════════════════════════════════════
local totals = freshRead()
check(type(totals) == "table" and totals.buffed == nil,
  "1: the snapshot is unbuffed by the stat-column test (aura up, columns 0)")
local e = CA._poolFloorEntries("PALADIN", "holy", 40)
check(type(e) == "table" and e.Healing ~= nil and e.Healing.value == 62,
  "1: the floor learns Healing 62 under PALADIN:holy (got "
    .. tostring(type(e) == "table" and e.Healing and e.Healing.value or e) .. ")")
check(diagHas("learned for PALADIN:holy @40"),
  "3: the attempt line records the learn, its key and its level")

-- The buff list absent entirely: learning must not notice. A better
-- Healing read (a weapon swap to a stronger healing piece) raises it.
local savedUnitBuff = UnitBuff
UnitBuff = nil
HEAL_BONUS = 70
freshRead()
UnitBuff = savedUnitBuff
HEAL_BONUS = 62
e = CA._poolFloorEntries("PALADIN", "holy", 40)
check(type(e) == "table" and e.Healing ~= nil and e.Healing.value == 70,
  "1: with UnitBuff absent the floor still learns (Healing rose to 70)")

-- ════════════════════════════════════════════════════════════════════
-- 2. A POSITIVE BUFF COLUMN TEACHES NOTHING — AND SAYS WHICH STAT.
-- ════════════════════════════════════════════════════════════════════
POS[4] = 12
EFF[4] = 135
HEAL_BONUS = 999
local buffedTotals = freshRead()
POS[4] = 0
EFF[4] = 123
HEAL_BONUS = 62
check(type(buffedTotals) == "table" and buffedTotals.buffed == true,
  "2: the buffed snapshot is flagged by its Intellect column")
e = CA._poolFloorEntries("PALADIN", "holy", 40)
check(type(e) == "table" and e.Healing ~= nil and e.Healing.value == 70,
  "2: the buffed 999 read teaches nothing (Healing floor stays 70)")
check(diagHas("skipped — stats modified (Intellect buff column +12)"),
  "3: the attempt line names the stat and column that refused the read")

-- ════════════════════════════════════════════════════════════════════
-- 3 (continued). A REFUSED READ IS AN ATTEMPT WITH A REASON.
-- ════════════════════════════════════════════════════════════════════
COMBAT = true
local refused = freshRead()
COMBAT = false
check(refused == nil, "3: the in-combat read is refused")
check(diagHas("no fresh totals to learn from") and diagHas("in combat"),
  "3: the attempt line records the refused read with its reason")

-- ════════════════════════════════════════════════════════════════════
-- 4. WRITER AND READER AGREE ON THE KEY.
-- ════════════════════════════════════════════════════════════════════
local wolf = {
  bonusHealing = 32, bonusDamage = 24, level = 40,
  stats = { Intellect = 122, Spirit = 97, Stamina = 115 },
}
local pool = V.poolFromTotals(wolf, CA.buildSpec())
check(type(pool) == "table" and pool.Healing == 70,
  "4: the fallback spec's own judgements read back floored "
    .. "(Wolfsbane Healing 32 judged against the learned 70; got "
    .. tostring(type(pool) == "table" and pool.Healing or pool) .. ")")
local msg = CA._resetPoolFloors("holy")
check(type(msg) == "table" and (msg[1] or ""):find("PALADIN:holy", 1, true) ~= nil,
  "4: the reset names the key the writer wrote under")
check(CA._poolFloorEntries("PALADIN", "holy", 40) == nil,
  "4: the reset cleared exactly what the writer wrote")

-- ════════════════════════════════════════════════════════════════════
-- 5. weightsKeyFor: THE LADDER, AND ITS SILENCES.
-- ════════════════════════════════════════════════════════════════════
check(V.weightsKeyFor({ class = "PALADIN", weightsKey = "ret" }) == "ret",
  "5: a named key with a table wins")
check(V.weightsKeyFor({ class = "PALADIN", weightsKey = "bogus" }) == nil,
  "5: a named key with NO table is silence, never an alias fall-through")
check(V.weightsKeyFor({ class = "PALADIN", clientRole = "HEALER" }) == "holy",
  "5: the client-role alias resolves (HEALER -> holy)")
check(V.weightsKeyFor({ class = "PALADIN", role = "spell" }) == "holy",
  "5: the folded alias resolves (spell -> holy)")
check(V.weightsKeyFor({ class = "PALADIN", role = "ret" }) == "ret",
  "5: a direct key match resolves")
check(V.weightsKeyFor({ class = "WARRIOR", clientRole = "DAMAGER" }) == nil,
  "5: an ambiguous role (Warrior DAMAGER is Arms or Fury) stays silent")
check(V.weightsKeyFor(CA.buildSpec()) == "holy",
  "5: the live fallback spec derives holy — the key its verdicts price by")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: the pool floor learns in game — aura up "
  .. "or buff list absent, writer and reader on one key derivation, "
  .. "and every learn attempt leaves its outcome on the Probe line")
  :format(checks))
