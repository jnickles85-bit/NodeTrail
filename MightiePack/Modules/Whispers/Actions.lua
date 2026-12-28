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
--                     never self (a Battle.net contact only when the client
--                     exposes an invitable character for that account)
--   Invite to Guild   CanGuildInvite() AND a character (never a Battle.net
--                     account) AND online + same faction
--   Target            a character, online
--   Add Friend        offered only when the contact is NOT already a friend
--   Ignore/Unignore   the label follows the ignore state; C_FriendList
--                     AddIgnore / DelIgnore through the client's friend-list API
--   Mark as unread / Mark read   the thread's read state (Window owns the store)
--   Pin to top / Unpin           the pinned state (Window owns the store)
--   Delete            always available — separated, danger, confirm popup
--
-- Later parity cards (Mute · Set nickname… · Edit note… · Notify when online ·
-- Export conversation) append their rows into these sections; nothing here
-- renders a row for a feature that does not exist yet.

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Store = W.Store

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
function Actions.ContactOf(rt, key)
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
    local ok, info = pcall(fl.GetFriendInfo, fl, name)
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
    local ok, info = pcall(fl.GetFriendInfo, fl, contact.name)
    if ok then
      return info ~= nil and true or false
    end
  end
  if type(fl.IsFriend) == "function" and contact.guid ~= nil then
    local ok, v = pcall(fl.IsFriend, fl, contact.guid)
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
      local ok, v = pcall(fn, fl, contact.name)
      if ok and type(v) == "boolean" then
        return v
      end
    end
  end
  return nil
end

-- ── Availability rules (one per row) ─────────────────────────────────────────
function Actions.InviteToPartyRule(rt, contact)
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

function Actions.InviteToGuildRule(rt, contact)
  if type(contact) ~= "table" or not contact.isCharacter then
    return false
  end
  if ask(globalFn("CanGuildInvite")) ~= true then
    return false
  end
  return Actions.InviteToPartyRule(rt, contact)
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

-- ── The actions ──────────────────────────────────────────────────────────────
local function run(name, ...)
  local fn = globalFn(name)
  if fn == nil then
    return false
  end
  local ok = pcall(fn, ...)
  return ok
end

function Actions.InviteToParty(rt, contact)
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
  if not Actions.InviteToGuildRule(rt, contact) then
    return false
  end
  return run("GuildInvite", contact.name)
end

function Actions.Target(rt, contact)
  if not Actions.TargetRule(rt, contact) then
    return false
  end
  local name = contact.name
  if globalFn("TargetUnit") ~= nil then
    return run("TargetUnit", name)
  end
  if globalFn("TargetByName") ~= nil then
    return run("TargetByName", name)
  end
  return false
end

function Actions.AddFriend(rt, contact)
  if not Actions.AddFriendRule(rt, contact) then
    return false
  end
  local fl = friendList()
  if fl == nil or type(fl.AddFriend) ~= "function" then
    return false
  end
  local ok, v = pcall(fl.AddFriend, fl, contact.name)
  return ok and v ~= false
end

function Actions.SetIgnored(rt, contact, ignore)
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
  local ok = pcall(fn, fl, contact.name)
  return ok
end

-- ── The context menu model (Parity Card 1) ───────────────────────────────────
-- Sectioned, in this order; rebuilt on every open so each label and disabled
-- state follows the live client + thread state:
--   1 GAME ACTIONS   Invite to Party · Invite to Guild · Target · Add Friend ·
--                    Ignore / Unignore
--   2 CONVERSATION   Mark as unread / Mark read (one row) · Pin to top / Unpin
--   3 DELETE         a rule above it (entry.danger), danger treatment, confirm
-- state: { draft = bool, pinned = bool, unread = bool } — the thread's own state
-- (Window owns the store; this model owns the game rules).
function Actions.MenuOptions(rt, contact, state)
  state = type(state) == "table" and state or {}
  if contact == nil or state.draft == true then
    -- A held "+ New" target with no record yet: nothing to invite, pin or
    -- mark. One row drops it (the shipped behaviour).
    return { { value = "discard", label = "Discard draft", danger = true } }
  end
  local ignored = Actions.IgnoreState(contact)
  return {
    { value = "invite_party", label = "Invite to Party",
      disabled = not Actions.InviteToPartyRule(rt, contact) },
    { value = "invite_guild", label = "Invite to Guild",
      disabled = not Actions.InviteToGuildRule(rt, contact) },
    { value = "target", label = "Target",
      disabled = not Actions.TargetRule(rt, contact) },
    { value = "add_friend", label = "Add Friend",
      disabled = not Actions.AddFriendRule(rt, contact) },
    { value = "ignore", label = ignored == true and "Unignore" or "Ignore",
      disabled = ignored == nil },
    { value = "toggle_read", section = true,
      label = state.unread == true and "Mark read" or "Mark as unread" },
    { value = "pin", label = state.pinned == true and "Unpin" or "Pin to top" },
    { value = "delete", danger = true, label = "Delete" },
  }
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
  elseif value == "target" then
    return Actions.Target(rt, contact)
  elseif value == "add_friend" then
    return Actions.AddFriend(rt, contact)
  elseif value == "ignore" then
    local state = Actions.IgnoreState(contact)
    if state == nil then
      return false
    end
    return Actions.SetIgnored(rt, contact, not state)
  end
  return false
end

return Actions
