-- MightiePack / Modules / Whispers / Retention.lua
--
-- Age and count limits for stored whisper lines (ported from WhisperMessenger
-- v2.2.5 Model/Retention.lua). Spec §8.5.
--
-- A4: the queued delivery state is cut entirely — there is no IsQueued
-- predicate and no retention exemption for an unsent message. Only pinned
-- conversations are exempt from age expiry and eviction; the message trim
-- still caps them, at the 2000-line safety cap instead of the ordinary cap
-- (Store.lua, StoreRetention — M-04d).

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Retention = {}
W.Retention = Retention

-- "Forever" retention: a century, not 0 or nil, so an age check needs no
-- special case and an older addon version still reads it as a max age.
Retention.FOREVER_SECONDS = 100 * 365 * 86400

local function resolveNow(now)
  if now ~= nil then
    return now
  end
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

-- False when maxAge is not a number, or the timestamp/now is unknown,
-- non-numeric, or NaN: unknown age is not infinite age — keep the line.
function Retention.IsExpired(timestamp, maxAgeSeconds, now)
  if type(maxAgeSeconds) ~= "number" then
    return false
  end
  if type(timestamp) ~= "number" or timestamp == 0 or timestamp ~= timestamp then
    return false
  end
  now = resolveNow(now)
  if type(now) ~= "number" or now ~= now then
    return false
  end
  return now - timestamp > maxAgeSeconds
end

-- Single O(n) compaction keeping the newest maxMessages lines.
function Retention.TrimMessages(messages, maxMessages)
  if type(messages) ~= "table" or type(maxMessages) ~= "number" or maxMessages < 1 then
    return messages
  end
  local total = #messages
  local excess = total - maxMessages
  if excess <= 0 then
    return messages
  end
  local writeIndex = 1
  for readIndex = excess + 1, total do
    messages[writeIndex] = messages[readIndex]
    writeIndex = writeIndex + 1
  end
  for index = writeIndex, total do
    messages[index] = nil
  end
  return messages
end

-- Drops lines whose sentAt is older than maxAgeSeconds (nothing when maxAge
-- is not a number).
function Retention.ExpireMessages(messages, maxAgeSeconds, now)
  if type(messages) ~= "table" or type(maxAgeSeconds) ~= "number" then
    return messages
  end
  now = resolveNow(now)
  local total = #messages
  local writeIndex = 1
  for readIndex = 1, total do
    local message = messages[readIndex]
    -- A non-table entry has no age and is never expired here: it is kept for
    -- the sanitizer/quarantine to handle (W-01).
    if type(message) ~= "table" or not Retention.IsExpired(message.sentAt, maxAgeSeconds, now) then
      messages[writeIndex] = message
      writeIndex = writeIndex + 1
    end
  end
  for index = writeIndex, total do
    messages[index] = nil
  end
  return messages
end
