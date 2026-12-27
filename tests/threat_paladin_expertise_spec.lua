-- threat_paladin_expertise_spec.lua — card t_0acffaae (Dec 27 2026):
-- PRICE EXPERTISE FOR THE PROT PALADIN THREAT KIT (parity with Warrior/Bear;
-- wide band, threat-only). Source: Tessa's report
-- `Expertise for Tanks — Research Report (Tessa, 2026-12-27)` §5-§7.
--
-- What this spec pins (all RED on base 4ca1560):
--   A. WORD CLASSES — Expertise is PRICED on the paladin kit (it was in the
--      REFUSED list); ExpertiseRating stays refused everywhere (no conversion
--      invented); the warrior/bear answers are unchanged.
--   B. THE VERDICT — T.judge({Expertise=1},{},protSpec,totals) prices instead
--      of refusing `moves_unpriced` with "the pair moves Expertise, which the
--      tank threat model does not price"; margin +1.176% of reference TPS at
--      45-49 dungeon; the reverse direction prices with a declared baseline.
--   C. THE WIDE BAND — band legs: target avoidance ±25%, "expertise reduces
--      dodge only", melee-tagged rotation share ±25%, and the pre-card
--      miss-only sheet (target avoidance off). A lone +1% Expertise line
--      (margin +1.18%, above the 0.5% floor) is held inside its band: state
--      "neu", band == margin — it does not clear the gain gate alone.
--   D. CAPS — dodge/parry clamp at the target bases; past the 6.5 pp soft cap
--      every point counts half (dossier conflict C-17).
--   E. ONE TARGET-AVOIDANCE DEFINITION — the paladin sheet carries no second
--      dodge/parry table: the numbers are T.WARRIOR_CONTEXTS' (which agree with
--      T.BEAR_CONTEXTS), proven by mutating the shared table.
--   F. THREAT AXIS ONLY — Tank.lua UNMEASURED_ORDER still names Expertise for
--      the survival axis (Tank.judge returns 0 for it), the posture gate's
--      veto stays on survival (an Expertise gain can never outvote a survival
--      loss), and Threat.wordClass calls Expertise "priced" so the authority's
--      dropThreatPriced removes "expertise not measured for tanks" from the
--      tail (the end-to-end decide-level pin lives in
--      tests/touchstone_s5_unmeasured_spec.lua, section H).
--   G. STATFOCUS — the PALADIN-only Expertise skip is gone: the paladin probe
--      list now carries the same Expertise row the warrior/bear get, and the
--      live paladin reading reports it.
--
-- Run from the repo root:  lua5.1 tests/threat_paladin_expertise_spec.lua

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
local function near(a, b, eps)
  return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-9)
end

_G.UnitLevel = function() return 60 end
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
local A = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
_G.Arbitration = A
local pkg = { Models = {} }
assert(loadfile(MODELS .. "Physical.lua"))("MightiePack", pkg)
local Tank = assert(loadfile(MODELS .. "Tank.lua"))("MightiePack", pkg)
local T = assert(loadfile(MODELS .. "Threat.lua"))("MightiePack", pkg)
local SF = assert(loadfile(MODELS .. "StatFocus.lua"))("MightiePack", pkg)

-- The L48 reference character fixture (same numbers threat_arbitration_spec uses).
local l48Totals = {
  level = 48, pool = 0, regenCasting = 0, crit = 5, haste = 0,
  hpPerStamina = 15, bonusHealing = 200 * 48 / 47, bonusDamage = 159 * 48 / 47,
  stats = { Strength = 170 * 48 / 47, Agility = 75 * 48 / 47, Stamina = 190 * 48 / 47,
    Intellect = 130 * 48 / 47, Spirit = 95 * 48 / 47, Armor = 3100 * 48 / 47 },
}
local l48Spec = { class = "PALADIN", weightsKey = "prot", level = 48, context = "dungeon",
  role = "spell", clientRole = "TANK" }
local wSpec = { class = "WARRIOR", weightsKey = "prot", level = 48, context = "dungeon",
  role = "melee", clientRole = "TANK" }
local bSpec = { class = "DRUID", weightsKey = "feral_bear", level = 48, context = "dungeon",
  role = "melee", clientRole = "TANK" }

local function judge(exp, spec, totals, eq)
  return T.judge({ Expertise = exp }, eq or {}, spec or l48Spec, totals or l48Totals)
end

-- ═══════════════════════════════════════════════════════════════════════════
-- A. WORD CLASSES
-- ═══════════════════════════════════════════════════════════════════════════
check(T.wordClass("Expertise", 48) == "priced",
  "A. wordClass(Expertise, 48) is priced on the paladin kit (got " .. tostring(T.wordClass("Expertise", 48)) .. ")")
check(T.wordClass("ExpertiseRating", 48) == "refused"
  and T.wordClass("ExpertiseRating", 60) == "refused",
  "A. ExpertiseRating stays refused everywhere (no conversion invented)")
check(T.wordClass("Expertise", 48, l48Spec) == "priced",
  "A. wordClass(Expertise, 48, paladinSpec) is priced")
for _, b in ipairs(T.BRACKETS) do
  check(T.wordClass("Expertise", b.top) == "priced",
    "A. Expertise is priced in bracket " .. b.key)
end
do
  local inPriced, inRefused = false, false
  for _, w in ipairs(T.PRICED_ORDER) do if w == "Expertise" then inPriced = true end end
  for _, w in ipairs(T.REFUSED_ORDER) do
    if w == "Expertise" then inRefused = true end
  end
  check(inPriced and not inRefused,
    "A. PRICED_ORDER carries Expertise and REFUSED_ORDER does not")
  local erRefused = false
  for _, w in ipairs(T.REFUSED_ORDER) do if w == "ExpertiseRating" then erRefused = true end end
  check(erRefused, "A. REFUSED_ORDER still carries ExpertiseRating")
end
-- Regression: the warrior and bear answers are unchanged.
check(T.wordClass("Expertise", 48, wSpec) == "priced"
  and T.wordClass("ExpertiseRating", 48, wSpec) == "refused",
  "A. warrior kit still prices Expertise and refuses ExpertiseRating")
check(T.wordClass("Expertise", 48, bSpec) == "priced"
  and T.wordClass("ExpertiseRating", 48, bSpec) == "refused",
  "A. bear kit still prices Expertise and refuses ExpertiseRating")

-- The weight table publishes the Expertise column and no longer refuses it.
do
  local t = T.weightTable("45-49")
  check(type(t) == "table" and t.refused.Expertise == nil and t.zero.Expertise == nil,
    "A. weightTable(45-49): Expertise is neither refused nor declared zero")
  local r = t.contexts.dungeon
  check(near(r.Expertise, 0.011917197611, 5e-12),
    "A. 45-49 dungeon Expertise weight is +1.1917% of reference TPS per point (got "
      .. tostring(r.Expertise) .. ")")
  check(near(t.contexts.leveling.Expertise, 0.011219148739, 5e-12)
    and near(t.contexts.raid.Expertise, 0.012566874230, 5e-12),
    "A. 45-49 leveling / raid Expertise weights pinned")
  check(near(T.weightTable("60").contexts.dungeon.Expertise, 0.011080698102, 5e-12),
    "A. 60 dungeon Expertise weight pinned")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- B. THE VERDICT — it prices instead of refusing
-- ═══════════════════════════════════════════════════════════════════════════
do
  local v, why, cause = T.judge({ Expertise = 1 }, {}, l48Spec, l48Totals)
  check(type(v) == "table",
    "B. judge({Expertise=1}) returns a verdict, not a refusal (got " .. tostring(why)
      .. " / " .. tostring(cause) .. ")")
  if type(v) == "table" then
    check(near(v.margin, 0.011759783314, 1e-9),
      string.format("B. 45-49 dungeon +1%% Expertise margin is +1.17598%% (got %.12f)", v.margin))
    check(v.pricedMove == true and v.kit == "prot_paladin"
      and v.bracket == "45-49" and v.context == "dungeon",
      "B. the verdict is a priced prot_paladin move in the 45-49 dungeon context")
    check(type(v.terms) == "table" and type(v.zeroTerms) == "table"
      and type(v.terms.white) == "number" and (v.terms.white - v.zeroTerms.white) > 0,
      "B. the Expertise contribution lands on the melee-tagged terms (white swings)")
    check(v.driving == "white swings", "B. driving term is white swings (got " .. tostring(v.driving) .. ")")
    check(v.reason:find("more threat", 1, true) == nil and v.reason:find("about even", 1, true) ~= nil,
      "B. the lone +1% line reads about even, not more threat (got " .. tostring(v.reason) .. ")")
    for _, ctx in ipairs(T.CONTEXT_ORDER) do
      local bc = v.byContext[ctx]
      check(type(bc) == "table" and type(bc.margin) == "number" and type(bc.band) == "number",
        "B. byContext." .. ctx .. " present")
    end
    check(near(v.byContext.leveling.margin, 0.011077177593, 1e-9)
      and near(v.byContext.dungeon.margin, 0.011759783314, 1e-9)
      and near(v.byContext.raid.margin, 0.012394556111, 1e-9),
      "B. byContext margins pinned: leveling +1.108%, dungeon +1.176%, raid +1.239%")
  end
  -- Direction reverse with a declared worn Expertise baseline (the reference
  -- snapshot carries none, so a bare removal prices 0 — same as warrior/bear).
  local j1a, j1b = judge(1), judge(1)
  check(type(j1a) == "table" and type(j1b) == "table" and j1a.margin == j1b.margin,
    "B. repeated calls are deterministic")
  local eqWith = {}
  for k, v2 in pairs(l48Totals) do eqWith[k] = v2 end
  eqWith.expertise = 1
  local rev = T.judge({}, { Expertise = 1 }, l48Spec, eqWith)
  check(type(rev) == "table" and near(rev.margin, -0.011623098198, 1e-9),
    "B. reverse direction (baseline 1% worn, candidate 0%) is a loss (got "
      .. tostring(rev and rev.margin) .. ")")
  local fwd = T.judge({ Expertise = 2 }, { Expertise = 1 }, l48Spec, eqWith)
  check(type(fwd) == "table" and near(fwd.margin, 0.011623098198, 1e-9),
    "B. +1% over a worn 1% prices the same gain (got " .. tostring(fwd and fwd.margin) .. ")")
  -- The totals.threat shape accepts an expertise baseline too.
  local tsTotals = { level = 48, threat = {
    spellPower = 159 * 48 / 47, holyPower = 0, spellDamage = 0, bonusHealing = 200 * 48 / 47,
    intellect = 130 * 48 / 47, strength = 170 * 48 / 47, agility = 75 * 48 / 47,
    crit = 5, hit = 0, attackPower = 2 * 170 * 48 / 47, blockChance = 5,
    weaponDps = 50 * 48 / 60, weaponSpeed = 2.0, expertise = 0 } }
  local tsv = T.judge({ Expertise = 1 }, {}, l48Spec, tsTotals)
  check(type(tsv) == "table" and near(tsv.margin, 0.011715350612, 1e-9),
    "B. totals.threat shape prices Expertise (+1.1715%)")
  -- A pair that also moves Stamina keeps the same threat margin (Stamina is
  -- declared zero on the threat axis; survival is the other axis).
  local sta = T.judge({ Expertise = 1 }, { Stamina = 15 }, l48Spec, l48Totals)
  check(type(sta) == "table" and near(sta.margin, 0.011759783314, 1e-9),
    "B. {Expertise=1} vs {Stamina=15} prices the Expertise delta on the threat axis")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- C. THE WIDE BAND
-- ═══════════════════════════════════════════════════════════════════════════
do
  local names = T.perturbationNames("45-49", "dungeon") or {}
  local want = {
    "target avoidance +25%", "target avoidance -25%", "expertise reduces dodge only",
    "melee-tagged rotation share +25%", "melee-tagged rotation share -25%",
    "target avoidance off (pre-t_0acffaae miss-only hit roll)",
  }
  for _, w in ipairs(want) do
    local found = false
    for _, n in ipairs(names) do if n == w then found = true end end
    check(found, "C. band sheet carries the leg '" .. w .. "'")
  end
  check(type(T.PERTURB.avoid) == "number" and near(T.PERTURB.avoid, 0.25, 1e-12),
    "C. T.PERTURB.avoid is the +-25% avoidance leg")
  local v = judge(1)
  if type(v) == "table" then
    check(near(v.band, v.margin, 1e-9),
      "C. a lone +1% Expertise line has band == margin (the low end is the pre-card miss-only sheet)")
    check(v.band > T.FLOOR and v.margin > T.FLOOR,
      "C. the band (not the 0.5% floor) is the gate: both margin and band are above 0.5%")
    check(v.state == "neu",
      "C. a lone +1% Expertise line does NOT clear the gain gate alone (state " .. tostring(v.state) .. ")")
    check(v.bandSource == "target avoidance off (pre-t_0acffaae miss-only hit roll)",
      "C. the widest leg is the pre-card miss-only sheet (got " .. tostring(v.bandSource) .. ")")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- D. CAPS — clamp at the target bases, halve past the 6.5 pp soft cap
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(T.EXPERTISE_SOFT_CAP == 6.5,
    "D. T.EXPERTISE_SOFT_CAP is 6.5 pp (dossier C-17; got " .. tostring(T.EXPERTISE_SOFT_CAP) .. ")")
  local function m(exp)
    local v = judge(exp)
    return type(v) == "table" and v.margin or nil
  end
  local m1, m45, m55, m6, m65, m7 = m(1), m(4.5), m(5.5), m(6), m(6.5), m(7)
  local m14, m20 = m(14), m(20)
  check(near(m1, 0.011759783314, 1e-9) and near(m45, 0.052919024912, 1e-9)
    and near(m55, 0.064678808226, 1e-9) and near(m6, 0.067618754055, 1e-9)
    and near(m65, 0.070558699883, 1e-9) and near(m7, 0.072028672797, 1e-9),
    "D. dungeon margins at 1 / 4.5 / 5.5 / 6 / 6.5 / 7 pp pinned")
  if m1 and m45 and m55 and m6 and m65 and m7 then
    -- Below the dodge base (5.5) each point takes 1 pp off dodge AND 1 pp off
    -- parry: one point is worth the full 2 pp of avoidance.
    check(near(m55 - m45, m1, 1e-9),
      string.format("D. below the dodge base one point is the same gain as +1%% (%.12f vs %.12f)",
        m55 - m45, m1))
    -- From 5.5 on, dodge is clamped at 0: only parry keeps falling, so the
    -- per-point gain halves (5.5 -> 6 == 6 -> 6.5, both one point of parry).
    check(near(m6 - m55, m65 - m6, 1e-9),
      "D. dodge clamps at the target base (5.5 dungeon): past it only parry falls")
    -- Past the 6.5 pp soft cap every point counts half.
    check(near(m7 - m65, 0.5 * (m65 - m6), 1e-9),
      string.format("D. soft cap halving at 6.5 pp: +0.5 pp past the cap buys half (%.12f vs %.12f)",
        m7 - m65, 0.5 * (m65 - m6)))
  end
  if m14 and m20 and m7 then
    check(near(m14, 0.092608293597, 1e-9) and near(m20, 0.097018212339, 1e-9),
      "D. 14 / 20 pp margins pinned (hard-cap region)")
    check(m20 > m14 and (m20 - m14) < (m14 - m7),
      "D. parry clamps at its target base: gains flatten out past the bases")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- E. ONE TARGET-AVOIDANCE DEFINITION (T.WARRIOR_CONTEXTS, shared with bear)
-- ═══════════════════════════════════════════════════════════════════════════
do
  for _, k in ipairs(T.CONTEXT_ORDER) do
    local pc = T.CONTEXTS[k]
    check(type(pc) == "table" and pc.dodge == nil and pc.parry == nil,
      "E. the paladin T.CONTEXTS." .. k .. " carries no second dodge/parry table")
    local wc, bc = T.WARRIOR_CONTEXTS[k], T.BEAR_CONTEXTS[k]
    check(type(wc) == "table" and type(bc) == "table"
      and wc.dodge == bc.dodge and wc.parry == bc.parry,
      "E. warrior and bear target avoidance agree (" .. k .. ")")
    check(pc.hitCaps.melee == wc.miss,
      "E. the paladin melee hit cap and the warrior miss row agree (" .. k .. ")")
  end
  check(T.WARRIOR_CONTEXTS.dungeon.dodge == 5.5 and T.WARRIOR_CONTEXTS.dungeon.parry == 11.0
    and T.WARRIOR_CONTEXTS.raid.dodge == 6.5 and T.WARRIOR_CONTEXTS.raid.parry == 14.0,
    "E. the shared table: raid 6.5/14 (verified), dungeon 5.5/11 (declared placeholder)")
  -- Mutating the SHARED table moves the paladin margin: the numbers come from
  -- one definition (WARRIOR_CONTEXTS), not a copy inside the paladin kit.
  local wc = T.WARRIOR_CONTEXTS.dungeon
  local savedDodge, savedParry = wc.dodge, wc.parry
  local base = judge(1)
  wc.dodge = 0
  local noDodge = judge(1)
  wc.dodge = savedDodge
  wc.parry = 0
  local noParry = judge(1)
  wc.dodge, wc.parry = savedDodge, savedParry
  local restored = judge(1)
  check(type(base) == "table" and type(noDodge) == "table" and type(noParry) == "table",
    "E. the mutation probe judges cleanly")
  if type(base) == "table" and type(noDodge) == "table" and type(noParry) == "table"
    and type(restored) == "table" then
    -- The absolute threat gain (cand - eq) is what the avoidance delta drives;
    -- the margin moves too because the base TPS changes with the table.
    local gainBase = base.threatCand - base.threatEq
    local gainNoDodge = noDodge.threatCand - noDodge.threatEq
    local gainNoParry = noParry.threatCand - noParry.threatEq
    check(near(gainNoDodge, gainBase * 0.5, 1e-9),
      "E. zeroing the shared dungeon dodge halves the Expertise gain (only parry left)")
    check(near(gainNoParry, gainBase * 0.5, 1e-9),
      "E. zeroing the shared dungeon parry halves the Expertise gain (only dodge left)")
    check(near(restored.margin, base.margin, 1e-12),
      "E. restoring the shared table restores the margin")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- F. THREAT AXIS ONLY — survival axis unchanged, no veto, tail auto-corrects
-- ═══════════════════════════════════════════════════════════════════════════
do
  local hasExp = false
  for _, w in ipairs(Tank.UNMEASURED_ORDER or {}) do if w == "Expertise" then hasExp = true end end
  check(hasExp, "F. Tank.UNMEASURED_ORDER still names Expertise (survival axis unchanged)")
  local mode = { am1 = true, unmeasured = true }
  check(Tank.wordClass("Expertise", l48Spec, 48, mode) == "unmeasured",
    "F. Tank.wordClass(Expertise) is still unmeasured on the survival axis (got "
      .. tostring(Tank.wordClass("Expertise", l48Spec, 48, mode)) .. ")")
  local tankTotals = {
    level = 48, pool = 0, crit = 5, bonusDamage = 162, bonusHealing = 204, haste = 0,
    stats = { Strength = 173.6, Agility = 76.6, Stamina = 194, Intellect = 132.8,
      Spirit = 97, Armor = 3166 },
    tank = { hpMax = 2910, armor = 3166, defense = 240, dodge = 8, parry = 8,
      blockChance = 10, blockValue = 100, hpPerStamina = 15, level = 48 },
  }
  local sv = Tank.judge({ Expertise = 1 }, {}, l48Spec, tankTotals, mode)
  check(type(sv) == "table" and sv.margin == 0,
    "F. Tank.judge gives Expertise a zero survival margin (the survival axis never sees it)")
  -- No veto possible: the posture gate's veto is on survival, so an Expertise
  -- gain cannot outvote a big survival loss.
  local tGain = { margin = 0.011759783314, band = 0.011759783314 }
  local sLoss = { margin = -0.052, band = 0.01 }
  local pv = T.postureVerdict("balanced", sLoss, tGain, "dungeon")
  check(type(pv) == "table" and pv.upgrade == false,
    "F. balanced: a survival loss is not promoted by an Expertise threat gain")
  check(type(pv.reason) == "string" and pv.reason:find("net loss", 1, true) ~= nil,
    "F. the clause is the survival net loss (got " .. tostring(pv and pv.reason) .. ")")
  local pvf = T.postureVerdict("threat-first", sLoss, tGain, "dungeon")
  check(type(pvf) == "table" and pvf.upgrade == false,
    "F. threat-first: a survival loss is still not promoted by the Expertise gain")
  -- Tail honesty: Threat.wordClass says priced, so TankAuthority.dropThreatPriced
  -- (which drops a word iff Threat.wordClass(word, level, spec) == "priced")
  -- removes Expertise from the ignored list. The end-to-end decide pin is in
  -- tests/touchstone_s5_unmeasured_spec.lua (H. Expertise L48).
  check(T.wordClass("Expertise", 48, l48Spec) == "priced",
    "F. dropThreatPriced drops Expertise because Threat.wordClass calls it priced")
  check(T.wordClass("ExpertiseRating", 48, l48Spec) == "refused",
    "F. ExpertiseRating still stays in the tail (refused on the threat axis)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- G. STATFOCUS — the PALADIN-only Expertise skip is gone
-- ═══════════════════════════════════════════════════════════════════════════
do
  local expProbe = nil
  for _, p in ipairs(SF.PROBES.tank) do if p.key == "Expertise" then expProbe = p end end
  check(expProbe ~= nil, "G. the tank probe list carries an Expertise row")
  if expProbe ~= nil then
    check(expProbe.amount == 1, "G. the Expertise probe is a +1 point slice")
    local skipped = false
    if type(expProbe.skip) == "function" then
      local ok, yes = pcall(expProbe.skip, { class = "PALADIN" })
      skipped = ok and yes == true
    end
    check(not skipped, "G. the PALADIN Expertise skip is gone (paladin keeps the probe)")
    if type(expProbe.skip) == "function" then
      check(expProbe.skip({ class = "WARRIOR" }) ~= true
        and expProbe.skip({ class = "DRUID", role = "melee" }) ~= true,
        "G. warrior and bear keep the Expertise probe too")
    end
  end
  local palProt = { class = "PALADIN", classDisplay = "Paladin", profileLabel = "Protection",
    name = "Protection", weightsKey = "prot", role = "TANK", context = "dungeon", level = 60 }
  local totals = {
    level = 60, pool = 0, regenCasting = 0, crit = 5, bonusHealing = 0,
    bonusDamage = 300, haste = 0,
    stats = { Strength = 200, Agility = 100, Stamina = 700, Intellect = 40,
      Spirit = 60, Armor = 9000 },
    tank = { hpMax = 9000, armor = 9000, defense = 400, dodge = 8, parry = 8,
      blockChance = 15, blockValue = 100, hpPerStamina = 10, level = 60 },
  }
  local res = SF.Evaluate(palProt, totals)
  check(type(res) == "table" and res.source == "live" and res.model == "tank",
    "G. the paladin tank reading is live and answered by the tank model")
  if type(res) == "table" then
    local found = nil
    for _, list in ipairs({ res.seek or {}, res.helpful or {}, res.capped or {} }) do
      for _, e in ipairs(list) do if e.key == "Expertise" then found = e end end
    end
    check(found ~= nil,
      "G. the live paladin StatFocus reading reports an Expertise row (it was skipped before)")
    if found then
      check(near(found.margin, 0.00539, 0.0005),
        string.format("G. the paladin Expertise probe margin is the posture-weighted ~0.54%% (got %.5f)",
          found.margin))
    end
  end
end

if failed == 0 then
  print(string.format("threat_paladin_expertise_spec: %d check(s), 0 failed", checks))
  print("threat_paladin_expertise_spec: ok")
else
  print(string.format("threat_paladin_expertise_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
