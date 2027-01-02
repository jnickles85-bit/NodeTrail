-- whispers_who_quiet_spec.lua — M-02 rework + IMP-02 (Dec 29 2026).
--
-- Jeremy's in-client probes on 1.60.1 (build 74994be):
--   * C_FriendList.SetWhoToUi(true) + SendWho opens the Looking For Group
--     panel — every thread click would pop it. Never call SetWhoToUi.
--   * GetWhoInfo's fields are race / class ("Tauren", "Hunter"); raceStr /
--     classStr are nil.
--   * With SetWhoToUi(false) GetWhoInfo(1) answered nothing: the result only
--     arrives as the chat line
--         [Name]: Level 55 Undead Paladin <Guild> - Zone
--     plus a "1 player total" line.
--   * Names are First Surname: UnitName("player") = "Alice", /who fullName
--     = "Alice Smith".
--
-- Pins (all FAIL at 74994be where they apply):
--   P0  no SetWhoToUi call anywhere: source scan over every TOC-listed
--       MightiePack file, plus no runtime call (global or C_FriendList) on
--       send or answer;
--   P1  parser: name / level / race / class / guild / zone from the who line,
--       including a guildless line and a two-word name;
--   P2  the CHAT_MSG_SYSTEM filter is registered BEFORE SendWho, swallows
--       ONLY our pending result (the who line + its "N player(s) total"
--       line), feeds Who's answer data (presence/level/race/class/guild/zone)
--       and is removed when the total line arrives; unrelated system lines and
--       another player's who line pass through;
--   P3  synchronous client emission during SendWho (the whole answer arrives
--       inside SendWho, as the client's quiet path does) — nothing reaches
--       chat, the cache + presence are filled, the filter is gone;
--   P4  the player's own /who still prints: with no pending query nothing is
--       suppressed;
--   P5  timeout (Who.Tick) removes the filter and forgets the query;
--   P6  SendWho failed: no filter is left behind;
--   P7  WHO_LIST_UPDATE reads race/class FIRST (raceStr/classStr only as a
--       fallback), fills guild/zone, and drops a pending chat filter;
--   P8  strictmocks: GetWhoInfo answers race/class (never raceStr/classStr)
--       and SendWho emits the probe-format chat line + total line.
--
-- Run from the repo root:  lua5.1 tests/whispers_who_quiet_spec.lua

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

local H = dofile(root .. "/tests/support/whispers.lua")
local Strict = dofile(root .. "/tests/support/strictmocks.lua")

local pkg, W = H.Load(root)
local Who, Store = W.Who, W.Store

local function readAll(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local text = f:read("*a")
  f:close()
  return text
end

-- ── The fake chat surface + CHAT_MSG_SYSTEM filter registry ─────────────────
local chat = {}
local chatFrame = {
  AddMessage = function(_, msg) chat[#chat + 1] = tostring(msg) end,
  GetName = function() return "ChatFrame1" end,
}
_G.DEFAULT_CHAT_FRAME = chatFrame

local filters = {}
local addCount, removeCount = 0, 0
local filterEvents = {}
local order = {}

_G.ChatFrame_AddMessageEventFilter = function(eventName, fn)
  filters[#filters + 1] = { event = eventName, fn = fn }
  addCount = addCount + 1
  filterEvents[eventName] = (filterEvents[eventName] or 0) + 1
  order[#order + 1] = "add:" .. tostring(eventName)
end
_G.ChatFrame_RemoveMessageEventFilter = function(eventName, fn)
  removeCount = removeCount + 1
  for index = #filters, 1, -1 do
    if filters[index].event == eventName and filters[index].fn == fn then
      table.remove(filters, index)
    end
  end
end

-- One CHAT_MSG_SYSTEM line arrives: every registered filter decides. A filter
-- returning true suppresses the line; false lets it into chat. Returns
-- whether the line was suppressed.
local function deliver(text)
  local suppressed = false
  for index = #filters, 1, -1 do
    local entry = filters[index]
    if entry.event == "CHAT_MSG_SYSTEM" then
      local ok, result = pcall(entry.fn, {}, "CHAT_MSG_SYSTEM", text,
        "Player", "Player", nil, nil, "")
      if ok and result == true then
        suppressed = true
      end
    end
  end
  if not suppressed then
    chat[#chat + 1] = tostring(text)
  end
  return suppressed
end

-- SetWhoToUi recorders: the global AND C_FriendList.SetWhoToUi. Neither may
-- ever be called.
local setWhoToUiCalls = {}
local function recordSetWhoToUi(flag)
  setWhoToUiCalls[#setWhoToUiCalls + 1] = flag
end
_G.SetWhoToUi = recordSetWhoToUi

local state = { friends = { Alice = { connected = true } }, who = {} }
local h = Strict.install(state)
h.fl.SetWhoToUi = recordSetWhoToUi
local origSendWho = h.fl.SendWho
h.fl.SendWho = function(query)
  order[#order + 1] = "send:" .. tostring(query)
  return origSendWho(query)
end

local function fresh()
  local rt = H.NewRuntime(W, { localPlayerName = "Alice" })
  local key = "wow::WOW::alice"
  local conv = Store.NewRecord.New(key, {
    channel = "WOW", displayName = "Alice", contactDisplayName = "Alice",
  })
  conv.messages = {}
  rt.store.conversations[key] = conv
  order = {}
  filters = {}
  filterEvents = {}
  addCount, removeCount = 0, 0
  chat = {}
  setWhoToUiCalls = {}
  state.who = {}
  state.whoCount = nil
  state.sendWhoResult = nil
  state.whoFrameShown = false
  state.whoToUi = nil
  state.chatFrame = chatFrame
  state.deliverSystem = deliver
  return rt, key, conv
end

local function formatCalls(list)
  local parts = {}
  for index, value in ipairs(list) do
    parts[index] = tostring(value)
  end
  return table.concat(parts, ",")
end

local function cacheEntryFor(rt, name)
  return type(rt.whoCache) == "table" and rt.whoCache[Who.NameKey(name)] or nil
end

-- ── P0: no SetWhoToUi call anywhere ─────────────────────────────────────────
do
  local f = io.open(root .. "/MightiePack/MightiePack.toc", "r")
  local toc = f and f:read("*a") or ""
  if f then f:close() end
  check(toc ~= "", "P0. read the TOC")
  local scanned, offenders = 0, {}
  for line in toc:gmatch("[^\r\n]+") do
    local rel = line:match("^(.-%.lua)%s*$")
    if rel ~= nil and rel:sub(1, 1) ~= "#" then
      local text = readAll(root .. "/MightiePack/" .. rel)
      if text ~= nil then
        scanned = scanned + 1
        if text:find("SetWhoToUi", 1, true) ~= nil then
          offenders[#offenders + 1] = rel
        end
      end
    end
  end
  check(scanned >= 90, "P0. scanned every TOC-listed MightiePack Lua file (got "
    .. tostring(scanned) .. ")")
  check(#offenders == 0, "P0. no MightiePack file mentions SetWhoToUi (offenders: "
    .. table.concat(offenders, ", ") .. ")")
  local whoText = readAll(root .. "/MightiePack/Modules/Whispers/Who.lua") or ""
  check(whoText ~= "", "P0. read Who.lua")
  check(whoText:find("SetWhoToUi", 1, true) == nil,
    "P0. Who.lua never calls/toggles SetWhoToUi")
  check(whoText:find("pcall(fl.SendWho, fl", 1, true) == nil,
    "P0. SendWho is never called with the table first")
end

-- ── P1: the chat-line parser ────────────────────────────────────────────────
do
  check(type(Who.ParseWhoLine) == "function", "P1. Who.ParseWhoLine exists")
  if type(Who.ParseWhoLine) == "function" then
    local parsed = Who.ParseWhoLine(
      "[Alice Smith]: Level 55 Undead Paladin <The Silver Hand> - Tirisfal Glades")
    check(type(parsed) == "table", "P1. parses the probe's who line")
    check(parsed ~= nil and parsed.name == "Alice Smith",
      "P1. two-word (First Surname) name parsed (got "
        .. tostring(parsed and parsed.name) .. ")")
    check(parsed ~= nil and parsed.level == 55,
      "P1. level parsed (got " .. tostring(parsed and parsed.level) .. ")")
    check(parsed ~= nil and parsed.raceName == "Undead" and parsed.className == "Paladin",
      "P1. race/class parsed (got " .. tostring(parsed and parsed.raceName) .. "/"
        .. tostring(parsed and parsed.className) .. ")")
    check(parsed ~= nil and parsed.guild == "The Silver Hand",
      "P1. guild parsed (got " .. tostring(parsed and parsed.guild) .. ")")
    check(parsed ~= nil and parsed.zone == "Tirisfal Glades",
      "P1. zone parsed (got " .. tostring(parsed and parsed.zone) .. ")")

    local guildless = Who.ParseWhoLine(
      "[Alice Smith]: Level 12 Night Elf Druid - Darkshore")
    check(type(guildless) == "table" and guildless.guild == nil,
      "P1. guildless line parses with no guild (got "
        .. tostring(guildless and guildless.guild) .. ")")
    check(guildless ~= nil and guildless.name == "Alice Smith"
      and guildless.raceName == "Night Elf" and guildless.className == "Druid"
      and guildless.zone == "Darkshore",
      "P1. guildless two-word-name line: name/race/class/zone (got "
        .. tostring(guildless and guildless.name) .. " / "
        .. tostring(guildless and guildless.raceName) .. " / "
        .. tostring(guildless and guildless.className) .. " / "
        .. tostring(guildless and guildless.zone) .. ")")

    check(Who.ParseWhoLine("You receive loot: Linen Cloth.") == nil,
      "P1. an unrelated system line is not a who line")
  end
end

-- ── P2: the filter swallows ONLY our pending result ─────────────────────────
do
  local rt, key, conv = fresh()
  check(Who.MaybeLookup(rt, key) == true, "P2. MaybeLookup sends a query")
  local addIdx, sendIdx
  for i, entry in ipairs(order) do
    if entry == "add:CHAT_MSG_SYSTEM" and addIdx == nil then addIdx = i end
    if entry:sub(1, 5) == "send:" and sendIdx == nil then sendIdx = i end
  end
  check(addIdx ~= nil, "P2. a CHAT_MSG_SYSTEM filter is registered on send (order: "
    .. table.concat(order, ", ") .. ")")
  check(sendIdx ~= nil and addIdx ~= nil and addIdx < sendIdx,
    "P2. the filter is registered BEFORE SendWho (order: "
      .. table.concat(order, ", ") .. ")")
  check(#filters == 1 and filters[1] and filters[1].event == "CHAT_MSG_SYSTEM",
    "P2. exactly one CHAT_MSG_SYSTEM filter is registered while pending (got "
      .. tostring(#filters) .. ")")
  check(rt.whoInFlight ~= nil and rt.whoInFlightBase == "Alice",
    "P2. the query is pending with base 'Alice' (got "
      .. tostring(rt.whoInFlightBase) .. ")")
  check(#setWhoToUiCalls == 0, "P2. no SetWhoToUi call on send (got "
    .. formatCalls(setWhoToUiCalls) .. ")")

  -- Unrelated system text passes through while our query is pending.
  local before = #chat
  check(deliver("You are now AFK.") == false, "P2. an unrelated system line is not suppressed")
  check(#chat == before + 1, "P2. the unrelated line reaches chat")

  -- Another player's who line (the player ran /who) is not our answer.
  before = #chat
  check(deliver("[Bob Jones]: Level 10 Human Mage - Stormwind") == false,
    "P2. another player's who line is not suppressed while our query is pending")
  check(deliver("1 player total") == false,
    "P2. the total line of someone else's /who is not suppressed")
  check(#chat == before + 2, "P2. both of the other /who's lines reach chat")
  check(rt.whoInFlight ~= nil and #filters == 1,
    "P2. the other /who neither answers nor clears our pending query")

  -- Our own answer line: parsed into the answer path and suppressed.
  before = #chat
  check(deliver("[Alice Smith]: Level 55 Undead Paladin <The Silver Hand> - Tirisfal Glades") == true,
    "P2. our pending who line is suppressed")
  check(#chat == before, "P2. our who line does not reach chat")
  local entry = cacheEntryFor(rt, "Alice")
  check(type(entry) == "table", "P2. the chat-line result fills the cache for the asked name")
  check(type(entry) == "table" and entry.level == 55,
    "P2. cache level from the chat line (got " .. tostring(entry and entry.level) .. ")")
  check(type(entry) == "table" and entry.raceName == "Undead" and entry.className == "Paladin",
    "P2. cache race/class from the chat line (got " .. tostring(entry and entry.raceName)
      .. "/" .. tostring(entry and entry.className) .. ")")
  check(type(entry) == "table" and entry.guild == "The Silver Hand" and entry.zone == "Tirisfal Glades",
    "P2. cache guild/zone from the chat line (got " .. tostring(entry and entry.guild)
      .. " / " .. tostring(entry and entry.zone) .. ")")
  local line = Who.CachedLine(rt, conv)
  check(type(line) == "table" and line.level == 55 and line.raceName == "Undead"
    and line.className == "Paladin",
    "P2. CachedLine exposes level/race/class from the chat-line answer")
  local presence = rt.presence and rt.presence[key]
  check(type(presence) == "table" and presence.online == true,
    "P2. presence moves online from the chat-line answer")
  check(Who.PresenceText(rt, conv) == "Online",
    "P2. PresenceText reads Online (got " .. tostring(Who.PresenceText(rt, conv)) .. ")")
  check(#pkg.printed == 0, "P2. nothing is printed by the addon")
  check(#setWhoToUiCalls == 0, "P2. no SetWhoToUi call on answer (got "
    .. formatCalls(setWhoToUiCalls) .. ")")

  -- The total line closes the query (still suppressed). The filter stays
  -- registered for the rest of this answer's frame (the zero-answer drain in
  -- HandleChatSystemLine) and the next frame tick drops it.
  before = #chat
  check(deliver("1 player total") == true,
    "P2. our result's '1 player total' line is suppressed")
  check(#chat == before, "P2. the total line does not reach chat")
  check(rt.whoInFlight == nil,
    "P2. the total line clears the pending query")
  check(rt.whoChatFilterFn ~= nil and #filters == 1,
    "P2/DRAIN. the filter stays registered through the answer's frame (got "
      .. tostring(#filters) .. ")")
  Who.Tick(rt) -- next frame
  check(rt.whoChatFilterFn == nil and #filters == 0,
    "P2. the next frame tick removes the filter when the result completes (got "
      .. tostring(#filters) .. ")")
  check(removeCount >= 1, "P2. ChatFrame_RemoveMessageEventFilter was called")

  -- P4: the player's own /who afterwards still prints (no pending query).
  before = #chat
  check(deliver("[Alice Smith]: Level 55 Undead Paladin <The Silver Hand> - Tirisfal Glades") == false,
    "P4. the player's own /who line is not suppressed with no query pending")
  check(deliver("1 player total") == false,
    "P4. the player's own total line is not suppressed with no query pending")
  check(#chat == before + 2, "P4. the player's own /who prints in full")
end

-- ── P3: synchronous client emission during SendWho ──────────────────────────
do
  local rt, key, conv = fresh()
  state.who = { {
    fullName = "Alice Smith", level = 55, race = "Undead", class = "Paladin",
    guild = "The Silver Hand", zone = "Tirisfal Glades",
  } }
  check(Who.MaybeLookup(rt, key) == true, "P3. MaybeLookup sends a query")
  check(#chat == 0, "P3. nothing reaches chat — the client's who line + total are swallowed (got "
    .. tostring(chat[1]) .. ")")
  check(#pkg.printed == 0, "P3. nothing is printed by the addon")
  check(rt.whoInFlight == nil, "P3. the query is no longer pending")
  check(rt.whoChatFilterFn ~= nil and #filters == 1,
    "P3/DRAIN. the filter stays registered through the answer's frame")
  Who.Tick(rt) -- next frame: the drain ends and the filter is dropped
  check(#filters == 0 and rt.whoChatFilterFn == nil,
    "P3. the filter is removed once the answer completes (next frame tick)")
  check(#setWhoToUiCalls == 0, "P3. no SetWhoToUi call on send or answer (got "
    .. formatCalls(setWhoToUiCalls) .. ")")
  local entry = cacheEntryFor(rt, "Alice")
  check(type(entry) == "table" and entry.level == 55 and entry.raceName == "Undead"
    and entry.className == "Paladin" and entry.guild == "The Silver Hand"
    and entry.zone == "Tirisfal Glades",
    "P3. the quiet answer fills level/race/class/guild/zone")
  local presence = rt.presence and rt.presence[key]
  check(type(presence) == "table" and presence.online == true,
    "P3. the quiet answer moves presence online")
  check(Who.PresenceText(rt, conv) == "Online", "P3. PresenceText reads Online")
end

-- ── P5: the timeout removes the filter ──────────────────────────────────────
do
  local rt, key = fresh()
  check(Who.MaybeLookup(rt, key) == true, "P5. MaybeLookup sends a query")
  check(#filters == 1 and filters[1].event == "CHAT_MSG_SYSTEM",
    "P5. the filter is registered while the query is pending (got "
      .. tostring(#filters) .. ")")
  check(rt.whoInFlight ~= nil and type(rt.whoInFlightAt) == "number",
    "P5. the query is in flight")
  rt.now = function() return 1000000 + Who.WINDOW_SECONDS + 1 end
  check(Who.Tick(rt) == true, "P5. the query expires after WINDOW_SECONDS")
  check(#filters == 0 and rt.whoChatFilterFn == nil,
    "P5. the timeout removes the filter (got " .. tostring(#filters) .. " left)")
  check(removeCount >= 1, "P5. ChatFrame_RemoveMessageEventFilter was called on timeout")
  check(rt.whoInFlight == nil and rt.whoInFlightBase == nil,
    "P5. the timeout forgets the pending query")
  check(rt.whoAsked["alice"] == nil, "P5. the forgotten name may be asked again")
end

-- ── P6: SendWho failed — no filter left behind ──────────────────────────────
do
  local rt, key = fresh()
  state.sendWhoResult = false
  check(Who.MaybeLookup(rt, key) == false, "P6. a refused SendWho reports false")
  check(#filters == 0 and rt.whoChatFilterFn == nil,
    "P6. no filter is left registered when SendWho did not go out (got "
      .. tostring(#filters) .. ")")
  check(rt.whoInFlight == nil, "P6. the query is not left in flight")
  state.sendWhoResult = nil
end

-- ── P7: WHO_LIST_UPDATE reads race/class first, fallbacks second ────────────
do
  local rt, key, conv = fresh()
  check(Who.MaybeLookup(rt, key) == true, "P7. MaybeLookup sends a query")
  state.who = { { fullName = "Alice", level = 60, race = "Orc", class = "Shaman",
    guild = "Thrall's Might", zone = "Orgrimmar" } }
  state.whoCount = 1
  Who.HandleEvent(rt, "WHO_LIST_UPDATE")
  local line = Who.CachedLine(rt, conv)
  check(type(line) == "table" and line.level == 60 and line.raceName == "Orc"
    and line.className == "Shaman",
    "P7. strict race/class rows fill level/race/class (got "
      .. tostring(line and line.raceName) .. "/" .. tostring(line and line.className) .. ")")
  local entry = cacheEntryFor(rt, "Alice")
  check(type(entry) == "table" and entry.guild == "Thrall's Might" and entry.zone == "Orgrimmar",
    "P7. WHO_LIST_UPDATE also fills guild/zone (got " .. tostring(entry and entry.guild)
      .. " / " .. tostring(entry and entry.zone) .. ")")
  check(#filters == 1 and rt.whoChatFilterFn ~= nil and rt.whoInFlight ~= nil,
    "P7/N1. WHO_LIST_UPDATE keeps the pending query and its chat filter "
      .. "(the chat result line may still arrive)")
  check(Who.PresenceText(rt, conv) == "Online",
    "P7. WHO_LIST_UPDATE resolves presence online from GetWhoInfo rows")

  -- race/class win when a row carries BOTH spellings (raw client table, not
  -- the normalized strict mock).
  local savedFriendList = _G.C_FriendList
  local sentQuery = nil
  local rawClient = {
    SendWho = function(query) sentQuery = query; return true end,
    GetNumWhoResults = function() return 1 end,
    GetWhoInfo = function() return {
      fullName = "Alice", level = 60, race = "Tauren", class = "Hunter",
      raceStr = "Human", classStr = "Mage",
    } end,
  }
  _G.C_FriendList = rawClient
  local rt2, _, conv2 = fresh()
  _G.C_FriendList = rawClient
  check(Who.MaybeLookup(rt2, "wow::WOW::alice") == true, "P7b. query sent to the raw client")
  check(sentQuery == 'n-"Alice"', "P7b. SendWho got the name query (got "
    .. tostring(sentQuery) .. ")")
  Who.HandleEvent(rt2, "WHO_LIST_UPDATE")
  local line2 = Who.CachedLine(rt2, conv2)
  check(type(line2) == "table" and line2.raceName == "Tauren" and line2.className == "Hunter",
    "P7. race/class take precedence over raceStr/classStr (got "
      .. tostring(line2 and line2.raceName) .. "/" .. tostring(line2 and line2.className) .. ")")

  -- the fallback still answers when a client only carries raceStr/classStr
  local fallbackClient = {
    SendWho = function() return true end,
    GetNumWhoResults = function() return 1 end,
    GetWhoInfo = function() return {
      fullName = "Alice", level = 60, raceStr = "Human", classStr = "Mage",
    } end,
  }
  local rt3, _, conv3 = fresh()
  _G.C_FriendList = fallbackClient
  check(Who.MaybeLookup(rt3, "wow::WOW::alice") == true, "P7c. query sent to the fallback client")
  Who.HandleEvent(rt3, "WHO_LIST_UPDATE")
  local line3 = Who.CachedLine(rt3, conv3)
  check(type(line3) == "table" and line3.raceName == "Human" and line3.className == "Mage",
    "P7. raceStr/classStr still answer as the fallback (got "
      .. tostring(line3 and line3.raceName) .. "/" .. tostring(line3 and line3.className) .. ")")
  _G.C_FriendList = savedFriendList
end

-- ── S1 (N1): WHO_LIST_UPDATE before the chat line ───────────────────────────
-- The client may fire WHO_LIST_UPDATE first. The pending query and its
-- CHAT_MSG_SYSTEM filter must survive until the chat result line + total
-- arrive, or the who line prints to chat.
do
  local rt, key = fresh()
  check(Who.MaybeLookup(rt, key) == true, "S1. MaybeLookup sends a query")
  state.who = { {
    fullName = "Alice Smith", level = 55, race = "Undead", class = "Paladin",
    guild = "The Silver Hand", zone = "Tirisfal Glades",
  } }
  state.whoCount = 1
  Who.HandleEvent(rt, "WHO_LIST_UPDATE")
  check(rt.whoInFlight ~= nil and #filters == 1 and rt.whoChatFilterFn ~= nil,
    "S1/N1. WHO_LIST_UPDATE first: the pending query and filter survive")
  local before = #chat
  check(deliver("[Alice Smith]: Level 55 Undead Paladin <The Silver Hand> - Tirisfal Glades") == true,
    "S1/N1. the who line is still suppressed after WHO_LIST_UPDATE")
  check(deliver("1 player total") == true,
    "S1/N1. the total line is still suppressed after WHO_LIST_UPDATE")
  check(#chat == before, "S1/N1. neither answer line reaches chat")
  check(rt.whoInFlight == nil, "S1/N1. the query closes cleanly on the total line")
  Who.Tick(rt) -- next frame: the drained filter is dropped
  check(#filters == 0 and rt.whoChatFilterFn == nil,
    "S1/N1. the filtered answer leaves no filter behind after the frame tick")
end

-- ── S2 (N2): zero-result / offline chat answers ─────────────────────────────
do
  local rt, key = fresh()
  check(Who.MaybeLookup(rt, key) == true, "S2. MaybeLookup sends a query")
  check(deliver("No players found") == true,
    "S2/N2. a 'No players found' answer is suppressed while pending")
  check(rt.whoInFlight == nil,
    "S2/N2. the zero-result line closes the query")
  Who.Tick(rt) -- next frame: the drained filter is dropped
  check(#filters == 0 and rt.whoChatFilterFn == nil,
    "S2/N2. the zero-result answer drops its filter after the frame tick")
  local presence = rt.presence and rt.presence[key]
  check(type(presence) == "table" and presence.online == false,
    "S2/N2. the zero-result answer resolves the contact offline")

  local rt2, key2 = fresh()
  check(Who.MaybeLookup(rt2, key2) == true, "S2. second query sent")
  check(deliver("0 players total") == true,
    "S2/N2. a '0 players total' answer is suppressed while pending")
  check(rt2.whoInFlight == nil,
    "S2/N2. the zero-total line closes the query")
  Who.Tick(rt2)
  check(#filters == 0, "S2/N2. the zero-total line drops its filter after the frame tick")

  local rt3, key3 = fresh()
  check(Who.MaybeLookup(rt3, key3) == true, "S2. third query sent")
  check(deliver("Alice is offline") == true,
    "S2/N2. an '<name> is offline' answer is suppressed while pending")
  check(rt3.whoInFlight == nil,
    "S2/N2. the offline line closes the query")
  Who.Tick(rt3)
  check(#filters == 0, "S2/N2. the offline line drops its filter after the frame tick")

  -- With nothing pending the player's own empty /who prints untouched.
  local rt4 = fresh()
  check(rt4.whoInFlight == nil, "S2. precondition: no query pending")
  local before = #chat
  check(deliver("No players found") == false, "S2. no pending query: 'No players found' prints")
  check(deliver("0 players total") == false, "S2. no pending query: '0 players total' prints")
  check(#chat == before + 2, "S2. both lines reach chat with no query pending")
end

-- ── S3 (N3): a parsed full-name key must not mis-attribute presence ─────────
do
  local rt, key = fresh()
  local smithKey = "wow::WOW::alice-smith"
  local smith = Store.NewRecord.New(smithKey, {
    channel = "WOW", displayName = "Alice Smith", contactDisplayName = "Alice Smith",
  })
  smith.messages = {}
  rt.store.conversations[smithKey] = smith
  check(Who.MaybeLookup(rt, key) == true, "S3. MaybeLookup sends a query for Alice")
  -- The full-name key is still in whoAsked from an earlier ask.
  rt.whoAsked[Who.NameKey("Alice Smith")] = 1000000
  check(deliver("[Alice Smith]: Level 55 Undead Paladin <The Silver Hand> - Tirisfal Glades") == true,
    "S3/N3. the who line is suppressed")
  local entry = cacheEntryFor(rt, "Alice")
  check(type(entry) == "table" and entry.level == 55,
    "S3/N3. the row is cached under the pending query's key, not the full-name key")
  check(type(rt.presence) == "table" and type(rt.presence[key]) == "table"
      and rt.presence[key].online == true,
    "S3/N3. presence resolves for the pending contact")
  check(rt.presence[smithKey] == nil,
    "S3/N3. the full-name contact's presence is not touched")
end

-- ── S4 (N5): a guild containing " - " ───────────────────────────────────────
do
  local parsed = Who.ParseWhoLine(
    "[Bob Jones]: Level 30 Human Warrior <House - of - Wolves> - Elwynn Forest")
  check(type(parsed) == "table" and parsed.guild == "House - of - Wolves",
    "S4/N5. guild with ' - ' parses whole (got "
      .. tostring(parsed and parsed.guild) .. ")")
  check(parsed ~= nil and parsed.zone == "Elwynn Forest",
    "S4/N5. the zone is the text after the LAST ' - ' (got "
      .. tostring(parsed and parsed.zone) .. ")")
  check(parsed ~= nil and parsed.raceName == "Human" and parsed.className == "Warrior",
    "S4/N5. race/class parse cleanly with a dashed guild")
end

-- ── S5 (N4): the timeout ticks without the Whispers window ──────────────────
do
  local rt, key = fresh()
  check(Who.MaybeLookup(rt, key) == true, "S5. MaybeLookup sends a query")
  check(#filters == 1, "S5. the filter is registered while pending")
  -- The quiet harness installs no CreateFrame; give Who.CreateEventFrame a
  -- minimal script-recording frame so the pin drives the real code path.
  local savedCreateFrame = _G.CreateFrame
  _G.CreateFrame = function()
    local frame = { scripts = {}, registered = {} }
    function frame:RegisterEvent(event) self.registered[event] = true end
    function frame:SetScript(name, fn) self.scripts[name] = fn end
    function frame:GetScript(name) return self.scripts[name] end
    return frame
  end
  local frame = Who.CreateEventFrame(rt)
  _G.CreateFrame = savedCreateFrame
  check(type(frame) == "table" and type(frame.GetScript) == "function",
    "S5. Who.CreateEventFrame builds the module's own frame")
  local onUpdate = type(frame) == "table" and frame:GetScript("OnUpdate") or nil
  check(type(onUpdate) == "function",
    "S5/N4. the module's own frame has an OnUpdate tick")
  if type(onUpdate) == "function" then
    rt.now = function() return 1000000 + Who.WINDOW_SECONDS + 1 end
    onUpdate(frame, 0.1)
    check(rt.whoInFlight == nil and #filters == 0 and rt.whoChatFilterFn == nil,
      "S5/N4. the timeout clears the pending query and filter via the module frame alone")
  end
end

-- ── S6 (LIVE N2): the zero-result answer arrives as more than one line ──────
-- Jeremy's in-game check at 94636c2 (Dec 30): clicking an OFFLINE character
-- contact printed "0 players total" into chat. The client sends the
-- WHO_LIST_UPDATE with zero rows first and then the zero answer in chat; a
-- zero answer can reach the filter as more than one line ("No players found"
-- then "0 players total"). At 94636c2 the first consumed line closed the
-- query and DROPPED THE FILTER, so the trailing total line printed. The
-- answer's frame keeps its filter (the drain) and the next tick drops it.
do
  local rt, key = fresh()
  check(Who.MaybeLookup(rt, key) == true, "S6. MaybeLookup sends a query")
  state.who = {}
  state.whoCount = 0
  Who.HandleEvent(rt, "WHO_LIST_UPDATE")
  check(rt.whoInFlight ~= nil and #filters == 1 and rt.whoChatFilterFn ~= nil,
    "S6/N1. the zero-result WHO_LIST_UPDATE keeps the pending query and its filter")
  local before = #chat
  check(deliver("No players found") == true,
    "S6. the first zero-answer line is suppressed while pending")
  check(deliver("0 players total") == true,
    "S6/LIVE. the trailing '0 players total' line of the same answer is suppressed too")
  check(#chat == before, "S6/LIVE. neither zero-answer line reaches chat (got "
    .. tostring(chat[#chat]) .. ")")
  check(rt.whoInFlight == nil, "S6/LIVE. the query closed on its answer")
  check(rt.whoChatFilterFn ~= nil and #filters == 1,
    "S6/LIVE. the filter is still registered for the rest of the answer's frame")
  local presence = rt.presence and rt.presence[key]
  check(type(presence) == "table" and presence.online == false,
    "S6/LIVE. presence resolves offline")
  -- Next frame: the drain is over, the filter is gone, and the player's own
  -- empty /who prints untouched (no over-suppression).
  Who.Tick(rt)
  check(rt.whoChatFilterFn == nil and #filters == 0,
    "S6/LIVE. the next frame tick drops the drained filter")
  before = #chat
  check(deliver("0 players total") == false,
    "S6. next frame: the player's own zero-total is NOT suppressed")
  check(#chat == before + 1, "S6. the player's own zero-total line reaches chat")
end

-- ── S7 (LIVE N2): the same zero-total line delivered twice in one frame ────
-- A repeat delivery of the answer message (another chat frame, a repeated
-- line) must be swallowed too: at 94636c2 the first delivery closed the query
-- and removed the filter, so the repeat printed.
do
  local rt, key = fresh()
  check(Who.MaybeLookup(rt, key) == true, "S7. MaybeLookup sends a query")
  state.whoCount = 0
  Who.HandleEvent(rt, "WHO_LIST_UPDATE")
  check(deliver("0 players total") == true, "S7. the zero-total answer is suppressed")
  local before = #chat
  check(deliver("0 players total") == true,
    "S7/LIVE. a repeat of the same zero-total line in the same frame is suppressed")
  check(#chat == before, "S7/LIVE. the repeat does not reach chat (got "
    .. tostring(chat[#chat]) .. ")")
  check(rt.whoInFlight == nil, "S7. the query stays closed")
  Who.Tick(rt)
  check(#filters == 0 and rt.whoChatFilterFn == nil,
    "S7. one frame later the filter is gone")
  check(deliver("0 players total") == false,
    "S7. one frame later the player's own zero-total prints")
end

-- ── S8 (N2, card's stated order): WHO_LIST_UPDATE(0) then the total line ────
-- The single-line zero answer in both orders: already suppressed at 94636c2
-- (N1 keeps the pending state while the filter is registered); kept as the
-- regression pin for the order the fix card named.
do
  local rt, key = fresh()
  check(Who.MaybeLookup(rt, key) == true, "S8. MaybeLookup sends a query")
  state.who = {}
  state.whoCount = 0
  Who.HandleEvent(rt, "WHO_LIST_UPDATE")
  local before = #chat
  check(deliver("0 players total") == true,
    "S8/N2. WHO_LIST_UPDATE(0) first: the zero-total line is suppressed")
  check(#chat == before, "S8/N2. nothing reaches chat")
  check(rt.whoInFlight == nil, "S8/N2. the query closed on its answer")
  local presence = rt.presence and rt.presence[key]
  check(type(presence) == "table" and presence.online == false,
    "S8/N2. presence resolves offline")
  Who.Tick(rt)
  check(#filters == 0 and rt.whoChatFilterFn == nil,
    "S8/N2. no filter is left after the frame tick")

  local rt2, key2 = fresh()
  check(Who.MaybeLookup(rt2, key2) == true, "S8. second query sent")
  before = #chat
  check(deliver("0 players total") == true,
    "S8/N2. chat line first: the zero-total line is suppressed")
  check(#chat == before, "S8/N2. nothing reaches chat (chat-first order)")
  state.who = {}
  state.whoCount = 0
  Who.HandleEvent(rt2, "WHO_LIST_UPDATE")
  local presence2 = rt2.presence and rt2.presence[key2]
  check(rt2.whoInFlight == nil and type(presence2) == "table" and presence2.online == false,
    "S8/N2. chat line first: the later WHO_LIST_UPDATE leaves it closed and offline")
end

-- ── S9 (LIVE round 3): the client delivers RAW GlobalStrings text ──────────
-- Measured live by MPWhoProbe (Dec 30 2026, client 1.60.1 build 71619): the
-- CHAT_MSG_SYSTEM arg1 of a total line is the RAW grammar form
-- "0 |4player:players; total", NOT the rendered "0 players total" — the
-- |4singular:plural; token resolves only when the chat frame draws the
-- line. Rounds 1-2 matched the rendered form and could never match live;
-- Who.lua now normalises the raw form before matching. These pins drive
-- the RAW strings and FAIL at e606ad53.
-- Round 4 (Hark's HOLD of round 3): the RESULT line is raw too — measured
-- live by the same probe (Dec 30 2026): "|Hplayer:Alice Smith|h[Alice
-- Smith]|h: Level 55 Undead Paladin <The Silver Hand> - Felwood", a
-- hyperlink string. Round 3's positive pin fed the RENDERED result line —
-- the same blind spot, other branch. The positive pins below now deliver
-- the measured hyperlink form and FAIL at e92e29fc.
do
  -- Zero answer, live order: WHO_LIST_UPDATE(0) first, then the raw total.
  local rt, key = fresh()
  check(Who.MaybeLookup(rt, key) == true, "S9. MaybeLookup sends a query")
  state.who = {}
  state.whoCount = 0
  Who.HandleEvent(rt, "WHO_LIST_UPDATE")
  local before = #chat
  check(deliver("0 |4player:players; total") == true,
    "S9/RAW. the raw zero-total line is suppressed while pending")
  check(#chat == before, "S9/RAW. the raw zero-total line does not reach chat")
  check(rt.whoInFlight == nil, "S9/RAW. the raw zero-total line closes the query")
  local presence = rt.presence and rt.presence[key]
  check(type(presence) == "table" and presence.online == false,
    "S9/RAW. presence resolves offline on the raw zero answer")
  Who.Tick(rt)
  check(#filters == 0 and rt.whoChatFilterFn == nil,
    "S9/RAW. no filter is left after the frame tick")

  -- Positive answer in raw form: result line + raw total both suppressed.
  local rt2, key2 = fresh()
  check(Who.MaybeLookup(rt2, key2) == true, "S9. second query sent")
  state.who = { {
    fullName = "Alice Smith", level = 55, race = "Undead", class = "Paladin",
    guild = "The Silver Hand", zone = "Tirisfal Glades",
  } }
  state.whoCount = 1
  Who.HandleEvent(rt2, "WHO_LIST_UPDATE")
  before = #chat
  check(deliver("|Hplayer:Alice Smith|h[Alice Smith]|h: Level 55 Undead Paladin <The Silver Hand> - Tirisfal Glades") == true,
    "S9/RAW. the raw hyperlink result line is suppressed (positive raw flow)")
  check(deliver("1 |4player:players; total") == true,
    "S9/RAW. the raw positive total line is suppressed after our result line")
  check(#chat == before, "S9/RAW. neither positive-answer line reaches chat")
  check(rt2.whoInFlight == nil, "S9/RAW. the raw positive total closes the query")
  Who.Tick(rt2)
  check(#filters == 0 and rt2.whoChatFilterFn == nil,
    "S9/RAW. the positive raw answer leaves no filter behind")

  -- Guildless raw result line (no <Guild> part, same hyperlink form).
  local rt5, key5 = fresh()
  check(Who.MaybeLookup(rt5, key5) == true, "S9. fifth query sent")
  state.who = { {
    fullName = "Alice Smith", level = 55, race = "Undead", class = "Paladin",
    zone = "Tirisfal Glades",
  } }
  state.whoCount = 1
  Who.HandleEvent(rt5, "WHO_LIST_UPDATE")
  before = #chat
  check(deliver("|Hplayer:Alice Smith|h[Alice Smith]|h: Level 55 Undead Paladin - Tirisfal Glades") == true,
    "S9/RAW. the guildless raw result line is suppressed")
  check(deliver("1 |4player:players; total") == true,
    "S9/RAW. the raw total after the guildless result is suppressed")
  check(#chat == before, "S9/RAW. neither guildless-answer line reaches chat")
  check(rt5.whoInFlight == nil, "S9/RAW. the guildless raw answer closes the query")
  Who.Tick(rt5)
  check(#filters == 0 and rt5.whoChatFilterFn == nil,
    "S9/RAW. the guildless positive raw answer leaves no filter behind")

  -- Drain: a repeat of the raw zero line inside the answer's frame is eaten.
  local rt3, key3 = fresh()
  check(Who.MaybeLookup(rt3, key3) == true, "S9. third query sent")
  state.who = {}
  state.whoCount = 0
  Who.HandleEvent(rt3, "WHO_LIST_UPDATE")
  check(deliver("0 |4player:players; total") == true,
    "S9/RAW. first raw zero-total suppressed (drain setup)")
  before = #chat
  check(deliver("0 |4player:players; total") == true,
    "S9/RAW. the trailing raw zero-total line is suppressed by the drain")
  check(#chat == before, "S9/RAW. the trailing raw line does not reach chat")
  Who.Tick(rt3)
  check(#filters == 0 and rt3.whoChatFilterFn == nil,
    "S9/RAW. the drain drops its filter on the next tick")

  -- Nothing pending: the player's own raw lines print untouched.
  local rt4 = fresh()
  check(rt4.whoInFlight == nil, "S9. precondition: no query pending")
  before = #chat
  check(deliver("|Hplayer:Alice Smith|h[Alice Smith]|h: Level 55 Undead Paladin <The Silver Hand> - Tirisfal Glades") == false,
    "S9/RAW. no pending query: the raw result line prints")
  check(deliver("0 |4player:players; total") == false,
    "S9/RAW. no pending query: the raw zero-total prints")
  check(deliver("1 |4player:players; total") == false,
    "S9/RAW. no pending query: the raw positive total prints")
  check(#chat == before + 3, "S9/RAW. all three raw lines reach chat with no query pending")
end

-- ── P8: strictmocks answer race/class and emit the probe-format line ────────
do
  local rt, key = fresh()
  _G.DEFAULT_CHAT_FRAME = chatFrame

  -- GetWhoInfo: race/class only; the legacy raceStr/classStr never come back.
  state.who = { { fullName = "Zed Zedson", level = 20, race = "Tauren", class = "Hunter",
    raceStr = "Human", classStr = "Mage" } }
  local row = h.fl.GetWhoInfo(1)
  check(type(row) == "table" and row.race == "Tauren" and row.class == "Hunter",
    "P8. strict GetWhoInfo answers race/class (got " .. tostring(row and row.race)
      .. "/" .. tostring(row and row.class) .. ")")
  check(type(row) == "table" and row.raceStr == nil and row.classStr == nil,
    "P8. strict GetWhoInfo carries no raceStr/classStr (got "
      .. tostring(row and row.raceStr) .. "/" .. tostring(row and row.classStr) .. ")")
  local legacy = _G.GetWhoInfo(1)
  check(type(legacy) == "table" and legacy.race == "Tauren" and legacy.class == "Hunter"
    and legacy.raceStr == nil,
    "P8. strict global GetWhoInfo answers race/class too")

  -- SendWho emits the client's chat lines when a chat surface is wired.
  local emitted = {}
  state.who = { { fullName = "Zed Zedson", level = 20, race = "Tauren", class = "Hunter",
    guild = "Guild", zone = "Mulgore" } }
  state.deliverSystem = function(line) emitted[#emitted + 1] = line end
  h.fl.SendWho('n-"Zed"')
  check(emitted[1] == "|Hplayer:Zed Zedson|h[Zed Zedson]|h: Level 20 Tauren Hunter <Guild> - Mulgore",
    "P8. SendWho emits the 1.60.1 raw guilded line (got " .. tostring(emitted[1]) .. ")")
  check(emitted[2] == "1 |4player:players; total",
    "P8. SendWho emits the '1 |4player:players; total' raw line (got " .. tostring(emitted[2]) .. ")")

  emitted = {}
  state.who = {
    { fullName = "Ann Lee", level = 1, race = "Orc", class = "Warrior", zone = "Durotar" },
    { fullName = "Cid Dee", level = 2, race = "Undead", class = "Mage", zone = "Tirisfal Glades" },
  }
  h.fl.SendWho('n-"Ann"')
  check(emitted[1] == "|Hplayer:Ann Lee|h[Ann Lee]|h: Level 1 Orc Warrior - Durotar",
    "P8. SendWho emits a raw guildless line (got " .. tostring(emitted[1]) .. ")")
  check(emitted[2] == "|Hplayer:Cid Dee|h[Cid Dee]|h: Level 2 Undead Mage - Tirisfal Glades",
    "P8. SendWho emits the second raw result line (got " .. tostring(emitted[2]) .. ")")
  check(emitted[3] == "2 |4player:players; total",
    "P8. SendWho emits the '2 |4player:players; total' raw line (got " .. tostring(emitted[3]) .. ")")
  state.deliverSystem = deliver
  state.who = {}
end

-- ── B4-54: no false "offline" while filterRegistered == true ────────────────
do
  local rt, key = fresh()
  local conv = rt.store.conversations[key]
  check(Who.MaybeLookup(rt, key) == true, "B4-54. MaybeLookup starts a query")
  check(type(rt.whoChatFilterFn) == "function", "B4-54. chat filter is registered")
  -- WHO_LIST_UPDATE fires empty BEFORE the chat result line arrives.
  state.who = {}
  state.whoCount = 0
  Who.HandleEvent(rt, "WHO_LIST_UPDATE")
  check(rt.presence[key] == nil,
    "B4-54. empty WHO_LIST_UPDATE with filter registered does not record false offline")
  check(rt.whoInFlight ~= nil, "B4-54. query stays in flight awaiting chat line")
  -- Positive pendingFound STILL observes online immediately.
  state.who = { { fullName = conv.displayName, level = 30, race = "Human", class = "Mage", zone = "Elwynn" } }
  state.whoCount = 1
  Who.HandleEvent(rt, "WHO_LIST_UPDATE")
  check(rt.presence[key] ~= nil and rt.presence[key].online == true,
    "B4-54. positive pendingFound still observes online while filter is registered")
  state.who = {}
  state.whoCount = nil
end

-- ── B4-55: rollback whoAsked and whoLastSentAt when sendWhoQuery fails ──────
do
  local rt, key = fresh()
  local nameKey = Who.NameKey(rt.store.conversations[key].displayName)
  rt.whoAsked = { [nameKey] = 100, ["other"] = 999999 }
  rt.whoLastSentAt = 200
  rt.whoChatDrained = true
  local savedSendWho = h.fl.SendWho
  h.fl.SendWho = function() return false end
  local okSend = Who.MaybeLookup(rt, key)
  h.fl.SendWho = savedSendWho
  check(okSend == false, "B4-55. MaybeLookup returns false when SendWho fails")
  check(rt.whoAsked[nameKey] == 100,
    "B4-55. whoAsked[nameKey] rolls back on SendWho failure (got " .. tostring(rt.whoAsked[nameKey]) .. ")")
  check(rt.whoAsked["other"] == 999999,
    "H-18. unrelated whoAsked entries survive SendWho failure rollback")
  check(rt.whoChatDrained == true,
    "H-18. whoChatDrained rolls back on SendWho failure")
  check(rt.whoLastSentAt == 200,
    "B4-55. whoLastSentAt rolls back on SendWho failure (got " .. tostring(rt.whoLastSentAt) .. ")")
  check(rt.whoInFlight == nil, "B4-55. whoInFlight cleared on SendWho failure")
end

-- ── B14-05: rollback restores pruned/wiped whoAsked and whoChatDrained past MAX_ASKED ──
do
  -- Case 1: prune path (MAX_ASKED entries including stale ones).
  local rt, key = fresh()
  local now = 1000000
  rt.now = function() return now end
  local asked = {}
  local staleCount = 0
  for i = 1, Who.MAX_ASKED do
    local k = "peer" .. tostring(i)
    if i <= 10 then
      asked[k] = now - Who.STALE_SECONDS - 10 - i
      staleCount = staleCount + 1
    else
      asked[k] = now - 10
    end
  end
  rt.whoAsked = asked
  rt.whoLastSentAt = now - Who.MIN_GAP_SECONDS - 5
  rt.whoChatDrained = true
  local savedSendWho = h.fl.SendWho
  h.fl.SendWho = function() return false end
  local okSend = Who.MaybeLookup(rt, key)
  h.fl.SendWho = savedSendWho
  check(okSend == false, "B14-05. prune path: MaybeLookup returns false when SendWho fails")
  local nameKey = Who.NameKey(rt.store.conversations[key].displayName)
  local restoredCount, restoredStale = 0, 0
  for k, v in pairs(rt.whoAsked) do
    restoredCount = restoredCount + 1
    if v < now - Who.STALE_SECONDS then
      restoredStale = restoredStale + 1
    end
  end
  check(restoredCount == Who.MAX_ASKED,
    "B14-05. prune path: all MAX_ASKED whoAsked entries restored (got " .. tostring(restoredCount) .. ")")
  check(restoredStale == staleCount,
    "B14-05. prune path: pruned stale whoAsked entries restored (got " .. tostring(restoredStale) .. ")")
  check(rt.whoAsked[nameKey] == nil,
    "B14-05. prune path: failed lookup key is not left in whoAsked")
  check(rt.whoChatDrained == true,
    "B14-05. prune path: whoChatDrained restored on SendWho failure")

  -- Case 2: wipe-all backstop path (MAX_ASKED fresh entries).
  local rt2, key2 = fresh()
  rt2.now = function() return now end
  local freshAsked = {}
  for i = 1, Who.MAX_ASKED do
    freshAsked["fresh" .. tostring(i)] = now - 10
  end
  rt2.whoAsked = freshAsked
  rt2.whoLastSentAt = now - Who.MIN_GAP_SECONDS - 5
  rt2.whoChatDrained = true
  local savedSendWho2 = h.fl.SendWho
  h.fl.SendWho = function() return false end
  local okSend2 = Who.MaybeLookup(rt2, key2)
  h.fl.SendWho = savedSendWho2
  check(okSend2 == false, "B14-05. wipe path: MaybeLookup returns false when SendWho fails")
  local wipeRestored = 0
  for _ in pairs(rt2.whoAsked) do
    wipeRestored = wipeRestored + 1
  end
  check(wipeRestored == Who.MAX_ASKED,
    "B14-05. wipe path: all MAX_ASKED fresh whoAsked entries restored (got " .. tostring(wipeRestored) .. ")")
  check(rt2.whoAsked[Who.NameKey(rt2.store.conversations[key2].displayName)] == nil,
    "B14-05. wipe path: failed lookup key is not left in whoAsked")
  check(rt2.whoChatDrained == true,
    "B14-05. wipe path: whoChatDrained restored on SendWho failure")
end

-- ── B4-63: dynamic OnUpdate + ChatFrameUtil via securecall ──────────────────
do
  local rt, key = fresh()
  local savedCreateFrame = _G.CreateFrame
  _G.CreateFrame = function()
    local frame = { scripts = {}, registered = {} }
    function frame:RegisterEvent(event) self.registered[event] = true end
    function frame:SetScript(name, fn) self.scripts[name] = fn end
    function frame:GetScript(name) return self.scripts[name] end
    return frame
  end
  local frame = Who.CreateEventFrame(rt)
  _G.CreateFrame = savedCreateFrame
  check(frame:GetScript("OnUpdate") == nil,
    "B4-63. CreateEventFrame leaves OnUpdate nil when idle")

  check(Who.MaybeLookup(rt, key) == true, "B4-63. MaybeLookup arms query")
  check(type(frame:GetScript("OnUpdate")) == "function",
    "B4-63. MaybeLookup installs OnUpdate while query is in flight")
  rt.now = function() return 1000000 + Who.WINDOW_SECONDS + 1 end
  Who.Tick(rt)
  check(frame:GetScript("OnUpdate") == nil,
    "B4-63. Who.Tick clears OnUpdate once idle")

  -- Prefer ChatFrameUtil over legacy ChatFrame_* and invoke via securecall.
  local savedUtil = _G.ChatFrameUtil
  local savedSecure = _G.securecall
  local utilAdd, utilRemove, legacyCalled, secureUsed = 0, 0, 0, 0
  _G.securecall = function(fn, ...)
    secureUsed = secureUsed + 1
    return fn(...)
  end
  _G.ChatFrameUtil = {
    AddMessageEventFilter = function() utilAdd = utilAdd + 1 end,
    RemoveMessageEventFilter = function() utilRemove = utilRemove + 1 end,
  }
  local savedLegacyAdd = _G.ChatFrame_AddMessageEventFilter
  local savedLegacyRemove = _G.ChatFrame_RemoveMessageEventFilter
  _G.ChatFrame_AddMessageEventFilter = function() legacyCalled = legacyCalled + 1 end
  _G.ChatFrame_RemoveMessageEventFilter = function() legacyCalled = legacyCalled + 1 end
  rt.whoInFlight = "zed"
  check(Who.AddChatFilter(rt) == true, "B4-63. AddChatFilter succeeds via ChatFrameUtil")
  check(Who.RemoveChatFilter(rt) == true, "B4-63. RemoveChatFilter succeeds via ChatFrameUtil")
  check(utilAdd == 1 and utilRemove == 1 and legacyCalled == 0,
    "B4-63. ChatFrameUtil is preferred over legacy ChatFrame_* globals")
  check(secureUsed == 2, "B4-63. both Add and Remove went through securecall (got " .. secureUsed .. ")")
  _G.ChatFrameUtil = savedUtil
  _G.securecall = savedSecure
  _G.ChatFrame_AddMessageEventFilter = savedLegacyAdd
  _G.ChatFrame_RemoveMessageEventFilter = savedLegacyRemove
end

h.restore()
if failed == 0 then
  print("whispers_who_quiet_spec: ok (" .. checks .. " checks)")
else
  print("whispers_who_quiet_spec: " .. failed .. " FAIL / " .. checks)
  os.exit(1)
end
