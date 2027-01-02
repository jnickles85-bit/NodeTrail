-- MightiePack / Modules / Whispers / Who.lua
--
-- The cached /who lookup and the contact presence it feeds (WhisperMessenger
-- parity Card 2, Bundle A-2, Dec 28 2026).
--
-- What lives here:
--   * the quiet `/who` lookup behind the Settings toggle "Look up players with
--     /who" (settings.whoLookups; a missing saved key counts as ON — the
--     original's own default);
--   * the session-only cache the thread header's second line reads (level,
--     race, class) with its TTL;
--   * the presence state the header reads (`Online`, or
--     `Offline – last online <duration>`), fed by cached /who answers and the
--     client's own friend events;
--   * "Notify when online": one quiet chat line on an offline -> online
--     transition for a contact with conversation.notifyOnline ticked.
--
-- ── Cache discipline (the original's rules, restated) ───────────────────────
-- /who is rate-limited by the server: a /who sent too soon after another is
-- dropped silently. So:
--   * STALE_SECONDS = 600 — one TTL for both halves: a cached line older than
--     600 s is stale and never shown (a field the cache cannot answer shows
--     nothing — never a guess), and a name asked inside the last 600 s is not
--     asked again;
--   * MIN_GAP_SECONDS = 5 — at most one /who every 5 s across ALL contacts;
--   * WINDOW_SECONDS = 5 — one query in flight at a time; a query that gets no
--     answer inside 5 s expires and its name is forgotten (it was never
--     really asked), so a later click may try again. Presence stays unknown —
--     no answer never marks anyone offline;
--   * blocked (no /who at all) while the client is in combat lockdown
--     (InCombatLockdown / rt.isChatLocked), while chat messaging is locked
--     down (C_ChatInfo.InChatMessagingLockdown), or while the addon whisper
--     channel is restricted (rt.isRestricted);
--   * toggle off => no lookups at all (MaybeLookup answers false before any
--     client call).
--
-- ── Presence sources ─────────────────────────────────────────────────────────
--   * the client's friend events: FRIENDLIST_UPDATE (character friends, read
--     through C_FriendList.GetFriendInfo(name).connected) and
--     BN_FRIEND_ACCOUNT_ONLINE / BN_FRIEND_ACCOUNT_OFFLINE (a Battle.net
--     account id, matched against conversation.bnetAccountID);
--   * a /who answer for a name we asked about — read through
--     C_FriendList.GetNumWhoResults / GetWhoInfo on WHO_LIST_UPDATE, or parsed
--     from the client's chat line while our query is pending (M-02): the name
--     in the answer is online; a name query that ANSWERS without the name is
--     offline. A query that never answers leaves presence unknown.
-- "Notify when online" listens to both — the same transition rule the original
-- uses (OnlineWatch): session-only, the first observation of a contact only
-- records its state, and only an observed offline -> online change announces.
--
-- Events ride this file's OWN frame ("MightiePackWhispersWho"), never the
-- chat ingest frame: a presence event must never touch the whisper ingest
-- failsafe. Unknown events are tolerated through Ingest.RegisterEvent.

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Identity = W.Identity
local Store = W.Store

local Who = {}
W.Who = Who

-- ── Constants ────────────────────────────────────────────────────────────────
Who.STALE_SECONDS = 600
Who.MIN_GAP_SECONDS = 5
Who.WINDOW_SECONDS = 5
Who.EVENTS = {
  "WHO_LIST_UPDATE",
  "FRIENDLIST_UPDATE",
  "BN_FRIEND_ACCOUNT_ONLINE",
  "BN_FRIEND_ACCOUNT_OFFLINE",
}
Who.MAX_ASKED = 256
Who.ONLINE_TEXT = "Online"
Who.OFFLINE_TEXT = "Offline"

-- ── Client reads (fail closed: no API => nil, never an error) ────────────────
local function withoutSecret(value)
  local issecretvalue = rawget(_G, "issecretvalue")
  if type(issecretvalue) == "function" then
    local ok, secret = pcall(issecretvalue, value)
    if not ok or secret then
      return nil
    end
  end
  return value
end

-- The client delivers who answer lines in their RAW GlobalStrings form, not
-- the rendered text: the total line arrives as "0 |4player:players; total"
-- (the |4singular:plural; grammar token resolves only when the chat frame
-- draws the line) and lines may carry |c........ colour codes / |r resets.
-- Every matcher below (ParseWhoLine, the total / no-results / offline
-- lines) is written against the rendered form, so normalise BEFORE
-- matching: rewrite each |4 token to its plural word and strip the colour
-- codes. (Measured live by MPWhoProbe, Dec 30 2026, client 1.60.1 build
-- 71619: raw CHAT_MSG_SYSTEM arg1 = "0 |4player:players; total",
-- secret=false — rounds 1-2 matched the rendered form and could never
-- match the live line. Round 4, Hark's catch, measured the same way: the
-- RESULT line is raw too — "|Hplayer:Alice Smith|h[Alice Smith]|h:
-- Level 55 ..." — a hyperlink string the rendered-form parser could
-- never match, so strip |H...|h links FIRST, before the other rewrites.)
local function normaliseWhoText(value)
  local clean = withoutSecret(value)
  if type(clean) ~= "string" then
    return nil
  end
  clean = string.gsub(clean, "|H[^|]*|h(.-)|h", "%1")
  clean = string.gsub(clean, "|4[^:;|]+:([^:;|]+);", "%1")
  clean = string.gsub(clean, "|c%x%x%x%x%x%x%x%x", "")
  clean = string.gsub(clean, "|r", "")
  return clean
end

local function friendList()
  local fl = rawget(_G, "C_FriendList")
  if type(fl) == "table" then
    return fl
  end
  return nil
end

local function battleNet()
  local bn = rawget(_G, "C_BattleNet")
  if type(bn) == "table" then
    return bn
  end
  return nil
end

local function nowOf(rt)
  if type(rt) == "table" and type(rt.now) == "function" then
    return tonumber(rt.now()) or 0
  end
  return 0
end

local function prepare(rt)
  if type(rt.whoCache) ~= "table" then rt.whoCache = {} end
  if type(rt.whoAsked) ~= "table" then rt.whoAsked = {} end
  if type(rt.presence) ~= "table" then rt.presence = {} end
  if type(rt.onlineWatch) ~= "table" then rt.onlineWatch = {} end
  return rt
end

-- ── The toggle ───────────────────────────────────────────────────────────────
-- The Settings checkbox "Look up players with /who" writes settings.whoLookups
-- through W.SetUserSetting. A missing saved key means ON (the original's
-- default); only an explicit false turns lookups off.
function Who.IsEnabled(rt)
  local settings = type(rt) == "table" and type(rt.accountState) == "table"
    and rt.accountState.settings or nil
  if type(settings) ~= "table" then
    settings = W.ActiveSettings and W.ActiveSettings(rt) or nil
  end
  if type(settings) ~= "table" then
    return true
  end
  return settings.whoLookups ~= false
end

-- ── Name keys ────────────────────────────────────────────────────────────────
function Who.NameKey(name)
  if type(name) ~= "string" or name == "" then
    return nil
  end
  local clean = withoutSecret(name)
  if type(clean) ~= "string" or clean == "" then
    return nil
  end
  if Identity == nil or type(Identity.NormalizeName) ~= "function" then
    return nil
  end
  local ok, key = pcall(Identity.NormalizeName, clean)
  if ok and type(key) == "string" and key ~= "" then
    return key
  end
  return nil
end

local function conversationName(conversation)
  if type(conversation) ~= "table" then
    return nil
  end
  local name = conversation.displayName or conversation.contactDisplayName
  if type(name) ~= "string" or name == "" then
    return nil
  end
  return name
end

-- ── Blocked (never guess) ────────────────────────────────────────────────────
function Who.IsBlocked(rt)
  if type(rt) == "table" and type(rt.isChatLocked) == "function" then
    local ok, locked = pcall(rt.isChatLocked)
    if not ok or locked then
      return true
    end
  end
  local lockdown = rawget(_G, "InCombatLockdown")
  if type(lockdown) == "function" then
    local ok, combat = pcall(lockdown)
    if not ok or combat then
      return true
    end
  end
  local chatInfo = rawget(_G, "C_ChatInfo")
  if type(chatInfo) == "table" and type(chatInfo.InChatMessagingLockdown) == "function" then
    local ok, locked = pcall(chatInfo.InChatMessagingLockdown)
    if ok and locked then
      return true
    end
  end
  if type(rt) == "table" and type(rt.isRestricted) == "function" then
    local ok, restricted = pcall(rt.isRestricted)
    if ok and restricted then
      return true
    end
  end
  return false
end

-- ── The cache ────────────────────────────────────────────────────────────────
-- Fresh means answered within STALE_SECONDS of `now`. A stale entry answers
-- nothing (all fields nil) — never a guessed value.
function Who.CacheEntry(rt, name, now)
  if type(rt) ~= "table" or type(rt.whoCache) ~= "table" then
    return nil
  end
  local key = Who.NameKey(name)
  if key == nil then
    return nil
  end
  local entry = rt.whoCache[key]
  if type(entry) ~= "table" then
    return nil
  end
  now = tonumber(now) or nowOf(rt)
  if type(entry.gotAt) ~= "number" or now - entry.gotAt > Who.STALE_SECONDS then
    return nil
  end
  return entry
end

-- The fresh cached line for a conversation, or nil: { level = number|nil,
-- raceName = string|nil, className = string|nil }. Only what the cache holds —
-- unknown stays unknown.
function Who.CachedLine(rt, conversation, now)
  if type(conversation) ~= "table" then
    return nil
  end
  local entry = Who.CacheEntry(rt, conversationName(conversation), now)
  if entry == nil then
    return nil
  end
  local line = {}
  if type(entry.level) == "number" and entry.level > 0 then
    line.level = math.floor(entry.level)
  end
  if type(entry.raceName) == "string" and entry.raceName ~= "" then
    line.raceName = entry.raceName
  end
  if type(entry.className) == "string" and entry.className ~= "" then
    line.className = entry.className
  end
  if type(entry.zone) == "string" and entry.zone ~= "" then
    line.zone = entry.zone
  end
  if line.level == nil and line.raceName == nil and line.className == nil and line.zone == nil then
    return nil
  end
  return line
end

-- The level's own colour, as the original does it: the quest-log difficulty
-- colour. Falls back to the warm secondary grey when the client cannot answer.
function Who.LevelColor(level)
  local getColor = rawget(_G, "GetQuestDifficultyColor")
  if type(getColor) == "function" and type(level) == "number" then
    local ok, c = pcall(getColor, level)
    if ok and type(c) == "table" and type(c.r) == "number" and type(c.g) == "number"
      and type(c.b) == "number" then
      return c.r, c.g, c.b
    end
  end
  return nil
end

-- ── Asking ───────────────────────────────────────────────────────────────────
-- M-02 (reworked Dec 29 2026 from Jeremy's 1.60.1 probes): a quiet /who.
--   * NEVER toggle the client's who-to-UI switch (the 1.60.1 setter opens
--     the Looking For Group panel; every thread click would pop it).
--   * With the Who frame hidden the client answers in chat:
--       [Alice Smith]: Level 55 Undead Paladin <Guild> - Tirisfal Glades
--       1 player total
--     (guildless: [Alice Smith]: Level 55 Undead Paladin - Zone; names
--     are First Surname — UnitName("player") is "Alice", the who line
--     carries the full "Alice Smith").
--   * So while OUR query is pending, a CHAT_MSG_SYSTEM message filter parses
--     that answer line into the same answer path WHO_LIST_UPDATE uses
--     (presence, level, race, class, guild, zone) and returns true to
--     suppress the line and its "N player(s) total" line. The filter is
--     removed on the result or the timeout, and never suppresses anything
--     when no query of ours is pending or the line is not our query's (the
--     player's own /who prints to chat untouched).

local function trimText(value)
  if type(value) ~= "string" then
    return nil
  end
  local trimmed = string.match(value, "^%s*(.-)%s*$")
  if trimmed == nil or trimmed == "" then
    return nil
  end
  return trimmed
end

local function cleanText(value)
  return trimText(withoutSecret(value))
end

-- ChatFrame filter API (nil-guarded: the harness may lack it).
-- Prefer ChatFrameUtil over legacy ChatFrame_* globals and invoke via
-- securecall (matching Filters.lua).
local function secureCallBlizzard(fn, ...)
  local securecall = rawget(_G, "securecall")
  if type(securecall) == "function" then
    return securecall(fn, ...)
  end
  return fn(...)
end

local function chatFilterApi(kind)
  local method = kind .. "MessageEventFilter"
  local util = rawget(_G, "ChatFrameUtil")
  if type(util) == "table" and type(util[method]) == "function" then
    return util[method]
  end
  local fn = rawget(_G, "ChatFrame_" .. method)
  if type(fn) == "function" then
    return fn
  end
  return nil
end

local function setOnUpdate(rt, active)
  local frame = type(rt) == "table" and rt.whoFrame or nil
  if type(frame) ~= "table" or type(frame.SetScript) ~= "function" then
    return
  end
  if active then
    if rt.whoOnUpdateActive == true then
      return
    end
    rt.whoOnUpdateActive = true
    pcall(frame.SetScript, frame, "OnUpdate", function()
      pcall(Who.Tick, rt)
    end)
  else
    if rt.whoOnUpdateActive ~= true then
      return
    end
    rt.whoOnUpdateActive = nil
    pcall(frame.SetScript, frame, "OnUpdate", nil)
  end
end

-- Register the pending query's CHAT_MSG_SYSTEM filter. Returns whether a
-- filter is registered for the query.
function Who.AddChatFilter(rt)
  if type(rt) ~= "table" or rt.whoInFlight == nil then
    return false
  end
  if type(rt.whoChatFilterFn) == "function" then
    setOnUpdate(rt, true)
    return true
  end
  local add = chatFilterApi("Add")
  if add == nil then
    return false
  end
  local fn = function(_, event, ...)
    if event ~= "CHAT_MSG_SYSTEM" then
      return false
    end
    return Who.HandleChatSystemLine(rt, ...)
  end
  local ok = pcall(secureCallBlizzard, add, "CHAT_MSG_SYSTEM", fn)
  if not ok then
    return false
  end
  rt.whoChatFilterFn = fn
  setOnUpdate(rt, true)
  return true
end

-- Remove the pending query's filter (idempotent, nil-guarded API).
function Who.RemoveChatFilter(rt)
  if type(rt) ~= "table" or type(rt.whoChatFilterFn) ~= "function" then
    return false
  end
  local fn = rt.whoChatFilterFn
  rt.whoChatFilterFn = nil
  local remove = chatFilterApi("Remove")
  if remove == nil then
    return false
  end
  pcall(secureCallBlizzard, remove, "CHAT_MSG_SYSTEM", fn)
  return true
end

-- Two-word races in the who line ("Night Elf", "Blood Elf"); a two-word class
-- ("Death Knight") is naturally the remainder after the race.
local TWO_WORD_RACES = {
  ["night elf"] = true,
  ["blood elf"] = true,
}

local function splitRaceClass(text)
  local cleaned = trimText(text)
  if cleaned == nil then
    return nil, nil
  end
  local first, second = string.match(string.lower(cleaned), "^(%S+)%s+(%S+)")
  if first ~= nil and second ~= nil and TWO_WORD_RACES[first .. " " .. second] then
    local r1, r2, class = string.match(cleaned, "^(%S+)%s+(%S+)%s+(.+)$")
    if r1 ~= nil and class ~= nil then
      return r1 .. " " .. r2, trimText(class)
    end
  end
  local race, class = string.match(cleaned, "^(%S+)%s+(.+)$")
  if race == nil then
    return nil, nil
  end
  return race, trimText(class)
end

-- Parse the client's chat-line /who answer:
--   "[Name]: Level 55 Undead Paladin <Guild> - Zone"   (guild optional)
-- Returns { name, level, raceName, className, guild, zone } or nil.
function Who.ParseWhoLine(text)
  local clean = normaliseWhoText(text)
  if type(clean) ~= "string" then
    return nil
  end
  local name, levelText, rest = string.match(clean, "^%[(.-)%]:%s*Level%s+(%d+)%s+(.+)$")
  if name == nil then
    return nil
  end
  name = trimText(name)
  if name == nil then
    return nil
  end
  local body = rest
  local zone = nil
  -- N5: split the guild/zone boundary at the LAST " - ", not the first — a
  -- guild name may itself contain " - " ("<House - of - Wolves> - Zone"),
  -- and a lazy split would truncate the guild and swallow the zone.
  local head, tail = string.match(rest, "^(.*)%s+%-%s+(.+)$")
  if head ~= nil then
    body = head
    zone = trimText(tail)
  end
  local guild = nil
  local raceClass = body
  local racePart, guildText = string.match(body, "^(.*)%s+<(.+)>%s*$")
  if racePart ~= nil then
    raceClass = racePart
    guild = trimText(guildText)
  end
  local raceName, className = splitRaceClass(raceClass)
  local level = tonumber(levelText)
  if level == nil then
    return nil
  end
  return {
    name = name,
    level = level,
    raceName = raceName,
    className = className,
    guild = guild,
    zone = zone,
  }
end

-- "1 player total" / "3 players total" / "N player(s) total".
local function isWhoTotalLine(text)
  if type(text) ~= "string" then
    return false
  end
  return string.match(text, "^%d+%s+player%s+total") ~= nil
    or string.match(text, "^%d+%s+players%s+total") ~= nil
    or string.match(text, "^%d+%s+player%(s%)%s+total") ~= nil
end

-- The shared answer-row cache write (WHO_LIST_UPDATE rows and parsed chat
-- lines): fills the cache entry for a name we asked about.
local function cacheWhoAnswer(rt, key, fields, now)
  if key == nil or type(rt.whoAsked) ~= "table" or rt.whoAsked[key] == nil then
    return false
  end
  local level = tonumber(withoutSecret(fields.level))
  rt.whoCache[key] = {
    askedAt = tonumber(rt.whoAsked[key]) or now,
    gotAt = now,
    level = (level ~= nil and level > 0) and math.floor(level) or nil,
    raceName = cleanText(fields.raceName),
    className = cleanText(fields.className),
    guild = cleanText(fields.guild),
    zone = cleanText(fields.zone),
    onlineAt = now,
  }
  return true
end

local function firstWord(name)
  if type(name) ~= "string" then
    return nil
  end
  local word = string.match(name, "^([^%s]+)")
  if word == nil then
    return nil
  end
  return string.lower(word)
end

-- Does a parsed who line belong to OUR pending query? The query is
-- n-"<base>" (the contact's short name); the answer carries the full name
-- (First + Surname), so match the full-name key or the first word.
local function parsedNameMatchesPending(rt, parsedName)
  local pendingKey = rt.whoInFlight
  local parsedKey = Who.NameKey(parsedName)
  if pendingKey ~= nil and parsedKey ~= nil and parsedKey == pendingKey then
    return true
  end
  local pendingBase = rt.whoInFlightBase
  if type(pendingBase) ~= "string" or pendingBase == "" then
    return false
  end
  local word = firstWord(parsedName)
  return word ~= nil and word == string.lower(pendingBase)
end

-- N2: zero-result / offline answer lines to a pending query. The client
-- answers a /who with nobody matching with a "0 player(s) total" line and/or
-- a "No players found"-style line, and an offline target with an
-- "<name> is offline"-style line. These only ever suppress while a query of
-- ours is pending (HandleChatSystemLine's first guard) — the player's own
-- empty /who prints untouched.
local function isWhoZeroTotalLine(text)
  if type(text) ~= "string" then
    return false
  end
  return string.match(text, "^0%s+player%s+total") ~= nil
    or string.match(text, "^0%s+players%s+total") ~= nil
    or string.match(text, "^0%s+player%(s%)%s+total") ~= nil
end

local function isWhoNoResultsLine(text)
  if type(text) ~= "string" then
    return false
  end
  return string.match(text, "^No player found") ~= nil
    or string.match(text, "^No players found") ~= nil
    or string.match(text, "^No player match") ~= nil
    or string.match(text, "^No players match") ~= nil
    or string.match(text, "^No matches") ~= nil
    or string.match(text, "^No player named") ~= nil
end

local function isWhoOfflineLine(rt, text)
  if type(text) ~= "string" then
    return false
  end
  local name = string.match(text, "^([^%s][^:]*):?%s+is offline%s*$")
  if name == nil then
    return false
  end
  return parsedNameMatchesPending(rt, trimText(name))
end

local function scheduleWhoRefresh(rt, changed)
  if changed and type(rt) == "table" and type(rt.scheduleRefresh) == "function" then
    pcall(rt.scheduleRefresh, "who")
  end
end

-- The answer is complete (its "N player(s) total" line arrived): resolve
-- presence for the pending contact (online when their row was seen, offline
-- when the answer named someone else), clear the query. The CHAT_MSG_SYSTEM
-- filter stays registered until the next frame tick (Who.Tick): the answer
-- may still deliver a trailing line in this frame and the filter is the only
-- thing that can swallow it (the drain in HandleChatSystemLine).
local function finishChatQuery(rt)
  local pendingKey = rt.whoInFlight
  local found = type(rt.whoFound) == "table" and rt.whoFound or {}
  rt.whoInFlight = nil
  rt.whoInFlightAt = nil
  rt.whoInFlightBase = nil
  rt.whoResultSeen = nil
  rt.whoFound = nil
  if pendingKey == nil or found[pendingKey] == true or type(rt.store) ~= "table" then
    return false
  end
  local changed = false
  Store.ForEachConversation(rt.store, function(key, conversation)
    if type(conversation) == "table" and (conversation.channel or "WOW") == "WOW"
      and Who.NameKey(conversationName(conversation)) == pendingKey then
      local moved = Who.Observe(rt, key, conversation, false)
      if moved then changed = true end
    end
  end)
  return changed
end

-- One chat answer line finished OUR query: close it (presence resolves; the
-- filter is kept for the rest of this frame and dropped by the next tick)
-- and mark the answer drained so trailing zero-answer lines are swallowed.
local function completeChatAnswer(rt)
  local changed = finishChatQuery(rt)
  rt.whoChatDrained = true
  setOnUpdate(rt, true)
  scheduleWhoRefresh(rt, changed)
  return true
end

-- The CHAT_MSG_SYSTEM filter body. Returns true to suppress the line, false
-- to let it through. Only OUR pending query's answer is suppressed:
--   * no query in flight                 -> false (the player's own /who prints);
--   * a who line for another name        -> false (not our answer);
--   * our who line                       -> true (parsed into the answer path);
--   * "N player(s) total" after our line -> true (answer done: presence
--                                           resolves, filter dropped next tick).
--   * a trailing zero-answer line of the answer this frame just closed -> true
--     (the drain below — LIVE N2: the client can deliver a zero-result answer
--     as more than one line / more than one dispatch, and consuming the first
--     line closes the query and drops the filter before the rest arrives).
function Who.HandleChatSystemLine(rt, text)
  if type(rt) ~= "table" then
    return false
  end
  if rt.whoInFlight == nil then
    -- The post-answer drain: the query closed in THIS frame on one of its own
    -- chat answer lines; the rest of that same reply (a second zero line, a
    -- repeat, another chat frame's dispatch of the same message) must not
    -- print. Only zero-answer lines are matched and only until the next tick
    -- — a who line, or a positive total, with nothing pending is the player's
    -- own /who and prints.
    if rt.whoChatDrained == true then
      local trailing = normaliseWhoText(text)
      if type(trailing) == "string"
        and (isWhoNoResultsLine(trailing) or isWhoZeroTotalLine(trailing)) then
        return true
      end
    end
    return false
  end
  local line = normaliseWhoText(text)
  if type(line) ~= "string" then
    return false
  end
  local parsed = Who.ParseWhoLine(line)
  if parsed ~= nil then
    if not parsedNameMatchesPending(rt, parsed.name) then
      return false
    end
    prepare(rt)
    local now = nowOf(rt)
    local pendingKey = rt.whoInFlight
    -- N3: attribute the row ONLY to the pending query. The parsed full name
    -- ("Alice Smith") can key-collide with another contact's stored full
    -- name, and whoAsked still holds recently asked names — keying by the
    -- parsed name could write presence into the wrong contact (or mark the
    -- pending one offline at finish). The pending key is the one identity
    -- this query asked for, so it is the only safe attribution.
    local targetKey = pendingKey
    local wrote = cacheWhoAnswer(rt, targetKey, parsed, now)
    if type(rt.whoFound) ~= "table" then
      rt.whoFound = {}
    end
    if targetKey ~= nil then
      rt.whoFound[targetKey] = true
    end
    rt.whoResultSeen = true
    local changed = wrote
    if type(rt.store) == "table" then
      Store.ForEachConversation(rt.store, function(key, conversation)
        if type(conversation) == "table" and (conversation.channel or "WOW") == "WOW"
          and Who.NameKey(conversationName(conversation)) == pendingKey then
          local moved = Who.Observe(rt, key, conversation, true)
          if moved then changed = true end
        end
      end)
    end
    scheduleWhoRefresh(rt, changed)
    return true
  end
  if isWhoNoResultsLine(line) or isWhoZeroTotalLine(line) then
    -- N2: the answer names nobody — a zero-result / offline reply to OUR
    -- pending query. Suppress our line and close the query as answered
    -- without the target (presence resolves offline via finishChatQuery);
    -- never leave the pending state or the filter behind. The answer may
    -- still deliver another zero line in this frame: completeChatAnswer sets
    -- the drain so it is swallowed too.
    return completeChatAnswer(rt)
  end
  if isWhoOfflineLine(rt, line) then
    return completeChatAnswer(rt)
  end
  if isWhoTotalLine(line) then
    if rt.whoResultSeen ~= true then
      -- No line of ours was seen: this total belongs to someone else's /who
      -- (the player's own) — let it through.
      return false
    end
    return completeChatAnswer(rt)
  end
  return false
end

-- The /who query string for one character: a name filter. C_FriendList.SendWho
-- is the client's send surface (the original sends the same string).
local function sendWhoQuery(rt, name)
  local fl = friendList()
  if fl == nil or type(fl.SendWho) ~= "function" then
    return false
  end
  local short = name
  if Identity ~= nil and type(Identity.ShortName) == "function" then
    local ok, value = pcall(Identity.ShortName, name)
    if ok and type(value) == "string" and value ~= "" then
      short = value
    end
  end
  local base = string.match(short, "^([^%-]+)") or short
  if base == nil or base == "" then
    return false
  end
  -- B-01: SendWho(query) — never the table as argument #1.
  -- M-02: quiet the answer with a CHAT_MSG_SYSTEM filter (never the client's
  -- who-to-UI switch — on 1.60.1 its setter opens the Looking For Group panel).
  if type(rt) == "table" and rt.whoInFlight ~= nil then
    rt.whoInFlightBase = base
    rt.whoResultSeen = nil
    rt.whoFound = nil
    Who.AddChatFilter(rt)
  end
  local ok, result = pcall(fl.SendWho, 'n-"' .. base .. '"')
  if not ok or result == false then
    if type(rt) == "table" then
      rt.whoInFlightBase = nil
      rt.whoResultSeen = nil
      rt.whoFound = nil
      Who.RemoveChatFilter(rt)
    end
    return false
  end
  return true
end
Who.SendWhoQuery = sendWhoQuery

local function askedKeyCount(rt)
  local n = 0
  for _ in pairs(rt.whoAsked) do
    n = n + 1
  end
  return n
end

local function rememberAsked(rt, nameKey, now)
  if type(rt.whoAsked[nameKey]) == "number" then
    rt.whoAsked[nameKey] = now
    return
  end
  if askedKeyCount(rt) >= Who.MAX_ASKED then
    -- Drop entries outside the STALE window first; wipe-all backstop.
    local stale = {}
    for key, at in pairs(rt.whoAsked) do
      if type(at) ~= "number" or now - at >= Who.STALE_SECONDS then
        stale[#stale + 1] = key
      end
    end
    for _, key in ipairs(stale) do
      rt.whoAsked[key] = nil
    end
    if askedKeyCount(rt) >= Who.MAX_ASKED then
      rt.whoAsked = {}
    end
  end
  rt.whoAsked[nameKey] = now
end

-- One lookup for the conversation when the contact is due: a character (channel
-- WOW) with a name, lookup enabled, not blocked, no query in flight, at least
-- MIN_GAP_SECONDS since the last one, and the name not asked / cached inside
-- STALE_SECONDS. Returns true only when a query actually went out.
function Who.MaybeLookup(rt, key)
  if type(rt) ~= "table" or key == nil or type(rt.store) ~= "table" then
    return false
  end
  if not Who.IsEnabled(rt) then
    return false
  end
  prepare(rt)
  local conversation = Store.Find(rt.store, key)
  if type(conversation) ~= "table" or (conversation.channel or "WOW") ~= "WOW" then
    return false
  end
  local name = conversationName(conversation)
  local nameKey = Who.NameKey(name)
  if nameKey == nil then
    return false
  end
  local now = nowOf(rt)
  local askedAt = rt.whoAsked[nameKey]
  if type(askedAt) == "number" and now - askedAt < Who.STALE_SECONDS then
    return false
  end
  local entry = rt.whoCache[nameKey]
  if type(entry) == "table" and type(entry.gotAt) == "number"
    and now - entry.gotAt < Who.STALE_SECONDS then
    return false
  end
  if rt.whoInFlight ~= nil then
    return false
  end
  if type(rt.whoLastSentAt) == "number" and now - rt.whoLastSentAt < Who.MIN_GAP_SECONDS then
    return false
  end
  if Who.IsBlocked(rt) then
    return false
  end
  local prevAsked = {}
  for k, v in pairs(rt.whoAsked) do
    prevAsked[k] = v
  end
  local prevLastSentAt = rt.whoLastSentAt
  local prevChatDrained = rt.whoChatDrained
  rememberAsked(rt, nameKey, now)
  rt.whoLastSentAt = now
  rt.whoChatDrained = nil
  rt.whoInFlight = nameKey
  rt.whoInFlightAt = now
  setOnUpdate(rt, true)
  local sent = sendWhoQuery(rt, name)
  if not sent then
    rt.whoAsked = prevAsked
    rt.whoLastSentAt = prevLastSentAt
    rt.whoChatDrained = prevChatDrained
    rt.whoInFlight = nil
    rt.whoInFlightAt = nil
    rt.whoInFlightBase = nil
    rt.whoResultSeen = nil
    rt.whoFound = nil
    Who.RemoveChatFilter(rt)
    setOnUpdate(rt, false)
    return false
  end
  return true
end

-- ── Presence ─────────────────────────────────────────────────────────────────
-- Duration text the header's offline line carries: now / 5m / 2h / 3d (the
-- rail's own relative vocabulary, so the two read the same).
function Who.AgeText(delta)
  delta = tonumber(delta) or 0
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

-- The newest time we have reason to believe this contact was online:
-- the session's own observation, the /who answer that saw them, our last
-- online stamp on the record, and the last whisper they sent. nil when no
-- source knows a time — the header then reads just "Offline".
function Who.LastOnlineAt(rt, conversation, now)
  if type(conversation) ~= "table" then
    return nil
  end
  local best = math.max(
    tonumber(conversation.lastSeenAt) or 0,
    tonumber(conversation.lastIncomingAt) or 0
  )
  local key = conversation.conversationKey
  local state = type(rt) == "table" and type(rt.presence) == "table" and key ~= nil
    and rt.presence[key] or nil
  if type(state) == "table" then
    best = math.max(best, tonumber(state.onlineAt) or 0, tonumber(state.lastOnlineAt) or 0)
  end
  local entry = Who.CacheEntry(rt, conversationName(conversation), now)
  if type(entry) == "table" then
    best = math.max(best, tonumber(entry.onlineAt) or 0)
  end
  if best <= 0 then
    return nil
  end
  local current = tonumber(now) or nowOf(rt)
  if best > current then
    best = current
  end
  return best
end

-- Tri-state online check for presence dots on sidebar avatars: true, false,
-- or nil when presence has not been observed yet.
function Who.IsOnline(rt, conversation)
  if type(rt) ~= "table" or type(conversation) ~= "table" then
    return nil
  end
  local key = conversation.conversationKey
  local state = type(rt.presence) == "table" and key ~= nil and rt.presence[key] or nil
  if type(state) ~= "table" or type(state.online) ~= "boolean" then
    return nil
  end
  return state.online
end

-- The header's presence text: "Online", "Offline – last online <duration>"
-- (when a time is known), "Offline" (when none is), or nil (unknown — never
-- guessed).
function Who.PresenceText(rt, conversation, now)
  if type(rt) ~= "table" or type(conversation) ~= "table" then
    return nil
  end
  local key = conversation.conversationKey
  local state = type(rt.presence) == "table" and key ~= nil and rt.presence[key] or nil
  if type(state) ~= "table" or type(state.online) ~= "boolean" then
    return nil
  end
  if state.online == true then
    return Who.ONLINE_TEXT
  end
  now = tonumber(now) or nowOf(rt)
  local last = Who.LastOnlineAt(rt, conversation, now)
  if last ~= nil then
    return Who.OFFLINE_TEXT .. " – last online " .. Who.AgeText(now - last)
  end
  return Who.OFFLINE_TEXT
end

-- Announce one contact coming online — a quiet chat line, the original's
-- "Notify when online" wording.
function Who.Announce(rt, key, conversation)
  local name = type(conversation) == "table" and conversation.nickname or nil
  if type(name) ~= "string" or name == "" then
    name = type(conversation) == "table"
      and (conversation.displayName or conversation.contactDisplayName or conversation.battleTag)
      or nil
  end
  if type(name) ~= "string" or name == "" then
    name = tostring(key or "?")
  end
  if type(pkg.Print) == "function" then
    pkg.Print(name .. " is now online.")
  end
  return name
end

-- Records one observation for a conversation. isOnline: true / false / nil
-- (unknown keeps the last known state). Returns (changed, announced): changed
-- is true when the stored presence moved; announced is true only on a real
-- offline -> online transition of a contact with notifyOnline ticked. The
-- first observation of a contact only records its state (session-only — a
-- /reload starts fresh), so history never announces.
function Who.Observe(rt, key, conversation, isOnline)
  if type(rt) ~= "table" or type(conversation) ~= "table" or key == nil then
    return false, false
  end
  if isOnline ~= true and isOnline ~= false then
    return false, false
  end
  prepare(rt)
  local now = nowOf(rt)
  local previous = rt.onlineWatch[key]
  rt.onlineWatch[key] = isOnline
  local state = rt.presence[key]
  if type(state) ~= "table" then
    state = {}
    rt.presence[key] = state
  end
  local changed = state.online ~= isOnline
  state.online = isOnline
  if isOnline == true then
    state.onlineAt = now
    state.lastOnlineAt = now
    conversation.lastSeenAt = now
  elseif type(state.onlineAt) == "number" then
    state.lastOnlineAt = state.onlineAt
  end
  local announced = false
  if previous == false and isOnline == true and conversation.notifyOnline == true then
    Who.Announce(rt, key, conversation)
    announced = true
  end
  return changed, announced
end

-- ── Friend-list reads ────────────────────────────────────────────────────────
-- true / false / nil (unknown) for a character on the friends list.
function Who.ReadCharacterOnline(rt, name)
  if type(name) ~= "string" or name == "" then
    return nil
  end
  local fl = friendList()
  if fl == nil or type(fl.GetFriendInfo) ~= "function" then
    return nil
  end
  local short = name
  if Identity ~= nil and type(Identity.ShortName) == "function" then
    local ok, value = pcall(Identity.ShortName, name)
    if ok and type(value) == "string" and value ~= "" then
      short = value
    end
  end
  local ok, info = pcall(fl.GetFriendInfo, short)
  if not ok or type(info) ~= "table" then
    -- B-01: C_FriendList.GetFriendInfo(name) — no table as argument #1.
    local okBase, base = pcall(fl.GetFriendInfo, string.match(short, "^([^%-]+)") or short)
    if not okBase or type(base) ~= "table" then
      return nil
    end
    info = base
  end
  local connected = withoutSecret(info.connected)
  if connected == true or connected == false then
    return connected
  end
  return nil
end

-- true / false / nil (unknown) for a Battle.net account's online state: the
-- account answers, or its game account does (the same rule the original's
-- BNetStatus.IsOnline uses).
function Who.ReadBattleNetOnline(rt, conversation)
  if type(conversation) ~= "table" then
    return nil
  end
  local id = tonumber(conversation.bnetAccountID)
  local bn = battleNet()
  if id == nil or bn == nil or type(bn.GetAccountInfoByID) ~= "function" then
    return nil
  end
  local ok, info = pcall(bn.GetAccountInfoByID, id)
  if not ok or type(info) ~= "table" then
    return nil
  end
  local gameInfo = type(info.gameAccountInfo) == "table" and info.gameAccountInfo or nil
  local accountOnline = withoutSecret(info.isOnline)
  local gameOnline = gameInfo ~= nil and withoutSecret(gameInfo.isOnline) or nil
  if accountOnline == true or gameOnline == true then
    return true
  end
  if accountOnline == false or gameOnline == false then
    return false
  end
  return nil
end

-- FRIENDLIST_UPDATE: every stored character conversation asks the friend list
-- once. A friend not on the list (the API answers nothing) leaves presence
-- unknown — never guessed offline.
function Who.HandleFriendListUpdate(rt)
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return false
  end
  local changed = false
  Store.ForEachConversation(rt.store, function(key, conversation)
    if type(conversation) == "table" and (conversation.channel or "WOW") == "WOW" then
      local online = Who.ReadCharacterOnline(rt, conversationName(conversation))
      if online ~= nil then
        local moved = Who.Observe(rt, key, conversation, online)
        if moved then
          changed = true
        end
      end
    end
  end)
  if changed then
    return true
  end
  return false
end

-- BN_FRIEND_ACCOUNT_ONLINE / _OFFLINE: arg1 is the Battle.net account id.
function Who.HandleBnetAccountEvent(rt, rawAccountID, isOnline)
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return false
  end
  local id = tonumber(withoutSecret(rawAccountID))
  if id == nil then
    return false
  end
  local changed = false
  Store.ForEachConversation(rt.store, function(key, conversation)
    if type(conversation) == "table" and conversation.channel == "BN"
      and tonumber(conversation.bnetAccountID) == id then
      local moved = Who.Observe(rt, key, conversation, isOnline == true)
      if moved then
        changed = true
      end
    end
  end)
  return changed
end

-- ── WHO_LIST_UPDATE: the answer ──────────────────────────────────────────────
-- Reads the answer rows once (C_FriendList.GetNumWhoResults / GetWhoInfo),
-- fills the cache for every name we asked about, and moves presence:
--   * the name we had in flight appears  -> online (and the cached line);
--   * the name we had in flight is absent -> offline (the query answered
--     without them);
--   * a query that never answers (see Tick) changes nothing.
-- The chat-line answer (HandleChatSystemLine) writes the same cache entry.
-- Returns true when something visibly changed (the caller repaints).
function Who.HandleWhoListUpdate(rt)
  if type(rt) ~= "table" then
    return false
  end
  prepare(rt)
  -- N1: WHO_LIST_UPDATE may fire BEFORE the chat result line. When the
  -- CHAT_MSG_SYSTEM filter is registered, it must not drop the pending
  -- query or the filter: the who line and its "N player(s) total" line
  -- still have to be consumed by the filter (or the timeout). This handler
  -- only feeds GetWhoInfo rows and resolves presence from them; the query
  -- closes on the chat total line, a zero-result / offline line, or
  -- Who.Tick. When no filter is registered (the chat-filter API is absent,
  -- so no chat line could ever be consumed), WHO_LIST_UPDATE is the only
  -- answer channel and the query closes here as before.
  local pendingKey = rt.whoInFlight
  local pendingBase = rt.whoInFlightBase
  local filterRegistered = type(rt.whoChatFilterFn) == "function"
  local fl = friendList()
  if fl == nil or type(fl.GetNumWhoResults) ~= "function" or type(fl.GetWhoInfo) ~= "function" then
    return false
  end
  local okCount, count = pcall(fl.GetNumWhoResults)
  if not okCount or type(count) ~= "number" or count < 0 or count > 500 then
    return false
  end
  local now = nowOf(rt)
  local found = {}
  for index = 1, math.floor(count) do
    local okInfo, info = pcall(fl.GetWhoInfo, index)
    if okInfo and type(info) == "table" then
      local fullName = withoutSecret(info.fullName or info.name)
      local key = Who.NameKey(fullName)
      if key ~= nil then
        found[key] = info
      end
    end
  end
  local changed = false
  for key, info in pairs(found) do
    if rt.whoAsked[key] ~= nil then
      -- M-02 probe (1.60.1): GetWhoInfo's fields are race / class (e.g.
      -- "Tauren" / "Hunter"); raceStr / classStr are nil there. Read
      -- race/class first, keep the other spelling only as a fallback.
      local raceName = withoutSecret(info.race)
      if type(raceName) ~= "string" or raceName == "" then
        raceName = withoutSecret(info.raceStr)
      end
      local className = withoutSecret(info.class)
      if type(className) ~= "string" or className == "" then
        className = withoutSecret(info.classStr)
      end
      if cacheWhoAnswer(rt, key, {
        level = info.level,
        raceName = raceName,
        className = className,
        guild = info.guild,
        zone = info.zone,
      }, now) then
        changed = true
      end
    end
  end
  if pendingKey ~= nil then
    -- The pending target answers under its short key ("alice") or its full
    -- name ("alice smith"); either spelling counts as found for the query.
    local pendingFound = found[pendingKey] ~= nil
    if not pendingFound and type(pendingBase) == "string" and pendingBase ~= "" then
      for key in pairs(found) do
        if firstWord(key) == string.lower(pendingBase) then
          pendingFound = true
          break
        end
      end
    end
    if pendingFound then
      if type(rt.whoFound) ~= "table" then rt.whoFound = {} end
      rt.whoFound[pendingKey] = true
    end
    if (pendingFound or not filterRegistered) and type(rt.store) == "table" then
      Store.ForEachConversation(rt.store, function(key, conversation)
        if type(conversation) == "table" and (conversation.channel or "WOW") == "WOW"
          and Who.NameKey(conversationName(conversation)) == pendingKey then
          local moved = Who.Observe(rt, key, conversation, pendingFound)
          if moved then
            changed = true
          end
        end
      end)
    end
    if not filterRegistered then
      -- No chat filter: the list update WAS the answer. Close the query
      -- (presence already resolved above); there is nothing to consume.
      rt.whoInFlight = nil
      rt.whoInFlightAt = nil
      rt.whoInFlightBase = nil
      rt.whoResultSeen = nil
      rt.whoFound = nil
      if rt.whoChatDrained ~= true then
        setOnUpdate(rt, false)
      end
    end
  end
  return changed
end

-- ── The window's OnUpdate tick ───────────────────────────────────────────────
-- A query that got no WHO_LIST_UPDATE inside WINDOW_SECONDS is dropped: the
-- server discarded a /who sent too soon after another, so the name was never
-- really asked and is forgotten (a later click may try again). Presence is
-- untouched — no answer never guesses. Returns true when the in-flight query
-- expired (the caller repaints).
function Who.Tick(rt)
  if type(rt) ~= "table" then
    return false
  end
  -- The post-answer drain lasts one frame: the trailing lines of a chat
  -- answer are delivered in the frame that consumed the answer, before this
  -- tick runs on the next frame. Anything after is a later, unrelated line
  -- (the player's own /who) and must print. A chat answer that closed the
  -- query this frame kept its filter for that drain — drop it now. (A query
  -- still in flight owns its filter: it is left registered.)
  if rt.whoChatDrained == true then
    rt.whoChatDrained = nil
    if rt.whoInFlight == nil then
      Who.RemoveChatFilter(rt)
    end
  end
  if rt.whoInFlight ~= nil and type(rt.whoInFlightAt) == "number"
    and nowOf(rt) - rt.whoInFlightAt >= Who.WINDOW_SECONDS then
    if type(rt.whoAsked) == "table" then
      rt.whoAsked[rt.whoInFlight] = nil
    end
    rt.whoInFlight = nil
    rt.whoInFlightAt = nil
    rt.whoInFlightBase = nil
    rt.whoResultSeen = nil
    rt.whoFound = nil
    -- M-02: a query that never answered still drops its chat filter.
    Who.RemoveChatFilter(rt)
    if rt.whoChatDrained ~= true then
      setOnUpdate(rt, false)
    end
    return true
  end
  if rt.whoInFlight == nil and rt.whoChatDrained ~= true then
    setOnUpdate(rt, false)
  end
  return false
end

-- The cache entry for a name is stale once STALE_SECONDS passed; the window
-- repaints itself when that happens so the second line leaves on its own.
function Who.HasStaleCache(rt)
  if type(rt) ~= "table" or type(rt.whoCache) ~= "table" then
    return false
  end
  local now = nowOf(rt)
  for _, entry in pairs(rt.whoCache) do
    if type(entry) == "table" and type(entry.gotAt) == "number"
      and now - entry.gotAt > Who.STALE_SECONDS and entry.stale ~= true then
      entry.stale = true
      return true
    end
  end
  return false
end

-- ── Events ───────────────────────────────────────────────────────────────────
function Who.HandleEvent(rt, event, ...)
  local changed = false
  if event == "WHO_LIST_UPDATE" then
    changed = Who.HandleWhoListUpdate(rt)
  elseif event == "FRIENDLIST_UPDATE" then
    changed = Who.HandleFriendListUpdate(rt)
  elseif event == "BN_FRIEND_ACCOUNT_ONLINE" or event == "BN_FRIEND_ACCOUNT_OFFLINE" then
    local accountID = ...
    changed = Who.HandleBnetAccountEvent(rt, accountID, event == "BN_FRIEND_ACCOUNT_ONLINE")
  end
  if changed and type(rt) == "table" and type(rt.scheduleRefresh) == "function" then
    rt.scheduleRefresh("who")
  end
  return changed
end

-- This file's own event frame. Unknown events are tolerated through
-- Ingest.RegisterEvent; any handler error is swallowed (a presence event must
-- never cost a whisper or trip the ingest failsafe).
function Who.CreateEventFrame(rt)
  local createFrame = rawget(_G, "CreateFrame")
  if type(createFrame) ~= "function" then
    return nil
  end
  local ok, frame = pcall(createFrame, "Frame", "MightiePackWhispersWho")
  if not ok or type(frame) ~= "table" then
    return nil
  end
  local Ingest = W.Ingest
  for _, eventName in ipairs(Who.EVENTS) do
    if type(Ingest) == "table" and type(Ingest.RegisterEvent) == "function" then
      Ingest.RegisterEvent(frame, eventName)
    elseif type(frame.RegisterEvent) == "function" then
      pcall(frame.RegisterEvent, frame, eventName)
    end
  end
  if type(frame.SetScript) == "function" then
    pcall(frame.SetScript, frame, "OnEvent", function(_, event, ...)
      pcall(Who.HandleEvent, rt, event, ...)
    end)
  end
  rt.whoFrame = frame
  rt.whoOnUpdateActive = nil
  -- N4: the pending-query timeout must not depend on the Whispers window
  -- being shown. Install OnUpdate only while a query is in flight or a
  -- post-answer drain is pending; Who.Tick clears it once idle.
  if rt.whoInFlight ~= nil or rt.whoChatDrained == true then
    setOnUpdate(rt, true)
  end
  return frame
end

-- Called by Core.Enable once the runtime exists (after the ingest frame).
function Who.Enable(rt)
  if type(rt) ~= "table" then
    return false
  end
  prepare(rt)
  Who.CreateEventFrame(rt)
  return true
end

return Who
