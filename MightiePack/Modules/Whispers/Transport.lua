-- MightiePack / Modules / Whispers / Transport.lua
--
-- The whisper gateway and the Battle.net resolution subset for P1 (spec §11.1).
-- Ported from WhisperMessenger v2.2.5 Transport/WhisperGateway.lua,
-- Transport/Availability.lua, Transport/Types.lua and the P1 stages of
-- Transport/BNetResolver.lua.
--
-- Rules that are load-bearing:
--   * SendChatMessage is called DIRECTLY, never under pcall (spec §0.4): the
--     call is hardware-event-protected, and a pcall breaks the propagation
--     chain and raises ADDON_ACTION_FORBIDDEN. BNSendWhisper is the one call
--     wrapped in pcall, and the wrapper returns a plain boolean.
--   * A2: the resolver never invents a BattleTag. A send needs a RESOLVED tag;
--     the session map battleTag -> live bnetIDAccount (rt.bnetIDByBattleTag)
--     is what BNSendWhisper is handed, and a stored tag that disagrees with
--     the resolved account aborts the send in Send.lua.
--   * Secret values (12.0) are screened before any id is used or compared.

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Transport = {}
W.Transport = Transport

-- ── Availability statuses (Transport/Types.lua + Availability.lua) ──────────
-- Enum.ChatWhisperTargetStatus: CanWhisper (0) reachable, CanWhisperGuild (1)
-- reachable cross-faction guild/community member, Offline (2), WrongFaction (3).
local STATUS_NAMES = { "CanWhisper", "CanWhisperGuild", "Offline", "WrongFaction" }
local FALLBACK_CODES = { CanWhisper = 0, CanWhisperGuild = 1, Offline = 2, WrongFaction = 3 }

local function buildStatusByCode()
  local enum = type(_G.Enum) == "table" and _G.Enum.ChatWhisperTargetStatus
  local codes = type(enum) == "table" and enum or {}
  local statusByCode = {}
  for _, name in ipairs(STATUS_NAMES) do
    if codes[name] ~= nil and statusByCode[codes[name]] == nil then
      statusByCode[codes[name]] = name
    end
  end
  for _, name in ipairs(STATUS_NAMES) do
    if codes[name] == nil and statusByCode[FALLBACK_CODES[name]] == nil then
      statusByCode[FALLBACK_CODES[name]] = name
    end
  end
  return statusByCode
end

Transport.AVAILABILITY_STATUS_BY_CODE = buildStatusByCode()

Transport.WHISPERABLE = {
  CanWhisper = true,
  CanWhisperGuild = true,
  XFaction = true,
  Away = true,
  Busy = true,
  BNetOnline = true,
}

function Transport.NormalizeAvailabilityStatus(status)
  if status == nil or type(status) == "string" then
    return status
  end
  local byCode = Transport.AVAILABILITY_STATUS_BY_CODE
  return byCode[status] or tostring(status)
end

-- The status record the engine stores and the window reads. `status` is the
-- availability word (whisperable or not); `reason`, when a caller passes one,
-- is the short why a refusal carries to the player ("BattleTag mismatch",
-- "BattleTag not resolved", "No sender API") — Send.Handle fills it on the
-- availability refusal the composer status line shows (W-01).
function Transport.FromStatus(status, reason)
  return {
    status = status,
    canWhisper = Transport.WHISPERABLE[status] == true,
    reason = (type(reason) == "string" and reason ~= "") and reason or nil,
  }
end

-- ── Secret-value screening ──────────────────────────────────────────────────
function Transport.SanitizeAccountID(value)
  local issecretvalue = rawget(_G, "issecretvalue")
  if type(issecretvalue) == "function" then
    local ok, isSecret = pcall(issecretvalue, value)
    if not ok or isSecret then
      return nil
    end
  end
  if value == nil then
    return nil
  end
  return value
end

-- Two BattleTags are equal and the comparison itself is safe (a secret value
-- throws on ==).
local function tagsEqual(left, right)
  if type(left) ~= "string" or type(right) ~= "string" then
    return false
  end
  local ok, equal = pcall(function()
    return left == right
  end)
  return ok and equal == true
end
Transport.TagsEqual = tagsEqual

-- A stored tag and a payload tag disagree (both present and different).
function Transport.TagsDiffer(left, right)
  if left == nil or right == nil then
    return false
  end
  if type(left) ~= "string" or type(right) ~= "string" then
    return false
  end
  local ok, differ = pcall(function()
    return left ~= right
  end)
  return ok and differ == true
end

-- ── Character whispers ──────────────────────────────────────────────────────
local function resolveCharacterSender(api)
  if type(api) == "table" and type(api.SendChatMessage) == "function" then
    return api.SendChatMessage
  end
  local global = rawget(_G, "SendChatMessage")
  if type(global) == "function" then
    return global
  end
  return nil
end

function Transport.CanSendCharacterWhisper(api)
  return resolveCharacterSender(api) ~= nil
end

-- ── Card 4: group / channel sends ───────────────────────────────────────────
-- SendChatMessage is not protected, so a group/channel line can be sent in
-- combat. Called directly, never under pcall (the shipped Transport rule).
-- api.SendChatMessage or the global; channelIndex only for "CHANNEL".
local function resolveChatSender(api)
  if type(api) == "table" and type(api.SendChatMessage) == "function" then
    return api.SendChatMessage
  end
  local global = rawget(_G, "SendChatMessage")
  if type(global) == "function" then
    return global
  end
  return nil
end

function Transport.CanSendGroupSay(api)
  return resolveChatSender(api) ~= nil
end

function Transport.SendGroupSay(api, chatType, text, channelIndex)
  local sendChatMessage = resolveChatSender(api)
  if sendChatMessage == nil then
    error("No group/channel sender available")
  end
  sendChatMessage(text, chatType, nil, channelIndex)
  return true
end

-- Called directly, never under pcall (spec §0.4). A missing sender is a
-- programming error and raises, exactly as upstream's gateway does.
function Transport.SendCharacterWhisper(api, target, text)
  local sendWhisper = resolveCharacterSender(api)
  if sendWhisper == nil then
    error("No character whisper sender available")
  end
  -- Not a tail call: the caller frame stays on the stack so a diagnostic (and
  -- the spec) can see this function is the direct caller.
  sendWhisper(text, "WHISPER", nil, target)
  return true
end

-- ── Battle.net whispers ─────────────────────────────────────────────────────
local function resolveBattleNetSender(api)
  if type(api) == "table" and type(api.SendWhisper) == "function" then
    return api.SendWhisper
  end
  local global = rawget(_G, "BNSendWhisper")
  if type(global) == "function" then
    return global
  end
  return nil
end

function Transport.CanSendBattleNetWhisper(api)
  return resolveBattleNetSender(api) ~= nil
end

-- The one pcall'd gateway call; returns a plain boolean (ok AND result).
function Transport.SendBattleNetWhisper(api, bnetAccountID, text)
  local sendWhisper = resolveBattleNetSender(api)
  if sendWhisper == nil then
    return false
  end
  local ok, result = pcall(sendWhisper, bnetAccountID, text)
  if not ok then
    return false
  end
  if result == false or (type(result) == "number" and result ~= 0) then
    return false
  end
  return true
end

-- ── Battle.net friend lookups + resolver (P1 stages 1, 2, 5) ────────────────
local function resolveGetNumFriends(bnetApi)
  if type(bnetApi) == "table" and type(bnetApi.GetNumFriends) == "function" then
    return bnetApi.GetNumFriends
  end
  local global = rawget(_G, "BNGetNumFriends")
  if type(global) == "function" then
    return global
  end
  return nil
end

local function numFriends(bnetApi)
  if type(bnetApi) ~= "table" or type(bnetApi.GetFriendAccountInfo) ~= "function" then
    return nil
  end
  local getNumFriends = resolveGetNumFriends(bnetApi)
  if type(getNumFriends) ~= "function" then
    return nil
  end
  local ok, count = pcall(getNumFriends)
  if not ok or type(count) ~= "number" then
    return nil
  end
  return count
end

-- battleTag -> { bnetAccountID, friendIndex, accountInfo } for the whole list.
function Transport.ScanFriendList(bnetApi)
  local byBattleTag = {}
  local count = numFriends(bnetApi)
  if count == nil then
    return byBattleTag
  end
  for index = 1, count do
    local ok, info = pcall(bnetApi.GetFriendAccountInfo, index)
    local battleTag = ok and type(info) == "table" and Transport.ResolvedBattleTag(info) or nil
    if battleTag ~= nil then
      byBattleTag[battleTag] = {
        bnetAccountID = Transport.SanitizeAccountID(info.bnetAccountID),
        friendIndex = index,
        accountInfo = info,
      }
    end
  end
  return byBattleTag
end

-- Stage 1: primary lookup by bnetAccountID. The GUID argument is omitted on
-- purpose: GetAccountInfoByID's second argument is a WoW ACCOUNT guid, and a
-- character guid makes the API return filtered data (isOnline=nil), hiding
-- the friend's real presence.
local function lookupByAccountId(bnetApi, bnetAccountID, expectedBattleTag)
  if type(bnetApi) ~= "table" or type(bnetApi.GetAccountInfoByID) ~= "function" then
    return nil, false
  end
  local ok, info = pcall(bnetApi.GetAccountInfoByID, bnetAccountID)
  if not ok or type(info) ~= "table" then
    return nil, false
  end
  -- A stored ID that now belongs to a different person is stale.
  if expectedBattleTag ~= nil and info.battleTag ~= nil and not tagsEqual(info.battleTag, expectedBattleTag) then
    return nil, true
  end
  local gameInfo = info.gameAccountInfo
  if info.isOnline == nil and type(gameInfo) == "table" and gameInfo.isOnline == true
    and type(gameInfo.characterName) == "string" and gameInfo.characterName ~= "" then
    info.isOnline = true
  end
  return info, false
end

-- Stage 5: GetAccountInfoByGUID fallback when the id lookups left presence
-- unknown. Never treats sticky isAFK/isDND as proof of presence.
local function resolveByGuid(bnetApi, guid, accountInfo, isStaleId)
  if guid == nil or type(bnetApi) ~= "table" or type(bnetApi.GetAccountInfoByGUID) ~= "function" then
    return nil
  end
  if isStaleId and accountInfo == nil then
    local ok, info = pcall(bnetApi.GetAccountInfoByGUID, guid)
    if ok and type(info) == "table" then
      return info
    end
    return nil
  end
  if accountInfo == nil or accountInfo.isOnline ~= nil then
    return nil
  end
  local ok, info = pcall(bnetApi.GetAccountInfoByGUID, guid)
  if not ok or type(info) ~= "table" then
    return nil
  end
  local differentPerson = info.battleTag ~= nil and accountInfo.battleTag ~= nil
    and not tagsEqual(info.battleTag, accountInfo.battleTag)
  local gameInfo = info.gameAccountInfo
  local provesOnline = info.isOnline == true
    or (type(gameInfo) == "table" and (gameInfo.isOnline == true or (gameInfo.characterName ~= nil and gameInfo.characterName ~= "")))
  if differentPerson then
    if provesOnline then
      return info
    end
    return nil
  end
  if provesOnline then
    if type(gameInfo) == "table" then
      accountInfo.gameAccountInfo = gameInfo
    end
    accountInfo.isOnline = info.isOnline
    if accountInfo.isOnline == nil then
      accountInfo.isOnline = true
    end
    if info.isAFK then
      accountInfo.isAFK = true
    end
    if info.isDND then
      accountInfo.isDND = true
    end
    return accountInfo
  end
  return nil
end

-- Stage 2: friend-list scan by exact battleTag (with the GUID fallback when
-- the friend's presence is still unknown).
function Transport.ResolveFriendByBattleTag(bnetApi, battleTag, guid)
  if type(bnetApi) ~= "table" or type(battleTag) ~= "string" then
    return nil
  end
  local accountInfo
  local count = numFriends(bnetApi)
  if count ~= nil then
    for index = 1, count do
      local ok, info = pcall(bnetApi.GetFriendAccountInfo, index)
      local infoTag = ok and type(info) == "table" and Transport.ResolvedBattleTag(info) or nil
      if infoTag ~= nil and tagsEqual(infoTag, battleTag) then
        accountInfo = info
        break
      end
    end
  end
  if accountInfo and accountInfo.isOnline ~= nil then
    return accountInfo
  end
  if guid ~= nil and type(bnetApi.GetAccountInfoByGUID) == "function" then
    local ok2, info = pcall(bnetApi.GetAccountInfoByGUID, guid)
    local infoTag = ok2 and type(info) == "table" and Transport.ResolvedBattleTag(info) or nil
    if infoTag ~= nil and tagsEqual(infoTag, battleTag) then
      local gameInfo = info.gameAccountInfo
      if info.isOnline == true or (type(gameInfo) == "table" and (gameInfo.isOnline or gameInfo.characterName)) then
        return info
      end
    end
  end
  return accountInfo
end

-- P1 ResolveAccountInfo: stage 1 by id, stage 2 by battleTag, stage 5 by GUID.
-- Game-account probing (upstream stages 3-4) is P2.
function Transport.ResolveAccountInfo(bnetApi, bnetAccountID, guid, expectedBattleTag)
  if bnetApi == nil then
    return nil
  end
  bnetAccountID = Transport.SanitizeAccountID(bnetAccountID)
  if bnetAccountID == nil then
    return nil
  end
  local accountInfo, isStaleId = lookupByAccountId(bnetApi, bnetAccountID, expectedBattleTag)
  if accountInfo ~= nil and accountInfo.isOnline ~= nil and not isStaleId then
    return accountInfo
  end
  if expectedBattleTag ~= nil and (isStaleId or accountInfo == nil) then
    local resolved = Transport.ResolveFriendByBattleTag(bnetApi, expectedBattleTag, guid)
    if resolved then
      return resolved
    end
  end
  if isStaleId then
    if accountInfo == nil then
      return resolveByGuid(bnetApi, guid, nil, true)
    end
    return nil
  end
  local byGuid = resolveByGuid(bnetApi, guid, accountInfo, isStaleId)
  if byGuid then
    return byGuid
  end
  return accountInfo
end

-- ── Character GUID -> Battle.net account (Bundle A-1) ───────────────────────
-- A secret-safe equality: a secret value throws on ==, which reads as "not
-- equal" (fail closed) instead of raising into ingest.
local function valuesEqual(left, right)
  if left == nil or right == nil then
    return false
  end
  local ok, equal = pcall(function()
    return left == right
  end)
  return ok and equal == true
end
Transport.ValuesEqual = valuesEqual

-- The BattleTag the CLIENT itself puts on an account-info table, or nil. A
-- missing, non-string, empty or secret tag is no tag at all (A2: a persisted
-- Battle.net key needs a resolved BattleTag).
function Transport.ResolvedBattleTag(accountInfo)
  if type(accountInfo) ~= "table" then
    return nil
  end
  local okRead, tag = pcall(function()
    return accountInfo.battleTag
  end)
  if not okRead then
    return nil
  end
  local issecretvalue = rawget(_G, "issecretvalue")
  if type(issecretvalue) == "function" then
    local okSecret, secret = pcall(issecretvalue, tag)
    if not okSecret or secret then
      return nil
    end
  end
  if type(tag) ~= "string" then
    return nil
  end
  local okLen, len = pcall(string.len, tag)
  if not okLen or type(len) ~= "number" or len == 0 then
    return nil
  end
  return tag
end

-- Character GUID -> the Battle.net account the client says owns it. This is
-- the ONLY link that may merge a character thread into a Battle.net friend's
-- thread (one person, one contact): a missing API, a nil answer, or an answer
-- with no resolved BattleTag all mean "no link" — fail closed, never guess.
-- Reads: C_BattleNet.GetAccountInfoByGUID(guid) first (the read
-- ResolveAccountInfo's stage 5 uses), then a friend-list scan for a friend
-- whose gameAccountInfo.playerGuid is this GUID.
function Transport.ResolveAccountInfoByGUID(bnetApi, guid)
  if type(bnetApi) ~= "table" then
    return nil
  end
  local cleanGuid = Transport.SanitizeAccountID(guid)
  if cleanGuid == nil then
    return nil
  end
  if type(bnetApi.GetAccountInfoByGUID) == "function" then
    local ok, info = pcall(bnetApi.GetAccountInfoByGUID, cleanGuid)
    if ok and type(info) == "table" and Transport.ResolvedBattleTag(info) ~= nil then
      return info
    end
  end
  local count = numFriends(bnetApi)
  if count ~= nil then
    for index = 1, count do
      local ok, info = pcall(bnetApi.GetFriendAccountInfo, index)
      if ok and type(info) == "table" and Transport.ResolvedBattleTag(info) ~= nil then
        local okMatch, matched = pcall(function()
          local gameInfo = info.gameAccountInfo
          return type(gameInfo) == "table" and valuesEqual(gameInfo.playerGuid, cleanGuid)
        end)
        if okMatch and matched then
          return info
        end
      end
    end
  end
  return nil
end

-- GetPlayerInfoByGUID -> { className, classTag, raceName, raceTag }, pcall'd.
function Transport.ResolvePlayerInfo(playerInfoByGUID, guid)
  if type(playerInfoByGUID) ~= "function" or guid == nil then
    return nil
  end
  local ok, className, classTag, raceName, raceTag = pcall(playerInfoByGUID, guid)
  if not ok then
    return nil
  end
  if className == nil and classTag == nil and raceName == nil and raceTag == nil then
    return nil
  end
  return {
    className = className,
    classTag = classTag,
    raceName = raceName,
    raceTag = raceTag,
  }
end

-- ── Session map: BattleTag -> live bnetIDAccount (A2) ───────────────────────
function Transport.TagKey(battleTag)
  if type(battleTag) ~= "string" or battleTag == "" then
    return nil
  end
  local ok, lower = pcall(string.lower, battleTag)
  if not ok or type(lower) ~= "string" then
    return nil
  end
  return lower
end

function Transport.RememberBnetID(map, battleTag, bnetAccountID)
  if type(map) ~= "table" then
    return
  end
  local key = Transport.TagKey(battleTag)
  local id = Transport.SanitizeAccountID(bnetAccountID)
  if key == nil or type(id) ~= "number" then
    return
  end
  map[key] = id
end

function Transport.LookupBnetID(map, battleTag)
  if type(map) ~= "table" then
    return nil
  end
  local key = Transport.TagKey(battleTag)
  if key == nil then
    return nil
  end
  return map[key]
end

-- The live bnetIDAccount for a BattleTag: the session map first, then one
-- friend-list scan (which refreshes the map).
function Transport.ResolveBattleNetIDForTag(rt, battleTag)
  local id = Transport.LookupBnetID(rt and rt.bnetIDByBattleTag, battleTag)
  if type(id) == "number" then
    return id
  end
  if type(battleTag) == "string" and rt ~= nil and rt.bnetApi ~= nil then
    local info = Transport.ResolveFriendByBattleTag(rt.bnetApi, battleTag, nil)
    local resolved = info and Transport.SanitizeAccountID(info.bnetAccountID)
    if type(resolved) == "number" then
      Transport.RememberBnetID(rt.bnetIDByBattleTag, battleTag, resolved)
      return resolved
    end
  end
  return nil
end

function Transport.RequestAvailability(chatApi, guid)
  if type(chatApi) ~= "table" or type(chatApi.RequestCanLocalWhisperTarget) ~= "function" then
    return
  end
  pcall(chatApi.RequestCanLocalWhisperTarget, guid)
end

-- ── Build-71619 probe helper (spec §20.1 probe 2) ───────────────────────────
-- Reports which surfaces this client answers, read-only: the
-- C_AddOns.GetAddOnEnableState signature shape (name-first vs legacy
-- char-first), and whether the Battle.net lookups exist. The PR body records
-- what a live client answers; in the headless client every field answers
-- "missing".
function Transport.ProbeApis()
  local out = { build = nil }
  local getBuild = rawget(_G, "GetBuildInfo")
  if type(getBuild) == "function" then
    local ok, build = pcall(getBuild)
    if ok then
      out.build = build
    end
  end

  local ca = rawget(_G, "C_AddOns")
  out.hasCAddOns = type(ca) == "table"
  out.doesAddOnExist = type(ca) == "table" and type(ca.DoesAddOnExist) == "function" or false
  out.getAddOnEnableStateCAddOns = type(ca) == "table" and type(ca.GetAddOnEnableState) == "function" or false

  local enableState = "missing"
  if type(ca) == "table" and type(ca.GetAddOnEnableState) == "function" then
    -- Modern signature is name-first: GetAddOnEnableState(name [, character])
    local ok, value = pcall(ca.GetAddOnEnableState, "MightiePack")
    if ok and value ~= nil then
      enableState = "name-first"
    end
  end
  if enableState == "missing" then
    local legacy = rawget(_G, "GetAddOnEnableState")
    if type(legacy) == "function" then
      -- Legacy signature is (characterIndex, addonIndex): index 0 = account.
      local numFn = type(ca) == "table" and type(ca.GetNumAddOns) == "function" and ca.GetNumAddOns
        or rawget(_G, "GetNumAddOns")
      local nameFn = type(ca) == "table" and type(ca.GetAddOnName) == "function" and ca.GetAddOnName
        or rawget(_G, "GetAddOnName")
      local addonIndex
      if type(numFn) == "function" and type(nameFn) == "function" then
        local okN, count = pcall(numFn)
        if okN and type(count) == "number" then
          for i = 1, count do
            local okI, name = pcall(nameFn, i)
            if okI and name == (pkg.addonName or "MightiePack") then
              addonIndex = i
              break
            end
          end
        end
      end
      if addonIndex ~= nil then
        local ok2, value2 = pcall(legacy, 0, addonIndex)
        if ok2 and value2 ~= nil then
          enableState = "legacy"
        end
      end
    end
  end
  out.getAddOnEnableState = enableState

  local bn = rawget(_G, "C_BattleNet")
  out.hasCBattleNet = type(bn) == "table"
  out.getAccountInfoByID = type(bn) == "table" and type(bn.GetAccountInfoByID) == "function" or false
  out.getFriendAccountInfo = type(bn) == "table" and type(bn.GetFriendAccountInfo) == "function" or false
  out.getAccountInfoByGUID = type(bn) == "table" and type(bn.GetAccountInfoByGUID) == "function" or false
  out.getNumFriends = type(bn) == "table" and type(bn.GetNumFriends) == "function" or false
  out.sendChatMessage = type(resolveCharacterSender(rawget(_G, "C_ChatInfo") or {})) == "function"
  out.bnSendWhisper = resolveBattleNetSender(bn or {}) ~= nil
  return out
end
