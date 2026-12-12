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
-- the hint never showed). The fix is in the pack-owned model: for a
-- healer-spell spec (clientRole "HEALER", role "spell" — the shape the
-- gate's own first test names), H.applies defers to Verdict.healingContext.
-- A spec that does not present that shape is not the gate's subject and
-- keeps the profile-only answer the older specs pin.
--
-- Pins:
--   A. H.applies gate shapes: no-role Leveling and recorded-"melee" are
--      refused; recorded-"spell", Dungeon/Raid, and a talent tree naming
--      the healer are admitted; bare and non-healer specs are unchanged.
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
  check(H.applies(priestSpec({ context = "leveling", recordedRole = "melee" })) == false,
    "A2. applies: Leveling, recorded role 'melee' -> false (a recorded melee is not a healing evaluation)")
  check(H.applies(priestSpec({ context = "dungeon", recordedRole = "melee" })) == false,
    "A2b. applies: Dungeon, recorded role 'melee' -> false (the melee refusal is not Leveling-only)")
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
  local CAND = { canUse = true, line = { "Parity Chest of the Trade", "Chest",
    "16 Armor", "+12 Intellect", "+8 Healing" } }
  local WORN = { line = { "Worn Chest of the Parish", "Chest",
    "14 Armor", "+9 Intellect", "+8 Healing", "+5 Spirit" } }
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
