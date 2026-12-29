-- whispers_tab_track_spec.lua — Whispers P2 (card t_3702d5b5): each tab keeps
-- its own active key, and ticking a channel in the + checklist sticks.
--
-- Two live defects on main 55845fe:
--   1. Tab bleed — the Channels tab's right pane showed the Party thread
--      selected on Groups. One window-wide `character.activeConversationKey`
--      fed `Win.ActiveKey()` regardless of the active tab; `Win.Toggle` (the
--      icon reopen) picked `Win.MostRecentKey()` across EVERY family and
--      wrote it while `activeTab` stayed "channels", and `Win.SelectTab`
--      re-picked the family's most recent thread on every visit (no memory).
--   2. Channel tick — ticking General wrote `trackedChannels["general"]` but
--      the rail stayed on "No channels tracked": `Win.BuildEntries` lists
--      stored conversations and no thread existed for a channel that had not
--      carried a line yet, so a tick produced zero rows.
--
-- Pins (T = per-tab key, C = channel tick):
--   T1  icon reopen on the Channels tab with nothing selected never pulls
--       another tab's thread in: ActiveKey() nil, no bubble painted, the
--       composer says "No chat selected" (FAILS on 55845fe — Toggle reopened
--       on the Party thread while activeTab stayed "channels");
--   T2  a Groups thread remembered (Party, older than Guild) comes back on a
--       round trip through Channels (FAILS on 55845fe — SelectTab re-picked
--       the family's most recent thread, Guild);
--   T3  a Channels thread remembered (General, older than Trade - City) comes
--       back on a round trip through Groups (FAILS on 55845fe);
--   T4  selecting a whisper from outside its tab (Win.StartConversation — the
--       /wm reply path) brings the Whispers tab forward, paints the whisper
--       there, and leaves the Channels tab's remembered thread intact (FAILS
--       on 55845fe — the whisper painted under the Channels tab);
--   T5  ActiveKey() resolves against the active tab only: a cross-family key
--       (legacy single key, or a stale per-tab slot) is never returned
--       (FAILS on 55845fe — the single key answered on every tab);
--   T6  deleting the remembered thread drops the tab's slot; the tab falls
--       back to its next most recent tracked channel;
--   T7  the saved char-DB shape (activeTab + activeKeyByTab) survives a
--       save/load round trip and resolves per tab.
--   C1  ticking General in the + checklist (its real row click) writes
--       char.trackedChannels["general"], ticks the checklist row and puts
--       General on the rail on the same refresh — no "No channels tracked"
--       (FAILS on 55845fe — zero rows, rail empty);
--   C2  the recording gate reads the same set: a ticked channel's line is
--       stored, an untracked channel's line is refused;
--   C3  unticking removes the row from the rail (record kept) and stops
--       recording;
--   C4  save/load round trip keeps the tick AND the rail row (FAILS on
--       55845fe — the tick persisted, the row did not exist);
--   C5  upgrade repair: a saved tracked channel with no thread record (the
--       live 55845fe state) gets its empty thread at Bind so the rail lists
--       it (FAILS on 55845fe);
--   C6  the Channels empty-rail copy is honest: tracked channels with zero
--       rows read "No channel messages yet.", never "No channels tracked"
--       (FAILS on 55845fe);
--   C7  deleting a ticked channel's thread unticks the channel too: the tick
--       is cleared, the row leaves the rail, a Bind + RepairTrackedChannelThreads
--       pass does not bring it back empty, and the recording gate refuses the
--       channel (FAILS on 1e37b59 — the row returns at the next Bind).
--
-- Run from the repo root:  lua5.1 tests/whispers_tab_track_spec.lua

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

local ENGINE_FILES = {
  "Identity.lua", "Mention.lua", "TextLimits.lua", "MessageSplit.lua", "Retention.lua",
  "Store.lua", "Transport.lua", "Comm.lua", "Who.lua", "Pending.lua", "Ingest.lua", "Send.lua",
  "Filters.lua", "Core.lua", "Actions.lua",
}

-- A fresh copy of the pack's Whispers module (Theme + engine + window) over
-- fresh stores, bound and ready. opts.characterState / opts.accountState seed
-- the saved tables (used by the round-trip and upgrade-repair pins).
local function newWorld(opts)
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
    local chunk, err = loadfile(root .. "/MightiePack/" .. rel)
    check(chunk ~= nil, "loadfile " .. rel .. ": " .. tostring(err))
    if chunk then
      local ok, e = pcall(chunk, "MightiePack", world.pkg)
      check(ok, "load " .. rel .. ": " .. tostring(e))
    end
  end
  world.W = world.pkg.Whispers
  world.Win = world.W.Window
  world.Store = world.W.Store
  world.Ingest = world.W.Ingest
  local account = opts.accountState or { schemaVersion = 1, conversations = {}, settings = {} }
  account.conversations = account.conversations or {}
  account.settings = account.settings or {}
  local character = opts.characterState or {}
  world.W.SeedAccountStore(account)
  world.W.FillSettingsDefaults(account.settings)
  world.W.FillCharacterDefaults(character)
  world.account, world.character = account, character
  world.clock = opts.clock or { now = 1000000 }
  _G.time = function() return world.clock.now end
  world.rt = world.W.BuildRuntime({
    accountState = account,
    characterState = character,
    localProfileId = "tester-realm",
    localPlayerName = "Tester",
    localPlayerClassTag = "MAGE",
    now = function() return world.clock.now end,
    chatApi = opts.chatApi or {},
    bnetApi = opts.bnetApi or {},
    getGuildInfo = opts.getGuildInfo or function() return "Sunset Knights" end,
    getChannelName = opts.getChannelName or function(id)
      if id == 1 then return 1, "General", "General" end
      return 2, "Trade - City", "Trade - City"
    end,
    getChannelList = opts.getChannelList or function()
      return 1, "General", false, 2, "Trade - City", false
    end,
    unitExists = opts.unitExists or function(u) return u == "player" end,
    unitGUID = opts.unitGUID or function(u) return u == "player" and "Player-00000001" or nil end,
    unitIsGroupLeader = opts.unitIsGroupLeader or function(u) return u == "player" end,
    playerInfoByGUID = opts.playerInfoByGUID or {},
  })
  world.W.rt = world.rt
  world.Win.Bind(world.rt)
  return world
end

local function addThread(world, key, meta, lines)
  local conversation = world.Store.NewRecord.New(key, meta)
  for field, value in pairs(meta) do
    if conversation[field] == nil then
      conversation[field] = value
    end
  end
  conversation.messages = {}
  for index, line in ipairs(lines or {}) do
    conversation.messages[index] = line
  end
  conversation.lastActivityAt = meta.lastActivityAt or 0
  conversation.lastPreview = lines and lines[#lines] and lines[#lines].preview or nil
  world.rt.store.threads[key] = conversation
  return conversation
end

local function addWhisper(world, key, meta, lines)
  local conversation = world.Store.EnsureConversation(world.rt.store, key, meta)
  conversation.displayName = meta.displayName
  conversation.messages = {}
  for index, line in ipairs(lines or {}) do
    conversation.messages[index] = line
  end
  conversation.lastActivityAt = meta.lastActivityAt or 0
  return conversation
end

local PARTY = "group::party::player-00000001"
local GUILD = "group::guild::sunset knights"
local GENERAL = "channel::general"
local TRADE = "channel::trade - city"
local ALICE = "wow::WOW::alice"

local function seed(world)
  addWhisper(world, ALICE, { displayName = "Alice", lastActivityAt = 100 },
    { { id = "w1", direction = "in", kind = "user", text = "alice whisper line", sentAt = 900, playerName = "Alice" } })
  addThread(world, PARTY, { family = "group", channel = "PARTY", title = "Party", lastActivityAt = 200 },
    { { id = "p1", direction = "in", kind = "user", text = "party line here", sentAt = 900, playerName = "Bob",
        preview = "Bob: party line here" } })
  addThread(world, GUILD, { family = "group", channel = "GUILD", title = "Guild", guildName = "Sunset Knights",
      lastActivityAt = 260 },
    { { id = "g1", direction = "in", kind = "user", text = "guild line here", sentAt = 900, playerName = "Ann",
        preview = "Ann: guild line here" } })
  addThread(world, GENERAL, { family = "channel", channel = "CHANNEL", title = "General", channelBaseName = "General",
      lastActivityAt = 300 },
    { { id = "c1", direction = "in", kind = "user", text = "general line here", sentAt = 900, playerName = "Cara",
        preview = "Cara: general line here" } })
  addThread(world, TRADE, { family = "channel", channel = "CHANNEL", title = "Trade - City",
      channelBaseName = "Trade - City", lastActivityAt = 360 },
    { { id = "c2", direction = "in", kind = "user", text = "trade line here", sentAt = 900, playerName = "Dan",
        preview = "Dan: trade line here" } })
end

-- Visible rail rows (the painted names, in order).
local function railNames(world)
  local names = {}
  for _, row in ipairs(world.W.railRows or {}) do
    if row:IsShown() then
      names[#names + 1] = tostring(row._name and row._name:GetText() or "?")
    end
  end
  return names
end

-- Visible transcript lines (bubble text, or the system line's text).
local function transcriptLines(world)
  local lines = {}
  for _, row in ipairs(world.W.transcriptRows or {}) do
    if row:IsShown() then
      local text = row._text and row._text:GetText() or row._system and row._system:GetText() or ""
      lines[#lines + 1] = tostring(text)
    end
  end
  return lines
end

local function hasLine(lines, needle)
  for _, line in ipairs(lines) do
    if tostring(line):find(needle, 1, true) ~= nil then
      return true
    end
  end
  return false
end

-- The saved-variable round trip: the client writes the DB tables as a Lua
-- literal and reads them back. Only plain data is kept (no functions).
local function serialize(value)
  local kind = type(value)
  if kind == "string" then
    return string.format("%q", value)
  elseif kind == "number" then
    if value ~= value or value == math.huge or value == -math.huge then
      return "0"
    end
    return string.format("%.17g", value)
  elseif kind == "boolean" then
    return tostring(value)
  elseif kind == "table" then
    local parts = {}
    for key, item in pairs(value) do
      local keyText
      if type(key) == "string" then
        keyText = string.format("[%q]", key)
      elseif type(key) == "number" then
        keyText = string.format("[%.17g]", key)
      else
        keyText = nil
      end
      if keyText ~= nil and type(item) ~= "function" and type(item) ~= "userdata"
        and type(item) ~= "thread" then
        parts[#parts + 1] = keyText .. "=" .. serialize(item)
      end
    end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  return "nil"
end

local function roundTrip(value)
  local chunk = loadstring("return " .. serialize(value))
  if type(chunk) ~= "function" then
    return nil
  end
  local ok, copy = pcall(chunk)
  if not ok then
    return nil
  end
  return copy
end

-- The + checklist row for `baseName` (opens the real cursor menu, walks its
-- children for the pooled row carrying the entry, clicks it).
local function clickChecklistRow(world, baseName)
  local menu = world.W.channelMenu
  check(type(menu) == "table" and type(menu.OpenAt) == "function",
    "the Channels + checklist widget exists")
  if type(menu) ~= "table" or type(menu.OpenAt) ~= "function" then
    return false
  end
  if menu:IsOpen() then
    menu:Close()
  end
  check(menu:OpenAt(40, 40) == true, "the + checklist opens")
  local function findRow(frame, depth)
    if type(frame) ~= "table" or depth > 4 then
      return nil
    end
    local entry = frame._entry
    if type(entry) == "table" and entry.value == baseName then
      return frame
    end
    if type(frame.GetChildren) == "function" then
      for _, child in ipairs(frame:GetChildren()) do
        local hit = findRow(child, depth + 1)
        if hit ~= nil then
          return hit
        end
      end
    end
    return nil
  end
  local row = nil
  for _, child in ipairs(world.W.frame:GetChildren()) do
    row = findRow(child, 0)
    if row ~= nil then
      break
    end
  end
  if row == nil then
    return false
  end
  local onClick = row:GetScript("OnClick")
  if type(onClick) ~= "function" then
    return false
  end
  onClick(row)
  return true
end

-- ── T1: the icon reopen never pulls another tab's thread in ────────────────
do
  local world = newWorld()
  local Win = world.Win
  seed(world)
  world.character.activeTab = "channels"   -- channels: nothing tracked, no channel thread of its own
  world.rt.store.threads[GENERAL] = nil
  world.rt.store.threads[TRADE] = nil
  Win.Show()
  Win.Flush()
  check(Win.ActiveKey() == nil, "T1. channels tab with no selection: ActiveKey() nil")
  Win.Hide()
  Win.Toggle()                                -- the floating icon's reopen
  Win.Flush()
  check(world.character.activeTab == "channels", "T1. Toggle keeps the active tab on channels")
  check(Win.ActiveKey() == nil,
    "T1. Toggle on an empty channels tab does not adopt the Party thread — got " .. tostring(Win.ActiveKey()))
  local lines = transcriptLines(world)
  check(#lines == 0 and not hasLine(lines, "party line here"),
    "T1. the channels tab paints no Party bubble (got " .. table.concat(lines, " | ") .. ")")
  check(world.W.composerPlaceholder:GetText() == Win.COMPOSER_PLACEHOLDER_NO_THREAD,
    "T1. the composer reads \"No chat selected\" on the empty channels tab — got "
      .. tostring(world.W.composerPlaceholder:GetText()))
  check(#railNames(world) == 0, "T1. the channels rail lists no rows")
end

-- ── T2 / T3: each tab remembers its own thread ─────────────────────────────
do
  local world = newWorld()
  local Win = world.Win
  seed(world)
  world.character.trackedChannels["general"] = true
  world.character.trackedChannels["trade - city"] = true
  Win.Show()
  Win.Flush()

  -- Groups: Party (older) and Guild (newer). Pick Party explicitly.
  Win.SelectTab("groups")
  Win.Flush()
  check(Win.ActiveKey() == GUILD, "T2. first visit to Groups selects its most recent thread (Guild)")
  Win.Select(PARTY)
  Win.Flush()
  check(Win.ActiveKey() == PARTY, "T2. Party selected on Groups")

  -- Leave for Channels, come back: Groups returns to Party, not Guild.
  Win.SelectTab("channels")
  Win.Flush()
  check(Win.ActiveKey() ~= PARTY, "T2. channels tab never resumes the Groups thread")
  check(Win.ActiveKey() == TRADE, "T2. first visit to Channels selects its most recent tracked thread (Trade - City)")

  Win.SelectTab("groups")
  Win.Flush()
  check(Win.ActiveKey() == PARTY,
    "T2. returning to Groups restores its remembered thread (Party) — got " .. tostring(Win.ActiveKey()))
  local lines = transcriptLines(world)
  check(hasLine(lines, "party line here") and not hasLine(lines, "guild line here"),
    "T2. the Groups transcript paints Party, not Guild")

  -- T3: Channels: General (older) and Trade - City (newer). Pick General.
  Win.SelectTab("channels")
  Win.Flush()
  Win.Select(GENERAL)
  Win.Flush()
  check(Win.ActiveKey() == GENERAL, "T3. General selected on Channels")
  Win.SelectTab("groups")
  Win.Flush()
  check(Win.ActiveKey() == PARTY, "T3. Groups still remembers Party after Channels switched to General")
  Win.SelectTab("channels")
  Win.Flush()
  check(Win.ActiveKey() == GENERAL,
    "T3. returning to Channels restores its remembered thread (General) — got " .. tostring(Win.ActiveKey()))
  lines = transcriptLines(world)
  check(hasLine(lines, "general line here") and not hasLine(lines, "trade line here"),
    "T3. the Channels transcript paints General, not the most recent channel")
  local keys = type(world.character.activeKeyByTab) == "table" and world.character.activeKeyByTab or {}
  check(keys.groups == PARTY and keys.channels == GENERAL,
    "T3. both tabs hold their own remembered key")
end

-- ── T4: a selection from outside its tab brings its own tab forward ────────
do
  local world = newWorld()
  local Win = world.Win
  seed(world)
  world.character.trackedChannels["general"] = true
  world.character.trackedChannels["trade - city"] = true
  Win.Show()
  Win.Flush()
  Win.SelectTab("channels")
  Win.Flush()
  check(Win.ActiveKey() == TRADE, "T4. Channels starts on its most recent tracked thread")
  -- The /wm reply path: rt.startConversation(whisper key) -> Win.StartConversation.
  check(Win.StartConversation(ALICE) == true, "T4. StartConversation opens the whisper")
  Win.Flush()
  check(world.character.activeTab == "whispers", "T4. selecting a whisper brings the Whispers tab forward")
  check(Win.ActiveKey() == ALICE, "T4. the whisper is the active key on its own tab")
  local lines = transcriptLines(world)
  check(hasLine(lines, "alice whisper line") and not hasLine(lines, "trade line here"),
    "T4. the Whispers tab paints the whisper, never the channel thread")
  Win.SelectTab("channels")
  Win.Flush()
  check(Win.ActiveKey() == TRADE, "T4. the Channels tab kept its remembered thread through the whisper selection")
end

-- ── T5: ActiveKey() resolves against the active tab only ───────────────────
do
  local world = newWorld()
  local Win = world.Win
  seed(world)
  world.character.activeTab = "channels"
  -- Legacy single key from before the per-tab map: a Groups key on the
  -- Channels tab is another family — never the Channels tab's selection.
  world.character.activeConversationKey = PARTY
  world.character.activeKeyByTab = {}
  Win.Show()
  check(Win.ActiveKey() == nil,
    "T5. a legacy Groups key is never returned while Channels is active — got " .. tostring(Win.ActiveKey()))
  -- A stale per-tab slot naming another family is dropped.
  world.character.activeKeyByTab.channels = PARTY
  check(Win.ActiveKey() == nil, "T5. a stale cross-family per-tab slot is not returned")
  check(world.character.activeKeyByTab.channels == nil, "T5. the stale cross-family slot is dropped")
  -- Same-family legacy key still resolves (a pre-map save keeps working).
  world.character.activeConversationKey = GENERAL
  world.character.activeKeyByTab = {}
  check(Win.ActiveKey() == GENERAL, "T5. a legacy same-family key still resolves on its own tab")
end

-- ── T6: deleting the remembered thread drops the slot ──────────────────────
do
  local world = newWorld()
  local Win = world.Win
  seed(world)
  world.character.trackedChannels["general"] = true
  world.character.trackedChannels["trade - city"] = true
  Win.Show()
  Win.Flush()
  Win.SelectTab("channels")
  Win.Flush()
  Win.Select(GENERAL)
  Win.Flush()
  check(Win.ActiveKey() == GENERAL, "T6. General selected")
  check(Win.DeleteKey(GENERAL) == true, "T6. deleting General succeeds")
  Win.Flush()
  check(type(world.character.activeKeyByTab) == "table"
    and world.character.activeKeyByTab.channels == nil, "T6. the Channels slot that named General is cleared")
  check(Win.ActiveKey() == nil, "T6. the deleted thread is no longer the active key")
  Win.SelectTab("channels")
  Win.Flush()
  check(Win.ActiveKey() == TRADE,
    "T6. the Channels tab falls back to its next most recent tracked thread — got " .. tostring(Win.ActiveKey()))
end

-- ── T7: the saved char-DB shape survives a save/load round trip ────────────
do
  local world = newWorld()
  local Win = world.Win
  seed(world)
  world.character.trackedChannels["general"] = true
  world.character.trackedChannels["trade - city"] = true
  Win.Show()
  Win.Flush()
  Win.SelectTab("groups")
  Win.Flush()
  Win.Select(PARTY)
  Win.SelectTab("channels")
  Win.Flush()
  Win.Select(GENERAL)
  Win.SelectTab("whispers")
  Win.Flush()
  Win.Select(ALICE)
  Win.Flush()
  local savedChar = roundTrip(world.character)
  local savedAccount = roundTrip(world.account)
  check(savedChar ~= nil and savedAccount ~= nil, "T7. the saved tables serialize/load")
  local savedKeys = type(savedChar.activeKeyByTab) == "table" and savedChar.activeKeyByTab or {}
  check(savedChar.activeTab == "whispers", "T7. activeTab is saved")
  check(type(savedChar.activeKeyByTab) == "table"
    and savedKeys.groups == PARTY
    and savedKeys.channels == GENERAL
    and savedKeys.whispers == ALICE,
    "T7. each tab's remembered key is saved in the char DB")

  local world2 = newWorld({ characterState = savedChar, accountState = savedAccount })
  local Win2 = world2.Win
  Win2.Show()
  Win2.Flush()
  check(Win2.ActiveKey() == ALICE, "T7. after reload the Whispers tab returns to its remembered key")
  Win2.SelectTab("groups")
  Win2.Flush()
  check(Win2.ActiveKey() == PARTY,
    "T7. after reload Groups returns to Party (not the most recent Guild) — got " .. tostring(Win2.ActiveKey()))
  Win2.SelectTab("channels")
  Win2.Flush()
  check(Win2.ActiveKey() == GENERAL,
    "T7. after reload Channels returns to General (not the most recent Trade - City) — got "
      .. tostring(Win2.ActiveKey()))
end

-- ── C1 / C2 / C3 / C6: tick, record, untick, honest copy ───────────────────
do
  local world = newWorld()
  local Win = world.Win
  world.character.activeTab = "channels"
  Win.Show()
  Win.Flush()
  check(next(world.character.trackedChannels) == nil, "C1. nothing tracked to start")
  check(#world.rt.store.threads == 0 or world.rt.store.threads[GENERAL] == nil,
    "C1. no General thread exists before the tick")
  local options = Win.ChannelChecklistOptions()
  local generalOpt = nil
  for _, opt in ipairs(options) do
    if opt.value == "General" then generalOpt = opt end
  end
  check(generalOpt ~= nil and generalOpt.checked == false, "C1. the checklist lists General unticked")
  check(world.W.railEmpty:IsShown() == true
    and world.W.railEmpty:GetText() == "No channels tracked — use + to pick one.",
    "C1. before the tick the empty rail says nothing is tracked")

  -- Tick General through the + checklist's own row click.
  check(clickChecklistRow(world, "General") == true, "C1. the + checklist row for General clicks")
  Win.Flush()
  check(world.character.trackedChannels["general"] == true, "C1. the tick writes char.trackedChannels[\"general\"]")
  check(Win.IsChannelTracked("General") == true and world.rt.isChannelTracked("General") == true,
    "C1. both the window and the runtime see the tick")
  local names = railNames(world)
  check(#names == 1 and names[1] == "General",
    "C1. General is on the rail on the same refresh — got [" .. table.concat(names, ", ") .. "]")
  check(world.W.railEmpty:IsShown() == false, "C1. the rail no longer shows the \"No channels tracked\" empty state")
  local entries = Win.BuildEntries(world.rt, "")
  check(#entries == 1 and entries[1].key == GENERAL, "C1. the Channels tab lists channel::general")
  check(Win.ChannelChecklistOptions()[1].checked == true, "C1. reopening the checklist shows General ticked")

  -- C2: the recording gate reads the same set.
  local _, generalResult = world.Ingest.Dispatch(world.rt, "CHAT_MSG_CHANNEL", "hello general", "Alice",
    "", "General", "", "", "", 1, "General", "", "L1", nil)
  check(generalResult ~= nil and generalResult.conversationKey == GENERAL,
    "C2. the ticked channel's line is recorded")
  local generalConv = world.rt.store.threads[GENERAL]
  check(generalConv ~= nil and #generalConv.messages == 1 and generalConv.messages[1].text == "hello general",
    "C2. the line lands in channel::general")
  check(generalConv ~= nil and generalConv.family == "channel" and generalConv.channelBaseName == "General",
    "C2. the thread carries the channel metadata")
  local _, tradeResult = world.Ingest.Dispatch(world.rt, "CHAT_MSG_CHANNEL", "buy my stuff", "Bob",
    "", "Trade - City", "", "", "", 2, "Trade - City", "", "L2", nil)
  check(tradeResult == nil and world.rt.store.threads[TRADE] == nil,
    "C2. an untracked channel's line is still refused")
  Win.Flush()
  check(#railNames(world) == 1, "C2. the rail still lists only the tracked channel")

  -- C6: the empty-rail copy is honest while a channel is tracked but filtered out.
  Win.SetSearch("zzzz-no-such-chat")
  Win.Flush()
  check(world.W.railEmpty:IsShown() == true, "C6. a search that matches nothing shows the rail empty state")
  check(world.W.railEmpty:GetText() == "No channel messages yet.",
    "C6. tracked channels with zero rows do not read \"No channels tracked\" — got "
      .. tostring(world.W.railEmpty:GetText()))
  Win.SetSearch("")
  Win.Flush()
  check(#railNames(world) == 1, "C6. clearing the search brings General back")

  -- C3: untick removes the row and stops recording; the record stays.
  check(clickChecklistRow(world, "General") == true, "C3. the ticked checklist row clicks")
  Win.Flush()
  check(world.character.trackedChannels["general"] == nil, "C3. untick clears char.trackedChannels[\"general\"]")
  check(Win.IsChannelTracked("General") == false and world.rt.isChannelTracked("General") == false,
    "C3. both predicates now read false")
  check(#railNames(world) == 0, "C3. the unticked channel leaves the rail")
  check(#Win.BuildEntries(world.rt, "") == 0, "C3. BuildEntries lists nothing after the untick")
  check(world.W.railEmpty:IsShown() == true
    and world.W.railEmpty:GetText() == "No channels tracked — use + to pick one.",
    "C3. with nothing tracked the empty rail says so again")
  check(world.Store.Find(world.rt.store, GENERAL) ~= nil, "C3. the stored channel record stays under retention")
  local _, afterUntick = world.Ingest.Dispatch(world.rt, "CHAT_MSG_CHANNEL", "after untick", "Alice",
    "", "General", "", "", "", 1, "General", "", "L3", nil)
  check(afterUntick == nil, "C3. recording stops for the unticked channel")
  check(#world.rt.store.threads[GENERAL].messages == 1, "C3. no line is appended after the untick")
end

-- ── C4: the tick and the rail row survive a save/load round trip ───────────
do
  local world = newWorld()
  local Win = world.Win
  world.character.activeTab = "channels"
  Win.Show()
  Win.Flush()
  check(clickChecklistRow(world, "General") == true, "C4. General ticked")
  Win.Flush()
  local savedChar = roundTrip(world.character)
  local savedAccount = roundTrip(world.account)
  check(savedChar ~= nil and savedAccount ~= nil, "C4. the saved tables serialize/load")
  check(savedChar.trackedChannels.general == true, "C4. the tick is in the saved char DB")

  local world2 = newWorld({ characterState = savedChar, accountState = savedAccount })
  local Win2 = world2.Win
  check(world2.character.trackedChannels["general"] == true, "C4. the tick survives the reload")
  check(Win2.IsChannelTracked("General") == true and world2.rt.isChannelTracked("General") == true,
    "C4. the reloaded runtime sees the tick")
  Win2.Show()
  Win2.SelectTab("channels")
  Win2.Flush()
  local names = railNames(world2)
  check(#names == 1 and names[1] == "General",
    "C4. the reloaded rail lists General — got [" .. table.concat(names, ", ") .. "]")
  check(world2.W.railEmpty:IsShown() == false, "C4. no empty-rail line after the reload")
  local _, result = world2.Ingest.Dispatch(world2.rt, "CHAT_MSG_CHANNEL", "still recording", "Alice",
    "", "General", "", "", "", 1, "General", "", "L4", nil)
  check(result ~= nil and result.conversationKey == GENERAL, "C4. the reloaded channel still records")
end

-- ── C5: upgrade repair — the live 55845fe state (ticked, no thread) ────────
do
  local saved = {
    activeTab = "channels",
    trackedChannels = { general = true },
  }
  local world = newWorld({ characterState = saved })
  local Win = world.Win
  check(world.character.trackedChannels["general"] == true, "C5. the saved tick is kept")
  local repaired = world.rt.store.threads[GENERAL]
  check(repaired ~= nil, "C5. Bind gives the tracked channel its missing empty thread")
  check(repaired ~= nil and repaired.family == "channel" and repaired.channelBaseName == "General",
    "C5. the repaired thread carries the channel metadata")
  check(repaired ~= nil and #repaired.messages == 0, "C5. the repaired thread starts empty")
  Win.Show()
  Win.SelectTab("channels")
  Win.Flush()
  local names = railNames(world)
  check(#names == 1 and names[1] == "General",
    "C5. the Channels rail lists the already-ticked channel on first open — got ["
      .. table.concat(names, ", ") .. "]")
  check(world.W.railEmpty:IsShown() == false, "C5. the rail shows no empty state for the repaired tick")
  -- A second Bind (already has its thread) repairs nothing and duplicates nothing.
  local again = Win.RepairTrackedChannelThreads(world.rt)
  check(again == 0, "C5. the repair is idempotent")
  local count = 0
  for _ in pairs(world.rt.store.threads) do count = count + 1 end
  check(count == 1, "C5. exactly one channel thread exists after the repair")
end

-- ── C7: deleting a ticked channel's thread unticks the channel (Ruth's #480) ─
-- On 1e37b59 Win.DeleteKey removed the record but left trackedChannels["general"]
-- true, so Win.Bind's RepairTrackedChannelThreads re-created the empty thread
-- and the row came straight back. Deleting the thread must untick the channel
-- too. FAILS on 1e37b59.
do
  local world = newWorld()
  local Win = world.Win
  world.character.activeTab = "channels"
  Win.Show()
  Win.Flush()
  check(clickChecklistRow(world, "General") == true, "C7. General ticked through the + checklist")
  Win.Flush()
  check(world.character.trackedChannels["general"] == true, "C7. the tick is written")
  check(world.rt.store.threads[GENERAL] ~= nil, "C7. the tick created General's empty thread")
  check(#world.rt.store.threads[GENERAL].messages == 0, "C7. General's thread starts empty")
  local names = railNames(world)
  check(#names == 1 and names[1] == "General", "C7. the rail lists General before the delete")

  check(Win.DeleteKey(GENERAL) == true, "C7. deleting General's thread succeeds")
  Win.Flush()
  check(world.character.trackedChannels["general"] == nil,
    "C7. deleting the channel thread clears char.trackedChannels[\"general\"] — got "
      .. tostring(world.character.trackedChannels["general"]))
  check(Win.IsChannelTracked("General") == false and world.rt.isChannelTracked("General") == false,
    "C7. the channel reads untracked for the window and the runtime")
  check(world.rt.store.threads[GENERAL] == nil, "C7. the thread record is removed")
  check(#railNames(world) == 0, "C7. the rail no longer lists General — got ["
    .. table.concat(railNames(world), ", ") .. "]")

  -- A fresh Bind + the repair pass must not resurrect the row as an empty thread.
  check(Win.Bind(world.rt) == true, "C7. a second Bind runs")
  local repaired = Win.RepairTrackedChannelThreads(world.rt)
  check(repaired == 0, "C7. RepairTrackedChannelThreads repairs nothing after the delete (got "
    .. tostring(repaired) .. ")")
  check(world.rt.store.threads[GENERAL] == nil, "C7. a Bind + repair pass does not re-create the thread")
  Win.Show()
  Win.Flush()
  check(#railNames(world) == 0, "C7. the rail still lists no row after the re-Bind — got ["
    .. table.concat(railNames(world), ", ") .. "]")

  -- Recording gate: the unticked channel refuses lines now.
  local _, result = world.Ingest.Dispatch(world.rt, "CHAT_MSG_CHANNEL", "after delete", "Alice",
    "", "General", "", "", "", 1, "General", "", "L7", nil)
  check(result == nil and world.rt.store.threads[GENERAL] == nil,
    "C7. the recording gate refuses the unticked channel after the delete")
end

print((("-- whispers_tab_track_spec: %d checks, %d failed"):format(checks, failed)))
io.stdout:flush()
if failed > 0 then
  os.exit(1)
end
