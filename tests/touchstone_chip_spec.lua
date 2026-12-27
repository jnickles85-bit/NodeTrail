-- touchstone_chip_spec.lua — Concept A Phase 4, element A4; reshaped by
-- Phase 1 of the visual pass.
--
-- The character chip at the top of the Touchstone body's content area.
-- Hosted (the only way this spec opens it — through the pack window), it
-- is the window's header now:
--   C1 it exists, spans the content area's top starting at the body's own
--      left edge (no rail), and the content frame hangs off its bottom
--      (chip bottom - 10);
--   C2 full on Upgrades (54 of header + 52 of tiles = 106): medallion +
--      portrait, the player's name in the heading serif AND in their
--      class colour, "spec class · scenario" under it;
--   C3 the spec pill and the chip's own count line are retired hosted —
--      the spec lives in the sub line, the counts on the three tiles
--      (2 of 3 / 1 of 3 / 0 of 3 for this fixture, S4);
--   C4 collapsed on the Log tab (24 + 52 = 76): the medallion and parts
--      hide, one line reads "name · spec · context", tiles still shown;
--   C5 the minimap button wears the compass, not the stock gear icon.
local root = (arg and arg[0] or ""):match("^(.*)/tests/[^/]*$") or "."
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install()
-- The client's own globals (the vendored creator calls tinsert for its
-- ESC entry; without it the creation aborts mid-frame inside the attach's
-- pcall and the harness's cached rects go stale).
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

local failed = 0
local function check(cond, msg)
  if cond then
    print("ok   - " .. msg)
  else
    failed = failed + 1
    print("FAIL - " .. msg)
  end
end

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
check(pcall(pkg.EnableModules), "the enabled modules start (as they do at login)")

local SF = rawget(_G, "StatForge")
local CA = rawget(_G, "ChestAdvisor")
check(type(SF) == "table" and type(CA) == "table", "the module and advisor loaded")
if failed > 0 then os.exit(1) end

-- The player, as the client would report them (probed APIs, installed the
-- way a spec installs any global) — including the client's class-colour
-- table, with a DRUID entry in array form.
UnitName = function() return "Mightie Drood" end
UnitLevel = function() return 34 end
UnitClass = function() return "Druid", "DRUID" end
RAID_CLASS_COLORS = { DRUID = { 1.0, 0.49, 0.04 } }
CA.autoGearForText = function() return "Auto (Restoration)" end
CA.getVerdicts = function()
  return {
    ["[Branch of Testing]"] = { verdict = "UPGRADE", id = 9101,
      slotWord = "two-hand", reason = "decided by Healing Power",
      bag = 0, slot = 1 },
    ["[Pelt of Testing]"] = { verdict = "UPGRADE", id = 9102,
      slotWord = "chest", reason = "decided by Spirit", bag = 0, slot = 2 },
    ["[Rock of Testing]"] = { verdict = "NOT_UPGRADE", id = 9103,
      slotWord = "held", reason = "not an upgrade", bag = 0, slot = 3 },
  }
end

SF.ShowMain("upgrades")
local chrome = SF.Chrome()
local chip = chrome.chip
check(type(chip) == "table", "C1: the chip exists")
if type(chip) ~= "table" then os.exit(1) end

local body = rawget(_G, "StatForgeMainFrame")
local content = SF.ContentFrame()
local chipR, bodyR, contentR = C.Rect(chip), C.Rect(body), C.Rect(content)
check(chrome.strip == nil, "C1: hosted, the body has no inner rail")
check(math.abs(chipR.left - (bodyR.left + 12)) < 0.5,
  "C1: the chip starts at the body's own left edge (+12)")
check(math.abs(contentR.top - (chipR.bottom - 10)) < 0.5,
  "C1: the content hangs off the chip's bottom (-10)")

check(math.abs(chipR.height - 106) < 0.5,
  "C2: the chip is full height on Upgrades (54 header + 6 + 46 tiles = 106, got "
    .. string.format("%.1f", chipR.height) .. ")")
check(type(chrome.chipPortrait) == "table", "C2: the medallion portrait exists")
if type(chrome.chipPortrait) == "table" then
  local ptex = chrome.chipPortrait:GetTexture()
  check(type(ptex) == "string" and ptex:find("UI%-Classes%-Circles$") ~= nil,
    "C2: the medallion wears the class badge sheet (got " .. tostring(ptex) .. ")")
  local tc = chrome.chipPortrait.texCoord or {}
  check(tc[1] == 0.75 and tc[2] == 1 and tc[3] == 0 and tc[4] == 0.25,
    "C2: the badge is the DRUID cell of the sheet")
end
check(chrome.chipName:GetText() == "Mightie Drood",
  "C2: the chip names the player (got " .. tostring(chrome.chipName:GetText()) .. ")")
check(type(chrome.chipName.fontPath) == "string"
  and chrome.chipName.fontPath:find("EBGaramond%-SemiBold%.ttf$") ~= nil,
  "C2: the name is set in the shipped heading serif")
local nr, ng, nb = chrome.chipName:GetTextColor()
check(math.abs(nr - 1.0) < 0.01 and math.abs(ng - 0.49) < 0.01
  and math.abs(nb - 0.04) < 0.01,
  "C2: the name wears the DRUID class colour (got "
    .. tostring(nr) .. ", " .. tostring(ng) .. ", " .. tostring(nb) .. ")")
-- The sub line: spec and scenario beneath the name. (The rail's brand
-- title and its serif moved to touchstone_rail_spec's standalone legs —
-- hosted, there is no rail brand to read.)
local sub = chrome.chipSub and chrome.chipSub:GetText() or ""
check(sub == "Restoration Druid · Leveling",
  "C2: the sub line reads spec, class, scenario (got " .. tostring(sub) .. ")")

check(not C.Visible(chrome.chipPill),
  "C3: the spec pill is retired hosted (the spec is in the sub line)")
check(not C.Visible(chrome.chipCount),
  "C3: the chip's count line is retired hosted (the counts are on the tiles)")
check(type(chrome.tileList) == "table" and #chrome.tileList == 3,
  "C3: the header carries the three tiles")
if type(chrome.tileList) == "table" then
  local want = { "2", "1", "0" }
  for i, tile in ipairs(chrome.tileList) do
    check(tile.count:GetText() == want[i] and tile.of:GetText() == "of 3",
      "C3: tile " .. i .. " reads " .. want[i] .. " of 3 (got "
        .. tostring(tile.count:GetText()) .. " " .. tostring(tile.of:GetText()) .. ")")
  end
end

SF.SelectTab("log")
local chipR2 = C.Rect(chip)
check(math.abs(chipR2.height - 76) < 0.5,
  "C4: the chip collapses on the Log tab (24 header + 52 of tiles = 76, got "
    .. string.format("%.1f", chipR2.height) .. ")")
check(not C.Visible(chrome.chipPortrait), "C4: the medallion hides when collapsed")
check(not C.Visible(chrome.chipPill), "C4: the pill hides when collapsed")
check(C.Visible(chrome.chipLine), "C4: the one-line form shows")
check(C.Visible(chrome.tiles), "C4: the tiles stay shown when collapsed")
local line = chrome.chipLine:GetText() or ""
check(line:find("Mightie Drood") ~= nil and line:find("Restoration") ~= nil
  and line:find("Leveling") ~= nil,
  "C4: the line reads name · spec · context (got " .. line .. ")")

if type(Minimap) ~= "table" then Minimap = CreateFrame("Frame", "Minimap") end
-- The stub's buttons lack RegisterForClicks, which the builder calls near
-- its end (the module enable path pcalls it the same way); the button is
-- named, so it is reachable as a global with its icon already set.
pcall(SF.CreateMinimapButton)
local btn = rawget(_G, "StatForgeMinimapButton")
check(type(btn) == "table" and type(btn.icon) == "table", "C5: the minimap button builds")
if type(btn) == "table" and type(btn.icon) == "table" then
  local tex = btn.icon:GetTexture()
  check(type(tex) == "string" and tex:find("compass%.tga$") ~= nil,
    "C5: the minimap icon is the compass mark (got " .. tostring(tex) .. ")")
end

-- (No C6: the first-use splash's drawn ring is the window ring's slice
-- anatomy transplanted into its builder — the stub cannot observe it
-- (its frames track neither regions nor the splash's lazily-built cover
-- in this harness), so that surface is verified in the client on a fresh
-- install, where the splash actually appears.)

if failed > 0 then
  io.stderr:write(failed .. " check(s) failed\n")
  os.exit(1)
end
print("touchstone_chip_spec: all checks passed")
