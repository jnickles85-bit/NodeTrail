-- offspec_tooltip_placement_spec.lua — Off-spec tooltip line placement
-- (Modules/OffSpec/Core.lua, owner ruling Dec 22 2026).
--
-- Pins:
--   A. EvaluateLink carries tooltipLine = bare line + the judge's reason
--      (its margin phrase); `line` stays byte-identical for the pills and
--      the post-call fallback. Empty reason -> tooltipLine == line.
--   B. The pre-call inserts the line directly under Touchstone's verdict:
--      after the LAST line-data carrying Touchstone's mark; with no marked
--      line, at the end of the item's own list. Rebuild-safe (a second
--      pre-call on the same data leaves exactly one off-spec line).
--   C. Guards: scan tooltips and appended (non-primary) sections get
--      nothing; a main-spec UPGRADE suppresses the line entirely.
--   D. The post-call fallback never duplicates a pre-call-placed line
--      (rendered-line guard) and, on its own, still appends the bare line.
--
-- Run from the repo root:  lua5.1 tests/offspec_tooltip_placement_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local failures = 0
local function check(name, cond, extra)
  if cond then return true end
  failures = failures + 1
  print("FAIL: " .. tostring(name) .. (extra ~= nil and (" -- " .. tostring(extra)) or ""))
  return false
end

-- ---------------------------------------------------------------------------
-- Mock client environment (Lua 5.1)
-- ---------------------------------------------------------------------------

local LINK = "|cff0070dd|Hitem:3001::::::::25:::::|h[Dervish Leggings of Agility]|h|r"
local REASON = "physical +6.2% · band ±1.0%"
local judgeReason = REASON
local judgeMainUpgrade = false

rawset(_G, "UnitClass", function() return "Druid", "DRUID" end)
rawset(_G, "UnitLevel", function() return 25 end)
rawset(_G, "InCombatLockdown", function() return false end)
rawset(_G, "C_Item", {
  GetItemInfoInstant = function(id)
    if id == 3001 then return id, "Armor", "Leather", "INVTYPE_LEGS" end
    return id, "Trade Goods", "Cloth", ""
  end,
})
rawset(_G, "CreateColor", function(r, g, b)
  return { _r = r, _g = g, _b = b, GetRGB = function() return r, g, b end }
end)
rawset(_G, "Enum", { TooltipDataType = { Item = 0 } })

local preCalls, postCalls = {}, {}
rawset(_G, "TooltipDataProcessor", {
  AddTooltipPreCall = function(dt, fn) preCalls[#preCalls + 1] = { dataType = dt, fn = fn } end,
  AddTooltipPostCall = function(dt, fn) postCalls[#postCalls + 1] = { dataType = dt, fn = fn } end,
})

local function makeFrame()
  local f = {}
  function f:SetScript(_, handler) self._handler = handler end
  function f:RegisterEvent(ev) self._events = self._events or {}; self._events[ev] = true end
  function f:UnregisterEvent(ev) if self._events then self._events[ev] = nil end end
  return f
end
rawset(_G, "CreateFrame", function() return makeFrame() end)

rawset(_G, "ChestAdvisorDB", { role = {}, offSpec = "feral_cat" })

local ca = { _judgeEpoch = nil, _tooltipUI = { LINE_MARK = "__touchstoneVerdict" } }
function ca.buildSpec()
  return { class = "DRUID", weightsKey = "resto", role = "spell",
    clientRole = "HEALER", context = "dungeon", level = 25 }
end
function ca.lookupSpec(_, key)
  if key == "feral_cat" then
    return { key = "feral_cat", name = "Feral (Cat)", weightsKey = "feral_cat",
      role = "DAMAGER", orderWord = "melee" }
  end
  return nil
end
function ca._readWornLinks() return {} end
function ca._judgeQuestReward(_, _, _, spec)
  if spec.weightsKey == "feral_cat" then return "UPGRADE", judgeReason end
  if judgeMainUpgrade then return "UPGRADE", "decided by Healing" end
  return "NOT_UPGRADE", "decided by Healing"
end
rawset(_G, "ChestAdvisor", ca)

local pkg = {
  Print = function() end,
  Theme = { R = function(name) if name == "offSpecUp" then return 0.4, 0.8, 1 end return 1, 1, 1 end },
}
local chunk = assert(loadfile(root .. "/MightiePack/Modules/OffSpec/Core.lua"))
chunk("MightiePack", pkg)
local OS = pkg.OffSpec

-- ---------------------------------------------------------------------------
-- A. EvaluateLink: bare line untouched, tooltipLine carries the margin
-- ---------------------------------------------------------------------------
do
  local res = OS.EvaluateLink(LINK)
  check("A1. off-spec UPGRADE evaluates", type(res) == "table" and res.verdict == "UPGRADE")
  check("A2. line stays bare", res ~= nil and res.line == "Off-spec upgrade (Feral (Cat))",
    res and res.line)
  check("A3. tooltipLine carries the judge's margin",
    res ~= nil and res.tooltipLine == "Off-spec upgrade (Feral (Cat)) — " .. REASON,
    res and res.tooltipLine)
  judgeReason = ""
  local res2 = OS.EvaluateLink(LINK)
  check("A4. empty reason -> tooltipLine == line",
    type(res2) == "table" and res2.tooltipLine == res2.line)
  judgeReason = REASON
end

-- ---------------------------------------------------------------------------
-- B. Pre-call placement
-- ---------------------------------------------------------------------------
local function plainTip()
  return { GetName = function() return "GameTooltip" end }
end
local function countOwnMarked(lines)
  local n = 0
  for _, ld in ipairs(lines) do
    if type(ld) == "table" and ld["__mightiePackOffSpec"] then n = n + 1 end
  end
  return n
end

do
  check("B0. EnableRuntime installs the hook", OS.EnableRuntime() == true and OS._hooked == true)
  check("B0b. one pre-call and one post-call registered for Item",
    #preCalls == 1 and #postCalls == 1
    and preCalls[1].dataType == 0 and postCalls[1].dataType == 0)
  local preCall = preCalls[1].fn

  local data = { hyperlink = LINK, lines = {
    { leftText = "Dervish Leggings of Agility" },
    { leftText = "82 Armor" },
    { leftText = "+11 Agility" },
    { leftText = "Not an upgrade — about even", ["__touchstoneVerdict"] = true },
    { leftText = "healing +0.0% · band ±0.0%", ["__touchstoneVerdict"] = true },
  } }
  preCall(plainTip(), data)
  check("B1. line inserted after the last verdict line",
    #data.lines == 6 and data.lines[6]["__mightiePackOffSpec"] == true,
    #data.lines)
  check("B2. inserted text is the margin line",
    data.lines[6] ~= nil and data.lines[6].leftText
      == "Off-spec upgrade (Feral (Cat)) — " .. REASON,
    data.lines[6] and data.lines[6].leftText)
  check("B3. inserted line wraps and carries a colour object",
    data.lines[6] ~= nil and data.lines[6].wrapText == true
    and type(data.lines[6].leftColor) == "table")

  preCall(plainTip(), data)
  check("B4. rebuild: second pre-call leaves exactly one off-spec line",
    #data.lines == 6 and countOwnMarked(data.lines) == 1, #data.lines)

  local mid = { hyperlink = LINK, lines = {
    { leftText = "Dervish Leggings of Agility" },
    { leftText = "Not an upgrade — about even", ["__touchstoneVerdict"] = true },
    { leftText = "Requires Level 25" },
  } }
  preCall(plainTip(), mid)
  check("B5. marked line mid-list: inserted directly under it",
    #mid.lines == 4 and mid.lines[3]["__mightiePackOffSpec"] == true
    and mid.lines[4].leftText == "Requires Level 25")

  local bare = { hyperlink = LINK, lines = {
    { leftText = "Dervish Leggings of Agility" },
    { leftText = "82 Armor" },
  } }
  preCall(plainTip(), bare)
  check("B6. no verdict line: appended at the end of the item's own list",
    #bare.lines == 3 and bare.lines[3]["__mightiePackOffSpec"] == true)
end

-- ---------------------------------------------------------------------------
-- C. Guards
-- ---------------------------------------------------------------------------
do
  local preCall = preCalls[1].fn
  local scanData = { hyperlink = LINK, lines = { { leftText = "x" } } }
  preCall({ GetName = function() return "MightiePackScanTip" end }, scanData)
  check("C1. scan tooltip gets nothing", #scanData.lines == 1)

  local appended = { hyperlink = LINK, lines = { { leftText = "x" } } }
  local otherData = { lines = {} }
  preCall({ GetName = function() return "GameTooltip" end,
    GetPrimaryTooltipData = function() return otherData end }, appended)
  check("C2. appended (non-primary) section gets nothing", #appended.lines == 1)

  judgeMainUpgrade = true
  local suppressed = { hyperlink = LINK, lines = {
    { leftText = "Upgrade — decided by Healing", ["__touchstoneVerdict"] = true },
  } }
  preCall(plainTip(), suppressed)
  check("C3. main-spec UPGRADE suppresses the off-spec line", #suppressed.lines == 1)
  judgeMainUpgrade = false
end

-- ---------------------------------------------------------------------------
-- D. Post-call fallback: no duplicate after the pre-call; bare line alone
-- ---------------------------------------------------------------------------
do
  local added = {}
  local tip = {
    GetName = function() return "GameTooltip" end,
    NumLines = function() return 1 end,
    GetItem = function() return "Dervish Leggings of Agility", LINK end,
    AddLine = function(_, text) added[#added + 1] = text end,
  }
  rawset(_G, "GameTooltipTextLeft1",
    { GetText = function() return "Off-spec upgrade (Feral (Cat)) — " .. REASON end })
  OS._onTooltipItem(tip, { hyperlink = LINK })
  check("D1. post-call adds nothing when the pre-call line is rendered", #added == 0)
  rawset(_G, "GameTooltipTextLeft1", nil)

  local added2 = {}
  local tip2 = {
    GetName = function() return "GameTooltip" end,
    NumLines = function() return 0 end,
    GetItem = function() return "Dervish Leggings of Agility", LINK end,
    AddLine = function(_, text) added2[#added2 + 1] = text end,
  }
  OS._onTooltipItem(tip2, { hyperlink = LINK })
  check("D2. post-call alone appends the bare line",
    #added2 == 1 and added2[1] == "Off-spec upgrade (Feral (Cat))",
    added2[1])
end

if failures == 0 then
  print("offspec_tooltip_placement_spec: ok")
else
  print(string.format("offspec_tooltip_placement_spec: FAILED (%d)", failures))
  os.exit(1)
end
