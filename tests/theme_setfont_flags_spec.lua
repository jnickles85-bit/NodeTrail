-- theme_setfont_flags_spec.lua — a restyle must keep the font's own flags
-- (Jeremy's report, Dec 7, 2026; confirmed in the code the same day).
--
-- T.SetFont's contract is "set the size, keep the client's own font file and
-- flags". It read the file and flags through T.call — but the helper keeps
-- only the FIRST result of the call it wraps, and GetFont returns
-- (path, size, flags): the flags arrived as nil on every restyle, and
-- `flags or baseFlags or ""` silently reset them to "". An outlined font
-- string lost its outline the first time the pack restyled it.
--
-- The fix reads GetFont directly inside T.SetFont. It deliberately does NOT
-- widen T.call: the helper's only callers are T.SetFont's own two lines,
-- every T.SetFont caller (the window, and the vendored LogTab/UpgradesTab
-- through the MightiePackTheme global) ignores its return, and the
-- vendored body never calls T.call — so the direct read changes no other
-- caller's observable behaviour, while a widened helper would change the
-- exported contract. The last checks below pin that decision: T.call still
-- returns exactly (true, first result).
--
-- Fails on unmodified main: the OUTLINE case — the restyle lands with "".

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local pkg = {}
local function loadPack(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return nil end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
  return ok
end

-- The same load theme_tokens_spec uses: the vendored brand table first (the
-- theme adopts it), then the theme itself.
loadPack("Modules/Touchstone/Constants.lua")
loadPack("Theme.lua")
local T = pkg.Theme
check(type(T) == "table", "MightiePack/Theme.lua publishes pkg.Theme")

-- A FontString with the client's shape: GetFont returns path, size, flags —
-- three values, flags last.
local function newFontString(path, size, flags)
  local fs = { _path = path, _size = size, _flags = flags }
  function fs:GetFont() return self._path, self._size, self._flags end
  function fs:SetFont(p, s, fl)
    self._path, self._size, self._flags = p, s, fl
    self.setFontCalls = (self.setFontCalls or 0) + 1
    return true
  end
  return fs
end

if type(T) == "table" and type(T.SetFont) == "function" then
  -- The reported case: an outlined font string, restyled with no explicit
  -- flags argument. Size changes; path and flags are the font's own.
  local fs = newFontString("Fonts\\FRIZQT__.TTF", 12, "OUTLINE")
  check(T.SetFont(fs, 14) == true, "the restyle reports success")
  check(fs._size == 14, "the size moved to 14 (got " .. tostring(fs._size) .. ")")
  check(fs._path == "Fonts\\FRIZQT__.TTF",
    "the path is the font's own (got " .. tostring(fs._path) .. ")")
  check(fs._flags == "OUTLINE",
    "the font's own flags survive the restyle (got " .. tostring(fs._flags) .. ")")

  -- An explicit flags argument still wins over the font's own.
  local fs2 = newFontString("Fonts\\FRIZQT__.TTF", 12, "OUTLINE")
  check(T.SetFont(fs2, 14, "MONOCHROME") == true, "the explicit restyle reports success")
  check(fs2._flags == "MONOCHROME",
    "explicit flags override the font's own (got " .. tostring(fs2._flags) .. ")")

  -- A font string with no flags of its own restyles to the empty flags the
  -- fallback has always produced — no invented flags appear.
  local fs3 = newFontString("Fonts\\FRIZQT__.TTF", 12, nil)
  check(T.SetFont(fs3, 14) == true, "the flagless restyle reports success")
  check(fs3._flags == "",
    "a flagless font restyles with empty flags (got " .. tostring(fs3._flags) .. ")")

  -- A font string whose GetFont fails keeps the old refusal: no SetFont
  -- call, a false return.
  local fs4 = { setFontCalls = 0 }
  function fs4:GetFont() error("no font") end
  function fs4:SetFont() self.setFontCalls = self.setFontCalls + 1 return true end
  check(T.SetFont(fs4, 14) == false, "a failing GetFont refuses the restyle")
  check(fs4.setFontCalls == 0, "a refused restyle never calls SetFont")
end

-- The audit pin: T.call's shape is UNCHANGED by this fix. A multi-return
-- method still yields exactly (true, first result) through the helper —
-- the flags fix lives in T.SetFont's direct read, not in a widened helper
-- whose exported contract other code could come to depend on.
if type(T) == "table" and type(T.call) == "function" then
  local multi = {}
  function multi:Trio() return 1, 2, 3 end
  check(select("#", T.call(multi, "Trio")) == 2,
    "T.call still returns exactly two values for a multi-return method")
  local okc, first = T.call(multi, "Trio")
  check(okc == true and first == 1,
    "T.call still yields (true, first result) (got "
    .. tostring(okc) .. ", " .. tostring(first) .. ")")
  check(T.call(multi, "Missing") == false,
    "T.call still refuses a missing method")
end

if failed == 0 then
  print("theme_setfont_flags_spec: ok")
else
  print(("theme_setfont_flags_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
