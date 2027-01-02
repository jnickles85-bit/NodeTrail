-- MightiePack / Modules / ProofInspector — Floating Popout Panel.
--
-- Lazily constructs `MightiePackProofFrame` (~510x540, DIALOG strata, movable
-- via header bar, clamped to screen, persisted to MightiePackDB.proofPos,
-- Escape-closable via UISpecialFrames) and renders the proof table built by
-- `MightiePack/Modules/ProofInspector/Core.lua`.
--
-- Guardrails:
--   1. ALL colours, fonts, spacing, sizes, and widgets come from
--      `MightiePackTheme` (Theme.lua) — zero inline RGB triples, hex literals,
--      or texture paths.
--   2. Keyboard Escape closes via UISpecialFrames (16001 combat safe).
--   3. Pooled child widgets inside the scroll body so re-rendering never
--      leaks frames or textures.

local _, pkg = ...
pkg = pkg or rawget(_G, "MightiePack") or {}

local Panel = {}
pkg.ProofInspectorPanel = Panel
_G.MightiePackProofInspectorPanel = Panel

local FRAME_NAME = "MightiePackProofFrame"
local PANEL_W = 510
local PANEL_H = 540
local RULER_W = 360
local BAR_W = 132
local BAR_H = 12
local RULER_H = 14
local ICON_SIZE = 36
local DROP_H = 56
local SWITCH_W = 136
local CAL_BTN_W = 136
local TILE_H = 78
local RULER_MIN_H = 100
local BAR_ROW_H = 26
local SECTION_H = 24
local EMPTY_PROMPT = "Drop any item here, click Why? on a row, or use /mp why"
local COMBAT_BANNER = "Read-only in combat \226\128\148 finish fighting to inspect a new item."

local frame = nil
local built = false
local currentProof = nil
local lastRenderedW = PANEL_W

local headerBar, titleFS, closeBtn
local dropSlot, itemIconBox, itemIconTex, emptyPromptFS, itemNameFS, wornFS, switchSlotBtn
local verdictStrip, verdictWordFS, marginBandFS, contextRoleFS, bannerBox, bannerTextFS, verdictRule
local scrollList, scrollFrame, scrollChild

local sectionPool = {}
local barPool = {}
local textPool = {}
local rulerBlock = nil
local contextTiles = {}

-- ── Safety & lookup helpers ───────────────────────────────────────────────
local function getTheme()
  return (type(pkg) == "table" and pkg.Theme) or rawget(_G, "MightiePackTheme")
end

local function getPI()
  return (type(pkg) == "table" and pkg.ProofInspector) or rawget(_G, "MightiePackProofInspector")
end

local function getTieBreak()
  local m = type(pkg) == "table" and pkg.Models or nil
  if type(m) == "table" and type(m.TieBreak) == "table" then return m.TieBreak end
  local mp = rawget(_G, "MightiePack")
  if type(mp) == "table" and type(mp.Models) == "table" and type(mp.Models.TieBreak) == "table" then
    return mp.Models.TieBreak
  end
  local V = rawget(_G, "Verdict")
  if type(V) == "table" and type(V.tieBreak) == "table" then return V.tieBreak end
  return nil
end

local RUNG_LABELS = {
  modeled_lean = "Modeled Lean",
  off_track_lean = "Off-Track Lean",
  weapon_metric = "Weapon Metric",
  priority_stat = "Priority Stat",
  stamina = "Stamina",
  incumbent = "Incumbent",
}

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
  if type(pkg) == "table" and type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) == "function" then
    local ok, v = pcall(fn)
    if not ok or v then return true end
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

local function setButtonLabel(btn, text)
  if type(btn) ~= "table" then return end
  call(btn, "SetText", text or "")
  if type(btn._label) == "table" then
    call(btn._label, "SetText", text or "")
  end
end

local function setTextToken(fs, token)
  local T = getTheme()
  if type(fs) ~= "table" or type(T) ~= "table" or type(T.R) ~= "function" then return end
  local r, g, b, a = T.R(token)
  call(fs, "SetTextColor", r, g, b, a)
end

local function formatSignedPct(frac)
  if not safeNum(frac) then return "+0.0%" end
  local pct = frac * 100
  if math.abs(pct) < 0.05 then
    return (pct < 0) and "-0.0%" or "+0.0%"
  end
  if pct > 0 then
    return string.format("+%.1f%%", pct)
  end
  return string.format("-%.1f%%", math.abs(pct))
end

local function formatAbsPct(frac)
  if not safeNum(frac) then return "0.0%" end
  return string.format("%.1f%%", math.abs(frac) * 100)
end

local function formatAmount(n)
  if not safeNum(n) then return "0" end
  local absVal = math.abs(n)
  if math.abs(absVal - math.floor(absVal + 0.5)) < 1e-6 then
    return string.format("%d", math.floor(absVal + 0.5))
  end
  local s = string.format("%.2f", absVal):gsub("0+$", ""):gsub("%.$", "")
  return s
end

local function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

local function verdictToken(verdictWord, mode)
  if mode == "REFUSAL" or verdictWord == "Can't judge" then
    return "ledgerBlocked"
  end
  if verdictWord == "Upgrade" then
    return "ledgerUpgrade"
  elseif verdictWord == "Trade-off" or verdictWord == "Sidegrade"
    or (type(verdictWord) == "string" and verdictWord:sub(1, 10) == "About even") then
    return "ledgerTradeoff"
  elseif verdictWord == "Not an upgrade" then
    return "ledgerNoUpgrade"
  end
  return "text"
end

local function qualityColorFromLink(link)
  if not safeStr(link) then return nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemInfo) == "function" then
    local ok, _, _, quality = pcall(ci.GetItemInfo, link)
    if ok and safeNum(quality) then
      if type(ci.GetItemQualityColor) == "function" then
        local okQ, r, g, b = pcall(ci.GetItemQualityColor, quality)
        if okQ and safeNum(r) and safeNum(g) and safeNum(b) then
          return r, g, b, 1
        end
      end
      local gqc = rawget(_G, "GetItemQualityColor")
      if type(gqc) == "function" then
        local okQ, r, g, b = pcall(gqc, quality)
        if okQ and safeNum(r) and safeNum(g) and safeNum(b) then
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
  end
  return nil
end

local function findNextDualSlot(proof)
  if type(proof) ~= "table" or type(proof.dualSlots) ~= "table" or #proof.dualSlots < 2 then
    return nil
  end
  local active = proof.activeSlot
  if active ~= nil then
    for _, entry in ipairs(proof.dualSlots) do
      if type(entry) == "table" and entry.slot ~= nil and entry.slot ~= active then
        return entry
      end
    end
  end
  return proof.dualSlots[2]
end

local function openCalibrationSettings()
  local mw = rawget(_G, "MightiePackWindow")
  local W = (type(pkg) == "table" and type(pkg.Window) == "table" and pkg.Window)
    or (type(rawget(_G, "MightiePack")) == "table" and _G.MightiePack.Window)
    or nil
  local target = (type(mw) == "table" and (type(mw.Open) == "function" or type(mw.SelectTab) == "function"))
    and mw or W
  if type(target) ~= "table" then return end
  if type(target.Open) == "function" then
    pcall(target.Open, "settings")
  elseif type(target.SelectTab) == "function" then
    pcall(target.SelectTab, "settings")
  end
end

local function handleDropFromCursor()
  local gci = rawget(_G, "GetCursorInfo")
  if type(gci) ~= "function" then return end
  local ok, kind = pcall(gci)
  if not ok or safeIsSecret(kind) or kind ~= "item" then return end
  local pi = getPI()
  if type(pi) == "table" and type(pi.InspectCursor) == "function" then
    pcall(pi.InspectCursor)
  end
end

local function savePosition()
  if type(frame) ~= "table" or type(frame.GetPoint) ~= "function" then return end
  local ok, point, _, _, x, y = pcall(frame.GetPoint, frame, 1)
  if ok and safeStr(point) and safeNum(x) and safeNum(y) then
    local db = rawget(_G, "MightiePackDB")
    if type(db) ~= "table" then
      db = {}
      _G.MightiePackDB = db
    end
    db.proofPos = { point = point, x = x, y = y }
  end
end

local function registerSpecialFrame()
  local usf = rawget(_G, "UISpecialFrames")
  if type(usf) ~= "table" then return end
  for _, name in ipairs(usf) do
    if name == FRAME_NAME then return end
  end
  table.insert(usf, FRAME_NAME)
end

-- ── Pooled body widgets ───────────────────────────────────────────────────
local function resetBodyPools()
  for _, s in ipairs(sectionPool) do
    call(s.frame, "Hide")
  end
  for _, b in ipairs(barPool) do
    b.barRef = nil
    call(b.frame, "Hide")
  end
  for _, t in ipairs(textPool) do
    call(t, "Hide")
  end
  if type(rulerBlock) == "table" then
    call(rulerBlock.frame, "Hide")
    call(rulerBlock.calBtn, "Hide")
  end
  for _, tile in ipairs(contextTiles) do
    call(tile.frame, "Hide")
  end
end

local function acquireSection(idx, parent, titleText, y, contentW)
  local T = getTheme()
  local s = sectionPool[idx]
  if not s then
    local sf = T.NewFrame("Frame", nil, parent)
    if type(sf) ~= "table" then return nil, y end
    call(sf, "SetSize", contentW, SECTION_H)
    local lbl = T.Text(sf, "small", "navGroupText", "")
    if type(lbl) == "table" then
      call(lbl, "SetPoint", "TOPLEFT", sf, "TOPLEFT", 0, 0)
      call(lbl, "SetJustifyH", "LEFT")
    end
    local rule = T.Rule(sf, "sectionRule")
    if type(rule) == "table" then
      call(rule, "SetPoint", "BOTTOMLEFT", sf, "BOTTOMLEFT", 0, T.space.xs)
      call(rule, "SetPoint", "BOTTOMRIGHT", sf, "BOTTOMRIGHT", 0, T.space.xs)
    end
    s = { frame = sf, label = lbl, rule = rule }
    sectionPool[idx] = s
  end
  call(s.frame, "ClearAllPoints")
  call(s.frame, "SetPoint", "TOPLEFT", parent, "TOPLEFT", 0, -y)
  call(s.frame, "SetSize", contentW, SECTION_H)
  if type(s.label) == "table" then
    call(s.label, "SetText", titleText or "")
  end
  call(s.frame, "Show")
  return s, y + SECTION_H + T.space.xs
end

local function acquireTextLine(idx, parent, text, colorToken, fontToken, y, contentW, indent)
  local T = getTheme()
  local fs = textPool[idx]
  local xOff = indent or 0
  local boxW = math.max(80, contentW - xOff)
  local tok = fontToken or "small"
  if not fs then
    fs = T.Text(parent, tok, colorToken or "text", "")
    if type(fs) ~= "table" then return nil, y end
    fs._fontToken = tok
    call(fs, "SetJustifyH", "LEFT")
    call(fs, "SetWordWrap", true)
    textPool[idx] = fs
  elseif fs._fontToken ~= tok then
    local fObj = type(T.font) == "table" and T.font[tok] or tok
    if fObj then call(fs, "SetFontObject", fObj) end
    fs._fontToken = tok
  end
  call(fs, "ClearAllPoints")
  call(fs, "SetPoint", "TOPLEFT", parent, "TOPLEFT", xOff, -y)
  call(fs, "SetWidth", boxW)
  setTextToken(fs, colorToken or "text")
  call(fs, "SetText", text or "")
  call(fs, "Show")

  local charsPerLine = math.max(24, math.floor(boxW / 6))
  local estLines = math.max(1, math.ceil(#tostring(text or "") / charsPerLine))
  local h = estLines * T.space.md + T.space.xs
  if type(fs.GetHeight) == "function" then
    local okH, gotH = pcall(fs.GetHeight, fs)
    if okH and safeNum(gotH) and gotH > h then
      h = math.ceil(gotH) + T.space.xs
    end
  end
  return fs, y + h
end

local function barFillIndex(bar)
  local kind = type(bar) == "table" and bar.kind or "stat"
  if kind == "setbonus" then return 3, "accent" end
  if kind == "weapon" then return 4, "offSpecUp" end
  if kind == "synergy" then return 5, "offSpecTrade" end
  if safeNum(bar and bar.margin) and bar.margin >= 0 then
    return 1, "ledgerUpgrade"
  end
  return 2, "danger"
end

local function acquireBarRow(idx, parent, barData, maxAbs, y, contentW)
  local T = getTheme()
  local row = barPool[idx]
  if not row then
    local rf = T.NewFrame("Frame", nil, parent)
    if type(rf) ~= "table" then return nil, y end
    call(rf, "SetSize", contentW, BAR_ROW_H)
    call(rf, "EnableMouse", true)

    local labelFS = T.Text(rf, "small", "text", "")
    if type(labelFS) == "table" then
      call(labelFS, "SetPoint", "LEFT", rf, "LEFT", 0, 0)
      call(labelFS, "SetWidth", 172)
      call(labelFS, "SetJustifyH", "LEFT")
      call(labelFS, "SetWordWrap", false)
    end

    local deltaFS = T.Text(rf, "small", "textMuted", "")
    if type(deltaFS) == "table" then
      call(deltaFS, "SetPoint", "LEFT", rf, "LEFT", 176, 0)
      call(deltaFS, "SetWidth", 100)
      call(deltaFS, "SetJustifyH", "LEFT")
      call(deltaFS, "SetWordWrap", false)
    end

    local barWidget = T.Bar(rf, {
      width = BAR_W,
      height = BAR_H,
      fills = { "ledgerUpgrade", "danger", "accent", "offSpecUp", "offSpecTrade" },
    })
    if type(barWidget) == "table" and type(barWidget.cavity) == "table" then
      call(barWidget.cavity, "SetPoint", "LEFT", rf, "LEFT", 280, 0)
      local zeroTick = T.Swatch(barWidget.cavity, "textDim", T.space.hair, BAR_H)
      if type(zeroTick) == "table" then
        call(zeroTick, "SetPoint", "CENTER", barWidget.cavity, "CENTER", 0, 0)
      end
    end

    local pctFS = T.Text(rf, "small", "text", "")
    if type(pctFS) == "table" then
      call(pctFS, "SetPoint", "RIGHT", rf, "RIGHT", 0, 0)
      call(pctFS, "SetWidth", 56)
      call(pctFS, "SetJustifyH", "RIGHT")
      call(pctFS, "SetWordWrap", false)
    end

    row = {
      frame = rf,
      labelFS = labelFS,
      deltaFS = deltaFS,
      bar = barWidget,
      pctFS = pctFS,
      barRef = nil,
    }

    call(rf, "SetScript", "OnEnter", function(self)
      local b = row.barRef
      if type(b) == "table" and safeStr(b.note) and type(T.Tooltip) == "function" then
        T.Tooltip(self, b.label or b.word or "Detail", b.note)
      end
    end)
    call(rf, "SetScript", "OnLeave", function()
      if type(T.HideTooltip) == "function" then
        T.HideTooltip()
      end
    end)

    barPool[idx] = row
  end

  row.barRef = barData
  call(row.frame, "ClearAllPoints")
  call(row.frame, "SetPoint", "TOPLEFT", parent, "TOPLEFT", 0, -y)
  call(row.frame, "SetSize", contentW, BAR_ROW_H)

  local labelTxt = safeStr(barData.label) and barData.label or tostring(barData.word or "")
  local deltaTxt = safeStr(barData.deltaText) and barData.deltaText or ""
  local marginVal = safeNum(barData.margin) and barData.margin or 0
  local fillIdx, colorTok = barFillIndex(barData)

  if type(row.labelFS) == "table" then
    call(row.labelFS, "SetText", labelTxt)
    setTextToken(row.labelFS, (barData.kind == "stat") and "text" or colorTok)
  end
  if type(row.deltaFS) == "table" then
    call(row.deltaFS, "SetText", deltaTxt)
  end
  if type(row.pctFS) == "table" then
    call(row.pctFS, "SetText", formatSignedPct(marginVal))
    setTextToken(row.pctFS, colorTok)
  end

  if type(row.bar) == "table" and type(row.bar.SetFill) == "function" then
    local frac = (maxAbs > 0) and (math.abs(marginVal) / maxAbs) or 0
    frac = clamp(frac, 0, 1)
    if math.abs(marginVal) > 1e-6 and frac < 0.04 then
      frac = 0.04
    end
    local halfW = frac * 0.5
    local startFrac = (marginVal >= 0) and 0.5 or (0.5 - halfW)
    for k = 1, 5 do
      if k ~= fillIdx then
        row.bar:SetFill(k, 0, 0)
      end
    end
    row.bar:SetFill(fillIdx, startFrac, halfW)
  end

  call(row.frame, "Show")
  return row, y + BAR_ROW_H
end

local function ensureRulerBlock(parent, contentW)
  if type(rulerBlock) == "table" then return rulerBlock end
  local T = getTheme()
  local rf = T.NewFrame("Frame", nil, parent)
  if type(rf) ~= "table" then return nil end
  call(rf, "SetSize", contentW, RULER_MIN_H)

  local bar = T.Bar(rf, {
    width = RULER_W,
    height = RULER_H,
    fills = { "danger", "ledgerTradeoff", "ledgerUpgrade" },
  })
  local zeroTick, marker = nil, nil
  if type(bar) == "table" and type(bar.cavity) == "table" then
    call(bar.cavity, "SetPoint", "TOPLEFT", rf, "TOPLEFT", 0, -T.space.xs)
    zeroTick = T.Swatch(bar.cavity, "textDim", T.space.hair, RULER_H)
    if type(zeroTick) == "table" then
      call(zeroTick, "SetPoint", "CENTER", bar.cavity, "CENTER", 0, 0)
    end
    marker = T.Swatch(bar.cavity, "hearthCream", T.space.xs - 1, RULER_H + T.space.xs)
    if type(marker) == "table" then
      call(marker, "SetPoint", "LEFT", bar.cavity, "LEFT", 0, 0)
    end
  end

  local summaryFS = T.Text(rf, "small", "text", "")
  if type(summaryFS) == "table" then
    call(summaryFS, "SetPoint", "TOPLEFT", rf, "TOPLEFT", 0, -(RULER_H + T.space.sm + 2))
    call(summaryFS, "SetWidth", contentW)
    call(summaryFS, "SetJustifyH", "LEFT")
  end

  local calFS = T.Text(rf, "small", "textMuted", "")
  if type(calFS) == "table" then
    call(calFS, "SetPoint", "TOPLEFT", rf, "TOPLEFT", 0, -(RULER_H + T.space.lg + T.space.xs))
    call(calFS, "SetWidth", contentW - CAL_BTN_W - T.space.sm)
    call(calFS, "SetJustifyH", "LEFT")
    call(calFS, "SetWordWrap", true)
  end

  local calBtn = T.Button(rf, "Open Calibration", {
    name = "MightiePackProofCalBtn",
    font = "small",
    style = "crimson",
    onClick = openCalibrationSettings,
  })
  if type(calBtn) == "table" then
    call(calBtn, "SetSize", CAL_BTN_W, T.space.lg)
    call(calBtn, "SetPoint", "TOPRIGHT", rf, "TOPRIGHT", 0, -(RULER_H + T.space.lg + T.space.xs))
    call(calBtn, "Hide")
  end

  rulerBlock = {
    frame = rf,
    bar = bar,
    zeroTick = zeroTick,
    marker = marker,
    summaryFS = summaryFS,
    calFS = calFS,
    calBtn = calBtn,
  }
  return rulerBlock
end

local function ensureContextTile(idx, parent, tileW)
  if type(contextTiles[idx]) == "table" then return contextTiles[idx] end
  local T = getTheme()
  local card = T.Panel(parent, { bg = "cardBg", edge = "cardLine" })
  if type(card) ~= "table" then return nil end
  call(card, "SetSize", tileW, TILE_H)

  local labelFS = T.Text(card, "small", "text", "")
  if type(labelFS) == "table" then
    call(labelFS, "SetPoint", "TOPLEFT", card, "TOPLEFT", T.space.xs + 2, -T.space.xs)
    call(labelFS, "SetPoint", "TOPRIGHT", card, "TOPRIGHT", -(T.space.xs + 2), -T.space.xs)
    call(labelFS, "SetJustifyH", "LEFT")
    call(labelFS, "SetWordWrap", false)
  end

  local verdictFS = T.Text(card, "small", "text", "")
  if type(verdictFS) == "table" then
    local verdictY = T.space.xs + 18
    call(verdictFS, "SetPoint", "TOPLEFT", card, "TOPLEFT", T.space.xs + 2, -verdictY)
    call(verdictFS, "SetPoint", "TOPRIGHT", card, "TOPRIGHT", -(T.space.xs + 2), -verdictY)
    call(verdictFS, "SetJustifyH", "LEFT")
    call(verdictFS, "SetWordWrap", true)
  end

  local flipFS = T.Text(card, "small", "warning", "Flips!")
  if type(flipFS) == "table" then
    call(flipFS, "SetPoint", "BOTTOMLEFT", card, "BOTTOMLEFT", T.space.xs + 2, T.space.xs)
    call(flipFS, "SetJustifyH", "LEFT")
    call(flipFS, "Hide")
  end

  contextTiles[idx] = {
    frame = card,
    labelFS = labelFS,
    verdictFS = verdictFS,
    flipFS = flipFS,
  }
  return contextTiles[idx]
end

local function formatChannelBreakdown(cb)
  if type(cb) ~= "table" then return nil end
  local terms = type(cb.terms) == "table" and cb.terms or cb
  local parts = {}
  local order = {
    { key = "melee", label = "Melee" },
    { key = "seal", label = "Seal" },
    { key = "judgement", label = "Judgement" },
    { key = "holystrike", label = "Holystrike" },
    { key = "spell", label = "Spell" },
  }
  for _, spec in ipairs(order) do
    local v = terms[spec.key]
    if safeNum(v) and math.abs(v) >= 0.0005 then
      parts[#parts + 1] = spec.label .. ": " .. formatSignedPct(v)
    end
  end
  if #parts == 0 then return nil end
  return "Channels: " .. table.concat(parts, " \194\183 ")
end

-- ── Lazy construction ─────────────────────────────────────────────────────
local function ensureFrame()
  if built and type(frame) == "table" then
    return frame
  end

  local T = getTheme()
  if type(T) ~= "table" then return nil end

  local parent = rawget(_G, "UIParent")
  frame = T.Panel(parent, {
    name = FRAME_NAME,
    bg = "windowBg",
    edge = "brassEdge",
  })
  if type(frame) ~= "table" then return nil end

  call(frame, "SetSize", PANEL_W, PANEL_H)
  call(frame, "SetFrameStrata", "DIALOG")
  call(frame, "SetToplevel", true)
  call(frame, "SetMovable", true)
  call(frame, "SetClampedToScreen", true)
  call(frame, "EnableMouse", true)
  if type(T.FiligreeCorners) == "function" then
    frame._filigree = T.FiligreeCorners(frame, "brassEdge", 12)
  end

  local db = rawget(_G, "MightiePackDB")
  local pos = type(db) == "table" and db.proofPos or nil
  if type(pos) == "table" and safeStr(pos.point) and safeNum(pos.x) and safeNum(pos.y) then
    call(frame, "SetPoint", pos.point, parent, pos.point, pos.x, pos.y)
  else
    call(frame, "SetPoint", "CENTER")
  end

  registerSpecialFrame()
  call(frame, "Hide")

  local pad = T.space.sm + T.space.xs
  local gap = T.space.sm
  local headerH = T.space.lg + T.space.sm

  -- 1. Header Bar (draggable handle)
  headerBar = T.Fill(frame, "panelBand", { edge = false })
  if type(headerBar) == "table" then
    call(headerBar, "SetHeight", headerH)
    call(headerBar, "SetPoint", "TOPLEFT", frame, "TOPLEFT", T.space.hair, -T.space.hair)
    call(headerBar, "SetPoint", "TOPRIGHT", frame, "TOPRIGHT", -T.space.hair, -T.space.hair)
    call(headerBar, "EnableMouse", true)
    call(headerBar, "RegisterForDrag", "LeftButton")
    call(headerBar, "SetScript", "OnDragStart", function()
      if not inCombat() then
        call(frame, "StartMoving")
      end
    end)
    call(headerBar, "SetScript", "OnDragStop", function()
      call(frame, "StopMovingOrSizing")
      savePosition()
    end)

    titleFS = T.Text(headerBar, "heading", "hearthCream", "Why? Proof Inspector")
    if type(titleFS) == "table" then
      if type(T.HeadingFont) == "function" then T.HeadingFont(titleFS) end
      call(titleFS, "SetPoint", "LEFT", headerBar, "LEFT", pad, 0)
      call(titleFS, "SetJustifyH", "LEFT")
    end

    closeBtn = T.Button(headerBar, "X", {
      name = FRAME_NAME .. "Close",
      font = "small",
      onClick = function() Panel.Hide() end,
    })
    if type(closeBtn) == "table" then
      call(closeBtn, "SetSize", T.space.lg, T.space.lg)
      call(closeBtn, "SetPoint", "RIGHT", headerBar, "RIGHT", -T.space.sm, 0)
    end

    local hRule = T.Rule(headerBar, "brassEdge")
    if type(hRule) == "table" then
      call(hRule, "SetPoint", "BOTTOMLEFT", headerBar, "BOTTOMLEFT", 0, 0)
      call(hRule, "SetPoint", "BOTTOMRIGHT", headerBar, "BOTTOMRIGHT", 0, 0)
    end
  end

  -- 2. Drag-Drop Compare Box (`dropSlot`, interactive Button)
  local dropTop = -(headerH + gap)
  dropSlot = T.Panel(frame, {
    name = FRAME_NAME .. "DropSlot",
    kind = "Button",
    bg = "cardBg",
    edge = "cardLine",
  })
  if type(dropSlot) == "table" then
    call(dropSlot, "SetHeight", DROP_H)
    call(dropSlot, "SetPoint", "TOPLEFT", frame, "TOPLEFT", pad, dropTop)
    call(dropSlot, "SetPoint", "TOPRIGHT", frame, "TOPRIGHT", -pad, dropTop)
    call(dropSlot, "EnableMouse", true)
    call(dropSlot, "RegisterForDrag", "LeftButton")

    itemIconBox, itemIconTex = T.IconFrame(dropSlot, nil, ICON_SIZE)
    if type(itemIconBox) == "table" then
      call(itemIconBox, "SetPoint", "LEFT", dropSlot, "LEFT", T.space.sm, 0)
      call(itemIconBox, "Hide")
    end

    emptyPromptFS = T.Text(dropSlot, "body", "textMuted", EMPTY_PROMPT)
    if type(emptyPromptFS) == "table" then
      call(emptyPromptFS, "SetPoint", "LEFT", dropSlot, "LEFT", pad, 0)
      call(emptyPromptFS, "SetPoint", "RIGHT", dropSlot, "RIGHT", -pad, 0)
      call(emptyPromptFS, "SetJustifyH", "CENTER")
      call(emptyPromptFS, "SetWordWrap", true)
    end

    switchSlotBtn = T.Button(dropSlot, "Switch", {
      name = FRAME_NAME .. "SwitchSlot",
      font = "small",
      onClick = function()
        local nextSlot = findNextDualSlot(currentProof)
        local pi = getPI()
        if nextSlot and currentProof and type(currentProof.item) == "table"
          and safeStr(currentProof.item.link)
          and type(pi) == "table" and type(pi.InspectLink) == "function" then
          pcall(pi.InspectLink, currentProof.item.link, {
            slotOverride = nextSlot.slot,
            source = "switch",
          })
        end
      end,
    })
    if type(switchSlotBtn) == "table" then
      call(switchSlotBtn, "SetSize", SWITCH_W, T.space.lg)
      call(switchSlotBtn, "SetPoint", "RIGHT", dropSlot, "RIGHT", -T.space.sm, 0)
      call(switchSlotBtn, "Hide")
    end

    local initialTextW = PANEL_W - pad * 2 - ICON_SIZE - T.space.sm * 3
    itemNameFS = T.Text(dropSlot, "body", "text", "")
    if type(itemNameFS) == "table" then
      call(itemNameFS, "SetPoint", "TOPLEFT", itemIconBox or dropSlot,
        itemIconBox and "TOPRIGHT" or "TOPLEFT", T.space.sm, 0)
      call(itemNameFS, "SetWidth", initialTextW)
      call(itemNameFS, "SetJustifyH", "LEFT")
      call(itemNameFS, "SetWordWrap", false)
      call(itemNameFS, "Hide")
    end

    wornFS = T.Text(dropSlot, "small", "textMuted", "")
    if type(wornFS) == "table" then
      call(wornFS, "SetPoint", "TOPLEFT", itemNameFS or dropSlot,
        itemNameFS and "BOTTOMLEFT" or "TOPLEFT", 0, -T.space.xs)
      call(wornFS, "SetWidth", initialTextW)
      call(wornFS, "SetJustifyH", "LEFT")
      call(wornFS, "SetWordWrap", false)
      call(wornFS, "Hide")
    end

    call(dropSlot, "SetScript", "OnReceiveDrag", handleDropFromCursor)
    call(dropSlot, "SetScript", "OnMouseUp", handleDropFromCursor)
    call(dropSlot, "SetScript", "OnEnter", function(self)
      local er, eg, eb, ea = T.R("cardLineHover")
      call(self, "SetBackdropBorderColor", er, eg, eb, ea)
      local link = currentProof and type(currentProof.item) == "table" and currentProof.item.link or nil
      if safeStr(link) then
        local gt = rawget(_G, "GameTooltip")
        if type(gt) == "table" then
          call(gt, "SetOwner", self, "ANCHOR_RIGHT")
          if type(gt.SetHyperlink) == "function" then
            pcall(gt.SetHyperlink, gt, link)
          end
          call(gt, "Show")
        end
      end
    end)
    call(dropSlot, "SetScript", "OnLeave", function(self)
      local er, eg, eb, ea = T.R("cardLine")
      call(self, "SetBackdropBorderColor", er, eg, eb, ea)
      if type(T.HideTooltip) == "function" then
        T.HideTooltip()
      end
    end)
  end

  -- 3. Verdict & Banner Strip
  local verdictTop = dropTop - DROP_H - gap
  verdictStrip = T.NewFrame("Frame", nil, frame)
  if type(verdictStrip) == "table" then
    call(verdictStrip, "SetPoint", "TOPLEFT", frame, "TOPLEFT", pad, verdictTop)
    call(verdictStrip, "SetPoint", "TOPRIGHT", frame, "TOPRIGHT", -pad, verdictTop)
    call(verdictStrip, "SetHeight", 46)

    verdictWordFS = T.Text(verdictStrip, "display", "text", "")
    if type(verdictWordFS) == "table" then
      if type(T.HeadingFont) == "function" then T.HeadingFont(verdictWordFS) end
      call(verdictWordFS, "SetPoint", "TOPLEFT", verdictStrip, "TOPLEFT", 0, 0)
      call(verdictWordFS, "SetJustifyH", "LEFT")
      call(verdictWordFS, "SetWordWrap", true)
    end

    marginBandFS = T.Text(verdictStrip, "body", "text", "")
    if type(marginBandFS) == "table" then
      call(marginBandFS, "SetPoint", "TOPRIGHT", verdictStrip, "TOPRIGHT", 0, -2)
      call(marginBandFS, "SetJustifyH", "RIGHT")
    end

    contextRoleFS = T.Text(verdictStrip, "small", "textMuted", "")
    if type(contextRoleFS) == "table" then
      call(contextRoleFS, "SetPoint", "TOPLEFT", verdictStrip, "TOPLEFT", 0, -T.space.lg)
      call(contextRoleFS, "SetPoint", "TOPRIGHT", verdictStrip, "TOPRIGHT", 0, -T.space.lg)
      call(contextRoleFS, "SetJustifyH", "LEFT")
      call(contextRoleFS, "SetWordWrap", false)
    end

    bannerBox = T.Panel(verdictStrip, { bg = "panelBand", edge = "ledgerTradeoff" })
    if type(bannerBox) == "table" then
      call(bannerBox, "SetHeight", T.space.lg)
      call(bannerBox, "SetPoint", "TOPLEFT", verdictStrip, "TOPLEFT", 0, -(T.space.lg + T.space.md + 2))
      call(bannerBox, "SetPoint", "TOPRIGHT", verdictStrip, "TOPRIGHT", 0, -(T.space.lg + T.space.md + 2))
      bannerTextFS = T.Text(bannerBox, "small", "hearthCream", "")
      if type(bannerTextFS) == "table" then
        call(bannerTextFS, "SetPoint", "LEFT", bannerBox, "LEFT", T.space.sm, 0)
        call(bannerTextFS, "SetPoint", "RIGHT", bannerBox, "RIGHT", -T.space.sm, 0)
        call(bannerTextFS, "SetJustifyH", "LEFT")
        call(bannerTextFS, "SetWordWrap", false)
      end
      call(bannerBox, "Hide")
    end
  end

  verdictRule = T.Rule(frame, "sectionRule")
  if type(verdictRule) == "table" then
    call(verdictRule, "SetPoint", "TOPLEFT", frame, "TOPLEFT", pad, -150)
    call(verdictRule, "SetPoint", "TOPRIGHT", frame, "TOPRIGHT", -pad, -150)
  end

  -- 4. Scrollable Content Body
  if type(T.ScrollList) == "function" then
    scrollList = T.ScrollList(frame, { step = T.space.lg })
  end
  scrollFrame = type(scrollList) == "table" and scrollList.frame or nil
  scrollChild = type(scrollList) == "table" and scrollList.child or nil
  if type(scrollFrame) == "table" then
    call(scrollFrame, "SetClipsChildren", true)
    call(scrollFrame, "SetPoint", "TOPLEFT", frame, "TOPLEFT", pad, -158)
    call(scrollFrame, "SetPoint", "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -pad, pad)
  end

  built = true

  -- Expose handles for inspection and unit tests
  frame.headerBar = headerBar
  frame.closeBtn = closeBtn
  frame.dropSlot = dropSlot
  frame.itemIconBox = itemIconBox
  frame.itemNameFS = itemNameFS
  frame.wornFS = wornFS
  frame.emptyPromptFS = emptyPromptFS
  frame.switchSlotBtn = switchSlotBtn
  frame.verdictStrip = verdictStrip
  frame.verdictWordFS = verdictWordFS
  frame.marginBandFS = marginBandFS
  frame.contextRoleFS = contextRoleFS
  frame.bannerBox = bannerBox
  frame.bannerText = bannerTextFS
  frame.scrollList = scrollList
  frame.scrollFrame = scrollFrame
  frame.scrollChild = scrollChild

  return frame
end

-- ── Rendering ─────────────────────────────────────────────────────────────
local function renderDropSlot(proof)
  local T = getTheme()
  if type(proof) ~= "table" then
    call(itemIconBox, "Hide")
    call(itemNameFS, "Hide")
    call(wornFS, "Hide")
    call(switchSlotBtn, "Hide")
    call(emptyPromptFS, "Show")
    return
  end

  call(emptyPromptFS, "Hide")
  local item = type(proof.item) == "table" and proof.item or {}
  local worn = type(proof.worn) == "table" and proof.worn or {}

  if type(itemIconBox) == "table" then
    local ic = item.icon
    if type(itemIconTex) == "table" then
      if not safeIsSecret(ic) and (safeNum(ic) or safeStr(ic)) then
        call(itemIconTex, "SetTexture", ic)
        call(itemIconTex, "Show")
      else
        call(itemIconTex, "Hide")
      end
    end
    call(itemIconBox, "Show")
  end

  local nextSlot = findNextDualSlot(proof)
  local hasSwitch = (nextSlot ~= nil)
  if type(switchSlotBtn) == "table" then
    if hasSwitch then
      local lbl = "Switch to " .. tostring(nextSlot.label or ("Slot " .. tostring(nextSlot.slot)))
      setButtonLabel(switchSlotBtn, lbl)
      call(switchSlotBtn, "Show")
    else
      call(switchSlotBtn, "Hide")
    end
  end

  local pad = T.space.sm + T.space.xs
  local textW = PANEL_W - pad * 2 - ICON_SIZE - T.space.sm * 3
    - (hasSwitch and (SWITCH_W + T.space.sm) or 0)

  if type(itemNameFS) == "table" then
    call(itemNameFS, "ClearAllPoints")
    call(itemNameFS, "SetPoint", "TOPLEFT", itemIconBox or dropSlot,
      itemIconBox and "TOPRIGHT" or "TOPLEFT", T.space.sm, 0)
    call(itemNameFS, "SetWidth", textW)
    local nameTxt = safeStr(item.name) and item.name
      or (safeStr(item.link) and item.link)
      or "Inspected Item"
    call(itemNameFS, "SetText", nameTxt)
    local qr, qg, qb, qa = qualityColorFromLink(item.link)
    if qr then
      call(itemNameFS, "SetTextColor", qr, qg, qb, qa or 1)
    else
      setTextToken(itemNameFS, "text")
    end
    call(itemNameFS, "Show")
  end

  if type(wornFS) == "table" then
    call(wornFS, "ClearAllPoints")
    call(wornFS, "SetPoint", "TOPLEFT", itemNameFS or dropSlot,
      itemNameFS and "BOTTOMLEFT" or "TOPLEFT", 0, -T.space.xs)
    call(wornFS, "SetWidth", textW)
    local wornTxt
    if safeStr(worn.name) then
      wornTxt = "vs Worn: " .. worn.name
    elseif safeStr(item.slotWord) then
      wornTxt = "Slot: " .. tostring(item.slotWord)
    else
      wornTxt = "vs Empty slot"
    end
    call(wornFS, "SetText", wornTxt)
    call(wornFS, "Show")
  end
end

local function renderVerdictAndBanner(proof)
  local T = getTheme()
  local pad = T.space.sm + T.space.xs
  local stripW = PANEL_W - pad * 2

  if type(proof) ~= "table" then
    if type(verdictWordFS) == "table" then
      call(verdictWordFS, "SetWidth", stripW)
      call(verdictWordFS, "SetText", "Ready to inspect")
      setTextToken(verdictWordFS, "textMuted")
    end
    if type(marginBandFS) == "table" then
      call(marginBandFS, "SetText", "")
    end
    if type(contextRoleFS) == "table" then
      call(contextRoleFS, "ClearAllPoints")
      call(contextRoleFS, "SetPoint", "TOPLEFT", verdictStrip, "TOPLEFT", 0, -T.space.lg)
      call(contextRoleFS, "SetPoint", "TOPRIGHT", verdictStrip, "TOPRIGHT", 0, -T.space.lg)
      call(contextRoleFS, "SetText", "No item selected")
    end
    if type(bannerBox) == "table" then
      call(bannerBox, "ClearAllPoints")
      call(bannerBox, "SetPoint", "TOPLEFT", verdictStrip, "TOPLEFT", 0, -(T.space.lg + T.space.md + 2))
      call(bannerBox, "SetPoint", "TOPRIGHT", verdictStrip, "TOPRIGHT", 0, -(T.space.lg + T.space.md + 2))
      call(bannerBox, "Hide")
    end
    if type(verdictRule) == "table" then
      call(verdictRule, "ClearAllPoints")
      call(verdictRule, "SetPoint", "TOPLEFT", frame, "TOPLEFT", pad, -150)
      call(verdictRule, "SetPoint", "TOPRIGHT", frame, "TOPRIGHT", -pad, -150)
    end
    if type(verdictStrip) == "table" then
      call(verdictStrip, "SetHeight", 46)
    end
    if type(scrollFrame) == "table" then
      call(scrollFrame, "ClearAllPoints")
      call(scrollFrame, "SetPoint", "TOPLEFT", frame, "TOPLEFT", pad, -158)
      call(scrollFrame, "SetPoint", "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -pad, pad)
    end
    return 158
  end

  local vWord = safeStr(proof.verdictWord) and proof.verdictWord or tostring(proof.verdict or "")
  local vTok = verdictToken(vWord, proof.mode)

  local hasMarginBand = (proof.mode == "MODEL" or proof.mode == "WEAPON_MODEL") and safeNum(proof.margin)
  local marginReserve = 0
  if type(marginBandFS) == "table" then
    if hasMarginBand then
      local mb = formatSignedPct(proof.margin) .. " (\194\177" .. formatAbsPct(proof.band or 0) .. " band)"
      call(marginBandFS, "SetText", mb)
      setTextToken(marginBandFS, vTok)
      local gw = 0
      if type(marginBandFS.GetStringWidth) == "function" then
        local okW, w = pcall(marginBandFS.GetStringWidth, marginBandFS)
        if okW and safeNum(w) and w > gw then gw = w end
      end
      if type(marginBandFS.GetWidth) == "function" then
        local okW, w = pcall(marginBandFS.GetWidth, marginBandFS)
        if okW and safeNum(w) and w > gw then gw = w end
      end
      marginReserve = math.max(144, math.ceil(gw)) + T.space.sm
    else
      call(marginBandFS, "SetText", "")
    end
  end

  local verdictW = (marginReserve > 0) and math.max(160, stripW - marginReserve) or stripW
  local verdictH = 0
  if type(verdictWordFS) == "table" then
    call(verdictWordFS, "SetWidth", verdictW)
    call(verdictWordFS, "SetText", vWord)
    setTextToken(verdictWordFS, vTok)
    local gotSH = 0
    if type(verdictWordFS.GetStringHeight) == "function" then
      local okH, h = pcall(verdictWordFS.GetStringHeight, verdictWordFS)
      if okH and safeNum(h) and h > 0 then gotSH = math.ceil(h) end
    end
    local gotH = 0
    if type(verdictWordFS.GetHeight) == "function" then
      local okH, h = pcall(verdictWordFS.GetHeight, verdictWordFS)
      if okH and safeNum(h) and h > 0 then gotH = math.ceil(h) end
    end
    verdictH = math.max(gotSH, gotH)
    if verdictH == 0 and #vWord > 0 then
      local charsPerLine = math.max(16, math.floor(verdictW / 8))
      local estLines = math.max(1, math.ceil(#vWord / charsPerLine))
      verdictH = estLines * (T.space.md + T.space.xs)
    end
  end

  local contextY = math.max(T.space.lg, verdictH + T.space.xs)
  local extraY = math.max(0, contextY - T.space.lg)

  if type(contextRoleFS) == "table" then
    local ctx = safeStr(proof.contextLabel) and proof.contextLabel or "Leveling"
    local role = safeStr(proof.roleLabel) and proof.roleLabel or "Character"
    call(contextRoleFS, "ClearAllPoints")
    call(contextRoleFS, "SetPoint", "TOPLEFT", verdictStrip, "TOPLEFT", 0, -contextY)
    call(contextRoleFS, "SetPoint", "TOPRIGHT", verdictStrip, "TOPRIGHT", 0, -contextY)
    call(contextRoleFS, "SetText", ctx .. " \194\183 " .. role)
  end

  local hasCombat = (proof.inCombatReadOnly == true)
  local hasHist = safeStr(proof.historicalNote)
  local showBanner = hasCombat or hasHist
  if type(bannerBox) == "table" and type(bannerTextFS) == "table" then
    local bannerY = T.space.lg + T.space.md + 2 + extraY
    call(bannerBox, "ClearAllPoints")
    call(bannerBox, "SetPoint", "TOPLEFT", verdictStrip, "TOPLEFT", 0, -bannerY)
    call(bannerBox, "SetPoint", "TOPRIGHT", verdictStrip, "TOPRIGHT", 0, -bannerY)
    if showBanner then
      local msg
      if hasCombat and hasHist then
        msg = COMBAT_BANNER .. " " .. proof.historicalNote
      elseif hasCombat then
        msg = COMBAT_BANNER
      else
        msg = proof.historicalNote
      end
      call(bannerTextFS, "SetText", msg)
      call(bannerBox, "Show")
    else
      call(bannerBox, "Hide")
    end
  end

  local ruleY = (showBanner and 178 or 150) + extraY
  local bodyTop = ruleY + T.space.sm
  if type(verdictStrip) == "table" then
    call(verdictStrip, "SetHeight", (showBanner and 68 or 46) + extraY)
  end
  if type(verdictRule) == "table" then
    call(verdictRule, "ClearAllPoints")
    call(verdictRule, "SetPoint", "TOPLEFT", frame, "TOPLEFT", pad, -ruleY)
    call(verdictRule, "SetPoint", "TOPRIGHT", frame, "TOPRIGHT", -pad, -ruleY)
  end
  if type(scrollFrame) == "table" then
    call(scrollFrame, "ClearAllPoints")
    call(scrollFrame, "SetPoint", "TOPLEFT", frame, "TOPLEFT", pad, -bodyTop)
    call(scrollFrame, "SetPoint", "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -pad, pad)
  end
  return bodyTop
end

local function renderTieBreakBlock(tb, addLine, T)
  if type(tb) ~= "table" then return end
  local TB = getTieBreak()
  local basis = type(tb.basis) == "table" and tb.basis or {}
  local heading = (basis.postAblation == true)
    and "Band Tie-Break (post-ablation)"
    or "Band Tie-Break"
  addLine(heading, "ledgerTradeoff", "body", 0)

  -- Winner summary line (direct read from tb — never re-derived)
  local detailLine = nil
  if type(TB) == "table" and type(TB.formatDetailLine) == "function" then
    local okD, d = pcall(TB.formatDetailLine, tb)
    if okD and safeStr(d) then detailLine = d end
  end
  if detailLine then
    addLine(detailLine, "text", "small", T.space.sm)
  else
    local wItem = safeStr(tb.winnerItem) and tb.winnerItem
      or ((tb.winner == "candidate") and "candidate" or "equipped item")
    local action = (tb.winner == "candidate") and ("lean: " .. wItem) or ("keep " .. wItem)
    addLine("Winner: " .. action, "text", "small", T.space.sm)
  end

  -- Rung-by-rung evaluation trace in exact order
  if type(tb.rungsEvaluated) == "table" then
    for i, entry in ipairs(tb.rungsEvaluated) do
      if type(entry) == "table" then
        local label = RUNG_LABELS[entry.rung] or tostring(entry.rung or "rung")
        local status = safeStr(entry.status) and entry.status or "evaluated"
        local note = safeStr(entry.note) and (": " .. entry.note) or ""
        local tok = (status == "decided") and "text" or "textMuted"
        addLine(string.format("%d. %s [%s]%s", i, label, status, note), tok, "small", T.space.sm)
      end
    end
  end

  -- Unmeasured-leg caveat when measuredOnly == true
  if basis.measuredOnly == true then
    local caveat = nil
    if type(TB) == "table" and type(TB.formatCaveat) == "function" then
      local okC, c = pcall(TB.formatCaveat, tb)
      if okC and safeStr(c) then caveat = c end
    end
    if not caveat then
      local loser = safeStr(tb.loserItem) and tb.loserItem or "other item"
      local legs = type(basis.unmeasuredLegs) == "table" and basis.unmeasuredLegs or {}
      local legTxt = (#legs > 0) and table.concat(legs, ", ") or "effect"
      caveat = "measured stats only \226\128\148 " .. loser .. " has unmeasured " .. legTxt
    end
    addLine("Caveat: " .. caveat, "warning", "small", T.space.sm)
  end

  -- Calibration nudge naming exact leg(s) and whether it favors the losing item
  if type(tb.calibrationNudge) == "table" then
    local cn = tb.calibrationNudge
    local legs = type(cn.legs) == "table" and cn.legs or {}
    local legList = (#legs > 0) and table.concat(legs, ", ")
      or (safeStr(cn.primaryLeg) and cn.primaryLeg or "character scaling")
    local suffix = (cn.favorsLoser == true) and " (favors losing item)" or ""
    addLine("Calibration nudge: Calibrate " .. legList .. " to confirm" .. suffix, "accent", "small", T.space.sm)
  end
end

local function renderBody(proof, bodyTop)
  local T = getTheme()
  local parent = scrollChild or frame
  local pad = T.space.sm + T.space.xs
  local gutter = (type(T.size) == "table" and safeNum(T.size.scrollCueGutter)) and T.size.scrollCueGutter or 12
  local contentW = (PANEL_W - pad * 2) - gutter
  lastRenderedW = contentW

  resetBodyPools()

  local secIdx, barIdx, txtIdx = 0, 0, 0
  local y = 0

  local function addSection(title)
    secIdx = secIdx + 1
    local _, nextY = acquireSection(secIdx, parent, title, y, contentW)
    y = nextY
  end

  local function addLine(text, colorTok, fontTok, indent)
    txtIdx = txtIdx + 1
    local _, nextY = acquireTextLine(txtIdx, parent, text, colorTok, fontTok, y, contentW, indent)
    y = nextY
  end

  if type(proof) ~= "table" then
    addLine("Pick up an item from your bags and drop it into the box above, hover an item and use /mp why, or click Why? on any Touchstone row.", "textMuted", "small", 0)
  elseif proof.mode == "MODEL" or proof.mode == "WEAPON_MODEL" then
    -- Section 1: WHAT DROVE THE SCORE
    addSection("WHAT DROVE THE SCORE")
    local bars = type(proof.bars) == "table" and proof.bars or {}
    local maxAbs = 0
    for _, b in ipairs(bars) do
      if type(b) == "table" and safeNum(b.margin) then
        local a = math.abs(b.margin)
        if a > maxAbs then maxAbs = a end
      end
    end

    if #bars > 0 then
      for _, b in ipairs(bars) do
        if type(b) == "table" then
          barIdx = barIdx + 1
          local _, nextY = acquireBarRow(barIdx, parent, b, maxAbs, y, contentW)
          y = nextY
        end
      end
    else
      addLine("No modeled stat differences on this slot.", "textMuted", "small", 0)
    end

    -- The worn side's readable enchant was inside the bars just above: say
    -- so (snapshot.wornEnchant -> proof.wornEnchantLine; nil on every pair
    -- without one, so those panels render exactly as before).
    if type(proof.wornEnchantLine) == "string" and proof.wornEnchantLine ~= "" then
      addLine(proof.wornEnchantLine, "textMuted", "small", 0)
    end

    if type(proof.unmeasured) == "table" and #proof.unmeasured > 0 then
      addLine("Not counted here: " .. table.concat(proof.unmeasured, ", "), "textMuted", "small", 0)
    end

    local chLine = formatChannelBreakdown(proof.channelBreakdown)
    if chLine then
      addLine(chLine, "textMuted", "small", 0)
    end

    if type(proof.tankTracks) == "table" then
      local tt = proof.tankTracks
      local dec = tostring(tt.decidingTrack or "survival")
      addLine("Posture: " .. tostring(tt.posture or "balanced")
        .. (safeStr(tt.postureReason) and (" \226\128\148 " .. tt.postureReason) or ""), "accent", "small", 0)
      if type(tt.survival) == "table" then
        local sTag = (dec == "survival") and " [Deciding]" or ""
        local sDrv = safeStr(tt.survival.driving) and (" \194\183 " .. tt.survival.driving) or ""
        addLine(string.format("Survival%s: %s (\194\177%s band)%s",
          sTag, formatSignedPct(tt.survival.margin), formatAbsPct(tt.survival.band or 0), sDrv),
          (dec == "survival") and "text" or "textMuted", "small", T.space.sm)
        if safeStr(tt.survival.hp5Note) then
          addLine("HP5: " .. tt.survival.hp5Note, "textMuted", "small", T.space.sm)
        end
      end
      if type(tt.threat) == "table" then
        local tTag = (dec == "threat") and " [Deciding]" or ""
        local tDrv = safeStr(tt.threat.driving) and (" \194\183 " .. tt.threat.driving) or ""
        addLine(string.format("Threat%s: %s (\194\177%s band)%s",
          tTag, formatSignedPct(tt.threat.margin), formatAbsPct(tt.threat.band or 0), tDrv),
          (dec == "threat") and "text" or "textMuted", "small", T.space.sm)
        if safeStr(tt.threat.declaredNote) then
          addLine(tt.threat.declaredNote, "textMuted", "small", T.space.sm)
        end
      end
    end

    y = y + T.space.sm

    -- Section 2: HOW CLEAR IS THE CALL? (Uncertainty Ruler)
    addSection("HOW CLEAR IS THE CALL?")
    local rb = ensureRulerBlock(parent, contentW)
    if type(rb) == "table" then
      call(rb.frame, "ClearAllPoints")
      call(rb.frame, "SetPoint", "TOPLEFT", parent, "TOPLEFT", 0, -y)

      local gate = type(proof.gate) == "table" and proof.gate or {}
      local bandVal = safeNum(proof.band) and proof.band or 0
      local lossFloor = safeNum(gate.lossFloor) and gate.lossFloor or -bandVal
      local gainFloor = safeNum(gate.gainFloor) and gate.gainFloor or math.max(bandVal, 0.005)
      local marginVal = safeNum(proof.margin) and proof.margin or 0

      local span = math.max(math.abs(lossFloor), math.abs(gainFloor), math.abs(marginVal), 0.01) * 1.15
      local function toFrac(v)
        return clamp(0.5 + 0.5 * (v / span), 0, 1)
      end
      local fLoss = toFrac(lossFloor)
      local fGain = toFrac(gainFloor)
      local fMargin = toFrac(marginVal)

      if type(rb.bar) == "table" and type(rb.bar.SetFill) == "function" then
        rb.bar:SetFill(1, 0, fLoss)
        rb.bar:SetFill(2, fLoss, math.max(0.01, fGain - fLoss))
        rb.bar:SetFill(3, fGain, math.max(0, 1 - fGain))
      end
      if type(rb.marker) == "table" and type(rb.bar) == "table" and type(rb.bar.cavity) == "table" then
        local px = math.floor(RULER_W * fMargin) - 1
        px = clamp(px, 1, RULER_W - 3)
        call(rb.marker, "ClearAllPoints")
        call(rb.marker, "SetPoint", "LEFT", rb.bar.cavity, "LEFT", px, 0)
      end

      local summaryTop = RULER_H + T.space.sm + 2
      local summaryH = 0
      if type(rb.summaryFS) == "table" then
        local rSum = string.format("Loss < %s | Band %s <= score <= %s | Gain > %s | Score %s",
          formatSignedPct(lossFloor), formatSignedPct(lossFloor),
          formatSignedPct(gainFloor), formatSignedPct(gainFloor),
          formatSignedPct(marginVal))
        call(rb.summaryFS, "SetText", rSum)
        if type(rb.summaryFS.GetHeight) == "function" then
          local okSH, sh = pcall(rb.summaryFS.GetHeight, rb.summaryFS)
          if okSH and safeNum(sh) then summaryH = math.ceil(sh) end
        end
      end

      local rulerTopToCal = math.max(RULER_H + T.space.lg + T.space.xs,
        summaryTop + summaryH + T.space.xs)
      local cal = type(proof.calibration) == "table" and proof.calibration or nil
      local calTextH = 0
      if type(rb.calFS) == "table" then
        local calMsg = (cal and safeStr(cal.text)) and cal.text or ""
        local showBtn = (cal ~= nil and cal.canOpenSettings == true)
        call(rb.calFS, "ClearAllPoints")
        call(rb.calFS, "SetPoint", "TOPLEFT", rb.frame, "TOPLEFT", 0, -rulerTopToCal)
        call(rb.calFS, "SetWidth", showBtn and (contentW - CAL_BTN_W - T.space.sm) or contentW)
        call(rb.calFS, "SetText", calMsg)
        if type(rb.calFS.GetHeight) == "function" then
          local okH, h = pcall(rb.calFS.GetHeight, rb.calFS)
          if okH and safeNum(h) then calTextH = math.ceil(h) end
        end
      end
      if type(rb.calBtn) == "table" then
        call(rb.calBtn, "ClearAllPoints")
        call(rb.calBtn, "SetPoint", "TOPRIGHT", rb.frame, "TOPRIGHT", 0, -rulerTopToCal)
        if cal and cal.canOpenSettings == true then
          call(rb.calBtn, "Show")
        else
          call(rb.calBtn, "Hide")
        end
      end

      local rulerH = math.max(RULER_MIN_H, rulerTopToCal + calTextH + T.space.sm)
      call(rb.frame, "SetSize", contentW, rulerH)
      call(rb.frame, "Show")
      y = y + rulerH + T.space.xs
    end

    if type(proof.tieBreak) == "table" then
      renderTieBreakBlock(proof.tieBreak, addLine, T)
      y = y + T.space.xs
    end

    -- Section 3: WOULD CONTEXT CHANGE IT? (Context Strip)
    local strip = type(proof.contextStrip) == "table" and proof.contextStrip or {}
    if #strip > 0 then
      addSection("WOULD CONTEXT CHANGE IT?")
      local tileGap = T.space.sm
      local tileW = math.floor((contentW - tileGap * 2) / 3)
      for i = 1, math.min(3, #strip) do
        local entry = strip[i]
        local tile = ensureContextTile(i, parent, tileW)
        if type(tile) == "table" and type(entry) == "table" then
          local tx = (i - 1) * (tileW + tileGap)
          call(tile.frame, "ClearAllPoints")
          call(tile.frame, "SetPoint", "TOPLEFT", parent, "TOPLEFT", tx, -y)
          call(tile.frame, "SetSize", tileW, TILE_H)

          local isActive = (entry.key == proof.contextKey)
          local er, eg, eb, ea = T.R(isActive and "cardLineHover" or "cardLine")
          call(tile.frame, "SetBackdropBorderColor", er, eg, eb, ea)

          if type(tile.labelFS) == "table" then
            local lbl = tostring(entry.label or entry.key or "")
            if isActive then lbl = lbl .. " (Active)" end
            call(tile.labelFS, "SetText", lbl)
            setTextToken(tile.labelFS, isActive and "accent" or "text")
          end
          if type(tile.verdictFS) == "table" then
            local vTxt = tostring(entry.verdictWord or "") .. " (" .. formatSignedPct(entry.margin) .. ")"
            call(tile.verdictFS, "SetText", vTxt)
            setTextToken(tile.verdictFS, verdictToken(entry.verdictWord, proof.mode))
          end
          if type(tile.flipFS) == "table" then
            if entry.flipped == true then
              call(tile.flipFS, "Show")
            else
              call(tile.flipFS, "Hide")
            end
          end
          call(tile.frame, "Show")
        end
      end
      y = y + TILE_H + T.space.sm
    end

    -- EVIDENCE & CONFIDENCE: appended after the Context Strip when the
    -- strip renders; when the strip is empty this section takes the
    -- strip's place — its index is positional, not fixed at 4.
    local ev = type(proof.evidence) == "table" and proof.evidence or nil
    if ev ~= nil and not ev.isRefusal and safeStr(ev.tier) then
      addSection("EVIDENCE & CONFIDENCE")
      local tierTok = (ev.tier == "high" and "ledgerUpgrade")
        or (ev.tier == "low" and "danger")
        or "ledgerTradeoff"
      local tierText = "Confidence: " .. tostring(ev.tierLabel or ev.tier)
      if type(ev.reasons) == "table" and #ev.reasons > 0 then
        tierText = tierText .. " \226\128\148 " .. table.concat(ev.reasons, "; ")
      elseif ev.tier == "high" then
        local ts = ev.traitStatus
        local scannedTalents = type(ts) == "table" and ts.state ~= "none_consumed"
          and (#(ts.scanned or {}) > 0 or #(ts.explicit or {}) > 0)
        tierText = tierText .. " \226\128\148 Calibrated model"
          .. (scannedTalents and " with scanned talents" or "")
      end
      addLine(tierText, tierTok, "small", 0)
      local srcLine = "Source: " .. tostring(ev.source or "Unknown")
      if safeStr(ev.date) then srcLine = srcLine .. " (" .. ev.date .. ")" end
      if safeStr(ev.stampNote) then srcLine = srcLine .. " \194\183 " .. ev.stampNote end
      addLine(srcLine, "textMuted", "small", 0)
      if safeStr(ev.guideSource) then
        local gLine = "Guide: " .. ev.guideSource
        if safeStr(ev.guideDate) then gLine = gLine .. " (" .. ev.guideDate .. ")" end
        addLine(gLine, "textMuted", "small", 0)
      end
      if type(ev.traitStatus) == "table" then
        local ts = ev.traitStatus
        if type(ts.missingLabels) == "table" and #ts.missingLabels > 0 then
          addLine("Talents missing (template assumed): " .. table.concat(ts.missingLabels, ", "), "warning", "small", 0)
        elseif type(ts.rankZero) == "table" and #ts.rankZero > 0 then
          addLine("Talents scanned at rank 0: " .. table.concat(ts.rankZero, ", "), "textMuted", "small", 0)
        end
      end
      if type(ev.disagreement) == "table" and safeStr(ev.disagreement.summary) then
        addLine("Guide note: " .. ev.disagreement.summary, "warning", "small", 0)
        if safeStr(ev.disagreement.detail) then
          addLine(ev.disagreement.detail, "textMuted", "small", T.space.sm)
        end
      elseif safeStr(ev.caveat) then
        addLine("Note: " .. ev.caveat, "textMuted", "small", 0)
      end
      y = y + T.space.xs
    end
  elseif proof.mode == "ORDER" then
    local ladder = type(proof.ladder) == "table" and proof.ladder or {}
    addSection("WHY PRIORITY LADDER RAN")
    addLine(safeStr(ladder.fallbackWhy) and ladder.fallbackWhy or "Evaluated by stat priority order.", "text", "small", 0)
    y = y + T.space.sm

    addSection("STAT PRIORITY & CHANGES")
    if type(ladder.order) == "table" and #ladder.order > 0 then
      addLine("Order: " .. table.concat(ladder.order, " > "), "accent", "small", 0)
    end
    if type(ladder.gains) == "table" and #ladder.gains > 0 then
      for _, g in ipairs(ladder.gains) do
        if type(g) == "table" then
          addLine("+" .. formatAmount(g.amount) .. " " .. tostring(g.label or g.word or ""), "ledgerUpgrade", "small", T.space.sm)
        end
      end
    end
    if type(ladder.losses) == "table" and #ladder.losses > 0 then
      for _, l in ipairs(ladder.losses) do
        if type(l) == "table" then
          addLine("-" .. formatAmount(l.amount) .. " " .. tostring(l.label or l.word or ""), "danger", "small", T.space.sm)
        end
      end
    end
    if type(ladder.rules) == "table" and #ladder.rules > 0 then
      for _, r in ipairs(ladder.rules) do
        if safeStr(r) then
          addLine("\226\128\162 " .. r, "textMuted", "small", T.space.sm)
        end
      end
    end
    if type(proof.tieBreak) == "table" then
      y = y + T.space.xs
      renderTieBreakBlock(proof.tieBreak, addLine, T)
    end
    local ev = type(proof.evidence) == "table" and proof.evidence or nil
    if ev ~= nil and not ev.isRefusal and safeStr(ev.tier) then
      y = y + T.space.xs
      addSection("EVIDENCE & CONFIDENCE")
      local tierTok = (ev.tier == "high" and "ledgerUpgrade")
        or (ev.tier == "low" and "danger")
        or "ledgerTradeoff"
      local tierText = "Confidence: " .. tostring(ev.tierLabel or ev.tier)
      if type(ev.reasons) == "table" and #ev.reasons > 0 then
        tierText = tierText .. " \226\128\148 " .. table.concat(ev.reasons, "; ")
      end
      addLine(tierText, tierTok, "small", 0)
      local srcLine = "Source: " .. tostring(ev.source or "Unknown")
      if safeStr(ev.date) then srcLine = srcLine .. " (" .. ev.date .. ")" end
      addLine(srcLine, "textMuted", "small", 0)
      if safeStr(ev.caveat) then
        addLine("Note: " .. ev.caveat, "textMuted", "small", 0)
      end
      y = y + T.space.xs
    end
  else
    -- REFUSAL mode (UNKNOWN / BLOCKED)
    local ref = type(proof.refusal) == "table" and proof.refusal or {}
    addSection("WHY TOUCHSTONE STOPPED")
    addLine(safeStr(ref.headline) and ref.headline or "Can't judge this item", "warning", "body", 0)
    addLine(safeStr(ref.gateReason) and ref.gateReason or (safeStr(proof.reason) and proof.reason or "Unmodeled item effect."), "text", "small", 0)
    y = y + T.space.sm

    addSection("STATS TOUCHSTONE DID READ")
    if type(ref.parsedStats) == "table" and #ref.parsedStats > 0 then
      for _, statLine in ipairs(ref.parsedStats) do
        if safeStr(statLine) then
          addLine("\226\128\162 " .. statLine, "textMuted", "small", T.space.sm)
        end
      end
    else
      addLine("No readable combat stats on this item.", "textMuted", "small", 0)
    end
  end

  if type(scrollList) == "table" then
    scrollList:SetContent(contentW, y)
    local viewH = PANEL_H - bodyTop - pad
    if type(scrollFrame) == "table" and type(scrollFrame.GetHeight) == "function" then
      local okH, h = pcall(scrollFrame.GetHeight, scrollFrame)
      if okH and safeNum(h) and h > 40 then viewH = h end
    end
    scrollList:SetRange(math.max(0, y - viewH))
    scrollList:SetOffset(0)
  end
end

-- ── Public API ────────────────────────────────────────────────────────────
function Panel.Show(proof)
  local f = ensureFrame()
  if type(f) ~= "table" then return nil end

  currentProof = (type(proof) == "table") and proof or nil
  renderDropSlot(currentProof)
  local bodyTop = renderVerdictAndBanner(currentProof)
  renderBody(currentProof, bodyTop)

  call(f, "Show")
  if type(f.Raise) == "function" then pcall(f.Raise, f) end
  return f
end

function Panel.Hide()
  if type(frame) == "table" then
    call(frame, "Hide")
  end
  local T = getTheme()
  if type(T) == "table" and type(T.HideTooltip) == "function" then
    T.HideTooltip()
  end
end

function Panel.IsShown()
  return isShown(frame)
end

function Panel.Toggle()
  if Panel.IsShown() then
    Panel.Hide()
    return false
  end
  local pi = getPI()
  local last = (type(pi) == "table" and type(pi.LastProof) == "function") and pi.LastProof() or nil
  Panel.Show(last)
  return true
end

function Panel.GetFrame()
  return frame
end

function Panel._GetState()
  return {
    built = built,
    shown = Panel.IsShown(),
    proof = currentProof,
    contentW = lastRenderedW,
    sections = sectionPool,
    bars = barPool,
    texts = textPool,
    ruler = rulerBlock,
    contextTiles = contextTiles,
  }
end

-- Auto-register with ProofInspector Core if already loaded
do
  local pi = getPI()
  if type(pi) == "table" and type(pi.SetPanelHandler) == "function" then
    pi.SetPanelHandler(Panel.Show)
  end
end

return Panel
