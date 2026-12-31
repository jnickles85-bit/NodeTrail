-- healer_role_gate_spec.lua — Audit S2-04 (Wonder A-6): Healer v2 must hold
-- the A-6 gate itself.
--
-- The vendored seams withhold the healing evaluation from a healer-spell
-- spec that has not chosen a role (Verdict.healingContext: Leveling with no
-- recorded role is not a healing evaluation, and a recorded "melee" is not
-- one either), and promise the row Verdict.HEALER_ROLE_HINT instead. But
-- both seams' non-healing branches still call Verdict.arbitrateModel, which
-- walks every registered model — and H.applies used to check only that the
-- weightsKey names a healer profile, so Healer v2 answered the very pairs
-- the gate kept back (Hark probe6: a Holy Priest in Leveling with no role
-- read TRADE_OFF with arbitration.model = "healer" and the model's reason;
-- the hint never showed). The fix is in the pack-owned model: for every
-- spec the client identifies as a healer (clientRole "HEALER"), H.applies
-- defers to Verdict.healingContext. A spec the client does not so
-- identify is not the gate's subject and keeps the profile-only answer
-- the older specs pin. (Ara's review of the first cut rejected a narrower
-- subject test that also required role "spell": buildSpec derives `role`
-- from the recorded /up role word first, so a healer who recorded "melee"
-- carries role "melee" — that test never consulted the gate for the very
-- population it refuses. A2/A2b pin the builder's real recorded-melee
-- shape: role and recordedRole both "melee".)
--
-- Pins:
--   A. H.applies gate shapes: no-role Leveling and recorded-"melee" (the
--      builder's shape) are refused; recorded-"spell", Dungeon/Raid, and
--      a talent tree naming the healer are admitted; bare and non-healer
--      specs are unchanged; a gate that cannot be consulted (Verdict
--      missing, gate throwing) reads closed.
--   B. Verdict.arbitrateModel (the call both non-healing seams make): the
--      same pair is unanswered for a role-less healer and answered, by the
--      healer model, once a role is chosen.
--   C. Verdict.evaluate armour seam end-to-end: a role-less Leveling
--      healer's Trade-off keeps its own answer, carries no arbitration,
--      and shows the role hint; with the role recorded the model's answer
--      rides the row and no hint shows.
--   D. Off the seams nothing moves: H.judge still judges a role-less
--      healer's pair when called directly (the gate is on arbitration
--      ownership, not on the model's math), and a pair the strict layer
--      decides reads the same with no model consulted.
--   E. Verdict.compareWeapon weapon seam end-to-end (the gate-parity
--      spec's pair): a role-less Leveling healer's weapon Trade-off keeps
--      its own answer, the model is never asked (H.judge call count), and
--      the row carries the role hint; a recorded-"melee" healer (the
--      builder's shape) is likewise never asked, and gains no hint.
--
-- Run from the repo root:  lua5.1 tests/healer_role_gate_spec.lua

local here = (arg and arg[0] or "tests/healer_role_gate_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

_G.UnitLevel = function() return 60 end
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
local A = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
_G.Arbitration = A

local pkg = {}
local H = assert(loadfile(root .. "/MightiePack/Modules/Models/Healer.lua"))("MightiePack", pkg)
check(type(H) == "table" and pkg.Models.Healer == H, "setup: Healer v2 loads and attaches to pkg.Models")
check(type(V.models) == "table" and #V.models == 1 and V.models[1] == H,
  "setup: Healer v2 is the only registered model in this harness")

-- A healer-spell spec (the gate's subject), Holy Priest.
local function priestSpec(extra)
  local s = { class = "PRIEST", weightsKey = "holy", level = 60,
    clientRole = "HEALER", role = "spell" }
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end

local TOTALS60 = {
  level = 60, pool = 6200, bonusHealing = 450, bonusDamage = 0,
  crit = 14.0, haste = 0, regenCasting = 35,
  stats = { Strength = 50, Agility = 50, Stamina = 280,
    Intellect = 340, Spirit = 240, Armor = 1200 },
}

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. H.APPLIES GATE SHAPES
-- ═══════════════════════════════════════════════════════════════════════════════
do
  check(V.healingContext(priestSpec({ context = "leveling" })) == false,
    "PRECONDITION: the A-6 gate withholds a Leveling healer with no recorded role")
  check(V.healerRoleHint(priestSpec({ context = "leveling" })) == true,
    "PRECONDITION: the missing role is the one thing keeping this spec out")

  check(H.applies(priestSpec({ context = "leveling" })) == false,
    "A1. applies: Leveling, no recorded role -> false (the gate's subject, the gate's answer)")
  check(H.applies(priestSpec({ context = "leveling", role = "melee", recordedRole = "melee" })) == false,
    "A2. applies: Leveling, recorded 'melee' in the builder's shape (role and recordedRole "
      .. "both 'melee') -> false (a recorded melee is not a healing evaluation)")
  check(H.applies(priestSpec({ context = "dungeon", role = "melee", recordedRole = "melee" })) == false,
    "A2b. applies: Dungeon, recorded 'melee' in the builder's shape -> false "
      .. "(the melee refusal is not Leveling-only)")
  check(H.applies({ class = "PALADIN", weightsKey = "holy", level = 60, context = "leveling",
      clientRole = "HEALER", role = "melee", recordedRole = "melee" }) == false,
    "A2c. applies: Holy Paladin, recorded 'melee' in the builder's shape -> false "
      .. "(the shape Ara drove against the first cut)")
  check(H.applies({ class = "DRUID", weightsKey = "resto", level = 60, context = "leveling",
      clientRole = "HEALER", role = "melee", recordedRole = "melee" }) == false,
    "A2d. applies: Resto Druid, recorded 'melee' in the builder's shape -> false")
  check(H.applies(priestSpec({ context = "leveling", recordedRole = "spell" })) == true,
    "A3. applies: Leveling, recorded role 'spell' -> true")
  check(H.applies(priestSpec({ context = "dungeon" })) == true,
    "A4. applies: Dungeon, no recorded role -> true (a healing evaluation)")
  check(H.applies(priestSpec({ context = "raid" })) == true,
    "A4b. applies: Raid, no recorded role -> true")
  check(H.applies(priestSpec({ context = "leveling", talentTree = "Holy" })) == true,
    "A5. applies: Leveling, talent tree names the healer -> true")
  check(H.applies({ class = "PRIEST", weightsKey = "holy" }) == true,
    "A6. applies: a bare spec (no role fields at all) keeps the profile-only answer -> true")
  check(H.applies(priestSpec({ weightsKey = "shadow", context = "leveling" })) == false,
    "A7. applies: a non-healer profile is still excluded -> false")

  -- A gate that cannot be consulted reads closed. (Ara's review: the
  -- property was real in the code but pinned by nothing — her M2/M3
  -- mutations, cannot-consult flipped open, survived the whole suite.)
  local savedVerdict = _G.Verdict
  _G.Verdict = nil
  check(H.applies(priestSpec({ context = "dungeon" })) == false,
    "A8. applies: no Verdict to consult (a Dungeon healer the gate would admit) -> false "
      .. "(reads closed, not open)")
  _G.Verdict = savedVerdict
  local savedGate = V.healingContext
  V.healingContext = function() error("gate boom") end
  check(H.applies(priestSpec({ context = "dungeon" })) == false,
    "A9. applies: the gate throws -> false (reads closed, not open)")
  V.healingContext = savedGate
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. ARBITRATEMODEL: THE CALL BOTH NON-HEALING SEAMS MAKE
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local cand = { Healing = 50, Intellect = 20 }
  local eq   = { Healing = 30, Intellect = 26 }

  local bv, _, bd = V.arbitrateModel(cand, eq, priestSpec({ context = "leveling", recordedRole = "spell" }), TOTALS60)
  check(bv ~= nil and type(bd) == "table" and bd.model == "healer",
    "B0. PRECONDITION: with a role chosen the healer model answers this pair (got "
      .. tostring(bv) .. ")")

  local nv = V.arbitrateModel(cand, eq, priestSpec({ context = "leveling" }), TOTALS60)
  check(nv == nil,
    "B1. arbitrateModel: Leveling, no recorded role -> no model answers (got " .. tostring(nv) .. ")")
  local mv = V.arbitrateModel(cand, eq, priestSpec({ context = "leveling", recordedRole = "melee" }), TOTALS60)
  check(mv == nil,
    "B2. arbitrateModel: recorded role 'melee' -> no model answers (got " .. tostring(mv) .. ")")
  local mv2 = V.arbitrateModel(cand, eq, priestSpec({ context = "leveling", role = "melee",
    recordedRole = "melee" }), TOTALS60)
  check(mv2 == nil,
    "B2b. arbitrateModel: recorded 'melee' in the builder's shape (role 'melee') -> no model "
      .. "answers (got " .. tostring(mv2) .. ") — the shape the first cut's subject test let through")
  local sv, _, sd = V.arbitrateModel(cand, eq, priestSpec({ context = "leveling", recordedRole = "spell" }), TOTALS60)
  check(sv ~= nil and type(sd) == "table" and sd.model == "healer",
    "B3. arbitrateModel: recorded role 'spell' -> the healer model answers as before")
  local dv, _, dd = V.arbitrateModel(cand, eq, priestSpec({ context = "dungeon" }), TOTALS60)
  check(dv ~= nil and type(dd) == "table" and dd.model == "healer",
    "B4. arbitrateModel: Dungeon, no recorded role -> the healer model answers as before")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. EVALUATE ARMOUR SEAM, END TO END (the parity spec's pair and totals,
--    plus a measured Spirit slope so the model COULD judge the pair)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- Use Stamina (ranked on Maxroll Holy leveling: Healing Power > Intellect >
  -- Stamina) so the pair remains a genuine trade-off at Leveling.
  local CAND = { canUse = true, line = { "Parity Chest of the Trade", "Chest",
    "16 Armor", "+12 Intellect", "+8 Healing" } }
  local WORN = { line = { "Worn Chest of the Parish", "Chest",
    "14 Armor", "+9 Intellect", "+8 Healing", "+5 Stamina" } }
  local TOTALS34 = {
    pool = 2060, regenCasting = 5.5885, crit = 6.38, bonusHealing = 36, level = 34,
    regenMeasured = true, spiritSlope = 0.05,
    spell = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 },
    stats = { Intellect = 101, Spirit = 80 },
  }
  local function pallySpec(extra)
    local s = { class = "PALADIN", weightsKey = "holy", level = 34,
      context = "leveling", role = "spell", clientRole = "HEALER" }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
  end

  local rv, rr, rd = V.evaluate(CAND, WORN, pallySpec({ recordedRole = "spell" }), nil, nil, TOTALS34)
  check(type(rd) == "table" and rd.arbitration ~= nil,
    "C0. PRECONDITION: with a role recorded the healing branch answers this armour pair "
      .. "(v1 itself — the paladin carries a measured spell record — with v2 behind it; "
      .. "verdict " .. tostring(rv) .. ")")

  local nv, nr, nd = V.evaluate(CAND, WORN, pallySpec(), nil, nil, TOTALS34)
  check(nv == "TRADE_OFF",
    "C1. armour, Leveling, no role: the pair keeps its own Trade-off answer (got "
      .. tostring(nv) .. ": " .. tostring(nr) .. ")")
  check(not (type(nd) == "table" and nd.arbitration ~= nil),
    "C1. armour, Leveling, no role: no arbitration rides the row")
  check(type(nr) == "string" and nr:find(V.HEALER_ROLE_HINT, 1, true) ~= nil,
    "C1. armour, Leveling, no role: the row carries the role hint the gate promises (got "
      .. tostring(nr) .. ")")

  local sv, sr, sd = V.evaluate(CAND, WORN, pallySpec({ recordedRole = "spell" }), nil, nil, TOTALS34)
  check(type(sd) == "table" and sd.arbitration ~= nil,
    "C2. armour, Leveling, role recorded: the healing branch's answer rides the row as before")
  check(type(sr) == "string" and sr:find(V.HEALER_ROLE_HINT, 1, true) == nil,
    "C2. armour, Leveling, role recorded: no role hint where the model was asked")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. OFF THE SEAMS, NOTHING MOVES
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- The model's math is not gated — only its ownership of arbitrated pairs.
  local res = H.judge({ Healing = 50, Intellect = 20 }, { Healing = 30, Intellect = 26 },
    priestSpec({ context = "leveling" }), TOTALS60)
  check(type(res) == "table" and res.model == "healer",
    "D1. H.judge called directly still judges a role-less healer's pair")

  -- A pair the strict layer decides never reaches any seam.
  local CAND = { canUse = true, line = { "Parity Chest of the Trade", "Chest",
    "16 Armor", "+12 Intellect", "+20 Healing", "+5 Spirit" } }
  local WORN = { line = { "Worn Chest of the Parish", "Chest",
    "14 Armor", "+9 Intellect", "+8 Healing" } }
  local TOTALS34 = {
    pool = 2060, regenCasting = 5.5885, crit = 6.38, bonusHealing = 36, level = 34,
    regenMeasured = true, spiritSlope = 0.05,
    spell = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 },
    stats = { Intellect = 101, Spirit = 80 },
  }
  local spec = { class = "PALADIN", weightsKey = "holy", level = 34,
    context = "leveling", role = "spell", clientRole = "HEALER" }
  local uv, _, ud = V.evaluate(CAND, WORN, spec, nil, nil, TOTALS34)
  check(uv == "UPGRADE",
    "D2. a strictly-better pair under a role-less healer spec still reads Upgrade (got "
      .. tostring(uv) .. ")")
  check(not (type(ud) == "table" and ud.arbitration ~= nil),
    "D2. and no arbitration rides a pair the strict layer decided")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. COMPAREWEAPON WEAPON SEAM, END TO END (the gate-parity spec's pair:
--    Healing equal, +30 Intellect vs −31 Spirit, proc and enchant on the
--    worn side — a strict Trade-off the healing branch prices when asked).
--    "The model is not asked" is observed directly: H.judge is wrapped
--    with a counter, the way the parity spec wraps Arbitration.judge.
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local PROC = "Chance on hit: Sear the target with a vortex of blazing wind,"
    .. " dealing 39 to 59 Holystorm damage. Deals 3 times as much damage to Wolves and Worgen."
  local ZWEI = { "Polished ZweiHander of Healing", "Two-Hand  Sword",
    "37 - 57 Damage  Speed 3.60", "(13.1 damage per second)", "+40 Intellect",
    "Equip: Increases healing done by up to 20 and damage done by up to 7"
      .. " for all magical spells and effects" }
  local WOLF = { "Wolfsbane", "Two-Hand  Sword", "69 - 105 Damage  Speed 3.40",
    "(25.6 damage per second)", "+9 Stamina", "+10 Intellect", "+31 Spirit",
    "Equip: Increases healing done by up to 20 for all magical spells and effects",
    PROC, "Enchanted: Weapon Damage +5" }
  local TOTALS34 = {
    pool = 2060, regenCasting = 5.5885, crit = 6.38, bonusHealing = 36, level = 34,
    regenMeasured = true, spiritSlope = 0.05,
    spell = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 },
    stats = { Intellect = 101, Spirit = 80 },
  }
  local function pallySpec(extra)
    local s = { class = "PALADIN", weightsKey = "holy", level = 34,
      context = "leveling", role = "spell", clientRole = "HEALER" }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
  end

  local judgeCalls = 0
  local realJudge = H.judge
  H.judge = function(...) judgeCalls = judgeCalls + 1; return realJudge(...) end
  local savedUnitLevel = _G.UnitLevel
  _G.UnitLevel = function() return 34 end

  local rv, _, rd = V.compareWeapon(ZWEI, WOLF, true, pallySpec({ recordedRole = "spell" }),
    true, nil, nil, TOTALS34)
  check(type(rd) == "table" and rd.arbitration ~= nil,
    "E0. PRECONDITION: with a role recorded the healing branch answers this weapon pair "
      .. "(verdict " .. tostring(rv) .. ")")

  judgeCalls = 0
  local nv, nr, nd = V.compareWeapon(ZWEI, WOLF, true, pallySpec(), true, nil, nil, TOTALS34)
  check(nv == "TRADE_OFF",
    "E1. weapon, Leveling, no role: the pair keeps its own Trade-off answer (got "
      .. tostring(nv) .. ": " .. tostring(nr) .. ")")
  check(not (type(nd) == "table" and nd.arbitration ~= nil),
    "E1. weapon, Leveling, no role: no arbitration rides the row")
  check(judgeCalls == 0,
    "E1. weapon, Leveling, no role: the model is never asked (asked " .. judgeCalls .. ")")
  check(type(nr) == "string" and nr:find(V.HEALER_ROLE_HINT, 1, true) ~= nil,
    "E1. weapon, Leveling, no role: the row carries the role hint (got " .. tostring(nr) .. ")")

  judgeCalls = 0
  local mv, mr, md = V.compareWeapon(ZWEI, WOLF, true,
    pallySpec({ role = "melee", recordedRole = "melee" }), true, nil, nil, TOTALS34)
  check(mv == "TRADE_OFF",
    "E2. weapon, recorded 'melee' (builder's shape): the pair keeps its own Trade-off answer "
      .. "(got " .. tostring(mv) .. ": " .. tostring(mr) .. ")")
  check(not (type(md) == "table" and md.arbitration ~= nil),
    "E2. weapon, recorded 'melee': no arbitration rides the row")
  check(judgeCalls == 0,
    "E2. weapon, recorded 'melee': the model is never asked (asked " .. judgeCalls
      .. ") — on the first cut's subject test it was asked and declined on the weapon's "
      .. "unpriced words, so the row alone could not show the difference")
  check(type(mr) == "string" and mr:find(V.HEALER_ROLE_HINT, 1, true) == nil,
    "E2. weapon, recorded 'melee': no role hint (the hint is for the missing role only)")

  H.judge = realJudge
  _G.UnitLevel = savedUnitLevel
end

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: Healer v2 holds the A-6 gate — a healer-spell "
  .. "spec with no chosen role (or a recorded melee) is declined by "
  .. "H.applies, so neither seam's model walk can answer its pairs and the "
  .. "role hint shows; role-chosen and Dungeon/Raid healers arbitrate "
  .. "exactly as before"):format(checks))
