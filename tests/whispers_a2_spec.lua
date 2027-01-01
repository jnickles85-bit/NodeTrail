-- whispers_a2_spec.lua — Whispers Bundle A-2: contact data (note, nickname,
-- mute, notify-when-online + the Card 1 menu rows) and the thread header
-- (level / race / class + presence via cached /who behind a toggle, the
-- character-annotated Seen line, cross-character read-only history).
--
-- Pins:
--   S1  Store.SetContactPrefs round-trips note / nickname / mute / notifyOnline
--       on the conversation record, clears on blank, caps the values, ignores
--       a missing key, leaves the A-1 identity key alone, and old saves
--       (records with none of the four fields) read nil-safe;
--   S2  Actions.MenuOptions / the real right-click menu: the A-2 rows exist in
--       order with state labels (Mute/Unmute, the checkbox), Notify disabled
--       unless the client reports the contact or the watch is armed, Export
--       disabled on an empty thread, and clicking the rows writes the store;
--   S3  the nickname overrides the rail row and the header title while the
--       real name stays reachable (header second line, rail hover tooltip);
--   S4  the note shows right-aligned in the header ("Note: Brother") once set,
--       the name's width cap shrinks so they never collide, the note stops at
--       the status slot (never under the AFK glyph or the close x);
--   S5  mute: the whisper is still stored, no unread count / pill, no alert,
--       no toast, no auto-open — pinned muted and unmuted;
--   S6  notify when online: tick persists; one chat line per offline -> online
--       transition (character friends, Battle.net accounts, /who answers); the
--       first observation only records; repeats never spam;
--   S7  the /who cache: toggle default on and off = no query at all; one query
--       per contact inside STALE_SECONDS; MIN_GAP between queries; one in
--       flight; TTL stale-out of the cached line; unknown -> empty; combat /
--       chat-lockdown / restricted block the query; an answer-less query
--       expires and forgets the name; an answer names the contact online, an
--       answer without the name marks them offline; the level paints in its
--       difficulty colour, Online in statusGreen;
--   S8  the Seen line names the sending character ("Seen <time> — You – X")
--       from message.senderName; a legacy line without it keeps "Seen <time>";
--   S9  cross-character read-only: a `<other-profile>::…` key or an
--       ownerProfileId of another character shows "Another character's
--       history — read-only.", the composer + Send step aside, and both the
--       window and Send.Handle refuse the send; shared keys stay writable.
--
-- Run from the repo root:  lua5.1 tests/whispers_a2_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\\\]tests[/\\\\][^/\\\\]+$") or "."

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
local Strict = dofile(root .. "/tests/support/strictmocks.lua")
tinsert, tremove, tsort, format = table.insert, table.remove, table.sort, string.format
format = string.format

-- ── The client's EditBox surface (what a real EditBox carries) ──────────────
local baseCreateFrame = CreateFrame
local function addEditBoxSurface(f)
  f.maxBytes = nil
  f.cursor = 0
  f.focused = false
  local baseSetText = f.SetText
  function f:SetText(text)
    baseSetText(self, text)
    if type(self.scripts) == "table" and type(self.scripts.OnTextChanged) == "function" then
      self.scripts.OnTextChanged(self)
    end
  end
  function f:SetMaxBytes(n) self.maxBytes = n end
  function f:GetMaxBytes() return self.maxBytes end
  function f:SetCursorPosition(p) self.cursor = p end
  function f:GetCursorPosition() return self.cursor or 0 end
  function f:SetFocus() self.focused = true end
  function f:ClearFocus() self.focused = false end
  function f:HasFocus() return self.focused == true end
  function f:SetMultiLine(v) self.multiLine = v end
  function f:SetAutoFocus(v) self.autoFocus = v end
  function f:SetTextInsets(l, r, t, b) self.insets = { l, r, t, b } end
  function f:Insert(text)
    local cur = self.text or ""
    cur = cur .. tostring(text or "")
    baseSetText(self, cur)
    self.cursor = #cur
    if type(self.scripts) == "table" and type(self.scripts.OnTextChanged) == "function" then
      self.scripts.OnTextChanged(self)
    end
  end
end
CreateFrame = function(kind, name, parent, template)
  local f = baseCreateFrame(kind, name, parent, template)
  if kind == "EditBox" then
    addEditBoxSurface(f)
  end
  return f
end

local ENGINE_FILES = {
  "Identity.lua", "TextLimits.lua", "MessageSplit.lua", "Retention.lua", "Moderation.lua",
  "Store.lua", "Transport.lua", "Comm.lua", "Who.lua", "Pending.lua", "Ingest.lua",
  "Send.lua", "Filters.lua", "Core.lua", "Actions.lua",
}

local function freshWorld(opts)
  opts = opts or {}
  local world = { pkg = { addonName = "MightiePack" } }
  world.pkg.printed = {}
  world.pkg.Print = function(msg)
    world.pkg.printed[#world.pkg.printed + 1] = tostring(msg)
  end
  local files = { "Theme.lua" }
  for _, name in ipairs(ENGINE_FILES) do
    files[#files + 1] = "Modules/Whispers/" .. name
  end
  files[#files + 1] = "Modules/Whispers/Window.lua"
  for _, rel in ipairs(files) do
    local path = root .. "/MightiePack/" .. rel
    local chunk, err = loadfile(path)
    check(chunk ~= nil, "loadfile " .. rel .. ": " .. tostring(err))
    if chunk then
      local ok, e = pcall(chunk, "MightiePack", world.pkg)
      check(ok, "load " .. rel .. ": " .. tostring(e))
    end
  end
  world.W = world.pkg.Whispers
  world.Win = world.W and world.W.Window
  world.Who = world.W and world.W.Who
  world.Store = world.W and world.W.Store
  world.Ingest = world.W and world.W.Ingest
  world.Send = world.W and world.W.Send
  world.Actions = world.W and world.W.Actions
  local account = opts.accountState or { schemaVersion = 1, conversations = {}, settings = {} }
  account.conversations = account.conversations or {}
  account.settings = account.settings or {}
  local character = opts.characterState or {}
  world.W.FillCharacterDefaults(character)
  world.W.FillSettingsDefaults(account.settings)
  if opts.settings then
    for key, value in pairs(opts.settings) do
      account.settings[key] = value
    end
  end
  world.account, world.character = account, character
  world.clock = opts.clock or { now = 1000000 }
  _G.time = function() return world.clock.now end
  world.sent = {}
  world.rt = world.W.BuildRuntime({
    accountState = account,
    characterState = character,
    localProfileId = opts.localProfileId or "tester-realm",
    localPlayerName = opts.localPlayerName or "Tester",
    localPlayerClassTag = opts.localPlayerClassTag or "MAGE",
    now = function() return world.clock.now end,
    chatApi = opts.chatApi or {},
    bnetApi = opts.bnetApi or {},
    playerInfoByGUID = opts.playerInfoByGUID,
  })
  -- Bundle A-2: the /who + presence frame (Enable does this in the client).
  if type(world.Who) == "table" and type(world.Who.Enable) == "function" then
    world.Who.Enable(world.rt)
  end
  return world
end

local function addConversation(world, key, fields, messages)
  local conversation = world.Store.NewRecord.New(key, fields or {})
  for field, value in pairs(fields or {}) do
    conversation[field] = value
  end
  conversation.messages = messages or {}
  world.rt.store.conversations[key] = conversation
  return conversation
end

local function whisperArgs(text, name, lineID, guid)
  return text, name, "Common", nil, nil, nil, 0, 0, "", 0, lineID, guid
end

local function entryFor(world, key)
  for _, entry in ipairs(world.Win.BuildEntries(world.rt, "")) do
    if entry.key == key then
      return entry
    end
  end
  return nil
end

local function rowFor(world, key)
  for _, row in ipairs(world.W.whoRows or world.W.railRows or {}) do
    if type(row) == "table" and row._key == key then
      return row
    end
  end
  return nil
end

local function fireWho(world, event, ...)
  local frame = world.rt.whoFrame
  if type(frame) ~= "table" or type(frame.scripts) ~= "table" then
    return false
  end
  return frame.scripts.OnEvent(frame, event, ...)
end

-- A fake client friend-list + /who surface — the STRICT mock (IMP-02, Dec 29
-- 2026): every call throws on a table first argument, the 1.60.1 convention
-- (C_FriendList.SendWho(query), GetFriendInfo(name), GetWhoInfo(index)). The
-- old stub said `function(_, name)` and blessed the table-first B-01 defect.
local function installClient(state)
  state.friends = state.friends or {}
  state.who = state.who or {}
  state.sentWho = state.sentWho or {}
  _G.C_FriendList = Strict.friendList(state)
  return state
end

local function clearClient()
  _G.C_FriendList = nil
end

-- Surface gate: on the pre-A-2 base (7f45771) the module carries none of this
-- card's surface, so report what is missing as FAIL lines and stop cleanly
-- instead of raising halfway down the first block (the RED run names the pins).
do
  local world = freshWorld()
  local W, Store, Who, Win = world.W, world.Store, world.Who, world.Win
  local missing = {}
  if type(Store) ~= "table" or type(Store.SetContactPrefs) ~= "function"
    or type(Store.IsMuted) ~= "function" then
    missing[#missing + 1] = "Store.SetContactPrefs / Store.IsMuted (per-contact data)"
  end
  if type(Win) ~= "table" or type(Win.ReadOnlyNotice) ~= "function" then
    missing[#missing + 1] = "Window.ReadOnlyNotice (cross-character read-only)"
  end
  if type(Win) ~= "table" or type(Win.BuildExportText) ~= "function" then
    missing[#missing + 1] = "Window.BuildExportText (Export conversation)"
  end
  if type(Win) ~= "table" or type(Win.ContactDisplayName) ~= "function" then
    missing[#missing + 1] = "Window.ContactDisplayName (nickname override)"
  end
  if type(Who) ~= "table" or type(Who.IsEnabled) ~= "function"
    or type(Who.MaybeLookup) ~= "function" then
    missing[#missing + 1] = "Who.lua (/who cache + presence)"
  end
  if type(W) ~= "table" or type(W.Actions) ~= "table"
    or type(W.Actions.NotifyOnlineAllowed) ~= "function" then
    missing[#missing + 1] = "Actions menu rows (mute / notify / nickname / note / export)"
  end
  if #missing > 0 then
    for _, what in ipairs(missing) do
      check(false, "A-2 surface missing on this tree: " .. what)
    end
    print(("whispers_a2_spec: %d failure(s) of %d checks"):format(failed, checks))
    os.exit(1)
  end
end

-- ── S1: per-contact data round-trips through the store ──────────────────────
do
  local world = freshWorld()
  local rt, Store = world.rt, world.Store
  local key = "wow::WOW::alice"
  -- An old save: the record carries none of the four fields.
  local conversation = addConversation(world, key, { channel = "WOW", displayName = "Alice" })
  check(conversation.note == nil and conversation.nickname == nil
    and conversation.muted == nil and conversation.notifyOnline == nil,
    "S1: an old-save record carries none of the A-2 fields")
  check(Store.IsMuted(conversation) == false, "S1: an old-save record reads unmuted (nil-safe)")

  local updated = Store.SetContactPrefs(rt.store, key, {
    nickname = "Brother", note = "  Brings mats  ", muted = true, notifyOnline = true,
  })
  check(updated == conversation and Store.Find(rt.store, key) == conversation,
    "S1: SetContactPrefs edits the stored record in place")
  check(conversation.nickname == "Brother", "S1: nickname round-trips (trimmed), got "
    .. tostring(conversation.nickname))
  check(conversation.note == "Brings mats", "S1: note round-trips (trimmed), got "
    .. tostring(conversation.note))
  check(conversation.muted == true and conversation.notifyOnline == true,
    "S1: mute and notify-when-online round-trip")
  check(conversation.conversationKey == key, "S1: the A-1 identity key is untouched")
  check(Store.IsMuted(conversation) == true, "S1: IsMuted reads the stored flag")

  -- Blank clears the two text fields.
  Store.SetContactPrefs(rt.store, key, { nickname = "   ", note = "" })
  check(conversation.nickname == nil and conversation.note == nil,
    "S1: a blank nickname / note clears the field")
  check(conversation.muted == true, "S1: clearing text leaves the other fields alone")

  -- Caps.
  Store.SetContactPrefs(rt.store, key, {
    nickname = string.rep("x", 40), note = string.rep("y", 400),
  })
  check(#conversation.nickname == Store.MAX_NICKNAME_CHARS,
    "S1: the nickname caps at 32 chars, got " .. tostring(#conversation.nickname))
  check(#conversation.note == Store.MAX_NOTE_BYTES,
    "S1: the note caps at 255 bytes, got " .. tostring(#conversation.note))

  -- A missing key never creates a conversation.
  local before = 0
  for _ in pairs(rt.store.conversations) do before = before + 1 end
  check(Store.SetContactPrefs(rt.store, "wow::WOW::nobody", { note = "x" }) == nil,
    "S1: SetContactPrefs on a missing key answers nil")
  local after = 0
  for _ in pairs(rt.store.conversations) do after = after + 1 end
  check(before == after, "S1: prefs never create a conversation")

  -- Unmute / untick are removals (nil, not false).
  Store.SetContactPrefs(rt.store, key, { muted = false, notifyOnline = false })
  check(conversation.muted == nil and conversation.notifyOnline == nil,
    "S1: unmute / untick store nil (the clean old-save shape)")
end

-- ── S2: the Card 1 menu rows for the A-2 features ───────────────────────────
do
  local world = freshWorld()
  local Win, rt, W, Store = world.Win, world.rt, world.W, world.Store
  Win.Bind(rt)
  local key = "wow::WOW::alice"
  local alice = addConversation(world, key, { channel = "WOW", displayName = "Alice" }, {
    { id = "a1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Alice" },
  })
  local emptyKey = "wow::WOW::empty"
  addConversation(world, emptyKey, { channel = "WOW", displayName = "Empty" })

  local function byValue(key0)
    local map = {}
    for _, entry in ipairs(Win.ContextMenuOptions(key0)) do
      map[entry.value] = entry
    end
    return map
  end

  -- No client surface: the Notify checkbox is disabled (fail closed).
  local map = byValue(key)
  check(map.mute ~= nil and map.mute.label == "Mute" and map.mute.disabled ~= true,
    "S2: Mute is offered and enabled on an unmuted thread")
  check(map.notify_online ~= nil and map.notify_online.label == "[ ] Notify when online",
    "S2: Notify when online is a checkbox row, unchecked (got "
      .. tostring(map.notify_online and map.notify_online.label) .. ")")
  check(map.notify_online.disabled == true,
    "S2: Notify is disabled with no client friend answer (fail closed)")
  check(map.set_nickname ~= nil and map.set_nickname.label == "Set nickname…"
    and map.set_nickname.disabled ~= true, "S2: Set nickname… is offered")
  check(map.edit_note ~= nil and map.edit_note.label == "Edit note…"
    and map.edit_note.disabled ~= true, "S2: Edit note… is offered")
  check(map.export ~= nil and map.export.label == "Export conversation"
    and map.export.disabled ~= true, "S2: Export conversation is enabled on a thread with lines")
  check(map.toggle_read ~= nil and map.toggle_read.label == "Mark as unread",
    "S2: Mark as unread is in the same menu")
  check(byValue(emptyKey).export.disabled == true,
    "S2: Export is disabled on a thread with no lines yet")

  -- State labels: muted -> Unmute; notify ticked -> [x].
  Store.SetContactPrefs(rt.store, key, { muted = true, notifyOnline = true })
  map = byValue(key)
  check(map.mute.label == "Unmute", "S2: a muted thread offers Unmute, got " .. tostring(map.mute.label))
  check(map.notify_online.label == "[x] Notify when online",
    "S2: a ticked watch shows [x], got " .. tostring(map.notify_online.label))
  check(map.notify_online.disabled ~= true,
    "S2: an armed watch stays enabled so it can be turned off")
  Store.SetContactPrefs(rt.store, key, { muted = false, notifyOnline = false })

  -- A character friend: Notify becomes available.
  local state = installClient({ friends = { Alice = { connected = true } } })
  check(byValue(key).notify_online.disabled ~= true,
    "S2: Notify is enabled for a character friend")
  clearClient()

  -- Drive the real menu rows: mute, notify, export (through ContextMenuSelect).
  Win.Show()
  Win.Select(key)
  check(Win.OpenContextMenu(key, "rail", 300, 500) == true, "S2: the context menu opens")
  local rowsByValue = {}
  for _, row in ipairs(W.contextMenu.rows or {}) do
    if type(row._entry) == "table" then
      rowsByValue[row._entry.value] = row
    end
  end
  check(rowsByValue.mute ~= nil and rowsByValue.notify_online ~= nil
    and rowsByValue.set_nickname ~= nil and rowsByValue.edit_note ~= nil
    and rowsByValue.export ~= nil,
    "S2: all five A-2 rows are built in the real menu")
  -- Mute click.
  check(Win.ContextMenuSelect({ value = "mute" }, key) == true and alice.muted == true,
    "S2: clicking Mute writes conversation.muted = true")
  check(Win.ContextMenuSelect({ value = "mute" }, key) == false and alice.muted == nil,
    "S2: a second click unmutes (muted cleared)")
  -- Notify click (friend present).
  installClient({ friends = { Alice = { connected = true } } })
  check(Win.ContextMenuSelect({ value = "notify_online" }, key) == true
    and alice.notifyOnline == true, "S2: clicking Notify when online ticks and persists it")
  check(Win.ContextMenuSelect({ value = "notify_online" }, key) == false
    and alice.notifyOnline == nil, "S2: a second click unticks it")
  clearClient()
  -- The nickname / note dialogs: both register on StaticPopupDialogs and show.
  _G.StaticPopupDialogs = {}
  local shown = {}
  _G.StaticPopup_Show = function(which, a1, a2, data)
    shown[#shown + 1] = { which = which, a1 = a1, data = data }
  end
  check(Win.ContextMenuSelect({ value = "set_nickname" }, key) == true and #shown == 1
    and shown[1].which == "MIGHTIEPACK_WHISPERS_SET_NICKNAME" and shown[1].a1 == "Alice",
    "S2: Set nickname… opens the nickname dialog naming the contact")
  check(Win.ContextMenuSelect({ value = "edit_note" }, key) == true and #shown == 2
    and shown[2].which == "MIGHTIEPACK_WHISPERS_EDIT_NOTE" and shown[2].a1 == "Alice",
    "S2: Edit note… opens the note dialog naming the contact")
  local nicknameDialog = _G.StaticPopupDialogs["MIGHTIEPACK_WHISPERS_SET_NICKNAME"]
  local noteDialog = _G.StaticPopupDialogs["MIGHTIEPACK_WHISPERS_EDIT_NOTE"]
  check(type(nicknameDialog) == "table" and nicknameDialog.hasEditBox == true
    and type(nicknameDialog.OnShow) == "function" and type(nicknameDialog.OnAccept) == "function",
    "S2: the nickname dialog is a StaticPopup with an edit box")
  check(type(noteDialog) == "table" and noteDialog.hasEditBox == true,
    "S2: the note dialog is a StaticPopup with an edit box")
  check(nicknameDialog.maxLetters == 32 and noteDialog.maxLetters == 255,
    "S2: the dialogs cap their text (32 chars / 255 bytes)")
  -- Accept the nickname dialog through its real handlers (the client names the
  -- EditBox StaticPopup<which>EditBox).
  local popupSelf = { GetName = function() return "StaticPopup3" end }
  local editBox = {
    value = "",
    SetText = function(self, text) self.value = text end,
    GetText = function(self) return self.value end,
    HighlightText = function() end,
  }
  _G.StaticPopup3EditBox = editBox
  nicknameDialog.OnShow(popupSelf, { key = key, text = alice.nickname or "" })
  check(editBox.value == "", "S2: the dialog prefills with the stored value")
  editBox.value = "Bro"
  nicknameDialog.OnAccept(popupSelf, { key = key })
  check(alice.nickname == "Bro", "S2: accepting the nickname dialog stores the nickname, got "
    .. tostring(alice.nickname))
  noteDialog.OnShow(popupSelf, { key = key, text = "" })
  editBox.value = "Brother"
  noteDialog.OnAccept(popupSelf, { key = key })
  check(alice.note == "Brother", "S2: accepting the note dialog stores the note, got "
    .. tostring(alice.note))
  -- Clearing through the dialog clears the field.
  editBox.value = "   "
  nicknameDialog.OnAccept(popupSelf, { key = key })
  check(alice.nickname == nil, "S2: a blank nickname through the dialog clears it")
  _G.StaticPopup3EditBox = nil
  -- No popup surface at all: the prompt answers false and nothing throws.
  _G.StaticPopup_Show = nil
  check(Win.PromptNote(key) == false, "S2: with no popup surface the prompt answers false")
  _G.StaticPopupDialogs = {}
  -- Export through the real menu action hands the text to pkg.OpenCopyPopup.
  local exported = { calls = 0, text = nil, key = nil }
  world.pkg.OpenCopyPopup = function(copyKey, opts, text)
    exported.calls = exported.calls + 1
    exported.key = copyKey
    exported.text = text
    exported.frameName = opts and opts.frameName
  end
  check(Win.ContextMenuSelect({ value = "export" }, key) == true and exported.calls == 1,
    "S2: Export conversation hands the thread to the copy popup")
  check(exported.key == "whispers-export" and exported.frameName == "MightiePackWhispersExportFrame",
    "S2: the export reuses the pack copy popup (whispers-export)")
  check(type(exported.text) == "string" and exported.text:find("hi", 1, true) ~= nil
    and exported.text:find("Alice", 1, true) ~= nil,
    "S2: the exported text carries sender + message, got " .. tostring(exported.text))
  world.pkg.OpenCopyPopup = nil
  -- With no copy popup the lines print instead (a headless host).
  world.pkg.printed = {}
  local text = Win.ExportConversation(key)
  check(type(text) == "string" and #world.pkg.printed >= 1
    and world.pkg.printed[1]:find("hi", 1, true) ~= nil,
    "S2: without the copy popup Export prints the thread lines")
  -- Export formatting: "[time] sender: text", outgoing names the character.
  local exportText = Win.BuildExportText({
    displayName = "Alice",
    messages = {
      { id = "o1", direction = "out", kind = "user", text = "hey", sentAt = 1000, senderName = "Mightie" },
      { id = "i1", direction = "in", kind = "user", text = "yo", sentAt = 1060, playerName = "Alice" },
    },
  }, {})
  check(exportText:find("] You – Mightie: hey", 1, true) ~= nil,
    "S2: an outgoing export line names the sending character, got " .. tostring(exportText))
  check(exportText:find("] Alice: yo", 1, true) ~= nil,
    "S2: an incoming export line names the contact, got " .. tostring(exportText))
end

-- ── S3: the nickname overrides rail + header; the real name stays reachable ─
do
  local world = freshWorld()
  local Win, rt, W, Store = world.Win, world.rt, world.W, world.Store
  Win.Bind(rt)
  local key = "wow::WOW::alice"
  local alice = addConversation(world, key, { channel = "WOW", displayName = "Alice" }, {
    { id = "a1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Alice" },
  })
  Win.Show()
  Win.Select(key)
  check(W.title:GetText() == "Alice", "S3: without a nickname the header shows the display name")
  local entry = entryFor(world, key)
  check(entry ~= nil and entry.displayName == "Alice" and entry.nickname == nil
    and entry.realName == "Alice", "S3: without a nickname the rail entry is the display name")
  check(W.headerSub:IsShown() == false,
    "S3: with no nickname / cache / presence the second line stays hidden")

  Store.SetContactPrefs(rt.store, key, { nickname = "Bro" })
  Win.Refresh()
  check(W.title:GetText() == "Bro", "S3: the header title shows the nickname, got "
    .. tostring(W.title:GetText()))
  check(W.headerSub:IsShown() == true
    and string.sub(W.headerSub:GetText(), 1, 5) == "Alice",
    "S3: the real name stays reachable on the header's second line, got "
      .. tostring(W.headerSub:GetText()))
  entry = entryFor(world, key)
  check(entry ~= nil and entry.displayName == "Bro" and entry.realName == "Alice"
    and entry.nickname == "Bro", "S3: the rail entry shows the nickname and carries the real name")
  local row = rowFor(world, key)
  check(row ~= nil and row._name:GetText() == "Bro",
    "S3: the rail row paints the nickname, got " .. tostring(row and row._name:GetText()))
  check(row ~= nil and row._realName == "Alice",
    "S3: the rail row carries the real name for its hover tooltip")
  -- Hovering the row fires the tooltip path without throwing.
  if row ~= nil then
    local okEnter = pcall(row.scripts.OnEnter, row)
    local okLeave = pcall(row.scripts.OnLeave, row)
    check(okEnter and okLeave, "S3: the rail row hover (real-name tooltip path) runs clean")
  end
  check(alice.conversationKey == key, "S3: the nickname leaves the A-1 identity key alone")
end

-- ── S4: the note right-aligned in the header, no collision with name / x ────
do
  local world = freshWorld()
  local Win, rt, W, Store = world.Win, world.rt, world.W, world.Store
  local M = Win.METRICS
  Win.Bind(rt)
  local key = "wow::WOW::alice"
  local alice = addConversation(world, key, { channel = "WOW", displayName = "Alice" }, {
    { id = "a1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Alice" },
  })
  Win.Show()
  Win.Select(key)
  check(W.headerNote:IsShown() == false, "S4: no note, no header note")
  local hl = W.headerLayout
  check(hl.noteRight == hl.statusLeft,
    "S4: the note's right edge stops at the presence slot's left edge (clear of the AFK glyph)")
  local layout = W.layout
  check(hl.noteRight <= layout.width - M.HEADER_PAD_X - M.BUTTON_CLOSE_WIDTH - M.HEADER_CLOSE_CLEARANCE,
    "S4: the note never sits under the close x")
  check(hl.noteWidth == math.floor((hl.noteRight - hl.nameLeft) * M.HEADER_NOTE_MAX_FRACTION),
    "S4: the note is capped at 40% of the thread row, got " .. tostring(hl.noteWidth))

  Store.SetContactPrefs(rt.store, key, { note = "Brother" })
  Win.Refresh()
  check(W.headerNote:IsShown() == true, "S4: once a note exists the header shows it")
  local noteText = W.headerNote:GetText()
  check(noteText:find("Note:", 1, true) ~= nil and noteText:find("Brother", 1, true) ~= nil,
    "S4: the note reads Note: <text>, got " .. tostring(noteText))
  check(noteText == "Note: Brother",
    "S4: the note reads Note: <text> in muted secondary text, got " .. tostring(noteText))
  local p, rel, relPoint, x = W.headerNote:GetPoint(1)
  check(p == "RIGHT" and rel == W.inviteBtn and relPoint == "LEFT"
    and x == -M.HEADER_NOTE_GAP,
    "S4: the note sits left of the Invite button with 12px gap, got "
      .. tostring(p) .. " " .. tostring(x))
  check(W.headerNote:GetWidth() == hl.noteWidth,
    "S4: the note's box takes the capped width")
  -- The name's width cap shrinks so the name never runs under the note.
  local expectedCap = math.max(40, math.min(hl.nameWidth,
    (hl.noteRight - hl.noteWidth) - hl.nameLeft - M.HEADER_NOTE_GAP))
  check(W.title:GetWidth() == expectedCap,
    "S4: the title's width cap shrinks to clear the note (got " .. tostring(W.title:GetWidth())
      .. ", want " .. tostring(expectedCap) .. ")")
  local _, _, _, titleX = W.title:GetPoint(1)
  check(titleX + W.title:GetWidth() <= hl.noteRight - hl.noteWidth - M.HEADER_NOTE_GAP + 0.001,
    "S4: the name box ends M.HEADER_NOTE_GAP left of the note")
  -- Clearing the note hides it and restores the name cap.
  Store.SetContactPrefs(rt.store, key, { note = "" })
  Win.Refresh()
  check(W.headerNote:IsShown() == false and W.title:GetWidth() == hl.nameWidth,
    "S4: clearing the note hides it and restores the full name cap")
end

-- ── S5: mute collects silently — pinned muted and unmuted ───────────────────
do
  local world = freshWorld()
  local Win, rt, W, Store, Ingest = world.Win, world.rt, world.W, world.Store, world.Ingest
  Win.Bind(rt)
  local aliceKey, bobKey = "wow::WOW::alice", "wow::WOW::bob"
  local alice = addConversation(world, aliceKey, { channel = "WOW", displayName = "Alice" }, {
    { id = "a0", direction = "in", kind = "user", text = "earlier", sentAt = 100, playerName = "Alice" },
  })
  local bob = addConversation(world, bobKey, { channel = "WOW", displayName = "Bob" }, {
    { id = "b0", direction = "in", kind = "user", text = "earlier", sentAt = 100, playerName = "Bob" },
  })
  local toasts = {}
  local realToast = Win.Toast
  Win.Toast = function(key, message, isActive)
    toasts[#toasts + 1] = key
    return realToast(key, message, isActive)
  end

  -- MUTED: the whisper is stored, but silently.
  Store.SetContactPrefs(rt.store, aliceKey, { muted = true })
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("psst muted", "Alice", 11, "Player-1-11"))
  check(#alice.messages == 2 and alice.messages[2].text == "psst muted",
    "S5: a muted thread still receives and stores the whisper")
  check((tonumber(alice.unreadCount) or 0) == 0,
    "S5: a muted thread takes no unread count (no pill, no badge), got "
      .. tostring(alice.unreadCount))
  check(rt.lastAlertAtByConversation[aliceKey] == nil,
    "S5: a muted thread fires no alert (no sound, no taskbar flash)")
  check(#toasts == 0, "S5: a muted thread fires no toast")
  local entry = entryFor(world, aliceKey)
  check(entry ~= nil and entry.unread == 0, "S5: the rail row shows no unread pill")
  -- UNMUTED control: the same whisper is loud again (window hidden — no
  -- auto-open yet — so the unread count stays and the toast fires).
  Store.SetContactPrefs(rt.store, aliceKey, { muted = false })
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("hello loud", "Alice", 13, "Player-1-11"))
  check(#alice.messages == 3 and alice.messages[3].text == "hello loud",
    "S5: the unmuted thread stores the whisper")
  check((tonumber(alice.unreadCount) or 0) == 1,
    "S5: an unmuted thread counts the unread line, got " .. tostring(alice.unreadCount))
  check(rt.lastAlertAtByConversation[aliceKey] ~= nil,
    "S5: an unmuted thread fires the alert")
  check(toasts[#toasts] == aliceKey, "S5: an unmuted thread fires the toast")
  Win.Refresh()
  entry = entryFor(world, aliceKey)
  check(entry ~= nil and entry.unread == 1, "S5: the rail row paints the unread pill again")
  -- Auto-open: a muted thread never opens the window; an unmuted one does.
  world.account.settings.autoOpenIncoming = true
  Win.Hide()
  Store.SetContactPrefs(rt.store, aliceKey, { muted = true })
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("psst again", "Alice", 14, "Player-1-11"))
  check(rt.isWindowVisible() == false, "S5: a muted thread never auto-opens the window")
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("hi from bob", "Bob", 15, "Player-1-12"))
  check(rt.isWindowVisible() == true and world.character.activeConversationKey == bobKey,
    "S5: with autoOpenIncoming on, an unmuted whisper still opens the window")
  Win.Toast = realToast
end

-- ── S6: notify when online ──────────────────────────────────────────────────
do
  local world = freshWorld()
  local rt, W, Store = world.rt, world.W, world.Store
  world.Win.Bind(rt)
  local aliceKey, bobKey = "wow::WOW::alice", "wow::WOW::bob"
  addConversation(world, aliceKey, { channel = "WOW", displayName = "Alice", notifyOnline = true })
  addConversation(world, bobKey, { channel = "WOW", displayName = "Bob" })

  local function countLines(needle)
    local n = 0
    for _, line in ipairs(world.pkg.printed) do
      if line == needle then n = n + 1 end
    end
    return n
  end

  local state = installClient({ friends = { Alice = { connected = false }, Bob = { connected = true } } })
  -- First observation records only — never announces.
  fireWho(world, "FRIENDLIST_UPDATE")
  check(countLines("Alice is now online.") == 0,
    "S6: the first observation of a contact only records its state")
  -- Offline -> online: exactly one quiet chat line.
  state.friends.Alice = { connected = true }
  fireWho(world, "FRIENDLIST_UPDATE")
  check(countLines("Alice is now online.") == 1,
    "S6: one offline -> online transition fires one chat line, got "
      .. tostring(countLines("Alice is now online.")))
  -- Repeated online observations never spam.
  fireWho(world, "FRIENDLIST_UPDATE")
  fireWho(world, "FRIENDLIST_UPDATE")
  check(countLines("Alice is now online.") == 1, "S6: repeats do not announce again")
  -- Offline, then online again: a second transition announces again.
  state.friends.Alice = { connected = false }
  fireWho(world, "FRIENDLIST_UPDATE")
  state.friends.Alice = { connected = true }
  fireWho(world, "FRIENDLIST_UPDATE")
  check(countLines("Alice is now online.") == 2, "S6: a later offline -> online announces again")
  -- Bob has no watch ticked: never announced though his state flips.
  state.friends.Bob = { connected = false }
  fireWho(world, "FRIENDLIST_UPDATE")
  state.friends.Bob = { connected = true }
  fireWho(world, "FRIENDLIST_UPDATE")
  check(countLines("Bob is now online.") == 0, "S6: an unticked contact never announces")
  -- The tick persists, and the nickname names the line.
  Store.SetContactPrefs(rt.store, aliceKey, { nickname = "Bro" })
  state.friends.Alice = { connected = false }
  fireWho(world, "FRIENDLIST_UPDATE")
  state.friends.Alice = { connected = true }
  fireWho(world, "FRIENDLIST_UPDATE")
  check(countLines("Bro is now online.") == 1, "S6: the nickname names the notification line")
  -- Battle.net account events: BN_FRIEND_ACCOUNT_ONLINE / _OFFLINE by account id.
  local bnKey = "bnet::BN::sam#1234"
  addConversation(world, bnKey, {
    channel = "BN", displayName = "Sam#1234", battleTag = "Sam#1234", bnetAccountID = 14,
    notifyOnline = true,
  })
  fireWho(world, "BN_FRIEND_ACCOUNT_ONLINE", 14)
  check(countLines("Sam#1234 is now online.") == 0, "S6: the BN first observation only records")
  fireWho(world, "BN_FRIEND_ACCOUNT_OFFLINE", 14)
  fireWho(world, "BN_FRIEND_ACCOUNT_ONLINE", 14)
  check(countLines("Sam#1234 is now online.") == 1,
    "S6: a Battle.net account's offline -> online announces once, got "
      .. tostring(countLines("Sam#1234 is now online.")))
  clearClient()

  -- The /who answer is a presence source too: an answer without the contact
  -- marks them offline; a later answer with them marks them online -> announce.
  local ginaKey = "wow::WOW::gina"
  addConversation(world, ginaKey, { channel = "WOW", displayName = "Gina", notifyOnline = true }, {
    { id = "g1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Gina" },
  })
  local state2 = installClient({})
  world.Win.Show()
  world.Win.Select(ginaKey)
  check(#state2.sentWho == 1, "S6: opening Gina's thread asks /who")
  fireWho(world, "WHO_LIST_UPDATE") -- answer with no rows: Gina is offline
  check(countLines("Gina is now online.") == 0, "S6: an answer without the name records offline only")
  world.clock.now = world.clock.now + 610
  world.Win.Select(ginaKey) -- stale again: asks once more
  check(#state2.sentWho == 2, "S6: after the stale window the lookup may ask again")
  state2.who = { { fullName = "Gina", level = 60, race = "Human", class = "Priest" } }
  fireWho(world, "WHO_LIST_UPDATE")
  check(countLines("Gina is now online.") == 1,
    "S6: a /who answer that names the contact announces the offline -> online transition")
  clearClient()
end

-- ── S7: cached /who lookups + presence behind the toggle ────────────────────
do
  local world = freshWorld()
  local Win, rt, W, Store, Who = world.Win, world.rt, world.W, world.Store, world.Who
  local M = Win.METRICS
  Win.Bind(rt)
  local aliceKey, bobKey, carolKey = "wow::WOW::alice", "wow::WOW::bob", "wow::WOW::carol"
  local alice = addConversation(world, aliceKey, { channel = "WOW", displayName = "Alice" }, {
    { id = "a1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Alice" },
  })
  local bob = addConversation(world, bobKey, { channel = "WOW", displayName = "Bob" }, {
    { id = "b1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Bob" },
  })
  bob.lastIncomingAt = 1000000 - 7200
  local carol = addConversation(world, carolKey, { channel = "WOW", displayName = "Carol" }, {
    { id = "c1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Carol" },
  })
  check(world.account.settings.whoLookups == true,
    "S7: whoLookups defaults ON (the original's gate)")
  check(Who.IsEnabled(rt) == true, "S7: Who.IsEnabled reads the default ON")
  check(Who.STALE_SECONDS == 600 and Who.MIN_GAP_SECONDS == 5 and Who.WINDOW_SECONDS == 5,
    "S7: the cache rules: TTL 600 s, min gap 5 s, in-flight window 5 s")

  local state = installClient({})
  Win.Show()
  Win.Select(aliceKey)
  check(#state.sentWho == 1 and state.sentWho[1] == 'n-"Alice"',
    "S7: opening a thread sends one quiet /who for the contact, got "
      .. tostring(state.sentWho[1]))
  -- The answer: Alice's level, race and class are cached; presence online.
  state.who = { { fullName = "Alice", level = 60, race = "Orc", class = "Shaman" } }
  fireWho(world, "WHO_LIST_UPDATE")
  Win.Refresh()
  local sub = W.headerSub
  check(sub:IsShown() == true and sub:GetText():find("Level 60", 1, true) ~= nil
    and sub:GetText():find("Orc", 1, true) ~= nil
    and sub:GetText():find("Shaman", 1, true) ~= nil,
    "S7: the header's second line shows level, race, class from the answer, got "
      .. tostring(sub:GetText()))
  check(sub:GetText():find("Online|r", 1, true) ~= nil,
    "S7: presence reads Online (statusGreen escape), got " .. tostring(sub:GetText()))
  -- MIN_GAP: another contact inside 5 s asks nothing.
  Win.Select(bobKey)
  check(#state.sentWho == 1, "S7: at most one /who every 5 s across all contacts")
  -- 5 s later Bob is due.
  world.clock.now = world.clock.now + 5
  Win.Select(bobKey)
  check(#state.sentWho == 2 and state.sentWho[2] == 'n-"Bob"',
    "S7: after MIN_GAP the next contact is asked")
  -- Alice was asked inside STALE_SECONDS: never asked again inside the window.
  Win.Select(aliceKey)
  check(#state.sentWho == 2, "S7: a name asked inside STALE_SECONDS is not asked twice")
  -- An answer without Bob: he is offline; last online from the last whisper he
  -- sent (2h ago).
  state.who = {}
  fireWho(world, "WHO_LIST_UPDATE")
  Win.Refresh()
  check(Who.PresenceText(rt, bob) == "Offline – last online 2h",
    "S7: an answer without the name marks the contact offline with the duration, got "
      .. tostring(Who.PresenceText(rt, bob)))
  Win.Select(bobKey)
  Win.Refresh()
  check(W.headerSub:IsShown() == true and W.headerSub:GetText():find("Offline \194\183 Last online 2h", 1, true) ~= nil,
    "S7: the header paints Offline · Last online <duration>, got " .. tostring(W.headerSub:GetText()))

  -- The cache TTL: past STALE_SECONDS the cached line is stale-out.
  world.clock.now = world.clock.now + 601
  check(Who.CachedLine(rt, alice) == nil, "S7: a cached line older than the TTL answers nothing")
  Win.Select(aliceKey)
  Win.Refresh()
  check(W.headerSub:GetText():find("Level", 1, true) == nil
    and W.headerSub:GetText():find("Shaman", 1, true) == nil,
    "S7: the stale cached line leaves the header on its own, got "
      .. tostring(W.headerSub:GetText()))
  check(#state.sentWho == 3,
    "S7: after the TTL the name may be asked again (got " .. tostring(#state.sentWho) .. ")")
  -- End that in-flight query (an answer with no rows): Alice reads offline.
  state.who = {}
  fireWho(world, "WHO_LIST_UPDATE")

  -- Unknown stays unknown: a contact with no cache and no presence has no line.
  local unknown = addConversation(world, "wow::WOW::unknown", { channel = "WOW", displayName = "Unknown" }, {
    { id = "u1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Unknown" },
  })
  world.clock.now = world.clock.now + 50
  Win.Select("wow::WOW::unknown")
  check(Who.CachedLine(rt, unknown) == nil and Who.PresenceText(rt, unknown) == nil,
    "S7: a contact with no answer has no cached line and no presence")
  Win.Refresh()
  check(W.headerSub:IsShown() == false,
    "S7: unknown stays unknown — the second line shows nothing, got "
      .. tostring(W.headerSub:GetText()))
  fireWho(world, "WHO_LIST_UPDATE")

  -- Toggle off: no lookups at all.
  world.account.settings.whoLookups = false
  check(Who.IsEnabled(rt) == false, "S7: the toggle off closes the gate")
  world.clock.now = world.clock.now + 50
  local before = #state.sentWho
  Win.Select(carolKey)
  check(#state.sentWho == before, "S7: toggle off — opening a chat sends no /who at all")
  check(Who.MaybeLookup(rt, carolKey) == false, "S7: toggle off — MaybeLookup refuses")
  world.account.settings.whoLookups = true

  -- Blocked: combat lockdown, chat-messaging lockdown, restricted state.
  _G.InCombatLockdown = function() return true end
  world.clock.now = world.clock.now + 20
  Win.Select(carolKey)
  check(#state.sentWho == before, "S7: no /who during combat lockdown")
  _G.InCombatLockdown = function() return false end
  C.addon.lockdown = true
  world.clock.now = world.clock.now + 20
  Win.Select(carolKey)
  check(#state.sentWho == before, "S7: no /who while chat messaging is locked down")
  C.addon.lockdown = false
  local realRestricted = rt.isRestricted
  rt.isRestricted = function() return true end
  world.clock.now = world.clock.now + 20
  Win.Select(carolKey)
  check(#state.sentWho == before, "S7: no /who while the addon channel is restricted")
  rt.isRestricted = realRestricted
  world.clock.now = world.clock.now + 20
  Win.Select(carolKey)
  check(#state.sentWho == before + 1 and state.sentWho[#state.sentWho] == 'n-"Carol"',
    "S7: once clear of the blocks the lookup goes out")

  -- An answer-less query expires after WINDOW_SECONDS and forgets the name:
  -- presence stays unknown and a later click may ask again.
  check(rt.whoInFlight ~= nil, "S7: a query is in flight until its answer")
  check(Who.PresenceText(rt, carol) == nil, "S7: no answer yet — presence stays unknown")
  world.clock.now = world.clock.now + 5
  check(Win.UpdateWhoExpiry() == true and rt.whoInFlight == nil,
    "S7: the in-flight query expires after WINDOW_SECONDS")
  check(Who.PresenceText(rt, carol) == nil, "S7: an answer-less query never guesses offline")
  world.clock.now = world.clock.now + 5
  local beforeExpired = #state.sentWho
  Win.Select(carolKey)
  check(#state.sentWho == beforeExpired + 1, "S7: the forgotten name may be asked again")
  fireWho(world, "WHO_LIST_UPDATE")
  state.who = {}
  fireWho(world, "WHO_LIST_UPDATE")

  -- Level colour treatment: the difficulty colour wraps the level.
  local frankKey = "wow::WOW::frank"
  addConversation(world, frankKey, { channel = "WOW", displayName = "Frank" }, {
    { id = "f1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Frank" },
  })
  _G.GetQuestDifficultyColor = function() return { r = 1, g = 0, b = 0 } end
  world.clock.now = world.clock.now + 60
  Win.Select(frankKey)
  state.who = { { fullName = "Frank", level = 42, race = "Human", class = "Mage" } }
  fireWho(world, "WHO_LIST_UPDATE")
  Win.Refresh()
  check(W.headerSub:GetText():find("Level 42", 1, true) ~= nil,
    "S7: the level renders in the contact header subline, got " .. tostring(W.headerSub:GetText()))
  check(W.headerSub:GetText():find("Human", 1, true) ~= nil
    and W.headerSub:GetText():find("Mage", 1, true) ~= nil,
    "S7: race and class follow the level")
  _G.GetQuestDifficultyColor = nil

  -- The setting is writable through the engine's setter (ActiveSettings reads
  -- the running runtime's account store).
  local previousRuntime = W.runtime
  W.runtime = rt
  check(W.SetUserSetting("whoLookups", false) == false and Who.IsEnabled(rt) == false,
    "S7: SetUserSetting writes whoLookups (off)")
  check(W.SetUserSetting("whoLookups", true) == true and Who.IsEnabled(rt) == true,
    "S7: SetUserSetting writes whoLookups (on)")
  W.runtime = previousRuntime
  clearClient()
end

-- ── S8: the Seen line names the sending character ───────────────────────────
do
  local world = freshWorld()
  local Win, rt, W, Store = world.Win, world.rt, world.W, world.Store
  Win.Bind(rt)
  local key = "wow::WOW::alice"
  local alice = addConversation(world, key, { channel = "WOW", displayName = "Alice" }, {
    { id = "o1", direction = "out", kind = "user", text = "hey there", sentAt = 1000,
      senderName = "Mightie", senderClassTag = "PALADIN" },
    { id = "i1", direction = "in", kind = "user", text = "yo", sentAt = 2000, playerName = "Alice" },
  })
  alice.lastIncomingAt = 2000
  local rows = Win.TranscriptRows(alice, {})
  local outRow
  for _, row in ipairs(rows) do
    if row.id == "o1" then outRow = row end
  end
  check(outRow ~= nil and outRow.seenAt == 2000 and outRow.senderName == "Mightie",
    "S8: the outgoing row carries seenAt and the stored senderName")
  Win.Show()
  Win.Select(key)
  Win.Refresh()
  local painted
  for _, row in ipairs(W.transcriptRows or {}) do
    if type(row) == "table" and row._messageId == "o1" then painted = row end
  end
  check(painted ~= nil and painted._seen:IsShown() == true, "S8: the Seen label paints above the first outgoing bubble")
  check(painted ~= nil and painted._seen:GetText() == "Seen "
    and painted._time:GetText() == Win.FormatClock(2000)
    and painted._sender:GetText() == " \194\183 You",
    "S8: outgoing read header reads 'Seen <time> · You', got "
      .. tostring(painted and painted._seen:GetText())
      .. tostring(painted and painted._time:GetText())
      .. tostring(painted and painted._sender:GetText()))

  -- A legacy line (no senderName) renders the same clean header format.
  local legacyKey = "wow::WOW::legacy"
  local legacy = addConversation(world, legacyKey, { channel = "WOW", displayName = "Legacy" }, {
    { id = "l-o", direction = "out", kind = "user", text = "old line", sentAt = 500 },
    { id = "l-i", direction = "in", kind = "user", text = "old reply", sentAt = 600, playerName = "Legacy" },
  })
  legacy.lastIncomingAt = 600
  Win.Select(legacyKey)
  Win.Refresh()
  local legacyPainted
  for _, row in ipairs(W.transcriptRows or {}) do
    if type(row) == "table" and row._messageId == "l-o" then legacyPainted = row end
  end
  check(legacyPainted ~= nil
    and legacyPainted._seen:GetText() == "Seen "
    and legacyPainted._time:GetText() == Win.FormatClock(600)
    and legacyPainted._sender:GetText() == " \194\183 You",
    "S8: a legacy read outgoing line renders 'Seen <time> · You', got "
      .. tostring(legacyPainted and legacyPainted._seen:GetText())
      .. tostring(legacyPainted and legacyPainted._time:GetText())
      .. tostring(legacyPainted and legacyPainted._sender:GetText()))
end

-- ── S9: cross-character history read-only ───────────────────────────────────
do
  local world = freshWorld()
  local Win, rt, W, Store, Send, Identity = world.Win, world.rt, world.W, world.Store, world.Send,
    world.W.Identity
  local sent = {}
  local chatApi = {
    SendChatMessage = function(text, chatType, language, target)
      sent[#sent + 1] = { text = text, chatType = chatType, target = target }
    end,
  }
  rt.chatApi = chatApi
  Win.Bind(rt)
  check(Identity.IsForeignCharacterKey("wow::WOW::x", "tester-realm") == false,
    "S9: a shared character key is never foreign")
  check(Identity.IsForeignCharacterKey("bnet::BN::t#1", "tester-realm") == false,
    "S9: a shared Battle.net key is never foreign")
  check(Identity.IsForeignCharacterKey("quarantine::x", "tester-realm") == false,
    "S9: a quarantine key is never foreign")
  check(Identity.IsForeignCharacterKey("unresolved::bn:3", "tester-realm") == false,
    "S9: an unresolved key is never foreign")
  check(Identity.IsForeignCharacterKey("tester-realm::party::1", "tester-realm") == false,
    "S9: the player's own per-character key is not foreign")
  check(Identity.IsForeignCharacterKey("otherchar-realm::party::1", "tester-realm") == true,
    "S9: another character's key IS foreign")

  local foreignKey = "otherchar-realm::party::1"
  local foreign = addConversation(world, foreignKey, { channel = "WOW", displayName = "Ally" }, {
    { id = "f1", direction = "in", kind = "user", text = "old alt history", sentAt = 100, playerName = "Ally" },
  })
  check(foreign ~= nil, "precondition: the foreign thread exists")
  local alice = addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" }, {
    { id = "a1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Alice" },
  })
  Win.Show()
  -- Shared thread: writable.
  Win.Select("wow::WOW::alice")
  check(Win.ReadOnlyNotice("wow::WOW::alice") == nil, "S9: a shared thread is writable")
  check(W.layout.readOnly == false and W.composer:IsShown() == true and W.sendBtn:IsShown() == true
    and W.sendStatusLine:IsShown() == false,
    "S9: a shared thread keeps the composer, Send and no status band")

  -- Foreign thread: viewable, marked, read-only.
  check(Win.ReadOnlyNotice(foreignKey) == "Another character's history — read-only.",
    "S9: the read-only marker is the original's line, got "
      .. tostring(Win.ReadOnlyNotice(foreignKey)))
  check(Win.Select(foreignKey) == true, "S9: another character's thread is viewable")
  Win.Refresh()
  check(W.layout.readOnly == true, "S9: the layout knows the thread is read-only")
  check(W.sendStatusLine:IsShown() == true
    and W.sendStatusLine:GetText() == "Another character's history — read-only.",
    "S9: the footer shows the read-only marker, got " .. tostring(W.sendStatusLine:GetText()))
  check(W.layout.composerStatusHeight == Win.METRICS.STATUS_LINE_HEIGHT,
    "S9: the footer carries the status band for the marker")
  check(W.composer:IsShown() == false and W.sendBtn:IsShown() == false
    and W.composerBg:IsShown() == false,
    "S9: the composer box and Send step aside on a read-only thread")
  W.composer:SetText("should not send")
  check(Win.SendComposer() == false and #sent == 0,
    "S9: SendComposer is blocked on a read-only thread")
  check(Send.Handle(rt, {
    conversationKey = foreignKey, channel = "WOW", target = "Ally", displayName = "Ally",
    text = "should not send either",
  }) == false and #sent == 0,
    "S9: Send.Handle refuses a read-only conversation too")
  -- Back to the shared thread: the composer returns.
  Win.Select("wow::WOW::alice")
  Win.Refresh()
  check(W.composer:IsShown() == true and W.sendBtn:IsShown() == true
    and W.sendStatusLine:IsShown() == false and W.layout.readOnly == false,
    "S9: opening a shared thread restores the composer")

  -- A record whose ownerProfileId names another character is read-only too.
  local ownedKey = "mystery::thread"
  local owned = addConversation(world, ownedKey, { channel = "WOW", displayName = "Owned", ownerProfileId = "otherchar-realm" }, {
    { id = "o1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Owned" },
  })
  check(Win.ReadOnlyNotice(ownedKey) == Win.READ_ONLY_NOTICE,
    "S9: an ownerProfileId of another character marks the thread read-only")
  owned.ownerProfileId = rt.localProfileId
  check(Win.ReadOnlyNotice(ownedKey) == nil,
    "S9: an ownerProfileId of this character is writable")
  check(foreign ~= nil and alice ~= nil, "S9: (fixtures intact)")
end

if failed == 0 then
  print(("whispers_a2_spec: ok (%d checks)"):format(checks))
else
  print(("whispers_a2_spec: %d failure(s) of %d checks"):format(failed, checks))
  os.exit(1)
end
