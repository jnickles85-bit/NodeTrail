-- MightiePack / Window / GearRadarTab — Weakest-Slot Gear Radar page (Phase 4 PR #1).
--
-- Hosted inside the Touchstone content column whenever the sidebar's "Gear Radar"
-- entry is selected (`W._packPage == "radar"`). Built strictly from Theme.lua
-- tokens (`T.Panel`, `T.Text`, `T.Button`, `T.Swatch`, `T.R`, `T.space`, `T.size`)
-- with zero inline colour/texture literals and zero vendored-file edits.

local _, pkg = ...

--- The command to tell the player to type: the alias the pack still owns, so
--- the tab never points at a token another addon took (audit T-R17). SlashShort
--- rather than SlashCommand: it keeps `/mp` while `/mp` is ours.
local function slashCommand()
  if type(pkg) == "table" and type(pkg.SlashShort) == "string" then
    return pkg.SlashShort
  end
  return "/mp"
end

local W = pkg.Window
local T = pkg.Theme
local GR = pkg.GearRadar

local TAB = {}
if type(W) == "table" then W.GearRadarTab = TAB end

local ROW_POOL_SIZE = 17
local ROW_H = 44
local ROW_GAP = 6
local ICON_SIZE = 28
local TILE_H = 46
-- Phase 4 PR #4: the Stat Focus strip's height. One line of "small" text plus
-- the theme's xs above and below, so it reads as a plaque rather than a band.
local FOCUS_H = 32

-- Phase 4 PR #3: the one-click "Farm <Material>" affordance on each slot card.
-- FARM_BTN_H is one grid step (T.space.lg = 24) so it centres inside ROW_H = 44
-- with a clean 10px margin above and below; RIGHT_META_W is the fixed right-hand
-- column the slot/ilvl line and the severity tag share.
local FARM_BTN_W = 160
local FARM_BTN_H = T and T.space and T.space.lg or 24
local RIGHT_META_W = 152
local RIGHT_GUTTER = RIGHT_META_W + ((T and T.space and T.space.sm or 8) * 2)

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

local function severityColor(severity)
  if severity == "critical" then return "danger" end
  if severity == "warn" then return "warning" end
  if severity == "info" then return "accent" end
  return "success"
end

local panel, titleFS, subFS
local tiles = {}
-- The Stat Focus strip and its three chained text runs (prefix / seek / helpful).
local focusStrip, focusPre, focusSeek, focusHelp
local focusData = nil
local scrollFrame, scrollChild
local scrollList
local rowPool = {}
local rowFactory -- set by buildPanel; Refresh grows the pool through it (audit V5)
local scrollOffset = 0
local maxScroll = 0
local lastReport = nil

TAB.activeFilter = nil

local TILE_META = {
  urgent  = { label = "Empty / Armor", color = "danger"  },
  outlvl  = { label = "Outleveled",    color = "warning" },
  enchant = { label = "No enchant",    color = "accent"  },
  clean   = { label = "Clean slots",   color = "success" },
}

local function hasFlag(row, flagName)
  if type(row) ~= "table" or type(row.flags) ~= "table" then return false end
  for _, f in ipairs(row.flags) do
    if f == flagName then return true end
  end
  return false
end

--- True when `row` belongs to the given summary-tile filter key.
function TAB.MatchesFilter(row, filterKey)
  if type(filterKey) ~= "string" or filterKey == "" then return true end
  if type(row) ~= "table" then return false end
  if filterKey == "urgent" then
    return hasFlag(row, "empty") or hasFlag(row, "wrong_armor")
  elseif filterKey == "outlvl" then
    return hasFlag(row, "outleveled")
  elseif filterKey == "enchant" then
    return hasFlag(row, "no_enchant")
  elseif filterKey == "clean" then
    return type(row.flags) ~= "table" or #row.flags == 0
  end
  return true
end

local function paintTile(key, hover)
  local t = tiles[key]
  if type(t) ~= "table" or type(T) ~= "table" then return end
  local active = (TAB.activeFilter == key)
  local bgTok = (active or hover) and "cardBgHover" or "craftBand"
  local edgeTok = active and (t.color or "cardLineHover") or (hover and "cardLineHover" or "hairline")
  local br, bg, bb, ba = T.R(bgTok)
  call(t.frame, "SetBackdropColor", br, bg, bb, ba)
  local er, eg, eb, ea = T.R(edgeTok)
  call(t.frame, "SetBackdropBorderColor", er, eg, eb, ea)
  if type(t.label) == "table" then
    setTextColor(t.label, active and "accent" or "textDim")
  end
end

local function paintAllTiles()
  for key in pairs(tiles) do paintTile(key, false) end
end

-- ---------------------------------------------------------------------------
-- Stat Focus strip (Phase 4 PR #4).
--
-- One line, live, between the summary tiles and the rule. Every word comes from
-- pkg.Models.StatFocus, which in turn only ever reports margins the pack's own
-- models (Physical / Tank / Caster / Healer v2) produced against live totals —
-- so this strip cannot contradict a Touchstone tooltip. When there is no live
-- reading it says so instead of guessing; see StatFocus's header for the rule.
-- ---------------------------------------------------------------------------

local function joinLabels(list, max)
  local out = {}
  for i, e in ipairs(list or {}) do
    if max and i > max then break end
    out[#out + 1] = tostring(e.label)
  end
  return table.concat(out, ", ")
end

local function statFocusModel()
  local models = (type(pkg) == "table") and pkg.Models or nil
  local SF = type(models) == "table" and models.StatFocus or nil
  if type(SF) == "table" and type(SF.ReadLive) == "function" then return SF end
  return nil
end

local function paintFocus()
  if type(focusStrip) ~= "table" then return end
  local SF = statFocusModel()
  if SF == nil then call(focusStrip, "Hide") return end
  local ok, res = pcall(SF.ReadLive)
  if not ok and type(pkg.ReportCaughtError) == "function" then
    pkg.ReportCaughtError("the Stat Focus strip", res)
  end
  if not ok or type(res) ~= "table" then call(focusStrip, "Hide") return end
  focusData = res
  call(focusStrip, "Show")

  local ctx = (type(res.contextLabel) == "string" and res.contextLabel)
    or (type(res.context) == "string" and res.context) or ""
  local prefix = "Stat Focus (" .. tostring(res.specName or "?")
  if ctx ~= "" then prefix = prefix .. " \194\183 " .. ctx end
  prefix = prefix .. "):"

  local seekTxt = joinLabels(res.seek, 4)
  local helpTxt = joinLabels(res.helpful, 4)
  -- The unmeasured Spirit hint rides on the trailing run: the theme has no
  -- per-clause colouring on a single FontString, and a fourth run anchored after
  -- a right-bounded run would start at the strip's own edge.
  local calTxt = joinLabels(res.unmeasured, 1)
  if calTxt ~= "" then
    helpTxt = (helpTxt ~= "" and (helpTxt .. " \194\183 ") or "") .. "Spirit: " .. slashCommand() .. " cal"
  end

  if type(focusPre) == "table" then call(focusPre, "SetText", prefix) end
  -- When no live reading exists, StatFocus falls back to the class stat
  -- order. The tooltip says so; the strip must too — an order is not
  -- measured margins (V31-01).
  local orderNote = (res.source == "order") and " (class order)" or ""
  if type(focusSeek) == "table" then
    call(focusSeek, "SetText", ((seekTxt ~= "" and ("Seek: " .. seekTxt)) or "Seek: none") .. orderNote)
  end
  if type(focusHelp) == "table" then
    call(focusHelp, "SetText", (helpTxt ~= "" and ("\194\183 Helpful: " .. helpTxt)) or "")
  end
end

local function paintFocusTooltip()
  local gt = rawget(_G, "GameTooltip")
  local res = focusData
  if type(gt) ~= "table" or type(res) ~= "table" then return end

  gt:SetOwner(focusStrip, "ANCHOR_RIGHT")
  gt:ClearLines()

  local hr, hg, hb = T.R("accent")
  local tr, tg, tb = T.R("text")
  local mr, mg, mb = T.R("textMuted")
  local dr, dg, db = T.R("textDim")

  local head = "Stat Focus \226\128\148 " .. tostring(res.specName or "?")
    .. " (" .. tostring(res.contextLabel or res.context or "?")
    .. (type(res.regime) == "string" and (", " .. res.regime) or "") .. ")"
  gt:AddLine(head, hr, hg, hb)

  local function block(title, list)
    if type(list) ~= "table" or #list == 0 then return end
    gt:AddLine(" ")
    gt:AddLine(title, tr, tg, tb)
    for i, e in ipairs(list) do
      if i <= 4 then gt:AddLine("   " .. tostring(e.label), mr, mg, mb) end
    end
  end
  block("Seek first:", res.seek)
  block("Also helpful:", res.helpful)
  block("Capped / low value:", res.capped)
  if type(res.unmeasured) == "table" and #res.unmeasured > 0 then
    gt:AddLine(" ")
    gt:AddLine("Unmeasured:", tr, tg, tb)
    gt:AddLine("   Spirit \226\128\148 type " .. slashCommand() .. " cal to measure your casting regen slope", dr, dg, db)
  end

  gt:AddLine(" ")
  gt:AddLine(res.source == "live"
    and "Derived from your live gear totals via Touchstone's models"
    or "Class stat order (live totals unavailable)", dr, dg, db)
  gt:Show()
end

local function applyScroll()
  if type(scrollFrame) ~= "table" then return end
  if scrollOffset < 0 then scrollOffset = 0 end
  if scrollOffset > maxScroll then scrollOffset = maxScroll end
  if type(scrollList) == "table" then
    scrollList:SetOffset(scrollOffset)
  else
    call(scrollFrame, "SetVerticalScroll", scrollOffset)
  end
end

local function paintRowCard(btn, hover, severity, accentEdge)
  if type(btn) ~= "table" or type(T) ~= "table" then return end
  local bgTok = hover and "cardBgHover" or "cardBg"
  local edgeTok = hover and "cardLineHover"
    or (type(accentEdge) == "string" and accentEdge)
    or (severity == "critical" and "danger" or "cardLine")
  local br, bg, bb, ba = T.R(bgTok)
  call(btn, "SetBackdropColor", br, bg, bb, ba)
  local er, eg, eb, ea = T.R(edgeTok)
  call(btn, "SetBackdropBorderColor", er, eg, eb, ea)
end

--- Re-anchor the card's left-hand name/detail pair so it never overlaps the
--- right-hand meta column or the "Farm <Material>" button. The TOPLEFT /
--- BOTTOMLEFT anchors are always re-stated (a pooled card is reused across
--- rows), and the RIGHT anchor is the only thing that changes.
local function anchorLeftTexts(e, withFarmBtn)
  if type(e) ~= "table" then return end
  local leftX = ICON_SIZE + T.space.md + T.space.xs
  call(e.name, "ClearAllPoints")
  call(e.detail, "ClearAllPoints")
  call(e.name, "SetPoint", "TOPLEFT", e.card, "TOPLEFT", leftX, -T.space.xs)
  call(e.detail, "SetPoint", "BOTTOMLEFT", e.card, "BOTTOMLEFT", leftX, T.space.xs)
  if withFarmBtn and type(e.farmBtn) == "table" then
    call(e.name, "SetPoint", "RIGHT", e.farmBtn, "LEFT", -T.space.sm, 0)
    call(e.detail, "SetPoint", "RIGHT", e.farmBtn, "LEFT", -T.space.sm, 0)
  else
    call(e.name, "SetPoint", "RIGHT", e.card, "RIGHT", -RIGHT_GUTTER, 0)
    call(e.detail, "SetPoint", "RIGHT", e.card, "RIGHT", -RIGHT_GUTTER, 0)
  end
end

--- The material a slot's best replacement would consume, or nil. Never throws.
local function resolveFarmMaterial(row, report, profs)
  if type(GR) ~= "table" or type(GR.CraftingMaterialForSlot) ~= "function" then return nil end
  if type(row) ~= "table" or type(report) ~= "table" then return nil end
  local ok, mat = pcall(GR.CraftingMaterialForSlot, row, report.level, report.bestArmor, report.classToken, profs)
  if not ok then return nil end
  return mat
end

--- Toggle or set the active summary-tile filter and repaint the list.
function TAB.SetFilter(key)
  if key ~= nil and TAB.activeFilter == key then
    TAB.activeFilter = nil
  elseif key ~= nil and TILE_META[key] ~= nil then
    TAB.activeFilter = key
  else
    TAB.activeFilter = nil
  end
  paintAllTiles()
  return TAB.Refresh(lastReport)
end

local function ensurePanel()
  if type(panel) == "table" then return panel end
  if type(W) ~= "table" or type(T) ~= "table" then return nil end
  local host = W.hosts and W.hosts.touchstone
  if type(host) ~= "table" then return nil end

  panel = T.NewFrame("Frame", "MightiePackGearRadarPanel", host)
  if type(panel) ~= "table" then return nil end
  call(panel, "SetAllPoints", host)
  call(panel, "Hide")

  -- Header row (kit: T.PageHeader, audit Qwen-V3; no rule — the tiles
  -- lead this page, and bodyTop keeps their exact offset)
  local hdr = T.PageHeader(panel, {
    title = "Gear Radar",
    sub = "Scanning equipped slots...",
    rule = false,
    onRefresh = function()
      if type(GR) == "table" then GR._cachedAudit = nil end
      TAB.Refresh()
    end,
  })
  titleFS, subFS = hdr.title, hdr.sub

  -- Four summary tiles across the top (matching Touchstone's 728px content column)
  local tileSpecs = {
    { key = "urgent",  label = "EMPTY / ARMOR", color = "danger"  },
    { key = "outlvl",  label = "OUTLEVELED",    color = "warning" },
    { key = "enchant", label = "NO ENCHANT",    color = "accent"  },
    { key = "clean",   label = "CLEAN SLOTS",   color = "success" },
  }
  local tileTop = hdr.bodyTop
  local tileStrip = T.NewFrame("Frame", nil, panel)
  if type(tileStrip) == "table" then
    call(tileStrip, "SetPoint", "TOPLEFT", panel, "TOPLEFT", 0, -tileTop)
    call(tileStrip, "SetPoint", "TOPRIGHT", panel, "TOPRIGHT", 0, -tileTop)
    call(tileStrip, "SetHeight", TILE_H)
  end
  local tileW = 176
  local contentW = tileW * 4 + T.space.sm * 3
  if type(panel.GetWidth) == "function" then
    local okW, pw = pcall(panel.GetWidth, panel)
    if okW and type(pw) == "number" and pw > 200 then
      contentW = pw
      tileW = math.floor((contentW - T.space.sm * 3) / 4)
    end
  end
  for i, spec in ipairs(tileSpecs) do
      local box = T.Panel(tileStrip or panel, { kind = "Button", bg = "craftBand", edge = "hairline" })
      if type(box) == "table" then
        call(box, "SetSize", tileW, TILE_H)
        call(box, "SetPoint", "TOPLEFT", tileStrip or panel, "TOPLEFT", (i - 1) * (tileW + T.space.sm), 0)
        if type(T.FiligreeCorners) == "function" then
          box._filigree = T.FiligreeCorners(box, "brassEdge", 10)
        end
      local bar = T.Swatch(box, spec.color, T.space.xs / 2, TILE_H - T.space.xs)
      if type(bar) == "table" then
        call(bar, "SetPoint", "LEFT", box, "LEFT", T.space.hair, 0)
      end
      local lbl = T.Text(box, "quiet", "textDim", spec.label)
      if type(lbl) == "table" then
        call(lbl, "SetPoint", "TOPLEFT", box, "TOPLEFT", T.space.sm + T.space.xs, -T.space.xs)
      end
      local val = T.Text(box, "display", "text", "0")
      if type(val) == "table" then
        call(val, "SetPoint", "BOTTOMLEFT", box, "BOTTOMLEFT", T.space.sm + T.space.xs, T.space.xs)
      end
      tiles[spec.key] = { frame = box, label = lbl, value = val, color = spec.color }
      local tileKey = spec.key
      call(box, "SetScript", "OnClick", function()
        TAB.SetFilter(tileKey)
      end)
      call(box, "SetScript", "OnEnter", function()
        paintTile(tileKey, true)
      end)
      call(box, "SetScript", "OnLeave", function()
        paintTile(tileKey, false)
      end)
    end
  end

  -- Stat Focus strip: one compact plaque between the summary tiles and the
  -- rule. Built from the same card tokens as the slot rows so it reads as part
  -- of the list, not as a fifth tile.
  local focusTop = tileTop + TILE_H + T.space.sm
  focusStrip = T.Panel(panel, { kind = "Button", bg = "cardBg", edge = "cardLine" })
  if type(focusStrip) == "table" then
    call(focusStrip, "SetHeight", FOCUS_H)
    call(focusStrip, "SetPoint", "TOPLEFT", panel, "TOPLEFT", 0, -focusTop)
    call(focusStrip, "SetPoint", "TOPRIGHT", panel, "TOPRIGHT", 0, -focusTop)
    call(focusStrip, "EnableMouse", true)

    focusPre = T.Text(focusStrip, "small", "accent", "")
    if type(focusPre) == "table" then
      call(focusPre, "SetPoint", "LEFT", focusStrip, "LEFT", T.space.sm, 0)
      call(focusPre, "SetWordWrap", false)
    end
    focusSeek = T.Text(focusStrip, "small", "hearthCream", "")
    if type(focusSeek) == "table" then
      call(focusSeek, "SetPoint", "LEFT", focusPre or focusStrip, "RIGHT", T.space.xs, 0)
      call(focusSeek, "SetWordWrap", false)
    end
    focusHelp = T.Text(focusStrip, "small", "textMuted", "")
    if type(focusHelp) == "table" then
      call(focusHelp, "SetPoint", "LEFT", focusSeek or focusStrip, "RIGHT", T.space.xs, 0)
      call(focusHelp, "SetPoint", "RIGHT", focusStrip, "RIGHT", -T.space.sm, 0)
      call(focusHelp, "SetJustifyH", "LEFT")
      call(focusHelp, "SetWordWrap", false)
    end

    call(focusStrip, "SetScript", "OnEnter", function() paintFocusTooltip() end)
    call(focusStrip, "SetScript", "OnLeave", function()
      local gt = rawget(_G, "GameTooltip")
      if type(gt) == "table" then call(gt, "Hide") end
    end)
  end

  local ruleTop = focusTop + FOCUS_H + T.space.sm
  local listRule = T.Rule(panel, "sectionRule")
  if type(listRule) == "table" then
    call(listRule, "SetPoint", "TOPLEFT", panel, "TOPLEFT", 0, -ruleTop)
    call(listRule, "SetPoint", "TOPRIGHT", panel, "TOPRIGHT", 0, -ruleTop)
  end

  -- Scrollable slot-card list — the kit's surface now (audit A-18):
  -- T.ScrollList builds the frame, its child, the wheel and the
  -- more-below cue; the tab keeps its anchoring, its offset local and
  -- the range maths in Refresh (the wheel reports back through
  -- onScroll so scrollOffset stays the tab's own number).
  local listTop = ruleTop + T.space.sm
  -- The cue's gutter (T.size.scrollCueGutter): the cards and the scroll
  -- content end this far short of the panel's right edge, so the cue
  -- rides its own strip and never draws over a card's right end — the
  -- slot/tag text lives there. The tiles above keep the full width;
  -- only the scrolling surface reserves the strip.
  local rowW = contentW - T.size.scrollCueGutter
  if type(T.ScrollList) == "function" then
    scrollList = T.ScrollList(panel, { step = ROW_H + ROW_GAP,
      onScroll = function(pos) scrollOffset = pos end })
  end
  scrollFrame = type(scrollList) == "table" and scrollList.frame or nil
  TAB.scrollList = scrollList
  if type(scrollFrame) == "table" then
    call(scrollFrame, "SetPoint", "TOPLEFT", panel, "TOPLEFT", 0, -listTop)
    call(scrollFrame, "SetPoint", "BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, T.space.xs)
    scrollChild = scrollList.child
    if type(scrollChild) == "table" then
      scrollList:SetContent(rowW, ROW_POOL_SIZE * (ROW_H + ROW_GAP))
    end
  end

  local listParent = scrollChild or panel
  -- One row of the slot list, built on demand (audit V5): the initial
  -- pool is ROW_POOL_SIZE, and Refresh grows it through this same
  -- factory when a list runs longer, so no list can outgrow the
  -- pool and lose its tail silently.
  local function createRow(i)
    local card = T.Panel(listParent, { kind = "Button", bg = "cardBg", edge = "cardLine" })
    if type(card) == "table" then
      call(card, "SetSize", rowW, ROW_H)
      call(card, "SetPoint", "TOPLEFT", listParent, "TOPLEFT", 0, -((i - 1) * (ROW_H + ROW_GAP)))
      call(card, "Hide")
      if type(T.FiligreeCorners) == "function" then
        card._filigree = T.FiligreeCorners(card, "cardLine", 10)
      end

      local strip = T.Swatch(card, "accent", T.space.xs / 2, ROW_H - T.space.sm)
      if type(strip) == "table" then
        call(strip, "SetPoint", "LEFT", card, "LEFT", T.space.hair, 0)
      end

      local icon = nil
      if type(card.CreateTexture) == "function" then
        local okI, tex = pcall(card.CreateTexture, card, nil, "ARTWORK")
        if okI and type(tex) == "table" then
          call(tex, "SetSize", ICON_SIZE, ICON_SIZE)
          call(tex, "SetPoint", "LEFT", card, "LEFT", T.space.sm + T.space.xs, 0)
          local crop = type(T.tex) == "table" and T.tex.iconCrop or nil
          if type(crop) == "table" then
            call(tex, "SetTexCoord", crop[1], crop[2], crop[3], crop[4])
          end
          icon = tex
        end
      end

      local nameFS = T.Text(card, "body", "text", "")
      if type(nameFS) == "table" then
        call(nameFS, "SetJustifyH", "LEFT")
        call(nameFS, "SetWordWrap", false)
        call(nameFS, "SetPoint", "TOPLEFT", card, "TOPLEFT", ICON_SIZE + T.space.md + T.space.xs, -T.space.xs)
      end

      local detailFS = T.Text(card, "small", "textMuted", "")
      if type(detailFS) == "table" then
        call(detailFS, "SetJustifyH", "LEFT")
        call(detailFS, "SetWordWrap", false)
        call(detailFS, "SetPoint", "BOTTOMLEFT", card, "BOTTOMLEFT", ICON_SIZE + T.space.md + T.space.xs, T.space.xs)
      end

      local slotFS = T.Text(card, "small", "textDim", "")
      if type(slotFS) == "table" then
        call(slotFS, "SetJustifyH", "RIGHT")
        call(slotFS, "SetWidth", RIGHT_META_W)
        call(slotFS, "SetWordWrap", false)
        call(slotFS, "SetPoint", "TOPRIGHT", card, "TOPRIGHT", -T.space.sm, -T.space.xs)
      end

      local tagFS = T.Text(card, "small", "accent", "")
      if type(tagFS) == "table" then
        call(tagFS, "SetJustifyH", "RIGHT")
        call(tagFS, "SetWidth", RIGHT_META_W)
        call(tagFS, "SetWordWrap", false)
        call(tagFS, "SetPoint", "BOTTOMRIGHT", card, "BOTTOMRIGHT", -T.space.sm, T.space.xs)
      end

      local entry = {
        card = card, strip = strip, icon = icon,
        name = nameFS, detail = detailFS, slot = slotFS, tag = tagFS,
        farmBtn = nil, farmMaterial = nil,
        row = nil,
      }

      -- Phase 4 PR #3: the one-click "Farm <Material>" button. Hidden until a
      -- row actually resolves a craftable material; the left-hand name/detail
      -- pair re-anchors around it so nothing ever overlaps.
      if type(T.Button) == "function" then
        local farmBtn = T.Button(card, "", {
          font = "small",
          bg = "craftBand",
          edge = "cardLine",
          bgHover = "cardBgHover",
          edgeHover = "cardLineHover",
          textColor = "accent",
          textHover = "text",
          onClick = function()
            local mat = entry.farmMaterial
            if type(mat) == "string" and mat ~= "" then
              local F = pkg.Forager
              if type(F) == "table" and type(F.OpenLookup) == "function" then
                pcall(F.OpenLookup, mat)
              end
            end
          end,
        })
        if type(farmBtn) == "table" then
          call(farmBtn, "SetSize", FARM_BTN_W, FARM_BTN_H)
          call(farmBtn, "SetPoint", "RIGHT", card, "RIGHT", -RIGHT_GUTTER, 0)
          call(farmBtn, "Hide")
          entry.farmBtn = farmBtn
        end
      end
      call(card, "SetScript", "OnEnter", function(self)
        local activeMeta = TAB.activeFilter and TILE_META[TAB.activeFilter] or nil
        paintRowCard(self, true, entry.row and entry.row.severity, activeMeta and activeMeta.color)
        local gt = rawget(_G, "GameTooltip")
        if type(gt) == "table" and entry.row then
          call(gt, "SetOwner", self, "ANCHOR_RIGHT")
          if not entry.row.empty and type(gt.SetInventoryItem) == "function" then
            pcall(gt.SetInventoryItem, gt, "player", entry.row.slotId)
          else
            call(gt, "SetText", entry.row.name or entry.row.slotLabel)
            local r, g, b = T.R("textMuted")
            call(gt, "AddLine", entry.row.detail or "", r, g, b, true)
          end
          call(gt, "Show")
        end
      end)
      call(card, "SetScript", "OnLeave", function(self)
        local activeMeta = TAB.activeFilter and TILE_META[TAB.activeFilter] or nil
        paintRowCard(self, false, entry.row and entry.row.severity, activeMeta and activeMeta.color)
        local gt = rawget(_G, "GameTooltip")
        if type(gt) == "table" then call(gt, "Hide") end
      end)
      rowPool[i] = entry
    end
  end
  rowFactory = createRow
  for i = 1, ROW_POOL_SIZE do createRow(i) end

  TAB.panel = panel
  TAB.titleFS = titleFS
  TAB.subFS = subFS
  TAB.tiles = tiles
  TAB.rows = rowPool
  TAB.scrollFrame = scrollFrame
  TAB.focusStrip = focusStrip
  TAB.focusPre = focusPre
  TAB.focusSeek = focusSeek
  TAB.focusHelp = focusHelp
  return panel
end

--- Repaint the Gear Radar panel from the live (or cached in-combat) scan.
function TAB.Refresh(auditOverride)
  local p = ensurePanel()
  if type(p) ~= "table" then return false end
  local report = type(auditOverride) == "table" and auditOverride
    or (type(GR) == "table" and type(GR.Scan) == "function" and GR.Scan())
    or nil

  if type(report) ~= "table" then
    lastReport = nil
    if type(subFS) == "table" then
      call(subFS, "SetText", "No equipment scan available yet (reads out of combat).")
    end
    for i = 1, #rowPool do
      local e = rowPool[i]
      if type(e) == "table" then
        e.farmMaterial = nil
        if type(e.farmBtn) == "table" then call(e.farmBtn, "Hide") end
        call(e.card, "Hide")
      end
    end
    if type(focusStrip) == "table" then call(focusStrip, "Hide") end
    scrollOffset = 0
    maxScroll = 0
    if type(scrollList) == "table" then scrollList:SetRange(0) end
    applyScroll()
    return false
  end
  lastReport = report

  local urgent = (report.emptyCount or 0) + (report.wrongArmorCount or 0)
  if tiles.urgent and tiles.urgent.value then call(tiles.urgent.value, "SetText", tostring(urgent)) end
  if tiles.outlvl and tiles.outlvl.value then call(tiles.outlvl.value, "SetText", tostring(report.outleveledCount or 0)) end
  if tiles.enchant and tiles.enchant.value then call(tiles.enchant.value, "SetText", tostring(report.unenchantedCount or 0)) end
  if tiles.clean and tiles.clean.value then call(tiles.clean.value, "SetText", tostring(report.cleanCount or 0)) end
  paintAllTiles()
  paintFocus()

  local allSlots = type(report.slots) == "table" and report.slots or {}
  local list = {}
  for _, row in ipairs(allSlots) do
    if TAB.MatchesFilter(row, TAB.activeFilter) then
      list[#list + 1] = row
    end
  end

  local activeMeta = TAB.activeFilter and TILE_META[TAB.activeFilter] or nil
  if type(subFS) == "table" then
    if activeMeta then
      call(subFS, "SetText", ("Showing: %s (%d) · click tile again to show all")
        :format(activeMeta.label, #list))
    else
      local bestNote = report.isHealer and " · Healer (any armor)"
        or (report.bestArmor and (" · wears " .. report.bestArmor) or "")
      call(subFS, "SetText", ("Level %d · avg ilvl %.1f%s · click a tile to filter")
        :format(report.level or 0, report.avgIlvl or 0, bestNote))
    end
  end

  local cachedProfs = nil
  local F = pkg.Forager
  if type(F) == "table" and type(F.Professions) == "function" then
    local okP, resP = pcall(F.Professions)
    if okP and type(resP) == "table" then cachedProfs = resP end
  end

  -- Grow the pool to the list (audit V5): rows are built once and
  -- kept, like the initial pool, so the tail of a long list is
  -- reachable by scrolling instead of vanishing.
  if type(rowFactory) == "function" then
    for i = #rowPool + 1, #list do rowFactory(i) end
  end

  local visible = math.min(#list, #rowPool)
  for i = 1, #rowPool do
    local e = rowPool[i]
    local row = list[i]
    if row and type(e) == "table" then
      e.row = row
      local sevTok = activeMeta and activeMeta.color or severityColor(row.severity)
      paintRowCard(e.card, false, row.severity, activeMeta and activeMeta.color)
      if type(e.strip) == "table" then
        local sr, sg, sb, sa = T.R(sevTok)
        call(e.strip, "SetColorTexture", sr, sg, sb, sa)
      end
      if type(e.icon) == "table" then
        if row.icon then
          call(e.icon, "SetTexture", row.icon)
          call(e.icon, "Show")
        else
          local dr, dg, db, da = T.R("surface")
          call(e.icon, "SetColorTexture", dr, dg, db, da)
          call(e.icon, "Show")
        end
      end
      call(e.name, "SetText", row.name or row.slotLabel or "")
      setTextColor(e.name, row.empty and "textMuted" or "text")
      call(e.detail, "SetText", row.detail or "")
      local slotText = row.slotLabel or ""
      if row.ilvl and row.ilvl > 0 then
        slotText = slotText .. " · ilvl " .. tostring(row.ilvl)
      end
      call(e.slot, "SetText", slotText)
      call(e.tag, "SetText", row.tag or "")
      setTextColor(e.tag, sevTok)

      local farmMat = resolveFarmMaterial(row, report, cachedProfs)
      if type(farmMat) == "string" and farmMat ~= "" and type(e.farmBtn) == "table" then
        e.farmMaterial = farmMat
        call(e.farmBtn, "SetText", "Farm " .. farmMat)
        call(e.farmBtn, "Show")
        anchorLeftTexts(e, true)
      else
        e.farmMaterial = nil
        if type(e.farmBtn) == "table" then call(e.farmBtn, "Hide") end
        anchorLeftTexts(e, false)
      end

      call(e.card, "Show")
    elseif type(e) == "table" then
      e.row = nil
      e.farmMaterial = nil
      if type(e.farmBtn) == "table" then call(e.farmBtn, "Hide") end
      call(e.card, "Hide")
    end
  end

  local contentH = visible * (ROW_H + ROW_GAP)
  if type(scrollChild) == "table" then call(scrollChild, "SetHeight", contentH) end
  local viewH = 340
  if type(scrollFrame) == "table" and type(scrollFrame.GetHeight) == "function" then
    local okH, h = pcall(scrollFrame.GetHeight, scrollFrame)
    if okH and type(h) == "number" and h > 40 then viewH = h end
  end
  maxScroll = math.max(0, contentH - viewH)
  if type(scrollList) == "table" then scrollList:SetRange(maxScroll) end
  -- Keep the reader's place across repaints (audit V5): the
  -- offset survives, clamped to the new range by applyScroll.
  applyScroll()
  return true
end

function TAB.Show(auditOverride)
  local p = ensurePanel()
  if type(p) ~= "table" then return false end
  call(p, "Show")
  return TAB.Refresh(auditOverride)
end

function TAB.Hide()
  if type(panel) == "table" then call(panel, "Hide") end
end

return TAB
