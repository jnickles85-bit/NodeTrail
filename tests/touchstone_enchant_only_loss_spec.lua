-- MINOR LOSSES ARE NOT A TRADE-OFF (fk/verdict-enchant-only-loss, Mightie's
-- screenshots on 0.3.14-beta and his ruling, Nov 29: "one stam loss shouldnt
-- equal gaining more stats. It shouldnt be counted as a trade off, its an
-- upgrade. Especially for a non hardcore server.").
--
-- His Tauren druid (Restoration by talents, Leveling, level 14) hovered two
-- leather pieces that read Trade-off:
--
--   Feral Shoes of the Wolf   51 Armor, +3 Agility, +3 Spirit, req 13
--     vs Handstitched Leather Boots  31 Armor, Enchanted: Stamina +1 and Armor +8
--   Inscribed Leather Gloves  47 Armor, +2 Agility, +3 Spirit
--     vs Ragged Leather Gloves       17 Armor, Enchanted: Stamina +1 and Armor +8
--
-- Root cause: Verdict.orderVerdict made ANY later ranked loss a Trade-off once
-- the top changed tier was a gain (Nov 12 Conservative Pareto), and the worn
-- enchant's +1 Stamina is folded into the worn stats. Stamina is the Resto
-- profile's last tier (7); Spirit is tier 4.
--
-- The rule now: when the highest-ranked changed tier is a gain, a loss on the
-- profile's bottom Verdict.MINOR_LOSS_BOTTOM_TIERS (1) tier(s) is minor and does
-- not block Upgrade, whether the enchant or the item carries it, as long as no
-- more points are lost there than gained on the ranked tiers above. Closer losses still make
-- a Trade-off, except one that is only the old item's enchant. A first-tier
-- loss is still a Downgrade; unvalued stats count 0; weapons are unchanged.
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
  -- Batch 4 PR 6 (B4-68 / C2-4 / D-05): Maxroll 2026-12-30 exact 5-stat list.
  check(table.concat(names, ",") == "Spirit,Healing Power,MP5,Intellect,Stamina",
    "Resto druid tiers: Spirit 1st, Stamina last (got " .. table.concat(names, ",") .. ")")
end

local function judge(cand, worn, spec)
  return V.evaluate({ canUse = true, line = cand }, { line = worn }, spec or RESTO, nil)
end

local SHOES = { "Feral Shoes of the Wolf", "Feet Leather", "51 Armor", "+3 Agility", "+3 Spirit", "Requires Level 13" }
local BOOTS = { "Handstitched Leather Boots", "Feet Leather", "31 Armor", "Enchanted: Stamina +1 and Armor +8" }
local INSCRIBED = { "Inscribed Leather Gloves", "Hands Leather", "47 Armor", "+2 Agility", "+3 Spirit" }
local RAGGED = { "Ragged Leather Gloves", "Hands Leather", "17 Armor", "Enchanted: Stamina +1 and Armor +8" }

-- Under Batch 4 PR 6 (B4-68 / Maxroll 2026-12-30), Spirit is Tier 1 dominant on
-- DRUID.resto, so SHOES/GLOVES with +3 Spirit upgrade directly on top-stat
-- dominance (no minor-loss tag). Non-dominant minor-loss & enchant-only coverage
-- runs below on MP5 (tier 3) vs Intellect (tier 4) / Stamina (tier 5).
local TOP_DOM = "decided by Spirit [Restoration (talents)]"
local MINOR = "decided by Healing Power [Restoration (talents)] — small loss on low-priority stat (Stamina)"
local ENCH = "decided by Healing Power [Restoration (talents)] — the old item is ahead only by its enchant (Intellect)"
local MP5_SHOE = { "MP5 Shoes", "Feet Leather", "51 Armor", "Equip: Increases healing done by spells and effects by up to 3." }
local SHAM_RESTO = {
  class = "SHAMAN", role = "spell", clientRole = "HEALER", weightsKey = "resto",
  profileSource = "talents", talentTree = "Restoration", level = 60,
  order = V.classRoleOrder("SHAMAN", "spell"),
}

local function upgrade(tag, cand, worn, wantReason, wantWord)
  local v, r, d = judge(cand, worn)
  wantWord = wantWord or "Spirit"
  check(v == "UPGRADE", tag .. ": Upgrade (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
  check(type(d) == "table" and d.decidedBy == wantWord and d.orderOutcome == "upgrade",
    tag .. ": decided by " .. wantWord .. " (got " .. tostring(d and d.decidedBy) .. ")")
  if wantReason then
    check(r == wantReason, tag .. ": reason (got " .. tostring(r) .. ")")
  end
  check(type(d) == "table" and d.tradeOffText == nil, tag .. ": no trade-off text")
  return v, r, d
end
local function verdictOf(cand, worn)
  return judge(cand, worn)
end
local function boots(extra)
  local t = { "Worn Boots", "Feet Leather", "31 Armor" }
  for _, l in ipairs(extra) do t[#t + 1] = l end
  return t
end

check(V.MINOR_LOSS_BOTTOM_TIERS == 1, "the minor-loss threshold is one named constant: the bottom tier")

-- ---- 1. Mightie's two pairs ------------------------------------------------
upgrade("case 1 shoes vs boots", SHOES, BOOTS, TOP_DOM, "Spirit")
upgrade("case 2 gloves", INSCRIBED, RAGGED, TOP_DOM, "Spirit")
upgrade("case 1, enchant on two lines", SHOES,
  { "Handstitched Leather Boots", "Feet Leather", "31 Armor", "Enchanted: Stamina +1", "Enchanted: Armor +8" }, TOP_DOM, "Spirit")

-- ---- 2. Now Upgrade (his ruling) --------------------------------------------
-- 2a. The ITEM carries the Stamina (no enchant).
upgrade("2a: item-carried Stamina loss", MP5_SHOE, boots({ "+1 Stamina" }), MINOR, "Healing Power")
-- 2b. Item Stamina plus enchant Stamina.
upgrade("2b: item plus enchant Stamina loss", MP5_SHOE, boots({ "+1 Stamina", "Enchanted: Stamina +1" }), MINOR, "Healing Power")
-- 2c. A near-tier loss that is ONLY the enchant (Intellect, one tier below
-- Spirit) is still forgiven by the enchant rule.
upgrade("2c: enchant-only Intellect loss", MP5_SHOE, boots({ "Enchanted: Intellect +1" }), ENCH, "Healing Power")

-- ---- 3. Guards that must stay Trade-off / Downgrade -------------------------
-- 3a. Intellect (tier 5, one below the Spirit gain) carried by the item.
local v, r, d = verdictOf(MP5_SHOE, boots({ "+1 Intellect" }))
check(v == "TRADE_OFF" and d and d.tradeOffText == "+Healing vs −Intellect",
  "3a: an item Intellect loss stays Trade-off (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
-- 3b. One minor loss plus one near loss: the near loss still blocks.
v, r = verdictOf(MP5_SHOE, boots({ "+1 Intellect", "+1 Stamina" }))
check(v == "TRADE_OFF", "3b: Intellect + Stamina losses stay Trade-off (got " .. tostring(v) .. ")")
-- 3c. Top-half loss under a gain. The original pair (Crit under a Healing
-- gain) is decided by the top-stat rollout since Nov 30, 2026 — Healing is
-- Resto's top stat, so the Crit loss is set aside and it reads Upgrade;
-- that is asserted first so the change is on record. The guard itself —
-- the minor-loss and enchant reliefs never forgive a top-half loss —
-- now runs on a gain that is NOT the top stat: Crit (tier 2) over a
-- Haste (tier 3) loss.
local prof = V.profileFor(RESTO)
v, r = V.orderVerdict({ Spirit = 4 }, { Intellect = 1 }, RESTO, nil, prof)
check(v == "UPGRADE", "3c: an Intellect loss under a Spirit gain is an Upgrade (top-stat dominance; got " .. tostring(v) .. ": " .. tostring(r) .. ")")
local shamProf = V.profileFor(SHAM_RESTO)
v, r = V.orderVerdict({ Crit = 4 }, { Haste = 1 }, SHAM_RESTO, nil, shamProf)
check(v == "TRADE_OFF", "3c: a Haste loss under a Crit gain stays Trade-off on Resto Shaman (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
-- 3d. MP5 (tier 6, second from the bottom) still blocks.
v, r = V.orderVerdict({ Healing = 3 }, { MP5 = 1 }, RESTO, nil, prof)
check(v == "TRADE_OFF", "3d: an MP5 loss under a Healing gain stays Trade-off (got " .. tostring(v) .. ")")
-- 3e. A LARGE bottom-tier loss is not minor, and the boundary is inclusive
-- (3 Spirit vs 3 Stamina is an Upgrade). One Spirit vs 20 Stamina loses far
-- more than it gains, so since Nov 29 it is a Downgrade (it was a Trade-off).
v, r = V.orderVerdict({ Healing = 1 }, { Stamina = 20 }, RESTO, nil, prof)
check(v == "NOT_UPGRADE", "3e: +1 Healing vs -20 Stamina is a lopsided Downgrade (got " .. tostring(v) .. ")")
v = verdictOf(MP5_SHOE, boots({ "+4 Stamina" }))
check(v == "TRADE_OFF", "3e: +3 MP5 vs +4 Stamina boots stays Trade-off (got " .. tostring(v) .. ")")
v = V.orderVerdict({ MP5 = 3 }, { Stamina = 3 }, RESTO, nil, prof)
check(v == "UPGRADE", "3e: +3 MP5 vs -3 Stamina is an Upgrade (got " .. tostring(v) .. ")")
-- 3f. A first-tier loss from an enchant is still a Downgrade.
v, r = verdictOf({ "Cand", "Feet Leather", "51 Armor", "+3 Spirit", "+2 Intellect" }, boots({ "Enchanted: Spirit +5" }))
check(v == "NOT_UPGRADE", "3f: a first-tier enchant loss stays a Downgrade (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
-- 3g. Losing Spirit (ranked above the gains) is a Downgrade.
v, r = verdictOf({ "Cand", "Feet Leather", "51 Armor", "+3 Intellect", "+3 Stamina" }, boots({ "+2 Spirit", "Enchanted: Stamina +1" }))
check(v == "NOT_UPGRADE", "3g: losing Spirit stays a Downgrade (got " .. tostring(v) .. ")")
-- 3h. Oct 30 rule: unvalued Agility counts 0, so Agility alone is no upgrade.
v, r = verdictOf({ "Cand", "Feet Leather", "51 Armor", "+5 Agility" }, BOOTS)
check(v ~= "UPGRADE", "3h: an unvalued Agility gain does not buy an Upgrade (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
-- 3i. The hovered item's own enchant still does not count.
v = verdictOf({ "Cand", "Feet Leather", "51 Armor", "Equip: Increases healing done by spells and effects by up to 3.", "Enchanted: Intellect +9" }, boots({ "+1 Intellect" }))
check(v == "TRADE_OFF", "3i: the candidate's own enchant still does not count (got " .. tostring(v) .. ")")
-- 3j. Ret cloak ruling is untouched.
local RET = { class = "PALADIN", role = "melee", clientRole = "DAMAGER",
  order = V.classRoleOrder("PALADIN", "melee"), level = 20 }
v = judge({ "Barkeeper's Cloak", "Back", "16 Armor", "+3 Stamina" },
  { "Lambent Scale Cloak", "Back", "19 Armor", "+4 Strength", "+2 Spirit" }, RET)
check(v == "NOT_UPGRADE", "3j: the Ret cloak is still a downgrade (got " .. tostring(v) .. ")")
-- 3k. Ret ranks Strength 7th of 9: a Hit gain over a Strength loss stays a
-- Trade-off (Strength is not the bottom tier), while Strength over Stamina
-- (Ret's bottom tier) is now an Upgrade.
local retProf = V.profileFor(RET)
v = V.orderVerdict({ Hit = 10 }, { Strength = 4 }, RET, nil, retProf)
check(v == "TRADE_OFF", "3k: Ret Hit vs Strength stays Trade-off (got " .. tostring(v) .. ")")
v = V.orderVerdict({ Strength = 4 }, { Stamina = 2 }, RET, nil, retProf)
check(v == "UPGRADE", "3k: Ret Strength vs Stamina is an Upgrade (got " .. tostring(v) .. ")")
-- 3l. Weapons are unchanged (compareWeapon asks the strict walk).
local function staff(name, extra)
  local t = { name, "Two-Hand  Staff", "20 - 30 Damage  Speed 3.00", "(8.3 damage per second)" }
  for _, l in ipairs(extra) do t[#t + 1] = l end
  return t
end
v = V.compareWeapon(staff("A", { "Equip: Increases healing done by spells and effects by up to 3." }), staff("B", { "+1 Stamina" }), true, RESTO, true, nil, nil, nil)
check(v == "TRADE_OFF", "3l: a weapon MP5 vs Stamina pair stays Trade-off (got " .. tostring(v) .. ")")

-- ---- 3m-3r. Review round 1 on #69 (cap clamp and surviving mutants) ------
-- 3m. Over-cap points are not gains in the size check (Review's repro):
-- Balance druid L60 at 16.5% spell hit (cap 17%). +2% spell hit is only 0.5%
-- (5 points) usable, which does not cover -15 Stamina.
local BAL = { class = "DRUID", role = "spell", clientRole = "DAMAGER", weightsKey = "balance",
  profileSource = "talents", talentTree = "Balance", level = 60,
  order = V.classRoleOrder("DRUID", "spell"), playerSpellHitPercent = 16.5, playerHitPercent = 16.5 }
local HIT2 = { "Cand", "Chest Leather", "40 Armor", "Equip: Improves your chance to hit with spells by 2%." }
v, r = judge(HIT2, { "Worn", "Chest Leather", "40 Armor", "+15 Stamina" }, BAL)
check(v == "TRADE_OFF", "3m: near-cap +2% hit (5 usable) vs -15 Stamina stays Trade-off (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
v = judge(HIT2, { "Worn", "Chest Leather", "40 Armor", "+5 Stamina" }, BAL)
check(v == "UPGRADE", "3m: the same hit (5 usable) covers -5 Stamina (got " .. tostring(v) .. ")")
BAL.playerSpellHitPercent, BAL.playerHitPercent = 10, 10
v = judge(HIT2, { "Worn", "Chest Leather", "40 Armor", "+15 Stamina" }, BAL)
check(v == "UPGRADE", "3m: well below cap, +2% hit (20 usable) covers -15 Stamina (got " .. tostring(v) .. ")")
-- 3n. The enchant path only takes an Upgrade from its re-walk: an item
-- Intellect loss with an enchant Stamina loss stays a Trade-off.
v, r = verdictOf(MP5_SHOE, boots({ "+1 Intellect", "Enchanted: Stamina +1" }))
check(v == "TRADE_OFF", "3n: item Intellect + enchant Stamina stays Trade-off (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
-- 3o. Every ranked gain counts toward the size check, not just the first.
v = V.orderVerdict({ Spirit = 2, Intellect = 2 }, { Stamina = 3 }, RESTO, nil, prof)
check(v == "UPGRADE", "3o: +2 Spirit +2 Intellect covers -3 Stamina (got " .. tostring(v) .. ")")
-- 3p/3q. An Expertise unit conflict (percent vs rating) is never waved off,
-- by the minor-loss path or by the enchant path. Ret, level 20, uncapped.
local RETX = { class = "PALADIN", role = "melee", clientRole = "DAMAGER",
  order = V.classRoleOrder("PALADIN", "melee"), level = 20,
  playerHitPercent = 0, playerExpertisePercent = 0 }
local XCAND = { "Cand", "Back", "10 Armor", "Equip: Improves your chance to hit by 1%.", "Equip: Increases your expertise by 1%." }
v, r = judge(XCAND, { "Worn", "Back", "10 Armor", "+10 Expertise Rating", "+1 Stamina" }, RETX)
check(v == "TRADE_OFF",
  "3p: an Expertise unit conflict blocks the minor-loss path (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
v, r = judge(XCAND, { "Worn", "Back", "10 Armor", "+10 Expertise Rating", "Enchanted: Intellect +1" }, RETX)
check(v == "TRADE_OFF",
  "3q: an Expertise unit conflict blocks the enchant path (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
-- 3r. The unit helper is the one place points are counted (parser units today).
check(V.minorLossPoints("Crit", 14) == 14 and V.minorLossPoints("Stamina", 3) == 3,
  "3r: Verdict.minorLossPoints counts parser units")

-- ---- 3s-3u. Review round 2 on #69 (a stat in two cap windows) -----------
-- Per stat, usable points never exceed the item's raw difference. With the
-- current value unreadable each window returns the full delta; it counts once.
local function rogue(extra)
  local sp = { class = "ROGUE", role = "melee", clientRole = "DAMAGER", weightsKey = "combat",
    profileSource = "talents", level = 60, order = V.classRoleOrder("ROGUE", "melee") }
  for k, x in pairs(extra) do sp[k] = x end
  return sp
end
local HIT1 = { "C", "Chest Leather", "40 Armor", "Equip: Improves your chance to hit by 1%." }
local function staWorn(n) return { "W", "Chest Leather", "40 Armor", "+" .. n .. " Stamina" } end
-- 3s. Rogue Combat, hit unreadable: +1% hit (10) does not cover -15 Stamina,
-- and covers -10 exactly.
v, r = judge(HIT1, staWorn(15), rogue({ playerHitPercent = false }))
check(v == "TRADE_OFF", "3s: rogue, hit unknown, +1% hit vs -15 Stamina stays Trade-off (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
v = judge(HIT1, staWorn(10), rogue({ playerHitPercent = false }))
check(v == "UPGRADE", "3s: rogue, hit unknown, +1% hit covers -10 Stamina (got " .. tostring(v) .. ")")
-- 3t. Prot paladin, defense unreadable: +4 Defense (listed twice) does not
-- cover -6 Intellect (its bottom tier), and covers -3.
local PROT = { class = "PALADIN", role = "melee", clientRole = "TANK", weightsKey = "prot",
  profileSource = "chosen", level = 60, order = V.classRoleOrder("PALADIN", "melee"), playerDefense = false }
local DEF4 = { "C", "Chest Plate", "400 Armor", "+4 Defense" }
v, r = judge(DEF4, { "W", "Chest Plate", "400 Armor", "+6 Intellect" }, PROT)
check(v == "TRADE_OFF", "3t: prot, defense unknown, +4 Defense vs -6 Intellect stays Trade-off (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
v = judge(DEF4, { "W", "Chest Plate", "400 Armor", "+3 Intellect" }, PROT)
check(v == "UPGRADE", "3t: prot, defense unknown, +4 Defense covers -3 Intellect (got " .. tostring(v) .. ")")
-- 3u. Known status straddling the two Hit windows still sums correctly: at
-- 7.5% hit, +1% is 0.5% in [.., 8] plus 0.5% in [8, 17] = 10 points.
v = judge(HIT1, staWorn(10), rogue({ weightsKey = "assassination", playerHitPercent = 7.5 }))
check(v == "UPGRADE", "3u: rogue straddle, 5 + 5 usable covers -10 Stamina (got " .. tostring(v) .. ")")
v = judge(HIT1, staWorn(11), rogue({ weightsKey = "assassination", playerHitPercent = 7.5 }))
check(v == "TRADE_OFF", "3u: rogue straddle, 10 usable does not cover -11 Stamina (got " .. tostring(v) .. ")")

-- ---- 4. The threshold is tunable -------------------------------------------
V.MINOR_LOSS_BOTTOM_TIERS = 0
v = verdictOf(MP5_SHOE, boots({ "+1 Stamina" }))
check(v == "TRADE_OFF", "4: 0 restores the Nov 12 rule for item losses (got " .. tostring(v) .. ")")
v = verdictOf(MP5_SHOE, BOOTS)
check(v == "UPGRADE", "4: the enchant-only rule still forgives the boots at 0 (got " .. tostring(v) .. ")")
V.MINOR_LOSS_BOTTOM_TIERS = 2
-- Bottom two tiers on the Maxroll 2026-12-30 list are Intellect then Stamina.
v = V.orderVerdict({ MP5 = 3 }, { Intellect = 1 }, RESTO, nil, prof)
check(v == "UPGRADE", "4: the bottom 2 tiers forgive Intellect under MP5 (got " .. tostring(v) .. ")")
v = V.orderVerdict({ Healing = 3 }, { MP5 = 1 }, RESTO, nil, prof)
check(v == "TRADE_OFF", "4: but not MP5 under Healing, two tiers up (got " .. tostring(v) .. ")")
V.MINOR_LOSS_BOTTOM_TIERS = 1

-- ---- 5. The line the player reads ------------------------------------------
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
