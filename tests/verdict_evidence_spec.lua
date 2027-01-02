-- tests/verdict_evidence_spec.lua
--
-- Pins MightiePack/Modules/Models/VerdictEvidence.lua and Phase 0/1 seams:
--   1. All 34 Verdict.WEIGHTS profiles carry non-empty source + updated (+ leveling + dungeon).
--   2. Refusal bypass (Contract 1): UNKNOWN / BLOCKED never get a confidence tier.
--   3. Q2(A): declared-sheet live models reach High when calibrated & traits scanned;
--      A5 stamp stays honest.
--   4. PlayerTraits nil vs verified 0 (0 never downgrades; nil on consumed trait drops
--      to Medium; nil on the 8 unconsumed TRAIT_DEFS never downgrades).
--   5. Revision 2 tightened compound Low rules: ambient factors never combine into Low;
--      1 structural gap + ambient factors stays Medium; 2+ structural gaps -> Low;
--      Weights.lua transfer / arbitration_low / structural fallback -> Low.
--   6. Q5(A) & Revision 3 CompareAgainstGuide polarity check + scope guards
--      (skips multi-slot, shield-swap, trade-off resolutions).
--   7. Shared formatters: Q3(A) quiet default tooltip tag, Q4(A) Shift expanded lines,
--      Revision 4 1-line BestSet footer + hover lines.
--   8. Pure Lua: zero WoW API calls in VE.Evaluate.
--   9. Tank.STAMP + all 4 authority metadata fields (including explicit gearComplete=false).
--  10. Surface parity: ProofInspector MODEL/ORDER evidence & section order,
--      BestSet proposal evidence + confidenceText (skips CompareAgainstGuide).

local root = "."
local f = io.open("MightiePack/Models/VerdictEvidence.lua", "r")
if f then f:close() end
local srcDir = "MightiePack/Modules/Models"

local checks, failed = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    print("FAIL: " .. msg)
  end
end

local function eq(a, b, msg)
  check(a == b, string.format("%s (got %s, expected %s)", msg, tostring(a), tostring(b)))
end

-- Minimal non-WoW load of Verdict (for section 1 & CompareAgainstGuide)
dofile(root .. "/MightiePack/Modules/Touchstone/ChestAdvisor/Verdict.lua")
local pkg = { Models = {} }
local VE = assert(loadfile(root .. "/" .. srcDir .. "/VerdictEvidence.lua"))("MightiePack", pkg)
local Tank = assert(loadfile(root .. "/" .. srcDir .. "/Tank.lua"))("MightiePack", pkg)
local Threat = assert(loadfile(root .. "/" .. srcDir .. "/Threat.lua"))("MightiePack", pkg)
local Caster = assert(loadfile(root .. "/" .. srcDir .. "/Caster.lua"))("MightiePack", pkg)
local Healer = assert(loadfile(root .. "/" .. srcDir .. "/Healer.lua"))("MightiePack", pkg)
local Physical = assert(loadfile(root .. "/" .. srcDir .. "/Physical.lua"))("MightiePack", pkg)
local TA = assert(loadfile(root .. "/" .. srcDir .. "/TankAuthority.lua"))("MightiePack", pkg)
local CA = assert(loadfile(root .. "/" .. srcDir .. "/CasterAuthority.lua"))("MightiePack", pkg)
local HA = assert(loadfile(root .. "/" .. srcDir .. "/HealerAuthority.lua"))("MightiePack", pkg)
local PA = assert(loadfile(root .. "/" .. srcDir .. "/PhysicalAuthority.lua"))("MightiePack", pkg)
local BS = assert(loadfile(root .. "/" .. srcDir .. "/BestSet.lua"))("MightiePack", pkg)

local function nonEmpty(s)
  return type(s) == "string" and s:match("%S") ~= nil
end

-- 1. All 34 Verdict.WEIGHTS profiles carry non-empty source and updated (Revision 3)
do
  local count = 0
  for cls, byKey in pairs(Verdict.WEIGHTS) do
    for key, p in pairs(byKey) do
      count = count + 1
      local id = cls .. "." .. key
      check(nonEmpty(p.source), "1. " .. id .. " has non-empty source")
      check(nonEmpty(p.updated), "1. " .. id .. " has non-empty updated")
      check(type(p.leveling) == "table", "1. " .. id .. " has leveling table")
      if type(p.leveling) == "table" then
        check(nonEmpty(p.leveling.source), "1. " .. id .. ".leveling has non-empty source")
        check(nonEmpty(p.leveling.updated), "1. " .. id .. ".leveling has non-empty updated")
      end
      check(type(p.dungeon) == "table", "1. " .. id .. " has dungeon table")
      if type(p.dungeon) == "table" then
        check(nonEmpty(p.dungeon.source), "1. " .. id .. ".dungeon has non-empty source")
      end
    end
  end
  eq(count, 34, "1. Verdict.WEIGHTS has 34 profiles")
end

-- 2. Contract 1: Refusals NEVER receive a confidence tier
do
  for _, v in ipairs({ "UNKNOWN", "BLOCKED" }) do
    local ev = VE.Evaluate({
      verdict = v,
      reason = "unmodeled effect",
      spec = { class = "MAGE", weightsKey = "fire", level = 60, context = "raid" },
    })
    check(ev.isRefusal == true, "2. " .. v .. " marked isRefusal")
    eq(ev.tier, nil, "2. " .. v .. " tier is nil")
    eq(ev.tierLabel, nil, "2. " .. v .. " tierLabel is nil")
    eq(VE.FormatTooltipDefaultTag(ev), nil, "2. " .. v .. " default tag is nil")
    eq(#VE.FormatTooltipExpandedLines(ev), 0, "2. " .. v .. " expanded lines empty")
    eq(VE.FormatBestSetFooter(ev), nil, "2. " .. v .. " best-set footer nil")
  end
end

-- 3. Q2(A): Declared-sheet live model reaches High when clean; A5 stamp stays honest
do
  local spec = {
    class = "MAGE", weightsKey = "fire", level = 60, context = "raid",
    magePrecisionRank = 0, igniteRank = 0, -- verified rank 0!
    _traitMeta = { state = "ok", scanned = { magePrecisionRank = true, igniteRank = true }, explicit = {}, missing = {}, rankZero = { magePrecisionRank = true, igniteRank = true }, unreadable = {} },
  }
  local ev = VE.Evaluate({
    verdict = "UPGRADE",
    detail = {
      casterAuthority = {
        context = "raid",
        weightsKey = "fire",
        level = 60,
        bandSource = "intCritSlope (measured)",
        ignored = {},
        gearComplete = true,
        buffed = false,
        stamp = Caster.STAMP,
        traitMeta = spec._traitMeta,
      },
    },
    spec = spec,
    totals = { level = 60, gearComplete = true },
    checkGuide = false,
  })
  eq(ev.tier, "high", "3. clean L60 caster model with verified rank 0 reaches High (Q2:A)")
  eq(ev.tierLabel, "High", "3. tierLabel is High")
  eq(ev.stampNote, "formula-derived from a declared sheet", "3. A5 stamp note stays honest")
  eq(#ev.structuralGaps, 0, "3. zero structural gaps")
  eq(#ev.ambientFactors, 0, "3. zero ambient factors")
  eq(VE.FormatTooltipDefaultTag(ev), nil, "3. Q3(A) High tooltip default tag is nil")
  local exp = VE.FormatTooltipExpandedLines(ev)
  check(#exp >= 2 and #exp <= 3 and exp[1]:find("Confidence: High", 1, true) ~= nil, "3. Q4(A) High expanded lines concise")
  if #exp == 3 then
    check(exp[3]:find("Note:", 1, true) == 1, "3. Q4(A) line 3 is caveat note when profile has caveat")
  end
end

-- 4. PlayerTraits nil vs verified 0 + 8 unconsumed TRAIT_DEFS excluded
do
  -- Verified rank 0 -> High
  local spec0 = {
    class = "PRIEST", weightsKey = "shadow", level = 60, context = "raid",
    shadowformRank = 0,
    _traitMeta = { state = "ok", scanned = { shadowformRank = true }, explicit = {}, missing = {}, rankZero = { shadowformRank = true }, unreadable = {} },
  }
  local ev0 = VE.Evaluate({
    verdict = "UPGRADE",
    detail = { casterAuthority = { context = "raid", weightsKey = "shadow", level = 60, ignored = {}, gearComplete = true, stamp = Caster.STAMP, traitMeta = spec0._traitMeta } },
    spec = spec0, checkGuide = false,
  })
  eq(ev0.tier, "high", "4. verified shadowformRank=0 does NOT downgrade")

  -- Unscanned consumed trait (nil) -> Medium, naming Shadowform
  local specNil = {
    class = "PRIEST", weightsKey = "shadow", level = 60, context = "raid",
    _traitMeta = { state = "api_unavailable", scanned = {}, explicit = {}, missing = { shadowformRank = true }, rankZero = {}, unreadable = {} },
  }
  local evNil = VE.Evaluate({
    verdict = "UPGRADE",
    detail = { casterAuthority = { context = "raid", weightsKey = "shadow", level = 60, ignored = {}, gearComplete = true, stamp = Caster.STAMP, traitMeta = specNil._traitMeta } },
    spec = specNil, checkGuide = false,
  })
  eq(evNil.tier, "medium", "4. nil consumed trait drops High -> Medium")
  eq(evNil.structuralGaps[1].code, "unscanned_traits", "4. gap code is unscanned_traits")
  check(evNil.structuralGaps[1].text:find("Shadowform", 1, true) ~= nil, "4. gap names Shadowform")

  -- All 8 unconsumed TRAIT_DEFS missing MUST NOT downgrade!
  local unconsumedSpecs = {
    { class = "WARRIOR", weightsKey = "prot", missing = { bastionRank = true, defianceRank = true }, engineKey = "tankAuthority" },
    { class = "PALADIN", weightsKey = "holy", missing = { illuminationRank = true }, engineKey = "healerAuthority" },
    { class = "DRUID", weightsKey = "balance", missing = { moonkinFormRank = true }, engineKey = "casterAuthority" },
    { class = "WARLOCK", weightsKey = "affliction", missing = { suppressionRank = true, ruinRank = true, shadowMasteryRank = true, demonicKnowledgeRank = true }, engineKey = "casterAuthority" },
  }
  for _, case in ipairs(unconsumedSpecs) do
    local s = {
      class = case.class, weightsKey = case.weightsKey, level = 60, context = "raid",
      _traitMeta = { state = "api_unavailable", scanned = {}, explicit = {}, missing = case.missing, rankZero = {}, unreadable = {} },
    }
    local det = {}
    if case.engineKey == "tankAuthority" then
      det.tankAuthority = { context = "raid", weightsKey = case.weightsKey, level = 60, ignored = {}, gearComplete = true, traitMeta = s._traitMeta, survival = { stamp = Tank.STAMP }, threat = { stamp = Threat.WARRIOR_STAMP } }
    else
      det[case.engineKey] = { context = "raid", weightsKey = case.weightsKey, level = 60, ignored = {}, gearComplete = true, traitMeta = s._traitMeta }
    end
    local ev = VE.Evaluate({ verdict = "UPGRADE", detail = det, spec = s, checkGuide = false })
    eq(ev.tier, "high", "4. unconsumed missing traits on " .. case.class .. "." .. case.weightsKey .. " do NOT downgrade")
  end
end

-- 4b. Batch 5 traits (PR #528): every newly consumed field now downgrades
-- when missing/unreadable. Mapping derived from the model consumers:
-- Caster (elemental/frost/arcane/fire), Physical (enhancement, rogue_,
-- hunter), Threat bear snapshot (feral_bear only — Balance/Caster do not
-- consume Naturalist/Genesis).
do
  local cases = {
    { class = "SHAMAN", weightsKey = "elemental", field = "elementalFuryRank", label = "Elemental Fury", engineKey = "casterAuthority" },
    { class = "SHAMAN", weightsKey = "enhancement", field = "ancestralKnowledgeRank", label = "Ancestral Knowledge", engineKey = "physicalAuthority" },
    { class = "SHAMAN", weightsKey = "enhancement", field = "mentalDexterityRank", label = "Mental Dexterity", engineKey = "physicalAuthority" },
    { class = "SHAMAN", weightsKey = "enhancement", field = "mentalQuicknessRank", label = "Mental Quickness", engineKey = "physicalAuthority" },
    { class = "DRUID", weightsKey = "feral_bear", field = "naturalistRank", label = "Naturalist", engineKey = "tankAuthority" },
    { class = "DRUID", weightsKey = "feral_bear", field = "genesisRank", label = "Genesis", engineKey = "tankAuthority" },
    { class = "ROGUE", weightsKey = "assassination", field = "lethalityRank", label = "Lethality", engineKey = "physicalAuthority" },
    { class = "ROGUE", weightsKey = "assassination", field = "rogueDwSpecRank", label = "Rogue Dual Wield Spec", engineKey = "physicalAuthority" },
    { class = "MAGE", weightsKey = "frost", field = "iceShardsRank", label = "Ice Shards", engineKey = "casterAuthority" },
    { class = "MAGE", weightsKey = "arcane", field = "arcaneMindRank", label = "Arcane Mind", engineKey = "casterAuthority" },
    { class = "MAGE", weightsKey = "fire", field = "igniteRank", label = "Ignite", engineKey = "casterAuthority" },
    { class = "HUNTER", weightsKey = "beast_mastery", field = "lightningReflexesRank", label = "Lightning Reflexes", engineKey = "physicalAuthority" },
  }
  for _, case in ipairs(cases) do
    -- Mark every sibling consumed trait as scanned so only the target
    -- field is missing (the engine treats unlisted consumed traits as
    -- missing too).
    local scanned = {}
    for _, e in ipairs(VE.CONSUMED_TRAITS[case.class][case.weightsKey] or {}) do
      if e.field ~= case.field then scanned[e.field] = true end
    end
    local s = {
      class = case.class, weightsKey = case.weightsKey, level = 60, context = "raid",
      _traitMeta = { state = "api_unavailable", scanned = scanned, explicit = {},
        missing = { [case.field] = true }, rankZero = {}, unreadable = {} },
    }
    local det = {}
    if case.engineKey == "tankAuthority" then
      det.tankAuthority = { context = "raid", weightsKey = case.weightsKey, level = 60,
        ignored = {}, gearComplete = true, traitMeta = s._traitMeta,
        survival = { stamp = Tank.STAMP }, threat = { stamp = Threat.BEAR_STAMP } }
    else
      det[case.engineKey] = { context = "raid", weightsKey = case.weightsKey, level = 60,
        ignored = {}, gearComplete = true, traitMeta = s._traitMeta }
    end
    local ev = VE.Evaluate({ verdict = "UPGRADE", detail = det, spec = s, checkGuide = false })
    eq(ev.tier, "medium", "4b. missing " .. case.label .. " (" .. case.class .. "." .. case.weightsKey .. ") drops High -> Medium")
    if type(ev.structuralGaps) == "table" and type(ev.structuralGaps[1]) == "table" then
      eq(ev.structuralGaps[1].code, "unscanned_traits", "4b. gap code is unscanned_traits for " .. case.label)
      check(ev.structuralGaps[1].text:find(case.label, 1, true) ~= nil, "4b. gap names " .. case.label)
    else
      check(false, "4b. missing " .. case.label .. " produces an unscanned_traits gap")
    end
  end
  -- Pre-existing consumed fields stay put (dwSpecRank / carefulAimRank).
  local function hasField(cls, key, field)
    for _, e in ipairs(VE.CONSUMED_TRAITS[cls][key] or {}) do
      if e.field == field then return true end
    end
    return false
  end
  check(hasField("WARRIOR", "arms", "dwSpecRank"), "4b. WARRIOR.arms still consumes dwSpecRank")
  check(hasField("HUNTER", "survival", "carefulAimRank"), "4b. HUNTER.survival still consumes carefulAimRank")
end

-- 4c. Formatter honesty: Low + disagreement shows both tags; High with no
-- consumed traits does not claim "scanned talents".
do
  eq(VE.FormatTooltipDefaultTag({ tier = "low", disagreement = { kind = "polarity" } }),
    " \194\183 Low confidence \194\183 differs from guide (Shift: details)",
    "4c. Low + disagreement shows both tags")
  local spec = { class = "WARLOCK", weightsKey = "affliction", level = 60, context = "raid" }
  local ev = VE.Evaluate({
    verdict = "UPGRADE",
    detail = { casterAuthority = { context = "raid", weightsKey = "affliction", level = 60,
      ignored = {}, gearComplete = true, stamp = Caster.STAMP } },
    spec = spec, checkGuide = false,
  })
  eq(ev.tier, "high", "4c. Warlock (no consumed traits) reaches High with zero reasons")
  eq(ev.traitStatus.state, "none_consumed", "4c. traitStatus is none_consumed for Warlock")
  local exp = VE.FormatTooltipExpandedLines(ev)
  eq(exp[1], "Confidence: High \226\128\148 Calibrated model",
    "4c. no-consumed-traits High wording is plain 'Calibrated model'")
end

-- 5. Revision 2: Tightened compound Low rules (ambient vs structural)
do
  -- 4 ambient factors, 0 structural gaps -> MUST STAY MEDIUM
  local evAmb = VE.Evaluate({
    verdict = "UPGRADE",
    detail = {
      casterAuthority = {
        context = "leveling", weightsKey = "fire", level = 52,
        ignored = { "Stamina", "Armor" },
        buffed = true,
        gearComplete = true,
        stamp = Caster.STAMP,
      },
    },
    spec = {
      class = "MAGE", weightsKey = "fire", level = 52, context = "leveling",
      magePrecisionRank = 0, igniteRank = 0,
      _traitMeta = { state = "ok", scanned = { magePrecisionRank = true, igniteRank = true }, explicit = {}, missing = {}, rankZero = { magePrecisionRank = true, igniteRank = true }, unreadable = {} },
    },
    candStats = { Intellect = 10 },
    eqStats = { Crit = 14 },
    checkGuide = true,
  })
  eq(evAmb.tier, "medium", "5. multiple ambient factors with 0 structural gaps stay Medium (Rev 2)")
  eq(#evAmb.structuralGaps, 0, "5. confirmed 0 structural gaps")
  check(#evAmb.ambientFactors >= 3, "5. at least 3 ambient factors recorded")

  -- 1 structural gap + multiple ambient factors -> MUST STAY MEDIUM
  local evOne = VE.Evaluate({
    verdict = "UPGRADE",
    detail = {
      casterAuthority = {
        context = "leveling", weightsKey = "fire", level = 52,
        bandSource = "intCritSlope",
        ignored = { "Stamina" },
        buffed = true,
        gearComplete = true,
        stamp = Caster.STAMP,
      },
    },
    spec = {
      class = "MAGE", weightsKey = "fire", level = 52, context = "leveling",
      magePrecisionRank = 0, igniteRank = 0,
      _traitMeta = { state = "ok", scanned = { magePrecisionRank = true, igniteRank = true }, explicit = {}, missing = {}, rankZero = { magePrecisionRank = true, igniteRank = true }, unreadable = {} },
    },
    checkGuide = false,
  })
  eq(evOne.tier, "medium", "5. 1 structural gap + ambient factors stays Medium (Rev 2)")
  eq(#evOne.structuralGaps, 1, "5. exactly 1 structural gap")

  -- 2 structural gaps -> LOW
  local evTwo = VE.Evaluate({
    verdict = "UPGRADE",
    detail = {
      casterAuthority = {
        context = "raid", weightsKey = "fire", level = 60,
        bandSource = "intCritSlope",
        ignored = {},
        gearComplete = false,
        gearIncompleteWhy = "slot 10 unreadable",
        stamp = Caster.STAMP,
      },
    },
    spec = {
      class = "MAGE", weightsKey = "fire", level = 60, context = "raid",
      magePrecisionRank = 0, igniteRank = 0,
      _traitMeta = { state = "ok", scanned = { magePrecisionRank = true, igniteRank = true }, explicit = {}, missing = {}, rankZero = { magePrecisionRank = true, igniteRank = true }, unreadable = {} },
    },
    checkGuide = false,
  })
  eq(evTwo.tier, "low", "5. 2 structural gaps -> Low")
  eq(VE.FormatTooltipDefaultTag(evTwo), " \194\183 Low confidence (Shift: details)", "5. Q3(A) Low default tag")

  -- Hard-Low: Weights.lua transfer
  local evW = VE.Evaluate({
    verdict = "UPGRADE",
    detail = { total = 1.5, weightsMeta = { leastCertain = true } },
    spec = { class = "DRUID", weightsKey = "balance", level = 60, context = "raid" },
  })
  eq(evW.tier, "low", "5. Classic Era weights -> Low")
  check(evW.source:find("cross-class bridge", 1, true) ~= nil, "5. leastCertain named in source")

  -- Hard-Low: Arbitration low
  local evArb = VE.Evaluate({
    verdict = "UPGRADE",
    detail = { arbitration = { state = "UPGRADE", confidence = "low", lowWhy = { "era spell coeff" } } },
    spec = { class = "PALADIN", weightsKey = "holy", level = 60, context = "raid" },
  })
  eq(evArb.tier, "low", "5. Arbitration confidence=low -> Low")
  check(evArb.reasons[1]:find("era spell coeff", 1, true) ~= nil, "5. Arbitration lowWhy carried")

  -- Hard-Low: structural authority fallback
  local evFb = VE.Evaluate({
    verdict = "UPGRADE",
    detail = { casterFallback = { cause = "incomplete_totals" }, profile = Verdict.WEIGHTS.MAGE.fire },
    spec = { class = "MAGE", weightsKey = "fire", level = 60, context = "raid" },
  })
  eq(evFb.tier, "low", "5. structural fallback -> Low")
end

-- 6. Q5(A) & Revision 3: CompareAgainstGuide polarity check + scope guards
do
  -- MAGE fire raid: Hit > SpellDamage > Crit > Haste > Intellect > Spirit > Stamina
  -- Candidate gains Intellect (lower tier) and loses Crit (higher tier) -> guide says NOT_UPGRADE.
  -- If model says UPGRADE -> polarity disagreement!
  local spec = {
    class = "MAGE", weightsKey = "fire", level = 60, context = "raid",
    magePrecisionRank = 0,
    _traitMeta = { state = "ok", scanned = { magePrecisionRank = true, igniteRank = true }, explicit = {}, missing = {}, rankZero = { magePrecisionRank = true, igniteRank = true }, unreadable = {} },
  }
  local evDis = VE.Evaluate({
    verdict = "UPGRADE",
    detail = { casterAuthority = { context = "raid", weightsKey = "fire", level = 60, ignored = {}, gearComplete = true, stamp = Caster.STAMP, traitMeta = spec._traitMeta } },
    spec = spec,
    candStats = { Intellect = 40 },
    eqStats = { Crit = 14 },
    totals = { level = 60, stats = { Intellect = 200, Crit = 100 } },
    checkGuide = true,
  })
  check(evDis.disagreement ~= nil and evDis.disagreement.kind == "polarity", "6. polarity disagreement detected")
  eq(evDis.tier, "medium", "6. disagreement caps High -> Medium")
  eq(VE.FormatTooltipDefaultTag(evDis), " \194\183 differs from guide (Shift: details)", "6. Q3(A) disagreement default tag")
  local exp = VE.FormatTooltipExpandedLines(evDis)
  check(#exp == 3 and exp[3]:find("Note: Model says Upgrade", 1, true) ~= nil, "6. Q4(A) disagreement on line 3")

  -- Scope guard: multi-slot skips CompareAgainstGuide
  eq(VE.CompareAgainstGuide({ Intellect = 40 }, { Crit = 14 }, spec, nil, "UPGRADE", { isMultiSlot = true }), nil,
    "6. Rev 3: isMultiSlot skips CompareAgainstGuide")
  -- Scope guard: shield swap skips CompareAgainstGuide
  eq(VE.CompareAgainstGuide({ Intellect = 40 }, { Crit = 14 }, spec, nil, "UPGRADE", { isShieldSwap = true }), nil,
    "6. Rev 3: isShieldSwap skips CompareAgainstGuide")
  eq(VE.CompareAgainstGuide({ Intellect = 40 }, { Crit = 14 }, spec, nil, "UPGRADE", { detail = { shieldGiveUp = "note" } }), nil,
    "6. Rev 3: detail.shieldGiveUp skips CompareAgainstGuide")
  -- Q5(A): Guide TRADE_OFF resolved by model is NOT a disagreement
  local savedOrd = Verdict.orderVerdict
  Verdict.orderVerdict = function() return "TRADE_OFF", "trade-off", {} end
  eq(VE.CompareAgainstGuide({ Intellect = 40 }, { Crit = 14 }, spec, nil, "UPGRADE", {}), nil,
    "6. Q5(A): model resolving guide TRADE_OFF is NOT a disagreement")
  Verdict.orderVerdict = savedOrd
end

-- 7. Pure-Lua sandbox: VE.Evaluate makes ZERO WoW API calls
do
  local savedEnv = getfenv(VE.Evaluate)
  local hitApi = nil
  local sandbox = setmetatable({
    type = type, tostring = tostring, tonumber = tonumber,
    pairs = pairs, ipairs = ipairs, pcall = pcall, table = table,
    string = string, math = math, next = next, select = select,
    rawget = function(t, k)
      if k == "Verdict" then return nil end
      hitApi = tostring(k)
      return nil
    end,
  }, {
    __index = function(_, k)
      hitApi = tostring(k)
      error("unexpected global access: " .. tostring(k))
    end,
  })
  setfenv(VE.Evaluate, sandbox)
  local ok, res = pcall(VE.Evaluate, {
    verdict = "UPGRADE",
    detail = { casterAuthority = { context = "raid", weightsKey = "fire", level = 60, ignored = {}, gearComplete = true } },
    spec = { class = "MAGE", weightsKey = "fire", level = 60, context = "raid", magePrecisionRank = 0, igniteRank = 0 },
    checkGuide = false,
  })
  setfenv(VE.Evaluate, savedEnv)
  check(ok and type(res) == "table" and res.tier == "high" and hitApi == nil,
    "7. VE.Evaluate runs in empty sandbox with zero WoW API calls (hit=" .. tostring(hitApi) .. ")")
end

-- 8. Tank.STAMP + Authority metadata propagation (including explicit gearComplete = false)
do
  check(type(Tank.STAMP) == "table"
      and Tank.STAMP.state == "formula-derived from a declared sheet"
      and Tank.STAMP.verified == false,
    "8. Tank.STAMP exists with A5 schema")

  local savedV = _G.Verdict
  _G.Verdict = { healingContext = function() return true end, LEGACY_ORDER_DECIDES = false }

  local tSpec = { class = "WARRIOR", weightsKey = "prot", level = 60, context = "dungeon", role = "melee", clientRole = "TANK", _traitsSnapshot = true }
  local tTot = {
    level = 60, gearComplete = false, gearIncompleteWhy = "unreadable helm", buffed = true,
    stats = { Stamina = 300, Armor = 6000, Strength = 200, Agility = 100 },
    tank = {
      hpMax = 6000, armor = 6000, defense = 400, dodge = 15, parry = 12,
      blockChance = 15, blockValue = 80, hpPerStamina = 15, level = 60,
    },
    threat = {
      level = 60, strength = 200, attackPower = 400, weaponDps = 45,
      weaponSpeed = 2.0, crit = 10, hit = 5, expertise = 0, blockValue = 80,
      blockChance = 15, dodge = 15, parry = 12, defense = 400,
    },
  }
  local _, _, td = TA.decide({ Stamina = 20 }, {}, tSpec, tTot, "Chest")
  check(type(td) == "table" and type(td.tankAuthority) == "table", "8. TankAuthority returned detail")
  check(td.tankAuthority.gearComplete == false, "8. TankAuthority preserves explicit gearComplete=false")
  eq(td.tankAuthority.gearIncompleteWhy, "unreadable helm", "8. TankAuthority propagates gearIncompleteWhy")
  eq(td.tankAuthority.buffed, true, "8. TankAuthority propagates buffed")
  check(td.tankAuthority.survival.stamp == Tank.STAMP, "8. TankAuthority survival carries Tank.STAMP")
  check(type(td.tankAuthority.survival.confidence) == "string", "8. TankAuthority survival carries confidence")
  check(td.tankAuthority.threat.stamp == Threat.WARRIOR_STAMP, "8. TankAuthority threat carries WARRIOR_STAMP")
  check(type(td.tankAuthority.threat.bandSource) == "string" or td.tankAuthority.threat.band == 0,
    "8. TankAuthority threat carries bandSource when band > 0")

  local cSpec = { class = "MAGE", weightsKey = "fire", level = 60, context = "raid", magePrecisionRank = 0, igniteRank = 0, _traitsSnapshot = true }
  local cTot = { level = 60, gearComplete = false, caster = { spellPower = 200, crit = 15, hit = 2, haste = 0, level = 60 } }
  local _, _, cd = CA.decide({ SpellPower = 20 }, {}, cSpec, cTot, "Chest")
  check(cd.casterAuthority.gearComplete == false, "8. CasterAuthority preserves explicit gearComplete=false")

  local hSpec = { class = "PALADIN", weightsKey = "holy", level = 60, context = "raid", role = "spell", clientRole = "HEALER", _traitsSnapshot = true }
  local hTot = { level = 60, gearComplete = false, pool = 4000, bonusHealing = 300, crit = 20, haste = 0, regenCasting = 0, stats = { Intellect = 200, Spirit = 100 } }
  local _, _, hd = HA.decide({ Healing = 20 }, {}, hSpec, hTot, "Chest")
  check(hd.healerAuthority.gearComplete == false, "8. HealerAuthority preserves explicit gearComplete=false")

  local pSpec = { class = "ROGUE", weightsKey = "combat", level = 60, context = "raid", efficientStrikesRank = 2, _traitsSnapshot = true }
  local pTot = { level = 60, gearComplete = false, physical = { attackPower = 400, weaponDps = 50, weaponSpeed = 2.0, crit = 20, hit = 5, expertise = 6.5, haste = 0, level = 60 } }
  local _, _, pd = PA.decide({ AttackPower = 40 }, {}, pSpec, pTot, "Chest")
  check(pd.physicalAuthority.gearComplete == false, "8. PhysicalAuthority preserves explicit gearComplete=false")

  _G.Verdict = savedV
end

-- 9. Formatters + BestSet integration (skips CompareAgainstGuide)
do
  local spec = { class = "ROGUE", weightsKey = "combat", level = 60, context = "raid", efficientStrikesRank = 2, rogueDwSpecRank = 0, lethalityRank = 0, _traitsSnapshot = true }
  local totals = {
    level = 60, gearComplete = true,
    physical = { attackPower = 400, weaponDps = 50, weaponSpeed = 2.0, crit = 20, hit = 5, expertise = 6.5, haste = 0, level = 60 },
  }
  local res = BS.FindBestSet({
    spec = spec,
    totals = totals,
    wornBySlot = { [5] = { link = "item:1", name = "Old Vest", id = 1, equipSlot = 5, slotWord = "chest", stats = { Agility = 10 } } },
    bagItems = { { bag = 0, slot = 1, link = "item:2", name = "New Vest", id = 2, equipSlot = 5, slotWord = "chest", stats = { Agility = 40 } } },
  })
  eq(res.status, "proposal", "9. BestSet returned proposal")
  check(type(res.evidence) == "table" and res.evidence.tier == "high", "9. BestSet proposal carries evidence (tier=high)")
  check(res.evidence.disagreement == nil, "9. BestSet skips CompareAgainstGuide (Rev 3)")
  check(type(res.confidenceText) == "string" and res.confidenceText:find("hover for details", 1, true) ~= nil,
    "9. BestSet confidenceText carries 1-line capped footer (Rev 4)")
  local hover = VE.FormatBestSetHoverLines(res.evidence)
  check(#hover >= 3 and hover[1]:find("Confidence: High", 1, true) ~= nil, "9. BestSet hover lines populated")
end

-- 10. ProofInspector Core populates proof.evidence & Panel places section AFTER Context Strip
do
  local PI = assert(loadfile(root .. "/MightiePack/Modules/ProofInspector/Core.lua"))("MightiePack", pkg)
  local spec = { class = "MAGE", weightsKey = "fire", level = 60, context = "raid", magePrecisionRank = 0, igniteRank = 0, _traitsSnapshot = true }
  local proof = PI.BuildProof({
    verdict = "UPGRADE",
    reason = "caster DPS +2.1%",
    link = "item:100",
    name = "Aldric's Mantle",
    slotWord = "shoulder",
    spec = spec,
    candStats = { SpellPower = 20 },
    eqStats = {},
    totals = { level = 60, gearComplete = true, caster = { spellPower = 200, crit = 15, hit = 2, haste = 0, level = 60 } },
    detail = {
      casterAuthority = {
        context = "raid", weightsKey = "fire", level = 60, margin = 0.021, band = 0.005,
        ignored = {}, gearComplete = true, stamp = Caster.STAMP,
      },
    },
  })
  check(type(proof.evidence) == "table" and proof.evidence.tier == "high", "10. ProofInspector MODEL proof carries evidence")
  eq(proof.confidence, "high", "10. ProofInspector proof.confidence synced with evidence tier")

  local ordProof = PI.BuildProof({
    verdict = "UPGRADE",
    reason = "decided by Hit",
    link = "item:101",
    name = "Bramwell's Band",
    slotWord = "finger",
    spec = spec,
    candStats = { Hit = 10 },
    eqStats = {},
    detail = { decidedBy = "Hit", profile = Verdict.WEIGHTS.MAGE.fire },
  })
  check(type(ordProof.evidence) == "table" and ordProof.evidence.tier == "medium", "10. ProofInspector ORDER proof carries evidence (medium)")
end

print(string.format("verdict_evidence_spec: %d check(s), %d failed — %s",
  checks, failed, failed == 0 and "ok" or "FAIL"))
os.exit(failed == 0 and 0 or 1)
