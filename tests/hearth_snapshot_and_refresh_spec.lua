-- hearth_snapshot_and_refresh_spec.lua — real nil defaults, an un-latchable
-- refresh flag, and a screened UNIT_MODEL_CHANGED (M1 + M3 + L8, Dec 14 2026).
--
-- M1. H.Snapshot() defaulted the name to "Adventurer" and the level to 1, so
-- the "name unknown" / "level unknown" wording PR #312 shipped could never
-- fire on a REAL snapshot — only on the hand-crafted one the audit spec
-- injected. These legs call H.Snapshot() itself with the unit globals missing
-- or secret, then read the probe line and the painted fontstrings.
-- M3. H._refreshPending was set true before scheduling and never reset when
-- scheduling threw, so one failure halted live Home updates for the session.
-- L8. UNIT_MODEL_CHANGED compared the unit to "player" without screening it.
-- Its leg is DEFENSIVE, not falsified: `==` against a table cannot throw, so
-- C1-C3 pass with the screen removed. The screen is still right (an unreadable
-- unit is not the player), and it is stated here rather than implied.
--
-- Run from the repo root:  lua5.1 tests/hearth_snapshot_and_refresh_spec.lua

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

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "0.4.13-dev" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
RAID_CLASS_COLORS = { PALADIN = { r = 0.96, g = 0.55, b = 0.73 } }
MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { role = {} }
Enum = { TooltipDataType = { Item = 0 } }
TooltipDataProcessor = { AddTooltipPostCall = function() end }

local pkg = {}
local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then
    local chunk = loadfile(root .. "/MightiePack/" .. t)
    if chunk then pcall(chunk, "MightiePack", pkg) end
  end
end
if type(pkg.EnableModules) == "function" then pcall(pkg.EnableModules) end
local H = pkg.Hearth
local W = pkg.Window
check(type(H) == "table" and type(H.Snapshot) == "function",
  "0. pkg.Hearth.Snapshot exists")
check(type(W) == "table" and type(W.HearthTab) == "table",
  "0. the pack loads and carries the Hearth panel")
if type(H) ~= "table" then os.exit(1) end

pkg.InCombat = function() return false end
if type(W.Open) == "function" then W.Open("touchstone") end
if type(SlashCmdList) == "table" and type(SlashCmdList.MIGHTIEPACK) == "function" then
  SlashCmdList.MIGHTIEPACK("home")
end
local TAB = W.HearthTab or {}
local function nameText()
  return type(TAB.charNameFS) == "table" and TAB.charNameFS:GetText() or nil
end
local function metaText()
  return type(TAB.charMetaFS) == "table" and TAB.charMetaFS:GetText() or nil
end

-- ── A. M1: a REAL snapshot carries no placeholder identity. ────────────
do
  local savedName, savedLevel, savedClass =
    rawget(_G, "UnitName"), rawget(_G, "UnitLevel"), rawget(_G, "UnitClass")
  _G.UnitName, _G.UnitLevel, _G.UnitClass = nil, nil, nil

  local okA, snap = pcall(H.Snapshot)
  check(okA, "A1. Snapshot() with no unit reads does not raise")
  check(okA and type(snap) == "table", "A2. it still answers a snapshot")
  check(okA and snap.name == nil,
    "A3. an unread name is nil, not \"Adventurer\" (got " .. tostring(okA and snap.name) .. ")")
  check(okA and snap.level == nil,
    "A4. an unread level is nil, not 1 (got " .. tostring(okA and snap.level) .. ")")
  check(okA and snap.className == nil,
    "A5. an unread class is nil (got " .. tostring(okA and snap.className) .. ")")

  -- The probe line and the panel, both driven by that REAL snapshot.
  local line = pkg.HearthProbeLine and pkg.HearthProbeLine() or nil
  check(type(line) == "string"
      and line:find("hearth: level unknown class unknown,", 1, true) == 1,
    "A6. the probe line says unknown twice (got: " .. tostring(line) .. ")")
  check(type(line) == "string" and line:find("L1 ", 1, true) == nil,
    "A6b. and never prints a fabricated L1 (got: " .. tostring(line) .. ")")

  if type(TAB.Refresh) == "function" and okA then
    TAB.Refresh(snap)
    check(nameText() == "name unknown",
      "A7. the panel paints name unknown (got: " .. tostring(nameText()) .. ")")
    check(metaText() == "level unknown class unknown",
      "A8. the meta line reads unknown twice (got: " .. tostring(metaText()) .. ")")
  end

  -- A9. A THROWING secret level (the H8 proxy pattern) changes nothing.
  local realType = rawget(_G, "type")
  local SECRET = setmetatable({}, { __tostring = function() return "secret-level" end })
  local proxies = { [SECRET] = "number" }
  _G.issecretvalue = function(v) return proxies[v] ~= nil end
  _G.type = function(v)
    local k = proxies[v]
    if k ~= nil then return k end
    return realType(v)
  end
  _G.UnitLevel = function() return SECRET end
  local okS, snapS = pcall(H.Snapshot)
  check(okS, "A9. a secret UnitLevel does not raise inside Snapshot")
  check(okS and snapS.level == nil, "A10. and the level stays nil")
  _G.type = realType
  _G.issecretvalue = nil

  _G.UnitName, _G.UnitLevel, _G.UnitClass = savedName, savedLevel, savedClass
end

-- ── B. M3: a failed schedule never latches the refresh flag. ───────────
-- The event frame is anchored on ADDON_LOADED (the pack's own self-arm), so
-- the harness has to deliver that first or there is no frame to fire at.
do
  local bootOn = type(H._bootFrame) == "table" and H._bootFrame:GetScript("OnEvent") or nil
  if type(bootOn) == "function" then
    bootOn(H._bootFrame, "ADDON_LOADED", "MightiePack")
  end
  local evf = H._eventFrame
  check(type(evf) == "table" and type(evf.GetScript) == "function",
    "B0. the Hearth event frame is armed")

  -- Capture the OnUpdate fallback the module installs, and count timer queues.
  local savedSetScript = evf.SetScript
  local onUpdate
  evf.SetScript = function(self, name, fn)
    if name == "OnUpdate" then onUpdate = fn end
    return savedSetScript(self, name, fn)
  end
  local queued = {}
  local function fire(ev)
    local on = evf:GetScript("OnEvent")
    if type(on) == "function" then on(evf, ev) end
  end
  local function reset()
    H._refreshPending = false
    onUpdate = nil
    queued = {}
  end
  W._packPage = "home"
  pkg.InCombat = function() return false end

  -- B1. C_Timer.After throws → the OnUpdate fallback takes over (the flag
  -- must stay true because a flush really is scheduled).
  local savedTimer = rawget(_G, "C_Timer")
  reset()
  _G.C_Timer = { After = function() error("spec: timer scheduling failed") end }
  fire("PLAYER_MONEY")
  check(H._refreshPending == true,
    "B1. a throwing C_Timer.After falls back to OnUpdate (flag " ..
    tostring(H._refreshPending) .. ")")
  check(type(onUpdate) == "function", "B2. the OnUpdate fallback was installed")
  if type(onUpdate) == "function" then onUpdate(evf, 0.5) end
  check(H._refreshPending == false, "B3. ticking it flushes and clears the flag")

  -- B2. No C_Timer at all → same fallback.
  reset()
  _G.C_Timer = nil
  fire("PLAYER_MONEY")
  check(H._refreshPending == true, "B4. the fallback schedules without C_Timer")
  if type(onUpdate) == "function" then onUpdate(evf, 0.5) end
  check(H._refreshPending == false, "B5. and it clears the flag when it fires")

  -- B3. A working timer queues the flush.
  reset()
  _G.C_Timer = { After = function(_, fn) queued[#queued + 1] = fn end }
  fire("PLAYER_MONEY")
  check(H._refreshPending == true, "B6. a working schedule sets the flag")
  check(#queued == 1, "B7. exactly one timer was queued (got " .. tostring(#queued) .. ")")
  for _, fn in ipairs(queued) do pcall(fn) end
  check(H._refreshPending == false, "B8. the flush clears the flag")

  -- B4. BOTH arms fail → the flag must not latch (this is the M3 defect).
  reset()
  _G.C_Timer = { After = function() error("no timer") end }
  evf.SetScript = function() error("no OnUpdate here") end
  fire("PLAYER_MONEY")
  check(H._refreshPending == false,
    "B9. a throwing C_Timer and SetScript leave the flag clear (got "
    .. tostring(H._refreshPending) .. ")")

  -- B5. C_Timer gone AND no SetScript at all → still clear.
  reset()
  _G.C_Timer = nil
  evf.SetScript = nil
  fire("PLAYER_MONEY")
  check(H._refreshPending == false,
    "B10. a missing SetScript leaves the flag clear (got "
    .. tostring(H._refreshPending) .. ")")

  evf.SetScript = savedSetScript
  _G.C_Timer = savedTimer
end

-- ── C. L8: a secret unit never raises or falsely marks the model. ──────
do
  local evf = H._eventFrame
  local function fire(ev, unit)
    local on = evf and evf:GetScript("OnEvent")
    if type(on) ~= "function" then return end
    on(evf, ev, unit)
  end
  local realType = rawget(_G, "type")
  local SECRET = setmetatable({}, { __tostring = function() return "secret-unit" end })
  local proxies = { [SECRET] = "string" }
  _G.issecretvalue = function(v) return proxies[v] ~= nil end
  _G.type = function(v)
    local k = proxies[v]
    if k ~= nil then return k end
    return realType(v)
  end

  H._modelStale = false
  H._refreshPending = false
  local okC = pcall(fire, "UNIT_MODEL_CHANGED", SECRET)
  check(okC, "C1. a secret unit does not raise in the handler")
  check(H._modelStale ~= true, "C2. and does not falsely mark the model stale")
  check(H._refreshPending == false, "C3. and schedules no refresh")

  H._modelStale = false
  fire("UNIT_MODEL_CHANGED", "player")
  check(H._modelStale == true, "C4. the player's own model change still marks it")

  _G.type = realType
  _G.issecretvalue = nil
end

-- ── D. B4-48: NUM_BAG_SLOTS + XO.Enabled() gate on H.ReadXP ────────────
do
  local savedNumBags = rawget(_G, "NUM_BAG_SLOTS")
  local savedCC = rawget(_G, "C_Container")
  local askedBags = {}
  rawset(_G, "NUM_BAG_SLOTS", 6)
  rawset(_G, "C_Container", {
    GetContainerNumSlots = function(bag) askedBags[#askedBags + 1] = bag return 10 end,
    GetContainerNumFreeSlots = function() return 2 end,
  })
  local free, total = H.ReadBagSpace()
  rawset(_G, "NUM_BAG_SLOTS", savedNumBags)
  rawset(_G, "C_Container", savedCC)
  check(total == 70 and free == 14 and #askedBags == 7,
    ("B4-48: ReadBagSpace walks 0..NUM_BAG_SLOTS (got %d/%d, %d bags)"):format(free, total, #askedBags))

  local savedXO = pkg.XpOverlay
  pkg.XpOverlay = {
    Enabled = function() return false end,
    cache = { total = 5000, count = 3, upgrades = { { questID = 9 } } },
  }
  local xpOff = H.ReadXP()
  check(xpOff.turnInXP == 0 and xpOff.turnInCount == 0 and #xpOff.upgrades == 0,
    "B4-48: H.ReadXP ignores XO.cache when XO.Enabled() is false")
  pkg.XpOverlay = {
    Enabled = function() return true end,
    cache = { total = 5000, count = 3, upgrades = { { questID = 9 } } },
  }
  local xpOn = H.ReadXP()
  check(xpOn.turnInXP == 5000 and xpOn.turnInCount == 3 and #xpOn.upgrades == 1,
    "B4-48: H.ReadXP reads XO.cache when XO.Enabled() is true")
  pkg.XpOverlay = savedXO
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("hearth_snapshot_and_refresh_spec: ok (" .. tostring(checks) .. " checks)")
