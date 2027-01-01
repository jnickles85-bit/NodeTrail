-- MightiePack / Models / TieBreak — About-Even Tie-Break engine.
--
-- Pure-Lua, deterministic, zero live WoW API calls in combat.
-- Evaluates a tie-break payload ONCE inside core verdict classification
-- (immediately after an authority or order verdict settles on about-even),
-- before any formatter or serializer runs. No UI layer re-derives the winner.
--
-- Verdict token invariant: callers keep Touchstone's closed token "NOT_UPGRADE"
-- (isUpgrade == false, state == "neu", semantic classification about_even).
--
-- Published on pkg.Models.TieBreak and on Verdict.tieBreak (when _G.Verdict is
-- a table), and returned from the chunk.

local _, pkg = ...

local TB = {}
TB.name = "tieBreak"
TB.FLOOR = 0.0025     -- 0.25% fixed dead-heat floor
TB.FLOOR_PCT = 0.25

local EPS = 1e-6
local DPS_EPS = 1e-6
local CAL_MIN_BAND = 0.005       -- 0.5%: band must be at least A2's gain floor
local CAL_DEADHEAT_BAND = 0.008  -- 0.8%: wide dead-heat band that can flip past 0.5%

local EMDASH = "\226\128\148"    -- U+2014 —
local MINUS = "\226\136\146"     -- U+2212 −
local MIDDOT = "\194\183"        -- U+00B7 ·
local PLUSMINUS = "\194\177"     -- U+00B1 ±

local STAT_LABELS = {
  Healing = "Healing Power",
  SpellPower = "Spell Power",
  SpellDamage = "Spell Damage",
  AttackPower = "Attack Power",
  RangedAttackPower = "Ranged Attack Power",
  FeralAttackPower = "Feral AP",
  WeaponDps = "Weapon DPS",
  WandDps = "Wand DPS",
  WeaponSpeed = "Weapon Speed",
  WeaponSkill = "Weapon Skill",
  BonusArmor = "Bonus Armor",
  BlockChance = "Block Chance",
  ExpertiseRating = "Expertise Rating",
  SpellPenetration = "Spell Penetration",
  TopEndDamage = "top-end damage",
}

local SLOW_MELEE_SPECS = {
  WARRIOR = { arms = true },
  PALADIN = { ret = true },
  SHAMAN = { enhancement = true },
  ROGUE = { combat = true, assassination = true, subtlety = true },
}

local SLOW_RANGED_SPECS = {
  HUNTER = { marksmanship = true, survival = true },
}

local RANGED_SLOTS = {
  ranged = true,
  bow = true,
  gun = true,
  crossbow = true,
  wand = true,
  thrown = true,
}

local OFFHAND_SLOTS = {
  ["off hand"] = true,
  ["off hand weapon"] = true,
  offhand = true,
}

-- 6 TruthLayer-calibratable legs (short headline names per design spec).
local CALIBRATABLE_LEGS = {
  { leg = "Int->Crit",  metricId = "intCritSlope",  stat = "Intellect", patterns = { "int->crit", "intcrit" } },
  { leg = "Spirit",     metricId = "spiritSlope",   stat = "Spirit",    patterns = { "spirit" } },
  { leg = "Agi->Crit",  metricId = "agiCritSlope",  stat = "Agility",   patterns = { "agi->crit", "agicrit" } },
  { leg = "Agi->Dodge", metricId = "agiDodgeSlope", stat = "Agility",   patterns = { "agi->dodge", "agidodge" } },
  { leg = "Int->SP",    metricId = "spPerInt",      stat = "Intellect", patterns = { "int->sp", "spperint", "champion of the light" } },
  { leg = "Int->AP",    metricId = "apPerInt",      stat = "Intellect", patterns = { "int->ap", "apperint" } },
}

-- ── Pure helpers ───────────────────────────────────────────────────────────

local function isSecret(v)
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, sec = pcall(fn, v)
  return ok and sec == true
end

local function num(v)
  if isSecret(v) then return false end
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function numOr0(v)
  if num(v) then return v end
  return 0
end

local function inCombat()
  if type(pkg) == "table" and type(pkg.InCombat) == "function" then
    return pkg.InCombat()
  end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn)
  if not ok or res then return true end
  return false
end

local function verdictTable()
  local V = rawget(_G, "Verdict")
  if type(V) == "table" then return V end
  return nil
end

local function round1(x)
  if not num(x) then return 0 end
  local r
  if x < 0 then
    r = -math.floor((-x) * 10 + 0.5) / 10
  else
    r = math.floor(x * 10 + 0.5) / 10
  end
  if r == 0 then return 0 end
  return r
end

local function formatSignedPct(pct)
  local r = round1(pct)
  if r < 0 then
    return string.format("%s%.1f%%", MINUS, -r)
  end
  return string.format("+%.1f%%", r)
end

local function formatBandPct(bandPct)
  local r = math.abs(round1(bandPct))
  return string.format("%s%.1f%%", PLUSMINUS, r)
end

local function normalizeName(name, fallback)
  if type(name) == "string" and name ~= "" then return name end
  return fallback
end

local function statLabelFor(word, tier)
  if type(word) == "string" and STAT_LABELS[word] then
    return STAT_LABELS[word]
  end
  if type(tier) == "table" and type(tier.stats) == "table" and #tier.stats == 1
    and type(tier.name) == "string" and tier.name ~= ""
    and not tier.name:find("(", 1, true) then
    return tier.name
  end
  local V = verdictTable()
  if V and type(V.orderStatLabel) == "function" and type(word) == "string" then
    local ok, label = pcall(V.orderStatLabel, word)
    if ok and type(label) == "string" and label ~= "" then
      return label
    end
  end
  return type(word) == "string" and word or "stat"
end

local function ranksAsDifferent(delta)
  if not num(delta) then return false end
  local V = verdictTable()
  if V and type(V.ranksAsDifferent) == "function" then
    local ok, diff = pcall(V.ranksAsDifferent, delta)
    if ok then return diff == true and math.abs(delta) > EPS end
  end
  return math.abs(delta) > EPS
end

local function profileFor(spec)
  if type(spec) ~= "table" then return nil end
  local V = verdictTable()
  if V and type(V.profileFor) == "function" then
    local ok, prof = pcall(V.profileFor, spec)
    if ok and type(prof) == "table" then return prof end
  end
  return nil
end

local function classRoleOrder(spec)
  if type(spec) ~= "table" then return nil end
  local V = verdictTable()
  if V and type(V.classRoleOrder) == "function" then
    local ok, order = pcall(V.classRoleOrder, spec.class, spec.role)
    if ok and type(order) == "table" then return order end
  end
  return nil
end

local function weightsKeyFor(spec)
  if type(spec) ~= "table" then return nil end
  if type(spec.weightsKey) == "string" and spec.weightsKey ~= "" then
    return spec.weightsKey:lower()
  end
  local V = verdictTable()
  if V and type(V.weightsKeyFor) == "function" then
    local ok, k = pcall(V.weightsKeyFor, spec)
    if ok and type(k) == "string" and k ~= "" then return k:lower() end
  end
  return nil
end

local function specLevel(spec, totals)
  if type(spec) == "table" and num(spec.level) then return spec.level end
  if type(totals) == "table" and num(totals.level) then return totals.level end
  return nil
end

-- ── Set-tier crossing metadata ─────────────────────────────────────────────

local function setCrossingInfo(opts)
  local sp = opts.setPlan
  local postAblation = opts.postAblation == true
  local hasEffect = opts.hasEffectSetBonus == true
  if type(sp) == "table" then
    if sp.postAblation == true then postAblation = true end
    if type(sp.crossingTiers) == "table" and #sp.crossingTiers > 0 then
      postAblation = true
    end
    if type(sp.pricedTiers) == "table" and #sp.pricedTiers > 0 then
      postAblation = true
    end
    if sp.hasEffectSetBonus == true then hasEffect = true end
    if type(sp.namedTiers) == "table" and #sp.namedTiers > 0 then
      hasEffect = true
    end
  end
  return postAblation, hasEffect
end

-- ── Unmeasured legs & calibration nudge ────────────────────────────────────

local function detectUnmeasured(opts, winner, candStats, eqStats)
  local loserStats = (winner == "candidate") and eqStats or candStats
  local winnerStats = (winner == "candidate") and candStats or eqStats
  local legs, seen = {}, {}
  local function add(label)
    if type(label) ~= "string" or label == "" or seen[label] then return end
    seen[label] = true
    legs[#legs + 1] = label
  end
  if type(opts.ignored) == "table" then
    for _, word in ipairs(opts.ignored) do
      if type(word) == "string" then
        if numOr0(loserStats[word]) > numOr0(winnerStats[word]) + EPS then
          add(statLabelFor(word))
        end
      end
    end
  end
  local loserProc = (winner == "candidate") and opts.eqProc or opts.candProc
  if loserProc then
    add((type(loserProc) == "string" and loserProc ~= "") and loserProc or "proc effect")
  end
  if #legs > 0 then return true, legs end
  return false, nil
end

local function hasMeasuredTruth(totals, metricId)
  if type(totals) ~= "table" then return false end
  if type(totals.truth) == "table" then
    local v = totals.truth[metricId]
    if num(v) then
      if metricId == "spiritSlope" then
        if v >= 0 then return true end
      elseif v > 0 then
        return true
      end
    end
  end
  if metricId == "spiritSlope" then
    if num(totals.spiritSlope) and totals.spiritSlope >= 0 then return true end
    if num(totals.spiritSlopeCasting) and totals.spiritSlopeCasting >= 0 then return true end
  elseif metricId == "intCritSlope" then
    if num(totals.intCritSlope) and totals.intCritSlope > 0 then return true end
  end
  return false
end

local function bandSourceIsCalibrated(lowSrc)
  if type(lowSrc) ~= "string" or lowSrc == "" then return false end
  local negated = lowSrc:find("unmeasured", 1, true)
    or lowSrc:find("not measured", 1, true)
    or lowSrc:find("not client-measured", 1, true)
  if negated then return false end
  return lowSrc:find("measured", 1, true) ~= nil
end

local function detectCalibrationNudge(tracks, totals, winner, candStats, eqStats)
  local loserStats = (winner == "candidate") and eqStats or candStats
  local winnerStats = (winner == "candidate") and candStats or eqStats
  local legs, metricIds, seen = {}, {}, {}
  local favorsLoser = false

  for _, tr in ipairs(tracks or {}) do
    local src = tr.bandSource
    local band = tr.band
    local margin = tr.margin
    if type(src) == "string" and src ~= "" and num(band) and num(margin) then
      local lowSrc = src:lower()
      local wideEnough = band >= CAL_MIN_BAND
        and (math.abs(margin) >= TB.FLOOR or band >= CAL_DEADHEAT_BAND)
      if wideEnough and not bandSourceIsCalibrated(lowSrc) then
        for _, specLeg in ipairs(CALIBRATABLE_LEGS) do
          if not seen[specLeg.metricId] and not hasMeasuredTruth(totals, specLeg.metricId) then
            local matched = false
            for _, pat in ipairs(specLeg.patterns) do
              if lowSrc:find(pat, 1, true) then
                matched = true
                break
              end
            end
            if matched then
              seen[specLeg.metricId] = true
              legs[#legs + 1] = specLeg.leg
              metricIds[#metricIds + 1] = specLeg.metricId
              if numOr0(loserStats[specLeg.stat]) > numOr0(winnerStats[specLeg.stat]) + EPS then
                favorsLoser = true
              end
            end
          end
        end
      end
    end
  end

  if #legs == 0 then return nil end
  return {
    legs = legs,
    metricIds = metricIds,
    favorsLoser = favorsLoser,
    primaryLeg = legs[1],
  }
end

-- ── Capped stat evaluation (symmetric, combat-safe) ────────────────────────

local function isCappedTier(tier)
  return type(tier) == "table" and (
    num(tier.capPercent) or num(tier.capValue)
    or num(tier.afterPercent) or num(tier.afterValue)
  )
end

local function explicitSpecCap(word, spec, unit, hitKind)
  if type(spec) ~= "table" then return false, nil end
  if unit == "raw" then
    if word == "Defense" then
      if spec.playerDefense == false then return true, nil end
      if num(spec.playerDefense) then return true, spec.playerDefense end
    elseif word == "WeaponSkill" then
      if spec.playerWeaponSkill == false then return true, nil end
      if num(spec.playerWeaponSkill) then return true, spec.playerWeaponSkill end
    end
    return false, nil
  end
  if word == "Hit" then
    if hitKind == "spell" then
      if spec.playerSpellHitPercent == false then return true, nil end
      if num(spec.playerSpellHitPercent) then return true, spec.playerSpellHitPercent end
    end
    if spec.playerHitPercent == false then return true, nil end
    if num(spec.playerHitPercent) then return true, spec.playerHitPercent end
  elseif word == "Expertise" then
    if spec.playerExpertisePercent == false then return true, nil end
    if num(spec.playerExpertisePercent) then return true, spec.playerExpertisePercent end
  end
  return false, nil
end

local function readCurrentCap(word, spec, unit, hitKind)
  local hasExplicit, explicitVal = explicitSpecCap(word, spec, unit, hitKind)
  if hasExplicit then return explicitVal end
  if inCombat() then return nil end
  local V = verdictTable()
  if not V then return nil end
  if word == "Hit" and unit ~= "raw" then
    if type(V.currentCapPercent) == "function" then
      local ok, cur = pcall(V.currentCapPercent, "Hit", spec, hitKind)
      if ok and num(cur) then return cur end
    end
  elseif type(V.currentCapValue) == "function" then
    local ok, cur = pcall(V.currentCapValue, word, spec, unit)
    if ok and num(cur) then return cur end
  end
  return nil
end

local function localClampedWindowDelta(candRating, wornRating, current, cap, after, scale, unit)
  local candVal, wornVal
  local scaleUnknown = false
  if unit == "raw" then
    candVal = numOr0(candRating)
    wornVal = numOr0(wornRating)
  else
    local s = tonumber(scale)
    if not num(s) or s == 0 then
      candVal = numOr0(candRating)
      wornVal = numOr0(wornRating)
      scaleUnknown = true
    else
      candVal = numOr0(candRating) / s
      wornVal = numOr0(wornRating) / s
    end
  end
  if scaleUnknown or not num(current) then
    return candVal - wornVal, "unknown"
  end
  local lo = num(after) and after or 0
  local hi = num(cap) and cap or math.huge
  local function eff(x)
    if x > hi then return hi end
    if x < lo then return lo end
    return x
  end
  local wornTotal = current
  local candTotal = current - wornVal + candVal
  local status = "below"
  if num(cap) and current >= cap and eff(candTotal) >= cap and eff(wornTotal) >= cap then
    status = "at"
  end
  return eff(candTotal) - eff(wornTotal), status
end

local function evalCappedTier(tier, candStats, eqStats, spec)
  local word = tier.stats[1]
  local unit = (tier.capUnit == "raw") and "raw" or "percent"
  local cap = (unit == "raw") and tier.capValue or tier.capPercent
  local after = (unit == "raw") and tier.afterValue or tier.afterPercent
  local candStat, wornStat = candStats[word], eqStats[word]
  local scale = tonumber(tier.ratingPerPercent)
  if not num(scale) or scale == 0 then
    scale = (tier.valueUnit == "percent") and 1 or nil
  end

  if word == "Expertise" then
    local candUnit = (candStats.Expertise ~= nil) and "percent"
      or ((candStats.ExpertiseRating ~= nil) and "rating" or nil)
    local wornUnit = (eqStats.Expertise ~= nil) and "percent"
      or ((eqStats.ExpertiseRating ~= nil) and "rating" or nil)
    if candUnit and wornUnit and candUnit ~= wornUnit then
      return 0, "mixed", word
    elseif candUnit == "rating" or wornUnit == "rating" then
      candStat = candStats.ExpertiseRating
      wornStat = eqStats.ExpertiseRating
      scale = nil
    elseif not num(scale) or scale == 0 then
      scale = 1
    end
  end

  local current = readCurrentCap(word, spec, unit, tier.hitKind)

  -- When Expertise is evaluated in unscaled rating units and the player is
  -- already at/above the cap, do not break ties on unscaled ExpertiseRating.
  if word == "Expertise" and scale == nil and unit ~= "raw"
    and num(current) and num(cap) and current >= cap then
    return 0, "at", word
  end

  -- Symmetric cap skip when player is at/above cap and both items individually
  -- meet or exceed the cap (handles same-spec flips cleanly as well).
  if num(current) and num(cap) and current >= cap and (after == nil or after == 0) then
    local candVal, wornVal
    if unit == "raw" then
      candVal = numOr0(candStat)
      wornVal = numOr0(wornStat)
    elseif num(scale) and scale ~= 0 then
      candVal = numOr0(candStat) / scale
      wornVal = numOr0(wornStat) / scale
    end
    if num(candVal) and num(wornVal) and candVal >= cap and wornVal >= cap then
      return 0, "at", word
    end
  end

  local V = verdictTable()
  local delta, status
  if V and type(V.clampedWindowDelta) == "function" then
    local ok, d, st = pcall(V.clampedWindowDelta, candStat, wornStat, current, cap, after, scale, unit)
    if ok and num(d) then
      delta, status = d, st
    end
  end
  if delta == nil then
    delta, status = localClampedWindowDelta(candStat, wornStat, current, cap, after, scale, unit)
  end
  return delta, status, word
end

-- ── Weapon base-metric check ───────────────────────────────────────────────

local function isBundleComparison(weaponMeta, opts)
  if type(opts) == "table" and (opts.isBundle == true or opts.crossConfig == true) then
    return true
  end
  if type(weaponMeta) ~= "table" then return false end
  if weaponMeta.isBundle == true or weaponMeta.crossConfig == true then return true end
  if weaponMeta.candConfig ~= nil and weaponMeta.wornConfig ~= nil
    and weaponMeta.candConfig ~= weaponMeta.wornConfig then
    return true
  end
  return false
end

local function isSlowTopEndSpec(spec, slotWord, weaponMeta, opts)
  if type(spec) ~= "table" or isBundleComparison(weaponMeta, opts) then return false end
  local slot = (type(slotWord) == "string") and slotWord:lower() or ""
  if OFFHAND_SLOTS[slot] then return false end
  if type(weaponMeta) == "table" and weaponMeta.isOffHand == true then return false end

  local class = type(spec.class) == "string" and spec.class:upper() or nil
  local key = weightsKeyFor(spec)
  if not class or not key then return false end

  if RANGED_SLOTS[slot] then
    local r = SLOW_RANGED_SPECS[class]
    return type(r) == "table" and r[key] == true
  end
  local m = SLOW_MELEE_SPECS[class]
  return type(m) == "table" and m[key] == true
end

local function extractWeaponDps(wn, stats, slotWord)
  if type(wn) == "table" then
    if num(wn.dps) then return wn.dps end
    if num(wn.minDamage) and num(wn.maxDamage) and num(wn.speed) and wn.speed > 0 then
      return ((wn.minDamage + wn.maxDamage) / 2) / wn.speed
    end
  end
  if type(stats) == "table" then
    local slot = (type(slotWord) == "string") and slotWord:lower() or ""
    if slot == "wand" and num(stats.WandDps) then return stats.WandDps end
    if num(stats.WeaponDps) then return stats.WeaponDps end
    if num(stats.WandDps) then return stats.WandDps end
  end
  return nil
end

local function evalWeaponMetric(opts, candStats, eqStats)
  local wnums = type(opts.weaponNumbers) == "table" and opts.weaponNumbers or {}
  local wnCand = type(wnums.cand) == "table" and wnums.cand or nil
  local wnWorn = type(wnums.worn) == "table" and wnums.worn or nil
  local candDps = extractWeaponDps(wnCand, candStats, opts.slotWord)
  local wornDps = extractWeaponDps(wnWorn, eqStats, opts.slotWord)

  if num(candDps) and num(wornDps) then
    local diff = candDps - wornDps
    if math.abs(diff) > DPS_EPS then
      local winner = (diff > 0) and "candidate" or "worn"
      return winner, "WeaponDps", "Weapon DPS", diff,
        { rung = "weapon_metric", status = "decided", winner = winner, note = "higher Weapon DPS" }
    end
  elseif not num(candDps) and not num(wornDps) then
    return nil, nil, nil, nil,
      { rung = "weapon_metric", status = "skipped", winner = nil, note = "no weapon DPS available" }
  else
    return nil, nil, nil, nil,
      { rung = "weapon_metric", status = "skipped", winner = nil, note = "weapon DPS missing on one side" }
  end

  if isSlowTopEndSpec(opts.spec, opts.slotWord, opts.weaponMeta, opts) then
    local candMax = wnCand and wnCand.maxDamage or nil
    local wornMax = wnWorn and wnWorn.maxDamage or nil
    if num(candMax) and num(wornMax) then
      local diff = candMax - wornMax
      if math.abs(diff) > EPS then
        local winner = (diff > 0) and "candidate" or "worn"
        return winner, "TopEndDamage", "top-end damage", diff,
          { rung = "weapon_metric", status = "decided", winner = winner, note = "higher top-end damage" }
      end
      return nil, nil, nil, nil,
        { rung = "weapon_metric", status = "tied", winner = nil, note = "Weapon DPS and top-end damage tied" }
    end
  end

  local note = isBundleComparison(opts.weaponMeta, opts)
    and "combined bundle DPS tied"
    or "Weapon DPS tied"
  return nil, nil, nil, nil,
    { rung = "weapon_metric", status = "tied", winner = nil, note = note }
end

-- ── Payload builder ────────────────────────────────────────────────────────

local function buildPayload(opts, winner, rung, symmetric, basis, rungsEvaluated, candStats, eqStats, calTracks)
  local candName = normalizeName(opts.candName, "candidate")
  local wornName = normalizeName(opts.wornName, "equipped item")
  local winnerItem = (winner == "candidate") and candName or wornName
  local loserItem = (winner == "candidate") and wornName or candName
  local measuredOnly, unmeasuredLegs = detectUnmeasured(opts, winner, candStats, eqStats)
  basis.measuredOnly = measuredOnly
  basis.unmeasuredLegs = unmeasuredLegs
  basis.floorPct = TB.FLOOR_PCT
  local calNudge = calTracks and detectCalibrationNudge(calTracks, opts.totals, winner, candStats, eqStats) or nil
  return {
    winner = winner,
    winnerItem = winnerItem,
    loserItem = loserItem,
    rung = rung,
    symmetric = symmetric,
    basis = basis,
    calibrationNudge = calNudge,
    rungsEvaluated = rungsEvaluated,
  }
end

local function withPostAblation(note, postAblation)
  if postAblation then return note .. " (post-ablation)" end
  return note
end

-- ── Single-track modeled ladder ────────────────────────────────────────────

local function evalSinglePriorityStat(candStats, eqStats, spec, totals, isWeapon, postAblation)
  local profile = profileFor(spec)
  local tiers = nil
  if type(profile) == "table" and type(profile.tiers) == "table" and #profile.tiers > 0 then
    tiers = profile.tiers
  else
    local order = classRoleOrder(spec)
    if type(order) == "table" and #order > 0 then
      tiers = {}
      for i, word in ipairs(order) do
        tiers[i] = { name = statLabelFor(word), stats = { word } }
      end
    end
  end

  if not tiers then
    return nil, nil, nil, nil, nil,
      { rung = "priority_stat", status = "skipped", winner = nil, note = "no priority order available" }
  end

  local level = specLevel(spec, totals)
  local skippedCapped = {}

  for tierIdx, tier in ipairs(tiers) do
    if type(tier) == "table" and type(tier.stats) == "table" then
      local skipLeveling = tier.levelingOnly and num(level) and level >= 60
      local skipWeaponSpecial = tier.special == "dps_then_speed"
      if not skipLeveling and not skipWeaponSpecial then
        if isCappedTier(tier) then
          local w = tier.stats[1]
          if w ~= "Stamina" and not (isWeapon and (w == "WeaponDps" or w == "WeaponSpeed")) then
            local delta, status, usedWord = evalCappedTier(tier, candStats, eqStats, spec)
            if status == "mixed" then
              skippedCapped[#skippedCapped + 1] = statLabelFor(usedWord, tier) .. " (mixed units)"
            elseif status == "at" or not ranksAsDifferent(delta) then
              if status == "at" then
                skippedCapped[#skippedCapped + 1] = statLabelFor(usedWord, tier) .. " capped"
              end
            else
              local winner = (delta > 0) and "candidate" or "worn"
              local label = statLabelFor(usedWord, tier)
              local note = withPostAblation(label .. " (priority #" .. tierIdx .. ")", postAblation)
              return winner, usedWord, label, tierIdx, delta,
                { rung = "priority_stat", status = "decided", winner = winner, note = note }
            end
          end
        else
          for _, w in ipairs(tier.stats) do
            if w ~= "Stamina" and not (isWeapon and (w == "WeaponDps" or w == "WeaponSpeed")) then
              local delta = numOr0(candStats[w]) - numOr0(eqStats[w])
              if ranksAsDifferent(delta) then
                local winner = (delta > 0) and "candidate" or "worn"
                local label = statLabelFor(w, tier)
                local note = withPostAblation(label .. " (priority #" .. tierIdx .. ")", postAblation)
                return winner, w, label, tierIdx, delta,
                  { rung = "priority_stat", status = "decided", winner = winner, note = note }
              end
            end
          end
        end
      end
    end
  end

  local note = "all uncapped priority stats tied"
  if #skippedCapped > 0 then
    note = table.concat(skippedCapped, ", ") .. "; remaining priority stats tied"
  end
  return nil, nil, nil, nil, nil,
    { rung = "priority_stat", status = "tied", winner = nil, note = withPostAblation(note, postAblation) }
end

function TB.resolveSingleTrack(opts)
  opts = type(opts) == "table" and opts or {}
  local candStats = type(opts.candStats) == "table" and opts.candStats or {}
  local eqStats = type(opts.eqStats) == "table" and opts.eqStats or {}
  local margin = num(opts.margin) and opts.margin or 0
  local band = num(opts.band) and math.abs(opts.band) or 0
  local axisLabel = normalizeName(opts.axisLabel, "throughput")
  local postAblation, hasEffectSetBonus = setCrossingInfo(opts)
  local calTracks = { { margin = margin, band = band, bandSource = opts.bandSource } }

  local basis = {
    deltaPct = round1(margin * 100),
    bandPct = round1(band * 100),
    postAblation = postAblation,
    axisLabel = axisLabel,
  }
  local rungs = {}

  -- Rung 1: modeled_lean (|delta| >= 0.25%)
  if math.abs(margin) >= TB.FLOOR then
    local winner = (margin > 0) and "candidate" or "worn"
    rungs[#rungs + 1] = {
      rung = "modeled_lean",
      status = "decided",
      winner = winner,
      note = withPostAblation(axisLabel .. " " .. formatSignedPct(margin * 100), postAblation),
    }
    return buildPayload(opts, winner, "modeled_lean", true, basis, rungs, candStats, eqStats, calTracks)
  end

  rungs[#rungs + 1] = {
    rung = "modeled_lean",
    status = "tied",
    winner = nil,
    note = withPostAblation("|delta| < 0.25%", postAblation),
  }

  -- Dead-heat rung 2a: weapon_metric (modeled weapons only)
  if opts.isWeapon == true then
    local wWinner, wWord, wLabel, wDelta, wEntry = evalWeaponMetric(opts, candStats, eqStats)
    rungs[#rungs + 1] = wEntry
    if wWinner ~= nil then
      basis.statWord = wWord
      basis.statLabel = wLabel
      basis.deltaStat = wDelta
      return buildPayload(opts, wWinner, "weapon_metric", true, basis, rungs, candStats, eqStats, calTracks)
    end
  end

  -- Dead-heat rung 2b: priority_stat (skipped if proc/effect set bonus crossed)
  if hasEffectSetBonus then
    rungs[#rungs + 1] = {
      rung = "priority_stat",
      status = "skipped",
      winner = nil,
      note = withPostAblation("effect/proc set bonus crossed", postAblation),
    }
  else
    local pWinner, pWord, pLabel, pRank, pDelta, pEntry =
      evalSinglePriorityStat(candStats, eqStats, opts.spec, opts.totals, opts.isWeapon == true, postAblation)
    rungs[#rungs + 1] = pEntry
    if pWinner ~= nil then
      basis.statWord = pWord
      basis.statLabel = pLabel
      basis.priorityRank = pRank
      basis.deltaStat = pDelta
      return buildPayload(opts, pWinner, "priority_stat", true, basis, rungs, candStats, eqStats, calTracks)
    end
  end

  -- Dead-heat rung 3: stamina (global, all levels)
  local dSta = numOr0(candStats.Stamina) - numOr0(eqStats.Stamina)
  if ranksAsDifferent(dSta) then
    local winner = (dSta > 0) and "candidate" or "worn"
    basis.statWord = "Stamina"
    basis.statLabel = "Stamina"
    basis.deltaStat = dSta
    rungs[#rungs + 1] = {
      rung = "stamina",
      status = "decided",
      winner = winner,
      note = "higher Stamina",
    }
    return buildPayload(opts, winner, "stamina", true, basis, rungs, candStats, eqStats, calTracks)
  end
  rungs[#rungs + 1] = { rung = "stamina", status = "tied", winner = nil, note = "Stamina tied" }

  -- Dead-heat rung 4: incumbent (ONLY rung with symmetric == false)
  rungs[#rungs + 1] = { rung = "incumbent", status = "decided", winner = "worn", note = "incumbent kept" }
  return buildPayload(opts, "worn", "incumbent", false, basis, rungs, candStats, eqStats, calTracks)
end

-- ── Tank dual-track ladder ─────────────────────────────────────────────────

local function normalizeTankPosture(posture)
  if type(posture) ~= "string" then return "balanced" end
  local p = posture:lower()
  if p == "threat" or p == "threat-first" or p == "threat_first" or p == "t-first" then
    return "threat-first"
  end
  if p == "survival" or p == "survival-first" or p == "survival_first" or p == "s-first" then
    return "survival-first"
  end
  return "balanced"
end

local function findProfileTierForWord(spec, word)
  local profile = profileFor(spec)
  if type(profile) ~= "table" or type(profile.tiers) ~= "table" then return nil end
  for _, tier in ipairs(profile.tiers) do
    if type(tier) == "table" and isCappedTier(tier)
      and type(tier.stats) == "table" and tier.stats[1] == word then
      return tier
    end
  end
  return nil
end

local function evalTankStatWord(word, candStats, eqStats, spec)
  if word == "Armor" then
    local dArm = (numOr0(candStats.Armor) + numOr0(candStats.BonusArmor))
      - (numOr0(eqStats.Armor) + numOr0(eqStats.BonusArmor))
    if ranksAsDifferent(dArm) then
      return (dArm > 0) and "candidate" or "worn", dArm, "below"
    end
    return nil, 0, "tied"
  end

  if word == "SpellPower" then
    local dSP = (numOr0(candStats.SpellPower) + numOr0(candStats.SpellDamage) + numOr0(candStats.HolyPower))
      - (numOr0(eqStats.SpellPower) + numOr0(eqStats.SpellDamage) + numOr0(eqStats.HolyPower))
    if ranksAsDifferent(dSP) then
      return (dSP > 0) and "candidate" or "worn", dSP, "below"
    end
    return nil, 0, "tied"
  end

  if word == "Defense" or word == "Hit" or word == "Expertise" then
    local tier = findProfileTierForWord(spec, word)
    if tier then
      local delta, status = evalCappedTier(tier, candStats, eqStats, spec)
      if status == "mixed" or status == "at" or not ranksAsDifferent(delta) then
        return nil, 0, status
      end
      return (delta > 0) and "candidate" or "worn", delta, status
    end
  end

  local delta = numOr0(candStats[word]) - numOr0(eqStats[word])
  if ranksAsDifferent(delta) then
    return (delta > 0) and "candidate" or "worn", delta, "below"
  end
  return nil, 0, "tied"
end

local function tankPostureStats(posture, spec)
  if posture == "threat-first" then
    local class = type(spec) == "table" and type(spec.class) == "string" and spec.class:upper() or nil
    if class == "PALADIN" then
      return { "Hit", "Expertise", "SpellPower" }
    end
    return { "Hit", "Expertise", "Strength", "Agility", "Crit", "AttackPower" }
  end
  return { "Defense", "Armor", "Stamina" }
end

function TB.resolveTank(opts)
  opts = type(opts) == "table" and opts or {}
  local candStats = type(opts.candStats) == "table" and opts.candStats or {}
  local eqStats = type(opts.eqStats) == "table" and opts.eqStats or {}
  local posture = normalizeTankPosture(opts.posture)
  local sMargin = num(opts.sMargin) and opts.sMargin or 0
  local sBand = num(opts.sBand) and math.abs(opts.sBand) or 0
  local tMargin = num(opts.tMargin) and opts.tMargin or 0
  local tBand = num(opts.tBand) and math.abs(opts.tBand) or 0
  local postAblation, hasEffectSetBonus = setCrossingInfo(opts)

  local primary, secondary
  if posture == "threat-first" then
    primary = { axis = "threat", margin = tMargin, band = tBand, bandSource = opts.tBandSource }
    secondary = { axis = "survival", margin = sMargin, band = sBand, bandSource = opts.sBandSource }
  else
    primary = { axis = "survival", margin = sMargin, band = sBand, bandSource = opts.sBandSource }
    secondary = { axis = "threat", margin = tMargin, band = tBand, bandSource = opts.tBandSource }
  end

  local calTracks = { primary, secondary }
  local basis = {
    deltaPct = round1(primary.margin * 100),
    bandPct = round1(primary.band * 100),
    postAblation = postAblation,
    axisLabel = primary.axis,
    secondaryDeltaPct = round1(secondary.margin * 100),
    secondaryBandPct = round1(secondary.band * 100),
    secondaryAxisLabel = secondary.axis,
  }
  local rungs = {}

  -- Rung 1: primary-track modeled_lean
  if math.abs(primary.margin) >= TB.FLOOR then
    local winner = (primary.margin > 0) and "candidate" or "worn"
    rungs[#rungs + 1] = {
      rung = "modeled_lean",
      status = "decided",
      winner = winner,
      note = withPostAblation(primary.axis .. " " .. formatSignedPct(primary.margin * 100), postAblation),
    }
    return buildPayload(opts, winner, "modeled_lean", true, basis, rungs, candStats, eqStats, calTracks)
  end
  rungs[#rungs + 1] = {
    rung = "modeled_lean",
    status = "tied",
    winner = nil,
    note = withPostAblation("|" .. primary.axis .. "| < 0.25%", postAblation),
  }

  -- Rung 2: secondary-track off_track_lean
  if math.abs(secondary.margin) >= TB.FLOOR then
    local winner = (secondary.margin > 0) and "candidate" or "worn"
    rungs[#rungs + 1] = {
      rung = "off_track_lean",
      status = "decided",
      winner = winner,
      note = withPostAblation(secondary.axis .. " " .. formatSignedPct(secondary.margin * 100), postAblation),
    }
    return buildPayload(opts, winner, "off_track_lean", true, basis, rungs, candStats, eqStats, calTracks)
  end
  rungs[#rungs + 1] = {
    rung = "off_track_lean",
    status = "tied",
    winner = nil,
    note = withPostAblation("|" .. secondary.axis .. "| < 0.25%", postAblation),
  }

  -- Rung 3: posture-aware dead-heat stat (skipped if proc/effect set bonus crossed)
  if hasEffectSetBonus then
    rungs[#rungs + 1] = {
      rung = "priority_stat",
      status = "skipped",
      winner = nil,
      note = withPostAblation("effect/proc set bonus crossed", postAblation),
    }
    local dSta = numOr0(candStats.Stamina) - numOr0(eqStats.Stamina)
    if ranksAsDifferent(dSta) then
      local winner = (dSta > 0) and "candidate" or "worn"
      basis.statWord = "Stamina"
      basis.statLabel = "Stamina"
      basis.deltaStat = dSta
      rungs[#rungs + 1] = { rung = "stamina", status = "decided", winner = winner, note = "higher Stamina" }
      return buildPayload(opts, winner, "stamina", true, basis, rungs, candStats, eqStats, calTracks)
    end
    rungs[#rungs + 1] = { rung = "stamina", status = "tied", winner = nil, note = "Stamina tied" }
  else
    local stats = tankPostureStats(posture, opts.spec)
    local skippedCapped = {}
    for _, word in ipairs(stats) do
      local w, delta, status = evalTankStatWord(word, candStats, eqStats, opts.spec)
      if status == "at" then
        skippedCapped[#skippedCapped + 1] = statLabelFor(word) .. " capped"
      elseif status == "mixed" then
        skippedCapped[#skippedCapped + 1] = statLabelFor(word) .. " (mixed units)"
      elseif w ~= nil then
        local label = statLabelFor(word)
        basis.statWord = word
        basis.statLabel = label
        basis.deltaStat = delta
        rungs[#rungs + 1] = {
          rung = "priority_stat",
          status = "decided",
          winner = w,
          note = withPostAblation(label, postAblation),
        }
        return buildPayload(opts, w, "priority_stat", true, basis, rungs, candStats, eqStats, calTracks)
      end
    end
    local note = "posture dead-heat stats tied"
    if #skippedCapped > 0 then
      note = table.concat(skippedCapped, ", ") .. "; remaining posture stats tied"
    end
    rungs[#rungs + 1] = {
      rung = "priority_stat",
      status = "tied",
      winner = nil,
      note = withPostAblation(note, postAblation),
    }
  end

  -- Rung 4: incumbent (symmetric == false)
  rungs[#rungs + 1] = { rung = "incumbent", status = "decided", winner = "worn", note = "incumbent kept" }
  return buildPayload(opts, "worn", "incumbent", false, basis, rungs, candStats, eqStats, calTracks)
end

-- ── Order-path tie (Stamina -> Incumbent only) ─────────────────────────────

function TB.resolveOrderTie(candStats, eqStats, candName, wornName)
  local cs = type(candStats) == "table" and candStats or {}
  local es = type(eqStats) == "table" and eqStats or {}
  local opts = { candName = candName, wornName = wornName }
  local dSta = numOr0(cs.Stamina) - numOr0(es.Stamina)
  if ranksAsDifferent(dSta) then
    local winner = (dSta > 0) and "candidate" or "worn"
    local basis = {
      postAblation = false,
      axisLabel = "order",
      statWord = "Stamina",
      statLabel = "Stamina",
      deltaStat = dSta,
    }
    local rungs = {
      { rung = "stamina", status = "decided", winner = winner, note = "higher Stamina" },
    }
    return "tiebreak_stamina", buildPayload(opts, winner, "stamina", true, basis, rungs, cs, es, nil)
  end

  local basis = {
    postAblation = false,
    axisLabel = "order",
  }
  local rungs = {
    { rung = "stamina", status = "tied", winner = nil, note = "Stamina tied" },
    { rung = "incumbent", status = "decided", winner = "worn", note = "incumbent kept" },
  }
  return "tiebreak_incumbent", buildPayload(opts, "worn", "incumbent", false, basis, rungs, cs, es, nil)
end

-- ── Display formatters ─────────────────────────────────────────────────────

function TB.formatCalibrationTail(tb)
  if type(tb) ~= "table" or type(tb.calibrationNudge) ~= "table" then return "" end
  local leg = tb.calibrationNudge.primaryLeg
  if type(leg) ~= "string" or leg == "" then return "" end
  return " " .. MIDDOT .. " Calibrate " .. leg .. " to confirm"
end

function TB.formatHeadline(tb, opts)
  if type(tb) ~= "table" then return nil end
  opts = type(opts) == "table" and opts or {}
  local w = normalizeName(tb.winnerItem, (tb.winner == "candidate") and "candidate" or "equipped item")
  local action = (tb.winner == "candidate") and ("lean: " .. w) or ("keep " .. w)
  if opts.compact == true then
    return "About even " .. EMDASH .. " " .. action
  end

  local b = type(tb.basis) == "table" and tb.basis or {}
  local metrics = nil
  if num(b.deltaPct) and num(b.bandPct) then
    local axis = normalizeName(b.axisLabel, "throughput")
    metrics = axis .. " " .. formatSignedPct(b.deltaPct)
      .. " " .. MIDDOT .. " band " .. formatBandPct(b.bandPct)
    if num(b.secondaryDeltaPct) and type(b.secondaryAxisLabel) == "string" and b.secondaryAxisLabel ~= "" then
      metrics = metrics .. " " .. MIDDOT .. " " .. b.secondaryAxisLabel .. " " .. formatSignedPct(b.secondaryDeltaPct)
    end
  end

  local tail = TB.formatCalibrationTail(tb)
  local body = metrics and (action .. " (" .. metrics .. ")" .. tail) or (action .. tail)
  if opts.omitPrefix == true then
    return body
  end
  return "About even " .. EMDASH .. " " .. body
end

function TB.formatDetailLine(tb)
  if type(tb) ~= "table" or tb.rung == "modeled_lean" then return nil end
  local w = normalizeName(tb.winnerItem, (tb.winner == "candidate") and "candidate" or "equipped item")
  local b = type(tb.basis) == "table" and tb.basis or {}
  if tb.rung == "priority_stat" then
    local label = normalizeName(b.statLabel, statLabelFor(b.statWord))
    if num(b.priorityRank) then
      return "tie-break: " .. w .. " (wins on " .. label .. ", priority #" .. b.priorityRank .. ")"
    end
    return "tie-break: " .. w .. " (wins on " .. label .. ")"
  elseif tb.rung == "stamina" then
    return "tie-break: " .. w .. " (wins on Stamina)"
  elseif tb.rung == "weapon_metric" then
    if b.statWord == "TopEndDamage" then
      return "tie-break: " .. w .. " (wins on top-end damage)"
    end
    return "tie-break: " .. w .. " (wins on Weapon DPS)"
  elseif tb.rung == "off_track_lean" then
    local sec = normalizeName(b.secondaryAxisLabel, "secondary")
    return "tie-break: " .. w .. " (wins on " .. sec .. " lean)"
  elseif tb.rung == "incumbent" then
    return "tie-break: " .. w .. " (incumbent kept)"
  end
  return nil
end

function TB.formatCaveat(tb)
  if type(tb) ~= "table" or type(tb.basis) ~= "table" then return nil end
  local legs = tb.basis.unmeasuredLegs
  if tb.basis.measuredOnly and type(legs) == "table" and #legs > 0 then
    local loser = normalizeName(tb.loserItem, "other item")
    return "measured stats only " .. EMDASH .. " " .. loser .. " has unmeasured " .. table.concat(legs, ", ")
  end
  return nil
end

-- ── Publication ────────────────────────────────────────────────────────────

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.Models.TieBreak = TB
end

do
  local V = rawget(_G, "Verdict")
  if type(V) == "table" then V.tieBreak = TB end
end

return TB
