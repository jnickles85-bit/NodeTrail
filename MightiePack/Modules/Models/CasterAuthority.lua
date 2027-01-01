-- MightiePack / Models / CasterAuthority — verdict core S3: the caster authority.
--
-- WHAT IT IS. The approved design (`2026-12-17-s3-caster-authority-design.md`,
-- card t_aa2d29f8) gives the Caster model the verdict for the 9 caster DPS
-- profiles it already prices (SHAMAN elemental, DRUID balance, MAGE arcane /
-- fire / frost, WARLOCK affliction / demonology / destruction, PRIEST shadow).
-- For a pair in scope (below) the answer is no longer the priority ladder: it
-- is the caster model's own marginal throughput margin (`C.judge(..., CASTER_MODE)`),
-- priced with A2 — a gain needs more than max(band, 0.5%), a loss is decisive
-- below -band, else about even. The band is `C.judge`'s own perturbation band,
-- per pair and per context: no new constant, no second axis, no posture.
-- `C.judge`'s own `state` (a symmetric 1% floor) is RECORDED as `judgeState`
-- and never read for the verdict — the gate recomputes the state from the
-- numbers, as the Tank and Healer authorities do.
--
-- SCOPE — `owns(spec, slotWord)` (design D1 / §3): a string, non-weapon slot
-- word + `Verdict.LEGACY_ORDER_DECIDES` false + `Caster.applies(spec)` true
-- (the model's own profile gate: class + weightsKey resolves to one of the 9
-- profiles). Weapons (`main hand`, `ranged`) are out by slot; `off hand` is in
-- scope. Every non-caster spec of those five classes (enhancement, resto,
-- feral, holy, disc), every other class, a nil/non-string slot word and a
-- caster spec whose weights key does not resolve to a profile keep today's
-- ladder and legacy seams byte-for-byte.
--
-- WORDS — three classes, one rule: PRICED (the 6 generic words + the profile's
-- own school words) > UNMEASURED (the closed 44-word list in
-- `Caster.UNMEASURED_ORDER`, ignored by the margin and NAMED on the verdict
-- line) > REFUSED (the 4 weapon words and any unknown word). S5's
-- ignore-and-name carried over with the same `unmeasured` mode flag, passed
-- through ONE table (`CASTER_MODE`). An off-school school-power word is a
-- declared zero for the profile and is unmeasured-named (F6). The ignored
-- words are named at the END of the clause inside the stored reason:
--   " (Agility, Stamina, Armor not measured for casters)"
-- so the tooltip, the Upgrades row, the fold alt line and /up diag all carry
-- the tail with zero UI edits. There is ONE axis, so no second-axis honesty
-- filter (S5's `dropThreatPriced`) has a caster counterpart.
--
-- CLAUSES (S4 grammar, two tokens only, never TRADE_OFF):
--   UPGRADE      "Upgrade — caster DPS <pct>"
--   net loss     "Not an upgrade — net loss (caster DPS <pct>)"
--   about even   "Not an upgrade — about even (caster DPS <pct> · band ±<band>)"
--   + the ignored tail, always last. The band rides the about-even clause only.
--
-- FALLBACK — if the model refuses, the ladder answers. `decide` returns
-- `nil, nil, nil, fallback` and Verdict.evaluate runs its own cascade
-- unchanged (the three legacy caster seams are suppressed for this scope so a
-- fallback pair is never re-judged by the 4-arg Caster judge). For a refused
-- WORD (`moves_unpriced`: a weapon word or an unknown word) Verdict.lua
-- appends the A3 sentence
--   " — judged by priority — <label> not measured for casters"
-- to the ladder's reason; structural refusals take the ladder with no
-- sentence. The cause always rides in `d.casterFallback`; `d.casterAuthority`
-- is absent on a fallback.
--
-- DATA HONESTY (A5) — every constant in the model is declared, nothing is
-- measured on live characters: `Caster.STAMP` rides `d.casterAuthority.stamp`.
-- The authority does no client read of its own beyond the model's own
-- snapshot: `withCasterTotals` reuses `Caster._cachedCaster` or takes ONE
-- `Caster.ReadTotals(spec)` per epoch, and otherwise leaves the totals table
-- untouched so the model's own `bonusDamage + crit` fallback (or its
-- `incomplete_totals` refusal) applies.
--
-- Published as `Verdict.casterAuthority` (read at CALL time by Verdict.evaluate,
-- so a spec can set `Verdict.casterAuthority = nil` for a control run) and on
-- `pkg.Models.CasterAuthority`.

local _, pkg = ...

local CA = {}
CA.name = "casterAuthority"
CA.AXIS = "casterDps"
-- A2 gain floor (the approved verdict-core rule, same value as Threat.FLOOR /
-- HealerAuthority.FLOOR): an Upgrade needs more than max(band, 0.5%). No floor
-- on losses.
CA.FLOOR = 0.005
local DOMINANCE_EPS = 1e-6

-- A7(d) Phase 0: Caster main-hand / two-hand / one-hand weapons are pure stat
-- sticks (in scope); Slot 18 ranged/wand slots and off-hand weapons stay out.
local WEAPON_SLOTS = {
  ranged = true, thrown = true, bow = true, gun = true, crossbow = true,
  ["off hand weapon"] = true,
}
local RELIC_CLASSES = { DRUID = true, SHAMAN = true }
local STAT_STICK_SLOTS = {
  ["main hand"] = true, ["one-hand"] = true, ["two-hand"] = true,
}

local function num(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function verdictTable()
  local V = rawget(_G, "Verdict")
  if type(V) == "table" then return V end
  return nil
end

local function casterModule()
  local Models = type(pkg) == "table" and pkg.Models or nil
  local C = type(Models) == "table" and Models.Caster or nil
  if type(C) ~= "table" then return nil end
  return C
end

local function casterModel()
  local C = casterModule()
  if C == nil or type(C.judge) ~= "function" then return nil end
  return C
end

local function tieBreakModel()
  local Models = type(pkg) == "table" and pkg.Models or nil
  local TB = type(Models) == "table" and Models.TieBreak or nil
  if type(TB) == "table" then return TB end
  local V = verdictTable()
  if V ~= nil and type(V.tieBreak) == "table" then return V.tieBreak end
  return nil
end

-- The caster profile the spec resolves to (the model's own resolution): the
-- profile table and its weights key, or nil.
local function profileOf(spec, Caster)
  if type(Caster) ~= "table" then return nil, nil end
  if type(Caster.profileFor) == "function" then
    local ok, prof, key = pcall(Caster.profileFor, spec)
    if ok and type(prof) == "table" then return prof, key end
    return nil, nil
  end
  return nil, nil
end

--- True when the Caster authority owns this pair (design D1 / §3): a string,
--- non-weapon slot word + the legacy order comparator switched off +
--- `Caster.applies(spec)` true (the model's own profile gate). Read at call
--- time; a gate that cannot be consulted reads closed.
function CA.owns(spec, slotWord)
  if type(spec) ~= "table" then return false end
  if type(slotWord) ~= "string" then return false end
  local low = slotWord:lower()
  if WEAPON_SLOTS[low] then return false end
  local V = verdictTable()
  if V == nil then return false end
  if V.LEGACY_ORDER_DECIDES == true then return false end
  local Caster = casterModule()
  if Caster == nil or type(Caster.applies) ~= "function" then return false end
  local ok, res = pcall(Caster.applies, spec)
  if not (ok and res == true) then return false end
  if low == "wand" then
    return type(Caster.WAND_CLASSES) == "table" and Caster.WAND_CLASSES[spec.class] == true
  end
  if low == "relic" then
    return RELIC_CLASSES[spec.class] == true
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

--- The weights a caster's armour pair is measured against, for the Upgrades
--- panel (S4). Pure: no totals, no judge, no client read.
--- Returns { mode = "bracket", bracket = "45-49", level = 49, weightsKey =
--- "fire", posture = false } or nil when the ladder decides (any spec the
--- authority does not own). `posture = false`: a caster has no posture, so the
--- panel line carries no posture clause. `weightsKey` is informational (the
--- line does not print it).
function CA.weightsFor(spec)
  local ok, owned = pcall(CA.owns, spec, "chest")
  if not ok or not owned then return nil end
  local Models = type(pkg) == "table" and pkg.Models or nil
  local Threat = type(Models) == "table" and Models.Threat or nil
  if type(Threat) ~= "table" or type(Threat.bracketFor) ~= "function" then return nil end
  local Caster = casterModel()
  local _, key = profileOf(spec, Caster)
  if type(key) ~= "string" then return nil end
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

-- The caster mode the authority judges under (design D8): the unmeasured word
-- class — the closed 44-word list minus the profile's priced school words the
-- model ignores and the authority NAMES on the verdict line. ONE table for the
-- judge AND the `refusedWord` walk: the walk must classify under the same mode
-- the judge ran under.
local CASTER_MODE = { unmeasured = true }
local CASTER_STAT_STICK_MODE = { unmeasured = CASTER_MODE.unmeasured, statStick = true }
local CASTER_WAND_MODE = { unmeasured = CASTER_MODE.unmeasured, wand = true }
local STAT_STICK_DOMINANCE_IGNORED = { WeaponDps = true, WeaponSpeed = true }
local WAND_DOMINANCE_IGNORED = { WeaponSpeed = true }

local function modeForSlot(slotWord)
  if type(slotWord) == "string" then
    local low = slotWord:lower()
    if low == "wand" then return CASTER_WAND_MODE end
    if STAT_STICK_SLOTS[low] then return CASTER_STAT_STICK_MODE end
  end
  return CASTER_MODE
end

--- Read-only mode table for `slotWord` (used by ProofInspector).
function CA.ModeForSlot(spec, slotWord)
  local m = modeForSlot(slotWord)
  local copy = {}
  for k, v in pairs(m) do copy[k] = v end
  return copy
end

-- The words the pair moves, sorted alphabetically (one deterministic order for
-- the refused-word walk). Healing compares as the EXCESS over the side's own
-- SpellDamage, the same combined-line gate Caster.lua's checkPair applies, so
-- a "damage and healing ... by up to N" line is not reported as moved when the
-- two halves are the same budget.
local function movedWords(cand, eq)
  local words, seen = {}, {}
  for _, side in ipairs({ cand, eq }) do
    if type(side) == "table" then
      for word in pairs(side) do
        if type(word) == "string" and not seen[word] then
          seen[word] = true
          local cv = num(cand[word]) and cand[word] or 0
          local ev = num(eq[word]) and eq[word] or 0
          if word == "Healing" then
            local csd = num(cand.SpellDamage) and cand.SpellDamage or 0
            local esd = num(eq.SpellDamage) and eq.SpellDamage or 0
            cv = math.max(0, cv - csd)
            ev = math.max(0, ev - esd)
          end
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
local function classifyMoved(cand, eq, Caster, prof, mode)
  local words = movedWords(cand, eq)
  local refused, ignored = nil, {}
  local m = mode or CASTER_MODE
  for _, word in ipairs(words) do
    local cls = nil
    if type(Caster.wordClass) == "function" then
      local ok, c = pcall(Caster.wordClass, word, prof, m)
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
--- list's own (Caster.UNMEASURED_ORDER); no "and", never pluralised.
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
  return table.concat(labels, ", ") .. " not measured for casters"
end

local function ignoredTail(list)
  local note = ignoredNote(list)
  if note == nil then return "" end
  return " (" .. note .. ")"
end

--- The A2 gate, one axis (design §4.4): UPGRADE iff margin > max(band, 0.5%);
--- a loss is decisive iff margin < -band; else about even. `judgeState` is never
--- an input. Returns `token, state` ("UPGRADE"|"NOT_UPGRADE", "pos"|"neg"|"neu").
-- Strict raw-stat dominance fence: true when one side has zero regression
-- across every parsed stat word (including survival/unmeasured stats such as
-- Armor and Stamina), excluding only words explicitly listed in `ignoredWords`.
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

function CA.gate(margin, band)
  if not num(margin) or not num(band) then return nil, nil end
  local sPos = margin > math.max(band, CA.FLOOR)
  local sNeg = margin < -band
  local state = "neu"
  if sPos then state = "pos" elseif sNeg then state = "neg" end
  return (sPos and "UPGRADE" or "NOT_UPGRADE"), state
end

-- The totals `C.judge` is handed (design §9, D14): the `withTankTotals` shape.
--   * totals not a table, or secret -> unchanged (the model refuses);
--   * `totals.caster` a table -> unchanged, zero reads;
--   * else reuse `Caster._cachedCaster`, else ONE `Caster.ReadTotals(spec)`
--     (the model's own cache/events path; the snapshot serves the rest of the
--     epoch);
--   * no snapshot at all -> leave `totals` untouched, so the model's own
--     `bonusDamage + crit` fallback applies (never an injected `caster = {}`,
--     which would turn that fallback into `incomplete_totals`).
local function withCasterTotals(spec, totals)
  if type(totals) ~= "table" then return totals end
  if totals.secret == true then return totals end
  if type(totals.caster) == "table" then return totals end
  local Caster = casterModel()
  if Caster == nil or type(Caster.ReadTotals) ~= "function" then return totals end
  local snap = Caster._cachedCaster
  if type(snap) ~= "table" then
    local ok, res = pcall(Caster.ReadTotals, spec)
    if ok and type(res) == "table" then snap = res end
  end
  if type(snap) ~= "table" then return totals end
  local copy = {}
  for k, v in pairs(totals) do copy[k] = v end
  copy.caster = snap
  return copy
end

--- The authority's answer for one pair (design §4, §7, §8), pure: no client
--- read of its own beyond the model's own snapshot (see withCasterTotals).
---   Priced:   token ("UPGRADE" | "NOT_UPGRADE"), clause, detail, nil
---   Fallback: nil, nil, nil, fallback
---     fallback = { axis, word, cause, why, context, suffix, ignored }
function CA.decide(cand, eq, spec, totals, slotWord, tieCtx)
  if not CA.owns(spec, slotWord) then return nil, nil, nil, nil end

  local Caster = casterModel()
  local candT = type(cand) == "table" and cand or {}
  local eqT = type(eq) == "table" and eq or {}
  -- Live trait ranks (PlayerTraits, outside the pure model). EnrichSpec
  -- returns a shallow copy and leaves the spec untouched on any failure.
  local PTModels = type(pkg) == "table" and pkg.Models or nil
  local PT = type(PTModels) == "table" and PTModels.PlayerTraits or nil
  if type(PT) == "table" and type(PT.EnrichSpec) == "function"
    and not (type(spec) == "table" and spec._traitsSnapshot == true) then
    local okE, enriched = pcall(PT.EnrichSpec, spec)
    if okE and type(enriched) == "table" then spec = enriched end
  end
  local ctx = (type(spec) == "table" and type(spec.context) == "string")
    and spec.context or "leveling"
  if Caster ~= nil and type(Caster.CONTEXTS) == "table"
    and Caster.CONTEXTS[ctx] == nil then
    ctx = "leveling"
  end

  -- The words the model ignored (canonical Caster.UNMEASURED_ORDER); {} until a
  -- judge result carries them, and carried on a fallback record too.
  local Ignored = {}

  local mode = modeForSlot(slotWord)

  local function fallback(axis, cause, why)
    local word, suffix = nil, false
    if cause == "moves_unpriced" and Caster ~= nil then
      local ignoredWords
      local prof = profileOf(spec, Caster)
      word, ignoredWords = classifyMoved(candT, eqT, Caster, prof, mode)
      suffix = word ~= nil
      if ignoredWords ~= nil then Ignored = ignoredWords end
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

  if Caster == nil then
    return fallback(nil, "no_model", "the caster model is not loaded")
  end

  -- The model under the unmeasured class. The totals table is the withCasterTotals
  -- view: one snapshot per epoch when `totals.caster` and the cache are absent,
  -- untouched otherwise.
  local casterTotals = withCasterTotals(spec, totals)
  local okJ, j, jWhy, jCause = pcall(Caster.judge, candT, eqT, spec,
    casterTotals, mode)
  if not okJ then return fallback(CA.AXIS, "raise", tostring(j)) end
  if type(j) ~= "table" then
    return fallback(CA.AXIS,
      type(jCause) == "string" and jCause or "refused",
      type(jWhy) == "string" and jWhy or "the caster model refused the pair")
  end
  if type(j.ignored) == "table" then Ignored = j.ignored end
  if not num(j.margin) or not num(j.band) then
    return fallback(CA.AXIS, "no_output",
      "the caster model returned no usable margin")
  end

  -- The gate decides: the margin and the model's own band, never the judge's
  -- state (recorded as judgeState below). Strict dominance breaks an about-even
  -- tie when one side gains real modeled DPS and loses zero parsed stat words.
  local token, state = CA.gate(j.margin, j.band)
  if token == nil then
    return fallback(CA.AXIS, "no_output",
      "the caster model returned no usable margin")
  end
  local dominance = nil
  if state == "neu" then
    local domIgnored = nil
    if mode == CASTER_STAT_STICK_MODE then
      domIgnored = STAT_STICK_DOMINANCE_IGNORED
    elseif mode == CASTER_WAND_MODE then
      domIgnored = WAND_DOMINANCE_IGNORED
    end
    local candNoLoss, eqNoLoss = strictStatRelation(candT, eqT, domIgnored)
    if j.margin > DOMINANCE_EPS and candNoLoss then
      token, state, dominance = "UPGRADE", "pos", "upgrade"
    elseif j.margin < -DOMINANCE_EPS and eqNoLoss then
      token, state, dominance = "NOT_UPGRADE", "neg", "downgrade"
    end
  end

  -- The clause (S4 grammar, two tokens, never TRADE_OFF). The band rides the
  -- about-even clause only: the one clause whose word would otherwise
  -- contradict its number.
  local pct = string.format("%+.1f%%", j.margin * 100)
  local clause
  if state == "pos" then
    clause = "caster DPS " .. pct
  elseif state == "neg" then
    clause = "net loss (caster DPS " .. pct .. ")"
  else
    clause = "about even (caster DPS " .. pct .. " · band ±"
      .. string.format("%.1f%%", j.band * 100) .. ")"
  end
  -- S5 guardrail 2 (no silent judging): every ignored word is named at the END
  -- of the clause, inside the stored reason.
  clause = clause .. ignoredTail(Ignored)

  local _, pkey = profileOf(spec, Caster)
  local level = levelOf(spec, totals) or 60
  local bracket = nil
  local Models = type(pkg) == "table" and pkg.Models or nil
  local Threat = type(Models) == "table" and Models.Threat or nil
  if type(Threat) == "table" and type(Threat.bracketFor) == "function" then
    local okB, b = pcall(Threat.bracketFor, level)
    if okB and type(b) == "string" then bracket = b end
  end

  local gearComplete = nil
  if type(casterTotals) == "table" and casterTotals.gearComplete ~= nil then
    gearComplete = casterTotals.gearComplete
  end

  local detail = {
    casterAuthority = {
      source = "casterAuthority",
      axis = CA.AXIS,
      upgrade = state == "pos",
      verdict = (state == "pos") and "Upgrade" or "Not an upgrade",
      state = state,
      dominance = dominance,
      context = ctx,
      weightsKey = pkey,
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
      stamp = Caster.STAMP,
      traitMeta = (type(spec) == "table" and type(spec._traitMeta) == "table") and spec._traitMeta or nil,
      gearComplete = gearComplete,
      gearIncompleteWhy = (type(casterTotals) == "table") and casterTotals.gearIncompleteWhy or nil,
      buffed = (j.buffed == true) or (type(casterTotals) == "table" and casterTotals.buffed == true) or nil,
      truth = (type(casterTotals) == "table" and type(casterTotals.truth) == "table") and casterTotals.truth or nil,
    },
  }
  if state == "neu" then
    local tc = type(tieCtx) == "table" and tieCtx or {}
    if tc.skip ~= true then
      local TB = tieBreakModel()
      if TB ~= nil and type(TB.resolveSingleTrack) == "function" then
        local isWep = (tc.isWeapon == true) and (mode ~= CASTER_STAT_STICK_MODE)
        local tb = TB.resolveSingleTrack({
          candStats = candT,
          eqStats = eqT,
          candName = tc.candName,
          wornName = tc.wornName,
          spec = spec,
          totals = casterTotals,
          margin = j.margin,
          band = j.band,
          bandSource = j.bandSource,
          axisLabel = "caster DPS",
          ignored = Ignored,
          setPlan = tc.setPlan,
          postAblation = tc.postAblation,
          hasEffectSetBonus = tc.hasEffectSetBonus,
          isWeapon = isWep,
          isBundle = tc.isBundle == true,
          weaponNumbers = tc.weaponNumbers,
          slotWord = tc.slotWord or slotWord,
          weaponMeta = tc.weaponMeta,
          candProc = tc.candProc,
          eqProc = tc.eqProc,
        })
        detail.tieBreak = tb
        detail.casterAuthority.tieBreak = tb
      end
    end
  end
  return token, clause, detail, nil
end

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.Models.CasterAuthority = CA
end

-- Published for Verdict.evaluate (the thin hook reads it at CALL time, so
-- `Verdict.casterAuthority = nil` is the control run).
do
  local V = rawget(_G, "Verdict")
  if type(V) == "table" then V.casterAuthority = CA end
end

return CA
