-- MightiePack Calm UI — read-only Interface 16001 nameplate/aura diagnostic probe.
-- Checks issecretvalue() strictly before every read, comparison, or tostring().
-- Appends timestamped snapshots to MightiePackDB.calmUIProbe (never overwrites).

local _, pkg = ...
local C = pkg.CalmUI
if type(C) ~= "table" then return end

local P = {}
C.Probe = P

local MAX_SNAPSHOTS = 10

local function isSecret(v)
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function describe(v)
  if isSecret(v) then
    return "SECRET(" .. type(v) .. ")"
  end
  if v == nil then return "nil" end
  local t = type(v)
  if t ~= "number" and t ~= "string" and t ~= "boolean" then
    return "ok(<" .. t .. ">)"
  end
  return "ok(" .. tostring(v) .. ")"
end

local function sortedKeys(tbl)
  local out = {}
  if type(tbl) ~= "table" then return out end
  for k in pairs(tbl) do
    if type(k) == "string" then out[#out + 1] = k end
  end
  table.sort(out)
  return out
end

function P.Run()
  local snap = {
    at = (type(date) == "function" and date("%Y-%m-%dT%H:%M:%S")) or "unknown",
    inCombat = describe(type(pkg.InCombat) == "function" and pkg.InCombat() or false),
    nameplates = {},
  }

  local ii = rawget(_G, "IsInInstance")
  if type(ii) == "function" then
    local ok, inInst, instType = pcall(ii)
    if ok then
      snap.inInstance = describe(inInst)
      snap.instanceType = describe(instType)
    end
  end

  local ig = rawget(_G, "IsInGroup")
  if type(ig) == "function" then
    local ok, v = pcall(ig)
    if ok then snap.inGroup = describe(v) end
  end

  local ue = rawget(_G, "UnitExists")
  if type(ue) == "function" then
    local ok, v = pcall(ue, "pet")
    if ok then snap.hasPet = describe(v) end
  end

  local cu = rawget(_G, "C_CurveUtil")
  snap.curveUtilPresent = describe(type(cu) == "table")
  if type(cu) == "table" then
    snap.curveUtilMethods = sortedKeys(cu)
  end

  local tf = rawget(_G, "TargetFrame")
  if type(tf) == "table" and type(tf.GetAuraContainer) == "function" then
    local ok, ac = pcall(tf.GetAuraContainer, tf)
    if ok and type(ac) == "table" then
      snap.targetAuraContainerPresent = "ok(true)"
      if type(ac.GetLargeAuraSize) == "function" then
        local okL, sz = pcall(ac.GetLargeAuraSize, ac)
        if okL then snap.targetLargeAuraSize = describe(sz) end
      end
    end
  end

  local cnp = rawget(_G, "C_NamePlate")
  if type(cnp) == "table" and type(cnp.GetNamePlates) == "function" then
    local ok, plates = pcall(cnp.GetNamePlates)
    if ok and type(plates) == "table" then
      local limit = math.min(#plates, 4)
      for i = 1, limit do
        local plate = plates[i]
        local uf = type(plate) == "table" and plate.UnitFrame or nil
        local unit = (type(uf) == "table" and (uf.unit or uf.displayedUnit)) or nil
        local row = {
          unit = describe(unit),
          hasHealthContainer = describe(type(uf) == "table" and type(uf.HealthBarsContainer) == "table"),
          hasCastContainer = describe(type(uf) == "table" and type(uf.CastBarsContainer) == "table"),
          hasAurasFrame = describe(type(uf) == "table" and type(uf.AurasFrame) == "table"),
        }
        if type(unit) == "string" and not isSecret(unit) then
          local uts = rawget(_G, "UnitThreatSituation")
          if type(uts) == "function" then
            local okT, tv = pcall(uts, "player", unit)
            row.threat = okT and describe(tv) or "THREW"
          end
          local upt = rawget(_G, "UnitPowerType")
          if type(upt) == "function" then
            local okP, pv = pcall(upt, unit)
            row.powerType = okP and describe(pv) or "THREW"
          end
          local ucl = rawget(_G, "UnitClassification")
          if type(ucl) == "function" then
            local okC, cv = pcall(ucl, unit)
            row.classification = okC and describe(cv) or "THREW"
          end
          local uci = rawget(_G, "UnitCastingInfo")
          if type(uci) == "function" then
            local okCast, cName, _, _, _, _, _, _, notInt = pcall(uci, unit)
            if okCast then
              row.castName = describe(cName)
              row.castNotInterruptible = describe(notInt)
            end
          end
        end
        snap.nameplates[#snap.nameplates + 1] = row
      end
    end
  end

  local db = type(pkg.GetSettings) == "function" and pkg.GetSettings() or nil
  if type(db) == "table" then
    if type(db.calmUIProbe) ~= "table" then db.calmUIProbe = {} end
    db.calmUIProbe[#db.calmUIProbe + 1] = snap
    while #db.calmUIProbe > MAX_SNAPSHOTS do
      table.remove(db.calmUIProbe, 1)
    end
  end

  if type(pkg.Print) == "function" then
    pkg.Print("Calm UI probe saved to MightiePackDB.calmUIProbe (" .. tostring(#snap.nameplates) .. " nameplate(s)).")
  end
  return snap
end
