-- MightiePack / AuctionUpgrades — Docked AH Side Panel UI.
--
-- Lazily built on first AUCTION_HOUSE_SHOW (never at file load time, never in
-- combat). Consumes pkg.AuctionUpgrades (Core.lua) and pkg.Theme (Theme.lua)
-- exclusively — zero inline colours/textures, zero SetScript on Blizzard frames.

local _, pkg = ...

local T = pkg.Theme
local AU = pkg.AuctionUpgrades

local P = {}
pkg.AuctionUpgradesPanel = P
if type(AU) == "table" then
  AU.Panel = P
end

local PANEL_W = 352
local PANEL_H = 540
local ROW_H = 40
local ROW_GAP = 4
local ICON_SIZE = 28
local PRICE_W = 104
local BTN_W = 180
local SPEC_DD_W = 168
local SPEC_MENU_W = 224

local built = false
local deferred = false
local scrollOffset = 0
local maxScroll = 0

local toggleBtn, panel, closeBtn, specDropdown
local allSlotsBtn, weakSlotsBtn, greensCheck
local scanBtn, statusFS
local scrollList, scrollFrame, scrollChild
local rowPool = {}
local rowFactory

local hookedAH = nil
local showUIPanelHooked = false
local onChangeSubscribed = false

-- ── Safety & client helpers ───────────────────────────────────────────────
local function getAU()
  if type(AU) ~= "table" then
    AU = pkg.AuctionUpgrades
  end
  return AU
end

local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function safeNum(v)
  return not safeIsSecret(v) and type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function safeStr(v)
  return not safeIsSecret(v) and type(v) == "string" and v ~= ""
end

local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) == "function" then
    local ok, res = pcall(fn)
    if not ok or res then return true end
  end
  local uac = rawget(_G, "UnitAffectingCombat")
  if type(uac) == "function" then
    local ok, res = pcall(uac, "player")
    if not ok or res then return true end
  end
  return false
end

local function call(obj, name, ...)
  local f = type(obj) == "table" and obj[name]
  if type(f) ~= "function" then return false end
  local ok, r = pcall(f, obj, ...)
  if not ok then return false end
  return true, r
end

local function isShown(f)
  if type(f) ~= "table" or safeIsSecret(f) then return false end
  if type(f.IsShown) == "function" then
    local ok, res = pcall(f.IsShown, f)
    return ok and not safeIsSecret(res) and res == true
  end
  return not safeIsSecret(f.shown) and f.shown == true
end

local function auctionHouseFrame()
  local ah = rawget(_G, "AuctionHouseFrame")
  if type(ah) ~= "table" or safeIsSecret(ah) then return nil end
  return ah
end

local function readStrata(f)
  if type(f) ~= "table" or type(f.GetFrameStrata) ~= "function" then return nil end
  local ok, s = pcall(f.GetFrameStrata, f)
  if ok and safeStr(s) then return s end
  return nil
end

local function readLevel(f)
  if type(f) ~= "table" or type(f.GetFrameLevel) ~= "function" then return nil end
  local ok, l = pcall(f.GetFrameLevel, f)
  if ok and safeNum(l) then return math.floor(l) end
  return nil
end

local function readEffectiveScale(f)
  if type(f) ~= "table" then return 1 end
  if type(f.GetEffectiveScale) == "function" then
    local ok, s = pcall(f.GetEffectiveScale, f)
    if ok and safeNum(s) and s > 0 then return s end
  elseif type(f.GetScale) == "function" then
    local ok, s = pcall(f.GetScale, f)
    if ok and safeNum(s) and s > 0 then return s end
  end
  return 1
end

local function setButtonLabel(btn, text)
  if type(btn) ~= "table" then return end
  call(btn, "SetText", text or "")
  if type(btn._label) == "table" then
    call(btn._label, "SetText", text or "")
  end
end

local function setTextToken(fs, token)
  if type(fs) ~= "table" or type(T) ~= "table" then return end
  local r, g, b, a = T.R(token)
  call(fs, "SetTextColor", r, g, b, a)
end

local function qualityColor(quality)
  if safeNum(quality) then
    local ci = rawget(_G, "C_Item")
    if type(ci) == "table" and type(ci.GetItemQualityColor) == "function" then
      local ok, r, g, b = pcall(ci.GetItemQualityColor, quality)
      if ok and safeNum(r) and safeNum(g) and safeNum(b) then
        return r, g, b, 1
      end
    end
    local gqc = rawget(_G, "GetItemQualityColor")
    if type(gqc) == "function" then
      local ok, r, g, b = pcall(gqc, quality)
      if ok and safeNum(r) and safeNum(g) and safeNum(b) then
        return r, g, b, 1
      end
    end
    local iqc = rawget(_G, "ITEM_QUALITY_COLORS")
    if type(iqc) == "table" and not safeIsSecret(iqc) then
      local e = iqc[quality]
      if type(e) == "table" and safeNum(e.r) and safeNum(e.g) and safeNum(e.b) then
        return e.r, e.g, e.b, 1
      end
    end
  end
  if type(T) == "table" then
    return T.R("text")
  end
  return nil
end

local function paintRowCard(btn, hover)
  if type(btn) ~= "table" or type(T) ~= "table" then return end
  local br, bg, bb, ba = T.R(hover and "cardBgHover" or "cardBg")
  call(btn, "SetBackdropColor", br, bg, bb, ba)
  local er, eg, eb, ea = T.R(hover and "cardLineHover" or "cardLine")
  call(btn, "SetBackdropBorderColor", er, eg, eb, ea)
end

local function paintScopeButtons()
  local au = getAU()
  local scope = (type(au) == "table" and type(au.Scope) == "function") and au.Scope() or "all"
  local function paintOne(btn, active)
    if type(btn) ~= "table" or type(T) ~= "table" then return end
    local br, bg, bb, ba = T.R(active and "cardBgHover" or "cardBg")
    call(btn, "SetBackdropColor", br, bg, bb, ba)
    local er, eg, eb, ea = T.R(active and "cardLineHover" or "cardLine")
    call(btn, "SetBackdropBorderColor", er, eg, eb, ea)
    if type(btn._label) == "table" then
      setTextToken(btn._label, active and "accent" or "textMuted")
    end
  end
  paintOne(allSlotsBtn, scope ~= "weak")
  paintOne(weakSlotsBtn, scope == "weak")
end

-- ── Formatting ────────────────────────────────────────────────────────────
function P.FormatMoney(copper, pending, bidOnly)
  if safeIsSecret(copper) or not safeNum(copper) or copper <= 0 then
    return ""
  end
  local c = math.floor(copper)
  if c <= 0 then return "" end

  local text = nil
  local cci = rawget(_G, "C_CurrencyInfo")
  if type(cci) == "table" and type(cci.GetCoinTextureString) == "function" then
    local ok, res = pcall(cci.GetCoinTextureString, c)
    if ok and safeStr(res) then
      text = res
    end
  end
  if not text then
    local gcts = rawget(_G, "GetCoinTextureString")
    if type(gcts) == "function" then
      local ok, res = pcall(gcts, c)
      if ok and safeStr(res) then
        text = res
      end
    end
  end
  if not text then
    local g = math.floor(c / 10000)
    local s = math.floor((c % 10000) / 100)
    local cp = c % 100
    if g > 0 then
      text = string.format("%dg %ds %dc", g, s, cp)
    elseif s > 0 then
      text = string.format("%ds %dc", s, cp)
    else
      text = string.format("%dc", cp)
    end
  end

  if bidOnly == true then
    return "bid " .. text
  elseif pending == true then
    return "~" .. text
  end
  return text
end

local function entryPriceInfo(entry)
  if type(entry) ~= "table" or safeIsSecret(entry) then
    return nil, false, false
  end
  local bo = entry.buyout
  if safeNum(bo) and bo > 0 then
    return bo, false, false
  end
  local bid = entry.bid
  if entry.priceChecked == true and safeNum(bid) and bid > 0 then
    return bid, false, true
  end
  local mp = entry.minPrice
  if safeNum(mp) and mp > 0 then
    return mp, true, false
  end
  if safeNum(bid) and bid > 0 then
    return bid, false, true
  end
  return nil, false, false
end

-- ── Tooltip ───────────────────────────────────────────────────────────────
local function showRowTooltip(card, entry)
  if type(card) ~= "table" or type(entry) ~= "table" or safeIsSecret(entry) then return end
  local gt = rawget(_G, "GameTooltip")
  if type(gt) ~= "table" then return end

  call(gt, "SetOwner", card, "ANCHOR_RIGHT")
  if safeStr(entry.link) and type(gt.SetHyperlink) == "function" then
    pcall(gt.SetHyperlink, gt, entry.link)
  elseif safeNum(entry.itemID) and entry.itemID > 0 and type(gt.SetItemByID) == "function" then
    pcall(gt.SetItemByID, gt, entry.itemID)
  elseif safeStr(entry.name) and type(gt.SetText) == "function" then
    pcall(gt.SetText, gt, entry.name)
  end

  call(gt, "AddLine", " ")

  local au = getAU()
  local overrideActive = (entry.isOverride == true)
    or (type(au) == "table" and type(au.GetOverrideSpec) == "function" and au.GetOverrideSpec() ~= nil)
  if overrideActive then
    local specLabel = safeStr(entry.specName) and entry.specName
      or ((type(au) == "table" and type(au.ActiveSpecLabel) == "function") and au.ActiveSpecLabel() or "Override")
    local reason = safeStr(entry.reason) and entry.reason or "Upgrade"
    local lr, lg, lb = T.R("ledgerUpgrade")
    call(gt, "AddLine",
      "AH Scan (" .. tostring(specLabel) .. "): Upgrade \226\128\148 " .. tostring(reason),
      lr, lg, lb, true)
  end

  local tr, tg, tb = T.R("text")
  local mr, mg, mb = T.R("textMuted")
  local dr, dg, db = T.R("textDim")

  local hasBuyout = safeNum(entry.buyout) and entry.buyout > 0
  local hasBid = safeNum(entry.bid) and entry.bid > 0
  local hasMin = safeNum(entry.minPrice) and entry.minPrice > 0

  if hasBuyout then
    call(gt, "AddLine", "Cheapest buyout: " .. P.FormatMoney(entry.buyout, false, false), tr, tg, tb)
  elseif hasBid then
    call(gt, "AddLine", "No buyout \226\128\148 bids only", mr, mg, mb)
    call(gt, "AddLine", "Lowest bid: " .. P.FormatMoney(entry.bid, false, false), mr, mg, mb)
  elseif hasMin then
    call(gt, "AddLine", "Cheapest buyout: " .. P.FormatMoney(entry.minPrice, true, false), mr, mg, mb)
  end

  local qty = safeNum(entry.qty) and math.floor(entry.qty) or 0
  if qty > 0 then
    call(gt, "AddLine", string.format("%d listed", qty), mr, mg, mb)
  end

  call(gt, "AddLine", "Click to view in Auction House", dr, dg, db)
  call(gt, "Show")
end

-- ── Blizzard hooks & docking ──────────────────────────────────────────────
local function syncScrollCueLevel()
  if type(scrollList) ~= "table" or type(scrollList.cue) ~= "table" then return end
  local minFromPanel = (readLevel(panel) or 1) + 1
  local sfLvl = readLevel(scrollFrame) or 0
  local baseLvl = (sfLvl > minFromPanel) and sfLvl or minFromPanel
  call(scrollList.cue, "SetFrameLevel", math.min(baseLvl + 5, 9000))
end

local function installBlizzardHooks(ah)
  if type(ah) == "table" and hookedAH ~= ah and type(ah.HookScript) == "function" then
    hookedAH = ah
    pcall(ah.HookScript, ah, "OnShow", function()
      P.Dock()
    end)
    pcall(ah.HookScript, ah, "OnHide", function()
      P.OnAuctionHouseClosed()
    end)
  end

  if not showUIPanelHooked then
    local hs = rawget(_G, "hooksecurefunc")
    if type(hs) == "function" then
      showUIPanelHooked = true
      pcall(hs, "ShowUIPanel", function(other)
        if not built or type(panel) ~= "table" or not isShown(panel) then return end
        if safeIsSecret(other) then return end
        local curAH = auctionHouseFrame()
        if other == curAH or other == panel then return end
        if type(curAH) == "table" then
          local ahStrata = readStrata(curAH)
          if ahStrata then call(panel, "SetFrameStrata", ahStrata) end
          local ahLvl = readLevel(curAH)
          if ahLvl then
            call(panel, "SetFrameLevel", math.min(ahLvl + 1, 9000))
            syncScrollCueLevel()
          end
        end
      end)
    end
  end

  if not onChangeSubscribed then
    local au = getAU()
    if type(au) == "table" and type(au.OnChange) == "function" then
      onChangeSubscribed = true
      au.OnChange(function()
        P.Refresh()
      end)
    end
  end
end

function P.Dock()
  if not built then return false end
  if inCombat() then return false end
  local ah = auctionHouseFrame()
  if not ah then return false end

  if type(toggleBtn) == "table" then
    call(toggleBtn, "ClearAllPoints")
    call(toggleBtn, "SetPoint", "BOTTOMLEFT", ah, "TOPLEFT", 0, 4)
  end

  local au = getAU()
  local dock = (type(au) == "table" and type(au.GetDock) == "function") and au.GetDock() or nil
  local dx = (type(dock) == "table" and safeNum(dock.x)) and dock.x or 4
  local dy = (type(dock) == "table" and safeNum(dock.y)) and dock.y or 0

  if type(panel) == "table" then
    call(panel, "ClearAllPoints")
    call(panel, "SetPoint", "TOPLEFT", ah, "TOPRIGHT", dx, dy)
  end

  local ahStrata = readStrata(ah) or "MEDIUM"
  local ahLevel = readLevel(ah) or 1
  local targetLevel = math.min(ahLevel + 40, 9000)

  if type(panel) == "table" then
    call(panel, "SetFrameStrata", ahStrata)
    call(panel, "SetFrameLevel", targetLevel)
    syncScrollCueLevel()
  end
  if type(toggleBtn) == "table" then
    call(toggleBtn, "SetFrameStrata", ahStrata)
    call(toggleBtn, "SetFrameLevel", targetLevel)
  end
  return true
end

-- ── Lazy UI construction ──────────────────────────────────────────────────
function P.EnsureUI()
  local au = getAU()
  if inCombat() or type(au) ~= "table" or not au.Enabled() or type(T) ~= "table" then
    return false
  end
  local ah = auctionHouseFrame()
  if not ah then return false end

  if built and type(panel) == "table" and type(toggleBtn) == "table" then
    installBlizzardHooks(ah)
    return true
  end

  local uiParent = rawget(_G, "UIParent")

  -- 1. Toggle button above AuctionHouseFrame TOPLEFT (0, 4)
  toggleBtn = T.Button(uiParent, "MightiePack: Find Upgrades", {
    name = "MightiePackAHButton",
    font = "small",
    onClick = function()
      local curAU = getAU()
      if type(curAU) ~= "table" then return end
      if isShown(panel) then
        P.Hide()
      else
        P.Show()
        if not curAU.IsScanning() then
          curAU.StartScan()
        end
      end
    end,
  })
  if type(toggleBtn) ~= "table" then return false end
  call(toggleBtn, "SetSize", BTN_W, T.space.lg)
  call(toggleBtn, "Hide")

  -- 2. Docked panel (352 x 540)
  panel = T.Panel(uiParent, {
    name = "MightiePackAHPanel",
    bg = "windowBg",
    edge = "brassEdge",
  })
  if type(panel) ~= "table" then return false end
  call(panel, "SetSize", PANEL_W, PANEL_H)
  call(panel, "EnableMouse", true)
  call(panel, "SetMovable", true)
  call(panel, "SetClampedToScreen", true)
  call(panel, "RegisterForDrag", "LeftButton")
  if type(T.FiligreeCorners) == "function" then
    panel._filigree = T.FiligreeCorners(panel, "brassEdge", 10)
  end
  call(panel, "Hide")

  call(panel, "SetScript", "OnMouseDown", function(self)
    local curAH = auctionHouseFrame()
    if curAH then
      local lvl = readLevel(curAH) or 1
      call(self, "SetFrameLevel", math.min(lvl + 40, 9000))
      syncScrollCueLevel()
    end
  end)

  call(panel, "SetScript", "OnDragStart", function(self)
    if not inCombat() then
      call(self, "StartMoving")
    end
  end)

  call(panel, "SetScript", "OnDragStop", function(self)
    call(self, "StopMovingOrSizing")
    local curAH = auctionHouseFrame()
    local curAU = getAU()
    if curAH and type(curAU) == "table"
      and type(self.GetLeft) == "function" and type(self.GetTop) == "function"
      and type(curAH.GetRight) == "function" and type(curAH.GetTop) == "function" then
      local okL, pLeft = pcall(self.GetLeft, self)
      local okT, pTop = pcall(self.GetTop, self)
      local okR, ahRight = pcall(curAH.GetRight, curAH)
      local okAT, ahTop = pcall(curAH.GetTop, curAH)
      if okL and okT and okR and okAT
        and safeNum(pLeft) and safeNum(pTop) and safeNum(ahRight) and safeNum(ahTop) then
        local pScale = readEffectiveScale(self)
        local ahScale = readEffectiveScale(curAH)
        local dx = math.floor(((pLeft * pScale - ahRight * ahScale) / pScale) + 0.5)
        local dy = math.floor(((pTop * pScale - ahTop * ahScale) / pScale) + 0.5)
        curAU.SetDock(dx, dy)
        P.Dock()
      end
    end
  end)

  local pad = T.space.sm + T.space.xs -- 12px outer margin

  -- Header row: Close [x], Spec Dropdown, Title "AH Upgrades"
  closeBtn = T.Button(panel, "x", {
    font = "small",
    onClick = function() P.Hide() end,
  })
  if type(closeBtn) == "table" then
    call(closeBtn, "SetSize", T.space.lg, T.space.lg)
    call(closeBtn, "SetPoint", "TOPRIGHT", panel, "TOPRIGHT", -pad, -pad)
  end

  if type(T.Dropdown) == "function" then
    specDropdown = T.Dropdown(panel, {
      width = SPEC_MENU_W,
      getLabel = function()
        local curAU = getAU()
        if type(curAU) == "table" and type(curAU.ActiveSpecLabel) == "function" then
          return curAU.ActiveSpecLabel()
        end
        return "Follow Touchstone"
      end,
      getOptions = function()
        local curAU = getAU()
        local cur = (type(curAU) == "table" and type(curAU.GetOverrideSpec) == "function")
          and curAU.GetOverrideSpec() or nil
        local opts = {
          { value = "__auto__", label = "Follow Touchstone", current = (cur == nil) },
        }
        local specs = (type(curAU) == "table" and type(curAU.SpecsForPlayer) == "function")
          and curAU.SpecsForPlayer() or {}
        if type(specs) == "table" then
          for _, spec in ipairs(specs) do
            if type(spec) == "table" and safeStr(spec.key) then
              local lbl = safeStr(spec.name) and spec.name or spec.key
              opts[#opts + 1] = {
                value = spec.key,
                label = lbl,
                current = (cur == spec.key),
              }
            end
          end
        end
        opts[#opts + 1] = {
          value = "__radar__",
          label = "Open Gear Radar",
          current = false,
        }
        return opts
      end,
      onSelect = function(entry)
        if type(entry) ~= "table" then return end
        local curAU = getAU()
        if entry.value == "__auto__" then
          if type(curAU) == "table" then curAU.SetOverrideSpec(nil) end
        elseif entry.value == "__radar__" then
          local W = pkg.Window
          if type(W) == "table" then
            if type(W.Open) == "function" then pcall(W.Open, "touchstone") end
            if type(W.SelectNav) == "function" then pcall(W.SelectNav, "radar") end
          end
        elseif safeStr(entry.value) and type(curAU) == "table" then
          curAU.SetOverrideSpec(entry.value)
        end
      end,
    })
    if type(specDropdown) == "table" and type(specDropdown.button) == "table" then
      call(specDropdown.button, "SetSize", SPEC_DD_W, T.space.lg)
      call(specDropdown.button, "SetPoint", "TOPRIGHT", closeBtn or panel,
        closeBtn and "TOPLEFT" or "TOPRIGHT", closeBtn and -T.space.xs or -pad, closeBtn and 0 or -pad)
    end
  end

  local titleFS = T.Text(panel, "heading", "hearthCream", "AH Upgrades")
  if type(titleFS) == "table" then
    if type(T.HeadingFont) == "function" then T.HeadingFont(titleFS) end
    call(titleFS, "SetJustifyH", "LEFT")
    call(titleFS, "SetWordWrap", false)
    call(titleFS, "SetPoint", "LEFT", panel, "TOPLEFT", pad, -(pad + T.space.sm + T.space.xs))
    if type(specDropdown) == "table" and type(specDropdown.button) == "table" then
      call(titleFS, "SetPoint", "RIGHT", specDropdown.button, "LEFT", -T.space.xs, 0)
    end
  end

  -- Filter bar: [All slots] [Weak slots] [x] Greens
  local filterY = -(pad + T.space.lg + T.space.sm) -- -44
  allSlotsBtn = T.Button(panel, "All slots", {
    font = "small",
    onClick = function()
      local curAU = getAU()
      if type(curAU) == "table" then curAU.SetScope("all") end
    end,
    onEnter = function(self)
      if type(T.Tooltip) == "function" then
        T.Tooltip(self, "All slots", "Scan upgrades across every equippable armor and weapon slot.")
      end
    end,
    onLeave = function()
      paintScopeButtons()
      if type(T.HideTooltip) == "function" then T.HideTooltip() end
    end,
  })
  if type(allSlotsBtn) == "table" then
    call(allSlotsBtn, "SetSize", 78, T.space.lg)
    call(allSlotsBtn, "SetPoint", "TOPLEFT", panel, "TOPLEFT", pad, filterY)
  end

  weakSlotsBtn = T.Button(panel, "Weak slots", {
    font = "small",
    onClick = function()
      local curAU = getAU()
      if type(curAU) == "table" then curAU.SetScope("weak") end
    end,
    onEnter = function(self)
      if type(T.Tooltip) == "function" then
        T.Tooltip(self, "Weak slots (Gear Radar)",
          "Only show upgrades for slots flagged by Gear Radar as empty, wrong armor, or outleveled.")
      end
    end,
    onLeave = function()
      paintScopeButtons()
      if type(T.HideTooltip) == "function" then T.HideTooltip() end
    end,
  })
  if type(weakSlotsBtn) == "table" then
    call(weakSlotsBtn, "SetSize", 86, T.space.lg)
    call(weakSlotsBtn, "SetPoint", "TOPLEFT", allSlotsBtn or panel,
      allSlotsBtn and "TOPRIGHT" or "TOPLEFT", allSlotsBtn and T.space.xs or pad, allSlotsBtn and 0 or filterY)
  end

  if type(T.Checkbox) == "function" then
    greensCheck = T.Checkbox(panel, {
      label = "Greens",
      onClick = function(_, checked)
        local curAU = getAU()
        if type(curAU) == "table" then curAU.SetIncludeRandom(checked) end
      end,
      onEnter = function(self)
        if type(T.Tooltip) == "function" then
          T.Tooltip(self, "Include Uncommon (green) gear",
            "Include Uncommon (green) upgrades \226\128\148 both fixed pieces and random-suffix rolls ('of the Bear', 'of the Owl'). Uncheck to show only Rare (blue) and Epic (purple) upgrades.")
        end
      end,
      onLeave = function()
        if type(T.HideTooltip) == "function" then T.HideTooltip() end
      end,
    })
    if type(greensCheck) == "table" then
      call(greensCheck, "SetPoint", "LEFT", weakSlotsBtn or panel,
        weakSlotsBtn and "RIGHT" or "TOPLEFT", T.space.sm, 0)
    end
  end

  -- Action row: Search Auction House / Stop Scan
  local actionY = filterY - T.space.lg - T.space.sm -- -76
  scanBtn = T.Button(panel, "Search Auction House", {
    style = "crimson",
    font = "body",
    onClick = function()
      local curAU = getAU()
      if type(curAU) ~= "table" then return end
      if curAU.IsScanning() then
        curAU.StopScan(true)
      else
        curAU.StartScan()
      end
    end,
  })
  if type(scanBtn) == "table" then
    call(scanBtn, "SetHeight", T.space.lg)
    call(scanBtn, "SetPoint", "TOPLEFT", panel, "TOPLEFT", pad, actionY)
    call(scanBtn, "SetPoint", "TOPRIGHT", panel, "TOPRIGHT", -pad, actionY)
  end

  -- Status line
  local statusY = actionY - T.space.lg - T.space.sm -- -108
  statusFS = T.Text(panel, "small", "textMuted", "Click Search to scan usable gear at your level.")
  if type(statusFS) == "table" then
    call(statusFS, "SetJustifyH", "LEFT")
    call(statusFS, "SetWordWrap", true)
    call(statusFS, "SetPoint", "TOPLEFT", panel, "TOPLEFT", pad, statusY)
    call(statusFS, "SetPoint", "TOPRIGHT", panel, "TOPRIGHT", -pad, statusY)
  end

  -- Divider
  local ruleY = statusY - T.space.xl -- -140
  local rule = T.Rule(panel, "sectionRule")
  if type(rule) == "table" then
    call(rule, "SetPoint", "TOPLEFT", panel, "TOPLEFT", pad, ruleY)
    call(rule, "SetPoint", "TOPRIGHT", panel, "TOPRIGHT", -pad, ruleY)
  end

  -- Scrollable Results List
  local listTop = -ruleY + T.space.sm -- 148
  local gutter = (type(T.size) == "table" and safeNum(T.size.scrollCueGutter)) and T.size.scrollCueGutter or 12
  local rowW = (PANEL_W - pad * 2) - gutter

  if type(T.ScrollList) == "function" then
    scrollList = T.ScrollList(panel, {
      step = ROW_H + ROW_GAP,
      onScroll = function(pos) scrollOffset = pos end,
    })
  end
  scrollFrame = type(scrollList) == "table" and scrollList.frame or nil
  if type(scrollFrame) == "table" then
    call(scrollFrame, "SetClipsChildren", true)
    call(scrollFrame, "SetPoint", "TOPLEFT", panel, "TOPLEFT", pad, -listTop)
    call(scrollFrame, "SetPoint", "BOTTOMRIGHT", panel, "BOTTOMRIGHT", -pad, pad)
    scrollChild = scrollList.child
    if type(scrollChild) == "table" then
      scrollList:SetContent(rowW, 0)
    end
  end

  local listParent = scrollChild or panel
  rowFactory = function(i)
    local card = T.Panel(listParent, { kind = "Button", bg = "cardBg", edge = "cardLine" })
    if type(card) ~= "table" then return nil end

    call(card, "SetSize", rowW, ROW_H)
    call(card, "SetPoint", "TOPLEFT", listParent, "TOPLEFT", 0, -((i - 1) * (ROW_H + ROW_GAP)))
    call(card, "Hide")

    local icon = nil
    if type(card.CreateTexture) == "function" then
      local okI, tex = pcall(card.CreateTexture, card, nil, "ARTWORK")
      if okI and type(tex) == "table" then
        call(tex, "SetSize", ICON_SIZE, ICON_SIZE)
        call(tex, "SetPoint", "LEFT", card, "LEFT", T.space.sm, 0)
        local crop = type(T.tex) == "table" and T.tex.iconCrop or nil
        if type(crop) == "table" then
          call(tex, "SetTexCoord", crop[1], crop[2], crop[3], crop[4])
        end
        icon = tex
      end
    end

    local priceFS = T.Text(card, "small", "text", "")
    if type(priceFS) == "table" then
      call(priceFS, "SetJustifyH", "RIGHT")
      call(priceFS, "SetWordWrap", false)
      call(priceFS, "SetWidth", PRICE_W)
      call(priceFS, "SetPoint", "RIGHT", card, "RIGHT", -T.space.sm, 0)
    end

    local leftX = ICON_SIZE + T.space.md
    local nameFS = T.Text(card, "body", "text", "")
    if type(nameFS) == "table" then
      call(nameFS, "SetJustifyH", "LEFT")
      call(nameFS, "SetWordWrap", false)
      call(nameFS, "SetPoint", "TOPLEFT", card, "TOPLEFT", leftX, -T.space.xs)
      if type(priceFS) == "table" then
        call(nameFS, "SetPoint", "RIGHT", priceFS, "LEFT", -T.space.xs, 0)
      end
    end

    local gainFS = T.Text(card, "small", "ledgerUpgrade", "")
    if type(gainFS) == "table" then
      call(gainFS, "SetJustifyH", "LEFT")
      call(gainFS, "SetWordWrap", false)
      call(gainFS, "SetPoint", "BOTTOMLEFT", card, "BOTTOMLEFT", leftX, T.space.xs)
      if type(priceFS) == "table" then
        call(gainFS, "SetPoint", "RIGHT", priceFS, "LEFT", -T.space.xs, 0)
      end
    end

    local rowSlot = {
      card = card,
      icon = icon,
      name = nameFS,
      gain = gainFS,
      price = priceFS,
      whyBtn = nil,
      entry = nil,
    }

    if type(T.Button) == "function" then
      local whyBtn = T.Button(card, "Why?", {
        font = "small",
        textColor = "accent",
        onClick = function()
          if type(rowSlot.entry) ~= "table" or not safeStr(rowSlot.entry.link) then return end
          local PI = pkg.ProofInspector or rawget(_G, "MightiePackProofInspector")
          if type(PI) == "table" and type(PI.InspectLink) == "function" then
            pcall(PI.InspectLink, rowSlot.entry.link, {
              source = "ah",
              slotOverride = rowSlot.entry.slot,
            })
          end
        end,
        onEnter = function(self)
          local gt = rawget(_G, "GameTooltip")
          if type(gt) ~= "table" then return end
          call(gt, "SetOwner", self, "ANCHOR_RIGHT")
          call(gt, "ClearLines")
          local ar, ag, ab = T.R("accent")
          local mr, mg, mb = T.R("textMuted")
          call(gt, "SetText", "Why? Proof", ar, ag, ab)
          call(gt, "AddLine", "Inspect how Touchstone judged this listing.", mr, mg, mb, true)
          call(gt, "Show")
        end,
        onLeave = function()
          if type(T) == "table" and type(T.HideTooltip) == "function" then
            T.HideTooltip()
          end
        end,
      })
      if type(whyBtn) == "table" then
        call(whyBtn, "SetSize", 38, 15)
        call(whyBtn, "SetPoint", "BOTTOMRIGHT", card, "BOTTOMRIGHT", -T.space.sm, T.space.xs)
        call(whyBtn, "Hide")
        rowSlot.whyBtn = whyBtn
      end
    end

    call(card, "SetScript", "OnClick", function()
      local curAU = getAU()
      if type(curAU) == "table" and type(rowSlot.entry) == "table" then
        curAU.OpenInAH(rowSlot.entry)
      end
    end)

    call(card, "SetScript", "OnEnter", function(self)
      paintRowCard(self, true)
      showRowTooltip(self, rowSlot.entry)
    end)

    call(card, "SetScript", "OnLeave", function(self)
      paintRowCard(self, false)
      if type(T) == "table" and type(T.HideTooltip) == "function" then
        T.HideTooltip()
      end
    end)

    rowPool[i] = rowSlot
    return rowSlot
  end

  built = true
  installBlizzardHooks(ah)

  -- Expose handles for debugging/inspection
  P.panel = panel
  P.button = toggleBtn
  P.closeButton = closeBtn
  P.specDropdown = specDropdown
  P.allSlotsButton = allSlotsBtn
  P.weakSlotsButton = weakSlotsBtn
  P.greensCheckbox = greensCheck
  P.scanButton = scanBtn
  P.statusFS = statusFS
  P.scrollList = scrollList
  P.rows = rowPool

  return true
end

-- ── Refresh & lifecycle ───────────────────────────────────────────────────
function P.Refresh()
  if not built then return false end
  local au = getAU()
  if type(au) ~= "table" then return false end

  local scanning = (type(au.IsScanning) == "function") and au.IsScanning() or false
  setButtonLabel(toggleBtn, scanning and "MightiePack: Scanning..." or "MightiePack: Find Upgrades")
  setButtonLabel(scanBtn, scanning and "Stop Scan" or "Search Auction House")

  if type(specDropdown) == "table" and type(specDropdown.Refresh) == "function" then
    pcall(specDropdown.Refresh, specDropdown)
  end

  paintScopeButtons()

  if type(greensCheck) == "table" and type(au.IncludeRandom) == "function" then
    call(greensCheck, "SetChecked", au.IncludeRandom())
  end

  local status = (type(au.GetStatus) == "function") and au.GetStatus() or nil
  local phase = type(status) == "table" and status.phase or "idle"
  if phase == "browse" then
    scrollOffset = 0
  end
  if type(statusFS) == "table" then
    local text = "Click Search to scan usable gear at your level."
    if type(status) == "table" and safeStr(status.text) then
      if phase ~= "idle" or status.text ~= "Ready to scan." then
        text = status.text
      end
    end
    call(statusFS, "SetText", text)
    if phase == "error" then
      setTextToken(statusFS, "warning")
    elseif phase == "done" and safeNum(status.found) and status.found > 0 then
      setTextToken(statusFS, "ledgerUpgrade")
    else
      setTextToken(statusFS, "textMuted")
    end
  end

  local results = (type(au.GetResults) == "function") and au.GetResults() or {}
  if type(results) ~= "table" then results = {} end

  if type(rowFactory) == "function" then
    for i = #rowPool + 1, #results do
      rowFactory(i)
    end
  end

  for i = 1, #rowPool do
    local slot = rowPool[i]
    local entry = results[i]
    if type(slot) == "table" then
      if type(entry) == "table" and not safeIsSecret(entry) then
        slot.entry = entry
        paintRowCard(slot.card, false)

        if type(slot.icon) == "table" then
          local ic = entry.icon
          if not safeIsSecret(ic) and (safeNum(ic) or safeStr(ic)) then
            call(slot.icon, "SetTexture", ic)
          else
            local sr, sg, sb, sa = T.R("surface")
            call(slot.icon, "SetColorTexture", sr, sg, sb, sa)
          end
          call(slot.icon, "Show")
        end

        if type(slot.name) == "table" then
          local itemName = safeStr(entry.name) and entry.name
            or ("Item #" .. tostring(safeNum(entry.itemID) and entry.itemID or "?"))
          call(slot.name, "SetText", itemName)
          local qr, qg, qb, qa = qualityColor(entry.quality)
          if qr then
            call(slot.name, "SetTextColor", qr, qg, qb, qa or 1)
          end
        end

        if type(slot.gain) == "table" then
          local gTxt = safeStr(entry.gainText) and entry.gainText or ""
          call(slot.gain, "SetText", gTxt)
          setTextToken(slot.gain, "ledgerUpgrade")
        end

        local PI = pkg.ProofInspector or rawget(_G, "MightiePackProofInspector")
        local piEnabled = type(PI) == "table"
          and (type(PI.Enabled) ~= "function" or PI.Enabled() == true)
        local showWhy = type(slot.whyBtn) == "table" and safeStr(entry.link) and piEnabled
        if type(slot.whyBtn) == "table" then
          if showWhy then
            call(slot.whyBtn, "Show")
          else
            call(slot.whyBtn, "Hide")
          end
        end

        if type(slot.price) == "table" then
          call(slot.price, "ClearAllPoints")
          if showWhy then
            call(slot.price, "SetPoint", "TOPRIGHT", slot.card, "TOPRIGHT", -T.space.sm, -T.space.xs)
          else
            call(slot.price, "SetPoint", "RIGHT", slot.card, "RIGHT", -T.space.sm, 0)
          end
          local copper, pending, bidOnly = entryPriceInfo(entry)
          local money = copper and P.FormatMoney(copper, pending, bidOnly) or ""
          call(slot.price, "SetText", money)
          setTextToken(slot.price, bidOnly and "textMuted" or "text")
        end

        call(slot.card, "Show")
      else
        slot.entry = nil
        if type(slot.whyBtn) == "table" then call(slot.whyBtn, "Hide") end
        call(slot.card, "Hide")
      end
    end
  end

  local pad = T.space.sm + T.space.xs
  local gutter = (type(T.size) == "table" and safeNum(T.size.scrollCueGutter)) and T.size.scrollCueGutter or 12
  local rowW = (PANEL_W - pad * 2) - gutter
  local contentH = #results * (ROW_H + ROW_GAP)
  if type(scrollList) == "table" then
    scrollList:SetContent(rowW, contentH)
  end

  local viewH = 380
  if type(scrollFrame) == "table" and type(scrollFrame.GetHeight) == "function" then
    local okH, h = pcall(scrollFrame.GetHeight, scrollFrame)
    if okH and safeNum(h) and h > 40 then viewH = h end
  end
  maxScroll = math.max(0, contentH - viewH)
  if scrollOffset < 0 then scrollOffset = 0 end
  if scrollOffset > maxScroll then scrollOffset = maxScroll end
  if type(scrollList) == "table" then
    scrollList:SetRange(maxScroll)
    scrollList:SetOffset(scrollOffset)
  end

  return true
end

function P.Show()
  local au = getAU()
  if inCombat() or type(au) ~= "table" or not au.Enabled() then return false end
  if not P.EnsureUI() then return false end
  P.Dock()
  call(toggleBtn, "Show")
  call(panel, "Show")
  P.Refresh()
  return true
end

function P.Hide()
  if type(specDropdown) == "table" and type(specDropdown.Close) == "function" then
    pcall(specDropdown.Close, specDropdown)
  end
  if type(panel) == "table" then
    call(panel, "Hide")
  end
  if type(T) == "table" and type(T.HideTooltip) == "function" then
    T.HideTooltip()
  end
end

function P.Toggle()
  if isShown(panel) then
    P.Hide()
    return true
  end
  return P.Show()
end

function P.OnAuctionHouseShow()
  local au = getAU()
  if type(au) ~= "table" or not au.Enabled() then
    P.OnDisabled()
    return false
  end
  local ah = auctionHouseFrame()
  if not ah or not isShown(ah) then
    return false
  end
  if inCombat() then
    deferred = true
    return false
  end
  deferred = false
  if not P.EnsureUI() then return false end
  P.Dock()
  call(toggleBtn, "Show")
  if type(au.AutoOpen) == "function" and au.AutoOpen() then
    call(panel, "Show")
  else
    call(panel, "Hide")
  end
  P.Refresh()
  return true
end

function P.OnAuctionHouseClosed()
  deferred = false
  if type(specDropdown) == "table" and type(specDropdown.Close) == "function" then
    pcall(specDropdown.Close, specDropdown)
  end
  if type(panel) == "table" then
    call(panel, "Hide")
  end
  if type(toggleBtn) == "table" then
    call(toggleBtn, "Hide")
  end
  if type(T) == "table" and type(T.HideTooltip) == "function" then
    T.HideTooltip()
  end
end

function P.OnDisabled()
  deferred = false
  if type(specDropdown) == "table" and type(specDropdown.Close) == "function" then
    pcall(specDropdown.Close, specDropdown)
  end
  if type(panel) == "table" then
    call(panel, "Hide")
  end
  if type(toggleBtn) == "table" then
    call(toggleBtn, "Hide")
  end
  if type(T) == "table" and type(T.HideTooltip) == "function" then
    T.HideTooltip()
  end
end

function P.OnEnabled()
  if inCombat() then return false end
  local ah = auctionHouseFrame()
  if ah and isShown(ah) then
    return P.OnAuctionHouseShow()
  end
  return false
end

function P.State()
  local count = 0
  for i = 1, #rowPool do
    local slot = rowPool[i]
    if type(slot) == "table" and isShown(slot.card) then
      count = count + 1
    end
  end
  return {
    built = built,
    panelShown = isShown(panel),
    buttonShown = isShown(toggleBtn),
    rowCount = count,
    deferred = deferred,
  }
end
