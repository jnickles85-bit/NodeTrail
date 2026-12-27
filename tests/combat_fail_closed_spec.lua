-- combat_fail_closed_spec.lua — audit S4-01 / Tinker C04 / DeepSeek F9.
--
-- The pack's combat read must fail CLOSED: a read of InCombatLockdown (or
-- UnitAffectingCombat) that THROWS counts as "in combat", exactly as the
-- vendored scan() rules it (ChestAdvisor VB-1). Before this fix, thirteen
-- pack-owned copies of the read shared the opposite shape —
-- `return ok and res == true` — so a throw read as "not in combat" and
-- combat-guarded work (live stat reads, the Home model reload) ran
-- mid-fight.
--
-- Legs:
--   A. pkg.InCombat itself (Core.lua loaded alone): throwing read,
--      missing function, plain true/false, and the UnitAffectingCombat
--      second read (truthy, throwing, and standing in for a missing
--      InCombatLockdown).
--   B. A consumer on the BARE path: Tank.ReadTotals loaded with a stub
--      pkg (no Core.lua, so the file's fallback body answers) — with a
--      throwing lockdown the live read must not run at all.
--   C. A consumer on the SHARED path: the full TOC loaded, HearthTab's
--      model-reload guard (the F9 site) — with a throwing lockdown a
--      stale-flagged Refresh must NOT SetUnit; with a clean read it must.
--
-- Run from the repo root:  lua5.1 tests/combat_fail_closed_spec.lua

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

-- ═══════════════════════════════════════════════════════════════════════════
-- A. pkg.InCombat — the one shared helper (Core.lua)
-- ═══════════════════════════════════════════════════════════════════════════
do
  SlashCmdList = {}
  MightiePackDB = { modules = {}, seen = {}, bugCount = 0 }
  CreateFrame = function()
    return { SetScript = function() end, RegisterEvent = function() end,
             UnregisterEvent = function() end }
  end
  local pkg = {}
  local chunk = assert(loadfile(root .. "/MightiePack/Core.lua"))
  chunk("MightiePack", pkg)
  check(type(pkg.InCombat) == "function", "A0. pkg.InCombat exists in Core.lua")

  if type(pkg.InCombat) == "function" then
    local function withReads(lockdown, affecting, fn)
      if lockdown == nil then rawset(_G, "InCombatLockdown", nil)
      else rawset(_G, "InCombatLockdown", lockdown) end
      if affecting == nil then rawset(_G, "UnitAffectingCombat", nil)
      else rawset(_G, "UnitAffectingCombat", affecting) end
      local r = fn()
      rawset(_G, "InCombatLockdown", nil)
      rawset(_G, "UnitAffectingCombat", nil)
      return r
    end
    local thrower = function() error("secret in combat") end
    local retTrue = function() return true end
    local retFalse = function() return false end

    check(withReads(retFalse, retFalse, pkg.InCombat) == false,
      "A1. Both reads false -> not in combat")
    check(withReads(retTrue, retFalse, pkg.InCombat) == true,
      "A2. Lockdown true -> in combat")
    check(withReads(thrower, retFalse, pkg.InCombat) == true,
      "A3. A THROWING lockdown read counts as in combat (fail closed)")
    check(withReads(retFalse, retTrue, pkg.InCombat) == true,
      "A4. UnitAffectingCombat true -> in combat even when lockdown is false")
    check(withReads(retFalse, thrower, pkg.InCombat) == true,
      "A5. A THROWING UnitAffectingCombat read counts as in combat")
    check(withReads(nil, nil, pkg.InCombat) == false,
      "A6. Neither function exists -> not in combat (vendored scan() shape: a missing function is skipped, not evidence)")
    check(withReads(nil, retTrue, pkg.InCombat) == true,
      "A7. Lockdown missing, UnitAffectingCombat true -> in combat")
    check(withReads(nil, thrower, pkg.InCombat) == true,
      "A8. Lockdown missing, UnitAffectingCombat throws -> in combat")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- B. Tank.ReadTotals on the bare path (stub pkg, no Core.lua loaded)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local pkg = {}
  local chunk = assert(loadfile(root .. "/MightiePack/Modules/Models/Tank.lua"))
  local T = chunk("MightiePack", pkg)
  check(type(T) == "table" and type(T.ReadTotals) == "function",
    "B0. Tank model loads bare and exposes ReadTotals")
  if type(T) == "table" then
    local liveReads = 0
    rawset(_G, "UnitHealthMax", function() liveReads = liveReads + 1 return 5000 end)
    rawset(_G, "InCombatLockdown", function() error("secret in combat") end)
    rawset(_G, "UnitAffectingCombat", nil)
    T._cachedTank = nil
    T._lastReason = nil
    local totals = T.ReadTotals({ class = "PALADIN", weightsKey = "prot" })
    check(totals == nil and liveReads == 0,
      "B1. Throwing lockdown: ReadTotals serves the cache and never runs the live read")
    check(T._lastReason == "combat",
      "B2. Throwing lockdown: the refusal is recorded as combat")
    rawset(_G, "UnitHealthMax", nil)
    rawset(_G, "InCombatLockdown", nil)
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- C. HearthTab's model-reload guard on the shared path (full TOC)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local C = dofile(root .. "/tests/support/wowclient.lua")
  C.Install({ width = 1920, height = 1080 })
  GetAddOnMetadata = function(name, what)
    if name ~= "MightiePack" then return nil end
    if what == "Version" then return "0.4.0-beta" end
    if what == "Interface" then return "16001" end
    return nil
  end
  tinsert, tremove, tsort = table.insert, table.remove, table.sort
  format = string.format
  wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
  DEFAULT_CHAT_FRAME = {
    AddMessage = function() end,
    GetName = function() return "ChatFrame1" end,
  }
  RAID_CLASS_COLORS = { PALADIN = { r = 0.96, g = 0.55, b = 0.73 } }
  MightiePackDB = { modules = { Touchstone = true, Forager = true }, seen = { firstRun = true }, bugCount = 0 }
  StatForgeDB = { ui = { scale = 1 }, firstUse = false }

  local pkg = {}
  local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
  local tocText = toc:read("*a")
  toc:close()
  for line in tocText:gmatch("[^\r\n]+") do
    local t = line:gsub("^%s+", ""):gsub("%s+$", "")
    if t ~= "" and not t:match("^##") and t:match("%.lua$") then -- harness: skip non-.lua TOC entries (client loads .xml)
      local c = assert(loadfile(root .. "/MightiePack/" .. t))
      local ok, e = pcall(c, "MightiePack", pkg)
      check(ok, "C setup: load " .. t .. ": " .. tostring(e))
    end
  end
  pkg.EnableModules()

  local W = pkg.Window
  check(type(W) == "table" and type(W.HearthTab) == "table",
    "C0. Window.HearthTab loaded through the TOC")

  if type(W) == "table" and type(W.HearthTab) == "table" then
    _G.UnitName = function() return "Merciful" end
    _G.UnitLevel = function() return 42 end
    _G.UnitClass = function() return "Paladin", "PALADIN" end
    _G.GetRealZoneText = function() return "Badlands" end
    _G.GetMoney = function() return 487215 end
    _G.UnitXP = function() return 54600 end
    _G.UnitXPMax = function() return 105000 end
    _G.InCombatLockdown = function() return false end
    _G.UnitAffectingCombat = function() return false end

    W.Open("touchstone")
    W.SelectNav("home")
    local model = W.HearthTab.model
    check(type(model) == "table", "C1. HearthTab exposes its player model frame")
    if type(model) == "table" then
      local setUnitCount = 0
      local origSetUnit = model.SetUnit
      model.SetUnit = function(...) setUnitCount = setUnitCount + 1 end

      _G.InCombatLockdown = function() error("secret in combat") end
      W.HearthTab.Refresh(nil, true)
      check(setUnitCount == 0,
        ("C2. Throwing lockdown: a stale-flagged Refresh does NOT reload the model (got %d SetUnit)"):format(setUnitCount))

      _G.InCombatLockdown = function() return false end
      W.HearthTab.Refresh(nil, true)
      check(setUnitCount == 1,
        ("C3. Clean read: the same stale-flagged Refresh reloads the model exactly once (got %d)"):format(setUnitCount))

      model.SetUnit = origSetUnit
    end
  end
end

io.stdout:write(("combat_fail_closed_spec: %d checks, %d failed\n"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
