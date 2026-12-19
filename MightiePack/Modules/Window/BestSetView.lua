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

local C = SF.Colors or {
  accent = { 0.855, 0.690, 0.365 },
  surface = { 0.086, 0.082, 0.075 },
  border = { 0.200, 0.180, 0.145 },
  text = { 0.918, 0.898, 0.855 },
  textMuted = { 0.640, 0.610, 0.555 },
  textDim = { 0.420, 0.395, 0.355 },
  warning = { 0.961, 0.620, 0.043 },
}

local ENCHANT_NOTE_DEFAULT =
  "New enchants/gems not counted (enchants already on your worn gear stay counted against bag pieces — the gain shown is a floor)."
local COMBAT_REASON = "Disabled in combat"
local STALE_DEFAULT = "Gear changed — this proposal is stale. Click Re-run."

local BODY_PAD = 20
local ROW_H = 56
local ROW_GAP = 6
local ICON_SIZE = 32

local state = {
  host = nil,
  open = false,
  stale = false,
  staleText = nil,
  result = nil,
  summaryText = nil,
  ignoredText = nil,
  enchantNote = nil,
  renderedRows = {},
}

local function ledgerColor(token, fallback)
  local theme = rawget(_G, "MightiePackTheme")
  if type(theme) == "table" and type(theme.R) == "function" then
    local ok, r, g, b, a = pcall(theme.R, token)
    if ok and type(r) == "number" then return r, g, b, a or 1 end
  end
  local c = fallback or { 1, 1, 1 }
  return c[1], c[2], c[3], (c[4] or 1)
end

local function inCombat()
  local fn1 = rawget(_G, "InCombatLockdown")
  if type(fn1) == "function" then
    local ok, v = pcall(fn1)
    if ok and v == true then return true end
  end
  local fn2 = rawget(_G, "UnitAffectingCombat")
  if type(fn2) == "function" then
    local ok, v = pcall(fn2, "player")
    if ok and v == true then return true end
  end
  return false
end

-- Enabled buttons take the accent (gold) label so the control reads as a
-- button against the dark panel; disabled buttons dim. (Owner report,
-- Dec 19, 2026: the buttons were hard to see — flat plate, pale label.)
local function setButtonEnabled(btn, enabled)
  if type(btn) ~= "table" then return end
  if enabled then
    if type(btn.Enable) == "function" then btn:Enable() end
  else
    if type(btn.Disable) == "function" then btn:Disable() end
  end
  if type(btn.label) == "table" then
    if enabled and type(SF.UI_SetAccent) == "function" then
      SF.UI_SetAccent(btn.label)
    elseif enabled then
      btn.label:SetTextColor(C.accent[1], C.accent[2], C.accent[3])
    else
      local r, g, b, a = ledgerColor("ledgerDim", C.textDim)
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

local function updateCombatWidgets(host)
  if type(host) ~= "table" then return end
  local combat = inCombat()
  if type(host.bestSetBtn) == "table" then
    setButtonEnabled(host.bestSetBtn, not combat)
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
    setButtonEnabled(panel.rerunBtn, not combat)
  end
end

local function panelWidth(host)
  if type(host) == "table" and type(host.GetWidth) == "function" then
    local w = host:GetWidth() or 0
    if w > BODY_PAD * 2 then return w - BODY_PAD * 2 end
  end
  return 760
end

local function buildSwapRow(panel, index)
  local row = CreateFrame("Frame", "TouchstoneBestSetRow" .. index, panel, "BackdropTemplate")
  row:SetHeight(ROW_H)

  local theme = rawget(_G, "MightiePackTheme")
  if type(theme) == "table" and type(theme.FillBackdrop) == "function" then
    pcall(theme.FillBackdrop, row, "cardBg")
  elseif type(row.SetBackdropColor) == "function" then
    local br, bg, bb, ba = ledgerColor("cardBg", C.surface)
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
  local dr, dg, db, da = ledgerColor("ledgerDim", C.textDim)
  slotLabel:SetTextColor(dr, dg, db, da)
  row.slotLabel = slotLabel

  local itemName = SF.UI_CreateLabel(row, "", "GameFontNormal")
  itemName:SetPoint("TOPLEFT", slotLabel, "TOPRIGHT", 8, 2)
  itemName:SetJustifyH("LEFT")
  local tr, tg, tb, ta = ledgerColor("ledgerText", C.text)
  itemName:SetTextColor(tr, tg, tb, ta)
  row.itemName = itemName

  local vsLabel = SF.UI_CreateLabel(row, "", "GameFontNormalSmall")
  vsLabel:SetPoint("TOPLEFT", itemName, "BOTTOMLEFT", 0, -4)
  vsLabel:SetJustifyH("LEFT")
  local mr, mg, mb, ma = ledgerColor("ledgerMuted", C.textMuted)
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
    for i, swap in ipairs(swaps) do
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
    for i = #swaps + 1, #panel.rows do
      panel.rows[i]:Hide()
    end

    y = y - 6
    local gainText = (type(res.gainText) == "string" and res.gainText ~= "") and res.gainText or ""
    state.summaryText = gainText
    panel.gainLabel:ClearAllPoints()
    panel.gainLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, y)
    panel.gainLabel:SetWidth(w)
    panel.gainLabel:SetText(gainText)
    if gainText ~= "" then
      panel.gainLabel:Show()
      y = y - 18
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
      y = y - 18
    else
      panel.ignoredLabel:SetText("")
      panel.ignoredLabel:Hide()
    end

    local enchantNote = (type(res.enchantNote) == "string" and res.enchantNote ~= "")
      and res.enchantNote or ENCHANT_NOTE_DEFAULT
    state.enchantNote = enchantNote
    panel.enchantLabel:ClearAllPoints()
    panel.enchantLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, y)
    panel.enchantLabel:SetWidth(w)
    panel.enchantLabel:SetText(enchantNote)
    panel.enchantLabel:Show()
  else
    for _, row in ipairs(panel.rows) do
      row:Hide()
    end
    panel.gainLabel:SetText("")
    panel.gainLabel:Hide()
    panel.ignoredLabel:SetText("")
    panel.ignoredLabel:Hide()
    panel.enchantLabel:SetText("")
    panel.enchantLabel:Hide()
    state.ignoredText = nil
    state.enchantNote = nil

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

function BSV.RunSearch(opts)
  if inCombat() then
    if state.host then updateCombatWidgets(state.host) end
    return false, "combat"
  end
  local fn = resolveSearchFn()
  if type(fn) ~= "function" then
    state.result = { status = "blocked", reason = "Best-set engine is not loaded." }
  else
    local ok, res = pcall(fn, opts or {})
    if ok and type(res) == "table" then
      state.result = res
    else
      state.result = { status = "blocked", reason = "Best-set search failed." }
    end
  end
  state.stale = false
  state.staleText = nil
  state.open = true
  if state.host then
    renderPanel(state.host)
  end
  return true
end

function BSV.Close()
  state.open = false
  local host = state.host
  if type(host) == "table" and type(host.bestSetPanel) == "table" then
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

  local btn = SF.UI_CreateButton(host, "Find best set", 116, 24)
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
        gt:SetOwner(self, "ANCHOR_BOTTOM")
        gt:AddLine(COMBAT_REASON, 1, 0.4, 0.4)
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
  local dr, dg, db, da = ledgerColor("danger", { 0.937, 0.267, 0.267 })
  combatNote:SetTextColor(dr, dg, db, da)
  combatNote:Hide()
  host.bestSetCombatNote = combatNote

  local panel = CreateFrame("Frame", "TouchstoneBestSetPanel", host, "BackdropTemplate")
  if type(host.columns) == "table" then
    panel:SetPoint("TOPLEFT", host.columns, "TOPLEFT", 0, 0)
  else
    panel:SetPoint("TOPLEFT", host, "TOPLEFT", BODY_PAD, -(BODY_PAD + 34))
  end
  panel:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -BODY_PAD, BODY_PAD)
  panel:Hide()

  local title = SF.UI_CreateLabel(panel, "Best set", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
  local tr, tg, tb, ta = ledgerColor("ledgerText", C.text)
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
  local wr, wg, wb, wa = ledgerColor("warning", C.warning)
  staleBanner:SetTextColor(wr, wg, wb, wa)
  staleBanner:Hide()
  panel.staleBanner = staleBanner

  local message = SF.UI_CreateLabel(panel, "", "GameFontHighlight")
  message:SetJustifyH("LEFT")
  local mr, mg, mb, ma = ledgerColor("ledgerMuted", C.textMuted)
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

  local enchantLabel = SF.UI_CreateLabel(panel, "", "GameFontNormalSmall")
  enchantLabel:SetJustifyH("LEFT")
  local lr, lg, lb, la = ledgerColor("ledgerDim", C.textDim)
  enchantLabel:SetTextColor(lr, lg, lb, la)
  enchantLabel:Hide()
  panel.enchantLabel = enchantLabel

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
    status = status,
    swapsCount = swapsCount,
    buttonEnabled = btnEnabled,
    combatReason = combat and COMBAT_REASON or nil,
    summaryText = state.summaryText,
    enchantNote = state.enchantNote,
    ignoredText = state.ignoredText,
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
