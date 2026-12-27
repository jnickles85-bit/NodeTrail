-- window_version_fit_spec.lua — the sidebar version nit (the Forager
-- decoration pass, Jeremy's v0.3.35-beta screenshots).
--
-- The brand block sets the pack's name in the heading serif (the body's
-- ApplyHeadingFont: the font object's size + 2) and the version beside
-- it in GameFontNormalSmall. At that font's OWN size the pair ran to
-- the sidebar's right edge — the version string touched the column's
-- edge in the owner's screenshots. The fix sets the version label at
-- the theme's smaller size (T.size.versionSize, via T.SetFont): the
-- font object and the anchor beside the name are untouched, so
-- window_header_version_spec's pins stand as they were.
--
-- What is measured here is the harness's own font model: every font
-- object measures at C.defaultFontSize, the heading serif at that + 2,
-- and a string's width is its glyph count at those sizes. Inside that
-- model the arithmetic is real — title width + the theme gap + version
-- width, against the sidebar's inner width — and on unmodified main it
-- does not fit, which is the fail-first leg. The client's true font
-- metrics are the owner's in-game eye, as with every visual pass.
--
-- Fails on unmodified main: T.size.versionSize does not exist and the
-- version label sits at its font object's size, so the pair overflows
-- the sidebar's inner width in the model above.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

-- The client's load list, exactly as the client runs it (the same
-- build window_header_version_spec drives).
local tocPath = root .. "/MightiePack/MightiePack.toc"
local toc = assert(io.open(tocPath, "r"), "cannot open " .. tocPath)
local tocText = toc:read("*a")
toc:close()
local files = {}
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then files[#files + 1] = t end
end
check(#files > 0, "the TOC lists files")

C_AddOns = {
  GetAddOnMetadata = function(_, field)
    if field == "Version" then return "v0.3.35-beta" end
    return nil
  end,
}
GetAddOnMetadata = nil
MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local pkg = {}
_G.MightiePack = pkg
for _, f in ipairs(files) do
  if f:match("%.lua$") then -- harness: skip non-.lua TOC entries (client loads .xml)
    local chunk, err = loadfile(root .. "/MightiePack/" .. f)
    check(chunk ~= nil, "loadfile " .. f .. ": " .. tostring(err))
    if chunk then
      local ok, e = pcall(chunk, "MightiePack", pkg)
      check(ok, "load " .. f .. ": " .. tostring(e))
    end
  end
end
local W = pkg.Window
local T = pkg.Theme
check(type(W) == "table" and type(T) == "table", "the window and theme loaded")
local ok, frame = pcall(W.Frame)
check(ok and type(frame) == "table", "the window frame is created")

if type(W) == "table" and type(T) == "table" then
  check(type(W.title) == "table" and type(W.version) == "table",
    "the brand block has its name and version labels")
  check(type(T.size) == "table" and type(T.size.versionSize) == "number",
    "the theme states the version's set size (T.size.versionSize)")
  if type(W.version) == "table" then
    check(W.version:GetText() == "v0.3.35-beta",
      "the version label carries the release's string, got " .. tostring(W.version:GetText()))
    check(W.version.fontPath == "GameFontNormalSmall",
      "the version keeps its small font object, got " .. tostring(W.version.fontPath))
    local p = W.version.points and W.version.points[1]
    check(type(p) == "table" and p[1] == "TOPLEFT" and p[2] == W.title and p[3] == "BOTTOMLEFT"
      and p[4] == 0 and p[5] == 0,
      "the version sits under the name, sharing its left edge (TOPLEFT of the name's BOTTOMLEFT)")
    -- The right pad (Dec 6, 2026): the beta string still reached the
    -- sidebar's right edge in game at the set size, so the label gains
    -- a second point bounding its right edge one theme inset inside
    -- the sidebar. The anchor beside the name (points[1], above) and
    -- the set size stand as they were.
    local p2 = W.version.points and W.version.points[2]
    check(type(p2) == "table" and p2[1] == "RIGHT" and p2[2] == W.sidebar and p2[3] == "RIGHT"
      and p2[4] == -T.space.md and p2[5] == 0,
      "the version label is right-padded: its right edge stops one theme inset inside the sidebar")
    -- No wrap (Dec 7, 2026): a lettered beta string ("v0.3.84f-beta")
    -- broke at its hyphen inside the bounded width and stacked onto two
    -- lines beside the name. The label is one line by construction now:
    -- word wrap is off, so the string can never take a second line.
    check(W.version.wordWrap == false,
      "the version label never wraps: word wrap is off (got " .. tostring(W.version.wordWrap) .. ")")
    if type(T.size) == "table" and type(T.size.versionSize) == "number" then
      check(W.version.size == T.size.versionSize,
        "the version label is set at the theme's size (got " .. tostring(W.version.size)
        .. ", theme states " .. tostring(T.size.versionSize) .. ")")
      check(T.size.versionSize < C.defaultFontSize,
        "the set size is below the font object's own size — a deliberate shrink, not a restatement")
    end
    -- The fit, in the harness's font model. The label now owns its own
    -- line (Dec 10, 2026), so what must fit is the version string alone
    -- against the sidebar's inner width — not the name and the string
    -- sharing a row, which is what forced the eight-character slot and
    -- clipped a dev stamp to "v0.4.1-…".
    if type(W.title) == "table"
      and type(W.title.GetStringWidth) == "function"
      and type(W.version.GetStringWidth) == "function" then
      local inner = (T.size.sidebarW - T.space.md) - T.space.md
      local used = W.version:GetStringWidth()
      check(used <= inner,
        ("the version's own line fits the sidebar (%.1f used of %.1f)"):format(used, inner))
    end
  end
end

if failed == 0 then
  print("window_version_fit_spec: ok")
else
  print(("window_version_fit_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
