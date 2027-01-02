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
--   W9d the new-whisper strip draws ABOVE the transcript (the live 7e1b7b6
--       z-order defect): the strip and its entry out-rank every pooled bubble
--       row and the scroll cue, the entry owns the mouse across the strip's
--       whole rect, a resize keeps the order, Esc hides the box and leaves
--       the transcript (rows, bubbles, scroll offset) exactly as it was, and
--       Enter on a typed name still starts and selects the conversation;
--   W10 divider drag, rail collapse, expand;
--   W11 the transcript — chat BUBBLES (Jeremy's ruling, Dec 27 2026 — option B):
--       clock format, bubble width (sized to text, floored, clamped to 72%),
--       incoming left / outgoing right, sender + time lines, class-coloured
--       names, the Seen read line from lastIncomingAt, system lines without a
--       bubble, live links, the §11.6 actions (failed => Retry + Discard,
--       blocked => Discard) wired to Send.Retry / Send.Discard, scrolling that
--       follows the bottom (the WHOLE stored thread — every stored line up to
--       the 200-message store cap is painted and its 200th message is reachable
--       by scrolling), resize re-wrap;
--   W11d a reused bubble row measures its text fresh (no width left over from
--       the previous line) — the client-like width-aware GetStringWidth mode;
--   W11e the Seen marker follows store order, not `sentAt <= lastIncomingAt`
--       (a same-second reply cannot mark a send made after it);
--   W11f the contacts rail paints every conversation (up to the 100 cap), not
--       just the first 64 rows;
--   W12 the floating speech-bubble button (scope change, Jeremy's word):
--       UIParent, right-edge default, drag persistence in
--       MightiePackWhisperCharDB.icon, click toggles, shift-click marks all
--       read, the unread badge (total, 99+, hidden at zero), the badge flush
--       with the window closed, the hover tooltip's two bindings — and the
--       unread senders/counts above them while the badge is non-zero (#10);
--   W13 the toast preview: rides the alert gate (2s throttle, no toast while
--       the conversation is open, never in combat lockdown, A8 sound coupling
--       unchanged), sender + preview + ×, click-to-open, lifetime + fade;
--   W13b the toast retires when the icon toggle opens its conversation (not
--       only when Win.Select does);
--   W14 Enable wires the window (Core.Enable → Window.Bind);
--   W15 the Search box filters the rail through the REAL handler path (the
--       box's OnTextChanged against the real Win table — the path that raised
--       "attempt to call a nil value" at Window.lua:1062 on 2935c5e):
--       case-insensitive substring on the display name and the contact's
--       BattleTag / raw name, rail order kept, unread badge kept, active
--       selection and title kept when filtered out, empty / whitespace-only
--       query restores the full rail, Esc clears the box, W._searchBusy
--       stops a programmatic SetText re-entering the handler;
--   W15b a filtered rail loses no rows — the 100-row pool comes back whole;
--   W16 every colour token the Whispers module hands the theme resolves to a
--       real colour, not the white fallback (class-level pin: `panelDeep`
--       was a T.craft entry, not a T.pack token, and painted white live).
--   W22 composer growth (live defect on 691d4fe): the box grows with its text —
--       wrapped lines and Shift-Enter newlines — to a cap of 3 visible lines
--       and the transcript well shrinks by exactly that much (on the
--       CalculateLayout seam, state.composerLines); past the cap the height
--       stays and the client's EditBox scrolls its own text; an emptied box is
--       one line again with the well restored; Send stays on the box's top; the
--       frame, header and rail never move; no content length (800 bytes, N
--       newlines) overflows the box geometry.
--   W23 the finish pass (W-01): a refused send is never silent — the reason
--       Send.Handle records ("No sender API", "BattleTag mismatch",
--       "BattleTag not resolved") is read from rt.sendStatusByConversation
--       and shown under the composer, the footer grows 16px and the well gives
--       it up, and the next send that proceeds clears the record and the line;
--   W24 (W-01 Improvement #2): a failed line wears the dangerMuted edge @0.6
--       and a textPrimary "Not sent — <reason>" caption beside Retry / Discard
--       (blocked and delivered lines do not);
--   W25 (W-02): a word is text — every rail label and every button-face label
--       clears 4.5:1 in every state, computed from the tokens; gold / rose /
--       danger stay on washes, edges and bars;
--   W26 (W-04): the blank transcript shows one centred muted line (+ New,
--       /wm hide) and hides it once a line is painted;
--   W27 (W-05): the header Del and /wm clear both confirm through the
--       contact-naming StaticPopup, and delete only on accept (a host with no
--       popup surface falls back to the direct path);
--   W28 (W-06) META_PART_GAP / TOAST_GAP are 8 (the between-items Carbon step),
--       and (#10) the icon tooltip lists the unread senders/counts, capped;
--   W29 (W-03) a typo'd "+ New" target never persists an empty conversation:
--       a name-only start holds the target (no record, nothing in the saved
--       variables after a reload), the first send or first ingest creates the
--       thread, a refused first send creates nothing, and the A1 quarantine
--       flow still lands unresolved lines in their real thread.
--   W30 (Item 1, Dec 28 2026) the transcript well's top and bottom air — both
--       edges TRANSCRIPT_PAD (12), and the scroll range / bottom pin / top
--       offset honour them;
--   W31 (Item 2, Jeremy's look ruling) the rounded bubble plate — nine sliced
--       textures x two layers from whisper-bubble.tga, no backdrop, the rim
--       tint / fill tint, text above both layers, the nine slices tiling the
--       bubble exactly, and the geometry the ruling must not cost (widths,
--       padding, sides);
--   W32 (Item 3) the class icon beside the name in the rail — a record with a
--       stored class draws the client's class sheet at its CLASS_ICON_TCOORDS
--       cell (data path: entry -> row -> texture), a classless / Battle.net /
--       garbage record draws NO icon and throws nothing, pooled rows clear it.
--   W33 (polish #2, Dec 28 2026) borderless class-tinted bubbles — no rim
--       layer, incoming = the sender's class wash (bubbleWashIn @0.20 over
--       bubbleIn), outgoing = the player's own class (rt.localPlayerClassTag)
--       at the deeper bubbleWashOut @0.32 over bubbleOut, neutral base on an
--       unknown class, dangerMuted wash on a failed line, textPrimary clears
--       4.5:1 on every class at both alphas; the hover-only grip glyph
--       (whisper-grip.tga, no square outline, GRIP_SIZE / SEND_RIGHT_INSET
--       kept); the group time dimmed to 45% (textTime) with names full and the
--       Seen line untouched; burst pitch 4 / 12 pinned literally.
--   W34 (W-10) the needsResolution rail marker: a quarantine / unresolved
--       thread (conversation.needsResolution) wears a quiet 11px "?" token in
--       textSecondary at the row's bottom-left; an ordinary thread shows
--       nothing and a pooled row clears it when reused. (W-11, the first-open
--       empty state, is already W26 — the #454 EMPTY_TRANSCRIPT_TEXT line
--       shows whenever the transcript well is blank, including a fresh store
--       with no conversations — so no second empty state was built.)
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
local Strict = dofile(root .. "/tests/support/strictmocks.lua")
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
  if f.SetHyperlinksEnabled == nil then
    f.hyperlinksEnabled = false
    f.SetHyperlinksEnabled = function(s, flag)
      s.hyperlinksEnabled = flag and true or false
    end
  end
  if type(f.CreateFontString) == "function" and f._hyperlinkSurface ~= true then
    -- The client's FontString carries SetHyperlinksEnabled / OnHyperlinkClick
    -- (A10's transcript links); the model does not, so the spec records them.
    f._hyperlinkSurface = true
    local baseCreateFontString = f.CreateFontString
    f.CreateFontString = function(self, ...)
      local fs = baseCreateFontString(self, ...)
      if type(fs) == "table" and fs.SetHyperlinksEnabled == nil then
        fs.hyperlinksEnabled = false
        fs.SetHyperlinksEnabled = function(s, flag)
          s.hyperlinksEnabled = flag and true or false
        end
      end
      return fs
    end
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
  "Identity.lua", "Mention.lua", "TextLimits.lua", "MessageSplit.lua", "Emoji.lua", "Retention.lua",
  "Moderation.lua",
  "Store.lua", "Transport.lua", "Comm.lua", "Who.lua", "Pending.lua", "Ingest.lua", "Send.lua",
  "Filters.lua", "Core.lua", "Actions.lua",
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

-- Item 2 / polish #2: the rounded bubble plate's fill. A pooled bubble row
-- carries the sliced mask on ONE layer (`_bubblePlate.fill`; the 1px rim layer
-- is gone — borderless bubbles); every one of the nine slices of the layer
-- wears the one tint, so reading the centre slice reads the layer. Returns the
-- vertex colour { r, g, b, a } or nil.
local function plateTint(row, layerKey)
  local plate = type(row) == "table" and row._bubblePlate or nil
  if type(plate) ~= "table" or type(plate[layerKey]) ~= "table" then
    return nil
  end
  local tex = plate[layerKey].center
  return type(tex) == "table" and tex.vertexColor or nil
end

-- Item 3: the rail row's class icon texture (nil on a row that never built one).
local function classIconOf(row)
  return type(row) == "table" and row._classIcon or nil
end

-- The client's own class-icon table, as the live client publishes it: the
-- english class token -> the cell's { left, right, top, bottom }. Only the
-- specs stub it; the module reads it through T.ClassIcon (rawget CLASS_ICON_TCOORDS).
local function stubClassIconCoords()
  _G.CLASS_ICON_TCOORDS = {
    MAGE = { 0.25, 0.5, 0, 0.25 },
    PALADIN = { 0.5, 0.75, 0.25, 0.5 },
    WARRIOR = { 0, 0.25, 0, 0.25 },
  }
end

local function clearClassIconCoords()
  _G.CLASS_ICON_TCOORDS = nil
end

-- ── W1: layout math (Layout B §1.4, §3) ──────────────────────────────────────
do
  local world = freshWorld()
  local Win = world.Win
  local M = Win.METRICS
  check(type(Win) == "table", "pkg.Whispers.Window exists")
  -- Layout B: the two-pane desktop constants are gone; the column + drawer are.
  check(M.WINDOW_MIN_WIDTH == nil and M.CONTACTS_MIN_WIDTH == nil
    and M.CONTACTS_RAIL_WIDTH == nil and M.RAIL_COLLAPSE_BELOW == nil
    and M.RAIL_EXPAND_ABOVE == nil and M.DIVIDER == nil
    and M.DIVIDER_HANDLE_WIDTH == nil,
    "Layout B: the old two-pane constants retired (window min 640, contacts 180 / 46, hysteresis, drag divider)")
  check(M.COLUMN_WIDTH == 539, "column default is 539 (760 open with 220 rail + 1 divider)")
  check(M.COLUMN_MIN_WIDTH == 379, "column floor is 379 (600 open with 220 rail + 1 divider)")
  check(M.WINDOW_MAX_WIDTH == 1200, "the total-width cap is 1200")
  check(M.RAIL_WIDTH == 220 and M.RAIL_DIVIDER == 1, "the rail is 220 wide behind a 1px hairline")
  check(M.WINDOW_DEFAULT_HEIGHT == 520 and M.WINDOW_MIN_HEIGHT == 400
    and M.WINDOW_MAX_HEIGHT_FRACTION == 0.85, "height 520 default / 400 floor / 85% cap")
  check(M.LAYOUT_VERSION == 3, "the saved-state marker is 3")
  check(M.HEADER_TOGGLE_WIDTH == 20
    and M.HEADER_CLOSE_CLEARANCE == 12 and M.HEADER_ICON_SIZE == 16
    and M.HEADER_TITLE_GAP == 12 and M.HEADER_STATUS_SLOT == 32
    and M.HEADER_RAIL_CAPTION == "Contacts", "header constants")
  check(M.TOP_BAR_HEIGHT == 36 and M.CONTACT_HEADER_HEIGHT == 56,
    "standalone top window bar is 36px and contact header is 56px")
  check(M.MENU_WIDTH == 160 and M.MENU_ROW_HEIGHT == 24 and M.MENU_RULE_ALPHA == 0.35,
    "the contact context menu: 160 wide, 24px rows, a 0.35 rule")
  check(M.TARGET_HEIGHT == 32, "the new-target strip is 32 tall")
  check(M.GLYPH_RAIL_CLOSED == ">" and M.GLYPH_RAIL_OPEN == "<"
    and M.GLYPH_CLOSE == "X", "the header glyphs are ASCII constants (single framed X close)")
  check(M.CONTACT_SEARCH_HEIGHT == 28 and M.CONTACT_SEARCH_MARGIN_X == 12
    and M.CONTACT_SEARCH_MARGIN_Y == 8, "search box 28px + 12px h-margin + 8px v-margin")
  check(M.SEARCH_TOTAL_HEIGHT == 44, "search strip total is 44")
  check(Win.RailPart(true) == 221 and Win.RailPart(false) == 0, "rail part 221 open / 0 closed")
  check(Win.WindowDefaultWidth(true) == 760 and Win.WindowDefaultWidth(false) == 539,
    "window default 760 open / 539 closed")
  check(Win.WindowMinWidth(true) == 600 and Win.WindowMinWidth(false) == 379,
    "window min 600 open / 379 closed")
  check(Win.ThreadLeft(true) == 237 and Win.ThreadLeft(false) == 16,
    "contact header left block at 237 open / 16 closed")

  local open = Win.CalculateLayout({}, 760, 520)
  check(open.railOpen == true and open.railWidth == 220 and open.railPart == 221,
    "a fresh layout has the rail open at 220")
  check(open.columnWidth == 539 and open.contentWidth == 539, "the conversation column is 760 - 221 = 539")
  check(open.contactsHeight == 520 - M.TOP_BAR_HEIGHT, "contactsHeight = height - topBarHeight")
  check(open.threadHeight == open.contentHeight - M.CONTACT_HEADER_HEIGHT - 1 - open.composerHeight - 1,
    "threadHeight = contentHeight - contactHeader - 1 - composerHeight - 1")
  check(open.contactsListHeight == open.contactsHeight - M.TAB_BAR_HEIGHT - 1 - M.SEARCH_TOTAL_HEIGHT,
    "contactsListHeight = contactsHeight - mode switcher - 1 - search strip")
  check(open.threadWidth == 527, "threadWidth = 539 column - 12px scroll cue gutter = 527")
  check(open.railRowWidth == 220 - 12, "a rail row is 220 - 12 = 208 wide")

  local closed = Win.CalculateLayout({ railOpen = false }, 539, 520)
  check(closed.railOpen == false and closed.railWidth == 0 and closed.railPart == 0,
    "a closed rail takes no width")
  check(closed.columnWidth == 539, "the closed column is the whole 539 window")
  check(closed.contactsWidth == 0, "a closed rail lays out at 0px (the pane hidden)")

  local allowed = Win.CalculateLayout({ railOpen = true }, 900, 520)
  check(allowed.width == 900 and allowed.columnWidth == 900 - 221,
    "a 900px request is within the cap; the column is 679")
  local huge = Win.CalculateLayout({ railOpen = true }, 1400, 520)
  check(huge.width == 1200 and huge.columnWidth == 1200 - 221,
    "a 1400px request clamps to the 1200 cap")
  check(huge.threadWidth == (1200 - 221) - 12, "bubble column follows the max cap")
  local hugeClosed = Win.CalculateLayout({ railOpen = false }, 1400, 520)
  check(hugeClosed.width == 1200 and hugeClosed.columnWidth == 1200,
    "rail closed the 1400px request clamps to the 1200 cap")
  local tiny = Win.CalculateLayout({ railOpen = false }, 200, 100)
  check(tiny.width == 379 and tiny.height == 400, "a too-small request clamps to 379 x 400")
  local narrow = Win.CalculateLayout({ railOpen = false }, 379, 520)
  check(narrow.threadWidth == 367, "bubble column 367 at the 379 floor")
  local bad = Win.CalculateLayout({ railOpen = true }, "abc", -5)
  check(bad.width == 760 and bad.height == 400, "garbage width/height fall back / clamp, never throw")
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

-- ── W3: the frame, geometry restore and save (Layout B) ──────────────────────
do
  local world = freshWorld()
  local Win, rt = world.Win, world.rt
  Win.Bind(rt)
  local f = frameOf(world)
  check(type(f) == "table", "Bind builds the frame")
  check(f:GetName() == "MightiePackWhispers", "the frame is named MightiePackWhispers")
  check(f:GetWidth() == 760 and f:GetHeight() == 520,
    "Standalone shell: the fresh default frame is 760x520 (rail open, column 539)")
  check(world.character.window.railOpen == true and world.character.window.layoutVersion == 3,
    "Bind -> ensureFrame migrates: railOpen true, layoutVersion 3")
  check(f:IsShown() == false, "the frame starts hidden")
  check(type(f:GetScript("OnUpdate")) == "function", "the frame has an OnUpdate (dirty flush)")
  check(type(f:GetScript("OnDragStart")) == "function" and type(f:GetScript("OnDragStop")) == "function",
    "the frame drags")
  check(type(f:GetScript("OnKeyDown")) == "function", "the frame handles Esc (OnKeyDown)")
  check(f.hasBackdrop == true, "the frame is a Theme fill (backdrop)")
  check(type(f.backdropColor) == "table" and math.abs(f.backdropColor[4] - 0.99) < 0.002,
    "the frame paints opaque bgCanvas (alpha 0.99) from Theme tokens")
  check(type(world.W.chromeOverlay) == "table" and type(world.W.chromeOverlay.edge) == "table",
    "outer burnished-gold border renders on W.chromeOverlay above child regions")
  check(type(world.W.lodgeCorners) == "table" and #world.W.lodgeCorners == 4,
    "W.chromeOverlay carries Home's 4 curled brass filigree corners")

  Win.Show()
  local layout = world.W.layout
  check(layout ~= nil and layout.contentWidth == 539, "layout is computed at show (539 column)")
  check(world.W.contactsPane:GetWidth() == 220 and world.W.contactsPane:GetHeight() == 520 - 36,
    "Standalone shell: contacts pane is 220 x 484")
  check(world.W.transcriptPane:GetWidth() == 539
    and world.W.transcriptPane:GetHeight() == (520 - 36) - 56 - 1 - world.Win.METRICS.COMPOSER_HEIGHT - 1,
    "Standalone shell: the thread viewport spans the column between contact header and composer")
  check(world.W.composerBg:GetHeight() == world.Win.METRICS.COMPOSER_EDIT_HEIGHT
    and world.W.composerBg:GetWidth() == 539 - world.Win.METRICS.COMPOSER_PAD_X * 2,
    "the composer box spans full-width with 12px horizontal margins and 36px height")
  check(world.W.composerFooter:GetHeight() == world.Win.METRICS.COMPOSER_HEIGHT
    and world.W.composerFooter:GetWidth() == 539,
    "the composer footer spans the conversation column at 52")
  check(world.W.sendBtn:GetWidth() == world.Win.METRICS.COMPOSER_ICON_SIZE
    and world.W.sendBtn:GetHeight() == world.Win.METRICS.COMPOSER_ICON_SIZE,
    "Send is an inline 18x18 icon inside the composer")
  check(world.W.header:GetHeight() == world.Win.METRICS.TOP_BAR_HEIGHT
    and world.W.header:GetWidth() == 760,
    "the top window bar is 36 tall across the window")
  check(world.W.contactHeader:GetHeight() == world.Win.METRICS.CONTACT_HEADER_HEIGHT
    and world.W.contactHeader:GetWidth() == 539,
    "the contact header is 56 tall across the right pane")
  check(world.W.grip ~= nil and world.W.grip:GetWidth() == world.Win.METRICS.GRIP_SIZE
    and world.W.grip:GetHeight() == world.Win.METRICS.GRIP_SIZE,
    "the window carries a bottom-right resize grip")
  local sizingPoint = nil
  f.StartSizing = function(self, point) sizingPoint = point; self.sizing = true end
  world.W.grip:GetScript("OnMouseDown")(world.W.grip, "LeftButton")
  check(sizingPoint == "BOTTOMRIGHT", "the grip starts sizing the frame from BOTTOMRIGHT")
  f:SetSize(800, 600)
  world.W.grip:GetScript("OnMouseUp")(world.W.grip)
  check(f.sizing == true, "the grip released sizing")
  check(world.character.window.width == 800 and world.character.window.height == 600,
    "resize end persists the new size to MightiePackWhisperCharDB.window")
  f:SetSize(760, 520)
  world.Win.Relayout()
  local paneLeft, _, paneRel, paneX, paneY = world.W.transcriptPane:GetPoint(1)
  check(paneLeft == "TOPLEFT" and paneRel == "TOPLEFT" and paneX == 221 and paneY == -(36 + 56 + 1),
    "the transcript pane sits right of the 220 rail + 1px divider, under top bar + contact header")

  -- Drag stop persists geometry to MightiePackWhisperCharDB.window.
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 120, -80)
  f:SetSize(800, 620)
  f:GetScript("OnDragStop")(f)
  local state = world.character.window
  check(state.anchorPoint == "TOPLEFT" and state.relativePoint == "TOPLEFT",
    "drag stop saves the anchor points")
  check(state.x == 120 and state.y == -80, "drag stop saves the offsets")
  check(state.width == 800 and state.height == 620, "drag stop saves the size")

  -- Migration of a saved v1/v2 table lands cleanly on 760x520, layoutVersion 3.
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
  check(rf:GetWidth() == 760 and rf:GetHeight() == 520,
    "migration: a legacy saved window resets to 760x520 (rail open)")
  local rstate = restored.character.window
  check(rstate.layoutVersion == 3 and rstate.railOpen == true
    and rstate.contactsWidth == nil and rstate.contactsCollapsed == nil,
    "migration: layoutVersion 3, railOpen true, the old pane fields dropped")
  local rp, _, rrp, rx, ry = rf:GetPoint(1)
  check(rp == "TOPLEFT" and rrp == "TOPLEFT" and rx == 64 and ry == -48,
    "saved position is restored at first open")
  restored.Win.Show()
  check(restored.W.layout.railOpen == true and restored.W.layout.contactsWidth == 220
    and restored.W.layout.contentWidth == 539, "the restored layout runs the 539 column")
  local strip = freshWorld({
    characterState = {
      window = {
        anchorPoint = "CENTER", relativePoint = "CENTER", x = 0, y = 0,
        width = 900, height = 560, contactsWidth = 300, contactsCollapsed = true,
      },
    },
  })
  strip.Win.Bind(strip.rt)
  local sf = frameOf(strip)
  check(sf:GetWidth() == 539 and strip.character.window.railOpen == false,
    "migration: an old collapsed character lands on railOpen false / 539")
  local short = freshWorld({
    characterState = { window = { width = 760, height = 1000, railOpen = true, layoutVersion = 3 } },
  })
  local maxH = math.floor(UIParent:GetHeight() * 0.85)
  check(short.Win.MaxHeight() == maxH, "MaxHeight is 85% of UIParent:GetHeight() (UI units)")
  short.Win.Bind(short.rt)
  check(frameOf(short):GetHeight() == maxH, "a saved height above the cap clamps to 85% of the screen")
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
  world.character.activeKeyByTab = {}
  local opened = rt.toggle()
  check(opened == true and rt.isWindowVisible() == true, "rt.toggle opens the window")
  check(world.character.activeConversationKey == "wow::WOW::alice",
    "with no selection, /mpw opens the most recent conversation (pin does not decide it)")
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
  -- Layout B + Parity Card 1: the header Pin/Read/Del buttons are gone, and so
  -- are the header menu button and the rail-row hover strip — one right-click
  -- context menu carries the game + conversation actions.
  check(W.pinBtn == nil and W.readBtn == nil and W.deleteBtn == nil and W.newBtn == nil
    and W.menuBtn == nil and W.threadMenu == nil and Win.PaintRailActions == nil,
    "Parity Card 1: the header buttons, the header menu and the row strip retire")
  local menu = W.contextMenu
  check(type(menu) == "table" and type(menu.menu) == "table",
    "the contact context menu is a pooled T.Dropdown")
  -- Open it through the real rail right-click path: the rows reflect the thread.
  local row = nil
  for _, r in ipairs(W.railRows or {}) do
    if type(r) == "table" and r._key == "wow::WOW::alice" then row = r end
  end
  check(type(row) == "table" and type(row:GetScript("OnMouseDown")) == "function",
    "a rail row carries its right-click handler")
  if type(row) == "table" and type(row:GetScript("OnMouseDown")) == "function" then
  row:GetScript("OnMouseDown")(row, "LeftButton")
  check(menu:IsOpen() == false, "a LEFT press on a rail row opens nothing")
  row:GetScript("OnMouseDown")(row, "RightButton")
  check(menu:IsOpen() == true and menu.menu:IsShown() == true,
    "right-clicking a rail contact opens the context menu")
  local rows = menu.rows or {}
  check(type(rows[1]) == "table" and rows[1]:GetText() == "Invite to Party",
    "the menu's first row is Invite to Party (game actions section first)")
  local labels = {}
  for i, r in ipairs(rows) do labels[i] = r:GetText() end
  -- Bundle A-2 lands the conversation rows the later cards left out: Mute,
  -- the Notify when online checkbox, Set nickname…, Edit note…, Export.
  -- Moderation adds the block rows after Ignore (for 1 day / 1 week /
  -- Forever) in the same first section.
  check(table.concat(labels, "|")
    == "Invite to Party|Invite to Guild|Add Friend|Ignore|Block for 1 day|Block for 1 week|Block forever|Mark as unread|Unpin|Mute|[ ] Notify when online|Set nickname…|Edit note…|Export conversation|Delete",
    "the full menu order by state — got " .. table.concat(labels, "|"))
  check(rows[8]:GetText() == "Mark as unread",
    "the open (selected) thread is read, so the row offers Mark as unread")
  alice.unreadCount = 4
  menu:Close()
  row:GetScript("OnMouseDown")(row, "RightButton")
  rows = menu.rows
  check(rows[8]:GetText() == "Mark read", "an unread thread offers Mark read")
  check(rows[9]:GetText() == "Unpin", "a pinned thread offers Unpin")
  check(rows[8]._entry.section == true, "the conversation section opens with a rule")
  check(rows[15] and rows[15]._entry ~= nil and rows[15]._entry.value == "delete"
    and rows[15]._entry.danger == true,
    "the Delete row is the danger row (a rule above it)")
  -- Every game row is DISABLED in the mock: no client predicates answer.
  for i = 1, 4 do
    check(rows[i]:IsEnabled() == false,
      "fail closed: row " .. i .. " (" .. tostring(labels[i]) .. ") is disabled with no client answer")
  end
  -- The block rows need no client API (they write the module's own list).
  for i = 5, 7 do
    check(rows[i]:IsEnabled() == true,
      "the block rows are available with no client API (row " .. i .. ")")
  end
  menu:Close()
  check(menu:IsOpen() == false, "closing the context menu ends its open state")
  end
  check(Win.TogglePin() == false and alice.pinned == false, "a second press unpins")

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
  -- W-03: the typed target is HELD for its first line — no record is persisted
  -- for a name-only start (a mistyped name used to leave an empty thread in
  -- MightiePackWhisperDB forever).
  check(Store.Find(rt.store, "wow::WOW::carol") == nil,
    "W-03: Enter starts the target without persisting a conversation record")
  local carolDraft = Win.PendingTarget("wow::WOW::carol")
  check(type(carolDraft) == "table" and carolDraft.displayName == "Carol" and carolDraft.channel == "WOW",
    "the held target carries the name + channel")
  check(world.character.activeConversationKey == "wow::WOW::carol", "the held target is selected")
  check(Win.ActiveKey() == "wow::WOW::carol", "ActiveKey resolves the held target")
  check(W.title:GetText() == "Carol", "the header names the held target (got "
    .. tostring(W.title:GetText()) .. ")")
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
  check(Store.Find(rt.store, "bnet::BN::sam#1234") == nil,
    "W-03: a BattleTag target persists nothing until its first line")
  local samDraft = Win.PendingTarget("bnet::BN::sam#1234")
  check(type(samDraft) == "table" and samDraft.channel == "BN" and samDraft.battleTag == "Sam#1234"
    and samDraft.displayName == "Sam#1234", "the held BN target carries the BattleTag")
  local entryName = Win.DisplayName(samDraft.displayName, Win.CollectClashingBattleTags(rt.store))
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

-- ── W9d: the new-whisper strip draws ABOVE the transcript (z-order) ─────────
-- The live defect on 7e1b7b6: "+ New" opened the recipient box BEHIND the
-- transcript. The strip is a shallow child of the window frame while the
-- pooled bubble rows live under the scroll frame's content, so by the
-- client's default child-level rule every bubble row paints over it. These
-- pins assert the DRAW ORDER the client model computes (strata, level,
-- creation order) and the mouse owner across the strip — not just that the
-- frames exist.
do
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W, Store = world.Win, world.rt, world.W, world.Store
  Win.Bind(rt)
  local alice = addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  alice.lastActivityAt = 1000
  alice.messages = {}
  for index = 1, 20 do
    alice.messages[#alice.messages + 1] = {
      id = "z" .. index, direction = (index % 2 == 0) and "out" or "in",
      kind = "user", text = "line " .. index .. " from Alice", sentAt = 400000 + index,
      playerName = "Alice",
    }
  end
  Win.Show()
  Win.Select("wow::WOW::alice")

  local list = W.transcriptList
  local stripBg, stripEntry = W.newTargetBg, W.newTargetEntry
  local rows = W.transcriptRows
  local top = rows[1]
  check(list ~= nil and list.frame ~= nil and type(top) == "table" and type(top._bubble) == "table",
    "the transcript painted pooled bubble rows under the scroll list")
  check(stripBg ~= nil and stripEntry ~= nil, "the + New strip and its entry exist")

  -- The transcript as the reader left it: rows + bubbles + scroll offset.
  local function snapshot()
    local ids, bubbles = {}, 0
    for _, row in ipairs(W.transcriptRows) do
      if type(row) == "table" and row._messageId ~= nil and row:IsShown() then
        ids[#ids + 1] = row._messageId
        if type(row._bubble) == "table" and row._bubble:IsShown() then
          bubbles = bubbles + 1
        end
      end
    end
    return table.concat(ids, ","), list:GetOffset(), list.max, bubbles
  end
  list:SetOffset(math.min(40, list.max))
  local scrolledOffset = list:GetOffset()
  local beforeIds, beforeOffset, beforeMax, beforeBubbles = snapshot()
  check(beforeBubbles > 0, "the snapshot sees painted bubbles")

  -- Open the strip over the transcript.
  check(Win.ToggleNewTarget() == true and stripBg:IsShown() == true and stripEntry.focused == true,
    "the + New strip opens (shown + focused) over the transcript")

  -- Draw order: the strip and its entry out-rank the whole transcript
  -- subtree (pane → scroll frame → cue → pooled rows → bubbles).
  check(C.DrawsAbove(stripBg, list.frame) == true,
    "the strip draws above the transcript's scroll frame")
  check(C.DrawsAbove(stripBg, list.cue) == true,
    "the strip draws above the transcript's scroll cue")
  check(C.DrawsAbove(stripBg, top) == true,
    "the strip draws above the first pooled bubble row")
  check(C.DrawsAbove(stripBg, top._bubble) == true,
    "the strip draws above the first bubble")
  check(C.DrawsAbove(stripEntry, top) == true and C.DrawsAbove(stripEntry, top._bubble) == true,
    "the target entry draws above the transcript rows and their bubbles")
  check(stripBg:GetFrameLevel() > list.frame:GetFrameLevel(),
    "the strip's frame level is above the transcript list frame's")
  check(stripEntry:GetFrameLevel() > stripBg:GetFrameLevel(),
    "the entry rides above the strip's own background")
  local shadowed, shadowedBy = 0, nil
  for _, row in ipairs(rows) do
    if type(row) == "table" and row:IsShown() then
      if not C.DrawsAbove(stripBg, row) then
        shadowed, shadowedBy = shadowed + 1, "row"
      end
      if type(row._bubble) == "table" and row._bubble:IsShown()
        and not C.DrawsAbove(stripEntry, row._bubble) then
        shadowed, shadowedBy = shadowed + 1, "bubble"
      end
    end
  end
  check(shadowed == 0, "no pooled transcript row or bubble draws above the strip (shadowed "
    .. shadowed .. " " .. tostring(shadowedBy) .. ")")

  -- Clickable: the entry owns the mouse across the strip's whole rect, and no
  -- mouse-enabled frame draws above it at those points.
  local rect = C.Rect(stripEntry)
  local points = {
    { (rect.left + rect.right) / 2, (rect.top + rect.bottom) / 2 },
    { rect.left + 2, rect.top - 2 },
    { rect.right - 2, rect.top - 2 },
    { rect.left + 2, rect.bottom + 2 },
    { rect.right - 2, rect.bottom + 2 },
  }
  local ownerMisses, clickShadow = 0, 0
  for _, p in ipairs(points) do
    if C.MouseOwnerAt(p[1], p[2]) ~= stripEntry then
      ownerMisses = ownerMisses + 1
    end
    for _, frame in ipairs(C.MouseStack(p[1], p[2])) do
      if frame ~= stripEntry and C.DrawsAbove(frame, stripEntry) then
        clickShadow = clickShadow + 1
      end
    end
  end
  check(ownerMisses == 0, "the recipient entry owns the click across the whole strip (misses "
    .. ownerMisses .. ")")
  check(clickShadow == 0, "no mouse-enabled frame draws above the entry at the strip (shadowed "
    .. clickShadow .. ")")

  -- Esc cancels: focus clears, the box hides, no conversation starts.
  local conversationsBefore = 0
  for _ in pairs(rt.store.conversations) do conversationsBefore = conversationsBefore + 1 end
  stripEntry:GetScript("OnEscapePressed")(stripEntry)
  check(W._newTargetOpen == false and stripBg:IsShown() == false, "Esc closes the recipient box")
  check(stripEntry.focused == false, "Esc clears the entry's focus")
  local conversationsAfter = 0
  for _ in pairs(rt.store.conversations) do conversationsAfter = conversationsAfter + 1 end
  check(conversationsAfter == conversationsBefore, "Esc starts no conversation")

  -- Hiding the box restores the transcript exactly: same rows, same bubbles,
  -- same scroll offset, no lost lines.
  local afterIds, afterOffset, afterMax, afterBubbles = snapshot()
  check(afterIds == beforeIds, "the transcript rows are unchanged after Esc")
  check(afterBubbles == beforeBubbles, "every painted bubble is still there after Esc ("
    .. afterBubbles .. " vs " .. beforeBubbles .. ")")
  check(afterOffset == scrolledOffset and beforeOffset == scrolledOffset,
    "the transcript scroll offset is unchanged after Esc (" .. tostring(afterOffset)
      .. " vs " .. tostring(scrolledOffset) .. ")")
  check(afterMax == beforeMax, "the transcript's scroll range is unchanged after Esc")

  -- A resize while the box is open keeps the order: OnSizeChanged relayouts
  -- and marks dirty, the next frame repaints the re-wrapped bubbles.
  local f = world.W.frame
  local anchorPoint, _, anchorRel, anchorX, anchorY = stripBg:GetPoint(1)
  Win.ToggleNewTarget(true)
  f:SetSize(1040, 600)
  f:GetScript("OnSizeChanged")(f)
  f:GetScript("OnUpdate")(f, 0.016)
  local resizedPoint, _, resizedRel, resizedX, resizedY = stripBg:GetPoint(1)
  check(resizedPoint == anchorPoint and resizedRel == anchorRel
    and resizedX == anchorX and resizedY == anchorY,
    "a resize keeps the strip's relayout anchor")
  local resizedTop = rows[1]
  check(stripBg:IsShown() == true and C.DrawsAbove(stripBg, resizedTop) == true
    and C.DrawsAbove(stripEntry, resizedTop._bubble) == true,
    "a resize keeps the strip above the re-wrapped transcript rows")
  check(stripBg:GetFrameLevel() > list.frame:GetFrameLevel(),
    "a resize keeps the strip's level above the transcript list frame")
  Win.ToggleNewTarget(false)
  check(W._newTargetOpen == false and stripBg:IsShown() == false, "the box closes again after the resize")

  -- Typing a name + Enter still starts the conversation through the real
  -- handler path, selects it, hides the box and hands focus to the composer.
  Win.ToggleNewTarget(true)
  stripEntry:SetText("Carol")
  check(W.newTargetHint:IsShown() == false, "typing hides the hint")
  stripEntry:GetScript("OnEnterPressed")(stripEntry)
  check(Store.Find(rt.store, "wow::WOW::carol") == nil,
    "W-03: Enter holds the typed target — no record persists for a name-only start")
  check(type(Win.PendingTarget("wow::WOW::carol")) == "table", "the typed target is held for its first line")
  check(world.character.activeConversationKey == "wow::WOW::carol", "the new conversation is selected")
  check(W._newTargetOpen == false and stripBg:IsShown() == false, "the box hides once the conversation starts")
  check(stripEntry:GetText() == "", "the entry clears after starting")
  check(W.composer.focused == true, "the composer takes focus for the message")

  -- A fresh layout keeps the order too (the level is applied on every
  -- Win.Relayout, not only at build time).
  Win.Relayout()
  check(C.DrawsAbove(stripBg, W.transcriptList.frame) == true
    and C.DrawsAbove(stripEntry, W.transcriptList.cue) == true,
    "a plain relayout keeps the strip above the transcript subtree")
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

-- ── W9d: hyperlinks in combat — the click is held, never dispatched ─────
-- Hardening (Dec 30 2026, Hark's notes on PR #492): SetItemRef is the
-- client's link dispatcher; what it triggers runs under addon taint, and
-- under combat lockdown those refusals print ADDON_ACTION_BLOCKED past a
-- pcall. So in combat the click is held and the combat watcher's regen
-- branch dispatches it after combat; a hold older than ~10s is dropped.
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
  local link2 = "|cff0070dd|Hitem:2002:0:0:0:0:0:0:0|h[Blue Widget]|h|r"

  _G.InCombatLockdown = function() return true end
  check(Win.HandleHyperlinkClick(link, "[Linen Cloth]", "LeftButton") == true,
    "W9d. a link click in combat is still handled")
  check(#refs == 0, "W9d. SetItemRef is never called under combat lockdown")
  check(type(W._pendingLink) == "table" and W._pendingLink.link == link,
    "W9d. the clicked link is held for combat end")
  check(Win.HandleHyperlinkClick(link2, "[Blue Widget]", "LeftButton") == true,
    "W9d. a second in-combat click is handled")
  check(W._pendingLink.link == link2, "W9d. the latest click wins the held slot")

  _G.InCombatLockdown = function() return false end
  check(Win.OpenHeldLink() == true, "W9d. the held link opens when combat ends")
  check(#refs == 1 and refs[1].link == link2 and refs[1].text == "[Blue Widget]",
    "W9d. the held link goes through SetItemRef after lockdown")
  check(W._pendingLink == nil, "W9d. the held slot is cleared once opened")
  check(Win.OpenHeldLink() == false, "W9d. opening with nothing held is a no-op")
  check(#refs == 1, "W9d. the no-op opens nothing")

  -- The held link ages out: a click held through a long fight is dropped,
  -- not popped open minutes later (Hark note 1 on PR #492).
  local fakeNow = 100
  _G.GetTime = function() return fakeNow end
  _G.InCombatLockdown = function() return true end
  check(Win.HandleHyperlinkClick(link, "[Linen Cloth]", "LeftButton") == true,
    "W9d. a click is held with the clock running")
  fakeNow = 111
  _G.InCombatLockdown = function() return false end
  check(Win.OpenHeldLink() == false, "W9d. a hold older than 10 seconds is dropped")
  check(#refs == 1, "W9d. the stale hold never reaches SetItemRef")
  check(W._pendingLink == nil, "W9d. the stale hold is cleared when dropped")
  fakeNow = 200
  _G.InCombatLockdown = function() return true end
  check(Win.HandleHyperlinkClick(link, "[Linen Cloth]", "LeftButton") == true,
    "W9d. a fresh click is held again")
  fakeNow = 205
  _G.InCombatLockdown = function() return false end
  check(Win.OpenHeldLink() == true, "W9d. a hold inside 10 seconds still opens")
  check(#refs == 2 and refs[2].link == link, "W9d. the fresh hold goes through SetItemRef")
  _G.GetTime = nil

  -- The flush is wired into the combat watcher, not left as dead code:
  -- the definition plus the PLAYER_REGEN_ENABLED call site.
  local source = readFile(root .. "/MightiePack/Modules/Whispers/Window.lua") or ""
  local mentions = 0
  for _ in source:gmatch("OpenHeldLink") do
    mentions = mentions + 1
  end
  check(mentions >= 2, "W9d. OpenHeldLink is defined and called by the combat watcher")

  _G.InCombatLockdown = nil
  _G.IsShiftKeyDown = nil
  _G.SetItemRef = nil
end

-- ── W9e: focus calls under combat lockdown ────────────────────────────────
-- The same lockdown rule as W9d, applied to the composer's SetFocus and the
-- new-target entry's: focus is never urgent (A10 already clears it at
-- combat start), so in combat the boxes open unfocused instead of making a
-- call the client may refuse.
do
  local world = freshWorld()
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  Win.Show()

  Win.FocusComposer()
  check(W.composer.focused == true, "W9e. control: the composer focuses out of combat")
  Win.ClearComposerFocus()
  check(W.composer.focused ~= true, "W9e. control: clear focus works")
  Win.ToggleNewTarget(true)
  check(W.newTargetEntry.focused == true, "W9e. control: the new-target entry focuses out of combat")
  Win.ToggleNewTarget(false)

  _G.InCombatLockdown = function() return true end
  Win.FocusComposer()
  check(W.composer.focused ~= true, "W9e. the composer is not focused under combat lockdown")
  Win.ToggleNewTarget(true)
  check(W.newTargetEntry.focused ~= true, "W9e. the new-target entry is not focused under combat lockdown")
  Win.ToggleNewTarget(false)
  _G.InCombatLockdown = nil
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

  -- Esc on the frame with the composer focused clears the focus only —
  -- Bundle B: that is the escClosesWindow OFF (two-step) rule; ON
  -- (the default, pinned in whispers_bundle_b_spec B3) closes at once.
  local savedEscCloses = world.account.settings.escClosesWindow
  world.account.settings.escClosesWindow = false
  Win.FocusComposer()
  f:GetScript("OnKeyDown")(f, "ESCAPE")
  check(composer.focused == false, "Esc on the frame clears composer focus first")
  check(rt.isWindowVisible() == true, "the first Esc leaves the window open")
  f:GetScript("OnKeyDown")(f, "ESCAPE")
  check(rt.isWindowVisible() == false, "the next Esc closes the window")
  world.account.settings.escClosesWindow = savedEscCloses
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

-- ── W10: the rail drawer — ToggleRail / SetRailOpen (Layout B §2.2, §2.5) ─────
do
  local world = freshWorld()
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  Win.Show()
  local f = frameOf(world)
  local M = Win.METRICS
  check(Win.SetContactsWidth == nil and Win.ExpandRail == nil and Win.UpdateDividerDrag == nil,
    "Layout B: the divider drag and its hysteresis retire")
  check(W.layout.railOpen == true and W.layout.contactsWidth == 220
    and W.layout.contentWidth == 539 and f:GetWidth() == 760,
    "the drawer starts open: 220 rail + 539 column = 760")

  -- Closing: the window shrinks by the rail part (221) and the RIGHT edge holds
  -- still, so the conversation column does not move on screen.
  local rightBefore = f:GetRight()
  check(Win.ToggleRail("toggle") == false, "the toggle closes the open rail")
  local rightAfter = f:GetRight()
  check(f:GetWidth() == 539, "closing the rail shrinks the frame by 221 (760 -> 539)")
  check(math.abs(rightAfter - rightBefore) < 0.001,
    "closing holds the window's right edge still (the column does not move)")
  check(math.abs((world.character.window.x or 0) - 110.5) < 0.001,
    "the saved x shifts by the right-edge delta (+110.5 at CENTER/CENTER) — got "
      .. tostring(world.character.window.x))
  check(world.character.window.railOpen == false and world.character.window.width == 539
    and world.character.window.layoutVersion == 3,
    "railOpen false + the new width + layoutVersion 3 are written to the saved table")
  check(W.layout.railOpen == false and W.layout.railWidth == 0 and W.layout.contentWidth == 539,
    "the closed drawer takes 0px: the column is the whole 539 window")
  check(W.contactsPane:IsShown() == false and W.searchBg:IsShown() == false
    and W.searchBox:IsShown() == false and W.searchPencil == nil
    and W.tabBar:IsShown() == false and W.railList.frame:IsShown() == false,
    "a closed sidebar hides the pane, mode switcher, search, and list (no duplicate pencil)")
  check(W.divider:IsShown() == false, "a closed rail hides the rail/column hairline")
  check(W.transcriptPane:GetWidth() == 539, "the transcript well is the full 539 column")
  check(W.railToggle._label:GetText() == ">", "the toggle reads \">\" when the rail is closed")

  -- Opening again: back to 760, right edge still held, the column kept.
  rightBefore = f:GetRight()
  check(Win.ToggleRail("toggle") == true, "the toggle opens the closed rail")
  rightAfter = f:GetRight()
  check(f:GetWidth() == 760, "opening the rail grows the frame by 221 (539 -> 760)")
  check(math.abs(rightAfter - rightBefore) < 0.001, "opening holds the right edge still too")
  check(math.abs(rightBefore - rightAfter) < 0.001 and world.character.window.railOpen == true,
    "railOpen true written back")
  check(math.abs((world.character.window.x or 0)) < 0.001,
    "the saved x returns to its original offset — got " .. tostring(world.character.window.x))
  check(W.contactsPane:IsShown() == true and W.searchBg:IsShown() == true
    and W.tabBar:IsShown() == true and W.railList.frame:IsShown() == true,
    "an open sidebar shows the mode switcher, search, and list")
  check(W.railToggle._label:GetText() == "<", "the toggle reads \"<\" with the rail open")

  -- Mode switcher sits at the top of the left sidebar; composer sits flush at bottom.
  local tbP, tbRel, tbRelP, tbX, tbY = W.tabBar:GetPoint(1)
  check(tbP == "TOPLEFT" and tbRel == W.contactsPane and tbRelP == "TOPLEFT" and tbX == 0 and tbY == 0,
    "mode switcher sits at the top of the left sidebar")
  local firstButton = nil
  for _, entry in pairs(W.tabs or {}) do
    if type(entry) == "table" and entry.index == 1 then firstButton = entry.button end
  end
  if type(firstButton) == "table" then
    local btnX = select(4, firstButton:GetPoint(1))
    check(btnX == Win.TabLeft(1, M.RAIL_WIDTH),
      "the first tab sits at TabLeft(1) from the sidebar edge (got x=" .. tostring(btnX) .. ")")
  else
    check(false, "precondition: the first tab button exists")
  end
  local ftP, _, _, _, ftY = W.composerFooter:GetPoint(1)
  local ftP2, _, _, _, ftY2 = W.composerFooter:GetPoint(2)
  check(ftP == "BOTTOMLEFT" and ftY == 0 and ftP2 == "BOTTOMRIGHT" and ftY2 == 0,
    "the composer footer sits flush on the window bottom edge (no tabs below it)")

  -- Closing while a search filter is up clears it, so the drawer reopens
  -- unfiltered (§2.2).
  Win.SetSearch("ali")
  check(Win.SearchQuery() == "ali", "the search filter is live")
  Win.SetRailOpen(false, "toggle")
  check(Win.SearchQuery() == "" and W.searchBox:GetText() == "",
    "closing the rail clears the search so it reopens unfiltered")
  Win.SetRailOpen(true, "toggle")

  -- Cap check: opening the rail on a 1400px-wide frame clamps to 1200.
  f:SetWidth(1400)
  world.character.window.railOpen = false
  Win.Relayout()
  local layout = Win.SetRailOpen(true, "toggle") and W.layout or nil
  check(layout ~= nil and layout.width == 1200 and layout.columnWidth == 979
    and f:GetWidth() == 1200, "opening the rail clamps a wide column to the 1200 cap")
end

-- ── W11: the transcript — chat bubbles (Jeremy's ruling, option B) ──────────
do
  _G.RAID_CLASS_COLORS = { MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W, Store = world.Win, world.rt, world.W, world.Store
  local M = Win.METRICS
  Win.Bind(rt)

  -- FormatClock — the reference's H:MM AM/PM.
  _G.date = nil
  check(Win.FormatClock(3780) == "1:03 AM",
    "FormatClock: 3780s -> 1:03 AM (got " .. tostring(Win.FormatClock(3780)) .. ")")
  check(Win.FormatClock(13 * 3600 + 5 * 60) == "1:05 PM", "FormatClock: afternoon reads 1:05 PM")
  check(Win.FormatClock(900) == "12:15 AM", "FormatClock: past midnight reads 12:xx AM")
  check(Win.FormatClock(0) == "" and Win.FormatClock(nil) == "", "FormatClock: no stamp, no clock")
  _G.date = function()
    return "01:03 AM"
  end
  check(Win.FormatClock(3780) == "1:03 AM",
    "FormatClock trusts the client's date() and strips its leading zero")
  _G.date = nil

  -- BubbleWidth — sized to the text, floored, clamped to 72% of the column.
  local pad = M.BUBBLE_PAD_H
  local shortW, shortInner = Win.BubbleWidth(60, 500)
  check(shortW == 60 + 2 * pad and shortInner == 60, "a short text sets the bubble width (text + 2×pad)")
  check(Win.BubbleWidth(3, 500) == M.BUBBLE_MIN_INNER + 2 * pad,
    "a tiny text floors at the minimum bubble width")
  local clamped, clampedInner, maxInner = Win.BubbleWidth(4000, 500)
  check(clamped == math.floor(500 * M.BUBBLE_MAX_FRACTION) and clampedInner == maxInner,
    "a long text clamps to 72% of the column")

  local longText = string.rep("word ", 80)
  local conversation = addConversation(world, "wow::WOW::alice", {
    channel = "WOW", displayName = "Alice", classTag = "MAGE",
  })
  conversation.lastIncomingAt = 3900
  conversation.messages = {
    { id = "m1", direction = "in", kind = "user", text = "hello", sentAt = 900,
      playerName = "Alice", classTag = "MAGE" },
    { id = "m2", direction = "out", kind = "user", text = "hi back", sentAt = 3700 },
    { id = "m3", direction = "in", kind = "system", text = "Alice is offline.", sentAt = 3720 },
    { id = "m4", direction = "out", kind = "user", text = "you there?", sentAt = 3800,
      delivery = "failed", blockedReason = "offline", target = "Alice", channel = "WOW" },
    { id = "m5", direction = "in", kind = "user", text = "back", sentAt = 3900, playerName = "Alice" },
    { id = "m6", direction = "in", kind = "user", text = longText, sentAt = 3950, playerName = "Alice" },
  }

  local clashes = Win.CollectClashingBattleTags(rt.store)
  local rows = Win.TranscriptRows(conversation, clashes)
  check(#rows == 6, "one transcript descriptor per stored message")
  check(rows[1].kind == "bubble" and rows[1].direction == "in" and rows[1].sender == "Alice"
    and rows[1].time == "12:15 AM" and rows[1].classTag == "MAGE",
    "an incoming row carries sender, class tag and clock time")
  check(rows[2].direction == "out" and rows[2].sender == "You", "an outgoing row reads You")
  check(rows[3].kind == "system" and rows[3].text == "Alice is offline.",
    "a system line is its own row kind (no bubble)")
  check(rows[2].seenAt == 3900 and rows[1].seenAt == nil,
    "the read marker lands on the newest answered outgoing line only")
  check(rows[4].seenAt == nil, "a failed line never takes the read marker")
  check(rows[5].seenAt == nil and rows[6].seenAt == nil, "incoming lines carry no read marker")
  check(rows[4].actions ~= nil and rows[4].actions[1] == "Retry" and rows[4].actions[2] == "Discard",
    "a failed line carries Retry + Discard (§11.6)")
  check(rows[2].actions == nil, "a normal send carries no delivery actions")
  local blocked = Win.DeliveryActions("blocked")
  check(blocked ~= nil and #blocked == 1 and blocked[1] == "Discard",
    "a blocked line carries Discard only")
  check(Win.DeliveryActions(nil) == nil, "no delivery field, no actions (A4: no queued state)")

  Win.Show()
  Win.Select("wow::WOW::alice")
  local pool = W.transcriptRows
  check(pool[1] ~= nil and pool[6] ~= nil and pool[7] == nil,
    "the transcript paints one pooled row per message")
  local column = W.layout.threadWidth

  local row1 = pool[1]
  local inPoint, _, inRel, inX = row1._bubble:GetPoint(1)
  local indent = M.TRANSCRIPT_PAD + M.BUBBLE_CLUSTER_INDENT
  check(inPoint == "TOPLEFT" and inRel == "TOPLEFT" and inX == indent,
    "an incoming bubble anchors left-indented past the 24x24 avatar (got " .. tostring(inPoint) .. " " .. tostring(inX) .. ")")
  local row2 = pool[2]
  local outPoint, _, outRel, outX = row2._bubble:GetPoint(1)
  check(outPoint == "TOPRIGHT" and outRel == "TOPRIGHT" and outX == -indent,
    "an outgoing bubble anchors right-indented past the 24x24 avatar")

  local expectedShort = Win.BubbleWidth(row1._text:GetStringWidth(), column)
  check(row1._bubble:GetWidth() == expectedShort,
    "the bubble is sized to its text (got " .. tostring(row1._bubble:GetWidth())
      .. " vs " .. tostring(expectedShort) .. ")")
  check(row1._bubble:GetWidth() < pool[6]._bubble:GetWidth(), "a longer text makes a wider bubble")
  check(pool[6]._bubble:GetWidth() == math.floor(column * M.BUBBLE_MAX_FRACTION),
    "a very long text clamps to the column's share")
  check(pool[6]._text:GetWidth() == pool[6]._bubble:GetWidth() - 2 * M.BUBBLE_PAD_H,
    "the text wraps at the bubble's inner width")
  check(pool[6]._bubble:GetHeight() > row1._bubble:GetHeight(),
    "a long text wraps taller than a short one")
  local _, _, _, _, outY = pool[2]._bubble:GetPoint(1)
  check(type(outY) == "number" and outY < 0,
    "the bubble drops below its meta line (y " .. tostring(outY) .. ")")

  check(row1._sender:GetText() == "Alice" and row1._time:GetText() == "12:15 AM",
    "incoming meta line: sender name + clock")
  check(row1._sender.color ~= nil and row1._sender.color[1] == 0.25
    and row1._sender.color[2] == 0.78 and row1._sender.color[3] == 0.92,
    "the incoming sender name is class-coloured")
  check(row2._sender:GetText() == " \194\183 You" and row2._time:GetText() == "1:05 AM",
    "outgoing read header: Seen <time> · You")
  check(row2._seen:IsShown() == true and row2._seen:GetText() == "Seen ",
    "outgoing cluster renders muted sage 'Seen ' above the first bubble (got "
      .. tostring(row2._seen:GetText()) .. ")")
  check(row1._seen:IsShown() == false, "no read line before the contact answered")

  -- Live links (A10): enabled on the bubble Frame (not the FontString), click
  -- opens, shift-click inserts.
  check(row1._bubble.hyperlinksEnabled == true, "bubble frame enables hyperlinks")
  local hyperlink = row1._bubble:GetScript("OnHyperlinkClick")
  check(hyperlink == Win.OnHyperlinkClick, "bubble frame carries Win.OnHyperlinkClick")
  check(row1._text.hyperlinksEnabled ~= true and row1._text:GetScript("OnHyperlinkClick") == nil,
    "bubble FontString does not own hyperlinks or OnHyperlinkClick")
  local refs = {}
  _G.SetItemRef = function(link)
    refs[#refs + 1] = link
  end
  local link = "|cff1eff00|Hitem:1001:0:0:0:0:0:0:0|h[Linen Cloth]|h|r"
  _G.IsShiftKeyDown = function() return false end
  hyperlink(row1._bubble, link, "[Linen Cloth]", "LeftButton")
  check(#refs == 1 and refs[1] == link, "a bubble link click opens through SetItemRef")
  _G.IsShiftKeyDown = function() return true end
  hyperlink(row1._bubble, link, "[Linen Cloth]", "LeftButton")
  check(#refs == 1 and W.composer:GetText() == link,
    "shift-click on a bubble link inserts it into the composer")
  _G.IsShiftKeyDown = nil
  _G.SetItemRef = nil
  W.composer:SetText("")

  -- System line, and the §11.6 actions under a failed bubble.
  check(pool[3]._bubble:IsShown() == false and pool[3]._system:IsShown() == true
    and pool[3]._system:GetText() == "Alice is offline.",
    "a system line paints centred text, not a bubble")
  check(pool[4]._retry:IsShown() == true and pool[4]._discard:IsShown() == true,
    "a failed line shows Retry + Discard under its bubble")
  check(pool[2]._retry:IsShown() == false and pool[2]._discard:IsShown() == false,
    "a normal send shows no delivery actions")
  check(pool[1]._retry:IsShown() == false, "an incoming bubble shows no delivery actions")

  -- A repaint with nothing left to show clears the pool.
  conversation.messages = {}
  Win.Refresh()
  check(W.transcriptRows[1] == nil or W.transcriptRows[1]:IsShown() == false,
    "an empty thread paints nothing")
  _G.RAID_CLASS_COLORS = nil
end

-- ── W11b: the §11.6 delivery actions on the bubble ──────────────────────────
do
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W, Store, Send = world.Win, world.rt, world.W, world.Store, world.W.Send
  Win.Bind(rt)
  addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  local failed = Send.RecordDelivery(rt, {
    conversationKey = "wow::WOW::alice", channel = "WOW", target = "Alice",
    displayName = "Alice", text = "are you there",
  }, "failed", "Send failed")
  check(failed ~= nil and failed.delivery == "failed", "precondition: a failed record is stored")
  local blocked = Send.RecordDelivery(rt, {
    conversationKey = "wow::WOW::alice", channel = "WOW", target = "Alice",
    displayName = "Alice", text = "blocked one",
  }, "blocked", "offline")
  check(blocked ~= nil and blocked.delivery == "blocked", "precondition: a blocked record is stored")
  Win.Show()
  Win.Select("wow::WOW::alice")
  local pool = W.transcriptRows
  local failedRow, blockedRow
  for index = 1, 2 do
    local row = pool[index]
    if type(row) == "table" and row._messageId == failed.id then failedRow = row end
    if type(row) == "table" and row._messageId == blocked.id then blockedRow = row end
  end
  check(failedRow ~= nil and blockedRow ~= nil, "both delivery lines painted")
  check(failedRow._retry:IsShown() == true and failedRow._discard:IsShown() == true,
    "failed => Retry + Discard")
  check(blockedRow._retry:IsShown() == false and blockedRow._discard:IsShown() == true,
    "blocked => Discard only")

  -- Discard removes the blocked line, and the next frame repaints around it.
  blockedRow._discard:GetScript("OnClick")(blockedRow._discard)
  local f = frameOf(world)
  f:GetScript("OnUpdate")(f, 0.016)
  local remaining = Store.Find(rt.store, "wow::WOW::alice").messages
  local blockedGone = true
  for _, message in ipairs(remaining) do
    if message.id == blocked.id then blockedGone = false end
  end
  check(blockedGone == true, "Discard removes the blocked line")
  check(W.transcriptRows[1]._messageId == failed.id,
    "the transcript repainted around the discarded line")

  -- Retry re-enters Send.Handle with the stored fields.
  world.sent = {}
  _G.SendChatMessage = function(text, chatType, lang, target)
    world.sent[#world.sent + 1] = { text = text, chatType = chatType, target = target }
  end
  local retryRow = W.transcriptRows[1]
  retryRow._retry:GetScript("OnClick")(retryRow._retry)
  check(#world.sent == 1 and world.sent[1].text == "are you there", "Retry re-sends the stored text")
  check(world.sent[1].chatType == "WHISPER" and world.sent[1].target == "Alice",
    "Retry targets the conversation")
  local afterRetry = Store.Find(rt.store, "wow::WOW::alice").messages
  check(#afterRetry == 0, "a successful Retry removes the failed line (the echo records the real one)")
  _G.SendChatMessage = nil
  check(Win.RetryMessage("no such id") == false and Win.DiscardMessage("no such id") == false,
    "an unknown message id touches nothing")
end

-- ── W11c: the transcript scrolls and follows the newest line ────────────────
do
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  local many = addConversation(world, "wow::WOW::many", { channel = "WOW", displayName = "Many" })
  many.messages = {}
  for index = 1, 30 do
    many.messages[#many.messages + 1] = {
      id = "s" .. index, direction = (index % 2 == 0) and "out" or "in",
      kind = "user", text = "line " .. index, sentAt = 4000 + index, playerName = "Many",
    }
  end
  Win.Show()
  Win.Select("wow::WOW::many")
  local list = W.transcriptList
  check(list ~= nil and list.frame ~= nil, "the transcript pane carries a scroll list")
  check(list.max > 0, "a long thread overflows the viewport (range " .. tostring(list.max) .. ")")
  check(list:GetOffset() == list.max, "the transcript opens on the newest line (pinned to bottom)")

  -- A reader who scrolled up keeps their place across a repaint.
  list:SetOffset(10)
  Win.Refresh()
  check(list:GetOffset() == 10, "a reader who scrolled up keeps their place on the next paint")

  -- At the bottom, a new line keeps following the bottom.
  list:SetOffset(list.max)
  many.messages[#many.messages + 1] = {
    id = "s31", direction = "in", kind = "user", text = "newest", sentAt = 5000, playerName = "Many",
  }
  Win.Refresh()
  check(list:GetOffset() == list.max, "a new line follows the bottom when the reader is at the bottom")

  -- Switching conversation jumps to that thread's newest line.
  local other = addConversation(world, "wow::WOW::other", { channel = "WOW", displayName = "Other" })
  other.messages = {}
  for index = 1, 20 do
    other.messages[#other.messages + 1] = {
      id = "o" .. index, direction = "in", kind = "user", text = "other " .. index,
      sentAt = 4000 + index, playerName = "Other",
    }
  end
  Win.Select("wow::WOW::other")
  check(W.transcriptList:GetOffset() == W.transcriptList.max,
    "selecting another conversation opens on its newest line")

  -- F1: the transcript paints the WHOLE stored thread — not the first 64 rows.
  local function paintedById()
    local byId = {}
    for _, row in ipairs(W.transcriptRows) do
      if type(row) == "table" and row._messageId ~= nil and row:IsShown() then
        byId[row._messageId] = row
      end
    end
    return byId
  end
  -- The lines visible inside the viewport at scroll offset `off` (content
  -- coordinates: a row's top is how far below the content's top it sits).
  local function visibleAt(off, viewHeight)
    local seen = {}
    for id, row in pairs(paintedById()) do
      local _, _, _, _, y = row:GetPoint(1)
      local top = -(tonumber(y) or 0)
      local bottom = top + (tonumber(row:GetHeight()) or 0)
      if bottom > off + 0.001 and top < off + viewHeight - 0.001 then
        seen[id] = true
      end
    end
    return seen
  end
  for index = 21, 70 do
    other.messages[#other.messages + 1] = {
      id = "o" .. index, direction = "in", kind = "user", text = "other " .. index,
      sentAt = 4000 + index, playerName = "Other",
    }
  end
  Win.Select("wow::WOW::other")
  local viewHeight = W.layout.threadHeight
  local painted70 = paintedById()
  check(painted70["o70"] ~= nil, "the newest line (o70) is painted past the old 64-row cap")
  check(painted70["o1"] ~= nil and painted70["o64"] ~= nil and painted70["o65"] ~= nil,
    "every stored line is painted, including the ones past 64")
  local paintedCount = 0
  for _ in pairs(painted70) do paintedCount = paintedCount + 1 end
  check(paintedCount == 70, "one painted row per stored message (got " .. paintedCount .. ")")
  local content70 = W.transcriptList.child:GetHeight()
  local scrollViewH = viewHeight - Win.METRICS.TRANSCRIPT_TOP_CLIP
  check(W.transcriptList.max == content70 - scrollViewH,
    "the scroll range covers every descriptor (max " .. tostring(W.transcriptList.max)
      .. " vs " .. tostring(content70 - scrollViewH) .. ")")
  check(W.transcriptList:GetOffset() == W.transcriptList.max,
    "the 70-line thread opens pinned to the bottom")
  check(visibleAt(W.transcriptList:GetOffset(), viewHeight)["o70"] == true,
    "the newest line is on screen when the thread opens")
  -- A reader can scroll all the way back up to the first line.
  W.transcriptList:SetOffset(0)
  local top70 = visibleAt(0, viewHeight)
  check(top70["o1"] == true, "scrolling to the top reaches the first stored line")
  check(top70["o70"] == nil, "the newest line is off-screen at the top (the thread overflows)")

  -- Up to the 200-message store cap: every line painted, the 200th reachable.
  for index = 71, 200 do
    other.messages[#other.messages + 1] = {
      id = "o" .. index, direction = "in", kind = "user", text = "other " .. index,
      sentAt = 4000 + index, playerName = "Other",
    }
  end
  Win.Select("wow::WOW::many")
  Win.Select("wow::WOW::other")
  local painted200 = paintedById()
  local painted200Count = 0
  for _ in pairs(painted200) do painted200Count = painted200Count + 1 end
  check(painted200Count == 200, "all 200 stored messages are painted (got " .. painted200Count .. ")")
  check(painted200["o200"] ~= nil and painted200["o1"] ~= nil,
    "the 200th stored message is painted alongside the first")
  check(W.transcriptRows[200] ~= nil and W.transcriptRows[201] == nil,
    "the pool grows to the stored count and no further")
  local content200 = W.transcriptList.child:GetHeight()
  check(W.transcriptList.max == content200 - scrollViewH,
    "the scroll range covers all 200 descriptors")
  check(W.transcriptList:GetOffset() == W.transcriptList.max,
    "the 200-line thread opens pinned to the bottom")
  check(visibleAt(W.transcriptList:GetOffset(), viewHeight)["o200"] == true,
    "the newest line is the one the thread opens on (o200)")
  W.transcriptList:SetOffset(0)
  check(visibleAt(0, viewHeight)["o1"] == true, "the first line is reachable at the top")
  W.transcriptList:SetOffset(W.transcriptList.max)
  check(visibleAt(W.transcriptList:GetOffset(), viewHeight)["o200"] == true,
    "scrolling to the bottom reaches the 200th message")
  Win.Select("wow::WOW::other")
  W.transcriptList:SetOffset(W.transcriptList.max)

  -- A resize re-wraps: OnSizeChanged marks dirty, the next frame repaints.
  local f = frameOf(world)
  f:SetSize(640, 480)
  f:GetScript("OnSizeChanged")(f)
  check(W._dirty == true, "a resize marks the window dirty (no rebuild inside OnSizeChanged)")
  f:GetScript("OnUpdate")(f, 0.016)
  check(W._dirty == false and W.layout.threadWidth == Win.CalculateLayout(world.character.window, 640, 480, world.character.window.contactsWidth).threadWidth,
    "the next frame repaints at the narrower column")
end

-- ── W11d: a reused bubble row measures its text fresh (F2) ──────────────────
-- The client's GetStringWidth lays the string out inside the width the
-- FontString currently carries — a pooled row that still holds the previous
-- line's SetWidth answers narrow for a longer new line. The mock's
-- width-aware mode (C.widthAwareStringWidth) models that; the paint must clear
-- the old width BEFORE measuring.
do
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  local M = Win.METRICS
  Win.Bind(rt)
  local pat = addConversation(world, "wow::WOW::pat", { channel = "WOW", displayName = "Pat" })
  pat.messages = {
    { id = "p1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Pat" },
  }
  Win.Show()
  Win.Select("wow::WOW::pat")
  local row = W.transcriptRows[1]
  local shortWidth = row._bubble:GetWidth()
  check(shortWidth == M.BUBBLE_MIN_INNER + 2 * M.BUBBLE_PAD_H,
    "precondition: the short line sets the floor bubble width (got " .. tostring(shortWidth) .. ")")
  local column = W.layout.threadWidth
  local fontSize = row._text.size or C.defaultFontSize
  local longText = "the quick brown fox jumps over the lazy dog again"
  local naturalWidth = #longText * fontSize * C.charWidth
  local expectedWide = Win.BubbleWidth(naturalWidth, column)
  check(expectedWide > shortWidth, "precondition: the long line measures wider than the short one")

  C.widthAwareStringWidth = true
  pat.messages = {
    { id = "p1b", direction = "in", kind = "user", text = longText, sentAt = 101, playerName = "Pat" },
  }
  Win.Refresh()
  check(W.transcriptRows[1] == row, "the pooled row is reused for the new line")
  check(row._bubble:GetWidth() == expectedWide,
    "a long line on a reused row sizes to its own text, not the previous bubble width (got "
      .. tostring(row._bubble:GetWidth()) .. " vs " .. tostring(expectedWide) .. ")")
  check(row._text:GetWidth() == expectedWide - 2 * M.BUBBLE_PAD_H,
    "the reused row's text wraps at the new bubble's inner width")

  -- Shrinking back is measured fresh too (a long row reused for a short line).
  pat.messages = {
    { id = "p2", direction = "in", kind = "user", text = "ok", sentAt = 102, playerName = "Pat" },
  }
  Win.Refresh()
  check(row._bubble:GetWidth() == M.BUBBLE_MIN_INNER + 2 * M.BUBBLE_PAD_H,
    "a short line on a reused long row shrinks back to the floor (got "
      .. tostring(row._bubble:GetWidth()) .. ")")
  C.widthAwareStringWidth = false
end

-- ── W11e: the Seen marker follows store order (F4) ──────────────────────────
-- `sentAt <= lastIncomingAt` false-positives on a send made in the same second
-- as the contact's reply, AFTER the reply was stored. Order decides: the marker
-- sits on the newest normal outgoing line stored BEFORE the last incoming line.
do
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  local sam = addConversation(world, "wow::WOW::sam", { channel = "WOW", displayName = "Sam" })
  sam.messages = {
    { id = "a1", direction = "out", kind = "user", text = "yo", sentAt = 90 },
    { id = "a2", direction = "in", kind = "user", text = "hey", sentAt = 100, playerName = "Sam" },
    { id = "a3", direction = "out", kind = "user", text = "got a sec?", sentAt = 100 },
  }
  sam.lastIncomingAt = 100
  local rows = Win.TranscriptRows(sam, {})
  check(rows[1].seenAt == 100, "the line the reply answered takes the Seen marker")
  check(rows[3].seenAt == nil,
    "a send made in the same second AFTER the reply is not marked Seen (same-second false positive)")
  check(rows[2].seenAt == nil, "an incoming line never takes the marker")
  check(Win.ReadMarkerIndex(sam) == 1, "the marker index is the answered line before the reply (order)")

  -- A same-second reply to my send still marks that send: order, not the clock.
  local kim = addConversation(world, "wow::WOW::kim", { channel = "WOW", displayName = "Kim" })
  kim.messages = {
    { id = "b1", direction = "out", kind = "user", text = "ping", sentAt = 200 },
    { id = "b2", direction = "in", kind = "user", text = "pong", sentAt = 200, playerName = "Kim" },
  }
  kim.lastIncomingAt = 200
  local kimRows = Win.TranscriptRows(kim, {})
  check(kimRows[1].seenAt == 200, "a same-second reply still marks the line it answers")

  -- Nothing answered yet, and a failed line never takes the marker.
  local lee = addConversation(world, "wow::WOW::lee", { channel = "WOW", displayName = "Lee" })
  lee.messages = {
    { id = "c1", direction = "out", kind = "user", text = "hello?", sentAt = 300, delivery = "failed" },
    { id = "c2", direction = "in", kind = "user", text = "back", sentAt = 310, playerName = "Lee" },
  }
  lee.lastIncomingAt = 310
  local leeRows = Win.TranscriptRows(lee, {})
  check(leeRows[1].seenAt == nil, "a failed line never takes the Seen marker")
  check(Win.ReadMarkerIndex(lee) == nil, "no delivered outgoing before the reply, no marker")
end

-- ── W11f: the contacts rail paints every conversation (F3) ──────────────────
do
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  for index = 1, 100 do
    local conversation = addConversation(world, "wow::WOW::c" .. index, {
      channel = "WOW", displayName = string.format("Contact%03d", index),
    })
    conversation.lastActivityAt = 5000 + index
  end
  Win.Show()
  local list = W.railList
  check(W.railRows[100] ~= nil and W.railRows[100]._key ~= nil,
    "all 100 conversations get a rail row (the 100th is painted, not cut at 64)")
  check(W.railRows[101] == nil, "no row is built past the conversation count")
  local viewHeight = W.layout.contactsListHeight
  check(list.max == 100 * Win.METRICS.ROW_PITCH - viewHeight,
    "the rail's scroll range covers all 100 rows (max " .. tostring(list.max) .. ")")
  list:SetOffset(list.max)
  check(list:GetOffset() == list.max, "the rail scrolls to the bottom")
  local lastRow = W.railRows[100]
  if lastRow ~= nil then
    local _, _, _, _, lastY = lastRow:GetPoint(1)
    local lastTop = -(tonumber(lastY) or 0)
    check(lastTop < list:GetOffset() + viewHeight and lastTop + Win.METRICS.ROW_HEIGHT > list:GetOffset(),
      "the 100th conversation is on screen at the bottom of the rail")
  else
    check(false, "the 100th conversation row exists to be scrolled to")
  end
end

-- ── W12: the floating speech-bubble button + unread badge (scope change) ────
do
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W, Store, Ingest = world.Win, world.rt, world.W, world.Store, world.W.Ingest
  Win.Bind(rt)
  local icon = W.icon
  check(type(icon) == "table", "Bind builds the floating icon")
  check(icon:GetName() == "MightiePackWhispersIcon", "the icon is named MightiePackWhispersIcon")
  check(icon:GetWidth() == Win.METRICS.ICON_SIZE and icon:GetHeight() == Win.METRICS.ICON_SIZE,
    "the icon is a 40×40 medallion (Card B)")
  check(icon:GetParent() == UIParent, "the icon lives on UIParent, not inside the window")
  local point, rel, relPoint, x, y = icon:GetPoint(1)
  check(point == "BOTTOMRIGHT" and rel == UIParent and relPoint == "BOTTOMRIGHT" and x == -24 and y == 24,
    "first launch anchors the launcher orb at bottom-right")
  check(icon.hasBackdrop == true, "the icon is a Theme fill (tokens only)")
  check(icon:GetScript("OnClick") ~= nil and icon:GetScript("OnDragStart") ~= nil
    and icon:GetScript("OnDragStop") ~= nil and icon:GetScript("OnEnter") ~= nil
    and icon:GetScript("OnLeave") ~= nil, "the icon answers click, drag and hover")
  check(type(icon:GetScript("OnUpdate")) == "function", "the icon has its own OnUpdate (badge flush)")
  check(W.iconFace ~= nil and W.iconFace:IsShown() == true, "the orb face is built")
  check(W.iconRing ~= nil and W.iconDisc ~= nil and W.iconGlyphFront ~= nil,
    "the launcher orb draws a ring, a disc face and the centered speech-bubble glyph")
  check(W.iconRing:GetTexture() == world.pkg.Theme.WhispersMediaPath("whisper-disc.tga"),
    "the ring is the shipped circular alpha mask")
  check(W.iconGlyphFront:GetTexture() == world.pkg.Theme.WhispersMediaPath("whisper-orb-speech.tga"),
    "the orb glyph is the centered monochrome speech bubble")
  check(W.iconGlyphFront:GetWidth() == Win.METRICS.ICON_GLYPH,
    "the orb glyph canvas matches ICON_GLYPH")
  check(W.iconDisc:GetWidth() == Win.METRICS.ICON_SIZE - Win.METRICS.ICON_RING * 2,
    "the face disc is inset by the 2px ring")

  -- Badge hidden at zero.
  check(W.iconBadge ~= nil and W.iconBadge:IsShown() == false, "no unread, no badge")
  check(Win.UnreadTotal() == 0, "UnreadTotal is 0 with nothing unread")

  local alice = addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  alice.unreadCount = 2
  local bob = addConversation(world, "wow::WOW::bob", { channel = "WOW", displayName = "Bob" })
  bob.unreadCount = 3
  check(Win.UnreadTotal() == 5, "UnreadTotal sums every conversation's unread count")
  Win.Refresh()
  check(W.iconBadge:IsShown() == true and W.iconBadgeText:GetText() == "5",
    "the badge shows the total unread (got " .. tostring(W.iconBadgeText:GetText()) .. ")")
  bob.unreadCount = 150
  Win.Refresh()
  check(W.iconBadgeText:GetText() == "99+", "the badge caps at 99+")

  -- Click toggles the window (the /mpw toggle).
  _G.IsShiftKeyDown = function() return false end
  icon:GetScript("OnClick")(icon, "LeftButton")
  check(rt.isWindowVisible() == true, "click toggles the window open")
  icon:GetScript("OnClick")(icon, "LeftButton")
  check(rt.isWindowVisible() == false, "a second click closes it")

  -- Shift-click marks everything read and clears the badge.
  _G.IsShiftKeyDown = function() return true end
  icon:GetScript("OnClick")(icon, "LeftButton")
  check(rt.isWindowVisible() == false, "shift-click does not toggle the window")
  check(alice.unreadCount == 0 and bob.unreadCount == 0, "shift-click marks every conversation read")
  icon:GetScript("OnUpdate")(icon, 0.016)
  check(W.iconBadge:IsShown() == false and Win.UnreadTotal() == 0, "the badge hides at zero")
  _G.IsShiftKeyDown = nil

  -- A whisper arriving with the window CLOSED lands on the badge via the
  -- icon's own flush (the window frame's OnUpdate never runs while hidden).
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("hey", "Alice", 77, "Player-1-1"))
  check(W.iconBadge:IsShown() == false,
    "the badge does not jump inside the event handler (dirty flag only)")
  icon:GetScript("OnUpdate")(icon, 0.016)
  check(W.iconBadge:IsShown() == true and W.iconBadgeText:GetText() == "1",
    "the icon's own flush paints the badge with the window closed")
  check(rt.isWindowVisible() == false, "the badge arriving does not open the window")
  Win.HideToast()

  -- Drag stop persists the anchor to MightiePackWhisperCharDB.icon.
  icon:ClearAllPoints()
  icon:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 300, -200)
  icon:GetScript("OnDragStop")(icon)
  check(world.character.icon.anchorPoint == "TOPLEFT" and world.character.icon.relativePoint == "TOPLEFT"
    and world.character.icon.x == 300 and world.character.icon.y == -200,
    "drag stop persists the icon anchor to MightiePackWhisperCharDB.icon")

  -- A saved position is restored on the next build.
  local restored = freshWorld({
    characterState = {
      icon = { anchorPoint = "BOTTOMLEFT", relativePoint = "BOTTOMLEFT", x = 12, y = 34 },
    },
  })
  restored.Win.Bind(restored.rt)
  local rp, _, rrp, rx, ry = restored.W.icon:GetPoint(1)
  check(rp == "BOTTOMLEFT" and rrp == "BOTTOMLEFT" and rx == 12 and ry == 34,
    "a saved icon position wins over the default")

  -- The tooltip carries the reference's two bindings — and, while the badge is
  -- non-zero, the unread sender above them (#10; one whisper from Alice is
  -- unread at this point).
  local tipLines, tipShown, tipOwner, tipAnchor = {}, false, nil, nil
  local realSetOwner, realSetText = GameTooltip.SetOwner, GameTooltip.SetText
  local realAddLine, realShow, realHide = GameTooltip.AddLine, GameTooltip.Show, GameTooltip.Hide
  GameTooltip.SetOwner = function(_, owner, anchor) tipOwner = owner; tipAnchor = anchor end
  GameTooltip.SetText = function(_, text) tipLines[#tipLines + 1] = text end
  GameTooltip.AddLine = function(_, text) tipLines[#tipLines + 1] = text end
  GameTooltip.Show = function() tipShown = true end
  GameTooltip.Hide = function() tipShown = false end
  icon:GetScript("OnEnter")(icon)
  check(tipOwner == icon and tipAnchor == "ANCHOR_RIGHT", "the tooltip owns the icon")
  check(tipShown == true and tipLines[1] == "Whispers", "the tooltip titles Whispers")
  check(tipLines[2] == "Alice — 1 unread",
    "#10. the tooltip lists the unread sender while the badge is non-zero (got "
      .. tostring(tipLines[2]) .. ")")
  -- Bundle B: the newest-message preview rides between the unread list
  -- and the bindings; the binding line now names CTRL-O too.
  check(tipLines[4] == "Open/close: /mpw or CTRL-O", "the tooltip states the open/close binding")
  check(tipLines[5] == "Shift-click: mark all as read", "the tooltip states the shift-click binding")
  icon:GetScript("OnLeave")(icon)
  check(tipShown == false, "leaving the icon hides the tooltip")
  GameTooltip.SetOwner, GameTooltip.SetText = realSetOwner, realSetText
  GameTooltip.AddLine, GameTooltip.Show, GameTooltip.Hide = realAddLine, realShow, realHide
end

-- ── W13: the toast preview (rides the alert gate) ───────────────────────────
do
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W, Ingest = world.Win, world.rt, world.W, world.Ingest
  Win.Bind(rt)
  check(W.toast == nil, "no toast frame is built until the first whisper")

  -- Window hidden: a whisper shows the preview beside the right-edge icon.
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("well thank you", "Alice", 11, "Player-1-1"))
  local toast = W.toast
  check(type(toast) == "table", "the first incoming whisper builds the toast")
  check(toast:GetName() == "MightiePackWhispersToast" and toast:IsShown() == true,
    "the toast is shown on an incoming whisper")
  check(W.toastName:GetText() == "Alice", "the toast names the sender")
  check(W.toastPreview:GetText() == "well thank you", "the toast previews the message")
  check(W._toastKey == "wow::WOW::alice", "the toast remembers its conversation")

  -- C1: the context prefix appears only when the thread title adds
  -- information. A group title equal to the speaker's name must not
  -- repeat it on the preview line; a distinct title still prefixes.
  local groupKey = "group::guild::sunset knights"
  world.Store.EnsureConversation(rt.store, groupKey, { family = "group", title = "Guild" })
  Win.Toast(groupKey, { kind = "user", direction = "in", playerName = "Alice", text = "hello guild", mention = true }, false)
  check(W.toastName:GetText() == "Guild: Alice" and W.toastPreview:GetText() == "hello guild",
    "C1. a distinct thread title prefixes the toast channel/sender line (got "
      .. tostring(W.toastName:GetText()) .. " / " .. tostring(W.toastPreview:GetText()) .. ")")
  world.Store.Find(rt.store, groupKey).title = "Alice"
  Win.Toast(groupKey, { kind = "user", direction = "in", playerName = "Alice", text = "hello guild", mention = true }, false)
  check(W.toastName:GetText() == "Alice" and W.toastPreview:GetText() == "hello guild",
    "C1. a thread title equal to the speaker does not repeat the name")
  Win.Toast(groupKey, { kind = "user", direction = "in", playerName = "Alice#1234", text = "hello guild", mention = true }, false)
  check(W.toastName:GetText() == "Alice" and W.toastPreview:GetText() == "hello guild",
    "C1b. a thread title equal to the sender's BattleTag base does not repeat the name")
  world.Store.Find(rt.store, groupKey).title = "alice"
  Win.Toast(groupKey, { kind = "user", direction = "in", playerName = "Alice", text = "hello guild", mention = true }, false)
  check(W.toastName:GetText() == "Alice" and W.toastPreview:GetText() == "hello guild",
    "C1b. a thread title differing only by case does not repeat the name")
  world.Store.Find(rt.store, groupKey).title = "Guild"
  local tPoint, tRel, tRelPoint, tx, ty = toast:GetPoint(1)
  check(tPoint == "BOTTOMRIGHT" and tRel == W.icon and tRelPoint == "TOPLEFT"
    and tx == -8 and ty == 8,
    "the toast anchors 8px above-left of a bottom-right launcher orb")

  -- × dismisses it.
  W.toastClose:GetScript("OnClick")(W.toastClose)
  check(toast:IsShown() == false, "the × closes the toast")
  check(W._toastKey == nil, "the dismissed toast forgets its conversation")

  -- Click opens the conversation in the window.
  world.clock.now = 5100
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("second", "Bob", 12, "Player-1-2"))
  check(W.toast:IsShown() == true and W._toastKey == "wow::WOW::bob", "a new whisper replaces the toast")
  toast:GetScript("OnClick")(toast)
  check(rt.isWindowVisible() == true and world.character.activeConversationKey == "wow::WOW::bob",
    "clicking the toast opens its conversation")
  check(W.toast:IsShown() == false, "opening from the toast dismisses it")

  -- While the conversation is open in the window: no toast at all.
  world.clock.now = 5300
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("while open", "Bob", 13, "Player-1-2"))
  check(W.toast:IsShown() == false, "no toast while that conversation is open in the window")

  -- The 2s per-conversation throttle is the alert's own.
  Win.Hide()
  world.clock.now = 5400
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("one", "Carol", 14, "Player-1-3"))
  check(W.toast:IsShown() == true and W._toastKey == "wow::WOW::carol",
    "a closed-chat whisper toasts")
  Win.HideToast()
  world.clock.now = 5401
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("two", "Carol", 15, "Player-1-3"))
  check(W.toast:IsShown() == false, "a second whisper inside the 2s window does not toast again")
  world.clock.now = 7402
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("three", "Carol", 16, "Player-1-3"))
  check(W.toast:IsShown() == true, "past 2s the next whisper toasts again")

  -- Never in combat lockdown.
  Win.HideToast()
  _G.InCombatLockdown = function() return true end
  world.clock.now = 9400
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("in combat", "Dave", 17, "Player-1-4"))
  check(W.toast:IsShown() == false, "no toast in combat lockdown")
  _G.InCombatLockdown = function() return false end

  -- A8 unchanged: with hiding on, the alert's own sound still plays.
  local sounds = 0
  _G.PlaySound = function() sounds = sounds + 1 end
  world.account.settings.hideFromDefaultChat = true
  world.account.settings.playSoundOnWhisper = nil
  world.clock.now = 11400
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("tick tock", "Eve", 18, "Player-1-5"))
  check(sounds == 1 and W.toast:IsShown() == true,
    "A8: the alert sound still plays with hiding on, and the toast still shows")
  _G.PlaySound = nil

  -- Lifetime: 5s with a fade over the last 0.6s (P8-01 literal pins).
  check(Win.UpdateToast(1) == 4, "the toast counts down by elapsed from 5s")
  check(W.toast:GetAlpha() == 1, "no fade until the tail")
  local beforeFade = Win.UpdateToast(3.3)
  check(beforeFade > 0.6 and math.abs(beforeFade - 0.7) < 0.001,
    "at 0.7s remaining the toast has not entered the 0.6s fade tail")
  check(W.toast:GetAlpha() == 1, "alpha stays 1 just before the 0.6s fade tail")
  local remaining = Win.UpdateToast(0.5)
  check(remaining > 0 and math.abs(remaining - 0.2) < 0.001 and remaining < 0.6,
    "the toast fades over its last 0.6s")
  check(W.toast:GetAlpha() < 1 and W.toast:GetAlpha() > 0, "the fade dims the frame")
  check(Win.UpdateToast(1) == 0 and W.toast:IsShown() == false, "the toast hides when its time is up")

  check(Win.ToastPreviewText(string.rep("a", 200)) == string.rep("a", 90) .. "...",
    "a long preview is cut with an ellipsis")
  check(Win.ToastPreviewText("  two\nlines  ") == "two lines", "newlines fold into one preview line")
  check(Win.Toast("wow::WOW::eve", { kind = "system", direction = "in", text = "x" }, false) == false,
    "a system line never toasts")
  check(Win.Toast("wow::WOW::eve", { kind = "user", direction = "in", text = "x" }, true) == false,
    "isActive=true never toasts")

  -- B5-40: empty/non-string rawName candidates fall through cleanly, and a
  -- non-string or empty Win.DisplayName result never throws in string.lower.
  local fallKey = "group::guild::toast-fallback"
  world.Store.EnsureConversation(rt.store, fallKey, {
    family = "group",
    title = "Guild",
    displayName = "",
    contactDisplayName = "Fallback Contact",
    battleTag = "Fallback#1234",
  })
  check(Win.Toast(fallKey, { kind = "user", direction = "in", playerName = "", text = "hi", mention = true }, false) == true
    and W.toastName:GetText() == "Guild: Fallback Contact",
    "B5-40: empty playerName and displayName fall through to contactDisplayName (got "
      .. tostring(W.toastName:GetText()) .. ")")
  local fallConv = world.Store.Find(rt.store, fallKey)
  fallConv.contactDisplayName = ""
  check(Win.Toast(fallKey, { kind = "user", direction = "in", text = "hi", mention = true }, false) == true
    and W.toastName:GetText() == "Guild: Fallback",
    "B5-40: empty contactDisplayName falls through to battleTag (got " .. tostring(W.toastName:GetText()) .. ")")
  fallConv.battleTag = ""
  check(Win.Toast(fallKey, { kind = "user", direction = "in", text = "hi", mention = true }, false) == true
    and W.toastName:GetText() == "Guild: Whisper",
    "B5-40: all empty candidates fall back to Whisper (got " .. tostring(W.toastName:GetText()) .. ")")
  local savedDisplayName = Win.DisplayName
  Win.DisplayName = function() return nil end
  local okNilName = pcall(Win.Toast, fallKey, { kind = "user", direction = "in", playerName = "Alice", text = "hi", mention = true }, false)
  check(okNilName == true and W.toastName:GetText() == "Guild: Alice",
    "B5-40: nil Win.DisplayName return falls back to rawName without throwing (got "
      .. tostring(W.toastName:GetText()) .. ")")
  Win.DisplayName = function() return "" end
  local okEmptyName = pcall(Win.Toast, fallKey, { kind = "user", direction = "in", playerName = "Alice", text = "hi", mention = true }, false)
  check(okEmptyName == true and W.toastName:GetText() == "Guild: Alice",
    "B5-40: empty Win.DisplayName return falls back to rawName without throwing (got "
      .. tostring(W.toastName:GetText()) .. ")")
  Win.DisplayName = savedDisplayName
end

-- ── W13b: the icon toggle retires the toast of the conversation it opens (F5) ─
do
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W, Ingest = world.Win, world.rt, world.W, world.Ingest
  Win.Bind(rt)
  local alice = addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  alice.lastActivityAt = 100
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("hey there", "Alice", 31, "Player-2-1"))
  check(W.toast ~= nil and W.toast:IsShown() == true and W._toastKey == "wow::WOW::alice",
    "precondition: the whisper raised a toast for its conversation")
  check(rt.isWindowVisible() == false, "precondition: the window is closed")
  world.character.activeConversationKey = nil
  -- Click the floating icon: the window opens on the toast's conversation.
  _G.IsShiftKeyDown = function() return false end
  W.icon:GetScript("OnClick")(W.icon, "LeftButton")
  _G.IsShiftKeyDown = nil
  check(rt.isWindowVisible() == true and world.character.activeConversationKey == "wow::WOW::alice",
    "the icon toggle opens the window on the toast's conversation")
  check(W.toast:IsShown() == false and W._toastKey == nil,
    "opening the conversation retires the toast (not only Win.Select does)")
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
  check(rt.isWindowVisible() == true, "/mpw opens the window once Enable bound it (toggle)")
  W.Slash("")
  check(rt.isWindowVisible() == false, "/mpw closes it again")
  check(SlashCmdList.MPW ~= nil, "/mpw is registered")
  check(SlashCmdList.WM == nil and SLASH_WM1 == nil, "/wm is no longer registered by the pack")
  _G.MightiePackWhisperDB = nil
  _G.MightiePackWhisperCharDB = nil
  _G.C_AddOns = nil
end

-- ── W15: the Search box filters the rail — the REAL handler path ────────────
-- Live-client defect 1 (card t_d9f5b030): the box's OnTextChanged called
-- Win.SetSearch, which did not exist, so every keystroke raised "attempt to
-- call a nil value" (Window.lua:1062) on the installed client while this
-- suite stayed green — the handler was never fired against the real Win
-- table. These checks drive the box the way the client does: the harness's
-- EditBox:SetText fires the box's own OnTextChanged script.
do
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  local function convo(key, displayName, activity, extra)
    local conversation = addConversation(world, key, { channel = "WOW", displayName = displayName })
    conversation.lastActivityAt = activity
    for field, value in pairs(extra or {}) do
      conversation[field] = value
    end
    return conversation
  end
  local alice = convo("wow::WOW::alice", "Alice", 400)
  alice.unreadCount = 2
  convo("wow::WOW::bob", "Bob", 300)
  convo("bnet::BN::alina#1234", "Alina#1234", 200, { channel = "BN", battleTag = "Alina#1234" })
  convo("wow::WOW::carol", "Carol", 100)

  Win.Show()
  local box = W.searchBox
  check(type(box) == "table", "W15. the contacts pane carries the Search box")
  check(type(Win.SetSearch) == "function",
    "W15. Win.SetSearch exists (the box's OnTextChanged handler calls it)")
  check(type(box:GetScript("OnTextChanged")) == "function",
    "W15. the box's OnTextChanged handler is wired")

  -- Fire the box the way the client does, reporting the error instead of
  -- aborting the spec (on 2935c5e every typing step raises).
  local function setBox(text)
    local ok, err = pcall(function() box["SetText"](box, text) end)
    check(ok, "W15. the box accepted '" .. tostring(text) .. "' without error — " .. tostring(err))
    return ok
  end
  local function searchQuery()
    if type(Win.SearchQuery) ~= "function" then return "<missing>" end
    return Win["SearchQuery"](Win)
  end
  check(searchQuery() == "", "W15. the rail starts unfiltered")

  local function visibleKeys()
    local keys = {}
    for _, row in ipairs(W.railRows) do
      if type(row) == "table" and row._key ~= nil and row:IsShown() == true then
        keys[#keys + 1] = row._key
      end
    end
    return table.concat(keys, ",")
  end
  check(visibleKeys() == "wow::WOW::alice,wow::WOW::bob,bnet::BN::alina#1234,wow::WOW::carol",
    "W15. precondition: the full rail paints in rail order — got " .. visibleKeys())

  -- Typing. The handler runs on the real Win table (the 2935c5e crash).
  check(setBox("al"), "W15. typing in the Search box does not error")
  check(searchQuery() == "al",
    "W15. the query is kept on the window state (got " .. tostring(searchQuery()) .. ")")
  check(visibleKeys() == "wow::WOW::alice,bnet::BN::alina#1234",
    "W15. typing filters the rail to the matches, keeping rail order — got " .. visibleKeys())
  check(W.railRows[1]._badge:IsShown() == true and W.railRows[1]._badgeText:GetText() == "2",
    "W15. a filtered row keeps its unread badge")
  check(type(W.railRows[3]) == "table" and W.railRows[3]:IsShown() == false,
    "W15. the surplus pooled row is hidden, not destroyed")

  -- Case-insensitive substring.
  setBox("AL")
  check(visibleKeys() == "wow::WOW::alice,bnet::BN::alina#1234",
    "W15. the match is case-insensitive — got " .. visibleKeys())

  -- The BattleTag finds a contact whose rail row hides the #number.
  setBox("1234")
  check(visibleKeys() == "bnet::BN::alina#1234",
    "W15. a BattleTag number matches the contact whose row shows the short name — got " .. visibleKeys())

  -- Empty query restores the full rail.
  setBox("")
  check(searchQuery() == "", "W15. an empty query clears the filter")
  check(visibleKeys() == "wow::WOW::alice,wow::WOW::bob,bnet::BN::alina#1234,wow::WOW::carol",
    "W15. clearing the query restores every row in rail order — got " .. visibleKeys())

  -- Whitespace-only is the empty query.
  setBox("   ")
  check(searchQuery() == "", "W15. a whitespace-only query is the empty query")
  check(visibleKeys() == "wow::WOW::alice,wow::WOW::bob,bnet::BN::alina#1234,wow::WOW::carol",
    "W15. whitespace-only restores the full rail — got " .. visibleKeys())

  -- A query that matches nothing paints an empty rail without error.
  setBox("zzz")
  check(visibleKeys() == "", "W15. a query that matches nothing hides every row")
  setBox("")

  -- Selection and title survive a filter that hides the open conversation.
  W.railRows[1]:GetScript("OnClick")(W.railRows[1])
  check(world.character.activeConversationKey == "wow::WOW::alice",
    "W15. precondition: Alice is the open conversation")
  setBox("bob")
  check(visibleKeys() == "wow::WOW::bob", "W15. the filter narrows the rail to Bob")
  check(world.character.activeConversationKey == "wow::WOW::alice",
    "W15. filtering does not clear the open conversation")
  check(W.title:GetText() == "Alice",
    "W15. the title keeps the open contact while the rail is filtered (got "
      .. tostring(W.title:GetText()) .. ")")
  setBox("")

  -- Esc in the box empties box + query (T.EditBox's OnEscapePressed path).
  setBox("carol")
  check(visibleKeys() == "wow::WOW::carol", "W15. precondition: Carol's query narrows the rail")
  local escape = box:GetScript("OnEscapePressed")
  check(type(escape) == "function", "W15. the box carries the kit's OnEscapePressed script")
  if type(escape) == "function" then
    local okEsc, escErr = pcall(escape, box)
    check(okEsc, "W15. Esc in the box does not error — " .. tostring(escErr))
  end
  check(box:GetText() == "", "W15. Esc empties the box text")
  check(searchQuery() == "", "W15. Esc empties the query")
  check(visibleKeys() == "wow::WOW::alice,wow::WOW::bob,bnet::BN::alina#1234,wow::WOW::carol",
    "W15. Esc restores the full rail — got " .. visibleKeys())
  check(W._searchBusy == false, "W15. the busy flag is released after the programmatic re-set")

  -- The flag itself: while it is held the handler is inert, so a programmatic
  -- SetText cannot re-enter SetSearch.
  setBox("al")
  W._searchBusy = true
  box["SetText"](box, "zzz")
  check(searchQuery() == "al",
    "W15. W._searchBusy stops a programmatic SetText re-entering the handler")
  W._searchBusy = false
  setBox("")
end

-- ── W15b: a filtered rail loses no rows — the 100-row pool round-trip ───────
do
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  for index = 1, 100 do
    local conversation = addConversation(world, "wow::WOW::c" .. index, {
      channel = "WOW", displayName = string.format("Contact%03d", index),
    })
    conversation.lastActivityAt = 5000 + index
  end
  Win.Show()
  local box = W.searchBox
  local function setBox(text)
    local ok, err = pcall(function() box["SetText"](box, text) end)
    check(ok, "W15b. the box accepted '" .. tostring(text) .. "' without error — " .. tostring(err))
    return ok
  end
  local function visibleCount()
    local n = 0
    for _, row in ipairs(W.railRows) do
      if type(row) == "table" and row._key ~= nil and row:IsShown() == true then
        n = n + 1
      end
    end
    return n
  end
  check(visibleCount() == 100, "W15b. precondition: all 100 conversations paint")
  setBox("Contact01")
  check(visibleCount() == 10,
    "W15b. the query filters the 100-row rail to its 10 matches (got " .. visibleCount() .. ")")
  setBox("")
  check(visibleCount() == 100,
    "W15b. clearing the query brings all 100 rows back (got " .. visibleCount() .. ")")
  local list = W.railList
  local viewHeight = W.layout.contactsListHeight
  check(list.max == 100 * Win.METRICS.ROW_PITCH - viewHeight,
    "W15b. the rail's scroll range is back to all 100 rows after the round-trip (max "
      .. tostring(list.max) .. ")")
  check(W.railRows[100]:IsShown() == true and W.railRows[100]._key == "wow::WOW::c1",
    "W15b. the 100th pooled row (the oldest conversation — the rail sorts newest first) is painted, keyed and shown again after the filter clears (got "
      .. tostring(W.railRows[100]._key) .. ")")
end

-- ── W16: every colour token the Whispers module hands the theme resolves ────
-- Live-client defect 2 (card t_d9f5b030), pinned as the whole class: a pack
-- token name that does not exist falls through T.R → T.Dim (no brand colour
-- of that name) → T.fallback.white, so the surface paints SOLID WHITE on the
-- live client while the mock suite stays green — every mock Fill/Panel is a
-- stub that records the token name, never the colour it becomes. `panelDeep`
-- is a T.craft entry, not a T.pack token, so T.R("panelDeep") was white.
--
-- Scans the shipped Whispers files (the TOC's own list — no hand-kept list to
-- go stale) for every LITERAL colour token passed to T.Fill / T.FillBackdrop
-- (the colour argument), T.Panel (its bg), any opts.edge, and the other
-- colour-taking primitives (T.Text's colour, T.R, T.Rule, T.Swatch), then
-- asserts each one names a declared colour and T.R resolves it to something
-- other than the white fallback. RED on 2935c5e for `panelDeep` at all four
-- call sites (Window.lua:1043, 1097, 1141, 2423).
do
  local T = freshWorld().pkg.Theme
  local tocText = readFile(root .. "/MightiePack/MightiePack.toc") or ""
  local files = {}
  for line in tocText:gmatch("[^\r\n]+") do
    local rel = line:match("^%s*(.-)%s*$")
    if rel:match("^Modules/Whispers/.*%.lua$") then
      files[#files + 1] = rel
    end
  end
  check(#files >= 12,
    "W16. the scan read the Whispers file list from the TOC (got " .. tostring(#files) .. ")")

  local function trim(s) return (s:match("^%s*(.-)%s*$")) end
  local function splitArgs(text)
    local args, depth, cur, i, n = {}, 0, {}, 1, #text
    local inStr, q = false, nil
    while i <= n do
      local ch = text:sub(i, i)
      if inStr then
        cur[#cur + 1] = ch
        if ch == q then inStr = false end
      elseif ch == '"' or ch == "'" then
        inStr, q = true, ch
        cur[#cur + 1] = ch
      elseif ch == "(" or ch == "{" or ch == "[" then
        depth = depth + 1
        cur[#cur + 1] = ch
      elseif ch == ")" or ch == "}" or ch == "]" then
        depth = depth - 1
        cur[#cur + 1] = ch
      elseif ch == "," and depth == 0 then
        args[#args + 1] = table.concat(cur)
        cur = {}
      else
        cur[#cur + 1] = ch
      end
      i = i + 1
    end
    args[#args + 1] = table.concat(cur)
    return args
  end

  local tokens, order, sites = {}, {}, 0
  local function add(fn, tok, rel, lineNo)
    if type(tok) ~= "string" or tok == "" then return end
    local key = fn .. "|" .. tok
    if not tokens[key] then
      tokens[key] = { fn = fn, tok = tok, where = {} }
      order[#order + 1] = key
    end
    sites = sites + 1
    tokens[key].where[#tokens[key].where + 1] = rel .. ":" .. lineNo
  end
  local function literalArg(arg)
    if type(arg) ~= "string" then return nil end
    local text = trim(arg)
    return text:match('^"(.-)"$')
  end

  -- Card B: `dress` is the module's alpha-aware backdrop (Window.lua): its
  -- signature is T.FillBackdrop's (colour token, then opts with `edge`), so
  -- the same scan reads every bubble / toast / bar it paints.
  local CALLS = { "T.Fill", "T.FillBackdrop", "dress", "T.Panel", "T.Text", "T.R", "T.Rule", "T.Swatch" }
  for _, rel in ipairs(files) do
    local raw = readFile(root .. "/MightiePack/" .. rel) or ""
    -- Comment-only lines are dropped (the newlines stay, so a call site's line
    -- number is unchanged): a token named in prose is not a call site.
    local src = raw:gsub("(\n[ \t]*%-%-[^\n]*)", "\n")
    for _, fn in ipairs(CALLS) do
      local init = 1
      while true do
        local s = src:find(fn .. "(", init, true)
        if not s then break end
        local before = src:sub(math.max(1, s - 12), s - 1)
        if before:match("function%s*$") then
          init = s + 1
        else
          -- the call's own argument text: walk to the matching close paren,
          -- stepping over string literals so a ")" inside one cannot end it.
          local depth, i, inStr, q = 0, s + #fn, false, nil
          while i <= #src do
            local ch = src:sub(i, i)
            if inStr then
              if ch == q then inStr = false end
            elseif ch == '"' or ch == "'" then
              inStr, q = true, ch
            elseif ch == "(" then
              depth = depth + 1
            elseif ch == ")" then
              depth = depth - 1
              if depth == 0 then break end
            end
            i = i + 1
          end
          local args = splitArgs(src:sub(s + #fn + 1, i - 1))
          local _, nl = src:sub(1, s):gsub("\n", "\n")
          local lineNo = nl + 1
          if fn == "T.Fill" or fn == "T.FillBackdrop" or fn == "dress" then
            add(fn, literalArg(args[2]), rel, lineNo)
          elseif fn == "T.Panel" then
            for _, a in ipairs(args) do add(fn, a:match('bg%s*=%s*"(.-)"'), rel, lineNo) end
          elseif fn == "T.Text" then
            add(fn, literalArg(args[3]), rel, lineNo)
          elseif fn == "T.R" then
            add(fn, literalArg(args[1]), rel, lineNo)
          else
            add(fn, literalArg(args[2]), rel, lineNo)
          end
          for _, a in ipairs(args) do
            add(fn, a:match('edge%s*=%s*"(.-)"'), rel, lineNo)
          end
          init = i + 1
        end
      end
    end
  end

  local brand = type(T.Brand) == "function" and T.Brand() or nil
  for _, key in ipairs(order) do
    local entry = tokens[key]
    local declared = (type(T.pack[entry.tok]) == "table")
      or (type(brand) == "table" and brand[entry.tok] ~= nil)
      or (type(T.fallback) == "table" and T.fallback[entry.tok] ~= nil)
    local r, g, b = T.R(entry.tok)
    local white = (r == 1 and g == 1 and b == 1)
    local where = table.concat(entry.where, ", ")
    check(declared, "W16. " .. entry.fn .. '("' .. entry.tok
      .. '") names a declared colour token (' .. where .. ")")
    check(not white, "W16. " .. entry.fn .. '("' .. entry.tok
      .. '") resolves to a real colour, not the white fallback (' .. where .. ")")
  end
  check(sites >= 15,
    "W16. the scan judged real colour call sites (non-vacuity, got " .. tostring(sites) .. ")")

  -- The defect itself, named: the deep sheet of the transcript pane, the
  -- search strip, the new-target strip and the icon's face.
  local pr, pg, pb = T.R("panelDeep")
  local cr, cg, cb = T.Craft("panelDeep")
  check(pr == cr and pg == cg and pb == cb and not (pr == 1 and pg == 1 and pb == 1),
    "W16. T.R('panelDeep') is the craft deep sheet, not white (got "
      .. tostring(pr) .. ", " .. tostring(pg) .. ", " .. tostring(pb) .. ")")
end

-- ── W17: the polish palette is tokens, and every face token resolves ────────
-- Bruce's amendment 1: the restyled messenger names no colour of its own. The
-- chrome's face tables (`{ bg = …, edge = …, label = … }`) are read straight
-- out of Window.lua and each token is resolved through T.R — a token that does
-- not exist paints WHITE in the live client while a mock suite stays green.
do
  local world = freshWorld()
  local T = world.pkg.Theme
  local source = readFile(root .. "/MightiePack/Modules/Whispers/Window.lua") or ""
  local seen, counted = {}, 0
  -- A menu entry is a line carrying BOTH `value =` and `label =` (its
  -- label is display text, not a face token); every other line — a face
  -- table or a `value` local — stays under the guard.
  local function isMenuEntry(line)
    return line:find("value%s*=", 1) ~= nil and line:find("label%s*=", 1) ~= nil
  end
  for line in source:gmatch("[^\r\n]+") do
    if not isMenuEntry(line) then
      for tok in line:gmatch('bg%s*=%s*"([%w_]+)"') do seen[tok] = true end
      for tok in line:gmatch('edge%s*=%s*"([%w_]+)"') do seen[tok] = true end
      for tok in line:gmatch('label%s*=%s*"([%w_]+)"') do seen[tok] = true end
    end
  end
  for tok in pairs(seen) do
    counted = counted + 1
    local r, g, b = T.R(tok)
    check(not (r == 1 and g == 1 and b == 1),
      "W17. the face token '" .. tok .. "' resolves to a real colour, not the white fallback")
  end
  check(counted >= 8, "W17. the scan judged the face tokens (got " .. tostring(counted) .. ")")
  -- A1: the faces now name the pack's own tokens (windowBg, cardBg, tabHover,
  -- tabUnder, goldDim, hearthCream, text, dangerMuted, cardLine) alongside the
  -- Whispers tonal set; the retired sendIdle/rowHover/rowSelected washes are
  -- no longer face colours (rowHover / rowSelected retired from the rail row;
  -- sendIdle stays a T.pack token but the Send face is the pack's now).
  for _, tok in ipairs({ "bgCanvas", "bgSidebar", "bgHeader", "bgBubbleIn", "bgBubbleOut",
    "bgInput", "bgToast", "borderFrame", "borderSubtle", "borderFocus",
    "borderBubbleOut", "goldActive", "goldEyebrow", "whisperTextPrimary",
    "whisperTextSecondary", "whisperTextMuted", "statusOnline", "statusSeen",
    "rowSelectedGrad", "orbBg", "whisperRose", "dangerMuted", "cardBgHover",
    "hearthCream", "tabHover" }) do
    check(source:find('"' .. tok .. '"', 1, true) ~= nil,
      "W17. Window.lua names the T.pack token '" .. tok .. "'")
  end
end

-- ── W18: burst grouping — the renderer change Card B makes ──────────────────
-- Consecutive same-sender bubbles group: the name/time line paints on a
-- burst's first bubble only (4px above it), the gap inside a group is 4px
-- against 12px between groups, outgoing meta is Time + "You" right-aligned,
-- and the Seen read line sits 4px UNDER the bubble it marks in 11px
-- statusGreen.
do
  _G.RAID_CLASS_COLORS = { MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  local T = world.pkg.Theme
  local M = Win.METRICS
  Win.Bind(rt)
  local alice = addConversation(world, "wow::WOW::alice", {
    channel = "WOW", displayName = "Alice", classTag = "MAGE",
  })
  alice.lastIncomingAt = 3600
  alice.messages = {
    { id = "b1", direction = "in", kind = "user", text = "one", sentAt = 100, playerName = "Alice" },
    { id = "b2", direction = "in", kind = "user", text = "two", sentAt = 110, playerName = "Alice" },
    { id = "b3", direction = "in", kind = "user", text = "three", sentAt = 120, playerName = "Alice" },
    { id = "b4", direction = "out", kind = "user", text = "reply", sentAt = 200 },
    { id = "b5", direction = "out", kind = "user", text = "again", sentAt = 210 },
    { id = "b6", direction = "in", kind = "system", text = "Alice is offline.", sentAt = 300 },
    { id = "b7", direction = "in", kind = "user", text = "back", sentAt = 400, playerName = "Alice" },
    { id = "b8", direction = "in", kind = "user", text = "and again", sentAt = 410, playerName = "Alice" },
  }
  local descriptors = Win.TranscriptRows(alice, {})
  check(#descriptors == 8, "W18. one descriptor per stored message")
  local wantStart = { true, false, false, true, false, true, true, false }
  for index, want in ipairs(wantStart) do
    check(descriptors[index].groupStart == want,
      "W18. descriptor " .. index .. " opens a burst: " .. tostring(want))
  end

  Win.Show()
  Win.Select("wow::WOW::alice")
  local pool = W.transcriptRows
  check(pool[1]._sender:IsShown() == true and pool[1]._sender:GetText() == "Alice"
    and pool[1]._time:GetText() == "12:01 AM",
    "W18. a burst's first incoming bubble carries Name + Time")
  check(pool[2]._sender:IsShown() == false and pool[2]._time:IsShown() == false
    and pool[3]._sender:IsShown() == false,
    "W18. grouped incoming bubbles carry no name/time line")
  local indent = M.TRANSCRIPT_PAD + M.BUBBLE_CLUSTER_INDENT
  check(pool[4]._sender:IsShown() == true and pool[4]._sender:GetText() == " \194\183 You"
    and pool[4]._time:GetText() == "1:00 AM",
    "W18. an outgoing burst opens with Seen <time> · You")
  check(pool[5]._sender:IsShown() == false and pool[5]._time:IsShown() == false,
    "W18. the second outgoing bubble of the burst is grouped")
  check(pool[6]._sender:IsShown() == false and pool[6]._system:IsShown() == true,
    "W18. a system line breaks the burst and paints its own centred line")
  check(pool[7]._sender:IsShown() == true and pool[8]._sender:IsShown() == false,
    "W18. the burst after a system line opens with its meta line again")
  local sPoint, _, sRel, sX = pool[4]._sender:GetPoint(1)
  check(sPoint == "TOPRIGHT" and sRel == "TOPRIGHT" and sX == -indent,
    "W18. outgoing ' · You' is right-aligned past the 24x24 avatar")
  local tPoint, _, tRel, tX = pool[4]._time:GetPoint(1)
  check(tPoint == "TOPRIGHT" and tRel == "TOPLEFT" and tX == 0,
    "W18. the outgoing time sits directly left of ' · You'")

  local function rowTop(row)
    local _, _, _, _, y = row:GetPoint(1)
    return -(tonumber(y) or 0)
  end
  local function gapAfter(index)
    return rowTop(pool[index + 1]) - (rowTop(pool[index]) + pool[index]:GetHeight())
  end
  check(gapAfter(1) == M.BUBBLE_GAP_IN_GROUP,
    "W18. 4px between bubbles of one burst (got " .. tostring(gapAfter(1)) .. ")")
  check(gapAfter(3) == M.BUBBLE_GAP,
    "W18. 16px where the sender switches (got " .. tostring(gapAfter(3)) .. ")")
  check(gapAfter(5) == M.BUBBLE_GAP, "W18. 16px across a system line")
  check(gapAfter(7) == M.BUBBLE_GAP_IN_GROUP, "W18. 4px once the burst resumes")
  local metaHeight = math.max(M.META_HEIGHT, math.ceil(pool[1]._sender:GetStringHeight()))
  local _, _, _, _, bubbleY = pool[1]._bubble:GetPoint(1)
  check(-bubbleY == metaHeight + M.META_GAP,
    "W18. the meta line sits META_GAP above its bubble (got " .. tostring(-bubbleY) .. ")")

  -- The Seen label rides above the FIRST bubble of the outgoing cluster in muted sage statusSeen.
  local clusterHead = pool[4]
  check(clusterHead._seen:IsShown() == true and clusterHead._seen:GetText() == "Seen ",
    "W18. Seen rides above the first bubble of the outgoing cluster (got " .. tostring(clusterHead._seen:GetText()) .. ")")
  check(pool[5]._seen:IsShown() == false and pool[1]._seen:IsShown() == false,
    "W18. only the outgoing cluster header carries the Seen label")
  local seenPoint, seenRelFrame, seenRel, seenX, seenY = clusterHead._seen:GetPoint(1)
  check(seenPoint == "TOPRIGHT" and seenRelFrame == clusterHead._time and seenRel == "TOPLEFT"
    and seenX == 0 and seenY == 0,
    "W18. the Seen label sits directly left of the outgoing timestamp above the cluster")
  check(clusterHead._seen.size == M.LABEL_SIZE,
    "W18. the Seen line is 11px (got " .. tostring(clusterHead._seen.size) .. ")")
  local gr, gg, gb = T.R("statusSeen")
  check(clusterHead._seen.color ~= nil and math.abs(clusterHead._seen.color[1] - gr) < 0.002
    and math.abs(clusterHead._seen.color[2] - gg) < 0.002
    and math.abs(clusterHead._seen.color[3] - gb) < 0.002,
    "W18. the Seen label is muted sage statusSeen")

  -- Rounded 9-slice bubbles (6px corners): neutral bgBubbleIn + borderSubtle, bgBubbleOut + borderBubbleOut.
  check(pool[1]._text.size == M.BODY_SIZE, "W18. bubble body type is 12px")
  local pr, _, pb = T.R("whisperTextPrimary")
  check(math.abs(pool[1]._text.color[1] - pr) < 0.002
    and math.abs(pool[1]._text.color[3] - pb) < 0.002, "W18. bubble body is whisperTextPrimary")
  local inR, inG, inB = T.R("bgBubbleIn")
  local outR, outG, outB = T.R("bgBubbleOut")
  check(type(pool[1]._bubble._roundedSurface) == "table"
    and pool[1]._bubble._roundedSurface.corner == 6
    and math.abs(pool[1]._bubble._roundedSurface.fillColor[1] - inR) < 0.002
    and math.abs(pool[1]._bubble._roundedSurface.fillColor[2] - inG) < 0.002
    and math.abs(pool[1]._bubble._roundedSurface.fillColor[3] - inB) < 0.002,
    "W18. incoming bubble uses neutral bgBubbleIn 9-slice fill (no class tint)")
  check(type(pool[4]._bubble._roundedSurface) == "table"
    and pool[4]._bubble._roundedSurface.corner == 6
    and math.abs(pool[4]._bubble._roundedSurface.fillColor[1] - outR) < 0.002
    and math.abs(pool[4]._bubble._roundedSurface.fillColor[2] - outG) < 0.002
    and math.abs(pool[4]._bubble._roundedSurface.fillColor[3] - outB) < 0.002,
    "W18. outgoing bubble uses rich whisperRose bgBubbleOut 9-slice fill")
  check(pool[1]._sender.size == M.LABEL_SIZE and pool[1]._time.size == M.LABEL_SIZE,
    "W18. the meta line is 11px")
  _G.RAID_CLASS_COLORS = nil
end

-- ── W19: Send states + the composer placeholder (Card B) ────────────────────
-- Empty: #181615 (sendIdle) and a muted label. Ready: bubbleOut +
-- whisperRose @0.65. Ready + hover: a whisperRose @0.30 wash. Send is exactly
-- the EditBox height (32) and 56 wide.
do
  local world = freshWorld()
  local Win, rt, W = world.Win, world.rt, world.W
  local T = world.pkg.Theme
  local M = Win.METRICS
  local function near(a, b)
    return a ~= nil and math.abs(a - b) < 0.002
  end
  _G.SendChatMessage = function(text, chatType, lang, target)
    world.sent[#world.sent + 1] = { text = text, chatType = chatType, target = target }
  end
  Win.Bind(rt)
  addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  Win.Show()
  Win.Select("wow::WOW::alice")
  local send, composer = W.sendBtn, W.composer
  check(send:GetHeight() == M.COMPOSER_ICON_SIZE and send:GetWidth() == M.COMPOSER_ICON_SIZE,
    "W19. Send is an inline 18x18 icon inside the composer")
  check(send._active == false, "W19. Send is idle while the box is empty")
  local geR = T.R("goldEyebrow")
  local gaR = T.R("goldActive")
  local hcR = T.R("hearthCream")
  check(near(send._glyph.vertexColor[1], geR),
    "W19. the empty Send arrow is goldEyebrow")
  check(W.composerPlaceholder:IsShown() == true
    and W.composerPlaceholder:GetText() == "Enter to send...",
    "W19. an empty box shows 'Enter to send...'")
  check(W.composerPlaceholder.size == M.LABEL_SIZE, "W19. the placeholder is 11px")

  composer:SetText("hello")
  check(send._active == true, "W19. typing readies Send")
  check(near(send._glyph.vertexColor[1], gaR),
    "W19. a ready Send arrow is goldActive")
  check(W.composerPlaceholder:IsShown() == false, "W19. typing hides the placeholder")
  send:GetScript("OnEnter")(send)
  check(near(send._glyph.vertexColor[1], hcR),
    "W19. hovering Send brightens its glyph to hearthCream")
  send:GetScript("OnLeave")(send)
  check(near(send._glyph.vertexColor[1], gaR), "W19. leaving returns a ready Send to goldActive")

  composer:SetText("   ")
  check(send._active == false, "W19. whitespace-only text leaves Send idle")
  composer:SetText("hello")
  composer:GetScript("OnEnterPressed")(composer)
  check(#world.sent == 1, "precondition: Enter sent the line")
  check(W.composerPlaceholder:IsShown() == true, "W19. after a send the placeholder is back")
  check(send._active == false and near(send._glyph.vertexColor[1], geR),
    "W19. after a send Send is idle again")
  _G.SendChatMessage = nil
end

-- ── W20: rail rows — 48px, one left x, the four state paints ───────────────
do
  _G.RAID_CLASS_COLORS = { MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
  local world = freshWorld({ clock = { now = 1060 } })
  local Win, rt, W = world.Win, world.rt, world.W
  local T = world.pkg.Theme
  local M = Win.METRICS
  Win.Bind(rt)
  local alice = addConversation(world, "wow::WOW::alice", {
    channel = "WOW", displayName = "Alice", classTag = "MAGE",
  })
  alice.lastPreview = "hello there"
  alice.lastActivityAt = 1000
  alice.unreadCount = 3
  local bob = addConversation(world, "wow::WOW::bob", { channel = "WOW", displayName = "Bob" })
  bob.lastActivityAt = 500
  Win.Show()
  local rows = W.railRows
  local function near(a, b)
    return a ~= nil and math.abs(a - b) < 0.002
  end
  local function rowFor(key)
    for _, row in ipairs(rows) do
      if type(row) == "table" and row._key == key then return row end
    end
    return nil
  end
  local aliceRow, bobRow = rowFor("wow::WOW::alice"), rowFor("wow::WOW::bob")
  check(aliceRow ~= nil and bobRow ~= nil, "W20. both conversations have a rail row")
  check(aliceRow == rows[1], "precondition: the more recent conversation sorts first")
  for _, row in ipairs({ aliceRow, bobRow }) do
    check(row:GetHeight() == 52, "W20. a contact row is 52px tall (got " .. tostring(row:GetHeight()) .. ")")
    check(C.Rect(row._name).left == C.Rect(row._preview).left,
      "W20. name and preview share one left x (got " .. tostring(C.Rect(row._name).left)
        .. " vs " .. tostring(C.Rect(row._preview).left) .. ")")
    check(row._name.size == 12 and row._preview.size == 11 and row._time.size == 11,
      "W20. row type: name 12, preview and time 11")
    check(row._split ~= nil and near(row._split:GetAlpha(), 0.55),
      "W20. a resting row is split from the next by a borderSubtle @0.55 hairline")
    check(row._avatarBox ~= nil and row._avatarBox:GetWidth() == 32 and row._avatarBox:GetHeight() == 32,
      "W20. each contact row carries a 32x32 framed avatar")
  end
  -- Resting: transparent, no bar.
  check(near(bobRow.backdropColor[4], 0), "W20. a resting row paints nothing")
  check(bobRow._bar:IsShown() == false, "W20. no state bar on a resting row")
  check(bobRow._badge:IsShown() == false, "W20. no pill on a read row")
  -- Hover: subtle bgHeader @0.75 fill.
  bobRow:GetScript("OnEnter")(bobRow)
  local hr = T.R("bgHeader")
  check(near(bobRow.backdropColor[1], hr) and near(bobRow.backdropColor[4], 0.75),
    "W20. a hovered row wears bgHeader @0.75")
  check(bobRow._strip == nil and bobRow._stripPin == nil and bobRow._stripRead == nil
    and bobRow._stripDel == nil,
    "W20. the hover action strip is gone")
  check(bobRow._badge:IsShown() == false, "W20. the read row keeps no pill on hover")
  bobRow:GetScript("OnLeave")(bobRow)
  check(near(bobRow.backdropColor[4], 0), "W20. leaving a row returns it to rest")
  -- Unread: rose @0.06 wash, 2px rose bar, 16px rose pill.
  local wr = T.R("whisperRose")
  check(near(aliceRow.backdropColor[1], wr) and near(aliceRow.backdropColor[4], 0.06),
    "W20. an unread row wears the whisperRose @0.06 wash")
  check(aliceRow._bar:IsShown() == true
    and near(aliceRow._bar.colorTexture[1], wr),
    "W20. an unread row carries a whisperRose bar")
  check(aliceRow._badge:IsShown() == true and aliceRow._badge:GetHeight() == 16,
    "W20. the unread pill is 16px tall")
  check(near(aliceRow._badge.backdropColor[1], wr), "W20. the pill is whisperRose")
  check(aliceRow._badgeText:GetText() == "3", "W20. the pill counts the unread lines")
  check(aliceRow._preview:GetWidth() < bobRow._preview:GetWidth(),
    "W20. the preview clears the pill (narrower while the pill shows)")
  -- Selected: 3px solid goldActive bar + horizontal rowSelectedGrad wash.
  aliceRow:GetScript("OnClick")(aliceRow)
  Win.Refresh()
  local gr = T.R("goldActive")
  check(aliceRow._selGrad ~= nil and aliceRow._selGrad:IsShown() == true,
    "W20. the selected row shows its horizontal goldActive gradient wash")
  check(aliceRow._bar:IsShown() == true and aliceRow._bar:GetWidth() == 3
    and near(aliceRow._bar.colorTexture[1], gr),
    "W20. the selected row's bar is the 3px solid goldActive bar")
  check(aliceRow._badge:IsShown() == false, "W20. selecting clears the unread pill")
  check(aliceRow._preview:GetWidth() == bobRow._preview:GetWidth(),
    "W20. with the pill gone the preview takes the full row back")
  _G.RAID_CLASS_COLORS = nil
end

-- ── W21: the medallion + the toast (Card B) ────────────────────────────────
do
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W, Ingest = world.Win, world.rt, world.W, world.Ingest
  local T = world.pkg.Theme
  local M = Win.METRICS
  local function near(a, b)
    return a ~= nil and math.abs(a - b) < 0.002
  end
  Win.Bind(rt)
  local icon = W.icon
  local bp, brel, brelPoint, bx, by = W.iconBadge:GetPoint(1)
  check(bp == "TOPRIGHT" and brel == icon and brelPoint == "TOPRIGHT"
    and bx == -M.ICON_BADGE_INSET and by == -M.ICON_BADGE_INSET,
    "W21. the badge anchors TOPRIGHT (-4,-4) on the medallion")
  check(W.iconBadge:GetHeight() == 16, "W21. the badge is 16px tall")
  local rr = T.R("whisperRose")
  local dr = T.R("bgInput")
  local gr = T.R("borderFrame")
  local orR = T.R("orbBg")
  check(near(W.iconBadge.backdropColor[1], rr), "W21. the badge is whisperRose")
  check(near(W.iconBadgeRim.backdropColor[1], dr), "W21. the badge's knockout rim is bgInput")
  check(W.iconBadgeRim:GetHeight() == M.ICON_BADGE_HEIGHT + M.ICON_BADGE_RIM * 2,
    "W21. the rim is one pixel proud of the pill on each side")
  check(W.iconBadge:IsShown() == false and W.iconBadgeRim:IsShown() == false,
    "W21. no unread, no badge and no rim")
  check(near(W.iconRing.vertexColor[1], gr) and near(W.iconRing.vertexColor[4], 1),
    "W21. the orb ring rests borderFrame @1.00")
  check(near(W.iconDisc.vertexColor[1], orR) and near(W.iconDisc.vertexColor[4], 1),
    "W21. the orb's face disc is opaque orbBg (#161210)")
  local pr = T.R("whisperTextPrimary")
  check(near(W.iconGlyphFront.vertexColor[1], pr), "W21. the orb speech glyph is whisperTextPrimary")

  icon:GetScript("OnEnter")(icon)
  check(near(W.iconRing.vertexColor[1], rr) and near(W.iconRing.vertexColor[4], 1),
    "W21. hovering the orb turns the ring whisperRose @1.00")
  icon:GetScript("OnLeave")(icon)
  check(near(W.iconRing.vertexColor[1], gr), "W21. leaving returns the ring to borderFrame")

  local alice = addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  alice.unreadCount = 4
  Win.Refresh()
  check(W.iconBadge:IsShown() == true and W.iconBadgeText:GetText() == "4",
    "W21. unread shows the count on the badge")
  check(W.iconBadgeRim:IsShown() == true, "W21. the rim shows with the badge")
  check(near(W.iconRing.vertexColor[1], rr), "W21. unread turns the ring whisperRose")
  alice.unreadCount = 15
  Win.Refresh()
  check(W.iconBadge:GetWidth() == Win.BadgePillWidth("15"),
    "W21. a two-digit count widens the pill (got " .. tostring(W.iconBadge:GetWidth()) .. ")")

  -- The toast: 260px wide, bgToast @0.94, 1px borderFrame, serif goldActive title,
  -- hover pauses fade and highlights borderFocus.
  Win.Hide()
  Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("well thank you", "Alice", 11, "Player-1-1"))
  local toast = W.toast
  check(type(toast) == "table" and toast:IsShown() == true, "W21. the whisper raised a toast")
  check(toast:GetWidth() == 260 and toast:GetHeight() == 104,
    "W21. the toast card is 260 × 104 (got " .. tostring(toast:GetWidth()) .. " × "
      .. tostring(toast:GetHeight()) .. ")")
  local tr = T.R("bgToast")
  local tSurf = toast._roundedSurface
  check(type(tSurf) == "table" and tSurf.corner == 4 and toast.hasBackdrop ~= true,
    "W21. the toast uses a 4px rounded 9-slice surface (no WHITE8X8 backdrop)")
  check(type(tSurf) == "table" and near(tSurf.fillColor[1], tr) and near(tSurf.fillColor[4], 0.94),
    "W21. the toast is filled bgToast @0.94")
  local ga = T.R("goldActive")
  check(W.toastTitle ~= nil and W.toastTitle:GetText() == "Whispers"
    and near(W.toastTitle.color[1], ga),
    "W21. the toast carries the goldActive Whispers title")
  check(W.toastFooter ~= nil and W.toastFooter:GetText():find("/mpw or CTRL-O", 1, true) ~= nil
    and W.toastFooter:GetText():find("Shift-click: mark all as read", 1, true) ~= nil,
    "W21. the toast footer carries the hotkey and shift-click hints")
  local bf = T.R("borderFocus")
  check(type(tSurf) == "table" and near(tSurf.borderColor[1], gr),
    "W21. the toast border rests borderFrame")
  toast:GetScript("OnEnter")(toast)
  check(type(tSurf) == "table" and near(tSurf.borderColor[1], bf),
    "W21. hovering the toast highlights borderFocus")
  local remBefore = W._toastRemaining
  check(Win.UpdateToast(2) == remBefore and toast:GetAlpha() == 1,
    "W21. hovering the toast pauses the auto-dismiss timer")
  toast:GetScript("OnLeave")(toast)
  check(type(tSurf) == "table" and near(tSurf.borderColor[1], gr),
    "W21. leaving the toast restores borderFrame")
  Win.HideToast()
  _G.RAID_CLASS_COLORS = nil
end

-- ── W22: composer growth — the box grows to 3 lines, then scrolls inside ─────
-- Live defect on 691d4fe (Jeremy, in use): the composer is multi-line by design
-- (Shift-Enter newlines, wrapped text — the header comment's contract) but the
-- shell gave it a fixed one-line home: CalculateLayout read COMPOSER_HEIGHT as
-- a constant, the footer was SetHeight(composerHeight), the box
-- SetHeight(COMPOSER_EDIT_HEIGHT) and Send SetSize(..., COMPOSER_EDIT_HEIGHT) —
-- so a long message painted its lines below the panel.
--
-- Pins: the growth math on the CalculateLayout seam (state.composerLines ->
-- composerHeight -> composerEditHeight -> threadHeight: 1 line = today's 48px
-- footer, each extra line +COMPOSER_LINE_HEIGHT, capped at COMPOSER_MAX_LINES);
-- the live window growing and the well giving up exactly that much; the box
-- clearing back to one line on send / clear with the well restored exactly;
-- the clamp at the height floor; Send's top on the box's top; the frame, header
-- and rail never moving; a resize re-wrapping the same text; and the geometry
-- at any content length (800 bytes, N newlines) never shorter than the lines
-- the client lays out and never taller than the cap. What the harness CANNOT
-- model is an EditBox's internal scroll: past the cap the box height is pinned
-- and the client's own multi-line EditBox scrolls its text to the caret — that
-- half is the owner's in-client check.
do
  local world = freshWorld()
  local Win, rt, W = world.Win, world.rt, world.W
  local T, M = world.pkg.Theme, world.Win.METRICS
  _G.SendChatMessage = function(text, chatType, lang, target)
    world.sent[#world.sent + 1] = { text = text, chatType = chatType, target = target }
  end
  Win.Bind(rt)
  local alice = addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  alice.lastActivityAt = 1000
  Win.Show()
  Win.Select("wow::WOW::alice")

  local f = frameOf(world)
  local bg, footer, send = W.composerBg, W.composerFooter, W.sendBtn
  local pane, composer = W.transcriptPane, W.composer
  local RAW_LINE, RAW_CAP = M.COMPOSER_LINE_HEIGHT, M.COMPOSER_MAX_LINES
  check(RAW_CAP == 3, "W22. the shell declares a 3-line composer cap (COMPOSER_MAX_LINES)")
  check(type(RAW_LINE) == "number" and RAW_LINE >= T.size.editFont * C.lineHeight,
    "W22. the shell declares a line step that holds a full text line of the box font ("
      .. tostring(RAW_LINE) .. " >= " .. tostring(T.size.editFont * C.lineHeight) .. ")")
  -- Fallbacks keep the rest of the block arithmetic-safe on a shell without the
  -- metrics (691d4fe): every pin below then fails cleanly instead of erroring.
  local LINE = (type(RAW_LINE) == "number") and RAW_LINE or 18
  local CAP = (type(RAW_CAP) == "number") and RAW_CAP or 3

  -- The CalculateLayout seam: composerLines -> composerHeight ->
  -- composerEditHeight -> threadHeight.
  local function L(lines, w, h)
    return Win.CalculateLayout({ composerLines = lines }, w or 900, h or 560, 300)
  end
  local one, two, three = L(1), L(2), L(3)
  check(one.composerHeight == M.COMPOSER_HEIGHT and one.composerEditHeight == M.COMPOSER_EDIT_HEIGHT,
    "W22. one line is today's 48px footer with the 32px box")
  check(two.composerHeight == M.COMPOSER_HEIGHT + LINE
    and two.composerEditHeight == M.COMPOSER_EDIT_HEIGHT + LINE,
    "W22. two lines step the footer and the box by one line height")
  check(three.composerHeight == M.COMPOSER_HEIGHT + 2 * LINE
    and three.composerEditHeight == M.COMPOSER_EDIT_HEIGHT + 2 * LINE,
    "W22. three lines step by two")
  local capped = true
  for lines = 3, 12 do
    local l = L(lines)
    if l.composerHeight ~= three.composerHeight or l.composerEditHeight ~= three.composerEditHeight
      or l.composerLines ~= CAP then
      capped = false
    end
  end
  check(capped, "W22. past the cap (3..12 lines) the height stays at three lines")
  check(L(nil).composerHeight == M.COMPOSER_HEIGHT and L(0).composerHeight == M.COMPOSER_HEIGHT,
    "W22. no composer line count (or zero) is one line")
  for _, l in ipairs({ one, two, three }) do
    check(l.threadHeight == l.contentHeight - M.CONTACT_HEADER_HEIGHT - 1 - l.composerHeight - 1,
      "W22. threadHeight = contentHeight - contactHeader - 1 - composerHeight - 1 at every line count")
    check(l.threadWidth == one.threadWidth and l.contentWidth == one.contentWidth
      and l.contactsWidth == one.contactsWidth,
      "W22. the column and the rail do not change with the composer")
  end
  check(one.threadHeight - two.threadHeight == LINE and two.threadHeight - three.threadHeight == LINE,
    "W22. the well gives up exactly the line height the composer took")

  -- The clamp: at the minimum window height the layout never goes negative.
  local floorThree = L(3, 640, M.WINDOW_MIN_HEIGHT)
  check(floorThree.composerHeight == M.COMPOSER_HEIGHT + 2 * LINE,
    "W22. at the 640×400 floor the grown composer still gets its three lines")
  check(floorThree.threadHeight == floorThree.contentHeight - M.CONTACT_HEADER_HEIGHT - 1 - floorThree.composerHeight - 1
    and floorThree.threadHeight > 0,
    "W22. at the floor the well stays positive (got " .. tostring(floorThree.threadHeight) .. ")")
  local negative = 0
  for h = 1, 400 do
    for lines = 1, 5 do
      if L(lines, 640, h).threadHeight < 0 then negative = negative + 1 end
    end
  end
  check(negative == 0, "W22. no height (1..400) and line count drives threadHeight below 0")
  check(L(3, 640, 100).height == M.WINDOW_MIN_HEIGHT, "W22. a height under the minimum floors to 400")

  -- The live window: one line by default, as on 691d4fe.
  local function snap()
    return { box = bg:GetHeight(), footer = footer:GetHeight(), send = send:GetHeight(),
      thread = pane:GetHeight(), sendTop = send:GetTop(), boxTop = bg:GetTop(),
      sendBottom = send:GetBottom(), boxBottom = bg:GetBottom() }
  end
  local base = snap()
  check(base.box == M.COMPOSER_EDIT_HEIGHT and base.footer == M.COMPOSER_HEIGHT
    and base.send == M.COMPOSER_ICON_SIZE,
    "W22. an empty composer is one line: 52 footer, 36 box, 18 inline Send icon")
  check(base.thread == 484 - M.CONTACT_HEADER_HEIGHT - 1 - M.COMPOSER_HEIGHT - 1
    and base.thread == W.layout.threadHeight,
    "W22. the well is 374 tall at one line (top bar 36, contact header 56, composer 52, 2x1 dividers)")
  check(math.abs((base.sendTop - base.send / 2) - (base.boxTop - base.box / 2)) < 0.001,
    "W22. Send icon is vertically centered inside the box")

  -- Wrapped text grows the box: full-width 515px box (423px inner text width,
  -- ~58 glyphs a line with 8px slack), so 75 glyphs is two lines, 130 reaches the cap.
  composer:SetText(string.rep("a", 75))
  local grown2 = snap()
  check(W.layout.composerLines == 2 and grown2.box == M.COMPOSER_EDIT_HEIGHT + LINE
    and grown2.footer == M.COMPOSER_HEIGHT + LINE,
    "W22. a wrapped two-line message grows the box and footer by one step (box "
      .. tostring(grown2.box) .. ", footer " .. tostring(grown2.footer) .. ")")
  check(grown2.thread == base.thread - LINE and pane:GetHeight() == W.layout.threadHeight,
    "W22. the well shrinks by exactly that step")
  check(grown2.send == M.COMPOSER_ICON_SIZE
    and math.abs((grown2.sendTop - grown2.send / 2) - (grown2.boxTop - grown2.box / 2)) < 0.001,
    "W22. inline Send icon stays vertically centered inside the grown box")
  check(grown2.boxTop == base.boxTop + LINE and grown2.boxBottom == base.boxBottom,
    "W22. the box rises by one step and keeps its bottom edge")
  check(f:GetWidth() == 760 and f:GetHeight() == 520,
    "W22. growth does not move the window's outer frame")
  check(W.contactsPane:GetWidth() == 220 and W.contactsPane:GetHeight() == 484
    and W.header:GetWidth() == 760 and W.header:GetHeight() == 36,
    "W22. growth does not move the rail or the header")
  check(W.sendBtn:GetWidth() == M.COMPOSER_ICON_SIZE, "W22. inline Send keeps its 18 width")

  composer:SetText(string.rep("a", 130))
  local grown3 = snap()
  check(W.layout.composerLines == 3 and grown3.box == M.COMPOSER_EDIT_HEIGHT + 2 * LINE
    and grown3.footer == M.COMPOSER_HEIGHT + 2 * LINE and grown3.thread == base.thread - 2 * LINE,
    "W22. a three-line message is the cap: box " .. tostring(grown3.box)
      .. ", well " .. tostring(grown3.thread))
  check(math.abs((grown3.sendTop - grown3.send / 2) - (grown3.boxTop - grown3.box / 2)) < 0.001,
    "W22. inline Send is still centered at the cap")
  check(f:GetWidth() == 760 and f:GetHeight() == 520 and W.contactsPane:GetWidth() == 220
    and W.contactsPane:GetHeight() == 484,
    "W22. at the cap the frame and rail are still where they were")

  -- Shift-Enter newlines grow the box line by line and stop at the cap.
  _G.IsShiftKeyDown = function() return true end
  composer:SetText("line one")
  check(W.layout.composerLines == 1 and bg:GetHeight() == M.COMPOSER_EDIT_HEIGHT,
    "W22. a short line is one line again")
  composer:GetScript("OnEnterPressed")(composer)
  check(composer:GetText() == "line one\n" and W.layout.composerLines == 2
    and bg:GetHeight() == M.COMPOSER_EDIT_HEIGHT + LINE,
    "W22. Shift-Enter adds a newline and the box grows to two lines")
  composer:GetScript("OnEnterPressed")(composer)
  check(W.layout.composerLines == 3 and bg:GetHeight() == M.COMPOSER_EDIT_HEIGHT + 2 * LINE,
    "W22. a third line reaches the cap")
  composer:GetScript("OnEnterPressed")(composer)
  composer:GetScript("OnEnterPressed")(composer)
  check(W.layout.composerLines == 3 and bg:GetHeight() == M.COMPOSER_EDIT_HEIGHT + 2 * LINE
    and footer:GetHeight() == M.COMPOSER_HEIGHT + 2 * LINE,
    "W22. a fourth and a fifth newline keep the box at the cap")

  -- Enter sends: the emptied box is one line again and the well is whole.
  _G.IsShiftKeyDown = function() return false end
  local beforeSend = #world.sent
  composer:GetScript("OnEnterPressed")(composer)
  check(#world.sent == beforeSend + 1 and composer:GetText() == "",
    "W22. Enter still sends the multi-line text and clears the box")
  local afterSend = snap()
  check(W.layout.composerLines == 1 and afterSend.box == base.box
    and afterSend.footer == base.footer and afterSend.send == base.send
    and afterSend.thread == base.thread,
    "W22. sending returns the composer to one line and the transcript reclaims the height exactly")
  _G.IsShiftKeyDown = nil

  -- Clearing without sending shrinks back exactly too.
  composer:SetText(string.rep("a", 300))
  check(bg:GetHeight() == M.COMPOSER_EDIT_HEIGHT + 2 * LINE, "precondition: 300 glyphs is three lines")
  composer:SetText("")
  local cleared = snap()
  check(W.layout.composerLines == 1 and cleared.box == base.box and cleared.footer == base.footer
    and cleared.thread == base.thread and cleared.sendTop == base.sendTop,
    "W22. clearing returns the box to one line and the well to 479 exactly")

  -- A resize re-wraps the same text: the layout re-measures at the laid-out
  -- width. 75 glyphs is two lines in the 760px window (515px box, 423px inner)
  -- and three in the 600px minimum (355px box, 263px inner).
  composer:SetText(string.rep("a", 75))
  check(W.layout.composerLines == 2, "W22. 75 glyphs is two lines in the 760px window (got "
    .. tostring(W.layout.composerLines) .. ")")
  f:SetSize(600, 520)
  Win.Relayout()
  check(W.layout.composerLines == 3 and bg:GetHeight() == M.COMPOSER_EDIT_HEIGHT + 2 * LINE,
    "W22. the same text in the 600px minimum wraps to three lines (got "
      .. tostring(W.layout.composerLines) .. ")")
  f:SetSize(760, 520)
  Win.Relayout()
  check(W.layout.composerLines == 2 and bg:GetHeight() == M.COMPOSER_EDIT_HEIGHT + LINE,
    "W22. widening back returns it to two lines")
  composer:SetText("")
  Win.Relayout()

  -- No overflow at any content length. The harness models the box's text the
  -- way the client lays it out inside the box: the inner width is the box minus
  -- the EditBox's 6px insets each side, a glyph of the measure font (13px) is
  -- 0.55 × size wide, paragraphs break on "\n" and each wraps at the glyphs that
  -- fit. This is the geometry the mock can honestly check (line count + height);
  -- the EditBox's INTERNAL scroll past the cap stays for the in-client check.
  local GLYPH = T.size.editFont * C.charWidth
  local LINEBOX = T.size.editFont * C.lineHeight
  local function modelLines(text, innerWidth)
    local perLine = math.max(1, math.floor(innerWidth / GLYPH))
    local lines = 0
    for para in string.gmatch(text .. "\n", "(.-)\n") do
      lines = lines + math.max(1, math.ceil(#para / perLine))
    end
    return math.max(1, lines)
  end
  local function probe(label, text)
    composer:SetText(text)
    local inner = bg:GetWidth() - M.COMPOSER_RIGHT_ICONS_RESERVE - T.size.editInset
    local needed = modelLines(text, inner)
    local visible = math.min(needed, CAP)
    local boxH = bg:GetHeight()
    local lastBottom = T.size.editInset + visible * LINEBOX
    check(boxH >= M.COMPOSER_EDIT_HEIGHT + (visible - 1) * LINE,
      "W22. the box holds the lines the client lays out (" .. label .. ": needs " .. tostring(needed)
        .. " lines, holds " .. tostring(visible) .. " in " .. tostring(boxH) .. ")")
    check(lastBottom <= boxH,
      "W22. the last text line ends inside the box (" .. label .. ": bottom "
        .. tostring(lastBottom) .. " <= box " .. tostring(boxH) .. ")")
    check(boxH <= M.COMPOSER_EDIT_HEIGHT + (CAP - 1) * LINE,
      "W22. the box never exceeds the cap (" .. label .. ": " .. tostring(boxH) .. ")")
    check(send:GetHeight() == M.COMPOSER_ICON_SIZE
      and math.abs((send:GetTop() - send:GetHeight() / 2) - (bg:GetTop() - boxH / 2)) < 0.001,
      "W22. Send stays centered in the grown box at any length (" .. label .. ")")
    check(f:GetWidth() == 760 and f:GetHeight() == 520, "W22. the frame stays still (" .. label .. ")")
  end
  local full = string.rep("a", W.TextLimits.LONG_INPUT_MAX_BYTES)
  check(W.TextLimits.LONG_INPUT_MAX_BYTES == 800, "precondition: the composer's byte cap is 800")
  probe("800 bytes", full)
  check(modelLines(full, bg:GetWidth() - M.COMPOSER_RIGHT_ICONS_RESERVE - T.size.editInset) > CAP,
    "W22. the 800-byte message is taller than three lines — the cap is really hit")
  check(bg:GetHeight() == M.COMPOSER_EDIT_HEIGHT + 2 * LINE and W.layout.composerLines == CAP,
    "W22. at 800 bytes the box sits at the cap and scrolls (in the client)")
  probe("800 bytes of words", string.rep("word ", 160))
  probe("400 newlines", string.rep("x\n", 400))
  local newlineSweep = true
  for n = 1, 30 do
    composer:SetText(string.rep("ab\n", n))
    local needed = modelLines(string.rep("ab\n", n), bg:GetWidth() - M.COMPOSER_RIGHT_ICONS_RESERVE - T.size.editInset)
    local expect = M.COMPOSER_EDIT_HEIGHT + (math.min(needed, CAP) - 1) * LINE
    if bg:GetHeight() < expect then newlineSweep = false end
  end
  check(newlineSweep, "W22. 1..30 newline lines always get the box they need")
  for n = 1, 800, 37 do
    probe(string.rep("a", n), n .. " glyphs")
  end
  composer:SetText("")
  check(bg:GetHeight() == base.box and pane:GetHeight() == base.thread,
    "W22. after the sweep the composer is back to one line")

  -- The growth seam itself: the clamp and the no-measure fallback.
  local VisibleLines = type(Win.ComposerVisibleLines) == "function" and Win.ComposerVisibleLines
    or function() return nil end
  local LineCount = type(Win.ComposerLineCount) == "function" and Win.ComposerLineCount
    or function() return nil end
  check(VisibleLines(0) == 1 and VisibleLines(nil) == 1
    and VisibleLines(2) == 2 and VisibleLines(9) == CAP,
    "W22. ComposerVisibleLines clamps to 1..3")
  check(LineCount("", 489) == 1 and LineCount("hello", 489) == 1,
    "W22. empty and short text are one line")
  local savedMeasure = W.composerMeasure
  W.composerMeasure = nil
  local fallback160 = LineCount(string.rep("a", 160), 489)
  local fallback800 = LineCount(string.rep("a", 800), 489)
  W.composerMeasure = savedMeasure
  check(type(fallback160) == "number" and fallback160 >= 3,
    "W22. without a measure string the fallback never under-counts (160 glyphs -> "
      .. tostring(fallback160) .. " lines)")
  check(type(fallback800) == "number" and fallback800 >= 4,
    "W22. and an 800-byte line counts past the cap (" .. tostring(fallback800) .. " lines)")

  -- The transcript stays pinned to its bottom when the box grows under a reader
  -- who was at the bottom, and a reader who scrolled up keeps their place.
  local many = addConversation(world, "wow::WOW::many", { channel = "WOW", displayName = "Many" })
  many.messages = {}
  for index = 1, 30 do
    many.messages[#many.messages + 1] = {
      id = "g" .. index, direction = (index % 2 == 0) and "out" or "in",
      kind = "user", text = "line " .. index, sentAt = 4000 + index, playerName = "Many",
    }
  end
  Win.Select("wow::WOW::many")
  local list = W.transcriptList
  -- Let the newly selected thread settle on its own paint first (the first
  -- paint after a thread switch measures a little tall, as on 691d4fe), so the
  -- pins below measure the composer's growth and nothing else.
  Win.Refresh()
  check(list.max > 0 and list:GetOffset() == list.max, "precondition: the long thread sits at the bottom")
  local oldMax = list.max
  composer:SetText(string.rep("a", 130))
  check(W.layout.composerLines == 3 and list.max == oldMax + 2 * LINE
    and list:GetOffset() == list.max,
    "W22. growing the composer shrinks the well by two steps (the range grows by 36) and stays pinned to the bottom")
  list:SetOffset(10)
  composer:SetText(string.rep("a", 75))
  check(W.layout.composerLines == 2 and list:GetOffset() == 10,
    "W22. a reader who scrolled up keeps their place while the box grows")
  composer:SetText("")
  Win.Refresh()
  check(bg:GetHeight() == base.box and list:GetOffset() == 10,
    "W22. and keeps it when the box clears back to one line")
  _G.SendChatMessage = nil
end

-- ── W23: W-01 — a refused send is never silent; the status line under the box
-- The availability refusal Send.Handle records in rt.sendStatusByConversation
-- (with the short reason Transport.FromStatus now carries: "No sender API",
-- "BattleTag mismatch", "BattleTag not resolved") is read by the window: it
-- shows under the composer, the footer grows by STATUS_LINE_HEIGHT and the
-- well gives it up, the text stays in the box — and the next send that
-- proceeds clears both the record and the line.
do
  local world = freshWorld()
  local Win, rt, W, Send = world.Win, world.rt, world.W, world.W.Send
  local T = world.pkg.Theme
  local M = Win.METRICS
  Win.Bind(rt)
  local alice = addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  Win.Show()
  Win.Select("wow::WOW::alice")
  local line = W.sendStatusLine
  check(type(line) == "table", "W-01. the footer carries a send-status line")
  check(line:IsShown() == false, "W-01. no status line at rest")
  check(line.size == M.LABEL_SIZE, "W-01. the status line is an 11px label")
  local pr = { T.R("textPrimary") }
  check(line.color ~= nil and math.abs(line.color[1] - pr[1]) < 0.002,
    "W-01. the status line is textPrimary (dangerMuted on panel is 4.36:1, under the word floor)")
  local baseFooter = W.composerFooter:GetHeight()
  local baseThread = W.transcriptPane:GetHeight()
  local baseBox = W.composerBg:GetHeight()
  check(baseFooter == M.COMPOSER_HEIGHT and baseThread == 374, "precondition: footer 52, well 374")

  -- No sender API in this world: pressing Send is refused.
  W.composer:SetText("hello Alice")
  check(Win.SendComposer() == false, "W-01. a send with no sender API is refused")
  check(#alice.messages == 0, "W-01. a refused send stores no line")
  check(W.composer:GetText() == "hello Alice", "W-01. the refused text stays in the box")
  local rec = Win.SendStatus("wow::WOW::alice")
  check(rec ~= nil and rec.status == "Send unavailable" and rec.reason == "No sender API",
    "W-01. Send.Handle records the status and the reason (reason " .. tostring(rec and rec.reason) .. ")")
  check(W.sendStatusLine:IsShown() == false, "W-01. nothing paints until the frame's dirty flush")
  rt.refreshWindow()  -- Send.Handle already marked it dirty; the frame's OnUpdate flushes
  W.frame:GetScript("OnUpdate")(W.frame, 0.016)
  check(W.sendStatusLine:IsShown() == true, "W-01. the frame's flush shows the status line under the composer")
  check(W.sendStatusLine:GetText() == "Send unavailable — No sender API",
    "W-01. the line states the status and its short reason (got "
      .. tostring(W.sendStatusLine:GetText()) .. ")")
  check(W.composerFooter:GetHeight() == baseFooter + M.STATUS_LINE_HEIGHT,
    "W-01. the footer grows by the 16px status band")
  check(W.transcriptPane:GetHeight() == baseThread - M.STATUS_LINE_HEIGHT,
    "W-01. the transcript well gives the band up")
  check(W.composerBg:GetHeight() == baseBox,
    "W-01. the composer box itself does not grow")
  local lp, lrel, lrelPoint, lx, ly = W.sendStatusLine:GetPoint(1)
  check(lp == "BOTTOMLEFT" and lrel == W.composerFooter and lrelPoint == "BOTTOMLEFT"
    and lx == M.COMPOSER_PAD_X and ly == M.COMPOSER_PAD_Y,
    "W-01. the status line sits at the footer's bottom-left margin, under the box")

  -- A sender appears: the next send proceeds and clears the record + the line.
  _G.SendChatMessage = function(text, chatType, lang, target)
    world.sent[#world.sent + 1] = { text = text, chatType = chatType, target = target }
  end
  check(Win.SendComposer() == true, "W-01. with a sender API the send proceeds")
  check(rt.sendStatusByConversation["wow::WOW::alice"] == nil,
    "W-01. a send that proceeds clears the stored status")
  W.frame:GetScript("OnUpdate")(W.frame, 0.016)
  check(W.sendStatusLine:IsShown() == false, "W-01. the status line clears on the next successful send")
  check(W.composerFooter:GetHeight() == baseFooter and W.transcriptPane:GetHeight() == baseThread,
    "W-01. the footer and the well return to 48 / 479")
  _G.SendChatMessage = nil

  -- The text helper.
  check(Win.SendStatusText(nil) == nil, "W-01. no record, no status text")
  check(Win.SendStatusText({ status = "Send unavailable" }) == "Send unavailable",
    "W-01. a record with no reason shows the status alone")
  check(Win.SendStatusText({ status = "Send unavailable", reason = "No sender API" })
    == "Send unavailable — No sender API", "W-01. status plus reason reads as one line")

  -- A Battle.net target that cannot be addressed carries its own reason too.
  local bworld = freshWorld()
  local BWin, brt, BW, BSend = bworld.Win, bworld.rt, bworld.W, bworld.W.Send
  BWin.Bind(brt)
  brt.bnetApi = {
    GetAccountInfoByID = function()
      return { bnetAccountID = 55, battleTag = "Eve#9999", isOnline = true }
    end,
    SendWhisper = function() return true end,
  }
  local bkey = "bnet::BN::bob#1234"
  brt.store.conversations[bkey] = bworld.Store.NewRecord.New(bkey, {
    channel = "BN", displayName = "Bob#1234", battleTag = "Bob#1234", bnetAccountID = 14,
  })
  BWin.Show()
  BWin.Select(bkey)
  BW.composer:SetText("hi there")
  check(BWin.SendComposer() == false, "W-01. a Battle.net target whose resolved account disagrees is refused")
  local brec = BWin.SendStatus(bkey)
  check(brec ~= nil and brec.reason == "BattleTag not resolved",
    "W-01. a Battle.net target that cannot be resolved says so (got "
      .. tostring(brec and brec.reason) .. ")")
  BW.frame:GetScript("OnUpdate")(BW.frame, 0.016)
  check(BW.sendStatusLine:IsShown() == true
    and BW.sendStatusLine:GetText() == "Send unavailable — BattleTag not resolved",
    "W-01. the window shows the Battle.net reason (got "
      .. tostring(BW.sendStatusLine:GetText()) .. ")")
  -- Stored tag vs payload tag disagree: Send.Handle's own mismatch reason.
  local okClash = BSend.Handle(brt, {
    conversationKey = bkey, channel = "BN", battleTag = "Other#1111",
    bnetAccountID = 14, displayName = "Bob#1234", text = "hi",
  })
  local crec = BWin.SendStatus(bkey)
  check(okClash == false and crec ~= nil and crec.reason == "BattleTag mismatch",
    "W-01. a stored/payload BattleTag disagreement is 'BattleTag mismatch' (got "
      .. tostring(crec and crec.reason) .. ")")
  BW.frame:GetScript("OnUpdate")(BW.frame, 0.016)
  check(BW.sendStatusLine:GetText() == "Send unavailable — BattleTag mismatch",
    "W-01. the window shows the BattleTag mismatch reason (got "
      .. tostring(BW.sendStatusLine:GetText()) .. ")")
end

-- ── W24: W-01 Improvement #2 — a failed line is visibly "Not sent" ──────────
-- A failed line wears the dangerMuted WASH (polish #2: a tinted bubble, no
-- stroke) and says "Not sent — <its own stored reason>" beside its Retry /
-- Discard buttons; a blocked line and a delivered one do not. The failure
-- state never leaned on the rim: the wash + the words + the two actions carry
-- it now that the bubble is borderless.
do
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  local T = world.pkg.Theme
  local M = Win.METRICS
  Win.Bind(rt)
  local lee = addConversation(world, "wow::WOW::lee", { channel = "WOW", displayName = "Lee" })
  lee.messages = {
    { id = "f1", direction = "out", kind = "user", text = "hello?", sentAt = 300,
      delivery = "failed", blockedReason = "Send failed" },
    { id = "b1", direction = "out", kind = "user", text = "blocked one", sentAt = 310,
      delivery = "blocked", blockedReason = "Target offline" },
    { id = "d1", direction = "out", kind = "user", text = "delivered", sentAt = 320 },
  }
  Win.Show()
  Win.Select("wow::WOW::lee")
  local pool = W.transcriptRows
  check(pool[1]._kind == "bubble" and pool[1]._messageId == "f1", "precondition: the failed line is row 1")
  local dmR, dmG, dmB
  do
    local _, _, _, fa = T.R("bubbleWashFailed")
    dmR, dmG, dmB = T.Wash("bgBubbleOut", "dangerMuted", fa)
  end
  local failedFill = pool[1]._bubble._roundedSurface and pool[1]._bubble._roundedSurface.fillColor
  check(failedFill ~= nil and math.abs(failedFill[1] - dmR) < 0.002
    and math.abs(failedFill[2] - dmG) < 0.002 and math.abs(failedFill[3] - dmB) < 0.002
    and failedFill[4] == 1,
    "W-01b. a failed bubble wears the dangerMuted wash over bgBubbleOut")
  local deR, deG, deB = T.R("dangerEdge")
  local failedEdge = pool[1]._bubble._roundedSurface and pool[1]._bubble._roundedSurface.borderColor
  check(failedEdge ~= nil and math.abs(failedEdge[1] - deR) < 0.002
    and math.abs(failedEdge[2] - deG) < 0.002 and math.abs(failedEdge[3] - deB) < 0.002,
    "W-01b. a failed bubble wears the dangerEdge rounded 9-slice border")
  check(pool[1]._notSent:IsShown() == true
    and pool[1]._notSent:GetText() == "Not sent — Send failed",
    "W-01b. the failed line says 'Not sent' with its stored reason (got "
      .. tostring(pool[1]._notSent:GetText()) .. ")")
  check(pool[1]._notSent.size == M.LABEL_SIZE, "W-01b. the caption is an 11px label")
  local ptr = T.R("textPrimary")
  check(math.abs(pool[1]._notSent.color[1] - ptr) < 0.002,
    "W-01b. the caption word is textPrimary — the danger stays on the wash")
  check(pool[1]._retry:IsShown() == true and pool[1]._discard:IsShown() == true,
    "W-01b. Retry / Discard still sit on a failed line")
  local _, _, _, _, cy = pool[1]._notSent:GetPoint(1)
  local rp, _, _, _, ry = pool[1]._retry:GetPoint(1)
  check(rp == "TOPRIGHT" and cy == ry,
    "W-01b. the caption rides the actions' own line beside Retry / Discard")
  -- Blocked: Discard only, no caption, and the ordinary outgoing fill — no
  -- class known here (RAID_CLASS_COLORS is nil), so the neutral bubbleOut.
  check(pool[2]._notSent:IsShown() == false and pool[2]._discard:IsShown() == true
    and pool[2]._retry:IsShown() == false,
    "W-01b. a blocked line keeps Discard alone, with no Not sent caption")
  local outR, outG, outB = T.R("bgBubbleOut")
  local blockedFill = pool[2]._bubble._roundedSurface and pool[2]._bubble._roundedSurface.fillColor
  check(blockedFill ~= nil and math.abs(blockedFill[1] - outR) < 0.002
    and math.abs(blockedFill[2] - outG) < 0.002 and math.abs(blockedFill[3] - outB) < 0.002
    and blockedFill[4] == 1,
    "W-01b. a blocked line keeps the bgBubbleOut fill")
  local bboR, bboG, bboB = T.R("borderBubbleOut")
  local blockedEdge = pool[2]._bubble._roundedSurface and pool[2]._bubble._roundedSurface.borderColor
  check(blockedEdge ~= nil and math.abs(blockedEdge[1] - bboR) < 0.002
    and math.abs(blockedEdge[2] - bboG) < 0.002 and math.abs(blockedEdge[3] - bboB) < 0.002,
    "W-01b. a blocked line keeps the borderBubbleOut hairline")
  -- Delivered: nothing of the sort.
  check(pool[3]._notSent:IsShown() == false and pool[3]._retry:IsShown() == false
    and pool[3]._discard:IsShown() == false,
    "W-01b. a delivered line carries no actions and no caption")
  -- The caption's words.
  check(Win.NotSentText({ delivery = "failed", blockedReason = "Message too long" })
    == "Not sent — Message too long", "W-01b. NotSentText reuses the record's reason")
  check(Win.NotSentText({ delivery = "failed" }) == "Not sent",
    "W-01b. a failed line with no reason still says 'Not sent'")
  check(Win.NotSentText({ delivery = "blocked", blockedReason = "x" }) == nil
    and Win.NotSentText({}) == nil and Win.NotSentText(nil) == nil,
    "W-01b. only a failed line carries the caption")
end

-- ── W25: W-02 — a word is text: 4.5:1 in every row and button state ─────────
do
  local world = freshWorld({ clock = { now = 1060 } })
  local Win, rt, W = world.Win, world.rt, world.W
  local T = world.pkg.Theme
  local function channel(v)
    if v <= 0.03928 then return v / 12.92 end
    return ((v + 0.055) / 1.055) ^ 2.4
  end
  local function lum(c)
    return 0.2126 * channel(c[1]) + 0.7152 * channel(c[2]) + 0.0722 * channel(c[3])
  end
  local function contrast(a, b)
    local la, lb = lum(a), lum(b)
    if la < lb then la, lb = lb, la end
    return (la + 0.05) / (lb + 0.05)
  end
  local function blend(fg, bg, alpha)
    return {
      bg[1] + (fg[1] - bg[1]) * alpha,
      bg[2] + (fg[2] - bg[2]) * alpha,
      bg[3] + (fg[3] - bg[3]) * alpha,
    }
  end
  local function token(name)
    local r, g, b = T.R(name)
    return { r, g, b }
  end
  local function same(c, want)
    return c ~= nil and math.abs(c[1] - want[1]) < 0.002
      and math.abs(c[2] - want[2]) < 0.002 and math.abs(c[3] - want[3]) < 0.002
  end

  -- Standalone Whispers shell: sidebar is bgSidebar, header is bgHeader, toast is bgToast.
  local paneBase = token("bgSidebar")
  local headerBase = token("bgHeader")
  local rowStates = {
    rest = paneBase,
    hover = blend(token("bgHeader"), paneBase, 0.75),
    -- rowSelectedGrad fades 0.22 -> 0.00 left-to-right; text sits past the 52px avatar column.
    selected = blend(token("rowSelectedGrad"), paneBase, 0.11),
    unread = blend(token("whisperRose"), paneBase, 0.06),
  }
  for state, bg in pairs(rowStates) do
    local ratio = contrast(token("whisperTextSecondary"), bg)
    check(ratio >= 4.5,
      ("W-02. whisperTextSecondary clears 4.5:1 on the rail's %s state (%.2f:1)"):format(state, ratio))
    local primary = contrast(token("whisperTextPrimary"), bg)
    check(primary >= 4.5,
      ("W-02. whisperTextPrimary clears 4.5:1 on the rail's %s state (%.2f:1)"):format(state, primary))
    local cream = contrast(token("hearthCream"), bg)
    check(cream >= 4.5,
      ("W-02. hearthCream clears 4.5:1 on the rail's %s state (%.2f:1)"):format(state, cream))
  end
  -- The header base (bgHeader) carries the name, eyebrow/gold, and cream fallback.
  check(contrast(token("whisperTextSecondary"), headerBase) >= 4.5,
    "W-02. whisperTextSecondary clears 4.5:1 on bgHeader")
  check(contrast(token("goldActive"), headerBase) >= 4.5,
    "W-02. goldActive clears 4.5:1 on bgHeader")
  check(contrast(token("goldEyebrow"), headerBase) >= 4.5,
    "W-02. goldEyebrow clears 4.5:1 on bgHeader")
  check(contrast(token("hearthCream"), headerBase) >= 4.5,
    "W-02. the cream name fallback clears 4.5:1 on bgHeader")
  -- 13-class header-name table on bgHeader (#1C1613).
  -- Retail build-71619 RAID_CLASS_COLORS values; the three that fall under
  -- 4.5:1 fall back to the cream tier (the class icon still carries the class).
  local CLASSES = {
    WARRIOR = "#C69B6D", PALADIN = "#F48CBA", HUNTER = "#AAD372", ROGUE = "#FFF468",
    PRIEST = "#FFFFFF", MAGE = "#3FC7EB", WARLOCK = "#8788EE", MONK = "#00FF98",
    DRUID = "#FF7C0A", EVOKER = "#33937F", DEATHKNIGHT = "#C41E3A", SHAMAN = "#0070DD",
    DEMONHUNTER = "#A330C9",
  }
  local function hex(h)
    return { tonumber(h:sub(2, 3), 16) / 255, tonumber(h:sub(4, 5), 16) / 255,
      tonumber(h:sub(6, 7), 16) / 255 }
  end
  local FALLBACK = { DEATHKNIGHT = true, SHAMAN = true, DEMONHUNTER = true }
  local classCount = 0
  for tag, h in pairs(CLASSES) do
    classCount = classCount + 1
    local ratio = contrast(hex(h), headerBase)
    if FALLBACK[tag] then
      check(ratio < 4.5,
        ("W-02. §5.2: %s falls under 4.5:1 on bgHeader and falls back (%.2f:1)"):format(tag, ratio))
    else
      check(ratio >= 4.5,
        ("W-02. §5.2: %s clears 4.5:1 on bgHeader and keeps its class colour (%.2f:1)"):format(tag, ratio))
    end
  end
  check(classCount == 13, "W-02. §5.2: the class table covers all 13 classes")

  -- The tokens the rail's words actually wear (rest / hover / selected / unread
  -- all keep the same label token — the row never recolours its words).
  Win.Bind(rt)
  local pinned = addConversation(world, "wow::WOW::pinned", { channel = "WOW", displayName = "Pinned" })
  pinned.pinned = true
  pinned.lastActivityAt = 1000
  pinned.lastPreview = "hi"
  local bree = addConversation(world, "wow::WOW::bree", { channel = "WOW", displayName = "Bree" })
  bree.lastActivityAt = 900
  bree.lastPreview = "yo"
  bree.unreadCount = 2
  Win.Show()
  local function rowFor(key)
    for _, row in ipairs(W.railRows) do
      if type(row) == "table" and row._key == key then return row end
    end
    return nil
  end
  local pRow, bRow = rowFor("wow::WOW::pinned"), rowFor("wow::WOW::bree")
  check(pRow ~= nil and bRow ~= nil, "precondition: the rail built both rows")
  local sec = token("whisperTextSecondary")
  local mut = token("whisperTextMuted")
  local eyebrow = token("goldEyebrow")
  check(pRow._preview:GetText() == "hi" and bRow._preview:GetText() == "yo", "precondition: previews painted")
  for _, row in ipairs({ pRow, bRow }) do
    check(same(row._preview.color, sec) and same(row._time.color, mut),
      "W-02. the rail preview is whisperTextSecondary and the clock is whisperTextMuted")
    check(row._preview.size == 11 and row._time.size == 11, "precondition: both are 11px labels")
  end
  check(same(pRow._pin.color, eyebrow),
    "W-02. the PIN word is goldEyebrow (5.59:1 on bgSidebar)")
  -- Hover and select keep the token (and the bar stays gold as the decoration).
  bRow:GetScript("OnEnter")(bRow)
  check(same(bRow._preview.color, sec) and same(bRow._time.color, mut),
    "W-02. hovering the row never recolours its words")
  bRow:GetScript("OnLeave")(bRow)

  -- Every button face's label clears 4.5:1 over its own wash, on the two
  -- surfaces a face can sit on (bgHeader and bgToast), and is a declared
  -- readable text/gold icon token.
  local bases = { bgHeader = headerBase, bgToast = token("bgToast") }
  local function isTextToken(name)
    return name == "whisperTextPrimary" or name == "whisperTextSecondary"
      or name == "goldEyebrow" or name == "goldActive"
      or name == "textPrimary" or name == "textSecondary" or name == "text"
      or name == "hearthCream"
  end
  local judged = 0
  for name, face in pairs(Win.BUTTON_FACES) do
    for stateName, state in pairs(face) do
      check(isTextToken(state.label),
        "W-02. the " .. name .. " " .. stateName .. " label is a text token (got "
          .. tostring(state.label) .. ")")
      for baseName, base in pairs(bases) do
        local eff = blend(token(state.bg), base, state.bgAlpha or 0)
        local ratio = contrast(token(state.label), eff)
        judged = judged + 1
        check(ratio >= 4.5,
          ("W-02. %s %s clears 4.5:1 over %s@%.2f on %s (%.2f:1)")
            :format(name, stateName, state.bg, state.bgAlpha or 0, baseName, ratio))
      end
    end
  end
  check(judged >= 18, "W-02. the face scan judged every state (got " .. tostring(judged) .. ")")
  local source = readFile(root .. "/MightiePack/Modules/Whispers/Window.lua") or ""
  local labels = 0
  -- Only a menu-entry line (both `value =` and `label =`) is display
  -- text; every other `label =` names a face token and stays judged.
  for line in source:gmatch("[^\r\n]+") do
    if not (line:find("value%s*=", 1) ~= nil and line:find("label%s*=", 1) ~= nil) then
      for tok in line:gmatch('label%s*=%s*"([%w_]+)"') do
        labels = labels + 1
        check(isTextToken(tok),
          "W-02. every face label in Window.lua is a text token (found " .. tok .. ")")
      end
    end
  end
  check(labels >= 8, "W-02. the source scan saw the face labels (got " .. tostring(labels) .. ")")

  -- The live frames wear those tokens: the context menu's Delete row is the
  -- danger face (textPrimary word over the dangerMuted wash on hover), and the
  -- menu's disabled rows paint the kit's textMuted @ T.alpha.disabled face
  -- (Parity Card 1: the row strip that used to carry Pin / Read / Del is gone).
  local alice = addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  alice.lastActivityAt = 1100
  Win.Select("wow::WOW::alice")
  Win.TogglePin()
  local pri = token("textPrimary")
  local dm = token("dangerMuted")
  local aRow = rowFor("wow::WOW::alice")
  check(type(aRow) == "table" and aRow._strip == nil,
    "W-02. the rail row no longer carries a Pin / Read / Del strip")
  local menuSeam = type(Win.OpenContextMenu) == "function" and type(W.contextMenu) == "table"
  check(menuSeam, "W-02. the contact context menu seam exists (Parity Card 1)")
  if menuSeam then
  check(Win.OpenContextMenu("wow::WOW::alice", "rail", 300, 500) == true,
    "W-02. the context menu opens for the pinned thread")
  local mrows = W.contextMenu.rows
  local delBtn = mrows[#mrows]
  check(type(delBtn) == "table" and delBtn._entry ~= nil and delBtn._entry.danger == true,
    "W-02. the menu's last row is the danger Delete row")
  check(same(delBtn._label.color, pri),
    "W-02. the Delete row's word is textPrimary at rest")
  delBtn:GetScript("OnEnter")(delBtn)
  check(same(delBtn._label.color, pri),
    "W-02. a hovered Delete row's word is textPrimary (the danger stays on the wash)")
  check(math.abs(delBtn.backdropColor[1] - dm[1]) < 0.002
    and math.abs(delBtn.backdropColor[4] - 0.14) < 0.002,
    "W-02. the danger stays on the hover wash (dangerWash = dangerMuted @0.14)")
  delBtn:GetScript("OnLeave")(delBtn)
  check(mrows[9]:GetText() == "Unpin" and mrows[9]._label.color ~= nil
    and math.abs(mrows[9]._label.color[1] - token("text")[1]) < 0.002,
    "W-02. the pinned row offers Unpin in the plain text tier (gold stays on washes)")
  -- A disabled row (the mock has no client predicates) paints the kit's
  -- textMuted @ T.alpha.disabled face — never a dead click that still reads lit.
  local tm = token("textMuted")
  check(mrows[1]:IsEnabled() == false, "W-02. an unavailable game row is a disabled Button")
  check(mrows[1]._label.color ~= nil
    and math.abs(mrows[1]._label.color[1] - tm[1]) < 0.002
    and math.abs(mrows[1]._label.color[4] - T.alpha.disabled) < 0.002,
    "W-02. a disabled row paints textMuted @ T.alpha.disabled")
  W.contextMenu:Close()
  end
  -- The menu's danger row: textPrimary on the dangerMuted @0.14 wash over cardBg.
  check(contrast(pri, blend(dm, token("cardBg"), 0.14)) >= 4.5,
    "W-02. the menu's Delete row clears 4.5:1 over its danger wash")
  -- The toast's close x sits on toastCard: same danger face, same legible word.
  local toastBase = token("toastCard")
  check(contrast(pri, blend(dm, toastBase, 0.14)) >= 4.5,
    "W-02. the toast close x clears 4.5:1 over its danger wash on toastCard")
end

-- ── W26: W-04 — the empty state ─────────────────────────────────────────────
do
  local world = freshWorld()
  local Win, rt, W = world.Win, world.rt, world.W
  local T = world.pkg.Theme
  Win.Bind(rt)
  Win.Show()
  local empty = W.emptyState
  check(type(empty) == "table", "W-04. the transcript builds an empty-state line")
  check(empty:IsShown() == true, "W-04. a fresh install's blank transcript explains itself")
  check(empty:GetText() == Win.EMPTY_TRANSCRIPT_TEXT, "W-04. the empty state is the module's one line")
  check(string.find(empty:GetText(), "New Whisper", 1, true) ~= nil
    and string.find(empty:GetText(), "/mpw hide", 1, true) ~= nil,
    "W-04. the line says what to do (click New Whisper) and what /mpw hide is")
  check(empty.size == Win.METRICS.LABEL_SIZE, "W-04. the empty state is an 11px label")
  local tm = { T.R("whisperTextSecondary") }
  check(empty.color ~= nil and math.abs(empty.color[1] - tm[1]) < 0.002,
    "W-04. the empty state reads in whisperTextSecondary (owner ruling: guidance text is read)")
  local ep, erel, erelPoint = empty:GetPoint(1)
  check(ep == "CENTER" and erel == W.emptyHost and erelPoint == "CENTER",
    "W-04. the line is centred in the well")
  check(W.emptyHost:GetFrameLevel() > W.transcriptList.frame:GetFrameLevel() + 3,
    "W-04. the empty state draws above every pooled row")
  -- A conversation with no lines yet still shows it.
  local alice = addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  Win.Select("wow::WOW::alice")
  check(empty:IsShown() == true, "W-04. an empty thread still says what to do")
  -- A line hides it.
  alice.messages = {
    { id = "m1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Alice" },
  }
  Win.Refresh()
  check(empty:IsShown() == false, "W-04. a thread with lines hides the empty state")
end

-- ── W27: W-05 — deleting a thread confirms, naming the contact ──────────────
do
  local world = freshWorld()
  local Win, rt, W, Store = world.Win, world.rt, world.W, world.Store
  W.runtime = rt
  Win.Bind(rt)
  local alice = addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  alice.messages = {
    { id = "m1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Alice" },
  }
  Win.Show()
  Win.Select("wow::WOW::alice")
  local calls = {}
  _G.StaticPopup_Show = function(which, a1, a2, data)
    calls[#calls + 1] = { which = which, a1 = a1, data = data }
  end
  -- Parity Card 1: the header Del button is gone — the context menu's danger
  -- row carries Del (one confirm, naming the contact).
  local delSeam = type(Win.OpenContextMenu) == "function" and type(W.contextMenu) == "table"
  check(delSeam, "W-05. the contact context menu seam exists (Parity Card 1)")
  if delSeam then
  Win.OpenContextMenu("wow::WOW::alice", "rail", 300, 500)
  local menuRows = W.contextMenu.rows
  local delRow = menuRows[#menuRows]
  check(type(delRow) == "table" and delRow._entry ~= nil and delRow._entry.value == "delete",
    "W-05. the context menu's last row is Delete")
  delRow:GetScript("OnClick")(delRow)
  end
  check(#calls == 1, "W-05. the menu's Delete row asks before deleting")
  local dialog = nil
  if #calls == 1 then
  check(calls[1].which == "MIGHTIEPACK_WHISPERS_DELETE_CONVERSATION",
    "W-05. Del shows the Whispers delete dialog (got " .. tostring(calls[1].which) .. ")")
  local registry = rawget(_G, "StaticPopupDialogs")
  dialog = type(registry) == "table" and registry["MIGHTIEPACK_WHISPERS_DELETE_CONVERSATION"]
  check(type(dialog) == "table", "W-05. the dialog is registered on StaticPopupDialogs")
  check(type(dialog.text) == "string" and dialog.text:find("%s", 1, true) ~= nil
    and dialog.text:find("Delete", 1, true) ~= nil,
    "W-05. the dialog names the contact through %s")
  check(calls[1].a1 == "Alice", "W-05. the dialog names the contact (got " .. tostring(calls[1].a1) .. ")")
  check(type(calls[1].data) == "table" and calls[1].data.key == "wow::WOW::alice",
    "W-05. the dialog carries the conversation key")
  check(type(dialog.button1) == "string" and type(dialog.button2) == "string"
    and dialog.timeout == 0 and dialog.hideOnEscape == true,
    "W-05. the dialog has Delete / Cancel, no timeout, Esc hides")
  check(Store.Find(rt.store, "wow::WOW::alice") ~= nil,
    "W-05. nothing is deleted until the dialog is accepted")
  dialog.OnAccept(nil, calls[1].data)
  check(Store.Find(rt.store, "wow::WOW::alice") == nil, "W-05. accepting the dialog deletes the thread")
  check(rt.characterState.activeConversationKey == nil, "W-05. accepting clears the active key")
  end

  -- /wm clear asks through the same dialog.
  local bob = addConversation(world, "wow::WOW::bob", { channel = "WOW", displayName = "Bob" })
  bob.messages = {
    { id = "m2", direction = "in", kind = "user", text = "yo", sentAt = 200, playerName = "Bob" },
  }
  Win.Select("wow::WOW::bob")
  calls = {}
  W.Slash("clear")
  check(#calls == 1 and calls[1].which == "MIGHTIEPACK_WHISPERS_DELETE_CONVERSATION",
    "W-05. /wm clear routes through the same delete dialog")
  check(calls[1].a1 == "Bob", "W-05. /wm clear names the contact (got " .. tostring(calls[1].a1) .. ")")
  check(Store.Find(rt.store, "wow::WOW::bob") ~= nil,
    "W-05. /wm clear does not delete before the dialog is accepted")
  if dialog ~= nil and #calls == 1 then
    dialog.OnAccept(nil, calls[1].data)
  end
  check(Store.Find(rt.store, "wow::WOW::bob") == nil,
    "W-05. accepting /wm clear's dialog deletes the thread")

  -- No popup surface (a headless host): both paths still delete, and /wm clear
  -- reports it as it always did.
  local carol = addConversation(world, "wow::WOW::carol", { channel = "WOW", displayName = "Carol" })
  Win.Select("wow::WOW::carol")
  _G.StaticPopup_Show = nil
  world.pkg.printed = {}
  W.Slash("clear")
  check(Store.Find(rt.store, "wow::WOW::carol") == nil,
    "W-05. with no popup surface /wm clear still clears")
  check(world.pkg.printed[#world.pkg.printed] ~= nil
    and world.pkg.printed[#world.pkg.printed]:find("cleared", 1, true) ~= nil,
    "W-05. and reports it")
  local dave = addConversation(world, "wow::WOW::dave", { channel = "WOW", displayName = "Dave" })
  Win.Select("wow::WOW::dave")
  check(Win.ConfirmDeleteActive() == true and Store.Find(rt.store, "wow::WOW::dave") == nil,
    "W-05. with no popup surface the header Del falls back to a direct delete")
  _G.StaticPopup_Show = nil
end

-- ── W28: W-06 the two pure gaps, and #10 the icon tooltip's unread list ─────
do
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  local M = Win.METRICS
  check(M.META_PART_GAP == 8 and M.TOAST_GAP == 8,
    "W-06. both pure gaps are snapped to the Carbon scale (8 — the between-items step)")
  Win.Bind(rt)
  check(#Win.UnreadTooltipLines() == 0, "#10. no unread, no tooltip lines")
  local names = { "Alice", "Bob", "Cara", "Dale", "Eve", "Finn" }
  for index, name in ipairs(names) do
    local conversation = addConversation(world, "wow::WOW::" .. string.lower(name),
      { channel = "WOW", displayName = name })
    conversation.lastActivityAt = 1000 + index
    conversation.unreadCount = index
  end
  local lines = Win.UnreadTooltipLines()
  check(#lines == M.ICON_TOOLTIP_UNREAD_MAX + 1,
    "#10. the tooltip lists 4 senders and one summary line (got " .. tostring(#lines) .. ")")
  check(lines[1] == "Finn — 6 unread" and lines[4] == "Cara — 3 unread",
    "#10. the senders are listed in rail order with their counts (got "
      .. tostring(lines[1]) .. " / " .. tostring(lines[4]) .. ")")
  check(lines[5] == "+2 more", "#10. the rest collapse to one +N more line (got "
    .. tostring(lines[5]) .. ")")
  local short = Win.UnreadTooltipLines(2)
  check(#short == 3 and short[3] == "+4 more", "#10. the cap is a parameter (2 -> +4 more)")
  check(Win.UnreadTotal() == 21, "precondition: the badge total is the sum of the counts")
end

-- ── W29 (W-03): a typo'd "+ New" target never persists an empty record ──────
-- Ruth W-03 (major): StartConversationWith called Store.EnsureConversation for
-- ANY parseable name, so one mistyped name left an empty conversation in
-- MightiePackWhisperDB forever — isUnused kept it out of eviction and
-- Retention.IsExpired refuses timestamp-0 records, so nothing ever removed it.
-- Now "+ New" only HOLDS the target for its first line: the store record is
-- created by the first send (SendComposer) or the first incoming whisper
-- (Ingest), and a reload after a name-only start finds nothing in the DB.
do
  local function deepCopy(value)
    if type(value) ~= "table" then
      return value
    end
    local out = {}
    for k, v in pairs(value) do
      out[k] = deepCopy(v)
    end
    return out
  end
  local function countConversations(state)
    local n = 0
    for _ in pairs(state.conversations) do
      n = n + 1
    end
    return n
  end

  local world = freshWorld({ clock = { now = 1798442000 } })
  local Win, rt, W, Store, Ingest = world.Win, world.rt, world.W, world.Store, world.Ingest
  local chatCalls = {}
  rt.chatApi = { SendChatMessage = function(text, chatType, language, target)
    chatCalls[#chatCalls + 1] = { text = text, chatType = chatType, target = target }
  end }
  Win.Bind(rt)
  Win.Show()

  -- 1. A name-only start holds the target and persists nothing.
  local composer = W.composer
  local typoKey = Win.StartConversationWith("Zylophone")
  check(typoKey == "wow::WOW::zylophone",
    "W-03. a typed name resolves to the key its first line would use (got " .. tostring(typoKey) .. ")")
  check(Store.Find(rt.store, typoKey) == nil, "W-03. a name-only start persists NO conversation record")
  check(countConversations(rt.store) == 0, "W-03. the saved conversation table stays empty")
  check(world.character.activeConversationKey == typoKey, "W-03. the held target is the selected thread")
  check(Win.ActiveKey() == typoKey, "W-03. ActiveKey resolves the held target (composer + header follow it)")
  check(#Win.BuildEntries(rt, nil) == 0, "W-03. the rail paints no row for a held target")
  check(W.title:GetText() == "Zylophone",
    "W-03. the header names the held target (got " .. tostring(W.title:GetText()) .. ")")
  check(composer.focused == true, "W-03. the composer takes focus for the held target")

  -- Controls on a held target are safe no-ops: none of them may EnsureConversation
  -- an empty record behind the player's back.
  check(Win.TogglePin() == false and Store.Find(rt.store, typoKey) == nil,
    "W-03. Pin on a held target creates no record and stays unpinned")
  check(Win.MarkReadActive() == false and Store.Find(rt.store, typoKey) == nil,
    "W-03. Mark-Read on a held target creates no record")
  Win.Hide()
  check(Win.Toggle() == true and Store.Find(rt.store, typoKey) == nil,
    "W-03. closing and reopening the window on a held target creates no record")
  check(Win.ActiveKey() == typoKey, "W-03. the held target is still selected after the window reopens")

  -- 2. Reload (the SavedVariables round trip) right after the name-only start:
  -- nothing was written to the account store, so nothing comes back.
  local saved = deepCopy(world.account)
  local reloaded = freshWorld({ accountState = saved, clock = { now = world.clock.now + 10 } })
  check(countConversations(reloaded.rt.store) == 0,
    "W-03. reload after a name-only start: no empty record persists in the DB")
  check(reloaded.Store.Find(reloaded.rt.store, typoKey) == nil,
    "W-03. reload: the typo'd key is not in MightiePackWhisperDB")

  -- 3. A real first send creates the thread, and its echo renders normally.
  composer:SetText("hello there")
  composer.cursor = #"hello there"
  composer:GetScript("OnEnterPressed")(composer)
  check(#chatCalls == 1 and chatCalls[1].target == "Zylophone" and chatCalls[1].text == "hello there",
    "W-03. the first send leaves the gateway for the held target")
  local created = Store.Find(rt.store, typoKey)
  check(created ~= nil, "W-03. the first send creates the conversation record")
  check(created ~= nil and created.displayName == "Zylophone" and created.channel == "WOW",
    "W-03. the created thread carries the held target's name + channel")
  check(Win.PendingTarget(typoKey) == nil, "W-03. the held target retires once the record exists")
  check(Win.ActiveKey() == typoKey, "W-03. the thread stays selected after the send")
  check((composer:GetText() or "") == "", "W-03. a successful first send clears the composer")

  world.clock.now = world.clock.now + 1
  Ingest.Dispatch(rt, "CHAT_MSG_WHISPER_INFORM", whisperArgs("hello there", "Zylophone", 15, "Player-1-8"))
  local echoed = Store.Find(rt.store, typoKey)
  local outCount = 0
  for _, message in ipairs(echoed.messages) do
    if message.direction == "out" and message.text == "hello there" then
      outCount = outCount + 1
    end
  end
  check(outCount == 1, "W-03. the send echo is stored once in the thread it was sent to (got "
    .. tostring(outCount) .. ")")
  local painted = 0
  for _, row in ipairs(Win.TranscriptRows(echoed, Win.CollectClashingBattleTags(rt.store))) do
    if row.direction == "out" and row.text == "hello there" then
      painted = painted + 1
    end
  end
  check(painted == 1, "W-03. the echoed line renders once in the transcript (got " .. tostring(painted) .. ")")

  -- 4. A refused first send leaves no record behind either: the BattleTag has
  -- no resolvable account, Send.Handle refuses, the target stays held.
  local bnKey = Win.StartConversationWith("Ghostie#9999")
  check(bnKey == "bnet::BN::ghostie#9999", "W-03. a BattleTag target keys as BN (got " .. tostring(bnKey) .. ")")
  local bnDraft = Win.PendingTarget(bnKey)
  check(type(bnDraft) == "table" and bnDraft.channel == "BN" and bnDraft.battleTag == "Ghostie#9999",
    "W-03. a BattleTag target is held with its BattleTag")
  check(Store.Find(rt.store, bnKey) == nil, "W-03. a BattleTag target persists nothing yet")
  composer:SetText("anyone there?")
  composer.cursor = #"anyone there?"
  composer:GetScript("OnEnterPressed")(composer)
  check(Store.Find(rt.store, bnKey) == nil, "W-03. a refused first send creates no empty record")
  check(type(Win.PendingTarget(bnKey)) == "table", "W-03. the refused target stays held for the next attempt")
  check((composer:GetText() or "") == "anyone there?", "W-03. a refused send keeps the text in the box")
  check(Win.ActiveKey() == bnKey, "W-03. the refused target stays selected")
  check((Win.SendStatusText(Win.SendStatus(bnKey)) or ""):find("Send unavailable", 1, true) ~= nil,
    "W-03. the refusal is shown under the composer")

  -- 5. A first INGEST creates the thread just the same: a held target that gets
  -- a whisper first lands in its real thread and the draft retires.
  local ingestKey = Win.StartConversationWith("Yolanda")
  check(ingestKey == "wow::WOW::yolanda" and Store.Find(rt.store, ingestKey) == nil,
    "W-03. precondition: Yolanda is held, not persisted")
  world.clock.now = world.clock.now + 1
  Ingest.Dispatch(rt, "CHAT_MSG_WHISPER", whisperArgs("hi from Yolanda", "Yolanda", 21, "Player-1-9"))
  local ingested = Store.Find(rt.store, ingestKey)
  check(ingested ~= nil and #ingested.messages == 1 and ingested.messages[1].text == "hi from Yolanda",
    "W-03. the first incoming whisper creates the held target's thread")
  check(Win.PendingTarget(ingestKey) == nil, "W-03. the held target retires once the line lands")
  check(Win.ActiveKey() == ingestKey, "W-03. the incoming thread is the selected one")

  -- 6. A held target can be dropped without leaving a record (Del / header Del).
  local dropKey = Win.StartConversationWith("Qwerty")
  check(dropKey == "wow::WOW::qwerty" and Store.Find(rt.store, dropKey) == nil,
    "W-03. precondition: Qwerty is held, not persisted")
  check(Win.ConfirmDeleteActive() == true, "W-03. Del drops a held target")
  check(Win.PendingTarget(dropKey) == nil and world.character.activeConversationKey == nil,
    "W-03. dropping the held target clears the draft and the selection")
  check(Store.Find(rt.store, dropKey) == nil, "W-03. dropping a held target persists nothing")

  -- 7. A1 quarantine flow intact while a held target is open: an ambiguous
  -- name still files under quarantine::<name>, and a later qualified whisper
  -- moves those lines onto the real thread (the held target never captures them).
  local worldA1 = freshWorld({ clock = { now = 1798443000 } })
  local WinA, rtA, StoreA, IngestA = worldA1.Win, worldA1.rt, worldA1.Store, worldA1.Ingest
  WinA.Bind(rtA)
  WinA.Show()
  addConversation(worldA1, "wow::WOW::bob-elwynn", { channel = "WOW", displayName = "Bob-Elwynn" })
  addConversation(worldA1, "wow::WOW::bob-stormwind", { channel = "WOW", displayName = "Bob-Stormwind" })
  local bobDraftKey = WinA.StartConversationWith("Bob")
  check(bobDraftKey == "wow::WOW::bob" and StoreA.Find(rtA.store, bobDraftKey) == nil,
    "W-03. an ambiguous short name is held as a draft, not persisted")
  IngestA.Dispatch(rtA, "CHAT_MSG_WHISPER", whisperArgs("who am i", "Bob", 30, "Player-1-2"))
  local quarantine = StoreA.Find(rtA.store, "quarantine::bob")
  check(quarantine ~= nil and quarantine.needsResolution == true and #quarantine.messages == 1,
    "W-03. A1: the ambiguous line still lands in quarantine::bob (needsResolution)")
  IngestA.Dispatch(rtA, "CHAT_MSG_WHISPER", whisperArgs("it's me, Elwynn", "Bob-Elwynn", 31, "Player-1-2"))
  local elwynn = StoreA.Find(rtA.store, "wow::WOW::bob-elwynn")
  check(elwynn ~= nil and #elwynn.messages == 2 and elwynn.messages[1].text == "who am i"
    and elwynn.messages[2].text == "it's me, Elwynn",
    "W-03. A1: the unresolved target that later resolves still lands in its real thread")
  check(StoreA.Find(rtA.store, "quarantine::bob") == nil,
    "W-03. A1: the quarantine thread was retired")
  check(StoreA.Find(rtA.store, bobDraftKey) == nil and type(WinA.PendingTarget(bobDraftKey)) == "table",
    "W-03. A1: the held draft captured nothing and stays a draft")
end

-- ── W30: Item 1 — the transcript well's top and bottom air ──────────────────
-- Jeremy, in client: the first messages in a thread sat against the top edge
-- of the chat box (the well had no top air), and the trailing air was short
-- (Ruth's #450 audit). Both edges now carry TRANSCRIPT_PAD (12, the well's
-- inset rhythm), and the scroll range / bottom pin honour the trailing pad.
do
  local world = freshWorld({ clock = { now = 100000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  local M = Win.METRICS
  Win.Bind(rt)
  local air = addConversation(world, "wow::WOW::airhead", { channel = "WOW", displayName = "Air" })
  for index = 1, 24 do
    air.messages[#air.messages + 1] = {
      id = "a" .. index,
      direction = index % 2 == 0 and "out" or "in",
      kind = "user",
      text = "line " .. index,
      sentAt = 1000 + index,
      playerName = "Air",
    }
  end
  Win.Show()
  Win.Select("wow::WOW::airhead")
  local pool = W.transcriptRows
  local function rowTop(row)
    local _, _, _, _, y = row:GetPoint(1)
    return -(tonumber(y) or 0)
  end
  local viewHeight = W.layout.threadHeight - M.TRANSCRIPT_TOP_CLIP
  local contentHeight = W.transcriptList.child:GetHeight()
  local sp1, sRel1, sRelPt1, sx1, sy1 = W.transcriptList.frame:GetPoint(1)
  local sp2, sRel2, sRelPt2, sx2, sy2 = W.transcriptList.frame:GetPoint(2)
  check(sp1 == "TOPLEFT" and sRel1 == W.transcriptPane and sRelPt1 == "TOPLEFT" and sx1 == 0 and sy1 == -8
    and sp2 == "TOPRIGHT" and sRel2 == W.transcriptPane and sRelPt2 == "TOPRIGHT" and sx2 == 0 and sy2 == -8,
    "W30. transcript ScrollFrame offsets 8px below contactHeaderRule on TOPLEFT and TOPRIGHT")
  check(W.transcriptList.max > 0,
    "W30. precondition: the 24-line thread overflows the well (max " .. tostring(W.transcriptList.max) .. ")")
  check(rowTop(pool[1]) == M.TRANSCRIPT_PAD,
    "W30. the first row starts TRANSCRIPT_PAD below the content top (got "
      .. tostring(rowTop(pool[1])) .. ")")
  local last = pool[24]
  local lastBottom = rowTop(last) + last:GetHeight()
  check(contentHeight - lastBottom == M.TRANSCRIPT_PAD,
    "W30. the content ends TRANSCRIPT_PAD below the last row (got "
      .. tostring(contentHeight - lastBottom) .. ")")
  check(rowTop(pool[1]) == contentHeight - lastBottom,
    "W30. the top air and the bottom air are the same value")
  check(W.transcriptList.max == contentHeight - viewHeight,
    "W30. the scroll range is the padded content (max " .. tostring(W.transcriptList.max)
      .. " vs " .. tostring(contentHeight - viewHeight) .. ")")
  -- At the bottom pin the newest line sits pad above the viewport's foot.
  check(W.transcriptList:GetOffset() == W.transcriptList.max,
    "W30. the thread opens pinned to the bottom")
  local offset = W.transcriptList:GetOffset()
  check((lastBottom - offset) == viewHeight - M.TRANSCRIPT_PAD,
    "W30. at the bottom pin the newest line ends TRANSCRIPT_PAD above the well's foot (got "
      .. tostring(viewHeight - (lastBottom - offset)) .. ")")
  -- Scrolled to the top, the first line sits pad below the viewport's top.
  W.transcriptList:SetOffset(0)
  check(rowTop(pool[1]) - W.transcriptList:GetOffset() == M.TRANSCRIPT_PAD,
    "W30. scrolled to the top, the first line sits TRANSCRIPT_PAD below the well's top")
  W.transcriptList:SetOffset(W.transcriptList.max)
end

-- ── W31: Native BackdropTemplate bubbles & inline cluster avatars ───────────
-- Standalone Whispers renders message bubbles with native WoW BackdropTemplate
-- (WHITE8X8 tinted via SetBackdropColor / SetBackdropBorderColor) — neutral
-- bgBubbleIn + borderSubtle for all incoming senders, bgBubbleOut + borderBubbleOut
-- for outgoing — and inline 24x24 framed cluster avatars on groupStart rows.
do
  local world = freshWorld({ clock = { now = 2000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  local T = world.pkg.Theme
  local M = Win.METRICS
  Win.Bind(rt)
  local conv = addConversation(world, "wow::WOW::rounded", { channel = "WOW", displayName = "Rounded", classTag = "MAGE" })
  conv.messages = {
    { id = "r1", direction = "in", kind = "user", text = "hello there", sentAt = 1500, playerName = "Rounded" },
    { id = "r1b", direction = "in", kind = "user", text = "follow up", sentAt = 1505, playerName = "Rounded" },
    { id = "r2", direction = "out", kind = "user", text = "hi back", sentAt = 1510 },
  }
  Win.Show()
  Win.Select("wow::WOW::rounded")
  local row = W.transcriptRows[1]
  local followRow = W.transcriptRows[2]
  local outRow = W.transcriptRows[3]
  check(row ~= nil and type(row._bubble) == "table", "precondition: row 1 carries its bubble frame")
  check(row._bubblePlate == nil, "W31. legacy single-layer bubble plate is retired")
  local rSurf = row._bubble._roundedSurface
  local oSurf = outRow._bubble._roundedSurface
  check(type(rSurf) == "table" and row._bubble.hasBackdrop ~= true,
    "W31. bubble frame uses rounded 9-slice textures (no WHITE8X8 backdrop)")
  check(M.BUBBLE_CORNER == 6 and rSurf.corner == 6, "W31. bubble corner radius is 6px")
  local fc, bcCount = 0, 0
  for _ in pairs(rSurf.fill or {}) do fc = fc + 1 end
  for _ in pairs(rSurf.border or {}) do bcCount = bcCount + 1 end
  check(fc == 9 and bcCount == 8,
    "W31. rounded surface builds 9 fill slices and 8 border slices (got " .. fc .. "/" .. bcCount .. ")")
  local inR, inG, inB = T.R("bgBubbleIn")
  local bsR, bsG, bsB = T.R("borderSubtle")
  local outR, outG, outB = T.R("bgBubbleOut")
  local bboR, bboG, bboB = T.R("borderBubbleOut")
  local bc = rSurf.fillColor
  local bbc = rSurf.borderColor
  check(bc ~= nil and math.abs(bc[1] - inR) < 0.002 and math.abs(bc[2] - inG) < 0.002
    and math.abs(bc[3] - inB) < 0.002,
    "W31. incoming bubble fill is bgBubbleIn")
  check(bbc ~= nil and math.abs(bbc[1] - bsR) < 0.002 and math.abs(bbc[2] - bsG) < 0.002
    and math.abs(bbc[3] - bsB) < 0.002,
    "W31. incoming bubble border is borderSubtle")
  local obc = oSurf.fillColor
  local obbc = oSurf.borderColor
  check(obc ~= nil and math.abs(obc[1] - outR) < 0.002 and math.abs(obc[2] - outG) < 0.002
    and math.abs(obc[3] - outB) < 0.002,
    "W31. outgoing bubble fill is bgBubbleOut")
  check(obbc ~= nil and math.abs(obbc[1] - bboR) < 0.002 and math.abs(obbc[2] - bboG) < 0.002
    and math.abs(obbc[3] - bboB) < 0.002,
    "W31. outgoing bubble border is borderBubbleOut")
  check(row._text.drawLayer == "OVERLAY",
    "W31. the bubble text stays on OVERLAY (got " .. tostring(row._text.drawLayer) .. ")")
  -- Geometry: shrink-wrap, 72% cap, 12x8 pad, 24x24 cluster avatar, 32px indent.
  local column = W.layout.threadWidth
  check(row._bubble:GetWidth() == Win.BubbleWidth(row._text:GetStringWidth(), column),
    "W31. the bubble still shrink-wraps its text")
  check(row._text:GetWidth() == row._bubble:GetWidth() - 2 * M.BUBBLE_PAD_H,
    "W31. the 12px horizontal padding survives")
  local _, _, _, _, padY = row._text:GetPoint(1)
  check(padY == -M.BUBBLE_PAD_V, "W31. the 8px vertical padding survives")
  local inPoint, _, inRel, inX = row._bubble:GetPoint(1)
  local followPoint, _, _, followX = followRow._bubble:GetPoint(1)
  local outPoint, _, outRel, outX = outRow._bubble:GetPoint(1)
  check(inPoint == "TOPLEFT" and inRel == "TOPLEFT" and inX == M.TRANSCRIPT_PAD + M.BUBBLE_CLUSTER_INDENT,
    "W31. incoming bubble aligns to pad + 32px cluster indent")
  check(followPoint == "TOPLEFT" and followX == inX,
    "W31. follow-up bubble aligns with first bubble's left edge")
  check(outPoint == "TOPRIGHT" and outRel == "TOPRIGHT" and outX == -(M.TRANSCRIPT_PAD + M.BUBBLE_CLUSTER_INDENT),
    "W31. outgoing bubble anchors right at -(pad + 32px)")
  check(row._avatarBox ~= nil and row._avatarBox:GetWidth() == 24 and row._avatarBox:GetHeight() == 24
    and row._avatarBox:IsShown() == true,
    "W31. first incoming bubble shows its 24x24 framed cluster avatar")
  check(followRow._avatarBox ~= nil and followRow._avatarBox:IsShown() == false,
    "W31. follow-up bubble hides the cluster avatar")
  check(outRow._avatarBox ~= nil and outRow._avatarBox:IsShown() == true,
    "W31. first outgoing bubble shows its 24x24 framed cluster avatar")
end

-- ── W32: Item 3 — the class icon beside the name in the rail ────────────────
-- The rail draws the client's own class icon beside the name when the
-- conversation carries a class the client's CLASS_ICON_TCOORDS names. No class
-- known (a Battle.net thread, a saved record from before classes were kept) or
-- a garbage value: no icon at all — no placeholder, never a guessed class, and
-- nothing thrown. Specs the DATA PATH (descriptor -> row -> texture); the
-- pixels are Jeremy's screenshot.
do
  stubClassIconCoords()
  local world = freshWorld({ clock = { now = 3000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  local T = world.pkg.Theme
  local M = Win.METRICS
  Win.Bind(rt)
  local mage = addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice", classTag = "MAGE" })
  mage.lastActivityAt = 2500
  local bn = addConversation(world, "bnet::BN::bob#1234", { channel = "BN", displayName = "Bob#1234", battleTag = "Bob#1234" })
  bn.lastActivityAt = 2400
  local legacy = addConversation(world, "wow::WOW::old", { channel = "WOW", displayName = "Old" })
  legacy.lastActivityAt = 2300
  local junk = addConversation(world, "wow::WOW::junk", { channel = "WOW", displayName = "Junk", classTag = "GARBAGE" })
  junk.lastActivityAt = 2200
  local numJunk = addConversation(world, "wow::WOW::numjunk", { channel = "WOW", displayName = "Numjunk", classTag = 42 })
  numJunk.lastActivityAt = 2100

  -- The descriptor carries the class the record holds (the data path's first leg).
  local entries = {}
  for _, entry in ipairs(Win.BuildEntries(rt, nil)) do entries[entry.key] = entry end
  check(entries["wow::WOW::alice"] ~= nil and entries["wow::WOW::alice"].classTag == "MAGE",
    "W32. the rail entry carries the record's classTag")
  check(entries["bnet::BN::bob#1234"] ~= nil and entries["bnet::BN::bob#1234"].classTag == nil,
    "W32. a Battle.net entry carries no classTag")

  Win.Show()
  Win.Select("wow::WOW::alice")
  local function rowByKey(key)
    for _, row in ipairs(W.railRows or {}) do
      if type(row) == "table" and row._key == key and row:IsShown() == true then
        return row
      end
    end
    return nil
  end
  local aliceRow = rowByKey("wow::WOW::alice")
  local icon = classIconOf(aliceRow)
  check(type(icon) == "table", "W32. the rail row builds its class icon texture")
  check(type(icon) == "table" and icon:IsShown() == true,
    "W32. a record with a stored class shows the class icon")
  check(type(icon) == "table" and icon:GetTexture() == T.tex.classIcon,
    "W32. the icon is the client's class sheet (got " .. tostring(type(icon) == "table" and icon:GetTexture()) .. ")")
  local tc = type(icon) == "table" and icon.texCoord or nil
  check(type(tc) == "table" and tc[1] == 0.25 and tc[2] == 0.5 and tc[3] == 0 and tc[4] == 0.25,
    "W32. the icon is cut at the class's own CLASS_ICON_TCOORDS cell")
  check(type(icon) == "table" and icon:GetWidth() == 30 and icon:GetHeight() == 30,
    "W32. the class icon fills the 32x32 framed avatar box (1px inset)")
  check(type(aliceRow._avatarBox) == "table" and aliceRow._avatarBox:GetWidth() == 32
    and aliceRow._avatarBox:GetHeight() == 32,
    "W32. the rail row carries a 32x32 framed avatar box")
  local ip, _, irel, ix, iy = nil, nil, nil, nil, nil
  if type(icon) == "table" then ip, _, irel, ix, iy = icon:GetPoint(1) end
  check(ip == "TOPLEFT" and irel == "TOPLEFT" and ix == 1 and iy == -1,
    "W32. the icon sits 1px inside its 32x32 avatar box (got " .. tostring(ix) .. ")")
  check(type(aliceRow._avatarInitial) == "table" and aliceRow._avatarInitial:IsShown() == false,
    "W32. monogram initial hides when class icon is shown")
  check(type(aliceRow._presenceDot) == "table" and aliceRow._presenceDot:GetWidth() == 8
    and aliceRow._presenceDot:GetHeight() == 8,
    "W32. the avatar box carries an 8px presence dot")
  local np, _, nrel, nx = aliceRow._name:GetPoint(1)
  check(np == "TOPLEFT" and nrel == "TOPLEFT" and nx == M.ROW_PAD_X + M.ROW_AVATAR_SIZE + M.ROW_AVATAR_GAP,
    "W32. the name clears the 32px avatar box + 8px gap (got " .. tostring(nx) .. ")")

  -- No class known: no icon. Garbage: no icon, nothing thrown.
  local function hiddenRow(key, what)
    local row = rowByKey(key)
    check(row ~= nil, "precondition: " .. what .. " row is painted")
    local tex = classIconOf(row)
    check(type(tex) == "table" and tex:IsShown() == false,
      "W32. " .. what .. " shows no class icon (no placeholder, no guessed class)")
  end
  hiddenRow("bnet::BN::bob#1234", "a Battle.net thread")
  hiddenRow("wow::WOW::old", "a record with no class kept")
  hiddenRow("wow::WOW::junk", "a record with a garbage class token")
  hiddenRow("wow::WOW::numjunk", "a record with a non-string class value")

  -- Pooled rows: the same row that wore Alice's icon must clear it for Bob.
  Win.Select("bnet::BN::bob#1234")
  local bobRow = rowByKey("bnet::BN::bob#1234")
  check(bobRow ~= nil and classIconOf(bobRow) ~= nil and classIconOf(bobRow):IsShown() == false,
    "W32. a pooled row clears the class icon when it is reused for a classless thread")

  -- T.ClassIcon itself: a declared cell answers the sheet + cell; anything
  -- else answers nil (never a guessed class, never a throw).
  local okMage, p, l, rgt, t, b = pcall(T.ClassIcon, "MAGE")
  check(okMage and p == T.tex.classIcon and l == 0.25 and rgt == 0.5 and t == 0 and b == 0.25,
    "W32. T.ClassIcon('MAGE') answers the sheet and the cell")
  local okWar, warAnswer = pcall(T.ClassIcon, "WARRIOR")
  check(okWar and warAnswer ~= nil, "W32. T.ClassIcon resolves every class the client's table names")
  for _, bad in ipairs({ "GARBAGE", "mage", "", 42, false }) do
    local okCall, answer = pcall(T.ClassIcon, bad)
    check(okCall and answer == nil, "W32. T.ClassIcon(" .. tostring(bad) .. ") answers nil, no throw")
  end
  local okNil, nilAnswer = pcall(T.ClassIcon, nil)
  check(okNil and nilAnswer == nil, "W32. T.ClassIcon(nil) answers nil")
  -- A client that does not publish CLASS_ICON_TCOORDS: no icon, no throw.
  clearClassIconCoords()
  local okRefresh = pcall(Win.Refresh)
  Win.Select("wow::WOW::alice")
  local noTableRow = rowByKey("wow::WOW::alice")
  check(okRefresh and noTableRow ~= nil and classIconOf(noTableRow) ~= nil
    and classIconOf(noTableRow):IsShown() == false,
    "W32. without the client's CLASS_ICON_TCOORDS the icon hides and nothing throws")
  -- A malformed cell (not four numbers) is not a guess either.
  _G.CLASS_ICON_TCOORDS = { MAGE = { "nope" } }
  local okJunk = pcall(Win.Refresh)
  local junkCellRow = rowByKey("wow::WOW::alice")
  check(okJunk and junkCellRow ~= nil and classIconOf(junkCellRow) ~= nil
    and classIconOf(junkCellRow):IsShown() == false,
    "W32. a malformed CLASS_ICON_TCOORDS cell draws no icon and throws nothing")
  clearClassIconCoords()
  -- Alice's name is still class-coloured with the icon present.
  stubClassIconCoords()
  Win.Refresh()
  check(aliceRow ~= nil and aliceRow._name.color ~= nil,
    "precondition: the name colour path is untouched")
  clearClassIconCoords()
end

-- ── W33: Standalone Whispers — neutral incoming bubbles, whisperRose outgoing,
--        read receipt above first outgoing bubble, hover grip, 16px/4px pitch ─
do
  local ALL_CLASSES = {
    DEATHKNIGHT = { r = 0.77, g = 0.12, b = 0.23 },
    DEMONHUNTER = { r = 0.64, g = 0.19, b = 0.79 },
    DRUID       = { r = 1.00, g = 0.49, b = 0.04 },
    EVOKER      = { r = 0.20, g = 0.58, b = 0.50 },
    HUNTER      = { r = 0.67, g = 0.83, b = 0.45 },
    MAGE        = { r = 0.25, g = 0.78, b = 0.92 },
    MONK        = { r = 0.00, g = 1.00, b = 0.59 },
    PALADIN     = { r = 0.96, g = 0.55, b = 0.73 },
    PRIEST      = { r = 1.00, g = 1.00, b = 1.00 },
    ROGUE       = { r = 1.00, g = 0.96, b = 0.41 },
    SHAMAN      = { r = 0.00, g = 0.44, b = 0.87 },
    WARLOCK     = { r = 0.58, g = 0.51, b = 0.79 },
    WARRIOR     = { r = 0.78, g = 0.61, b = 0.43 },
  }
  _G.RAID_CLASS_COLORS = ALL_CLASSES
  local world = freshWorld({ clock = { now = 2100 } })
  local Win, rt, W = world.Win, world.rt, world.W
  local T = world.pkg.Theme
  local M = Win.METRICS
  rt.localPlayerClassTag = "WARRIOR"
  Win.Bind(rt)

  local function near3(tint, r, g, b, what)
    check(tint ~= nil and math.abs(tint[1] - r) < 0.002 and math.abs(tint[2] - g) < 0.002
      and math.abs(tint[3] - b) < 0.002, what)
  end

  local alice = addConversation(world, "wow::WOW::w33alice", {
    channel = "WOW", displayName = "Alice", classTag = "MAGE",
  })
  alice.messages = {
    { id = "a1", direction = "in", kind = "user", text = "in from a mage", sentAt = 100, playerName = "Alice" },
    { id = "a2", direction = "out", kind = "user", text = "out from me", sentAt = 110 },
    { id = "a3", direction = "in", kind = "user", text = "now a priest", sentAt = 120, playerName = "Alice", classTag = "PRIEST" },
    { id = "a4", direction = "out", kind = "user", text = "own class wins", sentAt = 130, senderClassTag = "PALADIN" },
  }

  Win.Show()
  Win.Select("wow::WOW::w33alice")
  local pool = W.transcriptRows
  local inR, inG, inB = T.R("bgBubbleIn")
  local bsR, bsG, bsB = T.R("borderSubtle")
  local outR, outG, outB = T.R("bgBubbleOut")
  local bboR, bboG, bboB = T.R("borderBubbleOut")
  for i = 1, 4 do
    check(type(pool[i]._bubble._roundedSurface) == "table" and pool[i]._bubble.hasBackdrop ~= true,
      "W33. row " .. i .. " bubble uses rounded 9-slice surface")
  end
  -- Incoming bubbles stay neutral bgBubbleIn regardless of sender class;
  -- class color stays strictly on the sender name.
  near3(pool[1]._bubble._roundedSurface.fillColor, inR, inG, inB,
    "W33. incoming MAGE bubble uses neutral bgBubbleIn fill")
  near3(pool[1]._bubble._roundedSurface.borderColor, bsR, bsG, bsB,
    "W33. incoming MAGE bubble uses borderSubtle stroke")
  near3(pool[3]._bubble._roundedSurface.fillColor, inR, inG, inB,
    "W33. incoming PRIEST bubble uses neutral bgBubbleIn fill")
  local mageR, mageG, mageB = ALL_CLASSES.MAGE.r, ALL_CLASSES.MAGE.g, ALL_CLASSES.MAGE.b
  check(pool[1]._sender.color ~= nil and math.abs(pool[1]._sender.color[1] - mageR) < 0.01
    and math.abs(pool[1]._sender.color[2] - mageG) < 0.01
    and math.abs(pool[1]._sender.color[3] - mageB) < 0.01,
    "W33. incoming sender name carries the MAGE class color")
  -- Outgoing bubbles use rich whisperRose bgBubbleOut + borderBubbleOut.
  near3(pool[2]._bubble._roundedSurface.fillColor, outR, outG, outB,
    "W33. outgoing bubble uses bgBubbleOut")
  near3(pool[2]._bubble._roundedSurface.borderColor, bboR, bboG, bboB,
    "W33. outgoing bubble uses borderBubbleOut")
  near3(pool[4]._bubble._roundedSurface.fillColor, outR, outG, outB,
    "W33. second outgoing bubble also uses bgBubbleOut")

  -- Every class on incoming still gets neutral bgBubbleIn.
  for name in pairs(ALL_CLASSES) do
    local cKey = "wow::WOW::cls_" .. string.lower(name)
    local cConv = addConversation(world, cKey, { channel = "WOW", displayName = name, classTag = name })
    cConv.messages = { { id = "m_" .. name, direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = name } }
    Win.Select(cKey)
    local bc = W.transcriptRows[1]._bubble._roundedSurface.fillColor
    check(bc ~= nil and math.abs(bc[1] - inR) < 0.002 and math.abs(bc[2] - inG) < 0.002
      and math.abs(bc[3] - inB) < 0.002,
      "W33. incoming " .. name .. " bubble stays neutral bgBubbleIn (no class fill)")
  end
  Win.Select("wow::WOW::w33alice")
  local textR, textG, textB = T.R("whisperTextPrimary")
  check(pool[1]._text.color ~= nil and math.abs(pool[1]._text.color[1] - textR) < 0.002
    and math.abs(pool[1]._text.color[2] - textG) < 0.002
    and math.abs(pool[1]._text.color[3] - textB) < 0.002,
    "W33. bubble text wears whisperTextPrimary")

  -- ── Resize grip: hover-only 16px corner glyph tinted whisperTextMuted ─────
  local grip = W.grip
  check(grip ~= nil and grip:GetWidth() == M.GRIP_SIZE and grip:GetHeight() == M.GRIP_SIZE
    and M.GRIP_SIZE == 16, "W33. the grip is a 16px hit box")
  check(grip.backdrop ~= nil and grip.backdrop.edgeFile == nil,
    "W33. the grip has NO square outline (no edgeFile)")
  check(grip.backdropBorderColor == nil, "W33. the grip paints no border colour")
  check(grip.backdropColor ~= nil and grip.backdropColor[4] == 0,
    "W33. the grip's hit box is invisible at rest")
  local glyph = W.gripGlyph
  check(type(glyph) == "table", "W33. the grip carries its corner glyph")
  check(glyph:GetTexture() == T.WhispersMediaPath("whisper-grip.tga"),
    "W33. the grip glyph is the whisper-grip mask (got " .. tostring(glyph:GetTexture()) .. ")")
  check(glyph:GetDrawLayer() == "ARTWORK", "W33. the glyph draws on ARTWORK")
  local tmR, tmG, tmB = T.R("whisperTextMuted")
  check(glyph.vertexColor ~= nil and math.abs(glyph.vertexColor[1] - tmR) < 0.002
    and math.abs(glyph.vertexColor[2] - tmG) < 0.002
    and math.abs(glyph.vertexColor[3] - tmB) < 0.002,
    "W33. the grip glyph is tinted whisperTextMuted")
  check(glyph:IsShown() == false, "W33. the grip glyph is hidden at rest (hover-only)")
  grip:GetScript("OnEnter")(grip)
  check(glyph:IsShown() == true, "W33. hovering the grip reveals the glyph")
  grip:GetScript("OnLeave")(grip)
  check(glyph:IsShown() == false, "W33. leaving the grip hides the glyph again")
  check(type(grip:GetScript("OnMouseDown")) == "function" and type(grip:GetScript("OnMouseUp")) == "function",
    "W33. the grip's drag scripts are intact")

  -- ── Header timestamp is whisperTextMuted; Seen sage line sits ABOVE first outgoing bubble
  local tcol = pool[1]._time.color
  check(pool[1]._time:IsShown() == true and tcol ~= nil
    and math.abs(tcol[1] - tmR) < 0.002 and math.abs(tcol[4] - 1) < 0.002,
    "W33. a painted group time wears whisperTextMuted")
  check(pool[1]._sender.color ~= nil and pool[1]._sender.color[4] == 1,
    "W33. the sender name keeps full strength beside the time")
  -- Unread outgoing cluster omits Seen.
  check(pool[4]._seen:IsShown() == false and pool[4]._seen:GetText() == "",
    "W33. unread outgoing cluster omits Seen label")
  -- Read outgoing cluster (a2, before reply a3) renders muted sage 'Seen '
  -- above its first bubble; unanswered outgoing cluster (a4, after a3) omits it.
  alice.lastIncomingAt = 135
  Win.Refresh()
  local sR = T.R("statusSeen")
  local seenRow = pool[2]
  check(seenRow._seen:IsShown() == true and seenRow._seen:GetText() == "Seen "
    and seenRow._seen.color ~= nil and math.abs(seenRow._seen.color[1] - sR) < 0.002
    and seenRow._seen.color[4] == 1,
    "W33. read receipt renders 'Seen ' in statusSeen above the answered outgoing bubble")
  check(seenRow._sender:GetText() == " \194\183 You",
    "W33. outgoing cluster header suffix is ' · You'")
  check(pool[4]._seen:IsShown() == false and pool[4]._seen:GetText() == "",
    "W33. unanswered outgoing cluster after last reply omits Seen label")

  -- ── Viewport insets & message rhythm: 16px pad, 4px intra / 16px inter ───
  check(M.TRANSCRIPT_PAD == 16 and M.BUBBLE_GAP == 16 and M.BUBBLE_GAP_IN_GROUP == 4,
    ("W33. Carbon rhythm is 16 pad / 4 in-group / 16 between clusters (got %s / %s / %s)")
      :format(tostring(M.TRANSCRIPT_PAD), tostring(M.BUBBLE_GAP_IN_GROUP), tostring(M.BUBBLE_GAP)))
  _G.RAID_CLASS_COLORS = nil
end

-- ── W34: Layout B — the migration seam, the shell, the states (Rev 2 §2.5 etc.) ──
do
  local world = freshWorld()
  local Win, rt, W = world.Win, world.rt, world.W
  local T = world.pkg.Theme
  local M = Win.METRICS
  local function near(a, b)
    return a ~= nil and math.abs(a - b) < 0.002
  end
  local function rgb(name)
    local r, g, b = T.R(name)
    return { r, g, b }
  end
  -- (1) The defaults table seeds NO railOpen / layoutVersion, so the fill can
  -- never defeat the migration (§2.5 order of operations).
  local defaults = world.W.CHARACTER_DEFAULTS.window
  check(defaults.railOpen == nil and defaults.layoutVersion == nil,
    "W34. CHARACTER_DEFAULTS.window seeds no railOpen / layoutVersion (the migration is the only writer)")
  check(defaults.width == 760 and defaults.height == 520
    and defaults.contactsWidth == nil and defaults.contactsCollapsed == nil,
    "W34. the window defaults are width 760 (open rail) / height 520, no old pane fields")
  local filled = world.W.FillCharacterDefaults({})
  check(filled.window.railOpen == nil and filled.window.layoutVersion == nil
    and filled.window.width == 760,
    "W34. FillCharacterDefaults (fill-only-nil) still leaves railOpen / layoutVersion nil")
  local migrated = Win.NormalizeWindowState(filled.window, 1080)
  check(migrated == filled.window and migrated.railOpen == true
    and migrated.layoutVersion == 3 and migrated.width == 760,
    "W34. NormalizeWindowState mutates in place and lands a fresh fill on railOpen true / 760 / v3")
  check(Win.NormalizeWindowState(migrated, 1080).width == 760 and migrated.layoutVersion == 3,
    "W34. the migration is idempotent (a v3 table is only re-clamped)")
  -- An old 900 is RESET to the standalone default, never clamped to the width cap.
  local old = Win.NormalizeWindowState({
    anchorPoint = "TOPLEFT", relativePoint = "TOPLEFT", x = 12, y = -34,
    width = 900, height = 560, contactsWidth = 300, contactsCollapsed = false,
  }, 1080)
  check(old.width == 760 and old.railOpen == true and old.layoutVersion == 3
    and old.contactsWidth == nil and old.contactsCollapsed == nil,
    "W34. an old 900px two-pane window RESETS to 760, rail open, v3")
  check(old.anchorPoint == "TOPLEFT" and old.x == 12 and old.y == -34,
    "W34. the saved anchor and offsets are kept through the migration")
  local oldCollapsed = Win.NormalizeWindowState({
    width = 900, height = 560, contactsWidth = 300, contactsCollapsed = true,
  }, 1080)
  check(oldCollapsed.width == 539 and oldCollapsed.railOpen == false,
    "W34. an old collapsed (46px strip) window lands on railOpen false / 539")
  -- Write-back throws on nothing, whatever a hand-edited save holds.
  local cases = {
    { { width = "abc", height = "xyz" }, 760 },
    { { width = 0 / 0, height = 0 / 0 }, 760 },
    { { width = -5, height = -5 }, 760 },
    { { width = math.huge, height = math.huge }, 760 },
    { { width = {}, height = {} }, 760 },
    { { width = 1400, height = 900, layoutVersion = 3, railOpen = true }, 1200 },
    { { width = 100, height = 100, layoutVersion = 3, railOpen = false }, 379 },
  }
  for i, case in ipairs(cases) do
    local ok, state = pcall(Win.NormalizeWindowState, case[1], 1080)
    check(ok and type(state) == "table" and state.width == case[2],
      "W34. NormalizeWindowState survives a garbage save (case " .. i .. ": width "
        .. tostring(ok and state.width or "threw") .. ")")
  end
  local okNil, nilState = pcall(Win.NormalizeWindowState, nil, 1080)
  check(okNil and type(nilState) == "table" and nilState.railOpen == true
    and nilState.width == 760, "W34. NormalizeWindowState(nil) returns the fresh standalone state")
  -- The 85 % cap is UI units from UIParent:GetHeight().
  local capped = Win.NormalizeWindowState({ width = 760, height = 1000, railOpen = true, layoutVersion = 3 }, 768)
  check(capped.height == math.floor(768 * 0.85),
    "W34. the height clamps to 85% of the screen height handed in (652 at 768)")

  -- (2) The Enable order: step 3a migrates the RAW table before the defaults
  -- fill can write a nil over it (the B1 fix).
  local src = readFile(root .. "/MightiePack/Modules/Whispers/Core.lua") or ""
  local iSeed = src:find("W.SeedAccountStore(account)", 1, true)
  local iMigrate = src:find("W.Window.NormalizeWindowState(character.window)", 1, true)
  local iFill = iMigrate and src:find("W.FillCharacterDefaults(character)", iMigrate, true) or nil
  check(iSeed ~= nil and iMigrate ~= nil and iFill ~= nil
    and iSeed < iMigrate and iMigrate < iFill,
    "W34. Core.Enable migrates the raw saved window at step 3a — after SeedAccountStore, before FillCharacterDefaults")

  -- (3) The shell: header, toggle, pill, caption, icon, name, status, menu, close.
  _G.CLASS_ICON_TCOORDS = { MAGE = { 0.25, 0.5, 0, 0.25 }, DEATHKNIGHT = { 0, 0.25, 0, 0.25 },
    SHAMAN = { 0.5, 0.75, 0.25, 0.5 }, DEMONHUNTER = { 0.75, 1, 0.5, 0.75 } }
  _G.RAID_CLASS_COLORS = {
    MAGE = { r = 0.25, g = 0.78, b = 0.92 },
    DEATHKNIGHT = { r = 0.77, g = 0.12, b = 0.23 },
    SHAMAN = { r = 0.0, g = 0.44, b = 0.87 },
    DEMONHUNTER = { r = 0.64, g = 0.19, b = 0.79 },
  }
  local w2 = freshWorld()
  local Win2, rt2, W2 = w2.Win, w2.rt, w2.W
  Win2.Bind(rt2)
  Win2.Show()
  check(W2.railToggle ~= nil and W2.railToggle:GetWidth() == M.HEADER_TOGGLE_WIDTH
    and W2.railToggle:GetHeight() == M.UTIL_BTN_SIZE,
    "W34. the rail toggle is a 20x20 GhostButton in the top utility bar")
  local tp, trel = W2.railToggle:GetPoint(1)
  check(tp == "LEFT" and trel == W2.header,
    "W34. the toggle sits in the top bar's left utility cluster")
  check(W2.closeBtn:GetWidth() == M.BUTTON_CLOSE_WIDTH and W2.closeBtn:GetHeight() == M.BUTTON_CLOSE_WIDTH,
    "W34. the close x is a single 22x22 framed button")
  check(W2.menuBtn == nil and W2.threadMenu == nil,
    "W34. the header menu button and its dropdown are gone (Parity Card 1: the right-click menu)")
  check(W2.closeBtn:GetText() == M.GLYPH_CLOSE, "W34. the close x keeps the ASCII glyph")
  local cp, crel, crelPoint, cx, cy = W2.closeBtn:GetPoint(1)
  check(cp == "RIGHT" and crel == W2.header and cx == -M.HEADER_PAD_X and cy == 0,
    "W34. the close x is at the top bar's right edge, vertically centred")
  check(W2.closeBtn._faces == Win2.BUTTON_FACES.close
    and type(W2.closeBtn._roundedSurface) == "table"
    and near(W2.closeBtn._roundedSurface.fillColor[1], rgb("crimsonBg")[1])
    and near(W2.closeBtn._roundedSurface.borderColor[1], rgb("borderFrame")[1]),
    "W34. the close x is Home's rounded crimson/gold button (crimsonBg + borderFrame + hearthCream)")
  check(W2.headerBadge == nil, "W34. (Uses MP)/(Invite) text badge is excluded from contact header")
  local lp, lrel, lrelPoint, lx = W2.title:GetPoint(1)
  check(lp == "LEFT" and lrel == W2.contactHeader and lx == M.CONTACT_HEADER_PAD_X,
    "W34. with no thread selected the contact header title sits at pad left inside contactHeader")
  check(W2.title:GetText() == "Whispers" and near(W2.title.color[1], rgb("goldEyebrow")[1]),
    "W34. the no-thread title reads \"Whispers\" in goldEyebrow")
  check(W2.title.size == M.HEADER_TITLE_SIZE + 2,
    "W34. the header title takes the pack's heading face (size +2 — got " .. tostring(W2.title.size) .. ")")
  -- Contact header geometry at 539 column width: groupRight = 539 - 16 = 523.
  check(W2.headerLayout.groupRight == 523,
    "W34. groupRight at 539 column is 523 — got " .. tostring(W2.headerLayout.groupRight))
  -- A thread: 36x36 framed class avatar + name in the class colour (MAGE passes the floor).
  local alice = addConversation(w2, "wow::WOW::alice", {
    channel = "WOW", displayName = "Alice", classTag = "MAGE",
    activeStatus = { eventName = "CHAT_MSG_AFK" },
  })
  alice.messages = { { id = "b1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Alice" } }
  Win2.Select("wow::WOW::alice")
  check(W2.title:GetText() == "Alice", "W34. the thread header names the open contact")
  local mG, mR, mB = T.ClassColor("MAGE")
  check(near(W2.title.color[1], mG) and near(W2.title.color[2], mR),
    "W34. a class colour that clears 4.5:1 paints the header name (MAGE)")
  check(W2.headerAvatarBox:IsShown() == true and W2.headerAvatarBox:GetWidth() == M.CONTACT_AVATAR_SIZE,
    "W34. the 36x36 framed avatar draws in the contact header")
  check(W2.headerClassIcon:IsShown() == true,
    "W34. the class icon draws inside the 36x36 framed avatar")
  local np, nrel, nrelPoint, nx = W2.title:GetPoint(1)
  check(np == "LEFT" and nx == M.CONTACT_HEADER_PAD_X + M.CONTACT_AVATAR_SIZE + M.CONTACT_AVATAR_GAP,
    "W34. the name starts 12px after the 36x36 avatar box")
  local hl = W2.headerLayout
  check(hl.groupRight == 523 and hl.nameLeft == M.CONTACT_HEADER_PAD_X + M.CONTACT_AVATAR_SIZE + M.CONTACT_AVATAR_GAP,
    "W34. contact header layout tracks columnWidth 539")
  check(hl.nameLeft + hl.nameWidth <= hl.noteRight,
    "W34. the name cannot collide with the Invite button")
  check(W2.headerStatus:IsShown() == false and W2.headerStatus:GetText() == "",
    "W34. legacy headerStatus badge slot stays hidden in contact header")
  -- §5.2: the class-colour floor — DK / Shaman / DH fall back to whisperTextPrimary.
  for _, tag in ipairs({ "DEATHKNIGHT", "SHAMAN", "DEMONHUNTER" }) do
    local conv = addConversation(w2, "wow::WOW::" .. string.lower(tag), {
      channel = "WOW", displayName = "C" .. tag, classTag = tag,
    })
    conv.messages = { { id = "x" .. tag, direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "x" } }
    Win2.Select(conv.conversationKey)
    check(Win2.ClassHeaderColor(tag) == nil,
      "W34. §5.2: " .. tag .. " falls under 4.5:1 on bgHeader — no class colour")
    check(near(W2.title.color[1], rgb("whisperTextPrimary")[1]),
      "W34. §5.2: the " .. tag .. " header name falls back to whisperTextPrimary")
    check(W2.headerClassIcon:IsShown() == true,
      "W34. §5.2: the class icon still carries the " .. tag .. " class")
  end
  check(Win2.ClassHeaderColor("MAGE") ~= nil, "W34. §5.2: MAGE clears the floor")
  check(Win2.ClassHeaderColor("GARBAGE") == nil, "W34. §5.2: an unknown class is no class colour")
  -- A classless thread: no class icon (monogram initial shown), whisperTextPrimary name.
  local bnet = addConversation(w2, "wow::BN::bnet#1", { channel = "BN", displayName = "Bnet" })
  bnet.messages = { { id = "bn1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Bnet" } }
  Win2.Select(bnet.conversationKey)
  check(W2.headerClassIcon:IsShown() == false and W2.headerAvatarInitial:IsShown() == true,
    "W34. a classless thread shows the monogram initial instead of a class icon")
  check(near(W2.title.color[1], rgb("whisperTextPrimary")[1]), "W34. a classless thread's name is whisperTextPrimary")

  -- (4) The toggle pill = UnreadTotal() while the rail is closed; hidden at 0
  -- and hidden while the rail is open (the rows carry it).
  check(W2.togglePill:IsShown() == false, "W34. no pill at zero unread")
  local carol = addConversation(w2, "wow::WOW::carol", { channel = "WOW", displayName = "Carol" })
  carol.unreadCount = 3
  local dave = addConversation(w2, "wow::WOW::dave", { channel = "WOW", displayName = "Dave" })
  dave.unreadCount = 2
  -- These arrive while the rail is open: the ingest path snapshots them (a
  -- rail already open is never "auto-opened").
  Win2.RequestRefresh("ingest")
  Win2.Flush()
  check(W2.togglePill:IsShown() == false,
    "W34. the pill hides while the rail is open (the rows carry the counts)")
  Win2.SetRailOpen(false, "toggle")
  check(W2.togglePill:IsShown() == true and W2.togglePillText:GetText() == tostring(Win2.UnreadTotal())
    and Win2.UnreadTotal() == 5,
    "W34. the toggle pill counts Win.UnreadTotal() (5) while the rail is closed")
  check(W2.togglePill:GetHeight() == 16 and near(W2.togglePill.backdropColor[1], rgb("whisperRose")[1]),
    "W34. the pill is 16px tall, whisperRose, panelDeep text (the medallion badge's recipe)")
  check(W2.transcriptPane:GetWidth() == 539 and W2.contactsPane:IsShown() == false,
    "W34. the closed rail leaves the column the full 539")
  Win2.MarkAllRead()
  Win2.Refresh()
  check(W2.togglePill:IsShown() == false, "W34. the pill hides again once the unread is drained")

  -- (5) The rail's auto-open (§2.3): closed + new unread on another thread
  -- opens it; deferred in combat lockdown and restored on PLAYER_REGEN_ENABLED;
  -- a deliberate collapse is honoured until the next NEW unread.
  local w3 = freshWorld()
  local Win3, rt3, W3, Store3 = w3.Win, w3.rt, w3.W, w3.Store
  Win3.Bind(rt3)
  local t1 = addConversation(w3, "wow::WOW::t1", { channel = "WOW", displayName = "T1" })
  t1.messages = { { id = "m1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "T1" } }
  local t2 = addConversation(w3, "wow::WOW::t2", { channel = "WOW", displayName = "T2" })
  t2.messages = { { id = "m2", direction = "in", kind = "user", text = "yo", sentAt = 100, playerName = "T2" } }
  Win3.Show()
  Win3.Select("wow::WOW::t1")
  Win3.SetRailOpen(false, "toggle")
  check(W3.layout.railOpen == false, "precondition: the rail is deliberately closed")
  -- A refresh with nothing new does NOT re-open a deliberate collapse.
  Win3.Refresh()
  check(W3.layout.railOpen == false, "W34. a deliberate collapse is honoured by a plain refresh")
  -- New unread on ANOTHER thread: the rail opens.
  t2.unreadCount = 1
  Win3.RequestRefresh("ingest")
  check(W3.layout.railOpen == true,
    "W34. a new unread on another thread auto-opens the rail (same railOpen boolean)")
  Win3.SetRailOpen(false, "toggle")
  -- Combat: the delta is held, not lost. Lock through the runtime's own guard.
  rt3.isChatLocked = function() return true end
  t2.unreadCount = 2
  Win3.RequestRefresh("ingest")
  check(W3.layout.railOpen == false, "W34. no rail auto-open in combat lockdown")
  check(W3.togglePill:IsShown() == true,
    "W34. the locked unread still counts on the toggle pill")
  -- Regen enabled: the unlocked watcher marks dirty and the check runs (the
  -- deferred Flush paints). Still locked, nothing happens.
  local cf = W3._combatFrame
  check(type(cf) == "table" and cf._registered ~= nil and cf._registered.PLAYER_REGEN_ENABLED == true,
    "W34. the combat watcher also listens for PLAYER_REGEN_ENABLED")
  cf:GetScript("OnEvent")(cf, "PLAYER_REGEN_ENABLED")
  check(W3.layout.railOpen == false,
    "W34. PLAYER_REGEN_ENABLED while still locked opens nothing")
  rt3.isChatLocked = function() return false end
  cf:GetScript("OnEvent")(cf, "PLAYER_REGEN_ENABLED")
  check(W3.layout.railOpen == true,
    "W34. after combat the regen-enabled check opens the rail for the unread still waiting")
  Win3.Flush()
  -- Drain: if the unread is gone by regen, nothing opens.
  Win3.SetRailOpen(false, "toggle")
  t2.unreadCount = 3
  rt3.isChatLocked = function() return true end
  Win3.RequestRefresh("ingest")
  rt3.isChatLocked = function() return false end
  Store3.MarkRead(rt3.store, "wow::WOW::t2")
  cf:GetScript("OnEvent")(cf, "PLAYER_REGEN_ENABLED")
  Win3.Flush()
  check(W3.layout.railOpen == false,
    "W34. queued unread that drained in the meantime opens nothing (no separate queue)")

  -- (6) Tab semantics (§2.2) + card t_a024985e (Jeremy's live report, Dec 28
  -- 2026): a Whispers EditBox that holds focus CONSUMES every key. The Tab
  -- hook used to call SetPropagateKeyboardInput(true) on every non-TAB key, so
  -- a digit typed in the composer also reached the action-bar bindings ("1900"
  -- / "2 stacks" cast spells mid-combat) and the combat early-return left that
  -- true in place. Propagation is now only ever set FALSE — at creation, on
  -- focus gained, on focus lost and on every key, TAB included — TAB is
  -- swallowed ONLY inside a Whispers EditBox, never stolen unfocused, and
  -- combat never touches the protected setter.
  local w4 = freshWorld()
  local Win4, rt4, W4 = w4.Win, w4.rt, w4.W
  Win4.Bind(rt4)
  Win4.Show()
  local composer4 = W4.composer
  local before = W4.layout.railOpen
  local armedTrue = 0
  local basePropagate4 = composer4.SetPropagateKeyboardInput
  function composer4:SetPropagateKeyboardInput(flag)
    if flag then armedTrue = armedTrue + 1 end
    basePropagate4(self, flag)
  end
  check(composer4:GetPropagateKeyboardInput() == false and armedTrue == 0,
    "W34. the composer is created with keyboard propagation OFF — never armed")
  composer4.focused = true
  composer4:GetScript("OnEditFocusGained")(composer4)
  check(composer4:GetPropagateKeyboardInput() == false,
    "W34. focus gained on the composer leaves propagation OFF")
  -- A digit-heavy message: every key is consumed by the box — a digit types
  -- text and never reaches the action bar — and none of them touches the rail.
  local typedCalls = composer4.propagateCalls or 0
  for _, key in ipairs({ "1", "9", "0", "0", "2", "SPACE", "A" }) do
    composer4:GetScript("OnKeyDown")(composer4, key)
    check(composer4:GetPropagateKeyboardInput() == false,
      "W34. key " .. key .. " typed in the focused composer does not propagate (no action-bar cast)")
  end
  check(armedTrue == 0 and (composer4.propagateCalls or 0) >= typedCalls + 7,
    "W34. every typed key re-asserts propagation OFF; true is never passed")
  check(W4.layout.railOpen == before,
    "W34. typing a digit-heavy string leaves the rail alone")
  composer4:GetScript("OnKeyDown")(composer4, "TAB")
  check(W4.layout.railOpen ~= before and composer4.focused == true,
    "W34. Tab inside the focused composer toggles the rail and keeps the focus")
  check(composer4:GetPropagateKeyboardInput() == false,
    "W34. the Tab press is swallowed (propagation OFF for that press)")
  composer4:GetScript("OnKeyDown")(composer4, "B")
  check(composer4:GetPropagateKeyboardInput() == false and armedTrue == 0,
    "W34. the next key stays consumed — nothing re-arms propagation after Tab")
  -- Focus loss: the flag is re-asserted OFF and never restored to true (a
  -- restored true would survive a combat re-focus, where the protected setter
  -- may not be called, and cast spells again) — a stale true is impossible.
  composer4.focused = false
  composer4:GetScript("OnEditFocusLost")(composer4)
  check(composer4:GetPropagateKeyboardInput() == false and armedTrue == 0,
    "W34. focus lost leaves propagation OFF — a stale true is impossible")
  -- Unfocused: the frame's handler ignores TAB entirely.
  local railBefore = W4.layout.railOpen
  check(W4.frame:GetScript("OnKeyDown") ~= nil, "precondition: the frame keeps its Esc handler")
  W4.frame:GetScript("OnKeyDown")(W4.frame, "TAB")
  check(W4.layout.railOpen == railBefore and W4.frame:IsShown(),
    "W34. Tab on the unfocused window is the game's targeting key — nothing changes")
  -- Combat: the handler does nothing and never calls the protected setter, and
  -- the flag is already OFF so a mid-combat keystroke finds nothing to leak.
  local callsBefore = composer4.propagateCalls or 0
  _G.InCombatLockdown = function() return true end
  composer4.focused = true
  composer4:GetScript("OnEditFocusGained")(composer4)
  composer4:GetScript("OnKeyDown")(composer4, "1")
  composer4:GetScript("OnKeyDown")(composer4, "TAB")
  composer4:GetScript("OnEditFocusLost")(composer4)
  check((composer4.propagateCalls or 0) == callsBefore,
    "W34. in combat the Tab handler makes no SetPropagateKeyboardInput call")
  check(composer4:GetPropagateKeyboardInput() == false and armedTrue == 0,
    "W34. in combat the flag is consumed and stays consumed")
  _G.InCombatLockdown = nil
  -- The other two Whispers EditBoxes carry the same consumed keyboard: the
  -- rail search box and the new-target entry (they share onEditKeyDown).
  for _, pair in ipairs({ { W4.searchBox, "search box" }, { W4.newTargetEntry, "new-target entry" } }) do
    local box, label = pair[1], pair[2]
    check(type(box) == "table", "precondition: the " .. label .. " exists")
    local boxArmed = 0
    local baseProp = box.SetPropagateKeyboardInput
    function box:SetPropagateKeyboardInput(flag)
      if flag then boxArmed = boxArmed + 1 end
      baseProp(self, flag)
    end
    check(type(box:GetScript("OnKeyDown")) == "function"
        and type(box:GetScript("OnEditFocusGained")) == "function"
        and type(box:GetScript("OnEditFocusLost")) == "function",
      "W34. the " .. label .. " carries the Tab hook and both focus handlers")
    check(box:GetPropagateKeyboardInput() == false and boxArmed == 0,
      "W34. the " .. label .. " is created with propagation OFF")
    box.focused = true
    box:GetScript("OnEditFocusGained")(box)
    local railNow = W4.layout.railOpen
    box:GetScript("OnKeyDown")(box, "1")
    box:GetScript("OnKeyDown")(box, "TAB")
    check(box:GetPropagateKeyboardInput() == false and boxArmed == 0,
      "W34. the " .. label .. " consumes digits and Tab — true is never passed")
    check(W4.layout.railOpen ~= railNow,
      "W34. Tab in the focused " .. label .. " still toggles the rail")
    box.focused = false
    box:GetScript("OnEditFocusLost")(box)
    check(box:GetPropagateKeyboardInput() == false and boxArmed == 0,
      "W34. the " .. label .. " stays consumed after focus loss")
  end

  -- (7) Parity Card 1: the rail row's hover strip is GONE; a right-click opens
  -- the contact context menu for that row's key, and the menu's conversation
  -- rows act on it through the store. A held draft's menu carries one row:
  -- "Discard draft" (danger).
  local w5 = freshWorld()
  local Win5, rt5, W5, Store5 = w5.Win, w5.rt, w5.W, w5.Store
  Win5.Bind(rt5)
  local e1 = addConversation(w5, "wow::WOW::e1", { channel = "WOW", displayName = "E1" })
  e1.messages = { { id = "e1m", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "E1" } }
  e1.unreadCount = 2
  Win5.Show()
  local row = nil
  for _, r in ipairs(W5.railRows) do
    if type(r) == "table" and r._key == "wow::WOW::e1" then row = r end
  end
  check(row ~= nil and row._strip == nil and row._stripPin == nil and row._stripRead == nil
    and row._stripDel == nil,
    "W34. a rail row builds NO action strip (Parity Card 1)")
  check(row._badge:IsShown() == true, "precondition: the unread pill shows at rest")
  row:GetScript("OnEnter")(row)
  check(row._badge:IsShown() == true,
    "W34. hovering a row no longer hides its unread pill (there is no strip to cover it)")
  row:GetScript("OnLeave")(row)
  -- Right-click the row: the menu's conversation rows act on THAT row's key.
  local seam5 = type(Win5.OpenContextMenu) == "function" and type(W5.contextMenu) == "table"
    and type(row) == "table" and type(row.GetScript) == "function"
    and row:GetScript("OnMouseDown") ~= nil
  check(seam5, "W34. the row right-click seam exists (Parity Card 1)")
  if seam5 then
  row:GetScript("OnMouseDown")(row, "RightButton")
  check(W5.contextMenu:IsOpen() == true, "W34. right-clicking the row opens the context menu")
  local rowMenu = W5.contextMenu.rows
  -- Moderation adds three block rows after Ignore, so Mark read is row 8 and
  -- Pin to top is row 9 (B-03: there is no Target row).
  local pinRow5, readRow5 = rowMenu[9], rowMenu[8]
  check(pinRow5 ~= nil and pinRow5:GetText() == "Pin to top" and readRow5:GetText() == "Mark read",
    "W34. an unpinned, unread thread offers Pin to top + Mark read")
  pinRow5:GetScript("OnClick")(pinRow5)
  check(Store5.IsPinned(rt5.store, "wow::WOW::e1") == true, "W34. the menu's Pin pins that row's thread")
  check(W5.contextMenu:IsOpen() == false, "W34. choosing a row closes the menu")
  row:GetScript("OnMouseDown")(row, "RightButton")
  rowMenu = W5.contextMenu.rows
  check(rowMenu[9]:GetText() == "Unpin", "W34. the pinned thread's row now reads Unpin")
  rowMenu[8]:GetScript("OnClick")(rowMenu[8])
  check(e1.unreadCount == 0, "W34. the menu's Mark read marks that row's thread read")
  -- Mark as unread flips the label and the state back.
  row:GetScript("OnMouseDown")(row, "RightButton")
  rowMenu = W5.contextMenu.rows
  check(rowMenu[8]:GetText() == "Mark as unread", "W34. a read thread offers Mark as unread")
  rowMenu[8]:GetScript("OnClick")(rowMenu[8])
  check(e1.unreadCount == 1, "W34. Mark as unread sets the unread count")
  -- A held "+ New" draft: the menu offers only "Discard draft" (danger).
  local draftKey = Win5.StartConversationWith("Newguy")
  check(draftKey ~= nil, "precondition: a held draft target exists")
  check(Win5.OpenContextMenu(draftKey, "header", 300, 500) == true,
    "W34. the context menu opens on a held draft too")
  local draftRows = W5.contextMenu.rows
  check(#draftRows == 1 and draftRows[1]:GetText() == "Discard draft"
    and draftRows[1]._entry.danger == true,
    "W34. a held draft's menu carries one row: Discard draft (danger)")
  draftRows[1]:GetScript("OnClick")(draftRows[1])
  check(W5._draft == nil and Store5.Find(rt5.store, draftKey) == nil,
    "W34. Discard draft drops the held target without persisting a record")
  end

  -- (8) The §2.6 empty-state paints (HOLD fix, card t_46370578): the rail's
  -- "No chats yet" line at zero entries (B1) and the composer's "No chat
  -- selected" placeholder with no active thread (B2).
  local w6 = freshWorld()
  local Win6, rt6, W6 = w6.Win, w6.rt, w6.W
  local function near6(a, b)
    return a ~= nil and b ~= nil and math.abs(a - b) < 0.002
  end
  Win6.Bind(rt6)
  Win6.Show()
  local railEmpty = W6.railEmpty
  check(type(railEmpty) == "table", "W34. B1: the rail builds its empty-state line")
  if type(railEmpty) ~= "table" then
    -- RED on a build without the rail empty state (50d2c21): a stub lets the
    -- pins below each report FAIL instead of aborting the whole spec.
    railEmpty = {
      GetText = function() return "" end, IsShown = function() return false end,
      GetPoint = function() return nil end, GetFrameLevel = function() return -1 end,
      color = {}, justify = nil, size = nil,
    }
  end
  check(railEmpty:GetText() == "No chats yet" and railEmpty:GetText() == Win6.EMPTY_RAIL_TEXT,
    "W34. B1: the rail's empty state reads \"No chats yet\" (§2.6(1)) — got "
      .. tostring(railEmpty:GetText()))
  check(railEmpty.size == M.LABEL_SIZE, "W34. B1: the rail's empty line is 11px")
  local tsr = { T.R("whisperTextSecondary") }
  check(railEmpty.color ~= nil and near6(railEmpty.color[1], tsr[1])
    and near6(railEmpty.color[2], tsr[2]) and near6(railEmpty.color[3], tsr[3]),
    "W34. B1: the rail's empty line is whisperTextSecondary")
  check(railEmpty.justify == "CENTER",
    "W34. B1: the rail's empty line is centred (got " .. tostring(railEmpty.justify) .. ")")
  check(W6.layout.railOpen == true and railEmpty:IsShown() == true,
    "W34. B1: a fresh character (rail open by default, zero conversations) paints \"No chats yet\"")
  local reP, reRel, reRelPoint, reX, reY = railEmpty:GetPoint(1)
  local listTop = M.TAB_BAR_HEIGHT + M.RAIL_DIVIDER + M.SEARCH_TOTAL_HEIGHT
  check(reP == "CENTER" and reRel == W6.contactsPane and reRelPoint == "TOP" and reX == 0
    and near6(reY, -(listTop + W6.layout.contactsListHeight / 2)),
    "W34. B1: the line centres in the rail's list area, below the mode tabs and search row (got "
      .. tostring(reP) .. "/" .. tostring(reRelPoint) .. " " .. tostring(reX) .. ","
      .. tostring(reY) .. ")")
  check(railEmpty:GetFrameLevel() > W6.railList.frame:GetFrameLevel() + 4,
    "W34. B1: the rail's empty line draws above the rail list (and its cue)")

  -- B2: no thread selected → "No chat selected"; a thread → "Enter to send...".
  check(W6.composerPlaceholder:GetText() == "No chat selected"
    and W6.composerPlaceholder:GetText() == Win6.COMPOSER_PLACEHOLDER_NO_THREAD
    and W6.composerPlaceholder:IsShown() == true,
    "W34. B2: with no thread selected the empty composer reads \"No chat selected\" (§2.6(1)) — got "
      .. tostring(W6.composerPlaceholder:GetText()))
  check(W6.composerPlaceholder.size == M.LABEL_SIZE, "W34. B2: the placeholder is 11px")

  -- One conversation: the rail's empty line hides, and selecting the thread
  -- returns the composer to "Enter to send...".
  local gina = addConversation(w6, "wow::WOW::gina", { channel = "WOW", displayName = "Gina" })
  gina.messages = { { id = "g1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Gina" } }
  Win6.Refresh()
  check(railEmpty:IsShown() == false,
    "W34. B1: once the rail has a conversation, \"No chats yet\" hides")
  Win6.Select("wow::WOW::gina")
  check(W6.composerPlaceholder:GetText() == "Enter to send..."
    and W6.composerPlaceholder:GetText() == Win6.COMPOSER_PLACEHOLDER
    and W6.composerPlaceholder:IsShown() == true,
    "W34. B2: with a thread open the placeholder is \"Enter to send...\" — got "
      .. tostring(W6.composerPlaceholder:GetText()))
  -- A closed rail paints no empty line even at zero entries; reopening with
  -- the conversation still there keeps it hidden.
  Win6.SetRailOpen(false, "toggle")
  Win6.Flush()
  check(railEmpty:IsShown() == false, "W34. B1: a closed rail shows no empty line")
  Win6.SetRailOpen(true, "toggle")
  Win6.Flush()
  check(railEmpty:IsShown() == false,
    "W34. B1: reopening the rail with a conversation still paints no empty line")
  -- A vanished thread (deleted elsewhere): ActiveKey() nil → the composer says
  -- "No chat selected" again (§2.6(5)). P2: the per-tab remembered key is the
  -- selection's authority now, so the ghost is written to both places.
  rt6.characterState.activeConversationKey = "wow::WOW::ghost"
  rt6.characterState.activeKeyByTab.whispers = "wow::WOW::ghost"
  Win6.Refresh()
  check(Win6.ActiveKey() == nil
    and W6.composerPlaceholder:GetText() == "No chat selected"
    and W6.composerPlaceholder:IsShown() == true,
    "W34. B2: a vanished thread's composer falls back to \"No chat selected\" (§2.6(5))")
  -- Typing still hides the placeholder whatever the copy; clearing brings the
  -- no-thread copy back.
  W6.composer:SetText("hello")
  check(W6.composerPlaceholder:IsShown() == false,
    "W34. B2: typing hides the placeholder")
  W6.composer:SetText("")
  check(W6.composerPlaceholder:IsShown() == true
    and W6.composerPlaceholder:GetText() == "No chat selected",
    "W34. B2: clearing with no thread shows \"No chat selected\" again")
  -- A search that matches nothing empties the rail: the zero-entry paint
  -- stands in for the rows (the only rail empty state the spec paints).
  Win6.Select("wow::WOW::gina")
  Win6.SetSearch("zzzz-no-such-chat")
  Win6.Refresh()
  check(railEmpty:IsShown() == true,
    "W34. B1: a search that empties the rail paints \"No chats yet\"")
  Win6.SetSearch("")
  Win6.Refresh()
  check(railEmpty:IsShown() == false,
    "W34. B1: clearing the search brings the rows back and hides the empty line")
  _G.CLASS_ICON_TCOORDS = nil
  _G.RAID_CLASS_COLORS = nil
end

-- ── W35: AMENDMENT A1 — Whispers converges to the pack theme ────────────────
do
  local world = freshWorld()
  local Win, rt, W = world.Win, world.rt, world.W
  local T = world.pkg.Theme
  local M = Win.METRICS
  local function near(a, b)
    return a ~= nil and math.abs(a - b) < 0.002
  end
  local function rgb(name)
    local r, g, b = T.R(name)
    return { r, g, b }
  end
  Win.Bind(rt)
  Win.Show()
  -- Surfaces: standalone espresso-charcoal tokens (bgHeader, bgSidebar, bgCanvas).
  for _, pair in ipairs({
    { W.header, "header", "bgHeader" },
    { W.contactHeader, "contact header", "bgHeader" },
    { W.contactsPane, "contacts rail", "bgSidebar" },
    { W.composerFooter, "composer footer", "bgHeader" },
    { W.transcriptPane, "transcript well", "bgCanvas" },
  }) do
    local frame, label, tokName = pair[1], pair[2], pair[3]
    local want = rgb(tokName)
    check(frame ~= nil and near(frame.backdropColor[1], want[1])
      and near(frame.backdropColor[2], want[2]) and near(frame.backdropColor[3], want[3]),
      "W35. standalone: the " .. label .. " wears " .. tokName)
  end
  check(W.dividerLine ~= nil and near(W.dividerLine.colorTexture[1], rgb("borderSubtle")[1]),
    "W35. standalone: the rail/column hairline is borderSubtle")
  -- The legacy bubble tokens are preserved untouched in Theme.lua.
  check(near(rgb("bubbleIn")[1], 0.110) and near(rgb("bubbleOut")[1], 0.137),
    "W35. A1: bubbleIn / bubbleOut keep their values in Theme.lua")
  -- Chrome: ghost hover is tabHover, close x is framed bgHeader/borderSubtle,
  -- Send icon uses goldEyebrow/goldActive.
  local ghost = Win.BUTTON_FACES.ghost
  check(ghost.hover.bg == "tabHover" and near(ghost.hover.bgAlpha, 0.55),
    "W35. standalone: a ghost hover wears the pack nav's tabHover leather plate @0.55")
  check(ghost.rest.bg == "bgHeader" and ghost.rest.bgAlpha == 0,
    "W35. standalone: a ghost rests transparent on bgHeader")
  check(Win.BUTTON_FACES.close.rest.bg == "crimsonBg"
    and Win.BUTTON_FACES.close.rest.edge == "borderFrame"
    and Win.BUTTON_FACES.close.rest.label == "hearthCream",
    "W35. standalone: the close x is a single framed crimson/gold button matching Home")
  check(Win.BUTTON_FACES.close.hover.bg == "crimsonBgHover"
    and Win.BUTTON_FACES.close.hover.edge == "borderFocus",
    "W35. standalone: the close x brightens to crimsonBgHover + borderFocus under the mouse")
  check(Win.BUTTON_FACES.send.rest.label == "goldEyebrow"
    and Win.BUTTON_FACES.send.active.label == "goldActive",
    "W35. standalone: inline Send arrow shifts from goldEyebrow to goldActive when ready")
  check(Win.BUTTON_FACES.new == nil, "W35. A1: the retired + New face is gone")
  -- The header title takes the pack's heading face (EB Garamond, +2).
  check(W.title.size == M.HEADER_TITLE_SIZE + 2 and type(W.title:GetFont()) == "string"
    and W.title:GetFont():find("EBGaramond", 1, true) ~= nil,
    "W35. A1: the header title wears the pack's heading face (EB Garamond, +2) — got "
      .. tostring(W.title:GetFont()))
  -- Correction 2: New Whisper lives in the top-left utility bar (no search pencil).
  check(W.searchPencil == nil and W.searchPencilGlyph == nil,
    "W35. Correction 2: search bar has no duplicate pencil button")
  check(W.composeBtn ~= nil and W.composeBtn:GetWidth() == M.UTIL_BTN_SIZE
    and W.composeBtn:GetHeight() == M.UTIL_BTN_SIZE,
    "W35. New Whisper compose button lives in the top-left utility bar")
  -- Search bar spans the full sidebar width minus 12px horizontal margins.
  check(W.searchBg:GetWidth() == 220 - M.CONTACT_SEARCH_MARGIN_X * 2,
    "W35. the search box spans 220 - 2*12 = 196 wide — got " .. tostring(W.searchBg:GetWidth()))
  -- Clean search bar clear button hides when empty and shows when text entered.
  check(type(W.searchIcon) == "table", "W35. search bar includes left magnifying glass icon")
  check(type(W.searchClearBtn) == "table" and W.searchClearBtn:IsShown() == false,
    "W35. search clear x hides when empty")
  W.searchBox:SetText("abc")
  check(W.searchClearBtn:IsShown() == true, "W35. search clear x shows when text is entered")
  W.searchClearBtn:GetScript("OnClick")(W.searchClearBtn)
  check(W.searchBox:GetText() == "" and W.searchClearBtn:IsShown() == false,
    "W35. clicking search clear x empties the query and hides itself")
  -- Top bar compose button opens the new-target strip inside the transcript pane.
  W.composeBtn:GetScript("OnClick")(W.composeBtn)
  check(W._newTargetOpen == true and W.newTargetBg:IsShown() == true,
    "W35. the top bar compose button opens the new-target strip")
  check(W.newTargetBg:GetWidth() == 539 - M.TRANSCRIPT_PAD * 2
    and W.newTargetBg:GetHeight() == M.TARGET_HEIGHT,
    "W35. the target strip is columnWidth - 32 wide and 32 tall — got "
      .. tostring(W.newTargetBg:GetWidth()) .. " x " .. tostring(W.newTargetBg:GetHeight()))
  local np, nrel, nrelPoint, nx, ny = W.newTargetBg:GetPoint(1)
  check(np == "TOP" and nrel == W.transcriptPane and ny == -T.space.sm,
    "W35. the target strip anchors TOP of the transcript pane, 8px under the contact header")
  check(W.newTargetBg:GetFrameLevel() > W.transcriptList.frame:GetFrameLevel() + 3,
    "W35. the target strip still draws above every pooled bubble row")
  W.composeBtn:GetScript("OnClick")(W.composeBtn)
  -- The toggle's tooltip names Contacts and Tab.
  check(type(W.railToggle._tip) == "table" and W.railToggle._tip.title == "Contacts"
    and W.railToggle._tip.body:find("Tab", 1, true) ~= nil,
    "W35. the toggle's tooltip names Contacts and Tab")
  -- T.Dropdown's options (Layout B + Parity Card 1): opts.face + entry.danger
  -- (kept for the kit's own callers), and the context menu's cursor-anchored
  -- mode (opts.cursor + closeOnOutsideClick + alignLeft + entry.section).
  check(type(W.contextMenu) == "table" and W.contextMenu:IsOpen() == false
    and type(W.contextMenu.menu) == "table",
    "W35. the contact context menu is a pooled T.Dropdown, closed at rest")
  local d2face = T.Button(W.header, "", {})
  local d2 = T.Dropdown(W.header, {
    face = d2face, width = 120,
    getOptions = function()
      return { { value = "a", label = "Safe" }, { value = "b", label = "Danger", danger = true } }
    end,
  })
  d2face:GetScript("OnClick")(d2face)
  local drows = d2.rows
  check(type(drows[2]) == "table" and drows[2]._entry.danger == true,
    "W35. T.Dropdown: an entry.danger row is built with the danger faces")
  check(near(drows[2].backdropColor[4], 0) or drows[2].backdropColor ~= nil,
    "precondition: the danger row painted")
  drows[2]:GetScript("OnEnter")(drows[2])
  check(near(drows[2].backdropColor[1], rgb("dangerMuted")[1])
    and near(drows[2].backdropColor[4], 0.14),
    "W35. T.Dropdown: the danger row hovers to the dangerMuted @0.14 wash")
  check(near(drows[2]._label.color[1], rgb("textPrimary")[1]),
    "W35. T.Dropdown: the danger row's word is textPrimary")
  drows[2]:GetScript("OnLeave")(drows[2])
  d2:Close()
  check(type(d2.menu) == "table" and d2.menu:IsShown() == false, "W35. T.Dropdown still closes")
  -- The context menu's sections: a rule opens the conversation section (row 6)
  -- and the danger row (row 8) draws its own — each pushes its row down by
  -- 4 + 1 + 4 = 9px, the rule drawn ONCE between the two sections.
  local conv = addConversation(world, "wow::WOW::zed", { channel = "WOW", displayName = "Zed" })
  conv.messages = { { id = "z1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Zed" } }
  Win.Select("wow::WOW::zed")
  local seam35 = type(Win.OpenContextMenu) == "function" and type(W.contextMenu) == "table"
  check(seam35, "W35. the contact context menu seam exists (Parity Card 1)")
  if seam35 then
  check(Win.OpenContextMenu("wow::WOW::zed", "rail", 300, 500) == true,
    "W35. the context menu opens at a point (cursor-anchored)")
  local mrows = W.contextMenu.rows
  -- Bundle A-2 adds five conversation rows and Moderation adds three block
  -- rows, so the danger row is the last one (row 15 — B-03 removed the
  -- unprotected Target row); the section rule still opens the conversation
  -- section at row 8.
  check(type(mrows[15]) == "table" and mrows[15]._entry.value == "delete",
    "precondition: the Delete row is built")
  local _, _, _, _, r4y = mrows[4]:GetPoint(1)
  local _, _, _, _, r5y = mrows[5]:GetPoint(1)
  local _, _, _, _, r6y = mrows[6]:GetPoint(1)
  local _, _, _, _, r7y = mrows[7]:GetPoint(1)
  local _, _, _, _, r8y = mrows[8]:GetPoint(1)
  local _, _, _, _, r14y = mrows[14]:GetPoint(1)
  local _, _, _, _, r15y = mrows[15]:GetPoint(1)
  check(r4y == -(T.space.xs + 3 * T.space.lg),
    "precondition: the game-action rows sit at the plain stack pitch (xs + (i-1)*lg)")
  check(r5y == r4y - T.space.lg and r6y == r5y - T.space.lg and r7y == r6y - T.space.lg,
    "W35. the game-action rows continue at the 24px pitch (block rows at 5-7)")
  check(r8y == -(T.space.xs + 7 * T.space.lg + T.space.xs + T.space.hair + T.space.xs),
    "W35. the conversation section's rule pushes its first row down by 4 + 1 + 4 = 9px — got "
      .. tostring(r8y))
  check(r8y == r7y - T.space.lg - T.space.xs - T.space.hair - T.space.xs,
    "W35. the conversation section rule sits one 24px row under Block forever")
  for index = 9, 14 do
    local prevY = select(5, mrows[index - 1]:GetPoint(1))
    local _, _, _, _, rowY = mrows[index]:GetPoint(1)
    check(rowY == prevY - T.space.lg,
      "W35. the conversation rows " .. index .. " keep the 24px pitch")
  end
  check(r15y == r14y - T.space.lg - T.space.xs - T.space.hair - T.space.xs,
    "W35. the Delete row's own danger rule pushes it down by 9px — got " .. tostring(r15y))
  check(W.contextMenu.menu:GetWidth() == M.MENU_WIDTH,
    "W35. the context menu is MENU_WIDTH (160) wide")
  -- The menu closes through Escape (consuming the press), a click elsewhere,
  -- and the window hiding; the rows are pooled (no new frames per open).
  local menuFrame = W.contextMenu.menu
  W.contextMenu.menu:GetScript("OnKeyDown")(W.contextMenu.menu, "ESCAPE")
  check(W.contextMenu:IsOpen() == false, "W35. Escape closes the context menu")
  check(menuFrame:GetPropagateKeyboardInput() == false,
    "W35. Escape consumes its press (propagation off for that keystroke)")
  check(Win.OpenContextMenu("wow::WOW::zed", "rail", 300, 500) == true,
    "W35. reopening works after Escape")
  check(menuFrame:GetPropagateKeyboardInput() == true,
    "W35. the next open re-arms keyboard propagation (the Dropdown lesson)")
  W.contextMenu:Close()
  end
  -- N4 (HOLD fix, card t_46370578): a caller-built face's OnHide is CHAINED,
  -- not replaced — hiding the face closes the menu AND still runs the header
  -- button's own hover reset. (The kit's opts.face path; the context menu has
  -- no face at all, so the same chain is pinned on a T.Button face here.)
  local face3 = T.Button(W.header, "", {})
  local hovered3 = false
  face3:SetScript("OnHide", function() hovered3 = true end)
  local d3 = T.Dropdown(W.header, {
    face = face3, width = 120,
    getOptions = function() return { { value = "a", label = "Safe" } } end,
  })
  face3:GetScript("OnClick")(face3)
  check(d3.menu:IsShown() == true, "precondition: the face dropdown is open")
  face3:Hide()
  check(d3.menu:IsShown() == false,
    "W35. N4: hiding the dropdown's face still closes its menu")
  check(hovered3 == true,
    "W35. N4: the face's own OnHide still runs (the hover reset is chained, not replaced)")
  face3:Show()
  check(face3:IsShown() == true and d3.menu:IsShown() == false,
    "W35. N4: the face shows again with its menu still closed")

end

-- ── W36: W-10 — the needsResolution rail marker (on the Layout B rail) ──────
-- Ruth's W-10: quarantine / unresolved (needsResolution) threads rendered as
-- ordinary contacts. A quiet 11px "?" in the textSecondary token at the row's
-- bottom-left marks them; an ordinary thread shows nothing and a pooled row
-- clears the marker when reused.
do
  local world = freshWorld({ clock = { now = 4000 } })
  local Win, rt, W, Store = world.Win, world.rt, world.W, world.Store
  local T = world.pkg.Theme
  local M = Win.METRICS
  Win.Bind(rt)
  local q = addConversation(world, "quarantine::bob", { channel = "WOW", displayName = "Bob", needsResolution = true })
  q.lastActivityAt = 3900
  local alice = addConversation(world, "wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
  alice.lastActivityAt = 3800

  local entries = {}
  for _, entry in ipairs(Win.BuildEntries(rt, nil)) do entries[entry.key] = entry end
  check(entries["quarantine::bob"] ~= nil and entries["quarantine::bob"].needsResolution == true,
    "W-10. the rail entry carries needsResolution for a quarantine thread")
  check(entries["wow::WOW::alice"] ~= nil and entries["wow::WOW::alice"].needsResolution ~= true,
    "W-10. an ordinary thread carries no needsResolution flag")
  check(type(Win.UNRESOLVED_MARKER) == "string" and #Win.UNRESOLVED_MARKER > 0,
    "W-10. the marker text is one named token, not a literal in the paint code")

  Win.Show()
  local function rowByKey(key)
    for _, row in ipairs(W.railRows or {}) do
      if type(row) == "table" and row._key == key and row:IsShown() == true then
        return row
      end
    end
    return nil
  end
  local qRow = rowByKey("quarantine::bob")
  check(qRow ~= nil, "precondition: the quarantine row is painted")
  local marker = qRow and qRow._unresolved or nil
  check(type(marker) == "table", "W-10. the rail row builds its unresolved marker")
  check(type(marker) == "table" and marker:IsShown() == true,
    "W-10. a needsResolution thread shows the rail marker")
  check(type(marker) == "table" and marker:GetText() == Win.UNRESOLVED_MARKER,
    "W-10. the marker reads the module's marker token (got "
      .. tostring(type(marker) == "table" and marker:GetText()) .. ")")
  check(type(marker) == "table" and marker.size == M.LABEL_SIZE and M.LABEL_SIZE == 11,
    "W-10. the marker respects the 11px type floor")
  local sr, sg, sb = T.R("whisperTextSecondary")
  check(type(marker) == "table" and marker.color ~= nil
    and math.abs(marker.color[1] - sr) < 0.002 and math.abs(marker.color[2] - sg) < 0.002
    and math.abs(marker.color[3] - sb) < 0.002,
    "W-10. the marker is painted in the whisperTextSecondary token")
  local mp, mrel, mx, my
  if type(marker) == "table" then
    local rel
    mp, _, rel, mx, my = marker:GetPoint(1)
    mrel = rel
  end
  check(mp == "BOTTOMLEFT" and mrel == "BOTTOMLEFT" and mx == 4 and my == 4,
    "W-10. the marker sits at the row's bottom-left (4, 4)")

  local aRow = rowByKey("wow::WOW::alice")
  local aMarker = aRow and aRow._unresolved or nil
  check(aRow ~= nil and type(aMarker) == "table" and aMarker:IsShown() == false
    and aMarker:GetText() == "",
    "W-10. an ordinary thread shows no unresolved marker")

  -- A pooled row reused for an ordinary thread clears the marker.
  rt.store.conversations["quarantine::bob"] = nil
  Win.Refresh()
  local reused = rowByKey("wow::WOW::alice")
  local reusedMarker = reused and reused._unresolved or nil
  check(reused ~= nil and type(reusedMarker) == "table" and reusedMarker:IsShown() == false
    and reusedMarker:GetText() == "",
    "W-10. a pooled row clears the marker when reused for an ordinary thread")
end

-- ── W37: WhisperMessenger parity Card 1 — the contact context menu ───────────
-- The sectioned, cursor-anchored right-click menu on a rail contact AND on the
-- thread-header name: contents, order, availability rules derived from the
-- client (with injected client predicates), the actions themselves, fail-closed
-- behaviour, pooling, one-open-menu, Escape, the outside click, and no dead
-- rows for the later-card features.
do
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W, Actions = world.Win, world.rt, world.W, world.W.Actions
  Win.Bind(rt)
  check(type(Actions) == "table" and type(Actions.MenuOptions) == "function",
    "W37. the context menu model ships as W.Actions")
  local alice = addConversation(world, "wow::WOW::alice", {
    channel = "WOW", displayName = "Alice", contactDisplayName = "Alice",
    factionName = "Alliance",
  })
  alice.messages = { { id = "a1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Alice" } }
  local bob = addConversation(world, "wow::WOW::bob", {
    channel = "WOW", displayName = "Bob", contactDisplayName = "Bob", factionName = "Alliance",
  })
  bob.messages = { { id = "b1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Bob" } }
  local carol = addConversation(world, "wow::WOW::carol", {
    channel = "WOW", displayName = "Carol", contactDisplayName = "Carol", factionName = "Horde",
  })
  carol.messages = { { id = "c1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Carol" } }
  local dan = addConversation(world, "wow::WOW::dan", {
    channel = "WOW", displayName = "Dan", contactDisplayName = "Dan", factionName = "Alliance",
  })
  dan.messages = { { id = "d1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Dan" } }
  local me = addConversation(world, "wow::WOW::tester", {
    channel = "WOW", displayName = "Tester", contactDisplayName = "Tester", factionName = "Alliance",
  })
  me.messages = { { id = "t1", direction = "in", kind = "user", text = "hi", sentAt = 100 } }
  local bn = addConversation(world, "bnet::BN::sam#1234", {
    channel = "BN", displayName = "Sam#1234", battleTag = "Sam#1234",
    bnetAccountID = 14, gameAccountName = "Samchar-Arrowroot", factionName = "Alliance",
  })
  bn.messages = { { id = "s1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Sam" } }
  Win.Show()
  local seam37 = type(Actions) == "table" and type(W.contextMenu) == "table"
    and type(Win.OpenContextMenu) == "function"
  check(seam37, "W37. the contact context menu seam exists (pooled cursor menu + rail/header right-click)")
  if seam37 then

  -- A helper: open the menu for a key and map value → row.
  local function menuRowsFor(key)
    check(Win.OpenContextMenu(key, "rail", 300, 500) == true, "precondition: menu opens for " .. key)
    local byValue, order = {}, {}
    for i, row in ipairs(W.contextMenu.rows or {}) do
      local v = row._entry and row._entry.value or "?"
      byValue[v] = row
      order[i] = v
    end
    return byValue, order
  end
  local function enabled(rowsOrRow, v)
    -- one arg = a row; two args = (map, value)
    if v == nil and type(rowsOrRow) == "table" and rowsOrRow._entry ~= nil then
      return rowsOrRow:IsEnabled() == true
    end
    return type(rowsOrRow) == "table" and type(rowsOrRow[v]) == "table"
      and rowsOrRow[v]:IsEnabled() == true
  end

  -- ── Fail closed: with NO client surface every game row is disabled and the
  -- conversation rows still work. Nothing throws.
  local rows, order = menuRowsFor("wow::WOW::alice")
  check(table.concat(order, ",")
    == "invite_party,invite_guild,add_friend,ignore,block_day,block_week,block_forever,toggle_read,pin,mute,notify_online,set_nickname,edit_note,export,delete",
    "W37. the menu model is sectioned in order, with NO Target row — got " .. table.concat(order, ","))
  check(rows.target == nil,
    "W37. B-03: the unprotected contact menu carries no Target row (TargetUnit is protected)")
  for _, v in ipairs({ "invite_party", "invite_guild", "add_friend", "ignore" }) do
    check(enabled(rows, v) == false, "W37. fail closed: " .. v .. " is disabled with no client predicates")
    check(Actions.SelectGame(rt, "wow::WOW::alice", v) == false,
      "W37. fail closed: running " .. v .. " with no client API returns false without throwing")
  end
  check(rows.ignore:GetText() == "Ignore", "W37. the Ignore row reads Ignore when the state is unknown")
  check(enabled(rows.toggle_read) and rows.toggle_read:GetText() == "Mark as unread",
    "W37. Mark as unread is the label for a read thread and is always available")
  check(enabled(rows.pin) and rows.pin:GetText() == "Pin to top",
    "W37. Pin to top is the label for an unpinned thread and is always available")
  check(enabled(rows.delete) and rows.delete._entry.danger == true,
    "W37. Delete is always available and wears the danger treatment")
  -- Bundle A-2: the later-card rows are live features now — Mute / Notify when
  -- online / Set nickname… / Edit note… / Export. With no client friend
  -- answer the Notify checkbox is disabled (fail closed); the rest are
  -- available, and Export needs a stored line (Alice's thread holds one).
  check(enabled(rows.mute) and rows.mute:GetText() == "Mute",
    "W37. Mute is available and reads Mute on an unmuted thread")
  check(rows.notify_online:GetText() == "[ ] Notify when online" and enabled(rows.notify_online) == false,
    "W37. Notify when online is an unchecked checkbox, disabled with no client friend answer")
  check(enabled(rows.set_nickname) and rows.set_nickname:GetText() == "Set nickname…",
    "W37. Set nickname… is available")
  check(enabled(rows.edit_note) and rows.edit_note:GetText() == "Edit note…",
    "W37. Edit note… is available")
  check(enabled(rows.export) and rows.export:GetText() == "Export conversation",
    "W37. Export conversation is available on a thread with lines")
  local emptyThread = addConversation(world, "wow::WOW::empty", {
    channel = "WOW", displayName = "Empty", contactDisplayName = "Empty",
  })
  check(type(emptyThread) == "table", "precondition: an empty thread exists")
  local emptyRows = menuRowsFor("wow::WOW::empty")
  check(enabled(emptyRows.export) == false,
    "W37. Export conversation is disabled on a thread with no lines yet")
  W.contextMenu:Close()

  -- ── Inject the client's own surfaces.
  -- IMP-02 (Dec 29 2026): the friend list is the STRICT mock — a table first
  -- argument throws the way the 1.60.1 client refuses it (B-01).
  local api = { invited = {}, guildInvited = {}, addedFriends = {}, ignoredAdds = {}, ignoredDels = {} }
  local friends = {
    Alice = { connected = true },
    Bob = { connected = false },
  }
  local ignored = { Carol = true }
  local canGuild = true
  local friendState = { friends = friends, ignored = ignored }
  _G.C_FriendList = Strict.friendList(friendState)
  _G.CanGuildInvite = function() return canGuild end
  _G.InviteUnit = function(name) api.invited[#api.invited + 1] = name end
  _G.GuildInvite = function(name) api.guildInvited[#api.guildInvited + 1] = name end
  -- No _G.TargetUnit stub: the B-03 affordance is the secure macro row, so
  -- nothing may call TargetUnit. The stub that used to live here was dead
  -- (api.targeted was never asserted) and would have blessed a protected
  -- call if one reappeared.
  check(_G.TargetUnit == nil,
    "W37. B-03: no dead _G.TargetUnit stub is installed (the secure row is the only Target path)")
  _G.UnitName = function(unit) if unit == "player" then return "Tester" end return nil end
  _G.UnitFactionGroup = function(unit) if unit == "player" then return "Alliance" end return nil end
  -- Blizzard's own chat-name read: Dan is not a friend but answers online.
  _G.UnitIsConnected = function(name) if name == "Dan" then return true end return nil end

  -- Live party / guild membership (Defect 2, Dec 28 2026): the invite rows read
  -- the player's group and guild state. Default: not in a group, not in a guild
  -- roster that excludes Alice.
  local group = { inGroup = false, inRaid = false, members = 0, party = {}, raid = {} }
  local guildRoster = { "Tester" }
  _G.IsInGroup = function() return group.inGroup end
  _G.IsInRaid = function() return group.inRaid end
  _G.GetNumGroupMembers = function() return group.members end
  _G.UnitInParty = function(name) return group.party[name] == true end
  _G.UnitInRaid = function(name) return group.raid[name] == true end
  _G.GetNumGuildMembers = function() return #guildRoster end
  _G.GetGuildRosterInfo = function(index) return guildRoster[index] end
  _G.MAX_RAID_MEMBERS = 40

  -- ── Alice: a character friend who is online, same faction.
  rows = menuRowsFor("wow::WOW::alice")
  check(enabled(rows.invite_party) == true, "W37. Invite to Party is enabled for an online same-faction friend")
  check(enabled(rows.invite_guild) == true, "W37. Invite to Guild is enabled with CanGuildInvite + character + online + same faction")
  check(rows.target == nil, "W37. B-03: no Target row even for an online character contact")
  check(enabled(rows.add_friend) == false, "W37. Add Friend is disabled when the contact is already a friend")
  check(enabled(rows.ignore) == true and rows.ignore:GetText() == "Ignore",
    "W37. Ignore is offered (not yet ignored) once the friend list answers")
  rows.invite_party:GetScript("OnClick")(rows.invite_party)
  check(#api.invited == 1 and api.invited[1] == "Alice", "W37. Invite to Party calls InviteUnit(name)")
  rows = menuRowsFor("wow::WOW::alice")
  rows.invite_guild:GetScript("OnClick")(rows.invite_guild)
  check(#api.guildInvited == 1 and api.guildInvited[1] == "Alice", "W37. Invite to Guild calls GuildInvite(name)")
  rows = menuRowsFor("wow::WOW::alice")
  rows.ignore:GetScript("OnClick")(rows.ignore)
  check(#friendState.addedIgnores == 1 and friendState.addedIgnores[1] == "Alice",
    "W37. Ignore calls C_FriendList.AddIgnore(name)")

  -- ── Bob: a friend who is OFFLINE — the invites stay disabled.
  rows = menuRowsFor("wow::WOW::bob")
  check(enabled(rows.invite_party) == false, "W37. Invite to Party is disabled for an offline contact")
  check(enabled(rows.invite_guild) == false, "W37. Invite to Guild is disabled for an offline contact")
  check(rows.target == nil, "W37. B-03: no Target row for an offline contact either")

  -- ── Carol: Horde (other faction) and ignored → Unignore label, faction rule.
  rows = menuRowsFor("wow::WOW::carol")
  check(rows.ignore:GetText() == "Unignore" and enabled(rows.ignore) == true,
    "W37. the Ignore row reads Unignore when the contact is ignored")
  rows.ignore:GetScript("OnClick")(rows.ignore)
  check(#friendState.removedIgnores == 1 and friendState.removedIgnores[1] == "Carol",
    "W37. Unignore calls C_FriendList.DelIgnore(name)")
  check(enabled(rows.invite_party) == false, "W37. a different-faction contact cannot be invited to the party")

  -- ── Dan: a non-friend character who answers online → Add Friend offered,
  -- and the SEPARATE secure Target row appears under the open menu (B-03).
  rows = menuRowsFor("wow::WOW::dan")
  check(enabled(rows.add_friend) == true, "W37. Add Friend is offered for a contact who is not already a friend")
  check(enabled(rows.invite_party) == true, "W37. Invite to Party works for a non-friend online same-faction character")
  check(rows.target == nil, "W37. B-03: no unprotected Target row for the online character")
  local secureTarget = W.secureTarget
  check(type(secureTarget) == "table",
    "W37. B-03: a separate SecureActionButton row is built out of combat for an online character")
  if type(secureTarget) == "table" and type(secureTarget.GetAttribute) == "function" then
    check(secureTarget:GetAttribute("type") == "macro",
      "W37. B-03: the secure row is a macro SecureActionButton")
    check(secureTarget:GetAttribute("macrotext") == "/targetexact Dan",
      "W37. B-03: the secure row runs /targetexact <name> (got "
        .. tostring(secureTarget:GetAttribute("macrotext")) .. ")")
    check(secureTarget:IsShown() == true, "W37. B-03: the secure row is shown while the menu is open")
    check(secureTarget:GetParent() == UIParent and W.contextMenu.menu ~= secureTarget,
      "W37. B-03: the secure row is its own frame parented to UIParent, separate from the unprotected menu")
  end
  rows.add_friend:GetScript("OnClick")(rows.add_friend)
  check(#friendState.addedFriends == 1 and friendState.addedFriends[1] == "Dan",
    "W37. Add Friend calls C_FriendList.AddFriend(name)")

  -- B-03: in combat the secure Target row is ABSENT (skip/omit — no secure row
  -- is built, shown or re-attributed while locked down).
  W.contextMenu:Close()
  _G.InCombatLockdown = function() return true end
  rows = menuRowsFor("wow::WOW::dan")
  check(rows.target == nil, "W37. B-03: no Target row in the unprotected menu in combat")
  check(type(W.secureTarget) == "table" and W.secureTarget:IsShown() == false,
    "W37. B-03: the secure Target row is absent in combat")
  check(Win.ShowSecureTarget("wow::WOW::dan") == nil,
    "W37. B-03: ShowSecureTarget refuses in combat (no secure row built or updated)")
  W.contextMenu:Close()
  _G.InCombatLockdown = function() return false end

  -- ── B-03 source scan: NO unprotected handler anywhere calls the protected
  -- TargetUnit / TargetByName; the Target affordance is the secure macro row.
  local function readWhisperFile(name)
    local f = io.open(root .. "/MightiePack/Modules/Whispers/" .. name, "r")
    local text = f and f:read("*a") or ""
    if f then f:close() end
    return text
  end
  for _, name in ipairs({ "Actions.lua", "Window.lua", "Core.lua", "Who.lua" }) do
    local text = readWhisperFile(name)
    check(text ~= "", "W37. B-03: read " .. name)
    check(text:find("TargetUnit(", 1, true) == nil,
      "W37. B-03: " .. name .. " never calls TargetUnit()")
    check(text:find("TargetByName(", 1, true) == nil,
      "W37. B-03: " .. name .. " never calls TargetByName()")
  end
  local actionsSrc = readWhisperFile("Actions.lua")
  check(actionsSrc:find("function Actions.Target(", 1, true) == nil,
    "W37. B-03: Actions.lua carries no unprotected Target action")
  local windowSrc = readWhisperFile("Window.lua")
  check(windowSrc:find("SecureActionButtonTemplate", 1, true) ~= nil
    and windowSrc:find("/targetexact ", 1, true) ~= nil,
    "W37. B-03: Window.lua builds the secure /targetexact row")

  -- ── Guild rights: CanGuildInvite false → Invite to Guild disabled.
  canGuild = false
  rows = menuRowsFor("wow::WOW::alice")
  check(enabled(rows.invite_guild) == false, "W37. no guild-invite rights → Invite to Guild disabled")
  check(Actions.InviteToGuild(rt, Actions.ContactOf(rt, "wow::WOW::alice")) == false,
    "W37. the action refuses without guild rights")
  canGuild = true

  -- ── Never self.
  rows = menuRowsFor("wow::WOW::tester")
  check(enabled(rows.invite_party) == false and enabled(rows.invite_guild) == false,
    "W37. a contact who is the player is never invited (self)")

  -- ── A Battle.net account: never a character action; invites only when the
  -- client exposes an invitable character.
  rows = menuRowsFor("bnet::BN::sam#1234")
  check(enabled(rows.invite_guild) == false, "W37. Invite to Guild is disabled for a Battle.net contact")
  check(enabled(rows.target) == false, "W37. Target is disabled for a Battle.net contact")
  check(enabled(rows.add_friend) == false, "W37. Add Friend is disabled for a Battle.net contact")
  check(enabled(rows.ignore) == false, "W37. Ignore is not offered for a Battle.net contact")
  -- the stored game account name is an invitable character the client exposed;
  -- make it online via the friend list and the party invite enables
  friends.Samchar = { connected = true }
  rows = menuRowsFor("bnet::BN::sam#1234")
  check(enabled(rows.invite_party) == true,
    "W37. a Battle.net contact invites the character the client exposes for it")
  W.contextMenu:Close()
  friends.Samchar = nil

  -- ── Defect 2 (Dec 28 2026): the invite rows follow LIVE party / guild
  -- membership. Both directions for each rule, plus the full-party and
  -- raid-cap cases and the fail-closed host (no reads → disabled, never throw).
  local aliceContact = Actions.ContactOf(rt, "wow::WOW::alice")

  -- Invite to Party: in the party → disabled; grouped but not a member →
  -- allowed; the action refuses while in the party.
  group.inGroup, group.inRaid, group.members = true, false, 2
  group.party = { Alice = true }
  rows = menuRowsFor("wow::WOW::alice")
  check(enabled(rows.invite_party) == false,
    "W37/Defect 2. Invite to Party is disabled when the contact is already in your party")
  check(type(Actions.CharacterInParty) == "function" and Actions.CharacterInParty("Alice") == true,
    "Defect 2. CharacterInParty reads UnitInParty")
  check(Actions.InviteToParty(rt, aliceContact) == false,
    "Defect 2. the Invite to Party action refuses a contact already in the party")
  check(enabled(rows.invite_guild) == true,
    "Defect 2. being in the party does not disable Invite to Guild")
  group.party = {}
  rows = menuRowsFor("wow::WOW::alice")
  check(enabled(rows.invite_party) == true,
    "Defect 2. Invite to Party stays enabled when grouped but the contact is not in the party")

  -- Full party (5): Invite to Party disabled; a full party does not gate the
  -- guild invite.
  group.inGroup, group.members = true, 5
  rows = menuRowsFor("wow::WOW::alice")
  check(enabled(rows.invite_party) == false, "Defect 2. Invite to Party is disabled when the party is full (5)")
  check(enabled(rows.invite_guild) == true, "Defect 2. a full party does not disable Invite to Guild")
  check(type(Actions.PartyFull) == "function" and Actions.PartyFull() == true,
    "Defect 2. PartyFull reads GetNumGroupMembers at 5")
  group.members = 4
  rows = menuRowsFor("wow::WOW::alice")
  check(enabled(rows.invite_party) == true, "Defect 2. a 4-member party is not full")

  -- Raid rules as the client exposes them: a raid member is already grouped;
  -- the raid is full at MAX_RAID_MEMBERS (40).
  group.inRaid, group.inGroup, group.members = true, true, 10
  group.raid = { Alice = true }
  rows = menuRowsFor("wow::WOW::alice")
  check(enabled(rows.invite_party) == false, "Defect 2. Invite to Party is disabled for a contact already in your raid")
  check(type(Actions.CharacterInParty) == "function" and Actions.CharacterInParty("Alice") == true,
    "Defect 2. CharacterInParty reads UnitInRaid")
  group.raid = {}
  rows = menuRowsFor("wow::WOW::alice")
  check(enabled(rows.invite_party) == true, "Defect 2. a 10-member raid with the contact not in it stays enabled")
  group.members = 40
  rows = menuRowsFor("wow::WOW::alice")
  check(enabled(rows.invite_party) == false, "Defect 2. Invite to Party is disabled when the raid is full (40)")
  group.inRaid, group.inGroup, group.members, group.raid = false, false, 0, {}

  -- Invite to Guild: in the guild roster → disabled; not in the roster →
  -- enabled. Invite to Party is unaffected by the guild state.
  guildRoster = { "Tester", "Alice" }
  rows = menuRowsFor("wow::WOW::alice")
  check(enabled(rows.invite_guild) == false,
    "W37/Defect 2. Invite to Guild is disabled when the contact is already in your guild")
  check(type(Actions.CharacterInMyGuild) == "function" and Actions.CharacterInMyGuild("Alice") == true,
    "Defect 2. CharacterInMyGuild reads the guild roster")
  check(Actions.InviteToGuild(rt, aliceContact) == false,
    "Defect 2. the Invite to Guild action refuses a contact already in your guild")
  check(enabled(rows.invite_party) == true, "Defect 2. an existing guild member can still be invited to the party")
  guildRoster = { "Tester" }
  rows = menuRowsFor("wow::WOW::alice")
  check(enabled(rows.invite_guild) == true, "Defect 2. Invite to Guild stays enabled for a contact not in your guild")

  -- A resolved unit's guild read (UnitIsInMyGuild / GetGuildInfo) also answers.
  group.inGroup, group.members = true, 2
  group.party = { Bob = true }
  _G.UnitName = function(unit) if unit == "player" then return "Tester" end
    if unit == "party1" then return "Bob" end return nil end
  friends.Bob = { connected = true }
  _G.UnitIsInMyGuild = function(unit) return unit == "party1" end
  rows = menuRowsFor("wow::WOW::bob")
  check(enabled(rows.invite_guild) == false, "Defect 2. Invite to Guild reads UnitIsInMyGuild for a grouped contact")
  _G.UnitIsInMyGuild = nil
  group.inGroup, group.members, group.party = false, 0, {}
  _G.UnitName = function(unit) if unit == "player" then return "Tester" end return nil end

  -- Fail closed: unreadable guild reads disable Invite to Guild; unreadable
  -- group reads disable Invite to Party; a throwing read never raises.
  local savedGuildCount, savedGuildInfo = _G.GetNumGuildMembers, _G.GetGuildRosterInfo
  _G.GetNumGuildMembers, _G.GetGuildRosterInfo, _G.IsInGuild = nil, nil, nil
  rows = menuRowsFor("wow::WOW::alice")
  check(enabled(rows.invite_guild) == false, "Defect 2. unreadable guild state fails closed (Invite to Guild disabled)")
  check(enabled(rows.invite_party) == true, "Defect 2. an unreadable guild state leaves Invite to Party alone")
  _G.GetNumGuildMembers, _G.GetGuildRosterInfo = savedGuildCount, savedGuildInfo

  local savedGroup, savedRaid, savedMembers = _G.IsInGroup, _G.IsInRaid, _G.GetNumGroupMembers
  _G.IsInGroup, _G.IsInRaid, _G.GetNumGroupMembers = nil, nil, nil
  rows = menuRowsFor("wow::WOW::alice")
  check(enabled(rows.invite_party) == false, "Defect 2. unreadable group state fails closed (Invite to Party disabled)")
  check(enabled(rows.invite_guild) == true, "Defect 2. an unreadable group state leaves Invite to Guild alone")
  _G.IsInGroup = function() error("client read threw") end
  _G.IsInRaid = nil
  rows = menuRowsFor("wow::WOW::alice")
  check(enabled(rows.invite_party) == false, "Defect 2. a throwing group read fails closed without raising")
  _G.IsInGroup, _G.IsInRaid, _G.GetNumGroupMembers = savedGroup, savedRaid, savedMembers

  -- A resolved group unit answers even where the client exposes no UnitInParty /
  -- UnitInRaid: the name resolves to party1, so the contact is in the party.
  local savedInParty, savedInRaid = _G.UnitInParty, _G.UnitInRaid
  group.inGroup, group.inRaid, group.members = true, false, 2
  group.party = { Alice = true }
  _G.UnitInParty, _G.UnitInRaid = nil, nil
  _G.UnitName = function(unit)
    if unit == "player" then return "Tester" end
    if unit == "party1" then return "Alice" end
    return nil
  end
  rows = menuRowsFor("wow::WOW::alice")
  check(enabled(rows.invite_party) == false,
    "Defect 2. a contact resolved to a party unit token is in the party with no UnitInParty")
  check(type(Actions.CharacterInParty) == "function" and Actions.CharacterInParty("Alice") == true,
    "Defect 2. CharacterInParty falls back to ResolveUnit when UnitInParty/UnitInRaid are absent")
  _G.UnitInParty, _G.UnitInRaid = savedInParty, savedInRaid
  group.inGroup, group.inRaid, group.members, group.party = false, false, 0, {}
  _G.UnitName = function(unit) if unit == "player" then return "Tester" end return nil end

  -- A roster that reports members but answers no names (the list not loaded) is
  -- unreadable, not "not in your guild": fail closed.
  local savedRosterInfo = _G.GetGuildRosterInfo
  _G.GetNumGuildMembers = function() return 3 end
  _G.GetGuildRosterInfo = function() return nil end
  _G.IsInGuild = nil
  rows = menuRowsFor("wow::WOW::alice")
  check(enabled(rows.invite_guild) == false,
    "Defect 2. a count with no readable roster entries fails closed (Invite to Guild disabled)")
  _G.GetNumGuildMembers, _G.GetGuildRosterInfo = savedGuildCount, savedRosterInfo
  _G.IsInGuild = nil

  -- ── Header-name right-click opens the same menu for the open thread.
  Win.Select("wow::WOW::alice")
  local f = frameOf(world)
  local hl = W.headerLayout
  local hleft, htop = W.contactHeader:GetLeft(), W.contactHeader:GetTop()
  _G.GetCursorPosition = function() return hleft + hl.nameLeft + 4, htop - 8 end
  f:GetScript("OnMouseDown")(f, "RightButton")
  check(W.contextMenu:IsOpen() == true and W._contextMenuKey == "wow::WOW::alice"
    and W._contextMenuSource == "header",
    "W37. right-clicking the thread-header name opens the same menu for that thread's contact")
  -- A right-click elsewhere on the window opens nothing.
  W.contextMenu:Close()
  _G.GetCursorPosition = function() return hleft + 4, htop - 200 end
  f:GetScript("OnMouseDown")(f, "RightButton")
  check(W.contextMenu:IsOpen() == false, "W37. a right-click off the name cluster opens nothing")
  -- The close x rect: a right-click inside the right cluster's right side does nothing.
  _G.GetCursorPosition = function() return hleft + hl.groupRight + 6, htop - 8 end
  f:GetScript("OnMouseDown")(f, "RightButton")
  check(W.contextMenu:IsOpen() == false, "W37. a right-click right of the name cluster opens nothing")
  _G.GetCursorPosition = nil

  -- ── One menu at a time: right-clicking another contact re-targets the single
  -- pool; opening the menu closes any other open dropdown.
  Win.OpenContextMenu("wow::WOW::alice", "rail", 300, 500)
  local other = world.pkg.Theme.Dropdown(W.header, {
    face = world.pkg.Theme.Button(W.header, "", {}), width = 120,
    getOptions = function() return { { value = "x", label = "X" } } end,
  })
  other.button:GetScript("OnClick")(other.button)
  check(other:IsOpen() == true or other.menu:IsShown() == true, "precondition: a second dropdown is open? (kit closes it)")
  Win.OpenContextMenu("wow::WOW::bob", "rail", 300, 500)
  check(other.menu:IsShown() == false, "W37. one open menu at a time (the kit closes the other dropdown)")
  check(W.contextMenu:IsOpen() == true and W._contextMenuKey == "wow::WOW::bob",
    "W37. the context menu re-targets the newly right-clicked contact")
  Win.OpenContextMenu("wow::WOW::alice", "rail", 300, 500)
  check(W.contextMenu:IsOpen() == true and W._contextMenuKey == "wow::WOW::alice",
    "W37. right-clicking another contact keeps ONE menu and re-targets it")

  -- ── Pooled: no new frames per open.
  local before = C.createCount
  for _ = 1, 5 do
    W.contextMenu:Close()
    Win.OpenContextMenu("wow::WOW::alice", "rail", 300, 500)
  end
  check(C.createCount == before, "W37. the menu is pooled — five opens create no frames (created "
    .. tostring(C.createCount - before) .. ")")

  -- ── A click elsewhere closes: the pooled full-screen catcher under the menu.
  local catcher = nil
  for _, fr in ipairs(C.allFrames or {}) do
    if type(fr) == "table" and fr.kind == "Button" and fr:GetParent() == UIParent
      and fr:GetAllPoints() == UIParent and type(fr.GetScript) == "function"
      and fr:GetScript("OnMouseDown") ~= nil then
      catcher = fr
    end
  end
  check(catcher ~= nil and catcher:IsShown() == true,
    "W37. an open menu shows the pooled full-screen click catcher")
  catcher:GetScript("OnMouseDown")(catcher, "LeftButton")
  check(W.contextMenu:IsOpen() == false and catcher:IsShown() == false,
    "W37. a click elsewhere closes the menu (and hides the catcher)")

  -- ── The window hiding closes the menu too.
  Win.OpenContextMenu("wow::WOW::alice", "rail", 300, 500)
  Win.Hide()
  check(W.contextMenu:IsOpen() == false, "W37. hiding the window closes the context menu")
  Win.Show()

  -- ── The menu is cursor-anchored: its TOPLEFT is the click point.
  Win.OpenContextMenu("wow::WOW::alice", "rail", 321, 654)
  local pt, rel, relPt, ox, oy = W.contextMenu.menu:GetPoint(1)
  check(pt == "TOPLEFT" and rel == UIParent and relPt == "BOTTOMLEFT" and ox == 321
    and oy == 654 - world.pkg.Theme.space.xs,
    "W37. the menu anchors at the cursor point (UI units), one tiny step below it")
  check(W.contextMenu.menu:GetFrameStrata() == "FULLSCREEN_DIALOG",
    "W37. the menu rides the FULLSCREEN_DIALOG strata")
  W.contextMenu:Close()

  _G.GetCursorPosition = nil
  end
end

-- ── W37b: B-03 secure Target row CLICK-THROUGH (Ruth blocker on efa0886) ────
-- The secure Target row must draw ABOVE the open contact menu AND the kit's
-- full-screen outside-click catcher, and a click at the row's centre must
-- resolve to the row — not the catcher. At efa0886 the row was born one level
-- over W.frame (level 3) while the menu sat at faceLvl+10 (level 13) and the
-- catcher at menuLvl-1 (level 12) in the same FULLSCREEN_DIALOG strata, so the
-- click landed on the catcher: its OnMouseDown runs closeMenu -> OnHide ->
-- CloseSecureTarget and the LeftButtonUp /targetexact macro never fires.
do
  local world = freshWorld({ clock = { now = 5000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  local dan = addConversation(world, "wow::WOW::dan", {
    channel = "WOW", displayName = "Dan", contactDisplayName = "Dan", factionName = "Alliance",
  })
  dan.messages = { { id = "d1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Dan" } }
  -- Dan: a character contact the client reports online (the friend list is
  -- the STRICT mock — a table first argument throws, B-01/IMP-02).
  _G.C_FriendList = Strict.friendList({ friends = { Dan = { connected = true } }, ignored = {} })
  _G.UnitName = function(unit) if unit == "player" then return "Tester" end return nil end
  _G.UnitFactionGroup = function(unit) if unit == "player" then return "Alliance" end return nil end
  _G.UnitIsConnected = function(name) if name == "Dan" then return true end return nil end
  _G.IsInGroup = function() return false end
  _G.IsInRaid = function() return false end
  _G.GetNumGroupMembers = function() return 0 end
  _G.UnitInParty = function() return false end
  _G.UnitInRaid = function() return false end
  _G.GetNumGuildMembers = function() return 1 end
  _G.GetGuildRosterInfo = function(index) if index == 1 then return "Tester" end return nil end
  _G.InCombatLockdown = function() return false end
  Win.Show()
  check(Win.OpenContextMenu("wow::WOW::dan", "rail", 600, 500) == true,
    "W37b. precondition: the contact menu opens for Dan")
  local menu = W.contextMenu and W.contextMenu.menu
  local btn = W.secureTarget
  check(type(menu) == "table" and type(btn) == "table" and btn:IsShown() == true,
    "W37b. precondition: the secure Target row is shown under the open menu")
  -- The kit's pooled full-screen outside-click catcher (the same scan the W37
  -- block above uses): a Button on UIParent, all points on UIParent, OnMouseDown.
  local catcher = nil
  for _, fr in ipairs(C.allFrames or {}) do
    if type(fr) == "table" and fr.kind == "Button" and fr:GetParent() == UIParent
      and fr:GetAllPoints() == UIParent and type(fr.GetScript) == "function"
      and fr:GetScript("OnMouseDown") ~= nil then
      catcher = fr
    end
  end
  check(catcher ~= nil and catcher:IsShown() == true,
    "W37b. precondition: the outside-click catcher is shown over the whole screen")
  if type(menu) == "table" and type(btn) == "table" and type(catcher) == "table" then
    -- Draw order: the row's frame level is computed from the live menu (menu
    -- level + 1), never a flat number, and it is above BOTH the menu and the
    -- catcher — same strata family, higher level.
    check(btn:GetFrameStrata() == menu:GetFrameStrata(),
      "W37b. the secure Target row rides the menu's own strata (row "
        .. tostring(btn:GetFrameStrata()) .. ", menu " .. tostring(menu:GetFrameStrata()) .. ")")
    check(btn:GetFrameLevel() == menu:GetFrameLevel() + 1,
      "W37b. the secure Target row is one frame level above the menu — computed, not hard-coded (row "
        .. tostring(btn:GetFrameLevel()) .. ", menu " .. tostring(menu:GetFrameLevel()) .. ")")
    check(C.DrawsAbove(btn, catcher),
      "W37b. the secure Target row draws ABOVE the outside-click catcher (row "
        .. tostring(btn:GetFrameStrata()) .. " L" .. tostring(btn:GetFrameLevel()) .. ", catcher "
        .. tostring(catcher:GetFrameStrata()) .. " L" .. tostring(catcher:GetFrameLevel()) .. ")")
    check(C.DrawsAbove(btn, menu),
      "W37b. the secure Target row draws above the contact menu itself")
    check(C.DrawsAbove(catcher, btn) == false,
      "W37b. the outside-click catcher does NOT draw above the secure Target row")
    -- Mouse-hit resolution at the row's centre (C.MouseOwnerAt is the client's
    -- GetMouseFocus at that point — the same probe Ruth ran on efa0886).
    local cx, cy = C.Centre(btn)
    local owner = C.MouseOwnerAt(cx, cy)
    check(owner == btn,
      "W37b. a click at the secure Target row's centre belongs to the ROW, not the catcher — owner "
        .. tostring(owner and owner.Name) .. "/" .. tostring(owner and owner.kind)
        .. " (row " .. tostring(btn:GetFrameStrata()) .. " L" .. tostring(btn:GetFrameLevel())
        .. ", menu " .. tostring(menu:GetFrameStrata()) .. " L" .. tostring(menu:GetFrameLevel())
        .. ", catcher " .. tostring(catcher:GetFrameStrata()) .. " L" .. tostring(catcher:GetFrameLevel()) .. ")")
    check(owner ~= catcher, "W37b. the outside-click catcher is NOT the mouse owner at the Target row")
    check(btn:GetAttribute("macrotext") == "/targetexact Dan",
      "W37b. the row carries /targetexact Dan (got " .. tostring(btn:GetAttribute("macrotext")) .. ")")
    check(type(btn.clicks) == "table" and btn.clicks[1] == "LeftButtonUp",
      "W37b. the row fires on LeftButtonUp (got " .. tostring(btn.clicks and btn.clicks[1]) .. ")")
    if owner == btn then
      -- A click through the resolved owner: the SecureActionButtonTemplate runs
      -- the macro on LeftButtonUp, then the button's OnClick (the addon's
      -- HookScript post-hook) closes the menu. The catcher never fires.
      C.FireScript(owner, "OnClick", "LeftButtonUp")
      check(W.contextMenu:IsOpen() == false,
        "W37b. clicking the Target row closes the contact menu cleanly")
      check(catcher:IsShown() == false, "W37b. the catcher hides with the menu")
      check(btn:IsShown() == false,
        "W37b. the secure Target row hides after the click (CloseSecureTarget via OnHide)")
      check(W._secureTargetKey == nil and W._contextMenuKey == nil,
        "W37b. the menu and secure-row state clear on the click")
    end
  end
  W.contextMenu:Close()
  Win.Hide()
end

-- ── W37c: B-03 combat-entry hide (card t_c35ce91e) ──────────────────────────
-- PLAYER_REGEN_DISABLED fires just BEFORE combat lockdown, so it is the last
-- moment a protected SecureActionButtonTemplate row can be hidden. With the
-- contact menu open and the Target row showing, combat entry must close the
-- menu AND hide the Target row right there — a protected button must never be
-- left on screen to be hidden once InCombatLockdown() is true.
-- At efa0886 (and 54f707d) the disabled branch ran only hideOnCombat /
-- ClearComposerFocus: the menu stayed open, the Target row stayed shown, and
-- the protected button was stranded through the whole fight.
do
  local world = freshWorld({ clock = { now = 6000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  local dan = addConversation(world, "wow::WOW::dan", {
    channel = "WOW", displayName = "Dan", contactDisplayName = "Dan", factionName = "Alliance",
  })
  dan.messages = { { id = "d1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Dan" } }
  _G.C_FriendList = Strict.friendList({ friends = { Dan = { connected = true } }, ignored = {} })
  _G.UnitName = function(unit) if unit == "player" then return "Tester" end return nil end
  _G.UnitFactionGroup = function(unit) if unit == "player" then return "Alliance" end return nil end
  _G.UnitIsConnected = function(name) if name == "Dan" then return true end return nil end
  _G.IsInGroup = function() return false end
  _G.IsInRaid = function() return false end
  _G.GetNumGroupMembers = function() return 0 end
  _G.UnitInParty = function() return false end
  _G.UnitInRaid = function() return false end
  _G.GetNumGuildMembers = function() return 1 end
  _G.GetGuildRosterInfo = function(index) if index == 1 then return "Tester" end return nil end
  local combat = false
  _G.InCombatLockdown = function() return combat end
  Win.Show()
  check(Win.OpenContextMenu("wow::WOW::dan", "rail", 600, 500) == true,
    "W37c. precondition: the contact menu opens for Dan")
  local menu = W.contextMenu and W.contextMenu.menu
  local btn = W.secureTarget
  check(type(menu) == "table" and type(btn) == "table" and btn:IsShown() == true,
    "W37c. precondition: the secure Target row is shown under the open menu")
  check(btn.secure == true,
    "W37c. precondition: the Target row is a PROTECTED frame (SecureActionButtonTemplate)")
  local combatFrame = W._combatFrame
  check(type(combatFrame) == "table" and type(combatFrame.GetScript) == "function",
    "W37c. the combat watcher frame exists")
  -- (1) Combat entry. PLAYER_REGEN_DISABLED fires first, while the client's
  -- lockdown flag is still false (the event precedes the lockdown); then the
  -- lockdown goes live for the rest of the fight.
  C.protectedCalls = {}
  combat = false
  combatFrame:GetScript("OnEvent")(combatFrame, "PLAYER_REGEN_DISABLED")
  combat = true
  check(btn:IsShown() == false,
    "W37c. combat entry HIDES the secure Target row (IsShown false) — a protected button left shown here is stranded for the whole fight")
  check(W.contextMenu:IsOpen() == false and menu:IsShown() == false,
    "W37c. combat entry closes the contact menu (IsOpen false, menu hidden)")
  check(W._secureTargetKey == nil and W._contextMenuKey == nil,
    "W37c. combat entry clears the menu and secure-row state")
  check(#C.protectedCalls == 0,
    "W37c. no Show/Hide was called on a protected frame while lockdown is true (got "
      .. tostring(#C.protectedCalls) .. ": " .. tostring(C.protectedCalls[1] and C.protectedCalls[1].action) .. ")")
  -- (2) The deferred path still works: re-open the menu out of combat, then a
  -- hide requested while lockdown IS live must queue (zero protected calls in
  -- lockdown) and PLAYER_REGEN_ENABLED must flush it once.
  combat = false
  Win.OpenContextMenu("wow::WOW::dan", "rail", 600, 500)
  check(btn:IsShown() == true and W.contextMenu:IsOpen() == true,
    "W37c. precondition: re-opening the menu out of combat shows the row again")
  combat = true
  Win.CloseSecureTarget()
  check(btn:IsShown() == true and W._secureTargetHidePending == true,
    "W37c. a hide requested in lockdown is QUEUED (row still shown, pending set)")
  check(#C.protectedCalls == 0,
    "W37c. CloseSecureTarget makes no protected Hide call while lockdown is true (got "
      .. tostring(#C.protectedCalls) .. ")")
  Win.CloseContextMenu()
  check(W._secureTargetKey == nil and W._contextMenuKey == nil,
    "W37c. closing the menu in lockdown clears its state without touching the protected frame")
  check(#C.protectedCalls == 0,
    "W37c. closing the menu in lockdown makes no protected Show/Hide call (got "
      .. tostring(#C.protectedCalls) .. ")")
  combat = false
  combatFrame:GetScript("OnEvent")(combatFrame, "PLAYER_REGEN_ENABLED")
  check(btn:IsShown() == false and W._secureTargetHidePending == nil,
    "W37c. PLAYER_REGEN_ENABLED flushes the queued hide (row hidden, pending cleared)")
  check(#C.protectedCalls == 0,
    "W37c. the flush runs out of lockdown — zero protected calls recorded (got "
      .. tostring(#C.protectedCalls) .. ")")
  W.contextMenu:Close()
  Win.Hide()
end

-- ── W37d: B-03 regen re-show + hide-pending honesty (smalls batch) ─────────
-- (1) A menu opened IN combat gets no secure Target row (ShowSecureTarget
-- refuses while locked down). When combat ends and the menu is still open,
-- PLAYER_REGEN_ENABLED must build the row out of combat — not leave the
-- menu Target-less until it is reopened.
-- (2) _secureTargetHidePending clears only when the Hide actually lands:
-- a failed Hide leaves the flag set so a later flush retries.
do
  local world = freshWorld({ clock = { now = 7000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  local dan = addConversation(world, "wow::WOW::dan", {
    channel = "WOW", displayName = "Dan", contactDisplayName = "Dan", factionName = "Alliance",
  })
  dan.messages = { { id = "d1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Dan" } }
  _G.C_FriendList = Strict.friendList({ friends = { Dan = { connected = true } }, ignored = {} })
  _G.UnitName = function(unit) if unit == "player" then return "Tester" end return nil end
  _G.UnitFactionGroup = function(unit) if unit == "player" then return "Alliance" end return nil end
  _G.UnitIsConnected = function(name) if name == "Dan" then return true end return nil end
  _G.IsInGroup = function() return false end
  _G.IsInRaid = function() return false end
  _G.GetNumGroupMembers = function() return 0 end
  _G.UnitInParty = function() return false end
  _G.UnitInRaid = function() return false end
  _G.GetNumGuildMembers = function() return 1 end
  _G.GetGuildRosterInfo = function(index) if index == 1 then return "Tester" end return nil end
  local combat = true
  _G.InCombatLockdown = function() return combat end
  Win.Show()
  check(Win.OpenContextMenu("wow::WOW::dan", "rail", 600, 500) == true,
    "W37d. precondition: the contact menu opens in combat")
  check(W.contextMenu:IsOpen() == true
      and (W.secureTarget == nil or W.secureTarget:IsShown() == false),
    "W37d. in combat the menu opens with no secure Target row")
  local combatFrame = W._combatFrame
  check(type(combatFrame) == "table" and type(combatFrame.GetScript) == "function",
    "W37d. the combat watcher frame exists")
  combat = false
  combatFrame:GetScript("OnEvent")(combatFrame, "PLAYER_REGEN_ENABLED")
  local btn = W.secureTarget
  check(type(btn) == "table" and btn:IsShown() == true,
    "W37d. PLAYER_REGEN_ENABLED shows the secure Target row for the still-open menu")
  check(type(btn) == "table" and type(btn.GetAttribute) == "function"
      and btn:GetAttribute("macrotext") == "/targetexact Dan",
    "W37d. the regen-shown row is attributed /targetexact Dan")
  -- (2) A failed Hide must not clear the pending flag. Independent of (1):
  -- build the row out of combat first when the regen re-show did not.
  if type(btn) ~= "table" or btn:IsShown() ~= true then
    combat = false
    Win.OpenContextMenu("wow::WOW::dan", "rail", 600, 500)
    btn = W.secureTarget
  end
  if type(btn) ~= "table" then
    check(false, "W37d. the hide-pending pin needs a shown secure row (see above)")
  else
    local origHide = btn.Hide
    btn.Hide = function() error("hide refused") end
    check(Win.CloseSecureTarget() == false,
      "W37d. CloseSecureTarget reports failure when the Hide throws")
    check(W._secureTargetHidePending == true and btn:IsShown() == true,
      "W37d. a failed Hide leaves _secureTargetHidePending set and the row shown")
    btn.Hide = origHide
    check(Win.CloseSecureTarget() == true and W._secureTargetHidePending == nil
        and btn:IsShown() == false,
      "W37d. a successful Hide clears the pending flag and hides the row")
  end
  W.contextMenu:Close()
  Win.Hide()
end

-- ── W37e: N31-C1 secure Target row UIParent parenting and anchoring ──────────
-- The protected SecureActionButtonTemplate button must be parented to UIParent
-- (never W.frame), anchored in UIParent coordinate space (never to the
-- unprotected menu), convert effective scales accurately, clear its points on
-- CloseSecureTarget only out of combat, and fail closed when menu coordinates
-- cannot be read.
do
  local world = freshWorld({ clock = { now = 8000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  local dan = addConversation(world, "wow::WOW::dan", {
    channel = "WOW", displayName = "Dan", contactDisplayName = "Dan", factionName = "Alliance",
  })
  dan.messages = { { id = "d1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Dan" } }
  local alice = addConversation(world, "wow::WOW::alice", {
    channel = "WOW", displayName = "Alice", contactDisplayName = "Alice", factionName = "Alliance",
  })
  alice.messages = { { id = "a1", direction = "in", kind = "user", text = "hi", sentAt = 101, playerName = "Alice" } }
  _G.C_FriendList = Strict.friendList({ friends = { Dan = { connected = true }, Alice = { connected = true } }, ignored = {} })
  _G.UnitName = function(unit) if unit == "player" then return "Tester" end return nil end
  _G.UnitFactionGroup = function(unit) if unit == "player" then return "Alliance" end return nil end
  _G.UnitIsConnected = function(name) if name == "Dan" or name == "Alice" then return true end return nil end
  _G.IsInGroup = function() return false end
  _G.IsInRaid = function() return false end
  _G.GetNumGroupMembers = function() return 0 end
  _G.UnitInParty = function() return false end
  _G.UnitInRaid = function() return false end
  _G.GetNumGuildMembers = function() return 1 end
  _G.GetGuildRosterInfo = function(index) if index == 1 then return "Tester" end return nil end
  local combat = false
  _G.InCombatLockdown = function() return combat end

  Win.Show()
  check(Win.OpenContextMenu("wow::WOW::dan", "rail", 600, 500) == true,
    "W37e. precondition: the contact menu opens for Dan")
  local menu = W.contextMenu and W.contextMenu.menu
  local btn = W.secureTarget
  check(type(menu) == "table" and type(btn) == "table",
    "W37e. precondition: menu and secureTarget exist")

  -- (a) Parented to UIParent (not W.frame) and anchored to UIParent (never menu).
  check(btn:GetParent() == UIParent and btn:GetParent() ~= W.frame,
    "W37e. secureTarget is parented to UIParent, not W.frame")
  local pt, rel, relPt = btn:GetPoint(1)
  check(pt == "TOPLEFT" and rel == UIParent and relPt == "BOTTOMLEFT" and rel ~= menu,
    "W37e. secureTarget anchors TOPLEFT to UIParent BOTTOMLEFT, never to menu (got "
      .. tostring(pt) .. ", " .. tostring(rel and rel.Name) .. ", " .. tostring(relPt) .. ")")

  -- (b) Effective-scale math converts (left, bottom - 4) accurately when
  -- menu:GetEffectiveScale() ~= UIParent:GetEffectiveScale().
  local origMenuGetLeft = menu.GetLeft
  local origMenuGetBottom = menu.GetBottom
  local origMenuScale = menu.GetEffectiveScale
  local origParentScale = UIParent.GetEffectiveScale
  local origParentLeft = UIParent.GetLeft
  local origParentBottom = UIParent.GetBottom
  menu.GetLeft = function() return 250 end
  menu.GetBottom = function() return 404 end
  menu.GetEffectiveScale = function() return 0.8 end
  UIParent.GetEffectiveScale = function() return 1.0 end
  UIParent.GetLeft = function() return 0 end
  UIParent.GetBottom = function() return -1080 end
  check(Win.ShowSecureTarget("wow::WOW::dan") == btn,
    "W37e. ShowSecureTarget succeeds with mismatched effective scales")
  local spt, srel, srelPt, sx, sy = btn:GetPoint(1)
  local expectedX = 250 * 0.8 - 0
  local expectedY = (404 - 4) * 0.8 - (-1080)
  check(spt == "TOPLEFT" and srel == UIParent and srelPt == "BOTTOMLEFT"
    and math.abs(sx - expectedX) < 0.0001 and math.abs(sy - expectedY) < 0.0001,
    "W37e. effective scale converts (left, bottom - 4) to UIParent space (expected "
      .. tostring(expectedX) .. ", " .. tostring(expectedY) .. ", got "
      .. tostring(sx) .. ", " .. tostring(sy) .. ")")
  menu.GetLeft = origMenuGetLeft
  menu.GetBottom = origMenuGetBottom
  menu.GetEffectiveScale = origMenuScale
  UIParent.GetEffectiveScale = origParentScale
  UIParent.GetLeft = origParentLeft
  UIParent.GetBottom = origParentBottom

  -- (c) CloseSecureTarget calls ClearAllPoints + Hide out of combat, and
  -- calls NEITHER when InCombatLockdown() is true.
  local clearCalls, hideCalls = 0, 0
  local origClear = btn.ClearAllPoints
  local origHide = btn.Hide
  btn.ClearAllPoints = function(self, ...)
    clearCalls = clearCalls + 1
    return origClear(self, ...)
  end
  btn.Hide = function(self, ...)
    hideCalls = hideCalls + 1
    return origHide(self, ...)
  end
  combat = true
  check(Win.CloseSecureTarget() == false and W._secureTargetHidePending == true,
    "W37e. CloseSecureTarget queues hide in combat")
  check(clearCalls == 0 and hideCalls == 0,
    "W37e. CloseSecureTarget calls neither ClearAllPoints nor Hide in combat (clear="
      .. tostring(clearCalls) .. ", hide=" .. tostring(hideCalls) .. ")")
  combat = false
  check(Win.CloseSecureTarget() == true and W._secureTargetHidePending == nil,
    "W37e. CloseSecureTarget succeeds out of combat")
  check(clearCalls == 1 and hideCalls == 1 and btn:GetNumPoints() == 0 and btn:IsShown() == false,
    "W37e. CloseSecureTarget calls ClearAllPoints and Hide out of combat (clear="
      .. tostring(clearCalls) .. ", hide=" .. tostring(hideCalls) .. ", points="
      .. tostring(btn:GetNumPoints()) .. ")")
  btn.ClearAllPoints = origClear
  btn.Hide = origHide

  -- (d) Unreadable/nil menu coordinates while btn is still shown fail closed:
  -- CloseSecureTarget clears points, hides btn, clears _secureTargetKey, and
  -- does NOT overwrite macrotext/strata/level before validation.
  check(Win.ShowSecureTarget("wow::WOW::dan") == btn and btn:IsShown() == true
    and btn:GetAttribute("macrotext") == "/targetexact Dan",
    "W37e. precondition: secureTarget is shown for Dan before unreadable-coord check")
  menu.GetLeft = function() return nil end
  menu.GetBottom = function() return nil end
  check(Win.ShowSecureTarget("wow::WOW::alice") == nil,
    "W37e. ShowSecureTarget fails closed when menu:GetLeft/GetBottom return nil")
  check(btn:GetNumPoints() == 0 and btn:IsShown() == false and W._secureTargetKey == nil,
    "W37e. failed-closed ShowSecureTarget clears anchor, hides shown btn, and clears _secureTargetKey")
  check(btn:GetAttribute("macrotext") == "/targetexact Dan",
    "W37e. failed-closed ShowSecureTarget does not overwrite macrotext before validation")
  menu.GetLeft = origMenuGetLeft
  menu.GetBottom = origMenuGetBottom

  -- (e) SecureTargetButton fails closed (returns nil) when UIParent is absent.
  local savedUIParent = rawget(_G, "UIParent")
  local savedSecureTarget = W.secureTarget
  W.secureTarget = nil
  rawset(_G, "UIParent", nil)
  check(Win.SecureTargetButton() == nil,
    "W37e. SecureTargetButton returns nil when UIParent is absent")
  rawset(_G, "UIParent", savedUIParent)
  W.secureTarget = savedSecureTarget

  W.contextMenu:Close()
  Win.Hide()
end

-- ── W38: Layout B Defect 2 — the phantom right panel / exact width geometry ──
-- The window's total width is EXACTLY column + railPart in both rail states —
-- on first draw, across the toggle, on login with any saved size, and after
-- the client's own layout cache restores an old two-pane size at PLAYER_LOGIN
-- (the path that produced Jeremy's phantom panel: MightiePackWhispers … W: 900
-- H: 560 restored over SetSize(641), Relayout read 900, CalculateLayout clamped
-- to the then-current 660 cap → a 240px empty windowBg strip right of the
-- transcript).
do
  local world = freshWorld()
  local Win, rt, W = world.Win, world.rt, world.W
  local M = Win.METRICS
  -- The decision pins run on the base tree too (no new seam needed): force the
  -- frame to the cached 900px two-pane width (the client's layout cache restores
  -- it at PLAYER_LOGIN), relayout, and require the exact column + rail geometry.
  Win.Bind(rt)
  Win.Show()
  local f0 = frameOf(world)
  check(f0.userPlaced == false and (f0.userPlacedCalls or 0) >= 1,
    "W38. the frame opts out of the client's layout cache (SetUserPlaced(false)) at creation")
  f0:SetSize(1300, 520)
  check(f0:GetWidth() == 1300, "precondition: the frame is left at the cached 1300px width")
  Win.Relayout()
  local gap0 = f0:GetRight() - W.transcriptPane:GetRight()
  check(f0:GetWidth() == 1200 and math.abs(gap0) < 0.001,
    "W38. a 1300px layout-cache restore relayouts to the exact 1200 / 979 geometry (frame "
      .. tostring(f0:GetWidth()) .. ", gap " .. tostring(gap0) .. ")")
  -- back to the fresh 760 / 539 open geometry for the seam block below
  world.character.window.width = 760
  f0:SetWidth(760)
  Win.Relayout()
  local seam38 = type(Win.WindowWidthFor) == "function" and type(Win.EnforceFrameWidth) == "function"
  check(seam38, "W38. the exact-width seam exists (Win.WindowWidthFor + Win.EnforceFrameWidth)")
  if seam38 then
  -- The pure width decision.
  local w1, c1 = Win.WindowWidthFor(539, true)
  check(w1 == 760 and c1 == 539, "W38. the width decision: 539 column + open rail = 760 (column 539)")
  local w2, c2 = Win.WindowWidthFor(979, true)
  check(w2 == 1200 and c2 == 979, "W38. the width decision: the 1200 cap leaves a 979 column open")
  local w3, c3 = Win.WindowWidthFor(539, false)
  check(w3 == 539 and c3 == 539, "W38. the width decision: a 539 column with the rail closed = 539")
  local w4, c4 = Win.WindowWidthFor(1400, true)
  check(w4 == 1200 and c4 == 979, "W38. the width decision clamps an oversized column into the 1200 cap")
  local w4c, c4c = Win.WindowWidthFor(1400, false)
  check(w4c == 1200 and c4c == 1200, "W38. the width decision clamps an oversized column to 1200 closed")
  local w5, c5 = Win.WindowWidthFor(10, false)
  check(w5 == 379 and c5 == 379, "W38. the width decision floors the column at 379")
  for _, railOpen in ipairs({ true, false }) do
    for _, probe in ipairs({ 10, 379, 539, 600, 760, 979, 1200, 1400 }) do
      local w, c = Win.WindowWidthFor(probe, railOpen)
      check(w == c + Win.RailPart(railOpen) and w <= M.WINDOW_MAX_WIDTH
        and c >= M.COLUMN_MIN_WIDTH,
        ("W38. width == column + railPart always (railOpen=%s probe=%d → w=%s c=%s)")
          :format(tostring(railOpen), probe, tostring(w), tostring(c)))
    end
  end

  Win.Bind(rt)
  Win.Show()
  local f = frameOf(world)
  local function gapRight()
    local pr, fr = W.transcriptPane:GetRight(), f:GetRight()
    return fr - pr
  end
  local function exact(label)
    local layout = W.layout
    check(f:GetWidth() == layout.width and layout.width == layout.columnWidth + layout.railPart,
      label .. ": frame width == layout.width == column + railPart — got frame "
        .. tostring(f:GetWidth()) .. ", layout " .. tostring(layout.width) .. ", column "
        .. tostring(layout.columnWidth) .. ", rail " .. tostring(layout.railPart))
    check(math.abs(gapRight()) < 0.001,
      label .. ": the transcript pane reaches the frame's right edge (gap " .. tostring(gapRight()) .. ")")
    check(math.abs(W.header:GetWidth() - f:GetWidth()) < 0.001,
      label .. ": the header spans the full frame width")
  end

  -- (1) First draw: exact, with the layout cache opted OUT.
  exact("W38. first draw")
  check(f.userPlaced == false and (f.userPlacedCalls or 0) >= 1,
    "W38. ensureFrame calls SetUserPlaced(false): the client's layout cache never owns the frame's geometry")
  -- (2) Across the toggle, in the new order: the bounds for the NEW rail state
  -- are on before SetWidth runs.
  local boundsAtWidth = {}
  local baseSetWidth = f.SetWidth
  f.SetWidth = function(self, w)
    boundsAtWidth[#boundsAtWidth + 1] = self.resizeBounds and self.resizeBounds[1] or nil
    return baseSetWidth(self, w)
  end
  Win.SetRailOpen(false, "toggle")
  exact("W38. after closing the rail")
  check(f:GetWidth() == 539 and W.layout.columnWidth == 539,
    "W38. closing the rail lands on 539 (column 539) — got " .. tostring(f:GetWidth()))
  Win.SetRailOpen(true, "toggle")
  exact("W38. after opening the rail")
  check(f:GetWidth() == 760 and W.layout.columnWidth == 539,
    "W38. opening the rail lands on 760 (column 539) — got " .. tostring(f:GetWidth()))
  check(boundsAtWidth[1] == 379 and boundsAtWidth[2] == 600,
    "W38. the resize bounds for the NEW rail state are applied BEFORE SetWidth (379 closing, 600 opening) — got "
      .. tostring(boundsAtWidth[1]) .. ", " .. tostring(boundsAtWidth[2]))
  f.SetWidth = baseSetWidth

  -- (3) The drag stop clears the user-placed flag StartMoving sets.
  f.userPlaced = true
  f:GetScript("OnDragStop")(f)
  check(f.userPlaced == false, "W38. OnDragStop clears user-placed (StartMoving sets it; the cache would own the frame)")

  -- (4) The client's layout cache restores an oversized width: the next Relayout
  -- pulls it back to the 1200 cap with column 979.
  f:SetSize(1300, 520)
  check(f:GetWidth() == 1300, "precondition: the frame was left at the cached 1300px width")
  Win.Relayout()
  exact("W38. after a layout-cache restore (1300px)")
  check(f:GetWidth() == 1200 and W.layout.columnWidth == 979,
    "W38. the 1300px restore is pulled back to the 1200 cap (column 979) — got " .. tostring(f:GetWidth()))
  -- (5) An opposing anchor pair pins the width: Relayout collapses back to the
  -- one saved anchor point and sets the exact width.
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
  f:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -100, 100)
  check(f:GetWidth() > 1200, "precondition: two opposing anchors pin the width wide (got " .. tostring(f:GetWidth()) .. ")")
  Win.Relayout()
  check(f:GetNumPoints() == 1, "W38. an opposing anchor pair is collapsed to ONE saved point")
  exact("W38. after an anchor-pinned width")
  -- (6) Login with any saved size: every variant lands exact.
  local variants = {
    { "fresh", nil },
    { "legacy 900 open", { window = { anchorPoint = "CENTER", relativePoint = "CENTER",
      x = 0, y = 0, width = 900, height = 560, contactsWidth = 300, contactsCollapsed = false } } },
    { "legacy 900 collapsed", { window = { anchorPoint = "CENTER", relativePoint = "CENTER",
      x = 0, y = 0, width = 900, height = 560, contactsWidth = 300, contactsCollapsed = true } } },
    { "legacy 1040 topleft", { window = { anchorPoint = "TOPLEFT", relativePoint = "TOPLEFT",
      x = 64, y = -48, width = 1040, height = 600, contactsWidth = 260 } } },
    { "v2 open 641", { window = { width = 641, height = 460, railOpen = true, layoutVersion = 2 } } },
    { "v2 open 660", { window = { width = 660, height = 460, railOpen = true, layoutVersion = 2 } } },
    { "v2 closed 420", { window = { width = 420, height = 460, railOpen = false, layoutVersion = 2 } } },
    { "v2 closed 660", { window = { width = 660, height = 460, railOpen = false, layoutVersion = 2 } } },
    { "v2 open 900", { window = { width = 900, height = 460, railOpen = true, layoutVersion = 2 } } },
    { "v2 open 960", { window = { width = 960, height = 460, railOpen = true, layoutVersion = 2 } } },
    { "v2 open 1200", { window = { width = 1200, height = 460, railOpen = true, layoutVersion = 2 } } },
    { "v2 closed 1200", { window = { width = 1200, height = 460, railOpen = false, layoutVersion = 2 } } },
    { "v2 garbage", { window = { width = "abc", height = -5, railOpen = true, layoutVersion = 2 } } },
  }
  for _, variant in ipairs(variants) do
    local w = freshWorld({ characterState = variant[2] and { window = variant[2].window } or nil })
    w.Win.Bind(w.rt)
    w.Win.Show()
    local vf = frameOf(w)
    local layout = w.W.layout
    local vgap = vf:GetRight() - w.W.transcriptPane:GetRight()
    check(vf:GetWidth() == layout.width and layout.width == layout.columnWidth + layout.railPart
      and math.abs(vgap) < 0.001,
      ("W38. login with a saved size (%s): frame %s, layout %s, column %s, rail %s, gap %s")
        :format(variant[1], tostring(vf:GetWidth()), tostring(layout.width),
          tostring(layout.columnWidth), tostring(layout.railPart), tostring(vgap)))
  end
  end
end

-- ── W39: the legacy-state first-load replay (Defect 1 investigation) ─────────
-- After #464 merged, the first COLD start ran the new code against the
-- pre-#464 saved state (Layout B, layoutVersion 2) and whispers were inert;
-- a /reload then worked and a whisper came through. The investigation found no
-- reproducible failure in the module (verdict on the card:
-- unconfirmed-first-load-state — no code change). These checks pin the replay
-- so the tested states stay honest: the exact state shapes found on disk
-- (Fixturechar 17:32 / 17:40, Otherchar-TestRealm 16:02, and a pre-Layout-B
-- shape with no layoutVersion), scrubbed, must Enable, arm every ingest event,
-- record a whisper and paint it.
do
  local function legacyAccount()
    return {
      schemaVersion = 1,
      conversations = {
        ["bnet::BN::contact one#1629"] = {
          conversationKey = "bnet::BN::contact one#1629", channel = "BN",
          displayName = "Contact One#1629", contactDisplayName = "Contact One#1629",
          battleTag = "Contact One#1629", bnetAccountID = 19,
          unreadCount = 0, unreadActivityCount = 0,
          lastActivityAt = 1000000 - 600, lastIncomingAt = 1000000 - 600,
          messages = {
            { id = "240", lineID = 240, direction = "out", kind = "user",
              senderName = "Mightie", senderClassTag = "PALADIN",
              text = "Oh hey dare", sentAt = 1000000 - 900 },
            { id = "264", lineID = 264, direction = "in", kind = "user",
              playerName = "Contact One#1629", channel = "BN", classTag = "PALADIN",
              text = "oh herro", sentAt = 1000000 - 600 },
          },
        },
        ["wow::WOW::contact two"] = {
          conversationKey = "wow::WOW::contact two", channel = "WOW",
          displayName = "Contact Two", contactDisplayName = "Contact Two",
          unreadCount = 0, unreadActivityCount = 0,
          lastActivityAt = 1000000 - 300, lastIncomingAt = 1000000 - 400,
          messages = {
            { id = "517", lineID = 517, direction = "in", kind = "user",
              playerName = "Contact Two", channel = "WOW", classTag = "WARRIOR",
              text = "i might have a rough time in here", sentAt = 1000000 - 400 },
            { id = "236", lineID = 236, direction = "out", kind = "user",
              senderName = "Mightie", senderClassTag = "PALADIN",
              text = "hey dare", sentAt = 1000000 - 300 },
          },
        },
      },
      settings = { hideFromDefaultChat = false },
    }
  end
  local shapes = {
    { "fixturechar 17:32 (the state the /reload loaded)", {
      window = { minimized = false, railOpen = true, width = 660.0000610351562,
        anchorPoint = "CENTER", x = -104.8891067504883, relativePoint = "CENTER",
        height = 508.3335876464844, layoutVersion = 2, y = 96.38884735107422 },
      icon = { anchorPoint = "RIGHT", x = -485.1107177734375, y = -245.7778015136719,
        relativePoint = "RIGHT" },
      activeConversationKey = "wow::WOW::contact two", contactsTabMode = "whispers",
    } },
    { "warlock 16:02 (written by the pre-#464 build)", {
      window = { minimized = false, railOpen = true, width = 660.0000610351562,
        anchorPoint = "TOP", x = 82.6662826538086, relativePoint = "TOP",
        height = 569.4443969726562, layoutVersion = 2, y = -121.4445877075195 },
      icon = { anchorPoint = "BOTTOMRIGHT", x = -302.2218627929688, y = 243.3333892822266,
        relativePoint = "BOTTOMRIGHT" },
      activeConversationKey = "bnet::BN::contact one#1629", contactsTabMode = "whispers",
    } },
    { "pre-Layout-B (no layoutVersion)", {
      window = { minimized = false, contactsWidth = 300, width = 900,
        anchorPoint = "CENTER", x = -34.4443359375, relativePoint = "CENTER",
        height = 560.0000610351562, y = 143.3333435058594, contactsCollapsed = false },
      icon = { anchorPoint = "RIGHT", x = -506.1099243164063, y = -100.0002059936523,
        relativePoint = "RIGHT" },
      activeConversationKey = "bnet::BN::contact one#1629", contactsTabMode = "whispers",
    } },
  }
  for _, shape in ipairs(shapes) do
    _G.MightiePackWhisperDB = legacyAccount()
    _G.MightiePackWhisperCharDB = shape[2]
    _G.C_AddOns = {
      GetNumAddOns = function() return 1 end,
      GetAddOnName = function(i) return i == 1 and "MightiePack" or nil end,
    }
    _G.ChatFrameUtil = {
      AddMessageEventFilter = function() end,
      RemoveMessageEventFilter = function() end,
    }
    _G.GetRealmName = function() return "Testrealm" end
    _G.UnitName = function(unit) if unit == "player" then return "Mightie" end return nil end
    _G.UnitClass = function() return "Paladin", "PALADIN" end
    _G.UnitGUID = function() return "Player-6796-00000001" end
    _G.BNGetInfo = function() return 14 end
    _G.InCombatLockdown = function() return false end
    local world = freshWorld({ clock = { now = 1000000 } })
    local W = world.W
    local def = {}
    local okEnable, enableResult = pcall(W.Enable, def)
    check(okEnable and enableResult == true,
      ("W39. %s: Enable succeeds on the legacy state (%s)"):format(shape[1], tostring(enableResult)))
    local rt = W.runtime
    local frame = rt ~= nil and rt.eventFrame or nil
    check(frame ~= nil, "W39. " .. shape[1] .. ": the runtime and its ingest event frame exist")
    local registered = type(frame) == "table" and frame._registered or nil
    local nRegistered = 0
    if type(registered) == "table" then
      for _ in pairs(registered) do nRegistered = nRegistered + 1 end
    end
    check(nRegistered == #W.Ingest.EVENTS,
      ("W39. %s: every ingest event is registered (%d of %d)")
        :format(shape[1], nRegistered, #W.Ingest.EVENTS))
    if type(frame) == "table" and frame.scripts ~= nil and frame.scripts.OnEvent ~= nil then
      local okInject, injectErr = pcall(frame.scripts.OnEvent, frame, "CHAT_MSG_WHISPER", "whisepre!",
        "Contact Two", "Common", nil, nil, nil, 0, 0, "", 0, 4332, "Player-6796-006A0FE8")
      check(okInject, "W39. " .. shape[1] .. ": the whisper event dispatches: " .. tostring(injectErr))
      local conv = rt.store.conversations["wow::WOW::contact two"]
      check(conv ~= nil and conv.lastPreview == "whisepre!" and #conv.messages == 3,
        ("W39. %s: the whisper is recorded in its conversation (%s messages, preview %s)")
          :format(shape[1], tostring(conv and #conv.messages), tostring(conv and conv.lastPreview)))
      W.Window.Show()
      W.Window.Flush()
      local shown = 0
      for _, row in ipairs(W.transcriptRows or {}) do
        if row:IsShown() then shown = shown + 1 end
      end
      check(shown > 0, "W39. " .. shape[1] .. ": the window paints the thread (" .. shown .. " rows)")
      W.Window.Hide()
    else
      check(false, "W39. " .. shape[1] .. ": no OnEvent handler on the ingest event frame")
    end
  end
  _G.MightiePackWhisperDB, _G.MightiePackWhisperCharDB = nil, nil
  _G.C_AddOns, _G.ChatFrameUtil = nil, nil
  _G.UnitName, _G.UnitClass, _G.UnitGUID, _G.BNGetInfo = nil, nil, nil, nil
  _G.GetRealmName, _G.InCombatLockdown = nil, nil
end

-- ── Fix round (standalone refactor): channel pick slot + clean search bar ──
do
  local world = freshWorld()
  local Win, rt, W = world.Win, world.rt, world.W
  local M = Win.METRICS
  local T = world.pkg.Theme
  Win.Bind(rt)
  Win.Show()
  -- Whispers: no search pencil, no channel pick strip.
  check(W.searchPencil == nil and W.channelPick:IsShown() == false,
    "N4: Whispers tab has no search pencil and hides the channel pick strip")
  -- Groups: channel pick strip hidden.
  Win.SelectTab("groups")
  Win.Relayout()
  check(W.searchPencil == nil and W.channelPick:IsShown() == false,
    "N4: Groups tab hides the channel pick strip")
  -- Channels: channel pick band shows inside the sidebar directly below the search bar.
  Win.SelectTab("channels")
  Win.Relayout()
  local cp, crel = W.channelPick:GetPoint(1)
  check(W.channelPick:IsShown() == true and cp == "TOPLEFT" and crel == W.contactsPane,
    "N4: Channels tab shows the + Channels bar inside the left sidebar below search")
  -- Standalone shell checks: top bar, overlapping title pill, contact header, orb menu.
  check(W.header:GetHeight() == 36, "UI: top bar is 36px tall")
  check(W.composeBtn ~= nil and W.rosterBtn ~= nil and W.clearBtn ~= nil
    and W.railToggle ~= nil and W.settingsBtn ~= nil and W.closeBtn ~= nil,
    "UI: top bar carries compose, roster, clear, railToggle, settings, and single close button")
  check(W.titlePill ~= nil and W.titlePill:GetHeight() == M.TITLE_PILL_HEIGHT
    and W.titlePill.bg ~= nil and W.titlePill.bg:GetTexture() == T.MediaPath(T.media.plaqueBg)
    and W.titlePill.label ~= nil and math.abs(W.titlePill.label.color[1] - T.R("hearthCream")) < 0.002,
    "UI: overlapping top-center Whispers title pill reuses Home's plaqueBg + hearthCream")
  check(W.chromeOverlay ~= nil and W.chromeOverlay.edge ~= nil and W.lodgeCorners ~= nil
    and #W.lodgeCorners == 4,
    "UI: outer gold frame border renders on W.chromeOverlay with Home's filigree corners")
  check(W.searchBg._roundedSurface ~= nil and W.searchBg._roundedSurface.corner == 4
    and W.composerBg._roundedSurface ~= nil and W.composerBg._roundedSurface.corner == 4
    and W.inviteBtn._roundedSurface ~= nil and W.inviteBtn._roundedSurface.corner == 4
    and W.closeBtn._roundedSurface ~= nil and W.closeBtn._roundedSurface.corner == 4,
    "UI: search, composer, Invite, and close button all use 4px rounded 9-slice surfaces")
  -- Verify rounded mode tabs & both Whispers and Groups views.
  local tafR = T.R("tabActiveFill")
  local bfR = T.R("borderFocus")
  local bgHR = T.R("bgHeader")
  local bsR = T.R("borderSubtle")
  Win.SelectTab("whispers")
  Win.PaintTabs()
  check(W.tabs.whispers.button._roundedSurface ~= nil
    and math.abs(W.tabs.whispers.button._roundedSurface.fillColor[1] - tafR) < 0.002
    and math.abs(W.tabs.whispers.button._roundedSurface.borderColor[1] - bfR) < 0.002
    and math.abs(W.tabs.groups.button._roundedSurface.fillColor[1] - bgHR) < 0.002
    and math.abs(W.tabs.groups.button._roundedSurface.borderColor[1] - bsR) < 0.002,
    "UI: Whispers tab active wears tabActiveFill + borderFocus; Groups inactive wears bgHeader + borderSubtle")
  Win.SelectTab("groups")
  Win.PaintTabs()
  check(math.abs(W.tabs.groups.button._roundedSurface.fillColor[1] - tafR) < 0.002
    and math.abs(W.tabs.groups.button._roundedSurface.borderColor[1] - bfR) < 0.002
    and math.abs(W.tabs.whispers.button._roundedSurface.fillColor[1] - bgHR) < 0.002,
    "UI: Groups tab active switches rounded 9-slice highlight cleanly")
  local gconv = addConversation(world, "thread::GUILD", { channel = "GUILD", family = "group", title = "Guild", displayName = "Guild" })
  gconv.messages = {
    { id = "gm1", direction = "in", kind = "user", text = "-__-", sentAt = 100, playerName = "Guildmate" },
    { id = "gm2", direction = "out", kind = "user", text = "lol", sentAt = 110 },
  }
  Win.Select("thread::GUILD")
  Win.PaintHeaderThread()
  check(W.inviteBtn:IsShown() == false, "UI: Invite button hides on group/channel thread")
  local gRow1, gRow2 = W.transcriptRows[1], W.transcriptRows[2]
  check(gRow1._bubble._roundedSurface ~= nil and gRow1._bubble._roundedSurface.corner == 6
    and gRow2._bubble._roundedSurface ~= nil and gRow2._bubble._roundedSurface.corner == 6,
    "UI: Groups thread renders 6px rounded 9-slice incoming/outgoing bubbles")
  check(gRow2._seen:IsShown() == false, "UI: Groups thread omits Seen receipt")
  -- Short bubble text alignment: strictly LEFT-aligned at 12px pad, min bubble width 44px.
  check(M.BUBBLE_MIN_INNER == 20 and Win.BubbleWidth(1, 500) == 44,
    "UI: short bubble min width is 44px (20px inner + 2x12 pad)")
  check(gRow1._text.justify == "LEFT" and gRow2._text.justify == "LEFT",
    "UI: short messages ('-__-', 'lol') are strictly left-aligned")
  local g1p, _, g1r, g1x, g1y = gRow1._text:GetPoint(1)
  local g2p, _, g2r, g2x, g2y = gRow2._text:GetPoint(1)
  check(g1p == "TOPLEFT" and g1r == "TOPLEFT" and g1x == 12 and g1y == -8
    and g2p == "TOPLEFT" and g2r == "TOPLEFT" and g2x == 12 and g2y == -8,
    "UI: short messages anchor TOPLEFT cleanly at (12, -8)")
  check(gRow1._bubble:GetWidth() >= 44 and gRow1._bubble:GetWidth() <= 60
    and gRow2._bubble:GetWidth() >= 44 and gRow2._bubble:GetWidth() <= 60,
    "UI: short messages stay snug (got " .. tostring(gRow1._bubble:GetWidth())
      .. ", " .. tostring(gRow2._bubble:GetWidth()) .. ")")
  Win.SelectTab("whispers")
  local alice = addConversation(world, "wow::WOW::ui_alice", { channel = "WOW", displayName = "Alice" })
  local linkSample = "|cff1eff00|Hitem:2002:0:0:0:0:0:0:0|h[Wool :fire: {rt1} Cloth]|h|r"
  alice.messages = {
    { id = "em1", direction = "in", kind = "user",
      text = "Focus {rt8} " .. linkSample .. " <3", sentAt = 120, playerName = "Alice" },
  }
  Win.Select("wow::WOW::ui_alice")
  Win.PaintHeaderThread()
  check(W.inviteBtn:IsShown() == true, "UI: Invite button shows on whisper conversation")
  check(W.contactHeader:GetHeight() == 56 and W.inviteBtn ~= nil and W.headerBadge == nil,
    "UI: 56px contact header has compact Invite button and no (Uses MP) badge")
  -- Disabled Invite button contrast: whisperTextMuted at 0.85 alpha, borderSubtle at 1.0.
  W.inviteBtn:Disable()
  local wmR, wmG, wmB = T.R("whisperTextMuted")
  local bsR2, bsG2, bsB2 = T.R("borderSubtle")
  check(W.inviteBtn._label.color ~= nil
    and math.abs(W.inviteBtn._label.color[1] - wmR) < 0.002
    and math.abs(W.inviteBtn._label.color[2] - wmG) < 0.002
    and math.abs(W.inviteBtn._label.color[3] - wmB) < 0.002
    and math.abs(W.inviteBtn._label.color[4] - 0.85) < 0.002,
    "UI: disabled Invite label lifts to whisperTextMuted at 0.85 alpha")
  check(W.inviteBtn._roundedSurface ~= nil
    and math.abs(W.inviteBtn._roundedSurface.borderColor[1] - bsR2) < 0.002
    and math.abs(W.inviteBtn._roundedSurface.borderColor[4] - 1.0) < 0.002,
    "UI: disabled Invite button keeps borderSubtle at full alpha")
  -- Emoji bubble render-time |T...|t substitution (stored text & hyperlinks untouched).
  local emText = W.transcriptRows[1]._text:GetText()
  check(emText:find("UI%-RaidTargetingIcons:16:16:0:0:256:256:192:256:64:128|t", 1, false) ~= nil
    and emText:find("whisper%-emoji%-atlas%.tga:16:16:0:0:128:128:", 1, false) ~= nil
    and emText:find(linkSample, 1, true) ~= nil,
    "UI: bubble renders {rt8} and <3 as |T...|t escapes without corrupting |Hitem:...|h")
  check(alice.messages[1].text == "Focus {rt8} " .. linkSample .. " <3",
    "UI: bubble rendering never mutates stored message text")
  -- Emoji popover anchor (BOTTOMRIGHT -> W.emojiBtn TOPRIGHT, 0, 12), rounded 9-slice
  -- with no residual square backdrop, graphical textures on rows 1-3 and pure ASCII on row 4.
  Win.ToggleEmojiPalette()
  local ep, eRel, eRelPt, ex, ey = W.emojiPalette:GetPoint(1)
  check(ep == "BOTTOMRIGHT" and eRel == W.emojiBtn and eRelPt == "TOPRIGHT" and ex == 0 and ey == 12,
    "UI: emoji popover anchors BOTTOMRIGHT to W.emojiBtn TOPRIGHT at (0, 12) (got "
      .. tostring(ep) .. "/" .. tostring(eRelPt) .. " " .. tostring(ex) .. "," .. tostring(ey) .. ")")
  check(type(W.emojiPalette._roundedSurface) == "table"
    and W.emojiPalette._roundedSurface.corner == 6
    and W.emojiPalette.backdrop == nil,
    "UI: emoji popover uses 6px rounded 9-slice surface with cleared square backdrop")
  local texCells, asciiCells = 0, 0
  for _, child in ipairs(W.emojiPalette.children or {}) do
    if type(child) == "table" and type(child._entry) == "table" then
      if child._entry.kind == "raid" or child._entry.kind == "atlas" then
        if type(child._iconTex) == "table" then texCells = texCells + 1 end
      elseif child._entry.kind == "ascii" then
        if type(child._glyphText) == "table" then asciiCells = asciiCells + 1 end
      end
    end
  end
  check(texCells == 24 and asciiCells == 8,
    "UI: emoji popover builds 24 graphical texture cells (8 raid + 16 atlas) and 8 ASCII cells (got "
      .. texCells .. "/" .. asciiCells .. ")")
  Win.CloseEmojiPalette()
  -- Orb right-click quick menu options & select.
  local orbOpts = Win.OrbMenuOptions()
  check(type(orbOpts) == "table" and #orbOpts == 4
    and orbOpts[1].value == "toggle_mute" and orbOpts[2].value == "toggle_lock"
    and orbOpts[3].value == "mark_all_read" and orbOpts[4].value == "settings",
    "UI: orb right-click quick menu exposes mute, lock, mark read, and settings")
  local savedSet = W.SetUserSetting
  local settingsMap = {}
  W.SetUserSetting = function(k, v) settingsMap[k] = v; return true end
  check(Win.OrbMenuSelect({ value = "toggle_lock" }) == true and settingsMap.lockWindowPosition == true,
    "UI: OrbMenuSelect toggle_lock writes lockWindowPosition")
  W.SetUserSetting = savedSet
  alice.unreadCount = 2
  check(Win.OrbMenuSelect({ value = "mark_all_read" }) == 1 and alice.unreadCount == 0,
    "UI: OrbMenuSelect mark_all_read clears unread counts")

  -- P8-02: orb OnClick dispatches RightButton -> orbMenu:OpenAt (no toggle),
  -- MiddleButton -> neither orbMenu:OpenAt nor Win.Toggle.
  local orbOpenCalls, orbToggleCalls = 0, 0
  local origOpenAt = W.orbMenu.OpenAt
  local origToggle = Win.Toggle
  W.orbMenu.OpenAt = function() orbOpenCalls = orbOpenCalls + 1 end
  Win.Toggle = function() orbToggleCalls = orbToggleCalls + 1 end
  W.icon:GetScript("OnClick")(W.icon, "RightButton")
  check(orbOpenCalls == 1 and orbToggleCalls == 0,
    "P8-02: orb RightButton opens orbMenu without toggling the window")
  orbOpenCalls, orbToggleCalls = 0, 0
  W.icon:GetScript("OnClick")(W.icon, "MiddleButton")
  check(orbOpenCalls == 0 and orbToggleCalls == 0,
    "P8-02: orb MiddleButton neither opens orbMenu nor toggles the window")
  W.orbMenu.OpenAt = origOpenAt
  Win.Toggle = origToggle

  -- P8-07: tab hover paints borderFrame on actual slice vertexColors; toast
  -- close button hover/click; T.ClassWash contract pin (defined on T, unused by
  -- standalone Whispers neutral bubbles).
  Win.SelectTab("whispers")
  W.tabs.groups.hover = true
  Win.PaintTabs()
  local bfFrameR, bfFrameG, bfFrameB = T.R("borderFrame")
  local gHoverBorder = W.tabs.groups.button._roundedSurface.border
  local gHoverOk = true
  for _, tex in pairs(gHoverBorder) do
    local vc = tex.vertexColor
    if vc == nil or math.abs(vc[1] - bfFrameR) >= 0.002
      or math.abs(vc[2] - bfFrameG) >= 0.002 or math.abs(vc[3] - bfFrameB) >= 0.002 then
      gHoverOk = false
    end
  end
  check(gHoverOk, "P8-07: hovered inactive tab paints borderFrame on all 8 border slices")
  W.tabs.groups.hover = false
  Win.PaintTabs()

  local savedInCombat = _G.InCombatLockdown
  _G.InCombatLockdown = function() return false end
  Win.Hide()
  Win.Toast("wow::WOW::ui_alice", { kind = "user", direction = "in", playerName = "Alice", text = "ping" }, false)
  local tc = W.toastClose
  check(type(tc) == "table" and W.toast:IsShown() == true, "P8-07: toast close button exists when toast shown")
  local dmR, dmG, dmB = T.R("dangerMuted")
  local wpR, wpG, wpB = T.R("whisperTextPrimary")
  tc:GetScript("OnEnter")(tc)
  check(tc._hover == true
    and tc.backdropColor ~= nil
    and math.abs(tc.backdropColor[1] - dmR) < 0.002
    and math.abs(tc.backdropColor[2] - dmG) < 0.002
    and math.abs(tc.backdropColor[3] - dmB) < 0.002
    and math.abs(tc.backdropColor[4] - 0.14) < 0.002
    and tc.backdropBorderColor ~= nil
    and math.abs(tc.backdropBorderColor[1] - dmR) < 0.002
    and math.abs(tc.backdropBorderColor[4] - 0.65) < 0.002
    and tc._label ~= nil and tc._label.color ~= nil
    and math.abs(tc._label.color[1] - wpR) < 0.002
    and math.abs(tc._label.color[2] - wpG) < 0.002
    and math.abs(tc._label.color[3] - wpB) < 0.002,
    "P8-07: hovering toast close button sets hover state and paints dangerMuted wash + edge + whisperTextPrimary label")
  tc:GetScript("OnLeave")(tc)
  check(tc._hover == false and tc.backdropColor ~= nil and math.abs(tc.backdropColor[4]) < 0.002,
    "P8-07: leaving toast close button clears hover state and restores transparent fill")
  tc:GetScript("OnClick")(tc)
  check(W.toast:IsShown() == false, "P8-07: clicking toast close button hides the toast")
  _G.InCombatLockdown = savedInCombat

  -- T.ClassWash status pin: helper remains available on Theme (returns class wash
  -- for known class and neutral base for unknown), though standalone Whispers
  -- intentionally uses neutral bgBubbleIn / bgBubbleOut instead of T.ClassWash.
  local cwKnown = { T.ClassWash("bubbleWashIn", "MAGE") }
  local cwNil = { T.ClassWash("bubbleWashIn", nil) }
  local biR, biG, biB = T.R("bubbleIn")
  check(type(T.ClassWash) == "function" and #cwKnown >= 3
    and math.abs(cwNil[1] - biR) < 0.002 and math.abs(cwNil[2] - biG) < 0.002
    and math.abs(cwNil[3] - biB) < 0.002,
    "P8-07: T.ClassWash remains defined on Theme and falls back to bubbleIn when class is nil")

  -- P9-02 & P9-03: assert actual tex.vertexColor across ALL 9 fill + 8 border
  -- textures on rounded surfaces and all 8 W.chromeOverlay.edge slices, plus
  -- exact 9-slice 1/3, 2/3 texCoord splits and 12x12 outer frame corners.
  local function assertAllVertexColor(pieces, expectedCount, er, eg, eb, ea, label)
    local n = 0
    for name, tex in pairs(pieces or {}) do
      n = n + 1
      local vc = tex.vertexColor
      local ok = vc ~= nil
        and math.abs(vc[1] - er) < 0.002
        and math.abs(vc[2] - eg) < 0.002
        and math.abs(vc[3] - eb) < 0.002
        and (ea == nil or math.abs(vc[4] - ea) < 0.002)
      check(ok, label .. " slice " .. tostring(name) .. " vertexColor mismatch")
    end
    check(n == expectedCount, label .. " slice count expected " .. expectedCount .. " got " .. n)
  end
  local T3 = 1 / 3
  local expectedUV = {
    tl = { 0, T3, 0, T3 },
    tr = { 2 * T3, 1, 0, T3 },
    bl = { 0, T3, 2 * T3, 1 },
    br = { 2 * T3, 1, 2 * T3, 1 },
    top = { T3, 2 * T3, 0, T3 },
    bottom = { T3, 2 * T3, 2 * T3, 1 },
    left = { 0, T3, T3, 2 * T3 },
    right = { 2 * T3, 1, T3, 2 * T3 },
    center = { T3, 2 * T3, T3, 2 * T3 },
  }
  local function assertSliceUVs(pieces, expectedCount, label)
    local n = 0
    for name, tex in pairs(pieces or {}) do
      n = n + 1
      local tcCoord = tex.texCoord
      local exp = expectedUV[name]
      local ok = tcCoord ~= nil and exp ~= nil
        and math.abs(tcCoord[1] - exp[1]) < 0.0005
        and math.abs(tcCoord[2] - exp[2]) < 0.0005
        and math.abs(tcCoord[3] - exp[3]) < 0.0005
        and math.abs(tcCoord[4] - exp[4]) < 0.0005
      check(ok, label .. " slice " .. tostring(name) .. " texCoord 1/3 split mismatch")
    end
    check(n == expectedCount, label .. " UV slice count expected " .. expectedCount .. " got " .. n)
  end

  local inR2, inG2, inB2, inA2 = T.R("bgBubbleIn")
  local bsR3, bsG3, bsB3, bsA3 = T.R("borderSubtle")
  local outR2, outG2, outB2, outA2 = T.R("bgBubbleOut")
  local bboR2, bboG2, bboB2, bboA2 = T.R("borderBubbleOut")
  assertAllVertexColor(gRow1._bubble._roundedSurface.fill, 9, inR2, inG2, inB2, inA2, "P9-02 incoming bubble fill")
  assertAllVertexColor(gRow1._bubble._roundedSurface.border, 8, bsR3, bsG3, bsB3, bsA3, "P9-02 incoming bubble border")
  assertAllVertexColor(gRow2._bubble._roundedSurface.fill, 9, outR2, outG2, outB2, outA2, "P9-02 outgoing bubble fill")
  assertAllVertexColor(gRow2._bubble._roundedSurface.border, 8, bboR2, bboG2, bboB2, bboA2, "P9-02 outgoing bubble border")
  local bfR2, bfG2, bfB2, bfA2 = T.R("borderFrame")
  assertAllVertexColor(W.chromeOverlay.edge, 8, bfR2, bfG2, bfB2, bfA2, "P9-02 chromeOverlay.edge")

  assertSliceUVs(gRow1._bubble._roundedSurface.fill, 9, "P9-03 roundFill")
  assertSliceUVs(gRow1._bubble._roundedSurface.border, 8, "P9-03 roundBorder")
  assertSliceUVs(W.chromeOverlay.edge, 8, "P9-03 chromeOverlay.edge")
  for _, cName in ipairs({ "tl", "tr", "bl", "br" }) do
    local cTex = W.chromeOverlay.edge[cName]
    check(type(cTex) == "table" and cTex:GetWidth() == 12 and cTex:GetHeight() == 12,
      "P9-03 chromeOverlay.edge corner " .. cName .. " is 12x12")
  end
end

-- ── N31-C2: inCombatLockdown reads ONLY InCombatLockdown (fail closed) ───────
do
  local world = freshWorld({ clock = { now = 8000 } })
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  local dan = addConversation(world, "wow::WOW::dan", {
    channel = "WOW", displayName = "Dan", contactDisplayName = "Dan", factionName = "Alliance",
  })
  dan.messages = { { id = "d1", direction = "in", kind = "user", text = "hi", sentAt = 100, playerName = "Dan" } }
  _G.C_FriendList = Strict.friendList({ friends = { Dan = { connected = true } }, ignored = {} })
  _G.UnitName = function(unit) if unit == "player" then return "Alice" end return nil end
  _G.UnitFactionGroup = function(unit) if unit == "player" then return "Alliance" end return nil end
  _G.UnitIsConnected = function(name) if name == "Dan" then return true end return nil end
  _G.IsInGroup = function() return false end
  _G.IsInRaid = function() return false end
  _G.GetNumGroupMembers = function() return 0 end
  _G.UnitInParty = function() return false end
  _G.UnitInRaid = function() return false end
  _G.GetNumGuildMembers = function() return 1 end
  _G.GetGuildRosterInfo = function(index) if index == 1 then return "Alice" end return nil end

  local affectingCombat = false
  local lockdown = false
  local lockdownThrows = false
  _G.UnitAffectingCombat = function(unit) return unit == "player" and affectingCombat end
  _G.InCombatLockdown = function()
    if lockdownThrows then error("lockdown probe failed") end
    return lockdown
  end

  Win.Show()
  check(Win.OpenContextMenu("wow::WOW::dan", "rail", 600, 500) == true,
    "N31-C2: precondition contact menu opens for Dan")
  local btn = W.secureTarget
  check(type(btn) == "table" and btn:IsShown() == true,
    "N31-C2: precondition secure Target row is shown")

  -- PLAYER_REGEN_DISABLED: UnitAffectingCombat is true, InCombatLockdown is false.
  C.protectedCalls = {}
  affectingCombat = true
  lockdown = false
  W._combatFrame:GetScript("OnEvent")(W._combatFrame, "PLAYER_REGEN_DISABLED")
  check(btn:IsShown() == false and W._secureTargetHidePending == nil,
    "N31-C2: PLAYER_REGEN_DISABLED with UnitAffectingCombat=true and InCombatLockdown=false hides immediately")

  -- Lockdown active: CloseSecureTarget defers.
  affectingCombat = false
  lockdown = false
  Win.OpenContextMenu("wow::WOW::dan", "rail", 600, 500)
  check(btn:IsShown() == true, "N31-C2: precondition re-opened secure Target row")
  lockdown = true
  check(Win.CloseSecureTarget() == false and btn:IsShown() == true and W._secureTargetHidePending == true,
    "N31-C2: InCombatLockdown=true defers Hide and sets _secureTargetHidePending")

  -- Throwing InCombatLockdown fails closed (treated as lockdown).
  W._secureTargetHidePending = nil
  lockdownThrows = true
  check(Win.CloseSecureTarget() == false and btn:IsShown() == true and W._secureTargetHidePending == true,
    "N31-C2: throwing InCombatLockdown fails closed and defers Hide")

  -- Cleanup out of combat.
  lockdownThrows = false
  lockdown = false
  Win.CloseSecureTarget()
  check(btn:IsShown() == false and W._secureTargetHidePending == nil,
    "N31-C2: cleanup hides secure Target row out of lockdown")
  _G.UnitAffectingCombat = nil
  _G.InCombatLockdown = nil
  Win.Hide()
end

-- ── N31-C3: Escape propagation re-arm deferred across combat ─────────────────
do
  local world = freshWorld({ clock = { now = 8100 } })
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  Win.Show()
  local f = W.frame
  local combat = false
  local combatThrows = false
  local savedInCombat = world.pkg and world.pkg.InCombat
  _G.InCombatLockdown = function()
    if combatThrows then error("lockdown failed") end
    return combat
  end
  if type(world.pkg) == "table" then
    world.pkg.InCombat = nil
  end

  local calls = {}
  local baseSetProp = f.SetPropagateKeyboardInput
  function f:SetPropagateKeyboardInput(flag)
    calls[#calls + 1] = flag
    baseSetProp(self, flag)
  end

  -- Escape clears propagation and must NOT re-arm synchronously in OnHide.
  f:GetScript("OnKeyDown")(f, "ESCAPE")
  check(f:IsShown() == false, "N31-C3: Escape hides the window")
  check(f:GetPropagateKeyboardInput() == false,
    "N31-C3: Escape leaves keyboard propagation OFF (OnHide does not re-arm)")
  check(W._propagateNeedsRearm == true,
    "N31-C3: Escape sets W._propagateNeedsRearm = true")
  check(#calls == 1 and calls[1] == false,
    "N31-C3: Escape calls SetPropagateKeyboardInput(false) once without re-arming (got "
      .. tostring(#calls) .. ")")

  -- Reopening during combat must NOT call SetPropagateKeyboardInput(true).
  combat = true
  Win.Show()
  check(f:IsShown() == true, "N31-C3: window reopens during combat")
  check(#calls == 1 and f:GetPropagateKeyboardInput() == false and W._propagateNeedsRearm == true,
    "N31-C3: OnShow in combat skips SetPropagateKeyboardInput(true) and keeps _propagateNeedsRearm")

  -- Throwing InCombatLockdown also blocks re-arm (fail closed).
  combatThrows = true
  W._combatFrame:GetScript("OnEvent")(W._combatFrame, "PLAYER_REGEN_ENABLED")
  check(#calls == 1 and f:GetPropagateKeyboardInput() == false and W._propagateNeedsRearm == true,
    "N31-C3: PLAYER_REGEN_ENABLED with throwing InCombatLockdown fails closed and keeps _propagateNeedsRearm")

  -- PLAYER_REGEN_ENABLED out of combat re-arms propagation and clears the flag.
  combatThrows = false
  combat = false
  W._combatFrame:GetScript("OnEvent")(W._combatFrame, "PLAYER_REGEN_ENABLED")
  check(#calls == 2 and calls[2] == true and f:GetPropagateKeyboardInput() == true
    and W._propagateNeedsRearm == nil,
    "N31-C3: PLAYER_REGEN_ENABLED out of combat re-arms propagation and clears _propagateNeedsRearm")

  if type(world.pkg) == "table" then
    world.pkg.InCombat = savedInCombat
  end
  _G.InCombatLockdown = nil
  Win.Hide()
end

-- ── N31-C4: newTargetEntry is parented to newTargetBg ────────────────────────
do
  local world = freshWorld({ clock = { now = 8200 } })
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  Win.Show()
  check(type(W.newTargetBg) == "table" and type(W.newTargetEntry) == "table",
    "N31-C4: precondition newTargetBg and newTargetEntry exist")
  check(W.newTargetEntry:GetParent() == W.newTargetBg,
    "N31-C4: W.newTargetEntry is a child of W.newTargetBg")
  check(W.newTargetEntry:GetFrameLevel() == W.newTargetBg:GetFrameLevel() + 1,
    "N31-C4: W.newTargetEntry rides one frame level above W.newTargetBg")
  Win.Hide()
end

-- ── N31-C5: bubble Frame owns hyperlinks alongside RightButton menu ──────────
do
  local world = freshWorld({ clock = { now = 8300 } })
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  local carol = addConversation(world, "wow::WOW::carol", {
    channel = "WOW", displayName = "Carol", contactDisplayName = "Carol",
  })
  carol.messages = {
    { id = "c1", direction = "in", kind = "user",
      text = "Check |cff1eff00|Hitem:2002:0:0:0:0:0:0:0|h[Wool Cloth]|h|r",
      sentAt = 100, playerName = "Carol" },
  }
  Win.Show()
  Win.Select("wow::WOW::carol")
  local row = W.transcriptRows[1]
  check(type(row) == "table" and type(row._bubble) == "table" and type(row._text) == "table",
    "N31-C5: precondition bubble row rendered")
  check(row._bubble.hyperlinksEnabled == true,
    "N31-C5: row._bubble has hyperlinksEnabled == true")
  check(row._bubble:GetScript("OnHyperlinkClick") == Win.OnHyperlinkClick,
    "N31-C5: row._bubble owns Win.OnHyperlinkClick")
  check(row._bubble:GetScript("OnMouseDown") ~= nil,
    "N31-C5: row._bubble keeps its RightButton OnMouseDown handler")
  check(row._text:GetScript("OnHyperlinkClick") == nil and row._text.hyperlinksEnabled ~= true,
    "N31-C5: row._text does not own OnHyperlinkClick or hyperlinksEnabled")
  local openedMenu = false
  local origOpenMenu = Win.OpenMessageMenu
  Win.OpenMessageMenu = function() openedMenu = true end
  row._bubble:GetScript("OnMouseDown")(row._bubble, "RightButton")
  check(openedMenu == true, "N31-C5: right-clicking row._bubble still invokes OpenMessageMenu")
  Win.OpenMessageMenu = origOpenMenu
  Win.Hide()
end

if failed == 0 then
  print(("whispers_window_spec: ok (%d checks)"):format(checks))
else
  print(("whispers_window_spec: %d failure(s) of %d checks"):format(failed, checks))
  os.exit(1)
end


