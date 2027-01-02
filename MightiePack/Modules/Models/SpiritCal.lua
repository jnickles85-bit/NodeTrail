local addonName, pkg = ...

local ADDON_NAME = (type(addonName) == "string" and addonName ~= "") and addonName or "MightiePack"

local SC = {}

SC.MIN_DELTA_SPIRIT = 5
SC.MAX_SLOPE = 2.0
SC.MAX_BASELINES = 4
SC.RESEED_DEBOUNCE = 0.5
-- Refresh policy (owner ruling, Dec 22 2026): a fresh qualifying pair whose
-- casting slope disagrees with the stored record by more than this replaces
-- the record. Two honest measurements of the same build agree well inside
-- it; a bigger gap means the measured world moved.
SC.DRIFT_TOLERANCE = 0.01

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.Models.SpiritCal = SC
end

-- ---------------------------------------------------------------------------
-- Defensive helpers (Lua 5.1). Every WoW global is reached through rawget so
-- nothing here can write a global or trip a missing-API crash.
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
  if type(pkg) == "table" and type(pkg.Print) == "function" then
    pcall(pkg.Print, tostring(msg))
    return
  end
  local f = rawget(_G, "print")
  if type(f) == "function" then f(tostring(msg)) end
end

--- The slash command to tell the player to type. `/mp` unless the pack had to
--- give that token up (audit T-R17), in which case it is the alias it kept:
--- advice naming a command the pack no longer answers is not advice.
--- pkg.SlashShort, not pkg.SlashCommand: the latter prefers `/mpack`, and a
--- prompt that used to say `/mp` should keep saying `/mp` while `/mp` is ours.
local function typedCommand()
  if type(pkg) == "table" and type(pkg.SlashShort) == "string" then
    return pkg.SlashShort
  end
  return "/mp"
end

local function liveLevel()
  local f = rawget(_G, "UnitLevel")
  if type(f) ~= "function" then return nil end
  local ok, l = pcall(f, "player")
  if ok and not safeIsSecret(l) and num(l) then return l end
  return nil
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

-- ---------------------------------------------------------------------------
-- Pure slope maths. No client calls, no globals: two snapshots in, one slope out.
-- ---------------------------------------------------------------------------

function SC.ComputeSlope(p1, p2)
  if type(p1) ~= "table" or type(p2) ~= "table" then
    return nil, "sample is not a table"
  end
  if not num(p1.spirit) or not num(p1.casting) or not num(p1.level) then
    return nil, "first sample is missing Spirit, casting regen or level"
  end
  if not num(p2.spirit) or not num(p2.casting) or not num(p2.level) then
    return nil, "second sample is missing Spirit, casting regen or level"
  end
  if p1.level ~= p2.level then return nil, "level changed between samples" end
  if p1.talents ~= p2.talents then return nil, "talents changed between samples" end
  if p1.auraHash ~= p2.auraHash then return nil, "buffs changed between samples" end
  if p1.gearComplete == false or p2.gearComplete == false then
    return nil, "gear stats incomplete — could not verify MP5"
  end
  local m1 = num(p1.mp5) and p1.mp5 or 0
  local m2 = num(p2.mp5) and p2.mp5 or 0
  if m1 ~= m2 then
    return nil, "MP5 changed between samples — use a Spirit piece with no MP5"
  end

  local dSpirit = p2.spirit - p1.spirit
  if math.abs(dSpirit) < SC.MIN_DELTA_SPIRIT then
    return nil, "Spirit delta too small (need at least 5 Spirit)"
  end

  local dCast = p2.casting - p1.casting
  local slope = dCast / dSpirit
  if slope < 0 and slope > -1e-4 then slope = 0 end
  if not num(slope) or slope < 0 or slope > SC.MAX_SLOPE then
    return nil, "measured slope out of plausible range"
  end
  return slope, nil
end

-- ---------------------------------------------------------------------------
-- Live readers (out of combat, pcall'd, secret-screened)
-- ---------------------------------------------------------------------------

SC._cachedTalents = nil

function SC.InvalidateTalentCache()
  SC._cachedTalents = nil
end

function SC.ReadTalentFingerprint(fresh)
  if not fresh and type(SC._cachedTalents) == "string" then
    return SC._cachedTalents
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
    SC._cachedTalents = fp
    return fp
  end
  return "none"
end

function SC.ReadAuraHash()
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

function SC.ReadPoint()
  if inCombat() then return nil, "in combat" end

  local spirit, intellect, base, casting = nil, nil, nil, nil
  local classToken, secretClass = liveClass()
  if secretClass then return nil, "class is secret" end

  local UnitStat = rawget(_G, "UnitStat")
  if type(UnitStat) == "function" then
    local okInt, _, effInt = pcall(UnitStat, "player", 4)
    if okInt then
      if safeIsSecret(effInt) then return nil, "intellect is secret" end
      if num(effInt) then intellect = effInt end
    end
    local ok, _, eff = pcall(UnitStat, "player", 5)
    if ok and not safeIsSecret(eff) and num(eff) then spirit = eff end
  end

  local GetManaRegen = rawget(_G, "GetManaRegen")
  if type(GetManaRegen) == "function" then
    local ok, b, c = pcall(GetManaRegen)
    if ok then
      if not safeIsSecret(b) and num(b) then base = b end
      if not safeIsSecret(c) and num(c) then casting = c end
    end
  end

  local level = liveLevel()
  if spirit == nil or casting == nil or level == nil then
    return nil, "could not read Spirit, casting regen or level"
  end

  local mp5, gearComplete, gearIncompleteWhy = 0, false, nil
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) == "table" and type(ca._totals) == "function" then
    -- Force a fresh read so PLAYER_EQUIPMENT_CHANGED ordering cannot hand back
    -- a pre-swap cached totals table.
    ca._totalsCache = nil
    SC._inReadPoint = true
    local ok, t = pcall(ca._totals)
    SC._inReadPoint = false
    if ok and type(t) == "table" and not safeIsSecret(t) and t.secret ~= true then
      mp5 = (type(t.gearStats) == "table" and num(t.gearStats.MP5)) and t.gearStats.MP5 or 0
      gearComplete = (t.gearComplete ~= false)
      if t.gearComplete == false and type(t.gearIncompleteWhy) == "string"
        and t.gearIncompleteWhy ~= "" then
        gearIncompleteWhy = t.gearIncompleteWhy
      end
    end
  elseif rawget(_G, "Verdict") == nil then
    mp5, gearComplete = 0, true
  end

  return {
    class = classToken,
    spirit = spirit,
    intellect = intellect,
    base = base,
    casting = casting,
    level = level,
    talents = SC.ReadTalentFingerprint(),
    auraHash = SC.ReadAuraHash(),
    mp5 = mp5,
    gearComplete = gearComplete,
    gearIncompleteWhy = gearIncompleteWhy,
  }
end

-- ---------------------------------------------------------------------------
-- Persistence: ChestAdvisorDB.spiritCal (SavedVariablesPerCharacter).
-- NodeTrailDB is never touched.
-- ---------------------------------------------------------------------------

local function db()
  local d = rawget(_G, "ChestAdvisorDB")
  if type(d) == "table" then return d end
  -- Audit O7 follow-up: same repair as Modules.lua's guard and OffSpec's
  -- accessor — a corrupt store is kept under `_corrupt`, one line said, and
  -- replaced with the vendored seed's shape. Reachable with Touchstone inert.
  local repaired = (d ~= nil) and { _corrupt = d, role = {} } or { role = {} }
  rawset(_G, "ChestAdvisorDB", repaired)
  if d ~= nil and type(pkg) == "table" and type(pkg.Print) == "function" then
    pkg.Print("ChestAdvisorDB was not a table; the old value was kept under "
      .. "ChestAdvisorDB._corrupt and the store was reset.")
  end
  return repaired
end

local function buildCalMeta(p1, p2, source)
  local rawDSpirit = p2.spirit - p1.spirit
  local baseSlope = nil
  if num(p1.base) and num(p2.base) and rawDSpirit ~= 0 then
    local bs = (p2.base - p1.base) / rawDSpirit
    if bs < 0 and bs > -1e-4 then bs = 0 end
    if num(bs) then baseSlope = bs end
  end
  local castingRatio = nil
  if num(p2.base) and p2.base > 0 and num(p2.casting) then
    local r = p2.casting / p2.base
    if num(r) then castingRatio = r end
  end
  local dInt = nil
  if num(p1.intellect) and num(p2.intellect) then
    dInt = p2.intellect - p1.intellect
  end
  return {
    level = p2.level,
    talents = p2.talents,
    dSpirit = math.abs(rawDSpirit),
    source = source,
    class = p2.class or p1.class,
    intellect = p2.intellect,
    dInt = dInt,
    baseSlope = baseSlope,
    castingRatio = castingRatio,
    spirit = p2.spirit,
    base = p2.base,
    casting = p2.casting,
    mp5 = num(p2.mp5) and p2.mp5 or 0,
  }
end

local function truthLayer()
  if type(pkg) == "table" and type(pkg.Models) == "table" and type(pkg.Models.TruthLayer) == "table" then
    return pkg.Models.TruthLayer
  end
  return nil
end

local function inAnyReadPoint()
  if SC._inReadPoint then return true end
  local tl = truthLayer()
  if tl ~= nil and tl._inReadPoint then return true end
  return false
end

function SC.Store(slope, meta)
  if not num(slope) or slope < 0 or slope > SC.MAX_SLOPE then return false end
  meta = type(meta) == "table" and meta or {}
  if not num(meta.level) or safeIsSecret(meta.talents) or type(meta.talents) ~= "string" or meta.talents == "" or meta.talents == "none" then
    return false
  end
  local d = db()
  d.spiritCal = {
    slope = slope,
    level = meta.level,
    talents = meta.talents,
    dSpirit = num(meta.dSpirit) and meta.dSpirit or nil,
    source = meta.source or "manual",
    class = (type(meta.class) == "string" and meta.class ~= "") and meta.class or nil,
    intellect = num(meta.intellect) and meta.intellect or nil,
    dInt = num(meta.dInt) and meta.dInt or nil,
    baseSlope = num(meta.baseSlope) and meta.baseSlope or nil,
    castingRatio = num(meta.castingRatio) and meta.castingRatio or nil,
    spirit = num(meta.spirit) and meta.spirit or nil,
    base = num(meta.base) and meta.base or nil,
    casting = num(meta.casting) and meta.casting or nil,
    mp5 = num(meta.mp5) and meta.mp5 or nil,
  }
  if not meta._fromTruthLayer then
    local tl = truthLayer()
    if tl ~= nil and type(tl.StoreMetric) == "function" then
      pcall(tl.StoreMetric, "spiritSlope", slope, {
        level = meta.level,
        talents = meta.talents,
        dX = num(meta.dSpirit) and meta.dSpirit or nil,
        x2 = num(meta.spirit) and meta.spirit or nil,
        y2 = num(meta.casting) and meta.casting or nil,
        source = meta.source or "manual",
        class = (type(meta.class) == "string" and meta.class ~= "") and meta.class or nil,
        intellect = num(meta.intellect) and meta.intellect or nil,
        dInt = num(meta.dInt) and meta.dInt or nil,
        baseSlope = num(meta.baseSlope) and meta.baseSlope or nil,
        castingRatio = num(meta.castingRatio) and meta.castingRatio or nil,
        spirit = num(meta.spirit) and meta.spirit or nil,
        base = num(meta.base) and meta.base or nil,
        casting = num(meta.casting) and meta.casting or nil,
        mp5 = num(meta.mp5) and meta.mp5 or nil,
        guards = num(meta.mp5) and { MP5 = meta.mp5 } or nil,
        _fromSpiritCal = true,
      })
    end
  end
  return true
end

local function clearBaselines()
  SC._baselines = {}
  SC._baselineOrder = {}
  SC._baselineLevel = nil
  SC._baselineTalents = nil
  SC._lastPassive = nil
end

function SC.Clear(fromTruthLayer)
  local d = rawget(_G, "ChestAdvisorDB")
  if type(d) == "table" then d.spiritCal = nil end
  SC._pendingManual = nil
  SC._reseedGen = (SC._reseedGen or 0) + 1
  clearBaselines()
  if not fromTruthLayer then
    local tl = truthLayer()
    if tl ~= nil and type(tl.ClearMetric) == "function" then
      pcall(tl.ClearMetric, "spiritSlope", true)
    end
  end
  SC.InvalidateJudgements()
end

function SC.GetRecord(level, talents)
  local d = rawget(_G, "ChestAdvisorDB")
  local rec = (type(d) == "table") and d.spiritCal or nil
  if type(rec) ~= "table" then
    local tl = truthLayer()
    if tl ~= nil and type(tl.GetRecord) == "function" then
      local ok, trec = pcall(tl.GetRecord, "spiritSlope", level, talents)
      if ok and type(trec) == "table" and num(trec.value)
        and trec.value >= 0 and trec.value <= SC.MAX_SLOPE then
        return {
          slope = trec.value,
          level = trec.level,
          talents = trec.talents,
          dSpirit = trec.dX,
          source = trec.source,
          class = trec.class,
          intellect = trec.intellect,
          dInt = trec.dInt,
          baseSlope = trec.baseSlope,
          castingRatio = trec.castingRatio,
          spirit = trec.spirit or trec.x2,
          base = trec.base,
          casting = trec.casting or trec.y2,
          mp5 = trec.mp5,
        }
      end
    end
    return nil
  end
  if not num(rec.slope) or rec.slope < 0 or rec.slope > SC.MAX_SLOPE then return nil end
  if level == nil then level = liveLevel() end
  if talents == nil then talents = SC.ReadTalentFingerprint() end
  if rec.level ~= level or rec.talents ~= talents then return nil end
  return rec
end

function SC.GetSlope(level, talents)
  local rec = SC.GetRecord(level, talents)
  if rec == nil then return nil end
  return rec.slope
end

function SC.InvalidateJudgements()
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) == "table" then
    if type(ca._invalidateJudgements) == "function" then
      pcall(ca._invalidateJudgements, "SPIRIT_CAL")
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

-- ---------------------------------------------------------------------------
-- Zero-vendored-edit injection: wrap ChestAdvisor._totals so every judging read
-- carries a MEASURED spiritSlopeCasting instead of an invented one.
-- ---------------------------------------------------------------------------

-- Pure slope decorator (zero side effects, no ScheduleReseed). Safe to run on
-- fresh totals tables as well as from the ChestAdvisor._totals wrapper.
function SC.ApplySlope(value)
  if type(value) ~= "table" or safeIsSecret(value) or value.secret == true then
    return value
  end
  if value.spiritSlopeCasting == nil and value.spiritSlope == nil then
    local slope = SC.GetSlope(value.level, SC.ReadTalentFingerprint())
    if num(slope) then
      value.spiritSlopeCasting = slope
      value.spiritSlope = slope
    end
  end
  return value
end

function SC.Install(ca)
  ca = ca or rawget(_G, "ChestAdvisor")
  if type(ca) ~= "table" or type(ca._totals) ~= "function" then return false end
  if ca._mpSpiritCalInstalled then return true end

  if type(ca._freshTotalsDecorators) ~= "table" then
    ca._freshTotalsDecorators = {}
  end
  ca._freshTotalsDecorators[#ca._freshTotalsDecorators + 1] = SC.ApplySlope

  local origTotals = ca._totals
  ca._totals = function(...)
    local value, why = origTotals(...)
    if type(value) == "table" and value.secret ~= true then
      SC.ApplySlope(value)
      local slope = value.spiritSlopeCasting or value.spiritSlope
      if not num(slope) and not inAnyReadPoint() and not inCombat()
        and value.gearComplete ~= false
        and next(SC._baselines) == nil then
        SC.ScheduleReseed()
      end
    end
    return value, why
  end

  ca._mpSpiritCalInstalled = true
  return true
end

-- ---------------------------------------------------------------------------
-- Guided calibration + clean passive capture
-- ---------------------------------------------------------------------------

SC._pendingManual = nil
SC._lastPassive = nil
SC._baselines = {}
SC._baselineOrder = {}
SC._baselineLevel = nil
SC._baselineTalents = nil
SC._reseedGen = 0
SC._inReadPoint = false
SC._bootFrame = nil
SC._eventFrame = nil

local function isCleanBaseline(p)
  return type(p) == "table"
    and p.gearComplete ~= false
    and num(p.spirit)
    and num(p.casting)
    and num(p.level)
end

local function recordBaseline(p)
  if not isCleanBaseline(p) then return false end
  -- Baselines keep collecting while a record stands: the refresh policy
  -- pairs fresh swaps against them to detect drift (OnEquipmentChanged).
  if SC._baselineLevel ~= p.level or SC._baselineTalents ~= p.talents then
    clearBaselines()
    SC._baselineLevel = p.level
    SC._baselineTalents = p.talents
  end
  local key = tostring(p.auraHash or "")
  local order = SC._baselineOrder
  for i = #order, 1, -1 do
    if order[i] == key then
      table.remove(order, i)
      break
    end
  end
  order[#order + 1] = key
  SC._baselines[key] = p
  local maxN = num(SC.MAX_BASELINES) and SC.MAX_BASELINES >= 1 and SC.MAX_BASELINES or 4
  while #order > maxN do
    local oldest = table.remove(order, 1)
    if oldest ~= nil then SC._baselines[oldest] = nil end
  end
  SC._lastPassive = p
  return true
end

function SC.SeedPassive()
  if inCombat() then return false end
  local p = SC.ReadPoint()
  if not isCleanBaseline(p) then return false end
  return recordBaseline(p)
end

function SC.ScheduleReseed(delay)
  if inAnyReadPoint() or inCombat() then return false end
  if SC.GetSlope(nil, nil) ~= nil then return false end
  SC._reseedGen = (SC._reseedGen or 0) + 1
  local myGen = SC._reseedGen
  local function run()
    if myGen ~= SC._reseedGen then return end
    SC.SeedPassive()
  end
  local timer = rawget(_G, "C_Timer")
  if type(timer) == "table" and type(timer.After) == "function" then
    pcall(timer.After, num(delay) and delay or SC.RESEED_DEBOUNCE, run)
  else
    run()
  end
  return true
end

function SC.StartManual()
  if inCombat() then
    say("Spirit calibration cannot start in combat.")
    return false
  end
  local p1, why = SC.ReadPoint()
  if p1 == nil then
    say("Spirit calibration refused: " .. tostring(why))
    return false
  end
  SC._pendingManual = p1
  say(string.format("Spirit calibration point 1: L%d, Spirit %d, casting %.4f mana/s.",
    p1.level, p1.spirit, p1.casting))
  say("Unequip (or swap) one +Spirit piece with NO MP5 for 1 second — calibration completes automatically (or type "
    .. typedCommand() .. " cal cancel).")
  local tl = truthLayer()
  if tl ~= nil and type(tl.NotifyChange) == "function" then
    pcall(tl.NotifyChange, "guidedStart", "spiritSlope")
  end
  return true
end

function SC.OnEquipmentChanged()
  if inCombat() then return false end
  local p2 = SC.ReadPoint()
  if p2 == nil then return false end

  local pending = SC._pendingManual
  if pending ~= nil then
    if p2.spirit == pending.spirit then return false end
    local slope, why = SC.ComputeSlope(pending, p2)
    if slope ~= nil then
      local saved = SC.Store(slope, buildCalMeta(pending, p2, "manual"))
      if saved then
        SC._pendingManual = nil
        clearBaselines()
        SC.InvalidateJudgements()
        say(string.format("Spirit calibration saved: %.4f mana/s per Spirit at L%d (you can re-equip your item now).",
          slope, p2.level))
        return true
      end
      return false
    end
    say("Spirit calibration: that swap could not be used — " .. tostring(why)
      .. ". Still waiting (or " .. typedCommand() .. " cal cancel).")
    return false
  end

  if not isCleanBaseline(p2) then return false end

  -- Refresh policy (owner ruling, Dec 22 2026): a stored record describes
  -- the MP5 it was measured under, and MP5 identity is a guard condition of
  -- the measurement itself — so when the player's current MP5 no longer
  -- matches the record's, the record is stale. Clear it and measure again
  -- under current conditions; the slot refills through the passive path
  -- below. A legacy record with no MP5 stored reopens the same way, once.
  local rec = SC.GetRecord(p2.level, p2.talents)
  if rec ~= nil then
    local liveMp5 = num(p2.mp5) and p2.mp5 or 0
    local storedMp5 = rec.mp5
    if not num(storedMp5) or storedMp5 ~= liveMp5 then
      local d = db()
      d.spiritCal = nil
      rec = nil
      local tl = truthLayer()
      if tl ~= nil and type(tl.ClearMetric) == "function" then
        pcall(tl.ClearMetric, "spiritSlope", true)
      end
      SC.InvalidateJudgements()
      say(string.format("Spirit calibration reopened: MP5 changed (%s -> %d); measuring again.",
        num(storedMp5) and tostring(math.floor(storedMp5 + 0.5)) or "unknown",
        math.floor(liveMp5 + 0.5)))
    end
  end

  local key = tostring(p2.auraHash or "")
  local basePt = SC._baselines[key]
  if basePt == nil and type(SC._lastPassive) == "table" and tostring(SC._lastPassive.auraHash or "") == key then
    basePt = SC._lastPassive
  end
  if basePt ~= nil then
    local slope = SC.ComputeSlope(basePt, p2)
    if slope ~= nil then
      -- First fill (no record standing) always stores. With a record
      -- standing, only a material drift replaces it: two honest
      -- measurements of the same build agree within DRIFT_TOLERANCE, so a
      -- bigger gap means the world the record describes has moved — new
      -- gear state, or a mistimed first capture — and the fresh pair wins.
      if rec == nil or math.abs(slope - rec.slope) > SC.DRIFT_TOLERANCE then
        local saved = SC.Store(slope, buildCalMeta(basePt, p2, "passive"))
        if saved then
          clearBaselines()
          SC.InvalidateJudgements()
          say(string.format("Spirit casting regen calibrated automatically: %.4f mana/s per Spirit at L%d.",
            slope, p2.level))
          return true
        end
      end
    end
  end

  recordBaseline(p2)
  return false
end

local function signedInt(n)
  local i = math.floor(n + (n >= 0 and 0.5 or -0.5))
  if i == 0 then return "0" end
  return string.format("%+d", i)
end

local function formatRecordTelemetry(rec)
  local parts = {}
  if type(rec.class) == "string" and rec.class ~= "" then
    parts[#parts + 1] = rec.class
  end
  if num(rec.intellect) then
    parts[#parts + 1] = string.format("Int %d", math.floor(rec.intellect + 0.5))
  end
  if num(rec.dInt) then
    parts[#parts + 1] = "dInt " .. signedInt(rec.dInt)
  end
  if num(rec.spirit) then
    parts[#parts + 1] = string.format("Spi %d", math.floor(rec.spirit + 0.5))
  end
  if num(rec.dSpirit) then
    parts[#parts + 1] = string.format("dSpi %d", math.floor(rec.dSpirit + 0.5))
  end
  if num(rec.base) then
    parts[#parts + 1] = string.format("base %.2f", rec.base)
  end
  if num(rec.casting) then
    parts[#parts + 1] = string.format("cast %.2f", rec.casting)
  end
  if num(rec.baseSlope) then
    parts[#parts + 1] = string.format("bSlope %.4f", rec.baseSlope)
  end
  if num(rec.castingRatio) then
    parts[#parts + 1] = string.format("ratio %.3f", rec.castingRatio)
  end
  if num(rec.mp5) then
    parts[#parts + 1] = string.format("mp5 %d", math.floor(rec.mp5 + 0.5))
  end
  if #parts == 0 then return "" end
  return " [" .. table.concat(parts, " ") .. "]"
end

function SC.ProbeLine()
  local rec = SC.GetRecord(nil, nil)
  if rec == nil then return "spirit cal: unmeasured (type " .. typedCommand() .. " cal to measure)" end
  return string.format("spirit cal: %.4f mana/s per Spirit (L%s, %s)%s",
    rec.slope, tostring(rec.level), tostring(rec.source or "manual"), formatRecordTelemetry(rec))
end

function SC.LiveLine()
  if inCombat() then return "spirit live: unavailable (in combat)" end
  local p, why = SC.ReadPoint()
  if p == nil then
    return "spirit live: unavailable (" .. tostring(why or "unreadable") .. ")"
  end
  local parts = {}
  if type(p.class) == "string" and p.class ~= "" then
    parts[#parts + 1] = p.class
  end
  parts[#parts + 1] = string.format("L%d", math.floor(p.level + 0.5))
  if type(p.talents) == "string" and p.talents ~= "" then
    parts[#parts + 1] = "(" .. p.talents .. ")"
  end
  if num(p.intellect) then
    parts[#parts + 1] = string.format("Int %d", math.floor(p.intellect + 0.5))
  end
  parts[#parts + 1] = string.format("Spi %d", math.floor(p.spirit + 0.5))
  if num(p.base) then
    parts[#parts + 1] = string.format("base %.4f", p.base)
  end
  parts[#parts + 1] = string.format("cast %.4f", p.casting)
  if num(p.base) and p.base > 0 then
    parts[#parts + 1] = string.format("ratio %.3f", p.casting / p.base)
  end
  parts[#parts + 1] = string.format("mp5 %d", num(p.mp5) and math.floor(p.mp5 + 0.5) or 0)
  local gearLine = "gear " .. (p.gearComplete == false and "incomplete" or "ok")
  if p.gearComplete == false and type(p.gearIncompleteWhy) == "string"
    and p.gearIncompleteWhy ~= "" then
    gearLine = gearLine .. " (" .. p.gearIncompleteWhy .. ")"
  end
  parts[#parts + 1] = gearLine
  return "spirit live: " .. table.concat(parts, " ")
end

function SC.HandleSlash(rest)
  local cmd = tostring(rest or ""):lower():match("^%s*(%S*)")
  if cmd == "clear" or cmd == "reset" then
    SC.Clear()
    say("Spirit calibration cleared — Spirit regen is unmeasured again.")
    return
  end
  if cmd == "cancel" then
    SC._pendingManual = nil
    local tl = truthLayer()
    if tl ~= nil and type(tl.NotifyChange) == "function" then
      pcall(tl.NotifyChange, "guidedCancel", "spiritSlope")
    end
    say("Spirit calibration cancelled.")
    return
  end
  if cmd == "status" then
    say(SC.ProbeLine())
    say(SC.LiveLine())
    return
  end
  if cmd == "" or cmd == "start" then
    SC.StartManual()
    return
  end
  say("Usage: " .. typedCommand() .. " cal [start|status|clear|cancel]")
end

-- ---------------------------------------------------------------------------
-- Anchored event frames
-- ---------------------------------------------------------------------------

local function newFrame(name)
  local CreateFrame = rawget(_G, "CreateFrame")
  if type(CreateFrame) ~= "function" then return nil end
  local ok, frame = pcall(CreateFrame, "Frame", name)
  if not ok or type(frame) ~= "table" then return nil end
  return frame
end

local function onEvent(_, event, arg1)
  if event == "PLAYER_ENTERING_WORLD" then
    SC._pendingManual = nil
    SC.InvalidateTalentCache()
    SC.Install()
    if not SC.SeedPassive() then
      SC.ScheduleReseed()
    end
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then
    SC._reseedGen = (SC._reseedGen or 0) + 1
    SC.OnEquipmentChanged()
  elseif event == "PLAYER_LEVEL_UP" or event == "PLAYER_TALENT_UPDATE"
      or event == "TRAIT_CONFIG_UPDATED" or event == "ACTIVE_COMBAT_CONFIG_CHANGED" then
    SC.InvalidateTalentCache()
    clearBaselines()
    SC._pendingManual = nil
    SC.ScheduleReseed()
  elseif event == "PLAYER_REGEN_ENABLED" then
    SC.ScheduleReseed()
  elseif event == "UNIT_AURA" then
    if arg1 == "player" then
      SC.ScheduleReseed()
    end
  end
end

local function armEvents()
  if SC._eventFrame ~= nil then return end
  local frame = newFrame(ADDON_NAME .. "SpiritCalEvents")
  if frame == nil then return end
  SC._eventFrame = frame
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
  SC.Install()
  armEvents()
  SC.SeedPassive()
end

do
  local frame = newFrame(ADDON_NAME .. "SpiritCalBoot")
  if frame ~= nil then
    SC._bootFrame = frame
    if type(frame.SetScript) == "function" and type(frame.RegisterEvent) == "function" then
      pcall(frame.SetScript, frame, "OnEvent", onBoot)
      pcall(frame.RegisterEvent, frame, "ADDON_LOADED")
    end
  end
end

SC.Install()

if type(pkg) == "table" then
  pkg.SpiritCalProbeLine = function() return SC.ProbeLine() end
end

return SC