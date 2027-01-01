-- tests/support/strictmocks.lua — IMP-02 strict mocks for the client APIs the
-- Whispers module reads: C_FriendList, C_BattleNet, C_ChatInfo and GetWhoInfo.
--
-- Every mocked call THROWS when it is handed a TABLE as its first argument —
-- the 1.60.1 client's own convention (probe, Dec 29 2026):
--
--   C_FriendList.IsIgnored("Xyz")  -> works
--   C_FriendList.IsIgnored(f,"Xyz") -> bad argument #1 (Usage: C_FriendList.IsIgnored(token))
--
-- The old stubs were written method-style (`function(_, name)`) precisely
-- because the code passed its own table, so they blessed the B-01 defect. A
-- strict mock cannot: the table-first call raises, the addon's pcall catches
-- it, and the read answers nil/false — which is exactly what the live client
-- did.
--
-- Each mock also answers the REAL field names the code reads:
--   GetFriendInfo(name) -> { connected = true|false } | nil
--   GetWhoInfo(index)   -> { fullName, level, race, class, guild, zone }
--                          (1.60.1 probe, Dec 29 2026: `race` / `class`; the
--                          old `raceStr` / `classStr` are nil on the client)
--   GetAccountInfoByID(id) -> { isOnline, gameAccountInfo = { isOnline, characterName } }
--   C_ChatInfo.SendAddonMessage(prefix, text, channel, target)

local M = {}

local function refuseTable(api, field, ...)
  local first = ...
  if type(first) == "table" then
    error(("bad argument #1 (Usage: %s.%s(token))"):format(api, field), 3)
  end
end

local function note(state, call)
  state.calls = state.calls or {}
  state.calls[#state.calls + 1] = call
end

--- A strict C_FriendList table.
--- state: { friends = { [name] = { connected = bool } },
---          ignored = { [name] = true }, ignoredOrMuted = { [name] = true },
---          isFriend = { [guid] = bool }, who = { row, ... },
---          sendWhoResult = bool|nil }
function M.friendList(state)
  state = state or {}
  state.friends = state.friends or {}
  state.ignored = state.ignored or {}
  state.who = state.who or {}
  state.addedFriends = state.addedFriends or {}
  state.addedIgnores = state.addedIgnores or {}
  state.removedIgnores = state.removedIgnores or {}
  state.sentWho = state.sentWho or {}
  local fl = {}
  fl.GetFriendInfo = function(name)
    refuseTable("C_FriendList", "GetFriendInfo", name)
    note(state, "GetFriendInfo:" .. tostring(name))
    return state.friends[name]
  end
  fl.IsFriend = function(guid)
    refuseTable("C_FriendList", "IsFriend", guid)
    note(state, "IsFriend:" .. tostring(guid))
    if state.isFriend == nil then return nil end
    return state.isFriend[guid]
  end
  fl.IsIgnored = function(name)
    refuseTable("C_FriendList", "IsIgnored", name)
    note(state, "IsIgnored:" .. tostring(name))
    return state.ignored[name] == true
  end
  fl.IsIgnoredOrMuted = function(name)
    refuseTable("C_FriendList", "IsIgnoredOrMuted", name)
    note(state, "IsIgnoredOrMuted:" .. tostring(name))
    if state.ignoredOrMuted == nil then return nil end
    return state.ignoredOrMuted[name] == true
  end
  fl.AddFriend = function(name)
    refuseTable("C_FriendList", "AddFriend", name)
    note(state, "AddFriend:" .. tostring(name))
    state.addedFriends[#state.addedFriends + 1] = name
    return true
  end
  fl.AddIgnore = function(name)
    refuseTable("C_FriendList", "AddIgnore", name)
    note(state, "AddIgnore:" .. tostring(name))
    state.addedIgnores[#state.addedIgnores + 1] = name
    return true
  end
  fl.DelIgnore = function(name)
    refuseTable("C_FriendList", "DelIgnore", name)
    note(state, "DelIgnore:" .. tostring(name))
    state.removedIgnores[#state.removedIgnores + 1] = name
    return true
  end
  fl.SendWho = function(...)
    refuseTable("C_FriendList", "SendWho", ...)
    local query = ...
    note(state, "SendWho:" .. tostring(query))
    state.sentWho[#state.sentWho + 1] = query
    if state.sendWhoResult == false then return false end
    -- M-02 (reworked Dec 29 2026): the 1.60.1 client answers a hidden-Who-frame
    -- /who in chat (never via SetWhoToUi — that opens the Looking For Group
    -- panel): one "[Full Name]: Level N Race Class <Guild> - Zone" line per
    -- row plus an "N player(s) total" line. When the spec wires a chat surface
    -- (`state.deliverSystem` routes each line through the registered
    -- CHAT_MSG_SYSTEM filters and only then into chat; `state.chatFrame` is the
    -- raw frame) the mock emits those lines during SendWho, so the addon's
    -- filter must already be registered when SendWho runs.
    local rows = state.who or {}
    local emit = state.deliverSystem
    if type(emit) ~= "function" and state.chatFrame ~= nil
      and type(state.chatFrame.AddMessage) == "function" then
      local frame = state.chatFrame
      emit = function(line) frame.AddMessage(frame, line) end
    end
    if type(emit) == "function" and state.whoFrameShown ~= true and #rows > 0 then
      for _, row in ipairs(rows) do
        local guild = ""
        if type(row.guild) == "string" and row.guild ~= "" then
          guild = " <" .. row.guild .. ">"
        end
        local zone = ""
        if type(row.zone) == "string" and row.zone ~= "" then
          zone = " - " .. row.zone
        end
        local name = tostring(row.fullName or row.name or "?")
        emit(("|Hplayer:%s|h[%s]|h: Level %s %s %s%s%s"):format(
          name, name, tostring(row.level or 0),
          tostring(row.race or "?"), tostring(row.class or "?"), guild, zone))
      end
      emit(("%d |4player:players; total"):format(#rows))
    end
    return true
  end
  fl.GetNumWhoResults = function(...)
    refuseTable("C_FriendList", "GetNumWhoResults", ...)
    note(state, "GetNumWhoResults")
    return state.whoCount or #state.who
  end
  fl.GetWhoInfo = function(index)
    refuseTable("C_FriendList", "GetWhoInfo", index)
    note(state, "GetWhoInfo:" .. tostring(index))
    return M.whoRow(state.who[index])
  end
  return fl
end

--- One client-shaped GetWhoInfo row: `race` / `class` (and guild / zone), never
--- the legacy `raceStr` / `classStr` the 1.60.1 client leaves nil.
function M.whoRow(row)
  if type(row) ~= "table" then
    return row
  end
  return {
    fullName = row.fullName or row.name,
    level = row.level,
    race = row.race,
    class = row.class,
    guild = row.guild,
    zone = row.zone,
  }
end

--- A strict C_BattleNet table.
--- state: { accounts = { [id] = { isOnline, gameAccountInfo } } }
function M.battleNet(state)
  state = state or {}
  state.accounts = state.accounts or {}
  state.sentGameData = state.sentGameData or {}
  local bn = {}
  bn.GetAccountInfoByID = function(id)
    refuseTable("C_BattleNet", "GetAccountInfoByID", id)
    note(state, "GetAccountInfoByID:" .. tostring(id))
    return state.accounts[id]
  end
  bn.GetFriendAccountInfo = function(id)
    refuseTable("C_BattleNet", "GetFriendAccountInfo", id)
    note(state, "GetFriendAccountInfo:" .. tostring(id))
    return state.accounts[id]
  end
  bn.GetAccountInfoByGUID = function(guid)
    refuseTable("C_BattleNet", "GetAccountInfoByGUID", guid)
    note(state, "GetAccountInfoByGUID:" .. tostring(guid))
    return state.byGUID and state.byGUID[guid] or nil
  end
  bn.SendGameData = function(gameAccountID, prefix, text)
    refuseTable("C_BattleNet", "SendGameData", gameAccountID)
    note(state, "SendGameData:" .. tostring(gameAccountID))
    state.sentGameData[#state.sentGameData + 1] = {
      gameAccountID = gameAccountID, prefix = prefix, text = text,
    }
    return true
  end
  return bn
end

--- A strict C_ChatInfo table.
--- state: { lockdown = bool, sent = { { prefix, text, channel, target }, ... } }
function M.chatInfo(state)
  state = state or {}
  state.sent = state.sent or {}
  state.registered = state.registered or {}
  local ci = {}
  ci.RegisterAddonMessagePrefix = function(prefix)
    refuseTable("C_ChatInfo", "RegisterAddonMessagePrefix", prefix)
    state.registered[prefix] = true
    return true
  end
  ci.SendAddonMessage = function(prefix, text, channel, target)
    refuseTable("C_ChatInfo", "SendAddonMessage", prefix)
    state.sent[#state.sent + 1] = {
      prefix = prefix, text = text, channel = channel, target = target,
    }
    return true
  end
  ci.InChatMessagingLockdown = function(...)
    refuseTable("C_ChatInfo", "InChatMessagingLockdown", ...)
    return state.lockdown == true
  end
  return ci
end

--- The legacy global GetWhoInfo(index), strict as well (shares `state.who`).
function M.getWhoInfo(state)
  state = state or {}
  state.who = state.who or {}
  return function(index)
    refuseTable("GetWhoInfo", "GetWhoInfo", index)
    note(state, "GetWhoInfo:" .. tostring(index))
    return M.whoRow(state.who[index])
  end
end

--- Installs all four globals and returns the handle. `state` is shared by the
--- friend list and GetWhoInfo (the /who rows live in state.who).
---   local h = S.install({ friends = { Alice = { connected = true } } })
---   _G.C_FriendList = h.fl    -- already installed; h.restore() clears them
function M.install(state)
  state = state or {}
  state.who = state.who or {}
  local handle = {
    state = state,
    fl = M.friendList(state),
    bn = M.battleNet(state),
    ci = M.chatInfo(state),
    getWhoInfo = M.getWhoInfo(state),
  }
  _G.C_FriendList = handle.fl
  _G.C_BattleNet = handle.bn
  _G.C_ChatInfo = handle.ci
  _G.GetWhoInfo = handle.getWhoInfo
  function handle.restore()
    _G.C_FriendList = nil
    _G.C_BattleNet = nil
    _G.C_ChatInfo = nil
    _G.GetWhoInfo = nil
  end
  return handle
end

return M
