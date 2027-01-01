-- MightiePack / Modules / Whispers / TextLimits.lua
--
-- Length caps for player-typed whisper text, never splitting a UTF-8
-- character (ported from WhisperMessenger v2.2.5 Util/TextLimits.lua).
-- Spec §11.2.

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local TextLimits = {}
W.TextLimits = TextLimits

-- The game's cap on one chat message.
TextLimits.MESSAGE_MAX_BYTES = 255

-- EditBox:SetMaxBytes counts the null terminator, so one extra byte lets
-- players type a full message.
TextLimits.INPUT_MAX_BYTES = TextLimits.MESSAGE_MAX_BYTES + 1

-- A long whisper goes out in up to MAX_PARTS whispers of MESSAGE_MAX_BYTES each.
TextLimits.LONG_MESSAGE_MAX_BYTES = 799
TextLimits.LONG_INPUT_MAX_BYTES = TextLimits.LONG_MESSAGE_MAX_BYTES + 1
TextLimits.MAX_PARTS = 4

-- A Battle.net whisper carries a whole long message in one part.
TextLimits.BNET_PART_BYTES = TextLimits.LONG_MESSAGE_MAX_BYTES

local function isContinuationByte(byte)
  return byte ~= nil and byte >= 0x80 and byte < 0xC0
end

-- Trimmed text, or nil when blank or not a string.
function TextLimits.Trim(text)
  if type(text) ~= "string" then
    return nil
  end
  local trimmed = string.match(text, "^%s*(.-)%s*$")
  if trimmed == "" then
    return nil
  end
  return trimmed
end

-- Cut to at most maxBytes bytes, never through a UTF-8 continuation byte.
function TextLimits.CapBytes(text, maxBytes)
  if type(text) ~= "string" then
    return nil
  end
  if type(maxBytes) ~= "number" or maxBytes ~= maxBytes or maxBytes <= 0 then
    return ""
  end
  if #text <= maxBytes then
    return text
  end
  local cut = maxBytes
  while cut > 0 and isContinuationByte(string.byte(text, cut + 1)) do
    cut = cut - 1
  end
  return string.sub(text, 1, cut)
end

-- Cut to at most maxChars characters (UTF-8 aware).
function TextLimits.CapChars(text, maxChars)
  if type(text) ~= "string" then
    return nil
  end
  local chars = 0
  for index = 1, #text do
    if not isContinuationByte(string.byte(text, index)) then
      chars = chars + 1
      if chars > maxChars then
        return string.sub(text, 1, index - 1)
      end
    end
  end
  return text
end
