-- touchstone_tank_upgrade_veto_spec.lua — FIX 2 (audit 2026-12-15):
-- THE TANK MODEL MAY VETO AN ORDER-WALK UPGRADE (veto only, all words
-- priced, decisive).
--
-- Verdict.modelVetoUpgrade asks only models that set model.VETO_UPGRADE
-- (Tank sets it). A model that declines (moves_unpriced) gives no vote; a
-- decisive NOT_UPGRADE demotes the order-walk UPGRADE to TRADE_OFF. It can
-- never promote. The veto block runs after the TRADE_OFF arbitration block,
-- only on an order-walk UPGRADE, and never in a healing context.
--
-- Every leg drives the real Verdict.evaluate with the Tank model loaded.
-- Run from the repo root: lua5.1 tests/touchstone_tank_upgrade_veto_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end
local function fmt(v, r) return tostring(v) .. " | " .. tostring(r):sub(1, 120) end

-- ── The shipped stack ─────────────────────────────────────────────
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "auto", context = "dungeon", role = {},
  tooltip = { detail = "full" } }
local pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg
InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end
function GetInventoryItemID() return nil end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 48 end end
function UnitName(unit) if unit == "player" then return "Mightie Stank" end end
C_Item = {
  GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_SHOULDER", 0, 14, 4 end,
  GetItemInfo = function() return nil end,
  GetItemStats = function() return {} end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function() return nil end }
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
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
  "GearAPI.lua",
}) do loadFile(name) end
local CA = _G.ChestAdvisor
local V = _G.Verdict
check(type(CA) == "table" and type(V) == "table" and type(V.evaluate) == "function",
  "the stack loads")
if type(CA) == "table" and type(CA.Enable) == "function" then CA.Enable() end
local UI = CA and CA._tooltipUI

-- The Tank model, with its VETO_UPGRADE opt-in.
local tankChunk, tankErr = loadfile(root .. "/MightiePack/Modules/Models/Tank.lua")
check(tankChunk ~= nil, "loadfile Tank.lua: " .. tostring(tankErr))
if tankChunk then
  local ok, e = pcall(tankChunk, "MightiePack", pkg)
  check(ok, "load Tank.lua: " .. tostring(e))
end
local T = pkg.Models and pkg.Models.Tank
check(type(T) == "table", "the Tank model is registered on pkg.Models")
check(type(T) == "table" and T.VETO_UPGRADE == true, "Tank opts in: VETO_UPGRADE = true")
check(type(V.models) == "table" and #V.models >= 1, "Verdict.models holds the Tank model")

-- ── The owner's L48 Prot context (dungeon) ────────────────────────
local function prot48(ctx)
  return { class = "PALADIN", weightsKey = "prot", level = 48,
    context = ctx or "dungeon", role = "spell", clientRole = "TANK",
    profileSource = "talents", talentTree = "Protection",
    order = V.classRoleOrder("PALADIN", "spell") }
end
local function totals48()
  return { level = 48, hpPerStamina = 15, bonusHealing = 129, bonusDamage = 95,
    stats = { Strength = 155, Agility = 72, Stamina = 198, Intellect = 260,
      Spirit = 95, Armor = 3537 },
    tank = { hpMax = 3024, armor = 3537, defense = 233, dodge = 4.2, parry = 4.7,
      blockChance = 4.7, blockValue = 39, hpPerStamina = 15, level = 48 } }
end

-- A — pure-tank Khan's Mantle: every moved word is tank-priced.
local A_CAND = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather",
  "194 Armor", "+12 Agility" }
local A_EQ = { "Gemshale Pauldrons", "Soulbound", "Shoulder", "Plate",
  "347 Armor", "+5 Strength", "+10 Stamina" }
-- B — the real Mantle moves Spirit, which Tank does not price.
local B_CAND = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather",
  "194 Armor", "+12 Agility", "+5 Spirit" }
local B_EQ = { "Gemshale Pauldrons", "Soulbound", "Shoulder", "Plate",
  "347 Armor", "+5 Strength", "+10 Stamina", "+8 Intellect" }
-- C — the real Darktide Cape moves Intellect and healing.
local C_CAND = { "Darktide Cape", "Soulbound", "Back", "28 Armor",
  "+6 Agility", "+7 Stamina" }
local C_EQ = { "Wild Leather Cloak of the Physician", "Soulbound", "Back",
  "33 Armor", "+9 Stamina", "+5 Intellect",
  "Equip: Increases healing done by up to 8 and damage done by up to 3 for all magical spells and effects." }
-- D — a pure tank-stat upgrade the model agrees with.
local D_CAND = { "Tank Test Shoulders", "Soulbound", "Shoulder", "Plate",
  "547 Armor", "+10 Stamina" }

-- ── 1. A — the order-walk UPGRADE is VETOED to TRADE_OFF ──────────
do
  local v, r, d = V.evaluate(A_CAND, A_EQ, prot48(), nil, "Shoulder", totals48())
  check(v == "TRADE_OFF", "A. pure-tank Mantle is TRADE_OFF (got " .. fmt(v, r) .. ")")
  check(type(d) == "table" and d.upgradeVetoed == true, "A. detail.upgradeVetoed = true")
  check(type(d) == "table" and type(d.veto) == "table"
    and d.veto.state == "NOT_UPGRADE",
    "A. detail.veto.state == NOT_UPGRADE (got "
    .. tostring(type(d) == "table" and type(d.veto) == "table"
      and d.veto.state) .. ")")
  check(type(d) == "table" and d.arbitration == nil,
    "A. detail.arbitration stays nil — a table with a string state there would "
    .. "flip the renderer into the ARBITRATED branch and word the row as a "
    .. "model-decided Not an upgrade")

  -- Wording: the Trade-off line leads with the model's own reason.
  check(type(r) == "string" and r:find("^Trade%-off — the tank model prices this swap as a survivability loss") ~= nil,
    "A. reason leads with the model's verdict (got " .. tostring(r) .. ")")
  check(type(r) == "string" and r:find("health", 1, true) ~= nil
    and r:find("%-6%.0%d%%") ~= nil,
    "A. reason carries driving and margin (got " .. tostring(r) .. ")")
  check(type(d) == "table" and d.tradeOffText == r,
    "A. detail.tradeOffText is the same Trade-off line")
  -- The arbitration detail must not read as a DECLINE to the tooltip clause.
  check(type(UI) == "table" and type(UI.declineClause) == "function"
    and UI.declineClause({ arbitration = d.veto }) == "",
    "A. declineClause does not fire on the veto's arbitration detail")

  -- The composed tooltip headline and the rendered line carry it.
  local row = {
    verdict = v, reason = r,
    profile = d.profile, decidedBy = d.decidedBy,
    decidedByLabel = d.decidedByLabel, orderOutcome = d.orderOutcome,
    tradeOffText = d.tradeOffText, caveat = d.caveat,
    wornLink = "|Hitem:0|h[Gemshale Pauldrons]|h",
    lines = A_CAND, chestWornLines = A_EQ,
  }
  local w = type(UI) == "table" and type(UI.weighted) == "function"
    and UI.weighted(row) or nil
  check(type(w) == "table" and type(w.word) == "string"
    and w.word:find("tank model prices this swap", 1, true) ~= nil,
    "A. TOOLTIP_UI.weighted leads the word with the model's reason (got "
    .. tostring(w and w.word) .. ")")
  local lines = type(CA) == "table" and type(CA.tooltipLines) == "function"
    and CA.tooltipLines(row) or nil
  check(type(lines) == "table" and type(lines[1]) == "table"
    and type(lines[1].text) == "string"
    and lines[1].text:find("tank model prices this swap", 1, true) ~= nil,
    "A. the rendered tooltip line carries the model's reason (got "
    .. tostring(lines and lines[1] and lines[1].text) .. ")")
end

-- ── 2. B and C — unpriced words: the model declines, no vote ──────
do
  local vB, rB = V.evaluate(B_CAND, B_EQ, prot48(), nil, "Shoulder", totals48())
  check(vB == "UPGRADE", "B. real Mantle (Spirit unpriced) stays UPGRADE (got " .. fmt(vB, rB) .. ")")
  local vC, rC = V.evaluate(C_CAND, C_EQ, prot48(), nil, "Back", totals48())
  check(vC == "UPGRADE", "C. real Darktide Cape (Intellect unpriced) stays UPGRADE (got " .. fmt(vC, rC) .. ")")
end

-- ── 3. D — the model agrees: no veto, never promotes ──────────────
do
  local vD, rD, dD = V.evaluate(D_CAND, A_EQ, prot48(), nil, "Shoulder", totals48())
  check(vD == "UPGRADE", "D. pure tank upgrade stays UPGRADE (got " .. fmt(vD, rD) .. ")")
  check(type(dD) == "table" and dD.upgradeVetoed ~= true,
    "D. detail.upgradeVetoed is not set")
  -- modelVetoUpgrade itself: an UPGRADE answer returns nothing (never promotes)
  local candStats = { Armor = 547, Stamina = 10 }
  local eqStats = { Armor = 347, Strength = 5, Stamina = 10 }
  local mv = V.modelVetoUpgrade(candStats, eqStats, prot48(), totals48())
  check(mv == nil, "D. modelVetoUpgrade returns nil when the model says UPGRADE (got "
    .. tostring(mv) .. ")")
end

-- ── 4. Tank SIDEGRADE (inside its error band): no veto ────────────
do
  -- +2 Armor on the same piece: the order walk upgrades it, the model's
  -- margin sits inside its band (SIDEGRADE) and must not be asked to veto.
  local E_CAND = { "Tank Test Shoulders", "Soulbound", "Shoulder", "Plate",
    "349 Armor", "+5 Strength", "+10 Stamina" }
  local vE, rE, dE = V.evaluate(E_CAND, A_EQ, prot48(), nil, "Shoulder", totals48())
  check(vE == "UPGRADE", "E. +2 Armor order-walk UPGRADE stays UPGRADE (got " .. fmt(vE, rE) .. ")")
  check(type(dE) == "table" and dE.upgradeVetoed ~= true,
    "E. detail.upgradeVetoed is not set on a sidegrade")
  -- and the model's own state for that pair is not NOT_UPGRADE
  local ok, res = pcall(T.judge, { Armor = 349, Strength = 5, Stamina = 10 },
    { Armor = 347, Strength = 5, Stamina = 10 }, prot48(), totals48())
  check(ok and type(res) == "table" and res.state ~= "NOT_UPGRADE",
    "E. Tank.judge is not NOT_UPGRADE for the +2 Armor pair (got "
    .. tostring(ok and type(res) == "table" and res.state) .. ")")
end

-- ── 5. Healing context: no veto (a fake veto model is never called) ─
do
  local called = false
  local fake = {
    ENABLED = true, VETO_UPGRADE = true,
    applies = function() return true end,
    judge = function() called = true
      return { state = "NOT_UPGRADE", reason = "fake veto", margin = -0.5, band = 0.01 } end,
  }
  table.insert(V.models, fake)
  local HOLY = { class = "PALADIN", weightsKey = "holy", level = 48,
    context = "dungeon", role = "spell", clientRole = "HEALER",
    profileSource = "talents", talentTree = "Holy" }
  local hCand = { "Test Healer Shoulders", "Soulbound", "Shoulder", "Cloth",
    "60 Armor", "+12 Intellect" }
  local hEq = { "Gemshale Pauldrons", "Soulbound", "Shoulder", "Plate",
    "347 Armor", "+5 Strength", "+10 Stamina" }
  local vh, rh = V.evaluate(hCand, hEq, HOLY, nil, "Shoulder", totals48())
  table.remove(V.models)
  check(type(vh) == "string", "H. the healing-context leg returns a verdict (got " .. tostring(vh) .. ")")
  check(called == false, "H. a healing context never calls modelVetoUpgrade's model")
end

-- ── 6. A model without VETO_UPGRADE is never asked ────────────────
do
  local called = false
  local fake = {
    ENABLED = true,
    applies = function() return true end,
    judge = function() called = true
      return { state = "NOT_UPGRADE", reason = "fake veto", margin = -0.5, band = 0.01 } end,
  }
  local saved = T.ENABLED
  T.ENABLED = false
  table.insert(V.models, fake)
  local v, r = V.evaluate(A_CAND, A_EQ, prot48(), nil, "Shoulder", totals48())
  table.remove(V.models)
  T.ENABLED = saved
  check(v == "UPGRADE", "F. with no VETO_UPGRADE model, the pair stays UPGRADE (got " .. fmt(v, r) .. ")")
  check(called == false, "F. a model without VETO_UPGRADE is never called")
end

-- ── 7. Never promotes: modelVetoUpgrade only demotes ──────────────
do
  -- A model that answers UPGRADE returns nothing from the veto helper.
  local savedModels = V.models
  V.models = { { ENABLED = true, VETO_UPGRADE = true,
    applies = function() return true end,
    judge = function() return { state = "UPGRADE", reason = "model says upgrade" } end } }
  local got = V.modelVetoUpgrade({ Armor = 10 }, { Armor = 0 }, prot48(), totals48())
  V.models = savedModels
  check(got == nil, "G. modelVetoUpgrade never returns a promotion (got " .. tostring(got) .. ")")
end

print(("touchstone_tank_upgrade_veto_spec: %d checks, %d failed"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
