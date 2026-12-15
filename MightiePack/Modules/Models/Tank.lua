-- MightiePack / Models / Tank — Tank Survivability Counterfactual Arbitration Model.
--
-- Phase 3 PR #2: extends Touchstone's finite-difference + parameter-uncertainty
-- error-band methodology to all 3 tank classes / 8 tank profiles:
--   * Paladin: prot, prot_defensive, prot_offensive
--   * Warrior: prot, prot_defensive, prot_offensive
--   * Druid:   feral_bear, feral_bear_offensive
--
-- Closed-form finite-difference survivability model:
--   HP(T)          = hpMax + dStamina * hpPerStamina      (15 on Forever, Dec 1 hotfix)
--   Mit(T)         = min(0.75, Armor / (Armor + 400 + 85 * attackerLevel))
--   EH(T)          = HP(T) / ((1 - Mit(T)) * (1 + critTaken% * critSpikeWeight))
--   critTaken(T)   = max(0, 5.0 + 0.04 * (5 * attackerLevel - Defense))   (0% at 440 vs L63!)
--   Avoid(T)       = Miss + Dodge + Parry                 (Bear: no Parry)
--   BlockRed(T)    = BlockChance% * min(0.50, BlockValue / bossSwing)     (Shield tanks only)
--   TTD(T)         = EH(T) / ((1 - Avoid) * (1 - BlockRed))
--   M(T)           = EH(T)^wEH * TTD(T)^(1 - wEH)         (wEH = 0.50, perturbed 0.35..0.65)
--   margin         = (M(T') - M(T)) / M(T)
--
-- Fail-closed honesty:
--   * Threat/caster stats (SpellPower, Hit, Expertise, Crit, Haste, AttackPower,
--     Intellect, WeaponDps) are NOT priced by a pure survivability model and are
--     refused (`moves_unpriced`), so threat-vs-survival pairs stay honest TRADE_OFFs.
--   * Out-of-combat live reader (`ReadTotals`) screens every return with issecretvalue
--     and returns the cached snapshot during combat lockdown.
--   * Plugs directly into `Verdict.models` with ZERO edits to vendored files.

local _, pkg = ...

local T = {}
T.name = "tank"
T.ENABLED = true
T.FLOOR = 0.01
-- Fix 2 (audit 2026-12-15): the survivability model may DEMOTE an order-walk
-- Upgrade to Trade-off when it priced every word the pair moved and its answer
-- is decisive (Verdict.modelVetoUpgrade). Veto only; never promotes.
T.VETO_UPGRADE = true

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.Models.Tank = T
end

-- ── Class / spec tank profiles ────────────────────────────────────────────
-- canParry / canBlock: plate+shield tanks parry & block; Bear does neither.
-- agiPerDodge60: Agility per 1% Dodge at level 60 (scales by level/60).
-- strPerBV: Block Value per Strength (0.05 = 20 Str per 1 BV for shield tanks).
-- ehWeight: nominal blend weight on Effective Health vs sustained TTD.
T.SPEC_PROFILES = {
  PALADIN = {
    prot           = { canParry = true,  canBlock = true,  agiPerDodge60 = 20, strPerBV = 0.05, ehWeight = 0.50 },
    prot_defensive = { canParry = true,  canBlock = true,  agiPerDodge60 = 20, strPerBV = 0.05, ehWeight = 0.55 },
    prot_offensive = { canParry = true,  canBlock = true,  agiPerDodge60 = 20, strPerBV = 0.05, ehWeight = 0.45 },
  },
  WARRIOR = {
    prot           = { canParry = true,  canBlock = true,  agiPerDodge60 = 20, strPerBV = 0.05, ehWeight = 0.50 },
    prot_defensive = { canParry = true,  canBlock = true,  agiPerDodge60 = 20, strPerBV = 0.05, ehWeight = 0.55 },
    prot_offensive = { canParry = true,  canBlock = true,  agiPerDodge60 = 20, strPerBV = 0.05, ehWeight = 0.45 },
  },
  DRUID = {
    feral_bear           = { canParry = false, canBlock = false, agiPerDodge60 = 20, strPerBV = 0, ehWeight = 0.55 },
    feral_bear_offensive = { canParry = false, canBlock = false, agiPerDodge60 = 20, strPerBV = 0, ehWeight = 0.45 },
  },
}

-- Context attacker-level offset and nominal unmitigated melee swing at L60.
T.CONTEXTS = {
  leveling = { key = "leveling", label = "Leveling", levelOffset = 0, swing60 = 180  },
  dungeon  = { key = "dungeon",  label = "Dungeon",  levelOffset = 2, swing60 = 450  },
  raid     = { key = "raid",     label = "Raid",     levelOffset = 3, swing60 = 1400 },
}
T.CONTEXT_ORDER = { "leveling", "dungeon", "raid" }

-- Parser rating units matching Verdict.statTable (verified via Verdict.ratingFromPercent).
T.DODGE_RATING_PER_PCT = 12
T.PARRY_RATING_PER_PCT = 15
T.BLOCK_RATING_PER_PCT = 5
T.DEFAULT_HP_PER_STAMINA = 15 -- Forever Dec 1, 2026 hotfix

T.PERTURB = {
  ehWeightDelta   = 0.15, -- e.g. 0.50 -> 0.35 / 0.65
  critSpikeLow    = 1.00, -- pure expected average crit damage (2x)
  critSpikeHigh   = 2.25, -- burst-death spike weight when uncrittable cap is broken
  swingScale      = 0.25, -- +/-25% boss swing size (affects Block Value share)
  levelScale      = 0.30, -- +/-30% Agi->Dodge extrapolation away from 60
}

-- BonusArmor is flat armour from a shield/consumable/attachment line, and the
-- tank model's armour->survivability term prices it exactly like Armor.
local PRICED_SHIELD = {
  Stamina = true, Armor = true, BonusArmor = true, Defense = true,
  Dodge = true, Parry = true, Block = true, BlockChance = true,
  Agility = true, Strength = true,
}
local PRICED_BEAR = {
  Stamina = true, Armor = true, BonusArmor = true, Defense = true,
  Dodge = true, Agility = true,
}

local function num(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

-- Combat read (S4-01): delegates to the pack's one fail-closed helper,
-- pkg.InCombat (Core.lua). The local body below answers only when Core.lua
-- never loaded (a bare spec harness); it keeps the same fail-closed
-- polarity -- a throwing read counts as combat.
local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn)
  if not ok or res then return true end
  return false
end

local function resolveProfile(spec)
  if type(spec) ~= "table" or type(spec.class) ~= "string" then return nil, nil end
  local byClass = T.SPEC_PROFILES[spec.class]
  if type(byClass) ~= "table" then return nil, nil end
  local key = spec.weightsKey
  if type(key) ~= "string" then
    local V = rawget(_G, "Verdict")
    if type(V) == "table" and type(V.weightsKeyFor) == "function" then
      local ok, wk = pcall(V.weightsKeyFor, spec)
      if ok and type(wk) == "string" then key = wk end
    end
  end
  if type(key) ~= "string" then return nil, nil end
  return byClass[key], key
end

--- True when this model owns the given spec (Prot Pal/War or Feral Bear).
function T.applies(spec)
  local prof = resolveProfile(spec)
  return prof ~= nil
end

-- ── Out-of-combat live tank totals reader ─────────────────────────────────
T._cachedTank = nil
T._lastReason = nil

--- Read live tank survivability totals out of combat (pcall + issecretvalue).
--- Returns `{ hpMax, armor, defense, dodge, parry, blockChance, blockValue, hpPerStamina, level }` or nil.
function T.ReadTotals(spec)
  if inCombat() then
    if T._cachedTank == nil then T._lastReason = "combat" end
    return T._cachedTank
  end
  local prof = resolveProfile(spec)

  local secretField = nil
  local function readRequired(v, fieldName)
    if safeIsSecret(v) then secretField = secretField or fieldName; return nil end
    if num(v) then return v end
    return nil
  end
  local function readOptional(v)
    if safeIsSecret(v) then return nil end
    if num(v) then return v end
    return nil
  end

  local hpMax = nil
  local hpFn = rawget(_G, "UnitHealthMax")
  if type(hpFn) == "function" then
    local ok, hp = pcall(hpFn, "player")
    if ok then hpMax = readRequired(hp, "hp") end
  end

  local armor = nil
  local armFn = rawget(_G, "UnitArmor")
  if type(armFn) == "function" then
    local ok, baseA, effA = pcall(armFn, "player")
    if ok then
      if effA ~= nil then
        armor = readRequired(effA, "armor")
      else
        armor = readRequired(baseA, "armor")
      end
    end
  end

  local level = nil
  local lvlFn = rawget(_G, "UnitLevel")
  if type(lvlFn) == "function" then
    local ok, v = pcall(lvlFn, "player")
    if ok then level = readOptional(v) end
  end

  local defense = nil
  local V = rawget(_G, "Verdict")
  if type(V) == "table" and type(V.playerDefenseSkill) == "function" then
    local ok, def = pcall(V.playerDefenseSkill)
    -- Through readOptional, like the fallbacks below (audit F10):
    -- this read used num() alone, so a secret defense value passed
    -- as a healthy number and satisfied a REQUIRED field while its
    -- screened siblings refused. A secret read now falls through
    -- to the UnitDefense shapes, and to no snapshot at all.
    if ok then
      local d = readOptional(def)
      if d ~= nil and d > 0 then defense = d end
    end
  end
  if defense == nil then
    local defFn = rawget(_G, "UnitDefense")
    if type(defFn) == "function" then
      local ok, baseD, modD = pcall(defFn, "player")
      if ok then
        local b = readOptional(baseD)
        local m = readOptional(modD)
        if b ~= nil and b > 0 then defense = b + (m or 0) end
      end
    end
  end
  if defense == nil then
    -- Forever 16001 exposes UnitDefenseSkill("player") (Diagnostics.lua / Probe.lua)
    local dsFn = rawget(_G, "UnitDefenseSkill")
    if type(dsFn) == "function" then
      local ok, baseD, modD = pcall(dsFn, "player")
      if ok then
        local b = readOptional(baseD)
        local m = readOptional(modD)
        if b ~= nil and b > 0 then defense = b + (m or 0) end
      end
    end
  end
  if defense == nil and num(level) and level > 0 then
    -- Fallback when neither UnitDefense nor UnitDefenseSkill answered:
    -- only compute 5 * level + crBonus when GetCombatRatingBonus actually
    -- returns a valid number (fail closed to def=nil if all three APIs are absent).
    local crFn = rawget(_G, "GetCombatRatingBonus")
    local crIdx = rawget(_G, "CR_DEFENSE_SKILL")
    if type(crIdx) ~= "number" then crIdx = 2 end
    if type(crFn) == "function" then
      local ok, v = pcall(crFn, crIdx)
      if ok then
        local n = readOptional(v)
        if n ~= nil and n >= 0 then
          defense = 5 * level + n
        end
      end
    end
  end

  local dodge, parry, blockChance, blockValue = 0, 0, 0, 0
  local dodgeFn = rawget(_G, "GetDodgeChance")
  if type(dodgeFn) == "function" then
    local ok, v = pcall(dodgeFn)
    if ok then local n = readOptional(v); if n ~= nil then dodge = n end end
  end
  if type(prof) ~= "table" or prof.canParry then
    local parryFn = rawget(_G, "GetParryChance")
    if type(parryFn) == "function" then
      local ok, v = pcall(parryFn)
      if ok then local n = readOptional(v); if n ~= nil then parry = n end end
    end
  end
  if type(prof) ~= "table" or prof.canBlock then
    local bcFn = rawget(_G, "GetBlockChance")
    if type(bcFn) == "function" then
      local ok, v = pcall(bcFn)
      if ok then local n = readOptional(v); if n ~= nil then blockChance = n end end
    end
    local bvFn = rawget(_G, "GetShieldBlock")
    if type(bvFn) == "function" then
      local ok, v = pcall(bvFn)
      if ok then local n = readOptional(v); if n ~= nil then blockValue = n end end
    end
  end

  local hpPerSta = T.DEFAULT_HP_PER_STAMINA
  local hpsFn = rawget(_G, "UnitHPPerStamina")
  if type(hpsFn) == "function" then
    local ok, v = pcall(hpsFn, "player")
    if ok then local n = readOptional(v); if n ~= nil and n > 0 then hpPerSta = n end end
  end

  if secretField ~= nil then
    T._lastReason = "secret:" .. secretField
    return nil
  end
  if not num(hpMax) or hpMax <= 0 then
    T._lastReason = "hp=nil"
    return nil
  end
  if not num(armor) or armor < 0 then
    T._lastReason = "armor=nil"
    return nil
  end
  if not num(defense) or defense <= 0 then
    T._lastReason = "def=nil"
    return nil
  end
  T._lastReason = nil
  local snap = {
    hpMax = hpMax,
    armor = armor,
    defense = defense,
    dodge = dodge,
    parry = parry,
    blockChance = blockChance,
    blockValue = blockValue,
    hpPerStamina = hpPerSta,
    level = level,
  }
  T._cachedTank = snap
  return snap
end

-- ── Refusal ladder (fail-closed) ──────────────────────────────────────────
local function resolveTankTotals(spec, totals)
  if type(totals) ~= "table" then return nil, "no totals: the model needs the character's own numbers", "no_totals" end
  if totals.secret == true then return nil, "totals are secret: the client would not hand them over", "secret_totals" end
  local tk = type(totals.tank) == "table" and totals.tank or nil
  if tk == nil then
    tk = T.ReadTotals(spec)
  end
  if type(tk) ~= "table" then
    return nil, "tank totals are incomplete: hpMax, armor and defense are required", "incomplete_totals"
  end
  if not num(tk.hpMax) or tk.hpMax <= 0 then
    return nil, "tank totals are incomplete: hpMax is not positive", "incomplete_totals"
  end
  if not num(tk.armor) or tk.armor < 0 then
    return nil, "tank totals are incomplete: armor is not a number", "incomplete_totals"
  end
  if not num(tk.defense) or tk.defense <= 0 then
    return nil, "tank totals are incomplete: defense is not positive", "incomplete_totals"
  end
  return tk, nil, nil
end

local function checkPair(cand, eq, prof)
  local pricedSet = prof.canBlock and PRICED_SHIELD or PRICED_BEAR
  local moved, unpriced = false, nil
  local seen = {}
  for _, side in ipairs({ cand, eq }) do
    for word in pairs(side) do
      if type(word) == "string" and not seen[word] then
        seen[word] = true
        local cv = num(cand[word]) and cand[word] or 0
        local ev = num(eq[word]) and eq[word] or 0
        if cv ~= ev then
          moved = true
          if not pricedSet[word] then
            unpriced = unpriced or word
          end
        end
      end
    end
  end
  if not moved then return "the pair moves nothing: there is no trade to arbitrate", "moves_nothing" end
  if unpriced ~= nil then
    return "the pair moves " .. unpriced .. ", which the tank survivability model does not price", "moves_unpriced"
  end
  return nil, nil
end

-- ── Core finite-difference survivability output M(T) ──────────────────────
local function delta(cand, eq, word)
  return (num(cand[word]) and cand[word] or 0) - (num(eq[word]) and eq[word] or 0)
end

local function armorMitigation(armor, attackerLevel, mitFn)
  if armor < 0 then armor = 0 end
  if type(mitFn) == "function" then
    local ok, m = pcall(mitFn, armor)
    if ok and num(m) and m >= 0 and m < 0.95 then
      return m
    end
  end
  local denom = armor + 400 + 85 * attackerLevel
  if denom <= 0 then return 0 end
  local m = armor / denom
  if m > 0.75 then m = 0.75 end
  return m
end

local function computeOutput(tk, prof, ctx, d, p, mitFn)
  p = p or {}
  local level = num(tk.level) and tk.level or 60
  local attackerLevel = level + ctx.levelOffset
  local hpPerSta = num(tk.hpPerStamina) and tk.hpPerStamina or T.DEFAULT_HP_PER_STAMINA

  local hp = tk.hpMax + d.dStamina * hpPerSta
  if hp <= 0 then return nil end

  -- Classic/Forever: +1 Agility also grants +2 Armor
  local armor = tk.armor + d.dArmor + d.dAgi * 2
  if armor < 0 then armor = 0 end
  local mit = armorMitigation(armor, attackerLevel, mitFn)
  local armorFactor = 1 - mit
  if armorFactor <= 0 then return nil end
  local ehBase = hp / armorFactor

  local defSkill = tk.defense + d.dDefense
  if defSkill < 1 then defSkill = 1 end

  -- Crit chance taken: 5.0 + 0.04 * (5 * attackerLevel - defSkill), floored at 0%
  -- Exact 440 cap vs L63 Raid Boss (5 * 63 = 315; 5.0 + 0.04*(315-440) = 0.0%).
  -- Boss crits hit for 2x damage and cut straight into burst-spike Effective Health,
  -- so critFactor penalizes both spike EH and sustained TTD.
  local critTakenPct = 5.0 + 0.04 * (5 * attackerLevel - defSkill)
  if critTakenPct < 0 then critTakenPct = 0 end
  local critSpikeWeight = p.critSpikeWeight or 1.60
  local critFactor = 1 + (critTakenPct / 100) * critSpikeWeight
  local eh = ehBase / critFactor

  -- Avoidance: Miss + Dodge + Parry (each +1 Defense adds 0.04% per available table roll)
  local agiPerDodge = prof.agiPerDodge60 * (level / 60)
  if agiPerDodge < 1 then agiPerDodge = 1 end
  local agiDodgeSlope = (1 / agiPerDodge) * (p.agiDodgeScale or 1.0)

  local baseMiss = 5.0 + 0.04 * (defSkill - 5 * attackerLevel)
  if baseMiss < 0 then baseMiss = 0 end
  local dodgePct = (num(tk.dodge) and tk.dodge or 0) + d.dDodgePct + d.dAgi * agiDodgeSlope + d.dDefense * 0.04
  if dodgePct < 0 then dodgePct = 0 end
  local parryPct = 0
  if prof.canParry then
    parryPct = (num(tk.parry) and tk.parry or 0) + d.dParryPct + d.dDefense * 0.04
    if parryPct < 0 then parryPct = 0 end
  end
  local avoidPct = baseMiss + dodgePct + parryPct
  if avoidPct > 85 then avoidPct = 85 end
  local avoidFactor = 1 - (avoidPct / 100)
  if avoidFactor <= 0 then return nil end

  -- Block mitigation (shield tanks only)
  local blockFactor = 1.0
  if prof.canBlock then
    local bcPct = (num(tk.blockChance) and tk.blockChance or 0) + d.dBlockChancePct + d.dDefense * 0.04
    if bcPct < 0 then bcPct = 0 elseif bcPct > 100 then bcPct = 100 end
    local bv = (num(tk.blockValue) and tk.blockValue or 0) + d.dBlock + d.dStr * prof.strPerBV
    if bv < 0 then bv = 0 end
    local swing = ctx.swing60 * (level / 60) * (p.swingScale or 1.0)
    if swing < 20 then swing = 20 end
    local absorbed = bv / swing
    if absorbed > 0.50 then absorbed = 0.50 end
    blockFactor = 1 - (bcPct / 100) * absorbed
    if blockFactor <= 0.1 then blockFactor = 0.1 end
  end

  local ttd = eh / (avoidFactor * blockFactor)
  local wEH = p.ehWeight or prof.ehWeight
  if wEH < 0 then wEH = 0 elseif wEH > 1 then wEH = 1 end

  -- Geometric blend M = EH^wEH * TTD^(1 - wEH)
  local M = (eh ^ wEH) * (ttd ^ (1 - wEH))
  if not num(M) or M <= 0 then return nil end

  -- Decomposed factor contributions (higher = better) for exact log-ratio attribution
  local surviveWeight = 1 - wEH
  return M, {
    hpTerm      = hp,
    armorTerm   = 1 / armorFactor,
    defenseTerm = 1 / critFactor,
    avoidTerm   = 1 / (avoidFactor ^ surviveWeight),
    blockTerm   = 1 / (blockFactor ^ surviveWeight),
    eh = eh, ttd = ttd, critTakenPct = critTakenPct,
  }
end

local function perturbations(tk, prof, d)
  local pt = T.PERTURB
  local out = {
    { name = "EH vs avoidance weight (EH-heavy)",       p = { ehWeight = prof.ehWeight + pt.ehWeightDelta } },
    { name = "EH vs avoidance weight (avoidance-heavy)", p = { ehWeight = prof.ehWeight - pt.ehWeightDelta } },
  }
  if d.dDefense ~= 0 then
    out[#out + 1] = { name = "crit spike risk low",  p = { critSpikeWeight = pt.critSpikeLow } }
    out[#out + 1] = { name = "crit spike risk high", p = { critSpikeWeight = pt.critSpikeHigh } }
  end
  if prof.canBlock and (d.dBlock ~= 0 or d.dBlockChancePct ~= 0 or d.dStr ~= 0 or d.dDefense ~= 0) then
    out[#out + 1] = { name = "boss swing +25%", p = { swingScale = 1 + pt.swingScale } }
    out[#out + 1] = { name = "boss swing -25%", p = { swingScale = 1 - pt.swingScale } }
  end
  local level = num(tk.level) and tk.level or 60
  if d.dAgi ~= 0 and level ~= 60 then
    out[#out + 1] = { name = "Agi->Dodge level extrapolation +30%", p = { agiDodgeScale = 1 + pt.levelScale } }
    out[#out + 1] = { name = "Agi->Dodge level extrapolation -30%", p = { agiDodgeScale = 1 - pt.levelScale } }
  end
  return out
end

local function evaluateContext(tk, prof, ctx, candD, zeroD, mitFn)
  local c0, cp = computeOutput(tk, prof, ctx, candD, nil, mitFn)
  local e0, ep = computeOutput(tk, prof, ctx, zeroD, nil, mitFn)
  if c0 == nil or e0 == nil then return nil end
  local margin = (c0 - e0) / e0
  if not num(margin) then return nil end

  local band, worst = 0, nil
  for _, item in ipairs(perturbations(tk, prof, candD)) do
    local c = computeOutput(tk, prof, ctx, candD, item.p, mitFn)
    local e = computeOutput(tk, prof, ctx, zeroD, item.p, mitFn)
    if c ~= nil and e ~= nil then
      local spread = math.abs((c - e) / e - margin)
      if spread > band then band, worst = spread, item.name end
    end
  end

  local decisive = math.abs(margin) > band and math.abs(margin) > T.FLOOR
  local state = "SIDEGRADE"
  if decisive then
    state = (margin > 0) and "UPGRADE" or "NOT_UPGRADE"
  end
  return {
    context = ctx.key, margin = margin, band = band, bandSource = worst,
    state = state, decisive = decisive,
    cp = cp, ep = ep,
  }
end

local function drivingTerm(cp, ep)
  local axes = {
    { "health",    math.abs(math.log(cp.hpTerm / ep.hpTerm)) },
    { "armor",     math.abs(math.log(cp.armorTerm / ep.armorTerm)) },
    { "defense",   math.abs(math.log(cp.defenseTerm / ep.defenseTerm)) },
    { "avoidance", math.abs(math.log(cp.avoidTerm / ep.avoidTerm)) },
    { "block",     math.abs(math.log(cp.blockTerm / ep.blockTerm)) },
  }
  local bestName, bestVal = "health", -1
  for _, a in ipairs(axes) do
    if a[2] > bestVal then bestName, bestVal = a[1], a[2] end
  end
  return bestName
end

local function formatReason(verdict, ctx, driving, flip)
  local label = ctx.label .. " tank survivability"
  local flipNote = ""
  if type(flip) == "table" then
    local fword = (flip.state == "UPGRADE") and "an upgrade" or "not an upgrade"
    flipNote = " It reads as " .. fword .. " for "
      .. T.CONTEXTS[flip.context].label:lower() .. " tank survivability."
  end
  if verdict.state == "SIDEGRADE" then
    return label .. ": under the band either way — pick the one you like." .. flipNote
  end
  local pct = string.format("%+.1f%%", verdict.margin * 100)
  if verdict.state == "UPGRADE" then
    return label .. ": an upgrade (" .. pct .. ", driven by " .. driving .. ")." .. flipNote
  end
  return label .. ": not an upgrade (" .. pct .. ", driven by " .. driving .. ")." .. flipNote
end

--- Pure counterfactual tank survivability judge.
--- Returns `{ model="tank", state, reason, driving, margin, band, context, confidence }`
--- or `nil, why, cause` when refused.
function T.judge(candStats, eqStats, spec, totals)
  local prof = resolveProfile(spec)
  if prof == nil then return nil, "spec is not a tank profile", "not_tank_spec" end

  local tk, tWhy, tCause = resolveTankTotals(spec, totals)
  if tk == nil then return nil, tWhy, tCause end

  local cand = type(candStats) == "table" and candStats or {}
  local eq   = type(eqStats)   == "table" and eqStats   or {}
  local pWhy, pCause = checkPair(cand, eq, prof)
  if pWhy ~= nil then return nil, pWhy, pCause end

  local effTk = {}
  for k, v in pairs(tk) do effTk[k] = v end
  if type(spec.playerDefense) == "number" then effTk.defense = spec.playerDefense end
  if effTk.level == nil then
    effTk.level = num(totals.level) and totals.level or (num(spec.level) and spec.level or 60)
  end
  if effTk.hpPerStamina == nil and num(totals.hpPerStamina) then
    effTk.hpPerStamina = totals.hpPerStamina
  end

  local candD = {
    dStamina        = delta(cand, eq, "Stamina"),
    dArmor          = delta(cand, eq, "Armor") + delta(cand, eq, "BonusArmor"),
    dDefense        = delta(cand, eq, "Defense"),
    dDodgePct       = delta(cand, eq, "Dodge") / T.DODGE_RATING_PER_PCT,
    dParryPct       = delta(cand, eq, "Parry") / T.PARRY_RATING_PER_PCT,
    dBlockChancePct = delta(cand, eq, "BlockChance") / T.BLOCK_RATING_PER_PCT,
    dBlock          = delta(cand, eq, "Block"),
    dAgi            = delta(cand, eq, "Agility"),
    dStr            = delta(cand, eq, "Strength"),
  }
  local zeroD = {
    dStamina = 0, dArmor = 0, dDefense = 0, dDodgePct = 0,
    dParryPct = 0, dBlockChancePct = 0, dBlock = 0, dAgi = 0, dStr = 0,
  }

  local mitFn = type(totals.mitigation) == "function" and totals.mitigation or nil
  local ctxKey = (type(spec.context) == "string" and T.CONTEXTS[spec.context]) and spec.context or "leveling"
  local ctx = T.CONTEXTS[ctxKey]
  local verdict = evaluateContext(effTk, prof, ctx, candD, zeroD, mitFn)
  if verdict == nil then
    return nil, "the tank model could not produce a positive output", "no_output"
  end

  local byContext, flip = {}, nil
  for _, key in ipairs(T.CONTEXT_ORDER) do
    local v = (key == ctxKey) and verdict or evaluateContext(effTk, prof, T.CONTEXTS[key], candD, zeroD, mitFn)
    if v ~= nil then
      byContext[key] = v
      if flip == nil and v.decisive and verdict.decisive and (v.margin > 0) ~= (verdict.margin > 0) then
        flip = { context = key, state = v.state, margin = v.margin }
      end
    end
  end

  local driving = drivingTerm(verdict.cp, verdict.ep)
  local reason = formatReason(verdict, ctx, driving, flip)
  local confidence = (effTk.level == 60) and "model" or "low"
  return {
    model = "tank",
    state = verdict.state,
    reason = reason,
    driving = driving,
    margin = verdict.margin,
    band = verdict.band,
    bandSource = verdict.bandSource,
    context = ctxKey,
    confidence = confidence,
    byContext = byContext,
    flip = flip,
    buffed = totals.buffed == true,
  }
end

-- Register cleanly into Verdict.models (zero edits to vendored files!)
local function registerWithVerdict()
  local V = rawget(_G, "Verdict")
  if type(V) ~= "table" then return end
  if type(V.registerModel) == "function" then
    pcall(V.registerModel, T)
  else
    V.models = V.models or {}
    local found = false
    for _, m in ipairs(V.models) do
      if m == T or (type(m) == "table" and m.name == T.name) then found = true break end
    end
    if not found then V.models[#V.models + 1] = T end
  end
end
registerWithVerdict()

-- Out-of-combat cache invalidation (self-armed on ADDON_LOADED; zero work
-- before load) — the shared skeleton is pkg.WatchEvents (audit Bruce-P4);
-- this model states only its unit events and its cache.
if type(pkg.WatchEvents) == "function" then
  pkg.WatchEvents({
    events = {
      "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED",
    },
    unitEvents = { "UNIT_STATS", "UNIT_MAXHEALTH" },
    onLoaded = registerWithVerdict,
    onEvent = function()
      if not inCombat() then T._cachedTank = nil end
    end,
  })
end

return T
