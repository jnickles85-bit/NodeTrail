-- scroll_list_spec.lua — audit Hark-A-18 / A-03, Bruce-V4 (fix batch 5).
--
-- The window's three pack-owned lists each hand-rolled a ScrollFrame —
-- its child, its wheel, its clamp — and none of them showed any sign
-- there was more below the fold: no scrollbar, no cue, wheel only.
-- T.ScrollList is the kit surface they now share: frame + child +
-- stepped, clamped wheel + a track-and-thumb cue that states the
-- viewport's share of the content and hides when everything fits.
-- These legs drive the real widget against a recording fake client:
--
--   * construction wires frame, child and wheel;
--   * the cue hides at range 0 and shows with a range;
--   * the thumb's height is the viewport's share of the content and
--     its position tracks the offset;
--   * the wheel steps and clamps at both ends; SetRange pulls a
--     stale offset back, the way Render expects.
--
-- Run from the repo root:  lua5.1 tests/scroll_list_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- ── A recording fake client (page_header_spec's stub, scroll-aware) ─────
local function newWidget(kind)
  local w = { _kind = kind, _points = {}, _scripts = {}, _fontStrings = {},
    _textures = {}, _text = nil, _size = nil, _vscroll = 0, _height = 0,
    _shown = true }
  function w:SetPoint(...) self._points[#self._points + 1] = { ... } end
  function w:ClearAllPoints() self._points = {} end
  function w:SetSize(a, b) self._size = { a, b } end
  function w:GetWidth() return self._size and self._size[1] or 0 end
  function w:GetHeight() return self._height end
  function w:SetScript(k, fn) self._scripts[k] = fn end
  function w:SetFrameLevel(n) self._level = n end
  function w:GetFrameLevel() return self._level or 0 end
  function w:SetAllPoints() self._allPoints = true end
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
  function w:SetTexture() end
  function w:SetAlpha() end
  function w:SetSnapToPixelGrid() end
  function w:Show() self._shown = true end
  function w:Hide() self._shown = false end
  function w:IsShown() return self._shown end
  function w:EnableMouseWheel() self._wheel = true end
  function w:SetScrollChild(c) self._scrollChild = c end
  function w:GetVerticalScroll() return self._vscroll end
  function w:SetVerticalScroll(v) self._vscroll = v end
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
check(type(T) == "table" and type(T.ScrollList) == "function",
  "T.ScrollList exists")

if type(T) == "table" and type(T.ScrollList) == "function" then
  local parent = newWidget("Frame")
  local seen = {}
  local h = T.ScrollList(parent, { step = 54,
    onScroll = function(pos) seen[#seen + 1] = pos end })
  check(type(h) == "table", "the handle is a table")
  check(type(h.frame) == "table" and h.frame._kind == "ScrollFrame",
    "the frame is a ScrollFrame")
  check(type(h.child) == "table" and h.frame._scrollChild == h.child,
    "the child is the frame's scroll child")
  check(h.frame._wheel == true
    and type(h.frame._scripts.OnMouseWheel) == "function",
    "the wheel is enabled and scripted")
  -- The cue rides an overlay frame above the scroll child (review,
  -- batch 5): textures on the ScrollFrame itself would draw under the
  -- child's rows and never be seen on opaque cards.
  check(type(h.cue) == "table", "the cue has its own overlay frame")
  check(type(h.cue) == "table" and (h.cue._level or 0) > (h.frame._level or 0),
    "the cue overlay sits above the scroll frame (and so its child)")
  local track, thumb = h.cue._textures[1], h.cue._textures[2]
  check(type(track) == "table" and type(thumb) == "table",
    "the cue's track and thumb are built on the overlay")
  check(track._shown == false and thumb._shown == false,
    "the cue hides while everything fits (range 0)")

  h:SetContent(300, 700)
  check(h.child._size and h.child._size[1] == 300
    and h.child._size[2] == 700, "SetContent sizes the child")

  h.frame._height = 200
  h:SetRange(300)
  check(track._shown == true and thumb._shown == true,
    "the cue shows once there is a range")
  check(thumb._h == 80,
    "thumb height is the viewport's share: 200 of 500 -> 80")

  local wheel = h.frame._scripts.OnMouseWheel
  wheel(h.frame, -1)
  check(h.frame._vscroll == 54, "one wheel notch steps 54")
  check(seen[#seen] == 54, "onScroll reports the new offset")
  local tp = thumb._points[1]
  check(tp and math.abs(tp[5] - (-(54 / 300) * 120)) < 0.01,
    "the thumb sits 54/300 down the track")
  for _ = 1, 20 do wheel(h.frame, -1) end
  check(h.frame._vscroll == 300, "hard wheeling down clamps at the range")
  tp = thumb._points[1]
  check(tp and math.abs(tp[5] - (-120)) < 0.01,
    "at full scroll the thumb rests at the track's foot")
  for _ = 1, 20 do wheel(h.frame, 1) end
  check(h.frame._vscroll == 0, "hard wheeling up returns to 0")

  h:SetOffset(999)
  check(h.frame._vscroll == 300, "SetOffset clamps to the range")
  h:SetRange(100)
  check(h.frame._vscroll == 100,
    "a smaller range pulls a stale offset back")
  h:SetRange(0)
  check(track._shown == false and thumb._shown == false,
    "the cue hides again when the range closes")
end

if failed > 0 then
  io.stderr:write(("scroll_list_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("scroll_list_spec: all checks passed")
