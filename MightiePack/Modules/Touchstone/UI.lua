-- Host opt-out: a host that vendors these files sets TouchstoneSkip = true before
-- loading them, and every shipped file returns at this line. Unset -- the normal
-- case -- nothing changes. See README.md, "Embedding Touchstone in a host addon".
if TouchstoneSkip then return end
--- StatForge main window: chrome, tabs, content host.
--- Pure frames (no Ace) — Classic Era compatible.
---
--- Card t_adf556d6 retired the export half, so the Export and Gear tabs are
--- gone with ExportTab.lua / GearTab.lua.
---
--- Card t_b7b5f60c (audit U1 + B8) then made the window show the ADVISOR:
---   * the default tab is "upgrades" — the advisor's own answer list — because
---     the window IS the advisor's home (the owner's ruling: the addon gives
---     in-game advice, so the window opens on that advice, not on a settings
---     page and not on the retired desktop surfaces);
---   * each tab gets ONE persistent host frame, created on first show and
---     reused forever. The old code hid + SetParent(nil)'d the host and made a
---     new one on every switch — and WoW never frees a frame, so every tab
---     click, bank open/close and setup-button click orphaned a whole frame
---     tree (audit B8). Repopulation is now the tabs' own job: a tab builds its
---     widgets once and re-binds data on refresh.

StatForge = StatForge or {}
local SF = StatForge

local C = SF.Colors

local mainFrame
local tabButtons = {}
local contentFrame
local contentHost
-- The tab ids the window can show. "upgrades" is the default (audit U1): it is
-- the advisor's own verdict list, it exists after the export retirement, and it
-- is the product. "log" is the disagreement log; "options" is the settings
-- surface (role / toast / tooltip / minimap / diagnostics).
local TAB_ORDER = { "upgrades", "log", "options" }
local TAB_LABELS = { upgrades = "Upgrades", log = "Log", options = "Settings" }
-- The rail (Concept A Phase 3, Nov 30): the body's navigation as a left
-- sidebar — brand block, then the live tabs as items. The content area is
-- whatever the rail leaves, so list widths derive from it, never from a
-- constant (the fixed ROW_W the tabs carried died with this change).
local RAIL_W, RAIL_BRAND_H, RAIL_ITEM_H, RAIL_ITEM_GAP, RAIL_ICON = 176, 54, 36, 4, 18
local RAIL_GLYPHS = { upgrades = "rail-upgrades.tga", log = "rail-log.tga",
  options = "rail-settings.tga" }
-- A tab id that is not registered (a caller asked for a tab that does not
-- exist, or the registry loaded late) falls back to the default rather than
-- rendering an empty host.
local FALLBACK_TAB = "upgrades"
local activeTab = "upgrades"
-- The tab whose renderer last ran, so a releaser fires on a real switch only.
local renderedTab
local tabRenderers = {}
local tabReleasers = {}
-- One host frame per tab id, created lazily on first show and NEVER unparented.
-- This table is the B8 fix: it replaces the per-switch CreateFrame.
local tabHosts = {}

local BACKDROP = {
  bgFile   = "Interface\\Buttons\\WHITE8x8",
  edgeFile = "Interface\\Buttons\\WHITE8x8",
  tile = false, tileSize = 0, edgeSize = 1,
  insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

local function applyBackdrop(frame, bg, border, bgA, borderA)
  frame:SetBackdrop(BACKDROP)
  frame:SetBackdropColor(bg[1], bg[2], bg[3], bgA or 0.97)
  frame:SetBackdropBorderColor(border[1], border[2], border[3], borderA or 1)
end

-- ---------------------------------------------------------------------------
-- Hosted chrome (the presentation seam a host claims before it builds us).
--
-- A host that embeds this window in its own frame wants to own the title, the
-- close control and the frame itself. `SF.SetHostedChrome(true)` tells this file
-- to draw none of that: no title bar, no close button, no border, no fill, no
-- bordered plates. The host calls it BEFORE the frame exists (so the chrome is
-- never built) and again on the live frame (so a body a /ts session already
-- created loses what it has). Unclaimed — the normal standalone case — every
-- path below is the code that was here before.
--
-- `chrome` holds direct references to the parts hosting removes, and is empty
-- when the flag was set before creation. Nothing here matches a child by its
-- height or its name: that is how the previous attempt at this got it wrong.
local hostedChrome = false
local chrome = {}        -- titleBar / close / title / subtitle / strip, when built
local uiButtons = {}     -- every button SF.UI_CreateButton made, for late repaint
local accentPainters = {} -- repaint callbacks for accent content built earlier
-- The Phase 1 host seams, claimed the way hostedChrome is: the summary
-- provider the character chip's tiles paint from, and the nav hook a page
-- switch reports itself to. Both nil in the standalone window, where the
-- rail navigates and the chip carries its own count, exactly as before.
local summaryProvider
local hostNavHook

-- A flat fill: no border art, so NO insets. A WHITE8X8 fill with insets paints
-- its colour inside them, leaving a transparent ring between the fill and the
-- frame's edge. Backdrop insets belong to border art; a flat colour never needs
-- them.
local FLAT_BACKDROP = {
  bgFile = "Interface\\Buttons\\WHITE8x8",
  tile = false, tileSize = 0,
  insets = { left = 0, right = 0, top = 0, bottom = 0 },
}

local function applyFlat(frame, colour, alpha)
  if type(frame) ~= "table" or type(frame.SetBackdrop) ~= "function" then return end
  frame:SetBackdrop(FLAT_BACKDROP)
  frame:SetBackdropColor(colour[1], colour[2], colour[3], alpha or 1)
end

-- The accent in play: the host's (SF.SetTheme) or the brand's. Both live in
-- Constants.lua; this file only paints with the answer.
local function accentInPlay()
  if type(SF.ThemeAccent) == "function" then return SF.ThemeAccent() end
  return C.accent
end

--- Set a FontString's colour to the accent in play, and remember it so a body
--- adopted LATER is repainted rather than left in the brand gold.
function SF.UI_SetAccent(fs)
  if type(fs) ~= "table" then return false end
  local ac = accentInPlay()
  fs:SetTextColor(ac[1], ac[2], ac[3])
  if not fs.__accentRegistered then
    fs.__accentRegistered = true
    accentPainters[#accentPainters + 1] = function()
      local c = accentInPlay()
      fs:SetTextColor(c[1], c[2], c[3])
    end
  end
  return true
end

--- Register a repaint for accent-coloured content that is not a plain
--- FontString colour (a string that carries its accent as a colour CODE, e.g.
--- the Settings About block). SF.RepaintAccent runs every registered painter.
function SF.OnAccentRepaint(fn)
  if type(fn) == "function" then accentPainters[#accentPainters + 1] = fn end
end

-- ── Heading serif (Concept A Phase 4; decision D4 as amended) ────────────
-- A shipped open-license serif (EB Garamond SemiBold, SIL OFL — the licence
-- ships beside it in MightiePack/Fonts) for the HEADINGS only; body text
-- stays on the client fonts. Probed like every other call on this client:
-- if the font cannot be set, the label keeps the font it was created with.
-- Garamond's x-height runs small next to the client's faces, so headings
-- take +2 to hold their visual size.
SF.HeadingFontPath = "Interface\\AddOns\\MightiePack\\Fonts\\EBGaramond-SemiBold.ttf"
function SF.ApplyHeadingFont(fs)
  if type(fs) ~= "table" or type(fs.SetFont) ~= "function" then return end
  local size = 14
  if type(fs.GetFont) == "function" then
    local _, s = fs:GetFont()
    if type(s) == "number" and s > 0 then size = s end
  end
  pcall(fs.SetFont, fs, SF.HeadingFontPath, size + 2, "")
end

-- The two painters are used by SF.RepaintAccent above their definitions, so they
-- are forward-declared: a Lua closure captures the local, and a plain
-- `local function` further down would leave the reference resolving to a global.
local paintButtonPlate, paintTabPlate
-- The chip's two workers, likewise: selectTab (above their definitions)
-- calls them, so they are forward-declared here and assigned in the chip
-- section below.
local layoutChip, refreshChip, paintTiles

--- Repaint everything that carries the accent: registered painters plus the
--- live chrome. A host calls this after SF.SetTheme, so a palette set late is
--- applied to widgets that already exist.
function SF.RepaintAccent()
  for _, btn in pairs(tabButtons) do
    paintTabPlate(btn, btn.tabId == activeTab)
  end
  for _, btn in ipairs(uiButtons) do
    if btn._primary then
      paintButtonPlate(btn, "primary")
    elseif btn._success then
      paintButtonPlate(btn, "success")
    else
      paintButtonPlate(btn, "rest")
    end
  end
  for _, paint in ipairs(accentPainters) do
    pcall(paint)
  end
end

--- A button's plate and label colour. Hosted, a button is a FLAT fill: the
--- drawing has no bordered boxes, and a vendored WHITE8x8 edge on every control
--- is the "bordered box" language hosting removes. Standalone, nothing changes.
paintButtonPlate = function(btn, state)
  if type(btn) ~= "table" then return false end
  if hostedChrome then
    if state == "hover" then
      applyFlat(btn, C.surfaceHover, 1)
      SF.UI_SetAccent(btn.label)
    elseif state == "primary" then
      applyFlat(btn, C.surfaceHover, 1)
      SF.UI_SetAccent(btn.label)
    elseif state == "success" then
      applyFlat(btn, C.surface, 1)
      btn.label:SetTextColor(C.success[1], C.success[2], C.success[3])
    else
      applyFlat(btn, C.surface, 1)
      btn.label:SetTextColor(C.text[1], C.text[2], C.text[3])
    end
    return true
  end
  if state == "hover" then
    applyBackdrop(btn, C.surfaceHover, C.accent, 1, 0.8)
    SF.UI_SetAccent(btn.label)
  elseif state == "primary" then
    applyBackdrop(btn, C.accentDim, C.accent, 0.35, 1)
    SF.UI_SetAccent(btn.label)
  elseif state == "success" then
    applyBackdrop(btn, { 0.08, 0.35, 0.18 }, C.success, 1, 0.9)
    btn.label:SetTextColor(C.success[1], C.success[2], C.success[3])
  else
    applyBackdrop(btn, C.surfaceHover, C.border, 1, 1)
    btn.label:SetTextColor(C.text[1], C.text[2], C.text[3])
  end
  return true
end

--- A tab's plate. Selected: the accent in play. Unselected: the muted plate.
--- When a host has claimed the theme's `underline` token, the selected tab also
--- carries a rule in that colour along its bottom edge — the host's own tab
--- grammar, drawn on the tabs this file owns. Unclaimed, no rule exists.
paintTabPlate = function(btn, selected)
  if type(btn) ~= "table" then return false end
  if hostedChrome then
    if selected then
      applyFlat(btn, C.surfaceHover, 1)
      SF.UI_SetAccent(btn.label)
    else
      applyFlat(btn, C.bg, 0.6)
      btn.label:SetTextColor(C.textMuted[1], C.textMuted[2], C.textMuted[3])
    end
  elseif selected then
    applyBackdrop(btn, C.surfaceHover, C.accent, 1, 0.9)
    SF.UI_SetAccent(btn.label)
  else
    applyBackdrop(btn, C.bg, C.border, 0.6, 0.7)
    btn.label:SetTextColor(C.textMuted[1], C.textMuted[2], C.textMuted[3])
  end

  -- Rail items (Phase 3): the glyph takes the state's colour — the accent
  -- when selected, the muted text colour when not.
  if btn.__rail and type(btn.icon) == "table"
    and type(btn.icon.SetVertexColor) == "function" then
    if selected then
      local ac = accentInPlay()
      btn.icon:SetVertexColor(ac[1], ac[2], ac[3], 1)
    else
      btn.icon:SetVertexColor(C.textMuted[1], C.textMuted[2], C.textMuted[3], 1)
    end
  end

  local colour, height = nil, nil
  if type(SF.ThemeUnderline) == "function" then colour, height = SF.ThemeUnderline() end
  if colour and selected then
    if type(btn.__underline) ~= "table" and type(btn.CreateTexture) == "function" then
      btn.__underline = btn:CreateTexture(nil, "OVERLAY")
    end
    if type(btn.__underline) == "table" then
      -- A rail item's rule runs down its LEFT edge; a strip tab's runs along
      -- its bottom. Same texture, same colour — the anchor is the grammar.
      btn.__underline:ClearAllPoints()
      if btn.__rail then
        btn.__underline:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
        btn.__underline:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
        btn.__underline:SetWidth(height or 2)
      else
        btn.__underline:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
        btn.__underline:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
        btn.__underline:SetHeight(height or 2)
      end
      btn.__underline:SetColorTexture(colour[1], colour[2], colour[3], 1)
      btn.__underline:Show()
    end
  elseif type(btn.__underline) == "table" then
    btn.__underline:Hide()
  end
  return true
end

function SF.UI_CreateButton(parent, text, width, height)
  local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
  btn:SetSize(width or 120, height or 28)
  btn:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
  local ht = btn:GetHighlightTexture()
  if ht then
    local ac = accentInPlay()
    ht:SetVertexColor(ac[1], ac[2], ac[3], 0.12)
  end

  local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetPoint("CENTER")
  fs:SetText(text or "")
  btn.label = fs
  -- The plate is the ONE painter for every state, so the standalone look and
  -- the hosted one cannot drift apart, and a late palette repaint reaches a
  -- button that already exists.
  paintButtonPlate(btn, "rest")

  btn:SetScript("OnEnter", function(self)
    paintButtonPlate(self, "hover")
  end)
  btn:SetScript("OnLeave", function(self)
    if self._primary then
      paintButtonPlate(self, "primary")
    elseif self._success then
      paintButtonPlate(self, "success")
    else
      paintButtonPlate(self, "rest")
    end
  end)

  function btn:SetPrimary(on)
    self._primary = on
    self._success = false
    if on then paintButtonPlate(self, "primary") end
  end

  function btn:SetSuccess(on)
    self._success = on
    self._primary = false
    if on then paintButtonPlate(self, "success") end
  end

  function btn:SetLabel(t)
    self.label:SetText(t)
  end

  uiButtons[#uiButtons + 1] = btn
  return btn
end

function SF.UI_CreateLabel(parent, text, template)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormal")
  fs:SetText(text or "")
  fs:SetTextColor(C.text[1], C.text[2], C.text[3])
  fs:SetJustifyH("LEFT")
  return fs
end

-- Clear a frame's children for REUSE (card t_b7b5f60c, B8). This used to
-- `SetParent(nil)` each child — and WoW NEVER frees a frame, so an unparented
-- child is a permanent orphan: not drawn, not reachable, still resident. Every
-- caller leaked its whole child list per call. Now the children are HIDDEN and
-- LEFT in place; a caller that wants a fresh list either reuses the pooled
-- children or keeps its own frame table and hides the ones it no longer needs.
-- (This is the same defect shape the Audit found in selectTab; both are fixed.)
function SF.UI_ClearChildren(frame)
  if type(frame) ~= "table" or type(frame.GetChildren) ~= "function" then return end
  local kids = { frame:GetChildren() }
  for _, child in ipairs(kids) do
    child:Hide()
  end
  -- FontStrings created directly on the frame: hide them and blank the text.
  -- They are named children of the frame, so the loop above already hid them;
  -- this only clears stale text so a reused label cannot show old content.
  local regions = { frame:GetRegions() }
  for _, r in ipairs(regions) do
    if r.GetObjectType and r:GetObjectType() == "FontString" and r ~= frame.title then
      r:Hide()
      r:SetText("")
    end
  end
end

function SF.RegisterTab(id, renderer, releaser)
  tabRenderers[id] = renderer
  tabReleasers[id] = releaser
end

-- The tabs the window can show, in tab-strip order. Live ids only: a tab whose
-- renderer never registered is dropped, so the strip and the registry can never
-- disagree.
local function liveTabIds()
  local out = {}
  for _, id in ipairs(TAB_ORDER) do
    if type(tabRenderers[id]) == "function" then
      out[#out + 1] = id
    end
  end
  return out
end

-- The id a requested tab resolves to. An unknown id (a retired tab, a typo)
-- falls back to the default so the window can never open on nothing.
local function resolveTabId(id)
  if type(id) == "string" and type(tabRenderers[id]) == "function" then
    return id
  end
  if type(tabRenderers[FALLBACK_TAB]) == "function" then
    return FALLBACK_TAB
  end
  local live = liveTabIds()
  return live[1]
end

-- The ONE host frame for a tab id. Created on first use; never reparented and
-- never recreated (B8). Each tab owns its own host, so switching tabs cannot
-- disturb the other tab's frame tree.
local function hostFor(id)
  if type(id) ~= "string" then return nil end
  local h = tabHosts[id]
  if not h then
    if not contentFrame then return nil end
    h = CreateFrame("Frame", nil, contentFrame)
    h:SetAllPoints(contentFrame)
    h:Hide()
    tabHosts[id] = h
  end
  return h
end

local function selectTab(id)
  id = resolveTabId(id)
  if id == nil then return end

  -- Leaving a tab: run its releaser (release the OLD tab's state), but only if
  -- its renderer actually ran — never release a tab that never built anything.
  if renderedTab and renderedTab ~= id and tabReleasers[renderedTab] then
    pcall(tabReleasers[renderedTab])
  end

  activeTab = id
  -- U6 (card t_6696b35a): remember the tab across sessions. The id written
  -- here is the resolved one, so a retired name cannot be what we restore.
  if StatForgeDB and type(id) == "string" then
    StatForgeDB.ui = StatForgeDB.ui or {}
    StatForgeDB.ui.lastTab = id
  end

  for tid, btn in pairs(tabButtons) do
    paintTabPlate(btn, tid == id)
  end

  -- Create the host BEFORE the show/hide loop. hostFor builds the first
  -- frame hidden; doing that after the loop left the first open of every
  -- tab painted into a frame nothing had shown (blank until the next open).
  contentHost = hostFor(id)
  -- Show THIS tab's persistent host; hide every other. No CreateFrame, no
  -- SetParent(nil) — the hosts are made once and live for the session.
  for tid, h in pairs(tabHosts) do
    if tid == id then h:Show() else h:Hide() end
  end

  if tabRenderers[id] and contentHost then
    tabRenderers[id](contentHost)
    renderedTab = id
  end

  -- The chip (Phase 4): full on Upgrades, one line on the other tabs, and
  -- refreshed after the renderer so its count reads this tab's fresh state.
  layoutChip(id == "upgrades")
  refreshChip()

  -- Phase 1: hosted, the host's sidebar carries the navigation, so a page
  -- switch reports itself and the host repaints its active entry — by
  -- every route that lands here, not only the host's own clicks.
  if hostNavHook then pcall(hostNavHook, id) end
end

function SF.SelectTab(id)
  if not mainFrame then
    SF.ShowMain()
  end
  selectTab(id)
end

local function savePosition()
  if not mainFrame or not StatForgeDB then return end
  StatForgeDB.ui = StatForgeDB.ui or {}
  local p = StatForgeDB.ui
  -- store only numbers — GetPoint's relTo is a Frame userdata, which
  -- SavedVariables can't serialize
  local left = mainFrame:GetLeft()
  local top = mainFrame:GetTop()
  if left and top then
    p.left = left
    p.top = top
  end
end

local function restorePosition(frame)
  local p = StatForgeDB and StatForgeDB.ui
  if p and p.left and p.top then
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p.left, p.top)
  else
    frame:SetPoint("CENTER")
  end
end

-- U6 (card t_6696b35a): window scale, only because the frame already exists
-- and SetScale is one call. The Settings slider and `/ts scale <0.5-1.5>` are
-- the two controls, and the value is clamped so a stray number cannot make the
-- window unreadably small or huge. The number is the same StatForgeDB.ui table
-- the position already uses — no new variable.
--
-- Card t_75261b9a: there is deliberately NO mouse wheel on this window. The
-- wheel is this client's camera zoom, and the panel covers a large part of the
-- screen, so a window-level OnMouseWheel took the zoom away for as long as the
-- window was open and silently wrote every stray scroll into
-- StatForgeDB.ui.scale, where it survived /reload. Do not put a wheel handler
-- or EnableMouseWheel(true) back on `f`; the slider (OptionsTab.lua) and
-- `/ts scale` are the scale surface.
local SCALE_MIN, SCALE_MAX, SCALE_STEP = 0.5, 1.5, 0.1

function SF.SetWindowScale(scale)
  if type(scale) ~= "number" then return nil end
  if scale < SCALE_MIN then scale = SCALE_MIN end
  if scale > SCALE_MAX then scale = SCALE_MAX end
  scale = math.floor(scale * 100 + 0.5) / 100
  if mainFrame and type(mainFrame.SetScale) == "function" then
    mainFrame:SetScale(scale)
  end
  if StatForgeDB then
    StatForgeDB.ui = StatForgeDB.ui or {}
    StatForgeDB.ui.scale = scale
  end
  return scale
end

function SF.GetWindowScale()
  if mainFrame and type(mainFrame.GetScale) == "function" then
    local s = mainFrame:GetScale()
    if type(s) == "number" then return s end
  end
  local saved = StatForgeDB and StatForgeDB.ui and StatForgeDB.ui.scale
  if type(saved) == "number" then return saved end
  return 1
end

function SF.WindowScaleBounds()
  return SCALE_MIN, SCALE_MAX, SCALE_STEP
end

function SF.ActiveTab()
  return activeTab
end

-- ── The character chip (Concept A Phase 4, element A4) ───────────────────
-- At the top of the content area: the player's portrait in a gold-ringed
-- medallion, their name, level and class, the spec Touchstone is judging
-- for as a gold pill, and the count of upgrades in their bags. On the Log
-- and Settings tabs it collapses to one line (name · spec · context) so it
-- does not eat those tabs' room. Every client read is probed — this
-- client's unit APIs are not guaranteed (Constants.lua's own warning) — and
-- a missing read hides its element rather than erroring.
local chip, chipMedallion, chipPortrait, chipName, chipSub, chipPill,
  chipPillText, chipCount, chipLine
local chipFull = true
local CHIP_H_FULL, CHIP_H_MINI = 54, 24
local chipTiles, chipTileList
-- The summary tiles (Phase 1): a row under the chip's header zone, part of
-- the chip frame so the content hangs off the whole header. TILE_H is the
-- tile height the pack's design mock settles; TILE_GAP is the air between
-- the header zone and the row, and between the tiles themselves.
local TILE_H, TILE_GAP = 46, 6

--- Are the tiles part of the chip right now? Hosted, with a summary
--- provider claimed: the pack window owns the navigation, and the tiles
--- are where the verdict counts live — they replace the pack's sidebar
--- line and its top strip. Standalone, or a host that claims no provider,
--- the chip keeps its Phase 4 shape exactly.
local function tilesActive()
  return hostedChrome and type(summaryProvider) == "function"
end

local function chipSpecWord()
  local advisor = rawget(_G, "ChestAdvisor")
  if type(advisor) ~= "table" then return nil end
  local token
  if type(UnitClass) == "function" then
    local _, t = UnitClass("player")
    token = t
  end
  local key
  if type(advisor.gearForKey) == "function" then
    local ok, k = pcall(advisor.gearForKey)
    if ok and type(k) == "string" then key = k end
  end
  if key and key ~= "auto" then
    if type(advisor.specsFor) == "function" and token then
      local ok, list = pcall(advisor.specsFor, token)
      if ok and type(list) == "table" then
        for _, e in ipairs(list) do
          if type(e) == "table" and e.key == key
            and type(e.name) == "string" then
            return e.name
          end
        end
      end
    end
    return key
  end
  if type(advisor.autoGearForText) == "function" then
    local ok, text = pcall(advisor.autoGearForText, token)
    if ok and type(text) == "string" then
      return text:match("^Auto %((.+)%)$")
    end
  end
  return nil
end

refreshChip = function()
  if not chip then return end
  local name, level, className
  if type(UnitName) == "function" then
    local ok, n = pcall(UnitName, "player")
    if ok and type(n) == "string" then name = n end
  end
  if type(UnitLevel) == "function" then
    local ok, l = pcall(UnitLevel, "player")
    if ok and type(l) == "number" then level = l end
  end
  local classFile
  if type(UnitClass) == "function" then
    local ok, n, f2 = pcall(UnitClass, "player")
    if ok and type(n) == "string" then className = n end
    if ok and type(f2) == "string" then classFile = f2 end
  end
  -- The spec word and the scenario, read once: the sub line, the pill and
  -- the one-line chip all speak from these two reads.
  local spec = chipSpecWord()
  local ctx
  local advisor = rawget(_G, "ChestAdvisor")
  if type(advisor) == "table" and type(advisor.context) == "function" then
    local ok, w = pcall(advisor.context)
    if ok and type(w) == "string" and w ~= "" then
      ctx = w:sub(1, 1):upper() .. w:sub(2)
    end
  end
  chipName:SetText(name or "")
  if hostedChrome then
    -- Phase 1: the player's name wears their class colour — the client's
    -- own class-colour table, probed like every other read here, falling
    -- back to the plain text colour when it has no answer. Nothing else in
    -- the window takes a class colour: item names stay the ledger colour.
    local cc
    local cct = rawget(_G, "CUSTOM_CLASS_COLORS") or rawget(_G, "RAID_CLASS_COLORS")
    if type(cct) == "table" and classFile then cc = cct[classFile] end
    if type(cc) == "table" then
      chipName:SetTextColor(cc.r or cc[1] or 1, cc.g or cc[2] or 1, cc.b or cc[3] or 1)
    else
      chipName:SetTextColor(C.text[1], C.text[2], C.text[3])
    end
  end
  local sub
  if hostedChrome then
    -- Spec and scenario beneath the name: "Holy Paladin · Dungeon". The
    -- level line is the fallback when no spec word answers.
    local head = ""
    if spec and className then head = spec .. " " .. className
    elseif spec then head = spec
    elseif level and className then head = level .. " " .. className
    elseif className then head = className end
    sub = head
    if ctx and ctx ~= "" then
      sub = (sub ~= "" and (sub .. " · ") or "") .. ctx
    end
  else
    sub = ""
    if level and className then sub = level .. " " .. className
    elseif className then sub = className end
  end
  chipSub:SetText(sub)
  -- The medallion wears the class badge, not the unit portrait:
  -- SetPortraitTexture renders black on this client (the owner's v0.3.25
  -- check: a gold ring around nothing), and the badge is round art that
  -- always answers. Coords are the targeting-frame sheet's, by class file.
  if chipPortrait then
    local CC = {
      WARRIOR = { 0, 0.25, 0, 0.25 }, MAGE = { 0.25, 0.5, 0, 0.25 },
      ROGUE = { 0.5, 0.75, 0, 0.25 }, DRUID = { 0.75, 1, 0, 0.25 },
      HUNTER = { 0, 0.25, 0.25, 0.5 }, SHAMAN = { 0.25, 0.5, 0.25, 0.5 },
      PRIEST = { 0.5, 0.75, 0.25, 0.5 }, WARLOCK = { 0.75, 1, 0.25, 0.5 },
      PALADIN = { 0, 0.25, 0.5, 0.75 },
    }
    local cc = classFile and CC[classFile]
    if cc then
      chipPortrait:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
      if type(chipPortrait.SetTexCoord) == "function" then
        chipPortrait:SetTexCoord(cc[1], cc[2], cc[3], cc[4])
      end
      chipPortrait:Show()
    else
      chipPortrait:Hide()
    end
  end
  chipPill.__spec = spec
  if hostedChrome then
    -- The spec word lives in the sub line now; the pill is retired hosted.
    chipPill:Hide()
  elseif spec and spec ~= "" then
    chipPillText:SetText(spec)
    local w = 40
    if type(chipPillText.GetStringWidth) == "function" then
      w = chipPillText:GetStringWidth() or 40
    end
    chipPill:SetSize(w + 16, 16)
    if chipFull then chipPill:Show() end
  else
    chipPill:Hide()
  end
  local n = 0
  if type(SF.UpgradesTabState) == "function" then
    local ok, st = pcall(SF.UpgradesTabState)
    if ok and type(st) == "table" and type(st.rows) == "table" then
      for _, r in ipairs(st.rows) do
        if type(r) == "table" and r.verdict == "UPGRADE" then n = n + 1 end
      end
    end
  end
  if hostedChrome then
    -- The counts live on the tiles now; the chip's own count line retires.
    chipCount:Hide()
  else
    chipCount:SetText(SF.Accent(tostring(n))
      .. (n == 1 and " upgrade in your bags" or " upgrades in your bags"))
  end
  local parts = {}
  if name then parts[#parts + 1] = name end
  if spec then parts[#parts + 1] = spec end
  if ctx then parts[#parts + 1] = ctx end
  chipLine:SetText(table.concat(parts, "  ·  "))
  -- The tiles repaint with the chip: a verdict change is a tile change.
  paintTiles()
end

--- The seam the Upgrades tab's layout calls after a re-judge, so the count
--- never waits for a tab switch to catch up.
function SF.RefreshChip()
  refreshChip()
end

layoutChip = function(full)
  chipFull = full
  if not chip then return end
  local tiles = tilesActive()
  -- With the tiles live the chip grows by the row and its gap; the header
  -- zone itself keeps its Phase 4 heights, so the portrait well, name and
  -- sub line sit in the same band in both shapes.
  chip:SetHeight((full and CHIP_H_FULL or CHIP_H_MINI)
    + (tiles and (TILE_GAP + TILE_H) or 0))
  if type(chipTiles) == "table" then
    if tiles then chipTiles:Show() else chipTiles:Hide() end
    if tiles then
      -- Equal tiles across the chip's width, TILE_GAP apart (S4: three tiles,
      -- derived from the list so the count and the width cannot drift).
      local w = chip:GetWidth() or 0
      local n = #chipTileList
      if n > 0 then
        local tw = math.max(0, (w - TILE_GAP * (n - 1)) / n)
        for _, tile in ipairs(chipTileList) do tile:SetWidth(tw) end
      end
    end
  end
  -- The medallion and the one-line chip anchor to the header zone: with
  -- the tiles below, the zone is the chip's TOP band, not its middle.
  chipMedallion:ClearAllPoints()
  chipLine:ClearAllPoints()
  if tiles then
    chipMedallion:SetPoint("TOPLEFT", chip, "TOPLEFT", 0, -((CHIP_H_FULL - 40) / 2))
    chipLine:SetPoint("TOPLEFT", chip, "TOPLEFT", 2, -5)
  else
    chipMedallion:SetPoint("LEFT", chip, "LEFT", 0, 0)
    chipLine:SetPoint("LEFT", chip, "LEFT", 2, 0)
  end
  if full then
    chipMedallion:Show()
    chipName:Show()
    chipSub:Show()
    if hostedChrome then
      -- Retired hosted (Phase 1): the spec is in the sub line, the counts
      -- are on the tiles. Standalone they show exactly as before.
      chipCount:Hide()
      chipPill:Hide()
    else
      chipCount:Show()
      if chipPill.__spec then chipPill:Show() else chipPill:Hide() end
    end
    chipLine:Hide()
  else
    chipMedallion:Hide()
    chipName:Hide()
    chipSub:Hide()
    chipCount:Hide()
    chipPill:Hide()
    chipLine:Show()
  end
end

-- The tiles' verdict edges, named in the host theme's ledger tokens (the
-- pack's Theme.lua publishes itself as the MightiePackTheme global before
-- this file loads, and the Upgrades tab's patch already reads it the same
-- way). The fallbacks are this file's own palette, for a host theme that
-- somehow is not there.
local TILE_EDGE_TOKEN = {
  upgrade = "ledgerUpgrade", notUpgrade = "ledgerNoUpgrade",
  unknown = "ledgerDim",
}
local TILE_EDGE_FALLBACK = {
  upgrade = C.success, notUpgrade = C.textMuted,
  unknown = C.textDim,
}

--- Paint the four tiles from the host's summary provider: the same
--- summary table the pack window's retired sidebar line and top strip
--- read (its W.Summary), so the tiles can never disagree with the
--- advisor's list by counting it a second way. No provider, no tiles.
paintTiles = function()
  if type(chipTiles) ~= "table" then return end
  if not tilesActive() then chipTiles:Hide() return end
  local s = summaryProvider()
  if type(s) ~= "table" then chipTiles:Hide() return end
  chipTiles:Show()
  local theme = rawget(_G, "MightiePackTheme")
  local total = tonumber(s.total) or 0
  for _, tile in ipairs(chipTileList) do
    local n = tonumber(s[tile.key]) or 0
    tile.count:SetText(tostring(n))
    tile.of:SetText("of " .. tostring(total))
    local col = TILE_EDGE_FALLBACK[tile.key]
    if type(theme) == "table" and type(theme.R) == "function" then
      local r, g, b = theme.R(TILE_EDGE_TOKEN[tile.key])
      if type(r) == "number" then col = { r, g, b } end
    end
    if col and type(tile.edge.SetColorTexture) == "function" then
      tile.edge:SetColorTexture(col[1], col[2], col[3], 1)
    end
  end
end

local function createMainFrame()
  if mainFrame then return mainFrame end

  local f = CreateFrame("Frame", "StatForgeMainFrame", UIParent, "BackdropTemplate")
  f:SetSize(920, 620)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  if hostedChrome then
    -- Hosted: the host's window is the only frame. No border, no fill of ours.
    applyFlat(f, C.bg, 0)
  else
    applyBackdrop(f, C.bg, C.accentDim, 0.97, 0.85)
  end
  restorePosition(f)

  -- Title bar (drag handle) — NOT built when a host owns the chrome. The host
  -- window owns the only title and the only close button; a second one inside
  -- the tab is the "two frames" defect. The decision is made HERE, at creation,
  -- from the flag the host set before the frame existed — never afterwards by
  -- measuring children.
  local titleBar
  if not hostedChrome then
    titleBar = CreateFrame("Frame", nil, f, "BackdropTemplate")
    titleBar:SetPoint("TOPLEFT", 1, -1)
    titleBar:SetPoint("TOPRIGHT", -1, -1)
    titleBar:SetHeight(40)
    applyBackdrop(titleBar, C.surface, C.border, 1, 0.5)
    titleBar:EnableMouse(true)
    titleBar:RegisterForDrag("LeftButton")
    titleBar:SetScript("OnDragStart", function() f:StartMoving() end)
    titleBar:SetScript("OnDragStop", function()
      f:StopMovingOrSizing()
      savePosition()
    end)
    chrome.titleBar = titleBar
    local title = titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", 16, 0)
    title:SetText(SF.Accent("Touchstone"))
    SF.UI_SetAccent(title)
    chrome.title = title

    local subtitle = titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subtitle:SetPoint("LEFT", title, "RIGHT", 10, 0)
    -- B12 (card t_4412b04b): this used to read "Classic Hardcore · v…", which named
    -- a product scope the addon never had (it is not Hardcore-only). The ruling
    -- makes the scope plain: in-game Classic-era gear advice.
    subtitle:SetText("Classic-era item advisor  ·  v" .. SF.VERSION)
    subtitle:SetTextColor(C.textMuted[1], C.textMuted[2], C.textMuted[3])
    chrome.subtitle = subtitle

    local close = CreateFrame("Button", nil, titleBar, "UIPanelCloseButton")
    close:SetPoint("RIGHT", -4, 0)
    close:SetScript("OnClick", function() f:Hide() end)
    chrome.close = close
  end

  -- THE RAIL (Concept A Phase 3). The body's top tab strip becomes a left
  -- sidebar: a brand block (the shipped compass + the product's name), then
  -- the live tabs as full-width items with glyphs. chrome.strip keeps its
  -- name — it is the reference SetHostedChrome re-anchors and SF.Chrome()
  -- hands out — and now names the rail.
  -- Phase 1: hosted, there is NO rail. The pack window's sidebar carries
  -- the navigation now — its TOUCHSTONE group switches these pages — and
  -- the content takes the width the rail used to hold. The rail remains
  -- the standalone window's own sidebar, built exactly as it was.
  local rail
  if not hostedChrome then
    rail = CreateFrame("Frame", nil, f)
    rail:SetPoint("TOPLEFT", titleBar, "BOTTOMLEFT", 12, -8)
    rail:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 16)
    rail:SetWidth(RAIL_W)
    chrome.strip = rail
    chrome.rail = rail
  end

  if rail then
  -- The brand block: compass mark, the name in the accent, the descriptor
  -- muted under it, and one hairline to close the block.
  local brand = CreateFrame("Frame", nil, rail)
  brand:SetPoint("TOPLEFT", rail, "TOPLEFT", 4, -2)
  brand:SetPoint("TOPRIGHT", rail, "TOPRIGHT", -4, -2)
  brand:SetHeight(RAIL_BRAND_H)
  local mark = brand:CreateTexture(nil, "ARTWORK")
  mark:SetTexture(SF.AssetPath("compass.tga"))
  mark:SetSize(30, 30)
  mark:SetPoint("TOPLEFT", brand, "TOPLEFT", 2, -4)
  local function paintBrand()
    local ac = accentInPlay()
    mark:SetVertexColor(ac[1], ac[2], ac[3], 1)
  end
  paintBrand()
  chrome.brandMark = mark
  local brandTitle = brand:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  brandTitle:SetPoint("LEFT", mark, "RIGHT", 8, 7)
  brandTitle:SetText(SF.Accent("Touchstone"))
  SF.UI_SetAccent(brandTitle)
  SF.ApplyHeadingFont(brandTitle)
  chrome.brandTitle = brandTitle
  local brandSub = brand:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  brandSub:SetPoint("LEFT", mark, "RIGHT", 8, -9)
  brandSub:SetText("Gear Upgrade Advisor")
  brandSub:SetTextColor(C.textMuted[1], C.textMuted[2], C.textMuted[3])
  chrome.brandSub = brandSub
  local brandRule = brand:CreateTexture(nil, "ARTWORK")
  brandRule:SetPoint("BOTTOMLEFT", brand, "BOTTOMLEFT", 2, 0)
  brandRule:SetPoint("BOTTOMRIGHT", brand, "BOTTOMRIGHT", -2, 0)
  brandRule:SetHeight(1)
  brandRule:SetColorTexture(C.border[1], C.border[2], C.border[3], 0.8)
  chrome.brandRule = brandRule
  if type(SF.OnAccentRepaint) == "function" then
    SF.OnAccentRepaint(function()
      paintBrand()
      SF.UI_SetAccent(brandTitle)
    end)
  end

  -- Rail items. The buttons come from the LIVE registry (card t_b7b5f60c): a
  -- tab appears iff a module registered it, so a retired tab cannot leave a
  -- dead button behind and a new tab cannot be invisible. The order and
  -- labels are the window's own (TAB_ORDER / TAB_LABELS); Upgrades leads.
  local tabs = {}
  for _, id in ipairs(liveTabIds()) do
    tabs[#tabs + 1] = { id = id, label = TAB_LABELS[id] or id }
  end

  local y = RAIL_BRAND_H + 12
  for _, t in ipairs(tabs) do
    local btn = CreateFrame("Button", nil, rail, "BackdropTemplate")
    btn:SetSize(RAIL_W - 8, RAIL_ITEM_H)
    btn:SetPoint("TOPLEFT", rail, "TOPLEFT", 4, -y)
    y = y + RAIL_ITEM_H + RAIL_ITEM_GAP

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(SF.AssetPath(RAIL_GLYPHS[t.id] or "rail-upgrades.tga"))
    icon:SetSize(RAIL_ICON, RAIL_ICON)
    icon:SetPoint("LEFT", btn, "LEFT", 10, 0)
    btn.icon = icon

    local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    fs:SetText(t.label)
    btn.label = fs
    btn.tabId = t.id
    btn.__rail = true
    paintTabPlate(btn, false)

    btn:SetScript("OnClick", function() selectTab(t.id) end)
    tabButtons[t.id] = btn
  end
  end

  -- The character chip (Phase 4): across the top of the content area. The
  -- content frame hangs off the chip's bottom, so the chip's two heights
  -- (full on Upgrades, one line elsewhere) move the content with it.
  -- Phase 1 reshapes the hosted chip into the window's header: no rail to
  -- hang off, so it starts at the body's own left edge and the content
  -- takes the freed width; the name wears the class colour; spec and
  -- scenario sit beneath it; and the summary tiles hang under the header
  -- zone (see the tile block below the chip's own widgets).
  chip = CreateFrame("Frame", nil, f)
  if hostedChrome then
    chip:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -8)
  else
    chip:SetPoint("TOPLEFT", rail, "TOPRIGHT", 16, 0)
  end
  chip:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, 0)
  chip:SetHeight(CHIP_H_FULL)
  chipMedallion = CreateFrame("Frame", nil, chip)
  chipMedallion:SetSize(40, 40)
  chipMedallion:SetPoint("LEFT", chip, "LEFT", 0, 0)
  chipPortrait = chipMedallion:CreateTexture(nil, "BACKGROUND")
  chipPortrait:SetSize(36, 36)
  chipPortrait:SetPoint("CENTER", chipMedallion, "CENTER", 0, 0)
  if type(SF.AssetPath) == "function" then
    -- The badge is round art on transparency, so it reads round on its
    -- own; where the client offers mask textures, an alpha disc crops it
    -- exactly. (The first build PAINTED a surface-coloured square with a
    -- hole in it — the square's tint never quite matched the window fill
    -- behind the chip, and the owner's screenshot showed its edges.)
    if type(chipMedallion.CreateMaskTexture) == "function"
      and type(chipPortrait.AddMaskTexture) == "function" then
      local okMask, mask = pcall(function()
        local m = chipMedallion:CreateMaskTexture(nil, "ARTWORK")
        m:SetTexture(SF.AssetPath("medallion-mask.tga"))
        m:SetAllPoints(chipPortrait)
        return m
      end)
      if okMask and mask then
        pcall(chipPortrait.AddMaskTexture, chipPortrait, mask)
      end
    end
    local ring = chipMedallion:CreateTexture(nil, "OVERLAY")
    ring:SetTexture(SF.AssetPath("medallion-ring.tga"))
    ring:SetAllPoints(chipMedallion)
    local function paintRing()
      local c = accentInPlay()
      if type(ring.SetVertexColor) == "function" then
        ring:SetVertexColor(c[1], c[2], c[3], 1)
      end
    end
    paintRing()
    accentPainters[#accentPainters + 1] = paintRing
    chipMedallion.__ring = ring
    -- Phase 2 groundwork (the pack's visual pass): the client's own ring
    -- around the badge, when this client carries it. The host theme's
    -- probe decides (MightiePackTheme — the same published read the
    -- tiles take below); the art texture draws where the shipped ring
    -- draws, and when it answers the shipped ring hides. When it does
    -- not, the shipped ring stands exactly as it was.
    local theme = rawget(_G, "MightiePackTheme")
    if type(theme) == "table" and type(theme.ArtApply) == "function" then
      local art = chipMedallion:CreateTexture(nil, "OVERLAY")
      art:SetAllPoints(chipMedallion)
      if theme.ArtApply(art, "medallion") then
        ring:Hide()
        chipMedallion.__artRing = art
      end
    end
  end
  chipName = SF.UI_CreateLabel(chip, "", "GameFontNormalLarge")
  chipName:SetPoint("TOPLEFT", chipMedallion, "TOPRIGHT", 10, 2)
  chipName:SetTextColor(C.text[1], C.text[2], C.text[3])
  SF.ApplyHeadingFont(chipName)
  chipSub = SF.UI_CreateLabel(chip, "", "GameFontNormalSmall")
  chipSub:SetPoint("TOPLEFT", chipName, "BOTTOMLEFT", 0, -3)
  chipSub:SetTextColor(C.textMuted[1], C.textMuted[2], C.textMuted[3])
  -- The spec tag: a gold pill, the marked verdict pills' anatomy in
  -- miniature (caps + stretched middle from pill-cap.tga, gold fill, dark
  -- word).
  chipPill = CreateFrame("Frame", nil, chip)
  chipPill:SetSize(60, 16)
  chipPill:SetPoint("LEFT", chipSub, "RIGHT", 8, 0)
  if type(SF.AssetPath) == "function" then
    -- pill-cap.tga is a CAP, not a strip: the card pills draw the whole
    -- texture at half height for the left cap, the same texture flipped
    -- for the right, and a plain stretch between. The chip's first build
    -- sliced it in thirds instead, and the owner's screenshot showed the
    -- ribbon that makes. Same anatomy here, at the same size.
    local path = SF.AssetPath("pill-cap.tga")
    local function capTex(flip)
      local t = chipPill:CreateTexture(nil, "BACKGROUND")
      t:SetTexture(path)
      if flip and type(t.SetTexCoord) == "function" then
        t:SetTexCoord(1, 0, 0, 1)
      end
      if type(t.SetVertexColor) == "function" then
        t:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
      end
      return t
    end
    local capL = capTex(false)
    capL:SetSize(8, 16)
    capL:SetPoint("TOPLEFT", chipPill, "TOPLEFT", 0, 0)
    local capR = capTex(true)
    capR:SetSize(8, 16)
    capR:SetPoint("TOPRIGHT", chipPill, "TOPRIGHT", 0, 0)
    local mid = chipPill:CreateTexture(nil, "BACKGROUND")
    mid:SetTexture("Interface\\Buttons\\WHITE8X8")
    if type(mid.SetVertexColor) == "function" then
      mid:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
    end
    mid:SetPoint("TOPLEFT", capL, "TOPRIGHT", 0, 0)
    mid:SetPoint("BOTTOMRIGHT", capR, "BOTTOMLEFT", 0, 0)
    chipPill.__capL, chipPill.__capR, chipPill.__mid = capL, capR, mid
  end
  chipPillText = chipPill:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  chipPillText:SetPoint("CENTER", chipPill, "CENTER", 0, 0)
  chipPillText:SetTextColor(C.bg[1], C.bg[2], C.bg[3])
  chipCount = SF.UI_CreateLabel(chip, "", "GameFontHighlight")
  chipCount:SetPoint("RIGHT", chip, "RIGHT", 0, 0)
  chipCount:SetJustifyH("RIGHT")
  chipCount:SetTextColor(C.textMuted[1], C.textMuted[2], C.textMuted[3])
  chipLine = SF.UI_CreateLabel(chip, "", "GameFontHighlight")
  chipLine:SetPoint("LEFT", chip, "LEFT", 2, 0)
  chipLine:SetTextColor(C.textMuted[1], C.textMuted[2], C.textMuted[3])
  chipLine:Hide()
  chrome.chip = chip
  chrome.chipPortrait = chipPortrait
  chrome.chipName = chipName
  chrome.chipSub = chipSub
  chrome.chipPill = chipPill
  chrome.chipPillText = chipPillText
  chrome.chipCount = chipCount
  chrome.chipLine = chipLine

  -- The summary tiles (Phase 1): four counts along the chip's bottom —
  -- Upgrades / Trade-offs / Refused / Can't judge, each "N of M" with a
  -- thin verdict-coloured left edge. Built always (frames are cheap and
  -- the provider can be claimed after the frame exists) but only ever
  -- shown hosted with a provider claimed; layoutChip owns their geometry
  -- and paintTiles their contents. The counts come from the host's
  -- provider (SF.SetSummaryProvider) — the pack's own verdict summary, the
  -- table its retired sidebar line and top strip read.
  chipTiles = CreateFrame("Frame", nil, chip)
  chipTiles:SetPoint("BOTTOMLEFT", chip, "BOTTOMLEFT", 0, 0)
  chipTiles:SetPoint("BOTTOMRIGHT", chip, "BOTTOMRIGHT", 0, 0)
  chipTiles:SetHeight(TILE_H)
  chipTiles:Hide()
  chipTileList = {}
  local TILE_DEFS = {
    { key = "upgrade", label = "UPGRADES" },
    { key = "notUpgrade", label = "NOT AN UPGRADE" },
    { key = "unknown", label = "CAN'T JUDGE" },
  }
  for i, def in ipairs(TILE_DEFS) do
    local tile = CreateFrame("Button", nil, chipTiles, "BackdropTemplate")
    if i == 1 then
      tile:SetPoint("TOPLEFT", chipTiles, "TOPLEFT", 0, 0)
      tile:SetPoint("BOTTOMLEFT", chipTiles, "BOTTOMLEFT", 0, 0)
    else
      tile:SetPoint("TOPLEFT", chipTileList[i - 1], "TOPRIGHT", TILE_GAP, 0)
      tile:SetPoint("BOTTOMLEFT", chipTileList[i - 1], "BOTTOMRIGHT", TILE_GAP, 0)
    end
    applyFlat(tile, C.surface, 1)
    -- The tiles wear this flat fill and their verdict edge, full stop
    -- (Phase 2 fix pass): the groundwork's panel-button plate probed
    -- fine on the owner's client and rendered as a red slab that never
    -- filled the tile, so the slot is pack art by choice — the host
    -- theme's art table records it, and /mp texcheck reports it so.
    local edge = tile:CreateTexture(nil, "ARTWORK")
    edge:SetPoint("TOPLEFT", tile, "TOPLEFT", 0, 0)
    edge:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 0, 0)
    edge:SetWidth(3)
    local label = SF.UI_CreateLabel(tile, def.label, "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", tile, "TOPLEFT", 10, -6)
    label:SetTextColor(C.textMuted[1], C.textMuted[2], C.textMuted[3])
    local count = SF.UI_CreateLabel(tile, "0", "GameFontNormalLarge")
    count:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 10, 5)
    local of = SF.UI_CreateLabel(tile, "", "GameFontNormalSmall")
    of:SetPoint("LEFT", count, "RIGHT", 5, 0)
    of:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3])
    tile.key, tile.edge, tile.label, tile.count, tile.of =
      def.key, edge, label, count, of
    -- Clicking a tile filters the Upgrades list to the tile's verdict
    -- (Dec 5, 2026): the filter itself lives on the tab and is looked
    -- up at click time — a build without the tab makes the click a
    -- no-op — and the click lands the player on that list, where the
    -- toggle's label names the filter the tile set. The tile is a
    -- Button because OnClick is a Button script type: the real client
    -- throws when a plain Frame is given one, and that throw landed
    -- inside createMainFrame before the content frame existed — the
    -- blank-window bug of Dec 5, 2026.
    if type(tile.EnableMouse) == "function" then tile:EnableMouse(true) end
    tile:SetScript("OnClick", function()
      if type(SF.UpgradesTabSetFilter) == "function" then
        pcall(SF.UpgradesTabSetFilter, def.key)
      end
      selectTab("upgrades")
    end)
    chipTileList[#chipTileList + 1] = tile
  end
  chrome.tiles = chipTiles
  chrome.tileList = chipTileList

  -- content area: whatever the rail and the chip leave.
  contentFrame = CreateFrame("Frame", nil, f, "BackdropTemplate")
  contentFrame:SetPoint("TOPLEFT", chip, "BOTTOMLEFT", 0, -10)
  contentFrame:SetPoint("TOPRIGHT", chip, "BOTTOMRIGHT", 0, -10)
  contentFrame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 16)
  if hostedChrome then
    -- ONE FLAT PLANE. Hosted, the content frame paints no border and no fill:
    -- the host window's own plane is the only one, and a vendored border here is
    -- the bordered box around the body that hosting removes.
    applyFlat(contentFrame, C.surface, 0)
  else
    applyBackdrop(contentFrame, C.surface, C.border, 0.6, 0.5)
  end

  -- ESC close
  do
    local already = false
    for i = 1, #UISpecialFrames do
      if UISpecialFrames[i] == "StatForgeMainFrame" then
        already = true
        break
      end
    end
    if not already then tinsert(UISpecialFrames, "StatForgeMainFrame") end
  end

  -- Card t_75261b9a: this is where `f:EnableMouseWheel(true)` +
  -- OnMouseWheel used to live, rescaling the window on any scroll over it.
  -- They are gone on purpose — see the note on SCALE_STEP above. A wheel over
  -- the panel belongs to the camera; the slider and `/ts scale` are the scale
  -- controls. Nothing here reads the wheel, so nothing here can persist a
  -- stray scroll into StatForgeDB.ui.scale.

  f:SetScript("OnHide", function()
    -- The tab hosts are children of the window, so hiding the window hides them
    -- too; this only lets the active tab release per-session state (tooltips).
    if renderedTab and tabReleasers[renderedTab] then
      pcall(tabReleasers[renderedTab])
    end
    if GameTooltip then GameTooltip:Hide() end
  end)

  f:Hide()
  mainFrame = f
  local savedScale = StatForgeDB and StatForgeDB.ui and StatForgeDB.ui.scale
  if type(savedScale) == "number" then
    SF.SetWindowScale(savedScale)
  end
  return f
end

-- ── Hosted mode: the host's one call ────────────────────────────────────────
--- Tell this window whether a host is embedding it.
---
--- `true` means: draw no chrome of our own. No title bar, no close button, no
--- border, no fill, no bordered plates — and the inner strip stays as plain
--- navigation. The host calls this BEFORE the frame exists (so the chrome is
--- never built) and again on the live frame (so a body a `/ts` session already
--- created loses what it has). Idempotent. Clearing the flag before the frame
--- exists gives the normal standalone window; clearing it afterwards does not
--- rebuild chrome that was never created (a host that changes its mind reloads).
---
--- Everything it changes is something this file OWNS: its own chrome, its own
--- backdrops and its own palette. It never guesses which child is the title bar;
--- `chrome` holds the references, and it is empty when hosting was on before
--- creation, which is the normal path.
function SF.SetHostedChrome(on)
  local want = on and true or false
  if not want then
    hostedChrome = false
    -- Nothing is rebuilt: the standalone window is created with its chrome, so
    -- clearing the flag only means "do not adopt"; the next created frame is a
    -- normal one. Repaint so a palette claimed earlier still applies.
    if mainFrame then SF.RepaintAccent() end
    return false
  end
  hostedChrome = true
  -- Repaint the strip even when the frame does not exist yet: tabButtons is
  -- empty then, so this is a no-op rather than a special case.
  SF.RepaintAccent()
  if not mainFrame then return true end
  local f = mainFrame
  applyFlat(f, C.bg, 0)
  if type(contentFrame) == "table" then applyFlat(contentFrame, C.surface, 0) end
  -- The parts hosting removes, by reference. A frame created in hosted mode has
  -- none of them (the creation path skipped them).
  if type(chrome.titleBar) == "table" then chrome.titleBar:Hide() end
  if type(chrome.close) == "table" then chrome.close:Hide() end
  if type(chrome.title) == "table" then chrome.title:Hide() end
  if type(chrome.subtitle) == "table" then chrome.subtitle:Hide() end
  -- No hidden 40px band at the top — and no rail (Phase 1). A frame built
  -- standalone keeps its rail frame, frames being undestroyable, but
  -- hosting hides it for good; the chip takes the body's left edge, the
  -- same anchor the hosted creation path gives it, and re-lays itself in
  -- the hosted header shape (class-coloured name, tiles and all).
  if type(chrome.strip) == "table" then chrome.strip:Hide() end
  if type(chip) == "table" then
    chip:ClearAllPoints()
    chip:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -8)
    chip:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, 0)
  end
  layoutChip(activeTab == "upgrades")
  refreshChip()
  return true
end

--- Is a host embedding this window right now?
function SF.IsHostedChrome()
  return hostedChrome
end

--- The chrome parts hosting removes, by reference (titleBar / close / title /
--- subtitle / strip). Empty when the frame was created in hosted mode.
function SF.Chrome()
  return chrome
end

--- The host's summary provider (Phase 1): a function returning the verdict
--- summary the chip's tiles paint — total / upgrade / tradeoff / refused /
--- unknown. The host claims its own summary (the pack window's W.Summary),
--- the same table its retired sidebar line and top strip read, so the
--- tiles can never disagree with the advisor's list by counting it a
--- second way. Claiming re-lays the chip: the tiles are part of its height.
function SF.SetSummaryProvider(fn)
  summaryProvider = type(fn) == "function" and fn or nil
  if mainFrame then
    layoutChip(activeTab == "upgrades")
    paintTiles()
  end
  return summaryProvider ~= nil
end

--- Repaint the tiles from the provider (the host calls this on refresh).
function SF.RefreshTiles()
  paintTiles()
end

--- The host's nav hook (Phase 1): called with the tab id whenever the
--- body's page changes, by any route. The host's sidebar carries the
--- navigation now; it repaints its active entry from this.
function SF.SetHostNav(fn)
  hostNavHook = type(fn) == "function" and fn or nil
  return hostNavHook ~= nil
end

--- The frame the inner tabs render into (a handle, not a measured height).
function SF.ContentFrame()
  return contentFrame
end

function SF.ShowMain(tabId)
  createMainFrame()
  mainFrame:Show()
  mainFrame:Raise()
  -- U6: an explicit tab wins; otherwise the tab saved last session. The
  -- file-local default ("upgrades") is only the first-ever open.
  local picked = tabId
  if picked == nil and StatForgeDB and StatForgeDB.ui
      and type(StatForgeDB.ui.lastTab) == "string" then
    picked = StatForgeDB.ui.lastTab
  end
  selectTab(picked or activeTab or FALLBACK_TAB)

  -- first-use splash (once)
  if StatForgeDB and StatForgeDB.firstUse ~= false then
    SF.ShowFirstUseSplash()
  end
end

function SF.HideMain()
  if mainFrame then mainFrame:Hide() end
end

function SF.ToggleMain()
  if mainFrame and mainFrame:IsShown() then
    SF.HideMain()
  else
    SF.ShowMain()
  end
end

function SF.IsMainShown()
  return mainFrame and mainFrame:IsShown()
end

function SF.GetContentFrame()
  return contentFrame
end

function SF.RefreshActiveTab()
  if mainFrame and mainFrame:IsShown() then
    selectTab(activeTab)
  end
end

-- ---------------------------------------------------------------------------
-- First-use splash overlay
-- ---------------------------------------------------------------------------
local splashFrame

function SF.ShowFirstUseSplash()
  if not mainFrame then return end
  if splashFrame then
    splashFrame:Show()
    return
  end

  local cover = CreateFrame("Frame", nil, mainFrame, "BackdropTemplate")
  cover:SetAllPoints(mainFrame)
  cover:SetFrameLevel(mainFrame:GetFrameLevel() + 50)
  applyBackdrop(cover, C.black, C.border, 0.78, 0)
  cover:EnableMouse(true)

  local panel = CreateFrame("Frame", nil, cover, "BackdropTemplate")
  panel:SetSize(520, 360)
  panel:SetPoint("CENTER")
  applyBackdrop(panel, C.surface, C.accent, 1, 0)
  -- The splash panel wears the craft drawing too (Phase 4): a ring of
  -- panel-edge slices in the accent, the window frame's own anatomy,
  -- instead of a backdrop edge.
  if type(SF.AssetPath) == "function"
    and type(panel.CreateTexture) == "function" then
    local path = SF.AssetPath("panel-edge.tga")
    local T3, CORNER = 1 / 3, 24
    local ac = accentInPlay()
    local function spiece(coords, point, relPoint, x, y, w, h,
                          point2, relPoint2, x2, y2)
      local t = panel:CreateTexture(nil, "BORDER")
      t:SetTexture(path)
      t:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
      if type(t.SetVertexColor) == "function" then
        t:SetVertexColor(ac[1], ac[2], ac[3], 1)
      end
      if w then t:SetSize(w, h) end
      t:SetPoint(point, panel, relPoint, x, y)
      if point2 then t:SetPoint(point2, panel, relPoint2, x2, y2) end
      return t
    end
    spiece({ 0, T3, 0, T3 }, "TOPLEFT", "TOPLEFT", 0, 0, CORNER, CORNER)
    spiece({ 2 * T3, 1, 0, T3 }, "TOPRIGHT", "TOPRIGHT", 0, 0, CORNER, CORNER)
    spiece({ 0, T3, 2 * T3, 1 }, "BOTTOMLEFT", "BOTTOMLEFT", 0, 0, CORNER, CORNER)
    spiece({ 2 * T3, 1, 2 * T3, 1 }, "BOTTOMRIGHT", "BOTTOMRIGHT", 0, 0, CORNER, CORNER)
    spiece({ T3, 2 * T3, 0, T3 }, "TOPLEFT", "TOPLEFT", CORNER, 0, nil, nil,
      "TOPRIGHT", "TOPRIGHT", -CORNER, 0):SetHeight(CORNER)
    spiece({ T3, 2 * T3, 2 * T3, 1 }, "BOTTOMLEFT", "BOTTOMLEFT", CORNER, 0, nil, nil,
      "BOTTOMRIGHT", "BOTTOMRIGHT", -CORNER, 0):SetHeight(CORNER)
    spiece({ 0, T3, T3, 2 * T3 }, "TOPLEFT", "TOPLEFT", 0, -CORNER, nil, nil,
      "BOTTOMLEFT", "BOTTOMLEFT", 0, CORNER):SetWidth(CORNER)
    spiece({ 2 * T3, 1, T3, 2 * T3 }, "TOPRIGHT", "TOPRIGHT", 0, -CORNER, nil, nil,
      "BOTTOMRIGHT", "BOTTOMRIGHT", 0, CORNER):SetWidth(CORNER)
  end

  local h = SF.UI_CreateLabel(panel, SF.Accent("Welcome to Touchstone"), "GameFontNormalLarge")
  h:SetPoint("TOP", 0, -24)
  h:SetJustifyH("CENTER")

  local body = SF.UI_CreateLabel(panel, "", "GameFontHighlight")
  body:SetPoint("TOP", h, "BOTTOM", 0, -20)
  body:SetWidth(460)
  body:SetJustifyH("LEFT")
  local function bodyText()
    return
      "Touchstone reads the gear you are holding and tells you, in the game, whether it beats what you wear.\n\n" ..
      SF.Accent("1.") .. "  Hover any piece of gear in your bags to see the call.\n\n" ..
      SF.Accent("2.") .. "  A green |cffffffffarrow|r marks an upgrade. Nothing is marked when an item is not an upgrade.\n\n" ..
      SF.Accent("3.") .. "  |cffffffff/ts|r opens this window; |cffffffff/ts help|r lists the commands."
  end
  body:SetText(bodyText())
  if type(SF.OnAccentRepaint) == "function" then
    SF.OnAccentRepaint(function() body:SetText(bodyText()) end)
  end
  body:SetTextColor(C.text[1], C.text[2], C.text[3])

  local ok = SF.UI_CreateButton(panel, "Got it", 140, 32)
  ok:SetPoint("BOTTOM", 0, 24)
  ok:SetPrimary(true)
  ok:SetScript("OnClick", function()
    if StatForgeDB then StatForgeDB.firstUse = false end
    cover:Hide()
  end)

  splashFrame = cover
end

-- ---------------------------------------------------------------------------
-- Minimap button
-- ---------------------------------------------------------------------------
local minimapBtn
local MINIMAP_RADIUS_FALLBACK = 80
local MINIMAP_RIM_PAD = 7

local function minimapRadius()
  local rx, ry = MINIMAP_RADIUS_FALLBACK, MINIMAP_RADIUS_FALLBACK
  if type(Minimap) == "table" then
    local isSecret = rawget(_G, "issecretvalue")
    local function safeDim(fn)
      if type(fn) ~= "function" then return nil end
      local ok, v = pcall(fn, Minimap)
      if not ok or type(v) ~= "number" then return nil end
      if type(isSecret) == "function" then
        local okS, s = pcall(isSecret, v)
        if okS and s == true then return nil end
      end
      if v > 0 then return v end
      return nil
    end
    local w = safeDim(Minimap.GetWidth)
    local h = safeDim(Minimap.GetHeight)
    if w then rx = (w / 2) + MINIMAP_RIM_PAD end
    if h then ry = (h / 2) + MINIMAP_RIM_PAD end
  end
  return rx, ry
end
SF.MinimapRadius = minimapRadius

function SF.UpdateMinimapButton()
  local hide = StatForgeDB and StatForgeDB.minimapHide
  if hide then
    if minimapBtn then minimapBtn:Hide() end
    return
  end
  if not minimapBtn then
    SF.CreateMinimapButton()
  end
  if minimapBtn then
    if type(minimapBtn._updatePos) == "function" then minimapBtn._updatePos() end
    minimapBtn:Show()
  end
end

function SF.CreateMinimapButton()
  if minimapBtn then return minimapBtn end
  if not Minimap then return nil end

  local btn = CreateFrame("Button", "StatForgeMinimapButton", Minimap)
  btn:SetSize(32, 32)
  btn:SetFrameStrata("MEDIUM")
  btn:SetFrameLevel(8)
  btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  local overlay = btn:CreateTexture(nil, "OVERLAY")
  overlay:SetSize(54, 54)
  overlay:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  overlay:SetPoint("TOPLEFT")
  -- The button joins the brand (Phase 4): the tracking ring takes the
  -- accent, and the icon is the compass mark the rail wears, not the stock
  -- gear. If the art cannot be resolved the stock icon stands.
  if type(overlay.SetVertexColor) == "function" then
    overlay:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
  end

  local icon = btn:CreateTexture(nil, "BACKGROUND")
  icon:SetSize(20, 20)
  icon:SetPoint("CENTER", 0, 1)
  if type(SF.AssetPath) == "function" then
    icon:SetTexture(SF.AssetPath("compass.tga"))
    if type(icon.SetVertexColor) == "function" then
      icon:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
    end
  else
    -- sword-ish bag icon fallback — classic interface texture
    icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
  end
  btn.icon = icon

  local angle = (StatForgeDB and StatForgeDB.minimapAngle) or 220
  local function updatePos()
    if StatForgeDB and type(StatForgeDB.minimapAngle) == "number" then
      angle = StatForgeDB.minimapAngle
    end
    local rad = math.rad(angle)
    local rx, ry = minimapRadius()
    local x = math.cos(rad) * rx
    local y = math.sin(rad) * ry
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", x, y)
  end
  btn._updatePos = updatePos
  updatePos()
  if type(btn.HookScript) == "function" then
    pcall(btn.HookScript, btn, "OnShow", updatePos)
  end

  btn:RegisterForDrag("LeftButton")
  btn:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      cx, cy = cx / scale, cy / scale
      angle = math.deg(math.atan2(cy - my, cx - mx)) % 360
      if StatForgeDB then StatForgeDB.minimapAngle = angle end
      updatePos()
    end)
  end)
  btn:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
  end)

  -- B13 (card t_4412b04b): RightButtonUp was registered while OnClick acted only
  -- on LeftButton — a control the player can click that does nothing, which reads
  -- as "the button is broken." Route taken: right-click now ACTS, opening the
  -- settings (Options) surface rather than leaving a second dead registration.
  btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  btn:SetScript("OnClick", function(_, button)
    if button == "RightButton" then
      -- Options is the one live tab (UI.lua activeTab); this is not a menu build.
      SF.ShowMain("options")
      return
    end
    SF.ToggleMain()
  end)

  btn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Touchstone", C.accent[1], C.accent[2], C.accent[3])
    GameTooltip:AddLine("Left-click: open window", 0.7, 0.7, 0.7)
    GameTooltip:AddLine("Right-click: settings", 0.7, 0.7, 0.7)
    GameTooltip:AddLine("Drag: move button", 0.5, 0.5, 0.5)
    -- B12 (card t_4412b04b): this list named /sf and /statforge but omitted the
    -- canonical /touchstone and the /ts the player actually types.
    GameTooltip:AddLine("/touchstone  ·  /ts  ·  /up  ·  /sf", 0.5, 0.5, 0.5)
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)

  minimapBtn = btn
  return btn
end

-- ---------------------------------------------------------------------------
-- The row model the two list tabs share (card t_4e5ad8a4).
--
-- A row's height is its own CONTENT's height, measured after the text is set,
-- and the next row starts at the previous row's BOTTOM. There is no fixed pitch,
-- because a verdict reason is a sentence rather than a label: "eligibility
-- unconfirmed (fail-closed): client returned false …" wraps to two or three
-- lines, and a pitch chosen for one line printed the third line over the next
-- item's name.
--
-- The page is the run of rows that FITS the viewport, measured the same way.
-- "12 rows" (Upgrades) and "13 rows" (Log) were only true while every row was
-- the same height; once a row grows, a fixed count either clips the last row or
-- draws the extra rows outside the panel, and nothing in this window clips a
-- child to its parent.
-- ---------------------------------------------------------------------------

--- How many rows from `offset` fit in `avail` units, and their stacked height.
--- `heights[i]` is row i's measured height; nil ends the list. The first row of
--- a page is always admitted, so one row taller than the viewport is still shown
--- (and readable by scrolling) instead of producing an empty page.
function SF.PageRows(heights, offset, avail)
  local first = math.max(1, (tonumber(offset) or 0) + 1)
  local count, used = 0, 0
  local limit = tonumber(avail) or 0
  local i = first
  while type(heights[i]) == "number" do
    local h = heights[i]
    if count > 0 and used + h > limit then break end
    used = used + h
    count = count + 1
    i = i + 1
  end
  return first, count, used
end

--- Place one stacked row `y` units below its parent's top, and return the y the
--- NEXT row starts at (this row's bottom).
function SF.StackRow(row, parent, y)
  y = y or 0
  row:ClearAllPoints()
  row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
  row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -y)
  return y + (row:GetHeight() or 0)
end
