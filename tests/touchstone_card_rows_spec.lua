-- touchstone_card_rows_spec.lua — the card row must PAINT, whole.
--
-- LINEAGE. This spec succeeds touchstone_ledger_gutter_drawn_spec.lua, which
-- pinned the 7439f02 lesson: on the owner's live client the ledger's VERDICT
-- column drew NOTHING, because the gutter frame that owned the mark and the
-- word had a width and no height, and the client paints none of a frame's
-- regions while its rect has no area. Concept A Phase 2 (Nov 30) retired the
-- gutter: the verdict now rides a PILL inside a CARD. The defect class is the
-- same — a verdict presentation that exists on paper and paints nothing — so
-- the guarantee moves to the new anatomy rather than dying with the old one.
--
-- WHAT IT PINS, on the real rows both tabs build inside the real window:
--   * every row is a card: a flat-filled panel whose border is eight
--     textures hand-sliced from the shipped card-edge.tga (never the
--     backdrop's edgeFile — that mechanism tiled the ring into a picket
--     fence of dashes on the owner's client, v0.3.20-beta), over the
--     shipped shadow.tga;
--   * the retired anatomy stays retired: no gutter, no mark, no rule fields;
--   * the pill's word is DRAWN (C.Drawn — area, visibility and text, the
--     7439f02 test), and the pill is at least as wide as its word;
--   * the pill carries the verdict's colour: bright (ledgerUpgrade tint,
--     pillText word) for UPGRADE, dim tint (cardLine for Can't judge,
--     ledgerRefused for Not an upgrade / Blocked) with the paper word for
--     the rest — Log mirrors it, bright only for UPGRADE (S4);
--   * the Upgrades icon is the client's own read: shown with the texture
--     C_Item.GetItemIconByID returns for the row's id — the record's id
--     field, or the id parsed from the row's own link when the record
--     carries none — hidden (well kept) when neither yields one; Log rows
--     carry no icon at all;
--   * every card frame is created with BackdropTemplate — on the live
--     client a plain frame has no SetBackdrop, so an untemplated card
--     paints nothing (the first Phase 2 build's in-game failure, Nov 30);
--   * hover lifts the card (cardBg -> cardBgHover and back on leave).
--
-- TEETH. The Drawn checker is first run on a hand-built zero-height pill,
-- which it must call undrawn, and on the same pill given a height, which it
-- must call drawn — so a green pass is about the shipped rows.
--
-- Run from the repo root:  lua5.1 tests/touchstone_card_rows_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

-- ── 0. The checker has teeth ───────────────────────────────────────────────
do
  local row = CreateFrame("Frame", nil, UIParent)
  row:SetSize(780, 60)
  row:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 10, -10)
  local pill = CreateFrame("Frame", nil, row)
  pill:SetWidth(64)                        -- the 7439f02 shape: width, no height
  pill:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -11)
  local word = pill:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  word:SetPoint("CENTER", pill, "CENTER", 0, 0)
  word:SetText("Upgrade")
  check(not C.Drawn(word), "teeth: a word in a zero-height pill is NOT drawn")
  pill:SetHeight(16)
  check(C.Drawn(word), "teeth: the same word IS drawn once its pill has a height")
  row:Hide()
end

-- ── The real pack, the real window ─────────────────────────────────────────
local pkg = {}
local function loadFile(path)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "the enabled modules start (as they do at login)")

local W = pkg.Window
local SF = rawget(_G, "StatForge")
local CA = rawget(_G, "ChestAdvisor")
local T = rawget(_G, "MightiePackTheme")
check(type(W) == "table" and type(SF) == "table" and type(CA) == "table",
  "the window, the vendored module and the advisor loaded")
check(type(T) == "table" and type(T.R) == "function", "the pack's theme loaded")
if failed > 0 then os.exit(1) end

-- The client's icon read, stubbed the way the toast specs stub it: a texture
-- per id, so the row's icon can be checked against the exact read. GetItemInfo
-- returns nothing, so names fall back to the links' bracket text (the tabs'
-- own documented fallback).
C_Item = {
  GetItemInfo = function() return nil end,
  GetItemIconByID = function(id) return "Interface\\Icons\\INV_Test_" .. tostring(id) end,
}
-- The container read, for the icon's last-resort leg: one known bag slot.
C_Container = {
  GetContainerItemInfo = function(bag, slot)
    if bag == 0 and slot == 3 then return { iconFileID = 4242 } end
    return nil
  end,
}

local FIXTURE = {
  ["[Hunter's Boomstick]"] = { verdict = "UPGRADE", id = 2511, slotWord = "ranged",
    reason = "upgrade: more weapon damage per second (5.00 vs 3.00)" },
  ["[Mystic Robe]"] = { verdict = "TRADE_OFF", id = 1003, slotWord = "chest",
    reason = "better on some stats, worse on others" },
  ["[Ragged Gloves]"] = { verdict = "NOT_UPGRADE", id = 1004, slotWord = "hands",
    reason = "not an upgrade" },
  ["[Tattered Shawl]"] = { verdict = "NOT_UPGRADE", slotWord = "back",
    reason = "not an upgrade" },
  -- No id field at all: the item id rides the LINK (a live hyperlink carries
  -- item:<id>). The first Phase 2 build read only the field, and such a row
  -- showed no icon in the live client — this fixture is that regression.
  ["|Hitem:7001:0:0:0:0:0:0:0|h[Linked Blade]|h"] = { verdict = "UPGRADE",
    slotWord = "one-hand", reason = "decided by Strength" },
  -- No id anywhere: no field, a bracket link with nothing to parse. The
  -- icon's last resort is the item's own bag slot, read through the
  -- container API — v0.3.20-beta's wells stayed empty in game even with
  -- the link parse, so this chain leg exists.
  ["[Satchel Blade]"] = { verdict = "UPGRADE", slotWord = "one-hand",
    reason = "decided by Strength", bag = 0, slot = 3 },
}
CA.getVerdicts = function() return FIXTURE end
CA.getLog = function()
  return {
    { at = 1700000000, slot = 16, slotName = "main hand", link = "[Worn Axe]",
      verdict = "NOT_UPGRADE", reason = "you equipped it anyway" },
    { at = 1700000060, slot = 5, slotName = "chest", link = "[Mystic Robe]",
      verdict = "TRADE_OFF", reason = "you equipped it anyway" },
  }
end

check(W.Frame() ~= nil, "the window frame is created")
W.Open("touchstone")

local function rowsOf(prefix)
  local out = {}
  for i = 1, 20 do
    local r = rawget(_G, prefix .. i)
    if type(r) ~= "table" then break end
    out[#out + 1] = r
  end
  return out
end

local function rgbEq(c, r, g, b)
  return type(c) == "table"
    and math.abs((c[1] or -1) - r) < 1e-6
    and math.abs((c[2] or -1) - g) < 1e-6
    and math.abs((c[3] or -1) - b) < 1e-6
end

-- One row's card anatomy. `brightToken` is the verdict token a bright pill
-- wears, or nil when this row's pill must be the dim bronze.
local checked = 0
local function checkCard(tab, row, brightToken)
  local name = row.itemName and row.itemName:GetText() or "?"
  local label = tab .. "/" .. name
  check(type(row.card) == "table", label .. ": the row has a card")
  if type(row.card) == "table" then
    -- The client-truth pin: on the live client a frame has a backdrop ONLY
    -- when created with BackdropTemplate (a plain frame has no SetBackdrop,
    -- and the first Phase 2 build's untemplated cards painted nothing in
    -- game while this stub — which grants SetBackdrop to every frame —
    -- stayed green). The template string is the checkable fact.
    check(row.card.template == "BackdropTemplate",
      label .. ": the card frame is created with BackdropTemplate")
    -- The border is NOT the backdrop's edgeFile: that mechanism tiles a
    -- ring texture in edgeSize steps on the live client, which printed a
    -- picket fence of dashes across v0.3.20-beta's cards. The border is
    -- eight hand-sliced textures from the same shipped file.
    check(type(row.card.backdrop) == "table" and row.card.backdrop.edgeFile == nil,
      label .. ": the card backdrop is a flat fill — no edgeFile (the tiling trap stays out)")
    check(type(row.cardEdges) == "table" and #row.cardEdges == 8,
      label .. ": the card border is eight hand-sliced edge textures")
    if type(row.cardEdges) == "table" and type(row.cardEdges[1]) == "table" then
      local p = row.cardEdges[1]:GetTexture()
      check(type(p) == "string" and p:find("card%-edge%.tga$") ~= nil,
        label .. ": the edge textures are the shipped card-edge.tga")
      local tc = row.cardEdges[1].texCoord
      check(type(tc) == "table" and tc[1] == 0 and math.abs((tc[2] or 0) - 1 / 3) < 1e-9
        and tc[3] == 0 and math.abs((tc[4] or 0) - 1 / 3) < 1e-9,
        label .. ": the first edge piece is the ring's top-left third")
      local lr, lg, lb = T.R("cardLine")
      check(rgbEq(row.cardEdges[1].vertexColor, lr, lg, lb),
        label .. ": the border rests at the cardLine token")
    end
    local br, bg, bb = T.R("cardBg")
    check(rgbEq(row.card.backdropColor, br, bg, bb),
      label .. ": the card rests at the cardBg token")
  end
  local shadowTex = type(row.shadow) == "table" and row.shadow:GetTexture() or nil
  check(type(shadowTex) == "string" and shadowTex:find("shadow%.tga$") ~= nil,
    label .. ": the card's shadow is the shipped shadow.tga")
  check(row.gutter == nil and row.mark == nil and row.rule == nil,
    label .. ": the retired anatomy (gutter / mark / rule) stays retired")
  check(type(row.pill) == "table", label .. ": the row has a verdict pill")
  local word = row.verdictWord
  local text = word and word:GetText() or ""
  check(text ~= "", label .. ": the verdict word has text")
  local ok, why = C.Drawn(word)
  check(ok, ("%s: the verdict word %q is DRAWN (%s)"):format(label, text, tostring(why)))
  if type(row.pill) == "table" and type(word) == "table" then
    check((row.pill:GetWidth() or 0) >= (word:GetStringWidth() or 0),
      label .. ": the pill is at least as wide as its word")
  end
  local tint = type(row.pillMid) == "table" and row.pillMid.vertexColor or nil
  local wr, wg, wb
  if word then wr, wg, wb = word:GetTextColor() end
  -- The pill's token is the row's own (Dec 5, 2026): UPGRADE wears bright
  -- ledgerUpgrade with the dark word; every other kind wears a dim tint
  -- with the paper word — Blocked ledgerBlocked grey, Not an upgrade
  -- (NOT_UPGRADE and TRADE_OFF) ledgerRefused red-brown, Can't judge
  -- (brightToken nil) keeps the cardLine bronze.
  local bright = brightToken == "ledgerUpgrade"
  local er, eg, eb = T.R(brightToken or "cardLine")
  check(rgbEq(tint, er, eg, eb),
    label .. ": the pill wears the " .. (brightToken or "cardLine") .. " colour")
  if bright then
    local pr, pg, pb = T.R("pillText")
    check(rgbEq({ wr, wg, wb }, pr, pg, pb),
      label .. ": the bright pill's word is the sheet's dark (pillText)")
  else
    local pr, pg, pb = T.R("ledgerText")
    check(rgbEq({ wr, wg, wb }, pr, pg, pb),
      label .. ": the dim pill's word is the paper text (ledgerText)")
  end
  checked = checked + 1
end

-- ── 1. Upgrades ────────────────────────────────────────────────────────────
if type(SF.SelectTab) == "function" then pcall(SF.SelectTab, "upgrades") end
local up = rowsOf("TouchstoneUpgradeRow")
check(#up == 6, "the Upgrades tab built one row per verdict (got " .. #up .. ")")
local BRIGHT = { ["Hunter's Boomstick"] = "ledgerUpgrade",
  ["Mystic Robe"] = "ledgerRefused",
  ["Linked Blade"] = "ledgerUpgrade", ["Satchel Blade"] = "ledgerUpgrade",
  ["Ragged Gloves"] = "ledgerRefused", ["Tattered Shawl"] = "ledgerRefused" }
local sawIcon, sawNoIcon = false, false
local checkedRows = {}
local function checkUpgradesRow(row)
  if checkedRows[row] then return end
  checkedRows[row] = true
  local name = row.itemName and row.itemName:GetText() or "?"
  checkCard("Upgrades", row, BRIGHT[name])
  if name == "Hunter's Boomstick" then
      sawIcon = true
      check(type(row.icon) == "table" and row.icon:GetTexture() == "Interface\\Icons\\INV_Test_2511",
        "the Boomstick card's icon is the client's read for its id")
      check(row.icon:IsShown(), "the Boomstick card's icon is shown")
      -- Hover lifts the card, and leaving restores it.
      local enter = row:GetScript("OnEnter")
      local leave = row:GetScript("OnLeave")
      check(type(enter) == "function" and type(leave) == "function",
        "the card row carries hover handlers")
      if enter and leave then
        -- pcall: the handler also opens the item tooltip, and this harness's
        -- GameTooltip is partial — the PAINT is what this leg pins.
        pcall(enter, row)
        local hr, hg, hb = T.R("cardBgHover")
        check(rgbEq(row.card.backdropColor, hr, hg, hb),
          "hover paints the cardBgHover fill")
        local er, eg, eb = T.R("cardLineHover")
        check(type(row.cardEdges) == "table" and type(row.cardEdges[1]) == "table"
          and rgbEq(row.cardEdges[1].vertexColor, er, eg, eb),
          "hover brightens the card border (cardLineHover)")
        pcall(leave, row)
        local rr, rg, rb = T.R("cardBg")
        check(rgbEq(row.card.backdropColor, rr, rg, rb),
          "leaving restores the cardBg fill")
        local lr2, lg2, lb2 = T.R("cardLine")
        check(type(row.cardEdges) == "table" and type(row.cardEdges[1]) == "table"
          and rgbEq(row.cardEdges[1].vertexColor, lr2, lg2, lb2),
          "leaving restores the card border (cardLine)")
      end
    end
    if name == "Linked Blade" then
      check(type(row.icon) == "table" and row.icon:GetTexture() == "Interface\\Icons\\INV_Test_7001",
        "the Linked Blade card's icon is the client's read for the id in its link")
      check(row.icon:IsShown(), "the Linked Blade card's icon is shown")
    end
    if name == "Satchel Blade" then
      check(type(row.icon) == "table" and row.icon:GetTexture() == 4242,
        "the Satchel Blade card's icon is the container read for its bag slot")
      check(row.icon:IsShown(), "the Satchel Blade card's icon is shown")
    end
    if name == "Tattered Shawl" then
      sawNoIcon = true
      check(type(row.icon) == "table" and not row.icon:IsShown(),
        "a row with no id keeps its well and hides the icon")
      check(type(row.iconWell) == "table", "the icon well is present")
    end
end

-- Page 1 first, then page down: cards are taller than the ledger's lines, so
-- three fit this window and the fixture's fourth row waits on page 2.
for _, row in ipairs(up) do
  if row:IsVisible() then checkUpgradesRow(row) end
end
local upHost = up[1] and up[1]:GetParent() and up[1]:GetParent():GetParent()
  and up[1]:GetParent():GetParent():GetParent()
for _ = 1, 3 do
  if upHost and type(upHost.scrollBy) == "function" then upHost.scrollBy(1) end
  for _, row in ipairs(up) do
    if row:IsVisible() then checkUpgradesRow(row) end
  end
end
local nChecked = 0
for _ in pairs(checkedRows) do nChecked = nChecked + 1 end
check(sawIcon and sawNoIcon, "both icon branches were exercised")
check(nChecked == #up, ("every Upgrades row was card-checked (%d of %d)"):format(nChecked, #up))

-- ── 2. Log ─────────────────────────────────────────────────────────────────
checked = 0
if type(SF.SelectTab) == "function" then pcall(SF.SelectTab, "log") end
local log = rowsOf("TouchstoneLogRow")
check(#log == 2, "the Log tab built one row per entry (got " .. #log .. ")")
for _, row in ipairs(log) do
  if row:IsVisible() then
    local name = row.itemName and row.itemName:GetText() or "?"
    checkCard("Log", row, name == "Mystic Robe" and "ledgerRefused"
      or name == "Worn Axe" and "ledgerRefused" or nil)
    check(row.icon == nil, "Log/" .. name .. ": a log card carries no icon")
  end
end
check(checked == #log, ("every Log row was card-checked (%d of %d)"):format(checked, #log))

if failed > 0 then
  io.stderr:write(("touchstone_card_rows_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("touchstone_card_rows_spec: ok")
