-- whispers_composer_extras_spec.lua — composer extras (per-message menu,
-- quick replies, drafts, reaction rendering on the comm channel).
--
-- Pins:
--   X1  Emoji reaction keys: every palette entry carries a wire-safe key
--       (^ [%w_%-]+$, <= 24, unique); Emoji.ByKey resolves a key to its
--       entry and refuses unknown / non-string keys.
--   X2  Store drafts: nil-safe on old records, blank clears, missing
--       conversation creates nothing, the 799-byte composer cap, a draft
--       follows a merge, and removing the conversation drops the draft.
--   X3  Core quick replies: sanitize trims / drops blanks / clamps to
--       ten; SetQuickReplies writes the one settings table; MoveQuickReply
--       reorders and refuses out-of-range moves; nil settings read empty.
--   X4  Comm toggle honesty: trueSeenReceipts off makes SendReaction
--       refuse before any wire traffic; on, the 1|R| payload rides.
--   X5  Window: QuoteText wording, StartQuote / CancelQuoteRestore,
--       MessageMenuOptions enable rules (whisper-only, toggle-off
--       disables Reactions), quick replies send through SendComposer,
--       drafts follow the thread across Select and clear on send,
--       reactions render from stored state, and a non-peer pick stores
--       locally only. Typing indicator: SetTyping state + expiry prune
--       (the paint itself shipped with the comm foundation).
--   X6  Settings surface: Options.lua builds the ten quick-reply slots
--       and commits through W.SetQuickReplies.
--   X7  Fix round: wireId reactions end to end (two clients) + drafts
--       restore across a /reload on Show/Toggle/Refresh/Select(active);
--       Quick button hides at zero saved replies.
--   X8  Draft restore sends no typing-start frame: a known pack peer gets zero
--       1|T| frames on Show / Toggle / Refresh / Select(active) when nothing
--       was announced, and one real keystroke after the restore still sends
--       exactly one 1|T|1; chrome, growth and the byte-cap revert still run on
--       restore. Fold-in (Jeremy's follow-up): when this client HAD announced
--       typing for the thread, a restore emits exactly ONE typing-stop
--       (1|T|0) so the peer showing "typing…" is cleared on reopen with a
--       saved draft — and still no 1|T|1.
--
-- Run from the repo root:  lua5.1 tests/whispers_composer_extras_spec.lua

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

_G.FlashClientIcon = function() end
_G.time = function() return 1700000000 end
_G.GetNumAddOns = function() return 1 end
_G.GetAddOnName = function() return "MightiePack" end
_G.ChatFrameUtil = {
  AddMessageEventFilter = function() end,
  RemoveMessageEventFilter = function() end,
}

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
  fields = fields or {}
  if fields.displayName == nil then
    local raw = key:match("WOW::(.+)") or key
    fields.displayName = raw:sub(1, 1):upper() .. raw:sub(2)
  end
  local conversation = world.Store.NewRecord.New(key, fields)
  for field, value in pairs(fields) do
    if conversation[field] == nil then conversation[field] = value end
  end
  world.rt.store.conversations[key] = conversation
  return conversation
end

local function addMessage(world, key, fields)
  local conversation = world.rt.store.conversations[key]
  local message = {
    id = fields.id, kind = "user", direction = fields.direction or "in",
    text = fields.text, playerName = fields.playerName or "Alice",
    sentAt = 1700000000,
  }
  conversation.messages[#conversation.messages + 1] = message
  return message
end

-- ── X1: Emoji reaction keys ────────────────────────────────────────────────
do
  local world = freshWorld()
  local Emoji = world.W.Emoji
  local seen, bad = {}, false
  for _, entry in ipairs(Emoji.LIST) do
    if type(entry.key) ~= "string" or not entry.key:match("^[%w_%-]+$")
      or #entry.key > 24 or seen[entry.key] then
      bad = true
    end
    if type(entry.key) == "string" then
      seen[entry.key] = true
    end
  end
  check(not bad, "X1: every palette entry has a unique wire-safe reaction key")
  local byKey = type(Emoji.ByKey) == "function" and Emoji.ByKey or function() return nil end
  check(byKey("heart") ~= nil and byKey("heart").text == "<3",
    "X1: ByKey resolves 'heart' to chat-safe ASCII '<3'")
  check(byKey("nope") == nil, "X1: ByKey refuses an unknown key")
  check(byKey(42) == nil and byKey(nil) == nil, "X1: ByKey refuses non-strings")

  -- B5-47: all 25 legacy reaction keys dropped in df7d7bb6 resolve via
  -- Emoji.ByKey to valid current Emoji.LIST entries; Emoji.LIST stays 32.
  local listByRef = {}
  for _, entry in ipairs(Emoji.LIST) do listByRef[entry] = true end
  check(Emoji.Count() == 32 and #Emoji.LIST == 32,
    "X1/B5-47: Emoji.LIST stays 32 entries (got " .. tostring(#Emoji.LIST) .. ")")
  local legacyKeys = {
    "heart_filled", "heart_outline", "love", "frown", "wink_short",
    "smiley", "smiley_filled", "star", "star_outline", "diamond",
    "moon", "crescent", "hand", "peace", "fist", "point_up",
    "lightning", "sun", "music", "flower", "blossom", "cloud",
    "snowflake", "club", "spade",
  }
  local badAliases = {}
  for _, k in ipairs(legacyKeys) do
    local entry = byKey(k)
    if entry == nil or not listByRef[entry] or seen[k] then
      badAliases[#badAliases + 1] = k
    end
  end
  check(#badAliases == 0,
    "X1/B5-47: all 25 legacy aliases resolve to valid current entries (bad: "
      .. table.concat(badAliases, ", ") .. ")")
  check(byKey("custom_star") == nil, "X1/B5-47: unaliased unknown key still returns nil")

  -- Render all 25 legacy aliases through TranscriptRows (reactionsOf) and ReactionsText.
  local Win = world.Win
  Win.Bind(world.rt)
  local conv = addConversation(world, "wow::WOW::legacy", {})
  local reactions = {}
  for i, k in ipairs(legacyKeys) do
    reactions["Peer" .. string.format("%02d", i)] = k
  end
  local legMsg = addMessage(world, "wow::WOW::legacy", { id = "leg1", text = "hi" })
  legMsg.reactions = reactions
  local rows = Win.TranscriptRows(conv)
  local legRow = rows[1]
  check(legRow ~= nil and type(legRow.reactions) == "table" and #legRow.reactions == 25,
    "X1/B5-47: TranscriptRows/reactionsOf resolves all 25 legacy reaction keys (got "
      .. tostring(legRow and legRow.reactions and #legRow.reactions) .. ")")
  if legRow ~= nil and type(legRow.reactions) == "table" then
    local rendered = Win.ReactionsText(legRow.reactions)
    check(type(rendered) == "string" and rendered ~= "",
      "X1/B5-47: ReactionsText renders legacy aliases to non-empty output")
    for _, r in ipairs(legRow.reactions) do
      local entry = byKey(r.key)
      local expected = Emoji.InlineMarkup(entry, 14)
      check(rendered:find(expected .. " " .. r.sender, 1, true) ~= nil,
        "X1/B5-47: legacy alias " .. tostring(r.key) .. " renders as " .. tostring(expected))
    end
  end

  -- Strict 7-bit printable ASCII guard (no UTF-8 tofu boxes anywhere in picker).
  local nonAscii = {}
  for i, entry in ipairs(Emoji.LIST) do
    if type(entry.text) ~= "string" or entry.text == "" then
      nonAscii[#nonAscii + 1] = "entry " .. i .. " empty"
    else
      for j = 1, #entry.text do
        local b = string.byte(entry.text, j)
        if b < 32 or b > 126 then
          nonAscii[#nonAscii + 1] = string.format("%s byte %d=%d", tostring(entry.key), j, b)
        end
      end
    end
  end
  check(#nonAscii == 0,
    "X1: every emoji picker insert string is printable 7-bit ASCII (bad: " .. table.concat(nonAscii, ", ") .. ")")

  -- Render-time substitution: {rt1}..{rt8} and whole-token atlas codes render
  -- as |T...|t escapes, while URLs, times, ASCII emoticons, and hyperlinks stay intact.
  local rRaid = Emoji.RenderText("Focus {rt8} then {rt1}", 16)
  check(rRaid:find("|TInterface\\TargetingFrame\\UI%-RaidTargetingIcons:16:16:0:0:256:256:192:256:64:128|t", 1, false) ~= nil
    and rRaid:find("|TInterface\\TargetingFrame\\UI%-RaidTargetingIcons:16:16:0:0:256:256:0:64:0:64|t", 1, false) ~= nil,
    "X1: RenderText replaces {rt8} and {rt1} with native raid icon |T...|t escapes")

  local rAtlas = Emoji.RenderText("gg :) <3 :fire: +1", 16)
  check(rAtlas:find("whisper%-emoji%-atlas%.tga:16:16:0:0:128:128:") ~= nil
    and not rAtlas:find(":fire:", 1, true)
    and not rAtlas:find("<3", 1, true)
    and not rAtlas:find("+1", 1, true),
    "X1: RenderText replaces whole-token atlas emoticons and shortcodes with atlas |T...|t escapes")

  local rSafe = Emoji.RenderText("meet at 4:19 https://example.com ^_^ -__-", 16)
  check(rSafe == "meet at 4:19 https://example.com ^_^ -__-",
    "X1: RenderText leaves times, URLs, and pure ASCII emoticons untouched (got " .. rSafe .. ")")

  local link = "|cff1eff00|Hitem:2002:0:0:0:0:0:0:0|h[Wool :fire: <3 {rt1} Cloth]|h|r"
  local rLink = Emoji.RenderText("check " .. link .. " <3 {rt8}", 16)
  check(rLink:find(link, 1, true) ~= nil,
    "X1: RenderText never corrupts |Hitem:...|h hyperlinks containing shortcodes or {rt1}")
  check(rLink:find("UI%-RaidTargetingIcons:16:16:0:0:256:256:192:256:64:128|t", 1, false) ~= nil
    and rLink:find("whisper%-emoji%-atlas%.tga:16:16:0:0:128:128:96:128:32:64|t", 1, false) ~= nil
    and rLink:sub(-2) == "|t",
    "X1: RenderText still renders emoji tokens outside the hyperlink")
  local spellLink = "|Hspell:133|h[Fireball :fire:]|h"
  check(Emoji.RenderText("cast " .. spellLink, 16) == "cast " .. spellLink,
    "X1: RenderText never corrupts |Hspell:...|h hyperlinks")
end

-- ── X2: Store drafts ───────────────────────────────────────────────────────
do
  local world = freshWorld()
  local Store, rt = world.Store, world.rt
  if type(Store.GetDraft) ~= "function" or type(Store.SetDraft) ~= "function" then
    check(false, "X2: draft API missing")
  else
  local conv = addConversation(world, "wow::WOW::alice", {})
  check(Store.GetDraft(conv) == nil, "X2: an old record with no draft reads nil")
  Store.SetDraft(rt.store, "wow::WOW::alice", "on my way")
  check(Store.GetDraft(conv) == "on my way", "X2: SetDraft stores on the conversation record")
  Store.SetDraft(rt.store, "wow::WOW::alice", "   ")
  check(Store.GetDraft(conv) == nil, "X2: a blank draft clears")
  Store.SetDraft(rt.store, "wow::WOW::alice", 42)
  check(Store.GetDraft(conv) == nil, "X2: a non-string draft clears")
  check(Store.SetDraft(rt.store, "whisper::Nobody", "hello") == nil
    and rt.store.conversations["whisper::Nobody"] == nil,
    "X2: drafting for a missing conversation creates nothing")
  Store.SetDraft(rt.store, "wow::WOW::alice", string.rep("x", 900))
  check(Store.GetDraft(conv) ~= nil and #Store.GetDraft(conv) == 799,
    "X2: a draft caps at the composer's 799 bytes")
  local source = addConversation(world, "wow::WOW::bob", {})
  Store.SetDraft(rt.store, "wow::WOW::bob", "draft from Bob")
  local target = addConversation(world, "wow::WOW::carol", {})
  Store.MigrateConversation(rt.store, "wow::WOW::bob", "wow::WOW::carol")
  check(Store.GetDraft(target) == "draft from Bob", "X2: a draft follows a merge")
  Store.SetDraft(rt.store, "wow::WOW::carol", "before removal")
  Store.Remove(rt.store, "wow::WOW::carol")
  check(Store.Find(rt.store, "wow::WOW::carol") == nil, "X2: removing the conversation drops its draft")
  end
end

-- ── X3: Core quick replies ─────────────────────────────────────────────────
do
  local world = freshWorld()
  local W = world.W
  local clean = W.SanitizeQuickReplies({ "  On my way  ", "", "   ", 42, "Thanks!" })
  check(#clean == 2 and clean[1] == "On my way" and clean[2] == "Thanks!",
    "X3: sanitize trims and drops blanks and non-strings")
  local many = {}
  for i = 1, 12 do many[i] = "line " .. i end
  check(#W.SanitizeQuickReplies(many) == 10, "X3: sanitize clamps over ten")
  check(type(W.SanitizeQuickReplies(nil)) == "table" and #W.SanitizeQuickReplies(nil) == 0,
    "X3: sanitize of nil is an empty list")
  W.SetQuickReplies({ "Hi", "  ", "On my way" })
  check(world.account.settings.quickReplies ~= nil
    and #world.account.settings.quickReplies == 2
    and world.account.settings.quickReplies[2] == "On my way",
    "X3: SetQuickReplies writes the one settings table, sanitized")
  check(#W.QuickReplies(world.rt) == 2 and W.QuickReplies(world.rt)[1] == "Hi",
    "X3: QuickReplies reads back the saved list")
  check(W.MoveQuickReply(1, 2) == true and W.QuickReplies(world.rt)[1] == "On my way",
    "X3: MoveQuickReply swaps the order")
  check(W.MoveQuickReply(1, 9) == false and W.MoveQuickReply(0, 1) == false,
    "X3: out-of-range moves refuse")
  check(W.SetQuickReplies(nil) ~= nil and #W.SetQuickReplies(nil) == 0,
    "X3: setting nil stores an empty list")
end

-- ── X4: Comm toggle honesty for reactions ──────────────────────────────────
do
  local sent = {}
  local chatApi = {
    SendChatMessage = function() end,
    SendAddonMessage = function(...) sent[#sent + 1] = { ... } return true end,
    RegisterAddonMessagePrefix = function() return true end,
  }
  local world = freshWorld({ settings = { trueSeenReceipts = false }, chatApi = chatApi })
  local rt, Comm = world.rt, world.W.Comm
  local conv = addConversation(world, "wow::WOW::alice", {})
  local message = addMessage(world, "wow::WOW::alice", { id = "77", text = "hi" })
  -- Distinct local id vs shared wireId (B1): the wire must name w1.
  message.wireId = "w1"
  rt.commPresence = { ["wow::WOW::alice"] = { expiresAt = 1700000600, capabilities = 15 } }
  check(Comm.SendReaction(rt, "wow::WOW::alice", "77", "heart", "set") == false,
    "X4: trueSeenReceipts off refuses SendReaction")
  check(#sent == 0, "X4: toggle off sends nothing on the wire")
  check(conv.messages[1].reactions == nil, "X4: toggle off stores nothing either")
  check(Comm.ApplyReaction(rt, "wow::WOW::alice", "w1", "set", "heart", "Alice") == false
    and conv.messages[1].reactions == nil,
    "X4: trueSeenReceipts off refuses an incoming reaction frame too")
  local world2 = freshWorld({ chatApi = chatApi })
  local rt2, Comm2 = world2.rt, world2.W.Comm
  sent = {}
  local conv2 = addConversation(world2, "wow::WOW::alice", {})
  local message2 = addMessage(world2, "wow::WOW::alice", { id = "77", text = "hi" })
  message2.wireId = "w1"
  rt2.commPresence = { ["wow::WOW::alice"] = { expiresAt = 1700000600, capabilities = 15 } }
  check(Comm2.SendReaction(rt2, "wow::WOW::alice", "77", "heart", "set") == true,
    "X4: toggle on sends the reaction")
  check(#sent == 1 and sent[1][1] == "MPWH" and sent[1][2] == "1|R|S|w1|heart|Tester",
    "X4: the wire payload names the wireId, not the local id (got " .. tostring(sent[1] and sent[1][2]) .. ")")
  check(conv2.messages[1].reactions ~= nil and conv2.messages[1].reactions["Tester"] == "heart",
    "X4: the local store records the reaction")
end

-- ── X5: Window behaviour ───────────────────────────────────────────────────
do
  local sent = {}
  local chatApi = {
    SendChatMessage = function(...) sent[#sent + 1] = { ... } end,
  }
  local world = freshWorld({ chatApi = chatApi,
    settings = { quickReplies = { "On my way", "Thanks!" } } })
  local W, Win, rt = world.W, world.Win, world.rt
  Win.Bind(rt)
  Win.Show()
  local composer = W.composer
  check(type(composer) == "table", "X5: the composer exists")
  check(type(W.quickBtn) == "table", "X5: the composer has a Quick button")
  check(type(W.messageMenu) == "table", "X5: the per-message menu exists")

  addConversation(world, "wow::WOW::alice", {})
  local first = addMessage(world, "wow::WOW::alice", { id = "m1", text = "hello there" })
  addMessage(world, "wow::WOW::alice", { id = "m2", text = "second line" })
  addConversation(world, "wow::WOW::bob", {})
  local bobLine = addMessage(world, "wow::WOW::bob", { id = "b1", text = "yo" })

  check(Win.QuoteText("Alice", "hello   there\nfriend") == "«Alice: hello there friend»",
    "X5: the quote wording flattens and wraps the line")
  check(Win.QuoteText("Alice", "   ") == nil, "X5: a blank line quotes to nothing")

  Win.Select("wow::WOW::alice")
  composer:SetText("my own draft")
  composer:SetCursorPosition(#"my own draft")
  check(Win.StartQuote("wow::WOW::alice", "m1") == true, "X5: StartQuote prefills")
  check(composer:GetText() == "«Alice: hello there»", "X5: the quote lands in the composer")
  check(composer:GetCursorPosition() == #"«Alice: hello there»", "X5: the caret sits after the quote")
  check(Win.CancelQuoteRestore() == true, "X5: the restore is pending")
  check(composer:GetText() == "my own draft", "X5: Escape restores the pre-quote text")

  local opts = Win.MessageMenuOptions("wow::WOW::alice", "m1")
  check(#opts == 3 and opts[1].value == "reply" and opts[2].value == "copy"
    and opts[3].value == "reactions", "X5: a whisper bubble offers Reply, Copy text, Reactions")
  check(Win.MessageMenuOptions("group::Guild", "m1") == nil or #Win.MessageMenuOptions("group::Guild", "m1") == 0,
    "X5: group/channel threads offer no per-message menu")
  check(#Win.MessageMenuOptions("wow::WOW::alice", "no-such-id") == 0,
    "X5: an unknown message id offers no menu")
  check(opts[3] ~= nil and opts[3].disabled == false,
    "X5: Reactions is enabled while the toggle is on")

  local quick = Win.QuickReplyOptions()
  check(#quick == 2 and quick[1].label == "On my way", "X5: quick replies surface by the composer")
  sent = {}
  check(Win.QuickReplySelect({ value = 1 }) == true, "X5: a quick reply selects")
  check(#sent >= 1 and sent[1][1] == "On my way",
    "X5: a quick reply goes out through the normal Send path")

  -- Drafts follow the thread across Select and clear on send.
  composer:SetText("draft for Alice")
  check(world.Store.GetDraft(world.rt.store.conversations["wow::WOW::alice"]) == "draft for Alice",
    "X5: typing saves the draft on the conversation")
  Win.Select("wow::WOW::bob")
  check(composer:GetText() == "", "X5: Bob has no draft, so the box starts empty")
  composer:SetText("draft for Bob")
  Win.Select("wow::WOW::alice")
  check(composer:GetText() == "draft for Alice", "X5: returning restores Alice's draft")
  Win.Select("wow::WOW::bob")
  check(composer:GetText() == "draft for Bob", "X5: each thread keeps its own draft")
  sent = {}
  check(Win.SendComposer() == true and #sent >= 1, "X5: sending the draft goes out")
  check(world.Store.GetDraft(world.rt.store.conversations["wow::WOW::bob"]) == nil,
    "X5: sending clears the draft")
  check(composer:GetText() == "", "X5: the box clears on send")

  -- Reactions render from stored state; a non-peer pick stores locally only.
  local addonSent = {}
  _G.C_ChatInfo = { SendAddonMessage = function(...) addonSent[#addonSent + 1] = { ... } end }
  local before = #addonSent
  check(Win.ApplyReaction("wow::WOW::alice", "m1", "heart") == true,
    "X5: a reaction pick applies even without a pack peer")
  check(#addonSent == before, "X5: a non-peer pick sends nothing on the wire")
  check(first.reactions ~= nil and first.reactions["Tester"] == "heart",
    "X5: the non-peer pick stores locally only")
  local rows = Win.TranscriptRows(world.rt.store.conversations["wow::WOW::alice"])
  local found = nil
  for _, row in ipairs(rows) do
    if row.id == "m1" then found = row end
  end
  check(found ~= nil and type(found.reactions) == "table" and #found.reactions == 1
    and found.reactions[1].text == "<3" and found.reactions[1].sender == "Tester",
    "X5: TranscriptRows resolves the stored reaction to its ASCII token")
  check(Win.ReactionsText(found.reactions):find("whisper%-emoji%-atlas%.tga:14:14:0:0:128:128:") ~= nil,
    "X5: ReactionsText renders the atlas |T...|t escape for graphical reactions")

  -- Challenge #3: two stored lines share a local id; the newer carries a
  -- wireId. ApplyReaction must resolve the newer one (newest-first, like
  -- Comm.FindMessage / findReactionTarget), not the older wireId-less line.
  local olderDup = addMessage(world, "wow::WOW::alice", { id = "dup", text = "older dup" })
  local newerDup = addMessage(world, "wow::WOW::alice", { id = "dup", text = "newer dup" })
  olderDup.wireId = "w-old"
  newerDup.wireId = "w-new"
  check(Win.ApplyReaction("wow::WOW::alice", "dup", "joy") == true,
    "Challenge #3. a reaction on a shared local id applies")
  check(newerDup.reactions ~= nil and newerDup.reactions["Tester"] == "joy",
    "Challenge #3. the reaction lands on the newer (wireId-carrying) line")
  check(olderDup.reactions == nil, "Challenge #3. the older line with the shared id is untouched")

  -- Toggle off: the row disables and ApplyReaction refuses outright.
  local worldOff = freshWorld({ settings = { trueSeenReceipts = false } })
  local WinOff, WOff, rtOff = worldOff.Win, worldOff.W, worldOff.rt
  WinOff.Bind(rtOff)
  WinOff.Show()
  addConversation(worldOff, "wow::WOW::alice", {})
  addMessage(worldOff, "wow::WOW::alice", { id = "m1", text = "hi" })
  WinOff.Select("wow::WOW::alice")
  local optsOff = WinOff.MessageMenuOptions("wow::WOW::alice", "m1")
  check(optsOff[3] ~= nil and optsOff[3].disabled == true,
    "X5: trueSeenReceipts off disables the Reactions row")
  check(WinOff.ApplyReaction("wow::WOW::alice", "m1", "heart") == false,
    "X5: trueSeenReceipts off refuses ApplyReaction outright")

  -- KI-1: the Window receipts gates fail CLOSED. When Comm answers
  -- unknown (nil — no Comm, a throw, or no readable setting), the gates
  -- refuse / disable exactly as on an explicit false; only an explicit
  -- true opens them.
  do
    local origAllowed = W.Comm.ReceiptsAllowed
    W.Comm.ReceiptsAllowed = function() return nil end
    -- A fresh line: m1 already carries a reaction, and a repeat set of
    -- the same glyph answers false for an unrelated reason.
    local ki1Msg = addMessage(world, "wow::WOW::alice", { id = "ki1", text = "ki-1 line" })
    check(Win.ApplyReaction("wow::WOW::alice", "ki1", "joy") == false,
      "KI-1. an unknown ReceiptsAllowed answer refuses ApplyReaction")
    check(ki1Msg.reactions == nil, "KI-1. the refused pick stores nothing")
    local optsUnknown = Win.MessageMenuOptions("wow::WOW::alice", "m1")
    check(optsUnknown[3] ~= nil and optsUnknown[3].disabled == true,
      "KI-1. an unknown ReceiptsAllowed answer disables the Reactions row")
    check(Win.OpenReactionPalette("wow::WOW::alice", "m1", nil) == false,
      "KI-1. an unknown ReceiptsAllowed answer refuses OpenReactionPalette")
    W.Comm.ReceiptsAllowed = origAllowed
  end

  -- Typing indicator: state + expiry prune (paint shipped with the
  -- comm foundation; this pins the state the paint reads).
  local Comm = W.Comm
  check(Comm.SetTyping(rt, "wow::WOW::alice", true) == true, "X5: SetTyping records typing state")
  check(Comm.IsTyping(rt, "wow::WOW::alice") == true, "X5: the typing state is readable")
  rt.commTyping["wow::WOW::alice"] = 1699999999 -- expired (now is 1700000000)
  Win.UpdateTypingExpiry()
  check(Comm.IsTyping(rt, "wow::WOW::alice") == false, "X5: an expired typing entry is pruned")
end

-- ── X6: Settings surface builds the quick-reply slots ──────────────────────
do
  local f = io.open(root .. "/MightiePack/Options.lua", "r")
  check(f ~= nil, "X6: Options.lua is readable")
  if f then
    local source = f:read("*a")
    f:close()
    check(source:find('"Quick reply "', 1, true) ~= nil,
      "X6: Settings builds the ten quick-reply slots")
    check(source:find("W.SetQuickReplies", 1, true) ~= nil
      and source:find("W.MoveQuickReply", 1, true) ~= nil,
      "X6: Settings commits and reorders through the Core quick-reply setters")
  end
end

-- ── X7: B1 two-client reactions + B2 draft reload (fix round t_fa367401) ───
do
  -- B1: sender id 77 / wireId w1, receiver copy id 12 / wireId w1. The
  -- Window path (local id only) must put w1 on the wire, and the receiver
  -- must land it by wireId — never by a coincidental local id.
  local sent = {}
  local chatApi = {
    SendChatMessage = function() end,
    SendAddonMessage = function(...) sent[#sent + 1] = { ... } return true end,
    RegisterAddonMessagePrefix = function() return true end,
  }
  local alice = freshWorld({ chatApi = chatApi })
  alice.Win.Bind(alice.rt)
  alice.Win.Show()
  addConversation(alice, "wow::WOW::alice", {})
  local aMsg = addMessage(alice, "wow::WOW::alice", { id = "77", text = "hello there" })
  aMsg.wireId = "w1"
  alice.rt.commPresence = { ["wow::WOW::alice"] = { expiresAt = 1700000600, capabilities = 15 } }
  check(alice.Win.ApplyReaction("wow::WOW::alice", "77", "heart") == true,
    "X7/B1: Window reaction from the local id succeeds")
  check(#sent == 1 and sent[1][2] == "1|R|S|w1|heart|Tester",
    "X7/B1: the wire frame names the wireId w1, not local id 77 (got " .. tostring(sent[1] and sent[1][2]) .. ")")
  check(aMsg.reactions ~= nil and aMsg.reactions["Tester"] == "heart",
    "X7/B1: the sender's own copy records the reaction")
  local bob = freshWorld({ chatApi = chatApi })
  addConversation(bob, "wow::WOW::alice", {})
  local bMsg = addMessage(bob, "wow::WOW::alice", { id = "12", text = "hello there" })
  bMsg.wireId = "w1"
  check(bob.W.Comm.ApplyReaction(bob.rt, "wow::WOW::alice", "w1", "set", "heart", "Tester") == true
    and bMsg.reactions ~= nil and bMsg.reactions["Tester"] == "heart",
    "X7/B1: the receiver lands a wireId-keyed reaction on its id-12 copy")
  check(bob.W.Comm.ApplyReaction(bob.rt, "wow::WOW::alice", "77", "set", "joy", "Tester") == false
    and (bMsg.reactions == nil or bMsg.reactions["Tester"] == "heart"),
    "X7/B1: a frame keyed by the sender's local id 77 is dropped on the receiver")
  check(bob.W.Comm.ApplyReaction(bob.rt, "wow::WOW::alice", "12", "set", "joy", "Tester") == false
    and bMsg.reactions["Tester"] == "heart",
    "X7/B1: a frame keyed by the receiver's own local id fails closed when a wireId exists")
  check(bob.W.Comm.ApplyReaction(bob.rt, "wow::WOW::alice", "w-other", "set", "joy", "Tester") == false,
    "X7/B1: a different wireId is dropped")

  -- B2: session 1 types a draft; session 2 is a fresh world over the SAME
  -- saved account + character tables (the /reload shape). The persisted
  -- active key must restore on Toggle, survive clicking the active
  -- contact, survive a switch away and back, and clear on send.
  local sent2 = {}
  local chatApi2 = {
    SendChatMessage = function(...) sent2[#sent2 + 1] = { ... } end,
  }
  local first = freshWorld({ chatApi = chatApi2 })
  first.Win.Bind(first.rt)
  first.Win.Show()
  addConversation(first, "wow::WOW::alice", {})
  addConversation(first, "wow::WOW::bob", {})
  first.Win.Select("wow::WOW::alice")
  first.W.composer:SetText("half-typed thought")
  check(first.Store.GetDraft(first.rt.store.conversations["wow::WOW::alice"]) == "half-typed thought",
    "X7/B2: session 1 stores the draft")
  check(first.character.activeConversationKey == "wow::WOW::alice",
    "X7/B2: the active key persists for the reload")
  local second = freshWorld({ accountState = first.account, characterState = first.character, chatApi = chatApi2 })
  second.Win.Bind(second.rt)
  check(second.Win.ActiveKey() == "wow::WOW::alice", "X7/B2: the active key survives into the fresh world")
  second.Win.Toggle()
  check(second.W.composer:GetText() == "half-typed thought",
    "X7/B2: Toggle/open restores the stored draft after a reload (got " .. tostring(second.W.composer:GetText()) .. ")")
  second.Win.Select("wow::WOW::alice")
  check(second.W.composer:GetText() == "half-typed thought",
    "X7/B2: clicking the already-active contact keeps the draft")
  second.Win.Select("wow::WOW::bob")
  check(second.W.composer:GetText() == "",
    "X7/B2: switching away starts Bob's box empty")
  check(second.Store.GetDraft(second.rt.store.conversations["wow::WOW::alice"]) == "half-typed thought",
    "X7/B2: switching away does not clobber Alice's stored draft")
  second.Win.Select("wow::WOW::alice")
  check(second.W.composer:GetText() == "half-typed thought",
    "X7/B2: switching back restores Alice's draft again")
  sent2 = {}
  check(second.Win.SendComposer() == true and #sent2 >= 1, "X7/B2: the restored draft sends")
  check(second.Store.GetDraft(second.rt.store.conversations["wow::WOW::alice"]) == nil,
    "X7/B2: sending the restored draft clears it")

  -- N3: with zero saved quick replies the Quick button hides.
  local bare = freshWorld({ chatApi = chatApi2 })
  bare.Win.Bind(bare.rt)
  bare.Win.Show()
  addConversation(bare, "wow::WOW::alice", {})
  bare.Win.Select("wow::WOW::alice")
  check(bare.W.quickBtn:IsShown() == true, "X7/N3: the inline Link / Quick icon stays visible in the composer")
end

-- ── X8: draft restore sends no typing frame (Hark Pro round t_e56e1c36) ────
do
  -- A draft restored by restoreDraft's SetText is not the player typing:
  -- with a known pack peer on the wire, Show / Toggle / Refresh /
  -- Select(active) must send ZERO 1|T|1 frames (and, with nothing announced,
  -- zero frames at all), and one real keystroke after the restore must still
  -- send exactly one 1|T|1. When the client HAD announced typing for the
  -- thread, the restore must still send exactly ONE 1|T|0 (Jeremy's
  -- follow-up: the peer showing "typing…" is cleared by reopening with a
  -- saved draft).
  local KEY = "wow::WOW::alice"
  local DRAFT = "half-typed thought"
  local function typingFrames(frames)
    local out = {}
    for _, frame in ipairs(frames) do
      if frame[1] == "MPWH" and type(frame[2]) == "string"
        and frame[2]:find("|T|", 1, true) ~= nil then
        out[#out + 1] = frame[2]
      end
    end
    return out
  end
  local function peerWorld(draft)
    local sent = {}
    local chatApi = {
      SendChatMessage = function() end,
      SendAddonMessage = function(...) sent[#sent + 1] = { ... } return true end,
      RegisterAddonMessagePrefix = function() return true end,
    }
    local world = freshWorld({ chatApi = chatApi })
    world.sent = sent
    world.Win.Bind(world.rt)
    addConversation(world, KEY, {})
    -- A known pack peer: presence unexpired, so Comm.OnComposerText would
    -- send 1|T|1 if it were called with the restored text.
    world.rt.commPresence = { [KEY] = { expiresAt = 1700000600, capabilities = 15 } }
    world.Store.SetDraft(world.rt.store, KEY, draft or DRAFT)
    return world
  end
  local function clearSent(world)
    for i = #world.sent, 1, -1 do
      world.sent[i] = nil
    end
  end
  -- Fold-in (Jeremy's follow-up): a restore must STILL send the typing-stop
  -- (1|T|0) so a peer that was shown "typing…" for this thread is cleared when
  -- the player reopens the window with a saved draft. A stop is only ever sent
  -- when this client had actually announced typing for the thread (the one
  -- state in which a peer can be showing "typing…"): model that announced
  -- state on the runtime, the way the presence map above models the peer.
  local function announceTyping(world)
    world.rt.commTypingOut = { active = true, key = KEY, lastSentAt = 1700000000 }
  end
  -- Exactly ONE frame: the typing-stop 1|T|0 — and never a 1|T|1 start.
  local function stopSent(world, label)
    local frames = typingFrames(world.sent)
    check(#frames == 1, "X8: " .. label .. " restore sends exactly one typing frame (got "
      .. tostring(#frames) .. ": " .. tostring(frames[1]) .. ")")
    check(frames[1] == "1|T|0", "X8: " .. label .. " restore sends the typing-stop 1|T|0, "
      .. "never a 1|T|1 start (got " .. tostring(frames[1]) .. ")")
    local out = world.rt.commTypingOut
    check(type(out) == "table" and out.active ~= true,
      "X8: " .. label .. " restore clears the local typing state after the stop")
  end

  -- Show (post-/reload re-open on the persisted active key)
  local showWorld = peerWorld()
  showWorld.character.activeConversationKey = KEY
  announceTyping(showWorld)
  showWorld.Win.Show()
  check(showWorld.W.composer:GetText() == DRAFT, "X8: Show restores the stored draft")
  stopSent(showWorld, "Show")

  -- Toggle (window opens from hidden)
  local toggleWorld = peerWorld()
  toggleWorld.character.activeConversationKey = KEY
  announceTyping(toggleWorld)
  toggleWorld.Win.Toggle()
  check(toggleWorld.W.composer:GetText() == DRAFT, "X8: Toggle restores the stored draft")
  stopSent(toggleWorld, "Toggle")

  -- Refresh (the box was never loaded for the active key)
  local refreshWorld = peerWorld()
  refreshWorld.Win.Show()
  refreshWorld.character.activeConversationKey = KEY
  clearSent(refreshWorld)
  announceTyping(refreshWorld)
  refreshWorld.Win.Refresh()
  check(refreshWorld.W.composer:GetText() == DRAFT, "X8: Refresh restores the stored draft")
  stopSent(refreshWorld, "Refresh")

  -- Select on the already-active contact
  local selectWorld = peerWorld()
  selectWorld.Win.Show()
  selectWorld.character.activeConversationKey = KEY
  clearSent(selectWorld)
  announceTyping(selectWorld)
  selectWorld.Win.Select(KEY)
  check(selectWorld.W.composer:GetText() == DRAFT, "X8: Select(active) restores the stored draft")
  stopSent(selectWorld, "Select(active)")

  -- The same follow-up through the REAL path (no modelled typing state): type
  -- in thread KEY (one 1|T|1 -> the peer shows "typing…"), then open a thread
  -- with a saved draft (a second contact). That restore sends exactly one
  -- 1|T|0 for the thread just left, and no 1|T|1.
  do
    local OTHER = "wow::WOW::bob"
    local switchWorld = peerWorld()
    addConversation(switchWorld, OTHER, {})
    switchWorld.Store.SetDraft(switchWorld.rt.store, OTHER, "bob's saved draft")
    switchWorld.character.activeConversationKey = KEY
    switchWorld.Win.Show()
    check(switchWorld.W.composer:GetText() == DRAFT,
      "X8: real path — the saved draft opens in the composer")
    switchWorld.W.composer:SetText(DRAFT .. "!")
    local typedFrames = typingFrames(switchWorld.sent)
    check(#typedFrames == 1 and typedFrames[1] == "1|T|1",
      "X8: real path — typing announces 1|T|1 (got " .. tostring(typedFrames[1]) .. ")")
    check(switchWorld.rt.commTypingOut.active == true,
      "X8: real path — the announced typing state is active for the thread")
    clearSent(switchWorld)
    switchWorld.Win.Select(OTHER)
    check(switchWorld.W.composer:GetText() == "bob's saved draft",
      "X8: real path — Select(OTHER) restores OTHER's saved draft")
    stopSent(switchWorld, "real path Select(OTHER) after typing")
  end

  -- A real keystroke after the restore sends exactly one typing frame.
  clearSent(showWorld)
  showWorld.W.composer:SetText(DRAFT .. "!")
  local frames = typingFrames(showWorld.sent)
  check(#frames == 1, "X8: a keystroke after restore sends exactly one typing frame (got "
    .. tostring(#frames) .. ")")
  check(frames[1] == "1|T|1", "X8: the keystroke frame is the typing-start 1|T|1 (got "
    .. tostring(frames[1]) .. ")")

  -- The restore still runs the rest of onComposerTextChanged: chrome, growth
  -- and the byte-cap revert.
  check(showWorld.W.sendBtn._active == true
    and showWorld.W.composerPlaceholder:IsShown() == false,
    "X8: the restore runs refreshComposerChrome (Send active, placeholder hidden)")
  local longWorld = peerWorld(string.rep("long draft line ", 12))
  longWorld.character.activeConversationKey = KEY
  longWorld.Win.Show()
  check(longWorld.W.composerLines ~= nil and longWorld.W.composerLines > 1,
    "X8: the restore runs updateComposerGrowth (long draft grows the box, lines="
      .. tostring(longWorld.W.composerLines) .. ")")
  -- The byte-cap revert still falls back to the restored/accepted text.
  showWorld.W.composer:SetText(string.rep("y", 1200))
  check(showWorld.W.composer:GetText() == DRAFT .. "!",
    "X8: the byte-cap logic still reverts over-cap text to the accepted baseline (got "
      .. tostring(showWorld.W.composer:GetText()) .. ")")
end

if failed > 0 then
  io.stderr:write(("whispers_composer_extras_spec: %d of %d checks FAILED\n"):format(failed, checks))
  os.exit(1)
end
print("whispers_composer_extras_spec: ok (" .. checks .. " checks)")
