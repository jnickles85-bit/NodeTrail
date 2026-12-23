-- Calm UI Task 7: read-only /mp uiprobe with issecretvalue-first secret safety.

local function loadChunk(path, ...)
  local chunk, err = loadfile(path)
  assert(chunk, "loadfile(" .. path .. "): " .. tostring(err))
  return chunk(...)
end

_G.MightiePackDB = nil
_G.SlashCmdList = {}
_G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }

-- Secret sentinel: throws if tostring() or comparison is ever performed on it!
local SECRET_TAG = {}
local function makeSecret(kind)
  return setmetatable({ _secretKind = kind }, {
    __tostring = function() error("FORBIDDEN tostring on secret value!") end,
    __eq = function() error("FORBIDDEN comparison on secret value!") end,
  })
end
_G.issecretvalue = function(v)
  return type(v) == "table" and rawget(v, "_secretKind") ~= nil
end

local secretThreat = makeSecret("number")
local secretPower = makeSecret("number")
local secretNotInt = makeSecret("boolean")

local mockPlate = {
  UnitFrame = {
    unit = "nameplate1",
    HealthBarsContainer = { healthBar = {} },
    CastBarsContainer = { castBar = {} },
    AurasFrame = { auraItemScale = 1, DebuffListFrame = {} },
    name = {},
  },
}
_G.C_NamePlate = { GetNamePlates = function() return { mockPlate } end }
_G.UnitThreatSituation = function() return secretThreat end
_G.UnitPowerType = function() return secretPower end
_G.UnitClassification = function() return "elite" end
_G.UnitCastingInfo = function() return "Heal", nil, nil, nil, nil, nil, nil, secretNotInt end
_G.UnitChannelInfo = function() return nil end
_G.IsInInstance = function() return true, "party" end
_G.IsInGroup = function() return true end
_G.UnitExists = function() return false end
_G.TargetFrame = { GetAuraContainer = function() return { GetLargeAuraSize = function() return 21 end } end }
_G.C_CurveUtil = { CreateCurve = function() end }

local pkg = {}
loadChunk("MightiePack/ErrorHandler.lua", "MightiePack", pkg)
loadChunk("MightiePack/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules.lua", "MightiePack", pkg)
loadChunk("MightiePack/Theme.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Probe.lua", "MightiePack", pkg)

local fails = 0
local function check(cond, msg)
  if not cond then
    io.stderr:write("FAIL: " .. msg .. "\n")
    fails = fails + 1
  end
end

local P = assert(pkg.CalmUI.Probe, "CalmUI.Probe exported")

-- Review Focus #5: Probe.Run handles secret values without ever calling tostring/eq!
local okRun, snap = pcall(P.Run)
check(okRun == true and type(snap) == "table", "Probe.Run completes cleanly with secret returns")
if type(snap) == "table" then
  check(snap.inInstance == "ok(true)" and snap.instanceType == "ok(party)", "instance metadata recorded")
  check(type(snap.nameplates) == "table" and #snap.nameplates == 1, "sampled 1 nameplate")
  local np = snap.nameplates[1] or {}
  check(np.threat == "SECRET(table)", "secret threat recorded safely (got " .. tostring(np.threat) .. ")")
  check(np.powerType == "SECRET(table)", "secret powerType recorded safely")
  check(np.castNotInterruptible == "SECRET(table)", "secret notInterruptible recorded safely")
  check(np.classification == "ok(elite)", "non-secret classification recorded")
  check(type(_G.MightiePackDB.calmUIProbe) == "table" and #_G.MightiePackDB.calmUIProbe == 1,
    "snapshot appended into MightiePackDB.calmUIProbe")
end

-- Second run appends rather than overwriting the first snapshot!
P.Run()
check(type(_G.MightiePackDB.calmUIProbe) == "table" and #_G.MightiePackDB.calmUIProbe == 2,
  "second Probe.Run appends snapshot cleanly")

if fails > 0 then
  io.stderr:write(string.format("calm_ui_probe_spec: %d failure(s)\n", fails))
  os.exit(1)
end
print("calm_ui_probe_spec: ok")
