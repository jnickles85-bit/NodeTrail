-- MightiePack / Modules / OnTheGrind — "On the Grind" farming ledger.
--
-- A Loot Appraiser Reloaded clone for WoW Forever (Interface 16001). The
-- mechanics are ported from the LAR source teardown (Agent's Vault,
-- Tech/LootAppraiser Reloaded — Reverse Engineering.md; upstream
-- berickus/LootAppraiserReloaded 3.5.3, CC BY 4.0, author Berick).
--
-- v1 is the ledger only: a session starts on the button, every loot event is
-- valued in INTEGER COPPER from a pluggable price source (PriceSources.lua),
-- and the session record is saved to the OnTheGrindDB history. Kill tracking
-- and gold alerts are phase 2 (see the design doc in the shared MightiePack
-- notes, hermes-desktop/2026-12-15-neo-on-the-grind-design.md).
--
-- Forever notes carried over from the teardown:
--   * no WoW Token market, so there is no token percentage anywhere here;
--   * CHAT_MSG_LOOT is the loot signal; craft results come from
--     TRADE_SKILL_ITEM_CRAFTED_RESULT (opt-in, default off);
--   * text and item reads are pcall'd and screened with issecretvalue.

local _, pkg = ...

local O = {}
pkg.OnTheGrind = O

O.DEFAULTS = {
  priceSource = "Auctionator",
  qualityFilter = 1,          -- Common (WoW quality 0 = Poor .. 4 = Epic)
  ignoreRandomEnchants = true,
  trackCrafts = false,
  listRows = 8,
  windowWidth = 340,
  summaryMode = false,
  collapsed = false,
}

-- M-04d: history cap. SaveSession keeps the newest this many records and
-- drops the oldest on append; nextSessionID stays monotonic regardless.
O.MAX_SESSIONS = 200

-- The quality ladder, in the source addon's menu order. `value` is the
-- client's item-quality number (select(3, GetItemInfo)).
O.QUALITY = {
  { value = 0, label = "Poor" },
  { value = 1, label = "Common" },
  { value = 2, label = "Uncommon" },
  { value = 3, label = "Rare" },
  { value = 4, label = "Epic" },
}

-- The static blacklist LAR ships (AQ20 idols and scarabs plus a few more).
-- Kept as a map of stringified itemIDs, exactly as the source stores it.
O.BLACKLIST = {
  ["20858"] = true, ["20859"] = true, ["20860"] = true, ["20861"] = true,
  ["20862"] = true, ["20863"] = true, ["20864"] = true, ["20865"] = true,
  ["20874"] = true, ["20866"] = true, ["20868"] = true, ["20869"] = true,
  ["20870"] = true, ["20871"] = true, ["20872"] = true, ["20873"] = true,
  ["20867"] = true, ["20875"] = true, ["20876"] = true, ["20877"] = true,
  ["20878"] = true, ["20879"] = true, ["20881"] = true, ["20882"] = true,
  ["19183"] = true, ["18640"] = true, ["8623"] = true, ["9243"] = true,
}

local function now()
  if type(pkg.ClockNow) == "function" then return pkg.ClockNow() end
  if type(time) == "function" then
    local ok, value = pcall(time)
    if ok and type(value) == "number" then return value end
  end
  local osTbl = rawget(_G, "os")
  if type(osTbl) == "table" and type(osTbl.time) == "function" then
    local ok, value = pcall(osTbl.time)
    if ok and type(value) == "number" then return value end
  end
  return 0
end

local function say(msg)
  if type(pkg.Print) == "function" then pkg.Print(msg) end
end

local function num(v)
  if type(v) == "string" then v = tonumber(v) end
  if type(v) ~= "number" then return nil end
  if v ~= v or v == math.huge or v == -math.huge then return nil end
  return v
end

local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function escapePattern(s)
  return (s:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"))
end

local function refreshWindow()
  local win = pkg.OnTheGrindWindow
  if type(win) == "table" and type(win.Refresh) == "function" then
    pcall(win.Refresh)
  end
end

-- ── Settings store (MightiePackDB.onTheGrind) ─────────────────────────────
function O.Settings()
  local root
  if type(pkg.GetSettings) == "function" then
    local ok, r = pcall(pkg.GetSettings)
    if ok and type(r) == "table" then root = r end
  end
  if type(root) ~= "table" then
    if type(MightiePackDB) ~= "table" then MightiePackDB = {} end
    root = MightiePackDB
  end

  local s = root.onTheGrind
  if s ~= nil and type(s) ~= "table" then
    local bad = s
    s = {}
    root.onTheGrind = s
    if type(root._corrupt) == "table" then
      root._corrupt.onTheGrind = bad
    elseif root._corrupt == nil then
      root._corrupt = { onTheGrind = bad }
    else
      root._corrupt = { kept = root._corrupt, onTheGrind = bad }
    end
    say("MightiePackDB.onTheGrind was not a table; the old value was kept under "
      .. "MightiePackDB._corrupt.onTheGrind and On the Grind settings were reset.")
  end
  if type(s) ~= "table" then
    s = {}
    root.onTheGrind = s
  end
  for k, v in pairs(O.DEFAULTS) do
    if s[k] == nil then s[k] = v end
  end
  return s
end

-- ── History store (OnTheGrindDB, its own SavedVariable) ───────────────────
function O.History()
  if OnTheGrindDB ~= nil and type(OnTheGrindDB) ~= "table" then
    local bad = OnTheGrindDB
    OnTheGrindDB = { _corrupt = bad }
    say("OnTheGrindDB was not a table; the old value was kept under "
      .. "OnTheGrindDB._corrupt and On the Grind history was reset.")
  end
  if type(OnTheGrindDB) ~= "table" then OnTheGrindDB = {} end
  local h = OnTheGrindDB
  if type(h.dbVersion) ~= "number" then h.dbVersion = 1 end
  if type(h.sessions) ~= "table" then h.sessions = {} end
  local nextID = h.nextSessionID
  if type(nextID) ~= "number" or nextID ~= nextID
    or nextID == math.huge or nextID == -math.huge or nextID < 1 then
    -- #486 note 6: rebuild past the SURVIVING records' ids, not from the
    -- array length — the history is capped from the front, so #sessions
    -- counts 200 while the survivors may carry ids in the thousands, and
    -- a count-based rebuild reissues them.
    local maxID = 0
    for _, record in ipairs(h.sessions) do
      local rid = type(record) == "table" and tonumber(record.id) or nil
      if rid ~= nil and rid == rid and rid ~= math.huge and rid ~= -math.huge and rid > maxID then
        maxID = rid
      end
    end
    h.nextSessionID = maxID + 1
  end
  return h
end

-- ── Money and link helpers ────────────────────────────────────────────────
--- Format integer copper as `"48g 72s 15c"` (or the shorter forms). Negative
--- values keep their sign; junk answers `"0c"`.
function O.FormatMoney(copper)
  local total = num(copper)
  if not total then total = 0 end
  local neg = total < 0
  total = math.floor(math.abs(total))
  local g = math.floor(total / 10000)
  local s = math.floor((total % 10000) / 100)
  local c = total % 100
  local text
  if g > 0 then
    text = ("%dg %ds %dc"):format(g, s, c)
  elseif s > 0 then
    text = ("%ds %dc"):format(s, c)
  else
    text = ("%dc"):format(c)
  end
  if neg then text = "-" .. text end
  return text
end

local function currencyWords(globalName, fallback)
  local words, seen = {}, {}
  local function addWord(w)
    if type(w) ~= "string" then return end
    w = w:match("^%s*(.-)%s*$"):lower()
    if w ~= "" and not seen[w] then
      seen[w] = true
      words[#words + 1] = w
    end
  end
  local tmpl = rawget(_G, globalName)
  if type(tmpl) == "string" and tmpl ~= "" then
    local stripped = tmpl:gsub("%%d", "")
    local hasChoice = false
    local singExpanded = stripped:gsub("|4([^:;]+):([^;]+);", function(s)
      hasChoice = true
      return s
    end)
    if hasChoice then
      local plurExpanded = stripped:gsub("|4([^:;]+):([^;]+);", function(_, p)
        return p
      end)
      addWord(singExpanded)
      addWord(plurExpanded)
    else
      addWord(stripped)
    end
  end
  addWord(fallback)
  return words
end

local function sumDenomination(low, words)
  local total = 0
  local matched = false
  for _, w in ipairs(words) do
    local pat = "(%d+)%s*" .. escapePattern(w) .. "()"
    for d, pos in low:gmatch(pat) do
      local nextCh = low:sub(pos, pos)
      if nextCh == "" or not nextCh:match("%a") then
        total = total + (tonumber(d) or 0)
        matched = true
      end
    end
    if matched then break end
  end
  return total, matched
end

--- Parse a money loot message ("... 2 Gold, 30 Silver, 5 Copper" and its
--- shorter forms) into copper. The Zandalari Troll branches mirror LAR's
--- digit-count heuristic (race 31 gets extra currency digits).
function O.StringToMoney(text)
  if safeIsSecret(text) or type(text) ~= "string" then return 0 end
  local digits = {}
  for d in text:gmatch("%d+") do
    digits[#digits + 1] = tonumber(d)
  end
  local n = #digits
  if n == 0 then return 0 end

  local raceID
  local ur = rawget(_G, "UnitRace")
  if type(ur) == "function" then
    local ok, _, _, rid = pcall(ur, "player")
    if ok then raceID = rid end
  end

  if raceID == 31 then
    if n == 6 then
      return digits[1] * 10000 + digits[2] * 100 + digits[3]
        + digits[4] * 10000 + digits[5] * 100 + digits[6]
    elseif n == 5 then
      return digits[1] * 10000 + digits[2] * 100 + digits[3]
        + digits[4] * 100 + digits[5]
    elseif n == 4 then
      return digits[1] * 100 + digits[2] + digits[3] * 100 + digits[4]
    elseif n == 3 then
      return digits[1] * 100 + digits[2] + digits[3]
    elseif n == 2 then
      return digits[1] + digits[2]
    else
      return digits[1]
    end
  end

  local low = text:lower()
  local g, hasG = sumDenomination(low, currencyWords("GOLD_AMOUNT", "gold"))
  local s, hasS = sumDenomination(low, currencyWords("SILVER_AMOUNT", "silver"))
  local c, hasC = sumDenomination(low, currencyWords("COPPER_AMOUNT", "copper"))
  if hasG or hasS or hasC then
    return g * 10000 + s * 100 + c
  end

  if n >= 3 then
    return digits[n - 2] * 10000 + digits[n - 1] * 100 + digits[n]
  elseif n == 2 then
    return digits[1] * 100 + digits[2]
  end
  return digits[1]
end

--- Parse the item link's bonus IDs and type-9 modifiers (LAR's ParseItemLink)
--- so history entries keep the same shape as the source addon's records.
function O.ParseItemLink(itemLink)
  if type(itemLink) ~= "string" then return nil end
  local itemString = itemLink:match("|Hitem:([^|]+)|")
  if not itemString then return nil end

  local parts = {}
  local at = 1
  while true do
    local s = itemString:find(":", at, true)
    if not s then
      parts[#parts + 1] = itemString:sub(at)
      break
    end
    parts[#parts + 1] = itemString:sub(at, s - 1)
    at = s + 1
  end

  local itemID = tonumber(parts[1])
  if not itemID then return nil end

  local bonusIds = {}
  local modifiers = {}
  local numBonusIDs = tonumber(parts[13]) or 0
  local bonusStart = 14
  for i = bonusStart, bonusStart + numBonusIDs - 1 do
    local bid = tonumber(parts[i])
    if bid then bonusIds[#bonusIds + 1] = bid end
  end
  local modStart = bonusStart + numBonusIDs
  local numModifiers = tonumber(parts[modStart]) or 0
  for i = 1, numModifiers do
    local modType = tonumber(parts[modStart + (i - 1) * 2 + 1])
    local modValue = tonumber(parts[modStart + (i - 1) * 2 + 2])
    if modType == 9 and modValue then
      modifiers[#modifiers + 1] = modValue
    end
  end

  return {
    itemID = itemID,
    itemName = itemLink:match("|h%[(.-)%]|h") or "",
    bonusIds = bonusIds,
    modifiers = modifiers,
  }
end

-- ── Client reads (pcall + secret-value screened) ──────────────────────────
local function currentMapID()
  local cm = rawget(_G, "C_Map")
  local fn = type(cm) == "table" and cm.GetBestMapForUnit or nil
  if type(fn) ~= "function" then return nil, nil end
  local ok, id = pcall(fn, "player")
  if not ok or type(id) ~= "number" then return nil, nil end

  local zone
  local getInfo = (type(cm) == "table" and type(cm.GetMapInfo) == "function")
    and cm.GetMapInfo or rawget(_G, "GetMapInfo")
  if type(getInfo) == "function" then
    local okI, info = pcall(getInfo, id)
    if okI and type(info) == "table" and type(info.name) == "string"
      and info.name ~= "" then
      zone = info.name
    end
  end
  if not zone then
    local gz = rawget(_G, "GetRealZoneText")
    if type(gz) == "function" then
      local okZ, z = pcall(gz)
      if okZ and type(z) == "string" and z ~= "" then zone = z end
    end
  end
  return id, zone
end

local function playerLabel()
  local un = rawget(_G, "GetUnitName")
  local rn = rawget(_G, "GetRealmName")
  local name, realm = "", ""
  if type(un) == "function" then
    local ok, v = pcall(un, "player", true)
    if ok and type(v) == "string" then name = v end
  end
  if type(rn) == "function" then
    local ok, v = pcall(rn)
    if ok and type(v) == "string" then realm = v end
  end
  if name == "" then return "" end
  return name .. "-" .. realm
end

local function getItemInfo(itemID)
  local ci = rawget(_G, "C_Item")
  local getter = type(ci) == "table" and type(ci.GetItemInfo) == "function"
    and ci.GetItemInfo or rawget(_G, "GetItemInfo")
  if type(getter) ~= "function" then return nil end
  local ok, name, link, quality, ilvl, _, _, _, _, _, _, sell =
    pcall(getter, itemID)
  if not ok then return nil end
  if safeIsSecret(name) or safeIsSecret(link) or safeIsSecret(quality)
    or safeIsSecret(sell) then
    return nil
  end
  if name == nil and link == nil and quality == nil then
    return nil
  end
  return {
    name = type(name) == "string" and name or nil,
    link = type(link) == "string" and link or nil,
    quality = num(quality),
    ilvl = num(ilvl) or 0,
    sell = num(sell) or 0,
  }
end

local LINK_QUALITY_COLOR = {
  ["9d9d9d"] = 0,
  ["ffffff"] = 1,
  ["1eff00"] = 2,
  ["0070dd"] = 3,
  ["a335ee"] = 4,
  ["ff8000"] = 5,
  ["e6cc80"] = 6,
}

local function inferQuality(info, itemLink, itemID)
  if info and type(info.quality) == "number" then
    return info.quality
  end
  local ci = rawget(_G, "C_Item")
  local byID = type(ci) == "table" and ci.GetItemQualityByID or nil
  if type(byID) == "function" and itemID then
    local ok, q = pcall(byID, itemID)
    if ok and not safeIsSecret(q) then
      local qn = num(q)
      if qn then return qn end
    end
  end
  if type(itemLink) == "string" then
    local hex = itemLink:lower():match("|cff(%x%x%x%x%x%x)")
    if hex and LINK_QUALITY_COLOR[hex] ~= nil then
      return LINK_QUALITY_COLOR[hex]
    end
  end
  return 0
end

--- The price source actually used for a session: the requested key when it
--- is available on this login, else the first available source (Auctionator
--- -> TSM keys -> VendorValue).
function O.EffectiveSourceKey(preferred)
  local ps = pkg.OnTheGrindPriceSources
  local key = preferred or O.Settings().priceSource or "Auctionator"
  if type(ps) ~= "table" then return "VendorValue" end
  for _, def in ipairs(ps.SOURCES or {}) do
    if def.key == key and ps.IsAvailable(def) then return key end
  end
  local avail = ps.Available()
  if #avail > 0 then return avail[1].key end
  return "VendorValue"
end

-- ── Session lifecycle ─────────────────────────────────────────────────────
O.current = nil

local function prepareSession()
  local mapID, zoneName = currentMapID()
  local settings = O.Settings()
  return {
    start = now(),
    mapID = mapID,
    zoneName = zoneName or "Unknown",
    player = playerLabel(),
    settings = {
      priceSource = settings.priceSource or "Auctionator",
      qualityFilter = tonumber(settings.qualityFilter) or 1,
    },
    loot = {},
    liv = 0,
    currencyLooted = 0,
    itemCount = 0,       -- sum of quantities (the UI's "Items Looted")
    paused = false,
    pauseStart = nil,
    pauseTotal = 0,
  }
end

function O.GetSession() return O.current end

function O.IsRunning() return O.current ~= nil end

function O.IsPaused() return O.current ~= nil and O.current.paused == true end

function O.Start()
  if O.current then return false end
  O.current = prepareSession()
  say("On the Grind: session started.")
  refreshWindow()
  return true
end

function O.Pause()
  local s = O.current
  if not s or s.paused then return false end
  s.paused = true
  s.pauseStart = now()
  refreshWindow()
  O.CheckpointSession()
  return true
end

function O.Resume()
  local s = O.current
  if not s or not s.paused then return false end
  local t = now()
  local ps = s.pauseStart or t
  s.pauseTotal = (s.pauseTotal or 0) + math.max(0, t - ps)
  s.pauseStart = nil
  s.paused = false
  refreshWindow()
  O.CheckpointSession()
  return true
end

function O.TogglePause()
  if not O.current then return false end
  if O.current.paused then return O.Resume() end
  return O.Pause()
end

--- Seconds of tracked time: wall time since start minus every pause. While
--- paused the clock stands still at the pause moment (LAR's formula).
function O.Duration()
  local s = O.current
  if not s then return 0 end
  local t = now()
  local endT = s.paused and (s.pauseStart or t) or t
  local d = endT - (s.start or endT) - (s.pauseTotal or 0)
  if d < 0 then d = 0 end
  return d
end

--- Copper per hour for the session's item value (LAR: value / delta * 3600,
--- guarded against zero value / zero duration / a sub-1 copper-per-second
--- rate, which would print `0c/h`).
function O.GoldPerHour()
  local s = O.current
  if not s then return 0 end
  local value = s.liv or 0
  local d = O.Duration()
  if value <= 0 or d <= 0 then return 0 end
  local rate = value / d
  if rate < 1 then return 0 end
  return math.floor(rate * 3600)
end

-- ── History ───────────────────────────────────────────────────────────────
--- Deep copy of one loot entry (bonusIds/modifiers arrays included) so a live
--- reprice never rewrites a saved record and a checkpoint never shares tables
--- with the running session.
local function copyEntry(e)
  if type(e) ~= "table" then return nil end
  local bonusIds, modifiers = {}, {}
  for j, v in ipairs(e.bonusIds or {}) do bonusIds[j] = v end
  for j, v in ipairs(e.modifiers or {}) do modifiers[j] = v end
  return {
    itemID = e.itemID,
    itemLink = e.itemLink,
    itemName = e.itemName,
    itemLevel = e.itemLevel,
    quality = e.quality,
    quantity = e.quantity,
    unitValue = e.unitValue,
    value = e.value,
    time = e.time,
    source = e.source,
    bonusIds = bonusIds,
    modifiers = modifiers,
  }
end

local function copyLoot(loot)
  local out = {}
  for i, e in ipairs(loot or {}) do out[i] = copyEntry(e) end
  return out
end

local function copySession(s)
  return {
    sessionID = s.sessionID,
    start = s.start,
    mapID = s.mapID,
    zoneName = s.zoneName,
    player = s.player,
    settings = {
      priceSource = s.settings and s.settings.priceSource or "Auctionator",
      qualityFilter = s.settings and tonumber(s.settings.qualityFilter) or 1,
    },
    loot = copyLoot(s.loot),
    liv = s.liv or 0,
    currencyLooted = s.currencyLooted or 0,
    itemCount = s.itemCount or 0,
    paused = s.paused == true,
    pauseStart = s.pauseStart,
    pauseTotal = s.pauseTotal or 0,
  }
end

-- ── Checkpoint slots (per character) ─────────────────────────────────────
-- Checkpoints are PER CHARACTER. OnTheGrindDB is an account-wide store,
-- and the original single shared slot carried one character's live
-- session onto the next character who logged in (owner's in-game find,
-- Dec 16, 2026: a hunter's farming session restored on his paladin).
-- Slots are keyed by the session's stamped player label. A checkpoint
-- whose owner cannot be named (empty label) is never written or read:
-- an unattributable session is dropped rather than shown to the wrong
-- character. The pre-fix single slot (hist.current) is migrated on
-- first touch — a legacy checkpoint moves into its stamped owner's
-- slot untouched, and an unstamped one is discarded.
local function checkpointSlots(hist)
  if type(hist.checkpoints) ~= "table" then hist.checkpoints = {} end
  if type(hist.current) == "table" then
    local legacy = hist.current
    hist.current = nil
    if type(legacy.player) == "string" and legacy.player ~= "" then
      hist.checkpoints[legacy.player] = legacy
    end
  end
  return hist.checkpoints
end

local function readCheckpoint(hist, player)
  if type(player) ~= "string" or player == "" then return nil end
  return checkpointSlots(hist)[player]
end

local function writeCheckpoint(hist, player, cp)
  if type(player) ~= "string" or player == "" then return end
  checkpointSlots(hist)[player] = cp
end

--- Save the running session to OnTheGrindDB. A session with no loot and no
--- value is not saved (LAR's rule). Re-saving the same session updates its
--- record in place (dedupe by stable sessionID so two distinct sessions
--- started in the same second never collide). This is the archive path for
--- an ENDED session: the live checkpoint is cleared with it, so a session
--- is never both live and history.
function O.SaveSession()
  local s = O.current
  if not s then return nil end
  local loot = s.loot or {}
  if #loot == 0 and (s.liv or 0) == 0 and (s.currencyLooted or 0) == 0 then return nil end

  local hist = O.History()
  local endTime = now()
  local startTime = s.start or endTime

  local existingIndex, existingRecord
  if s.sessionID ~= nil then
    for i, rec in ipairs(hist.sessions) do
      if type(rec) == "table" and rec.id == s.sessionID then
        existingIndex, existingRecord = i, rec
        break
      end
    end
  end

  local id = existingRecord and existingRecord.id or (s.sessionID or hist.nextSessionID or 1)
  s.sessionID = id
  -- Entries are copied, not shared: a later live reprice of the open session
  -- must never rewrite a saved history record's values.
  local lootCopy = copyLoot(loot)

  local record = {
    id = id,
    name = existingRecord and existingRecord.name or ("Session " .. tostring(id)),
    startTime = startTime,
    endTime = endTime,
    duration = O.Duration(),
    zoneName = s.zoneName or "Unknown",
    mapID = s.mapID,
    player = s.player or "",
    totalValue = s.liv or 0,
    itemCount = #loot,
    totalQuantity = s.itemCount or 0,
    currencyLooted = s.currencyLooted or 0,
    settings = {
      priceSource = s.settings and s.settings.priceSource or "Unknown",
      qualityFilter = s.settings and s.settings.qualityFilter or 1,
    },
    priceSource = s.settings and s.settings.priceSource or "Unknown",
    qualityFilter = s.settings and s.settings.qualityFilter or 1,
    loot = lootCopy,
  }

  if existingIndex then
    hist.sessions[existingIndex] = record
  else
    hist.sessions[#hist.sessions + 1] = record
    if id + 1 > (hist.nextSessionID or 1) then
      hist.nextSessionID = id + 1
    end
    -- M-04d: keep the newest O.MAX_SESSIONS records only; dropping the
    -- oldest never touches nextSessionID, so ids stay monotonic.
    -- #486 note 5: one-pass compaction — the table.remove(sessions, 1)
    -- loop shifted the whole array once per dropped record (801 shifts
    -- for a 1,001-row history), a visible hitch on a big save.
    local cap = tonumber(O.MAX_SESSIONS) or 200
    if cap >= 1 then
      local total = #hist.sessions
      if total > cap then
        local excess = total - cap
        for i = 1, cap do
          hist.sessions[i] = hist.sessions[excess + i]
        end
        for i = cap + 1, total do
          hist.sessions[i] = nil
        end
      end
    end
  end
  -- The session is now history; it must not also survive as a live checkpoint.
  writeCheckpoint(hist, s.player, nil)
  return record
end

--- Save the running session and begin a fresh one immediately (the New
--- Session button). The ended session is archived once and its checkpoint is
--- cleared; the new empty session writes no checkpoint until it loots.
function O.New()
  if O.current then O.SaveSession() end
  local hist = O.History()
  writeCheckpoint(hist, playerLabel(), nil)
  O.current = prepareSession()
  refreshWindow()
  return O.current
end

-- ── Live-session checkpoint (/reload survival) ────────────────────────────
--- Is the floating window visible right now? Used to restore the window with
--- the session after a reload.
local function windowShownNow()
  local w = pkg.OnTheGrindWindow
  if type(w) == "table" and type(w.IsShown) == "function" then
    local ok, shown = pcall(w.IsShown)
    if ok and shown == true then return true end
  end
  return false
end

--- Persist the live session in its owner's checkpoint slot, separately
--- from history. Written on every loot event and on PLAYER_LOGOUT (which
--- now checkpoints instead of archiving). A session with no loot and no
--- value clears its owner's slot; an ended/archived session clears it
--- via SaveSession. Only the owner's own slot is ever touched.
function O.CheckpointSession()
  local hist = O.History()
  local s = O.current
  if not s or (#(s.loot or {}) == 0 and (s.liv or 0) == 0 and (s.currencyLooted or 0) == 0) then
    writeCheckpoint(hist, s and s.player or playerLabel(), nil)
    return false
  end
  local cp = copySession(s)
  cp.checkpointAt = now()
  cp.windowShown = windowShownNow()
  writeCheckpoint(hist, s.player, cp)
  return true
end

--- Restore a checkpointed session as the live session (called from Enable on
--- load). The offline gap counts as paused: a running session folds the time
--- between checkpoint and now into pauseTotal so gold/hr is not diluted; a
--- session paused at logout stays frozen at its pause moment. The window comes
--- back in the state it was saved in (shown -> shown; hidden -> hidden;
--- collapsed is the persisted setting and applies on refresh).
function O.RestoreSession()
  local hist = O.History()
  local me = playerLabel()
  local cp = readCheckpoint(hist, me)
  if type(cp) ~= "table" then return false end
  if O.current then return false end
  if type(cp.start) ~= "number" then
    writeCheckpoint(hist, me, nil)
    return false
  end

  local s = copySession(cp)
  local t = now()
  local savedAt = tonumber(cp.checkpointAt) or t
  if s.paused then
    -- Stay frozen at the pause moment. A missing pauseStart falls back to the
    -- save time so Resume() still folds the offline gap into pauseTotal.
    if type(s.pauseStart) ~= "number" then s.pauseStart = savedAt end
  else
    local gap = t - savedAt
    if gap > 0 then
      s.pauseTotal = (tonumber(s.pauseTotal) or 0) + gap
    end
  end
  O.current = s

  if cp.windowShown == true then
    local w = pkg.OnTheGrindWindow
    if type(w) == "table" and type(w.Open) == "function" then
      pcall(w.Open)
    end
  end
  return true
end

-- ── Loot processing (LAR pipeline: filter -> price -> value -> ledger) ────
--- The one pricing rule, shared by loot intake and a live reprice: ask the
--- session's effective source, then LAR's fallback — a source with no price
--- for a non-poor item falls back to the Blizzard vendor sell price. Always a
--- non-negative integer number of copper.
local function priceFor(itemID, quality, info, sourceKey)
  local ps = pkg.OnTheGrindPriceSources
  local unit = 0
  if type(ps) == "table" and type(ps.GetValue) == "function" then
    unit = ps.GetValue(itemID, sourceKey) or 0
  end
  if unit <= 0 and (tonumber(quality) or 0) > 0 then
    unit = (info and info.sell) or 0
    if unit <= 0 and type(ps) == "table" and type(ps.VendorValue) == "function" then
      unit = ps.VendorValue(itemID) or 0
    end
  end
  if unit < 0 then unit = 0 end
  return math.floor(unit)
end

--- The one loot entry point every loot source funnels into. `source` is nil
--- for the player's own loot or a label ("Profession" for crafts).
function O.HandleItemLooted(itemLink, itemID, quantity, source)
  local s = O.current
  if not s then return false end
  if safeIsSecret(itemLink) or safeIsSecret(itemID) or safeIsSecret(quantity) then
    return false
  end

  itemID = tonumber(itemID)
  if not itemID and type(itemLink) == "string" then
    itemID = tonumber(itemLink:match("|Hitem:(%d+):"))
  end
  if not itemID or itemID <= 0 then return false end

  quantity = num(quantity) or 1
  if quantity < 1 then quantity = 1 end
  quantity = math.floor(quantity)

  local info = getItemInfo(itemID)
  local quality = inferQuality(info, itemLink, itemID)

  local settings = O.Settings()
  local qFilter = tonumber(settings.qualityFilter) or 1
  if quality < qFilter then return false end

  if O.BLACKLIST[tostring(itemID)] then return false end

  if settings.ignoreRandomEnchants and info and info.link then
    itemLink = info.link
  end

  local sourceKey = O.EffectiveSourceKey(s.settings and s.settings.priceSource)
  local unit = priceFor(itemID, quality, info, sourceKey)
  -- Unsellable rule (owner's in-game test): a drop with no market price AND no
  -- vendor price — quest items and the like — is not part of the ledger at
  -- all: no entry, no Items Looted increment, no value. An item the chosen
  -- source can price stays recorded even with a 0 vendor price (it can sell).
  if unit <= 0 and ((info and info.sell) or 0) <= 0 then
    return false
  end
  local value = unit * quantity

  local parsed = O.ParseItemLink(itemLink)
  local name = (info and info.name) or (parsed and parsed.itemName ~= "" and parsed.itemName)
    or (type(itemLink) == "string" and itemLink:match("|h%[(.-)%]|h"))
    or ("item " .. tostring(itemID))

  local entry = {
    itemID = itemID,
    itemLink = type(itemLink) == "string" and itemLink or "",
    itemName = name,
    itemLevel = (info and info.ilvl) or 0,
    quality = quality,
    quantity = quantity,
    unitValue = unit,
    value = value,
    time = now(),
    source = source,
    bonusIds = (parsed and parsed.bonusIds) or {},
    modifiers = (parsed and parsed.modifiers) or {},
  }

  s.loot[#s.loot + 1] = entry
  s.itemCount = (s.itemCount or 0) + quantity
  s.liv = (s.liv or 0) + value

  refreshWindow()
  O.CheckpointSession()
  return true
end

-- Loot chat patterns built from the client's own LOOT_ITEM_SELF* strings, so
-- a localised client works without a second grammar (LAR's approach).
O._patSingle = nil
O._patMulti = nil
local function buildLootPattern(tmpl)
  local escaped = escapePattern(tmpl)
  return (escaped:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)"))
end

local function ensureLootPatterns()
  local single = rawget(_G, "LOOT_ITEM_SELF")
  local multi = rawget(_G, "LOOT_ITEM_SELF_MULTIPLE")
  if type(single) == "string" and single ~= "" then
    O._patSingle = buildLootPattern(single)
  end
  if type(multi) == "string" and multi ~= "" then
    O._patMulti = buildLootPattern(multi)
  end
end

--- A CHAT_MSG_LOOT line: multi-item form first (it carries a count), then
--- the single-item form.
function O.HandleLootMessage(msg)
  if safeIsSecret(msg) or type(msg) ~= "string" then return false end
  ensureLootPatterns()
  if O._patMulti then
    local ok, link, qty = pcall(string.match, msg, O._patMulti)
    if ok and type(link) == "string" and link ~= "" then
      return O.HandleItemLooted(link, link:match("|Hitem:(%d+):"), tonumber(qty) or 1)
    end
  end
  if O._patSingle then
    local ok, link = pcall(string.match, msg, O._patSingle)
    if ok and type(link) == "string" and link ~= "" then
      return O.HandleItemLooted(link, link:match("|Hitem:(%d+):"), 1)
    end
  end
  return false
end

--- A CHAT_MSG_MONEY line: adds the parsed copper to the session's currency
--- counter (the separate "Currency Looted" stat row, as in LAR).
function O.HandleMoneyMessage(msg)
  local s = O.current
  if not s or safeIsSecret(msg) or type(msg) ~= "string" then return false end
  local copper = O.StringToMoney(msg)
  if copper <= 0 then return false end
  s.currencyLooted = (s.currencyLooted or 0) + copper
  refreshWindow()
  O.CheckpointSession()
  return true
end

-- ── Live price-source switch ──────────────────────────────────────────────
--- The price source setting changed while a session is open: the session
--- adopts the new source and every loot entry is re-valued by the same rule
--- that admitted it (priceFor: effective source -> vendor fallback). Entries
--- keep their quantity, time, link and provenance; the quality filter and
--- blacklist are intake rules and are NOT re-applied. History is never
--- touched. No open session -> false, nothing changes.
function O.RepriceSession(preferredKey)
  local s = O.current
  if not s then return false end
  local settings = O.Settings()
  local key = preferredKey or settings.priceSource
  local effective = O.EffectiveSourceKey(key)
  s.settings = s.settings or {}
  s.settings.priceSource = key

  local liv = 0
  for _, e in ipairs(s.loot or {}) do
    local info = getItemInfo(e.itemID)
    local quality = e.quality or (info and info.quality) or 0
    local unit = priceFor(e.itemID, quality, info, effective)
    e.unitValue = unit
    e.value = unit * (tonumber(e.quantity) or 1)
    liv = liv + e.value
  end
  s.liv = liv

  local ps = pkg.OnTheGrindPriceSources
  local label = (type(ps) == "table" and type(ps.Label) == "function"
    and ps.Label(effective)) or effective
  say(("On the Grind: price source now %s — session repriced."):format(label))
  refreshWindow()
  O.CheckpointSession()
  return true
end

-- ── Read models for the window and tests ──────────────────────────────────
--- The rows the loot list shows: ONE stacked row per distinct item — the
--- total count looted and the summed value — in both views (owner request,
--- Dec 26, 2026: "we need to have similar items stack in the list").
--- Order: detail view = most recent activity first (a re-looted item's
--- stack grows and its row moves back to the top, where a new row would
--- land today); summary view = total value, desc. The header totals keep
--- counting the raw loot entries (itemCount / liv) — this is display
--- grouping only. Returns (rows, totalEntryCount).
function O.ViewRows(limit)
  local s = O.current
  local out = {}
  if not s then return out, 0 end
  local n = tonumber(limit) or tonumber(O.Settings().listRows) or 8
  local loot = s.loot or {}
  local agg, order = {}, {}
  for i, e in ipairs(loot) do
    local key = e.itemID
    local a = agg[key]
    if not a then
      a = {
        itemID = e.itemID, itemName = e.itemName, quality = e.quality,
        quantity = 0, value = 0, itemLink = e.itemLink, summary = true,
      }
      agg[key] = a
      order[#order + 1] = key
    end
    if e.itemName ~= nil then a.itemName = e.itemName end
    if e.quality ~= nil then a.quality = e.quality end
    if type(e.itemLink) == "string" and e.itemLink ~= "" then a.itemLink = e.itemLink end
    a.quantity = a.quantity + (e.quantity or 0)
    a.value = a.value + (e.value or 0)
    a.lastIndex = i
  end
  for _, k in ipairs(order) do out[#out + 1] = agg[k] end
  if O.Settings().summaryMode then
    table.sort(out, function(a, b)
      if a.value == b.value then
        return tostring(a.itemName or "") < tostring(b.itemName or "")
      end
      return a.value > b.value
    end)
  else
    table.sort(out, function(a, b)
      if a.lastIndex == b.lastIndex then
        return tostring(a.itemName or "") < tostring(b.itemName or "")
      end
      return (a.lastIndex or 0) > (b.lastIndex or 0)
    end)
  end
  while #out > n do out[#out] = nil end
  return out, #loot
end

--- Everything the window paints, in one table.
function O.State()
  local s = O.current
  local settings = O.Settings()
  local ps = pkg.OnTheGrindPriceSources
  local key = O.EffectiveSourceKey(settings.priceSource)
  return {
    running = s ~= nil,
    paused = s ~= nil and s.paused == true,
    value = s and (s.liv or 0) or 0,
    currencyLooted = s and (s.currencyLooted or 0) or 0,
    itemCount = s and (s.itemCount or 0) or 0,
    gph = O.GoldPerHour(),
    duration = O.Duration(),
    zoneName = s and s.zoneName or nil,
    summaryMode = settings.summaryMode == true,
    collapsed = settings.collapsed == true,
    priceSource = key,
    priceLabel = (type(ps) == "table" and type(ps.Label) == "function"
      and ps.Label(key)) or key,
    qualityFilter = tonumber(settings.qualityFilter) or 1,
  }
end

-- ── Events ────────────────────────────────────────────────────────────────
local onEvent = function(_, event, arg1)
  if event == "CHAT_MSG_LOOT" then
    O.HandleLootMessage(arg1)
  elseif event == "CHAT_MSG_MONEY" then
    O.HandleMoneyMessage(arg1)
  elseif event == "TRADE_SKILL_ITEM_CRAFTED_RESULT" then
    if O.Settings().trackCrafts and O.current and not safeIsSecret(arg1)
      and type(arg1) == "table" then
      local link = arg1.hyperlink
      local rawQty = arg1.quantity
      if not safeIsSecret(link) and not safeIsSecret(rawQty) then
        local qty = num(rawQty) or 1
        if type(link) == "string" and link ~= "" then
          O.HandleItemLooted(link, link:match("|Hitem:(%d+):"), qty, "Profession")
        end
      end
    end
  elseif event == "PLAYER_LOGOUT" then
    -- Checkpoint, NOT archive: a /reload mid-farm must not end the session.
    O.CheckpointSession()
  end
end

-- ── Slash command ─────────────────────────────────────────────────────────
function O.Slash(msg)
  local arg = tostring(msg or ""):match("^%s*(.-)%s*$"):lower()
  local win = pkg.OnTheGrindWindow
  if arg == "" or arg == "toggle" then
    if type(win) == "table" and type(win.Toggle) == "function" then win.Toggle() end
  elseif arg == "show" then
    if type(win) == "table" and type(win.Open) == "function" then win.Open() end
  elseif arg == "hide" then
    if type(win) == "table" and type(win.Close) == "function" then win.Close() end
  elseif arg == "start" then
    O.Start()
    if type(win) == "table" and type(win.Open) == "function" then win.Open() end
  elseif arg == "pause" then
    O.TogglePause()
  elseif arg == "new" then
    O.New()
    if type(win) == "table" and type(win.Open) == "function" then win.Open() end
  elseif arg == "collapse" then
    local s = O.Settings()
    s.collapsed = not s.collapsed
    refreshWindow()
  elseif arg == "status" then
    local st = O.State()
    say(("On the Grind: %s — %s, %s/hr, %d item(s), %s")
      :format(st.running and (st.paused and "paused" or "running") or "idle",
        O.FormatMoney(st.value), O.FormatMoney(st.gph), st.itemCount,
        st.priceLabel))
  else
    say("On the Grind: /otg [start|pause|new|show|hide|collapse|status]")
  end
end

-- ── Enable (called by pkg.EnableModules when the module is on) ────────────
function O.Enable()
  O.Settings()
  O.History()

  if not O._events then
    local cf = rawget(_G, "CreateFrame")
    if type(cf) == "function" then
      local ok, f = pcall(cf, "Frame")
      if ok and type(f) == "table" then
        O._events = f
        if type(f.RegisterEvent) == "function" then
          for _, ev in ipairs({
            "CHAT_MSG_LOOT", "CHAT_MSG_MONEY",
            "TRADE_SKILL_ITEM_CRAFTED_RESULT", "PLAYER_LOGOUT",
          }) do
            pcall(f.RegisterEvent, f, ev)
          end
        end
        if type(f.SetScript) == "function" then
          pcall(f.SetScript, f, "OnEvent", onEvent)
        end
      end
    end
  end

  -- Through pkg.ClaimSlashToken when the pack engine is loaded, so a
  -- foreign /otg claim withdraws the alias with a chat line instead of
  -- clobbering it; the raw write below is only the engine-loaded-alone
  -- fallback (SLASH_ONTHEGRIND1 = "/otg" stays as the inventory literal
  -- tests/slash_retirement_spec.lua scans for).
  if type(pkg.ClaimSlashToken) == "function" then
    pkg.ClaimSlashToken("ONTHEGRIND", "/otg", O.Slash,
      "Disable the other addon's /otg and /reload to restore it.")
  else
    SLASH_ONTHEGRIND1 = "/otg"
    local list = rawget(_G, "SlashCmdList")
    if type(list) == "table" then
      list.ONTHEGRIND = O.Slash
    end
  end

  -- A /reload mid-farm must bring the session (and a shown window) back.
  O.RestoreSession()
  return true
end
