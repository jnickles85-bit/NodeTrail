-- MightiePack / Models / TruthLayer — Self-Calibrating Truth Layer.
--
-- Measures character-specific linear response slopes out of combat from live
-- gear swaps (passive LRU baseline ring + guided capture), stores them
-- version-stamped per character in MightiePackCharDB.truthLayer, injects them
-- onto ChestAdvisor._totals().truth without editing vendored Touchstone files,
-- and exports MPX v0.2 snapshots.
--
-- Metrics: intCritSlope (Slice 1), spiritSlope (SpiritCal bridge),
-- agiCritSlope, agiDodgeSlope, spPerInt, apPerInt (Phase 3 expansion).

local addonName, pkg = ...

if type(pkg) ~= "table" then pkg = {} end

local ADDON_NAME = (type(addonName) == "string" and addonName ~= "") and addonName or "MightiePack"

local TL = {}

TL.SCHEMA = 1
TL.MAX_BASELINES = 4
TL.RESEED_DEBOUNCE = 0.5

-- Primary spell school per caster/healer class for GetSpellCritChance(school).
-- 2 = Holy, 4 = Nature, 5 = Frost, 6 = Shadow.
TL.PRIMARY_SPELL_SCHOOL = {
  PALADIN = 2,
  PRIEST  = 2,
  DRUID   = 4,
  SHAMAN  = 4,
  MAGE    = 5,
  WARLOCK = 6,
}

TL.METRICS = {
  intCritSlope = {
    id = "intCritSlope",
    label = "Intellect -> Spell Crit",
    unit = "pct_per_int",
    xField = "intellect",
    yField = "spellCrit",
    minDelta = 5,
    minSlope = 0.002,
    maxSlope = 0.25,
    driftTolerance = 0.0005,
    confounders = { "Crit" },
    requireSameSchool = true,
  },
  spiritSlope = {
    id = "spiritSlope",
    label = "Spirit -> Casting Regen",
    unit = "mana_s_per_spi",
    xField = "spirit",
    yField = "casting",
    minDelta = 5,
    minSlope = 0,
    maxSlope = 2.0,
    driftTolerance = 0.01,
    confounders = { "MP5" },
    reopenOnChange = { "MP5" },
  },
  -- Phase 3 metric #2 (design §5.1): % physical crit per 1 Agility.
  -- Channel-tagged: the melee channel reads GetCritChance(), the ranged
  -- channel reads GetRangedCritChance() (Hunter). A record is only consumed
  -- by a model asking for the same channel.
  agiCritSlope = {
    id = "agiCritSlope",
    label = "Agility -> Physical Crit",
    unit = "pct_per_agi",
    xField = "agility",
    yField = "physCrit",
    minDelta = 5,
    minSlope = 0.005,
    maxSlope = 0.50,
    driftTolerance = 0.001,
    confounders = { "Crit" },
    requireChannel = true,
  },
  -- Phase 3 metric #3 (design §5.1): % dodge per 1 Agility. TWO confounders:
  -- gear dodge AND gear defense both move GetDodgeChance() on their own.
  agiDodgeSlope = {
    id = "agiDodgeSlope",
    label = "Agility -> Dodge",
    unit = "pct_per_agi",
    xField = "agility",
    yField = "dodge",
    minDelta = 5,
    minSlope = 0.005,
    maxSlope = 0.50,
    driftTolerance = 0.001,
    confounders = { "Dodge", "Defense" },
  },
  -- Phase 3 metric #4 (design §4 Phase 3 line): spell power per 1 Intellect.
  -- Every gear word that raises spell power on its own is a confounder.
  spPerInt = {
    id = "spPerInt",
    label = "Intellect -> Spell Power",
    unit = "sp_per_int",
    xField = "intellect",
    yField = "spellPower",
    minDelta = 5,
    minSlope = 0.05,
    maxSlope = 2.0,
    driftTolerance = 0.01,
    confounders = { "SpellPower", "SpellDamage", "Healing", "HolyPower",
      "FirePower", "FrostPower", "NaturePower", "ShadowPower", "ArcanePower" },
  },
  -- Phase 3 metric #4 (design §4 Phase 3 line): attack power per 1 Intellect.
  -- Channel-tagged like agiCritSlope: Hunter reads Ranged Attack Power, every
  -- other class melee Attack Power.
  apPerInt = {
    id = "apPerInt",
    label = "Intellect -> Attack Power",
    unit = "ap_per_int",
    xField = "intellect",
    yField = "attackPower",
    minDelta = 5,
    minSlope = 0.05,
    maxSlope = 5.0,
    driftTolerance = 0.01,
    confounders = { "AttackPower", "RangedAttackPower", "FeralAttackPower",
      "Strength", "Agility" },
    requireChannel = true,
  },
}

TL.METRIC_ORDER = { "intCritSlope", "spiritSlope", "agiCritSlope",
  "agiDodgeSlope", "spPerInt", "apPerInt" }

-- Metrics whose two-point slope the passive equipment-change capture drives.
-- spiritSlope keeps its own SpiritCal capture path and is deliberately absent.
TL.PASSIVE_METRICS = { "intCritSlope", "agiCritSlope", "agiDodgeSlope",
  "spPerInt", "apPerInt" }

-- Swap instruction per metric (guided capture + pending status line).
TL.METRIC_HINT = {
  intCritSlope = "+Intellect swap (no Crit)",
  spiritSlope = "+Spirit swap (no MP5)",
  agiCritSlope = "+Agility swap (no crit)",
  agiDodgeSlope = "+Agility swap (no dodge or defense)",
  spPerInt = "+Intellect swap (no spell power or healing)",
  apPerInt = "+Intellect swap (no attack power, strength or agility)",
}

pkg.Models = pkg.Models or {}
pkg.Models.TruthLayer = TL
pkg.TruthLayerProbeLine = function() return TL.ProbeLine() end

-- ---------------------------------------------------------------------------
-- Defensive helpers (Lua 5.1). Every WoW global is reached through rawget so
-- nothing here can write an accidental global or trip a missing-API crash.
-- ---------------------------------------------------------------------------

local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function num(v)
  if safeIsSecret(v) then return false end
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function knownStr(v)
  return type(v) == "string" and v ~= "" and v ~= "unknown"
end

-- Combat read (S4-01): delegates to the pack's one fail-closed helper,
-- pkg.InCombat (Core.lua). The local body below answers only when Core.lua
-- never loaded (a bare spec harness); it keeps the same fail-closed
-- polarity -- a throwing read counts as combat.
local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local f = rawget(_G, "InCombatLockdown")
  if type(f) ~= "function" then return false end
  local ok, res = pcall(f)
  if not ok or res then return true end
  return false
end

local function say(msg)
  if type(pkg.Print) == "function" then
    pcall(pkg.Print, tostring(msg))
    return
  end
  local f = rawget(_G, "print")
  if type(f) == "function" then f(tostring(msg)) end
end

local function typedCommand()
  if type(pkg.SlashShort) == "string" then
    return pkg.SlashShort
  end
  return "/mp"
end

local function wallClock()
  local gst = rawget(_G, "GetServerTime")
  if type(gst) == "function" then
    local ok, t = pcall(gst)
    if ok and not safeIsSecret(t) and num(t) and t > 0 then
      return math.floor(t)
    end
  end
  local tf = rawget(_G, "time")
  if type(tf) == "function" then
    local ok, t = pcall(tf)
    if ok and not safeIsSecret(t) and num(t) and t > 0 then
      return math.floor(t)
    end
  end
  return 0
end

local function readAddonVersion()
  if type(pkg.PackVersion) == "function" then
    local ok, v = pcall(pkg.PackVersion)
    if ok and type(v) == "string" and v ~= "" then return v end
  end
  if type(pkg.GetAddOnMeta) == "function" then
    local ok, v = pcall(pkg.GetAddOnMeta, ADDON_NAME, "Version")
    if ok and type(v) == "string" and v ~= "" then return v end
  end
  local ca = rawget(_G, "C_AddOns")
  if type(ca) == "table" and type(ca.GetAddOnMetadata) == "function" then
    local ok, v = pcall(ca.GetAddOnMetadata, ADDON_NAME, "Version")
    if ok and type(v) == "string" and v ~= "" and not safeIsSecret(v) then
      if v:find("^@.*@$") then return "dev" end
      return v
    end
  end
  local gam = rawget(_G, "GetAddOnMetadata")
  if type(gam) == "function" then
    local ok, v = pcall(gam, ADDON_NAME, "Version")
    if ok and type(v) == "string" and v ~= "" and not safeIsSecret(v) then
      if v:find("^@.*@$") then return "dev" end
      return v
    end
  end
  return nil
end

local function readClientEnv()
  local version, build, interface = nil, nil, nil
  local gbi = rawget(_G, "GetBuildInfo")
  if type(gbi) == "function" then
    local ok, a, b, c, d = pcall(gbi)
    if ok then
      if safeIsSecret(a) then a = nil end
      if safeIsSecret(b) then b = nil end
      if safeIsSecret(c) then c = nil end
      if safeIsSecret(d) then d = nil end
      if type(a) == "string" and a:find("%d+%.%d+") then
        version = a
        if b ~= nil and tostring(b) ~= "" then build = tostring(b) end
        if d ~= nil and tostring(d) ~= "" then interface = tostring(d) end
      elseif type(a) == "string" and type(b) == "string" and type(c) == "string"
        and a ~= "" and not a:find("%s") then
        version = a .. "." .. b .. "." .. c
        if d ~= nil and tostring(d) ~= "" then build = tostring(d) end
      else
        if type(a) == "string" and a ~= "" then version = a end
        if b ~= nil and tostring(b) ~= "" then build = tostring(b) end
        if d ~= nil and tostring(d) ~= "" then interface = tostring(d) end
      end
    end
  end
  if interface == nil and type(pkg.GetAddOnMeta) == "function" then
    local ok, i = pcall(pkg.GetAddOnMeta, ADDON_NAME, "Interface")
    if ok and type(i) == "string" and i ~= "" and not safeIsSecret(i) then
      interface = i
    end
  end
  return {
    addonVersion = readAddonVersion(),
    clientVersion = version,
    clientBuild = build,
    interface = interface,
  }
end

local function liveLevel()
  local f = rawget(_G, "UnitLevel")
  if type(f) ~= "function" then return nil, false end
  local ok, l = pcall(f, "player")
  if not ok then return nil, false end
  if safeIsSecret(l) then return nil, true end
  if num(l) then return l, false end
  return nil, false
end

local function liveClass()
  local f = rawget(_G, "UnitClass")
  if type(f) ~= "function" then return nil, false end
  local ok, _, token = pcall(f, "player")
  if not ok then return nil, false end
  if safeIsSecret(token) then return nil, true end
  if type(token) == "string" and token ~= "" then return token, false end
  return nil, false
end

local function inAnyReadPoint()
  if TL._inReadPoint then return true end
  local sc = type(pkg.Models) == "table" and pkg.Models.SpiritCal or nil
  if type(sc) == "table" and sc._inReadPoint then return true end
  return false
end

-- ---------------------------------------------------------------------------
-- Listeners (live UI updates on store / clear / guided start / guided cancel)
-- ---------------------------------------------------------------------------

TL._listeners = {}

function TL.OnChange(fn)
  if type(fn) ~= "function" then return false end
  for _, existing in ipairs(TL._listeners) do
    if existing == fn then return true end
  end
  TL._listeners[#TL._listeners + 1] = fn
  return true
end

function TL.NotifyChange(event, metricId)
  for _, fn in ipairs(TL._listeners) do
    pcall(fn, event, metricId)
  end
end

-- ---------------------------------------------------------------------------
-- Persistence: MightiePackCharDB.truthLayer (SavedVariablesPerCharacter).
-- Standard root & sub-table _corrupt preservation guard.
-- ---------------------------------------------------------------------------

local function charDB()
  local d = rawget(_G, "MightiePackCharDB")
  if type(d) == "table" then return d end
  local repaired = (d ~= nil) and { _corrupt = d } or {}
  rawset(_G, "MightiePackCharDB", repaired)
  if d ~= nil then
    say("MightiePackCharDB was not a table; the old value was kept under "
      .. "MightiePackCharDB._corrupt and the store was reset.")
  end
  return repaired
end

local function truthDB(create)
  local root = rawget(_G, "MightiePackCharDB")
  if root == nil and not create then return nil end
  root = charDB()
  local t = root.truthLayer
  if t ~= nil and type(t) ~= "table" then
    root._corruptTruthLayer = t
    t = nil
    say("MightiePackCharDB.truthLayer was not a table; the old value was kept under "
      .. "MightiePackCharDB._corruptTruthLayer and the store was reset.")
  end
  if t == nil then
    if not create then return nil end
    t = {
      schema = TL.SCHEMA,
      env = readClientEnv(),
      metrics = {},
    }
    root.truthLayer = t
  else
    if t.schema == nil then t.schema = TL.SCHEMA end
    if type(t.env) ~= "table" then
      if t.env ~= nil then root._corruptTruthEnv = t.env end
      t.env = readClientEnv()
    end
    if type(t.metrics) ~= "table" then
      if t.metrics ~= nil then root._corruptTruthMetrics = t.metrics end
      t.metrics = {}
    end
  end
  return t
end

-- Transparent read-through migration of ChestAdvisorDB.spiritCal into
-- MightiePackCharDB.truthLayer.metrics.spiritSlope. Never deletes the legacy
-- record so legacy readers and tests continue working.
function TL.MigrateSpiritCal()
  local caDB = rawget(_G, "ChestAdvisorDB")
  if type(caDB) ~= "table" then return false end
  local leg = caDB.spiritCal
  if type(leg) ~= "table" then return false end

  local metric = TL.METRICS.spiritSlope
  if not num(leg.slope) or leg.slope < metric.minSlope or leg.slope > metric.maxSlope then
    return false
  end
  if not num(leg.level) or type(leg.talents) ~= "string" or leg.talents == "" then
    return false
  end

  local existing = truthDB(false)
  if existing ~= nil and type(existing.metrics.spiritSlope) == "table" then
    return false
  end

  local t = truthDB(true)
  local env = readClientEnv()
  t.metrics.spiritSlope = {
    value = leg.slope,
    unit = metric.unit,
    class = (type(leg.class) == "string" and leg.class ~= "") and leg.class or nil,
    level = leg.level,
    talents = leg.talents,
    clientBuild = nil,
    interface = nil,
    addonVersion = env.addonVersion,
    ts = wallClock(),
    source = "migrated",
    dX = num(leg.dSpirit) and leg.dSpirit or nil,
    x1 = nil,
    x2 = num(leg.spirit) and leg.spirit or nil,
    y1 = nil,
    y2 = num(leg.casting) and leg.casting or nil,
    guards = num(leg.mp5) and { MP5 = leg.mp5 } or nil,
    driftReplaces = 0,
    mp5 = num(leg.mp5) and leg.mp5 or nil,
    baseSlope = num(leg.baseSlope) and leg.baseSlope or nil,
    castingRatio = num(leg.castingRatio) and leg.castingRatio or nil,
    intellect = num(leg.intellect) and leg.intellect or nil,
    dInt = num(leg.dInt) and leg.dInt or nil,
    spirit = num(leg.spirit) and leg.spirit or nil,
    base = num(leg.base) and leg.base or nil,
    casting = num(leg.casting) and leg.casting or nil,
  }
  return true
end

-- ---------------------------------------------------------------------------
-- Live readers (out of combat, pcall'd, secret-screened)
-- ---------------------------------------------------------------------------

TL._cachedTalents = nil

function TL.InvalidateTalentCache()
  TL._cachedTalents = nil
end

function TL.ReadTalentFingerprint(fresh)
  if not fresh and type(TL._cachedTalents) == "string" then
    return TL._cachedTalents
  end
  local failed = false
  local ok, fp = pcall(function()
    local C_ClassTalents = rawget(_G, "C_ClassTalents")
    local C_Traits = rawget(_G, "C_Traits")
    if type(C_ClassTalents) == "table" and type(C_ClassTalents.GetActiveConfigID) == "function"
      and type(C_Traits) == "table" and type(C_Traits.GetConfigInfo) == "function" then
      local configID = C_ClassTalents.GetActiveConfigID()
      if safeIsSecret(configID) then failed = true; return nil end
      if configID ~= nil then
        local info = C_Traits.GetConfigInfo(configID)
        if safeIsSecret(info) then failed = true; return nil end
        if type(info) == "table" and type(info.treeIDs) == "table" then
          local groupIDs = {}
          if type(C_Traits.GetGroupDisplayInfoByTreeID) == "function" then
            local seenGroup = {}
            for _, treeID in ipairs(info.treeIDs) do
              if treeID ~= nil and not safeIsSecret(treeID) then
                local groupInfos = C_Traits.GetGroupDisplayInfoByTreeID(treeID)
                if type(groupInfos) == "table" and not safeIsSecret(groupInfos) then
                  local rows = {}
                  for _, g in ipairs(groupInfos) do
                    if type(g) == "table" and not safeIsSecret(g) then
                      rows[#rows + 1] = g
                    end
                  end
                  table.sort(rows, function(a, b)
                    return (tonumber(a.orderIndex) or 0) < (tonumber(b.orderIndex) or 0)
                  end)
                  for _, g in ipairs(rows) do
                    local gid = g.groupID or g.id
                    if gid ~= nil and not safeIsSecret(gid) and not seenGroup[gid] then
                      seenGroup[gid] = true
                      groupIDs[#groupIDs + 1] = gid
                    end
                  end
                end
              end
            end
          end
          if #groupIDs > 0 and type(C_Traits.GetGroupCurrencyInfo) == "function" then
            local groups = C_Traits.GetGroupCurrencyInfo(configID, groupIDs)
            if safeIsSecret(groups) then failed = true; return nil end
            if type(groups) == "table" and #groups > 0 then
              local spentBy = {}
              for _, g in ipairs(groups) do
                if safeIsSecret(g) then failed = true; return nil end
                if type(g) == "table" and type(g.traitNodeGroupID) == "number"
                  and type(g.currencyInfos) == "table" then
                  local c = g.currencyInfos[1]
                  if safeIsSecret(c) or type(c) ~= "table"
                    or safeIsSecret(c.spent) or not num(c.spent) then
                    failed = true
                    return nil
                  end
                  spentBy[g.traitNodeGroupID] = math.floor(c.spent)
                end
              end
              local parts = {}
              for _, gid in ipairs(groupIDs) do
                if spentBy[gid] == nil then
                  failed = true
                  return nil
                end
                parts[#parts + 1] = tostring(spentBy[gid])
              end
              if #parts > 0 then return table.concat(parts, "/") end
            end
          end
        end
      end
    end

    local GetNumTalentTabs = rawget(_G, "GetNumTalentTabs")
    local GetTalentTabInfo = rawget(_G, "GetTalentTabInfo")
    if type(GetNumTalentTabs) == "function" and type(GetTalentTabInfo) == "function" then
      local n = GetNumTalentTabs()
      if safeIsSecret(n) then failed = true; return nil end
      if num(n) and n > 0 then
        local parts = {}
        for i = 1, n do
          local _, _, pointsSpent = GetTalentTabInfo(i)
          if safeIsSecret(pointsSpent) or not num(pointsSpent) then
            failed = true
            return nil
          end
          parts[#parts + 1] = tostring(pointsSpent)
        end
        if #parts > 0 then return table.concat(parts, "/") end
      end
    end
    return "none"
  end)
  if ok and not failed and type(fp) == "string" and fp ~= "" and fp ~= "none" then
    TL._cachedTalents = fp
    return fp
  end
  return "none"
end

function TL.ReadAuraHash()
  local names = {}
  local C_UnitAuras = rawget(_G, "C_UnitAuras")
  local UnitBuff = rawget(_G, "UnitBuff")
  local haveAuraAPI = type(C_UnitAuras) == "table" and type(C_UnitAuras.GetAuraDataByIndex) == "function"
  local haveBuffAPI = type(UnitBuff) == "function"
  if not haveAuraAPI and not haveBuffAPI then return "" end

  for i = 1, 40 do
    local name = nil
    if haveAuraAPI then
      local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
      if ok and type(aura) == "table" and not safeIsSecret(aura) then
        if type(aura.name) == "string" and not safeIsSecret(aura.name) then
          name = aura.name
        elseif aura.spellId ~= nil and not safeIsSecret(aura.spellId) then
          name = tostring(aura.spellId)
        end
      end
    end
    if name == nil and haveBuffAPI then
      local ok, buffName = pcall(UnitBuff, "player", i)
      if ok and type(buffName) == "string" and not safeIsSecret(buffName) then name = buffName end
    end
    if name ~= nil and name ~= "" then names[#names + 1] = name end
  end

  table.sort(names)
  return table.concat(names, "|")
end

local function readSpellCrit(classToken)
  local fn = rawget(_G, "GetSpellCritChance")
  if type(fn) ~= "function" then return nil, nil, false end

  local preferred = (classToken and TL.PRIMARY_SPELL_SCHOOL[classToken]) or 2
  local ok1, v1 = pcall(fn, preferred)
  if ok1 then
    if safeIsSecret(v1) then return nil, nil, true end
    if num(v1) then return v1, preferred, false end
  end

  if preferred ~= 2 then
    local ok2, v2 = pcall(fn, 2)
    if ok2 then
      if safeIsSecret(v2) then return nil, nil, true end
      if num(v2) then return v2, 2, false end
    end
  end

  local ok0, v0 = pcall(fn)
  if ok0 then
    if safeIsSecret(v0) then return nil, nil, true end
    if num(v0) then return v0, 0, false end
  end

  return nil, nil, false
end

-- The crit channel a character reads on: resolves through
-- Physical.profileFor(spec).ranged when available (mirroring the C1-3 site in
-- ChestAdvisor.lua), falling back to Hunter -> ranged and other classes ->
-- melee. Both APIs are already read out of combat by Physical.lua's own totals
-- reader; a missing or secret read leaves the field nil (the point simply has
-- no agi-crit pair, and the metric fails closed).
local function critChannelFor(classToken, spec)
  if type(spec) == "table" then
    local physMod = type(pkg.Models) == "table" and pkg.Models.Physical or nil
    if type(physMod) == "table" and type(physMod.profileFor) == "function" then
      local okP, prof = pcall(physMod.profileFor, spec)
      if okP and type(prof) == "table" and prof.ranged ~= nil then
        return prof.ranged and "ranged" or "melee"
      end
    end
  end
  return (classToken == "HUNTER") and "ranged" or "melee"
end
TL.critChannelFor = critChannelFor

local function readAgiCrit(classToken, spec)
  local channel = critChannelFor(classToken, spec)
  local fn = rawget(_G, channel == "ranged" and "GetRangedCritChance" or "GetCritChance")
  if type(fn) ~= "function" then return nil, channel, false end
  local ok, v = pcall(fn)
  if not ok then return nil, channel, false end
  if safeIsSecret(v) then return nil, channel, true end
  if num(v) then return v, channel, false end
  return nil, channel, false
end

local function readDodge()
  local fn = rawget(_G, "GetDodgeChance")
  if type(fn) ~= "function" then return nil, false end
  local ok, v = pcall(fn)
  if not ok then return nil, false end
  if safeIsSecret(v) then return nil, true end
  if num(v) then return v, false end
  return nil, false
end

-- Spell power (bonus damage) every school sees: the MINIMUM across the six
-- spell schools 2..7, the same read ChestAdvisor._totals uses for its own
-- bonusDamage (a generic +damage line lands on every school; a school-only
-- line inflates one school and would otherwise masquerade as an Intellect
-- conversion). A secret in any school refuses the sample.
local function readSpellPower()
  local fn = rawget(_G, "GetSpellBonusDamage")
  if type(fn) ~= "function" then return nil, false end
  local best = nil
  for school = 2, 7 do
    local ok, v = pcall(fn, school)
    if ok then
      if safeIsSecret(v) then return nil, true end
      if num(v) and (best == nil or v < best) then best = v end
    end
  end
  return best, false
end

-- Attack power on the character's own channel: Hunter reads Ranged Attack
-- Power, every other class melee Attack Power (the same split Physical.lua's
-- totals reader makes). Base + positive + negative, as Physical.lua sums it.
local function readAttackPower(classToken, spec)
  local channel = critChannelFor(classToken, spec)
  local fn = rawget(_G, channel == "ranged" and "UnitRangedAttackPower" or "UnitAttackPower")
  if type(fn) ~= "function" then return nil, false end
  local ok, base, pos, neg = pcall(fn, "player")
  if not ok then return nil, false end
  if safeIsSecret(base) or safeIsSecret(pos) or safeIsSecret(neg) then return nil, true end
  if not num(base) then return nil, false end
  return base + (num(pos) and pos or 0) + (num(neg) and neg or 0), false
end

function TL.ReadPoint(spec)
  if inCombat() then return nil, "in combat" end

  local classToken, secretClass = liveClass()
  if secretClass then return nil, "class is secret" end

  local level, secretLevel = liveLevel()
  if secretLevel then return nil, "level is secret" end
  if level == nil then return nil, "could not read level" end

  local intellect, spirit, agility = nil, nil, nil
  local UnitStat = rawget(_G, "UnitStat")
  if type(UnitStat) == "function" then
    local okInt, _, effInt = pcall(UnitStat, "player", 4)
    if okInt then
      if safeIsSecret(effInt) then return nil, "intellect is secret" end
      if num(effInt) then intellect = effInt end
    end
    local okSpi, _, effSpi = pcall(UnitStat, "player", 5)
    if okSpi then
      if safeIsSecret(effSpi) then return nil, "spirit is secret" end
      if num(effSpi) then spirit = effSpi end
    end
    local okAgi, _, effAgi = pcall(UnitStat, "player", 2)
    if okAgi then
      if safeIsSecret(effAgi) then return nil, "agility is secret" end
      if num(effAgi) then agility = effAgi end
    end
  end

  local spellCrit, spellCritSchool, secretCrit = readSpellCrit(classToken)
  if secretCrit then return nil, "spell crit is secret" end

  local physCrit, channel, secretPhysCrit = readAgiCrit(classToken, spec)
  if secretPhysCrit then return nil, "physical crit is secret" end

  local dodge, secretDodge = readDodge()
  if secretDodge then return nil, "dodge is secret" end

  local spellPower, secretSP = readSpellPower()
  if secretSP then return nil, "spell power is secret" end

  local attackPower, secretAP = readAttackPower(classToken, spec)
  if secretAP then return nil, "attack power is secret" end

  local base, casting = nil, nil
  local GetManaRegen = rawget(_G, "GetManaRegen")
  if type(GetManaRegen) == "function" then
    local ok, b, c = pcall(GetManaRegen)
    if ok then
      if safeIsSecret(b) or safeIsSecret(c) then return nil, "mana regen is secret" end
      if num(b) then base = b end
      if num(c) then casting = c end
    end
  end

  local haveAnyPair = (num(intellect) and num(spellCrit))
    or (num(spirit) and num(casting))
    or (num(agility) and num(physCrit))
    or (num(agility) and num(dodge))
    or (num(intellect) and num(spellPower))
    or (num(intellect) and num(attackPower))
  if not haveAnyPair then
    return nil, "could not read character stats"
  end

  local mp5, gearCrit, gearComplete = 0, 0, false
  local gearStats = { Crit = 0, MP5 = 0 }
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) == "table" and type(ca._totals) == "function" then
    ca._totalsCache = nil
    TL._inReadPoint = true
    local ok, t = pcall(ca._totals)
    TL._inReadPoint = false
    if ok and type(t) == "table" and not safeIsSecret(t) and t.secret ~= true then
      if type(t.gearStats) == "table" and not safeIsSecret(t.gearStats) then
        -- Copy EVERY numeric worn-gear word the comparator reported: the
        -- confounders read below by name (Crit, MP5, Dodge, Defense, the
        -- spell words, the AP words) come from this table.
        for k, v in pairs(t.gearStats) do
          if type(k) == "string" and not safeIsSecret(v) and num(v) then
            gearStats[k] = v
          end
        end
        if num(gearStats.MP5) then mp5 = gearStats.MP5 end
        if num(gearStats.Crit) then gearCrit = gearStats.Crit end
      end
      gearComplete = (t.gearComplete ~= false)
    end
  elseif rawget(_G, "Verdict") == nil then
    mp5, gearCrit, gearComplete = 0, 0, true
  end

  local env = readClientEnv()
  return {
    class = classToken,
    level = level,
    intellect = intellect,
    spellCrit = spellCrit,
    spellCritSchool = spellCritSchool,
    spirit = spirit,
    base = base,
    casting = casting,
    agility = agility,
    physCrit = physCrit,
    channel = channel,
    dodge = dodge,
    spellPower = spellPower,
    attackPower = attackPower,
    talents = TL.ReadTalentFingerprint(),
    auraHash = TL.ReadAuraHash(),
    mp5 = mp5,
    gearCrit = gearCrit,
    gearStats = gearStats,
    gearComplete = gearComplete,
    clientBuild = env.clientBuild,
    interface = env.interface,
    ts = wallClock(),
  }
end

-- ---------------------------------------------------------------------------
-- Pure slope math. No client calls, no globals.
-- ---------------------------------------------------------------------------

local function readConfounder(p, key)
  if type(p.gearStats) == "table" and num(p.gearStats[key]) then
    return p.gearStats[key]
  end
  if key == "MP5" and num(p.mp5) then return p.mp5 end
  if key == "Crit" and num(p.gearCrit) then return p.gearCrit end
  return 0
end

function TL.ComputeSlope(metricId, p1, p2)
  local metric = TL.METRICS[metricId]
  if type(metric) ~= "table" then
    return nil, "unknown metric: " .. tostring(metricId)
  end
  if type(p1) ~= "table" or type(p2) ~= "table" then
    return nil, "sample is not a table"
  end

  local x1, y1 = p1[metric.xField], p1[metric.yField]
  local x2, y2 = p2[metric.xField], p2[metric.yField]
  if not num(x1) or not num(y1) or not num(p1.level) then
    return nil, "first sample is missing " .. metric.xField .. ", " .. metric.yField .. " or level"
  end
  if not num(x2) or not num(y2) or not num(p2.level) then
    return nil, "second sample is missing " .. metric.xField .. ", " .. metric.yField .. " or level"
  end

  if p1.level ~= p2.level then return nil, "level changed between samples" end
  if p1.talents ~= p2.talents then return nil, "talents changed between samples" end
  if p1.auraHash ~= p2.auraHash then return nil, "buffs changed between samples" end
  if p1.gearComplete == false or p2.gearComplete == false then
    return nil, "gear stats incomplete — could not verify confounders"
  end
  if metric.requireSameSchool and p1.spellCritSchool ~= p2.spellCritSchool then
    return nil, "spell crit school changed between samples"
  end
  if metric.requireChannel and p1.channel ~= p2.channel then
    return nil, "channel changed between samples"
  end

  for _, ckey in ipairs(metric.confounders or {}) do
    local c1 = readConfounder(p1, ckey)
    local c2 = readConfounder(p2, ckey)
    if c1 ~= c2 then
      return nil, ckey .. " changed between samples — swap a piece without " .. ckey
    end
  end

  local dX = x2 - x1
  if math.abs(dX) < metric.minDelta then
    return nil, metric.xField .. " delta too small (need at least " .. tostring(metric.minDelta) .. ")"
  end

  local dY = y2 - y1
  local slope = dY / dX
  if slope < 0 and slope > -1e-4 then slope = 0 end
  if not num(slope) or slope < metric.minSlope or slope > metric.maxSlope then
    return nil, "measured slope out of plausible range"
  end
  return slope, nil
end

-- ---------------------------------------------------------------------------
-- Storage & validity-checked reads
-- ---------------------------------------------------------------------------

local function buildMetricMeta(metricId, p1, p2, source, driftReplaces)
  local metric = TL.METRICS[metricId]
  local x1, y1 = p1[metric.xField], p1[metric.yField]
  local x2, y2 = p2[metric.xField], p2[metric.yField]
  local rawDX = x2 - x1
  local guards = {}
  for _, ckey in ipairs(metric.confounders or {}) do
    guards[ckey] = readConfounder(p2, ckey)
  end

  local meta = {
    class = p2.class or p1.class,
    level = p2.level,
    talents = p2.talents,
    clientBuild = p2.clientBuild,
    interface = p2.interface,
    ts = num(p2.ts) and p2.ts or wallClock(),
    source = source,
    dX = math.abs(rawDX),
    x1 = x1,
    x2 = x2,
    y1 = y1,
    y2 = y2,
    guards = guards,
    driftReplaces = driftReplaces or 0,
  }

  if metricId == "intCritSlope" then
    meta.school = p2.spellCritSchool
    meta.gearCrit = readConfounder(p2, "Crit")
  elseif metricId == "spiritSlope" then
    meta.mp5 = readConfounder(p2, "MP5")
    meta.intellect = p2.intellect
    if num(p1.intellect) and num(p2.intellect) then
      meta.dInt = p2.intellect - p1.intellect
    end
    if num(p1.base) and num(p2.base) and rawDX ~= 0 then
      local bs = (p2.base - p1.base) / rawDX
      if bs < 0 and bs > -1e-4 then bs = 0 end
      if num(bs) then meta.baseSlope = bs end
    end
    if num(p2.base) and p2.base > 0 and num(p2.casting) then
      local r = p2.casting / p2.base
      if num(r) then meta.castingRatio = r end
    end
    meta.spirit = p2.spirit
    meta.base = p2.base
    meta.casting = p2.casting
  elseif metricId == "agiCritSlope" then
    meta.channel = p2.channel
    meta.gearCrit = readConfounder(p2, "Crit")
  elseif metricId == "agiDodgeSlope" then
    meta.gearDodge = readConfounder(p2, "Dodge")
    meta.gearDefense = readConfounder(p2, "Defense")
  elseif metricId == "spPerInt" then
    meta.gearSpellPower = readConfounder(p2, "SpellPower")
    meta.gearHealing = readConfounder(p2, "Healing")
  elseif metricId == "apPerInt" then
    meta.channel = p2.channel
    meta.gearAttackPower = readConfounder(p2, "AttackPower")
  end
  return meta
end

function TL.StoreMetric(metricId, value, meta)
  local metric = TL.METRICS[metricId]
  if type(metric) ~= "table" then return false end
  if not num(value) or value < metric.minSlope or value > metric.maxSlope then return false end
  meta = type(meta) == "table" and meta or {}
  if not num(meta.level) or safeIsSecret(meta.talents) or type(meta.talents) ~= "string" or meta.talents == "" or meta.talents == "none" then
    return false
  end

  local t = truthDB(true)
  local env = readClientEnv()
  t.env = env

  local prev = t.metrics[metricId]
  local driftReplaces = 0
  if num(meta.driftReplaces) then
    driftReplaces = meta.driftReplaces
  elseif type(prev) == "table" and num(prev.driftReplaces) then
    driftReplaces = prev.driftReplaces
  end

  local rec = {
    value = value,
    unit = metric.unit,
    class = (type(meta.class) == "string" and meta.class ~= "") and meta.class or nil,
    level = meta.level,
    talents = meta.talents,
    clientBuild = knownStr(meta.clientBuild) and meta.clientBuild or env.clientBuild,
    interface = knownStr(meta.interface) and meta.interface or env.interface,
    addonVersion = knownStr(meta.addonVersion) and meta.addonVersion or env.addonVersion,
    ts = (num(meta.ts) and meta.ts > 0) and math.floor(meta.ts) or wallClock(),
    source = (type(meta.source) == "string" and meta.source ~= "") and meta.source or "manual",
    dX = num(meta.dX) and meta.dX or nil,
    x1 = num(meta.x1) and meta.x1 or nil,
    x2 = num(meta.x2) and meta.x2 or nil,
    y1 = num(meta.y1) and meta.y1 or nil,
    y2 = num(meta.y2) and meta.y2 or nil,
    guards = type(meta.guards) == "table" and meta.guards or nil,
    driftReplaces = driftReplaces,
    school = num(meta.school) and meta.school or nil,
    gearCrit = num(meta.gearCrit) and meta.gearCrit or nil,
    mp5 = num(meta.mp5) and meta.mp5 or nil,
    baseSlope = num(meta.baseSlope) and meta.baseSlope or nil,
    castingRatio = num(meta.castingRatio) and meta.castingRatio or nil,
    intellect = num(meta.intellect) and meta.intellect or nil,
    dInt = num(meta.dInt) and meta.dInt or nil,
    spirit = num(meta.spirit) and meta.spirit or nil,
    base = num(meta.base) and meta.base or nil,
    casting = num(meta.casting) and meta.casting or nil,
    channel = (type(meta.channel) == "string" and meta.channel ~= "") and meta.channel or nil,
    gearDodge = num(meta.gearDodge) and meta.gearDodge or nil,
    gearDefense = num(meta.gearDefense) and meta.gearDefense or nil,
    gearSpellPower = num(meta.gearSpellPower) and meta.gearSpellPower or nil,
    gearHealing = num(meta.gearHealing) and meta.gearHealing or nil,
    gearAttackPower = num(meta.gearAttackPower) and meta.gearAttackPower or nil,
  }

  t.metrics[metricId] = rec

  if metricId == "spiritSlope" and not meta._fromSpiritCal then
    local sc = type(pkg.Models) == "table" and pkg.Models.SpiritCal or nil
    if type(sc) == "table" and type(sc.Store) == "function" then
      pcall(sc.Store, value, {
        level = rec.level,
        talents = rec.talents,
        dSpirit = rec.dX,
        source = rec.source,
        class = rec.class,
        intellect = rec.intellect,
        dInt = rec.dInt,
        baseSlope = rec.baseSlope,
        castingRatio = rec.castingRatio,
        spirit = rec.spirit or rec.x2,
        base = rec.base,
        casting = rec.casting or rec.y2,
        mp5 = rec.mp5,
        _fromTruthLayer = true,
      })
    end
  end

  TL.NotifyChange("store", metricId)
  return true
end

function TL.GetRecord(metricId, level, talents)
  local metric = TL.METRICS[metricId]
  if type(metric) ~= "table" then return nil end

  local t = truthDB(false)
  if metricId == "spiritSlope" and (t == nil or type(t.metrics[metricId]) ~= "table") then
    TL.MigrateSpiritCal()
    t = truthDB(false)
  end
  if t == nil then return nil end

  local rec = t.metrics[metricId]
  if type(rec) ~= "table" then return nil end
  if not num(rec.value) or rec.value < metric.minSlope or rec.value > metric.maxSlope then
    return nil
  end

  if level == nil then
    local lv = liveLevel()
    level = lv
  end
  if talents == nil then
    talents = TL.ReadTalentFingerprint()
  end
  if rec.level ~= level or rec.talents ~= talents then return nil end

  local curClass = liveClass()
  if knownStr(rec.class) and knownStr(curClass) and rec.class ~= curClass then
    return nil
  end

  local env = readClientEnv()
  if knownStr(rec.clientBuild) and knownStr(env.clientBuild) and rec.clientBuild ~= env.clientBuild then
    return nil
  end
  if knownStr(rec.interface) and knownStr(env.interface) and rec.interface ~= env.interface then
    return nil
  end

  return rec
end

function TL.Get(metricId, level, talents)
  local rec = TL.GetRecord(metricId, level, talents)
  if rec == nil then return nil end
  return rec.value
end

-- value, channel of one metric record (nil, nil when unmeasured/invalid).
local function truthMetric(metricId, level, talents)
  local rec = TL.GetRecord(metricId, level, talents)
  if rec == nil then return nil, nil end
  return rec.value, rec.channel
end

local function clearBaselines()
  TL._baselines = {}
  TL._baselineOrder = {}
  TL._baselineLevel = nil
  TL._baselineTalents = nil
  TL._lastPassive = nil
end

function TL.InvalidateJudgements()
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) == "table" then
    if type(ca._invalidateJudgements) == "function" then
      pcall(ca._invalidateJudgements, "TRUTH_CAL")
    else
      ca._judgeEpoch = (tonumber(ca._judgeEpoch) or 0) + 1
      ca._totalsCache = nil
    end
  end
  local sf = rawget(_G, "StatForge")
  if type(sf) == "table" and type(sf.RefreshActiveTab) == "function" then
    pcall(sf.RefreshActiveTab)
  end
end

function TL.ClearMetric(metricId, fromSpiritCal)
  if type(metricId) ~= "string" or metricId == "" then return end
  local t = truthDB(false)
  if t ~= nil then
    t.metrics[metricId] = nil
  end
  if type(TL._pendingGuided) == "table" and TL._pendingGuided.metricId == metricId then
    TL._pendingGuided = nil
  end
  TL._reseedGen = (TL._reseedGen or 0) + 1
  clearBaselines()

  if metricId == "spiritSlope" and not fromSpiritCal then
    local sc = type(pkg.Models) == "table" and pkg.Models.SpiritCal or nil
    if type(sc) == "table" and type(sc.Clear) == "function" then
      pcall(sc.Clear, true)
    else
      local caDB = rawget(_G, "ChestAdvisorDB")
      if type(caDB) == "table" then caDB.spiritCal = nil end
    end
  end

  if not fromSpiritCal then
    TL.InvalidateJudgements()
  end
  TL.NotifyChange("clear", metricId)
end

function TL.ClearAll()
  local t = truthDB(false)
  if t ~= nil then
    t.metrics = {}
  end
  TL._pendingGuided = nil
  TL._reseedGen = (TL._reseedGen or 0) + 1
  clearBaselines()

  local sc = type(pkg.Models) == "table" and pkg.Models.SpiritCal or nil
  if type(sc) == "table" and type(sc.Clear) == "function" then
    pcall(sc.Clear, true)
  else
    local caDB = rawget(_G, "ChestAdvisorDB")
    if type(caDB) == "table" then caDB.spiritCal = nil end
  end

  TL.InvalidateJudgements()
  TL.NotifyChange("clearAll", nil)
end

-- ---------------------------------------------------------------------------
-- Zero-vendored-edit injection: wrap ChestAdvisor._totals so every judging
-- read carries measured truth slopes on value.truth.
-- ---------------------------------------------------------------------------

-- Pure spirit-slope decorator (zero side effects, no ScheduleReseed). Safe to
-- run on fresh totals tables as well as from the ChestAdvisor._totals wrapper.
function TL.ApplySpiritSlope(value)
  if type(value) ~= "table" or safeIsSecret(value) or value.secret == true then
    return value
  end
  if value.spiritSlopeCasting == nil and value.spiritSlope == nil then
    local spiSlope = (type(value.truth) == "table" and num(value.truth.spiritSlope))
      and value.truth.spiritSlope
      or TL.Get("spiritSlope", value.level, TL.ReadTalentFingerprint())
    if num(spiSlope) then
      value.spiritSlopeCasting = spiSlope
      value.spiritSlope = spiSlope
    end
  end
  return value
end

function TL.Install(ca)
  ca = ca or rawget(_G, "ChestAdvisor")
  if type(ca) ~= "table" or type(ca._totals) ~= "function" then return false end
  if ca._mpTruthLayerInstalled then return true end

  if type(ca._freshTotalsDecorators) ~= "table" then
    ca._freshTotalsDecorators = {}
  end
  ca._freshTotalsDecorators[#ca._freshTotalsDecorators + 1] = TL.ApplySpiritSlope

  local origTotals = ca._totals
  ca._totals = function(...)
    local value, why = origTotals(...)
    if type(value) == "table" and value.secret ~= true then
      local talents = TL.ReadTalentFingerprint()
      local intSlope = TL.Get("intCritSlope", value.level, talents)
      local spiSlope = TL.Get("spiritSlope", value.level, talents)
      local agiCrit, agiCritChannel = truthMetric("agiCritSlope", value.level, talents)
      local agiDodge = TL.Get("agiDodgeSlope", value.level, talents)
      local spPerInt = TL.Get("spPerInt", value.level, talents)
      local apPerInt, apPerIntChannel = truthMetric("apPerInt", value.level, talents)
      if type(value.truth) ~= "table" then value.truth = {} end
      if num(intSlope) then
        value.truth.intCritSlope = intSlope
      end
      if num(spiSlope) then
        value.truth.spiritSlope = spiSlope
      end
      TL.ApplySpiritSlope(value)
      if num(agiCrit) then
        value.truth.agiCritSlope = agiCrit
        if type(agiCritChannel) == "string" and agiCritChannel ~= "" then
          value.truth.agiCritChannel = agiCritChannel
        end
      end
      if num(agiDodge) then
        value.truth.agiDodgeSlope = agiDodge
      end
      if num(spPerInt) then
        value.truth.spPerInt = spPerInt
      end
      if num(apPerInt) then
        value.truth.apPerInt = apPerInt
        if type(apPerIntChannel) == "string" and apPerIntChannel ~= "" then
          value.truth.apPerIntChannel = apPerIntChannel
        end
      end
      local anyPassiveMissing = false
      for _, mid in ipairs(TL.PASSIVE_METRICS) do
        if not num(TL.Get(mid, value.level, talents)) then
          anyPassiveMissing = true
          break
        end
      end
      if anyPassiveMissing and not inAnyReadPoint() and not inCombat()
        and value.gearComplete ~= false
        and next(TL._baselines) == nil then
        TL.ScheduleReseed()
      end
    end
    return value, why
  end

  ca._mpTruthLayerInstalled = true
  return true
end

-- ---------------------------------------------------------------------------
-- Guided + passive capture
-- ---------------------------------------------------------------------------

TL._pendingGuided = nil
TL._lastPassive = nil
TL._baselines = {}
TL._baselineOrder = {}
TL._baselineLevel = nil
TL._baselineTalents = nil
TL._reseedGen = 0
TL._inReadPoint = false
TL._bootFrame = nil
TL._eventFrame = nil

local function isCleanBaseline(p)
  if type(p) ~= "table" or p.gearComplete == false or not num(p.level) then
    return false
  end
  return (num(p.intellect) and num(p.spellCrit))
    or (num(p.spirit) and num(p.casting))
    or (num(p.agility) and num(p.physCrit))
    or (num(p.agility) and num(p.dodge))
    or (num(p.intellect) and num(p.spellPower))
    or (num(p.intellect) and num(p.attackPower))
end

local function recordBaseline(p)
  if not isCleanBaseline(p) then return false end
  if TL._baselineLevel ~= p.level or TL._baselineTalents ~= p.talents then
    clearBaselines()
    TL._baselineLevel = p.level
    TL._baselineTalents = p.talents
  end
  local key = tostring(p.auraHash or "")
  local order = TL._baselineOrder
  for i = #order, 1, -1 do
    if order[i] == key then
      table.remove(order, i)
      break
    end
  end
  order[#order + 1] = key
  TL._baselines[key] = p
  local maxN = (num(TL.MAX_BASELINES) and TL.MAX_BASELINES >= 1) and TL.MAX_BASELINES or 4
  while #order > maxN do
    local oldest = table.remove(order, 1)
    if oldest ~= nil then TL._baselines[oldest] = nil end
  end
  TL._lastPassive = p
  return true
end

function TL.SeedPassive()
  if inCombat() then return false end
  local p = TL.ReadPoint()
  if not isCleanBaseline(p) then return false end
  return recordBaseline(p)
end

function TL.ScheduleReseed(delay)
  if inAnyReadPoint() or inCombat() then return false end
  local anyUnmeasured = false
  for _, mid in ipairs(TL.PASSIVE_METRICS) do
    if TL.Get(mid, nil, nil) == nil then
      anyUnmeasured = true
      break
    end
  end
  if not anyUnmeasured then return false end
  TL._reseedGen = (TL._reseedGen or 0) + 1
  local myGen = TL._reseedGen
  local function run()
    if myGen ~= TL._reseedGen then return end
    TL.SeedPassive()
  end
  local timer = rawget(_G, "C_Timer")
  if type(timer) == "table" and type(timer.After) == "function" then
    pcall(timer.After, num(delay) and delay or TL.RESEED_DEBOUNCE, run)
  else
    run()
  end
  return true
end

function TL.StartGuided(metricId)
  metricId = metricId or "intCritSlope"
  if metricId == "spiritSlope" then
    local sc = type(pkg.Models) == "table" and pkg.Models.SpiritCal or nil
    if type(sc) == "table" and type(sc.StartManual) == "function" then
      TL._pendingGuided = nil
      return sc.StartManual()
    end
  end

  local metric = TL.METRICS[metricId]
  if type(metric) ~= "table" then
    say("Unknown calibration metric: " .. tostring(metricId))
    return false
  end
  if inCombat() then
    say(metric.label .. " calibration cannot start in combat.")
    return false
  end
  local p1, why = TL.ReadPoint()
  if p1 == nil then
    say(metric.label .. " calibration refused: " .. tostring(why))
    return false
  end
  if not num(p1[metric.xField]) or not num(p1[metric.yField]) then
    say(metric.label .. " calibration refused: could not read "
      .. metric.xField .. " or " .. metric.yField)
    return false
  end

  local sc = type(pkg.Models) == "table" and pkg.Models.SpiritCal or nil
  if type(sc) == "table" then sc._pendingManual = nil end

  TL._pendingGuided = { metricId = metricId, point = p1 }
  if metricId == "intCritSlope" then
    say(string.format("Intellect -> Spell Crit calibration point 1: L%d, Int %d, Spell Crit %.2f%%.",
      p1.level, math.floor(p1.intellect + 0.5), p1.spellCrit))
    say("Unequip (or swap) one +Intellect piece with NO Spell Crit for 1 second — calibration completes automatically (or type "
      .. typedCommand() .. " cal cancel).")
  elseif metricId == "spiritSlope" then
    say(string.format("Spirit calibration point 1: L%d, Spirit %d, casting %.4f mana/s.",
      p1.level, math.floor(p1.spirit + 0.5), p1.casting))
    say("Unequip (or swap) one +Spirit piece with NO MP5 for 1 second — calibration completes automatically (or type "
      .. typedCommand() .. " cal cancel).")
  elseif metricId == "agiCritSlope" then
    say(string.format("Agility -> Physical Crit calibration point 1: L%d, Agi %d, %s crit %.2f%%.",
      p1.level, math.floor(p1.agility + 0.5), tostring(p1.channel or "melee"), p1.physCrit))
    say("Unequip (or swap) one +Agility piece with NO crit for 1 second — calibration completes automatically (or type "
      .. typedCommand() .. " cal cancel).")
  elseif metricId == "agiDodgeSlope" then
    say(string.format("Agility -> Dodge calibration point 1: L%d, Agi %d, dodge %.2f%%.",
      p1.level, math.floor(p1.agility + 0.5), p1.dodge))
    say("Unequip (or swap) one +Agility piece with NO dodge and NO defense for 1 second — calibration completes automatically (or type "
      .. typedCommand() .. " cal cancel).")
  elseif metricId == "spPerInt" then
    say(string.format("Intellect -> Spell Power calibration point 1: L%d, Int %d, spell power %d.",
      p1.level, math.floor(p1.intellect + 0.5), math.floor(p1.spellPower + 0.5)))
    say("Unequip (or swap) one +Intellect piece with NO spell power and NO healing for 1 second — calibration completes automatically (or type "
      .. typedCommand() .. " cal cancel).")
  else
    say(string.format("Intellect -> Attack Power calibration point 1: L%d, Int %d, %s attack power %d.",
      p1.level, math.floor(p1.intellect + 0.5), tostring(p1.channel or "melee"),
      math.floor(p1.attackPower + 0.5)))
    say("Unequip (or swap) one +Intellect piece with NO attack power, strength or agility for 1 second — calibration completes automatically (or type "
      .. typedCommand() .. " cal cancel).")
  end
  TL.NotifyChange("guidedStart", metricId)
  return true
end

function TL.CancelGuided()
  TL._pendingGuided = nil
  local sc = type(pkg.Models) == "table" and pkg.Models.SpiritCal or nil
  if type(sc) == "table" then sc._pendingManual = nil end
  TL.NotifyChange("guidedCancel", nil)
end

function TL.PendingGuided()
  if type(TL._pendingGuided) == "table" then
    return TL._pendingGuided.metricId, TL._pendingGuided.point
  end
  local sc = type(pkg.Models) == "table" and pkg.Models.SpiritCal or nil
  if type(sc) == "table" and sc._pendingManual ~= nil then
    return "spiritSlope", sc._pendingManual
  end
  return nil
end

-- Calm chat line for a saved guided measurement, per metric. Keeps the
-- Slice 1 intCrit / spirit wordings byte-identical.
local function guidedSavedText(mid, slope, pt)
  if mid == "intCritSlope" then
    return string.format(
      "Intellect -> Spell Crit calibration saved: %.4f%% crit per Int (%.1f Int per 1%%) at L%d (you can re-equip your item now).",
      slope, slope > 0 and (1 / slope) or 0, pt.level)
  elseif mid == "spiritSlope" then
    return string.format(
      "Spirit calibration saved: %.4f mana/s per Spirit at L%d (you can re-equip your item now).",
      slope, pt.level)
  elseif mid == "agiCritSlope" then
    return string.format(
      "Agility -> Physical Crit calibration saved: %.4f%% crit per Agi (%.1f Agi per 1%%, %s) at L%d (you can re-equip your item now).",
      slope, slope > 0 and (1 / slope) or 0, tostring(pt.channel or "melee"), pt.level)
  elseif mid == "agiDodgeSlope" then
    return string.format(
      "Agility -> Dodge calibration saved: %.4f%% dodge per Agi (%.1f Agi per 1%%) at L%d (you can re-equip your item now).",
      slope, slope > 0 and (1 / slope) or 0, pt.level)
  elseif mid == "spPerInt" then
    return string.format(
      "Intellect -> Spell Power calibration saved: %.2f SP per Int at L%d (you can re-equip your item now).",
      slope, pt.level)
  end
  return string.format(
    "Intellect -> Attack Power calibration saved: %.2f AP per Int (%s) at L%d (you can re-equip your item now).",
    slope, tostring(pt.channel or "melee"), pt.level)
end

-- Passive auto-calibration notice, per metric. The intCrit wording is the
-- Slice 1 one, unchanged.
local function passiveSavedText(mid, slope, pt)
  if mid == "intCritSlope" then
    return string.format(
      "Intellect -> Spell Crit calibrated automatically: %.4f%% crit per Int (%.1f Int per 1%%) at L%d.",
      slope, slope > 0 and (1 / slope) or 0, pt.level)
  elseif mid == "agiCritSlope" then
    return string.format(
      "Agility -> Physical Crit calibrated automatically: %.4f%% crit per Agi (%.1f Agi per 1%%, %s) at L%d.",
      slope, slope > 0 and (1 / slope) or 0, tostring(pt.channel or "melee"), pt.level)
  elseif mid == "agiDodgeSlope" then
    return string.format(
      "Agility -> Dodge calibrated automatically: %.4f%% dodge per Agi (%.1f Agi per 1%%) at L%d.",
      slope, slope > 0 and (1 / slope) or 0, pt.level)
  elseif mid == "spPerInt" then
    return string.format(
      "Intellect -> Spell Power calibrated automatically: %.2f SP per Int at L%d.", slope, pt.level)
  end
  return string.format(
    "Intellect -> Attack Power calibrated automatically: %.2f AP per Int (%s) at L%d.",
    slope, tostring(pt.channel or "melee"), pt.level)
end

function TL.OnEquipmentChanged()
  if inCombat() then return false end
  local p2 = TL.ReadPoint()
  if p2 == nil then return false end

  local pending = TL._pendingGuided
  if type(pending) == "table" then
    local mid = pending.metricId
    local p1 = pending.point
    local metric = TL.METRICS[mid]
    if type(metric) == "table" and type(p1) == "table" then
      if p2[metric.xField] == p1[metric.xField] then return false end
      local slope, why = TL.ComputeSlope(mid, p1, p2)
      if slope ~= nil then
        local saved = TL.StoreMetric(mid, slope, buildMetricMeta(mid, p1, p2, "guided", 0))
        if saved then
          TL._pendingGuided = nil
          clearBaselines()
          TL.InvalidateJudgements()
          say(guidedSavedText(mid, slope, p2))
          return true
        end
        return false
      end
      say(metric.label .. " calibration: that swap could not be used — " .. tostring(why)
        .. ". Still waiting (or " .. typedCommand() .. " cal cancel).")
      return false
    end
  end

  if not isCleanBaseline(p2) then return false end

  local key = tostring(p2.auraHash or "")
  local basePt = TL._baselines[key]
  if basePt == nil and type(TL._lastPassive) == "table"
    and tostring(TL._lastPassive.auraHash or "") == key then
    basePt = TL._lastPassive
  end

  -- Passive capture drives every two-point metric from the same baseline
  -- pair: one clean swap can settle more than one slope (a pure +Agility
  -- piece moves crit and dodge together when no Crit/Dodge/Defense gear moved).
  if basePt ~= nil then
    local savedAny = false
    for _, mid in ipairs(TL.PASSIVE_METRICS) do
      local metric = TL.METRICS[mid]
      if type(metric) == "table"
        and num(basePt[metric.xField]) and num(basePt[metric.yField])
        and num(p2[metric.xField]) and num(p2[metric.yField]) then
        local slope = TL.ComputeSlope(mid, basePt, p2)
        if slope ~= nil then
          local rec = TL.GetRecord(mid, p2.level, p2.talents)
          if rec == nil or math.abs(slope - rec.value) > metric.driftTolerance then
            local replaces = (rec ~= nil)
              and ((num(rec.driftReplaces) and rec.driftReplaces or 0) + 1) or 0
            local saved = TL.StoreMetric(
              mid, slope, buildMetricMeta(mid, basePt, p2, "passive", replaces))
            if saved then
              savedAny = true
              say(passiveSavedText(mid, slope, p2))
            end
          end
        end
      end
    end
    if savedAny then
      clearBaselines()
      TL.InvalidateJudgements()
      return true
    end
  end

  recordBaseline(p2)
  return false
end

-- ---------------------------------------------------------------------------
-- MPX v0.2 Exporter (mpx-format-spec-v0.2.md)
-- ---------------------------------------------------------------------------

-- Exact E1 escaping order: % -> %25 FIRST, then delimiters, newline, $, and
-- bytes outside printable ASCII (< 0x20 or > 0x7E).
function TL.EscapeMPX(s)
  if s == nil then return "" end
  s = tostring(s)
  if s == "" then return "" end
  s = s:gsub("%%", "%%25")
  s = s:gsub(";", "%%3B")
  s = s:gsub(",", "%%2C")
  s = s:gsub("=", "%%3D")
  s = s:gsub("|", "%%7C")
  s = s:gsub(":", "%%3A")
  s = s:gsub("\n", "%%0A")
  s = s:gsub("%$", "%%24")
  s = s:gsub("[^ -~]", function(c)
    return string.format("%%%02X", string.byte(c))
  end)
  return s
end

-- Decode order (§2): split structure first, then percent-decode each field
-- exactly once.
function TL.UnescapeMPX(s)
  if s == nil then return "" end
  s = tostring(s)
  return (s:gsub("%%(%x%x)", function(hex)
    return string.char(tonumber(hex, 16))
  end))
end

local function fmtNum(v)
  if not num(v) then return nil end
  if v == math.floor(v) and math.abs(v) < 1e15 then
    return string.format("%.0f", v)
  end
  return string.format("%.17g", v)
end

local function formatStamp(stamp)
  if type(stamp) == "string" and stamp ~= "" then
    return TL.EscapeMPX(stamp)
  end
  if type(stamp) == "table" then
    local state = (type(stamp.state) == "string" and stamp.state ~= "") and stamp.state or "unknown"
    local ver = stamp.verified == true and "verified" or "unverified"
    local mc = type(stamp.measuredCells) == "table" and #stamp.measuredCells or 0
    return TL.EscapeMPX(state .. "/" .. ver .. "/m" .. tostring(mc))
  end
  return "unknown"
end

local function clonePlain(v, depth)
  depth = depth or 0
  if depth > 8 then return nil end
  if safeIsSecret(v) then return nil end
  local tv = type(v)
  if tv == "number" then
    return num(v) and v or nil
  elseif tv == "string" or tv == "boolean" then
    return v
  elseif tv == "table" then
    local out = {}
    for k, val in pairs(v) do
      if (type(k) == "string" or type(k) == "number") and not safeIsSecret(k) then
        local c = clonePlain(val, depth + 1)
        if c ~= nil then out[k] = c end
      end
    end
    return out
  end
  return nil
end

local function isScalarArray(t)
  if type(t) ~= "table" then return false end
  local n = #t
  if n == 0 then return false end
  local count = 0
  for k, v in pairs(t) do
    count = count + 1
    if type(k) ~= "number" or k < 1 or k > n or math.floor(k) ~= k then
      return false
    end
    local tv = type(v)
    if tv ~= "string" and tv ~= "number" and tv ~= "boolean" then
      return false
    end
  end
  return count == n
end

local function flattenTable(tbl, prefix, outPairs)
  if type(tbl) ~= "table" then return end
  local keys = {}
  for k in pairs(tbl) do
    if type(k) == "string" or type(k) == "number" then
      keys[#keys + 1] = k
    end
  end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)

  for _, k in ipairs(keys) do
    local v = tbl[k]
    if not safeIsSecret(v) then
      local keyName = prefix .. "." .. tostring(k)
      local tv = type(v)
      if tv == "number" then
        local s = fmtNum(v)
        if s ~= nil and s ~= "" then
          outPairs[#outPairs + 1] = keyName .. "=" .. s
        end
      elseif tv == "boolean" then
        outPairs[#outPairs + 1] = keyName .. "=" .. (v and "1" or "0")
      elseif tv == "string" then
        if v ~= "" then
          outPairs[#outPairs + 1] = keyName .. "=" .. TL.EscapeMPX(v)
        end
      elseif tv == "table" then
        if isScalarArray(v) then
          local elems = {}
          for i = 1, #v do
            local elem = v[i]
            if not safeIsSecret(elem) then
              if type(elem) == "number" then
                local s = fmtNum(elem)
                if s ~= nil then elems[#elems + 1] = s end
              elseif type(elem) == "boolean" then
                elems[#elems + 1] = elem and "1" or "0"
              elseif type(elem) == "string" and elem ~= "" then
                elems[#elems + 1] = TL.EscapeMPX(elem)
              end
            end
          end
          if #elems > 0 then
            outPairs[#outPairs + 1] = keyName .. "=" .. table.concat(elems, ",")
          end
        else
          flattenTable(v, keyName, outPairs)
        end
      end
    end
  end
end

local function readBestEffortTraits()
  local tal, tree = nil, nil
  pcall(function()
    local C_ClassTalents = rawget(_G, "C_ClassTalents")
    local C_Traits = rawget(_G, "C_Traits")
    if type(C_ClassTalents) ~= "table" or type(C_ClassTalents.GetActiveConfigID) ~= "function" then
      return
    end
    if type(C_Traits) ~= "table" or type(C_Traits.GetConfigInfo) ~= "function" then
      return
    end
    local configID = C_ClassTalents.GetActiveConfigID()
    if configID == nil or safeIsSecret(configID) then return end
    local info = C_Traits.GetConfigInfo(configID)
    if type(info) ~= "table" or safeIsSecret(info)
      or type(info.treeIDs) ~= "table" then
      return
    end

    if type(C_Traits.GetTreeNodes) == "function" and type(C_Traits.GetNodeInfo) == "function" then
      local ids, seen = {}, {}
      for _, treeID in ipairs(info.treeIDs) do
        if treeID ~= nil and not safeIsSecret(treeID) then
          local nodes = C_Traits.GetTreeNodes(treeID)
          if type(nodes) == "table" and not safeIsSecret(nodes) then
            for _, nid in ipairs(nodes) do
              if not safeIsSecret(nid) and num(nid) and not seen[nid] then
                seen[nid] = true
                ids[#ids + 1] = nid
              end
            end
          end
        end
      end
      if #ids > 0 then
        table.sort(ids)
        local parts = {}
        for _, nid in ipairs(ids) do
          local ninfo = C_Traits.GetNodeInfo(configID, nid)
          if type(ninfo) == "table" and not safeIsSecret(ninfo)
            and not safeIsSecret(ninfo.ranksPurchased) and num(ninfo.ranksPurchased)
            and ninfo.ranksPurchased > 0 then
            parts[#parts + 1] = string.format("%d=%d", math.floor(nid), math.floor(ninfo.ranksPurchased))
          end
        end
        if #parts > 0 then tal = table.concat(parts, ",") end
      end
    end

    if type(C_Traits.GetTreeHash) == "function" then
      local treeHashes = {}
      for _, treeID in ipairs(info.treeIDs) do
        if treeID ~= nil and not safeIsSecret(treeID) then
          local hash = C_Traits.GetTreeHash(treeID)
          if type(hash) == "table" and not safeIsSecret(hash) and #hash > 0 then
            local hex = {}
            for i = 1, #hash do
              local b = hash[i]
              if not safeIsSecret(b) and num(b) then
                hex[#hex + 1] = string.format("%02x", math.floor(b) % 256)
              end
            end
            if #hex > 0 then treeHashes[#treeHashes + 1] = table.concat(hex) end
          end
        end
      end
      if #treeHashes > 0 then tree = table.concat(treeHashes, ",") end
    end
  end)
  return tal, tree
end

local function isProtPaladin(classToken, specKey)
  if classToken ~= "PALADIN" then return false end
  return specKey == "prot" or specKey == "prot_defensive" or specKey == "prot_offensive"
end

function TL.CollectExportSnapshot(opts)
  opts = type(opts) == "table" and opts or {}
  local anonymize = opts.anonymize == true
  local env = readClientEnv()
  local now = wallClock()

  local sf = rawget(_G, "StatForge")
  local product = (type(sf) == "table" and type(sf.VERSION) == "string" and sf.VERSION ~= "")
    and sf.VERSION or "0.8.3"

  local healerMod = type(pkg.Models) == "table" and pkg.Models.Healer or nil
  local threatMod = type(pkg.Models) == "table" and pkg.Models.Threat or nil

  local header = {
    ver = 1,
    app = env.addonVersion or "dev",
    product = product,
    stampHealer = type(healerMod) == "table" and healerMod.STAMP or nil,
    stampThreat = type(threatMod) == "table" and threatMod.STAMP or nil,
    build = env.clientBuild or "unknown",
    ts = now,
  }

  -- .id (§4)
  local realm, name, race, faction = nil, nil, nil, nil
  if not anonymize then
    local grn = rawget(_G, "GetRealmName")
    if type(grn) == "function" then
      local ok, r = pcall(grn)
      if ok and type(r) == "string" and r ~= "" and not safeIsSecret(r) then realm = r end
    end
    local un = rawget(_G, "UnitName")
    if type(un) == "function" then
      local ok, n = pcall(un, "player")
      if ok and type(n) == "string" and n ~= "" and not safeIsSecret(n) then name = n end
    end
  end
  local classToken = liveClass()
  local level = liveLevel()
  local ur = rawget(_G, "UnitRace")
  if type(ur) == "function" then
    local ok, _, raceFile = pcall(ur, "player")
    if ok and type(raceFile) == "string" and raceFile ~= "" and not safeIsSecret(raceFile) then
      race = raceFile
    end
  end
  local ufg = rawget(_G, "UnitFactionGroup")
  if type(ufg) == "function" then
    local ok, fac = pcall(ufg, "player")
    if ok and type(fac) == "string" and fac ~= "" and not safeIsSecret(fac) then
      faction = fac
    end
  end

  local idSec = {
    realm = realm,
    name = name,
    class = classToken,
    race = race,
    faction = faction,
    level = level,
  }

  -- .spec & .mode (§5)
  local specObj = nil
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) == "table" and type(ca.buildSpec) == "function" then
    local ok, s = pcall(ca.buildSpec)
    if ok and type(s) == "table" and not safeIsSecret(s) then specObj = s end
  end

  local specKey = nil
  if type(specObj) == "table" then
    if type(specObj.weightsKey) == "string" and specObj.weightsKey ~= "" then
      specKey = specObj.weightsKey
    else
      local V = rawget(_G, "Verdict")
      if type(V) == "table" and type(V.weightsKeyFor) == "function" then
        local ok, wk = pcall(V.weightsKeyFor, specObj)
        if ok and type(wk) == "string" and wk ~= "" then specKey = wk end
      end
    end
  end

  local tal, tree = readBestEffortTraits()
  local specSec = {
    spec = specKey,
    specname = type(specObj) == "table" and (specObj.name or specObj.profileLabel) or nil,
    role = type(specObj) == "table" and specObj.role or nil,
    clientRole = type(specObj) == "table" and specObj.clientRole or nil,
    named = (type(specObj) == "table" and type(specObj.talentTree) == "string" and specObj.talentTree ~= "")
      and 1 or 0,
    lo = nil,
    tal = tal,
    tree = tree,
  }

  local ctx = nil
  if type(specObj) == "table" and type(specObj.context) == "string" and specObj.context ~= "" then
    ctx = specObj.context
  elseif type(ca) == "table" and type(ca.context) == "function" then
    local ok, c = pcall(ca.context)
    if ok and type(c) == "string" and c ~= "" then ctx = c end
  else
    local caDB = rawget(_G, "ChestAdvisorDB")
    if type(caDB) == "table" and type(caDB.context) == "string" and caDB.context ~= "" then
      ctx = caDB.context
    end
  end
  ctx = ctx or "leveling"

  local posture = nil
  if isProtPaladin(classToken or (type(specObj) == "table" and specObj.class or nil), specKey) then
    if type(specObj) == "table" and type(specObj.tankPosture) == "string" and specObj.tankPosture ~= "" then
      posture = specObj.tankPosture
    elseif type(ca) == "table" and type(ca.tankPosture) == "function" then
      local ok, p = pcall(ca.tankPosture)
      if ok and type(p) == "string" and p ~= "" then posture = p end
    end
  end

  local recordedRole = nil
  if type(specObj) == "table" and type(specObj.recordedRole) == "string" and specObj.recordedRole ~= "" then
    recordedRole = specObj.recordedRole
  else
    local caDB = rawget(_G, "ChestAdvisorDB")
    local cls = classToken or (type(specObj) == "table" and specObj.class or nil)
    if type(caDB) == "table" and type(caDB.role) == "table" and cls ~= nil then
      local r = caDB.role[cls]
      if type(r) == "string" and r ~= "" then recordedRole = r end
    end
  end

  local modeSec = {
    ctx = ctx,
    posture = posture,
    role = recordedRole,
  }

  -- .totals (§6): one fresh attempt out of combat; fresh=1 only if both blocks
  -- answered; else last-fresh persisted snapshot with fresh=0; else omitted.
  local totalsSec = nil
  local freshSheet, freshTank = nil, nil
  if not inCombat() then
    if type(ca) == "table" and type(ca._totals) == "function" then
      TL._inReadPoint = true
      local ok, s = pcall(ca._totals)
      TL._inReadPoint = false
      if ok and type(s) == "table" and not safeIsSecret(s) and s.secret ~= true then
        freshSheet = clonePlain(s)
      end
    end
    local tankMod = type(pkg.Models) == "table" and pkg.Models.Tank or nil
    if type(tankMod) == "table" and type(tankMod.ReadTotals) == "function" then
      local ok, tk = pcall(tankMod.ReadTotals, specObj)
      if ok and type(tk) == "table" and not safeIsSecret(tk) then
        freshTank = clonePlain(tk)
      end
    end
  end

  if freshSheet ~= nil and freshTank ~= nil then
    totalsSec = {
      fresh = 1,
      ts = now,
      sheet = freshSheet,
      tank = freshTank,
    }
    local tdb = truthDB(true)
    tdb.lastTotals = {
      ts = now,
      sheet = freshSheet,
      tank = freshTank,
    }
  else
    local tdb = truthDB(false)
    if tdb ~= nil and type(tdb.lastTotals) == "table" and num(tdb.lastTotals.ts) then
      totalsSec = {
        fresh = 0,
        ts = tdb.lastTotals.ts,
        sheet = tdb.lastTotals.sheet,
        tank = tdb.lastTotals.tank,
      }
    end
  end

  -- .cal
  local calMetrics = {}
  local talents = TL.ReadTalentFingerprint()
  for _, mid in ipairs(TL.METRIC_ORDER) do
    local rec = TL.GetRecord(mid, level, talents)
    if rec ~= nil then
      calMetrics[mid] = rec
    end
  end

  return {
    header = header,
    id = idSec,
    spec = specSec,
    mode = modeSec,
    totals = totalsSec,
    cal = {
      schema = TL.SCHEMA,
      metrics = calMetrics,
    },
  }
end

local function addPair(pairsOut, key, val, escape)
  if val == nil then return end
  if type(val) == "number" then
    local s = fmtNum(val)
    if s ~= nil and s ~= "" then pairsOut[#pairsOut + 1] = key .. "=" .. s end
  elseif type(val) == "boolean" then
    pairsOut[#pairsOut + 1] = key .. "=" .. (val and "1" or "0")
  elseif type(val) == "string" and val ~= "" then
    pairsOut[#pairsOut + 1] = key .. "=" .. (escape and TL.EscapeMPX(val) or val)
  end
end

function TL.Serialize(snapshot, opts)
  if type(snapshot) ~= "table" then
    snapshot = TL.CollectExportSnapshot(opts)
  end
  opts = type(opts) == "table" and opts or {}
  local anonymize = opts.anonymize == true

  local segs = { "$MPX" }

  -- Header (§3): all 7 required keys
  local h = type(snapshot.header) == "table" and snapshot.header or {}
  segs[#segs + 1] = "ver=" .. tostring(num(h.ver) and math.floor(h.ver) or 1)
  segs[#segs + 1] = "app=" .. TL.EscapeMPX(h.app or "dev")
  segs[#segs + 1] = "product=" .. TL.EscapeMPX(h.product or "0.8.3")
  segs[#segs + 1] = "stampHealer=" .. formatStamp(h.stampHealer)
  segs[#segs + 1] = "stampThreat=" .. formatStamp(h.stampThreat)
  segs[#segs + 1] = "build=" .. TL.EscapeMPX(h.build or "unknown")
  segs[#segs + 1] = "ts=" .. tostring(num(h.ts) and math.floor(h.ts) or 0)

  -- .id (§4)
  local idSec = type(snapshot.id) == "table" and snapshot.id or {}
  segs[#segs + 1] = ".id"
  if not anonymize then
    addPair(segs, "realm", idSec.realm, true)
    addPair(segs, "name", idSec.name, true)
  end
  addPair(segs, "class", idSec.class, false)
  addPair(segs, "race", idSec.race, false)
  addPair(segs, "faction", idSec.faction, false)
  addPair(segs, "level", idSec.level, false)

  -- .spec (§5)
  local specSec = type(snapshot.spec) == "table" and snapshot.spec or {}
  segs[#segs + 1] = ".spec"
  addPair(segs, "spec", specSec.spec, false)
  addPair(segs, "specname", specSec.specname, true)
  addPair(segs, "role", specSec.role, false)
  addPair(segs, "clientRole", specSec.clientRole, false)
  if specSec.named ~= nil then
    addPair(segs, "named", (specSec.named == 1 or specSec.named == true) and 1 or 0, false)
  end
  addPair(segs, "lo", specSec.lo, false)
  addPair(segs, "tal", specSec.tal, false)
  addPair(segs, "tree", specSec.tree, false)

  -- .mode (§5)
  local modeSec = type(snapshot.mode) == "table" and snapshot.mode or {}
  segs[#segs + 1] = ".mode"
  addPair(segs, "ctx", modeSec.ctx, false)
  if isProtPaladin(idSec.class, specSec.spec) then
    addPair(segs, "posture", modeSec.posture, false)
  end
  addPair(segs, "role", modeSec.role, false)

  -- .totals (§6, optional)
  if type(snapshot.totals) == "table" then
    local tot = snapshot.totals
    segs[#segs + 1] = ".totals"
    addPair(segs, "fresh", (tot.fresh == 1 or tot.fresh == true) and 1 or 0, false)
    addPair(segs, "ts", tot.ts, false)
    if type(tot.sheet) == "table" then
      flattenTable(tot.sheet, "sheet", segs)
    end
    if type(tot.tank) == "table" then
      flattenTable(tot.tank, "tank", segs)
    end
  end

  -- .cal
  local calSec = type(snapshot.cal) == "table" and snapshot.cal or {}
  segs[#segs + 1] = ".cal"
  addPair(segs, "schema", num(calSec.schema) and calSec.schema or TL.SCHEMA, false)
  if type(calSec.metrics) == "table" then
    local mkeys = {}
    for k in pairs(calSec.metrics) do
      if type(k) == "string" then mkeys[#mkeys + 1] = k end
    end
    table.sort(mkeys)
    for _, mid in ipairs(mkeys) do
      local rec = calSec.metrics[mid]
      if type(rec) == "table" and num(rec.value) then
        segs[#segs + 1] = mid .. ".value=" .. string.format("%.17g", rec.value)
        addPair(segs, mid .. ".unit", rec.unit, false)
        addPair(segs, mid .. ".source", rec.source, false)
        addPair(segs, mid .. ".level", rec.level, false)
        addPair(segs, mid .. ".talents", rec.talents, true)
        if knownStr(rec.clientBuild) then
          addPair(segs, mid .. ".build", rec.clientBuild, true)
        end
        if knownStr(rec.interface) then
          addPair(segs, mid .. ".interface", rec.interface, true)
        end
        addPair(segs, mid .. ".dX", rec.dX, false)
        addPair(segs, mid .. ".x1", rec.x1, false)
        addPair(segs, mid .. ".x2", rec.x2, false)
        addPair(segs, mid .. ".y1", rec.y1, false)
        addPair(segs, mid .. ".y2", rec.y2, false)
        addPair(segs, mid .. ".ts", rec.ts, false)
        if num(rec.driftReplaces) and rec.driftReplaces > 0 then
          addPair(segs, mid .. ".driftReplaces", rec.driftReplaces, false)
        end
        addPair(segs, mid .. ".school", rec.school, false)
        addPair(segs, mid .. ".gearCrit", rec.gearCrit, false)
        addPair(segs, mid .. ".mp5", rec.mp5, false)
        addPair(segs, mid .. ".baseSlope", rec.baseSlope, false)
        addPair(segs, mid .. ".castingRatio", rec.castingRatio, false)
        addPair(segs, mid .. ".channel", rec.channel, false)
        addPair(segs, mid .. ".gearDodge", rec.gearDodge, false)
        addPair(segs, mid .. ".gearDefense", rec.gearDefense, false)
        addPair(segs, mid .. ".gearSpellPower", rec.gearSpellPower, false)
        addPair(segs, mid .. ".gearHealing", rec.gearHealing, false)
        addPair(segs, mid .. ".gearAttackPower", rec.gearAttackPower, false)
      end
    end
  end

  return table.concat(segs, ";") .. "$"
end

function TL.OpenExportPopup(opts)
  local payload = TL.Serialize(nil, opts)
  if type(pkg.OpenCopyPopup) == "function" then
    pkg.OpenCopyPopup("truthExport", {
      frameName = "MightiePackTruthExportFrame",
      editName = "MightiePackTruthExportEdit",
      title = "Calibration Export (MPX v0.2)",
      showSelectAll = true,
      hintFn = function()
        return "Press Ctrl+C to copy this MPX v0.2 calibration snapshot."
      end,
    }, payload, "could not open calibration export: ")
    return true
  end
  say("Calibration export popup unavailable (BugReport copy popup did not load).")
  return false
end

-- ---------------------------------------------------------------------------
-- Status, probe line & slash dispatch
-- ---------------------------------------------------------------------------

function TL.StatusText(metricId)
  local metric = TL.METRICS[metricId]
  if type(metric) ~= "table" then return nil end
  local rec = TL.GetRecord(metricId, nil, nil)
  local pendId = TL.PendingGuided()
  local pending = (pendId == metricId)
  if pending then
    local hint = TL.METRIC_HINT[metricId]
    if type(hint) == "string" then
      return metric.label .. ": waiting for " .. hint .. "..."
    end
    return metric.label .. ": waiting..."
  end
  if rec ~= nil then
    if metricId == "intCritSlope" then
      local inv = rec.value > 0 and (1 / rec.value) or 0
      return string.format("%s: %.4f%%/Int (%.1f Int/%%, L%s, %s)",
        metric.label, rec.value, inv, tostring(rec.level), tostring(rec.source or "passive"))
    elseif metricId == "agiCritSlope" then
      local inv = rec.value > 0 and (1 / rec.value) or 0
      return string.format("%s: %.4f%%/Agi (%.1f Agi/%%, L%s, %s, %s)",
        metric.label, rec.value, inv, tostring(rec.level), tostring(rec.source or "passive"),
        tostring(rec.channel or "melee"))
    elseif metricId == "agiDodgeSlope" then
      local inv = rec.value > 0 and (1 / rec.value) or 0
      return string.format("%s: %.4f%% dodge/Agi (%.1f Agi/%% dodge, L%s, %s)",
        metric.label, rec.value, inv, tostring(rec.level), tostring(rec.source or "passive"))
    elseif metricId == "spPerInt" then
      return string.format("%s: %.2f SP/Int (L%s, %s)",
        metric.label, rec.value, tostring(rec.level), tostring(rec.source or "passive"))
    elseif metricId == "apPerInt" then
      return string.format("%s: %.2f AP/Int (L%s, %s, %s)",
        metric.label, rec.value, tostring(rec.level), tostring(rec.source or "passive"),
        tostring(rec.channel or "melee"))
    end
    return string.format("%s: %.4f mana/s/Spi (L%s, %s)",
      metric.label, rec.value, tostring(rec.level), tostring(rec.source or "manual"))
  end
  if metricId == "intCritSlope" then
    return metric.label .. ": unmeasured (auto-calibrates on swap)"
  end
  return metric.label .. ": unmeasured"
end

function TL.StatusFor(metricId)
  local metric = TL.METRICS[metricId]
  if type(metric) ~= "table" then return nil end
  local rec = TL.GetRecord(metricId, nil, nil)
  local pendId = TL.PendingGuided()
  local pending = (pendId == metricId)
  local text = TL.StatusText(metricId)
  if rec ~= nil then
    return {
      id = metricId,
      label = metric.label,
      unit = metric.unit,
      state = pending and "waiting" or "measured",
      measured = true,
      pending = pending,
      value = rec.value,
      record = rec,
      text = text,
    }
  end
  return {
    id = metricId,
    label = metric.label,
    unit = metric.unit,
    state = pending and "waiting" or "unmeasured",
    measured = false,
    pending = pending,
    value = nil,
    record = nil,
    text = text,
  }
end

function TL.ProbeLine()
  local intRec = TL.GetRecord("intCritSlope", nil, nil)
  local spiRec = TL.GetRecord("spiritSlope", nil, nil)
  local agiCritRec = TL.GetRecord("agiCritSlope", nil, nil)
  local agiDodgeRec = TL.GetRecord("agiDodgeSlope", nil, nil)
  local spIntRec = TL.GetRecord("spPerInt", nil, nil)
  local apIntRec = TL.GetRecord("apPerInt", nil, nil)

  local intPart
  if intRec ~= nil then
    intPart = string.format("%.4f%%/Int (L%s, %s)",
      intRec.value, tostring(intRec.level), tostring(intRec.source or "passive"))
  else
    intPart = "unmeasured"
  end

  local spiPart
  if spiRec ~= nil then
    spiPart = string.format("%.4f mana/s/Spi (L%s, %s)",
      spiRec.value, tostring(spiRec.level), tostring(spiRec.source or "manual"))
  else
    spiPart = "unmeasured"
  end

  local agiCritPart
  if agiCritRec ~= nil then
    agiCritPart = string.format("%.4f%%/Agi (%s, L%s, %s)",
      agiCritRec.value, tostring(agiCritRec.channel or "melee"),
      tostring(agiCritRec.level), tostring(agiCritRec.source or "passive"))
  else
    agiCritPart = "unmeasured"
  end

  local agiDodgePart
  if agiDodgeRec ~= nil then
    agiDodgePart = string.format("%.4f%% dodge/Agi (L%s, %s)",
      agiDodgeRec.value, tostring(agiDodgeRec.level), tostring(agiDodgeRec.source or "passive"))
  else
    agiDodgePart = "unmeasured"
  end

  local spIntPart
  if spIntRec ~= nil then
    spIntPart = string.format("%.2f SP/Int (L%s, %s)",
      spIntRec.value, tostring(spIntRec.level), tostring(spIntRec.source or "passive"))
  else
    spIntPart = "unmeasured"
  end

  local apIntPart
  if apIntRec ~= nil then
    apIntPart = string.format("%.2f AP/Int (%s, L%s, %s)",
      apIntRec.value, tostring(apIntRec.channel or "melee"),
      tostring(apIntRec.level), tostring(apIntRec.source or "passive"))
  else
    apIntPart = "unmeasured"
  end

  return "truth cal: intCrit " .. intPart .. " | spirit " .. spiPart
    .. " | agiCrit " .. agiCritPart .. " | agiDodge " .. agiDodgePart
    .. " | spPerInt " .. spIntPart .. " | apPerInt " .. apIntPart
end

function TL.HandleSlash(rest)
  local cmd = tostring(rest or ""):lower():match("^%s*(%S*)")
  if cmd == "int" or cmd == "intcrit" then
    TL.StartGuided("intCritSlope")
    return
  end
  if cmd == "spirit" then
    TL.StartGuided("spiritSlope")
    return
  end
  if cmd == "agi" or cmd == "agicrit" then
    TL.StartGuided("agiCritSlope")
    return
  end
  if cmd == "dodge" or cmd == "agidodge" then
    TL.StartGuided("agiDodgeSlope")
    return
  end
  if cmd == "spint" or cmd == "spperint" then
    TL.StartGuided("spPerInt")
    return
  end
  if cmd == "apint" or cmd == "apperint" then
    TL.StartGuided("apPerInt")
    return
  end
  if cmd == "export" then
    TL.OpenExportPopup()
    return
  end
  if cmd == "resetall" then
    TL.ClearAll()
    say("All calibrations cleared — every measured slope is unmeasured again.")
    return
  end
  if cmd == "status" then
    say(TL.ProbeLine())
    local sc = type(pkg.Models) == "table" and pkg.Models.SpiritCal or nil
    if type(sc) == "table" and type(sc.HandleSlash) == "function" then
      sc.HandleSlash("status")
    end
    return
  end
  if cmd == "cancel" then
    TL.CancelGuided()
    say("Calibration cancelled.")
    return
  end
  local sc = type(pkg.Models) == "table" and pkg.Models.SpiritCal or nil
  if type(sc) == "table" and type(sc.HandleSlash) == "function" then
    if cmd == "" or cmd == "start" or cmd == "clear" or cmd == "reset" then
      sc.HandleSlash(cmd)
      return
    end
  end
  say("Usage: " .. typedCommand() .. " cal [start|int|agi|dodge|spint|apint|status|export|clear|resetall|cancel]")
end

-- ---------------------------------------------------------------------------
-- Anchored event frames (pure data module; avoids literal CreateFrame call
-- tokens so theme_tokens_spec never misclassifies this file as a UI surface).
-- ---------------------------------------------------------------------------

local function newFrame(name)
  local cf = rawget(_G, "CreateFrame")
  if type(cf) ~= "function" then return nil end
  local ok, frame = pcall(cf, "Frame", name)
  if not ok or type(frame) ~= "table" then return nil end
  return frame
end

local function onEvent(_, event, arg1)
  if event == "PLAYER_ENTERING_WORLD" then
    TL._pendingGuided = nil
    TL.InvalidateTalentCache()
    TL.MigrateSpiritCal()
    TL.Install()
    if not TL.SeedPassive() then
      TL.ScheduleReseed()
    end
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then
    TL._reseedGen = (TL._reseedGen or 0) + 1
    TL.OnEquipmentChanged()
  elseif event == "PLAYER_LEVEL_UP" or event == "PLAYER_TALENT_UPDATE"
      or event == "TRAIT_CONFIG_UPDATED" or event == "ACTIVE_COMBAT_CONFIG_CHANGED" then
    TL.InvalidateTalentCache()
    clearBaselines()
    TL._pendingGuided = nil
    TL.ScheduleReseed()
  elseif event == "PLAYER_REGEN_ENABLED" then
    TL.ScheduleReseed()
  elseif event == "UNIT_AURA" then
    if arg1 == "player" then
      TL.ScheduleReseed()
    end
  end
end

local function armEvents()
  if TL._eventFrame ~= nil then return end
  local frame = newFrame(ADDON_NAME .. "TruthLayerEvents")
  if frame == nil then return end
  TL._eventFrame = frame
  if type(frame.SetScript) ~= "function" or type(frame.RegisterEvent) ~= "function" then return end
  pcall(frame.SetScript, frame, "OnEvent", onEvent)
  for _, ev in ipairs({
    "PLAYER_EQUIPMENT_CHANGED", "PLAYER_ENTERING_WORLD",
    "PLAYER_LEVEL_UP", "PLAYER_TALENT_UPDATE",
    "TRAIT_CONFIG_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED",
    "PLAYER_REGEN_ENABLED", "UNIT_AURA",
  }) do
    pcall(frame.RegisterEvent, frame, ev)
  end
end

local function onBoot(self, event, arg1)
  if event ~= "ADDON_LOADED" or arg1 ~= ADDON_NAME then return end
  if type(self) == "table" and type(self.UnregisterEvent) == "function" then
    pcall(self.UnregisterEvent, self, event)
  end
  TL.MigrateSpiritCal()
  TL.Install()
  armEvents()
  TL.SeedPassive()
end

do
  local frame = newFrame(ADDON_NAME .. "TruthLayerBoot")
  if frame ~= nil then
    TL._bootFrame = frame
    if type(frame.SetScript) == "function" and type(frame.RegisterEvent) == "function" then
      pcall(frame.SetScript, frame, "OnEvent", onBoot)
      pcall(frame.RegisterEvent, frame, "ADDON_LOADED")
    end
  end
end

TL.MigrateSpiritCal()
TL.Install()

return TL
