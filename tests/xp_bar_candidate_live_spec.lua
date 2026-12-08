-- xp_bar_candidate_live_spec.lua — outside audit MP-4 (Dec 2026).
--
-- XO.FindBar's first two paths took frames on their name alone: a
-- BAR_CANDIDATES global, or a StatusTrackingBarManager child, was
-- returned with no test that it is actually on screen. The
-- container walk below them has always required IsVisible() and
-- GetWidth() > 0; the early paths now apply the same test (both
-- reads through the module's pcall-guarded mcall), and a candidate
-- that fails it falls through to the next path — finally to
-- findContainerBar, which is unchanged.
--
-- The legs: a hidden named candidate and a zero-width one are
-- skipped for the container's live bar; a live named candidate is
-- still the pick (the guard breaks nothing); a hidden XP-named
-- manager child does not win over a visible sibling; a manager
-- whose only child is hidden falls through to the container; and
-- a candidate whose IsVisible raises answers "not live", never an
-- error.
--
-- Fails on the unguarded code: the first leg returns the hidden
-- MainMenuExpBar.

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

local pkg = {}
local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

loadFile("Theme.lua")
loadFile("Modules/XpOverlay/Core.lua")
local XO = pkg.XpOverlay
check(type(XO) == "table" and type(XO.FindBar) == "function",
  "the overlay module loaded with FindBar")
if failed > 0 then os.exit(1) end

-- ── The fall-through: one live bar in the main container ──────────────
local function fakeBar(parent, texID, w)
  local b = CreateFrame("StatusBar", nil, parent)
  b:SetSize(w or 891, 14)
  local tex = { id = texID }
  tex.GetTexture = function(self) return self.id end
  b.GetObjectType = function() return "StatusBar" end
  b.GetStatusBarTexture = function() return tex end
  return b
end
local mainCont = CreateFrame("Frame", "MainStatusTrackingBarContainer", UIParent)
local wrap = CreateFrame("Frame", nil, mainCont)
local containerBar = fakeBar(wrap, 8143695, 891)

-- A plain-table candidate: the early paths read only IsVisible and
-- GetWidth on it (through mcall), never more.
local function candidate(visible, width)
  return {
    IsVisible = function() return visible end,
    GetWidth = function() return width end,
  }
end

-- ── Leg 1: a HIDDEN named candidate is skipped ─────────────────────────
rawset(_G, "MainMenuExpBar", candidate(false, 400))
local pick, desc = XO.FindBar()
check(pick == containerBar,
  "a hidden MainMenuExpBar is skipped; the container's live bar is the pick")
check(desc == "MainStatusTrackingBarContainer > StatusBar (texture 8143695)",
  "and the description is the container's (got: " .. tostring(desc) .. ")")

-- ── Leg 2: a zero-width named candidate is skipped ─────────────────────
rawset(_G, "MainMenuExpBar", candidate(true, 0))
pick, desc = XO.FindBar()
check(pick == containerBar,
  "a visible but zero-width MainMenuExpBar is skipped the same way")

-- ── Leg 3: a candidate whose IsVisible raises answers "not live" ──────
rawset(_G, "MainMenuExpBar", {
  IsVisible = function() error("IsVisible exploded") end,
  GetWidth = function() return 400 end,
})
local okFind, pick3 = pcall(XO.FindBar)
check(okFind and pick3 == containerBar,
  "a raising IsVisible is a skip, never an error")

-- ── Leg 4: a live named candidate is still the pick ────────────────────
local live = candidate(true, 400)
rawset(_G, "MainMenuExpBar", live)
pick, desc = XO.FindBar()
check(pick == live and desc == "MainMenuExpBar",
  "a visible, real-width MainMenuExpBar is returned as before")

-- ── Leg 5: the manager's hidden XP-named child does not win ───────────
rawset(_G, "MainMenuExpBar", nil)
local function mgrChild(name, visible, width)
  return {
    GetObjectType = function() return "StatusBar" end,
    GetName = function() return name end,
    IsVisible = function() return visible end,
    GetWidth = function() return width end,
  }
end
local hiddenXP = mgrChild("XPBar", false, 500)
local visibleRep = mgrChild("RepBar", true, 300)
rawset(_G, "StatusTrackingBarManager", {
  GetChildren = function() return hiddenXP, visibleRep end,
})
pick, desc = XO.FindBar()
check(pick == visibleRep and desc == "RepBar",
  "the hidden XP-named child is skipped; the visible sibling is the pick (got: "
  .. tostring(desc) .. ")")

-- ── Leg 6: a manager with only a hidden child falls through ───────────
rawset(_G, "StatusTrackingBarManager", {
  GetChildren = function() return hiddenXP end,
})
pick, desc = XO.FindBar()
check(pick == containerBar,
  "no live manager child: discovery falls through to the container walk")

if failed == 0 then
  print("xp_bar_candidate_live_spec: ok")
else
  print(("xp_bar_candidate_live_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
