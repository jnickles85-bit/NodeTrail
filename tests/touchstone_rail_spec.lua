-- touchstone_rail_spec.lua — Concept A Phase 3: the sidebar rail, the
-- derived list width, and the window's drawn ring.
--
-- Pins:
--   R1 the rail: a 176-wide child of the body; a brand block (compass mark,
--      the product name, the descriptor); three items (Upgrades / Log /
--      Settings) with their glyphs, from the live registry.
--   R2 selection: firing a rail item's OnClick switches the tab (never
--      SF.SelectTab directly — the wire is what is pinned); the selected
--      item carries its rule down its LEFT edge and its glyph in the accent;
--      an unselected item has no rule.
--   R3 the content frame runs beside the rail: its left edge is the rail's
--      right + 16.
--   R4 ROW_W is dead: the Upgrades row spans the DERIVED width (the content
--      width minus the body's pads), not the retired 780 constant.
--   R5 the window's border is the drawn ring: W.frameRing holds eight
--      textures sliced from panel-edge.tga, tinted the card-line gold, and
--      the window frame's border is not a backdrop edgeFile.
local root = (arg and arg[0] or ""):match("^(.*)/tests/[^/]*$") or "."
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install()

local failed = 0
local function check(cond, msg)
  if cond then
    print("ok   - " .. msg)
  else
    failed = failed + 1
    print("FAIL - " .. msg)
  end
end

-- ── The real pack, loaded the way the client loads it (as the card spec) ──
local pkg = {}
local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "the enabled modules start (as they do at login)")

local W = pkg.Window
local SF = rawget(_G, "StatForge")
local CA = rawget(_G, "ChestAdvisor")
local T = rawget(_G, "MightiePackTheme")
check(type(W) == "table" and type(SF) == "table" and type(CA) == "table",
  "the window, the vendored module and the advisor loaded")
if failed > 0 then os.exit(1) end

C_Item = {
  GetItemInfo = function() return nil end,
  GetItemIconByID = function(id) return "Interface\\Icons\\INV_Test_" .. tostring(id) end,
}
CA.getVerdicts = function()
  return {
    ["[Zweihander of Testing]"] = { verdict = "UPGRADE", id = 9001,
      slotWord = "two-hand", reason = "decided by Healing Power",
      bag = 0, slot = 1 },
    ["[Dented Buckler]"] = { verdict = "NOT_UPGRADE", id = 9002,
      slotWord = "off hand", reason = "not an upgrade", bag = 0, slot = 2 },
  }
end
CA.getLog = function()
  return {
    { at = 1700000000, slot = 16, slotName = "main hand", link = "[Worn Axe]",
      verdict = "NOT_UPGRADE", reason = "you equipped it anyway" },
  }
end

local function depathed(path)
  return (tostring(path or ""):gsub("\\", "/"))
end

local function findNamed(frame, name)
  if type(frame) ~= "table" then return nil end
  if type(frame.GetName) == "function" and frame:GetName() == name then
    return frame
  end
  if type(frame.GetChildren) == "function" then
    for _, child in ipairs(frame:GetChildren()) do
      local hit = findNamed(child, name)
      if hit then return hit end
    end
  end
  return nil
end

check(W.Frame() ~= nil, "the window frame is created")
W.Open("touchstone")
local window = W.Frame()
local main = rawget(_G, "StatForgeMainFrame")
check(type(main) == "table", "the Touchstone body exists inside the window")
local chrome = SF.Chrome()
local rail = chrome and chrome.strip

-- ── R1: the rail and its brand ─────────────────────────────────────────────
check(type(rail) == "table" and rail:GetParent() == main,
  "R1: the rail is a child of the body")
if type(rail) == "table" then
  check(math.abs(C.Rect(rail).width - 176) < 0.5,
    "R1: the rail is 176 wide (got "
      .. string.format("%.1f", C.Rect(rail).width) .. ")")
end
-- The brand block, through the chrome references the vendored UI publishes
-- (plain frames in the harness carry no GetRegions to walk).
local mark = chrome and chrome.brandMark
check(type(mark) == "table"
  and depathed(mark:GetTexture()):find("compass%.tga$") ~= nil,
  "R1: the brand block carries the compass mark")
local brandTitle = chrome and chrome.brandTitle
check(type(brandTitle) == "table"
  and tostring(brandTitle:GetText()):find("Touchstone", 1, true) ~= nil,
  "R1: the brand block names the product (Touchstone)")
local brandSub = chrome and chrome.brandSub
check(type(brandSub) == "table"
  and brandSub:GetText() == "Gear Upgrade Advisor",
  "R1: the brand block carries the descriptor")

-- ── R1/R2: the rail items ──────────────────────────────────────────────────
local items = {}
if type(rail) == "table" then
  for _, child in ipairs(rail:GetChildren()) do
    if child.kind == "Button" and type(child.tabId) == "string" then
      items[child.tabId] = child
    end
  end
end
check(items.upgrades ~= nil and items.log ~= nil and items.options ~= nil,
  "R1: the rail carries the three live tabs")
local GLYPH = { upgrades = "rail%-upgrades%.tga$", log = "rail%-log%.tga$",
  options = "rail%-settings%.tga$" }
local LABEL = { upgrades = "Upgrades", log = "Log", options = "Settings" }
for id, btn in pairs(items) do
  local p = btn.icon and depathed(btn.icon:GetTexture()) or ""
  check(p:find(GLYPH[id]) ~= nil,
    "R1: the " .. id .. " item carries its glyph (" .. p .. ")")
  check(type(btn.label) == "table" and btn.label:GetText() == LABEL[id],
    "R1: the " .. id .. " item is labelled " .. LABEL[id])
end

-- ── R3: the content runs beside the rail ───────────────────────────────────
local content = SF.GetContentFrame()
if type(rail) == "table" and type(content) == "table" then
  local rr, cr = C.Rect(rail), C.Rect(content)
  check(math.abs(cr.left - (rr.right + 16)) < 0.5,
    "R3: the content starts 16 right of the rail (gap "
      .. string.format("%.1f", cr.left - rr.right) .. ")")
end

-- ── R2: selection through the wire ─────────────────────────────────────────
local function fireClick(btn)
  local fn = btn:GetScript("OnClick")
  if fn then fn(btn) end
end
if items.log then fireClick(items.log) end
check(SF.ActiveTab() == "log",
  "R2: firing the Log item's click selects the Log tab")
local up = items.upgrades
if up then
  check(type(up.__underline) ~= "table" or not up.__underline:IsShown(),
    "R2: the unselected item carries no rule")
end
local logBtn = items.log
if logBtn then
  check(type(logBtn.__underline) == "table" and logBtn.__underline:IsShown(),
    "R2: the selected item carries its rule")
  if type(logBtn.__underline) == "table" then
    local pts = logBtn.__underline.points or {}
    local leftBar = false
    for _, p in ipairs(pts) do
      if p[1] == "TOPLEFT" and p[3] == "TOPLEFT" then
        leftBar = true
      end
    end
    check(leftBar, "R2: the selected rule runs down the item's LEFT edge")
  end
  local vc = logBtn.icon.vertexColor or {}
  local r, g, b = vc[1] or -1, vc[2] or -1, vc[3] or -1
  local gr, gg, gb = T.Craft("gold")
  check(math.abs(r - gr) < 0.01 and math.abs(g - gg) < 0.01
    and math.abs(b - gb) < 0.01,
    "R2: the selected glyph takes the accent gold")
end

-- ── R4: ROW_W is dead — the rows span the derived width ────────────────────
if items.upgrades then fireClick(items.upgrades) end
local row1 = findNamed(UIParent, "TouchstoneUpgradeRow1")
check(type(row1) == "table", "R4: the Upgrades list drew its rows")
if type(row1) == "table" and type(content) == "table" then
  local rw = C.Rect(row1).width
  local derived = C.Rect(content).width - 40
  check(math.abs(rw - derived) < 0.5,
    "R4: the row spans the derived width " .. string.format("%.1f", derived)
      .. " (got " .. string.format("%.1f", rw) .. ")")
  check(math.abs(rw - 780) > 1, "R4: the row is NOT the retired 780 constant")
end

-- ── R5: the window's drawn ring ────────────────────────────────────────────
local ring = W.frameRing
check(type(ring) == "table" and #ring == 8,
  "R5: the window frame carries eight ring textures (got "
    .. tostring(type(ring) == "table" and #ring or nil) .. ")")
if type(ring) == "table" and ring[1] then
  local p = depathed(ring[1]:GetTexture())
  check(p:find("panel%-edge%.tga$") ~= nil,
    "R5: the ring is sliced from panel-edge.tga (" .. p .. ")")
  local vc = ring[1].vertexColor or {}
  local r, g, b = vc[1] or -1, vc[2] or -1, vc[3] or -1
  local lr, lg, lb = T.R("cardLine")
  check(math.abs(r - lr) < 0.01 and math.abs(g - lg) < 0.01
    and math.abs(b - lb) < 0.01,
    "R5: the ring is tinted the card-line gold")
  local wbd = window and window:GetBackdrop() or nil
  check(not (type(wbd) == "table" and type(wbd.edgeFile) == "string"),
    "R5: the window frame's border is not a backdrop edgeFile (no tiling)")
  local inner = W.frameRingInner
  check(type(inner) == "table" and #inner == 8,
    "R5: the window ALSO wears the inner hairline — eight more panel-edge "
      .. "slices (the double-rule frame the owner picked)")
  if type(inner) == "table" and inner[1] then
    local ip = (inner[1].points or {})[1] or {}
    check(ip[4] == 5 and ip[5] == -5,
      "R5: the inner ring is inset 5 from the frame's edge (got "
        .. tostring(ip[4]) .. ", " .. tostring(ip[5]) .. ")")
    local ivc = inner[1].vertexColor or {}
    check(math.abs((ivc[4] or -1) - 0.45) < 0.01,
      "R5: the inner ring is dimmed to 0.45 alpha (got "
        .. tostring(ivc[4]) .. ")")
  end
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " check(s) failed\n")
  os.exit(1)
end
print("touchstone_rail_spec: ok")
