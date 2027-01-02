-- living_spirit_wiring_spec.lua — Targeted tests for Living Spirit (1309631):
--   PlayerTraits: DRUID.livingSpiritRank (maxRank=3, spellID=1309631),
--     live rank 0/1/3, string rank tolerance, clamping, missing -> nil,
--     explicit numeric rank wins, caller spec unmutated.
--   Healer (DRUID.resto): spiritMult = 1.0 + 0.05 * rank applied exactly once
--     inside buildCandDelta on BOTH the measured spiritSlope path (B12-01) and
--     the Bloom-only unmeasured-slope path. Sheet totals untouched.
--   Isolation: no other healer profile's Spirit moves; Caster.lua does not
--     price Spirit for DRUID.balance.
--
-- Run from the repo root: lua tests/living_spirit_wiring_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."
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
_G.Arbitration = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()

local pkg = { Models = {} }
_G.MightiePack = pkg
local H = assert(loadfile(MODELS .. "Healer.lua"))("MightiePack", pkg)
local C = assert(loadfile(MODELS .. "Caster.lua"))("MightiePack", pkg)
local PT = assert(loadfile(MODELS .. "PlayerTraits.lua"))("MightiePack", pkg)

-- ── 1. PlayerTraits def & EnrichSpec ───────────────────────────────────────
do
  local def
  for _, d in ipairs(PT.TRAIT_DEFS.DRUID or {}) do
    if d.field == "livingSpiritRank" then def = d end
  end
  check(def ~= nil and def.maxRank == 3 and #def.spellIDs == 1 and def.spellIDs[1] == 1309631,
    "PT: DRUID.livingSpiritRank keyed spellID=1309631 maxRank=3")

  local savedCT, savedT = _G.C_ClassTalents, _G.C_Traits
  local function mockNode(ninfo)
    _G.C_ClassTalents = { GetActiveConfigID = function() return 501 end }
    _G.C_Traits = {
      GetConfigInfo = function() return { treeIDs = { 1 } } end,
      GetTreeNodes = function() return { 1 } end,
      GetNodeInfo = function() return ninfo end,
      GetEntryInfo = function() return { definitionID = 10 } end,
      GetDefinitionInfo = function() return { spellID = 1309631 } end,
    }
    PT.InvalidateCache()
  end

  local function entry(rankField)
    local info = { activeEntry = { entryID = 1 }, entryIDs = { 1 } }
    for k, v in pairs(rankField) do info[k] = v end
    return info
  end

  mockNode(entry({ ranksPurchased = 0 }))
  check(PT.EnrichSpec({ class = "DRUID", weightsKey = "resto" }).livingSpiritRank == 0,
    "PT: live rank 0 returned as 0")

  mockNode(entry({ ranksPurchased = 1 }))
  check(PT.EnrichSpec({ class = "DRUID", weightsKey = "resto" }).livingSpiritRank == 1,
    "PT: live rank 1 returned as 1")

  mockNode(entry({ ranksPurchased = 3 }))
  local caller = { class = "DRUID", weightsKey = "resto" }
  local enr3 = PT.EnrichSpec(caller)
  check(enr3.livingSpiritRank == 3 and caller.livingSpiritRank == nil,
    "PT: live rank 3 returned without mutating caller spec")

  local enrExp = PT.EnrichSpec({ class = "DRUID", weightsKey = "resto", livingSpiritRank = 1 })
  check(enrExp.livingSpiritRank == 1 and enrExp._traitMeta.explicit.livingSpiritRank == true,
    "PT: explicit numeric livingSpiritRank=1 wins over live rank 3")

  mockNode(entry({ ranksPurchased = "2" }))
  check(PT.EnrichSpec({ class = "DRUID", weightsKey = "resto" }).livingSpiritRank == 2,
    "PT: string rank '2' parsed to numeric 2")

  mockNode(entry({ currentRank = 5 }))
  check(PT.EnrichSpec({ class = "DRUID", weightsKey = "resto" }).livingSpiritRank == 3,
    "PT: out-of-range rank 5 clamped to maxRank 3")

  mockNode(entry({ activeRank = -1 }))
  check(PT.EnrichSpec({ class = "DRUID", weightsKey = "resto" }).livingSpiritRank == 0,
    "PT: negative rank -1 clamped to 0")

  mockNode(entry({}))
  local enrMiss = PT.EnrichSpec({ class = "DRUID", weightsKey = "resto" })
  check(enrMiss.livingSpiritRank == nil and enrMiss._traitMeta.unreadable.livingSpiritRank == true,
    "PT: missing rank fields return nil (never fabricated as 0)")

  _G.C_ClassTalents, _G.C_Traits = savedCT, savedT
  PT.InvalidateCache()
end

-- ── 2. Healer (DRUID.resto) Bloom-only (unmeasured slope) ──────────────────
do
  local function bloomTotals()
    return {
      level = 60,
      pool = 6200,
      bonusHealing = 450,
      crit = 14.0,
      haste = 0,
      regenCasting = 35,
      stats = { Intellect = 340, Spirit = 240, Stamina = 280, Armor = 1200 },
    }
  end
  local function dSpec(rank)
    return { class = "DRUID", weightsKey = "resto", context = "raid", level = 60, livingSpiritRank = rank }
  end

  local tot = bloomTotals()
  local jNil = H.judge({ Spirit = 100 }, {}, dSpec(nil), tot)
  local j0   = H.judge({ Spirit = 100 }, {}, dSpec(0), tot)
  local j1   = H.judge({ Spirit = 100 }, {}, dSpec(1), tot)
  local j3   = H.judge({ Spirit = 100 }, {}, dSpec(3), tot)
  local j0_105 = H.judge({ Spirit = 105 }, {}, dSpec(0), tot)
  local j0_115 = H.judge({ Spirit = 115 }, {}, dSpec(0), tot)
  local jStr3  = H.judge({ Spirit = 100 }, {}, dSpec("3"), tot)
  local jNeg   = H.judge({ Spirit = 100 }, {}, dSpec(-1), tot)
  local jHigh  = H.judge({ Spirit = 100 }, {}, dSpec(9), tot)

  check(near(jNil.margin, j0.margin, 1e-12), "Bloom: nil matches rank 0")
  check(near(j1.margin, j0_105.margin, 1e-9), "Bloom: rank 1 (+5%) +100 Spirit == rank 0 +105 Spirit")
  check(near(j3.margin, j0_115.margin, 1e-9), "Bloom: rank 3 (+15%) +100 Spirit == rank 0 +115 Spirit")
  check(j3.margin > j1.margin and j1.margin > j0.margin, "Bloom: rank 0 < rank 1 < rank 3")
  check(near(jStr3.margin, j3.margin, 1e-12), "Bloom: string rank '3' matches numeric 3")
  check(near(jNeg.margin, j0.margin, 1e-12), "Bloom: negative rank clamped to 0")
  check(near(jHigh.margin, j3.margin, 1e-12), "Bloom: rank 9 clamped to 3")

  local sc3 = H.prepareScorer(dSpec(3), tot)
  local sc0 = H.prepareScorer(dSpec(0), tot)
  check(near(sc3.scoreDelta({ Spirit = 100 }), sc0.scoreDelta({ Spirit = 115 }), 1e-9),
    "Bloom scorer: scoreDelta rank 3 +100 Spirit == rank 0 +115 Spirit")
  check(near(sc3.evaluateDelta({ Spirit = 100 }).margin, j3.margin, 1e-12),
    "Bloom scorer: evaluateDelta matches judge")
end

-- ── 3. B12-01 measured-path pin (mana-bound Resto Druid regen slope) ───────
do
  local function measuredTotals()
    return {
      level = 60,
      pool = 4000,
      bonusHealing = 450,
      crit = 14.0,
      haste = 0,
      regenCasting = 20,
      spiritSlope = 0.25,
      stats = { Intellect = 340, Spirit = 240, Stamina = 280, Armor = 1200 },
    }
  end
  local function dSpec(rank)
    return { class = "DRUID", weightsKey = "resto", context = "raid", level = 60, livingSpiritRank = rank }
  end

  local tot = measuredTotals()
  local sc0 = H.prepareScorer(dSpec(0), tot)
  local sc1 = H.prepareScorer(dSpec(1), tot)
  local sc3 = H.prepareScorer(dSpec(3), tot)
  local ev0 = sc0.evaluateDelta({ Spirit = 100 })
  local ev1 = sc1.evaluateDelta({ Spirit = 100 })
  local ev3 = sc3.evaluateDelta({ Spirit = 100 })
  local ev0_105 = sc0.evaluateDelta({ Spirit = 105 })
  local ev0_115 = sc0.evaluateDelta({ Spirit = 115 })

  check(ev0.cp.boundBy == "mana" and ev3.cp.boundBy == "mana",
    "B12-01 precondition: raid fixture is mana-bound (got " .. tostring(ev0.cp.boundBy) .. "/" .. tostring(ev3.cp.boundBy) .. ")")
  check(ev3.margin > ev1.margin and ev1.margin > ev0.margin,
    "B12-01 measured: margin strictly rises rank 0 < rank 1 < rank 3")
  check(near(ev1.margin, ev0_105.margin, 1e-9),
    "B12-01 measured scorer: rank 1 +100 Spirit == rank 0 +105 Spirit")
  check(near(ev3.margin, ev0_115.margin, 1e-9),
    "B12-01 measured scorer: rank 3 +100 Spirit == rank 0 +115 Spirit")
  check(near(sc3.scoreDelta({ Spirit = 100 }), sc0.scoreDelta({ Spirit = 115 }), 1e-9),
    "B12-01 measured scoreDelta: rank 3 +100 Spirit == rank 0 +115 Spirit")

  -- Isolate the regen leg via cMana gain (Bloom does not affect cMana).
  local dCMana0 = ev0.cp.cMana - ev0.ep.cMana
  local dCMana3 = ev3.cp.cMana - ev3.ep.cMana
  check(dCMana0 > 0 and near(dCMana3 / dCMana0, 1.15, 1e-9),
    "B12-01 measured regen leg: cMana gain scales by 1.15x at rank 3 (ratio="
      .. tostring(dCMana0 > 0 and (dCMana3 / dCMana0) or nil) .. ")")

  local j0 = H.judge({ Spirit = 100 }, {}, dSpec(0), tot)
  local j3 = H.judge({ Spirit = 100 }, {}, dSpec(3), tot)
  local j0_115 = H.judge({ Spirit = 115 }, {}, dSpec(0), tot)
  check(near(j3.margin, j0_115.margin, 1e-9) and near(j3.margin, ev3.margin, 1e-12),
    "B12-01 measured judge: rank 3 +100 Spirit == rank 0 +115 Spirit and matches scorer")
  check(j3.margin > j0.margin, "B12-01 measured judge: rank 3 exceeds rank 0")
  check(tot.stats.Spirit == 240 and tot.regenCasting == 20 and tot.spiritSlope == 0.25,
    "B12-01: totals/sheet untouched")
end

-- ── 4. Isolation: no other spec's Spirit moves ─────────────────────────────
do
  local tot = {
    level = 60,
    pool = 5000,
    bonusHealing = 450,
    crit = 14.0,
    haste = 0,
    regenCasting = 25,
    spiritSlope = 0.25,
    stats = { Intellect = 340, Spirit = 240, Stamina = 280, Armor = 1200 },
  }
  local others = {
    { "PRIEST", "holy" },
    { "PRIEST", "disc" },
    { "SHAMAN", "resto" },
    { "PALADIN", "holy" },
  }
  for _, pair in ipairs(others) do
    local sNil = { class = pair[1], weightsKey = pair[2], context = "raid", level = 60 }
    local sLS3 = { class = pair[1], weightsKey = pair[2], context = "raid", level = 60, livingSpiritRank = 3 }
    local jNil = H.judge({ Spirit = 100 }, {}, sNil, tot)
    local jLS3 = H.judge({ Spirit = 100 }, {}, sLS3, tot)
    check(type(jNil) == "table" and type(jLS3) == "table" and near(jNil.margin, jLS3.margin, 1e-12),
      "Isolation: " .. pair[1] .. "." .. pair[2] .. " Spirit margin unaffected by livingSpiritRank=3")
  end

  -- Caster DRUID.balance does not price Spirit (plain refuses, unmeasured names ignored).
  local cTot = { level = 60, caster = { spellPower = 400, crit = 15, hit = 0, haste = 0, level = 60 } }
  local balSpec = { class = "DRUID", weightsKey = "balance", context = "raid", level = 60, livingSpiritRank = 3 }
  local cPlain, _, cCause = C.judge({ Spirit = 40 }, {}, balSpec, cTot)
  check(cPlain == nil and cCause == "moves_unpriced",
    "Isolation: Caster DRUID.balance refuses Spirit (got " .. tostring(cCause) .. ")")
  local cUnm = C.judge({ Spirit = 40 }, {}, balSpec, cTot, { unmeasured = true })
  local ignoredSpirit = false
  if type(cUnm) == "table" and type(cUnm.ignored) == "table" then
    for _, w in ipairs(cUnm.ignored) do
      if w == "Spirit" then ignoredSpirit = true end
    end
  end
  check(type(cUnm) == "table" and near(cUnm.margin, 0, 1e-12) and ignoredSpirit,
    "Isolation: Caster DRUID.balance treats Spirit as unmeasured/ignored (0 margin)")
end

if failed == 0 then
  print(string.format("living_spirit_wiring_spec: %d check(s), 0 failed", checks))
  print("living_spirit_wiring_spec: ok")
else
  print(string.format("living_spirit_wiring_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
