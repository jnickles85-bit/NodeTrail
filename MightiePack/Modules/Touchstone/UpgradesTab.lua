-- Host opt-out: a host that vendors these files sets TouchstoneSkip = true before
-- loading them, and every shipped file returns at this line. Unset -- the normal
-- case -- nothing changes. See README.md, "Embedding Touchstone in a host addon".
if TouchstoneSkip then return end
--- Touchstone — Upgrades tab (card t_b7b5f60c, audit U1).
---
--- WHAT THIS IS. The window's DEFAULT tab, and the reason the window exists: the
--- advisor's own answer list. Every row is one bag item that has a verdict, read
--- from `ChestAdvisor.getVerdicts()` — the scan's own record — and NOTHING here
--- judges anything. There is no second comparator, no re-derived number and no
--- second source of truth. If a row is missing, the scan did not produce it; if a
--- row is wrong, the scan produced it wrong. This file is a VIEW.
---
--- Reuses, deliberately, rather than rebuilding:
---   * the verdict data — ChestAdvisor.getVerdicts();
---   * the item's real client icon — C_Item.GetItemIconByID (the toast's own read);
---   * the item's name / rarity — C_Item.GetItemInfo (the tooltip's own read);
---   * the card art — ChestAdvisor/card-edge.tga, pill-cap.tga and shadow.tga,
---     shipped beside marker.tga (Concept A Phase 2, Nov 30) and listed on the
---     TOC's `## Assets:` line. The ledger drawing's mark + word gutter and its
---     no-new-art rule were this file's PART B grammar; the card drawing the
---     owner picked replaces both — the pill is the marker now;
---   * the tooltip — the client's own GameTooltip: SetOwner + SetHyperlink, which
---     is exactly the surface the advisor's existing TooltipDataProcessor post-call
---     already annotates with the Touchstone verdict line. Hovering a row shows the
---     REAL item tooltip with the SAME line the bag hover shows; a second tooltip
---     implementation is exactly what the card forbids.
---
--- B8 (card t_b7b5f60c). Every widget below is created ONCE per host frame and is
--- then re-bound. `build` runs on the first render only; `repopulate` runs on every
--- later refresh and only ever calls SetText / SetTexture / Show / Hide on pooled
--- objects. WoW never frees a frame, so a tab that re-creates its tree on each
--- refresh leaks one tree per refresh — the defect (audit B8) this file must not
--- reintroduce.

StatForge = StatForge or {}
local SF = StatForge
local C = SF.Colors

-- The marker texture the bag arrow and the toast both use. Loaded BY PATH (a
-- texture is not a loadable file — listing it in the TOC raises at login). The
-- path comes from SF.AssetPath, resolved where the texture is set: a host that
-- vendors these files keeps them under its own folder and sets the base once.


-- Card t_2d2c37b0: the list's metrics ARE the window's metrics. The pack's
-- theme publishes them (MightiePack/Theme.lua, T.list) and the literal
-- fallbacks keep this file loadable on its own — the vendored specs load it
-- without the pack. CARD_MIN is a FLOOR, not a pitch: the row model measures
-- the wrapped reason and grows (card t_4e5ad8a4).
local LIST = (type(MightiePackTheme) == "table"
  and type(MightiePackTheme.list) == "table") and MightiePackTheme.list or {}
local ROW_INSET   = LIST.inset or 6       -- a row's own inset from the list edge
local NAME_GAP    = LIST.nameGap or 1     -- between a row's name and its reason
-- The card's columns. Every number here is the window's token, not a value of
-- this file's own. (The ledger's gutter/mark/rule locals retired with the
-- gutter itself in Phase 2; the tokens stay in T.list for the other readers.)
local CHANGE_W    = LIST.change or 110    -- the right-aligned change column
local PAD_TOP     = LIST.padTop or 11
local PAD_BOTTOM  = LIST.padBottom or 12
local NAME_SIZE   = LIST.nameSize or 15
local REASON_SIZE = LIST.reasonSize or 12
-- The reason's second voice (Dec 5, 2026): the DETAIL line under the
-- headline — smaller than the reason by a step, in the dim token, with
-- the same 2px of line spacing the headline carries.
local DETAIL_SIZE = math.max(9, REASON_SIZE - 2)
local DETAIL_GAP  = 1     -- headline -> detail
local REASON_SPACING = 2  -- px of line spacing on the reason text
local LABEL_SIZE  = LIST.labelSize or 10 -- the column-label line, uppercase
-- Concept A Phase 2 (Nov 30): the row is a CARD. Its metrics ride the same
-- token read, with the same literal fallbacks for a load without the pack.
local CARD_MIN    = LIST.cardMin or 64    -- a card's floor (icon + pill + name)
local CARD_GAP    = LIST.cardGap or 6     -- the air between two cards
local CARD_PAD    = LIST.cardPad or 10    -- a card's own inner padding
local ICON        = LIST.icon or 36       -- the item's icon, in its well
local WELL        = ICON + 4              -- the well the icon sits in
local PILL_H      = LIST.pillH or 16      -- the verdict pill's height
local PILL_SIZE   = LIST.pillSize or 11 -- the verdict pill's word
local PILL_GAP    = 3                     -- pill -> name
local ROW_W_FALLBACK = 780                -- the pre-rail list width; fallback only
local BODY_PAD    = (type(MightiePackTheme) == "table"
  and type(MightiePackTheme.size) == "table"
  and type(MightiePackTheme.size.bodyPad) == "number")
  and MightiePackTheme.size.bodyPad or 20
local NOTE_H      = 16  -- the spirit note's line, when it shows (below)

-- The pack's palette and type, through ONE read each (card t_07f778ca, PART B).
-- When the theme is loaded — it is, inside the window — the ledger takes its
-- colours from T.R("ledger…") and never states one of its own. The fallbacks are
-- the body's brand, so this file still draws something when a spec loads it
-- alone; they are not a second palette, they are the same file's old default.
local THEME = (type(MightiePackTheme) == "table") and MightiePackTheme or nil

local function ledgerColor(token, fallback)
  if THEME and type(THEME.R) == "function" then
    local ok, r, g, b, a = pcall(THEME.R, token)
    if ok and type(r) == "number" then return r, g, b, a or 1 end
  end
  local c = fallback or { 1, 1, 1 }
  return c[1], c[2], c[3], (c[4] or 1)
end

--- The drawing's type sizes. WoW has no weight axis and no letter-spacing:
--- SetFont(path, size, flags) is the whole surface, so the size and the colour
--- carry the hierarchy (see T.SetFont's note in MightiePack/Theme.lua).
local function ledgerFont(fs, size)
  if THEME and type(THEME.SetFont) == "function" then pcall(THEME.SetFont, fs, size) end
end

-- The verdict the advisor reports for a genuine trade-off. Read off the
-- comparator when it is present (never a second hard-coded truth), with the bare
-- literal only as the load-order fallback — the same posture ChestAdvisor.lua
-- itself takes toward Verdict.
local function tradeOffWord()
  local V = rawget(_G, "Verdict")
  if type(V) == "table" and type(V.TRADE_OFF) == "string" then return V.TRADE_OFF end
  return "TRADE_OFF"
end

-- The engine's name for the two-hander gate's decline (Verdict.REASON.G0),
-- read off the comparator like the trade-off word above. A Blocked row
-- whose stored reason is this string is the TWO-HANDER kind of Blocked —
-- the only kind the "usable with" note (buildRows, below) may attach to;
-- a level-Blocked row's stored reason is the cannot-equip family's and
-- never matches.
local function twoHandGateReason()
  local V = rawget(_G, "Verdict")
  if type(V) == "table" and type(V.REASON) == "table"
    and type(V.REASON.G0) == "string" then
    return V.REASON.G0
  end
  return nil
end

-- Rank for the card's own sort order: UPGRADE first, then TRADE_OFF, then the
-- rest. A verdict the advisor did not produce (a future word) lands in "the
-- rest" rather than being dropped.
local function verdictRank(v)
  if v == "UPGRADE" then return 1 end
  return 2
end

-- Does this row carry a MARK (an arrow or a chip)? The toggle narrows the list
-- to these; everything else is the "no change" tail.
local function isMarked(v)
  return v == "UPGRADE"
end

-- The verdict's COLOUR is the information (card t_07f778ca, PART B): green when
-- equipping is right, amber when it is a trade-off, grey when it is refused.
-- One function, so the marker glyph and the verdict word beside it can never be
-- two different colours. The fallback is the body's brand token, for a load
-- without the pack's theme.
local function verdictColor(v)
  if v == "UPGRADE" then return ledgerColor("ledgerUpgrade", C.success) end
  return ledgerColor("ledgerNoUpgrade", C.textMuted)
end

-- The player word for a ROW. The mapping lives on the advisor
-- (ChestAdvisor.tooltipUI), so this tab keeps no second vocabulary — the same
-- rule the Log tab applies.
--
-- Card t_c8970547: ask the ROW, not the stored token. `wordFor` is the one
-- arbitration-aware word the item tooltip and both mark hovers already read, so
-- a pair the model answered SIDEGRADE reads "Sidegrade" in the ledger exactly as
-- it does in the tooltip. A renderer that re-derived the word from `row.verdict`
-- would say "Trade-off" for that same pair, and would drift the moment the
-- state -> token map moved. The token map (`word`) stays only as the fallback
-- for a build whose advisor does not publish `wordFor`; the raw token is last.
local function verdictWord(row)
  local ui = ChestAdvisor and ChestAdvisor.tooltipUI
  local token = type(row) == "table" and row.verdict or row
  if type(ui) == "table" then
    if type(ui.wordFor) == "function" then
      local word = ui.wordFor(row)
      if word ~= nil then return tostring(word) end
    end
    if type(ui.word) == "function" then
      local word = ui.word(token)
      if word ~= nil then return tostring(word) end
    end
  end
  return tostring(token)
end

-- The reason a ROW shows (B6, Wonder audit Part B). The transform lives on
-- the advisor (TOOLTIP_UI.displayReason) — the same shortening and clause
-- the item tooltip applies — so this tab keeps no second version of it.
-- The stored reason is never touched; an advisor that predates the helper
-- leaves the row showing the stored text, as it did before.
local function displayReason(row)
  local ui = ChestAdvisor and ChestAdvisor.tooltipUI
  if type(ui) == "table" and type(ui.displayReason) == "function" then
    local text = ui.displayReason(row)
    if type(text) == "string" then return text end
  end
  return (type(row) == "table" and type(row.reason) == "string") and row.reason or ""
end

-- The row's HEADLINE and DETAIL (Jeremy, Dec 5, 2026): the advisor
-- composes both from the row's structured fields (TOOLTIP_UI.rowText —
-- the decider first, the sized trade and notes after), so this tab
-- keeps no second composer either. nil headline when the row's shape
-- carries no structured decider: the row then shows displayReason, as
-- it did before this change.
local function rowTextOf(row)
  local ui = ChestAdvisor and ChestAdvisor.tooltipUI
  if type(ui) == "table" and type(ui.rowText) == "function" then
    local head, det = ui.rowText(row)
    if type(head) == "string" then return head, det end
  end
  return nil, nil
end

-- NO RARITY COLOUR ON THE NAME (card t_07f778ca, PART B). The drawing's rule is
-- that "the verdict carries the colour and the weight": a row with a blue item
-- name AND a green verdict AND an amber trade-off is five colours in three
-- lines, which is the "panel of panels" look the reshape card ended. The name is
-- the anchor in the ledger's text colour; the verdict is the only coloured word.
-- (The rarity is still recorded on the row — `quality` — it is just not painted.)

local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

-- The item's name and rarity from the client's own read. Never fabricated: a
-- miss falls back to the link's own bracket text, and only then to a literal.
local function itemIdentity(link)
  local name, quality = nil, nil
  if C_Item and type(C_Item.GetItemInfo) == "function" then
    -- pcall prepends the success flag, so the client's returns shift by one:
    -- [1]=ok, [2]=name, [3]=link, [4]=quality. Collected in a table because the
    -- call returns many values and only two of them are wanted here.
    local r = { pcall(C_Item.GetItemInfo, link) }
    if r[1] then
      if not safeIsSecret(r[2]) and type(r[2]) == "string" and r[2] ~= "" then name = r[2] end
      if not safeIsSecret(r[4]) and type(r[4]) == "number" then quality = r[4] end
    end
  end
  if name == nil and not safeIsSecret(link) and type(link) == "string" then
    local bracket = link:match("%[(.-)%]")
    if bracket and bracket ~= "" then name = bracket end
  end
  if name == nil then name = "item" end
  return name, quality
end

-- The item's real client icon was NOT drawn in the ledger drawing (card
-- t_07f778ca, PART B: flat and ruled, no icon column). Concept A Phase 2
-- (Nov 30) supersedes that drawing — the owner picked the card design from
-- pictures — so the icon IS painted now, 36px in a well at the card's left,
-- read by the toast's own call (C_Item.GetItemIconByID on the row's `id`).
-- The row's `id` was already recorded; only the painting is new.

-- Open the bags so the player can see the cell the row is about. Guarded against
-- every name this client family has used; the sweep card owns marker behaviour,
-- so nothing here flashes or touches a cell.
local OPENERS = { "OpenAllBags", "ToggleAllBags", "OpenBackpack", "ToggleBackpack" }

-- True if any bag window on this client is currently shown — the same
-- enumeration the advisor's anyBagFrameShown walks (combined bags, the
-- container's frames, then the classic numbered frames), minus the bank,
-- which is not a surface a row click is trying to show the player.
local function bagsShown()
  local cb = rawget(_G, "ContainerFrameCombinedBags")
  if type(cb) == "table" and type(cb.IsShown) == "function" and cb:IsShown() then
    return true
  end
  local container = rawget(_G, "ContainerFrameContainer")
  if type(container) == "table" and type(container.ContainerFrames) == "table" then
    for _, f in ipairs(container.ContainerFrames) do
      if type(f) == "table" and type(f.IsShown) == "function" and f:IsShown() then
        return true
      end
    end
  end
  local classic = tonumber(rawget(_G, "NUM_CONTAINER_FRAMES")) or 5
  for i = 1, classic do
    local f = rawget(_G, "ContainerFrame" .. i)
    if type(f) == "table" and type(f.IsShown) == "function" and f:IsShown() then
      return true
    end
  end
  return false
end

-- Combat lockdown, read the advisor's way: the read fails CLOSED, so a call
-- that throws counts as combat — the cost of a wrong "not combat" is exactly
-- the opener call the guard below exists to keep unmade.
local function inCombat()
  if type(InCombatLockdown) ~= "function" then return false end
  local ok, v = pcall(InCombatLockdown)
  if not ok then return true end
  return v == true
end

local function openBags()
  -- Dec 6 taint-audit insurance: the audit cleared every in-pack path it
  -- could read EXCEPT an addon calling the bag openers from its own click
  -- handlers, and this is one of the two sites that do. No incident convicts
  -- the site (the one captured block named Healium) — while combat lockdown
  -- holds, NO opener is called. Bags already up need nothing (the player is
  -- looking at the window the click exists to show them); bags down get one
  -- quiet line instead of a call the client may refuse. Out of combat the
  -- sweep below is its old self, call for call.
  if inCombat() then
    if bagsShown() then return true end
    SF.Print("Open your bags after combat to see this upgrade.")
    return false
  end
  for _, name in ipairs(OPENERS) do
    local fn = rawget(_G, name)
    if type(fn) == "function" then
      pcall(fn)
      return true
    end
  end
  return false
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

-- Rows, in the card's order: UPGRADE, then TRADE_OFF, then the rest. The tail
-- inside a rank is ordered by name then link, so the list is repeatable rather
-- than dependent on pairs() order.
-- ---------------------------------------------------------------------------
-- The Equip button (card t_d580ef0c). The Upgrades tab judged a row and could
-- not hand the player the piece; every UPGRADE row now carries one small
-- button in the slot column that equips THAT bag item into the slot its
-- verdict was judged against. The advisor records that slot on the verdict
-- row as `equipSlot` (ChestAdvisor._judgedEquipSlot: the worn slot holding
-- the opponent the verdict named, or the EMPTY member of a finger / trinket
-- pair), so this tab still judges nothing — it targets the slot the row's
-- own verdict was decided against, never the client's default-slot guess.
--
-- ONE equip per click: the equip is the client's own and fires
-- PLAYER_EQUIPMENT_CHANGED, which already invalidates the advisor's judgement
-- memo and schedules a rescan (ChestAdvisor.lua's bag/equip arm), and an open
-- window follows scan() (card t_67fccbc5). The list therefore re-judges on its
-- own — no second refresh path is added here.
--
-- THIS SURFACE IS NEW TO THE TREE: no equip call existed anywhere in the
-- addon before this card, so the calls are PROBED at click time and the names
-- that answered are recorded for the in-client report
-- (SF.UpgradesTabLastEquip). The mechanic is the client's own: the bag item
-- goes on the cursor (C_Container.PickupContainerItem, or the legacy global
-- PickupContainerItem where the namespace is absent) and the DESTINATION
-- equipment slot is then clicked (PickupInventoryItem), so the client swaps
-- the cursor item into THAT slot and the worn item back into the bag slot.
-- C_Container.UseContainerItem is deliberately NOT used: it lets the client
-- choose the slot, which is exactly the finger-guess this card forbids.
-- ---------------------------------------------------------------------------
local EQUIP_W        = 64   -- the button, in the slot column's width
local EQUIP_H        = 16   -- small: it sits under the slot word
local EQUIP_GAP      = 3    -- slot word -> button
local EQUIP_NOTE_GAP = 2    -- button -> the one-line reason, when it has one
local EQUIP_LABEL    = "Equip"
local WHY_W          = 46
local WHY_H          = 16
local WHY_GAP        = 3

-- The last equip attempt, for the in-client report and a spec: the row's bag
-- and slot, the destination slot, the API names that answered, and why a
-- click was refused. Mirrors the toastState() / UpgradesTabState() convention
-- — the tab exposes what it did, it does not re-derive it.
local lastEquip = nil
function SF.UpgradesTabLastEquip() return lastEquip end

-- Is this a bank container? The bank cannot be equipped from: a bank row keeps
-- its verdict and its row, and its Equip button is disabled. The ids are the
-- client's own, read the way the advisor reads them (SF.BANK_BAGS is the
-- shipped list; the reagent bank's id is the client's, never assumed).
local function isBankBag(bag)
  if type(bag) ~= "number" then return false end
  local list = nil
  if type(ChestAdvisor) == "table" and type(ChestAdvisor._bankBags) == "function" then
    local ok, l = pcall(ChestAdvisor._bankBags)
    if ok and type(l) == "table" then list = l end
  end
  if type(list) ~= "table" and type(SF.BANK_BAGS) == "table" then list = SF.BANK_BAGS end
  if type(list) ~= "table" then list = { -1, 5, 6, 7, 8, 9, 10, 11 } end
  for _, b in ipairs(list) do
    if b == bag then return true end
  end
  if type(ChestAdvisor) == "table" and type(ChestAdvisor._reagentBankBag) == "function" then
    local ok, rb = pcall(ChestAdvisor._reagentBankBag)
    if ok and type(rb) == "number" and rb == bag then return true end
  end
  return false
end

-- The client's two-step slot-targeted equip, probed at click time: the bag
-- pickup and the slot click. Either may live under the C_Container namespace
-- or as a bare global on this client family, so the orders are tried; nil
-- when the client exposes neither.
local function equipSurfaces()
  local bagFn, bagName = nil, nil
  if type(C_Container) == "table" and type(C_Container.PickupContainerItem) == "function" then
    bagFn, bagName = C_Container.PickupContainerItem, "C_Container.PickupContainerItem"
  elseif type(PickupContainerItem) == "function" then
    bagFn, bagName = PickupContainerItem, "PickupContainerItem"
  end
  local slotFn, slotName = nil, nil
  if type(PickupInventoryItem) == "function" then
    slotFn, slotName = PickupInventoryItem, "PickupInventoryItem"
  elseif type(C_Container) == "table" and type(C_Container.PickupInventoryItem) == "function" then
    slotFn, slotName = C_Container.PickupInventoryItem, "C_Container.PickupInventoryItem"
  elseif type(EquipCursorItem) == "function" then
    slotFn, slotName = EquipCursorItem, "EquipCursorItem"
  end
  return bagFn, bagName, slotFn, slotName
end

-- Why this row's button cannot equip: a code and the player-visible reason, or
-- nil when it can. Asked at bind time for the disabled state and its reason,
-- and again at click time — the state can move between the two (combat
-- starts, the bank closes, a rescan lands).
local function equipBlockReason(r)
  if type(r) ~= "table" then return "row", nil end
  if r.verdict ~= "UPGRADE" then return "notupgrade", nil end
  if isBankBag(r.bag) then return "bank", "In your bank" end
  if inCombat() then return "combat", "In combat" end
  if type(r.equipSlot) ~= "number" then return "noslot", "No slot" end
  if type(r.bag) ~= "number" or type(r.slot) ~= "number" then
    return "nobag", "No bag slot"
  end
  return nil, nil
end

-- One equip, one click. True when the client calls were made; false when the
-- click was refused. The attempt is recorded either way.
local function equipRow(r)
  local rec = {
    link = (type(r) == "table") and r.link or nil,
    bag  = (type(r) == "table") and r.bag or nil,
    slot = (type(r) == "table") and r.slot or nil,
    dest = (type(r) == "table") and r.equipSlot or nil,
  }
  local code, note = equipBlockReason(r)
  if code ~= nil then
    -- A bank row is silent (its button is disabled and does nothing); combat
    -- and a missing destination say so once, quietly, the way the bag opener
    -- does out of combat.
    if code == "combat" then
      SF.Print("You can't change gear in combat.")
    elseif code == "noslot" or code == "nobag" then
      SF.Print("This upgrade can't be equipped from here.")
    end
    rec.refused = code
    rec.reason = note
    lastEquip = rec
    return false
  end
  -- T-12: refuse before picking up if the cursor already holds an item, so
  -- clicking Equip never swaps an arbitrary held item into the bag slot.
  -- Batch 4 (B4-15): fail closed on pcall failure, secret, or non-false return.
  if type(CursorHasItem) == "function" then
    local okCur, has = pcall(CursorHasItem)
    if not okCur or safeIsSecret(has) or has ~= false then
      SF.Print("Put down the item on your cursor before equipping.")
      rec.refused = "cursorbusy"
      rec.reason = "Cursor busy"
      lastEquip = rec
      return false
    end
  end
  -- T-12: verify the bag slot still holds the judged link before picking up.
  -- If no container link API exists (minimal test harnesses), skip gracefully.
  local linkReader = nil
  if type(C_Container) == "table" and type(C_Container.GetContainerItemLink) == "function" then
    linkReader = C_Container.GetContainerItemLink
  elseif type(GetContainerItemLink) == "function" then
    linkReader = GetContainerItemLink
  end
  if linkReader ~= nil and type(r.link) == "string" then
    local okLink, curLink = pcall(linkReader, r.bag, r.slot)
    if not okLink or safeIsSecret(curLink) or type(curLink) ~= "string" or curLink ~= r.link then
      SF.Print("That bag slot changed — rescanning your bags.")
      rec.refused = "stale"
      rec.reason = "Bag slot changed"
      lastEquip = rec
      if type(ChestAdvisor) == "table" then
        local scanFn = (type(ChestAdvisor.scan) == "function" and ChestAdvisor.scan)
          or (type(ChestAdvisor.Scan) == "function" and ChestAdvisor.Scan)
        if scanFn ~= nil then pcall(scanFn) end
      end
      return false
    end
  end
  local bagFn, bagName, slotFn, slotName = equipSurfaces()
  if bagFn == nil or slotFn == nil then
    SF.Print("This client exposes no equip call.")
    rec.refused = "nosurface"
    lastEquip = rec
    return false
  end
  rec.api = bagName .. " + " .. slotName
  -- The bag item onto the cursor, then the destination slot: the client
  -- swaps the two. Both run inside the click handler, on the client's thread.
  local okBag, errBag = pcall(bagFn, r.bag, r.slot)
  if not okBag then
    rec.refused = "pickupfailed"
    rec.error = tostring(errBag)
    lastEquip = rec
    return false
  end
  -- Batch 4 (B4-15): verify the pickup actually placed an item on the cursor
  -- (non-secret true) before calling slotFn, so a silent pickup refusal never
  -- swaps an empty cursor or unintended item into the destination slot.
  if type(CursorHasItem) == "function" then
    local okCur, has = pcall(CursorHasItem)
    if not okCur or safeIsSecret(has) or has ~= true then
      rec.refused = "pickupfailed"
      rec.reason = "Pickup did not place item on cursor"
      lastEquip = rec
      return false
    end
  end
  local okSlot, errSlot = pcall(slotFn, r.equipSlot)
  if not okSlot then
    -- Never leave the piece hanging on the cursor: the click refused, so the
    -- bag keeps its item and nothing moved.
    if type(ClearCursor) == "function" then pcall(ClearCursor) end
    rec.refused = "equipfailed"
    rec.error = tostring(errSlot)
    lastEquip = rec
    return false
  end
  -- The cursor should be empty again once the client has placed the item; if
  -- it is not, drop it back rather than leave a piece stuck to the mouse.
  if type(CursorHasItem) == "function" then
    local okHas, has = pcall(CursorHasItem)
    if okHas and has == true then
      if type(ClearCursor) == "function" then pcall(ClearCursor) end
      rec.cursorCleared = true
    end
  end
  rec.ok = true
  lastEquip = rec
  return true
end

SF.UpgradesTabEquipRow = equipRow
SF.UpgradesTabEquipBlockReason = equipBlockReason

-- Bind one pooled row's Equip button to the row record it is showing. Called
-- from the layout pass BEFORE the row is measured, so the card makes room for
-- the button (and for its one-line reason, when one shows). Only an Upgrade
-- row gets a button at all.
local function bindEquip(row, r)
  local btn = row.equip
  if type(btn) ~= "table" then return end
  btn.__row = r
  btn.__link = (type(r) == "table") and r.link or nil
  if type(r) ~= "table" or r.verdict ~= "UPGRADE" then
    btn:Hide()
    if type(row.equipNote) == "table" then row.equipNote:Hide() end
    return
  end
  btn:Show()
  local code, note = equipBlockReason(r)
  if code ~= nil then
    if type(btn.Disable) == "function" then btn:Disable() end
    local lr, lg, lb, la = ledgerColor("ledgerDim", C.textDim)
    if type(row.equipLabel) == "table" then
      row.equipLabel:SetTextColor(lr, lg, lb, la)
    end
    if type(row.equipNote) == "table" then
      row.equipNote:SetText(note or "")
      row.equipNote:Show()
    end
  else
    if type(btn.Enable) == "function" then btn:Enable() end
    local lr, lg, lb, la = ledgerColor("ledgerText", C.text)
    if type(row.equipLabel) == "table" then
      row.equipLabel:SetTextColor(lr, lg, lb, la)
    end
    if type(row.equipNote) == "table" then
      row.equipNote:SetText("")
      row.equipNote:Hide()
    end
  end
end

local function bindWhy(row, r)
  local btn = row.whyBtn
  if type(btn) ~= "table" then return end
  btn.__row = r
  local pi = rawget(_G, "MightiePackProofInspector")
  local piEnabled = type(pi) == "table"
    and (type(pi.Enabled) ~= "function" or pi.Enabled() == true)
  if type(r) ~= "table" or type(r.link) ~= "string" or r.link == "" or not piEnabled then
    btn:Hide()
    return
  end
  btn:ClearAllPoints()
  if type(row.equip) == "table" and row.equip:IsShown() then
    if type(row.equipNote) == "table" and row.equipNote:IsShown() then
      btn:SetPoint("TOPRIGHT", row.equipNote, "BOTTOMRIGHT", 0, -WHY_GAP)
    else
      btn:SetPoint("TOPRIGHT", row.equip, "BOTTOMRIGHT", 0, -WHY_GAP)
    end
  else
    btn:SetPoint("TOPRIGHT", row.change, "BOTTOMRIGHT", 0, -WHY_GAP)
  end
  btn:Show()
end

local function buildRows(verdicts)
  local rows = {}
  if type(verdicts) ~= "table" then return rows end
  for link, row in pairs(verdicts) do
    if type(row) == "table" and type(row.verdict) == "string" then
      local name, quality = itemIdentity(link)
      local tabRow = {
        link     = link,
        verdict  = row.verdict,
        -- Card t_c8970547: the model's own answer rides into the tab with the
        -- token. The row WORD is asked of this table (TOOLTIP_UI.wordFor on the
        -- advisor), never re-derived from the token, and it is nil on every row
        -- the model did not answer — exactly the shape the advisor records.
        arbitration = (type(row.arbitration) == "table") and row.arbitration or nil,
        -- The judgement record (Dec 5, 2026): the comparator detail's
        -- structured fields, the headline composer's whole input. The
        -- flat fields under it are the record's own, carried so the
        -- composer's fallbacks (a weighted row's total and tiebreak)
        -- read the same values the tooltip reads.
        judgement = (type(row.judgement) == "table") and row.judgement or nil,
        tieBreak = (type(row.tieBreak) == "table") and row.tieBreak
          or (type(row.judgement) == "table" and type(row.judgement.tieBreak) == "table" and row.judgement.tieBreak)
          or nil,
        weighted = row.weighted,
        tiebreak = (type(row.tiebreak) == "string") and row.tiebreak or nil,
        decidedBy = (type(row.decidedBy) == "string") and row.decidedBy or nil,
        caveat = (type(row.caveat) == "string") and row.caveat or nil,
        tradeOffText = (type(row.tradeOffText) == "string") and row.tradeOffText or nil,
        reason   = (type(row.reason) == "string") and row.reason or "",
        slotWord = (type(row.slotWord) == "string") and row.slotWord or "slot",
        -- The candidate's equip token rides along for ONE reader: the
        -- "usable with" pass below, which must tell a one-handed
        -- main-hand candidate from a two-handed one (their slot words
        -- are the same "main hand").
        equipLoc = (type(row.equipLoc) == "string") and row.equipLoc or nil,
        id       = row.id,
        -- The item's bag and slot ride along (the advisor's record carries
        -- them): the icon's last-resort read asks the container directly.
        bag      = row.bag,
        slot     = row.slot,
        -- The equip destination (card t_d580ef0c): the advisor's own record of
        -- which finger / trinket opponent (or which hand) this verdict was
        -- judged against. The row's Equip button targets THIS slot.
        invSlot   = (type(row.invSlot) == "number") and row.invSlot or nil,
        wornLink  = (type(row.wornLink) == "string") and row.wornLink or nil,
        equipSlot = (type(row.equipSlot) == "number") and row.equipSlot or nil,
        name     = name,
        quality  = quality,
        rank     = verdictRank(row.verdict),
      }
      -- The headline and the detail, composed ONCE per row build from
      -- the structured fields (rowTextOf). headline nil keeps the
      -- displayReason path; detailText nil draws no second string.
      tabRow.headline, tabRow.detailText = rowTextOf(tabRow)
      rows[#rows + 1] = tabRow
    end
  end
  table.sort(rows, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    if a.name ~= b.name then return a.name < b.name end
    return tostring(a.link) < tostring(b.link)
  end)
  -- "Usable with …" (Jeremy, Dec 5, 2026): a two-hander-Blocked row is
  -- blocked only while the two-hander is equipped — when this same list
  -- carries a one-handed main-hand Upgrade, naming it tells the player
  -- the swap that unblocks the slot ("Blocked: your two-handed weapon
  -- uses both hands. Usable with Trogg Scepter."). The FIRST qualifying
  -- row in list order is the one named. A two-handed Upgrade does not
  -- qualify (equipping it keeps the slot closed), and a level-Blocked
  -- row never takes the note — its block is not the equipped weapon.
  local g0 = twoHandGateReason()
  if g0 ~= nil then
    local enabler = nil
    for _, r in ipairs(rows) do
      if r.verdict == "UPGRADE" and r.slotWord == "main hand"
        and type(r.name) == "string" and r.name ~= ""
        and (r.equipLoc == "INVTYPE_WEAPON"
          or r.equipLoc == "INVTYPE_WEAPONMAINHAND") then
        enabler = r
        break
      end
    end
    if enabler ~= nil then
      for _, r in ipairs(rows) do
        if r.verdict == "BLOCKED" and r.reason == g0 then
          r.usableWith = enabler.name
        end
      end
    end
  end
  return rows
end

-- ---------------------------------------------------------------------------
-- Tab state. The FILTER names the verdict bucket the list is narrowed
-- to: nil (every row — the default, so a fresh window shows exactly
-- what getVerdicts() returned, AC-B), "UPGRADE", the trade-off token,
-- "REFUSED" (every row that is none of the named buckets and not
-- BLOCKED), or "UNKNOWN". The toggle button's label always names the
-- CURRENT state ("Showing: All" / "Showing: Upgrades" / …) — Jeremy,
-- Dec 5, 2026: the old label stated what a click would DO ("Upgrades
-- only" over an unfiltered list), which read as the filter already on.
-- The stat tiles set the same filter (SF.UpgradesTabSetFilter); the
-- button toggles All <-> Upgrades, and from a tile-set verdict a click
-- returns to All.
-- ---------------------------------------------------------------------------
local state = {
  filter   = nil,
  rows     = {},   -- every row, sorted (the card's order)
  rendered = {},   -- the rows the filter admits
  pool     = {},   -- one Button per index, created once
  offset   = 0,
  shown    = 0,    -- rows on the page the layout last placed
  host     = nil,
  layout   = nil,
}

-- The toggle's label for a filter value: the state named, never the
-- action. The trade-off label is keyed by the comparator's own token.
local function filterLabel(filter)
  if filter == nil then return "Showing: All" end
  if filter == "UPGRADE" then return "Showing: Upgrades" end
  if filter == "NOTUPGRADE" then return "Showing: Not an upgrade" end
  if filter == "UNKNOWN" then return "Showing: Can't judge" end
  return "Showing: All"
end

-- Does the current filter admit this row? The REFUSED bucket mirrors
-- the summary's counting exactly (W.Summary in the pack window): a
-- row that is not an upgrade, a trade-off or a can't-judge — and not
-- BLOCKED, which is its own kind with no tile and no filter entry, so
-- it shows under All alone.
local function filterAdmits(row)
  local f = state.filter
  if f == nil then return true end
  local v = row.verdict
  if f == "NOTUPGRADE" then
    return v ~= "UPGRADE" and v ~= "UNKNOWN" and v ~= "BLOCKED"
  end
  return v == f
end

-- The list's width is DERIVED (Concept A Phase 3): the rail took a fixed
-- slice of the body, so the old ROW_W constant could only be wrong. The
-- host's width minus the body's pads, read when layout runs; the pre-rail
-- measure survives only as the fallback for a host reporting nothing yet.
local function listWidth(host)
  local h = host or state.host
  local w = 0
  if type(h) == "table" and type(h.GetWidth) == "function" then
    w = h:GetWidth() or 0
  end
  if type(w) ~= "number" or w <= 0 then return ROW_W_FALLBACK end
  return math.max(320, w - BODY_PAD * 2)
end

-- The text column's width, taken from the list's CURRENT width: the row
-- insets, the icon well, the change column and the card's pads are not text.
-- Read it where it is used, never only where a row is built — rows are pooled
-- and outlive the body they were born in, so a width baked at build time (the
-- 780 fallback before the host settles, a wider window) wraps a reason at a
-- width the card no longer has: its lines run past the card's right edge and
-- the viewport clips them (Phase 0 of the visual pass). buildRow takes its
-- first width here; every layout pass re-applies it before measuring.
local function textColumnWidth()
  local textLeft = CARD_PAD + WELL + 10
  local w = listWidth() - ROW_INSET * 2 - textLeft - CHANGE_W - CARD_PAD - 8
  if w < 120 then w = 120 end
  return w
end

-- A read-only snapshot for the tests. Mirrors the toastState() convention: the
-- tab exposes what it drew, it does not re-derive it.
--   * `rows`    — every row, in the card's sort order (the full verdict set);
--   * `admitted`— the rows the toggle currently admits (a subset of `rows`);
--   * `shown`   — how many of the admitted rows the layout placed on the page.
function SF.UpgradesTabState()
  local out = {
    showAll  = state.filter == nil,
    filter   = state.filter or "ALL",
    total    = #state.rows,
    admitted = #state.rendered,
    shown    = state.shown or 0,
    offset   = state.offset,
    rows     = {},
    rendered = {},
  }
  for i, r in ipairs(state.rows) do
    out.rows[i] = {
      link = r.link, verdict = r.verdict, reason = r.reason,
      slotWord = r.slotWord, name = r.name, rank = r.rank,
      headline = r.headline, detail = r.detailText,
      equipSlot = r.equipSlot, tieBreak = r.tieBreak,
    }
  end
  for i, r in ipairs(state.rendered) do
    out.rendered[i] = {
      link = r.link, verdict = r.verdict, reason = r.reason,
      slotWord = r.slotWord, name = r.name, rank = r.rank,
      headline = r.headline, detail = r.detailText,
      equipSlot = r.equipSlot, tieBreak = r.tieBreak,
    }
  end
  -- The toggle's label and the section head's count line, as drawn:
  -- the filter's public face, read off the widgets rather than
  -- re-derived, so a spec sees what the player sees.
  local toggle = state.host and state.host.toggle
  out.toggleLabel = toggle and toggle.label and toggle.label:GetText() or nil
  local count = state.host and state.host.count
  out.subheader = count and count:GetText() or nil
  -- StatForge #129, folded: the pack's third column label IS the slot header
  -- (one font string, not a second one). nil when the header was never built:
  -- a literal fallback here would let a missing header pass for a present one.
  local colSlot = state.host and state.host.colSlot
  out.slotHeader = colSlot and colSlot:GetText() or nil
  out.slotHeaderShown = colSlot and colSlot:IsShown() or false
  -- The spirit note, as drawn: its text and whether it is on screen.
  local note = state.host and state.host.spiritNote
  out.spiritNote = note and note:GetText() or nil
  out.spiritNoteShown = note and note:IsShown() or false
  -- S4: the weights bracket line, as drawn.
  local wl = state.host and state.host.weights
  out.weightsLine = wl and wl:GetText() or nil
  out.weightsLineShown = wl and wl:IsShown() or false
  return out
end

-- Set the verdict filter, by the SUMMARY's key — the stat tiles'
-- vocabulary (UI.lua's TILE_DEFS) plus "all". Callable from the tiles
-- and from a test, as well as reached by the toggle through
-- SF.UpgradesTabToggleFilter. It changes the ROW SET only — the
-- verdict data is untouched. Returns the filter now in force (nil for
-- All).
local FILTER_BY_KEY = {
  all      = false,  -- false marks "clear the filter" below
  upgrade  = "UPGRADE",
  notupgrade = "NOTUPGRADE",
  unknown  = "UNKNOWN",
}
function SF.UpgradesTabSetFilter(key)
  if key == "tradeoff" or key == "refused" then
    state.filter = "NOTUPGRADE"
  elseif FILTER_BY_KEY[key] ~= nil then
    local f = FILTER_BY_KEY[key]
    -- Written out longhand on purpose: `cond and nil or f` evaluates
    -- to f when cond holds (the and-nil collapses), which would park
    -- the filter at false — a state nothing admits and the label
    -- reads as All.
    if f == false then state.filter = nil else state.filter = f end
  else
    return state.filter
  end
  state.offset = 0
  if state.host and state.layout then
    SF.RefreshActiveTab()
  end
  return state.filter
end

-- The toggle button's own action: All <-> Upgrades. From a tile-set
-- verdict (Trade-offs / Refused / Can't judge) a click returns to All
-- — the reading flagged in the change's PR: the button is the way
-- back, the tiles are the way in.
function SF.UpgradesTabToggleFilter()
  if state.filter == nil then
    return SF.UpgradesTabSetFilter("upgrade")
  end
  return SF.UpgradesTabSetFilter("all")
end

-- The pre-filter seam, kept for its existing callers: "show all" is
-- the All filter, and its opposite is the Upgrades filter the button
-- toggles to (the old marked-only middle state — upgrades AND
-- trade-offs — is retired with the binary toggle; the trade-off tile
-- is that view now). Returns whether the list is unfiltered.
function SF.UpgradesTabSetShowAll(on)
  if on then
    SF.UpgradesTabSetFilter("all")
  else
    SF.UpgradesTabSetFilter("upgrade")
  end
  return state.filter == nil
end

-- ---------------------------------------------------------------------------
-- One-time widget build. Everything created here is created exactly once.
--
-- THE CARD ROW (Concept A Phase 2, Nov 30 — supersedes the ledger row of
-- card t_07f778ca, PART B, on the owner's pick of the card drawing):
--
--   icon (36, in a well)     the item's real icon, the toast's own read
--   pill                     the verdict word on a pill in the verdict's
--                            colour, ABOVE the name — the pill is the marker
--   name                     the anchor, on its own line under the pill
--     reason                 beneath the name, muted — never beside it, so a
--                            long reason grows the card instead of pushing
--                            the name sideways
--   change (110, right)      what the verdict would change, dim and quiet
--
-- The cards separate themselves (a gap and a shadow, no hairline), and the
-- row's height is still MEASURED from its text (card t_4e5ad8a4 stands).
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

-- Paint a row's card: the resting fill and edge, or the hover pair. ONE
-- function, called from the bind and from the hover scripts, so the card a
-- row rests with is the card its hover leaves it with.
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
  -- backdrop, so a hovered card warms whichever border it is wearing.
  if type(row.cardArtBorder) == "table"
    and type(row.cardArtBorder.SetBackdropBorderColor) == "function" then
    row.cardArtBorder:SetBackdropBorderColor(lr, lg, lb, la)
  end
end

local function buildRow(parent, index)
  local row = CreateFrame("Button", "TouchstoneUpgradeRow" .. index, parent)
  row:SetHeight(CARD_MIN)
  -- No pitch baked in here (card t_4e5ad8a4). The row's own height is set from
  -- its measured text and it is PLACED by the stacking pass (SF.StackRow), so a
  -- reason that wraps to three lines pushes the next row down instead of
  -- printing over it.
  row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)

  -- THE CARD (Concept A Phase 2, Nov 30). The card frame spans the row minus
  -- the inter-card gap at its bottom; its rounded edge is the shipped
  -- card-edge.tga over a WHITE8X8 fill, tinted from the craft tokens. The
  -- shadow is the shipped shadow.tga, slipped a few px down behind it.
  -- The frame is created WITH BackdropTemplate: on this client a plain frame
  -- has no SetBackdrop at all (every other backdropped surface in the pack —
  -- BugReport, Diagnostics, the gear menu — is templated for this reason),
  -- and the first Phase 2 build's untemplated card silently painted nothing
  -- in the live client while the pills and shadows around it drew fine.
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

  -- The icon, in its well: a deep square the sheet's own colour, the item's
  -- real icon centred in it at bind time. An item the client cannot icon
  -- leaves the well empty — the layout never moves.
  local well = card:CreateTexture(nil, "ARTWORK")
  well:SetSize(WELL, WELL)
  well:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -PAD_TOP)
  local wr, wg, wb = ledgerColor("pillText", C.bg)
  well:SetColorTexture(wr, wg, wb, 0.9)
  row.iconWell = well

  local icon = card:CreateTexture(nil, "OVERLAY")
  icon:SetSize(ICON, ICON)
  icon:SetPoint("CENTER", well, "CENTER", 0, 0)
  icon:Hide()
  row.icon = icon

  -- The verdict PILL: two shipped caps and a WHITE8X8 middle, tinted with the
  -- verdict's colour at bind time, the word centred on it in the sheet's dark
  -- (a bright pill) or the paper text (a dim one). The pill REPLACES the old
  -- gutter's mark + word: the word itself is the marker now, which is also
  -- why no separate glyph survives here.
  local textLeft = CARD_PAD + WELL + 10
  local pill = CreateFrame("Frame", nil, card)
  pill:SetHeight(PILL_H)
  pill:SetWidth(64)
  pill:SetPoint("TOPLEFT", card, "TOPLEFT", textLeft, -PAD_TOP)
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
  local word = pill:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ledgerFont(word, PILL_SIZE)
  word:SetPoint("CENTER", pill, "CENTER", 0, 0)
  word:SetJustifyH("CENTER")
  row.pill, row.pillCapL, row.pillCapR, row.pillMid = pill, capL, capR, mid
  row.verdictWord = word

  -- The name and the reason share one column under the pill, so they wrap at
  -- the same width.
  local textWidth = textColumnWidth()

  local name = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ledgerFont(name, NAME_SIZE)
  name:SetPoint("TOPLEFT", pill, "BOTTOMLEFT", 0, -PILL_GAP)
  name:SetWidth(textWidth)
  name:SetJustifyH("LEFT")
  row.itemName = name

  local reason = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  ledgerFont(reason, REASON_SIZE)
  reason:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -NAME_GAP)
  reason:SetWidth(textWidth)
  reason:SetJustifyH("LEFT")
  -- 2px of line spacing on the reason text (Jeremy, Dec 5, 2026).
  -- Probed: a client (or harness) without the call keeps the default.
  if type(reason.SetSpacing) == "function" then
    reason:SetSpacing(REASON_SPACING)
  end
  row.reason = reason

  -- The DETAIL string: the reason's second line of voice — the sized
  -- trade and the notes, smaller and dimmer than the headline above
  -- it, sharing its column and its spacing. Hidden unless the row
  -- carries detail text; the layout pass owns its width exactly as it
  -- owns the reason's (Phase 0's rule: widths are re-applied before
  -- measuring, never baked at build).
  local detail = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  ledgerFont(detail, DETAIL_SIZE)
  detail:SetPoint("TOPLEFT", reason, "BOTTOMLEFT", 0, -DETAIL_GAP)
  detail:SetWidth(textWidth)
  detail:SetJustifyH("LEFT")
  local dtr, dtg, dtb, dta = ledgerColor("ledgerDim", C.textDim)
  detail:SetTextColor(dtr, dtg, dtb, dta)
  if type(detail.SetSpacing) == "function" then
    detail:SetSpacing(REASON_SPACING)
  end
  detail:Hide()
  row.detail = detail

  -- The change column: the same width as the token, right-aligned, dim.
  local change = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  ledgerFont(change, REASON_SIZE)
  change:SetPoint("TOPRIGHT", card, "TOPRIGHT", -CARD_PAD, -PAD_TOP)
  change:SetWidth(CHANGE_W)
  change:SetJustifyH("RIGHT")
  local dr, dg, db, da = ledgerColor("ledgerDim", C.textDim)
  change:SetTextColor(dr, dg, db, da)
  row.change = change
  -- The EQUIP button (card t_d580ef0c): a small button in the row's right-hand
  -- column, under the slot word. Created ONCE here and re-bound to each row in
  -- the layout pass (bindEquip); shown only where the row's verdict is the
  -- current Upgrade. Its click is the ONE equip path (equipRow) — the row's own
  -- click (open the bags) is not reached from here.
  local equip = CreateFrame("Button", nil, card, "BackdropTemplate")
  equip:SetSize(EQUIP_W, EQUIP_H)
  equip:SetPoint("TOPRIGHT", change, "BOTTOMRIGHT", 0, -EQUIP_GAP)
  if type(equip.SetBackdrop) == "function" then
    equip:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
  end
  local ebr, ebg, ebb, eba = ledgerColor("cardBgHover", C.surface)
  if type(equip.SetBackdropColor) == "function" then
    equip:SetBackdropColor(ebr, ebg, ebb, eba)
  end
  local equipLabel = equip:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  ledgerFont(equipLabel, PILL_SIZE)
  equipLabel:SetPoint("CENTER", equip, "CENTER", 0, 0)
  equipLabel:SetText(EQUIP_LABEL)
  local elr, elg, elb, ela = ledgerColor("ledgerText", C.text)
  equipLabel:SetTextColor(elr, elg, elb, ela)
  equip.label = equipLabel
  equip:Hide()
  row.equip, row.equipLabel = equip, equipLabel

  -- The one-line reason a row's button is disabled (a bank item, combat):
  -- under the button, the same column, dim. Hidden while the row can equip.
  local equipNote = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  ledgerFont(equipNote, DETAIL_SIZE)
  equipNote:SetPoint("TOPRIGHT", equip, "BOTTOMRIGHT", 0, -EQUIP_NOTE_GAP)
  equipNote:SetWidth(CHANGE_W)
  equipNote:SetJustifyH("RIGHT")
  local enr, eng, enb, ena = ledgerColor("ledgerDim", C.textDim)
  equipNote:SetTextColor(enr, eng, enb, ena)
  equipNote:Hide()
  row.equipNote = equipNote

  -- The button's own scripts: the click runs the equip path; hover keeps the
  -- card lifted and the item's own tooltip open, as hovering the row does.
  equip:SetScript("OnClick", function(self)
    if type(self.__row) == "table" then equipRow(self.__row) end
  end)
  equip:SetScript("OnEnter", function()
    paintCard(row, true)
    if type(row.__link) == "string" and GameTooltip then
      GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
      GameTooltip:SetHyperlink(row.__link)
      GameTooltip:Show()
    end
  end)
  equip:SetScript("OnLeave", function()
    paintCard(row, false)
    if GameTooltip then GameTooltip:Hide() end
  end)

  local whyBtn = CreateFrame("Button", nil, card, "BackdropTemplate")
  whyBtn:SetSize(WHY_W, WHY_H)
  whyBtn:SetPoint("TOPRIGHT", change, "BOTTOMRIGHT", 0, -WHY_GAP)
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
        source = "upgrades",
        slotOverride = r.invSlot or r.equipSlot,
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
      GameTooltip:AddLine("Inspect how Touchstone judged this item.", mr, mg, mb, true)
      GameTooltip:Show()
    end
  end)
  whyBtn:SetScript("OnLeave", function()
    paintCard(row, false)
    if GameTooltip then GameTooltip:Hide() end
  end)

  -- Hover: the card lifts (the audit's missing hover background) AND the
  -- client's own tooltip opens on the item's own link. The advisor's existing
  -- post-call adds the Touchstone verdict line to it on the live client; no
  -- second tooltip path is built here.
  row:SetScript("OnEnter", function(self)
    paintCard(self, true)
    if type(self.__link) ~= "string" or not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(self.__link)
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function(self)
    paintCard(self, false)
    if GameTooltip then GameTooltip:Hide() end
  end)
  -- Click opens the bags. Flashing the cell is the sweep card's business; this
  -- only gets the player to the right window. SHIFT-click instead puts the
  -- item's link in chat (shiftLink, above) and leaves the bags shut.
  row:SetScript("OnClick", function(self)
    if shiftLink(self.__link) then return end
    openBags()
  end)

  -- Phase 2 groundwork: the client's tooltip border around the card,
  -- when this client carries it (the host theme's probe decides). It is
  -- an edge file on its own overlay frame — the backdrop mechanism the
  -- shipped ring slices cannot use, safe here because THIS texture is
  -- made to tile as an edge. When it answers, it replaces the shipped
  -- slices (they hide, and paintCard tints the art border with the same
  -- tokens); when it does not, no overlay is built and the slices stand
  -- exactly as they were.
  --
  -- The overlay is built LAST and as a child of the ROW, anchored to the
  -- card (Dec 5, 2026, the first-row fix): the groundwork build created
  -- it mid-construction, parented to the card, BEFORE the card's text
  -- regions existed — and on the live client the first pooled row's
  -- name, headline and detail then never painted, in a settled window,
  -- while its pill, icon and slot word (built before or outside the
  -- card's text chain) painted and the card measured its full height.
  -- The Log tab, which builds no overlay, never showed it; the harness,
  -- which models no render pipeline, cannot reproduce it. The overlay
  -- now stands outside the card's construction sequence entirely; what
  -- it draws is unchanged. (repopulate also resolves the slot before
  -- the pool loop, so the theme's one-time probe can never fire inside
  -- a row's construction either.)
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

-- One row's height: the TALLEST of its columns, MEASURED (a FontString's
-- GetHeight is its rendered height, wrapped lines included), plus the card's
-- padding and the inter-card gap. CARD_MIN is a floor, not a pitch: a one-line
-- row keeps the floor, a three-line reason makes the card taller and the next
-- card starts below it — the rule this file must never lose (card t_4e5ad8a4).
-- A font string's wrapped line count at its current width, from its
-- measured height: a line is the glyph size at the client's 1.35
-- line-height factor (the harness models the same factor), plus the
-- string's own line spacing between lines.
local function fsLines(fs)
  if type(fs) ~= "table" or type(fs.GetHeight) ~= "function" then return 1 end
  local h = fs:GetHeight() or 0
  if h <= 0 then return 0 end
  local size = REASON_SIZE
  if type(fs.GetFont) == "function" then
    local _, s = fs:GetFont()
    if type(s) == "number" and s > 0 then size = s end
  end
  local spacing = 0
  if type(fs.GetSpacing) == "function" then spacing = fs:GetSpacing() or 0 end
  local lh = size * 1.35 + spacing
  if lh <= 0 then return 1 end
  return math.max(1, math.floor((h + spacing) / lh + 0.5))
end

-- THE 3-LINE CAP (Jeremy, Dec 5, 2026): the visible reason — headline
-- plus detail together — never runs past three lines in the card;
-- whatever does not fit lives in the item tooltip, which keeps the
-- full text. The DETAIL is what gives: its trailing words drop until
-- the pair fits. The row record's stored detail is never touched —
-- the trim is re-derived from it on every layout pass, so a wider
-- window restores the words.
local REASON_MAX_LINES = 3
local function capRowText(row)
  local detail = row.detail
  if type(detail) ~= "table" or not detail:IsShown() then return end
  local full = row.__detailFull
  if type(full) ~= "string" then return end
  local text = full
  local guard = 0
  while fsLines(row.reason) + fsLines(detail) > REASON_MAX_LINES
    and guard < 200 do
    guard = guard + 1
    local shorter = text:gsub("%s+[^%s]+$", "")
    if shorter == text or shorter == "" then
      text = ""
      break
    end
    text = shorter
    detail:SetText(text)
  end
  if text == "" then detail:Hide() end
end

local function rowHeight(row)
  local textH = PILL_H + PILL_GAP + (row.itemName:GetHeight() or 0)
    + NAME_GAP + (row.reason:GetHeight() or 0)
  if type(row.detail) == "table" and row.detail:IsShown() then
    textH = textH + DETAIL_GAP + (row.detail:GetHeight() or 0)
  end
  local changeH = row.change:GetHeight() or 0
  -- The equip column (card t_d580ef0c): the slot word heads the column and the
  -- Equip button — with its one-line reason, when one shows — hangs under it,
  -- so the card makes room for what the column actually draws, exactly as it
  -- does for the prose.
  if type(row.equip) == "table" and row.equip:IsShown() then
    changeH = changeH + EQUIP_GAP + (row.equip:GetHeight() or 0)
    if type(row.equipNote) == "table" and row.equipNote:IsShown() then
      changeH = changeH + EQUIP_NOTE_GAP + (row.equipNote:GetHeight() or 0)
    end
  end
  if type(row.whyBtn) == "table" and row.whyBtn:IsShown() then
    changeH = changeH + WHY_GAP + (row.whyBtn:GetHeight() or 0)
  end
  local inner = WELL
  if textH > inner then inner = textH end
  if changeH > inner then inner = changeH end
  local h = PAD_TOP + inner + PAD_BOTTOM + CARD_GAP
  if h < CARD_MIN then h = CARD_MIN end
  return h
end

local function build(host)
  -- The section head: "Upgrades" and the count in the ledger's own words
  -- ("5 judged · 2 worth taking"), both set from the list at render time.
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

  -- The spirit note (Jeremy's ruling, Dec 4, 2026): the unmeasured-spirit
  -- decline, printed ONCE here when any judged row carries it, instead of
  -- as a tail on every healer row (the rows no longer carry it — the
  -- advisor's displayReason). The words are the advisor's own
  -- (TOOLTIP_UI.spiritNoteText, the decline clause's sentence); this tab
  -- only decides whether the condition is present in its rows, at render.
  -- The Phase 1 restructure (PR #188, shipped in v0.3.50-beta) kept the
  -- note in THIS header layout — between the tiles and the list, its
  -- placement pinned by tests/window_spirit_note_placement_spec.lua.
  -- It stays here: do not drop it in a future restructure.
  -- S4 (card t_d7cf1998): the bracket line — which weights this list was
  -- measured against. The advisor owns the words (ChestAdvisor.weightsLine);
  -- the label only prints what it is handed.
  local weights = SF.UI_CreateLabel(host, "", "GameFontNormalSmall")
  weights:SetPoint("TOPLEFT", host, "TOPLEFT", BODY_PAD, -(BODY_PAD + 22))
  weights:SetWidth(listWidth(host))
  weights:SetJustifyH("LEFT")
  local wr, wg, wb, wa = ledgerColor("ledgerMuted", C.textMuted)
  weights:SetTextColor(wr, wg, wb, wa)
  weights:Hide()
  host.weights = weights

  local note = SF.UI_CreateLabel(host, "", "GameFontNormalSmall")
  note:SetPoint("TOPLEFT", host, "TOPLEFT", BODY_PAD, -(BODY_PAD + 22))
  note:SetWidth(listWidth(host))
  note:SetJustifyH("LEFT")
  local nr, ng, nb, na = ledgerColor("ledgerMuted", C.textMuted)
  note:SetTextColor(nr, ng, nb, na)
  note:Hide()
  host.spiritNote = note

  -- The filter toggle. Its label states the CURRENT filter ("Showing:
  -- All"), never what a click will do — the widest label ("Showing:
  -- Can't judge") sets the width.
  local toggle = SF.UI_CreateButton(host, "Showing: All", 160, 24)
  toggle:SetPoint("TOPRIGHT", -BODY_PAD, -(BODY_PAD - 8))
  toggle:SetScript("OnClick", function()
    SF.UpgradesTabToggleFilter()
  end)
  host.toggle = toggle

  -- The column-label line: ITEM AND REASON / SLOT, at 10px uppercase.
  -- Uppercase IS the client's substitute for letter-spacing (a FontString has
  -- none); the labels sit on the same columns as the cards, so a column cannot
  -- drift from its heading.
  local labels = CreateFrame("Frame", "TouchstoneUpgradesColumns", host)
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
  -- Phase 2: the pill sits inside the item column (above the name), so there
  -- is no separate VERDICT column to label — the item label starts where the
  -- cards' text column starts.
  host.colItem = columnLabel("ITEM AND REASON", ROW_INSET + CARD_PAD + WELL + 10,
    listWidth(host) - (ROW_INSET + CARD_PAD + WELL + 10) - CHANGE_W - 8)
  -- StatForge #129: the third column is labelled SLOT (it holds the slot word).
  -- colSlot is the same font string under upstream's name, so the tests and the
  -- render rule below read one header, never a second one.
  host.colChange = columnLabel("SLOT",
    listWidth(host) - ROW_INSET * 2 - CHANGE_W, CHANGE_W, "RIGHT")
  host.colSlot = host.colChange
  -- The change column is RIGHT-anchored to the labels frame (Phase 3): its
  -- right edge is a fact about the frame, not about a width constant, so it
  -- stays true whatever width the rail leaves the body.
  host.colChange:ClearAllPoints()
  host.colChange:SetPoint("TOPRIGHT", labels, "TOPRIGHT", -ROW_INSET * 2, 0)
  host.colChange:SetWidth(CHANGE_W)
  host.columns = labels

  -- The viewport. A plain frame with a wheel handler: no UIPanelScrollFrameTemplate,
  -- no second named scroll global, no new art. Rows live in a child frame that is
  -- sized once and re-positioned by the wheel handler.
  local viewport = CreateFrame("Frame", "TouchstoneUpgradesViewport", host)
  viewport:SetPoint("TOPLEFT", labels, "BOTTOMLEFT", 0, -6)
  viewport:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -BODY_PAD, BODY_PAD)
  viewport:EnableMouseWheel(true)
  -- A row is admitted to a page only if it fits, but one row taller than the
  -- whole viewport is still admitted (SF.PageRows) — clip so that case cannot
  -- paint over the panel. Guarded: not every client exposes the call.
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
    local shown = #state.rendered
    -- One row per wheel step, all the way to the last row: the page is whatever
    -- fits, so "rows minus a page" is no longer a number that can be known here.
    local maxOffset = math.max(0, shown - 1)
    state.offset = math.max(0, math.min(maxOffset, state.offset + delta))
    if state.layout then state.layout() end
  end
  viewport:SetScript("OnMouseWheel", function(_, delta) scrollBy(-(delta or 0)) end)
  host.scrollBy = scrollBy

  local empty = SF.UI_CreateLabel(host,
    "No verdicts yet — open your bags, or run /up rescan.", "GameFontHighlight")
  empty:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 20, -40)
  empty:SetWidth(600)
  empty:SetJustifyH("LEFT")
  empty:SetTextColor(C.textMuted[1], C.textMuted[2], C.textMuted[3])
  host.empty = empty

  state.host = host
  if type(SF.BestSetMount) == "table" and type(SF.BestSetMount.build) == "function" then
    pcall(SF.BestSetMount.build, host)
  end

  local proofBtn = SF.UI_CreateButton(host, "Proof Inspector", 108, 24)
  if type(host.bestSetBtn) == "table" then
    proofBtn:SetPoint("RIGHT", host.bestSetBtn, "LEFT", -8, 0)
    if type(host.bestSetCombatNote) == "table" then
      host.bestSetCombatNote:ClearAllPoints()
      host.bestSetCombatNote:SetPoint("RIGHT", proofBtn, "LEFT", -8, 0)
    end
  else
    proofBtn:SetPoint("RIGHT", toggle, "LEFT", -8, 0)
  end
  proofBtn:SetScript("OnClick", function()
    local panel = rawget(_G, "MightiePackProofInspectorPanel")
    local pi = rawget(_G, "MightiePackProofInspector")
    if type(panel) == "table" and type(panel.Show) == "function" then
      local last = (type(pi) == "table" and type(pi.LastProof) == "function") and pi.LastProof() or nil
      pcall(panel.Show, last)
    end
  end)
  host.proofInspectorBtn = proofBtn
  if type(count) == "table" then
    count:SetJustifyH("LEFT")
    if type(count.SetWordWrap) == "function" then count:SetWordWrap(false) end
    count:SetPoint("RIGHT", proofBtn, "LEFT", -8, 0)
  end
end

-- ---------------------------------------------------------------------------
-- Repopulate. Reads the pool; creates a row only when the pool is too small, so
-- a tab switch or a rescan reuses the same frames.
-- ---------------------------------------------------------------------------
local function repopulate(host)
  state.rows = buildRows(ChestAdvisor and ChestAdvisor.getVerdicts())
  state.rendered = {}
  for _, r in ipairs(state.rows) do
    if filterAdmits(r) then
      state.rendered[#state.rendered + 1] = r
    end
  end

  -- The card-border slot resolves BEFORE any pooled row is built
  -- (Dec 5, 2026, the first-row fix): the slot's first read runs the
  -- theme's one-time probe — a scratch frame and texture created inside
  -- Theme.ArtFile — and that work must never land inside a row's own
  -- construction. The first pooled row is the only row it could ever
  -- coincide with, and on the live client that row's name, headline and
  -- detail never painted (its pill, icon and card painted, and the card
  -- still measured its full height: the text was set and measured, it
  -- simply never drew). Later rows read the remembered answer.
  if THEME and type(THEME.ArtFile) == "function" then
    pcall(THEME.ArtFile, "cardBorder")
  end

  local n = #state.rendered
  for i = 1, n do
    if not state.pool[i] then
      state.pool[i] = buildRow(host.rowParent, i)
    end
  end

  local maxOffset = math.max(0, n - 1)
  if state.offset > maxOffset then state.offset = maxOffset end

  -- Card t_4e5ad8a4: the row model. Every admitted row is BOUND and MEASURED
  -- first (its height is its own text), then the page is the run of rows that
  -- fits the viewport, and each row is placed at the previous row's BOTTOM.
  -- Upgrades and Log run the same two helpers (SF.PageRows / SF.StackRow), so
  -- the two lists cannot drift apart.
  state.layout = function()
    -- The row parent's width follows the host (Phase 3): re-read on every
    -- pass so the cards always span the body's real width.
    if host.rowParent then host.rowParent:SetWidth(listWidth()) end
    -- Phase 0: the pooled rows take the text column's width from THIS pass's
    -- list width, before any row is bound or measured — a row born under
    -- another width would otherwise keep wrapping at it.
    local textWidth = textColumnWidth()
    for _, pooled in ipairs(state.pool) do
      pooled.itemName:SetWidth(textWidth)
      pooled.reason:SetWidth(textWidth)
      if type(pooled.detail) == "table" then
        pooled.detail:SetWidth(textWidth)
      end
    end
    for i, row in ipairs(state.pool) do
      local r = state.rendered[i]
      if r then
        row.__link = r.link
        -- The change column: what this verdict would change (the advisor's own
        -- slot word — the same word its tooltip uses), dim and right-aligned.
        row.change:SetText(r.slotWord or "")
        -- The Equip button (card t_d580ef0c): bound before the row is
        -- measured, so a row that shows the button (or its one-line reason)
        -- makes room for it. Only an Upgrade row gets one.
        bindEquip(row, r)
        bindWhy(row, r)

        -- The name is the anchor: one line, the ledger's text colour (PART B).
        -- The verdict, not the item's rarity, carries the colour.
        row.itemName:SetText(r.name)
        local nr, ng, nb, na = ledgerColor("ledgerText", C.text)
        row.itemName:SetTextColor(nr, ng, nb, na)

        -- The reason: its OWN line under the name, muted — secondary, but
        -- readable; never dimmed into the background and never beside the name.
        -- Dec 5, 2026: the line is the HEADLINE (the decider, composed
        -- from the row's structured fields at build) when the row carries
        -- one, and the display reason when it does not; the DETAIL string
        -- under it carries the trade and the notes, capped with the
        -- headline at three lines between them (capRowText).
        if r.headline ~= nil then
          row.reason:SetText(r.headline)
        elseif r.usableWith ~= nil then
          -- The Blocked row's own sentence, plus the swap that unblocks
          -- it (buildRows named the enabler). The tooltip keeps the
          -- advisor's text, as it always has — this note is the list's.
          row.reason:SetText(displayReason(r)
            .. " Usable with " .. r.usableWith .. ".")
        else
          row.reason:SetText(displayReason(r))
        end
        local rr, rg, rb, ra = ledgerColor("ledgerMuted", C.textMuted)
        row.reason:SetTextColor(rr, rg, rb, ra)
        if type(row.detail) == "table" then
          if type(r.detailText) == "string" and r.detailText ~= "" then
            row.__detailFull = r.detailText
            row.detail:SetText(r.detailText)
            row.detail:Show()
          else
            row.__detailFull = nil
            row.detail:Hide()
          end
          capRowText(row)
        end

        -- The verdict: the WORD is the row's (card t_c8970547 — an arbitrated
        -- pair reads the model's word here exactly as it does in the tooltip),
        -- and the PILL carries its colour. A marked verdict (upgrade or
        -- trade-off) gets the bright pill with the sheet's dark word; the rest
        -- get a dim bronze pill with the paper word — the word is always
        -- readable, the colour always agrees with the verdict.
        local vr, vg, vb = verdictColor(r.verdict)
        row.verdictWord:SetText(verdictWord(r))
        local pillW = (row.verdictWord:GetStringWidth() or 0) + PILL_H + 8
        if pillW < 54 then pillW = 54 end
        row.pill:SetWidth(pillW)
        if isMarked(r.verdict) then
          row.pillCapL:SetVertexColor(vr, vg, vb, 1)
          row.pillCapR:SetVertexColor(vr, vg, vb, 1)
          row.pillMid:SetVertexColor(vr, vg, vb, 1)
          local pr, pg, pb, pa = ledgerColor("pillText", C.bg)
          row.verdictWord:SetTextColor(pr, pg, pb, pa)
        elseif r.verdict == "NOT_UPGRADE" and type(r.tieBreak) == "table" then
          local tr, tg, tb = ledgerColor("ledgerTradeoff", C.warning)
          row.pillCapL:SetVertexColor(tr, tg, tb, 1)
          row.pillCapR:SetVertexColor(tr, tg, tb, 1)
          row.pillMid:SetVertexColor(tr, tg, tb, 1)
          local pr, pg, pb, pa = ledgerColor("pillText", C.bg)
          row.verdictWord:SetTextColor(pr, pg, pb, pa)
        else
          -- The unmarked kinds no longer share one tan pill (Jeremy,
          -- Dec 5, 2026): Blocked wears its specced grey, Not an upgrade
          -- its own muted red-brown, and Can't judge keeps the cardLine
          -- tan it already had. The word stays the paper text on all
          -- three — readable on each, as it was on the tan.
          local dr, dg, db = ledgerColor("cardLine", C.border)
          if r.verdict == "BLOCKED" then
            dr, dg, db = ledgerColor("ledgerBlocked", C.border)
          elseif r.verdict == "NOT_UPGRADE" or r.verdict == tradeOffWord() then
            dr, dg, db = ledgerColor("ledgerRefused", C.border)
          end
          row.pillCapL:SetVertexColor(dr, dg, db, 1)
          row.pillCapR:SetVertexColor(dr, dg, db, 1)
          row.pillMid:SetVertexColor(dr, dg, db, 1)
          local tr, tg, tb, ta = ledgerColor("ledgerText", C.text)
          row.verdictWord:SetTextColor(tr, tg, tb, ta)
        end

        -- The icon: the toast's own guarded read. The item id comes from the
        -- row's recorded id when it carries one, else from the row's own LINK
        -- (a live hyperlink carries item:<id> — the same parse the advisor's
        -- itemIDOf makes; the first Phase 2 build read only the field, and
        -- rows whose record carried none showed no icon in the live client).
        -- A miss leaves the well empty and the layout unmoved.
        -- The icon, by whichever read this client answers (Phase 2 fix,
        -- Nov 30): the advisor's id (the record's field, else parsed from
        -- the row's own link) through C_Item, the same id through the
        -- legacy global, then the item's own bag slot through the
        -- container APIs. v0.3.19-beta and v0.3.20-beta both shipped wells
        -- that stayed empty in game — the first build read only the field,
        -- the second only C_Item — so the row now tries each read in turn.
        -- A full miss leaves the well empty and the layout unmoved.
        -- An answer counts in either shape the client hands back
        -- (outside audit MP-3): a texture path (a non-empty string)
        -- or a fileID (a number > 0) — SetTexture takes both, and on
        -- this fork the first read answers numerically for most
        -- items, so string-only checks left those wells empty.
        local function iconAnswer(t)
          return (type(t) == "string" and t ~= "")
            or (type(t) == "number" and t > 0)
        end
        local iconTex = nil
        local itemID = (type(r.id) == "number") and r.id
          or tonumber((type(r.link) == "string") and r.link:match("item:(%d+)") or "")
        if type(itemID) == "number" then
          if C_Item and type(C_Item.GetItemIconByID) == "function" then
            local ok, t = pcall(C_Item.GetItemIconByID, itemID)
            if ok and iconAnswer(t) then iconTex = t end
          end
          if iconTex == nil and type(GetItemIcon) == "function" then
            local ok, t = pcall(GetItemIcon, itemID)
            if ok and iconAnswer(t) then iconTex = t end
          end
        end
        if iconTex == nil and type(r.bag) == "number" and type(r.slot) == "number" then
          if C_Container and type(C_Container.GetContainerItemInfo) == "function" then
            local ok, info = pcall(C_Container.GetContainerItemInfo, r.bag, r.slot)
            if ok and type(info) == "table" and type(info.iconFileID) == "number" then
              iconTex = info.iconFileID
            end
          end
          if iconTex == nil and type(GetContainerItemInfo) == "function" then
            local ok, t = pcall(GetContainerItemInfo, r.bag, r.slot)
            if ok and iconAnswer(t) then iconTex = t end
          end
        end
        if iconTex ~= nil then
          row.icon:SetTexture(iconTex)
          row.icon:Show()
        else
          row.icon:Hide()
        end

        row:SetHeight(rowHeight(row))
      else
        row.__link = nil
        bindEquip(row, nil)
        bindWhy(row, nil)
      end
    end

    local heights = {}
    for i = 1, #state.rendered do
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
    -- The rows end where the page ends: the parent is exactly as tall as what it
    -- holds, so a grown row can never be pushed outside the panel.
    host.rowParent:SetHeight(math.max(y, 1))
    state.shown = count
    -- The character chip's count reads this tab's rows (Phase 4): refresh
    -- it at the end of every layout, so a re-judge lands on the chip too.
    if type(SF.RefreshChip) == "function" then pcall(SF.RefreshChip) end
  end
  state.layout()
end

local function render(host)
  if state.host ~= host then
    build(host)
  end

  repopulate(host)

  host.toggle:SetLabel(filterLabel(state.filter))

  local total = #state.rows
  local admitted = #state.rendered
  local page = state.shown or 0
  -- The section head reads in the ledger's own text colour. It is deliberately
  -- NOT SF.Accent(): that wraps the word in the body's cyan, and the ledger is
  -- one dark language in which only the verdict carries a colour.
  host.title:SetText("Upgrades")
  if total == 0 then
    host.count:SetText("0 judged · 0 worth taking")
    host.empty:Show()
    host.viewport:Hide()
    host.colSlot:Hide()
  else
    host.empty:Hide()
    host.viewport:Show()
    -- The section head's second half, in the ledger's own words: how many rows
    -- the advisor judged and how many are worth taking. Both are COUNTED from
    -- the list on this render — never carried over from the last one.
    local worth = 0
    for _, r in ipairs(state.rows) do
      if r.verdict == "UPGRADE" then worth = worth + 1 end
    end
    local more = ""
    if admitted > page and page > 0 then
      more = " · rows " .. tostring(state.offset + 1) .. "-"
        .. tostring(math.min(state.offset + page, admitted))
    end
    host.count:SetText(tostring(total) .. " judged · " .. tostring(worth)
      .. " worth taking" .. more)
    -- StatForge #129: the SLOT header only over rows actually drawn. In
    -- Upgrades-only mode a list with no marked row draws nothing, and a header
    -- there would label an empty column.
    if (state.shown or 0) > 0 then host.colSlot:Show() else host.colSlot:Hide() end
  end

  -- The spirit note, decided on THIS render's rows: shown when any judged
  -- pair carries the unmeasured-spirit decline, and the column labels move
  -- down to make its room (the viewport hangs off the labels, so it
  -- follows). Hidden, the list keeps its exact pre-note layout. An advisor
  -- that predates the helpers leaves the note hidden, as before.
  local noteText = nil
  local ui = ChestAdvisor and ChestAdvisor.tooltipUI
  if type(ui) == "table" and type(ui.spiritUnmeasured) == "function"
    and type(ui.spiritNoteText) == "function" then
    for _, r in ipairs(state.rows) do
      if ui.spiritUnmeasured(r) then noteText = ui.spiritNoteText() break end
    end
  end
  if noteText ~= nil then
    host.spiritNote:SetText(noteText)
    host.spiritNote:Show()
  else
    host.spiritNote:Hide()
  end
  -- S4: the weights bracket line, when the advisor publishes one. A
  -- pre-S4 advisor (no weightsLine) leaves the header byte-identical.
  local weightsText = nil
  if ChestAdvisor and type(ChestAdvisor.weightsLine) == "function" then
    local okW, s = pcall(ChestAdvisor.weightsLine)
    if okW and type(s) == "string" and s ~= "" then weightsText = s end
  end
  local weightsShown = weightsText ~= nil
  if weightsShown then
    host.weights:SetText(weightsText)
    host.weights:Show()
  else
    host.weights:Hide()
  end
  host.spiritNote:ClearAllPoints()
  host.spiritNote:SetPoint("TOPLEFT", host, "TOPLEFT", BODY_PAD,
    -(BODY_PAD + 22 + (weightsShown and NOTE_H or 0)))
  local labelTop = BODY_PAD + 34 + (weightsShown and NOTE_H or 0)
    + (noteText ~= nil and NOTE_H or 0)
  host.columns:ClearAllPoints()
  host.columns:SetPoint("TOPLEFT", host, "TOPLEFT", BODY_PAD, -labelTop)
  host.columns:SetPoint("TOPRIGHT", host, "TOPRIGHT", -BODY_PAD, -labelTop)
  if type(SF.BestSetMount) == "table" and type(SF.BestSetMount.render) == "function" then
    pcall(SF.BestSetMount.render, host)
  end
end

local function release()
  -- Nothing session-scoped is held: the host and the row pool outlive a hide, and
  -- the tooltip is the client's own. The rows keep no state that must be dropped.
  if type(SF.BestSetMount) == "table" and type(SF.BestSetMount.release) == "function" then
    pcall(SF.BestSetMount.release)
  end
end

SF.RegisterTab("upgrades", render, release)
