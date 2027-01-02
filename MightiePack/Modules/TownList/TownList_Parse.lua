-- MightiePack / Modules / TownList / TownList_Parse.lua
--
-- The TownList shared parser (quick-add and /mp shop both feed it). Pure Lua
-- 5.1 — no WoW globals, no client reads: it turns one line of text into one
-- entry description and never looks anything up.
--
--   local Parse = pkg.TownList.Parse
--   local parsed, err = Parse.Parse(line)
--
-- What it accepts (the settled design, 2026-12-27):
--
--   * an item link, or a typed item name;
--   * a quantity EITHER side: "5 Linen Cloth", "5x Linen Cloth", "x5 Linen Cloth",
--     "Linen Cloth 5", "Linen Cloth x5", "Linen Cloth 5x";
--   * a link ALONE is 1 ("[Linen Cloth]" with no number is one Linen Cloth);
--   * `restock` / `keep` keywords, leading or trailing: "restock 20 Linen Cloth",
--     "keep 5 [link]", "Linen Cloth 20 restock" — the entry kind becomes restock
--     and the quantity is the keep-at-least-N target (default 1);
--   * `shared` / `all` prefixes (account scope);
--   * anything else (plain text) is a note.
--
-- The one rule that decides item-vs-note, stated once so nobody has to guess:
--
--   AN ITEM NEEDS PROOF: a link, a quantity, or a restock/keep keyword.
--   Bare typed text has none of those, so it is a NOTE. "Linen Cloth" alone is
--   the note "Linen Cloth"; "Linen Cloth 1" is a one-off item. A link needs no
--   proof — it already names the item — which is why a link alone is 1.
--
--   A number that is not at an edge (a leading or trailing quantity token) is
--   mid-text, and mid-text numbers stay notes: "buy 20 Linen Cloth" and
--   "Linen Cloth for 3 alts" are notes. A trailing or leading number token
--   like "Elixir 2" parses as a quantity (oneoff "Elixir", qty 2), while a
--   mid-text number ("Elixir 2 Potion") or a word carrying attached digits
--   ("Elixir2") stays a note.
--
--   Because a leading/trailing number wins, a note that really does start or
--   end with a number needs the escape keyword: "note 3 alts need this" stores
--   the note "3 alts need this" verbatim (everything after the leading `note`
--   keyword is the note, unparsed).
--
-- Scopes: restock is per-character ALWAYS (the design never allows an account
-- restock), so a `shared`/`all` prefix on a restock is ignored and reported in
-- `warnings`. oneoff and note default to account scope.
--
-- Result (or nil, err):
--   {
--     kind    = "oneoff" | "restock" | "note",
--     scope   = "account" | "char",
--     target  = <number>,          -- oneoff / restock; nil for note
--     itemID  = <number> or nil,   -- from the link; nil for a typed name
--     name    = <string> or nil,   -- link text or the typed name, trimmed
--     link    = <string> or nil,   -- the raw |Hitem:...|h[...]|h link
--     text    = <string> or nil,   -- note text (kind == "note")
--     warnings= { <string>, ... } or nil,
--   }
--
-- Errors (parsed == nil, err == string): empty input, nothing but keywords, a
-- quantity that is not 1..9999, or two different quantities on one line.

local _, pkg = ...
pkg = pkg or {}
local T = pkg.TownList or {}
pkg.TownList = T

local Parse = {}
T.Parse = Parse

Parse.MAX_QTY = 9999

local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function splitWords(s)
  local out = {}
  for word in s:gmatch("%S+") do
    out[#out + 1] = word
  end
  return out
end

-- A quantity token: "20", "20x", "x20" (the x is case-insensitive). Anything
-- else — including "x" alone or a word that merely contains digits — is nil.
function Parse.Quantity(token)
  if type(token) ~= "string" then
    return nil
  end
  local digits = token:match("^(%d+)$")
    or token:match("^(%d+)[xX]$")
    or token:match("^[xX](%d+)$")
  if not digits then
    return nil
  end
  return tonumber(digits)
end

-- Finds the first valid `|Hitem:<id>...|h[Name]|h` link in `text`, skipping
-- any malformed `|Hitem:` occurrences. Returns:
--   itemID (number), name (string, may be ""), link (the raw text),
--   startPos, endPos (1-based inclusive offsets of the whole link — a leading
--   |c........ or |cn...: colour code and a trailing |r are part of it when
--   present).
function Parse.ExtractLink(text)
  if type(text) ~= "string" then
    return nil
  end
  local searchFrom = 1
  while true do
    local hStart = text:find("|Hitem:", searchFrom, true)
    if not hStart then
      return nil
    end
    local rest = text:sub(hStart)
    local digits, name, stop = rest:match("^|Hitem:(%d+)[^|]*|h%[([^%]]*)%]|h()")
    if digits then
      local endPos = hStart + stop - 2
      if text:sub(endPos + 1, endPos + 2) == "|r" then
        endPos = endPos + 2
      end
      local startPos = hStart
      local prefix = text:sub(1, hStart - 1)
      local colourStart = prefix:match("()|c%x%x%x%x%x%x%x%x$")
        or prefix:match("()|cn[^:|]+:$")
      if colourStart then
        startPos = colourStart
      end
      local link = text:sub(startPos, endPos)
      return tonumber(digits), name, link, startPos, endPos
    end
    searchFrom = hStart + 7
  end
end

-- Returns an error message, or nil when the quantity token is acceptable.
local function checkQty(qty)
  if not qty then
    return nil
  end
  if qty < 1 then
    return "quantity must be at least 1"
  end
  if qty > Parse.MAX_QTY then
    return "quantity is too large (max " .. Parse.MAX_QTY .. ")"
  end
  return nil
end

local function itemResult(kind, scope, target, itemID, name, link, warnings, shared)
  local out = {
    kind = kind,
    scope = scope,
    target = target,
    itemID = itemID,
    name = name,
    link = link,
  }
  local list = {}
  if kind == "restock" and shared then
    list[#list + 1] = "restock is per-character; shared/all ignored"
  end
  if warnings then
    for i = 1, #warnings do
      list[#list + 1] = warnings[i]
    end
  end
  if #list > 0 then
    out.warnings = list
  end
  return out
end

local function noteResult(text)
  return { kind = "note", scope = "account", text = text }
end

-- The link path: everything outside the link is read as quantity / keyword /
-- scope tokens; stray words are ignored with a warning (the link itself is the
-- item, so the entry is always created).
local function parseAroundLink(input, itemID, linkName, link, startPos, endPos)
  local before = startPos > 1 and input:sub(1, startPos - 1) or ""
  local after = endPos < #input and input:sub(endPos + 1) or ""
  local qty, restock, shared = nil, false, false
  local stray = {}
  for _, token in ipairs(splitWords(before .. " " .. after)) do
    local lower = token:lower()
    local q = Parse.Quantity(token)
    if q then
      if qty and qty ~= q then
        return nil, ("conflicting quantities (%d and %d)"):format(qty, q)
      end
      qty = q
    elseif lower == "restock" or lower == "keep" then
      restock = true
    elseif lower == "shared" or lower == "all" then
      shared = true
    else
      stray[#stray + 1] = token
    end
  end
  local err = checkQty(qty)
  if err then
    return nil, err
  end
  local warnings = {}
  if #stray > 0 then
    warnings[#warnings + 1] = "ignored extra text: " .. table.concat(stray, " ")
  end
  local kind = restock and "restock" or "oneoff"
  local scope = restock and "char" or "account"
  local name = (linkName and linkName ~= "") and linkName or nil
  return itemResult(kind, scope, qty or 1, itemID, name, link, warnings, shared)
end

-- The typed path: peel quantity / keyword / scope tokens off both ends; what
-- is left is the item name. Nothing peelable -> a note.
local function parseTyped(input, words)
  local count = #words
  local first, last = 1, count
  local qty, restock, shared = nil, false, false
  local conflict = nil

  local function noteQty(q)
    if qty ~= nil and qty ~= q then
      conflict = { qty, q }
    else
      qty = q
    end
  end

  while first <= last do
    local token = words[first]
    local lower = token:lower()
    local q = Parse.Quantity(token)
    if q ~= nil then
      noteQty(q)
    elseif lower == "restock" or lower == "keep" then
      restock = true
    elseif lower == "shared" or lower == "all" then -- prefixes only
      shared = true
    else
      break
    end
    first = first + 1
  end

  while last >= first do
    local token = words[last]
    local lower = token:lower()
    local q = Parse.Quantity(token)
    if q ~= nil then
      noteQty(q) -- quantity either side
    elseif lower == "restock" or lower == "keep" then
      restock = true
    else
      break
    end
    last = last - 1
  end

  if conflict then
    return nil, ("conflicting quantities (%d and %d)"):format(conflict[1], conflict[2])
  end
  local err = checkQty(qty)
  if err then
    return nil, err
  end

  if first > last then
    return nil, "missing item name"
  end

  -- a number anywhere inside the name is mid-text: the whole line is a note
  for i = first, last do
    if words[i]:find("%d") then
      return noteResult(input)
    end
  end

  -- no quantity and no restock keyword: plain text is a note
  if not restock and qty == nil then
    return noteResult(input)
  end

  local name = table.concat(words, " ", first, last)
  local kind = restock and "restock" or "oneoff"
  local scope = restock and "char" or "account"
  return itemResult(kind, scope, qty or 1, nil, name, nil, nil, shared)
end

function Parse.Parse(text)
  if type(text) ~= "string" then
    return nil, "nothing to add"
  end
  local input = trim(text)
  if input == "" then
    return nil, "nothing to add"
  end
  local words = splitWords(input)

  -- the `note` escape keyword: everything after it is the note, verbatim
  if words[1] and words[1]:lower() == "note" then
    local body = trim(input:sub(#words[1] + 1))
    if body == "" then
      return nil, "nothing to add"
    end
    return noteResult(body)
  end

  local itemID, linkName, link, startPos, endPos = Parse.ExtractLink(input)
  if itemID then
    return parseAroundLink(input, itemID, linkName, link, startPos, endPos)
  end

  return parseTyped(input, words)
end
