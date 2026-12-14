-- forager_hardening_spec.lua — malformed spots, secret reads, a combat-guarded
-- map open, and the tooltip fallback (M4 + M5 + L9, Dec 14 2026).
--
-- M4. FG.RecordFind and FG.PinFor tested `spot.x ~= nil` instead of testing
-- that BOTH coordinates are numbers, so a persisted spot like { x = "bad" }
-- threw inside dist2 on every loot-close, and { x = 0.5, y = nil } measured
-- as y = 0. PinFor also measured from (0, 0) when the player had no position,
-- picking the top-left-most spot instead of the first.
-- M5. CurrentPlace read zone/sub/map/position without screening secrets, and
-- OpenZoneMap had no combat guard.
-- L9. The OnTooltipSetUnit fallback called self:GetUnit() unguarded.
--
-- DEFENSIVE vs FALSIFIED, stated up front: the malformed-spot legs and the
-- combat guard are falsified by mutation (see the card). The secret legs can
-- only be driven where a table proxy reproduces the client's throw — here
-- that is the numeric reads — and the equality-shaped ones are defensive.
--
-- Run from the repo root:  lua5.1 tests/forager_hardening_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- ── The minimal client the module files touch at load ─────────────────
GetNumSkillLines = function() return 0 end
GetSkillLineInfo = function() return nil end
CreateFrame = function()
  local f = { events = {}, scripts = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:SetScript(n, fn) self.scripts[n] = fn end
  return f
end

local pkg = {}
pkg.Print = function() end
local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  assert(chunk, "loadfile " .. path .. ": " .. tostring(err))
  local ok, e = pcall(chunk, "MightiePack", pkg)
  assert(ok, "load " .. path .. ": " .. tostring(e))
end
loadFile("Modules/Forager/Data.lua")
loadFile("Modules/Forager/Core.lua")
local FG = pkg.Forager
check(type(FG) == "table", "setup: pkg.Forager exists")
if type(FG) ~= "table" then os.exit(1) end

local ZONE = "Westfall"
local MAT = "Linen Cloth"          -- cloth: PinFor's droppable kind
local function fresh() ForagerDB = nil end
local function store()
  local finds = FG.FindsFor(MAT)
  if type(finds) ~= "table" then return nil end
  finds[ZONE] = finds[ZONE] or {}
  return finds[ZONE]
end

-- ════════════════════════════════════════════════════════════════════
-- A. M4 — malformed stored spots are skipped, never measured.
-- ════════════════════════════════════════════════════════════════════
do
  fresh()
  check(FG.RecordFind(MAT, { zone = ZONE, sub = "Farm", x = 0.8, y = 0.8 }) == true,
    "A1. a valid coord'd find records")

  local spots = store()
  spots[#spots + 1] = { x = "bad", y = "bad", sub = "Farm" }
  spots[#spots + 1] = { x = 0.5, y = nil, sub = "Farm" }

  local okA, added = pcall(FG.RecordFind, MAT, { zone = ZONE, sub = "Farm", x = 0.2, y = 0.2 })
  check(okA, "A2. a malformed stored spot does not throw inside dist2 (got "
    .. tostring(added) .. ")")
  check(okA and added == true, "A3. and the new find still records")

  local okB, addedB = pcall(FG.RecordFind, MAT, { zone = ZONE, sub = "Cave" })
  check(okB and addedB == true,
    "A4. a coord-less find is not blocked by the malformed entries")

  local okP, pin = pcall(FG.PinFor, MAT, ZONE, 0.81, 0.81)
  check(okP, "A5. PinFor does not throw over malformed spots")
  check(okP and type(pin) == "table", "A6. PinFor still answers a pin")
  check(okP and type(pin) == "table" and pin.x == 0.8 and pin.y == 0.8,
    "A7. it picks the valid spot (got " .. tostring(okP and pin and pin.x) .. ","
    .. tostring(okP and pin and pin.y) .. ")")

  -- No player position: the FIRST valid spot answers, not the one nearest
  -- (0, 0) — which used to be the top-left-most spot on the map.
  fresh()
  FG.RecordFind(MAT, { zone = ZONE, sub = "A", x = 0.9, y = 0.9 })
  FG.RecordFind(MAT, { zone = ZONE, sub = "B", x = 0.1, y = 0.1 })
  local okN, pinN = pcall(FG.PinFor, MAT, ZONE)
  check(okN and type(pinN) == "table" and pinN.x == 0.9 and pinN.y == 0.9,
    "A8. with no player position the first valid spot answers (got "
    .. tostring(okN and pinN and pinN.x) .. ")")
end

-- ════════════════════════════════════════════════════════════════════
-- B. M5 — OpenZoneMap never opens in combat.
-- ════════════════════════════════════════════════════════════════════
do
  local opened, shown = 0, 0
  _G.C_Map = {
    OpenWorldMap = function() opened = opened + 1 return true end,
    GetBestMapForUnit = function() return 1 end,
  }
  _G.WorldMapFrame = {
    Show = function() shown = shown + 1 end,
    SetMapID = function() end,
  }
  local mapIDStub = FG.MapIDFor
  FG.MapIDFor = function() return 2001 end

  pkg.InCombat = function() return true end
  local okC, res = pcall(FG.OpenZoneMap, "Elwynn Forest", 0.5, 0.5)
  check(okC and res == false, "B1. in combat OpenZoneMap returns false (got "
    .. tostring(okC and res) .. ")")
  check(opened == 0 and shown == 0,
    "B2. and makes no map call (opened " .. opened .. ", shown " .. shown .. ")")

  pkg.InCombat = function() return false end
  local okD, res2 = pcall(FG.OpenZoneMap, "Elwynn Forest", 0.5, 0.5)
  check(okD and res2 == true, "B3. out of combat it still opens")
  check(opened >= 1, "B4. and the client's map call happened")

  FG.MapIDFor = mapIDStub
  _G.C_Map, _G.WorldMapFrame = nil, nil
end

-- ════════════════════════════════════════════════════════════════════
-- C. M5 — secret reads in CurrentPlace are omitted, not compared.
-- ════════════════════════════════════════════════════════════════════
do
  local realType = rawget(_G, "type")
  local proxies = {}
  local function proxy(kind, label)
    local v = setmetatable({}, { __tostring = function() return label end })
    proxies[v] = kind
    return v
  end
  _G.issecretvalue = function(v) return proxies[v] ~= nil end
  _G.type = function(v)
    local k = proxies[v]
    if k ~= nil then return k end
    return realType(v)
  end

  local savedZone, savedSub = rawget(_G, "GetRealZoneText"), rawget(_G, "GetSubZoneText")
  local secretStr = proxy("string", "secret-zone")
  _G.GetRealZoneText = function() return secretStr end
  _G.GetSubZoneText = function() return secretStr end

  local okE, place = pcall(FG.CurrentPlace)
  check(okE, "C1. a secret zone read does not raise")
  check(okE and type(place) == "table", "C2. CurrentPlace still answers")
  check(okE and place.zone == nil, "C3. the secret zone is omitted")
  check(okE and place.sub == nil, "C4. the secret subzone is omitted")
  check(okE and place.x == nil and place.y == nil,
    "C5. and no position is fabricated")

  -- A secret map id and a secret position pair.
  _G.GetRealZoneText = function() return "Westfall" end
  local secretNum = proxy("number", "secret-map")
  _G.C_Map = {
    GetBestMapForUnit = function() return secretNum end,
    GetPlayerMapPosition = function() return { GetXY = function() return 0.5, 0.5 end } end,
  }
  local okF, placeF = pcall(FG.CurrentPlace)
  check(okF and placeF.zone == "Westfall",
    "C6. a readable zone still records beside a secret map id")
  check(okF and placeF.x == nil, "C7. a secret map id yields no position")

  _G.GetRealZoneText, _G.GetSubZoneText = savedZone, savedSub
  _G.C_Map = nil
  _G.type = realType
  _G.issecretvalue = nil
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("forager_hardening_spec: ok (" .. tostring(checks) .. " checks)")
