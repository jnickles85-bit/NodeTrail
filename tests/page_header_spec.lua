-- page_header_spec.lua — audit Qwen-V3 (fix batch 4).
--
-- The page header (title, sub-line, Refresh button, rule) was hand-built
-- twice — Window/HearthTab.lua and Window/GearRadarTab.lua — and the
-- copies had drifted (Home's Refresh set font "small" and drew the rule;
-- Gear Radar's did neither). T.PageHeader builds it once. These legs
-- drive the real helper against a fake client and assert the geometry
-- each page used to state for itself, so the unification is proven to
-- land both bodies exactly where they land today:
--
--   * ruled page (Home):  bodyTop = lg+md+xs + sm = 52
--   * unruled page (Radar): bodyTop = lg+md+sm = 48, and no rule drawn
--
-- Run from the repo root:  lua5.1 tests/page_header_spec.lua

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
  local w = { _kind = kind, _points = {}, _scripts = {}, _fontStrings = {},
    _textures = {}, _text = nil, _size = nil }
  function w:SetPoint(...) self._points[#self._points + 1] = { ... } end
  function w:SetSize(a, b) self._size = { a, b } end
  function w:SetScript(k, fn) self._scripts[k] = fn end
  function w:GetScript(k) return self._scripts[k] end
  function w:SetText(t) self._text = t end
  function w:SetTextColor() end
  function w:SetShadowColor() end
  function w:SetShadowOffset() end
  function w:SetJustifyH() end
  function w:SetFontString() end
  function w:GetFont() return "Fonts\\FRIZQT__.TTF", 18, "" end
  function w:SetFont(path, size, flags) self._font = { path, size, flags } end
  function w:SetBackdrop() end
  function w:SetBackdropColor(...) self._bg = { ... } end
  function w:SetBackdropBorderColor(...) self._edge = { ... } end
  function w:SetColorTexture(...) self._color = { ... } end
  function w:SetHeight(h) self._h = h end
  function w:SetWidth() end
  function w:SetTexture() end
  function w:SetAlpha() end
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
check(type(T) == "table" and type(T.PageHeader) == "function",
  "T.PageHeader exists")

if type(T) == "table" and type(T.PageHeader) == "function" then
  -- ── The ruled page (Home's shape) ──────────────────────────────────────
  local parent = newWidget("Frame")
  local clicked = 0
  local hdr = T.PageHeader(parent, {
    title = "Welcome back", titleColor = "hearthCream",
    sub = "at a glance",
    onRefresh = function() clicked = clicked + 1 end,
  })
  check(type(hdr.title) == "table" and hdr.title._text == "Welcome back",
    "the title carries the page's words")
  local tp = hdr.title._points[1]
  check(tp and tp[1] == "TOPLEFT" and tp[4] == 0 and tp[5] == -T.space.xs,
    "title anchored TOPLEFT at -xs")
  local sp = hdr.sub._points[1]
  check(sp and sp[5] == -(T.space.lg + T.space.xs),
    "sub anchored under the title")
  check(type(hdr.refresh) == "table", "the Refresh button is built")
  if type(hdr.refresh) == "table" then
    check(hdr.refresh._size and hdr.refresh._size[1] == T.space.xl * 2 + T.space.md
      and hdr.refresh._size[2] == T.space.lg,
      "Refresh keeps the shared button size")
    local lbl = hdr.refresh._fontStrings[1]
    check(lbl and lbl._fontName == T.font.small,
      "Refresh label is font 'small' on every page (the drift, unified)")
    local onClick = hdr.refresh._scripts.OnClick
    check(type(onClick) == "function", "Refresh carries the page's action")
    if type(onClick) == "function" then
      onClick(hdr.refresh)
      check(clicked == 1, "clicking Refresh runs the page's own action")
    end
  end
  check(type(hdr.rule) == "table", "a ruled page gets its rule")
  if type(hdr.rule) == "table" then
    local rp = hdr.rule._points[1]
    check(rp and rp[5] == -(T.space.lg + T.space.md + T.space.xs),
      "the rule sits at the shared ruleY")
  end
  check(hdr.bodyTop == T.space.lg + T.space.md + T.space.xs + T.space.sm,
    "ruled bodyTop is ruleY + sm (52)")

  -- ── The unruled page (Gear Radar's shape) ──────────────────────────────
  local parent2 = newWidget("Frame")
  local hdr2 = T.PageHeader(parent2, {
    title = "Gear Radar", sub = "Scanning equipped slots...",
    rule = false, onRefresh = function() end,
  })
  check(hdr2.rule == nil, "rule = false draws no rule")
  check(#parent2._textures == 0, "no rule texture was created at all")
  check(hdr2.bodyTop == T.space.lg + T.space.md + T.space.sm,
    "unruled bodyTop keeps the tiles' exact offset (48)")
end


-- ── the title takes the heading serif (audit Hark-A-11) ─────────────────
do
  local parent = newWidget("Frame")
  local hdr = T.PageHeader(parent, { title = "Welcome back", sub = "s" })
  check(type(hdr.title) == "table" and type(hdr.title._font) == "table",
    "the header title was restyled to a font")
  if type(hdr.title) == "table" and type(hdr.title._font) == "table" then
    check(hdr.title._font[1] == T.headingFont,
      "the title face is the pack's heading serif")
    check(hdr.title._font[2] == 20,
      "the title takes the stub's 18 at +2 for the serif's small x-height")
  end
  check(type(hdr.sub) == "table" and hdr.sub._font == nil,
    "the sub-line keeps the client's face")
end

-- ── the heading font path names a real shipped file ─────────────────────
-- The _font comparison above is tautological about the path: a typo'd
-- path would still match T.headingFont and the client would quietly
-- keep its own face. Map the path back into the repo and open it.
do
  local rel = type(T.headingFont) == "string"
    and T.headingFont:gsub("^Interface\\AddOns\\[^\\]+\\", ""):gsub("\\", "/")
  local f = type(rel) == "string" and io.open(root .. "/MightiePack/" .. rel, "rb")
  check(f ~= nil, "T.headingFont names a file that ships ("
    .. tostring(rel) .. ")")
  if f then f:close() end
end

-- ── HeadingFont's guard paths ────────────────────────────────────────────
-- No GetFont: the size falls back to 14, so the serif lands at 16.
-- A throwing SetFont: the call reports false and nothing else breaks.
do
  local fs = newWidget("FontString")
  fs.GetFont = nil
  local got = {}
  fs.SetFont = function(self, path, size, flags) got = { path, size, flags } return true end
  check(T.HeadingFont(fs) == true, "HeadingFont applies without GetFont")
  check(got[2] == 16, "the fallback size is 14 + 2 (got " .. tostring(got[2]) .. ")")
  local fs2 = newWidget("FontString")
  fs2.SetFont = function() error("no such font") end
  check(T.HeadingFont(fs2) == false, "a throwing SetFont reports false, not an error")
  check(T.HeadingFont(nil) == false, "a nil label is refused")
end

if failed > 0 then
  io.stderr:write(("page_header_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("page_header_spec: all checks passed")
