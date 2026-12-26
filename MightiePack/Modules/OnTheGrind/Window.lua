-- MightiePack / Modules / OnTheGrind — the floating ledger window.
--
-- Its own small window (not a tab in the pack window): expanded card with the
-- live value, g/h, stat rows, loot list and the Start / Pause / New controls,
-- and a one-line collapsed strip that can be toggled from the header or
-- `/otg collapse`. Built from Theme.lua tokens and primitives only — no
-- inline colours or texture paths (tests/theme_tokens_spec.lua).

local _, pkg = ...

local T = pkg.Theme
if type(T) ~= "table" then
  error("MightiePack/Modules/OnTheGrind/Window.lua needs MightiePack/Theme.lua loaded first", 0)
end

local O = pkg.OnTheGrind
if type(O) ~= "table" then
  error("MightiePack/Modules/OnTheGrind/Window.lua needs Modules/OnTheGrind/Core.lua loaded first", 0)
end

local W = {}
pkg.OnTheGrindWindow = W

local function call(obj, name, ...)
  if type(obj) ~= "table" or type(obj[name]) ~= "function" then return false end
  local ok, r = pcall(obj[name], obj, ...)
  return ok, r
end

local PAD = T.space.md
local WIDTH = 340
-- 340 is the width the window was designed at: the footer buttons
-- (Start / New / mode / Options) are fixed-size and anchored from the
-- left, so any narrower and Options runs off the panel (owner's
-- in-game find, Dec 16, 2026). Wider is free up to MAX_W.
local MIN_W = 340
local MAX_W = 560
local HEADER_H = 56
local ROW_H = 18
local LIST_TOP = 104
local FOOTER_H = 24
local COLLAPSED_H = 44
local MAX_ROWS = 10
-- The resize grip never makes the window shorter than this many loot rows,
-- even though the row clamp itself still allows a hand-edited 1.
local RESIZE_MIN_ROWS = 3

local function clampedRows()
  local n = tonumber(O.Settings().listRows) or 8
  n = math.floor(n)
  if n < 1 then n = 1 end
  if n > MAX_ROWS then n = MAX_ROWS end
  return n
end

local function clampedWidth(w)
  w = tonumber(w) or WIDTH
  w = math.floor(w)
  if w < MIN_W then w = MIN_W end
  if w > MAX_W then w = MAX_W end
  return w
end

local function savedWidth()
  return clampedWidth(O.Settings().windowWidth)
end

-- The loot rows are built once at the default width; this re-fits them to
-- the frame's current width (called on every refresh, so a resize — live or
-- restored — never leaves a row narrower than the window).
local function layoutRows()
  if type(W.rows) ~= "table" then return end
  local w = savedWidth()
  if type(W.frame) == "table" then
    local ok, fw = call(W.frame, "GetWidth")
    if ok and type(fw) == "number" and fw > 0 then w = clampedWidth(fw) end
  end
  local rowW = w - PAD * 2
  for i = 1, MAX_ROWS do
    local row = W.rows[i]
    if type(row) == "table" then call(row, "SetWidth", rowW) end
  end
end

local function expandedHeight(rows)
  return HEADER_H + LIST_TOP + rows * ROW_H + T.space.sm + FOOTER_H + PAD
end

local function clockText(sec)
  sec = math.floor(tonumber(sec) or 0)
  if sec < 0 then sec = 0 end
  local h = math.floor(sec / 3600)
  local m = math.floor((sec % 3600) / 60)
  local s = sec % 60
  if h > 0 then return ("%d:%02d:%02d"):format(h, m, s) end
  return ("%02d:%02d"):format(m, s)
end

local function setText(fs, text)
  if type(fs) == "table" then call(fs, "SetText", text or "") end
end

local function setButtonText(btn, text)
  if type(btn) ~= "table" then return end
  call(btn, "SetText", text or "")
  if type(btn._label) == "table" then call(btn._label, "SetText", text or "") end
end

local function qualityColorOf(quality)
  local qc = rawget(_G, "GetItemQualityColor")
  if type(qc) ~= "function" then return nil end
  local ok, r, g, b = pcall(qc, tonumber(quality) or 1)
  if ok and type(r) == "number" and type(g) == "number" and type(b) == "number" then
    return r, g, b
  end
  return nil
end

local function hideItemTooltip()
  local tip = rawget(_G, "GameTooltip")
  if type(tip) == "table" and type(tip.Hide) == "function" then
    pcall(tip.Hide, tip)
  end
end

-- ── Header + body build ───────────────────────────────────────────────────
local function buildHeader(f)
  W.title = T.Text(f, "display", "hearthCream", "On the Grind")
  if type(W.title) == "table" then
    T.HeadingFont(W.title)
    call(W.title, "SetPoint", "TOPLEFT", f, "TOPLEFT", PAD, -PAD)
  end

  W.closeBtn = T.Button(f, "x", {
    font = "small",
    onClick = function() W.Close() end,
  })
  if type(W.closeBtn) == "table" then
    call(W.closeBtn, "SetSize", 22, 22)
    call(W.closeBtn, "SetPoint", "TOPRIGHT", f, "TOPRIGHT", -PAD, -PAD)
  end

  W.collapseBtn = T.Button(f, "-", {
    font = "small",
    onClick = function()
      local s = O.Settings()
      s.collapsed = not s.collapsed
      W.Refresh()
    end,
    onEnter = function(self)
      T.Tooltip(self, "Collapse", "Shrink On the Grind to its one-line strip.")
    end,
    onLeave = function() T.HideTooltip() end,
  })
  if type(W.collapseBtn) == "table" then
    call(W.collapseBtn, "SetSize", 22, 22)
    call(W.collapseBtn, "SetPoint", "TOPRIGHT", W.closeBtn or f, "TOPLEFT", -T.space.xs, 0)
  end

  W.zone = T.Text(f, "small", "textMuted", "")
  if type(W.zone) == "table" then
    call(W.zone, "SetPoint", "TOPLEFT", f, "TOPLEFT", PAD, -(PAD + 24))
    call(W.zone, "SetPoint", "RIGHT", f, "RIGHT", -PAD, -(PAD + 24))
    call(W.zone, "SetJustifyH", "LEFT")
  end
end

local function buildContent(f)
  local content = T.NewFrame("Frame", nil, f)
  if type(content) ~= "table" then return nil end
  W.content = content
  call(content, "SetPoint", "TOPLEFT", f, "TOPLEFT", 0, -HEADER_H)
  call(content, "SetPoint", "TOPRIGHT", f, "TOPRIGHT", 0, -HEADER_H)
  call(content, "SetPoint", "BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  call(content, "SetPoint", "BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)

  W.hero = T.Text(content, "display", "accent", "0c")
  if type(W.hero) == "table" then
    T.SetFont(W.hero, 26)
    T.HeadingFont(W.hero)
    call(W.hero, "SetPoint", "TOPLEFT", content, "TOPLEFT", PAD, -10)
    call(W.hero, "SetJustifyH", "LEFT")
  end
  W.gph = T.Text(content, "small", "textMuted", "0c/hr")
  if type(W.gph) == "table" then
    call(W.gph, "SetPoint", "TOPRIGHT", content, "TOPRIGHT", -PAD, -22)
    call(W.gph, "SetJustifyH", "RIGHT")
  end

  W.itemsLabel = T.Text(content, "small", "textMuted", "Items looted")
  if type(W.itemsLabel) == "table" then
    call(W.itemsLabel, "SetPoint", "TOPLEFT", content, "TOPLEFT", PAD, -56)
  end
  W.itemsValue = T.Text(content, "small", "text", "0")
  if type(W.itemsValue) == "table" then
    call(W.itemsValue, "SetPoint", "TOPRIGHT", content, "TOPRIGHT", -PAD, -56)
    call(W.itemsValue, "SetJustifyH", "RIGHT")
  end

  W.currencyLabel = T.Text(content, "small", "textMuted", "Currency looted")
  if type(W.currencyLabel) == "table" then
    call(W.currencyLabel, "SetPoint", "TOPLEFT", content, "TOPLEFT", PAD, -74)
  end
  W.currencyValue = T.Text(content, "small", "text", "0c")
  if type(W.currencyValue) == "table" then
    call(W.currencyValue, "SetPoint", "TOPRIGHT", content, "TOPRIGHT", -PAD, -74)
    call(W.currencyValue, "SetJustifyH", "RIGHT")
  end

  local rule = T.Rule(content, "sectionRule")
  if type(rule) == "table" then
    call(rule, "SetPoint", "TOPLEFT", content, "TOPLEFT", PAD, -94)
    call(rule, "SetPoint", "TOPRIGHT", content, "TOPRIGHT", -PAD, -94)
  end

  W.empty = T.Text(content, "small", "textDim", "No loot yet this session.")
  if type(W.empty) == "table" then
    call(W.empty, "SetPoint", "TOPLEFT", content, "TOPLEFT", PAD, -LIST_TOP)
  end

  W.rows = {}
  for i = 1, MAX_ROWS do
    local row = T.NewFrame("Frame", nil, content)
    if type(row) == "table" then
      call(row, "SetSize", WIDTH - PAD * 2, ROW_H)
      call(row, "SetPoint", "TOPLEFT", content, "TOPLEFT", PAD,
        -(LIST_TOP + (i - 1) * ROW_H))
      call(row, "EnableMouse", true)

      local value = T.Text(row, "small", "accent", "0c")
      if type(value) == "table" then
        call(value, "SetWidth", 88)
        call(value, "SetPoint", "RIGHT", row, "RIGHT", 0, 0)
        call(value, "SetJustifyH", "RIGHT")
      end
      local name = T.Text(row, "small", "text", "")
      if type(name) == "table" then
        call(name, "SetPoint", "LEFT", row, "LEFT", 0, 0)
        call(name, "SetPoint", "RIGHT", value or row, "LEFT", -T.space.xs, 0)
        call(name, "SetJustifyH", "LEFT")
      end
      row._name = name
      row._value = value
      row._link = nil

      call(row, "SetScript", "OnEnter", function(self)
        local tip = rawget(_G, "GameTooltip")
        if type(tip) == "table" and type(self._link) == "string"
          and type(tip.SetHyperlink) == "function" then
          pcall(tip.SetOwner, tip, self, "ANCHOR_RIGHT")
          pcall(tip.SetHyperlink, tip, self._link)
          if type(tip.Show) == "function" then pcall(tip.Show, tip) end
        end
      end)
      call(row, "SetScript", "OnLeave", hideItemTooltip)
      call(row, "Hide")
      W.rows[i] = row
    end
  end

  W.startBtn = T.Button(content, "Start", {
    font = "small",
    onClick = function()
      if not O.IsRunning() then
        O.Start()
      else
        O.TogglePause()
      end
      W.Refresh()
    end,
  })
  if type(W.startBtn) == "table" then
    call(W.startBtn, "SetSize", 72, FOOTER_H)
    call(W.startBtn, "SetPoint", "BOTTOMLEFT", content, "BOTTOMLEFT", PAD, PAD)
  end

  W.newBtn = T.Button(content, "New", {
    font = "small",
    onClick = function()
      O.New()
      W.Refresh()
    end,
    onEnter = function(self)
      T.Tooltip(self, "New session", "Saves this session to history and starts a fresh one.")
    end,
    onLeave = function() T.HideTooltip() end,
  })
  if type(W.newBtn) == "table" then
    call(W.newBtn, "SetSize", 52, FOOTER_H)
    call(W.newBtn, "SetPoint", "LEFT", W.startBtn or content, "RIGHT", T.space.sm, 0)
  end

  W.modeBtn = T.Button(content, "Detail", {
    font = "small",
    onClick = function()
      local s = O.Settings()
      s.summaryMode = not s.summaryMode
      W.Refresh()
    end,
    onEnter = function(self)
      T.Tooltip(self, "Loot list view", "Detail: stacked per item, most recent loot first. Summary: stacked per item, highest value first.")
    end,
    onLeave = function() T.HideTooltip() end,
  })
  if type(W.modeBtn) == "table" then
    call(W.modeBtn, "SetSize", 72, FOOTER_H)
    call(W.modeBtn, "SetPoint", "LEFT", W.newBtn or W.startBtn or content, "RIGHT", T.space.sm, 0)
  end

  W.optionsBtn = T.Button(content, "Options", {
    font = "small",
    onClick = function() W.ToggleOptions() end,
  })
  if type(W.optionsBtn) == "table" then
    call(W.optionsBtn, "SetSize", 64, FOOTER_H)
    call(W.optionsBtn, "SetPoint", "LEFT", W.modeBtn or W.newBtn or content, "RIGHT", T.space.sm, 0)
  end
  return content
end

local function buildStrip(f)
  local strip = T.NewFrame("Frame", nil, f)
  if type(strip) ~= "table" then return nil end
  W.strip = strip
  call(strip, "SetAllPoints", f)

  W.stripTitle = T.Text(strip, "small", "hearthCream", "On the Grind")
  if type(W.stripTitle) == "table" then
    call(W.stripTitle, "SetPoint", "LEFT", strip, "LEFT", PAD, 0)
  end
  W.stripValue = T.Text(strip, "small", "accent", "0c")
  if type(W.stripValue) == "table" then
    call(W.stripValue, "SetPoint", "LEFT", W.stripTitle or strip, "RIGHT", T.space.sm, 0)
  end
  W.stripGph = T.Text(strip, "small", "textMuted", "0c/hr")
  if type(W.stripGph) == "table" then
    call(W.stripGph, "SetPoint", "LEFT", W.stripValue or strip, "RIGHT", T.space.sm, 0)
  end

  W.stripClose = T.Button(strip, "x", {
    font = "small",
    onClick = function() W.Close() end,
  })
  if type(W.stripClose) == "table" then
    call(W.stripClose, "SetSize", 22, 22)
    call(W.stripClose, "SetPoint", "RIGHT", strip, "RIGHT", -T.space.sm, 0)
  end
  W.stripExpand = T.Button(strip, "+", {
    font = "small",
    onClick = function()
      local s = O.Settings()
      s.collapsed = false
      W.Refresh()
    end,
  })
  if type(W.stripExpand) == "table" then
    call(W.stripExpand, "SetSize", 22, 22)
    call(W.stripExpand, "SetPoint", "RIGHT", W.stripClose or strip, "LEFT", -T.space.xs, 0)
  end
  call(strip, "Hide")
  return strip
end

local function buildOptions(f)
  if type(W.options) == "table" then return W.options end
  local p = T.Fill(f, "panelBg", {
    name = "MightiePackOnTheGrindOptions", kind = "Frame", edge = "cardLine",
  })
  if type(p) ~= "table" then return nil end
  W.options = p
  call(p, "EnableMouse", true)
  call(p, "SetPoint", "TOPLEFT", f, "TOPLEFT", PAD, -(HEADER_H + PAD))
  call(p, "SetPoint", "TOPRIGHT", f, "TOPRIGHT", -PAD, -(HEADER_H + PAD))
  call(p, "SetPoint", "BOTTOMLEFT", f, "BOTTOMLEFT", PAD, PAD)
  call(p, "SetPoint", "BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, PAD)

  local heading = T.Text(p, "heading", "accent", "Options")
  if type(heading) == "table" then
    call(heading, "SetPoint", "TOPLEFT", p, "TOPLEFT", PAD, -PAD)
  end

  local ps = pkg.OnTheGrindPriceSources

  local priceLabel = T.Text(p, "small", "textMuted", "Price source")
  if type(priceLabel) == "table" then
    call(priceLabel, "SetPoint", "TOPLEFT", p, "TOPLEFT", PAD, -52)
  end
  if type(T.Dropdown) == "function" and type(ps) == "table" then
    local dd = T.Dropdown(p, {
      width = 168,
      getLabel = function()
        return ps.Label(O.EffectiveSourceKey(O.Settings().priceSource))
      end,
      getOptions = function()
        local cur = O.EffectiveSourceKey(O.Settings().priceSource)
        local out = {}
        for _, def in ipairs(ps.Available()) do
          out[#out + 1] = {
            value = def.key, label = def.label, current = def.key == cur,
          }
        end
        return out
      end,
      onSelect = function(entry)
        if type(entry) == "table" and type(entry.value) == "string" then
          O.Settings().priceSource = entry.value
          -- Live switch: a running session adopts the new source and its
          -- entries are re-valued immediately ("on the go" — owner's test).
          if O.IsRunning() then
            O.RepriceSession(entry.value)
          end
          W.Refresh()
        end
      end,
    })
    if type(dd) == "table" and type(dd.button) == "table" then
      call(dd.button, "SetSize", 168, T.space.lg)
      call(dd.button, "SetPoint", "TOPLEFT", p, "TOPLEFT", PAD + 96, -48)
      W.priceDD = dd
    end
  end

  local qualityLabel = T.Text(p, "small", "textMuted", "Quality filter")
  if type(qualityLabel) == "table" then
    call(qualityLabel, "SetPoint", "TOPLEFT", p, "TOPLEFT", PAD, -84)
  end
  if type(T.Dropdown) == "function" then
    local qdd = T.Dropdown(p, {
      width = 168,
      getLabel = function()
        local cur = tonumber(O.Settings().qualityFilter) or 1
        for _, q in ipairs(O.QUALITY) do
          if q.value == cur then return q.label end
        end
        return "Common"
      end,
      getOptions = function()
        local cur = tonumber(O.Settings().qualityFilter) or 1
        local out = {}
        for _, q in ipairs(O.QUALITY) do
          out[#out + 1] = {
            value = q.value, label = q.label, current = q.value == cur,
          }
        end
        return out
      end,
      onSelect = function(entry)
        if type(entry) == "table" and type(entry.value) == "number" then
          O.Settings().qualityFilter = entry.value
          local s = O.GetSession()
          if type(s) == "table" and type(s.settings) == "table" then
            s.settings.qualityFilter = entry.value
          end
          W.Refresh()
        end
      end,
    })
    if type(qdd) == "table" and type(qdd.button) == "table" then
      call(qdd.button, "SetSize", 168, T.space.lg)
      call(qdd.button, "SetPoint", "TOPLEFT", p, "TOPLEFT", PAD + 96, -80)
      W.qualityDD = qdd
    end
  end

  if type(T.Checkbox) == "function" then
    local cb1 = T.Checkbox(p, {
      label = "Ignore random enchants",
      onClick = function(self, checked)
        O.Settings().ignoreRandomEnchants = checked and true or false
        W.Refresh()
      end,
    })
    if type(cb1) == "table" then
      call(cb1, "SetPoint", "TOPLEFT", p, "TOPLEFT", PAD, -120)
      W.enchantCB = cb1
    end

    local cb2 = T.Checkbox(p, {
      label = "Track crafted items",
      onClick = function(self, checked)
        O.Settings().trackCrafts = checked and true or false
        W.Refresh()
      end,
    })
    if type(cb2) == "table" then
      call(cb2, "SetPoint", "TOPLEFT", p, "TOPLEFT", PAD, -150)
      W.craftCB = cb2
    end
  end

  local done = T.Button(p, "Done", {
    font = "small",
    onClick = function() W.ToggleOptions(false) end,
  })
  if type(done) == "table" then
    call(done, "SetSize", 64, FOOTER_H)
    call(done, "SetPoint", "BOTTOMRIGHT", p, "BOTTOMRIGHT", -PAD, PAD)
  end
  call(p, "Hide")
  return p
end

local function refreshOptions()
  local s = O.Settings()
  if type(W.priceDD) == "table" and type(W.priceDD.Refresh) == "function" then
    pcall(W.priceDD.Refresh, W.priceDD)
  end
  if type(W.qualityDD) == "table" and type(W.qualityDD.Refresh) == "function" then
    pcall(W.qualityDD.Refresh, W.qualityDD)
  end
  if type(W.enchantCB) == "table" then
    call(W.enchantCB, "SetChecked", s.ignoreRandomEnchants ~= false)
  end
  if type(W.craftCB) == "table" then
    call(W.craftCB, "SetChecked", s.trackCrafts == true)
  end
end

local function applyCollapsed(collapsed)
  local f = W.frame
  if type(f) ~= "table" then return end
  W._collapsed = collapsed and true or false
  if collapsed then
    if type(W.content) == "table" then call(W.content, "Hide") end
    if type(W.options) == "table" then call(W.options, "Hide") end
    if type(W.title) == "table" then call(W.title, "Hide") end
    if type(W.zone) == "table" then call(W.zone, "Hide") end
    if type(W.closeBtn) == "table" then call(W.closeBtn, "Hide") end
    if type(W.collapseBtn) == "table" then call(W.collapseBtn, "Hide") end
    if type(W.strip) == "table" then call(W.strip, "Show") end
    call(f, "SetHeight", COLLAPSED_H)
  else
    if type(W.strip) == "table" then call(W.strip, "Hide") end
    if type(W.title) == "table" then call(W.title, "Show") end
    if type(W.zone) == "table" then call(W.zone, "Show") end
    if type(W.closeBtn) == "table" then call(W.closeBtn, "Show") end
    if type(W.collapseBtn) == "table" then call(W.collapseBtn, "Show") end
    call(f, "SetHeight", expandedHeight(clampedRows()))
    if W._optionsOpen then
      if type(W.content) == "table" then call(W.content, "Hide") end
      if type(W.options) == "table" then call(W.options, "Show") end
      refreshOptions()
    else
      if type(W.options) == "table" then call(W.options, "Hide") end
      if type(W.content) == "table" then call(W.content, "Show") end
    end
  end
end

-- ── Refresh ───────────────────────────────────────────────────────────────
function W.RefreshOptions()
  if type(W.options) == "table" and W._optionsOpen then refreshOptions() end
end

function W.ToggleOptions(force)
  if not W._Ensure() then return end
  local open = force
  if open == nil then open = not W._optionsOpen end
  W._optionsOpen = open and true or false
  if open then
    buildOptions(W.frame)
    if type(W.content) == "table" then call(W.content, "Hide") end
    if type(W.options) == "table" then
      call(W.options, "Show")
      refreshOptions()
    end
  else
    if type(W.options) == "table" then call(W.options, "Hide") end
    if type(W.content) == "table" and not W._collapsed then call(W.content, "Show") end
  end
end

function W.Refresh()
  local f = W.frame
  if type(f) ~= "table" then return end
  local st = O.State()

  if W._collapsed ~= st.collapsed then
    applyCollapsed(st.collapsed)
  end

  layoutRows()
  if type(W.grip) == "table" then
    if W._collapsed or W._optionsOpen then
      call(W.grip, "Hide")
    else
      call(W.grip, "Show")
    end
  end

  -- Expanded / collapsed labels
  if type(W.zone) == "table" then
    if st.running then
      setText(W.zone, tostring(st.zoneName or "Unknown") .. "  ·  " .. clockText(st.duration))
    else
      setText(W.zone, "Not tracking — press Start")
    end
  end
  if type(W.hero) == "table" then setText(W.hero, O.FormatMoney(st.value)) end
  if type(W.gph) == "table" then setText(W.gph, O.FormatMoney(st.gph) .. "/hr") end
  if type(W.itemsValue) == "table" then setText(W.itemsValue, tostring(st.itemCount or 0)) end
  if type(W.currencyValue) == "table" then
    setText(W.currencyValue, O.FormatMoney(st.currencyLooted))
  end

  if type(W.stripValue) == "table" then setText(W.stripValue, O.FormatMoney(st.value)) end
  if type(W.stripGph) == "table" then
    setText(W.stripGph, O.FormatMoney(st.gph) .. "/hr")
  end

  if type(W.startBtn) == "table" then
    local label = "Start"
    if st.running then
      label = st.paused and "Resume" or "Pause"
    end
    setButtonText(W.startBtn, label)
  end
  if type(W.modeBtn) == "table" then
    setButtonText(W.modeBtn, st.summaryMode and "Summary" or "Detail")
  end

  -- Loot rows
  if type(W.rows) == "table" and not W._collapsed and not W._optionsOpen then
    local limit = clampedRows()
    if not W._sizing then
      call(f, "SetHeight", expandedHeight(limit))
    end
    local rows, total = O.ViewRows(limit)
    for i = 1, MAX_ROWS do
      local row = W.rows[i]
      local entry = rows[i]
      if type(row) == "table" then
        if entry and i <= limit then
          call(row, "Show")
          local name = tostring(entry.itemName or ("item " .. tostring(entry.itemID)))
          if (tonumber(entry.quantity) or 1) > 1 then
            name = name .. " x" .. tostring(entry.quantity)
          end
          setText(row._name, name)
          setText(row._value, O.FormatMoney(entry.value))
          local r, g, b = qualityColorOf(entry.quality)
          if r and type(row._name) == "table" then
            call(row._name, "SetTextColor", r, g, b)
          end
          row._link = (type(entry.itemLink) == "string" and entry.itemLink ~= "") and entry.itemLink or nil
        else
          call(row, "Hide")
          row._link = nil
        end
      end
    end
    if type(W.empty) == "table" then
      if total == 0 then call(W.empty, "Show") else call(W.empty, "Hide") end
    end
  end

  if W._optionsOpen then refreshOptions() end
end

-- ── Frame lifecycle ───────────────────────────────────────────────────────
local function onUpdate(_, dt)
  local f = W.frame
  if type(f) ~= "table" then return end
  W._elapsed = (W._elapsed or 0) + (tonumber(dt) or 0)
  if W._elapsed >= 0.5 then
    W._elapsed = 0
    if W._optionsOpen or not (O.IsRunning() or O.IsPaused()) then return end
    local okShown, shown = call(f, "IsShown")
    if okShown and shown == true then W.Refresh() end
  end
end

local function savePosition()
  local f = W.frame
  if type(f) ~= "table" then return end
  local ok, point, _, _, x, y = pcall(f.GetPoint, f, 1)
  if ok and type(point) == "string" then
    O.Settings().position = {
      point = point, x = tonumber(x) or 0, y = tonumber(y) or 0,
    }
  end
end

-- ── Resize (owner request, Dec 16, 2026) ──────────────────────────────────
-- A grip in the bottom-right corner drags the window's size: the WIDTH is
-- free between MIN_W and MAX_W; the HEIGHT snaps to whole loot rows (the
-- row count is the window's own height currency — listRows — so a resize
-- can never leave a half-painted row). Both are persisted in the settings
-- (windowWidth / listRows) and restored on the next build. The snap runs
-- when the drag ENDS (the grip's OnMouseUp), so the drag itself is never
-- fought; the rows re-fit their width live via OnSizeChanged.
function W._FinishResize()
  local f = W.frame
  W._sizing = false
  if type(f) ~= "table" then return end
  local okW, w = call(f, "GetWidth")
  if not okW or type(w) ~= "number" then return end
  w = clampedWidth(w)
  local rows = clampedRows()
  if not W._collapsed then
    local okH, h = call(f, "GetHeight")
    if okH and type(h) == "number" then
      local over = h - (HEADER_H + LIST_TOP + T.space.sm + FOOTER_H + PAD)
      local n = math.floor(over / ROW_H + 0.5)
      if n < RESIZE_MIN_ROWS then n = RESIZE_MIN_ROWS end
      if n > MAX_ROWS then n = MAX_ROWS end
      rows = n
      O.Settings().listRows = rows
    end
    call(f, "SetSize", w, expandedHeight(rows))
  else
    call(f, "SetSize", w, COLLAPSED_H)
  end
  O.Settings().windowWidth = w
  layoutRows()
  savePosition()
  W.Refresh()
end

local function buildGrip(f)
  local grip = T.Fill(f, "panelBg", { kind = "Button", edge = "cardLine" })
  if type(grip) ~= "table" then return nil end
  W.grip = grip
  call(grip, "SetSize", 18, 18)
  call(grip, "SetPoint", "BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
  call(grip, "EnableMouse", true)
  call(grip, "SetScript", "OnMouseDown", function(_, button)
    if button ~= "LeftButton" then return end
    -- While a sizing drag is live, Refresh must not touch the frame's
    -- height: its row-snap SetHeight fought the mouse twice a second
    -- and the drag felt like it would not stay put (owner's in-game
    -- find, Dec 16, 2026). The release settles the size instead.
    W._sizing = true
    if type(W.frame) == "table" then call(W.frame, "StartSizing", "BOTTOMRIGHT") end
  end)
  call(grip, "SetScript", "OnMouseUp", function()
    if type(W.frame) == "table" then call(W.frame, "StopMovingOrSizing") end
    W._FinishResize()
  end)
  call(grip, "SetScript", "OnEnter", function(self)
    T.Tooltip(self, "Resize", "Drag to resize On the Grind.")
  end)
  call(grip, "SetScript", "OnLeave", function() T.HideTooltip() end)
  return grip
end

function W._Ensure()
  if type(W.frame) == "table" then return W.frame end

  local f = T.Fill(rawget(_G, "UIParent"), "windowBg", {
    name = "MightiePackOnTheGrind", kind = "Frame", edge = "hairline",
  })
  if type(f) ~= "table" then return nil end
  W.frame = f
  call(f, "SetSize", savedWidth(), expandedHeight(clampedRows()))
  call(f, "SetClampedToScreen", true)
  call(f, "SetResizable", true)
  local minH = expandedHeight(RESIZE_MIN_ROWS)
  local maxH = expandedHeight(MAX_ROWS)
  if type(f.SetResizeBounds) == "function" then
    call(f, "SetResizeBounds", MIN_W, minH, MAX_W, maxH)
  else
    call(f, "SetMinResize", MIN_W, minH)
    call(f, "SetMaxResize", MAX_W, maxH)
  end
  call(f, "SetMovable", true)
  call(f, "EnableMouse", true)
  call(f, "RegisterForDrag", "LeftButton")
  call(f, "SetScript", "OnDragStart", function(self) call(self, "StartMoving") end)
  call(f, "SetScript", "OnDragStop", function(self)
    call(self, "StopMovingOrSizing")
    savePosition()
  end)
  call(f, "SetScript", "OnSizeChanged", function() layoutRows() end)
  call(f, "SetScript", "OnUpdate", onUpdate)
  call(f, "SetScript", "OnHide", function() W._sizing = nil end)

  local pos = O.Settings().position
  local parent = rawget(_G, "UIParent")
  if type(pos) == "table" and type(pos.point) == "string" then
    call(f, "SetPoint", pos.point, parent, pos.point,
      tonumber(pos.x) or 0, tonumber(pos.y) or 0)
  else
    call(f, "SetPoint", "CENTER", parent, "CENTER", 0, 0)
  end

  buildHeader(f)
  buildContent(f)
  buildStrip(f)
  buildGrip(f)

  W._collapsed = nil
  W._optionsOpen = false
  applyCollapsed(O.Settings().collapsed == true)
  call(f, "Hide")
  return f
end

function W.Open()
  local f = W._Ensure()
  if type(f) ~= "table" then return false end
  call(f, "Show")
  W.Refresh()
  return true
end

function W.Close()
  if type(W.frame) == "table" then call(W.frame, "Hide") end
end

function W.Toggle()
  if W.IsShown() then
    W.Close()
    return false
  end
  W.Open()
  return true
end

function W.IsShown()
  if type(W.frame) ~= "table" then return false end
  local ok, shown = call(W.frame, "IsShown")
  return ok == true and shown == true
end
