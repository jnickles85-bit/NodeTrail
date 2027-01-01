-- window_fill_module_off_spec.lua — the see-through window with Touchstone OFF
-- (owner, in game, 2026-12-07, on the .83 beta; the fill code is the shipped
-- .78 code, so this is a pre-existing defect, not a regression).
--
-- THE DEFECT: untick Touchstone in Pack Settings, accept the reload, and the
-- pack window's interior is SEE-THROUGH — live terrain shows through the
-- content area. Cards with their own backgrounds still paint; the window's
-- own fill does not.
--
-- THE MECHANISM (proven by reading the code, then by the probe this spec is
-- modelled on):
--   1. The TOC loads every Touchstone file unconditionally. The only
--      early-return is TouchstoneSkip, set solely when the STANDALONE
--      Touchstone folder is detected. With the module merely OFF,
--      Constants.lua still runs and creates the StatForge global, carrying
--      its vendored default: SF.ASSET_ROOT = "Interface\AddOns\Touchstone\
--      ChestAdvisor\" — a folder that does not exist inside this pack.
--   2. The pack's own root is claimed in exactly one place: Modules.lua's
--      claimPresentation(), whose only call site is the Touchstone module's
--      Enable(). EnableModules() skips disabled modules, so with Touchstone
--      off the claim never runs and the default root stands.
--   3. SF.AssetPath("panel-fill.tga") therefore answers a perfectly
--      non-empty string — pointing at the wrong folder. Window.lua's fill
--      gate (SF is a table, AssetPath is a function, CreateTexture exists)
--      cannot tell the difference: it builds the nine slices from a file
--      that is not there, sets fillDrawn = true unconditionally, and the
--      flat opaque fallback (T.FillBackdrop) never runs.
--
-- THE FIX this spec pins:
--   * claimPresentation() records the root it successfully claimed on the
--     package table (pkg.assetRoot) — Modules.lua stays the one place the
--     pack states its presentation;
--   * the window takes the nine-slice path ONLY for a path under that
--     claimed root, with the slice creation guarded, and fillDrawn set
--     only when creation completes. Every other shape — no claim, a
--     foreign path, a failed creation — falls through to the flat opaque
--     FillBackdrop.
--
-- So with Touchstone OFF the window must end up with NO slices (W.bgFill
-- nil) and the flat fallback standing on W.bg (backdrop bgFile = the
-- theme's solid texture). The Touchstone-ON direction — nine slices from
-- the pack's own folder — stays pinned in window_fill_inset_spec.lua.
--
-- H-2 (PR #226, review of #224): the .84c gate covered the FILL only.
-- The frame ring and the sidebar's wood fill and brass edge read the
-- same T.AssetPath with no pkg.assetRoot gate: the ring set ringDrawn
-- unconditionally, so its hairline fallback never stood, and the
-- sidebar drew slices from the same folder that does not exist. With
-- the module off both must fall back too — the ring to the hairline
-- backdrop on the window frame, the sidebar to its flat fill — and the
-- legs at the bottom of this spec pin exactly that.
--
-- Harness: tests/support/wowclient.lua, whole TOC loaded, exactly as the
-- client loads it.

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

local pkg = {}
local function loadFile(path)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

-- The one difference from window_fill_inset_spec: the module is OFF in the
-- saved settings before anything loads, exactly as after the owner's
-- untick-and-reload.
MightiePackDB = { modules = { Touchstone = false }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
local files = {}
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then files[#files + 1] = t end
end
check(#files > 0, "the TOC lists files")
for _, path in ipairs(files) do loadFile(path) end

local okEnable, errEnable = pcall(pkg.EnableModules)
check(okEnable, "the modules start with Touchstone off (as they do at login): "
  .. tostring(errEnable))
check(pkg.IsModuleEnabled("Touchstone") == false,
  "precondition: Touchstone really is off in this run")

-- ── The trap is armed ─────────────────────────────────────────────────────
-- These preconditions are what make the assertions below mean anything:
-- the vendored body IS loaded and answering, its answer LOOKS usable, and
-- no claim ever corrected it.
local SF = rawget(_G, "StatForge")
check(type(SF) == "table" and type(SF.AssetPath) == "function",
  "precondition: the vendored body loaded and offers AssetPath even with the module off")
local trapPath = nil
if type(SF) == "table" and type(SF.AssetPath) == "function" then
  local okP, p = pcall(SF.AssetPath, "panel-fill.tga")
  if okP and type(p) == "string" then trapPath = p end
end
check(type(trapPath) == "string" and trapPath ~= "",
  "precondition: AssetPath answers a non-empty path with the module off (got "
    .. tostring(trapPath) .. ")")
check(type(trapPath) ~= "string" or trapPath:find("MightiePack", 1, true) == nil,
  "precondition: that path is NOT under the pack's own folder — it points at "
    .. "the standalone addon's folder, which is not installed (got "
    .. tostring(trapPath) .. ")")
check(pkg.assetRoot == nil,
  "precondition: no asset root was claimed (claimPresentation runs only from "
    .. "the Touchstone module's Enable, which never ran)")

-- ── Build the window ──────────────────────────────────────────────────────
local W = pkg.Window
local T = pkg.Theme
check(type(W) == "table" and type(T) == "table", "the window and the theme exist")
local win = W.Frame()
check(type(win) == "table", "the window frame is created with Touchstone off")
check(type(W.bg) == "table", "the window's fill frame exists")

-- ── The fill must be the flat opaque fallback ─────────────────────────────
check(W.bgFill == nil,
  "no nine-slice fill is drawn from the unclaimed path (W.bgFill is "
    .. tostring(type(W.bgFill) == "table" and (#W.bgFill .. " pieces") or W.bgFill)
    .. ") — slices from a folder that does not exist render as nothing, and "
    .. "the interior goes see-through")
local bd = type(W.bg) == "table" and W.bg.backdrop or nil
check(type(bd) == "table" and bd.bgFile == T.tex.solid,
  "the flat opaque fallback stands on the fill frame (backdrop bgFile is "
    .. tostring(type(bd) == "table" and bd.bgFile or bd)
    .. ", expected the theme's solid texture " .. tostring(T.tex.solid) .. ")")

-- ── H-2: the ring falls back to the hairline ────────────────────────────
check(W.frameRing == nil and W.frameRingInner == nil,
  "no ring slices are drawn from the unclaimed path (W.frameRing is "
    .. tostring(type(W.frameRing) == "table" and (#W.frameRing .. " pieces")
      or W.frameRing)
    .. ") — slices from a folder that does not exist render as nothing, "
    .. "and the window stands borderless")
local winBd = type(win) == "table" and win.backdrop or nil
check(type(winBd) == "table" and winBd.edgeFile == T.tex.edge,
  "the hairline fallback stands on the window frame (backdrop edgeFile is "
    .. tostring(type(winBd) == "table" and winBd.edgeFile or winBd)
    .. ", expected the theme's edge texture " .. tostring(T.tex.edge) .. ")")

-- ── H-2: the sidebar falls back to its flat fill ────────────────────────
check(type(W.sidebar) == "table", "the sidebar frame exists")
check(W.sidebarFill == nil and W.sidebarEdge == nil,
  "no sidebar slices are drawn from the unclaimed path (W.sidebarFill is "
    .. tostring(type(W.sidebarFill) == "table" and (#W.sidebarFill .. " pieces")
      or W.sidebarFill) .. ")")
local sideBd = type(W.sidebar) == "table" and W.sidebar.backdrop or nil
check(type(sideBd) == "table" and sideBd.bgFile == T.tex.solid,
  "the sidebar's flat fallback stands (backdrop bgFile is "
    .. tostring(type(sideBd) == "table" and sideBd.bgFile or sideBd)
    .. ", expected the theme's solid texture " .. tostring(T.tex.solid) .. ")")

-- ── B4-26 (A3): the BugReport copy popup also falls back to solid fill ───
local createdPopupTextures = 0
local origCreateFrame = CreateFrame
CreateFrame = function(kind, name, parent, template)
  local f = origCreateFrame(kind, name, parent, template)
  if name == "MightiePackBugReportFrame" and type(f) == "table"
    and type(f.CreateTexture) == "function" then
    local origCT = f.CreateTexture
    f.CreateTexture = function(...)
      createdPopupTextures = createdPopupTextures + 1
      return origCT(...)
    end
  end
  return f
end
pkg.OpenBugReport()
CreateFrame = origCreateFrame
local brFrame = rawget(_G, "MightiePackBugReportFrame")
check(type(brFrame) == "table", "B4-26: BugReport copy popup frame is created with Touchstone off")
check(createdPopupTextures == 0,
  "B4-26: BugReport copy popup draws zero slice textures from unclaimed asset path (got "
    .. tostring(createdPopupTextures) .. ")")
local brBd = type(brFrame) == "table" and brFrame.backdrop or nil
check(type(brBd) == "table" and brBd.bgFile == T.tex.solid and brBd.edgeFile == T.tex.edge,
  "B4-26: BugReport copy popup falls back to solid panel fill and edge backdrop")

if failed == 0 then
  print("window_fill_module_off_spec: ok")
else
  print(("window_fill_module_off_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
