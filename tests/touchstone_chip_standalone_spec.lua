-- touchstone_chip_standalone_spec.lua — the standalone chip, restored.
--
-- Phase 1 of the visual pass reshaped the character chip HOSTED (class-
-- coloured name, four tiles, pill and count line retired) and
-- touchstone_chip_spec.lua now measures that surface. But the pill, the
-- count line and the 54/24 collapse were retired hosted ONLY: on the
-- standalone body — built by the vendored creator before the pack hosts
-- it — they live on, and the Dec 4 assertion-coverage audit of PR #188
-- found their legs (the old chip spec's C2/C3/C4, written when the body
-- it opened WAS the standalone one) had no successor anywhere. This file
-- restores them against the surface they always described.
--
-- The legs are the pre-Phase-1 assertions in their original shape:
--   S1 full mode (54): the chip anchors beside the rail, the spec pill
--      names the spec in force, wears its cap anatomy, and shows; the
--      count line reads the judged rows.
--   S2 collapsed on the Log tab (24): medallion and pill hide, the
--      one-line form reads name · spec · context.
--
-- These legs pass on the pre-Phase-1 code too — the behaviour is
-- unchanged there; what they guard is a future change retiring the
-- standalone chip by accident while meaning to touch only the hosted
-- one. (Run against a hosted body they fail on the pill, the count and
-- both heights, which is the discrimination they exist for.)
local root = (arg and arg[0] or ""):match("^(.*)/tests/[^/]*$") or "."
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install()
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

local W = pkg.Window
local SF = rawget(_G, "StatForge")
local CA = rawget(_G, "ChestAdvisor")
check(type(W) == "table" and type(SF) == "table" and type(CA) == "table",
  "the window, the module and the advisor loaded")
if failed > 0 then os.exit(1) end

-- The player, as the client would report them (the same fixture the
-- hosted chip spec uses, so the two files read as one story).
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

-- The standalone body: the ORIGINAL vendored creator, captured by the
-- seam before it replaced SF.ShowMain (the route touchstone_rail_spec's
-- Phase A takes). The pack window is never opened in this file.
check(type(W._sfShowMain) == "function", "the seam captured the vendored creator")
if type(W._sfShowMain) ~= "function" then os.exit(1) end
W._sfShowMain("upgrades")
local chrome = SF.Chrome()
local chip = chrome.chip
check(type(chip) == "table", "S1: the chip exists")
if type(chip) ~= "table" then os.exit(1) end
check(type(chrome.strip) == "table",
  "S1: this body is the standalone shape (its rail is present)")

local rail = chrome.strip
local chipR, railR = C.Rect(chip), C.Rect(rail)
check(math.abs(chipR.left - (railR.right + 16)) < 0.5,
  "S1: the chip starts where the content area starts (rail right + 16)")
check(math.abs(chipR.height - 54) < 0.5, "S1: the chip is full height (54) on Upgrades")

local pillText = chrome.chipPillText
check(pillText ~= nil and pillText:GetText() == "Restoration",
  "S1: the spec pill names the spec in force (got "
    .. tostring(pillText and pillText:GetText()) .. ")")
local pill = chrome.chipPill
if type(pill) == "table" and type(pill.__capL) == "table" then
  local lc = pill.__capL.texCoord
  check(lc == nil or (lc[1] == 0 and lc[2] == 1 and lc[3] == 0 and lc[4] == 1),
    "S1: the pill's left cap is the whole cap texture, unsliced")
  local rc = pill.__capR.texCoord or {}
  check(rc[1] == 1 and rc[2] == 0 and rc[3] == 0 and rc[4] == 1,
    "S1: the pill's right cap is the cap texture flipped")
  local mtex = pill.__mid and pill.__mid:GetTexture()
  check(type(mtex) == "string" and mtex:find("WHITE8X8$") ~= nil,
    "S1: the pill's middle is a plain stretch (got " .. tostring(mtex) .. ")")
else
  check(false, "S1: the pill carries its cap pieces")
end
check(C.Visible(chrome.chipPill), "S1: the pill shows in full mode")
local countText = chrome.chipCount:GetText() or ""
check(countText:find("2") ~= nil and countText:find("upgrades in your bags") ~= nil,
  "S1: the count reads the judged rows (got " .. countText .. ")")

SF.SelectTab("log")
local chipR2 = C.Rect(chip)
check(math.abs(chipR2.height - 24) < 0.5, "S2: the chip collapses (24) on the Log tab")
check(not C.Visible(chrome.chipPortrait), "S2: the medallion hides when collapsed")
check(not C.Visible(chrome.chipPill), "S2: the pill hides when collapsed")
check(C.Visible(chrome.chipLine), "S2: the one-line form shows")
local line = chrome.chipLine:GetText() or ""
check(line:find("Mightie Drood") ~= nil and line:find("Restoration") ~= nil
  and line:find("Leveling") ~= nil,
  "S2: the line reads name · spec · context (got " .. line .. ")")
SF.SelectTab("upgrades")

if failed > 0 then
  io.stderr:write(failed .. " check(s) failed\n")
  os.exit(1)
end
print("touchstone_chip_standalone_spec: all checks passed")
