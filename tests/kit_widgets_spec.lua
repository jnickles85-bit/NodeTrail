-- kit_widgets_spec.lua — audit Hark-A-01 / A-04 (fix batch 5).
--
-- Two kit widgets the settings and Home pages needed:
--   * T.Checkbox — a CheckButton in the kit's dress (flat card box,
--     the client's check art as its checked texture) replacing the
--     raw UICheckButtonTemplate four settings rows used.
--   * T.Bar — a bar cavity with fill segments stated as fractions,
--     replacing Home's hand-built texture widths (the two-segment XP
--     bar and the profession bars).
-- These legs drive both widgets against a recording fake client and
-- assert the painted state, the click plumbing and the segment maths.
--
-- Run from the repo root:  lua5.1 tests/kit_widgets_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- ── A recording fake client (page_header_spec's stub, extended) ─────────
local function newWidget(kind)
  local w = { _kind = kind, _points = {}, _scripts = {}, _fontStrings = {},
    _textures = {}, _text = nil, _size = nil, _shown = true, _checked = false }
  function w:SetPoint(...) self._points[#self._points + 1] = { ... } end
  function w:ClearAllPoints() self._points = {} end
  function w:SetSize(a, b) self._size = { a, b } end
  function w:SetScript(k, fn) self._scripts[k] = fn end
  function w:GetScript(k) return self._scripts[k] end
  function w:SetText(t) self._text = t end
  function w:SetTextColor() end
  function w:SetShadowColor() end
  function w:SetShadowOffset() end
  function w:SetJustifyH() end
  function w:SetFontString() end
  function w:SetBackdrop() end
  function w:SetBackdropColor(...) self._bg = { ... } end
  function w:SetBackdropBorderColor(...) self._edge = { ... } end
  function w:SetColorTexture(...) self._color = { ... } end
  function w:SetHeight(h) self._h = h end
  function w:SetWidth(wd) self._w = wd end
  function w:SetTexture(t) self._tex = t end
  function w:SetVertexColor(...) self._vc = { ... } end
  function w:SetAlpha() end
  function w:SetSnapToPixelGrid() end
  function w:Show() self._shown = true end
  function w:Hide() self._shown = false end
  function w:SetChecked(v) self._checked = v and true or false end
  function w:GetChecked() return self._checked end
  function w:SetCheckedTexture(t) self._checkedTex = t end
  function w:CreateFontString(_, _, fontName)
    local fs = newWidget("FontString")
    fs._fontName = fontName
    self._fontStrings[#self._fontStrings + 1] = fs
    return fs
  end
  function w:CreateTexture()
    local t = newWidget("Texture")
    self._textures[#self._textures + 1] = t
    return t
  end
  return w
end
CreateFrame = function(kind) return newWidget(kind) end

-- ── Load the real theme ──────────────────────────────────────────────────
local pkg = {}
local function loadPack(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return false end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
  return ok
end
loadPack("Modules/Touchstone/Constants.lua")
loadPack("Theme.lua")
local T = pkg.Theme
check(type(T) == "table" and type(T.Checkbox) == "function",
  "T.Checkbox exists")
check(type(T) == "table" and type(T.Bar) == "function", "T.Bar exists")

if type(T) == "table" and type(T.Checkbox) == "function" then
  local parent = newWidget("Frame")
  local clicks = {}
  local cb, label = T.Checkbox(parent, {
    label = "Turn-in XP overlay",
    onClick = function(_, on) clicks[#clicks + 1] = on end,
  })
  check(type(cb) == "table" and cb._kind == "CheckButton",
    "the checkbox is a CheckButton")
  check(type(cb._bg) == "table" and type(cb._edge) == "table",
    "the box is painted with the kit's flat surface")
  check(type(cb._checkedTex) == "table"
    and cb._checkedTex._tex == "Interface\\Buttons\\UI-CheckBox-Check",
    "the tick is the client's check art on the checked texture")
  check(type(label) == "table" and label._text == "Turn-in XP overlay",
    "the label rides with its words")
  cb:SetChecked(true)
  cb._scripts.OnClick(cb)
  check(clicks[1] == true, "a click reports the checked state")
  cb:SetChecked(false)
  cb._scripts.OnClick(cb)
  check(clicks[2] == false, "an unclick reports the cleared state")
  local function sameColour(a, b)
    return type(a) == "table" and type(b) == "table"
      and a[1] == b[1] and a[2] == b[2] and a[3] == b[3] and a[4] == b[4]
  end
  cb._scripts.OnEnter(cb)
  check(sameColour(cb._edge, { T.R("cardLineHover") }),
    "hover warms the box's edge to the hover token")
  cb._scripts.OnLeave(cb)
  check(sameColour(cb._edge, { T.R("cardLine") }),
    "leaving restores the resting edge token")
end

if type(T) == "table" and type(T.Bar) == "function" then
  local parent = newWidget("Frame")
  local bar = T.Bar(parent, { width = 202, height = 14,
    fills = { "accentDim", "xpSegment" } })
  check(type(bar) == "table" and type(bar.cavity) == "table",
    "the bar builds its cavity")
  check(type(bar.fills[1]) == "table" and type(bar.fills[2]) == "table",
    "both segments are built")
  check(bar.fills[1]._shown == false, "segments start hidden")
  -- inner width = 202 - 2*hair(1) = 200: halves land on round pixels
  bar:SetFill(1, 0, 0.5)
  check(bar.fills[1]._w == 100 and bar.fills[1]._shown == true,
    "the first segment takes half the inner width")
  bar:SetFill(2, 0.5, 0.25)
  local p = bar.fills[2]._points[1]
  check(bar.fills[2]._w == 50 and p and p[4] == 101,
    "the second segment stacks after the first (hair + 100)")
  bar:SetFill(2, 0.5, 0)
  check(bar.fills[2]._shown == false, "an empty segment hides")
  bar:SetFill(1, 0, 1)
  check(bar.fills[1]._w == 200, "a full segment spans the inner width")
end

-- ── The dropdown ────────────────────────────────────────────────────────
if type(T) == "table" and type(T.Dropdown) == "function" then
  local parent = newWidget("Frame")
  local current = "off"
  local picked = {}
  local dd = T.Dropdown(parent, {
    width = 220,
    getLabel = function() return current == "off" and "Off" or "Holy" end,
    getOptions = function()
      return {
        { value = "off", label = "Off", current = current == "off" },
        { value = "holy", label = "Holy", current = current == "holy" },
      }
    end,
    onSelect = function(entry)
      picked[#picked + 1] = entry.value
      current = entry.value
    end,
  })
  check(type(dd) == "table" and type(dd.button) == "table",
    "the dropdown builds its face")
  check(dd.button._label._text == "Off",
    "the face carries exactly the current choice (the caret is separate)")
  check(type(dd.menu) == "table" and dd.menu._shown == false,
    "the menu starts closed")
  dd.button._scripts.OnClick(dd.button)
  check(dd.menu._shown == true, "clicking the face opens the menu")
  -- Choosing a row: the pick lands, the menu closes, the face restates.
  local rowHoly = dd.rows and dd.rows[2]
  check(type(rowHoly) == "table" and rowHoly._entry ~= nil
    and rowHoly._entry.value == "holy", "the menu built a row per option")
  if type(rowHoly) == "table" and type(rowHoly._scripts.OnClick) == "function" then
    rowHoly._scripts.OnClick(rowHoly)
  end
  check(picked[1] == "holy", "clicking a row selects its value")
  check(dd.menu._shown == false, "selecting a row closes the menu")
  check(dd.button._label._text == "Holy", "the face restates the new choice")
  -- Reopening marks the current row.
  dd.button._scripts.OnClick(dd.button)
  check(dd.menu._shown == true, "the face reopens the menu")
  check(type(dd.rows[2]._label) == "table"
    and dd.rows[2]._label._text == "> Holy",
    "the current row is marked on reopen (got "
    .. tostring(dd.rows[2]._label and dd.rows[2]._label._text) .. ")")
  dd.button._scripts.OnClick(dd.button)
  check(dd.menu._shown == false, "clicking the face again closes the menu")
  dd:Refresh()
  check(dd.button._label._text == "Holy", "refresh restates the face")
  -- Hiding the face closes its menu and clears the open state.
  dd.button._scripts.OnClick(dd.button)
  check(dd.menu._shown == true, "menu open before the face hides")
  if type(dd.button._scripts.OnHide) == "function" then
    dd.button._scripts.OnHide(dd.button)
  end
  check(dd.menu._shown == false, "hiding the face closes the menu")
  -- Opening one dropdown closes another.
  local dd2 = T.Dropdown(newWidget("Frame"), {
    width = 220,
    getLabel = function() return "Two" end,
    getOptions = function() return { { value = "x", label = "X" } } end,
    onSelect = function() end,
  })
  dd.button._scripts.OnClick(dd.button)
  check(dd.menu._shown == true, "first menu open")
  if type(dd2) == "table" then
    dd2.button._scripts.OnClick(dd2.button)
    check(dd2.menu._shown == true and dd.menu._shown == false,
      "opening the second dropdown closes the first")
  end
end

-- ── The checkbox's backdrop needs its template (review, batch 5) ────────
-- On the client, SetBackdrop exists only on frames built with
-- BackdropTemplate. This leg swaps in a CreateFrame that honours that
-- rule, so a templateless checkbox would come back with no backdrop
-- painted — the invisible unticked box.
if type(T) == "table" and type(T.Checkbox) == "function" then
  local realCreate = CreateFrame
  CreateFrame = function(kind, name, parent, template)
    local w = newWidget(kind)
    w._kind, w._parent = kind, parent
    if template == "BackdropTemplate" then
      w.SetBackdrop = function(self, bd) self._backdrop = bd end
      w.SetBackdropColor = function(self, r, g, b, a)
        self._backdropColor = { r, g, b, a }
      end
      w.SetBackdropBorderColor = function(self, r, g, b, a)
        self._edge = { r, g, b, a }
      end
    end
    return w
  end
  local cbT = T.Checkbox(newWidget("Frame"), { label = "Templated" })
  CreateFrame = realCreate
  check(type(cbT) == "table" and type(cbT._backdrop) == "table",
    "the checkbox is built with BackdropTemplate and paints its backdrop")
end

-- ── Bar segments clamp inside SetFill ────────────────────────────────────
if type(T) == "table" and type(T.Bar) == "function" then
  local barC = T.Bar(newWidget("Frame"), { width = 202, height = 14, fills = {
    { token = "accentDim" }, { token = "xpSegment" } } })
  if type(barC) == "table" then
    barC:SetFill(2, 0.9, 0.5)
    local tex = barC.fills[2]
    check(type(tex) == "table" and math.abs(tex._w - 20) <= 1,
      "SetFill clamps a segment that would run past the cavity (got "
      .. tostring(tex and tex._w) .. ")")
    barC:SetFill(1, -0.5, 0.25)
    check(barC.fills[1]._w == math.floor(200 * 0.25),
      "SetFill clamps a negative start to the cavity's left edge")
  end
end

if failed > 0 then
  io.stderr:write(("kit_widgets_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("kit_widgets_spec: all checks passed")
