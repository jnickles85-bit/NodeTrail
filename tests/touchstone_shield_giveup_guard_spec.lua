-- touchstone_shield_giveup_guard_spec.lua — Batch 5 shield give-up guard.
--
-- Owner rulings (locked):
--   * Verbatim reason text:
--       "gives up your shield (armor, block and shield abilities)"
--   * Merged with the existing off-hand set-aside note (one line, no
--     duplicated armor/block text):
--       "gives up your shield (armor, block and shield abilities) — set aside from this comparison: 207 Armor and 4 Block"
--   * Applies EVERYWHERE for any TANK-role spec, any posture, any context
--     (leveling included).
--   * Caps good news only (UPGRADE -> TRADE_OFF); NOT_UPGRADE / Downgrade
--     outcomes and non-tank specs are untouched.
--   * S4 word mapping stays untouched: TOOLTIP_UI.words["TRADE_OFF"] remains
--     "Not an upgrade" on bag tooltips and UpgradesTab; ProofInspector maps
--     TRADE_OFF to "Trade-off"; GearAPI.IsUpgrade returns false; no green
--     arrow; the merged shield reason line rides every surface.
--   * BestSet already refuses 2H swaps over 1H+shield for tanks; pinned here.
--
-- FICTIONAL DATA ONLY (Aldric / Bramwell).
-- Run from the repo root:  lua tests/touchstone_shield_giveup_guard_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function contains(haystack, needle)
  return type(haystack) == "string" and type(needle) == "string"
    and haystack:find(needle, 1, true) ~= nil
end

local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local MODELS = root .. "/MightiePack/Modules/Models/"
local PROOF = root .. "/MightiePack/Modules/ProofInspector/"

local MERGED_FULL = "gives up your shield (armor, block and shield abilities) — set aside from this comparison: 207 Armor and 4 Block"
local MERGED_SINGLE = "gives up your shield (armor, block and shield abilities) — set aside from this comparison: 207 Armor"
local OLD_NOTE_FULL = "(the off-hand's 207 Armor and 4 Block are set aside from this comparison — you lose them on the swap)"

-- ═══════════════════════════════════════════════════════════════════════════════
-- Client harness
-- ═══════════════════════════════════════════════════════════════════════════════
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "auto", context = "leveling" }

local pkg = {
  PackVersion = function() return "0.4.47" end,
  Models = {},
}
_G.MightiePack = pkg

InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b) return { GetRGB = function() return r, g, b end } end

local function mkLink(id, name)
  return ("|cff1eff00|Hitem:%d::::::::25:1::::::|h[%s]|h|r"):format(id, name)
end

-- Exact live pair (Batch 5 scope §2)
local MAUL = mkLink(15249, "Birchwood Maul of the Bear")
local TOMAHAWK = mkLink(15230, "Scalping Tomahawk of the Boar")
local SHIELD = mkLink(15482, "Infantry Shield of the Channeler")
-- Additional controls
local WEAK_2H = mkLink(15991, "Cracked Training Maul")
local ARMOR_ONLY_SHIELD = mkLink(15992, "Plain Iron Buckler")
local HOLDABLE_OH = mkLink(15993, "Bramwell's Lantern")
local PAL_2H = mkLink(15994, "Aldric's Sanctified Maul")

local LINES = {
  [MAUL] = {
    "Birchwood Maul of the Bear",
    "Two-Hand  Mace",
    "42 - 64 Damage  Speed 3.30",
    "(16.1 damage per second)",
    "+5 Strength",
    "+5 Stamina",
  },
  [TOMAHAWK] = {
    "Scalping Tomahawk of the Boar",
    "One-Hand  Axe",
    "18 - 34 Damage  Speed 2.20",
    "(11.8 damage per second)",
    "+2 Strength",
    "+2 Spirit",
  },
  [SHIELD] = {
    "Infantry Shield of the Channeler",
    "Off Hand  Shield",
    "207 Armor",
    "4 Block",
    "+2 Intellect",
    "+2 Spirit",
  },
  [WEAK_2H] = {
    "Cracked Training Maul",
    "Two-Hand  Mace",
    "3 - 6 Damage  Speed 3.00",
    "(1.5 damage per second)",
    "+1 Strength",
  },
  [ARMOR_ONLY_SHIELD] = {
    "Plain Iron Buckler",
    "Off Hand  Shield",
    "207 Armor",
    "+2 Intellect",
  },
  [HOLDABLE_OH] = {
    "Bramwell's Lantern",
    "Held In Off-hand",
    "207 Armor",
    "4 Block",
    "+2 Intellect",
  },
  [PAL_2H] = {
    "Aldric's Sanctified Maul",
    "Two-Hand  Mace",
    "48 - 72 Damage  Speed 3.30",
    "(18.2 damage per second)",
    "+5 Strength",
    "+5 Stamina",
    "+5 Intellect",
  },
}

local TOKEN = {
  [15249] = "INVTYPE_2HWEAPON",
  [15230] = "INVTYPE_WEAPON",
  [15482] = "INVTYPE_SHIELD",
  [15991] = "INVTYPE_2HWEAPON",
  [15992] = "INVTYPE_SHIELD",
  [15993] = "INVTYPE_HOLDABLE",
  [15994] = "INVTYPE_2HWEAPON",
}

local WORN = { [16] = TOMAHAWK, [17] = SHIELD }
local WORN_IDS = { [16] = 15230, [17] = 15482 }
local PLAYER_CLASS = { display = "Warrior", token = "WARRIOR", id = 1 }
local PLAYER_LEVEL = 25
local SPEC_NAME = "Protection"
local SPEC_ROLE = "TANK"

function GetInventoryItemLink(unit, slot)
  if unit == "player" then return WORN[slot] end
  return nil
end
function GetInventoryItemID(unit, slot)
  if unit == "player" then return WORN_IDS[slot] end
  return nil
end
function UnitClass(unit)
  if unit == "player" then return PLAYER_CLASS.display, PLAYER_CLASS.token, PLAYER_CLASS.id end
end
function UnitLevel(unit)
  if unit == "player" then return PLAYER_LEVEL end
end
function UnitName(unit)
  if unit == "player" then return "Aldric" end
end

C_SpecializationInfo = {
  GetSpecialization = function() return 3 end,
  GetSpecializationInfo = function() return 73, SPEC_NAME, "", nil, SPEC_ROLE end,
}
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, TOKEN[id], 0, 14, 4
  end,
  GetItemInfo = function(l)
    local lines = LINES[l]
    local id = l and tonumber(l:match("item:(%d+)")) or nil
    return lines and lines[1] or nil, l, 2, PLAYER_LEVEL, 1, "Weapon", "Misc",
      1, id and TOKEN[id] or nil, nil, 500
  end,
}
C_PlayerInfo = { CanUseItem = function() return true end }

local BAG_ITEM = { hyperlink = MAUL, itemID = 15249 }
C_Container = {
  GetContainerNumSlots = function(b) return b == 0 and 1 or 0 end,
  GetContainerItemInfo = function(b, s) return (b == 0 and s == 1) and BAG_ITEM or nil end,
}
C_TooltipInfo = {
  GetHyperlink = function(l) return LINES[l] and { lines = LINES[l] } or nil end,
}

local function loadFile(path, ...)
  local chunk, err = loadfile(path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return nil end
  local ok, res = pcall(chunk, ...)
  check(ok, "exec " .. path .. ": " .. tostring(res))
  return ok and res or nil
end

for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua", "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua",
}) do
  loadFile(TOUCH .. name, "MightiePack", pkg)
end

for _, name in ipairs({
  "Physical.lua", "Caster.lua", "Healer.lua", "Tank.lua", "Threat.lua",
  "TankAuthority.lua", "HealerAuthority.lua", "CasterAuthority.lua",
  "PhysicalAuthority.lua", "BestSet.lua",
}) do
  loadFile(MODELS .. name, "MightiePack", pkg)
end

loadFile(PROOF .. "Core.lua", "MightiePack", pkg)

local CA = _G.ChestAdvisor
local V = _G.Verdict
local GAPI = _G.GearAPI
local BS = pkg.Models.BestSet
local PI = pkg.ProofInspector

check(type(CA) == "table" and type(V) == "table", "vendored modules loaded")
check(type(BS) == "table", "BestSet loaded")
check(type(PI) == "table", "ProofInspector loaded")
CA.Enable()

local TOTALS = {
  level = 25,
  stats = { Strength = 45, Stamina = 50, Agility = 30, Intellect = 35, Spirit = 30, Armor = 1200 },
}
CA._totals = function()
  local t = {}
  for k, v in pairs(TOTALS) do t[k] = v end
  return t
end

local function scanOne(candLink, candID)
  BAG_ITEM = { hyperlink = candLink, itemID = candID }
  CA._invalidateJudgements("shield guard spec")
  local rows = CA.scan()
  return type(rows) == "table" and rows[candLink] or nil
end

local function judgeQuestOne(candLink, candID)
  local spec = CA.buildSpec()
  local offSpec = CA.readOffHandSpec()
  return CA._judgeQuestReward(candLink, TOKEN[candID], candID, spec, WORN, offSpec,
    TOKEN[WORN_IDS[16]], TOKEN[WORN_IDS[17]])
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 1. Seam unit checks: w0Meta 5th return (INVTYPE_SHIELD only)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local _, failS, _, notesS, metaS = CA._twoHandCombinedWorn(
    true, LINES[TOMAHAWK], true, LINES[SHIELD], "INVTYPE_SHIELD")
  check(failS == nil, "seam: shield succeeds")
  check(type(notesS) == "table" and notesS[1] == OLD_NOTE_FULL,
    "seam: existing 4th-return note stays byte-identical (got " .. tostring(notesS and notesS[1]) .. ")")
  check(type(metaS) == "table" and metaS.shieldSetAside == true,
    "seam: 5th return sets shieldSetAside = true for INVTYPE_SHIELD")
  check(type(metaS) == "table" and type(metaS.setAsideLines) == "table"
    and #metaS.setAsideLines == 2 and metaS.setAsideLines[1] == "207 Armor"
    and metaS.setAsideLines[2] == "4 Block",
    "seam: metaS.setAsideLines carries exact shield Armor/Block lines")

  local _, failH, _, _, metaH = CA._twoHandCombinedWorn(
    true, LINES[TOMAHAWK], true, LINES[HOLDABLE_OH], "INVTYPE_HOLDABLE")
  check(failH == nil and metaH == nil,
    "seam: INVTYPE_HOLDABLE returns nil w0Meta (not a proven shield)")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 2. Exact live pair under Warrior Protection (talents + all postures/contexts)
-- ═══════════════════════════════════════════════════════════════════════════════
for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
  for _, specPick in ipairs({ "auto", "prot", "prot_defensive", "prot_offensive" }) do
    ChestAdvisorDB.context = ctx
    CA.setGearFor(specPick)
    local tag = ("Warrior[%s/%s]"):format(specPick, ctx)

    local row = scanOne(MAUL, 15249)
    check(type(row) == "table" and row.verdict == "TRADE_OFF",
      tag .. " bag: verdict capped at TRADE_OFF (got " .. tostring(row and row.verdict) .. ")")
    check(contains(row and row.reason, MERGED_FULL),
      tag .. " bag: merged reason verbatim present (got " .. tostring(row and row.reason) .. ")")
    check(not contains(row and row.reason, "(the off-hand's"),
      tag .. " bag: old set-aside note absent (no duplication)")
    check(CA._markKind(MAUL) == nil,
      tag .. " bag: no upgrade arrow mark emitted")
    check(GAPI.IsUpgrade(MAUL) == false,
      tag .. " GearAPI: IsUpgrade == false")
    check(CA.tooltipUI.wordFor(row) == "Not an upgrade",
      tag .. " S4: tooltip wordFor stays 'Not an upgrade' (got " .. tostring(CA.tooltipUI.wordFor(row)) .. ")")
    local rtHead = CA.tooltipUI.rowText(row)
    check(contains(rtHead, MERGED_FULL),
      tag .. " UpgradesTab rowText: headline carries merged reason (got " .. tostring(rtHead) .. ")")
    local tipLines = CA.tooltipLines(row)
    local tipText = type(tipLines) == "table" and tipLines[1] and tipLines[1].text or nil
    check(contains(tipText, "Not an upgrade") and contains(tipText, MERGED_FULL)
      and not contains(tipText, "(the off-hand's"),
      tag .. " bag tooltipLines: renders S4 word + verbatim merged reason, no old note (got "
        .. tostring(tipText) .. ")")

    local qv, qr, qrow = judgeQuestOne(MAUL, 15249)
    check(qv == "TRADE_OFF",
      tag .. " quest: verdict capped at TRADE_OFF (got " .. tostring(qv) .. ")")
    check(contains(qr, MERGED_FULL),
      tag .. " quest: merged reason verbatim present (got " .. tostring(qr) .. ")")
    check(not contains(qr, "(the off-hand's"),
      tag .. " quest: old set-aside note absent (no duplication)")
    check(qrow and qrow.shieldGiveUp == true and qrow.tradeOffText == MERGED_FULL,
      tag .. " quest: qrow carries shieldGiveUp=true and tradeOffText")
    local qw = CA.tooltipUI.weighted(qrow)
    check(qw and qw.word == "Not an upgrade" and contains(qw.head, MERGED_FULL),
      tag .. " quest tooltip: weighted head carries merged reason with S4 word (got "
        .. tostring(qw and qw.head) .. ")")

    local snap = CA._inspectPair(MAUL)
    check(type(snap) == "table" and snap.verdict == "TRADE_OFF",
      tag .. " inspectPair: verdict capped at TRADE_OFF (got " .. tostring(snap and snap.verdict) .. ")")
    check(contains(snap and snap.reason, MERGED_FULL),
      tag .. " inspectPair: merged reason verbatim present")
    check(not contains(snap and snap.reason, "(the off-hand's"),
      tag .. " inspectPair: old set-aside note absent")
    check(snap and snap.w0Notes == nil,
      tag .. " inspectPair: w0Notes suppressed (no duplicate in ProofInspector rules)")
    if type(PI.BuildProof) == "function" then
      local proof = PI.BuildProof(snap)
      check(proof and proof.verdictWord == "Trade-off",
        tag .. " ProofInspector: verdictWord == 'Trade-off' (got " .. tostring(proof and proof.verdictWord) .. ")")
      if proof and proof.ladder and type(proof.ladder.rules) == "table" then
        local rulesStr = table.concat(proof.ladder.rules, " | ")
        check(not contains(rulesStr, "(the off-hand's"),
          tag .. " ProofInspector: old set-aside note absent from ladder.rules")
      end
    end
  end
end

-- Single set-aside line (Armor only, no Block line)
do
  WORN = { [16] = TOMAHAWK, [17] = ARMOR_ONLY_SHIELD }
  WORN_IDS = { [16] = 15230, [17] = 15992 }
  ChestAdvisorDB.context = "leveling"
  CA.setGearFor("auto")
  local row = scanOne(MAUL, 15249)
  check(row and row.verdict == "TRADE_OFF", "single-line shield: capped at TRADE_OFF")
  check(contains(row and row.reason, MERGED_SINGLE),
    "single-line shield: merged reason has single line (got " .. tostring(row and row.reason) .. ")")
  check(not contains(row and row.reason, ": 207 Armor and "),
    "single-line shield: no ' and ' join after ': 207 Armor'")
  check(type(row) == "table" and type(row.reason) == "string"
    and row.reason:sub(-#MERGED_SINGLE) == MERGED_SINGLE,
    "single-line shield: reason ends verbatim with single-line merged note (got " .. tostring(row and row.reason) .. ")")
  WORN = { [16] = TOMAHAWK, [17] = SHIELD }
  WORN_IDS = { [16] = 15230, [17] = 15482 }
end

-- Direct Verdict.compareWeapon fallback when clientRole is omitted (weightsKey = "prot")
do
  local specNoCR = {
    class = "WARRIOR", role = "melee", weightsKey = "prot", level = 25,
    context = "leveling", profileSource = "talents",
    order = V.classRoleOrder("WARRIOR", "melee"),
  }
  local side = CA._twoHandCombinedWorn(true, LINES[TOMAHAWK], true, LINES[SHIELD], "INVTYPE_SHIELD")
  local dv, dr, dd = V.compareWeapon(LINES[MAUL], side, true, specNoCR, true, nil, {
    candLoc = "INVTYPE_2HWEAPON",
    shieldSetAside = true,
    setAsideLines = { "207 Armor", "4 Block" },
  }, TOTALS)
  check(dv == "TRADE_OFF" and contains(dr, MERGED_FULL) and dd and dd.shieldGiveUp == true and dd.tradeOffText == MERGED_FULL,
    "direct compareWeapon fallback: weightsKey='prot' without clientRole still caps")
  local rtText = CA.tooltipUI.rowText({ verdict = dv, reason = dr, judgement = dd })
  check(type(rtText) == "string" and contains(rtText, MERGED_FULL),
    "B5-03: rowText emits MERGED_FULL when shieldGiveUp == true (got " .. tostring(rtText) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 3. Control 1 — Arms Warrior (byte-identical UPGRADE + old set-aside note)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  ChestAdvisorDB.context = "leveling"
  CA.setGearFor("arms")
  local row = scanOne(MAUL, 15249)
  check(type(row) == "table" and row.verdict == "UPGRADE",
    "Control 1 (Arms bag): stays UPGRADE (got " .. tostring(row and row.verdict) .. ")")
  check(contains(row and row.reason, OLD_NOTE_FULL),
    "Control 1 (Arms bag): keeps exact existing set-aside note (got " .. tostring(row and row.reason) .. ")")
  check(not contains(row and row.reason, "gives up your shield"),
    "Control 1 (Arms bag): guard does not fire")

  local qv, qr = judgeQuestOne(MAUL, 15249)
  check(qv == "UPGRADE" and contains(qr, OLD_NOTE_FULL) and not contains(qr, "gives up your shield"),
    "Control 1 (Arms quest): stays UPGRADE with existing set-aside note")

  local snap = CA._inspectPair(MAUL)
  check(snap and snap.verdict == "UPGRADE" and contains(snap.reason, OLD_NOTE_FULL)
    and not contains(snap.reason, "gives up your shield"),
    "Control 1 (Arms inspectPair): stays UPGRADE with existing set-aside note")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 4. Control 2 — Weak 2H under Protection stays NOT_UPGRADE (guard inert)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  ChestAdvisorDB.context = "leveling"
  CA.setGearFor("auto")
  local row = scanOne(WEAK_2H, 15991)
  check(type(row) == "table" and row.verdict == "NOT_UPGRADE",
    "Control 2 (weak 2H Prot bag): stays NOT_UPGRADE (got " .. tostring(row and row.verdict) .. ")")
  check(not contains(row and row.reason, "gives up your shield"),
    "Control 2 (weak 2H Prot bag): guard inert")
  check(contains(row and row.reason, OLD_NOTE_FULL),
    "Control 2 (weak 2H Prot bag): retains existing set-aside note")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 5. Control 3 — Prot Paladin pair (caps the same way; Ret unaffected)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  PLAYER_CLASS = { display = "Paladin", token = "PALADIN", id = 2 }
  CA._clearClassCache()
  SPEC_NAME = "Protection"
  SPEC_ROLE = "TANK"
  for _, ctx in ipairs({ "leveling", "dungeon" }) do
    for _, specPick in ipairs({ "auto", "prot", "prot_defensive", "prot_offensive" }) do
      ChestAdvisorDB.context = ctx
      local okSet, setErr = CA.setGearFor(specPick)
      check(okSet == true, ("Paladin setGearFor(%s) ok: %s"):format(specPick, tostring(setErr)))
      local tag = ("Paladin[%s/%s]"):format(specPick, ctx)

      local row = scanOne(PAL_2H, 15994)
      check(type(row) == "table" and row.verdict == "TRADE_OFF",
        tag .. " bag: verdict capped at TRADE_OFF (got " .. tostring(row and row.verdict) .. ")")
      check(row and row.class == "PALADIN",
        tag .. " bag: really judged as PALADIN (got " .. tostring(row and row.class) .. ")")
      check(row and row.judgement and row.judgement.shieldGiveUp == true and row.judgement.tradeOffText == MERGED_FULL,
        tag .. " bag: guard actually fired (judgement.shieldGiveUp=true, tradeOffText=MERGED_FULL)")
      check(contains(row and row.reason, MERGED_FULL) and not contains(row and row.reason, "(the off-hand's"),
        tag .. " bag: merged reason verbatim, no duplication (got " .. tostring(row and row.reason) .. ")")

      local qv, qr, qrow = judgeQuestOne(PAL_2H, 15994)
      check(qv == "TRADE_OFF" and contains(qr, MERGED_FULL) and not contains(qr, "(the off-hand's")
        and qrow and qrow.shieldGiveUp == true and qrow.tradeOffText == MERGED_FULL,
        tag .. " quest: verdict capped with merged reason")

      local snap = CA._inspectPair(PAL_2H)
      check(snap and snap.verdict == "TRADE_OFF" and contains(snap.reason, MERGED_FULL) and snap.w0Notes == nil
        and snap.detail and snap.detail.shieldGiveUp == true and snap.detail.tradeOffText == MERGED_FULL,
        tag .. " inspectPair: verdict capped with merged reason and nil w0Notes")
    end
  end

  -- Retribution control
  SPEC_NAME = "Retribution"
  SPEC_ROLE = "DAMAGER"
  ChestAdvisorDB.context = "leveling"
  local okRet, retErr = CA.setGearFor("ret")
  check(okRet == true, "Paladin setGearFor(ret) ok: " .. tostring(retErr))
  local rrow = scanOne(PAL_2H, 15994)
  check(rrow and rrow.verdict == "UPGRADE" and contains(rrow.reason, OLD_NOTE_FULL)
    and not contains(rrow.reason, "gives up your shield"),
    "Control 3b (Ret Paladin): stays UPGRADE with existing set-aside note (got "
      .. tostring(rrow and rrow.verdict) .. ": " .. tostring(rrow and rrow.reason) .. ")")

  PLAYER_CLASS = { display = "Warrior", token = "WARRIOR", id = 1 }
  CA._clearClassCache()
  SPEC_NAME = "Protection"
  SPEC_ROLE = "TANK"
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 6. Control 4 — Holdable off-hand under Protection (not a proven shield)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  WORN = { [16] = TOMAHAWK, [17] = HOLDABLE_OH }
  WORN_IDS = { [16] = 15230, [17] = 15993 }
  ChestAdvisorDB.context = "leveling"
  CA.setGearFor("auto")
  local row = scanOne(MAUL, 15249)
  check(row and row.verdict == "UPGRADE" and not contains(row.reason, "gives up your shield"),
    "Control 4 (holdable OH Prot): guard does not fire on non-shield off-hand (got "
      .. tostring(row and row.verdict) .. ": " .. tostring(row and row.reason) .. ")")
  WORN = { [16] = TOMAHAWK, [17] = SHIELD }
  WORN_IDS = { [16] = 15230, [17] = 15482 }
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 7. BestSet agreement check (§5): already refuses 2H over 1H+shield for tanks
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local bsMaul = {
    bag = 0, slot = 1, equipLoc = "INVTYPE_2HWEAPON", id = 15249,
    name = "Birchwood Maul of the Bear", link = MAUL, lines = LINES[MAUL],
  }
  local bsTomahawk = {
    equipSlot = 16, equipLoc = "INVTYPE_WEAPON", id = 15230,
    name = "Scalping Tomahawk of the Boar", link = TOMAHAWK, lines = LINES[TOMAHAWK],
  }
  local bsShield = {
    equipSlot = 17, equipLoc = "INVTYPE_SHIELD", id = 15482,
    name = "Infantry Shield of the Channeler", link = SHIELD, lines = LINES[SHIELD],
  }
  local bsWornChest = {
    equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 15499,
    name = "Aldric's Worn Tunic", link = mkLink(15499, "Aldric's Worn Tunic"),
    lines = { "Aldric's Worn Tunic", "Chest  Mail", "120 Armor", "+2 Stamina" },
  }
  local bsBagChest = {
    bag = 0, slot = 2, equipLoc = "INVTYPE_CHEST", id = 15500,
    name = "Aldric's Sturdy Tunic", link = mkLink(15500, "Aldric's Sturdy Tunic"),
    lines = { "Aldric's Sturdy Tunic", "Chest  Mail", "180 Armor", "+8 Stamina", "+4 Strength" },
  }
  local warTotals = {
    level = 25, pool = 0, regenCasting = 0, crit = 5, meleeCrit = 5, hit = 0, haste = 0, hpPerStamina = 15,
    stats = { Strength = 45, Stamina = 50, Agility = 30, Armor = 1200 },
    tank = {
      hpMax = 800, armor = 1200, defense = 125, dodge = 5, parry = 5,
      blockChance = 5, blockValue = 20, hpPerStamina = 15, level = 25, weaponSpeed = 2.2,
    },
    threat = {
      attackPower = 140, weaponDps = 11.8, weaponSpeed = 2.2,
      crit = 5, hit = 0, expertise = 0, blockChance = 5, blockValue = 20,
      strength = 45, agility = 30, level = 25,
    },
  }
  for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
    for _, wk in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
      for _, posture in ipairs({ "survival-first", "balanced", "threat-first" }) do
        local spec = {
          class = "WARRIOR", role = "melee", clientRole = "TANK", weightsKey = wk,
          level = 25, context = ctx, tankPosture = posture,
          order = V.classRoleOrder("WARRIOR", "melee"),
        }
        local res1 = BS.FindBestSet({
          spec = spec, totals = warTotals,
          wornBySlot = { [16] = bsTomahawk, [17] = bsShield },
          bagItems = { bsMaul },
        })
        check(res1.status == "nothing_searchable" and res1.cause == "no_bag_items" and #(res1.swaps or {}) == 0,
          ("BestSet War[%s/%s/%s] 2H alone refused"):format(wk, ctx, posture))

        local res2 = BS.FindBestSet({
          spec = spec, totals = warTotals,
          wornBySlot = { [5] = bsWornChest, [16] = bsTomahawk, [17] = bsShield },
          bagItems = { bsMaul, bsBagChest },
        })
        local swapsWeapon = false
        for _, sw in ipairs(res2.swaps or {}) do
          if sw.equipSlot == 16 or sw.equipSlot == 17 then swapsWeapon = true end
        end
        check(res2.status == "proposal" and not swapsWeapon,
          ("BestSet War[%s/%s/%s] chest upgrade ignores 2H"):format(wk, ctx, posture))
      end
    end
  end

  local palTotals = {
    level = 25, pool = 900, regenCasting = 8, crit = 5, meleeCrit = 5, hit = 0, haste = 0, hpPerStamina = 15,
    bonusDamage = 20, bonusHealing = 20,
    stats = { Strength = 45, Stamina = 50, Agility = 20, Intellect = 45, Spirit = 35, Armor = 1200 },
    tank = {
      hpMax = 800, armor = 1200, defense = 125, dodge = 5, parry = 5,
      blockChance = 5, blockValue = 20, hpPerStamina = 15, level = 25,
      weaponSpeed = 2.2, spellPower = 20, bonusHealing = 20,
    },
  }
  local palSpec = {
    class = "PALADIN", role = "spell", clientRole = "TANK", weightsKey = "prot",
    level = 25, context = "dungeon", tankPosture = "balanced",
    order = V.classRoleOrder("PALADIN", "spell"),
  }
  local pRes = BS.FindBestSet({
    spec = palSpec, totals = palTotals,
    wornBySlot = { [16] = bsTomahawk, [17] = bsShield },
    bagItems = { bsMaul },
  })
  check(pRes.status == "nothing_searchable" and pRes.cause == "no_bag_items" and #(pRes.swaps or {}) == 0,
    "BestSet Prot Paladin 2H alone refused")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 8. B5-01 — Strong 1H candidate with shieldSetAside=true is NEVER capped
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local strong1H = {
    "Aldric's Stout Waraxe",
    "One-Hand  Axe",
    "28 - 46 Damage  Speed 2.20",
    "(16.8 damage per second)",
    "+5 Strength",
    "+5 Stamina",
  }
  local tankSpec = {
    class = "WARRIOR", role = "melee", clientRole = "TANK", weightsKey = "prot",
    level = 25, context = "leveling", profileSource = "talents",
    order = V.classRoleOrder("WARRIOR", "melee"),
  }
  local side = CA._twoHandCombinedWorn(true, LINES[TOMAHAWK], true, LINES[SHIELD], "INVTYPE_SHIELD")
  for _, candLoc in ipairs({ "INVTYPE_WEAPON", "INVTYPE_WEAPONMAINHAND", false }) do
    local locArg = (candLoc == false) and nil or candLoc
    local label = tostring(locArg)
    local ctx = {
      candLoc = locArg,
      shieldSetAside = true,
      setAsideLines = { "207 Armor", "4 Block" },
    }
    local dv, dr, dd = V.compareWeapon(strong1H, side, true, tankSpec, true, nil, ctx, TOTALS)
    check(dv == "UPGRADE",
      ("B5-01 (candLoc=%s): strong 1H stays UPGRADE (got %s: %s)"):format(label, tostring(dv), tostring(dr)))
    check(not contains(dr, "gives up your shield"),
      ("B5-01 (candLoc=%s): reason does not mention giving up shield (got %s)"):format(label, tostring(dr)))
    check(dd == nil or dd.shieldGiveUp == nil,
      ("B5-01 (candLoc=%s): detail.shieldGiveUp is nil"):format(label))
  end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 9. B5-02 — _judgeKey distinguishes guard ctx & _memoVerdict never leaks
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local tankSpec = {
    class = "WARRIOR", role = "melee", clientRole = "TANK", weightsKey = "prot",
    level = 25, context = "leveling", profileSource = "talents",
    order = V.classRoleOrder("WARRIOR", "melee"),
  }
  local side = CA._twoHandCombinedWorn(true, LINES[TOMAHAWK], true, LINES[SHIELD], "INVTYPE_SHIELD")
  local ctxGuarded = {
    offHand = false, offFilled = true, offLines = LINES[SHIELD],
    candLoc = "INVTYPE_2HWEAPON", shieldSetAside = true,
    setAsideLines = { "207 Armor", "4 Block" },
  }
  local ctxNon2H = {
    offHand = false, offFilled = true, offLines = LINES[SHIELD],
    candLoc = "INVTYPE_WEAPON", shieldSetAside = true,
    setAsideLines = { "207 Armor", "4 Block" },
  }
  local ctxNoFlag = {
    offHand = false, offFilled = true, offLines = LINES[SHIELD],
    candLoc = "INVTYPE_2HWEAPON", shieldSetAside = false,
    setAsideLines = { "207 Armor", "4 Block" },
  }
  local ctxDiffLines = {
    offHand = false, offFilled = true, offLines = LINES[SHIELD],
    candLoc = "INVTYPE_2HWEAPON", shieldSetAside = true,
    setAsideLines = { "207 Armor" },
  }

  local kGuarded   = CA._judgeKey("weapon", MAUL, TOMAHAWK, 16, tankSpec, LINES[MAUL], side, true, ctxGuarded)
  local kNil       = CA._judgeKey("weapon", MAUL, TOMAHAWK, 16, tankSpec, LINES[MAUL], side, true, nil)
  local kNon2H     = CA._judgeKey("weapon", MAUL, TOMAHAWK, 16, tankSpec, LINES[MAUL], side, true, ctxNon2H)
  local kNoFlag    = CA._judgeKey("weapon", MAUL, TOMAHAWK, 16, tankSpec, LINES[MAUL], side, true, ctxNoFlag)
  local kDiffLines = CA._judgeKey("weapon", MAUL, TOMAHAWK, 16, tankSpec, LINES[MAUL], side, true, ctxDiffLines)

  check(kGuarded ~= kNil,       "B5-02: _judgeKey differs for ctxGuarded vs nil")
  check(kGuarded ~= kNon2H,     "B5-02: _judgeKey differs for ctxGuarded vs non-2H candLoc")
  check(kGuarded ~= kNoFlag,    "B5-02: _judgeKey differs for ctxGuarded vs shieldSetAside=false")
  check(kGuarded ~= kDiffLines, "B5-02: _judgeKey differs for ctxGuarded vs differing setAsideLines")

  -- Order 1: unguarded -> guarded
  CA._invalidateJudgements("B5-02 order 1")
  local vU1, rU1, dU1 = CA._memoVerdict(kNoFlag, function()
    return V.compareWeapon(LINES[MAUL], side, true, tankSpec, true, nil, ctxNoFlag, TOTALS)
  end)
  local vG1, rG1, dG1 = CA._memoVerdict(kGuarded, function()
    return V.compareWeapon(LINES[MAUL], side, true, tankSpec, true, nil, ctxGuarded, TOTALS)
  end)
  check(vU1 == "UPGRADE" and not contains(rU1, "gives up your shield") and (dU1 == nil or dU1.shieldGiveUp == nil),
    "B5-02 order 1: unguarded returns UPGRADE (got " .. tostring(vU1) .. ")")
  check(vG1 == "TRADE_OFF" and contains(rG1, MERGED_FULL) and dG1 and dG1.shieldGiveUp == true and dG1.tradeOffText == MERGED_FULL,
    "B5-02 order 1: guarded is NOT poisoned by cached unguarded verdict (got " .. tostring(vG1) .. ")")

  -- Order 2: guarded -> unguarded
  CA._invalidateJudgements("B5-02 order 2")
  local vG2, rG2, dG2 = CA._memoVerdict(kGuarded, function()
    return V.compareWeapon(LINES[MAUL], side, true, tankSpec, true, nil, ctxGuarded, TOTALS)
  end)
  local vU2, rU2, dU2 = CA._memoVerdict(kNoFlag, function()
    return V.compareWeapon(LINES[MAUL], side, true, tankSpec, true, nil, ctxNoFlag, TOTALS)
  end)
  check(vG2 == "TRADE_OFF" and contains(rG2, MERGED_FULL) and dG2 and dG2.shieldGiveUp == true and dG2.tradeOffText == MERGED_FULL,
    "B5-02 order 2: guarded returns TRADE_OFF (got " .. tostring(vG2) .. ")")
  check(vU2 == "UPGRADE" and not contains(rU2, "gives up your shield") and (dU2 == nil or dU2.shieldGiveUp == nil),
    "B5-02 order 2: unguarded is NOT poisoned by cached guarded verdict (got " .. tostring(vU2) .. ")")
end

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: shield give-up guard verified across bag, quest, inspectPair, ProofInspector, controls, and BestSet"):format(checks))
