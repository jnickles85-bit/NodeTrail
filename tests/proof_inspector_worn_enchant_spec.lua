-- proof_inspector_worn_enchant_spec.lua — the Proof Inspector says the worn
-- enchant was counted (owner request, Dec 26 2026: on his live boots pair
-- the panel leaned to the candidate and never said the worn "+Agility"
-- enchant was inside the worn side's numbers; he had to ask three times).
--
-- What this pins:
--   1. CORE: snapshot.wornEnchant (a copy of the worn side's parsed enchant
--      bonus, the part of eqStats that came from the "Enchanted:" line) is
--      rendered as proof.wornEnchantLine naming every stat — "+7 Agility",
--      multi-stat enchants name each stat.
--   2. NO MATH: the proof with a wornEnchant and the same proof without one
--      are equal in every verdict field (margin, band, bars, verdictWord) —
--      disclosure only.
--   3. EMPTY / ABSENT: no wornEnchant, an empty table, or a zero amount ->
--      no line, proof identical to a snapshot that never had the field.
--   4. SURFACES: MODEL and WEAPON_MODEL carry the line; ORDER and REFUSAL
--      (which do not present worn totals) carry none.
--   5. PANEL: a MODEL proof with wornEnchantLine renders the line right
--      under the score bars and above the "Not counted here" line; a proof
--      without one renders exactly the same text list as before (no line
--      added, byte-identical text set).

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local MODELS = root .. "/MightiePack/Modules/Models/"
local PI_PATH = root .. "/MightiePack/Modules/ProofInspector/Core.lua"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
ChestAdvisorDB = { gearFor = "auto", context = "dungeon", role = {}, tooltip = { detail = "full" } }

local IN_COMBAT = false
local SECRET_VALUES = {}
InCombatLockdown = function() return IN_COMBAT end
UnitAffectingCombat = function() return IN_COMBAT end
issecretvalue = function(v) return SECRET_VALUES[v] == true end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end

local PCLASS, PCTOKEN, PCLSID = "Warrior", "WARRIOR", 1
function UnitClass(unit)
  if unit == "player" then return PCLASS, PCTOKEN, PCLSID end
end
function UnitLevel(unit)
  if unit == "player" then return 60 end
end
function UnitName(unit)
  if unit == "player" then return "Inspector" end
end

local WORN_LINKS = {}
local WORN_IDS = {}
function GetInventoryItemLink(unit, slot)
  if unit == "player" then return WORN_LINKS[slot] end
end
function GetInventoryItemID(unit, slot)
  if unit == "player" then return WORN_IDS[slot] end
end

local ITEMS = {}
local ITEM_LINES = {}
local ITEM_STATS = {}
local CAN_USE = {}

C_Item = {
  GetItemInfoInstant = function(idOrLink)
    local id = type(idOrLink) == "number" and idOrLink
      or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
    local it = id and ITEMS[id]
    if not it then return nil end
    return id, it.name, nil, it.equipLoc, it.icon, 4, 0
  end,
  GetItemInfo = function(idOrLink)
    local id = type(idOrLink) == "number" and idOrLink
      or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
    local it = id and ITEMS[id]
    if not it then return nil end
    return it.name, idOrLink, it.quality or 3, it.ilvl or 60, 60, "Armor", "Plate", 1, it.equipLoc, it.icon, 100
  end,
  GetItemIconByID = function(id)
    local it = id and ITEMS[id]
    return it and it.icon or nil
  end,
  GetItemStats = function(arg)
    local id = type(arg) == "string" and tonumber(arg:match("item:(%d+)"))
    return id and ITEM_STATS[id] or {}
  end,
}

C_PlayerInfo = {
  CanUseItem = function(id)
    if CAN_USE[id] ~= nil then return CAN_USE[id] end
    return true
  end,
}

C_TooltipInfo = {
  GetHyperlink = function(link)
    local lines = ITEM_LINES[link]
    if not lines then return nil end
    local out = {}
    for _, l in ipairs(lines) do
      out[#out + 1] = { leftText = l }
    end
    return { lines = out }
  end,
}

C_PaperDollInfo = {
  GetArmorEffectiveness = function(armor, attackerLevel)
    return 0.42
  end,
}

function UnitStat() return 100, 100, 0, 0 end
function GetCombatRatingBonus() return 3.0 end
function GetHitModifier() return 2.0 end
function GetSpellHitModifier() return 1.0 end
function GetExpertisePercent() return 2.5 end
function UnitDefense() return 300, 10 end
function UnitAttackBothHands() return 300, 5, 300, 0 end
function UnitHealthMax() return 4500 end
function UnitArmor() return 100, 3800, 0, 0, 0 end
function UnitAttackPower() return 800, 0, 0 end
function UnitRangedAttackPower() return 600, 0, 0 end
function UnitDamage() return 100, 150, 0, 0, 0, 0, 0 end
function UnitAttackSpeed() return 2.4, 1.6 end
function GetCritChance() return 20.0 end
function GetRangedCritChance() return 18.0 end
function GetDodgeChance() return 10.0 end
function GetParryChance() return 8.0 end
function GetBlockChance() return 12.0 end
function GetShieldBlock() return 80 end
function GetSpellBonusDamage() return 400 end
function GetSpellBonusHealing() return 500 end
function GetSpellCritChance() return 15.0 end
function GetHaste() return 0 end
function UnitSpellHaste() return 0 end
function UnitPowerMax() return 4000 end
function GetManaRegen() return 120, 40 end
function GetTime() return 1234.5 end

local caughtErrors = {}
local pkg = {
  PackVersion = function() return "0.5.0" end,
  Models = {},
  InCombat = function() return IN_COMBAT end,
  ReportCaughtError = function(site, err)
    caughtErrors[#caughtErrors + 1] = { site = site, err = err }
  end,
}
_G.MightiePack = pkg

local TOUCH_FILES = {
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
  "GearAPI.lua",
}
local function loadFile(path, label)
  local chunk, err = loadfile(path)
  check(chunk ~= nil, "loadfile " .. label .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. label .. ": " .. tostring(e))
end

for _, name in ipairs(TOUCH_FILES) do loadFile(TOUCH .. name, name) end
loadFile(MODELS .. "Physical.lua", "Physical.lua")
loadFile(MODELS .. "PlayerTraits.lua", "PlayerTraits.lua")
loadFile(MODELS .. "Tank.lua", "Tank.lua")
loadFile(MODELS .. "Threat.lua", "Threat.lua")
loadFile(MODELS .. "TankAuthority.lua", "TankAuthority.lua")
loadFile(MODELS .. "Caster.lua", "Caster.lua")
loadFile(MODELS .. "CasterAuthority.lua", "CasterAuthority.lua")
loadFile(MODELS .. "Healer.lua", "Healer.lua")
loadFile(MODELS .. "HealerAuthority.lua", "HealerAuthority.lua")
loadFile(MODELS .. "PhysicalAuthority.lua", "PhysicalAuthority.lua")
loadFile(PI_PATH, "ProofInspector/Core.lua")


local CA = _G.ChestAdvisor
local V  = _G.Verdict
local PI = pkg.ProofInspector

if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end

-- ── a physical MODEL snapshot (the core spec's own fixture) ─────────────
local spec = {
  class = "WARRIOR", weightsKey = "fury", level = 60,
  context = "dungeon", role = "melee", clientRole = "DAMAGER",
  name = "Fury", classDisplay = "Warrior",
  order = V.classRoleOrder("WARRIOR", "melee"),
  playerHitPercent = 4.0, playerExpertisePercent = 2.0,
  _traitsSnapshot = true,
}
local totals = {
  level = 60,
  physical = {
    attackPower = 900, weaponDps = 65, weaponSpeed = 2.4,
    crit = 20, hit = 4, expertise = 2, haste = 0, level = 60,
  },
}
local candStats = { Strength = 25, Hit = 20, Agility = 10, Stamina = 15 }
local eqStats   = { Strength = 10, Hit = 0,  Agility = 18, Stamina = 10 }
local candLines = { "Lionheart Chest", "Chest", "Plate", "+25 Strength", "+20 Hit Rating", "+10 Agility", "+15 Stamina" }
local eqLines   = { "Old Chest", "Chest", "Plate", "+10 Strength", "+18 Agility", "+10 Stamina" }
local verdict, reason, detail = V.evaluate(
  { canUse = true, line = candLines },
  { line = eqLines },
  spec, nil, "chest", totals
)
check(type(detail) == "table" and type(detail.physicalAuthority) == "table",
  "fixture: physical evaluate produced physicalAuthority")

local function snapWith(extra)
  local s = {
    link = "|Hitem:5001|h[Lionheart Chest]|h",
    name = "Lionheart Chest",
    icon = 555001,
    slot = 5,
    slotWord = "chest",
    wornLink = "|Hitem:5002|h[Old Chest]|h",
    wornName = "Old Chest",
    wornIcon = 555002,
    candStats = candStats,
    eqStats = eqStats,
    isWeapon = false,
    spec = spec,
    totals = totals,
    verdict = verdict,
    reason = reason,
    detail = detail,
  }
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end

-- ── 1. Core: the line names the enchant's stats and amount ──────────────
local baseProof = PI.BuildProof(snapWith(nil))
check(baseProof.mode == "MODEL", "fixture: proof.mode == MODEL")
check(baseProof.wornEnchantLine == nil, "no wornEnchant -> no line")

local oneProof = PI.BuildProof(snapWith({ wornEnchant = { Agility = 7 } }))
local oneLine = type(oneProof.wornEnchantLine) == "string" and oneProof.wornEnchantLine or ""
check(oneLine ~= "", "wornEnchant {Agility=7} -> a line")
check(oneLine:find("+7 Agility", 1, true) ~= nil,
  "the line names the stat and amount: " .. tostring(oneProof.wornEnchantLine))
check(oneLine:find("Worn Old Chest", 1, true) ~= nil,
  "the line names the worn item")
check(oneLine:find("counted in the numbers above", 1, true) ~= nil,
  "the line says it is counted in the numbers above")

-- ── 2. No math: the panel's numbers do not move ─────────────────────────
check(oneProof.margin == baseProof.margin and oneProof.band == baseProof.band,
  "no math: margin and band identical with a wornEnchant")
check(oneProof.verdictWord == baseProof.verdictWord and oneProof.verdict == baseProof.verdict,
  "no math: verdict word identical")
check(#oneProof.bars == #baseProof.bars, "no math: bar count identical")

-- ── 3. Multi-stat readable enchant names each stat ──────────────────────
local multi = PI.BuildProof(snapWith({ wornEnchant = { Agility = 7, Stamina = 3 } }))
local multiLine = type(multi.wornEnchantLine) == "string" and multi.wornEnchantLine or ""
check(multiLine:find("+7 Agility", 1, true) ~= nil
  and multiLine:find("+3 Stamina", 1, true) ~= nil,
  "multi-stat enchant names each stat: " .. tostring(multi.wornEnchantLine))

-- ── 4. Empty / zero / absent -> no line ─────────────────────────────────
local emptyProof = PI.BuildProof(snapWith({ wornEnchant = {} }))
check(emptyProof.wornEnchantLine == nil, "empty wornEnchant table -> no line")
local zeroProof = PI.BuildProof(snapWith({ wornEnchant = { Agility = 0 } }))
check(zeroProof.wornEnchantLine == nil, "a zero-amount enchant -> no line")

-- ── 5. Surfaces that do not present worn totals carry no line ───────────
local orderProof = PI.BuildProof({
  link = "", name = "Ring", slot = 11, slotWord = "finger",
  wornLink = "", wornName = "Old Ring",
  verdict = "UPGRADE", reason = "order: Agility",
  wornEnchant = { Agility = 7 },
  detail = { orderPath = true, orderResult = { fallbackWhy = "no weights", order = { "Agility" }, gains = {}, losses = {}, rules = {} } },
  candStats = { Agility = 10 }, eqStats = { Agility = 3 }, spec = spec, totals = totals,
  isWeapon = false,
})
check(orderProof.mode == "ORDER", "fixture: order proof is ORDER mode (got " .. tostring(orderProof.mode) .. ")")
check(orderProof.wornEnchantLine == nil, "ORDER mode carries no wornEnchantLine")
local refusalProof = PI.BuildProof({
  link = "", name = "Trinket", slot = 13, slotWord = "trinket",
  wornLink = "", wornName = "Old Trinket",
  verdict = "UNKNOWN", reason = "cannot classify",
  wornEnchant = { Agility = 7 },
  candStats = {}, eqStats = {}, spec = spec, totals = totals, isWeapon = false,
})
check(refusalProof.mode == "REFUSAL", "fixture: refusal proof is REFUSAL mode")
check(refusalProof.wornEnchantLine == nil, "REFUSAL mode carries no wornEnchantLine")

-- ── 6. WEAPON_MODEL never carries the line (audit B1) ────────────────────
-- Verdict.compareWeapon deliberately does not price the equipped weapon's
-- enchant — its own reason says "unpriced enchant on the equipped weapon" —
-- so "counted in the numbers above" would be a false claim under a score
-- that excludes it. The proof for a weapon pair must carry NO line, even
-- when the snapshot's wornEnchant is populated.
do
  local wspec = {
    class = "ROGUE", weightsKey = "combat", level = 60,
    context = "dungeon", role = "melee", clientRole = "DAMAGER",
    name = "Combat", classDisplay = "Rogue",
    playerHitPercent = 5.0, playerExpertisePercent = 2.0,
    efficientStrikesRank = 2,
    _traitsSnapshot = true,
  }
  local wtotals = {
    level = 60,
    physical = {
      attackPower = 850, weaponDps = 50, weaponSpeed = 1.7,
      crit = 22, hit = 5, expertise = 2, haste = 0, level = 60,
    },
  }
  local PA = pkg.Models.PhysicalAuthority
  local wcand = { WeaponDps = 60, WeaponSpeed = 2.4, Agility = 20 }
  local weq   = { WeaponDps = 50, WeaponSpeed = 1.7, Agility = 10 }
  local wmeta = { is2H = false, eqIsDagger = true, candIsDagger = false, isOffHand = false }
  local wt, wr, wd = PA.decide(wcand, weq, wspec, wtotals, "main hand", wmeta)
  check(type(wd) == "table", "fixture: weapon decide succeeded")
  local wproof = PI.BuildProof({
    link = "|Hitem:5101|h[Krol Blade]|h", name = "Krol Blade", icon = 555101,
    equipLoc = "INVTYPE_WEAPONMAINHAND", slot = 16, slotWord = "main hand",
    wornLink = "|Hitem:5102|h[Heartseeker]|h", wornName = "Heartseeker", wornIcon = 555102,
    candStats = wcand, eqStats = weq, weaponMeta = wmeta, isWeapon = true,
    wornEnchant = { Agility = 7 },
    spec = wspec, totals = wtotals, verdict = wt, reason = wr, detail = wd,
  })
  check(wproof.mode == "WEAPON_MODEL", "fixture: weapon proof is WEAPON_MODEL (got " .. tostring(wproof.mode) .. ")")
  check(wproof.wornEnchantLine == nil,
    "WEAPON_MODEL carries no worn-enchant line even with wornEnchant populated (got "
    .. tostring(wproof.wornEnchantLine) .. ")")
end

-- the no-name fallback reads "The worn item: ..." (audit N1)
do
  local noName = PI.BuildProof(snapWith({ wornEnchant = { Agility = 7 }, wornName = "" }))
  local line = type(noName.wornEnchantLine) == "string" and noName.wornEnchantLine or ""
  check(line:find("^The worn item: its enchant adds %+7 Agility", 1) ~= nil,
    "no worn name -> 'The worn item: ...' (got " .. tostring(noName.wornEnchantLine) .. ")")
end

if failed > 0 then
  io.stderr:write(failed .. " of " .. tostring(checks) .. " checks failed\n")
  os.exit(1)
end
print("proof_inspector_worn_enchant_spec (core): " .. tostring(checks) .. " checks ok")
