-- MightiePack / Window / HearthTab — Adventurer's Hearth Home Dashboard (Phase 5 PR #2).
--
-- Hosted inside the Touchstone content column whenever the sidebar's "Home"
-- entry is selected (`W._packPage == "home"`). Built strictly from Theme.lua
-- tokens and pack-owned Media/*.tga assets (`hearth-scene.tga`, `crest.tga`,
-- `filigree-corner.tga`, `bar-fill.tga`) with zero inline colour literals and
-- zero vendored-file edits.

local _, pkg = ...

local W = pkg.Window
local T = pkg.Theme
local H = pkg.Hearth

local TAB = {}
if type(W) == "table" then W.HearthTab = TAB end

local PORTRAIT_W = 236
local BODY_H = 444
local TILE_H = 46
local PROF_H = 88
local SUG_H = 144
local SUG_ROW_H = 34
local PLANNER_H = 104
local PLANNER_ROW_H = 20
local PLANNER_ROW_GAP = 2
local PLANNER_DOT = "\194\183"
local PLANNER_CHECK = "\226\156\147"

local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function safeStr(v)
  if safeIsSecret(v) or type(v) ~= "string" or v == "" then return nil end
  return v
end

local function call(obj, name, ...)
  local f = type(obj) == "table" and obj[name]
  if type(f) ~= "function" then return false end
  local ok, r = pcall(f, obj, ...)
  if not ok then return false end
  return true, r
end

-- Combat read (S4-01): delegates to the pack's one fail-closed helper,
-- pkg.InCombat (Core.lua). The local body below answers only when Core.lua
-- never loaded (a bare spec harness); it keeps the same fail-closed
-- polarity -- a throwing read counts as combat.
local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn)
  if not ok or res then return true end
  return false
end

local function setTextColor(fs, token)
  if type(fs) ~= "table" or type(T) ~= "table" then return end
  local r, g, b, a = T.R(token)
  call(fs, "SetTextColor", r, g, b, a)
end

local function paintPanelHover(btn, hover)
  if type(btn) ~= "table" or type(T) ~= "table" then return end
  local br, bg, bb, ba = T.R(hover and "cardBgHover" or "cardBg")
  call(btn, "SetBackdropColor", br, bg, bb, ba)
  local er, eg, eb, ea = T.R(hover and "cardLineHover" or "cardLine")
  call(btn, "SetBackdropBorderColor", er, eg, eb, ea)
end

local function fmtNum(n)
  local XO = pkg.XpOverlay
  if type(XO) == "table" and type(XO.FormatNumber) == "function" then
    local ok, s = pcall(XO.FormatNumber, n)
    if ok and type(s) == "string" then return s end
  end
  return tostring(math.floor(tonumber(n) or 0))
end

local panel, titleFS, subFS
local portraitBox, portraitScene, modelFrame, rotateFS
local loadedModelFrame -- the model frame that has had its SetUnit (audit A-22)
local rightCol, charNameFS, charMetaFS, charGuildFS
local xpMetaFS, xpCavity, xpFill, xpTurnIn
local xpBarW
local tiles = {}
local profPanel, profEmptyFS
local profSlots = {}
local profChips = {}
local sugPanel
local sugHeaderFS
local sugRows = {}
local lastRightW = 480
local plannerPanel, plannerHeaderFS, plannerCalBtn, plannerProbeBtn
local plannerRows = {}
local plannerEmptyFS, plannerRefusedBtn, plannerRefusedFS
local plannerRefusedList = {}
local plannerCurrentMilestone = nil

local function showSimpleTooltip(owner, title, lines)
  if type(owner) ~= "table" then return end
  local gt = rawget(_G, "GameTooltip")
  if type(gt) ~= "table" then return end
  call(gt, "SetOwner", owner, "ANCHOR_RIGHT")
  call(gt, "ClearLines")
  local hr, hg, hb = T.R("hearthCream")
  call(gt, "SetText", title or "", hr, hg, hb)
  if type(lines) == "table" then
    for _, ln in ipairs(lines) do
      if type(ln) == "table" and type(ln.text) == "string" and ln.text ~= "" then
        local lr, lg, lb = T.R(ln.color or "textMuted")
        call(gt, "AddLine", ln.text, lr, lg, lb, ln.wrap == true)
      end
    end
  end
  call(gt, "Show")
end

local function hideTooltip()
  if type(T) == "table" and type(T.HideTooltip) == "function" then
    T.HideTooltip()
    return
  end
  local gt = rawget(_G, "GameTooltip")
  if type(gt) == "table" then call(gt, "Hide") end
end

local function showPlannerRowTooltip(owner, row)
  if type(owner) ~= "table" or type(row) ~= "table" or safeIsSecret(row) then return end
  local gt = rawget(_G, "GameTooltip")
  if type(gt) ~= "table" then return end
  call(gt, "SetOwner", owner, "ANCHOR_RIGHT")
  call(gt, "ClearLines")

  local link = safeStr(row.link)
  if row.isGap ~= true and link and type(gt.SetHyperlink) == "function" then
    pcall(gt.SetHyperlink, gt, link)
    local effort = safeStr(row.effortText)
    if effort then
      local mr, mg, mb = T.R("textMuted")
      call(gt, "AddLine", effort, mr, mg, mb)
    end
    local gain = safeStr(row.gainText)
    if gain then
      local sr, sg, sb = T.R("success")
      call(gt, "AddLine", gain, sr, sg, sb)
    end
    local detail = safeStr(row.detail)
    if detail then
      local mr, mg, mb = T.R("textMuted")
      call(gt, "AddLine", detail, mr, mg, mb, true)
    end
    local badge = safeStr(row.milestoneBadge) or safeStr(row.badge)
    if badge then
      local ar, ag, ab = T.R("accent")
      call(gt, "AddLine", badge, ar, ag, ab)
    end
  else
    local hr, hg, hb = T.R("hearthCream")
    local mr, mg, mb = T.R("textMuted")
    call(gt, "SetText", safeStr(row.name) or "Gear Lead", hr, hg, hb)
    local detail = safeStr(row.detail) or safeStr(row.gainText) or safeStr(row.reason)
    if detail then call(gt, "AddLine", detail, mr, mg, mb, true) end
    local hint = (row.isGap == true) and "Click to open lead" or (safeStr(row.effortText) or "Click to open")
    call(gt, "AddLine", hint, mr, mg, mb)
  end
  call(gt, "Show")
end

local function attachModel(parent)
  if type(CreateFrame) ~= "function" or type(parent) ~= "table" then return nil end
  local ok, m = pcall(CreateFrame, "PlayerModel", nil, parent)
  if not ok or type(m) ~= "table" then return nil end
  -- Anchor lower inside the hearth frame so the character's boots rest on
  -- the cabin floorboards rather than floating in mid-air.
  call(m, "SetPoint", "TOPLEFT", parent, "TOPLEFT", T.space.xs, -52)
  call(m, "SetPoint", "BOTTOMRIGHT", parent, "BOTTOMRIGHT", -T.space.xs, T.space.md)
  call(m, "EnableMouse", true)
  local state = { dragging = false, lastX = 0, facing = 0 }
  -- The drag spin's OnUpdate exists only during a drag (audit A-23):
  -- installed on mouse-down, cleared when the drag ends — the pattern
  -- the Marks driver already follows — instead of living on the model
  -- for as long as Home does, early-returning on every frame.
  local function stopDrag()
    state.dragging = false
    call(m, "SetScript", "OnUpdate", nil)
  end
  local function dragTick(self)
    if not state.dragging or type(GetCursorPosition) ~= "function" then return end
    local isBtnDown = rawget(_G, "IsMouseButtonDown")
    if type(isBtnDown) == "function" then
      local okD, down = pcall(isBtnDown, "LeftButton")
      if okD and not down then
        stopDrag()
        return
      end
    end
    local okX, x = pcall(GetCursorPosition)
    if okX and type(x) == "number" then
      local dx = x - state.lastX
      state.lastX = x
      state.facing = state.facing + dx * 0.012
      call(self, "SetFacing", state.facing)
    end
  end
  call(m, "SetScript", "OnMouseDown", function(_, button)
    if button == "LeftButton" and type(GetCursorPosition) == "function" then
      local okX, x = pcall(GetCursorPosition)
      if okX and type(x) == "number" then
        state.dragging = true
        state.lastX = x
        call(m, "SetScript", "OnUpdate", dragTick)
      end
    end
  end)
  call(m, "SetScript", "OnMouseUp", stopDrag)
  call(m, "SetScript", "OnHide", stopDrag)
  m._hearthState = state
  return m
end

local function ensurePanel()
  if type(panel) == "table" then return panel end
  if type(W) ~= "table" or type(T) ~= "table" then return nil end
  local host = W.hosts and W.hosts.touchstone
  if type(host) ~= "table" then return nil end

  local p = T.NewFrame("Frame", "MightiePackHearthPanel", host)
  if type(p) ~= "table" then return nil end
  call(p, "SetAllPoints", host)
  call(p, "Hide")

  local contentW = 728
  if type(p.GetWidth) == "function" then
    local okW, pw = pcall(p.GetWidth, p)
    if okW and type(pw) == "number" and pw > 360 then contentW = pw end
  end
  local rightX = PORTRAIT_W + T.space.sm + T.space.xs
  local rightW = math.max(300, contentW - rightX)
  lastRightW = rightW

  -- ── Header row (kit: T.PageHeader, audit Qwen-V3) ─────────────────────
  -- Out of combat, TAB.Refresh rebuilds fresh automatically; during
  -- combat it preserves the last-good cached snapshot instead.
  local hdr = T.PageHeader(p, {
    title = "Welcome back", titleColor = "hearthCream",
    sub = "Your character, gear health & turn-in haul at a glance",
    onRefresh = function() TAB.Refresh() end,
  })
  titleFS, subFS = hdr.title, hdr.sub
  local bodyTop = hdr.bodyTop

  -- ── Left column: framed cabin fireplace backdrop + live 3D PlayerModel ──
  portraitBox = T.Panel(p, { bg = "barCavity", edge = "brassEdge" })
  if type(portraitBox) == "table" then
    call(portraitBox, "SetSize", PORTRAIT_W, BODY_H)
    call(portraitBox, "SetPoint", "TOPLEFT", p, "TOPLEFT", 0, -bodyTop)
    if type(T.FiligreeCorners) == "function" then
      portraitBox._filigree = T.FiligreeCorners(portraitBox, "brassEdge", 14)
    end
    if type(portraitBox.CreateTexture) == "function" and type(T.MediaPath) == "function" then
      local okS, scene = pcall(portraitBox.CreateTexture, portraitBox, nil, "BACKGROUND", nil, 2)
      if okS and type(scene) == "table" then
        call(scene, "SetAllPoints", portraitBox)
        call(scene, "SetTexture", T.MediaPath(T.media.hearthScene))
        portraitScene = scene
      end
    end
    modelFrame = attachModel(portraitBox)
    rotateFS = T.Text(portraitBox, "small", "textMuted", "Drag to rotate")
    if type(rotateFS) == "table" then
      call(rotateFS, "SetPoint", "BOTTOM", portraitBox, "BOTTOM", 0, T.space.sm)
    end
  end

  -- ── Right column ────────────────────────────────────────────────────────
  rightCol = T.NewFrame("Frame", nil, p)
  if type(rightCol) == "table" then
    call(rightCol, "SetSize", rightW, BODY_H)
    call(rightCol, "SetPoint", "TOPLEFT", p, "TOPLEFT", rightX, -bodyTop)
  end
  local colHost = rightCol or p

  -- Subtle crest watermark in top-right of character block
  if type(colHost.CreateTexture) == "function" and type(T.MediaPath) == "function" then
    local okWm, wm = pcall(colHost.CreateTexture, colHost, nil, "BACKGROUND", nil, 3)
    if okWm and type(wm) == "table" then
      call(wm, "SetSize", 44, 44)
      call(wm, "SetPoint", "TOPRIGHT", colHost, "TOPRIGHT", 0, 0)
      call(wm, "SetTexture", T.MediaPath(T.media.crest))
      call(wm, "SetAlpha", T.alpha.watermark)
    end
  end

  -- Character identity
  charNameFS = T.Text(colHost, "display", "hearthCream", "Adventurer")
  if type(charNameFS) == "table" then
    call(charNameFS, "SetPoint", "TOPLEFT", colHost, "TOPLEFT", 0, 0)
  end
  charMetaFS = T.Text(colHost, "small", "text", "")
  if type(charMetaFS) == "table" then
    call(charMetaFS, "SetPoint", "TOPLEFT", colHost, "TOPLEFT", 0, -22)
  end
  charGuildFS = T.Text(colHost, "quiet", "textDim", "")
  if type(charGuildFS) == "table" then
    call(charGuildFS, "SetPoint", "TOPLEFT", colHost, "TOPLEFT", 0, -37)
  end

  -- Experience + Turn-in XP bar
  local xpTop = 56
  local xpLbl = T.Text(colHost, "quiet", "accent", "EXPERIENCE")
  if type(xpLbl) == "table" then
    call(xpLbl, "SetPoint", "TOPLEFT", colHost, "TOPLEFT", 0, -xpTop)
  end
  xpMetaFS = T.Text(colHost, "small", "textMuted", "")
  if type(xpMetaFS) == "table" then
    call(xpMetaFS, "SetPoint", "TOPRIGHT", colHost, "TOPRIGHT", 0, -xpTop)
  end
  -- The bar is the kit's now (audit A-04): T.Bar builds the cavity
  -- and both fill segments; Refresh states them as fractions.
  if type(T.Bar) == "function" then
    xpBarW = T.Bar(colHost, { width = rightW, height = 14,
      fills = { "accentDim", "xpSegment" } })
  end
  if type(xpBarW) == "table" then
    xpCavity = xpBarW.cavity
    call(xpCavity, "SetPoint", "TOPLEFT", colHost, "TOPLEFT", 0, -(xpTop + 16))
    xpFill = xpBarW.fills[1]
    xpTurnIn = xpBarW.fills[2]
  end

  -- 4 Stat Tiles (2 x 2)
  local tilesTop = 96
  local tileGap = T.space.sm
  local tileW = math.floor((rightW - tileGap) / 2)
  local tileTex = type(T.tex) == "table" and T.tex or {}
    local tileSpecs = {
    { key = "gold",     label = "GOLD",           icon = tileTex.tileGold },
    { key = "radar",    label = "GEAR RADAR",     icon = tileTex.tileRadar, nav = "radar" },
    { key = "bags",     label = "BAG SPACE",      icon = tileTex.tileBags },
    { key = "upgrades", label = "QUEST UPGRADES", icon = tileTex.tileUpgrades,  nav = "upgrades" },
  }
  for i, spec in ipairs(tileSpecs) do
    local col = (i - 1) % 2
    local row = math.floor((i - 1) / 2)
    local box = T.Panel(colHost, { kind = "Button", bg = "cardBg", edge = "cardLine" })
    if type(box) == "table" then
      call(box, "SetSize", tileW, TILE_H)
      call(box, "SetPoint", "TOPLEFT", colHost, "TOPLEFT",
        col * (tileW + tileGap), -(tilesTop + row * (TILE_H + tileGap)))
      if type(T.FiligreeCorners) == "function" then
        box._filigree = T.FiligreeCorners(box, "brassEdge", 10)
      end
      local textX = T.space.sm
      if type(T.IconFrame) == "function" then
        local ibox = T.IconFrame(box, spec.icon, 28)
        if type(ibox) == "table" then
          call(ibox, "SetPoint", "LEFT", box, "LEFT", T.space.sm, 0)
          textX = T.space.sm + 28 + T.space.sm
        end
      end
      local lbl = T.Text(box, "quiet", "accent", spec.label)
      if type(lbl) == "table" then
        call(lbl, "SetPoint", "TOPLEFT", box, "TOPLEFT", textX, -T.space.xs - 2)
      end
      local val = T.Text(box, "body", "text", "—")
      if type(val) == "table" then
        call(val, "SetPoint", "BOTTOMLEFT", box, "BOTTOMLEFT", textX, T.space.xs + 2)
      end
      local navKey = spec.nav
      if navKey then
        call(box, "SetScript", "OnClick", function()
          if type(W.SelectNav) == "function" then pcall(W.SelectNav, navKey) end
        end)
        call(box, "SetScript", "OnEnter", function(self) paintPanelHover(self, true) end)
        call(box, "SetScript", "OnLeave", function(self) paintPanelHover(self, false) end)
      end
      tiles[spec.key] = { frame = box, label = lbl, value = val }
    end
  end

  -- Professions Panel (2 x 2)
  local profTop = tilesTop + (TILE_H * 2) + tileGap + T.space.sm
  profPanel = T.Panel(colHost, { bg = "cardBg", edge = "cardLine" })
  if type(profPanel) == "table" then
    call(profPanel, "SetSize", rightW, PROF_H)
    call(profPanel, "SetPoint", "TOPLEFT", colHost, "TOPLEFT", 0, -profTop)
    if type(T.FiligreeCorners) == "function" then
      profPanel._filigree = T.FiligreeCorners(profPanel, "brassEdge", 10)
    end
    local pHdr = T.Text(profPanel, "quiet", "accent", "PROFESSIONS")
    if type(pHdr) == "table" then
      call(pHdr, "SetPoint", "TOPLEFT", profPanel, "TOPLEFT", T.space.sm, -T.space.xs - 2)
    end
    profEmptyFS = T.Text(profPanel, "small", "textMuted", "No professions learned yet.")
    if type(profEmptyFS) == "table" then
      call(profEmptyFS, "SetPoint", "TOPLEFT", profPanel, "TOPLEFT", T.space.sm, -32)
      call(profEmptyFS, "Hide")
    end
    local slotW = math.floor((rightW - T.space.sm * 3) / 2)
    local barW = math.max(40, slotW - 26)
    for i = 1, 2 do
      local col = (i - 1) % 2
      local row = math.floor((i - 1) / 2)
      local slot = T.NewFrame("Frame", nil, profPanel)
      if type(slot) == "table" then
        call(slot, "SetSize", slotW, 26)
        call(slot, "SetPoint", "TOPLEFT", profPanel, "TOPLEFT",
          T.space.sm + col * (slotW + T.space.sm), -(24 + row * 30))
        call(slot, "Hide")
        local itex = nil
        if type(T.IconFrame) == "function" then
          local ibox
          ibox, itex = T.IconFrame(slot, nil, 20)
          if type(ibox) == "table" then call(ibox, "SetPoint", "LEFT", slot, "LEFT", 0, 0) end
        end
        local nameFS = T.Text(slot, "small", "text", "")
        if type(nameFS) == "table" then
          call(nameFS, "SetPoint", "TOPLEFT", slot, "TOPLEFT", 26, -1)
        end
        local rankFS = T.Text(slot, "quiet", "textMuted", "")
        if type(rankFS) == "table" then
          call(rankFS, "SetPoint", "TOPRIGHT", slot, "TOPRIGHT", 0, -1)
        end
        local pbar = nil
        if type(T.Bar) == "function" then
          pbar = T.Bar(slot, { width = barW, height = 6,
            fills = { "xpSegment" } })
        end
        if type(pbar) == "table" then
          call(pbar.cavity, "SetPoint", "BOTTOMLEFT", slot, "BOTTOMLEFT", 26, 2)
        end
        profSlots[i] = {
          frame = slot, iconTex = itex, name = nameFS, rank = rankFS,
          bar = pbar,
        }
      end
    end
    -- Secondary chips (audit V6): icon, name and rank on one compact
    -- frame, no bar. Built hidden; Refresh sizes and places them on
    -- the row under the primaries (or the top row, when a character
    -- has no primaries), sharing the width between however many
    -- secondaries the character actually has.
    for i = 1, 5 do
      local chip = T.NewFrame("Frame", nil, profPanel)
      if type(chip) == "table" then
        call(chip, "Hide")
        local itex = nil
        if type(T.IconFrame) == "function" then
          local ibox
          ibox, itex = T.IconFrame(chip, nil, 20)
          if type(ibox) == "table" then call(ibox, "SetPoint", "LEFT", chip, "LEFT", 0, 0) end
        end
        local nameFS = T.Text(chip, "small", "text", "")
        if type(nameFS) == "table" then
          call(nameFS, "SetPoint", "TOPLEFT", chip, "TOPLEFT", 26, -1)
          call(nameFS, "SetPoint", "TOPRIGHT", chip, "TOPRIGHT", -2, -1)
          call(nameFS, "SetJustifyH", "LEFT")
          call(nameFS, "SetWordWrap", false)
        end
        local rankFS = T.Text(chip, "quiet", "textMuted", "")
        if type(rankFS) == "table" then
          call(rankFS, "SetPoint", "BOTTOMLEFT", chip, "BOTTOMLEFT", 26, 3)
        end
        profChips[i] = { frame = chip, iconTex = itex, name = nameFS, rank = rankFS }
      end
    end
  end

  -- Co-Pilot Suggestions Panel
  local sugTop = profTop + PROF_H + T.space.sm
  sugPanel = T.Panel(colHost, { bg = "cardBg", edge = "cardLine" })
  if type(sugPanel) == "table" then
    call(sugPanel, "SetSize", rightW, SUG_H)
    call(sugPanel, "SetPoint", "TOPLEFT", colHost, "TOPLEFT", 0, -sugTop)
    if type(T.FiligreeCorners) == "function" then
      sugPanel._filigree = T.FiligreeCorners(sugPanel, "brassEdge", 10)
    end
    sugHeaderFS = T.Text(sugPanel, "quiet", "accent", "CO-PILOT SUGGESTIONS")
    if type(sugHeaderFS) == "table" then
      call(sugHeaderFS, "SetPoint", "TOPLEFT", sugPanel, "TOPLEFT", T.space.sm, -T.space.xs - 2)
    end
    local rowW = rightW - T.space.sm * 2
    for i = 1, 3 do
      local rowBtn = T.Panel(sugPanel, { kind = "Button", bg = "cardBg", edge = "hairline" })
      if type(rowBtn) == "table" then
        call(rowBtn, "SetSize", rowW, SUG_ROW_H)
        call(rowBtn, "SetPoint", "TOPLEFT", sugPanel, "TOPLEFT",
          T.space.sm, -(24 + (i - 1) * (SUG_ROW_H + T.space.xs)))
        call(rowBtn, "Hide")
        local itex = nil
        if type(T.IconFrame) == "function" then
          local ibox
          ibox, itex = T.IconFrame(rowBtn, nil, 24)
          if type(ibox) == "table" then call(ibox, "SetPoint", "LEFT", rowBtn, "LEFT", T.space.xs, 0) end
        end
        local rTitle = T.Text(rowBtn, "small", "hearthCream", "")
        if type(rTitle) == "table" then
          call(rTitle, "SetPoint", "TOPLEFT", rowBtn, "TOPLEFT", 34, -3)
          call(rTitle, "SetPoint", "RIGHT", rowBtn, "RIGHT", -20, 0)
          call(rTitle, "SetJustifyH", "LEFT")
          call(rTitle, "SetWordWrap", false)
        end
        local rDetail = T.Text(rowBtn, "quiet", "textMuted", "")
        if type(rDetail) == "table" then
          call(rDetail, "SetPoint", "BOTTOMLEFT", rowBtn, "BOTTOMLEFT", 34, 3)
          call(rDetail, "SetPoint", "RIGHT", rowBtn, "RIGHT", -20, 0)
          call(rDetail, "SetJustifyH", "LEFT")
          call(rDetail, "SetWordWrap", false)
        end
        local chev = T.Text(rowBtn, "body", "accent", ">")
        if type(chev) == "table" then
          call(chev, "SetPoint", "RIGHT", rowBtn, "RIGHT", -T.space.xs - 2, 0)
        end
        local entry = {
          btn = rowBtn, iconTex = itex, title = rTitle, detail = rDetail,
          chev = chev, suggestion = nil, hovered = false,
        }
        call(rowBtn, "SetScript", "OnEnter", function(self)
          entry.hovered = true
          paintPanelHover(self, true)
        end)
        call(rowBtn, "SetScript", "OnLeave", function(self)
          entry.hovered = false
          paintPanelHover(self, false)
        end)
        call(rowBtn, "SetScript", "OnClick", function()
          local sug = entry.suggestion
          if type(sug) ~= "table" then return end
          if sug.action == "forager" and type(sug.material) == "string" then
            local FG = pkg.Forager
            if type(FG) == "table" and type(FG.OpenLookup) == "function" then
              pcall(FG.OpenLookup, sug.material)
            end
          elseif sug.action == "radar" and type(W.SelectNav) == "function" then
            pcall(W.SelectNav, "radar")
          elseif sug.action == "upgrades" and type(W.SelectNav) == "function" then
            pcall(W.SelectNav, "upgrades")
          end
        end)
        sugRows[i] = entry
      end
    end
  end

  -- ── Full-Character Upgrade Planner Bottom Band (728 x 104) ──────────────
  plannerPanel = T.Panel(p, { bg = "cardBg", edge = "brassEdge" })
  if type(plannerPanel) == "table" then
    call(plannerPanel, "SetSize", contentW, PLANNER_H)
    call(plannerPanel, "SetPoint", "TOPLEFT", p, "TOPLEFT", 0, -(bodyTop + BODY_H + T.space.sm))
    if type(T.FiligreeCorners) == "function" then
      plannerPanel._filigree = T.FiligreeCorners(plannerPanel, "brassEdge", 10)
    end

    plannerCalBtn = T.Button(plannerPanel, "Cal", {
      font = "quiet",
      onClick = function()
        if type(W) == "table" and type(W.SelectTab) == "function" then
          pcall(W.SelectTab, "settings")
        end
      end,
      onEnter = function(self)
        local ms = plannerCurrentMilestone
        local detail = (type(ms) == "table" and safeStr(ms.calDetail))
          or "Open Pack Settings -> Calibration"
        showSimpleTooltip(self, "Truth Layer Calibration", {
          { text = detail, color = "text", wrap = true },
        })
      end,
      onLeave = function() hideTooltip() end,
    })
    if type(plannerCalBtn) == "table" then
      call(plannerCalBtn, "SetSize", 52, 18)
      call(plannerCalBtn, "SetPoint", "TOPRIGHT", plannerPanel, "TOPRIGHT", -T.space.sm, -2)
    end

    plannerProbeBtn = T.Button(plannerPanel, "Probe Quests", {
      font = "quiet",
      onClick = function()
        if inCombat() then
          if type(pkg.Print) == "function" then
            pkg.Print("Cannot probe quest log while in combat.")
          end
          return
        end
        local PL = pkg.Planner
        if type(PL) == "table" and type(PL.ProbeQuestLogAPI) == "function" then
          local ok, probe, err = pcall(PL.ProbeQuestLogAPI)
          if ok and type(probe) == "table" and type(pkg.Print) == "function"
            and type(probe.summary) == "string" then
            pkg.Print(probe.summary)
          elseif not ok and type(pkg.Print) == "function" then
            pkg.Print("Quest probe failed: " .. tostring(probe))
          elseif err and type(pkg.Print) == "function" then
            pkg.Print("Quest probe: " .. tostring(err))
          end
        end
        TAB.Refresh()
      end,
      onEnter = function(self)
        showSimpleTooltip(self, "Verify Quest-Log Routing", {
          {
            text = "Verify 16001 quest-log reward routing (unlocks in-progress quest upgrades)",
            color = "textMuted",
            wrap = true,
          },
        })
      end,
      onLeave = function() hideTooltip() end,
    })
    if type(plannerProbeBtn) == "table" then
      call(plannerProbeBtn, "SetSize", 92, 18)
      if type(plannerCalBtn) == "table" then
        call(plannerProbeBtn, "SetPoint", "RIGHT", plannerCalBtn, "LEFT", -T.space.xs, 0)
      else
        call(plannerProbeBtn, "SetPoint", "TOPRIGHT", plannerPanel, "TOPRIGHT", -T.space.sm, -2)
      end
      call(plannerProbeBtn, "Hide")
    end

    plannerHeaderFS = T.Text(plannerPanel, "quiet", "accent", "ROAD AHEAD")
    if type(plannerHeaderFS) == "table" then
      call(plannerHeaderFS, "SetPoint", "TOPLEFT", plannerPanel, "TOPLEFT", T.space.sm, -T.space.xs)
      if type(plannerProbeBtn) == "table" then
        call(plannerHeaderFS, "SetPoint", "RIGHT", plannerProbeBtn, "LEFT", -T.space.xs, 0)
      elseif type(plannerCalBtn) == "table" then
        call(plannerHeaderFS, "SetPoint", "RIGHT", plannerCalBtn, "LEFT", -T.space.xs, 0)
      end
      call(plannerHeaderFS, "SetJustifyH", "LEFT")
      call(plannerHeaderFS, "SetWordWrap", false)
    end

    local plannerRowW = contentW - T.space.sm * 2
    for i = 1, 3 do
      local rowBtn = T.Panel(plannerPanel, { kind = "Button", bg = "cardBg", edge = "hairline" })
      if type(rowBtn) == "table" then
        call(rowBtn, "SetSize", plannerRowW, PLANNER_ROW_H)
        call(rowBtn, "SetPoint", "TOPLEFT", plannerPanel, "TOPLEFT",
          T.space.sm, -(22 + (i - 1) * (PLANNER_ROW_H + PLANNER_ROW_GAP)))
        call(rowBtn, "Hide")

        local rankFS = T.Text(rowBtn, "quiet", "textMuted", "")
        if type(rankFS) == "table" then
          call(rankFS, "SetPoint", "LEFT", rowBtn, "LEFT", T.space.xs, 0)
        end

        local ibox, itex = nil, nil
        if type(T.IconFrame) == "function" then
          ibox, itex = T.IconFrame(rowBtn, nil, 16)
          if type(ibox) == "table" then
            call(ibox, "SetPoint", "LEFT", rowBtn, "LEFT", 20, 0)
          end
        end

        local nameFS = T.Text(rowBtn, "small", "hearthCream", "")
        if type(nameFS) == "table" then
          call(nameFS, "SetPoint", "LEFT", rowBtn, "LEFT", 42, 0)
          call(nameFS, "SetPoint", "RIGHT", rowBtn, "LEFT", 276, 0)
          call(nameFS, "SetJustifyH", "LEFT")
          call(nameFS, "SetWordWrap", false)
        end

        local gainFS = T.Text(rowBtn, "small", "success", "")
        if type(gainFS) == "table" then
          call(gainFS, "SetPoint", "LEFT", rowBtn, "LEFT", 280, 0)
          call(gainFS, "SetPoint", "RIGHT", rowBtn, "RIGHT", -160, 0)
          call(gainFS, "SetJustifyH", "LEFT")
          call(gainFS, "SetWordWrap", false)
        end

        local effortFS = T.Text(rowBtn, "quiet", "accent", "")
        if type(effortFS) == "table" then
          call(effortFS, "SetPoint", "RIGHT", rowBtn, "RIGHT", -20, 0)
          call(effortFS, "SetJustifyH", "RIGHT")
          call(effortFS, "SetWordWrap", false)
        end

        local chevFS = T.Text(rowBtn, "small", "accent", ">")
        if type(chevFS) == "table" then
          call(chevFS, "SetPoint", "RIGHT", rowBtn, "RIGHT", -T.space.xs, 0)
        end

        local whyBtn = nil
        if type(T.Button) == "function" then
          whyBtn = T.Button(rowBtn, "Why?", {
            font = "small",
            textColor = "accent",
            onEnter = function(self)
              local gt = rawget(_G, "GameTooltip")
              if type(gt) ~= "table" then return end
              call(gt, "SetOwner", self, "ANCHOR_RIGHT")
              call(gt, "ClearLines")
              local ar, ag, ab = T.R("accent")
              local mr, mg, mb = T.R("textMuted")
              call(gt, "SetText", "Why? Proof", ar, ag, ab)
              call(gt, "AddLine", "Inspect how Touchstone judged this item.", mr, mg, mb, true)
              call(gt, "Show")
            end,
            onLeave = function()
              hideTooltip()
            end,
          })
          if type(whyBtn) == "table" then
            call(whyBtn, "SetSize", 34, 16)
            call(whyBtn, "SetPoint", "RIGHT", rowBtn, "RIGHT", -18, 0)
            call(whyBtn, "Hide")
          end
        end

        local entry = {
          btn = rowBtn,
          rankFS = rankFS,
          iconBox = ibox,
          iconTex = itex,
          nameFS = nameFS,
          gainFS = gainFS,
          effortFS = effortFS,
          chevFS = chevFS,
          whyBtn = whyBtn,
          data = nil,
          hovered = false,
        }
        if type(whyBtn) == "table" then
          call(whyBtn, "SetScript", "OnClick", function()
            if type(entry.data) ~= "table" or entry.data.isGap == true then return end
            local link = safeStr(entry.data.link)
            if not link then return end
            local PI = pkg.ProofInspector or rawget(_G, "MightiePackProofInspector")
            if type(PI) == "table" and type(PI.InspectLink) == "function" then
              pcall(PI.InspectLink, link, {
                source = "planner",
                slotOverride = entry.data.slot,
              })
            end
          end)
        end
        call(rowBtn, "SetScript", "OnEnter", function(self)
          entry.hovered = true
          paintPanelHover(self, true)
          showPlannerRowTooltip(self, entry.data)
        end)
        call(rowBtn, "SetScript", "OnLeave", function(self)
          entry.hovered = false
          paintPanelHover(self, false)
          hideTooltip()
        end)
        call(rowBtn, "SetScript", "OnClick", function()
          if type(entry.data) ~= "table" then return end
          local PL = pkg.Planner
          if type(PL) == "table" and type(PL.ExecuteAction) == "function" then
            pcall(PL.ExecuteAction, entry.data)
          end
        end)
        plannerRows[i] = entry
      end
    end

    plannerEmptyFS = T.Text(plannerPanel, "small", "textMuted",
      "All gear slots current \226\128\148 scan the Auction House or check quests for next upgrades.")
    if type(plannerEmptyFS) == "table" then
      call(plannerEmptyFS, "SetPoint", "CENTER", plannerPanel, "CENTER", 0, -4)
      call(plannerEmptyFS, "Hide")
    end

    plannerRefusedBtn = T.NewFrame("Button", nil, plannerPanel)
    if type(plannerRefusedBtn) == "table" then
      call(plannerRefusedBtn, "EnableMouse", true)
      call(plannerRefusedBtn, "SetSize", plannerRowW, 14)
      call(plannerRefusedBtn, "SetPoint", "BOTTOMLEFT", plannerPanel, "BOTTOMLEFT", T.space.sm, 2)
      plannerRefusedFS = T.Text(plannerRefusedBtn, "quiet", "textDim", "")
      if type(plannerRefusedFS) == "table" then
        call(plannerRefusedFS, "SetPoint", "LEFT", plannerRefusedBtn, "LEFT", 0, 0)
        call(plannerRefusedFS, "SetPoint", "RIGHT", plannerRefusedBtn, "RIGHT", 0, 0)
        call(plannerRefusedFS, "SetJustifyH", "LEFT")
        call(plannerRefusedFS, "SetWordWrap", false)
      end
      call(plannerRefusedBtn, "SetScript", "OnEnter", function(self)
        if type(plannerRefusedList) ~= "table" or #plannerRefusedList == 0 then return end
        local lines = {}
        local cap = math.min(8, #plannerRefusedList)
        for idx = 1, cap do
          local ref = plannerRefusedList[idx]
          if type(ref) == "table" then
            local rName = safeStr(ref.name) or "Item"
            local rRoute = safeStr(ref.route) or "unknown"
            local rReason = safeStr(ref.reason) or "Refused by judge"
            lines[#lines + 1] = {
              text = ("%s (%s): %s"):format(rName, rRoute, rReason),
              color = "textMuted",
              wrap = true,
            }
          end
        end
        if #plannerRefusedList > cap then
          lines[#lines + 1] = {
            text = ("+%d more"):format(#plannerRefusedList - cap),
            color = "textDim",
          }
        end
        showSimpleTooltip(self, "Skipped by Judge", lines)
      end)
      call(plannerRefusedBtn, "SetScript", "OnLeave", function() hideTooltip() end)
      call(plannerRefusedBtn, "SetScript", "OnClick", function() end)
      call(plannerRefusedBtn, "Hide")
    end
  end

  -- Cache `panel` only after all child widgets finish constructing cleanly.
  panel = p
  TAB.panel = p
  TAB.titleFS = titleFS
  TAB.subFS = subFS
  TAB.portraitBox = portraitBox
  TAB.portraitScene = portraitScene
  TAB.model = modelFrame
  TAB.charNameFS = charNameFS
  TAB.charMetaFS = charMetaFS
  TAB.xpBar = { cavity = xpCavity, fill = xpFill, turnIn = xpTurnIn, meta = xpMetaFS }
  TAB.tiles = tiles
  TAB.profSlots = profSlots
  TAB.profChips = profChips
  TAB.sugHeader = sugHeaderFS
  TAB.suggestionRows = sugRows
  TAB.plannerPanel = plannerPanel
  TAB.plannerHeader = plannerHeaderFS
  TAB.plannerCalBtn = plannerCalBtn
  TAB.plannerProbeBtn = plannerProbeBtn
  TAB.plannerRows = plannerRows
  TAB.plannerEmpty = plannerEmptyFS
  TAB.plannerRefusedBtn = plannerRefusedBtn
  TAB.plannerRefusedFS = plannerRefusedFS
  return p
end

--- Repaint the Adventurer's Hearth panel from the live (or cached in-combat) snapshot.
function TAB.Refresh(snapshotOverride, modelStale)
  local p = ensurePanel()
  if type(p) ~= "table" then return false end
  local snap = type(snapshotOverride) == "table" and snapshotOverride
    or (type(H) == "table" and type(H.Snapshot) == "function" and H.Snapshot())
    or nil
  if type(snap) ~= "table" then return false end

  -- Refresh the 3D PlayerModel out of combat, and only when it is stale
  -- (audit A-22): this frame's first load, a fresh Show, or an equipment /
  -- model change the event driver flagged. Money, bag and quest refreshes
  -- repaint text only — a SetUnit on every one of those re-read the whole
  -- equipment visual and restarted the idle animation for nothing.
  if type(modelFrame) == "table" then
    local inC = inCombat()
    if not inC and (modelStale == true or loadedModelFrame ~= modelFrame) then
      call(modelFrame, "SetUnit", "player", false, true)
      loadedModelFrame = modelFrame
      -- The reload is spent: clear the driver's stale flag here, at the
      -- moment of the spend (audit A-22 review), not in the driver's
      -- flush — a flag raised while Home was closed must not survive
      -- this reload and buy a second one on the next flush.
      if type(H) == "table" then H._modelStale = false end
      if type(modelFrame._hearthState) == "table" then
        call(modelFrame, "SetFacing", modelFrame._hearthState.facing or 0)
      end
    end
  end

  -- Character header + class color (through the theme's one sanctioned
  -- class-colour read, audit A-09). The header states only what the
  -- snapshot established (audit F12 + C21, completed on Ara's catch):
  -- an unread name is "name unknown", an unread level "level unknown",
  -- an unread class "class unknown" — never a placeholder or a
  -- fabricated L1. The probe line (Modules/Hearth/Core.lua) speaks the
  -- same words. Since M1 the snapshot itself leaves an unread name and
  -- level nil (it used to default to "Adventurer" and 1), so these
  -- branches are reachable on a REAL snapshot and not only on a crafted
  -- one; nothing in the suggestion path reads either field.
  call(charNameFS, "SetText", tostring(snap.name or "name unknown"))
  local cr, cg, cb
  if type(T.ClassColor) == "function" then cr, cg, cb = T.ClassColor(snap.classToken) end
  if type(cr) == "number" then
    call(charNameFS, "SetTextColor", cr, cg, cb, 1)
  else
    setTextColor(charNameFS, "hearthCream")
  end

  local levelPart = (type(snap.level) == "number")
    and ("Level " .. snap.level) or "level unknown"
  local classPart = snap.className or snap.classToken or "class unknown"
  local metaParts = { levelPart .. " " .. tostring(classPart) }
  if type(snap.zone) == "string" and snap.zone ~= "" then metaParts[#metaParts + 1] = snap.zone end
  call(charMetaFS, "SetText", table.concat(metaParts, " · "))

  local subParts = {}
  if type(snap.guild) == "string" and snap.guild ~= "" then
    subParts[#subParts + 1] = "<" .. snap.guild .. ">"
  end
  if type(snap.offSpec) == "string" and snap.offSpec ~= "" then
    subParts[#subParts + 1] = "Off-spec: " .. snap.offSpec
  end
  call(charGuildFS, "SetText", table.concat(subParts, " · "))

  -- Experience + Turn-in XP bar
  local xp = type(snap.xp) == "table" and snap.xp or {}
  local cur, max = tonumber(xp.cur) or 0, tonumber(xp.max) or 0
  local rested = tonumber(xp.rested) or 0
  local turnIn = tonumber(xp.turnInXP) or 0
  if max > 0 then
    local pct = math.floor((cur / max) * 100 + 0.5)
    local xpStr = ("%d%% · %s / %s"):format(pct, fmtNum(cur), fmtNum(max))
    if turnIn > 0 then xpStr = xpStr .. (" (+%s turn-ins)"):format(fmtNum(turnIn)) end
    if rested > 0 then
      local restPct = math.floor((rested / max) * 100 + 0.5)
      if restPct > 0 then xpStr = xpStr .. (" · rested %d%%"):format(restPct) end
    end
    call(xpMetaFS, "SetText", xpStr)
    local curFrac = math.max(0, math.min(1, cur / max))
    local endFrac = math.max(curFrac, math.min(1, (cur + turnIn) / max))
    if type(xpBarW) == "table" then
      xpBarW:SetFill(1, 0, curFrac)
      xpBarW:SetFill(2, curFrac, endFrac - curFrac)
    end
  else
    call(xpMetaFS, "SetText", "Max level")
    if type(xpBarW) == "table" then
      xpBarW:SetFill(1, 0, 1)
      xpBarW:SetFill(2, 0, 0)
    end
  end

  -- 4 Stat Tiles
  if tiles.gold and tiles.gold.value then
    local mStr = (type(H) == "table" and type(H.FormatMoneyIcons) == "function")
      and H.FormatMoneyIcons(snap.money or 0) or tostring(snap.money or 0)
    call(tiles.gold.value, "SetText", mStr)
  end
  if tiles.radar and tiles.radar.value then
    local r = type(snap.radar) == "table" and snap.radar or nil
    if r then
      local urgent = (r.emptyCount or 0) + (r.wrongArmorCount or 0)
      local txt = ("ilvl %.1f"):format(r.avgIlvl or 0)
      if urgent > 0 then txt = txt .. (" · %d urgent"):format(urgent) end
      call(tiles.radar.value, "SetText", txt)
      setTextColor(tiles.radar.value, urgent > 0 and "warning" or "text")
    else
      call(tiles.radar.value, "SetText", "Open Radar")
      setTextColor(tiles.radar.value, "textMuted")
    end
  end
  if tiles.bags and tiles.bags.value then
    local b = type(snap.bags) == "table" and snap.bags or { free = 0, total = 0 }
    if (b.total or 0) > 0 then
      call(tiles.bags.value, "SetText", ("%d / %d free"):format(b.free or 0, b.total or 0))
      setTextColor(tiles.bags.value, (b.free or 0) <= 4 and "warning" or "text")
    else
      call(tiles.bags.value, "SetText", "—")
      setTextColor(tiles.bags.value, "textMuted")
    end
  end
  if tiles.upgrades and tiles.upgrades.value then
    local ups = type(xp.upgrades) == "table" and xp.upgrades or {}
    if #ups > 0 then
      call(tiles.upgrades.value, "SetText", ("%d ready to turn in"):format(#ups))
      setTextColor(tiles.upgrades.value, "success")
    else
      call(tiles.upgrades.value, "SetText", "None waiting")
      setTextColor(tiles.upgrades.value, "textMuted")
    end
  end

  -- Professions (audit V6): primaries keep the full slots on the top
  -- row; secondaries ride the chip row beneath them (or the top row
  -- when there are no primaries). Every trained profession shows —
  -- the old paint indexed four slots and the read capped at four, so
  -- a fifth profession simply did not exist on this page.
  local profs = type(snap.profs) == "table" and snap.profs or {}
  if type(profEmptyFS) == "table" then
    if #profs == 0 then call(profEmptyFS, "Show") else call(profEmptyFS, "Hide") end
  end
  local nPrim, nSec = 0, 0
  for _, pr in ipairs(profs) do
    if type(pr) == "table" and pr.primary then nPrim = nPrim + 1 else nSec = nSec + 1 end
  end
  local chipW = 0
  if nSec > 0 then
    chipW = math.floor((lastRightW - T.space.sm * 2 - T.space.xs * (nSec - 1)) / nSec)
  end
  local chipTop = (nPrim > 0) and 54 or 24
  local pi, ci = 0, 0
  for _, pr in ipairs(profs) do
    if type(pr) == "table" and pr.primary then
      pi = pi + 1
      local s = profSlots[pi]
      if s then
        if type(s.iconTex) == "table" and pr.icon then call(s.iconTex, "SetTexture", pr.icon) end
        call(s.name, "SetText", tostring(pr.name or ""))
        local rnk = tonumber(pr.rank)
        local mr = tonumber(pr.maxRank) or 300
        if mr <= 0 then mr = 300 end
        -- An unknown rank is not 0 / 300: a profession the client named but did
        -- not rank is still a profession the character has, and printing a
        -- zero would say it is untrained. Blank rank text, empty bar.
        call(s.rank, "SetText", rnk and ("%d / %d"):format(rnk, mr) or "")
        local frac = rnk and math.max(0, math.min(1, rnk / mr)) or 0
        if type(s.bar) == "table" then s.bar:SetFill(1, 0, frac) end
        call(s.frame, "Show")
      end
    elseif type(pr) == "table" then
      ci = ci + 1
      local c = profChips[ci]
      if c then
        if type(c.iconTex) == "table" and pr.icon then call(c.iconTex, "SetTexture", pr.icon) end
        call(c.name, "SetText", tostring(pr.name or ""))
        local rnk = tonumber(pr.rank)
        local mr = tonumber(pr.maxRank) or 300
        if mr <= 0 then mr = 300 end
        call(c.rank, "SetText", rnk and ("%d / %d"):format(rnk, mr) or "")
        call(c.frame, "ClearAllPoints")
        call(c.frame, "SetSize", chipW, 26)
        call(c.frame, "SetPoint", "TOPLEFT", profPanel, "TOPLEFT",
          T.space.sm + (ci - 1) * (chipW + T.space.xs), -chipTop)
        call(c.frame, "Show")
      end
    end
  end
  for i = pi + 1, #profSlots do call(profSlots[i].frame, "Hide") end
  for i = ci + 1, #profChips do call(profChips[i].frame, "Hide") end

  -- Co-Pilot Suggestions
  local sugs = type(snap.suggestions) == "table" and snap.suggestions or {}
  if type(sugHeaderFS) == "table" then
    -- The panel draws three rows; a fourth suggestion is stated in
    -- the header instead of vanishing silently (audit V17).
    local extra = #sugs - #sugRows
    call(sugHeaderFS, "SetText", extra > 0
      and ("CO-PILOT SUGGESTIONS (+%d MORE)"):format(extra)
      or "CO-PILOT SUGGESTIONS")
  end
  for i = 1, #sugRows do
    local e = sugRows[i]
    local sug = sugs[i]
    if sug then
      e.suggestion = sug
      if type(e.iconTex) == "table" and sug.icon then call(e.iconTex, "SetTexture", sug.icon) end
      call(e.title, "SetText", tostring(sug.title or ""))
      setTextColor(e.title, sug.tone or "hearthCream")
      call(e.detail, "SetText", tostring(sug.detail or ""))
      if type(e.chev) == "table" then
        if sug.action and sug.action ~= "none" then call(e.chev, "Show") else call(e.chev, "Hide") end
      end
      paintPanelHover(e.btn, e.hovered == true)
      call(e.btn, "Show")
    else
      e.suggestion = nil
      e.hovered = false
      call(e.btn, "Hide")
    end
  end

  -- Full-Character Upgrade Planner bottom band
  if type(plannerPanel) == "table" then
    local PL = pkg.Planner
    local plan = nil
    if type(snapshotOverride) == "table" and type(snapshotOverride.plan) == "table" then
      plan = snapshotOverride.plan
    elseif type(PL) == "table" and type(PL.BuildPlan) == "function" then
      local okP, resP = pcall(PL.BuildPlan)
      if okP and type(resP) == "table" then plan = resP end
    end

    if type(plan) == "table" then
      local ms = type(plan.milestone) == "table" and plan.milestone or nil
      plannerCurrentMilestone = ms
      local msText = ms and safeStr(ms.text) or nil
      if type(plannerHeaderFS) == "table" then
        call(plannerHeaderFS, "SetText",
          msText and ("ROAD AHEAD " .. PLANNER_DOT .. " " .. msText) or "ROAD AHEAD")
      end

      local calNeeded = (type(ms) == "table" and ms.calNeeded == true)
      local calLabel = (type(ms) == "table" and safeStr(ms.calLabel))
        or (calNeeded and "Cal" or ("Cal " .. PLANNER_CHECK))
      if type(plannerCalBtn) == "table" then
        call(plannerCalBtn, "SetText", calLabel)
        if type(plannerCalBtn._label) == "table" then
          setTextColor(plannerCalBtn._label, calNeeded and "warning" or "text")
        end
      end

      local qp = type(plan.questProbe) == "table" and plan.questProbe or nil
      local qStatus = qp and safeStr(qp.status) or "unprobed"
      if type(plannerProbeBtn) == "table" then
        if qStatus == "unprobed" or qStatus == "inconclusive" then
          call(plannerProbeBtn, "Show")
        else
          call(plannerProbeBtn, "Hide")
        end
      end

      local rows = type(plan.rows) == "table" and plan.rows or {}
      local texTbl = type(T.tex) == "table" and T.tex or {}
      for i = 1, #plannerRows do
        local e = plannerRows[i]
        local rowData = rows[i]
        if type(rowData) == "table" and not safeIsSecret(rowData) then
          e.data = rowData
          local isGap = (rowData.isGap == true)
          call(e.rankFS, "SetText", isGap and PLANNER_DOT or ("#" .. tostring(i)))
          if type(e.iconBox) == "table" then
            local ic = (not safeIsSecret(rowData.icon)
              and (type(rowData.icon) == "number" or (type(rowData.icon) == "string" and rowData.icon ~= "")))
              and rowData.icon or (isGap and texTbl.tileRadar or nil)
            if ic and type(e.iconTex) == "table" then
              call(e.iconTex, "SetTexture", ic)
              call(e.iconBox, "Show")
            else
              call(e.iconBox, "Hide")
            end
          end
          call(e.nameFS, "SetText", safeStr(rowData.name) or "Unknown")
          setTextColor(e.nameFS, isGap and "text" or "hearthCream")

          local badge = safeStr(rowData.milestoneBadge) or safeStr(rowData.badge)
          local gainStr
          if isGap then
            gainStr = safeStr(rowData.detail) or "Check Gear Radar"
          else
            gainStr = safeStr(rowData.gainText) or safeStr(rowData.reason) or "Upgrade"
            if badge then gainStr = gainStr .. " " .. PLANNER_DOT .. " " .. badge end
          end
          call(e.gainFS, "SetText", gainStr)
          setTextColor(e.gainFS, isGap and "textMuted" or "success")

          call(e.effortFS, "SetText", safeStr(rowData.effortText) or "")
          setTextColor(e.effortFS, isGap and "textMuted" or "accent")

          local PI = pkg.ProofInspector or rawget(_G, "MightiePackProofInspector")
          local piEnabled = type(PI) == "table"
            and (type(PI.Enabled) ~= "function" or PI.Enabled() == true)
          local showWhy = (type(e.whyBtn) == "table") and (not isGap)
            and (safeStr(rowData.link) ~= nil) and piEnabled
          if type(e.whyBtn) == "table" then
            if showWhy then
              call(e.whyBtn, "Show")
            else
              call(e.whyBtn, "Hide")
            end
          end
          if type(e.effortFS) == "table" then
            call(e.effortFS, "ClearAllPoints")
            call(e.effortFS, "SetPoint", "RIGHT", e.btn, "RIGHT", showWhy and -56 or -20, 0)
          end

          paintPanelHover(e.btn, e.hovered == true)
          call(e.btn, "Show")
        else
          e.data = nil
          e.hovered = false
          if type(e.whyBtn) == "table" then call(e.whyBtn, "Hide") end
          call(e.btn, "Hide")
        end
      end

      if type(plannerEmptyFS) == "table" then
        if #rows == 0 then
          call(plannerEmptyFS, "SetText",
            "All gear slots current \226\128\148 scan the Auction House or check quests for next upgrades.")
          call(plannerEmptyFS, "Show")
        else
          call(plannerEmptyFS, "Hide")
        end
      end

      local refused = type(plan.refused) == "table" and plan.refused or {}
      plannerRefusedList = refused
      if type(plannerRefusedBtn) == "table" then
        if #refused > 0 then
          call(plannerRefusedFS, "SetText", ("%d skipped by judge (hover for reasons)"):format(#refused))
          call(plannerRefusedBtn, "Show")
        else
          call(plannerRefusedFS, "SetText", "")
          call(plannerRefusedBtn, "Hide")
        end
      end
    else
      plannerCurrentMilestone = nil
      if type(plannerHeaderFS) == "table" then
        call(plannerHeaderFS, "SetText", "ROAD AHEAD")
      end
      if type(plannerCalBtn) == "table" then
        call(plannerCalBtn, "SetText", "Cal")
        if type(plannerCalBtn._label) == "table" then
          setTextColor(plannerCalBtn._label, "text")
        end
      end
      if type(plannerProbeBtn) == "table" then call(plannerProbeBtn, "Hide") end
      for i = 1, #plannerRows do
        local e = plannerRows[i]
        e.data = nil
        e.hovered = false
        if type(e.whyBtn) == "table" then call(e.whyBtn, "Hide") end
        call(e.btn, "Hide")
      end
      if type(plannerEmptyFS) == "table" then
        call(plannerEmptyFS, "SetText", "Upgrade planner unavailable.")
        call(plannerEmptyFS, "Show")
      end
      plannerRefusedList = {}
      if type(plannerRefusedBtn) == "table" then
        call(plannerRefusedFS, "SetText", "")
        call(plannerRefusedBtn, "Hide")
      end
    end
  end
  return true
end

function TAB.Show(snapshotOverride)
  local p = ensurePanel()
  if type(p) ~= "table" then return false end
  call(p, "Show")
  return TAB.Refresh(snapshotOverride, true)
end

function TAB.Hide()
  if type(panel) == "table" then call(panel, "Hide") end
end

return TAB
