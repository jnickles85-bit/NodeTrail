-- MightiePack / Models / HealerAuthority — verdict core S3: the Healer authority.
--
-- WHAT IT IS. The approved verdict-core design (`2026-12-16-s3-holy-healer-
-- authority-design.md`, card t_80bb9ac9) gives the Healer model the verdict for
-- a Holy paladin's armour pairs, and the healer-rest design (`2026-12-17-s3-
-- healer-rest-design.md`, card t_48831355, D1) widens the same authority to
-- the remaining four healer profiles — SHAMAN resto, DRUID resto, PRIEST holy
-- and PRIEST disc — through one ownership table (`HA.OWNED_KEYS`). For a pair
-- in scope (below) the answer is no
-- longer the priority ladder: it is the healer model's own marginal throughput
-- margin (`H.judge(..., HEALER_MODE)`), priced with A2 — a gain needs more than
-- max(band, 0.5%), a loss is decisive below -band, else about even. The band is
-- `H.judge`'s own perturbation band, per pair and per context: no new constant,
-- no second axis, no posture. `H.judge`'s own `state` (a symmetric 1% floor) is
-- RECORDED as `judgeState` and never read for the verdict — the gate recomputes
-- the state from the numbers, as the Tank authority does.
--
-- SCOPE — `owns(spec, slotWord)` (design §3): the class + weights key pair is
-- in `HA.OWNED_KEYS` (the five healer profiles of the model: PALADIN holy,
-- SHAMAN resto, DRUID resto, PRIEST holy, PRIEST disc — class FIRST, because
-- PALADIN holy and PRIEST holy share the key "holy") + `Verdict.healingContext`
-- true + a string, non-weapon slot word + `Verdict.LEGACY_ORDER_DECIDES`
-- false. Every other class/spec, off-spec keys of the same classes (PRIEST
-- shadow, SHAMAN elemental, ...), the tank specs (the Tank authority's),
-- weapon slots (`main hand`, `ranged`) and a nil/absent slot word are NOT in
-- scope and keep today's ladder and legacy model seams byte-for-byte. The
-- `healingContext` gate is the one the model itself honours (`Healer.applies`),
-- so a healer in Leveling with no recorded role and no talent-tree read stays
-- exactly as today (ladder + the role hint).
--
-- WORDS — three classes, one rule: PRICED (7: Healing, SpellPower, Intellect,
-- Spirit, MP5, Crit, Haste) > UNMEASURED (the closed 43-word list in
-- `Healer.UNMEASURED_ORDER`, ignored by the margin and NAMED on the verdict
-- line) > REFUSED (the 4 weapon words and any unknown word). S5's
-- ignore-and-name carried over with the same `unmeasured` mode flag, passed
-- through ONE table (`HEALER_MODE`). Spirit
-- without a measured regen slope is unmeasured-named under the mode (the
-- model zeroes dSpirit); with a slope it is priced. The ignored words are
-- named at the END of the clause inside the stored reason:
--   " (Armor, Block, Spell Damage, Spirit not measured for healers)"
-- so the tooltip, the Upgrades row, the fold alt line and /up diag all carry
-- the tail with zero UI edits. There is ONE axis, so no second-axis honesty
-- filter (S5's `dropThreatPriced`) has a healer counterpart.
--
-- CLAUSES (S4 grammar, two tokens only, never TRADE_OFF):
--   UPGRADE      "Upgrade — healing <pct>"
--   net loss     "Not an upgrade — net loss (healing <pct>)"
--   about even   "Not an upgrade — about even (healing <pct> · band ±<band>)"
--   + the ignored tail, always last. The band rides the about-even clause only
--   (the one clause whose word would otherwise contradict its number).
--
-- FALLBACK — if the model refuses, the ladder answers. `decide` returns
-- `nil, nil, nil, fallback` and Verdict.evaluate runs its own cascade
-- unchanged (the two legacy healer seams are suppressed for this scope so a
-- fallback pair is never re-judged by the legacy Healer v2 4-arg call). For a
-- refused WORD (`moves_unpriced`: a weapon word or an unknown word)
-- Verdict.lua appends the A3 sentence
--   " — judged by priority — <label> not measured for healers"
-- to the ladder's reason; structural refusals take the ladder with no
-- sentence. The cause always rides in `d.healerFallback`; `d.healerAuthority`
-- is absent on a fallback.
--
-- DATA HONESTY (A5) — every constant in the model is declared, nothing is
-- measured on live characters: `Healer.STAMP` rides `d.healerAuthority.stamp`.
-- This module does NO client read: it passes the `totals` `evaluate` was handed
-- straight through (`Healer.ReadTotals` is reached only when a caller hands a
-- table without the fields, its own existing cache/events path); a missing or
-- secret field falls to the model's own fail-closed refusals and the ladder.
--
-- Published as `Verdict.healerAuthority` (read at CALL time by Verdict.evaluate,
-- so a spec can set `Verdict.healerAuthority = nil` for a control run) and on
-- `pkg.Models.HealerAuthority`.

local _, pkg = ...

local HA = {}
HA.name = "healerAuthority"
-- The owned class -> weights key pairs (design §3.2, D1/D13): the five healer
-- profiles the Healer model carries. Keyed by CLASS first — PALADIN holy and
-- PRIEST holy share the weights key "holy" and are different profiles on the
-- model's sheet (baseHeal60 1350 vs 1550, critRefund 0.70 vs 0.0, coef 0.714 vs
-- 0.857). The one source of truth for what this authority owns.
HA.OWNED_KEYS = {
  PALADIN = { holy = true },
  SHAMAN = { resto = true },
  DRUID = { resto = true },
  PRIEST = { holy = true, disc = true },
}
-- A2 gain floor (the approved verdict-core rule, same value as Threat.FLOOR):
-- an Upgrade needs more than max(band, 0.5%). No floor on losses.
HA.FLOOR = 0.005
local DOMINANCE_EPS = 1e-6

-- A7(d) Phase 0: Healer main-hand / two-hand / one-hand weapons are stat
-- sticks (in scope); Slot 18 ranged/wand slots and off-hand weapons stay out.
local WEAPON_SLOTS = {
  ranged = true, thrown = true, bow = true, gun = true, crossbow = true,
  ["off hand weapon"] = true,
}
local RELIC_CLASSES = { PALADIN = true, DRUID = true, SHAMAN = true }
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

local function healerModule()
  local Models = type(pkg) == "table" and pkg.Models or nil
  local H = type(Models) == "table" and Models.Healer or nil
  if type(H) ~= "table" then return nil end
  return H
end

local function healerModel()
  local H = healerModule()
  if H == nil or type(H.judge) ~= "function" then return nil end
  return H
end

local function tieBreakModel()
  local Models = type(pkg) == "table" and pkg.Models or nil
  local TB = type(Models) == "table" and Models.TieBreak or nil
  if type(TB) == "table" then return TB end
  local V = verdictTable()
  if V ~= nil and type(V.tieBreak) == "table" then return V.tieBreak end
  return nil
end

-- The spec's weights key, resolved the way the model resolves its own profile:
-- the spec's own weightsKey first, then Verdict.weightsKeyFor.
local function weightsKeyOf(spec)
  if type(spec) ~= "table" then return nil end
  if type(spec.weightsKey) == "string" then return spec.weightsKey end
  local V = verdictTable()
  if V ~= nil and type(V.weightsKeyFor) == "function" then
    local ok, k = pcall(V.weightsKeyFor, spec)
    if ok and type(k) == "string" then return k end
  end
  return nil
end

-- The spec's owned weights key: the resolved class + key pair must be in
-- HA.OWNED_KEYS (class FIRST — PALADIN holy and PRIEST holy share a key).
-- Returns the key string the spec's own sheet carries, or nil.
local function ownedKey(spec)
  if type(spec) ~= "table" then return nil end
  local byClass = HA.OWNED_KEYS[spec.class]
  if type(byClass) ~= "table" then return nil end
  local key = weightsKeyOf(spec)
  if key ~= nil and byClass[key] == true then return key end
  return nil
end

--- True when the Healer authority owns this pair (design §3): a class +
--- weights key pair in `HA.OWNED_KEYS` + a string, non-weapon slot word + the
--- legacy order comparator switched off + `Verdict.healingContext(spec)` true
--- (the healer role gate the model itself honours). Read at call time; a gate
--- that cannot be consulted reads closed.
function HA.owns(spec, slotWord)
  if ownedKey(spec) == nil then return false end
  if type(slotWord) ~= "string" then return false end
  local low = slotWord:lower()
  if WEAPON_SLOTS[low] then return false end
  local V = verdictTable()
  if V == nil then return false end
  if V.LEGACY_ORDER_DECIDES == true then return false end
  if type(V.healingContext) ~= "function" then return false end
  local ok, res = pcall(V.healingContext, spec)
  if not (ok and res == true) then return false end
  if low == "wand" then
    local Healer = healerModule()
    return Healer ~= nil and type(Healer.WAND_CLASSES) == "table" and Healer.WAND_CLASSES[spec.class] == true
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

--- The weights an owned healer's armour pair is measured against, for the
--- Upgrades panel (S4). Pure: no totals, no judge, no client read.
--- Returns { mode = "bracket", bracket = "45-49", level = 49, weightsKey =
--- <the spec's own key>, posture = false } or nil when the ladder decides (any
--- spec the authority does not own). `posture = false`: a healer has no
--- posture, so the panel line carries no posture clause.
function HA.weightsFor(spec)
  local ok, owned = pcall(HA.owns, spec, "chest")
  if not ok or not owned then return nil end
  local key = ownedKey(spec)
  if key == nil then return nil end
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

-- The healer mode the authority judges under (design D8): the unmeasured word
-- class — the 43 non-weapon words the model ignores and the authority NAMES on
-- the verdict line. ONE table for the judge AND the `refusedWord` walk: the
-- walk must classify under the same mode the judge ran under.
local HEALER_MODE = { unmeasured = true }
local HEALER_STAT_STICK_MODE = { unmeasured = HEALER_MODE.unmeasured, statStick = true }
local HEALER_WAND_MODE = { unmeasured = HEALER_MODE.unmeasured, wand = true }
local STAT_STICK_DOMINANCE_IGNORED = { WeaponDps = true, WeaponSpeed = true }
local WAND_DOMINANCE_IGNORED = { WeaponSpeed = true }

local function modeForSlot(slotWord)
  if type(slotWord) == "string" then
    local low = slotWord:lower()
    if low == "wand" then return HEALER_WAND_MODE end
    if STAT_STICK_SLOTS[low] then return HEALER_STAT_STICK_MODE end
  end
  return HEALER_MODE
end

--- Read-only mode table for `slotWord` (used by ProofInspector).
function HA.ModeForSlot(spec, slotWord)
  local m = modeForSlot(slotWord)
  local copy = {}
  for k, v in pairs(m) do copy[k] = v end
  return copy
end

-- The words the pair moves, sorted alphabetically (one deterministic order for
-- the refused-word walk). SpellDamage compares as the EXCESS over the side's
-- own Healing, the same combined-line gate Healer.lua's checkPair applies, so a
-- "damage and healing ... by up to N" line is not reported as moved when the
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
          if word == "SpellDamage" then
            local ch = num(cand.Healing) and cand.Healing or 0
            local eh = num(eq.Healing) and eq.Healing or 0
            cv = math.max(0, cv - ch)
            ev = math.max(0, ev - eh)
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
local function classifyMoved(cand, eq, Healer, mode)
  local words = movedWords(cand, eq)
  local refused, ignored = nil, {}
  local m = mode or HEALER_MODE
  for _, word in ipairs(words) do
    local cls = nil
    if type(Healer.wordClass) == "function" then
      local ok, c = pcall(Healer.wordClass, word, m)
      if ok then cls = c end
    end
    if cls == "unmeasured" then
      ignored[#ignored + 1] = word
    elseif cls ~= "priced" and refused == nil then
      refused = word
    end
  end
  return refused, ignored
end

--- The ignored-word note and its parenthesised tail. Empty list -> nil/"". Labels
--- come from Verdict.orderStatLabel (one label table for the repo); order is the
--- list's own (Healer.UNMEASURED_ORDER); no "and", never pluralised.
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

local function ignoredNote(list, spiritRegenUnmeasured)
  local labels = ignoredLabels(list)
  if spiritRegenUnmeasured then
    labels = labels or {}
    labels[#labels + 1] = "Spirit regen"
  end
  if labels == nil or #labels == 0 then return nil end
  return table.concat(labels, ", ") .. " not measured for healers"
end

local function ignoredTail(list, spiritRegenUnmeasured)
  local note = ignoredNote(list, spiritRegenUnmeasured)
  if note == nil then return "" end
  return " (" .. note .. ")"
end

--- The A2 gate, one axis (design §4.4): UPGRADE iff margin > max(band, 0.5%);
--- a loss is decisive iff margin < -band; else about even. `judgeState` is never
--- an input. Returns `token, state` ("UPGRADE"|"NOT_UPGRADE", "pos"|"neg"|"neu").
-- Strict raw-stat dominance fence: checks every parsed stat word (including
-- unmeasured survival words like Armor, Stamina, Block) except words explicitly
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
--- side, skipping the mode's ignored words and `excludeWord`. In wand mode
--- WandDps is excluded as a cause (owner ruling, Dec 20, 2026): Shoot damage
--- is priced into the healer output scalar, but a WandDps-only gain is not a
--- healing gain and must not trigger strict dominance on its own — two wands
--- with identical healing lines and a +0.1 WandDps step are about even, not
--- an upgrade. A WandDps LOSS still blocks dominance: it is not in the
--- ignored set, so strictStatRelation keeps counting it.
local function hasDominanceGain(winner, loser, ignoredWords, excludeWord)
  local seen = {}
  for _, side in ipairs({ winner, loser }) do
    if type(side) == "table" then
      for word in pairs(side) do
        if type(word) == "string" and not seen[word] then
          seen[word] = true
          if word ~= excludeWord and not (ignoredWords and ignoredWords[word]) then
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

function HA.gate(margin, band)
  if not num(margin) or not num(band) then return nil, nil end
  local sPos = margin > math.max(band, HA.FLOOR)
  local sNeg = margin < -band
  local state = "neu"
  if sPos then state = "pos" elseif sNeg then state = "neg" end
  return (sPos and "UPGRADE" or "NOT_UPGRADE"), state
end

--- The authority's answer for one pair (design §4, §7, §8), pure: no client
--- read, no totals augmentation (the model prices the totals `evaluate` was
--- handed).
---   Priced:   token ("UPGRADE" | "NOT_UPGRADE"), clause, detail, nil
---   Fallback: nil, nil, nil, fallback
---     fallback = { axis, word, cause, why, context, suffix, ignored }
function HA.decide(cand, eq, spec, totals, slotWord, tieCtx)
  if not HA.owns(spec, slotWord) then return nil, nil, nil, nil end

  local Healer = healerModel()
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
  if Healer ~= nil and type(Healer.CONTEXTS) == "table"
    and Healer.CONTEXTS[ctx] == nil then
    ctx = "leveling"
  end

  -- The words the model ignored (canonical Healer.UNMEASURED_ORDER); {} until a
  -- judge result carries them, and carried on a fallback record too.
  local Ignored = {}

  local mode = modeForSlot(slotWord)

  local function fallback(axis, cause, why)
    local word, suffix = nil, false
    if cause == "moves_unpriced" and Healer ~= nil then
      local ignoredWords
      word, ignoredWords = classifyMoved(candT, eqT, Healer, mode)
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

  if Healer == nil then
    return fallback(nil, "no_model", "the healer model is not loaded")
  end

  -- The model under the unmeasured class. The totals table is passed straight
  -- through: no augmentation, no client read.
  local okJ, j, jWhy, jCause = pcall(Healer.judge, candT, eqT, spec, totals, mode)
  if not okJ then return fallback("healing", "raise", tostring(j)) end
  if type(j) ~= "table" then
    return fallback("healing",
      type(jCause) == "string" and jCause or "refused",
      type(jWhy) == "string" and jWhy or "the healer model refused the pair")
  end
  if type(j.ignored) == "table" then Ignored = j.ignored end
  local spiritRegenUnmeasured = (j.spiritRegenUnmeasured == true)
  if not num(j.margin) or not num(j.band) then
    return fallback("healing", "no_output",
      "the healer model returned no usable margin")
  end

  -- The gate decides: the margin and the model's own band, never the judge's
  -- state (recorded as judgeState below). Strict dominance breaks an about-even
  -- tie when one side gains real healing throughput and loses zero stat words.
  local token, state = HA.gate(j.margin, j.band)
  if token == nil then
    return fallback("healing", "no_output",
      "the healer model returned no usable margin")
  end
  local dominance = nil
  if state == "neu" then
    local domIgnored, domExclude = nil, nil
    if mode == HEALER_STAT_STICK_MODE then
      domIgnored = STAT_STICK_DOMINANCE_IGNORED
    elseif mode == HEALER_WAND_MODE then
      domIgnored = WAND_DOMINANCE_IGNORED
      domExclude = "WandDps"
    end
    local candNoLoss, eqNoLoss = strictStatRelation(candT, eqT, domIgnored)
    if j.margin > DOMINANCE_EPS and candNoLoss
      and hasDominanceGain(candT, eqT, domIgnored, domExclude) then
      token, state, dominance = "UPGRADE", "pos", "upgrade"
    elseif j.margin < -DOMINANCE_EPS and eqNoLoss
      and hasDominanceGain(eqT, candT, domIgnored, domExclude) then
      token, state, dominance = "NOT_UPGRADE", "neg", "downgrade"
    end
  end

  -- The clause (S4 grammar, two tokens, never TRADE_OFF). The band rides the
  -- about-even clause only (F1): the one clause whose word would otherwise
  -- contradict its number.
  local pct = string.format("%+.1f%%", j.margin * 100)
  local clause
  if state == "pos" then
    clause = "healing " .. pct
  elseif state == "neg" then
    clause = "net loss (healing " .. pct .. ")"
  else
    clause = "about even (healing " .. pct .. " · band ±"
      .. string.format("%.1f%%", j.band * 100) .. ")"
  end
  -- S5 guardrail 2 (no silent judging): every ignored word is named at the END
  -- of the clause, inside the stored reason.
  clause = clause .. ignoredTail(Ignored, spiritRegenUnmeasured)

  local level = levelOf(spec, totals) or 60
  local bracket = nil
  local Models = type(pkg) == "table" and pkg.Models or nil
  local Threat = type(Models) == "table" and Models.Threat or nil
  if type(Threat) == "table" and type(Threat.bracketFor) == "function" then
    local okB, b = pcall(Threat.bracketFor, level)
    if okB and type(b) == "string" then bracket = b end
  end

  local gearComplete = nil
  if type(totals) == "table" and totals.gearComplete ~= nil then
    gearComplete = totals.gearComplete
  end

  local detail = {
    healerAuthority = {
      source = "healerAuthority",
      axis = "healing",
      upgrade = state == "pos",
      verdict = (state == "pos") and "Upgrade" or "Not an upgrade",
      state = state,
      dominance = dominance,
      context = ctx,
      weightsKey = ownedKey(spec) or weightsKeyOf(spec),
      level = level,
      bracket = bracket,
      margin = j.margin,
      band = j.band,
      bandSource = j.bandSource,
      ignored = Ignored,
      ignoredNote = ignoredNote(Ignored, spiritRegenUnmeasured),
      spiritRegenUnmeasured = spiritRegenUnmeasured or nil,
      judgeState = j.state,
      driving = j.driving,
      confidence = j.confidence,
      reason = j.reason,
      byContext = j.byContext,
      flip = j.flip,
      stamp = Healer.STAMP,
      traitMeta = (type(spec) == "table" and type(spec._traitMeta) == "table") and spec._traitMeta or nil,
      gearComplete = gearComplete,
      gearIncompleteWhy = (type(totals) == "table") and totals.gearIncompleteWhy or nil,
      buffed = (j.buffed == true) or (type(totals) == "table" and totals.buffed == true) or nil,
      truth = (type(totals) == "table" and type(totals.truth) == "table") and totals.truth or nil,
    },
  }
  if state == "neu" then
    local tc = type(tieCtx) == "table" and tieCtx or {}
    if tc.skip ~= true then
      local TB = tieBreakModel()
      if TB ~= nil and type(TB.resolveSingleTrack) == "function" then
        local isWep = (tc.isWeapon == true) and (mode ~= HEALER_STAT_STICK_MODE)
        local tb = TB.resolveSingleTrack({
          candStats = candT,
          eqStats = eqT,
          candName = tc.candName,
          wornName = tc.wornName,
          spec = spec,
          totals = totals,
          margin = j.margin,
          band = j.band,
          bandSource = j.bandSource,
          axisLabel = "healing",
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
        detail.healerAuthority.tieBreak = tb
      end
    end
  end
  return token, clause, detail, nil
end

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.Models.HealerAuthority = HA
end

-- Published for Verdict.evaluate (the thin hook reads it at CALL time, so
-- `Verdict.healerAuthority = nil` is the control run).
do
  local V = rawget(_G, "Verdict")
  if type(V) == "table" then V.healerAuthority = HA end
end

return HA
