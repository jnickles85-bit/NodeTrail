-- touchstone_shockadin_dungeon_sp_spec.lua — cards t_3086d661 (Dec 28 2026)
-- and t_15d4929f (amendment: Jeremy's call (b), bounded dominance).
--
-- THE LIVE FINDING (Jeremy, Fixturechar, 54 Shockadin, Dungeon context):
-- three real pairings read "Not an upgrade" and the Proof Inspector showed a
-- priority ladder of Strength > Intellect > Stamina with no Spell Power rung.
--
-- WHAT SHIPPED 3ca42c5 ACTUALLY DID (reproduced before any change): the
-- Spell Power equip line DOES parse (SpellDamage 15 in candStats — the note's
-- "line never lands" theory is wrong), the verdict is decided by the Spell
-- Damage tier, and the ladder the panel printed is Verdict.ORDERS.PALADIN
-- .melee — the legacy three-word class-role order buildSpec copies into
-- spec.order — which is NOT the kit the walk consulted. The verdicts were
-- TRADE_OFF ("Not an upgrade" is the tooltip word for that token) and pair 1
-- was a NOT_UPGRADE on the armour-material rule (mail over worn plate).
--
-- WHAT THE AMENDMENT PINS (Jeremy's call (b) + Neon's five riders):
--   A. PAIRS 1-3 read UPGRADE, decided by Spell Damage, at 54 and 60.
--   B. THE NEGATIVE CONTROL — Supple Scorpid Leggings vs Warbear Woolies
--      reads NOT_UPGRADE exactly, decided by Strength, and the Proof word is
--      "Not an upgrade"; Agility is priced (strip the worn Agility line and
--      the pair reads UPGRADE by Spell Damage). Bounded dominance is what
--      restores the exact token (the amounts-blind row turned it TRADE_OFF).
--   C. THE OTHER PALADIN KITS ARE UNTOUCHED on all four pairs.
--   D. THE PROOF SHOWS THE LADDER THAT JUDGED — proof.ladder.order is the
--      kit's own tier list (… Spell Damage > Strength > Agility > Intellect …),
--      not the three-word class-role order, and the rules name the deciding
--      tier ("Decided by Spell Damage" / "Decided by Strength").
--   E. THE ENCHANT ANSWER — a candidate's own "Enchanted:" line is dropped by
--      design (AC-C) and leaves the equip-line credit (12) intact; a WORN
--      "Enchanted: Spell Power +5" payload is outside parseEnchantPayload's
--      word-first single-word grammar and is disclosed, never priced.
--   F. THE BOUND, BOTH DIRECTIONS (rider 1). +1 Spell Power against -50
--      Strength is NOT an Upgrade; a worn +1 Spell Power piece does NOT lock
--      the slot against a +50 Strength / +50 Stamina piece with no spell power
--      (the "sticky green" trap) — that pair reads UPGRADE for the Strength
--      piece, while a modest +12 Strength piece still loses to the worn +10
--      Spell Power piece.
--   G. UNIFORM SCHEMA (rider 2). The bound is an optional numeric `ratioCap`
--      field on the dominance row, default unbounded: the Shockadin row
--      carries 1.5; the Warriors' rows carry none and keep the amounts-blind
--      rule (+1 Strength for -50 Agility is still an UPGRADE for Arms/Fury).
--   H. STAMINA IS NOT STRENGTH (rider 3). The row does not dominate Stamina:
--      a Stamina loss stays in the walk (+1 Spell Power against -50 Stamina
--      is NOT an Upgrade; +10 Spell Power / +10 Stamina against +25 Stamina
--      is not an Upgrade), and the fence counts a Stamina loss on its loss
--      side.
--   I. TRIGGER HYGIENE (rider 4). Pure +Healing lines never stamp a damage
--      Upgrade (the row names HolyPower, not Healing); armor-type mismatches
--      — cloth/leather caster drops — are pinned in both directions: a
--      proportionate cloth spell drop over worn plate is an UPGRADE by Spell
--      Damage (armor type never softens an Upgrade, Featherbead ruling), a
--      disproportionate one is NOT_UPGRADE decided by Strength, and the
--      lower-armor soft cost still converts a Trade-off on worn plate.
--   J. SOURCE STRINGS (rider 5): the Shockadin kit's raid / dungeon / leveling
--      `source` texts describe the bounded rule.
--
-- Run from the repo root:  lua5.1 tests/touchstone_shockadin_dungeon_sp_spec.lua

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
ChestAdvisorDB = { gearFor = "shockadin", context = "dungeon", role = {}, tooltip = { detail = "full" } }

local IN_COMBAT = false
InCombatLockdown = function() return IN_COMBAT end
UnitAffectingCombat = function() return IN_COMBAT end
issecretvalue = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b) return { GetRGB = function() return r, g, b end } end

local LEVEL = 54
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return LEVEL end end
function UnitName(unit) if unit == "player" then return "Fixturechar" end end

local WORN_LINKS, WORN_IDS = {}, {}
function GetInventoryItemLink(unit, slot) if unit == "player" then return WORN_LINKS[slot] end end
function GetInventoryItemID(unit, slot) if unit == "player" then return WORN_IDS[slot] end end

local ITEMS, ITEM_LINES = {}, {}
C_Item = {
  GetItemInfoInstant = function(x)
    local id = type(x) == "number" and x or (type(x) == "string" and tonumber(x:match("item:(%d+)")))
    local it = id and ITEMS[id]
    if not it then return nil end
    return id, it.name, nil, it.equipLoc, it.icon, 4, 0
  end,
  GetItemInfo = function(x)
    local id = type(x) == "number" and x or (type(x) == "string" and tonumber(x:match("item:(%d+)")))
    local it = id and ITEMS[id]
    if not it then return nil end
    return it.name, x, 3, 55, 55, "Armor", "Mail", 1, it.equipLoc, it.icon, 100
  end,
  GetItemIconByID = function(id) local it = id and ITEMS[id]; return it and it.icon or nil end,
  GetItemStats = function() return {} end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function(link)
  local lines = ITEM_LINES[link]
  if not lines then return nil end
  local out = {}
  for _, l in ipairs(lines) do out[#out + 1] = { leftText = l } end
  return { lines = out }
end }
C_PaperDollInfo = { GetArmorEffectiveness = function() return 0.42 end }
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
-- UnitDamage includes AP/14 (800/14 = 57.14); avg 225 / 2.4 = 93.75 -> base ~36.6 dps.
function UnitDamage() return 200, 250, 0, 0, 0, 0, 0 end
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
C_Spell = { GetSpellInfo = function() return "Spell" end }

local pkg = { PackVersion = function() return "0.7.0" end, Models = {},
  InCombat = function() return IN_COMBAT end,
  ReportCaughtError = function(site, err) print("CAUGHT", site, err) end }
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
for _, name in ipairs({ "Physical.lua", "PlayerTraits.lua", "Tank.lua", "Threat.lua",
  "TankAuthority.lua", "Caster.lua", "CasterAuthority.lua", "Healer.lua",
  "HealerAuthority.lua", "PhysicalAuthority.lua" }) do
  loadFile(MODELS .. name, name)
end
loadFile(PI_PATH, "ProofInspector/Core.lua")

local CA, V, PI = _G.ChestAdvisor, _G.Verdict, pkg.ProofInspector
if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end

-- ── the four live pairs, real client tooltip shapes ─────────────────────────
local function sp(n)
  return "Equip: Increases damage and healing done by magical spells and effects by up to " .. n .. "."
end
local DEFS = {
  mantle = { id = 92001, name = "Lead Surveyor's Mantle", equipLoc = "INVTYPE_SHOULDER", lines = {
    "Lead Surveyor's Mantle", "Binds when picked up", "Shoulder Mail", "180 Armor",
    "+14 Intellect", "+9 Spirit", sp(15), "Requires Level 50" } },
  scales = { id = 92002, name = "Shoulderplates of Scaleslaying", equipLoc = "INVTYPE_SHOULDER", lines = {
    "Shoulderplates of Scaleslaying", "Soulbound", "Shoulder Plate", "220 Armor",
    "+11 Strength", "+11 Stamina", "Requires Level 50" } },
  clasp = { id = 92003, name = "Courier's Clasp", equipLoc = "INVTYPE_NECK", lines = {
    "Courier's Clasp", "Binds when picked up", "Neck", "+10 Intellect", "+7 Spirit", sp(8),
    "Equip: Increases damage done to Humanoids by magical spells and effects by up to 10.",
    "Requires Level 50" } },
  pendant = { id = 92004, name = "Swamp Pendant of the Knight", equipLoc = "INVTYPE_NECK", lines = {
    "Swamp Pendant of the Knight", "Soulbound", "Neck", "+6 Strength", "+10 Stamina",
    sp(5), "Requires Level 46" } },
  hoop = { id = 92005, name = "Woodseed Hoop", equipLoc = "INVTYPE_FINGER", lines = {
    "Woodseed Hoop", "Binds when picked up", "Finger", "+10 Intellect", sp(6), "Requires Level 50" } },
  vanadium = { id = 92006, name = "Vanadium Loop of the Knight", equipLoc = "INVTYPE_FINGER", lines = {
    "Vanadium Loop of the Knight", "Soulbound", "Finger", "+5 Strength", "+9 Stamina",
    sp(4), "Requires Level 46" } },
  scorp = { id = 92007, name = "Supple Scorpid Leggings", equipLoc = "INVTYPE_LEGS", lines = {
    "Supple Scorpid Leggings", "Binds when picked up", "Legs Mail", "200 Armor",
    "+10 Strength", "+16 Stamina", sp(12), "Requires Level 50" } },
  woolies = { id = 92008, name = "Warbear Woolies", equipLoc = "INVTYPE_LEGS", lines = {
    "Warbear Woolies", "Soulbound", "Legs Leather", "160 Armor",
    "+28 Strength", "+18 Agility", "+12 Stamina", "Requires Level 50" } },
  -- the negative control with no Agility line at all: proves the Agility
  -- difference is what holds the pair, not an unranked-stat accident
  wooliesNoAgi = { id = 92009, name = "Warbear Woolies", equipLoc = "INVTYPE_LEGS", lines = {
    "Warbear Woolies", "Soulbound", "Legs Leather", "160 Armor",
    "+28 Strength", "+12 Stamina", "Requires Level 50" } },
  -- the secondary observation: a bag item carrying its own enchant line
  scorpEnc = { id = 92010, name = "Supple Scorpid Leggings", equipLoc = "INVTYPE_LEGS", lines = {
    "Supple Scorpid Leggings", "Binds when picked up", "Legs Mail", "200 Armor",
    "+10 Strength", "+16 Stamina", sp(12), "Enchanted: +5 Spell Power",
    "Requires Level 50" } },
  -- and the worn side carrying a spell-power enchant payload
  wooliesEnc = { id = 92011, name = "Warbear Woolies", equipLoc = "INVTYPE_LEGS", lines = {
    "Warbear Woolies", "Soulbound", "Legs Leather", "160 Armor",
    "+28 Strength", "+18 Agility", "+12 Stamina", "Enchanted: Spell Power +5",
    "Requires Level 50" } },
}
local function itemLink(it)
  return "|cff0070dd|Hitem:" .. it.id .. ":0:0:0:0:0:0:0:0|h[" .. it.name .. "]|h|r"
end
local L = {}
for key, it in pairs(DEFS) do
  ITEMS[it.id] = { name = it.name, equipLoc = it.equipLoc, icon = 557000 + it.id }
  ITEM_LINES[itemLink(it)] = it.lines
  L[key] = itemLink(it)
end

local PAIRS = {
  { label = "1 Lead Surveyor's Mantle vs Shoulderplates of Scaleslaying",
    cand = "mantle", worn = { [3] = "scales" } },
  { label = "2 Courier's Clasp vs Swamp Pendant of the Knight",
    cand = "clasp", worn = { [2] = "pendant" } },
  { label = "3 Woodseed Hoop vs Vanadium Loop of the Knight",
    cand = "hoop", worn = { [11] = "vanadium", [12] = "vanadium" } },
  { label = "4 Supple Scorpid Leggings vs Warbear Woolies",
    cand = "scorp", worn = { [7] = "woolies" } },
}
local function wear(map)
  WORN_LINKS, WORN_IDS = {}, {}
  for slot, key in pairs(map) do
    WORN_LINKS[slot] = L[key]
    WORN_IDS[slot] = tonumber(L[key]:match("item:(%d+)"))
  end
end

-- ── A. pairs 1-3 read UPGRADE for Shockadin / Dungeon ───────────────────────
local function shockPair(pair, levelOverride)
  LEVEL = levelOverride or 54
  wear(pair.worn)
  local snap, code, msg = CA._inspectPair(L[pair.cand])
  check(snap ~= nil, pair.label .. ": _inspectPair returned a snapshot ("
    .. tostring(code) .. " " .. tostring(msg) .. ")")
  return snap
end

do
  for _, pair in ipairs(PAIRS) do
    for _, lvl in ipairs({ 54, 60 }) do
      local snap = shockPair(pair, lvl)
      if snap then
        local tag = pair.label .. " @" .. lvl
        if pair.cand == "scorp" then
          -- ── B. the negative control: NOT_UPGRADE exactly (Ruth B1) ──
          check(snap.verdict == "NOT_UPGRADE", tag .. ": the negative control reads NOT_UPGRADE exactly (got "
            .. tostring(snap.verdict) .. ")")
          check(snap.detail and snap.detail.decidedBy == "Strength",
            tag .. ": decided by Strength (got " .. tostring(snap.detail and snap.detail.decidedBy) .. ")")
          -- the Agility loss is priced: without it the same pair is an Upgrade
          local noAgi = { label = "4b no worn Agility", cand = "scorp", worn = { [7] = "wooliesNoAgi" } }
          local snapNoAgi = shockPair(noAgi, lvl)
          check(snapNoAgi and snapNoAgi.verdict == "UPGRADE",
            tag .. ": with the worn Agility line removed the same pair reads UPGRADE — Agility is what holds it (got "
              .. tostring(snapNoAgi and snapNoAgi.verdict) .. ")")
          check(snapNoAgi and snapNoAgi.detail and snapNoAgi.detail.decidedBy == "Spell Damage",
            tag .. ": without the Agility line the bounded dominance decides by Spell Damage (got "
              .. tostring(snapNoAgi and snapNoAgi.detail and snapNoAgi.detail.decidedBy) .. ")")
        else
          check(snap.verdict == "UPGRADE", tag .. ": reads UPGRADE (got " .. tostring(snap.verdict) .. ")")
          check(snap.detail and snap.detail.decidedBy == "Spell Damage",
            tag .. ": decided by Spell Damage (got " .. tostring(snap.detail and snap.detail.decidedBy) .. ")")
          -- the equip-line credit: SpellDamage IS in the parsed stats (the
          -- "line never lands" theory the finding floated is wrong)
          local want = (pair.cand == "mantle") and 15 or (pair.cand == "clasp") and 8 or 6
          check(type(snap.candStats) == "table" and snap.candStats.SpellDamage == want,
            tag .. ": the Spell Power equip line lands in candStats.SpellDamage = " .. want
              .. " (got " .. tostring(snap.candStats and snap.candStats.SpellDamage) .. ")")
        end
      end
    end
  end
  LEVEL = 54
end

-- ── A2. the named dominance map's shape (bounded row, rider 2) ─────────────
do
  local dom = V.STAT_DOMINANCE and V.STAT_DOMINANCE.PALADIN
  local m = type(dom) == "table" and dom.shockadin or nil
  check(type(m) == "table", "Verdict.STAT_DOMINANCE.PALADIN.shockadin exists")
  for _, key in ipairs({ "SpellPower", "SpellDamage", "HolyPower" }) do
    local d = type(m) == "table" and m[key] or nil
    check(type(d) == "table" and #d == 1 and d[1] == "Strength",
      "the " .. key .. " entry dominates exactly Strength (got "
        .. (type(d) == "table" and table.concat(d, ",") or "nil") .. ")")
  end
  local function dominates(list, word)
    for _, w in ipairs(type(list) == "table" and list or {}) do
      if w == word then return true end
    end
    return false
  end
  check(type(m) == "table" and not dominates(m.SpellDamage, "Agility"),
    "Agility is NOT dominated — the negative control depends on it")
  check(type(m) == "table" and not dominates(m.SpellDamage, "Intellect"),
    "Intellect is NOT dominated — the Champion-of-the-Light bridge stays priced")
  check(type(m) == "table" and not dominates(m.SpellDamage, "Stamina"),
    "Stamina is NOT dominated (rider 3) — a Stamina loss stays in the walk")
  check(type(m) == "table" and tonumber(m.ratioCap) == 1.5,
    "the row carries the optional ratioCap field = 1.5 (got " .. tostring(type(m) == "table" and m.ratioCap) .. ")")
  check(type(dom) == "table" and dom.ret == nil and dom.holy == nil and dom.prot == nil
    and dom.prot_defensive == nil and dom.prot_offensive == nil,
    "no other paladin kit carries a named dominance entry")
  check(type(V.STAT_DOMINANCE.WARRIOR) == "table"
    and type(V.STAT_DOMINANCE.WARRIOR.arms) == "table"
    and type(V.STAT_DOMINANCE.WARRIOR.fury) == "table",
    "the Warriors' named dominance map is untouched")
  check(type(V.STAT_DOMINANCE.WARRIOR) == "table"
    and V.STAT_DOMINANCE.WARRIOR.arms.ratioCap == nil
    and V.STAT_DOMINANCE.WARRIOR.fury.ratioCap == nil,
    "the Warriors' rows carry NO ratioCap — unbounded by default, not by special case")
end

-- ── A3. every Spell Damage word dominates, bounded ─────────────────────────
do
  local function judge(up, eq, wk, class)
    local spec = { class = class or "PALADIN", weightsKey = wk or "shockadin", role = "melee",
      clientRole = "DAMAGER", context = "dungeon", level = 54, profileSource = "chosen" }
    local ok, v, r, d = pcall(V.evaluate, up, eq, spec, nil, "chest", nil)
    if not ok then return nil, nil, r, nil end
    return v, type(d) == "table" and d.decidedBy or nil, r, d
  end
  local BASE = { "Base Vest", "Chest Plate", "200 Armor", "+10 Stamina" }
  local STRONG = { "Str Vest", "Chest Plate", "200 Armor", "+20 Strength", "+10 Stamina" }
  local PROP = { "Str Vest", "Chest Plate", "200 Armor", "+10 Strength", "+10 Stamina" }
  local v1, by1 = judge({ "SP Vest", "Chest Plate", "200 Armor", "+10 Spell Power", "+10 Stamina" }, PROP)
  check(v1 == "UPGRADE" and by1 == "Spell Damage",
    "A3. '+10 Spell Power' against a proportionate +10 Strength reads UPGRADE decided by Spell Damage (got "
      .. tostring(v1) .. " / " .. tostring(by1) .. ")")
  local v2, by2 = judge({ "Holy Vest", "Chest Plate", "200 Armor", "+10 Holy Damage", "+10 Stamina" }, PROP)
  check(v2 == "UPGRADE" and by2 == "Spell Damage",
    "A3. '+10 Holy Damage' against a proportionate +10 Strength reads UPGRADE decided by Spell Damage (got "
      .. tostring(v2) .. " / " .. tostring(by2) .. ")")
  local v3, by3 = judge({ "Plain Vest", "Chest Plate", "200 Armor", "+5 Stamina" }, STRONG)
  check(v3 ~= "UPGRADE" and by3 == "Strength",
    "A3. a Stamina-only candidate against +20 Strength stays a non-upgrade decided by Strength (got "
      .. tostring(v3) .. " / " .. tostring(by3) .. ")")
  local v4, by4 = judge({ "Str Vest", "Chest Plate", "200 Armor", "+20 Strength", "+10 Stamina" }, BASE)
  check(v4 ~= nil, "A3. the plain Strength gain still evaluates")
  local v5, by5 = judge({ "Int Vest", "Chest Plate", "200 Armor", "+10 Intellect", "+10 Stamina" }, STRONG)
  check(v5 ~= "UPGRADE", "A3. an Intellect-only candidate does NOT inherit the spell dominance (got "
    .. tostring(v5) .. " / " .. tostring(by5) .. ")")
  -- the same +10 SP vs +20 Str trade is lopsided (100 pts lost vs 60 gained): refused
  local v6, by6 = judge({ "SP Vest", "Chest Plate", "200 Armor", "+10 Spell Power" },
    { "Str Vest", "Chest Plate", "200 Armor", "+20 Strength" })
  check(v6 == "NOT_UPGRADE" and by6 == "Strength",
    "A3. '+10 Spell Power' against -20 Strength is over the 1.5 cap and reads NOT_UPGRADE decided by Strength (got "
      .. tostring(v6) .. " / " .. tostring(by6) .. ")")
end

-- ── C. the other paladin kits are untouched on the same items ───────────────
do
  -- the tokens each other paladin kit returns on 3ca42c5 (measured on the base
  -- commit with this same harness; nothing here may move)
  local EXPECT = {
    ret = { "NOT_UPGRADE", "NOT_UPGRADE", "NOT_UPGRADE", "NOT_UPGRADE" },
    prot = { "NOT_UPGRADE", "NOT_UPGRADE", "NOT_UPGRADE", "NOT_UPGRADE" },
    prot_defensive = { "NOT_UPGRADE", "NOT_UPGRADE", "NOT_UPGRADE", "NOT_UPGRADE" },
    prot_offensive = { "NOT_UPGRADE", "NOT_UPGRADE", "NOT_UPGRADE", "NOT_UPGRADE" },
    holy = { "NOT_UPGRADE", "TRADE_OFF", "TRADE_OFF", "UPGRADE" },
  }
  LEVEL = 54
  for i, pair in ipairs(PAIRS) do
    local snap = shockPair(pair, 54)
    if snap then
      for wk, row in pairs(EXPECT) do
        local spec = {}
        for k, v in pairs(snap.spec) do spec[k] = v end
        spec.weightsKey = wk
        local ok, v = pcall(V.evaluate,
          { canUse = true, line = ITEM_LINES[L[pair.cand]] },
          { line = snap.wornLink and ITEM_LINES[snap.wornLink] or nil },
          spec, nil, snap.slotWord, snap.totals)
        if not ok then
          check(false, pair.label .. " [" .. wk .. "]: evaluate raised " .. tostring(v))
        else
          check(v == row[i], pair.label .. " [" .. wk .. "]: unchanged on 3ca42c5 (want "
            .. tostring(row[i]) .. ", got " .. tostring(v) .. ")")
        end
      end
    end
  end
end

-- ── D. the Proof shows the ladder that actually judged the pair ─────────────
do
  local kit = V.WEIGHTS.PALADIN.shockadin
  local wantOrder = {}
  for _, t in ipairs(kit.dungeon.tiers) do wantOrder[#wantOrder + 1] = t.name end
  local wantOrderText = table.concat(wantOrder, " > ")
  for i, pair in ipairs(PAIRS) do
    local snap = shockPair(pair, 54)
    if snap then
      local ok, proof = pcall(PI.BuildProof, snap)
      check(ok and type(proof) == "table", pair.label .. ": BuildProof runs")
      if ok and type(proof) == "table" then
        check(proof.mode == "ORDER", pair.label .. ": ORDER proof mode (got " .. tostring(proof.mode) .. ")")
        local got = table.concat((proof.ladder and proof.ladder.order) or {}, " > ")
        check(got == wantOrderText, pair.label .. ": proof order is the kit's own tier ladder (got " .. got .. ")")
        check(got:find("Spell Damage", 1, true) ~= nil,
          pair.label .. ": the displayed ladder carries the Spell Damage rung")
        local rules = (proof.ladder and proof.ladder.rules) or {}
        local wantRule = (i == 4) and "Decided by Strength" or "Decided by Spell Damage"
        check(rules[1] == wantRule,
          pair.label .. ": the proof names the deciding tier first (want " .. wantRule
            .. ", got " .. tostring(rules[1]) .. ")")
        -- Ruth B1: the Proof panel word is "Not an upgrade" on the control,
        -- "Upgrade" on pairs 1-3
        local wantWord = (i == 4) and "Not an upgrade" or "Upgrade"
        check(proof.verdictWord == wantWord,
          pair.label .. ": proof.verdictWord is '" .. wantWord .. "' (got " .. tostring(proof.verdictWord) .. ")")
      end
    end
  end
  -- a synthetic snapshot with no resolvable kit still falls back to spec.order
  local synthetic = {
    link = "|Hitem:1|h[Synthetic]|h", name = "Synthetic", slot = 5, slotWord = "chest",
    candStats = { Strength = 4, Stamina = 2 }, eqStats = { Strength = 1, Stamina = 3 },
    spec = { class = "NOCLASS", order = { "Strength", "Stamina" } },
    verdict = "TRADE_OFF", reason = "synthetic",
    detail = { sized = { gains = { { word = "Strength", amount = 3 } },
      losses = { { word = "Stamina", amount = 1 } } } },
  }
  local ok, proof = pcall(PI.BuildProof, synthetic)
  check(ok and type(proof) == "table" and proof.ladder
    and table.concat(proof.ladder.order or {}, " > ") == "Strength > Stamina",
    "a snapshot with no resolvable kit still shows spec.order")
end

-- ── E. the secondary observation: enchant spell power is excluded by rule ───
do
  -- (1) a candidate's own "Enchanted:" line is dropped (AC-C); the equip line
  -- still credits its own 12
  wear({ [7] = "woolies" })
  local snap = CA._inspectPair(L.scorpEnc)
  check(snap ~= nil and snap.candStats and snap.candStats.SpellDamage == 12,
    "candidate 'Enchanted: +5 Spell Power' adds nothing to the equip credit (SpellDamage stays 12, got "
      .. tostring(snap and snap.candStats and snap.candStats.SpellDamage) .. ")")
  check(snap ~= nil and snap.verdict == "NOT_UPGRADE",
    "candidate enchant: the pair is unchanged by the candidate's own enchant line (got "
      .. tostring(snap and snap.verdict) .. ")")
  -- (2) a WORN "Enchanted: Spell Power +5" payload is outside the captured
  -- word-first single-word grammar: not folded into eqStats, disclosed instead
  wear({ [7] = "wooliesEnc" })
  local snap2 = CA._inspectPair(L.scorp)
  check(snap2 ~= nil and snap2.eqStats and snap2.eqStats.SpellDamage == nil,
    "worn 'Enchanted: Spell Power +5' is not folded into eqStats (got "
      .. tostring(snap2 and snap2.eqStats and snap2.eqStats.SpellDamage) .. ")")
  check(snap2 ~= nil and snap2.verdict == "NOT_UPGRADE",
    "worn unreadable enchant payload: the pair reads as it does without it (got "
      .. tostring(snap2 and snap2.verdict) .. ")")
  LEVEL = 54
end

-- ── F. the bound, BOTH directions (rider 1) ─────────────────────────────────
do
  local function judge(up, eq, wk, class, lvl)
    local spec = { class = class or "PALADIN", weightsKey = wk or "shockadin", role = "melee",
      clientRole = "DAMAGER", context = "dungeon", level = lvl or 54, profileSource = "chosen" }
    local ok, v, r, d = pcall(V.evaluate, up, eq, spec, nil, "chest", nil)
    if not ok then return nil, nil, r, nil end
    return v, type(d) == "table" and d.decidedBy or nil, r, d
  end
  local function mk(name, slot, stats)
    local t = { name, slot, "200 Armor" }
    for _, s in ipairs(stats) do t[#t + 1] = s end
    return t
  end
  local function hasSetAside(d, word, by)
    if type(d) ~= "table" or type(d.dominated) ~= "table" then return false end
    for _, e in ipairs(d.dominated) do
      if e.word == word and (by == nil or e.by == by) then return true end
    end
    return false
  end
  for _, lvl in ipairs({ 54, 60 }) do
    local tag = "@" .. lvl
    -- (i) a modest spell-power gain against a large opposing Strength loss
    local v1, by1, _, d1 = judge(mk("SP1", "Chest Plate", { "+1 Spell Power" }),
      mk("Str50", "Chest Plate", { "+50 Strength" }), nil, nil, lvl)
    check(v1 ~= "UPGRADE" and v1 == "NOT_UPGRADE",
      "F(i) " .. tag .. ": +1 Spell Power against -50 Strength is NOT an Upgrade (got " .. tostring(v1) .. ")")
    check(by1 == "Strength" and hasSetAside(d1, "SpellPower", "Strength"),
      "F(i) " .. tag .. ": the fence refused and set the Spell Power difference aside, Strength deciding (got "
        .. tostring(by1) .. ")")
    -- (ii) the sticky-green trap: a modest worn spell-power piece must not
    -- lock the slot against a large Strength/Stamina piece with no spell power
    local v2, by2, _, d2 = judge(mk("Str50", "Chest Plate", { "+50 Strength", "+50 Stamina" }),
      mk("WornSP1", "Chest Plate", { "+1 Spell Power" }), nil, nil, lvl)
    check(v2 == "UPGRADE" and by2 == "Strength",
      "F(ii) " .. tag .. ": worn +1 Spell Power vs a +50 Strength / +50 Stamina piece reads UPGRADE for the Strength piece (got "
        .. tostring(v2) .. " / " .. tostring(by2) .. ")")
    check(hasSetAside(d2, "SpellPower", "Strength"),
      "F(ii) " .. tag .. ": the worn +1 Spell Power difference was set aside (the fence refused its dominance)")
    local v3, by3 = judge(mk("Str50", "Chest Plate", { "+50 Strength", "+50 Stamina" }),
      mk("WornSP10", "Chest Plate", { "+10 Spell Power" }), nil, nil, lvl)
    check(v3 == "UPGRADE" and by3 == "Strength",
      "F(ii) " .. tag .. ": worn +10 Spell Power vs +50 Strength / +50 Stamina reads UPGRADE by Strength (got "
        .. tostring(v3) .. " / " .. tostring(by3) .. ")")
    -- and the other side of the same fence: a MODEST Strength swap still loses
    -- to the worn spell-power piece (the bound is bidirectional, not one-way)
    local v4, by4 = judge(mk("Str12", "Chest Plate", { "+12 Strength" }),
      mk("WornSP10", "Chest Plate", { "+10 Spell Power" }), nil, nil, lvl)
    check(v4 ~= "UPGRADE" and by4 == "Spell Damage",
      "F(ii) " .. tag .. ": a modest +12 Strength piece against worn +10 Spell Power stays a non-upgrade, decided by Spell Damage (got "
        .. tostring(v4) .. " / " .. tostring(by4) .. ")")
  end
end

-- ── G. uniform schema: the cap is optional, the Warriors are unbounded ──────
do
  local function judge(up, eq, wk, class)
    local spec = { class = class or "WARRIOR", weightsKey = wk, role = "melee",
      clientRole = "DAMAGER", context = "dungeon", level = 60, profileSource = "chosen" }
    local ok, v, r, d = pcall(V.evaluate, up, eq, spec, nil, "chest", nil)
    if not ok then return nil, nil, r end
    return v, type(d) == "table" and d.decidedBy or nil, r
  end
  local STR1 = { "Str1", "Chest Plate", "200 Armor", "+1 Strength" }
  local AGI50 = { "Agi50", "Chest Plate", "200 Armor", "+50 Agility" }
  for _, wk in ipairs({ "arms", "fury" }) do
    local v, by, reason = judge(STR1, AGI50, wk)
    check(v == "UPGRADE" and by == "Strength",
      "G. " .. wk .. ": +1 Strength for -50 Agility is still an UPGRADE — the Warriors keep the amounts-blind default (got "
        .. tostring(v) .. " / " .. tostring(by) .. " / " .. tostring(reason) .. ")")
  end
  -- the bounded row is keyed by weightsKey alone: the same +1 SP vs -50 Str
  -- pair is refused for Shockadin (F) and not governed by any named row for
  -- Retribution (no row: it is simply not an upgrade there)
  local vRet = judge({ "SP1", "Chest Plate", "200 Armor", "+1 Spell Power" },
    { "Str50", "Chest Plate", "200 Armor", "+50 Strength" }, "ret", "PALADIN")
  check(vRet ~= "UPGRADE", "G. the same pair for Retribution (no row) is not an upgrade (got " .. tostring(vRet) .. ")")
end

-- ── H. Stamina is not Strength (rider 3) ────────────────────────────────────
do
  local function judge(up, eq)
    local spec = { class = "PALADIN", weightsKey = "shockadin", role = "melee",
      clientRole = "DAMAGER", context = "dungeon", level = 54, profileSource = "chosen" }
    local ok, v, r, d = pcall(V.evaluate, up, eq, spec, nil, "chest", nil)
    if not ok then return nil, nil, r, nil end
    return v, type(d) == "table" and d.decidedBy or nil, r, d
  end
  local function mk(name, stats)
    local t = { name, "Chest Plate", "200 Armor" }
    for _, s in ipairs(stats) do t[#t + 1] = s end
    return t
  end
  local v1, by1, _, d1 = judge(mk("SP1", { "+1 Spell Power" }), mk("Sta50", { "+50 Stamina" }))
  check(v1 == "NOT_UPGRADE",
    "H. +1 Spell Power against -50 Stamina is NOT an Upgrade — Stamina is not dominated (got "
      .. tostring(v1) .. " / " .. tostring(by1) .. ")")
  local setAsideStamina = false
  for _, e in ipairs(type(d1) == "table" and type(d1.dominated) == "table" and d1.dominated or {}) do
    if e.word == "Stamina" then setAsideStamina = true end
  end
  check(not setAsideStamina, "H. a Stamina difference is never set aside by the Shockadin row")
  local v2 = judge(mk("SP10", { "+10 Spell Power", "+10 Stamina" }), mk("Sta25", { "+25 Stamina" }))
  check(v2 ~= "UPGRADE",
    "H. +10 Spell Power / +10 Stamina against +25 Stamina is not an Upgrade — the Stamina loss counts (got "
      .. tostring(v2) .. ")")
  -- the pair that DOES pass keeps its Stamina loss priced: pairs 1-3 lose
  -- Stamina and stay UPGRADE only through the kit's own bottom-tier relief
  local snap = shockPair(PAIRS[3], 54)
  check(snap ~= nil and snap.verdict == "UPGRADE",
    "H. Woodseed Hoop (loses 9 Stamina) still reads UPGRADE through the kit's bottom-tier relief")
  if snap and type(snap.detail) == "table" then
    local touched = false
    for _, e in ipairs(type(snap.detail.dominated) == "table" and snap.detail.dominated or {}) do
      if e.word == "Stamina" then touched = true end
    end
    check(not touched, "H. Woodseed Hoop's Stamina loss was NOT set aside by the row")
  end
end

-- ── I. trigger hygiene (rider 4): +Healing lines and armor mismatches ───────
do
  local function judge(up, eq)
    local spec = { class = "PALADIN", weightsKey = "shockadin", role = "melee",
      clientRole = "DAMAGER", context = "dungeon", level = 54, profileSource = "chosen" }
    local ok, v, r, d = pcall(V.evaluate, up, eq, spec, nil, "chest", nil)
    if not ok then return nil, nil, r, d end
    return v, type(d) == "table" and d.decidedBy or nil, r, d
  end
  local function mk(name, slot, stats)
    local t = { name, slot, "200 Armor" }
    for _, s in ipairs(stats) do t[#t + 1] = s end
    return t
  end
  local STR20 = mk("Str20", "Chest Plate", { "+20 Strength", "+20 Stamina" })
  local HEAL_LINE = "Equip: Increases healing done by spells and effects by up to 20."
  -- pure +Healing: a healing-only piece must not stamp a damage Upgrade
  local v1, by1, _, d1 = judge(mk("Heal20", "Chest Plate", { "+20 Healing" }), STR20)
  check(v1 ~= "UPGRADE" and by1 == "Strength",
    "I. '+20 Healing' against +20 Strength / +20 Stamina is NOT a damage Upgrade (got "
      .. tostring(v1) .. " / " .. tostring(by1) .. ")")
  local v2, by2, _, d2 = judge(mk("HealLine", "Chest Plate", { HEAL_LINE }), STR20)
  check(v2 ~= "UPGRADE" and by2 == "Strength",
    "I. the pure healing sentence against +20 Strength / +20 Stamina is NOT a damage Upgrade (got "
      .. tostring(v2) .. " / " .. tostring(by2) .. ")")
  local touched = false
  for _, d in ipairs({ d1, d2 }) do
    if type(d) == "table" then
      for _, e in ipairs(type(d.dominated) == "table" and d.dominated or {}) do
        if e.word == "SpellDamage" or e.word == "SpellPower" or e.word == "HolyPower" then touched = true end
      end
    end
  end
  check(not touched, "I. a healing-only piece triggers no Spell Damage set-aside")
  -- armor-type mismatches: cloth / leather caster drops
  local v3, by3 = judge(mk("ClothRobe", "Chest Cloth", { "+18 Spell Power", "+10 Intellect" }),
    mk("WornPlate", "Chest Plate", { "+10 Strength", "+10 Stamina" }))
  check(v3 == "UPGRADE" and by3 == "Spell Damage",
    "I. a proportionate cloth spell drop over worn plate reads UPGRADE by Spell Damage — armor type never softens an Upgrade (got "
      .. tostring(v3) .. " / " .. tostring(by3) .. ")")
  local v4, by4 = judge(mk("ClothRobe", "Chest Cloth", { "+2 Spell Power", "+4 Intellect" }),
    mk("WornPlate", "Chest Plate", { "+40 Strength", "+40 Stamina" }))
  check(v4 == "NOT_UPGRADE" and by4 == "Strength",
    "I. a disproportionate cloth spell drop over worn plate is NOT_UPGRADE decided by Strength — the fence refuses (got "
      .. tostring(v4) .. " / " .. tostring(by4) .. ")")
  local v5, _, r5 = judge(mk("LeatherChest", "Chest Leather", { "+10 Spell Power", "+10 Intellect" }),
    mk("WornPlateInt", "Chest Plate", { "+10 Intellect", "+20 Stamina" }))
  check(v5 == "NOT_UPGRADE" and type(r5) == "string" and r5:find("leather: you're wearing plate", 1, true) ~= nil,
    "I. the lower-armor soft cost still converts a Trade-off on worn plate into NOT_UPGRADE (got "
      .. tostring(v5) .. " / " .. tostring(r5) .. ")")
end

-- ── J. the kit source strings describe the bounded rule (rider 5) ───────────
do
  local kit = V.WEIGHTS.PALADIN.shockadin
  local function has(text, needle)
    return type(text) == "string" and text:find(needle, 1, true) ~= nil
  end
  check(has(kit.source, "BOUNDED") and has(kit.source, "ratioCap 1.5")
    and has(kit.source, "Stamina is NOT dominated"),
    "J. the raid source describes the bounded rule (BOUNDED, ratioCap 1.5, Stamina is NOT dominated)")
  local dsource = type(kit.dungeon) == "table" and kit.dungeon.source or nil
  check(has(dsource, "BOUNDED") and has(dsource, "ratioCap 1.5")
    and has(dsource, "Stamina is NOT dominated"),
    "J. the dungeon source describes the bounded rule")
  local lsource = type(kit.leveling) == "table" and kit.leveling.source or nil
  check(has(lsource, "ORDER-OVERRIDE") and has(lsource, "UNRANKED"),
    "J. the leveling source says the row is inert while leveling (Strength and Stamina unranked)")
end

if failed > 0 then
  io.stderr:write(("touchstone_shockadin_dungeon_sp_spec: %d check(s), %d failed\n"):format(checks, failed))
  os.exit(1)
end
print(("touchstone_shockadin_dungeon_sp_spec: %d check(s), 0 failed"):format(checks))
print("touchstone_shockadin_dungeon_sp_spec: ok")
