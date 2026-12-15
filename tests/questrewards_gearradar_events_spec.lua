-- questrewards_gearradar_events_spec.lua — the events that were missing, and
-- the refresh latch (M10, GearRadar half, Dec 14 2026).
--
-- GR._cachedAudit was invalidated on gear, level, combat-end and skill-line
-- events only. Two real-world gaps:
--   * a SPEC CHANGE toggles the healer armour rule (detectHealer) without
--     moving a single item, so stale wrong-armor flags survived until an
--     unrelated gear swap;
--   * item data that arrives AFTER a scan leaves a partial slot entry stuck in
--     the cache, because the arrival was never watched.
-- And the same latch Hearth had (M3): _refreshPending was set before
-- scheduling and never reset when scheduling threw, so one failure meant no
-- radar updates for the rest of the session.
--
-- The QuestRewards half (item-data arrival, combat-preserving refresh) lives in
-- quest_reward_badges_spec as M10-A/B, where the quest-frame harness already is.
--
-- Run from the repo root:  lua5.1 tests/questrewards_gearradar_events_spec.lua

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

local function loadInto(relPath, pkg)
  local chunk = assert(loadfile(root .. "/MightiePack/" .. relPath),
    "loadfile " .. relPath)
  local ok, err = pcall(chunk, "MightiePack", pkg)
  assert(ok, "load " .. relPath .. ": " .. tostring(err))
end

local timers = {}
_G.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
_G.GetNumSkillLines = function() return 0 end
_G.GetSkillLineInfo = function() return nil end

local refreshes = 0
local inCombatNow = false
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
check(type(GR) == "table", "setup: GearRadar loads bare")
check(type(watchSpec) == "table" and type(watchSpec.onEvent) == "function",
  "setup: the module armed its event watcher")
if type(watchSpec) ~= "table" then os.exit(1) end

local evf = { SetScript = function() end }
local function fire(ev)
  watchSpec.onEvent(evf, ev, 5)
end

-- ════════════════════════════════════════════════════════════════════
-- C. Every missing event invalidates the cache and schedules a repaint.
-- ════════════════════════════════════════════════════════════════════
do
  local EVENTS = {
    "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT",
    "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED",
    "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_SPECIALIZATION_CHANGED",
  }
  -- The events must be REGISTERED, not merely handled: firing the handler
  -- directly would pass even with the module listening for nothing.
  local listed = {}
  if type(watchSpec.events) == "table" then
    for _, ev in ipairs(watchSpec.events) do listed[ev] = true end
  end
  for _, ev in ipairs(EVENTS) do
    check(listed[ev] == true, "C." .. ev .. ": the module actually watches this event")
  end

  for _, ev in ipairs(EVENTS) do
    GR._cachedAudit = { stale = true }
    GR._refreshPending = false
    timers, refreshes = {}, 0
    fire(ev)
    check(GR._cachedAudit == nil,
      "C." .. ev .. ": the cached audit is invalidated")
    check(#timers == 1,
      "C." .. ev .. ": one repaint is scheduled (got " .. tostring(#timers) .. ")")
  end

  -- Control: the events that already worked still work.
  GR._cachedAudit = { stale = true }
  GR._refreshPending = false
  timers = {}
  fire("PLAYER_EQUIPMENT_CHANGED")
  check(GR._cachedAudit == nil and #timers == 1,
    "C.control: PLAYER_EQUIPMENT_CHANGED still invalidates and schedules")

  -- Control: combat still suppresses everything (unchanged).
  GR._cachedAudit = { stale = true }
  GR._refreshPending = false
  timers = {}
  inCombatNow = true
  fire("PLAYER_TALENT_UPDATE")
  check(GR._cachedAudit ~= nil and #timers == 0,
    "C.combat: a spec change in combat does nothing at all")
  inCombatNow = false
  GR._refreshPending = false
  GR._cachedAudit = nil
end

-- ════════════════════════════════════════════════════════════════════
-- D. The refresh flag can never latch.
-- ════════════════════════════════════════════════════════════════════
do
  -- D1/D2: C_Timer.After throws → the OnUpdate fallback takes over.
  local savedTimer = _G.C_Timer
  local onUpdate
  evf.SetScript = function(_, name, fn)
    if name == "OnUpdate" then onUpdate = fn end
  end
  GR._refreshPending = false
  GR._cachedAudit = { stale = true }
  _G.C_Timer = { After = function() error("spec: timer scheduling failed") end }
  local okFire = pcall(fire, "PLAYER_EQUIPMENT_CHANGED")
  check(okFire, "D1: a throwing C_Timer.After does not escape the handler")
  check(GR._refreshPending == true,
    "D2: the OnUpdate fallback still owns the pending repaint")
  check(type(onUpdate) == "function", "D3: and it was installed")
  if type(onUpdate) == "function" then onUpdate(evf, 1.0) end
  check(GR._refreshPending == false, "D4: ticking it flushes and clears the flag")

  -- D3: BOTH surfaces throw → the flag must be cleared, not latched.
  GR._refreshPending = false
  GR._cachedAudit = { stale = true }
  evf.SetScript = function() error("spec: no OnUpdate here") end
  local okBoth = pcall(fire, "PLAYER_TALENT_UPDATE")
  check(okBoth, "D5: both surfaces throwing does not escape the handler")
  check(GR._refreshPending == false,
    "D6: the flag is CLEARED, not latched (got " .. tostring(GR._refreshPending) .. ")")

  -- D4: no timer surface at all → repaint immediately (the audit_group9 A
  -- contract: "repaint now rather than never").
  _G.C_Timer = nil
  evf.SetScript = nil
  GR._refreshPending = false
  GR._cachedAudit = { stale = true }
  refreshes = 0
  fire("SKILL_LINES_CHANGED")
  check(refreshes == 1,
    "D7: with no timer surface at all it repaints immediately (got "
    .. tostring(refreshes) .. ")")
  check(GR._refreshPending == false, "D8: and leaves no pending flag behind")

  evf.SetScript = function() end
  _G.C_Timer = savedTimer
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("questrewards_gearradar_events_spec: ok (" .. tostring(checks) .. " checks)")
