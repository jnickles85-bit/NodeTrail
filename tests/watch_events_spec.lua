-- watch_events_spec.lua — audit Bruce-P4 review legs.
--
-- pkg.WatchEvents (Core.lua) is the one boot -> ADDON_LOADED ->
-- event-frame skeleton six modules now share. Its contract, driven
-- through recording fake frames:
--   * a foreign ADDON_LOADED arms nothing;
--   * MightiePack's ADDON_LOADED runs onLoaded BEFORE the event frame
--     exists, then onArmed, then registrations;
--   * plain events register as events, unit events for "player";
--   * onEvent receives (frame, event, ...);
--   * the boot frame unregisters ADDON_LOADED after arming;
--   * a junk spec is a no-op.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local frames = {}
local function newFrame(kind)
  local f = { _kind = kind, _scripts = {}, _registered = {}, _unit = {} }
  function f:SetScript(k, fn) self._scripts[k] = fn end
  function f:GetScript(k) return self._scripts[k] end
  function f:RegisterEvent(ev) self._registered[ev] = true end
  function f:RegisterUnitEvent(ev, unit) self._unit[ev] = unit end
  function f:UnregisterEvent(ev) self._registered[ev] = nil end
  frames[#frames + 1] = f
  return f
end
CreateFrame = function(kind) return newFrame(kind) end

SlashCmdList = {}
MightiePackDB = { modules = {}, seen = {}, bugCount = 0 }
local pkg = {}
local chunk = assert(loadfile(root .. "/MightiePack/Core.lua"))
chunk("MightiePack", pkg)
check(type(pkg.WatchEvents) == "function", "pkg.WatchEvents exists")

-- Junk specs are no-ops.
local before = #frames
pkg.WatchEvents(nil)
pkg.WatchEvents({})
pkg.WatchEvents({ events = { "X_EVENT" } }) -- no onEvent
check(#frames == before, "junk specs create no frames")

-- A real spec.
local order = {}
local gotEvent = {}
local bootFrame = nil
pkg.WatchEvents({
  events = { "PLAYER_MONEY", "QUEST_LOG_UPDATE" },
  unitEvents = { "UNIT_STATS", "UNIT_MAXHEALTH" },
  onBoot = function(b) bootFrame = b order[#order + 1] = "boot" end,
  onLoaded = function() order[#order + 1] = "loaded:" .. #frames end,
  onArmed = function() order[#order + 1] = "armed" end,
  onEvent = function(self, ev, a1) gotEvent = { self, ev, a1 } end,
})
check(type(bootFrame) == "table", "onBoot receives the boot frame")
local boot = bootFrame
check(boot._registered["ADDON_LOADED"] == true,
  "the boot frame registers ADDON_LOADED")

-- Foreign addon: nothing arms.
boot._scripts.OnEvent(boot, "ADDON_LOADED", "SomeOtherAddon")
check(#frames == before + 1, "a foreign ADDON_LOADED creates no event frame")
check(#order == 1 and order[1] == "boot", "onLoaded did not run for a foreign addon")

-- Our addon: onLoaded (before the event frame exists), onArmed, register.
boot._scripts.OnEvent(boot, "ADDON_LOADED", "MightiePack")
check(order[2] == "loaded:" .. (#frames - 1),
  "onLoaded ran before the event frame was created (order: "
  .. table.concat(order, ",") .. ")")
check(order[3] == "armed", "onArmed ran after onLoaded")
local evf = frames[#frames]
check(evf ~= boot, "an event frame was created")
check(evf._registered["PLAYER_MONEY"] == true
  and evf._registered["QUEST_LOG_UPDATE"] == true,
  "plain events registered on the event frame")
check(evf._unit["UNIT_STATS"] == "player"
  and evf._unit["UNIT_MAXHEALTH"] == "player",
  "unit events registered for player")
check(boot._registered["ADDON_LOADED"] == nil,
  "the boot frame unregisters ADDON_LOADED after arming")

-- onEvent receives (frame, event, ...).
evf._scripts.OnEvent(evf, "PLAYER_MONEY")
check(gotEvent[1] == evf and gotEvent[2] == "PLAYER_MONEY",
  "onEvent receives the frame and the event name")

if failed > 0 then
  io.stderr:write("watch_events_spec: " .. failed .. " failure(s)\n")
  os.exit(1)
end
print("watch_events_spec: all checks passed")
