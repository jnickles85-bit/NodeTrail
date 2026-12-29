-- MightiePack / Modules / Whispers / Mention.lua
--
-- Card 4: the "my name was said" detector (spec §2.4). One function for
-- Groups and Channels: a line whose text names the player's short character
-- name is a mention — it counts as unread in a channel, and it is the only
-- group/channel line that raises the toast / sound / taskbar flash. The
-- highlight is a paint-time colour escape built by HighlightText; the stored
-- text is never modified.

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Mention = {}
W.Mention = Mention

local function isSecret(value)
  local issecretvalue = rawget(_G, "issecretvalue")
  if type(issecretvalue) == "function" then
    local ok, secret = pcall(issecretvalue, value)
    if not ok or secret then
      return true
    end
  end
  return false
end

-- Escape a literal name for use inside a Lua pattern.
local function escapePattern(s)
  return (string.gsub(s, "([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1"))
end

local function lowerOrNil(s)
  if type(s) ~= "string" or s == "" then
    return nil
  end
  local ok, lowered = pcall(string.lower, s)
  if ok and type(lowered) == "string" then
    return lowered
  end
  return nil
end

-- True when the player's short name appears in `text` at a word boundary.
-- Fail closed: nil / non-string / secret / empty answers false, never raises.
function Mention.Matches(text, playerName)
  if isSecret(text) or isSecret(playerName) then
    return false
  end
  local loweredText = lowerOrNil(text)
  local loweredName = lowerOrNil(playerName)
  if loweredText == nil or loweredName == nil then
    return false
  end
  local pattern = "%f[%w]" .. escapePattern(loweredName) .. "%f[%W]"
  local ok, found = pcall(string.find, loweredText, pattern, 1)
  return ok and found ~= nil
end

-- Stamp a stored line with mention = true when it names the player. Only
-- incoming user lines can be mentions; the player's own echo never is.
-- Returns true when the line is a mention.
function Mention.Mark(message, playerName)
  if type(message) ~= "table" or message.kind ~= "user" or message.direction ~= "in" then
    return false
  end
  if Mention.Matches(message.text, playerName) then
    message.mention = true
    return true
  end
  return false
end

-- Paint-time highlight: wrap the matched word(s) in an accent colour escape
-- (|cffRRGGBB ... |r). The stored text is untouched; when there is no match
-- the text is returned as received. `accentHex` is the caller-resolved
-- accent (T.R("accent")) rendered as an 8-digit hex — this module stays
-- token-free so it can be spec'd headless.
function Mention.HighlightText(text, playerName, accentHex)
  if type(text) ~= "string" or text == "" then
    return text
  end
  if type(accentHex) ~= "string" or accentHex == "" then
    return text
  end
  if not Mention.Matches(text, playerName) then
    return text
  end
  local loweredName = lowerOrNil(playerName)
  if loweredName == nil then
    return text
  end
  local loweredText = lowerOrNil(text)
  if loweredText == nil then
    return text
  end
  local pattern = "%f[%w]" .. escapePattern(loweredName) .. "%f[%W]"
  local out, pos = {}, 1
  while pos <= #text do
    local ok, s, e = pcall(string.find, loweredText, pattern, pos)
    if not ok or s == nil then
      break
    end
    local from = s
    if s > 1 and string.sub(text, s - 1, s - 1) == "@" then
      from = s - 1
    end
    out[#out + 1] = string.sub(text, pos, from - 1)
    out[#out + 1] = "|cff" .. accentHex .. string.sub(text, from, e) .. "|r"
    pos = e + 1
  end
  if #out == 0 then
    return text
  end
  out[#out + 1] = string.sub(text, pos)
  return table.concat(out)
end
