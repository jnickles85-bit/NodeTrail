-- button_states_spec.lua — audit Hark-A-06 (fix batch 4).
--
-- T.Button had exactly two faces — base and hover — so a disabled
-- button looked identical to an active one and still hover-lit, and a
-- pressed button gave no feedback at all. The button is now a small
-- state machine (base / hover / pushed / disabled; disabled wins).
-- These legs drive the real T.Button against a recording fake client
-- and fire its scripts in the orders a mouse and the client produce.
--
-- Run from the repo root:  lua5.1 tests/button_states_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- ── A recording fake client ──────────────────────────────────────────────
local function newWidget(kind)
  local w = { _kind = kind, _scripts = {}, _fontStrings = {}, _textures = {} }
  function w:SetPoint() end
  function w:SetSize() end
  function w:SetScript(k, fn) self._scripts[k] = fn end
  function w:GetScript(k) return self._scripts[k] end
  function w:SetText(t) self._text = t end
  function w:SetTextColor(...) self._textColor = { ... } end
  function w:SetShadowColor() end
  function w:SetShadowOffset() end
  function w:SetJustifyH() end
  function w:SetFontString(fs) self._label = fs end
  function w:SetBackdrop() end
  function w:SetBackdropColor(...) self._bg = { ... } end
  function w:SetBackdropBorderColor(...) self._edge = { ... } end
  function w:SetColorTexture() end
  function w:SetHeight() end
  function w:SetTexture() end
  function w:SetAlpha(a) self._alpha = a end
  function w:SetSnapToPixelGrid() end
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

-- ── Load the real theme (real vendored palette, as theme_tokens_spec) ────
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
check(type(T) == "table" and type(T.Button) == "function", "T.Button exists")

local function sameColor(got, r, g, b, a)
  return type(got) == "table"
    and math.abs(got[1] - r) < 1e-9 and math.abs(got[2] - g) < 1e-9
    and math.abs(got[3] - b) < 1e-9 and math.abs(got[4] - a) < 1e-9
end

if type(T) == "table" and type(T.Button) == "function" then
  local parent = newWidget("Frame")
  local btn = T.Button(parent, "Press me", {})
  check(type(btn) == "table", "the button builds")
  if type(btn) == "table" then
    local S = btn._scripts
    for _, name in ipairs({ "OnEnter", "OnLeave", "OnMouseDown",
      "OnMouseUp", "OnDisable", "OnEnable" }) do
      check(type(S[name]) == "function", "the button installs " .. name)
    end
    local label = btn._label
    check(type(label) == "table", "the button has its label")

    local bBg = { T.R("cardBg") }
    local bEdge = { T.R("cardLine") }
    local hBg = { T.R("cardBgHover") }
    local hEdge = { T.R("cardLineHover") }
    local hText = { T.R("accent") }
    local mText = { T.R("textMuted") }

    -- Hover paints the hover face.
    S.OnEnter(btn)
    check(sameColor(btn._bg, hBg[1], hBg[2], hBg[3], hBg[4]),
      "hover paints the hover background")
    check(sameColor(label._textColor, hText[1], hText[2], hText[3], hText[4]),
      "hover paints the hover text")

    -- Pressed: the border and label light, the fill stays — a press,
    -- not a second hover.
    S.OnMouseDown(btn)
    check(sameColor(btn._bg, bBg[1], bBg[2], bBg[3], bBg[4]),
      "pushed keeps the base fill")
    check(sameColor(btn._edge, hEdge[1], hEdge[2], hEdge[3], hEdge[4]),
      "pushed lights the border")
    check(sameColor(label._textColor, hText[1], hText[2], hText[3], hText[4]),
      "pushed lights the label too")

    -- Release while still hovered returns to the hover face.
    S.OnMouseUp(btn)
    check(sameColor(btn._bg, hBg[1], hBg[2], hBg[3], hBg[4]),
      "release under the mouse returns to hover")

    -- Leaving clears hover AND press, back to base.
    S.OnMouseDown(btn)
    S.OnLeave(btn)
    check(sameColor(btn._bg, bBg[1], bBg[2], bBg[3], bBg[4]),
      "leave returns to the base fill")
    check(sameColor(btn._edge, bEdge[1], bEdge[2], bEdge[3], bEdge[4]),
      "leave returns to the base border")

    -- Hidden mid-press: the press and hover clear, base face restored.
    S.OnEnter(btn)
    S.OnMouseDown(btn)
    check(type(S.OnHide) == "function", "the button installs OnHide")
    if type(S.OnHide) == "function" then S.OnHide(btn) end
    check(sameColor(btn._bg, bBg[1], bBg[2], bBg[3], bBg[4]),
      "hide mid-press restores the base fill")
    check(sameColor(btn._edge, bEdge[1], bEdge[2], bEdge[3], bEdge[4]),
      "hide mid-press clears the pushed border")

    -- Disabled: dimmed base, muted label — and hover cannot light it.
    S.OnDisable(btn)
    check(sameColor(btn._edge, bEdge[1], bEdge[2], bEdge[3],
      bEdge[4] * T.alpha.disabled),
      "disabled dims the border at once, before any mouse input")
    local sheen = btn._sheen
    check(type(sheen) == "table"
      and math.abs((sheen._alpha or 0) - T.alpha.sheen * T.alpha.disabled) < 1e-9,
      "disabled dims the sheen with the rest of the face")
    check(sameColor(btn._bg, bBg[1], bBg[2], bBg[3], bBg[4] * 0.55),
      "disabled dims the fill")
    check(sameColor(label._textColor, mText[1], mText[2], mText[3],
      mText[4] * 0.55), "disabled mutes the label")
    S.OnEnter(btn)
    check(sameColor(btn._bg, bBg[1], bBg[2], bBg[3], bBg[4] * 0.55),
      "a disabled button does not hover-light")
    S.OnMouseDown(btn)
    check(sameColor(btn._edge, bEdge[1], bEdge[2], bEdge[3],
      bEdge[4] * 0.55), "a disabled button does not press")

    -- Re-enabled while the mouse is still over it AND still down (the
    -- OnEnter and OnMouseDown above landed during the disabled
    -- stretch): the face OnEnable owes is the PUSHED one — the state
    -- machine kept both flags under the disabled dim.
    S.OnEnable(btn)
    check(sameColor(btn._bg, bBg[1], bBg[2], bBg[3], bBg[4]),
      "re-enable with the mouse down repaints at once (pushed fill)")
    check(sameColor(btn._edge, hEdge[1], hEdge[2], hEdge[3], hEdge[4]),
      "re-enable restores the pushed border")
    check(sameColor(label._textColor, hText[1], hText[2], hText[3], hText[4]),
      "re-enable restores the pushed label")
    S.OnMouseUp(btn)
    check(sameColor(btn._bg, hBg[1], hBg[2], hBg[3], hBg[4]),
      "release after re-enable lands on the hover face")
    S.OnLeave(btn)
    check(sameColor(btn._bg, bBg[1], bBg[2], bBg[3], bBg[4]),
      "and leaving returns to the base face at full strength")
    check(sameColor(label._textColor, select(1, T.R("text")), select(2, T.R("text")),
      select(3, T.R("text")), select(4, T.R("text"))),
      "the base label is back at full strength too")
  end
end

if failed > 0 then
  io.stderr:write(("button_states_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("button_states_spec: all checks passed")
