-- MightiePack / Modules / Whispers / Window.lua
--
-- The Whispers floating window (P1b — spec §13, §20 A10).
--
-- One movable frame built from the pack's Theme tokens only (T.Fill / T.Panel /
-- T.Button / T.EditBox / T.Text / T.ScrollList; no inline colour, no texture
-- path of its own — tests/theme_tokens_spec.lua guards this file):
--
--   title bar        "Whispers" (or the open contact's name) + the thread and
--                    window buttons: New, Pin, Read, Del, close; a resize grip
--                    in the bottom-right corner (geometry saved on release)
--   contacts rail    search box (30 high + 2×10 margins) over a sorted list:
--                    pinned first, sortOrder ascending (0 = unset sorts last),
--                    then lastActivityAt descending, then displayName
--                    ascending. A row shows the display name (class-coloured
--                    when classTag is known), the last preview, the relative
--                    time, the unread badge and the AFK/DND/offline glyph.
--                    Dragging the divider collapses the pane to the 46px rail
--                    below 110 and expands it again past 125 (hysteresis).
--   transcript pane  the content column above the composer. ITS VISUAL SHAPE
--                    IS JEREMY'S CALL (a simple scrolling frame vs chat
--                    bubbles) and is deliberately NOT built here: the pane is
--                    the style-neutral region the transcript will live in and
--                    nothing in this file paints a message row.
--   composer         EditBox:SetMaxBytes(800) (799 + terminator); on every
--                    change MessageSplit.Count must stay ≤ 4 parts or the text
--                    is restored to the last accepted text + cursor (upstream
--                    ComposerLimit.lua); Enter sends, Shift-Enter a newline;
--                    blank text sends nothing; a send routes through
--                    Send.Handle with the selected conversation's target.
--
-- Refresh scheduling (§13): ingest and store mutations set a dirty flag; the
-- frame's OnUpdate flushes AT MOST ONCE per frame. Nothing rebuilds inside an
-- event handler — the window's rt.scheduleRefresh / rt.refreshWindow both only
-- mark dirty (and check auto-open), the flush paints.
--
-- A10, all in this file: the new-whisper target entry; transcript hyperlink
-- clicks (SetItemRef) and shift-click link insert straight into our own
-- composer (ChatEdit_InsertLink is never called — it touches the secure chat
-- box); explicit Pin / Delete / Mark-Read thread controls; and the composer
-- focus discipline — never auto-focus on an incoming whisper, Esc clears
-- composer focus before the window closes, and combat start clears the focus
-- (Win.CLEAR_FOCUS_ON_COMBAT_START).
--
-- Session state only: nothing here is saved except the geometry, which lives in
-- MightiePackWhisperCharDB.window (persisted on drag stop and on resize end,
-- restored at first open).

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local T = pkg.Theme
if type(T) ~= "table" then
  error("MightiePack/Modules/Whispers/Window.lua needs MightiePack/Theme.lua loaded first", 0)
end

local Identity = W.Identity
local Store = W.Store
local Send = W.Send
local MessageSplit = W.MessageSplit
local TextLimits = W.TextLimits
local PerfCounters = W.PerfCounters

local Win = {}
W.Window = Win

-- Forward declaration: shows the frame without painting a rebuild (defined
-- with the frame build below; AutoOpen shows through it).
local showFrameOnly

-- Clear the composer focus when combat starts (A10's optional clear-focus).
Win.CLEAR_FOCUS_ON_COMBAT_START = true

local function call(obj, name, ...)
  if type(obj) ~= "table" or type(obj[name]) ~= "function" then
    return false
  end
  local ok, result = pcall(obj[name], obj, ...)
  return ok, result
end

local function setText(fs, text)
  if type(fs) == "table" then
    call(fs, "SetText", text or "")
  end
end

-- ── Metrics (§13) ───────────────────────────────────────────────────────────
-- The layout numbers the spec states, named once. Defaults 900×560 with a
-- 300px contacts pane come from W.CHARACTER_DEFAULTS.window (Core.lua).
local M = {
  WINDOW_MIN_WIDTH = 640,
  WINDOW_MIN_HEIGHT = 320,
  CONTACTS_MIN_WIDTH = 180,
  CONTACTS_RAIL_WIDTH = 46,
  RAIL_COLLAPSE_BELOW = 110,
  RAIL_EXPAND_ABOVE = 125,
  DIVIDER = 1,
  TOP_BAR_HEIGHT = 32,
  COMPOSER_HEIGHT = 44,
  CONTACT_SEARCH_HEIGHT = 30,
  CONTACT_SEARCH_MARGIN = 10,
  ROW_HEIGHT = 40,
  ROW_PITCH = 42,
  ROW_POOL = 64,
  SEND_BUTTON_WIDTH = 64,
  GRIP_SIZE = 18,
  DIVIDER_HANDLE_WIDTH = 8,
  BADGE_WIDTH = 26,
  BADGE_HEIGHT = 16,
  HEADER_BUTTON_HEIGHT = 22,
  TARGET_WIDTH = 280,
  TARGET_HEIGHT = 30,
}
M.SEARCH_TOTAL_HEIGHT = M.CONTACT_SEARCH_HEIGHT + M.CONTACT_SEARCH_MARGIN * 2
Win.METRICS = M

-- The narrowest the chat column may get, whatever the contacts pane asks for:
-- the spec's minimum window minus the default pane and the divider (upstream
-- Metrics.minContentWidth).
local function contentMinWidth()
  return M.WINDOW_MIN_WIDTH - 300 - M.DIVIDER
end

-- Clamp a requested contacts-pane width for a window of windowWidth. A
-- collapsed pane reports the rail width through the layout, never here: the
-- expanded width it returns to is kept.
function Win.ClampContactsWidth(windowWidth, requested, collapsed)
  local safeWidth = (type(windowWidth) == "number" and windowWidth > 0) and windowWidth or 900
  local maxContacts = math.max(M.CONTACTS_MIN_WIDTH, safeWidth - M.DIVIDER - contentMinWidth())
  local nextWidth = tonumber(requested) or 300
  if nextWidth < M.CONTACTS_MIN_WIDTH then
    nextWidth = M.CONTACTS_MIN_WIDTH
  end
  if nextWidth > maxContacts and not collapsed then
    nextWidth = maxContacts
  end
  return nextWidth
end

-- Hysteresis for a divider drag (§13: collapse below 110, expand above 125).
function Win.NextCollapsed(collapsed, requestedWidth)
  local requested = tonumber(requestedWidth) or 0
  if collapsed then
    return requested <= M.RAIL_EXPAND_ABOVE
  end
  return requested < M.RAIL_COLLAPSE_BELOW
end

-- Window width an un-snapped pane of expandedWidth needs beside the chat.
function Win.ExpandedWindowWidth(expandedWidth)
  local needed = (tonumber(expandedWidth) or M.CONTACTS_MIN_WIDTH) + M.DIVIDER + contentMinWidth()
  return math.max(M.WINDOW_MIN_WIDTH, needed)
end

-- The §13 relayout math:
--   contactsHeight = height - topBarHeight
--   contentWidth   = width - contactsWidth - 1
--   threadHeight   = contentHeight - composerHeight - 1
function Win.CalculateLayout(state, width, height, requestedContactsWidth)
  state = type(state) == "table" and state or {}
  local w = tonumber(width) or 900
  local h = tonumber(height) or 560
  if w < M.WINDOW_MIN_WIDTH then w = M.WINDOW_MIN_WIDTH end
  if h < M.WINDOW_MIN_HEIGHT then h = M.WINDOW_MIN_HEIGHT end
  local collapsed = state.contactsCollapsed == true
  local expanded = Win.ClampContactsWidth(w, requestedContactsWidth or state.contactsWidth or 300, collapsed)
  local contactsWidth = collapsed and M.CONTACTS_RAIL_WIDTH or expanded
  local contactsHeight = h - M.TOP_BAR_HEIGHT
  local contentWidth = w - contactsWidth - M.DIVIDER
  local contentHeight = contactsHeight
  local composerHeight = M.COMPOSER_HEIGHT
  local threadHeight = contentHeight - composerHeight - M.DIVIDER
  local contactsListHeight = math.max(0, contactsHeight - M.SEARCH_TOTAL_HEIGHT)
  return {
    width = w,
    height = h,
    collapsed = collapsed,
    contactsWidth = contactsWidth,
    expandedContactsWidth = expanded,
    contactsHeight = contactsHeight,
    contentWidth = contentWidth,
    contentHeight = contentHeight,
    composerHeight = composerHeight,
    threadHeight = threadHeight,
    searchTotalHeight = M.SEARCH_TOTAL_HEIGHT,
    contactsListHeight = contactsListHeight,
  }
end

-- ── Display helpers (rail rows) ─────────────────────────────────────────────
-- DisplayName.lua's rule, kept because it is the difference between two
-- friends named the same: a BattleTag's "#number" is hidden unless another
-- stored BattleTag shares the name part.
local function battleTagBase(name)
  if type(name) ~= "string" then
    return nil
  end
  return string.match(name, "^(.+)#%d+$")
end

-- Set of lowercased BattleTag name parts two different tags share, across the
-- store's saved and transient threads.
function Win.CollectClashingBattleTags(state)
  local firstByBase, clashes = {}, {}
  local function consider(tag)
    local base = battleTagBase(tag)
    if base == nil then
      return
    end
    local key = string.lower(base)
    local whole = string.lower(tag)
    local first = firstByBase[key]
    if first == nil then
      firstByBase[key] = whole
    elseif first ~= whole then
      clashes[key] = true
    end
  end
  if type(state) ~= "table" then
    return clashes
  end
  Store.ForEachConversation(state, function(_, conversation)
    if type(conversation) == "table" then
      consider(conversation.battleTag)
      consider(conversation.displayName)
      consider(conversation.contactDisplayName)
    end
  end)
  return clashes
end

function Win.DisplayName(name, clashing)
  if type(name) ~= "string" or name == "" then
    return ""
  end
  local base = battleTagBase(name)
  if base == nil then
    return name
  end
  if type(clashing) == "table" and clashing[string.lower(base)] then
    return name
  end
  return base
end

-- AFK / DND / offline glyph state from the stored activeStatus (§10).
function Win.StatusGlyph(conversation)
  local status = type(conversation) == "table" and conversation.activeStatus or nil
  if type(status) ~= "table" then
    return nil
  end
  if status.offline == true or status.eventName == "CHAT_MSG_BN_WHISPER_PLAYER_OFFLINE" then
    return "offline"
  end
  if status.eventName == "CHAT_MSG_AFK" then
    return "AFK"
  end
  if status.eventName == "CHAT_MSG_DND" then
    return "DND"
  end
  return nil
end

local GLYPH_TEXT = { AFK = "AFK", DND = "DND", offline = "off" }

function Win.GlyphText(kind)
  return GLYPH_TEXT[kind]
end

function Win.BadgeText(count)
  local n = tonumber(count) or 0
  if n <= 0 then
    return nil
  end
  if n > 99 then
    return "99+"
  end
  return tostring(math.floor(n))
end

-- Relative age of a conversation's last activity: now / 5m / 2h / 3d.
function Win.RelativeTime(thenValue, nowValue)
  local thenAt = tonumber(thenValue)
  if thenAt == nil or thenAt <= 0 then
    return ""
  end
  local now = tonumber(nowValue) or 0
  local delta = now - thenAt
  if delta < 0 then
    delta = 0
  end
  if delta < 60 then
    return "now"
  end
  if delta < 3600 then
    return math.floor(delta / 60) .. "m"
  end
  if delta < 86400 then
    return math.floor(delta / 3600) .. "h"
  end
  return math.floor(delta / 86400) .. "d"
end

-- ── Rail ordering and filtering (DataBuilder.lua:13-42) ─────────────────────
function Win.SortEntries(entries)
  if type(entries) ~= "table" then
    return entries
  end
  table.sort(entries, function(left, right)
    local leftPinned = left.pinned == true
    local rightPinned = right.pinned == true
    if leftPinned ~= rightPinned then
      return leftPinned
    end
    if leftPinned then
      local leftOrder = tonumber(left.sortOrder) or 0
      local rightOrder = tonumber(right.sortOrder) or 0
      if leftOrder ~= rightOrder then
        if leftOrder == 0 then
          return false
        end
        if rightOrder == 0 then
          return true
        end
        return leftOrder < rightOrder
      end
    end
    local leftAt = tonumber(left.lastActivityAt) or 0
    local rightAt = tonumber(right.lastActivityAt) or 0
    if leftAt ~= rightAt then
      return leftAt > rightAt
    end
    return tostring(left.displayName or "") < tostring(right.displayName or "")
  end)
  return entries
end

local function matchesQuery(name, query)
  if query == nil or query == "" then
    return true
  end
  if type(name) ~= "string" then
    return false
  end
  return string.find(string.lower(name), string.lower(query), 1, true) ~= nil
end

-- The rail's rows for `query`, already sorted: one entry per conversation with
-- the display fields the rows paint.
function Win.BuildEntries(rt, query)
  local entries = {}
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return entries
  end
  local clashes = Win.CollectClashingBattleTags(rt.store)
  local trimmed = type(query) == "string" and string.match(query, "^%s*(.-)%s*$") or ""
  Store.ForEachConversation(rt.store, function(key, conversation)
    if type(conversation) ~= "table" then
      return
    end
    local rawName = conversation.displayName or conversation.contactDisplayName
      or conversation.battleTag or key
    local displayName = Win.DisplayName(rawName, clashes)
    if matchesQuery(displayName, trimmed) then
      entries[#entries + 1] = {
        key = key,
        conversation = conversation,
        displayName = displayName,
        preview = type(conversation.lastPreview) == "string" and conversation.lastPreview or "",
        lastActivityAt = tonumber(conversation.lastActivityAt) or 0,
        unread = tonumber(conversation.unreadCount) or 0,
        status = Win.StatusGlyph(conversation),
        pinned = conversation.pinned == true,
        sortOrder = tonumber(conversation.sortOrder) or 0,
        classTag = conversation.classTag,
      }
    end
  end)
  return Win.SortEntries(entries)
end

-- ── Runtime binding (§6 callbacks) ──────────────────────────────────────────
local function nowOf(rt)
  if type(rt) == "table" and type(rt.now) == "function" then
    return tonumber(rt.now()) or 0
  end
  return 0
end

local function activeState()
  local rt = W.rt
  local char = type(rt) == "table" and rt.characterState or nil
  if type(char) ~= "table" then
    return nil
  end
  char.window = type(char.window) == "table" and char.window or {}
  return char.window, char
end

function Win.IsVisible()
  local f = W.frame
  if type(f) ~= "table" then
    return false
  end
  local ok, shown = call(f, "IsShown")
  return ok and shown == true
end

function Win.ActiveKey()
  local rt = W.rt
  local char = type(rt) == "table" and rt.characterState or nil
  local key = type(char) == "table" and char.activeConversationKey or nil
  if key == nil or type(rt) ~= "table" or type(rt.store) ~= "table" then
    return nil
  end
  if Store.Find(rt.store, key) == nil then
    return nil
  end
  return key
end

-- isConversationOpen(key) = window visible AND selected key — the isActive
-- ingest passes, so unread only increments for non-open chats (§13).
function Win.IsConversationOpen(key)
  if key == nil or not Win.IsVisible() then
    return false
  end
  return Win.ActiveKey() == key
end

function Win.ComposerHasFocus()
  local edit = W.composer
  if type(edit) ~= "table" then
    return false
  end
  local ok, focused = call(edit, "HasFocus")
  return ok and focused == true
end

function Win.ClearComposerFocus()
  local edit = W.composer
  if type(edit) == "table" then
    call(edit, "ClearFocus")
  end
end

-- Only ever called from an explicit user action (starting a whisper, opening
-- the target entry) — never on an incoming whisper (A10).
function Win.FocusComposer()
  local edit = W.composer
  if type(edit) == "table" then
    call(edit, "SetFocus")
  end
end

-- ── Refresh scheduling (§13) ────────────────────────────────────────────────
-- requestRefresh only marks the flag (and checks auto-open): nothing repaints
-- inside an event handler. Flush paints once and clears it.
function Win.Flush()
  if W._dirty ~= true then
    return false
  end
  W._dirty = false
  local source = W._dirtySource or "window"
  W._dirtySource = nil
  if type(PerfCounters) == "table" then
    PerfCounters.Attribute("refreshes", source, PerfCounters.IncrementBySource, "refreshes")
  end
  if type(W.NoteSnapshotBuild) == "function" then
    W.NoteSnapshotBuild("window")
  end
  Win.Refresh()
  return true
end

function Win.RequestRefresh(source)
  W._dirty = true
  if W._dirtySource == nil then
    W._dirtySource = tostring(source or "ingest")
  end
  Win.AutoOpen()
  return true
end

-- ── Auto-open (§13): default off; skipped under InCombatLockdown ────────────
-- The watermark is the conversation's newest line id AND its line count: a
-- line appended at the 200-line cap keeps the count but changes the id, while
-- a discard / trim lowers the count and must never look like a new whisper.
local function newestLine(conversation)
  local messages = type(conversation) == "table" and conversation.messages or nil
  if type(messages) ~= "table" or #messages == 0 then
    return nil, 0
  end
  return messages[#messages], #messages
end

local function watermarkOf(conversation)
  local newest, count = newestLine(conversation)
  return {
    id = type(newest) == "table" and newest.id or nil,
    count = count,
  }
end

-- Snapshot the newest line of every conversation: history that predates the
-- bind never auto-opens anything.
function Win.WatermarkActivity()
  W._seen = {}
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return W._seen
  end
  Store.ForEachConversation(rt.store, function(key, conversation)
    W._seen[key] = watermarkOf(conversation)
  end)
  return W._seen
end

function Win.AutoOpen()
  if W._autoOpening == true then
    return nil
  end
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return nil
  end
  local settings = type(rt.accountState) == "table" and rt.accountState.settings or nil
  if type(settings) ~= "table" then
    return nil
  end
  local wantIn = settings.autoOpenIncoming == true
  local wantOut = settings.autoOpenOutgoing == true
  W._seen = type(W._seen) == "table" and W._seen or {}
  W._autoOpening = true
  local chosen, chosenAt, chosenDirection = nil, nil, nil
  Store.ForEachConversation(rt.store, function(key, conversation)
    local newest, count = newestLine(conversation)
    local id = type(newest) == "table" and newest.id or nil
    local previous = W._seen[key]
    W._seen[key] = { id = id, count = count }
    local previousId = type(previous) == "table" and previous.id or nil
    local previousCount = type(previous) == "table" and (tonumber(previous.count) or 0) or 0
    if id ~= nil and id ~= previousId and count >= previousCount
      and type(newest) == "table" and newest.kind == "user" then
      local allowed = (newest.direction == "in" and wantIn)
        or (newest.direction == "out" and wantOut)
      if allowed then
        local at = tonumber(conversation.lastActivityAt) or 0
        if chosenAt == nil or at >= chosenAt then
          chosen, chosenAt, chosenDirection = key, at, newest.direction
        end
      end
    end
  end)
  if chosen == nil then
    W._autoOpening = false
    return nil
  end
  if type(rt.isChatLocked) == "function" and rt.isChatLocked() then
    W._autoOpening = false
    return nil
  end
  -- Deferred paint: the window shows on the conversation and the next frame's
  -- OnUpdate flushes the rebuild (never a rebuild inside the event handler).
  Win.Select(chosen, true)
  showFrameOnly()
  W._autoOpening = false
  return chosen, chosenDirection
end

-- ── Geometry persistence (MightiePackWhisperCharDB.window) ──────────────────
function Win.SaveGeometry()
  local f = W.frame
  local rt = W.rt
  local char = type(rt) == "table" and rt.characterState or nil
  if type(f) ~= "table" or type(char) ~= "table" then
    return false
  end
  char.window = type(char.window) == "table" and char.window or {}
  local state = char.window
  local okGet = type(f.GetPoint) == "function"
  if okGet then
    local okP, point, _, relativePoint, x, y = pcall(f.GetPoint, f, 1)
    if okP and type(point) == "string" then
      state.anchorPoint = point
      state.relativePoint = type(relativePoint) == "string" and relativePoint or point
      state.x = tonumber(x) or 0
      state.y = tonumber(y) or 0
    end
  end
  local okW, width = call(f, "GetWidth")
  if okW and type(width) == "number" and width > 0 then
    state.width = width
  end
  local okH, height = call(f, "GetHeight")
  if okH and type(height) == "number" and height > 0 then
    state.height = height
  end
  return true
end

-- ── Frame build ─────────────────────────────────────────────────────────────
local function setPropagate(frame, flag)
  if type(frame) ~= "table" then
    return
  end
  -- SetPropagateKeyboardInput is combat-protected: in combat it raises
  -- ADDON_ACTION_BLOCKED even inside pcall (Theme.Dropdown's lesson).
  if type(pkg.InCombat) == "function" and pkg.InCombat() then
    return
  end
  call(frame, "SetPropagateKeyboardInput", flag)
end

local function headerButton(f, text, width, xOffset, onClick)
  local btn = T.Button(f, text, { font = "small", onClick = onClick })
  if type(btn) ~= "table" then
    return nil, xOffset
  end
  call(btn, "SetSize", width, M.HEADER_BUTTON_HEIGHT)
  call(btn, "SetPoint", "TOPRIGHT", f, "TOPRIGHT", xOffset, -T.space.xs)
  return btn, xOffset - width - T.space.xs
end

local function onComposerTextChanged(edit)
  if W._limitBusy == true then
    return false
  end
  local okText, value = call(edit, "GetText")
  local text = (okText and type(value) == "string") and value or ""
  if type(MessageSplit) == "table" and type(MessageSplit.Count) == "function" then
    local parts = MessageSplit.Count(text, TextLimits.MESSAGE_MAX_BYTES)
    if parts > TextLimits.MAX_PARTS then
      -- Over the 4-part cap: restore the last accepted text + cursor
      -- (ComposerLimit.lua:56-71).
      W._limitBusy = true
      call(edit, "SetText", type(W._acceptedText) == "string" and W._acceptedText or "")
      call(edit, "SetCursorPosition", tonumber(W._acceptedCursor) or 0)
      W._limitBusy = false
      return false
    end
  end
  W._acceptedText = text
  local okCursor, cursor = call(edit, "GetCursorPosition")
  if okCursor and type(cursor) == "number" then
    W._acceptedCursor = cursor
  else
    W._acceptedCursor = #text
  end
  return true
end

local function onComposerEnter(edit)
  -- Shift-Enter: a newline. Enter: send.
  if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
    W._limitBusy = true
    if type(edit.Insert) == "function" then
      pcall(edit.Insert, edit, "\n")
    else
      local okText, value = call(edit, "GetText")
      call(edit, "SetText", tostring((okText and value) or "") .. "\n")
    end
    W._limitBusy = false
    onComposerTextChanged(edit)
    return
  end
  Win.SendComposer()
end

local function onKeyDown(_, key)
  if key ~= "ESCAPE" then
    return
  end
  if Win.ComposerHasFocus() then
    -- Esc clears the composer focus first; the window stays open (A10).
    Win.ClearComposerFocus()
    return
  end
  setPropagate(W.frame, false)
  Win.Hide()
end

local function buildRow(parent, index, rowWidth)
  local row = T.Fill(parent, "panelBg", { kind = "Button" })
  if type(row) ~= "table" then
    return nil
  end
  call(row, "SetSize", rowWidth, M.ROW_HEIGHT)
  call(row, "SetPoint", "TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * M.ROW_PITCH)
  call(row, "EnableMouse", true)
  local glyph = T.Text(row, "small", "warning", "")
  if type(glyph) == "table" then
    call(glyph, "SetPoint", "TOPLEFT", row, "TOPLEFT", T.space.sm, -T.space.xs)
    call(glyph, "SetJustifyH", "LEFT")
  end
  local name = T.Text(row, "body", "text", "")
  if type(name) == "table" then
    call(name, "SetPoint", "TOPLEFT", row, "TOPLEFT", T.space.sm + 26, -T.space.xs)
    call(name, "SetJustifyH", "LEFT")
    call(name, "SetWordWrap", false)
  end
  local stamp = T.Text(row, "small", "textDim", "")
  if type(stamp) == "table" then
    call(stamp, "SetPoint", "TOPRIGHT", row, "TOPRIGHT", -T.space.sm, -T.space.xs)
    call(stamp, "SetJustifyH", "RIGHT")
  end
  local preview = T.Text(row, "small", "textMuted", "")
  if type(preview) == "table" then
    call(preview, "SetPoint", "BOTTOMLEFT", row, "BOTTOMLEFT", T.space.sm, T.space.xs)
    call(preview, "SetPoint", "BOTTOMRIGHT", row, "BOTTOMRIGHT", -(M.BADGE_WIDTH + T.space.sm), T.space.xs)
    call(preview, "SetJustifyH", "LEFT")
    call(preview, "SetWordWrap", false)
  end
  local badge = T.Fill(row, "crimsonBg", { kind = "Frame", edge = "brassEdge" })
  local badgeText = nil
  if type(badge) == "table" then
    call(badge, "SetSize", M.BADGE_WIDTH, M.BADGE_HEIGHT)
    call(badge, "SetPoint", "BOTTOMRIGHT", row, "BOTTOMRIGHT", -T.space.sm, T.space.xs)
    badgeText = T.Text(badge, "small", "hearthCream", "")
    if type(badgeText) == "table" then
      call(badgeText, "SetPoint", "CENTER", badge, "CENTER", 0, 0)
      call(badgeText, "SetJustifyH", "CENTER")
    end
    call(badge, "Hide")
  end
  local pin = T.Text(row, "small", "accent", "")
  if type(pin) == "table" then
    call(pin, "SetPoint", "TOPRIGHT", row, "TOPRIGHT", -(T.space.sm + 30), -T.space.xs)
    call(pin, "SetJustifyH", "RIGHT")
  end
  call(row, "SetScript", "OnClick", function(self)
    if type(self._key) == "string" then
      Win.Select(self._key)
    end
  end)
  row._glyph = glyph
  row._name = name
  row._time = stamp
  row._preview = preview
  row._badge = badge
  row._badgeText = badgeText
  row._pin = pin
  return row
end

local function ensureFrame()
  if type(W.frame) == "table" then
    return W.frame
  end
  local parent = rawget(_G, "UIParent")
  local f = T.Fill(parent, "windowBg", { name = "MightiePackWhispers", kind = "Frame", edge = "hairline" })
  if type(f) ~= "table" then
    return nil
  end
  W.frame = f

  local state = activeState() or {}
  local defaults = (type(W.CHARACTER_DEFAULTS) == "table" and W.CHARACTER_DEFAULTS.window) or {}
  local width = math.max(M.WINDOW_MIN_WIDTH, tonumber(state.width) or tonumber(defaults.width) or 900)
  local height = math.max(M.WINDOW_MIN_HEIGHT, tonumber(state.height) or tonumber(defaults.height) or 560)
  call(f, "SetSize", width, height)
  local anchorPoint = type(state.anchorPoint) == "string" and state.anchorPoint or "CENTER"
  local relativePoint = type(state.relativePoint) == "string" and state.relativePoint or anchorPoint
  call(f, "SetPoint", anchorPoint, parent, relativePoint, tonumber(state.x) or 0, tonumber(state.y) or 0)
  call(f, "SetClampedToScreen", true)
  call(f, "SetResizable", true)
  if type(f.SetResizeBounds) == "function" then
    call(f, "SetResizeBounds", M.WINDOW_MIN_WIDTH, M.WINDOW_MIN_HEIGHT)
  else
    call(f, "SetMinResize", M.WINDOW_MIN_WIDTH, M.WINDOW_MIN_HEIGHT)
  end
  call(f, "SetMovable", true)
  call(f, "EnableMouse", true)
  call(f, "RegisterForDrag", "LeftButton")
  call(f, "SetScript", "OnDragStart", function(self)
    call(self, "StartMoving")
  end)
  call(f, "SetScript", "OnDragStop", function(self)
    call(self, "StopMovingOrSizing")
    Win.SaveGeometry()
  end)
  call(f, "SetScript", "OnSizeChanged", function()
    Win.Relayout()
  end)
  call(f, "SetScript", "OnUpdate", function()
    if W._dividerDrag == true then
      Win.UpdateDividerDrag()
    end
    Win.Flush()
  end)
  call(f, "SetScript", "OnShow", function()
    setPropagate(f, true)
  end)
  call(f, "SetScript", "OnHide", function()
    W._dividerDrag = false
    Win.ClearComposerFocus()
  end)
  call(f, "SetScript", "OnKeyDown", onKeyDown)
  call(f, "EnableKeyboard", true)
  setPropagate(f, true)

  -- Title bar.
  W.title = T.Text(f, "heading", "accent", "Whispers")
  if type(W.title) == "table" then
    call(W.title, "SetPoint", "TOPLEFT", f, "TOPLEFT", T.space.sm, -T.space.sm)
    call(W.title, "SetJustifyH", "LEFT")
  end
  local xOffset = -T.space.xs
  W.closeBtn, xOffset = headerButton(f, "x", M.HEADER_BUTTON_HEIGHT, xOffset, function() Win.Hide() end)
  W.deleteBtn, xOffset = headerButton(f, "Del", 34, xOffset, function() Win.DeleteActive() end)
  W.readBtn, xOffset = headerButton(f, "Read", 44, xOffset, function() Win.MarkReadActive() end)
  W.pinBtn, xOffset = headerButton(f, "Pin", 38, xOffset, function() Win.TogglePin() end)
  W.newBtn, xOffset = headerButton(f, "+ New", 54, xOffset, function() Win.ToggleNewTarget() end)

  -- Contacts pane: search over the sorted list.
  local contacts = T.Fill(f, "panelBg", { kind = "Frame", edge = "hairline" })
  W.contactsPane = contacts
  if type(contacts) == "table" then
    local searchBg = T.Panel(contacts, { bg = "panelDeep", edge = "cardLine" })
    W.searchBg = searchBg
    local search = T.EditBox(contacts, {
      name = "MightiePackWhispersSearch",
      onEscape = function() end,
    })
    W.searchBox = search
    if type(search) == "table" then
      call(search, "SetMultiLine", false)
      call(search, "SetMaxBytes", 120)
      call(search, "SetTextInsets", T.size.editInset, T.size.editInset, T.size.editInset, T.size.editInset)
      if type(searchBg) == "table" then
        call(search, "SetAllPoints", searchBg)
      end
      call(search, "SetScript", "OnTextChanged", function(self)
        if W._searchBusy == true then
          return
        end
        local ok, value = call(self, "GetText")
        Win.SetSearch((ok and type(value) == "string") and value or "")
      end)
    end
    local list = T.ScrollList(contacts, { step = M.ROW_HEIGHT })
    W.railList = list
    W.railRows = {}
    W.railExpand = T.Button(contacts, ">", {
      font = "small",
      onClick = function() Win.ExpandRail() end,
    })
    if type(W.railExpand) == "table" then
      call(W.railExpand, "SetSize", 30, M.HEADER_BUTTON_HEIGHT)
      call(W.railExpand, "Hide")
    end
  end

  -- The divider handle between the contacts pane and the content column.
  local divider = T.Fill(f, "hairline", { kind = "Button" })
  W.divider = divider
  if type(divider) == "table" then
    call(divider, "EnableMouse", true)
    call(divider, "SetScript", "OnMouseDown", function(_, button)
      if button == "LeftButton" then
        W._dividerDrag = true
      end
    end)
    call(divider, "SetScript", "OnMouseUp", function()
      W._dividerDrag = false
      Win.SaveGeometry()
    end)
  end

  -- The transcript pane: the style-neutral region the transcript will live in.
  -- NOTHING is painted into it here — the transcript's shape (scrolling frame
  -- vs chat bubbles) is Jeremy's call and comes with its own build.
  W.transcriptPane = T.Fill(f, "panelDeep", { kind = "Frame" })

  -- Composer.
  local composer = T.EditBox(f, {
    name = "MightiePackWhispersComposer",
    onEscape = function() end,
  })
  W.composer = composer
  if type(composer) == "table" then
    call(composer, "SetMaxBytes", TextLimits.LONG_INPUT_MAX_BYTES)
    call(composer, "SetScript", "OnTextChanged", onComposerTextChanged)
    call(composer, "SetScript", "OnEnterPressed", onComposerEnter)
  end
  W.sendBtn = T.Button(f, "Send", {
    font = "small",
    onClick = function() Win.SendComposer() end,
  })

  -- Resize grip (OnTheGrind's shape): drag sizes the frame; the release
  -- settles it and saves the geometry to MightiePackWhisperCharDB.window.
  local grip = T.Fill(f, "panelBg", { kind = "Button", edge = "cardLine" })
  W.grip = grip
  if type(grip) == "table" then
    call(grip, "EnableMouse", true)
    call(grip, "SetScript", "OnMouseDown", function(_, button)
      if button == "LeftButton" then
        call(f, "StartSizing", "BOTTOMRIGHT")
      end
    end)
    call(grip, "SetScript", "OnMouseUp", function()
      call(f, "StopMovingOrSizing")
      Win.SaveGeometry()
      Win.Relayout()
      Win.Refresh()
    end)
  end

  -- New-whisper target entry (A10), revealed by the "+ New" button.
  local targetBg = T.Panel(f, { bg = "panelDeep", edge = "cardLine" })
  W.newTargetBg = targetBg
  if type(targetBg) == "table" then
    W.newTargetHint = T.Text(targetBg, "small", "textMuted", "Name or BattleTag")
    if type(W.newTargetHint) == "table" then
      call(W.newTargetHint, "SetPoint", "LEFT", targetBg, "LEFT", T.space.sm, 0)
      call(W.newTargetHint, "SetJustifyH", "LEFT")
    end
    local entry = T.EditBox(f, {
      name = "MightiePackWhispersNewTarget",
      onEscape = function() Win.ToggleNewTarget(false) end,
    })
    W.newTargetEntry = entry
    if type(entry) == "table" then
      call(entry, "SetMultiLine", false)
      call(entry, "SetMaxBytes", 80)
      call(entry, "SetAllPoints", targetBg)
      call(entry, "SetScript", "OnTextChanged", function(self)
        local ok, value = call(self, "GetText")
        local hasText = ok and type(value) == "string" and value ~= ""
        if type(W.newTargetHint) == "table" then
          if hasText then
            call(W.newTargetHint, "Hide")
          else
            call(W.newTargetHint, "Show")
          end
        end
      end)
      call(entry, "SetScript", "OnEnterPressed", function(self)
        local ok, value = call(self, "GetText")
        if Win.StartConversationWith(ok and value or nil) ~= nil then
          call(self, "SetText", "")
          Win.ToggleNewTarget(false)
        end
      end)
    end
    call(targetBg, "Hide")
  end

  W._dividerDrag = false
  W._dirty = false
  W._newTargetOpen = false
  Win.Relayout()
  call(f, "Hide")
  return f
end

-- Shows the frame without painting a rebuild (used by AutoOpen, which must not
-- rebuild inside an event handler, and by the new-whisper entry, which paints
-- itself through Select).
showFrameOnly = function()
  local f = ensureFrame()
  if type(f) ~= "table" then
    return false
  end
  call(f, "Show")
  Win.Relayout()
  return true
end

-- ── Layout application ──────────────────────────────────────────────────────
function Win.Relayout()
  local f = W.frame
  if type(f) ~= "table" then
    return nil
  end
  local state = activeState() or {}
  local okW, frameWidth = call(f, "GetWidth")
  local okH, frameHeight = call(f, "GetHeight")
  local width = (okW and type(frameWidth) == "number") and frameWidth or 900
  local height = (okH and type(frameHeight) == "number") and frameHeight or 560
  local layout = Win.CalculateLayout(state, width, height, state.contactsWidth)
  W.layout = layout

  local contacts = W.contactsPane
  if type(contacts) == "table" then
    call(contacts, "ClearAllPoints")
    call(contacts, "SetPoint", "TOPLEFT", f, "TOPLEFT", 0, -M.TOP_BAR_HEIGHT)
    call(contacts, "SetSize", layout.contactsWidth, layout.contactsHeight)
  end
  local searchBg = W.searchBg
  if type(searchBg) == "table" then
    call(searchBg, "ClearAllPoints")
    call(searchBg, "SetPoint", "TOPLEFT", contacts, "TOPLEFT",
      M.CONTACT_SEARCH_MARGIN, -M.CONTACT_SEARCH_MARGIN)
    call(searchBg, "SetPoint", "TOPRIGHT", contacts, "TOPRIGHT",
      -M.CONTACT_SEARCH_MARGIN, -M.CONTACT_SEARCH_MARGIN)
    call(searchBg, "SetHeight", M.CONTACT_SEARCH_HEIGHT)
    if layout.collapsed then
      call(searchBg, "Hide")
    else
      call(searchBg, "Show")
    end
  end
  if type(W.searchBox) == "table" then
    if layout.collapsed then
      call(W.searchBox, "Hide")
    else
      call(W.searchBox, "Show")
    end
  end
  if type(W.railExpand) == "table" then
    if layout.collapsed then
      call(W.railExpand, "Show")
    else
      call(W.railExpand, "Hide")
    end
  end
  local list = W.railList
  if type(list) == "table" and type(list.frame) == "table" then
    call(list.frame, "ClearAllPoints")
    call(list.frame, "SetPoint", "TOPLEFT", contacts, "TOPLEFT", 0, -M.SEARCH_TOTAL_HEIGHT)
    call(list.frame, "SetSize", layout.contactsWidth, layout.contactsListHeight)
    if layout.collapsed then
      call(list.frame, "Hide")
    else
      call(list.frame, "Show")
    end
  end
  local divider = W.divider
  if type(divider) == "table" then
    call(divider, "ClearAllPoints")
    call(divider, "SetPoint", "TOPLEFT", f, "TOPLEFT",
      layout.contactsWidth - math.floor(M.DIVIDER_HANDLE_WIDTH / 2), -M.TOP_BAR_HEIGHT)
    call(divider, "SetSize", M.DIVIDER_HANDLE_WIDTH, layout.contactsHeight)
    if layout.collapsed then
      call(divider, "Hide")
    else
      call(divider, "Show")
    end
  end
  local pane = W.transcriptPane
  if type(pane) == "table" then
    call(pane, "ClearAllPoints")
    call(pane, "SetPoint", "TOPLEFT", f, "TOPLEFT",
      layout.contactsWidth + M.DIVIDER, -M.TOP_BAR_HEIGHT)
    call(pane, "SetSize", layout.contentWidth, layout.threadHeight)
  end
  local composer = W.composer
  if type(composer) == "table" then
    call(composer, "ClearAllPoints")
    call(composer, "SetPoint", "BOTTOMLEFT", f, "BOTTOMLEFT",
      layout.contactsWidth + M.DIVIDER, 0)
    call(composer, "SetSize", layout.contentWidth - M.SEND_BUTTON_WIDTH - M.GRIP_SIZE,
      layout.composerHeight)
  end
  if type(W.sendBtn) == "table" then
    call(W.sendBtn, "ClearAllPoints")
    call(W.sendBtn, "SetPoint", "BOTTOMRIGHT", f, "BOTTOMRIGHT", -M.GRIP_SIZE, 0)
    call(W.sendBtn, "SetSize", M.SEND_BUTTON_WIDTH, layout.composerHeight)
  end
  if type(W.grip) == "table" then
    call(W.grip, "ClearAllPoints")
    call(W.grip, "SetPoint", "BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    call(W.grip, "SetSize", M.GRIP_SIZE, M.GRIP_SIZE)
  end
  if type(W.newTargetBg) == "table" then
    call(W.newTargetBg, "ClearAllPoints")
    call(W.newTargetBg, "SetPoint", "TOP", f, "TOP", 0, -(M.TOP_BAR_HEIGHT + T.space.xs))
    call(W.newTargetBg, "SetSize", M.TARGET_WIDTH, M.TARGET_HEIGHT)
  end
  return layout
end

-- ── Rail painting ───────────────────────────────────────────────────────────
function Win.PaintRail(entries)
  local list = W.railList
  if type(list) ~= "table" or type(list.child) ~= "table" then
    return 0
  end
  entries = type(entries) == "table" and entries or {}
  local layout = W.layout
  local paneWidth = layout and layout.contactsWidth or 300
  local rowWidth = math.max(40, paneWidth - T.space.sm * 2 - T.size.scrollCueGutter)
  local rt = W.rt
  local now = nowOf(rt)
  local count = math.min(#entries, M.ROW_POOL)
  for index = 1, count do
    local entry = entries[index]
    local row = W.railRows[index]
    if type(row) ~= "table" then
      row = buildRow(list.child, index, rowWidth)
      W.railRows[index] = row
    end
    if type(row) == "table" then
      row._key = entry.key
      call(row, "SetWidth", rowWidth)
      call(row, "Show")
      setText(row._name, entry.displayName)
      if type(row._name) == "table" then
        local r, g, b = T.ClassColor(entry.classTag)
        if r ~= nil then
          call(row._name, "SetTextColor", r, g, b, 1)
        else
          local tr, tg, tb, ta = T.R("text")
          call(row._name, "SetTextColor", tr, tg, tb, ta)
        end
      end
      setText(row._preview, entry.preview)
      setText(row._time, Win.RelativeTime(entry.lastActivityAt, now))
      local glyphText = Win.GlyphText(entry.status)
      setText(row._glyph, glyphText or "")
      setText(row._pin, entry.pinned and "PIN" or "")
      local badgeText = Win.BadgeText(entry.unread)
      if type(row._badge) == "table" then
        if badgeText ~= nil then
          setText(row._badgeText, badgeText)
          call(row._badge, "Show")
        else
          call(row._badge, "Hide")
        end
      end
    end
  end
  for index = count + 1, #(W.railRows or {}) do
    local row = W.railRows[index]
    if type(row) == "table" then
      row._key = nil
      call(row, "Hide")
    end
  end
  if type(list.SetContent) == "function" then
    call(list, "SetContent", rowWidth, math.max(1, count) * M.ROW_PITCH)
  end
  if type(list.SetRange) == "function" then
    local viewHeight = layout and layout.contactsListHeight or 0
    call(list, "SetRange", math.max(0, count * M.ROW_PITCH - viewHeight))
  end
  return count
end

-- ── Paint ───────────────────────────────────────────────────────────────────
function Win.Refresh()
  local f = W.frame
  if type(f) ~= "table" then
    return false
  end
  W._dirty = false
  local layout = Win.Relayout()
  local rt = W.rt
  local entries = Win.BuildEntries(rt, W._search)
  Win.PaintRail(entries)
  local activeKey = Win.ActiveKey()
  local activeName = nil
  if activeKey ~= nil then
    for _, entry in ipairs(entries) do
      if entry.key == activeKey then
        activeName = entry.displayName
        break
      end
    end
    if activeName == nil then
      local conversation = Store.Find(rt.store, activeKey)
      if type(conversation) == "table" then
        activeName = Win.DisplayName(conversation.displayName or conversation.contactDisplayName
          or conversation.battleTag or activeKey, Win.CollectClashingBattleTags(rt.store))
      end
    end
  end
  setText(W.title, activeName or "Whispers")
  if type(W.pinBtn) == "table" and type(W.pinBtn._label) == "table" then
    local pinned = activeKey ~= nil and Store.IsPinned(rt.store, activeKey)
    setText(W.pinBtn._label, pinned and "Unpin" or "Pin")
    call(W.pinBtn, "SetText", pinned and "Unpin" or "Pin")
  end
  W.layout = layout
  return true
end

-- ── Selection and window visibility ─────────────────────────────────────────
function Win.Select(key, deferPaint)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" or key == nil then
    return false
  end
  if Store.Find(rt.store, key) == nil then
    return false
  end
  if type(rt.characterState) == "table" then
    rt.characterState.activeConversationKey = key
  end
  Store.MarkRead(rt.store, key)
  if deferPaint == true then
    Win.RequestRefresh("window")
  elseif type(W.frame) == "table" then
    Win.Refresh()
  end
  return true
end

function Win.Show()
  local f = ensureFrame()
  if type(f) ~= "table" then
    return false
  end
  call(f, "Show")
  Win.Relayout()
  Win.Refresh()
  return true
end

function Win.Hide()
  Win.ClearComposerFocus()
  if type(W.frame) == "table" then
    call(W.frame, "Hide")
  end
  return true
end

function Win.SetVisible(visible)
  if visible then
    return Win.Show()
  end
  Win.Hide()
  return true
end

-- The conversation /wm opens on: the active one when it still exists, else the
-- most recently active conversation in the store.
function Win.MostRecentKey()
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return nil
  end
  local bestKey, bestAt, bestName = nil, nil, nil
  Store.ForEachConversation(rt.store, function(key, conversation)
    if type(conversation) == "table" then
      local at = tonumber(conversation.lastActivityAt) or 0
      local name = tostring(conversation.displayName or conversation.contactDisplayName
        or conversation.battleTag or key)
      local better = false
      if bestKey == nil then
        better = true
      elseif at ~= bestAt then
        better = at > bestAt
      elseif name ~= bestName then
        better = name < bestName
      else
        better = key < bestKey
      end
      if better then
        bestKey, bestAt, bestName = key, at, name
      end
    end
  end)
  return bestKey
end

function Win.Toggle()
  if Win.IsVisible() then
    Win.Hide()
    return false
  end
  local rt = W.rt
  local key = Win.ActiveKey()
  if key == nil then
    key = Win.MostRecentKey()
    if key ~= nil and type(rt) == "table" and type(rt.characterState) == "table" then
      rt.characterState.activeConversationKey = key
    end
  end
  Win.Show()
  if key ~= nil then
    Store.MarkRead(rt.store, key)
    Win.Refresh()
  end
  return true
end

function Win.StartConversation(key)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(key) ~= "string" then
    return false
  end
  if Store.Find(rt.store, key) == nil then
    return false
  end
  Win.Show()
  Win.Select(key)
  return true
end

-- ── Thread controls (A10) ───────────────────────────────────────────────────
function Win.TogglePin()
  local rt = W.rt
  local key = Win.ActiveKey()
  if key == nil then
    return false
  end
  if Store.IsPinned(rt.store, key) then
    Store.Unpin(rt.store, key)
  else
    Store.Pin(rt.store, key)
  end
  Win.Refresh()
  return Store.IsPinned(rt.store, key)
end

function Win.MarkReadActive()
  local rt = W.rt
  local key = Win.ActiveKey()
  if key == nil then
    return false
  end
  Store.MarkRead(rt.store, key)
  Win.Refresh()
  return true
end

function Win.DeleteActive()
  local rt = W.rt
  local key = Win.ActiveKey()
  if key == nil then
    return false
  end
  -- Explicit removal: the store's retention callback fires and clears the
  -- active key (rt.onConversationRemoved).
  Store.Remove(rt.store, key)
  if type(rt.characterState) == "table" and rt.characterState.activeConversationKey == key then
    rt.characterState.activeConversationKey = nil
  end
  Win.Refresh()
  return true
end

-- ── New-whisper target entry (A10) ──────────────────────────────────────────
-- Resolves a typed name / BattleTag to a conversation key: an existing
-- conversation when Identity's resolver matches one, else the key the first
-- line will land on (the same key shape ingest builds).
function Win.ResolveTargetKey(rt, rawTarget)
  if type(rt) ~= "table" or type(Identity) ~= "table" then
    return nil
  end
  local target = TextLimits.Trim(rawTarget)
  if target == nil then
    return nil
  end
  local channel = "WOW"
  if string.find(target, "#", 1, true) ~= nil and string.match(target, "^[^#]+#%d+$") ~= nil then
    channel = "BN"
  end
  local existing = Identity.ResolveWhisperConversation(rt, target, channel)
  if existing ~= nil then
    return existing, channel
  end
  if channel == "BN" then
    local normalized = Identity.NormalizeName(target)
    if type(normalized) ~= "string" or normalized == "" then
      return nil
    end
    return Identity.BuildConversationKey(rt.localProfileId, "BN::" .. normalized), channel
  end
  local contact = Identity.FromWhisper(target, nil, nil)
  if type(contact) ~= "table" or type(contact.contactKey) ~= "string" or contact.contactKey == "WOW::" then
    return nil
  end
  return Identity.BuildConversationKey(rt.localProfileId, contact.contactKey), channel
end

function Win.StartConversationWith(rawTarget)
  local rt = W.rt
  local key, channel = Win.ResolveTargetKey(rt, rawTarget)
  if key == nil then
    return nil
  end
  local conversation = Store.Find(rt.store, key)
  if conversation == nil then
    local target = TextLimits.Trim(rawTarget)
    local metadata
    if channel == "BN" then
      metadata = { channel = "BN", displayName = target, battleTag = target }
    else
      local contact = Identity.FromWhisper(target, nil, nil)
      metadata = { channel = "WOW", displayName = (type(contact) == "table" and contact.displayName) or target }
    end
    conversation = Store.EnsureConversation(rt.store, key, metadata)
  end
  if conversation == nil then
    return nil
  end
  showFrameOnly()
  Win.Select(key)
  Win.FocusComposer()
  return key
end

function Win.ToggleNewTarget(show)
  local bg = W.newTargetBg
  if type(bg) ~= "table" then
    return false
  end
  local want = show
  if want == nil then
    want = not (W._newTargetOpen == true)
  end
  W._newTargetOpen = want and true or false
  if want then
    call(bg, "Show")
    call(W.newTargetEntry, "SetFocus")
  else
    call(W.newTargetEntry, "ClearFocus")
    call(bg, "Hide")
  end
  return W._newTargetOpen
end

-- ── Composer ────────────────────────────────────────────────────────────────
function Win.BuildPayload(rt, conversation, text)
  local channel = conversation.channel or "WOW"
  local displayName = conversation.displayName or conversation.contactDisplayName
  return {
    conversationKey = conversation.conversationKey,
    channel = channel,
    target = displayName or conversation.battleTag,
    displayName = displayName,
    guid = conversation.guid,
    battleTag = conversation.battleTag,
    bnetAccountID = conversation.bnetAccountID,
    gameAccountName = conversation.gameAccountName,
    text = text,
  }
end

function Win.SendComposer()
  local rt = W.rt
  local edit = W.composer
  if type(rt) ~= "table" or type(edit) ~= "table" then
    return false
  end
  local okText, value = call(edit, "GetText")
  local text = (okText and type(value) == "string") and value or ""
  if TextLimits.Trim(text) == nil then
    return false
  end
  local key = Win.ActiveKey()
  if key == nil then
    return false
  end
  local conversation = Store.Find(rt.store, key)
  if conversation == nil then
    return false
  end
  local payload = Win.BuildPayload(rt, conversation, text)
  local sent = Send.Handle(rt, payload)
  if sent then
    W._limitBusy = true
    call(edit, "SetText", "")
    call(edit, "SetCursorPosition", 0)
    W._limitBusy = false
    W._acceptedText = nil
    W._acceptedCursor = 0
  end
  return sent
end

-- ── Transcript hyperlinks (A10) ─────────────────────────────────────────────
-- A link click (no shift) opens the link through SetItemRef. Shift-click
-- inserts the link into OUR composer directly — ChatEdit_InsertLink is never
-- called, because it reaches into the secure chat edit box and taints it.
function Win.InsertLinkIntoComposer(link)
  if type(link) ~= "string" or link == "" then
    return false
  end
  local edit = W.composer
  if type(edit) ~= "table" then
    return false
  end
  local okText, value = call(edit, "GetText")
  local before = (okText and type(value) == "string") and value or ""
  W._limitBusy = true
  local inserted = false
  if type(edit.Insert) == "function" then
    local okInsert = pcall(edit.Insert, edit, link)
    inserted = okInsert
  end
  W._limitBusy = false
  if not inserted then
    call(edit, "SetText", before .. link)
  end
  local okNow, nowText = call(edit, "GetText")
  local nextText = (okNow and type(nowText) == "string") and nowText or before
  if type(MessageSplit) == "table" and type(MessageSplit.Count) == "function"
    and MessageSplit.Count(nextText, TextLimits.MESSAGE_MAX_BYTES) > TextLimits.MAX_PARTS then
    local restoreText = type(W._acceptedText) == "string" and W._acceptedText or before
    W._limitBusy = true
    call(edit, "SetText", restoreText)
    call(edit, "SetCursorPosition", tonumber(W._acceptedCursor) or #restoreText)
    W._limitBusy = false
    return false
  end
  W._acceptedText = nextText
  W._acceptedCursor = #nextText
  return true
end

function Win.HandleHyperlinkClick(link, text, button)
  if type(link) ~= "string" or link == "" then
    return false
  end
  if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
    return Win.InsertLinkIntoComposer(link)
  end
  local setItemRef = rawget(_G, "SetItemRef")
  if type(setItemRef) ~= "function" then
    return false
  end
  pcall(setItemRef, link, text or link, button or "LeftButton")
  return true
end

-- The OnHyperlinkClick script signature a transcript row will carry.
function Win.OnHyperlinkClick(_, link, text, button)
  return Win.HandleHyperlinkClick(link, text, button)
end

-- ── Divider drag (contacts pane width + rail hysteresis) ────────────────────
function Win.SetContactsWidth(requestedWidth)
  local state = activeState()
  if type(state) ~= "table" then
    return nil
  end
  local requested = tonumber(requestedWidth) or 0
  local wasCollapsed = state.contactsCollapsed == true
  local collapsed = Win.NextCollapsed(wasCollapsed, requested)
  local okW, frameWidth = call(W.frame, "GetWidth")
  local width = (okW and type(frameWidth) == "number") and frameWidth or 900
  if collapsed then
    state.contactsCollapsed = true
  else
    state.contactsCollapsed = false
    state.contactsWidth = Win.ClampContactsWidth(width, requested, false)
    if wasCollapsed then
      local needed = Win.ExpandedWindowWidth(state.contactsWidth)
      if width < needed then
        call(W.frame, "SetWidth", needed)
      end
    end
  end
  Win.Relayout()
  return state.contactsWidth, state.contactsCollapsed
end

-- The rail's expand button: un-snaps the pane and grows the window to fit when
-- the collapsed window is narrower than the expanded pane needs.
function Win.ExpandRail()
  local state = activeState()
  if type(state) ~= "table" then
    return nil
  end
  state.contactsCollapsed = false
  local okW, frameWidth = call(W.frame, "GetWidth")
  local width = (okW and type(frameWidth) == "number") and frameWidth or 900
  local needed = Win.ExpandedWindowWidth(state.contactsWidth or 300)
  if width < needed then
    call(W.frame, "SetWidth", needed)
  end
  Win.Relayout()
  return state.contactsWidth
end

function Win.UpdateDividerDrag()
  local f = W.frame
  if type(f) ~= "table" then
    return nil
  end
  local mouseDown = rawget(_G, "IsMouseButtonDown")
  if type(mouseDown) == "function" then
    local okDown, held = pcall(mouseDown, "LeftButton")
    if okDown and held == false then
      W._dividerDrag = false
      Win.SaveGeometry()
      return nil
    end
  end
  local cursorFn = rawget(_G, "GetCursorPosition")
  if type(cursorFn) ~= "function" then
    return nil
  end
  local okC, cursorX = pcall(cursorFn)
  local okL, left = call(f, "GetLeft")
  if not okC or type(cursorX) ~= "number" or not okL or type(left) ~= "number" then
    return nil
  end
  return Win.SetContactsWidth(cursorX - left)
end

-- ── Combat-start focus clear (A10) ──────────────────────────────────────────
function Win.AttachCombatWatcher()
  if W._combatFrame ~= nil then
    return W._combatFrame
  end
  if type(CreateFrame) ~= "function" then
    return nil
  end
  local ok, frame = pcall(CreateFrame, "Frame")
  if not ok or type(frame) ~= "table" then
    return nil
  end
  if type(frame.RegisterEvent) == "function" then
    pcall(frame.RegisterEvent, frame, "PLAYER_REGEN_DISABLED")
  end
  if type(frame.SetScript) == "function" then
    pcall(frame.SetScript, frame, "OnEvent", function(_, event)
      if event == "PLAYER_REGEN_DISABLED" and Win.CLEAR_FOCUS_ON_COMBAT_START then
        Win.ClearComposerFocus()
      end
    end)
  end
  W._combatFrame = frame
  return frame
end

-- ── Bind: the §6 callbacks the engine calls ─────────────────────────────────
function Win.Bind(rt)
  if type(rt) ~= "table" then
    return false
  end
  W.rt = rt
  rt.toggle = function()
    return Win.Toggle()
  end
  rt.setWindowVisible = function(visible)
    return Win.SetVisible(visible)
  end
  rt.refreshWindow = function()
    return Win.RequestRefresh("window")
  end
  rt.scheduleRefresh = function(source)
    return Win.RequestRefresh(source or "ingest")
  end
  rt.isConversationOpen = function(key)
    return Win.IsConversationOpen(key)
  end
  rt.isWindowVisible = function()
    return Win.IsVisible()
  end
  rt.startConversation = function(key)
    return Win.StartConversation(key)
  end
  ensureFrame()
  Win.WatermarkActivity()
  Win.AttachCombatWatcher()
  return true
end
