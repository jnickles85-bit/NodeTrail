-- touchstone_loot_roll_tooltip_spec.lua — the loot-roll tooltip surface (card t_c5218d74)
--
-- OWNER'S REPORT (Dec 25, 2026, 21:47 ET, paladin mid-Maraudon): the boss-drop
-- loot roll window's item tooltip showed NO MightiePack judgement — no verdict,
-- no refusal, silence — while every other tooltip surface judged normally. The
-- seam research (t_96ed052c) confirmed: the roll tooltip IS a
-- TooltipDataProcessor Item tooltip (Mastercraft's and TSM's Item post-calls
-- render on it) and tip:GetItem() returns the rolled link there (Zygor's
-- ItemScore reads it); MightiePack's hook fires — the silence was
-- tooltipRowFor finding no row (a rolled item is not in the bags yet, so it
-- has no bag, quest or AH row).
--
-- The fix is the auction surface's pattern, second instance: a loot-roll twin
-- of ChestAdvisor._ahRowFor, gated on "a shown GroupLootFrame owns this link",
-- plus an unstored UNKNOWN refusal row when the roll owns the tooltip but the
-- seam cannot be read. This spec drives the REAL pre-call through the real
-- vendored tree. Legs:
--   0. bag hover  (real scan row)   ─┐
--   1. AH hover   (on-demand judge)  ├─ byte-identical regression pins: the
--   2. quest hover (reward refresh) ─┘  exact lines these surfaces printed on
--                                        the base commit (2c1a9e7).
--   A. the owner's pair (Noxxion's Shackles vs worn Emerald Vambraces) shows
--      its verdict line on the roll tooltip, judged once and cached.
--   B. an upgrade roll shows the green verdict line.
--   C. a non-roll hover, and a non-equip roll (potion), stay silent.
--   D. fail-closed: unreadable link, unreadable rollID, secret rollID, and
--      item data the client has not cached each render a visible
--      "Can't judge — …" refusal, never stored (judged/rows unchanged).
--   E. an epoch move re-judges; a hidden roll frame stops serving its row
--      (and stops refusing); LOOT_ROLLS_COMPLETE drops every row.
--   F. the tooltip itself is never Show/SetOwner/SetHyperlink/ClearLines'd,
--      and the new code carries no verdict math of its own (it calls
--      judgeQuestReward, the one link-generic comparator).
--
-- Run from the repo root:  lua5.1 tests/touchstone_loot_roll_tooltip_spec.lua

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

local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "holy", context = "raid" }

local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

-- The shipping tooltip surface: capture the PRE-call the module registers.
local preCall
TooltipDataProcessor = {
  AddTooltipPreCall = function(kind, fn) preCall = fn end,
}
if not Enum then Enum = { TooltipDataType = { Item = 0 } } end
if not CreateColor then
  CreateColor = function(r, g, b)
    return { GetRGB = function() return r, g, b end }
  end
end

-- The quest surface's own scan tooltip needs the client's methods (the quest
-- ghost spec's wrapper — the hover path writes to ChestAdvisorTip, never to
-- GameTooltip).
local rawCreateFrame = CreateFrame
CreateFrame = function(kind, name, parent, template)
  local f = rawCreateFrame(kind, name, parent, template)
  if name == "ChestAdvisorTip" then
    f.SetOwner = function() end
    f.ClearLines = function(self) self.__lines = {} self.__hyper = nil end
    f.SetHyperlink = function(self, link) self.__hyper = link end
    f.AddLine = function(self, text)
      self.__lines = self.__lines or {}
      self.__lines[#self.__lines + 1] = text
    end
    f.NumLines = function() return 0 end
    f.Show = function(self) self.__shownTip = true end
    f.SetShown = function(self, v) self.__shownTip = v end
  end
  return f
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- The world: a Holy paladin (the quest-ghost world) with a worn chest AND the
-- owner's worn wrist. Bag / AH / quest items exercise the three existing
-- surfaces; the roll links are the owner's pair plus an upgrade, a downgrade,
-- a potion and an item the client has not cached yet.
-- ═══════════════════════════════════════════════════════════════════════════════
local WORN_LINK    = "|cnIQ3:|Hitem:9100::::::::70:1::::::|h[Worn Chest of the Parish]|h|r"
local EMERALD_LINK = "|cnIQ3:|Hitem:9101::::::::70:1::::::|h[Emerald Vambraces of the Knight]|h|r"
local BAG_LINK     = "|cnIQ3:|Hitem:9001::::::::70:1::::::|h[Parity Chest of the Trade]|h|r"
local AH_LINK      = "|cnIQ3:|Hitem:9002::::::::70:1::::::|h[Meagre Chest of Regret]|h|r"
local QUEST_LINK   = "|cnIQ3:|Hitem:9007::::::::70:1::::::|h[Quest Chest of the Vale]|h|r"
-- The owner's pair (Dec 25, 2026): Noxxion's Shackles rolled vs Emerald
-- Vambraces of the Knight worn (both plate wrist).
local ROLL_CAND    = "|cnIQ3:|Hitem:9003::::::::70:1::::::|h[Noxxion's Shackles]|h|r"
local ROLL_DOWN    = "|cnIQ3:|Hitem:9004::::::::70:1::::::|h[Bracers of the Meek]|h|r"
local ROLL_BETTER  = "|cnIQ3:|Hitem:9005::::::::70:1::::::|h[Vambraces of Radiance]|h|r"
local POTION_LINK  = "|cnIQ1:|Hitem:9200::::::::70:1::::::|h[Major Healing Potion]|h|r"
local UNCACHED_LINK = "|cnIQ3:|Hitem:9009::::::::70:1::::::|h[Shackles of the Unseen]|h|r"

local LINES = {
  [WORN_LINK] = { "Worn Chest of the Parish", "Chest", "14 Armor", "+9 Intellect", "+8 Healing", "+5 Spirit" },
  [EMERALD_LINK] = {
    "Emerald Vambraces of the Knight", "Wrist", "234 Armor", "+6 Strength", "+10 Stamina",
    "Equip: Increases damage and healing done by magical spells and effects by up to 5.",
  },
  [BAG_LINK] = { "Parity Chest of the Trade", "Chest", "16 Armor", "+12 Intellect", "+8 Healing", "+6 Spirit" },
  [AH_LINK] = { "Meagre Chest of Regret", "Chest", "10 Armor", "+5 Intellect", "+2 Healing" },
  [QUEST_LINK] = { "Quest Chest of the Vale", "Chest", "15 Armor", "+10 Intellect", "+6 Healing", "+4 Spirit" },
  [ROLL_CAND] = {
    "Noxxion's Shackles", "Wrist", "235 Armor", "+5 Strength", "+9 Stamina",
    "+10 Nature Resistance", "Requires Level 46",
  },
  [ROLL_DOWN] = { "Bracers of the Meek", "Wrist", "200 Armor", "+2 Strength", "+2 Stamina" },
  [ROLL_BETTER] = {
    "Vambraces of Radiance", "Wrist", "240 Armor", "+12 Intellect", "+10 Spirit", "+8 Healing",
  },
  [POTION_LINK] = { "Major Healing Potion", "Restores 1000 health." },
  [UNCACHED_LINK] = { "Shackles of the Unseen", "Wrist", "230 Armor", "+4 Strength" },
}

-- GetItemInfoInstant's equipLoc, by item id. 9200 (a potion) answers the
-- client's empty equipLoc string; 9009 is absent (the client has not cached
-- that item yet).
local LOCS = {
  [9100] = "INVTYPE_CHEST", [9101] = "INVTYPE_WRIST",
  [9001] = "INVTYPE_CHEST", [9002] = "INVTYPE_CHEST", [9007] = "INVTYPE_CHEST",
  [9003] = "INVTYPE_WRIST", [9004] = "INVTYPE_WRIST", [9005] = "INVTYPE_WRIST",
  [9200] = "",
}

function GetInventoryItemLink(unit, slot)
  if unit == "player" then
    if slot == 5 then return WORN_LINK end
    if slot == 9 then return EMERALD_LINK end
  end
  return nil
end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 70 end end
function UnitName(unit) if unit == "player" then return "Testpally" end end
C_Item = {
  GetItemInfoInstant = function(id)
    local loc = LOCS[id]
    if loc == nil then return nil end
    return id, "Item " .. tostring(id), nil, loc, 0, 4, 1
  end,
  GetItemInfo = function(link)
    local lines = LINES[link]
    return lines and lines[1] or nil, link, 3, 70, 1, "Armor", "Plate",
      1, nil, nil, 500
  end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_Container = {
  GetContainerNumSlots = function(bag) if bag == 0 then return 1 end return 0 end,
  GetContainerItemInfo = function(bag, slot)
    if bag == 0 and slot == 1 then return { hyperlink = BAG_LINK, itemID = 9001 } end
    return nil
  end,
}
C_TooltipInfo = {
  GetHyperlink = function(link)
    local lines = LINES[link]
    if lines == nil then return nil end
    return { lines = lines }
  end,
}

-- The roll frames (the client's own GroupLootFrame1..N shape: a frame with an
-- IconFrame child — the tooltip's owner is one of the two).
local rollFrames = {}
for i = 1, 4 do
  local f = CreateFrame("Frame", "GroupLootFrame" .. i, UIParent)
  f.IconFrame = CreateFrame("Button", "GroupLootFrame" .. i .. "IconFrame", f)
  f:Hide()
  rollFrames[i] = f
end
NUM_GROUP_LOOT_FRAMES = 4

local ROLL_LINKS = {
  [101] = ROLL_CAND,
  [102] = ROLL_DOWN,
  [103] = POTION_LINK,
  [104] = ROLL_BETTER,
  [105] = UNCACHED_LINK,
}
function GetLootRollItemLink(rollID) return ROLL_LINKS[rollID] end

-- The quest surface's reward button (a CHOICE reward; the dialog context).
local QUEST_LINK_NOW = QUEST_LINK
function GetQuestItemLink(qtype, idx)
  if qtype == "choice" and idx == 1 then return QUEST_LINK_NOW end
  return nil
end

local function loadFile(name)
  local chunk, err = loadfile(TOUCH .. name)
  check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. name .. ": " .. tostring(e))
end

for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua", "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
}) do
  loadFile(name)
end

local CA = _G.ChestAdvisor
check(type(CA) == "table", "the vendored tree loads (ChestAdvisor)")
if type(CA) ~= "table" then
  io.stderr:write("cannot continue without the vendored tree\n")
  os.exit(1)
end
local okEnable, enableErr = pcall(CA.Enable)
check(okEnable, "ChestAdvisor.Enable: " .. tostring(enableErr))
ChestAdvisorDB.gearFor = "holy"
ChestAdvisorDB.context = "raid"

local SPELL = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 }
local MID = {
  pool = 2060, regenCasting = 5.5885, crit = 6.38, bonusHealing = 36, level = 34,
  regenMeasured = true, spell = SPELL,
  stats = { Intellect = 101, Spirit = 80 },
}
CA._totals = function() local t = {} for k, v in pairs(MID) do t[k] = v end return t end

check(type(preCall) == "function",
  "the item-tooltip PRE-call was registered through TooltipDataProcessor")

CA._invalidateJudgements("loot roll spec: fresh scan")
CA.scan()
check(type(CA.__verdicts) == "table" and type(CA.__verdicts[BAG_LINK]) == "table",
  "PRECONDITION: the real scan judged the bag item (bag row present)")

-- ═══════════════════════════════════════════════════════════════════════════════
-- The tooltip the client hands the pre-call. On the ROLL tooltip the data
-- table carries NO hyperlink and NO id (FMB, which needs data.id, printed
-- nothing there) — the link comes from tip:GetItem() exactly as Zygor's
-- ItemScore reads it. Every mutating tooltip method is trapped: a hover must
-- never call any of them.
-- ═══════════════════════════════════════════════════════════════════════════════
local tipMutators = { Show = 0, Hide = 0, SetOwner = 0, SetHyperlink = 0, ClearLines = 0,
  SetText = 0, AddLine = 0 }

local function makeTip(link, owner)
  local tip = {}
  tip.GetItem = function() return nil, link end
  tip.GetOwner = function() return owner end
  tip.Show = function() tipMutators.Show = tipMutators.Show + 1 end
  tip.Hide = function() tipMutators.Hide = tipMutators.Hide + 1 end
  tip.SetOwner = function() tipMutators.SetOwner = tipMutators.SetOwner + 1 end
  tip.SetHyperlink = function() tipMutators.SetHyperlink = tipMutators.SetHyperlink + 1 end
  tip.ClearLines = function() tipMutators.ClearLines = tipMutators.ClearLines + 1 end
  tip.SetText = function() tipMutators.SetText = tipMutators.SetText + 1 end
  tip.AddLine = function() tipMutators.AddLine = tipMutators.AddLine + 1 end
  return tip
end

local function plain(text)
  if type(text) ~= "string" then return "" end
  return (text:gsub("^%|c%x%x%x%x%x%x%x%x", ""):gsub("%|r$", ""))
end

-- A roll hover: lines-only data (no hyperlink / no id), link via GetItem.
local function hoverRoll(link, owner, ownLineCount)
  ownLineCount = ownLineCount or 4
  local data = { lines = {} }
  for i = 1, ownLineCount do data.lines[i] = { leftText = "own line " .. i } end
  local before = #data.lines
  local tip = makeTip(link, owner)
  local ok, err = pcall(preCall, tip, data)
  check(ok, "the pre-call runs on the roll hover: " .. tostring(err))
  return data, #data.lines - before, ownLineCount
end

-- The existing surfaces' hover shape (data.hyperlink, as the ah spec drives).
local function hoverData(link, ownLineCount)
  ownLineCount = ownLineCount or 3
  local data = { hyperlink = link, lines = {} }
  for i = 1, ownLineCount do data.lines[i] = { leftText = "own line " .. i } end
  local before = #data.lines
  local ok, err = pcall(preCall, {}, data)
  check(ok, "the pre-call runs on the hover: " .. tostring(err))
  return data, #data.lines - before, ownLineCount
end

local function addedLines(data, ownLineCount)
  local out = {}
  for i = ownLineCount + 1, #data.lines do
    local l = data.lines[i]
    out[#out + 1] = type(l) == "table" and tostring(l.leftText) or tostring(l)
  end
  return out
end

local function sameLines(got, want)
  if #got ~= #want then return false end
  for i = 1, #want do
    if got[i] ~= want[i] then return false end
  end
  return true
end

-- The loot-roll surface's own accessors, guarded so the legs below still RUN
-- on a build that does not have them (the red-on-base proof: every roll leg
-- fails its assertion instead of aborting the spec at a missing field).
local function rollState()
  if type(CA.lootRollState) == "function" then return CA.lootRollState() end
  return { rows = 0, judged = 0, rolls = 0 }
end
local function safeRowFor(link)
  if type(CA._lootRollRowFor) == "function" then return CA._lootRollRowFor(link) end
  return nil
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 0. BAG HOVER — byte-identical to the base commit
-- ═══════════════════════════════════════════════════════════════════════════════
local EXPECTED_BAG = {
  [[|cff22c55eUpgrade — decided by Intellect vs Worn Chest of the Parish [Holy (chosen)] — Maxroll (Dec 23, 2026) ranks Crit above Intellect and Healing Power; this ladder keeps Healing Power > Crit > Intellect.|r]],
  [[|cff9d9d9d+3 Int, +2 Armor, +1 Spi |cff9d9d9d(partial read: "Chest" and "Chest" ignored)|r|r]],
}
do
  local data, added = hoverData(BAG_LINK)
  local lines = addedLines(data, 3)
  print(("0. bag hover: %d line(s)"):format(added))
  for i = 1, #lines do print(("0.   [%d] %q"):format(i, lines[i])) end
  check(added >= 1, "0. PRECONDITION: the bag hover still prints its verdict lines")
  if EXPECTED_BAG ~= nil then
    check(sameLines(lines, EXPECTED_BAG),
      "0. the bag surface's lines are byte-identical to the base commit")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 1. AH HOVER (house open) — byte-identical to the base commit
-- ═══════════════════════════════════════════════════════════════════════════════
local EXPECTED_AH = {
  [[|cff9d9d9dNot an upgrade — decided by Healing Power vs Worn Chest of the Parish [Holy (chosen)] — Maxroll (Dec 23, 2026) ranks Crit above Intellect and Healing Power; this ladder keeps Healing Power > Crit > Intellect.|r]],
  [[|cff9d9d9d-4 Int, -4 Armor, -6 Healing, -5 Spi |cff9d9d9d(partial read: "Chest" and "Chest" ignored)|r|r]],
}
do
  local ahFrame = CreateFrame("Frame", "AuctionHouseFrame")
  local ahHooks = {}
  ahFrame.HookScript = function(self, name, fn) ahHooks[name] = fn end
  CA._installAuctionHooks()
  check(CA.ahState().visible == true, "1. PRECONDITION: the house reads as open")
  local data, added = hoverData(AH_LINK)
  local lines = addedLines(data, 3)
  print(("1. AH hover: %d line(s)"):format(added))
  for i = 1, #lines do print(("1.   [%d] %q"):format(i, lines[i])) end
  check(added >= 1, "1. PRECONDITION: the AH hover still prints its verdict lines")
  if EXPECTED_AH ~= nil then
    check(sameLines(lines, EXPECTED_AH),
      "1. the AH surface's lines are byte-identical to the base commit")
  end
  ahFrame:Hide()
  if ahHooks.OnHide then ahHooks.OnHide(ahFrame) end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 2. QUEST HOVER (reward refresh) — byte-identical to the base commit
-- ═══════════════════════════════════════════════════════════════════════════════
local EXPECTED_QUEST = {
  [[|cff9d9d9dNot an upgrade — raid healing, too close to call on output |cff9d9d9d(Shift: details) |cff9d9d9d(partial read: "Chest" and "Chest" ignored)|r|r]],
}
do
  local rewardButton = CreateFrame("Button", "QuestRewardButton1")
  rewardButton.type = "choice"
  local rewardsFrame = CreateFrame("Frame", "QuestInfoRewardsFrame")
  rewardsFrame.RewardButtons = { [1] = rewardButton }
  _G.QuestInfoRewardsFrame = rewardsFrame
  CA.refreshQuestMarkers()
  check(CA.questState().walked == 1,
    "2. PRECONDITION: the quest refresh walked the reward button (walked="
      .. tostring(CA.questState().walked) .. ")")
  local data, added = hoverData(QUEST_LINK)
  local lines = addedLines(data, 3)
  print(("2. quest hover: %d line(s)"):format(added))
  for i = 1, #lines do print(("2.   [%d] %q"):format(i, lines[i])) end
  check(added >= 1, "2. PRECONDITION: the quest hover still prints its verdict lines")
  if EXPECTED_QUEST ~= nil then
    check(sameLines(lines, EXPECTED_QUEST),
      "2. the quest surface's lines are byte-identical to the base commit")
  end
  -- Close the reward panel: the quest rows die with it (the surface's own rule).
  rewardsFrame:Hide()
  CA.clearQuestMarkers()
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. NO ROLL FRAME SHOWN: the surface is silent — no row, no refusal, no judge
-- ═══════════════════════════════════════════════════════════════════════════════
check(type(CA._lootRollRowFor) == "function", "C. PRECONDITION: the loot-roll row builder is published")
do
  local before = rollState().judged
  local _, added = hoverRoll(ROLL_CAND, UIParent)
  check(added == 0, "C. with no roll frame shown the hover adds no line (got " .. added .. ")")
  check(safeRowFor(ROLL_CAND) == nil,
    "C. and no row is built for a link no shown roll frame owns")
  local _, added2 = hoverRoll(ROLL_CAND, rollFrames[1]) -- the frame exists but is HIDDEN
  check(added2 == 0, "C. a hidden roll frame does not own the tooltip (got " .. added2 .. ")")
  local after = rollState().judged
  check(after == before, "C. no judgement was spent")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. THE OWNER'S PAIR: Noxxion's Shackles rolled, Emerald Vambraces worn
-- ═══════════════════════════════════════════════════════════════════════════════
local ownerLines
do
  rollFrames[1].rollID = 101
  rollFrames[1]:Show()
  check(rollState().rolls == 1, "A. PRECONDITION: one roll frame is shown")
  -- The tooltip's owner is the roll frame's IconFrame child (the client's
  -- identity for a roll tooltip is the frame or its child).
  local data, added, own = hoverRoll(ROLL_CAND, rollFrames[1].IconFrame)
  ownerLines = addedLines(data, own)
  print(("A. owner's pair: %d line(s)"):format(added))
  for i = 1, #ownerLines do print(("A.   [%d] %q"):format(i, ownerLines[i])) end
  check(added >= 1, "A. the roll tooltip renders a verdict line for the owner's pair (got "
    .. added .. " line(s) — the owner's reported silence is this leg)")
  local first = plain(ownerLines[1])
  check(first:find("Not an upgrade", 1, true) ~= nil,
    "A. the owner's pair reads a downgrade against the worn vambraces (got "
      .. tostring(first) .. ")")
  check(first:find("Can't judge", 1, true) == nil,
    "A. and it is a real judgement, not a refusal (got " .. tostring(first) .. ")")
  check(first:sub(1, #"Not an upgrade — ") == "Not an upgrade — ",
    "A. the line leads with the verdict word and the headline separator")
  local row = safeRowFor(ROLL_CAND)
  check(type(row) == "table" and row.verdict == "NOT_UPGRADE",
    "A. the built row's verdict is NOT_UPGRADE (got "
      .. tostring(type(row) == "table" and row.verdict or row) .. ")")
  check(type(row) == "table" and row.link == ROLL_CAND,
    "A. the row is the rolled item's own")
  check(type(row) == "table" and row.__epoch == CA._judgeEpoch,
    "A. the row carries the current judge epoch stamp")
  check(rollState().rows == 1 and rollState().judged == 1,
    "A. one row stored, one judgement made (rows=" .. tostring(rollState().rows)
      .. ", judged=" .. tostring(rollState().judged) .. ")")
  -- Second hover: served from the cache, no second judgement, same lines.
  local data2, added2, own2 = hoverRoll(ROLL_CAND, rollFrames[1].IconFrame)
  check(sameLines(addedLines(data2, own2), ownerLines),
    "A. a second hover renders the same lines")
  check(rollState().judged == 1,
    "A. the second hover is served from the cache (judged="
      .. tostring(rollState().judged) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. AN UPGRADE ROLL: the green verdict line (the same vocabulary as the bags)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  rollFrames[2].rollID = 104
  rollFrames[2]:Show()
  local data, added, own = hoverRoll(ROLL_BETTER, rollFrames[2])
  local lines = addedLines(data, own)
  print(("B. upgrade roll: %d line(s)"):format(added))
  for i = 1, #lines do print(("B.   [%d] %q"):format(i, lines[i])) end
  check(added >= 1, "B. the upgrade roll renders its verdict line")
  local first = plain(lines[1])
  check(first:sub(1, #"Upgrade — ") == "Upgrade — ",
    "B. the line leads with the Upgrade word (got " .. tostring(first) .. ")")
  local row = safeRowFor(ROLL_BETTER)
  check(type(row) == "table" and row.verdict == "UPGRADE",
    "B. the built row's verdict is UPGRADE (got "
      .. tostring(type(row) == "table" and row.verdict or row) .. ")")
  check(rollState().rows == 2 and rollState().judged == 2,
    "B. two rows stored, two judgements made (rows=" .. tostring(rollState().rows)
      .. ", judged=" .. tostring(rollState().judged) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- D1. A NON-EQUIP ROLL (potion): out of scope, stays silent — the AH leg D rule
-- ═══════════════════════════════════════════════════════════════════════════════
do
  rollFrames[3].rollID = 103
  rollFrames[3]:Show()
  check(rollState().rolls == 3, "D1. PRECONDITION: three roll frames shown")
  local _, added = hoverRoll(POTION_LINK, rollFrames[3])
  check(added == 0, "D1. a potion rolled for greed earns no line (got " .. added .. ")")
  check(safeRowFor(POTION_LINK) == nil, "D1. and no row is built for it")
  check(rollState().judged == 2, "D1. no judgement was spent on it")
  check(rollState().rows == 2, "D1. and nothing was stored")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- D2. FAIL-CLOSED: a roll tooltip whose seam cannot be read still answers
-- ═══════════════════════════════════════════════════════════════════════════════
local function refusalCheck(leg, got, wantReason)
  local first = plain(got[1])
  check(got[1] ~= nil and first:sub(1, #"Can't judge — ") == "Can't judge — ",
    leg .. ": the refusal line leads with Can't judge (got " .. tostring(first) .. ")")
  check(first:find(wantReason, 1, true) ~= nil,
    leg .. ": the refusal names the cause (" .. wantReason .. ", got " .. tostring(first) .. ")")
end

-- D2a. the link cannot be read at all (tip:GetItem gives nothing) on a roll tooltip
do
  local data, added, own = hoverRoll(nil, rollFrames[1])
  local lines = addedLines(data, own)
  check(added == 1, "D2a. an unreadable link on a roll tooltip adds one refusal line (got " .. added .. ")")
  refusalCheck("D2a", lines, "loot roll item could not be read")
  check(rollState().judged == 2 and rollState().rows == 2,
    "D2a. the refusal was judged by nobody and stored nowhere")
end

-- D2b. a shown roll frame whose rollID could not be read (nil here)
do
  rollFrames[4]:Show() -- rollID never set: the client gave us nothing to read
  local data, added, own = hoverRoll(ROLL_DOWN, rollFrames[4])
  local lines = addedLines(data, own)
  check(added == 1, "D2b. an unreadable rollID adds one refusal line (got " .. added .. ")")
  refusalCheck("D2b", lines, "the loot roll could not be read")
  check(rollState().judged == 2 and rollState().rows == 2,
    "D2b. still no judgement spent and nothing stored")
end

-- D2c. the rolled item's data is not cached yet (GetItemInfoInstant answers nil)
do
  rollFrames[4].rollID = 105
  local data, added, own = hoverRoll(UNCACHED_LINK, rollFrames[4])
  local lines = addedLines(data, own)
  check(added == 1, "D2c. an uncached rolled item adds one refusal line (got " .. added .. ")")
  refusalCheck("D2c", lines, "not cached yet")
  check(rollState().judged == 2 and rollState().rows == 2,
    "D2c. the refusal is never stored (an unread is retried on the next hover)")
  -- the same hover again: still refused, still not stored
  local _, added2 = hoverRoll(UNCACHED_LINK, rollFrames[4])
  check(added2 == 1, "D2c. a re-hover re-reads and refuses again (got " .. added2 .. ")")
end

-- D2d. a SECRET rollID is screened: the frame cannot be read, the cached row
-- for its link is dropped and the tooltip refuses instead of printing stale
do
  issecretvalue = function(v) return v == rollFrames[1].rollID end
  local data, added, own = hoverRoll(ROLL_CAND, rollFrames[1])
  local lines = addedLines(data, own)
  check(added == 1, "D2d. a secret rollID refuses instead of serving a stale row (got " .. added .. ")")
  refusalCheck("D2d", lines, "the loot roll could not be read")
  check(safeRowFor(ROLL_CAND) == nil, "D2d. the cached row for the secret link is dropped")
  check(rollState().rows == 1,
    "D2d. only the readable frame's row is left in the cache (rows="
      .. tostring(rollState().rows) .. ")")
  issecretvalue = function() return false end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. EPOCH MOVE, FRAME HIDDEN, LOOT_ROLLS_COMPLETE
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local judgedBefore = rollState().judged
  CA._invalidateJudgements("loot roll spec: gear moved")
  local data, added, own = hoverRoll(ROLL_CAND, rollFrames[1].IconFrame)
  check(sameLines(addedLines(data, own), ownerLines),
    "E. after the epoch move the same pair renders the same lines")
  local row = safeRowFor(ROLL_CAND)
  check(type(row) == "table" and row.__epoch == CA._judgeEpoch,
    "E. the re-judged row carries the new epoch stamp")
  check(rollState().judged == judgedBefore + 1,
    "E. the epoch move re-judges (judged " .. tostring(judgedBefore) .. " -> "
      .. tostring(rollState().judged) .. ")")
  -- A hidden roll frame no longer owns its link: its row is not served and its
  -- tooltip is no longer a roll tooltip (silence, not a refusal).
  rollFrames[1]:Hide()
  check(safeRowFor(ROLL_CAND) == nil,
    "E. a hidden roll frame stops serving its row")
  local _, addedHidden = hoverRoll(ROLL_CAND, rollFrames[1].IconFrame)
  check(addedHidden == 0,
    "E. the retired roll's tooltip is silent, not refusing (got " .. addedHidden .. ")")
  -- A still-shown frame's row is re-judged once after the epoch move, then
  -- served from the cache (no further judgement).
  local judgedAfterMove = rollState().judged
  local kept = safeRowFor(ROLL_BETTER)
  check(type(kept) == "table" and kept.verdict == "UPGRADE"
    and kept.__epoch == CA._judgeEpoch,
    "E. a still-shown roll frame's stale row is re-judged (epoch stamp current)")
  check(rollState().judged == judgedAfterMove + 1,
    "E. the re-judgement is counted once (judged " .. tostring(judgedAfterMove) .. " -> "
      .. tostring(rollState().judged) .. ")")
  local again = safeRowFor(ROLL_BETTER)
  check(again == kept and rollState().judged == judgedAfterMove + 1,
    "E. the re-judged row is then served from the cache and costs no further judgement")
  -- LOOT_ROLLS_COMPLETE drops every row (the roll lifecycle ended).
  local scanFrame = rawget(_G, "ChestAdvisor_Frame")
  check(type(scanFrame) == "table" and type(scanFrame.GetScript) == "function",
    "E. PRECONDITION: the scan frame exists")
  if type(scanFrame) == "table" and type(scanFrame.GetScript) == "function" then
    check(scanFrame._registered and scanFrame._registered.LOOT_ROLLS_COMPLETE == true,
      "E. the scan frame registered LOOT_ROLLS_COMPLETE")
    local onEv = scanFrame:GetScript("OnEvent")
    check(type(onEv) == "function", "E. PRECONDITION: the scan frame has an OnEvent handler")
    if type(onEv) == "function" then
      onEv(scanFrame, "LOOT_ROLLS_COMPLETE")
    end
  end
  check(rollState().rows == 0,
    "E. LOOT_ROLLS_COMPLETE dropped every roll row (rows="
      .. tostring(rollState().rows) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- F. NO TOOLTIP MUTATION, NO DUPLICATED VERDICT MATH (source pins)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  check(tipMutators.Show == 0 and tipMutators.Hide == 0 and tipMutators.SetOwner == 0
    and tipMutators.SetHyperlink == 0 and tipMutators.ClearLines == 0
    and tipMutators.SetText == 0 and tipMutators.AddLine == 0,
    "F. no roll hover touched Show/Hide/SetOwner/SetHyperlink/ClearLines/SetText/AddLine"
      .. " on the tooltip (Show=" .. tipMutators.Show .. " Hide=" .. tipMutators.Hide
      .. " SetOwner=" .. tipMutators.SetOwner .. " SetHyperlink=" .. tipMutators.SetHyperlink
      .. " ClearLines=" .. tipMutators.ClearLines .. " SetText=" .. tipMutators.SetText
      .. " AddLine=" .. tipMutators.AddLine .. ")")

  local f = io.open(TOUCH .. "ChestAdvisor/ChestAdvisor.lua", "r")
  local srcText = f and f:read("*a") or ""
  if f then f:close() end
  check(srcText ~= "", "F. PRECONDITION: the vendored ChestAdvisor.lua was read")
  local blockStart = srcText:find("-- ---- The loot-roll tooltip surface", 1, true)
  local blockEnd = srcText:find("ChestAdvisor.lootRollState = function", 1, true)
  check(blockStart ~= nil and blockEnd ~= nil and blockEnd > blockStart,
    "F. the loot-roll surface block is in the shipped file")
  if blockStart and blockEnd and blockEnd > blockStart then
    local block = srcText:sub(blockStart, blockEnd)
    for _, bad in ipairs({ ":Show(", ":Hide(", ":SetOwner(", ":SetHyperlink(", ":ClearLines(",
      ".Show(", ".SetOwner(", ".SetHyperlink(", ".ClearLines(" }) do
      check(block:find(bad, 1, true) == nil,
        "F. the loot-roll block never calls " .. bad .. " on the tooltip")
    end
    check(block:find("judgeQuestReward(", 1, true) ~= nil,
      "F. the loot-roll block delegates to the one link-generic judge (judgeQuestReward)")
    check(block:find("Verdict.evaluate(", 1, true) == nil
      and block:find("Verdict.statDeltas(", 1, true) == nil
      and block:find("Verdict.deltaText(", 1, true) == nil,
      "F. and carries no verdict math of its own")
  end
  local preStart = srcText:find("local function tooltipPreCall(", 1, true)
  local preEnd = srcText:find("local function tooltipPostCall(", 1, true)
  check(preStart ~= nil and preEnd ~= nil and preEnd > preStart,
    "F. PRECONDITION: the pre-call is in the shipped file")
  if preStart and preEnd and preEnd > preStart then
    local pre = srcText:sub(preStart, preEnd)
    for _, bad in ipairs({ ":Show(", ":SetOwner(", ":SetHyperlink(", ":ClearLines(", ":Hide(" }) do
      check(pre:find(bad, 1, true) == nil,
        "F. the pre-call never calls " .. bad .. " on the client tooltip")
    end
  end
end

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: the loot-roll tooltip judges the rolled pair on the"
  .. " hover (the quest judge's own row, epoch-cached while a shown roll frame"
  .. " owns the link), refuses visibly when the seam cannot be read, and leaves"
  .. " the bag/AH/quest surfaces byte-identical"):format(checks))
