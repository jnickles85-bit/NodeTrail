-- whispers_filters_spec.lua — hide-from-default-chat (spec §12, §17,
-- amendment A6).
--
-- Pins:
--   F1  the filter registers only when hideFromDefaultChat == true AND not
--       restricted AND not rt.filtersDisabled (failsafe);
--   F2  the filter function is trivially `return true` (suppress) except the
--       one read A6 allows: specialFlags arg 6 "GM" / "DEV" => false. No
--       other argument changes the answer;
--   F3  CHAT_MSG_AFK and CHAT_MSG_DND are registered too (no half-hidden
--       state), together with the four whisper events;
--   F4  Sync never duplicate-registers; leaving hiding unregisters every event
--       and is idempotent;
--   F5  the filter-table write goes through securecall when the client has
--       it, and prefers ChatFrameUtil over the legacy ChatFrame_* globals;
--   F6  Sync runs at Enable, on /mpw hide, and on PLAYER_ENTERING_WORLD;
--       rt.isHidingWhispers reads the registration state.
--
-- Run from the repo root:  lua5.1 tests/whispers_filters_spec.lua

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

local H = dofile(root .. "/tests/support/whispers.lua")
local pkg, W = H.Load(root)
local Filters = W.Filters

-- ── F2: the filter function itself ──────────────────────────────────────────
check(Filters.DecidesHide(nil) == true, "no flag => suppress (return true)")
check(Filters.DecidesHide("") == true, "empty flag => suppress")
check(Filters.DecidesHide("AFK") == true, "AFK flag => suppress")
check(Filters.DecidesHide("DND") == true, "DND flag => suppress")
check(Filters.DecidesHide("COM") == true, "COM flag => suppress")
check(Filters.DecidesHide("GM") == false, "A6: a GM-flagged whisper is never hidden (return false)")
check(Filters.DecidesHide("DEV") == false, "A6: a DEV-flagged whisper is never hidden (return false)")

-- Triviality: the filter takes the message-event dispatch args
-- (frame, event, arg1..arg6) and answers from arg 8 (event arg 6, specialFlags)
-- alone — extra args and every other value change nothing.
local fn = Filters.ChatFilter
check(debug.getinfo(fn, "S").what == "Lua", "the filter is a plain Lua function")
check(fn(nil, "CHAT_MSG_WHISPER", "hi", "Bob", nil, nil, nil, nil) == true, "plain whisper => true")
check(fn(nil, "CHAT_MSG_WHISPER", "hi", "Bob", nil, nil, nil, "GM") == false, "arg 6 GM => false")
check(fn(nil, "CHAT_MSG_WHISPER", "hi", "Bob", nil, nil, nil, "DEV") == false, "arg 6 DEV => false")

-- ── F5: securecall routing + provider preference ────────────────────────────
local addCalls, removeCalls, secureCalls = {}, {}, {}
_G.securecall = function(target, ...)
  secureCalls[#secureCalls + 1] = target
  return target(...)
end
_G.ChatFrameUtil = {
  AddMessageEventFilter = function(eventName, filter)
    addCalls[#addCalls + 1] = { eventName = eventName, filter = filter, via = "ChatFrameUtil" }
  end,
  RemoveMessageEventFilter = function(eventName, filter)
    removeCalls[#removeCalls + 1] = { eventName = eventName, filter = filter, via = "ChatFrameUtil" }
  end,
}
_G.ChatFrame_AddMessageEventFilter = function(eventName, filter)
  addCalls[#addCalls + 1] = { eventName = eventName, filter = filter, via = "legacy" }
end
_G.ChatFrame_RemoveMessageEventFilter = function(eventName, filter)
  removeCalls[#removeCalls + 1] = { eventName = eventName, filter = filter, via = "legacy" }
end

check(Filters.IsAvailable() == true, "the filter API is available when ChatFrameUtil answers")

-- ── F1: registration control ────────────────────────────────────────────────
local rtOff = H.NewRuntime(W)
check(Filters.Sync(rtOff) == false, "hideFromDefaultChat off => Sync registers nothing")
check(#addCalls == 0, "no filter was added while hiding is off")
check(Filters.AreRegistered() == false, "filters are not registered while hiding is off")
check(rtOff.isHidingWhispers() == false, "rt.isHidingWhispers reads the registration state (off)")

local rtOn = H.NewRuntime(W, { settings = { hideFromDefaultChat = true } })
check(Filters.Sync(rtOn) == true, "hideFromDefaultChat on => Sync registers")
check(Filters.AreRegistered() == true, "filters are registered")
check(rtOn.isHidingWhispers() == true, "rt.isHidingWhispers reads the registration state (on)")

-- F3: every event, including AFK/DND (A6), through ChatFrameUtil + securecall.
local wantEvents = {
  CHAT_MSG_WHISPER = true, CHAT_MSG_WHISPER_INFORM = true,
  CHAT_MSG_BN_WHISPER = true, CHAT_MSG_BN_WHISPER_INFORM = true,
  CHAT_MSG_AFK = true, CHAT_MSG_DND = true,
}
local added = {}
for _, call in ipairs(addCalls) do
  added[call.eventName] = (added[call.eventName] or 0) + 1
  check(call.filter == Filters.ChatFilter, "the registered filter is the module's one filter function")
  check(call.via == "ChatFrameUtil", "ChatFrameUtil is preferred over the legacy globals")
end
for eventName in pairs(wantEvents) do
  check(added[eventName] == 1, "registered exactly once for " .. eventName .. " (got " .. tostring(added[eventName]) .. ")")
end
check(#addCalls == 6, "six events registered in total, got " .. #addCalls)
check(#secureCalls >= 6, "every filter-table write went through securecall")
local secureUsed = true
for index, target in ipairs(secureCalls) do
  if index <= 6 then
    secureUsed = secureUsed and secureCalls[index] == _G.ChatFrameUtil.AddMessageEventFilter
  end
end
check(secureUsed, "securecall wrapped ChatFrameUtil.AddMessageEventFilter itself")

-- F4: never duplicate-register; unregister is idempotent.
Filters.Sync(rtOn)
check(#addCalls == 6, "a second Sync with hiding on adds nothing (never duplicate-registers)")
check(Filters.Unregister() == true, "Unregister removes the filters")
check(#removeCalls == 6, "all six events were unregistered")
local removed = {}
for _, call in ipairs(removeCalls) do
  removed[call.eventName] = (removed[call.eventName] or 0) + 1
end
for eventName in pairs(wantEvents) do
  check(removed[eventName] == 1, "removed once for " .. eventName)
end
check(Filters.Unregister() == false, "a second Unregister is a no-op (idempotent)")
check(#removeCalls == 6, "no duplicate remove call")
check(Filters.AreRegistered() == false, "filters report unregistered")

-- Leaving hiding unregisters.
Filters.Sync(rtOn)
check(Filters.AreRegistered() == true, "re-registered for the next section")
rtOn.accountState.settings.hideFromDefaultChat = false
Filters.Sync(rtOn)
check(Filters.AreRegistered() == false, "turning hiding off unregisters on the next Sync")
check(rtOn.filtersRegistered == false, "rt.filtersRegistered follows")
check(#addCalls == 12, "six more adds happened on re-register (no duplicates accumulated)")

-- F1: restricted => no registration even with hiding on.
local rtRestricted = H.NewRuntime(W, { settings = { hideFromDefaultChat = true } })
rtRestricted.isRestricted = function() return true end
check(Filters.Sync(rtRestricted) == false, "a restricted client keeps the filters off")
check(Filters.AreRegistered() == false, "no filter registered while restricted")
rtRestricted.isRestricted = function() return false end
check(Filters.Sync(rtRestricted) == true, "the restriction lifting lets the filters register")

-- F1: failsafe-disabled => no registration even with hiding on.
local rtSafe = H.NewRuntime(W, { settings = { hideFromDefaultChat = true } })
rtSafe.filtersDisabled = true
check(Filters.Sync(rtSafe) == false, "rt.filtersDisabled keeps the filters off (failsafe)")
check(Filters.AreRegistered() == false, "no filter while the failsafe is in force")

-- Legacy fallback: without ChatFrameUtil the legacy globals are used.
_G.ChatFrameUtil = nil
local legacyOnly = H.NewRuntime(W, { settings = { hideFromDefaultChat = true } })
addCalls = {}
check(Filters.Sync(legacyOnly) == true, "Sync works with the legacy ChatFrame_* globals")
check(addCalls[1] ~= nil and addCalls[1].via == "legacy", "the legacy global was used when ChatFrameUtil is absent")
Filters.Unregister()

-- No API at all: Sync cannot register and says so.
_G.ChatFrame_AddMessageEventFilter = nil
_G.ChatFrame_RemoveMessageEventFilter = nil
check(Filters.IsAvailable() == false, "no filter API => IsAvailable false")
check(Filters.Sync(legacyOnly) == false, "without an API Sync registers nothing")
check(Filters.AreRegistered() == false, "filters stay off without the API")
_G.securecall = nil

-- ── F6: Sync on /mpw hide and on PLAYER_ENTERING_WORLD ──────────────────────
_G.ChatFrameUtil = {
  AddMessageEventFilter = function(eventName, filter)
    addCalls[#addCalls + 1] = { eventName = eventName, filter = filter, via = "ChatFrameUtil" }
  end,
  RemoveMessageEventFilter = function(eventName, filter)
    removeCalls[#removeCalls + 1] = { eventName = eventName, filter = filter, via = "ChatFrameUtil" }
  end,
}
addCalls = {}
_G.SlashCmdList = {}
local rtSlash = H.NewRuntime(W)
W.runtime = rtSlash
W.RegisterSlash()
check(SLASH_MPW1 == "/mpw", "the /mpw alias global is registered")
check(type(_G.SlashCmdList.MPW) == "function", "SlashCmdList holds the MPW handler")

W.Slash("hide on")
check(rtSlash.accountState.settings.hideFromDefaultChat == true, "/mpw hide on turns hiding on")
check(Filters.AreRegistered() == true, "/mpw hide on ran Filters.Sync (filters registered)")
check(pkg.printed[#pkg.printed] == "hide from default chat: on", "/mpw hide on prints the state")

W.Slash("hide off")
check(rtSlash.accountState.settings.hideFromDefaultChat == false, "/mpw hide off turns hiding off")
check(Filters.AreRegistered() == false, "/mpw hide off unregistered the filters")
check(pkg.printed[#pkg.printed] == "hide from default chat: off", "/mpw hide off prints the state")

W.Slash("hide") -- no argument: prints the current state, changes nothing
check(rtSlash.accountState.settings.hideFromDefaultChat == false, "bare /mpw hide changes nothing")
check(pkg.printed[#pkg.printed]:find("hide <on|off>", 1, true) ~= nil, "bare /mpw hide prints the usage")

-- PLAYER_ENTERING_WORLD re-syncs the filters (setting changed behind Sync's back).
rtSlash.accountState.settings.hideFromDefaultChat = true
check(Filters.AreRegistered() == false, "the setting alone does not register (Sync is the control)")
W.Ingest.Dispatch(rtSlash, "PLAYER_ENTERING_WORLD")
check(Filters.AreRegistered() == true, "PLAYER_ENTERING_WORLD runs Filters.Sync and registers")
rtSlash.accountState.settings.hideFromDefaultChat = false
W.Ingest.Dispatch(rtSlash, "PLAYER_ENTERING_WORLD")
check(Filters.AreRegistered() == false, "PLAYER_ENTERING_WORLD unregisters when hiding is off")

-- Unknown /mpw subcommand prints the help — one line per W.HELP_LINES entry
-- (the comm diagnostic line /mpw comm joined the list in the parity FOUNDATION
-- card, Dec 28 2026).
local printedBefore = #pkg.printed
W.Slash("nonsense")
check(#pkg.printed == printedBefore + #W.HELP_LINES and #W.HELP_LINES == 6,
  "an unknown /mpw subcommand prints the help (one line per HELP_LINES entry, 6)")
local printedComm = false
for index = printedBefore + 1, #pkg.printed do
  if pkg.printed[index]:find("/mpw comm", 1, true) then printedComm = true end
end
check(printedComm, "the help lists the /mpw comm diagnostic")
Filters.Unregister()
W.runtime = nil

-- ── B4-60d: IsAvailable requires Add AND Remove; Unregister checks Remove ───
do
  local savedUtil = _G.ChatFrameUtil
  local savedLegacyAdd = _G.ChatFrame_AddMessageEventFilter
  local savedLegacyRemove = _G.ChatFrame_RemoveMessageEventFilter
  _G.ChatFrame_AddMessageEventFilter = nil
  _G.ChatFrame_RemoveMessageEventFilter = nil

  _G.ChatFrameUtil = { AddMessageEventFilter = function() end }
  check(Filters.IsAvailable() == false,
    "B4-60d: IsAvailable is false when RemoveMessageEventFilter is missing")

  _G.ChatFrameUtil = { RemoveMessageEventFilter = function() end }
  check(Filters.IsAvailable() == false,
    "B4-60d: IsAvailable is false when AddMessageEventFilter is missing")

  _G.ChatFrameUtil = {
    AddMessageEventFilter = function() end,
    RemoveMessageEventFilter = function() end,
  }
  check(Filters.IsAvailable() == true,
    "B4-60d: IsAvailable is true when both Add and Remove exist")

  check(Filters.Register() == true and Filters.AreRegistered() == true,
    "B4-60d: Register succeeds with both APIs")
  _G.ChatFrameUtil = { AddMessageEventFilter = function() end }
  check(Filters.Unregister() == false and Filters.AreRegistered() == true,
    "B4-60d: Unregister returns false and stays registered when Remove fails")
  _G.ChatFrameUtil = {
    AddMessageEventFilter = function() end,
    RemoveMessageEventFilter = function() end,
  }
  check(Filters.Unregister() == true and Filters.AreRegistered() == false,
    "B4-60d: Unregister clears registered once Remove succeeds")

  _G.ChatFrameUtil = savedUtil
  _G.ChatFrame_AddMessageEventFilter = savedLegacyAdd
  _G.ChatFrame_RemoveMessageEventFilter = savedLegacyRemove
end

if failed == 0 then
  print(("whispers_filters_spec: ok (%d checks)"):format(checks))
else
  print(("whispers_filters_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
