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

-- Candidate name entries, longest first. When the runtime knows the
-- full "First Surname" (fullName), the full name is the primary
-- candidate and the first name is a bare-mention fallback only: a
-- first-name hit followed by another word ("Alice Smythe") is a
-- different person's full name, never a mention of "Alice Carter".
local function candidatePatterns(playerName, fullName)
  local out = {}
  local seen = {}
  local function add(name, bare)
    local lowered = lowerOrNil(name)
    if lowered ~= nil and not seen[lowered] then
      seen[lowered] = true
      out[#out + 1] = { needle = lowered, bare = bare }
    end
  end
  if fullName ~= nil then
    add(fullName, false)
  end
  add(playerName, fullName ~= nil)
  return out
end

-- True when the UTF-8 character starting at lead byte index `idx` counts as
-- a word character for mention boundaries. Non-word punctuation/symbols
-- (ASCII non-alnum, 2-byte 0xC2 such as NBSP/«/»/·/¡/¿, 3-byte General
-- Punctuation U+2000..U+206F, CJK Symbols and Punctuation U+3000..U+303F,
-- Fullwidth ASCII forms and halfwidth CJK punctuation U+FF00..U+FF65, and
-- 4-byte emoji/symbols) act as boundaries. Name characters are not widened.
local function isWordCharAtLead(str, idx)
  if idx == nil or idx < 1 or idx > #str then
    return false
  end
  local b1 = string.byte(str, idx)
  if b1 < 128 then
    return (b1 >= 48 and b1 <= 57) or (b1 >= 65 and b1 <= 90) or (b1 >= 97 and b1 <= 122)
  end
  if b1 <= 191 then
    -- Continuation byte: inside a multi-byte character, not a boundary.
    return true
  end
  if b1 >= 194 and b1 <= 223 then
    if b1 == 194 then
      return false
    end
    return true
  end
  if b1 >= 224 and b1 <= 239 then
    local b2, b3 = string.byte(str, idx + 1, idx + 2)
    if b1 == 226 then
      -- General Punctuation U+2000..U+206F
      if b2 == 128 and b3 ~= nil and b3 >= 128 and b3 <= 191 then
        return false
      end
      if b2 == 129 and b3 ~= nil and b3 >= 128 and b3 <= 175 then
        return false
      end
    elseif b1 == 227 then
      -- CJK Symbols and Punctuation U+3000..U+303F (　、。「」 etc.)
      if b2 == 128 and b3 ~= nil and b3 >= 128 and b3 <= 191 then
        return false
      end
    elseif b1 == 239 then
      -- Fullwidth ASCII forms and halfwidth CJK punctuation U+FF00..U+FF65
      -- (，：；！？（） fullwidth digits/letters Ａ..Ｚ ａ..ｚ and ｡｢｣､･)
      if b2 == 188 and b3 ~= nil and b3 >= 128 and b3 <= 191 then
        return false
      end
      if b2 == 189 and b3 ~= nil and b3 >= 128 and b3 <= 165 then
        return false
      end
    end
    return true
  end
  if b1 >= 240 then
    return false
  end
  return false
end

local function isWordCharBefore(str, s)
  local i = s - 1
  if i < 1 then
    return false
  end
  local steps = 0
  while i >= 1 and steps < 3 do
    local b = string.byte(str, i)
    if b < 128 or b >= 192 then
      break
    end
    i = i - 1
    steps = steps + 1
  end
  return isWordCharAtLead(str, i)
end

local function isWordCharAfter(str, e)
  return isWordCharAtLead(str, e + 1)
end

-- The escape segment starting at `pos` (text:sub(pos, pos) == "|"), or nil
-- when the pipe does not open a recognised escape: the segment is then
-- plain text and the caller advances one character.
local function escapeSegment(text, pos)
  local c2 = string.sub(text, pos + 1, pos + 1)
  if c2 == "|" then
    return string.sub(text, pos, pos + 1), pos + 2
  end
  if c2 == "r" then
    return string.sub(text, pos, pos + 1), pos + 2
  end
  if c2 == "H" then
    -- |H<id>|h<display>|h — the whole link, display text included.
    local close1 = string.find(text, "|h", pos + 2, true)
    if close1 == nil then
      return nil
    end
    local close2 = string.find(text, "|h", close1 + 2, true)
    if close2 == nil then
      return string.sub(text, pos, close1 + 1), close1 + 2
    end
    return string.sub(text, pos, close2 + 1), close2 + 2
  end
  if c2 == "c" then
    local close = string.find(text, "|r", pos + 2, true)
    if close == nil then
      return nil
    end
    return string.sub(text, pos, close + 1), close + 2
  end
  if c2 == "T" then
    local close = string.find(text, "|t", pos + 2, true)
    if close == nil then
      return nil
    end
    return string.sub(text, pos, close + 1), close + 2
  end
  if c2 == "A" then
    local close = string.find(text, "|a", pos + 2, true)
    if close == nil then
      return nil
    end
    return string.sub(text, pos, close + 1), close + 2
  end
  if c2 == "K" then
    local close = string.find(text, "|k", pos + 2, true)
    if close == nil then
      return nil
    end
    return string.sub(text, pos, close + 1), close + 2
  end
  return nil
end

-- Next match of one candidate from `pos`. `text` is the original string
-- and `loweredText` its lowercase: lowering keeps byte positions, so a
-- match position indexes both. For a bare (first-name) candidate, a hit
-- followed by whitespace + a capitalised word (capital then lowercase)
-- is a surname continuation ("Alice Smythe"), not a bare mention — skip
-- it. The test reads the ORIGINAL text: on the lowered text every
-- following word looks the same, and "alice can you help" stopped
-- matching entirely (Hark's HOLD of 0321627). A lone capital ("I",
-- "I'm") or an all-caps word (OMW, WTB) is not a surname and still
-- matches; a sentence-initial capital after the name ("Alice Can you
-- help") is indistinguishable from a surname and stays a miss — the
-- accepted tradeoff.
local function findCandidate(text, loweredText, candidate, pos)
  while pos <= #loweredText do
    local ok, s, e = pcall(string.find, loweredText, candidate.needle, pos, true)
    if not ok or s == nil then
      return nil, nil
    end
    if isWordCharBefore(loweredText, s) or isWordCharAfter(loweredText, e) then
      pos = s + 1
    elseif candidate.bare and string.sub(text, e + 1):match("^%s%u%l") ~= nil then
      pos = e + 1
    else
      return s, e
    end
  end
  return nil, nil
end

-- True when the player's name appears in `text` at a word boundary.
-- With `fullName` supplied, "@First Last" / "First Last" matches the
-- full name and a bare first name matches only when it is not part
-- of another full name. Fail closed: nil / non-string / secret /
-- empty answers false, never raises.
function Mention.Matches(text, playerName, fullName)
  if isSecret(text) or isSecret(playerName) or isSecret(fullName) then
    return false
  end
  if lowerOrNil(text) == nil then
    return false
  end
  local candidates = candidatePatterns(playerName, fullName)
  if #candidates == 0 then
    return false
  end
  -- #488 nit 7: search PLAIN segments only, tokenised exactly as
  -- HighlightText paints. The raw text can carry the name inside escape
  -- sequences — a |Hplayer:<name> link payload, a link's display text,
  -- a |c...|r span, a |T path — where the visible line never names the
  -- player. Counting those fired the mention toast/badge for lines the
  -- highlight could never paint, so the two paths disagreed.
  local pos = 1
  while pos <= #text do
    if string.sub(text, pos, pos) == "|" then
      local segment, nextPos = escapeSegment(text, pos)
      if segment ~= nil then
        pos = nextPos
      else
        -- Not an escape: the pipe is plain text (HighlightText keeps it
        -- verbatim too); step past it and keep scanning.
        pos = pos + 1
      end
    else
      local nextPipe = string.find(text, "|", pos, true) or (#text + 1)
      local segment = string.sub(text, pos, nextPipe - 1)
      local loweredSegment = lowerOrNil(segment)
      if loweredSegment ~= nil then
        for _, candidate in ipairs(candidates) do
          local s = findCandidate(segment, loweredSegment, candidate, 1)
          if s ~= nil then
            return true
          end
        end
      end
      pos = nextPipe
    end
  end
  return false
end

-- Stamp a stored line with mention = true when it names the player. Only
-- incoming user lines can be mentions; the player's own echo never is.
-- Returns true when the line is a mention.
function Mention.Mark(message, playerName, fullName)
  if type(message) ~= "table" or message.kind ~= "user" or message.direction ~= "in" then
    return false
  end
  if Mention.Matches(message.text, playerName, fullName) then
    message.mention = true
    return true
  end
  return false
end

-- Paint-time highlight: wrap the matched word(s) in an accent colour escape
-- (|cffRRGGBB ... |r). The stored text is untouched; when there is no match
-- the text is returned as received. `accentHex` is the caller-resolved
-- accent (T.R("accent")) rendered as an 8-digit hex — this module stays
-- token-free so it can be spec'd headless. With `fullName` supplied the
-- full "First Last" span is wrapped, longest match first.
--
-- The text is tokenised into escape/hyperlink segments (|H...|h...|h,
-- |c...|r, |T...|t, ||) and plain segments; only plain segments are
-- searched, so a match inside a link or a colour span never splices a
-- |cff...|r pair inside an escape sequence and corrupts it. Inside a
-- plain segment the name candidates run earliest-match-first, longest
-- on a tie (candidatePatterns is longest-first).
local function highlightPlainSegment(segment, loweredSegment, candidates, accentHex)
  local out, pos = {}, 1
  while pos <= #segment do
    local bestS, bestE = nil, nil
    for _, candidate in ipairs(candidates) do
      local s, e = findCandidate(segment, loweredSegment, candidate, pos)
      if s ~= nil and (bestS == nil or s < bestS) then
        bestS, bestE = s, e
      end
    end
    if bestS == nil then
      break
    end
    local from = bestS
    if bestS > 1 and string.sub(segment, bestS - 1, bestS - 1) == "@" then
      from = bestS - 1
    end
    out[#out + 1] = string.sub(segment, pos, from - 1)
    out[#out + 1] = "|cff" .. accentHex .. string.sub(segment, from, bestE) .. "|r"
    pos = bestE + 1
  end
  if #out == 0 then
    return segment
  end
  out[#out + 1] = string.sub(segment, pos)
  return table.concat(out)
end

function Mention.HighlightText(text, playerName, accentHex, fullName)
  if type(text) ~= "string" or text == "" then
    return text
  end
  if type(accentHex) ~= "string" or accentHex == "" then
    return text
  end
  if not Mention.Matches(text, playerName, fullName) then
    return text
  end
  local candidates = candidatePatterns(playerName, fullName)
  local out, changed, pos = {}, false, 1
  while pos <= #text do
    if string.sub(text, pos, pos) == "|" then
      local segment, nextPos = escapeSegment(text, pos)
      if segment ~= nil then
        out[#out + 1] = segment
        pos = nextPos
      else
        -- Not an escape: the pipe is plain text and is kept verbatim (the
        -- base formatter kept it too). Dropping it ate the character.
        out[#out + 1] = "|"
        changed = true
        pos = pos + 1
      end
    else
      local nextPipe = string.find(text, "|", pos, true) or (#text + 1)
      local segment = string.sub(text, pos, nextPipe - 1)
      local highlighted = highlightPlainSegment(segment, string.lower(segment), candidates, accentHex)
      if highlighted ~= segment then
        changed = true
      end
      out[#out + 1] = highlighted
      pos = nextPipe
    end
  end
  if not changed then
    return text
  end
  return table.concat(out)
end
