-- MightiePack — the Forager tab (design §7.1–7.3).
--
-- The module's page inside the pack window: the coverage line, then the
-- side-by-side lookup Jeremy ruled — the material list on one side, the
-- answer panel beside it. All colour, font and spacing comes from
-- MightiePack/Theme.lua (the pack's one vocabulary); this file states
-- layout, not values.
--
-- The page is presentation only: ordering, relevance, answers and pin
-- choice are pkg.Forager's (Modules/Forager/Core.lua). What is drawn
-- here is rebuilt on every activation from that live state, so a find
-- recorded a minute ago is already in the answer.

local _, pkg = ...

local W = pkg.Window
local T = pkg.Theme
local FG = pkg.Forager
local TAB = {}
if type(W) == "table" then W.ForagerTab = TAB end

TAB.COVERAGE_LINE = "Where to find what you need. The zone guide covers the leveling materials; your own finds are remembered everywhere."
TAB.GAP_LINE = "No zone guide for this one yet — your own finds will still be remembered."
TAB.NO_SPOT_LINE = "No farming spot marked here yet — yours will be remembered when you find one."
TAB.NO_PROF_LINE = "Forager speaks to a character's professions: learn Herbalism, Mining, Skinning, or a craft that uses these materials, and this page answers for them."
TAB.SEARCH_HINT = "Search materials"

-- The answer panel's header band: the selected material's name sits on
-- it, over a brass rule with a centre diamond (the decoration pass).
-- Its height is stated here because the answer column's first offset
-- derives from it when the band is shown.
-- The metrics are the theme's tokens (QW5). The guarded read keeps
-- this file loadable in a Theme-less harness (the model specs load
-- the tab for its row model alone); in the shipped pack the TOC loads
-- Theme.lua first, so the token is always the value read.
local function sizeToken(key, fallback)
  if type(T) == "table" and type(T.size) == "table"
    and type(T.size[key]) == "number" then
    return T.size[key]
  end
  return fallback
end

TAB.HEADER_BAND_H = sizeToken("foragerBandH", 22)

local ROW_H = sizeToken("foragerRowH", 18)
-- The search box row above the material list: its own height, and the
-- gap it takes off the list's top.
local SEARCH_H = sizeToken("foragerSearchH", 20)
local MAX_ROWS = sizeToken("foragerListRows", 80)
local PANEL_X = sizeToken("foragerPanelX", 216)
local LIST_W = sizeToken("foragerListW", 192)
local ANSWER_ROWS = sizeToken("foragerAnswerRows", 56)

local function call(obj, name, ...)
  local f = type(obj) == "table" and obj[name]
  if type(f) ~= "function" then return false end
  local ok, r = pcall(f, obj, ...)
  if not ok then return false end
  return true, r
end

local function setColour(fs, token)
  if type(fs) ~= "table" or type(T) ~= "table" then return end
  local r, g, b, a = T.R(token)
  call(fs, "SetTextColor", r, g, b, a)
end

local function setText(fs, text, token)
  if type(fs) ~= "table" then return end
  if token then setColour(fs, token) end
  call(fs, "SetText", text or "")
end

--- The card hover language for the tab's rows (QW9 for the material
--- list; the zone rows adopted it too, so both lists hover alike),
--- written pack-side in paintCard's shape: ONE painter, called from
--- the bind and from both hover scripts, so the row a hover leaves is
--- the row at rest.
--- At rest the row is unpainted (fill and edge at alpha 0); on hover
--- it takes the surfaceHover fill and the warm border edge. Instant —
--- no fade, no animation. (The vendored painter is not ours to import,
--- so the shape is rewritten here, not shared.)
local function paintRowHover(btn, hover)
  if type(btn) ~= "table" then return end
  if type(btn.SetBackdropColor) == "function" then
    local r, g, b, a = T.R("surfaceHover", hover and 1 or 0)
    call(btn, "SetBackdropColor", r, g, b, a)
  end
  if type(btn.SetBackdropBorderColor) == "function" then
    local r, g, b, a = T.R("border", hover and 1 or 0)
    call(btn, "SetBackdropBorderColor", r, g, b, a)
  end
end

--- Does a material name match the search box? Case-insensitive substring,
--- the query trimmed of surrounding space. An empty (or blank) query
--- matches everything, so clearing the box restores the list exactly as it
--- is without a query.
function TAB.MatchesQuery(name, query)
  if type(query) ~= "string" then return true end
  local q = query:match("^%s*(.-)%s*$")
  if q == "" then return true end
  if type(name) ~= "string" then return false end
  return name:lower():find(q:lower(), 1, true) ~= nil
end

--- The row model the list draws: headers, material rows, one divider.
--- Ordering is FG.OrderedMaterials'; this only flattens it for paint.
--- With a query set (the Materials page's search box, Dec 26, 2026) only
--- matching materials reach the rows: a category with no match hides its
--- header, the "not your professions" divider appears only when that group
--- still has a match, and the matches keep the page's own order. No query
--- is the list as it always was.
function TAB.ListRows(profs, query)
  local rows = {}
  if type(FG) ~= "table" then return rows end
  local relevant, other = FG.OrderedMaterials(profs)
  local function anyMatch(list)
    for _, mat in ipairs(list) do
      if TAB.MatchesQuery(mat.name, query) then return true end
    end
    return false
  end
  local function addGroup(list, dimmed)
    local byKind = {}
    for _, mat in ipairs(list) do
      if TAB.MatchesQuery(mat.name, query) then
        byKind[mat.kind] = byKind[mat.kind] or {}
        local bucket = byKind[mat.kind]
        bucket[#bucket + 1] = mat
      end
    end
    for _, kind in ipairs({ "herb", "ore", "cloth", "leather", "fish" }) do
      local bucket = byKind[kind]
      if bucket then
        rows[#rows + 1] = { header = TAB.KIND_LABELS[kind], dimmed = dimmed }
        for _, mat in ipairs(bucket) do
          rows[#rows + 1] = { name = mat.name, dimmed = dimmed }
        end
      end
    end
  end
  addGroup(relevant, false)
  if #other > 0 and anyMatch(other) then
    rows[#rows + 1] = { divider = true }
    addGroup(other, true)
  end
  return rows
end

TAB.KIND_LABELS = {
  herb = "Herbs", ore = "Ore", cloth = "Cloth", leather = "Leather", fish = "Fishing",
}

--- The answer panel's lines for a material (§7.2): zones with found
--- zones marked, the finds named by subzone, the cross-listing, and —
--- for cloth and leather — the farming-area labels with their beasts.
function TAB.AnswerLines(itemName, profs)
  local lines = {}
  if type(FG) ~= "table" then return lines end
  local ans = FG.Answer(itemName, profs)
  if not ans then return lines end
  local mat = ans.mat
  lines[#lines + 1] = { text = mat.name, token = "text" }
  if mat.skill then
    local skillPrefix = (mat.kind == "fish") and "Fishing skill " or "Gathering skill "
    lines[#lines + 1] = { text = skillPrefix .. tostring(mat.skill), token = "textDim" }
  elseif mat.band then
    lines[#lines + 1] = {
      text = "Drops from level " .. tostring(mat.band[1]) .. "–" .. tostring(mat.band[2])
        .. (mat.kind == "cloth" and " humanoids" or " beasts"),
      token = "textDim",
    }
  end
  if type(mat.note) == "string" and mat.note ~= "" then
    lines[#lines + 1] = { text = mat.note, token = "textMuted" }
  end
  if ans.gap then
    lines[#lines + 1] = { text = TAB.GAP_LINE, token = "textMuted" }
  else
    lines[#lines + 1] = { text = "Zones", token = "accent" }
    for _, zone in ipairs(ans.zones) do
      local suffix = ""
      local spots = ans.found[zone]
      if type(spots) == "table" and #spots > 0 then
        suffix = " — you've found this here before"
        local first = spots[1]
        if type(first) == "table" and first.sub then
          suffix = suffix .. " (" .. first.sub .. ")"
        end
      end
      lines[#lines + 1] = { text = "  " .. zone .. suffix, token = "text", zone = zone }
    end
  end
  -- Finds in zones the floor does not list still answer (§7.2 block 2).
  local floorSet = {}
  for _, zone in ipairs(ans.zones) do floorSet[zone] = true end
  local extra = {}
  for zone, spots in pairs(ans.found) do
    if not floorSet[zone] and type(spots) == "table" and #spots > 0 then
      extra[#extra + 1] = zone
    end
  end
  table.sort(extra)
  for _, zone in ipairs(extra) do
    local spots = ans.found[zone]
    local suffix = ""
    local first = type(spots) == "table" and spots[1] or nil
    if type(first) == "table" and first.sub then
      suffix = " (" .. first.sub .. ")"
    end
    lines[#lines + 1] = {
      text = "  " .. zone .. " — you've found this here before" .. suffix, token = "text",
      zone = zone,
    }
  end
  if type(mat.areas) == "table" then
    for _, area in ipairs(mat.areas) do
      -- An area carrying sourced coordinates names itself a farming
      -- area: clicking its zone drops the waypoint on it. An area
      -- without keeps the plain "Farm:" label — the camp is named,
      -- but there is no sourced spot to mark.
      local prefix = (type(area.x) == "number" and type(area.y) == "number")
        and "  Farming area: " or "  Farm: "
      lines[#lines + 1] = {
        text = prefix .. tostring(area.label or "") .. " — " .. tostring(area.zone),
        token = "textMuted",
      }
    end
  end
  if #ans.cross > 0 then
    lines[#lines + 1] = { text = "Also in these zones", token = "accent" }
    lines[#lines + 1] = { text = "  " .. table.concat(ans.cross, ", "), token = "text" }
  end
  return lines
end

--- Which zone the "Show on map" button would pin, and its pin (§7.3):
--- the player's own spots outrank the floor's camps, as FG.PinFor
--- itself rules — first the answer zones (floor order) where the
--- player has a spot, then any OTHER zone where the player has a spot
--- (round-2 audit B2: those zones never got a look-in, so an own
--- Elwynn find lost to the floor's Loch Modan camp), and only then
--- the first answer zone with a floor area. The pin itself is
--- FG.PinFor's.
function TAB.PinTarget(itemName, px, py)
  if type(FG) ~= "table" then return nil end
  local ans = FG.Answer(itemName)
  if not ans then return nil end
  local mat = ans.mat
  if mat.kind ~= "cloth" and mat.kind ~= "leather" then return nil end
  for _, zone in ipairs(ans.zones) do
    local spots = ans.found[zone]
    if type(spots) == "table" and #spots > 0 then
      local pin = FG.PinFor(itemName, zone, px, py)
      if pin then return zone, pin end
    end
  end
  local floorSet = {}
  for _, zone in ipairs(ans.zones) do floorSet[zone] = true end
  local extra = {}
  for zone, spots in pairs(ans.found) do
    if not floorSet[zone] and type(spots) == "table" and #spots > 0 then
      extra[#extra + 1] = zone
    end
  end
  table.sort(extra)
  for _, zone in ipairs(extra) do
    local pin = FG.PinFor(itemName, zone, px, py)
    if pin then return zone, pin end
  end
  for _, zone in ipairs(ans.zones) do
    local pin = FG.PinFor(itemName, zone, px, py)
    if pin then return zone, pin end
  end
  return nil
end

-- ── Widgets ────────────────────────────────────────────────────────────
-- The answer column's placement: each slot hangs at an absolute offset
-- below the panel's top, so Render can move the whole column under the
-- header band when the band is shown and back to the top when it is
-- not — and can stack the slots by measured height (below).
local function placeLine(fs, host, yOff)
  call(fs, "ClearAllPoints")
  call(fs, "SetPoint", "TOPLEFT", host, "TOPLEFT",
    T.space.md, -yOff)
  call(fs, "SetPoint", "RIGHT", host, "RIGHT", -T.space.md, 0)
end

local function placeZone(btn, host, yOff)
  call(btn, "ClearAllPoints")
  call(btn, "SetPoint", "TOPLEFT", host, "TOPLEFT",
    T.space.sm, -yOff)
  call(btn, "SetPoint", "RIGHT", host, "RIGHT", -T.space.sm, 0)
end

--- The vertical space a shown answer line actually takes: its measured
--- text height when the client reports one taller than the row pitch,
--- else the pitch itself. Render advances the column by this, so a
--- line that word-wraps pushes the lines below it down instead of
--- overprinting them — the measured-stack row model Touchstone's
--- SF.StackRow uses. A single-line answer keeps the familiar pitch.
local function lineAdvance(fs)
  local ok, h = call(fs, "GetStringHeight")
  if ok and type(h) == "number" and h > ROW_H then return h end
  return ROW_H
end

local function build(host)
  if type(TAB.widgets) == "table" then return TAB.widgets end
  local C = W and W.UI
  if type(C) ~= "table" or type(host) ~= "table" then return nil end
  local w = {}
  TAB.widgets = w

  w.coverage = C.Label(host, "small", TAB.COVERAGE_LINE)
  if type(w.coverage) == "table" then
    setText(w.coverage, TAB.COVERAGE_LINE, "textMuted")
    call(w.coverage, "SetPoint", "TOPLEFT", host, "TOPLEFT", T.space.md, -T.space.sm)
    call(w.coverage, "SetPoint", "RIGHT", host, "RIGHT", -T.space.md, 0)
    call(w.coverage, "SetJustifyH", "LEFT")
  end

  -- The On the Grind toggle (owner request, Dec 16, 2026): a checkbox at
  -- the right end of the header row — ticked, the loot ledger window is
  -- open; unticked, it is closed. It lives here because this is the page a
  -- farmer already has open. The box is placed so the pair (box + label)
  -- ends at the row's right edge, and the coverage line's right anchor
  -- stops at the box, so the two never overlap. State is not stored here:
  -- the checkbox READS the window's visibility (synced on every Render)
  -- and WRITES through the window's own Open/Close.
  if type(T) == "table" and type(T.Checkbox) == "function" then
    local cb, cbLabel = T.Checkbox(host, {
      label = "On the Grind",
      onClick = function(_, checked) TAB.ToggleOnTheGrind(checked) end,
    })
    if type(cb) == "table" then
      w.otgCheck = cb
      w.otgCheckLabel = cbLabel
      local lw = 92
      if type(cbLabel) == "table" and type(cbLabel.GetStringWidth) == "function" then
        local okW, gw = pcall(cbLabel.GetStringWidth, cbLabel)
        if okW and type(gw) == "number" and gw > 0 then lw = gw end
      end
      call(cb, "SetPoint", "TOPRIGHT", host, "TOPRIGHT",
        -(T.space.md + lw + T.space.xs), -T.space.sm)
      if type(w.coverage) == "table" then
        call(w.coverage, "ClearAllPoints")
        call(w.coverage, "SetPoint", "TOPLEFT", host, "TOPLEFT", T.space.md, -T.space.sm)
        call(w.coverage, "SetPoint", "RIGHT", cb, "LEFT", -T.space.md, 0)
        call(w.coverage, "SetJustifyH", "LEFT")
      end
    end
  end

  -- The two panels: the list and the answer are separate surfaces, each
  -- with its own fill and border, so the page reads as a list beside an
  -- answer rather than as text floating on the window field. Fills and
  -- border come from the theme's panel tokens, never from literals.
  w.listPanel = C.Panel(host, { bg = "panelFill", edge = "panelBorder" })
  if type(w.listPanel) == "table" then
    call(w.listPanel, "SetPoint", "TOPLEFT", host, "TOPLEFT",
      T.space.sm, -(T.space.lg + T.space.sm))
    call(w.listPanel, "SetPoint", "BOTTOMLEFT", host, "BOTTOMLEFT",
      T.space.sm, T.space.sm)
    call(w.listPanel, "SetWidth", LIST_W + T.space.md)
  end
  local listHost = type(w.listPanel) == "table" and w.listPanel or host

  w.answerPanel = C.Panel(host, { bg = "panelBg", edge = "panelBorder" })
  if type(w.answerPanel) == "table" then
    call(w.answerPanel, "SetPoint", "TOPLEFT", host, "TOPLEFT",
      PANEL_X + T.space.sm, -(T.space.lg + T.space.sm))
    call(w.answerPanel, "SetPoint", "BOTTOMRIGHT", host, "BOTTOMRIGHT",
      -T.space.sm, T.space.sm)
  end
  local answerHost = type(w.answerPanel) == "table" and w.answerPanel or host
  w.answerHost = answerHost

  -- Brass corner accents on both panels (the decoration pass): the
  -- corner slices of the shipped panel-edge ring, tinted from the theme
  -- (T.Corners) — the same art the window's own ring is drawn from.
  -- When the art cannot be resolved the panels keep their plain borders.
  if type(C.Corners) == "function" then
    if type(w.listPanel) == "table" then
      w.listCorners = C.Corners(w.listPanel, "cardLine")
    end
    if type(w.answerPanel) == "table" then
      w.answerCorners = C.Corners(w.answerPanel, "cardLine")
    end
  end
  if type(T) == "table" and type(T.FiligreeCorners) == "function" then
    if type(w.listPanel) == "table" then
      w.lodgeListCorners = T.FiligreeCorners(w.listPanel, "brassEdge", 12)
    end
    if type(w.answerPanel) == "table" then
      w.lodgeAnswerCorners = T.FiligreeCorners(w.answerPanel, "brassEdge", 12)
    end
  end

  -- The answer's header band: a leather plaque across the panel's top
  -- carrying the selected material's name. Its silhouette is the shipped
  -- header-strip art (T.BandFill) drawn over a flat fill of the same
  -- token; a brass rule runs along its foot with a diamond centred on
  -- the rule — the list's category headers wear the same diamond, so
  -- the two panels read as a set. Render shows the band only when a
  -- material's answer is on the panel.
  w.band = C.Panel(answerHost, { bg = "panelBand", edge = false })
  if type(w.band) == "table" then
    call(w.band, "SetPoint", "TOPLEFT", answerHost, "TOPLEFT", T.space.sm, -T.space.sm)
    call(w.band, "SetPoint", "TOPRIGHT", answerHost, "TOPRIGHT", -T.space.sm, -T.space.sm)
    call(w.band, "SetHeight", TAB.HEADER_BAND_H)
    if type(C.BandFill) == "function" then
      w.bandArt = C.BandFill(w.band, "panelBand")
    end
    local nameFs = C.Label(w.band, "heading", "")
    if type(nameFs) == "table" then
      call(nameFs, "SetPoint", "LEFT", w.band, "LEFT", T.space.md, 0)
      call(nameFs, "SetJustifyH", "LEFT")
      w.bandName = nameFs
    end
    if type(C.Rule) == "function" then
      local rule = C.Rule(w.band, "cardLine", T.space.hair)
      if type(rule) == "table" then
        call(rule, "SetPoint", "BOTTOMLEFT", w.band, "BOTTOMLEFT", 0, 0)
        call(rule, "SetPoint", "BOTTOMRIGHT", w.band, "BOTTOMRIGHT", 0, 0)
        w.bandRule = rule
      end
    end
    if type(C.Diamond) == "function" then
      local orn = C.Diamond(w.band, "tabUnder", T.space.sm)
      if type(orn) == "table" then
        call(orn, "SetPoint", "CENTER", w.band, "BOTTOM", 0, 0)
        w.bandDiamond = orn
      end
    end
    call(w.band, "Hide")
  end

  -- The material list scrolls: the full guide is longer than the host.
  -- The surface is the kit's now (audit A-18): T.ScrollList builds the
  -- frame, its child, the wheel and the more-below cue; the tab keeps
  -- its anchoring and states the range in Render from the rows it
  -- actually painted. If the kit cannot build the surface the rows
  -- keep the host itself, the original no-scroll fallback.
  -- The search box above the material list (owner request, Dec 26, 2026:
  -- "I need a search bar for the materials page in Forager look up").
  -- The pack's own edit-box kit (T.EditBox, the bug popup's box), the
  -- multiline flag turned off for a one-line filter. Typing narrows the
  -- list below live (OnTextChanged -> Render); Render reads the box's
  -- text back, so the box is the one source of truth. No setting, no
  -- slash command: the box is just there, and clearing it shows the full
  -- list again.
  local searchH = 0
  w.searchBox = nil
  w.searchField = nil
  w.searchHint = nil
  if type(T.EditBox) == "function" then
    -- The field the box sits in. A templateless edit box has no backdrop of
    -- its own, so an empty one draws nothing at all: the strip has to read
    -- as a search field before the first keystroke. The panel's own kit
    -- paints it (T.Panel, the recessed surface token pair).
    local field = nil
    if type(C.Panel) == "function" then
      field = C.Panel(listHost, { bg = "surface", edge = "border" })
    end
    if type(field) == "table" then
      call(field, "SetPoint", "TOPLEFT", listHost, "TOPLEFT", T.space.sm, -T.space.sm)
      call(field, "SetWidth", LIST_W)
      call(field, "SetHeight", SEARCH_H)
      w.searchField = field
    end
    local boxHost = type(field) == "table" and field or listHost
    local edit = T.EditBox(boxHost, {})
    if type(edit) == "table" then
      call(edit, "SetMultiLine", false)
      call(edit, "SetAutoFocus", false)
      if type(field) == "table" then
        call(edit, "SetAllPoints", field)
      else
        call(edit, "SetHeight", SEARCH_H)
        call(edit, "SetWidth", LIST_W)
        call(edit, "SetPoint", "TOPLEFT", listHost, "TOPLEFT", T.space.sm, -T.space.sm)
      end
      -- The hint (the empty box says what it is for): a plain label over
      -- the box, shown only while the box is empty. Render keeps it in
      -- step with the box's text.
      local hint = C.Label(boxHost, "body", TAB.SEARCH_HINT)
      if type(hint) == "table" then
        setText(hint, TAB.SEARCH_HINT, "textMuted")
        call(hint, "SetPoint", "LEFT", boxHost, "LEFT",
          sizeToken("editInset", 6) + T.space.xs, 0)
        call(hint, "SetJustifyH", "LEFT")
        w.searchHint = hint
      end
      if type(edit.SetScript) == "function" then
        pcall(edit.SetScript, edit, "OnTextChanged", function(self)
          local text = ""
          if type(self.GetText) == "function" then
            local okT, t = pcall(self.GetText, self)
            if okT and type(t) == "string" then text = t end
          end
          TAB.searchQuery = text
          TAB.Render()
        end)
      end
      w.searchBox = edit
      searchH = SEARCH_H + T.space.xs
    end
  end

  local listSl = nil
  if type(T.ScrollList) == "function" then
    listSl = T.ScrollList(listHost, { step = ROW_H * 3 })
  end
  w.listScroll = listSl
  local scroll = type(listSl) == "table" and listSl.frame or nil
  w.scroll = scroll
  local content = listHost
  if type(scroll) == "table" then
    call(scroll, "SetPoint", "TOPLEFT", listHost, "TOPLEFT", T.space.sm, -(T.space.sm + searchH))
    call(scroll, "SetPoint", "BOTTOMLEFT", listHost, "BOTTOMLEFT", T.space.sm, T.space.sm)
    call(scroll, "SetWidth", LIST_W)
    if type(listSl.child) == "table" then
      listSl:SetContent(LIST_W, MAX_ROWS * ROW_H)
      content = listSl.child
      w.listContent = listSl.child
    end
  end
  w.rows = {}
  for i = 1, MAX_ROWS do
    local btn = C.NewFrame("Button", nil, content, "BackdropTemplate")
    if type(btn) == "table" then
      call(btn, "SetHeight", ROW_H)
      call(btn, "SetPoint", "TOPLEFT", content, "TOPLEFT", 0, -((i - 1) * ROW_H))
      -- The cue's gutter: the rows end short of the scroll frame's
      -- right edge by T.size.scrollCueGutter, so the cue rides its own
      -- strip instead of drawing over the rows' right ends.
      call(btn, "SetWidth", LIST_W - T.size.scrollCueGutter)
      -- The hover card's surface: a fill and a hairline edge, both
      -- transparent at rest (paintRowHover owns the colours).
      if type(btn.SetBackdrop) == "function" then
        pcall(btn.SetBackdrop, btn, {
          bgFile = T.tex.solid, edgeFile = T.tex.edge, tile = false,
          edgeSize = T.size.windowEdge, insets = T.inset.edge,
        })
        paintRowHover(btn, false)
      end
      local fs = C.Label(btn, "body", "")
      if type(fs) == "table" then
        call(fs, "SetPoint", "LEFT", btn, "LEFT", T.space.xs, 0)
        call(fs, "SetJustifyH", "LEFT")
      end
      btn.label = fs
      -- The category headers' ornament: the header band's diamond, worn
      -- small before the header's name. Render shows it on header rows
      -- only and moves the label past it; other rows keep the plain left.
      if type(C.Diamond) == "function" then
        local orn = C.Diamond(btn, "tabUnder", sizeToken("diamond", 7))
        if type(orn) == "table" then
          call(orn, "SetPoint", "LEFT", btn, "LEFT", T.space.xs, 0)
          call(orn, "Hide")
          btn.ornament = orn
        end
      end
      btn.rowIndex = i
      if type(btn.SetScript) == "function" then
        pcall(btn.SetScript, btn, "OnClick", function()
          if type(btn._material) == "string" then
            FG.SelectMaterial(btn._material)
            TAB.Render()
          end
        end)
        pcall(btn.SetScript, btn, "OnEnter", function()
          paintRowHover(btn, true)
        end)
        pcall(btn.SetScript, btn, "OnLeave", function()
          paintRowHover(btn, false)
        end)
      end
      call(btn, "Hide")
      w.rows[i] = btn
    end
  end

  -- The answer column scrolls (audit B1): AnswerLines is unbounded —
  -- floor zones, recorded finds and farming areas all add lines —
  -- while the panel's slot pool is fixed, so a long answer lost its
  -- tail without a word. The column now sits on a scroll child, the
  -- material list's own shape: a ScrollFrame over the panel, the
  -- lines on its child, the wheel stepping three rows at a time and
  -- clamped to the range Render measured. The header band stays
  -- OUTSIDE the scroll (it is the panel's header, not a line);
  -- Render hangs the scroll under it when it shows. If the client
  -- refuses the scroll frame the lines keep the panel itself as
  -- their host, exactly where they were — the pool, and the stated
  -- tail for an answer longer than it, still apply.
  local answerSl = nil
  if type(T.ScrollList) == "function" then
    answerSl = T.ScrollList(answerHost, { step = ROW_H * 3 })
  end
  w.answerScrollList = answerSl
  local answerScroll = type(answerSl) == "table" and answerSl.frame or nil
  w.answerScroll = answerScroll
  local lineHost = answerHost
  if type(answerScroll) == "table" then
    call(answerScroll, "SetPoint", "TOPLEFT", answerHost, "TOPLEFT", 0, -T.space.sm)
    -- The bottom keeps the pin button's row clear (22px at the
    -- panel's foot): at full scroll the last line must land above
    -- it, never under it.
    call(answerScroll, "SetPoint", "BOTTOMRIGHT", answerHost, "BOTTOMRIGHT",
      0, T.space.sm + sizeToken("pinButtonH", 22) + T.space.xs)
    if type(answerSl.child) == "table" then
      -- No anchors on the child (the list's inner frame's shape): a
      -- scroll child is placed by the ScrollFrame and sized
      -- explicitly — an anchor pair would fix its height to the
      -- viewport's and the column could never outgrow it. Render
      -- restates the height from the stacked column; the width is
      -- the panel's, measured once here.
      local okW, aw = call(answerHost, "GetWidth")
      if not (okW and type(aw) == "number" and aw > 0) then aw = 0 end
      -- The cue's gutter, as on the material rows: the answer column
      -- ends short of the scroll frame's right edge by the gutter, so
      -- the cue never draws over a line's tail. A host too narrow to
      -- spare the strip (or not laid out yet, reading 0) keeps its
      -- measured width whole.
      if aw > T.size.scrollCueGutter then aw = aw - T.size.scrollCueGutter end
      answerSl:SetContent(aw, ANSWER_ROWS * ROW_H)
      lineHost = answerSl.child
      w.answerContent = answerSl.child
    end
  end
  w.answerLineHost = lineHost

  w.panel = {}
  for i = 1, ANSWER_ROWS do
    local fs = C.Label(lineHost, "body", "")
    if type(fs) == "table" then
      placeLine(fs, lineHost, T.space.sm + (i - 1) * ROW_H)
      call(fs, "SetJustifyH", "LEFT")
      call(fs, "Hide")
      w.panel[i] = fs
    end
  end

  -- The clickable zone rows share the answer lines' rows: a zone line
  -- whose map ID is sourced (FG.MapIDFor) draws as a button over its
  -- row instead of a plain line; a click opens the world map at the
  -- zone and drops the waypoint on the player's nearest recorded find
  -- there, when they have one; failing that, on the floor's farming
  -- pin for a drop material whose camp carries sourced coordinates
  -- (FG.FloorPin). An unsourced zone keeps the plain line, and a zone
  -- with neither a find nor a pin just opens the map.
  w.zoneRows = {}
  for i = 1, ANSWER_ROWS do
    local btn = C.NewFrame("Button", nil, lineHost, "BackdropTemplate")
    if type(btn) == "table" then
      call(btn, "SetHeight", ROW_H)
      placeZone(btn, lineHost, T.space.sm + (i - 1) * ROW_H)
      -- The hover card's surface, the material rows' own (the QW9
      -- language, extended to the zone rows so both lists hover the
      -- same way): a fill and a hairline edge, both transparent at
      -- rest (paintRowHover owns the colours).
      if type(btn.SetBackdrop) == "function" then
        pcall(btn.SetBackdrop, btn, {
          bgFile = T.tex.solid, edgeFile = T.tex.edge, tile = false,
          edgeSize = T.size.windowEdge, insets = T.inset.edge,
        })
        paintRowHover(btn, false)
      end
      local fs = C.Label(btn, "body", "")
      if type(fs) == "table" then
        call(fs, "SetPoint", "LEFT", btn, "LEFT", T.space.xs, 0)
        -- The label spans the row (audit round 2, V-C): anchored on the
        -- left alone it had no width to wrap against, so a long zone line
        -- could never be measured — the stacking pass now advances zone
        -- rows by the label's measured height, like plain lines.
        call(fs, "SetPoint", "RIGHT", btn, "RIGHT", -T.space.xs, 0)
        call(fs, "SetJustifyH", "LEFT")
      end
      btn.label = fs
      if type(btn.SetScript) == "function" then
        pcall(btn.SetScript, btn, "OnClick", function()
          local zone = btn._zone
          if type(zone) ~= "string" or type(FG) ~= "table" then return end
          local x, y
          if type(btn._material) == "string" then
            local place = FG.CurrentPlace()
            local spot = FG.NearestFind(btn._material, zone, place.x, place.y)
            if spot then
              x, y = spot.x, spot.y
            else
              local pin = FG.FloorPin(btn._material, zone)
              if pin then x, y = pin.x, pin.y end
            end
          end
          FG.OpenZoneMap(zone, x, y)
        end)
        pcall(btn.SetScript, btn, "OnEnter", function()
          paintRowHover(btn, true)
        end)
        pcall(btn.SetScript, btn, "OnLeave", function()
          paintRowHover(btn, false)
        end)
      end
      call(btn, "EnableMouse", false)
      call(btn, "Hide")
      w.zoneRows[i] = btn
    end
  end

  if type(T) == "table" and type(T.Button) == "function" then
    w.pinButton = T.Button(answerHost, "Show on map", {
      style = "crimson",
      font = "small",
      onClick = function() TAB.ShowPin() end,
    })
  end
  if type(w.pinButton) ~= "table" then
    w.pinButton = C.NewFrame("Button", nil, answerHost, "UIPanelButtonTemplate")
      or C.NewFrame("Button", nil, answerHost)
    if type(w.pinButton) == "table" then
      if type(w.pinButton.SetText) == "function" then
        pcall(w.pinButton.SetText, w.pinButton, "Show on map")
      end
      if type(w.pinButton.SetScript) == "function" then
        pcall(w.pinButton.SetScript, w.pinButton, "OnClick", function()
          TAB.ShowPin()
        end)
      end
    end
  end
  if type(w.pinButton) == "table" then
    call(w.pinButton, "SetSize", sizeToken("pinButtonW", 120),
      sizeToken("pinButtonH", 22))
    call(w.pinButton, "SetPoint", "BOTTOMLEFT", answerHost, "BOTTOMLEFT",
      T.space.md, T.space.sm)
    call(w.pinButton, "Hide")
  end
  return w
end

local function sayOff(host)
  local C = W and W.UI
  if type(C) ~= "table" or type(host) ~= "table" then return end
  if type(TAB.offLabel) ~= "table" then
    local fs = C.Label(host, "display", "")
    if type(fs) ~= "table" then return end
    setText(fs, "", "textMuted")
    call(fs, "SetPoint", "TOPLEFT", host, "TOPLEFT", T.space.md, -T.space.md)
    TAB.offLabel = fs
  end
  setText(TAB.offLabel, W.MODULE_OFF_TEXT.forager)
  call(TAB.offLabel, "Show")
end

--- Place the pin for the selected material (§7.3). The zone resolves
--- through FG.MapIDFor — the sourced table the zone rows already use —
--- never by scanning the client's map IDs and matching the localized
--- name (a hitch on every click, and wrong on any client whose zone
--- names differ). The waypoint attempt itself stays guarded: any
--- refusal degrades to a printed line, never an error (the design's
--- fail-quiet rule for client surfaces).
function TAB.ShowPin()
  local name = type(FG) == "table" and FG.SelectedMaterial() or nil
  if not name then return false end
  local place = FG.CurrentPlace()
  local zone, pin = TAB.PinTarget(name, place.x, place.y)
  if not zone or not pin then
    if type(pkg.Print) == "function" then
      pkg.Print("Forager: " .. TAB.NO_SPOT_LINE)
    end
    return false
  end
  FG.SetPin(name, zone, pin)
  local mapID = type(FG.MapIDFor) == "function" and FG.MapIDFor(zone) or nil
  local cmap = rawget(_G, "C_Map")
  if mapID and type(cmap) == "table" and type(cmap.SetUserWaypoint) == "function" then
    local point = { uiMapID = mapID, position = { x = pin.x, y = pin.y } }
    local uiPoint = rawget(_G, "UiMapPoint")
    if type(uiPoint) == "table" and type(uiPoint.CreateFromCoordinates) == "function" then
      local okP, p = pcall(uiPoint.CreateFromCoordinates, mapID, pin.x, pin.y)
      if okP and p then point = p end
    end
    -- True means the waypoint LANDED (audit round 2, B21): the old line
    -- returned true on the attempt alone, so a client that refused the
    -- waypoint still got a success answer from the button.
    local okSet = pcall(cmap.SetUserWaypoint, point)
    if not okSet then return false end
    -- And the map opens on the pinned zone, the way a zone-row click opens
    -- it (FG.OpenZoneMap): "Show on map" that never shows the map was the
    -- other half of the same finding.
    if type(FG.OpenZoneMap) == "function" then pcall(FG.OpenZoneMap, zone) end
    return true
  end
  return false
end

--- The tab's renderer.
--- The On the Grind header checkbox's write path: open or close the
--- ledger window. A disabled On the Grind module refuses (the checkbox
--- snaps back on the next sync) — the module's own Pack Settings switch
--- stays the one place modules are turned on and off.
function TAB.ToggleOnTheGrind(checked)
  local otw = pkg.OnTheGrindWindow
  if type(otw) ~= "table" then return end
  if type(pkg.IsModuleEnabled) == "function" then
    local okE, on = pcall(pkg.IsModuleEnabled, "OnTheGrind")
    if okE and on ~= true then
      TAB.SyncOnTheGrindToggle()
      return
    end
  end
  if checked then
    if type(otw.Open) == "function" then pcall(otw.Open) end
  else
    if type(otw.Close) == "function" then pcall(otw.Close) end
  end
  TAB.SyncOnTheGrindToggle()
end

--- Read the ledger window's visibility back into the header checkbox, and
--- grey the box when the On the Grind module itself is off. Called on
--- every Render, so opening or closing the window any other way (the
--- window's own close button, /otg) is reflected the next time this page
--- is shown.
function TAB.SyncOnTheGrindToggle()
  local w = TAB.widgets
  if type(w) ~= "table" or type(w.otgCheck) ~= "table" then return end
  local shown = false
  local otw = pkg.OnTheGrindWindow
  if type(otw) == "table" and type(otw.IsShown) == "function" then
    local okS, s = pcall(otw.IsShown)
    shown = okS and s == true
  end
  call(w.otgCheck, "SetChecked", shown)
  local enabled = true
  if type(pkg.IsModuleEnabled) == "function" then
    local okE, on = pcall(pkg.IsModuleEnabled, "OnTheGrind")
    if okE and on ~= true then enabled = false end
  end
  if enabled then
    call(w.otgCheck, "Enable")
  else
    call(w.otgCheck, "Disable")
  end
end

function TAB.Render()
  local host = W.hosts and W.hosts.forager
  if type(host) ~= "table" then return false end
  local enabled = false
  if type(pkg.IsModuleEnabled) == "function" then
    local ok, on = pcall(pkg.IsModuleEnabled, "Forager")
    enabled = ok and on == true
  end
  if not enabled or type(FG) ~= "table" then
    if type(TAB.widgets) == "table" then
      for _, btn in ipairs(TAB.widgets.rows or {}) do call(btn, "Hide") end
      for _, fs in ipairs(TAB.widgets.panel or {}) do call(fs, "Hide") end
      for _, btn in ipairs(TAB.widgets.zoneRows or {}) do call(btn, "Hide") end
      if type(TAB.widgets.coverage) == "table" then call(TAB.widgets.coverage, "Hide") end
      if type(TAB.widgets.otgCheck) == "table" then call(TAB.widgets.otgCheck, "Hide") end
      if type(TAB.widgets.pinButton) == "table" then call(TAB.widgets.pinButton, "Hide") end
      if type(TAB.widgets.scroll) == "table" then call(TAB.widgets.scroll, "Hide") end
      if type(TAB.widgets.answerScroll) == "table" then call(TAB.widgets.answerScroll, "Hide") end
      if type(TAB.widgets.listPanel) == "table" then call(TAB.widgets.listPanel, "Hide") end
      if type(TAB.widgets.answerPanel) == "table" then call(TAB.widgets.answerPanel, "Hide") end
      if type(TAB.widgets.band) == "table" then call(TAB.widgets.band, "Hide") end
      if type(TAB.widgets.searchBox) == "table" then call(TAB.widgets.searchBox, "Hide") end
      if type(TAB.widgets.searchField) == "table" then call(TAB.widgets.searchField, "Hide") end
      if type(TAB.widgets.searchHint) == "table" then call(TAB.widgets.searchHint, "Hide") end
    end
    sayOff(host)
    return false
  end
  if type(TAB.offLabel) == "table" then call(TAB.offLabel, "Hide") end
  local w = build(host)
  if not w then return false end
  if type(w.coverage) == "table" then call(w.coverage, "Show") end
  if type(w.otgCheck) == "table" then call(w.otgCheck, "Show") end
  if type(w.searchBox) == "table" then
    -- The field is the box's and the hint's parent: the module-off branch
    -- hides it, so the on-branch has to bring it back (the children alone
    -- would stay invisible behind it).
    if type(w.searchField) == "table" then call(w.searchField, "Show") end
    -- The box is the filter's one source of truth: read what is in it.
    if type(w.searchBox.GetText) == "function" then
      local okQ, txt = pcall(w.searchBox.GetText, w.searchBox)
      if okQ then TAB.searchQuery = type(txt) == "string" and txt or "" end
    end
    call(w.searchBox, "Show")
    if type(w.searchHint) == "table" then
      if TAB.searchQuery == "" then call(w.searchHint, "Show")
      else call(w.searchHint, "Hide") end
    end
  end
  TAB.SyncOnTheGrindToggle()
  if type(w.scroll) == "table" then call(w.scroll, "Show") end
  if type(w.listPanel) == "table" then call(w.listPanel, "Show") end
  if type(w.answerPanel) == "table" then call(w.answerPanel, "Show") end

  local profs = FG.Professions()
  local rows = TAB.ListRows(profs, TAB.searchQuery)
  local selected = FG.SelectedMaterial()
  if not selected then
    local relevant = FG.OrderedMaterials(profs)
    if relevant and relevant[1] then
      selected = relevant[1].name
      FG.SelectMaterial(selected)
    elseif rows[1] and rows[1].name then
      selected = rows[1].name
      FG.SelectMaterial(selected)
    end
  end
  local selectedRowIndex = nil
  for i, btn in ipairs(w.rows) do
    local row = rows[i]
    if row and type(btn) == "table" then
      paintRowHover(btn, false)
      -- A header row wears the diamond and its label moves past it;
      -- every other row keeps the plain left and no ornament.
      if type(btn.ornament) == "table" then
        if row.header then call(btn.ornament, "Show") else call(btn.ornament, "Hide") end
      end
      if type(btn.label) == "table" then
        call(btn.label, "ClearAllPoints")
        call(btn.label, "SetPoint", "LEFT", btn, "LEFT",
          row.header and (T.space.xs + T.space.sm + T.space.xs) or T.space.xs, 0)
      end
      if row.header then
        btn._material = nil
        setText(btn.label, row.header, row.dimmed and "textDim" or "accent")
        call(btn, "EnableMouse", false)
      elseif row.divider then
        btn._material = nil
        setText(btn.label, "— not your professions —", "textDim")
        call(btn, "EnableMouse", false)
      else
        btn._material = row.name
        local token = row.dimmed and "textDim" or "text"
        if row.name == selected then
          token = "accent"
          selectedRowIndex = i
        end
        setText(btn.label, row.name, token)
        call(btn, "EnableMouse", true)
      end
      call(btn, "Show")
    elseif type(btn) == "table" then
      call(btn, "Hide")
    end
  end

  -- The material list's scroll range, stated the way the answer's
  -- is below (outside audit MP-5): the content's height minus the
  -- viewport, floored at 0 — and a stale position pulled back into
  -- range. The list wheel clamps to it, so the guide can no longer
  -- be wheeled past its last row into blank space.
  -- The content height is the POPULATED rows' height, never the
  -- scroll child's: build sizes the child to the full row pool
  -- (MAX_ROWS * ROW_H) whatever is painted, so the child's own
  -- height overstates the content by every unpainted pool slot —
  -- the first cut of MP-5 read the child's height and the wheel
  -- stopped that many rows past the last row, over blank space
  -- (live on 0.3.89-beta). The rows are already in hand above.
  local listContentH = math.min(#rows, MAX_ROWS) * ROW_H
  local listViewH = 0
  if type(w.scroll) == "table" and type(w.scroll.GetHeight) == "function" then
    local okH, hv = pcall(w.scroll.GetHeight, w.scroll)
    if okH and type(hv) == "number" then listViewH = hv end
  end
  w.listScrollMax = math.max(0, listContentH - listViewH)
  if type(w.listScroll) == "table" then w.listScroll:SetRange(w.listScrollMax) end
  if type(w.scroll) == "table"
    and type(w.scroll.GetVerticalScroll) == "function"
    and type(w.scroll.SetVerticalScroll) == "function" then
    local okS, cur = pcall(w.scroll.GetVerticalScroll, w.scroll)
    local curPos = (okS and type(cur) == "number") and cur or 0
    if curPos > w.listScrollMax then
      curPos = w.listScrollMax
      pcall(w.scroll.SetVerticalScroll, w.scroll, curPos)
    end
    -- When OpenLookup (or a click) switches to a newly selected material
    -- outside the visible list viewport, scroll it into view cleanly.
    if w.answerFor ~= selected and type(selectedRowIndex) == "number" then
      local rowTop = (selectedRowIndex - 1) * ROW_H
      local rowBot = selectedRowIndex * ROW_H
      local target = nil
      if listViewH > 0 then
        if rowTop < curPos then
          target = rowTop
        elseif rowBot > curPos + listViewH then
          target = rowBot - listViewH
        end
      elseif rowTop > 0 then
        target = rowTop
      end
      if target ~= nil then
        if target < 0 then target = 0 end
        if target > w.listScrollMax then target = w.listScrollMax end
        pcall(w.scroll.SetVerticalScroll, w.scroll, target)
      end
    end
    if type(w.listScroll) == "table" then w.listScroll:Sync() end
  end

  local lines = {}
  if selected then
    lines = TAB.AnswerLines(selected, profs)
  end
  local relevant = FG.OrderedMaterials(profs)
  if #relevant == 0 and not selected then
    lines = { { text = TAB.NO_PROF_LINE, token = "textMuted" } }
  end
  -- The header band carries the material's name when an answer is on
  -- the panel: the name line leaves the column, the band shows, and the
  -- whole column hangs below the band. Without an answer (the
  -- no-profession line) the band hides and the column starts at the top.
  local showBand = selected ~= nil and #lines > 0 and lines[1].text == selected
  local drawLines = lines
  if showBand then
    drawLines = {}
    for i = 2, #lines do drawLines[#drawLines + 1] = lines[i] end
  end
  -- The pool is finite (ANSWER_ROWS slots): an answer longer than
  -- the pool keeps its first slots and states the rest in the last
  -- one — counted, never silently dropped (audit B1). Within the
  -- pool the scroll reaches every line; beyond it, this line is
  -- what honesty looks like.
  if #drawLines > ANSWER_ROWS then
    local kept = {}
    for i = 1, ANSWER_ROWS - 1 do kept[i] = drawLines[i] end
    kept[ANSWER_ROWS] = {
      text = "...and " .. (#drawLines - (ANSWER_ROWS - 1)) .. " more",
      token = "textMuted",
    }
    drawLines = kept
  end
  if type(w.band) == "table" then
    if showBand then
      setText(w.bandName, selected, "text")
      call(w.band, "Show")
    else
      call(w.band, "Hide")
    end
  end
  local answerHost = type(w.answerHost) == "table" and w.answerHost or host
  local lineHost = type(w.answerLineHost) == "table" and w.answerLineHost or answerHost
  -- The scroll hangs under the band when the band shows, at the
  -- panel's top when it does not — the clearances the column's old
  -- top offset carried, moved to the viewport so the content itself
  -- always starts at its own top.
  if type(w.answerScroll) == "table" then
    local clear = T.space.sm
    if showBand then clear = T.space.sm + TAB.HEADER_BAND_H + T.space.sm end
    call(w.answerScroll, "ClearAllPoints")
    call(w.answerScroll, "SetPoint", "TOPLEFT", answerHost, "TOPLEFT", 0, -clear)
    call(w.answerScroll, "SetPoint", "BOTTOMRIGHT", answerHost, "BOTTOMRIGHT",
      0, T.space.sm + sizeToken("pinButtonH", 22) + T.space.xs)
    call(w.answerScroll, "Show")
  end
  -- A new material starts at the top of its answer.
  if w.answerFor ~= selected then
    w.answerFor = selected
    if type(w.answerScroll) == "table"
      and type(w.answerScroll.SetVerticalScroll) == "function" then
      pcall(w.answerScroll.SetVerticalScroll, w.answerScroll, 0)
    end
  end
  -- Content first, placement second: what each slot shows decides how
  -- much vertical room it takes, and a wrapped line can only be
  -- measured once its text is set. slotKind records the outcome of the
  -- show/hide decisions below for the stacking pass that follows.
  local slotKind = {}
  for i, fs in ipairs(w.panel) do
    local line = drawLines[i]
    local btn = type(w.zoneRows) == "table" and w.zoneRows[i] or nil
    local clickable = line and type(line.zone) == "string"
      and type(FG.MapIDFor) == "function" and FG.MapIDFor(line.zone) ~= nil
    if line and clickable and type(btn) == "table" then
      -- A sourced zone row is a button; its plain line stays hidden.
      paintRowHover(btn, false)
      btn._zone = line.zone
      btn._material = selected
      btn._token = line.token
      setText(btn.label, line.text, line.token)
      call(btn, "EnableMouse", true)
      call(btn, "Show")
      if type(fs) == "table" then call(fs, "Hide") end
      slotKind[i] = "zone"
    elseif line and type(fs) == "table" then
      setText(fs, line.text, line.token)
      call(fs, "Show")
      if type(btn) == "table" then
        btn._zone = nil
        call(btn, "EnableMouse", false)
        call(btn, "Hide")
      end
      slotKind[i] = "line"
    elseif type(fs) == "table" then
      call(fs, "Hide")
      if type(btn) == "table" then
        btn._zone = nil
        call(btn, "EnableMouse", false)
        call(btn, "Hide")
      end
    end
  end

  -- The child's width was measured once at build, when the panel
  -- may not have been laid out yet and the host read 0 — restate it
  -- from the host BEFORE the stacking pass, whenever the host has a
  -- real width, so wrapped line heights settle on the first render.
  -- A host still reading 0 leaves the built width alone.
  if type(w.answerContent) == "table" then
    local widthHost = type(w.answerHost) == "table" and w.answerHost or w.answerScroll
    local okW, hw = call(widthHost, "GetWidth")
    if okW and type(hw) == "number" and hw > 0 then
      -- Less the cue's gutter, on the same terms as the build above.
      if hw > T.size.scrollCueGutter then hw = hw - T.size.scrollCueGutter end
      call(w.answerContent, "SetWidth", hw)
    end
  end

  -- The stacking pass: each slot hangs where the slots above it ended.
  -- A plain line advances by its measured height (lineAdvance), and so
  -- does a zone button (audit round 2, V-C) — the button's label is
  -- measured the same way, and the button grows to fit it. A hidden slot
  -- advances by nothing — so a wrapped line pushes everything below it
  -- down instead of printing over the next line, and unwrapped answers
  -- keep the old pitch. The offset starts at 0, the scroll child's
  -- origin (#219), and advances by measured height from there.
  local yOff = 0
  for i = 1, #w.panel do
    local fs = w.panel[i]
    local zb = type(w.zoneRows) == "table" and w.zoneRows[i] or nil
    if type(fs) == "table" then placeLine(fs, lineHost, yOff) end
    if type(zb) == "table" then placeZone(zb, lineHost, yOff) end
    if slotKind[i] == "line" then
      yOff = yOff + lineAdvance(fs)
    elseif slotKind[i] == "zone" then
      local adv = lineAdvance(type(zb) == "table" and zb.label or nil)
      if type(zb) == "table" then call(zb, "SetHeight", adv) end
      yOff = yOff + adv
    end
  end
  -- The scroll's range is the stacked column minus the viewport:
  -- state it, size the child to the column, and pull a stale scroll
  -- position back into range (a shorter answer after a long one).
  if type(w.answerContent) == "table" then
    call(w.answerContent, "SetHeight", yOff)
  end
  local viewH = 0
  if type(w.answerScroll) == "table"
    and type(w.answerScroll.GetHeight) == "function" then
    local okH, hv = pcall(w.answerScroll.GetHeight, w.answerScroll)
    if okH and type(hv) == "number" then viewH = hv end
  end
  w.answerScrollMax = math.max(0, yOff - viewH)
  if type(w.answerScrollList) == "table" then w.answerScrollList:SetRange(w.answerScrollMax) end
  if type(w.answerScroll) == "table"
    and type(w.answerScroll.GetVerticalScroll) == "function"
    and type(w.answerScroll.SetVerticalScroll) == "function" then
    local okS, cur = pcall(w.answerScroll.GetVerticalScroll, w.answerScroll)
    if okS and type(cur) == "number" and cur > w.answerScrollMax then
      pcall(w.answerScroll.SetVerticalScroll, w.answerScroll, w.answerScrollMax)
    end
    if type(w.answerScrollList) == "table" then w.answerScrollList:Sync() end
  end

  if type(w.pinButton) == "table" then
    local place = FG.CurrentPlace()
    local zone = selected and TAB.PinTarget(selected, place.x, place.y) or nil
    if zone then
      call(w.pinButton, "Show")
    else
      call(w.pinButton, "Hide")
    end
  end
  return true
end

if type(W) == "table" and type(W.OnSelect) == "function" then
  W.OnSelect("forager", TAB.Render)
end
