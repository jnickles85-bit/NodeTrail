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
-- LAYOUT B (Dec 28 2026, approved Rev 2 + AMENDMENT A1): the window is no
-- longer a 900x560 two-pane desktop. It is a ~420px CONVERSATION COLUMN with a
-- collapsible <=220px CONTACTS RAIL (a drawer, open or closed — never a drag),
-- capped at 960 wide and 85% of the screen tall (UIParent:GetHeight(), UI
-- units). The thread header replaces the window title: rail toggle, the
-- contact's class icon + name (in the class colour when it clears 4.5:1 on the
-- header base, else the warm cream), the presence glyph in a reserved 32px
-- slot (for /who later) and the close x. Pin / Read / Del / the game actions
-- live on the right-click CONTACT CONTEXT MENU (WhisperMessenger parity Card
-- 1, Dec 28 2026 — a sectioned, cursor-anchored T.Dropdown opened by a
-- right-click on a rail contact or on the thread-header name; the old "..." header button and
-- the rail-row hover strip are gone); "+ New"
-- becomes a pencil in the rail's search row. Tab toggles the rail ONLY while
-- one of the window's own EditBoxes holds focus; the rail auto-opens on new
-- unread on another thread, never in combat lockdown (§2.3). Saved geometry
-- gains railOpen + layoutVersion (2) and the old 900px table is migrated once
-- by Win.NormalizeWindowState (Enable step 3a).
--
-- AMENDMENT A1 (Jeremy, Dec 28 2026 — Whispers converges to the pack theme):
-- the shell surfaces take the pack's own warm panel brown (windowBg /
-- woodDeep), the transcript well stays dark (panelDeep — the class washes and
-- readability depend on it), the rail's selected row wears the pack rail's
-- treatment (a warm goldDim wash + the 2px tabUnder gold tick), the header
-- title takes the pack's heading face on the warm cream tier, controls wear
-- the pack's button faces (gold reserved for the primary Send), and the close
-- x is a real pack button rather than a bare glyph. Every value is a T.pack
-- token — the new ones (dangerWash, dangerEdge) are registered in Theme.lua, so
-- no craft name is handed to the theme bare (the `panelDeep` defect, W16).
-- The shell is `windowBg` (header, rail, composer footer) around a `panelDeep`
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
--                    window (the same toggle as /mpw), shift-click marks every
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
--   W-04   a blank transcript shows one centred muted line (+ New, /mpw hide).
--   W-05   the header Del and /mpw clear confirm through one StaticPopup naming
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
-- Session state only, except the composer drafts (composer extras): the
-- geometry lives in MightiePackWhisperCharDB.window and .icon (window
-- geometry persisted on drag stop and on resize end; icon position on its
-- drag stop; window restored at first open), and each conversation's
-- unsent composer text lives on its Store record (Store.SetDraft).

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
local Emoji = W.Emoji
local PerfCounters = W.PerfCounters
local Comm = W.Comm

local Win = {}
W.Window = Win

-- Forward declaration: the active character's saved window state (defined with
-- the runtime helpers below; the Layout B geometry helpers read it).
local activeState

-- Forward declaration: shows the frame without painting a rebuild (defined
-- with the frame build below; AutoOpen shows through it).
local showFrameOnly

-- Forward declaration: the file's one combat-lockdown test (defined with
-- the Layout B keyboard code below; the focus and hyperlink code above
-- that definition reads it too).
local combatBlocksPropagation

-- Clear the composer focus when combat starts (A10's optional clear-focus).
Win.CLEAR_FOCUS_ON_COMBAT_START = true

local function call(obj, name, ...)
  if type(obj) ~= "table" or type(obj[name]) ~= "function" then
    return false
  end
  local ok, result = pcall(obj[name], obj, ...)
  return ok, result
end

-- ── The comm channel (Comm.lua) ─────────────────────────────────────────────
-- Every call into the comm channel goes through this: a channel fault must
-- never cost a window paint, a keypress or a send. Resolved at call time so a
-- harness that loads the window without Comm.lua still works.
local function commCall(name, ...)
  if type(Comm) ~= "table" then
    return nil
  end
  local fn = Comm[name]
  if type(fn) ~= "function" then
    return nil
  end
  local ok, result = pcall(fn, ...)
  if ok then
    return result
  end
  return nil
end

-- True when the conversation runs MightiePack (a live presence answer).
local function commPeer(rt, key)
  if type(rt) ~= "table" or key == nil then
    return false
  end
  return commCall("IsPeerKey", rt, key) == true
end

-- True while the contact's client has a live typing signal for this thread.
local function commTyping(rt, key)
  if type(rt) ~= "table" or key == nil then
    return false
  end
  return commCall("IsTyping", rt, key) == true
end

-- The two comm-channel words the header and the rail paint (Comm.BADGE_PEER /
-- BADGE_INVITE / TYPING_TEXT, resolved with the same fallbacks so the window
-- never paints nil).
local function commWord(name, fallback)
  if type(Comm) == "table" and type(Comm[name]) == "string" then
    return Comm[name]
  end
  return fallback
end

-- ── The /who lookup + presence (Who.lua, Bundle A-2) ─────────────────────────
-- Resolved at call time, pcall'd: a lookup or presence fault must never cost a
-- window paint or a click.
local function whoCall(name, ...)
  local WhoModule = W.Who
  if type(WhoModule) ~= "table" then
    return nil
  end
  local fn = WhoModule[name]
  if type(fn) ~= "function" then
    return nil
  end
  local results = { pcall(fn, ...) }
  if results[1] then
    return unpack(results, 2)
  end
  return nil
end

-- "|cffRRGGBB" from 0..1 components — for a FontString that carries two token
-- colours on one line (the gold "Note:" label beside the note text, the level's
-- difficulty colour beside the race and class). The components come from
-- T.R / Who.LevelColor — never a literal.
local function colorEscape(r, g, b)
  local function byte(v)
    local n = tonumber(v) or 0
    if n < 0 then n = 0 end
    if n > 1 then n = 1 end
    return math.floor(n * 255 + 0.5)
  end
  return string.format("|cff%02x%02x%02x", byte(r), byte(g), byte(b))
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
-- The layout numbers the spec states, named once. LAYOUT B (Dec 28 2026): the
-- window is a conversation column (COLUMN_WIDTH 420, floor 360) with a
-- collapsible contacts rail (RAIL_WIDTH 220, a 1px RAIL_DIVIDER; closed = the
-- pane is hidden) — total 641 open, hard-capped at WINDOW_MAX_WIDTH 960 and
-- 85% of the screen tall (WINDOW_MAX_HEIGHT_FRACTION, UIParent:GetHeight());
-- the column's own max is 960 - railPart (739 open / 960 closed).
-- The old two-pane constants retired: WINDOW_MIN_WIDTH 640, CONTACTS_MIN_WIDTH
-- 180, CONTACTS_RAIL_WIDTH 46, RAIL_COLLAPSE_BELOW 110 / RAIL_EXPAND_ABOVE 125
-- (divider hysteresis), DIVIDER, DIVIDER_HANDLE_WIDTH, and the old header
-- button widths (New 48 / Pin 40 / Read 40 / Del 32 — they moved to the
-- rail-row hover strip and the "..." menu; the row-strip widths are below).
local M = {
  -- Layout B geometry (§3.1).
  COLUMN_WIDTH = 420,          -- the conversation column's default width
  COLUMN_MIN_WIDTH = 360,      -- the column floor (was 339 = 640-300-1)
  WINDOW_MAX_WIDTH = 960,      -- the adopted total-width cap (was 660)
  RAIL_WIDTH = 220,            -- the open rail's width (fixed)
  RAIL_DIVIDER = 1,            -- the rail/column hairline
  WINDOW_DEFAULT_HEIGHT = 560, -- default, then capped to 85% of the screen
  WINDOW_MIN_HEIGHT = 320,
  WINDOW_MAX_HEIGHT_FRACTION = 0.85,
  LAYOUT_VERSION = 2,          -- the saved-state marker (window.layoutVersion)
  -- Header (§2.4.1) — layout B: toggle 24 | class icon 16 + name + 32 status
  -- slot | 12px clearance | close x 24. (Parity Card 1, Dec 28 2026: the "..."
  -- thread-menu button and the rail-row hover strip are GONE — the right-click
  -- context menu replaced both.)
  HEADER_TOGGLE_WIDTH = 24,
  HEADER_CLOSE_CLEARANCE = 12,
  HEADER_ICON_SIZE = 16,
  HEADER_TITLE_GAP = 8,
  HEADER_STATUS_SLOT = 32,
  -- The comm channel's header words (Comm.lua): the badge sits 6px right of
  -- the thread name; while "typing…" shows, the name's width cap gives up this
  -- much so a long name never runs under the word.
  HEADER_BADGE_GAP = 6,
  HEADER_TYPING_RESERVE = 44,
  HEADER_RAIL_CAPTION = "Contacts",
  -- Bundle A-2: the thread header's second line and the right-aligned note.
  -- The header stays 32px: the name row rides up a little (TITLE_Y) and the
  -- second line (level, race, class + presence) sits under it (SUB_Y), so the
  -- two never collide with the name or the close x. The note is right-aligned
  -- on the name row up to groupRight (the close x's clearance) and caps at 40%
  -- of the thread row's width, hiding below 60px (the original's own rule).
  HEADER_TITLE_Y = 5,
  HEADER_SUB_Y = -9,
  HEADER_NOTE_MAX_FRACTION = 0.4,
  HEADER_NOTE_MIN_WIDTH = 60,
  HEADER_NOTE_GAP = 12,
  HEADER_NOTE_LABEL = "Note:",
  HEADER_PRESENCE_GAP = 8,
  -- The rail's search row + pencil.
  SEARCH_PENCIL_SIZE = 24,
  SEARCH_PENCIL_GAP = 8,
  -- The contact context menu (Parity Card 1): 160 wide, 24px rows, a 0.35 rule
  -- between sections — the kit's T.Dropdown, cursor-anchored.
  MENU_WIDTH = 160,
  MENU_ROW_HEIGHT = 24,
  MENU_RULE_ALPHA = 0.35,
  -- The header glyphs are ASCII named constants (the pack's font carries no
  -- guaranteed ellipsis or multiplication sign); the close stays the shipped x.
  GLYPH_RAIL_CLOSED = ">",
  GLYPH_RAIL_OPEN = "<",
  GLYPH_CLOSE = "x",
  -- Card 4 bottom tab band (Q6): 32px under the composer, inside the
  -- conversation column; the rail keeps its full height beside it.
  TAB_BAR_HEIGHT = 32,
  TAB_HEIGHT = 24,
  TAB_INNER_GAP = 4,
  TAB_PAD_X = 12,
  TAB_UNDERLINE = 2,
  TAB_LABEL_SIZE = 11,
  TAB_PILL_SIZE = 16,
  TAB_COUNT = 3,
  GLYPH_CHANNELS_PICK = "+",
  TAB_LABELS = { whispers = "Whispers", groups = "Groups", channels = "Channels" },
  -- §2.1 rail caption per tab: the Whispers tab's rail is the contacts list,
  -- so its caption is "Contacts", never the tab's own label "Whispers".
  RAIL_CAPTIONS = { whispers = "Contacts", groups = "Groups", channels = "Channels" },
  TAB_ORDER = { "whispers", "groups", "channels" },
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
  -- Bundle B: the composer emoji button (32 wide, box height) and its
  -- grid palette above the footer: 8 columns of 28px cells, a 24px
  -- header row and 8px padding on the pack's Carbon spacing.
  EMOJI_BUTTON_WIDTH = 32,
  EMOJI_CELL = 28,
  EMOJI_PAD = 8,
  EMOJI_HEADER_HEIGHT = 24,
  EMOJI_GLYPH_SIZE = 16,
  -- Composer extras: the Quick-replies button (48 wide, box height, left of
  -- the emoji button) and its cursor-anchored menu; the reaction line under
  -- a bubble (4px gap, one 14px meta row, like the Seen line).
  QUICK_BUTTON_WIDTH = 48,
  QUICK_MENU_WIDTH = 220,
  REACTION_GAP = 4,
  REACTION_HEIGHT = 14,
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
  BADGE_WIDTH = 16,
  BADGE_HEIGHT = 16,
  HEADER_BUTTON_HEIGHT = 24,
  HEADER_BUTTON_GAP = 4,
  HEADER_PAD_X = 12,
  HEADER_TITLE_SIZE = 13,
  LABEL_SIZE = 11,
  BODY_SIZE = 12,
  BUTTON_CLOSE_WIDTH = 24,
  -- The new-target strip anchors in the column: width = columnWidth - 2 x
  -- TRANSCRIPT_PAD, height TARGET_HEIGHT 32 (was 30 — the off-Carbon value the
  -- Layout B pass fixes).
  TARGET_HEIGHT = 32,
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

local function isFiniteNumber(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function clampNumber(v, lo, hi, default)
  local n = tonumber(v)
  if not isFiniteNumber(n) then
    n = default
  end
  if n == nil then
    n = 0
  end
  if n < lo then n = lo end
  if n > hi then n = hi end
  return n
end

-- ── Layout B geometry helpers (§2.5, §3.1) ───────────────────────────────────
-- screenH is UI units (UIParent:GetHeight()), not pixels: at retail auto UI
-- scale on a 1080p screen UIParent is ~768 tall, so the 85% cap lands at ~652
-- and the 560 default fits under it. A headless host with no UIParent (a spec)
-- falls back to WINDOW_DEFAULT_HEIGHT, so the pure function is deterministic.
function Win.ScreenHeight()
  local parent = rawget(_G, "UIParent")
  if type(parent) == "table" and type(parent.GetHeight) == "function" then
    local ok, h = pcall(parent.GetHeight, parent)
    if ok and isFiniteNumber(h) and h > 0 then
      return h
    end
  end
  return M.WINDOW_DEFAULT_HEIGHT
end

function Win.MaxHeight(screenH)
  local h = tonumber(screenH)
  if not isFiniteNumber(h) or h <= 0 then
    h = Win.ScreenHeight()
  end
  return math.max(M.WINDOW_MIN_HEIGHT, math.floor(h * M.WINDOW_MAX_HEIGHT_FRACTION))
end

-- The rail's share of the window: 221 (rail + hairline) open, 0 closed.
function Win.RailPart(open)
  if open == false then
    return 0
  end
  return M.RAIL_WIDTH + M.RAIL_DIVIDER
end

-- 420 closed / 641 open — the width the column plus its rail asks for.
function Win.WindowDefaultWidth(open)
  return M.COLUMN_WIDTH + Win.RailPart(open ~= false)
end

-- 360 closed / 581 open — the resizable floor, tracking the rail.
function Win.WindowMinWidth(open)
  return M.COLUMN_MIN_WIDTH + Win.RailPart(open ~= false)
end

-- The ONE width decision (Layout B Defect 2, Dec 28 2026): a window is EXACTLY
-- its conversation column plus the rail part (221 open / 0 closed); the column
-- is clamped into [COLUMN_MIN_WIDTH, WINDOW_MAX_WIDTH - railPart]. Pure and
-- headless-testable; returns the outer width and the column it lands on.
function Win.WindowWidthFor(columnWidth, railOpen)
  local part = Win.RailPart(railOpen ~= false)
  local col = clampNumber(columnWidth, M.COLUMN_MIN_WIDTH, M.WINDOW_MAX_WIDTH - part,
    M.COLUMN_WIDTH)
  return col + part, col
end

-- The header's left cluster: the thread header always belongs to the
-- conversation — rail closed it starts after the toggle (40); rail open it
-- starts at the column's left edge (233).
function Win.ThreadLeft(open)
  if open == false then
    return M.HEADER_PAD_X + M.HEADER_TOGGLE_WIDTH + M.HEADER_BUTTON_GAP
  end
  return M.RAIL_WIDTH + M.RAIL_DIVIDER + M.HEADER_PAD_X
end

-- The window's right edge as the client reports it (nil when the host cannot
-- measure) — the fixed edge the rail toggle holds still.
local function frameRight(f)
  local ok, right = call(f, "GetRight")
  if ok and isFiniteNumber(right) then
    return right
  end
  return nil
end

-- ── The one-time saved-state migration (§2.5) ────────────────────────────────
-- A Layout B window is <= 960 wide and <= 85% of the screen tall, so a
-- previously saved 900x560 / contactsWidth 300 table is read through this pure
-- seam: the RAW MightiePackWhisperCharDB.window table (or nil) is mutated in
-- place and returned. It is the ONLY writer of railOpen and layoutVersion —
-- Enable step 3a calls it on the raw table BEFORE FillCharacterDefaults can
-- fill a nil over it, and ensureFrame calls it again idempotently before
-- sizing.
--   layoutVersion absent / < 2 => migrate: width RESET to the Layout B default
--     for the rail state (641 open / 420 closed; there is no honest mapping
--     from a 900px two-pane width to a 420px column, so an upgraded account is
--     not clamped to the cap); railOpen = contactsCollapsed ~= true (the old
--     collapsed 46px strip is the new closed drawer, otherwise open);
--     contactsWidth / contactsCollapsed dropped; height clamped.
--   layoutVersion >= 2 => kept; width re-clamped to [min, 960]; height
--     clamped; railOpen = railOpen ~= false.
-- Nothing throws on a hand-edited save: every numeric read is tonumber plus a
-- finiteness test, every clamp is math.min/max on numbers, the anchor fields
-- are only type-guarded.
function Win.NormalizeWindowState(state, screenH)
  if type(state) ~= "table" then
    state = {}
  end
  local maxH = Win.MaxHeight(screenH)
  local version = tonumber(state.layoutVersion)
  if not isFiniteNumber(version) then
    version = 0
  end
  local railOpen
  if version < M.LAYOUT_VERSION then
    railOpen = state.contactsCollapsed ~= true
    state.contactsWidth = nil
    state.contactsCollapsed = nil
    state.layoutVersion = M.LAYOUT_VERSION
    state.railOpen = railOpen
    state.width = Win.WindowDefaultWidth(railOpen)
  else
    railOpen = state.railOpen ~= false
    state.railOpen = railOpen
    state.layoutVersion = M.LAYOUT_VERSION
    state.width = clampNumber(state.width, Win.WindowMinWidth(railOpen),
      M.WINDOW_MAX_WIDTH, Win.WindowDefaultWidth(railOpen))
  end
  state.height = clampNumber(state.height, M.WINDOW_MIN_HEIGHT, maxH,
    math.min(M.WINDOW_DEFAULT_HEIGHT, maxH))
  if type(state.anchorPoint) ~= "string" then
    state.anchorPoint = "CENTER"
  end
  if type(state.relativePoint) ~= "string" then
    state.relativePoint = state.anchorPoint
  end
  state.x = isFiniteNumber(tonumber(state.x)) and tonumber(state.x) or 0
  state.y = isFiniteNumber(tonumber(state.y)) and tonumber(state.y) or 0
  return state
end

-- Is the saved rail open? Absent (a fresh/unmigrated character) reads as open
-- — the fresh-character default, so the contacts list is discoverable.
function Win.RailOpen()
  local state = activeState()
  if type(state) == "table" and state.railOpen == false then
    return false
  end
  return true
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

-- The Layout B relayout math (§2.5, §3.2):
--   railPart       = railOpen and (RAIL_WIDTH + RAIL_DIVIDER) or 0   (221 / 0)
--   columnWidth    = width - railPart            (the conversation column)
--   contactsHeight = height - TOP_BAR_HEIGHT
--   threadHeight   = contentHeight - composerHeight - RAIL_DIVIDER
--   threadWidth    = columnWidth - scrollCueGutter (the bubble column)
-- state.composerLines is the composer's visible line count (Win.ComposerLineCount
-- clamped to 1..COMPOSER_MAX_LINES): the footer grows COMPOSER_LINE_HEIGHT per
-- extra line and the well gives up exactly that much, so the outer frame and
-- the rail never move. At the WINDOW_MIN_HEIGHT floor (320) three lines leave
-- threadHeight = 288 - 84 - 1 = 203; the math.max guards below are a belt-and-
-- braces floor for a height below the minimum, never reached in the window.
-- Defence in depth (§2.5): this function clamps everything it is handed — width
-- into [windowMinWidth(railOpen), 960], height into [320, maxH], railOpen
-- default true — so a hand-edited or half-migrated SavedVariables table can
-- never lay out a frame wider than the cap even if the migration were skipped.
function Win.CalculateLayout(state, width, height)
  state = type(state) == "table" and state or {}
  local railOpen = state.railOpen ~= false
  local railPart = Win.RailPart(railOpen)
  local railWidth = railOpen and M.RAIL_WIDTH or 0
  local maxH = Win.MaxHeight()
  local w = clampNumber(width, Win.WindowMinWidth(railOpen), M.WINDOW_MAX_WIDTH,
    Win.WindowDefaultWidth(railOpen))
  local h = clampNumber(height, M.WINDOW_MIN_HEIGHT, maxH,
    math.min(M.WINDOW_DEFAULT_HEIGHT, maxH))
  local contactsHeight = h - M.TOP_BAR_HEIGHT
  local contentWidth = w - railPart
  local contentHeight = contactsHeight
  local composerLines = Win.ComposerVisibleLines(state.composerLines)
  local composerExtra = (composerLines - 1) * M.COMPOSER_LINE_HEIGHT
  -- W-01: while a refused send's status line shows under the box the footer
  -- carries one STATUS_LINE_HEIGHT band more and the well gives it up.
  local composerStatus = state.sendStatus == true and M.STATUS_LINE_HEIGHT or 0
  local readOnly = state.readOnly == true
  local composerHeight = M.COMPOSER_HEIGHT + composerExtra + composerStatus
  if composerHeight > contentHeight - M.RAIL_DIVIDER then
    composerHeight = math.max(M.COMPOSER_HEIGHT, contentHeight - M.RAIL_DIVIDER)
  end
  -- The box keeps its 8px top + 8px bottom padding inside the footer: one line
  -- is 48 - 16 = 32, each extra line adds COMPOSER_LINE_HEIGHT to both. The
  -- status band never grows the box — it sits under it.
  local composerEditHeight = M.COMPOSER_EDIT_HEIGHT + composerExtra
  -- Card 4: the column's bottom tab band (32px) sits under the composer;
  -- the well gives it up, the rail keeps its full height beside it.
  local threadHeight = contentHeight - composerHeight - M.RAIL_DIVIDER - M.TAB_BAR_HEIGHT
  if threadHeight < 0 then threadHeight = 0 end
  local contactsListHeight = math.max(0, contactsHeight - M.SEARCH_TOTAL_HEIGHT)
  return {
    width = w,
    height = h,
    railOpen = railOpen,
    railWidth = railWidth,
    railPart = railPart,
    columnWidth = contentWidth,
    windowMaxWidth = M.WINDOW_MAX_WIDTH,
    maxHeight = maxH,
    contactsWidth = railWidth,
    contactsHeight = contactsHeight,
    contentWidth = contentWidth,
    contentHeight = contentHeight,
    composerHeight = composerHeight,
    composerLines = composerLines,
    composerEditHeight = composerEditHeight,
    composerStatusHeight = composerStatus,
    tabBarHeight = M.TAB_BAR_HEIGHT,
    readOnly = readOnly,
    threadHeight = threadHeight,
    -- The transcript's own column: the conversation column minus the scroll
    -- cue's gutter, so a right-hand bubble never sits under the cue.
    threadWidth = math.max(40, contentWidth - T.size.scrollCueGutter),
    searchTotalHeight = M.SEARCH_TOTAL_HEIGHT,
    contactsListHeight = contactsListHeight,
    -- The rail's row width: the rail minus the scroll cue's gutter.
    railRowWidth = math.max(40, railWidth - T.size.scrollCueGutter),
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

-- Bundle A-2: the displayed name of a conversation — its nickname when set,
-- else the display name (BattleTag #number folded by the existing rule). The
-- real name stays reachable: the header's second line leads with it and a rail
-- row's hover tooltip names it. Returns display, real, nickname.
function Win.ContactNickname(conversation)
  local nickname = type(conversation) == "table" and conversation.nickname or nil
  if type(nickname) ~= "string" then
    return nil
  end
  local trimmed = string.match(nickname, "^%s*(.-)%s*$")
  if trimmed == nil or trimmed == "" then
    return nil
  end
  return trimmed
end

function Win.ContactDisplayName(conversation, clashes)
  local raw = type(conversation) == "table"
    and (conversation.displayName or conversation.contactDisplayName or conversation.battleTag)
    or nil
  local real = Win.DisplayName(raw or "", clashes)
  local nickname = Win.ContactNickname(conversation)
  return nickname or real, real, nickname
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
-- open (and what /mpw hide is). Painted in textMeta on the panelDeep well
-- (4.77:1) only while nothing is painted. Layout B: "+ New" is now the pencil
-- in the rail's search row (behind the Contacts toggle).
Win.EMPTY_TRANSCRIPT_TEXT =
  "No whispers yet — open Contacts and use the pencil by Search to start one.  /mpw hide toggles whispers in your default chat."

-- Layout B §2.6(1): the rail's own empty state — one centred line in
-- textSecondary 11px on the warm rail pane (6.36:1; textMeta would sit on the
-- 4.5:1 line there), shown only while the rail has zero rows to paint: a fresh
-- character (the rail is open by default with no conversations) or a search
-- that matches nothing. §2.6: "Every state below is painted, not assumed."
Win.EMPTY_RAIL_TEXT = "No chats yet"

-- Card 4 (§2.1) empty-rail copy, per tab.
-- Channels distinguish "joined nothing" from "joined, tracking nothing" (the
-- + checklist is the fix for the second) and "tracking, nothing to list yet"
-- — the old test was row count alone, so a ticked channel whose thread record
-- did not exist yet read "No channels tracked" (P2, live on 55845fe). When the
-- joined list cannot be read, the tracked line stands.
function Win.EmptyRailText()
  local tab = Win.ActiveTab()
  if tab == "groups" then
    return "No group chat yet — guild, party and raid chat will show up here."
  end
  if tab == "channels" then
    local joined = nil
    if type(W.Actions) == "table" and type(W.Actions.JoinedChannels) == "function"
      and type(W.rt) == "table" then
      local ok, names = pcall(W.Actions.JoinedChannels, W.rt)
      if ok and type(names) == "table" then
        joined = names
      end
    end
    if joined ~= nil and #joined == 0 then
      return "You have not joined any channels."
    end
    local rt = W.rt
    local tracked = type(rt) == "table" and type(rt.characterState) == "table"
      and rt.characterState.trackedChannels or nil
    if type(tracked) == "table" and next(tracked) ~= nil then
      return "No channel messages yet."
    end
    return "No channels tracked — use + to pick one."
  end
  return Win.EMPTY_RAIL_TEXT
end

-- Layout B §2.6(1)/(5): the composer's two placeholder lines. With a thread
-- open the empty box invites Enter ("Enter to send"); with no active thread
-- (a fresh character, or the thread vanished from under the selection) Enter
-- is a no-op, so the placeholder reads "No chat selected" instead of
-- promising a send that cannot happen. textMeta 11px on panelDeep.
Win.COMPOSER_PLACEHOLDER = "Enter to send"
Win.COMPOSER_PLACEHOLDER_NO_THREAD = "No chat selected"

-- ── The class-colour rule (§5.2) ─────────────────────────────────────────────
-- The header name is painted in the class colour ONLY when that class colour
-- clears 4.5:1 on the header base (the pack's warm panel, `windowBg`). Measured
-- on the client's RAID_CLASS_COLORS: Death Knight (#C41E3A 3.13), Shaman
-- (#0070DD 3.80) and Demon Hunter (#A330C9 3.34) fall under the floor and the
-- name falls back to the warm cream tier — the class icon still carries the
-- class. Evoker (#33937F 4.90) passes. One function so the rail row can adopt
-- the rule later (§8.1). Returns r, g, b or nil (→ the cream fallback).
local CLASS_HEADER_BASE = "windowBg"
local CLASS_HEADER_FLOOR = 4.5

local function luminance(r, g, b)
  local function lin(c)
    if c <= 0.03928 then
      return c / 12.92
    end
    return ((c + 0.055) / 1.055) ^ 2.4
  end
  return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
end

function Win.ContrastRatio(r1, g1, b1, r2, g2, b2)
  local l1 = luminance(r1, g1, b1)
  local l2 = luminance(r2, g2, b2)
  local hi, lo = math.max(l1, l2), math.min(l1, l2)
  return (hi + 0.05) / (lo + 0.05)
end

function Win.ClassHeaderColor(classTag)
  local r, g, b = T.ClassColor(classTag)
  if r == nil then
    return nil
  end
  local br, bg, bb = T.R(CLASS_HEADER_BASE)
  if Win.ContrastRatio(r, g, b, br, bg, bb) < CLASS_HEADER_FLOOR then
    return nil
  end
  return r, g, b
end
Win.CLASS_HEADER_BASE = CLASS_HEADER_BASE

-- Card 4 (§5.2): the transcript speaker name's class colour, judged on
-- panelDeep (the well), not the header base. Class colour when it clears
-- 4.5:1, hearthCream below the floor, textPrimary when the class is unknown.
-- Returns r, g, b.
function Win.ClassWellColor(classTag)
  local r, g, b = T.ClassColor(classTag)
  if r == nil then
    local tr, tg, tb = T.R("textPrimary")
    return tr, tg, tb
  end
  local br, bg, bb = T.R("panelDeep")
  if Win.ContrastRatio(r, g, b, br, bg, bb) < 4.5 then
    local hr, hg, hb = T.R("hearthCream")
    return hr, hg, hb
  end
  return r, g, b
end

-- Card 4 tab geometry (§3): computed, never literal. 122 at the 420
-- default, 102 at the 360 floor, 228 at the 739 column cap.
function Win.TabWidth(columnWidth)
  local column = tonumber(columnWidth) or M.COLUMN_WIDTH
  return math.floor((column - 2 * M.TAB_PAD_X - M.SEND_RIGHT_INSET - 2 * M.TAB_INNER_GAP) / M.TAB_COUNT)
end

function Win.TabLeft(index, columnWidth, columnLeft)
  local left = tonumber(columnLeft) or 0
  return left + M.TAB_PAD_X + (index - 1) * (Win.TabWidth(columnWidth) + M.TAB_INNER_GAP)
end

-- The active bottom tab ("whispers" | "groups" | "channels"), fill-only-nil
-- on MightiePackWhisperCharDB.activeTab.
function Win.ActiveTab()
  local rt = W.rt
  local char = type(rt) == "table" and rt.characterState or nil
  local tab = type(char) == "table" and char.activeTab or nil
  if tab == "groups" or tab == "channels" then
    return tab
  end
  return "whispers"
end

local function tabFamily(tab)
  if tab == "groups" then
    return "group"
  end
  if tab == "channels" then
    return "channel"
  end
  return "whisper"
end

local function isTab(tab)
  return tab == "whispers" or tab == "groups" or tab == "channels"
end

-- The tab a conversation belongs to: the inverse of tabFamily. A key's family
-- is authoritative (Identity.FamilyOfKey), so a whisper, group thread and
-- channel thread each belong to exactly one tab.
local function tabForFamily(family)
  if family == "group" then
    return "groups"
  end
  if family == "channel" then
    return "channels"
  end
  return "whispers"
end

local function familyOfKey(key)
  if Identity ~= nil and type(Identity.FamilyOfKey) == "function" then
    return Identity.FamilyOfKey(key)
  end
  return "whisper"
end

-- The tab a conversation key belongs to ("whispers" | "groups" | "channels").
function Win.TabForKey(key)
  return tabForFamily(familyOfKey(key))
end

-- Each tab remembers its own active key: char.activeKeyByTab[tab] -> key.
-- The table is created lazily on the character DB (saved shape: a plain
-- map of tab name to conversation key) so an older save needs no migration.
local function activeKeysByTab(char)
  if type(char) ~= "table" then
    return nil
  end
  if type(char.activeKeyByTab) ~= "table" then
    char.activeKeyByTab = {}
  end
  return char.activeKeyByTab
end

-- Forget `key` wherever it is remembered: the current-tab mirror
-- (activeConversationKey) and every tab slot that names it. Used when the
-- conversation is deleted, removed by retention, or marked unread.
local function forgetActiveKey(char, key)
  if type(char) ~= "table" then
    return false
  end
  local forgot = false
  if char.activeConversationKey == key then
    char.activeConversationKey = nil
    forgot = true
  end
  if type(char.activeKeyByTab) == "table" then
    for tab, remembered in pairs(char.activeKeyByTab) do
      if remembered == key then
        char.activeKeyByTab[tab] = nil
        forgot = true
      end
    end
  end
  return forgot
end

-- Remember `key` as the current tab's selection: the per-tab slot plus the
-- activeConversationKey mirror the rest of the module reads. Called only for
-- a key whose family matches the active tab (Win.Select brings the key's own
-- tab forward first).
local function rememberActiveKey(char, tab, key)
  if type(char) ~= "table" then
    return false
  end
  local keys = activeKeysByTab(char)
  if keys ~= nil then
    keys[tab] = key
  end
  char.activeConversationKey = key
  return true
end

-- The most recently active conversation key in one family (or nil).
-- An untracked channel has no row on the Channels tab, so it is never that
-- tab's selection either.
function Win.MostRecentKeyForTab(tab)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return nil
  end
  local want = tabFamily(tab)
  local bestKey, bestAt, bestName = nil, nil, nil
  Store.ForEachConversation(rt.store, function(key, conversation)
    if type(conversation) == "table" then
      local family = familyOfKey(key)
      local eligible = family == want
      if eligible and family == "channel" then
        local baseName = conversation.channelBaseName
        if type(baseName) ~= "string" and Identity ~= nil
          and type(Identity.CHANNEL_PREFIX) == "string" then
          baseName = string.sub(key, #Identity.CHANNEL_PREFIX + 1)
        end
        eligible = Win.IsChannelTracked(baseName)
      end
      if eligible then
        local at = tonumber(conversation.lastActivityAt) or 0
        local name = tostring(conversation.title or conversation.displayName
          or conversation.contactDisplayName or conversation.battleTag or key)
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
    end
  end)
  return bestKey
end

-- Switch the active tab: persist, clear the search, restore that tab's OWN
-- remembered thread (or its most recent one on a first visit / its empty
-- state), repaint. Never disabled, works in combat.
function Win.SelectTab(tab)
  if not isTab(tab) then
    return false
  end
  local rt = W.rt
  local char = type(rt) == "table" and type(rt.characterState) == "table"
    and rt.characterState or nil
  if char ~= nil then
    char.activeTab = tab
  end
  Win.ClearSearch()
  local keys = activeKeysByTab(char)
  local key = keys ~= nil and keys[tab] or nil
  if key ~= nil and (type(rt.store) ~= "table" or Store.Find(rt.store, key) == nil) then
    -- The remembered thread is gone (deleted, evicted, or a draft that never
    -- got a line): this tab shows its most recent thread instead.
    keys[tab] = nil
    key = nil
  end
  if key == nil then
    key = Win.MostRecentKeyForTab(tab)
  end
  if key ~= nil then
    Win.Select(key, true)
  else
    if char ~= nil then
      char.activeConversationKey = nil
      if keys ~= nil then
        keys[tab] = nil
      end
    end
    Win.RequestRefresh("tab")
  end
  return true
end

-- Tab unread: the family's summed unreadCount (channels count mentions
-- only — the store already applies that rule).
function Win.TabUnread(tab)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return 0
  end
  local want = tabFamily(tab)
  local total = 0
  Store.ForEachConversation(rt.store, function(key, conversation)
    if type(conversation) == "table" then
      local family = "whisper"
      if Identity ~= nil and type(Identity.FamilyOfKey) == "function" then
        family = Identity.FamilyOfKey(key)
      end
      if family == want then
        local unread = tonumber(conversation.unreadCount) or 0
        if unread > 0 then
          total = total + unread
        end
      end
    end
  end)
  return total
end

-- A thread's header title (Actions.ThreadOf when available, else the
-- record's title + identity). nil for whisper conversations.
function Win.ThreadTitle(conversation)
  if type(conversation) ~= "table" then
    return nil
  end
  if conversation.family ~= "group" and conversation.family ~= "channel" then
    return nil
  end
  local title = type(conversation.title) == "string" and conversation.title ~= "" and conversation.title or nil
  if title == nil then
    title = conversation.family == "channel" and (conversation.channelBaseName or "Channel") or "Group"
  end
  if conversation.family == "group" and (conversation.title == "Guild" or conversation.title == "Officer")
    and type(conversation.guildName) == "string" and conversation.guildName ~= "" then
    title = title .. " — " .. conversation.guildName
  end
  return title
end

-- A thread row's preview: "<Speaker>: <text>" from the newest incoming line.
function Win.ThreadPreview(conversation)
  if type(conversation) ~= "table" then
    return ""
  end
  if type(conversation.lastPreview) == "string" and conversation.lastPreview ~= "" then
    return conversation.lastPreview
  end
  if type(conversation.lastIncomingPreview) == "string" and conversation.lastIncomingPreview ~= "" then
    local sender = type(conversation.lastIncomingSender) == "string" and conversation.lastIncomingSender or ""
    if sender ~= "" then
      return sender .. ": " .. conversation.lastIncomingPreview
    end
    return conversation.lastIncomingPreview
  end
  return ""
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
-- Seen receipts are 1-to-1 whispers only (§2.3: a group/channel thread has
-- no Seen line). A conversation whose key is known and is not a whisper key
-- never takes a read marker; an unknown key (no Identity, or a record built
-- without a conversationKey) keeps the pre-Card-4 behaviour.
local function isWhisperConversation(conversation)
  if type(conversation) ~= "table" or type(conversation.conversationKey) ~= "string" then
    return true
  end
  if Identity == nil or type(Identity.FamilyOfKey) ~= "function" then
    return true
  end
  return Identity.FamilyOfKey(conversation.conversationKey) == "whisper"
end

function Win.ReadMarkerIndex(conversation)
  if type(conversation) ~= "table" or type(conversation.messages) ~= "table" then
    return nil
  end
  if not isWhisperConversation(conversation) then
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
-- Composer extras: a message's reactions as a paint-ready list
-- ({ sender, key, text }), sorted by sender so the line is stable across
-- paints. Only wire keys Emoji.ByKey knows resolve to a glyph.
local function reactionsOf(message)
  if type(message) ~= "table" or type(message.reactions) ~= "table" then
    return nil
  end
  local senders = {}
  for sender, key in pairs(message.reactions) do
    if type(sender) == "string" and type(key) == "string" and Emoji ~= nil
      and type(Emoji.ByKey) == "function" and Emoji.ByKey(key) ~= nil then
      senders[#senders + 1] = sender
    end
  end
  if #senders == 0 then
    return nil
  end
  table.sort(senders)
  local out = {}
  for _, sender in ipairs(senders) do
    local entry = Emoji.ByKey(message.reactions[sender])
    out[#out + 1] = { sender = sender, key = message.reactions[sender], text = entry.text }
  end
  return out
end

-- The reaction line's text: "♥ Alice  ★ You", aligned to the bubble's side.
-- The local player's own reaction renders as "You" (matching the
-- storage identity: full name when known, else the first name); a
-- peer's reaction keeps the sender name — including a peer who
-- shares the local player's first name.
local function isOwnReactionSender(sender)
  local rt = type(W) == "table" and W.rt or nil
  if type(rt) ~= "table" or type(sender) ~= "string" then
    return false
  end
  local own = type(rt.localPlayerFullName) == "string" and rt.localPlayerFullName ~= ""
    and rt.localPlayerFullName or rt.localPlayerName
  if type(own) ~= "string" then
    return false
  end
  local okA, a = pcall(string.lower, (string.gsub(sender, "^%s+", ""):gsub("%s+$", "")))
  local okB, b = pcall(string.lower, (string.gsub(own, "^%s+", ""):gsub("%s+$", "")))
  return okA and okB and b ~= "" and a == b
end

local function reactionsText(reactions)
  if type(reactions) ~= "table" or #reactions == 0 then
    return nil
  end
  local parts = {}
  for _, reaction in ipairs(reactions) do
    local label = isOwnReactionSender(reaction.sender) and "You" or reaction.sender
    parts[#parts + 1] = reaction.text .. " " .. label
  end
  return table.concat(parts, "  ")
end
Win.ReactionsText = reactionsText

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
  -- True Seen receipts (Comm.lua), resolved ONCE per thread rather than per
  -- row. The rule, stated where it is applied:
  --   * confirmed pack peer + trueSeenReceipts on  → true receipts replace the
  --     local inference: the ack (message.seenAt, stamped by Comm.MarkSeen) is
  --     that contact's Seen line, and with no ack there is no Seen line (not a
  --     guessed time);
  --   * trueSeenReceipts off                      → both halves are off: a
  --     peer's ack is ignored (Comm.MarkSeen refuses it too) and the contact
  --     keeps today's local-inference Seen, exactly like a non-pack contact;
  --   * contact without the pack                  → today's local inference.
  local receiptsOn = commCall("ReceiptsAllowed", W.rt) == true
  local trueReceipts = receiptsOn and commPeer(W.rt, conversation.conversationKey)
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
      -- True Seen receipts (Comm.lua): with the toggle on a pack peer's
      -- acknowledgement (message.seenAt, stamped by Comm.MarkSeen) is the Seen
      -- line for that contact and the local inference is NOT used — a peer
      -- that has not acknowledged yet shows no Seen line rather than a guessed
      -- time. With the toggle off the ack is ignored and the local inference
      -- (conversation.lastIncomingAt, derived for the answered line) is shown,
      -- exactly as for a contact without the pack.
      local inferredSeen = (index == markerIndex) and tonumber(conversation.lastIncomingAt) or nil
      local receiptSeenAt = receiptsOn and tonumber(message.seenAt) or nil
      local seenAt
      if not isWhisperConversation(conversation) then
        -- Group / channel threads paint no Seen line at all (§2.3): neither
        -- a true receipt nor the local inference applies to a thread.
        seenAt = nil
        receiptSeenAt = nil
      elseif trueReceipts then
        seenAt = receiptSeenAt
      else
        seenAt = receiptSeenAt or inferredSeen
      end
      rows[#rows + 1] = {
        index = index,
        id = message.id,
        -- Composer extras (B1): the shared wire id rides beside the local
        -- id so a reaction can name the line on the peer's client too.
        wireId = message.wireId,
        kind = isSystem and "system" or "bubble",
        direction = direction,
        text = tostring(message.text or ""),
        sender = sender,
        classTag = (direction == "in") and classTag or nil,
        bubbleClassTag = bubbleClassTag,
        time = Win.FormatClock(message.sentAt),
        sentAt = tonumber(message.sentAt),
        seenAt = seenAt,
        seenReceipt = receiptSeenAt ~= nil,
        -- Bundle A-2: the character that sent an outgoing line (the store is
        -- account-wide; Ingest.BuildMessage writes senderName = the local
        -- player's name at send time), so the Seen line names it.
        senderName = direction == "out" and type(message.senderName) == "string"
          and message.senderName ~= "" and message.senderName or nil,
        delivery = message.delivery,
        blockedReason = message.blockedReason,
        actions = Win.DeliveryActions(message.delivery),
        -- Card 4: the stored mention flag (paint-time highlight only).
        mention = message.mention == true,
        -- Composer extras: reactions stored on the message by Comm.lua
        -- (message.reactions[sender] = wire key). Resolved to glyphs here
        -- so the paint pass only draws; a key this client does not know
        -- (a peer's newer set) renders as nothing, never a guessed glyph.
        reactions = reactionsOf(message),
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

-- The rail's rows for `query`, already sorted: one entry per conversation
-- with the display fields the rows paint. Card 4: one rail, three lists —
-- the active tab's family only.
function Win.BuildEntries(rt, query)
  local entries = {}
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return entries
  end
  local want = tabFamily((type(rt.characterState) == "table" and rt.characterState.activeTab) or Win.ActiveTab())
  local clashes = Win.CollectClashingBattleTags(rt.store)
  local trimmed = type(query) == "string" and string.match(query, "^%s*(.-)%s*$") or ""
  Store.ForEachConversation(rt.store, function(key, conversation)
    if type(conversation) ~= "table" then
      return
    end
    local family = "whisper"
    if Identity ~= nil and type(Identity.FamilyOfKey) == "function" then
      family = Identity.FamilyOfKey(key)
    end
    if family ~= want then
      return
    end
    if family ~= "whisper" then
      -- Q1 opt-in: an untracked channel keeps its stored record but drops
      -- out of the rail (untick = stop capture AND hide the row, §2.1).
      if family == "channel" and not Win.IsChannelTracked(
        conversation.channelBaseName or string.sub(key, #Identity.CHANNEL_PREFIX + 1)) then
        return
      end
      -- Thread row: title, "<Speaker>: <text>" preview, no class icon.
      local title = Win.ThreadTitle(conversation) or conversation.channelBaseName or key
      local preview = Win.ThreadPreview(conversation)
      if matchesQuery(title, trimmed) or matchesQuery(conversation.channelBaseName, trimmed)
        or matchesQuery(conversation.guildName, trimmed) or matchesQuery(preview, trimmed) then
        entries[#entries + 1] = {
          key = key,
          conversation = conversation,
          displayName = title,
          realName = title,
          nickname = nil,
          preview = preview,
          lastActivityAt = tonumber(conversation.lastActivityAt) or 0,
          unread = tonumber(conversation.unreadCount) or 0,
          status = Win.StatusGlyph(conversation),
          pinned = conversation.pinned == true,
          sortOrder = tonumber(conversation.sortOrder) or 0,
          classTag = nil,
          needsResolution = false,
        }
      end
      return
    end
    local displayName, realName, nickname = Win.ContactDisplayName(conversation, clashes)
    if displayName == "" then displayName = tostring(key) end
    -- The query matches what the row shows (its displayed name) or the
    -- contact's own identity — the raw name and BattleTag it was derived
    -- from — so "sam#1234" finds a Sam whose row reads "Sam". An empty
    -- query matches everything (matchesQuery's first line).
    local identity = conversation.displayName or conversation.contactDisplayName
      or conversation.battleTag
    if matchesQuery(displayName, trimmed) or matchesQuery(identity, trimmed)
      or matchesQuery(nickname, trimmed)
      or matchesQuery(conversation.battleTag, trimmed) then
      entries[#entries + 1] = {
        key = key,
        conversation = conversation,
        displayName = displayName,
        realName = realName,
        nickname = nickname,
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

activeState = function()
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

-- The active key resolves against the ACTIVE TAB only: each tab keeps its own
-- remembered key (char.activeKeyByTab[tab]), and a key from another tab's
-- family is never returned — the tab shows its empty state instead. A
-- character saved before the per-tab map (only activeConversationKey set)
-- still resolves while its family matches the active tab.
function Win.ActiveKey()
  local rt = W.rt
  local char = type(rt) == "table" and rt.characterState or nil
  if type(char) ~= "table" or type(rt.store) ~= "table" then
    return nil
  end
  local tab = Win.ActiveTab()
  local keys = type(char.activeKeyByTab) == "table" and char.activeKeyByTab or nil
  local key = keys ~= nil and keys[tab] or nil
  if type(key) ~= "string" then
    key = nil
    local legacy = char.activeConversationKey
    if type(legacy) == "string" and tabForFamily(familyOfKey(legacy)) == tab then
      key = legacy
    end
  end
  if key == nil then
    return nil
  end
  if tabForFamily(familyOfKey(key)) ~= tab then
    -- A stale cross-family key: the tab has no selected thread.
    if keys ~= nil then
      keys[tab] = nil
    end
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

-- ── Moderation: the block list's read-only notice ───────────────────────────
Win.BLOCKED_NOTICE = "Blocked — unblock this player to chat."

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

-- ── Cross-character history read-only (Bundle A-2) ──────────────────────────
-- Whisper threads are shared across the account; a thread keyed to ANOTHER of
-- the player's characters (the `<profileId>::…` key family, or a record whose
-- ownerProfileId names someone else — Identity's rule) is viewable but
-- read-only: the original's line, the composer unusable, Send refused.
Win.READ_ONLY_NOTICE = "Another character's history — read-only."

-- The read-only marker for a thread, or nil when it is shared / the player's
-- own. Fail closed: an unreadable key reads as not foreign.
function Win.ReadOnlyNotice(key)
  local rt = W.rt
  if type(rt) ~= "table" or key == nil then
    return nil
  end
  -- Card 4: threads are read-only by membership (Actions.ThreadReadOnly).
  if Identity ~= nil and type(Identity.FamilyOfKey) == "function"
    and Identity.FamilyOfKey(key) ~= "whisper" then
    local Actions = W.Actions
    if type(Actions) == "table" and type(Actions.ThreadNotice) == "function" then
      local ok, notice = pcall(Actions.ThreadNotice, rt, key)
      if ok then
        return notice
      end
    end
    return nil
  end
  local conversation = type(rt.store) == "table" and Store.Find(rt.store, key) or nil
  -- Moderation: a blocked player's thread is marked blocked / read-only until
  -- unblocked (the block list itself is the stored state — no record field to
  -- go stale).
  local Moderation = W.Moderation
  if type(Moderation) == "table" and type(Moderation.IsConversationBlocked) == "function" then
    local okBlock, blocked = pcall(Moderation.IsConversationBlocked, rt, key, conversation)
    if okBlock and blocked then
      return Win.BLOCKED_NOTICE
    end
  end
  if type(Identity) ~= "table" or type(Identity.IsForeignCharacterConversation) ~= "function" then
    return nil
  end
  local ok, foreign = pcall(Identity.IsForeignCharacterConversation, key, conversation,
    rt.localProfileId)
  if ok and foreign then
    return Win.READ_ONLY_NOTICE
  end
  return nil
end

function Win.ActiveReadOnlyNotice()
  return Win.ReadOnlyNotice(Win.ActiveKey())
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
-- Bundle B: nil-safe behaviour-setting reads. A missing key (an old
-- save, or a harness that built the runtime by hand) falls back to the
-- default, so a toggle never reads as on-or-off by accident.
function Win.Setting(key, default)
  local rt = W.rt
  local settings = type(rt) == "table" and type(rt.accountState) == "table"
    and rt.accountState.settings or nil
  if type(settings) == "table" and settings[key] ~= nil then
    return settings[key]
  end
  return default
end

function Win.SettingOn(key, default)
  return Win.Setting(key, default) == true
end

function Win.FocusComposer()
  -- Focus is never urgent, and the pack keeps caret state out of combat
  -- (A10 clears it at combat start): under lockdown the call is skipped
  -- outright rather than risk a protected-call refusal on the open path.
  -- The player can always click into the box; a click is the client's own
  -- focus handling, not ours.
  if combatBlocksPropagation() then
    return
  end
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

-- The comm channel's "typing…" word (Comm.lua) lives on a receiver TTL. The
-- window's OnUpdate calls this: when a signal has expired, the expired entry
-- is dropped and the window marks one refresh, so the word leaves the header
-- and the rail even when nothing else dirties the window. Returns true when
-- it pruned something.
function Win.UpdateTypingExpiry()
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.commTyping) ~= "table" then
    return false
  end
  local now = nowOf(rt)
  local expired = false
  for key, expiresAt in pairs(rt.commTyping) do
    if type(expiresAt) == "number" and expiresAt <= now then
      rt.commTyping[key] = nil
      expired = true
    end
  end
  if expired then
    Win.RequestRefresh("comm")
  end
  return expired
end

-- The comm channel's presence TTL (Comm.lua) is the "(Uses MP)" badge's
-- lifetime. The window's OnUpdate calls this beside the typing prune: when a
-- presence entry has lapsed it is dropped and the window marks one refresh, so
-- the badge leaves "(Uses MP)" for "(Invite)" when the 300 s TTL runs out even
-- though nothing else dirties the window. Returns true when it pruned
-- something.
function Win.UpdatePresenceExpiry()
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.commPresence) ~= "table" then
    return false
  end
  if commCall("PrunePresence", rt) == true then
    Win.RequestRefresh("comm")
    return true
  end
  return false
end

-- Bundle A-2: the /who lookup's own clock. The window's OnUpdate calls this:
-- an answer-less query expires after WINDOW_SECONDS (Who.Tick forgets the
-- name, presence untouched), and a cache entry older than STALE_SECONDS
-- repaints once so the second line leaves the header on its own. Returns true
-- when something expired and marked one refresh.
function Win.UpdateWhoExpiry()
  local rt = W.rt
  if type(rt) ~= "table" and type(W.Who) ~= "table" then
    return false
  end
  if whoCall("Tick", rt) == true or whoCall("HasStaleCache", rt) == true then
    Win.RequestRefresh("who")
    return true
  end
  return false
end

function Win.RequestRefresh(source)
  W._dirty = true
  if W._dirtySource == nil then
    W._dirtySource = tostring(source or "ingest")
  end
  Win.AutoOpen()
  -- Layout B (§2.3): the rail's auto-open check rides the same deferred seam
  -- — it only sets the one railOpen boolean (no rebuild in a handler).
  Win.AutoOpenRail()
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
    -- Card 4: group/channel lines never auto-open the window (snapshot only).
    if Identity ~= nil and type(Identity.FamilyOfKey) == "function"
      and Identity.FamilyOfKey(key) ~= "whisper" then
      W._seen[key] = { id = type(newest) == "table" and newest.id or nil, count = count }
      return
    end
    local id = type(newest) == "table" and newest.id or nil
    local previous = W._seen[key]
    W._seen[key] = { id = id, count = count }
    local previousId = type(previous) == "table" and previous.id or nil
    local previousCount = type(previous) == "table" and (tonumber(previous.count) or 0) or 0
    if id ~= nil and id ~= previousId and count >= previousCount
      and type(newest) == "table" and newest.kind == "user" then
      local allowed = (newest.direction == "in" and wantIn)
        or (newest.direction == "out" and wantOut)
      -- Bundle A-2: a muted thread never auto-opens the window.
      if allowed and Store.IsMuted ~= nil and Store.IsMuted(conversation) then
        allowed = false
      end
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

-- ── Layout B: the rail drawer (§2.2, §2.3, §2.5) ──────────────────────────────
-- The per-conversation unread counts this session has already seen (never
-- saved): the rail auto-opens only on NEW unread on another thread.
function Win.SnapshotUnread()
  W._unreadSeen = {}
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return W._unreadSeen
  end
  Store.ForEachConversation(rt.store, function(key, conversation)
    if type(conversation) == "table" then
      W._unreadSeen[key] = tonumber(conversation.unreadCount) or 0
    end
  end)
  return W._unreadSeen
end

-- The rail auto-opens when a DIFFERENT thread has new unread — never during
-- combat lockdown (§2.3). There is no second queue: the queue IS the store's
-- own unreadCount, re-checked on every refresh and on PLAYER_REGEN_ENABLED. A
-- locked delta is held (no snapshot), so the restore pass opens the rail once
-- combat ends if the unread is still there. A deliberate collapse is honoured
-- until the next new unread (the snapshot equals the counts).
function Win.AutoOpenRail()
  if not Win.IsVisible() then
    return false
  end
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return false
  end
  if Win.RailOpen() then
    Win.SnapshotUnread()
    return false
  end
  local seen = type(W._unreadSeen) == "table" and W._unreadSeen or {}
  W._unreadSeen = seen
  local activeKey = Win.ActiveKey()
  local activeFamily = tabFamily(Win.ActiveTab())
  local pending = false
  Store.ForEachConversation(rt.store, function(key, conversation)
    -- Card 4: the rail auto-open scans only the active tab's family, so a
    -- channel mention never pops the rail while whispers are on screen.
    if type(conversation) == "table" and key ~= activeKey then
      local family = "whisper"
      if Identity ~= nil and type(Identity.FamilyOfKey) == "function" then
        family = Identity.FamilyOfKey(key)
      end
      if family == activeFamily then
        local unread = tonumber(conversation.unreadCount) or 0
        if unread > (tonumber(seen[key]) or 0) then
          pending = true
        end
      end
    end
  end)
  if not pending then
    Win.SnapshotUnread()
    return false
  end
  if type(rt.isChatLocked) == "function" and rt.isChatLocked() then
    return false
  end
  Win.SetRailOpen(true, "auto")
  Win.SnapshotUnread()
  return true
end

-- Re-apply the resize bounds for the current rail state: width
-- [windowMinWidth(railOpen), 960], height [320, 85% of the screen].
function Win.ApplyResizeBounds()
  local f = W.frame
  if type(f) ~= "table" then
    return false
  end
  local railOpen = Win.RailOpen()
  local minW = Win.WindowMinWidth(railOpen)
  local maxW = M.WINDOW_MAX_WIDTH
  local maxH = Win.MaxHeight()
  if type(f.SetResizeBounds) == "function" then
    call(f, "SetResizeBounds", minW, M.WINDOW_MIN_HEIGHT, maxW, maxH)
  else
    call(f, "SetMinResize", minW, M.WINDOW_MIN_HEIGHT)
    if type(f.SetMaxResize) == "function" then
      call(f, "SetMaxResize", maxW, maxH)
    end
  end
  return true
end

-- Open or close the rail drawer — the ONE writer of state.railOpen (toggle,
-- Tab and the auto-open all land here). The window grows / shrinks by the rail
-- part (221) on its LEFT edge so the conversation column stays exactly where
-- it is on screen: the frame's right edge is measured before SetWidth and the
-- anchor's x is shifted by the right-edge delta (∓110.5 at the shipped
-- CENTER/CENTER anchor, ∓221 with a left anchor, 0 with a right one). Closing
-- clears the search so the drawer reopens unfiltered.
function Win.SetRailOpen(open, reason)
  local state = activeState()
  if type(state) ~= "table" then
    return false
  end
  local want = open ~= false
  local was = state.railOpen ~= false
  state.railOpen = want
  state.layoutVersion = M.LAYOUT_VERSION
  local f = W.frame
  if type(f) == "table" and want ~= was then
    local okW, curWidth = call(f, "GetWidth")
    local width = (okW and type(curWidth) == "number") and curWidth
      or Win.WindowDefaultWidth(was)
    local delta = Win.RailPart(want) - Win.RailPart(was)
    local newWidth = clampNumber(width + delta, Win.WindowMinWidth(want), M.WINDOW_MAX_WIDTH,
      Win.WindowDefaultWidth(want))
    -- The bounds for the NEW rail state go on BEFORE the resize: a client whose
    -- SetWidth respects the resize bounds would otherwise clamp the shrink to
    -- the OLD state's floor (Defect 2 follow-through, Dec 28 2026).
    Win.ApplyResizeBounds()
    local rightBefore = frameRight(f)
    call(f, "SetWidth", newWidth)
    local rightAfter = frameRight(f)
    local anchorPoint = type(state.anchorPoint) == "string" and state.anchorPoint or "CENTER"
    local relativePoint = type(state.relativePoint) == "string" and state.relativePoint or anchorPoint
    local x = tonumber(state.x) or 0
    local y = tonumber(state.y) or 0
    if rightBefore ~= nil and rightAfter ~= nil then
      local shift = rightBefore - rightAfter
      if shift ~= 0 then
        local parent = rawget(_G, "UIParent")
        call(f, "ClearAllPoints")
        call(f, "SetPoint", anchorPoint, parent, relativePoint, x + shift, y)
        state.x = x + shift
        state.y = y
      end
    end
    local okW2, frameWidth = call(f, "GetWidth")
    if okW2 and type(frameWidth) == "number" and frameWidth > 0 then
      state.width = frameWidth
    else
      state.width = newWidth
    end
    state.height = tonumber(state.height) or M.WINDOW_DEFAULT_HEIGHT
  end
  if not want then
    -- Closing the rail while the search box holds the filter clears it, so
    -- the drawer reopens unfiltered (§2.2).
    local box = W.searchBox
    if type(box) == "table" then
      call(box, "ClearFocus")
    end
    if type(W._search) == "string" and W._search ~= "" then
      Win.ClearSearch()
    end
  end
  if type(f) == "table" then
    Win.Relayout()
    -- Repaint the header now: the toggle's glyph / caption / pill belong to
    -- the click that flipped them, not to the next frame's flush.
    Win.PaintHeaderThread()
    Win.RequestRefresh(reason or "rail")
  end
  return want
end

-- The rail toggle / Tab land here: flip the one boolean.
function Win.ToggleRail(reason)
  return Win.SetRailOpen(not Win.RailOpen(), reason or "toggle")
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

-- ── The exact-width seam (Layout B Defect 2, Dec 28 2026) ───────────────────
-- The window's total width must be EXACTLY the conversation column + the rail
-- part in every state (first draw, across the toggle, on login with any saved
-- size). The client's own layout cache is the path that broke it: a named,
-- movable frame that StartMoving flagged user-placed has its cached anchor and
-- W/H (the old two-pane 900x560, or a drag-resized 858x687) restored at
-- PLAYER_LOGIN AFTER ensureFrame's SetSize — so the frame came up 900 wide
-- while Win.Relayout read that width and Win.CalculateLayout clamped the layout
-- to the then-current 660 cap, leaving a ~240px empty panel right of the
-- transcript until a rail toggle re-sized the frame. Two layers keep it
-- impossible now:
--   1. ensureFrame / the drag stop call SetUserPlaced(false) so the client's
--      layout cache never owns the frame's geometry (our saved table is the
--      only source of truth);
--   2. Win.Relayout re-asserts the frame's width to the layout's width every
--      pass — whatever put it elsewhere (a cache restore, an opposing anchor
--      pair, a hand-edited save), the frame is set back to column + railPart.
-- Returns true when the width had to change.
function Win.EnforceFrameWidth(f, targetWidth)
  if type(f) ~= "table" or type(targetWidth) ~= "number" or targetWidth <= 0 then
    return false
  end
  local okW, current = call(f, "GetWidth")
  if okW and type(current) == "number" and math.abs(current - targetWidth) < 0.001 then
    return false
  end
  call(f, "SetWidth", targetWidth)
  local okW2, after = call(f, "GetWidth")
  if okW2 and type(after) == "number" and math.abs(after - targetWidth) < 0.001 then
    return true
  end
  -- Still mismatched: an opposing anchor pair fixes the width (a dragged frame,
  -- a layout-cache restore with two points). Collapse to the ONE saved anchor
  -- point, then set the width again.
  local state = activeState() or {}
  local anchorPoint = type(state.anchorPoint) == "string" and state.anchorPoint or "CENTER"
  local relativePoint = type(state.relativePoint) == "string" and state.relativePoint
    or anchorPoint
  local parent = rawget(_G, "UIParent")
  call(f, "ClearAllPoints")
  call(f, "SetPoint", anchorPoint, parent, relativePoint, tonumber(state.x) or 0,
    tonumber(state.y) or 0)
  call(f, "SetWidth", targetWidth)
  return true
end

-- ── Frame build ─────────────────────────────────────────────────────────────
local function setPropagate(frame, flag)
  if type(frame) ~= "table" then
    return
  end
  if frame == W.frame and flag == false then
    W._propagateNeedsRearm = true
  end
  -- SetPropagateKeyboardInput is combat-protected: in combat it raises
  -- ADDON_ACTION_BLOCKED even inside pcall (Theme.Dropdown's lesson).
  -- Check both pkg.InCombat() and InCombatLockdown() (fail closed if either
  -- throws) so lockdown still blocks even when pkg.InCombat is absent.
  if type(pkg.InCombat) == "function" then
    local ok, inCombat = pcall(pkg.InCombat)
    if not ok or inCombat then
      return
    end
  end
  local lockdown = rawget(_G, "InCombatLockdown")
  if type(lockdown) == "function" then
    local ok, locked = pcall(lockdown)
    if not ok or locked == true then
      return
    end
  end
  local ok = call(frame, "SetPropagateKeyboardInput", flag)
  if frame == W.frame and flag == true and ok then
    W._propagateNeedsRearm = nil
  end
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

local function headerButton(parent, label, width, faces, onClick, height, tip)
  -- Transparent at rest (fill alpha 0), but the backdrop still carries its
  -- edge file: without one SetBackdropBorderColor has nothing to paint on and
  -- the hover border would never show in the client.
  local btn = T.Fill(parent, "windowBg", { kind = "Button", edge = "cardLine", alpha = 0 })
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
  btn._tip = type(tip) == "table" and tip or nil
  -- The dropdown's open-state seam (T.Dropdown opts.face): the widget calls
  -- this when its menu opens or closes, and the face takes its active face.
  btn.SetFaceActive = function(self, on)
    self._active = on == true
    paintHeaderButton(self)
    return self._active
  end
  if type(onClick) == "function" then
    call(btn, "SetScript", "OnClick", onClick)
  end
  call(btn, "SetScript", "OnEnter", function(self)
    self._hover = true
    paintHeaderButton(self)
    if type(self._tip) == "table" and type(T.Tooltip) == "function" then
      T.Tooltip(self, self._tip.title, self._tip.body)
    end
  end)
  call(btn, "SetScript", "OnLeave", function(self)
    self._hover = false
    paintHeaderButton(self)
    if type(self._tip) == "table" and type(T.HideTooltip) == "function" then
      T.HideTooltip()
    end
  end)
  call(btn, "SetScript", "OnHide", function(self)
    self._hover = false
    paintHeaderButton(self)
  end)
  paintHeaderButton(btn)
  return btn
end

-- The faces the Whispers chrome wears, in the PACK's button language
-- (AMENDMENT A1, Dec 28 2026 — DESIGN.md's SecondaryButton hover / the main
-- window's tabHover plate / gold-on-the-primary). A ghost is transparent at
-- rest with no border and a warm leather plate (tabHover, leather @0.55) on
-- hover — on the warm shell a neutral rowHover plate would disappear.
--
-- W-02 (owner ruling: a word is text): any face whose label reads as a WORD —
-- "Pin"/"Unpin", "Del", the close x, "Send" — carries a text token that clears
-- 4.5:1 in every state. goldDim / dangerMuted / gold stay on the fills and
-- edges as decoration; gold is reserved for the primary (Send's ready edge).
local GHOST_REST = { bg = "windowBg", bgAlpha = 0, edge = "cardLine", edgeAlpha = 0, label = "textSecondary" }
local GHOST_HOVER = { bg = "tabHover", bgAlpha = 0.55, edge = "cardLine", edgeAlpha = 1, label = "textPrimary" }
local BUTTON_FACES = {
  ghost = { rest = GHOST_REST, hover = GHOST_HOVER },
  -- Del / the toast's x / the danger row: the danger hover — the danger wash +
  -- edge, the word textPrimary. (The pinned-face gold pair retired with the
  -- rail-row hover strip, Parity Card 1: the context menu's pin row flips its
  -- label instead of wearing an active face.)
  danger = {
    rest = GHOST_REST,
    hover = { bg = "dangerMuted", bgAlpha = 0.14, edge = "dangerMuted", edgeAlpha = 0.65, label = "textPrimary" },
  },
  -- The close x (A1): a real pack button at rest — cardBg fill, cardLine edge,
  -- the cream brand `text` label — that turns danger under the mouse. The
  -- old bare transparent glyph is gone.
  close = {
    rest = { bg = "cardBg", bgAlpha = 1, edge = "cardLine", edgeAlpha = 1, label = "text" },
    hover = { bg = "dangerMuted", bgAlpha = 0.14, edge = "dangerMuted", edgeAlpha = 0.65, label = "textPrimary" },
  },
  -- Send: idle = the pack's quiet secondary face (dark warm cardBg fill,
  -- cardLine edge, cream text label); ready = the quiet primary — bubbleOut
  -- fill with the GOLD tabUnder edge and the hearthCream cream label; hover
  -- while ready = the goldDim @0.24 wash with the full gold edge. Gold is the
  -- primary's, and only the primary's.
  send = {
    rest = { bg = "cardBg", bgAlpha = 1, edge = "cardLine", edgeAlpha = 1, label = "text" },
    active = { bg = "bubbleOut", bgAlpha = 1, edge = "tabUnder", edgeAlpha = 0.85, label = "hearthCream" },
    activeHover = { bg = "goldDim", bgAlpha = 0.24, edge = "tabUnder", edgeAlpha = 1, label = "hearthCream" },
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
  local fillTok, fillAlpha = "windowBg", 0
  if selected then
    -- A1 (Dec 28 2026): the pack rail's treatment — the warm goldDim wash +
    -- the 2px tabUnder gold tick, in place of the old plum-brown rowSelected
    -- fill. textSecondary clears 5.56:1 on it (goldDim @0.15 over the pane).
    fillTok, fillAlpha = "goldDim", 0.15
  elseif hovered then
    -- A1: the pack nav's hover plate (leather @0.55, the tabHover wash).
    -- textSecondary clears 4.83:1 on it.
    fillTok, fillAlpha = "tabHover", 0.55
  elseif unread then
    -- The unread wash, re-run on the warm pane (A1 §2): 5.63:1 for the meta
    -- words.
    fillTok, fillAlpha = "whisperRose", 0.08
  end
  local fr, fg, fb = T.R(fillTok)
  call(row, "SetBackdropColor", fr, fg, fb, fillAlpha)
  if type(row._bar) == "table" then
    if selected then
      -- The gold edge tick: the pack rail's 2px tabUnder gold bar.
      local gr, gg, gb = T.R("tabUnder")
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

-- WhisperMessenger parity Card 1 (Dec 28 2026): the rail row's hover action
-- strip is GONE. A row hovers to its state wash and nothing else — every Pin /
-- Read / Del / game action lives on the right-click context menu (one menu,
-- one place, Del separated and confirmed).
local function setRowHover(row, hovered)
  row._hover = hovered == true
  paintRailRow(row)
end

local function buildRow(parent, index, rowWidth)
  local row = T.Fill(parent, "windowBg", { kind = "Button", alpha = 0 })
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
  -- Parity Card 1: right-click a rail contact → the contact context menu (the
  -- one menu, cursor-anchored). Left-click still selects.
  call(row, "SetScript", "OnMouseDown", function(self, button)
    if button == "RightButton" and type(self._key) == "string" then
      Win.OpenContextMenu(self._key, "rail")
    end
  end)
  call(row, "SetScript", "OnEnter", function(self)
    setRowHover(self, true)
    -- Bundle A-2: a nicknamed contact's row shows the nickname; the real name
    -- stays reachable on hover.
    if type(self._realName) == "string" and type(T.Tooltip) == "function" then
      T.Tooltip(self, self._realName)
    end
  end)
  call(row, "SetScript", "OnLeave", function(self)
    setRowHover(self, false)
    if type(self._realName) == "string" and type(T.HideTooltip) == "function" then
      T.HideTooltip()
    end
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
-- The Send button and the composer's placeholder both follow what the box
-- holds: Send is idle (#181615, muted label) while the box is blank and ready
-- (bubbleOut + whisperRose @0.65) as soon as it holds a non-blank line; the
-- placeholder shows only while the box is empty, and its copy follows the
-- selection — "Enter to send" with an active thread, "No chat selected" with
-- none (§2.6(1)/(5)).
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
    - (M.SEND_RIGHT_INSET + M.SEND_BUTTON_WIDTH + M.EMOJI_BUTTON_WIDTH + M.QUICK_BUTTON_WIDTH
      + 3 * M.SEND_BUTTON_GAP)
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

-- The composer's placeholder for a selected conversation. Threads name
-- the chat type only ("Enter to send — Guild"), never the joined title
-- ("Guild — Sunset Knights") — §2.3's placeholder shape.
function Win.ComposerPlaceholderFor(conversation)
  if type(conversation) ~= "table" then
    return Win.COMPOSER_PLACEHOLDER
  end
  if conversation.family == "group" or conversation.family == "channel" then
    local title = type(conversation.title) == "string" and conversation.title ~= ""
      and conversation.title or nil
    if title ~= nil then
      return "Enter to send — " .. title
    end
  end
  return Win.COMPOSER_PLACEHOLDER
end

local function refreshComposerChrome()
  local filled = composerHasText()
  local ph = W.composerPlaceholder
  if type(ph) == "table" then
    -- Layout B §2.6(1)/(5): the placeholder's COPY follows the selection too.
    -- With an active thread the empty box invites the send ("Enter to send");
    -- with no thread (ActiveKey() nil — nothing selected, or the thread
    -- vanished) Enter is a no-op, so the box says "No chat selected" instead
    -- of promising a send that cannot happen.
    local want
    if Win.ActiveKey() == nil then
      want = Win.COMPOSER_PLACEHOLDER_NO_THREAD
    else
      local key = Win.ActiveKey()
      local conversation = type(W.rt) == "table" and type(W.rt.store) == "table"
        and Store.Find(W.rt.store, key) or nil
      want = Win.ComposerPlaceholderFor(conversation)
    end
    setText(ph, want)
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

-- ── Drafts (composer extras) ───────────────────────────────────────────────
-- Unsent composer text is saved on the conversation record (Store.SetDraft,
-- the one writer) as the player types, so it survives a thread switch and
-- a /reload; Select flushes the outgoing thread's box and restores the
-- incoming thread's draft. The _restoringDraft guard keeps the restore's
-- own SetText from re-saving (or clearing) the draft it is restoring.
-- W._draftLoadedKey / W._draftLoadedText track which conversation the box
-- was last loaded for and what it held when loaded: a save writes only
-- when the box actually holds a CHANGED draft for that conversation, so
-- a no-op path (re-open after /reload, clicking the active contact, a
-- Refresh before any edit) can never write the empty box over a stored
-- draft that was never loaded into it.
local function saveActiveDraft()
  if W._restoringDraft == true or W._limitBusy == true then
    return
  end
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return
  end
  local key = Win.ActiveKey()
  if key == nil then
    return
  end
  if Store.Find(rt.store, key) == nil then
    return
  end
  if W._draftLoadedKey ~= key then
    -- The box was never loaded for this conversation (fresh world after
    -- a /reload, a Select on the already-active key before any restore):
    -- whatever it holds is not this conversation's draft, so writing
    -- it would clobber the stored one. Restore first, then type.
    return
  end
  local text = composerTextOf(W.composer)
  if text == W._draftLoadedText then
    return
  end
  Store.SetDraft(rt.store, key, text)
  W._draftLoadedText = text
end

-- Restore `key`'s saved draft into the composer (empty when none), caret
-- at the end, without touching the stored draft itself.
local function restoreDraft(key)
  local edit = W.composer
  if type(edit) ~= "table" or type(key) ~= "string" then
    return
  end
  local rt = W.rt
  local draft = nil
  if type(rt) == "table" and type(rt.store) == "table" then
    draft = Store.GetDraft(Store.Find(rt.store, key))
  end
  W._restoringDraft = true
  call(edit, "SetText", draft or "")
  call(edit, "SetCursorPosition", draft and #draft or 0)
  W._restoringDraft = false
  -- Jeremy's follow-up: the _restoringDraft guard suppresses the
  -- onComposerTextChanged typing frame so a restore can never send a
  -- typing-start (1|T|1), but the peer that was shown "typing…" for this
  -- thread must still be cleared when the player reopens the window with a
  -- saved draft — so the restore sends the typing-stop frame explicitly
  -- (OnComposerText with empty text: a stop only, never a start).
  if type(rt) == "table" then
    commCall("OnComposerText", rt, key, "")
  end
  W._acceptedText = draft or ""
  W._acceptedCursor = draft and #draft or 0
  W._draftLoadedKey = key
  W._draftLoadedText = draft or ""
  refreshComposerChrome()
  updateComposerGrowth(edit)
end

-- Restore the active conversation's draft only when the box was not
-- loaded for it — the /reload / re-open path, where the active key
-- persisted but no Select ever ran. A box already loaded for the
-- active key keeps whatever the player has typed (typing saves as it
-- goes, so there is nothing newer in the store to clobber it with).
local function restoreDraftIfNeeded()
  local key = Win.ActiveKey()
  if key == nil or key == W._draftLoadedKey then
    return
  end
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" or Store.Find(rt.store, key) == nil then
    return
  end
  restoreDraft(key)
end

local function onComposerTextChanged(edit)
  refreshComposerChrome()
  -- The box follows its content: grow to the cap (or shrink back on a clear)
  -- before anything else can look at the layout.
  updateComposerGrowth(edit)
  -- The comm channel's typing signal (Comm.lua): a throttled "typing" while
  -- the box holds text and one "stopped" when it empties; never sent to a
  -- contact not known to run MightiePack, and silent with the
  -- typingIndicators toggle off. A draft restore (restoreDraft's SetText,
  -- W._restoringDraft) is not the player typing: it must not tell a peer
  -- we started typing — only a real edit of the box may.
  if W._restoringDraft ~= true then
    commCall("OnComposerText", W.rt, Win.ActiveKey(), composerTextOf(edit))
  end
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
  -- Composer extras: the accepted text is the thread's draft (blank
  -- clears it in the store). Programmatic restores are guarded inside.
  saveActiveDraft()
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
  -- Bundle B: an open emoji palette eats the first Esc (and closes);
  -- the window underneath stays put.
  if type(Win.CloseEmojiPalette) == "function" and Win.CloseEmojiPalette() then
    return
  end
  -- Composer extras: a quoted reply's first Escape puts the pre-quote
  -- composer text back (and eats the press — the window stays open).
  if Win.CancelQuoteRestore() then
    return
  end
  -- Bundle B (escClosesWindow, default ON): Esc hides the window at
  -- once, composer focus or not. OFF restores the two-step rule: the
  -- first Esc clears the composer focus, the next Esc hides.
  if Win.SettingOn("escClosesWindow", true) then
    setPropagate(W.frame, false)
    Win.Hide()
    return
  end
  if Win.ComposerHasFocus() then
    Win.ClearComposerFocus()
    return
  end
  setPropagate(W.frame, false)
  Win.Hide()
end

-- ── Layout B: Tab = toggle the rail, focused-EditBox scope only (§2.2) ───────
-- The window never touches Tab unless one of its OWN EditBoxes holds focus
-- (composer, search, new-target entry). SetPropagateKeyboardInput is combat-
-- protected (it raises ADDON_ACTION_BLOCKED even inside pcall), so no call to
-- it happens while pkg.InCombat() is true — the same guard as setPropagate.
--
-- Card t_a024985e (Jeremy's live report, Dec 28 2026): a Whispers EditBox
-- that holds focus must CONSUME its keys. The Tab hook used to call
-- SetPropagateKeyboardInput(true) on every non-TAB key ("re-arm propagation");
-- propagation ON hands the same key-down out to the game's binding layer, so
-- a digit typed into the composer both entered text AND fired the action bar
-- ("1900" / "2 stacks" cast spells mid-combat) — and the combat early-return
-- left that true in place for the whole fight.
--
-- So nothing here ever asks for propagation: the flag is only ever set FALSE
-- (at creation, on focus gained, on focus lost and on every key, TAB
-- included). The client's default for a keyboard-enabled frame is consume —
-- Theme.lua's Dropdown had to turn propagation ON so its menu would stop
-- eating keys — and an unfocused EditBox is not the keyboard target, so a
-- false flag on a box nobody is typing in swallows nothing.
--
-- Leaving it false on focus loss is deliberate, not a missing restore: the
-- setter is combat-protected, so a flag restored to TRUE when a box lost
-- focus would still be true when the player re-focused the composer in
-- combat (the guard forbids turning it back off there) — the same live bug,
-- one click later. A flag that never becomes true cannot be left stale.
combatBlocksPropagation = function()
  if type(pkg.InCombat) == "function" then
    if pkg.InCombat() then
      return true
    end
    return false
  end
  local lockdown = rawget(_G, "InCombatLockdown")
  if type(lockdown) == "function" then
    local ok, value = pcall(lockdown)
    if not ok or value then
      return true
    end
  end
  return false
end

-- The one way any Whispers EditBox touches the propagation flag: OFF.
local function consumeEditKeyboard(edit)
  if type(edit) ~= "table" then
    return
  end
  if combatBlocksPropagation() then
    return
  end
  if type(edit.SetPropagateKeyboardInput) ~= "function" then
    return
  end
  pcall(edit.SetPropagateKeyboardInput, edit, false)
end

local function onEditKeyDown(self, key)
  if combatBlocksPropagation() then
    return
  end
  -- Every key the box receives is consumed, TAB included, so a digit types
  -- into the message and never reaches the action bar.
  consumeEditKeyboard(self)
  if key == "TAB" then
    Win.ToggleRail("tab")
  end
end
Win.OnEditKeyDown = onEditKeyDown

-- ── The contact context menu (WhisperMessenger parity Card 1, Dec 28 2026) ───
-- One pooled, cursor-anchored T.Dropdown (opts.cursor + closeOnOutsideClick),
-- opened by a right-click on a rail contact or on the thread-header name. The
-- rows come from the data-driven model in Actions.MenuOptions (sections: game
-- actions · conversation actions · Delete), rebuilt on every open so each
-- label and disabled state follows the live client + thread state. The header
-- "..." button and the rail-row hover strip that used to carry these actions
-- are gone.
function Win.ContextMenuOptions(key)
  local rt = W.rt
  local Actions = W.Actions
  if type(rt) ~= "table" or type(Actions) ~= "table" then
    return {}
  end
  -- Card 4: a thread gets its own menu (pin / read / export / stop
  -- tracking / delete) — no game actions.
  if Identity ~= nil and type(Identity.FamilyOfKey) == "function"
    and Identity.FamilyOfKey(key) ~= "whisper" then
    if type(Actions.ThreadOf) ~= "function" or type(Actions.ThreadMenuOptions) ~= "function" then
      return {}
    end
    local thread = Actions.ThreadOf(rt, key)
    if thread == nil then
      return {}
    end
    local conversation = thread.conversation
    return Actions.ThreadMenuOptions(rt, thread, {
      pinned = type(rt.store) == "table" and Store.IsPinned(rt.store, key) or false,
      unread = (tonumber(conversation.unreadCount) or 0) > 0,
    })
  end
  if type(Actions.MenuOptions) ~= "function" then
    return {}
  end
  local state = { draft = false, pinned = false, unread = false }
  local contact = Actions.ContactOf(rt, key)
  if contact == nil then
    if type(key) ~= "string" or Win.PendingTarget(key) == nil then
      return {}
    end
    state.draft = true
  else
    state.pinned = type(rt.store) == "table" and Store.IsPinned(rt.store, key) or false
    state.unread = (tonumber(contact.conversation.unreadCount) or 0) > 0
  end
  return Actions.MenuOptions(rt, contact, state)
end

function Win.ContextMenuSelect(entry, key)
  local value = type(entry) == "table" and entry.value or nil
  if value == nil or type(key) ~= "string" then
    return false
  end
  local rt = W.rt
  if value == "delete" then
    return Win.ConfirmDeleteKey(key)
  elseif value == "discard" then
    return Win.DeleteKey(key)
  elseif value == "pin" then
    return Win.TogglePinFor(key)
  elseif value == "toggle_read" then
    local conversation = type(rt) == "table" and type(rt.store) == "table"
      and Store.Find(rt.store, key) or nil
    if (tonumber(type(conversation) == "table" and conversation.unreadCount) or 0) > 0 then
      return Win.MarkReadKey(key)
    end
    return Win.MarkUnreadKey(key)
  elseif value == "mute" then
    return Win.ToggleMuteFor(key)
  elseif value == "notify_online" then
    return Win.ToggleNotifyFor(key)
  elseif value == "set_nickname" then
    return Win.PromptNickname(key)
  elseif value == "edit_note" then
    return Win.PromptNote(key)
  elseif value == "export" then
    return Win.ExportConversation(key) ~= nil
  elseif value == "stop_tracking" then
    local conversation = type(rt) == "table" and type(rt.store) == "table"
      and Store.Find(rt.store, key) or nil
    local baseName = conversation and conversation.channelBaseName or nil
    if baseName ~= nil then
      return Win.ToggleChannelTrack(baseName, false)
    end
    return false
  end
  local Actions = W.Actions
  if type(Actions) == "table" and type(Actions.SelectGame) == "function" then
    return Actions.SelectGame(W.rt, key, value)
  end
  return false
end

-- Open the one context menu for a contact at a point (rail right-click) or at
-- the mouse (thread-header right-click). Any menu already open closes first
-- (the kit's one-open-menu rule); the rows are rebuilt on every open.
function Win.OpenContextMenu(key, source, x, y)
  if type(key) ~= "string" then
    return false
  end
  local menu = W.contextMenu
  if type(menu) ~= "table" or type(menu.OpenAt) ~= "function" then
    return false
  end
  local opts = Win.ContextMenuOptions(key)
  if type(opts) ~= "table" or #opts == 0 then
    return false
  end
  Win.CloseMessageMenu()
  if menu:IsOpen() then
    menu:Close()
  end
  W._contextMenuKey = key
  W._contextMenuSource = source or "rail"
  if type(x) ~= "number" or type(y) ~= "number" then
    x, y = T.CursorPosition()
  end
  local opened = menu:OpenAt(x, y) == true
  if opened then
    -- B-03: the separate secure Target row rides under the open contact menu
    -- (out of combat only; absent in combat).
    Win.ShowSecureTarget(key)
  end
  return opened
end

function Win.CloseContextMenu()
  local menu = W.contextMenu
  if type(menu) == "table" and type(menu.Close) == "function" then
    menu:Close()
  end
  W._contextMenuKey = nil
  Win.CloseSecureTarget()
end

-- ── B-03: the SECURE Target row (out of combat only) ───────────────────────
-- TargetUnit / TargetByName are PROTECTED calls: an unprotected OnClick
-- handler that calls them is refused in combat and taints the click. The
-- unprotected contact menu (Actions.MenuOptions) therefore carries NO Target
-- row. The game action itself is a separate SecureActionButtonTemplate button
-- carrying a `/targetexact <name>` macro, shown under the open contact menu:
--   * built and attributed OUT OF COMBAT only — in combat ShowSecureTarget
--     returns nil, never creates the button, never calls SetAttribute;
--   * clearly separated from the unprotected menu (its own frame, anchored
--     under the menu, its own full-screen-dialog strata);
--   * a protected frame may not be hidden in combat, so CloseSecureTarget
--     defers the Hide to PLAYER_REGEN_ENABLED when the player is in combat
--     (a queue flag, flushed by the combat watcher), and combat entry
--     closes the contact menu + Target row in the PLAYER_REGEN_DISABLED
--     handler (which fires just before lockdown) so nothing protected is
--     ever left to hide once the lockdown is live.
-- Check ONLY InCombatLockdown (not pkg.InCombat, which also reads
-- UnitAffectingCombat and turns true during PLAYER_REGEN_DISABLED before
-- lockdown engages). Fail closed if InCombatLockdown throws; return false
-- when InCombatLockdown is absent.
local function inCombatLockdown()
  local lockdown = rawget(_G, "InCombatLockdown")
  if type(lockdown) == "function" then
    local ok, locked = pcall(lockdown)
    if not ok or locked == true then return true end
  end
  return false
end

function Win.SecureTargetButton()
  if type(W.secureTarget) == "table" then
    return W.secureTarget
  end
  local uiParent = rawget(_G, "UIParent")
  if inCombatLockdown() or type(uiParent) ~= "table" then
    return nil
  end
  local cf = rawget(_G, "CreateFrame")
  if type(cf) ~= "function" then
    return nil
  end
  local ok, btn = pcall(cf, "Button", "MightiePackWhispersSecureTarget", uiParent,
    "SecureActionButtonTemplate")
  if not ok or type(btn) ~= "table" then
    return nil
  end
  call(btn, "SetSize", 140, 22)
  call(btn, "SetFrameStrata", "FULLSCREEN_DIALOG")
  if type(btn.RegisterForClicks) == "function" then
    pcall(btn.RegisterForClicks, btn, "LeftButtonUp")
  end
  if type(btn.SetAttribute) ~= "function" then
    return nil
  end
  pcall(btn.SetAttribute, btn, "type", "macro")
  local face = T.Fill(btn, "cardBg", { kind = "Frame", edge = "cardLine" })
  if type(face) == "table" then
    call(face, "SetAllPoints", btn)
    call(face, "EnableMouse", false)
  end
  local label = T.Text(btn, "small", "textPrimary", "Target")
  if type(label) == "table" then
    call(label, "SetPoint", "CENTER", btn, "CENTER", 0, 0)
  end
  -- A click on the secure row fires the macro on LeftButtonUp and then closes
  -- the contact menu (and with it the catcher and this row). HookScript, never
  -- SetScript: the SecureActionButtonTemplate owns the button's own OnClick.
  if type(btn.HookScript) == "function" then
    pcall(btn.HookScript, btn, "OnClick", function()
      local menuHandle = W.contextMenu
      if type(menuHandle) == "table" and type(menuHandle.IsOpen) == "function"
        and menuHandle:IsOpen() then
        Win.CloseContextMenu()
      end
    end)
  end
  -- Close the secure row with the menu however the menu goes away (row pick,
  -- outside click, Escape, window hide).
  local menu = type(W.contextMenu) == "table" and W.contextMenu.menu or nil
  if type(menu) == "table" and type(menu.SetScript) == "function" then
    local priorHide = nil
    if type(menu.GetScript) == "function" then
      local okH, fn = pcall(menu.GetScript, menu, "OnHide")
      if okH and type(fn) == "function" then priorHide = fn end
    end
    pcall(menu.SetScript, menu, "OnHide", function(self)
      if type(priorHide) == "function" then pcall(priorHide, self) end
      Win.CloseSecureTarget()
    end)
  end
  call(btn, "Hide")
  W.secureTarget = btn
  return btn
end

--- Show the secure Target row for `key` under the open contact menu. Returns
--- the button, or nil when there is nothing to target, the menu is closed, or
--- the player is in combat (in combat no secure row is built or updated).
function Win.ShowSecureTarget(key)
  local rt = W.rt
  local Actions = W.Actions
  if type(rt) ~= "table" or type(Actions) ~= "table" then return nil end
  if type(key) ~= "string" or type(Actions.ContactOf) ~= "function" then return nil end
  local menu = type(W.contextMenu) == "table" and W.contextMenu.menu or nil
  if type(menu) ~= "table" or type(menu.IsShown) ~= "function" or menu:IsShown() ~= true then
    return nil
  end
  if inCombatLockdown() then return nil end
  local contact = Actions.ContactOf(rt, key)
  if type(contact) ~= "table" or not contact.isCharacter then return nil end
  if type(Actions.TargetRule) == "function" and Actions.TargetRule(rt, contact) ~= true then
    return nil
  end
  local name = contact.name
  if type(name) ~= "string" or name == "" then return nil end
  -- Validate UIParent and menu coordinates BEFORE creating/mutating the
  -- protected button (no macrotext, strata, or level writes on a fail-closed
  -- path). Anchor in UIParent space, never to the unprotected menu frame
  -- (N31-C1).
  local uiParent = rawget(_G, "UIParent")
  local okL, left = call(menu, "GetLeft")
  local okB, bottom = call(menu, "GetBottom")
  if type(uiParent) ~= "table"
    or not (okL and isFiniteNumber(left) and okB and isFiniteNumber(bottom)) then
    Win.CloseSecureTarget()
    return nil
  end
  local btn = Win.SecureTargetButton()
  if type(btn) ~= "table" then return nil end
  if not pcall(btn.SetAttribute, btn, "macrotext", "/targetexact " .. name) then
    return nil
  end
  -- B-03 (Ruth blocker on efa0886): the row must draw ABOVE the open menu and
  -- its full-screen outside-click catcher, or the click lands on the catcher —
  -- its OnMouseDown closes the menu, OnHide runs CloseSecureTarget and the
  -- LeftButtonUp macro never fires. The kit puts the menu on the face level
  -- + 10 and the catcher one level under it, so ride the menu's own strata one
  -- frame level above it — computed from the live menu, never a flat number.
  if type(menu.GetFrameStrata) == "function" then
    local okS, strata = pcall(menu.GetFrameStrata, menu)
    if okS and type(strata) == "string" and strata ~= "" then
      call(btn, "SetFrameStrata", strata)
    end
  end
  if type(menu.GetFrameLevel) == "function" then
    local okLvl, menuLvl = pcall(menu.GetFrameLevel, menu)
    if okLvl and type(menuLvl) == "number" then
      call(btn, "SetFrameLevel", menuLvl + 1)
    end
  end
  local okPL, parentLeft = call(uiParent, "GetLeft")
  local okPB, parentBottom = call(uiParent, "GetBottom")
  parentLeft = (okPL and isFiniteNumber(parentLeft)) and parentLeft or 0
  parentBottom = (okPB and isFiniteNumber(parentBottom)) and parentBottom or 0
  local okMS, menuScale = call(menu, "GetEffectiveScale")
  local okPS, parentScale = call(uiParent, "GetEffectiveScale")
  menuScale = (okMS and isFiniteNumber(menuScale) and menuScale > 0) and menuScale or 1
  parentScale = (okPS and isFiniteNumber(parentScale) and parentScale > 0) and parentScale or 1
  local scaleRatio = menuScale / parentScale
  local x = left * scaleRatio - parentLeft
  local y = (bottom - 4) * scaleRatio - parentBottom
  call(btn, "ClearAllPoints")
  call(btn, "SetPoint", "TOPLEFT", uiParent, "BOTTOMLEFT", x, y)
  call(btn, "Show")
  W._secureTargetKey = key
  return btn
end

--- Hide the secure Target row. In combat the Hide is queued (a protected frame
--- may not be hidden while locked down) and flushed on PLAYER_REGEN_ENABLED.
function Win.CloseSecureTarget()
  W._secureTargetKey = nil
  local btn = W.secureTarget
  if type(btn) ~= "table" then return false end
  if inCombatLockdown() then
    W._secureTargetHidePending = true
    return false
  end
  call(btn, "ClearAllPoints")
  -- Clear the pending flag only when the Hide actually lands: a failed Hide
  -- must leave the flag set so a later flush retries instead of stranding
  -- the row with no pending marker.
  local ok = call(btn, "Hide")
  if ok then
    W._secureTargetHidePending = nil
    return true
  end
  W._secureTargetHidePending = true
  return false
end

-- Is a point over the thread-header name cluster (class icon + name + status
-- slot, left of the close x)? The frame's own right-click opens the context
-- menu only there — the header's buttons keep their own mouse.
function Win.IsOverHeaderThread(cx, cy)
  local header = W.header
  local hl = W.headerLayout
  if type(hl) ~= "table" or type(header) ~= "table" then
    return false
  end
  if type(cx) ~= "number" or type(cy) ~= "number" then
    cx, cy = T.CursorPosition()
  end
  if type(cx) ~= "number" or type(cy) ~= "number" then
    return false
  end
  local okL, left = call(header, "GetLeft")
  local okT, top = call(header, "GetTop")
  local okB, bottom = call(header, "GetBottom")
  if not (okL and okT and okB) then
    return false
  end
  if type(left) ~= "number" or type(top) ~= "number" or type(bottom) ~= "number" then
    return false
  end
  if cy > top or cy < bottom then
    return false
  end
  local x = cx - left
  return x >= hl.threadLeft and x <= hl.groupRight
end

-- The window frame's own right-click: the thread-header name opens the same
-- menu for the open thread. Anywhere else on the window a right-click does
-- nothing (the game's own cursor menu stays available on the game world).
function Win.HandleWindowRightClick(cx, cy)
  if Win.IsOverHeaderThread(cx, cy) then
    local key = Win.ActiveKey()
    if key ~= nil then
      return Win.OpenContextMenu(key, "header", cx, cy)
    end
  end
  return false
end

-- ── Per-message menu (composer extras) ─────────────────────────────────────
-- Right-click on a whisper-thread bubble: Reply (quoted prefill), Copy text
-- (the pack's copy popup), Reactions (the emoji palette, keyed to the
-- message). Whisper threads only — group/channel threads have no comm
-- channel, so no reactions, and their lines are other people's speech;
-- Reply/Copy there would pretend a private quote. One menu at a time:
-- opening this one closes the contact menu, and vice versa.
-- Quote wording: «Sender: snippet» — the snippet flattened to one line
-- and capped at 60 characters.
function Win.QuoteText(sender, text)
  if type(text) ~= "string" or text == "" then
    return nil
  end
  local flat = string.gsub(text, "%s+", " ")
  flat = string.match(flat, "^%s*(.-)%s*$") or ""
  if flat == "" then
    return nil
  end
  if TextLimits ~= nil and type(TextLimits.CapChars) == "function" then
    flat = TextLimits.CapChars(flat, 60)
  elseif #flat > 60 then
    flat = string.sub(flat, 1, 60)
  end
  return "«" .. tostring(sender or "") .. ": " .. flat .. "»"
end

-- Prefill the composer with a quote of one stored line, caret after the
-- quote. The text the box held before is kept in W._quoteRestore; the
-- first Escape (or hiding the window) puts it back. Sending clears the
-- pending restore (SendComposer).
function Win.StartQuote(key, messageId)
  local rt = W.rt
  local edit = W.composer
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(edit) ~= "table" then
    return false
  end
  local conversation = Store.Find(rt.store, key)
  if type(conversation) ~= "table" or type(conversation.messages) ~= "table" then
    return false
  end
  local message = nil
  for _, candidate in ipairs(conversation.messages) do
    if type(candidate) == "table" and candidate.id == messageId then
      message = candidate
      break
    end
  end
  if message == nil or message.kind ~= "user" then
    return false
  end
  local sender = message.direction == "out" and "You" or (message.playerName or "")
  local quote = Win.QuoteText(sender, message.text)
  if quote == nil then
    return false
  end
  local okText, before = call(edit, "GetText")
  local okCursor, cursor = call(edit, "GetCursorPosition")
  W._quoteRestore = {
    text = (okText and type(before) == "string") and before or "",
    cursor = (okCursor and type(cursor) == "number") and cursor or 0,
  }
  W._limitBusy = true
  call(edit, "SetText", quote)
  call(edit, "SetCursorPosition", #quote)
  W._limitBusy = false
  W._acceptedText = quote
  W._acceptedCursor = #quote
  refreshComposerChrome()
  updateComposerGrowth(edit)
  Win.FocusComposer()
  return true
end

-- Restore the pre-quote composer text (first Escape / window hide). True
-- when a pending quote was undone.
function Win.CancelQuoteRestore()
  local restore = W._quoteRestore
  if type(restore) ~= "table" then
    return false
  end
  W._quoteRestore = nil
  local edit = W.composer
  if type(edit) ~= "table" then
    return true
  end
  W._limitBusy = true
  call(edit, "SetText", restore.text or "")
  call(edit, "SetCursorPosition", tonumber(restore.cursor) or 0)
  W._limitBusy = false
  W._acceptedText = restore.text or ""
  W._acceptedCursor = tonumber(restore.cursor) or 0
  refreshComposerChrome()
  updateComposerGrowth(edit)
  return true
end

-- Copy one message's text through the pack's Ctrl+C copy popup (the same
-- path as Export conversation); a headless host prints the line instead.
function Win.CopyMessageText(key, messageId)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return nil
  end
  local conversation = Store.Find(rt.store, key)
  if type(conversation) ~= "table" or type(conversation.messages) ~= "table" then
    return nil
  end
  for _, message in ipairs(conversation.messages) do
    if type(message) == "table" and message.id == messageId then
      local text = tostring(message.text or "")
      if text == "" then
        return nil
      end
      local open = type(pkg) == "table" and pkg.OpenCopyPopup or nil
      if type(open) == "function" then
        local ok = pcall(open, "whispers-copy", {
          frameName = "MightiePackWhispersCopyFrame",
          editName = "MightiePackWhispersCopyEdit",
          title = "Copy message",
          hint = "Press Ctrl+C to copy, then paste it anywhere.",
        }, text, "could not open the copy popup: ")
        if ok then
          return text
        end
      end
      if type(pkg) == "table" and type(pkg.Print) == "function" then
        pkg.Print(text)
      end
      return text
    end
  end
  return nil
end

-- Apply a reaction pick. With trueSeenReceipts on it rides the comm
-- channel (1|R|…) to a pack peer, named by the message's shared wireId
-- (B1: the local message id is per-client and the peer cannot resolve
-- it); a non-peer or a restricted channel sends nothing, and the pick
-- is stored LOCALLY only — the bubble shows it to this client, but the
-- peer (who does not run the pack) never sees it and there is no
-- receipt traffic for reactions. With the toggle off the row is
-- disabled and this refuses outright.
function Win.ApplyReaction(key, messageId, emojiKey, wireId)
  local rt = W.rt
  if type(rt) ~= "table" or type(key) ~= "string" or type(emojiKey) ~= "string" then
    return false
  end
  if commCall("ReceiptsAllowed", rt) ~= true then
    return false
  end
  -- Resolve the shared id once here (the palette path passes it from
  -- the painted descriptor); a caller holding only the local id gets
  -- the wire id from the stored message, if one ever paired with it.
  if wireId == nil and type(rt.store) == "table" then
    local conversation = Store.Find(rt.store, key)
    if type(conversation) == "table" and type(conversation.messages) == "table" then
      -- Newest-first, preferring a wireId match — the same order and
      -- preference Comm.FindMessage / findReactionTarget use, so a local
      -- id shared by two stored lines resolves to the newer one here too.
      for index = #conversation.messages, 1, -1 do
        local message = conversation.messages[index]
        if type(message) == "table" and message.id == messageId and type(message.wireId) == "string" then
          wireId = message.wireId
          break
        end
      end
    end
  end
  if commCall("SendReaction", rt, key, wireId or messageId, emojiKey, "set") == true then
    Win.RequestRefresh("window")
    return true
  end
  -- Local-only fallback: name by wireId when we have one (Comm matches
  -- wire-first), else by the local id — which Comm accepts only for a
  -- stored message with no wireId at all. Stored under the local
  -- identity (full name when known), never a bare first-name guess.
  local applied = commCall("ApplyLocalReaction", rt, key, wireId or messageId, "set", emojiKey)
  if applied == true then
    Win.RequestRefresh("window")
    return true
  end
  return false
end

function Win.MessageMenuOptions(key, messageId)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(key) ~= "string" then
    return {}
  end
  -- Whisper threads only (see the section header).
  if Identity ~= nil and type(Identity.FamilyOfKey) == "function"
    and Identity.FamilyOfKey(key) ~= "whisper" then
    return {}
  end
  local conversation = Store.Find(rt.store, key)
  if type(conversation) ~= "table" or type(conversation.messages) ~= "table" then
    return {}
  end
  local found = false
  for _, message in ipairs(conversation.messages) do
    if type(message) == "table" and message.id == messageId and message.kind == "user" then
      found = true
      break
    end
  end
  if not found then
    return {}
  end
  return {
    { value = "reply", label = "Reply" },
    { value = "copy", label = "Copy text" },
    { value = "reactions", label = "Reactions",
      disabled = commCall("ReceiptsAllowed", rt) ~= true },
  }
end

function Win.MessageMenuSelect(entry, key, messageId, wireId)
  local value = type(entry) == "table" and entry.value or nil
  if value == nil or type(key) ~= "string" or messageId == nil then
    return false
  end
  if value == "reply" then
    return Win.StartQuote(key, messageId)
  elseif value == "copy" then
    return Win.CopyMessageText(key, messageId) ~= nil
  elseif value == "reactions" then
    return Win.OpenReactionPalette(key, messageId, wireId)
  end
  return false
end

function Win.OpenMessageMenu(key, messageId, x, y, wireId)
  if type(key) ~= "string" or messageId == nil then
    return false
  end
  local menu = W.messageMenu
  if type(menu) ~= "table" or type(menu.OpenAt) ~= "function" then
    return false
  end
  if #Win.MessageMenuOptions(key, messageId) == 0 then
    return false
  end
  Win.CloseContextMenu()
  if menu:IsOpen() then
    menu:Close()
  end
  W._messageMenuKey = key
  W._messageMenuId = messageId
  W._messageMenuWireId = wireId
  if type(x) ~= "number" or type(y) ~= "number" then
    x, y = T.CursorPosition()
  end
  return menu:OpenAt(x, y) == true
end

function Win.CloseMessageMenu()
  local menu = W.messageMenu
  if type(menu) == "table" and type(menu.Close) == "function" then
    menu:Close()
  end
  W._messageMenuKey = nil
  W._messageMenuId = nil
  W._messageMenuWireId = nil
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
  -- The backstop for any path that reaches the frame without Enable step 3a
  -- (a harness's freshWorld calls FillCharacterDefaults directly): the same
  -- pure migration runs again, idempotently, before the frame is sized — and
  -- CalculateLayout's own clamps are the third layer (§2.5).
  state = Win.NormalizeWindowState(state)
  local width = clampNumber(state.width, Win.WindowMinWidth(state.railOpen ~= false),
    M.WINDOW_MAX_WIDTH, tonumber(defaults.width) or Win.WindowDefaultWidth(true))
  local maxH = Win.MaxHeight()
  local height = clampNumber(state.height, M.WINDOW_MIN_HEIGHT, maxH,
    tonumber(defaults.height) or math.min(M.WINDOW_DEFAULT_HEIGHT, maxH))
  call(f, "SetSize", width, height)
  local anchorPoint = type(state.anchorPoint) == "string" and state.anchorPoint or "CENTER"
  local relativePoint = type(state.relativePoint) == "string" and state.relativePoint or anchorPoint
  call(f, "SetPoint", anchorPoint, parent, relativePoint, tonumber(state.x) or 0, tonumber(state.y) or 0)
  -- Defect 2 (Dec 28 2026): the frame is a NAMED, movable frame created before
  -- PLAYER_LOGIN, so without this the client's own layout cache restores the
  -- frame's cached anchor + W/H at PLAYER_LOGIN (MightiePackWhispers …
  -- W: 900 H: 560, the old two-pane size) over the size we set — the window
  -- then renders wider than the column + rail it lays out. Not user-placed: our
  -- saved table (MightiePackWhisperCharDB.window) is the only geometry source.
  call(f, "SetUserPlaced", false)
  call(f, "SetClampedToScreen", true)
  call(f, "SetResizable", true)
  -- The window stays resizable, its bounds tracking the rail (§2.5): width
  -- [windowMinWidth(railOpen), 960], height [320, 85% of the screen].
  Win.ApplyResizeBounds()
  call(f, "SetMovable", true)
  call(f, "EnableMouse", true)
  call(f, "RegisterForDrag", "LeftButton")
  call(f, "SetScript", "OnDragStart", function(self)
    -- Bundle B: a locked window position refuses the drag outright.
    if Win.SettingOn("lockWindowPosition", false) then
      return
    end
    -- Bundle B: dim while the window is being moved (restored on stop).
    if Win.SettingOn("dimWhenMoving", false) then
      call(self, "SetAlpha", 0.7)
    end
    call(self, "StartMoving")
  end)
  call(f, "SetScript", "OnDragStop", function(self)
    call(self, "StopMovingOrSizing")
    call(self, "SetAlpha", 1)
    -- StartMoving flags the frame user-placed (the client's layout cache would
    -- then own its geometry); clear it again so our saved table stays the only
    -- source (Defect 2).
    call(self, "SetUserPlaced", false)
    Win.SaveGeometry()
  end)
  call(f, "SetScript", "OnSizeChanged", function()
    Win.Relayout()
    -- A resize re-wraps every bubble: mark dirty and let the next frame's
    -- OnUpdate paint (never rebuild inside OnSizeChanged).
    Win.RequestRefresh("window")
  end)
  call(f, "SetScript", "OnUpdate", function()
    Win.Flush()
    -- The comm channel's "typing…" word and its presence badge are both on a
    -- TTL: repaint once when a signal / a presence expires, so the word or the
    -- "(Uses MP)" badge leaves the screen even when nothing else dirties.
    Win.UpdateTypingExpiry()
    Win.UpdatePresenceExpiry()
    -- Bundle A-2: the /who lookup window and the cached second line's TTL.
    Win.UpdateWhoExpiry()
  end)
  call(f, "SetScript", "OnShow", function()
    setPropagate(f, true)
  end)
  call(f, "SetScript", "OnHide", function()
    Win.ClearComposerFocus()
    Win.CloseContextMenu()
  end)
  -- Right-click on the thread-header name → the same contact context menu
  -- (Parity Card 1). The header's buttons own their own rects; this fires only
  -- where the mouse fell through to the frame (the name cluster).
  call(f, "SetScript", "OnMouseDown", function(_, button)
    if button == "RightButton" then
      Win.HandleWindowRightClick()
    end
  end)
  call(f, "SetScript", "OnKeyDown", onKeyDown)
  call(f, "EnableKeyboard", true)
  setPropagate(f, true)

  -- ── Shell (Layout B + AMENDMENT A1) ───────────────────────────────────────
  -- The surfaces take the pack's own warm panel brown (windowBg = craft woodDeep,
  -- the same depth as the old `panel` and a much warmer hue); the transcript
  -- well stays dark (panelDeep — the class washes and readability depend on it).
  --
  -- Header 32px, left to right: the rail toggle (24x24 GhostButton, ">" closed /
  -- "<" open, unread pill at its top-right while the rail is closed), the rail
  -- caption "Contacts" (11px textSecondary) while the rail is open, then the
  -- thread cluster — class icon 16 + the thread name on the pack's heading face
  -- + the presence glyph in its reserved 32px slot — and the right cluster: the
  -- "..." thread menu, 12px clearance, the close x (a pack button, danger hover).
  local header = T.Fill(f, "windowBg", { kind = "Frame" })
  W.header = header
  if type(header) == "table" then
    local headerInsetY = -math.floor((M.TOP_BAR_HEIGHT - M.HEADER_BUTTON_HEIGHT) / 2)
    W.railToggle = headerButton(header, M.GLYPH_RAIL_CLOSED, M.HEADER_TOGGLE_WIDTH,
      BUTTON_FACES.ghost, function() Win.ToggleRail("toggle") end, M.HEADER_BUTTON_HEIGHT,
      { title = M.HEADER_RAIL_CAPTION, body = "Show the contacts rail. Tab does it while you are typing." })
    if type(W.railToggle) == "table" then
      call(W.railToggle, "SetPoint", "LEFT", header, "LEFT", M.HEADER_PAD_X, 0)
    end
    -- The toggle's unread pill: the medallion badge's exact recipe — 16px tall,
    -- whisperRose fill, panelDeep text, a 1px panelDeep knockout rim, at the
    -- button's top-right (-4, -4), hidden at zero, 99+ cap. It shows while the
    -- rail is closed and counts Win.UnreadTotal() — the same number, the same
    -- function, as the medallion badge.
    if type(W.railToggle) == "table" then
      local rim = T.Fill(W.railToggle, "panelDeep", { kind = "Frame" })
      local pill = T.Fill(W.railToggle, "whisperRose", { kind = "Frame" })
      if type(rim) == "table" and type(pill) == "table" then
        local rimWidth = M.ICON_BADGE_MIN_WIDTH + M.ICON_BADGE_RIM * 2
        call(rim, "SetSize", rimWidth, M.ICON_BADGE_HEIGHT + M.ICON_BADGE_RIM * 2)
        call(rim, "SetPoint", "TOPRIGHT", W.railToggle, "TOPRIGHT",
          -(M.ICON_BADGE_INSET - M.ICON_BADGE_RIM), -(M.ICON_BADGE_INSET - M.ICON_BADGE_RIM))
        call(pill, "SetSize", M.ICON_BADGE_MIN_WIDTH, M.ICON_BADGE_HEIGHT)
        call(pill, "SetPoint", "TOPRIGHT", W.railToggle, "TOPRIGHT",
          -M.ICON_BADGE_INSET, -M.ICON_BADGE_INSET)
        local pillText = T.Text(pill, "small", "panelDeep", "")
        if type(pillText) == "table" then
          sizeText(pillText, M.LABEL_SIZE)
          call(pillText, "SetPoint", "CENTER", pill, "CENTER", 0, 0)
          call(pillText, "SetJustifyH", "CENTER")
        end
        call(rim, "Hide")
        call(pill, "Hide")
        W.togglePillRim = rim
        W.togglePill = pill
        W.togglePillText = pillText
      end
    end
    -- The rail's own caption — only while the drawer is open (the header's own
    -- caption cell; the toggle does not move when the rail toggles).
    W.railCaption = T.Text(header, "small", "textSecondary", M.HEADER_RAIL_CAPTION)
    if type(W.railCaption) == "table" then
      sizeText(W.railCaption, M.LABEL_SIZE)
      call(W.railCaption, "SetPoint", "LEFT", header, "LEFT",
        M.HEADER_PAD_X + M.HEADER_TOGGLE_WIDTH + M.HEADER_TITLE_GAP, 0)
      call(W.railCaption, "SetJustifyH", "LEFT")
      call(W.railCaption, "Hide")
    end
    -- The thread's class icon: the client's own class sheet at its
    -- CLASS_ICON_TCOORDS cell, 16px, no tint. Hidden when the class is unknown
    -- (a Battle.net thread, a record from before classes were kept) — no
    -- placeholder, never a guessed class.
    local headerIcon = nil
    if type(header.CreateTexture) == "function" then
      local okI, tex = pcall(header.CreateTexture, header, nil, "ARTWORK")
      if okI and type(tex) == "table" then
        headerIcon = tex
        call(headerIcon, "SetSize", M.HEADER_ICON_SIZE, M.HEADER_ICON_SIZE)
        call(headerIcon, "Hide")
      end
    end
    W.headerClassIcon = headerIcon
    -- The thread name (or "Whispers" when no thread is selected) — the pack's
    -- heading face on the warm cream tier (A1), class-coloured while the class
    -- colour clears the floor (§5.2). Painted by Win.PaintHeaderThread.
    W.title = T.Text(header, "heading", "accent", "Whispers")
    if type(W.title) == "table" then
      sizeText(W.title, M.HEADER_TITLE_SIZE)
      if type(T.HeadingFont) == "function" then
        T.HeadingFont(W.title)
      end
      call(W.title, "SetJustifyH", "LEFT")
      call(W.title, "SetWordWrap", false)
      call(W.title, "SetHeight", M.TOP_BAR_HEIGHT)
      call(W.title, "SetPoint", "LEFT", header, "LEFT", Win.ThreadLeft(false), 0)
    end
    -- The presence glyph (AFK / DND / off) in its reserved 32px slot — where
    -- the parked /who level/zone block will go. Empty when the record carries
    -- no status.
    W.headerStatus = T.Text(header, "small", "textSecondary", "")
    if type(W.headerStatus) == "table" then
      sizeText(W.headerStatus, M.LABEL_SIZE)
      call(W.headerStatus, "SetJustifyH", "LEFT")
      call(W.headerStatus, "SetPoint", "LEFT", header, "LEFT", 0, 0)
      call(W.headerStatus, "SetWordWrap", false)
    end
    -- The comm channel's two words (Comm.lua, whisper-parity foundation):
    --   W.headerBadge  — "(Uses MP)" (accent) when the contact's client answered
    --                    the hello handshake, "(Invite)" (textSecondary) when it
    --                    did not. Sits right of the thread name, 6px.
    --   W.headerTyping — "typing…" (statusGreen, right-aligned in the presence
    --                    slot's right edge) while the peer's client says so.
    -- Text only, pack tokens only — no new textures, no literals.
    W.headerBadge = T.Text(header, "small", "textSecondary", "")
    if type(W.headerBadge) == "table" then
      sizeText(W.headerBadge, M.LABEL_SIZE)
      call(W.headerBadge, "SetJustifyH", "LEFT")
      call(W.headerBadge, "SetWordWrap", false)
      call(W.headerBadge, "Hide")
    end
    W.headerTyping = T.Text(header, "small", "statusGreen", "")
    if type(W.headerTyping) == "table" then
      sizeText(W.headerTyping, M.LABEL_SIZE)
      call(W.headerTyping, "SetJustifyH", "RIGHT")
      call(W.headerTyping, "SetWordWrap", false)
      call(W.headerTyping, "SetPoint", "RIGHT", W.headerStatus or header, "RIGHT", 0, 0)
      call(W.headerTyping, "Hide")
    end
    -- Bundle A-2: the header's second line (level, race, class + presence) and
    -- the right-aligned contact note. The name row rides up a little
    -- (HEADER_TITLE_Y) so the second line sits under it (HEADER_SUB_Y) — the
    -- two never collide with the name or the close x. Both are hidden while
    -- they have nothing true to say.
    W.headerSub = T.Text(header, "small", "textSecondary", "")
    if type(W.headerSub) == "table" then
      sizeText(W.headerSub, M.LABEL_SIZE)
      call(W.headerSub, "SetJustifyH", "LEFT")
      call(W.headerSub, "SetWordWrap", false)
      call(W.headerSub, "Hide")
    end
    W.headerNote = T.Text(header, "small", "textPrimary", "")
    if type(W.headerNote) == "table" then
      sizeText(W.headerNote, M.LABEL_SIZE)
      call(W.headerNote, "SetJustifyH", "RIGHT")
      call(W.headerNote, "SetWordWrap", false)
      call(W.headerNote, "Hide")
    end
    -- Right cluster: the close x (12px clearance to its left is kept — the
    -- "..." thread-menu button is GONE, Parity Card 1: the right-click context
    -- menu replaced it).
    W.closeBtn = headerButton(header, M.GLYPH_CLOSE, M.BUTTON_CLOSE_WIDTH, BUTTON_FACES.close,
      function() Win.Hide() end, M.HEADER_BUTTON_HEIGHT,
      { title = "Close", body = "Close the Whispers window. /mpw opens it again." })
    if type(W.closeBtn) == "table" then
      call(W.closeBtn, "SetPoint", "TOPRIGHT", header, "TOPRIGHT", -M.HEADER_PAD_X, headerInsetY)
    end
    -- The contact context menu (Parity Card 1): the kit's own T.Dropdown in
    -- cursor-anchored mode (opts.cursor + closeOnOutsideClick + alignLeft) —
    -- no face button, one pooled menu, Escape closes and consumes the press, a
    -- click elsewhere closes, one open menu at a time. Parented to the window
    -- frame so it hides with the window.
    W.contextMenu = T.Dropdown(f, {
      cursor = true,
      closeOnOutsideClick = true,
      width = M.MENU_WIDTH,
      alignLeft = true,
      getOptions = function() return Win.ContextMenuOptions(W._contextMenuKey) end,
      onSelect = function(entry) return Win.ContextMenuSelect(entry, W._contextMenuKey) end,
    })
    -- Composer extras: the per-message menu (right-click a bubble). Same
    -- kit, same close rules; its own pooled instance, one at a time.
    W.messageMenu = T.Dropdown(f, {
      cursor = true,
      closeOnOutsideClick = true,
      width = M.MENU_WIDTH,
      alignLeft = true,
      getOptions = function() return Win.MessageMenuOptions(W._messageMenuKey, W._messageMenuId) end,
      onSelect = function(entry) return Win.MessageMenuSelect(entry, W._messageMenuKey, W._messageMenuId, W._messageMenuWireId) end,
    })
    local headerRule = rule(header, "cardLine", 1)
    W.headerRule = headerRule
    if type(headerRule) == "table" then
      call(headerRule, "SetPoint", "BOTTOMLEFT", header, "BOTTOMLEFT", 0, 0)
      call(headerRule, "SetPoint", "BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 0)
    end
  end

  -- Contacts rail (the drawer): the pack's warm panel (windowBg). The search
  -- field is a recessed panelDeep box with a cardLine border that turns rose on
  -- focus, ending SEARCH_PENCIL_GAP + SEARCH_PENCIL_SIZE + CONTACT_SEARCH_MARGIN
  -- short of the rail's right edge for the pencil ("+ New", demoted to a ghost
  -- icon). The placeholder is our own FontString (text-only search).
  local contacts = T.Fill(f, "windowBg", { kind = "Frame" })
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
        -- Card t_a024985e: focused = keys consumed (never propagated).
        consumeEditKeyboard(search)
        if type(searchBg) == "table" then
          local er, eg, eb = T.R("whisperRose")
          call(searchBg, "SetBackdropBorderColor", er, eg, eb, 0.65)
        end
      end)
      call(search, "SetScript", "OnEditFocusLost", function()
        -- Re-assert the consumed flag: it is never put back to propagating.
        consumeEditKeyboard(search)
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
      -- Tab toggles the rail ONLY while a Whispers EditBox holds focus (§2.2),
      -- and every key it receives is consumed (card t_a024985e: no propagation).
      consumeEditKeyboard(search)
      call(search, "SetScript", "OnKeyDown", onEditKeyDown)
    end
    -- The pencil: 24x24 GhostButton at the search row's right end, the module's
    -- own whisper-pencil.tga mask drawn at 16px, textSecondary -> textPrimary,
    -- the pack's warm hover plate (tabHover). Click = Win.ToggleNewTarget.
    local pencil = T.Fill(contacts, "windowBg", { kind = "Button", edge = "cardLine", alpha = 0 })
    if type(pencil) == "table" then
      call(pencil, "SetSize", M.SEARCH_PENCIL_SIZE, M.SEARCH_PENCIL_SIZE)
      local pencilGlyph = nil
      local pencilPath = T.WhispersMediaPath(T.whispersMedia.pencil)
      if type(pencilPath) == "string" and type(pencil.CreateTexture) == "function" then
        local okT, tex = pcall(pencil.CreateTexture, pencil, nil, "ARTWORK")
        if okT and type(tex) == "table" then
          call(tex, "SetTexture", pencilPath)
          call(tex, "SetSize", M.HEADER_ICON_SIZE, M.HEADER_ICON_SIZE)
          call(tex, "SetPoint", "CENTER", pencil, "CENTER", 0, 0)
          call(tex, "SetDrawLayer", "ARTWORK", 0)
          call(tex, "SetBlendMode", "BLEND")
          local gr, gg, gb = T.R("textSecondary")
          call(tex, "SetVertexColor", gr, gg, gb, 1)
          pencilGlyph = tex
        end
      end
      W.searchPencil = pencil
      W.searchPencilGlyph = pencilGlyph
      call(pencil, "SetScript", "OnClick", function() Win.ToggleNewTarget() end)
      call(pencil, "SetScript", "OnEnter", function(self)
        self._hover = true
        local br, bg, bb = T.R("tabHover")
        call(self, "SetBackdropColor", br, bg, bb, 0.55)
        local er, eg, eb = T.R("cardLine")
        call(self, "SetBackdropBorderColor", er, eg, eb, 1)
        if type(pencilGlyph) == "table" then
          local r, g, b = T.R("textPrimary")
          call(pencilGlyph, "SetVertexColor", r, g, b, 1)
        end
        if type(T.Tooltip) == "function" then
          T.Tooltip(self, "New whisper", "Start a whisper with someone not in the list.")
        end
      end)
      call(pencil, "SetScript", "OnLeave", function(self)
        self._hover = false
        local br, bg, bb = T.R("windowBg")
        call(self, "SetBackdropColor", br, bg, bb, 0)
        local er, eg, eb = T.R("cardLine")
        call(self, "SetBackdropBorderColor", er, eg, eb, 0)
        if type(pencilGlyph) == "table" then
          local r, g, b = T.R("textSecondary")
          call(pencilGlyph, "SetVertexColor", r, g, b, 1)
        end
        if type(T.HideTooltip) == "function" then
          T.HideTooltip()
        end
      end)
    end
    local list = T.ScrollList(contacts, { step = M.ROW_HEIGHT })
    W.railList = list
    W.railRows = {}
    -- Card 4: the Channels tab's "+" — a rail-row-style plain Button with the
    -- ASCII glyph, opening the joined-channel checklist. Hidden on the
    -- Whispers / Groups tabs (Win.Relayout shows/hides it).
    local channelPick = T.Button(contacts, M.GLYPH_CHANNELS_PICK, { font = "small" })
    W.channelPick = channelPick
    if type(channelPick) == "table" then
      call(channelPick, "Hide")
      -- The checklist is a second cursor-anchored T.Dropdown (the kit's menu,
      -- cursor + outside-click close), opened from the "+" at the mouse.
      W.channelMenu = T.Dropdown(f, {
        cursor = true,
        closeOnOutsideClick = true,
        width = M.MENU_WIDTH,
        alignLeft = true,
        getOptions = function()
          return Win.ChannelChecklistOptions()
        end,
        onSelect = function(entry)
          if type(entry) == "table" and type(entry.value) == "string"
            and entry.disabled ~= true and entry.value ~= "none" then
            return Win.ToggleChannelTrack(entry.value, not entry.checked)
          end
          return false
        end,
      })
      call(channelPick, "SetScript", "OnClick", function()
        if type(W.channelMenu) == "table" and type(W.channelMenu.OpenAt) == "function" then
          W.channelMenu:OpenAt()
        end
      end)
      call(channelPick, "SetScript", "OnEnter", function(self)
        if type(T.Tooltip) == "function" then
          T.Tooltip(self, "Channels", "Choose which joined channels to track.")
        end
      end)
      call(channelPick, "SetScript", "OnLeave", function()
        if type(T.HideTooltip) == "function" then
          T.HideTooltip()
        end
      end)
    end
    -- Layout B §2.6(1): the rail's empty state — one centred line in
    -- textSecondary 11px while the rail has zero rows to paint (a fresh
    -- character opens the drawer with no conversations; a search can empty
    -- the list too). Win.PaintRail is the one place that knows the entry
    -- count and shows/hides it; Win.Relayout centres it in the list area, and
    -- the level lift keeps it above the scroll list's cue.
    local railEmpty = T.Text(contacts, "small", "textSecondary", Win.EMPTY_RAIL_TEXT)
    W.railEmpty = railEmpty
    if type(railEmpty) == "table" then
      sizeText(railEmpty, M.LABEL_SIZE)
      call(railEmpty, "SetJustifyH", "CENTER")
      call(railEmpty, "SetWordWrap", false)
      if type(list) == "table" and type(list.frame) == "table" then
        local okL, listLevel = call(list.frame, "GetFrameLevel")
        if okL and type(listLevel) == "number" then
          call(railEmpty, "SetFrameLevel", listLevel + 6)
        end
      end
      call(railEmpty, "Hide")
    end
  end

  -- The rail/column hairline (RAIL_DIVIDER 1) — a hairline, not a handle: the
  -- drawer has two states, never a width, so the drag and its hysteresis are
  -- gone.
  local divider = T.Fill(f, "windowBg", { kind = "Frame", alpha = 0 })
  W.divider = divider
  if type(divider) == "table" then
    W.dividerLine = rule(divider, "cardLine", 1, 1)
    if type(W.dividerLine) == "table" then
      call(W.dividerLine, "SetPoint", "TOP", divider, "TOP", 0, 0)
      call(W.dividerLine, "SetPoint", "BOTTOM", divider, "BOTTOM", 0, 0)
    end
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

  -- Composer footer: a band of the pack's warm panel (windowBg) with a
  -- cardLine hairline along its top (well/composer), padding 8×12. The box is
  -- 32px on panelDeep with a cardLine border (rose on focus) and its own "Enter
  -- to send" placeholder; Send is the same 32px tall and 56 wide.
  local footer = T.Fill(f, "windowBg", { kind = "Frame" })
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
    W.composerPlaceholder = T.Text(composerBg, "small", "textMeta", Win.COMPOSER_PLACEHOLDER)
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
    -- Tab toggles the rail while the composer holds text focus (§2.2), and
    -- every key the box receives is consumed (card t_a024985e: a composer that
    -- propagated its keys cast spells — digits typed AND fired the action bar).
    consumeEditKeyboard(composer)
    call(composer, "SetScript", "OnKeyDown", onEditKeyDown)
    if type(composerBg) == "table" then
      call(composer, "SetAllPoints", composerBg)
    end
    call(composer, "SetScript", "OnEditFocusGained", function()
      -- Focused = keys consumed (never propagated).
      consumeEditKeyboard(composer)
      if type(composerBg) == "table" then
        local er, eg, eb = T.R("whisperRose")
        call(composerBg, "SetBackdropBorderColor", er, eg, eb, 0.65)
      end
    end)
    call(composer, "SetScript", "OnEditFocusLost", function()
      -- Re-assert the consumed flag: it is never put back to propagating.
      consumeEditKeyboard(composer)
      -- Losing focus ends the typing signal on the comm channel.
      commCall("StopTyping", W.rt)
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

  -- Bundle B: the emoji button, 32 wide between the box and Send. Its
  -- OnMouseDown snapshots the caret BEFORE the click can steal focus,
  -- so an insert lands where the player was typing, not at the end.
  W.emojiBtn = headerButton(footer, ":)", M.EMOJI_BUTTON_WIDTH, BUTTON_FACES.ghost,
    function() Win.ToggleEmojiPalette() end, M.COMPOSER_EDIT_HEIGHT,
    { title = "Emoji", body = "Insert a heart, hand, face or symbol into your message, at the cursor." })
  if type(W.emojiBtn) == "table" then
    call(W.emojiBtn, "SetScript", "OnMouseDown", function()
      local edit = W.composer
      if type(edit) ~= "table" then return end
      local okText, value = call(edit, "GetText")
      local okCursor, cursor = call(edit, "GetCursorPosition")
      W._emojiAnchorText = (okText and type(value) == "string") and value or ""
      W._emojiAnchorCursor = (okCursor and type(cursor) == "number") and cursor or #W._emojiAnchorText
    end)
  end

  -- Composer extras: Quick replies — the saved lines (Settings, up to 10)
  -- in a cursor-anchored menu between the box and the emoji button. A
  -- pick replaces the composer text and sends through the normal path.
  W.quickBtn = headerButton(footer, "Quick", M.QUICK_BUTTON_WIDTH, BUTTON_FACES.ghost,
    function() Win.ToggleQuickMenu() end, M.COMPOSER_EDIT_HEIGHT,
    { title = "Quick replies", body = "Send one of your saved lines to this chat. Edit them in MightiePack Settings, under WHISPERS." })
  W.quickMenu = T.Dropdown(f, {
    cursor = true,
    closeOnOutsideClick = true,
    width = M.QUICK_MENU_WIDTH,
    alignLeft = true,
    getOptions = function() return Win.QuickReplyOptions() end,
    onSelect = function(entry) return Win.QuickReplySelect(entry) end,
  })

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

  -- Card 4 (Q6): the bottom tab band — the conversation column's bottom
  -- 32px under the composer (Win.Relayout lays it out). One plain Button
  -- per tab, the label + a right-aligned unread pill, an accent underline
  -- under the active tab. No art, no new constructor.
  W.tabBar = T.Fill(f, "windowBg", { kind = "Frame", alpha = 0 })
  W.tabs = {}
  if type(W.tabBar) == "table" then
    local tabRule = rule(W.tabBar, "cardLine", 1)
    if type(tabRule) == "table" then
      call(tabRule, "SetPoint", "TOPLEFT", W.tabBar, "TOPLEFT", 0, 0)
      call(tabRule, "SetPoint", "TOPRIGHT", W.tabBar, "TOPRIGHT", 0, 0)
    end
  end
  for index, tab in ipairs(M.TAB_ORDER) do
    local btn = T.Button(W.tabBar, M.TAB_LABELS[tab], { font = "small" })
    if type(btn) == "table" then
      local tabLabel = btn._label
      local pill = T.Text(btn, "small", "hearthCream", "")
      W.tabs[tab] = { button = btn, label = tabLabel, pill = pill, index = index }
      if type(pill) == "table" then
        sizeText(pill, M.TAB_LABEL_SIZE)
        call(pill, "SetJustifyH", "RIGHT")
        call(pill, "SetWordWrap", false)
      end
      call(btn, "SetScript", "OnClick", function() Win.SelectTab(tab) end)
    end
  end
  -- Resize grip (OnTheGrind's shape; polish #2, Item 2): a GHOST affordance.
  -- The bare square outline read as a bug, so the grip is now only its corner
  -- glyph — three diagonal ticks in the module's own whisper-grip mask —
  -- hidden at rest and revealed on hover. The hit box stays GRIP_SIZE square
  -- at the frame's bottom-right (SEND_RIGHT_INSET keeps Send clear of it);
  -- drag sizes the frame; the release settles it and saves the geometry to
  -- MightiePackWhisperCharDB.window.
  local grip = T.Fill(f, "windowBg", { kind = "Button", alpha = 0 })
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
    local entry = T.EditBox(targetBg, {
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
      -- Tab toggles the rail while the target entry holds text focus (§2.2),
      -- and every key it receives is consumed (card t_a024985e: no propagation).
      consumeEditKeyboard(entry)
      call(entry, "SetScript", "OnKeyDown", onEditKeyDown)
      call(entry, "SetScript", "OnEditFocusGained", function()
        consumeEditKeyboard(entry)
      end)
      call(entry, "SetScript", "OnEditFocusLost", function()
        consumeEditKeyboard(entry)
      end)
    end
    call(targetBg, "Hide")
  end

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
-- clears the whole subtree; the entry is a child of the strip, lifted one
-- level above it. Run on every layout, so a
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
  local width = (okW and type(frameWidth) == "number") and frameWidth or 641
  local height = (okH and type(frameHeight) == "number") and frameHeight or 560
  -- The composer's visible line count rides the CalculateLayout seam (state.
  -- composerLines), never the saved state: only a copy of the fields the
  -- layout reads goes in.
  local layoutState = {
    railOpen = state.railOpen ~= false,
    composerLines = W.composerLines or 1,
    -- W-01: the footer carries the status band while the active conversation
    -- has a refused-send record to show. Bundle A-2: a read-only thread
    -- (another character's history) shows its marker in the same band.
    sendStatus = Win.SendStatus(Win.ActiveKey()) ~= nil,
    readOnly = Win.ActiveReadOnlyNotice() ~= nil,
  }
  layoutState.sendStatus = layoutState.sendStatus or layoutState.readOnly
  local layout = Win.CalculateLayout(layoutState, width, height)
  -- A resize changes how the composer's text wraps: re-measure at the laid-out
  -- width and redo the split when the visible line count changed. (The box
  -- width does not depend on the composer height, so one extra pass settles it.)
  local lines = Win.ComposerVisibleLines(Win.ComposerLineCount(
    composerTextOf(W.composer), composerInnerWidth(layout)))
  if lines ~= layoutState.composerLines then
    W.composerLines = lines
    layoutState.composerLines = lines
    layout = Win.CalculateLayout(layoutState, width, height)
  end
  -- Layout B Defect 2 (Dec 28 2026): the frame's width is never trusted to
  -- match the layout. Whatever put it elsewhere — the client's own layout cache
  -- restoring a cached 900px size, an opposing anchor pair, a hand-edited save
  -- — the frame is set to EXACTLY column + railPart and the layout recomputed,
  -- so no empty panel can ever render right of the transcript.
  if Win.EnforceFrameWidth(f, layout.width) then
    local okW2, w2 = call(f, "GetWidth")
    width = (okW2 and type(w2) == "number") and w2 or layout.width
    layout = Win.CalculateLayout(layoutState, width, height)
  end
  W.layout = layout

  -- Header: the full width, 32px, on the frame's top edge. The thread cluster
  -- hangs off the column's left edge (233 open / 40 closed); the right cluster
  -- off the window's right edge; the name's width cap is the gap between them
  -- minus the reserved 32px status slot (§2.4.1) — all computed, no literals.
  if type(W.header) == "table" then
    call(W.header, "ClearAllPoints")
    call(W.header, "SetPoint", "TOPLEFT", f, "TOPLEFT", 0, 0)
    call(W.header, "SetPoint", "TOPRIGHT", f, "TOPRIGHT", 0, 0)
    call(W.header, "SetHeight", M.TOP_BAR_HEIGHT)
  end
  local groupRight = layout.width - M.HEADER_PAD_X - M.BUTTON_CLOSE_WIDTH
    - M.HEADER_CLOSE_CLEARANCE
  local threadLeft = Win.ThreadLeft(layout.railOpen)
  local nameLeft = threadLeft + M.HEADER_ICON_SIZE + M.HEADER_TITLE_GAP
  local statusLeft = groupRight - M.HEADER_STATUS_SLOT
  local nameWidth = math.max(40, groupRight - nameLeft - M.HEADER_TITLE_GAP - M.HEADER_STATUS_SLOT)
  -- Bundle A-2: the header's second line runs under the name row from the
  -- name's own left edge; the contact note sits right-aligned on the name row,
  -- ending at the status slot's left edge (never under the AFK/DND glyph or
  -- the close x), capped at 40% of the thread row (the original's rule).
  local noteRight = statusLeft
  local noteWidth = math.max(0, math.floor((noteRight - nameLeft) * M.HEADER_NOTE_MAX_FRACTION))
  local subWidth = math.max(40, noteRight - nameLeft)
  W.headerLayout = {
    threadLeft = threadLeft,
    nameLeft = nameLeft,
    nameWidth = nameWidth,
    statusLeft = statusLeft,
    groupRight = groupRight,
    titleY = M.HEADER_TITLE_Y,
    subLeft = nameLeft,
    subWidth = subWidth,
    subY = M.HEADER_SUB_Y,
    noteRight = noteRight,
    noteWidth = noteWidth,
  }
  if type(W.headerClassIcon) == "table" then
    call(W.headerClassIcon, "ClearAllPoints")
    call(W.headerClassIcon, "SetPoint", "LEFT", W.header, "LEFT", threadLeft, 0)
  end
  if type(W.railCaption) == "table" then
    if layout.railOpen then
      call(W.railCaption, "Show")
    else
      call(W.railCaption, "Hide")
    end
  end
  if type(W.headerStatus) == "table" then
    call(W.headerStatus, "ClearAllPoints")
    call(W.headerStatus, "SetPoint", "LEFT", W.header, "LEFT", statusLeft, 0)
    call(W.headerStatus, "SetWidth", M.HEADER_STATUS_SLOT)
  end
  if type(W.headerSub) == "table" then
    call(W.headerSub, "ClearAllPoints")
    call(W.headerSub, "SetPoint", "LEFT", W.header, "LEFT", nameLeft, M.HEADER_SUB_Y)
    call(W.headerSub, "SetWidth", subWidth)
  end
  if type(W.headerNote) == "table" then
    call(W.headerNote, "ClearAllPoints")
    call(W.headerNote, "SetPoint", "RIGHT", W.header, "RIGHT", -(layout.width - noteRight),
      M.HEADER_TITLE_Y)
    call(W.headerNote, "SetWidth", math.max(1, noteWidth))
  end
  local contacts = W.contactsPane
  if type(contacts) == "table" then
    call(contacts, "ClearAllPoints")
    call(contacts, "SetPoint", "TOPLEFT", f, "TOPLEFT", 0, -M.TOP_BAR_HEIGHT)
    call(contacts, "SetSize", layout.contactsWidth, layout.contactsHeight)
    if layout.railOpen then
      call(contacts, "Show")
    else
      call(contacts, "Hide")
    end
  end
  local searchBg = W.searchBg
  if type(searchBg) == "table" then
    call(searchBg, "ClearAllPoints")
    call(searchBg, "SetPoint", "TOPLEFT", contacts, "TOPLEFT",
      M.CONTACT_SEARCH_MARGIN, -M.CONTACT_SEARCH_MARGIN)
    -- The box ends SEARCH_PENCIL_GAP + SEARCH_PENCIL_SIZE short of the rail's
    -- right margin — the pencil sits in that slot (box 172 wide in a 220 rail).
    call(searchBg, "SetPoint", "TOPRIGHT", contacts, "TOPRIGHT",
      -(M.CONTACT_SEARCH_MARGIN + M.SEARCH_PENCIL_GAP + M.SEARCH_PENCIL_SIZE),
      -M.CONTACT_SEARCH_MARGIN)
    call(searchBg, "SetHeight", M.CONTACT_SEARCH_HEIGHT)
    if layout.railOpen then
      call(searchBg, "Show")
    else
      call(searchBg, "Hide")
    end
  end
  -- Card 4 (Q6): the tab band under the composer, in the column only.
  if type(W.tabBar) == "table" then
    -- Anchor at the column's own left edge (railPart is 0 when the rail
    -- is closed): TabLeft already adds TAB_PAD_X, so anchoring at
    -- HEADER_PAD_X double-padded the first tab by 24px.
    local tabLeft = layout.railPart or 0
    -- Card 4 (Q6): the tab band is the column's bottom 32px, UNDER the
    -- composer and flush to the window's bottom edge; the composer footer
    -- sits directly on top of it (see below) and the well ends at the
    -- footer's top hairline. Spans the column's left edge to the window's
    -- right edge; TabWidth keeps the third tab short of the grip.
    call(W.tabBar, "ClearAllPoints")
    call(W.tabBar, "SetPoint", "BOTTOMLEFT", f, "BOTTOMLEFT", tabLeft, 0)
    call(W.tabBar, "SetPoint", "BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    call(W.tabBar, "SetHeight", M.TAB_BAR_HEIGHT)
    call(W.tabBar, "Show")
    if type(W.tabs) == "table" then
      for _, entry in pairs(W.tabs) do
        if type(entry) == "table" and type(entry.button) == "table" then
          call(entry.button, "ClearAllPoints")
          call(entry.button, "SetPoint", "BOTTOMLEFT", W.tabBar, "BOTTOMLEFT",
            Win.TabLeft(entry.index, layout.columnWidth, 0), M.TAB_INNER_GAP)
          call(entry.button, "SetSize", Win.TabWidth(layout.columnWidth), M.TAB_HEIGHT)
          call(entry.button, "Show")
          if type(entry.pill) == "table" then
            call(entry.pill, "ClearAllPoints")
            call(entry.pill, "SetPoint", "RIGHT", entry.button, "RIGHT", -M.TAB_PAD_X, 0)
            call(entry.pill, "SetWidth", M.TAB_PILL_SIZE * 2)
          end
          if entry.underline == nil and type(entry.button.CreateTexture) == "function" then
            local okU, under = pcall(entry.button.CreateTexture, entry.button, nil, "OVERLAY")
            if okU and type(under) == "table" then
              call(under, "SetHeight", M.TAB_UNDERLINE)
              call(under, "SetPoint", "BOTTOMLEFT", entry.button, "BOTTOMLEFT", 0, 0)
              call(under, "SetPoint", "BOTTOMRIGHT", entry.button, "BOTTOMRIGHT", 0, 0)
              local ur, ug, ub = T.R("accent")
              call(under, "SetColorTexture", ur, ug, ub, 1)
              entry.underline = under
            end
          end
        end
      end
    end
  end
  -- The Channels tab's "+" checklist picker in the search row's action slot
  -- — the pencil's slot (TOPRIGHT -8, -12, 24px), not beside the search box.
  if type(W.channelPick) == "table" then
    if Win.ActiveTab() == "channels" and layout.railOpen then
      call(W.channelPick, "ClearAllPoints")
      call(W.channelPick, "SetPoint", "TOPRIGHT", contacts, "TOPRIGHT",
        -M.CONTACT_SEARCH_MARGIN, -(M.CONTACT_SEARCH_MARGIN + T.space.xs))
      call(W.channelPick, "SetSize", M.SEARCH_PENCIL_SIZE, M.SEARCH_PENCIL_SIZE)
      call(W.channelPick, "Show")
    else
      call(W.channelPick, "Hide")
    end
  end
  if type(W.searchBox) == "table" then
    if layout.railOpen then
      call(W.searchBox, "Show")
    else
      call(W.searchBox, "Hide")
    end
  end
  if type(W.searchPencil) == "table" then
    local pencilOffsetX = -(M.CONTACT_SEARCH_MARGIN + 0)
    local pencilOffsetY = -(M.CONTACT_SEARCH_MARGIN + T.space.xs)
    call(W.searchPencil, "ClearAllPoints")
    call(W.searchPencil, "SetPoint", "TOPRIGHT", contacts, "TOPRIGHT",
      pencilOffsetX, pencilOffsetY)
    -- §2.1 action slot: the pencil is the Whispers tab's; Groups and
    -- Channels hide it (Channels shows "+" in the same slot instead).
    if layout.railOpen and Win.ActiveTab() == "whispers" then
      call(W.searchPencil, "Show")
    else
      call(W.searchPencil, "Hide")
    end
  end
  local list = W.railList
  if type(list) == "table" and type(list.frame) == "table" then
    call(list.frame, "ClearAllPoints")
    call(list.frame, "SetPoint", "TOPLEFT", contacts, "TOPLEFT", 0, -M.SEARCH_TOTAL_HEIGHT)
    call(list.frame, "SetSize", layout.contactsWidth, layout.contactsListHeight)
    if layout.railOpen then
      call(list.frame, "Show")
    else
      call(list.frame, "Hide")
    end
  end
  -- Layout B §2.6(1): the rail's empty line centres in the rail's list area —
  -- below the search row and the pencil, over the (empty) list. PaintRail
  -- decides whether it is shown (zero entries).
  local railEmpty = W.railEmpty
  if type(railEmpty) == "table" and type(contacts) == "table" then
    call(railEmpty, "ClearAllPoints")
    call(railEmpty, "SetPoint", "CENTER", contacts, "TOP", 0,
      -(M.SEARCH_TOTAL_HEIGHT + layout.contactsListHeight / 2))
  end
  local divider = W.divider
  if type(divider) == "table" then
    call(divider, "ClearAllPoints")
    call(divider, "SetPoint", "TOPLEFT", f, "TOPLEFT", layout.railWidth, -M.TOP_BAR_HEIGHT)
    call(divider, "SetSize", M.RAIL_DIVIDER, layout.contactsHeight)
    if layout.railOpen then
      call(divider, "Show")
    else
      call(divider, "Hide")
    end
  end
  local pane = W.transcriptPane
  if type(pane) == "table" then
    call(pane, "ClearAllPoints")
    call(pane, "SetPoint", "TOPLEFT", f, "TOPLEFT", layout.railPart, -M.TOP_BAR_HEIGHT)
    call(pane, "SetSize", layout.columnWidth, layout.threadHeight)
  end
  local transcriptList = W.transcriptList
  if type(transcriptList) == "table" and type(transcriptList.frame) == "table" then
    call(transcriptList.frame, "ClearAllPoints")
    call(transcriptList.frame, "SetPoint", "TOPLEFT", pane, "TOPLEFT", 0, 0)
    call(transcriptList.frame, "SetSize", layout.columnWidth, layout.threadHeight)
  end
  -- W-04: the empty state covers the same well, above every pooled row.
  if type(W.emptyHost) == "table" then
    call(W.emptyHost, "ClearAllPoints")
    call(W.emptyHost, "SetPoint", "TOPLEFT", pane, "TOPLEFT", 0, 0)
    call(W.emptyHost, "SetSize", layout.columnWidth, layout.threadHeight)
    if type(transcriptList) == "table" and type(transcriptList.frame) == "table" then
      local okL, listLevel = call(transcriptList.frame, "GetFrameLevel")
      if okL and type(listLevel) == "number" then
        -- Pooled rows ride list.frame + 2 (the bubble + 3): +4 clears them.
        call(W.emptyHost, "SetFrameLevel", listLevel + 4)
      end
    end
    if type(W.emptyState) == "table" then
      call(W.emptyState, "SetWidth", math.max(40, layout.columnWidth - M.TRANSCRIPT_PAD * 2))
    end
  end
  -- Composer footer: the conversation column's bottom band (one line 48 tall,
  -- one COMPOSER_LINE_HEIGHT per extra visible line to the COMPOSER_MAX_LINES
  -- cap); the well stops one hairline above it. Inside: the box at 8x12 padding
  -- (32 tall at one line, grown with the footer), and Send the box's own
  -- height, 56 wide, 4px clear of the grip — its top on the box's top.
  local footer = W.composerFooter
  if type(footer) == "table" then
    call(footer, "ClearAllPoints")
    -- Directly above the tab band (Q6): no gap, no overlap.
    call(footer, "SetPoint", "BOTTOMLEFT", f, "BOTTOMLEFT", layout.railPart, M.TAB_BAR_HEIGHT)
    call(footer, "SetPoint", "BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, M.TAB_BAR_HEIGHT)
    call(footer, "SetHeight", layout.composerHeight)
  end
  local composerBg = W.composerBg
  if type(composerBg) == "table" then
    call(composerBg, "ClearAllPoints")
    call(composerBg, "SetPoint", "TOPLEFT", footer, "TOPLEFT", M.COMPOSER_PAD_X, -M.COMPOSER_PAD_Y)
    call(composerBg, "SetPoint", "TOPRIGHT", footer, "TOPRIGHT",
      -(M.SEND_RIGHT_INSET + M.SEND_BUTTON_WIDTH + M.EMOJI_BUTTON_WIDTH + M.QUICK_BUTTON_WIDTH
        + 3 * M.SEND_BUTTON_GAP), -M.COMPOSER_PAD_Y)
    call(composerBg, "SetHeight", layout.composerEditHeight)
  end
  if type(W.quickBtn) == "table" then
    call(W.quickBtn, "ClearAllPoints")
    call(W.quickBtn, "SetPoint", "TOPRIGHT", footer, "TOPRIGHT",
      -(M.SEND_RIGHT_INSET + M.SEND_BUTTON_WIDTH + M.EMOJI_BUTTON_WIDTH + 2 * M.SEND_BUTTON_GAP), -M.COMPOSER_PAD_Y)
    call(W.quickBtn, "SetSize", M.QUICK_BUTTON_WIDTH, layout.composerEditHeight)
  end
  if type(W.emojiBtn) == "table" then
    call(W.emojiBtn, "ClearAllPoints")
    call(W.emojiBtn, "SetPoint", "TOPRIGHT", footer, "TOPRIGHT",
      -(M.SEND_RIGHT_INSET + M.SEND_BUTTON_WIDTH + M.SEND_BUTTON_GAP), -M.COMPOSER_PAD_Y)
    call(W.emojiBtn, "SetSize", M.EMOJI_BUTTON_WIDTH, layout.composerEditHeight)
  end
  if type(W.sendBtn) == "table" then
    call(W.sendBtn, "ClearAllPoints")
    call(W.sendBtn, "SetPoint", "TOPRIGHT", footer, "TOPRIGHT", -M.SEND_RIGHT_INSET, -M.COMPOSER_PAD_Y)
    call(W.sendBtn, "SetSize", M.SEND_BUTTON_WIDTH, layout.composerEditHeight)
  end
  -- W-01: the status line runs the footer's width beside the box's margins.
  if type(W.sendStatusLine) == "table" then
    call(W.sendStatusLine, "SetWidth", math.max(40, layout.columnWidth - M.COMPOSER_PAD_X * 2
      - M.SEND_RIGHT_INSET - M.SEND_BUTTON_WIDTH - M.SEND_BUTTON_GAP))
  end
  -- Bundle A-2: another character's history is read-only — the composer is not
  -- usable for that thread: the box (and the placeholder inside it) and Send
  -- step aside while the footer's status band carries the read-only marker.
  local composerUsable = layout.readOnly ~= true
  if type(W.composerBg) == "table" then
    if composerUsable then call(W.composerBg, "Show") else call(W.composerBg, "Hide") end
  end
  if type(W.composer) == "table" then
    if composerUsable then call(W.composer, "Show") else call(W.composer, "Hide") end
  end
  if type(W.composerPlaceholder) == "table" and not composerUsable then
    call(W.composerPlaceholder, "Hide")
  end
  if type(W.sendBtn) == "table" then
    if composerUsable then call(W.sendBtn, "Show") else call(W.sendBtn, "Hide") end
  end
  if type(W.emojiBtn) == "table" then
    if composerUsable then call(W.emojiBtn, "Show") else call(W.emojiBtn, "Hide") end
  end
  if type(W.quickBtn) == "table" then
    -- Composer extras (N3): no saved quick replies, no Quick button —
    -- it no-ops at zero. Relayout repaints on every Refresh, so the
    -- button appears/disappears with the saved list.
    if composerUsable and #Win.QuickReplyOptions() > 0 then call(W.quickBtn, "Show") else call(W.quickBtn, "Hide") end
  end
  if type(W.grip) == "table" then
    call(W.grip, "ClearAllPoints")
    call(W.grip, "SetPoint", "BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    call(W.grip, "SetSize", M.GRIP_SIZE, M.GRIP_SIZE)
  end
  if type(W.newTargetBg) == "table" and type(pane) == "table" then
    -- The new-target strip is re-homed to the CONVERSATION COLUMN: centred on
    -- the transcript pane's top edge with T.space.xs of air under the header,
    -- columnWidth - 2 x TRANSCRIPT_PAD wide, TARGET_HEIGHT 32 tall.
    call(W.newTargetBg, "ClearAllPoints")
    call(W.newTargetBg, "SetPoint", "TOP", pane, "TOP", 0, -T.space.xs)
    call(W.newTargetBg, "SetSize", math.max(40, layout.columnWidth - M.TRANSCRIPT_PAD * 2),
      M.TARGET_HEIGHT)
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
  -- The row spans the rail (minus the scroll cue's gutter; 208 in a 220 rail);
  -- its own padding is ROW_PAD_X by ROW_PAD_Y, and the state bar sits at its
  -- very left edge.
  local rowWidth = (layout and tonumber(layout.railRowWidth))
    or math.max(40, M.RAIL_WIDTH - T.size.scrollCueGutter)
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
      row._realName = entry.nickname ~= nil and entry.realName or nil
      call(row, "SetWidth", rowWidth)
      call(row, "Show")
      setText(row._name, entry.displayName)
      if type(row._name) == "table" then
        -- A1: the name's fallback (no class known) is the pack's warm cream
        -- tier (hearthCream); a known class keeps its class colour (a recorded
        -- below-floor delta for DK/SHM/DH, §8.1 — out of this card's diff).
        local r, g, b = T.ClassColor(entry.classTag)
        if r ~= nil then
          call(row._name, "SetTextColor", r, g, b, 1)
        else
          local tr, tg, tb, ta = T.R("hearthCream")
          call(row._name, "SetTextColor", tr, tg, tb, ta)
        end
      end
      -- The comm channel's typing line: while the contact's client says it is
      -- typing, the row's preview line reads "typing…" in the pack's own
      -- statusGreen (the Seen line's token) instead of the last-message
      -- preview. It ends when the signal clears, the TTL expires or the send
      -- lands — the row then paints its preview again.
      local typing = commTyping(rt, entry.key)
      if typing then
        setText(row._preview, commWord("TYPING_TEXT", "typing…"))
      else
        setText(row._preview, entry.preview)
      end
      if type(row._preview) == "table" then
        local pr, pg, pb = T.R(typing and "statusGreen" or "textSecondary")
        call(row._preview, "SetTextColor", pr, pg, pb, 1)
      end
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
      row._realName = nil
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
  -- Layout B §2.6(1): the rail's empty state paints only while the rail has
  -- zero rows to paint — and never while the drawer is closed (the pane is
  -- hidden then anyway). One entry or more hides it again.
  if type(W.railEmpty) == "table" then
    setText(W.railEmpty, Win.EmptyRailText())
    if #entries == 0 and (layout == nil or layout.railOpen ~= false) then
      call(W.railEmpty, "Show")
    else
      call(W.railEmpty, "Hide")
    end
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
  -- Composer extras: the reaction line under a bubble (glyph + sender per
  -- reaction, like the Seen line below it).
  row._reactions = T.Text(row, "small", "textSecondary", "")
  for _, key in ipairs({ "_seen", "_sender", "_time", "_system", "_reactions" }) do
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
    -- Composer extras: right-click a bubble -> the per-message menu
    -- (Reply / Copy text / Reactions), whisper threads only. Plain mouse
    -- only — no protected call, so it is combat-safe.
    call(bubble, "EnableMouse", true)
    call(bubble, "SetScript", "OnMouseDown", function(_, button)
      if button == "RightButton" then
        Win.OpenMessageMenu(row._conversationKey, row._messageId, nil, nil, row._wireId)
      end
    end)
    -- Live item/spell links in the bubble text (A10): click opens via
    -- SetItemRef, shift-click inserts into our own composer. Placed on the
    -- bubble Frame (not the FontString) so the client dispatches link clicks.
    call(bubble, "SetHyperlinksEnabled", true)
    call(bubble, "SetScript", "OnHyperlinkClick", Win.OnHyperlinkClick)
    local fs = T.Text(bubble, "body", "textPrimary", "")
    row._text = fs
    if type(fs) == "table" then
      sizeText(fs, M.BODY_SIZE)
      call(fs, "SetWordWrap", true)
      call(fs, "SetJustifyH", "LEFT")
      call(fs, "SetJustifyV", "TOP")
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
  for _, key in ipairs({ "_seen", "_sender", "_time", "_system", "_reactions" }) do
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
      -- Card 4 (§5.2): class colour only when it clears 4.5:1 on panelDeep,
      -- hearthCream below the floor, textPrimary when unknown.
      local r, g, b = Win.ClassWellColor(descriptor.classTag)
      call(row._sender, "SetTextColor", r, g, b, 1)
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
  -- Card 4 (Q4): a mention paints the matched word in accent — paint-time
  -- only, the stored text is unchanged. Both Groups and Channels.
  if not outgoing and descriptor.mention == true and type(W.Mention) == "table"
    and type(W.Mention.HighlightText) == "function" and type(W.rt) == "table" then
    local ar, ag, ab = T.R("accent")
    local function byte(v)
      return string.format("%02x", math.floor(math.max(0, math.min(1, tonumber(v) or 0)) * 255 + 0.5))
    end
    text = W.Mention.HighlightText(text, W.rt.localPlayerName, byte(ar) .. byte(ag) .. byte(ab), W.rt.localPlayerFullName)
  end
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

  -- Composer extras: reactions ride directly under the bubble (glyph +
  -- sender per reaction), aligned to the bubble's side.
  local reactionsLine = reactionsText(descriptor.reactions)
  if type(row._reactions) == "table" then
    if reactionsLine ~= nil then
      setText(row._reactions, reactionsLine)
      call(row._reactions, "SetJustifyH", outgoing and "RIGHT" or "LEFT")
      call(row._reactions, "SetWidth", math.max(40, columnWidth - pad * 2))
      y = y + M.REACTION_GAP
      call(row._reactions, "SetPoint", outgoing and "TOPRIGHT" or "TOPLEFT", row, outgoing and "TOPRIGHT" or "TOPLEFT", outgoing and -pad or pad, -y)
      call(row._reactions, "Show")
      y = y + math.max(M.REACTION_HEIGHT, math.ceil(stringHeightOf(row._reactions, M.REACTION_HEIGHT)))
    else
      setText(row._reactions, "")
      call(row._reactions, "Hide")
    end
  end

  -- The Seen read line: 4px under the last read outgoing bubble, right-aligned
  -- in 11px statusGreen. Bundle A-2: the line names the sending character —
  -- "Seen 9:41 PM — You – Mightie" (the store is account-wide, so the Seen
  -- line says which of the player's characters sent it); a line recorded
  -- before characters were kept (no senderName) reads "Seen 9:41 PM".
  if outgoing and descriptor.seenAt ~= nil then
    local seenText = "Seen " .. Win.FormatClock(descriptor.seenAt)
    if type(descriptor.senderName) == "string" and descriptor.senderName ~= "" then
      seenText = seenText .. " — You – " .. descriptor.senderName
    end
    setText(row._seen, seenText)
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
  if type(row._reactions) == "table" then call(row._reactions, "Hide") end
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
      row._wireId = descriptor.wireId
      row._conversationKey = key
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
      row._wireId = nil
      row._conversationKey = nil
      row._kind = nil
      call(row, "Hide")
    end
  end

  -- W-04: a blank transcript explains itself — the one centred muted line
  -- ("press + New … /mpw hide …") shows only while nothing was painted.
  if type(W.emptyState) == "table" then
    if painted == 0 then
      -- Card 4: a thread's empty well names the thread; a tab with no
      -- selection (ActiveKey() == nil included — never stale text from the
      -- previous tab) points at the tab; the whisper default stands otherwise.
      local activeConv = Win.ActiveKey() ~= nil and type(W.rt) == "table"
        and type(W.rt.store) == "table" and Store.Find(W.rt.store, Win.ActiveKey()) or nil
      local threadTitle = activeConv ~= nil and Win.ThreadTitle(activeConv) or nil
      if threadTitle ~= nil then
        setText(W.emptyState, "No messages yet in " .. threadTitle .. ".")
      elseif Win.ActiveTab() ~= "whispers" then
        setText(W.emptyState, "No messages yet. Select a thread, or pick a channel from the + checklist.")
      else
        setText(W.emptyState, Win.EMPTY_TRANSCRIPT_TEXT)
      end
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
  -- Bundle A-2: the read-only marker (another character's history) outranks a
  -- refused-send record in the same band — a read-only thread is never sent.
  local text = Win.ReadOnlyNotice(key) or Win.SendStatusText(Win.SendStatus(key))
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
  -- toggle / /mpw / auto-open, where the window opens on the active or most
  -- recent conversation without a Select.
  if W._toastKey ~= nil and Win.IsConversationOpen(W._toastKey) then
    Win.HideToast()
  end
  -- Composer extras (B2): painting the active thread loads its draft
  -- when the box was never loaded for it (re-open / thread reopen),
  -- and never clobbers text already loaded for the active key.
  restoreDraftIfNeeded()
  local layout = Win.Relayout()
  local rt = W.rt
  local entries = Win.BuildEntries(rt, W._search)
  Win.PaintRail(entries)
  local activeKey = Win.ActiveKey()
  -- The thread header (toggle + pill + caption, class icon + name + status,
  -- the "..." menu's visibility) paints in one place (Layout B §2.4.1 / A1);
  -- the Pin button it used to flip now lives on the rail row strip + the menu.
  W.layout = layout
  Win.PaintHeaderThread()
  -- Card 4: the tab band's pills and underline repaint with the rail.
  Win.PaintTabs()
  -- The composer's chrome (Send readiness, the Enter-to-send placeholder)
  -- belongs to whatever the box holds right now.
  refreshComposerChrome()
  paintSendStatus(activeKey)
  Win.PaintTranscript()
  return true
end

-- ── The thread header paint (Layout B §2.4.1 + AMENDMENT A1) ─────────────────
-- One place paints what the header says: the rail toggle's glyph, tooltip and
-- unread pill; the thread's class icon; the name (class colour while the class
-- colour clears 4.5:1 on the header base, else the pack's warm cream tier;
-- "Whispers" in accent gold when no thread is selected); the presence glyph in
-- its reserved slot; and the "..." menu's visibility (hidden with no thread).
-- Card 4 (Q6): paint the tab band — active tab in accent with its underline,
-- others textSecondary; each pill shows its family's unread count (Q2:
-- channels mention-only, which the store already applies).
function Win.PaintTabs()
  local active = Win.ActiveTab()
  if type(W.tabs) ~= "table" then
    return
  end
  for tab, entry in pairs(W.tabs) do
    if type(entry) == "table" and type(entry.button) == "table" then
      local isActive = tab == active
      if type(entry.label) == "table" then
        local r, g, b
        if isActive then
          r, g, b = T.R("accent")
        else
          r, g, b = T.R("textSecondary")
        end
        call(entry.label, "SetTextColor", r, g, b, 1)
      end
      local unread = Win.TabUnread(tab)
      if type(entry.pill) == "table" then
        -- §2.1: the count pill shows on an inactive tab only — the active
        -- tab's rows (and the toggle pill, rail closed) carry the counts.
        if unread > 0 and not isActive then
          local cr, cg, cb = T.R("accent")
          local hex = string.format("%02x%02x%02x",
            math.floor((cr or 0) * 255 + 0.5), math.floor((cg or 0) * 255 + 0.5),
            math.floor((cb or 0) * 255 + 0.5))
          setText(entry.pill, "|cff" .. hex .. Win.BadgeText(unread) .. "|r")
          call(entry.pill, "Show")
        else
          call(entry.pill, "Hide")
        end
      end
      -- Accent underline under the active tab only.
      if entry.underline ~= nil then
        call(entry.underline, isActive and "Show" or "Hide")
      end
    end
  end
end

function Win.PaintHeaderThread()
  local rt = W.rt
  local layout = W.layout
  local hl = W.headerLayout or {}
  local railOpen = not (layout and layout.railOpen == false)
  -- 1. The rail toggle: ">" closed, "<" open; the pill counts UnreadTotal() and
  -- shows only while the rail is closed (open rail → the rows carry it).
  if type(W.railToggle) == "table" then
    local glyph = railOpen and M.GLYPH_RAIL_OPEN or M.GLYPH_RAIL_CLOSED
    if type(W.railToggle._label) == "table" then
      setText(W.railToggle._label, glyph)
    end
    call(W.railToggle, "SetText", glyph)
    W.railToggle._tip = {
      title = M.HEADER_RAIL_CAPTION,
      body = railOpen and "Hide the contacts rail. Tab does it while you are typing."
        or "Show the contacts rail. Tab does it while you are typing.",
    }
    paintHeaderButton(W.railToggle)
  end
  if type(W.railCaption) == "table" then
    -- §2.1: the caption is the tab's rail name — "Contacts" on Whispers,
    -- never the tab label "Whispers".
    setText(W.railCaption, M.RAIL_CAPTIONS[Win.ActiveTab()] or M.HEADER_RAIL_CAPTION)
    if type(W.railCaption) == "table" then
      sizeText(W.railCaption, M.LABEL_SIZE)
    end
  end
  local pillText = (not railOpen) and Win.BadgeText(Win.UnreadTotal()) or nil
  if type(W.togglePill) == "table" then
    if pillText ~= nil then
      setText(W.togglePillText, pillText)
      local pillWidth = Win.BadgePillWidth(pillText)
      call(W.togglePill, "SetSize", pillWidth, M.ICON_BADGE_HEIGHT)
      call(W.togglePill, "Show")
      if type(W.togglePillRim) == "table" then
        call(W.togglePillRim, "SetSize", pillWidth + M.ICON_BADGE_RIM * 2,
          M.ICON_BADGE_HEIGHT + M.ICON_BADGE_RIM * 2)
        call(W.togglePillRim, "Show")
      end
    else
      setText(W.togglePillText, "")
      call(W.togglePill, "Hide")
      if type(W.togglePillRim) == "table" then
        call(W.togglePillRim, "Hide")
      end
    end
  end
  -- 2. The thread cluster: class icon + name + presence glyph, or "Whispers"
  -- when no thread is selected (no icon, no status).
  local key = Win.ActiveKey()
  local conversation, draft = nil, nil
  if key ~= nil and type(rt) == "table" and type(rt.store) == "table" then
    conversation = Store.Find(rt.store, key)
    if conversation == nil then
      draft = draftTarget(rt, key)
    end
  end
  local hasThread = key ~= nil and (type(conversation) == "table" or draft ~= nil)
  local name, classTag, statusKind = "Whispers", nil, nil
  local realName, nickname = nil, nil
  if hasThread then
    local clashes = Win.CollectClashingBattleTags(rt.store)
    local rawName
    if type(conversation) == "table" then
      local threadTitle = Win.ThreadTitle(conversation)
      if threadTitle ~= nil then
        -- Card 4 thread: title only (no class icon, no person metadata).
        name = threadTitle
        realName = threadTitle
        nickname = nil
        classTag = nil
        statusKind = nil
        rawName = threadTitle
      else
        rawName = conversation.displayName or conversation.contactDisplayName
          or conversation.battleTag or key
        classTag = conversation.classTag
        statusKind = Win.StatusGlyph(conversation)
        -- Bundle A-2: the nickname overrides the displayed name; the real name
        -- stays reachable on the second line.
        name, realName, nickname = Win.ContactDisplayName(conversation, clashes)
      end
    else
      rawName = draft.metadata.displayName or draft.metadata.battleTag or key
      classTag = draft.metadata.classTag
      name = Win.DisplayName(rawName, clashes)
      realName = name
    end
    if type(name) ~= "string" or name == "" then
      name = Win.DisplayName(rawName, clashes)
    end
  end
  -- Bundle A-2: the contact note (right-aligned on the name row). The note
  -- shrinks the name's width cap so the two never collide; it hides below
  -- HEADER_NOTE_MIN_WIDTH (the original's rule) rather than wrapping.
  local note = hasThread and type(conversation) == "table" and conversation.note or nil
  if type(note) == "string" then
    note = string.match(note, "^%s*(.-)%s*$")
  end
  if type(note) ~= "string" or note == "" then
    note = nil
  end
  local noteShownWidth = 0
  local titleCap = nil
  if type(W.headerNote) == "table" then
    local cap = tonumber(hl.noteWidth) or 0
    if hasThread and note ~= nil and cap >= M.HEADER_NOTE_MIN_WIDTH then
      noteShownWidth = cap
      local ar, ag, ab = T.R("accent")
      setText(W.headerNote,
        colorEscape(ar, ag, ab) .. M.HEADER_NOTE_LABEL .. "|r " .. note)
      call(W.headerNote, "SetWidth", noteShownWidth)
      call(W.headerNote, "Show")
    else
      setText(W.headerNote, "")
      call(W.headerNote, "Hide")
    end
  end
  if type(W.headerClassIcon) == "table" then
    local iconPath, iconLeft, iconRight, iconTop, iconBottom = T.ClassIcon(classTag)
    if iconPath ~= nil then
      call(W.headerClassIcon, "SetTexture", iconPath)
      call(W.headerClassIcon, "SetTexCoord", iconLeft, iconRight, iconTop, iconBottom)
      call(W.headerClassIcon, "Show")
    else
      call(W.headerClassIcon, "Hide")
    end
  end
  if type(W.title) == "table" then
    setText(W.title, name)
    local threadLeft = hl.threadLeft or Win.ThreadLeft(railOpen)
    local left = hasThread and (hl.nameLeft or (threadLeft + M.HEADER_ICON_SIZE + M.HEADER_TITLE_GAP))
      or threadLeft
    local titleY = type(hl.titleY) == "number" and hl.titleY or M.HEADER_TITLE_Y
    call(W.title, "ClearAllPoints")
    call(W.title, "SetPoint", "LEFT", W.header, "LEFT", left, titleY)
    if type(hl.nameWidth) == "number" then
      local cap = math.max(40, hl.nameWidth)
      if noteShownWidth > 0 and type(hl.noteRight) == "number" and type(hl.nameLeft) == "number" then
        -- The note's left edge bounds the name (never under the note).
        local noteLeft = hl.noteRight - noteShownWidth
        cap = math.max(40, math.min(cap, noteLeft - hl.nameLeft - M.HEADER_NOTE_GAP))
      end
      titleCap = cap
      call(W.title, "SetWidth", cap)
    end
    local r, g, b
    if hasThread then
      r, g, b = Win.ClassHeaderColor(classTag)
    end
    if r ~= nil then
      call(W.title, "SetTextColor", r, g, b, 1)
    elseif hasThread then
      local cr, cg, cb = T.R("hearthCream")
      call(W.title, "SetTextColor", cr, cg, cb, 1)
    else
      local ar, ag, ab = T.R("accent")
      call(W.title, "SetTextColor", ar, ag, ab, 1)
    end
  end
  -- 3. The comm channel's badge (Comm.lua): "(Uses MP)" for a contact whose
  -- client answered the hello handshake and is still inside the presence TTL,
  -- "(Invite)" for one that has not — the badge's other half. Hidden while no
  -- thread is open. Both are pack tokens (accent / textSecondary).
  local typing = hasThread and commTyping(rt, key) or false
  local isThread = hasThread and type(conversation) == "table" and Win.ThreadTitle(conversation) ~= nil
  if type(W.headerBadge) == "table" then
    if hasThread and not isThread then
      if commPeer(rt, key) then
        setText(W.headerBadge, commWord("BADGE_PEER", "(Uses MP)"))
        local ar, ag, ab = T.R("accent")
        call(W.headerBadge, "SetTextColor", ar, ag, ab, 1)
      else
        setText(W.headerBadge, commWord("BADGE_INVITE", "(Invite)"))
        local sr, sg, sb = T.R("textSecondary")
        call(W.headerBadge, "SetTextColor", sr, sg, sb, 1)
      end
      call(W.headerBadge, "ClearAllPoints")
      call(W.headerBadge, "SetPoint", "LEFT", W.title or W.header, "RIGHT",
        M.HEADER_BADGE_GAP, 0)
      call(W.headerBadge, "Show")
    else
      setText(W.headerBadge, "")
      call(W.headerBadge, "Hide")
    end
  end
  -- 4. The typing line: while the peer's client says it is typing the presence
  -- slot reads "typing…" in statusGreen (right-aligned on the slot's right
  -- edge) and the status glyph gives way to it; the title's width cap shrinks
  -- by HEADER_TYPING_RESERVE so a long name never runs under the word.
  local statusText = hasThread and (Win.GlyphText(statusKind) or "") or ""
  if typing then
    statusText = ""
  end
  if type(W.headerStatus) == "table" then
    setText(W.headerStatus, statusText)
  end
  if type(W.headerTyping) == "table" then
    if typing then
      setText(W.headerTyping, commWord("TYPING_TEXT", "typing…"))
      call(W.headerTyping, "Show")
    else
      setText(W.headerTyping, "")
      call(W.headerTyping, "Hide")
    end
  end
  if type(W.title) == "table" and type(hl.nameWidth) == "number" and typing then
    local baseCap = titleCap or hl.nameWidth
    call(W.title, "SetWidth", math.max(40, baseCap - M.HEADER_TYPING_RESERVE))
  end
  -- 5. Bundle A-2: the header's second line — the real name while a nickname
  -- is shown, then level / race / class from the fresh /who cache (the level in
  -- its own difficulty colour, the original's treatment) and the presence word
  -- ("Online" in statusGreen, "Offline – last online <duration>" otherwise).
  -- Unknown stays unknown: a field the cache has no answer for is left out,
  -- and with nothing known the line hides.
  local parts = {}
  if not isThread then
    if hasThread and nickname ~= nil and type(realName) == "string" and realName ~= "" then
      parts[#parts + 1] = realName
    end
    local whoLine = hasThread and type(conversation) == "table"
      and whoCall("CachedLine", rt, conversation) or nil
    if type(whoLine) == "table" then
      -- Bundle B: showPlayerLevels (default ON) gates only the level
      -- word; race and class still show when the toggle is off.
      if Win.SettingOn("showPlayerLevels", true) and type(whoLine.level) == "number" then
        local levelText = "Level " .. tostring(whoLine.level)
        local lr, lg, lb = whoCall("LevelColor", whoLine.level)
        if type(lr) == "number" then
          parts[#parts + 1] = colorEscape(lr, lg, lb) .. levelText .. "|r"
        else
          parts[#parts + 1] = levelText
        end
      end
      if type(whoLine.raceName) == "string" then
        parts[#parts + 1] = whoLine.raceName
      end
      if type(whoLine.className) == "string" then
        parts[#parts + 1] = whoLine.className
      end
    end
    local presenceText = hasThread and type(conversation) == "table"
      and whoCall("PresenceText", rt, conversation) or nil
    if type(presenceText) == "string" and presenceText ~= "" then
      local whoModule = W.Who
      local onlineText = type(whoModule) == "table" and whoModule.ONLINE_TEXT or "Online"
      if presenceText == onlineText then
        local gr, gg, gb = T.R("statusGreen")
        parts[#parts + 1] = colorEscape(gr, gg, gb) .. presenceText .. "|r"
      else
        parts[#parts + 1] = presenceText
      end
    end
  end
  if type(W.headerSub) == "table" then
    if #parts > 0 then
      setText(W.headerSub, table.concat(parts, "  -  "))
      call(W.headerSub, "Show")
    else
      setText(W.headerSub, "")
      call(W.headerSub, "Hide")
    end
  end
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

-- Card 4 (Q1): opt in / out of a channel. Tick = track; untick = stop
-- capture and hide the row (the stored record stays under retention).
-- The tracked set is per character (MightiePackWhisperCharDB.trackedChannels).
--
-- P2 (live on 55845fe: ticking General left the rail reading "No channels
-- tracked"): the tracked set was written, but the rail is built from stored
-- conversations (Win.BuildEntries) and no thread existed for a channel that
-- had never carried a line — so a tick produced zero rows until a message
-- happened to arrive. A tick now also gives the channel its (empty) thread
-- at once, so the row is on the rail on the same refresh and is clickable
-- straight away; the store's own "unused" rule keeps an empty record out of
-- eviction and retention.
function Win.ToggleChannelTrack(baseName, on)
  if type(baseName) ~= "string" or baseName == "" then
    return false
  end
  local rt = W.rt
  local char = type(rt) == "table" and rt.characterState or nil
  if type(char) ~= "table" then
    return false
  end
  local trimmed = TextLimits.Trim(baseName)
  if type(trimmed) ~= "string" or trimmed == "" then
    return false
  end
  local ok, lowered = pcall(string.lower, trimmed)
  if not ok or type(lowered) ~= "string" then
    return false
  end
  char.trackedChannels = type(char.trackedChannels) == "table" and char.trackedChannels or {}
  if on then
    char.trackedChannels[lowered] = true
    if type(rt.store) == "table" and Identity ~= nil
      and type(Identity.ChannelKey) == "function" then
      local key = Identity.ChannelKey(trimmed)
      if key ~= nil and Store.Find(rt.store, key) == nil then
        Store.EnsureConversation(rt.store, key, {
          family = "channel",
          channel = "CHANNEL",
          title = trimmed,
          channelBaseName = trimmed,
        })
      end
    end
  else
    char.trackedChannels[lowered] = nil
  end
  Win.RequestRefresh("channels")
  return true
end

-- Ruth's #480 note: Win.RepairTrackedChannelThreads re-creates the empty thread
-- of any ticked channel at every Bind, so deleting a channel thread while the
-- channel was still ticked brought the row straight back. Deleting the thread
-- now unticks the channel too — clear the matching trackedChannels entry with
-- the same trim+lower normalisation ToggleChannelTrack writes — and the
-- recording gate (rt.isChannelTracked) reads that set, so it refuses the
-- channel from then on. Returns true when a tick was cleared.
function Win.UntickChannelForThread(rt, key)
  if type(rt) ~= "table" or type(key) ~= "string" then
    return false
  end
  if string.sub(key, 1, 9) ~= "channel::" then
    return false
  end
  local trimmed = TextLimits.Trim(string.sub(key, 10))
  if type(trimmed) ~= "string" or trimmed == "" then
    return false
  end
  local ok, lowered = pcall(string.lower, trimmed)
  if not ok or type(lowered) ~= "string" then
    return false
  end
  local char = type(rt.characterState) == "table" and rt.characterState or nil
  local tracked = type(char) == "table" and char.trackedChannels or nil
  if type(tracked) ~= "table" or tracked[lowered] == nil then
    return false
  end
  tracked[lowered] = nil
  return true
end

-- A tracked channel whose thread record is missing — ticked under a build
-- that wrote only the opt-in set, so the tick stuck in trackedChannels but
-- no record existed until a line arrived — gets its empty thread back at
-- Bind, so the rail lists it on the first open after the upgrade. The
-- display name is the tracked key with its words capitalised (the original
-- casing was never saved for those; a record created since keeps its own).
local function displayChannelName(lowerName)
  local text = tostring(lowerName or "")
  local capped = string.gsub(text, "(%a)([%w']*)", function(first, rest)
    return string.upper(first) .. rest
  end)
  return capped
end

function Win.RepairTrackedChannelThreads(rt)
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return 0
  end
  local char = type(rt.characterState) == "table" and rt.characterState or nil
  local tracked = char ~= nil and char.trackedChannels or nil
  if type(tracked) ~= "table" or Identity == nil
    or type(Identity.ChannelKey) ~= "function" then
    return 0
  end
  local repaired = 0
  for lowerName, on in pairs(tracked) do
    if on == true and type(lowerName) == "string" and lowerName ~= "" then
      local key = Identity.ChannelKey(lowerName)
      if key ~= nil and Store.Find(rt.store, key) == nil then
        local display = displayChannelName(lowerName)
        Store.EnsureConversation(rt.store, key, {
          family = "channel",
          channel = "CHANNEL",
          title = display,
          channelBaseName = display,
        })
        repaired = repaired + 1
      end
    end
  end
  return repaired
end

function Win.IsChannelTracked(baseName)
  if type(baseName) ~= "string" then
    return false
  end
  local trimmed = TextLimits.Trim(baseName)
  if type(trimmed) ~= "string" or trimmed == "" then
    return false
  end
  local rt = W.rt
  if type(rt) == "table" and type(rt.isChannelTracked) == "function" then
    return rt.isChannelTracked(trimmed) == true
  end
  local char = type(rt) == "table" and rt.characterState or nil
  local tracked = type(char) == "table" and char.trackedChannels or nil
  if type(tracked) ~= "table" then
    return false
  end
  local ok, lowered = pcall(string.lower, trimmed)
  return ok and tracked[lowered] == true
end

-- The Channels tab's + checklist: every joined channel with a tick.
function Win.ChannelChecklistOptions()
  local rt = W.rt
  local Actions = W.Actions
  if type(Actions) ~= "table" or type(Actions.JoinedChannels) ~= "function" then
    return {}
  end
  local joined = Actions.JoinedChannels(rt)
  if type(joined) ~= "table" or #joined == 0 then
    return { { value = "none", label = "No channels joined", disabled = true } }
  end
  local options = {}
  for _, name in ipairs(joined) do
    options[#options + 1] = {
      value = name,
      label = name,
      checked = Win.IsChannelTracked(name),
    }
  end
  return options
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
  -- Composer extras: the box still holds the OUTGOING thread's unsent
  -- text — save it under the old key before the switch, then restore the
  -- incoming thread's draft once the active key moves.
  local previousKey = Win.ActiveKey()
  if previousKey ~= nil and previousKey ~= key then
    saveActiveDraft()
  end
  local char = type(rt.characterState) == "table" and rt.characterState or nil
  if char ~= nil then
    local keyTab = tabForFamily(familyOfKey(key))
    if Win.ActiveTab() ~= keyTab then
      -- A thread selected from outside its own tab (an incoming whisper, /wm
      -- reply, the New target): bring its tab forward. The tab being left
      -- keeps its remembered key untouched.
      char.activeTab = keyTab
      Win.ClearSearch()
    end
    rememberActiveKey(char, keyTab, key)
  end
  -- Opening a real conversation always ends a held "+ New" target (W-03).
  W._draft = nil
  Store.MarkRead(rt.store, key)
  if previousKey ~= key then
    restoreDraft(key)
  else
    -- Clicking the already-active contact must not wipe the stored
    -- draft: restore only if the box was never loaded for it (the
    -- post-/reload case); a loaded box keeps the player's text.
    restoreDraftIfNeeded()
  end
  -- Bundle A-2: another character's history is read-only — the composer is not
  -- usable for that thread, so focus leaves it; a shared / own thread asks the
  -- quiet /who for the header's second line (inside the click: Who.MaybeLookup
  -- is the rate-limited, cached, combat-safe gate).
  if Win.ReadOnlyNotice(key) ~= nil then
    Win.ClearComposerFocus()
  elseif not (Identity ~= nil and type(Identity.FamilyOfKey) == "function"
    and Identity.FamilyOfKey(key) ~= "whisper") then
    -- A thread has no level/race/class/presence: no /who lookup for it.
    whoCall("MaybeLookup", rt, key)
  end
  -- Card 4: threads never touch the comm channel (no hello, no Seen ack).
  local isThread = Identity ~= nil and type(Identity.FamilyOfKey) == "function"
    and Identity.FamilyOfKey(key) ~= "whisper"
  if not isThread then
    commCall("Hello", rt, key)
    commCall("OnConversationRead", rt, key)
  end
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
  -- Composer extras (B2): the active key survives a /reload, but no
  -- Select runs on re-open — restore its draft before first paint.
  restoreDraftIfNeeded()
  Win.Relayout()
  Win.Refresh()
  -- Opening the window never auto-opens the rail (§2.3): the snapshot makes the
  -- unread that was waiting while the window was hidden count as already seen.
  Win.SnapshotUnread()
  -- Bundle B: autoFocusChatInput puts the caret in the composer on
  -- open (default OFF — an incoming whisper never focuses, A10).
  if Win.SettingOn("autoFocusChatInput", false) then
    Win.FocusComposer()
  end
  return true
end

function Win.Hide()
  -- Composer extras: hiding the window with a quote pending restores the
  -- pre-quote composer text (same rule as the first Escape).
  Win.CancelQuoteRestore()
  Win.CloseMessageMenu()
  Win.ClearComposerFocus()
  if type(Win.CloseEmojiPalette) == "function" then
    Win.CloseEmojiPalette()
  end
  -- Closing the window ends any typing signal on the comm channel.
  commCall("StopTyping", W.rt)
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

-- The conversation /mpw opens on: the active one when it still exists, else the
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
    -- Reopen on the ACTIVE TAB's most recent thread, never another tab's: a
    -- window-wide pick put the Party thread on the Channels tab.
    local tab = Win.ActiveTab()
    key = Win.MostRecentKeyForTab(tab)
    if key ~= nil and type(rt) == "table" and type(rt.characterState) == "table" then
      rememberActiveKey(rt.characterState, tab, key)
    end
  end
  Win.Show()
  if key ~= nil then
    -- W-03: a held "+ New" target has no record yet — Store.MarkRead would
    -- EnsureConversation an empty one, so only a real conversation is marked.
    if Store.Find(rt.store, key) ~= nil then
      Store.MarkRead(rt.store, key)
    end
    -- B2: Toggle opens on the persisted active key without a Select;
    -- Show/Refresh restore, and this keeps the draft loaded even if
    -- Show's paint was deferred.
    restoreDraftIfNeeded()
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
  commCall("OnConversationRead", rt, key)
  Win.Refresh()
  return true
end

-- §2.4.4: the rail row strip's per-key forms of TogglePin / MarkReadActive.
-- Both no-op on a held "+ New" draft (there is no record to pin or mark).
function Win.TogglePinFor(key)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(key) ~= "string" then
    return false
  end
  if Store.Find(rt.store, key) == nil then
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

function Win.MarkReadKey(key)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(key) ~= "string" then
    return false
  end
  if Store.Find(rt.store, key) == nil then
    return false
  end
  Store.MarkRead(rt.store, key)
  commCall("OnConversationRead", rt, key)
  Win.Refresh()
  return true
end

-- WhisperMessenger parity Card 1 (Dec 28 2026): the context menu's "Mark as
-- unread" row. The store's unread fields are the module's own unread truth
-- (unreadCount feeds the rail pill and the toggle badge), so marking unread
-- sets both of them to at least 1; an open thread is deselected first — an
-- "unread" thread that stays selected would be marked read on the next Select.
function Win.MarkUnreadKey(key)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(key) ~= "string" then
    return false
  end
  local conversation = Store.Find(rt.store, key)
  if type(conversation) ~= "table" then
    return false
  end
  forgetActiveKey(rt.characterState, key)
  conversation.unreadCount = math.max(1, tonumber(conversation.unreadCount) or 0)
  conversation.unreadActivityCount = math.max(1, tonumber(conversation.unreadActivityCount) or 0)
  Win.Refresh()
  return true
end

-- ── Contact data actions (Bundle A-2: parity Card 3) ────────────────────────
-- Mute / notify-when-online / Set nickname… / Edit note… / Export
-- conversation — every write goes through Store.SetContactPrefs on the
-- conversation record (nil-safe for old saves; the A-1 identity key untouched).

-- The name a prompt dialog names the contact by (the displayed name).
function Win.ContactDisplayForPrompt(key)
  local rt = W.rt
  local conversation = type(rt) == "table" and type(rt.store) == "table"
    and Store.Find(rt.store, key) or nil
  if type(conversation) ~= "table" then
    return nil
  end
  local clashes = Win.CollectClashingBattleTags(rt.store)
  local display = Win.ContactDisplayName(conversation, clashes)
  if type(display) ~= "string" or display == "" then
    display = tostring(key)
  end
  return display, conversation
end

function Win.ToggleMuteFor(key)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(key) ~= "string" then
    return false
  end
  local conversation = Store.Find(rt.store, key)
  if type(conversation) ~= "table" then
    return false
  end
  Store.SetContactPrefs(rt.store, key, { muted = conversation.muted ~= true })
  Win.Refresh()
  return conversation.muted == true
end

function Win.ToggleNotifyFor(key)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(key) ~= "string" then
    return false
  end
  local conversation = Store.Find(rt.store, key)
  if type(conversation) ~= "table" then
    return false
  end
  Store.SetContactPrefs(rt.store, key, { notifyOnline = conversation.notifyOnline ~= true })
  Win.Refresh()
  return conversation.notifyOnline == true
end

-- The dialogs' answers (also the seam a spec drives the real dialog through).
function Win.ApplyNickname(key, text)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(key) ~= "string" then
    return false
  end
  if Store.SetContactPrefs(rt.store, key, { nickname = text }) == nil then
    return false
  end
  Win.Refresh()
  return true
end

function Win.ApplyNote(key, text)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(key) ~= "string" then
    return false
  end
  if Store.SetContactPrefs(rt.store, key, { note = text }) == nil then
    return false
  end
  Win.Refresh()
  return true
end

local NICKNAME_DIALOG = "MIGHTIEPACK_WHISPERS_SET_NICKNAME"
local NOTE_DIALOG = "MIGHTIEPACK_WHISPERS_EDIT_NOTE"

-- The text the popup's EditBox holds: the client names it
-- StaticPopup<which>EditBox; a calling test may instead hand the text in
-- data.editText. nil when neither answers (the field is then left as it was —
-- a dialog with no readable box never clears a stored value).
local function dialogEditText(self, data)
  if type(data) == "table" and type(data.editText) == "string" then
    return data.editText
  end
  if type(self) ~= "table" or type(self.GetName) ~= "function" then
    return nil
  end
  local ok, name = pcall(self.GetName, self)
  if not ok or type(name) ~= "string" then
    return nil
  end
  local edit = rawget(_G, name .. "EditBox")
  if type(edit) ~= "table" or type(edit.GetText) ~= "function" then
    return nil
  end
  local okT, text = pcall(edit.GetText, edit)
  if okT and type(text) == "string" then
    return text
  end
  return nil
end

local function editBoxOf(self)
  if type(self) ~= "table" or type(self.GetName) ~= "function" then
    return nil
  end
  local ok, name = pcall(self.GetName, self)
  if not ok or type(name) ~= "string" then
    return nil
  end
  return rawget(_G, name .. "EditBox")
end

-- The small input dialog, registered once on the client's StaticPopupDialogs
-- table (the same shape the delete confirm uses, with the client's own edit
-- box: hasEditBox = true, prefilled on show, the text read on accept).
local function ensurePrefDialog(dialogKey, spec)
  local registry = rawget(_G, "StaticPopupDialogs")
  if type(registry) ~= "table" then
    return nil
  end
  if type(registry[dialogKey]) ~= "table" then
    registry[dialogKey] = {
      text = spec.text,
      button1 = rawget(_G, "OK") or "Save",
      button2 = rawget(_G, "CANCEL") or "Cancel",
      hasEditBox = true,
      maxLetters = spec.maxLetters,
      editBoxWidth = 280,
      OnShow = function(self, data)
        local edit = editBoxOf(self)
        if type(edit) ~= "table" or type(edit.SetText) ~= "function" then
          return
        end
        local prefill = type(data) == "table" and data.text or ""
        pcall(edit.SetText, edit, prefill)
        if type(edit.HighlightText) == "function" then
          pcall(edit.HighlightText, edit)
        end
      end,
      OnAccept = function(self, data)
        local key = type(data) == "table" and data.key or nil
        if key == nil then
          return
        end
        local text = dialogEditText(self, data)
        if text == nil then
          return
        end
        if type(spec.apply) == "function" then
          spec.apply(key, text)
        end
      end,
      OnCancel = function() end,
      timeout = 0,
      whileDead = true,
      hideOnEscape = true,
      preferredIndex = 3,
    }
  end
  return registry[dialogKey]
end

local function promptPref(key, dialogKey, textFormat, maxLetters, apply)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(key) ~= "string" then
    return false
  end
  local conversation = Store.Find(rt.store, key)
  if type(conversation) ~= "table" then
    return false
  end
  local show = rawget(_G, "StaticPopup_Show")
  if type(show) ~= "function" then
    return false
  end
  if ensurePrefDialog(dialogKey, { text = textFormat, maxLetters = maxLetters, apply = apply }) == nil then
    return false
  end
  local display = Win.ContactDisplayForPrompt(key) or tostring(key)
  local ok = pcall(show, dialogKey, display, nil, { key = key })
  return ok
end

function Win.PromptNickname(key)
  return promptPref(key, NICKNAME_DIALOG,
    "Set a nickname for %s (leave it empty to clear):",
    Store.MAX_NICKNAME_CHARS or 32, Win.ApplyNickname)
end

function Win.PromptNote(key)
  return promptPref(key, NOTE_DIALOG,
    "Note for %s (leave it empty to clear):",
    Store.MAX_NOTE_BYTES or 255, Win.ApplyNote)
end

-- ── Export conversation (Bundle A-2) ────────────────────────────────────────
-- WoW addons cannot write the clipboard, so Export hands the thread's text to
-- the pack's own copyable popup (pkg.OpenCopyPopup — the bug-report popup,
-- Ctrl+C to copy): one line per stored message, "[<date time>] <sender>: <text>".
-- Outgoing lines name the sending character ("You – <char>", the same
-- annotation the Seen line carries); a host without the popup prints the lines
-- to chat instead.
function Win.ExportStamp(sentAt)
  local stamp = tonumber(sentAt)
  if stamp == nil or stamp <= 0 then
    return ""
  end
  local dateFn = rawget(_G, "date")
  if type(dateFn) == "function" then
    local ok, text = pcall(dateFn, "%Y-%m-%d %H:%M", stamp)
    if ok and type(text) == "string" and text ~= "" then
      return text
    end
  end
  return Win.FormatClock(stamp)
end

function Win.BuildExportText(conversation, clashes)
  if type(conversation) ~= "table" or type(conversation.messages) ~= "table" then
    return ""
  end
  local fallback = conversation.displayName or conversation.contactDisplayName
    or conversation.battleTag or ""
  local lines = {}
  for _, message in ipairs(conversation.messages) do
    if type(message) == "table" then
      local who
      if message.kind == "system" then
        who = "system"
      elseif message.direction == "out" then
        who = "You"
        if type(message.senderName) == "string" and message.senderName ~= "" then
          who = who .. " – " .. message.senderName
        end
      else
        who = message.playerName or fallback
        who = Win.DisplayName(tostring(who), clashes)
      end
      lines[#lines + 1] = string.format("[%s] %s: %s",
        Win.ExportStamp(message.sentAt), who, tostring(message.text or ""))
    end
  end
  return table.concat(lines, "\n")
end

function Win.ExportConversation(key)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(key) ~= "string" then
    return nil
  end
  local conversation = Store.Find(rt.store, key)
  if type(conversation) ~= "table" then
    return nil
  end
  local clashes = Win.CollectClashingBattleTags(rt.store)
  local text = Win.BuildExportText(conversation, clashes)
  if text == "" then
    return nil
  end
  local open = type(pkg) == "table" and pkg.OpenCopyPopup or nil
  if type(open) == "function" then
    local opts = {
      frameName = "MightiePackWhispersExportFrame",
      editName = "MightiePackWhispersExportEdit",
      title = "Export conversation",
      hint = "Press Ctrl+C to copy, then paste it anywhere.",
    }
    local ok = pcall(open, "whispers-export", opts, text, "could not open the export: ")
    if ok then
      return text
    end
  end
  -- A headless host (no copy popup): print the lines so Export still works.
  if type(pkg) == "table" and type(pkg.Print) == "function" then
    for line in string.gmatch(text .. "\n", "(.-)\n") do
      pkg.Print(line)
    end
  end
  return text
end

-- Remove one conversation now (no confirm): the store's retention callback
-- fires and clears the active key (rt.onConversationRemoved). Used by the
-- popup's OnAccept, by Win.DeleteActive and by /mpw clear's headless fallback.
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
    Win.UntickChannelForThread(rt, key)
    forgetActiveKey(rt.characterState, key)
    Win.Refresh()
    return true
  end
  -- Ruth's #480 note: deleting a ticked channel's thread unticks the channel
  -- too, so the Bind-time repair does not bring the empty row back.
  Win.UntickChannelForThread(rt, key)
  Store.Remove(rt.store, key)
  forgetActiveKey(rt.characterState, key)
  Win.Refresh()
  return true
end

function Win.DeleteActive()
  return Win.DeleteKey(Win.ActiveKey())
end

-- ── Delete confirmation (W-05) ──────────────────────────────────────────────
-- A whole thread is permanent; the pack confirms lesser things (see
-- MIGHTIEPACK_DISABLE_MODULE in Options.lua). Both the header Del button and
-- /mpw clear (Core.lua) ask through this one dialog, which names the contact.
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

-- The thread Del (the "..." menu's danger row): confirm, and fall back to the
-- direct delete only when no popup surface exists.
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

-- The rail row strip's Del for one key: same confirm, same headless fallback.
function Win.ConfirmDeleteKey(key)
  if type(key) ~= "string" then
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
    local char = rt.characterState
    local keyTab = tabForFamily(familyOfKey(key))
    if Win.ActiveTab() ~= keyTab then
      char.activeTab = keyTab
      Win.ClearSearch()
    end
    rememberActiveKey(char, keyTab, key)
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
    -- Same lockdown rule as FocusComposer: the entry opens unfocused in
    -- combat rather than making a focus call the client may refuse.
    if not combatBlocksPropagation() then
      call(W.newTargetEntry, "SetFocus")
    end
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
    -- Card 4 thread identity (Send.HandleThread resolves the channel index
    -- from channelBaseName at send time).
    family = conversation.family,
    channelBaseName = conversation.channelBaseName,
    guildName = conversation.guildName,
    groupToken = conversation.groupToken,
    text = text,
  }
end

-- ── Quick replies (composer extras) ─────────────────────────────────────────
-- The saved lines (W.QuickReplies, account-wide, max ten) in a menu by the
-- composer. A pick REPLACES the composer text and goes out through the
-- one normal path — Win.SendComposer — so the 255-byte split, the
-- read-only refusal and the draft clear all behave exactly as a typed
-- line. Nothing is sent when no thread is active.
function Win.QuickReplyOptions()
  local rt = W.rt
  if Win.ActiveKey() == nil or type(W.QuickReplies) ~= "function" then
    return {}
  end
  local out = {}
  for index, text in ipairs(W.QuickReplies(rt)) do
    out[#out + 1] = { value = index, label = text }
  end
  return out
end

function Win.QuickReplySelect(entry)
  local index = type(entry) == "table" and tonumber(entry.value) or nil
  if index == nil then
    return false
  end
  local text = Win.QuickReplyOptions()[index] and Win.QuickReplyOptions()[index].label or nil
  local edit = W.composer
  if text == nil or type(edit) ~= "table" then
    return false
  end
  W._quoteRestore = nil
  W._limitBusy = true
  call(edit, "SetText", text)
  call(edit, "SetCursorPosition", #text)
  W._limitBusy = false
  W._acceptedText = text
  W._acceptedCursor = #text
  return Win.SendComposer()
end

function Win.ToggleQuickMenu()
  local menu = W.quickMenu
  if type(menu) ~= "table" or type(menu.OpenAt) ~= "function" then
    return false
  end
  if menu:IsOpen() then
    menu:Close()
    return false
  end
  if #Win.QuickReplyOptions() == 0 then
    return false
  end
  Win.CloseMessageMenu()
  Win.CloseContextMenu()
  return menu:OpenAt() == true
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
  -- Bundle A-2: another character's history is read-only — send is refused.
  if Win.ReadOnlyNotice(key) ~= nil then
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
    -- The send ends the typing signal on the comm channel (Comm.lua).
    commCall("StopTyping", rt)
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
    -- Composer extras: a sent line is not a draft. (The busy guard above
    -- kept the text handler from saving the empty box as one.)
    Store.ClearDraft(rt.store, key)
    W._draftLoadedText = ""
    W._quoteRestore = nil
    -- Bundle B: deselectAfterSend leaves the keyboard with the game
    -- instead of the (now empty) composer.
    if Win.SettingOn("deselectAfterSend", false) then
      Win.ClearComposerFocus()
    end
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
  saveActiveDraft()
  return true
end

-- SetItemRef is FrameXML, not a protected API itself — but it is the
-- client's link dispatcher, and what it triggers (a player link's secure
-- menu paths, for one) runs under this addon's taint: under combat
-- lockdown those refusals surface as ADDON_ACTION_BLOCKED, and a pcall
-- does not stop them. A link clicked in combat is therefore HELD, not
-- dispatched: the combat watcher's PLAYER_REGEN_ENABLED branch opens it
-- once lockdown lifts — the B-03 flush pattern. The latest click wins; a
-- hold older than HELD_LINK_MAX_AGE seconds is dropped instead of popping
-- open long after the click; a reload drops it with the rest of W.
-- (Hardening, Dec 30 2026: the live block report that prompted this had
-- no link click in it — this closes a plausible path, not that report.
-- Wording per Hark's review of PR #492.)
local HELD_LINK_MAX_AGE = 10

local function heldLinkNow()
  local getTime = rawget(_G, "GetTime")
  if type(getTime) ~= "function" then
    return nil
  end
  local ok, now = pcall(getTime)
  if ok and type(now) == "number" then
    return now
  end
  return nil
end

function Win.OpenHeldLink()
  local held = W._pendingLink
  W._pendingLink = nil
  if type(held) ~= "table" or type(held.link) ~= "string" then
    return false
  end
  -- A stale hold is dropped, never opened: the click that asked for it is
  -- long past. A missing clock reading (either end) treats it as fresh —
  -- the hold itself is the safety property, not the stamp.
  local heldAt, now = tonumber(held.at), heldLinkNow()
  if heldAt ~= nil and now ~= nil and now - heldAt > HELD_LINK_MAX_AGE then
    return false
  end
  local setItemRef = rawget(_G, "SetItemRef")
  if type(setItemRef) ~= "function" then
    return false
  end
  pcall(setItemRef, held.link, held.text or held.link, held.button or "LeftButton")
  return true
end

function Win.HandleHyperlinkClick(link, text, button)
  if type(link) ~= "string" or link == "" then
    return false
  end
  if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
    return Win.InsertLinkIntoComposer(link)
  end
  -- combatBlocksPropagation() is this file's combat-lockdown test (the
  -- pkg.InCombat read with the InCombatLockdown fallback).
  if combatBlocksPropagation() then
    W._pendingLink = { link = link, text = text or link, button = button or "LeftButton",
      at = heldLinkNow() }
    return true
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

-- ── Emoji palette (Bundle B, parity Card 5) ────────────────────────────────
-- A grid popup above the composer footer, one at a time: Escape (frame
-- OnKeyDown) and a full-screen click catcher close it, picking an entry
-- inserts it at the caret and closes. No protected calls, so it is
-- combat-safe; opening it never touches a secure frame.
function Win.InsertEmoji(emoji)
  if type(Emoji) ~= "table" or type(Emoji.InsertAt) ~= "function" then
    return false
  end
  local edit = W.composer
  if type(edit) ~= "table" then
    return false
  end
  -- The caret anchor snapshotted on the button's OnMouseDown (before the
  -- click could steal focus); fall back to the live box state.
  local okText, value = call(edit, "GetText")
  local text = (okText and type(value) == "string") and value
    or (type(W._emojiAnchorText) == "string" and W._emojiAnchorText) or ""
  local okCursor, cursor = call(edit, "GetCursorPosition")
  local caret = (okCursor and type(cursor) == "number") and cursor
    or tonumber(W._emojiAnchorCursor) or #text
  -- A live anchor only counts when the box still holds the snapshotted
  -- text; otherwise the player typed since, and the live caret wins.
  if type(W._emojiAnchorText) == "string" and W._emojiAnchorText == text
    and type(W._emojiAnchorCursor) == "number" then
    caret = W._emojiAnchorCursor
  end
  local cap = type(TextLimits) == "table" and TextLimits.LONG_MESSAGE_MAX_BYTES or 799
  if not Emoji.FitsIn(text, emoji, cap) then
    return false
  end
  local newText, newCaret = Emoji.InsertAt(text, caret, emoji)
  W._limitBusy = true
  call(edit, "SetText", newText)
  call(edit, "SetCursorPosition", newCaret)
  W._limitBusy = false
  W._acceptedText = newText
  W._acceptedCursor = newCaret
  refreshComposerChrome()
  updateComposerGrowth(edit)
  -- Composer extras: an inserted glyph is composer text, so it is draft.
  saveActiveDraft()
  Win.CloseEmojiPalette()
  Win.FocusComposer()
  return true
end

-- Returns true when a palette was open and is now closed.
function Win.CloseEmojiPalette()
  if type(W.emojiPalette) ~= "table" then
    W._reactionTarget = nil
    return false
  end
  W._reactionTarget = nil
  local wasOpen = W._emojiOpen == true
  call(W.emojiPalette, "Hide")
  if type(W.emojiCatcher) == "table" then
    call(W.emojiCatcher, "Hide")
  end
  W._emojiOpen = false
  return wasOpen
end

function Win.EmojiPaletteIsOpen()
  return W._emojiOpen == true and type(W.emojiPalette) == "table"
end

-- Layering (B2 round 2): the palette and its click catcher share the
-- FULLSCREEN_DIALOG strata, with the palette one level above the
-- catcher — the T.Dropdown pattern (Theme.lua). Strata outranks level,
-- so a DIALOG palette under a FULLSCREEN_DIALOG catcher lost every
-- click to the catcher: a cell click closed the palette instead of
-- inserting. The level rides the parent's own level (+10, as T.Dropdown
-- rides its face's), which keeps the palette above the catcher whether
-- the client's level read is absolute or parent-relative; Toggle then
-- puts the catcher one level under the palette's reported level.
local function layerEmojiPalette(palette, parent)
  call(palette, "SetFrameStrata", "FULLSCREEN_DIALOG")
  local base = 0
  if type(parent) == "table" and type(parent.GetFrameLevel) == "function" then
    local okLvl, lvl = pcall(parent.GetFrameLevel, parent)
    if okLvl and type(lvl) == "number" then base = lvl end
  end
  call(palette, "SetFrameLevel", base + 10)
end

local function ensureEmojiPalette()
  if type(W.emojiPalette) == "table" then
    return W.emojiPalette
  end
  local footer = W.composerFooter
  if type(footer) ~= "table" or type(Emoji) ~= "table" or type(Emoji.LIST) ~= "table" then
    return nil
  end
  local cols = Emoji.COLUMNS or 8
  local rows = math.ceil(#Emoji.LIST / cols)
  local width = cols * M.EMOJI_CELL + M.EMOJI_PAD * 2
  local height = M.EMOJI_HEADER_HEIGHT + rows * M.EMOJI_CELL + M.EMOJI_PAD
  local palette = T.Panel(footer, { bg = "panelDeep", edge = "cardLine" })
  if type(palette) ~= "table" then
    return nil
  end
  W.emojiPalette = palette
  call(palette, "SetSize", width, height)
  call(palette, "SetPoint", "BOTTOMLEFT", footer, "BOTTOMLEFT", M.COMPOSER_PAD_X, 8)
  -- Same strata as the catcher, one level above it (see
  -- layerEmojiPalette) — set before the cells so they are born above it.
  layerEmojiPalette(palette, footer)
  -- M-07 (Dec 29 2026): the palette carries NO EnableKeyboard — a
  -- keyboard-enabled frame captures the keyboard, so typing while the palette
  -- was open swallowed movement keys (W/A/S/D, arrows). ESC is handled by the
  -- WINDOW frame (onKeyDown closes the palette first and consumes the press),
  -- and the outside-click catcher closes the palette on any other click.
  local header = T.Text(palette, "small", "textMeta", "Emoji")
  if type(header) == "table" then
    sizeText(header, M.LABEL_SIZE)
    call(header, "SetPoint", "TOPLEFT", palette, "TOPLEFT", M.EMOJI_PAD, -M.EMOJI_PAD)
    call(header, "SetJustifyH", "LEFT")
  end
  for index, entry in ipairs(Emoji.LIST) do
    local col = (index - 1) % cols
    local row = math.floor((index - 1) / cols)
    local cell = T.Fill(palette, "windowBg", { kind = "Button", alpha = 0 })
    if type(cell) == "table" then
      call(cell, "SetSize", M.EMOJI_CELL, M.EMOJI_CELL)
      call(cell, "SetPoint", "TOPLEFT", palette, "TOPLEFT",
        M.EMOJI_PAD + col * M.EMOJI_CELL, -(M.EMOJI_PAD + M.EMOJI_HEADER_HEIGHT + row * M.EMOJI_CELL))
      local glyph = T.Text(cell, "small", "textPrimary", entry.text)
      if type(glyph) == "table" then
        sizeText(glyph, M.EMOJI_GLYPH_SIZE)
        call(glyph, "SetPoint", "CENTER", cell, "CENTER", 0, 0)
        call(glyph, "SetJustifyH", "CENTER")
      end
      local emojiText = entry.text
      local emojiEntry = entry
      call(cell, "SetScript", "OnClick", function()
        if type(W._reactionTarget) == "table" then
          Win.ApplyReactionFromPalette(emojiEntry.key)
        else
          Win.InsertEmoji(emojiText)
        end
      end)
      call(cell, "SetScript", "OnEnter", function(self)
        if type(T.Tooltip) == "function" and type(entry.label) == "string" then
          T.Tooltip(self, entry.label, "")
        end
      end)
      call(cell, "SetScript", "OnLeave", function()
        if type(T.HideTooltip) == "function" then
          T.HideTooltip()
        end
      end)
    end
  end
  call(palette, "Hide")
  return palette
end

function Win.ToggleEmojiPalette()
  if Win.EmojiPaletteIsOpen() then
    Win.CloseEmojiPalette()
    return false
  end
  local palette = ensureEmojiPalette()
  if type(palette) ~= "table" then
    return false
  end
  -- One click catcher: any click that is not a cell closes the palette.
  -- Built the way T.Dropdown builds its outside-click catcher
  -- (Theme.lua): a full-screen button at FULLSCREEN_DIALOG, one frame
  -- level below the palette, so it sits above the Whispers window
  -- (MEDIUM) and the rest of the UI — a LOW catcher would only ever
  -- see clicks over the world. The palette itself rides the same
  -- FULLSCREEN_DIALOG strata one level above the catcher (see
  -- layerEmojiPalette), so cell clicks land on the cells and only
  -- clicks outside the palette hit the catcher. OnMouseDown (not
  -- OnClick) closes it.
  local parent = rawget(_G, "UIParent")
  if type(parent) == "table" and type(W.emojiCatcher) ~= "table" then
    local catcher = T.Fill(parent, "panelDeep", { kind = "Button", alpha = 0 })
    if type(catcher) == "table" then
      call(catcher, "SetAllPoints", parent)
      call(catcher, "SetFrameStrata", "FULLSCREEN_DIALOG")
      call(catcher, "SetScript", "OnMouseDown", function()
        Win.CloseEmojiPalette()
      end)
      call(catcher, "SetScript", "OnMouseWheel", function()
        Win.CloseEmojiPalette()
      end)
      W.emojiCatcher = catcher
    end
  end
  if type(W.emojiCatcher) == "table" then
    -- Re-assert the palette's layering on every open, then keep the
    -- catcher one level under the palette in the same strata.
    layerEmojiPalette(palette, W.composerFooter)
    if type(palette.GetFrameLevel) == "function" then
      local okLvl, paletteLvl = pcall(palette.GetFrameLevel, palette)
      if okLvl and type(paletteLvl) == "number" then
        call(W.emojiCatcher, "SetFrameLevel", math.max(0, paletteLvl - 1))
      end
    end
    call(W.emojiCatcher, "Show")
  end
  call(palette, "Show")
  W._emojiOpen = true
  return true
end

-- Composer extras: the same palette, keyed to one message. A cell pick
-- becomes a reaction (Win.ApplyReaction), not a composer insert; Escape,
-- outside-click and one-at-a-time behave exactly as the insert palette.
function Win.OpenReactionPalette(key, messageId, wireId)
  if type(key) ~= "string" or messageId == nil then
    return false
  end
  if commCall("ReceiptsAllowed", W.rt) ~= true then
    return false
  end
  if Win.EmojiPaletteIsOpen() then
    Win.CloseEmojiPalette()
  end
  W._reactionTarget = { key = key, messageId = messageId, wireId = wireId }
  return Win.ToggleEmojiPalette() == true
end

function Win.ApplyReactionFromPalette(emojiKey)
  local target = W._reactionTarget
  W._reactionTarget = nil
  Win.CloseEmojiPalette()
  if type(target) ~= "table" or type(emojiKey) ~= "string" then
    return false
  end
  return Win.ApplyReaction(target.key, target.messageId, emojiKey, target.wireId)
end

-- ── Retired by Layout B ──────────────────────────────────────────────────────
-- The divider drag and its rail hysteresis (SetContactsWidth / ExpandRail /
-- UpdateDividerDrag) are gone: the contacts rail is a fixed-width drawer
-- (RAIL_WIDTH 220 open, 0 closed) with two states, never a draggable width.
-- The toggle (Win.ToggleRail / Win.SetRailOpen), the "..." menu and the row
-- hover strip replace them.

-- ── Floating speech-bubble button + unread badge (P1b scope change) ─────────
-- Jeremy's ruling, Dec 27 2026: pulled forward out of §2's P2 minimap icon. A
-- draggable token-dressed button parented to UIParent (it lives with the window
-- closed): click toggles the window (the /mpw toggle), shift-click marks every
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
      -- Card 4: a thread has no comm peer — skip the read receipt for it.
      if Identity ~= nil and type(Identity.FamilyOfKey) == "function"
        and Identity.FamilyOfKey(key) == "whisper" then
        commCall("OnConversationRead", rt, key)
      end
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

-- #10: the tooltip's unread lines — one per unread sender (\"Alice — 2
-- unread\") in rail order, capped at ICON_TOOLTIP_UNREAD_MAX with a \"+N more\"
-- line for the rest. Card 4 (Q2): every family — thread rows read
-- \"Guild — 3\", \"Trade - City — 2\". Empty when nothing is unread, so the
-- tooltip stays the two bindings alone while the badge is hidden.
function Win.UnreadTooltipLines(limit)
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return {}
  end
  local maxLines = tonumber(limit) or M.ICON_TOOLTIP_UNREAD_MAX
  local rows = {}
  Store.ForEachConversation(rt.store, function(key, conversation)
    if type(conversation) == "table" and (tonumber(conversation.unreadCount) or 0) > 0 then
      local title = Win.ThreadTitle(conversation)
        or conversation.displayName or conversation.contactDisplayName or conversation.battleTag or key
      rows[#rows + 1] = {
        name = tostring(title),
        unread = tonumber(conversation.unreadCount) or 0,
        at = tonumber(conversation.lastActivityAt) or 0,
      }
    end
  end)
  table.sort(rows, function(a, b)
    if a.at ~= b.at then
      return a.at > b.at
    end
    return a.name < b.name
  end)
  local lines, shown, more = {}, 0, 0
  for _, row in ipairs(rows) do
    if shown < maxLines then
      shown = shown + 1
      lines[#lines + 1] = string.format("%s — %d unread", row.name, row.unread)
    else
      more = more + 1
    end
  end
  if more > 0 then
    lines[#lines + 1] = "+" .. more .. " more"
  end
  return lines
end

-- Bundle B: a short preview of the newest message anywhere (the
-- floating button's hover preview), or nil when nothing has arrived.
-- One line, folded and cut at TOAST_PREVIEW_MAX, like the toast's.
function Win.NewestPreviewLine()
  local rt = W.rt
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return nil
  end
  local bestAt, bestTitle, bestPreview = nil, nil, nil
  Store.ForEachConversation(rt.store, function(_, conversation)
    if type(conversation) == "table" then
      local preview = Win.ThreadPreview(conversation)
      if type(preview) == "string" and preview ~= "" then
        local at = tonumber(conversation.lastActivityAt) or 0
        if bestAt == nil or at > bestAt then
          bestAt, bestPreview = at, preview
          bestTitle = Win.ThreadTitle(conversation)
            or conversation.displayName or conversation.contactDisplayName
        end
      end
    end
  end)
  if bestPreview == nil then
    return nil
  end
  local short = Win.ToastPreviewText(bestPreview)
  if type(short) ~= "string" or short == "" then
    return nil
  end
  if type(bestTitle) == "string" and bestTitle ~= "" then
    return bestTitle .. ": " .. short
  end
  return short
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
    -- Bundle B: the newest message's short preview under the badge counts.
    local preview = Win.NewestPreviewLine()
    if type(preview) == "string" and preview ~= "" then
      pcall(tip.AddLine, tip, preview, r, g, b, true)
    end
    pcall(tip.AddLine, tip, "Open/close: /mpw or CTRL-O", r, g, b, true)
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
  W._iconPreview = Win.NewestPreviewLine()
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
  -- Card 4: a thread line reaches the toast only on a mention.
  if conversationKey ~= nil and Identity ~= nil and type(Identity.FamilyOfKey) == "function"
    and Identity.FamilyOfKey(conversationKey) ~= "whisper" and message.mention ~= true then
    return false
  end
  -- Bundle A-2: a muted thread collects silently — no toast.
  if conversationKey ~= nil and type(rt.store) == "table"
    and Store.IsMuted ~= nil and Store.IsMuted(Store.Find(rt.store, conversationKey)) then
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
  -- Card 4 (§2.8): the sender line is the speaker's name; the thread's
  -- title is the context word on the preview line, so a mention is never
  -- ambiguous about where it came from.
  local threadTitle = type(conversation) == "table" and Win.ThreadTitle(conversation) or nil
  local name = Win.DisplayName(rawName, clashes)
  local classTag = (type(conversation) == "table" and conversation.classTag) or message.classTag
  W._toastKey = conversationKey
  W._toastRemaining = M.TOAST_SECONDS
  setText(W.toastName, name)
  local previewText = tostring(message.text or "")
  -- Only when the title adds context: when the title IS the speaker it
  -- repeats the name line above, so prefixing adds nothing. The
  -- comparison is against the DISPLAYED name, not the raw sender string
  -- (#488 nit 9): a BattleTag raw name ("Alice#1234") displays as its
  -- base ("Alice"), so an exact compare against rawName missed and the
  -- toast read "Alice" / "Alice: ...". Case is folded on both sides,
  -- and the title is BattleTag-based the same way.
  local titleBase = threadTitle ~= nil and (battleTagBase(threadTitle) or threadTitle) or nil
  if threadTitle ~= nil and type(rawName) == "string" and rawName ~= ""
    and string.lower(titleBase) ~= string.lower(name) then
    previewText = threadTitle .. ": " .. previewText
  end
  setText(W.toastPreview, Win.ToastPreviewText(previewText))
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
    -- Card 4: a thread toast lands on its own tab first, then selects.
    if Identity ~= nil and type(Identity.FamilyOfKey) == "function" then
      local family = Identity.FamilyOfKey(key)
      if family == "group" or family == "channel" then
        Win.SelectTab(family == "group" and "groups" or "channels")
      end
    end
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
    -- Layout B (§2.3): on regen-enabled the handler only marks dirty — the
    -- next frame's Flush runs the rail's auto-open check, so nothing rebuilds
    -- inside the event handler. A locked unread delta is held and opens the
    -- rail here if it is still unread (and not active).
    pcall(frame.RegisterEvent, frame, "PLAYER_REGEN_ENABLED")
  end
  if type(frame.SetScript) == "function" then
    pcall(frame.SetScript, frame, "OnEvent", function(_, event)
      if event == "PLAYER_REGEN_DISABLED" then
        -- B-03 (combat-entry hide): a protected secure button cannot be
        -- hidden once combat lockdown is live, and PLAYER_REGEN_DISABLED
        -- fires just BEFORE lockdown begins. Close the contact menu — and
        -- with it the secure Target row (CloseContextMenu closes the menu,
        -- whose OnHide runs CloseSecureTarget, then hides the row itself) —
        -- NOW, while the Hide is still permitted, so a menu left open into
        -- combat can never strand the protected Target button on screen. If
        -- lockdown is somehow already true here, CloseSecureTarget queues
        -- the Hide and the PLAYER_REGEN_ENABLED branch flushes it (no
        -- double hide, no protected call inside lockdown).
        Win.CloseContextMenu()
        -- Bundle B: hideOnCombat closes the window on combat start,
        -- alongside (not replacing) the auto-open queue rule — the
        -- unread stays in the store and re-opens the rail on regen.
        if Win.SettingOn("hideOnCombat", false) then
          Win.Hide()
        elseif Win.CLEAR_FOCUS_ON_COMBAT_START then
          Win.ClearComposerFocus()
        end
      elseif event == "PLAYER_REGEN_ENABLED" then
        -- B-03: a secure Target row's Hide requested in combat is flushed here.
        if W._secureTargetHidePending == true then
          Win.CloseSecureTarget()
        end
        -- N31-C3: re-arm keyboard propagation if Escape cleared it and combat
        -- blocked re-arming during OnShow.
        if W._propagateNeedsRearm == true and type(W.frame) == "table" then
          setPropagate(W.frame, true)
        end
        -- A hyperlink clicked during lockdown opens now (see
        -- Win.HandleHyperlinkClick): SetItemRef is permitted again.
        Win.OpenHeldLink()
        -- B-03: a menu opened IN combat got no secure Target row
        -- (ShowSecureTarget refuses while locked down). Combat is over now
        -- and the menu is still open — build the row out of combat.
        if type(W._contextMenuKey) == "string" and W._contextMenuKey ~= ""
          and type(W.contextMenu) == "table" and type(W.contextMenu.IsOpen) == "function"
          and W.contextMenu:IsOpen() == true then
          Win.ShowSecureTarget(W._contextMenuKey)
        end
        Win.RequestRefresh("combat")
      end
    end)
  end
  W._combatFrame = frame
  return frame
end

-- Bundle B: the CTRL-O keybind, declared in MightiePack/Bindings.xml
-- (category="MightiePack", default="CTRL-O") so it appears in Key
-- Bindings under MightiePack — bindings are enumerated at startup, so a
-- declaration is what lists it, not this Lua. The handler body in
-- Bindings.xml calls Win.Toggle; this function installs the same global
-- handler.
-- M-05 (Dec 29 2026): RegisterBinding writes NO binding. The old code called
-- SetBinding("CTRL-O", id) + SaveBindings whenever GetBindingKey answered nil
-- — which is also what a user-unbound key answers — so a player who had
-- unbound CTRL-O, or claimed it for another command, got it silently rewritten
-- on every load. The Bindings.xml default is the only source of the default
-- key now; the client applies it on a first run and never overrides a
-- player's choice.
Win.BINDING_ID = "MIGHTIEPACK_WHISPERS_TOGGLE"

function Win.RegisterBinding()
  _G[Win.BINDING_ID] = function()
    Win.Toggle()
  end
  W._bindingRegistered = true
  return true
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
  -- P2: a channel ticked before this build saved its opt-in but no thread —
  -- give it its empty thread now so the Channels rail lists it on first open.
  Win.RepairTrackedChannelThreads(rt)
  ensureFrame()
  ensureIcon()
  Win.WatermarkActivity()
  Win.RegisterBinding()
  -- Layout B (§2.3): the rail's unread high-water snapshot starts at bind, so
  -- history that predates the bind never auto-opens the rail.
  Win.SnapshotUnread()
  Win.AttachCombatWatcher()
  return true
end
