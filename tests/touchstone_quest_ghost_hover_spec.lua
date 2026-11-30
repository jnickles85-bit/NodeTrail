-- touchstone_quest_ghost_hover_spec.lua — Wonder audit A-4 (MEDIUM)
--
-- THE QUEST HOVER DATA MUST DIE WITH ITS MARKERS.
--
-- `anchorQuestMarker` writes the hover's whole world onto the reward button
-- (`button.__chestAdvisorQuestData`: link, verdict, reason, arbitration),
-- and `installQuestHover`'s OnEnter reads exactly that table. The bag
-- surface drops its twin (`__chestAdvisorBagData`) in `clearMarkers` — the
-- quest teardown, `clearQuestMarkers()`, hid the textures, detached the
-- arrows, cleared the glyph and dropped the tooltip rows, but never nil-ed
-- the data field. Reward buttons are pooled by the client across quests:
-- on the next quest, a button whose new reward earns NO mark keeps the
-- previous quest's data, and hovering it pops the explanation for the
-- PREVIOUS item — its hyperlink, its verdict — over a different reward.
--
-- This spec drives the REAL path (the K6 rule): a real scan, a real quest
-- refresh that anchors a chip on a real reward button, a real OnEnter fire
-- against the addon's own scan tip, then the NEXT quest — whose reward is
-- a downgrade and earns no mark — and the same hover again.
--
-- Run from the repo root:  lua5.1 tests/touchstone_quest_ghost_hover_spec.lua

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

-- ═══════════════════════════════════════════════════════════════════════════════
-- The world: a Holy paladin and one worn chest. Quest 1 offers the parity
-- chest (Intellect up, Spirit down, Healing equal — a TRADE_OFF the model
-- arbitrates to SIDEGRADE, so it earns a chip and a hover). Quest 2 offers
-- a strictly worse chest (a downgrade — no mark is anchored for it).
-- ═══════════════════════════════════════════════════════════════════════════════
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

-- The scan tip is created lazily by name; wrap CreateFrame so the tip the
-- hover writes to records what it was shown (hyperlink + lines). Every
-- other frame passes through untouched.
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

local WORN_LINK = "|cnIQ3:|Hitem:9100::::::::70:1::::::|h[Worn Chest of the Parish]|h|r"
local CAND_LINK = "|cnIQ3:|Hitem:9001::::::::70:1::::::|h[Parity Chest of the Trade]|h|r"
local DOWN_LINK = "|cnIQ3:|Hitem:9002::::::::70:1::::::|h[Meagre Chest of Regret]|h|r"
local LINES = {
  [WORN_LINK] = { "Worn Chest of the Parish", "Chest", "14 Armor", "+9 Intellect", "+8 Healing", "+5 Spirit" },
  [CAND_LINK] = { "Parity Chest of the Trade", "Chest", "16 Armor", "+12 Intellect", "+8 Healing" },
  [DOWN_LINK] = { "Meagre Chest of Regret", "Chest", "10 Armor", "+5 Intellect", "+2 Healing" },
}

-- WHAT THE CURRENT QUEST OFFERS at reward slot 1. The legs swap this.
local QUEST = { [1] = CAND_LINK }

function GetInventoryItemLink(unit, slot)
  if unit == "player" and slot == 5 then return WORN_LINK end
  return nil
end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 70 end end
function UnitName(unit) if unit == "player" then return "Testpally" end end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, "INVTYPE_CHEST", 0, 4, 1
  end,
  GetItemInfo = function(link)
    local lines = LINES[link]
    return lines and lines[1] or nil, link, 3, 70, 1, "Armor", "Mail",
      1, "INVTYPE_CHEST", nil, 500
  end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_Container = {
  GetContainerNumSlots = function(bag) return 0 end,
  GetContainerItemInfo = function(bag, slot) return nil end,
}
C_TooltipInfo = {
  GetHyperlink = function(link)
    local lines = LINES[link]
    if lines == nil then return nil end
    return { lines = lines }
  end,
}
-- The quest surface reads its reward link through the dialog-context API.
function GetQuestItemLink(qtype, idx)
  return QUEST[idx]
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

-- The reward button, with a working HookScript (the client pools these
-- buttons across quests; the hover is installed once and stays).
local rewardButton = CreateFrame("Button", "QuestRewardButton1")
rewardButton.type = "choice"
rewardButton.__hooks = {}
rewardButton.HookScript = function(self, name, fn) self.__hooks[name] = fn end
local rewardsFrame = CreateFrame("Frame", "QuestInfoRewardsFrame")
rewardsFrame.RewardButtons = { [1] = rewardButton }
_G["QuestInfoRewardsFrame"] = rewardsFrame

local function fireHover()
  local fn = rewardButton.__hooks and rewardButton.__hooks.OnEnter
  check(type(fn) == "function", "the quest hover is installed on the reward button")
  if type(fn) ~= "function" then return nil end
  -- The scan tip is one cached frame: reset the recorder before each fire,
  -- so what a leg reads is what THIS hover wrote, never a previous leg's.
  local tip = rawget(_G, "ChestAdvisorTip")
  if type(tip) == "table" then tip.__hyper = nil tip.__lines = {} end
  fn(rewardButton)
  return rawget(_G, "ChestAdvisorTip")
end

CA._invalidateJudgements("quest ghost spec: fresh scan")
CA.scan()

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. QUEST 1: the parity reward earns its chip, its data, and its hover
-- ═══════════════════════════════════════════════════════════════════════════════
CA.refreshQuestMarkers()
local data1 = rewardButton.__chestAdvisorQuestData
check(type(data1) == "table",
  "A. PRECONDITION: the quest refresh anchored the mark and wrote the hover data")
if type(data1) == "table" then
  check(data1.link == CAND_LINK and data1.verdict == "TRADE_OFF",
    "A. PRECONDITION: the data is the parity reward's (link "
      .. tostring(data1.link) .. ", verdict " .. tostring(data1.verdict) .. ")")
end
local tip1 = fireHover()
check(type(tip1) == "table" and tip1.__hyper == CAND_LINK,
  "A. the hover shows the parity reward's own hyperlink (got "
    .. tostring(type(tip1) == "table" and tip1.__hyper or tip1) .. ")")
check(type(tip1) == "table" and type(tip1.__lines) == "table" and #tip1.__lines >= 1,
  "A. the hover prints its explanation line")

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. QUEST 2: a downgrade reward — no mark is anchored on the reused button
-- ═══════════════════════════════════════════════════════════════════════════════
QUEST[1] = DOWN_LINK
CA.refreshQuestMarkers()
print(("B. next quest:       questData=%s"):format(tostring(rewardButton.__chestAdvisorQuestData)))
check(rewardButton.__chestAdvisorQuestData == nil,
  "A-4: the reused button's hover data is CLEARED when the new reward earns "
    .. "no mark — it cannot keep the previous quest's record")
local tip2 = fireHover()
check(type(tip2) == "table" and tip2.__hyper == nil,
  "A-4: hovering the downgrade reward shows NO hyperlink from the previous "
    .. "quest (got " .. tostring(type(tip2) == "table" and tip2.__hyper or tip2) .. ")")
check(type(tip2) == "table" and (tip2.__lines == nil or #tip2.__lines == 0),
  "A-4: hovering the downgrade reward prints NO explanation from the previous quest")

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. THE PANEL CLOSES: the teardown alone must clear the data too
-- ═══════════════════════════════════════════════════════════════════════════════
QUEST[1] = CAND_LINK
CA.refreshQuestMarkers()
check(type(rewardButton.__chestAdvisorQuestData) == "table",
  "C. PRECONDITION: a fresh refresh re-anchors and the data is back")
CA.clearQuestMarkers()
check(rewardButton.__chestAdvisorQuestData == nil,
  "A-4: clearQuestMarkers itself drops the hover data (the panel-close path)")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: the quest hover data dies with its markers — "
  .. "a reused reward button can never explain the previous quest's item")
  :format(checks))
