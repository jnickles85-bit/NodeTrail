-- stat_focus_spec.lua — Phase 4 PR #4: the live Stat Focus readout
-- (`MightiePack/Modules/Models/StatFocus.lua`).
--
-- Pins:
--   A. Model selection: the first model whose `applies(spec)` is true owns the
--      answer; the four models are mutually exclusive by construction.
--   B. Probe physics: every reported number is a real `judge()` margin from a
--      10-point itemization slice, sorted descending, with the seek tier bounded
--      by share-of-best and the two size caps.
--   C. Regimes: Hit capped vs building (physical + caster), the 440 defense cap
--      (tank), and the mana-bound vs throughput-bound split (healer, by context).
--   D. Fail-closed honesty: Spirit with no measured slope is reported as
--      UNMEASURED and never appears in any priced bucket; refusals are dropped,
--      not priced at zero.
--   E. Fallback: no live totals, secret totals, and classes with no model at all
--      (Hunter, Feral) fall back to Verdict.classRoleOrder and say `source="order"`.
--   F. Robustness: malformed spec, absent ChestAdvisor, and the combat cache.
--
-- Run from the repo root:  lua5.1 tests/stat_focus_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$")
if root == nil or root == "" then root = "." end

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    print("FAIL: " .. msg)
  end
end

local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
-- The shipped pack has Verdict as a global (Core.lua reads it with rawget);
-- the harness has to publish it the same way.
_G.Verdict = V

local pkg = {}
for _, m in ipairs({ "Physical", "Tank", "Caster", "Healer", "SpiritCal", "StatFocus" }) do
  assert(loadfile(root .. "/MightiePack/Modules/Models/" .. m .. ".lua"))("MightiePack", pkg)
end
local SF = pkg.Models.StatFocus

check(type(SF) == "table", "setup: StatFocus module loads")
check(type(SF.Evaluate) == "function" and type(SF.ReadLive) == "function",
  "setup: Evaluate and ReadLive are functions")
check(SF.name == "statfocus", "setup: the model names itself")

-- ---- fixtures -------------------------------------------------------------

local function physicalTotals(ap, wdps, crit, hit, exp)
  return {
    level = 60, pool = 0, regenCasting = 0, crit = 5.0, bonusHealing = 0, bonusDamage = 0, haste = 0,
    stats = { Strength = 320, Agility = 180, Stamina = 350, Intellect = 40, Spirit = 60, Armor = 4500 },
    physical = { attackPower = ap, weaponDps = wdps, crit = crit, hit = hit or 8,
                 expertise = exp or 6.5, haste = 0, level = 60 },
  }
end

local function tankTotals(defense)
  return {
    level = 60, pool = 0, regenCasting = 0, crit = 5, bonusHealing = 0, haste = 0,
    stats = { Strength = 200, Agility = 100, Stamina = 700, Intellect = 40, Spirit = 60, Armor = 9000 },
    tank = { hpMax = 9000, armor = 9000, defense = defense, dodge = 8, parry = 8,
             blockChance = 15, blockValue = 100, hpPerStamina = 10, level = 60 },
  }
end

local function casterTotals(hit)
  return {
    level = 60, pool = 8000, regenCasting = 20, crit = 20, bonusHealing = 0, bonusDamage = 900, haste = 0,
    stats = { Strength = 40, Agility = 50, Stamina = 400, Intellect = 400, Spirit = 100, Armor = 2000 },
    caster = { spellPower = 900, crit = 20, hit = hit, haste = 0, intellect = 400, level = 60 },
  }
end

local function healerTotals(extra)
  local t = {
    level = 60, pool = 6000, regenCasting = 30, crit = 15, bonusHealing = 400, haste = 0,
    stats = { Strength = 120, Agility = 60, Stamina = 500, Intellect = 300, Spirit = 120, Armor = 6000 },
    healer = { manaPool = 6000, bonusHealing = 400, crit = 15, haste = 0,
               regenCasting = 30, intellect = 300, level = 60 },
  }
  for k, v in pairs(extra or {}) do t[k] = v end
  return t
end

-- Mirrors the shape ChestAdvisor.buildSpec() actually publishes: a class token
-- PLUS the client's title-cased class and, when a profile resolves, its name.
local warrior  = { class = "WARRIOR", classDisplay = "Warrior", profileLabel = "Arms",
                   name = "Arms", weightsKey = "arms", role = "melee",  context = "raid",    level = 60 }
local prot     = { class = "WARRIOR", classDisplay = "Warrior", profileLabel = "Protection",
                   name = "Protection", weightsKey = "prot", role = "TANK", context = "dungeon", level = 60 }
local mage     = { class = "MAGE",    classDisplay = "Mage", profileLabel = "Arcane",
                   name = "Arcane", weightsKey = "arcane", role = "spell", context = "raid",   level = 60 }
local palHeal  = { class = "PALADIN", classDisplay = "Paladin", profileLabel = "Holy",
                   name = "Holy", weightsKey = "holy", role = "HEALER", context = "dungeon", level = 60 }

local function has(list, key)
  for _, e in ipairs(list or {}) do
    if e.key == key then return e end
  end
  return nil
end

local function sortedDesc(list)
  for i = 2, #list do
    if (list[i - 1].margin or 0) < (list[i].margin or 0) then return false end
  end
  return true
end

-- ---- A. selection ---------------------------------------------------------

local rWar = SF.Evaluate(warrior, physicalTotals(900, 60, 22, 8, 6.5))
check(type(rWar) == "table" and rWar.source == "live" and rWar.model == "physical",
  "A1. an Arms warrior is answered by the physical model (got " .. tostring(rWar and rWar.model) .. ")")

local rProt = SF.Evaluate(prot, tankTotals(400))
check(type(rProt) == "table" and rProt.model == "tank",
  "A2. a Prot warrior is answered by the tank model")

local rMage = SF.Evaluate(mage, casterTotals(6))
check(type(rMage) == "table" and rMage.model == "caster",
  "A3. an Arcane mage is answered by the caster model")

local rHeal = SF.Evaluate(palHeal, healerTotals())
check(type(rHeal) == "table" and rHeal.model == "healer",
  "A4. a Holy paladin is answered by the healer model, not the caster one")

-- ---- B. probe physics -----------------------------------------------------

check(#rWar.seek > 0, "B1. the warrior gets a non-empty seek list")
check(sortedDesc(rWar.seek), "B2. seek is sorted by margin, descending")
check(has(rWar.seek, "Strength") ~= nil and has(rWar.seek, "AttackPower") ~= nil,
  "B3. Strength and Attack Power are both seek-tier for a physical DPS")
check(#rWar.seek <= SF.MAX_SEEK and #rWar.helpful <= SF.MAX_HELP,
  "B4. the seek and helpful tiers respect their caps")

do
  local best = 0
  for _, e in ipairs(rWar.seek) do best = math.max(best, e.margin or 0) end
  local floor = math.max(best * SF.SEEK_SHARE, SF.SEEK_MIN)
  local ok = true
  for _, e in ipairs(rWar.seek) do if (e.margin or 0) < floor - 1e-9 then ok = false end end
  check(ok, "B5. every seek-tier stat clears best*share (or the absolute floor)")
end

do
  local allLabelled = true
  for _, bucket in ipairs({ rWar.seek, rWar.helpful, rWar.capped }) do
    for _, e in ipairs(bucket) do
      if type(e.key) ~= "string" or type(e.label) ~= "string" or type(e.margin) ~= "number" then
        allLabelled = false
      end
    end
  end
  check(allLabelled, "B6. every reported entry carries a key, a label and a numeric margin")
end

-- ---- C. regimes -----------------------------------------------------------

check(rWar.regime == "hit capped",
  "C1. an 8%-hit warrior reads hit capped (got " .. tostring(rWar.regime) .. ")")
check(has(rWar.capped, "Hit") ~= nil,
  "C2. with hit capped, the Hit probe lands in capped, not seek")
check(has(rWar.seek, "Hit") == nil, "C3. and it is not in seek")

local rWarLow = SF.Evaluate(warrior, physicalTotals(900, 60, 22, 2, 6.5))
check(rWarLow.regime == "building hit",
  "C4. a 2%-hit warrior reads building hit (got " .. tostring(rWarLow.regime) .. ")")
check(has(rWarLow.seek, "Hit") ~= nil, "C5. and Hit is seek-tier")

check(rProt.regime == "below 435 def",
  "C6. 400 defense reads below the DUNGEON cap of 435 (got " .. tostring(rProt.regime) .. ")")
check((rProt.seek[1] or {}).key == "Defense", "C7. and Defense is the top priority")

local rProtCap = SF.Evaluate(prot, tankTotals(450))
check(rProtCap.regime == "crit-immune",
  "C8. 450 defense reads crit-immune (got " .. tostring(rProtCap.regime) .. ")")
check((rProtCap.seek[1] or {}).key == "Stamina",
  "C9. and Stamina takes over the top slot")
check(has(rProtCap.capped, "Defense") == nil or ((has(rProtCap.capped, "Defense") or {}).margin or 0) >= 0,
  "C10. a capped Defense probe is never reported as a negative")

check(rMage.regime == "building hit",
  "C11. a 6%-hit mage in a raid reads building hit (got " .. tostring(rMage.regime) .. ")")
check(has(rMage.seek, "Hit") ~= nil, "C12. Spell Hit is seek-tier under the 16% raid cap")

local rMageCap = SF.Evaluate(mage, casterTotals(17))
check(rMageCap.regime == "hit capped",
  "C13. a 17%-hit mage reads hit capped (got " .. tostring(rMageCap.regime) .. ")")

-- healer regimes: a dungeon fight is throughput-bound, a raid fight is mana-bound
check(rHeal.regime == "throughput-bound",
  "C14. a Holy paladin in a dungeon reads throughput-bound (got " .. tostring(rHeal.regime) .. ")")
local palRaid = { class = "PALADIN", weightsKey = "holy", role = "HEALER", context = "raid", level = 60 }
local rHealRaid = SF.Evaluate(palRaid, healerTotals())
check(rHealRaid.regime == "mana-bound",
  "C15. the same paladin in a raid reads mana-bound (got " .. tostring(rHealRaid.regime) .. ")")
check(has(rHealRaid.seek, "MP5") ~= nil, "C16. and MP5 is seek-tier when mana binds")

-- ---- D. Spirit is never guessed -------------------------------------------

check(type(rHeal.unmeasured) == "table" and #rHeal.unmeasured == 1,
  "D1. unmeasured Spirit is reported exactly once")
check(has(rHeal.unmeasured, "Spirit") ~= nil,
  "D2. the unmeasured bucket carries Spirit")
check(has(rHeal.seek, "Spirit") == nil and has(rHeal.helpful, "Spirit") == nil
    and has(rHeal.capped, "Spirit") == nil,
  "D3. and unmeasured Spirit never appears in a priced bucket")

local rHealSloped = SF.Evaluate(palHeal, healerTotals({ spiritSlope = 0.0375 }))
check(#rHealSloped.unmeasured == 0,
  "D4. a measured slope clears the unmeasured bucket")
check(has(rHealSloped.seek, "Spirit") ~= nil or has(rHealSloped.helpful, "Spirit") ~= nil
    or has(rHealSloped.capped, "Spirit") ~= nil,
  "D5. and Spirit is then priced into one of the buckets")

-- the probe's own skip rules (a stat that cannot exist for the class)
do
  local expProbe = nil
  local blockProbe = nil
  local parryProbe = nil
  for _, p in ipairs(SF.PROBES.physical) do if p.key == "Expertise" then expProbe = p end end
  for _, p in ipairs(SF.PROBES.tank) do
    if p.key == "BlockChance" then blockProbe = p end
    if p.key == "Parry" then parryProbe = p end
  end
  check(expProbe ~= nil and expProbe.skip({ class = "HUNTER" }) == true
    and expProbe.skip({ class = "WARRIOR" }) == false,
    "D6. Expertise is skipped for Hunters and kept for Warriors")
  check(blockProbe ~= nil and blockProbe.skip({ class = "MAGE" }) == true
    and blockProbe.skip({ class = "PALADIN" }) == false,
    "D7. Block is skipped for classes with no shield")
  check(parryProbe ~= nil and parryProbe.skip({ class = "DRUID", role = "melee" }) == true
    and parryProbe.skip({ class = "DRUID", role = "spell" }) == false,
    "D8. Parry is skipped for a feral druid only")
end

-- ---- E. fallback ----------------------------------------------------------

local rNil = SF.Evaluate(palHeal, nil)
check(type(rNil) == "table" and rNil.source == "order",
  "E1. no totals falls back to the class order")
check(#rNil.seek == 3, "E2. the order fallback fills three seek stats")
check((rNil.seek[1] or {}).key == "Intellect",
  "E3. a Holy paladin's documented order starts with Intellect")

local rSecret = SF.Evaluate(palHeal, { secret = true })
check(type(rSecret) == "table" and rSecret.source == "order",
  "E4. secret totals fall back rather than reading a number the client hid")

-- a hybrid carrying the CLIENT role word still resolves through the alias
local rAlias = SF.Evaluate({ class = "PALADIN", role = "TANK", context = "dungeon" }, nil)
check(type(rAlias) == "table" and (rAlias.seek[1] or {}).key == "Intellect",
  "E5. a client-vocabulary role (TANK) resolves through the documented alias")

-- classes with no live model at all still get an answer, labelled as an order
local rHunter = SF.Evaluate({ class = "HUNTER", weightsKey = "marks", role = "melee", level = 60 }, nil)
check(type(rHunter) == "table" and rHunter.source == "order",
  "E6. a Hunter (no live model) falls back to the class order")
check((rHunter.seek[1] or {}).key == "Agility",
  "E7. and the Hunter order starts with Agility")

local rUnknown, whyUnknown = SF.Evaluate({ class = "PANDAREN" }, nil)
check(rUnknown == nil and type(whyUnknown) == "string",
  "E8. an unknown class returns nil with a reason, not an empty reading")

-- ---- F. robustness --------------------------------------------------------

local okNil = pcall(SF.Evaluate, nil, nil)
check(okNil, "F1. Evaluate(nil) does not throw")

local okEmpty, rEmpty = pcall(SF.Evaluate, {}, nil)
check(okEmpty and rEmpty == nil, "F2. an empty spec returns nil without throwing")

check(SF.ReadLive() == nil, "F3. ReadLive with no ChestAdvisor returns nil, not a crash")

do
  -- combat cache: with a cached reading, ReadLive must serve it and make no
  -- client call at all (ChestAdvisor is absent here, so a live read would
  -- return nil).
  local savedCombat = rawget(_G, "InCombatLockdown")
  _G.InCombatLockdown = function() return true end
  SF._cached = { source = "live", model = "physical", specName = "Cached", context = "raid",
                 seek = { { key = "Strength", label = "Strength", margin = 0.01 } },
                 helpful = {}, capped = {}, unmeasured = {} }
  local cached = SF.ReadLive()
  _G.InCombatLockdown = savedCombat
  SF._cached = nil
  check(type(cached) == "table" and cached.specName == "Cached",
    "F4. during combat lockdown ReadLive serves the last good reading")
end

-- ---- G. display words -----------------------------------------------------

check(SF.SpecLabel({ class = "PRIEST", profileLabel = "Holy", name = "Shadow", key = "holy" }) == "Holy",
  "G1. profileLabel is the display name when the spec publishes one")
check(SF.SpecLabel({ class = "PRIEST", name = "Shadow" }) == "Shadow",
  "G2. else `name`")
check(SF.SpecLabel({ class = "PRIEST", classDisplay = "Priest" }) == "Priest",
  "G3. else the client's title-cased classDisplay")
check(SF.SpecLabel({ class = "PRIEST" }) == "Priest",
  "G4. and only when all of those are absent does it title-case the raw token, never PRIEST")
check(SF.SpecLabel({ key = "holy" }) == "Holy",
  "G5. a bare weights key is title-cased too")
check(SF.SpecLabel({}) == "?", "G6. an empty spec still yields a placeholder, not nil")

check(SF.ContextLabel("dungeon") == "Dungeon" and SF.ContextLabel("raid") == "Raid"
    and SF.ContextLabel("leveling") == "Leveling",
  "G7. the context is echoed capitalised")
check(SF.ContextLabel("mythic-plus") == "Mythic-plus",
  "G8. an unknown context is capitalised rather than dropped")

check(rHeal.context == "dungeon" and rHeal.contextLabel == "Dungeon",
  "G9. a live result carries both the raw key and its display word")
check(rNil.contextLabel == "Dungeon",
  "G10. the order fallback carries the display word too")
check(rHeal.specName == "Holy",
  "G11. a Holy paladin reads as Holy, not as PALADIN (got " .. tostring(rHeal.specName) .. ")")

-- ---- H. B4-08 regressions -------------------------------------------------
do
  -- H1: OrderFallback forwards collected unmeasured list instead of hardcoding {}.
  local uList = { { key = "Spirit", label = "Spirit (run /mp cal)", why = "unmeasured" } }
  local fb = SF.OrderFallback({ class = "PRIEST", role = "HEALER", context = "dungeon" }, uList)
  check(type(fb) == "table" and type(fb.unmeasured) == "table" and #fb.unmeasured == 1
    and fb.unmeasured[1].key == "Spirit",
    "H1. OrderFallback forwards unmeasured list")

  -- H2: Evaluate forwards unmeasured entries when falling back to OrderFallback.
  local origJudge = pkg.Models.Healer.judge
  pkg.Models.Healer.judge = function(stats)
    if stats.Spirit then return nil, "spirit unmeasured", "spirit_slope_unmeasured" end
    return nil, "no totals", "incomplete_totals"
  end
  local rFb = SF.Evaluate({ class = "PRIEST", weightsKey = "holy", role = "HEALER", context = "dungeon", level = 60 }, nil)
  pkg.Models.Healer.judge = origJudge
  check(type(rFb) == "table" and rFb.source == "order" and type(rFb.unmeasured) == "table"
    and #rFb.unmeasured == 1 and rFb.unmeasured[1].key == "Spirit",
    "H2. Evaluate forwards unmeasured Spirit entry into OrderFallback")
end

if failed == 0 then
  print(string.format("stat_focus_spec: %d check(s), 0 failed", checks))
  print("stat_focus_spec: ok")
else
  print(string.format("stat_focus_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
