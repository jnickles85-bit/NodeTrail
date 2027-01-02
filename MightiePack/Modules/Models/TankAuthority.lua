-- MightiePack / Models / TankAuthority — verdict core S2: the Tank authority.
--
-- WHAT IT IS. The approved verdict-core spec (§12.2 S2, design
-- `2026-12-16-s2-tank-authority-design.md`, extended to the remaining tank
-- keys by card t_48df0c04) gives the two tank models the verdict for a tank
-- profile's PRICED armour pairs. For a pair in scope (below) the answer is no
-- longer the priority ladder: it is the posture gate
-- `Threat.postureVerdict(posture, survivalAxis, threatAxis, context)` over
--   * the survival axis: `Tank.judge(..., { am1 = true })` (AM1 words + the
--     Seal of Fury absorb), and
--   * the threat axis:   `Threat.judge(...)` (the A7(b) threat opinion),
-- with the A2 rule as the verdict rule (a gain needs more than max(band, 0.5%),
-- a loss is decisive below -band, else about even). `Tank.judge`'s own `state`
-- (a symmetric 1% floor) is RECORDED in the detail and never read for the
-- verdict: the gate recomputes both states from the margins.
--
-- SCOPE — `owns(spec, slotWord)` (design §4.1): the class + weights key pair
-- is in `TA.OWNED_KEYS` (the eight tank keys the models carry: PALADIN and
-- WARRIOR `prot`, `prot_defensive`, `prot_offensive`, and DRUID `feral_bear`,
-- `feral_bear_offensive`; class FIRST — a key alone is not a profile) + a
-- string, non-weapon slot word + `Verdict.LEGACY_ORDER_DECIDES` false.
-- Design D1/D9 held the WARRIOR and DRUID bear keys on the ladder "until a
-- declared threat sheet exists": both sheets now exist in `Models/Threat.lua`
-- (kits `prot_warrior` and `prot_bear`, cards t_1ea9c8f2 / t_9c5ebc90) and the
-- survival model carries their declared-zero columns (`Tank.lua` AM1 P1, card
-- t_37ba809b), so the authority owns those five keys too. Every other
-- class/spec (PALADIN `holy`/`ret`, the caster / healer / physical lanes,
-- warrior `fury`/`arms`, druid `feral_cat`/`balance`/`resto`), weapon slots
-- (`main hand`, `ranged`) and a nil/absent slot word are NOT in scope and keep
-- today's ladder and legacy model seams byte-for-byte.
--
-- WORDS — a PRICED pair emits only the two spec words: `UPGRADE` or
-- `NOT_UPGRADE` (never TRADE_OFF). The reason is the gate's sentence with its
-- verdict lead-in ("Upgrade — " / "Not an upgrade — ") removed, so the shipped
-- surfaces that prepend the word render exactly the A7(b) §5 line.
--
-- FALLBACK — if either axis refuses, or the gate refuses, the ladder answers.
-- `decide` returns `nil, nil, nil, fallback` and Verdict.evaluate runs its own
-- cascade unchanged (the legacy model seams are suppressed for this scope so a
-- fallback pair is never re-judged by the 4-arg Tank judge). For a refused WORD
-- (`moves_unpriced`) Verdict.lua appends the A3 sentence
--   " — judged by priority — <word> not measured for tanks"
-- to the ladder's reason; structural refusals (no totals / secret / in combat /
-- no_band / no_output / moves_nothing) take the ladder with no sentence. The
-- cause always rides in `d.tankFallback`.
--
-- TAIL HONESTY (S5 fix, Bruce review): the ignored list is filtered through
-- `Threat.wordClass(word, level)` before it feeds the tail, `ignoredNote` and
-- the recorded `ignored` fields — a word the THREAT axis prices is dropped
-- (its gain is the line's own threat figure; naming it "not measured" would
-- contradict the number beside it). A word Threat refuses or declares zero
-- stays named. One filtered list, one source, for the answer and the fallback
-- record alike.
--
-- NO WEIGHTS, NO NEW CLIENT READ. This module never reads `Weights.lua`,
-- `WEIGHT_KEYS` or `WEIGHT_SCHEMA_ONLY`: it calls the two models' judges and
-- the pure posture gate. The Tank totals snapshot is the one the model already
-- took in this evaluate (`Tank._cachedTank`), or ONE `Tank.ReadTotals(spec)`
-- per epoch when there is none (the model's own cache/events serve the rest),
-- or `tank = {}` when no snapshot can be had so the model refuses
-- `incomplete_totals` instead of reading the client a second time. The Threat
-- model does no client read. A totals table that already carries `tank` costs
-- zero reads, and a secret totals table is passed through untouched.
--
-- Published as `Verdict.tankAuthority` (read at CALL time by Verdict.evaluate,
-- so a spec can set `Verdict.tankAuthority = nil` for a control run) and on
-- `pkg.Models.TankAuthority`.

local _, pkg = ...

local TA = {}
TA.name = "tankAuthority"
-- The owned class -> weights key pairs (design §4.1, D2; widened by card
-- t_48df0c04): every tank profile the Tank and Threat models carry — the three
-- Protection keys for PALADIN and for WARRIOR, and the two Feral (bear) keys
-- for DRUID. Keyed by CLASS first — WARRIOR.prot and PALADIN.prot, and
-- PALADIN.prot_defensive and WARRIOR.prot_defensive, are different profiles —
-- so both the class and the key must match. The one source of truth for what
-- this authority owns.
TA.OWNED_KEYS = {
  PALADIN = { prot = true, prot_defensive = true, prot_offensive = true },
  WARRIOR = { prot = true, prot_defensive = true, prot_offensive = true },
  DRUID = { feral_bear = true, feral_bear_offensive = true },
}
TA.DEFAULT_POSTURE = "balanced"

-- Weapon slots: generic ranged, wand, and off-hand weapons stay out of scope
-- for all tanks. A7(d) Phase 1A unlocks same-configuration main-hand weapons
-- for Bear Druid (2H / 1H at fixed 2.5 s form speed) and Prot Warrior (1H
-- same-config; 2H stays out because Prot Warrior is a shield kit). Phase 1B
-- unlocks 1H same-config weapons for Prot Paladin (2H stays out because Prot
-- Paladin is a shield kit). Phase 4 unlocks thrown / bow / gun / crossbow as
-- ranged stat sticks for Prot Warrior only (Prot Paladin and Bear Druid cannot
-- equip them and stay out). Callers pass mixed case, so compare lowercased.
local ALWAYS_OUT_SLOTS = { ranged = true, wand = true, ["off hand weapon"] = true }
local RELIC_CLASSES = { PALADIN = true, DRUID = true }
local PALADIN_WEAPON_SLOTS = { ["main hand"] = true, ["one-hand"] = true }
local WARRIOR_WEAPON_SLOTS = { ["main hand"] = true, ["one-hand"] = true }
local BEAR_WEAPON_SLOTS = { ["main hand"] = true, ["one-hand"] = true, ["two-hand"] = true }
local ALL_MODELED_WEAPON_SLOTS = { ["main hand"] = true, ["one-hand"] = true, ["two-hand"] = true }
local WARRIOR_RANGED_STAT_STICK_SLOTS = { thrown = true, bow = true, gun = true, crossbow = true }

local function num(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function verdictTable()
  local V = rawget(_G, "Verdict")
  if type(V) == "table" then return V end
  return nil
end

local function tankModel()
  local Models = type(pkg) == "table" and pkg.Models or nil
  local T = type(Models) == "table" and Models.Tank or nil
  if type(T) ~= "table" or type(T.judge) ~= "function" then return nil end
  return T
end

local function threatModel()
  local Models = type(pkg) == "table" and pkg.Models or nil
  local T = type(Models) == "table" and Models.Threat or nil
  if type(T) ~= "table" or type(T.judge) ~= "function"
    or type(T.postureVerdict) ~= "function" then
    return nil
  end
  return T
end

local function tieBreakModel()
  local Models = type(pkg) == "table" and pkg.Models or nil
  local TB = type(Models) == "table" and Models.TieBreak or nil
  if type(TB) == "table" then return TB end
  local V = verdictTable()
  if V ~= nil and type(V.tieBreak) == "table" then return V.tieBreak end
  return nil
end

-- The spec's weights key, resolved the way both models resolve their own
-- profile: the spec's own weightsKey first, then Verdict.weightsKeyFor.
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
-- TA.OWNED_KEYS (class FIRST — PALADIN prot and WARRIOR prot are different
-- profiles). Returns the key string the spec's own profile carries, or nil.
local function ownedKey(spec)
  if type(spec) ~= "table" then return nil end
  local byClass = TA.OWNED_KEYS[spec.class]
  if type(byClass) ~= "table" then return nil end
  local key = weightsKeyOf(spec)
  if key ~= nil and byClass[key] == true then return key end
  return nil
end

local function isModeledWeaponSlot(spec, slotWord)
  if type(spec) ~= "table" or type(slotWord) ~= "string" then return false end
  local low = slotWord:lower()
  if spec.class == "PALADIN" then return PALADIN_WEAPON_SLOTS[low] == true end
  if spec.class == "DRUID" then return BEAR_WEAPON_SLOTS[low] == true end
  if spec.class == "WARRIOR" then return WARRIOR_WEAPON_SLOTS[low] == true end
  return false
end

local function isRangedStatStickSlot(spec, slotWord)
  return type(spec) == "table" and spec.class == "WARRIOR"
    and type(slotWord) == "string"
    and WARRIOR_RANGED_STAT_STICK_SLOTS[slotWord:lower()] == true
end

--- True when the Tank authority owns this pair (design §4.1 + A7(d) Phase 1A/4):
--- a class + weights key pair in TA.OWNED_KEYS + an in-scope slot word + the
--- legacy order comparator switched off. Read at call time.
function TA.owns(spec, slotWord)
  if ownedKey(spec) == nil then return false end
  if type(slotWord) ~= "string" then return false end
  local low = slotWord:lower()
  if ALWAYS_OUT_SLOTS[low] then return false end
  if ALL_MODELED_WEAPON_SLOTS[low] and not isModeledWeaponSlot(spec, low) then
    return false
  end
  local V = verdictTable()
  if V ~= nil and V.LEGACY_ORDER_DECIDES == true then return false end
  if WARRIOR_RANGED_STAT_STICK_SLOTS[low] then
    return spec.class == "WARRIOR"
  end
  if low == "relic" then
    return RELIC_CLASSES[spec.class] == true
  end
  return true
end

-- The posture in force for this pair: the spec's `tankPosture`, normalised by
-- the gate's OWN alias table (one spelling of the aliases in the repo). Absent
-- or unrecognised reads as the gate's default — balanced.
local function resolvePosture(Threat, spec)
  local raw = type(spec) == "table" and spec.tankPosture or nil
  if type(raw) == "string" then
    local ok, probe = pcall(Threat.postureVerdict, raw, 0, 0, "dungeon")
    if ok and type(probe) == "table" and type(probe.posture) == "string" then
      return probe.posture
    end
  end
  return type(Threat.DEFAULT_POSTURE) == "string" and Threat.DEFAULT_POSTURE or TA.DEFAULT_POSTURE
end

--- A totals table the Tank model can price WITHOUT reading the client again
--- (the shadow's proven augmentation, moved here with the authority).
---   * totals not a table, or secret -> unchanged (the models refuse);
---   * totals already carries a tank table -> unchanged (no read);
---   * the model already holds a snapshot -> reuse `Tank._cachedTank`;
---   * otherwise ONE `Tank.ReadTotals(spec)` (the model's own cache/events
---     serve the rest of the epoch);
---   * no snapshot at all -> a shallow copy with `tank = {}`, so the model
---     refuses `incomplete_totals` instead of reading the client again.
local function withTankTotals(spec, totals)
  if type(totals) ~= "table" then return totals end
  if totals.secret == true then return totals end
  if type(totals.tank) == "table" then return totals end
  local Tank = tankModel()
  if Tank == nil or type(Tank.ReadTotals) ~= "function" then return totals end
  local snap = Tank._cachedTank
  if type(snap) ~= "table" then
    local ok, res = pcall(Tank.ReadTotals, spec)
    if ok and type(res) == "table" then snap = res end
  end
  local copy = {}
  for k, v in pairs(totals) do copy[k] = v end
  copy.tank = type(snap) == "table" and snap or {}
  return copy
end

-- The level the models use: totals.level, then spec.level, then 60 (the
-- default both judges fall back to).
local function levelOf(spec, totals)
  if type(totals) == "table" and num(totals.level) then return totals.level end
  if type(spec) == "table" and num(spec.level) then return spec.level end
  return nil
end

--- The weights an owned tank's armour pair is measured against, for the
--- Upgrades panel (S4). Pure: no totals, no judge, no client read.
--- Returns { mode = "bracket", bracket = "45-49", level = 48, weightsKey =
--- <the spec's own key> } — no `posture` field (posture is live for the tank
--- keys, design D12) — or nil when the ladder decides (any spec the authority
--- does not own).
function TA.weightsFor(spec)
  local ok, owned = pcall(TA.owns, spec, "chest")
  if not ok or not owned then return nil end
  local key = ownedKey(spec)
  if key == nil then return nil end
  local Models = type(pkg) == "table" and pkg.Models or nil
  local Threat = type(Models) == "table" and Models.Threat or nil
  if type(Threat) ~= "table" or type(Threat.bracketFor) ~= "function" then return nil end
  local level = levelOf(spec, nil) or 60
  local okB, bracket = pcall(Threat.bracketFor, level)
  if not okB or type(bracket) ~= "string" then return nil end
  return { mode = "bracket", bracket = bracket, level = level, weightsKey = key }
end

-- Strict raw-stat dominance fence: checks every parsed stat word (including
-- Armor, Stamina, and unmeasured stats) except words explicitly listed in
-- `ignoredWords`.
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

-- The moved words of the pair, sorted alphabetically (one deterministic order:
-- survival first, then threat, on the same list).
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

-- S5: the Tank mode the authority judges under — AM1 words + the unmeasured
-- class (the 16 non-weapon words the survival axis ignores and NAMES on the
-- verdict line; Tank.lua UNMEASURED_ORDER). One table for the judge AND the
-- `refusedWord` walk: the walk must classify under the same mode the judge ran
-- under or an ignored word would be named as a weapon pair's refusing word.
local TANK_MODE = { am1 = true, unmeasured = true }
local TANK_WEAPON_MODE = { am1 = true, unmeasured = TANK_MODE.unmeasured, modeledWeapon = true }
local THREAT_WEAPON_MODE = { modeledWeapon = true }
local TANK_RANGED_STAT_STICK_MODE = { am1 = true, unmeasured = TANK_MODE.unmeasured, rangedStatStick = true }
local THREAT_RANGED_STAT_STICK_MODE = { rangedStatStick = true }
local BEAR_WEAPON_DOMINANCE_IGNORED = { WeaponSpeed = true }
local RANGED_STAT_STICK_DOMINANCE_IGNORED = { WeaponDps = true, RangedDps = true, WeaponSpeed = true }

local function tankModeFor(spec, slotWord)
  if isRangedStatStickSlot(spec, slotWord) then
    return TANK_RANGED_STAT_STICK_MODE
  end
  if isModeledWeaponSlot(spec, slotWord) then
    return TANK_WEAPON_MODE
  end
  return TANK_MODE
end

local function threatModeFor(spec, slotWord)
  if isRangedStatStickSlot(spec, slotWord) then
    return THREAT_RANGED_STAT_STICK_MODE
  end
  if isModeledWeaponSlot(spec, slotWord) then
    return THREAT_WEAPON_MODE
  end
  return nil
end

local function shallowCopyMode(m)
  if type(m) ~= "table" then return nil end
  local copy = {}
  for k, v in pairs(m) do copy[k] = v end
  return copy
end

--- Read-only mode tables for `(spec, slotWord, weaponMeta)` (used by ProofInspector).
function TA.ModeForSlot(spec, slotWord, weaponMeta)
  return {
    tankMode = shallowCopyMode(tankModeFor(spec, slotWord)),
    threatMode = shallowCopyMode(threatModeFor(spec, slotWord)),
  }
end

-- The first moved word the refusing axis does not measure (the A3 sentence's
-- word). Walked through the models' own classifiers — never parsed out of the
-- models' English `why`.
local function refusedWord(axis, cand, eq, spec, totals, Tank, Threat, tankMode, threatMode)
  local words = movedWords(cand, eq)
  local level = levelOf(spec, totals) or 60
  local tm = tankMode or TANK_MODE
  for _, word in ipairs(words) do
    if axis == "survival" then
      local cls = nil
      if type(Tank.wordClass) == "function" then
        local ok, c = pcall(Tank.wordClass, word, spec, level, tm)
        if ok then cls = c end
      end
      if cls == nil then return word end
    else
      if type(Threat.wordClass) == "function" then
        local ok, cls = pcall(Threat.wordClass, word, level, spec, threatMode)
        if ok and cls == "refused" then return word end
      end
    end
  end
  return nil
end

--- S5 — the ignored-word note and its parenthesised tail. Empty list -> nil/"".
--- Labels come from Verdict.orderStatLabel (one label table for the repo);
--- order is the list's own (Tank.UNMEASURED_ORDER); no "and", never pluralised.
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
  return table.concat(labels, ", ") .. " not measured for tanks"
end

local function ignoredTail(list)
  local note = ignoredNote(list)
  if note == nil then return "" end
  return " (" .. note .. ")"
end

--- S5 tail honesty (Bruce review): a word the THREAT axis prices is not
--- "not measured" — its gain is the line's own threat figure, so naming it in
--- the tail contradicts the number beside it. Drop every word
--- `Threat.wordClass(word, level)` classifies as "priced"; a word Threat
--- refuses or declares zero stays named (the survival axis still did not
--- measure it). Order is the list's own (Tank.UNMEASURED_ORDER).
local function dropThreatPriced(Threat, list, level, spec, threatMode)
  if type(list) ~= "table" then return {} end
  local out = {}
  for i = 1, #list do
    local word = list[i]
    local drop = false
    if type(word) == "string" and type(Threat.wordClass) == "function" then
      local ok, cls = pcall(Threat.wordClass, word, level, spec, threatMode)
      if ok and cls == "priced" then drop = true end
    end
    if not drop then out[#out + 1] = word end
  end
  return out
end

--- The authority's answer for one pair (design §3.3), pure apart from the one
--- permitted `Tank.ReadTotals` snapshot (see withTankTotals).
---   Priced:   token ("UPGRADE" | "NOT_UPGRADE"), clause, detail, nil
---   Fallback: nil, nil, nil, fallback
---     fallback = { axis, word, cause, why, posture, suffix }
function TA.decide(cand, eq, spec, totals, slotWord, tieCtx)
  if not TA.owns(spec, slotWord) then return nil, nil, nil, nil end

  local Tank = tankModel()
  local Threat = threatModel()
  local posture = Threat ~= nil and resolvePosture(Threat, spec) or TA.DEFAULT_POSTURE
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

  local rangedStatStick = isRangedStatStickSlot(spec, slotWord)
  local modeledWeapon = isModeledWeaponSlot(spec, slotWord)
  local tankMode = tankModeFor(spec, slotWord)
  local threatMode = threatModeFor(spec, slotWord)

  -- S5: the words the survival axis ignored (canonical Tank.UNMEASURED_ORDER);
  -- {} until a judge result carries them, and carried on a fallback record too.
  local Ignored = {}

  local function fallback(axis, cause, why)
    local word, suffix = nil, false
    if cause == "moves_unpriced" and axis ~= nil and Tank ~= nil and Threat ~= nil then
      word = refusedWord(axis, candT, eqT, spec, totals, Tank, Threat, tankMode, threatMode)
      suffix = word ~= nil
    end
    return nil, nil, nil, {
      axis = axis,
      word = word,
      cause = cause,
      why = why,
      posture = posture,
      suffix = suffix,
      ignored = Ignored,
    }
  end

  if Tank == nil or Threat == nil then
    return fallback(nil, "no_model", "the tank survivability or threat model is not loaded")
  end

  local tankTotals = withTankTotals(spec, totals)
  local level = levelOf(spec, totals) or 60

  -- Survival axis: the Tank model under AM1 (words + Seal of Fury absorb) and
  -- the unmeasured word class (S5: ignored and named, never blocking).
  local okS, s, sWhy, sCause = pcall(Tank.judge, candT, eqT, spec, tankTotals, tankMode)
  if not okS then return fallback("survival", "raise", tostring(s)) end
  if type(s) ~= "table" then
    return fallback("survival",
      type(sCause) == "string" and sCause or "refused",
      type(sWhy) == "string" and sWhy
        or "the tank survivability model refused the pair")
  end
  -- S5 tail honesty: one filtered list feeds the tail, ignoredNote and both
  -- recorded `ignored` fields — a word the Threat axis priced is dropped.
  if type(s.ignored) == "table" then
    Ignored = dropThreatPriced(Threat, s.ignored, level, spec, threatMode)
  end
  if not num(s.margin) or not num(s.band) then
    return fallback("survival", "no_output",
      "the tank survivability model returned no usable margin")
  end

  -- Threat axis: the A7(b) threat opinion on the same totals (no client read).
  local okT, t, tWhy, tCause = pcall(Threat.judge, candT, eqT, spec, tankTotals, threatMode)
  if not okT then return fallback("threat", "raise", tostring(t)) end
  if type(t) ~= "table" then
    return fallback("threat",
      type(tCause) == "string" and tCause or "refused",
      type(tWhy) == "string" and tWhy or "the tank threat model refused the pair")
  end
  if not num(t.margin) or not num(t.band) then
    return fallback("threat", "no_output",
      "the tank threat model returned no usable margin")
  end

  -- The posture gate decides: margins and bands, never the judges' states.
  -- Pass the strict raw-stat relation so posture-respecting dominance can
  -- break a zero-loss tie without overriding posture or Armor regressions.
  -- Phase 1A/1B/4 dominance composition: Prot Warrior ranged stat sticks
  -- ignore WeaponDps, RangedDps, and WeaponSpeed (Armor stays strictly fenced);
  -- Bear modeled weapons ignore WeaponSpeed only (fixed 2.5 s form speed;
  -- WeaponDps stays fenced); Prot Warrior and Prot Paladin modeled 1H weapons
  -- ignore neither.
  local ctx = (type(s.context) == "string" and s.context)
    or (type(spec) == "table" and type(spec.context) == "string" and spec.context)
    or "leveling"
  local domIgnored = nil
  if rangedStatStick then
    domIgnored = RANGED_STAT_STICK_DOMINANCE_IGNORED
  elseif modeledWeapon and type(spec) == "table" and spec.class == "DRUID" then
    domIgnored = BEAR_WEAPON_DOMINANCE_IGNORED
  end
  local candNoLoss, eqNoLoss = strictStatRelation(candT, eqT, domIgnored)
  local okG, gate, gWhy, gCause = pcall(Threat.postureVerdict, posture,
    { margin = s.margin, band = s.band },
    { margin = t.margin, band = t.band }, ctx,
    {
      candNoLoss = candNoLoss,
      eqNoLoss = eqNoLoss,
      isWeaponPair = modeledWeapon,
      kit = t.kit,
      level = num(t.level) and t.level or level,
    })
  if not okG then return fallback(nil, "raise", tostring(gate)) end
  if type(gate) ~= "table" then
    return fallback(nil,
      type(gCause) == "string" and gCause or "bad_posture",
      type(gWhy) == "string" and gWhy or "the posture gate refused the pair")
  end

  local token = gate.upgrade and "UPGRADE" or "NOT_UPGRADE"
  -- The clause: the gate's sentence minus its verdict lead-in.
  local sentence = type(gate.reason) == "string" and gate.reason or ""
  local lead = tostring(gate.verdict or "") .. " — "
  local clause = sentence
  if #lead > 0 and clause:sub(1, #lead) == lead then
    clause = clause:sub(#lead + 1)
  end
  -- S5 guardrail 2 (no silent judging): every ignored word is named at the END
  -- of the clause, inside the stored reason — so the tooltip, the Upgrades row,
  -- the fold alt line and /up diag all carry it with zero UI edits.
  clause = clause .. ignoredTail(Ignored)

  local gearComplete = nil
  if type(tankTotals) == "table" and tankTotals.gearComplete ~= nil then
    gearComplete = tankTotals.gearComplete
  end

  local detail = {
    tankAuthority = {
      source = "tankAuthority",
      posture = gate.posture or posture,
      upgrade = gate.upgrade == true,
      verdict = gate.verdict,
      dominance = gate.dominance,
      context = ctx,
      weightsKey = ownedKey(spec),
      level = level,
      bracket = t.bracket,
      ignored = Ignored,
      ignoredNote = ignoredNote(Ignored),
      traitMeta = (type(spec) == "table" and type(spec._traitMeta) == "table") and spec._traitMeta or nil,
      gearComplete = gearComplete,
      gearIncompleteWhy = (type(tankTotals) == "table") and tankTotals.gearIncompleteWhy or nil,
      buffed = (s.buffed == true) or (type(tankTotals) == "table" and tankTotals.buffed == true) or nil,
      truth = (type(tankTotals) == "table" and type(tankTotals.truth) == "table") and tankTotals.truth or nil,
      survival = {
        margin = s.margin,
        band = s.band,
        bandSource = s.bandSource,
        confidence = s.confidence,
        state = gate.sState,
        judgeState = s.state,
        driving = s.driving,
        reason = s.reason,
        byContext = s.byContext,
        stamp = Tank.STAMP,
      },
      threat = {
        margin = t.margin,
        band = num(gate.tBand) and gate.tBand or t.band,
        rawBand = (gate.tBandCapped == true) and t.band or nil,
        bandSource = (gate.tBandCapped == true)
          and ((type(t.bandSource) == "string" and t.bandSource ~= "")
            and (t.bandSource .. " (capped at declared 2.5% weapon-pair band)")
            or "declared 2.5% weapon-pair band cap")
          or t.bandSource,
        confidence = t.confidence,
        state = gate.tState,
        judgeState = t.state,
        driving = type(t.driving) == "string" and t.driving or "none",
        pricedMove = t.pricedMove == true,
        reason = t.reason,
        byContext = t.byContext,
        stamp = t.stamp,
        levelingWeaponShare = (t.levelingWeaponShareApplied == true)
          and Threat.LEVELING_WEAPON_THREAT_SHARE or nil,
      },
    },
  }
  if not gate.upgrade and not gate.sNeg and not gate.tNeg
    and not (gate.sPos and gate.tNeg) and not (gate.sNeg and gate.tPos) then
    local tc = type(tieCtx) == "table" and tieCtx or {}
    if tc.skip ~= true then
      local TB = tieBreakModel()
      if TB ~= nil and type(TB.resolveTank) == "function" then
        local tb = TB.resolveTank({
          candStats = candT,
          eqStats = eqT,
          candName = tc.candName,
          wornName = tc.wornName,
          spec = spec,
          totals = tankTotals,
          posture = gate.posture or posture,
          sMargin = s.margin,
          sBand = s.band,
          sBandSource = s.bandSource,
          tMargin = t.margin,
          tBand = detail.tankAuthority.threat.band,
          tBandSource = detail.tankAuthority.threat.bandSource,
          ignored = Ignored,
          setPlan = tc.setPlan,
          postAblation = tc.postAblation,
          hasEffectSetBonus = tc.hasEffectSetBonus,
          candProc = tc.candProc,
          eqProc = tc.eqProc,
        })
        detail.tieBreak = tb
        detail.tankAuthority.tieBreak = tb
      end
    end
  end
  return token, clause, detail, nil
end

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.Models.TankAuthority = TA
end

-- Published for Verdict.evaluate (the thin hook reads it at CALL time, so
-- `Verdict.tankAuthority = nil` is the control run).
do
  local V = rawget(_G, "Verdict")
  if type(V) == "table" then V.tankAuthority = TA end
end

return TA
