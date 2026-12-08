-- platediag_spec.lua — the /mp platediag diagnostic (v0.3.79c-beta).
--
-- Structural only: the command runs without error (a) with a plate
-- present on the current nav entry and (b) with artHi absent, and it
-- prints the pinned lines in each shape, including the region walk:
-- the button's frame level, then every region the button owns and
-- every region of any child frame it owns, with draw layers. On the
-- head without the walk, the walk checks below fail.
--
-- Run from the repo root:  lua5.1 tests/platediag_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local chat = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chat[#chat + 1] = tostring(m) end }
SlashCmdList = {}
CreateFrame = function()
  return { SetScript = function() end, RegisterEvent = function() end }
end

local pkg = {}
assert(loadfile(root .. "/MightiePack/Core.lua"))("MightiePack", pkg)
check(type(SlashCmdList.MIGHTIEPACK) == "function", "platediag: /mp handler registered")

local function runMp(cmd)
  for i = #chat, 1, -1 do chat[i] = nil end
  local ok, err = pcall(SlashCmdList.MIGHTIEPACK, cmd)
  check(ok, "platediag: command does not error: " .. tostring(err))
  return table.concat(chat, "\n")
end

-- (a) A plate present on the current nav entry.
do
  local btn = {}
  function btn:IsVisible() return true end
  local plate = {}
  plate._diagPlateColor = { r = 0.1, g = 0.2, b = 0.3, a = 0.38 }
  function plate:IsShown() return true end
  function plate:IsVisible() return true end
  function plate:GetAlpha() return 1 end
  function plate:GetEffectiveAlpha() return 0.5 end
  function plate:GetVertexColor() return 1, 0.5, 0.25, 1 end
  function plate:GetParent() return btn end
  function plate:GetWidth() return 120 end
  function plate:GetHeight() return 20 end
  function plate:GetDrawLayer() return "BACKGROUND", -1 end
  function plate:GetObjectType() return "Texture" end
  btn.artHi = plate

  -- The region walk's cast: a label (FontString), the accent bar
  -- (Texture, no recorded plate colour), and one child frame wearing
  -- a single backdrop-ish texture.
  local label = {}
  function label:GetObjectType() return "FontString" end
  function label:GetDrawLayer() return "OVERLAY", 0 end
  function label:IsShown() return true end
  function label:GetAlpha() return 1 end
  local bar = {}
  function bar:GetObjectType() return "Texture" end
  function bar:GetDrawLayer() return "ARTWORK", 0 end
  function bar:IsShown() return false end
  function bar:GetAlpha() return 1 end
  function bar:GetVertexColor() return 0.9, 0.75, 0.3, 1 end
  local bdTex = {}
  function bdTex:GetObjectType() return "Texture" end
  function bdTex:GetDrawLayer() return "BACKGROUND", -8 end
  function bdTex:IsShown() return true end
  function bdTex:GetAlpha() return 1 end
  function bdTex:GetVertexColor() return 1, 1, 1, 1 end
  local bdChild = {}
  function bdChild:GetFrameLevel() return 16 end
  function bdChild:GetRegions() return bdTex end
  function btn:GetFrameLevel() return 17 end
  function btn:GetRegions() return plate, label, bar end
  function btn:GetChildren() return bdChild end

  pkg.Window = {
    current = "settings",
    NAV = { { key = "settings", label = "Pack Settings", tab = "settings" } },
    navButtons = { settings = btn },
    _diagBuildEntries = 3,
    _diagBuildRuns = 2,
  }

  local out = runMp("platediag")
  check(out:find("platediag: tab=settings", 1, true) ~= nil,
    "platediag (plate): line 1 names the current tab, got: " .. out)
  check(out:find("  button=" .. tostring(btn) .. " plate=" .. tostring(plate), 1, true) ~= nil,
    "platediag (plate): line 2 names the button and the plate")
  check(out:find("  shown=true visible=true", 1, true) ~= nil,
    "platediag (plate): shown/visible line")
  check(out:find("  alpha=1 effectiveAlpha=0.5", 1, true) ~= nil,
    "platediag (plate): alpha line")
  check(out:find("  vertexColor=1,0.5,0.25,1 setColor=0.1,0.2,0.3,0.38", 1, true) ~= nil,
    "platediag (plate): vertex/set colour line, got: " .. out)
  check(out:find("  parent=" .. tostring(btn)
      .. " parentVisible=true parentIsCurrentButton=true", 1, true) ~= nil,
    "platediag (plate): parent line")
  check(out:find("  width=120 height=20 drawLayer=BACKGROUND,-1", 1, true) ~= nil,
    "platediag (plate): size/draw-layer line")
  check(out:find("  buildEntries=3 buildRuns=2", 1, true) ~= nil,
    "platediag (plate): counters line")
  check(out:find("  buttonLevel=17", 1, true) ~= nil,
    "platediag (plate): button level line, got: " .. out)
  check(out:find("  regionsOf=" .. tostring(btn) .. " level=17", 1, true) ~= nil,
    "platediag (plate): button regions header")
  check(out:find("  region 1 type=Texture layer=BACKGROUND,-1 shown=true"
      .. " alpha=1 vertex=1,0.5,0.25,1 setColor=0.1,0.2,0.3,0.38", 1, true) ~= nil,
    "platediag (plate): plate region line carries vertex and set colour")
  check(out:find("  region 2 type=FontString layer=OVERLAY,0 shown=true alpha=1\n",
      1, true) ~= nil,
    "platediag (plate): label region line ends at alpha (no vertex part)")
  check(out:find("  region 3 type=Texture layer=ARTWORK,0 shown=false"
      .. " alpha=1 vertex=0.9,0.75,0.3,1\n", 1, true) ~= nil,
    "platediag (plate): bar region line carries vertex and no set colour")
  check(out:find("  regionsOf=" .. tostring(bdChild) .. " level=16", 1, true) ~= nil,
    "platediag (plate): child frame regions header")
  check(out:find("  region 1 type=Texture layer=BACKGROUND,-8 shown=true"
      .. " alpha=1 vertex=1,1,1,1", 1, true) ~= nil,
    "platediag (plate): child region line")
  check(chat[#chat]:find("setColor", 1, true) == nil,
    "platediag (plate): last printed line (child region) has no set colour")
end

-- (b) artHi absent on the current nav entry.
do
  local btn = {}
  pkg.Window = {
    current = "settings",
    NAV = { { key = "settings", label = "Pack Settings", tab = "settings" } },
    navButtons = { settings = btn },
    _diagBuildEntries = 5,
    _diagBuildRuns = 4,
  }

  local out = runMp("platediag")
  check(out:find("platediag: tab=settings", 1, true) ~= nil,
    "platediag (no plate): line 1 names the current tab, got: " .. out)
  check(out:find("  no plate", 1, true) ~= nil,
    "platediag (no plate): the no-plate line")
  check(out:find("  buildEntries=5 buildRuns=4", 1, true) ~= nil,
    "platediag (no plate): counters line still prints")
  check(out:find("  buttonLevel=n/a", 1, true) ~= nil,
    "platediag (no plate): button level degrades to n/a")
  check(out:find("  regionsOf=" .. tostring(btn) .. " level=n/a", 1, true) ~= nil,
    "platediag (no plate): regions header still prints, level n/a")
end

if failed == 0 then
  print("platediag_spec: ok")
else
  print(("platediag_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
