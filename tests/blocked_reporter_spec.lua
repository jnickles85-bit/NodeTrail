-- blocked_reporter_spec.lua
--
-- The protected-action reporter in Core.lua prints one chat line when the
-- client refuses an addon call (ADDON_ACTION_BLOCKED / _FORBIDDEN), naming
-- the addon the client blamed. The old body led with the event name and
-- buried the blamed addon at the end:
--
--   MightiePack: ADDON_ACTION_BLOCKED: the client refused a protected call
--     — addon=Healium function=UNKNOWN()
--
-- On 2026-12-06 a real incident printed exactly that for Healium, and
-- players blamed MightiePack for it: the only name a skim catches is the
-- pack's own print prefix, while the line is the pack REPORTING another
-- addon's block. The body now leads with the blamed addon, and when the
-- blamed addon is MightiePack itself the line owns it just as plainly.
--
-- This spec drives the REAL guard frame's OnEvent handler from the real
-- Core.lua and pins the exact rendered line (prefix included) for all
-- four combinations: BLOCKED/FORBIDDEN x other-addon/MightiePack, with a
-- realistic function name and with the client's UNKNOWN() placeholder.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- ── chat capture ────────────────────────────────────────────────────
local chat = {}
DEFAULT_CHAT_FRAME = {
  AddMessage = function(_, m) chat[#chat + 1] = tostring(m) end,
}

-- ── frame harness (Core.lua creates an ADDON_LOADED frame and the
--    reporter guard frame; record both, find the guard by its events) ─
local frames = {}
CreateFrame = function()
  local f = { scripts = {}, events = {} }
  f.RegisterEvent = function(self, e) self.events[e] = true end
  f.UnregisterEvent = function(self, e) self.events[e] = nil end
  f.SetScript = function(self, n, fn) self.scripts[n] = fn end
  frames[#frames + 1] = f
  return f
end
SlashCmdList = {}
StaticPopupDialogs = {}
MightiePackDB = nil
NodeTrailDB = nil

-- ── load the real umbrella Core.lua ─────────────────────────────────
local pkg = {}
local chunk = assert(loadfile(root .. "/MightiePack/Core.lua"))
local ok, err = pcall(chunk, "MightiePack", pkg)
check(ok, "load Core.lua: " .. tostring(err))

-- The chat prefix comes from the theme's token (audit round 2, V-B): in
-- game the theme has loaded long before a blocked action can fire, so the
-- harness loads it into the same pkg before firing any event. The exact
-- rendered line asserted below is unchanged.
for _, path in ipairs({ "Modules/Touchstone/Constants.lua", "Theme.lua" }) do
  local c2 = assert(loadfile(root .. "/MightiePack/" .. path))
  local ok2, err2 = pcall(c2, "MightiePack", pkg)
  check(ok2, "load " .. path .. ": " .. tostring(err2))
end

local guard
for _, f in ipairs(frames) do
  if f.events["ADDON_ACTION_BLOCKED"] and f.events["ADDON_ACTION_FORBIDDEN"] then
    guard = f
  end
end
check(guard ~= nil, "a frame registered both blocked-action events")
check(guard and type(guard.scripts.OnEvent) == "function",
  "the guard frame carries an OnEvent handler")

local PREFIX = "|cff33ff99MightiePack|r: "
local function fire(event, who, what)
  for i = #chat, 1, -1 do chat[i] = nil end
  local ok2, err2 = pcall(guard.scripts.OnEvent, guard, event, who, what)
  check(ok2, "fire " .. event .. ": " .. tostring(err2))
  check(#chat == 1, "exactly one line printed for " .. event
    .. " (got " .. #chat .. ")")
  return chat[1]
end

if guard and type(guard.scripts.OnEvent) == "function" then
  -- BLOCKED x other addon — the 2026-12-06 Healium incident, verbatim shape.
  local line = fire("ADDON_ACTION_BLOCKED", "Healium", "UNKNOWN()")
  check(line == PREFIX
    .. "Healium was blocked by the client — a protected call was refused "
    .. "(function UNKNOWN()). MightiePack is only reporting this; "
    .. "the blocked addon is Healium. [ADDON_ACTION_BLOCKED]",
    "BLOCKED x other addon leads with the culprit: " .. tostring(line))

  -- BLOCKED x MightiePack — the pack owns its own block, no deflection.
  line = fire("ADDON_ACTION_BLOCKED", "MightiePack", "OpenAllBags")
  check(line == PREFIX
    .. "MightiePack was blocked by the client — a protected call was "
    .. "refused (function OpenAllBags). That block is ours. "
    .. "[ADDON_ACTION_BLOCKED]",
    "BLOCKED x MightiePack owns the block: " .. tostring(line))

  -- FORBIDDEN x other addon, realistic function name passes through.
  line = fire("ADDON_ACTION_FORBIDDEN", "Healium", "CastSpellByName")
  check(line == PREFIX
    .. "Healium was blocked by the client — a protected call was refused "
    .. "(function CastSpellByName). MightiePack is only reporting this; "
    .. "the blocked addon is Healium. [ADDON_ACTION_FORBIDDEN]",
    "FORBIDDEN x other addon leads with the culprit: " .. tostring(line))

  -- FORBIDDEN x MightiePack, UNKNOWN() passes through unchanged.
  line = fire("ADDON_ACTION_FORBIDDEN", "MightiePack", "UNKNOWN()")
  check(line == PREFIX
    .. "MightiePack was blocked by the client — a protected call was "
    .. "refused (function UNKNOWN()). That block is ours. "
    .. "[ADDON_ACTION_FORBIDDEN]",
    "FORBIDDEN x MightiePack owns the block: " .. tostring(line))

  -- The blamed addon leads the BODY: the first addon name a skim meets
  -- after the pack's print prefix is the culprit, never the event name.
  line = fire("ADDON_ACTION_BLOCKED", "Healium", "SetPoint")
  local body = line:sub(#PREFIX + 1)
  check(body:sub(1, 7) == "Healium",
    "body opens with the blamed addon: " .. tostring(body))

  -- O6: one line per distinct (culprit, what, event) triple, per session.
  -- The client can fire the same block on every frame while the player
  -- holds a key; the reporter must not become the flood it reports.
  local function fireRaw(event, who, what)
    for i = #chat, 1, -1 do chat[i] = nil end
    local okR, errR = pcall(guard.scripts.OnEvent, guard, event, who, what)
    check(okR, "fireRaw " .. event .. ": " .. tostring(errR))
    return #chat
  end
  check(fireRaw("ADDON_ACTION_BLOCKED", "RepeatAddon", "RepeatFn") == 1,
    "O6: the first firing of a triple prints once")
  check(fireRaw("ADDON_ACTION_BLOCKED", "RepeatAddon", "RepeatFn") == 0,
    "O6: the repeated triple is not printed again")
  check(fireRaw("ADDON_ACTION_BLOCKED", "RepeatAddon", "OtherFn") == 1,
    "O6: a different function in the same addon still prints")
  check(fireRaw("ADDON_ACTION_FORBIDDEN", "RepeatAddon", "RepeatFn") == 1,
    "O6: the same function under the other event still prints")
  check(fireRaw("ADDON_ACTION_BLOCKED", "RepeatAddon", "RepeatFn") == 0,
    "O6: the first triple stays quiet after the later ones printed")
end

if failed > 0 then
  io.stderr:write(("blocked_reporter_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("blocked_reporter_spec: ok")
