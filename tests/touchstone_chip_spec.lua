-- touchstone_chip_spec.lua — Concept A Phase 4, element A4.
--
-- The character chip at the top of the Touchstone body's content area:
--   C1 it exists, spans the content area's top, and the content frame
--      hangs off its bottom (chip bottom - 10);
--   C2 full on Upgrades (54): medallion + portrait, the player's name in
--      the heading serif, "level class" under it;
--   C3 the spec pill names the spec in force ("Restoration", out of the
--      advisor's "Auto (Restoration)"), and the count reads the judged
--      rows ("2 upgrades in your bags");
--   C4 collapsed on the Log tab (24): the medallion and parts hide, one
--      line reads "name · spec · context";
--   C5 the minimap button wears the compass, not the stock gear icon.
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

local SF = rawget(_G, "StatForge")
local CA = rawget(_G, "ChestAdvisor")
check(type(SF) == "table" and type(CA) == "table", "the module and advisor loaded")
if failed > 0 then os.exit(1) end

-- The player, as the client would report them (probed APIs, installed the
-- way a spec installs any global).
UnitName = function() return "Mightie Drood" end
UnitLevel = function() return 34 end
UnitClass = function() return "Druid", "DRUID" end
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

local rail = chrome.strip
local content = SF.ContentFrame()
local chipR, railR, contentR = C.Rect(chip), C.Rect(rail), C.Rect(content)
check(math.abs(chipR.left - (railR.right + 16)) < 0.5,
  "C1: the chip starts where the content area starts (rail right + 16)")
check(math.abs(contentR.top - (chipR.bottom - 10)) < 0.5,
  "C1: the content hangs off the chip's bottom (-10)")

check(math.abs(chipR.height - 54) < 0.5, "C2: the chip is full height (54) on Upgrades")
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
check(type(chrome.brandTitle.fontPath) == "string"
  and chrome.brandTitle.fontPath:find("EBGaramond%-SemiBold%.ttf$") ~= nil,
  "C2: the brand title takes the heading serif too")

local pillText = chrome.chipPillText
check(pillText ~= nil and pillText:GetText() == "Restoration",
  "C3: the spec pill names the spec in force (got "
    .. tostring(pillText and pillText:GetText()) .. ")")
local pill = chrome.chipPill
if type(pill) == "table" and type(pill.__capL) == "table" then
  local lc = pill.__capL.texCoord
  check(lc == nil or (lc[1] == 0 and lc[2] == 1 and lc[3] == 0 and lc[4] == 1),
    "C3: the pill's left cap is the whole cap texture, unsliced")
  local rc = pill.__capR.texCoord or {}
  check(rc[1] == 1 and rc[2] == 0 and rc[3] == 0 and rc[4] == 1,
    "C3: the pill's right cap is the cap texture flipped")
  local mtex = pill.__mid and pill.__mid:GetTexture()
  check(type(mtex) == "string" and mtex:find("WHITE8X8$") ~= nil,
    "C3: the pill's middle is a plain stretch (got " .. tostring(mtex) .. ")")
else
  check(false, "C3: the pill carries its cap pieces")
end
check(C.Visible(chrome.chipPill), "C3: the pill shows in full mode")
local countText = chrome.chipCount:GetText() or ""
check(countText:find("2") ~= nil and countText:find("upgrades in your bags") ~= nil,
  "C3: the count reads the judged rows (got " .. countText .. ")")

SF.SelectTab("log")
local chipR2 = C.Rect(chip)
check(math.abs(chipR2.height - 24) < 0.5, "C4: the chip collapses (24) on the Log tab")
check(not C.Visible(chrome.chipPortrait), "C4: the medallion hides when collapsed")
check(not C.Visible(chrome.chipPill), "C4: the pill hides when collapsed")
check(C.Visible(chrome.chipLine), "C4: the one-line form shows")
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
