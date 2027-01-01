-- whispers_split_spec.lua — the Whispers 255-byte link-safe / UTF-8-safe
-- splitter (spec §11.4, §17).
--
-- Pins:
--   P1  every part is <= partBytes; a text that fits is one part (join nil);
--   P2  the parts reassemble to the original text through their `join`
--       (nil on part 1, " " when a whitespace run was dropped, "" on a hard
--       cut);
--   P3  no part cuts a |H...|h...|h link, a |c...|r colour token wrapping a
--       link, a |t closer, or a UTF-8 character — every part is valid UTF-8;
--   P4  a classic [Name (id)] quest form is never cut;
--   P5  Count() equals #Split() without allocating, for every sample;
--   P6  an uncuttable over-limit unit leaves a part over the limit
--       (HasOversizePart) — Send then sends nothing and records the whole
--       text failed (whispers_send_spec drives that path);
--   P7  TextLimits constants + UTF-8-safe caps.
--
-- Run from the repo root:  lua5.1 tests/whispers_split_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local H = dofile(root .. "/tests/support/whispers.lua")
local pkg, W = H.Load(root)
local MessageSplit = W.MessageSplit
local TextLimits = W.TextLimits

local MAX = 255

-- Byte-level UTF-8 validator: no truncated sequence, no stray continuation.
local function validUtf8(s)
  local i, n = 1, #s
  while i <= n do
    local b = string.byte(s, i)
    local need
    if b < 0x80 then
      need = 0
    elseif b >= 0xC2 and b <= 0xDF then
      need = 1
    elseif b >= 0xE0 and b <= 0xEF then
      need = 2
    elseif b >= 0xF0 and b <= 0xF4 then
      need = 3
    else
      return false
    end
    for k = 1, need do
      local c = string.byte(s, i + k)
      if c == nil or c < 0x80 or c > 0xBF then
        return false
      end
    end
    i = i + need + 1
  end
  return true
end

local function reassemble(parts)
  local out = parts[1].text
  for i = 2, #parts do
    out = out .. (parts[i].join or "") .. parts[i].text
  end
  return out
end

local function partsWithin(parts, limit)
  for _, part in ipairs(parts) do
    if #part.text > limit then
      return false, part
    end
  end
  return true
end

-- ── P1/P2: basic shapes ─────────────────────────────────────────────────────
local short = "hello there"
local one = MessageSplit.Split(short, MAX)
check(#one == 1, "a short text is one part")
check(one[1].text == short, "the single part is the whole text")
check(one[1].join == nil, "part 1 carries no join")
check(MessageSplit.Count(short, MAX) == 1, "Count of a short text is 1")
check(MessageSplit.HasOversizePart(one, MAX) == false, "a short text has no oversize part")

local exact = string.rep("a", MAX)
local exactParts = MessageSplit.Split(exact, MAX)
check(#exactParts == 1 and #exactParts[1].text == MAX, "a text of exactly partBytes is one part")
local over = string.rep("a", MAX + 1)
local overParts = MessageSplit.Split(over, MAX)
check(#overParts == 2, "one byte over the limit is two parts")
check(overParts[1].join == nil and overParts[2].join == "", "a hard cut carries join ''")
check(reassemble(overParts) == over, "a hard-cut split reassembles exactly")
check(validUtf8(overParts[2].text), "the hard-cut tail is valid UTF-8")

local words = {}
for i = 1, 120 do
  words[i] = "word" .. i
end
local sentence = table.concat(words, " ")
local parts = MessageSplit.Split(sentence, MAX)
check(#parts > 1, "a long sentence splits into multiple parts")
check(partsWithin(parts, MAX) == true, "every part is at most partBytes")
check(parts[1].join == nil, "part 1 has no join")
check(parts[2].join == " ", "a break at dropped whitespace carries join ' '")
check(reassemble(parts) == sentence, "the sentence reassembles through its joins")
for i = 2, #parts do
  check(parts[i].text:sub(1, 1) ~= " " and parts[i].text:sub(-1) ~= " ",
    "no part starts or ends with whitespace at a word break")
end

-- ── P3: links, colour tokens, escapes, UTF-8 ────────────────────────────────
local link = "|cffa335ee|Hitem:19019:0:0:0:0:0:0:0:0|h[Thunderfury, Blessed Blade of the Windseeker]|h|r"
local padded = string.rep("x", 200) .. " " .. link .. " " .. string.rep("y", 200)
local linkParts = MessageSplit.Split(padded, MAX)
check(#linkParts > 1, "a link straddling the boundary forces a split")
local linkIntact = false
for _, part in ipairs(linkParts) do
  if part.text:find(link, 1, true) then
    linkIntact = true
  end
  check(validUtf8(part.text), "link split keeps valid UTF-8")
  check(#part.text <= MAX, "a link part is within partBytes")
end
check(linkIntact, "the whole |c...|H...|h...|h|r token (colour wrapping the link) never splits")
check(reassemble(linkParts) == padded, "the link text reassembles")

-- A plain |H...|h...|h link without colour, tight against a boundary.
local bareLink = "|Hitem:6948|h[Hearthstone]|h"
local tight = string.rep("a", 240) .. bareLink .. string.rep("b", 60)
local bareParts = MessageSplit.Split(tight, MAX)
local bareIntact = false
for _, part in ipairs(bareParts) do
  if part.text:find(bareLink, 1, true) then
    bareIntact = true
  end
end
check(bareIntact, "a bare |H...|h...|h link never splits")

-- A |t texture closer and |n / || two-byte escapes are units of their own.
local withEscapes = string.rep("q", 250) .. "|TInterface\\Icons\\INV_Misc_QuestionMark:0|t" .. string.rep("z", 40)
local escParts = MessageSplit.Split(withEscapes, MAX)
check(partsWithin(escParts, MAX) == true or MessageSplit.HasOversizePart(escParts, MAX) == true,
  "a texture escape is either kept whole in a part or reported oversize")
check(reassemble(escParts) == withEscapes, "the escape text reassembles")

-- UTF-8: 2-byte, 3-byte and 4-byte characters are never cut.
local utf8Text = string.rep("ü", 100) .. " " .. string.rep("€", 60) .. " " .. string.rep("𝄞", 30)
local utf8Parts = MessageSplit.Split(utf8Text, MAX)
check(#utf8Parts > 1, "the UTF-8 sample splits")
for index, part in ipairs(utf8Parts) do
  check(validUtf8(part.text), "part " .. index .. " is valid UTF-8 (no cut character)")
  check(#part.text <= MAX, "UTF-8 part " .. index .. " is within partBytes")
end
check(partsWithin(utf8Parts, MAX) == true, "every UTF-8 part is at most partBytes")
check(reassemble(utf8Parts) == utf8Text, "the UTF-8 text reassembles")

-- ── P4: classic [Name (id)] quest form ──────────────────────────────────────
local quest = "[The Alliance Needs More Copper Bars! (1234)]"
local qt = string.rep("z", 230) .. " " .. quest .. " " .. string.rep("w", 80)
local qParts = MessageSplit.Split(qt, MAX)
local qIntact = false
for _, part in ipairs(qParts) do
  if part.text:find(quest, 1, true) then
    qIntact = true
  end
end
check(qIntact, "a classic [Name (id)] quest form never splits")
check(reassemble(qParts) == qt, "the quest-form text reassembles")

-- ── P5: Count == #Split ─────────────────────────────────────────────────────
for _, sample in ipairs({ short, exact, over, sentence, padded, tight, utf8Text, qt, "" }) do
  local split = MessageSplit.Split(sample, MAX)
  local count = MessageSplit.Count(sample, MAX)
  check(count == #split, ("Count matches #Split for a %d-byte sample (count %d, parts %d)"):format(#sample, count, #split))
end

-- ── P6: an uncuttable over-limit unit ───────────────────────────────────────
local giantLink = "|Hitem:1|h[" .. string.rep("A", 300) .. "]|h"
local giantParts = MessageSplit.Split(giantLink, MAX)
check(#giantParts == 1, "an uncuttable link is one (oversize) part")
check(#giantParts[1].text > MAX, "the oversize part is over the limit")
check(MessageSplit.HasOversizePart(giantParts, MAX) == true,
  "HasOversizePart reports the uncuttable unit — Send refuses the send")

-- ── P7: TextLimits ──────────────────────────────────────────────────────────
check(TextLimits.MESSAGE_MAX_BYTES == 255, "MESSAGE_MAX_BYTES is 255")
check(TextLimits.INPUT_MAX_BYTES == 256, "INPUT_MAX_BYTES is 256 (EditBox counts the terminator)")
check(TextLimits.LONG_MESSAGE_MAX_BYTES == 799, "LONG_MESSAGE_MAX_BYTES is 799")
check(TextLimits.LONG_INPUT_MAX_BYTES == 800, "LONG_INPUT_MAX_BYTES is 800")
check(TextLimits.MAX_PARTS == 4, "MAX_PARTS is 4")
check(TextLimits.BNET_PART_BYTES == 799, "BNET_PART_BYTES is 799 (one BN part holds a long message)")
check(TextLimits.Trim("  hi  ") == "hi", "Trim strips surrounding whitespace")
check(TextLimits.Trim("   ") == nil, "Trim of whitespace is nil")
check(TextLimits.Trim(nil) == nil, "Trim of nil is nil")

local cut = TextLimits.CapBytes("aü", 2) -- "a" + first byte of ü: must back off to "a"
check(cut == "a", "CapBytes never cuts through a UTF-8 character, got " .. tostring(cut))
check(TextLimits.CapBytes("aü", 3) == "aü", "CapBytes keeps a whole character that fits")
check(validUtf8(TextLimits.CapBytes(utf8Text, 100)), "CapBytes output is valid UTF-8")

local chars = TextLimits.CapChars("ü€𝄞x", 3)
check(chars == "ü€𝄞", "CapChars counts characters, not bytes")
check(validUtf8(chars), "CapChars output is valid UTF-8")

-- ── B4-61 (legs 9 & 10): CapBytes bad limits + HasOversizePart default 255 ──
local nanLimit = 0 / 0
check(TextLimits.CapBytes("hello", 0) == "", "B4-61 leg 9: CapBytes returns '' for 0")
check(TextLimits.CapBytes("hello", -5) == "", "B4-61 leg 9: CapBytes returns '' for negative maxBytes")
check(TextLimits.CapBytes("hello", nanLimit) == "", "B4-61 leg 9: CapBytes returns '' for NaN maxBytes")
check(TextLimits.CapBytes("hello", "bad") == "", "B4-61 leg 9: CapBytes returns '' for non-number maxBytes")
check(MessageSplit.HasOversizePart({ { text = string.rep("a", 255) } }) == false,
  "B4-61 leg 10: HasOversizePart defaults partBytes to 255 (255 fits)")
check(MessageSplit.HasOversizePart({ { text = string.rep("a", 256) } }) == true,
  "B4-61 leg 10: HasOversizePart defaults partBytes to 255 (256 overflows)")

if failed == 0 then
  print(("whispers_split_spec: ok (%d checks)"):format(checks))
else
  print(("whispers_split_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
