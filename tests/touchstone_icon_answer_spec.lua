-- touchstone_icon_answer_spec.lua — outside audit MP-3 (Dec 2026).
--
-- The Upgrades row's icon reads accepted only STRING answers:
-- `type(t) == "string"` at the three guarded reads (C_Item.
-- GetItemIconByID, the legacy GetItemIcon, the legacy
-- GetContainerItemInfo). On this fork the first read answers with a
-- NUMBER (a fileID) for most items — SetTexture takes both shapes —
-- so those rows' wells stayed empty even though the client had
-- answered. The reads now share one predicate: a non-empty string
-- OR a number > 0 counts; an empty string and a non-positive number
-- are still misses, and the chain falls through as before.
--
-- The change is vendored: it lives in the UpgradesTab patch
-- (tools/touchstone-patches), never in a hand edit — the sync's
-- verify-shipped is the other half of this pin.
--
-- Fails on the pre-MP-3 patch: the numeric row's icon stays hidden.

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
local CA = rawget(_G, "ChestAdvisor")
check(type(W) == "table" and type(CA) == "table", "the window and the advisor loaded")
if failed > 0 then os.exit(1) end

-- The client's first icon read, answering per id in the shapes this
-- spec pins: a fileID number, a texture path, an empty string, zero.
-- No legacy GetItemIcon and no C_Container: the fall-through reads
-- stay silent, so a rejected first answer leaves the well empty.
C_Item = {
  GetItemInfo = function() return nil end,
  GetItemIconByID = function(id)
    if id == 2511 then return 135911 end
    if id == 1003 then return "Interface\\Icons\\INV_Test_1003" end
    if id == 1004 then return "" end
    if id == 1005 then return 0 end
    return nil
  end,
}

local FIXTURE = {
  ["[Numeric Mace]"] = { verdict = "UPGRADE", id = 2511, slotWord = "one-hand",
    reason = "decided by Strength" },
  ["[String Sword]"] = { verdict = "UPGRADE", id = 1003, slotWord = "one-hand",
    reason = "decided by Strength" },
  ["[Empty Axe]"] = { verdict = "UPGRADE", id = 1004, slotWord = "one-hand",
    reason = "decided by Strength" },
  ["[Zero Bow]"] = { verdict = "UPGRADE", id = 1005, slotWord = "ranged",
    reason = "decided by Agility" },
}
CA.getVerdicts = function() return FIXTURE end
CA.getLog = function() return {} end

check(W.Frame() ~= nil, "the window frame is created")
W.Open("touchstone")
local SF = rawget(_G, "StatForge")
if type(SF) == "table" and type(SF.SelectTab) == "function" then
  pcall(SF.SelectTab, "upgrades")
end

local function rowsOf(prefix)
  local out = {}
  for i = 1, 20 do
    local r = rawget(_G, prefix .. i)
    if type(r) ~= "table" then break end
    out[#out + 1] = r
  end
  return out
end

local up = rowsOf("TouchstoneUpgradeRow")
check(#up == 4, "the Upgrades tab built one row per verdict (got " .. #up .. ")")

local seen = {}
local function checkRow(row)
  if seen[row] then return end
  seen[row] = true
  local name = row.itemName and row.itemName:GetText() or "?"
  if name == "Numeric Mace" then
    check(type(row.icon) == "table" and row.icon:GetTexture() == 135911,
      "a NUMERIC answer (a fileID) becomes the row's icon (got "
      .. tostring(type(row.icon) == "table" and row.icon:GetTexture()) .. ")")
    check(row.icon:IsShown(), "and the icon is shown")
  elseif name == "String Sword" then
    check(type(row.icon) == "table"
      and row.icon:GetTexture() == "Interface\\Icons\\INV_Test_1003",
      "a string answer still becomes the row's icon")
    check(row.icon:IsShown(), "and the icon is shown")
  elseif name == "Empty Axe" then
    check(type(row.icon) == "table" and not row.icon:IsShown(),
      "an EMPTY string is still a miss: the icon stays hidden")
  elseif name == "Zero Bow" then
    check(type(row.icon) == "table" and not row.icon:IsShown(),
      "a ZERO fileID is still a miss: the icon stays hidden")
  else
    check(false, "an unexpected row was built: " .. tostring(name))
  end
end

for _, row in ipairs(up) do
  if row:IsVisible() then checkRow(row) end
end
local upHost = up[1] and up[1]:GetParent() and up[1]:GetParent():GetParent()
  and up[1]:GetParent():GetParent():GetParent()
for _ = 1, 3 do
  if upHost and type(upHost.scrollBy) == "function" then upHost.scrollBy(1) end
  for _, row in ipairs(up) do
    if row:IsVisible() then checkRow(row) end
  end
end
local nSeen = 0
for _ in pairs(seen) do nSeen = nSeen + 1 end
check(nSeen == #up, ("every row was icon-checked (%d of %d)"):format(nSeen, #up))

if failed == 0 then
  print("touchstone_icon_answer_spec: ok")
else
  print(("touchstone_icon_answer_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
