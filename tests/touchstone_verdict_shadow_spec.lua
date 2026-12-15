-- touchstone_verdict_shadow_spec.lua — verdict core S1: the Prot Paladin shadow
-- report (card t_ce88217f; spec `2026-12-15-verdict-core-spec-APPROVED.md` §6 S1).
--
-- What this spec pins:
--   A. ZERO SHIPPED CHANGE — on the four S0 §7 L48 pairs (Khan's Mantle and the
--      Darktide Cape, each pure-tank and real-tooltip, in dungeon and raid) the
--      shipped verdict, reason and detail are identical with the shadow armed
--      and unarmed, and the verdict words are the S0 §7 column (dungeon
--      TRADE_OFF, raid UPGRADE).
--   B. THE CORE VERDICT (AC3) — pure-tank Mantle -> "Not an upgrade — about
--      even"; pure-tank Cape -> "Not an upgrade — net loss"; both real
--      tooltips -> fallback (the shipped ladder word, marked fallback).
--   C. AC4 — a pair the Tank model can price never records fallback; a pair
--      with an unpriced word always does.
--   D. PROT PALADIN ONLY — a Holy paladin, a Prot warrior, a pair-picker call
--      (no slot word) and a weapon slot record nothing.
--   E. /up shadow — the printed report: total pairs, counts per context, the
--      transition matrix, the first N moved pairs, the reset hint; the buffer is
--      bounded; the arithmetic adds up; reset clears; the report survives a
--      reload (it lives in ChestAdvisorDB.shadow, the per-character save); the
--      subword is case-insensitive (/up SHADOW, /up Shadow reset).
--   F. A real ChestAdvisor.scan() records the pair through the wrapper.
--   G. NO PER-PAIR CLIENT READ — with live-shape totals (no `tank` block, the
--      shape ChestAdvisor._totals() returns on a live character) the shadow
--      adds 0 client reads on a pair the shipped path already ran the model on
--      (it reuses Tank._cachedTank), takes at most ONE snapshot per epoch on
--      the pairs the shipped path does not model, and never re-reads on a
--      failed snapshot.
--
-- The L48 character sheet is the S0 §7 one (the declared level-48 point from
-- the S0 report §2): hpMax 15*190*(48/47), armor 3100*(48/47), defense 240,
-- dodge 75*(48/47)/(20*48/60), parry 5, block 5, blockValue 0.9*48.
-- Run from the repo root: lua5.1 tests/touchstone_verdict_shadow_spec.lua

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
local function fmt(v, r) return tostring(v) .. " | " .. tostring(r):sub(1, 100) end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
local function freshDB()
  return { gearFor = "auto", context = "dungeon", role = {}, tooltip = { detail = "full" } }
end
ChestAdvisorDB = freshDB()
InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end
function GetInventoryItemID() return nil end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 48 end end
function UnitName(unit) if unit == "player" then return "Mightie Stank" end end
C_Item = {
  GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_SHOULDER", 0, 14, 4 end,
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

-- Load the shipped Touchstone stack + the Tank model + the shadow module into
-- `pkg`, the way the TOC does (Touchstone block, then Models).
local function loadStack(pkg)
  local function loadFile(path, label)
    local chunk, err = loadfile(path)
    check(chunk ~= nil, "loadfile " .. label .. ": " .. tostring(err))
    if not chunk then return end
    local ok, e = pcall(chunk, "MightiePack", pkg)
    check(ok, "load " .. label .. ": " .. tostring(e))
  end
  for _, name in ipairs(TOUCH_FILES) do loadFile(TOUCH .. name, name) end
  loadFile(MODELS .. "Tank.lua", "Tank.lua")
  loadFile(MODELS .. "VerdictShadow.lua", "VerdictShadow.lua")
  local CA = _G.ChestAdvisor
  if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end
  return CA
end
local pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg
local CA = loadStack(pkg)
local V = _G.Verdict
local S = pkg.VerdictShadow
local T = pkg.Models and pkg.Models.Tank
check(type(CA) == "table" and type(V) == "table" and type(V.evaluate) == "function",
  "the shipped stack loads")
check(type(T) == "table" and type(T.judge) == "function", "the Tank model is on pkg.Models")
check(type(S) == "table" and type(S.observe) == "function",
  "VerdictShadow is on pkg.VerdictShadow")
check(type(V) == "table" and V.verdictShadow == S,
  "the wrapper publishes the shadow on Verdict.verdictShadow (the /up dispatch handle)")
check(type(V) == "table" and V.__verdictShadowWrapped == true, "Verdict.evaluate is wrapped")
if type(CA) ~= "table" or type(V) ~= "table" or type(T) ~= "table" or type(S) ~= "table" then
  print(("touchstone_verdict_shadow_spec: %d checks, %d failed (cannot continue: a module did not load)")
    :format(checks, failed))
  os.exit(1)
end

-- ── The owner's L48 pairs (S0 §7) ────────────────────────────────────
local function totals48()
  local lv = 48
  local rr = lv / 47
  return { level = lv, pool = 0, regenCasting = 0, crit = 5, haste = 0,
    hpPerStamina = 15, bonusHealing = 200, bonusDamage = 159,
    stats = { Strength = 170, Agility = 75, Stamina = 190, Intellect = 130,
              Spirit = 95, Armor = 3100 },
    tank = { hpMax = 15 * 190 * rr, armor = 3100 * rr, defense = 5 * lv,
             dodge = 75 * rr / (20 * lv / 60), parry = 5, blockChance = 5,
             blockValue = 0.9 * lv, hpPerStamina = 15, level = lv } }
end
local function specFor(ctx)
  return { class = "PALADIN", weightsKey = "prot", level = 48, context = ctx,
    role = "spell", clientRole = "TANK", profileSource = "talents",
    talentTree = "Protection", order = V.classRoleOrder("PALADIN", "spell") }
end

local PADS = { "Berylline Pads", "Soulbound", "Shoulder", "Cloth", "39 Armor",
  "+5 Stamina", "+10 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7.",
  "Durability 48 / 50" }
local PURE_PADS = { "Berylline Pads (pure tank words)", "Soulbound", "Shoulder",
  "39 Armor", "+5 Stamina" }
local KHAN = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather", "194 Armor",
  "+12 Agility", "Durability 50 / 50" }
local CAPE = { "Darktide Cape", "Soulbound", "Back", "28 Armor", "+6 Agility", "+7 Stamina" }
local CLOAK = { "Wild Leather Cloak of the Physician", "Soulbound", "Back", "33 Armor",
  "+9 Stamina", "+5 Intellect",
  "Equip: Increases healing done by up to 8 and damage done by up to 3 for all magical spells and effects.",
  "Requires Level 45" }
local PURE_CLOAK = { "Wild Leather Cloak (pure tank words)", "Soulbound", "Back",
  "33 Armor", "+9 Stamina" }

local CORE_UPGRADE = "Upgrade"
local CORE_LOSS = "Not an upgrade — net loss"
local CORE_EVEN = "Not an upgrade — about even"
local FB = " (fallback)"

-- The four L48 pairs x two contexts. `shipped` is the S0 §7 column;
-- `core` is the S0 §7 "under the S2 core" column, in the report's words.
local L48 = {
  { name = "Mantle pure-tank", cand = KHAN, eq = PURE_PADS, slot = "shoulders",
    shipped = { dungeon = "TRADE_OFF", raid = "UPGRADE" },
    core = { dungeon = CORE_EVEN, raid = CORE_EVEN }, fallback = false },
  { name = "Cape pure-tank", cand = CAPE, eq = PURE_CLOAK, slot = "back",
    shipped = { dungeon = "TRADE_OFF", raid = "UPGRADE" },
    core = { dungeon = CORE_LOSS, raid = CORE_LOSS }, fallback = false },
  { name = "Mantle real tooltip", cand = KHAN, eq = PADS, slot = "shoulders",
    shipped = { dungeon = "TRADE_OFF", raid = "UPGRADE" },
    core = { dungeon = "TRADE_OFF" .. FB, raid = "UPGRADE" .. FB }, fallback = true },
  { name = "Cape real tooltip", cand = CAPE, eq = CLOAK, slot = "back",
    shipped = { dungeon = "TRADE_OFF", raid = "UPGRADE" },
    core = { dungeon = "TRADE_OFF" .. FB, raid = "UPGRADE" .. FB }, fallback = true },
}

local function shadowStore()
  local db = ChestAdvisorDB
  return type(db) == "table" and db.shadow or nil
end
local function resetShadow()
  S.reset()
  check(ChestAdvisorDB.shadow == nil, "reset leaves no ChestAdvisorDB.shadow")
end
-- All non-zero cells of the transition matrix, as "SHIPPED|CORE=N" strings.
local function allCells()
  local sh = shadowStore()
  local out = {}
  if type(sh) ~= "table" or type(sh.matrix) ~= "table" then return out end
  for shipped, row in pairs(sh.matrix) do
    if type(row) == "table" then
      for label, n in pairs(row) do
        if type(n) == "number" and n > 0 then
          out[#out + 1] = tostring(shipped) .. "|" .. tostring(label) .. "=" .. tostring(n)
        end
      end
    end
  end
  table.sort(out)
  return out
end
-- A stable dump of an evaluate detail table (sorted keys, 3 levels).
local function dump(v, depth)
  depth = depth or 0
  if type(v) ~= "table" then
    return type(v) == "string" and string.format("%q", v) or tostring(v)
  end
  if depth > 3 then return "{...}" end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local parts = {}
  for _, k in ipairs(keys) do
    parts[#parts + 1] = tostring(k) .. "=" .. dump(v[k], depth + 1)
  end
  return "{" .. table.concat(parts, ",") .. "}"
end

-- ── A + B: the four L48 pairs, shipped untouched, core as S0 §7 ─────
local l48Runs = {}
for _, row in ipairs(L48) do
  for _, ctx in ipairs({ "dungeon", "raid" }) do
    resetShadow()
    -- Unarmed control first: the same pair with the shadow switched off.
    S.armed = false
    local v0, r0, d0 = V.evaluate(row.cand, row.eq, specFor(ctx), nil, row.slot, totals48())
    S.armed = true
    check(ChestAdvisorDB.shadow == nil, row.name .. "(" .. ctx .. "). unarmed records nothing")
    -- Armed: the shipped verdict, reason and detail must be identical.
    local v1, r1, d1 = V.evaluate(row.cand, row.eq, specFor(ctx), nil, row.slot, totals48())
    local tag = row.name .. "(" .. ctx .. ")"
    check(v1 == v0, tag .. ". shipped verdict identical armed vs unarmed (got "
      .. tostring(v1) .. " vs " .. tostring(v0) .. ")")
    check(r1 == r0, tag .. ". shipped reason identical armed vs unarmed")
    check(dump(d1) == dump(d0), tag .. ". shipped detail identical armed vs unarmed")
    check(v1 == row.shipped[ctx], tag .. ". shipped word is the S0 §7 column — expected "
      .. row.shipped[ctx] .. ", got " .. fmt(v1, r1))
    -- The shadow recorded the pair once, in the right context, with the right
    -- core verdict cell.
    local sh = shadowStore()
    check(type(sh) == "table" and sh.total == 1, tag .. ". shadow recorded the pair (total 1)")
    check(type(sh) == "table" and sh.byContext[ctx] == 1, tag .. ". byContext." .. ctx .. " == 1")
    local cells = allCells()
    local want = row.shipped[ctx] .. "|" .. row.core[ctx] .. "=1"
    check(#cells == 1 and cells[1] == want, tag .. ". core verdict cell — expected " .. want
      .. ", got " .. table.concat(cells, "; "))
    l48Runs[#l48Runs + 1] = { tag = tag, ctx = ctx, shipped = v1, core = row.core[ctx],
      fallback = row.fallback, cand = row.cand, eq = row.eq, slot = row.slot }
  end
end

-- ── C (AC4): priced never fallback, unpriced always fallback ────────
do
  resetShadow()
  S.armed = true
  -- Priced: pure-tank Mantle — every moved word is a tank word.
  V.evaluate(KHAN, PURE_PADS, specFor("dungeon"), nil, "shoulders", totals48())
  local cells = allCells()
  check(#cells == 1 and cells[1] == "TRADE_OFF|" .. CORE_EVEN .. "=1"
    and cells[1]:find(FB, 1, true) == nil,
    "AC4. priced pair records a priced core verdict, never fallback — got "
      .. table.concat(cells, "; "))
  -- Unpriced: the real tooltip moves Intellect / spell damage / healing.
  resetShadow()
  V.evaluate(CAPE, CLOAK, specFor("raid"), nil, "back", totals48())
  cells = allCells()
  check(#cells == 1 and cells[1]:find("|UPGRADE" .. FB .. "=1", 1, true) ~= nil,
    "AC4. unpriced pair always records fallback (shipped UPGRADE marked) — got "
      .. table.concat(cells, "; "))
  -- Direct: a priced pair answers the core verdict; an unpriced word refuses.
  local spec = specFor("dungeon")
  local priced = S.coreVerdict({ Stamina = 20 }, { Stamina = 5 }, spec, totals48(), "TRADE_OFF")
  check(type(priced) == "table" and priced.fallback == false and priced.core == CORE_UPGRADE,
    "AC4. coreVerdict: +15 Stamina is a priced Upgrade (got "
      .. tostring(priced and priced.core) .. ")")
  local refused = S.coreVerdict({ Intellect = 10 }, { Stamina = 5 }, spec, totals48(), "NOT_UPGRADE")
  check(type(refused) == "table" and refused.fallback == true and refused.core == "NOT_UPGRADE",
    "AC4. coreVerdict: Intellect is refused -> fallback to the shipped word (got "
      .. tostring(refused and refused.core) .. ")")
  check(type(refused) == "table" and refused.label == "NOT_UPGRADE" .. FB,
    "AC4. fallback label is marked (got " .. tostring(refused and refused.label) .. ")")
  -- A2 is the shadow's rule only: a gain inside 0.5% is "about even".
  local tiny = S.coreVerdict(
    { Armor = 194, Agility = 12 }, { Armor = 39, Stamina = 5 }, spec, totals48(), "UPGRADE")
  check(tiny.fallback == false and tiny.core == CORE_EVEN,
    "AC4/A2. +0.09% gain is about even (got " .. tostring(tiny.core) .. ")")
  -- A loss past -band is a net loss (T.FLOOR is not an input here).
  local capeLoss = S.coreVerdict(
    { Armor = 28, Agility = 6, Stamina = 7 }, { Armor = 33, Stamina = 9 }, spec, totals48(), "UPGRADE")
  check(capeLoss.fallback == false and capeLoss.core == CORE_LOSS,
    "AC4/A2. −0.72% loss is a net loss (got " .. tostring(capeLoss.core) .. ")")
  -- A2's 0.5% floor: a priced gain under the floor is NOT called an Upgrade,
  -- even when it clears the model's own error band.
  local hairline = S.coreVerdict(
    { Stamina = 5, Armor = 40 }, { Stamina = 5, Armor = 39 }, spec, totals48(), "UPGRADE")
  check(hairline.fallback == false and type(hairline.margin) == "number"
    and hairline.margin > 0 and hairline.margin < 0.005
    and type(hairline.band) == "number" and hairline.margin > hairline.band
    and hairline.core == CORE_EVEN,
    "AC4/A2. a gain that clears the band but not the 0.5% floor is about even (got "
      .. tostring(hairline.core) .. " at margin " .. tostring(hairline.margin)
      .. ", band " .. tostring(hairline.band) .. ")")
end

-- ── D: Prot Paladin only — nothing else records ─────────────────────
do
  resetShadow()
  S.armed = true
  -- A Holy paladin (same class, different spec key).
  local HOLY = { class = "PALADIN", weightsKey = "holy", level = 48,
    context = "dungeon", role = "spell", clientRole = "HEALER",
    profileSource = "talents", talentTree = "Holy",
    order = V.classRoleOrder("PALADIN", "spell") }
  local vh = V.evaluate(KHAN, PURE_PADS, HOLY, nil, "shoulders", totals48())
  check(type(vh) == "string", "D. the Holy leg returns a verdict (got " .. tostring(vh) .. ")")
  check(ChestAdvisorDB.shadow == nil, "D. a Holy paladin pair records nothing")
  -- A Protection warrior (same tank key, another class).
  local WAR = { class = "WARRIOR", weightsKey = "prot", level = 48,
    context = "dungeon", role = "melee", clientRole = "TANK",
    profileSource = "talents", talentTree = "Protection",
    order = V.classRoleOrder("WARRIOR", "melee") }
  local vw = V.evaluate(KHAN, PURE_PADS, WAR, nil, "shoulders", totals48())
  check(type(vw) == "string", "D. the Warrior leg returns a verdict (got " .. tostring(vw) .. ")")
  check(ChestAdvisorDB.shadow == nil, "D. a Protection warrior pair records nothing")
  -- The two-opponent pair picker: no slot word.
  local vp = V.evaluate({ canUse = true, line = KHAN }, { line = PURE_PADS },
    specFor("dungeon"), nil, nil, totals48())
  check(type(vp) == "string", "D. the pair-picker leg returns a verdict (got " .. tostring(vp) .. ")")
  check(ChestAdvisorDB.shadow == nil, "D. a pair-picker call (no slot word) records nothing")
  -- A weapon slot word.
  local vwpn = V.evaluate(KHAN, PURE_PADS, specFor("dungeon"), nil, "main hand", totals48())
  check(type(vwpn) == "string", "D. the weapon-slot leg returns a verdict (got " .. tostring(vwpn) .. ")")
  check(ChestAdvisorDB.shadow == nil, "D. a weapon slot records nothing")
end

-- ── E: /up shadow, the report, the bound, the reset, the reload ──────
local function slash(msg)
  C.ClearChat()
  local fn = type(SlashCmdList) == "table" and SlashCmdList.CHESTADVISOR or nil
  check(type(fn) == "function", "/up slash handler registered")
  if type(fn) ~= "function" then return "" end
  local ok, err = pcall(fn, msg)
  check(ok, "/up " .. tostring(msg) .. " ran: " .. tostring(err))
  return table.concat(C.chat, "\n")
end
local function has(text, needle, label)
  check(text:find(needle, 1, true) ~= nil, label .. " — missing " .. tostring(needle))
end

resetShadow()
for _, run in ipairs(l48Runs) do
  V.evaluate(run.cand, run.eq, specFor(run.ctx), nil, run.slot, totals48())
end
local sh8 = shadowStore()
check(type(sh8) == "table" and sh8.total == 8, "E1. eight pairs recorded (got "
  .. tostring(type(sh8) == "table" and sh8.total) .. ")")
check(type(sh8) == "table" and sh8.byContext.dungeon == 4 and sh8.byContext.raid == 4
  and (tonumber(sh8.byContext.leveling) or 0) == 0,
  "E1. counts per context: dungeon 4, raid 4, leveling 0")
local cellSum = 0
if type(sh8) == "table" and type(sh8.matrix) == "table" then
  for _, shipped in ipairs({ "UPGRADE", "NOT_UPGRADE", "TRADE_OFF" }) do
    local row = sh8.matrix[shipped]
    if type(row) == "table" then
      for _, n in pairs(row) do
        if type(n) == "number" then cellSum = cellSum + n end
      end
    end
  end
end
check(cellSum == 8, "E1. matrix cells add up to the total (got " .. tostring(cellSum) .. ")")
check(type(sh8) == "table" and sh8.movedTotal == 4 and #sh8.moved == 4,
  "E1. four moved pairs (the two pure-tank pairs in two contexts); fallbacks do not move"
    .. " (got movedTotal " .. tostring(type(sh8) == "table" and sh8.movedTotal) .. ")")
if type(sh8) == "table" and type(sh8.moved) == "table" and sh8.moved[1] ~= nil then
  local e = sh8.moved[1]
  check(e.cand == "Khan's Mantle" and e.worn == "Berylline Pads (pure tank words)",
    "E1. moved entry names both items (got " .. tostring(e.cand) .. " vs " .. tostring(e.worn) .. ")")
  check(e.slot == "shoulders" and e.context == "dungeon",
    "E1. moved entry carries slot and context")
  check(e.shipped == "TRADE_OFF" and e.core == CORE_EVEN,
    "E1. moved entry carries both words (got " .. tostring(e.shipped) .. " -> "
      .. tostring(e.core) .. ")")
  check(type(e.margin) == "number" and type(e.band) == "number",
    "E1. moved entry carries margin and band")
end

local report = slash("shadow")
has(report, "pairs checked: 8  (leveling 0, dungeon 4, raid 4)", "E2. report total and per-context counts")
has(report, "moved: 4 of 8", "E2. report moved count")
has(report, "transition (shipped -> core verdict):", "E2. report transition matrix header")
has(report, "TRADE_OFF -> " .. CORE_EVEN .. ": 1", "E2. matrix: dungeon pure Mantle -> about even")
has(report, "TRADE_OFF -> " .. CORE_LOSS .. ": 1", "E2. matrix: dungeon pure Cape -> net loss")
has(report, "UPGRADE -> " .. CORE_EVEN .. ": 1", "E2. matrix: raid pure Mantle -> about even")
has(report, "UPGRADE -> " .. CORE_LOSS .. ": 1", "E2. matrix: raid pure Cape -> net loss")
has(report, "TRADE_OFF -> TRADE_OFF" .. FB .. ": 2", "E2. matrix: real tooltips fallback in dungeon")
has(report, "UPGRADE -> UPGRADE" .. FB .. ": 2", "E2. matrix: real tooltips fallback in raid")
has(report, "dungeon  shoulders  Khan's Mantle vs Berylline Pads (pure tank words): TRADE_OFF -> " .. CORE_EVEN,
  "E2. moved pair line carries context, slot, names and both words")
has(report, "raid  back  Darktide Cape vs Wild Leather Cloak (pure tank words): UPGRADE -> " .. CORE_LOSS,
  "E2. moved Cape line carries names and both words")
has(report, "[margin ", "E2. moved pair line carries the margin")
has(report, "reset: /up shadow reset", "E2. report carries the reset hint")
-- The moved list prints the four moved pairs and nothing else: the fallback
-- pairs (real tooltips) are not moved, so their worn items never appear.
check(select(2, report:gsub("Khan's Mantle vs ", "")) == 2,
  "E2. the Mantle pure-tank pair is printed in both contexts")
check(select(2, report:gsub("Darktide Cape vs ", "")) == 2,
  "E2. the Cape pure-tank pair is printed in both contexts")
check(report:find("the Physician", 1, true) == nil,
  "E2. the fallback (real cloak) pair is not printed as a moved pair")
check(select(2, report:gsub("Berylline Pads", "")) == 2,
  "E2. only the pure-tank Berylline Pads appear (the real pads are fallbacks, not moved)")

-- E3: reset clears, and a bad word says so.
local cleared = slash("shadow reset")
has(cleared, "verdict shadow report cleared", "E3. /up shadow reset confirms")
check(ChestAdvisorDB.shadow == nil, "E3. reset cleared ChestAdvisorDB.shadow")
local empty = slash("shadow")
has(empty, "no Prot Paladin pairs recorded yet", "E3. an empty report says so explicitly")
has(empty, "the Protection profile only",
  "E3. the empty report names its coverage (the Protection profile only, not Defensive/Offensive)")
local bad = slash("shadow bogus")
has(bad, "usage: /up shadow [reset]", "E3. an unknown word is refused with usage")
-- L1: like every other /up subcommand, the word is case-insensitive.
resetShadow()
V.evaluate(KHAN, PURE_PADS, specFor("dungeon"), nil, "shoulders", totals48())
local mixed = slash("Shadow")
has(mixed, "pairs checked: 1", "E3. /up Shadow (mixed case) prints the report, not usage")
check(mixed:find("usage:", 1, true) == nil, "E3. /up Shadow is not refused as usage")
local upper = slash("SHADOW")
has(upper, "pairs checked: 1", "E3. /up SHADOW (uppercase) prints the report")
local mixedReset = slash("SHADOW RESET")
has(mixedReset, "verdict shadow report cleared", "E3. /up SHADOW RESET clears the report")
check(ChestAdvisorDB.shadow == nil, "E3. the case-insensitive reset cleared the store")

-- E4: the ring buffer is bounded (the last S.LIMIT moved pairs) and the report
-- shows the first S.PRINT_LIMIT of them.
local LIMIT, PRINT_LIMIT = S.LIMIT, S.PRINT_LIMIT
check(type(LIMIT) == "number" and LIMIT > 0 and type(PRINT_LIMIT) == "number" and PRINT_LIMIT > 0,
  "E4. the module publishes its limits")
resetShadow()
for i = 1, LIMIT + 5 do
  local cand = { "Khan's Mantle " .. i, "Soulbound", "Shoulder", "Leather",
    "194 Armor", "+12 Agility" }
  V.evaluate(cand, PURE_PADS, specFor("dungeon"), nil, "shoulders", totals48())
end
local shb = shadowStore()
check(type(shb) == "table" and shb.total == LIMIT + 5,
  "E4. every checked pair is counted (got " .. tostring(type(shb) == "table" and shb.total) .. ")")
check(type(shb) == "table" and #shb.moved == LIMIT,
  "E4. the buffer is bounded at S.LIMIT (got " .. tostring(type(shb) == "table" and #shb.moved) .. ")")
check(type(shb) == "table" and shb.movedTotal == LIMIT + 5,
  "E4. movedTotal keeps the real count")
if type(shb) == "table" and type(shb.moved) == "table" and #shb.moved == LIMIT then
  check(shb.moved[1].cand == "Khan's Mantle 6" and shb.moved[LIMIT].cand == "Khan's Mantle " .. (LIMIT + 5),
    "E4. the buffer holds the LAST S.LIMIT moved pairs (oldest dropped first) — got "
      .. tostring(shb.moved[1].cand) .. " .. " .. tostring(shb.moved[LIMIT].cand))
end
local boundReport = slash("shadow")
has(boundReport, "pairs checked: " .. (LIMIT + 5) .. "  (leveling 0, dungeon " .. (LIMIT + 5) .. ", raid 0)",
  "E4. the bounded report prints the total and context counts")
has(boundReport, ("showing %d of %d buffered, %d moved in total"):format(PRINT_LIMIT, LIMIT, LIMIT + 5),
  "E4. the report states how many of the buffered moved pairs it shows")
check(select(2, boundReport:gsub("Khan's Mantle %d+ vs ", "")) == PRINT_LIMIT,
  "E4. the report prints the first S.PRINT_LIMIT moved pairs (got "
    .. tostring(select(2, boundReport:gsub("Khan's Mantle %d+ vs ", ""))) .. ")")

-- E5: the report survives /reload. The client persists ChestAdvisorDB
-- (SavedVariablesPerCharacter) and the next session restores it; here the
-- same thing is done by snapshotting the save, dropping the addon globals and
-- loading the whole stack again into a fresh pkg table against the snapshot.
resetShadow()
for _, run in ipairs(l48Runs) do
  V.evaluate(run.cand, run.eq, specFor(run.ctx), nil, run.slot, totals48())
end
local before = slash("shadow")
check(type(before) == "string" and before:find("pairs checked: 8  (leveling 0, dungeon 4, raid 4)", 1, true) ~= nil,
  "E5. pre-reload report has the 8 pairs")
local function deepCopy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, val in pairs(v) do t[k] = deepCopy(val) end
  return t
end
local saved = deepCopy(ChestAdvisorDB)
-- Simulate the reload: the addon's globals go away, the saved table comes back.
_G.Verdict = nil
_G.ChestAdvisor = nil
_G.StatForge = nil
_G.TouchstoneSkip = nil
_G.MightiePackTouchstoneSkip = nil
ChestAdvisorDB = saved
pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg
local CA2 = loadStack(pkg)
local V2 = _G.Verdict
local S2 = pkg.VerdictShadow
check(type(CA2) == "table" and type(V2) == "table" and type(S2) == "table",
  "E5. the stack reloads into a fresh session")
check(type(V2) == "table" and V2.verdictShadow == S2 and V2.__verdictShadowWrapped == true,
  "E5. the reloaded comparator is wrapped by the reloaded shadow")
local shR = shadowStore()
check(type(shR) == "table" and shR.total == 8 and shR.movedTotal == 4 and #shR.moved == 4,
  "E5. the saved store is still there after the reload (total 8, moved 4) — got total "
    .. tostring(type(shR) == "table" and shR.total))
local after = slash("shadow")
check(after:find("pairs checked: 8", 1, true) ~= nil and after:find("moved: 4 of 8", 1, true) ~= nil,
  "E5. /up shadow prints the same counts after the reload")
check(after == before, "E5. the report is byte-identical after the reload")
-- And the reloaded module keeps writing to the SAME store.
V2.evaluate(KHAN, PURE_PADS, specFor("dungeon"), nil, "shoulders", totals48())
check(type(shR) == "table" and shR.total == 9 and shR.byContext.dungeon == 5,
  "E5. a new pair after the reload continues the saved counts (total 9, dungeon 5) — got "
    .. tostring(type(shR) == "table" and shR.total))

-- ── F: a real scan records the pair (the live wiring, not just evaluate) ────
do
  S2.reset()
  -- One Prot Paladin shoulder in the bag against the worn pure-tank pads:
  -- the S0 §7 Mantle pure-tank pair in dungeon, through ChestAdvisor.scan().
  local WORN_LINK = "|cnIQ3:|Hitem:9102::::::::70:1::::::|h[Berylline Pads (pure tank words)]|h|r"
  local CAND_LINK = "|cnIQ3:|Hitem:9002::::::::70:1::::::|h[Khan's Mantle]|h|r"
  local LINES = {
    [CAND_LINK] = KHAN,
    [WORN_LINK] = PURE_PADS,
  }
  local function instant(id)
    return id, "Item " .. tostring(id), nil, "INVTYPE_SHOULDER", 0, 4, 1
  end
  C_Item = {
    GetItemInfoInstant = instant,
    GetItemInfo = function(link)
      local lines = LINES[link]
      return lines and lines[1] or nil, link, 3, 48, 1, "Armor", "Leather",
        1, "INVTYPE_SHOULDER", nil, 500
    end,
    GetItemStats = function() return {} end,
  }
  C_PlayerInfo = { CanUseItem = function() return true end }
  C_Container = {
    GetContainerNumSlots = function(bag) if bag == 0 then return 1 end return 0 end,
    GetContainerItemInfo = function(bag, slot)
      if bag == 0 and slot == 1 then return { hyperlink = CAND_LINK, itemID = 9002 } end
      return nil
    end,
  }
  C_TooltipInfo = {
    GetHyperlink = function(link)
      local lines = LINES[link]
      if lines == nil then return nil end
      return { lines = lines }
    end,
  }
  function GetInventoryItemLink(unit, slot)
    if unit == "player" and slot == 3 then return WORN_LINK end
    return nil
  end
  CA2._totals = function() return totals48() end
  ChestAdvisorDB.gearFor = "prot"
  ChestAdvisorDB.context = "dungeon"

  local function scanOnce()
    CA2._invalidateJudgements("shadow spec scan")
    local rows = CA2.scan()
    if type(rows) ~= "table" then return nil end
    return rows[CAND_LINK]
  end

  -- Unarmed scan: the shipped row is the reference.
  S2.armed = false
  local row0 = scanOnce()
  S2.armed = true
  check(ChestAdvisorDB.shadow == nil, "F. an unarmed scan records nothing")
  local row1 = scanOnce()
  check(type(row1) == "table", "F. the scan judged the Prot Paladin shoulder")
  if type(row1) == "table" and type(row0) == "table" then
    check(row1.verdict == row0.verdict and row1.reason == row0.reason,
      "F. the armed scan's row is the unarmed row (verdict, reason) — got "
        .. tostring(row1.verdict) .. " vs " .. tostring(row0.verdict))
    check(row1.verdict == "TRADE_OFF", "F. the shipped row is the S0 §7 dungeon word TRADE_OFF (got "
      .. fmt(row1.verdict, row1.reason) .. ")")
  end
  local shS = type(ChestAdvisorDB) == "table" and ChestAdvisorDB.shadow or nil
  check(type(shS) == "table" and shS.total >= 1,
    "F. the scan recorded at least one pair through the wrapped evaluate (total "
      .. tostring(type(shS) == "table" and shS.total) .. ")")
  if type(shS) == "table" then
    local row = type(shS.matrix) == "table" and shS.matrix.TRADE_OFF or nil
    check(type(row) == "table" and (tonumber(row[CORE_EVEN]) or 0) >= 1,
      "F. the scanned Mantle pure-tank pair records the core verdict 'about even'")
    check((tonumber(shS.byContext.dungeon) or 0) >= 1,
      "F. the scan recorded it under the dungeon context")
    check(type(shS.moved) == "table" and #shS.moved >= 1
      and shS.moved[#shS.moved].cand == "Khan's Mantle",
      "F. the scan's moved pair names the candidate item")
  end
end

-- ── G: live-shape totals add no client read per pair ────────────────
-- The card's constraint: "no new API calls; reuse what evaluate already has".
-- On a live character `ChestAdvisor._totals()` carries NO `tank` block (the
-- S0 fixture above supplied one), so `Tank.judge` would call its own
-- `Tank.ReadTotals` reader — ~9 client reads — on EVERY observed pair. The
-- shadow must reuse the snapshot the model already took in this evaluate
-- (`Tank._cachedTank`), or take at most ONE snapshot per epoch.
do
  local T2 = type(pkg) == "table" and type(pkg.Models) == "table" and pkg.Models.Tank or nil
  check(type(T2) == "table" and type(T2.ReadTotals) == "function",
    "G. the reloaded Tank model is reachable")
  local reads = {}
  local function bump(name) reads[name] = (reads[name] or 0) + 1 end
  local function resetReads() for k in pairs(reads) do reads[k] = nil end end
  local function totalReads() local n = 0 for _, v in pairs(reads) do n = n + v end return n end
  -- The client the Tank reader reads, carrying the L48 sheet numbers (the
  -- same values as totals48().tank), every call counted.
  local rr = 48 / 47
  UnitHealthMax = function() bump("UnitHealthMax") return 15 * 190 * rr end
  UnitArmor = function() bump("UnitArmor") return 3100, 3100 * rr end
  UnitLevel = function(unit) bump("UnitLevel") if unit == "player" then return 48 end end
  UnitDefense = function() bump("UnitDefense") return 240, 0 end
  GetDodgeChance = function() bump("GetDodgeChance") return 75 * rr / (20 * 48 / 60) end
  GetParryChance = function() bump("GetParryChance") return 5 end
  GetBlockChance = function() bump("GetBlockChance") return 5 end
  GetShieldBlock = function() bump("GetShieldBlock") return 0.9 * 48 end
  UnitHPPerStamina = function() bump("UnitHPPerStamina") return 15 end
  local function liveTotals()
    local t = totals48()
    t.tank = nil
    return t
  end

  -- G1. A pair the shipped path already runs the model on (pure-tank Mantle:
  -- dungeon TRADE_OFF, raid UPGRADE): the shipped trade-off/veto call takes
  -- the snapshot inside its own judge call; the shadow reuses it -> 0 reads.
  for _, ctx in ipairs({ "dungeon", "raid" }) do
    S2.reset()
    T2._cachedTank = nil
    S2.armed = false
    resetReads()
    local v0 = V2.evaluate(KHAN, PURE_PADS, specFor(ctx), nil, "shoulders", liveTotals())
    local unarmed = totalReads()
    check(unarmed > 0, "G1(" .. ctx .. "). the unarmed evaluate reaches the tank snapshot (got "
      .. unarmed .. " reads)")
    T2._cachedTank = nil
    S2.armed = true
    resetReads()
    local v1 = V2.evaluate(KHAN, PURE_PADS, specFor(ctx), nil, "shoulders", liveTotals())
    local armed = totalReads()
    check(v1 == v0, "G1(" .. ctx .. "). the shipped word is unchanged with live-shape totals (got "
      .. tostring(v1) .. " vs " .. tostring(v0) .. ")")
    check(armed == unarmed, "G1(" .. ctx .. "). armed adds no client read to a pair the shipped"
      .. " path already ran the model on (unarmed " .. unarmed .. ", armed " .. armed .. ")")
    check(unarmed < 20, "G1(" .. ctx .. "). the unarmed pair takes ONE snapshot, not a re-read per"
      .. " word (got " .. unarmed .. " reads)")
    local cells = allCells()
    local want = (ctx == "dungeon" and "TRADE_OFF" or "UPGRADE") .. "|" .. CORE_EVEN .. "=1"
    check(#cells == 1 and cells[1] == want, "G1(" .. ctx .. "). the snapshot gives the priced core"
      .. " verdict, not fallback — expected " .. want .. ", got " .. table.concat(cells, "; "))
  end

  -- G2. A pair the shipped path decides without the model (a worse belt ->
  -- shipped NOT_UPGRADE): the first observed pair of an epoch takes ONE
  -- snapshot; the next pair in the same epoch takes none.
  local WORN_BELT = { "Sturdy Belt", "Soulbound", "Waist", "Leather", "60 Armor", "+10 Stamina" }
  local CAND_BELT = { "Torn Belt", "Soulbound", "Waist", "Leather", "30 Armor", "+3 Stamina" }
  -- The same pair with a supplied tank block (the S0 fixture shape): the
  -- reference core verdict the snapshot path must match.
  S2.reset()
  T2._cachedTank = nil
  S2.armed = true
  V2.evaluate(CAND_BELT, WORN_BELT, specFor("dungeon"), nil, "waist", totals48())
  local refCells = allCells()
  -- Unarmed with live-shape totals: no model call, no snapshot.
  S2.reset()
  T2._cachedTank = nil
  S2.armed = false
  resetReads()
  local vb0 = V2.evaluate(CAND_BELT, WORN_BELT, specFor("dungeon"), nil, "waist", liveTotals())
  local beltBase = totalReads()
  check(vb0 == "NOT_UPGRADE", "G2. the shipped word for the worse belt is NOT_UPGRADE (got "
    .. tostring(vb0) .. ")")
  check(ChestAdvisorDB.shadow == nil, "G2. the unarmed worse-belt call records nothing")
  -- First armed pair of a fresh epoch: one snapshot on top of the shipped read.
  T2._cachedTank = nil
  S2.armed = true
  resetReads()
  local vb1 = V2.evaluate(CAND_BELT, WORN_BELT, specFor("dungeon"), nil, "waist", liveTotals())
  local firstReads = totalReads()
  check(vb1 == vb0, "G2. the shipped word is unchanged armed (got " .. tostring(vb1) .. ")")
  check(firstReads == beltBase + 9,
    "G2. the first observed pair of an epoch takes ONE tank snapshot on top of the shipped read"
      .. " (base " .. beltBase .. ", armed " .. firstReads .. ", want base + 9)")
  local beltCells = allCells()
  check(#beltCells == 1 and refCells[1] == beltCells[1]
    and beltCells[1] == "NOT_UPGRADE|" .. CORE_LOSS .. "=1",
    "G2. the snapshot prices the pair exactly as a supplied tank block: NOT_UPGRADE -> net loss,"
      .. " not fallback (got " .. table.concat(beltCells, "; ") .. ")")
  check(type(ChestAdvisorDB.shadow) == "table" and ChestAdvisorDB.shadow.total == 1,
    "G2. the first pair is recorded once")
  -- Second pair in the same epoch: the snapshot is reused -> zero extra reads.
  resetReads()
  local vb2 = V2.evaluate(CAND_BELT, WORN_BELT, specFor("dungeon"), nil, "waist", liveTotals())
  local secondReads = totalReads()
  check(vb2 == vb0, "G2. the second pair's shipped word is unchanged (got " .. tostring(vb2) .. ")")
  check(secondReads == beltBase,
    "G2. the next pair in the same epoch adds NO client read (base " .. beltBase
      .. ", got " .. secondReads .. ")")
  local sh2 = ChestAdvisorDB.shadow
  check(type(sh2) == "table" and sh2.total == 2 and sh2.byContext.dungeon == 2,
    "G2. the second pair is recorded too (total 2, dungeon 2) — got "
      .. tostring(type(sh2) == "table" and sh2.total))
  -- No moved pair: both shipped and core are NOT_UPGRADE.
  check(type(sh2) == "table" and sh2.movedTotal == 0 and #sh2.moved == 0,
    "G2. a NOT_UPGRADE -> net loss pair is counted but not moved")

  -- G3. When the tank read cannot answer (here hp is unreadable; in the client
  -- that is combat with no cache, a secret value or an incomplete read), the
  -- shadow attempts the snapshot ONCE and lets judge refuse — it never re-reads
  -- inside the judge call too — and the pair records fallback.
  UnitHealthMax = function() bump("UnitHealthMax") return nil end
  S2.reset()
  T2._cachedTank = nil
  S2.armed = false
  resetReads()
  local vf0 = V2.evaluate(CAND_BELT, WORN_BELT, specFor("dungeon"), nil, "waist", liveTotals())
  local failBase = totalReads()
  T2._cachedTank = nil
  S2.armed = true
  resetReads()
  local vf1 = V2.evaluate(CAND_BELT, WORN_BELT, specFor("dungeon"), nil, "waist", liveTotals())
  local failReads = totalReads()
  check(vf1 == vf0, "G3. the shipped word is unchanged when the tank read fails (got "
    .. tostring(vf1) .. ")")
  check(failReads == failBase + 9,
    "G3. a failed snapshot is attempted ONCE per pair, not twice (base " .. failBase
      .. ", armed " .. failReads .. ", want base + 9)")
  local failCells = allCells()
  check(#failCells == 1 and failCells[1] == "NOT_UPGRADE|NOT_UPGRADE" .. FB .. "=1",
    "G3. no snapshot -> the shipped word, marked fallback (got "
      .. table.concat(failCells, "; ") .. ")")
end

print(("touchstone_verdict_shadow_spec: %d checks, %d failed"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
