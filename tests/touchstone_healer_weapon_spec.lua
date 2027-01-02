-- tests/touchstone_healer_weapon_spec.lua — the healer weapon seam
-- (fk/healer-weapon-verdict; advisor ruling (e)+(a), Mightie's go 2026-11-22).
--
-- THE OWNER'S PAIR, at his character's level (34, not the item's 21):
--   hovered  Polished ZweiHander of Healing — 2H sword, 37-57, speed 3.60,
--            +9 Intellect, Equip: +34 healing / +11 spell damage
--   equipped Wolfsbane — 2H sword, 69-105, speed 3.40, +9 Stamina, +10 Intellect,
--            Chance on hit: 39-59 Holystorm, Enchanted: Weapon Damage +5
--
-- Before the seam, Holy's order-only weapon branch returned straight out of
-- Verdict.orderVerdict: Conservative Pareto read +34 Healing against -1 Intellect
-- as TRADE_OFF and the healer model was never asked (Verdict.arbitrate: 0 calls).
--
-- RE-BASED Nov 30, 2026 (top-stat rollout, Mightie's ruling: "All classes
-- should prioritize their top stats"). The owner's pair gains Healing Power,
-- Holy's top stat, so the strict layer now decides it — Upgrade, model never
-- asked (leg R). The seam legs below run on a Healing-EQUAL pair built to
-- reach the model the way the owner's pair used to: +30 Intellect against
-- −31 Spirit, the worn sword keeping the proc and the enchant so the
-- disclosure clause is the same bytes. On the harness totals the model
-- answers SIDEGRADE on that pair in every context (the Int/Spirit exchange
-- sits inside its band) — which is the post-rollout shape of this seam: the
-- decisive pairs are decided by the top-stat rule, and the model is left
-- the close ones.
--
-- What this spec pins, on the SHIPPED bytes:
--   A. HEALING EVALUATION. Gear-for Holy with Role clear in Dungeon and Raid, and
--      with Role Spell in Leveling: the pair reaches the model. The model is asked once, on the healing view (Weapon DPS,
--      Weapon Speed and Spell Damage left out, Stamina kept as survival data),
--      and the answer names what it did not count — "not counted for healing",
--      never "worthless" — and what the swap gives up.
--   R. THE OWNER'S PAIR under the Nov 30 ruling: a top-stat (Healing Power)
--      gain is decided at the strict layer — Upgrade, the model not asked.
--   B. THE SURFACE. The same row through ChestAdvisor.tooltipLines: the word is
--      Sidegrade (the model's answer) and the engine's clause survives the
--      renderer whole.
--   C. A DECLINE STAYS AMBER AND SAYS WHY: sizes ("+30 Intellect vs −31
--      Spirit") and the model's own cause sentence.
--   L. LEVELING WITH ROLE CLEAR (Review round 1): the pre-seam Trade-off stands,
--      the model is not asked, and the reason gains only the role hint.
--   S. SPELL POWER heals and the model does not price it: a pair that moves it is
--      not sent and stays amber with a printed cause; an unmoved one still is, and
--      no answer ever calls Spell Power "not counted for healing".
--   N. ENCHANTS (Review round 2): an enchant on either side that may change
--      healing (healing, spell power, mana, Intellect, Spirit, or text it cannot
--      place) keeps the pair out of the model with the sizes and the cause; a
--      melee-only enchant is still excluded and disclosed; never priced. The
--      Leveling hint appears only where the model really would be asked.
--   D. NOT HEALING: a recorded Melee role (nothing zeroed, pre-seam bytes),
--      Retribution, Protection (TANK + "spell") and a HEALER spec whose order
--      word is melee never reach the model.
--   T. THE TALENTS PATH carries the Context switch (Raid reads Raid); THE
--      FALLBACK PATH carries the recorded role (`/up role spell`, no gear-for).
--   AU. AUTO (fk/talent-auto-role): with Role and Gear for clear, the talent
--      tree with the most points names the spec. A Holy tree pick is a healing
--      evaluation in Leveling too (the round-1 rule reversed at the owner's
--      request, for the tree pick ONLY); a recorded Melee role still overrides.
--   FB. THE CLIENT-ROLE FALLBACK (Review round 1 on #65): a HEALER client role
--      whose name matches no spec, no talent API, no role, Leveling — reached
--      through the real buildSpec — keeps the round-1 rule: not healing, hint.
--   M. MODEL OFF: Arbitration.ENABLED = false gives the pre-seam bytes.
--   E. No totals: the model is not asked and the bytes are the pre-seam ones.
--   F. SavedVariables (context, role and gearFor included, and any table, even an
--      empty one) are snapshotted around EVERY judgement and must come out unchanged.
--   G. MUTATIONS: the unmutated file is run through the same command first and
--      must report 0 failed; then each mutated copy of the shipped Verdict.lua
--      must report "N check(s), K failed" with K > 0. Anything else fails loudly.
--      Legs mutate Verdict.lua or ChestAdvisor.lua; every leg (the baseline too)
--      sets both TS_VERDICT_SRC and TS_ADVISOR_SRC. Skipped inside a leg.
--
-- The totals are the harness's, labelled as such: the level-34 paladin record the
-- decline-clause spec already uses (pool 2060, Int 101, Holy Light rank 5).
--
-- Run from the repo root:  lua5.1 tests/touchstone_healer_weapon_spec.lua
-- TS_VERDICT_SRC / TS_ADVISOR_SRC point the same assertions at other copies
-- (the pre-seam files, or a mutation).

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
-- IMP-04: leg overrides arrive as CLI args (--verdict-src=, --advisor-src=)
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
local VERDICT_SRC = cliArg("verdict-src") or os.getenv("TS_VERDICT_SRC") or (TOUCH .. "ChestAdvisor/Verdict.lua")
local ADVISOR_SRC = cliArg("advisor-src") or os.getenv("TS_ADVISOR_SRC") or (TOUCH .. "ChestAdvisor/ChestAdvisor.lua")
local LEG_MODE = cliArg("verdict-src") ~= nil or cliArg("advisor-src") ~= nil
  or os.getenv("TS_VERDICT_SRC") ~= nil or os.getenv("TS_ADVISOR_SRC") ~= nil

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function readFile(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local text = f:read("*a")
  f:close()
  return text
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

function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 34 end end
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
loadPath(ADVISOR_SRC, "ChestAdvisor.lua")

local CA, V, ARB = _G.ChestAdvisor, _G.Verdict, _G.Arbitration
if type(CA) ~= "table" or type(V) ~= "table" or type(ARB) ~= "table" then
  io.stderr:write("FAIL: the vendored tree did not load\n")
  os.exit(1)
end
pcall(CA.Enable)
ChestAdvisorDB.gearFor, ChestAdvisorDB.context, ChestAdvisorDB.role = "holy", "leveling", {}

-- ── the pairs ────────────────────────────────────────────────────────────────
local PROC = "Chance on hit: Sear the target with a vortex of blazing wind,"
  .. " dealing 39 to 59 Holystorm damage. Deals 3 times as much damage to Wolves and Worgen."
-- The seam pair (Nov 30 re-base): Healing Power EQUAL on both swords, so the
-- top-stat rule cannot decide it; +30 Intellect against −31 Spirit reaches
-- the model, which answers SIDEGRADE on the harness totals.
local ZWEI = { "Polished ZweiHander of Healing", "Two-Hand  Sword",
  "37 - 57 Damage  Speed 3.60", "(13.1 damage per second)", "+40 Intellect",
  "Equip: Increases healing done by up to 20 and damage done by up to 7"
    .. " for all magical spells and effects" }
local WOLF = { "Wolfsbane", "Two-Hand  Sword", "69 - 105 Damage  Speed 3.40",
  "(25.6 damage per second)", "+9 Stamina", "+10 Intellect", "+31 Spirit",
  "Equip: Increases healing done by up to 20 for all magical spells and effects",
  PROC, "Enchanted: Weapon Damage +5" }
-- The owner's original pair, kept for leg R (the rollout record).
local OWNER_ZWEI = { "Polished ZweiHander of Healing", "Two-Hand  Sword",
  "37 - 57 Damage  Speed 3.60", "(13.1 damage per second)", "+9 Intellect",
  "Equip: Increases healing done by up to 34 and damage done by up to 11"
    .. " for all magical spells and effects" }
local OWNER_WOLF = { "Wolfsbane", "Two-Hand  Sword", "69 - 105 Damage  Speed 3.40",
  "(25.6 damage per second)", "+9 Stamina", "+10 Intellect", PROC,
  "Enchanted: Weapon Damage +5" }

local TOTALS = {
  pool = 2060, regenCasting = 5.5885, crit = 6.38, bonusHealing = 36, level = 34,
  regenMeasured = true,
  spell = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 },
  stats = { Intellect = 101, Spirit = 80 },
}

-- The strict-layer reason for the seam pair, byte for byte (what a tooltip
-- printed before the seam, and still prints wherever the model is not asked).
-- RE-PINNED (Jeremy, Dec 13, 2026): the owner healer order gives Holy Paladin's
-- ENDGAME list a Stamina tier (7 of 7), where the old four-tier stub ranked no
-- Stamina at all. The pair loses 9 Stamina, so the endgame reason names it too —
-- the same bytes the Leveling list has printed since FIN-11.
local HOLY_CAVEAT = " — Maxroll (Dec 23, 2026) ranks Crit above Intellect and Healing Power; this ladder keeps Healing Power > Crit > Intellect."
local PRE_SEAM_HEAD = "decided by Intellect [Holy (chosen)] — +Intellect vs −Spirit, −Stamina" .. HOLY_CAVEAT
local PRE_CLAUSE = " (judged, with an unpriced on-hit effect and an unpriced enchant on the equipped weapon)"
local PRE_SEAM = PRE_SEAM_HEAD .. PRE_CLAUSE
-- Maxroll Dec 8, 2026 Holy Paladin leveling is Healing Power > Intellect >
-- Crit > Spirit (omits Stamina), so Leveling names only Spirit on the loss side
-- and omits the endgame Maxroll caveat (B3-505-1).
local LV_SEAM_HEAD = "decided by Intellect [Holy (chosen)] — +Intellect vs −Spirit"
local LV_SEAM = LV_SEAM_HEAD .. PRE_CLAUSE
local HINT = ". Type /up role spell to judge this as a healer (Settings shows it under Gear for)"
local HEALER_CLAUSE = " (judged, with Spell Damage, Weapon DPS, an on-hit effect and an enchant"
  .. " not counted for healing; you'd lose Wolfsbane's on-hit effect and its Weapon Damage +5 enchant)"
local LV_HEALER_CLAUSE = HEALER_CLAUSE

-- Count the model's calls without changing what it answers.
local arbCalls = 0
do
  local orig = V.arbitrate
  V.arbitrate = function(...) arbCalls = arbCalls + 1; return orig(...) end
end

local function snapshot(t, prefix, out)
  out = out or {}
  for k, x in pairs(t) do
    local key = (prefix or "") .. tostring(k)
    if type(x) == "table" then
      out[key] = "table"  -- the table itself, so a new EMPTY table is a new key
      snapshot(x, key .. ".", out)
    else
      out[key] = tostring(x)
    end
  end
  return out
end

-- Every judgement is bracketed by a SavedVariables snapshot (section F): the
-- seam may READ context, role and gearFor, and must write nothing.
local judgements = 0
local function judge(totals, cand, worn, spec)
  arbCalls = 0
  judgements = judgements + 1
  local before = snapshot(ChestAdvisorDB)
  spec = spec or CA.buildSpec()
  local v, r, d = V.compareWeapon(cand or ZWEI, worn or WOLF, true, spec, true, nil, nil, totals)
  local after = snapshot(ChestAdvisorDB)
  for k, x in pairs(before) do
    check(after[k] == x, "F: judgement " .. judgements .. " left ChestAdvisorDB." .. k .. " unchanged")
  end
  for k in pairs(after) do
    check(before[k] ~= nil, "F: judgement " .. judgements .. " added no key (" .. k .. ")")
  end
  return v, r, d, spec
end
do
  -- The snapshot itself can see a new EMPTY table and a changed scalar.
  local a, b = snapshot({ role = {} }), snapshot({ role = { PALADIN = {} } })
  check(b["role.PALADIN"] == "table" and a["role.PALADIN"] == nil,
    "F: the snapshot sees a newly created empty table")
end
local function setDB(gearFor, context, role)
  ChestAdvisorDB.gearFor, ChestAdvisorDB.context = gearFor, context
  -- Decision 3 (B4-24): when a talent tree is active, Gear-for is read only
  -- from gearForBySpec[bucket]; write the active bucket directly instead of
  -- relying on the removed legacy gearFor fallback/migration.
  local pick = type(CA.autoTalentPick) == "function" and CA.autoTalentPick("PALADIN") or nil
  if type(pick) == "table" and type(pick.entry) == "table" and type(pick.entry.key) == "string" then
    ChestAdvisorDB.gearForBySpec = { [pick.entry.key] = gearFor or "auto" }
  else
    ChestAdvisorDB.gearForBySpec = nil
  end
  ChestAdvisorDB.role = role and { PALADIN = role } or {}
end

local function decided(label, ctx, v, r, d)
  local arb = type(d) == "table" and d.arbitration or nil
  check(arbCalls == 1, label .. ": the healer model is asked exactly once (asked " .. arbCalls .. ")")
  -- Nov 30 re-base: on the seam pair the model answers SIDEGRADE (the token
  -- stays TRADE_OFF; the model's state is what the surfaces render).
  check(v == "TRADE_OFF" and type(arb) == "table" and arb.state == "SIDEGRADE" and arb.declined ~= true,
    label .. ": the model answers Sidegrade on this pair (got " .. tostring(v) .. "/"
      .. tostring(type(arb) == "table" and arb.state) .. ")")
  check(type(arb) == "table" and arb.context == ctx,
    label .. ": the model's table rides the detail, for " .. ctx
      .. " (got " .. tostring(type(arb) == "table" and arb.context) .. ")")
  local wantClause = (ctx == "leveling") and LV_HEALER_CLAUSE or HEALER_CLAUSE
  check(type(r) == "string" and r:sub(-#wantClause) == wantClause,
    label .. ": the answer says what was not counted and what the swap gives up (got " .. tostring(r) .. ")")
  check(type(r) == "string" and not r:lower():find("worthless", 1, true)
    and not r:find("unpriced", 1, true),
    label .. ": the disclosure says not counted, never worthless or unpriced")
end

-- ── A. healing evaluations ──────────────────────────────────────────────────
for _, ctx in ipairs({ "dungeon", "raid" }) do
  setDB("holy", ctx, nil)
  local v, r, d, spec = judge(TOTALS)
  print(("A. %-8s Role clear  %s  %s"):format(ctx, tostring(v), tostring(r)))
  check(spec.level == 34 and spec.weightsKey == "holy", "the spec is a level-34 chosen Holy paladin")
  check(V.healingContext and V.healingContext(spec) == true,
    ctx .. ": Gear-for Holy with Role clear is a healing evaluation")
  decided(ctx .. " / Role clear", ctx, v, r, d)
end
do
  setDB("holy", "leveling", "spell")
  local v, r, d, spec = judge(TOTALS)
  print("A. leveling Role spell  " .. tostring(v) .. "  " .. tostring(r))
  check(spec.recordedRole == "spell", "A: the recorded spell role reaches the spec")
  check(V.healingContext and V.healingContext(spec) == true, "A: Leveling with Role Spell is healing")
  decided("leveling / Role spell", "leveling", v, r, d)
end

-- ── R. the owner's pair under the Nov 30 top-stat ruling ────────────────────
do
  setDB("holy", "raid", nil)
  local v, r, d = judge(TOTALS, OWNER_ZWEI, OWNER_WOLF)
  print("R. owner's pair, Raid: " .. tostring(v) .. "  " .. tostring(r))
  check(arbCalls == 0, "R: the model is not asked — the strict layer decides (asked " .. arbCalls .. ")")
  check(v == "UPGRADE", "R: a Healing Power gain with losses only below it is an Upgrade (got " .. tostring(v) .. ")")
  check(not (type(d) == "table" and d.arbitration), "R: no model table on a strict-layer Upgrade")
  check(r == "decided by Healing Power [Holy (chosen)]" .. HOLY_CAVEAT .. PRE_CLAUSE,
    "R: decided by Healing Power, the proc and enchant still disclosed (got " .. tostring(r) .. ")")
end

-- ── L. Leveling with Role clear: old verdict, plus the hint ────────────────
do
  setDB("holy", "leveling", nil)
  local v, r, d, spec = judge(TOTALS)
  print("L. leveling Role clear  " .. tostring(v) .. "  " .. tostring(r))
  check(V.healingContext and V.healingContext(spec) == false, "L: Leveling with Role clear is not healing")
  check(arbCalls == 0, "L: the model is not asked (asked " .. arbCalls .. ")")
  check(v == "TRADE_OFF" and r == LV_SEAM_HEAD .. HINT .. PRE_CLAUSE,
    "L: the pre-seam verdict and reason, plus only the role hint (got " .. tostring(r) .. ")")
  check(not (type(d) == "table" and d.arbitration), "L: no model table")
  -- (fk/talent-auto-role, Review round 1) a Gear-for pick is not the talent
  -- tree: it keeps the round-1 rule; only Auto's tree pick reverses it.
  check(spec.talentTree == nil and V.specNamesHealer(spec) == false and V.healerRoleHint(spec) == true,
    "L: a Gear-for Holy pick does not count as talents naming the healer")
end

-- The healing view itself.
do
  local cand = { Healing = 34, Intellect = 9, SpellDamage = 11, WeaponDps = 13.1, WeaponSpeed = 3.6 }
  local eq = { Intellect = 10, Stamina = 9, WeaponDps = 25.6, WeaponSpeed = 3.4, SpellPower = 18 }
  check(type(V.healerView) == "function", "Verdict.healerView is published")
  local hc, he, excluded
  if type(V.healerView) == "function" then
    setDB("holy", "raid", nil)
    hc, he, excluded = V.healerView(cand, eq, V.profileFor(CA.buildSpec()))
  end
  check(table.concat(excluded or {}, ",") == "SpellDamage,WeaponDps,WeaponSpeed",
    "the healing view leaves out exactly Spell Damage, Weapon DPS and Weapon Speed (got "
      .. table.concat(excluded or {}, ",") .. ")")
  check(he and he.Stamina == 9 and hc and hc.Healing == 34 and he.Intellect == 10,
    "ranked words and the survival word stay in the view")
  check(he and he.SpellPower == 18, "Spell Power (it heals) is never left out of the healing view")
end

-- ── B. the surface ──────────────────────────────────────────────────────────
do
  setDB("holy", "raid", nil)
  local v, r, d = judge(TOTALS)
  local row = { id = 31141, lines = ZWEI, chestWornLines = WOLF, class = "PALADIN",
    role = "spell", verdict = v, reason = r, arbitration = d and d.arbitration or nil }
  -- The full disclosure is the Shift view (fk/tooltip-shift-details).
  local savedShift = IsShiftKeyDown
  IsShiftKeyDown = function() return true end
  local lines = CA.tooltipLines(row)
  IsShiftKeyDown = savedShift
  local function plain(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  local all = {}
  for _, l in ipairs(type(lines) == "table" and lines or {}) do all[#all + 1] = plain(l.text) end
  print("B. tooltip: " .. table.concat(all, " / "))
  check(all[1] ~= nil and all[1]:find("Not an upgrade", 1, true) ~= nil
    and all[1]:find("Sidegrade", 1, true) == nil,
    "the tooltip's word is Not an upgrade (the model's answer) (got " .. tostring(all[1]) .. ")")
  check(table.concat(all, "\n"):find(HEALER_CLAUSE, 1, true) ~= nil,
    "the engine's clause reaches the tooltip whole")
  local _, clause = CA._disclosureClause(r)
  check(clause == HEALER_CLAUSE, "ChestAdvisor's splitter takes the clause off as one parenthetical")
  -- Shift UP (the default): the headline alone with the grey Shift marker
  -- (fk/tooltip-shift-details); the paragraph and its confidence are Shift-only.
  IsShiftKeyDown = function() return false end
  local short = {}
  for _, l in ipairs(CA.tooltipLines(row) or {}) do short[#short + 1] = plain(l.text) end
  IsShiftKeyDown = savedShift
  print("B. tooltip, Shift up: " .. table.concat(short, " / "))
  check(short[1] == all[1] .. " (Shift: details)" and #short == 1,
    "B: Shift up: the headline and the marker, one line (got " .. table.concat(short, " / ") .. ")")
end

-- ── C. a decline stays amber and says why ───────────────────────────────────
do
  setDB("holy", "raid", nil)
  local v, r, d = judge({ secret = true })
  print("C. declined: " .. tostring(v) .. "  " .. tostring(r))
  check(arbCalls == 1, "C: the model was asked")
  check(v == "TRADE_OFF", "C: a decline keeps the Trade-off word (got " .. tostring(v) .. ")")
  check(type(d) == "table" and type(d.arbitration) == "table" and d.arbitration.declined == true
    and d.arbitration.cause == "secret_totals", "C: the decline and its cause ride the detail")
  check(r == "decided by Intellect [Holy (chosen)] — +30 Intellect vs −31 Spirit, −9 Stamina" .. HOLY_CAVEAT .. "."
    .. " Healer model: totals are secret: the client would not hand them over" .. PRE_CLAUSE,
    "C: the reason prints the sizes and the model's cause (got " .. tostring(r) .. ")")
end

-- ── S. Spell Power heals ────────────────────────────────────────────────────
local SP_EQ = { "Staff of Bright Words", "Two-Hand  Sword", "69 - 105 Damage  Speed 3.40",
  "(25.6 damage per second)", "+10 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 18." }
local SP_CAND = { "Mender's Greatsword", "Two-Hand  Sword", "37 - 57 Damage  Speed 3.60",
  "(13.1 damage per second)", "+9 Intellect",
  "Equip: Increases healing done by up to 10 and damage done by up to 4"
    .. " for all magical spells and effects" }
do
  -- RE-PINNED (combined spell-line fix, Dec 2026): the heals-too line
  -- lands split -- Healing 18 with SpellDamage 18 -- where it used to
  -- read as 18 SpellPower. The legs below keep their outcomes: for this
  -- Holy profile the worn 18 still counts in full, now through the
  -- Healing word directly instead of through the fold.
  local spEqStats = V.statTable(SP_EQ, "worn", nil)
  check(spEqStats.Healing == 18 and spEqStats.SpellDamage == 18
    and spEqStats.SpellPower == nil,
    "S: the heals-too line reads split: Healing 18, SpellDamage 18")
  check(V.statTable(ZWEI, "candidate", nil).SpellPower == nil,
    "S: the ZweiHander's '+11 damage' is damage-only Spell Damage, not Spell Power")
  setDB("holy", "raid", nil)
  -- Since Nov 29 Spell Power heals in a profile that ranks Healing Power but
  -- not Spell Power: the worn 18 counts as 18 Healing Power, so the hovered
  -- sword's 10 is a first-tier loss and the pair is a Downgrade. (Since the
  -- combined spell-line fix the worn line lands as Healing 18 natively;
  -- the fold's own legs are the direct ones below.)
  local v, r, d = judge(TOTALS, SP_CAND, SP_EQ)
  print("S. moves SP: " .. tostring(v) .. "  " .. tostring(r))
  check(arbCalls == 0, "S: a Downgrade is never sent to the model (asked " .. arbCalls .. ")")
  check(v == "NOT_UPGRADE", "S: 10 healing against 18 Spell Power is a Downgrade (got " .. tostring(v) .. ")")
  check(r == "decided by Healing Power [Holy (chosen)]" .. HOLY_CAVEAT,
    "S: decided by Healing Power, with no Spell Power cause (got " .. tostring(r) .. ")")
  check(not (type(d) == "table" and d.arbitration), "S: no model table on a Downgrade")
  -- Less worn Spell Power: the hovered sword now gains 2 Healing Power for 1
  -- Intellect. Before Nov 30 that was a Trade-off and the model priced the
  -- fold; since the rollout the fold gain is a top-stat gain, so the strict
  -- layer decides it and the model is not asked. (Before the combined
  -- spell-line fix, the Downgrade above also proved the fold — the worn
  -- line arrived as Spell Power and the fold counted it as Healing. It
  -- arrives as Healing now; the fold is proven by its direct legs below.)
  local spEq8 = {}
  for i, l in ipairs(SP_EQ) do spEq8[i] = l end
  spEq8[#spEq8] = "Equip: Increases damage and healing done by magical spells and effects by up to 8."
  local v3, r3, d3 = judge(TOTALS, SP_CAND, spEq8)
  print("S. SP 8 vs heal 10: " .. tostring(v3) .. "  " .. tostring(r3))
  check(arbCalls == 0 and v3 == "UPGRADE" and not (type(d3) == "table" and d3.arbitration),
    "S: a folded Healing Power gain is a top-stat gain — strict Upgrade, model not asked (asked "
      .. arbCalls .. ", got " .. tostring(v3) .. ")")
  check(type(r3) == "string" and r3:find("Spell Power", 1, true) == nil,
    "S: nothing calls Spell Power unpriced or not counted (got " .. tostring(r3) .. ")")
  check(V.healingAbsorbsSpellPower(V.profileFor(CA.buildSpec())) == true,
    "S: Holy ranks Healing Power and not Spell Power, so it folds")
  local folded = V.foldSpellPowerIntoHealing({ SpellPower = 18, Healing = 2, Intellect = 6 })
  check(folded.SpellPower == nil and folded.Healing == 20 and folded.Intellect == 6,
    "S: the fold moves Spell Power into Healing Power and keeps the rest")
  -- Equal Spell Power on both sides moves nothing, so the pair is still judged,
  -- and the disclosure does not name Spell Power.
  local zweiSP, wolfSP = {}, {}
  for i, l in ipairs(ZWEI) do zweiSP[i] = l end
  for i, l in ipairs(WOLF) do wolfSP[i] = l end
  table.insert(zweiSP, 6, "Equip: Increases damage and healing done by magical spells and effects by up to 7.")
  table.insert(wolfSP, 7, "Equip: Increases damage and healing done by magical spells and effects by up to 7.")
  local v2, r2, d2 = judge(TOTALS, zweiSP, wolfSP)
  print("S. equal SP: " .. tostring(v2) .. "  " .. tostring(r2))
  check(arbCalls == 1 and type(d2) == "table" and type(d2.arbitration) == "table"
    and d2.arbitration.state == "SIDEGRADE",
    "S: equal Spell Power still reaches the model, which answers Sidegrade (got "
      .. tostring(v2) .. ", asked " .. arbCalls .. ")")
  check(type(r2) == "string" and r2:find("Spell Power", 1, true) == nil,
    "S: the disclosure never names Spell Power as not counted")
  -- A Spell Power DIFFERENCE the fold cancels: the hovered sword's raw 54
  -- healing against the worn sword's 20 healing + 34 Spell Power. Folded,
  -- Healing is equal, the Int/Spirit exchange reaches the model and reads
  -- Sidegrade. Unfolded, the worn Spell Power would reach the seam as a
  -- word the model does not price — this leg is what kills the "fold dropped
  -- from the model" mutant.
  local SP54_CAND = { "Polished ZweiHander of Healing", "Two-Hand  Sword",
    "37 - 57 Damage  Speed 3.60", "(13.1 damage per second)", "+40 Intellect",
    "Equip: Increases healing done by up to 54 and damage done by up to 7"
      .. " for all magical spells and effects" }
  local SP54_WORN = { "Wolfsbane", "Two-Hand  Sword", "69 - 105 Damage  Speed 3.40",
    "(25.6 damage per second)", "+9 Stamina", "+10 Intellect", "+31 Spirit",
    "Equip: Increases healing done by up to 20 for all magical spells and effects",
    "Equip: Increases damage and healing done by magical spells and effects by up to 34.",
    PROC, "Enchanted: Weapon Damage +5" }
  local v4, r4, d4 = judge(TOTALS, SP54_CAND, SP54_WORN)
  print("S. SP fold cancels: " .. tostring(v4) .. "  " .. tostring(r4))
  check(arbCalls == 1 and type(d4) == "table" and type(d4.arbitration) == "table"
    and d4.arbitration.state == "SIDEGRADE" and d4.arbitration.declined ~= true,
    "S: a fold-cancelled Spell Power difference reaches the model and is priced (asked "
      .. arbCalls .. ", got " .. tostring(r4) .. ")")
  check(type(r4) == "string" and r4:find("Spell Power", 1, true) == nil,
    "S: the fold-cancelled answer never names Spell Power (got " .. tostring(r4) .. ")")
  -- S2. Spell Power proper — the fold's remaining live shape. Since the
  -- combined spell-line fix (Dec 2026) the pairs above land split, so they
  -- no longer feed the fold; but a "+N Spell Power" line (and the client's
  -- ITEM_MOD_SPELL_POWER read) still mints the genuine word, and a
  -- Healing-only profile still needs it counted as Healing. These two
  -- legs carry that shape through the same two seams, so the G mutants
  -- for the fold still die: the first when the fold leaves the tier walk,
  -- the second when it leaves the model.
  local WORN_SP = { "Staff of Plain Words", "Two-Hand  Sword", "69 - 105 Damage  Speed 3.40",
    "(25.6 damage per second)", "+10 Intellect",
    "Equip: +18 Spell Power." }
  check(V.statTable(WORN_SP, "worn", nil).SpellPower == 18,
    "S2: the '+18 Spell Power' line mints the genuine SpellPower word")
  local v5, r5 = judge(TOTALS, SP_CAND, WORN_SP)
  print("S2. SP proper: " .. tostring(v5) .. "  " .. tostring(r5))
  check(arbCalls == 0, "S2: a Downgrade is never sent to the model (asked " .. arbCalls .. ")")
  check(v5 == "NOT_UPGRADE",
    "S2: 10 healing against 18 folded Spell Power is a Downgrade (got " .. tostring(v5) .. ")")
  check(r5 == "decided by Healing Power [Holy (chosen)]" .. HOLY_CAVEAT,
    "S2: decided by Healing Power, the fold's word (got " .. tostring(r5) .. ")")
  local WORN_SP54 = { "Wolfsbane", "Two-Hand  Sword", "69 - 105 Damage  Speed 3.40",
    "(25.6 damage per second)", "+9 Stamina", "+10 Intellect", "+31 Spirit",
    "Equip: Increases healing done by up to 20 for all magical spells and effects",
    "Equip: +34 Spell Power.",
    PROC, "Enchanted: Weapon Damage +5" }
  local v6, r6, d6 = judge(TOTALS, SP54_CAND, WORN_SP54)
  print("S2. SP fold cancels: " .. tostring(v6) .. "  " .. tostring(r6))
  check(arbCalls == 1 and type(d6) == "table" and type(d6.arbitration) == "table"
    and d6.arbitration.state == "SIDEGRADE" and d6.arbitration.declined ~= true,
    "S2: a fold-cancelled Spell Power difference reaches the model and is priced (asked "
      .. arbCalls .. ", got " .. tostring(r6) .. ")")
  check(type(r6) == "string" and r6:find("Spell Power", 1, true) == nil,
    "S2: the fold-cancelled answer never names Spell Power (got " .. tostring(r6) .. ")")
end

-- ── N. enchants that may change healing ─────────────────────────────────────
local function sword(name, extra)
  local t = { name, "Two-Hand  Sword", "69 - 105 Damage  Speed 3.40", "(25.6 damage per second)" }
  for _, l in ipairs(extra) do t[#t + 1] = l end
  return t
end
-- Nov 30 re-base: the enchant pairs are Healing-EQUAL (+12 Intellect against
-- −13 Spirit), so the top-stat rule cannot decide them and the enchant gate
-- is what keeps them out of the model — the behaviour these legs pin.
local HEAL20 = sword("Mender's Greatsword", { "+22 Intellect",
  "Equip: Increases healing done by up to 20 and damage done by up to 7 for all magical spells and effects" })
local function wornMace(enchant)
  local extra = { "+10 Intellect", "+13 Spirit",
    "Equip: Increases healing done by up to 20 for all magical spells and effects" }
  if enchant then extra[#extra + 1] = enchant end
  return sword("Worn Mace", extra)
end
local function enchantCase(label, cand, worn, cause)
  setDB("holy", "raid", nil)
  local v, r, d = judge(TOTALS, cand, worn)
  print(("N. %-22s %s  %s"):format(label, tostring(v), tostring(r)))
  check(arbCalls == 0, "N: " .. label .. ": the model is not asked (asked " .. arbCalls .. ")")
  check(v == "TRADE_OFF", "N: " .. label .. ": it stays Trade-off (got " .. tostring(v) .. ")")
  check(type(r) == "string" and r:find("+12 Intellect vs −13 Spirit" .. HOLY_CAVEAT .. ". Healer model: "
      .. cause, 1, true) ~= nil,
    "N: " .. label .. ": the reason prints the sizes and the cause (got " .. tostring(r) .. ")")
  check(type(r) == "string" and r:find("not counted for healing", 1, true) == nil,
    "N: " .. label .. ": nothing is called not counted for healing")
  check(not (type(d) == "table" and d.arbitration), "N: " .. label .. ": no model table")
end
enchantCase("worn Healing Power", HEAL20, wornMace("Enchanted: Healing Power +30"),
  "not asked — the equipped weapon's enchant, Healing Power +30, may change healing, and enchants are never priced")
enchantCase("worn Spell Power", HEAL20, wornMace("Enchanted: Spell Power +30"),
  "not asked — the equipped weapon's enchant, Spell Power +30, may change healing, and enchants are never priced")
do
  local cand = {}
  for i, l in ipairs(HEAL20) do cand[i] = l end
  cand[#cand + 1] = "|cff00ff00Enchanted: Spell Damage and Healing +12|r"
  enchantCase("hovered dmg+healing", cand, wornMace(nil),
    "not asked — the hovered weapon's enchant, Spell Damage and Healing +12, may change healing,"
      .. " and enchants are never priced")
end
enchantCase("worn Spell Damage", HEAL20, wornMace("Enchanted: Spell Damage +40"),
  "not asked — the equipped weapon's enchant, Spell Damage +40, may change healing, and enchants are never priced")
enchantCase("worn unknown text", HEAL20, wornMace("Enchanted: Crusader"),
  "not asked — the equipped weapon's enchant, Crusader, may change healing, and enchants are never priced")
do
  -- A melee-only enchant keeps the earlier behaviour: judged, excluded, disclosed,
  -- and the possessive reads once ("Worn Mace's Weapon Damage +5 enchant").
  setDB("holy", "raid", nil)
  local v, r = judge(TOTALS, HEAL20, wornMace("Enchanted: Weapon Damage +5"))
  print("N. melee-only enchant    " .. tostring(v) .. "  " .. tostring(r))
  check(arbCalls == 1, "N: a melee-only enchant still lets the model judge (asked " .. arbCalls .. ")")
  check(type(r) == "string" and r:sub(-#"; you'd lose Worn Mace's Weapon Damage +5 enchant)")
      == "; you'd lose Worn Mace's Weapon Damage +5 enchant)" and r:find("'s its", 1, true) == nil,
    "N: the swap's loss reads as one possessive (got " .. tostring(r) .. ")")
  check(type(V.enchantMayHeal) == "function", "N: Verdict.enchantMayHeal is published")
  local mayHeal = type(V.enchantMayHeal) == "function" and V.enchantMayHeal or function() return nil end
  check(mayHeal("Weapon Damage +5") == false and mayHeal("+15 Strength") == false
    and mayHeal("Healing Power +55") == true and mayHeal("+22 Intellect") == true
    and mayHeal("Spell Damage +40") == true and mayHeal("Spell Power +30") == true
    and mayHeal("Brilliant Mana Oil") == true and mayHeal("") == true,
    "N: the enchant read is conservative: melee-only is out, anything that could heal is in")
end
do
  -- The hint promises a judgement, so it is absent where Role Spell would still
  -- not ask the model (a healing enchant, a Spell Power difference).
  setDB("holy", "leveling", nil)
  local _, r1 = judge(TOTALS, HEAL20, wornMace("Enchanted: Healing Power +30"))
  check(arbCalls == 0 and type(r1) == "string" and r1:find("/up role spell", 1, true) == nil,
    "N: Leveling, Role clear, healing enchant: no hint (got " .. tostring(r1) .. ")")
  local _, r2 = judge(TOTALS, SP_CAND, SP_EQ)
  check(arbCalls == 0 and type(r2) == "string" and r2:find("/up role spell", 1, true) == nil,
    "N: Leveling, Role clear, a Spell Power Downgrade: no hint (got " .. tostring(r2) .. ")")
end

-- ── L2. the hint needs NO recorded role, and a spec with no context is Leveling
do
  setDB("holy", "leveling", "melee")
  local v, r = judge(TOTALS)
  print("L. leveling Role melee  " .. tostring(v) .. "  " .. tostring(r))
  check(arbCalls == 0 and v == "TRADE_OFF" and r == LV_SEAM,
    "L: Leveling with a recorded Melee role: the pre-seam bytes, no hint (got " .. tostring(r) .. ")")
  setDB("holy", "raid", nil)
  local spec = CA.buildSpec()
  local noCtx = {}
  for k, x in pairs(spec) do noCtx[k] = x end
  noCtx.context = nil
  local v2, r2 = judge(TOTALS, nil, nil, noCtx)
  check(arbCalls == 0 and v2 == "TRADE_OFF" and r2 == PRE_SEAM_HEAD .. HINT .. PRE_CLAUSE,
    "L: a spec with no context reads as Leveling: not asked, the hint (got " .. tostring(r2) .. ")")
end

-- ── D. not a healing evaluation: nothing zeroed ─────────────────────────────
do
  setDB("holy", "raid", "melee")
  local v, r, d, spec = judge(TOTALS)
  print("D. melee:    " .. tostring(v) .. "  " .. tostring(r))
  check(spec.recordedRole == "melee", "D: the recorded role reaches the spec")
  check(V.healingContext and V.healingContext(spec) == false, "D: a recorded Melee role is not a healing evaluation")
  check(arbCalls == 0, "D: the healer model is NOT asked under a Melee role (asked " .. arbCalls .. ")")
  check(v == "TRADE_OFF" and r == PRE_SEAM,
    "D: Weapon DPS and the proc stay in play — the pre-seam verdict and bytes (got " .. tostring(r) .. ")")
  check(not (type(d) == "table" and d.arbitration), "D: no model table on a melee row")
end
for _, key in ipairs({ "ret", "prot" }) do
  setDB(key, "raid", nil)
  local v, r, d, spec = judge(TOTALS)
  print(("D. %-5s     %s  %s"):format(key, tostring(v), tostring(r)))
  check(V.healingContext and V.healingContext(spec) == false, "D: " .. key .. " is not a healing evaluation")
  check(arbCalls == 0 and not (type(d) == "table" and d.arbitration),
    "D: " .. key .. "'s weapon verdict never reaches the healer model (asked " .. arbCalls .. ")")
  check(type(r) == "string" and r:find("not counted for healing", 1, true) == nil
    and r:find("/up role spell", 1, true) == nil, "D: " .. key .. " gets no healer clause and no hint")
end
do
  -- Protection (TANK + the "spell" order word) on a pair its own order calls a
  -- Trade-off: the seam's gate is reached, and it is not a healing evaluation.
  -- Nov 30 re-base: Stamina is EQUAL (it is Protection's top stat — a gain
  -- there would be decided by the rollout rule, not read as a Trade-off);
  -- the Trade-off is Agility against Intellect.
  local PROT_CAND = { "Guard's Greatsword", "Two-Hand  Sword", "69 - 105 Damage  Speed 3.40",
    "(25.6 damage per second)", "+9 Stamina", "+12 Agility" }
  local PROT_EQ = { "Old Greatsword", "Two-Hand  Sword", "69 - 105 Damage  Speed 3.40",
    "(25.6 damage per second)", "+9 Stamina", "+4 Intellect" }
  setDB("prot", "raid", nil)
  local v, r, d, spec = judge(TOTALS, PROT_CAND, PROT_EQ)
  print("D. prot T-O: " .. tostring(v) .. "  " .. tostring(r))
  check(spec.clientRole == "TANK" and spec.role == "spell", "D: the Protection case is TANK with the 'spell' order word")
  check(v == "TRADE_OFF", "D: Protection's own order calls the pair a Trade-off (got " .. tostring(v) .. ")")
  check(arbCalls == 0 and not (type(d) == "table" and d.arbitration),
    "D: Protection's Trade-off never reaches the healer model (asked " .. arbCalls .. ")")
  check(type(r) == "string" and r:find("/up role spell", 1, true) == nil
    and r:find("Healer model", 1, true) == nil, "D: Protection gets no healer cause and no hint")
end
do
  -- A HEALER spec whose order word is melee (hand-built; no registry entry has one).
  setDB("holy", "raid", nil)
  local spec = CA.buildSpec()
  local melee = {}
  for k, x in pairs(spec) do melee[k] = x end
  melee.role = "melee"
  local v, r, d = judge(TOTALS, nil, nil, melee)
  check(arbCalls == 0 and not (type(d) == "table" and d.arbitration),
    "D: a HEALER spec with the melee order word never reaches the model (asked " .. arbCalls .. ")")
end

-- ── T. the talents path carries Context ─────────────────────────────────────
do
  C_SpecializationInfo = {
    GetSpecialization = function() return 1 end,
    GetSpecializationInfo = function() return 1, "Holy", "", 0, "HEALER" end,
  }
  setDB(nil, "raid", nil)
  local v, r, d, spec = judge(TOTALS)
  print("T. talents:  " .. tostring(v) .. "  " .. tostring(r))
  check(spec.profileSource == "talents" and spec.weightsKey == "holy", "T: the talents path resolved Holy")
  check(spec.talentTree == nil, "T: the client's spec-name match is not the talent tree pick (no talentTree)")
  check(spec.context == "raid", "T: the talents-path spec carries the Context switch (got "
    .. tostring(spec.context) .. ")")
  check(arbCalls == 1 and type(d) == "table" and type(d.arbitration) == "table"
    and d.arbitration.context == "raid",
    "T: the model judges the talents-path pair for Raid (got "
      .. tostring(type(d) == "table" and type(d.arbitration) == "table" and d.arbitration.context) .. ")")
  -- THE FALLBACK PATH: no gear-for and a recorded `/up role spell`, so the
  -- talents path is skipped; the recorded role must still reach the seam.
  setDB(nil, "leveling", "spell")
  local fv, fr, fd, fspec = judge(TOTALS)
  print("T. fallback: " .. tostring(fv) .. "  " .. tostring(fr))
  check(fspec.weightsKey == nil and fspec.clientRole == "HEALER" and fspec.role == "spell",
    "T: the fallback path was taken (HEALER, spell, no weights key)")
  check(fspec.recordedRole == "spell", "T: the fallback-path spec carries the recorded role")
  check(arbCalls == 1 and type(fd) == "table" and type(fd.arbitration) == "table"
    and fd.arbitration.context == "leveling",
    "T: Leveling with /up role spell on the fallback path is judged by the model (asked " .. arbCalls .. ")")
  C_SpecializationInfo = nil
end

-- ── AU. Auto: the talent points decide (fk/talent-auto-role) ─────────────────
-- The Forever client's shape: one class-wide spec ("Paladin", DAMAGER, id 1486),
-- and the three classic trees as trait groups with points spent.
local function talentClient(points, names)
  names = names or { "Holy", "Protection", "Retribution" }
  C_SpecializationInfo = {
    GetSpecialization = function() return 1 end,
    GetSpecializationInfo = function() return 1486, "Paladin", "", 0, "DAMAGER" end,
  }
  C_ClassTalents = {
    GetActiveConfigID = function() return 7 end,
    GetTraitTreeForSpec = function(id) return id == 1486 and 860 or nil end,
  }
  C_Traits = {
    GetGroupDisplayInfoByTreeID = function(t)
      local out = {}
      for i, n in ipairs(names) do out[i] = { groupID = 100 + i, treeID = t, orderIndex = i - 1, displayName = n } end
      return out
    end,
    GetGroupCurrencyInfo = function(_, ids)
      local out = {}
      for i, id in ipairs(ids) do out[i] = { traitNodeGroupID = id, currencyInfos = { { spent = points[id - 100] } } } end
      return out
    end,
  }
  CA._onTalentsChanged("spec")
end
do
  talentClient({ 21, 5, 0 })
  setDB(nil, "leveling", nil)
  local v, r, d, spec = judge(TOTALS)
  print("AU. Auto Holy, Leveling, Role Auto: " .. tostring(v) .. "  " .. tostring(r))
  check(spec.profileSource == "talents" and spec.weightsKey == "holy" and spec.clientRole == "HEALER"
    and spec.role == "spell" and spec.recordedRole == nil,
    "AU: Auto read Holy from the talent points (got " .. tostring(spec.weightsKey) .. "/" .. tostring(spec.clientRole) .. ")")
  check(spec.talentTree == "Holy" and V.specNamesHealer(spec) == true and V.healerRoleHint(spec) == false,
    "AU: the tree pick names the healer (talentTree " .. tostring(spec.talentTree) .. "), no hint")
  check(v == "TRADE_OFF" and type(d) == "table" and type(d.arbitration) == "table"
    and d.arbitration.state == "SIDEGRADE",
    "AU: Leveling + Auto Holy: the pair is judged by the model (Sidegrade) without touching Role (got "
      .. tostring(v) .. ")")
  decided("leveling / Auto Holy", "leveling", v, r, d)
  -- A recorded Melee role still wins: the questing healer who melees.
  setDB(nil, "leveling", "melee")
  local mv, _, md, mspec = judge(TOTALS)
  check(mspec.recordedRole == "melee" and mspec.weightsKey ~= "holy" and arbCalls == 0
    and not (type(md) == "table" and md.arbitration) and mv ~= "UPGRADE",
    "AU: a recorded Melee role overrides Auto (got " .. tostring(mv) .. ")")
  -- A recorded Spell role that agrees with the tree takes the tree's spec.
  setDB(nil, "leveling", "spell")
  local _, _, _, sspec = judge(TOTALS)
  check(sspec.weightsKey == "holy" and sspec.recordedRole == "spell" and sspec.clientRole == "HEALER",
    "AU: Spell agrees with Holy: the tree's spec, carrying the recorded word")
  -- A Gear-for pick still wins over Auto.
  setDB("ret", "leveling", nil)
  check(CA.buildSpec().weightsKey == "ret", "AU: a Gear-for pick overrides Auto")
  -- Gear-for Holy on Retribution talents: the chosen spec, and Leveling keeps
  -- the round-1 rule (only the tree pick names the healer; Review round 1).
  talentClient({ 0, 5, 21 })
  setDB("holy", "leveling", nil)
  local gv, gr, gd, gspec = judge(TOTALS)
  check(gspec.weightsKey == "holy" and gspec.profileSource == "chosen" and gspec.talentTree == nil
    and V.healingContext(gspec) == false and arbCalls == 0 and not (type(gd) == "table" and gd.arbitration)
    and gv == "TRADE_OFF" and gr == LV_SEAM_HEAD .. HINT .. PRE_CLAUSE,
    "AU: Gear-for Holy on Ret talents at Leveling: not healing, the hint (got " .. tostring(gv) .. " " .. tostring(gr) .. ")")
  -- THE OWNER'S SAVED STATE (in-game test of 5e9ec81, Nov 26): Holy 27 / Prot 0
  -- / Ret 0 (orderIndex 0..2), Gear-for Holy, Leveling. With Role Spell AND
  -- with Role Auto, the pair is judged by the model and no hint is printed: the
  -- Gear-for pick agrees with the tree, so the tree still counts.
  talentClient({ 27, 0, 0 })
  for _, role in ipairs({ "spell", false }) do
    local label = "AU-owner (Gear-for Holy, Holy 27, Role " .. (role or "Auto") .. ", Leveling)"
    setDB("holy", "leveling", role or nil)
    local ov, orr, od, ospec = judge(TOTALS)
    print(label .. ": " .. tostring(ov) .. "  " .. tostring(orr))
    check(ospec.profileSource == "chosen" and ospec.weightsKey == "holy" and ospec.talentTree == "Holy",
      label .. ": the chosen spec carries the agreeing tree (got " .. tostring(ospec.talentTree) .. ")")
    check(V.healingContext(ospec) == true and V.healerRoleHint(ospec) == false, label .. ": healing, no hint")
    check(ov == "TRADE_OFF" and type(od) == "table" and type(od.arbitration) == "table"
      and od.arbitration.state == "SIDEGRADE"
      and type(orr) == "string" and orr:find("/up role spell", 1, true) == nil,
      label .. ": the pair is judged by the model (Sidegrade), no hint (got "
        .. tostring(ov) .. " " .. tostring(orr) .. ")")
    decided(label, "leveling", ov, orr, od)
  end
  -- The same Gear-for Holy with a recorded Melee role: Melee still overrides.
  setDB("holy", "leveling", "melee")
  local mv2, _, md2, mspec2 = judge(TOTALS)
  check(mspec2.talentTree == "Holy" and V.healingContext(mspec2) == false and arbCalls == 0
    and not (type(md2) == "table" and md2.arbitration) and mv2 ~= "UPGRADE",
    "AU-owner: Gear-for Holy + Holy talents + recorded Melee: Melee overrides (got " .. tostring(mv2) .. ")")
  -- Gear-for Retribution on Holy talents: disagrees, no tree on the spec.
  setDB("ret", "leveling", nil)
  check(CA.buildSpec().talentTree == nil, "AU: Gear-for Ret on Holy talents does not carry the tree")
  -- Retribution points: melee, no healing evaluation.
  talentClient({ 0, 5, 21 })
  setDB(nil, "leveling", nil)
  local rv, _, rd, rspec = judge(TOTALS)
  check(rspec.weightsKey == "ret" and arbCalls == 0 and not (type(rd) == "table" and rd.arbitration),
    "AU: Auto Retribution is not a healing evaluation (got " .. tostring(rspec.weightsKey) .. ", " .. tostring(rv) .. ")")
  -- No API: today's behaviour (the fallback path, no Auto).
  C_ClassTalents, C_Traits, C_SpecializationInfo = nil, nil, nil
  CA._onTalentsChanged("spec")
  local nspec = CA.buildSpec()
  check(nspec.weightsKey == nil and CA.autoTalentPick("PALADIN") == nil,
    "AU: no talent API: Auto picks nothing, the old fallback path (got " .. tostring(nspec.weightsKey) .. ")")
end

-- ── FB. the client-role fallback keeps the round-1 rule ─────────────────────
-- Review round 1 on #65: buildSpec's fallback sets profileSource "talents" too.
-- A HEALER client role whose name matches no registry spec (a localized
-- "Lichtbringer"), no talent API, no recorded role, no Gear-for, Leveling:
-- reached through the REAL buildSpec, it is not a healing evaluation and the
-- /up role spell hint is shown.
do
  C_ClassTalents, C_Traits = nil, nil
  C_SpecializationInfo = {
    GetSpecialization = function() return 1 end,
    GetSpecializationInfo = function() return 1, "Lichtbringer", "", 0, "HEALER" end,
  }
  CA._onTalentsChanged("spec")
  setDB(nil, "leveling", nil)
  local v, r, d, spec = judge(TOTALS)
  print("FB. fallback, Leveling, Role clear: " .. tostring(v) .. "  " .. tostring(r))
  check(spec.profileSource == "talents" and spec.weightsKey == nil and spec.clientRole == "HEALER"
    and spec.role == "spell" and spec.recordedRole == nil and spec.talentTree == nil,
    "FB: buildSpec took the client-role fallback (HEALER, spell, no weights key, no tree)")
  check(V.specNamesHealer(spec) == false, "FB: the fallback does not name the healer")
  check(V.healingContext(spec) == false, "FB: the fallback in Leveling with Role clear is not healing")
  check(arbCalls == 0 and not (type(d) == "table" and d.arbitration), "FB: the model is not asked (asked " .. arbCalls .. ")")
  check(V.healerRoleHint(spec) == true, "FB: the hint rule says yes")
  check(v == "TRADE_OFF" and type(r) == "string" and r:find(HINT, 1, true) ~= nil,
    "FB: Trade-off, and the reason carries the /up role spell hint (got " .. tostring(r) .. ")")
  -- Dungeon on the same fallback is still healing (round-1 rule unchanged).
  setDB(nil, "dungeon", nil)
  local _, _, _, dspec = judge(TOTALS)
  check(V.healingContext(dspec) == true, "FB: the fallback in Dungeon is healing, as before")
  C_SpecializationInfo = nil
end

-- ── M. model off ────────────────────────────────────────────────────────────
do
  setDB("holy", "raid", nil)
  ARB.ENABLED = false
  local v, r, d = judge(TOTALS)
  ARB.ENABLED = true
  print("M. model off: " .. tostring(v) .. "  " .. tostring(r))
  check(arbCalls == 0 and v == "TRADE_OFF" and r == PRE_SEAM and not (type(d) == "table" and d.arbitration),
    "M: with the model off the bytes are the pre-seam ones (got " .. tostring(r) .. ", asked " .. arbCalls .. ")")
end

-- ── E. no totals: the model is not asked ────────────────────────────────────
do
  setDB("holy", "raid", nil)
  local v, r = judge(nil)
  check(arbCalls == 0 and v == "TRADE_OFF" and r == PRE_SEAM,
    "E: with no totals the bytes are the pre-seam ones (got " .. tostring(r) .. ")")
end

-- ── G. mutations ────────────────────────────────────────────────────────────
-- One runner for the baseline and every mutant, and one reading of its result:
-- the LAST "N check(s), K failed" line. No such line is a failure, never a kill.
local function runLeg(vpath, apath)
  local cmd = cdCmd(root) .. " && " .. LUA_EXE
    .. " tests/touchstone_healer_weapon_spec.lua --verdict-src=" .. qPath(vpath)
    .. " --advisor-src=" .. qPath(apath) .. " 2>&1"
  local p = io.popen(cmd)
  local out = p and p:read("*a") or ""
  if p then p:close() end
  local n, k
  for a, b in out:gmatch("(%d+) check%(s%), (%d+) failed") do n, k = tonumber(a), tonumber(b) end
  return n, k, out
end
if not LEG_MODE then
  -- (The old F2 check here — LUA_EXE starts with a quote — was a
  -- tautology: qPath put the quote there by construction, so it could
  -- never fail. The baseline leg run below is the real proof the
  -- interpreter command works. #488 nit 11.)
  local shipped = readFile(TOUCH .. "ChestAdvisor/Verdict.lua") or ""
  local shippedCA = readFile(TOUCH .. "ChestAdvisor/ChestAdvisor.lua") or ""
  local legCounter = 0
  -- Leg copies live in the OS temp dir under a per-run unique name
  -- (#488 note 3): the old cwd copies (mp-leg-N.lua in the repo root)
  -- polluted the working tree, collided across specs (every spec
  -- counted from 1), and a leftover could be committed — the privacy
  -- guard scans every repo file. os.tmpname() returns an unopenable
  -- "\sij8." on this Windows Lua 5.1, so the name is built by hand.
  local legDir = os.getenv("TEMP") or os.getenv("TMP") or os.getenv("TMPDIR") or "/tmp"
  legDir = legDir:gsub("([^:/\\])[/\\]+$", "%1")
  local function sweepStaleLegs(dir, prefix, maxAgeSec)
    maxAgeSec = maxAgeSec or 1800
    local now = os.time()
    local pat = "^" .. prefix:gsub("(%W)", "%%%1") .. "(%d+)%-"
    local sep = IS_WIN and "\\" or "/"
    local cmd
    if IS_WIN then
      local winDir = dir:gsub("/", "\\"):gsub("\\+$", "")
      cmd = 'dir /b /a-d "' .. winDir .. "\\" .. prefix .. '*" 2>nul'
    else
      cmd = "ls -1 " .. qPath(dir) .. " 2>/dev/null"
    end
    local p = io.popen(cmd)
    if not p then return end
    for line in p:lines() do
      local name = line:gsub("\r$", "")
      local ts = tonumber(name:match(pat))
      if ts ~= nil and (now - ts) > maxAgeSec then
        os.remove(dir:gsub("[/\\]+$", "") .. sep .. name)
      end
    end
    p:close()
  end
  sweepStaleLegs(legDir, "mp-leg-hw-")
  local legBase = legDir
    .. "/mp-leg-hw-" .. tostring(os.time()) .. "-" .. tostring(math.floor(os.clock() * 100000))
  local function legFile(text)
    legCounter = legCounter + 1
    local path = legBase .. "-" .. legCounter .. ".lua"
    local f, err = io.open(path, "w")
    assert(f, "failed to write temp leg file " .. path .. ": " .. tostring(err))
    f:write(text)
    f:close()
    return path
  end
  local basePath, baseCA = legFile(shipped), legFile(shippedCA)
  local bn, bk, bout = runLeg(basePath, baseCA)
  os.remove(basePath); os.remove(baseCA)
  print(("G. baseline (unmutated, same command): %s check(s), %s failed"):format(tostring(bn), tostring(bk)))
  check(bn ~= nil and bn > 0 and bk == 0,
    "G: the unmutated file must run through the leg command and report 0 failed — the mutation"
      .. " legs below prove nothing otherwise. Output:\n" .. bout:sub(-400))
  local MUTANTS = {
    { "the healing gate dropped", "\t\t\t\tif Verdict.healingContext(spec) then\n", "\t\t\t\tif true then\n" },
    { "the healing view keeps every word", "\t\t\t\tif keep[w] then\n", "\t\t\t\tif true then\n" },
    { "the recorded melee role ignored", "\tif spec.recordedRole == \"melee\" then return false end\n", "" },
    { "the decline sizes not printed",
      "\t\t\t\t\tif sized ~= nil and plain ~= nil and type(tr) == \"string\" then\n", "\t\t\t\t\tif false then\n" },
    { "the HEALER role check dropped", " and spec.clientRole == \"HEALER\"", "" },
    { "the 'spell' order-word check dropped", "\n\t\tand (spec.role == \"spell\" or spec.role == \"healer\")", "" },
    { "the model-on check dropped", "\t\t\tif type(Arb) == \"table\" and Arb.ENABLED == true then\n\t\t\t\ttd =",
      "\t\t\tif type(Arb) == \"table\" then\n\t\t\t\ttd =" },
    { "the Spell Power fold dropped from the tier walk",
      "\t\tcand = Verdict.foldSpellPowerIntoHealing(cand)\n\t\teq = Verdict.foldSpellPowerIntoHealing(eq)\n", "" },
    { "the Spell Power fold dropped from the model",
      "\t\tcandStats = Verdict.foldSpellPowerIntoHealing(candStats)\n\t\teqStats = Verdict.foldSpellPowerIntoHealing(eqStats)\n", "" },
    { "the enchant guard dropped", "\t\t\t\tif eSide ~= nil then\n", "\t\t\t\tif false then\n" },
    { "the enchant scan finds nothing",
      "if Verdict.enchantMayHeal(payload) then return side[2], payload end", "" },
    { "the healing-words check dropped",
      "\t\tif low:find(w, 1, true) then return true end\n", "" },
    { "unknown enchant text read as melee-only",
      "\t\tif low:find(w, 1, true) then return false end\n\tend\n\treturn true\n",
      "\t\tif low:find(w, 1, true) then return false end\n\tend\n\treturn false\n" },
    { "the hovered side's enchant not read", "{ { wornLines, \"worn\" }, { candLines, \"candidate\" } }",
      "{ { wornLines, \"worn\" } }" },
    { "the hint not gated on the blind checks", "elseif blind == nil and Verdict.healerRoleHint(spec) then",
      "elseif Verdict.healerRoleHint(spec) then" },
    { "the hint ignores the recorded role", "return spec.recordedRole == nil and levelingContext(spec)",
      "return levelingContext(spec)" },
    { "a nil context not read as Leveling", "return c == nil or c == \"leveling\"",
      "return c == \"leveling\"" },
    { "the possessive reads twice", "lose[#lose + 1] = (enchant.worn ~= \"\") and (enchant.worn .. \" enchant\") or \"enchant\"",
      "lose[#lose + 1] = (enchant.worn ~= \"\") and (\"its \" .. enchant.worn .. \" enchant\") or \"its enchant\"" },
    { "the spec-names-healer rule dropped", "\tif Verdict.specNamesHealer(spec) then return true end\n", "" },
    { "the hint shown where the tree names the healer", " and not Verdict.specNamesHealer(spec)", "" },
    { "the fallback names the healer (profileSource talents)",
      "return type(spec) == \"table\" and type(spec.talentTree) == \"string\" and spec.talentTree ~= \"\"",
      "return type(spec) == \"table\" and (spec.profileSource == \"talents\" or (type(spec.talentTree) == \"string\" and spec.talentTree ~= \"\"))" },
    { "a Gear-for pick names the healer",
      "return type(spec) == \"table\" and type(spec.talentTree) == \"string\" and spec.talentTree ~= \"\"",
      "return type(spec) == \"table\" and (spec.profileSource == \"chosen\" or (type(spec.talentTree) == \"string\" and spec.talentTree ~= \"\"))" },
    { "the Leveling/no-role gate dropped",
      "\tif spec.recordedRole ~= \"spell\" and levelingContext(spec) then return false end\n", "" },
  }
  -- ChestAdvisor.lua mutants (the spec's own buildSpec paths).
  local ADVISOR_MUTANTS = {
    { "Auto's tree never consulted", "\t\tif talent == nil and auto ~= nil then talent, fromTree = auto.entry, auto.tree end\n", "" },
    { "an agreeing role not carried", "\t\t\t\trecordedRole = recorded,\n", "\t\t\t\trecordedRole = nil,\n" },
    { "a recorded Melee role ignored by Auto", "local agrees = recorded ~= nil and auto ~= nil and orderWordAgreesWithRecorded(auto.entry.orderWord, recorded)",
      "local agrees = recorded ~= nil and auto ~= nil" },
    { "an agreeing Gear-for pick drops the tree", "\t\t\ttalentTree = chosenTree,\n", "" },
    { "a disagreeing Gear-for pick keeps the tree",
      "local chosenTree = (agreeing and (agreeing.entry == entry\n\t\t\tor (agreeing.entry.name == entry.name and agreeing.entry.weightsKey == entry.weightsKey)))\n\t\t\tand agreeing.tree or nil",
      "local chosenTree = agreeing and agreeing.tree or nil" },
    { "the tree pick not marked", "\t\t\t\ttalentTree = fromTree,\n", "" },
    { "a client name match marked as the tree", "\t\t\t\ttalentTree = fromTree,\n", "\t\t\t\ttalentTree = fromTree or talent.name,\n" },
    { "the fallback marked as the tree", "\t         profileSource = \"talents\",\n\t         context = contextWord(),",
      "\t         profileSource = \"talents\", talentTree = (si and si.name) or nil,\n\t         context = contextWord()," },
    { "the fallback path's recordedRole removed",
      "\t         context = contextWord(),\n"
        .. "\t         -- Card t_794d4051 (S2): the tank posture (Tank authority).\n"
        .. "\t         tankPosture = postureWord(),\n"
        .. "\t         -- the recorded `/up role` word, read only (healer weapon seam)\n"
        .. "\t         recordedRole = playerRole(token) }",
      "\t         context = contextWord(),\n"
        .. "\t         -- Card t_794d4051 (S2): the tank posture (Tank authority).\n"
        .. "\t         tankPosture = postureWord() }" },
    { "the talents path's context removed",
      "\t\t\t\tcontext = contextWord(),\n"
        .. "\t\t\t\t-- Card t_794d4051 (S2): the tank posture (Tank authority).\n"
        .. "\t\t\t\ttankPosture = postureWord(),\n\t\t\t\t-- No role is recorded on this path",
      "\t\t\t\t-- Card t_794d4051 (S2): the tank posture (Tank authority).\n"
        .. "\t\t\t\ttankPosture = postureWord(),\n\t\t\t\t-- No role is recorded on this path" },
    { "the chosen path's recordedRole removed", "\t\t\trecordedRole = playerRole(token),\n", "" },
  }
  for _, m in ipairs(MUTANTS) do m.ca = false end
  for _, m in ipairs(ADVISOR_MUTANTS) do m.ca = true; MUTANTS[#MUTANTS + 1] = m end
  for _, m in ipairs(MUTANTS) do
    local src = m.ca and shippedCA or shipped
    local s, e = src:find(m[2], 1, true)
    check(s ~= nil, "G: mutation anchor present: " .. m[1])
    check(s == nil or src:find(m[2], e + 1, true) == nil, "G: mutation anchor is unique: " .. m[1])
    if s ~= nil and bk == 0 then
      local mutated = src:sub(1, s - 1) .. m[3] .. src:sub(e + 1)
      local vpath = legFile(m.ca and shipped or mutated)
      local apath = legFile(m.ca and mutated or shippedCA)
      local n, k, out = runLeg(vpath, apath)
      os.remove(vpath); os.remove(apath)
      print(("G. mutant %-38s %s"):format(m[1],
        (n == nil) and "NO RESULT LINE" or (k > 0 and ("killed (" .. k .. "/" .. n .. ")") or "SURVIVED")))
      check(n ~= nil, "G: the mutant leg printed its result line: " .. m[1] .. ". Output:\n" .. out:sub(-400))
      check(n ~= nil and k > 0, "G: the spec fails on the mutant: " .. m[1])
    end
  end
end

print(("%d check(s), %d failed"):format(checks, failed))
if failed > 0 then os.exit(1) end
