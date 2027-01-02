-- MightiePack Calm UI — opt-in coordinator, SavedVariables config guard,
-- sub-module lifecycle registry, and Touchstone/group role helper.

local _, pkg = ...

local C = {}
pkg.CalmUI = C

C.SUB_ORDER = {
  "fonts",
  "tooltips",
  "chat",
  "targetDots",
  "nameplates",
  "objectiveTracker",
  "buffAlerts",
}

C.SUB_LABELS = {
  fonts            = "Fonts (3-slot soft typography)",
  tooltips         = "Tooltips (Smoked Walnut & Gold)",
  chat             = "Chat Frame (Smoked Walnut & Gold)",
  targetDots       = "Target Frame DoTs (enlarged player DoTs)",
  nameplates       = "Enemy Nameplates (Calm Craft, Loud Alerts)",
  objectiveTracker = "Hide Objective Tracker",
  buffAlerts       = "Missing Buff Alerts (out of combat)",
}

C.SUB_DEFAULTS = {
  fonts            = true,
  tooltips         = true,
  chat             = true,
  targetDots       = true,
  nameplates       = true,
  objectiveTracker = false,
  buffAlerts       = true,
}

C._subs = {}
C._started = false

local TANK_SPECS = {
  protection = true,
  prot = true,
  feral_bear = true,
  bear = true,
  tank = true,
  guardian = true,
  blood = true,
  brewmaster = true,
  vengeance = true,
}

local function preserveCorrupt(db, key, bad)
  if type(db._corrupt) == "table" then
    db._corrupt[key] = bad
  elseif db._corrupt ~= nil then
    db._corrupt = { _root = db._corrupt, [key] = bad }
  else
    db._corrupt = { [key] = bad }
  end
  if type(pkg.Print) == "function" then
    pkg.Print("MightiePackDB." .. key .. " was not a table; kept under MightiePackDB._corrupt."
      .. key .. " and reset.")
  end
end

function C.GetConfig()
  local db = type(pkg.GetSettings) == "function" and pkg.GetSettings() or nil
  if type(db) ~= "table" then
    db = {}
  end
  if db.calmUI ~= nil and type(db.calmUI) ~= "table" then
    local bad = db.calmUI
    db.calmUI = {}
    preserveCorrupt(db, "calmUI", bad)
  end
  if type(db.calmUI) ~= "table" then
    db.calmUI = {}
  end
  local cfg = db.calmUI
  if type(cfg.subs) ~= "table" then
    cfg.subs = {}
  end
  for k, def in pairs(C.SUB_DEFAULTS) do
    if cfg.subs[k] == nil then
      cfg.subs[k] = def
    end
  end
  return cfg
end

function C.IsMasterEnabled()
  if type(pkg.IsModuleEnabled) == "function" then
    return pkg.IsModuleEnabled("CalmUI") == true
  end
  local db = type(pkg.GetSettings) == "function" and pkg.GetSettings() or nil
  return type(db) == "table" and type(db.modules) == "table" and db.modules.CalmUI == true
end

function C.IsSubEnabled(key)
  if not C.IsMasterEnabled() then
    return false
  end
  local cfg = C.GetConfig()
  return cfg.subs[key] == true
end

local function callSub(site, fn)
  local ok, err = pcall(fn)
  if not ok and type(pkg.ReportCaughtError) == "function" then
    pkg.ReportCaughtError(site, err)
  end
  return ok
end

function C.RegisterSub(key, impl)
  if type(key) ~= "string" or key == "" or type(impl) ~= "table" then
    return nil
  end
  impl.key = key
  C._subs[key] = impl
  if C._started and C.IsSubEnabled(key) and type(impl.Enable) == "function" then
    callSub("Calm UI (" .. tostring(key) .. " enable)", impl.Enable)
  end
  return impl
end

function C.SetSubEnabled(key, on)
  local cfg = C.GetConfig()
  local nextVal = on and true or false
  local prevVal = cfg.subs[key] == true
  cfg.subs[key] = nextVal
  local impl = C._subs[key]
  if not nextVal then
    if prevVal and type(impl) == "table" and type(impl.Disable) == "function" then
      callSub("Calm UI (" .. tostring(key) .. " disable)", impl.Disable)
    end
    return type(impl) == "table" and impl.needsReloadOnDisable == true
  end
  if C.IsMasterEnabled() and type(impl) == "table" and type(impl.Enable) == "function" then
    callSub("Calm UI (" .. tostring(key) .. " enable)", impl.Enable)
  end
  return false
end

function C.EnableAll()
  C._started = true
  C.GetConfig()
  local allOk = true
  for _, key in ipairs(C.SUB_ORDER) do
    local impl = C._subs[key]
    if type(impl) == "table" and C.IsSubEnabled(key) and type(impl.Enable) == "function" then
      if not callSub("Calm UI (" .. tostring(key) .. " enable)", impl.Enable) then
        allOk = false
      end
    end
  end
  return allOk
end

function C.DisableAll()
  C._started = false
  for _, key in ipairs(C.SUB_ORDER) do
    local impl = C._subs[key]
    if type(impl) == "table" and type(impl.Disable) == "function" then
      callSub("Calm UI (" .. tostring(key) .. " disable)", impl.Disable)
    end
  end
end

local function isSecret(v)
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

function C.IsTankRole()
  local ugr = rawget(_G, "UnitGroupRolesAssigned")
  if type(ugr) == "function" then
    local ok, role = pcall(ugr, "player")
    if ok and not isSecret(role) and type(role) == "string" and role ~= "" and role ~= "NONE" then
      return role == "TANK"
    end
  end
  local uc = rawget(_G, "UnitClass")
  local classTok = nil
  if type(uc) == "function" then
    local ok, _, tok = pcall(uc, "player")
    if ok and not isSecret(tok) and type(tok) == "string" then classTok = tok end
  end
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) == "table" and classTok then
    local key = nil
    if type(ca.gearForKey) == "function" then
      local okK, k = pcall(ca.gearForKey)
      if okK and type(k) == "string" and k ~= "" then key = k end
    end
    if key and type(ca.lookupSpec) == "function" then
      local okS, entry = pcall(ca.lookupSpec, classTok, key)
      if okS and type(entry) == "table" then
        if type(entry.role) == "string" then
          return entry.role:upper() == "TANK"
        end
        if type(entry.key) == "string" then
          local low = entry.key:lower()
          return TANK_SPECS[low] == true
            or low:find("tank", 1, true) ~= nil
            or low:find("prot", 1, true) ~= nil
            or low:find("bear", 1, true) ~= nil
        end
      end
    end
  end
  local cadb = rawget(_G, "ChestAdvisorDB")
  if type(cadb) == "table" and type(cadb.role) == "table" and classTok then
    local r = cadb.role[classTok]
    if type(r) == "table" and type(r.role) == "string" then r = r.role end
    if type(r) == "string" then
      local low = r:lower()
      return TANK_SPECS[low] == true or low:find("tank", 1, true) ~= nil
    end
  end
  return false
end

if type(pkg.RegisterModule) == "function" then
  pkg.RegisterModule("CalmUI", {
    title = "Calm UI",
    notes = "Opt-in warm craft tooltips, chat, soft fonts, target DoTs, and dungeon nameplates.",
    Enable = C.EnableAll,
    Disable = C.DisableAll,
  })
end
