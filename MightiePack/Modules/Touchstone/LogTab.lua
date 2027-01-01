-- Host opt-out: a host that vendors these files sets TouchstoneSkip = true before
-- loading them, and every shipped file returns at this line. Unset -- the normal
-- case -- nothing changes. See README.md, "Embedding Touchstone in a host addon".
if TouchstoneSkip then return end
--- Touchstone — Log tab (card t_b7b5f60c, audit U1 §4).
---
--- The disagreement log as a TABLE, with a Clear action, replacing the `/up log`
--- chat dump as the place a player reads it. ADDITIONAL surface only: the
--- `/up log` command keeps working exactly as before (AC-E) — this tab calls that
--- same command to clear, so there is one clear implementation, not two.
---
--- The log itself belongs to the advisor (`ChestAdvisorDB.log`, written by
--- ChestAdvisor.lua's own disagreement recorder). This tab reads it through
--- `ChestAdvisor.getLog()` and renders it; it records nothing and judges nothing.
---
--- B8: rows are pooled and re-bound, never re-created per refresh.

StatForge = StatForge or {}
local SF = StatForge
local C = SF.Colors

local ROW_INSET = (type(MightiePackTheme) == "table"
  and type(MightiePackTheme.list) == "table"
  and tonumber(MightiePackTheme.list.inset)) or 6
local NAME_GAP  = 1

-- The ledger's columns and type (card t_07f778ca, PART B): the same tokens the
-- Upgrades list uses, so the two tabs cannot draw two different ledgers.
local LIST = (type(MightiePackTheme) == "table"
  and type(MightiePackTheme.list) == "table") and MightiePackTheme.list or {}
local CHANGE_W    = LIST.change or 110
local PAD_TOP     = LIST.padTop or 11
local PAD_BOTTOM  = LIST.padBottom or 12
local NAME_SIZE   = LIST.nameSize or 15
local REASON_SIZE = LIST.reasonSize or 12
local LABEL_SIZE  = LIST.labelSize or 10
-- Concept A Phase 2 (Nov 30): the same card metrics Upgrades reads, from the
-- same tokens — the two lists still cannot draw two different drawings.
local CARD_MIN    = LIST.cardMin or 64
local CARD_GAP    = LIST.cardGap or 6
local CARD_PAD    = LIST.cardPad or 10
local PILL_H      = LIST.pillH or 16
local PILL_SIZE   = LIST.pillSize or 11
local PILL_GAP    = 3
local WHY_W       = 46
local WHY_H       = 16
local WHY_GAP     = 3
local ROW_W_FALLBACK = 780   -- the pre-rail list width; fallback only
local BODY_PAD    = (type(MightiePackTheme) == "table"
  and type(MightiePackTheme.size) == "table"
  and tonumber(MightiePackTheme.size.bodyPad)) or 20

local THEME = (type(MightiePackTheme) == "table") and MightiePackTheme or nil

--- A ledger colour, from the pack's theme when it is loaded; the body's brand
--- token is only the fallback for a standalone load (the vendored specs load
--- this file without the pack).
local function ledgerColor(token, fallback)
  if THEME and type(THEME.R) == "function" then
    local ok, r, g, b, a = pcall(THEME.R, token)
    if ok and type(r) == "number" then return r, g, b, a or 1 end
  end
  local c = fallback or { 1, 1, 1 }
  return c[1], c[2], c[3], (c[4] or 1)
end

--- The drawing's type sizes: SetFont(path, size, flags) is the client's whole
--- font surface (no weight axis, no letter-spacing).
local function ledgerFont(fs, size)
  if THEME and type(THEME.SetFont) == "function" then pcall(THEME.SetFont, fs, size) end
end

-- The wall-clock stamp the log entry carries (`at`). The advisor's formatter
-- is the one the chat print uses. This fallback is the same rule for a host
-- that loaded without it: a session age only when `time` is a GetTime value
-- from the client process running now, otherwise "earlier". A previous
-- process's uptime (hundreds of hours) is not an age.
local function formatStamp(at, entry)
  if ChestAdvisor and type(ChestAdvisor.formatLogStamp) == "function" and type(entry) == "table" then
    return ChestAdvisor.formatLogStamp(entry)
  end
  if type(at) == "number" and type(date) == "function" then
    local ok, s = pcall(date, "%m-%d %H:%M", at)
    if ok and type(s) == "string" and s ~= "" then return s end
  end
  if type(entry) == "table" and type(entry.time) == "number" then
    local now = nil
    local getTime = rawget(_G, "GetTime")
    if type(getTime) == "function" then
      local ok, t = pcall(getTime)
      if ok and type(t) == "number" then now = t end
    end
    if type(now) == "number" and entry.time >= 0 and entry.time <= now + 1 then
      local sec = math.floor(entry.time)
      if sec < 0 then sec = 0 end
      local m = math.floor(sec / 60)
      local h = math.floor(m / 60)
      m = m % 60
      if h > 0 then return string.format("session %dh%02dm", h, m) end
      return string.format("session %dm%02ds", m, sec % 60)
    end
    return "earlier"
  end
  return "no wall clock"
end

local function itemName(link)
  local function isSec(v)
    local fn = rawget(_G, "issecretvalue")
    if type(fn) ~= "function" then return false end
    local ok, r = pcall(fn, v)
    return ok and r == true
  end
  if isSec(link) then return "item" end
  local name = nil
  if C_Item and type(C_Item.GetItemInfo) == "function" and type(link) == "string" then
    local ok, n = pcall(C_Item.GetItemInfo, link)
    if ok and not isSec(n) and type(n) == "string" and n ~= "" then name = n end
  end
  if name == nil and type(link) == "string" then
    local bracket = link:match("%[(.-)%]")
    if bracket and bracket ~= "" then name = bracket end
  end
  return name or tostring(link)
end

-- Which verdict colour: a recorded disagreement is a named negative, so it is
-- drawn in the ledger's own negative colours (card t_07f778ca, PART B) — the
-- drawing's palette has no alarm red, and the ledger's rule is that the VERDICT
-- carries the colour. A trade-off reads amber, a refusal the neutral grey.
local function verdictColor(verdict)
  if verdict == "UPGRADE" then return ledgerColor("ledgerUpgrade", C.success) end
  return ledgerColor("ledgerNoUpgrade", C.textMuted)
end

-- The player-facing word for a STORED log entry (card t_baea7949). The mapping
-- lives on the advisor so this tab does not keep a second table: `entryWord`
-- asks the ONE arbitration-aware helper the tooltip and the window read, from
-- what the entry itself recorded. An entry written before the entry carried the
-- arbitration's state has no field, and `entryWord` then answers the token's
-- word -- exactly what that entry recorded, never a judgement re-derived here.
local function playerWord(entry)
  if type(entry) ~= "table" then return entry end
  local ui = ChestAdvisor and ChestAdvisor.tooltipUI
  if type(ui) == "table" then
    if type(ui.entryWord) == "function" then
      local word = ui.entryWord(entry)
      if word ~= nil then return word end
    end
    -- An advisor that predates `entryWord` publishes only the token map: the
    -- log still reads, in the word that advisor would have used.
    if type(ui.word) == "function" then
      local word = ui.word(entry.verdict)
      if word ~= nil then return word end
    end
  end
  return entry.verdict
end

-- The reason an ENTRY shows (B6, Wonder audit Part B). The transform is the
-- advisor's (TOOLTIP_UI.displayReason), asked with what the entry itself
-- recorded: its reason, and — for a pair the model declined — the cause the
-- log has recorded beside arbState since B6, presented in the shape the
-- helper reads. An entry written before the cause was recorded carries no
-- clause, which is what that entry recorded; the stored text is untouched.
local function displayReason(entry)
  if type(entry) ~= "table" then return "" end
  local ui = ChestAdvisor and ChestAdvisor.tooltipUI
  if type(ui) == "table" and type(ui.displayReason) == "function" then
    local shim = {
      verdict = entry.verdict,
      reason = entry.reason,
      arbitration = (type(entry.arbCause) == "string")
        and { declined = true, cause = entry.arbCause } or nil,
    }
    local text = ui.displayReason(shim)
    if type(text) == "string" then return text end
  end
  return type(entry.reason) == "string" and entry.reason or ""
end

local state = {
  rows   = {},
  pool   = {},
  offset = 0,
  shown  = 0,   -- rows on the page the layout last placed
  host   = nil,
  layout = nil,
}

-- The list's width is DERIVED (Concept A Phase 3), as in the Upgrades tab:
-- the host's width minus the body's pads, read when layout runs; the
-- pre-rail measure survives only as the fallback.
local function listWidth(host)
  local h = host or state.host
  local w = 0
  if type(h) == "table" and type(h.GetWidth) == "function" then
    w = h:GetWidth() or 0
  end
  if type(w) ~= "number" or w <= 0 then return ROW_W_FALLBACK end
  return math.max(320, w - BODY_PAD * 2)
end

-- The text column's width, taken from the list's CURRENT width, as in the
-- Upgrades tab: the row insets, the card's pads and the change column are not
-- text. Read it where it is used, never only where a row is built — rows are
-- pooled, and a width baked at build time wraps a reason at a width the card
-- no longer has, so its lines run past the card's right edge and the viewport
-- clips them (Phase 0 of the visual pass). buildRow takes its first width
-- here; every layout pass re-applies it before measuring.
local function textColumnWidth()
  local w = listWidth() - ROW_INSET * 2 - CARD_PAD - CHANGE_W - CARD_PAD - 8
  if w < 120 then w = 120 end
  return w
end

-- Read the log into render rows, oldest-first (the stored order), capped read.
local function readRows()
  local log = nil
  if ChestAdvisor and type(ChestAdvisor.getLog) == "function" then
    log = ChestAdvisor.getLog()
  end
  local rows = {}
  if type(log) ~= "table" then return rows end
  for i = 1, #log do
    local e = log[i]
    if type(e) == "table" then
      rows[#rows + 1] = {
        stamp   = formatStamp(e.at, e),
        slot    = (type(e.slotName) == "string") and e.slotName
                    or ("slot " .. tostring(e.slot)),
        rawSlot = e.slot,
        link    = e.link,
        name    = itemName(e.link),
        verdict = tostring(e.verdict),
        -- Card t_baea7949: the arbitration's own state, when the engine
        -- answered this pair. Absent on an entry written before the field
        -- existed; `entryWord` then renders the token's word.
        arbState = (type(e.arbState) == "string") and e.arbState or nil,
        reason  = displayReason(e),
      }
    end
  end
  return rows
end

-- Clear through the ONE implementation the player already has: the slash
-- command. This keeps a single clear path and keeps the command exercised.
-- The store is only touched directly if the command is somehow unavailable, so
-- a button can never be a silent no-op.
function SF.LogTabClear()
  local handler = type(SlashCmdList) == "table" and SlashCmdList.CHESTADVISOR
  if type(handler) == "function" then
    pcall(handler, "log clear")
    if state.host then SF.RefreshActiveTab() end
    return true
  end
  if type(ChestAdvisorDB) == "table" then
    ChestAdvisorDB.log = {}
    if state.host then SF.RefreshActiveTab() end
    return true
  end
  return false
end

function SF.LogTabState()
  return { total = #state.rows, offset = state.offset, shown = state.shown or 0 }
end

-- ---------------------------------------------------------------------------
-- THE CARD ROW (Concept A Phase 2, Nov 30) — the same card Upgrades draws, so
-- the two lists read as one drawing:
--
--   pill                  the verdict word on a pill in the verdict's colour
--   name                  the item, on its own line under the pill
--     reason              beneath it, muted
--   change (110, right)   the slot the entry is about, dim — and, BENEATH it,
--                         the wall-clock stamp: a log row's "when" belongs with
--                         its "what changed", and the drawing has no fourth
--                         column for it
--
-- No icon: a log entry is a record, not a bag item (the stored entry carries a
-- link, not an icon read, and this tab does not invent one). Log entries are
-- all negatives, so most pills are the dim bronze — a trade-off's amber is the
-- one bright pill here, exactly the rows the old drawing marked.
-- ---------------------------------------------------------------------------

-- The card's rounded border, drawn by hand (Phase 2 fix, Nov 30): eight
-- textures sliced from the shipped card-edge.tga — four corners and four
-- straight runs, the runs stretched only along their own axis, where the
-- art is a straight line. The backdrop's own edgeFile tiling mangles a ring
-- texture on this client: it repeats the file in edgeSize steps along the
-- border, which printed the ring's uprights as a picket fence of gold
-- dashes across v0.3.20-beta's cards (the owner's screenshot). Plain
-- textures — the pill caps' mechanism — have no such surprise in them.
local CARD_EDGE_PX = 16
local function buildCardEdges(card)
  local path = SF.AssetPath("card-edge.tga")
  local third = 1 / 3
  local edges = {}
  local function piece(l, r, t, b)
    local tex = card:CreateTexture(nil, "BORDER")
    tex:SetTexture(path)
    tex:SetTexCoord(l, r, t, b)
    edges[#edges + 1] = tex
    return tex
  end
  local tl = piece(0, third, 0, third)
  tl:SetSize(CARD_EDGE_PX, CARD_EDGE_PX)
  tl:SetPoint("TOPLEFT", card, "TOPLEFT", 0, 0)
  local tr = piece(2 * third, 1, 0, third)
  tr:SetSize(CARD_EDGE_PX, CARD_EDGE_PX)
  tr:SetPoint("TOPRIGHT", card, "TOPRIGHT", 0, 0)
  local bl = piece(0, third, 2 * third, 1)
  bl:SetSize(CARD_EDGE_PX, CARD_EDGE_PX)
  bl:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 0, 0)
  local br = piece(2 * third, 1, 2 * third, 1)
  br:SetSize(CARD_EDGE_PX, CARD_EDGE_PX)
  br:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", 0, 0)
  local top = piece(third, 2 * third, 0, third)
  top:SetPoint("TOPLEFT", tl, "TOPRIGHT", 0, 0)
  top:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT", 0, 0)
  local bottom = piece(third, 2 * third, 2 * third, 1)
  bottom:SetPoint("BOTTOMLEFT", bl, "TOPRIGHT", 0, 0)
  bottom:SetPoint("TOPRIGHT", br, "TOPLEFT", 0, 0)
  local left = piece(0, third, third, 2 * third)
  left:SetPoint("TOPLEFT", tl, "BOTTOMLEFT", 0, 0)
  left:SetPoint("BOTTOMRIGHT", bl, "TOPRIGHT", 0, 0)
  local right = piece(2 * third, 1, third, 2 * third)
  right:SetPoint("TOPRIGHT", tr, "BOTTOMRIGHT", 0, 0)
  right:SetPoint("BOTTOMLEFT", br, "TOPRIGHT", 0, 0)
  return edges
end

-- Paint a row's card: the resting fill and edge, or the hover pair — the same
-- helper shape Upgrades uses, so the two lists hover alike.
local function paintCard(row, hover)
  if type(row.card) ~= "table" then return end
  local br, bg, bb, ba = ledgerColor(hover and "cardBgHover" or "cardBg", C.surface)
  if type(row.card.SetBackdropColor) == "function" then
    row.card:SetBackdropColor(br, bg, bb, ba)
  end
  local lr, lg, lb, la = ledgerColor(hover and "cardLineHover" or "cardLine", C.border)
  if type(row.cardEdges) == "table" then
    for _, tex in ipairs(row.cardEdges) do
      if type(tex) == "table" and type(tex.SetVertexColor) == "function" then
        tex:SetVertexColor(lr, lg, lb, la)
      end
    end
  end
  -- The Phase 2 art border (buildRow) takes the same tint through its
  -- backdrop, so a hovered card warms whichever border it is wearing —
  -- the same line Upgrades' paintCard carries.
  if type(row.cardArtBorder) == "table"
    and type(row.cardArtBorder.SetBackdropBorderColor) == "function" then
    row.cardArtBorder:SetBackdropBorderColor(lr, lg, lb, la)
  end
end

-- Shift-click a row: put the item's link in the chat edit box, the way every
-- other item list in the game does (UI/UX audit §4.1: links were displayed
-- everywhere and insertable nowhere — the player had to find the physical
-- item in their bags to show it to anyone). True only when the link was
-- handed over, so the caller keeps its plain-click behaviour otherwise.
-- Both client surfaces are probed at call time, like every other surface
-- this file reads: an absent insert or an unshifted click changes nothing.
-- The insert only lands while a chat edit box is open; with none open the
-- click opens the chat with the link in the box instead, as a bag
-- shift-click does (Dec 1: the link silently went nowhere otherwise).
local function shiftLink(link)
  if type(link) ~= "string" then return false end
  if type(IsShiftKeyDown) ~= "function" or not IsShiftKeyDown() then
    return false
  end
  if type(ChatEdit_InsertLink) == "function" then
    local ok, inserted = pcall(ChatEdit_InsertLink, link)
    if ok and inserted then return true end
  end
  if type(ChatFrame_OpenChat) == "function" then
    local ok = pcall(ChatFrame_OpenChat, link)
    if ok then return true end
  end
  return false
end

local function buildRow(parent, index)
  -- A Button, as Upgrades' rows are: a plain Frame takes no click on this
  -- client, and the row needs one now (shift-click links the item, below).
  local row = CreateFrame("Button", "TouchstoneLogRow" .. index, parent)
  row:SetHeight(CARD_MIN)
  -- No pitch (card t_4e5ad8a4): the row's height comes from its own measured
  -- cells and the stacking pass places it (SF.StackRow).
  row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)

  -- BackdropTemplate, as in Upgrades: a plain frame has no SetBackdrop on
  -- this client, and an untemplated card paints nothing.
  local card = CreateFrame("Frame", nil, row, "BackdropTemplate")
  card:SetPoint("TOPLEFT", row, "TOPLEFT", ROW_INSET, 0)
  card:SetPoint("TOPRIGHT", row, "TOPRIGHT", -ROW_INSET, 0)
  card:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", ROW_INSET, CARD_GAP)
  -- The backdrop is the flat FILL only (the window_fill_inset rule: a flat
  -- fill takes no insets and no edge). The border is buildCardEdges' eight
  -- textures — the backdrop edgeFile mechanism tiles a ring texture into
  -- dashes on this client (see buildCardEdges).
  if type(card.SetBackdrop) == "function" then
    card:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
  end
  row.card = card
  row.cardEdges = buildCardEdges(card)

  local shadow = row:CreateTexture(nil, "BACKGROUND")
  shadow:SetTexture(SF.AssetPath("shadow.tga"))
  shadow:SetPoint("TOPLEFT", card, "TOPLEFT", -2, -5)
  shadow:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", 2, -5)
  row.shadow = shadow

  -- The verdict pill: two shipped caps and a WHITE8X8 middle, tinted at bind.
  local pill = CreateFrame("Frame", nil, card)
  pill:SetHeight(PILL_H)
  pill:SetWidth(64)
  pill:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -PAD_TOP)
  local capL = pill:CreateTexture(nil, "ARTWORK")
  capL:SetTexture(SF.AssetPath("pill-cap.tga"))
  capL:SetSize(PILL_H / 2, PILL_H)
  capL:SetPoint("TOPLEFT", pill, "TOPLEFT", 0, 0)
  local capR = pill:CreateTexture(nil, "ARTWORK")
  capR:SetTexture(SF.AssetPath("pill-cap.tga"))
  if type(capR.SetTexCoord) == "function" then capR:SetTexCoord(1, 0, 0, 1) end
  capR:SetSize(PILL_H / 2, PILL_H)
  capR:SetPoint("TOPRIGHT", pill, "TOPRIGHT", 0, 0)
  local mid = pill:CreateTexture(nil, "ARTWORK")
  mid:SetTexture("Interface\\Buttons\\WHITE8X8")
  mid:SetPoint("TOPLEFT", capL, "TOPRIGHT", 0, 0)
  mid:SetPoint("BOTTOMRIGHT", capR, "BOTTOMLEFT", 0, 0)
  local verdict = pill:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ledgerFont(verdict, PILL_SIZE)
  verdict:SetPoint("CENTER", pill, "CENTER", 0, 0)
  verdict:SetJustifyH("CENTER")
  row.pill, row.pillCapL, row.pillCapR, row.pillMid = pill, capL, capR, mid
  row.verdictWord = verdict

  local textWidth = textColumnWidth()

  local name = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ledgerFont(name, NAME_SIZE)
  name:SetPoint("TOPLEFT", pill, "BOTTOMLEFT", 0, -PILL_GAP)
  name:SetWidth(textWidth)
  name:SetJustifyH("LEFT")
  local nr, ng, nb, na = ledgerColor("ledgerText", C.text)
  name:SetTextColor(nr, ng, nb, na)
  row.itemName = name

  local reason = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  ledgerFont(reason, REASON_SIZE)
  reason:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -NAME_GAP)
  reason:SetWidth(textWidth)
  reason:SetJustifyH("LEFT")
  local rr, rg, rb, ra = ledgerColor("ledgerMuted", C.textMuted)
  reason:SetTextColor(rr, rg, rb, ra)
  row.reason = reason

  local change = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  ledgerFont(change, REASON_SIZE)
  change:SetPoint("TOPRIGHT", card, "TOPRIGHT", -CARD_PAD, -PAD_TOP)
  change:SetWidth(CHANGE_W)
  change:SetJustifyH("RIGHT")
  local dr, dg, db, da = ledgerColor("ledgerDim", C.textDim)
  change:SetTextColor(dr, dg, db, da)
  row.change = change

  local stamp = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  ledgerFont(stamp, REASON_SIZE)
  stamp:SetPoint("TOPRIGHT", change, "BOTTOMRIGHT", 0, -NAME_GAP)
  stamp:SetWidth(CHANGE_W)
  stamp:SetJustifyH("RIGHT")
  local sr, sg, sb, sa = ledgerColor("ledgerDim", C.textDim)
  stamp:SetTextColor(sr, sg, sb, sa)
  row.stamp = stamp

  local whyBtn = CreateFrame("Button", nil, card, "BackdropTemplate")
  whyBtn:SetSize(WHY_W, WHY_H)
  whyBtn:SetPoint("TOPRIGHT", stamp, "BOTTOMRIGHT", 0, -WHY_GAP)
  if type(whyBtn.SetBackdrop) == "function" then
    whyBtn:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
  end
  local wbr, wbg, wbb, wba = ledgerColor("cardBgHover", C.surface)
  if type(whyBtn.SetBackdropColor) == "function" then
    whyBtn:SetBackdropColor(wbr, wbg, wbb, wba)
  end
  local whyLabel = whyBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  ledgerFont(whyLabel, PILL_SIZE)
  whyLabel:SetPoint("CENTER", whyBtn, "CENTER", 0, 0)
  whyLabel:SetText("Why?")
  local wlr, wlg, wlb, wla = ledgerColor("accent", C.accent)
  whyLabel:SetTextColor(wlr, wlg, wlb, wla)
  whyBtn.label = whyLabel
  whyBtn:Hide()
  row.whyBtn, row.whyLabel = whyBtn, whyLabel

  whyBtn:SetScript("OnClick", function(self)
    local r = self.__row
    if type(r) ~= "table" or type(r.link) ~= "string" or r.link == "" then return end
    local pi = rawget(_G, "MightiePackProofInspector")
    if type(pi) == "table" and type(pi.InspectLink) == "function" then
      pcall(pi.InspectLink, r.link, {
        source = "log",
        historicalVerdict = r.verdictWord,
        slotOverride = r.rawSlot,
      })
    end
  end)
  whyBtn:SetScript("OnEnter", function()
    paintCard(row, true)
    if GameTooltip then
      GameTooltip:SetOwner(whyBtn, "ANCHOR_RIGHT")
      GameTooltip:ClearLines()
      local ar, ag, ab = ledgerColor("accent", C.accent)
      GameTooltip:SetText("Why? Proof", ar, ag, ab)
      local mr, mg, mb = ledgerColor("ledgerMuted", C.textMuted)
      GameTooltip:AddLine("Re-inspect against current gear & spec", mr, mg, mb, true)
      GameTooltip:Show()
    end
  end)
  whyBtn:SetScript("OnLeave", function()
    paintCard(row, false)
    if GameTooltip then GameTooltip:Hide() end
  end)

  -- Hover: the card lifts, as Upgrades' does (the audit's missing hover
  -- background). A log row has no tooltip; its one click is SHIFT-click,
  -- which puts the logged item's link in chat (shiftLink, above) — the
  -- entry's item is equipped or gone, so there is no bag cell to open to.
  if type(row.EnableMouse) == "function" then row:EnableMouse(true) end
  row:SetScript("OnEnter", function(self) paintCard(self, true) end)
  row:SetScript("OnLeave", function(self) paintCard(self, false) end)
  row:SetScript("OnClick", function(self) shiftLink(self.__link) end)

  -- The Phase 2 card border, the SAME construction the Upgrades cards
  -- wear (Dec 5, 2026): the Log cards kept the shipped ring slices,
  -- whose bottom corners break, while the Upgrades cards wear the
  -- client's tooltip border as an overlay. Built LAST and as a child of
  -- the ROW anchored to the card — the Upgrades first-row fix's shape —
  -- so both tabs' cards are framed identically: overlay when the client
  -- carries the file (the slices hide), slices when it does not.
  if THEME and type(THEME.ArtFile) == "function" then
    local artId = THEME.ArtFile("cardBorder")
    if artId then
      local artFrame = CreateFrame("Frame", nil, row, "BackdropTemplate")
      artFrame:SetPoint("TOPLEFT", card, "TOPLEFT", 0, 0)
      artFrame:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", 0, 0)
      if type(artFrame.EnableMouse) == "function" then
        artFrame:EnableMouse(false)
      end
      local spec = type(THEME.art) == "table" and THEME.art.cardBorder or nil
      if type(artFrame.SetBackdrop) == "function" then
        artFrame:SetBackdrop({
          edgeFile = artId, tile = false,
          edgeSize = (spec and spec.edge) or 16,
          insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
      end
      row.cardArtBorder = artFrame
      for _, tex in ipairs(row.cardEdges) do
        if type(tex) == "table" and type(tex.Hide) == "function" then
          tex:Hide()
        end
      end
    end
  end
  paintCard(row, false)

  return row
end

-- One row's height: the TALLEST column, measured (wrapped lines included), plus
-- the card's padding and the inter-card gap. CARD_MIN is a floor, not a pitch:
-- a three-line reason grows the card and the next entry starts below it
-- (card t_4e5ad8a4).
local function rowHeight(row)
  local textH = PILL_H + PILL_GAP + (row.itemName:GetHeight() or 0)
    + NAME_GAP + (row.reason:GetHeight() or 0)
  local changeH = (row.change:GetHeight() or 0) + NAME_GAP + (row.stamp:GetHeight() or 0)
  if type(row.whyBtn) == "table" and row.whyBtn:IsShown() then
    changeH = changeH + WHY_GAP + (row.whyBtn:GetHeight() or 0)
  end
  local inner = textH
  if changeH > inner then inner = changeH end
  local h = PAD_TOP + inner + PAD_BOTTOM + CARD_GAP
  if h < CARD_MIN then h = CARD_MIN end
  return h
end

local function build(host)
  local title = SF.UI_CreateLabel(host, "", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", BODY_PAD, -BODY_PAD)
  local tr, tg, tb, ta = ledgerColor("ledgerText", C.text)
  title:SetTextColor(tr, tg, tb, ta)
  if type(SF.ApplyHeadingFont) == "function" then SF.ApplyHeadingFont(title) end
  host.title = title

  local count = SF.UI_CreateLabel(host, "", "GameFontNormalSmall")
  count:SetPoint("LEFT", title, "RIGHT", 12, 0)
  local mr, mg, mb, ma = ledgerColor("ledgerMuted", C.textMuted)
  count:SetTextColor(mr, mg, mb, ma)
  host.count = count

  local clear = SF.UI_CreateButton(host, "Clear log", 120, 24)
  clear:SetPoint("TOPRIGHT", -BODY_PAD, -(BODY_PAD - 8))
  clear:SetScript("OnClick", function() SF.LogTabClear() end)
  host.clear = clear

  -- The column-label line, on the same three columns as the rows.
  local labels = CreateFrame("Frame", "TouchstoneLogColumns", host)
  labels:SetPoint("TOPLEFT", host, "TOPLEFT", BODY_PAD, -(BODY_PAD + 34))
  labels:SetPoint("TOPRIGHT", host, "TOPRIGHT", -BODY_PAD, -(BODY_PAD + 34))
  labels:SetHeight(LABEL_SIZE + 6)
  local function columnLabel(text, left, width, justify)
    local fs = labels:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ledgerFont(fs, LABEL_SIZE)
    fs:SetPoint("TOPLEFT", labels, "TOPLEFT", left, 0)
    fs:SetWidth(width)
    fs:SetJustifyH(justify or "LEFT")
    fs:SetText(text)
    local r, g, b, a = ledgerColor("ledgerDim", C.textDim)
    fs:SetTextColor(r, g, b, a)
    return fs
  end
  -- Phase 2: the pill sits inside the item column, as in Upgrades — no
  -- separate VERDICT column to label.
  host.colItem = columnLabel("ITEM AND REASON", ROW_INSET + CARD_PAD,
    listWidth(host) - (ROW_INSET + CARD_PAD) - CHANGE_W - 8)
  host.colChange = columnLabel("CHANGE", listWidth(host) - ROW_INSET * 2 - CHANGE_W, CHANGE_W, "RIGHT")
  -- Right-anchored to the labels frame (Phase 3), as in the Upgrades tab:
  -- the right edge is a fact about the frame, not a width constant.
  host.colChange:ClearAllPoints()
  host.colChange:SetPoint("TOPRIGHT", labels, "TOPRIGHT", -ROW_INSET * 2, 0)
  host.colChange:SetWidth(CHANGE_W)
  host.columns = labels

  local viewport = CreateFrame("Frame", "TouchstoneLogViewport", host)
  viewport:SetPoint("TOPLEFT", labels, "BOTTOMLEFT", 0, -6)
  viewport:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -BODY_PAD, BODY_PAD)
  viewport:EnableMouseWheel(true)
  -- No page holds more than fits, but a single row taller than the viewport is
  -- still admitted (SF.PageRows) — clip so it cannot paint over the panel.
  if type(viewport.SetClipsChildren) == "function" then
    viewport:SetClipsChildren(true)
  end
  host.viewport = viewport

  local rowParent = CreateFrame("Frame", nil, viewport)
  rowParent:SetPoint("TOPLEFT")
  rowParent:SetWidth(listWidth(host))
  host.rowParent = rowParent

  local function scrollBy(delta)
    if type(delta) ~= "number" or delta == 0 then return end
    local total = #state.rows
    -- One row per wheel step, to the last entry: the page is whatever fits.
    local maxOffset = math.max(0, total - 1)
    local nextOffset = math.max(0, math.min(maxOffset, state.offset + delta))
    -- VB-5 (Jia round-2 audit): a tick clamped to the offset already on
    -- screen changes nothing, so it must not re-measure and re-stack the
    -- whole tab — at either end of the list every further tick did.
    if nextOffset == state.offset then return end
    state.offset = nextOffset
    if state.layout then state.layout() end
  end
  viewport:SetScript("OnMouseWheel", function(_, delta) scrollBy(-(delta or 0)) end)
  host.scrollBy = scrollBy

  local empty = SF.UI_CreateLabel(host,
    "Nothing logged yet. Equip an item Touchstone called not an upgrade and it is recorded here.",
    "GameFontHighlight")
  empty:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 20, -40)
  empty:SetWidth(700)
  empty:SetJustifyH("LEFT")
  empty:SetTextColor(C.textMuted[1], C.textMuted[2], C.textMuted[3])
  host.empty = empty

  state.host = host
end

local function repopulate(host)
  state.rows = readRows()
  local n = #state.rows
  for i = 1, n do
    if not state.pool[i] then
      state.pool[i] = buildRow(host.rowParent, i)
    end
  end

  local maxOffset = math.max(0, n - 1)
  if state.offset > maxOffset then state.offset = maxOffset end

  -- Card t_4e5ad8a4: the same row model Upgrades uses — bind and measure every
  -- row, take the page that fits the viewport, stack the rows at each other's
  -- bottoms. SF.PageRows / SF.StackRow are the shared rule, so a change to one
  -- list's geometry cannot leave the other behind.
  state.layout = function()
    -- The row parent's width follows the host (Phase 3), as in Upgrades.
    if host.rowParent then host.rowParent:SetWidth(listWidth()) end
    -- Phase 0, as in Upgrades: the pooled rows take the text column's width
    -- from THIS pass's list width, before any row is bound or measured.
    local textWidth = textColumnWidth()
    for _, pooled in ipairs(state.pool) do
      pooled.itemName:SetWidth(textWidth)
      pooled.reason:SetWidth(textWidth)
    end
    for i, row in ipairs(state.pool) do
      local r = state.rows[i]
      if r then
        row.__link = r.link
        row.stamp:SetText(r.stamp)
        row.change:SetText(r.slot)
        row.itemName:SetText(r.name)
        -- Player word, not the stored token (card t_385a0817), on the pill.
        -- A trade-off — the one verdict the old drawing marked here — gets the
        -- bright amber pill with the dark word; every other entry gets the dim
        -- bronze pill with the paper word.
        local pWord = playerWord(r)
        r.verdictWord = pWord
        row.verdictWord:SetText(pWord)
        local pillW = (row.verdictWord:GetStringWidth() or 0) + PILL_H + 8
        if pillW < 54 then pillW = 54 end
        row.pill:SetWidth(pillW)
        if r.verdict == "UPGRADE" then
          local vc = { verdictColor(r.verdict) }
          row.pillCapL:SetVertexColor(vc[1], vc[2], vc[3], 1)
          row.pillCapR:SetVertexColor(vc[1], vc[2], vc[3], 1)
          row.pillMid:SetVertexColor(vc[1], vc[2], vc[3], 1)
          local pr, pg, pb, pa = ledgerColor("pillText", C.bg)
          row.verdictWord:SetTextColor(pr, pg, pb, pa)
        else
          -- The same pill tints the Upgrades list wears (Jeremy, Dec 5,
          -- 2026): Blocked grey, Not an upgrade the muted red-brown,
          -- everything else the cardLine tan it already had.
          local dr, dg, db = ledgerColor("cardLine", C.border)
          if r.verdict == "BLOCKED" then
            dr, dg, db = ledgerColor("ledgerBlocked", C.border)
          elseif r.verdict == "NOT_UPGRADE" or r.verdict == "TRADE_OFF" then
            dr, dg, db = ledgerColor("ledgerRefused", C.border)
          end
          row.pillCapL:SetVertexColor(dr, dg, db, 1)
          row.pillCapR:SetVertexColor(dr, dg, db, 1)
          row.pillMid:SetVertexColor(dr, dg, db, 1)
          local tr, tg, tb, ta = ledgerColor("ledgerText", C.text)
          row.verdictWord:SetTextColor(tr, tg, tb, ta)
        end
        row.reason:SetText(r.reason)
        if type(row.whyBtn) == "table" then
          row.whyBtn.__row = r
          local pi = rawget(_G, "MightiePackProofInspector")
          local piEnabled = type(pi) == "table"
            and (type(pi.Enabled) ~= "function" or pi.Enabled() == true)
          if type(r.link) == "string" and r.link ~= "" and piEnabled then
            row.whyBtn:Show()
          else
            row.whyBtn:Hide()
          end
        end
        row:SetHeight(rowHeight(row))
      else
        row.__link = nil
        if type(row.whyBtn) == "table" then
          row.whyBtn.__row = nil
          row.whyBtn:Hide()
        end
      end
    end

    local heights = {}
    for i = 1, n do
      heights[i] = state.pool[i]:GetHeight()
    end
    local first, count = SF.PageRows(heights, state.offset, host.viewport:GetHeight() or 0)
    local y = 0
    for i = first, first + count - 1 do
      y = SF.StackRow(state.pool[i], host.rowParent, y)
      state.pool[i]:Show()
    end
    for i, row in ipairs(state.pool) do
      if i < first or i >= first + count then row:Hide() end
    end
    host.rowParent:SetHeight(math.max(y, 1))
    state.shown = count
  end
  state.layout()
end

local function render(host)
  if state.host ~= host then build(host) end

  repopulate(host)

  local total = #state.rows
  -- The section head reads in the ledger's text colour — not SF.Accent(), which
  -- would put the body's cyan in a drawing whose only colour is the verdict.
  host.title:SetText("Log")
  if total == 0 then
    host.count:SetText("0 recorded disagreements")
    host.empty:Show()
    host.viewport:Hide()
    host.clear:SetLabel("Clear log")
  else
    host.empty:Hide()
    host.viewport:Show()
    local page = state.shown or 0
    local more = ""
    if total > page and page > 0 then
      more = " · rows " .. tostring(state.offset + 1) .. "-"
        .. tostring(math.min(state.offset + page, total))
    end
    host.count:SetText(tostring(total) .. " recorded disagreement"
      .. (total == 1 and "" or "s") .. more)
    host.clear:SetLabel("Clear log")
  end
end

local function release()
end

SF.RegisterTab("log", render, release)
