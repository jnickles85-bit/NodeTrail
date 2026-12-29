-- MightiePack / Modules / Whispers / Emoji.lua
--
-- The composer emoji palette's data and insert maths (Bundle B, parity
-- Card 5). The original's reference PNGs are not on this desktop, so the
-- set is a WoW-safe one: dingbat / symbol glyphs in the 3-byte UTF-8
-- range plus ASCII faces — no 4-byte pictographic emoji, which the
-- client's font is not guaranteed to carry. Picking an entry inserts
-- the ACTUAL character into the composer at the caret (no shortcode
-- system is invented: the text that ships is the character itself).
--
-- Byte cost is the honest measure on this client: one chat message is
-- capped at TextLimits.MESSAGE_MAX_BYTES (255) and the composer at
-- LONG_MESSAGE_MAX_BYTES (799), so an insert that would push the box
-- past its cap is refused before anything changes, and every splice
-- stays on a UTF-8 character boundary (a caret inside a multi-byte
-- sequence backs up to the lead byte).

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Emoji = {}
W.Emoji = Emoji

-- Hearts, hands, faces and symbols, in palette order (8 columns x 4 rows).
-- `label` is the screen-reader / tooltip word for the glyph.
Emoji.LIST = {
  { text = "♥", label = "Heart" }, { text = "❤", label = "Heart (filled)" },
  { text = "♡", label = "Heart (outline)" }, { text = "★", label = "Star" },
  { text = "☆", label = "Star (outline)" }, { text = "♦", label = "Diamond" },
  { text = "♣", label = "Club" }, { text = "♠", label = "Spade" },
  { text = "✋", label = "Raised hand" }, { text = "✌", label = "Peace sign" },
  { text = "✊", label = "Fist" }, { text = "☝", label = "Point up" },
  { text = "☺", label = "Smiley" }, { text = "☻", label = "Smiley (filled)" },
  { text = ":-)", label = "Smile" }, { text = ":-(", label = "Frown" },
  { text = ";-)", label = "Wink" }, { text = ":D", label = "Grin" },
  { text = "<3", label = "Love" }, { text = "^_^", label = "Happy" },
  { text = ":o", label = "Surprised" }, { text = ":P", label = "Tongue" },
  { text = ";)", label = "Wink (short)" }, { text = "✿", label = "Flower" },
  { text = "❀", label = "Blossom" }, { text = "☀", label = "Sun" },
  { text = "☾", label = "Moon" }, { text = "☽", label = "Crescent" },
  { text = "☁", label = "Cloud" }, { text = "❄", label = "Snowflake" },
  { text = "⚡", label = "Lightning" }, { text = "♫", label = "Music" },
}

Emoji.COLUMNS = 8

function Emoji.Count()
  return #Emoji.LIST
end

function Emoji.At(index)
  return Emoji.LIST[tonumber(index) or 0]
end

-- True when `emoji` fits in a box holding `text` under `maxBytes`
-- (the composer's LONG_MESSAGE_MAX_BYTES cap by default). Byte-based,
-- so a 3-byte heart costs exactly what the client counts it as.
function Emoji.FitsIn(text, emoji, maxBytes)
  if type(text) ~= "string" or type(emoji) ~= "string" or emoji == "" then
    return false
  end
  local cap = tonumber(maxBytes)
  if cap == nil then
    local TextLimits = W.TextLimits
    cap = type(TextLimits) == "table" and TextLimits.LONG_MESSAGE_MAX_BYTES or 799
  end
  return #text + #emoji <= cap
end

local function isContinuationByte(byte)
  return byte ~= nil and byte >= 0x80 and byte < 0xC0
end

-- Splice `emoji` into `text` at byte offset `cursor`, clamped to the
-- string and backed up off any UTF-8 continuation byte. Returns the
-- new text and the caret position just past the inserted glyph
-- (in the same byte-offset space the caller passes in).
function Emoji.InsertAt(text, cursor, emoji)
  text = type(text) == "string" and text or ""
  if type(emoji) ~= "string" or emoji == "" then
    return text, #text
  end
  local pos = tonumber(cursor) or #text
  if pos < 0 then pos = 0 end
  if pos > #text then pos = #text end
  while pos > 0 and isContinuationByte(string.byte(text, pos + 1)) do
    pos = pos - 1
  end
  return text:sub(1, pos) .. emoji .. text:sub(pos + 1), pos + #emoji
end
