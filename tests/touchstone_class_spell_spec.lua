-- tests/touchstone_class_spell_spec.lua — K4 (card t_bf5c0d4f):
-- a non-Paladin healer is never priced with the Paladin's measured spell.
--
-- THE BUG, AS THE AUDIT FOUND IT (`8a822bf`, finding K4). `Arbitration.SPELL_RECORDS`
-- ships exactly one measured record — Holy Light rank 5, level 34, measured on the
-- owner's PALADIN. `ChestAdvisor._totals` → `readTotals` chose a record by LEVEL only
-- and then asked the client for that spell's cost and cast time. Nothing asked
-- whether the character is the class the record was measured on. The offline harness
-- priced a Restoration Druid with Holy Light and the model answered UPGRADE
-- (`resto_totals_spell=Holy Light id=19939`, `resto_model_state=UPGRADE`) — a trade
-- judged on a heal the character cannot cast.
--
-- WHAT THIS SPEC DRIVES (K6: the real path, not a seam). Every leg below goes
-- through the SHIPPED functions:
--
--     ChestAdvisor._totals()                      the real edge, the real readTotals
--       → Verdict.compareWeapon(...)              the real comparator
--         → Verdict.arbitrate(...)                the real seam
--           → Arbitration.judge(...)              the real model, its own refusal ladder
--
-- The only thing mocked is the CLIENT (`UnitClass`, `C_Spell.*`, the stat reads) —
-- the world the code runs in, not the code under test. `C_Spell` is deliberately
-- PERMISSIVE: it answers cost and cast time for ANY spell id, which is the harness
-- shape the audit recorded, and the client shape that must not be able to price a
-- Druid. A spec that made the client refuse would be testing the client.
--
-- THE LEGS:
--   A. Restoration Druid, level 34 (the audit's case): no Holy Light record may be
--      used, and the real model must decline BY NAME through the real ladder.
--   B. Holy Priest, level 34: a second non-Paladin healer, same contract.
--   C. PALADIN, level 34 (the control): the same client stub must still yield Holy
--      Light and the model must still PRICE the paladin's pair (a Sidegrade on
--      the control pair) — the gate is class-selective, not a blanket refusal
--      that would silently disable every healer judgement.
--   D. CLASS UNKNOWN (`UnitClass` says nothing): fail closed — no record is used and
--      no class is invented.
--   E. The pack's ownership table claims EVERY record the pin ships, so a re-sync
--      that adds a measured spell cannot silently re-open the hole.
--
-- WHY A, B AND C RUN IN THEIR OWN PROCESS. `classToken()` caches the player's class
-- once per load (it cannot change in a live session), so one process can only be one
-- class. Each class leg re-runs this same file with TS_CLASS_LEG set, and the parent
-- reads the child's own "N check(s), K failed" line — the idiom the healer spec's
-- mutation legs already use. A child that prints no such line is a failure.
--
-- Run from the repo root:  lua5.1 tests/touchstone_class_spell_spec.lua
-- TS_ADVISOR_SRC / TS_ARBITRATION_SRC point the same assertions at other copies.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
-- IMP-04: leg overrides arrive as CLI args (--leg=, --verdict-src=, ...)
-- so child legs spawn identically under cmd.exe and sh; the TS_* env vars
-- are still honoured as a fallback (CLI wins).
local IS_WIN = package.config:sub(1, 1) == "\\"
-- Prefix compare, not a pattern: `name` contains hyphens, and a bare `-`
-- in a Lua pattern is a quantifier, so embedding it silently never matched
-- `--verdict-src=` and the leg guard below stayed off (legs re-spawned).
local function cliArg(name)
  local prefix = "--" .. name .. "="
  for i = 1, #arg do
    local a = arg[i]
    if a:sub(1, #prefix) == prefix then
      local v = a:sub(#prefix + 1)
      if #v >= 2 and v:sub(1, 1) == '"' and v:sub(-1) == '"' then v = v:sub(2, -2) end
      if v ~= "" then return v end
    end
  end
  return nil
end
local function qPath(s)
  if IS_WIN then return '"' .. s .. '"' end
  return ("%q"):format(s)
end
local function cdCmd(dir) return IS_WIN and ("cd /d " .. qPath(dir)) or ("cd " .. qPath(dir)) end
-- F2 (Ruth PR 488): the interpreter is quoted exactly like the leg paths
-- already are — the installed Lua sits under "Program Files", so arg[-1]
-- carries a space and an unquoted command name dies there before the leg runs.
local LUA_EXE = qPath((arg and arg[-1]) or "lua5.1")
local VERDICT_SRC = os.getenv("TS_VERDICT_SRC") or (TOUCH .. "ChestAdvisor/Verdict.lua")
local ADVISOR_SRC = os.getenv("TS_ADVISOR_SRC") or (TOUCH .. "ChestAdvisor/ChestAdvisor.lua")
local ARB_SRC = os.getenv("TS_ARBITRATION_SRC") or (TOUCH .. "ChestAdvisor/Arbitration.lua")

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
ChestAdvisorDB = { gearFor = "resto", context = "raid", role = {} }
local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

-- ── the client, permissively, as the audit's harness answered it ─────────────
local player = { className = "Druid", token = "DRUID", id = 11, level = 34, name = "Droodle" }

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
  local v = ({ 50, 40, 60, 101, 80 })[i]
  if v == nil then return nil end
  return v, v, 0, 0
end
function UnitPowerMax(unit, kind, unmodified) return 2060 end
function GetManaRegen() return 18.6, 5.5885 end
function GetSpellCritChance() return 6.38 end
function GetSpellBonusHealing() return 36 end
function UnitSpellHaste(unit) return 0 end
function UnitHPPerStamina(unit) return 10 end
function UnitArmor(unit) return 200, 240 end
_G.Enum = { PowerType = { Mana = 0 } }
_G.C_PaperDollInfo = { GetArmorEffectiveness = function(armor, level) return 0.05 end }

-- THE CLIENT THAT ANSWERS ANY SPELL. `C_Spell.GetSpellPowerCost` describes a spell
-- ID, not the player's spellbook: it can hand back a Paladin heal to a Druid, on a
-- live client as much as in this harness. The class gate must not depend on it.
_G.C_Spell = {
  GetSpellPowerCost = function(spellID)
    return { { cost = 190, type = 0, costPercent = false } }
  end,
  GetSpellInfo = function(spellID)
    return { castTime = 2500 }
  end,
}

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
loadPath(ARB_SRC, "Arbitration.lua")
loadPath(ADVISOR_SRC, "ChestAdvisor.lua")

local CA, V, ARB = _G.ChestAdvisor, _G.Verdict, _G.Arbitration
if type(CA) ~= "table" or type(V) ~= "table" or type(ARB) ~= "table" then
  io.stderr:write("FAIL: the vendored tree did not load\n")
  os.exit(1)
end
pcall(CA.Enable)
check(type(CA._totals) == "function", "ChestAdvisor._totals is the shipped read")

local HOLY_LIGHT_ID, HOLY_LIGHT_NAME = 19939, "Holy Light"

-- ── the pairs ────────────────────────────────────────────────────────────────
-- A/B pair (Nov 30 re-base, top-stat rollout): Healing Power EQUAL on both
-- swords — the owner's original pair gained Healing, which every healer's
-- top-stat rule now decides at the strict layer before the model is asked.
--
-- RE-BASED AGAIN the same day, on Review's audit catch: the first re-base
-- traded Crit and Intellect against Spirit and Stamina, but Crit is a stat
-- the healer model does not price — so with the K4 bug restored (a record
-- chosen with no class gate), the pair declined as `moves_unpriced` before
-- the spell question was ever reached, and the legs' verdict, Trade-off
-- and declined checks all passed on the wrong refusal. The pair now moves
-- only stats the model prices: Intellect gained, Stamina lost, Spirit and
-- Healing equal. The highest moved tier is the Intellect gain under both
-- the Resto Druid and Holy Priest orders, so the strict layer reads a
-- Trade-off and the model is asked; given a spell it PRICES the pair (on
-- these totals, an Upgrade), so without one the only possible answer is
-- the no_spell refusal the legs measure. A pair that can decline for any
-- other reason cannot prove this refusal.
local ZWEI = { "Polished ZweiHander of Healing", "Two-Hand  Sword",
  "37 - 57 Damage  Speed 3.60", "(13.1 damage per second)", "+12 Intellect", "+8 Spirit",
  "Equip: Increases healing done by up to 34 for all magical spells and effects" }
local WOLF = { "Wolfsbane", "Two-Hand  Sword", "69 - 105 Damage  Speed 3.40",
  "(25.6 damage per second)", "+9 Stamina", "+6 Intellect", "+8 Spirit",
  "Equip: Increases healing done by up to 34 for all magical spells and effects" }
-- Control pair (leg C): +6 Intellect against −8 Spirit, Healing equal — a
-- Trade-off the paladin's own model prices (Sidegrade on these totals).
local CTRL_ZWEI = { "Polished ZweiHander of Healing", "Two-Hand  Sword",
  "37 - 57 Damage  Speed 3.60", "(13.1 damage per second)", "+15 Intellect",
  "Equip: Increases healing done by up to 34 for all magical spells and effects" }
local CTRL_WOLF = { "Wolfsbane", "Two-Hand  Sword", "69 - 105 Damage  Speed 3.40",
  "(25.6 damage per second)", "+9 Intellect", "+8 Spirit",
  "Equip: Increases healing done by up to 34 for all magical spells and effects" }

-- A totals read is cached per judgement epoch; each leg asks about a different
-- character, so each leg drops the cache the way a new epoch would.
local function readTotalsFor(classTab, gearFor, context)
  player.className, player.token, player.id = classTab.name, classTab.token, classTab.id
  ChestAdvisorDB.gearFor, ChestAdvisorDB.context, ChestAdvisorDB.role = gearFor, context, {}
  CA._totalsCache = nil
  CA._totalsWhy = nil
  return CA._totals()
end

local function isHolyLight(spell)
  if type(spell) ~= "table" then return false end
  if spell.id == HOLY_LIGHT_ID or spell.spellID == HOLY_LIGHT_ID then return true end
  return spell.name == HOLY_LIGHT_NAME
end

-- The model path, asked the way a hover asks it: the shipped comparator, the
-- shipped seam, the shipped model — with the totals the shipped edge just read.
local function judgePair(totals, cand, worn)
  local spec = CA.buildSpec()
  local v, r, d = V.compareWeapon(cand or ZWEI, worn or WOLF, true, spec, true, nil, nil, totals)
  return v, r, d, spec
end

-- ── A/B: a non-Paladin healer must never be priced with the paladin spell ────
local function noHolyLightLeg(label, classTab, gearFor, expectedClass)
  local totals, why = readTotalsFor(classTab, gearFor, "raid")
  print(("K4. %-22s totals=%s why=%s class=%s spell=%s"):format(
    label, type(totals), tostring(why),
    tostring(type(totals) == "table" and totals.class),
    tostring(type(totals) == "table" and totals.spell and totals.spell.name)))

  check(type(totals) == "table", label .. ": the real totals read answers a table (got "
    .. tostring(totals) .. ", why " .. tostring(why) .. ")")
  if type(totals) ~= "table" then return end

  -- 1. NO HOLY LIGHT RECORD IS USED.
  check(not isHolyLight(totals.spell), label .. ": Holy Light is not offered as this"
    .. " character's spell (got " .. tostring(totals.spell and totals.spell.name) .. ")")
  if totals.spell ~= nil then
    -- ...and anything it DOES offer must be a record claimed for this class.
    local claim = type(CA._spellRecordClass) == "function" and CA._spellRecordClass(totals.spell) or nil
    check(claim == expectedClass, label .. ": the spell actually used belongs to "
      .. expectedClass .. " (got " .. tostring(claim) .. " for "
      .. tostring(totals.spell.name) .. ")")
    check(type(totals.spell.cost) == "number" and totals.spell.cost > 0,
      label .. ": a spell that is offered carries a cost")
  end
  check(totals.class == expectedClass,
    label .. ": the totals say which class they were read for (got "
      .. tostring(totals.class) .. ")")
  -- ...and the totals carry the explanation the advisor wrote for the
  -- missing spell, naming this class. (The advisor's own comment claims
  -- this spec asserts that text; until this leg it never did.)
  check(type(totals.spellWhy) == "string"
      and totals.spellWhy:find("no measured spell for " .. expectedClass, 1, true) ~= nil,
    label .. ": the totals explain the missing spell by name (got "
      .. tostring(totals.spellWhy) .. ")")

  -- 2. THE MODEL DECLINES BY NAME, and never upgrades on the paladin spell.
  local spec = CA.buildSpec()
  check(spec.class == expectedClass, label .. ": the spec is the " .. expectedClass
    .. " spec (got " .. tostring(spec.class) .. ")")
  check(V.healingContext(spec) == true, label .. ": the pair is a healing evaluation")
  local v, r, d = judgePair(totals)
  print(("K4. %-22s model=%s  %s"):format(label, tostring(v), tostring(r)))
  check(v ~= "UPGRADE", label .. ": a character with no measured spell is never an Upgrade"
    .. " (got " .. tostring(v) .. ")")
  check(v == "TRADE_OFF", label .. ": a refusal keeps the Trade-off word (got "
    .. tostring(v) .. ")")
  local arb = type(d) == "table" and d.arbitration or nil
  check(type(arb) == "table" and arb.declined == true,
    label .. ": the model says it declined (got " .. tostring(type(arb)) .. ")")
  check(type(arb) == "table" and arb.cause == "no_spell",
    label .. ": the refusal carries its NAMED cause (got "
      .. tostring(type(arb) == "table" and arb.cause) .. ")")
  check(type(r) == "string"
      and r:find("Healer model: the representative spell cannot be resolved", 1, true) ~= nil,
    label .. ": the reason prints the model's own refusal (got " .. tostring(r) .. ")")
  check(type(r) ~= "string" or r:find(HOLY_LIGHT_NAME, 1, true) == nil,
    label .. ": the answer never names the paladin spell (got " .. tostring(r) .. ")")
end

-- ── C: the control — a Paladin keeps its own measured spell ─────────────────
local function paladinControlLeg()
  local totals, why = readTotalsFor({ name = "Paladin", token = "PALADIN", id = 2 }, "holy", "raid")
  print(("K4. %-22s totals=%s class=%s spell=%s cost=%s castMs=%s"):format(
    "Holy Paladin (control)", type(totals),
    tostring(type(totals) == "table" and totals.class),
    tostring(type(totals) == "table" and totals.spell and totals.spell.name),
    tostring(type(totals) == "table" and totals.spell and totals.spell.cost),
    tostring(type(totals) == "table" and totals.spell and totals.spell.castTimeMs)))
  check(type(totals) == "table", "C: the paladin totals read answers a table (why "
    .. tostring(why) .. ")")
  if type(totals) ~= "table" then return end
  check(type(totals.spell) == "table" and totals.spell.id == HOLY_LIGHT_ID,
    "C: the paladin still gets Holy Light, its own measured record (got "
      .. tostring(totals.spell and totals.spell.name) .. ")")
  check(type(totals.spell) == "table" and totals.spell.cost == 190
    and totals.spell.castTimeMs == 2500,
    "C: the client's cost and cast time are still read for it")
  local v, r, d = judgePair(totals, CTRL_ZWEI, CTRL_WOLF)
  print(("K4. %-22s model=%s  %s"):format("Holy Paladin (control)", tostring(v), tostring(r)))
  check(v == "TRADE_OFF", "C: the control pair stays a Trade-off for the strict layer (got "
    .. tostring(v) .. ")")
  local arb = type(d) == "table" and d.arbitration or nil
  check(type(arb) == "table" and arb.state == "SIDEGRADE" and arb.declined ~= true,
    "C: and the model PRICES it — a Sidegrade answer, not the named refusal the other "
      .. "classes get (got " .. tostring(type(arb)) .. ")")
end

-- ── D: the class the client will not name — fail closed ─────────────────────
local function classUnknownLeg()
  player.className, player.token, player.id = nil, nil, nil
  ChestAdvisorDB.gearFor, ChestAdvisorDB.context = "resto", "raid"
  CA._totalsCache = nil
  local totals, why = CA._totals()
  print("K4. class unknown         totals=" .. type(totals) .. " spell="
    .. tostring(type(totals) == "table" and totals.spell and totals.spell.name))
  check(type(totals) == "table", "D: an unnamed class still yields a totals shape (why "
    .. tostring(why) .. ")")
  if type(totals) ~= "table" then return end
  check(not isHolyLight(totals.spell), "D: no record is used when the class is unknown")
  check(totals.class == nil, "D: no class is invented (got " .. tostring(totals.class) .. ")")
  check(type(totals.spellWhy) == "string"
      and totals.spellWhy:find("did not name this character's class", 1, true) ~= nil,
    "D: the totals say why no spell was read (got " .. tostring(totals.spellWhy) .. ")")
end

-- ── E: every record the pin ships is claimed by the pack's ownership table ───
local function recordClaimsLeg()
  local recs = type(ARB.SPELL_RECORDS) == "table" and ARB.SPELL_RECORDS or {}
  check(#recs > 0, "E: the pin still ships a measured record")
  check(type(CA._spellRecordClass) == "function",
    "E: the pack publishes which class a measured record belongs to")
  if type(CA._spellRecordClass) ~= "function" then return end
  for i = 1, #recs do
    local rec = recs[i]
    local claim = CA._spellRecordClass(rec)
    check(type(claim) == "string" and claim ~= "",
      "E: record " .. tostring(rec and rec.spellID) .. " (" .. tostring(rec and rec.name)
        .. ") is claimed by a class; got " .. tostring(claim)
        .. ". A new measured record needs an entry in ChestAdvisor.lua's SPELL_CLASS table.")
  end
  -- And the claim is not a rubber stamp: an id the pack never measured has no owner.
  check(CA._spellRecordClass({ spellID = 1, name = "Not measured" }) == nil,
    "E: an id the pack never measured is not claimed for anyone")
end

-- ── dispatch ────────────────────────────────────────────────────────────────
local LEG = cliArg("leg") or os.getenv("TS_CLASS_LEG")
if LEG == "DRUID" then
  noHolyLightLeg("Restoration Druid", { name = "Druid", token = "DRUID", id = 11 }, "resto", "DRUID")
elseif LEG == "PRIEST" then
  noHolyLightLeg("Holy Priest", { name = "Priest", token = "PRIEST", id = 5 }, "holy", "PRIEST")
elseif LEG == "PALADIN" then
  paladinControlLeg()
else
  -- The parent: the legs that need no particular class, then one child per class.
  classUnknownLeg()
  recordClaimsLeg()
  -- (The old F2 check here — LUA_EXE starts with a quote — was a
  -- tautology: qPath put the quote there by construction, so it could
  -- never fail. The baseline leg run below is the real proof the
  -- interpreter command works. #488 nit 11.)
  local function runLeg(leg)
    local cmd = cdCmd(root) .. " && " .. LUA_EXE
      .. " tests/touchstone_class_spell_spec.lua --leg=" .. leg .. " 2>&1"
    local p = io.popen(cmd)
    local out = p and p:read("*a") or ""
    if p then p:close() end
    local n, k
    for a, b in out:gmatch("(%d+) check%(s%), (%d+) failed") do n, k = tonumber(a), tonumber(b) end
    for line in out:gmatch("[^\n]+") do
      if line:match("^K4%.") or line:match("^FAIL") then print(line) end
    end
    return n, k, out
  end
  for _, leg in ipairs({ "DRUID", "PRIEST", "PALADIN" }) do
    local n, k, out = runLeg(leg)
    check(n ~= nil and n > 0, "the " .. leg .. " leg ran and reported its own checks —"
      .. " no such line is a failure, never a kill. Output:\n" .. out:sub(-400))
    check(k == 0, "the " .. leg .. " leg reported 0 failed (got "
      .. tostring(k) .. " of " .. tostring(n) .. ")")
  end
end

print(("%d check(s), %d failed"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
