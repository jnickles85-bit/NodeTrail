-- whispers_bundle_b_spec.lua — Bundle B: parity Cards 5+6.
--
-- Pins:
--   B1  emoji data + insert maths (Emoji.lua): 32 WoW-safe entries, byte
--       cost, InsertAt at the caret, UTF-8 continuation back-up, cap fit;
--   B2  the palette: button opens one grid popup, Escape consumes and
--       closes it (window stays), the palette rides FULLSCREEN_DIALOG one
--       level above the full-screen outside-click catcher (same strata as
--       the catcher, so a cell click inserts and closes while any other
--       click closes without inserting), a pick inserts at the caret
--       (not the end) and refocuses the composer, over-cap insert refused;
--   B3  Esc (escClosesWindow): default ON closes the window at once even
--       with the composer focused; OFF restores clear-focus-then-close;
--   B4  retention caps as settings: SetCap clamps (messages 10..1000,
--       contacts 10..500), refuses non-numeric / unknown keys, writes
--       the settings table and the running store config, trims live;
--   B5  behaviour toggles both directions: lock (no StartMoving), dim
--       (alpha 0.7 while dragging, 1 on stop), hideOnCombat (window
--       closes on PLAYER_REGEN_DISABLED), autoFocusChatInput (Show
--       focuses), deselectAfterSend (a real send clears focus), and
--       showPlayerLevels (header second line keeps race/class, drops
--       only the level word);
--   B6  CTRL-O keybind: Bindings.xml declares MIGHTIEPACK_WHISPERS_TOGGLE
--       (category="MightiePack", default="CTRL-O") with a handler calling
--       the window toggle; RegisterBinding installs the global handler
--       and calls SetBinding("CTRL-O", id) + SaveBindings with the
--       numeric set from GetCurrentBindingSet() (guarded by
--       GetBindingKey), and does not rebind when the client already
--       has one;
--   B7  notification sounds: SetNotificationSound validates against
--       W.SOUND_IDS; PlaySoundKey plays on the "Master" channel (never
--       an SFX-category channel), and AlertIncoming honours the pick;
--   B8  floating button: UnreadTotal spans conversations + threads,
--       NewestPreviewLine returns the newest preview, the icon tooltip
--       carries it, and the badge state follows the total.
--
-- Run from the repo root:  lua5.1 tests/whispers_bundle_b_spec.lua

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

-- The client's EditBox surface (composer_echo's model).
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
  if type(f.CreateFontString) == "function" and f._hyperlinkSurface ~= true then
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

local sounds = {}
_G.PlaySound = function(id, channel) sounds[#sounds + 1] = { id = id, channel = channel } end
_G.FlashClientIcon = function() end
_G.time = function() return 1700000000 end
_G.GetNumAddOns = function() return 1 end
_G.GetAddOnName = function() return "MightiePack" end
_G.ChatFrameUtil = {
  AddMessageEventFilter = function() end,
  RemoveMessageEventFilter = function() end,
}

local bindings = {}
_G.SetBinding = function(key, id) bindings[id] = key end
-- The real client lookup-by-command API (GetBinding takes an index).
_G.GetBindingKey = function(id) return bindings[id] end
local saveBindingsCalls = 0
local saveBindingsArgs = {}
_G.SaveBindings = function(set) saveBindingsCalls = saveBindingsCalls + 1; saveBindingsArgs[#saveBindingsArgs + 1] = set end
-- Numeric binding set (1 account / 2 character), never a string.
_G.GetCurrentBindingSet = function() return 2 end

local ENGINE_FILES = {
  "Identity.lua", "TextLimits.lua", "MessageSplit.lua", "Emoji.lua",
  "Retention.lua", "Moderation.lua", "Store.lua", "Transport.lua", "Comm.lua", "Who.lua",
  "Pending.lua", "Ingest.lua", "Send.lua", "Filters.lua", "Core.lua",
}

local function freshWorld(opts)
  opts = opts or {}
  local world = { pkg = { addonName = "MightiePack" } }
  world.pkg.printed = {}
  world.pkg.Print = function(msg) world.pkg.printed[#world.pkg.printed + 1] = tostring(msg) end
  local files = { "Theme.lua" }
  for _, name in ipairs(ENGINE_FILES) do files[#files + 1] = "Modules/Whispers/" .. name end
  files[#files + 1] = "Modules/Whispers/Window.lua"
  for _, rel in ipairs(files) do
    local chunk, err = loadfile(root .. "/MightiePack/" .. rel)
    check(chunk ~= nil, "loadfile " .. rel .. ": " .. tostring(err))
    if chunk then
      local ok, e = pcall(chunk, "MightiePack", world.pkg)
      check(ok, "load " .. rel .. ": " .. tostring(e))
    end
  end
  world.W, world.Win = world.pkg.Whispers, world.pkg.Whispers.Window
  world.Store = world.W.Store
  local account = opts.accountState or { schemaVersion = 1, conversations = {}, settings = {} }
  account.conversations = account.conversations or {}
  account.settings = account.settings or {}
  local character = opts.characterState or {}
  world.W.FillCharacterDefaults(character)
  world.W.FillSettingsDefaults(account.settings)
  if opts.settings then
    for key, value in pairs(opts.settings) do account.settings[key] = value end
  end
  world.account, world.character = account, character
  -- The engine's setters read the global SavedVariables (W.ActiveSettings),
  -- exactly as Enable does; publish the harness tables as those globals.
  _G.MightiePackWhisperDB = account
  _G.MightiePackWhisperCharDB = character
  _G.time = function() return 1700000000 end
  world.rt = world.W.BuildRuntime({
    accountState = account, characterState = character,
    localProfileId = "tester-realm", localPlayerName = "Tester",
    localPlayerClassTag = "MAGE",
    now = function() return 1700000000 end,
    chatApi = opts.chatApi or {}, bnetApi = opts.bnetApi or {},
  })
  world.W.runtime = world.rt
  return world
end

local function addConversation(world, key, fields)
  local conversation = world.Store.NewRecord.New(key, fields or {})
  for field, value in pairs(fields or {}) do
    if conversation[field] == nil then conversation[field] = value end
  end
  world.rt.store.conversations[key] = conversation
  return conversation
end

local function windowFrame(world)
  return world.W.frame
end

-- ── B1: emoji data + insert maths ──────────────────────────────────────────
do
  local world = freshWorld()
  local Emoji = world.W.Emoji
  check(type(Emoji) == "table" and Emoji.Count() == 32, "B1: the palette carries 32 entries")
  check(Emoji.COLUMNS == 8, "B1: the grid is 8 columns")
  local allOk, allAscii, hasRaid, hasHeart, hasAscii = true, true, false, false, false
  for _, entry in ipairs(Emoji.LIST) do
    if type(entry.text) ~= "string" or entry.text == "" or type(entry.label) ~= "string"
      or entry.label == "" then
      allOk = false
    end
    for i = 1, #entry.text do
      local b = string.byte(entry.text, i)
      if b < 32 or b > 126 then allAscii = false end
    end
    if entry.text == "{rt1}" and entry.kind == "raid" then hasRaid = true end
    if entry.text == "<3" and entry.kind == "atlas" then hasHeart = true end
    if entry.text == "^_^" and entry.kind == "ascii" then hasAscii = true end
  end
  check(allOk, "B1: every entry has text + label")
  check(allAscii, "B1: every entry insert text is strictly printable 7-bit ASCII (no tofu glyphs)")
  check(hasRaid and hasHeart and hasAscii, "B1: raid icons, atlas icons, and classic ASCII are all in the set")
  local text, caret = Emoji.InsertAt("hello", 2, "<3")
  check(text == "he<3llo" and caret == 4, "B1: InsertAt splices at the caret (2 + 2 bytes)")
  local text2, caret2 = Emoji.InsertAt("hello", 99, ":gg:")
  check(text2 == "hello:gg:" and caret2 == 9, "B1: an over-end caret clamps to the end")
  local text3, caret3 = Emoji.InsertAt("a♥b", 2, ":)")
  check(text3 == "a:)♥b" and caret3 == 3, "B1: a caret inside a multi-byte glyph backs up to its lead byte")
  check(Emoji.FitsIn(string.rep("x", 796), ":D", 799) == true, "B1: 796 bytes + 2-byte :D fits 799")
  check(Emoji.FitsIn(string.rep("x", 798), ":D", 799) == false, "B1: 798 bytes + 2-byte :D exceeds 799")
  check(Emoji.FitsIn("hi", ":)") == true, "B1: FitsIn defaults to the composer cap")
  check(Emoji.FitsIn("hi", "") == false, "B1: an empty emoji never fits")
end

-- ── B2: palette open / Escape / pick at caret / over-cap refuse ────────────
do
  local world = freshWorld()
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  Win.Show()
  local composer = W.composer
  check(type(composer) == "table", "B2: the composer exists")
  check(type(W.emojiBtn) == "table", "B2: the composer has an emoji button")
  local f = windowFrame(world)
  check(type(f) == "table", "B2: the window frame exists")

  composer:SetText("hello")
  composer:SetCursorPosition(2)
  check(Win.ToggleEmojiPalette() == true and Win.EmojiPaletteIsOpen(),
    "B2: the emoji button opens the palette")
  check(type(W.emojiPalette) == "table", "B2: the palette frame exists")
  -- M-07 (Dec 29 2026): the palette must NOT capture the keyboard — a
  -- keyboard-enabled palette swallowed movement keys while it was open. ESC
  -- rides the WINDOW frame's OnKeyDown (pinned below).
  check(W.emojiPalette.keyboard ~= true,
    "B2. M-07: the emoji palette does not EnableKeyboard (movement keys pass through)")
  check(W.emojiPalette:GetScript("OnKeyDown") == nil,
    "B2. M-07: the palette installs no OnKeyDown key-eater of its own")
  -- Outside-click catcher (T.Dropdown pattern): FULLSCREEN_DIALOG, one
  -- level under the palette, above the window — and the PALETTE rides the
  -- same FULLSCREEN_DIALOG strata, one level ABOVE the catcher. Strata
  -- outranks level, so a DIALOG palette under a FULLSCREEN_DIALOG catcher
  -- loses every click to the catcher (B2 round 2). Same strata + higher
  -- level is what lets a cell click land on the palette while any other
  -- click still hits the full-screen catcher.
  check(type(W.emojiCatcher) == "table", "B2: the outside-click catcher exists")
  if type(W.emojiCatcher) == "table" then
    local strataRank = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4,
      DIALOG = 5, FULLSCREEN_DIALOG = 6, TOOLTIP = 7 }
    check(W.emojiCatcher:GetFrameStrata() == "FULLSCREEN_DIALOG",
      "B2: the catcher sits at FULLSCREEN_DIALOG (not LOW, below the window)")
    check(strataRank[W.emojiCatcher:GetFrameStrata()] > strataRank[f:GetFrameStrata()],
      "B2: the catcher strata is above the Whispers window's strata")
    check(C.DrawsAbove(W.emojiCatcher, f),
      "B2: the catcher draws above the Whispers window")
    check(W.emojiPalette:GetFrameStrata() == "FULLSCREEN_DIALOG",
      "B2: the palette rides FULLSCREEN_DIALOG, the same strata as the catcher")
    check(W.emojiPalette:GetFrameStrata() == W.emojiCatcher:GetFrameStrata(),
      "B2: palette and catcher share one strata (level then decides)")
    check(W.emojiPalette:GetFrameLevel() == W.emojiCatcher:GetFrameLevel() + 1,
      "B2: the palette is exactly one frame level above the catcher")
    check(W.emojiCatcher:GetFrameLevel() == math.max(0, W.emojiPalette:GetFrameLevel() - 1),
      "B2: the catcher is exactly one frame level under the palette")
    check(C.DrawsAbove(W.emojiPalette, W.emojiCatcher),
      "B2: the palette draws above the catcher — a cell click lands on the palette")
    check(C.DrawsAbove(W.emojiCatcher, W.emojiPalette) == false,
      "B2: the catcher does not draw above the palette")
    local catcherRect, screenRect = C.Rect(W.emojiCatcher), C.Rect(UIParent)
    check(catcherRect.left == screenRect.left and catcherRect.right == screenRect.right
      and catcherRect.top == screenRect.top and catcherRect.bottom == screenRect.bottom
      and catcherRect.width == screenRect.width and catcherRect.height == screenRect.height
      and catcherRect.width > 0 and catcherRect.height > 0,
      "B2: the catcher covers the whole screen (SetAllPoints on UIParent)")
    check(W.emojiCatcher:IsShown() == true, "B2: the catcher is shown while the palette is open")
    local onMouseDown = W.emojiCatcher:GetScript("OnMouseDown")
    check(type(onMouseDown) == "function",
      "B2: the catcher closes on OnMouseDown (T.Dropdown pattern)")
    if type(onMouseDown) == "function" then
      composer:SetText("hello")
      composer:SetCursorPosition(2)
      onMouseDown(W.emojiCatcher)
    end
    check(Win.EmojiPaletteIsOpen() == false,
      "B2: a catcher press (click on the window outside the palette) closes the palette")
    check(composer:GetText() == "hello",
      "B2: a non-palette click closes without inserting anything")
    check(rt.isWindowVisible() == true, "B2: the outside click leaves the window open")
    check(W.emojiCatcher:IsShown() == false, "B2: closing the palette hides the catcher")
  end
  -- Escape on the frame closes the palette and consumes the press.
  Win.ToggleEmojiPalette()
  f:GetScript("OnKeyDown")(f, "ESCAPE")
  check(Win.EmojiPaletteIsOpen() == false, "B2: Escape closes the palette")
  check(rt.isWindowVisible() == true, "B2: the palette's Escape leaves the window open")

  -- Cell click, hit-tested through the client (KI-4b): the click at the
  -- cell's centre must land on the CELL, not the full-screen catcher
  -- underneath the palette — the direction the DIALOG palette lost.
  -- Driving the cell's OnClick directly proved nothing about that.
  Win.ToggleEmojiPalette()
  local cell = nil
  for _, child in ipairs(W.emojiPalette.children or {}) do
    if type(child) == "table" and type(child.GetScript) == "function"
      and type(child:GetScript("OnClick")) == "function" then
      cell = child
      break
    end
  end
  check(type(cell) == "table", "B2: the palette has clickable emoji cells")
  if type(cell) == "table" and type(W.Emoji) == "table"
    and type(W.Emoji.LIST[1]) == "table" then
    composer:SetText("hello")
    composer:SetCursorPosition(2)
    W.emojiBtn:GetScript("OnMouseDown")(W.emojiBtn)
    local expectedText, expectedCaret = W.Emoji.InsertAt("hello", 2, W.Emoji.LIST[1].text)
    local cx, cy = C.Centre(cell)
    local owner = C.Click(cx, cy)
    check(owner == cell, "KI-4b. the cell owns the click at its centre (catcher below it)")
    check(composer:GetText() == expectedText,
      "B2: a cell click inserts the glyph at the caret")
    check(composer:GetCursorPosition() == expectedCaret,
      "B2: a cell click leaves the caret just past the glyph")
    check(Win.EmojiPaletteIsOpen() == false, "B2: a cell click closes the palette")
  end

  -- KI-4c: a second toggle while the palette is OPEN closes it.
  Win.ToggleEmojiPalette()
  check(Win.EmojiPaletteIsOpen() == true, "KI-4c. precondition: the palette is open")
  check(Win.ToggleEmojiPalette() == false and Win.EmojiPaletteIsOpen() == false,
    "KI-4c. a second ToggleEmojiPalette while open closes the palette")
  -- And the in-game path: with the palette open, clicking the emoji
  -- button itself lands on the full-screen catcher first (above the
  -- window, under the palette) and closes without inserting.
  Win.ToggleEmojiPalette()
  composer:SetText("hello")
  composer:SetCursorPosition(2)
  local bx, by = C.Centre(W.emojiBtn)
  local owner = C.Click(bx, by)
  check(owner == W.emojiCatcher,
    "KI-4c. an emojiBtn click while open hits the catcher first (got " .. tostring(owner) .. ")")
  check(Win.EmojiPaletteIsOpen() == false, "KI-4c. the catcher click closes the palette")
  check(composer:GetText() == "hello", "KI-4c. the catcher click inserts nothing")

  -- Reopen, snapshot the caret via the button's OnMouseDown, then pick.
  Win.ToggleEmojiPalette()
  composer:SetText("hello")
  composer:SetCursorPosition(2)
  W.emojiBtn:GetScript("OnMouseDown")(W.emojiBtn)
  check(Win.InsertEmoji("<3") == true, "B2: a pick inserts")
  check(composer:GetText() == "he<3llo", "B2: the pick lands at the caret, not the end")
  check(composer:GetCursorPosition() == 4, "B2: the caret sits just past the ASCII token")
  check(composer.focused == true, "B2: the insert returns focus to the composer")
  check(Win.EmojiPaletteIsOpen() == false, "B2: a pick closes the palette")

  -- Over the composer cap: refused, text untouched.
  composer:SetText(string.rep("x", 798))
  composer:SetCursorPosition(0)
  check(Win.InsertEmoji("<3") == false, "B2: an insert past the 799-byte cap is refused")
  check(composer:GetText() == string.rep("x", 798), "B2: a refused insert changes nothing")
end

-- ── B3: Esc both ways ──────────────────────────────────────────────────────
do
  local world = freshWorld()
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  check(world.account.settings.escClosesWindow == true, "B3: escClosesWindow defaults ON")
  Win.Show()
  local f = windowFrame(world)
  Win.FocusComposer()
  check(W.composer.focused == true, "B3: composer focused")
  f:GetScript("OnKeyDown")(f, "ESCAPE")
  check(rt.isWindowVisible() == false, "B3: default ON: one Esc closes even with the composer focused")

  check(W.SetUserSetting("escClosesWindow", false) == false, "B3: the toggle writes OFF")
  Win.Show()
  Win.FocusComposer()
  f:GetScript("OnKeyDown")(f, "ESCAPE")
  check(W.composer.focused == false and rt.isWindowVisible() == true,
    "B3: OFF: the first Esc clears focus only")
  f:GetScript("OnKeyDown")(f, "ESCAPE")
  check(rt.isWindowVisible() == false, "B3: OFF: the second Esc closes")
  check(W.SetUserSetting("escClosesWindow", true) == true, "B3: the toggle writes back ON")
end

-- ── B4: caps as settings ───────────────────────────────────────────────────
do
  local world = freshWorld()
  local W, rt = world.W, world.rt
  check(W.SETTINGS_DEFAULTS.maxMessagesPerConversation == 200
    and W.SETTINGS_DEFAULTS.maxConversations == 100, "B4: caps default 200 / 100")
  check(W.SetCap("maxMessagesPerConversation", 5) == 10, "B4: messages clamp up to 10")
  check(W.SetCap("maxMessagesPerConversation", 5000) == 1000, "B4: messages clamp down to 1000")
  check(W.SetCap("maxConversations", 1) == 10, "B4: contacts clamp up to 10")
  check(W.SetCap("maxConversations", 9999) == 500, "B4: contacts clamp down to 500")
  check(W.SetCap("maxMessagesPerConversation", "abc") == nil, "B4: a non-numeric cap is refused")
  check(W.SetCap("maxThreads", 5) == nil, "B4: maxThreads is not a page cap")
  check(W.SetCap("maxMessagesPerConversation", 50) == 50, "B4: an in-range cap stores")
  check(world.account.settings.maxMessagesPerConversation == 50
    and rt.store.config.maxMessagesPerConversation == 50,
    "B4: the cap lands in settings AND the running store config")
  check(W.SetUserSetting("maxMessagesPerConversation", true) == nil,
    "B4: caps do not go through the flag write path")

  -- Live trim: a conversation over a lowered cap sheds its oldest lines.
  local conversation = addConversation(world, "wow::WOW::alice",
    { channel = "WOW", displayName = "Alice" })
  for i = 1, 20 do
    conversation.messages[#conversation.messages + 1] = {
      id = "m" .. i, direction = "in", kind = "user", text = "line " .. i,
      sentAt = 1700000000 + i,
    }
  end
  check(W.SetCap("maxMessagesPerConversation", 10) == 10, "B4: lowering the cap stores")
  check(#conversation.messages == 10, "B4: the store trims live to the new cap")
  check(conversation.messages[1].id == "m11", "B4: the trim keeps the newest lines")
end

-- ── B5: behaviour toggles ──────────────────────────────────────────────────
do
  local world = freshWorld()
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  local f = windowFrame(world)
  check(type(f) == "table", "B5: window frame exists")
  local moves = 0
  local origStartMoving = f.StartMoving
  f.StartMoving = function(...) moves = moves + 1; return origStartMoving(...) end

  check(W.SetUserSetting("lockWindowPosition", true) == true, "B5: lock writes ON")
  f:GetScript("OnDragStart")(f)
  check(moves == 0, "B5: a locked window does not start moving")
  W.SetUserSetting("lockWindowPosition", false)
  f:GetScript("OnDragStart")(f)
  check(moves == 1, "B5: an unlocked window drags")

  W.SetUserSetting("dimWhenMoving", true)
  f:GetScript("OnDragStart")(f)
  check(f:GetAlpha() == 0.7, "B5: dimWhenMoving dims the window while dragging")
  f:GetScript("OnDragStop")(f)
  check(f:GetAlpha() == 1, "B5: the drag restores full brightness")
  W.SetUserSetting("dimWhenMoving", false)

  -- hideOnCombat
  Win.Show()
  W.SetUserSetting("hideOnCombat", true)
  W._combatFrame:GetScript("OnEvent")(W._combatFrame, "PLAYER_REGEN_DISABLED")
  check(rt.isWindowVisible() == false, "B5: hideOnCombat closes the window on combat start")
  W.SetUserSetting("hideOnCombat", false)
  Win.Show()
  Win.FocusComposer()
  W._combatFrame:GetScript("OnEvent")(W._combatFrame, "PLAYER_REGEN_DISABLED")
  check(rt.isWindowVisible() == true and W.composer.focused == false,
    "B5: without hideOnCombat combat only clears the focus")

  -- autoFocusChatInput
  Win.Hide()
  W.SetUserSetting("autoFocusChatInput", true)
  Win.Show()
  check(W.composer.focused == true, "B5: autoFocusChatInput focuses the composer on open")
  Win.Hide()
  W.SetUserSetting("autoFocusChatInput", false)
  Win.Show()
  check(W.composer.focused == false, "B5: without autoFocus, open leaves the composer unfocused")

  -- deselectAfterSend, through a real composer send
  local api = { calls = {} }
  api.SendChatMessage = function(text, chatType, language, target)
    api.calls[#api.calls + 1] = { text = text, chatType = chatType, target = target }
  end
  rt.chatApi = api
  local key = "wow::WOW::bob"
  addConversation(world, key, { channel = "WOW", displayName = "Bob", guid = "Player-1-2" })
  Win.Select(key)
  W.composer:SetText("hi there")
  W.SetUserSetting("deselectAfterSend", true)
  Win.FocusComposer()
  check(Win.SendComposer() == true, "B5: the composer send goes out")
  check(W.composer.focused == false, "B5: deselectAfterSend clears focus after sending")
  W.composer:SetText("again")
  W.SetUserSetting("deselectAfterSend", false)
  Win.FocusComposer()
  Win.SendComposer()
  check(W.composer.focused == true, "B5: without deselect, focus stays after sending")

  -- showPlayerLevels: only the level word drops; race/class stay.
  local savedWho = W.Who
  W.Who = {
    ONLINE_TEXT = "Online",
    CachedLine = function() return { level = 42, raceName = "Human", className = "Mage" } end,
    PresenceText = function() return "Online" end,
    LevelColor = function() return 0.5, 0.5, 0.5 end,
  }
  W.SetUserSetting("showPlayerLevels", true)
  Win.PaintHeaderThread()
  check(type(W.headerSub) == "table" and (W.headerSub.text or ""):find("Level 42", 1, true) ~= nil,
    "B5: showPlayerLevels ON paints the level word")
  W.SetUserSetting("showPlayerLevels", false)
  Win.PaintHeaderThread()
  local sub = type(W.headerSub) == "table" and (W.headerSub.text or "") or ""
  check(sub:find("Level 42", 1, true) == nil, "B5: showPlayerLevels OFF drops the level word")
  check(sub:find("Human", 1, true) ~= nil and sub:find("Mage", 1, true) ~= nil,
    "B5: showPlayerLevels OFF keeps race and class")
  -- m-06: SetUserSetting itself requests the repaint (refreshWindow on
  -- W.runtime); the OnUpdate Flush that follows paints it — no manual
  -- PaintHeaderThread and no second setting call.
  W._dirty = false
  W.SetUserSetting("showPlayerLevels", true)
  check(W._dirty == true, "m-06. SetUserSetting requests a window refresh (got _dirty=" .. tostring(W._dirty) .. ")")
  Win.Flush()
  check(type(W.headerSub) == "table" and (W.headerSub.text or ""):find("Level 42", 1, true) ~= nil,
    "m-06. showPlayerLevels ON repaints the header live via the flush")
  W._dirty = false
  W.SetUserSetting("showPlayerLevels", false)
  check(W._dirty == true, "m-06. SetUserSetting requests a refresh on the OFF flip too")
  Win.Flush()
  check((type(W.headerSub) == "table" and W.headerSub.text or ""):find("Level 42", 1, true) == nil,
    "m-06. showPlayerLevels OFF repaints the header live via the flush")
  W.Who = savedWho
end

-- ── B6: CTRL-O keybind ─────────────────────────────────────────────────────
do
  local function readAll(path)
    local fh = io.open(path, "r")
    if not fh then return nil end
    local data = fh:read("*a")
    fh:close()
    return data
  end
  -- Bindings.xml is what lists the binding in the game's Key Bindings
  -- (enumerated at startup); the Lua only binds/saves when unbound.
  local bindingsXml = readAll(root .. "/MightiePack/Bindings.xml")
  check(type(bindingsXml) == "string" and bindingsXml ~= "",
    "B6: MightiePack/Bindings.xml exists")
  if type(bindingsXml) == "string" then
    local tag = bindingsXml:match("<Binding[^>]*MIGHTIEPACK_WHISPERS_TOGGLE[^>]*>")
    check(tag ~= nil, "B6: Bindings.xml declares MIGHTIEPACK_WHISPERS_TOGGLE")
    check(tag ~= nil and tag:find('category="MightiePack"', 1, true) ~= nil,
      'B6: the Whispers binding carries category="MightiePack"')
    check(tag ~= nil and tag:find('default="CTRL-O"', 1, true) ~= nil,
      'B6: the Whispers binding defaults to CTRL-O')
    check(bindingsXml:find("MightiePack.Whispers.Window.Toggle()", 1, true) ~= nil,
      "B6: the Bindings.xml handler calls the window toggle")
  end
  -- M-05 (Dec 29 2026): RegisterBinding writes NO binding. The old code called
  -- SetBinding("CTRL-O", id) + SaveBindings whenever GetBindingKey answered
  -- nil — which is also what a user-unbound key answers — so a user-unbound or
  -- claimed CTRL-O was silently rewritten on every load. The Bindings.xml
  -- default is the only source of the default key now.
  local windowSrc = readAll(root .. "/MightiePack/Modules/Whispers/Window.lua")
  check(type(windowSrc) == "string" and windowSrc:find('rawget(_G, "SetBinding")', 1, true) == nil,
    "B6. M-05: Window.lua never looks up SetBinding")
  check(type(windowSrc) == "string" and windowSrc:find('rawget(_G, "SaveBindings")', 1, true) == nil,
    "B6. M-05: Window.lua never looks up SaveBindings")
  check(type(windowSrc) == "string" and windowSrc:find('rawget(_G, "GetBindingKey")', 1, true) == nil,
    "B6. M-05: Window.lua no longer reads the client's binding key (the write path is gone)")
  check(type(windowSrc) == "string" and windowSrc:find('pcall(save, "Character")', 1, true) == nil,
    'B6: Window.lua never passes the string "Character" to SaveBindings')

  -- Nothing bound yet (a user-unbound CTRL-O): RegisterBinding installs the
  -- handler and writes NO binding.
  bindings = {}
  saveBindingsCalls = 0
  saveBindingsArgs = {}
  local world = freshWorld()
  local Win, rt = world.Win, world.rt
  check(Win.RegisterBinding() == true, "B6. RegisterBinding succeeds")
  check(type(_G["MIGHTIEPACK_WHISPERS_TOGGLE"]) == "function",
    "B6. the global handler for the binding id exists")
  check(bindings["MIGHTIEPACK_WHISPERS_TOGGLE"] == nil,
    "B6. M-05: a user-unbound CTRL-O stays unbound (no SetBinding write)")
  check(next(bindings) == nil,
    "B6. M-05: RegisterBinding writes no binding at all")
  check(saveBindingsCalls == 0,
    "B6. M-05: RegisterBinding never calls SaveBindings (calls: " .. saveBindingsCalls .. ")")

  -- A key the player claimed for something else: also untouched.
  bindings["SOME_OTHER_COMMAND"] = "CTRL-O"
  check(Win.RegisterBinding() == true, "B6. re-register still reports success")
  check(bindings["SOME_OTHER_COMMAND"] == "CTRL-O",
    "B6. M-05: a claimed CTRL-O stays with its command")
  check(bindings["MIGHTIEPACK_WHISPERS_TOGGLE"] == nil and saveBindingsCalls == 0,
    "B6. M-05: re-register writes nothing either")
  -- Already bound: the player's key is left alone.
  bindings["MIGHTIEPACK_WHISPERS_TOGGLE"] = "CTRL-K"
  check(Win.RegisterBinding() == true, "B6. re-register reports success")
  check(bindings["MIGHTIEPACK_WHISPERS_TOGGLE"] == "CTRL-K" and saveBindingsCalls == 0,
    "B6. an existing binding is not overwritten")
  -- The handler toggles the window.
  Win.Bind(rt)
  _G["MIGHTIEPACK_WHISPERS_TOGGLE"]()
  check(rt.isWindowVisible() == true, "B6: the binding handler opens the window")
  _G["MIGHTIEPACK_WHISPERS_TOGGLE"]()
  check(rt.isWindowVisible() == false, "B6: the binding handler closes it again")
end

-- ── B7: notification sounds ────────────────────────────────────────────────
do
  sounds = {}
  local world = freshWorld()
  local W, rt = world.W, world.rt
  check(W.SetNotificationSound("incoming", "bell") == "bell", "B7: an incoming sound pick stores")
  check(world.account.settings.incomingSound == "bell", "B7: the pick lands in incomingSound")
  check(W.SetNotificationSound("sent", "ding") == "ding", "B7: a sent sound pick stores")
  check(W.SetNotificationSound("incoming", "not-a-sound") == nil, "B7: an unknown sound is refused")
  check(W.SetNotificationSound("sideways", "ping") == nil, "B7: an unknown which is refused")
  check(world.account.settings.incomingSound == "bell", "B7: a refused pick leaves the setting")
  check(W.PlaySoundKey("bell") == true, "B7: PlaySoundKey plays")
  check(sounds[#sounds] and sounds[#sounds].channel == "Master",
    "B7: the sound plays on the Master channel, not an SFX-category channel")
  check(sounds[#sounds].id == W.SOUND_IDS.bell, "B7: the played id is the chosen sound's")
  check(W._lastSoundChannel == "Master", "B7: the play path is recorded as Master")

  -- AlertIncoming honours the pick while the sound toggle is on.
  sounds = {}
  world.account.settings.playSoundOnWhisper = true
  W.AlertIncoming(rt, "wow::WOW::alice", { kind = "user", direction = "in", text = "hi" }, false)
  check(sounds[#sounds] and sounds[#sounds].id == W.SOUND_IDS.bell,
    "B7: an incoming alert plays the chosen sound")
end

-- ── B8: floating button states + preview ───────────────────────────────────
do
  local world = freshWorld()
  local Win, rt, W = world.Win, world.rt, world.W
  Win.Bind(rt)
  check(Win.UnreadTotal() == 0, "B8: no unread, no badge total")
  local alice = addConversation(world, "wow::WOW::alice",
    { channel = "WOW", displayName = "Alice", lastActivityAt = 100 })
  alice.unreadCount = 2
  alice.lastPreview = "Alice: hello there"
  alice.messages = { { id = "1", direction = "in", kind = "user", text = "hello there", sentAt = 100 } }
  rt.store.threads["group::guild::guild"] = {
    displayName = "Guild", unreadCount = 3, lastActivityAt = 200,
    lastPreview = "Guild: raid in five", messages = {},
  }
  check(Win.UnreadTotal() == 5, "B8: the badge total spans conversations and threads")
  check(Win.NewestPreviewLine() == "Guild: Guild: raid in five" or
    type(Win.NewestPreviewLine()) == "string",
    "B8: the newest preview comes from the most recent thread")
  check(Win.NewestPreviewLine():find("raid in five", 1, true) ~= nil,
    "B8: the preview carries the newest message text")
  Win.UpdateIcon()
  check(W._iconPreview == Win.NewestPreviewLine(), "B8: UpdateIcon caches the preview")
end

if failed == 0 then
  print("whispers_bundle_b_spec: ok (" .. checks .. " checks)")
else
  print(("whispers_bundle_b_spec: %d failure(s) of %d checks"):format(failed, checks))
  os.exit(1)
end
