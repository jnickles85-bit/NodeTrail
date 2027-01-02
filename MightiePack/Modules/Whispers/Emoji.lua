-- MightiePack / Modules / Whispers / Emoji.lua
--
-- The composer emoji palette, 7-bit ASCII wire format, and render-time
-- inline texture substitution (|T...|t).
--
-- WoW's font renderer does not include most UTF-8 Unicode emoji glyphs, so
-- every picker entry stores and inserts a chat-safe printable 7-bit ASCII
-- string (bytes 32..126 only):
--   Row 1 (8 items):    native WoW raid icons ({rt1}..{rt8})
--   Rows 2-3 (16 items): vendored 128x128 4x4 atlas (whisper-emoji-atlas.tga)
--   Row 4 (8 items):    pure 7-bit ASCII classic emoticons
--
-- Graphical icons render in picker cells via SetTexCoord and inside chat
-- bubbles via Emoji.RenderText at display time ONLY — stored message history
-- and outgoing SendChatMessage strings are never mutated, and WoW hyperlinks
-- (|H...|h...|h), existing textures (|T...|t), and colour codes are preserved
-- verbatim. Texture paths come from pkg.Theme (no literals here).

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Emoji = {}
W.Emoji = Emoji

Emoji.COLUMNS = 8

-- 32 entries (8 columns x 4 rows). Every `text` is strictly printable 7-bit
-- ASCII (byte 32..126). `key` is the wire-safe reaction token (Comm.lua's
-- isEmojiKey: ^[%w_%-]+$, <= 24).
Emoji.LIST = {
  -- Row 1: Native WoW Raid Target Icons ({rt1}..{rt8}) on 4x4 256x256 sheet
  { text = "{rt1}", label = "Star",     key = "rt_star",     kind = "raid", col = 0, row = 0 },
  { text = "{rt2}", label = "Circle",   key = "rt_circle",   kind = "raid", col = 1, row = 0 },
  { text = "{rt3}", label = "Diamond",  key = "rt_diamond",  kind = "raid", col = 2, row = 0 },
  { text = "{rt4}", label = "Triangle", key = "rt_triangle", kind = "raid", col = 3, row = 0 },
  { text = "{rt5}", label = "Moon",     key = "rt_moon",     kind = "raid", col = 0, row = 1 },
  { text = "{rt6}", label = "Square",   key = "rt_square",   kind = "raid", col = 1, row = 1 },
  { text = "{rt7}", label = "Cross",    key = "rt_cross",    kind = "raid", col = 2, row = 1 },
  { text = "{rt8}", label = "Skull",    key = "rt_skull",    kind = "raid", col = 3, row = 1 },

  -- Row 2: Vendored 4x4 Emoji Atlas (faces + heart)
  { text = ":)",    label = "Smile",     key = "smile",     kind = "atlas", col = 0, row = 0, aliases = { ":-)" } },
  { text = ":D",    label = "Grin",      key = "grin",      kind = "atlas", col = 1, row = 0, aliases = { ":-D" } },
  { text = ";)",    label = "Wink",      key = "wink",      kind = "atlas", col = 2, row = 0, aliases = { ";-)" } },
  { text = "xD",    label = "Laugh",     key = "laugh",     kind = "atlas", col = 3, row = 0, aliases = { "XD" } },
  { text = ":(",    label = "Sad",       key = "sad",       kind = "atlas", col = 0, row = 1, aliases = { ":-(" } },
  { text = ":P",    label = "Tongue",    key = "tongue",    kind = "atlas", col = 1, row = 1, aliases = { ":-P", ":p", ":-p" } },
  { text = ":o",    label = "Surprised", key = "surprised", kind = "atlas", col = 2, row = 1, aliases = { ":O", ":-o", ":-O" } },
  { text = "<3",    label = "Heart",     key = "heart",     kind = "atlas", col = 3, row = 1 },

  -- Row 3: Vendored 4x4 Emoji Atlas (reactions & RPG glyphs)
  { text = "+1",       label = "Thumbs Up", key = "thumbs_up", kind = "atlas", col = 0, row = 2, aliases = { ":+1:" } },
  { text = ":fire:",   label = "Fire",      key = "fire",      kind = "atlas", col = 1, row = 2 },
  { text = ":rip:",    label = "RIP",       key = "rip",       kind = "atlas", col = 2, row = 2 },
  { text = ":sword:",  label = "Swords",    key = "swords",    kind = "atlas", col = 3, row = 2 },
  { text = ":shield:", label = "Shield",    key = "shield",    kind = "atlas", col = 0, row = 3 },
  { text = ":ok:",     label = "Checkmark", key = "check",     kind = "atlas", col = 1, row = 3, aliases = { ":check:" } },
  { text = ":?:",      label = "Question",  key = "question",  kind = "atlas", col = 2, row = 3 },
  { text = ":gg:",     label = "GG Star",   key = "gg",        kind = "atlas", col = 3, row = 3 },

  -- Row 4: Pure 7-bit ASCII text emoticons
  { text = "^_^",  label = "Happy",   key = "happy",   kind = "ascii" },
  { text = "-__-", label = "Deadpan", key = "deadpan", kind = "ascii" },
  { text = ":/",   label = "Unsure",  key = "unsure",  kind = "ascii" },
  { text = "T_T",  label = "Crying",  key = "crying",  kind = "ascii" },
  { text = "o/",   label = "Wave",    key = "wave",    kind = "ascii" },
  { text = "\\o/", label = "Cheer",   key = "cheer",   kind = "ascii" },
  { text = "o7",   label = "Salute",  key = "salute",  kind = "ascii" },
  { text = ">_<",  label = "Cringe",  key = "cringe",  kind = "ascii" },
}

-- Lookup tables built once at load.
local RAID_BY_NUM = {}
local ATLAS_BY_TOKEN = {}
local BY_KEY = {}
for _, entry in ipairs(Emoji.LIST) do
  if type(entry.key) == "string" then
    BY_KEY[entry.key] = entry
  end
  if entry.kind == "raid" then
    local n = tonumber(string.match(entry.text, "^%{rt(%d)%}$"))
    if n then RAID_BY_NUM[n] = entry end
  elseif entry.kind == "atlas" then
    ATLAS_BY_TOKEN[entry.text] = entry
    if type(entry.aliases) == "table" then
      for _, alias in ipairs(entry.aliases) do
        ATLAS_BY_TOKEN[alias] = entry
      end
    end
  end
end

-- Legacy reaction keys added in df7d7bb6 and dropped in 1a54265d mapped to valid current BY_KEY entries so older persisted reactions continue to resolve and render.
local LEGACY_KEY_ALIASES = {
  heart_filled  = "heart",
  heart_outline = "heart",
  love          = "heart",
  frown         = "sad",
  wink_short    = "wink",
  smiley        = "smile",
  smiley_filled = "smile",
  star          = "rt_star",
  star_outline  = "rt_star",
  diamond       = "rt_diamond",
  moon          = "rt_moon",
  crescent      = "rt_moon",
  hand          = "wave",
  peace         = "thumbs_up",
  fist          = "thumbs_up",
  point_up      = "thumbs_up",
  lightning     = "fire",
  sun           = "rt_star",
  music         = "cheer",
  flower        = "happy",
  blossom       = "happy",
  cloud         = "unsure",
  snowflake     = "rt_diamond",
  club          = "rt_cross",
  spade         = "swords",
}

function Emoji.ByKey(key)
  if type(key) ~= "string" then
    return nil
  end
  local entry = BY_KEY[key]
  if entry ~= nil then
    return entry
  end
  local alias = LEGACY_KEY_ALIASES[key]
  if alias ~= nil then
    return BY_KEY[alias]
  end
  return nil
end

function Emoji.Count()
  return #Emoji.LIST
end

function Emoji.At(index)
  return Emoji.LIST[tonumber(index) or 0]
end

-- True iff `text` is a non-empty string containing strictly printable 7-bit
-- ASCII characters (byte 32..126).
function Emoji.IsAscii(text)
  if type(text) ~= "string" or text == "" then
    return false
  end
  for i = 1, #text do
    local b = string.byte(text, i)
    if b == nil or b < 32 or b > 126 then
      return false
    end
  end
  return true
end

-- Return texture path, UV coords, sheet dimensions, and pixel rect for a
-- graphical entry:
--   path, u1, u2, v1, v2, texW, texH, px1, px2, py1, py2
-- Returns nil for pure ASCII entries or when Theme paths are unavailable.
function Emoji.TexSpec(entry)
  if type(entry) ~= "table" then
    return nil
  end
  local T = pkg.Theme
  if type(T) ~= "table" then
    return nil
  end
  local col = tonumber(entry.col) or 0
  local row = tonumber(entry.row) or 0
  if entry.kind == "raid" then
    local path = type(T.tex) == "table" and T.tex.raidIcons or nil
    if type(path) ~= "string" or path == "" then
      return nil
    end
    local u1, u2 = col * 0.25, (col + 1) * 0.25
    local v1, v2 = row * 0.25, (row + 1) * 0.25
    return path, u1, u2, v1, v2, 256, 256, col * 64, (col + 1) * 64, row * 64, (row + 1) * 64
  elseif entry.kind == "atlas" then
    if type(T.whispersMedia) ~= "table" or type(T.WhispersMediaPath) ~= "function" then
      return nil
    end
    local path = T.WhispersMediaPath(T.whispersMedia.emojiAtlas)
    if type(path) ~= "string" or path == "" then
      return nil
    end
    local u1, u2 = col * 0.25, (col + 1) * 0.25
    local v1, v2 = row * 0.25, (row + 1) * 0.25
    return path, u1, u2, v1, v2, 128, 128, col * 32, (col + 1) * 32, row * 32, (row + 1) * 32
  end
  return nil
end

-- Build a WoW inline texture escape (|T...|t) for a raid/atlas entry, or
-- return the entry's plain ASCII text for ascii entries / missing Theme paths.
function Emoji.InlineMarkup(entry, size)
  if type(entry) ~= "table" then
    return ""
  end
  if entry.kind ~= "raid" and entry.kind ~= "atlas" then
    return tostring(entry.text or "")
  end
  local path, _, _, _, _, texW, texH, px1, px2, py1, py2 = Emoji.TexSpec(entry)
  if not path then
    return tostring(entry.text or "")
  end
  local sz = math.max(8, math.floor(tonumber(size) or 16))
  return string.format("|T%s:%d:%d:0:0:%d:%d:%d:%d:%d:%d|t",
    path, sz, sz, texW, texH, px1, px2, py1, py2)
end

local function renderPlainSpan(span, size)
  if span == "" then
    return span
  end
  -- 1. Replace {rt1}..{rt8} markers (case-insensitive) anywhere in plain text.
  local out = string.gsub(span, "{[rR][tT]([1-8])}", function(num)
    local entry = RAID_BY_NUM[tonumber(num)]
    if entry ~= nil then
      return Emoji.InlineMarkup(entry, size)
    end
    return "{rt" .. num .. "}"
  end)
  -- 2. Replace exact whitespace-delimited whole-token atlas emoticons/shortcodes
  --    so URLs (https://...), timestamps (4:19), and mid-word strings stay intact.
  out = string.gsub(out, "%S+", function(tok)
    local entry = ATLAS_BY_TOKEN[tok]
    if entry ~= nil then
      return Emoji.InlineMarkup(entry, size)
    end
    return tok
  end)
  return out
end

-- Render-time-only substitution: converts {rt1}..{rt8} and exact whole-token
-- atlas emoticons/shortcodes to inline |T...|t texture escapes while leaving
-- stored message text, outgoing chat, and WoW hyperlinks (|H...|h...|h),
-- existing |T...|t textures, and |c...|r color codes untouched.
function Emoji.RenderText(text, size)
  if type(text) ~= "string" or text == "" then
    return text or ""
  end
  local sz = tonumber(size) or 16
  local parts = {}
  local len = #text
  local pos = 1
  while pos <= len do
    local nextPipe = string.find(text, "|", pos, true)
    if nextPipe == nil then
      parts[#parts + 1] = renderPlainSpan(string.sub(text, pos), sz)
      break
    end
    if nextPipe > pos then
      parts[#parts + 1] = renderPlainSpan(string.sub(text, pos, nextPipe - 1), sz)
    end
    local tag = string.sub(text, nextPipe, nextPipe + 1)
    if tag == "|H" then
      -- Hyperlink: |H<payload>|h<label>|h — preserve verbatim.
      local h1 = string.find(text, "|h", nextPipe + 2, true)
      if h1 then
        local h2 = string.find(text, "|h", h1 + 2, true)
        if h2 then
          parts[#parts + 1] = string.sub(text, nextPipe, h2 + 1)
          pos = h2 + 2
        else
          parts[#parts + 1] = string.sub(text, nextPipe, h1 + 1)
          pos = h1 + 2
        end
      else
        parts[#parts + 1] = string.sub(text, nextPipe)
        break
      end
    elseif tag == "|T" then
      -- Existing texture escape: |T...|t — preserve verbatim.
      local tEnd = string.find(text, "|t", nextPipe + 2, true)
      if tEnd then
        parts[#parts + 1] = string.sub(text, nextPipe, tEnd + 1)
        pos = tEnd + 2
      else
        parts[#parts + 1] = string.sub(text, nextPipe)
        break
      end
    elseif tag == "|c" and nextPipe + 9 <= len
      and string.match(string.sub(text, nextPipe + 2, nextPipe + 9), "^%x%x%x%x%x%x%x%x$") then
      parts[#parts + 1] = string.sub(text, nextPipe, nextPipe + 9)
      pos = nextPipe + 10
    elseif tag == "|r" then
      parts[#parts + 1] = "|r"
      pos = nextPipe + 2
    else
      parts[#parts + 1] = "|"
      pos = nextPipe + 1
    end
  end
  return table.concat(parts)
end

-- True when `emoji` fits in a box holding `text` under `maxBytes`
-- (the composer's LONG_MESSAGE_MAX_BYTES cap by default).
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
-- new text and the caret position just past the inserted string.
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
