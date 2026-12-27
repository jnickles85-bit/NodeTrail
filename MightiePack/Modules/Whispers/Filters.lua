-- MightiePack / Modules / Whispers / Filters.lua
--
-- Hide-from-default-chat (spec §12). Ported from WhisperMessenger v2.2.5
-- Core/Bootstrap/ChatFilters.lua + ChatFilters/FilterApi.lua.
--
-- The load-bearing rule is TRIVIAL FILTERS, REGISTER/UNREGISTER CONTROL:
--   * A filter function is literally `return true` (suppress). It never
--     inspects arguments, calls an API or writes a table — any addon code
--     executing inside a ChatFrame message filter taints the secure chat
--     context, and a tainted pass-through can crash SetLastTellTarget on
--     secret strings (upstream comment ChatFilters.lua:20-25).
--   * A6 is the ONE read allowed inside the filter: the event's `specialFlags`
--     argument (arg 6 — a never-secret plain string: "GM", "DEV", "AFK",
--     "DND", "COM"). GM / DEV lines are NEVER hidden: return false for them,
--     true otherwise. No other argument is read.
--   * Events hidden: the four whisper events AND CHAT_MSG_AFK / CHAT_MSG_DND
--     (A6 — no half-hidden state: the status lines go too).
--   * Sync() registers iff settings.hideFromDefaultChat == true AND not
--     restricted AND not rt.filtersDisabled AND the client filter API exists.
--     Never duplicate-registers; unregister is idempotent. Sync runs at
--     Enable, on /wm hide, on setting change, and on PLAYER_ENTERING_WORLD.

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Filters = {}
W.Filters = Filters

Filters.EVENTS = {
  "CHAT_MSG_WHISPER",
  "CHAT_MSG_WHISPER_INFORM",
  "CHAT_MSG_BN_WHISPER",
  "CHAT_MSG_BN_WHISPER_INFORM",
  "CHAT_MSG_AFK",
  "CHAT_MSG_DND",
}

local registered = false
local registeredAdd, registeredRemove = nil, nil

-- ── FilterApi: Blizzard filter-table mutations through securecall ───────────
-- ChatFrameUtil is the current API; the ChatFrame_* globals are the legacy
-- aliases. The write must happen inside Blizzard's own function body.
local function secureCallBlizzard(fn, ...)
  local securecall = rawget(_G, "securecall")
  if type(securecall) == "function" then
    return securecall(fn, ...)
  end
  return fn(...)
end

local function resolveFilterFn(utilName, globalName)
  local util = rawget(_G, "ChatFrameUtil")
  if type(util) == "table" and type(util[utilName]) == "function" then
    return util[utilName]
  end
  local legacy = rawget(_G, globalName)
  if type(legacy) == "function" then
    return legacy
  end
  return nil
end

function Filters.IsAvailable()
  return resolveFilterFn("AddMessageEventFilter", "ChatFrame_AddMessageEventFilter") ~= nil
end

function Filters.Add(eventName, fn)
  local target = resolveFilterFn("AddMessageEventFilter", "ChatFrame_AddMessageEventFilter")
  if not target then
    return false
  end
  secureCallBlizzard(target, eventName, fn)
  return true
end

function Filters.Remove(eventName, fn)
  local target = resolveFilterFn("RemoveMessageEventFilter", "ChatFrame_RemoveMessageEventFilter")
  if not target then
    return false
  end
  secureCallBlizzard(target, eventName, fn)
  return true
end

-- ── The one filter function ─────────────────────────────────────────────────
-- Callback args: (frame, event, arg1 text, arg2 playerName, arg3, arg4, arg5,
-- arg6 specialFlags). `specialFlags` is the ONLY argument read (A6).
local function chatFilter(_, _, _, _, _, _, _, specialFlags)
  if specialFlags == "GM" or specialFlags == "DEV" then
    return false
  end
  return true
end
Filters.ChatFilter = chatFilter

-- Exposed for the spec: what the filter answers for a given specialFlags.
function Filters.DecidesHide(specialFlags)
  return chatFilter(nil, "CHAT_MSG_WHISPER", nil, nil, nil, nil, nil, specialFlags)
end

-- ── Registration control ────────────────────────────────────────────────────
function Filters.AreRegistered()
  return registered == true
end

local function registerAll()
  if registered then
    return false
  end
  if not Filters.IsAvailable() then
    return false
  end
  for _, eventName in ipairs(Filters.EVENTS) do
    Filters.Add(eventName, chatFilter)
  end
  registered = true
  registeredAdd, registeredRemove = chatFilter, chatFilter
  return true
end

local function unregisterAll()
  if not registered then
    return false
  end
  -- Unregister is idempotent: every Remove is attempted even if one is a
  -- no-op on this client.
  for _, eventName in ipairs(Filters.EVENTS) do
    Filters.Remove(eventName, registeredRemove or chatFilter)
  end
  registered = false
  registeredAdd, registeredRemove = nil, nil
  return true
end
Filters.Register = registerAll
Filters.Unregister = unregisterAll

function Filters.IsRestricted(rt)
  if type(rt) ~= "table" or type(rt.isRestricted) ~= "function" then
    return false
  end
  local ok, restricted = pcall(rt.isRestricted)
  if not ok then
    return true
  end
  return restricted == true or restricted == "restricted"
end

-- Sync(): register iff hiding is on AND not restricted AND not failsafe
-- disabled. Returns whether the filters are on afterwards.
function Filters.Sync(rt)
  local settings = type(rt) == "table" and type(rt.accountState) == "table" and rt.accountState.settings or nil
  local wantsHide = type(settings) == "table" and settings.hideFromDefaultChat == true
  local allowed = wantsHide and not Filters.IsRestricted(rt) and not (type(rt) == "table" and rt.filtersDisabled == true)
  if allowed then
    registerAll()
  else
    unregisterAll()
  end
  if type(rt) == "table" then
    rt.filtersRegistered = registered == true
  end
  return registered == true
end
