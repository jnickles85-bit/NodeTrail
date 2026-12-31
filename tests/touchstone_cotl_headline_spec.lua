-- touchstone_cotl_headline_spec.lua — THE TOOLTIP HEADLINE CARRIES
-- THE CHAMPION-OF-THE-LIGHT LABEL (v0.3.65-beta; Jeremy's ruling,
-- Dec 5, 2026).
--
-- THE GAP THIS CLOSES. v0.3.61 put "(ranked for Champion of the
-- Light)" into the stored REASON string (Verdict.orderReason), and
-- touchstone_cotl_naming_spec asserted exactly that string — the one
-- the Log prints. The Dec 5 trace then showed the live tooltip
-- HEADLINE is a different composition: TOOLTIP_UI.weighted builds it
-- from tradeOffText + the BARE row.decidedBy + worn name + profile,
-- and never reads the reason — so the parenthetical reached the Log
-- and nowhere the player's eye lands first. Jeremy ruled (Dec 5,
-- 23:01): put it in the tooltip headline too; the Upgrades row and
-- the pair-fold line stay bare; decidedBy stays bare everywhere.
--
-- THE SHAPE. Verdict's order detail now carries decidedByLabel —
-- the display name from the ONE derivation (decidedByDisplayName)
-- orderReason also uses, non-nil only where that derivation
-- annotates — and the scan/quest rows carry it beside the bare word.
-- TOOLTIP_UI.weighted, the headline's one composition site, renders
-- (label or the bare word). Nothing else reads the label.
--
-- WHAT THIS PINS — the lesson of the .61 spec, applied: every
-- assertion below runs against the COMPOSED headline (the shipped
-- ChestAdvisor's own TOOLTIP_UI.weighted output, and the rendered
-- tooltipLines line built from it), never against Verdict's reason
-- return:
--   1. THE JAILER PAIR (Jailer's Discarded Chain vs Lilac Sash,
--      Ret, Jeremy's L40 pools) through evaluate, BOTH contexts:
--      detail.decidedBy is the bare "Intellect", detail.decidedByLabel
--      is the annotated name, and the composed headline contains
--      "decided by Intellect (ranked for Champion of the Light) vs
--      Lilac Sash [Retribution (talents)]".
--   2. Negative controls: a Ret pair decided by another stat
--      composes bare; an Intellect decider on a non-CoTL list
--      (Holy) composes bare — the label is nil on both details.
--   3. The surfaces Jeremy left bare stay bare FOR THE JAILER ROW:
--      TOOLTIP_UI.rowText (the Upgrades headline) carries no
--      parenthetical, and the pair-fold alt line rendered by
--      tooltipLines names its decider bare — in the same render
--      whose winning headline IS annotated.
--
-- Run from the repo root:  lua5.1 tests/touchstone_cotl_headline_spec.lua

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

-- ── The shipped stack, loaded the scoped-gate spec's way ───────────
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "auto", context = "dungeon", role = {},
  tooltip = { detail = "full" } }
local pkg = { PackVersion = function() return "0.5.0" end }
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
function UnitLevel(unit) if unit == "player" then return 40 end end
function UnitName(unit) if unit == "player" then return "Fixturechar" end end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, "INVTYPE_WAIST", 0, 14, 4
  end,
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
check(type(CA) == "table" and type(CA._tooltipUI) == "table"
  and type(CA._tooltipUI.weighted) == "function",
  "the stack loads and the headline composition is reachable")
-- The module fold installs the file's later surfaces (the quest
-- surface, the tooltip renderer publication) from Enable() — the
-- same call the pack makes when the module is enabled in game.
if type(CA) == "table" and type(CA.Enable) == "function" then CA.Enable() end
check(type(CA) == "table" and type(CA.tooltipLines) == "function",
  "after Enable(), the rendered-line surface (tooltipLines) is published")
check(type(V) == "table" and type(V.evaluate) == "function",
  "the stack's Verdict is reachable")
if not (type(CA) == "table" and type(V) == "table") then
  io.stderr:write("cannot continue without the shipped stack\n")
  os.exit(1)
end
local UI = CA._tooltipUI

local LABEL = "Intellect (ranked for Champion of the Light)"
local HEAD_WANT = "decided by " .. LABEL
  .. " vs Lilac Sash [Retribution (talents)]"

-- The Jailer pair, the naming spec's §1b live shape.
local CAND_LINES = { "Jailer's Discarded Chain", "Waist  Mail", "136 Armor",
  "+7 Stamina", "Equip: Increases attack power by 12." }
local WORN_LINES = { "Lilac Sash", "Waist  Cloth", "43 Armor",
  "+9 Intellect", "+3 Spirit" }
local TOTALS40 = { stats = { Strength = 83, Agility = 53, Stamina = 169,
  Intellect = 136, Spirit = 128, Armor = 765 }, bonusHealing = 62,
  bonusDamage = 55, level = 40 }
local API = { candidate = { words = { AttackPower = 12 } } }
local POOL40 = { Strength = 83, Agility = 53, Stamina = 169,
  Intellect = 136, Spirit = 128, Armor = 765, Healing = 62,
  SpellDamage = 55 }

-- A scan-shaped row from a comparator detail: the fields the bag
-- walk carries flat (ChestAdvisor's row literal), nothing more.
local function rowOf(v, r, d, wornName)
  return {
    verdict = v, reason = r,
    profile = d and d.profile or nil,
    decidedBy = d and d.decidedBy or nil,
    decidedByLabel = d and d.decidedByLabel or nil,
    orderOutcome = d and d.orderOutcome or nil,
    tradeOffText = d and d.tradeOffText or nil,
    caveat = d and d.caveat or nil,
    wornLink = "|Hitem:0|h[" .. wornName .. "]|h",
    lines = CAND_LINES, chestWornLines = WORN_LINES,
  }
end

-- Maxroll Dec 2026 Ret leveling omits Attack Power and Stamina, so drive the
-- Jailer headline invariant on raid and dungeon (where both are ranked).
for _, cx in ipairs({ "raid", "dungeon" }) do
  local spec = { class = "PALADIN", weightsKey = "ret", level = 40,
    context = cx, profileSource = "talents" }
  local v, r, d = V.evaluate({ canUse = true, line = CAND_LINES },
    { line = WORN_LINES }, spec, API, nil, TOTALS40)
  check(v == "TRADE_OFF",
    "Jailer (" .. cx .. ") is the pinned Trade-off (got " .. tostring(v) .. ")")
  check(type(d) == "table" and d.decidedBy == "Intellect",
    "Jailer (" .. cx .. ") detail.decidedBy keeps the bare word")
  check(type(d) == "table" and d.decidedByLabel == LABEL,
    "Jailer (" .. cx .. ") detail carries the display label (got "
    .. tostring(d and d.decidedByLabel) .. ")")
  local row = rowOf(v, r, d, "Lilac Sash")
  local w = UI.weighted(row)
  local RET_CAVEAT = " — Spell Penetration is named, not measured: it is not ranked for Retribution and no price is invented for it."
  local wantHead = "+Attack Power, +Stamina vs \226\136\146Intellect — " .. HEAD_WANT .. RET_CAVEAT
  check(type(w) == "table" and w.head == wantHead,
    "Jailer (" .. cx .. ") COMPOSED headline is annotated (got: "
    .. tostring(w and w.head) .. ")")
  local composed = w and (w.word .. " — " .. w.head) or ""
  check(composed:find(HEAD_WANT, 1, true) ~= nil,
    "Jailer (" .. cx .. ") headline line contains the acceptance string")
  local lines = CA.tooltipLines(row)
  check(type(lines) == "table" and type(lines[1]) == "table"
    and lines[1].text:find(HEAD_WANT, 1, true) ~= nil,
    "Jailer (" .. cx .. ") RENDERED tooltip line carries the label (got: "
    .. tostring(lines and lines[1] and lines[1].text) .. ")")
end

-- ── 2. Negative controls ──────────────────────────────────────────
do
  -- A Ret pair decided by another stat: no label, bare headline.
  -- (Crit: a singleton tier on the Ret lists — Strength sits in a
  -- shared tier there and its decider names the whole set.)
  -- Use dungeon context (Maxroll Ret leveling omits Crit).
  local specR = { class = "PALADIN", weightsKey = "ret", level = 40,
    context = "dungeon", profileSource = "talents" }
  local vr, rr, dr = V.orderVerdict({ Crit = 20 }, { Crit = 10 },
    specR, nil, V.profileFor(specR), nil, POOL40)
  check(vr == "UPGRADE" and type(dr) == "table"
    and dr.decidedBy == "Crit" and dr.decidedByLabel == nil,
    "Ret Crit decider carries no label")
  local wR = UI.weighted(rowOf(vr, rr, dr, "Lilac Sash"))
  local RET_CAVEAT = " — Spell Penetration is named, not measured: it is not ranked for Retribution and no price is invented for it."
  check(type(wR) == "table"
    and wR.head == "decided by Crit vs Lilac Sash [Retribution (talents)]" .. RET_CAVEAT,
    "Ret Crit headline composes bare (got: "
    .. tostring(wR and wR.head) .. ")")

  -- An Intellect decider on a non-CoTL list (Holy): no label.
  local specH = { class = "PALADIN", weightsKey = "holy", level = 40,
    context = "leveling", profileSource = "talents" }
  local vh, rh, dh = V.orderVerdict({ Intellect = 30 }, { Intellect = 20 },
    specH, nil, V.profileFor(specH), nil, POOL40)
  check(type(dh) == "table" and dh.decidedBy == "Intellect"
    and dh.decidedByLabel == nil,
    "Holy Intellect decider carries no label (got decidedBy="
    .. tostring(dh and dh.decidedBy) .. ", label="
    .. tostring(dh and dh.decidedByLabel) .. ")")
  local wH = UI.weighted(rowOf(vh, rh, dh, "Lilac Sash"))
  check(type(wH) == "table" and wH.head ~= nil
    and wH.head:find("decided by Intellect vs Lilac Sash", 1, true) ~= nil
    and wH.head:find("ranked for", 1, true) == nil,
    "Holy Intellect headline composes bare (got: "
    .. tostring(wH and wH.head) .. ")")
end

-- ── 3. The bare surfaces, on the Jailer row itself ────────────────
do
  local spec = { class = "PALADIN", weightsKey = "ret", level = 40,
    context = "leveling", profileSource = "talents" }
  local v, r, d = V.evaluate({ canUse = true, line = CAND_LINES },
    { line = WORN_LINES }, spec, API, nil, TOTALS40)
  local row = rowOf(v, r, d, "Lilac Sash")
  -- The judgement record exactly as the scan copies it (its field
  -- list carries no label — the Upgrades row composes from it).
  row.judgement = {
    decidedBy = d.decidedBy, orderOutcome = d.orderOutcome,
    speedNote = d.speedNote, healerHint = d.healerHint,
    caveat = d.caveat, tradeOffText = d.tradeOffText,
    poolFenced = d.poolFenced, gainFenced = d.gainFenced,
    levelingVetoed = d.levelingVetoed, mirrorFenced = d.mirrorFenced,
    mirrorUpgraded = d.mirrorUpgraded, reverseTiered = d.reverseTiered,
    weaponRelief = d.weaponRelief, weaponReliefHeld = d.weaponReliefHeld,
    poolFloor = d.poolFloor, sized = d.sized,
  }
  local headU, detU = UI.rowText(row)
  local rowTextAll = table.concat(
    { tostring(headU or ""), tostring(detU or "") }, "\n")
  check(rowTextAll:find("ranked for Champion of the Light", 1, true) == nil,
    "the Upgrades rowText stays bare for the Jailer row (got: "
    .. rowTextAll .. ")")

  -- The fold's losing judgement, in pairAltRecord's own field shape.
  row.pairAlt = {
    verdict = "TRADE_OFF",
    reason = "decided by Intellect [Retribution (talents)]",
    wornLink = "|Hitem:0|h[Other Sash]|h",
    wornLines = WORN_LINES,
    decidedBy = "Intellect",
    profile = "Retribution (talents)",
    tradeOffText = "Trade-off: +Attack Power vs \226\136\146Intellect",
    orderOutcome = "trade-off",
    caveat = nil,
  }
  local lines = CA.tooltipLines(row)
  local altText, headText = nil, nil
  if type(lines) == "table" then
    headText = lines[1] and lines[1].text or nil
    for _, ln in ipairs(lines) do
      if ln.text:find("Other Sash", 1, true) then altText = ln.text end
    end
  end
  check(headText ~= nil and headText:find(HEAD_WANT, 1, true) ~= nil,
    "the winning headline in the fold render is annotated")
  check(altText ~= nil,
    "the pair-fold alt line renders (the fold control is exercised)")
  check(altText ~= nil
    and altText:find("decided by Intellect", 1, true) ~= nil
    and altText:find("ranked for", 1, true) == nil,
    "the pair-fold alt line names its decider bare (got: "
    .. tostring(altText) .. ")")
end

io.stdout:write(string.format("cotl headline spec: %d checks, %d failed\n",
  checks, failed))
os.exit(failed == 0 and 0 or 1)
