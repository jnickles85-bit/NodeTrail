local addonName, pkg = ...

local ADDON_NAME = (type(addonName) == "string" and addonName ~= "") and addonName or "MightiePack"

local SC = {}

SC.MIN_DELTA_SPIRIT = 5
SC.MAX_SLOPE = 2.0

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.Models.SpiritCal = SC
end

-- ---------------------------------------------------------------------------
-- Defensive helpers (Lua 5.1). Every WoW global is reached through rawget so
-- nothing here can write a global or trip a missing-API crash.
-- ---------------------------------------------------------------------------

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
  if ok and num(l) and not safeIsSecret(l) then return l end
  return nil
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
  local ok, fp = pcall(function()
    local C_ClassTalents = rawget(_G, "C_ClassTalents")
    local C_Traits = rawget(_G, "C_Traits")
    if type(C_ClassTalents) == "table" and type(C_ClassTalents.GetActiveConfigID) == "function"
      and type(C_Traits) == "table" and type(C_Traits.GetConfigInfo) == "function" then
      local configID = C_ClassTalents.GetActiveConfigID()
      if configID ~= nil then
        local info = C_Traits.GetConfigInfo(configID)
        if type(info) == "table" and type(info.treeIDs) == "table" and info.treeIDs[1] ~= nil then
          local treeID = info.treeIDs[1]
          local groupIDs = {}
          if type(C_Traits.GetGroupDisplayInfoByTreeID) == "function" then
            local groupInfos = C_Traits.GetGroupDisplayInfoByTreeID(treeID)
            if type(groupInfos) == "table" then
              local rows = {}
              for _, g in ipairs(groupInfos) do rows[#rows + 1] = g end
              table.sort(rows, function(a, b)
                return (tonumber(a.orderIndex) or 0) < (tonumber(b.orderIndex) or 0)
              end)
              for _, g in ipairs(rows) do
                groupIDs[#groupIDs + 1] = g.groupID or g.id
              end
            end
          end
          if #groupIDs > 0 and type(C_Traits.GetGroupCurrencyInfo) == "function" then
            local groups = C_Traits.GetGroupCurrencyInfo(configID, groupIDs)
            if type(groups) == "table" and #groups > 0 then
              local spentBy = {}
              for _, g in ipairs(groups) do
                if type(g) == "table" and type(g.traitNodeGroupID) == "number"
                  and type(g.currencyInfos) == "table" then
                  local c = g.currencyInfos[1]
                  if type(c) == "table" and num(c.spent) and not safeIsSecret(c.spent) then
                    spentBy[g.traitNodeGroupID] = math.floor(c.spent)
                  end
                end
              end
              local parts = {}
              for _, gid in ipairs(groupIDs) do
                parts[#parts + 1] = tostring(spentBy[gid] or 0)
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
      if type(n) == "number" and n > 0 then
        local parts = {}
        for i = 1, n do
          local _, _, pointsSpent = GetTalentTabInfo(i)
          parts[#parts + 1] = tostring(pointsSpent or 0)
        end
        if #parts > 0 then return table.concat(parts, "/") end
      end
    end
    return "none"
  end)
  if ok and type(fp) == "string" and fp ~= "" then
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

  local spirit, base, casting = nil, nil, nil

  local UnitStat = rawget(_G, "UnitStat")
  if type(UnitStat) == "function" then
    local ok, _, eff = pcall(UnitStat, "player", 5)
    if ok and num(eff) and not safeIsSecret(eff) then spirit = eff end
  end

  local GetManaRegen = rawget(_G, "GetManaRegen")
  if type(GetManaRegen) == "function" then
    local ok, b, c = pcall(GetManaRegen)
    if ok then
      if num(b) and not safeIsSecret(b) then base = b end
      if num(c) and not safeIsSecret(c) then casting = c end
    end
  end

  local level = liveLevel()
  if spirit == nil or casting == nil or level == nil then
    return nil, "could not read Spirit, casting regen or level"
  end

  local mp5, gearComplete = 0, false
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) == "table" and type(ca._totals) == "function" then
    -- Force a fresh read so PLAYER_EQUIPMENT_CHANGED ordering cannot hand back
    -- a pre-swap cached totals table.
    ca._totalsCache = nil
    local ok, t = pcall(ca._totals)
    if ok and type(t) == "table" and not safeIsSecret(t) and t.secret ~= true then
      mp5 = (type(t.gearStats) == "table" and num(t.gearStats.MP5)) and t.gearStats.MP5 or 0
      gearComplete = (t.gearComplete ~= false)
    end
  elseif rawget(_G, "Verdict") == nil then
    mp5, gearComplete = 0, true
  end

  return {
    spirit = spirit,
    base = base,
    casting = casting,
    level = level,
    talents = SC.ReadTalentFingerprint(),
    auraHash = SC.ReadAuraHash(),
    mp5 = mp5,
    gearComplete = gearComplete,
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

function SC.Store(slope, meta)
  if not num(slope) or slope < 0 or slope > SC.MAX_SLOPE then return false end
  meta = type(meta) == "table" and meta or {}
  if not num(meta.level) or type(meta.talents) ~= "string" or meta.talents == "" then
    return false
  end
  local d = db()
  d.spiritCal = {
    slope = slope,
    level = meta.level,
    talents = meta.talents,
    dSpirit = meta.dSpirit,
    source = meta.source or "manual",
  }
  return true
end

function SC.Clear()
  local d = rawget(_G, "ChestAdvisorDB")
  if type(d) == "table" then d.spiritCal = nil end
  SC._pendingManual = nil
  SC._lastPassive = nil
  SC.InvalidateJudgements()
end

function SC.GetRecord(level, talents)
  local d = rawget(_G, "ChestAdvisorDB")
  local rec = (type(d) == "table") and d.spiritCal or nil
  if type(rec) ~= "table" then return nil end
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

function SC.Install(ca)
  ca = ca or rawget(_G, "ChestAdvisor")
  if type(ca) ~= "table" or type(ca._totals) ~= "function" then return false end
  if ca._mpSpiritCalInstalled then return true end

  local origTotals = ca._totals
  ca._totals = function(...)
    local value, why = origTotals(...)
    if type(value) == "table" and value.secret ~= true then
      if value.spiritSlopeCasting == nil and value.spiritSlope == nil then
        local slope = SC.GetSlope(value.level, SC.ReadTalentFingerprint())
        if num(slope) then
          value.spiritSlopeCasting = slope
          value.spiritSlope = slope
        end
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
SC._bootFrame = nil
SC._eventFrame = nil

function SC.SeedPassive()
  if inCombat() then
    SC._lastPassive = nil
    return false
  end
  local p = SC.ReadPoint()
  if p == nil then
    SC._lastPassive = nil
    return false
  end
  if SC.GetSlope(p.level, p.talents) ~= nil then
    SC._lastPassive = nil
    return false
  end
  SC._lastPassive = p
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
      local saved = SC.Store(slope, {
        level = p2.level,
        talents = p2.talents,
        dSpirit = math.abs(p2.spirit - pending.spirit),
        source = "manual",
      })
      if saved then
        SC._pendingManual = nil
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

  if SC.GetSlope(p2.level, p2.talents) ~= nil then return false end

  local last = SC._lastPassive
  if last ~= nil then
    local slope = SC.ComputeSlope(last, p2)
    if slope ~= nil then
      local saved = SC.Store(slope, {
        level = p2.level,
        talents = p2.talents,
        dSpirit = math.abs(p2.spirit - last.spirit),
        source = "passive",
      })
      if saved then
        SC.InvalidateJudgements()
        say(string.format("Spirit casting regen calibrated automatically: %.4f mana/s per Spirit at L%d.",
          slope, p2.level))
        SC._lastPassive = p2
        return true
      end
    end
  end

  SC._lastPassive = p2
  return false
end

function SC.ProbeLine()
  local rec = SC.GetRecord(nil, nil)
  if rec == nil then return "spirit cal: unmeasured (type " .. typedCommand() .. " cal to measure)" end
  return string.format("spirit cal: %.4f mana/s per Spirit (L%s, %s)",
    rec.slope, tostring(rec.level), tostring(rec.source or "manual"))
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
    say("Spirit calibration cancelled.")
    return
  end
  if cmd == "status" then
    say(SC.ProbeLine())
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

local function onEvent(_, event)
  if event == "PLAYER_ENTERING_WORLD" then
    SC._pendingManual = nil
    SC.InvalidateTalentCache()
    SC.Install()
    SC.SeedPassive()
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then
    SC.OnEquipmentChanged()
  elseif event == "PLAYER_LEVEL_UP" or event == "PLAYER_TALENT_UPDATE"
      or event == "TRAIT_CONFIG_UPDATED" or event == "ACTIVE_COMBAT_CONFIG_CHANGED" then
    SC.InvalidateTalentCache()
    SC._lastPassive = nil
    SC._pendingManual = nil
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