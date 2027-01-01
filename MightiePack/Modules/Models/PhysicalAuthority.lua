-- MightiePack / Models / PhysicalAuthority — verdict core S3: the Physical authority.
--
-- WHAT IT IS. The approved design (`2026-12-17-s3-physical-authority-design.md`,
-- card t_ea2b3162) gives the Physical model the verdict for the 11 physical
-- DPS profiles it already prices (WARRIOR arms/fury, PALADIN ret, SHAMAN
-- enhancement, DRUID feral_cat, ROGUE assassination/combat/subtlety, HUNTER
-- beast_mastery/marksmanship/survival). For a pair in scope (below) the answer
-- is no longer the priority ladder: it is the physical model's own marginal
-- throughput margin (`P.judge(..., PHYSICAL_MODE)`), priced with A2 — a gain
-- needs more than max(band, 0.5%), a loss is decisive below -band, else about
-- even. The band is `P.judge`'s own perturbation band, per pair and per
-- context: no new constant, no second axis, no posture. `P.judge`'s own `state`
-- (a symmetric 1% floor) is RECORDED as `judgeState` and never read for the
-- verdict — the gate recomputes the state from the numbers, as the Tank,
-- Healer and Caster authorities do.
--
-- SCOPE — `owns(spec, slotWord)` (design D1 / §3): a string, non-weapon slot
-- word + `Verdict.LEGACY_ORDER_DECIDES` false + `Physical.applies(spec)` true
-- (the model's own profile gate: class + weightsKey resolves to one of the 11
-- profiles). Weapons (`main hand`, `ranged`) are out by slot; `off hand` is in
-- scope (a shield / holdable; an off-hand WEAPON row goes through compareWeapon
-- and never reaches evaluate). Every other spec (the tank, healer and caster
-- profiles), every other class, a nil/non-string slot word and a physical spec
-- whose weights key does not resolve to a profile keep today's ladder and
-- legacy seams byte-for-byte.
--
-- WORDS — three classes, one rule: PRICED (the 6 generic words Strength,
-- Agility, AttackPower, Crit, Hit, Haste + the profile's own physical words:
-- Expertise for the 8 melee profiles, RangedAttackPower for the 3 hunters,
-- FeralAttackPower for feral_cat) > UNMEASURED (the closed 44-word list in
-- `Physical.UNMEASURED_ORDER`, ignored by the margin and NAMED on the verdict
-- line) > REFUSED (the 5 weapon words and any unknown word). S5's
-- ignore-and-name carried over with the same `unmeasured` mode flag, passed
-- through ONE table (`PHYSICAL_MODE`). A profile-conditional word on the other
-- profiles is unmeasured-named (F6). The ignored words are named at the END of
-- the clause inside the stored reason:
--   " (Intellect, Stamina, Armor not measured for physical DPS)"
-- so the tooltip, the Upgrades row, the fold alt line and `/up diag` all carry
-- the tail with zero UI edits. There is ONE axis, so no second-axis honesty
-- filter (S5's `dropThreatPriced`) has a physical counterpart.
--
-- CLAUSES (S4 grammar, two tokens only, never TRADE_OFF):
--   UPGRADE      "Upgrade — physical DPS <pct>"
--   net loss     "Not an upgrade — net loss (physical DPS <pct>)"
--   about even   "Not an upgrade — about even (physical DPS <pct> · band ±<band>)"
--   + the ignored tail, always last. The band rides the about-even clause only.
--
-- FALLBACK — if the model refuses, the ladder answers. `decide` returns
-- `nil, nil, nil, fallback` and Verdict.evaluate runs its own cascade
-- unchanged (the three legacy physical seams are suppressed for this scope so
-- a fallback pair is never re-judged by the 4-arg Physical judge). For a
-- refused WORD (`moves_unpriced`: a weapon word or an unknown word) Verdict.lua
-- appends the A3 sentence
--   " — judged by priority — <label> not measured for physical DPS"
-- to the ladder's reason; structural refusals take the ladder with no
-- sentence. The cause always rides in `d.physicalFallback`; `d.physicalAuthority`
-- is absent on a fallback.
--
-- DATA HONESTY (A5) — every constant in the model is declared, nothing is
-- measured on live characters: `Physical.STAMP` rides `d.physicalAuthority.stamp`.
-- `withPhysicalTotals` reuses `Physical._cachedPhysical` or takes ONE
-- `Physical.ReadTotals(spec)` per epoch, and injects `physical = {}` when no
-- snapshot exists so the model's own `incomplete_totals` refusal applies (the
-- live `_totals()` carries no physical table; combat with no snapshot goes to
-- the ladder, silent — F10).
--
-- Published as `Verdict.physicalAuthority` (read at CALL time by
-- Verdict.evaluate, so a spec can set `Verdict.physicalAuthority = nil` for a
-- control run) and on `pkg.Models.PhysicalAuthority`.

local _, pkg = ...

local PA = {}
PA.name = "physicalAuthority"
PA.AXIS = "physicalDps"
-- A2 gain floor (the approved verdict-core rule, same value as Threat.FLOOR /
-- HealerAuthority.FLOOR / CasterAuthority.FLOOR): an Upgrade needs more than
-- max(band, 0.5%). No floor on losses.
PA.FLOOR = 0.005
local DOMINANCE_EPS = 1e-6

-- A7(d) Phase 0 + Phase 1A + Phase 1B + Phase 2 + Phase 3 + Phase 4:
--   * "off hand weapon": Hunter profiles (prof.ranged == true) as stat sticks,
--     OR dual-wield melee profiles (prof.canDW == true) as modeled OH weapons.
--   * "ranged": ONLY Hunter profiles (prof.ranged == true), Phase 1A modeled weapon.
--   * "thrown": Warrior (arms/fury) and Rogue profiles as slot-18 stat sticks.
--   * "bow", "gun", "crossbow": Hunter profiles as modeled ranged weapons, OR
--     Warrior (arms/fury) and Rogue profiles as slot-18 stat sticks.
--   * "main hand", "one-hand", "two-hand": Hunter stat-stick OR modeled melee/cat
--     (prof.weapon1A == true, including Ret Paladin in Phase 1B).
local PHASE1A_MELEE_WEAPON_SLOTS = {
  ["main hand"] = true, ["one-hand"] = true, ["two-hand"] = true,
}
local HUNTER_STAT_STICK_SLOTS = {
  ["main hand"] = true, ["one-hand"] = true, ["two-hand"] = true, ["off hand weapon"] = true,
}
local HUNTER_MODELED_RANGED_SLOTS = {
  ranged = true, bow = true, gun = true, crossbow = true,
}
local RANGED_STAT_STICK_SLOTS = {
  thrown = true, bow = true, gun = true, crossbow = true,
}
local RANGED_STAT_STICK_PROFILES = {
  arms = true, fury = true,
  rogue_assassination = true, rogue_combat = true, rogue_subtlety = true,
  hunter_survival = true,
}
local RELIC_CLASSES = { PALADIN = true, DRUID = true, SHAMAN = true }

local function num(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function verdictTable()
  local V = rawget(_G, "Verdict")
  if type(V) == "table" then return V end
  return nil
end

-- The model module (needs only `applies` / `profileFor` for owns and
-- weightsFor; the judge-bearing view is physicalModel below, so a stubbed
-- `judge = nil` reaches the `no_model` fallback).
local function physicalModule()
  local Models = type(pkg) == "table" and pkg.Models or nil
  local P = type(Models) == "table" and Models.Physical or nil
  if type(P) ~= "table" then return nil end
  return P
end

local function physicalModel()
  local P = physicalModule()
  if P == nil or type(P.judge) ~= "function" then return nil end
  return P
end

local function tieBreakModel()
  local Models = type(pkg) == "table" and pkg.Models or nil
  local TB = type(Models) == "table" and Models.TieBreak or nil
  if type(TB) == "table" then return TB end
  local V = verdictTable()
  if V ~= nil and type(V.tieBreak) == "table" then return V.tieBreak end
  return nil
end

-- The physical profile the spec resolves to (the model's own resolution): the
-- profile table and its weights key, or nil.
local function profileOf(spec, Physical)
  if type(Physical) ~= "table" or type(Physical.profileFor) ~= "function" then
    return nil, nil
  end
  local ok, prof, key = pcall(Physical.profileFor, spec)
  if ok and type(prof) == "table" then return prof, key end
  return nil, nil
end

--- True when the Physical authority owns this pair (design D1 / §3): a string,
--- non-weapon slot word + the legacy order comparator switched off +
--- `Physical.applies(spec)` true (the model's own profile gate). Read at call
--- time; a gate that cannot be consulted reads closed.
function PA.owns(spec, slotWord)
  if type(spec) ~= "table" then return false end
  if type(slotWord) ~= "string" then return false end
  local low = slotWord:lower()
  local V = verdictTable()
  if V == nil then return false end
  if V.LEGACY_ORDER_DECIDES == true then return false end
  local Physical = physicalModule()
  if Physical == nil or type(Physical.applies) ~= "function" then return false end
  local ok, res = pcall(Physical.applies, spec)
  if not (ok and res == true) then return false end
  if low == "ranged" then
    local prof = profileOf(spec, Physical)
    return type(prof) == "table" and prof.ranged == true
  end
  if low == "thrown" then
    local prof = profileOf(spec, Physical)
    return type(prof) == "table" and RANGED_STAT_STICK_PROFILES[prof.weaponProfile] == true
  end
  if low == "bow" or low == "gun" or low == "crossbow" then
    local prof = profileOf(spec, Physical)
    return type(prof) == "table"
      and (prof.ranged == true or RANGED_STAT_STICK_PROFILES[prof.weaponProfile] == true)
  end
  if low == "relic" then
    return RELIC_CLASSES[spec.class] == true
  end
  if low == "wand" then
    return false
  end
  if low == "off hand weapon" then
    local prof = profileOf(spec, Physical)
    return type(prof) == "table" and (prof.ranged == true or prof.canDW == true)
  end
  if PHASE1A_MELEE_WEAPON_SLOTS[low] then
    local prof = profileOf(spec, Physical)
    return type(prof) == "table" and (prof.ranged == true or prof.weapon1A == true)
  end
  return true
end

-- The level the model uses: totals.level, then spec.level, then 60 (the
-- default the judge falls back to).
local function levelOf(spec, totals)
  if type(totals) == "table" and num(totals.level) then return totals.level end
  if type(spec) == "table" and num(spec.level) then return spec.level end
  return nil
end

--- The weights a physical DPS profile's armour pair is measured against, for
--- the Upgrades panel (S4). Pure: no totals, no judge, no client read.
--- Returns { mode = "bracket", bracket = "45-49", level = 49, weightsKey =
--- "arms", posture = false } or nil when the ladder decides (any spec the
--- authority does not own). `posture = false`: a physical DPS has no posture,
--- so the panel line carries no posture clause. `weightsKey` is informational
--- (the line does not print it).
function PA.weightsFor(spec)
  local ok, owned = pcall(PA.owns, spec, "chest")
  if not ok or not owned then return nil end
  local Physical = physicalModule()
  local _, key = profileOf(spec, Physical)
  if type(key) ~= "string" then return nil end
  local Models = type(pkg) == "table" and pkg.Models or nil
  local Threat = type(Models) == "table" and Models.Threat or nil
  if type(Threat) ~= "table" or type(Threat.bracketFor) ~= "function" then return nil end
  local level = levelOf(spec, nil) or 60
  local okB, bracket = pcall(Threat.bracketFor, level)
  if not okB or type(bracket) ~= "string" then return nil end
  return {
    mode = "bracket",
    bracket = bracket,
    level = level,
    weightsKey = key,
    posture = false,
  }
end

-- The physical mode the authority judges under (design D8): the unmeasured
-- word class — the closed 44-word list minus the profile's own priced
-- conditional word, which the model ignores and the authority NAMES on the
-- verdict line. ONE table for the judge AND the `refusedWord` walk: the walk
-- must classify under the same mode the judge ran under.
local PHYSICAL_MODE = { unmeasured = true }
local PHYSICAL_STAT_STICK_MODE = { unmeasured = PHYSICAL_MODE.unmeasured, statStick = true }
local PHYSICAL_RANGED_STAT_STICK_MODE = { unmeasured = PHYSICAL_MODE.unmeasured, rangedStatStick = true }
local PHYSICAL_MODELED_MODE = { unmeasured = PHYSICAL_MODE.unmeasured, modeledWeapon = true }
local STAT_STICK_DOMINANCE_IGNORED = { WeaponDps = true, WeaponSpeed = true }
local RANGED_STAT_STICK_DOMINANCE_IGNORED = { WeaponDps = true, RangedDps = true, WeaponSpeed = true }
local CAT_WEAPON_DOMINANCE_IGNORED = { WeaponSpeed = true }

local function modeForSlot(prof, slotWord, weaponMeta)
  if type(prof) ~= "table" or type(slotWord) ~= "string" then
    return PHYSICAL_MODE
  end
  local low = slotWord:lower()
  if low == "relic" then
    return PHYSICAL_MODE
  end
  if prof.ranged == true then
    if HUNTER_STAT_STICK_SLOTS[low] then
      return PHYSICAL_STAT_STICK_MODE
    end
    if HUNTER_MODELED_RANGED_SLOTS[low] then
      return PHYSICAL_MODELED_MODE
    end
    return PHYSICAL_MODE
  end
  if RANGED_STAT_STICK_SLOTS[low] and RANGED_STAT_STICK_PROFILES[prof.weaponProfile] then
    return PHYSICAL_RANGED_STAT_STICK_MODE
  end
  if low == "off hand weapon" and prof.canDW == true then
    local hasMeta = type(weaponMeta) == "table"
    return {
      unmeasured = PHYSICAL_MODE.unmeasured,
      modeledWeapon = true,
      weaponSlot = "oh",
      is2H = false,
      isDagger = hasMeta and weaponMeta.isDagger == true,
      eqIsDagger = hasMeta and weaponMeta.eqIsDagger == true,
      candIsDagger = hasMeta and weaponMeta.candIsDagger == true,
    }
  end
  if prof.weapon1A == true and PHASE1A_MELEE_WEAPON_SLOTS[low] then
    local hasMeta = type(weaponMeta) == "table"
    local is2H = (low == "two-hand") or (hasMeta and weaponMeta.is2H == true)
    local isDagger = hasMeta and weaponMeta.isDagger == true
    local eqIsDagger = hasMeta and weaponMeta.eqIsDagger == true
    local candIsDagger = hasMeta and weaponMeta.candIsDagger == true
    if not is2H and not isDagger and not eqIsDagger and not candIsDagger then
      return PHYSICAL_MODELED_MODE
    end
    return {
      unmeasured = PHYSICAL_MODELED_MODE.unmeasured,
      modeledWeapon = true,
      is2H = is2H,
      isDagger = isDagger,
      eqIsDagger = eqIsDagger,
      candIsDagger = candIsDagger,
    }
  end
  return PHYSICAL_MODE
end

--- Read-only mode table for `(spec, slotWord, weaponMeta)` (used by ProofInspector).
function PA.ModeForSlot(spec, slotWord, weaponMeta)
  local prof = profileOf(spec, physicalModule())
  local m = modeForSlot(prof, slotWord, weaponMeta)
  local copy = {}
  for k, v in pairs(m) do copy[k] = v end
  return copy
end

-- The words the pair moves, sorted alphabetically (one deterministic order for
-- the refused-word walk).
local function movedWords(cand, eq)
  local words, seen = {}, {}
  for _, side in ipairs({ cand, eq }) do
    if type(side) == "table" then
      for word in pairs(side) do
        if type(word) == "string" and not seen[word] then
          seen[word] = true
          local cv = num(cand[word]) and cand[word] or 0
          local ev = num(eq[word]) and eq[word] or 0
          if cv ~= ev then words[#words + 1] = word end
        end
      end
    end
  end
  table.sort(words)
  return words
end

-- Walk the moved words through the model's own classifier under the authority's
-- mode: the first `"refused"` word (alphabetically) is the A3 sentence's word,
-- and the `"unmeasured"` ones are the words the model ignored before refusing
-- ({} for a pure weapon pair). Never parsed out of the model's English `why`.
local function classifyMoved(cand, eq, Physical, prof, mode)
  local words = movedWords(cand, eq)
  local refused, ignored = nil, {}
  local m = mode or PHYSICAL_MODE
  for _, word in ipairs(words) do
    local cls = nil
    if type(Physical.wordClass) == "function" then
      local ok, c = pcall(Physical.wordClass, word, prof, m)
      if ok then cls = c end
    end
    if cls == "unmeasured" then
      ignored[#ignored + 1] = word
    elseif cls ~= "priced" and cls ~= "zero" and refused == nil then
      refused = word
    end
  end
  return refused, ignored
end

--- The ignored-word note and its parenthesised tail. Empty list -> nil/"". Labels
--- come from Verdict.orderStatLabel (one label table for the repo); order is the
--- list's own (Physical.UNMEASURED_ORDER); no "and", never pluralised. The
--- family word is `physical DPS` (director ruling F8, 2026-12-17).
local function ignoredLabels(list)
  if type(list) ~= "table" or #list == 0 then return nil end
  local V = verdictTable()
  local labels = {}
  for i, word in ipairs(list) do
    local label = tostring(word)
    if V ~= nil and type(V.orderStatLabel) == "function" then
      local ok, l = pcall(V.orderStatLabel, word)
      if ok and type(l) == "string" then label = l end
    end
    labels[i] = label
  end
  return labels
end

local function ignoredNote(list)
  local labels = ignoredLabels(list)
  if labels == nil then return nil end
  return table.concat(labels, ", ") .. " not measured for physical DPS"
end

local function ignoredTail(list)
  local note = ignoredNote(list)
  if note == nil then return "" end
  return " (" .. note .. ")"
end

--- The A2 gate, one axis (design §4.4): UPGRADE iff margin > max(band, 0.5%);
--- a loss is decisive iff margin < -band; else about even. `judgeState` is never
--- an input. Returns `token, state` ("UPGRADE"|"NOT_UPGRADE", "pos"|"neg"|"neu").
-- Strict raw-stat dominance fence: checks every parsed stat word (including
-- unmeasured survival words like Armor and Stamina) except words explicitly
-- listed in `ignoredWords`.
local function strictStatRelation(cand, eq, ignoredWords)
  local candNoLoss, eqNoLoss = true, true
  local seen = {}
  for _, side in ipairs({ cand, eq }) do
    if type(side) == "table" then
      for word in pairs(side) do
        if type(word) == "string" and not seen[word] then
          seen[word] = true
          if not (ignoredWords and ignoredWords[word]) then
            local cv = num(cand[word]) and cand[word] or 0
            local ev = num(eq[word]) and eq[word] or 0
            if cv < ev then candNoLoss = false end
            if ev < cv then eqNoLoss = false end
          end
        end
      end
    end
  end
  return candNoLoss, eqNoLoss
end

--- A dominance-CAUSING gain: a parsed word strictly greater on the winning
--- side, skipping the mode's ignored words (ported from HealerAuthority.lua).
local function hasDominanceGain(winner, loser, ignoredWords)
  local seen = {}
  for _, side in ipairs({ winner, loser }) do
    if type(side) == "table" then
      for word in pairs(side) do
        if type(word) == "string" and not seen[word] then
          seen[word] = true
          if not (ignoredWords and ignoredWords[word]) then
            local wv = num(winner[word]) and winner[word] or 0
            local lv = num(loser[word]) and loser[word] or 0
            if wv > lv then return true end
          end
        end
      end
    end
  end
  return false
end

function PA.gate(margin, band)
  if not num(margin) or not num(band) then return nil, nil end
  local sPos = margin > math.max(band, PA.FLOOR)
  local sNeg = margin < -band
  local state = "neu"
  if sPos then state = "pos" elseif sNeg then state = "neg" end
  return (sPos and "UPGRADE" or "NOT_UPGRADE"), state
end

-- The totals `P.judge` is handed (design D14, F10): the `withTankTotals` shape.
--   * totals not a table, or secret -> unchanged (the model refuses);
--   * `totals.physical` a table -> unchanged, zero reads;
--   * else reuse `Physical._cachedPhysical`, else ONE `Physical.ReadTotals(spec)`
--     (the model's own cache/events path; the snapshot serves the rest of the
--     epoch);
--   * no snapshot at all -> a shallow copy with `physical = {}`, so the model
--     refuses `incomplete_totals` instead of re-reading the client on every
--     pair out of combat (`ReadTotals` returns its cache only in combat).
local function withPhysicalTotals(spec, totals)
  if type(totals) ~= "table" then return totals end
  if totals.secret == true then return totals end
  if type(totals.physical) == "table" then return totals end
  local Physical = physicalModule()
  if Physical == nil or type(Physical.ReadTotals) ~= "function" then return totals end
  local snap = Physical._cachedPhysical
  if type(snap) ~= "table" then
    local ok, res = pcall(Physical.ReadTotals, spec)
    if ok and type(res) == "table" then snap = res end
  end
  local copy = {}
  for k, v in pairs(totals) do copy[k] = v end
  copy.physical = type(snap) == "table" and snap or {}
  return copy
end

--- The authority's answer for one pair (design §4, §7, §8), pure apart from the
--- one permitted `Physical.ReadTotals` snapshot (see withPhysicalTotals).
---   Priced:   token ("UPGRADE" | "NOT_UPGRADE"), clause, detail, nil
---   Fallback: nil, nil, nil, fallback
---     fallback = { axis, word, cause, why, context, suffix, ignored }
function PA.decide(cand, eq, spec, totals, slotWord, weaponMeta, tieCtx)
  if not PA.owns(spec, slotWord) then return nil, nil, nil, nil end

  local Physical = physicalModel()
  local candT = type(cand) == "table" and cand or {}
  local eqT = type(eq) == "table" and eq or {}
  -- Live Efficient Strikes rank for rogues (PlayerTraits, outside the pure
  -- model). EnrichSpec returns a shallow copy and leaves the spec
  -- untouched on any failure, so Physical's baked fallback applies and
  -- reports source = "fallback". Non-rogues pass through unchanged.
  local PTModels = type(pkg) == "table" and pkg.Models or nil
  local PT = type(PTModels) == "table" and PTModels.PlayerTraits or nil
  if type(PT) == "table" and type(PT.EnrichSpec) == "function"
    and not (type(spec) == "table" and spec._traitsSnapshot == true) then
    local okE, enriched = pcall(PT.EnrichSpec, spec)
    if okE and type(enriched) == "table" then spec = enriched end
  end
  local ctx = (type(spec) == "table" and type(spec.context) == "string")
    and spec.context or "leveling"
  if Physical ~= nil and type(Physical.CONTEXTS) == "table"
    and Physical.CONTEXTS[ctx] == nil then
    ctx = "leveling"
  end

  -- The words the model ignored (canonical Physical.UNMEASURED_ORDER); {} until
  -- a judge result carries them, and carried on a fallback record too.
  local Ignored = {}

  local function fallback(axis, cause, why)
    local word, suffix = nil, false
    if cause == "moves_unpriced" and Physical ~= nil then
      local prof = profileOf(spec, Physical)
      if type(prof) == "table" then
        local ignoredWords
        word, ignoredWords = classifyMoved(candT, eqT, Physical, prof, modeForSlot(prof, slotWord, weaponMeta))
        suffix = word ~= nil
        if ignoredWords ~= nil then Ignored = ignoredWords end
      end
    end
    return nil, nil, nil, {
      axis = axis,
      word = word,
      cause = cause,
      why = why,
      context = ctx,
      suffix = suffix,
      ignored = Ignored,
    }
  end

  if Physical == nil then
    return fallback(nil, "no_model", "the physical model is not loaded")
  end

  local prof, key = profileOf(spec, Physical)
  if type(prof) ~= "table" then
    return fallback(nil, "not_physical_spec", "spec is not a physical DPS profile")
  end

  -- The model under the unmeasured class. The totals table is the
  -- withPhysicalTotals view: one snapshot per epoch when `totals.physical` and
  -- the cache are absent, `physical = {}` when no snapshot exists.
  local mode = modeForSlot(prof, slotWord, weaponMeta)
  local physTotals = withPhysicalTotals(spec, totals)
  local okJ, j, jWhy, jCause = pcall(Physical.judge, candT, eqT, spec,
    physTotals, mode)
  if not okJ then return fallback(PA.AXIS, "raise", tostring(j)) end
  if type(j) ~= "table" then
    return fallback(PA.AXIS,
      type(jCause) == "string" and jCause or "refused",
      type(jWhy) == "string" and jWhy or "the physical model refused the pair")
  end
  if type(j.ignored) == "table" then Ignored = j.ignored end
  if not num(j.margin) or not num(j.band) then
    return fallback(PA.AXIS, "no_output",
      "the physical model returned no usable margin")
  end

  -- The gate decides: the margin and the model's own band, never the judge's
  -- state (recorded as judgeState below). Strict dominance breaks an about-even
  -- tie when one side gains real physical DPS and loses zero parsed stat words.
  local token, state = PA.gate(j.margin, j.band)
  if token == nil then
    return fallback(PA.AXIS, "no_output",
      "the physical model returned no usable margin")
  end
  local dominance = nil
  if state == "neu" then
    local domIgnored = nil
    if mode == PHYSICAL_RANGED_STAT_STICK_MODE or mode.rangedStatStick == true or mode.thrownStatStick == true then
      domIgnored = RANGED_STAT_STICK_DOMINANCE_IGNORED
    elseif mode.statStick == true then
      domIgnored = STAT_STICK_DOMINANCE_IGNORED
    elseif mode.modeledWeapon == true and prof.feral == true then
      domIgnored = CAT_WEAPON_DOMINANCE_IGNORED
    end
    local candNoLoss, eqNoLoss = strictStatRelation(candT, eqT, domIgnored)
    if j.margin > DOMINANCE_EPS and candNoLoss and hasDominanceGain(candT, eqT, domIgnored) then
      token, state, dominance = "UPGRADE", "pos", "upgrade"
    elseif j.margin < -DOMINANCE_EPS and eqNoLoss and hasDominanceGain(eqT, candT, domIgnored) then
      token, state, dominance = "NOT_UPGRADE", "neg", "downgrade"
    end
  end

  -- The clause (S4 grammar, two tokens, never TRADE_OFF). The band rides the
  -- about-even clause only: the one clause whose word would otherwise
  -- contradict its number.
  local pct = string.format("%+.1f%%", j.margin * 100)
  local clause
  if state == "pos" then
    clause = "physical DPS " .. pct
  elseif state == "neg" then
    clause = "net loss (physical DPS " .. pct .. ")"
  else
    clause = "about even (physical DPS " .. pct .. " · band ±"
      .. string.format("%.1f%%", j.band * 100) .. ")"
  end
  -- S5 guardrail 2 (no silent judging): every ignored word is named at the END
  -- of the clause, inside the stored reason.
  clause = clause .. ignoredTail(Ignored)

  local level = levelOf(spec, totals) or 60
  local bracket = nil
  local Models = type(pkg) == "table" and pkg.Models or nil
  local Threat = type(Models) == "table" and Models.Threat or nil
  if type(Threat) == "table" and type(Threat.bracketFor) == "function" then
    local okB, b = pcall(Threat.bracketFor, level)
    if okB and type(b) == "string" then bracket = b end
  end

  local gearComplete = nil
  if type(physTotals) == "table" and physTotals.gearComplete ~= nil then
    gearComplete = physTotals.gearComplete
  end

  local detail = {
    physicalAuthority = {
      source = "physicalAuthority",
      axis = PA.AXIS,
      upgrade = state == "pos",
      verdict = (state == "pos") and "Upgrade" or "Not an upgrade",
      state = state,
      dominance = dominance,
      context = ctx,
      weightsKey = key,
      level = level,
      bracket = bracket,
      margin = j.margin,
      band = j.band,
      bandSource = j.bandSource,
      ignored = Ignored,
      ignoredNote = ignoredNote(Ignored),
      judgeState = j.state,
      driving = j.driving,
      confidence = j.confidence,
      reason = j.reason,
      byContext = j.byContext,
      flip = j.flip,
      marginBreakdown = j.breakdown,
      instantStrike = j.instantStrike,
      stamp = Physical.STAMP,
      traitMeta = (type(spec) == "table" and type(spec._traitMeta) == "table") and spec._traitMeta or nil,
      gearComplete = gearComplete,
      gearIncompleteWhy = (type(physTotals) == "table") and physTotals.gearIncompleteWhy or nil,
      buffed = (j.buffed == true) or (type(physTotals) == "table" and physTotals.buffed == true) or nil,
      truth = (type(physTotals) == "table" and type(physTotals.truth) == "table") and physTotals.truth or nil,
    },
  }
  if state == "neu" then
    local tc = type(tieCtx) == "table" and tieCtx or {}
    if tc.skip ~= true then
      local TB = tieBreakModel()
      if TB ~= nil and type(TB.resolveSingleTrack) == "function" then
        local isWep = (tc.isWeapon ~= false) and (mode.modeledWeapon == true)
        local tb = TB.resolveSingleTrack({
          candStats = candT,
          eqStats = eqT,
          candName = tc.candName,
          wornName = tc.wornName,
          spec = spec,
          totals = physTotals,
          margin = j.margin,
          band = j.band,
          bandSource = j.bandSource,
          axisLabel = "physical DPS",
          ignored = Ignored,
          setPlan = tc.setPlan,
          postAblation = tc.postAblation,
          hasEffectSetBonus = tc.hasEffectSetBonus,
          isWeapon = isWep,
          isBundle = tc.isBundle == true,
          weaponNumbers = tc.weaponNumbers,
          slotWord = tc.slotWord or slotWord,
          weaponMeta = tc.weaponMeta or weaponMeta,
          candProc = tc.candProc,
          eqProc = tc.eqProc,
        })
        detail.tieBreak = tb
        detail.physicalAuthority.tieBreak = tb
      end
    end
  end
  return token, clause, detail, nil
end

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.Models.PhysicalAuthority = PA
end

-- Published for Verdict.evaluate (the thin hook reads it at CALL time, so
-- `Verdict.physicalAuthority = nil` is the control run).
do
  local V = rawget(_G, "Verdict")
  if type(V) == "table" then V.physicalAuthority = PA end
end

return PA
