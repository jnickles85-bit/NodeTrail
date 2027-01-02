-- MightiePack / Models / VerdictEvidence — Shared Confidence & Evidence Engine.
--
-- Pure Lua 5.1 module (ZERO WoW API calls, ZERO inline RGB/hex/texture
-- literals). Powers confidence tiers, source/date provenance, trait-scan
-- honesty, model-vs-guide disagreement detection, and player-readable
-- formatting across Proof Inspector, Best Set, and (in Phase 2) item tooltips.
--
-- Owner rulings (Jan 1, 2027):
--   Q1: A — Verdict.WEIGHTS (generated from data/*.json) is the live, dated
--           cited-order source. StatOrders.lua stays historical / non-runtime.
--   Q2: A — Declared-sheet live models can reach High confidence when scaling
--           and traits are verified; the A5 stamp is still stated honestly.
--   Q3: A — Default item tooltips stay quiet on High and ordinary Medium; a
--           muted suffix appears only on Low or Model-vs-Guide polarity
--           disagreement (wired to tooltips in Phase 2).
--   Q4: A — Shift expands tooltip evidence details (Phase 2).
--   Q5: A — Flag polarity contradictions only (UPGRADE vs NOT_UPGRADE). A
--           model resolving a guide TRADE_OFF is NOT a disagreement or penalty.
--   Q6: A — Phase 0 + Phase 1 (pack-native) ship first; Phase 2 (PATCH-lane
--           tooltip seam) follows separately.
--
-- Phase 2 invariants (do not violate when wiring ChestAdvisor.lua):
--   1. Hover-lazy disagreement check: CompareAgainstGuide MUST NOT run inside
--      ChestAdvisor.scan() (protects Bruce-P3 scan budget). In Phase 2 it runs
--      lazily on item hover and caches by _judgeKey so Q3(A)'s modifier-UP
--      "· differs from guide" suffix works with zero scan-burst cost.
--   2. Persistence hygiene: Any detail/stat tables retained on ChestAdvisor
--      rows for evidence rendering MUST NEVER be serialized into LogTab /
--      ChestAdvisorDB.log / SavedVariables.

local _, pkg = ...

local VE = {}
VE.name = "verdictEvidence"

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.Models.VerdictEvidence = VE
end

local TIER_LABELS = {
  high = "High",
  medium = "Medium",
  low = "Low",
}

local HARD_LOW_CODES = {
  weights_transfer = true,
  arbitration_low = true,
  authority_fallback_structural = true,
  unmodeled_tiebreak_fallback = true,
}

local STRUCTURAL_FALLBACK_CAUSES = {
  incomplete_totals = true,
  secret = true,
  in_combat = true,
  no_model = true,
  raise = true,
  no_output = true,
}

local UNMODELED_TIEBREAK_RUNGS = {
  priority_stat = true,
  stamina = true,
  incumbent = true,
}

local CONTEXT_LABELS = {
  leveling = "Leveling",
  dungeon = "Dungeon",
  raid = "Raid",
}

-- Only traits actually CONSUMED by the active spec's model belong here.
-- Wired-but-unconsumed PlayerTraits defs are deliberately EXCLUDED so they
-- never cause false confidence downgrades: bastionRank, defianceRank,
-- illuminationRank, moonkinFormRank, suppressionRank, ruinRank,
-- shadowMasteryRank, demonicKnowledgeRank, plus the Batch 5 hold
-- shadowFocusRank (sheet inclusion unverified). Batch 5's 12 consumed
-- defs (naturalist/genesis via the Threat bear snapshot only,
-- rogueDwSpec/lethality via Physical, ancestralKnowledge /
-- mentalDexterity / mentalQuickness / elementalFury via Physical/Caster,
-- lightningReflexes via Physical, iceShards / arcaneMind / ignite via
-- Caster) are included under the spec keys whose model reads them.
VE.CONSUMED_TRAITS = {
  ROGUE = {
    assassination = {
      { field = "efficientStrikesRank", label = "Efficient Strikes", skipIf = "ssEnergyCost" },
      { field = "rogueDwSpecRank",      label = "Rogue Dual Wield Spec" },
      { field = "lethalityRank",        label = "Lethality" },
    },
    combat        = {
      { field = "efficientStrikesRank", label = "Efficient Strikes", skipIf = "ssEnergyCost" },
      { field = "rogueDwSpecRank",      label = "Rogue Dual Wield Spec" },
      { field = "lethalityRank",        label = "Lethality" },
    },
    subtlety      = {
      { field = "efficientStrikesRank", label = "Efficient Strikes", skipIf = "ssEnergyCost" },
      { field = "rogueDwSpecRank",      label = "Rogue Dual Wield Spec" },
      { field = "lethalityRank",        label = "Lethality" },
    },
  },
  WARRIOR = {
    arms = {
      { field = "furiousPrecisionRank", label = "Furious Precision" },
      { field = "dwSpecRank",           label = "Dual Wield Spec" },
      { field = "impaleRank",           label = "Impale" },
    },
    fury = {
      { field = "furiousPrecisionRank", label = "Furious Precision" },
      { field = "dwSpecRank",           label = "Dual Wield Spec" },
      { field = "impaleRank",           label = "Impale" },
    },
  },
  PALADIN = {
    ret = {
      { field = "cotlRank", label = "Champion of the Light" },
    },
    prot = {
      { field = "paladinPrecisionRank", label = "Precision" },
      { field = "ironCreedRank",        label = "Iron Creed" },
      { field = "reckoningRank",        label = "Reckoning" },
      { field = "shieldswornRank",      label = "Shieldsworn" },
      { field = "cotlRank",             label = "Champion of the Light" },
    },
    prot_defensive = {
      { field = "paladinPrecisionRank", label = "Precision" },
      { field = "ironCreedRank",        label = "Iron Creed" },
      { field = "reckoningRank",        label = "Reckoning" },
      { field = "shieldswornRank",      label = "Shieldsworn" },
      { field = "cotlRank",             label = "Champion of the Light" },
    },
    prot_offensive = {
      { field = "paladinPrecisionRank", label = "Precision" },
      { field = "ironCreedRank",        label = "Iron Creed" },
      { field = "reckoningRank",        label = "Reckoning" },
      { field = "shieldswornRank",      label = "Shieldsworn" },
      { field = "cotlRank",             label = "Champion of the Light" },
    },
  },
  DRUID = {
    feral_bear = {
      { field = "thickHideRank",        label = "Thick Hide" },
      { field = "hotwRank",             label = "Heart of the Wild" },
      { field = "predatoryStrikesRank", label = "Predatory Strikes" },
      { field = "naturalistRank",       label = "Naturalist" },
      { field = "genesisRank",          label = "Genesis" },
    },
    feral_bear_offensive = {
      { field = "thickHideRank",        label = "Thick Hide" },
      { field = "hotwRank",             label = "Heart of the Wild" },
      { field = "predatoryStrikesRank", label = "Predatory Strikes" },
      { field = "naturalistRank",       label = "Naturalist" },
      { field = "genesisRank",          label = "Genesis" },
    },
  },
  MAGE = {
    arcane = {
      { field = "magePrecisionRank", label = "Precision" },
      { field = "arcaneMindRank",    label = "Arcane Mind" },
    },
    fire   = {
      { field = "magePrecisionRank", label = "Precision" },
      { field = "igniteRank",        label = "Ignite" },
    },
    frost  = {
      { field = "magePrecisionRank", label = "Precision" },
      { field = "iceShardsRank",     label = "Ice Shards" },
    },
  },
  SHAMAN = {
    elemental = {
      { field = "elementalFuryRank", label = "Elemental Fury" },
    },
    enhancement = {
      { field = "maelstromWeaponRank",      label = "Maelstrom Weapon" },
      { field = "tidalFocusRank",           label = "Tidal Focus" },
      { field = "elementalDevastationRank", label = "Elemental Devastation" },
      { field = "ancestralKnowledgeRank",   label = "Ancestral Knowledge" },
      { field = "mentalDexterityRank",      label = "Mental Dexterity" },
      { field = "mentalQuicknessRank",      label = "Mental Quickness" },
    },
    resto = {
      { field = "waterShieldRank", label = "Water Shield" },
      { field = "tidalFocusRank",  label = "Tidal Focus" },
    },
  },
  PRIEST = {
    shadow = { { field = "shadowformRank",        label = "Shadowform" } },
    holy   = { { field = "spiritualGuidanceRank", label = "Spiritual Guidance" } },
    disc   = { { field = "divineAegisRank",       label = "Divine Aegis" } },
  },
  HUNTER = {
    beast_mastery = {
      { field = "carefulAimRank",    label = "Careful Aim" },
      { field = "mortalShotsRank",   label = "Mortal Shots" },
      { field = "predatorsEdgeRank", label = "Predator's Edge" },
      { field = "loneWolfRank",      label = "Lone Wolf" },
      { field = "lightningReflexesRank", label = "Lightning Reflexes" },
    },
    marksmanship = {
      { field = "carefulAimRank",    label = "Careful Aim" },
      { field = "mortalShotsRank",   label = "Mortal Shots" },
      { field = "predatorsEdgeRank", label = "Predator's Edge" },
      { field = "loneWolfRank",      label = "Lone Wolf" },
      { field = "lightningReflexesRank", label = "Lightning Reflexes" },
    },
    survival = {
      { field = "carefulAimRank",    label = "Careful Aim" },
      { field = "mortalShotsRank",   label = "Mortal Shots" },
      { field = "predatorsEdgeRank", label = "Predator's Edge" },
      { field = "loneWolfRank",      label = "Lone Wolf" },
      { field = "lightningReflexesRank", label = "Lightning Reflexes" },
    },
  },
}

-- ── Pure helpers (no WoW API globals) ─────────────────────────────────────
local function num(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function nonEmptyStr(v)
  return type(v) == "string" and v ~= ""
end

local function trimGearIncompleteWhy(why)
  local _, endPlaced = why:find("could not be placed", 1, true)
  local _, endPriced = why:find("could not be priced", 1, true)
  local phraseEnd = endPlaced
  if endPriced ~= nil and (phraseEnd == nil or endPriced < phraseEnd) then
    phraseEnd = endPriced
  end
  if phraseEnd ~= nil then
    local cut = why:find(" (", phraseEnd + 1, true)
    if cut ~= nil then
      why = why:sub(1, cut - 1)
    end
  end
  if #why > 90 then
    why = why:sub(1, 87) .. "..."
  end
  return why
end

local function getVerdictTable()
  local V = rawget(_G, "Verdict")
  if type(V) == "table" then return V end
  return nil
end

local function statLabel(word)
  if type(word) ~= "string" then return tostring(word) end
  local V = getVerdictTable()
  if V ~= nil and type(V.orderStatLabel) == "function" then
    local ok, l = pcall(V.orderStatLabel, word)
    if ok and nonEmptyStr(l) then return l end
  end
  return word
end

local MONTH_MAP = {
  Jan = "01", Feb = "02", Mar = "03", Apr = "04", May = "05", Jun = "06",
  Jul = "07", Aug = "08", Sep = "09", Oct = "10", Nov = "11", Dec = "12",
}

local function extractDate(text)
  if type(text) ~= "string" or text == "" then return nil end
  local iso = text:match("(%d%d%d%d%-%d%d%-%d%d)")
  if iso then return iso end
  local mon, day, year = text:match("([A-Z][a-z][a-z])%s+(%d%d?),%s+(%d%d%d%d)")
  if mon and MONTH_MAP[mon] then
    return string.format("%s-%s-%02d", year, MONTH_MAP[mon], tonumber(day))
  end
  return nil
end

local function resolveContextKey(spec, auth)
  local ctx = (type(auth) == "table" and nonEmptyStr(auth.context) and auth.context)
    or (type(spec) == "table" and nonEmptyStr(spec.context) and spec.context)
    or "leveling"
  if CONTEXT_LABELS[ctx] == nil then ctx = "leveling" end
  return ctx
end

local function resolveWeightsKey(spec, auth)
  if type(auth) == "table" and nonEmptyStr(auth.weightsKey) then
    return auth.weightsKey
  end
  if type(spec) == "table" and nonEmptyStr(spec.weightsKey) then
    return spec.weightsKey
  end
  local V = getVerdictTable()
  if V ~= nil and type(V.weightsKeyFor) == "function" and type(spec) == "table" then
    local ok, k = pcall(V.weightsKeyFor, spec)
    if ok and nonEmptyStr(k) then return k end
  end
  return nil
end

local function resolveActiveGuide(spec, detail)
  local V = getVerdictTable()
  local profile = nil
  if type(detail) == "table" and type(detail.profile) == "table" then
    profile = detail.profile
  elseif V ~= nil and type(V.profileFor) == "function" and type(spec) == "table" then
    local ok, p = pcall(V.profileFor, spec)
    if ok and type(p) == "table" then profile = p end
  end
  if type(profile) ~= "table" then return nil end

  local ctx = (nonEmptyStr(profile.context) and profile.context)
    or (type(spec) == "table" and nonEmptyStr(spec.context) and spec.context)
    or "raid"
  local name = nonEmptyStr(profile.name) and profile.name or ""
  local source
  if ctx == "leveling" then
    local ls = nonEmptyStr(profile.listSource) and profile.listSource or "Guide"
    source = (name ~= "") and (ls .. " " .. name .. " leveling guide") or (ls .. " leveling guide")
  elseif ctx == "dungeon" then
    source = (name ~= "") and ("Dungeon " .. name .. " ladder (from Raid guide)")
      or "Dungeon priority ladder (adapted from Raid)"
  else
    source = (name ~= "") and ("Wowhead " .. name .. " guide") or "Wowhead stat priority guide"
  end

  local date = nonEmptyStr(profile.updated) and profile.updated or extractDate(profile.source)
  local caveat = nil
  if V ~= nil and type(V.profileCaveat) == "function" then
    local okC, c = pcall(V.profileCaveat, profile)
    if okC and nonEmptyStr(c) then caveat = c end
  end
  if caveat == nil and nonEmptyStr(profile.caveat) then
    caveat = profile.caveat
  end

  return {
    profile = profile,
    context = ctx,
    source = source,
    date = date,
    fetched = nonEmptyStr(profile.fetched) and profile.fetched or nil,
    url = nonEmptyStr(profile.url) and profile.url or nil,
    caveat = caveat,
    directional = (ctx == "dungeon"),
  }
end

local function isUncalibratedBandSource(bandSource)
  if not nonEmptyStr(bandSource) then return false end
  local low = bandSource:lower()
  if low:find("unmeasured", 1, true)
    or low:find("not client-measured", 1, true)
    or low:find("not measured", 1, true) then
    return true
  end
  if low:find("measured", 1, true) or low:find("truth", 1, true) then
    return false
  end
  return low:find("intcrit", 1, true) ~= nil
    or low:find("int->crit", 1, true) ~= nil
    or low:find("agicrit", 1, true) ~= nil
    or low:find("agi->crit", 1, true) ~= nil
    or low:find("agidodge", 1, true) ~= nil
    or low:find("agi->dodge", 1, true) ~= nil
    or low:find("spperint", 1, true) ~= nil
    or low:find("apperint", 1, true) ~= nil
    or low:find("spirit", 1, true) ~= nil
end

local function isLevelExtrapolationBandSource(bandSource)
  if not nonEmptyStr(bandSource) then return false end
  return bandSource:lower():find("level", 1, true) ~= nil
end

local function checkTraitStatus(spec, auth, weightsKey)
  local classToken = type(spec) == "table" and spec.class or nil
  local consumed = (type(classToken) == "string" and type(weightsKey) == "string"
    and type(VE.CONSUMED_TRAITS[classToken]) == "table")
    and VE.CONSUMED_TRAITS[classToken][weightsKey] or nil

  local meta = (type(auth) == "table" and type(auth.traitMeta) == "table" and auth.traitMeta)
    or (type(spec) == "table" and type(spec._traitMeta) == "table" and spec._traitMeta)
    or nil

  local out = {
    state = (meta and nonEmptyStr(meta.state)) and meta.state or "unknown",
    scanned = {},
    explicit = {},
    rankZero = {},
    missing = {},
    missingLabels = {},
    unreadable = {},
  }

  if type(consumed) ~= "table" or #consumed == 0 then
    if meta and meta.state == "ok" then
      out.state = "ok"
    elseif meta and meta.state == "explicit" then
      out.state = "explicit"
    else
      out.state = "none_consumed"
    end
    return out
  end

  local specTbl = type(spec) == "table" and spec or {}
  for _, entry in ipairs(consumed) do
    local field = entry.field
    local label = entry.label or field
    local skipped = entry.skipIf ~= nil and type(specTbl[entry.skipIf]) == "number"
    local hasExplicitNum = type(specTbl[field]) == "number"

    if skipped or (meta and meta.explicit and meta.explicit[field] == true) then
      out.explicit[#out.explicit + 1] = label
      if specTbl[field] == 0 then out.rankZero[#out.rankZero + 1] = label end
    elseif meta and meta.scanned and meta.scanned[field] == true then
      out.scanned[#out.scanned + 1] = label
      if meta.rankZero and meta.rankZero[field] == true then
        out.rankZero[#out.rankZero + 1] = label
      end
    elseif hasExplicitNum then
      -- Verified rank (including explicit rank 0) — NEVER a confidence penalty.
      out.scanned[#out.scanned + 1] = label
      if specTbl[field] == 0 then out.rankZero[#out.rankZero + 1] = label end
    else
      out.missing[#out.missing + 1] = field
      out.missingLabels[#out.missingLabels + 1] = label
      if meta and meta.unreadable and meta.unreadable[field] == true then
        out.unreadable[#out.unreadable + 1] = label
      end
    end
  end

  if #out.missing == 0 and out.state == "unknown" then
    out.state = "ok"
  end
  return out
end

local function buildOrderPool(totals, spec, V)
  if type(totals) ~= "table" or type(totals.stats) ~= "table" then return nil end
  local bh = tonumber(totals.bonusHealing)
  local bd = tonumber(totals.bonusDamage)
  local critPool, defPool, hitPool, expPool = nil, nil, nil, nil
  if V ~= nil and type(spec) == "table" and type(V.profileFor) == "function" then
    local okP, prof = pcall(V.profileFor, spec)
    if okP and type(prof) == "table" and type(prof.tiers) == "table" then
      local hasSpell, hasPhys, hasDef, hasHit, hasExpertise = false, false, false, false, false
      for _, tier in ipairs(prof.tiers) do
        local ts = type(tier) == "table" and type(tier.stats) == "table" and tier.stats or nil
        if ts then
          for _, w in ipairs(ts) do
            if w == "Healing" or w == "SpellDamage" or w == "SpellPower"
              or w == "FirePower" or w == "FrostPower" or w == "ShadowPower"
              or w == "ArcanePower" or w == "NaturePower" then
              hasSpell = true
            elseif w == "WeaponDps" or w == "WeaponDamage"
              or w == "RangedDps" or w == "AttackPower" then
              hasPhys = true
            elseif w == "Defense" then
              hasDef = true
            elseif w == "Hit" then
              hasHit = true
            elseif w == "Expertise" then
              hasExpertise = true
            end
          end
        end
      end
      if hasSpell and not hasPhys and totals.stats.Crit == nil then
        local cp = tonumber(totals.crit)
        if cp and cp > 0 and type(V.ratingFromPercent) == "function" then
          local okR, cr = pcall(V.ratingFromPercent, "Crit", cp)
          if okR and num(cr) and cr > 0 then critPool = cr end
        end
      elseif (hasPhys or not hasSpell) and totals.stats.Crit == nil then
        local pcp = (type(totals.physical) == "table" and tonumber(totals.physical.crit))
          or (spec.class == "HUNTER" and tonumber(totals.rangedCrit))
          or tonumber(totals.meleeCrit)
        if pcp and pcp > 0 and type(V.ratingFromPercent) == "function" then
          local okR, pcr = pcall(V.ratingFromPercent, "Crit", pcp)
          if okR and num(pcr) and pcr > 0 then critPool = pcr end
        end
      end
      if hasDef and totals.stats.Defense == nil then
        local defSkill = tonumber(totals.defense)
        if defSkill == nil and type(V.currentCapValue) == "function" then
          local okD, dv = pcall(V.currentCapValue, "Defense", spec, "raw")
          if okD then defSkill = dv end
        end
        local lvl = tonumber(totals.level) or tonumber(spec.level)
        if num(defSkill) and num(lvl) and lvl > 0 then
          local bonusDef = defSkill - (5 * lvl)
          if bonusDef > 0 then defPool = bonusDef end
        end
      end
      if hasHit and totals.stats.Hit == nil and type(V.currentCapPercent) == "function"
        and type(V.ratingFromPercent) == "function" then
        local hitKind = "melee"
        if spec.class == "HUNTER" then hitKind = "ranged"
        elseif hasSpell and not hasPhys and not hasDef then hitKind = "spell" end
        local okH, hp = pcall(V.currentCapPercent, "Hit", spec, hitKind)
        if okH and num(hp) and hp > 0 then
          local okR, hr = pcall(V.ratingFromPercent, "Hit", hp)
          if okR and num(hr) and hr > 0 then hitPool = hr end
        end
      end
      if hasExpertise and totals.stats.Expertise == nil and type(V.currentCapPercent) == "function" then
        local okE, ep = pcall(V.currentCapPercent, "Expertise", spec)
        if okE and num(ep) and ep > 0 then expPool = ep end
      end
    end
  end
  if bh == nil and bd == nil and critPool == nil and defPool == nil
    and hitPool == nil and expPool == nil then
    return totals.stats
  end
  local live = {}
  for k, v in pairs(totals.stats) do live[k] = v end
  if bh ~= nil and live.Healing == nil then live.Healing = bh end
  if bd ~= nil and live.SpellDamage == nil then live.SpellDamage = bd end
  if critPool ~= nil and live.Crit == nil then live.Crit = critPool end
  if defPool ~= nil and live.Defense == nil then live.Defense = defPool end
  if hitPool ~= nil and live.Hit == nil then live.Hit = hitPool end
  if expPool ~= nil and live.Expertise == nil then live.Expertise = expPool end
  return live
end

local function hasAnyMovedStat(candStats, eqStats)
  if type(candStats) ~= "table" or type(eqStats) ~= "table" then return false end
  for k, v in pairs(candStats) do
    if type(k) == "string" and num(v) and v ~= (num(eqStats[k]) and eqStats[k] or 0) then
      return true
    end
  end
  for k, v in pairs(eqStats) do
    if type(k) == "string" and num(v) and v ~= (num(candStats[k]) and candStats[k] or 0) then
      return true
    end
  end
  return false
end

--- Pure-Lua polarity disagreement check against the active Verdict.WEIGHTS
--- order profile (Q1: A, Q5: A, Revision 3).
--- Skips multi-slot BestSet aggregates, 2H-vs-shield swaps, refusals,
--- trade-offs, and cases with no moved stats.
function VE.CompareAgainstGuide(candStats, eqStats, spec, totals, modelVerdict, opts)
  opts = type(opts) == "table" and opts or {}
  if opts.isMultiSlot == true or opts.isShieldSwap == true then return nil end
  if type(opts.detail) == "table" and opts.detail.shieldGiveUp ~= nil then return nil end
  if modelVerdict ~= "UPGRADE" and modelVerdict ~= "NOT_UPGRADE" then return nil end
  if not hasAnyMovedStat(candStats, eqStats) then return nil end

  local V = getVerdictTable()
  if V == nil or type(V.profileFor) ~= "function" or type(V.orderVerdict) ~= "function" then
    return nil
  end
  local okP, profile = pcall(V.profileFor, spec)
  if not okP or type(profile) ~= "table" then return nil end
  if type(V.isOrderProfile) == "function" then
    local okO, isOrd = pcall(V.isOrderProfile, profile)
    if not okO or not isOrd then return nil end
  elseif profile.kind ~= "order" then
    return nil
  end

  local pool = buildOrderPool(totals, spec, V)
  local okE, gv, gReason, gDetail = pcall(V.orderVerdict, candStats, eqStats, spec, nil, profile, false, pool)
  if not okE or type(gv) ~= "string" then return nil end

  -- Q5(A): only material polarity contradictions (UPGRADE vs NOT_UPGRADE).
  -- A model resolving a guide TRADE_OFF is NOT a disagreement.
  local contradiction = (modelVerdict == "UPGRADE" and gv == "NOT_UPGRADE")
    or (modelVerdict == "NOT_UPGRADE" and gv == "UPGRADE")
  if not contradiction then return nil end

  local guide = resolveActiveGuide(spec, { profile = profile })
  local guideSource = (guide and guide.source) or "Guide"
  local guideDate = guide and guide.date or nil
  local dateTag = guideDate and (" (" .. guideDate .. ")") or ""
  local decidedBy = (type(gDetail) == "table" and nonEmptyStr(gDetail.decidedBy)) and gDetail.decidedBy or nil
  local modelWord = (modelVerdict == "UPGRADE") and "Upgrade" or "Not an upgrade"
  local guideWord = (gv == "UPGRADE") and "Upgrade" or "Not an upgrade"
  local guideClause = (decidedBy ~= nil)
    and ("favors " .. (gv == "UPGRADE" and "candidate" or "equipped") .. " on " .. decidedBy)
    or ("says " .. guideWord)

  return {
    kind = "polarity",
    modelVerdict = modelVerdict,
    guideVerdict = gv,
    guideReason = gReason,
    guideDecidedBy = decidedBy,
    guideSource = guideSource,
    guideDate = guideDate,
    summary = "Model says " .. modelWord .. "; " .. guideSource .. dateTag .. " " .. guideClause,
    detail = "Why they differ: the live model scores your current character totals; the guide is a static priority order.",
  }
end

local function appendItem(list, code, text)
  list[#list + 1] = { code = code, text = text }
end

local function checkStructuralFallback(detail)
  if type(detail) ~= "table" then return nil end
  local keys = { "tankFallback", "healerFallback", "casterFallback", "physicalFallback" }
  for _, k in ipairs(keys) do
    local fb = detail[k]
    if type(fb) == "table" and STRUCTURAL_FALLBACK_CAUSES[fb.cause] then
      return fb
    end
  end
  return nil
end

local function detectEngine(detail, spec)
  local d = type(detail) == "table" and detail or {}
  if type(d.physicalAuthority) == "table" then
    local auth = d.physicalAuthority
    local stamp = type(auth.stamp) == "table" and auth.stamp or nil
    return "physical", auth, "Physical DPS model (declared sheet)", "Physical model",
      extractDate(stamp and stamp.source) or "2026-12-17",
      stamp and stamp.state or "formula-derived from a declared sheet"
  end
  if type(d.casterAuthority) == "table" then
    local auth = d.casterAuthority
    local stamp = type(auth.stamp) == "table" and auth.stamp or nil
    return "caster", auth, "Caster DPS model (declared sheet)", "Caster model",
      extractDate(stamp and stamp.source) or "2026-12-17",
      stamp and stamp.state or "formula-derived from a declared sheet"
  end
  if type(d.healerAuthority) == "table" then
    local auth = d.healerAuthority
    local stamp = type(auth.stamp) == "table" and auth.stamp or nil
    return "healer", auth, "Healer model (declared sheet)", "Healer model",
      extractDate(stamp and stamp.source) or "2026-12-16",
      stamp and stamp.state or "formula-derived from a declared sheet"
  end
  if type(d.tankAuthority) == "table" then
    local auth = d.tankAuthority
    local tStamp = type(auth.threat) == "table" and type(auth.threat.stamp) == "table"
      and auth.threat.stamp or nil
    local sStamp = type(auth.survival) == "table" and type(auth.survival.stamp) == "table"
      and auth.survival.stamp or nil
    local measuredOwner = (tStamp and tStamp.measuredByOwner == true)
    local src = measuredOwner
      and "Tank model (declared sheet; owner-measured SP)"
      or "Tank survival & threat model (declared sheet)"
    local date = extractDate(tStamp and tStamp.source)
      or extractDate(sStamp and sStamp.source)
      or "2026-12-16"
    local stampNote = (tStamp and tStamp.state) or (sStamp and sStamp.state)
      or "formula-derived from a declared sheet"
    return "tank", auth, src, "Tank model", date, stampNote
  end
  if type(d.arbitration) == "table" and not d.arbitration.declined
    and type(d.arbitration.state) == "string" then
    local arb = d.arbitration
    return "arbitration", arb, "Healer arbitration model", "Arbitration model", nil,
      (arb.confidence == "measured") and "measured" or "low confidence"
  end
  if type(d.weightsMeta) == "table" or (d.total ~= nil and d.orderOutcome == nil) then
    local wm = type(d.weightsMeta) == "table" and d.weightsMeta or {}
    local src = "Classic Era transfer weights (unverified)"
    if wm.leastCertain then
      src = "Classic Era transfer weights (cross-class bridge)"
    elseif wm.bridged then
      src = "Classic Era transfer weights (bridged)"
    end
    return "weights", nil, src, "Classic Era weights", nil, "unverified Classic Era transfer"
  end
  local guide = resolveActiveGuide(spec, d)
  if guide ~= nil then
    local short = (guide.context == "leveling" and "Leveling guide")
      or (guide.context == "dungeon" and "Dungeon ladder")
      or "Raid guide"
    return "order", nil, guide.source, short, guide.date, "ordinal priority list"
  end
  return "order", nil, "Stat priority ladder", "Priority ladder", nil, "ordinal priority list"
end

local function isModelEngine(engine)
  return engine == "physical" or engine == "caster" or engine == "healer" or engine == "tank"
end

--- Core shared evaluator. Pure Lua 5.1 (zero WoW API calls).
function VE.Evaluate(input)
  input = type(input) == "table" and input or {}
  local verdict = input.verdict
  -- Contract 1: refusals never receive a confidence tier.
  if verdict == nil or verdict == "UNKNOWN" or verdict == "BLOCKED" then
    return {
      isRefusal = true,
      tier = nil,
      tierLabel = nil,
      engine = "refusal",
      source = nil,
      shortSource = nil,
      date = nil,
      stampNote = nil,
      guideSource = nil,
      guideDate = nil,
      guideUrl = nil,
      caveat = nil,
      traitStatus = nil,
      disagreement = nil,
      structuralGaps = {},
      ambientFactors = {},
      reasons = {},
    }
  end

  local d = type(input.detail) == "table" and input.detail or {}
  local spec = type(input.spec) == "table" and input.spec or {}
  local totals = type(input.totals) == "table" and input.totals or {}

  local engine, auth, source, shortSource, date, stampNote = detectEngine(d, spec)
  local ctx = resolveContextKey(spec, auth)
  local weightsKey = resolveWeightsKey(spec, auth)
  local guide = resolveActiveGuide(spec, d)

  local structuralGaps = {}
  local ambientFactors = {}

  -- Engine base ceiling (Q2: A — declared-sheet live models can reach High).
  local tier
  if isModelEngine(engine) then
    tier = "high"
  elseif engine == "arbitration" then
    tier = (auth and auth.confidence == "measured") and "high" or "low"
  elseif engine == "order" then
    tier = "medium"
  else
    tier = "low"
  end

  -- ── Structural gaps (2+ distinct gaps -> Low; hard-Low codes -> Low) ──
  if engine == "weights" or type(d.weightsMeta) == "table" then
    local wm = type(d.weightsMeta) == "table" and d.weightsMeta or {}
    local msg = "Backed by Classic Era transfer weights (unverified on Forever)"
    if wm.leastCertain then
      msg = msg .. " — cross-class bridge (least certain)"
    elseif wm.bridged then
      msg = msg .. " — bridged spec table"
    elseif wm.placeholder then
      msg = msg .. " — contains placeholder weights"
    elseif wm.f17Fallback then
      msg = msg .. " — F-17 fallback key"
    end
    appendItem(structuralGaps, "weights_transfer", msg)
  end

  if engine == "arbitration" and type(auth) == "table" and auth.confidence == "low" then
    if type(auth.lowWhy) == "table" and #auth.lowWhy > 0 then
      appendItem(structuralGaps, "arbitration_low",
        "Arbitration confidence low: " .. table.concat(auth.lowWhy, "; "))
    else
      appendItem(structuralGaps, "arbitration_low", "Arbitration model reported low confidence")
    end
  end

  local structFb = checkStructuralFallback(d)
  if structFb ~= nil then
    appendItem(structuralGaps, "authority_fallback_structural",
      "Fell back to ladder (" .. tostring(structFb.cause) .. ")")
  end

  local traitStatus = nil
  if isModelEngine(engine) then
    traitStatus = checkTraitStatus(spec, auth, weightsKey)
    if #traitStatus.missingLabels > 0 then
      local why = (#traitStatus.unreadable > 0)
        and "Talent rank unreadable"
        or "Talents not scanned"
      appendItem(structuralGaps, "unscanned_traits",
        why .. " — assuming default template for " .. table.concat(traitStatus.missingLabels, ", "))
    end
  end

  -- Uncalibrated scaling slope
  local bandSource = nil
  if engine == "tank" and type(auth) == "table" then
    local sSrc = type(auth.survival) == "table" and auth.survival.bandSource or nil
    local tSrc = type(auth.threat) == "table" and auth.threat.bandSource or nil
    if isUncalibratedBandSource(sSrc) then
      bandSource = sSrc
    elseif isUncalibratedBandSource(tSrc) then
      bandSource = tSrc
    else
      bandSource = sSrc or tSrc
    end
  elseif type(auth) == "table" then
    bandSource = auth.bandSource
  end
  local spiritUnmeasured = (engine == "healer" and type(auth) == "table"
    and auth.spiritRegenUnmeasured == true)
  if spiritUnmeasured then
    appendItem(structuralGaps, "uncalibrated_slope",
      "Spirit regen not calibrated — measure in Pack Settings")
  elseif isModelEngine(engine) and isUncalibratedBandSource(bandSource) then
    appendItem(structuralGaps, "uncalibrated_slope",
      tostring(bandSource) .. " not calibrated — measure in Pack Settings")
  end

  -- Incomplete worn-gear read
  local gearComplete = nil
  local gearWhy = nil
  if type(auth) == "table" and auth.gearComplete ~= nil then
    gearComplete = auth.gearComplete
    gearWhy = auth.gearIncompleteWhy
  elseif totals.gearComplete ~= nil then
    gearComplete = totals.gearComplete
    gearWhy = totals.gearIncompleteWhy
  end
  if gearComplete == false then
    local gMsg = "Worn gear read incomplete"
    if nonEmptyStr(gearWhy) then gMsg = gMsg .. " (" .. trimGearIncompleteWhy(gearWhy) .. ")" end
    appendItem(structuralGaps, "gear_incomplete", gMsg)
  end

  -- Tie-break: unmodeled fallback rung vs. modeled lean
  local tb = type(d.tieBreak) == "table" and d.tieBreak
    or (type(auth) == "table" and type(auth.tieBreak) == "table" and auth.tieBreak or nil)
  if tb ~= nil then
    if type(tb.rung) == "string" and UNMODELED_TIEBREAK_RUNGS[tb.rung] and not isModelEngine(engine) then
      appendItem(structuralGaps, "unmodeled_tiebreak_fallback",
        "Resolved on unmodeled tie-break rung (" .. tb.rung .. ")")
    else
      appendItem(ambientFactors, "about_even_tiebreak",
        "Inside model uncertainty band (tie-break lean)")
    end
  end

  -- ── Ambient context factors (NEVER combine into Low on their own) ─────
  local level = (type(auth) == "table" and num(auth.level) and auth.level)
    or (num(totals.level) and totals.level)
    or (num(spec.level) and spec.level)
    or 60
  if isModelEngine(engine) and (level < 60 or isLevelExtrapolationBandSource(bandSource)) then
    appendItem(ambientFactors, "sub60_level",
      "Level " .. tostring(math.floor(level)) .. " scaling estimated from L60 sheet")
  end

  local ignored = (type(auth) == "table" and type(auth.ignored) == "table" and auth.ignored)
    or (type(input.ignored) == "table" and input.ignored)
    or nil
  if type(ignored) == "table" and #ignored > 0 then
    local labels = {}
    for i = 1, math.min(#ignored, 4) do
      labels[i] = statLabel(ignored[i])
    end
    local tail = (#ignored > 4) and (", +" .. tostring(#ignored - 4) .. " more") or ""
    appendItem(ambientFactors, "unmeasured_stats",
      table.concat(labels, ", ") .. tail .. " not measured by model")
  end

  local buffed = (type(auth) == "table" and auth.buffed == true) or (totals.buffed == true)
  if buffed then
    appendItem(ambientFactors, "buffed", "Judged with active buffs")
  end

  if d.shieldGiveUp ~= nil or input.isShieldSwap == true then
    appendItem(ambientFactors, "shield_giveup", "Shield armor, block, and abilities set aside")
  end

  if engine == "order" and ctx == "dungeon" then
    appendItem(ambientFactors, "directional_dungeon",
      "Directional dungeon caps (adapted from Raid guide)")
  end

  -- Model-vs-Guide polarity disagreement check (skipped on multi-slot / shield swaps)
  local disagreement = nil
  if isModelEngine(engine) and input.checkGuide ~= false
    and input.isMultiSlot ~= true and input.isShieldSwap ~= true
    and d.shieldGiveUp == nil then
    disagreement = VE.CompareAgainstGuide(
      input.candStats, input.eqStats, spec, totals, verdict,
      { isMultiSlot = input.isMultiSlot, isShieldSwap = input.isShieldSwap, detail = d }
    )
    if disagreement ~= nil then
      local gDate = disagreement.guideDate and (" (" .. disagreement.guideDate .. ")") or ""
      appendItem(ambientFactors, "guide_disagreement",
        "Active model differs from " .. disagreement.guideSource .. gDate)
    end
  end

  -- ── Tightened compound tier assignment (Revision 2) ───────────────────
  local hardLow = false
  for _, g in ipairs(structuralGaps) do
    if HARD_LOW_CODES[g.code] then
      hardLow = true
      break
    end
  end

  if hardLow or #structuralGaps >= 2 then
    tier = "low"
  elseif tier == "high" and (#structuralGaps >= 1 or #ambientFactors >= 1) then
    tier = "medium"
  end

  local reasons = {}
  for _, g in ipairs(structuralGaps) do reasons[#reasons + 1] = g.text end
  for _, a in ipairs(ambientFactors) do reasons[#reasons + 1] = a.text end

  return {
    isRefusal = false,
    tier = tier,
    tierLabel = TIER_LABELS[tier] or "Medium",
    engine = engine,
    source = source,
    shortSource = shortSource,
    date = date,
    stampNote = stampNote,
    guideSource = (engine ~= "order" and guide) and guide.source or nil,
    guideDate = (engine ~= "order" and guide) and guide.date or nil,
    guideUrl = guide and guide.url or nil,
    caveat = guide and guide.caveat or nil,
    traitStatus = traitStatus,
    disagreement = disagreement,
    structuralGaps = structuralGaps,
    ambientFactors = ambientFactors,
    reasons = reasons,
  }
end

--- Aggregate evidence evaluator for a BestSet proposal (multi-slot: skips
--- CompareAgainstGuide per Revision 3).
function VE.EvaluateBestSet(proposal, spec, totals)
  if type(proposal) ~= "table" then return nil end
  local authority = proposal.authority
  local detail = {}
  if authority == "tank" then
    local ev = type(proposal.eval) == "table" and proposal.eval or {}
    local sEv = type(ev.survival) == "table" and ev.survival or {}
    local tEv = type(ev.threat) == "table" and ev.threat or {}
    detail.tankAuthority = {
      context = proposal.context,
      weightsKey = type(spec) == "table" and spec.weightsKey or nil,
      level = (type(totals) == "table" and totals.level) or (type(spec) == "table" and spec.level) or 60,
      ignored = proposal.ignored,
      traitMeta = (type(spec) == "table" and type(spec._traitMeta) == "table") and spec._traitMeta or nil,
      gearComplete = (type(totals) == "table" and totals.gearComplete ~= nil) and totals.gearComplete or nil,
      gearIncompleteWhy = type(totals) == "table" and totals.gearIncompleteWhy or nil,
      buffed = (type(totals) == "table" and totals.buffed == true) or nil,
      survival = { bandSource = sEv.bandSource },
      threat = { bandSource = tEv.bandSource },
    }
    -- Preserve explicit false on gearComplete (and-or idiom would drop false to nil).
    if type(totals) == "table" and totals.gearComplete == false then
      detail.tankAuthority.gearComplete = false
    end
  elseif authority == "physical" or authority == "caster" or authority == "healer" then
    local key = authority .. "Authority"
    local ev = type(proposal.eval) == "table" and proposal.eval or {}
    local rec = {
      context = proposal.context,
      weightsKey = type(spec) == "table" and spec.weightsKey or nil,
      level = (type(totals) == "table" and totals.level) or (type(spec) == "table" and spec.level) or 60,
      bandSource = ev.bandSource,
      ignored = proposal.ignored,
      traitMeta = (type(spec) == "table" and type(spec._traitMeta) == "table") and spec._traitMeta or nil,
      gearIncompleteWhy = type(totals) == "table" and totals.gearIncompleteWhy or nil,
      buffed = (type(totals) == "table" and totals.buffed == true) or nil,
    }
    if type(totals) == "table" and totals.gearComplete ~= nil then
      rec.gearComplete = totals.gearComplete
    end
    detail[key] = rec
  end

  return VE.Evaluate({
    verdict = (proposal.status == "proposal") and "UPGRADE" or "NOT_UPGRADE",
    detail = detail,
    spec = spec,
    totals = totals,
    ignored = proposal.ignored,
    isMultiSlot = true,
    checkGuide = false,
  })
end

-- ── Shared display formatters (Q3: A, Q4: A, Revision 4) ──────────────────

--- Default modifier-UP tooltip suffix (Q3: A). Returns nil when calm
--- (High, ordinary Medium, or refusal).
function VE.FormatTooltipDefaultTag(ev)
  if type(ev) ~= "table" or ev.isRefusal == true or ev.tier == nil then return nil end
  local parts = {}
  if ev.tier == "low" then
    parts[#parts + 1] = "Low confidence"
  elseif ev.tier == "medium" and ev.disagreement ~= nil then
    parts[#parts + 1] = "differs from guide"
  end
  if ev.tier == "low" and ev.disagreement ~= nil then
    parts[#parts + 1] = "differs from guide"
  end
  if #parts == 0 then return nil end
  return " \194\183 " .. table.concat(parts, " \194\183 ") .. " (Shift: details)"
end

--- Expanded modifier-HELD tooltip lines (Q4: A). Returns 0..3 compact strings.
function VE.FormatTooltipExpandedLines(ev)
  if type(ev) ~= "table" or ev.isRefusal == true or ev.tier == nil then return {} end
  local lines = {}

  -- Line 1: Confidence + top 1-2 reasons. "scanned talents" is claimed
  -- only when traits were actually consumed for this spec.
  local ts = ev.traitStatus
  local scannedTalents = type(ts) == "table" and ts.state ~= "none_consumed"
    and (#(ts.scanned or {}) > 0 or #(ts.explicit or {}) > 0)
  if ev.tier == "high" and #ev.reasons == 0 then
    lines[1] = scannedTalents
      and "Confidence: High \226\128\148 Calibrated model + scanned talents"
      or "Confidence: High \226\128\148 Calibrated model"
  else
    local shown = {}
    for i = 1, math.min(2, #ev.reasons) do
      shown[i] = ev.reasons[i]
    end
    local tail = (#shown > 0) and (" \226\128\148 " .. table.concat(shown, "; ")) or ""
    lines[1] = "Confidence: " .. tostring(ev.tierLabel or ev.tier) .. tail
  end

  -- Line 2: Source + Date (+ Guide when a model answered)
  local srcPart = tostring(ev.source or "Unknown source")
  if nonEmptyStr(ev.date) then
    srcPart = srcPart .. " (" .. ev.date .. ")"
  end
  if nonEmptyStr(ev.guideSource) then
    local gPart = ev.guideSource
    if nonEmptyStr(ev.guideDate) then gPart = gPart .. " (" .. ev.guideDate .. ")" end
    srcPart = srcPart .. " \194\183 Guide: " .. gPart
  end
  lines[2] = "Source: " .. srcPart

  -- Line 3 (only when present): Disagreement or caveat
  if type(ev.disagreement) == "table" and nonEmptyStr(ev.disagreement.summary) then
    lines[3] = "Note: " .. ev.disagreement.summary
  elseif nonEmptyStr(ev.caveat) then
    lines[3] = "Note: " .. ev.caveat
  end

  return lines
end

--- Strict 1-line capped footer for BestSetView at 960x640 (Revision 4).
function VE.FormatBestSetFooter(ev)
  if type(ev) ~= "table" or ev.isRefusal == true or ev.tier == nil then return nil end
  local shortSrc = nonEmptyStr(ev.shortSource) and ev.shortSource or tostring(ev.source or "Model")
  local datePart = nonEmptyStr(ev.date) and (" (" .. ev.date .. ")") or ""
  return "Confidence: " .. tostring(ev.tierLabel or ev.tier)
    .. " \194\183 " .. shortSrc .. datePart
    .. " \226\128\148 hover for details"
end

--- Detailed hover lines for BestSetView's confidence footer tooltip.
function VE.FormatBestSetHoverLines(ev)
  if type(ev) ~= "table" or ev.isRefusal == true or ev.tier == nil then return {} end
  local lines = {}
  lines[#lines + 1] = "Confidence: " .. tostring(ev.tierLabel or ev.tier)
  local src = tostring(ev.source or "Unknown source")
  if nonEmptyStr(ev.date) then src = src .. " (" .. ev.date .. ")" end
  lines[#lines + 1] = "Source: " .. src
  if nonEmptyStr(ev.stampNote) then
    lines[#lines + 1] = "Sheet: " .. ev.stampNote
  end
  if #ev.reasons > 0 then
    for _, r in ipairs(ev.reasons) do
      lines[#lines + 1] = "\226\128\162 " .. r
    end
  else
    local ts = ev.traitStatus
    local scannedTalents = type(ts) == "table" and ts.state ~= "none_consumed"
      and (#(ts.scanned or {}) > 0 or #(ts.explicit or {}) > 0)
    lines[#lines + 1] = scannedTalents
      and "Calibrated model inputs with scanned talents."
      or "Calibrated model inputs."
  end
  if nonEmptyStr(ev.guideSource) then
    local g = ev.guideSource
    if nonEmptyStr(ev.guideDate) then g = g .. " (" .. ev.guideDate .. ")" end
    lines[#lines + 1] = "Guide: " .. g
  end
  return lines
end

return VE
