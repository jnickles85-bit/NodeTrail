-- MightiePack — Calm UI sidebar page (minimal v1).
-- Hosts master opt-in status, 7 independent sub-toggles, and the 3-slot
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

local function buildButton(parent, label, w, h, onClick)
  local btn = T.Button(parent, label, {
    font = "small",
    onClick = onClick,
  })
  if type(btn) ~= "table" then return nil end
  call(btn, "SetSize", w, h)
  return btn
end

local function setButtonLabel(btn, text)
  if type(btn) ~= "table" then return end
  call(btn, "SetText", text)
  if type(btn._label) == "table" then
    call(btn._label, "SetText", text)
  end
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

-- The sub-toggle's label colour: its normal token while the sub can be
-- used, the muted ledger token while the master switch vetoes it.
TAB.SUB_LABEL_TOKEN = "text"
TAB.SUB_LABEL_OFF_TOKEN = "ledgerMuted"

--- Grey a sub-toggle out (or back in) when the master switch vetoes it
--- (owner ruling, Dec 26 2026: with Calm UI off the sub-toggles still read
--- as on and clickable while the master was off, so a user with every sub
--- ON and the master OFF saw an alerts panel that never fired — the
--- options page lied). Disabled is visible-but-dead: the box cannot be
--- clicked, its label greys, and its STORED value is never touched here —
--- the checked state still paints from the config, so turning the master
--- back on shows every sub exactly as the player left it.
function TAB.SetSubUsable(cb, label, usable)
  if type(cb) ~= "table" then return end
  if usable then
    call(cb, "Enable")
    call(cb, "EnableMouse", true)
  else
    call(cb, "Disable")
    call(cb, "EnableMouse", false)
  end
  if type(label) == "table" then
    local r, g, b, a = T.R(usable and TAB.SUB_LABEL_TOKEN or TAB.SUB_LABEL_OFF_TOKEN)
    call(label, "SetTextColor", r, g, b, a)
  end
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
    setButtonLabel(TAB._enableBtn, masterOn and "Disable Calm UI" or "Enable Calm UI")
    call(TAB._enableBtn, "Show")
  end
  local cfg = C.GetConfig()
  for _, key in ipairs(C.SUB_ORDER) do
    local cb = TAB._subChecks and TAB._subChecks[key]
    if cb then
      local on = cfg.subs[key] == true
      -- The stored value always paints, greyed or not: the master switch
      -- never erases a sub's on/off state.
      call(cb, "SetChecked", on)
      local label = TAB._subLabels and TAB._subLabels[key]
      TAB.SetSubUsable(cb, label, masterOn)
    end
  end
  local F = C.Fonts
  if type(F) == "table" and TAB._fontControls then
    for _, slot in ipairs(F.SLOT_ORDER) do
      local row = TAB._fontControls[slot]
      local sc = cfg.fonts and cfg.fonts[slot]
      if row and sc then
        if row.fontBtn then
          setButtonLabel(row.fontBtn, fontLabelFor(sc.font))
        end
        if row.sizeText then
          local d = tonumber(sc.sizeDelta) or 0
          call(row.sizeText, "SetText", (d >= 0 and ("+" .. d) or tostring(d)))
        end
        if row.outlineBtn then
          setButtonLabel(row.outlineBtn, F.OUTLINE_LABELS[sc.outline or ""] or "None")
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

  local sp = T.space
  local padX = sp.md
  local btnH = sp.lg
  local colFont = padX + sp.xl * 5
  local fontW = sp.xl * 4
  local colMinus = colFont + fontW + sp.sm
  local stepW = sp.lg
  local colSize = colMinus + stepW + sp.sm
  local colPlus = colSize + sp.lg
  local colOutline = colPlus + stepW + sp.sm
  local outlineW = sp.xl * 2 + sp.sm
  local toggleW = sp.xl * 4 + sp.sm
  local resetW = sp.xl * 2 + sp.md

  local y = -sp.md
  local title = T.Label(host, T.font.heading or "GameFontNormalLarge", "Calm UI")
  if type(title) == "table" then
    local r, g, b, a = T.R("hearthCream")
    call(title, "SetTextColor", r, g, b, a)
    call(title, "SetPoint", "TOPLEFT", host, "TOPLEFT", padX, y)
  end
  y = y - sp.lg

  local enableBtn = buildButton(host, "Enable Calm UI", toggleW, btnH, function()
    if C.IsMasterEnabled() then
      local cfg = C.GetConfig()
      local needsReload = false
      for _, k in ipairs(C.SUB_ORDER) do
        local impl = C._subs and C._subs[k]
        if cfg.subs[k] == true and type(impl) == "table" and impl.needsReloadOnDisable == true then
          needsReload = true
          break
        end
      end
      if type(pkg.SetModuleEnabled) == "function" then
        pkg.SetModuleEnabled("CalmUI", false)
      end
      C.DisableAll()
      if type(pkg.modules) == "table" and type(pkg.modules.CalmUI) == "table" then
        pkg.modules.CalmUI.loaded = false
      end
      TAB.Refresh()
      if needsReload then
        showReloadConfirm("Calm UI")
      end
    else
      if type(pkg.SetModuleEnabled) == "function" then
        pkg.SetModuleEnabled("CalmUI", true)
      end
      local ok = C.EnableAll()
      if type(pkg.modules) == "table" and type(pkg.modules.CalmUI) == "table" then
        if ok then
          pkg.modules.CalmUI.loaded = true
          pkg.modules.CalmUI.loadError = nil
          pkg.modules.CalmUI.refused = nil
        else
          pkg.modules.CalmUI.loaded = false
        end
      end
      TAB.Refresh()
    end
  end)
  if enableBtn then
    call(enableBtn, "SetPoint", "TOPRIGHT", host, "TOPRIGHT", -padX, y + sp.xs)
  end
  TAB._enableBtn = enableBtn

  local status = T.Label(host, T.font.body or "GameFontHighlightSmall", "")
  if type(status) == "table" then
    local r, g, b, a = T.R("ledgerMuted")
    call(status, "SetTextColor", r, g, b, a)
    call(status, "SetPoint", "TOPLEFT", host, "TOPLEFT", padX, y)
    if enableBtn then
      call(status, "SetPoint", "RIGHT", enableBtn, "LEFT", -(sp.sm + sp.xs), 0)
    end
    call(status, "SetJustifyH", "LEFT")
  end
  TAB._statusText = status
  y = y - sp.xl

  -- Independent sub-toggles — built through the kit checkbox, like every
  -- other toggle surface in the pack (V31-07). The config stays the
  -- source of truth: the click re-reads it, and Refresh repaints the
  -- checked state from it.
  TAB._subChecks = {}
  TAB._subLabels = {}
  for _, key in ipairs(C.SUB_ORDER) do
    local subKey = key
    local label = C.SUB_LABELS[subKey] or subKey
    local cb, cbLabel = nil, nil
    if type(T.Checkbox) == "function" then
      cb, cbLabel = T.Checkbox(host, {
        label = label,
        onClick = function()
          -- A greyed box cannot be clicked in game; if anything ever does
          -- fire this while the master is off, the master wins and the
          -- stored value is left exactly as it was.
          if not C.IsMasterEnabled() then
            TAB.Refresh()
            return
          end
          local cur = C.GetConfig().subs[subKey] == true
          local needsReload = C.SetSubEnabled(subKey, not cur)
          TAB.Refresh()
          if needsReload then
            showReloadConfirm(label)
          end
        end,
      })
    end
    if type(cb) == "table" then
      call(cb, "SetPoint", "TOPLEFT", host, "TOPLEFT", padX, y)
      TAB._subChecks[subKey] = cb
      TAB._subLabels[subKey] = cbLabel
      if subKey == "buffAlerts" then
        local resetBtn = buildButton(host, "Reset Bar", resetW, btnH, function()
          if type(C.BuffAlerts) == "table" and type(C.BuffAlerts.ResetPosition) == "function" then
            C.BuffAlerts.ResetPosition()
          end
        end)
        if resetBtn then
          call(resetBtn, "SetPoint", "TOPLEFT", host, "TOPLEFT", colMinus, y)
          TAB._resetBuffBarBtn = resetBtn
        end
      end
    end
    y = y - (sp.lg + sp.xs)
  end

  y = y - sp.md
  local fHead = T.Label(host, T.font.heading or "GameFontNormal", "Fonts (3 Slots)")
  if type(fHead) == "table" then
    local r, g, b, a = T.R("navGroupText")
    call(fHead, "SetTextColor", r, g, b, a)
    call(fHead, "SetPoint", "TOPLEFT", host, "TOPLEFT", padX, y)
  end
  y = y - sp.lg

  TAB._fontControls = {}
  local F = C.Fonts
  if type(F) == "table" then
    for _, slot in ipairs(F.SLOT_ORDER) do
      local slotKey = slot
      local lbl = T.Label(host, T.font.body or "GameFontHighlightSmall", F.SLOT_LABELS[slotKey] or slotKey)
      if type(lbl) == "table" then
        local r, g, b, a = T.R("ledgerText")
        call(lbl, "SetTextColor", r, g, b, a)
        call(lbl, "SetPoint", "TOPLEFT", host, "TOPLEFT", padX, y - sp.xs)
      end

      local fontBtn = buildButton(host, "Nunito", fontW, btnH, function() TAB.CycleFont(slotKey) end)
      if fontBtn then call(fontBtn, "SetPoint", "TOPLEFT", host, "TOPLEFT", colFont, y) end

      local minusBtn = buildButton(host, "-", stepW, btnH, function() TAB.StepSize(slotKey, -1) end)
      if minusBtn then call(minusBtn, "SetPoint", "TOPLEFT", host, "TOPLEFT", colMinus, y) end

      local sizeText = T.Label(host, T.font.small or "GameFontHighlightSmall", "+0")
      if type(sizeText) == "table" then
        local r, g, b, a = T.R("hearthCream")
        call(sizeText, "SetTextColor", r, g, b, a)
        call(sizeText, "SetPoint", "TOPLEFT", host, "TOPLEFT", colSize, y - sp.xs)
      end

      local plusBtn = buildButton(host, "+", stepW, btnH, function() TAB.StepSize(slotKey, 1) end)
      if plusBtn then call(plusBtn, "SetPoint", "TOPLEFT", host, "TOPLEFT", colPlus, y) end

      local outlineBtn = buildButton(host, "None", outlineW, btnH, function() TAB.CycleOutline(slotKey) end)
      if outlineBtn then call(outlineBtn, "SetPoint", "TOPLEFT", host, "TOPLEFT", colOutline, y) end

      TAB._fontControls[slotKey] = {
        fontBtn = fontBtn,
        minusBtn = minusBtn,
        sizeText = sizeText,
        plusBtn = plusBtn,
        outlineBtn = outlineBtn,
      }
      y = y - sp.xl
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
