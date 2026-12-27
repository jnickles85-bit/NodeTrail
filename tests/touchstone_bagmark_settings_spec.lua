-- touchstone_bagmark_settings_spec.lua — B1 (Wonder audit Part B): the bag
-- arrows toggle leaves the slash-only ghetto.
--
-- THE GAP. `/up bagmark <on|off>` (card t_ee6dec52) is a mainstream display
-- toggle — it hides or shows the green upgrade arrows in the bags — but it
-- was the only one of the "What Touchstone shows" family with no Settings
-- control: Tooltip line, Upgrade toast and the marker glyphs all have
-- checkboxes on the Options tab, bag arrows had none (zero bagmark hits in
-- OptionsTab at the audited head).
--
-- WHAT THIS FILE PINS, on the live hosted path (the pack window, the
-- Settings sub-tab, the real slash handler behind the checkbox):
--   1. a checkbox named TouchstoneOptBagMark exists, labelled "Bag arrows";
--   2. it starts CHECKED (bag arrows default on; a missing key reads as on);
--   3. unchecking it writes through the slash path: ChestAdvisorDB.bagMark
--      becomes false and the advisor's own reader agrees;
--   4. checking it again restores true;
--   5. a state changed elsewhere (the slash command itself) is what the
--      checkbox shows after a re-render — syncShown re-reads, never assumes;
--   6. the new row does not overlap the shows row above it or the Reset
--      button below it (it is its own flowed block).

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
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

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
local okEnable, errEnable = pcall(pkg.EnableModules)
check(okEnable, "the enabled modules start: " .. tostring(errEnable))

local W = pkg.Window
local SF = rawget(_G, "StatForge")
check(type(W) == "table" and type(SF) == "table", "the window and the vendored body exist")
if not (type(W) == "table" and type(SF) == "table") then
  io.stderr:write(failed .. " of " .. checks .. " check(s) failed\n")
  os.exit(1)
end

W.Open("touchstone")
SF.SelectTab("options")

local cb = rawget(_G, "TouchstoneOptBagMark")
check(type(cb) == "table", "1. the TouchstoneOptBagMark checkbox exists on the Settings tab")
if type(cb) ~= "table" then
  io.stderr:write(failed .. " of " .. checks .. " check(s) failed\n")
  os.exit(1)
end
check(type(cb.label) == "table" and cb.label:GetText() == "Bag arrows",
  "1. its label reads 'Bag arrows' (got " .. tostring(type(cb.label) == "table" and cb.label:GetText()) .. ")")

local advisor = rawget(_G, "ChestAdvisor")
check(type(advisor) == "table" and type(advisor._bagMarkOn) == "function",
  "precondition: the advisor exposes _bagMarkOn")
check(rawget(_G, "ChestAdvisorDB") == nil or ChestAdvisorDB.bagMark == nil,
  "precondition: no bagMark key saved yet")
check(cb:GetChecked() == true, "2. the checkbox starts checked (bag arrows default on)")
check(advisor._bagMarkOn() == true, "2. the advisor agrees the arrows are on")

local function click(box, checked)
  box:SetChecked(checked)
  check(type(box.scripts) == "table" and type(box.scripts.OnClick) == "function",
    "the checkbox has an OnClick script")
  if type(box.scripts) == "table" and type(box.scripts.OnClick) == "function" then
    box.scripts.OnClick(box)
  end
end

click(cb, false)
check(ChestAdvisorDB ~= nil and ChestAdvisorDB.bagMark == false,
  "3. unchecking persists bagMark = false through the slash path")
check(advisor._bagMarkOn() == false, "3. the advisor's reader now reports the arrows off")
check(cb:GetChecked() == false, "3. the checkbox stays unchecked after the click (syncShown agrees)")

click(cb, true)
check(ChestAdvisorDB.bagMark == true, "4. checking persists bagMark = true")
check(advisor._bagMarkOn() == true, "4. the advisor's reader reports the arrows on")

-- The slash command itself flips the state; a re-render must show THAT.
SlashCmdList.CHESTADVISOR("bagmark off")
check(advisor._bagMarkOn() == false, "5. precondition: the slash command turned the arrows off")
SF.SelectTab("options")
check(cb:GetChecked() == false, "5. after re-render the checkbox shows the slash-set state")
SlashCmdList.CHESTADVISOR("bagmark on")

local L = type(SF.OptionsTabLayout) == "function" and SF.OptionsTabLayout() or nil
check(type(L) == "table" and type(L.host) == "table", "6. the layout snapshot exists")
if type(L) == "table" and type(L.host) == "table" then
  local host = L.host
  check(type(host.tooltipCheck) == "table" and not C.Overlaps(cb, host.tooltipCheck),
    "6. the bag arrows row does not overlap the shows row")
  check(type(host.resetButton) == "table" and not C.Overlaps(cb, host.resetButton),
    "6. the bag arrows row does not overlap the Reset button")
end

io.stderr:write(checks .. " checks, " .. failed .. " failed\n")
os.exit(failed == 0 and 0 or 1)
