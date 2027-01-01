-- MightiePack / Models / StatFocus — the live "Stat Focus" readout for Gear Radar.
--
-- The question it answers: I am standing at the Auction House with a link in my
-- hand. Which stats should I actually be shopping for, given the gear I am
-- wearing RIGHT NOW?
--
-- It answers it by ASKING THE MODELS, never by holding an opinion of its own:
-- every number this module reports is a real `judge()` margin from the pack's
-- own counterfactual arbitration models (Physical / Tank / Caster / Healer v2),
-- run against live totals. That is the whole design rule, and it is what keeps
-- this strip from ever disagreeing with a Touchstone tooltip: there is no second
-- opinion table to drift. A Pawn-style weight list would be a second opinion.
--
-- The probe is a 10-point itemization slice per stat (the Classic budget ratio
-- an item actually spends), because raw +1 values are not comparable — one
-- point of Crit and one point of +Healing are different sizes of the same
-- budget, so ranking the raw numbers would rank nothing.
--
-- Honest limits, deliberately:
--   * Margins are RELATIVE (a percentage of your current output/durability),
--     not weights. They are shown as an order, never as decimals.
--   * A probe the model refuses is DROPPED, not priced at zero. Refusal is the
--     model's vocabulary for "this stat does not move my objective for this
--     spec" (Expertise for a Hunter, Parry for a bear, Block for a class with
--     no shield).
--   * Spirit with no measured regen slope is reported as UNMEASURED
--     ("run /mp cal") and never guessed — the same rule Healer v2 and
--     Touchstone §8.8 apply.
--   * With no live totals (nil, incomplete, or secret), it falls back to
--     Verdict.classRoleOrder, the documented per-class stat order, and says so
--     in `source`. It does not fabricate a live reading.
--
-- Seam discipline:
--   * Reads the client only through `ChestAdvisor.buildSpec()` and
--     `ChestAdvisor._totals()`, both under pcall, both secret-screened.
--   * Serves its last good result during combat lockdown with zero live calls
--     (the same posture as GearRadar.Core's cached audit).
--   * Touches no SavedVariables — this is a view, not a store.

local _, pkg = ...

--- The command to tell the player to type: the alias the pack still owns, so a
--- tooltip never points at a token another addon took (audit T-R17). SlashShort
--- rather than SlashCommand: it keeps `/mp` while `/mp` is ours.
local function slashCommand()
  if type(pkg) == "table" and type(pkg.SlashShort) == "string" then
    return pkg.SlashShort
  end
  return "/mp"
end

local SF = {}

pkg.Models = pkg.Models or {}
pkg.Models.StatFocus = SF

SF.name = "statfocus"

-- Tiers. A stat is "seek first" when it is worth at least this share of the
-- best probe on the list, and worth something at all beyond float noise.
SF.SEEK_SHARE = 0.55
SF.SEEK_MIN   = 0.002
SF.HELP_MIN   = 0.001
SF.MAX_SEEK   = 4
SF.MAX_HELP   = 4

-- Touchstone's documented crit-immunity defense skill (the tank regime tag).
-- 440 is the RAID cap (boss +3); a dungeon target is level+2, where crit
-- immunity lands at 435 — the same number the Dec 13 Paladin Warrior blocks
-- list. Keeping both means the tag never lies about the content in front of
-- the player.
SF.DEF_CAP = 440
SF.DEF_CAP_DUNGEON = 435

-- Model order. The first model that APPLIES to the spec owns the answer; the
-- models are mutually exclusive by construction (each `applies` resolves a
-- profile), so order only decides ties a spec cannot have.
SF.MODEL_ORDER = { "Physical", "Tank", "Caster", "Healer" }

local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function num(v)
  if safeIsSecret(v) then return nil end
  return (type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge) and v or nil
end

local function tostringSafe(v)
  if type(v) == "string" then return v end
  return nil
end

-- ---------------------------------------------------------------------------
-- The probes. `amount` is the Classic itemization budget in the stat's own unit.
-- `skip(spec)` drops a probe the model would price but that cannot exist for
-- the character (the client has no such item), which is different from a
-- REFUSAL: refusals come back from `judge` and are handled generically.
-- ---------------------------------------------------------------------------

SF.PROBES = {
  physical = {
    { key = "Strength",   label = "Strength",    amount = 10 },
    { key = "Agility",    label = "Agility",     amount = 10 },
    { key = "AttackPower", label = "Attack Power", amount = 20 },
    { key = "Hit",        label = "Hit",         amount = 10 },
    { key = "Crit",       label = "Crit",        amount = 10 },
    { key = "Expertise",  label = "Expertise",   amount = 1,
      -- Survival/MM hunters cannot hold expertise: no such item, and the model
      -- prices it as a wasted budget slice rather than refusing it.
      skip = function(spec) return tostringSafe(spec.class) == "HUNTER" end },
    { key = "Haste",      label = "Haste",       amount = 10 },
  },

  tank = {
    { key = "Stamina",     label = "Stamina",     amount = 10 },
    { key = "Armor",       label = "Armor",       amount = 100 },
    { key = "Defense",     label = "Defense",     amount = 10 },
    { key = "Dodge",       label = "Dodge",       amount = 10 },
    { key = "Parry",       label = "Parry",       amount = 10,
      -- A bear has no parry: the dodge/stamina side of the feral order only.
      skip = function(spec)
        return tostringSafe(spec.class) == "DRUID" and tostringSafe(spec.role) == "melee"
      end },
    { key = "BlockChance", label = "Block",       amount = 10,
      -- Only the three shield classes can block at all.
      skip = function(spec)
        local c = tostringSafe(spec.class)
        return not (c == "WARRIOR" or c == "PALADIN" or c == "SHAMAN")
      end },
    { key = "Strength",    label = "Strength",    amount = 10 },
    { key = "Agility",     label = "Agility",     amount = 10 },
    { key = "SpellPower",  label = "Spell Power", amount = 12,
      -- Only Paladin tanks scale with Spell Power (Seal of Fury, Consecration, Judgement).
      skip = function(spec)
        return tostringSafe(spec.class) ~= "PALADIN"
      end },
    { key = "Hit",         label = "Hit",         amount = 10 },
    { key = "Crit",        label = "Crit",        amount = 10 },
    { key = "Expertise",   label = "Expertise",   amount = 1 },
  },

  caster = {
    { key = "SpellPower", label = "Spell Power", amount = 12 },
    { key = "Hit",        label = "Spell Hit",   amount = 10 },
    { key = "Crit",       label = "Spell Crit",  amount = 10 },
    { key = "Haste",      label = "Spell Haste", amount = 10 },
    { key = "Intellect",  label = "Intellect",   amount = 10 },
  },

  healer = {
    { key = "Healing",   label = "+Healing",     amount = 22 },
    { key = "Intellect", label = "Intellect",    amount = 10 },
    { key = "Crit",      label = "Spell Crit",   amount = 10 },
    { key = "Haste",     label = "Spell Haste",  amount = 10 },
    { key = "MP5",       label = "MP5",          amount = 4 },
    { key = "Spirit",    label = "Spirit",       amount = 10 },
  },
}

-- The client's spec role vocabulary (TANK / HEALER / DAMAGER) versus the order
-- tables' own two words (melee / spell). Verdict documents this alias; the
-- fallback needs it when a spec carries the client word.
local ROLE_ALIAS = { TANK = "spell", HEALER = "spell", DAMAGER = "melee" }

-- Display words. ChestAdvisor.buildSpec publishes the profile's own name
-- (`profileLabel`, `name`) — "Holy", "Discipline", "Arms" — and a
-- `classDisplay` that is already the client's title-cased class ("Priest").
-- Only when all of those are absent do we fall back to the raw class token,
-- and then we title-case it ourselves rather than shout PRIEST in the strip.
local function titleCase(s)
  if type(s) ~= "string" or s == "" then return nil end
  return s:sub(1, 1):upper() .. s:sub(2):lower()
end

local function specLabel(spec)
  return tostringSafe(spec.profileLabel)
    or tostringSafe(spec.name)
    or tostringSafe(spec.label)
    or tostringSafe(spec.specName)
    or titleCase(tostringSafe(spec.key))
    or tostringSafe(spec.classDisplay)
    or titleCase(tostringSafe(spec.class))
    or "?"
end

-- The context is a MODE the models judge in (Touchstone's "Gear for"), not a
-- place, so it is only ever echoed — but echoed capitalised, because it sits
-- beside a spec name in the strip.
SF.CONTEXT_LABELS = { leveling = "Leveling", dungeon = "Dungeon", raid = "Raid" }

local function contextLabel(ctx)
  local s = tostringSafe(ctx)
  if s == nil then return nil end
  return SF.CONTEXT_LABELS[string.lower(s)] or titleCase(s)
end

SF.SpecLabel = specLabel
SF.ContextLabel = contextLabel

local function pickModel(spec)
  local models = pkg.Models
  if type(models) ~= "table" then return nil end
  for _, name in ipairs(SF.MODEL_ORDER) do
    local m = models[name]
    if type(m) == "table" and type(m.applies) == "function" and type(m.judge) == "function" then
      local ok, applies = pcall(m.applies, spec)
      if ok and applies == true then
        return name, m, tostringSafe(m.name) or string.lower(name)
      end
    end
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- The class-order fallback: the documented per-class stat priority, used only
-- when no live totals exist. Never mixed with live margins — `source` says
-- which one the caller is looking at.
-- ---------------------------------------------------------------------------

function SF.OrderFallback(spec, unmeasured)
  local V = rawget(_G, "Verdict")
  if type(V) ~= "table" or type(V.classRoleOrder) ~= "function" then return nil end

  local class = tostringSafe(spec.class)
  if class == nil then return nil end

  local role = tostringSafe(spec.role)
  local order
  local ok, o = pcall(V.classRoleOrder, class, role)
  if ok and type(o) == "table" then order = o end
  if order == nil and role ~= nil then
    local alias = ROLE_ALIAS[string.upper(role)]
    if alias ~= nil then
      local ok2, o2 = pcall(V.classRoleOrder, class, alias)
      if ok2 and type(o2) == "table" then order = o2 end
    end
  end
  if order == nil then return nil end

  local seek, helpful = {}, {}
  for i = 1, math.min(3, #order) do seek[#seek + 1] = { key = order[i], label = order[i] } end
  for i = 4, math.min(6, #order) do helpful[#helpful + 1] = { key = order[i], label = order[i] } end

  local ctxRaw = tostringSafe(spec.context) or "leveling"
  return {
    source = "order",
    model = nil,
    specName = specLabel(spec),
    context = ctxRaw,
    contextLabel = contextLabel(ctxRaw),
    regime = nil,
    seek = seek,
    helpful = helpful,
    capped = {},
    unmeasured = (type(unmeasured) == "table") and unmeasured or {},
  }
end

-- ---------------------------------------------------------------------------
-- Regime: one plain-English tag for WHY the top stat is the top stat.
-- ---------------------------------------------------------------------------

local function marginOf(list, key)
  if type(list) ~= "table" then return nil end
  for _, e in ipairs(list) do
    if e.key == key then return e.margin or 0 end
  end
  return nil
end

local function regimeFor(modelName, positive, capped, totals, ctxRaw, spec)
  if modelName == "healer" then
    local mp5 = marginOf(positive, "MP5") or marginOf(capped, "MP5") or 0
    local haste = marginOf(positive, "Haste") or marginOf(capped, "Haste") or 0
    if mp5 > haste or haste <= SF.HELP_MIN then return "mana-bound" end
    return "throughput-bound"
  end

  if modelName == "tank" then
    -- The crit-immunity Defense cap scales by player level (T-13):
    -- 5 * (level + levelOffset) + 125 (level+2 for dungeon = 435 at L60, 375 at
    -- L48; level+3 for raid = 440 at L60, 380 at L48). Per the Dec 13 Prot
    -- leveling ruling (docs/touchstone-divergences.md) a leveling tank does not
    -- chase the raid cap, so leveling shows no cap tag at all.
    if ctxRaw ~= "dungeon" and ctxRaw ~= "raid" then return nil end
    local level = (type(totals) == "table" and type(totals.tank) == "table"
      and num(totals.tank.level))
      or (type(totals) == "table" and num(totals.level))
      or (type(spec) == "table" and num(spec.level))
      or 60
    if level <= 0 then level = 60 end
    local levelOffset = (ctxRaw == "dungeon") and 2 or 3
    local defCap = 5 * (level + levelOffset) + 125
    -- Live defense first (the advisor's tank totals), then the spec's own
    -- field — Tank.lua honours spec.playerDefense too. With neither there is
    -- nothing honest to say: Defense still pays avoidance ABOVE the cap, so a
    -- positive Defense margin is never evidence of being under it. (The old
    -- probe fallback said "below 440 def" for every live tank, forever.)
    local def = (type(totals) == "table" and type(totals.tank) == "table"
      and num(totals.tank.defense))
      or (type(spec) == "table" and num(spec.playerDefense))
      or nil
    if def == nil then return nil end
    if def < defCap then return "below " .. tostring(defCap) .. " def" end
    return "crit-immune"
  end

  -- Physical and caster: the hit cap is the only regime either model has.
  local hit = marginOf(positive, "Hit") or marginOf(capped, "Hit")
  if hit == nil then return nil end
  if hit <= SF.HELP_MIN then return "hit capped" end
  return "building hit"
end

local TANK_AM1_MODE = { am1 = true }
local TANK_POSTURE_WEIGHTS = {
  ["survival-first"] = { 0.75, 0.25 },
  balanced           = { 0.50, 0.50 },
  ["threat-first"]   = { 0.25, 0.75 },
}

local function probeTank(model, stats, key, spec, totals)
  local okS, sv = pcall(model.judge, stats, {}, spec, totals, TANK_AM1_MODE)
  local sOk = okS and type(sv) == "table" and num(sv.margin)

  local Threat = (type(pkg.Models) == "table") and pkg.Models.Threat or nil
  local tOk, tv = false, nil
  if type(Threat) == "table" and type(Threat.applies) == "function"
    and type(Threat.judge) == "function" then
    local okApp, applies = pcall(Threat.applies, spec)
    if okApp and applies == true then
      local okT, resT = pcall(Threat.judge, stats, {}, spec, totals)
      if okT and type(resT) == "table" and num(resT.margin) then
        tOk, tv = true, resT
      end
    end
  end

  local pw = TANK_POSTURE_WEIGHTS[tostringSafe(spec.tankPosture) or "balanced"]
    or TANK_POSTURE_WEIGHTS.balanced
  local margin, ctx = nil, nil
  if sOk and tOk then
    margin = pw[1] * sv.margin + pw[2] * tv.margin
    ctx = tostringSafe(sv.context) or tostringSafe(tv.context)
  elseif sOk then
    if sv.margin == 0 and type(model.wordClass) == "function" then
      local okWc, wc = pcall(model.wordClass, key, spec, nil, TANK_AM1_MODE)
      if okWc and wc == "zero" then return nil, nil end
    end
    margin = pw[1] * sv.margin
    ctx = tostringSafe(sv.context)
  elseif tOk then
    margin = pw[2] * tv.margin
    ctx = tostringSafe(tv.context)
  end
  return margin, ctx
end

-- ---------------------------------------------------------------------------
-- Evaluate — PURE. No client reads: everything arrives as arguments, so a spec
-- can drive every branch on a clean VM.
-- ---------------------------------------------------------------------------

function SF.Evaluate(spec, totals)
  if type(spec) ~= "table" then return nil, "no spec" end

  local modelName, model, modelKey = pickModel(spec)
  if model == nil then
    -- No live model covers this spec at all (Hunter, Feral Druid). That is not a
    -- failure to report as "nothing to say" — the documented class order still
    -- answers the question, and `source` says the answer is an order, not a
    -- reading.
    local fb = SF.OrderFallback(spec)
    if fb ~= nil then return fb end
    return nil, "no model applies to this spec and no class order resolves"
  end

  local probes = SF.PROBES[modelKey] or SF.PROBES[modelName:lower()]
  if type(probes) ~= "table" then return nil, "no probes for model " .. modelKey end

  local positive, capped, unmeasured = {}, {}, {}
  local liveContext = nil
  local isTank = (modelKey == "tank" or modelName:lower() == "tank")

  for _, p in ipairs(probes) do
    local skip = p.skip
    local skipped = false
    if type(skip) == "function" then
      local okSkip, yes = pcall(skip, spec)
      skipped = (okSkip and yes == true)
    end
    if not skipped then
      local stats = {}
      stats[p.key] = p.amount
      if isTank then
        local margin, tankCtx = probeTank(model, stats, p.key, spec, totals)
        if num(margin) then
          liveContext = liveContext or tankCtx
          local entry = { key = p.key, label = p.label, margin = margin }
          if margin > SF.HELP_MIN then
            positive[#positive + 1] = entry
          else
            capped[#capped + 1] = entry
          end
        end
      else
        local ok, v, why, cause = pcall(model.judge, stats, {}, spec, totals)
        if ok and type(v) == "table" and num(v.margin) then
          liveContext = liveContext or tostringSafe(v.context)
          local entry = { key = p.key, label = p.label, margin = v.margin }
          if v.margin > SF.HELP_MIN then
            positive[#positive + 1] = entry
          else
            capped[#capped + 1] = entry
          end
        elseif ok and cause == "spirit_slope_unmeasured" then
          -- The refusal comes with the model's own sentence; keep it so the
          -- tooltip can explain itself without this module inventing prose.
          unmeasured[#unmeasured + 1] = {
            key = p.key,
            label = "Spirit (run " .. slashCommand() .. " cal)",
            why = tostringSafe(why),
          }
        end
        -- Every other refusal is the model saying this stat does not move its
        -- objective for this spec. Dropped, never priced at zero.
      end
    end
  end

  if #positive == 0 then
    -- No live reading (nil totals, incomplete totals, secret totals, or combat
    -- with no cache). Fall back to the documented class order, and say so.
    local fb = SF.OrderFallback(spec, unmeasured)
    if fb ~= nil then return fb end
    return nil, "no live reading and no class order for this spec"
  end

  table.sort(positive, function(a, b) return (a.margin or 0) > (b.margin or 0) end)
  table.sort(capped, function(a, b) return (a.margin or 0) > (b.margin or 0) end)

  local best = positive[1].margin or 0
  local floor = best * SF.SEEK_SHARE
  if floor < SF.SEEK_MIN then floor = SF.SEEK_MIN end

  local seek, helpful = {}, {}
  for _, e in ipairs(positive) do
    if #seek < SF.MAX_SEEK and (e.margin or 0) >= floor then
      seek[#seek + 1] = e
    elseif #helpful < SF.MAX_HELP then
      helpful[#helpful + 1] = e
    end
  end

  local ctxRaw = liveContext or tostringSafe(spec.context) or "leveling"
  return {
    source = "live",
    model = modelKey,
    specName = specLabel(spec),
    context = ctxRaw,
    contextLabel = contextLabel(ctxRaw),
    regime = regimeFor(modelKey, positive, capped, totals, ctxRaw, spec),
    seek = seek,
    helpful = helpful,
    capped = capped,
    unmeasured = unmeasured,
  }
end

-- ---------------------------------------------------------------------------
-- ReadLive — the client seam. Combat-cached, never throws.
-- ---------------------------------------------------------------------------

SF._cached = nil

-- Combat read (S4-01): delegates to the pack's one fail-closed helper,
-- pkg.InCombat (Core.lua). The local body below answers only when Core.lua
-- never loaded (a bare spec harness); it keeps the same fail-closed
-- polarity -- a throwing read counts as combat.
local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local f = rawget(_G, "InCombatLockdown")
  if type(f) ~= "function" then return false end
  local ok, v = pcall(f)
  if not ok or v then return true end
  return false
end

function SF.ReadLive()
  if inCombat() then return SF._cached end

  -- Out of combat, a failed read answers nil, not the cache (audit
  -- C17 / R-11): the cache exists for combat, where a fresh read is
  -- not allowed — serving it after a failed out-of-combat read would
  -- paint the last good numbers as if they were live. The caller
  -- (the Gear Radar strip) hides on nil, which is the honest answer.
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) ~= "table" then return nil end

  local okSpec, spec = pcall(ca.buildSpec or function() return nil end)
  if not okSpec and type(pkg.ReportCaughtError) == "function" then
    pkg.ReportCaughtError("the Stat Focus spec build", spec)
  end
  if not okSpec or type(spec) ~= "table" then return nil end

  local totals = nil
  if type(ca._totals) == "function" then
    local okT, t = pcall(ca._totals)
    if not okT and type(pkg.ReportCaughtError) == "function" then
      pkg.ReportCaughtError("the Stat Focus totals", t)
    end
    if okT and type(t) == "table" and t.secret ~= true then totals = t end
  end

  -- H7 (Jeremy, Dec 14 2026): the advisor's totals never carry the tank
  -- stats — Tank.judge reads them itself — so the crit-immunity regime was
  -- unreachable on a live tank and every tank read "below 440 def" forever.
  -- For a tank spec only, read the tank totals and pass them on a COPY: the
  -- table ca._totals() hands back is ChestAdvisor._totalsCache.value and must
  -- not be mutated in place.
  local evalTotals = totals
  if type(totals) == "table" and type(totals.tank) ~= "table" then
    local okPm, modelName = pcall(pickModel, spec)
    if okPm and type(modelName) == "string" and modelName:lower() == "tank" then
      local models = pkg.Models
      local Tank = type(models) == "table" and models.Tank or nil
      if type(Tank) == "table" and type(Tank.ReadTotals) == "function" then
        local okTk, tk = pcall(Tank.ReadTotals, spec)
        if not okTk then
          if type(pkg.ReportCaughtError) == "function" then
            pkg.ReportCaughtError("the Stat Focus tank totals", tk)
          end
        elseif type(tk) == "table" then
          local copy = {}
          for k, v in pairs(totals) do copy[k] = v end
          copy.tank = tk
          if copy.spellPower == nil and num(tk.spellPower) then
            copy.spellPower = tk.spellPower
          end
          if copy.bonusHealing == nil and num(tk.bonusHealing) then
            copy.bonusHealing = tk.bonusHealing
          end
          evalTotals = copy
        end
      end
    end
  end

  local okEval, res = pcall(SF.Evaluate, spec, evalTotals)
  if not okEval and type(pkg.ReportCaughtError) == "function" then
    pkg.ReportCaughtError("the Stat Focus evaluation", res)
  end
  if okEval and type(res) == "table" then
    SF._cached = res
    return res
  end
  return nil
end

return SF
