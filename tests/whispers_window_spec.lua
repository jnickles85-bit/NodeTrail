-- whispers_window_spec.lua — Whispers P1b: the floating window + UX
-- (spec §13, §20 A10, §6 callbacks).
--
-- Pins:
--   W1  layout math — contactsHeight = height - topBarHeight;
--       contentWidth = width - contactsWidth - 1;
--       threadHeight = contentHeight - composerHeight - 1; contacts clamp /
--       collapse hysteresis (110 / 125) / expanded-window width;
--   W2  the §6 callbacks bind: toggle, setWindowVisible, refreshWindow,
--       scheduleRefresh, isConversationOpen, isWindowVisible, startConversation;
--   W3  the frame: one movable frame (Theme tokens), defaults 900×560, min 640,
--       geometry restored from MightiePackWhisperCharDB.window at first open and
--       persisted on drag stop / resize end;
--   W4  the contacts rail: sort (pinned, sortOrder 0 last, lastActivityAt desc,
--       displayName asc), search, BattleTag "#number" hiding (unless clashing),
--       unread badge, AFK/DND/offline glyph, relative time, class-coloured name;
--   W5  selection: marks read, persists activeConversationKey, closing keeps the
--       selection, isConversationOpen = visible AND selected;
--   W6  refresh scheduling: dirty flag flushed at most once per frame; no
--       rebuild inside a request / event handler; perf counters counted once;
--   W7  the composer: SetMaxBytes(800), MessageSplit.Count ≤ 4 parts with
--       restore of the last accepted text + cursor, Enter sends via Send.Handle,
--       Shift-Enter a newline, blank sends nothing;
--   W8  auto-open: default OFF; autoOpenIncoming / autoOpenOutgoing open on the
--       new conversation unless InCombatLockdown();
--   W9  A10 controls: Pin / Mark-Read / Delete, new-whisper target entry (name
--       and BattleTag), hyperlink click (SetItemRef) + shift-click insert with
--       NO ChatEdit_InsertLink anywhere in the file, focus discipline (never
--       auto-focus on incoming, Esc clears composer focus before closing, the
--       combat-start clear);
--   W10 the transcript is deliberately absent: nothing paints a message row
--       (the transcript style is Jeremy's call).
--
-- Run from the repo root:  lua5.1 tests/whispers_window_spec.lua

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
tinsert, tremove, tsort, format = table.insert, table.remove, table.sort, string.format
format = string.format

-- ── The client's EditBox surface (what a real EditBox carries) ─────────────
local baseCreateFrame = CreateFrame
local function addEditBoxSurface(f)
  f.maxBytes = nil
  f.cursor = 0
  f.focused = false
  local baseSetText = f.SetText
  function f:SetText(text)
    baseSetText(self, text)
    -- The client fires OnTextChanged on a programmatic SetText too; the
    -- module's busy flag is what keeps that from looping.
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

local function readFile(path)
  local fh = io.open(path, "r")
  if not fh then return nil end
  local text = fh:read("*a")
  fh:close()
  return text
end

-- ── A fresh copy of the pack's Whispers module (Theme + engine + window) ────
local ENGINE_FILES = {
  "Identity.lua", "TextLimits.lua", "MessageSplit.lua", "Retention.lua",
  "Store.lua", "Transport.lua", "Pending.lua", "Ingest.lua", "Send.lua",
  "Filters.lua", "Core.lua",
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
  world.Store = world.W and world.W.Store
  world.Ingest = world.W and world.W.Ingest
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
  -- The client's own clock (Retention.resolveNow falls back to time()) must
  -- agree with the runtime's injectable now, or an internal sweep would see a
  -- different "today" than the store does.
  _G.time = function() return world.clock.now end
  world.sent = {}
  world.rt = world.W.BuildRuntime({
    accountState = account,
    characterState = character,
    localProfileId = opts.localProfileId or "tester-realm",
    localPlayerName = "Tester",
    localPlayerClassTag = "MAGE",
    now = function() return world.clock.now end,
    chatApi = opts.chatApi or {},
    bnetApi = opts.bnetApi or {},
    playerInfoByGUID = opts.playerInfoByGUID,
  })
  return world
end

local function addConversation(world, key, fields)
  local conversation = world.Store.NewRecord.New(key, fields or {})
  for field, value in pairs(fields or {}) do
    if conversation[field] == nil then
      conversation[field] = value
    end
  end
  world.rt.store.conversations[key] = conversation
  return conversation
end

local function whisperArgs(text, name, lineID, guid)
  return text, name, "Common", nil, nil, nil, 0, 0, "", 0, lineID, guid
end

local function frameOf(world)
  return world.W.frame
end

-- ── W1: layout math (spec §13) ──────────────────────────────────────────────
do
  local world = freshWorld()
  local Win = world.Win
  local M = Win.METRICS
  check(type(Win) == "table", "pkg.Whispers.Window exists")
  check(M.WINDOW_MIN_WIDTH == 640, "min window width is 640")
  check(M.CONTACTS_MIN_WIDTH == 180, "contacts min width is 180")
  check(M.CONTACTS_RAIL_WIDTH == 46, "rail width is 46")
  check(M.RAIL_COLLAPSE_BELOW == 110, "collapse point is 110")
  check(M.RAIL_EXPAND_ABOVE == 125, "expand point is 125")
  check(M.CONTACT_SEARCH_HEIGHT == 30 and M.CONTACT_SEARCH_MARGIN == 10,
    "search box 30 + 2×10 margins")
  check(M.SEARCH_TOTAL_HEIGHT == 50, "search strip total is 50")

  local layout = Win.CalculateLayout({}, 900, 560, 300)
  check(layout.contactsWidth == 300, "default contacts pane is 300")
  check(layout.contactsHeight == 560 - M.TOP_BAR_HEIGHT,
    "contactsHeight = height - topBarHeight (got " .. tostring(layout.contactsHeight) .. ")")
  check(layout.contentWidth == 900 - 300 - 1, "contentWidth = width - contactsWidth - 1")
  check(layout.threadHeight == layout.contentHeight - layout.composerHeight - 1,
    "threadHeight = contentHeight - composerHeight - 1")
  check(layout.contactsListHeight == layout.contactsHeight - 50,
    "contactsListHeight = contactsHeight - search strip")
  check(layout.collapsed == false, "an expanded pane is not collapsed")

  local rail = Win.CalculateLayout({ contactsCollapsed = true }, 900, 560, 300)
  check(rail.contactsWidth == 46, "a collapsed pane lays out at the 46px rail")
  check(rail.contentWidth == 900 - 46 - 1, "collapsed content width uses the rail")
  check(rail.expandedContactsWidth == 300, "collapsed keeps the expanded width it returns to")

  local minWindow = Win.CalculateLayout({}, 640, 400, 300)
  check(minWindow.contactsWidth == 300, "at min width a 300px pane still fits")
  check(minWindow.contentWidth == 640 - 300 - 1, "min-window content width")
  check(Win.ClampContactsWidth(640, 560, false) == 300,
    "contacts width clamps so the chat column keeps its minimum")
  check(Win.ClampContactsWidth(900, 560, false) == 560, "a wide pane fits in a 900px window")
  check(Win.ClampContactsWidth(900, 50, false) == 180, "contacts width never drops below 180")
  check(Win.ClampContactsWidth(900, 50, true) == 180, "collapsed clamp still floors at 180")

  check(Win.NextCollapsed(false, 109) == true, "below 110 collapses an expanded pane")
  check(Win.NextCollapsed(false, 110) == false, "at 110 the pane stays expanded")
  check(Win.NextCollapsed(true, 125) == true, "at 125 a rail stays collapsed")
  check(Win.NextCollapsed(true, 126) == false, "past 125 the rail expands")
  check(Win.ExpandedWindowWidth(300) == 640, "expanded window width floors at 640")
  check(Win.ExpandedWindowWidth(400) == 400 + 1 + 339, "expanded window width grows the window")
end

-- ── W2: Bind — the §6 callbacks ─────────────────────────────────────────────
do
  local world = freshWorld()
  local Win, rt = world.Win, world.rt
  check(rt.isWindowVisible() == false, "before Bind isWindowVisible is the Core default (false)")
  check(Win.Bind(rt) == true, "Bind returns true")
  check(type(rt.toggle) == "function" and type(rt.setWindowVisible) == "function"
    and type(rt.refreshWindow) == "function" and type(rt.scheduleRefresh) == "function"
    and type(rt.isConversationOpen) == "function" and type(rt.isWindowVisible) == "function"
    and type(rt.startConversation) == "function", "Bind sets the seven §6 callbacks")
  check(rt.isWindowVisible() == false, "the window is hidden after Bind")
  check(rt.isConversationOpen("wow::WOW::nobody") == false, "isConversationOpen is false while hidden")
  check(rt.setWindowVisible(true) == true and rt.isWindowVisible() == true,
    "setWindowVisible(true) shows the window")
  check(rt.toggle() == false and rt.isWindowVisible() == false, "toggle hides a visible window")
  check(rt.toggle() == true and rt.isWindowVisible() == true, "toggle shows a hidden window")
  rt.setWindowVisible(false)
  check(rt.isWindowVisible() == false, "setWindowVisible(false) hides it again")
end

-- ── W3: the frame, geometry restore and save ────────────────────────────────
do
  local world = freshWorld()
  local Win, rt = world.Win, world.rt
  Win.Bind(rt)
  local f = frameOf(world)
  check(type(f) == "table", "Bind builds the frame")
  check(f:GetName() == "MightiePackWhispers", "the frame is named MightiePackWhispers")
  check(f:GetWidth() == 900 and f:GetHeight() == 560, "default frame size is 900×560")
  check(f:IsShown() == false, "the frame starts hidden")
  check(type(f:GetScript("OnUpdate")) == "function", "the frame has an OnUpdate (dirty flush)")
  check(type(f:GetScript("OnDragStart")) == "function" and type(f:GetScript("OnDragStop")) == "function",
    "the frame drags")
  check(type(f:GetScript("OnKeyDown")) == "function", "the frame handles Esc (OnKeyDown)")
  check(f.hasBackdrop == true, "the frame is a Theme fill (backdrop)")
  check(type(f.backdropColor) == "table" and type(f.backdropBorderColor) == "table",
    "the frame paints windowBg + hairline from Theme tokens")

  Win.Show()
  local layout = world.W.layout
  check(layout ~= nil and layout.contentWidth == 599, "layout is computed at show (599 content)")
  check(world.W.contactsPane:GetWidth() == 300 and world.W.contactsPane:GetHeight() == 528,
    "contacts pane is 300×528")
  check(world.W.transcriptPane:GetWidth() == 599 and world.W.transcriptPane:GetHeight() == 483,
    "transcript pane is 599×483")
  check(world.W.composer:GetWidth() == 599 - world.Win.METRICS.SEND_BUTTON_WIDTH
    - world.Win.METRICS.GRIP_SIZE and world.W.composer:GetHeight() == 44,
    "composer is contentWidth - Send - grip by 44")
  check(world.W.grip ~= nil and world.W.grip:GetWidth() == 18 and world.W.grip:GetHeight() == 18,
    "the window carries a bottom-right resize grip")
  local sizingPoint = nil
  f.StartSizing = function(self, point) sizingPoint = point; self.sizing = true end
  world.W.grip:GetScript("OnMouseDown")(world.W.grip, "LeftButton")
  check(sizingPoint == "BOTTOMRIGHT", "the grip starts sizing the frame from BOTTOMRIGHT")
  f:SetSize(1040, 600)
  world.W.grip:GetScript("OnMouseUp")(world.W.grip)
  check(f.sizing == true, "the grip released sizing")
  check(world.character.window.width == 1040 and world.character.window.height == 600,
    "resize end persists the new size to MightiePackWhisperCharDB.window")
  f:SetSize(900, 560)
  local paneLeft, _, paneRel, paneX, paneY = world.W.transcriptPane:GetPoint(1)
  check(paneLeft == "TOPLEFT" and paneRel == "TOPLEFT" and paneX == 301 and paneY == -32,
    "the transcript pane sits right of the contacts pane, under the top bar")

  -- Drag stop persists geometry to MightiePackWhisperCharDB.window.
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 120, -80)
  f:SetSize(1000, 620)
  f:GetScript("OnDragStop")(f)
  local state = world.character.window
  check(state.anchorPoint == "TOPLEFT" and state.relativePoint == "TOPLEFT",
    "drag stop saves the anchor points")
  check(state.x == 120 and state.y == -80, "drag stop saves the offsets")
  check(state.width == 1000 and state.height == 620, "drag stop saves the size")

  -- Restore at first open.
  local restored = freshWorld({
    characterState = {
      window = {
        anchorPoint = "TOPLEFT", relativePoint = "TOPLEFT", x = 64, y = -48,
        width = 1040, height = 600, contactsWidth = 260, contactsCollapsed = false,
      },
    },
  })
  restored.Win.Bind(restored.rt)
  local rf = frameOf(restored)
  check(rf:GetWidth() == 1040 and rf:GetHeight() == 600, "saved size is restored at first open")
  local rp, _, rrp, rx, ry = rf:GetPoint(1)
  check(rp == "TOPLEFT" and rrp == "TOPLEFT" and rx == 64 and ry == -48,
    "saved position is restored at first open")
  restored.Win.Show()
  check(restored.W.layout.contactsWidth == 260, "saved contacts width is restored")
  check(restored.W.layout.contentWidth == 1040 - 260 - 1, "restored layout math uses the saved pane")
end

-- ── W4: the contacts rail — data, sort, filter, glyphs ──────────────────────
do
  local world = freshWorld()
  local Win, rt, Store = world.Win, world.rt, world.Store
  Win.Bind(rt)

  local function convo(key, displayName, activity, extra)
    local fields = { channel = "WOW", displayName = displayName }
    local conversation = addConversation(world, key, fields)
    conversation.lastActivityAt = activity
    for field, value in pairs(extra or {}) do
      conversation[field] = value
    end
    return conversation
  end

  convo("wow::WOW::zed", "Zed", 100, { pinned = true, sortOrder = 2 })
  convo("wow::WOW::amy", "Amy", 50, { pinned = true, sortOrder = 1 })
  convo("wow::WOW::bob", "Bob", 500, { pinned = true })
  convo("wow::WOW::cat", "Cat", 300)
  convo("wow::WOW::abe", "Abe", 300)
  convo("wow::WOW::dan", "Dan", 900)

  local entries = Win.BuildEntries(rt, nil)
  local order = {}
  for index, entry in ipairs(entries) do order[index] = entry.displayName end
  check(table.concat(order, ",") == "Amy,Zed,Bob,Dan,Abe,Cat",
    "sort: pinned (sortOrder asc, 0 unset last) then lastActivityAt desc then name asc — got "
      .. table.concat(order, ","))

  local filtered = Win.BuildEntries(rt, "a")
  local names = {}
  for index, entry in ipairs(filtered) do names[index] = entry.displayName end
  check(table.concat(names, ",") == "Amy,Dan,Abe,Cat",
    "search filters on a case-insensitive substring — got " .. table.concat(names, ","))
  check(#Win.BuildEntries(rt, "  a  ") == 4, "search trims whitespace")
  check(#Win.BuildEntries(rt, "zzz") == 0, "a query that matches nothing returns no rows")

  -- BattleTag "#number" hidden unless another friend shares the name part.
  check(Win.DisplayName("Sam#1234", {}) == "Sam", "BattleTag #number is hidden by default")
  check(Win.DisplayName("Alice", {}) == "Alice", "a character name passes through")
  local samA = convo("bnet::BN::sam#1234", "Sam#1234", 10, { channel = "BN", battleTag = "Sam#1234" })
  check(Win.DisplayName(samA.displayName, Win.CollectClashingBattleTags(rt.store)) == "Sam",
    "a lone Sam keeps the short form")
  convo("bnet::BN::sam#5678", "Sam#5678", 11, { channel = "BN", battleTag = "Sam#5678" })
  local clashes = Win.CollectClashingBattleTags(rt.store)
  check(Win.DisplayName("Sam#1234", clashes) == "Sam#1234",
    "two Sams keep their numbers so they stay tellable apart")

  -- Status glyph, badge, relative time.
  check(Win.StatusGlyph({ activeStatus = { eventName = "CHAT_MSG_AFK" } }) == "AFK", "AFK glyph")
  check(Win.StatusGlyph({ activeStatus = { eventName = "CHAT_MSG_DND" } }) == "DND", "DND glyph")
  check(Win.StatusGlyph({ activeStatus = { offline = true } }) == "offline", "offline glyph")
  check(Win.StatusGlyph({}) == nil, "no status, no glyph")
  check(Win.GlyphText("AFK") == "AFK" and Win.GlyphText("DND") == "DND"
    and Win.GlyphText("offline") == "off", "glyph texts")
  check(Win.BadgeText(0) == nil and Win.BadgeText(3) == "3" and Win.BadgeText(150) == "99+",
    "unread badge text")
  check(Win.RelativeTime(1000000, 1000000) == "now", "relative time: now")
  check(Win.RelativeTime(999960, 1000000) == "now", "relative time: under a minute is now")
  check(Win.RelativeTime(999700, 1000000) == "5m", "relative time: minutes")
  check(Win.RelativeTime(992800, 1000000) == "2h", "relative time: hours")
  check(Win.RelativeTime(1000000 - 3 * 86400, 1000000) == "3d", "relative time: days")
  check(Win.RelativeTime(0, 1000000) == "", "an unset activity time has no relative label")
end

-- ── W5: rail rows, class colour, selection, isConversationOpen ──────────────
do
  _G.RAID_CLASS_COLORS = { MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
  local world = freshWorld({ clock = { now = 1060 } })
  local Win, rt = world.Win, world.rt
  Win.Bind(rt)
  local alice = addConversation(world, "wow::WOW::alice", {
    channel = "WOW", displayName = "Alice", classTag = "MAGE",
  })
  alice.lastPreview = "hello there"
  alice.lastActivityAt = 1000
  alice.unreadCount = 3
  alice.activeStatus = { eventName = "CHAT_MSG_AFK" }
  local bob = addConversation(world, "wow::WOW::bob", { channel = "WOW", displayName = "Bob" })
  bob.lastActivityAt = 500
  bob.pinned = true

  Win.Show()
  local rows = world.W.railRows
  check(rows[1] ~= nil and rows[2] ~= nil, "the rail builds one row per conversation")
  check(rows[1]._key == "wow::WOW::bob", "the pinned row sorts first")
  check(rows[1]._name:GetText() == "Bob" and rows[1]._pin:GetText() == "PIN", "pinned row shows its name + PIN")
  check(rows[1]._time:GetText() == "9m", "row shows the relative time (10m rounded from 60s delta) — got "
    .. tostring(rows[1]._time:GetText()))
  check(rows[1]._badge:IsShown() == false, "a read conversation shows no badge")
  check(rows[2]._name:GetText() == "Alice", "second row is the unpinned conversation")
  check(rows[2]._preview:GetText() == "hello there", "row shows the last preview")
  check(rows[2]._badge:IsShown() == true and rows[2]._badgeText:GetText() == "3",
    "row shows the unread badge")
  check(rows[2]._glyph:GetText() == "AFK", "row shows the AFK glyph")
  check(rows[2]._name.color ~= nil and rows[2]._name.color[1] == 0.25
    and rows[2]._name.color[2] == 0.78 and rows[2]._name.color[3] == 0.92,
    "the name is class-coloured when classTag is known")
  check(rows[1]._name.color ~= nil and rows[2]._name.color ~= nil
    and rows[1]._name.color[1] ~= rows[2]._name.color[1], "a nameless class uses the text token")
  check(rows[3] == nil, "no row is built for an empty slot")

  -- isConversationOpen is visible AND selected.
  check(rt.isConversationOpen("wow::WOW::alice") == false, "nothing is open before selection")
  local row = rows[2]
  row:GetScript("OnClick")(row)
  check(world.character.activeConversationKey == "wow::WOW::alice",
    "clicking a row selects its conversation (persisted activeConversationKey)")
  check(alice.unreadCount == 0, "selecting marks the conversation read")
  check(rt.isConversationOpen("wow::WOW::alice") == true, "the selected conversation is open")
  check(rt.isConversationOpen("wow::WOW::bob") == false, "another conversation is not open")
  check(world.W.title:GetText() == "Alice", "the title shows the open contact")

  Win.Hide()
  check(rt.isConversationOpen("wow::WOW::alice") == false,
    "a hidden window opens no conversation (isActive for ingest)")
  check(world.character.activeConversationKey == "wow::WOW::alice",
    "closing the window keeps the selection")
  Win.Show()
  check(rt.isConversationOpen("wow::WOW::alice") == true, "re-opening restores the same open conversation")

  -- toggle: opens on the active conversation, or the most recent when none.
  Win.Hide()
  world.character.activeConversationKey = nil
  local opened = rt.toggle()
  check(opened == true and rt.isWindowVisible() == true, "rt.toggle opens the window")
  check(world.character.activeConversationKey == "wow::WOW::alice",
    "with no selection, /wm opens the most recent conversation (pin does not decide it)")
  _G.RAID_CLASS_COLORS = nil
end

-- ── W6: refresh scheduling — one flush per frame, none in a handler ─────────
do
  local world = freshWorld()
  local Win, rt, Perf = world.Win, world.rt, world.W.PerfCounters
  Win.Bind(rt)
  addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  Win.Show()
  Perf.Reset()
  local paints = 0
  local realRefresh = Win.Refresh
  Win.Refresh = function(...)
    paints = paints + 1
    return realRefresh(...)
  end

  rt.scheduleRefresh("ingest")
  rt.scheduleRefresh("ingest")
  rt.scheduleRefresh("ingest")
  rt.refreshWindow()
  rt.refreshWindow()
  check(paints == 0, "a request never repaints synchronously (no rebuild in a handler)")
  check(Perf.Get("refreshes") == 0, "the refresh counter counts flushes, not requests")
  check(world.W._dirty == true, "a request marks the dirty flag")

  local f = frameOf(world)
  f:GetScript("OnUpdate")(f, 0.016)
  check(paints == 1, "one OnUpdate flushes the whole batch once (got " .. paints .. ")")
  check(Perf.Get("refreshes") == 1, "the flush counts one refresh")
  check(Perf.GetSource("refreshes", "ingest") == 1, "the refresh is attributed to its source")
  check(Perf.Get("snapshotBuilds") == 1, "the flush notes one snapshot build")
  check(world.W._dirty == false, "the flush clears the dirty flag")

  f:GetScript("OnUpdate")(f, 0.016)
  check(paints == 1, "a clean frame repaints nothing")
  check(Perf.Get("refreshes") == 1, "no extra refresh is counted")

  rt.scheduleRefresh("store")
  f:GetScript("OnUpdate")(f, 0.016)
  check(paints == 2 and Perf.GetSource("refreshes", "store") == 1,
    "the next dirty frame paints once and is attributed to store")

  -- The store's own callback path (conversation removed) only marks dirty.
  local before = paints
  world.Store.Remove(rt.store, "wow::WOW::alice")
  check(paints == before, "conversation removal does not rebuild inside the store callback")
  check(world.W._dirty == true, "conversation removal marks the window dirty")
  f:GetScript("OnUpdate")(f, 0.016)
  check(paints == before + 1, "the next frame paints the removal")
  Win.Refresh = realRefresh
end

-- ── W7: the composer ────────────────────────────────────────────────────────
do
  local world = freshWorld()
  local Win, rt, W = world.Win, world.rt, world.W
  _G.SendChatMessage = function(text, chatType, lang, target)
    world.sent[#world.sent + 1] = { text = text, chatType = chatType, target = target }
  end
  Win.Bind(rt)
  local alice = addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  alice.lastActivityAt = 1000
  Win.Show()
  Win.Select("wow::WOW::alice")

  local composer = W.composer
  check(composer.maxBytes == 800, "the composer SetMaxBytes(800) (799 + terminator), got "
    .. tostring(composer.maxBytes))
  check(composer.autoFocus == false, "the composer never auto-focuses (SetAutoFocus(false))")
  check(composer.multiLine == true, "the composer is multi-line")

  composer:SetText("hello")
  check(W._acceptedText == "hello", "typing is accepted and remembered")
  composer.cursor = 5
  composer:GetScript("OnEnterPressed")(composer)
  check(#world.sent == 1, "Enter sends one whisper (got " .. #world.sent .. ")")
  check(world.sent[1].text == "hello" and world.sent[1].chatType == "WHISPER"
    and world.sent[1].target == "Alice", "the send routes through Send.Handle with the target")
  check((composer:GetText() or "") == "", "a successful send clears the composer")

  composer:SetText("   ")
  composer:GetScript("OnEnterPressed")(composer)
  check(#world.sent == 1, "whitespace-only text sends nothing")

  -- Shift-Enter: a newline, no send.
  _G.IsShiftKeyDown = function() return true end
  composer:SetText("line one")
  composer:GetScript("OnEnterPressed")(composer)
  check(composer:GetText() == "line one\n", "Shift-Enter inserts a newline")
  check(#world.sent == 1, "Shift-Enter does not send")
  _G.IsShiftKeyDown = function() return false end
  composer:GetScript("OnEnterPressed")(composer)
  check(#world.sent == 2 and world.sent[2].text == "line one\n",
    "Enter then sends the multi-line text")
  _G.IsShiftKeyDown = nil

  -- The 4-part cap: 4 × 255 accepted; a 5th part restores the last accepted text
  -- and the cursor.
  local part4 = string.rep("a", 255 * 3 + 100)   -- 865 bytes → 4 parts
  local part5 = string.rep("a", 255 * 4 + 1)     -- 1021 bytes → 5 parts
  check(world.W.MessageSplit.Count(part4, 255) == 4, "the accepted fixture is exactly 4 parts")
  check(world.W.MessageSplit.Count(part5, 255) == 5, "the rejected fixture is 5 parts")
  composer.cursor = 42
  composer:SetText(part4)
  check(composer:GetText() == part4 and W._acceptedText == part4, "4 parts are accepted")
  composer:SetText(part5)
  check(composer:GetText() == part4, "a 5-part text is restored to the last accepted text")
  check(composer:GetCursorPosition() == 42, "the cursor is restored with the text")
  composer:SetText("")
  _G.SendChatMessage = nil
end

-- ── W8: auto-open (default off; combat guard) ───────────────────────────────
do
  local world = freshWorld({ settings = { autoOpenIncoming = false, autoOpenOutgoing = false } })
  local Win, rt, W, Ingest = world.Win, world.rt, world.W, world.Ingest
  Win.Bind(rt)
  check(world.account.settings.autoOpenIncoming == false
    and world.account.settings.autoOpenOutgoing == false, "auto-open defaults off")

  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("hi", "Alice", 1, "Player-1-1"))
  check(rt.isWindowVisible() == false, "with autoOpenIncoming off an incoming whisper does not open the window")
  check(W.composer.focused == false, "an incoming whisper never focuses the composer")

  world.account.settings.autoOpenIncoming = true
  local paints = 0
  local realRefresh = Win.Refresh
  Win.Refresh = function(...)
    paints = paints + 1
    return realRefresh(...)
  end
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("yo", "Bob", 2, "Player-1-2"))
  check(rt.isWindowVisible() == true, "autoOpenIncoming opens the window on the new whisper")
  check(world.character.activeConversationKey == "wow::WOW::bob",
    "auto-open selects the incoming conversation")
  check(paints == 0, "auto-open does not rebuild inside the event handler")
  check(W.composer.focused == false, "auto-open never focuses the composer")
  local f = frameOf(world)
  f:GetScript("OnUpdate")(f, 0.016)
  check(paints == 1, "the frame after auto-open paints the window")

  -- In combat: no auto-open.
  _G.InCombatLockdown = function() return true end
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("later", "Alice", 3, "Player-1-1"))
  check(world.character.activeConversationKey == "wow::WOW::bob",
    "in combat auto-open leaves the open conversation alone")
  _G.InCombatLockdown = function() return false end

  -- A line removed from the end (a Discard, or a trim) is not a new whisper.
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("one", "Dana", 5, "Player-1-3"))
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("two", "Dana", 6, "Player-1-3"))
  check(rt.isWindowVisible() == true and world.character.activeConversationKey == "wow::WOW::dana",
    "auto-open follows the newest incoming whisper")
  Win.Hide()
  local dana = world.Store.Find(rt.store, "wow::WOW::dana")
  dana.messages[#dana.messages] = nil
  rt.refreshWindow()
  check(rt.isWindowVisible() == false,
    "a removed newest line (Discard / trim) never auto-opens the window")
  frameOf(world):GetScript("OnUpdate")(frameOf(world), 0.016)

  -- Outgoing auto-open (our own send echo).
  Win.Hide()
  world.account.settings.autoOpenIncoming = false
  world.account.settings.autoOpenOutgoing = true
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER_INFORM", whisperArgs("hey", "Carol", 4, nil))
  check(rt.isWindowVisible() == true, "autoOpenOutgoing opens the window on our own send")
  check(world.character.activeConversationKey == "wow::WOW::carol",
    "auto-open selects the conversation we wrote to")
  Win.Refresh = realRefresh
  _G.InCombatLockdown = nil
end

-- ── W9a: thread controls (A10) ──────────────────────────────────────────────
do
  local world = freshWorld()
  local Win, rt, W, Store = world.Win, world.rt, world.W, world.Store
  Win.Bind(rt)
  local alice = addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  alice.lastActivityAt = 1000
  alice.unreadCount = 4
  Win.Show()
  Win.Select("wow::WOW::alice")

  check(Win.TogglePin() == true and alice.pinned == true, "Pin pins the active thread")
  check(W.pinBtn._label:GetText() == "Unpin", "the Pin button reads Unpin while pinned")
  check(Win.TogglePin() == false and alice.pinned == false, "a second press unpins")
  check(W.pinBtn._label:GetText() == "Pin", "the button reads Pin again after unpinning")

  alice.unreadCount = 4
  check(Win.MarkReadActive() == true and alice.unreadCount == 0, "Mark-Read clears the unread count")

  check(Win.DeleteActive() == true, "Delete removes the active thread")
  check(Store.Find(rt.store, "wow::WOW::alice") == nil, "the deleted conversation is gone from the store")
  check(world.character.activeConversationKey == nil, "deleting the active thread clears the selection")
  check(Win.DeleteActive() == false, "Delete with no active thread does nothing")
end

-- ── W9b: new-whisper target entry (A10) ─────────────────────────────────────
do
  local world = freshWorld()
  local Win, rt, W, Store = world.Win, world.rt, world.W, world.Store
  Win.Bind(rt)
  addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  Win.Show()

  check(Win.ToggleNewTarget() == true and W._newTargetOpen == true, "the + New button opens the target entry")
  check(W.newTargetBg:IsShown() == true and W.newTargetEntry.focused == true,
    "the target entry is shown and focused (an explicit user action)")
  local entry = W.newTargetEntry
  entry:SetText("Carol")
  entry:GetScript("OnEnterPressed")(entry)
  check(Store.Find(rt.store, "wow::WOW::carol") ~= nil, "Enter starts a conversation with the typed name")
  local carol = Store.Find(rt.store, "wow::WOW::carol")
  check(carol.displayName == "Carol" and carol.channel == "WOW", "the new conversation carries the name + channel")
  check(world.character.activeConversationKey == "wow::WOW::carol", "the new conversation is selected")
  check(W._newTargetOpen == false and W.newTargetBg:IsShown() == false, "the entry closes after starting")
  check(W.composer.focused == true, "the composer takes focus for the message (an explicit user action)")

  -- An existing contact resolves to its own thread (no duplicate).
  local before = 0
  for _ in pairs(rt.store.conversations) do before = before + 1 end
  local key, channel = Win.ResolveTargetKey(rt, "alice")
  check(key == "wow::WOW::alice" and channel == "WOW", "a typed name resolves to the existing thread")
  Win.StartConversationWith("Alice")
  local after = 0
  for _ in pairs(rt.store.conversations) do after = after + 1 end
  check(after == before, "starting an existing contact creates no second conversation")

  -- BattleTag-shaped target → a BN thread keyed by the tag (A2).
  local bnKey, bnChannel = Win.ResolveTargetKey(rt, "Sam#1234")
  check(bnChannel == "BN" and bnKey == "bnet::BN::sam#1234", "a BattleTag target keys as BN — got "
    .. tostring(bnKey))
  local started = Win.StartConversationWith("Sam#1234")
  check(started == "bnet::BN::sam#1234", "a BattleTag target starts its thread")
  local sam = Store.Find(rt.store, "bnet::BN::sam#1234")
  check(sam ~= nil and sam.channel == "BN" and sam.battleTag == "Sam#1234",
    "the BN thread carries the BattleTag")
  local entryName = Win.DisplayName(sam.displayName, Win.CollectClashingBattleTags(rt.store))
  check(entryName == "Sam", "the rail shows the short BattleTag name")

  -- Blank target changes nothing.
  local countBefore = 0
  for _ in pairs(rt.store.conversations) do countBefore = countBefore + 1 end
  check(Win.StartConversationWith("   ") == nil, "a blank target starts nothing")
  local countAfter = 0
  for _ in pairs(rt.store.conversations) do countAfter = countAfter + 1 end
  check(countAfter == countBefore, "a blank target creates no conversation")

  -- Esc closes the entry without starting anything.
  Win.ToggleNewTarget(true)
  entry:GetScript("OnEscapePressed")(entry)
  check(W._newTargetOpen == false and W.newTargetBg:IsShown() == false, "Esc closes the target entry")
  check(entry.focused == false, "Esc clears the entry's focus")
end

-- ── W9c: hyperlinks (A10) — SetItemRef, shift-click insert, no taint ────────
do
  local world = freshWorld()
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  Win.Show()

  local refs = {}
  _G.SetItemRef = function(link, text, button)
    refs[#refs + 1] = { link = link, text = text, button = button }
  end
  _G.IsShiftKeyDown = function() return false end
  local link = "|cff1eff00|Hitem:1001:0:0:0:0:0:0:0|h[Linen Cloth]|h|r"
  check(Win.HandleHyperlinkClick(link, "[Linen Cloth]", "LeftButton") == true, "a link click is handled")
  check(#refs == 1 and refs[1].link == link and refs[1].text == "[Linen Cloth]",
    "the link opens through SetItemRef")
  check(#refs == 1 and refs[1].button == "LeftButton", "the button is passed through")

  _G.IsShiftKeyDown = function() return true end
  check(Win.HandleHyperlinkClick(link, "[Linen Cloth]", "LeftButton") == true, "shift-click is handled")
  check(#refs == 1, "shift-click never calls SetItemRef")
  check(W.composer:GetText() == link, "shift-click inserts the link into our own composer")
  check(Win.OnHyperlinkClick(nil, link, "[Linen Cloth]", "LeftButton") == true,
    "the OnHyperlinkClick script signature routes to the same handler")
  _G.IsShiftKeyDown = function() return false end

  -- A link that would push the composer past 4 parts is refused and restored.
  local part4 = string.rep("a", 255 * 3 + 100)
  W.composer:SetText(part4)
  _G.IsShiftKeyDown = function() return true end
  check(Win.InsertLinkIntoComposer(string.rep("b", 400)) == false,
    "a link that overflows the 4-part cap is refused")
  check(W.composer:GetText() == part4, "the composer text is restored when the insert overflows")
  _G.IsShiftKeyDown = nil
  _G.SetItemRef = nil

  -- The taint rule, pinned on the source: the file never calls
  -- ChatEdit_InsertLink, and does call SetItemRef.
  local source = readFile(root .. "/MightiePack/Modules/Whispers/Window.lua") or ""
  local codeHits = 0
  for line in source:gmatch("[^\r\n]+") do
    local trimmed = line:gsub("^%s+", "")
    if trimmed:sub(1, 2) ~= "--" and line:find("ChatEdit_InsertLink", 1, true) then
      codeHits = codeHits + 1
    end
  end
  check(codeHits == 0, "Window.lua never calls ChatEdit_InsertLink in code")
  check(source:find("SetItemRef", 1, true) ~= nil, "Window.lua uses SetItemRef for link clicks")
end

-- ── W9d: composer focus discipline (A10) ────────────────────────────────────
do
  local world = freshWorld()
  local Win, rt, W, Ingest = world.Win, world.rt, world.W, world.Ingest
  Win.Bind(rt)
  addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  Win.Show()
  Win.Select("wow::WOW::alice")
  local composer = W.composer
  local f = frameOf(world)

  check(composer.focused == false, "showing the window never focuses the composer")
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("ping", "Alice", 1, "Player-1-1"))
  f:GetScript("OnUpdate")(f, 0.016)
  check(composer.focused == false, "an incoming whisper never auto-focuses the composer")

  Win.FocusComposer()
  check(composer.focused == true, "an explicit action can focus the composer")
  -- Esc with the composer focused: the edit box's own Esc clears the focus and
  -- the window stays open.
  composer:GetScript("OnEscapePressed")(composer)
  check(composer.focused == false, "Esc clears the composer focus")
  check(rt.isWindowVisible() == true, "Esc in the composer does not close the window")

  -- Esc on the frame with the composer focused clears the focus only.
  Win.FocusComposer()
  f:GetScript("OnKeyDown")(f, "ESCAPE")
  check(composer.focused == false, "Esc on the frame clears composer focus first")
  check(rt.isWindowVisible() == true, "the first Esc leaves the window open")
  f:GetScript("OnKeyDown")(f, "ESCAPE")
  check(rt.isWindowVisible() == false, "the next Esc closes the window")
  f:GetScript("OnKeyDown")(f, "W")
  check(rt.isWindowVisible() == false, "other keys do not touch the window")

  -- Combat start clears the focus (optional A10 clear-focus).
  Win.Show()
  Win.FocusComposer()
  check(composer.focused == true, "composer focused before combat")
  local combatFrame = W._combatFrame
  check(type(combatFrame) == "table", "the combat watcher frame exists")
  combatFrame:GetScript("OnEvent")(combatFrame, "PLAYER_REGEN_DISABLED")
  check(composer.focused == false, "combat start clears the composer focus")
  check(rt.isWindowVisible() == true, "combat start does not close the window")

  Win.CLEAR_FOCUS_ON_COMBAT_START = false
  Win.FocusComposer()
  combatFrame:GetScript("OnEvent")(combatFrame, "PLAYER_REGEN_DISABLED")
  check(composer.focused == true, "with the option off combat start leaves the focus")
  Win.CLEAR_FOCUS_ON_COMBAT_START = true
  Win.ClearComposerFocus()
end

-- ── W10: divider drag, rail collapse, expand ────────────────────────────────
do
  local world = freshWorld()
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  Win.Show()
  local f = frameOf(world)

  local width, collapsed = Win.SetContactsWidth(250)
  check(width == 250 and collapsed == false, "dragging the divider sets the pane width")
  check(W.layout.contactsWidth == 250 and W.layout.contentWidth == 900 - 250 - 1,
    "the layout follows the dragged pane")
  check(world.character.window.contactsWidth == 250, "the pane width is persisted")

  width, collapsed = Win.SetContactsWidth(100)
  check(collapsed == true and W.layout.contactsWidth == 46,
    "below 110 the pane collapses to the 46px rail")
  check(world.character.window.contactsCollapsed == true, "the collapsed state is persisted")
  check(world.character.window.contactsWidth == 250, "collapsing keeps the expanded width")
  check(W.layout.contentWidth == 900 - 46 - 1, "the chat column takes the collapsed width")
  check(W.railExpand:IsShown() == true and W.searchBg:IsShown() == false,
    "the rail shows its expand button and hides the search box")
  check(W.railList.frame:IsShown() == false, "the rail hides the contacts list")

  width, collapsed = Win.SetContactsWidth(125)
  check(collapsed == true, "at 125 the rail stays collapsed")
  width, collapsed = Win.SetContactsWidth(126)
  check(collapsed == false, "past 125 the pane expands again")
  check(width == 180, "an expanded drag clamps to the 180 minimum — got " .. tostring(width))
  check(W.searchBg:IsShown() == true and W.railExpand:IsShown() == false,
    "expanding shows the search box and hides the expand button")

  -- The rail's expand button un-snaps and grows a narrow window to fit.
  world.character.window.contactsWidth = 400
  world.character.window.contactsCollapsed = true
  f:SetWidth(640)
  Win.ExpandRail()
  check(world.character.window.contactsCollapsed == false, "the expand button un-snaps the pane")
  check(f:GetWidth() == 740, "un-snapping grows the window to fit the expanded pane (got "
    .. tostring(f:GetWidth()) .. ")")

  -- A live divider drag reads the cursor against the frame's left edge.
  local left = f:GetLeft()
  W._dividerDrag = true
  _G.IsMouseButtonDown = function() return true end
  _G.GetCursorPosition = function() return left + 200 end
  f:GetScript("OnUpdate")(f, 0.016)
  check(world.character.window.contactsWidth == 200, "the divider drag follows the cursor (got "
    .. tostring(world.character.window.contactsWidth) .. ")")
  _G.IsMouseButtonDown = function() return false end
  f:GetScript("OnUpdate")(f, 0.016)
  check(W._dividerDrag == false, "releasing the mouse ends the divider drag")
  W._dividerDrag = false
  _G.IsMouseButtonDown = nil
  _G.GetCursorPosition = nil
end

-- ── W11: the transcript is deliberately not built (Jeremy's call) ───────────
do
  local world = freshWorld()
  local Win, rt, W, Store = world.Win, world.rt, world.W, world.Store
  Win.Bind(rt)
  local conversation = addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  conversation.messages = {
    { id = "1", direction = "in", kind = "user", text = "hello", sentAt = 900 },
    { id = "2", direction = "out", kind = "user", text = "hi back", sentAt = 950, delivery = "failed" },
  }
  Win.Show()
  Win.Select("wow::WOW::alice")
  check(W.transcriptPane ~= nil, "the transcript pane exists as the style-neutral region")
  check(W.transcriptPane.GetNumChildren ~= nil and W.transcriptPane:GetNumChildren() == 0,
    "nothing is painted into the transcript pane (the style decision is open)")
  check(W.retryBtn == nil and W.discardBtn == nil,
    "no delivery-action buttons exist yet (they ride the transcript rows)")
  check(world.Win.OnHyperlinkClick ~= nil and world.Win.HandleHyperlinkClick ~= nil,
    "the transcript link handler is already in place for the rows to carry")
  local rowPaints = 0
  for _, frame in ipairs(W.railRows or {}) do
    if frame._key == nil then rowPaints = rowPaints + 1 end
  end
  check(rowPaints == 0, "the rail paints only contacts")
end

-- ── W12: Enable wires the window (Core.Enable → Window.Bind) ────────────────
do
  _G.MightiePackWhisperDB = { schemaVersion = 1, conversations = {}, settings = {} }
  _G.MightiePackWhisperCharDB = {}
  _G.C_AddOns = {
    GetNumAddOns = function() return 1 end,
    GetAddOnName = function() return "MightiePack" end,
  }
  local world = freshWorld()
  local W = world.W
  check(W.runtime == nil, "no runtime before Enable")
  local def = {}
  local okEnable = W.Enable(def)
  check(okEnable == true, "Enable returns true with the standalone folder absent")
  local rt = W.runtime
  check(type(rt) == "table", "Enable built the runtime")
  check(rt.eventFrame ~= nil, "Enable created the ingest event frame")
  check(rt.isWindowVisible() == false, "Enable leaves the window hidden")
  check(world.Win.IsConversationOpen("wow::WOW::nobody") == false,
    "Enable bound the window's isConversationOpen")
  W.Slash("")
  check(rt.isWindowVisible() == true, "/wm opens the window once Enable bound it (toggle)")
  W.Slash("")
  check(rt.isWindowVisible() == false, "/wm closes it again")
  check(SlashCmdList.WM ~= nil, "/wm is registered")
  _G.MightiePackWhisperDB = nil
  _G.MightiePackWhisperCharDB = nil
  _G.C_AddOns = nil
end

if failed == 0 then
  print(("whispers_window_spec: ok (%d checks)"):format(checks))
else
  print(("whispers_window_spec: %d failure(s) of %d checks"):format(failed, checks))
  os.exit(1)
end
