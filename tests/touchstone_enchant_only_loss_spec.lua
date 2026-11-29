-- A LOSS THAT IS ONLY THE OLD ITEM'S ENCHANT is not a trade-off
-- (fk/verdict-enchant-only-loss, Mightie's screenshots on 0.3.14-beta, Nov 29).
--
-- His Tauren druid (Restoration by talents, Leveling, level 14) hovered two
-- leather pieces that read Trade-off:
--
--   Feral Shoes of the Wolf   51 Armor, +3 Agility, +3 Spirit, req 13
--     vs Handstitched Leather Boots  31 Armor, Enchanted: Stamina +1 and Armor +8
--   Inscribed Leather Gloves  47 Armor, +2 Agility, +3 Spirit
--     vs Ragged Leather Gloves       17 Armor, Enchanted: Stamina +1 and Armor +8
--
-- Both read "decided by Spirit [Restoration (talents)] — Trade-off: +Spirit vs
-- −Stamina". The root cause is Verdict.orderVerdict: once the top changed tier
-- is a gain, ANY later ranked loss makes a Trade-off, and parseSide folds the
-- worn item's enchant into its stats, so the old boots' +1 Stamina enchant was a
-- "ranked loss" (Stamina is the Resto profile's last tier). The items
-- themselves: the candidate is equal or better on every ranked stat.
--
-- The rule: when every ranked loss disappears once the worn item's enchant bonus
-- is taken off, the pair is an Upgrade (an enchant can be re-applied), and the
-- reason says so. A first-tier loss is still a Downgrade, a loss the ITEM
-- carries is still a Trade-off, and Conservative Pareto (Nov 12) holds item for
-- item. The order, the tiers and "unvalued stats count as 0" are untouched.
--
-- Run from the repo root:  lua5.1 tests/touchstone_enchant_only_loss_spec.lua

local here = (arg and arg[0] or "tests/touchstone_enchant_only_loss_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
check(type(V) == "table", "Verdict.lua loads")

-- The druid as buildSpec resolves it: Restoration by talents, healer, level 14.
local RESTO = {
  class = "DRUID", role = "spell", clientRole = "HEALER", weightsKey = "resto",
  profileSource = "talents", talentTree = "Restoration", level = 14,
  order = V.classRoleOrder("DRUID", "spell"),
}
local prof = V.profileFor(RESTO)
check(type(prof) == "table" and prof.name == "Restoration" and prof.kind == "order",
  "the Resto druid profile is the Wowhead order-only list")
if type(prof) == "table" and type(prof.tiers) == "table" then
  local names = {}
  for _, tier in ipairs(prof.tiers) do names[#names + 1] = tier.name end
  check(table.concat(names, ",") == "Healing Power,Crit,Haste,Spirit,Intellect,MP5,Stamina",
    "Resto druid tiers: Spirit 4th, Stamina last (got " .. table.concat(names, ",") .. ")")
end

local function judge(cand, worn, spec)
  return V.evaluate({ canUse = true, line = cand }, { line = worn }, spec or RESTO, nil)
end

local SHOES = { "Feral Shoes of the Wolf", "Feet Leather", "51 Armor", "+3 Agility", "+3 Spirit", "Requires Level 13" }
local BOOTS = { "Handstitched Leather Boots", "Feet Leather", "31 Armor", "Enchanted: Stamina +1 and Armor +8" }
local INSCRIBED = { "Inscribed Leather Gloves", "Hands Leather", "47 Armor", "+2 Agility", "+3 Spirit" }
local RAGGED = { "Ragged Leather Gloves", "Hands Leather", "17 Armor", "Enchanted: Stamina +1 and Armor +8" }

local function upgradeBySpirit(tag, cand, worn)
  local v, r, d = judge(cand, worn)
  check(v == "UPGRADE", tag .. ": Upgrade (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
  check(type(d) == "table" and d.decidedBy == "Spirit" and d.orderOutcome == "upgrade",
    tag .. ": decided by Spirit (got " .. tostring(d and d.decidedBy) .. ")")
  check(r == "decided by Spirit [Restoration (talents)] — the old item is ahead only by its enchant (Stamina)",
    tag .. ": the reason names the enchant (got " .. tostring(r) .. ")")
  check(type(d) == "table" and d.tradeOffText == nil, tag .. ": no trade-off text")
  return v, r, d
end

-- ---- 1. Mightie's two pairs ------------------------------------------------
upgradeBySpirit("case 1 shoes vs boots", SHOES, BOOTS)
upgradeBySpirit("case 2 gloves", INSCRIBED, RAGGED)
-- The same enchant printed as two lines folds the same way.
upgradeBySpirit("case 1, enchant on two lines", SHOES,
  { "Handstitched Leather Boots", "Feet Leather", "31 Armor", "Enchanted: Stamina +1", "Enchanted: Armor +8" })

-- ---- 2. Guards that must NOT become Upgrade --------------------------------
local function verdictOf(cand, worn)
  local v, r, d = judge(cand, worn)
  return v, r, d
end

-- 2a. The ITEM carries the Stamina (no enchant): still a Trade-off.
local v, r, d = verdictOf(SHOES, { "Plain Boots", "Feet Leather", "31 Armor", "+1 Stamina" })
check(v == "TRADE_OFF" and d and d.tradeOffText == "Trade-off: +Spirit vs −Stamina",
  "2a: a Stamina loss the item carries stays Trade-off (got " .. tostring(v) .. ": " .. tostring(r) .. ")")

-- 2b. Item Stamina plus enchant Stamina: the item alone still loses -> Trade-off.
v, r = verdictOf(SHOES, { "Plain Boots", "Feet Leather", "31 Armor", "+1 Stamina", "Enchanted: Stamina +1" })
check(v == "TRADE_OFF", "2b: an enchant that explains only part of the loss stays Trade-off (got " .. tostring(v) .. ")")

-- 2c. The enchant explains Stamina, but the item also loses Intellect -> Trade-off.
v, r, d = verdictOf(SHOES, { "Plain Boots", "Feet Leather", "31 Armor", "+1 Intellect", "Enchanted: Stamina +1" })
check(v == "TRADE_OFF", "2c: a ranked loss on the item itself stays Trade-off (got " .. tostring(v) .. ": " .. tostring(r) .. ")")

-- 2d. Losing a higher-ranked stat than the gain (top-tier loss), even from an
-- enchant, is never rescued: Spirit 3 vs the worn 5 is a first-tier loss.
v, r = verdictOf({ "Cand", "Feet Leather", "51 Armor", "+3 Spirit", "+2 Intellect" },
  { "Worn", "Feet Leather", "31 Armor", "Enchanted: Spirit +5" })
check(v == "NOT_UPGRADE", "2d: a first-tier loss from an enchant stays a Downgrade (got " .. tostring(v) .. ": " .. tostring(r) .. ")")

-- 2e. Top-tier loss on the item with a lower gain: Downgrade, unchanged.
v, r = verdictOf({ "Cand", "Feet Leather", "51 Armor", "+3 Intellect", "+3 Stamina" },
  { "Worn", "Feet Leather", "31 Armor", "+2 Spirit", "Enchanted: Stamina +1" })
check(v == "NOT_UPGRADE", "2e: losing Spirit (ranked above the gains) stays a Downgrade (got " .. tostring(v) .. ")")

-- 2f. Oct 30 rule: an unvalued stat (Agility for Resto) counts as 0. Agility
-- alone over an enchanted Stamina item is not an upgrade.
v, r = verdictOf({ "Cand", "Feet Leather", "51 Armor", "+5 Agility" }, BOOTS)
check(v ~= "UPGRADE", "2f: an unvalued Agility gain does not buy an Upgrade (got " .. tostring(v) .. ": " .. tostring(r) .. ")")

-- 2g. A candidate-side enchant is still not counted (AC-C, unchanged).
v = verdictOf({ "Cand", "Feet Leather", "51 Armor", "+3 Spirit", "Enchanted: Stamina +9" },
  { "Worn", "Feet Leather", "31 Armor", "+1 Stamina" })
check(v == "TRADE_OFF", "2g: the candidate's own enchant still does not count (got " .. tostring(v) .. ")")

-- 2h. Ret cloak ruling (a non-enchant order pair) is untouched.
local RET = { class = "PALADIN", role = "melee", clientRole = "DAMAGER",
  order = V.classRoleOrder("PALADIN", "melee"), level = 20 }
v = judge({ "Barkeeper's Cloak", "Back", "16 Armor", "+3 Stamina" },
  { "Lambent Scale Cloak", "Back", "19 Armor", "+4 Strength", "+2 Spirit" }, RET)
check(v == "NOT_UPGRADE", "2h: the Ret cloak is still a downgrade (got " .. tostring(v) .. ")")

-- ---- 3. The line the player reads ------------------------------------------
local chat, frames = {}, {}
local function makeTexture()
  local t = {}
  for _, m in ipairs({ "SetPoint", "SetAllPoints", "SetTexture", "SetColorTexture",
    "SetTexCoord", "SetSize", "Hide", "Show", "SetBlendMode", "SetDesaturated" }) do
    t[m] = function() end
  end
  return t
end

local function makeFontString()
  local fs = { text = "" }
  fs.SetPoint = function() end
  fs.SetAllPoints = function() end
  fs.SetText = function(_, v) fs.text = v end
  fs.GetText = function() return fs.text end
  fs.SetTextColor = function() end
  fs.Hide = function() end
  fs.Show = function() end
  return fs
end

local function makeFrame(kind, name)
  local f = { kind = kind, name = name, events = {}, scripts = {} }
  f.RegisterEvent = function(_, e) f.events[e] = true end
  f.UnregisterEvent = function(_, e) f.events[e] = nil end
  f.IsEventRegistered = function(_, e) return f.events[e] == true end
  f.SetScript = function(_, k, fn) f.scripts[k] = fn end
  f.GetScript = function(_, k) return f.scripts[k] end
  f.HookScript = function() end
  f.CreateTexture = function() return makeTexture() end
  f.CreateFontString = function() return makeFontString() end
  frames[#frames + 1] = f
  if name then _G[name] = f end
  setmetatable(f, { __index = function() return function() end end })
  return f
end

chat, frames = {}, {}
SlashCmdList = setmetatable({}, { __newindex = function(t, k, v) rawset(t, k, v) end })
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chat[#chat + 1] = m end }
CreateFrame = makeFrame
UIParent = makeFrame("Frame", "UIParent")
MightiePackTouchstoneSkip = nil
StatForge, StatForgeDB, ChestAdvisor, ChestAdvisorDB = nil, nil, nil, nil
MightiePackDB = nil
C_AddOns = { DoesAddOnExist = function() return false end }
GetAddOnInfo, IsAddOnLoaded = nil, nil
_G.ChestAdvisor_Frame = nil
hooksecurefunc = function() end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }

local function loaded(path, ...)
  local chunk, err = loadfile(path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return false end
  local ok, runErr = pcall(chunk, ...)
  check(ok, "load " .. path .. ": " .. tostring(runErr))
  return ok
end

local VENDORED = {
  "Constants.lua", "UI.lua", "OptionsTab.lua", "UpgradesTab.lua", "LogTab.lua",
  "Diagnostics.lua", "Probe.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/ChestAdvisor.lua", "Integration.lua", "Core.lua",
}

local pkg = { Print = function(_, msg) chat[#chat + 1] = tostring(msg) end }
loaded(TOUCH .. "Bootstrap.lua", "MightiePack", pkg)
for _, name in ipairs(VENDORED) do
  loaded(TOUCH .. name, "MightiePack", pkg)
end
check(type(ChestAdvisor) == "table", "the vendored ChestAdvisor loaded")

ChestAdvisorDB = { role = {} }
pcall(ChestAdvisor.Enable, ChestAdvisor)
check(type(ChestAdvisor.tooltipLines) == "function", "ChestAdvisor.tooltipLines exists")

local function plain(text)
  return (tostring(text or ""):gsub("^%|c%x%x%x%x%x%x%x%x", ""):gsub("%|r$", ""))
end
local function link(id, name)
  return "|cff1eff00|Hitem:" .. id .. ":0:0:0:0:0:0:0|h[" .. name .. "]|h|r"
end
local function head(cand, worn, wornName, slotWord)
  local verdict, reason, wd = judge(cand, worn)
  local row = {
    id = 1, bag = 0, slot = 1, verdict = verdict, reason = reason,
    role = RESTO.role, class = RESTO.class, lines = cand, chestWornLines = worn,
    wornLink = link(1, wornName), invSlot = 8, slotWord = slotWord,
  }
  if type(wd) == "table" then
    row.profile, row.decidedBy = wd.profile, wd.decidedBy
    row.orderOutcome, row.tradeOffText = wd.orderOutcome, wd.tradeOffText
  end
  local lines = ChestAdvisor.tooltipLines(row)
  return plain(lines and lines[1] and lines[1].text)
end
local h1 = head(SHOES, BOOTS, "Handstitched Leather Boots", "feet")
print("case 1 renders: " .. h1)
check(h1 == "Upgrade — decided by Spirit vs Handstitched Leather Boots [Restoration (talents)]",
  "3: case 1 reads Upgrade (got " .. h1 .. ")")
local h2 = head(INSCRIBED, RAGGED, "Ragged Leather Gloves", "hands")
print("case 2 renders: " .. h2)
check(h2 == "Upgrade — decided by Spirit vs Ragged Leather Gloves [Restoration (talents)]",
  "3: case 2 reads Upgrade (got " .. h2 .. ")")

print(failed == 0 and "touchstone_enchant_only_loss_spec: ok" or ("touchstone_enchant_only_loss_spec: " .. failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
