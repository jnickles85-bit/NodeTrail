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
-- `label` is the screen-reader / tooltip word for the glyph; `key` is the
-- wire-safe reaction token (Comm.lua's isEmojiKey: ^[%w_%-]+$, <= 24) that
-- rides the 1|R| payload — the glyph itself never goes on the wire.
Emoji.LIST = {
  { text = "♥", label = "Heart", key = "heart" }, { text = "❤", label = "Heart (filled)", key = "heart_filled" },
  { text = "♡", label = "Heart (outline)", key = "heart_outline" }, { text = "★", label = "Star", key = "star" },
  { text = "☆", label = "Star (outline)", key = "star_outline" }, { text = "♦", label = "Diamond", key = "diamond" },
  { text = "♣", label = "Club", key = "club" }, { text = "♠", label = "Spade", key = "spade" },
  { text = "✋", label = "Raised hand", key = "hand" }, { text = "✌", label = "Peace sign", key = "peace" },
  { text = "✊", label = "Fist", key = "fist" }, { text = "☝", label = "Point up", key = "point_up" },
  { text = "☺", label = "Smiley", key = "smiley" }, { text = "☻", label = "Smiley (filled)", key = "smiley_filled" },
  { text = ":-)", label = "Smile", key = "smile" }, { text = ":-(", label = "Frown", key = "frown" },
  { text = ";-)", label = "Wink", key = "wink" }, { text = ":D", label = "Grin", key = "grin" },
  { text = "<3", label = "Love", key = "love" }, { text = "^_^", label = "Happy", key = "happy" },
  { text = ":o", label = "Surprised", key = "surprised" }, { text = ":P", label = "Tongue", key = "tongue" },
  { text = ";)", label = "Wink (short)", key = "wink_short" }, { text = "✿", label = "Flower", key = "flower" },
  { text = "❀", label = "Blossom", key = "blossom" }, { text = "☀", label = "Sun", key = "sun" },
  { text = "☾", label = "Moon", key = "moon" }, { text = "☽", label = "Crescent", key = "crescent" },
  { text = "☁", label = "Cloud", key = "cloud" }, { text = "❄", label = "Snowflake", key = "snowflake" },
  { text = "⚡", label = "Lightning", key = "lightning" }, { text = "♫", label = "Music", key = "music" },
}

-- The palette entry for a reaction wire key, or nil when no entry carries
-- it. A stored reaction whose key this client does not know renders as
-- nothing — never a guessed glyph.
function Emoji.ByKey(key)
  if type(key) ~= "string" then
    return nil
  end
  for _, entry in ipairs(Emoji.LIST) do
    if entry.key == key then
      return entry
    end
  end
  return nil
end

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
