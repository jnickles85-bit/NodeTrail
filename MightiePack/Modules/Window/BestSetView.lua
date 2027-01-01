-- MightiePack / Window / BestSetView — Best-in-Bags overlay mounted inside Touchstone UpgradesTab.
--
-- Attaches to `pkg.Window.BestSetView` and registers `StatForge.BestSetMount` so
-- the vendored UpgradesTab only carries a tiny mount hook and exported equip seam.

local _, pkg = ...
pkg = pkg or rawget(_G, "MightiePack") or {}
pkg.Window = pkg.Window or {}

local BSV = {}
pkg.Window.BestSetView = BSV

local SF = rawget(_G, "StatForge")
if type(SF) ~= "table" then
  SF = {}
  _G.StatForge = SF
end
SF.BestSetMount = BSV

local ENCHANT_NOTE_DEFAULT =
  "New enchants/gems not counted (enchants already on your worn gear stay counted against bag pieces — the gain shown is a floor)."
local COMBAT_REASON = "Disabled in combat"
local STALE_DEFAULT = "Gear changed — this proposal is stale. Click Re-run."
local SEARCH_LABEL = "Find best set"
local BUSY_LABEL = "Searching..."

local BODY_PAD = 20
local ROW_H = 56
local ROW_GAP = 6
local ICON_SIZE = 32
-- The panel has no scroll container, and rows step ROW_H + ROW_GAP (62 px):
-- at the default 960x640 window the 8th row's notes fall past the panel's
-- bottom edge (audit R-10). Six rows is what fits above the gain/ignored/
-- enchant lines; a longer proposal states the remainder in a tail line
-- instead of drawing rows nobody can see.
local MAX_SWAP_ROWS = 6

local state = {
  host = nil,
  open = false,
  stale = false,
  staleText = nil,
  busy = false,
  result = nil,
  summaryText = nil,
  ignoredText = nil,
  enchantNote = nil,
  weaponNote = nil,
  confidenceText = nil,
  renderedRows = {},
}

--- r, g, b, a for one of the pack's published tokens (Theme.lua), read through
--- the global the theme publishes. There is NO local palette here any more:
--- this file carried a six-colour copy of T.fallback that could only drift
--- (audit R-09), and the theme's own contract already answers white for a name
--- it does not know — a nil in SetTextColor raises in the client, so the
--- fallback has to be a colour, never nil.
local function tokenColor(token)
  local theme = rawget(_G, "MightiePackTheme")
  if type(theme) == "table" and type(theme.R) == "function" then
    local ok, r, g, b, a = pcall(theme.R, token)
    if ok and type(r) == "number" then return r, g, b, a or 1 end
  end
  return 1, 1, 1, 1
end

--- A frame through the pack's kit when the theme is loaded, the client's own
--- CreateFrame otherwise. Same four arguments in the same order, so both
--- call sites below keep their exact anchors; the kit's only difference is
--- that it guards a client without BackdropTemplate (audit R-09).
local function newFrame(kind, name, parent, template)
  local theme = rawget(_G, "MightiePackTheme")
  if type(theme) == "table" and type(theme.NewFrame) == "function" then
    local ok, f = pcall(theme.NewFrame, kind, name, parent, template)
    if ok and type(f) == "table" then return f end
  end
  return CreateFrame(kind, name, parent, template)
end

local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn1 = rawget(_G, "InCombatLockdown")
  if type(fn1) == "function" then
    local ok, v = pcall(fn1)
    if not ok or v then return true end
  end
  local fn2 = rawget(_G, "UnitAffectingCombat")
  if type(fn2) == "function" then
    local ok, v = pcall(fn2, "player")
    if not ok or v then return true end
  end
  return false
end

-- Enabled buttons take the accent (gold) label so the control reads as a
-- button against the dark panel; disabled buttons dim. (Owner report,
-- Dec 19, 2026: the buttons were hard to see — flat plate, pale label.)
local function setButtonEnabled(btn, enabled)
  if type(btn) ~= "table" then return end
  -- Transition-only: a redundant Disable() is not harmless on this client.
  -- Disabling a button the cursor rests on fires its OnLeave, whose handler
  -- repaints the panel and disables again — the Dec 24, 2026 Find-best-set
  -- C stack overflow. When the button already sits in the wanted state,
  -- skip the native call (the label repaint below still runs).
  if enabled then
    if type(btn.Enable) == "function"
      and (type(btn.IsEnabled) ~= "function" or not btn:IsEnabled()) then
      btn:Enable()
    end
  else
    if type(btn.Disable) == "function"
      and (type(btn.IsEnabled) ~= "function" or btn:IsEnabled()) then
      btn:Disable()
    end
  end
  if type(btn.label) == "table" then
    if enabled and type(SF.UI_SetAccent) == "function" then
      SF.UI_SetAccent(btn.label)
    elseif enabled then
      local ar, ag, ab, aa = tokenColor("accent")
      btn.label:SetTextColor(ar, ag, ab, aa)
    else
      local r, g, b, a = tokenColor("ledgerDim")
      btn.label:SetTextColor(r, g, b, a)
    end
  end
end

local function equipRecordForSwap(swap)
  if type(swap) ~= "table" then return nil end
  return {
    verdict = "UPGRADE",
    link = swap.link,
    bag = swap.bag,
    slot = swap.slot,
    equipSlot = swap.equipSlot,
  }
end

local function iconForSwap(swap)
  if type(swap) ~= "table" then return nil end
  local function validIcon(t)
    return (type(t) == "string" and t ~= "") or (type(t) == "number" and t > 0)
  end
  if validIcon(swap.icon) then return swap.icon end
  local itemID = (type(swap.id) == "number") and swap.id
    or tonumber((type(swap.link) == "string") and swap.link:match("item:(%d+)") or "")
  if type(itemID) == "number" then
    local ci = rawget(_G, "C_Item")
    if type(ci) == "table" and type(ci.GetItemIconByID) == "function" then
      local ok, t = pcall(ci.GetItemIconByID, itemID)
      if ok and validIcon(t) then return t end
    end
    local gi = rawget(_G, "GetItemIcon")
    if type(gi) == "function" then
      local ok, t = pcall(gi, itemID)
      if ok and validIcon(t) then return t end
    end
  end
  if type(swap.bag) == "number" and type(swap.slot) == "number" then
    local cc = rawget(_G, "C_Container")
    if type(cc) == "table" and type(cc.GetContainerItemInfo) == "function" then
      local ok, info = pcall(cc.GetContainerItemInfo, swap.bag, swap.slot)
      if ok and type(info) == "table" and validIcon(info.iconFileID) then
        return info.iconFileID
      end
    end
    local gci = rawget(_G, "GetContainerItemInfo")
    if type(gci) == "function" then
      local ok, t = pcall(gci, swap.bag, swap.slot)
      if ok and validIcon(t) then return t end
    end
  end
  return nil
end

local function paintCombatWidgets(host)
  local combat = inCombat()
  -- R-29: a running search holds both buttons disabled and says so on the
  -- primary one, so the click's own paint lands before the heavy work starts.
  local idle = (not combat) and (not state.busy)
  if type(host.bestSetBtn) == "table" then
    setButtonEnabled(host.bestSetBtn, idle)
    if type(host.bestSetBtn.label) == "table"
      and type(host.bestSetBtn.label.SetText) == "function" then
      host.bestSetBtn.label:SetText(state.busy and BUSY_LABEL or SEARCH_LABEL)
    end
  end
  if type(host.bestSetCombatNote) == "table" then
    if combat then
      host.bestSetCombatNote:SetText(COMBAT_REASON)
      host.bestSetCombatNote:Show()
    else
      host.bestSetCombatNote:SetText("")
      host.bestSetCombatNote:Hide()
    end
  end
  local panel = host.bestSetPanel
  if type(panel) == "table" and type(panel.rerunBtn) == "table" then
    setButtonEnabled(panel.rerunBtn, idle)
  end
end

-- Painting re-enters: disabling the search button under the cursor fires
-- its OnLeave on this client, and the leave handler calls straight back
-- here. The nested pass has nothing new to apply — the outer pass already
-- holds the current combat/busy state — so it returns at once. Without
-- the guard, Find best set recursed to a C stack overflow (Dec 24, 2026).
-- The paint runs under pcall so the guard itself can never latch: the
-- body makes unprotected native calls, and a throw with the flag held
-- would leave the panel unpaintable for the rest of the session (Ruth,
-- PR #405 review). A failed paint is skipped, not fatal — the next
-- repaint applies the then-current state, and a search whose busy paint
-- failed still runs and clears its own flag.
local paintingWidgets = false
local function updateCombatWidgets(host)
  if type(host) ~= "table" then return end
  if paintingWidgets then return end
  paintingWidgets = true
  pcall(paintCombatWidgets, host)
  paintingWidgets = false
end

local function panelWidth(host)
  if type(host) == "table" and type(host.GetWidth) == "function" then
    local w = host:GetWidth() or 0
    if w > BODY_PAD * 2 then return w - BODY_PAD * 2 end
  end
  return 760
end

local function buildSwapRow(panel, index)
  local row = newFrame("Frame", "TouchstoneBestSetRow" .. index, panel, "BackdropTemplate")
  row:SetHeight(ROW_H)

  local theme = rawget(_G, "MightiePackTheme")
  if type(theme) == "table" and type(theme.FillBackdrop) == "function" then
    pcall(theme.FillBackdrop, row, "cardBg")
  elseif type(row.SetBackdropColor) == "function" then
    local br, bg, bb, ba = tokenColor("cardBg")
    row:SetBackdropColor(br, bg, bb, ba)
  end

  local icon = row:CreateTexture(nil, "ARTWORK")
  icon:SetSize(ICON_SIZE, ICON_SIZE)
  icon:SetPoint("LEFT", row, "LEFT", 10, 0)
  icon:Hide()
  row.icon = icon

  local slotLabel = SF.UI_CreateLabel(row, "", "GameFontNormalSmall")
  slotLabel:SetPoint("TOPLEFT", row, "TOPLEFT", 10 + ICON_SIZE + 10, -8)
  slotLabel:SetWidth(90)
  slotLabel:SetJustifyH("LEFT")
  local dr, dg, db, da = tokenColor("ledgerDim")
  slotLabel:SetTextColor(dr, dg, db, da)
  row.slotLabel = slotLabel

  local itemName = SF.UI_CreateLabel(row, "", "GameFontNormal")
  itemName:SetPoint("TOPLEFT", slotLabel, "TOPRIGHT", 8, 2)
  itemName:SetJustifyH("LEFT")
  local tr, tg, tb, ta = tokenColor("ledgerText")
  itemName:SetTextColor(tr, tg, tb, ta)
  row.itemName = itemName

  local vsLabel = SF.UI_CreateLabel(row, "", "GameFontNormalSmall")
  vsLabel:SetPoint("TOPLEFT", itemName, "BOTTOMLEFT", 0, -4)
  vsLabel:SetJustifyH("LEFT")
  local mr, mg, mb, ma = tokenColor("ledgerMuted")
  vsLabel:SetTextColor(mr, mg, mb, ma)
  row.vsLabel = vsLabel

  local equip = SF.UI_CreateButton(row, "Equip", 72, 22)
  if type(equip.SetPrimary) == "function" then equip:SetPrimary(true) end
  equip:SetPoint("TOPRIGHT", row, "TOPRIGHT", -10, -8)
  row.equip = equip

  local equipNote = SF.UI_CreateLabel(row, "", "GameFontNormalSmall")
  equipNote:SetPoint("TOPRIGHT", equip, "BOTTOMRIGHT", 0, -2)
  equipNote:SetWidth(140)
  equipNote:SetJustifyH("RIGHT")
  equipNote:SetTextColor(dr, dg, db, da)
  equipNote:Hide()
  row.equipNote = equipNote

  equip:SetScript("OnClick", function(self)
    if inCombat() or state.stale then return end
    local swap = self.__swap
    if type(swap) ~= "table" then return end
    if type(SF.UpgradesTabEquipRow) ~= "function" then return end
    local okCall, equipped = pcall(SF.UpgradesTabEquipRow, equipRecordForSwap(swap))
    if okCall and equipped == true then
      BSV.MarkStale("Equipped " .. (swap.name or "item") .. " — proposal is stale. Click Re-run.")
    end
  end)

  local function showTip(self)
    local link = self.__link
    local gt = rawget(_G, "GameTooltip")
    if type(link) == "string" and type(gt) == "table" then
      gt:SetOwner(self, "ANCHOR_RIGHT")
      gt:SetHyperlink(link)
      gt:Show()
    end
  end
  local function hideTip()
    local gt = rawget(_G, "GameTooltip")
    if type(gt) == "table" then gt:Hide() end
  end
  row:SetScript("OnEnter", showTip)
  row:SetScript("OnLeave", hideTip)
  equip:SetScript("OnEnter", function() showTip(row) end)
  equip:SetScript("OnLeave", hideTip)

  row:Hide()
  return row
end

local function bindSwapRow(row, swap)
  row.__swap = swap
  row.__link = swap.link
  row.equip.__swap = swap

  local slotText = (type(swap.slotWord) == "string" and swap.slotWord ~= "")
    and swap.slotWord
    or ("slot " .. tostring(swap.equipSlot or "?"))
  row.slotLabel:SetText(slotText)
  row.itemName:SetText(swap.name or swap.link or "Unknown item")
  local vsText = "vs " .. (swap.wornName or "Empty")
  row.vsLabel:SetText(vsText)

  local tex = iconForSwap(swap)
  if tex ~= nil then
    row.icon:SetTexture(tex)
    row.icon:Show()
  else
    row.icon:Hide()
  end

  local disabledReason = nil
  if state.stale then
    disabledReason = "Proposal stale"
  elseif inCombat() then
    disabledReason = "In combat"
  elseif type(SF.UpgradesTabEquipBlockReason) == "function" then
    local _, note = SF.UpgradesTabEquipBlockReason(equipRecordForSwap(swap))
    disabledReason = note
  end

  local enabled = (disabledReason == nil)
  setButtonEnabled(row.equip, enabled)
  if disabledReason ~= nil then
    row.equipNote:SetText(disabledReason)
    row.equipNote:Show()
  else
    row.equipNote:SetText("")
    row.equipNote:Hide()
  end

  return {
    equipSlot = swap.equipSlot,
    slotWord = slotText,
    name = row.itemName:GetText(),
    vsText = vsText,
    equipEnabled = enabled,
    equipNote = disabledReason,
  }
end

-- Hide the confidence footer, dismissing its hover tooltip first — but
-- only when the tooltip is actually owned by the footer frame, so a
-- re-render never kills an unrelated tooltip the player is reading.
local function hideConfidenceFrame(panel)
  if type(panel) ~= "table" or type(panel.confidenceFrame) ~= "table" then return end
  local gt = rawget(_G, "GameTooltip")
  if type(gt) == "table" and type(gt.Hide) == "function" and type(gt.IsOwned) == "function" then
    local ok, owned = pcall(gt.IsOwned, gt, panel.confidenceFrame)
    if ok and owned then pcall(gt.Hide, gt) end
  end
  if type(panel.confidenceLabel) == "table" then panel.confidenceLabel:SetText("") end
  panel.confidenceFrame.__evidence = nil
  panel.confidenceFrame:Hide()
end

-- Height a summary note occupies at width w once wrapped. Falls back to a
-- single line (14) when the label cannot be measured.
local function measureNote(label, text, w)
  if type(label) ~= "table" then return 14 end
  if type(label.SetWidth) == "function" then label:SetWidth(w) end
  if type(label.SetText) == "function" then label:SetText(text) end
  if type(label.GetHeight) == "function" then
    local ok, h = pcall(label.GetHeight, label)
    if ok and type(h) == "number" and h > 0 then return h end
  end
  return 14
end

local function renderPanel(host)
  if type(host) ~= "table" then return end
  local panel = host.bestSetPanel
  if type(panel) ~= "table" then return end

  updateCombatWidgets(host)

  if not state.open then
    panel:Hide()
    return
  end

  if type(host.columns) == "table" then host.columns:Hide() end
  if type(host.viewport) == "table" then host.viewport:Hide() end
  if type(host.empty) == "table" then host.empty:Hide() end
  panel:Show()

  local w = panelWidth(host)
  local y = -32

  if state.stale then
    local bannerText = state.staleText or STALE_DEFAULT
    panel.staleBanner:SetText(bannerText)
    panel.staleBanner:Show()
    if type(panel.rerunBtn.SetPrimary) == "function" then
      panel.rerunBtn:SetPrimary(true)
    end
    y = y - 22
  else
    panel.staleBanner:SetText("")
    panel.staleBanner:Hide()
    if type(panel.rerunBtn.SetPrimary) == "function" then
      panel.rerunBtn:SetPrimary(false)
    end
  end

  state.renderedRows = {}
  local res = state.result
  local status = type(res) == "table" and res.status or nil

  if status == "proposal" then
    panel.message:SetText("")
    panel.message:Hide()

    local swaps = (type(res.swaps) == "table") and res.swaps or {}
    -- The summary notes under the rows wrap to the panel width, so their
    -- height varies; measure the block first and let the ROW count flex
    -- so rows + "+N more" + notes + the confidence footer always stay
    -- inside the panel instead of painting past its bottom edge.
    local mGainTxt = (type(res.gainText) == "string" and res.gainText ~= "") and res.gainText or ""
    local mIgnTxt = (type(res.ignoredText) == "string" and res.ignoredText ~= "") and res.ignoredText or nil
    local mWeapTxt = (type(res.weaponNote) == "string" and res.weaponNote ~= "") and res.weaponNote or nil
    local mEnchTxt = (type(res.enchantNote) == "string" and res.enchantNote ~= "")
      and res.enchantNote or ENCHANT_NOTE_DEFAULT
    local mConfTxt = (type(res.confidenceText) == "string" and res.confidenceText ~= "")
      and res.confidenceText or nil
    local mGainH = (mGainTxt ~= "") and measureNote(panel.gainLabel, mGainTxt, w) or 0
    local mIgnH = (mIgnTxt ~= nil) and measureNote(panel.ignoredLabel, mIgnTxt, w) or 0
    local mWeapH = (mWeapTxt ~= nil) and measureNote(panel.weaponNoteLabel, mWeapTxt, w) or 0
    local mEnchH = measureNote(panel.enchantLabel, mEnchTxt, w)
    local blockTopGap = 2
    local blockH = blockTopGap + mGainH + mIgnH + mWeapH + mEnchH + ((mConfTxt ~= nil) and 16 or 0)
    -- R-10: cap what the panel draws; the rest is stated, not dropped.
    local shown = math.min(#swaps, MAX_SWAP_ROWS)
    local panelH = nil
    if type(panel.GetHeight) == "function" then
      local okH, ph = pcall(panel.GetHeight, panel)
      if okH and type(ph) == "number" and ph > 0 then panelH = ph end
    end
    if panelH ~= nil then
      local headerH = -y
      local function fitRows(moreH)
        local avail = panelH - headerH - moreH - blockH - 6
        return math.max(0, math.floor(avail / (ROW_H + ROW_GAP)))
      end
      local fit = fitRows((#swaps > shown) and 18 or 0)
      if fit < shown then
        shown = fit
        if #swaps > shown then
          local fit2 = fitRows(18)
          if fit2 < shown then shown = fit2 end
        end
      end
    end
    for i = 1, shown do
      local swap = swaps[i]
      if not panel.rows[i] then
        panel.rows[i] = buildSwapRow(panel, i)
      end
      local row = panel.rows[i]
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, y)
      row:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, y)
      local textW = math.max(140, w - (10 + ICON_SIZE + 10 + 90 + 8 + 160))
      row.itemName:SetWidth(textW)
      row.vsLabel:SetWidth(textW)
      state.renderedRows[i] = bindSwapRow(row, swap)
      row:Show()
      y = y - ROW_H - ROW_GAP
    end
    for i = shown + 1, #panel.rows do
      panel.rows[i]:Hide()
    end

    local hiddenCount = #swaps - shown
    if hiddenCount > 0 then
      panel.moreLabel:ClearAllPoints()
      panel.moreLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, y)
      panel.moreLabel:SetWidth(w)
      panel.moreLabel:SetText(("+%d more upgrades"):format(hiddenCount))
      panel.moreLabel:Show()
      y = y - 18
    else
      panel.moreLabel:SetText("")
      panel.moreLabel:Hide()
    end

    y = y - blockTopGap
    local gainText = (type(res.gainText) == "string" and res.gainText ~= "") and res.gainText or ""
    state.summaryText = gainText
    panel.gainLabel:ClearAllPoints()
    panel.gainLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, y)
    panel.gainLabel:SetWidth(w)
    panel.gainLabel:SetText(gainText)
    if gainText ~= "" then
      panel.gainLabel:Show()
      y = y - mGainH
    else
      panel.gainLabel:Hide()
    end

    local ignoredText = (type(res.ignoredText) == "string" and res.ignoredText ~= "") and res.ignoredText or nil
    state.ignoredText = ignoredText
    if ignoredText ~= nil then
      panel.ignoredLabel:ClearAllPoints()
      panel.ignoredLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, y)
      panel.ignoredLabel:SetWidth(w)
      panel.ignoredLabel:SetText(ignoredText)
      panel.ignoredLabel:Show()
      y = y - mIgnH
    else
      panel.ignoredLabel:SetText("")
      panel.ignoredLabel:Hide()
    end

    local weaponNote = (type(res.weaponNote) == "string" and res.weaponNote ~= "") and res.weaponNote or nil
    state.weaponNote = weaponNote
    if weaponNote ~= nil then
      panel.weaponNoteLabel:ClearAllPoints()
      panel.weaponNoteLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, y)
      panel.weaponNoteLabel:SetWidth(w)
      panel.weaponNoteLabel:SetText(weaponNote)
      panel.weaponNoteLabel:Show()
      y = y - mWeapH
    else
      panel.weaponNoteLabel:SetText("")
      panel.weaponNoteLabel:Hide()
    end

    local enchantNote = (type(res.enchantNote) == "string" and res.enchantNote ~= "")
      and res.enchantNote or ENCHANT_NOTE_DEFAULT
    state.enchantNote = enchantNote
    panel.enchantLabel:ClearAllPoints()
    panel.enchantLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, y)
    panel.enchantLabel:SetWidth(w)
    panel.enchantLabel:SetText(enchantNote)
    panel.enchantLabel:Show()
    y = y - mEnchH

    local confText = (type(res.confidenceText) == "string" and res.confidenceText ~= "")
      and res.confidenceText or nil
    state.confidenceText = confText
    if type(panel.confidenceFrame) == "table" then
      if confText ~= nil then
        local ev = type(res.evidence) == "table" and res.evidence or nil
        local tok = (ev and ev.tier == "high" and "ledgerUpgrade")
          or (ev and ev.tier == "low" and "danger")
          or "ledgerMuted"
        local cr, cg, cb, ca = tokenColor(tok)
        panel.confidenceLabel:SetTextColor(cr, cg, cb, ca)
        panel.confidenceFrame:ClearAllPoints()
        panel.confidenceFrame:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, y)
        panel.confidenceFrame:SetSize(w, 16)
        panel.confidenceLabel:SetWidth(w)
        panel.confidenceLabel:SetText(confText)
        panel.confidenceFrame.__evidence = ev
        panel.confidenceFrame:Show()
      else
        hideConfidenceFrame(panel)
      end
    end
  else
    for _, row in ipairs(panel.rows) do
      row:Hide()
    end
    panel.moreLabel:SetText("")
    panel.moreLabel:Hide()
    panel.gainLabel:SetText("")
    panel.gainLabel:Hide()
    panel.ignoredLabel:SetText("")
    panel.ignoredLabel:Hide()
    panel.weaponNoteLabel:SetText("")
    panel.weaponNoteLabel:Hide()
    panel.enchantLabel:SetText("")
    panel.enchantLabel:Hide()
    hideConfidenceFrame(panel)
    state.ignoredText = nil
    state.enchantNote = nil
    state.confidenceText = nil
    state.weaponNote = (type(res) == "table" and type(res.weaponNote) == "string" and res.weaponNote ~= "") and res.weaponNote or nil

    local msg
    if status == "about_even" then
      msg = "About even — keep what you're wearing."
      if type(res.reason) == "string" and res.reason ~= "" and not res.reason:find("About even", 1, true) then
        msg = msg .. " " .. res.reason
      end
    elseif status == "nothing_searchable" then
      msg = (type(res.reason) == "string" and res.reason ~= "")
        and res.reason or "Nothing searchable in your bags."
    else
      msg = (type(res) == "table" and type(res.reason) == "string" and res.reason ~= "")
        and res.reason or "Best-set search is unavailable."
    end
    state.summaryText = msg
    panel.message:ClearAllPoints()
    panel.message:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, y)
    panel.message:SetWidth(w)
    panel.message:SetText(msg)
    panel.message:Show()
  end
end

local function resolveSearchFn()
  if type(BSV._searchFn) == "function" then
    return BSV._searchFn
  end
  local models = pkg and pkg.Models
  local bs = type(models) == "table" and models.BestSet or nil
  if type(bs) == "table" and type(bs.SearchLive) == "function" then
    return bs.SearchLive
  end
  return nil
end

--- The search itself, run once the click's frame has painted.
local function runSearchNow(opts)
  local fn = resolveSearchFn()
  if type(fn) ~= "function" then
    state.result = { status = "blocked", reason = "Best-set engine is not loaded." }
  else
    local ok, res = pcall(fn, opts or {})
    if ok and type(res) == "table" then
      state.result = res
    else
      if not ok and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("Best in Bags search", res)
      end
      state.result = { status = "blocked", reason = "Best-set search failed." }
    end
  end
  state.busy = false
  state.stale = false
  state.staleText = nil
  state.open = true
  if state.host then
    -- The button's label and enable state come back through the one painter,
    -- so it never disagrees with the combat guard beside it.
    updateCombatWidgets(state.host)
    renderPanel(state.host)
  end
  return true
end

--- One search at a time, and never on the click's own stack (audit R-29): a
--- bag-wide counterfactual search is heavy enough that running it inside
--- OnClick froze the button before it could paint its own busy state, and a
--- second click queued a second run behind the first. The busy flag makes the
--- overlap a no-op; C_Timer.After(0, ...) gives the client the frame it needs
--- to paint the disabled label. Combat refusal is unchanged and still first.
function BSV.RunSearch(opts)
  if inCombat() then
    if state.host then updateCombatWidgets(state.host) end
    return false, "combat"
  end
  if state.busy then return false, "busy" end
  state.busy = true
  if state.host then updateCombatWidgets(state.host) end
  local timer = rawget(_G, "C_Timer")
  if type(timer) == "table" and type(timer.After) == "function" then
    local ok = pcall(timer.After, 0, function() runSearchNow(opts) end)
    if ok then return true end
  end
  -- No usable timer: run now rather than leave the flag latched and the
  -- button disabled for the rest of the session.
  return runSearchNow(opts)
end

function BSV.Close()
  state.open = false
  local host = state.host
  if type(host) == "table" and type(host.bestSetPanel) == "table" then
    hideConfidenceFrame(host.bestSetPanel)
    host.bestSetPanel:Hide()
  end
  if type(SF.RefreshActiveTab) == "function" then
    pcall(SF.RefreshActiveTab)
  end
  if type(host) == "table" and type(host.columns) == "table" and not host.columns:IsShown() then
    host.columns:Show()
    local tabSt = type(SF.UpgradesTabState) == "function" and SF.UpgradesTabState() or nil
    if type(tabSt) == "table" and (tabSt.total or 0) == 0 then
      if type(host.empty) == "table" then host.empty:Show() end
    else
      if type(host.viewport) == "table" then host.viewport:Show() end
    end
  end
end

function BSV.MarkStale(reasonText)
  if type(state.result) ~= "table" or state.result.status ~= "proposal" then
    return false
  end
  state.stale = true
  state.staleText = (type(reasonText) == "string" and reasonText ~= "") and reasonText or STALE_DEFAULT
  if state.open and state.host then
    renderPanel(state.host)
  end
  return true
end

function BSV.OnEquipmentChanged()
  return BSV.MarkStale(STALE_DEFAULT)
end

function BSV.OnCombatChanged()
  if state.host then
    if state.open then
      renderPanel(state.host)
    else
      updateCombatWidgets(state.host)
    end
  end
end

function BSV.build(host)
  if type(host) ~= "table" or type(host.bestSetPanel) == "table" then return end
  state.host = host

  local btn = SF.UI_CreateButton(host, SEARCH_LABEL, 116, 24)
  if type(host.toggle) == "table" then
    btn:SetPoint("RIGHT", host.toggle, "LEFT", -8, 0)
  else
    btn:SetPoint("TOPRIGHT", -BODY_PAD - 168, -(BODY_PAD - 8))
  end
  btn:SetScript("OnClick", function()
    BSV.RunSearch()
  end)
  btn:SetScript("OnEnter", function(self)
    if inCombat() then
      local gt = rawget(_G, "GameTooltip")
      if type(gt) == "table" then
        local dr, dg, db = tokenColor("danger")
        gt:SetOwner(self, "ANCHOR_BOTTOM")
        gt:AddLine(COMBAT_REASON, dr, dg, db)
        gt:Show()
      end
    end
  end)
  btn:SetScript("OnLeave", function()
    local gt = rawget(_G, "GameTooltip")
    if type(gt) == "table" then gt:Hide() end
    updateCombatWidgets(state.host)
  end)
  if type(btn.SetPrimary) == "function" then btn:SetPrimary(true) end
  host.bestSetBtn = btn

  local combatNote = SF.UI_CreateLabel(host, "", "GameFontNormal")
  combatNote:SetPoint("RIGHT", btn, "LEFT", -8, 0)
  combatNote:SetJustifyH("RIGHT")
  local dr, dg, db, da = tokenColor("danger")
  combatNote:SetTextColor(dr, dg, db, da)
  combatNote:Hide()
  host.bestSetCombatNote = combatNote

  local panel = newFrame("Frame", "TouchstoneBestSetPanel", host, "BackdropTemplate")
  if type(host.columns) == "table" then
    panel:SetPoint("TOPLEFT", host.columns, "TOPLEFT", 0, 0)
  else
    panel:SetPoint("TOPLEFT", host, "TOPLEFT", BODY_PAD, -(BODY_PAD + 34))
  end
  panel:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -BODY_PAD, BODY_PAD)
  panel:Hide()

  local title = SF.UI_CreateLabel(panel, "Best set", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
  local tr, tg, tb, ta = tokenColor("ledgerText")
  title:SetTextColor(tr, tg, tb, ta)
  if type(SF.ApplyHeadingFont) == "function" then SF.ApplyHeadingFont(title) end
  panel.title = title

  local backBtn = SF.UI_CreateButton(panel, "Back to list", 104, 24)
  backBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
  backBtn:SetScript("OnClick", function()
    BSV.Close()
  end)
  if type(backBtn.SetPrimary) == "function" then backBtn:SetPrimary(true) end
  panel.backBtn = backBtn

  local rerunBtn = SF.UI_CreateButton(panel, "Re-run", 80, 24)
  rerunBtn:SetPoint("RIGHT", backBtn, "LEFT", -8, 0)
  rerunBtn:SetScript("OnClick", function()
    BSV.RunSearch()
  end)
  if type(rerunBtn.SetPrimary) == "function" then rerunBtn:SetPrimary(true) end
  panel.rerunBtn = rerunBtn

  local staleBanner = SF.UI_CreateLabel(panel, "", "GameFontNormalSmall")
  staleBanner:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -28)
  staleBanner:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, -28)
  staleBanner:SetJustifyH("LEFT")
  local wr, wg, wb, wa = tokenColor("warning")
  staleBanner:SetTextColor(wr, wg, wb, wa)
  staleBanner:Hide()
  panel.staleBanner = staleBanner

  local message = SF.UI_CreateLabel(panel, "", "GameFontHighlight")
  message:SetJustifyH("LEFT")
  local mr, mg, mb, ma = tokenColor("ledgerMuted")
  message:SetTextColor(mr, mg, mb, ma)
  message:Hide()
  panel.message = message

  local gainLabel = SF.UI_CreateLabel(panel, "", "GameFontNormalSmall")
  gainLabel:SetJustifyH("LEFT")
  gainLabel:SetTextColor(tr, tg, tb, ta)
  gainLabel:Hide()
  panel.gainLabel = gainLabel

  local ignoredLabel = SF.UI_CreateLabel(panel, "", "GameFontNormalSmall")
  ignoredLabel:SetJustifyH("LEFT")
  ignoredLabel:SetTextColor(mr, mg, mb, ma)
  ignoredLabel:Hide()
  panel.ignoredLabel = ignoredLabel

  local weaponNoteLabel = SF.UI_CreateLabel(panel, "", "GameFontNormalSmall")
  weaponNoteLabel:SetJustifyH("LEFT")
  weaponNoteLabel:SetTextColor(wr, wg, wb, wa)
  weaponNoteLabel:Hide()
  panel.weaponNoteLabel = weaponNoteLabel

  local enchantLabel = SF.UI_CreateLabel(panel, "", "GameFontNormalSmall")
  enchantLabel:SetJustifyH("LEFT")
  local lr, lg, lb, la = tokenColor("ledgerDim")
  enchantLabel:SetTextColor(lr, lg, lb, la)
  enchantLabel:Hide()
  panel.enchantLabel = enchantLabel

  local confidenceFrame = newFrame("Frame", nil, panel)
  if type(confidenceFrame.EnableMouse) == "function" then
    confidenceFrame:EnableMouse(true)
  end
  local confidenceLabel = SF.UI_CreateLabel(confidenceFrame, "", "GameFontNormalSmall")
  confidenceLabel:SetPoint("TOPLEFT", confidenceFrame, "TOPLEFT", 0, 0)
  confidenceLabel:SetJustifyH("LEFT")
  confidenceLabel:SetTextColor(mr, mg, mb, ma)
  if type(confidenceLabel.SetWordWrap) == "function" then
    confidenceLabel:SetWordWrap(false)
  end
  confidenceFrame:SetScript("OnEnter", function(self)
    local ev = self.__evidence
    local VE = type(pkg) == "table" and type(pkg.Models) == "table" and pkg.Models.VerdictEvidence or nil
    if type(ev) ~= "table" or type(VE) ~= "table" or type(VE.FormatBestSetHoverLines) ~= "function" then
      return
    end
    local gt = rawget(_G, "GameTooltip")
    if type(gt) ~= "table" then return end
    local lines = VE.FormatBestSetHoverLines(ev)
    if type(lines) ~= "table" or #lines == 0 then return end
    gt:SetOwner(self, "ANCHOR_TOP")
    local hr, hg, hb = tokenColor("ledgerText")
    local br, bg, bb = tokenColor("ledgerMuted")
    for i, line in ipairs(lines) do
      if i == 1 then
        gt:AddLine(line, hr, hg, hb)
      else
        gt:AddLine(line, br, bg, bb, true)
      end
    end
    gt:Show()
  end)
  confidenceFrame:SetScript("OnLeave", function()
    local gt = rawget(_G, "GameTooltip")
    if type(gt) == "table" then gt:Hide() end
  end)
  confidenceFrame:Hide()
  panel.confidenceFrame = confidenceFrame
  panel.confidenceLabel = confidenceLabel

  -- R-10: the tail line for a proposal longer than the panel can draw. Small
  -- and muted, the same voice as the ignored/enchant notes above it.
  local moreLabel = SF.UI_CreateLabel(panel, "", "GameFontNormalSmall")
  moreLabel:SetJustifyH("LEFT")
  moreLabel:SetTextColor(mr, mg, mb, ma)
  moreLabel:Hide()
  panel.moreLabel = moreLabel

  panel.rows = {}
  host.bestSetPanel = panel
  updateCombatWidgets(host)
end

function BSV.render(host)
  if type(host) ~= "table" then return end
  state.host = host
  if type(host.bestSetPanel) ~= "table" then
    BSV.build(host)
  end
  renderPanel(host)
end

function BSV.release()
  local gt = rawget(_G, "GameTooltip")
  if type(gt) == "table" and type(gt.Hide) == "function" then
    pcall(gt.Hide, gt)
  end
end

function BSV.State()
  local combat = inCombat()
  local status = type(state.result) == "table" and state.result.status or nil
  local swapsCount = (type(state.result) == "table" and type(state.result.swaps) == "table")
    and #state.result.swaps or 0
  local btnEnabled = not combat
  if type(state.host) == "table" and type(state.host.bestSetBtn) == "table"
    and type(state.host.bestSetBtn.IsEnabled) == "function" then
    btnEnabled = state.host.bestSetBtn:IsEnabled() and true or false
  end
  local rowsCopy = {}
  for i, r in ipairs(state.renderedRows) do
    rowsCopy[i] = {
      equipSlot = r.equipSlot,
      slotWord = r.slotWord,
      name = r.name,
      vsText = r.vsText,
      equipEnabled = r.equipEnabled,
      equipNote = r.equipNote,
    }
  end
  return {
    open = state.open == true,
    stale = state.stale == true,
    busy = state.busy == true,
    status = status,
    swapsCount = swapsCount,
    buttonEnabled = btnEnabled,
    combatReason = combat and COMBAT_REASON or nil,
    summaryText = state.summaryText,
    enchantNote = state.enchantNote,
    confidenceText = state.confidenceText,
    ignoredText = state.ignoredText,
    weaponNote = state.weaponNote,
    staleText = state.stale and (state.staleText or STALE_DEFAULT) or nil,
    rows = rowsCopy,
  }
end

if type(pkg.WatchEvents) == "function" then
  pkg.WatchEvents({
    events = { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_EQUIPMENT_CHANGED" },
    onEvent = function(_, event)
      if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
        BSV.OnCombatChanged()
      elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        BSV.OnEquipmentChanged()
      end
    end,
  })
end
