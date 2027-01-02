-- MightiePack / Modules / Whispers / Core.lua
--
-- The Whispers module runtime (P1a engine; Window.lua is P1b). Spec §3 / §5 /
-- §6 / §9 / §14 / §15 / §16 / §20.
--
-- `Enable(def)` is the module's single init point (pkg.RegisterModule in
-- Modules.lua). Sequence, in order (§5):
--   1. standalone guard — the standalone WhisperMessenger folder present, or
--      detection unknown => def.inert = true, print, return false. Nothing else
--      runs: no store, no event frame. The guard enumerates installed addons
--      (never IsAddOnLoaded — MightiePack loads before WhisperMessenger).
--   2. corruption guards on BOTH SavedVariables (keep the bad value under
--      `_corrupt`, print once, reset).
--   3. seed stores + fill settings defaults (fill-only-nil).
--   4. build the runtime `rt` (§6) — store.conversations IS the saved table.
--   5. one Store.ExpireAll.
--   6. register the event frame; 7. register /mpw; 8. Filters.Sync().
--
-- A5: the SavedVariables are MightiePackWhisperDB / MightiePackWhisperCharDB.
-- A8: sound coupling — with hideFromDefaultChat on, playSoundOnWhisper
--     defaults ON (an explicit saved false still wins; see
--     EffectivePlaySoundOnWhisper).
-- A4: no queued state, no lock predicate — only the combat guard on auto-open
--     (rt.isChatLocked).

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Identity = W.Identity
local Store = W.Store
local Ingest = W.Ingest
local Filters = W.Filters

-- ── Settings (§5 / §9) ──────────────────────────────────────────────────────
-- D1: hideFromDefaultChat defaults OFF — P1 must not change how whispers look
-- in default chat on first login. The module itself defaults ON in Pack
-- Settings (pkg.moduleDefaults in Core.lua).
W.SETTINGS_DEFAULTS = {
  hideFromDefaultChat = false,
  maxMessagesPerConversation = 200,
  maxConversations = 100,
  maxThreads = 50,          -- Card 4: the group/channel thread bucket cap (Q3)
  messageMaxAge = 2592000,       -- 30 days
  conversationMaxAge = 2592000,  -- 30 days
  autoOpenIncoming = false,
  autoOpenOutgoing = false,
  playSoundOnWhisper = false,    -- base default; A8 coupling via EffectivePlaySoundOnWhisper
  playSoundOnSend = false,
  flashTaskbarOnWhisper = true,
  incomingSound = "ping",
  sentSound = "chime",
  -- MightiePack comm channel (Comm.lua, Dec 28 2026): the two behaviour
  -- toggles the original carries. On by default (the original's own defaults);
  -- OFF means nothing is sent on the channel for that feature.
  trueSeenReceipts = true,       -- send + show true Seen receipts for pack peers
  typingIndicators = true,       -- send + show "typing…" for pack peers
  -- Bundle A-2 (Who.lua): the original's "Look up players with /who" gate.
  -- ON by default (a missing saved key counts as on, exactly as the original's
  -- WhoLookup.SetEnabled(settings.whoLookups ~= false) does); off = no /who
  -- query ever goes out.
  whoLookups = true,
  -- Bundle B (parity Card 6): behaviour toggles. escClosesWindow and
  -- showPlayerLevels default ON so a fresh save keeps the header level
  -- and gains the one-key close; the rest default OFF (lock / hide on
  -- combat / dim / auto-focus / deselect are opt-ins).
  escClosesWindow = true,
  lockWindowPosition = false,
  hideOnCombat = false,
  dimWhenMoving = false,
  autoFocusChatInput = false,
  deselectAfterSend = false,
  showPlayerLevels = true,
}

-- Fill order for the keys that are actually written at Enable. playSoundOnWhisper
-- is deliberately NOT filled: nil means "use the A8 default", and a saved
-- false is an explicit choice that wins.
W.SETTINGS_FILL_KEYS = {
  "hideFromDefaultChat",
  "maxMessagesPerConversation",
  "maxConversations",
  "maxThreads",
  "messageMaxAge",
  "conversationMaxAge",
  "autoOpenIncoming",
  "autoOpenOutgoing",
  "playSoundOnSend",
  "flashTaskbarOnWhisper",
  "incomingSound",
  "sentSound",
  "trueSeenReceipts",
  "typingIndicators",
  "whoLookups",
  -- Bundle B behaviour toggles.
  "escClosesWindow",
  "lockWindowPosition",
  "hideOnCombat",
  "dimWhenMoving",
  "autoFocusChatInput",
  "deselectAfterSend",
  "showPlayerLevels",
}

function W.FillSettingsDefaults(settings)
  -- IMP-03 migration: the incoming-whisper sound key was renamed
  -- requestSound -> incomingSound. Carry an old save's value over, then
  -- clear the legacy key so it cannot shadow the new one.
  if settings.incomingSound == nil and settings.requestSound ~= nil then
    settings.incomingSound = settings.requestSound
  end
  settings.requestSound = nil
  for _, key in ipairs(W.SETTINGS_FILL_KEYS) do
    if settings[key] == nil then
      settings[key] = W.SETTINGS_DEFAULTS[key]
    end
  end
  return settings
end

-- A8 — effective playSoundOnWhisper:
--   explicit saved value always wins;
--   nil => true when hideFromDefaultChat is on (Blizzard's ding is suppressed
--          in that mode, so the module's own sound is the only cue), else false.
function W.EffectivePlaySoundOnWhisper(settings)
  if type(settings) ~= "table" then
    return false
  end
  if settings.playSoundOnWhisper ~= nil then
    return settings.playSoundOnWhisper == true
  end
  return settings.hideFromDefaultChat == true
end

-- ── Settings write path — the Pack Settings page and /mpw (W-03) ────────────
-- Pack doctrine: user-facing settings live on the pack Settings page. The
-- page writes the ONE settings table the engine reads
-- (MightiePackWhisperDB.settings) through these setters — never a second
-- store — and each setter applies the same live effect the slash command
-- does, so a change from the page behaves exactly like one from /mpw and
-- nothing waits for a reload.
--
-- The storage caps (maxMessagesPerConversation, maxConversations) and the
-- sound ids (incomingSound, sentSound) are deliberately NOT on this list:
-- the caps are tuning constants, not settings.
W.USER_SETTINGS = {
  "hideFromDefaultChat",
  "autoOpenIncoming",
  "autoOpenOutgoing",
  "playSoundOnWhisper",
  "playSoundOnSend",
  "flashTaskbarOnWhisper",
  -- The comm-channel behaviour toggles (Comm.lua): both are real settings the
  -- Pack Settings page writes through SetUserSetting, and Comm reads them live.
  "trueSeenReceipts",
  "typingIndicators",
  -- Bundle A-2: the /who lookup gate (Who.lua reads it live on every lookup).
  "whoLookups",
  -- Bundle B (parity Card 6): behaviour toggles, read live by Window.lua.
  "escClosesWindow",
  "lockWindowPosition",
  "hideOnCombat",
  "dimWhenMoving",
  "autoFocusChatInput",
  "deselectAfterSend",
  "showPlayerLevels",
}

W.DAY_SECONDS = 86400

-- The settings table the engine reads: rt's account store when one is given
-- (or running), else the account SavedVariable. nil when no store exists.
function W.ActiveSettings(rt)
  local account = type(rt) == "table" and rt.accountState or nil
  if type(account) ~= "table" and type(W.runtime) == "table" then
    account = W.runtime.accountState
  end
  if type(account) ~= "table" then
    account = rawget(_G, "MightiePackWhisperDB")
  end
  if type(account) ~= "table" then
    return nil
  end
  if type(account.settings) ~= "table" then
    account.settings = {}
  end
  return account.settings
end

-- The page re-reads what it shows when a setting changes underneath it (a
-- /mpw command, or its own write). Options.lua supplies the function; a
-- harness that loads the engine alone has none.
function W.NotifySettingsChanged()
  if type(pkg.SyncOptionsRows) == "function" then
    pcall(pkg.SyncOptionsRows)
  end
end

-- Writes one user-facing flag and returns the saved value. Keys outside
-- W.USER_SETTINGS are refused.
function W.SetUserSetting(key, on)
  local allowed = false
  for _, name in ipairs(W.USER_SETTINGS) do
    if name == key then
      allowed = true
      break
    end
  end
  if not allowed then
    return nil
  end
  if key == "hideFromDefaultChat" then
    return W.SetHideFromDefaultChat(W.runtime, on)
  end
  local settings = W.ActiveSettings()
  if type(settings) ~= "table" then
    return nil
  end
  -- Explicit true/false, always: playSoundOnWhisper's nil means "the A8
  -- default", and a choice made on the page is a choice, not a default.
  settings[key] = on and true or false
  W.NotifySettingsChanged()
  -- Repaint an open window live (e.g. showPlayerLevels on the header):
  -- the options-page write must not need a second call. Window.lua binds
  -- refreshWindow / scheduleRefresh onto W.runtime at build; guard nil
  -- for the headless harness, where neither exists yet.
  local runtime = W.runtime
  if type(runtime) == "table" then
    if type(runtime.refreshWindow) == "function" then
      runtime.refreshWindow()
    elseif type(runtime.scheduleRefresh) == "function" then
      runtime.scheduleRefresh("settings")
    end
  end
  return settings[key]
end

-- ── Quick replies (composer extras) ─────────────────────────────────────────
-- Up to ten saved lines, account-wide, in the ONE settings table
-- (MightiePackWhisperDB.settings.quickReplies — a plain array of strings,
-- in display order). No fill default: nil means no quick replies, and an
-- old save reads the same. Sanitize is the one writer shape: every entry
-- is trimmed, blanks and non-strings drop, and the list clamps to ten, so
-- a hand-edited save can never grow the composer menu past the cap.
W.QUICK_REPLY_MAX = 10

function W.SanitizeQuickReplies(list)
  local out = {}
  if type(list) ~= "table" then
    return out
  end
  for _, entry in ipairs(list) do
    if type(entry) == "string" then
      local trimmed = string.match(entry, "^%s*(.-)%s*$") or ""
      if trimmed ~= "" then
        out[#out + 1] = trimmed
        if #out >= W.QUICK_REPLY_MAX then
          break
        end
      end
    end
  end
  return out
end

function W.QuickReplies(rt)
  local settings = W.ActiveSettings(rt)
  if type(settings) ~= "table" then
    return {}
  end
  return W.SanitizeQuickReplies(settings.quickReplies)
end

-- Replace the saved list with the sanitized form; returns the stored list.
function W.SetQuickReplies(list, rt)
  local settings = W.ActiveSettings(rt)
  if type(settings) ~= "table" then
    return nil
  end
  settings.quickReplies = W.SanitizeQuickReplies(list)
  W.NotifySettingsChanged()
  return settings.quickReplies
end

-- Move the entry at `from` to `to` (1-based, clamped into the saved list);
-- false when either index names no entry. Order is the display order.
function W.MoveQuickReply(from, to, rt)
  local settings = W.ActiveSettings(rt)
  if type(settings) ~= "table" then
    return false
  end
  local list = W.SanitizeQuickReplies(settings.quickReplies)
  from, to = tonumber(from), tonumber(to)
  if from == nil or to == nil or from < 1 or to < 1 or from > #list or to > #list then
    return false
  end
  if from ~= to then
    local entry = list[from]
    table.remove(list, from)
    table.insert(list, to, entry)
    settings.quickReplies = list
    W.NotifySettingsChanged()
  end
  return true
end

-- Retention: the engine stores messageMaxAge and conversationMaxAge in
-- seconds; the page offers ONE days control that writes BOTH (the two age
-- fields answer the same question for a player — how long a whisper is
-- kept). "forever" is the module's own FOREVER_SECONDS.
local function retentionSeconds(days)
  if days == "forever" then
    return (W.Retention and W.Retention.FOREVER_SECONDS) or (100 * 365 * W.DAY_SECONDS)
  end
  days = tonumber(days)
  if days == nil or days ~= days or days == math.huge or days == -math.huge or days <= 0 then
    return nil
  end
  return math.floor(days * W.DAY_SECONDS + 0.5)
end

-- The days the saved settings state, or nil when the two age fields disagree
-- or are not numbers (a hand-edited store). "forever" for FOREVER_SECONDS.
function W.RetentionDays(settings)
  settings = type(settings) == "table" and settings or W.ActiveSettings()
  if type(settings) ~= "table" then
    return nil
  end
  local messageAge = tonumber(settings.messageMaxAge)
  local conversationAge = tonumber(settings.conversationMaxAge)
  if messageAge == nil or conversationAge == nil or messageAge ~= conversationAge then
    return nil
  end
  local forever = W.Retention and W.Retention.FOREVER_SECONDS or nil
  if forever ~= nil and messageAge >= forever then
    return "forever"
  end
  return messageAge / W.DAY_SECONDS
end

-- The running store snapshots the age limits into state.config at
-- BuildRuntime; this writes the settings table's values into it in place and
-- runs the expiry pass, so a new retention applies now, not at a reload.
-- Returns true when the running store was updated.
function W.ApplyRetention(rt)
  rt = type(rt) == "table" and rt or W.runtime
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return false
  end
  local settings = W.ActiveSettings(rt)
  local config = rt.store.config
  if type(settings) ~= "table" or type(config) ~= "table" then
    return false
  end
  config.messageMaxAge = tonumber(settings.messageMaxAge) or W.SETTINGS_DEFAULTS.messageMaxAge
  config.conversationMaxAge = tonumber(settings.conversationMaxAge) or W.SETTINGS_DEFAULTS.conversationMaxAge
  if type(Store) == "table" and type(Store.ExpireAll) == "function" then
    local now = type(rt.now) == "function" and rt.now() or nil
    Store.ExpireAll(rt.store, now)
  end
  return true
end

-- Returns the seconds written (both age fields), or nil for a value that is
-- not a positive number of days / "forever".
function W.SetRetentionDays(days)
  local seconds = retentionSeconds(days)
  if seconds == nil then
    return nil
  end
  local settings = W.ActiveSettings()
  if type(settings) ~= "table" then
    return nil
  end
  settings.messageMaxAge = seconds
  settings.conversationMaxAge = seconds
  W.ApplyRetention()
  W.NotifySettingsChanged()
  return seconds
end

-- ── The module's one clock read ─────────────────────────────────────────────
-- defaultNow() is the client-safe clock: time() on the WoW client (which has
-- no `os` table at all), os.time() only as the headless-spec fallback behind
-- the time() check. runtimeNow(rt) prefers the runtime's own injected clock
-- (rt.now — Store's clock, and the test seam) and falls back to defaultNow.
-- Defined here, above the first caller: a bare os.time() in the session stamp
-- (BuildRuntime) threw "attempt to index a nil value" on the client and took
-- W.Enable down with it, so the whole module never enabled.
local function defaultNow()
  if type(pkg.ClockNow) == "function" then return pkg.ClockNow() end
  local clock = rawget(_G, "time")
  if type(clock) == "function" then
    local ok, value = pcall(clock)
    if ok and type(value) == "number" then
      return value
    end
  end
  if type(os) == "table" and type(os.time) == "function" then
    local ok, value = pcall(os.time)
    if ok and type(value) == "number" then
      return value
    end
  end
  return 0
end

local function runtimeNow(rt)
  local now
  if type(rt) == "table" and type(rt.now) == "function" then
    now = rt.now()
  end
  if now == nil then
    now = defaultNow()
  end
  return now
end

-- ── Storage caps as settings (Bundle B, parity Card 6) ────────────────────
-- maxMessagesPerConversation (default 200) and maxConversations (default
-- 100) used to be tuning constants; the page now sets them. Each write is
-- clamped to a sane range, stored in the one settings table, copied into
-- the running store's config, and applied immediately (a StoreRetention
-- pass trims / evicts now, not at the next reload). Pinned conversations
-- are NOT exempt from the message trim (M-04d): they skip the
-- maxMessagesPerConversation trim and keep the generous 2000-line safety
-- cap instead (StoreRetention.PINNED_MAX_MESSAGES, overridable per store via
-- state.config.pinnedMaxMessages). They stay exempt from age expiry and
-- eviction.
W.CAP_RANGES = {
  maxMessagesPerConversation = { min = 10, max = 1000, default = 200 },
  maxConversations = { min = 10, max = 500, default = 100 },
}

function W.ApplyCaps(rt)
  rt = type(rt) == "table" and rt or W.runtime
  if type(rt) ~= "table" or type(rt.store) ~= "table" then
    return false
  end
  local settings = W.ActiveSettings(rt)
  local config = rt.store.config
  if type(settings) ~= "table" or type(config) ~= "table" then
    return false
  end
  for key, range in pairs(W.CAP_RANGES) do
    local value = tonumber(settings[key])
    if value == nil or value ~= value or value == math.huge or value == -math.huge then
      value = range.default
    end
    value = math.floor(math.min(range.max, math.max(range.min, value)))
    settings[key] = value
    config[key] = value
  end
  if type(Store) == "table" and type(Store.ApplyRetention) == "function" then
    local now = runtimeNow(rt)
    local protectedKey = type(rt.characterState) == "table"
      and rt.characterState.activeConversationKey or nil
    pcall(Store.ApplyRetention, rt.store, now, protectedKey)
  end
  return true
end

-- Writes one cap, clamped, and applies it without a reload. Returns the
-- stored (clamped) value, or nil for a key that is not a cap or a
-- non-numeric value.
function W.SetCap(key, value)
  local range = type(key) == "string" and W.CAP_RANGES[key] or nil
  if range == nil then
    return nil
  end
  local number = tonumber(value)
  if number == nil or number ~= number or number == math.huge or number == -math.huge then
    return nil
  end
  local settings = W.ActiveSettings()
  if type(settings) ~= "table" then
    return nil
  end
  settings[key] = math.floor(math.min(range.max, math.max(range.min, number)))
  W.ApplyCaps()
  W.NotifySettingsChanged()
  return settings[key]
end

-- Notification-sound choices (Bundle B): incomingSound (incoming) and
-- sentSound (sent) keep their existing keys and defaults; the page now
-- offers a choice from W.SOUND_IDS through this setter. Unknown keys
-- are refused, so a hand-edited value can never reach PlaySound.
function W.SetNotificationSound(which, key)
  local field = which == "incoming" and "incomingSound"
    or which == "sent" and "sentSound" or nil
  if field == nil or type(key) ~= "string" or W.SOUND_IDS[key] == nil then
    return nil
  end
  local settings = W.ActiveSettings()
  if type(settings) ~= "table" then
    return nil
  end
  settings[field] = key
  W.NotifySettingsChanged()
  return settings[field]
end

-- ── Character store defaults (§5) ───────────────────────────────────────────
W.CHARACTER_DEFAULTS = {
  window = {
    anchorPoint = "CENTER", relativePoint = "CENTER", x = 0, y = 0,
    -- Layout B (Dec 28 2026): the window is a ~420px conversation column with
    -- a <=220px collapsible contacts rail. `width` is the OPEN-rail width
    -- (COLUMN_WIDTH 420 + RAIL_WIDTH 220 + RAIL_DIVIDER 1 = 641), the fresh
    -- character's rail state, so the fallback can never lay out a 420 frame
    -- carrying an open rail. `railOpen` and `layoutVersion` are NOT seeded
    -- here: Win.NormalizeWindowState is the only writer of those, and it runs
    -- at Enable step 3a on the RAW saved table BEFORE this fill (a default
    -- that filled them would read as the player's own saved state and the
    -- migration would never fire). contactsWidth / contactsCollapsed are gone
    -- — the rail's width is a constant now.
    width = 760, height = 520,
    minimized = false,
  },
  -- Standalone floating launcher orb (40x40, draggable, position saved):
  -- anchored bottom-right by default; a dragged position always wins.
  icon = { anchorPoint = "BOTTOMRIGHT", relativePoint = "BOTTOMRIGHT", x = -24, y = 24 },
}

function W.FillCharacterDefaults(character)
  character.window = type(character.window) == "table" and character.window or {}
  for key, value in pairs(W.CHARACTER_DEFAULTS.window) do
    if character.window[key] == nil then
      character.window[key] = value
    end
  end
  character.icon = type(character.icon) == "table" and character.icon or {}
  for key, value in pairs(W.CHARACTER_DEFAULTS.icon) do
    if character.icon[key] == nil then
      character.icon[key] = value
    end
  end
  if character.contactsTabMode == nil then
    character.contactsTabMode = "whispers"
  end
  -- Card 4: the active bottom tab (Whispers | Groups | Channels), fill-only-nil.
  if character.activeTab == nil then
    character.activeTab = "whispers"
  end
  -- P2: per-tab remembered active key (tab -> conversation key). Fill-only-nil
  -- so a character saved before the map keeps its single
  -- activeConversationKey, which Win.ActiveKey still resolves while its family
  -- matches the active tab.
  if type(character.activeKeyByTab) ~= "table" then
    character.activeKeyByTab = {}
  end
  -- Card 4: the opt-in tracked channels (base name, lowercased -> true).
  if type(character.trackedChannels) ~= "table" then
    character.trackedChannels = {}
  end
  return character
end

-- ── Standalone duplicate-load guard (spec §3, probe 3) ──────────────────────
-- The standalone WhisperMessenger addon folder must not run beside this
-- module (two copies registering whisper filters would double-record every
-- line). Detection is FOLDER EXISTENCE, never load state: MightiePack loads
-- before WhisperMessenger, so IsAddOnLoaded would answer false at our load
-- time even with the folder installed. Providers, in order:
--   1. enumeration — walk the installed addon list (GetNumAddOns/GetAddOnName,
--      the pack's own template in Core.lua's slash-owner scan);
--   2. C_AddOns.DoesAddOnExist;
--   3. GetAddOnInfo (nil for a folder that is not installed).
-- No detector answered => "unknown" and INERT — never a guess.
W.STANDALONE_ADDON = "WhisperMessenger"

local function sameAddonName(name)
  if type(name) ~= "string" then
    return false
  end
  local ok, lower = pcall(string.lower, name)
  return ok and lower == string.lower(W.STANDALONE_ADDON)
end

local function viaEnumeration()
  local api = rawget(_G, "C_AddOns")
  local numFn = (type(api) == "table" and type(api.GetNumAddOns) == "function" and api.GetNumAddOns)
    or rawget(_G, "GetNumAddOns")
  local nameFn = (type(api) == "table" and type(api.GetAddOnName) == "function" and api.GetAddOnName)
    or rawget(_G, "GetAddOnName")
  if type(numFn) ~= "function" or type(nameFn) ~= "function" then
    return nil
  end
  local okN, count = pcall(numFn)
  if not okN or type(count) ~= "number" or count < 1 or count > 5000 then
    return nil
  end
  for index = 1, math.floor(count) do
    local okI, name = pcall(nameFn, index)
    if okI and sameAddonName(name) then
      return true
    end
  end
  return false
end

local function viaDoesAddOnExist()
  local api = rawget(_G, "C_AddOns")
  if type(api) ~= "table" or type(api.DoesAddOnExist) ~= "function" then
    return nil
  end
  local ok, exists = pcall(api.DoesAddOnExist, W.STANDALONE_ADDON)
  if not ok then
    return nil
  end
  return exists and true or false
end

local function viaGetAddOnInfo()
  local api = rawget(_G, "GetAddOnInfo")
  if type(api) ~= "function" then
    return nil
  end
  local ok, name = pcall(api, W.STANDALONE_ADDON)
  if not ok then
    return nil
  end
  return name ~= nil
end

-- Returns path, present (true/false/nil). nil = unknown => inert.
function W.DetectStandalone()
  local path, present = "C_AddOns.GetAddOnName enumeration", viaEnumeration()
  if present == nil then
    path, present = "C_AddOns.DoesAddOnExist", viaDoesAddOnExist()
  end
  if present == nil then
    path, present = "GetAddOnInfo", viaGetAddOnInfo()
  end
  if present == nil then
    return "unknown", nil
  end
  return path, present
end

-- ── Corruption guards (§3) ──────────────────────────────────────────────────
-- A non-table store keeps its old value under `_corrupt`, prints once, and is
-- reset. Applied to both stores. Returns the two stores.
function W.GuardStores()
  if MightiePackWhisperDB ~= nil and type(MightiePackWhisperDB) ~= "table" then
    local bad = MightiePackWhisperDB
    MightiePackWhisperDB = { _corrupt = bad }
    pkg.Print("MightiePackWhisperDB was not a table; the old value was kept under "
      .. "MightiePackWhisperDB._corrupt and the store was reset.")
  end
  if type(MightiePackWhisperDB) ~= "table" then
    MightiePackWhisperDB = {}
  end
  if MightiePackWhisperCharDB ~= nil and type(MightiePackWhisperCharDB) ~= "table" then
    local bad = MightiePackWhisperCharDB
    MightiePackWhisperCharDB = { _corrupt = bad }
    pkg.Print("MightiePackWhisperCharDB was not a table; the old value was kept under "
      .. "MightiePackWhisperCharDB._corrupt and the store was reset.")
  end
  if type(MightiePackWhisperCharDB) ~= "table" then
    MightiePackWhisperCharDB = {}
  end
  return MightiePackWhisperDB, MightiePackWhisperCharDB
end

local function putCorruptUnique(bucket, key, record)
  if bucket[key] == nil then
    bucket[key] = record
    return key
  end
  local base = tostring(key)
  local n = 2
  while bucket[base .. "#" .. n] ~= nil do
    n = n + 1
  end
  local slot = base .. "#" .. n
  bucket[slot] = record
  return slot
end

-- A saved conversation record must be a usable record (a table carrying a
-- messages table — Store.IsUsableConversation). A hand-edited or truncated
-- record (a bare string, or a table with no messages table) raises inside the
-- Enable-time ExpireAll and on any append, so each is kept under
-- MightiePackWhisperDB._corrupt.conversationRecords and dropped from the
-- history, reported once.
function W.QuarantineMalformedConversations(account)
  local bad, seen, count = nil, nil, 0
  -- m-05: both buckets — a malformed record in account.threads raises
  -- later just as one in account.conversations does.
  for _, bucketName in ipairs({ "conversations", "threads" }) do
    local bucket = type(account) == "table" and account[bucketName] or nil
    if type(bucket) == "table" then
      for key, conversation in pairs(bucket) do
        if not Store.IsUsableConversation(conversation) then
          bad = bad or {}
          seen = seen or {}
          -- #486 note 7: the same key malformed in BOTH buckets must keep
          -- both records. Keyed by key alone, the second bucket's record
          -- overwrote the first in this table — the first was dropped from
          -- its bucket but never kept under _corrupt, while the count
          -- still claimed it. The first bucket keeps the plain key; a
          -- colliding record is kept under a bucket-namespaced key. The
          -- separator is a printable "#" (Hark's correction on review of
          -- the batch): an embedded NUL in a SavedVariables key risks the
          -- client serializer truncating or mangling it on save, which
          -- would collide the records on reload — the exact loss this
          -- fixes. BattleTags themselves contain "#", so collision-safety
          -- comes from the "threads#" prefix combined with unique-slot
          -- quarantine (putCorruptUnique).
          local storeKey = key
          if seen[storeKey] and type(key) == "string" then
            storeKey = bucketName .. "#" .. key
          end
          seen[storeKey] = true
          bad[storeKey] = conversation
          bucket[key] = nil
          count = count + 1
        end
      end
    end
  end
  if bad == nil then
    return 0
  end
  if type(account._corrupt) ~= "table" then
    account._corrupt = {}
  end
  if type(account._corrupt.conversationRecords) ~= "table" then
    account._corrupt.conversationRecords = {}
  end
  for key, conversation in pairs(bad) do
    putCorruptUnique(account._corrupt.conversationRecords, key, conversation)
  end
  pkg.Print("MightiePackWhisperDB.conversations / threads held " .. count
    .. " malformed record(s); each was kept under "
    .. "MightiePackWhisperDB._corrupt.conversationRecords and dropped.")
  return count
end

-- A saved conversation's messages array can hold a non-table entry (a
-- hand-edited or truncated MightiePackWhisperDB: { {...}, "garbage", 42 }).
-- The record passes Store.IsUsableConversation, then the entry raises inside
-- the Enable-time ExpireAll and on append (W-01). Each bad entry is kept
-- under MightiePackWhisperDB._corrupt.messageEntries[key] and removed from
-- the array, reported once; the valid lines stay in order.
function W.QuarantineMalformedMessages(account)
  local bad, count = nil, 0
  -- m-05: both buckets — a non-table message entry in account.threads
  -- raises later just as one in account.conversations does.
  for _, bucketName in ipairs({ "conversations", "threads" }) do
    local bucket = type(account) == "table" and account[bucketName] or nil
    if type(bucket) == "table" then
      for key, conversation in pairs(bucket) do
        if Store.IsUsableConversation(conversation) then
          local entries = Store.SanitizeMessages(conversation)
          if entries ~= nil then
            bad = bad or {}
            -- #486 note 7: append into the key's list, never overwrite —
            -- the same key can hold bad entries in both buckets, and all
            -- of them are kept (the _corrupt side already appends).
            local list = bad[key]
            if type(list) ~= "table" then
              list = {}
              bad[key] = list
            end
            for _, entry in ipairs(entries) do
              list[#list + 1] = entry
            end
            count = count + #entries
          end
        end
      end
    end
  end
  if bad == nil then
    return 0
  end
  if type(account._corrupt) ~= "table" then
    account._corrupt = {}
  end
  if type(account._corrupt.messageEntries) ~= "table" then
    account._corrupt.messageEntries = {}
  end
  for key, entries in pairs(bad) do
    local collected = account._corrupt.messageEntries[key]
    if type(collected) ~= "table" then
      collected = {}
      account._corrupt.messageEntries[key] = collected
    end
    for _, entry in ipairs(entries) do
      collected[#collected + 1] = entry
    end
  end
  pkg.Print("MightiePackWhisperDB.conversations / threads held " .. count
    .. " malformed message entr" .. (count == 1 and "y" or "ies")
    .. "; each was kept under MightiePackWhisperDB._corrupt.messageEntries and dropped.")
  return count
end

-- ── Enable repair: misplaced bucket keys (eviction-loop hardening) ──────────
-- A `group::` / `channel::` thread key saved in `conversations`, or a whisper
-- key saved in `threads`, sits in the wrong bucket: the cap counts it there
-- while Store.bucketFor routes its key to the other bucket (the eviction
-- loop's bucket mismatch). This one-time pass moves each misplaced record to
-- the bucket the store routes its key to, so the saved shape matches the
-- routing and the record is evicted / removed by the bucket that holds it.
--
-- Collision (the destination already holds that key): the record with the
-- newer lastActivityAt — then the larger message count — stays in the
-- destination, and the other is kept under
-- MightiePackWhisperDB._corrupt.misplacedThreads[key] (the store's `_corrupt`
-- quarantine convention; nothing is silently dropped). An ephemeral
-- `unresolved::bn:` key is session-only by contract and is never valid in a
-- saved bucket: it is quarantined the same way and dropped from the saved
-- table. Returns moved, collided, dropped. Idempotent: a repaired store
-- reports 0 / 0 / 0 and prints nothing.
local function recordWeight(record)
  if type(record) ~= "table" then
    return -1, -1
  end
  local activity = tonumber(record.lastActivityAt) or 0
  local count = type(record.messages) == "table" and #record.messages or 0
  return activity, count
end

-- True when `incoming` is newer (lastActivityAt), then larger (message count),
-- than `existing`.
local function recordIsBetter(incoming, existing)
  local existingAt, existingCount = recordWeight(existing)
  local incomingAt, incomingCount = recordWeight(incoming)
  if incomingAt ~= existingAt then
    return incomingAt > existingAt
  end
  return incomingCount > existingCount
end

function W.RepairMisplacedThreads(account)
  local moved, collided, dropped = 0, 0, 0
  if type(account) ~= "table" then
    return moved, collided, dropped
  end
  if type(account.conversations) ~= "table" then
    account.conversations = {}
  end
  if type(account.threads) ~= "table" then
    account.threads = {}
  end
  -- settings.maxThreads: FillSettingsDefaults fills 50 first; a hand-edited
  -- non-number / non-positive value is normalised here too so the thread
  -- bucket cap the repair path hands BuildRuntime is always a usable number.
  if type(account.settings) == "table" then
    local maxThreads = tonumber(account.settings.maxThreads)
    if maxThreads == nil or maxThreads < 1 then
      account.settings.maxThreads = W.SETTINGS_DEFAULTS.maxThreads
    else
      account.settings.maxThreads = maxThreads
    end
  end
  local function quarantine(key, record)
    if type(account._corrupt) ~= "table" then
      account._corrupt = {}
    end
    if type(account._corrupt.misplacedThreads) ~= "table" then
      account._corrupt.misplacedThreads = {}
    end
    putCorruptUnique(account._corrupt.misplacedThreads, key, record)
  end
  local function isEphemeral(key)
    return type(Identity.IsEphemeralKey) == "function" and Identity.IsEphemeralKey(key) == true
  end
  -- conversations → threads (thread keys); ephemeral keys leave the saved table.
  for key, record in pairs(account.conversations) do
    if Identity.IsThreadKey(key) then
      account.conversations[key] = nil
      local destination = account.threads[key]
      if destination == nil then
        account.threads[key] = record
        moved = moved + 1
      elseif recordIsBetter(record, destination) then
        quarantine(key, destination)
        account.threads[key] = record
        collided = collided + 1
      else
        quarantine(key, record)
        collided = collided + 1
      end
    elseif isEphemeral(key) then
      account.conversations[key] = nil
      quarantine(key, record)
      dropped = dropped + 1
    end
  end
  -- threads → conversations (non-thread keys); ephemeral keys leave the saved table.
  for key, record in pairs(account.threads) do
    if not Identity.IsThreadKey(key) then
      account.threads[key] = nil
      if isEphemeral(key) then
        quarantine(key, record)
        dropped = dropped + 1
      else
        local destination = account.conversations[key]
        if destination == nil then
          account.conversations[key] = record
          moved = moved + 1
        elseif recordIsBetter(record, destination) then
          quarantine(key, destination)
          account.conversations[key] = record
          collided = collided + 1
        else
          quarantine(key, record)
          collided = collided + 1
        end
      end
    end
  end
  if moved + collided + dropped > 0 then
    pkg.Print("MightiePackWhisperDB: repaired " .. tostring(moved) .. " misplaced record(s), "
      .. tostring(collided) .. " collision(s) and " .. tostring(dropped) .. " ephemeral key(s) — "
      .. "the saved buckets now match the store's routing; kept-aside records are under "
      .. "MightiePackWhisperDB._corrupt.misplacedThreads.")
  end
  return moved, collided, dropped
end

-- Seeds the account store's shape without replacing a saved value.
function W.SeedAccountStore(account)
  if account.schemaVersion == nil then
    account.schemaVersion = 1
  end
  if account.conversations ~= nil and type(account.conversations) ~= "table" then
    local bad = account.conversations
    account.conversations = {}
    if type(account._corrupt) == "table" then
      account._corrupt.conversations = bad
    else
      account._corrupt = { conversations = bad }
    end
    pkg.Print("MightiePackWhisperDB.conversations was not a table; the old value was kept under "
      .. "MightiePackWhisperDB._corrupt.conversations and the history was reset.")
  end
  if type(account.conversations) ~= "table" then
    account.conversations = {}
  end
  -- Card 4: the group/channel thread bucket, same fill-only-nil + _corrupt
  -- guard as conversations.
  if account.threads ~= nil and type(account.threads) ~= "table" then
    local bad = account.threads
    account.threads = {}
    if type(account._corrupt) == "table" then
      account._corrupt.threads = bad
    else
      account._corrupt = { threads = bad }
    end
    pkg.Print("MightiePackWhisperDB.threads was not a table; the old value was kept under "
      .. "MightiePackWhisperDB._corrupt.threads and the thread history was reset.")
  end
  if type(account.threads) ~= "table" then
    account.threads = {}
  end
  -- Moderation: the block list (state.blocks, keyed by contact identity key)
  -- — the same fill-only-nil + _corrupt guard as conversations/threads, so an
  -- old save (no such key) reads as empty and a hand-edited value is kept
  -- under _corrupt.
  if account.blocks ~= nil and type(account.blocks) ~= "table" then
    local badBlocks = account.blocks
    account.blocks = {}
    if type(account._corrupt) == "table" then
      account._corrupt.blocks = badBlocks
    else
      account._corrupt = { blocks = badBlocks }
    end
    pkg.Print("MightiePackWhisperDB.blocks was not a table; the old value was kept under "
      .. "MightiePackWhisperDB._corrupt.blocks and the block list was reset.")
  end
  if type(account.blocks) ~= "table" then
    account.blocks = {}
  end
  if type(account.settings) ~= "table" then
    account.settings = {}
  end
  W.QuarantineMalformedConversations(account)
  W.QuarantineMalformedMessages(account)
  return account
end

-- ── Session sound + taskbar flash (§14) ─────────────────────────────────────
-- The SoundPlayer keys P1 uses (IncomingAlerts.lua:13-14 built-in ids).
W.SOUND_IDS = {
  whisper = 3081, ping = 5274, chime = 6674, bell = 5275,
  raid_warning = 8959, ready = 23404, queue = 31578, alert = 54129,
  sigil = 111370, map = 1210, ding = 12889, glyph = 18019,
  orb = 32585, spark = 38326, echo = 39516, pulse = 40033,
}

function W.PlaySoundKey(key)
  local play = rawget(_G, "PlaySound")
  if type(play) ~= "function" then
    return false
  end
  local id = W.SOUND_IDS[key or ""] or W.SOUND_IDS.ping
  -- Bundle B: the "Master" channel is the play path — it is independent
  -- of the per-category mutes (Music / SFX / Ambience), so the cue still
  -- fires when the game's sound categories are muted, unlike a default
  -- PlaySound(id) or an SFX-channel play. (A full master-volume mute
  -- silences every channel; no Lua play path can bypass that.) The
  -- channel is recorded so a spec can prove the call went there.
  W._lastSoundChannel = "Master"
  W._lastSoundId = id
  local ok = pcall(play, id, "Master")
  return ok
end

function W.FlashTaskbar()
  local flash = rawget(_G, "FlashClientIcon")
  if type(flash) == "function" then
    pcall(flash)
  end
end

-- Alert window per conversation (IncomingAlerts.lua:73-88): at most one alert
-- per 2 seconds. No alert when the conversation is open (the window is the
-- alert). A8: the effective playSoundOnWhisper decides the sound.
W.ALERT_WINDOW_SECONDS = 2

function W.AlertIncoming(rt, conversationKey, message, isActive)
  if type(message) ~= "table" or conversationKey == nil then
    return false
  end
  if not (message.kind == "user" and message.direction == "in") then
    return false
  end
  if isActive then
    return false
  end
  -- Card 4: a thread line alerts (sound + flash + toast) only on a mention —
  -- ordinary group chatter stores and counts, but never alerts.
  if Identity ~= nil and type(Identity.FamilyOfKey) == "function"
    and Identity.FamilyOfKey(conversationKey) ~= "whisper" and message.mention ~= true then
    return false
  end
  -- Bundle A-2: a muted thread collects silently — no alert, no sound, no
  -- taskbar flash, no toast (the store also leaves its unread count alone).
  if type(rt) == "table" and type(rt.store) == "table"
    and Store ~= nil and type(Store.Find) == "function" then
    local conversation = Store.Find(rt.store, conversationKey)
    if Store.IsMuted ~= nil and Store.IsMuted(conversation) then
      return false
    end
  end
  local now = type(rt.now) == "function" and rt.now() or 0
  rt.lastAlertAtByConversation = type(rt.lastAlertAtByConversation) == "table" and rt.lastAlertAtByConversation or {}
  local last = rt.lastAlertAtByConversation[conversationKey]
  if last ~= nil and now >= last and now - last < W.ALERT_WINDOW_SECONDS then
    return false
  end
  rt.lastAlertAtByConversation[conversationKey] = now

  local settings = type(rt.accountState) == "table" and rt.accountState.settings or nil
  if type(settings) ~= "table" then
    return true
  end
  if W.EffectivePlaySoundOnWhisper(settings) then
    W.PlaySoundKey(settings.incomingSound or "ping")
  end
  if settings.flashTaskbarOnWhisper ~= false then
    W.FlashTaskbar()
  end
  return true
end

function W.PlaySentSound(rt)
  local settings = type(rt) == "table" and type(rt.accountState) == "table" and rt.accountState.settings or nil
  if type(settings) ~= "table" or settings.playSoundOnSend ~= true then
    return false
  end
  return W.PlaySoundKey(settings.sentSound or "chime")
end

-- ── Perf counters (§16) ─────────────────────────────────────────────────────
-- Session-only. ORDER is the stable /mpw perf line list; P1 populates only
-- `refreshes` and `snapshotBuilds` (P1b's snapshot builder calls
-- W.NoteSnapshotBuild).
local PerfCounters = {}
W.PerfCounters = PerfCounters

PerfCounters.ORDER = {
  "groupLines", "channelLines", "unknownChannelIDs", "ignored",
  "ruleBlocked", "collapsed", "refreshes", "snapshotBuilds",
}

local OTHER_SOURCE = "other"
local perfCounts = {}
local perfBySource = {}
local perfActiveSource = {}

function PerfCounters.Increment(name)
  perfCounts[name] = (perfCounts[name] or 0) + 1
end

function PerfCounters.IncrementBySource(name)
  perfCounts[name] = (perfCounts[name] or 0) + 1
  local sources = perfBySource[name]
  if sources == nil then
    sources = {}
    perfBySource[name] = sources
  end
  local source = perfActiveSource[name] or OTHER_SOURCE
  sources[source] = (sources[source] or 0) + 1
end

local function finishCounter(counter, previous, ...)
  perfActiveSource[counter] = previous
  return ...
end

-- Runs fn(...) with `source` active for `counter`; the outermost call wins.
function PerfCounters.Attribute(counter, source, fn, ...)
  local previous = perfActiveSource[counter]
  if previous == nil then
    perfActiveSource[counter] = source
  end
  return finishCounter(counter, previous, fn(...))
end

function PerfCounters.Get(name)
  return perfCounts[name] or 0
end

function PerfCounters.GetSource(name, source)
  local sources = perfBySource[name]
  return sources and sources[source] or 0
end

function PerfCounters.Reset()
  perfCounts = {}
  perfBySource = {}
  perfActiveSource = {}
end

local function sourceSuffix(name)
  local sources = perfBySource[name]
  if sources == nil then
    return ""
  end
  local names = {}
  for source in pairs(sources) do
    names[#names + 1] = source
  end
  table.sort(names, function(a, b)
    if sources[a] ~= sources[b] then
      return sources[a] > sources[b]
    end
    return a < b
  end)
  for index, source in ipairs(names) do
    names[index] = source .. " " .. sources[source]
  end
  return " (" .. table.concat(names, ", ") .. ")"
end

-- getConversations: optional function returning the saved conversations map.
function PerfCounters.Lines(getConversations)
  local lines = {}
  for _, counter in ipairs(PerfCounters.ORDER) do
    lines[#lines + 1] = counter .. ": " .. PerfCounters.Get(counter) .. sourceSuffix(counter)
  end
  local conversations = type(getConversations) == "function" and getConversations() or nil
  if type(conversations) == "table" then
    local chats, messages = 0, 0
    for _, conversation in pairs(conversations) do
      chats = chats + 1
      if type(conversation.messages) == "table" then
        messages = messages + #conversation.messages
      end
    end
    lines[#lines + 1] = "stored messages: " .. messages .. " in " .. chats .. " chats"
  end
  return lines
end

function W.NoteSnapshotBuild(source)
  PerfCounters.Attribute("snapshotBuilds", source or "window", PerfCounters.IncrementBySource, "snapshotBuilds")
end

-- ── Runtime (§6) ────────────────────────────────────────────────────────────
local function noop() end

local function returnFalse()
  return false
end

local function localPlayerName()
  local unitName = rawget(_G, "UnitName")
  if type(unitName) == "function" then
    local ok, name = pcall(unitName, "player")
    if ok and type(name) == "string" then
      return name
    end
  end
  return nil
end

-- The full "First Surname" display name, from UnitFullName("player")
-- (name component only — the realm, when returned, is ignored).
-- UnitName truncates to the first name on WoW Forever; UnitFullName
-- may return nil on a client without it, in which case callers fall
-- back to localPlayerName. Trimmed; nil when empty or unavailable.
local function localPlayerFullName()
  local unitFullName = rawget(_G, "UnitFullName")
  if type(unitFullName) == "function" then
    local ok, name = pcall(unitFullName, "player")
    if ok and type(name) == "string" then
      local trimmed = (string.gsub(name, "^%s+", ""):gsub("%s+$", ""))
      if trimmed ~= "" then
        return trimmed
      end
    end
  end
  return nil
end

local function localPlayerGUID()
  local unitGUID = rawget(_G, "UnitGUID")
  if type(unitGUID) == "function" then
    local ok, guid = pcall(unitGUID, "player")
    if ok and type(guid) == "string" then
      return guid
    end
  end
  return nil
end

local function localPlayerClassTag()
  local unitClass = rawget(_G, "UnitClass")
  if type(unitClass) == "function" then
    local ok, _, classTag = pcall(unitClass, "player")
    if ok and type(classTag) == "string" then
      return classTag
    end
  end
  return nil
end

local function localBnetAccountID()
  local getInfo = rawget(_G, "BNGetInfo")
  if type(getInfo) == "function" then
    local ok, id = pcall(getInfo)
    if ok and id ~= nil then
      return id
    end
  end
  return nil
end

local function chatLocked()
  -- The pack's one combat read (Core.lua pkg.InCombat, fail-closed). Fallback
  -- for a harness that loads this module without the pack core: the same
  -- fail-closed truthy shape (never `return ok and value == true` — that reads
  -- a truthy-not-true answer as "not in combat", the opposite of safe).
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local lockdown = rawget(_G, "InCombatLockdown")
  if type(lockdown) == "function" then
    local ok, value = pcall(lockdown)
    if not ok or value then
      return true
    end
  end
  return false
end

-- Builds the session runtime. Session-only; never saved.
function W.BuildRuntime(opts)
  opts = type(opts) == "table" and opts or {}
  local account = opts.accountState or MightiePackWhisperDB
  local character = opts.characterState or MightiePackWhisperCharDB
  local settings = type(account) == "table" and type(account.settings) == "table" and account.settings or {}

  local config = {
    maxMessagesPerConversation = tonumber(settings.maxMessagesPerConversation) or W.SETTINGS_DEFAULTS.maxMessagesPerConversation,
    maxConversations = tonumber(settings.maxConversations) or W.SETTINGS_DEFAULTS.maxConversations,
    maxThreads = tonumber(settings.maxThreads) or W.SETTINGS_DEFAULTS.maxThreads,
    messageMaxAge = tonumber(settings.messageMaxAge) or W.SETTINGS_DEFAULTS.messageMaxAge,
    conversationMaxAge = tonumber(settings.conversationMaxAge) or W.SETTINGS_DEFAULTS.conversationMaxAge,
  }

  local rt = {
    accountState = account,
    characterState = character,
    localProfileId = opts.localProfileId or Identity.ResolveLocalProfileId(opts),
    localPlayerGuid = opts.localPlayerGuid or localPlayerGUID(),
    localBnetAccountID = opts.localBnetAccountID or localBnetAccountID(),
    localPlayerName = opts.localPlayerName or localPlayerName(),
    localPlayerFullName = opts.localPlayerFullName or localPlayerFullName(),
    localPlayerClassTag = opts.localPlayerClassTag or localPlayerClassTag(),
    now = opts.now or defaultNow,
    chatApi = opts.chatApi or rawget(_G, "C_ChatInfo") or {},
    bnetApi = opts.bnetApi or rawget(_G, "C_BattleNet") or {},
    playerInfoByGUID = opts.playerInfoByGUID or rawget(_G, "GetPlayerInfoByGUID"),
    -- Card 4 client reads (injectable for headless specs; the live defaults
    -- are the globals Ingest / Actions fall back to).
    getGuildInfo = opts.getGuildInfo,
    getChannelName = opts.getChannelName,
    getChannelList = opts.getChannelList,
    unitIsGroupLeader = opts.unitIsGroupLeader,
    unitGUID = opts.unitGUID,
    unitExists = opts.unitExists,
    -- Moderation: the keyword filter's boss-fight / PvP stand-down seam
    -- (injectable for headless specs; Moderation.FightSuspended falls back to
    -- the client's own IsEncounterInProgress / combat / UnitIsPVP reads).
    isFightOrPvP = opts.isFightOrPvP,

    -- Session caches (never saved)
    pendingOutgoing = {},
    sendStatusByConversation = {},
    availabilityByGUID = {},
    lastAlertAtByConversation = {},
    messageReactionWireSequence = 0,
    collapseIndex = {},
    bnetIDByBattleTag = {},
    unresolvedKeyByBnetID = {},
    ingestErrorCount = 0,
    filtersDisabled = false,
    filtersRegistered = false,

    -- Callbacks bound by Window.lua in P1b; noop/returnFalse until then.
    toggle = noop,
    setWindowVisible = returnFalse,
    refreshWindow = noop,
    scheduleRefresh = function(source)
      PerfCounters.Attribute("refreshes", source or "ingest", PerfCounters.IncrementBySource, "refreshes")
    end,
    isConversationOpen = returnFalse,
    isWindowVisible = returnFalse,
    startConversation = noop,
  }

  -- Predicates: no isLocked / queue predicate (A4). isHidingWhispers reads
  -- the Filters registration state; isChatLocked is the combat lockdown.
  rt.isChatLocked = function()
    return chatLocked()
  end
  -- The W-12 seam (Filters.lua:137-146) — it used to be a hardcoded false.
  -- It now asks the comm channel's real restricted-state read (Comm.lua):
  -- the ADDON_RESTRICTION_STATE_CHANGED cache, the client's own
  -- C_RestrictedActions / InChatMessagingLockdown predicates, and a
  -- restriction-shaped send refusal. FAIL-OPEN: an absent Comm, a throw or an
  -- unknown answer all read as "not restricted".
  rt.isRestricted = function()
    local Comm = W.Comm
    if type(Comm) == "table" and type(Comm.IsRestricted) == "function" then
      local ok, restricted = pcall(Comm.IsRestricted, rt)
      if ok then
        return restricted == true
      end
    end
    return false
  end
  rt.isHidingWhispers = function()
    return Filters ~= nil and type(Filters.AreRegistered) == "function" and Filters.AreRegistered() == true
  end

  local store = Store.New(config, rt.now)
  store.conversations = account.conversations
  store.threads = type(account.threads) == "table" and account.threads or {}
  store.transient = {}
  -- Card 4: the session stamp for leaderless party/raid fallback keys
  -- (Amendment A1.2). Minted once per login, never a literal, never reused;
  -- tests inject opts.sessionStamp.
  rt.sessionStamp = opts.sessionStamp
    or (tostring(runtimeNow(rt)) .. "-" .. tostring(math.random(100000, 999999)))
  rt.lastGroupToken = {}
  -- Is a channel base name opted in (Q1: nothing is tracked by default)?
  rt.isChannelTracked = function(baseName)
    if type(baseName) ~= "string" or baseName == "" then
      return false
    end
    local tracked = type(character) == "table" and character.trackedChannels or nil
    if type(tracked) ~= "table" then
      return false
    end
    local ok, lowered = pcall(string.lower, baseName)
    return ok and tracked[lowered] == true
  end
  -- A malformed record met at run time (a saved record can only be corrupted
  -- by hand) is kept under the same _corrupt.conversationRecords map the
  -- Enable sweep uses, never discarded.
  store.onCorruptRecord = function(key, record)
    if type(account._corrupt) ~= "table" then
      account._corrupt = {}
    end
    if type(account._corrupt.conversationRecords) ~= "table" then
      account._corrupt.conversationRecords = {}
    end
    putCorruptUnique(account._corrupt.conversationRecords, key, record)
  end
  -- A bad message entry met at run time (a record that reached the store
  -- without the Enable sweep) is kept under the same _corrupt.messageEntries
  -- map the Enable sweep fills, never discarded (W-01).
  store.onCorruptMessages = function(key, entries)
    if type(account._corrupt) ~= "table" then
      account._corrupt = {}
    end
    if type(account._corrupt.messageEntries) ~= "table" then
      account._corrupt.messageEntries = {}
    end
    local collected = account._corrupt.messageEntries[key]
    if type(collected) ~= "table" then
      collected = {}
      account._corrupt.messageEntries[key] = collected
    end
    for _, entry in ipairs(entries) do
      collected[#collected + 1] = entry
    end
  end
  rt.store = store

  rt.onConversationRemoved = function(key, conversation, reason)
    rt.sendStatusByConversation[key] = nil
    rt.lastAlertAtByConversation[key] = nil
    local charState = rt.characterState
    if type(charState) == "table" then
      if charState.activeConversationKey == key then
        charState.activeConversationKey = nil
      end
      -- P2: the per-tab remembered keys point at the same conversation —
      -- drop every slot that names it, not just the current-tab mirror.
      if type(charState.activeKeyByTab) == "table" then
        for tab, remembered in pairs(charState.activeKeyByTab) do
          if remembered == key then
            charState.activeKeyByTab[tab] = nil
          end
        end
      end
    end
    if type(rt.scheduleRefresh) == "function" then
      rt.scheduleRefresh("store")
    end
    if type(rt.refreshWindow) == "function" then
      rt.refreshWindow()
    end
    -- reason (capacity | explicit | retention) is informational here.
  end
  rt.onConversationGUIDChanged = function()
    if type(rt.scheduleRefresh) == "function" then
      rt.scheduleRefresh("store")
    end
  end
  store.onConversationRemoved = function(key, conversation, reason)
    rt.onConversationRemoved(key, conversation, reason)
  end
  store.onConversationGUIDChanged = function(key, oldGuid, newGuid)
    rt.onConversationGUIDChanged(key, oldGuid, newGuid)
  end

  -- One gate, two surfaces: the alert (sound + taskbar flash) and the P1b toast
  -- preview ride the same firing — the toast therefore inherits the 2s
  -- per-conversation throttle and the "no alert while the conversation is open"
  -- rule, and Window.Toast adds the combat-lockdown veto and the preview.
  rt.alertIncoming = function(conversationKey, message, isActive)
    local fired = W.AlertIncoming(rt, conversationKey, message, isActive)
    if fired and type(W.Window) == "table" and type(W.Window.Toast) == "function" then
      W.Window.Toast(conversationKey, message, isActive)
    end
    return fired
  end

  return rt
end

-- ── Slash (/mpw — §15) ──────────────────────────────────────────────────────
-- The alias is /mpw: "/wm" is the client's own World Marker secure command
-- (SLASH_WORLD_MARKER1 → SecureCmdList.WORLD_MARKER, answered in the edit box
-- before hash_SlashCmdList), so a typed "/wm" never reached the addon.
W.HELP_LINES = {
  "/mpw — toggle the Whispers window",
  "/mpw hide <on|off> — hide whispers from the default chat frames",
  "/mpw reply — open the most recent incoming whisper",
  "/mpw perf — print session performance counters",
  "/mpw comm — print the MightiePack comm channel status (peers, counters)",
  "/mpw clear — remove the active conversation",
}

local function printHelp()
  for _, line in ipairs(W.HELP_LINES) do
    pkg.Print(line)
  end
end

local function mostRecentIncoming(rt)
  local bestKey, bestAt = nil, nil
  Store.ForEachConversation(rt.store, function(key, conversation)
    local at = tonumber(conversation.lastIncomingAt)
    if at ~= nil and at > 0 then
      if bestAt == nil or at > bestAt then
        bestAt = at
        bestKey = key
      end
    end
  end)
  return bestKey
end

-- One setter for both surfaces: /mpw hide and the Pack Settings checkbox.
-- Writes the settings table the engine reads, re-syncs the chat filters, and
-- tells the Settings page to re-read so the checkbox and the slash command
-- can never disagree.
function W.SetHideFromDefaultChat(rt, on)
  rt = type(rt) == "table" and rt or W.runtime
  local settings = W.ActiveSettings(rt)
  if type(settings) ~= "table" then
    return nil
  end
  settings.hideFromDefaultChat = on and true or false
  if type(rt) == "table" and Filters and type(Filters.Sync) == "function" then
    Filters.Sync(rt)
  end
  W.NotifySettingsChanged()
  return settings.hideFromDefaultChat
end

function W.Slash(msg)
  local rt = W.runtime
  if type(rt) ~= "table" then
    pkg.Print("Whispers is not running.")
    return
  end
  local text = tostring(msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local lower = string.lower(text)
  if lower == "" then
    if type(rt.toggle) == "function" then
      rt.toggle()
    end
    return
  end
  local command, rest = string.match(lower, "^(%S+)%s*(.*)$")
  if command == "hide" then
    local arg = rest
    if arg == "on" or arg == "off" then
      W.SetHideFromDefaultChat(rt, arg == "on")
      pkg.Print("hide from default chat: " .. (arg == "on" and "on" or "off"))
    else
      local settings = W.ActiveSettings(rt)
      local state = type(settings) == "table" and settings.hideFromDefaultChat == true and "on" or "off"
      pkg.Print("/mpw hide <on|off> — hide whispers from the default chat (currently " .. state .. ")")
    end
    return
  end
  if command == "reply" then
    local key = mostRecentIncoming(rt)
    if key == nil then
      pkg.Print("Whispers: no whispers yet.")
      return
    end
    if type(rt.characterState) == "table" then
      rt.characterState.activeConversationKey = key
    end
    if type(rt.startConversation) == "function" then
      rt.startConversation(key)
    end
    if type(rt.setWindowVisible) == "function" then
      rt.setWindowVisible(true)
    end
    if type(rt.refreshWindow) == "function" then
      rt.refreshWindow()
    end
    return
  end
  if command == "perf" then
    for _, line in ipairs(PerfCounters.Lines(function()
      return rt.store and rt.store.conversations
    end)) do
      pkg.Print(line)
    end
    return
  end
  if command == "comm" then
    local Comm = W.Comm
    if type(Comm) ~= "table" or type(Comm.StatusLines) ~= "function" then
      pkg.Print("Whispers comm: not available.")
      return
    end
    for _, line in ipairs(Comm.StatusLines(rt)) do
      pkg.Print(line)
    end
    return
  end
  if command == "clear" then
    local activeKey = type(rt.characterState) == "table" and rt.characterState.activeConversationKey or nil
    if activeKey == nil or Store.Find(rt.store, activeKey) == nil then
      pkg.Print("Whispers: no active conversation to clear.")
      return
    end
    -- W-05: deleting a whole thread is permanent, so the slash asks through the
    -- same contact-naming StaticPopup the header Del button uses (Window.lua).
    -- A host with no popup surface (the engine loaded alone) clears directly.
    local Window = W.Window
    if type(Window) == "table" and type(Window.ConfirmDelete) == "function"
      and Window.ConfirmDelete(activeKey) then
      return
    end
    -- No popup surface (headless): the direct remove still unticks a channel
    -- thread's channel, the same as Win.DeleteKey does in the client.
    if type(Window) == "table" and type(Window.UntickChannelForThread) == "function" then
      Window.UntickChannelForThread(rt, activeKey)
    end
    Store.Remove(rt.store, activeKey)
    rt.characterState.activeConversationKey = nil
    pkg.Print("Whispers: cleared the active conversation.")
    return
  end
  printHelp()
end

-- The one global write outside the two SavedVariables (spec §4): /mpw.
-- "/wm" is NOT registered: the client owns it as its World Marker secure
-- command (SLASH_WORLD_MARKER1 is "/wm" → SecureCmdList.WORLD_MARKER), answered
-- in the edit box before hash_SlashCmdList, so an addon SLASH_WM1 never ran and
-- /wm is not ours to take. The pack's slash-token guard (pkg.ClaimSlashToken in
-- Core.lua) publishes /mpw and withdraws it — with one chat line — if the
-- client (a secure command or a chat type) or another addon already answers
-- for the token.
function W.RegisterSlash()
  local function handler(msg)
    W.Slash(msg)
  end
  if type(pkg.ClaimSlashToken) == "function" then
    return pkg.ClaimSlashToken("MPW", "/mpw", handler,
      "Open the window with the speech-bubble button or CTRL-O.")
  end
  -- Engine loaded alone (the spec harness): no pack guard to consult.
  SLASH_MPW1 = "/mpw"
  local list = rawget(_G, "SlashCmdList")
  if type(list) == "table" then
    list.MPW = handler
  end
  return true
end

-- ── Enable (the module's single init point) ─────────────────────────────────
function W.Enable(def)
  def = type(def) == "table" and def or (pkg.modules and pkg.modules.Whispers) or {}

  -- 1. Standalone guard — before a single store or frame exists.
  local path, present = W.DetectStandalone()
  W.detection = { path = path, present = present, skip = present ~= false }
  if present ~= false then
    def.inert = true
    if present == true then
      pkg.Print("Whispers stays inert: the standalone WhisperMessenger addon is still installed (detected via "
        .. tostring(path) .. "). Remove that folder from AddOns, then reload.")
    else
      pkg.Print("Whispers stays inert: could not tell whether the standalone WhisperMessenger addon is installed "
        .. "(detection: unknown). It will not risk a duplicate window.")
    end
    return false
  end
  def.inert = nil
  if W.runtime ~= nil then
    return true
  end

  -- 2. Corruption guards
  W.GuardStores()
  local account = MightiePackWhisperDB
  local character = MightiePackWhisperCharDB

  -- 3. Seed stores + fill defaults (fill-only-nil)
  W.SeedAccountStore(account)
  -- 3a. Layout B: migrate the RAW saved window before a default can fill a nil
  -- over it — Win.NormalizeWindowState is the only writer of railOpen and
  -- layoutVersion (CHARACTER_DEFAULTS.window seeds neither), so a previously
  -- saved 900px two-pane window is reset to the Layout B default for its rail
  -- state here, once. Window.lua loads after this file in the TOC (the same
  -- assumption step 5b makes about Window.Bind); the type guard covers an
  -- engine-only harness.
  if type(W.Window) == "table" and type(W.Window.NormalizeWindowState) == "function" then
    character.window = W.Window.NormalizeWindowState(character.window)
  end
  W.FillCharacterDefaults(character)
  W.FillSettingsDefaults(account.settings)
  -- 3b. One-time bucket repair (eviction-loop hardening): a thread key saved
  -- in `conversations` (or a whisper key saved in `threads`) is moved to the
  -- bucket the store routes its key to, before BuildRuntime / ExpireAll read
  -- them. Runs after FillSettingsDefaults so settings.maxThreads is filled.
  W.RepairMisplacedThreads(account)

  -- 4. Runtime — published as W.runtime only at step 9, after every init
  -- step has succeeded (W-01: the early return above trusts W.runtime ~= nil
  -- to mean a complete Enable).
  local rt = W.BuildRuntime({ accountState = account, characterState = character })

  -- 4a. Bundle A-1 (one person, one contact): saved split threads merge onto
  -- the Battle.net account key on load the same way a live whisper merges
  -- them — a Battle.net friend's character thread next to the account's
  -- thread becomes one thread. Fail closed: only the link the client asserts
  -- moves anything.
  if type(Ingest.MigrateLinkedThreads) == "function" then
    Ingest.MigrateLinkedThreads(rt)
  end

  -- 5. One full expire pass at load. A throw here leaves W.runtime nil, so the
  -- module is not half-initialized and a later Enable really retries.
  Store.ExpireAll(rt.store, rt.now())
  -- 5a. Moderation: prune expired blocks on the same load pass (account-wide
  -- and nil-safe on an old save).
  local Moderation = W.Moderation
  if type(Moderation) == "table" and type(Moderation.PruneBlocks) == "function" then
    pcall(Moderation.PruneBlocks, rt)
  end

  -- 5b. P1b: the window binds the §6 callbacks (Window.lua loads after this
  -- file in the TOC). A harness that loads the engine alone leaves the
  -- noop/returnFalse defaults standing.
  if type(W.Window) == "table" and type(W.Window.Bind) == "function" then
    W.Window.Bind(rt)
  end

  -- 6. Event frame; 7. slash; 8. filters
  Ingest.CreateEventFrame(rt)
  -- 6b. The comm channel (Comm.lua): register the MPWH prefix and the addon
  -- message / restriction event frame. It runs after the ingest frame so the
  -- comm frame can reuse Ingest.RegisterEvent's unknown-event tolerance.
  local Comm = W.Comm
  if type(Comm) == "table" and type(Comm.Enable) == "function" then
    pcall(Comm.Enable, rt)
  end
  -- 6c. Bundle A-2: the /who lookup + presence frame ("MightiePackWhispersWho").
  -- Its own frame like the comm channel: a presence event must never trip the
  -- chat ingest failsafe.
  local Who = W.Who
  if type(Who) == "table" and type(Who.Enable) == "function" then
    pcall(Who.Enable, rt)
  end
  W.RegisterSlash()
  Filters.Sync(rt)

  -- 9. Publish the runtime last: only a fully initialized module is "running".
  W.runtime = rt
  return true
end
