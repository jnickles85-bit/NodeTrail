-- whispers_enable_spec.lua — module registration, the standalone guard, the
-- stores and the Enable sequence (spec §3, §5, §6, §9, §15, §17, amendments
-- A4 / A5 / A8).
--
-- Pins:
--   N1  A5 — the TOC declares MightiePackWhisperDB / MightiePackWhisperCharDB
--       (never bare WhisperDB / WhisperCharDB), and the 11 engine files load
--       in the §4 order; Modules.lua registers Whispers after OnTheGrind;
--       pkg.moduleDefaults has Whispers = true;
--   N2  a fresh install gets Whispers = true; a saved false is never
--       overwritten (real pkg.GetSettings from MightiePack/Core.lua);
--   N3  standalone guard: present OR unknown => def.inert = true, Enable
--       returns false, and NOTHING is built (no store, no event frame, no
--       slash). Detection is the enumeration-based folder test — IsAddOnLoaded
--       answering false does not fool it;
--   N4  corrupt stores are preserved under `_corrupt`, printed once, reset;
--   N5  store.conversations IS MightiePackWhisperDB.conversations (alias, not
--       a copy); ExpireAll runs at Enable; the event frame registers the 11
--       ingest events; /mpw registers; Filters.Sync runs;
--   N6  fill-only-nil: a saved false / a saved setting survives Enable;
--       a fresh store gets the §5 defaults (hide off, 200 / 100 / 30 days);
--   N7  A8 — sound coupling (effective playSoundOnWhisper);
--   N8  A4 — the runtime has no isLocked / queue predicate; isChatLocked is
--       the combat lockdown;
--   N9  rt shape (§6) + onConversationRemoved clears the per-chat session
--       state and the active key;
--   N10 /mpw: bare toggles, perf prints the counters, reply with no whispers
--       says so, clear removes the active conversation;
--   N11 Transport.ProbeApis reports the 71619 probe-2 surfaces.
--
-- Run from the repo root:  lua5.1 tests/whispers_enable_spec.lua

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

local function readFile(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local content = f:read("*a")
  f:close()
  return content
end

local H = dofile(root .. "/tests/support/whispers.lua")

-- ── N1: TOC + Modules.lua + moduleDefaults ──────────────────────────────────
local toc = readFile(root .. "/MightiePack/MightiePack.toc") or ""
local savedVars = toc:match("## SavedVariables: ([^\r\n]+)") or ""
local savedVarsChar = toc:match("## SavedVariablesPerCharacter: ([^\r\n]+)") or ""
check(savedVars:find("MightiePackWhisperDB", 1, true) ~= nil,
  "A5: the TOC SavedVariables names MightiePackWhisperDB")
check(savedVarsChar:find("MightiePackWhisperCharDB", 1, true) ~= nil,
  "A5: the TOC SavedVariablesPerCharacter names MightiePackWhisperCharDB")
check(savedVars:find("WhisperDB", 1, true) == nil or savedVars:find("MightiePackWhisperDB", 1, true) ~= nil,
  "A5: no bare WhisperDB is declared")
for field in savedVars:gmatch("[^,]+") do
  local name = field:match("^%s*(.-)%s*$")
  check(name ~= "WhisperDB", "A5: the bare name WhisperDB is NOT in SavedVariables")
end
for field in savedVarsChar:gmatch("[^,]+") do
  local name = field:match("^%s*(.-)%s*$")
  check(name ~= "WhisperCharDB", "A5: the bare name WhisperCharDB is NOT in SavedVariablesPerCharacter")
end

local tocLines = {}
for line in toc:gmatch("[^\r\n]+") do
  local trimmed = line:match("^%s*(.-)%s*$")
  if trimmed ~= "" and not trimmed:match("^#") and trimmed:match("%.lua$") then
    tocLines[#tocLines + 1] = trimmed
  end
end
local tocIndex = {}
for index, entry in ipairs(tocLines) do
  tocIndex[entry] = index
end
local WHISPER_ORDER = {
  "Modules/Whispers/Identity.lua",
  -- Card 4: the mention detector loads right after Identity, before the
  -- modules (Store/Ingest/Window) that paint and flag mentions.
  "Modules/Whispers/Mention.lua",
  "Modules/Whispers/TextLimits.lua",
  "Modules/Whispers/MessageSplit.lua",
  "Modules/Whispers/Retention.lua",
  -- Moderation (Dec 29 2026): blocks and keyword rules load after Retention
  -- (whose caps they apply) and before Store / Ingest / Core / Window, which
  -- read it.
  "Modules/Whispers/Moderation.lua",
  "Modules/Whispers/Store.lua",
  "Modules/Whispers/Transport.lua",
  -- WhisperMessenger parity FOUNDATION (Dec 28 2026): the comm channel loads
  -- right after the resolver it speaks through and before Pending/Ingest/Send,
  -- which call it (Send announces a wire id, Ingest pairs/merges on the way in).
  "Modules/Whispers/Comm.lua",
  -- Bundle A-2: the /who lookup + presence frame loads beside the comm channel,
  -- before Pending/Ingest/Send — the window and Core.Enable call it.
  "Modules/Whispers/Who.lua",
  "Modules/Whispers/Pending.lua",
  "Modules/Whispers/Ingest.lua",
  "Modules/Whispers/Send.lua",
  "Modules/Whispers/Filters.lua",
  "Modules/Whispers/Core.lua",
  -- WhisperMessenger parity Card 1: the context menu's game actions + model.
  "Modules/Whispers/Actions.lua",
  -- Bundle B: the emoji palette's data + insert maths, beside the window
  -- that draws it.
  "Modules/Whispers/Emoji.lua",
  -- P1b ships the window immediately after the core that binds it.
  "Modules/Whispers/Window.lua",
}
for index, entry in ipairs(WHISPER_ORDER) do
  check(tocIndex[entry] ~= nil, "the TOC lists " .. entry)
  if index > 1 and tocIndex[entry] ~= nil and tocIndex[WHISPER_ORDER[index - 1]] ~= nil then
    check(tocIndex[entry] == tocIndex[WHISPER_ORDER[index - 1]] + 1,
      entry .. " loads immediately after " .. WHISPER_ORDER[index - 1] .. " (spec §4 order)")
  end
  local exists = readFile(root .. "/MightiePack/" .. entry) ~= nil
  check(exists, "the shipped file exists: " .. entry)
end
check(tocIndex["Modules/Whispers/Window.lua"] ~= nil, "Window.lua ships with P1b, right after Core.lua")
check(tocIndex["Modules/Whispers/Protocol.lua"] == nil, "no Protocol.lua ships in P1 (A3: WMRX is P2)")
check(readFile(root .. "/MightiePack/Modules/Whispers/LICENSE_WHISPERS") ~= nil,
  "the notices file ships in the module (LICENSE_WHISPERS)")

local modulesSrc = readFile(root .. "/MightiePack/Modules.lua") or ""
local whispersAt = modulesSrc:find('RegisterModule%("Whispers"')
check(whispersAt ~= nil, "Modules.lua registers the Whispers module")
local onTheGrindAt = modulesSrc:find('RegisterModule%("OnTheGrind"')
check(onTheGrindAt ~= nil and whispersAt ~= nil and whispersAt > onTheGrindAt,
  "Whispers is registered after OnTheGrind")

-- ── N2: the pack's settings defaults (real Core.lua + Modules.lua) ──────────
_G.SlashCmdList = {}
_G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
local packPkg = {}
for _, rel in ipairs({ "Core.lua", "Modules.lua" }) do
  local chunk, err = loadfile(root .. "/MightiePack/" .. rel)
  check(chunk ~= nil, "loadfile " .. rel .. ": " .. tostring(err))
  if chunk then
    local ok, loadErr = pcall(chunk, "MightiePack", packPkg)
    check(ok, "load " .. rel .. ": " .. tostring(loadErr))
  end
end
check(packPkg.moduleDefaults and packPkg.moduleDefaults.Whispers == true,
  "pkg.moduleDefaults has Whispers = true (module on by default)")
check(packPkg.modules and packPkg.modules.Whispers ~= nil, "pkg.modules carries Whispers")
check(packPkg.modules and packPkg.modules.Whispers.inertWord ~= nil,
  "the module declares its inert word for the Pack Settings row")

_G.MightiePackDB = nil
local settingsFresh = packPkg.GetSettings()
check(settingsFresh.modules.Whispers == true, "a fresh install gets Whispers = true")
_G.MightiePackDB = { modules = { Whispers = false } }
local settingsSaved = packPkg.GetSettings()
check(settingsSaved.modules.Whispers == false, "a saved false is never forced back on")
check(packPkg.IsModuleEnabled("Whispers") == false, "IsModuleEnabled follows the saved false")
_G.MightiePackDB = { modules = { Whispers = true } }
check(packPkg.IsModuleEnabled("Whispers") == true, "IsModuleEnabled follows the saved true")

-- ── The stub client for the Enable scenarios ────────────────────────────────
local createdFrames = {}
_G.CreateFrame = function(kind)
  local frame = { kind = kind, events = {}, scripts = {} }
  function frame.RegisterEvent(self, eventName)
    self.events[eventName] = true
  end
  function frame.UnregisterEvent(self, eventName)
    self.events[eventName] = nil
  end
  function frame.SetScript(self, scriptName, fn)
    self.scripts[scriptName] = fn
  end
  createdFrames[#createdFrames + 1] = frame
  return frame
end
-- WhisperMessenger parity FOUNDATION (Dec 28 2026): Enable builds TWO frames —
-- the chat ingest frame (CHAT_MSG_WHISPER …, created first) and the comm
-- channel's own frame (CHAT_MSG_ADDON / BN_CHAT_MSG_ADDON /
-- ADDON_RESTRICTION_STATE_CHANGED). The ingest frame stays createdFrames[1];
-- a second Enable must add none of either.
local function ingestFrameCount()
  local n = 0
  for _, frame in ipairs(createdFrames) do
    if type(frame.events) == "table" and frame.events["CHAT_MSG_WHISPER"] == true then
      n = n + 1
    end
  end
  return n
end
local function commFrame()
  for _, frame in ipairs(createdFrames) do
    if type(frame.events) == "table" and frame.events["CHAT_MSG_ADDON"] == true then
      return frame
    end
  end
  return nil
end
local combat = false
_G.InCombatLockdown = function() return combat end
_G.GetRealmName = function() return "Testrealm" end
_G.UnitName = function() return "Tester" end
_G.UnitClass = function() return "Mage", "MAGE" end
_G.UnitGUID = function() return "Player-1-1" end
_G.BNGetInfo = function() return 14 end
_G.time = function() return 1700000000 end

local function resetClient()
  createdFrames = {}
  _G.SlashCmdList = {}
  _G.SLASH_MPW1 = nil
  _G.SLASH_WM1 = nil
  _G.MightiePackWhisperDB = nil
  _G.MightiePackWhisperCharDB = nil
end

local function installAddons(names)
  _G.C_AddOns = {
    GetNumAddOns = function() return #names end,
    GetAddOnName = function(index) return names[index] end,
  }
end

-- ── N3: the standalone guard (enumeration-based, never IsAddOnLoaded) ───────
resetClient()
installAddons({ "MightiePack", "WhisperMessenger", "BugSack" })
_G.IsAddOnLoaded = function() return false end -- must NOT be consulted
local pkgPresent, WPresent = H.Load(root)
local defPresent = {}
check(WPresent.Enable(defPresent) == false, "Enable returns false when the standalone folder is present")
check(defPresent.inert == true, "def.inert is set when the standalone folder is present")
check(createdFrames[1] == nil, "no event frame is created when inert")
check(_G.MightiePackWhisperDB == nil, "no account store is created when inert")
check(_G.SLASH_MPW1 == nil and _G.SLASH_WM1 == nil,
  "no /mpw (or dead /wm) slash is registered when inert")
check(WPresent.runtime == nil, "no runtime is built when inert")
check(WPresent.detection ~= nil and WPresent.detection.present == true, "the detection record says present")
check(WPresent.detection.path:find("GetAddOnName", 1, true) ~= nil,
  "detection came from the installed-addon enumeration, got " .. tostring(WPresent.detection.path))
local printedInert = false
for _, msg in ipairs(pkgPresent.printed) do
  if msg:find("standalone WhisperMessenger", 1, true) and msg:find("Remove that folder", 1, true) then
    printedInert = true
  end
end
check(printedInert, "the inert message tells the player to remove the standalone folder, then reload")

-- Legacy globals enumeration (GetNumAddOns / GetAddOnName without C_AddOns).
resetClient()
_G.C_AddOns = nil
_G.GetNumAddOns = function() return 2 end
_G.GetAddOnName = function(i) return i == 1 and "MightiePack" or "WhisperMessenger" end
local pkgLegacy, WLegacy = H.Load(root)
local defLegacy = {}
check(WLegacy.Enable(defLegacy) == false and defLegacy.inert == true,
  "the legacy GetNumAddOns/GetAddOnName enumeration detects the standalone too")
_G.GetNumAddOns, _G.GetAddOnName = nil, nil

-- No detector at all => unknown => inert (never a guess).
resetClient()
_G.C_AddOns = nil
_G.GetAddOnInfo = nil
local pkgUnknown, WUnknown = H.Load(root)
local defUnknown = {}
check(WUnknown.Enable(defUnknown) == false, "Enable returns false when detection is unknown")
check(defUnknown.inert == true, "def.inert is set when detection is unknown")
check(WUnknown.detection ~= nil and WUnknown.detection.path == "unknown", "the detection records 'unknown'")
check(createdFrames[1] == nil, "no event frame when detection is unknown")
local printedUnknown = false
for _, msg in ipairs(pkgUnknown.printed) do
  if msg:find("could not tell", 1, true) then
    printedUnknown = true
  end
end
check(printedUnknown, "the unknown-detection message says so")

-- C_AddOns.DoesAddOnExist answers when there is no enumeration.
resetClient()
_G.C_AddOns = { DoesAddOnExist = function(name) return name == "WhisperMessenger" end }
local pkgExist, WExist = H.Load(root)
local defExist = {}
check(WExist.Enable(defExist) == false and defExist.inert == true, "DoesAddOnExist answers present")
check(WExist.detection.path == "C_AddOns.DoesAddOnExist", "the provider is recorded")
_G.C_AddOns = { DoesAddOnExist = function() return false end }
local pkgExistOff, WExistOff = H.Load(root)
local defExistOff = {}
check(WExistOff.Enable(defExistOff) == true, "DoesAddOnExist answering false lets the module start")
check(WExistOff.detection.path == "C_AddOns.DoesAddOnExist", "the provider is recorded on the start too")

-- GetAddOnInfo is the third provider.
resetClient()
_G.C_AddOns = nil
_G.GetAddOnInfo = function(name) return name == "WhisperMessenger" and "WhisperMessenger" or nil end
local pkgInfo, WInfo = H.Load(root)
local defInfo = {}
check(WInfo.Enable(defInfo) == false and defInfo.inert == true, "GetAddOnInfo answers present")
check(WInfo.detection.path == "GetAddOnInfo", "the GetAddOnInfo provider is recorded")
_G.GetAddOnInfo = nil

-- ── N4: corruption guards ───────────────────────────────────────────────────
resetClient()
installAddons({ "MightiePack" })
_G.MightiePackWhisperDB = "not a table"
_G.MightiePackWhisperCharDB = 42
local pkgCorrupt, WCorrupt = H.Load(root)
local defCorrupt = {}
check(WCorrupt.Enable(defCorrupt) == true, "Enable survives corrupt stores and starts")
check(type(_G.MightiePackWhisperDB) == "table", "the corrupt account store was reset to a table")
check(_G.MightiePackWhisperDB._corrupt == "not a table",
  "the old account value is preserved under MightiePackWhisperDB._corrupt")
check(type(_G.MightiePackWhisperCharDB) == "table", "the corrupt character store was reset to a table")
check(_G.MightiePackWhisperCharDB._corrupt == 42,
  "the old character value is preserved under MightiePackWhisperCharDB._corrupt")
local printedCorrupt = 0
for _, msg in ipairs(pkgCorrupt.printed) do
  if msg:find("was not a table", 1, true) then
    printedCorrupt = printedCorrupt + 1
  end
end
check(printedCorrupt == 2, "both corrupt stores were reported once each, got " .. printedCorrupt)

-- A corrupt conversations sub-table is preserved too and the history reset.
resetClient()
installAddons({ "MightiePack" })
_G.MightiePackWhisperDB = { conversations = "broken", settings = {} }
local pkgSub, WSub = H.Load(root)
local defSub = {}
check(WSub.Enable(defSub) == true, "Enable survives a corrupt conversations sub-table")
check(type(_G.MightiePackWhisperDB.conversations) == "table", "conversations was reset to a table")
check(type(_G.MightiePackWhisperDB._corrupt) == "table"
  and _G.MightiePackWhisperDB._corrupt.conversations == "broken",
  "the old conversations value is kept under _corrupt.conversations")

-- ── F2: malformed saved conversation records (Ruth's #439 audit F2) ─────────
-- A conversation record that is not a table, or a table with no messages
-- table, must not raise inside Enable's ExpireAll: it is kept under
-- _corrupt.conversationRecords, dropped from the history, reported once — and
-- the module still enables fully (event frame, /mpw, filters).
resetClient()
installAddons({ "MightiePack" })
_G.ChatFrameUtil = {
  AddMessageEventFilter = function() end,
  RemoveMessageEventFilter = function() end,
}
_G.MightiePackWhisperDB = {
  schemaVersion = 1,
  conversations = {
    ["wow::WOW::nomsg"] = { displayName = "NoMsg" },
    ["wow::WOW::string"] = "garbage",
    ["wow::WOW::badmsg"] = { displayName = "BadMsg", messages = "oops", lastActivityAt = 1700000000 - 60 },
    ["wow::WOW::good"] = { messages = { { id = "9", direction = "in", kind = "user", text = "kept", sentAt = 1700000000 - 60, channel = "WOW" } }, unreadCount = 0, unreadActivityCount = 0, lastActivityAt = 1700000000 - 60, conversationKey = "wow::WOW::good", channel = "WOW", displayName = "Good" },
  },
  settings = { hideFromDefaultChat = true },
}
_G.MightiePackWhisperCharDB = { window = {} }
local pkgBadRec, WBadRec = H.Load(root)
local defBadRec = {}
local okEnable, enableResult = pcall(WBadRec.Enable, defBadRec)
check(okEnable, "F2: Enable does not raise over malformed saved conversation records: " .. tostring(enableResult))
check(okEnable and enableResult == true, "F2: Enable reports success over malformed records")
local badRT = WBadRec.runtime
check(badRT ~= nil, "F2: the runtime was built")
check(okEnable and _G.MightiePackWhisperDB.conversations["wow::WOW::nomsg"] == nil
  and _G.MightiePackWhisperDB.conversations["wow::WOW::string"] == nil
  and _G.MightiePackWhisperDB.conversations["wow::WOW::badmsg"] == nil,
  "F2: the malformed records were dropped from the history")
check(okEnable and _G.MightiePackWhisperDB.conversations["wow::WOW::good"] ~= nil
  and #_G.MightiePackWhisperDB.conversations["wow::WOW::good"].messages == 1,
  "F2: the well-formed conversation survived")
check(okEnable and type(_G.MightiePackWhisperDB._corrupt) == "table"
  and type(_G.MightiePackWhisperDB._corrupt.conversationRecords) == "table"
  and type(_G.MightiePackWhisperDB._corrupt.conversationRecords["wow::WOW::nomsg"]) == "table"
  and _G.MightiePackWhisperDB._corrupt.conversationRecords["wow::WOW::string"] == "garbage"
  and type(_G.MightiePackWhisperDB._corrupt.conversationRecords["wow::WOW::badmsg"]) == "table"
  and _G.MightiePackWhisperDB._corrupt.conversationRecords["wow::WOW::badmsg"].messages == "oops",
  "F2: the malformed records are quarantined under _corrupt.conversationRecords")
local printedBadRec = false
for _, msg in ipairs(pkgBadRec.printed) do
  if msg:find("malformed", 1, true) then printedBadRec = true end
end
check(printedBadRec, "F2: the malformed records were reported")
check(okEnable and badRT ~= nil and badRT.eventFrame ~= nil and createdFrames[1] ~= nil,
  "F2: the event frame was created at Enable")
check(okEnable and createdFrames[1] ~= nil and createdFrames[1].events["CHAT_MSG_WHISPER"] == true
  and createdFrames[1].events["CHAT_MSG_SYSTEM"] == true,
  "F2: the event frame registered the ingest events")
check(okEnable and _G.SlashCmdList.MPW ~= nil and _G.SLASH_MPW1 == "/mpw", "F2: /mpw was registered")
check(okEnable and badRT ~= nil and badRT.filtersRegistered == true, "F2: Filters.Sync ran at Enable (hide on)")
check(WBadRec.Enable(defBadRec) == true and ingestFrameCount() == 1 and #createdFrames == 3,
  "F2: a second Enable is idempotent (no half-enabled runtime — ingest + comm + who)")

-- A malformed record met at run time (an append into it) is quarantined the
-- same way and the line lands in a fresh record, never a raise.
_G.MightiePackWhisperDB.conversations["wow::WOW::late"] = { displayName = "Late" }
local okLate, lateErr = pcall(WBadRec.Store.AppendIncoming, badRT.store, "wow::WOW::late", {
  id = "late1", direction = "in", kind = "user", text = "after the bad record", sentAt = 1700000000 - 5, channel = "WOW",
}, false)
check(okLate, "F2: an append into a malformed record does not raise: " .. tostring(lateErr))
local lateConv = WBadRec.Store.Find(badRT.store, "wow::WOW::late")
check(lateConv ~= nil and type(lateConv.messages) == "table" and #lateConv.messages == 1
  and lateConv.messages[1].text == "after the bad record",
  "F2: the appended line landed in a fresh record")
check(type(_G.MightiePackWhisperDB._corrupt.conversationRecords["wow::WOW::late"]) == "table",
  "F2: the run-time malformed record is kept under _corrupt.conversationRecords")
_G.ChatFrameUtil = nil

-- ── F3: W-01 — non-table message entries at Enable + the Enable ordering ───
-- (Whispers audit at 6af4e22, blocker W-01.) A saved conversation whose
-- messages array holds a non-table entry passes the record-level check, then
-- raises inside the Enable-time ExpireAll. Enable must complete fully with the
-- bad entries quarantined under _corrupt (never silently dropped, valid lines
-- kept); and W.runtime must only be published once Enable has fully
-- succeeded, so a failed Enable stays retryable.
resetClient()
installAddons({ "MightiePack" })
_G.ChatFrameUtil = {
  AddMessageEventFilter = function() end,
  RemoveMessageEventFilter = function() end,
}
local ENTRY_KEY = "wow::WOW::truncated"
_G.MightiePackWhisperDB = {
  schemaVersion = 1,
  conversations = {
    [ENTRY_KEY] = {
      conversationKey = ENTRY_KEY,
      channel = "WOW",
      displayName = "Truncated",
      unreadCount = 0,
      unreadActivityCount = 0,
      lastActivityAt = 1700000000 - 60,
      messages = {
        { id = "t1", direction = "in", kind = "user", text = "kept line", sentAt = 1700000000 - 60, channel = "WOW", lineID = 1 },
        "garbage",
        42,
      },
    },
  },
  settings = { hideFromDefaultChat = true },
}
_G.MightiePackWhisperCharDB = { window = {} }
local pkgEntry, WEntry = H.Load(root)
local defEntry = {}
local okEntryEnable, entryResult = pcall(WEntry.Enable, defEntry)
check(okEntryEnable, "W-01: Enable does not raise over non-table message entries: " .. tostring(entryResult))
check(okEntryEnable and entryResult == true, "W-01: Enable reports success with the bad entries quarantined")
local entryRT = WEntry.runtime
check(entryRT ~= nil, "W-01: the runtime was built")
local entryConv = okEntryEnable and _G.MightiePackWhisperDB.conversations[ENTRY_KEY]
check(okEntryEnable and entryConv ~= nil and #entryConv.messages == 1
  and entryConv.messages[1].text == "kept line",
  "W-01: the valid line survived and only the non-table entries were removed")
check(okEntryEnable and type(_G.MightiePackWhisperDB._corrupt) == "table"
  and type(_G.MightiePackWhisperDB._corrupt.messageEntries) == "table"
  and type(_G.MightiePackWhisperDB._corrupt.messageEntries[ENTRY_KEY]) == "table"
  and #_G.MightiePackWhisperDB._corrupt.messageEntries[ENTRY_KEY] == 2
  and _G.MightiePackWhisperDB._corrupt.messageEntries[ENTRY_KEY][1] == "garbage"
  and _G.MightiePackWhisperDB._corrupt.messageEntries[ENTRY_KEY][2] == 42,
  "W-01: the bad entries are quarantined under _corrupt.messageEntries in order")
local printedEntry = false
for _, msg in ipairs(pkgEntry.printed) do
  if msg:find("malformed message", 1, true) then printedEntry = true end
end
check(printedEntry, "W-01: the malformed message entries were reported once")
check(okEntryEnable and entryRT.eventFrame ~= nil and createdFrames[1] ~= nil
  and createdFrames[1].events["CHAT_MSG_WHISPER"] == true,
  "W-01: the event frame was created and the ingest events registered")
check(okEntryEnable and _G.SlashCmdList.MPW ~= nil and _G.SLASH_MPW1 == "/mpw",
  "W-01: /mpw was registered")
check(okEntryEnable and entryRT.filtersRegistered == true, "W-01: Filters.Sync ran at Enable (hide on)")
-- An append into that conversation after Enable does not raise either.
local okEntryAppend, entryAppendErr = pcall(WEntry.Store.AppendIncoming, (entryRT and entryRT.store) or {}, ENTRY_KEY, {
  id = "t2", direction = "in", kind = "user", text = "later line", sentAt = 1700000000 - 30, channel = "WOW", lineID = 2,
}, true)
check(okEntryAppend, "W-01: an append into the repaired conversation does not raise: " .. tostring(entryAppendErr))

-- Enable ordering: the expire pass throws => Enable fails honestly (no
-- runtime published), and a later Enable actually retries and registers
-- everything (event frame, /mpw, filters).
resetClient()
installAddons({ "MightiePack" })
_G.MightiePackWhisperDB = {
  schemaVersion = 1,
  conversations = {
    ["wow::WOW::good"] = {
      conversationKey = "wow::WOW::good", channel = "WOW", displayName = "Good",
      unreadCount = 0, unreadActivityCount = 0, lastActivityAt = 1700000000 - 60,
      messages = { { id = "g1", direction = "in", kind = "user", text = "fine", sentAt = 1700000000 - 60, channel = "WOW", lineID = 1 } },
    },
  },
  settings = { hideFromDefaultChat = true },
}
_G.MightiePackWhisperCharDB = { window = {} }
local pkgOrder, WOrder = H.Load(root)
local defOrder = {}
local realExpireAll = WOrder.Store.ExpireAll
WOrder.Store.ExpireAll = function()
  error("simulated expire-pass failure")
end
local okFirst, firstErr = pcall(WOrder.Enable, defOrder)
WOrder.Store.ExpireAll = realExpireAll
check(not okFirst or firstErr == false,
  "W-01: Enable reports failure when the expire pass throws")
check(WOrder.runtime == nil,
  "W-01: W.runtime is NOT published when the Enable expire pass throws")
check(createdFrames[1] == nil, "W-01: no event frame is created by a failed Enable")
check(_G.SlashCmdList.MPW == nil and _G.SLASH_MPW1 == nil,
  "W-01: /mpw is not registered by a failed Enable")
-- The retry (data fixed / expire pass healthy) really enables: it must not be
-- short-circuited by a stale runtime.
local okRetry, retryResult = pcall(WOrder.Enable, defOrder)
check(okRetry and retryResult == true, "W-01: the Enable retry succeeds: " .. tostring(retryResult))
local orderRT = WOrder.runtime
check(orderRT ~= nil, "W-01: the Enable retry publishes the runtime")
check(orderRT ~= nil and orderRT.eventFrame ~= nil and createdFrames[1] ~= nil
  and createdFrames[1].events["CHAT_MSG_WHISPER"] == true,
  "W-01: the Enable retry registers the event frame and the ingest events")
check(_G.SlashCmdList.MPW ~= nil and _G.SLASH_MPW1 == "/mpw", "W-01: the Enable retry registers /mpw")
check(orderRT ~= nil and orderRT.filtersRegistered == true, "W-01: the Enable retry syncs the filters (hide on)")
check(WOrder.Enable(defOrder) == true and ingestFrameCount() == 1 and #createdFrames == 3,
  "W-01: a further Enable after the retry is idempotent (ingest + comm + who)")
_G.ChatFrameUtil = nil

-- ── N5/N6: the happy-path Enable sequence ───────────────────────────────────
resetClient()
installAddons({ "MightiePack", "BugSack" })
-- a stored conversation idle for 40 days: the Enable-time ExpireAll drops it
_G.MightiePackWhisperDB = {
  schemaVersion = 1,
  conversations = {
    ["wow::WOW::old"] = { messages = { { id = "1", direction = "in", kind = "user", text = "old", sentAt = 1700000000 - 40 * 86400, channel = "WOW" } }, unreadCount = 0, unreadActivityCount = 0, lastActivityAt = 1700000000 - 40 * 86400, conversationKey = "wow::WOW::old", channel = "WOW", displayName = "Old" },
    ["wow::WOW::fresh"] = { messages = { { id = "2", direction = "in", kind = "user", text = "fresh", sentAt = 1700000000 - 60, channel = "WOW" } }, unreadCount = 0, unreadActivityCount = 0, lastActivityAt = 1700000000 - 60, conversationKey = "wow::WOW::fresh", channel = "WOW", displayName = "Fresh" },
  },
  settings = { hideFromDefaultChat = false, maxMessagesPerConversation = 150, playSoundOnSend = false },
}
_G.MightiePackWhisperCharDB = { window = { width = 1000 }, activeConversationKey = "wow::WOW::fresh" }
local pkgGood, WGood = H.Load(root)
local defGood = {}
_G.ChatFrameUtil = {
  AddMessageEventFilter = function() end,
  RemoveMessageEventFilter = function() end,
}
check(WGood.Enable(defGood) == true, "Enable starts on a clean client")
check(defGood.inert == nil, "def.inert is cleared on a successful Enable")
local rt = WGood.runtime
check(rt ~= nil, "the runtime was built")
check(rt.store.conversations == _G.MightiePackWhisperDB.conversations,
  "store.conversations IS MightiePackWhisperDB.conversations (an alias, not a copy)")
check(rt.accountState == _G.MightiePackWhisperDB, "rt.accountState aliases the account store")
check(rt.characterState == _G.MightiePackWhisperCharDB, "rt.characterState aliases the character store")
check(WGood.Enable(defGood) == true, "a second Enable is idempotent")
check(#createdFrames == 3 and ingestFrameCount() == 1,
  "the second Enable did not create a second event frame (ingest + comm + who only)")

check(rt.store.conversations["wow::WOW::old"] == nil, "the Enable-time ExpireAll dropped the 40-day-old conversation")
check(rt.store.conversations["wow::WOW::fresh"] ~= nil, "the fresh conversation survived")

local eventFrame = createdFrames[1]
check(eventFrame ~= nil, "an event frame exists after Enable")
local frameEventCount = 0
for eventName in pairs(eventFrame.events) do
  frameEventCount = frameEventCount + 1
  check(WGood.Ingest.EVENTS ~= nil, "Ingest.EVENTS exists")
end
check(frameEventCount == #WGood.Ingest.EVENTS and frameEventCount == 27,
  "the event frame registered the 27 ingest events (got " .. frameEventCount .. ")")
-- M-04a: the Battle.net friend-list change events invalidate the cached
-- guid -> accountInfo map, so they ride the same ingest frame.
-- #486 note 9: BOTH events are asserted explicitly — the old loop's
-- `hasFriendEvents or eventName == "BN_FRIEND_INFO_CHANGED"` could only
-- ever prove INFO_CHANGED was present; ACCOUNT_ONLINE could have
-- vanished from the list and the check still passed.
local hasInfoChanged, hasAccountOnline = false, false
for _, eventName in ipairs(WGood.Ingest.EVENTS) do
  if eventName == "BN_FRIEND_INFO_CHANGED" then
    hasInfoChanged = true
  elseif eventName == "BN_FRIEND_ACCOUNT_ONLINE" then
    hasAccountOnline = true
  end
end
check(hasInfoChanged, "Ingest.EVENTS includes BN_FRIEND_INFO_CHANGED (cache invalidation)")
check(hasAccountOnline, "Ingest.EVENTS includes BN_FRIEND_ACCOUNT_ONLINE (cache invalidation)")
check(eventFrame.events["BN_FRIEND_INFO_CHANGED"] == true
  and eventFrame.events["BN_FRIEND_ACCOUNT_ONLINE"] == true,
  "the ingest frame registered both BN friend events")
-- WhisperMessenger parity FOUNDATION (Dec 28 2026): the comm channel has its
-- OWN frame (so a malformed addon message can never trip the chat ingest
-- failsafe); the chat frame still carries no addon event (A3's old pin, now
-- rewritten for the channel that supersedes it).
check(eventFrame.events["CHAT_MSG_ADDON"] == nil and eventFrame.events["BN_CHAT_MSG_ADDON"] == nil,
  "the chat ingest frame still registers no addon-comm event")
local cFrame = commFrame()
check(cFrame ~= nil and cFrame ~= eventFrame, "the comm frame exists and is its own frame")
if cFrame ~= nil then
  check(cFrame.events["CHAT_MSG_ADDON"] == true, "the comm frame registers CHAT_MSG_ADDON")
  check(cFrame.events["BN_CHAT_MSG_ADDON"] == true, "the comm frame registers BN_CHAT_MSG_ADDON")
  check(cFrame.events["ADDON_RESTRICTION_STATE_CHANGED"] == true,
    "the comm frame registers ADDON_RESTRICTION_STATE_CHANGED")
  check(type(cFrame.scripts.OnEvent) == "function", "the comm frame has an OnEvent script")
end
check(rt.commFrame == cFrame, "rt.commFrame is the comm frame")
-- Bundle A-2: the /who lookup + presence channel has its OWN third frame
-- ("MightiePackWhispersWho") so a presence event can never trip the chat
-- ingest failsafe.
local whoFrame = nil
for _, frame in ipairs(createdFrames) do
  if type(frame.events) == "table" and frame.events["WHO_LIST_UPDATE"] == true then
    whoFrame = frame
  end
end
check(whoFrame ~= nil and whoFrame ~= eventFrame and whoFrame ~= cFrame,
  "the /who + presence frame exists and is its own frame")
if whoFrame ~= nil then
  check(whoFrame.events["WHO_LIST_UPDATE"] == true
    and whoFrame.events["FRIENDLIST_UPDATE"] == true
    and whoFrame.events["BN_FRIEND_ACCOUNT_ONLINE"] == true
    and whoFrame.events["BN_FRIEND_ACCOUNT_OFFLINE"] == true,
    "the /who frame registers the four presence events")
  check(type(whoFrame.scripts.OnEvent) == "function", "the /who frame has an OnEvent script")
end
check(rt.whoFrame == whoFrame, "rt.whoFrame is the /who frame")
check(eventFrame.events["WHO_LIST_UPDATE"] == nil,
  "the chat ingest frame registers no presence event")
check(rt.isRestricted ~= nil and rt.isRestricted() == false,
  "rt.isRestricted is wired (the W-12 seam) and reads false on an unrestricted client")
check(type(eventFrame.scripts.OnEvent) == "function", "the frame has an OnEvent script")
check(_G.SlashCmdList.MPW ~= nil and _G.SLASH_MPW1 == "/mpw", "/mpw is registered at Enable")
check(_G.SlashCmdList.WM == nil and _G.SLASH_WM1 == nil,
  "/wm is no longer registered by the pack (the client owns it as World Marker)")
check(rawget(_G, "MightiePackWhisperDB") == rt.accountState, "the SavedVariable global is the store")

-- N6: fill-only-nil
local settings = _G.MightiePackWhisperDB.settings
check(settings.hideFromDefaultChat == false, "D1: hideFromDefaultChat defaults false")
check(settings.maxMessagesPerConversation == 150, "a saved setting survives (150)")
check(settings.maxConversations == 100, "maxConversations default filled to 100")
check(settings.messageMaxAge == 2592000 and settings.conversationMaxAge == 2592000,
  "the 30-day age defaults are filled")
check(settings.playSoundOnSend == false, "a saved false survives fill-only-nil")
check(settings.autoOpenIncoming == false and settings.autoOpenOutgoing == false, "auto-open defaults off")
check(settings.flashTaskbarOnWhisper == true, "flashTaskbarOnWhisper defaults true")
check(settings.trueSeenReceipts == true and settings.typingIndicators == true,
  "the comm-channel behaviour toggles default on (the original's own defaults)")
check(settings.incomingSound == "ping" and settings.sentSound == "chime", "sound keys are ping / chime")
-- IMP-03 migration: an old save's requestSound carries into incomingSound
-- (and the legacy key is cleared); a fresh account gets the ping default;
-- an explicit incomingSound wins over a legacy value.
local legacySave = { requestSound = "bell" }
WGood.FillSettingsDefaults(legacySave)
check(legacySave.incomingSound == "bell" and legacySave.requestSound == nil,
  "IMP-03: an old requestSound save migrates to incomingSound and the legacy key is cleared")
local bothSave = { requestSound = "bell", incomingSound = "ding" }
WGood.FillSettingsDefaults(bothSave)
check(bothSave.incomingSound == "ding" and bothSave.requestSound == nil,
  "IMP-03: an explicit incomingSound wins over a legacy requestSound")
check(rt.store.config.maxMessagesPerConversation == 150, "the store config reads the saved cap")
check(rt.store.config.maxConversations == 100, "the store config reads the cap default")
check(rt.store.config.messageMaxAge == 2592000, "the store config reads messageMaxAge")
check(rt.store.config.conversationMaxAge == 2592000, "the store config reads conversationMaxAge")

local charState = _G.MightiePackWhisperCharDB
check(charState.window.width == 1000, "a saved window width survives fill-only-nil")
check(charState.window.height == 520, "the missing window height is filled (520)")
-- Standalone shell: the window defaults are 760 / 520 with the old pane fields gone;
-- railOpen / layoutVersion are never seeded by the fill (the migration is the
-- only writer — Window.NormalizeWindowState at step 3a).
check(charState.window.anchorPoint == "CENTER"
  and charState.window.contactsWidth == nil and charState.window.contactsCollapsed == nil,
  "the character window defaults are filled (no old pane fields)")
check(charState.window.railOpen == nil and charState.window.layoutVersion == nil,
  "Standalone shell: the fill never seeds railOpen / layoutVersion (the migration is the only writer)")
check(WGood.CHARACTER_DEFAULTS.window.width == 760 and WGood.CHARACTER_DEFAULTS.window.height == 520,
  "Standalone shell: the window defaults are 760 (open rail) x 520")
check(charState.contactsTabMode == "whispers", "contactsTabMode defaults to whispers")
check(charState.activeConversationKey == "wow::WOW::fresh", "a saved active key survives")
check(charState.icon ~= nil and charState.icon.anchorPoint == "BOTTOMRIGHT"
  and charState.icon.relativePoint == "BOTTOMRIGHT" and charState.icon.x == -24
  and charState.icon.y == 24,
  "the icon geometry defaults are filled (bottom-right floating launcher orb anchor)")

-- ── N7: A8 sound coupling ───────────────────────────────────────────────────
local fresh = {}
WGood.FillSettingsDefaults(fresh)
check(fresh.playSoundOnWhisper == nil,
  "A8: FillSettingsDefaults leaves playSoundOnWhisper nil (nil = use the effective default)")
check(WGood.EffectivePlaySoundOnWhisper(fresh) == false,
  "A8: with hiding off the effective default of playSoundOnWhisper is false")
fresh.hideFromDefaultChat = true
check(WGood.EffectivePlaySoundOnWhisper(fresh) == true,
  "A8: with hiding on the effective default of playSoundOnWhisper is TRUE")
fresh.playSoundOnWhisper = false
check(WGood.EffectivePlaySoundOnWhisper(fresh) == false,
  "A8: an explicit saved false still wins with hiding on")
fresh.hideFromDefaultChat = false
fresh.playSoundOnWhisper = true
check(WGood.EffectivePlaySoundOnWhisper(fresh) == true,
  "A8: an explicit true stays true with hiding off")
check(WGood.EffectivePlaySoundOnWhisper(nil) == false, "no settings table => false")

-- ── N8/N9: the runtime shape ────────────────────────────────────────────────
check(rt.isLocked == nil, "A4: there is no isLocked predicate on the runtime")
check(type(rt.isChatLocked) == "function", "rt.isChatLocked exists")
combat = false
check(rt.isChatLocked() == false, "rt.isChatLocked is false out of combat")
combat = true
check(rt.isChatLocked() == true, "rt.isChatLocked reads InCombatLockdown")
combat = false
check(type(rt.isHidingWhispers) == "function" and rt.isHidingWhispers() == false,
  "rt.isHidingWhispers reads the Filters state (off)")
check(type(rt.isRestricted) == "function" and rt.isRestricted() == false, "rt.isRestricted defaults false")

for _, field in ipairs({
  "accountState", "characterState", "localProfileId", "localPlayerGuid", "localBnetAccountID",
  "now", "chatApi", "bnetApi", "store", "pendingOutgoing", "sendStatusByConversation",
  "availabilityByGUID", "lastAlertAtByConversation", "messageReactionWireSequence",
  "collapseIndex", "toggle", "setWindowVisible", "refreshWindow", "scheduleRefresh",
  "isConversationOpen", "isWindowVisible", "startConversation",
  "onConversationRemoved", "onConversationGUIDChanged",
}) do
  check(rt[field] ~= nil, "rt carries the §6 field " .. field)
end
check(rt.localProfileId == "tester-testrealm", "rt.localProfileId derives from the unit + realm")
check(type(rt.now) == "function" and rt.now() == 1700000000, "rt.now is injectable time()")
check(rt.isConversationOpen("any") == false, "rt.isConversationOpen defaults to false (Window binds it in P1b)")
check(rt.isWindowVisible() == false, "rt.isWindowVisible defaults to false")
check(type(rt.toggle) == "function" and rt.toggle() == nil, "rt.toggle defaults to a noop")

-- onConversationRemoved clears the per-chat session state and the active key.
rt.sendStatusByConversation["wow::WOW::fresh"] = { status = "Send unavailable" }
rt.lastAlertAtByConversation["wow::WOW::fresh"] = 12345
rt.characterState.activeConversationKey = "wow::WOW::fresh"
WGood.Store.Remove(rt.store, "wow::WOW::fresh")
check(rt.sendStatusByConversation["wow::WOW::fresh"] == nil, "removal cleared sendStatusByConversation")
check(rt.lastAlertAtByConversation["wow::WOW::fresh"] == nil, "removal cleared lastAlertAtByConversation")
check(rt.characterState.activeConversationKey == nil, "removal cleared the active conversation key when it was the removed one")

-- ── N10: /mpw ───────────────────────────────────────────────────────────────
WGood.runtime = rt
local toggled = 0
rt.toggle = function() toggled = toggled + 1 end
WGood.Slash("")
check(toggled == 1, "bare /mpw calls rt.toggle")
-- The registered handler is the same door: SlashCmdList.MPW("") toggles, and a
-- subcommand reaches W.Slash through it.
_G.SlashCmdList.MPW("")
check(toggled == 2, "the registered /mpw handler toggles the window (bare)")
_G.SlashCmdList.MPW("reply")
check(toggled == 2, "the registered /mpw handler forwards a subcommand to W.Slash")

pkgGood.printed = {}
WGood.Slash("reply")
check(pkgGood.printed[#pkgGood.printed] ~= nil
  and pkgGood.printed[#pkgGood.printed]:find("no whispers yet", 1, true) ~= nil,
  "/mpw reply with no incoming whispers says so")

-- the most recent incoming whisper wins
rt.store.conversations["wow::WOW::alice"] = WGood.Store.NewRecord.New("wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
rt.store.conversations["wow::WOW::alice"].lastIncomingAt = 1700000100
rt.store.conversations["wow::WOW::bob"] = WGood.Store.NewRecord.New("wow::WOW::bob", { channel = "WOW", displayName = "Bob" })
rt.store.conversations["wow::WOW::bob"].lastIncomingAt = 1700000500
local openedKey = nil
rt.startConversation = function(key) openedKey = key end
rt.setWindowVisible = function() return true end
WGood.Slash("reply")
check(openedKey == "wow::WOW::bob", "/wm reply opens the most recent incoming whisper's conversation, got " .. tostring(openedKey))
check(rt.characterState.activeConversationKey == "wow::WOW::bob", "/wm reply sets the active conversation key")

pkgGood.printed = {}
WGood.Slash("perf")
local sawRefreshes, sawStored = false, false
for _, msg in ipairs(pkgGood.printed) do
  if msg:find("refreshes:", 1, true) then sawRefreshes = true end
  if msg:find("stored messages:", 1, true) then sawStored = true end
end
check(sawRefreshes, "/wm perf prints the counter lines (refreshes among them)")
check(sawStored, "/wm perf prints 'stored messages: N in M chats'")
check(#pkgGood.printed == #WGood.PerfCounters.ORDER + 1, "/wm perf prints every ORDER counter plus the stored line")

pkgGood.printed = {}
WGood.Slash("clear")
check(rt.store.conversations["wow::WOW::bob"] == nil, "/wm clear removes the active conversation")
check(rt.characterState.activeConversationKey == nil, "/wm clear clears the active key")
check(pkgGood.printed[#pkgGood.printed]:find("cleared", 1, true) ~= nil, "/wm clear reports")
WGood.Slash("clear")
check(pkgGood.printed[#pkgGood.printed]:find("no active conversation", 1, true) ~= nil,
  "/wm clear with nothing active says so")

-- ── N11: Transport.ProbeApis (build-71619 probe 2 helper) ───────────────────
_G.C_AddOns = {
  GetNumAddOns = function() return 1 end,
  GetAddOnName = function() return "MightiePack" end,
  GetAddOnEnableState = function(name) return 2 end,
  DoesAddOnExist = function() return false end,
}
_G.C_BattleNet = {
  GetAccountInfoByID = function() end,
  GetFriendAccountInfo = function() end,
  GetAccountInfoByGUID = function() end,
  GetNumFriends = function() return 0 end,
}
local probe = WGood.Transport.ProbeApis()
check(probe.getAddOnEnableState == "name-first", "ProbeApis reports a name-first GetAddOnEnableState")
check(probe.getAccountInfoByID == true and probe.getFriendAccountInfo == true,
  "ProbeApis reports C_BattleNet lookups present")
check(probe.doesAddOnExist == true, "ProbeApis reports DoesAddOnExist present")

_G.C_AddOns = {
  GetNumAddOns = function() return 1 end,
  GetAddOnName = function() return "MightiePack" end,
}
probe = WGood.Transport.ProbeApis()
check(probe.getAddOnEnableState == "missing", "ProbeApis reports a missing GetAddOnEnableState")

_G.C_AddOns = nil
_G.GetNumAddOns = function() return 1 end
_G.GetAddOnName = function() return "MightiePack" end
_G.GetAddOnEnableState = function(charIndex, addonIndex) return 2 end
probe = WGood.Transport.ProbeApis()
check(probe.getAddOnEnableState == "legacy", "ProbeApis recognises the legacy char-first GetAddOnEnableState")
_G.GetAddOnEnableState = nil
_G.GetNumAddOns, _G.GetAddOnName = nil, nil
_G.C_BattleNet = nil
_G.ChatFrameUtil = nil

-- ── N12 (Ruth's N1): Enable survives a table entry whose sentAt is not a number
-- The #456 W-01 sweep quarantined non-table entries, but a *table* entry with a
-- non-number sentAt ({}, "yesterday", true) still raised inside
-- Retention.IsExpired at Enable. The sanitizer now treats it as an unusable
-- entry and Enable completes with the bad entries quarantined under _corrupt.
resetClient()
installAddons({ "MightiePack" })
_G.ChatFrameUtil = {
  AddMessageEventFilter = function() end,
  RemoveMessageEventFilter = function() end,
}
local N1_KEY = "wow::WOW::badsentat"
_G.MightiePackWhisperDB = {
  schemaVersion = 1,
  conversations = {
    [N1_KEY] = {
      conversationKey = N1_KEY,
      channel = "WOW",
      displayName = "BadSentAt",
      unreadCount = 0,
      unreadActivityCount = 0,
      lastActivityAt = 1700000000 - 60,
      messages = {
        { id = "a1", direction = "in", kind = "user", text = "kept line", sentAt = 1700000000 - 60, channel = "WOW", lineID = 1 },
        { id = "a2", direction = "in", kind = "user", text = "yesterday", sentAt = "yesterday", channel = "WOW", lineID = 2 },
        { id = "a3", direction = "in", kind = "user", text = "table", sentAt = {}, channel = "WOW", lineID = 3 },
        { id = "a4", direction = "in", kind = "user", text = "bool", sentAt = true, channel = "WOW", lineID = 4 },
        { id = "a5", direction = "in", kind = "user", text = "kept line 5", sentAt = 1700000000 - 50, channel = "WOW", lineID = 5 },
      },
    },
  },
  settings = { hideFromDefaultChat = true },
}
_G.MightiePackWhisperCharDB = { window = {} }
local pkgN1, WN1 = H.Load(root)
local okN1Enable, n1Result = pcall(WN1.Enable, {})
check(okN1Enable, "N1: Enable does not raise over non-number sentAt entries: " .. tostring(n1Result))
check(okN1Enable and n1Result == true, "N1: Enable reports success with the bad sentAt entries quarantined")
local n1RT = WN1.runtime
check(n1RT ~= nil, "N1: the runtime was built")
local n1Conv = okN1Enable and _G.MightiePackWhisperDB.conversations[N1_KEY]
check(okN1Enable and n1Conv ~= nil and #n1Conv.messages == 2
  and n1Conv.messages[1].text == "kept line" and n1Conv.messages[2].text == "kept line 5",
  "N1: the valid lines survive in order and only the non-number sentAt entries are removed")
local n1Quarantine = okN1Enable and _G.MightiePackWhisperDB._corrupt
  and _G.MightiePackWhisperDB._corrupt.messageEntries
  and _G.MightiePackWhisperDB._corrupt.messageEntries[N1_KEY]
check(type(n1Quarantine) == "table" and #n1Quarantine == 3
  and n1Quarantine[1].text == "yesterday" and n1Quarantine[2].text == "table"
  and n1Quarantine[3].text == "bool",
  "N1: the bad entries are quarantined under _corrupt.messageEntries in order")
local n1Printed = false
for _, msg in ipairs(pkgN1.printed) do
  if msg:find("malformed message", 1, true) then n1Printed = true end
end
check(n1Printed, "N1: the malformed message entries were reported once")
check(okN1Enable and n1RT ~= nil and n1RT.eventFrame ~= nil and createdFrames[1] ~= nil
  and createdFrames[1].events["CHAT_MSG_WHISPER"] == true,
  "N1: the event frame was created and the ingest events registered")
check(okN1Enable and _G.SlashCmdList.MPW ~= nil and _G.SLASH_MPW1 == "/mpw",
  "N1: /mpw was registered")
check(okN1Enable and n1RT ~= nil and n1RT.filtersRegistered == true,
  "N1: Filters.Sync ran at Enable (hide on)")
_G.ChatFrameUtil = nil

-- ── N13: the Enable bucket repair (the Store eviction loop hardening) ───────
-- A group:: thread key saved in conversations (or a whisper key saved in
-- threads) sits in the wrong bucket — the cap counts it there while
-- bucketFor routes Remove to the other one. Enable repairs the saved shape
-- once (before BuildRuntime / ExpireAll), so store.conversations/threads
-- match the routing, the record survives and one line says so.
resetClient()
installAddons({ "MightiePack" })
_G.ChatFrameUtil = {
  AddMessageEventFilter = function() end,
  RemoveMessageEventFilter = function() end,
}
local function n13Rec(at, id)
  return {
    conversationKey = id,
    channel = "WOW",
    displayName = id,
    unreadCount = 0,
    unreadActivityCount = 0,
    lastActivityAt = at,
    messages = { { id = id, direction = "in", kind = "user", text = "hi", sentAt = at, channel = "WOW", lineID = 1 } },
  }
end
_G.MightiePackWhisperDB = {
  schemaVersion = 1,
  conversations = {
    ["wow::WOW::bob"] = n13Rec(1700000000 - 60, "bob1"),
    ["group::guild::stray"] = n13Rec(1700000000 - 120, "stray1"),
  },
  threads = {
    ["wow::WOW::mirror"] = n13Rec(1700000000 - 90, "mirror1"),
  },
  settings = {},
}
_G.MightiePackWhisperCharDB = { window = {} }
local pkgN13, WN13 = H.Load(root)
local defN13 = {}
local okN13, n13Result = pcall(WN13.Enable, defN13)
check(okN13 and n13Result == true, "N13: Enable succeeds over misplaced bucket keys: " .. tostring(n13Result))
local accountN13 = _G.MightiePackWhisperDB
check(accountN13.conversations["group::guild::stray"] == nil
  and accountN13.threads["group::guild::stray"] ~= nil
  and accountN13.threads["group::guild::stray"].messages[1].id == "stray1",
  "N13: Enable moved the misplaced group:: key from conversations into threads (record kept)")
check(accountN13.threads["wow::WOW::mirror"] == nil
  and accountN13.conversations["wow::WOW::mirror"] ~= nil
  and accountN13.conversations["wow::WOW::mirror"].messages[1].id == "mirror1",
  "N13: Enable moved the mirror case (a whisper key in threads) into conversations")
check(accountN13.conversations["wow::WOW::bob"] ~= nil
  and #accountN13.conversations["wow::WOW::bob"].messages == 1,
  "N13: a correctly placed conversation was untouched")
local rtN13 = WN13.runtime
check(rtN13 ~= nil and rtN13.store.threads == accountN13.threads
  and rtN13.store.conversations == accountN13.conversations,
  "N13: the runtime aliases the repaired buckets")
check(rtN13 ~= nil and rtN13.store.threads["group::guild::stray"] ~= nil
  and rtN13.store.conversations["group::guild::stray"] == nil,
  "N13: the repaired thread key sits in the bucket the store routes it to")
check(accountN13.settings.maxThreads == 50,
  "N13: settings.maxThreads is filled to 50 before/with the repair, got " .. tostring(accountN13.settings.maxThreads))
local n13Printed = 0
for _, msg in ipairs(pkgN13.printed) do
  if msg:find("misplaced record", 1, true) then
    n13Printed = n13Printed + 1
  end
end
check(n13Printed == 1, "N13: one pkg.Print line reported the repair, got " .. n13Printed)
check(WN13.Enable(defN13) == true and WN13.runtime == rtN13, "N13: a second Enable is a no-op on the repaired store")
-- A correctly shaped store prints no repair line at all.
resetClient()
_G.MightiePackWhisperDB = {
  schemaVersion = 1,
  conversations = { ["wow::WOW::bob"] = n13Rec(1700000000 - 60, "bob1") },
  threads = { ["group::guild::stray"] = n13Rec(1700000000 - 120, "stray1") },
  settings = { maxThreads = 50 },
}
_G.MightiePackWhisperCharDB = { window = {} }
local pkgN13b, WN13b = H.Load(root)
check(WN13b.Enable({}) == true, "N13: Enable over a correctly shaped store succeeds")
local n13bPrinted = 0
for _, msg in ipairs(pkgN13b.printed) do
  if msg:find("misplaced record", 1, true) then
    n13bPrinted = n13bPrinted + 1
  end
end
check(n13bPrinted == 0, "N13: a correctly shaped store prints no repair line, got " .. n13bPrinted)
_G.ChatFrameUtil = nil
resetClient()

if failed == 0 then
  print(("whispers_enable_spec: ok (%d checks)"):format(checks))
else
  print(("whispers_enable_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
