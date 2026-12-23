-- MightiePack — Calm UI sidebar page (minimal v1).
-- Hosts master opt-in status, 6 independent sub-toggles, and the 3-slot
-- font controls (Font / Size / Outline). All visuals read from Theme.lua.

local _, pkg = ...
local W = pkg.Window
local T = pkg.Theme
local C = pkg.CalmUI
if type(W) ~= "table" or type(T) ~= "table" or type(C) ~= "table" then return end

local TAB = {}
W.CalmUITab = TAB

local function call(obj, name, ...)
  local f = type(obj) == "table" and obj[name]
  if type(f) ~= "function" then return false end
  local ok, r = pcall(f, obj, ...)
  if not ok then return false end
  return true, r
end

local function makeButton(parent, label, w, h, onClick)
  local btn = T.NewFrame("Button", nil, parent)
  if type(btn) ~= "table" then return nil end
  call(btn, "SetSize", w, h)
  local bg = T.Swatch(btn, "cardBg", w, h)
  if type(bg) == "table" then call(bg, "SetAllPoints", btn) end
  local txt = T.Label(btn, T.font.small or "GameFontHighlightSmall", label)
  if type(txt) == "table" then
    local r, g, b, a = T.R("hearthCream")
    call(txt, "SetTextColor", r, g, b, a)
    call(txt, "SetPoint", "CENTER", btn, "CENTER", 0, 0)
  end
  btn._label = txt
  btn._bg = bg
  if type(onClick) == "function" then
    call(btn, "SetScript", "OnClick", onClick)
  end
  return btn
end

local function showReloadConfirm(label)
  local sp = rawget(_G, "StaticPopupDialogs")
  local spShow = rawget(_G, "StaticPopup_Show")
  if type(sp) == "table" and type(spShow) == "function" then
    sp["MIGHTIEPACK_CALMUI_RELOAD"] = {
      text = "Turned off " .. tostring(label) .. ". Reload UI now to restore Blizzard defaults?",
      button1 = "Reload",
      button2 = "Later",
      OnAccept = function()
        local rl = rawget(_G, "ReloadUI")
        if type(rl) == "function" then pcall(rl) end
      end,
      timeout = 0,
      whileDead = true,
      hideOnEscape = true,
    }
    pcall(spShow, "MIGHTIEPACK_CALMUI_RELOAD")
  end
end

function TAB.CycleFont(slot)
  local F = C.Fonts
  if type(F) ~= "table" then return end
  local list = F.ListFonts()
  if #list == 0 then return end
  local cfg = C.GetConfig()
  local cur = cfg.fonts[slot] and cfg.fonts[slot].font or "nunito"
  local idx = 1
  for i, entry in ipairs(list) do
    if entry.id == cur then idx = i; break end
  end
  local nextEntry = list[(idx % #list) + 1]
  cfg.fonts[slot].font = nextEntry.id
  F.ApplyAll()
  TAB.Refresh()
end

function TAB.StepSize(slot, delta)
  local F = C.Fonts
  if type(F) ~= "table" then return end
  local cfg = C.GetConfig()
  local cur = tonumber(cfg.fonts[slot].sizeDelta) or 0
  local nxt = math.max(-4, math.min(6, cur + delta))
  cfg.fonts[slot].sizeDelta = nxt
  F.ApplyAll()
  TAB.Refresh()
end

function TAB.CycleOutline(slot)
  local F = C.Fonts
  if type(F) ~= "table" then return end
  local cfg = C.GetConfig()
  local cur = cfg.fonts[slot].outline or ""
  local idx = 1
  for i, o in ipairs(F.OUTLINES) do
    if o == cur then idx = i; break end
  end
  cfg.fonts[slot].outline = F.OUTLINES[(idx % #F.OUTLINES) + 1]
  F.ApplyAll()
  TAB.Refresh()
end

local function fontLabelFor(fontId)
  local F = C.Fonts
  if type(F) ~= "table" then return tostring(fontId) end
  for _, e in ipairs(F.ListFonts()) do
    if e.id == fontId then return e.label end
  end
  return tostring(fontId)
end

function TAB.Refresh()
  if not TAB._built then return end
  local masterOn = C.IsMasterEnabled()
  if TAB._statusText then
    call(TAB._statusText, "SetText",
      masterOn and "Calm UI is ON — toggle individual pieces below."
        or "Calm UI is OFF (opt-in). Enable it to apply warm walnut chrome, soft fonts, and combat clarity.")
  end
  if TAB._enableBtn then
    if masterOn then call(TAB._enableBtn, "Hide") else call(TAB._enableBtn, "Show") end
  end
  local cfg = C.GetConfig()
  for _, key in ipairs(C.SUB_ORDER) do
    local cb = TAB._subChecks and TAB._subChecks[key]
    if cb then
      local on = cfg.subs[key] == true
      call(cb, "SetChecked", on)
      if cb._mark then
        call(cb._mark, "SetText", on and "[x]" or "[ ]")
      end
    end
  end
  local F = C.Fonts
  if type(F) == "table" and TAB._fontControls then
    for _, slot in ipairs(F.SLOT_ORDER) do
      local row = TAB._fontControls[slot]
      local sc = cfg.fonts and cfg.fonts[slot]
      if row and sc then
        if row.fontBtn and row.fontBtn._label then
          call(row.fontBtn._label, "SetText", fontLabelFor(sc.font))
        end
        if row.sizeText then
          local d = tonumber(sc.sizeDelta) or 0
          call(row.sizeText, "SetText", (d >= 0 and ("+" .. d) or tostring(d)))
        end
        if row.outlineBtn and row.outlineBtn._label then
          call(row.outlineBtn._label, "SetText", F.OUTLINE_LABELS[sc.outline or ""] or "None")
        end
      end
    end
  end
end

function TAB.Build(host)
  if TAB._built then
    TAB.Refresh()
    return true
  end
  if type(host) ~= "table" then return false end
  TAB._host = host

  local y = -16
  local title = T.Label(host, T.font.heading or "GameFontNormalLarge", "Calm UI")
  if type(title) == "table" then
    local r, g, b, a = T.R("hearthCream")
    call(title, "SetTextColor", r, g, b, a)
    call(title, "SetPoint", "TOPLEFT", host, "TOPLEFT", 18, y)
  end
  y = y - 26

  local enableBtn = makeButton(host, "Enable Calm UI", 124, 24, function()
    if type(pkg.SetModuleEnabled) == "function" then
      pkg.SetModuleEnabled("CalmUI", true)
    end
    C.EnableAll()
    TAB.Refresh()
  end)
  if enableBtn then
    call(enableBtn, "SetPoint", "TOPRIGHT", host, "TOPRIGHT", -18, y + 4)
  end
  TAB._enableBtn = enableBtn

  local status = T.Label(host, T.font.body or "GameFontHighlightSmall", "")
  if type(status) == "table" then
    local r, g, b, a = T.R("ledgerMuted")
    call(status, "SetTextColor", r, g, b, a)
    call(status, "SetPoint", "TOPLEFT", host, "TOPLEFT", 18, y)
    if enableBtn then
      call(status, "SetPoint", "RIGHT", enableBtn, "LEFT", -12, 0)
    end
    call(status, "SetJustifyH", "LEFT")
  end
  TAB._statusText = status
  y = y - 34

  -- Independent sub-toggles
  TAB._subChecks = {}
  for _, key in ipairs(C.SUB_ORDER) do
    local subKey = key
    local label = C.SUB_LABELS[subKey] or subKey
    local btn = T.NewFrame("CheckButton", nil, host)
    if type(btn) == "table" then
      call(btn, "SetSize", 280, 22)
      call(btn, "SetPoint", "TOPLEFT", host, "TOPLEFT", 20, y)
      local mark = T.Label(btn, T.font.body or "GameFontHighlight", "[ ]")
      if type(mark) == "table" then
        local r, g, b, a = T.R("tabUnder")
        call(mark, "SetTextColor", r, g, b, a)
        call(mark, "SetPoint", "LEFT", btn, "LEFT", 0, 0)
      end
      btn._mark = mark
      local txt = T.Label(btn, T.font.body or "GameFontHighlight", label)
      if type(txt) == "table" then
        local r, g, b, a = T.R("ledgerText")
        call(txt, "SetTextColor", r, g, b, a)
        call(txt, "SetPoint", "LEFT", btn, "LEFT", 26, 0)
      end
      call(btn, "SetScript", "OnClick", function()
        local cur = C.GetConfig().subs[subKey] == true
        local needsReload = C.SetSubEnabled(subKey, not cur)
        TAB.Refresh()
        if needsReload then
          showReloadConfirm(label)
        end
      end)
      TAB._subChecks[subKey] = btn
      if subKey == "buffAlerts" then
        local resetBtn = makeButton(host, "Reset Bar", 76, 20, function()
          if type(C.BuffAlerts) == "table" and type(C.BuffAlerts.ResetPosition) == "function" then
            C.BuffAlerts.ResetPosition()
          end
        end)
        if resetBtn then
          call(resetBtn, "SetPoint", "TOPLEFT", host, "TOPLEFT", 312, y - 1)
          TAB._resetBuffBarBtn = resetBtn
        end
      end
    end
    y = y - 26
  end

  y = y - 14
  local fHead = T.Label(host, T.font.heading or "GameFontNormal", "Fonts (3 Slots)")
  if type(fHead) == "table" then
    local r, g, b, a = T.R("navGroupText")
    call(fHead, "SetTextColor", r, g, b, a)
    call(fHead, "SetPoint", "TOPLEFT", host, "TOPLEFT", 18, y)
  end
  y = y - 24

  TAB._fontControls = {}
  local F = C.Fonts
  if type(F) == "table" then
    for _, slot in ipairs(F.SLOT_ORDER) do
      local slotKey = slot
      local lbl = T.Label(host, T.font.body or "GameFontHighlightSmall", F.SLOT_LABELS[slotKey] or slotKey)
      if type(lbl) == "table" then
        local r, g, b, a = T.R("ledgerText")
        call(lbl, "SetTextColor", r, g, b, a)
        call(lbl, "SetPoint", "TOPLEFT", host, "TOPLEFT", 20, y - 4)
      end

      local fontBtn = makeButton(host, "Nunito", 130, 22, function() TAB.CycleFont(slotKey) end)
      if fontBtn then call(fontBtn, "SetPoint", "TOPLEFT", host, "TOPLEFT", 175, y) end

      local minusBtn = makeButton(host, "-", 22, 22, function() TAB.StepSize(slotKey, -1) end)
      if minusBtn then call(minusBtn, "SetPoint", "TOPLEFT", host, "TOPLEFT", 312, y) end

      local sizeText = T.Label(host, T.font.small or "GameFontHighlightSmall", "+0")
      if type(sizeText) == "table" then
        local r, g, b, a = T.R("hearthCream")
        call(sizeText, "SetTextColor", r, g, b, a)
        call(sizeText, "SetPoint", "TOPLEFT", host, "TOPLEFT", 340, y - 4)
      end

      local plusBtn = makeButton(host, "+", 22, 22, function() TAB.StepSize(slotKey, 1) end)
      if plusBtn then call(plusBtn, "SetPoint", "TOPLEFT", host, "TOPLEFT", 368, y) end

      local outlineBtn = makeButton(host, "None", 68, 22, function() TAB.CycleOutline(slotKey) end)
      if outlineBtn then call(outlineBtn, "SetPoint", "TOPLEFT", host, "TOPLEFT", 398, y) end

      TAB._fontControls[slotKey] = {
        fontBtn = fontBtn,
        minusBtn = minusBtn,
        sizeText = sizeText,
        plusBtn = plusBtn,
        outlineBtn = outlineBtn,
      }
      y = y - 28
    end
  end

  TAB._built = true
  TAB.Refresh()
  return true
end

function TAB.Render(hostOrId)
  local host = (type(hostOrId) == "table" and hostOrId) or (W.hosts and W.hosts.calm_ui)
  return TAB.Build(host)
end

if type(W.OnSelect) == "function" then
  W.OnSelect("calm_ui", TAB.Render)
end
