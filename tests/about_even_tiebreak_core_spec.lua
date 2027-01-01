-- about_even_tiebreak_core_spec.lua — Task 1 specs for MightiePack/Modules/Models/TieBreak.lua.
--
-- Run from the repo root:
--   C:\Users\Player\tools\lua51\lua5.1.exe tests\about_even_tiebreak_core_spec.lua

local here = (arg and arg[0] or "tests/about_even_tiebreak_core_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed, checks = 0, 0
local function ok(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function eq(actual, expected, msg)
  checks = checks + 1
  if actual ~= expected then
    failed = failed + 1
    io.stderr:write(string.format("FAIL: %s (expected=%q actual=%q)\n",
      tostring(msg), tostring(expected), tostring(actual)))
  end
end

local EMDASH = "\226\128\148"
local MINUS = "\226\136\146"
local MIDDOT = "\194\183"
local PLUSMINUS = "\194\177"

local FORBIDDEN_S4 = {
  "trade%-off",
  "tradeoff",
  "sidegrade",
  "downgrade",
  "no change",
  "your call",
}

local function assertNoForbidden(s, label)
  if type(s) ~= "string" then return end
  local low = s:lower()
  for _, pat in ipairs(FORBIDDEN_S4) do
    ok(not low:find(pat), label .. " contains forbidden S4 phrase '" .. pat .. "': " .. s)
  end
end

local function assertPayloadClean(tb, label, TB)
  assertNoForbidden(TB.formatHeadline(tb), label .. " headline")
  assertNoForbidden(TB.formatHeadline(tb, { omitPrefix = true }), label .. " headline(omitPrefix)")
  assertNoForbidden(TB.formatHeadline(tb, { compact = true }), label .. " headline(compact)")
  assertNoForbidden(TB.formatDetailLine(tb), label .. " detail")
  assertNoForbidden(TB.formatCaveat(tb), label .. " caveat")
  assertNoForbidden(TB.formatCalibrationTail(tb), label .. " calTail")
  if type(tb.rungsEvaluated) == "table" then
    for i, r in ipairs(tb.rungsEvaluated) do
      assertNoForbidden(r.note, label .. " rung[" .. i .. "].note")
    end
  end
end

-- Load Touchstone Verdict stack (same pattern as other model specs)
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V

local pkg = { Models = {} }
local TB = assert(loadfile(root .. "/MightiePack/Modules/Models/TieBreak.lua"))("MightiePack", pkg)

-- ── 1. Exports & constants ────────────────────────────────────────────────
ok(type(TB) == "table", "TieBreak returns a table")
eq(pkg.Models.TieBreak, TB, "published on pkg.Models.TieBreak")
eq(V.tieBreak, TB, "published on Verdict.tieBreak")
eq(TB.FLOOR, 0.0025, "TB.FLOOR == 0.0025")
eq(TB.FLOOR_PCT, 0.25, "TB.FLOOR_PCT == 0.25")

local RESTO_SPEC = { class = "DRUID", weightsKey = "resto", role = "spell", context = "leveling", level = 26 }
local ARMS_SPEC = { class = "WARRIOR", weightsKey = "arms", role = "melee", context = "raid", level = 60,
  playerHitPercent = 4, playerExpertisePercent = 2 }
local RET_SPEC = { class = "PALADIN", weightsKey = "ret", role = "melee", context = "raid", level = 60,
  playerHitPercent = 4, playerExpertisePercent = 2 }
local ENH_SPEC = { class = "SHAMAN", weightsKey = "enhancement", role = "melee", context = "raid", level = 60,
  playerHitPercent = 4, playerExpertisePercent = 2 }
local ROGUE_COMBAT_SPEC = { class = "ROGUE", weightsKey = "combat", role = "melee", context = "raid", level = 60,
  playerHitPercent = 4, playerExpertisePercent = 2 }
local MM_HUNTER_SPEC = { class = "HUNTER", weightsKey = "marksmanship", role = "melee", context = "raid", level = 60,
  playerHitPercent = 4 }
local SURV_HUNTER_SPEC = { class = "HUNTER", weightsKey = "survival", role = "melee", context = "raid", level = 60,
  playerHitPercent = 4 }
local MAGE_FROST_SPEC = { class = "MAGE", weightsKey = "frost", role = "spell", context = "raid", level = 60 }
local FERAL_CAT_SPEC = { class = "DRUID", weightsKey = "feral_cat", role = "melee", context = "raid", level = 60 }
local PROT_PAL_SPEC = { class = "PALADIN", weightsKey = "prot", role = "spell", clientRole = "TANK", context = "raid", level = 60,
  playerDefense = 410, playerHitPercent = 4, playerExpertisePercent = 2 }
local PROT_WAR_SPEC = { class = "WARRIOR", weightsKey = "prot", role = "melee", clientRole = "TANK", context = "raid", level = 60,
  playerDefense = 410, playerHitPercent = 4, playerExpertisePercent = 2 }

-- ── 2. Rung 1: modeled_lean (Arugal vs Owl acceptance example) ────────────
do
  local fwd = TB.resolveSingleTrack({
    candStats = { Intellect = 10, Agility = 5, Stamina = 3 },
    eqStats = { Intellect = 7, Spirit = 7 },
    candName = "Belt of Arugal",
    wornName = "Scaled Leather Belt of the Owl",
    spec = RESTO_SPEC,
    totals = {},
    margin = 0.009,
    band = 0.015,
    bandSource = "coefficient high",
    axisLabel = "healing",
  })
  eq(fwd.winner, "candidate", "modeled_lean fwd winner")
  eq(fwd.winnerItem, "Belt of Arugal", "modeled_lean fwd winnerItem")
  eq(fwd.loserItem, "Scaled Leather Belt of the Owl", "modeled_lean fwd loserItem")
  eq(fwd.rung, "modeled_lean", "modeled_lean fwd rung")
  eq(fwd.symmetric, true, "modeled_lean fwd symmetric")
  eq(fwd.basis.deltaPct, 0.9, "modeled_lean fwd deltaPct")
  eq(fwd.basis.bandPct, 1.5, "modeled_lean fwd bandPct")
  eq(fwd.basis.floorPct, 0.25, "modeled_lean fwd floorPct")
  eq(fwd.basis.axisLabel, "healing", "modeled_lean fwd axisLabel")
  eq(fwd.basis.measuredOnly, false, "modeled_lean fwd measuredOnly")
  eq(fwd.basis.postAblation, false, "modeled_lean fwd postAblation")
  eq(fwd.calibrationNudge, nil, "modeled_lean fwd no cal nudge")
  ok(type(fwd.rungsEvaluated) == "table" and #fwd.rungsEvaluated == 1, "modeled_lean has 1 rung")
  eq(fwd.rungsEvaluated[1].rung, "modeled_lean", "rungsEvaluated[1].rung")
  eq(fwd.rungsEvaluated[1].status, "decided", "rungsEvaluated[1].status")
  eq(fwd.rungsEvaluated[1].winner, "candidate", "rungsEvaluated[1].winner")

  eq(TB.formatHeadline(fwd),
    "About even " .. EMDASH .. " lean: Belt of Arugal (healing +0.9% " .. MIDDOT .. " band " .. PLUSMINUS .. "1.5%)",
    "fwd exact acceptance headline")
  eq(TB.formatHeadline(fwd, { omitPrefix = true }),
    "lean: Belt of Arugal (healing +0.9% " .. MIDDOT .. " band " .. PLUSMINUS .. "1.5%)",
    "fwd omitPrefix headline")
  eq(TB.formatHeadline(fwd, { compact = true }),
    "About even " .. EMDASH .. " lean: Belt of Arugal",
    "fwd compact headline")
  eq(TB.formatDetailLine(fwd), nil, "modeled_lean formatDetailLine == nil")
  eq(TB.formatCaveat(fwd), nil, "modeled_lean formatCaveat == nil")
  eq(TB.formatCalibrationTail(fwd), "", "modeled_lean calTail == empty")
  assertPayloadClean(fwd, "modeled_lean fwd", TB)

  local rev = TB.resolveSingleTrack({
    candStats = { Intellect = 7, Spirit = 7 },
    eqStats = { Intellect = 10, Agility = 5, Stamina = 3 },
    candName = "Scaled Leather Belt of the Owl",
    wornName = "Belt of Arugal",
    spec = RESTO_SPEC,
    totals = {},
    margin = -0.009,
    band = 0.015,
    bandSource = "coefficient high",
    axisLabel = "healing",
  })
  eq(rev.winner, "worn", "modeled_lean rev winner")
  eq(rev.winnerItem, "Belt of Arugal", "modeled_lean rev winnerItem")
  eq(rev.loserItem, "Scaled Leather Belt of the Owl", "modeled_lean rev loserItem")
  eq(rev.rung, "modeled_lean", "modeled_lean rev rung")
  eq(rev.symmetric, true, "modeled_lean rev symmetric")
  eq(rev.basis.deltaPct, -0.9, "modeled_lean rev deltaPct")
  eq(TB.formatHeadline(rev),
    "About even " .. EMDASH .. " keep Belt of Arugal (healing " .. MINUS .. "0.9% " .. MIDDOT .. " band " .. PLUSMINUS .. "1.5%)",
    "rev exact acceptance headline")
  eq(TB.formatHeadline(rev, { omitPrefix = true }),
    "keep Belt of Arugal (healing " .. MINUS .. "0.9% " .. MIDDOT .. " band " .. PLUSMINUS .. "1.5%)",
    "rev omitPrefix headline")
  eq(TB.formatHeadline(rev, { compact = true }),
    "About even " .. EMDASH .. " keep Belt of Arugal",
    "rev compact headline")
  eq(TB.formatDetailLine(rev), nil, "modeled_lean rev formatDetailLine == nil")
  assertPayloadClean(rev, "modeled_lean rev", TB)
end

-- ── 3. Dead-heat priority_stat + capped stat skip ─────────────────────────
do
  local tb = TB.resolveSingleTrack({
    candStats = { Healing = 18, Intellect = 4 },
    eqStats = { Healing = 12, Intellect = 10 },
    candName = "Belt of Arugal",
    wornName = "Scaled Leather Belt of the Owl",
    spec = RESTO_SPEC,
    totals = {},
    margin = 0.001,
    band = 0.015,
    axisLabel = "healing",
  })
  eq(tb.rung, "priority_stat", "dead-heat picks priority_stat")
  eq(tb.winner, "candidate", "higher Healing wins")
  eq(tb.symmetric, true, "priority_stat is symmetric")
  eq(tb.basis.statWord, "Healing", "statWord == Healing")
  eq(tb.basis.statLabel, "Healing Power", "statLabel == Healing Power")
  eq(tb.basis.priorityRank, 1, "priorityRank == 1")
  eq(TB.formatDetailLine(tb),
    "tie-break: Belt of Arugal (wins on Healing Power, priority #1)",
    "priority_stat detail line")
  assertPayloadClean(tb, "priority_stat healing", TB)

  -- Capped Hit (8% raid cap) and Expertise (6.5% cap) skipped symmetrically
  local cappedFwd = TB.resolveSingleTrack({
    candStats = { Hit = 20, Expertise = 2, Strength = 12, Crit = 10 },
    eqStats = { Hit = 10, Expertise = 1, Strength = 12, Crit = 16 },
    candName = "Alpha Greaves",
    wornName = "Beta Greaves",
    spec = { class = "WARRIOR", weightsKey = "arms", role = "melee", context = "raid", level = 60,
      playerHitPercent = 12, playerExpertisePercent = 9 },
    totals = {},
    margin = 0.0,
    band = 0.015,
    axisLabel = "physical DPS",
  })
  local cappedRev = TB.resolveSingleTrack({
    candStats = { Hit = 10, Expertise = 1, Strength = 12, Crit = 16 },
    eqStats = { Hit = 20, Expertise = 2, Strength = 12, Crit = 10 },
    candName = "Beta Greaves",
    wornName = "Alpha Greaves",
    spec = { class = "WARRIOR", weightsKey = "arms", role = "melee", context = "raid", level = 60,
      playerHitPercent = 11, playerExpertisePercent = 8 },
    totals = {},
    margin = 0.0,
    band = 0.015,
    axisLabel = "physical DPS",
  })
  eq(cappedFwd.rung, "priority_stat", "capped skip still reaches priority_stat")
  ok(cappedFwd.basis.statWord ~= "Hit" and cappedFwd.basis.statWord ~= "Expertise",
    "capped Hit and Expertise were skipped, got " .. tostring(cappedFwd.basis.statWord))
  eq(cappedFwd.winnerItem, "Beta Greaves", "uncapped later stat picks Beta Greaves fwd")
  eq(cappedRev.winnerItem, "Beta Greaves", "uncapped later stat picks Beta Greaves rev")
  eq(cappedFwd.symmetric, true, "capped skip symmetric fwd")
  eq(cappedRev.symmetric, true, "capped skip symmetric rev")

  -- Same-spec over-cap flip (player well above cap regardless of swap)
  local sameSpecCappedFwd = TB.resolveSingleTrack({
    candStats = { Hit = 20, Crit = 5 },
    eqStats = { Hit = 10, Crit = 12 },
    candName = "Alpha",
    wornName = "Beta",
    spec = { class = "WARRIOR", weightsKey = "arms", role = "melee", context = "raid", level = 60,
      playerHitPercent = 12, playerExpertisePercent = 9 },
    margin = 0.0, band = 0.015, axisLabel = "physical DPS",
  })
  local sameSpecCappedRev = TB.resolveSingleTrack({
    candStats = { Hit = 10, Crit = 12 },
    eqStats = { Hit = 20, Crit = 5 },
    candName = "Beta",
    wornName = "Alpha",
    spec = { class = "WARRIOR", weightsKey = "arms", role = "melee", context = "raid", level = 60,
      playerHitPercent = 12, playerExpertisePercent = 9 },
    margin = 0.0, band = 0.015, axisLabel = "physical DPS",
  })
  eq(sameSpecCappedFwd.winnerItem, sameSpecCappedRev.winnerItem, "same-spec over-cap flip symmetric")
  ok(sameSpecCappedFwd.basis.statWord ~= "Hit", "same-spec over-cap skipped Hit")

  -- Realistic single-item Hit (+20/+10 rating = 2%/1%, raid cap 8%) with swapped-spec
  -- current (8.5% -> 9.5%) so Verdict.clampedWindowDelta clamps directly (neither item >= 8%)
  local hitClampedFwd = TB.resolveSingleTrack({
    candStats = { Hit = 20, Crit = 5 },
    eqStats = { Hit = 10, Crit = 12 },
    candName = "Alpha",
    wornName = "Beta",
    spec = { class = "WARRIOR", weightsKey = "arms", role = "melee", context = "raid", level = 60,
      playerHitPercent = 8.5, playerExpertisePercent = 7 },
    margin = 0.0, band = 0.015, axisLabel = "physical DPS",
  })
  local hitClampedRev = TB.resolveSingleTrack({
    candStats = { Hit = 10, Crit = 12 },
    eqStats = { Hit = 20, Crit = 5 },
    candName = "Beta",
    wornName = "Alpha",
    spec = { class = "WARRIOR", weightsKey = "arms", role = "melee", context = "raid", level = 60,
      playerHitPercent = 9.5, playerExpertisePercent = 7 },
    margin = 0.0, band = 0.015, axisLabel = "physical DPS",
  })
  eq(hitClampedFwd.winnerItem, "Beta", "clampedWindowDelta Hit (+20/+10) skips to Crit fwd")
  eq(hitClampedRev.winnerItem, "Beta", "clampedWindowDelta Hit (+20/+10) skips to Crit rev")
  ok(hitClampedFwd.basis.statWord ~= "Hit" and hitClampedRev.basis.statWord ~= "Hit",
    "clampedWindowDelta Hit skipped symmetrically")

  -- Same-spec capped items (both items individually >= cap 8%)
  local bothItemsAtCapFwd = TB.resolveSingleTrack({
    candStats = { Hit = 100, Crit = 5 },
    eqStats = { Hit = 85, Crit = 12 },
    candName = "Alpha",
    wornName = "Beta",
    spec = { class = "WARRIOR", weightsKey = "arms", role = "melee", context = "raid", level = 60,
      playerHitPercent = 8.5, playerExpertisePercent = 7 },
    margin = 0.0, band = 0.015, axisLabel = "physical DPS",
  })
  local bothItemsAtCapRev = TB.resolveSingleTrack({
    candStats = { Hit = 85, Crit = 12 },
    eqStats = { Hit = 100, Crit = 5 },
    candName = "Beta",
    wornName = "Alpha",
    spec = { class = "WARRIOR", weightsKey = "arms", role = "melee", context = "raid", level = 60,
      playerHitPercent = 8.5, playerExpertisePercent = 7 },
    margin = 0.0, band = 0.015, axisLabel = "physical DPS",
  })
  eq(bothItemsAtCapFwd.winnerItem, bothItemsAtCapRev.winnerItem, "both items >= cap symmetric")
  ok(bothItemsAtCapFwd.basis.statWord ~= "Hit", "both items >= cap skipped Hit")

  -- Mixed Expertise (percent) vs ExpertiseRating (rating) skips cleanly and symmetrically
  local expMixFwd = TB.resolveSingleTrack({
    candStats = { Expertise = 2, Crit = 5 },
    eqStats = { ExpertiseRating = 20, Crit = 12 },
    candName = "MixA",
    wornName = "MixB",
    spec = { class = "WARRIOR", weightsKey = "arms", role = "melee", context = "raid", level = 60,
      playerHitPercent = 4, playerExpertisePercent = 2 },
    margin = 0.0, band = 0.015, axisLabel = "physical DPS",
  })
  local expMixRev = TB.resolveSingleTrack({
    candStats = { ExpertiseRating = 20, Crit = 12 },
    eqStats = { Expertise = 2, Crit = 5 },
    candName = "MixB",
    wornName = "MixA",
    spec = { class = "WARRIOR", weightsKey = "arms", role = "melee", context = "raid", level = 60,
      playerHitPercent = 4, playerExpertisePercent = 2 },
    margin = 0.0, band = 0.015, axisLabel = "physical DPS",
  })
  eq(expMixFwd.winnerItem, "MixB", "mixed Expertise units skip to Crit fwd")
  eq(expMixRev.winnerItem, "MixB", "mixed Expertise units skip to Crit rev")
  ok(expMixFwd.basis.statWord ~= "Expertise" and expMixFwd.basis.statWord ~= "ExpertiseRating",
    "mixed Expertise skipped symmetrically")

  -- Stamina skipped in priority_stat so rung is "stamina" on non-tank specs
  local staOnly = TB.resolveSingleTrack({
    candStats = { Intellect = 10, Stamina = 12 },
    eqStats = { Intellect = 10, Stamina = 6 },
    candName = "Hardy Cord",
    wornName = "Thin Cord",
    spec = RESTO_SPEC,
    margin = 0.0, band = 0.015, axisLabel = "healing",
  })
  eq(staOnly.rung, "stamina", "Stamina handled by rung stamina, not priority_stat")
  eq(staOnly.winner, "candidate", "higher Stamina wins")
  eq(staOnly.symmetric, true, "stamina is symmetric")
  eq(TB.formatDetailLine(staOnly), "tie-break: Hardy Cord (wins on Stamina)", "stamina detail line")
  assertPayloadClean(staOnly, "stamina", TB)

  -- Realistic single-item Defense (+15/+5, dungeon cap 435) with swapped-spec
  -- current (440 -> 450) so Verdict.clampedWindowDelta clamps directly
  local defCapFwd = TB.resolveSingleTrack({
    candStats = { Defense = 15, Stamina = 10, Armor = 100, Agility = 4 },
    eqStats = { Defense = 5, Stamina = 10, Armor = 100, Agility = 12 },
    candName = "DefA",
    wornName = "DefB",
    spec = { class = "PALADIN", weightsKey = "prot", role = "spell", clientRole = "TANK", context = "dungeon", level = 60,
      playerDefense = 440, playerHitPercent = 8, playerExpertisePercent = 8 },
    margin = 0.0, band = 0.015, axisLabel = "survival",
  })
  local defCapRev = TB.resolveSingleTrack({
    candStats = { Defense = 5, Stamina = 10, Armor = 100, Agility = 12 },
    eqStats = { Defense = 15, Stamina = 10, Armor = 100, Agility = 4 },
    candName = "DefB",
    wornName = "DefA",
    spec = { class = "PALADIN", weightsKey = "prot", role = "spell", clientRole = "TANK", context = "dungeon", level = 60,
      playerDefense = 450, playerHitPercent = 8, playerExpertisePercent = 8 },
    margin = 0.0, band = 0.015, axisLabel = "survival",
  })
  eq(defCapFwd.winnerItem, "DefB", "clampedWindowDelta Defense (+15/+5) skips to Agility fwd")
  eq(defCapRev.winnerItem, "DefB", "clampedWindowDelta Defense (+15/+5) skips to Agility rev")
  ok(defCapFwd.basis.statWord ~= "Defense" and defCapRev.basis.statWord ~= "Defense",
    "defense at/above cap skipped symmetrically via clampedWindowDelta")
end

-- ── 4. Dead-heat weapon_metric ────────────────────────────────────────────
do
  -- Higher WeaponDps wins ahead of priority stat
  local dpsWin = TB.resolveSingleTrack({
    candStats = { WeaponDps = 52.0, Strength = 2 },
    eqStats = { WeaponDps = 50.0, Strength = 20 },
    candName = "Keen Blade",
    wornName = "Heavy Club",
    spec = ARMS_SPEC,
    isWeapon = true,
    slotWord = "two-hand",
    weaponNumbers = {
      cand = { minDamage = 100, maxDamage = 160, speed = 2.5, dps = 52.0 },
      worn = { minDamage = 120, maxDamage = 180, speed = 3.0, dps = 50.0 },
    },
    margin = 0.001, band = 0.015, axisLabel = "physical DPS",
  })
  eq(dpsWin.rung, "weapon_metric", "DPS beats priority stat on dead-heat weapon")
  eq(dpsWin.winner, "candidate", "higher WeaponDps wins")
  eq(dpsWin.basis.statWord, "WeaponDps", "statWord == WeaponDps")
  eq(dpsWin.symmetric, true, "weapon_metric DPS symmetric")
  eq(TB.formatDetailLine(dpsWin), "tie-break: Keen Blade (wins on Weapon DPS)", "weapon DPS detail line")
  assertPayloadClean(dpsWin, "weapon dps", TB)

  -- Slow-MH specs break DPS ties on higher maxDamage (top-end)
  local slowCases = {
    { spec = ARMS_SPEC, slot = "two-hand", label = "Arms" },
    { spec = RET_SPEC, slot = "two-hand", label = "Ret" },
    { spec = ROGUE_COMBAT_SPEC, slot = "main hand", label = "Combat Rogue MH" },
    { spec = ENH_SPEC, slot = "main hand", label = "Enhancement MH" },
    { spec = MM_HUNTER_SPEC, slot = "ranged", label = "MM Hunter ranged" },
    { spec = SURV_HUNTER_SPEC, slot = "bow", label = "Survival Hunter bow" },
  }
  for _, c in ipairs(slowCases) do
    local top = TB.resolveSingleTrack({
      candStats = { WeaponDps = 50.0, Strength = 5 },
      eqStats = { WeaponDps = 50.0, Strength = 12 },
      candName = "Slow Axe",
      wornName = "Fast Sword",
      spec = c.spec,
      isWeapon = true,
      slotWord = c.slot,
      weaponNumbers = {
        cand = { minDamage = 140, maxDamage = 210, speed = 3.5, dps = 50.0 },
        worn = { minDamage = 110, maxDamage = 150, speed = 2.6, dps = 50.0 },
      },
      margin = 0.0, band = 0.015, axisLabel = "physical DPS",
    })
    eq(top.rung, "weapon_metric", c.label .. " breaks DPS tie on top-end")
    eq(top.winner, "candidate", c.label .. " picks higher maxDamage")
    eq(top.basis.statWord, "TopEndDamage", c.label .. " statWord == TopEndDamage")
    eq(top.symmetric, true, c.label .. " top-end symmetric")
    eq(TB.formatDetailLine(top), "tie-break: Slow Axe (wins on top-end damage)", c.label .. " detail line")
  end

  -- Non-slow specs (Healer, Caster, Feral, Rogue OH) skip top-end
  local nonSlowCases = {
    { spec = RESTO_SPEC, slot = "main hand", label = "Healer" },
    { spec = MAGE_FROST_SPEC, slot = "two-hand", label = "Caster" },
    { spec = FERAL_CAT_SPEC, slot = "two-hand", label = "Feral" },
    { spec = ROGUE_COMBAT_SPEC, slot = "off hand weapon", label = "Rogue OH" },
  }
  for _, c in ipairs(nonSlowCases) do
    local skipped = TB.resolveSingleTrack({
      candStats = { WeaponDps = 50.0, Stamina = 4 },
      eqStats = { WeaponDps = 50.0, Stamina = 10 },
      candName = "Slow Stick",
      wornName = "Fast Stick",
      spec = c.spec,
      isWeapon = true,
      slotWord = c.slot,
      weaponNumbers = {
        cand = { minDamage = 140, maxDamage = 210, speed = 3.5, dps = 50.0 },
        worn = { minDamage = 110, maxDamage = 150, speed = 2.6, dps = 50.0 },
      },
      margin = 0.0, band = 0.015, axisLabel = "DPS",
    })
    ok(skipped.rung ~= "weapon_metric", c.label .. " skips top-end (got " .. tostring(skipped.rung) .. ")")
    eq(skipped.winner, "worn", c.label .. " falls through to Stamina winner")
  end

  -- 2H vs 1H+OH bundle diffs combined DPS only, skips top-end
  local bundle = TB.resolveSingleTrack({
    candStats = { WeaponDps = 50.0, Stamina = 4 },
    eqStats = { WeaponDps = 50.0, Stamina = 10 },
    candName = "Two-Hander",
    wornName = "Main Hand + Off Hand",
    spec = ARMS_SPEC,
    isWeapon = true,
    slotWord = "two-hand",
    weaponMeta = { isBundle = true },
    weaponNumbers = {
      cand = { minDamage = 160, maxDamage = 240, speed = 3.6, dps = 50.0 },
      worn = { minDamage = 90, maxDamage = 130, speed = 2.2, dps = 50.0 },
    },
    margin = 0.0, band = 0.015, axisLabel = "physical DPS",
  })
  ok(bundle.rung ~= "weapon_metric", "2H vs 1H+OH bundle skips top-end on DPS tie")
  eq(bundle.winner, "worn", "bundle falls through to Stamina")

  local bundleDps = TB.resolveSingleTrack({
    candStats = { WeaponDps = 54.0, Stamina = 4 },
    eqStats = { WeaponDps = 50.0, Stamina = 10 },
    candName = "Two-Hander",
    wornName = "Main Hand + Off Hand",
    spec = ARMS_SPEC,
    isWeapon = true,
    slotWord = "two-hand",
    weaponMeta = { crossConfig = true },
    weaponNumbers = {
      cand = { dps = 54.0 },
      worn = { dps = 50.0 },
    },
    margin = 0.0, band = 0.015, axisLabel = "physical DPS",
  })
  eq(bundleDps.rung, "weapon_metric", "bundle still breaks on combined DPS")
  eq(bundleDps.winner, "candidate", "higher combined bundle DPS wins")
end

-- ── 5. Dead-heat incumbent ────────────────────────────────────────────────
do
  local inc = TB.resolveSingleTrack({
    candStats = { Intellect = 10, Stamina = 5 },
    eqStats = { Intellect = 10, Stamina = 5 },
    candName = "Twin A",
    wornName = "Twin B",
    spec = RESTO_SPEC,
    margin = 0.0, band = 0.015, axisLabel = "healing",
  })
  eq(inc.rung, "incumbent", "exact tie falls to incumbent")
  eq(inc.winner, "worn", "incumbent keeps worn")
  eq(inc.winnerItem, "Twin B", "incumbent winnerItem is worn")
  eq(inc.symmetric, false, "incumbent symmetric == false")
  eq(TB.formatDetailLine(inc), "tie-break: Twin B (incumbent kept)", "incumbent detail line")
  assertPayloadClean(inc, "incumbent", TB)
end

-- ── 6. Tank dual-track ladder ─────────────────────────────────────────────
do
  -- Primary lean wins
  local t1 = TB.resolveTank({
    candStats = { Armor = 200, Stamina = 10 },
    eqStats = { Armor = 100, Stamina = 20 },
    candName = "Iron Shield",
    wornName = "Oak Shield",
    spec = PROT_PAL_SPEC,
    posture = "balanced",
    sMargin = 0.006, sBand = 0.015,
    tMargin = -0.008, tBand = 0.015,
  })
  eq(t1.rung, "modeled_lean", "tank primary lean")
  eq(t1.winner, "candidate", "tank primary lean positive wins")
  eq(t1.basis.axisLabel, "survival", "tank balanced primary axis is survival")
  eq(t1.basis.secondaryAxisLabel, "threat", "tank balanced secondary axis is threat")
  eq(t1.symmetric, true, "tank modeled_lean symmetric")
  assertPayloadClean(t1, "tank primary", TB)

  -- Secondary lean wins (primary dead-heat, threat lean >= 0.25%)
  local t2 = TB.resolveTank({
    candStats = { Armor = 100, Stamina = 10 },
    eqStats = { Armor = 200, Stamina = 20 },
    candName = "Spiked Shield",
    wornName = "Oak Shield",
    spec = PROT_PAL_SPEC,
    posture = "balanced",
    sMargin = 0.001, sBand = 0.015,
    tMargin = 0.007, tBand = 0.015,
  })
  eq(t2.rung, "off_track_lean", "tank secondary lean")
  eq(t2.winner, "candidate", "tank threat lean wins")
  eq(t2.symmetric, true, "tank off_track_lean symmetric")
  eq(TB.formatDetailLine(t2), "tie-break: Spiked Shield (wins on threat lean)", "tank off_track_lean detail line")
  assertPayloadClean(t2, "tank off_track", TB)

  -- Survival/Balanced posture dead-heat: uncapped Defense -> Armor (+BonusArmor) -> Stamina
  local tDef = TB.resolveTank({
    candStats = { Defense = 10, Armor = 100, Stamina = 5 },
    eqStats = { Defense = 4, Armor = 500, Stamina = 25 },
    candName = "DefPlate", wornName = "StaPlate",
    spec = { class = "PALADIN", weightsKey = "prot", role = "spell", clientRole = "TANK", context = "raid", level = 60,
      playerDefense = 415 },
    posture = "survival-first",
    sMargin = 0.0, sBand = 0.015,
    tMargin = 0.0, tBand = 0.015,
  })
  eq(tDef.rung, "priority_stat", "tank survival dead-heat uses priority_stat")
  eq(tDef.basis.statWord, "Defense", "uncapped Defense wins first")
  eq(tDef.winner, "candidate", "higher Defense wins")

  local tArm = TB.resolveTank({
    candStats = { Defense = 15, Armor = 200, BonusArmor = 150, Stamina = 5 },
    eqStats = { Defense = 10, Armor = 300, BonusArmor = 0, Stamina = 25 },
    candName = "BonusArm", wornName = "BaseArm",
    spec = { class = "PALADIN", weightsKey = "prot", role = "spell", clientRole = "TANK", context = "raid", level = 60,
      playerDefense = 450 },
    posture = "balanced",
    sMargin = 0.0, sBand = 0.015,
    tMargin = 0.0, tBand = 0.015,
  })
  eq(tArm.rung, "priority_stat", "tank survival capped Defense falls to Armor")
  eq(tArm.basis.statWord, "Armor", "combined Armor + BonusArmor wins")
  eq(tArm.winner, "candidate", "350 combined armor beats 300")

  local tSta = TB.resolveTank({
    candStats = { Armor = 200, Stamina = 18 },
    eqStats = { Armor = 200, Stamina = 12 },
    candName = "StaShield", wornName = "LowShield",
    spec = PROT_PAL_SPEC,
    posture = "survival",
    sMargin = 0.0, sBand = 0.015,
    tMargin = 0.0, tBand = 0.015,
  })
  eq(tSta.basis.statWord, "Stamina", "survival falls to Stamina")
  eq(tSta.winner, "candidate", "higher Stamina wins")
  eq(TB.formatDetailLine(tSta), "tie-break: StaShield (wins on Stamina)", "tank Stamina detail line")

  -- Threat-first posture: primary = threat, secondary = survival, then Hit -> Expertise -> threat stat
  local tThrPal = TB.resolveTank({
    candStats = { Hit = 20, Expertise = 4, SpellPower = 18, Stamina = 2 },
    eqStats = { Hit = 10, Expertise = 2, SpellPower = 10, Stamina = 30 },
    candName = "SpShield", wornName = "StaShield",
    spec = { class = "PALADIN", weightsKey = "prot", role = "spell", clientRole = "TANK", context = "raid", level = 60,
      playerHitPercent = 12, playerExpertisePercent = 9 },
    posture = "threat-first",
    sMargin = 0.0, sBand = 0.015,
    tMargin = 0.0, tBand = 0.015,
  })
  eq(tThrPal.basis.axisLabel, "threat", "threat-first primary axis is threat")
  eq(tThrPal.basis.statWord, "SpellPower", "Prot Paladin threat stat is SpellPower after capped Hit/Exp")
  eq(tThrPal.winner, "candidate", "higher SpellPower wins for Prot Paladin")

  -- Prot Paladin threat-first sums SP_eff = SpellPower + SpellDamage + HolyPower
  local palCapSpec = {
    class = "PALADIN", weightsKey = "prot", role = "spell", clientRole = "TANK", context = "raid", level = 60,
    playerHitPercent = 12, playerExpertisePercent = 9,
  }
  local tPalSpEff1 = TB.resolveTank({
    candStats = { SpellPower = 5, Stamina = 10 },
    eqStats = { SpellDamage = 12, Stamina = 10 },
    candName = "SP5 Item", wornName = "SD12 Item",
    spec = palCapSpec,
    posture = "threat-first",
    sMargin = 0.0, sBand = 0.015,
    tMargin = 0.0, tBand = 0.015,
  })
  eq(tPalSpEff1.rung, "priority_stat", "Prot Paladin SP_eff uses priority_stat")
  eq(tPalSpEff1.basis.statWord, "SpellPower", "Prot Paladin SP_eff statWord == SpellPower")
  eq(tPalSpEff1.basis.statLabel, "Spell Power", "Prot Paladin SP_eff statLabel == Spell Power")
  eq(tPalSpEff1.winner, "worn", "Prot Paladin 12 SpellDamage beats 5 SpellPower")
  eq(tPalSpEff1.winnerItem, "SD12 Item", "Prot Paladin 12 SpellDamage winnerItem")
  eq(tPalSpEff1.basis.deltaStat, -7, "Prot Paladin 5 SP - 12 SD == -7")

  local tPalSpEffRev = TB.resolveTank({
    candStats = { SpellDamage = 12, Stamina = 10 },
    eqStats = { SpellPower = 5, Stamina = 10 },
    candName = "SD12 Item", wornName = "SP5 Item",
    spec = palCapSpec,
    posture = "threat-first",
    sMargin = 0.0, sBand = 0.015,
    tMargin = 0.0, tBand = 0.015,
  })
  eq(tPalSpEffRev.winner, "candidate", "Prot Paladin SP_eff flip symmetry: 12 SpellDamage wins as candidate")
  eq(tPalSpEffRev.winnerItem, "SD12 Item", "Prot Paladin SP_eff flip symmetry winnerItem")
  eq(tPalSpEffRev.basis.deltaStat, 7, "Prot Paladin 12 SD - 5 SP == +7")

  local tPalSpEffSum = TB.resolveTank({
    candStats = { SpellPower = 5, HolyPower = 8, Stamina = 10 },
    eqStats = { SpellDamage = 12, Stamina = 10 },
    candName = "SP5+Holy8", wornName = "SD12",
    spec = palCapSpec,
    posture = "threat-first",
    sMargin = 0.0, sBand = 0.015,
    tMargin = 0.0, tBand = 0.015,
  })
  eq(tPalSpEffSum.winner, "candidate", "Prot Paladin 5 SpellPower + 8 HolyPower (13) beats 12 SpellDamage")
  eq(tPalSpEffSum.basis.deltaStat, 1, "Prot Paladin 13 SP_eff - 12 SP_eff == +1")

  local tThrWar = TB.resolveTank({
    candStats = { Hit = 20, Strength = 18, Stamina = 2 },
    eqStats = { Hit = 10, Strength = 10, Stamina = 30 },
    candName = "StrShield", wornName = "StaShield",
    spec = { class = "WARRIOR", weightsKey = "prot", role = "melee", clientRole = "TANK", context = "raid", level = 60,
      playerHitPercent = 12, playerExpertisePercent = 9 },
    posture = "threat-first",
    sMargin = 0.0, sBand = 0.015,
    tMargin = 0.0, tBand = 0.015,
  })
  eq(tThrWar.basis.statWord, "Strength", "Prot Warrior threat stat is Strength")
  eq(tThrWar.winner, "candidate", "higher Strength wins for Prot Warrior")

  local tInc = TB.resolveTank({
    candStats = { Armor = 100, Stamina = 10 },
    eqStats = { Armor = 100, Stamina = 10 },
    candName = "SameA", wornName = "SameB",
    spec = PROT_WAR_SPEC,
    posture = "balanced",
    sMargin = 0.0, sBand = 0.015,
    tMargin = 0.0, tBand = 0.015,
  })
  eq(tInc.rung, "incumbent", "tank dead tie goes to incumbent")
  eq(tInc.symmetric, false, "tank incumbent symmetric == false")

  -- Tank effect/proc set bonus skips priority_stat -> stamina -> incumbent
  local tFxSta = TB.resolveTank({
    candStats = { Defense = 20, Armor = 400, Stamina = 6 },
    eqStats = { Defense = 5, Armor = 100, Stamina = 18 },
    candName = "ProcTank", wornName = "StaTank",
    spec = PROT_PAL_SPEC,
    posture = "balanced",
    hasEffectSetBonus = true,
    sMargin = 0.0, sBand = 0.015,
    tMargin = 0.0, tBand = 0.015,
  })
  eq(tFxSta.rung, "stamina", "tank effect set bonus falls to stamina")
  eq(tFxSta.winner, "worn", "tank effect set bonus picks higher Stamina")
  local tFxSkipped = false
  for _, r in ipairs(tFxSta.rungsEvaluated) do
    if r.rung == "priority_stat" and r.status == "skipped" then tFxSkipped = true end
  end
  ok(tFxSkipped, "tank effect set bonus marks priority_stat skipped")

  -- All Threat.lua posture aliases match exactly
  local postureCases = {
    { posture = "threat_first", axis = "threat", sec = "survival" },
    { posture = "t-first", axis = "threat", sec = "survival" },
    { posture = "survival_first", axis = "survival", sec = "threat" },
    { posture = "s-first", axis = "survival", sec = "threat" },
  }
  for _, pc in ipairs(postureCases) do
    local tp = TB.resolveTank({
      candStats = {}, eqStats = {}, candName = "A", wornName = "B",
      spec = PROT_PAL_SPEC, posture = pc.posture,
      sMargin = 0.0, sBand = 0.015, tMargin = 0.0, tBand = 0.015,
    })
    eq(tp.basis.axisLabel, pc.axis, "posture alias " .. pc.posture .. " primary axis")
    eq(tp.basis.secondaryAxisLabel, pc.sec, "posture alias " .. pc.posture .. " secondary axis")
  end

  -- Tank dual-track formatHeadline includes secondaryDeltaPct
  local tHl = TB.formatHeadline(t2)
  eq(tHl,
    "About even " .. EMDASH .. " lean: Spiked Shield (survival +0.1% " .. MIDDOT .. " band " .. PLUSMINUS .. "1.5% " .. MIDDOT .. " threat +0.7%)",
    "tank dual-track headline includes secondaryDeltaPct")
  assertPayloadClean(tFxSta, "tank effect set", TB)
end

-- ── 7. Set-tier crossings ─────────────────────────────────────────────────
do
  local flatSet = TB.resolveSingleTrack({
    candStats = { Healing = 20, Stamina = 4 },
    eqStats = { Healing = 10, Stamina = 10 },
    candName = "Set Piece", wornName = "Off Piece",
    spec = RESTO_SPEC,
    setPlan = { crossingTiers = { { threshold = 2 } }, pricedTiers = { { line = "+10 Healing" } }, namedTiers = {} },
    margin = 0.001, band = 0.015, axisLabel = "healing",
  })
  eq(flatSet.basis.postAblation, true, "flat set crossing marks postAblation")
  eq(flatSet.rung, "priority_stat", "flat set bonus joins priority_stat")
  ok(flatSet.rungsEvaluated[1].note:find("post%-ablation"), "rungsEvaluated note mentions post-ablation")

  local fxSet = TB.resolveSingleTrack({
    candStats = { Healing = 30, Stamina = 4 },
    eqStats = { Healing = 10, Stamina = 12 },
    candName = "Proc Set", wornName = "Off Piece",
    spec = RESTO_SPEC,
    setPlan = { crossingTiers = { { threshold = 4 } }, pricedTiers = {}, namedTiers = { { line = "Chance on cast" } } },
    hasEffectSetBonus = true,
    margin = 0.001, band = 0.015, axisLabel = "healing",
  })
  eq(fxSet.basis.postAblation, true, "effect set crossing marks postAblation")
  local skippedPri = false
  for _, r in ipairs(fxSet.rungsEvaluated) do
    if r.rung == "priority_stat" and r.status == "skipped" then skippedPri = true end
  end
  ok(skippedPri, "effect set bonus skips priority_stat")
  eq(fxSet.rung, "stamina", "effect set bonus falls to stamina")
  eq(fxSet.winner, "worn", "higher Stamina wins after skipping priority_stat")
  assertPayloadClean(fxSet, "effect set", TB)
end

-- ── 8. Unmeasured leg on losing item ──────────────────────────────────────
do
  local unm = TB.resolveSingleTrack({
    candStats = { Healing = 20 },
    eqStats = { Healing = 10, Spirit = 8 },
    candName = "Belt of Arugal",
    wornName = "Owl Belt",
    spec = RESTO_SPEC,
    ignored = { "Spirit" },
    margin = 0.008, band = 0.015, bandSource = "coefficient high", axisLabel = "healing",
  })
  eq(unm.winner, "candidate", "winner still named with unmeasured leg on loser")
  eq(unm.basis.measuredOnly, true, "measuredOnly == true")
  eq(unm.basis.unmeasuredLegs[1], "Spirit", "unmeasuredLegs lists Spirit")
  eq(TB.formatCaveat(unm),
    "measured stats only " .. EMDASH .. " Owl Belt has unmeasured Spirit",
    "exact caveat string")
  assertPayloadClean(unm, "unmeasured loser", TB)

  -- Unmeasured leg higher only on WINNER -> measuredOnly false
  local unmWin = TB.resolveSingleTrack({
    candStats = { Healing = 20, Spirit = 8 },
    eqStats = { Healing = 10 },
    candName = "Belt of Arugal",
    wornName = "Owl Belt",
    spec = RESTO_SPEC,
    ignored = { "Spirit" },
    margin = 0.008, band = 0.015, bandSource = "coefficient high", axisLabel = "healing",
  })
  eq(unmWin.basis.measuredOnly, false, "unmeasured only on winner is not measuredOnly")
  eq(TB.formatCaveat(unmWin), nil, "no caveat when loser has no unmeasured advantage")

  -- Proc on losing item
  local procLoss = TB.resolveSingleTrack({
    candStats = { Healing = 20 },
    eqStats = { Healing = 10 },
    candName = "Plain Belt",
    wornName = "Proc Belt",
    spec = RESTO_SPEC,
    eqProc = true,
    margin = 0.008, band = 0.015, axisLabel = "healing",
  })
  eq(procLoss.basis.measuredOnly, true, "losing proc sets measuredOnly")
  eq(TB.formatCaveat(procLoss),
    "measured stats only " .. EMDASH .. " Proc Belt has unmeasured proc effect",
    "proc caveat string")
end

-- ── 9. Calibration nudge ──────────────────────────────────────────────────
do
  local legs = {
    { bandSource = "Int->Crit level extrapolation +30%", leg = "Int->Crit", id = "intCritSlope", stat = "Intellect" },
    { bandSource = "Spirit regen slope high", leg = "Spirit", id = "spiritSlope", stat = "Spirit" },
    { bandSource = "Agi->Crit level extrapolation +30%", leg = "Agi->Crit", id = "agiCritSlope", stat = "Agility" },
    { bandSource = "Agi->Dodge level extrapolation +30%", leg = "Agi->Dodge", id = "agiDodgeSlope", stat = "Agility" },
    { bandSource = "Champion of the Light 5/5 -> 0/5", leg = "Int->SP", id = "spPerInt", stat = "Intellect" },
    { bandSource = "Int->AP level extrapolation +30%", leg = "Int->AP", id = "apPerInt", stat = "Intellect" },
  }
  for _, c in ipairs(legs) do
    local cs, es = {}, {}
    cs[c.stat] = 4
    es[c.stat] = 12
    local tb = TB.resolveSingleTrack({
      candStats = cs, eqStats = es,
      candName = "Cand", wornName = "Worn",
      spec = RESTO_SPEC, totals = {},
      margin = 0.009, band = 0.015, bandSource = c.bandSource, axisLabel = "healing",
    })
    ok(type(tb.calibrationNudge) == "table", c.leg .. " triggers calibrationNudge")
    eq(tb.calibrationNudge.primaryLeg, c.leg, c.leg .. " primaryLeg")
    eq(tb.calibrationNudge.legs[1], c.leg, c.leg .. " legs[1]")
    eq(tb.calibrationNudge.metricIds[1], c.id, c.leg .. " metricIds[1]")
    eq(tb.calibrationNudge.favorsLoser, true, c.leg .. " favorsLoser when loser has more " .. c.stat)
    eq(tb.winner, "candidate", c.leg .. " never withholds winner")
    eq(TB.formatCalibrationTail(tb), " " .. MIDDOT .. " Calibrate " .. c.leg .. " to confirm",
      c.leg .. " calibration tail")
    ok(TB.formatHeadline(tb):find(" " .. MIDDOT .. " Calibrate " .. c.leg .. " to confirm", 1, true) ~= nil,
      c.leg .. " headline appends calibration tail")
    assertPayloadClean(tb, "cal " .. c.leg, TB)
  end

  -- Already-calibrated measured residual does NOT fire
  local cal = TB.resolveSingleTrack({
    candStats = { Intellect = 4 }, eqStats = { Intellect = 12 },
    candName = "Cand", wornName = "Worn",
    spec = RESTO_SPEC, totals = {},
    margin = 0.009, band = 0.015, bandSource = "Int->Crit measured residual +2%", axisLabel = "healing",
  })
  eq(cal.calibrationNudge, nil, "measured residual suppresses calibrationNudge")

  -- totals.truth already calibrated does NOT fire
  local truthCal = TB.resolveSingleTrack({
    candStats = { Spirit = 4 }, eqStats = { Spirit = 12 },
    candName = "Cand", wornName = "Worn",
    spec = RESTO_SPEC, totals = { truth = { spiritSlope = 0.25 } },
    margin = 0.009, band = 0.015, bandSource = "Spirit regen slope high", axisLabel = "healing",
  })
  eq(truthCal.calibrationNudge, nil, "truth.spiritSlope suppresses calibrationNudge")

  -- Legacy top-level slopes suppress calibrationNudge (SpiritCal / Healer / Caster parity)
  local legacySpi = TB.resolveSingleTrack({
    candStats = { Spirit = 4 }, eqStats = { Spirit = 12 },
    candName = "Cand", wornName = "Worn",
    spec = RESTO_SPEC, totals = { spiritSlope = 0.25 },
    margin = 0.009, band = 0.015, bandSource = "Spirit regen slope high", axisLabel = "healing",
  })
  eq(legacySpi.calibrationNudge, nil, "totals.spiritSlope suppresses calibrationNudge")

  local legacySpiZero = TB.resolveSingleTrack({
    candStats = { Spirit = 4 }, eqStats = { Spirit = 12 },
    candName = "Cand", wornName = "Worn",
    spec = RESTO_SPEC, totals = { spiritSlope = 0 },
    margin = 0.009, band = 0.015, bandSource = "Spirit regen slope low", axisLabel = "healing",
  })
  eq(legacySpiZero.calibrationNudge, nil, "totals.spiritSlope == 0 suppresses calibrationNudge")

  local legacySpiCast = TB.resolveSingleTrack({
    candStats = { Spirit = 4 }, eqStats = { Spirit = 12 },
    candName = "Cand", wornName = "Worn",
    spec = RESTO_SPEC, totals = { spiritSlopeCasting = 0.20 },
    margin = 0.009, band = 0.015, bandSource = "Spirit regen slope high", axisLabel = "healing",
  })
  eq(legacySpiCast.calibrationNudge, nil, "totals.spiritSlopeCasting suppresses calibrationNudge")

  local legacyIntCrit = TB.resolveSingleTrack({
    candStats = { Intellect = 4 }, eqStats = { Intellect = 12 },
    candName = "Cand", wornName = "Worn",
    spec = RESTO_SPEC, totals = { intCritSlope = 0.02 },
    margin = 0.009, band = 0.015, bandSource = "Int->Crit level extrapolation +30%", axisLabel = "healing",
  })
  eq(legacyIntCrit.calibrationNudge, nil, "totals.intCritSlope suppresses calibrationNudge")

  -- favorsLoser == false when winner has more of the moving stat
  local favorsWinner = TB.resolveSingleTrack({
    candStats = { Intellect = 12 }, eqStats = { Intellect = 4 },
    candName = "Cand", wornName = "Worn",
    spec = RESTO_SPEC, totals = {},
    margin = 0.009, band = 0.015, bandSource = "Int->Crit level extrapolation +30%", axisLabel = "healing",
  })
  ok(type(favorsWinner.calibrationNudge) == "table", "winner-favored uncalibrated leg still nudges")
  eq(favorsWinner.calibrationNudge.favorsLoser, false, "favorsLoser == false when winner has more Intellect")

  -- Narrow uncalibrated pair does NOT fire
  local narrow = TB.resolveSingleTrack({
    candStats = { Intellect = 4 }, eqStats = { Intellect = 12 },
    candName = "Cand", wornName = "Worn",
    spec = RESTO_SPEC, totals = {},
    margin = 0.001, band = 0.004, bandSource = "Int->Crit level extrapolation +30%", axisLabel = "healing",
  })
  eq(narrow.calibrationNudge, nil, "narrow uncalibrated band suppresses calibrationNudge")
end

-- ── 10. Order-path resolveOrderTie ────────────────────────────────────────
do
  local dec1, tb1 = TB.resolveOrderTie(
    { Strength = 1, Stamina = 10 },
    { Strength = 99, Stamina = 6 },
    "A", "B")
  eq(dec1, "tiebreak_stamina", "order tie picks Stamina ignoring priority stats")
  eq(tb1.rung, "stamina", "order tie rung stamina")
  eq(tb1.winner, "candidate", "order tie higher Stamina wins")
  eq(tb1.winnerItem, "A", "order tie winnerItem A")
  eq(tb1.symmetric, true, "order tie stamina symmetric")

  local dec2, tb2 = TB.resolveOrderTie(
    { Strength = 99, Stamina = 6 },
    { Strength = 1, Stamina = 6 },
    "A", "B")
  eq(dec2, "tiebreak_incumbent", "order tie Stamina equal -> incumbent")
  eq(tb2.rung, "incumbent", "order tie rung incumbent")
  eq(tb2.winner, "worn", "order tie incumbent keeps worn")
  eq(tb2.winnerItem, "B", "order tie winnerItem B")
  eq(tb2.symmetric, false, "order tie incumbent symmetric == false")
  eq(TB.formatHeadline(tb1), "About even " .. EMDASH .. " lean: A", "order tie headline has no empty parens")
  eq(TB.formatHeadline(tb2), "About even " .. EMDASH .. " keep B", "order tie incumbent headline has no empty parens")
  assertPayloadClean(tb1, "order tie stamina", TB)
  assertPayloadClean(tb2, "order tie incumbent", TB)
end

-- ── 11. Required Invariant 1: Flip Symmetry sweep ─────────────────────────
do
  -- Single-track modeled_lean
  for _, m in ipairs({ 0.0025, 0.005, 0.009, 0.0149 }) do
    local f = TB.resolveSingleTrack({
      candStats = { Healing = 1 }, eqStats = { Healing = 10 },
      candName = "ItemX", wornName = "ItemY", spec = RESTO_SPEC,
      margin = m, band = 0.015, axisLabel = "healing",
    })
    local r = TB.resolveSingleTrack({
      candStats = { Healing = 10 }, eqStats = { Healing = 1 },
      candName = "ItemY", wornName = "ItemX", spec = RESTO_SPEC,
      margin = -m, band = 0.015, axisLabel = "healing",
    })
    eq(f.winnerItem, r.winnerItem, "flip symmetry modeled_lean m=" .. m)
    ok(f.symmetric == true and r.symmetric == true, "symmetric flags true modeled_lean m=" .. m)
  end

  -- Tank off_track_lean
  local tf = TB.resolveTank({
    candStats = {}, eqStats = {}, candName = "ShieldA", wornName = "ShieldB",
    spec = PROT_PAL_SPEC, posture = "balanced",
    sMargin = 0.001, sBand = 0.015, tMargin = 0.006, tBand = 0.015,
  })
  local tr = TB.resolveTank({
    candStats = {}, eqStats = {}, candName = "ShieldB", wornName = "ShieldA",
    spec = PROT_PAL_SPEC, posture = "balanced",
    sMargin = -0.001, sBand = 0.015, tMargin = -0.006, tBand = 0.015,
  })
  eq(tf.winnerItem, tr.winnerItem, "flip symmetry tank off_track_lean")
  ok(tf.symmetric == true and tr.symmetric == true, "symmetric flags true off_track_lean")

  -- weapon_metric DPS and slow-MH top-end
  local wf = TB.resolveSingleTrack({
    candStats = { WeaponDps = 55 }, eqStats = { WeaponDps = 52 },
    candName = "BladeA", wornName = "BladeB", spec = ARMS_SPEC,
    isWeapon = true, slotWord = "two-hand",
    weaponNumbers = { cand = { maxDamage = 150, dps = 55 }, worn = { maxDamage = 190, dps = 52 } },
    margin = 0.0005, band = 0.015, axisLabel = "physical DPS",
  })
  local wr = TB.resolveSingleTrack({
    candStats = { WeaponDps = 52 }, eqStats = { WeaponDps = 55 },
    candName = "BladeB", wornName = "BladeA", spec = ARMS_SPEC,
    isWeapon = true, slotWord = "two-hand",
    weaponNumbers = { cand = { maxDamage = 190, dps = 52 }, worn = { maxDamage = 150, dps = 55 } },
    margin = -0.0005, band = 0.015, axisLabel = "physical DPS",
  })
  eq(wf.winnerItem, wr.winnerItem, "flip symmetry weapon DPS")
  ok(wf.symmetric == true and wr.symmetric == true, "symmetric flags true weapon DPS")

  local wtf = TB.resolveSingleTrack({
    candStats = { WeaponDps = 50 }, eqStats = { WeaponDps = 50 },
    candName = "SlowA", wornName = "FastB", spec = ARMS_SPEC,
    isWeapon = true, slotWord = "two-hand",
    weaponNumbers = { cand = { maxDamage = 220, dps = 50 }, worn = { maxDamage = 160, dps = 50 } },
    margin = 0.0, band = 0.015, axisLabel = "physical DPS",
  })
  local wtr = TB.resolveSingleTrack({
    candStats = { WeaponDps = 50 }, eqStats = { WeaponDps = 50 },
    candName = "FastB", wornName = "SlowA", spec = ARMS_SPEC,
    isWeapon = true, slotWord = "two-hand",
    weaponNumbers = { cand = { maxDamage = 160, dps = 50 }, worn = { maxDamage = 220, dps = 50 } },
    margin = 0.0, band = 0.015, axisLabel = "physical DPS",
  })
  eq(wtf.winnerItem, wtr.winnerItem, "flip symmetry weapon top-end")
  ok(wtf.symmetric == true and wtr.symmetric == true, "symmetric flags true weapon top-end")

  -- priority_stat + stamina + order tiebreak_stamina
  local pf = TB.resolveSingleTrack({
    candStats = { Spirit = 9 }, eqStats = { Spirit = 4 },
    candName = "SpiA", wornName = "SpiB", spec = RESTO_SPEC,
    margin = 0.0004, band = 0.015, axisLabel = "healing",
  })
  local pr = TB.resolveSingleTrack({
    candStats = { Spirit = 4 }, eqStats = { Spirit = 9 },
    candName = "SpiB", wornName = "SpiA", spec = RESTO_SPEC,
    margin = -0.0004, band = 0.015, axisLabel = "healing",
  })
  eq(pf.winnerItem, pr.winnerItem, "flip symmetry priority_stat")
  ok(pf.symmetric == true and pr.symmetric == true, "symmetric flags true priority_stat")

  local sf = TB.resolveSingleTrack({
    candStats = { Stamina = 11 }, eqStats = { Stamina = 7 },
    candName = "StaA", wornName = "StaB", spec = RESTO_SPEC,
    margin = 0.0, band = 0.015, axisLabel = "healing",
  })
  local sr = TB.resolveSingleTrack({
    candStats = { Stamina = 7 }, eqStats = { Stamina = 11 },
    candName = "StaB", wornName = "StaA", spec = RESTO_SPEC,
    margin = 0.0, band = 0.015, axisLabel = "healing",
  })
  eq(sf.winnerItem, sr.winnerItem, "flip symmetry stamina")
  ok(sf.symmetric == true and sr.symmetric == true, "symmetric flags true stamina")

  local _, of = TB.resolveOrderTie({ Stamina = 11 }, { Stamina = 7 }, "OrdA", "OrdB")
  local _, or_ = TB.resolveOrderTie({ Stamina = 7 }, { Stamina = 11 }, "OrdB", "OrdA")
  eq(of.winnerItem, or_.winnerItem, "flip symmetry order tiebreak_stamina")
  ok(of.symmetric == true and or_.symmetric == true, "symmetric flags true order tiebreak_stamina")

  -- Tank priority_stat flip symmetry (Defense, Armor, SpellPower)
  local tankSymCases = {
    {
      label = "Defense",
      posture = "balanced",
      specFwd = { class = "PALADIN", weightsKey = "prot", role = "spell", clientRole = "TANK", context = "raid", level = 60, playerDefense = 415 },
      specRev = { class = "PALADIN", weightsKey = "prot", role = "spell", clientRole = "TANK", context = "raid", level = 60, playerDefense = 421 },
      a = { Defense = 12, Armor = 100 }, b = { Defense = 6, Armor = 100 },
    },
    {
      label = "Armor",
      posture = "survival_first",
      specFwd = { class = "PALADIN", weightsKey = "prot", role = "spell", clientRole = "TANK", context = "raid", level = 60, playerDefense = 450 },
      specRev = { class = "PALADIN", weightsKey = "prot", role = "spell", clientRole = "TANK", context = "raid", level = 60, playerDefense = 455 },
      a = { Defense = 15, Armor = 250, BonusArmor = 100 }, b = { Defense = 10, Armor = 300 },
    },
    {
      label = "SpellPower",
      posture = "threat_first",
      specFwd = { class = "PALADIN", weightsKey = "prot", role = "spell", clientRole = "TANK", context = "raid", level = 60, playerHitPercent = 10, playerExpertisePercent = 8 },
      specRev = { class = "PALADIN", weightsKey = "prot", role = "spell", clientRole = "TANK", context = "raid", level = 60, playerHitPercent = 11, playerExpertisePercent = 9 },
      a = { Hit = 20, Expertise = 2, SpellPower = 18 }, b = { Hit = 10, Expertise = 1, SpellPower = 10 },
    },
  }
  for _, tc in ipairs(tankSymCases) do
    local tF = TB.resolveTank({
      candStats = tc.a, eqStats = tc.b, candName = "TankA", wornName = "TankB",
      spec = tc.specFwd, posture = tc.posture,
      sMargin = 0.0, sBand = 0.015, tMargin = 0.0, tBand = 0.015,
    })
    local tR = TB.resolveTank({
      candStats = tc.b, eqStats = tc.a, candName = "TankB", wornName = "TankA",
      spec = tc.specRev, posture = tc.posture,
      sMargin = 0.0, sBand = 0.015, tMargin = 0.0, tBand = 0.015,
    })
    eq(tF.winnerItem, tR.winnerItem, "flip symmetry tank priority_stat " .. tc.label)
    eq(tF.basis.statWord, tc.label, "tank priority_stat word " .. tc.label)
    ok(tF.symmetric == true and tR.symmetric == true, "symmetric flags true tank " .. tc.label)
  end
end

-- ── 12. Required Invariant 2: No Sign Inversion sweep ─────────────────────
do
  for _, m in ipairs({ -0.014, -0.009, -0.004, -0.0025, 0.0025, 0.004, 0.009, 0.014 }) do
    -- Deliberately give the LOSING item higher priority stat AND higher Stamina
    local candBetterStats = (m < 0)
    local tb = TB.resolveSingleTrack({
      candStats = candBetterStats and { Healing = 50, Stamina = 50 } or { Healing = 1, Stamina = 1 },
      eqStats = candBetterStats and { Healing = 1, Stamina = 1 } or { Healing = 50, Stamina = 50 },
      candName = "C", wornName = "W",
      spec = RESTO_SPEC,
      margin = m, band = 0.015, axisLabel = "healing",
    })
    eq(tb.rung, "modeled_lean", "no sign inversion rung for m=" .. m)
    eq(tb.winner, (m > 0) and "candidate" or "worn", "no sign inversion winner for m=" .. m)
  end
end

-- ── 13. Negative-zero rounding safety ─────────────────────────────────────
do
  local nz = TB.resolveSingleTrack({
    candStats = { Healing = 10 }, eqStats = { Healing = 5 },
    candName = "A", wornName = "B",
    spec = RESTO_SPEC,
    margin = -0.0002, band = 0.015, axisLabel = "healing",
  })
  eq(nz.basis.deltaPct, 0, "negative-zero deltaPct rounds to 0")
  ok(tostring(nz.basis.deltaPct) ~= "-0" and tostring(nz.basis.deltaPct) ~= "-0.0",
    "deltaPct is not negative zero")
  local hl = TB.formatHeadline(nz)
  ok(hl:find("healing +0.0%", 1, true) ~= nil, "headline formats -0.0002 as +0.0%: " .. tostring(hl))
  ok(hl:find(MINUS .. "0.0%", 1, true) == nil and hl:find("-0.0%", 1, true) == nil,
    "headline never prints negative zero: " .. tostring(hl))
end

-- ── 14. Combat-safe cap checks (no live WoW globals called in combat) ─────
do
  local origCombat = _G.InCombatLockdown
  local origHit = _G.GetCombatRatingBonus
  local origPkgInCombat = pkg.InCombat
  local function runCombatCase(label, setupFn)
    local touched = false
    pkg.InCombat = nil
    _G.InCombatLockdown = nil
    _G.GetCombatRatingBonus = function() touched = true; return 0 end
    setupFn()
    local tb = TB.resolveSingleTrack({
      candStats = { Hit = 10, Crit = 5 },
      eqStats = { Hit = 20, Crit = 5 },
      candName = "A", wornName = "B",
      spec = { class = "WARRIOR", weightsKey = "arms", role = "melee", context = "raid", level = 60 },
      margin = 0.0, band = 0.015, axisLabel = "physical DPS",
    })
    eq(touched, false, label .. ": no live WoW API called")
    ok(tb.winner ~= nil, label .. ": still returns a winner")
  end

  runCombatCase("InCombatLockdown true", function()
    _G.InCombatLockdown = function() return true end
  end)
  runCombatCase("InCombatLockdown truthy (1)", function()
    _G.InCombatLockdown = function() return 1 end
  end)
  runCombatCase("InCombatLockdown throws (fail-closed)", function()
    _G.InCombatLockdown = function() error("secret lockdown") end
  end)
  runCombatCase("pkg.InCombat delegation", function()
    pkg.InCombat = function() return true end
    _G.InCombatLockdown = function() return false end
  end)

  pkg.InCombat = origPkgInCombat
  _G.InCombatLockdown = origCombat
  _G.GetCombatRatingBonus = origHit
end

-- ── 15. classRoleOrder fallback when profileFor returns nil ───────────────
do
  local origProfileFor = V.profileFor
  V.profileFor = function() return nil end
  local tb = TB.resolveSingleTrack({
    candStats = { Strength = 8 },
    eqStats = { Strength = 2 },
    candName = "StrBelt", wornName = "PlainBelt",
    spec = { class = "WARRIOR", role = "melee" },
    margin = 0.0, band = 0.015, axisLabel = "physical DPS",
  })
  V.profileFor = origProfileFor
  eq(tb.rung, "priority_stat", "classRoleOrder fallback decides priority_stat")
  eq(tb.winner, "candidate", "classRoleOrder fallback picks higher Strength")
  eq(tb.basis.statWord, "Strength", "classRoleOrder statWord")
  eq(tb.basis.priorityRank, 1, "classRoleOrder priorityRank")
end

-- ── 16. B4-05 one-sided weapon DPS + B4-09 ExpertiseRating at/above cap ───
do
  -- One-sided DPS must skip weapon_metric instead of falling into top-end.
  local oneSided = TB.resolveSingleTrack({
    candStats = { WeaponDps = 50.0, Stamina = 10 },
    eqStats = { Stamina = 4 },
    candName = "Known Axe", wornName = "Unknown Club",
    spec = ARMS_SPEC,
    isWeapon = true,
    slotWord = "two-hand",
    weaponNumbers = {
      cand = { minDamage = 140, maxDamage = 210, speed = 3.5, dps = 50.0 },
      worn = { minDamage = 110, maxDamage = 150 },
    },
    margin = 0.0, band = 0.015, axisLabel = "physical DPS",
  })
  ok(oneSided.rung ~= "weapon_metric", "B4-05: one-sided weapon DPS skips weapon_metric")
  eq(oneSided.winner, "candidate", "B4-05: falls through to Stamina priority")

  -- At/above Expertise cap (both 5.5 dodge and 11 parry cap tiers), unscaled
  -- ExpertiseRating must not break ties.
  local expCapped = TB.resolveSingleTrack({
    candStats = { ExpertiseRating = 25, Agility = 10 },
    eqStats = { ExpertiseRating = 5, Agility = 15 },
    candName = "ExpA", wornName = "ExpB",
    spec = { class = "WARRIOR", weightsKey = "prot", role = "melee", clientRole = "TANK",
      context = "dungeon", level = 60, playerExpertisePercent = 11.0 },
    margin = 0.0, band = 0.015, axisLabel = "survival",
  })
  ok(expCapped.basis.statWord ~= "Expertise" and expCapped.basis.statWord ~= "ExpertiseRating",
    "B4-09: ExpertiseRating at/above cap does not break ties")
  eq(expCapped.winner, "worn", "B4-09: falls through to Agility winner")
end

print(string.format("about_even_tiebreak_core_spec: %d/%d checks passed", checks - failed, checks))
if failed > 0 then os.exit(1) end
