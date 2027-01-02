-- townlist_parse_spec.lua — the TownList shared parser (Parse.Parse).
--
-- Pins:
--   P1  a link alone is 1 oneoff, itemID + name + raw link captured, account scope;
--   P2  the raw link keeps its colour codes and |r; a bare |Hitem link works too;
--   P3  a quantity either side of a link (5 [link], [link] x5, x5 [link]);
--   P4  typed names: quantity either side, 5 / 5x / x5 forms; itemID stays nil;
--   P5  restock / keep keywords, leading or trailing; bare "restock <name>" = 1;
--   P6  restock is per-character ALWAYS — shared/all on a restock is ignored and
--       reported in warnings;
--   P7  shared / all prefixes on a oneoff still land in account scope;
--   P8  plain text is a note; the note text is the trimmed line verbatim;
--   P9  mid-text numbers stay notes ("buy 20 Linen Cloth", "Linen Cloth for 3
--       alts", "Linen 5 Cloth");
--   P10 the `note` escape keyword: everything after a leading `note` is the
--       note, verbatim — even a leading number or a link;
--   P11 errors: empty, nothing but keywords, conflicting quantities, 0,
--       over MAX_QTY, non-string;
--   P12 stray words around a link are ignored with a warning, the item is added;
--   P13 keywords are case-insensitive, the typed name keeps its case, inner
--       whitespace in a typed name collapses;
--   P14 punctuation in a typed name survives ("Formula: Minor Healing Potion 2").
--
-- Run from the repo root:  lua5.1 tests/townlist_parse_spec.lua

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

local H = dofile(root .. "/tests/support/townlist.lua")
local _, T = H.Load(root)
local Parse = T.Parse

local COLOR = "|cffffffff"
local RAW = COLOR .. "|Hitem:2589::::::::1::::|h[Linen Cloth]|h|r"
local BARE = "|Hitem:2589:0:0:0:0:0:0:0|h[Linen Cloth]|h"

local function parse(text)
  local out = Parse.Parse(text)
  assert(out, "expected a parse result for " .. tostring(text))
  return out
end

local function err(text)
  local out, message = Parse.Parse(text)
  assert(out == nil, "expected an error for " .. tostring(text))
  return message
end

-- ── P1: a link alone is 1 oneoff ────────────────────────────────────────────
local p = parse(RAW)
check(p.kind == "oneoff", "P1: a link alone is a oneoff")
check(p.target == 1, "P1: a link alone is 1")
check(p.itemID == 2589, "P1: itemID comes out of the link")
check(p.name == "Linen Cloth", "P1: name comes out of the link brackets")
check(p.link == RAW, "P1: the raw link is kept")
check(p.scope == "account", "P1: oneoff defaults to account scope")
check(p.warnings == nil, "P1: a clean link has no warnings")

-- ── P2: link shapes ─────────────────────────────────────────────────────────
local bare = parse("get " .. BARE .. " later")
check(bare.itemID == 2589, "P2: a bare |Hitem link still yields the itemID")
check(bare.link == BARE, "P2: the bare link is kept without inventing colour codes")
check(bare.name == "Linen Cloth", "P2: bare link name")
check(bare.warnings and #bare.warnings == 1, "P2: stray words around a link warn")

-- ── P3: quantity either side of a link ──────────────────────────────────────
check(parse("5 " .. RAW).target == 5, "P3: leading quantity before a link")
check(parse("x5 " .. RAW).target == 5, "P3: leading x5 before a link")
check(parse("5x " .. RAW).target == 5, "P3: leading 5x before a link")
check(parse(RAW .. " 5").target == 5, "P3: trailing quantity after a link")
check(parse(RAW .. " x5").target == 5, "P3: trailing x5 after a link")
check(parse(RAW .. " 5x").target == 5, "P3: trailing 5x after a link")
check(parse("5 " .. RAW).kind == "oneoff", "P3: quantity does not change the kind")
check(parse("5 " .. RAW).itemID == 2589, "P3: quantity around a link keeps the itemID")

-- ── P4: typed names, quantity either side ───────────────────────────────────
local t1 = parse("5 Linen Cloth")
check(t1.kind == "oneoff", "P4: typed name + quantity is a oneoff")
check(t1.target == 5, "P4: leading typed quantity")
check(t1.name == "Linen Cloth", "P4: typed name kept")
check(t1.itemID == nil, "P4: a typed name stays unresolved (itemID nil)")
check(t1.scope == "account", "P4: typed oneoff defaults to account")

local t2 = parse("Linen Cloth 20")
check(t2.target == 20, "P4: trailing typed quantity")
check(t2.name == "Linen Cloth", "P4: trailing quantity leaves the name alone")

check(parse("Linen Cloth x20").target == 20, "P4: trailing x20")
check(parse("x20 Linen Cloth").target == 20, "P4: leading x20")
check(parse("20x Linen Cloth").target == 20, "P4: leading 20x")
check(parse("  5   Linen    Cloth  ").name == "Linen Cloth", "P4: inner whitespace collapses")
check(parse("5 Linen Cloth").warnings == nil, "P4: a clean typed item has no warnings")

-- ── P5 / P6: restock / keep keywords ────────────────────────────────────────
local r1 = parse("restock 20 Linen Cloth")
check(r1.kind == "restock", "P5: leading restock keyword")
check(r1.target == 20, "P5: restock target is the quantity")
check(r1.name == "Linen Cloth", "P5: restock keyword is not part of the name")
check(r1.scope == "char", "P6: restock is per-character")

local r2 = parse("keep 5 " .. RAW)
check(r2.kind == "restock", "P5: keep keyword on a link")
check(r2.target == 5, "P5: keep target")
check(r2.scope == "char", "P6: link restock is per-character")
check(r2.itemID == 2589, "P5: link restock keeps the itemID")

local r3 = parse("Linen Cloth 20 restock")
check(r3.kind == "restock", "P5: trailing restock keyword")
check(r3.target == 20, "P5: trailing restock target")
check(r3.name == "Linen Cloth", "P5: trailing restock keyword is not part of the name")

local r4 = parse("restock Linen Cloth")
check(r4.kind == "restock", "P5: restock with no quantity is still a restock")
check(r4.target == 1, "P5: bare restock defaults to target 1")
check(r4.name == "Linen Cloth", "P5: bare restock name")

local r5 = parse("KEEP 3 linen cloth")
check(r5.kind == "restock", "P13: keyword is case-insensitive")
check(r5.name == "linen cloth", "P13: typed name keeps its own case")
check(r5.target == 3, "P5: upper-case KEEP target")

local r6 = parse("all restock 5 Linen Cloth")
check(r6.kind == "restock", "P6: shared/all does not turn a restock into account scope")
check(r6.scope == "char", "P6: restock stays char scope with the all prefix")
check(r6.warnings and #r6.warnings == 1, "P6: shared/all on a restock warns once")
check(r6.warnings and r6.warnings[1]:find("per%-character") ~= nil, "P6: the warning says per-character")

local r7 = parse("shared keep 4 " .. RAW)
check(r7.scope == "char", "P6: shared keep is still char scope")
check(r7.warnings and #r7.warnings == 1, "P6: shared keep warns")

-- ── P7: shared / all prefixes on a oneoff ───────────────────────────────────
local s1 = parse("all 5 Linen Cloth")
check(s1.kind == "oneoff", "P7: all prefix does not change the kind")
check(s1.scope == "account", "P7: oneoff lands in account scope")
check(s1.target == 5, "P7: quantity after the all prefix")
check(s1.name == "Linen Cloth", "P7: name after the all prefix")
check(s1.warnings == nil, "P7: all on a oneoff needs no warning")

local s2 = parse("shared Linen Cloth 5")
check(s2.name == "Linen Cloth", "P7: shared prefix is not part of the name")
check(s2.target == 5, "P7: shared prefix keeps the trailing quantity")

-- ── P8: plain text is a note ────────────────────────────────────────────────
local n1 = parse("Linen Cloth")
check(n1.kind == "note", "P8: bare typed text is a note (no link, no quantity, no keyword)")
check(n1.text == "Linen Cloth", "P8: the note text is the line")
check(n1.scope == "account", "P8: notes default to account scope")
check(n1.target == nil and n1.itemID == nil, "P8: a note carries no target or itemID")

local n2 = parse("  buy potions from the AH  ")
check(n2.kind == "note", "P8: plain text is a note")
check(n2.text == "buy potions from the AH", "P8: note text is trimmed, inner text untouched")

local n3 = parse("all buy potions later")
check(n3.kind == "note", "P8: a scope prefix does not turn plain text into an item")
check(n3.text == "all buy potions later", "P8: the note keeps the whole line verbatim")

-- ── P9: mid-text numbers stay notes ─────────────────────────────────────────
local m1 = parse("buy 20 Linen Cloth")
check(m1.kind == "note", "P9: a number after a word is mid-text -> note")
check(m1.text == "buy 20 Linen Cloth", "P9: mid-text note text")

local m2 = parse("Linen Cloth for 3 alts")
check(m2.kind == "note", "P9: trailing words after the number keep it a note")

local m3 = parse("Linen 5 Cloth")
check(m3.kind == "note", "P9: a number between name words is mid-text -> note")

local m4 = parse("restock Linen Cloth for 3 alts")
check(m4.kind == "note", "P9: a mid-text number beats a restock keyword -> note")
check(m4.text == "restock Linen Cloth for 3 alts", "P9: the whole line becomes the note")

-- ── P10: the note escape keyword ────────────────────────────────────────────
local e1 = parse("note 3 alts need this")
check(e1.kind == "note", "P10: the note keyword forces a note")
check(e1.text == "3 alts need this", "P10: the note keyword itself is stripped, the rest is verbatim")

local e2 = parse("NOTE buy 20 Linen Cloth")
check(e2.kind == "note", "P10: note keyword is case-insensitive")
check(e2.text == "buy 20 Linen Cloth", "P10: escaped note text is verbatim")

local e3 = parse("note " .. RAW)
check(e3.kind == "note", "P10: a link after note is still just note text")
check(e3.text == RAW, "P10: escaped note keeps the raw link text")

check(err("note") ~= nil, "P10: a bare note keyword has nothing to add")

-- ── P11: errors ─────────────────────────────────────────────────────────────
check(err("") ~= nil, "P11: empty input errors")
check(err("   ") ~= nil, "P11: whitespace-only input errors")
check(err("restock") ~= nil, "P11: a bare keyword has no item name")
check(err("5") ~= nil, "P11: a bare quantity has no item name")
check(err("5 10 Linen Cloth") == "conflicting quantities (5 and 10)", "P11: two leading quantities conflict")
check(err("5 Linen Cloth 3") == "conflicting quantities (5 and 3)", "P11: one quantity each side conflicts")
check(err("0 Linen Cloth") == "quantity must be at least 1", "P11: zero quantity errors")
check(parse("5 Linen Cloth 5").target == 5, "P11: the same quantity twice is not a conflict")
check(err("99999 Linen Cloth") ~= nil, "P11: over MAX_QTY errors")
check(Parse.Parse(42) == nil, "P11: non-string input errors")

-- ── P12: stray words around a link ──────────────────────────────────────────
local x1 = parse("5 " .. RAW .. " for my alt")
check(x1.kind == "oneoff", "P12: a link with stray words is still an item")
check(x1.target == 5, "P12: the quantity around a link still parses")
check(x1.warnings and #x1.warnings == 1, "P12: stray words around a link warn")
check(x1.warnings and x1.warnings[1]:find("for my alt", 1, true) ~= nil, "P12: the warning names the stray text")

local x2 = parse("restock " .. RAW .. " shared")
check(x2.kind == "restock", "P12: keyword around a link")
check(x2.warnings and #x2.warnings == 1, "P12: shared on a link restock warns")

-- ── P14: punctuation ────────────────────────────────────────────────────────
local p14 = parse("Formula: Minor Healing Potion 2")
check(p14.kind == "oneoff", "P14: punctuation in a typed name is fine")
check(p14.name == "Formula: Minor Healing Potion", "P14: punctuation survives in the name")
check(p14.target == 2, "P14: trailing quantity after a punctuated name")

-- ── Direct helpers ──────────────────────────────────────────────────────────
check(Parse.Quantity("20") == 20, "Parse.Quantity: bare number")
check(Parse.Quantity("x20") == 20, "Parse.Quantity: x20")
check(Parse.Quantity("20X") == 20, "Parse.Quantity: 20X")
check(Parse.Quantity("x") == nil, "Parse.Quantity: x alone is not a quantity")
check(Parse.Quantity("Linen") == nil, "Parse.Quantity: a word is not a quantity")
local id, name, link, startPos, endPos = Parse.ExtractLink("a " .. RAW .. " b")
check(id == 2589 and name == "Linen Cloth", "Parse.ExtractLink: id and name")
check(link == RAW, "Parse.ExtractLink: raw link span")
check(startPos == 3, "Parse.ExtractLink: start position includes the colour code")
check(endPos == 3 + #RAW - 1, "Parse.ExtractLink: end position includes |r")
check(Parse.ExtractLink("no link here") == nil, "Parse.ExtractLink: nil when there is no link")

-- ── B4-43: Elixir 2 trailing qty, malformed link skip, |cn...: prefix ──────
local elixir = parse("Elixir 2")
check(elixir.kind == "oneoff" and elixir.name == "Elixir" and elixir.target == 2,
  "B4-43: 'Elixir 2' parses as oneoff qty 2")
local midElixir = parse("Elixir 2 Potion")
check(midElixir.kind == "note", "B4-43: mid-text 'Elixir 2 Potion' stays a note")
local malId, malName = Parse.ExtractLink("bad |Hitem:notanid|h[Oops]|h then " .. RAW)
check(malId == 2589 and malName == "Linen Cloth",
  "B4-43: ExtractLink skips malformed |Hitem: and finds next valid link")
local namedColor = "|cnITEM_RARE_COLOR:|Hitem:2589:0:0:0|h[Linen Cloth]|h|r"
local ncId, ncName, ncLink, ncStart = Parse.ExtractLink("x " .. namedColor .. " y")
check(ncId == 2589 and ncName == "Linen Cloth" and ncLink == namedColor and ncStart == 3,
  "B4-43: ExtractLink preserves |cn...: named color prefix")
local pipeInPrefix = "|cnFOO|bar:|Hitem:2589:0:0:0|h[Linen Cloth]|h|r"
local _, _, piLink, piStart = Parse.ExtractLink(pipeInPrefix)
check(piStart > 1 and not piLink:find("^|cnFOO"),
  "H-15: ExtractLink does not match |cn across a pipe boundary")

if failed == 0 then
  print(("townlist_parse_spec: ok (%d checks)"):format(checks))
else
  print(("townlist_parse_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
