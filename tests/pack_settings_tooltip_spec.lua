-- pack_settings_tooltip_spec.lua — the owner's v0.4.8-beta test:
-- Pack Settings tooltips showed NOWHERE on the page (module rows,
-- feature toggles, Off-spec, Gear for), while the Touchstone page's
-- context tooltips worked and every harness leg stayed green.
--
-- THE ROOT CAUSES (two, compounding). Every Pack Settings tooltip
-- handler lives on the small control frame itself — for the checkbox
-- rows, the kit's 24x24 box (Theme.lua T.Checkbox:
-- SetSize(T.space.lg, T.space.lg), OnEnter installed on the button).
--   1. The row's words are a FontString anchored OUTSIDE the box's
--      rect (LEFT of the box's RIGHT edge), and a FontString is never
--      a mouse target and does not extend its parent's hit rect: the
--      client's OnEnter fires only inside the frame's own hit rect,
--      so hovering the label — the natural target — entered nothing.
--      The Gear-for row frame compounded it: anchored with a single
--      point, it had no width, and a widthless frame owns no mouse.
--   2. The kit checkbox never stated its mouse: it relied on the
--      frame kind's default. The pack's own client model is born with
--      mouse on Buttons only (tests/support/wowclient.lua), so in the
--      model the box owned NO point at all — the window's background
--      catcher answered instead (measured below, pre-fix). A control
--      whose input depends on an unstated default is exactly the
--      silent-dead-control class that model exists to catch.
-- The harness could not see either: kit_tooltip_spec tests T.Tooltip
-- in isolation, kit_widgets_spec invokes a bare checkbox's stored
-- OnEnter directly, and no spec ever asked the client's hit-testing
-- (C.MouseOwnerAt) who owns the point over a row's words.
--
-- WHAT THIS FILE PINS, through the shipped wiring (full TOC, the real
-- panel, W.Open("settings")) and the model's hit-testing:
--   T1  the point over the Touchstone row's LABEL belongs to the
--       row's checkbox, and entering it shows the module tooltip;
--   T2  the same for a feature row's label (Turn-in XP overlay);
--   T3  the point over the Off-spec label belongs to its row frame,
--       and entering it shows the Off-spec tooltip;
--   T4  the point over the Gear-for label belongs to its row frame,
--       and entering it shows the Gear-for tooltip;
--   T5  leaving hides the tooltip.
-- On the pre-fix code T1–T4 fail at the ownership question: the label
-- point is owned by something else (or nothing), never the control.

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

-- A recording GameTooltip: the calls are the evidence. Any other
-- method the body asks for is a quiet no-op (the metatable), so the
-- stub never becomes the reason a load path behaves differently.
local tipCalls = {}
GameTooltip = {
  SetOwner = function(self, owner, anchor)
    tipCalls[#tipCalls + 1] = { "SetOwner", owner, anchor }
  end,
  SetText = function(self, t) tipCalls[#tipCalls + 1] = { "SetText", t } end,
  AddLine = function(self, t) tipCalls[#tipCalls + 1] = { "AddLine", t } end,
  Show = function(self) tipCalls[#tipCalls + 1] = { "Show" } end,
  Hide = function(self) tipCalls[#tipCalls + 1] = { "Hide" } end,
}
setmetatable(GameTooltip, {
  __index = function() return function() return nil end end,
})
GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "9.9.9" end
  if what == "Interface" then return "16001" end
  return nil
end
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

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "the enabled modules start")

local W = pkg.Window
W.Open("settings")
local panel = pkg.optionsPanel
local boxes = pkg.optionsBoxes
check(type(panel) == "table" and type(boxes) == "table",
  "the Pack Settings panel built with its rows")

-- The first descendant of `frame` whose text is exactly `text`.
local function findText(frame, text)
  if type(frame) ~= "table" or type(frame.GetChildren) ~= "function" then
    return nil
  end
  for _, kid in ipairs(frame:GetChildren()) do
    if type(kid) == "table" and type(kid.GetText) == "function" then
      local ok, t = pcall(kid.GetText, kid)
      if ok and t == text then return kid end
    end
    local deep = findText(kid, text)
    if deep then return deep end
  end
  return nil
end

local function tipTextShown()
  for _, c in ipairs(tipCalls) do
    if c[1] == "SetText" then return c[2] end
  end
  return nil
end

-- Hover the centre of `labelFS`: the client gives the point to its
-- hit-test owner; only if that owner is `want` can its OnEnter be the
-- one the player triggers. Fire it and read the tooltip back.
local function hoverLabel(labelFS, want, wantTitle, tag)
  check(type(labelFS) == "table", tag .. " premise: the label exists")
  if type(labelFS) ~= "table" then return end
  local x, y = C.Centre(labelFS)
  local owner = C.MouseOwnerAt(x, y)
  check(owner == want,
    tag .. " the point over the label belongs to the row's control (owner is "
      .. tostring(owner and (owner.Name or owner.kind) or nil) .. ")")
  if owner ~= want then return end
  tipCalls = {}
  check(C.FireScript(owner, "OnEnter"),
    tag .. " the owner's OnEnter fires")
  check(tipTextShown() == wantTitle,
    tag .. " the tooltip's title is '" .. wantTitle .. "' (got "
      .. tostring(tipTextShown()) .. ")")
end

-- T1: the Touchstone module row.
hoverLabel(findText(boxes.Touchstone, "Touchstone"),
  boxes.Touchstone, "Touchstone", "T1")

-- T5: leaving the same control hides the tooltip.
tipCalls = {}
C.FireScript(boxes.Touchstone, "OnLeave")
local hid = false
for _, c in ipairs(tipCalls) do if c[1] == "Hide" then hid = true end end
check(hid, "T5 leaving the module row hides the tooltip")

-- T2: a feature row.
hoverLabel(findText(boxes.XpOverlay, "Turn-in XP overlay"),
  boxes.XpOverlay, "Turn-in XP overlay", "T2")

-- T3: the Off-spec row — the label's parent IS the row frame.
local offLabel = findText(panel, "Off-spec")
check(type(offLabel) == "table", "T3 premise: the Off-spec label exists")
if type(offLabel) == "table" then
  hoverLabel(offLabel, offLabel:GetParent(), "Off-spec", "T3")
end

-- T4: the Gear-for row.
check(type(boxes.GearForRow) == "table", "T4 premise: the Gear-for row exists")
if type(boxes.GearForRow) == "table" then
  hoverLabel(findText(boxes.GearForRow, "Gear for"),
    boxes.GearForRow, "Gear for", "T4")
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " check(s) failed\n")
  os.exit(1)
end
print("pack_settings_tooltip_spec: ok")
