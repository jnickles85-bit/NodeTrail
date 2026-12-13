-- audit_group9_quick_wins_spec.lua — audit fix group 9 (the Tinker
-- quick-win sweep, merged review §R2.4 group 9). Behaviour legs for:
--
--   A. C08 / R-16 — Gear Radar repaints are debounced: a burst of
--      equipment events schedules ONE repaint, the cache still
--      invalidates immediately, combat still suppresses everything,
--      and the no-C_Timer OnUpdate fallback coalesces the same way.
--   B. C12 / R-14 — a malformed (non-table) stored Forager spot no
--      longer throws inside RecordFind on every LOOT_CLOSED; valid
--      spots around it keep deduping exactly as before.
--   C. C17 / R-11 — StatFocus.ReadLive answers nil when an
--      out-of-combat read fails, instead of serving the stale cache
--      as if it were live; in combat the cache is still the answer.
--   D. C20 / R-12 — LootRoll's /mp status line checks the runtime:
--      enabled + Touchstone ready + runtime never armed reads
--      "waiting (runtime not armed)", never "on".
--   E. C16 / R-09 — when the bug-report builder itself fails, the
--      fallback report says "Lua error: unknown"; claiming
--      "Lua error: none" over a failed builder states what the
--      report did not establish.
--   F. F12 + C21 — Hearth's /mp status line says "unknown" for a
--      level/class it did not read, instead of the fabricated
--      L1 / "Adventurer" defaults; the fully-read line is unchanged.
--   G. F12 + C21, completed (Ara's catch on the group 9 review) —
--      the Home panel itself gets the same treatment: an unread
--      name/level/class reads "unknown" there too, instead of the
--      panel wearing "Adventurer" as the character's name over a
--      fabricated "Level 1"; the fully-read panel is byte-identical.
--
-- Run from the repo root:  lua5.1 tests/audit_group9_quick_wins_spec.lua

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

local function loadInto(path, pkg)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return false end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
  return ok
end

-- ═══════════════════════════════════════════════════════════════════
-- A. C08 — Gear Radar debounce
-- ═══════════════════════════════════════════════════════════════════
do
  local timers = {}
  _G.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
  local inCombatNow = false
  local refreshes = 0
  local watchSpec = nil
  local pkg = {
    InCombat = function() return inCombatNow end,
    WatchEvents = function(spec) watchSpec = spec end,
    Window = {
      _packPage = "radar",
      GearRadarTab = { Refresh = function() refreshes = refreshes + 1 end },
    },
  }
  loadInto("Modules/GearRadar/Core.lua", pkg)
  local GR = pkg.GearRadar
  check(type(GR) == "table", "A. GearRadar loads bare")
  check(type(watchSpec) == "table" and type(watchSpec.onEvent) == "function",
    "A. the module armed its event watcher")
  check(GR.DEBOUNCE_SECONDS == 0.3, "A. the debounce window is Hearth's 0.3s")

  local evf = { SetScript = function() end }
  local function fire()
    if watchSpec then watchSpec.onEvent(evf, "PLAYER_EQUIPMENT_CHANGED", 5) end
  end

  -- A burst of per-slot events: cache drops at once, repaint coalesces.
  GR._cachedAudit = { totalSlots = 17 }
  fire()
  check(GR._cachedAudit == nil, "A. the cache invalidates on the first event, immediately")
  fire(); fire(); fire(); fire(); fire()
  check(#timers == 1, "A. a 6-event burst schedules exactly one repaint (got " .. #timers .. ")")
  check(refreshes == 0, "A. nothing repaints before the debounce fires")
  if timers[1] then timers[1]() end
  check(refreshes == 1, "A. the burst repaints exactly once")
  fire()
  check(#timers == 2, "A. a later event schedules a fresh repaint")
  if timers[2] then timers[2]() end
  check(refreshes == 2, "A. the second repaint lands")

  -- Combat suppresses everything, cache included (unchanged semantics).
  inCombatNow = true
  GR._cachedAudit = { totalSlots = 17 }
  fire()
  check(#timers == 2 and refreshes == 2, "A. combat schedules and repaints nothing")
  check(type(GR._cachedAudit) == "table", "A. combat leaves the cache untouched")
  inCombatNow = false

  -- Page moved away before the flush: no repaint, and the pending flag
  -- is spent (the next event on the radar page schedules normally).
  pkg.Window._packPage = "home"
  fire()
  check(#timers == 3, "A. an off-page event still schedules (flush decides)")
  if timers[3] then timers[3]() end
  check(refreshes == 2, "A. the flush repaints nothing while the radar is hidden")
  pkg.Window._packPage = "radar"
  fire()
  if timers[4] then timers[4]() end
  check(refreshes == 3, "A. back on the radar page the next event repaints")

  -- No C_Timer: the OnUpdate fallback coalesces the same burst.
  _G.C_Timer = nil
  local updateFn, updateCleared = nil, false
  local evf2 = {
    SetScript = function(_, name, fn)
      if name == "OnUpdate" then
        if fn == nil then updateCleared = true else updateFn = fn end
      end
    end,
  }
  if watchSpec then watchSpec.onEvent(evf2, "PLAYER_EQUIPMENT_CHANGED", 5) end
  check(type(updateFn) == "function", "A. fallback: the burst installs one OnUpdate")
  if updateFn then updateFn(evf2, 0.1) end
  if updateFn then updateFn(evf2, 0.1) end
  check(refreshes == 3, "A. fallback: 0.2s of ticks repaints nothing yet")
  if updateFn then updateFn(evf2, 0.1) end
  check(refreshes == 4, "A. fallback: at 0.3s the burst repaints exactly once")
  check(updateCleared, "A. fallback: the OnUpdate script clears itself")
  _G.C_Timer = nil
end

-- ═══════════════════════════════════════════════════════════════════
-- B. C12 — malformed Forager spot guard
-- ═══════════════════════════════════════════════════════════════════
do
  GetNumSkillLines = function() return 0 end
  GetSkillLineInfo = function() return nil end
  CreateFrame = function()
    local f = { events = {}, scripts = {} }
    function f:RegisterEvent(e) self.events[e] = true end
    function f:SetScript(n, fn) self.scripts[n] = fn end
    return f
  end
  local pkg = { Print = function() end }
  loadInto("Modules/Forager/Data.lua", pkg)
  loadInto("Modules/Forager/Core.lua", pkg)
  local FG = pkg.Forager
  check(type(FG) == "table", "B. Forager loads bare")

  -- A persisted store carrying two malformed entries ahead of a valid
  -- coord'd spot (the shape a corrupt or legacy save leaves behind).
  local store = FG.Store()
  store.finds["Peacebloom"] = {
    Westfall = { "garbage", 42, { x = 0.42, y = 0.61, sub = "Moonbrook" } },
  }

  -- Recording far from the valid spot must not throw, and must store.
  local ok, added = pcall(FG.RecordLoot, { "Peacebloom" },
    { zone = "Westfall", sub = "Moonbrook", x = 0.10, y = 0.10 })
  check(ok, "B. recording with malformed spots in the store does not throw")
  check(added == 1, "B. the new spot still records past the malformed entries")
  check(#store.finds["Peacebloom"].Westfall == 4,
    "B. the store grew by exactly the one new spot")

  -- The valid entry still dedupes: the same place again stores nothing.
  local ok2, added2 = pcall(FG.RecordLoot, { "Peacebloom" },
    { zone = "Westfall", sub = "Moonbrook", x = 0.42, y = 0.61 })
  check(ok2 and added2 == 0, "B. the valid spot still dedupes by radius")

  -- Coord-less dedupe walks past malformed entries to the valid one.
  store.finds["Peacebloom"].Westfall = { true, { sub = "Moonbrook" } }
  local ok3, added3 = pcall(FG.RecordLoot, { "Peacebloom" },
    { zone = "Westfall", sub = "Moonbrook" })
  check(ok3 and added3 == 0,
    "B. a coord-less find still dedupes against the valid coord-less spot")
end

-- ═══════════════════════════════════════════════════════════════════
-- C. C17 — ReadLive answers nil on out-of-combat failure
-- ═══════════════════════════════════════════════════════════════════
do
  local combat = false
  _G.InCombatLockdown = function() return combat end
  local pkg = { PackVersion = function() return "0.4.12" end }
  loadInto("ErrorHandler.lua", pkg)
  loadInto("Modules/Models/StatFocus.lua", pkg)
  local SF = pkg.Models.StatFocus
  check(type(SF) == "table" and type(SF.ReadLive) == "function",
    "C. StatFocus loads bare and exports ReadLive")

  local sentinel = { specName = "sentinel" }
  local realEvaluate = SF.Evaluate
  SF.Evaluate = function() return sentinel end
  _G.ChestAdvisor = {
    buildSpec = function() return { class = "PALADIN" } end,
    _totals = function() return { secret = false } end,
  }
  check(SF.ReadLive() == sentinel, "C. a good read answers the fresh result")
  check(SF._cached == sentinel, "C. a good read fills the cache")

  _G.ChestAdvisor.buildSpec = function() error("boom-specbuild") end
  check(SF.ReadLive() == nil,
    "C. a failed out-of-combat read answers nil, not the stale cache")

  combat = true
  check(SF.ReadLive() == sentinel, "C. in combat the cache is still the answer")
  combat = false

  _G.ChestAdvisor.buildSpec = function() return { class = "PALADIN" } end
  SF.Evaluate = function() error("boom-evaluate") end
  check(SF.ReadLive() == nil,
    "C. a failed evaluation answers nil out of combat, not the stale cache")
  SF.Evaluate = realEvaluate
  _G.ChestAdvisor = nil
end

-- ═══════════════════════════════════════════════════════════════════
-- D. C20 — LootRoll probe line checks the runtime
-- ═══════════════════════════════════════════════════════════════════
do
  _G.CreateFrame = nil
  _G.ChestAdvisor = {
    _judgeQuestReward = function() end,
    buildSpec = function() end,
    _readWornLinks = function() end,
  }
  local settings = { lootRoll = { enabled = true } }
  local pkg = {
    GetSettings = function() return settings end,
    IsModuleEnabled = function() return true end,
    IsModuleInert = function() return false end,
  }
  loadInto("Modules/LootRoll/Core.lua", pkg)
  local LR = pkg.LootRoll
  check(type(LR) == "table" and type(LR.ProbeLine) == "function",
    "D. LootRoll loads bare and exports ProbeLine")
  check(LR._runtime == false, "D. precondition: the runtime never armed")
  check(LR.ProbeLine() == "loot roll badges: waiting (runtime not armed)",
    "D. enabled + ready + unarmed runtime reads waiting, not on (got: "
      .. tostring(LR.ProbeLine()) .. ")")
  LR._runtime = true
  check(LR.ProbeLine() == "loot roll badges: on (shown 0, upgrades 0, tradeoffs 0, offspec 0)",
    "D. an armed runtime keeps the exact on line (got: " .. tostring(LR.ProbeLine()) .. ")")
  settings.lootRoll.enabled = false
  check(LR.ProbeLine() == "loot roll badges: off",
    "D. disabled still reads off, ahead of the runtime check")
  _G.ChestAdvisor = nil
end

-- ═══════════════════════════════════════════════════════════════════
-- E. C16 — the bug-report fallback states only what it established
-- ═══════════════════════════════════════════════════════════════════
do
  _G.GetBuildInfo = function() return "1.60.1", "71346", "date", 16001 end
  _G.UnitClass = function() return "Paladin", "PALADIN" end
  _G.UnitLevel = function() return 46 end
  _G.GetRealZoneText = function() return "Lakeland" end
  local pkg = { PackVersion = function() return "0.4.12" end }
  loadInto("BugReport.lua", pkg)
  check(type(pkg.BuildBugReport) == "function", "E. BugReport loads bare")

  local honest = pkg.BuildBugReport()
  check(honest:find("Lua error: none", 1, true) ~= nil,
    "E. a built report with no captured error still says Lua error: none")

  -- Force the builder itself to fail (a hostile table.concat stands in
  -- for any client surface the builder trusts): the fallback must not
  -- claim "none" for an error it never got to read.
  local realConcat = table.concat
  table.concat = function() error("boom-concat") end
  local fallback = pkg.BuildBugReport()
  table.concat = realConcat
  check(fallback:find("(report builder failed)", 1, true) ~= nil,
    "E. the forced failure really took the fallback path")
  check(fallback:find("Lua error: unknown", 1, true) ~= nil,
    "E. the fallback says Lua error: unknown")
  check(fallback:find("Lua error: none", 1, true) == nil,
    "E. the fallback never claims Lua error: none")
end

-- ═══════════════════════════════════════════════════════════════════
-- F. F12 + C21 — Hearth's status line says "unknown"
-- ═══════════════════════════════════════════════════════════════════
-- The seam is the module's own: in combat Snapshot() serves the cached
-- snapshot untouched, so the probe line's formatting — the surface
-- under audit — is driven directly.
do
  local pkg = { InCombat = function() return true end }
  loadInto("Modules/Hearth/Core.lua", pkg)
  local H = pkg.Hearth
  check(type(H) == "table" and type(pkg.HearthProbeLine) == "function",
    "F. Hearth loads bare and exports its probe line")

  H._cachedSnapshot = { level = 60, suggestions = {} }
  check(pkg.HearthProbeLine() == "hearth: L60 class unknown, 0 suggestions",
    "F. an unread class reads class unknown (got: " .. tostring(pkg.HearthProbeLine()) .. ")")

  H._cachedSnapshot = { suggestions = {} }
  check(pkg.HearthProbeLine() == "hearth: level unknown class unknown, 0 suggestions",
    "F. an unread level reads level unknown (got: " .. tostring(pkg.HearthProbeLine()) .. ")")

  H._cachedSnapshot = { level = 46, className = "Paladin", suggestions = { {} } }
  check(pkg.HearthProbeLine() == "hearth: L46 Paladin, 1 suggestion",
    "F. the fully-read line is byte-identical to before (got: "
      .. tostring(pkg.HearthProbeLine()) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════
-- G. F12 + C21, completed — the Home panel says "unknown" too
-- ═══════════════════════════════════════════════════════════════════
-- Section F taught the /mp status probe line to stop printing the
-- snapshot's placeholders, but the Home panel — the shipped surface
-- two feet away — still wore "Adventurer" as the character's name
-- over a fabricated "Level 1" (Ara's catch on the group 9 review).
-- The seam is the panel's own: the mock client (tests/support/
-- wowclient.lua, the harness hearth_home_spec uses) builds the real
-- panel, Refresh(snapshotOverride) paints a crafted snapshot into
-- the real fontstrings, and the checks read those strings back.
-- On the pre-fix tree the name leg fails on the printed "Adventurer"
-- and the meta legs fail because the panel both fabricates the line
-- and exposes no way to read it (TAB.charMetaFS is part of this fix,
-- beside the long-standing TAB.charNameFS export).
do
  local C = dofile(root .. "/tests/support/wowclient.lua")
  C.Install({ width = 1920, height = 1080 })
  GetAddOnMetadata = function(name, what)
    if name ~= "MightiePack" then return nil end
    if what == "Version" then return "0.4.12-beta" end
    if what == "Interface" then return "16001" end
    return nil
  end
  tinsert, tremove, tsort = table.insert, table.remove, table.sort
  format = string.format
  wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
  RAID_CLASS_COLORS = { PALADIN = { r = 0.96, g = 0.55, b = 0.73 } }
  MightiePackDB = { modules = { Touchstone = true, Forager = true },
    seen = { firstRun = true }, bugCount = 0 }
  StatForgeDB = { ui = { scale = 1 }, firstUse = false }

  local pkg2 = {}
  local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
  local tocText = toc:read("*a")
  toc:close()
  for line in tocText:gmatch("[^\r\n]+") do
    local t = line:gsub("^%s+", ""):gsub("%s+$", "")
    if t ~= "" and not t:match("^##") then
      local chunk = loadfile(root .. "/MightiePack/" .. t)
      if chunk then pcall(chunk, "MightiePack", pkg2) end
    end
  end
  if type(pkg2.EnableModules) == "function" then pkg2.EnableModules() end
  local W2 = pkg2.Window
  check(type(W2) == "table" and type(W2.HearthTab) == "table",
    "G. the full pack loads and carries the Hearth panel")

  if type(W2) == "table" and type(W2.Open) == "function" then W2.Open("touchstone") end
  if type(SlashCmdList) == "table" and type(SlashCmdList.MIGHTIEPACK) == "function" then
    SlashCmdList.MIGHTIEPACK("home")
  end
  local TAB2 = type(W2) == "table" and W2.HearthTab or {}
  check(W2._packPage == "home" and type(TAB2.charNameFS) == "table",
    "G. /mp home builds the panel and its name line")
  check(type(TAB2.charMetaFS) == "table",
    "G. the panel exposes its meta line for the readback")
  local function nameText()
    return type(TAB2.charNameFS) == "table" and TAB2.charNameFS:GetText() or nil
  end
  local function metaText()
    return type(TAB2.charMetaFS) == "table" and TAB2.charMetaFS:GetText() or nil
  end
  local function paint(snap)
    if type(TAB2.Refresh) == "function" then TAB2.Refresh(snap) end
  end

  -- Nothing read: no slot may wear a placeholder.
  paint({})
  check(nameText() == "name unknown",
    "G. an unread name reads name unknown, not Adventurer (got: "
      .. tostring(nameText()) .. ")")
  check(metaText() == "level unknown class unknown",
    "G. an unread level and class read unknown (got: "
      .. tostring(metaText()) .. ")")

  -- One slot at a time: each unknown is stated, each read value is
  -- painted exactly as read.
  paint({ name = "Merciful", className = "Paladin" })
  check(metaText() == "level unknown Paladin",
    "G. an unread level reads level unknown beside a read class (got: "
      .. tostring(metaText()) .. ")")
  check(nameText() == "Merciful", "G. a read name paints as read")

  paint({ name = "Merciful", level = 46 })
  check(metaText() == "Level 46 class unknown",
    "G. an unread class reads class unknown beside a read level (got: "
      .. tostring(metaText()) .. ")")

  paint({ level = 46, className = "Paladin" })
  check(nameText() == "name unknown",
    "G. an unread name reads name unknown beside a read header (got: "
      .. tostring(nameText()) .. ")")
  check(metaText() == "Level 46 Paladin",
    "G. a read level and class paint the classic header (got: "
      .. tostring(metaText()) .. ")")

  -- Fully read, zone included: byte-identical to the pre-fix panel.
  paint({ name = "Merciful", level = 46, className = "Paladin", zone = "Badlands" })
  check(nameText() == "Merciful", "G. the fully-read name is unchanged")
  check(metaText() == "Level 46 Paladin · Badlands",
    "G. the fully-read meta line is byte-identical to before (got: "
      .. tostring(metaText()) .. ")")
end

print(("audit_group9_quick_wins_spec: %d checks, %d failed"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
