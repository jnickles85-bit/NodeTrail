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

local function call(obj, name, ...)
  local f = type(obj) == "table" and obj[name]
  if type(f) ~= "function" then return false end
  local ok, r = pcall(f, obj, ...)
  if not ok then return false end
  return true, r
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

local panel, titleFS, subFS, refreshBtn
local portraitBox, portraitScene, modelFrame, rotateFS
local loadedModelFrame -- the model frame that has had its SetUnit (audit A-22)
local rightCol, charNameFS, charMetaFS, charGuildFS
local xpMetaFS, xpCavity, xpFill, xpTurnIn
local tiles = {}
local profPanel, profEmptyFS
local profSlots = {}
local profChips = {}
local sugPanel
local sugHeaderFS
local sugRows = {}
local lastRightW = 480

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

  -- ── Header row ──────────────────────────────────────────────────────────
  titleFS = T.Text(p, "display", "hearthCream", "Welcome back")
  if type(titleFS) == "table" then
    call(titleFS, "SetPoint", "TOPLEFT", p, "TOPLEFT", 0, -T.space.xs)
  end
  subFS = T.Text(p, "small", "textMuted",
    "Your character, gear health & turn-in haul at a glance")
  if type(subFS) == "table" then
    call(subFS, "SetPoint", "TOPLEFT", p, "TOPLEFT", 0, -(T.space.lg + T.space.xs))
  end

  if type(T.Button) == "function" then
    refreshBtn = T.Button(p, "Refresh", {
      font = "small",
      onClick = function()
        -- Out of combat, H.Snapshot() and GR.Scan() rebuild fresh automatically;
        -- during combat, preserve the last-good cached snapshot instead of nil'ing it.
        TAB.Refresh()
      end,
    })
    if type(refreshBtn) == "table" then
      call(refreshBtn, "SetSize", T.space.xl * 2 + T.space.md, T.space.lg)
      call(refreshBtn, "SetPoint", "TOPRIGHT", p, "TOPRIGHT", -T.space.xl, -T.space.xs)
    end
  end

  local ruleY = T.space.lg + T.space.md + T.space.xs
  local headerRule = T.Rule(p, "sectionRule")
  if type(headerRule) == "table" then
    call(headerRule, "SetPoint", "TOPLEFT", p, "TOPLEFT", 0, -ruleY)
    call(headerRule, "SetPoint", "TOPRIGHT", p, "TOPRIGHT", 0, -ruleY)
  end

  local bodyTop = ruleY + T.space.sm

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
        call(scene, "SetTexture", T.MediaPath("hearth-scene.tga"))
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
      call(wm, "SetTexture", T.MediaPath("crest.tga"))
      call(wm, "SetAlpha", 0.16)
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
  xpCavity = T.Panel(colHost, { bg = "barCavity", edge = "brassEdge" })
  if type(xpCavity) == "table" then
    call(xpCavity, "SetSize", rightW, 14)
    call(xpCavity, "SetPoint", "TOPLEFT", colHost, "TOPLEFT", 0, -(xpTop + 16))
    if type(xpCavity.CreateTexture) == "function" then
      local fillTexPath = (type(T.MediaPath) == "function" and T.MediaPath("bar-fill.tga"))
        or (type(T.tex) == "table" and T.tex.solid) or nil
      local okF, fTex = pcall(xpCavity.CreateTexture, xpCavity, nil, "ARTWORK")
      if okF and type(fTex) == "table" then
        call(fTex, "SetTexture", fillTexPath)
        local r, g, b, a = T.R("accentDim")
        call(fTex, "SetVertexColor", r, g, b, a)
        call(fTex, "SetPoint", "TOPLEFT", xpCavity, "TOPLEFT", T.space.hair, -T.space.hair)
        call(fTex, "SetSize", 0, 14 - T.space.hair * 2)
        xpFill = fTex
      end
      local okT, tTex = pcall(xpCavity.CreateTexture, xpCavity, nil, "ARTWORK", nil, 1)
      if okT and type(tTex) == "table" then
        call(tTex, "SetTexture", fillTexPath)
        local r, g, b, a = T.R("xpSegment")
        call(tTex, "SetVertexColor", r, g, b, a)
        call(tTex, "SetPoint", "TOPLEFT", xpCavity, "TOPLEFT", T.space.hair, -T.space.hair)
        call(tTex, "SetSize", 0, 14 - T.space.hair * 2)
        xpTurnIn = tTex
      end
    end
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
    local fillTexPath = (type(T.MediaPath) == "function" and T.MediaPath("bar-fill.tga"))
      or (type(T.tex) == "table" and T.tex.solid) or nil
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
        local cav = T.Panel(slot, { bg = "barCavity", edge = "brassEdge" })
        local pfill = nil
        if type(cav) == "table" then
          call(cav, "SetSize", barW, 6)
          call(cav, "SetPoint", "BOTTOMLEFT", slot, "BOTTOMLEFT", 26, 2)
          if type(cav.CreateTexture) == "function" then
            local okP, ft = pcall(cav.CreateTexture, cav, nil, "ARTWORK")
            if okP and type(ft) == "table" then
              call(ft, "SetTexture", fillTexPath)
              local r, g, b, a = T.R("xpSegment")
              call(ft, "SetVertexColor", r, g, b, a)
              call(ft, "SetPoint", "TOPLEFT", cav, "TOPLEFT", T.space.hair, -T.space.hair)
              call(ft, "SetSize", 0, 6 - T.space.hair * 2)
              pfill = ft
            end
          end
        end
        profSlots[i] = {
          frame = slot, iconTex = itex, name = nameFS, rank = rankFS,
          barCavity = cav, barFill = pfill, barMaxW = barW - T.space.hair * 2,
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

  -- Cache `panel` only after all child widgets finish constructing cleanly.
  panel = p
  TAB.panel = p
  TAB.titleFS = titleFS
  TAB.subFS = subFS
  TAB.portraitBox = portraitBox
  TAB.portraitScene = portraitScene
  TAB.model = modelFrame
  TAB.charNameFS = charNameFS
  TAB.xpBar = { cavity = xpCavity, fill = xpFill, turnIn = xpTurnIn, meta = xpMetaFS }
  TAB.tiles = tiles
  TAB.profSlots = profSlots
  TAB.profChips = profChips
  TAB.sugHeader = sugHeaderFS
  TAB.suggestionRows = sugRows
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
    local inC = type(InCombatLockdown) == "function" and select(2, pcall(InCombatLockdown)) == true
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

  -- Character header + class color
  call(charNameFS, "SetText", tostring(snap.name or "Adventurer"))
  local classColors = rawget(_G, "RAID_CLASS_COLORS")
  local cc = (type(classColors) == "table" and type(snap.classToken) == "string")
    and classColors[snap.classToken] or nil
  if type(cc) == "table" and type(cc.r) == "number" and type(cc.g) == "number" and type(cc.b) == "number" then
    call(charNameFS, "SetTextColor", cc.r, cc.g, cc.b, 1)
  else
    setTextColor(charNameFS, "hearthCream")
  end

  local metaParts = { ("Level %d %s"):format(snap.level or 1, tostring(snap.className or "Adventurer")) }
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
  local innerW = math.max(1, lastRightW - T.space.hair * 2)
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
    local curW = math.floor(innerW * curFrac)
    local turnW = math.floor(innerW * (endFrac - curFrac))
    if type(xpFill) == "table" then
      call(xpFill, "SetWidth", curW)
      if curW > 0 then call(xpFill, "Show") else call(xpFill, "Hide") end
    end
    if type(xpTurnIn) == "table" then
      call(xpTurnIn, "ClearAllPoints")
      call(xpTurnIn, "SetPoint", "TOPLEFT", xpCavity, "TOPLEFT", T.space.hair + curW, -T.space.hair)
      call(xpTurnIn, "SetWidth", turnW)
      if turnW > 0 then call(xpTurnIn, "Show") else call(xpTurnIn, "Hide") end
    end
  else
    call(xpMetaFS, "SetText", "Max level")
    if type(xpFill) == "table" then call(xpFill, "SetWidth", innerW); call(xpFill, "Show") end
    if type(xpTurnIn) == "table" then call(xpTurnIn, "Hide") end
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
        if type(s.barFill) == "table" then
          call(s.barFill, "SetWidth", math.floor((s.barMaxW or 120) * frac))
        end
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
