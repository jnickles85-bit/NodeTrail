-- MightiePack / Modules / Whispers / Window.lua
--
-- The Whispers floating window, its floating speech-bubble button and the
-- incoming-whisper toast preview (P1b — spec §13, §20 A10; Jeremy's ruling of
-- Dec 27 2026: chat bubbles + the floating icon with an unread badge + the
-- toast preview).
--
-- One movable frame built from the pack's Theme tokens only (T.Fill / T.Panel /
-- T.Button / T.EditBox / T.Text / T.ScrollList; no inline colour, no texture
-- path of its own — tests/theme_tokens_spec.lua guards this file):
--
-- VISUAL POLISH (Card B, Dec 27 2026 — Neon's spec as Bruce amended it): the
-- window separates its surfaces by TONAL ELEVATION instead of gold wireframes.
-- The shell is `panel` (header, rail, composer footer) around a `panelDeep`
-- well, with 1px `cardLine` hairlines wherever two surfaces meet and the
-- WHITE8X8 backdrop discipline (edgeSize 1, insets 1). Every colour is a
-- T.pack token — the new ones (bubbleIn, bubbleOut, rowHover, rowSelected,
-- toastCard, textPrimary, textSecondary, textMeta, statusGreen, sendIdle,
-- dangerMuted, plus `panel` and `goldDim`) are registered in Theme.lua, so no
-- craft name is handed to the theme bare (the `panelDeep` defect, W16).
--   type        13px title, 12px bubble body / row names, 11px floor for every
--               label, timestamp, count and the Seen line (Bruce's amendment 3);
--               the header buttons stay 24px tall (pack mouse density).
--   header      32px: title at 12px; right to left the close x, the tick
--               (Read) before it, Del, Pin, + New — 4px apart, 11px labels,
--               + New the quiet primary, the rest ghosts.
--   bubbles     shrink-wrapped (text + 24, min 48, 12×8 padding, 72% column
--               cap, 12px well margins), body in textPrimary. POLISH #2 (Dec 28
--               2026, Jeremy's ruling): BORDERLESS, CLASS-TINTED — the plate
--               has no rim (one rounded nine-slice layer, no stroke); the fill
--               is the speaker's class colour washed over the dark bubble base
--               at the direction's own alpha (incoming: the sender's class,
--               bubbleWashIn @0.20 over bubbleIn; outgoing: the player's OWN
--               class — rt.localPlayerClassTag — bubbleWashOut @0.32 over
--               bubbleOut, the deeper of the two; no class known ⇒ the neutral
--               base fill). A failed line wears the dangerMuted wash instead
--               (tinted, not stroked) with its "Not sent" caption and actions.
--               BURST GROUPING: consecutive same-sender bubbles group — the
--               name/time line paints on the first bubble only (4px above:
--               Name + Time incoming, Time + "You" outgoing, right-aligned;
--               the TIME is the textTime token — textMeta at 45%, names full),
--               4px gaps in-group against 12px on switch. The Seen read line
--               sits 4px UNDER the last read outgoing bubble, right-aligned in
--               11px statusGreen. System lines still paint as one centred
--               muted line; failed/blocked bubbles keep their §11.6 actions.
--   rail        search inset 8 at 32 tall on panelDeep (rose border on focus,
--               our own "Search chats" placeholder — text-only: the client's
--               UI-Searchbox-Icon was not probed from the build seat), rows
--               48px with 12×8 padding, name and preview on ONE left x, a
--               cardLine @0.35 split, states rest transparent / hover
--               rowHover / selected rowSelected + 2px goldDim bar / unread
--               whisperRose @0.08 wash + 2px rose bar + 16px rose count pill.
--   composer    48px footer on `panel` at ONE line (top hairline, 8×12
--               padding): 32px box on panelDeep, rose border on focus, "Enter
--               to send"; Send is the box's own height, 56 wide — sendIdle
--               #181615 + muted label when empty, bubbleOut + whisperRose
--               @0.65 when ready, whisperRose @0.30 wash on hover. The footer
--               GROWS with the box — COMPOSER_LINE_HEIGHT per extra visible
--               line to a cap of 3 (footer 84, box 68, Send 68), the transcript
--               well giving up exactly that much — and returns to one line when
--               the box empties (live defect on 691d4fe: a long message painted
--               below the panel); past the cap the EditBox scrolls its own text.
--   icon        a 40px medallion: panelDeep @0.94 disc inside a 2px ring
--               (goldDim @0.85 at rest, whisperRose @1.00 hovered or unread),
--               the vendored WhisperMessenger two-bubble glyph (back rose,
--               front textPrimary), the unread badge TOPRIGHT (-4,-4), 16px
--               tall in whisperRose with a 1px panelDeep knockout rim, hidden
--               at zero.
--   toast       280×48, toastCard @0.96, a 2px whisperRose left bar, the
--               sender at 12px rose over the preview at 11px, × top-right, and
--               the hover border whisperRose @0.75.
--   grip        a ghost affordance (polish #2, Item 2): the bottom-right
--               GRIP_SIZE hit box carries only a corner glyph — three diagonal
--               ticks from the module's own whisper-grip mask — hidden at rest
--               and revealed on hover; Send stays clear of it (SEND_RIGHT_INSET).
--
--   title bar        "Whispers" (or the open contact's name) + the thread and
--                    window buttons: New, Pin, Read, Del, close; a resize grip
--                    in the bottom-right corner (geometry saved on release)
--   contacts rail    search box (30 high + 2×10 margins) over a sorted list:
--                    pinned first, sortOrder ascending (0 = unset sorts last),
--                    then lastActivityAt descending, then displayName
--                    ascending. Typing in the box filters the rail live on a
--                    case-insensitive substring of the contact's display name
--                    or its raw name / BattleTag (Win.SetSearch), keeping the
--                    rail's order; an empty or whitespace-only query — or Esc
--                    in the box — restores the full rail. A row shows the
--                    display name (class-coloured when classTag is known), the
--                    last preview, the relative
--                    time, the unread badge, the AFK/DND/offline glyph and,
--                    on a quarantine / unresolved (needsResolution) thread, a
--                    quiet 11px "?" marker in textSecondary at the row's
--                    bottom-left (W-10).
--                    Dragging the divider collapses the pane to the 46px rail
--                    below 110 and expands it again past 125 (hysteresis).
--   transcript pane  a scrolling column of chat BUBBLES (the owner's choice):
--                    incoming left, outgoing right, each bubble sized to its
--                    text (measured from the FontString, clamped to 72% of the
--                    column). Above a bubble: the sender name (class-coloured
--                    when known) + the clock time for an incoming line, the
--                    time + "You" for an outgoing one, and — on the newest
--                    outgoing line the contact has answered — the "Seen <time>
--                    You" read line, derived from the conversation's stored
--                    lastIncomingAt (no new store field). Links in the text are
--                    live: click opens via SetItemRef, shift-click inserts the
--                    link into OUR composer (ChatEdit_InsertLink is never
--                    called). A failed / blocked outgoing line carries its
--                    §11.6 actions under the bubble: failed ⇒ Retry + Discard,
--                    blocked ⇒ Discard. System lines (offline notices) paint as
--                    one centred muted line, not a bubble.
--   composer         EditBox:SetMaxBytes(800) (799 + terminator); on every
--                    change MessageSplit.Count must stay ≤ 4 parts or the text
--                    is restored to the last accepted text + cursor (upstream
--                    ComposerLimit.lua); Enter sends, Shift-Enter a newline;
--                    blank text sends nothing; a send routes through
--                    Send.Handle with the selected conversation's target. The
--                    box grows with its text — wrapped lines and newlines — to
--                    3 visible lines and the well shrinks to match (the
--                    `composerLines` field on the CalculateLayout seam:
--                    Win.ComposerLineCount measures, Win.Relayout applies);
--                    past the cap the height stays and the EditBox scrolls;
--                    Send rides the box's top at every size.
--   floating icon    a draggable speech-bubble button parented to UIParent
--                    (scope change vs §13, pulled forward by the owner's word:
--                    the spec had a minimap icon in P2). Click toggles the
--                    window (the same toggle as /wm), shift-click marks every
--                    conversation read, the tooltip carries the two bindings.
--                    A numeric badge on its corner shows the total unread across
--                    conversations and hides at zero. Its position is saved per
--                    character in MightiePackWhisperCharDB.icon.
--   toast preview    sender name + message preview beside the icon on a new
--                    incoming whisper, with a × to dismiss and click-to-open;
--                    fades and hides itself after TOAST_SECONDS. It rides the
--                    alert gate (Core.alertIncoming → W.AlertIncoming), so the
--                    per-conversation 2s throttle, the "no alert while the
--                    conversation is open" rule and the A8 sound coupling are
--                    the alert's own; the toast adds only the combat-lockdown
--                    veto and the preview.
--
-- Refresh scheduling (§13): ingest and store mutations set a dirty flag; the
-- window frame's OnUpdate — and the floating icon's, so the badge keeps up
-- while the window is closed — flush AT MOST ONCE per frame. Nothing rebuilds
-- inside an event handler — the window's rt.scheduleRefresh / rt.refreshWindow
-- both only mark dirty (and check auto-open), the flush paints.
--
-- FINISH PASS (Dec 28 2026 — Jia's whole-feature audit, W-01/W-02/W-04/W-05/
-- W-06/#10):
--   W-01   a refused send is never silent: rt.sendStatusByConversation[key]
--          (status + the short reason Send.Handle records) is read by the
--          window and shown under the composer; the footer grows 16px and the
--          well gives it up; a send that proceeds clears it. A failed line
--          paints the dangerMuted wash (polish #2: no stroke) and a
--          textPrimary "Not sent — <reason>" caption beside Retry / Discard.
--   W-02   a word is text: the rail's preview / clock / PIN and every button
--          label render in textSecondary or textPrimary, clearing 4.5:1 in
--          every state; goldDim / whisperRose / dangerMuted stay on bars,
--          edges and washes.
--   W-04   a blank transcript shows one centred muted line (+ New, /wm hide).
--   W-05   the header Del and /wm clear confirm through one StaticPopup naming
--          the contact (MIGHTIEPACK_WHISPERS_DELETE_CONVERSATION).
--   W-06   META_PART_GAP and TOAST_GAP snapped to 8 (the between-items step).
--   #10    the icon tooltip lists unread senders / counts while the badge is
--          non-zero.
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
-- MightiePackWhisperCharDB.window and .icon (window geometry persisted on drag
-- stop and on resize end; icon position on its drag stop; window restored at
-- first open).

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

-- ── Polish helpers (Card B, Dec 27 2026) ────────────────────────────────────
-- Neon's spec states ONE colour token at several alphas (the incoming border
-- at 0.85, the outgoing at 0.38, the unread wash at 0.08 …) and T.Fill /
-- T.FillBackdrop paint a token at its own stated alpha only. `dress` is the
-- one place a fill alpha and an edge alpha are stated together; its signature
-- mirrors T.Fill's — colour token, then opts with `edge` — so the W16 scan
-- reads every call site exactly the way it reads a T.FillBackdrop one.
--   opts: { edge = <token>, alpha = <fill alpha>, edgeAlpha = <edge alpha> }
local function dress(frame, colourToken, opts)
  if type(frame) ~= "table" then
    return frame
  end
  opts = opts or {}
  local edge = type(opts.edge) == "string" and opts.edge or nil
  T.FillBackdrop(frame, colourToken, { edge = edge, alpha = opts.alpha })
  if edge then
    local er, eg, eb = T.R(edge)
    call(frame, "SetBackdropBorderColor", er, eg, eb, opts.edgeAlpha or 1)
  end
  return frame
end

-- A rule from a token at a stated alpha: the 0.35 row hairline, the 2px
-- selected bar, the well/composer hairline. T.Rule states the token's own
-- alpha, so the alpha is applied on the texture it returns.
local function rule(parent, colourToken, alpha, height)
  local tex = T.Rule(parent, colourToken, height or T.space.hair)
  if type(tex) == "table" then
    call(tex, "SetAlpha", alpha or 1)
  end
  return tex
end

-- A FontString at a stated pixel size. Bruce's amendment 3 sets an 11px floor
-- and Neon's spec sizes type itself (13px title, 12px bubble body, 11px
-- labels); the client's font objects the pack names are 10/12/14, so the
-- polish pass states the size instead of inheriting the template's.
local function sizeText(fs, px)
  if type(fs) == "table" and type(px) == "number" then
    T.SetFont(fs, px)
  end
  return fs
end

-- ── Metrics (§13) ───────────────────────────────────────────────────────────
-- The layout numbers the spec states, named once. Defaults 900×560 with a
-- 300px contacts pane come from W.CHARACTER_DEFAULTS.window (Core.lua).
-- Card B (visual polish, Dec 27 2026): Neon's spec as Bruce amended it —
-- tonal elevation on the Carbon scale (4 / 8 / 12 / 16 / 24 / 32 / 48), the
-- 11px type floor (Bruce's amendment 3), the 24px header buttons (pack mouse
-- density, deliberate), 48px rail rows and the 40px medallion.
local M = {
  WINDOW_MIN_WIDTH = 640,
  WINDOW_MIN_HEIGHT = 320,
  CONTACTS_MIN_WIDTH = 180,
  CONTACTS_RAIL_WIDTH = 46,
  RAIL_COLLAPSE_BELOW = 110,
  RAIL_EXPAND_ABOVE = 125,
  DIVIDER = 1,
  TOP_BAR_HEIGHT = 32,
  COMPOSER_HEIGHT = 48,
  COMPOSER_PAD_X = 12,
  COMPOSER_PAD_Y = 8,
  COMPOSER_EDIT_HEIGHT = 32,
  -- The composer grows with its text up to COMPOSER_MAX_LINES visible lines,
  -- COMPOSER_LINE_HEIGHT per extra line — 18 covers a 13px font's 1.35 line box
  -- (17.55), so a full line always fits inside the grown box with room to
  -- spare. Past the cap the height stays and the EditBox scrolls its own text.
  COMPOSER_MAX_LINES = 3,
  COMPOSER_LINE_HEIGHT = 18,
  -- Growth measuring: the text is measured this much narrower than the box so a
  -- boundary line errs toward one more line, never one fewer; the fallback
  -- counts glyphs at 8px each (wider than the box font's average advance).
  COMPOSER_MEASURE_SLACK = 8,
  COMPOSER_FALLBACK_CHAR = 8,
  CONTACT_SEARCH_HEIGHT = 32,
  CONTACT_SEARCH_MARGIN = 8,
  ROW_HEIGHT = 48,
  ROW_PITCH = 48,
  ROW_PAD_X = 12,
  ROW_PAD_Y = 8,
  ROW_LINE_GAP = 2,
  SEND_BUTTON_WIDTH = 56,
  SEND_BUTTON_GAP = 8,
  GRIP_SIZE = 18,
  DIVIDER_HANDLE_WIDTH = 8,
  BADGE_WIDTH = 16,
  BADGE_HEIGHT = 16,
  HEADER_BUTTON_HEIGHT = 24,
  HEADER_BUTTON_GAP = 4,
  HEADER_PAD_X = 12,
  HEADER_TITLE_SIZE = 13,
  LABEL_SIZE = 11,
  BODY_SIZE = 12,
  -- Header button widths are the Carbon steps that hold their labels (11px):
  -- "+ New" 48, "Pin"/"Unpin" 40, "Read" 40, "Del" 32, the close 24 square.
  BUTTON_NEW_WIDTH = 48,
  BUTTON_PIN_WIDTH = 40,
  BUTTON_READ_WIDTH = 40,
  BUTTON_DEL_WIDTH = 32,
  BUTTON_CLOSE_WIDTH = 24,
  TARGET_WIDTH = 280,
  TARGET_HEIGHT = 30,
  -- The composer status line (W-01): the footer grows by this Carbon band under
  -- the box while a refused send's status shows, and the well gives it up.
  STATUS_LINE_HEIGHT = 16,
  -- Transcript bubbles (Jeremy's ruling: option B; Card B polish).
  TRANSCRIPT_PAD = 12,
  -- Item 2 (Dec 28 2026): the rounded plate's corner radius — the 8px third
  -- of the whisper-bubble media mask (a 24x24 rounded rect), the Carbon step
  -- between 4 and 12. Polish #2: the 1px rim is gone — the plate is ONE layer
  -- at inset 0 (the full rounded silhouette); depth comes from the class wash.
  BUBBLE_CORNER = 8,
  BUBBLE_MAX_FRACTION = 0.72,
  BUBBLE_PAD_H = 12,
  BUBBLE_PAD_V = 8,
  BUBBLE_MIN_INNER = 24,
  BUBBLE_GAP = 12,
  BUBBLE_GAP_IN_GROUP = 4,
  META_HEIGHT = 14,
  META_GAP = 4,
  -- W-06: the two pure gaps snapped to the Carbon scale (4 / 8 / 12 / 16 / 24
  -- / 32 / 48). 8 rather than 4: 4 is the pack's step INSIDE one cluster (the
  -- in-group bubble gap, the meta line's own META_GAP, the action button gap,
  -- the header button gap), while META_PART_GAP separates two distinct meta
  -- parts (sender name vs clock) and TOAST_GAP separates two floating things
  -- (the toast card from the medallion) — the between-items step is 8.
  META_PART_GAP = 8,
  SEEN_HEIGHT = 14,
  SEEN_GAP = 4,
  SYSTEM_HEIGHT = 16,
  ACTION_HEIGHT = 20,
  ACTION_GAP = 4,
  ACTION_RETRY_WIDTH = 46,
  ACTION_DISCARD_WIDTH = 58,
  TRANSCRIPT_SCROLL_STEP = 24,
  -- Floating medallion + unread badge (P1b scope change; Card B medallion).
  ICON_SIZE = 40,
  ICON_RING = 2,
  ICON_GLYPH = 26,
  ICON_BADGE_HEIGHT = 16,
  ICON_BADGE_INSET = 4,
  ICON_BADGE_MIN_WIDTH = 16,
  ICON_BADGE_RIM = 1,
  -- The icon tooltip lists at most this many unread senders before summarising
  -- the rest on one "+N more" line (#10).
  ICON_TOOLTIP_UNREAD_MAX = 4,
  -- Toast preview (rides the alert gate; 280 wide per the target shot).
  TOAST_WIDTH = 280,
  TOAST_HEIGHT = 48,
  TOAST_AVATAR = 24,
  TOAST_CLOSE = 18,
  -- W-06: 6 -> 8, the between-items Carbon step (see META_PART_GAP).
  TOAST_GAP = 8,
  TOAST_BAR = 2,
  TOAST_PAD_X = 12,
  TOAST_PREVIEW_MAX = 90,
  TOAST_SECONDS = 5,
  TOAST_FADE = 0.6,
}
M.SEARCH_TOTAL_HEIGHT = M.CONTACT_SEARCH_HEIGHT + M.CONTACT_SEARCH_MARGIN * 2
M.SEND_RIGHT_INSET = M.GRIP_SIZE + 4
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

-- Clamp a requested composer visible-line count into the shell's 1..cap range.
-- The growth math lives on the CalculateLayout seam: 1 line is today's 48px
-- footer, each extra line steps by COMPOSER_LINE_HEIGHT up to COMPOSER_MAX_LINES;
-- past the cap the height stays and the EditBox scrolls its own text.
function Win.ComposerVisibleLines(lines)
  local n = tonumber(lines) or 1
  if n < 1 then n = 1 end
  if n > M.COMPOSER_MAX_LINES then n = M.COMPOSER_MAX_LINES end
  return n
end

-- The §13 relayout math:
--   contactsHeight = height - topBarHeight
--   contentWidth   = width - contactsWidth - 1
--   threadHeight   = contentHeight - composerHeight - 1
-- state.composerLines is the composer's visible line count (Win.ComposerLineCount
-- clamped to 1..COMPOSER_MAX_LINES): the footer grows COMPOSER_LINE_HEIGHT per
-- extra line and the well gives up exactly that much, so the outer frame and
-- the rail never move. At the WINDOW_MIN_HEIGHT floor (320) three lines leave
-- threadHeight = 288 - 84 - 1 = 203; the math.max guards below are a belt-and-
-- braces floor for a height below the minimum, never reached in the window.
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
  local composerLines = Win.ComposerVisibleLines(state.composerLines)
  local composerExtra = (composerLines - 1) * M.COMPOSER_LINE_HEIGHT
  -- W-01: while a refused send's status line shows under the box the footer
  -- carries one STATUS_LINE_HEIGHT band more and the well gives it up.
  local composerStatus = state.sendStatus == true and M.STATUS_LINE_HEIGHT or 0
  local composerHeight = M.COMPOSER_HEIGHT + composerExtra + composerStatus
  if composerHeight > contentHeight - M.DIVIDER then
    composerHeight = math.max(M.COMPOSER_HEIGHT, contentHeight - M.DIVIDER)
  end
  -- The box keeps its 8px top + 8px bottom padding inside the footer: one line
  -- is 48 - 16 = 32, each extra line adds COMPOSER_LINE_HEIGHT to both. The
  -- status band never grows the box — it sits under it.
  local composerEditHeight = M.COMPOSER_EDIT_HEIGHT + composerExtra
  local threadHeight = contentHeight - composerHeight - M.DIVIDER
  if threadHeight < 0 then threadHeight = 0 end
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
    composerLines = composerLines,
    composerEditHeight = composerEditHeight,
    composerStatusHeight = composerStatus,
    threadHeight = threadHeight,
    -- The transcript's own column: the content column minus the scroll cue's
    -- gutter, so a right-hand bubble never sits under the cue.
    threadWidth = math.max(40, contentWidth - T.size.scrollCueGutter),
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

-- W-10: the rail marker on a quarantine / unresolved thread (A1:
-- conversation.needsResolution == true) — a quiet 11px "?" in textSecondary at
-- the row's bottom-left, clear of the status glyph (top-left), the class icon
-- and the name/preview column. The colour is the textSecondary token (pinned
-- at 4.5:1 in every row state by W25); the text is one named token so the
-- marker is never a literal in the paint code.
Win.UNRESOLVED_MARKER = "?"

-- W-04: the blank transcript's one centred muted line — what to do on first
-- open (and what /wm hide is). Painted in textMeta on the panelDeep well
-- (4.77:1) only while nothing is painted.
Win.EMPTY_TRANSCRIPT_TEXT =
  "No whispers yet — press + New to start one.  /wm hide toggles whispers in your default chat."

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

-- ── Transcript helpers (§13 bubbles; §11.6 delivery actions) ────────────────
-- The clock the reference draws beside a sender name: H:MM AM/PM. The client's
-- `date` answers in the player's own timezone; a harness without it falls back
-- to the UTC arithmetic so the format is still pinned.
function Win.FormatClock(sentAt)
  local stamp = tonumber(sentAt)
  if stamp == nil or stamp <= 0 then
    return ""
  end
  local dateFn = rawget(_G, "date")
  if type(dateFn) == "function" then
    local ok, text = pcall(dateFn, "%I:%M %p", stamp)
    if ok and type(text) == "string" and text ~= "" then
      return (string.gsub(text, "^0", ""))
    end
  end
  local seconds = math.floor(stamp) % 86400
  local hour = math.floor(seconds / 3600)
  local minute = math.floor((seconds % 3600) / 60)
  local suffix = hour >= 12 and "PM" or "AM"
  local hour12 = hour % 12
  if hour12 == 0 then
    hour12 = 12
  end
  return string.format("%d:%02d %s", hour12, minute, suffix)
end

-- §11.6: failed ⇒ Retry / Discard; blocked ⇒ Discard only; a normal send carries
-- no delivery field at all (A4: the queued state is cut).
function Win.DeliveryActions(delivery)
  if delivery == "failed" then
    return { "Retry", "Discard" }
  end
  if delivery == "blocked" then
    return { "Discard" }
  end
  return nil
end

-- W-01 (Improvement #2): the caption beside Retry / Discard on a failed line —
-- the words "Not sent" plus the record's own stored reason when it carries one
-- ("Send failed", "Message too long"). nil for any line that is not failed.
function Win.NotSentText(descriptor)
  if type(descriptor) ~= "table" or descriptor.delivery ~= "failed" then
    return nil
  end
  local reason = descriptor.blockedReason
  if type(reason) ~= "string" or reason == "" then
    return "Not sent"
  end
  return "Not sent — " .. reason
end

-- The read line belongs on the newest outgoing line the contact has answered:
-- the newest normal outgoing send stored BEFORE the conversation's last
-- incoming user line. Store order decides, not `sentAt <= lastIncomingAt`: a
-- reply landing in the same second as your send would otherwise mark a line
-- that was itself sent after the reply (the store orders same-second lines by
-- lineID, and ChronologicalInsert keeps messages in that order). Nothing new
-- is persisted — the mark is derived from lines P1a already stores.
function Win.ReadMarkerIndex(conversation)
  if type(conversation) ~= "table" or type(conversation.messages) ~= "table" then
    return nil
  end
  local answeredAt = tonumber(conversation.lastIncomingAt)
  if answeredAt == nil or answeredAt <= 0 then
    return nil
  end
  local messages = conversation.messages
  local replyIndex = nil
  for index = #messages, 1, -1 do
    local message = messages[index]
    if type(message) == "table" and message.direction == "in" and message.kind == "user" then
      replyIndex = index
      break
    end
  end
  if replyIndex == nil then
    return nil
  end
  for index = replyIndex - 1, 1, -1 do
    local message = messages[index]
    if type(message) == "table" and message.direction == "out" and message.kind == "user"
      and message.delivery == nil then
      return index
    end
  end
  return nil
end

-- One descriptor per stored message, in stored order. Pure data: the paint pass
-- measures and places, these fields are what a spec pins.
--
-- Card B burst grouping: `groupStart` is true when this line opens a new burst
-- (first line, a switch of direction, a change of incoming sender, or the line
-- after a system row). The name/time line paints only on a group's first
-- bubble, the gap inside a group is 4px against 12px between groups.
function Win.TranscriptRows(conversation, clashes)
  local rows = {}
  if type(conversation) ~= "table" or type(conversation.messages) ~= "table" then
    return rows
  end
  local markerIndex = Win.ReadMarkerIndex(conversation)
  local fallbackName = conversation.displayName or conversation.contactDisplayName
    or conversation.battleTag or ""
  -- Polish #2 (Item 1): the outgoing bubble wears the PLAYER's own class — the
  -- character being played (rt.localPlayerClassTag), with the stored
  -- senderClassTag (Ingest.BuildMessage) as the fallback when the runtime
  -- carries none. The incoming bubble wears the sender's class, from the
  -- message when it differs from the thread's class and the conversation
  -- record otherwise. A token that is not a string is no class at all.
  local ownClassTag = type(W.rt) == "table" and W.rt.localPlayerClassTag or nil
  if type(ownClassTag) ~= "string" then ownClassTag = nil end
  for index, message in ipairs(conversation.messages) do
    if type(message) == "table" then
      local isSystem = message.kind == "system"
      local direction = message.direction == "out" and "out" or "in"
      local sender
      if direction == "out" then
        sender = "You"
      else
        local rawName = message.playerName or fallbackName
        sender = Win.DisplayName(tostring(rawName or ""), clashes)
      end
      local previous = rows[#rows]
      local sameSender = previous ~= nil and previous.kind == "bubble" and not isSystem
        and previous.direction == direction and previous.sender == sender
      local classTag
      local bubbleClassTag
      if direction == "out" then
        bubbleClassTag = ownClassTag or message.senderClassTag
      else
        classTag = message.classTag or conversation.classTag
        bubbleClassTag = classTag
      end
      if type(bubbleClassTag) ~= "string" then bubbleClassTag = nil end
      rows[#rows + 1] = {
        index = index,
        id = message.id,
        kind = isSystem and "system" or "bubble",
        direction = direction,
        text = tostring(message.text or ""),
        sender = sender,
        classTag = (direction == "in") and classTag or nil,
        bubbleClassTag = bubbleClassTag,
        time = Win.FormatClock(message.sentAt),
        sentAt = tonumber(message.sentAt),
        seenAt = (index == markerIndex) and tonumber(conversation.lastIncomingAt) or nil,
        delivery = message.delivery,
        blockedReason = message.blockedReason,
        actions = Win.DeliveryActions(message.delivery),
        groupStart = isSystem or (not sameSender),
        message = message,
      }
    end
  end
  return rows
end

-- The bubble's width for a text that measured textWidth: never narrower than
-- the small floor, never wider than the column's share (72% by default). The
-- text inside then wraps at width - 2×BUBBLE_PAD_H.
function Win.BubbleWidth(textWidth, columnWidth)
  local column = math.max(M.BUBBLE_MIN_INNER + M.BUBBLE_PAD_H * 2,
    tonumber(columnWidth) or 0)
  local maxBubble = math.max(M.BUBBLE_MIN_INNER + M.BUBBLE_PAD_H * 2,
    math.floor(column * M.BUBBLE_MAX_FRACTION))
  local maxInner = maxBubble - M.BUBBLE_PAD_H * 2
  local inner = math.ceil(tonumber(textWidth) or 0)
  if inner < M.BUBBLE_MIN_INNER then
    inner = M.BUBBLE_MIN_INNER
  end
  if inner > maxInner then
    inner = maxInner
  end
  return inner + M.BUBBLE_PAD_H * 2, inner, maxInner
end

-- The toast's one-line preview: newlines folded, trimmed, cut at
-- TOAST_PREVIEW_MAX with an ellipsis.
function Win.ToastPreviewText(text)
  if type(text) ~= "string" then
    return ""
  end
  local flat = string.gsub(text, "%s+", " ")
  local trimmed = string.match(flat, "^%s*(.-)%s*$") or ""
  if #trimmed <= M.TOAST_PREVIEW_MAX then
    return trimmed
  end
  return string.sub(trimmed, 1, M.TOAST_PREVIEW_MAX) .. "..."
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
    -- The query matches what the row shows (its display name) or the
    -- contact's own identity — the raw name and BattleTag it was derived
    -- from — so "sam#1234" finds a Sam whose row reads "Sam". An empty
    -- query matches everything (matchesQuery's first line).
    local identity = conversation.displayName or conversation.contactDisplayName
      or conversation.battleTag
    if matchesQuery(displayName, trimmed) or matchesQuery(identity, trimmed)
      or matchesQuery(conversation.battleTag, trimmed) then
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
        -- W-10: a quarantine / unresolved thread (A1) wears the rail marker.
        needsResolution = conversation.needsResolution == true,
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

-- ── Held target (W-03): "+ New" persists nothing until its first line ───────
-- Win.StartConversationWith resolves a typed target to the key its first line
-- will land on (Win.ResolveTargetKey) but does NOT write it to the store: one
-- mistyped name used to leave an empty conversation in MightiePackWhisperDB
-- forever (isUnused keeps an empty record out of eviction, and
-- Retention.IsExpired refuses timestamp-0 records, so nothing ever removed it).
-- The target — its key plus the metadata a record would carry — is held in
-- W._draft, session-only and never saved. The store record is created by the
-- first send (Win.SendComposer) or the first incoming whisper (Ingest).
--
-- How a not-yet-persisted thread is held: the character's
-- activeConversationKey names the held key (so the selection, the header
-- title, the composer's target and isConversationOpen all follow it), the
-- draft carries the display name / channel / BattleTag for the readers that
-- would otherwise read them off the record, and there is no rail row and no
-- transcript until a line lands. Pin and Mark-Read are no-ops on it; Del drops
-- the draft (nothing was persisted to lose).
local function draftTarget(rt, key)
  local draft = W._draft
  if type(draft) ~= "table" or type(draft.metadata) ~= "table" or draft.key ~= key then
    return nil
  end
  if type(rt) == "table" and type(rt.store) == "table" and Store.Find(rt.store, key) ~= nil then
    -- A line landed (the send echo, or an incoming whisper): the record exists
    -- and the draft is done.
    W._draft = nil
    return nil
  end
  return draft
end

-- The metadata a not-yet-persisted "+ New" target is held with (channel,
-- displayName, battleTag …), or nil when `key` is not a held target.
function Win.PendingTarget(key)
  local draft = draftTarget(W.rt, key)
  return draft ~= nil and draft.metadata or nil
end

function Win.ActiveKey()
  local rt = W.rt
  local char = type(rt) == "table" and rt.characterState or nil
  local key = type(char) == "table" and char.activeConversationKey or nil
  if key == nil or type(rt) ~= "table" or type(rt.store) ~= "table" then
    return nil
  end
  if Store.Find(rt.store, key) ~= nil then
    if type(W._draft) == "table" and W._draft.key == key then
      W._draft = nil
    end
    return key
  end
  -- A "+ New" target held for its first line (W-03): selected, not yet saved.
  if draftTarget(rt, key) ~= nil then
    return key
  end
  return nil
end

-- W-01: the availability refusal Send.Handle recorded for a conversation (nil
-- when there is none). The window reads this table — nothing else did before.
function Win.SendStatus(key)
  local rt = W.rt
  local statuses = type(rt) == "table" and rt.sendStatusByConversation or nil
  if type(statuses) ~= "table" or key == nil then
    return nil
  end
  return statuses[key]
end

-- The one-line composer status for a refusal record: the status word the
-- record carries plus its short reason ("Send unavailable — BattleTag
-- mismatch"). nil when there is no record.
function Win.SendStatusText(record)
  if type(record) ~= "table" then
    return nil
  end
  local status = type(record.status) == "string" and record.status ~= "" and record.status
    or "Send unavailable"
  local reason = type(record.reason) == "string" and record.reason ~= "" and record.reason or nil
  if reason == nil then
    return status
  end
  return status .. " — " .. reason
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

-- ── Header button (Card B) ──────────────────────────────────────────────────
-- One builder, three faces (rest / hover / active, plus the active-hover
-- pair): 24px tall (the pack's mouse density, deliberate), an 11px label, a
-- transparent ghost at rest. Every colour is a T.pack token, every alpha is
-- Neon's.
--   faces: { rest = {...}, hover = {...}, active = {...}, activeHover = {...} }
--   face:  { bg, bgAlpha, edge, edgeAlpha, label }
local function paintHeaderButton(btn)
  if type(btn) ~= "table" or type(btn._faces) ~= "table" then
    return
  end
  local faces = btn._faces
  local face = faces.rest
  if btn._active == true and faces.active then
    face = (btn._hover == true and faces.activeHover) or faces.active
  elseif btn._hover == true and faces.hover then
    face = faces.hover
  end
  if type(face) ~= "table" then
    return
  end
  local br, bg, bb = T.R(face.bg or "panel")
  call(btn, "SetBackdropColor", br, bg, bb, face.bgAlpha or 0)
  local er, eg, eb = T.R(face.edge or "panel")
  call(btn, "SetBackdropBorderColor", er, eg, eb, face.edgeAlpha or 0)
  if type(btn._label) == "table" then
    local tr, tg, tb = T.R(face.label or "textSecondary")
    call(btn._label, "SetTextColor", tr, tg, tb, 1)
  end
end

local function headerButton(parent, label, width, faces, onClick, height)
  -- Transparent at rest (fill alpha 0), but the backdrop still carries its
  -- edge file: without one SetBackdropBorderColor has nothing to paint on and
  -- the hover border would never show in the client.
  local btn = T.Fill(parent, "panel", { kind = "Button", edge = "cardLine", alpha = 0 })
  if type(btn) ~= "table" then
    return nil
  end
  call(btn, "SetSize", width, height or M.HEADER_BUTTON_HEIGHT)
  local fs = T.Text(btn, "small", "textSecondary", label)
  if type(fs) == "table" then
    sizeText(fs, M.LABEL_SIZE)
    call(fs, "SetPoint", "CENTER", btn, "CENTER", 0, 0)
    call(fs, "SetJustifyH", "CENTER")
    call(fs, "SetWordWrap", false)
    call(btn, "SetFontString", fs)
    btn._label = fs
  end
  call(btn, "SetText", label or "")
  btn._faces = faces
  btn._hover = false
  btn._active = false
  if type(onClick) == "function" then
    call(btn, "SetScript", "OnClick", onClick)
  end
  call(btn, "SetScript", "OnEnter", function(self)
    self._hover = true
    paintHeaderButton(self)
  end)
  call(btn, "SetScript", "OnLeave", function(self)
    self._hover = false
    paintHeaderButton(self)
  end)
  call(btn, "SetScript", "OnHide", function(self)
    self._hover = false
    paintHeaderButton(self)
  end)
  paintHeaderButton(btn)
  return btn
end

-- The faces the Whispers chrome wears. A ghost is transparent at rest with no
-- border (alpha 0 on a cardLine edge) and rowHover + cardLine on hover.
--
-- W-02 (owner ruling: a word is text): any face whose label reads as a WORD —
-- "Pin"/"Unpin", "Del", the close x, "Send" — carries a text token that clears
-- 4.5:1 in every state (textSecondary at rest, textPrimary on hover / while
-- pinned). goldDim / dangerMuted stay on the fills and edges as decoration.
local GHOST_REST = { bg = "panel", bgAlpha = 0, edge = "cardLine", edgeAlpha = 0, label = "textSecondary" }
local GHOST_HOVER = { bg = "rowHover", bgAlpha = 1, edge = "cardLine", edgeAlpha = 1, label = "textPrimary" }
local BUTTON_FACES = {
  -- + New: the quiet primary.
  new = {
    rest = { bg = "bubbleOut", bgAlpha = 1, edge = "whisperRose", edgeAlpha = 0.45, label = "textPrimary" },
    hover = { bg = "whisperRose", bgAlpha = 0.24, edge = "whisperRose", edgeAlpha = 0.65, label = "textPrimary" },
  },
  ghost = { rest = GHOST_REST, hover = GHOST_HOVER },
  -- Pin: a ghost that goes gold while the thread is pinned — the gold is the
  -- wash and the edge, the word stays textPrimary (was goldDim on a goldDim
  -- wash: 2.78 / 2.54:1).
  pin = {
    rest = GHOST_REST,
    hover = GHOST_HOVER,
    active = { bg = "goldDim", bgAlpha = 0.15, edge = "goldDim", edgeAlpha = 0.65, label = "textPrimary" },
    activeHover = { bg = "goldDim", bgAlpha = 0.24, edge = "goldDim", edgeAlpha = 0.85, label = "textPrimary" },
  },
  -- Del / the close x: the ghost's danger hover — the danger wash + edge, the
  -- word in textPrimary (was dangerMuted on its own wash: 3.78 / 3.69:1).
  danger = {
    rest = GHOST_REST,
    hover = { bg = "dangerMuted", bgAlpha = 0.14, edge = "dangerMuted", edgeAlpha = 0.65, label = "textPrimary" },
  },
  -- Send: idle while the box is empty, ready when it holds text. The idle
  -- label is textSecondary (was textMeta on sendIdle: 4.43:1, under the floor).
  send = {
    rest = { bg = "sendIdle", bgAlpha = 1, edge = "sendIdle", edgeAlpha = 1, label = "textSecondary" },
    active = { bg = "bubbleOut", bgAlpha = 1, edge = "whisperRose", edgeAlpha = 0.65, label = "textPrimary" },
    activeHover = { bg = "whisperRose", bgAlpha = 0.30, edge = "whisperRose", edgeAlpha = 0.65, label = "textPrimary" },
  },
}

-- The faces are published on Win so the contrast spec can compute every
-- state's label-over-wash pair from the real table (W-02).
Win.BUTTON_FACES = BUTTON_FACES

-- ── Rail rows (Card B) ──────────────────────────────────────────────────────
-- 48px tall, 12×8 padding, the name and the preview on ONE left x (both clear
-- the glyph column), the time top-right, the unread pill bottom-right. The
-- row's whole state lives in paintRailRow: resting transparent, hover
-- rowHover, selected rowSelected + the 2px goldDim bar, unread a whisperRose
-- @0.08 wash + the 2px whisperRose bar. A hairline (cardLine @0.35) splits
-- one resting row from the next.
local RAIL_GLYPH_COLUMN = 20
local RAIL_TIME_SLOT = 40
-- Item 3 (Dec 28 2026): the class icon column between the status glyph and
-- the name — 16px icon + a 4px Carbon gap, always reserved so the names of
-- rows with and without a class share one left edge (the glyph column is
-- reserved the same way). The icon itself only ever draws for a known class.
local RAIL_CLASS_SIZE = 16
local RAIL_CLASS_GAP = 4
local RAIL_CLASS_COLUMN = RAIL_CLASS_SIZE + RAIL_CLASS_GAP

-- The unread pill: 16px tall, wider for a two- or three-character count.
function Win.BadgePillWidth(text)
  local width = M.BADGE_WIDTH
  if type(text) == "string" and #text > 1 then
    width = width + (#text - 1) * 6
  end
  return width
end

local function paintRailRow(row)
  if type(row) ~= "table" then
    return
  end
  local selected = row._selected == true
  local hovered = row._hover == true
  local unread = (tonumber(row._unreadCount) or 0) > 0
  local fillTok, fillAlpha = "panel", 0
  if selected then
    fillTok, fillAlpha = "rowSelected", 1
  elseif hovered then
    fillTok, fillAlpha = "rowHover", 1
  elseif unread then
    fillTok, fillAlpha = "whisperRose", 0.08
  end
  local fr, fg, fb = T.R(fillTok)
  call(row, "SetBackdropColor", fr, fg, fb, fillAlpha)
  if type(row._bar) == "table" then
    if selected then
      local gr, gg, gb = T.R("goldDim")
      call(row._bar, "SetColorTexture", gr, gg, gb, 1)
      call(row._bar, "Show")
    elseif unread then
      local rr, rg, rb = T.R("whisperRose")
      call(row._bar, "SetColorTexture", rr, rg, rb, 1)
      call(row._bar, "Show")
    else
      call(row._bar, "Hide")
    end
  end
end

local function buildRow(parent, index, rowWidth)
  local row = T.Fill(parent, "panel", { kind = "Button", alpha = 0 })
  if type(row) ~= "table" then
    return nil
  end
  call(row, "SetSize", rowWidth, M.ROW_HEIGHT)
  call(row, "SetPoint", "TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * M.ROW_PITCH)
  call(row, "EnableMouse", true)
  -- The state bar: 2px at the row's left edge (goldDim selected, rose unread).
  local bar = T.Swatch(row, "goldDim", 2, M.ROW_HEIGHT)
  if type(bar) == "table" then
    call(bar, "SetPoint", "TOPLEFT", row, "TOPLEFT", 0, 0)
    call(bar, "Hide")
  end
  -- The split: one cardLine @0.35 hairline along the row's foot.
  local split = rule(row, "cardLine", 0.35)
  if type(split) == "table" then
    call(split, "SetPoint", "BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    call(split, "SetPoint", "BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
  end
  local glyph = T.Text(row, "small", "textSecondary", "")
  if type(glyph) == "table" then
    sizeText(glyph, M.LABEL_SIZE)
    call(glyph, "SetPoint", "TOPLEFT", row, "TOPLEFT", M.ROW_PAD_X, -M.ROW_PAD_Y)
    call(glyph, "SetJustifyH", "LEFT")
  end
  -- W-10: the needsResolution marker — a quiet 11px "?" at the row's
  -- bottom-left (under the status glyph, clear of the class icon and the
  -- name/preview column), painted in the textSecondary token. Hidden unless
  -- the entry is a quarantine / unresolved thread.
  local unresolved = T.Text(row, "small", "textSecondary", "")
  if type(unresolved) == "table" then
    sizeText(unresolved, M.LABEL_SIZE)
    call(unresolved, "SetPoint", "BOTTOMLEFT", row, "BOTTOMLEFT", M.ROW_PAD_X, M.ROW_PAD_Y)
    call(unresolved, "SetJustifyH", "LEFT")
    call(unresolved, "Hide")
  end
  -- Item 3 (Dec 28 2026): the contact's class icon beside the name — the
  -- client's own class sheet at CLASS_ICON_TCOORDS[classTag] (T.ClassIcon),
  -- 16px, in the class column between the status glyph and the name. No class
  -- known (a Battle.net thread, a record from before classes were kept):
  -- PaintRail hides it — no placeholder, no guessed class.
  local classIcon = nil
  if type(row.CreateTexture) == "function" then
    local okI, tex = pcall(row.CreateTexture, row, nil, "ARTWORK")
    if okI and type(tex) == "table" then
      classIcon = tex
      call(classIcon, "SetSize", RAIL_CLASS_SIZE, RAIL_CLASS_SIZE)
      call(classIcon, "SetPoint", "TOPLEFT", row, "TOPLEFT",
        M.ROW_PAD_X + RAIL_GLYPH_COLUMN, -M.ROW_PAD_Y)
      call(classIcon, "Hide")
    end
  end
  local name = T.Text(row, "body", "textPrimary", "")
  if type(name) == "table" then
    sizeText(name, M.BODY_SIZE)
    call(name, "SetPoint", "TOPLEFT", row, "TOPLEFT",
      M.ROW_PAD_X + RAIL_GLYPH_COLUMN + RAIL_CLASS_COLUMN, -M.ROW_PAD_Y)
    call(name, "SetJustifyH", "LEFT")
    call(name, "SetWordWrap", false)
    call(name, "SetWidth", math.max(20,
      rowWidth - M.ROW_PAD_X * 2 - RAIL_GLYPH_COLUMN - RAIL_CLASS_COLUMN - RAIL_TIME_SLOT))
  end
  -- W-02: the rail's meta words (preview, clock, the PIN label) are text, not
  -- accent trim — textSecondary clears 4.5:1 in every row state (rest 6.32,
  -- hover 5.93, selected 5.74, unread wash 5.66); goldDim stays the selected
  -- bar and whisperRose the unread bar / wash / count pill.
  local stamp = T.Text(row, "small", "textSecondary", "")
  if type(stamp) == "table" then
    sizeText(stamp, M.LABEL_SIZE)
    call(stamp, "SetPoint", "TOPRIGHT", row, "TOPRIGHT", -M.ROW_PAD_X, -M.ROW_PAD_Y)
    call(stamp, "SetJustifyH", "RIGHT")
  end
  local preview = T.Text(row, "small", "textSecondary", "")
  if type(preview) == "table" then
    sizeText(preview, M.LABEL_SIZE)
    -- Same left x as the name, by construction: it hangs off the name's
    -- BOTTOMLEFT, never off the row's own edge (the P1b mismatched indent).
    call(preview, "SetPoint", "TOPLEFT", name, "BOTTOMLEFT", 0, -M.ROW_LINE_GAP)
    call(preview, "SetJustifyH", "LEFT")
    call(preview, "SetWordWrap", false)
    call(preview, "SetWidth", math.max(20,
      rowWidth - M.ROW_PAD_X * 2 - RAIL_GLYPH_COLUMN - RAIL_CLASS_COLUMN))
  end
  local pin = T.Text(row, "small", "textSecondary", "")
  if type(pin) == "table" then
    sizeText(pin, M.LABEL_SIZE)
    call(pin, "SetPoint", "TOPRIGHT", row, "TOPRIGHT", -(M.ROW_PAD_X + RAIL_TIME_SLOT), -M.ROW_PAD_Y)
    call(pin, "SetJustifyH", "RIGHT")
  end
  local badge = T.Fill(row, "whisperRose", { kind = "Frame" })
  local badgeText = nil
  if type(badge) == "table" then
    call(badge, "SetSize", M.BADGE_WIDTH, M.BADGE_HEIGHT)
    call(badge, "SetPoint", "BOTTOMRIGHT", row, "BOTTOMRIGHT", -M.ROW_PAD_X, M.ROW_PAD_Y)
    badgeText = T.Text(badge, "small", "panelDeep", "")
    if type(badgeText) == "table" then
      sizeText(badgeText, M.LABEL_SIZE)
      call(badgeText, "SetPoint", "CENTER", badge, "CENTER", 0, 0)
      call(badgeText, "SetJustifyH", "CENTER")
    end
    call(badge, "Hide")
  end
  call(row, "SetScript", "OnClick", function(self)
    if type(self._key) == "string" then
      Win.Select(self._key)
    end
  end)
  call(row, "SetScript", "OnEnter", function(self)
    self._hover = true
    paintRailRow(self)
  end)
  call(row, "SetScript", "OnLeave", function(self)
    self._hover = false
    paintRailRow(self)
  end)
  row._glyph = glyph
  row._unresolved = unresolved
  row._classIcon = classIcon
  row._name = name
  row._time = stamp
  row._preview = preview
  row._badge = badge
  row._badgeText = badgeText
  row._pin = pin
  row._bar = bar
  row._split = split
  row._selected = false
  row._hover = false
  row._unreadCount = 0
  paintRailRow(row)
  return row
end

-- ── Composer chrome (Card B) ────────────────────────────────────────────────
-- The Send button and the "Enter to send" placeholder both follow what the
-- composer holds: Send is idle (#181615, muted label) while the box is blank
-- and ready (bubbleOut + whisperRose @0.65) as soon as it holds a non-blank
-- line; the placeholder shows only while the box is empty.
local function composerHasText()
  local edit = W.composer
  if type(edit) ~= "table" then
    return false
  end
  local ok, value = call(edit, "GetText")
  local text = (ok and type(value) == "string") and value or ""
  return string.match(text, "^%s*(.-)%s*$") ~= ""
end

-- ── Composer growth (live defect on 691d4fe, Dec 27 2026) ────────────────────
-- The box is multi-line by design (Shift-Enter newlines, wrapped text), but the
-- shell gave it a fixed one-line home: CalculateLayout read COMPOSER_HEIGHT as
-- a constant, so a long message painted its lines below the panel. The box now
-- grows with its content — wrapped lines and newlines — up to
-- COMPOSER_MAX_LINES visible lines, the transcript well giving up the room
-- through the same composerHeight seam; past the cap the height stays and the
-- client's own multi-line EditBox scrolls its text to keep the caret line in
-- view. An emptied box (send / clear) is one line again and the well is whole.
local function composerTextOf(edit)
  if type(edit) ~= "table" then
    return ""
  end
  local ok, value = call(edit, "GetText")
  return (ok and type(value) == "string") and value or ""
end

-- The box's inner text width at this layout: the box spans the footer between
-- the left padding and Send and carries the EditBox's own text insets.
local function composerInnerWidth(layout)
  local contentWidth = tonumber(layout and layout.contentWidth) or 0
  local boxWidth = contentWidth - M.COMPOSER_PAD_X
    - (M.SEND_RIGHT_INSET + M.SEND_BUTTON_WIDTH + M.SEND_BUTTON_GAP)
  local inner = boxWidth - 2 * T.size.editInset
  if inner < 1 then inner = 1 end
  return inner
end

-- When the client gives no measurement (a FontString without GetStringHeight):
-- count glyphs per line at COMPOSER_FALLBACK_CHAR, wider than the box font's
-- average advance, so the estimate over-counts rather than under-counts.
local function composerLinesFallback(text, innerWidth)
  local capacity = math.max(1, math.floor(innerWidth / M.COMPOSER_FALLBACK_CHAR))
  local lines = 0
  for para in string.gmatch(text .. "\n", "(.-)\n") do
    lines = lines + math.max(1, math.ceil(#para / capacity))
  end
  if lines < 1 then lines = 1 end
  return lines
end

-- How many wrapped lines the composer's text needs in a box innerWidth wide:
-- measured with the box's own font on the hidden measure FontString, at
-- COMPOSER_MEASURE_SLACK narrower than the box so a boundary line errs toward
-- one more line, never one fewer (an under-count would paint below the frame).
function Win.ComposerLineCount(text, innerWidth)
  text = type(text) == "string" and text or ""
  local width = tonumber(innerWidth) or 0
  if text == "" then
    return 1
  end
  if width <= 0 then
    return composerLinesFallback(text, 0)
  end
  local measure = W.composerMeasure
  if type(measure) == "table" then
    call(measure, "SetWordWrap", true)
    call(measure, "SetWidth", math.max(1, width - M.COMPOSER_MEASURE_SLACK))
    setText(measure, "Ag")
    local okUnit, unit = call(measure, "GetStringHeight")
    setText(measure, text)
    local okHeight, height = call(measure, "GetStringHeight")
    if okUnit and okHeight and type(unit) == "number" and unit > 0
      and type(height) == "number" and height > 0 then
      local lines = math.ceil(height / unit - 1e-6)
      if lines < 1 then lines = 1 end
      return lines
    end
  end
  return composerLinesFallback(text, width)
end

-- Re-measure the composer at the current layout width; when the visible line
-- count changes, the shell relayouts and the transcript re-pins its bottom
-- (its well just changed height). Called on every composer text change and
-- after the box is emptied by a send or an insert.
local function updateComposerGrowth(edit)
  if type(W.frame) ~= "table" or type(W.layout) ~= "table" then
    return
  end
  local lines = Win.ComposerVisibleLines(
    Win.ComposerLineCount(composerTextOf(edit or W.composer), composerInnerWidth(W.layout)))
  if lines == (W.composerLines or 1) then
    return
  end
  W.composerLines = lines
  Win.Relayout()
  Win.PaintTranscript()
end

local function refreshComposerChrome()
  local filled = composerHasText()
  local ph = W.composerPlaceholder
  if type(ph) == "table" then
    if filled then
      call(ph, "Hide")
    else
      call(ph, "Show")
    end
  end
  local send = W.sendBtn
  if type(send) == "table" then
    send._active = filled
    paintHeaderButton(send)
  end
  return filled
end

-- The rail's "Search chats" placeholder shows only while its box is empty.
local function refreshSearchPlaceholder()
  local ph = W.searchPlaceholder
  if type(ph) ~= "table" then
    return
  end
  local box = W.searchBox
  local text = ""
  if type(box) == "table" then
    local ok, value = call(box, "GetText")
    text = (ok and type(value) == "string") and value or ""
  end
  if text == "" then
    call(ph, "Show")
  else
    call(ph, "Hide")
  end
end

local function onComposerTextChanged(edit)
  refreshComposerChrome()
  -- The box follows its content: grow to the cap (or shrink back on a clear)
  -- before anything else can look at the layout.
  updateComposerGrowth(edit)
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
      -- The restored text is what the box will show: size the box to it.
      updateComposerGrowth(edit)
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

local function ensureFrame()
  if type(W.frame) == "table" then
    return W.frame
  end
  local parent = rawget(_G, "UIParent")
  -- The frame keeps the pack's own field (windowBg, the deep wood) with the
  -- quiet 1px cardLine edge — the old hairline edge was one of the gold
  -- wireframes the polish pass takes off (tonal elevation, not borders).
  local f = T.Fill(parent, "windowBg", { name = "MightiePackWhispers", kind = "Frame", edge = "cardLine" })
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
    -- A resize re-wraps every bubble: mark dirty and let the next frame's
    -- OnUpdate paint (never rebuild inside OnSizeChanged).
    Win.RequestRefresh("window")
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

  -- ── Shell (Card B) ────────────────────────────────────────────────────────
  -- Header 32px on `panel`, the title 13px at 12px, the buttons 24px tall and
  -- 4px apart, right to left: the close x, the tick (Read) immediately before
  -- it, then Del, Pin and the quiet-primary + New. One cardLine hairline
  -- under the header (header/body).
  local header = T.Fill(f, "panel", { kind = "Frame" })
  W.header = header
  if type(header) == "table" then
    W.title = T.Text(header, "heading", "accent", "Whispers")
    if type(W.title) == "table" then
      sizeText(W.title, M.HEADER_TITLE_SIZE)
      call(W.title, "SetPoint", "LEFT", header, "LEFT", M.HEADER_PAD_X, 0)
      call(W.title, "SetJustifyH", "LEFT")
    end
    local headerRight = -M.HEADER_PAD_X
    -- 24px buttons in a 32px header: centred vertically (4px of air above
    -- and below).
    local headerInsetY = -math.floor((M.TOP_BAR_HEIGHT - M.HEADER_BUTTON_HEIGHT) / 2)
    local function placeButton(btn, btnWidth)
      if type(btn) ~= "table" then
        return
      end
      call(btn, "SetPoint", "TOPRIGHT", header, "TOPRIGHT", headerRight, headerInsetY)
      headerRight = headerRight - btnWidth - M.HEADER_BUTTON_GAP
    end
    W.closeBtn = headerButton(header, "x", M.BUTTON_CLOSE_WIDTH, BUTTON_FACES.danger,
      function() Win.Hide() end)
    placeButton(W.closeBtn, M.BUTTON_CLOSE_WIDTH)
    W.readBtn = headerButton(header, "Read", M.BUTTON_READ_WIDTH, BUTTON_FACES.ghost,
      function() Win.MarkReadActive() end)
    placeButton(W.readBtn, M.BUTTON_READ_WIDTH)
    W.deleteBtn = headerButton(header, "Del", M.BUTTON_DEL_WIDTH, BUTTON_FACES.danger,
      function() Win.ConfirmDeleteActive() end)
    placeButton(W.deleteBtn, M.BUTTON_DEL_WIDTH)
    W.pinBtn = headerButton(header, "Pin", M.BUTTON_PIN_WIDTH, BUTTON_FACES.pin,
      function() Win.TogglePin() end)
    placeButton(W.pinBtn, M.BUTTON_PIN_WIDTH)
    W.newBtn = headerButton(header, "+ New", M.BUTTON_NEW_WIDTH, BUTTON_FACES.new,
      function() Win.ToggleNewTarget() end)
    placeButton(W.newBtn, M.BUTTON_NEW_WIDTH)
    local headerRule = rule(header, "cardLine", 1)
    W.headerRule = headerRule
    if type(headerRule) == "table" then
      call(headerRule, "SetPoint", "BOTTOMLEFT", header, "BOTTOMLEFT", 0, 0)
      call(headerRule, "SetPoint", "BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 0)
    end
  end

  -- Contacts rail: on `panel` — the frame's own tone, so the rail reads as the
  -- window's furniture beside the deep transcript well. The search field is a
  -- recessed panelDeep box with a cardLine border that turns rose on focus;
  -- the placeholder is our own FontString (text-only search: the client's
  -- UI-Searchbox-Icon was NOT probed from the build seat, so nothing depends
  -- on it).
  local contacts = T.Fill(f, "panel", { kind = "Frame" })
  W.contactsPane = contacts
  if type(contacts) == "table" then
    local searchBg = T.Panel(contacts, { bg = "panelDeep", edge = "cardLine" })
    W.searchBg = searchBg
    W.searchPlaceholder = T.Text(searchBg, "small", "textMeta", "Search chats")
    if type(W.searchPlaceholder) == "table" then
      sizeText(W.searchPlaceholder, M.LABEL_SIZE)
      call(W.searchPlaceholder, "SetPoint", "LEFT", searchBg, "LEFT", T.size.editInset, 0)
      call(W.searchPlaceholder, "SetJustifyH", "LEFT")
    end
    local search = T.EditBox(contacts, {
      name = "MightiePackWhispersSearch",
      onEscape = function() Win.ClearSearch() end,
    })
    W.searchBox = search
    if type(search) == "table" then
      call(search, "SetMultiLine", false)
      call(search, "SetMaxBytes", 120)
      call(search, "SetTextInsets", T.size.editInset, T.size.editInset, T.size.editInset, T.size.editInset)
      if type(searchBg) == "table" then
        call(search, "SetAllPoints", searchBg)
      end
      call(search, "SetScript", "OnEditFocusGained", function()
        if type(searchBg) == "table" then
          local er, eg, eb = T.R("whisperRose")
          call(searchBg, "SetBackdropBorderColor", er, eg, eb, 0.65)
        end
      end)
      call(search, "SetScript", "OnEditFocusLost", function()
        if type(searchBg) == "table" then
          local er, eg, eb = T.R("cardLine")
          call(searchBg, "SetBackdropBorderColor", er, eg, eb, 1)
        end
      end)
      call(search, "SetScript", "OnTextChanged", function(self)
        refreshSearchPlaceholder()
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

  -- The divider handle between the rail and the well: an invisible 8px grab
  -- strip with the 1px cardLine hairline down its middle (rail/pane).
  local divider = T.Fill(f, "panel", { kind = "Button", alpha = 0 })
  W.divider = divider
  if type(divider) == "table" then
    call(divider, "EnableMouse", true)
    W.dividerLine = rule(divider, "cardLine", 1, 1)
    if type(W.dividerLine) == "table" then
      call(W.dividerLine, "SetWidth", 1)
      call(W.dividerLine, "SetPoint", "TOP", divider, "TOP", 0, 0)
      call(W.dividerLine, "SetPoint", "BOTTOM", divider, "BOTTOM", 0, 0)
    end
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

  -- The transcript pane: the deep well (panelDeep) — a scrolling column of chat
  -- bubbles (Jeremy's ruling, option B). T.ScrollList owns the wheel and the
  -- cue; the rows are pooled frames laid out by Win.PaintTranscript.
  W.transcriptPane = T.Fill(f, "panelDeep", { kind = "Frame" })
  local transcriptList = T.ScrollList(W.transcriptPane, { step = M.TRANSCRIPT_SCROLL_STEP })
  W.transcriptList = transcriptList
  W.transcriptRows = {}
  if type(transcriptList) == "table" and type(transcriptList.frame) == "table" then
    call(transcriptList.frame, "SetClipsChildren", true)
  end
  -- W-04: the empty state. Its own host frame above the pooled rows (which
  -- ride list.frame + 2 / + 3, see NEW_TARGET_LEVEL_CLEARANCE), centred in the
  -- well while nothing is painted.
  local emptyHost = T.NewFrame("Frame", nil, W.transcriptPane)
  W.emptyHost = emptyHost
  if type(emptyHost) == "table" then
    W.emptyState = T.Text(emptyHost, "small", "textMeta", Win.EMPTY_TRANSCRIPT_TEXT)
    if type(W.emptyState) == "table" then
      sizeText(W.emptyState, M.LABEL_SIZE)
      call(W.emptyState, "SetPoint", "CENTER", emptyHost, "CENTER", 0, 0)
      call(W.emptyState, "SetJustifyH", "CENTER")
      call(W.emptyState, "SetWordWrap", true)
      call(W.emptyState, "Hide")
    end
  end

  -- Composer footer: a band of `panel` with a cardLine hairline along its top
  -- (well/composer), padding 8×12. The box is 32px on panelDeep with a
  -- cardLine border (rose on focus) and its own "Enter to send" placeholder;
  -- Send is the same 32px tall and 56 wide.
  local footer = T.Fill(f, "panel", { kind = "Frame" })
  W.composerFooter = footer
  local footerRule = rule(footer, "cardLine", 1, 1)
  W.composerRule = footerRule
  if type(footerRule) == "table" then
    call(footerRule, "SetPoint", "TOPLEFT", footer, "TOPLEFT", 0, 0)
    call(footerRule, "SetPoint", "TOPRIGHT", footer, "TOPRIGHT", 0, 0)
  end
  local composerBg = T.Panel(footer, { bg = "panelDeep", edge = "cardLine" })
  W.composerBg = composerBg
  if type(composerBg) == "table" then
    W.composerPlaceholder = T.Text(composerBg, "small", "textMeta", "Enter to send")
    if type(W.composerPlaceholder) == "table" then
      sizeText(W.composerPlaceholder, M.LABEL_SIZE)
      -- The same inset the EditBox's own text carries, so the placeholder and
      -- the first typed character sit on one x.
      call(W.composerPlaceholder, "SetPoint", "LEFT", composerBg, "LEFT", T.size.editInset, 0)
      call(W.composerPlaceholder, "SetJustifyH", "LEFT")
    end
  end
  local composer = T.EditBox(footer, {
    name = "MightiePackWhispersComposer",
    onEscape = function() end,
  })
  W.composer = composer
  if type(composer) == "table" then
    call(composer, "SetMaxBytes", TextLimits.LONG_INPUT_MAX_BYTES)
    call(composer, "SetScript", "OnTextChanged", onComposerTextChanged)
    call(composer, "SetScript", "OnEnterPressed", onComposerEnter)
    if type(composerBg) == "table" then
      call(composer, "SetAllPoints", composerBg)
    end
    call(composer, "SetScript", "OnEditFocusGained", function()
      if type(composerBg) == "table" then
        local er, eg, eb = T.R("whisperRose")
        call(composerBg, "SetBackdropBorderColor", er, eg, eb, 0.65)
      end
    end)
    call(composer, "SetScript", "OnEditFocusLost", function()
      if type(composerBg) == "table" then
        local er, eg, eb = T.R("cardLine")
        call(composerBg, "SetBackdropBorderColor", er, eg, eb, 1)
      end
    end)
  end
  -- The composer's measure: a hidden FontString carrying the box's own font
  -- (the font the kit gave the EditBox when the client reports one, else the
  -- kit's edit font). Win.ComposerLineCount asks it for the wrapped height of
  -- the box's text — the client's own text metrics, never a fixed guess.
  local measure = T.Label(footer, "small", "")
  W.composerMeasure = measure
  if type(measure) == "table" then
    call(measure, "Hide")
    call(measure, "SetWordWrap", true)
    local applied = false
    if type(composer) == "table" and type(composer.GetFont) == "function" then
      local okFont, path, size, flags = pcall(composer.GetFont, composer)
      if okFont and type(path) == "string" and type(size) == "number" then
        applied = call(measure, "SetFont", path, size, flags or "")
      end
    end
    if not applied then
      sizeText(measure, T.size.editFont)
    end
  end
  W.sendBtn = headerButton(footer, "Send", M.SEND_BUTTON_WIDTH, BUTTON_FACES.send,
    function() Win.SendComposer() end, M.COMPOSER_EDIT_HEIGHT)

  -- W-01: the send-status line under the composer. It sits in the footer's
  -- own bottom band (the footer grows by STATUS_LINE_HEIGHT while it shows —
  -- See Win.CalculateLayout / Win.Relayout) and reads in textPrimary: the
  -- availability refusal is a sentence, and dangerMuted on `panel` measures
  -- 4.36:1, under the word floor, so the red is not carried into the word.
  W.sendStatusLine = T.Text(footer, "small", "textPrimary", "")
  if type(W.sendStatusLine) == "table" then
    sizeText(W.sendStatusLine, M.LABEL_SIZE)
    call(W.sendStatusLine, "SetPoint", "BOTTOMLEFT", footer, "BOTTOMLEFT",
      M.COMPOSER_PAD_X, M.COMPOSER_PAD_Y)
    call(W.sendStatusLine, "SetJustifyH", "LEFT")
    call(W.sendStatusLine, "SetWordWrap", false)
    call(W.sendStatusLine, "Hide")
  end

  -- Resize grip (OnTheGrind's shape; polish #2, Item 2): a GHOST affordance.
  -- The bare square outline read as a bug, so the grip is now only its corner
  -- glyph — three diagonal ticks in the module's own whisper-grip mask —
  -- hidden at rest and revealed on hover. The hit box stays GRIP_SIZE square
  -- at the frame's bottom-right (SEND_RIGHT_INSET keeps Send clear of it);
  -- drag sizes the frame; the release settles it and saves the geometry to
  -- MightiePackWhisperCharDB.window.
  local grip = T.Fill(f, "panel", { kind = "Button", alpha = 0 })
  W.grip = grip
  if type(grip) == "table" then
    call(grip, "EnableMouse", true)
    local glyph = nil
    local glyphPath = T.WhispersMediaPath(T.whispersMedia.grip)
    if type(glyphPath) == "string" and type(grip.CreateTexture) == "function" then
      local ok, tex = pcall(grip.CreateTexture, grip, nil, "ARTWORK")
      if ok and type(tex) == "table" then
        call(tex, "SetTexture", glyphPath)
        call(tex, "SetAllPoints", grip)
        call(tex, "SetDrawLayer", "ARTWORK", 0)
        call(tex, "SetBlendMode", "BLEND")
        local gr, gg, gb, ga = T.R("textMeta")
        call(tex, "SetVertexColor", gr, gg, gb, ga)
        call(tex, "Hide")
        glyph = tex
      end
    end
    W.gripGlyph = glyph
    call(grip, "SetScript", "OnEnter", function()
      if type(W.gripGlyph) == "table" then
        call(W.gripGlyph, "Show")
      end
    end)
    call(grip, "SetScript", "OnLeave", function()
      if type(W.gripGlyph) == "table" then
        call(W.gripGlyph, "Hide")
      end
    end)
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
    W.newTargetHint = T.Text(targetBg, "small", "textMeta", "Name or BattleTag")
    if type(W.newTargetHint) == "table" then
      sizeText(W.newTargetHint, M.LABEL_SIZE)
      call(W.newTargetHint, "SetPoint", "LEFT", targetBg, "LEFT", M.ROW_PAD_X, 0)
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
  -- The rail filter's query (Win.SetSearch): empty = the full rail.
  W._search = type(W._search) == "string" and W._search or ""
  W._searchBusy = false
  refreshComposerChrome()
  refreshSearchPlaceholder()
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

-- The "+ New" strip must draw ABOVE the transcript. It is a shallow child of
-- the window frame, while the transcript lives deeper in the tree (pane →
-- scroll frame → scroll child → pooled bubble row → bubble), so by the
-- client's default child-level rule every pooled bubble row paints over the
-- strip — the live "recipient box renders behind the transcript" defect on
-- 7e1b7b6. The scroll cue rides list.frame + 5 and a pooled bubble row rides
-- list.frame + 2 (its bubble + 3), so lifting the strip to list.frame + 8
-- clears the whole subtree; the entry is a sibling on the window frame, so it
-- is lifted alongside (one level above the strip). Run on every layout, so a
-- relayout or a resize keeps the order.
local NEW_TARGET_LEVEL_CLEARANCE = 8

local function raiseNewTargetAboveTranscript()
  local bg = W.newTargetBg
  if type(bg) ~= "table" then
    return
  end
  local list = W.transcriptList
  local listFrame = (type(list) == "table" and type(list.frame) == "table") and list.frame or nil
  if listFrame == nil then
    return
  end
  local ok, listLevel = call(listFrame, "GetFrameLevel")
  if not ok or type(listLevel) ~= "number" then
    return
  end
  local stripLevel = listLevel + NEW_TARGET_LEVEL_CLEARANCE
  call(bg, "SetFrameLevel", stripLevel)
  if type(W.newTargetEntry) == "table" then
    call(W.newTargetEntry, "SetFrameLevel", stripLevel + 1)
  end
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
  -- The composer's visible line count rides the CalculateLayout seam (state.
  -- composerLines), never the saved state: only a copy of the two fields the
  -- layout reads goes in.
  local layoutState = {
    contactsCollapsed = state.contactsCollapsed,
    contactsWidth = state.contactsWidth,
    composerLines = W.composerLines or 1,
    -- W-01: the footer carries the status band while the active conversation
    -- has a refused-send record to show.
    sendStatus = Win.SendStatus(Win.ActiveKey()) ~= nil,
  }
  local layout = Win.CalculateLayout(layoutState, width, height, state.contactsWidth)
  -- A resize changes how the composer's text wraps: re-measure at the laid-out
  -- width and redo the split when the visible line count changed. (The box
  -- width does not depend on the composer height, so one extra pass settles it.)
  local lines = Win.ComposerVisibleLines(Win.ComposerLineCount(
    composerTextOf(W.composer), composerInnerWidth(layout)))
  if lines ~= layoutState.composerLines then
    W.composerLines = lines
    layoutState.composerLines = lines
    layout = Win.CalculateLayout(layoutState, width, height, state.contactsWidth)
  end
  W.layout = layout

  -- Header: the full width, 32px, on the frame's top edge.
  if type(W.header) == "table" then
    call(W.header, "ClearAllPoints")
    call(W.header, "SetPoint", "TOPLEFT", f, "TOPLEFT", 0, 0)
    call(W.header, "SetPoint", "TOPRIGHT", f, "TOPRIGHT", 0, 0)
    call(W.header, "SetHeight", M.TOP_BAR_HEIGHT)
  end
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
  local transcriptList = W.transcriptList
  if type(transcriptList) == "table" and type(transcriptList.frame) == "table" then
    call(transcriptList.frame, "ClearAllPoints")
    call(transcriptList.frame, "SetPoint", "TOPLEFT", pane, "TOPLEFT", 0, 0)
    call(transcriptList.frame, "SetSize", layout.contentWidth, layout.threadHeight)
  end
  -- W-04: the empty state covers the same well, above every pooled row.
  if type(W.emptyHost) == "table" then
    call(W.emptyHost, "ClearAllPoints")
    call(W.emptyHost, "SetPoint", "TOPLEFT", pane, "TOPLEFT", 0, 0)
    call(W.emptyHost, "SetSize", layout.contentWidth, layout.threadHeight)
    if type(transcriptList) == "table" and type(transcriptList.frame) == "table" then
      local okL, listLevel = call(transcriptList.frame, "GetFrameLevel")
      if okL and type(listLevel) == "number" then
        -- Pooled rows ride list.frame + 2 (the bubble + 3): +4 clears them.
        call(W.emptyHost, "SetFrameLevel", listLevel + 4)
      end
    end
    if type(W.emptyState) == "table" then
      call(W.emptyState, "SetWidth", math.max(40, layout.contentWidth - M.TRANSCRIPT_PAD * 2))
    end
  end
  -- Composer footer: the content column's bottom band (one line 48 tall, one
  -- COMPOSER_LINE_HEIGHT per extra visible line to the COMPOSER_MAX_LINES cap);
  -- the well stops one hairline above it. Inside: the box at 8x12 padding (32
  -- tall at one line, grown with the footer), and Send the box's own height,
  -- 56 wide, 4px clear of the grip — its top on the box's top at every size.
  local footer = W.composerFooter
  if type(footer) == "table" then
    call(footer, "ClearAllPoints")
    call(footer, "SetPoint", "BOTTOMLEFT", f, "BOTTOMLEFT", layout.contactsWidth + M.DIVIDER, 0)
    call(footer, "SetPoint", "BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    call(footer, "SetHeight", layout.composerHeight)
  end
  local composerBg = W.composerBg
  if type(composerBg) == "table" then
    call(composerBg, "ClearAllPoints")
    call(composerBg, "SetPoint", "TOPLEFT", footer, "TOPLEFT", M.COMPOSER_PAD_X, -M.COMPOSER_PAD_Y)
    call(composerBg, "SetPoint", "TOPRIGHT", footer, "TOPRIGHT",
      -(M.SEND_RIGHT_INSET + M.SEND_BUTTON_WIDTH + M.SEND_BUTTON_GAP), -M.COMPOSER_PAD_Y)
    call(composerBg, "SetHeight", layout.composerEditHeight)
  end
  if type(W.sendBtn) == "table" then
    call(W.sendBtn, "ClearAllPoints")
    call(W.sendBtn, "SetPoint", "TOPRIGHT", footer, "TOPRIGHT", -M.SEND_RIGHT_INSET, -M.COMPOSER_PAD_Y)
    call(W.sendBtn, "SetSize", M.SEND_BUTTON_WIDTH, layout.composerEditHeight)
  end
  -- W-01: the status line runs the footer's width beside the box's margins.
  if type(W.sendStatusLine) == "table" then
    call(W.sendStatusLine, "SetWidth", math.max(40, layout.contentWidth - M.COMPOSER_PAD_X * 2
      - M.SEND_RIGHT_INSET - M.SEND_BUTTON_WIDTH - M.SEND_BUTTON_GAP))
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
  raiseNewTargetAboveTranscript()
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
  -- The row spans the rail (minus the scroll cue's gutter); its own padding is
  -- ROW_PAD_X by ROW_PAD_Y, and the state bar sits at its very left edge.
  local rowWidth = math.max(40, paneWidth - T.size.scrollCueGutter)
  local rt = W.rt
  local now = nowOf(rt)
  local activeKey = Win.ActiveKey()
  -- Rows are pooled on demand and follow the entry count: the rail must show
  -- every conversation the store holds (up to the maxConversations cap), so
  -- there is no first-N paint cap — the scroll range below covers them all.
  local count = #entries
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
          local tr, tg, tb, ta = T.R("textPrimary")
          call(row._name, "SetTextColor", tr, tg, tb, ta)
        end
      end
      setText(row._preview, entry.preview)
      -- Item 3: the class icon beside the name. T.ClassIcon answers the sheet
      -- and cell for a class the client's own table names; anything else
      -- (Battle.net, no class kept, a garbage token) answers nil and the icon
      -- stays hidden — no placeholder, never a guessed class.
      if type(row._classIcon) == "table" then
        local iconPath, iconLeft, iconRight, iconTop, iconBottom = T.ClassIcon(entry.classTag)
        if iconPath ~= nil then
          -- The sheet is the client's own coloured art: no tint, just the cell.
          call(row._classIcon, "SetTexture", iconPath)
          call(row._classIcon, "SetTexCoord", iconLeft, iconRight, iconTop, iconBottom)
          call(row._classIcon, "Show")
        else
          call(row._classIcon, "Hide")
        end
      end
      setText(row._time, Win.RelativeTime(entry.lastActivityAt, now))
      local glyphText = Win.GlyphText(entry.status)
      setText(row._glyph, glyphText or "")
      -- W-10: the quarantine / unresolved marker shows only on a
      -- needsResolution thread (a pooled row clears it otherwise).
      if type(row._unresolved) == "table" then
        if entry.needsResolution == true then
          setText(row._unresolved, Win.UNRESOLVED_MARKER)
          call(row._unresolved, "Show")
        else
          setText(row._unresolved, "")
          call(row._unresolved, "Hide")
        end
      end
      setText(row._pin, entry.pinned and "PIN" or "")
      local badgeText = Win.BadgeText(entry.unread)
      local pillWidth = 0
      if type(row._badge) == "table" then
        if badgeText ~= nil then
          setText(row._badgeText, badgeText)
          pillWidth = Win.BadgePillWidth(badgeText)
          call(row._badge, "SetSize", pillWidth, M.BADGE_HEIGHT)
          call(row._badge, "Show")
        else
          call(row._badge, "Hide")
        end
      end
      -- The preview is one truncated line that clears the count pill.
      if type(row._preview) == "table" then
        local clear = pillWidth > 0 and (pillWidth + T.space.xs) or 0
        call(row._preview, "SetWidth", math.max(20,
          rowWidth - M.ROW_PAD_X * 2 - RAIL_GLYPH_COLUMN - RAIL_CLASS_COLUMN - clear))
      end
      row._unreadCount = tonumber(entry.unread) or 0
      row._selected = activeKey ~= nil and entry.key == activeKey
      paintRailRow(row)
    end
  end
  for index = count + 1, #(W.railRows or {}) do
    local row = W.railRows[index]
    if type(row) == "table" then
      row._key = nil
      row._selected = false
      row._unreadCount = 0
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

-- ── Transcript painting (§13 bubbles) ───────────────────────────────────────
local function stringWidthOf(fs, fallbackText)
  if type(fs) ~= "table" then
    return 0
  end
  local ok, width = call(fs, "GetStringWidth")
  if ok and type(width) == "number" then
    return width
  end
  return #tostring(fallbackText or "") * 6
end

local function stringHeightOf(fs, fallback)
  if type(fs) == "table" then
    local ok, height = call(fs, "GetStringHeight")
    if ok and type(height) == "number" then
      return height
    end
  end
  return fallback or M.META_HEIGHT
end

-- ── The rounded bubble plate (Item 2, Dec 28 2026; borderless, polish #2) ────
-- Jeremy's look ruling: rounded corners are the look, the square bubbles go.
-- This client cannot set a corner radius on a frame, and a backdrop's own
-- edgeFile tiling mangles a corner ring (the LogTab card-edge lesson), so the
-- plate is drawn the pack's way — NINE textures sliced from one module media
-- mask (whisper-bubble.tga: a 24x24 solid rounded rect whose 8px corner thirds
-- carry the arcs), on ONE layer:
--
--   fill    the full rounded silhouette at inset 0, tinted the bubble's fill
--
-- POLISH #2 (Dec 28 2026): the 1px rim layer is GONE — the bubble is
-- borderless (the gate's §1: depth from tonal fills, zero per-bubble strokes).
-- The fill is the speaker's class colour washed over the dark base
-- (Theme.ClassWash), or the neutral base when the class is unknown; a failed
-- line wears the dangerMuted wash instead. No stroke anywhere on the bubble.
--
-- The geometry rides the frame's own anchors (corners on the frame, straights
-- and centre between them), so a resized bubble needs no relayout, and the
-- nine textures are built once per pooled row. Every colour is a T.pack token
-- read through T.R at the call site; the text sits on the frame's OVERLAY
-- layer, above the plate (ARTWORK sublevel 0).
local BUBBLE_SLICES = {
  -- texcoords: the art's thirds. (kind, left, right, top, bottom)
  { "tl", 0, 1 / 3, 0, 1 / 3 },
  { "tr", 2 / 3, 1, 0, 1 / 3 },
  { "bl", 0, 1 / 3, 2 / 3, 1 },
  { "br", 2 / 3, 1, 2 / 3, 1 },
  { "top", 1 / 3, 2 / 3, 0, 1 / 3 },
  { "bottom", 1 / 3, 2 / 3, 2 / 3, 1 },
  { "left", 0, 1 / 3, 1 / 3, 2 / 3 },
  { "right", 2 / 3, 1, 1 / 3, 2 / 3 },
  { "center", 1 / 3, 2 / 3, 1 / 3, 2 / 3 },
}
local BUBBLE_LAYERS = {
  { key = "fill", inset = 0, sub = 0 },
}

local function buildBubblePlate(host)
  if type(host) ~= "table" or type(host.CreateTexture) ~= "function" then
    return nil
  end
  local path = T.WhispersMediaPath(T.whispersMedia.bubble)
  if type(path) ~= "string" then
    return nil
  end
  local corner = M.BUBBLE_CORNER
  local plate = { corner = corner, fill = {} }
  for _, layer in ipairs(BUBBLE_LAYERS) do
    local inset = layer.inset
    local pieces = plate[layer.key]
    for _, slice in ipairs(BUBBLE_SLICES) do
      local ok, tex = pcall(host.CreateTexture, host, nil, "ARTWORK", nil, layer.sub)
      if not ok or type(tex) ~= "table" then
        return nil
      end
      call(tex, "SetTexture", path)
      call(tex, "SetTexCoord", slice[2], slice[3], slice[4], slice[5])
      call(tex, "SetSize", corner, corner)
      call(tex, "SetBlendMode", "BLEND")
      call(tex, "SetDrawLayer", "ARTWORK", layer.sub)
      pieces[slice[1]] = tex
    end
    local tl, tr, bl, br = pieces.tl, pieces.tr, pieces.bl, pieces.br
    call(tl, "SetPoint", "TOPLEFT", host, "TOPLEFT", inset, -inset)
    call(tr, "SetPoint", "TOPRIGHT", host, "TOPRIGHT", -inset, -inset)
    call(bl, "SetPoint", "BOTTOMLEFT", host, "BOTTOMLEFT", inset, inset)
    call(br, "SetPoint", "BOTTOMRIGHT", host, "BOTTOMRIGHT", -inset, inset)
    call(pieces.top, "SetPoint", "TOPLEFT", tl, "TOPRIGHT", 0, 0)
    call(pieces.top, "SetPoint", "BOTTOMRIGHT", tr, "BOTTOMLEFT", 0, 0)
    call(pieces.bottom, "SetPoint", "BOTTOMLEFT", bl, "BOTTOMRIGHT", 0, 0)
    call(pieces.bottom, "SetPoint", "TOPRIGHT", br, "TOPLEFT", 0, 0)
    call(pieces.left, "SetPoint", "TOPLEFT", tl, "BOTTOMLEFT", 0, 0)
    call(pieces.left, "SetPoint", "BOTTOMRIGHT", bl, "TOPRIGHT", 0, 0)
    call(pieces.right, "SetPoint", "TOPRIGHT", tr, "BOTTOMRIGHT", 0, 0)
    call(pieces.right, "SetPoint", "BOTTOMLEFT", br, "TOPLEFT", 0, 0)
    call(pieces.center, "SetPoint", "TOPLEFT", tl, "BOTTOMRIGHT", 0, 0)
    call(pieces.center, "SetPoint", "BOTTOMRIGHT", br, "TOPLEFT", 0, 0)
  end
  return plate
end

-- Tint the plate's one layer with the bubble's fill colour (r, g, b at alpha 1).
local function paintBubblePlate(plate, fillR, fillG, fillB, fillA)
  if type(plate) ~= "table" then
    return
  end
  for _, layer in ipairs(BUBBLE_LAYERS) do
    local pieces = plate[layer.key] or {}
    for _, slice in ipairs(BUBBLE_SLICES) do
      local tex = pieces[slice[1]]
      if type(tex) == "table" then
        call(tex, "SetVertexColor", fillR, fillG, fillB, fillA)
      end
    end
  end
end

local function buildTranscriptRow(parent)
  local row = T.NewFrame("Frame", nil, parent)
  if type(row) ~= "table" then
    return nil
  end
  -- The Seen read line: 11px statusGreen, right-aligned under the answered
  -- outgoing bubble (Card B moved it below the bubble it marks).
  row._seen = T.Text(row, "small", "statusGreen", "")
  row._sender = T.Text(row, "small", "textPrimary", "")
  -- Polish #2 (Item 3): the group header's TIME dims — textMeta at 45%
  -- (T.pack.textTime). The sender name keeps full strength; the Seen line is
  -- untouched (statusGreen, below the bubble).
  row._time = T.Text(row, "small", "textTime", "")
  row._system = T.Text(row, "small", "textMeta", "")
  for _, key in ipairs({ "_seen", "_sender", "_time", "_system" }) do
    if type(row[key]) == "table" then
      sizeText(row[key], M.LABEL_SIZE)
    end
  end
  if type(row._system) == "table" then
    call(row._system, "SetJustifyH", "CENTER")
    call(row._system, "SetWordWrap", true)
  end
  -- The bubble plate (Item 2, Dec 28 2026; borderless, polish #2): a plain
  -- frame carrying the sliced rounded mask on one fill layer — tinted the
  -- speaker's class wash at paint time (Theme.ClassWash: incoming the sender's
  -- class at 0.20 over bubbleIn, outgoing the player's own class at 0.32 over
  -- bubbleOut; no class ⇒ the neutral base; failed ⇒ the dangerMuted wash),
  -- full silhouette, NO rim. The body is 12px textPrimary, on the frame's
  -- OVERLAY layer above the plate.
  local bubble = T.NewFrame("Frame", nil, row)
  row._bubble = bubble
  row._bubblePlate = type(bubble) == "table" and buildBubblePlate(bubble) or nil
  if type(bubble) == "table" then
    local fs = T.Text(bubble, "body", "textPrimary", "")
    row._text = fs
    if type(fs) == "table" then
      sizeText(fs, M.BODY_SIZE)
      call(fs, "SetWordWrap", true)
      call(fs, "SetJustifyH", "LEFT")
      call(fs, "SetJustifyV", "TOP")
      -- Live item/spell links in the bubble text (A10): click opens via
      -- SetItemRef, shift-click inserts into our own composer.
      call(fs, "SetHyperlinksEnabled", true)
      call(fs, "SetScript", "OnHyperlinkClick", Win.OnHyperlinkClick)
    end
  end
  local function onActionClick(button)
    local host = type(button) == "table" and button._row or nil
    if type(host) ~= "table" or host._messageId == nil then
      return
    end
    if button == host._retry then
      Win.RetryMessage(host._messageId)
    else
      Win.DiscardMessage(host._messageId)
    end
  end
  row._retry = T.Button(row, "Retry", { font = "small", onClick = onActionClick })
  row._discard = T.Button(row, "Discard", { font = "small", onClick = onActionClick })
  -- W-01 (Improvement #2): the "Not sent" caption beside the Retry / Discard
  -- actions, in textPrimary (14.24:1 on the panelDeep well) — the dangerMuted
  -- edge on the bubble is the decoration, the word is text.
  row._notSent = T.Text(row, "small", "textPrimary", "")
  if type(row._notSent) == "table" then
    sizeText(row._notSent, M.LABEL_SIZE)
    call(row._notSent, "SetJustifyH", "LEFT")
    call(row._notSent, "Hide")
  end
  if type(row._retry) == "table" then
    row._retry._row = row
    call(row._retry, "Hide")
  end
  if type(row._discard) == "table" then
    row._discard._row = row
    call(row._discard, "Hide")
  end
  for _, key in ipairs({ "_seen", "_sender", "_time", "_system" }) do
    if type(row[key]) == "table" then
      call(row[key], "Hide")
    end
  end
  if type(bubble) == "table" then
    call(bubble, "Hide")
  end
  return row
end

-- Lays one message out inside its pooled row and returns the row's height.
-- Card B (burst grouping): the sender + time line paints on a burst's FIRST
-- bubble only, 4px above it — incoming "Name (class colour) + Time", outgoing
-- "Time + You", right-aligned. The bubble is the next thing down; the Seen
-- read line sits 4px UNDER the last read outgoing bubble, right-aligned in
-- statusGreen. The §11.6 delivery actions stay under the bubble.
local function layoutBubbleRow(row, descriptor, columnWidth)
  local pad = M.TRANSCRIPT_PAD
  local outgoing = descriptor.direction == "out"
  local groupStart = descriptor.groupStart ~= false
  local y = 0

  if type(row._system) == "table" then
    call(row._system, "Hide")
  end

  -- Sender + time line (a burst's first bubble only).
  if groupStart then
    setText(row._sender, outgoing and "You" or (descriptor.sender or ""))
    call(row._sender, "SetJustifyH", outgoing and "RIGHT" or "LEFT")
    if outgoing then
      call(row._sender, "SetPoint", "TOPRIGHT", row, "TOPRIGHT", -pad, -y)
      -- "You" wears the secondary grey, never a class colour.
      local tr, tg, tb = T.R("textSecondary")
      call(row._sender, "SetTextColor", tr, tg, tb, 1)
    else
      call(row._sender, "SetPoint", "TOPLEFT", row, "TOPLEFT", pad, -y)
      local r, g, b = nil
      if descriptor.classTag ~= nil then
        r, g, b = T.ClassColor(descriptor.classTag)
      end
      if r ~= nil then
        call(row._sender, "SetTextColor", r, g, b, 1)
      else
        local tr, tg, tb = T.R("textPrimary")
        call(row._sender, "SetTextColor", tr, tg, tb, 1)
      end
    end
    call(row._sender, "Show")
    setText(row._time, descriptor.time or "")
    call(row._time, "SetJustifyH", outgoing and "RIGHT" or "LEFT")
    if outgoing then
      call(row._time, "SetPoint", "TOPRIGHT", row._sender, "TOPLEFT", -M.META_PART_GAP, 0)
    else
      call(row._time, "SetPoint", "TOPLEFT", row._sender, "TOPRIGHT", M.META_PART_GAP, 0)
    end
    call(row._time, "Show")
    y = y + math.max(M.META_HEIGHT, math.ceil(stringHeightOf(row._sender, M.META_HEIGHT))) + M.META_GAP
  else
    setText(row._sender, "")
    call(row._sender, "Hide")
    setText(row._time, "")
    call(row._time, "Hide")
  end

  -- The bubble: sized to its text, clamped to the column's share.
  local bubble = row._bubble
  local textFs = row._text
  local text = tostring(descriptor.text or "")
  local bubbleHeight = 0
  if type(bubble) == "table" and type(textFs) == "table" then
    local side = outgoing and "out" or "in"
    -- W-01 / polish #2: a failed line wears the dangerMuted WASH over its dark
    -- base — tinted, not stroked (the rim is gone) — and the words ("Not sent —
    -- <reason>") sit beside Retry / Discard, so it still reads clearly.
    local failed = descriptor.delivery == "failed"
    local fillClassTag = descriptor.bubbleClassTag
    local look = side .. (failed and ":failed" or "") .. ":" .. tostring(fillClassTag or "")
    if row._bubbleSide ~= look then
      row._bubbleSide = look
      -- Polish #2 (Item 1): the borderless, class-tinted bubble. One plate
      -- layer, tinted the speaker's class colour washed over the dark base at
      -- the direction's own alpha (Theme.ClassWash — incoming the sender's
      -- class, outgoing the player's OWN class, deeper). No class known (a
      -- Battle.net thread, a legacy record, a token the client does not name):
      -- the neutral base fill. A failed line wears the dangerMuted wash.
      local r, g, b
      if failed then
        local _, _, _, washA = T.R("bubbleWashFailed")
        r, g, b = T.Wash(outgoing and "bubbleOut" or "bubbleIn", "dangerMuted", washA)
      else
        r, g, b = T.ClassWash(outgoing and "bubbleWashOut" or "bubbleWashIn", fillClassTag)
      end
      paintBubblePlate(row._bubblePlate, r, g, b, 1)
    end
    -- A pooled row is laid out fresh every paint. The client's GetStringWidth
    -- lays the string out inside the width the FontString currently carries, so
    -- a reused row still holding the previous line's SetWidth would measure a
    -- longer new line against the old narrow bubble (and keep its narrow width).
    -- Clear the width and turn word wrap off BEFORE measuring — one line, so
    -- the string width is the natural width — then wrap and measure the height
    -- at the bubble's own inner width.
    call(textFs, "SetWidth", 0)
    call(textFs, "SetWordWrap", false)
    setText(textFs, text)
    local textWidth = stringWidthOf(textFs, text)
    call(textFs, "SetWordWrap", true)
    local bubbleWidth, inner = Win.BubbleWidth(textWidth, columnWidth)
    call(textFs, "SetWidth", inner)
    local textHeight = math.max(1, math.ceil(stringHeightOf(textFs, M.META_HEIGHT)))
    bubbleHeight = textHeight + M.BUBBLE_PAD_V * 2
    call(bubble, "ClearAllPoints")
    if outgoing then
      call(bubble, "SetPoint", "TOPRIGHT", row, "TOPRIGHT", -pad, -y)
    else
      call(bubble, "SetPoint", "TOPLEFT", row, "TOPLEFT", pad, -y)
    end
    call(bubble, "SetSize", bubbleWidth, bubbleHeight)
    call(bubble, "Show")
    call(textFs, "ClearAllPoints")
    call(textFs, "SetPoint", "TOPLEFT", bubble, "TOPLEFT", M.BUBBLE_PAD_H, -M.BUBBLE_PAD_V)
    call(textFs, "Show")
  end
  y = y + bubbleHeight

  -- The Seen read line: 4px under the last read outgoing bubble, right-aligned
  -- in 11px statusGreen ("You" rides the outgoing meta line now).
  if outgoing and descriptor.seenAt ~= nil then
    setText(row._seen, "Seen " .. Win.FormatClock(descriptor.seenAt))
    call(row._seen, "SetJustifyH", "RIGHT")
    call(row._seen, "SetWidth", math.max(40, columnWidth - pad * 2))
    y = y + M.SEEN_GAP
    call(row._seen, "SetPoint", "TOPRIGHT", row, "TOPRIGHT", -pad, -y)
    call(row._seen, "Show")
    y = y + math.max(M.SEEN_HEIGHT, math.ceil(stringHeightOf(row._seen, M.SEEN_HEIGHT)))
  else
    setText(row._seen, "")
    call(row._seen, "Hide")
  end

  -- §11.6 actions under a failed / blocked line.
  local actions = descriptor.actions
  local wantRetry, wantDiscard = false, false
  if type(actions) == "table" then
    for _, action in ipairs(actions) do
      if action == "Retry" then
        wantRetry = true
      elseif action == "Discard" then
        wantDiscard = true
      end
    end
  end
  if wantRetry or wantDiscard then
    y = y + M.ACTION_GAP
    local right = -pad
    if type(row._discard) == "table" then
      if wantDiscard then
        call(row._discard, "ClearAllPoints")
        call(row._discard, "SetPoint", "TOPRIGHT", row, "TOPRIGHT", right, -y)
        call(row._discard, "SetSize", M.ACTION_DISCARD_WIDTH, M.ACTION_HEIGHT)
        call(row._discard, "Show")
        right = right - M.ACTION_DISCARD_WIDTH - T.space.xs
      else
        call(row._discard, "Hide")
      end
    end
    if type(row._retry) == "table" then
      if wantRetry then
        call(row._retry, "ClearAllPoints")
        call(row._retry, "SetPoint", "TOPRIGHT", row, "TOPRIGHT", right, -y)
        call(row._retry, "SetSize", M.ACTION_RETRY_WIDTH, M.ACTION_HEIGHT)
        call(row._retry, "Show")
      else
        call(row._retry, "Hide")
      end
    end
    -- W-01: the "Not sent" caption rides the same line as the actions, at the
    -- left margin, so a failed bubble says why in words beside its buttons.
    if type(row._notSent) == "table" then
      local caption = Win.NotSentText(descriptor)
      if caption ~= nil then
        setText(row._notSent, caption)
        call(row._notSent, "ClearAllPoints")
        call(row._notSent, "SetPoint", "TOPLEFT", row, "TOPLEFT", pad, -y)
        call(row._notSent, "SetWidth", math.max(40, columnWidth - pad * 2
          - M.ACTION_RETRY_WIDTH - M.ACTION_DISCARD_WIDTH - T.space.xs * 2 - pad))
        call(row._notSent, "Show")
      else
        setText(row._notSent, "")
        call(row._notSent, "Hide")
      end
    end
    y = y + M.ACTION_HEIGHT
  else
    if type(row._retry) == "table" then
      call(row._retry, "Hide")
    end
    if type(row._discard) == "table" then
      call(row._discard, "Hide")
    end
    if type(row._notSent) == "table" then
      setText(row._notSent, "")
      call(row._notSent, "Hide")
    end
  end

  return y
end

-- A system line (offline notice): one centred muted line, no bubble.
local function layoutSystemRow(row, descriptor, columnWidth)
  local pad = M.TRANSCRIPT_PAD
  if type(row._seen) == "table" then call(row._seen, "Hide") end
  if type(row._sender) == "table" then call(row._sender, "Hide") end
  if type(row._time) == "table" then call(row._time, "Hide") end
  if type(row._bubble) == "table" then call(row._bubble, "Hide") end
  if type(row._retry) == "table" then call(row._retry, "Hide") end
  if type(row._discard) == "table" then call(row._discard, "Hide") end
  if type(row._notSent) == "table" then
    setText(row._notSent, "")
    call(row._notSent, "Hide")
  end
  local line = row._system
  if type(line) == "table" then
    setText(line, descriptor.text or "")
    call(line, "SetPoint", "TOP", row, "TOP", 0, 0)
    call(line, "SetWidth", math.max(40, columnWidth - pad * 2))
    call(line, "SetJustifyH", "CENTER")
    call(line, "Show")
  end
  return M.SYSTEM_HEIGHT
end

-- Paints the active conversation's bubbles into the pooled rows. Called from
-- Win.Refresh only (the dirty-flag flush), never straight from a handler.
-- Rows are pooled on demand and follow the stored thread: EVERY stored line is
-- painted (the store's own maxMessagesPerConversation trim bounds the count —
-- 200 by default), the scroll range covers them all, and the newest line is
-- the one the thread opens on. There is no first-64 paint cap.
function Win.PaintTranscript()
  local list = W.transcriptList
  if type(list) ~= "table" or type(list.child) ~= "table" then
    return 0
  end
  local pool = type(W.transcriptRows) == "table" and W.transcriptRows or {}
  W.transcriptRows = pool
  local layout = W.layout
  local columnWidth = tonumber(layout and layout.threadWidth) or 0
  if columnWidth <= 0 then
    columnWidth = math.max(120, (tonumber(layout and layout.contentWidth) or 0) - T.size.scrollCueGutter)
  end
  local viewHeight = tonumber(layout and layout.threadHeight) or 0
  local rt = W.rt
  local hasStore = type(rt) == "table" and type(rt.store) == "table"
  local key = hasStore and Win.ActiveKey() or nil
  local conversation = (key ~= nil and hasStore) and Store.Find(rt.store, key) or nil
  local clashes = hasStore and Win.CollectClashingBattleTags(rt.store) or {}
  local descriptors = Win.TranscriptRows(conversation, clashes)
  local offset = (type(list.GetOffset) == "function" and tonumber(list:GetOffset())) or 0
  local previousMax = tonumber(list.max) or 0
  local atBottom = previousMax <= 0 or offset >= previousMax - 1

  -- Item 1 (Dec 28 2026): the transcript well's top and bottom air. The rows
  -- used to start at the well's very top edge (y = 0) and the content stopped
  -- flush with the last row, so the first line sat against the top of the box
  -- and the trailing air was short. Both edges now carry TRANSCRIPT_PAD (12,
  -- the well's own inset rhythm): the first row starts pad below the content
  -- top, and the content ends pad below the last row — so the scroll range and
  -- the bottom pin keep the newest line pad clear of the composer hairline.
  local y = M.TRANSCRIPT_PAD
  local painted = 0
  for index, descriptor in ipairs(descriptors) do
    local row = pool[index]
    if type(row) ~= "table" then
      row = buildTranscriptRow(list.child)
      pool[index] = row
    end
    if type(row) == "table" then
      row._messageId = descriptor.id
      row._kind = descriptor.kind
      -- Card B burst grouping: 4px between bubbles of one burst, 12px where
      -- the burst changes (or a system line sits between).
      if index > 1 then
        y = y + (descriptor.groupStart and M.BUBBLE_GAP or M.BUBBLE_GAP_IN_GROUP)
      end
      local rowHeight
      if descriptor.kind == "system" then
        rowHeight = layoutSystemRow(row, descriptor, columnWidth)
      else
        rowHeight = layoutBubbleRow(row, descriptor, columnWidth)
      end
      call(row, "ClearAllPoints")
      call(row, "SetPoint", "TOPLEFT", list.child, "TOPLEFT", 0, -y)
      call(row, "SetSize", columnWidth, math.max(1, rowHeight))
      call(row, "Show")
      y = y + rowHeight
      painted = painted + 1
    end
  end
  for index = painted + 1, #pool do
    local row = pool[index]
    if type(row) == "table" then
      row._messageId = nil
      row._kind = nil
      call(row, "Hide")
    end
  end

  -- W-04: a blank transcript explains itself — the one centred muted line
  -- ("press + New … /wm hide …") shows only while nothing was painted.
  if type(W.emptyState) == "table" then
    if painted == 0 then
      call(W.emptyState, "Show")
    else
      call(W.emptyState, "Hide")
    end
  end

  -- Item 1: the content is top pad + rows + the same pad at the foot, so the
  -- scroll range and the bottom pin both honour the trailing air.
  local contentHeight = math.max(1, y + M.TRANSCRIPT_PAD)
  if type(list.SetContent) == "function" then
    call(list, "SetContent", columnWidth, contentHeight)
  end
  local range = math.max(0, contentHeight - viewHeight)
  if type(list.SetRange) == "function" then
    call(list, "SetRange", range)
  end
  local keyChanged = W._transcriptKey ~= key
  W._transcriptKey = key
  if type(list.SetOffset) == "function" then
    if atBottom or keyChanged then
      call(list, "SetOffset", range)
    else
      call(list, "SetOffset", offset)
    end
  end
  return painted
end

-- The active conversation's stored line with this id (the delivery actions
-- carry the id, never the record, so a repaint between click and lookup is
-- harmless).
function Win.FindActiveMessage(messageId)
  local rt = W.rt
  local key = Win.ActiveKey()
  if type(rt) ~= "table" or type(rt.store) ~= "table" or key == nil or messageId == nil then
    return nil, nil
  end
  local conversation = Store.Find(rt.store, key)
  if type(conversation) ~= "table" or type(conversation.messages) ~= "table" then
    return nil, key
  end
  for _, message in ipairs(conversation.messages) do
    if type(message) == "table" and message.id == messageId then
      return message, key
    end
  end
  return nil, key
end

-- §11.6 Retry: re-enters Send.Handle with the stored fields; on success the
-- failed line is removed (the echo records the real one).
function Win.RetryMessage(messageId)
  local message, key = Win.FindActiveMessage(messageId)
  if type(message) ~= "table" or key == nil then
    return false
  end
  local ok = Send.Retry(W.rt, key, message)
  Win.RequestRefresh("window")
  return ok
end

-- §11.6 Discard: removes the line and recomputes activity/previews.
function Win.DiscardMessage(messageId)
  local message, key = Win.FindActiveMessage(messageId)
  if type(message) ~= "table" or key == nil then
    return false
  end
  local removed = Send.Discard(W.rt, key, message)
  Win.RequestRefresh("window")
  return removed
end

-- ── Paint ───────────────────────────────────────────────────────────────────
-- W-01: the composer's status line. Reads rt.sendStatusByConversation for the
-- open conversation — written by Send.Handle on an availability refusal and
-- cleared by the next send that proceeds — and shows the status with its short
-- reason under the box; hides when there is nothing to say.
local function paintSendStatus(key)
  local line = W.sendStatusLine
  if type(line) ~= "table" then
    return nil
  end
  local text = Win.SendStatusText(Win.SendStatus(key))
  if text == nil then
    setText(line, "")
    call(line, "Hide")
    return nil
  end
  setText(line, text)
  call(line, "Show")
  return text
end

function Win.Refresh()
  local f = W.frame
  if type(f) ~= "table" then
    return false
  end
  W._dirty = false
  -- The badge is cheap and belongs to the icon, not the window: it keeps up
  -- while the window is closed (the icon's own OnUpdate drives the flush).
  Win.UpdateIcon()
  if not Win.IsVisible() then
    return true
  end
  -- A toast never outlives its conversation becoming open in view, whichever
  -- path opened it: Win.Select retires it directly, and this covers the icon
  -- toggle / /wm / auto-open, where the window opens on the active or most
  -- recent conversation without a Select.
  if W._toastKey ~= nil and Win.IsConversationOpen(W._toastKey) then
    Win.HideToast()
  end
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
      else
        -- W-03: a "+ New" target held for its first line has no rail row yet —
        -- the header names it from the held metadata.
        local draft = draftTarget(rt, activeKey)
        if draft ~= nil then
          local rawName = draft.metadata.displayName or draft.metadata.battleTag or activeKey
          activeName = Win.DisplayName(rawName, Win.CollectClashingBattleTags(rt.store))
        end
      end
    end
  end
  setText(W.title, activeName or "Whispers")
  if type(W.pinBtn) == "table" and type(W.pinBtn._label) == "table" then
    local pinned = activeKey ~= nil and Store.IsPinned(rt.store, activeKey)
    setText(W.pinBtn._label, pinned and "Unpin" or "Pin")
    call(W.pinBtn, "SetText", pinned and "Unpin" or "Pin")
    -- Pin is the one button whose face follows the thread: gold while pinned.
    W.pinBtn._active = pinned
    paintHeaderButton(W.pinBtn)
  end
  -- The composer's chrome (Send readiness, the Enter-to-send placeholder)
  -- belongs to whatever the box holds right now.
  refreshComposerChrome()
  paintSendStatus(activeKey)
  Win.PaintTranscript()
  W.layout = layout
  return true
end

-- ── Search — the rail filter the "Search chats" box drives ──────────────────
-- The box's OnTextChanged calls SetSearch with the box's text (the handler is
-- wired at the frame build above); Esc in the box calls ClearSearch. The
-- query is trimmed and kept on the window state, which Win.Refresh feeds to
-- Win.BuildEntries — so an empty (or whitespace-only) query restores the
-- full rail, a match keeps the rail's own sort order, and the unread badge /
-- active selection are the ones the entries already carry (a filtered-out
-- active conversation keeps its thread and its title).
--
-- SetSearch repaints the rail ALONE (one keystroke is one rail paint, not a
-- whole-transcript re-wrap). The rows are pooled — Win.PaintRail hides the
-- surplus past the match count and re-shows it when the query clears — so a
-- filter can never lose a row (W11f's 100-row rail included).
function Win.SetSearch(query)
  local text = ""
  if type(query) == "string" then
    text = string.match(query, "^%s*(.-)%s*$") or ""
  end
  W._search = text
  refreshSearchPlaceholder()
  local rt = W.rt
  if Win.IsVisible() and type(rt) == "table" and type(rt.store) == "table" then
    Win.PaintRail(Win.BuildEntries(rt, text))
  end
  return text
end

-- The query the rail was last filtered by ("" = the full rail).
function Win.SearchQuery()
  return type(W._search) == "string" and W._search or ""
end

-- Esc in the box: empty the box and the query together. A programmatic
-- SetText fires OnTextChanged on this client too, so W._searchBusy is held
-- while the box is re-set and the handler returns without re-entering
-- SetSearch — one paint for the clear, not two.
function Win.ClearSearch()
  local box = W.searchBox
  if type(box) == "table" then
    W._searchBusy = true
    call(box, "SetText", "")
    W._searchBusy = false
  end
  return Win.SetSearch("")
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
  -- Opening a real conversation always ends a held "+ New" target (W-03).
  W._draft = nil
  Store.MarkRead(rt.store, key)
  -- Opening the conversation the toast is previewing retires the toast.
  if W._toastKey == key then
    Win.HideToast()
  end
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
      local better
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
    -- W-03: a held "+ New" target has no record yet — Store.MarkRead would
    -- EnsureConversation an empty one, so only a real conversation is marked.
    if Store.Find(rt.store, key) ~= nil then
      Store.MarkRead(rt.store, key)
    end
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
  -- W-03: a held "+ New" target has no record (and nothing to mark) — MarkRead
  -- would EnsureConversation an empty one.
  if Store.Find(rt.store, key) == nil then
    return false
  end
  Store.MarkRead(rt.store, key)
  Win.Refresh()
  return true
end

-- Remove one conversation now (no confirm): the store's retention callback
-- fires and clears the active key (rt.onConversationRemoved). Used by the
-- popup's OnAccept, by Win.DeleteActive and by /wm clear's headless fallback.
function Win.DeleteKey(key)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(key) ~= "string" then
    return false
  end
  if Store.Find(rt.store, key) == nil then
    -- W-03: a "+ New" target that never held a line has no record to delete —
    -- Del just drops the held target.
    if draftTarget(rt, key) == nil then
      return false
    end
    W._draft = nil
    if type(rt.characterState) == "table" and rt.characterState.activeConversationKey == key then
      rt.characterState.activeConversationKey = nil
    end
    Win.Refresh()
    return true
  end
  Store.Remove(rt.store, key)
  if type(rt.characterState) == "table" and rt.characterState.activeConversationKey == key then
    rt.characterState.activeConversationKey = nil
  end
  Win.Refresh()
  return true
end

function Win.DeleteActive()
  return Win.DeleteKey(Win.ActiveKey())
end

-- ── Delete confirmation (W-05) ──────────────────────────────────────────────
-- A whole thread is permanent; the pack confirms lesser things (see
-- MIGHTIEPACK_DISABLE_MODULE in Options.lua). Both the header Del button and
-- /wm clear (Core.lua) ask through this one dialog, which names the contact.
local DELETE_DIALOG = "MIGHTIEPACK_WHISPERS_DELETE_CONVERSATION"

-- The dialog, registered once on the client's StaticPopupDialogs table. The
-- data it carries is `{ key = <conversation key> }` — the name is the message
-- argument, exactly as MIGHTIEPACK_DISABLE_MODULE takes the module title.
local function ensureDeleteDialog()
  local registry = rawget(_G, "StaticPopupDialogs")
  if type(registry) ~= "table" then
    return nil
  end
  if type(registry[DELETE_DIALOG]) ~= "table" then
    registry[DELETE_DIALOG] = {
      text = "Delete the whole conversation with %s?\nThis cannot be undone.",
      button1 = rawget(_G, "DELETE") or "Delete",
      button2 = rawget(_G, "CANCEL") or "Cancel",
      OnAccept = function(_, data)
        if type(data) == "table" and data.key ~= nil then
          Win.DeleteKey(data.key)
        end
      end,
      timeout = 0,
      whileDead = true,
      hideOnEscape = true,
      preferredIndex = 3,
    }
  end
  return registry[DELETE_DIALOG]
end

-- Show the contact-naming confirm for one conversation. True when the popup
-- went up; false when the host has no StaticPopup surface (a headless run) —
-- the caller then deletes directly so the action still works.
function Win.ConfirmDelete(key)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(key) ~= "string" then
    return false
  end
  local conversation = Store.Find(rt.store, key)
  if conversation == nil then
    return false
  end
  local show = rawget(_G, "StaticPopup_Show")
  if type(show) ~= "function" then
    return false
  end
  local dialog = ensureDeleteDialog()
  if dialog == nil then
    return false
  end
  local clashes = Win.CollectClashingBattleTags(rt.store)
  local name = Win.DisplayName(conversation.displayName or conversation.contactDisplayName
    or conversation.battleTag or key, clashes)
  local ok = pcall(show, DELETE_DIALOG, name, nil, { key = key })
  return ok
end

-- The header Del button: confirm, and fall back to the direct delete only when
-- no popup surface exists.
function Win.ConfirmDeleteActive()
  local key = Win.ActiveKey()
  if key == nil then
    return false
  end
  if Win.ConfirmDelete(key) then
    return true
  end
  return Win.DeleteKey(key)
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
  if conversation ~= nil then
    -- An existing thread: no held target, just open it.
    W._draft = nil
    showFrameOnly()
    Win.Select(key)
    Win.FocusComposer()
    return key
  end
  -- W-03: nothing is persisted for a typed target until its first line. Hold
  -- the target (its key + the metadata a record would carry) in the
  -- session-only draft and select it — the first send or the first incoming
  -- whisper creates the store record.
  local target = TextLimits.Trim(rawTarget)
  local metadata
  if channel == "BN" then
    metadata = { channel = "BN", displayName = target, battleTag = target }
  else
    local contact = Identity.FromWhisper(target, nil, nil)
    metadata = { channel = "WOW", displayName = (type(contact) == "table" and contact.displayName) or target }
  end
  W._draft = { key = key, metadata = metadata }
  showFrameOnly()
  if type(rt.characterState) == "table" then
    rt.characterState.activeConversationKey = key
  end
  if W._toastKey == key then
    Win.HideToast()
  end
  Win.Refresh()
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
    want = W._newTargetOpen ~= true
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
  -- W-03: a "+ New" target held for its first line is not in the store yet.
  -- The payload comes off the held target; the record is created only when the
  -- send actually leaves — a refused send leaves no empty record behind.
  local draft = conversation == nil and draftTarget(rt, key) or nil
  if conversation == nil and draft == nil then
    return false
  end
  local source = conversation or Store.NewRecord.New(key, draft.metadata)
  local payload = Win.BuildPayload(rt, source, text)
  local sent = Send.Handle(rt, payload)
  if sent then
    if draft ~= nil then
      -- The first send materializes the thread with the held metadata; the
      -- echo fills it (Ingest lands the outgoing line on this key).
      Store.EnsureConversation(rt.store, key, draft.metadata)
      W._draft = nil
    end
    W._limitBusy = true
    call(edit, "SetText", "")
    call(edit, "SetCursorPosition", 0)
    W._limitBusy = false
    W._acceptedText = nil
    W._acceptedCursor = 0
    -- The box was cleared inside the busy guard, so its own handler returned
    -- early: Send goes back to idle and the placeholder comes back here.
    refreshComposerChrome()
    -- An emptied box is one line again: the transcript reclaims the height.
    updateComposerGrowth(edit)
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
    refreshComposerChrome()
    updateComposerGrowth(edit)
    return false
  end
  W._acceptedText = nextText
  W._acceptedCursor = #nextText
  refreshComposerChrome()
  updateComposerGrowth(edit)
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

-- ── Floating speech-bubble button + unread badge (P1b scope change) ─────────
-- Jeremy's ruling, Dec 27 2026: pulled forward out of §2's P2 minimap icon. A
-- draggable token-dressed button parented to UIParent (it lives with the window
-- closed): click toggles the window (the /wm toggle), shift-click marks every
-- conversation read, the corner badge shows the total unread across
-- conversations and hides at zero. Its position is saved per character in
-- MightiePackWhisperCharDB.icon.
local function iconState()
  local rt = W.rt
  local char = type(rt) == "table" and rt.characterState or nil
  if type(char) ~= "table" then
    return nil
  end
  char.icon = type(char.icon) == "table" and char.icon or {}
  return char.icon
end

-- Saved values win; Core's W.CHARACTER_DEFAULTS.icon (RIGHT/RIGHT/-40/0 — the
-- reference's screen-edge placement) fills anything missing.
function Win.IconAnchor()
  local state = iconState() or {}
  local defaults = (type(W.CHARACTER_DEFAULTS) == "table" and W.CHARACTER_DEFAULTS.icon) or {}
  local anchorPoint = type(state.anchorPoint) == "string" and state.anchorPoint
    or (type(defaults.anchorPoint) == "string" and defaults.anchorPoint) or "RIGHT"
  local relativePoint = type(state.relativePoint) == "string" and state.relativePoint or anchorPoint
  local x = tonumber(state.x) or tonumber(defaults.x) or 0
  local y = tonumber(state.y) or tonumber(defaults.y) or 0
  return anchorPoint, relativePoint, x, y
end

-- Total unread across every conversation (saved and session-only): the number
-- the icon's badge shows.
function Win.UnreadTotal()
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return 0
  end
  local total = 0
  Store.ForEachConversation(rt.store, function(_, conversation)
    if type(conversation) == "table" then
      local unread = tonumber(conversation.unreadCount) or 0
      if unread > 0 then
        total = total + unread
      end
    end
  end)
  return total
end

-- Shift-click on the icon: every conversation marked read. Returns how many
-- conversations actually carried unread lines.
function Win.MarkAllRead()
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return 0
  end
  local cleared = 0
  Store.ForEachConversation(rt.store, function(key, conversation)
    if type(conversation) == "table" and (tonumber(conversation.unreadCount) or 0) > 0 then
      Store.MarkRead(rt.store, key)
      cleared = cleared + 1
    end
  end)
  Win.RequestRefresh("window")
  return cleared
end

-- Drag stop: the icon's anchor lives in MightiePackWhisperCharDB.icon.
function Win.SaveIconGeometry()
  local btn = W.icon
  local state = iconState()
  if type(btn) ~= "table" or type(state) ~= "table" then
    return false
  end
  local okP, point, _, relativePoint, x, y = pcall(btn.GetPoint, btn, 1)
  if okP and type(point) == "string" then
    state.anchorPoint = point
    state.relativePoint = type(relativePoint) == "string" and relativePoint or point
    state.x = tonumber(x) or 0
    state.y = tonumber(y) or 0
    return true
  end
  return false
end

-- #10: the tooltip's unread lines — one per unread sender ("Alice — 2
-- unread") in rail order, capped at ICON_TOOLTIP_UNREAD_MAX with a "+N more"
-- line for the rest. Empty when nothing is unread, so the tooltip stays the
-- two bindings alone while the badge is hidden.
function Win.UnreadTooltipLines(limit)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return {}
  end
  local maxLines = tonumber(limit) or M.ICON_TOOLTIP_UNREAD_MAX
  local lines, shown, more = {}, 0, 0
  for _, entry in ipairs(Win.BuildEntries(rt, "")) do
    local unread = tonumber(entry.unread) or 0
    if unread > 0 then
      if shown < maxLines then
        shown = shown + 1
        lines[#lines + 1] = string.format("%s — %d unread", tostring(entry.displayName), unread)
      else
        more = more + 1
      end
    end
  end
  if more > 0 then
    lines[#lines + 1] = "+" .. more .. " more"
  end
  return lines
end

-- The reference's tooltip, in the pack's tokens: the title, the unread
-- senders/counts while the badge is non-zero (#10), then the two bindings the
-- button answers to.
function Win.ShowIconTooltip(owner)
  local tip = rawget(_G, "GameTooltip")
  if type(tip) ~= "table" or type(owner) ~= "table" then
    return false
  end
  if type(tip.SetOwner) == "function" then
    if not pcall(tip.SetOwner, tip, owner, "ANCHOR_RIGHT") then
      return false
    end
  end
  if type(tip.ClearLines) == "function" then
    pcall(tip.ClearLines, tip)
  end
  local ar, ag, ab, aa = T.R("accent")
  if type(tip.SetText) == "function" then
    pcall(tip.SetText, tip, "Whispers", ar, ag, ab, aa)
  end
  if type(tip.AddLine) == "function" then
    local r, g, b = T.R("text")
    for _, line in ipairs(Win.UnreadTooltipLines()) do
      pcall(tip.AddLine, tip, line, r, g, b, true)
    end
    pcall(tip.AddLine, tip, "Open/close: /wm", r, g, b, true)
    pcall(tip.AddLine, tip, "Shift-click: mark all as read", r, g, b, true)
  end
  if type(tip.Show) == "function" then
    pcall(tip.Show, tip)
  end
  return true
end

-- Paints the icon's state (Card B): the ring is goldDim @0.85 at rest and
-- whisperRose @1.00 while hovered or while anything is unread; the badge is
-- the total unread across conversations — 16px tall, whisperRose, one 1px
-- panelDeep knockout rim, hidden at zero.
function Win.UpdateIcon()
  local btn = W.icon
  if type(btn) ~= "table" then
    return false
  end
  local unreadTotal = Win.UnreadTotal()
  local badgeText = Win.BadgeText(unreadTotal)
  if type(W.iconBadge) == "table" then
    if badgeText ~= nil then
      setText(W.iconBadgeText, badgeText)
      local pillWidth = Win.BadgePillWidth(badgeText)
      call(W.iconBadge, "SetSize", pillWidth, M.ICON_BADGE_HEIGHT)
      call(W.iconBadge, "Show")
      if type(W.iconBadgeRim) == "table" then
        call(W.iconBadgeRim, "SetSize", pillWidth + M.ICON_BADGE_RIM * 2,
          M.ICON_BADGE_HEIGHT + M.ICON_BADGE_RIM * 2)
        call(W.iconBadgeRim, "Show")
      end
    else
      setText(W.iconBadgeText, "")
      call(W.iconBadge, "Hide")
      if type(W.iconBadgeRim) == "table" then
        call(W.iconBadgeRim, "Hide")
      end
    end
  end
  if type(W.iconRing) == "table" then
    if unreadTotal > 0 or W._iconHover == true then
      local rr, rg, rb = T.R("whisperRose")
      call(W.iconRing, "SetVertexColor", rr, rg, rb, 1)
    else
      local gr, gg, gb = T.R("goldDim")
      call(W.iconRing, "SetVertexColor", gr, gg, gb, 0.85)
    end
  end
  return true
end

-- One flat texture on the medallion: a T.whispersMedia mask, tinted from a
-- T.pack token. Returns nil where the host cannot make one (a headless stub).
local function iconTexture(parent, name, size, colourToken, alpha)
  if type(parent) ~= "table" or type(parent.CreateTexture) ~= "function" then
    return nil
  end
  local path = T.WhispersMediaPath(name)
  if type(path) ~= "string" then
    return nil
  end
  local ok, tex = pcall(parent.CreateTexture, parent, nil, "ARTWORK")
  if not ok or type(tex) ~= "table" then
    return nil
  end
  call(tex, "SetTexture", path)
  call(tex, "SetSize", size, size)
  call(tex, "SetPoint", "CENTER", parent, "CENTER", 0, 0)
  local r, g, b = T.R(colourToken)
  call(tex, "SetVertexColor", r, g, b, alpha or 1)
  call(tex, "SetBlendMode", "BLEND")
  return tex
end

local function ensureIcon()
  if type(W.icon) == "table" then
    return W.icon
  end
  local parent = rawget(_G, "UIParent")
  if type(parent) ~= "table" then
    return nil
  end
  -- The button itself is an invisible 40px hit box; the medallion is drawn on
  -- it from the module's own masks (no square gold-plated button any more).
  local btn = T.Fill(parent, "panelDeep", {
    name = "MightiePackWhispersIcon", kind = "Button", alpha = 0,
  })
  if type(btn) ~= "table" then
    return nil
  end
  W.icon = btn
  call(btn, "SetSize", M.ICON_SIZE, M.ICON_SIZE)
  call(btn, "SetFrameStrata", "MEDIUM")
  call(btn, "SetClampedToScreen", true)
  call(btn, "SetMovable", true)
  call(btn, "EnableMouse", true)
  call(btn, "RegisterForClicks", "LeftButtonUp")
  call(btn, "RegisterForDrag", "LeftButton")
  local anchorPoint, relativePoint, x, y = Win.IconAnchor()
  call(btn, "SetPoint", anchorPoint, parent, relativePoint, x, y)
  call(btn, "SetScript", "OnDragStart", function(self)
    call(self, "StartMoving")
  end)
  call(btn, "SetScript", "OnDragStop", function(self)
    call(self, "StopMovingOrSizing")
    Win.SaveIconGeometry()
  end)
  call(btn, "SetScript", "OnClick", function(_, mouseButton)
    if mouseButton ~= nil and mouseButton ~= "LeftButton" then
      return
    end
    if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
      Win.MarkAllRead()
      return
    end
    Win.Toggle()
  end)
  call(btn, "SetScript", "OnEnter", function(self)
    W._iconHover = true
    Win.UpdateIcon()
    Win.ShowIconTooltip(self)
  end)
  call(btn, "SetScript", "OnLeave", function()
    W._iconHover = false
    Win.UpdateIcon()
    if type(T.HideTooltip) == "function" then
      T.HideTooltip()
    end
  end)

  -- The medallion: a 40px disc whose outer 2px read as the ring — the ring is
  -- the disc at its rest colour and the face is the same mask at 38px in
  -- panelDeep @0.94. Then the glyph: WhisperMessenger's two bubbles, back in
  -- whisperRose and front in textPrimary (26px canvas holds the art's own
  -- margin, so the visible glyph is the specced 20px).
  local face = T.Fill(btn, "panelDeep", { kind = "Frame", alpha = 0 })
  W.iconFace = face
  if type(face) == "table" then
    call(face, "SetSize", M.ICON_SIZE, M.ICON_SIZE)
    call(face, "SetPoint", "CENTER", btn, "CENTER", 0, 0)
  end
  local host = type(face) == "table" and face or btn
  W.iconRing = iconTexture(host, T.whispersMedia.disc, M.ICON_SIZE, "goldDim", 0.85)
  W.iconDisc = iconTexture(host, T.whispersMedia.disc, M.ICON_SIZE - M.ICON_RING * 2, "panelDeep", 0.94)
  W.iconGlyphBack = iconTexture(host, T.whispersMedia.glyphBack, M.ICON_GLYPH, "whisperRose", 1)
  W.iconGlyphFront = iconTexture(host, T.whispersMedia.glyphFront, M.ICON_GLYPH, "textPrimary", 1)

  -- The badge: anchored TOPRIGHT (-4, -4), 16px tall, whisperRose, with the
  -- 1px panelDeep knockout rim drawn by a slightly larger plate behind it.
  local rimWidth = M.ICON_BADGE_MIN_WIDTH + M.ICON_BADGE_RIM * 2
  local rim = T.Fill(btn, "panelDeep", { kind = "Frame" })
  local badge = T.Fill(btn, "whisperRose", { kind = "Frame" })
  if type(rim) == "table" and type(badge) == "table" then
    call(rim, "SetSize", rimWidth, M.ICON_BADGE_HEIGHT + M.ICON_BADGE_RIM * 2)
    call(rim, "SetPoint", "TOPRIGHT", btn, "TOPRIGHT",
      -(M.ICON_BADGE_INSET - M.ICON_BADGE_RIM), -(M.ICON_BADGE_INSET - M.ICON_BADGE_RIM))
    call(badge, "SetSize", M.ICON_BADGE_MIN_WIDTH, M.ICON_BADGE_HEIGHT)
    call(badge, "SetPoint", "TOPRIGHT", btn, "TOPRIGHT",
      -M.ICON_BADGE_INSET, -M.ICON_BADGE_INSET)
    local badgeText = T.Text(badge, "small", "panelDeep", "")
    if type(badgeText) == "table" then
      sizeText(badgeText, M.LABEL_SIZE)
      call(badgeText, "SetPoint", "CENTER", badge, "CENTER", 0, 0)
      call(badgeText, "SetJustifyH", "CENTER")
    end
    call(rim, "Hide")
    call(badge, "Hide")
    W.iconBadgeRim = rim
    W.iconBadge = badge
    W.iconBadgeText = badgeText
  end

  -- The icon's own flush: the window frame's OnUpdate never runs while the
  -- window is hidden, and the badge has to keep up with unread arrivals then.
  call(btn, "SetScript", "OnUpdate", function()
    Win.Flush()
  end)
  Win.UpdateIcon()
  return btn
end

-- ── Toast preview (rides the alert gate) ────────────────────────────────────
-- Core.alertIncoming calls Win.Toast only when W.AlertIncoming fired, so the
-- per-conversation 2s throttle, the "no alert while the conversation is open"
-- rule and the A8 sound coupling are the alert's own. The toast adds the
-- combat-lockdown veto, the preview content and its own lifetime.
local function ensureToast()
  if type(W.toast) == "table" then
    return W.toast
  end
  local parent = rawget(_G, "UIParent")
  if type(parent) ~= "table" then
    return nil
  end
  -- Card B: 280 wide, toastCard fill (the token's own 0.96 alpha), a 2px
  -- whisperRose bar down the left edge, the sender at 12px rose over the
  -- preview at 11px secondary, the × top-right. The border is cardLine at rest
  -- and whisperRose @0.75 under the mouse (the target shot's hover).
  local toast = T.Fill(parent, "toastCard", {
    name = "MightiePackWhispersToast", kind = "Button", edge = "cardLine",
  })
  if type(toast) ~= "table" then
    return nil
  end
  W.toast = toast
  local avatarSize = M.TOAST_AVATAR
  local barInset = M.TOAST_BAR + M.TOAST_PAD_X
  local textLeft = barInset + avatarSize + T.space.sm
  local textWidth = math.max(60,
    M.TOAST_WIDTH - textLeft - M.TOAST_CLOSE - M.TOAST_PAD_X - T.space.xs)
  call(toast, "SetSize", M.TOAST_WIDTH, M.TOAST_HEIGHT)
  call(toast, "SetFrameStrata", "MEDIUM")
  call(toast, "EnableMouse", true)
  call(toast, "SetScript", "OnClick", function()
    Win.OpenToastConversation()
  end)
  call(toast, "SetScript", "OnEnter", function()
    dress(toast, "toastCard", { edge = "whisperRose", edgeAlpha = 0.75 })
  end)
  call(toast, "SetScript", "OnLeave", function()
    dress(toast, "toastCard", { edge = "cardLine", edgeAlpha = 1 })
  end)

  W.toastBar = rule(toast, "whisperRose", 1)
  if type(W.toastBar) == "table" then
    call(W.toastBar, "SetWidth", M.TOAST_BAR)
    call(W.toastBar, "SetPoint", "TOPLEFT", toast, "TOPLEFT", 0, 0)
    call(W.toastBar, "SetPoint", "BOTTOMLEFT", toast, "BOTTOMLEFT", 0, 0)
  end

  local avatar = T.Fill(toast, "panelDeep", { kind = "Frame", edge = "cardLine" })
  W.toastAvatar = avatar
  if type(avatar) == "table" then
    call(avatar, "SetSize", avatarSize, avatarSize)
    call(avatar, "SetPoint", "LEFT", toast, "LEFT", barInset, 0)
    W.toastAvatarText = T.Text(avatar, "small", "textPrimary", "")
    if type(W.toastAvatarText) == "table" then
      sizeText(W.toastAvatarText, M.LABEL_SIZE)
      call(W.toastAvatarText, "SetPoint", "CENTER", avatar, "CENTER", 0, 0)
      call(W.toastAvatarText, "SetJustifyH", "CENTER")
    end
  end

  W.toastName = T.Text(toast, "small", "whisperRose", "")
  if type(W.toastName) == "table" then
    sizeText(W.toastName, M.BODY_SIZE)
    call(W.toastName, "SetPoint", "TOPLEFT", toast, "TOPLEFT", textLeft, -M.COMPOSER_PAD_Y)
    call(W.toastName, "SetJustifyH", "LEFT")
    call(W.toastName, "SetWordWrap", false)
    call(W.toastName, "SetWidth", textWidth)
  end
  W.toastPreview = T.Text(toast, "small", "textSecondary", "")
  if type(W.toastPreview) == "table" then
    sizeText(W.toastPreview, M.LABEL_SIZE)
    call(W.toastPreview, "SetPoint", "BOTTOMLEFT", toast, "BOTTOMLEFT", textLeft, M.COMPOSER_PAD_Y)
    call(W.toastPreview, "SetJustifyH", "LEFT")
    call(W.toastPreview, "SetWordWrap", false)
    call(W.toastPreview, "SetWidth", textWidth)
  end

  W.toastClose = headerButton(toast, "x", M.TOAST_CLOSE, BUTTON_FACES.danger,
    function() Win.HideToast() end, M.TOAST_CLOSE)
  if type(W.toastClose) == "table" then
    call(W.toastClose, "SetPoint", "TOPRIGHT", toast, "TOPRIGHT", -T.space.sm, -T.space.sm)
  end

  call(toast, "SetScript", "OnUpdate", function(_, elapsed)
    Win.UpdateToast(elapsed)
  end)
  call(toast, "Hide")
  return toast
end

-- Beside the icon: to its left when the icon hugs a right edge (the reference),
-- otherwise to its right.
function Win.PositionToast()
  local toast = W.toast
  if type(toast) ~= "table" then
    return false
  end
  call(toast, "ClearAllPoints")
  local icon = W.icon
  if type(icon) ~= "table" then
    local parent = rawget(_G, "UIParent")
    if type(parent) ~= "table" then
      return false
    end
    call(toast, "SetPoint", "RIGHT", parent, "RIGHT", -(M.ICON_SIZE + T.space.md), 0)
    return true
  end
  local point = nil
  local okP, p = pcall(icon.GetPoint, icon, 1)
  if okP then
    point = p
  end
  if type(point) == "string" and string.find(point, "RIGHT", 1, true) ~= nil then
    call(toast, "SetPoint", "RIGHT", icon, "LEFT", -M.TOAST_GAP, 0)
  else
    call(toast, "SetPoint", "LEFT", icon, "RIGHT", M.TOAST_GAP, 0)
  end
  return true
end

-- Shows the preview for one incoming whisper. Called only from
-- Core.alertIncoming (after the alert gate fired). Never in combat lockdown,
-- never while the conversation is open in the window.
function Win.Toast(conversationKey, message, isActive)
  local rt = W.rt
  if type(rt) ~= "table" or type(message) ~= "table" then
    return false
  end
  if message.kind ~= "user" or message.direction ~= "in" then
    return false
  end
  if isActive == true then
    return false
  end
  if conversationKey ~= nil and Win.IsConversationOpen(conversationKey) then
    return false
  end
  if type(rt.isChatLocked) == "function" and rt.isChatLocked() then
    return false
  end
  local toast = ensureToast()
  if type(toast) ~= "table" then
    return false
  end
  local hasStore = type(rt.store) == "table"
  local conversation = (conversationKey ~= nil and hasStore) and Store.Find(rt.store, conversationKey) or nil
  local clashes = hasStore and Win.CollectClashingBattleTags(rt.store) or {}
  local rawName = message.playerName
  if type(rawName) ~= "string" or rawName == "" then
    rawName = (type(conversation) == "table"
      and (conversation.displayName or conversation.contactDisplayName or conversation.battleTag))
      or "Whisper"
  end
  local name = Win.DisplayName(rawName, clashes)
  local classTag = (type(conversation) == "table" and conversation.classTag) or message.classTag
  W._toastKey = conversationKey
  W._toastRemaining = M.TOAST_SECONDS
  setText(W.toastName, name)
  setText(W.toastPreview, Win.ToastPreviewText(message.text))
  if type(W.toastAvatar) == "table" then
    local r, g, b = T.ClassColor(classTag)
    if r == nil then
      local dr, dg, db = T.R("panelDeep")
      r, g, b = dr, dg, db
    end
    call(W.toastAvatar, "SetBackdropColor", r, g, b, 1)
  end
  setText(W.toastAvatarText, string.upper(string.sub(name, 1, 1)))
  Win.PositionToast()
  call(toast, "SetAlpha", 1)
  call(toast, "Show")
  return true
end

-- The toast's lifetime: TOAST_SECONDS, fading over the last TOAST_FADE. Returns
-- the seconds left (0 when hidden).
function Win.UpdateToast(elapsed)
  local toast = W.toast
  if type(toast) ~= "table" then
    return 0
  end
  local okShown, shown = call(toast, "IsShown")
  if not (okShown and shown) then
    return 0
  end
  local remaining = (tonumber(W._toastRemaining) or 0) - (tonumber(elapsed) or 0)
  W._toastRemaining = remaining
  if remaining <= 0 then
    Win.HideToast()
    return 0
  end
  if remaining < M.TOAST_FADE then
    call(toast, "SetAlpha", math.max(0, remaining / M.TOAST_FADE))
  end
  return remaining
end

function Win.HideToast()
  if type(W.toast) == "table" then
    call(W.toast, "Hide")
    call(W.toast, "SetAlpha", 1)
  end
  W._toastKey = nil
  W._toastRemaining = 0
  return true
end

-- Clicking the toast opens the window on its conversation.
function Win.OpenToastConversation()
  local key = W._toastKey
  Win.HideToast()
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return false
  end
  Win.Show()
  if key ~= nil and Store.Find(rt.store, key) ~= nil then
    Win.Select(key)
  end
  return true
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
  ensureIcon()
  Win.WatermarkActivity()
  Win.AttachCombatWatcher()
  return true
end
