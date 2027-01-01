-- MightiePack / Modules / Whispers / Actions.lua
--
-- The right-click contact context menu's model + the client game actions
-- behind it (WhisperMessenger parity Card 1, Dec 28 2026).
--
-- Pure and headless-testable: every client read goes through rawget(_G, ...)
-- or a pcall'd local, so no read can raise in the client and a host that
-- answers nothing (the spec mock, a stripped-down build) fails CLOSED — the
-- row renders disabled, never an error and never an action that throws.
--
-- A contact is a CHARACTER (conversation.channel == "WOW") or a BATTLE.NET
-- account (channel == "BN"). The availability rules mirror Blizzard's own
-- unit-popup reads instead of inventing a rule:
--   Invite to Party   a character the client can invite: online, same faction,
--                     never self, NOT already in the player's party and the
--                     party not full (live group read; fail closed — a
--                     Battle.net contact only when the client exposes an
--                     invitable character for that account)
--   Invite to Guild   CanGuildInvite() AND a character (never a Battle.net
--                     account) AND online + same faction AND NOT already in
--                     the player's guild (live guild read; fail closed)
--   Target            NOT an unprotected menu row (B-03, Dec 29 2026):
--                     TargetUnit/TargetByName are PROTECTED, so the menu
--                     carries no Target row and no unprotected OnClick handler
--                     calls them. The action is a separate SecureActionButton
--                     `/targetexact <name>` row built out of combat only
--                     (Window.ShowSecureTarget); Actions.TargetRule is its
--                     availability rule.
--   Add Friend        offered only when the contact is NOT already a friend
--   Ignore/Unignore   the label follows the ignore state; C_FriendList
--                     AddIgnore / DelIgnore through the client's friend-list API
--   Mark as unread / Mark read   the thread's read state (Window owns the store)
--   Pin to top / Unpin           the pinned state (Window owns the store)
--   Delete            always available — separated, danger, confirm popup
--
-- Bundle A-2 (Dec 28 2026) lands the conversation rows the later cards left
-- out: Mute / Unmute (per-contact; a muted thread collects silently), Notify
-- when online (a checkbox row: disabled unless the client can report the
-- contact's online state — a character friend or a Battle.net friend — or the
-- watch is already armed), Set nickname…, Edit note… and Export conversation
-- (disabled on a thread with no lines yet). The Window owns those writes (the
-- store's per-contact data); this model only decides labels, order and state.

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Store = W.Store
local Moderation = W.Moderation

local Actions = {}
W.Actions = Actions

-- ── Client access (fail closed) ──────────────────────────────────────────────
-- String-keyed rawget(_G, ...) so .luacheckrc needs no new globals.
local function globalFn(name)
  local v = rawget(_G, name)
  if type(v) == "function" then
    return v
  end
  return nil
end

-- Call a client global; nil when it is absent or throws.
local function ask(fn, ...)
  if type(fn) ~= "function" then
    return nil
  end
  local ok, a, b = pcall(fn, ...)
  if not ok then
    return nil
  end
  return a, b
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

local function trimName(v)
  if type(v) ~= "string" then
    return nil
  end
  local t = string.match(v, "^%s*(.-)%s*$")
  if t == nil or t == "" then
    return nil
  end
  return t
end

local function shortName(v)
  local t = trimName(v)
  if t == nil then
    return nil
  end
  -- "Name-Realm" → "Name" (a character name; realms never lead with "-")
  local base = string.match(t, "^([^%-]+)%-")
  return base or t
end

-- ── The contact behind a conversation ────────────────────────────────────────
-- nil when the key names no stored conversation (a held draft, a dead key).
-- Card 4: a thread key (group:: / channel::) is not a person — nil here too;
-- Actions.ThreadOf is the thread twin.
function Actions.ContactOf(rt, key)
  if type(key) == "string" and W.Identity ~= nil and type(W.Identity.IsThreadKey) == "function"
    and W.Identity.IsThreadKey(key) then
    return nil
  end
  local conversation = nil
  if type(rt) == "table" and type(rt.store) == "table" and type(key) == "string"
    and type(Store) == "table" and type(Store.Find) == "function" then
    conversation = Store.Find(rt.store, key)
  end
  if type(conversation) ~= "table" then
    return nil
  end
  local channel = conversation.channel == "BN" and "BN" or "WOW"
  local name = nil
  if channel == "WOW" then
    name = shortName(conversation.contactDisplayName) or shortName(conversation.displayName)
  end
  return {
    key = key,
    channel = channel,
    conversation = conversation,
    isCharacter = channel == "WOW",
    name = name,
    battleTag = trimName(conversation.battleTag),
    bnetAccountID = tonumber(conversation.bnetAccountID),
    gameAccountName = trimName(conversation.gameAccountName),
    guid = type(conversation.guid) == "string" and conversation.guid or nil,
    factionName = type(conversation.factionName) == "string" and conversation.factionName or nil,
    classTag = conversation.classTag,
  }
end

-- ── Card 4: threads (group / channel) ───────────────────────────────────────
-- A thread is not a person: no invite, target, friend or ignore. The menu
-- keeps pin / mark-read / export / delete, plus "Stop tracking" on channels.
-- Read-only is membership-based: a thread you are not currently in is
-- viewable history and refuses Send. Unknown membership reads as read-only.

local function sameName(a, b)
  if type(a) ~= "string" or type(b) ~= "string" then
    return false
  end
  local okA, la = pcall(string.lower, a)
  local okB, lb = pcall(string.lower, b)
  return okA and okB and la == lb
end

local function guildNameNow(rt)
  local getGuildInfo = (rt and rt.getGuildInfo) or globalFn("GetGuildInfo")
  if type(getGuildInfo) ~= "function" then
    return nil
  end
  local ok, name = pcall(getGuildInfo, "player")
  if ok and type(name) == "string" and name ~= "" then
    return name
  end
  return nil
end

local function liveGroupToken(rt, family)
  local Identity = W.Identity
  if type(Identity) ~= "table" or type(Identity.GroupLeaderToken) ~= "function" then
    return nil
  end
  return Identity.GroupLeaderToken(family, {
    unitIsGroupLeader = rt and rt.unitIsGroupLeader,
    unitGUID = rt and rt.unitGUID,
    unitExists = rt and rt.unitExists,
  })
end

-- The token a group thread key carries (guild name, leader GUID, or the
-- session fallback stamp — never compared against live membership).
local function threadToken(key)
  return string.match(key, "^group::[^:]+::(.+)$")
end

-- True when the key is a group/channel thread this character is not currently
-- in (or membership cannot be read — fail closed, read-only).
function Actions.ThreadReadOnly(rt, key)
  if type(key) ~= "string" then
    return false
  end
  local Identity = W.Identity
  if type(Identity) ~= "table" or type(Identity.FamilyOfKey) ~= "function"
    or Identity.FamilyOfKey(key) == "whisper" then
    return false
  end
  local family = string.match(key, "^group::([^:]+)::")
  if family == "guild" or family == "officer" then
    local name = guildNameNow(rt)
    if name == nil then
      return true
    end
    local token = threadToken(key)
    return token == nil or not sameName(token, name)
  end
  if family == "party" or family == "raid" then
    local token = threadToken(key)
    -- A session-fallback thread has no live group to be in: read-only.
    if type(token) ~= "string" or string.sub(token, 1, 9) == "session::" then
      return true
    end
    local live = liveGroupToken(rt, family)
    return live == nil or not sameName(live, token)
  end
  if string.sub(key, 1, 9) == "channel::" then
    local baseName = string.sub(key, 10)
    local getChannelName = (rt and rt.getChannelName) or globalFn("GetChannelName")
    if type(getChannelName) ~= "function" then
      return true
    end
    local ok, id = pcall(getChannelName, baseName)
    return not ok or type(id) ~= "number" or id <= 0
  end
  return false
end

function Actions.ThreadNotice(rt, key)
  if not Actions.ThreadReadOnly(rt, key) then
    return nil
  end
  local family = string.match(key, "^group::([^:]+)::")
  if family == "guild" then
    return "Not in this guild — read-only."
  elseif family == "officer" then
    return "Not in this guild — read-only."
  elseif family == "party" then
    return "Not in this party — read-only."
  elseif family == "raid" then
    return "Not in this raid — read-only."
  end
  return "Not in this channel — read-only."
end

function Actions.ThreadOf(rt, key)
  if type(key) ~= "string" then
    return nil
  end
  local Identity = W.Identity
  if type(Identity) ~= "table" or type(Identity.FamilyOfKey) ~= "function" then
    return nil
  end
  local family = Identity.FamilyOfKey(key)
  if family == "whisper" then
    return nil
  end
  local conversation = nil
  if type(rt) == "table" and type(rt.store) == "table" and type(Store) == "table"
    and type(Store.Find) == "function" then
    conversation = Store.Find(rt.store, key)
  end
  if type(conversation) ~= "table" then
    return nil
  end
  local title = conversation.title
  if type(title) ~= "string" or title == "" then
    title = family == "channel" and (conversation.channelBaseName or "Channel") or "Group"
  end
  if family == "group" then
    local kind = string.match(key, "^group::([^:]+)::") or ""
    if (kind == "guild" or kind == "officer") and type(conversation.guildName) == "string"
      and conversation.guildName ~= "" then
      title = title .. " — " .. conversation.guildName
    end
  end
  return {
    key = key,
    family = family,
    channel = conversation.channel,
    title = title,
    conversation = conversation,
    readOnly = Actions.ThreadReadOnly(rt, key),
    notice = Actions.ThreadNotice(rt, key),
  }
end

-- The thread menu: Pin/Unpin, Mark read/unread, Export, Stop tracking
-- (channels only), Delete. No game actions.
function Actions.ThreadMenuOptions(rt, thread, state)
  state = type(state) == "table" and state or {}
  local conversation = type(thread) == "table" and thread.conversation or {}
  local hasMessages = type(conversation.messages) == "table" and #conversation.messages > 0
  local options = {
    { value = "toggle_read", section = true,
      label = state.unread == true and "Mark read" or "Mark as unread" },
    { value = "pin", label = state.pinned == true and "Unpin" or "Pin to top" },
    { value = "export", label = "Export conversation", disabled = not hasMessages },
  }
  if type(thread) == "table" and thread.family == "channel" then
    options[#options + 1] = { value = "stop_tracking", label = "Stop tracking" }
  end
  options[#options + 1] = { value = "delete", danger = true, label = "Delete" }
  return options
end

-- Joined channel names, from GetChannelList, resolved through GetChannelName.
-- WoW Forever 1.60.1 returns repeating (id, name, disabled) TRIPLES
-- (API:GetChannelList rev 6808768, Forever-tagged; Mastercraft 2.5.4 and
-- LayerSwap 1.14.92 on the installed client both step by 3); a legacy client
-- returns repeating (id, name) PAIRS, and a table answer is read entry-wise.
-- The varargs stride is read off raw[4]: a boolean there is the first
-- channel's `disabled` flag (triples), a number or nil is the next id / the
-- end (pairs).
--
-- `disabled` is a usability flag — the wiki defines it as a channel you
-- cannot use right now — NOT membership, so it does not drop the channel
-- here: the + checklist lists every JOINED channel regardless, and whether a
-- send is possible stays Send's own channelIndexFor / read-only check. (A
-- name-only list cannot grey a row; an entries API would be a separate card.)
--
-- An entry whose name is missing/empty — and that GetChannelName(id) cannot
-- name — is skipped. Defensive: any missing or throwing API answers an empty
-- list (the + checklist then says nothing is joined).
function Actions.JoinedChannels(rt)
  local names = {}
  local getChannelList = (rt and rt.getChannelList) or globalFn("GetChannelList")
  local getChannelName = (rt and rt.getChannelName) or globalFn("GetChannelName")
  if type(getChannelList) ~= "function" then
    return names
  end
  local raw = { pcall(getChannelList) }
  if not raw[1] then
    return names
  end
  local function pushName(id, name)
    if type(name) ~= "string" and type(getChannelName) == "function" and type(id) == "number" then
      local okName, _, channelName = pcall(getChannelName, id)
      if okName and type(channelName) == "string" then
        name = channelName
      end
    end
    if type(name) == "string" and name ~= "" then
      names[#names + 1] = name
    end
  end
  -- A table answer (the other documented shape) is read entry-wise.
  if type(raw[2]) == "table" then
    for _, entry in ipairs(raw[2]) do
      local id = type(entry) == "table" and entry.id or entry
      local name = type(entry) == "table" and entry.name or nil
      pushName(id, name)
    end
    return names
  end
  -- 1.60.1: repeating (id, name, disabled) triples. Legacy: (id, name) pairs.
  local stride = type(raw[4]) == "boolean" and 3 or 2
  local index = 2
  while raw[index] ~= nil do
    pushName(raw[index], raw[index + 1])
    index = index + stride
  end
  return names
end

-- ── Client predicates ────────────────────────────────────────────────────────
function Actions.LocalPlayerName(rt)
  if type(rt) == "table" then
    local n = shortName(rt.localPlayerName)
    if n ~= nil then
      return n
    end
  end
  return shortName(ask(globalFn("UnitName"), "player"))
end

function Actions.LocalFaction()
  local f = ask(globalFn("UnitFactionGroup"), "player")
  if type(f) == "string" and f ~= "" then
    return f
  end
  return nil
end

-- The unit the client already knows for this character name (player / party /
-- raid), or nil when the name is not a member of the player's group.
function Actions.ResolveUnit(name)
  if type(name) ~= "string" then
    return nil
  end
  local unitName = globalFn("UnitName")
  if unitName == nil then
    return nil
  end
  local units = { "player" }
  for i = 1, 4 do
    units[#units + 1] = "party" .. i
  end
  for i = 1, 40 do
    units[#units + 1] = "raid" .. i
  end
  local lower = string.lower(name)
  for _, unit in ipairs(units) do
    local n = ask(unitName, unit)
    if type(n) == "string" and string.lower(shortName(n) or n) == lower then
      return unit
    end
  end
  return nil
end

-- Is a character contact online? true / false / nil (unknown — fail closed).
-- The ladder mirrors the client's own reads; the first decisive answer wins:
--   1. a unit the client resolves to this name (player/party/raid) →
--      UnitIsConnected (and UnitIsPlayer where the client has it);
--   2. the friends list — C_FriendList.GetFriendInfo(name).connected;
--   3. UnitIsConnected(name) — Blizzard's own chat-name read;
--   4. nil.
function Actions.CharacterOnline(name)
  if type(name) ~= "string" or name == "" then
    return nil
  end
  local unit = Actions.ResolveUnit(name)
  if unit ~= nil then
    local connected = ask(globalFn("UnitIsConnected"), unit)
    if connected == true or connected == false then
      local isPlayer = ask(globalFn("UnitIsPlayer"), unit)
      if isPlayer == false then
        return false
      end
      return connected
    end
  end
  local fl = friendList()
  if fl ~= nil and type(fl.GetFriendInfo) == "function" then
    -- B-01 (Dec 29 2026): C_FriendList functions take the name/arg FIRST —
    -- passing the table as argument #1 is refused by the client
    -- (`bad argument #1 (Usage: C_FriendList.IsIgnored(token))`).
    local ok, info = pcall(fl.GetFriendInfo, name)
    if ok and type(info) == "table" then
      if info.connected == true then
        return true
      end
      if info.connected == false then
        return false
      end
    end
  end
  local byName = ask(globalFn("UnitIsConnected"), name)
  if byName == true or byName == false then
    return byName
  end
  return nil
end

-- The character the client exposes as invitable for this contact, or nil.
-- A character contact is its own name; a Battle.net account exposes one only
-- when the client's account info names the character it is playing (else the
-- character the last whisper came from, as the client reported it then).
function Actions.InvitableCharacter(contact)
  if type(contact) ~= "table" then
    return nil
  end
  if contact.isCharacter then
    return contact.name
  end
  local bn = battleNet()
  local id = contact.bnetAccountID
  if bn ~= nil and type(id) == "number" and type(bn.GetAccountInfoByID) == "function" then
    local info = ask(bn.GetAccountInfoByID, id)
    local gai = type(info) == "table" and info.gameAccountInfo or nil
    if type(gai) == "table" and gai.isOnline ~= false then
      local charName = shortName(gai.characterName)
      if charName ~= nil then
        return charName
      end
    end
  end
  if contact.gameAccountName ~= nil then
    return shortName(contact.gameAccountName)
  end
  return nil
end

-- The same-faction rule: both factions known and equal. Unknown → false.
function Actions.SameFaction(contact)
  local theirs = type(contact) == "table" and contact.factionName or nil
  local mine = Actions.LocalFaction()
  if type(theirs) ~= "string" or theirs == "" or type(mine) ~= "string" then
    return false
  end
  return string.lower(theirs) == string.lower(mine)
end

-- Never invite yourself: the contact's invitable character is the player.
function Actions.IsSelf(rt, name)
  if type(name) ~= "string" or name == "" then
    return false
  end
  local mine = Actions.LocalPlayerName(rt)
  if type(mine) ~= "string" then
    return false
  end
  return string.lower(mine) == string.lower(name)
end

-- Friends: true / false / nil (unknown).
function Actions.FriendState(contact)
  if type(contact) ~= "table" then
    return nil
  end
  if not contact.isCharacter then
    -- A Battle.net whisper contact is a Battle.net friend by construction (the
    -- client lets you whisper only friends); without the client table, unknown.
    if battleNet() == nil then
      return nil
    end
    return true
  end
  if type(contact.name) ~= "string" then
    return nil
  end
  local fl = friendList()
  if fl == nil then
    return nil
  end
  if type(fl.GetFriendInfo) == "function" then
    local ok, info = pcall(fl.GetFriendInfo, contact.name)
    if ok then
      return info ~= nil and true or false
    end
  end
  if type(fl.IsFriend) == "function" and contact.guid ~= nil then
    local ok, v = pcall(fl.IsFriend, contact.guid)
    if ok and type(v) == "boolean" then
      return v
    end
  end
  return nil
end

-- Ignore state: true / false / nil (unknown — never for a Battle.net account).
function Actions.IgnoreState(contact)
  if type(contact) ~= "table" or not contact.isCharacter or type(contact.name) ~= "string" then
    return nil
  end
  local fl = friendList()
  if fl == nil then
    return nil
  end
  for _, name in ipairs({ "IsIgnored", "IsIgnoredOrMuted" }) do
    local fn = fl[name]
    if type(fn) == "function" then
      local ok, v = pcall(fn, contact.name)
      if ok and type(v) == "boolean" then
        return v
      end
    end
  end
  return nil
end

-- ── Live group and guild membership (Defect 2, Dec 28 2026) ──────────────────
-- The invite rows follow the player's LIVE party / guild state, not just the
-- contact's character facts: a character already in your party (or a full
-- party) cannot take a party invite, and a character already in your guild
-- cannot take a guild invite. Every read is rawget(_G, ...) + pcall and fails
-- CLOSED: when the host cannot answer (a missing API, a host without the
-- reads) the rule answers nil and the row renders disabled — never an error
-- and never an action that throws.

-- Is the player in a party / raid right now? { raid = bool, group = bool } or
-- nil when neither client predicate answers.
local function groupState()
  local raid = ask(globalFn("IsInRaid"))
  local group = ask(globalFn("IsInGroup"))
  if type(raid) ~= "boolean" and type(group) ~= "boolean" then
    return nil
  end
  local inRaid = raid == true
  return { raid = inRaid, group = group == true or inRaid }
end

-- The guild roster's name at an index: the legacy global, else C_GuildInfo's
-- table row — nil when the client exposes no roster read.
local function guildRosterName(index)
  local fn = globalFn("GetGuildRosterInfo")
  if fn ~= nil then
    local v = ask(fn, index)
    if type(v) == "string" then
      return v
    end
  end
  local api = rawget(_G, "C_GuildInfo")
  if type(api) == "table" and type(api.GetGuildRosterInfo) == "function" then
    local info = ask(api.GetGuildRosterInfo, index)
    if type(info) == "table" and type(info.name) == "string" then
      return info.name
    end
  end
  return nil
end

local function guildMemberCount()
  local n = ask(globalFn("GetNumGuildMembers"))
  if type(n) == "number" then
    return n
  end
  local api = rawget(_G, "C_GuildInfo")
  if type(api) == "table" and type(api.GetNumGuildMembers) == "function" then
    local v = ask(api.GetNumGuildMembers)
    if type(v) == "number" then
      return v
    end
  end
  return nil
end

-- Is the character already in the player's party / raid? true / false / nil.
function Actions.CharacterInParty(name)
  if type(name) ~= "string" or name == "" then
    return nil
  end
  local state = groupState()
  if state == nil then
    return nil
  end
  if not state.group then
    return false
  end
  -- The unit the client already knows for this name (party1 / raid7 / player);
  -- UnitInParty / UnitInRaid take a unit TOKEN on this client, so the token is
  -- probed beside the raw chat name (older clients answered either).
  local unit = Actions.ResolveUnit(name)
  local answered = false
  for _, fnName in ipairs({ "UnitInParty", "UnitInRaid" }) do
    local fn = globalFn(fnName)
    if fn ~= nil then
      local probes = { name }
      if type(unit) == "string" then
        probes[#probes + 1] = unit
      end
      for _, probe in ipairs(probes) do
        local v = ask(fn, probe)
        if v == true then
          return true
        end
        if v == false then
          answered = true
        end
      end
    end
  end
  if type(unit) == "string" then
    -- The name resolved to a unit in the player's own group: it is in it.
    return true
  end
  if answered or globalFn("UnitName") ~= nil then
    return false
  end
  return nil
end

-- Is the player's current group full? true / false / nil (nil = unreadable,
-- fail closed). A party is full at 5 members; a raid uses the client's own
-- raid size (GetMaxRaidMembers() or the MAX_RAID_MEMBERS constant) and is
-- unreadable when the client exposes neither.
function Actions.PartyFull()
  local state = groupState()
  if state == nil then
    return nil
  end
  if not state.group then
    return false
  end
  local count = ask(globalFn("GetNumGroupMembers"))
  if type(count) ~= "number" then
    return nil
  end
  count = math.floor(count)
  if state.raid then
    local maxRaid = ask(globalFn("GetMaxRaidMembers"))
    if type(maxRaid) ~= "number" then
      maxRaid = rawget(_G, "MAX_RAID_MEMBERS")
    end
    if type(maxRaid) ~= "number" or maxRaid <= 0 then
      return nil
    end
    return count >= maxRaid
  end
  return count >= 5
end

-- Is the character already in the player's guild? true / false / nil.
-- Ladder: a unit the client resolves for the name (UnitIsInMyGuild, else
-- GetGuildInfo(unit) compared with the player's own guild), then the guild
-- roster by short name, then IsInGuild() == false (no guild of ours to be in).
function Actions.CharacterInMyGuild(name)
  if type(name) ~= "string" or name == "" then
    return nil
  end
  local short = shortName(name) or name
  local lower = string.lower(short)
  local unit = Actions.ResolveUnit(name)
  if unit ~= nil then
    local inMyGuildFn = globalFn("UnitIsInMyGuild")
    if inMyGuildFn ~= nil then
      local v = ask(inMyGuildFn, unit)
      if v == true or v == false then
        return v
      end
    end
    local guildFn = globalFn("GetGuildInfo")
    if guildFn ~= nil then
      local mine = ask(guildFn, "player")
      local theirs = ask(guildFn, unit)
      if type(mine) == "string" and mine ~= ""
        and type(theirs) == "string" and theirs ~= "" then
        return string.lower(theirs) == string.lower(mine)
      end
    end
  end
  local count = guildMemberCount()
  if type(count) == "number" and count >= 0 and count <= 5000 then
    local total = math.floor(count)
    local read = 0
    for i = 1, total do
      local rosterName = guildRosterName(i)
      if type(rosterName) == "string" and rosterName ~= "" then
        read = read + 1
        local s = shortName(rosterName) or rosterName
        if string.lower(s) == lower then
          return true
        end
      end
    end
    -- Only an answered roster can say "not in your guild": a roster read that
    -- answered nothing (a client with the list not loaded) falls through to
    -- IsInGuild — an unreadable guild state fails CLOSED, never "not a member".
    if read > 0 then
      return false
    end
  end
  local inGuildFn = globalFn("IsInGuild")
  if inGuildFn ~= nil then
    local g = ask(inGuildFn)
    if g == false then
      return false
    end
  end
  return nil
end

-- ── Availability rules (one per row) ─────────────────────────────────────────
-- The shared character-only invite base: an invitable character that is not
-- the player, is online, and shares the player's faction.
local function invitableCharacterRule(rt, contact)
  local name = Actions.InvitableCharacter(contact)
  if type(name) ~= "string" or name == "" then
    return false
  end
  if Actions.IsSelf(rt, name) then
    return false
  end
  if Actions.CharacterOnline(name) ~= true then
    return false
  end
  return Actions.SameFaction(contact)
end

function Actions.InviteToPartyRule(rt, contact)
  if not invitableCharacterRule(rt, contact) then
    return false
  end
  -- Defect 2 (Dec 28 2026): live party state — already in the party, or a
  -- full party, disables the row; an unreadable group read (nil) fails closed.
  local name = Actions.InvitableCharacter(contact)
  if Actions.CharacterInParty(name) ~= false then
    return false
  end
  if Actions.PartyFull() ~= false then
    return false
  end
  return true
end

function Actions.InviteToGuildRule(rt, contact)
  if type(contact) ~= "table" or not contact.isCharacter then
    return false
  end
  if ask(globalFn("CanGuildInvite")) ~= true then
    return false
  end
  if not invitableCharacterRule(rt, contact) then
    return false
  end
  -- Defect 2: already in the player's guild disables the row (fail closed on
  -- an unreadable guild read). The party checks do NOT gate the guild invite.
  if Actions.CharacterInMyGuild(contact.name) ~= false then
    return false
  end
  return true
end

function Actions.TargetRule(rt, contact)
  if type(contact) ~= "table" or not contact.isCharacter then
    return false
  end
  if type(contact.name) ~= "string" or contact.name == "" then
    return false
  end
  return Actions.CharacterOnline(contact.name) == true
end

function Actions.AddFriendRule(rt, contact)
  -- Offered only when the contact is NOT already a friend, and the friend state
  -- is readable (unknown → disabled).
  return Actions.FriendState(contact) == false
end

function Actions.IgnoreRule(rt, contact)
  return Actions.IgnoreState(contact) ~= nil
end

-- Bundle A-2: can this contact's online state be watched? The client reports
-- online state only for character friends and Battle.net friends — the
-- original's OnlineWatch.CanWatch rule. An already-armed watch always keeps
-- its row so it can be turned off.
function Actions.NotifyOnlineAllowed(contact)
  if type(contact) ~= "table" then
    return false
  end
  local conversation = contact.conversation
  if type(conversation) == "table" and conversation.notifyOnline == true then
    return true
  end
  if contact.channel == "BN" then
    return battleNet() ~= nil
  end
  return Actions.FriendState(contact) == true
end

-- Export needs something to export: a thread holding at least one line.
function Actions.HasExportableMessages(contact)
  local conversation = type(contact) == "table" and contact.conversation or nil
  return type(conversation) == "table" and type(conversation.messages) == "table"
    and #conversation.messages > 0
end

-- ── The actions ──────────────────────────────────────────────────────────────
-- B-03: there is NO unprotected Target action here. TargetUnit/TargetByName
-- are protected calls (refused in combat and tainting the click); the Target
-- affordance lives on a SecureActionButton `/targetexact` row built out of
-- combat only (Window.ShowSecureTarget), gated on Actions.TargetRule.
local function run(name, ...)
  local fn = globalFn(name)
  if fn == nil then
    return false
  end
  local ok = pcall(fn, ...)
  return ok
end

local function inCombatLockdown()
  local fn = globalFn("InCombatLockdown")
  if fn == nil then
    return false
  end
  local ok, locked = pcall(fn)
  if not ok then
    return true
  end
  return locked == true
end

function Actions.InviteToParty(rt, contact)
  if inCombatLockdown() then
    return false
  end
  if not Actions.InviteToPartyRule(rt, contact) then
    return false
  end
  local name = Actions.InvitableCharacter(contact)
  if type(name) ~= "string" then
    return false
  end
  return run("InviteUnit", name)
end

function Actions.InviteToGuild(rt, contact)
  if inCombatLockdown() then
    return false
  end
  if not Actions.InviteToGuildRule(rt, contact) then
    return false
  end
  return run("GuildInvite", contact.name)
end

function Actions.AddFriend(rt, contact)
  if inCombatLockdown() then
    return false
  end
  if not Actions.AddFriendRule(rt, contact) then
    return false
  end
  local fl = friendList()
  if fl == nil or type(fl.AddFriend) ~= "function" then
    return false
  end
  local ok, v = pcall(fl.AddFriend, contact.name)
  return ok and v ~= false
end

function Actions.SetIgnored(rt, contact, ignore)
  if inCombatLockdown() then
    return false
  end
  if type(contact) ~= "table" or not contact.isCharacter or type(contact.name) ~= "string" then
    return false
  end
  local state = Actions.IgnoreState(contact)
  if state == nil or state == (ignore == true) then
    return false
  end
  local fl = friendList()
  if fl == nil then
    return false
  end
  local fn = ignore and fl.AddIgnore or fl.DelIgnore
  if type(fn) ~= "function" then
    return false
  end
  local ok = pcall(fn, contact.name)
  return ok
end

-- ── The context menu model (Parity Card 1; Bundle A-2 rows) ──────────────────
-- Sectioned, in this order; rebuilt on every open so each label and disabled
-- state follows the live client + thread state:
--   1 GAME ACTIONS   Invite to Party · Invite to Guild · Add Friend ·
--                    Ignore / Unignore   (no Target row — B-03: it is a
--                    protected action and lives on the secure row instead)
--   2 CONVERSATION   Mark as unread / Mark read (one row) · Pin to top / Unpin ·
--                    Mute / Unmute · Notify when online (checkbox) ·
--                    Set nickname… · Edit note… · Export conversation
--   3 DELETE         a rule above it (entry.danger), danger treatment, confirm
-- state: { draft = bool, pinned = bool, unread = bool } — the thread's own state
-- (Window owns the store; this model owns the game rules). The per-contact
-- fields (muted / notifyOnline) are read off the conversation record.
function Actions.MenuOptions(rt, contact, state)
  state = type(state) == "table" and state or {}
  if contact == nil or state.draft == true then
    -- A held "+ New" target with no record yet: nothing to invite, pin or
    -- mark. One row drops it (the shipped behaviour).
    return { { value = "discard", label = "Discard draft", danger = true } }
  end
  local ignored = Actions.IgnoreState(contact)
  local conversation = type(contact.conversation) == "table" and contact.conversation or {}
  local muted = conversation.muted == true
  local notifyOn = conversation.notifyOnline == true
  -- Moderation: Block for 1 day / 1 week / Forever — one row when the player
  -- is already blocked (Unblock). The state reads the live block list (an
  -- expired entry is already gone).
  local blocked = type(Moderation) == "table" and type(Moderation.BlockStateForContact) == "function"
    and Moderation.BlockStateForContact(rt, contact) or nil
  local blockRows
  if blocked ~= nil then
    blockRows = {
      { value = "unblock", label = "Unblock" },
    }
  else
    blockRows = {
      { value = "block_day", label = "Block for 1 day" },
      { value = "block_week", label = "Block for 1 week" },
      { value = "block_forever", label = "Block forever" },
    }
  end
  local rows = {
    { value = "invite_party", label = "Invite to Party",
      disabled = not Actions.InviteToPartyRule(rt, contact) },
    { value = "invite_guild", label = "Invite to Guild",
      disabled = not Actions.InviteToGuildRule(rt, contact) },
    -- B-03: NO Target row here. TargetUnit/TargetByName are protected; the
    -- Target affordance is the separate SecureActionButton row the Window
    -- builds out of combat (Win.ShowSecureTarget), never an unprotected
    -- OnClick handler.
    { value = "add_friend", label = "Add Friend",
      disabled = not Actions.AddFriendRule(rt, contact) },
    { value = "ignore", label = ignored == true and "Unignore" or "Ignore",
      disabled = ignored == nil },
    { value = "toggle_read", section = true,
      label = state.unread == true and "Mark read" or "Mark as unread" },
    { value = "pin", label = state.pinned == true and "Unpin" or "Pin to top" },
    { value = "mute", label = muted and "Unmute" or "Mute" },
    { value = "notify_online", label = (notifyOn and "[x] " or "[ ] ") .. "Notify when online",
      disabled = not Actions.NotifyOnlineAllowed(contact) },
    { value = "set_nickname", label = "Set nickname…" },
    { value = "edit_note", label = "Edit note…" },
    { value = "export", label = "Export conversation",
      disabled = not Actions.HasExportableMessages(contact) },
    { value = "delete", danger = true, label = "Delete" },
  }
  -- The block rows join the first section, right after Ignore / Unignore
  -- (index 5 once B-03 removed the unprotected Target row).
  for index = #blockRows, 1, -1 do
    table.insert(rows, 5, blockRows[index])
  end
  return rows
end

-- Run one game-action row; the conversation rows (toggle_read / pin / delete /
-- discard) are the Window's own (they write the store). False when the row is
-- not a game action, the contact is gone, or the client refused.
function Actions.SelectGame(rt, key, value)
  if type(value) ~= "string" then
    return false
  end
  local contact = Actions.ContactOf(rt, key)
  if contact == nil then
    return false
  end
  if value == "invite_party" then
    return Actions.InviteToParty(rt, contact)
  elseif value == "invite_guild" then
    return Actions.InviteToGuild(rt, contact)
  elseif value == "add_friend" then
    return Actions.AddFriend(rt, contact)
  elseif value == "ignore" then
    local state = Actions.IgnoreState(contact)
    if state == nil then
      return false
    end
    return Actions.SetIgnored(rt, contact, not state)
  elseif value == "block_day" or value == "block_week" or value == "block_forever" then
    if type(Moderation) ~= "table" or type(Moderation.BlockContact) ~= "function" then
      return false
    end
    local duration = value == "block_day" and "day" or value == "block_week" and "week" or "forever"
    local record = Moderation.BlockContact(rt, contact, duration)
    if record == nil then
      return false
    end
    if type(rt.refreshWindow) == "function" then
      rt.refreshWindow()
    end
    if type(rt.scheduleRefresh) == "function" then
      rt.scheduleRefresh("moderation")
    end
    return true
  elseif value == "unblock" then
    if type(Moderation) ~= "table" or type(Moderation.UnblockContact) ~= "function" then
      return false
    end
    local unblocked = Moderation.UnblockContact(rt, contact)
    if type(rt.refreshWindow) == "function" then
      rt.refreshWindow()
    end
    if type(rt.scheduleRefresh) == "function" then
      rt.scheduleRefresh("moderation")
    end
    return unblocked
  end
  return false
end

return Actions
