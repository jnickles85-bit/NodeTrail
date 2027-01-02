-- touchstone_s3_tank_authority_rest_spec.lua — card t_548679f5 (S3 tank-rest)
-- and card t_48df0c04 (the five remaining tank keys):
-- THE TANK AUTHORITY for every tank key the two tank models carry —
-- PALADIN / WARRIOR prot, prot_defensive, prot_offensive and DRUID feral_bear,
-- feral_bear_offensive.
--
-- Design: `2026-12-17-s3-tank-rest-design.md` (lena, card t_6468ba77); the
-- decisions D1-D15 and §15.2 AC1-AC12 are the spec. `TankAuthority.OWNED_KEYS`
-- replaces `TA.SPEC_CLASS` / `TA.SPEC_KEY` with one class -> weights-key table
-- `{ PALADIN = { prot, prot_defensive, prot_offensive },
--    WARRIOR = { prot, prot_defensive, prot_offensive },
--    DRUID   = { feral_bear, feral_bear_offensive } }`;
-- the authority reports the spec's OWN key (weightsFor and
-- detail.tankAuthority.weightsKey); the two models, the gate, the clause
-- grammar, the words, the fallback and the panel line are the live S2/S5 code —
-- no new constant, no Tank / Threat / Weights edit. Card t_48df0c04 widens the
-- ownership to the five WARRIOR and DRUID bear keys once both threat sheets
-- (kits prot_warrior and prot_bear) and the AM1 warrior/bear survival zero
-- columns existed (design D1/D9's "until a declared threat sheet exists" is
-- satisfied), and updates the stale scope comments. The remaining classes keep
-- today's ladder: they are pinned unchanged here.
--
-- What this spec pins (§15.3 test plan, sections A-J + K):
--   A. SCOPE (AC1) — TA.OWNED_KEYS (3 classes, 8 pairs), the owns matrix of
--      §4.4, the class-first collision rows, the LEGACY_ORDER_DECIDES control,
--      the cross-class key trap.
--   B. IDENTITY AND PANEL (AC2) — weightsFor / detail weightsKey report the
--      spec's own key for all eight keys, no posture field on weightsFor,
--      weightsLine for all eight (per client class), TA.name / TANK_MODE /
--      DEFAULT_POSTURE literals, no TA.FLOOR.
--   C. THE GATE ROWS (AC3) — the live two axes (Tank.judge TANK_MODE,
--      Threat.judge, Threat.postureVerdict), A2 via Threat.FLOOR only, and the
--      eight gate rows x three postures for both paladin keys (§9.1 literals).
--   D. THE ehWeight SPREAD (AC4) — three paladin keys x five anchors, four
--      decimals; threat identical across keys; prot unchanged from base.
--   E. LEGACY SEAMS (AC5) — suppressed for the owned scope, live for the
--      unowned classes; the WARRIOR legs re-pinned for the widened ownership.
--   F. FALLBACK AND A3 (AC6) — d.tankFallback field set, the ExpertiseRating
--      literal, structural causes with no sentence, control equality.
--   G. WORDS AND TAIL (AC7) — 14/21/16/3 counts at L>=10 (25 zero at L9), the
--      §9.1/S5 tail literals, tail last, threat-priced words dropped.
--   H. POSTURE SWEEP (AC2/AC12) — Sta15 vs SP20 across the three postures for
--      both paladin keys, /up posture strings, buildSpec chosen path carries
--      posture.
--   I. READS AND PURITY (AC10) — Tank.ReadTotals counts, Threat read 0,
--      weightsFor pure, Weights.lua absent still answers.
--   J. CORPUS LEG (AC12) — the paladin 14-fixture set x 3 contexts x both keys
--      plus the WARRIOR (15) and DRUID (14) sets x 3 contexts x their keys;
--      measured answered/fallback/moved counts pinned per key; anchors
--      A1-A5 / B1-B4 (paladin).
--   K. THE FIVE NEW KEYS (card t_48df0c04) — the live pipeline for a warrior
--      and a bear key, gate rows (exact token + clause) for all five, the
--      posture knob, the class-first collision rows (same key name, different
--      class -> different answer), the bear/warrior Intellect tail, the A3
--      fallback rows, and weightsFor purity.
--
-- Run from the repo root: lua5.1 tests/touchstone_s3_tank_authority_rest_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local MODELS = root .. "/MightiePack/Modules/Models/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end
local function near(a, b, eps)
  return type(a) == "number" and type(b) == "number"
    and math.abs(a - b) <= (eps or 1e-9)
end
local function fmt(v, r) return tostring(v) .. " | " .. tostring(r):sub(1, 110) end
local function join(list) return table.concat(list or {}, ",") end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
local chat = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chat[#chat + 1] = m end }
local function freshDB()
  return { gearFor = "auto", context = "dungeon", role = {}, tooltip = { detail = "full" } }
end
ChestAdvisorDB = freshDB()
InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end
function GetInventoryItemID() return nil end
local playerInfo = { name = "Paladin", token = "PALADIN", id = 2 }
local playerLevel = 48
function UnitClass(unit) if unit == "player" then return playerInfo.name, playerInfo.token, playerInfo.id end end
function UnitLevel(unit) if unit == "player" then return playerLevel end end
function UnitName(unit) if unit == "player" then return "Fixturechar" end end
C_Item = {
  GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_SHOULDER", 0, 14, 4 end,
  GetItemInfo = function() return nil end,
  GetItemStats = function() return {} end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function() return nil end }

local TOUCH_FILES = {
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
  "GearAPI.lua",
}

local function loadStack(pkg)
  local function loadFile(path, label)
    local chunk, err = loadfile(path)
    check(chunk ~= nil, "loadfile " .. label .. ": " .. tostring(err))
    if not chunk then return end
    local ok, e = pcall(chunk, "MightiePack", pkg)
    check(ok, "load " .. label .. ": " .. tostring(e))
  end
  for _, name in ipairs(TOUCH_FILES) do loadFile(TOUCH .. name, name) end
  loadFile(MODELS .. "Tank.lua", "Tank.lua")
  loadFile(MODELS .. "Threat.lua", "Threat.lua")
  loadFile(MODELS .. "TankAuthority.lua", "TankAuthority.lua")
  local CA = _G.ChestAdvisor
  if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end
  return CA
end
local pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg
local CA = loadStack(pkg)
local V = _G.Verdict
local T = pkg.Models and pkg.Models.Tank
local TH = pkg.Models and pkg.Models.Threat
local TA = pkg.Models and pkg.Models.TankAuthority
check(type(CA) == "table" and type(V) == "table" and type(V.evaluate) == "function",
  "the shipped stack loads")
check(type(T) == "table" and type(T.judge) == "function", "the Tank model is on pkg.Models")
check(type(TH) == "table" and type(TH.judge) == "function", "the Threat model is on pkg.Models")
check(type(TA) == "table" and type(TA.owns) == "function" and type(TA.decide) == "function",
  "TankAuthority is on pkg.Models")
check(V.tankAuthority == TA, "the authority is published on Verdict.tankAuthority")
if type(CA) ~= "table" or type(V) ~= "table" or type(T) ~= "table" or type(TH) ~= "table"
  or type(TA) ~= "table" then
  print(("touchstone_s3_tank_authority_rest_spec: %d checks, %d failed (cannot continue: a module did not load)")
    :format(checks, failed))
  os.exit(1)
end

-- ── Fixtures ────────────────────────────────────────────────────────────────
-- The S0 §7 reference character scaled by level/47 (the S2 spec fixture).
local function totalsAt(lv)
  local rr = lv / 47
  return { level = lv, pool = 0, regenCasting = 0, crit = 5, haste = 0,
    hpPerStamina = 15, bonusHealing = 200, bonusDamage = 159,
    stats = { Strength = 170, Agility = 75, Stamina = 190, Intellect = 130,
              Spirit = 95, Armor = 3100 },
    tank = { hpMax = 15 * 190 * rr, armor = 3100 * rr, defense = 5 * lv,
             dodge = 75 * rr / (20 * lv / 60), parry = 5, blockChance = 5,
             blockValue = 0.9 * lv, hpPerStamina = 15, level = lv } }
end
local function liveTotals(lv)
  local t = totalsAt(lv)
  t.tank = nil
  return t
end
-- The corpus totals (the design §14 measurement fixture: the Tank snapshot's
-- own spellPower / bonusHealing pools present).
local function corpusTotals(lv)
  local rr = lv / 47
  return { level = lv, pool = 0, regenCasting = 0, crit = 5, haste = 0,
    hpPerStamina = 15, bonusHealing = 200, bonusDamage = 159,
    stats = { Strength = 170, Agility = 75, Stamina = 190, Intellect = 130,
      Spirit = 95, Armor = 3100 },
    tank = { hpMax = 15 * 190 * rr, armor = 3100 * rr, defense = 5 * lv,
      dodge = 75 * rr / (20 * lv / 60), parry = 5, blockChance = 5,
      blockValue = 0.9 * lv, hpPerStamina = 15, level = lv,
      spellPower = 159 * rr, bonusHealing = 200 * rr } }
end

-- Card t_48df0c04: the WARRIOR and DRUID bear threat sheets (kits prot_warrior
-- / prot_bear) price from a `totals.threat` snapshot (attack power, weapon,
-- crit); the paladin sheet reads `totals.tank` / bonusDamage. The harness has
-- no client for T.ReadTotals, so a WARRIOR or DRUID fixture carries the
-- declared reference snapshot at the fixture's own stats (strength 170,
-- agility 75, crit 5 base, the sheet's 50 DPS reference weapon at level, the
-- warrior's 0.9 x level block value and 2.0 s swing, the bear's form AP
-- 2 x strength + 3 x level + 1.5 x level and form crit +6 +3). A PALADIN
-- totals table is left untouched — no `threat` key, so its rows are the same
-- bytes as before.
local function threatFor(class, lv)
  if class == "WARRIOR" then
    return { strength = 170, agility = 75, attackPower = 340,
      weaponDps = 50 * (lv / 60), weaponSpeed = 2.0,
      crit = 5, hit = 0, expertise = 0, blockValue = 0.9 * lv, level = lv }
  elseif class == "DRUID" then
    return { strength = 170, agility = 75,
      attackPower = 2 * 170 + 3 * lv + 1.5 * lv,
      weaponDps = 50 * (lv / 60),
      crit = 5 + (75 / (20 * lv / 60)) + 6 + 3,
      hit = 0, expertise = 0, level = lv }
  end
  return nil
end
local function classTotals(class, lv)
  local t = corpusTotals(lv)
  local th = threatFor(class, lv)
  if th ~= nil then t.threat = th end
  return t
end

local DISPLAY = {
  prot = "Protection (Balanced)",
  prot_defensive = "Protection (Defensive)",
  prot_offensive = "Protection (Offensive)",
}
local function specFor(key, ctx, lv, posture, over)
  key = key or "prot"
  local s = { class = "PALADIN", weightsKey = key, level = lv or 48,
    context = ctx or "dungeon", role = "spell", clientRole = "TANK",
    profileSource = "chosen", name = DISPLAY[key] or key,
    order = V.classRoleOrder("PALADIN", "spell"),
    tankPosture = posture }
  if type(over) == "table" then for k, v in pairs(over) do s[k] = v end end
  return s
end
local function otherSpec(class, key, lv, role, clientRole)
  return { class = class, weightsKey = key, level = lv or 48, context = "dungeon",
    role = role, clientRole = clientRole, profileSource = "talents",
    order = V.classRoleOrder(class, role) }
end

local KHAN = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather", "194 Armor",
  "+12 Agility", "Durability 50 / 50" }
local PADS = { "Berylline Pads", "Soulbound", "Shoulder", "Cloth", "39 Armor",
  "+5 Stamina", "+10 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7.",
  "Durability 48 / 50" }
local CAPE = { "Darktide Cape", "Soulbound", "Back", "28 Armor", "+6 Agility", "+7 Stamina" }
local CLOAK = { "Wild Leather Cloak of the Physician", "Soulbound", "Back", "33 Armor",
  "+9 Stamina", "+5 Intellect",
  "Equip: Increases healing done by up to 8 and damage done by up to 3 for all magical spells and effects.",
  "Requires Level 45" }
local PURE_KHAN = { "Khan's Mantle (pure tank words)", "Soulbound", "Shoulder",
  "Leather", "194 Armor", "+12 Agility" }
local PURE_PADS = { "Berylline Pads (pure tank words)", "Soulbound", "Shoulder",
  "39 Armor", "+5 Stamina" }
local PURE_CAPE = { "Darktide Cape (pure tank words)", "Soulbound", "Back",
  "28 Armor", "+6 Agility", "+7 Stamina" }
local PURE_CLOAK = { "Wild Leather Cloak (pure tank words)", "Soulbound", "Back",
  "33 Armor", "+9 Stamina" }
local RING = { "Iridium Circle of the Bandit", "Binds when equipped", "Finger",
  "+3 Agility", "+7 Stamina", "Equip: +8 Attack Power.", "Requires Level 38" }
local VANA = { "Vanadium Loop of the Knight", "Soulbound", "Finger",
  "+5 Strength", "+9 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 4.",
  "Requires Level 46" }

local STA15 = { "Test Shoulder A", "Plate", "400 Armor", "+15 Stamina" }
local STA5  = { "Test Shoulder B", "Plate", "400 Armor", "+5 Stamina" }
local SP20  = { "Test Shoulder C", "Plate", "400 Armor",
  "Equip: Increases damage and healing done by magical spells and effects by up to 20." }
local STR1  = { "Test Shoulder D", "Plate", "400 Armor", "+1 Strength" }
local DEF8  = { "Test Shoulder Def", "Plate", "400 Armor", "+8 Defense" }
local STA10 = { "Test Shoulder S10", "Plate", "400 Armor", "+10 Stamina" }
local DODGE20 = { "Test Shoulder Dg", "Plate", "400 Armor", "+20 Dodge" }
local STA12   = { "Test Shoulder S12", "Plate", "400 Armor", "+12 Stamina" }
local HIT10   = { "Test Shoulder Hit", "Plate", "400 Armor", "+10 Hit Rating" }
local AGI8    = { "Test Shoulder Agi", "Plate", "400 Armor", "+8 Agility" }
local CRIT10  = { "Test Shoulder Crit", "Plate", "400 Armor", "+10 Crit Rating" }
local STA8    = { "Test Shoulder S8", "Plate", "400 Armor", "+8 Stamina" }
local BCR     = { "Test Shoulder BCR", "Plate", "400 Armor", "+25 Block Rating" }
local STR6    = { "Test Shoulder S6", "Plate", "400 Armor", "+6 Strength" }
local SHIELD_A = { "Test Shield A", "Plate", "Off Hand", "Shield", "1500 Armor", "50 Block", "+5 Stamina" }
local SHIELD_B = { "Test Shield B", "Plate", "Off Hand", "Shield", "1500 Armor", "+12 Stamina" }
local PLAIN   = { "Test Shoulder Plain", "Plate", "400 Armor" }
local INT5    = { "Test Shoulder Int", "Plate", "400 Armor", "+5 Intellect" }
local EXP5    = { "Test Shoulder Exp", "Plate", "400 Armor", "+5 Expertise Rating" }
local SAME5   = { "Test Shoulder Same", "Plate", "400 Armor", "+5 Stamina" }
local SAME5B  = { "Test Shoulder Same B", "Plate", "400 Armor", "+5 Stamina" }

local POSTURES = { "survival-first", "balanced", "threat-first" }

local function eval(cand, eq, spec, slot, totals, api)
  return V.evaluate(cand, eq, spec, api, slot, totals)
end
local function control(cand, eq, spec, slot, totals)
  local saved = V.tankAuthority
  V.tankAuthority = nil
  local bv, br, bd = eval(cand, eq, spec, slot, totals)
  V.tankAuthority = saved
  return bv, br, bd
end
local function tooltipLine(v, r)
  local row = { verdict = v, reason = r }
  local lines = CA.tooltipLines(row)
  local text = type(lines) == "table" and type(lines[1]) == "table" and lines[1].text or ""
  text = tostring(text):gsub("^|c%x%x%x%x%x%x%x%x", ""):gsub("|r$", "")
  return text, CA.tooltipUI.wordFor(row)
end
local function slash(msg)
  chat = {}
  local fn = SlashCmdList.CHESTADVISOR
  local ok, err = pcall(fn, msg)
  check(ok, "/up " .. tostring(msg) .. " ran: " .. tostring(err))
  return table.concat(chat, "\n")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- A. SCOPE (AC1) — TA.OWNED_KEYS, the owns matrix of §4.4
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(type(TA.OWNED_KEYS) == "table", "A. TA.OWNED_KEYS is a table")
  local palKeys = type(TA.OWNED_KEYS) == "table" and TA.OWNED_KEYS.PALADIN
  check(type(palKeys) == "table" and palKeys.prot == true
      and palKeys.prot_defensive == true and palKeys.prot_offensive == true,
    "A. PALADIN owns prot, prot_defensive and prot_offensive")
  -- Card t_48df0c04: the five remaining tank keys joined the ownership table.
  local warKeys = type(TA.OWNED_KEYS) == "table" and TA.OWNED_KEYS.WARRIOR
  check(type(warKeys) == "table" and warKeys.prot == true
      and warKeys.prot_defensive == true and warKeys.prot_offensive == true
      and warKeys.feral_bear == nil and warKeys.feral_bear_offensive == nil
      and warKeys.feral_cat == nil and warKeys.arms == nil,
    "A. WARRIOR owns prot, prot_defensive and prot_offensive (and no other key)")
  local druKeys = type(TA.OWNED_KEYS) == "table" and TA.OWNED_KEYS.DRUID
  check(type(druKeys) == "table" and druKeys.feral_bear == true
      and druKeys.feral_bear_offensive == true
      and druKeys.prot == nil and druKeys.prot_defensive == nil
      and druKeys.prot_offensive == nil and druKeys.feral_cat == nil,
    "A. DRUID owns feral_bear and feral_bear_offensive (and no other key)")
  local classes, total = 0, 0
  if type(TA.OWNED_KEYS) == "table" then
    for _, byClass in pairs(TA.OWNED_KEYS) do
      classes = classes + 1
      for _ in pairs(byClass) do total = total + 1 end
    end
  end
  check(classes == 3, "A. PALADIN, WARRIOR and DRUID are in TA.OWNED_KEYS (got " .. classes .. ")")
  check(total == 8, "A. TA.OWNED_KEYS holds 8 class->key pairs (got " .. total .. ")")
  check(TA.SPEC_CLASS == nil and TA.SPEC_KEY == nil,
    "A. TA.SPEC_CLASS / TA.SPEC_KEY are removed (got "
      .. tostring(TA.SPEC_CLASS) .. "/" .. tostring(TA.SPEC_KEY) .. ")")
  check(TA.FLOOR == nil, "A. no TA.FLOOR constant")

  -- §4.4 owns matrix: class + key pair + string, non-weapon slot word.
  local MATRIX = {
    { "PALADIN", "prot", true },
    { "PALADIN", "prot_defensive", true },
    { "PALADIN", "prot_offensive", true },
    { "WARRIOR", "prot", true },
    { "WARRIOR", "prot_defensive", true },
    { "WARRIOR", "prot_offensive", true },
    { "DRUID", "feral_bear", true },
    { "DRUID", "feral_bear_offensive", true },
    { "PALADIN", "holy", false },
    { "PALADIN", "ret", false },
    { "WARRIOR", "arms", false },
    { "WARRIOR", "fury", false },
    { "DRUID", "feral_cat", false },
    { "DRUID", "balance", false },
    { "DRUID", "resto", false },
    { "MAGE", "fire", false },
  }
  local SLOTS = { { "Shoulder", true }, { "Off Hand", true }, { "Chest", true },
    { "Ranged", false }, { "Off Hand Weapon", false }, { nil, false } }
  for _, row in ipairs(MATRIX) do
    local cls, key, want = row[1], row[2], row[3]
    local sp = { class = cls, weightsKey = key, level = 48, context = "dungeon", role = "spell" }
    for _, sl in ipairs(SLOTS) do
      local got = TA.owns(sp, sl[1])
      local expect = want and sl[2]
      check(got == expect,
        "A. owns(" .. cls .. " " .. key .. ", " .. tostring(sl[1]) .. ") == " .. tostring(expect)
          .. " (got " .. tostring(got) .. ")")
    end
    local wantMh = want and (cls == "PALADIN" or cls == "WARRIOR" or cls == "DRUID")
    check(TA.owns(sp, "Main Hand") == wantMh,
      "A. owns(" .. cls .. " " .. key .. ", Main Hand) == " .. tostring(wantMh)
        .. " (got " .. tostring(TA.owns(sp, "Main Hand")) .. ")")
    check(TA.owns(sp, "MAIN HAND") == wantMh,
      "A. owns(" .. cls .. " " .. key .. ", MAIN HAND) == " .. tostring(wantMh)
        .. " (weapon slots lowercased)")
    local want2H = want and (cls == "DRUID")
    check(TA.owns(sp, "Two-Hand") == want2H,
      "A. owns(" .. cls .. " " .. key .. ", Two-Hand) == " .. tostring(want2H)
        .. " (got " .. tostring(TA.owns(sp, "Two-Hand")) .. ")")
    check(TA.owns(sp, "Ranged") == false,
      "A. owns(" .. cls .. " " .. key .. ", Ranged) == false (weapon slots lowercased)")
    check(TA.owns(sp, 5) == false,
      "A. owns(" .. cls .. " " .. key .. ", 5) == false (a number slot word)")
  end
  check(TA.owns(nil, "Shoulder") == false, "A. owns(nil spec) == false")
  check(TA.owns(5, "Shoulder") == false, "A. owns(number spec) == false")
  -- The class -> key pair, never the key alone (class-first rule): every
  -- collision crosses to false, and the same key name under two classes is two
  -- different profiles (both owned, each by its own class row).
  local COLLIDE = {
    { "DRUID", "prot" }, { "DRUID", "prot_defensive" }, { "DRUID", "prot_offensive" },
    { "WARRIOR", "feral_bear" }, { "WARRIOR", "feral_bear_offensive" },
    { "PALADIN", "feral_bear" }, { "PALADIN", "feral_bear_offensive" },
    { "DRUID", "feral_cat" }, { "MAGE", "prot" }, { "PRIEST", "prot_defensive" },
  }
  for _, pair in ipairs(COLLIDE) do
    local sp = { class = pair[1], weightsKey = pair[2], level = 48, context = "dungeon", role = "melee" }
    check(TA.owns(sp, "Shoulder") == false and TA.owns(sp, "Chest") == false,
      "A. collision: owns(" .. pair[1] .. " " .. pair[2] .. ") == false — class-first rule")
    local tok, clause, det, fb = TA.decide({ Stamina = 15 }, { Stamina = 5 }, sp, totalsAt(48), "Shoulder")
    check(tok == nil and clause == nil and det == nil and fb == nil,
      "A. collision: decide declines " .. pair[1] .. " " .. pair[2] .. " (all nil)")
  end
  check(TA.owns({ class = "WARRIOR", weightsKey = "prot", level = 48 }, "Shoulder") == true
      and TA.owns({ class = "PALADIN", weightsKey = "prot", level = 48 }, "Shoulder") == true
      and TA.owns({ class = "WARRIOR", weightsKey = "prot_defensive", level = 48 }, "Shoulder") == true
      and TA.owns({ class = "PALADIN", weightsKey = "prot_defensive", level = 48 }, "Shoulder") == true,
    "A. the same key name under PALADIN and WARRIOR is owned by each class row (two profiles)")
  -- Weights key resolved through Verdict.weightsKeyFor when the spec has none.
  local bareSpec = { class = "PALADIN", clientRole = "TANK", role = "spell", level = 48 }
  local wk = V.weightsKeyFor(bareSpec)
  check(TA.owns(bareSpec, "Shoulder") == (wk == "prot"),
    "A. a spec without weightsKey resolves through Verdict.weightsKeyFor (got " .. tostring(wk) .. ")")
  local bareWar = { class = "WARRIOR", clientRole = "TANK", role = "melee", level = 48 }
  local wkWar = V.weightsKeyFor(bareWar)
  check(wkWar == "prot" and TA.owns(bareWar, "Shoulder") == true,
    "A. a WARRIOR tank spec without weightsKey resolves to prot and is owned (got " .. tostring(wkWar) .. ")")
  local bareDru = { class = "DRUID", clientRole = "TANK", role = "melee", level = 48 }
  local wkDru = V.weightsKeyFor(bareDru)
  check(wkDru == "feral_bear" and TA.owns(bareDru, "Shoulder") == true,
    "A. a DRUID tank spec without weightsKey resolves to feral_bear and is owned (got " .. tostring(wkDru) .. ")")
  local bareDruDps = { class = "DRUID", clientRole = "DAMAGER", role = "melee", level = 48 }
  check(V.weightsKeyFor(bareDruDps) ~= "feral_bear" and TA.owns(bareDruDps, "Shoulder") == false,
    "A. a DRUID DAMAGER spec never resolves to the bear key and is not owned (got "
      .. tostring(V.weightsKeyFor(bareDruDps)) .. ")")
  local catSpec = { class = "DRUID", weightsKey = "feral_cat", clientRole = "DAMAGER", role = "melee", level = 48 }
  check(TA.owns(catSpec, "Shoulder") == false,
    "A. a DRUID feral_cat spec is not owned (the bear row holds feral_bear and feral_bear_offensive only)")
  -- LEGACY_ORDER_DECIDES switches the scope off for all eight owned keys.
  local ALL8 = {
    { "PALADIN", "prot" }, { "PALADIN", "prot_defensive" }, { "PALADIN", "prot_offensive" },
    { "WARRIOR", "prot" }, { "WARRIOR", "prot_defensive" }, { "WARRIOR", "prot_offensive" },
    { "DRUID", "feral_bear" }, { "DRUID", "feral_bear_offensive" },
  }
  for _, pair in ipairs(ALL8) do
    V.LEGACY_ORDER_DECIDES = true
    local legOwns = TA.owns({ class = pair[1], weightsKey = pair[2], level = 48, context = "dungeon",
      role = "melee" }, "Shoulder")
    V.LEGACY_ORDER_DECIDES = false
    check(legOwns == false,
      "A. owns(" .. pair[1] .. "." .. pair[2] .. ") false while Verdict.LEGACY_ORDER_DECIDES is true")
  end
  -- decide() declines (all four returns nil) for an unowned spec/slot.
  local tok, clause, det, fb = TA.decide({ Stamina = 15 }, { Stamina = 5 },
    { class = "WARRIOR", weightsKey = "arms", level = 48, context = "dungeon", role = "melee" },
    totalsAt(48), "Shoulder")
  check(tok == nil and clause == nil and det == nil and fb == nil,
    "A. decide declines a WARRIOR arms spec (all nil)")
  tok, clause, det, fb = TA.decide({ Stamina = 15 }, { Stamina = 5 },
    { class = "DRUID", weightsKey = "feral_cat", level = 48, context = "dungeon", role = "melee" },
    totalsAt(48), "Shoulder")
  check(tok == nil and clause == nil and det == nil and fb == nil,
    "A. decide declines a DRUID feral_cat spec (all nil)")
  tok, clause, det, fb = TA.decide({ Stamina = 15 }, { Stamina = 5 },
    specFor("prot_defensive", "dungeon", 48), totalsAt(48), "Two-Hand")
  check(tok == nil and clause == nil and det == nil and fb == nil,
    "A. decide declines a weapon slot for an owned key (all nil)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- B. IDENTITY AND PANEL (AC2)
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(TA.name == "tankAuthority", "B. TA.name is tankAuthority (got " .. tostring(TA.name) .. ")")
  check(TA.DEFAULT_POSTURE == "balanced",
    "B. TA.DEFAULT_POSTURE is balanced (got " .. tostring(TA.DEFAULT_POSTURE) .. ")")
  local f = io.open(MODELS .. "TankAuthority.lua", "r")
  local taSrc = f and f:read("*a") or ""
  if f then f:close() end
  check(taSrc:find('TA.name = "tankAuthority"', 1, true) ~= nil, "B. source: TA.name literal")
  check(taSrc:find('TA.DEFAULT_POSTURE = "balanced"', 1, true) ~= nil,
    "B. source: TA.DEFAULT_POSTURE literal")
  check(taSrc:find("TANK_MODE = { am1 = true, unmeasured = true }", 1, true) ~= nil,
    "B. source: TANK_MODE = { am1 = true, unmeasured = true } byte-identical")
  check(taSrc:find("SPEC_CLASS", 1, true) == nil and taSrc:find("SPEC_KEY", 1, true) == nil,
    "B. source: SPEC_CLASS / SPEC_KEY gone")
  check(taSrc:find("FLOOR", 1, true) == nil, "B. source: no FLOOR constant in TankAuthority.lua")
  check(taSrc:find("OWNED_KEYS", 1, true) ~= nil, "B. source: TA.OWNED_KEYS table")

  -- weightsFor reports the spec's own key and sets NO posture field.
  for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
    local w = TA.weightsFor(specFor(key, "dungeon", 48, "balanced"))
    check(type(w) == "table" and w.mode == "bracket" and w.bracket == "45-49"
        and w.level == 48 and w.weightsKey == key,
      "B. weightsFor(" .. key .. "): bracket 45-49, level 48, weightsKey " .. key
        .. " (got " .. tostring(w and w.weightsKey) .. ")")
    local postureFields, fields = 0, 0
    if type(w) == "table" then
      for k in pairs(w) do
        fields = fields + 1
        if k == "posture" then postureFields = postureFields + 1 end
      end
    end
    check(postureFields == 0, "B. weightsFor(" .. key .. ") sets no posture field")
    check(fields == 4, "B. weightsFor(" .. key .. ") has the four fields (got " .. fields .. ")")
  end
  -- detail.tankAuthority.weightsKey is the spec's own key for all three keys.
  for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
    local tok, clause, det = TA.decide(V.statTable(RING, "candidate"), V.statTable(VANA, "worn"),
      specFor(key, "dungeon", 49, "balanced"), totalsAt(49), "Finger")
    local a = type(det) == "table" and det.tankAuthority
    check(tok == "NOT_UPGRADE" and type(a) == "table" and a.weightsKey == key,
      "B. detail.tankAuthority.weightsKey for " .. key .. " = " .. key
        .. " (got " .. tostring(a and a.weightsKey) .. ")")
    check(type(a) == "table" and a.source == "tankAuthority" and a.posture == "balanced"
        and a.upgrade == false and a.verdict == "Not an upgrade" and a.context == "dungeon"
        and type(a.survival) == "table" and type(a.threat) == "table",
      "B. detail.tankAuthority carries the authority record for " .. key)
    -- B3-08 + C1-9 re-pin: RF 1.80x all threat + Shieldsworn 6s HS + free HS proc.
    check(clause == "net loss (survival -0.9% · threat -0.3%)",
      "B. " .. key .. " ring L49 clause (got " .. tostring(clause) .. ")")
  end

  -- weightsLine for all three keys: bracket line + live posture clause.
  local function lineFor(gear, ctx, posture, lv)
    playerLevel = lv or 48
    ChestAdvisorDB = freshDB()
    ChestAdvisorDB.gearFor = gear
    ChestAdvisorDB.context = ctx or "dungeon"
    ChestAdvisorDB.tankPosture = posture
    local ok, line = pcall(CA.weightsLine)
    check(ok, "B. weightsLine(" .. gear .. ") ran: " .. tostring(line))
    return line
  end
  for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
    check(lineFor(key, "dungeon", "balanced", 48)
        == "Weights: level 45-49 · dungeon · posture Balanced",
      "B. weightsLine " .. key .. " L48 dungeon balanced (got "
        .. tostring(lineFor(key, "dungeon", "balanced", 48)) .. ")")
    check(lineFor(key, "dungeon", "threat-first", 48)
        == "Weights: level 45-49 · dungeon · posture Threat-first",
      "B. weightsLine " .. key .. " threat-first (got "
        .. tostring(lineFor(key, "dungeon", "threat-first", 48)) .. ")")
    check(lineFor(key, "raid", "balanced", 48)
        == "Weights: level 45-49 · raid · posture Balanced",
      "B. weightsLine " .. key .. " raid (got "
        .. tostring(lineFor(key, "raid", "balanced", 48)) .. ")")
  end
  -- Card t_48df0c04: the five new owned keys report their OWN key, like the
  -- paladin ones (weightsFor + detail.tankAuthority.weightsKey).
  local NEW5 = {
    { "WARRIOR", "prot" },
    { "WARRIOR", "prot_defensive" },
    { "WARRIOR", "prot_offensive" },
    { "DRUID", "feral_bear" },
    { "DRUID", "feral_bear_offensive" },
  }
  local function newSpec(class, key, ctx, lv, posture)
    return { class = class, weightsKey = key, level = lv or 48, context = ctx or "dungeon",
      role = "melee", clientRole = "TANK", profileSource = "talents",
      order = V.classRoleOrder(class, "melee"), tankPosture = posture }
  end
  for _, pair in ipairs(NEW5) do
    local class, key = pair[1], pair[2]
    local w = TA.weightsFor(newSpec(class, key, "dungeon", 48, "balanced"))
    check(type(w) == "table" and w.mode == "bracket" and w.bracket == "45-49"
        and w.level == 48 and w.weightsKey == key and w.posture == nil,
      "B. weightsFor(" .. class .. "." .. key .. "): bracket 45-49, level 48, own key "
        .. key .. " (got " .. tostring(w and w.weightsKey) .. ")")
    local fields = 0
    if type(w) == "table" then for _ in pairs(w) do fields = fields + 1 end end
    check(fields == 4, "B. weightsFor(" .. class .. "." .. key .. ") has the four fields (got " .. fields .. ")")
    local tok, clause, det = TA.decide(V.statTable(RING, "candidate"), V.statTable(VANA, "worn"),
      newSpec(class, key, "dungeon", 49, "balanced"), classTotals(class, 49), "Finger")
    local a = type(det) == "table" and det.tankAuthority
    check(tok == "NOT_UPGRADE" and type(a) == "table" and a.weightsKey == key
        and a.source == "tankAuthority" and a.posture == "balanced" and a.upgrade == false
        and a.verdict == "Not an upgrade" and a.context == "dungeon"
        and type(a.survival) == "table" and type(a.threat) == "table",
      "B. detail.tankAuthority.weightsKey for " .. class .. "." .. key .. " = " .. key
        .. " (got " .. tostring(a and a.weightsKey) .. ")")
    -- B3-29 re-pin: Bear HotW +20% Stam & Dire Bear 4.6x armor shift ring L49 survival -0.8% -> -1.0%.
    check(clause == (class == "WARRIOR"
        and "net loss (survival -0.8% · threat +0.0%)"
        or "net loss (survival -1.0% · threat +0.1%)"),
      "B. " .. class .. "." .. key .. " ring L49 clause (got " .. tostring(clause) .. ")")
  end
  -- The panel line follows the client class: a WARRIOR prot and a DRUID bear
  -- print the bracket line with the posture clause (one predicate, no class
  -- test in ChestAdvisor), and an unowned key keeps the priority-ladder line.
  local function classLine(cls, token, id, gear, ctx, posture)
    local oldName, oldToken, oldId = playerInfo.name, playerInfo.token, playerInfo.id
    playerInfo.name, playerInfo.token, playerInfo.id = cls, token, id
    if type(CA._clearClassCache) == "function" then CA._clearClassCache() end
    local got = lineFor(gear, ctx, posture, 48)
    playerInfo.name, playerInfo.token, playerInfo.id = oldName, oldToken, oldId
    if type(CA._clearClassCache) == "function" then CA._clearClassCache() end
    return got
  end
  check(classLine("Warrior", "WARRIOR", 1, "prot", "dungeon", "balanced")
      == "Weights: level 45-49 · dungeon · posture Balanced",
    "B. weightsLine WARRIOR prot L48 dungeon balanced (got "
      .. tostring(classLine("Warrior", "WARRIOR", 1, "prot", "dungeon", "balanced")) .. ")")
  check(classLine("Warrior", "WARRIOR", 1, "prot_defensive", "raid", "threat-first")
      == "Weights: level 45-49 · raid · posture Threat-first",
    "B. weightsLine WARRIOR prot_defensive raid threat-first (got "
      .. tostring(classLine("Warrior", "WARRIOR", 1, "prot_defensive", "raid", "threat-first")) .. ")")
  check(classLine("Druid", "DRUID", 11, "feral_bear", "dungeon", "survival-first")
      == "Weights: level 45-49 · dungeon · posture Survival-first",
    "B. weightsLine DRUID feral_bear dungeon survival-first (got "
      .. tostring(classLine("Druid", "DRUID", 11, "feral_bear", "dungeon", "survival-first")) .. ")")
  check(classLine("Druid", "DRUID", 11, "feral_bear_offensive", "dungeon", "balanced")
      == "Weights: level 45-49 · dungeon · posture Balanced",
    "B. weightsLine DRUID feral_bear_offensive dungeon balanced (got "
      .. tostring(classLine("Druid", "DRUID", 11, "feral_bear_offensive", "dungeon", "balanced")) .. ")")
  check(classLine("Warrior", "WARRIOR", 1, "arms", "dungeon", "balanced")
      == "Weights: priority ladder · dungeon",
    "B. weightsLine WARRIOR arms: the ladder (NOT the tank panel line) (got "
      .. tostring(classLine("Warrior", "WARRIOR", 1, "arms", "dungeon", "balanced")) .. ")")
  -- The unowned keys under a tank model still read the priority ladder.
  playerLevel = 48
  ChestAdvisorDB = freshDB()
  local armsSpec = { class = "WARRIOR", weightsKey = "arms", level = 48,
    context = "dungeon", role = "melee", clientRole = "DAMAGER" }
  check(TA.weightsFor(armsSpec) == nil, "B. WARRIOR arms: ladder decides (weightsFor nil)")
  local catSpec = { class = "DRUID", weightsKey = "feral_cat", level = 48,
    context = "dungeon", role = "melee", clientRole = "DAMAGER" }
  check(TA.weightsFor(catSpec) == nil, "B. DRUID feral_cat: ladder decides (weightsFor nil)")
  ChestAdvisorDB = freshDB()
end

-- ═══════════════════════════════════════════════════════════════════════════
-- C. THE GATE ROWS (AC3) — the two axes, A2 via Threat.FLOOR, §9.1 literals
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(TH.FLOOR == 0.005, "C. Threat.FLOOR is 0.005 (got " .. tostring(TH.FLOOR) .. ")")
  check(TA.FLOOR == nil, "C. there is no TA.FLOOR")

  -- The live pipeline: Tank.judge(..., TANK_MODE), Threat.judge(...),
  -- Threat.postureVerdict(posture, survivalAxis, threatAxis, ctx).
  local seen = { tank = {}, threat = {}, gate = {} }
  local origTank, origThreat, origGate = T.judge, TH.judge, TH.postureVerdict
  T.judge = function(...)
    local args = { ... }
    seen.tank[#seen.tank + 1] = args
    return origTank(...)
  end
  TH.judge = function(...)
    local args = { ... }
    seen.threat[#seen.threat + 1] = args
    return origThreat(...)
  end
  TH.postureVerdict = function(...)
    local args = { ... }
    -- resolvePosture probes the alias table with numeric zeros; the real
    -- gate call carries the two axis tables.
    if type(args[2]) == "table" and type(args[3]) == "table" then
      seen.gate[#seen.gate + 1] = args
    end
    return origGate(...)
  end
  local tok, clause, det = TA.decide(V.statTable(STA15, "candidate"), V.statTable(STA5, "worn"),
    specFor("prot_defensive", "dungeon", 48, "balanced"), totalsAt(48), "Shoulder")
  T.judge, TH.judge, TH.postureVerdict = origTank, origThreat, origGate
  check(tok == "UPGRADE" and clause == "survival +5.2% · threat +0.0% (about even)",
    "C. pipeline: the Sta15 vs Sta5 answer (" .. fmt(tok, clause) .. ")")
  check(#seen.tank == 1 and type(seen.tank[1][5]) == "table"
      and seen.tank[1][5].am1 == true and seen.tank[1][5].unmeasured == true,
    "C. survival axis is Tank.judge(cand, eq, spec, totals, TANK_MODE {am1, unmeasured})")
  check(#seen.threat == 1 and seen.threat[1][5] == nil,
    "C. threat axis is Threat.judge(cand, eq, spec, totals) — no mode argument")
  local g = seen.gate[1]
  check(#seen.gate == 1 and g ~= nil and g[1] == "balanced" and g[4] == "dungeon"
      and type(g[2]) == "table" and type(g[2].margin) == "number" and type(g[2].band) == "number"
      and type(g[3]) == "table" and type(g[3].margin) == "number" and type(g[3].band) == "number",
    "C. verdict is Threat.postureVerdict(posture, survival{margin,band}, threat{margin,band}, ctx)")
  local a = type(det) == "table" and det.tankAuthority
  check(type(a) == "table" and type(g) == "table" and type(g[2]) == "table" and type(g[3]) == "table"
      and near(g[2].margin, a.survival.margin, 1e-12)
      and near(g[3].margin, a.threat.margin, 1e-12),
    "C. the gate receives the same margins the detail records")
  -- the authority reads margins/bands, never the judge's own state: the
  -- survival judgeState is recorded, the gate state is what the verdict uses.
  check(type(a) == "table" and type(a.survival) == "table"
      and type(a.survival.judgeState) == "string" and type(a.survival.state) == "string"
      and a.survival.judgeState == "UPGRADE" and a.survival.state == "pos",
    "C. survival.judgeState recorded; the gate state is pos (got "
      .. tostring(type(a) == "table" and a.survival and a.survival.judgeState) .. "/"
      .. tostring(type(a) == "table" and a.survival and a.survival.state) .. ")")

  -- The eight gate rows x three postures for both owned keys: exact token and
  -- exact clause of §9.1 (dungeon L48 unless noted).
  local function row(label, cand, eq, slot, lv, ctx, expect)
    for _, key in ipairs({ "prot_defensive", "prot_offensive" }) do
      for _, posture in ipairs(POSTURES) do
        local want = expect[key][posture]
        local t, cl, d = TA.decide(V.statTable(cand, "candidate"), V.statTable(eq, "worn"),
          specFor(key, ctx, lv, posture), totalsAt(lv), slot)
        check(t == want[1] and cl == want[2],
          "C. " .. label .. " [" .. key .. " / " .. posture .. "]: " .. want[1] .. " | " .. want[2]
            .. " (got " .. fmt(t, cl) .. ")")
        check(t == "UPGRADE" or t == "NOT_UPGRADE",
          "C. " .. label .. " [" .. key .. " / " .. posture .. "]: two tokens only, never TRADE_OFF")
        local da = type(d) == "table" and d.tankAuthority
        check(type(da) == "table" and da.posture == posture and da.weightsKey == key
            and da.context == ctx and da.upgrade == (t == "UPGRADE")
            and da.verdict == (t == "UPGRADE" and "Upgrade" or "Not an upgrade"),
          "C. " .. label .. " [" .. key .. " / " .. posture .. "]: detail posture/key/context/upgrade/verdict")
      end
    end
  end
  local function same(tok, clause) return { [1] = tok, [2] = clause } end
  local function all(tok, clause)
    return { ["survival-first"] = same(tok, clause), ["balanced"] = same(tok, clause),
      ["threat-first"] = same(tok, clause) }
  end

  -- B3-08 + C1-9 re-pin: Paladin threat margins shifted with RF 1.80x all
  -- threat + Shieldsworn 6s HS + free HS proc.
  -- row 1: survival positive, threat positive (BlockRating vs Str, leveling).
  row("row1 sPos+tPos (BlockRating vs Str, leveling)", BCR, STR6, "Shoulder", 48, "leveling", {
    prot_defensive = all("UPGRADE", "survival +0.9% · damage/threat +4.1%"),
    prot_offensive = all("UPGRADE", "survival +1.1% · damage/threat +4.1%"),
  })
  -- row 2: survival positive, threat neutral (Sta15 vs Sta5).
  row("row2 sPos+tNeu (Sta15 vs Sta5)", STA15, STA5, "Shoulder", 48, "dungeon", {
    prot_defensive = all("UPGRADE", "survival +5.2% · threat +0.0% (about even)"),
    prot_offensive = all("UPGRADE", "survival +5.2% · threat +0.0% (about even)"),
  })
  -- row 3 + row 5: Sta15 vs SP20 — survival-first costs clause, balanced /
  -- threat-first veto.
  row("row3/5 sPos+tNeg (Sta15 vs SP20)", STA15, SP20, "Shoulder", 48, "dungeon", {
    prot_defensive = {
      ["survival-first"] = same("UPGRADE", "survival +7.4% · costs threat (-1.7%)"),
      ["balanced"] = same("NOT_UPGRADE", "better on survival (+7.4%), costs threat (-1.7%)"),
      ["threat-first"] = same("NOT_UPGRADE", "better on survival (+7.4%), costs threat (-1.7%)"),
    },
    prot_offensive = {
      ["survival-first"] = same("UPGRADE", "survival +7.4% · costs threat (-1.7%)"),
      ["balanced"] = same("NOT_UPGRADE", "better on survival (+7.4%), costs threat (-1.7%)"),
      ["threat-first"] = same("NOT_UPGRADE", "better on survival (+7.4%), costs threat (-1.7%)"),
    },
  })
  -- row 4: threat-first promotion (BlockRating vs Str, dungeon).
  row("row4 threat-first promotion (BlockRating vs Str)", BCR, STR6, "Shoulder", 48, "dungeon", {
    prot_defensive = {
      ["survival-first"] = same("NOT_UPGRADE", "about even (survival +0.3% · threat +4.2%)"),
      ["balanced"] = same("NOT_UPGRADE", "about even (survival +0.3% · threat +4.2%)"),
      ["threat-first"] = same("UPGRADE", "threat +4.2% · survival about even (+0.3%)"),
    },
    prot_offensive = {
      ["survival-first"] = same("NOT_UPGRADE", "about even (survival +0.4% · threat +4.2%)"),
      ["balanced"] = same("NOT_UPGRADE", "about even (survival +0.4% · threat +4.2%)"),
      ["threat-first"] = same("UPGRADE", "threat +4.2% · survival about even (+0.4%)"),
    },
  })
  -- row 6: threat-first — survival loss, threat gain (Hit10 vs Agi8).
  row("row6 sNeg+tPos (Hit10 vs Agi8)", HIT10, AGI8, "Shoulder", 48, "dungeon", {
    prot_defensive = {
      ["survival-first"] = same("NOT_UPGRADE", "net loss (survival -0.5% · threat +0.7%)"),
      ["balanced"] = same("NOT_UPGRADE", "net loss (survival -0.5% · threat +0.7%)"),
      ["threat-first"] = same("NOT_UPGRADE", "better on threat (+0.7%), costs survival (-0.5%)"),
    },
    prot_offensive = {
      ["survival-first"] = same("NOT_UPGRADE", "net loss (survival -0.6% · threat +0.7%)"),
      ["balanced"] = same("NOT_UPGRADE", "net loss (survival -0.6% · threat +0.7%)"),
      ["threat-first"] = same("NOT_UPGRADE", "better on threat (+0.7%), costs survival (-0.6%)"),
    },
  })
  -- row 7: survival loss (sNeg) — Def8 vs Sta10.
  row("row7 sNeg (Def8 vs Sta10)", DEF8, STA10, "Shoulder", 48, "dungeon", {
    prot_defensive = all("NOT_UPGRADE", "net loss (survival -4.1% · threat +0.3%)"),
    prot_offensive = all("NOT_UPGRADE", "net loss (survival -4.0% · threat +0.3%)"),
  })
  -- row 8: survival about even — Int5 vs plain is about even; Mantle real (sNeu+tNeg) is net loss.
  row("row8 net loss (Mantle real)", KHAN, PADS, "Shoulder", 48, "dungeon", {
    prot_defensive = all("NOT_UPGRADE", "net loss (survival +0.0% · threat -0.3%)"),
    prot_offensive = all("NOT_UPGRADE", "net loss (survival +0.1% · threat -0.3%)"),
  })
  row("row8 about even (Int5 vs plain)", INT5, PLAIN, "Shoulder", 48, "dungeon", {
    prot_defensive = {
      ["survival-first"] = same("NOT_UPGRADE", "about even (survival +0.0% · threat +0.0%)"),
      ["balanced"] = same("NOT_UPGRADE", "about even (survival +0.0% · threat +0.0%)"),
      ["threat-first"] = same("UPGRADE", "threat +0.0% · survival about even (+0.0%)"),
    },
    prot_offensive = {
      ["survival-first"] = same("NOT_UPGRADE", "about even (survival +0.0% · threat +0.0%)"),
      ["balanced"] = same("NOT_UPGRADE", "about even (survival +0.0% · threat +0.0%)"),
      ["threat-first"] = same("UPGRADE", "threat +0.0% · survival about even (+0.0%)"),
    },
  })
end

-- ═══════════════════════════════════════════════════════════════════════════
-- D. THE ehWeight SPREAD (AC4) — three keys x five anchors, four decimals
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- B3-08 + C1-9 re-pin (RF 1.80x all threat + Shieldsworn 6s HS + free HS proc).
  local ANCHORS = {
    { label = "Mantle real, leveling",
      cand = KHAN, eq = PADS, slot = "Shoulder", lv = 48, ctx = "leveling",
      s = { prot = { -0.0126, 0.1808 }, prot_defensive = { -0.0409, 0.1626 },
            prot_offensive = { 0.0158, 0.1989 } },
      t = { -0.3286, 0.0677 } },
    { label = "Mantle real, dungeon",
      cand = KHAN, eq = PADS, slot = "Shoulder", lv = 48, ctx = "dungeon",
      s = { prot = { 0.0422, 0.1482 }, prot_defensive = { 0.0034, 0.1333 },
            prot_offensive = { 0.0811, 0.1631 } },
      t = { -0.3369, 0.0662 } },
    { label = "Cape pure-tank, dungeon",
      cand = PURE_CAPE, eq = PURE_CLOAK, slot = "Back", lv = 48, ctx = "dungeon",
      s = { prot = { -0.6990, 0.0733 }, prot_defensive = { -0.7234, 0.0730 },
            prot_offensive = { -0.6747, 0.0806 } },
      t = { 0.1485, 0.0289 } },
    { label = "Sta15 vs SP20, dungeon",
      cand = STA15, eq = SP20, slot = "Shoulder", lv = 48, ctx = "dungeon",
      s = { prot = { 7.4176, 0.1560 }, prot_defensive = { 7.4489, 0.1404 },
            prot_offensive = { 7.3864, 0.1715 } },
      t = { -1.6958, 0.1235 } },
    { label = "Ring L49, dungeon",
      cand = RING, eq = VANA, slot = "Finger", lv = 49, ctx = "dungeon",
      s = { prot = { -0.8750, 0.0356 }, prot_defensive = { -0.8810, 0.0321 },
            prot_offensive = { -0.8690, 0.0392 } },
      t = { -0.3400, 0.0192 } },
  }
  local EPS = 0.0001
  for _, an in ipairs(ANCHORS) do
    local threatValues
    for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
      local tok, clause, det = TA.decide(V.statTable(an.cand, "candidate"), V.statTable(an.eq, "worn"),
        specFor(key, an.ctx, an.lv, "balanced"), totalsAt(an.lv), an.slot)
      local a = type(det) == "table" and det.tankAuthority
      local s, t = type(a) == "table" and a.survival, type(a) == "table" and a.threat
      check(type(s) == "table" and type(t) == "table",
        "D. " .. an.label .. " [" .. key .. "]: authority detail present")
      if type(s) == "table" and type(t) == "table" then
        local want = an.s[key]
        check(near(s.margin * 100, want[1], EPS) and near(s.band * 100, want[2], EPS),
          "D. " .. an.label .. " [" .. key .. "]: survival margin/band " .. want[1] .. "% / "
            .. want[2] .. "% (got " .. string.format("%+.4f%% / %.4f%%", s.margin * 100, s.band * 100) .. ")")
        check(near(t.margin * 100, an.t[1], EPS) and near(t.band * 100, an.t[2], EPS),
          "D. " .. an.label .. " [" .. key .. "]: threat margin/band " .. an.t[1] .. "% / "
            .. an.t[2] .. "% (got " .. string.format("%+.4f%% / %.4f%%", t.margin * 100, t.band * 100) .. ")")
        if threatValues == nil then threatValues = { t.margin, t.band } end
        check(near(t.margin, threatValues[1], 1e-12) and near(t.band, threatValues[2], 1e-12),
          "D. " .. an.label .. " [" .. key .. "]: threat is identical across the three keys")
      end
    end
  end
  -- prot's survival spread is the base value (unchanged from 4827cc4): the
  -- three keys differ only by ehWeight (0.50 / 0.55 / 0.45).
  check(T.SPEC_PROFILES.PALADIN.prot.ehWeight == 0.50
      and T.SPEC_PROFILES.PALADIN.prot_defensive.ehWeight == 0.55
      and T.SPEC_PROFILES.PALADIN.prot_offensive.ehWeight == 0.45,
    "D. ehWeight 0.50 / 0.55 / 0.45 is the only profile difference")
  local other = { "canParry", "canBlock", "agiPerDodge60", "strPerBV" }
  for _, field in ipairs(other) do
    local p, d, o = T.SPEC_PROFILES.PALADIN.prot, T.SPEC_PROFILES.PALADIN.prot_defensive,
      T.SPEC_PROFILES.PALADIN.prot_offensive
    check(p[field] == d[field] and p[field] == o[field],
      "D. profile field " .. field .. " is identical across the three paladin keys")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- E. LEGACY SEAMS (AC5) — suppressed for the new keys only
-- ═══════════════════════════════════════════════════════════════════════════
do
  local calls = { arbitrate = 0, veto = 0 }
  local origArb, origVeto = V.arbitrateModel, V.modelVetoUpgrade
  V.arbitrateModel = function(...) calls.arbitrate = calls.arbitrate + 1; return origArb(...) end
  V.modelVetoUpgrade = function(...) calls.veto = calls.veto + 1; return origVeto(...) end
  local T48 = totalsAt(48)

  -- prot_defensive, Cape pure-tank, dungeon: at base the ladder answered
  -- UPGRADE with the 4-arg veto seam running; armed it is the authority.
  calls.arbitrate, calls.veto = 0, 0
  local bv, br = control(PURE_CAPE, PURE_CLOAK, specFor("prot_defensive", "dungeon", 48, "balanced"),
    "Back", T48)
  local baseCalls = calls.veto
  calls.arbitrate, calls.veto = 0, 0
  local av, ar, ad = eval(PURE_CAPE, PURE_CLOAK, specFor("prot_defensive", "dungeon", 48, "balanced"),
    "Back", T48)
  check(bv == "UPGRADE" and br:find("^decided by Agility %[Protection %(Defensive%) %(chosen%)%]"),
    "E. prot_defensive Cape pure-tank base: the ladder UPGRADE " .. fmt(bv, br))
  check(baseCalls >= 1, "E. prot_defensive Cape pure-tank base: the 4-arg veto seam ran")
  check(av == "NOT_UPGRADE" and ar == "net loss (survival -0.7% · threat +0.1%)",
    "E. prot_defensive Cape pure-tank armed: the authority answer (" .. fmt(av, ar) .. ")")
  check(calls.arbitrate == 0 and calls.veto == 0,
    "E. prot_defensive Cape pure-tank armed: neither legacy seam ran (arb "
      .. calls.arbitrate .. ", veto " .. calls.veto .. ")")
  check(type(ad) == "table" and type(ad.tankAuthority) == "table" and ad.arbitration == nil
      and ad.upgradeVetoed == nil,
    "E. prot_defensive Cape pure-tank armed: authority record, no arbitration/veto fields")

  -- prot_offensive, same pair: at base the 4-arg arbitrate seam answered
  -- TRADE_OFF ("Dungeon tank survivability: under the band either way ...").
  calls.arbitrate, calls.veto = 0, 0
  local obv, obr = control(PURE_CAPE, PURE_CLOAK, specFor("prot_offensive", "dungeon", 48, "balanced"),
    "Back", T48)
  local obase = calls.arbitrate
  calls.arbitrate, calls.veto = 0, 0
  local oav, oar = eval(PURE_CAPE, PURE_CLOAK, specFor("prot_offensive", "dungeon", 48, "balanced"),
    "Back", T48)
  check(obv == "TRADE_OFF"
      and obr == "Dungeon tank survivability: under the band either way — pick the one you like.",
    "E. prot_offensive Cape pure-tank base: the 4-arg model TRADE_OFF " .. fmt(obv, obr))
  check(obase >= 1, "E. prot_offensive Cape pure-tank base: the 4-arg arbitrate seam ran")
  check(oav == "NOT_UPGRADE" and oar == "net loss (survival -0.7% · threat +0.1%)",
    "E. prot_offensive Cape pure-tank armed: the authority answer (" .. fmt(oav, oar) .. ")")
  check(calls.arbitrate == 0 and calls.veto == 0,
    "E. prot_offensive Cape pure-tank armed: neither legacy seam ran")

  -- A new-key fallback pair: seams suppressed even on the fallback path.
  calls.arbitrate, calls.veto = 0, 0
  local fv, fr = eval(EXP5, PLAIN, specFor("prot_defensive", "dungeon", 48, "balanced"),
    "Shoulder", T48)
  check(fv == "UPGRADE" and calls.arbitrate == 0 and calls.veto == 0,
    "E. prot_defensive ExpertiseRating fallback: ladder, seams suppressed (arb "
      .. calls.arbitrate .. ", veto " .. calls.veto .. ")")

  -- Card t_48df0c04: WARRIOR prot is owned now. The paladin fixture totals
  -- carry no `threat` snapshot (the warrior sheet prices from one), so the
  -- authority falls back structurally (threat/incomplete_totals): the ladder
  -- answers and both legacy seams stay suppressed for the owned scope.
  local warSpec = { class = "WARRIOR", weightsKey = "prot", level = 48, context = "dungeon",
    role = "melee", clientRole = "TANK", profileSource = "talents",
    order = V.classRoleOrder("WARRIOR", "melee") }
  local WSTR = { "WStr", "Plate", "400 Armor", "+15 Strength" }
  local WSTA = { "WSta", "Plate", "400 Armor", "+15 Stamina" }
  calls.arbitrate, calls.veto = 0, 0
  local wv, wr, wd = eval(WSTR, WSTA, warSpec, "Chest", T48)
  check(wv == "TRADE_OFF"
      and wr == "decided by Stamina [Protection (talents)] — +Strength vs −Stamina — the 15 Stamina you'd give up is only 8% of the 190 Stamina you have, and the 15 Strength you'd gain is 9% of the 170 Strength you have, so the top-stat loss does not settle it",
    "E. WARRIOR prot Str vs Sta (paladin totals, no threat snapshot): ladder TRADE_OFF (" .. fmt(wv, wr) .. ")")
  check(calls.arbitrate == 0 and calls.veto == 0,
    "E. WARRIOR prot Str vs Sta armed: neither legacy seam ran (arb "
      .. calls.arbitrate .. ", veto " .. calls.veto .. ")")
  local wf = type(wd) == "table" and wd.tankFallback
  check(type(wd) == "table" and wd.tankAuthority == nil and type(wf) == "table"
      and wf.axis == "threat" and wf.cause == "incomplete_totals" and wf.suffix == false
      and wd.arbitration == nil and wd.veto == nil,
    "E. WARRIOR prot Str vs Sta armed: d.tankFallback threat/incomplete_totals, no seam detail")
  -- With the authority off (control) the 4-arg model answers as at base and
  -- the arbitrate seam runs.
  local savedTA = V.tankAuthority
  V.tankAuthority = nil
  local wbv, wbr, wbd = eval(WSTR, WSTA, warSpec, "Chest", T48)
  V.tankAuthority = savedTA
  check(wbv == "NOT_UPGRADE"
      and wbr == "Dungeon tank survivability: not an upgrade (-7.7%, driven by health).",
    "E. WARRIOR prot Str vs Sta control (authority off): the 4-arg model answers as at base ("
      .. fmt(wbv, wbr) .. ")")
  check(calls.arbitrate >= 1 and type(wbd) == "table" and type(wbd.arbitration) == "table",
    "E. WARRIOR prot Str vs Sta control (authority off): the arbitrate seam ran (arb "
      .. calls.arbitrate .. ")")

  -- Cross-class check: WARRIOR prot_defensive is owned by its own class row
  -- (the same key name as PALADIN prot_defensive, a different profile).
  local warDef = { class = "WARRIOR", weightsKey = "prot_defensive", level = 48,
    context = "dungeon", role = "melee", clientRole = "TANK",
    profileSource = "talents", order = V.classRoleOrder("WARRIOR", "melee") }
  calls.arbitrate, calls.veto = 0, 0
  local wdv, wdr, wdd = eval(WSTR, WSTA, warDef, "Chest", T48)
  check(type(wdd) == "table" and type(wdd.tankFallback) == "table"
      and wdd.tankFallback.axis == "threat" and wdd.tankFallback.cause == "incomplete_totals",
    "E. WARRIOR prot_defensive armed: owned by the WARRIOR row — authority fallback record")
  check(calls.arbitrate == 0 and calls.veto == 0,
    "E. WARRIOR prot_defensive armed: neither legacy seam ran (arb "
      .. calls.arbitrate .. ", veto " .. calls.veto .. ")")
  check(type(wdd) == "table" and wdd.tankAuthority == nil,
    "E. WARRIOR prot_defensive armed: no authority answer on this fixture (incomplete_totals)")

  V.arbitrateModel, V.modelVetoUpgrade = origArb, origVeto
end

-- ═══════════════════════════════════════════════════════════════════════════
-- F. FALLBACK AND A3 (AC6)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local T48 = totalsAt(48)
  local SUFFIX = " — judged by priority — "
  local FIELDS7 = "axis,cause,ignored,posture,suffix,why,word"
  local FIELDS6 = "axis,cause,ignored,posture,suffix,why"
  local function fieldList(t)
    local keys = {}
    for k in pairs(t or {}) do keys[#keys + 1] = k end
    table.sort(keys)
    return join(keys)
  end

  for _, key in ipairs({ "prot_defensive", "prot_offensive" }) do
    local display = key == "prot_defensive" and "Protection (Defensive)" or "Protection (Offensive)"
    local spec = specFor(key, "dungeon", 48, "balanced")
    -- moves_unpriced on the threat axis: the ladder reason + the A3 sentence.
    local bv, br = control(EXP5, PLAIN, spec, "Shoulder", T48)
    local av, ar, ad = eval(EXP5, PLAIN, spec, "Shoulder", T48)
    local PROT_CAVEAT = " — Maxroll (Dec 23, 2026) collapses Protection into a single priority list; this pack keeps three posture ladders (Defensive, Balanced, Offensive)."
    local wantReason = "decided by Expertise (cap status unknown) [" .. display
      .. " (chosen)]" .. PROT_CAVEAT .. " — judged by priority — expertise rating not measured for tanks"
    check(av == bv and bv == "UPGRADE",
      "F. " .. key .. " ExpertiseRating: ladder token unchanged (got " .. tostring(av) .. ")")
    check(ar == wantReason,
      "F. " .. key .. " ExpertiseRating: the §10 literal (got " .. tostring(ar) .. ")")
    check(ar == br .. SUFFIX .. "expertise rating not measured for tanks",
      "F. " .. key .. " ExpertiseRating: the A3 sentence is the only delta from the control")
    local f = type(ad) == "table" and ad.tankFallback
    check(type(f) == "table" and fieldList(f) == FIELDS7,
      "F. " .. key .. " ExpertiseRating: d.tankFallback field set " .. FIELDS7
        .. " (got " .. fieldList(f) .. ")")
    check(type(f) == "table" and f.axis == "threat" and f.word == "ExpertiseRating"
        and f.cause == "moves_unpriced" and f.suffix == true and f.posture == "balanced"
        and type(f.why) == "string" and join(f.ignored) == "ExpertiseRating",
      "F. " .. key .. " ExpertiseRating: axis threat, word ExpertiseRating, moves_unpriced, suffix true, ignored {ExpertiseRating}")

    -- Structural causes: ladder control-equal (token AND reason), no sentence,
    -- cause on the detail, word nil, suffix false.
    local function structural(label, cand, eq, tot, wantCause)
      local bv2, br2 = control(cand, eq, spec, "Shoulder", tot)
      local av2, ar2, ad2 = eval(cand, eq, spec, "Shoulder", tot)
      check(av2 == bv2 and ar2 == br2,
        "F. " .. key .. " " .. label .. ": control-equal (" .. fmt(av2, ar2) .. " vs " .. fmt(bv2, br2) .. ")")
      local f2 = type(ad2) == "table" and ad2.tankFallback
      check(type(f2) == "table" and fieldList(f2) == FIELDS6,
        "F. " .. key .. " " .. label .. ": d.tankFallback field set " .. FIELDS6
          .. " (got " .. fieldList(f2) .. ")")
      check(type(f2) == "table" and f2.cause == wantCause and f2.suffix == false and f2.word == nil
          and f2.posture == "balanced" and type(f2.axis) == "string" and type(f2.why) == "string"
          and type(f2.ignored) == "table",
        "F. " .. key .. " " .. label .. ": cause " .. wantCause .. ", suffix false, word nil (got "
          .. tostring(f2 and f2.cause) .. "/" .. tostring(f2 and tostring(f2.suffix)) .. "/"
          .. tostring(f2 and f2.word) .. ")")
      check(type(ar2) == "string" and ar2:find("judged by priority", 1, true) == nil,
        "F. " .. key .. " " .. label .. ": no A3 sentence")
    end
    structural("no totals", STA15, STA5, nil, "no_totals")
    structural("secret totals", STA15, STA5, { secret = true }, "secret_totals")
    local emptyTank = totalsAt(48); emptyTank.tank = {}
    structural("empty tank snapshot", STA15, STA5, emptyTank, "incomplete_totals")
    structural("no-move pair", SAME5, SAME5B, T48, "moves_nothing")

    -- Weapon words in an armour pair: still refused (A7(d)), the A3 sentence
    -- names the word, driven at decide (the tooltip parser does not reach
    -- the authority for a weapon line).
    for _, word in ipairs({ "WeaponDps", "WeaponSpeed", "WeaponSkill" }) do
      local tok, clause, det, fb = TA.decide({ [word] = 5 }, {}, spec, totalsAt(48), "Shoulder")
      check(tok == nil and clause == nil and det == nil and type(fb) == "table",
        "F. " .. key .. " " .. word .. ": fallback (all priced returns nil)")
      check(fb and fb.axis == "survival" and fb.word == word and fb.cause == "moves_unpriced"
          and fb.suffix == true and fb.posture == "balanced" and join(fb.ignored) == "",
        "F. " .. key .. " " .. word .. ": fallback axis survival, word " .. word
          .. ", moves_unpriced, suffix true, ignored {}")
    end
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- G. WORDS AND TAIL (AC7)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- The 54-word vocabulary (Verdict.KNOWN + WEIGHT_KEYS).
  local f = assert(io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r"))
  local vsrc = f:read("*a"); f:close()
  local block = vsrc:match("local KNOWN = {(.-)\n}")
  local vocabSet = {}
  for w in block:gmatch('%["([%w]+)"%]%s*=%s*true') do vocabSet[w] = true end
  local KEY_WORD = { STR = "Strength", AGI = "Agility", STA = "Stamina", INT = "Intellect",
    SPI = "Spirit", ARMOR = "Armor", BARM = "BonusArmor", BLOCK = "Block", BLC = "BlockChance",
    HIT = "Hit", CRIT = "Crit", AP = "AttackPower", RAP = "RangedAttackPower", MP5 = "MP5",
    HP5 = "HP5", DEF = "Defense", DODGE = "Dodge", PARRY = "Parry", WDN = "WeaponDps",
    FAP = "FeralAttackPower", HEAL = "Healing", SPHOLY = "HolyPower", SPFIRE = "FirePower",
    SPFROST = "FrostPower", SPSHADOW = "ShadowPower", SPNATURE = "NaturePower",
    SPARCANE = "ArcanePower", SPOW = "SpellPower" }
  for _, k in ipairs(V.WEIGHT_KEYS) do if KEY_WORD[k] then vocabSet[KEY_WORD[k]] = true end end
  local vocab = {}
  for w in pairs(vocabSet) do vocab[#vocab + 1] = w end
  table.sort(vocab)
  check(#vocab == 54, "G. the vocabulary is 54 words (got " .. #vocab .. ")")

  local MODE = { am1 = true, unmeasured = true }
  for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
    for _, lv in ipairs({ 48, 9 }) do
      local c = { priced = 0, zero = 0, unmeasured = 0, refused = 0 }
      local spec = specFor(key, "dungeon", lv, "balanced")
      for _, w in ipairs(vocab) do
        local cls = T.wordClass(w, spec, lv, MODE)
        if cls == "priced" then c.priced = c.priced + 1
        elseif cls == "zero" then c.zero = c.zero + 1
        elseif cls == "unmeasured" then c.unmeasured = c.unmeasured + 1
        else c.refused = c.refused + 1 end
      end
      -- Batch A (T-01): Healing -> ZERO_SHIELD; Jan 2, 2027: HP5 -> PRICED_SHIELD -> 14/22/15/3 at L48.
      local wantPriced, wantZero = 14, 22
      if lv < 10 then wantPriced, wantZero = 11, 25 end
      check(c.priced == wantPriced and c.zero == wantZero and c.unmeasured == 15 and c.refused == 3,
        "G. " .. key .. " L" .. lv .. ": " .. wantPriced .. "/" .. wantZero
          .. "/15/3 (got " .. c.priced .. "/" .. c.zero .. "/" .. c.unmeasured .. "/" .. c.refused .. ")")
    end
  end

  -- The tail literals: MP5 is refused by Threat (and ignored by survival) ->
  -- named in the tail; Intellect / Hit / Crit are threat-priced -> dropped.
  for _, key in ipairs({ "prot_defensive", "prot_offensive" }) do
    local tok, clause, det, fb = TA.decide({ MP5 = 5 }, {},
      specFor(key, "dungeon", 48, "balanced"), totalsAt(48), "Shoulder")
    check(tok == "NOT_UPGRADE" and fb == nil
        and clause == "about even (survival +0.0% · threat +0.0%) (MP5 not measured for tanks)",
      "G. " .. key .. " L48 MP5=5: the S5 tail literal (got " .. fmt(tok, clause) .. ")")
    local a = type(det) == "table" and det.tankAuthority
    check(type(a) == "table" and join(a.ignored) == "MP5"
        and a.ignoredNote == "MP5 not measured for tanks",
      "G. " .. key .. " MP5: ignored {MP5}, ignoredNote set")
    local tok2, clause2, det2 = TA.decide({ Intellect = 5 }, {},
      specFor(key, "dungeon", 48, "balanced"), totalsAt(48), "Shoulder")
    check(tok2 == "NOT_UPGRADE"
        and clause2 == "about even (survival +0.0% · threat +0.0%)",
      "G. " .. key .. " L48 Intellect=5: answers, no tail (got " .. fmt(tok2, clause2) .. ")")
    local a2 = type(det2) == "table" and det2.tankAuthority
    check(type(a2) == "table" and #a2.ignored == 0 and a2.ignoredNote == nil,
      "G. " .. key .. " Intellect: threat-priced — dropped from the tail (ignored {}, ignoredNote nil)")
    -- MP5 at L9: refused by survival and threat -> fallback naming MP5.
    local tok9, clause9, det9, fb9 = TA.decide({ MP5 = 5 }, {},
      specFor(key, "dungeon", 9, "balanced"), totalsAt(9), "Shoulder")
    check(tok9 == nil and type(fb9) == "table" and fb9.word == "MP5"
        and fb9.cause == "moves_unpriced" and fb9.suffix == true and join(fb9.ignored) == "MP5",
      "G. " .. key .. " L9 MP5=5: fallback moves_unpriced naming MP5, ignored {MP5}")
  end
  -- Tail order + tail last: Tank.UNMEASURED_ORDER (Spirit before MP5), then the
  -- tail is the very end of the clause.
  local ORDER = T.UNMEASURED_ORDER
  check(type(ORDER) == "table" and #ORDER == 15, "G. Tank.UNMEASURED_ORDER is the 15-word list")
  for _, key in ipairs({ "prot_defensive", "prot_offensive" }) do
    local tok, clause = TA.decide({ MP5 = 5, Spirit = 3 }, {},
      specFor(key, "dungeon", 48, "balanced"), totalsAt(48), "Shoulder")
    local tail = " (Spirit, MP5 not measured for tanks)"
    check(tok == "NOT_UPGRADE" and clause == "about even (survival +0.0% · threat +0.0%)" .. tail,
      "G. " .. key .. " Spirit+MP5: tail in UNMEASURED_ORDER, tail last (got " .. fmt(tok, clause) .. ")")
    check(type(clause) == "string" and clause:sub(-#tail) == tail,
      "G. " .. key .. ": the tail is the end of the clause")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- H. POSTURE SWEEP (AC2 / AC12) — the two knobs stay independent
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- Sta15 vs SP20 across the three postures for both keys.
  local EXPECT = {
    prot_defensive = {
      ["survival-first"] = { "UPGRADE", "survival +7.4% · costs threat (-1.7%)" },
      ["balanced"] = { "NOT_UPGRADE", "better on survival (+7.4%), costs threat (-1.7%)" },
      ["threat-first"] = { "NOT_UPGRADE", "better on survival (+7.4%), costs threat (-1.7%)" },
    },
    prot_offensive = {
      ["survival-first"] = { "UPGRADE", "survival +7.4% · costs threat (-1.7%)" },
      ["balanced"] = { "NOT_UPGRADE", "better on survival (+7.4%), costs threat (-1.7%)" },
      ["threat-first"] = { "NOT_UPGRADE", "better on survival (+7.4%), costs threat (-1.7%)" },
    },
  }
  for _, key in ipairs({ "prot_defensive", "prot_offensive" }) do
    for _, posture in ipairs(POSTURES) do
      local tok, clause, det = TA.decide(V.statTable(STA15, "candidate"), V.statTable(SP20, "worn"),
        specFor(key, "dungeon", 48, posture), totalsAt(48), "Shoulder")
      local want = EXPECT[key][posture]
      check(tok == want[1] and clause == want[2],
        "H. " .. key .. " / " .. posture .. ": " .. want[1] .. " | " .. want[2]
          .. " (got " .. fmt(tok, clause) .. ")")
      local a = type(det) == "table" and det.tankAuthority
      check(type(a) == "table" and a.posture == posture and a.weightsKey == key,
        "H. " .. key .. " / " .. posture .. ": the detail records the requested posture and own key")
    end
  end

  -- /up posture strings unchanged (the S2 contract, read through the shipped
  -- slash command).
  ChestAdvisorDB = freshDB()
  local bare = slash("posture")
  check(bare:find("tank posture is balanced — survival promotes; a decisive threat loss vetoes; threat never promotes"
      .. "  (change with /up posture survival-first||balanced||threat-first)", 1, true) ~= nil,
    "H. /up posture bare prints the word, meaning and change hint (got " .. bare .. ")")
  local set = slash("posture threat-first")
  check(ChestAdvisorDB.tankPosture == "threat-first", "H. /up posture threat-first stores the word")
  check(set:find("tank posture threat-first — balanced's rule plus: a threat gain can promote when survival is not a decisive loss", 1, true) ~= nil,
    "H. /up posture threat-first prints the meaning (got " .. set .. ")")
  local bad = slash("posture heroic")
  check(bad:find("tank posture must be one of: survival-first, balanced, threat-first (got 'heroic'); nothing changed", 1, true) ~= nil,
    "H. an invalid posture word changes nothing (got " .. bad:sub(1, 120) .. ")")
  local usage = slash("posture balanced extra")
  check(usage:find("usage: /up posture <survival-first||balanced||threat-first>", 1, true) ~= nil,
    "H. malformed posture command prints usage (got " .. usage:sub(1, 120) .. ")")
  ChestAdvisorDB = freshDB()
  ChestAdvisorDB.tankPosture = "balanced"

  -- /up spec reaches both keys; the chosen spec carries weightsKey + posture.
  local specDef = slash("spec defensive")
  check(specDef:find("gearing for Protection (Defensive) (chosen)", 1, true) ~= nil,
    "H. /up spec defensive confirms Protection (Defensive) (got " .. specDef .. ")")
  local specOff = slash("spec offensive")
  check(specOff:find("gearing for Protection (Offensive) (chosen)", 1, true) ~= nil,
    "H. /up spec offensive confirms Protection (Offensive) (got " .. specOff .. ")")

  for _, key in ipairs({ "prot_defensive", "prot_offensive" }) do
    ChestAdvisorDB = freshDB()
    ChestAdvisorDB.gearFor = key
    ChestAdvisorDB.tankPosture = "threat-first"
    local sp = CA.buildSpec()
    check(type(sp) == "table" and sp.weightsKey == key and sp.profileSource == "chosen"
        and sp.tankPosture == "threat-first",
      "H. buildSpec chosen " .. key .. ": weightsKey " .. key
        .. ", profileSource chosen, tankPosture threat-first (got "
        .. tostring(sp and sp.weightsKey) .. "/" .. tostring(sp and sp.tankPosture) .. ")")
    check(CA.weightsLine() == "Weights: level 45-49 · dungeon · posture Threat-first",
      "H. weightsLine for chosen " .. key .. " follows the posture (got "
        .. tostring(CA.weightsLine()) .. ")")
    -- /up spec defensive/offensive is the knob; /up posture is the other —
    -- setting the key leaves the posture alone (independent knobs, F4).
    ChestAdvisorDB = freshDB()
    ChestAdvisorDB.tankPosture = "survival-first"
    slash("spec " .. (key == "prot_defensive" and "defensive" or "offensive"))
    local sp2 = CA.buildSpec()
    check(type(sp2) == "table" and sp2.weightsKey == key and sp2.tankPosture == "survival-first",
      "H. /up spec does not change the posture for " .. key)
  end
  ChestAdvisorDB = freshDB()
end

-- ═══════════════════════════════════════════════════════════════════════════
-- I. READS AND PURITY (AC10)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local names = { "UnitHealthMax", "UnitArmor", "UnitDefense", "UnitDefenseSkill",
    "GetDodgeChance", "GetParryChance", "GetBlockChance", "GetShieldBlock",
    "UnitHPPerStamina", "issecretvalue", "GetSpellBonusDamage", "GetSpellBonusHealing" }
  local old = {}
  for _, n in ipairs(names) do old[n] = rawget(_G, n) end
  local oldLevel = _G.UnitLevel
  _G.UnitHealthMax = function() return 3024 end
  _G.UnitArmor = function() return 3537, 4000 end
  _G.UnitDefense = function() return 233, 100 end
  _G.UnitDefenseSkill = function() return 233 end
  _G.UnitLevel = function() return 48 end
  _G.GetDodgeChance = function() return 4.2 end
  _G.GetParryChance = function() return 4.7 end
  _G.GetBlockChance = function() return 4.7 end
  _G.GetShieldBlock = function() return 39 end
  _G.UnitHPPerStamina = function() return 15 end
  _G.issecretvalue = function() return false end
  _G.GetSpellBonusDamage = function() return 95 end
  _G.GetSpellBonusHealing = function() return 129 end

  local count = 0
  local origRead = T.ReadTotals
  T.ReadTotals = function(...) count = count + 1; return origRead(...) end

  for _, key in ipairs({ "prot_defensive", "prot_offensive" }) do
    -- totals already carrying a tank block: zero reads for N calls.
    T._cachedTank = nil
    count = 0
    local T48 = totalsAt(48)
    for i = 1, 3 do
      local v, r, d = eval(STA15, STA5, specFor(key, "dungeon", 48, "balanced"), "Shoulder", T48)
      check(v == "UPGRADE" and type(d) == "table" and type(d.tankAuthority) == "table",
        "I. " .. key .. " leg " .. i .. ": priced from the supplied tank snapshot")
    end
    check(count == 0, "I. " .. key .. " totals.tank present: zero Tank.ReadTotals calls for 3 evaluates (got "
      .. count .. ")")

    -- live-shape totals (no tank block): at most ONE read per epoch.
    T._cachedTank = nil
    count = 0
    local live = liveTotals(48)
    for i = 1, 3 do
      local v, r, d = eval(STA15, STA5, specFor(key, "dungeon", 48, "balanced"), "Shoulder", live)
      check(v == "UPGRADE" and type(d) == "table" and type(d.tankAuthority) == "table",
        "I. " .. key .. " live leg " .. i .. ": priced from one snapshot")
    end
    check(count == 1, "I. " .. key .. " live-shape totals: exactly one Tank.ReadTotals call for 3 evaluates (got "
      .. count .. ")")
    check(type(T._cachedTank) == "table", "I. " .. key .. ": the snapshot is served from Tank._cachedTank")
    count = 0
    local v4 = eval(STA15, STA5, specFor(key, "dungeon", 48, "balanced"), "Shoulder", live)
    check(v4 == "UPGRADE" and count == 0, "I. " .. key .. ": the next pair pays no read (got " .. count .. ")")

    -- Threat triggers no reads: the counter only ever counts Tank.ReadTotals.
    T._cachedTank = nil
    count = 0
    TH.judge(V.statTable(STA15, "candidate"), V.statTable(STA5, "worn"),
      specFor(key, "dungeon", 48, "balanced"), live)
    check(count == 0, "I. " .. key .. ": Threat.judge triggers no Tank.ReadTotals call (got " .. count .. ")")
  end

  -- weightsFor is pure: no totals read, no judge called.
  local readsW, judgesW = 0, 0
  local origThreatJudge = TH.judge
  count = 0
  TH.judge = function(...) judgesW = judgesW + 1; return origThreatJudge(...) end
  for _, key in ipairs({ "prot_defensive", "prot_offensive" }) do
    local w = TA.weightsFor(specFor(key, "dungeon", 48, "balanced"))
    check(type(w) == "table" and w.weightsKey == key,
      "I. weightsFor(" .. key .. ") answers while counting reads/judges")
  end
  TH.judge = origThreatJudge
  checks = checks + 1
  if count ~= 0 or judgesW ~= 0 then
    failed = failed + 1
    io.stderr:write("FAIL: I. weightsFor is pure (reads " .. count .. ", judges " .. judgesW .. ")\n")
  end
  _ = readsW

  -- Weights.lua absent from the VM: decide still answers for both keys and
  -- the authority never calls Verdict.weightsFor.
  local store = rawget(_G, "StatForge")
  local savedTables = type(store) == "table" and store.Weights or nil
  local wcalls = 0
  local origW = V.weightsFor
  V.weightsFor = function(...) wcalls = wcalls + 1; return origW(...) end
  if type(store) == "table" then store.Weights = nil end
  for _, key in ipairs({ "prot_defensive", "prot_offensive" }) do
    local tok, clause = TA.decide(V.statTable(RING, "candidate"), V.statTable(VANA, "worn"),
      specFor(key, "dungeon", 49, "balanced"), totalsAt(49), "Finger")
    check(tok == "NOT_UPGRADE" and clause == "net loss (survival -0.9% · threat -0.3%)",
      "I. " .. key .. ": decide() answers with StatForge.Weights absent (" .. fmt(tok, clause) .. ")")
  end
  if type(store) == "table" then store.Weights = savedTables end
  V.weightsFor = origW
  check(wcalls == 0, "I. weightsFor is never called on the authority path (got " .. wcalls .. ")")

  T.ReadTotals = origRead
  T._cachedTank = nil
  _G.UnitLevel = oldLevel
  for _, n in ipairs(names) do _G[n] = old[n] end
  ChestAdvisorDB = freshDB()
end

-- ═══════════════════════════════════════════════════════════════════════════
-- J. CORPUS LEG (AC12) — the §14 14/15/14 fixtures x 3 contexts x every key
-- ═══════════════════════════════════════════════════════════════════════════
do
  local function plate(name, armor, ...)
    local t = { name, "Soulbound", "Chest", "Plate", armor .. " Armor" }
    for _, l in ipairs({ ... }) do t[#t + 1] = l end
    return t
  end
  local function leather(name, armor, ...)
    local t = { name, "Soulbound", "Chest", "Leather", armor .. " Armor" }
    for _, l in ipairs({ ... }) do t[#t + 1] = l end
    return t
  end
  local function shield(name, armor, ...)
    local t = { name, "Soulbound", "Off Hand", "Shield", armor .. " Armor" }
    for _, l in ipairs({ ... }) do t[#t + 1] = l end
    return t
  end

  local CORPUS = {}
  local function add(label, class, cand, eq, slot, lv)
    CORPUS[#CORPUS + 1] = { id = #CORPUS + 1, label = label, class = class,
      cand = cand, eq = eq, slot = slot, lv = lv }
  end
  -- ── PALADIN: 14 fixtures (design §14) ──
  add("L48 Mantle real (Int)", "PALADIN", KHAN, PADS, "Shoulder", 48)
  add("L48 Cape real (Int)", "PALADIN", CAPE, CLOAK, "Back", 48)
  add("L48 Mantle pure-tank", "PALADIN", PURE_KHAN, PURE_PADS, "Shoulder", 48)
  add("L48 Cape pure-tank", "PALADIN", PURE_CAPE, PURE_CLOAK, "Back", 48)
  add("Ring L47", "PALADIN", RING, VANA, "Finger", 47)
  add("Ring L49", "PALADIN", RING, VANA, "Finger", 49)
  add("Sta15 vs Sta5", "PALADIN", plate("P15", 400, "+15 Stamina"),
    plate("P5", 400, "+5 Stamina"), "Chest", 48)
  add("Sta15 vs SP20", "PALADIN", plate("P15", 400, "+15 Stamina"),
    plate("P20", 400, "Equip: Increases damage and healing done by magical spells and effects by up to 20."),
    "Chest", 48)
  add("Def8 vs Sta10", "PALADIN", plate("PDef", 400, "+8 Defense"),
    plate("PSta", 400, "+10 Stamina"), "Chest", 48)
  add("Dodge20 vs Sta12", "PALADIN", plate("PDg", 400, "+20 Dodge"),
    plate("PSta12", 400, "+12 Stamina"), "Chest", 48)
  add("Hit10 vs Agi8", "PALADIN", plate("PHit", 400, "+10 Hit Rating"),
    plate("PAgi", 400, "+8 Agility"), "Chest", 48)
  add("Crit10 vs Sta8", "PALADIN", plate("PCrit", 400, "+10 Crit Rating"),
    plate("PSta8", 400, "+8 Stamina"), "Chest", 48)
  add("BlockRating vs Str", "PALADIN", plate("PBR", 400, "+25 Block Rating"),
    plate("PStr", 400, "+6 Strength"), "Chest", 48)
  add("Shield Block vs Sta", "PALADIN", shield("ShA", 1500, "50 Block", "+5 Stamina"),
    shield("ShB", 1500, "+12 Stamina"), "Off Hand", 48)
  local PAL_COUNT = #CORPUS

  -- ── WARRIOR: 15 fixtures (unchanged — not owned) ──
  add("W: Str vs Sta (swap)", "WARRIOR", plate("WStr", 400, "+15 Strength"),
    plate("WSta", 400, "+15 Stamina"), "Chest", 48)
  add("W: Str+Sta vs Sta+Agi", "WARRIOR", plate("WA", 420, "+12 Strength", "+10 Stamina"),
    plate("WB", 400, "+8 Agility", "+14 Stamina"), "Chest", 48)
  add("W: Sta15 vs Sta5", "WARRIOR", plate("W15", 400, "+15 Stamina"),
    plate("W5", 400, "+5 Stamina"), "Chest", 48)
  add("W: AP25 vs Sta12+Str4", "WARRIOR", plate("WAP", 400, "Equip: +25 Attack Power."),
    plate("WS", 400, "+12 Stamina", "+4 Strength"), "Chest", 48)
  add("W: Def8 vs Sta10", "WARRIOR", plate("WD", 400, "+8 Defense"),
    plate("WS10", 400, "+10 Stamina"), "Chest", 48)
  add("W: Agi12 vs Sta8", "WARRIOR", plate("WA12", 400, "+12 Agility"),
    plate("WS8", 400, "+8 Stamina"), "Chest", 48)
  add("W: Hit10 vs Agi8", "WARRIOR", plate("WH", 400, "+10 Hit Rating"),
    plate("WA8", 400, "+8 Agility"), "Chest", 48)
  add("W: Crit10 vs Sta8", "WARRIOR", plate("WC", 400, "+10 Crit Rating"),
    plate("WS8b", 400, "+8 Stamina"), "Chest", 48)
  add("W: BlockRating vs Str", "WARRIOR", plate("WBR", 400, "+25 Block Rating"),
    plate("WSt6", 400, "+6 Strength"), "Chest", 48)
  add("W: Parry8 vs Sta10", "WARRIOR", plate("WPar", 400, "+8 Parry"),
    plate("WS10b", 400, "+10 Stamina"), "Chest", 48)
  add("W: Dodge20 vs Sta12", "WARRIOR", plate("WDg", 400, "+20 Dodge"),
    plate("WS12", 400, "+12 Stamina"), "Chest", 48)
  add("W: Shield Block vs Sta", "WARRIOR", shield("WShA", 1500, "50 Block", "+5 Stamina"),
    shield("WShB", 1500, "+12 Stamina"), "Off Hand", 48)
  add("W: Int6 vs Sta5", "WARRIOR", plate("WInt", 400, "+6 Intellect"),
    plate("WS5", 400, "+5 Stamina"), "Chest", 48)
  add("W: SP20 vs Str6", "WARRIOR", plate("WSP", 400,
      "Equip: Increases damage and healing done by magical spells and effects by up to 20."),
    plate("WSt6b", 400, "+6 Strength"), "Chest", 48)
  add("W: BonusArmor vs Agi", "WARRIOR", plate("WBA", 400, "Equip: +150 Bonus Armor."),
    plate("WA8b", 400, "+8 Agility"), "Chest", 48)
  local WAR_COUNT = #CORPUS - PAL_COUNT

  -- ── DRUID: 14 fixtures (unchanged — not owned) ──
  add("B: Sta+Agi vs Sta+Agi (armor)", "DRUID", leather("B1", 240, "+10 Agility", "+10 Stamina"),
    leather("B2", 200, "+8 Agility", "+12 Stamina"), "Chest", 48)
  add("B: Str vs Sta (swap)", "DRUID", leather("BStr", 200, "+15 Strength"),
    leather("BSta", 200, "+15 Stamina"), "Chest", 48)
  add("B: Str+Sta vs Agi+Sta", "DRUID", leather("B3", 208, "+12 Strength", "+10 Stamina"),
    leather("B4", 200, "+8 Agility", "+10 Stamina"), "Chest", 48)
  add("B: Sta15 vs Sta5", "DRUID", leather("B15", 200, "+15 Stamina"),
    leather("B5", 200, "+5 Stamina"), "Chest", 48)
  add("B: AP25 vs Sta12+Agi4", "DRUID", leather("BAP", 200, "Equip: +25 Attack Power."),
    leather("BS", 200, "+12 Stamina", "+4 Agility"), "Chest", 48)
  add("B: Def8 vs Sta10", "DRUID", leather("BD", 200, "+8 Defense"),
    leather("BS10", 200, "+10 Stamina"), "Chest", 48)
  add("B: Agi12 vs Sta8", "DRUID", leather("BA12", 200, "+12 Agility"),
    leather("BS8", 200, "+8 Stamina"), "Chest", 48)
  add("B: Hit10 vs Agi8", "DRUID", leather("BH", 200, "+10 Hit Rating"),
    leather("BA8", 200, "+8 Agility"), "Chest", 48)
  add("B: Crit10 vs Sta8", "DRUID", leather("BC", 200, "+10 Crit Rating"),
    leather("BS8b", 200, "+8 Stamina"), "Chest", 48)
  add("B: Dodge20 vs Sta12", "DRUID", leather("BDg", 200, "+20 Dodge"),
    leather("BS12", 200, "+12 Stamina"), "Chest", 48)
  add("B: Parry8 vs Agi8", "DRUID", leather("BPar", 200, "+8 Parry"),
    leather("BA8b", 200, "+8 Agility"), "Chest", 48)
  add("B: Int6 vs Sta5", "DRUID", leather("BInt", 200, "+6 Intellect"),
    leather("BS5", 200, "+5 Stamina"), "Chest", 48)
  add("B: BonusArmor vs Agi", "DRUID", leather("BBA", 200, "Equip: +150 Bonus Armor."),
    leather("BA8c", 200, "+8 Agility"), "Chest", 48)
  add("B: Block vs Sta (invalid for bear)", "DRUID", leather("BBlk", 200, "+5 Block"),
    leather("BS5b", 200, "+5 Stamina"), "Chest", 48)
  local BEAR_COUNT = #CORPUS - PAL_COUNT - WAR_COUNT
  check(PAL_COUNT == 14 and WAR_COUNT == 15 and BEAR_COUNT == 14,
    "J. corpus fixtures: paladin 14 / warrior 15 / bear 14 (got "
      .. PAL_COUNT .. "/" .. WAR_COUNT .. "/" .. BEAR_COUNT .. ")")

  local KEYS = {
    PALADIN = { "prot", "prot_defensive", "prot_offensive" },
    WARRIOR = { "prot", "prot_defensive", "prot_offensive" },
    DRUID = { "feral_bear", "feral_bear_offensive" },
  }
  local ORDER = { PALADIN = "spell", WARRIOR = "melee", DRUID = "melee" }
  local CTXS = { "leveling", "dungeon", "raid" }
  local function corpusSpec(entry, key, ctx)
    return { class = entry.class, weightsKey = key, level = entry.lv, context = ctx,
      role = ORDER[entry.class], clientRole = "TANK", profileSource = "talents",
      order = V.classRoleOrder(entry.class, ORDER[entry.class]), tankPosture = "balanced" }
  end

  local results = {}   -- key -> entry.id -> ctx -> result
  local rows = {}
  for _, entry in ipairs(CORPUS) do
    for _, key in ipairs(KEYS[entry.class]) do
      results[key] = results[key] or {}
      results[key][entry.id] = results[key][entry.id] or {}
      for _, ctx in ipairs(CTXS) do
        local spec = corpusSpec(entry, key, ctx)
        local tot = classTotals(entry.class, entry.lv)
        local saved = V.tankAuthority
        V.tankAuthority = nil
        local bv, br = V.evaluate(entry.cand, entry.eq, spec, nil, entry.slot, tot)
        V.tankAuthority = saved
        local av, ar, ad = V.evaluate(entry.cand, entry.eq, spec, nil, entry.slot, tot)
        local priced = type(ad) == "table" and type(ad.tankAuthority) == "table"
        local fb = type(ad) == "table" and ad.tankFallback or nil
        local r = { before = bv, beforeReason = br, token = av, reason = ar,
          priced = priced, fb = fb, detail = type(ad) == "table" and ad or nil }
        results[key][entry.id][ctx] = r
        rows[#rows + 1] = { key = entry.class .. "." .. key, entry = entry, ctx = ctx, r = r }
      end
    end
  end

  -- Tally per key: rows / answered / fallback / moved / transitions / per ctx.
  local function tally(key)
    local t = { total = 0, answered = 0, fallback = 0, moved = 0,
      transitions = {}, byCtx = {}, fbCause = {}, movedRows = {} }
    for _, row in ipairs(rows) do
      if row.key == key then
        local r, ctx = row.r, row.ctx
        t.total = t.total + 1
        t.byCtx[ctx] = t.byCtx[ctx] or { total = 0, moved = 0 }
        t.byCtx[ctx].total = t.byCtx[ctx].total + 1
        if r.priced then
          t.answered = t.answered + 1
          if r.token ~= r.before then
            t.moved = t.moved + 1
            t.byCtx[ctx].moved = t.byCtx[ctx].moved + 1
            local tr = tostring(r.before) .. "->" .. tostring(r.token)
            t.transitions[tr] = (t.transitions[tr] or 0) + 1
            t.movedRows[#t.movedRows + 1] = row
          end
        else
          t.fallback = t.fallback + 1
          local cause = r.fb and r.fb.cause or "unknown"
          t.fbCause[cause] = (t.fbCause[cause] or 0) + 1
        end
      end
    end
    return t
  end

  print("")
  print("== TANK-AUTHORITY CORPUS (Lua 5.1; paladin 14 / warrior 15 / bear 14 fixtures x 3 contexts, balanced) ==")
  for _, key in ipairs({ "PALADIN.prot_defensive", "PALADIN.prot_offensive",
    "WARRIOR.prot", "WARRIOR.prot_defensive", "WARRIOR.prot_offensive",
    "DRUID.feral_bear", "DRUID.feral_bear_offensive" }) do
    local t = tally(key)
    local tr = {}
    for k in pairs(t.transitions) do tr[#tr + 1] = k end
    table.sort(tr)
    local parts = {}
    for _, k in ipairs(tr) do parts[#parts + 1] = k .. " " .. t.transitions[k] end
    print(("-- %s: rows %d, answered %d, fallback %d, moved %d (%s)"):format(
      key, t.total, t.answered, t.fallback, t.moved, table.concat(parts, ", ")))
    for _, ctx in ipairs(CTXS) do
      print(("   context %-8s total %d  moved %d"):format(ctx, t.byCtx[ctx].total, t.byCtx[ctx].moved))
    end
    table.sort(t.movedRows, function(a, b)
      if a.entry.id ~= b.entry.id then return a.entry.id < b.entry.id end
      return a.ctx < b.ctx
    end)
    for _, row in ipairs(t.movedRows) do
      print(("   [%s | %s | %s] %s -> %s | %s"):format(row.r.before, row.r.token,
        row.ctx, row.entry.label, row.r.before, row.r.reason))
    end
  end

  -- AC12: the §14 counts for the two paladin keys and the five new keys
  -- (card t_48df0c04). perCtx carries one moved count per context for the
  -- paladin keys (9/9/9) and the measured figure per context for the five.
  -- Re-pinned Batch 2 (Maxroll Dec 2026 leveling; D-08 bear unchanged).
  local WANT = {
    ["PALADIN.prot_defensive"] = { rows = 42, answered = 42, fallback = 0, moved = 27,
      perCtx = { leveling = 9, dungeon = 9, raid = 9 }, trade = 18, up = 9 },
    ["PALADIN.prot_offensive"] = { rows = 42, answered = 42, fallback = 0, moved = 27,
      perCtx = { leveling = 9, dungeon = 9, raid = 9 }, trade = 26, up = 1 },
    ["WARRIOR.prot"] = { rows = 45, answered = 45, fallback = 0, moved = 11,
      perCtx = { leveling = 1, dungeon = 5, raid = 5 }, trade = 11, up = 0 },
    ["WARRIOR.prot_defensive"] = { rows = 45, answered = 45, fallback = 0, moved = 9,
      perCtx = { leveling = 1, dungeon = 4, raid = 4 }, trade = 9, up = 0 },
    ["WARRIOR.prot_offensive"] = { rows = 45, answered = 45, fallback = 0, moved = 9,
      perCtx = { leveling = 1, dungeon = 4, raid = 4 }, trade = 7, up = 2 },
    -- B3-29 re-pin: Dire Bear 4.6x armor & HotW +20% Stam at L48 align 3 pairs with ladder UPGRADE.
    ["DRUID.feral_bear"] = { rows = 42, answered = 42, fallback = 0, moved = 12,
      perCtx = { leveling = 5, dungeon = 6, raid = 1 }, trade = 10, up = 2 },
    ["DRUID.feral_bear_offensive"] = { rows = 42, answered = 42, fallback = 0, moved = 16,
      perCtx = { leveling = 5, dungeon = 6, raid = 5 }, trade = 11, up = 5 },
  }
  for key, want in pairs(WANT) do
    local t = tally(key)
    check(t.total == want.rows and t.answered == want.answered and t.fallback == want.fallback,
      "J. " .. key .. ": " .. want.rows .. "/" .. want.answered .. "/" .. want.fallback
        .. " answered/fallback (got " .. t.total .. "/" .. t.answered .. "/" .. t.fallback .. ")")
    check(t.moved == want.moved,
      "J. " .. key .. ": moved " .. want.moved .. " (got " .. t.moved .. ")")
    check((t.transitions["TRADE_OFF->NOT_UPGRADE"] or 0) == want.trade
        and (t.transitions["UPGRADE->NOT_UPGRADE"] or 0) == want.up,
      "J. " .. key .. ": transitions TRADE_OFF->NOT_UPGRADE " .. want.trade
        .. ", UPGRADE->NOT_UPGRADE " .. want.up)
    for _, ctx in ipairs(CTXS) do
      check(t.byCtx[ctx].moved == want.perCtx[ctx],
        "J. " .. key .. " [" .. ctx .. "]: moved " .. want.perCtx[ctx] .. " (got " .. t.byCtx[ctx].moved .. ")")
    end
  end

  -- Every owned answer uses one of the two tokens, never TRADE_OFF, and its
  -- detail reports the spec's own key.
  for _, row in ipairs(rows) do
    local class, key = string.match(row.key, "^(%u+)%.(.*)$")
    if WANT[row.key] ~= nil then
      check(row.r.priced == true and row.r.fb == nil,
        "J. " .. row.key .. " " .. row.entry.label .. " [" .. row.ctx .. "]: the authority answers, no fallback")
      check(row.r.token == "UPGRADE" or row.r.token == "NOT_UPGRADE",
        "J. " .. row.key .. " " .. row.entry.label .. " [" .. row.ctx .. "]: two tokens only (got "
          .. tostring(row.r.token) .. ")")
      local a = type(row.r.detail) == "table" and row.r.detail.tankAuthority
      check(type(a) == "table" and a.weightsKey == key,
        "J. " .. row.key .. " " .. row.entry.label .. ": detail weightsKey is the spec's own key")
      check(type(a) == "table" and a.source == "tankAuthority" and a.context == row.ctx
          and (row.r.detail.tankFallback == nil) and (row.r.detail.arbitration == nil),
        "J. " .. row.key .. " " .. row.entry.label .. " [" .. row.ctx .. "]: authority record, no ladder seam detail")
      _ = class
    end
  end

  -- Helpers for the anchors.
  local function find(label)
    for _, e in ipairs(CORPUS) do if e.label == label then return e end end
    error("no corpus entry " .. label)
  end
  local function res(key, label, ctx)
    local e = find(label)
    return results[key][e.id][ctx or "dungeon"]
  end

  -- A1 — Mantle real, dungeon, prot_defensive: ladder UPGRADE -> authority
  -- NOT_UPGRADE, net loss (+0.0% / -0.5%).
  do
    local r = res("prot_defensive", "L48 Mantle real (Int)", "dungeon")
    check(r.before == "UPGRADE" and r.token == "NOT_UPGRADE"
        and r.reason == "net loss (survival +0.0% · threat -0.3%)",
      "J. A1: prot_defensive Mantle real dungeon UPGRADE -> NOT_UPGRADE | net loss (got "
        .. fmt(r.token, r.reason) .. ")")
    local a = r.detail and r.detail.tankAuthority
    check(type(r.detail) == "table" and r.detail.arbitration == nil and type(a) == "table"
        and join(a.ignored) == "" and a.ignoredNote == nil,
      "J. A1: authority detail, ignored {}, no tail")
  end
  -- A2 — Cape pure-tank, dungeon, prot_defensive.
  do
    local r = res("prot_defensive", "L48 Cape pure-tank", "dungeon")
    check(r.before == "UPGRADE" and r.token == "NOT_UPGRADE"
        and r.reason == "net loss (survival -0.7% · threat +0.1%)",
      "J. A2: prot_defensive Cape pure-tank dungeon UPGRADE -> NOT_UPGRADE | net loss (got "
        .. fmt(r.token, r.reason) .. ")")
  end
  -- A3 — Mantle real, leveling, prot_defensive.
  do
    local r = res("prot_defensive", "L48 Mantle real (Int)", "leveling")
    check(r.before == "TRADE_OFF" and r.token == "NOT_UPGRADE"
        and r.reason == "net loss (survival -0.0% · damage/threat -0.3%)",
      "J. A3: prot_defensive Mantle real leveling TRADE_OFF -> NOT_UPGRADE (got " .. fmt(r.token, r.reason) .. ")")
  end
  -- A4 — Cape pure-tank, leveling, prot_defensive.
  do
    local r = res("prot_defensive", "L48 Cape pure-tank", "leveling")
    check(r.before == "TRADE_OFF" and r.token == "NOT_UPGRADE"
        and r.reason == "net loss (survival -0.7% · damage/threat +0.2%)",
      "J. A4: prot_defensive Cape pure-tank leveling TRADE_OFF -> NOT_UPGRADE (got " .. fmt(r.token, r.reason) .. ")")
  end
  -- A5 — Sta15 vs SP20, dungeon, prot_defensive, balanced.
  do
    local r = res("prot_defensive", "Sta15 vs SP20", "dungeon")
    check(r.before == "TRADE_OFF" and r.token == "NOT_UPGRADE"
        and r.reason == "better on survival (+7.4%), costs threat (-1.7%)",
      "J. A5: prot_defensive Sta15 vs SP20 balanced (got " .. fmt(r.token, r.reason) .. ")")
  end
  -- B1 — Mantle real, dungeon, prot_offensive.
  do
    local r = res("prot_offensive", "L48 Mantle real (Int)", "dungeon")
    check(r.before == "TRADE_OFF" and r.token == "NOT_UPGRADE"
        and r.reason == "net loss (survival +0.1% · threat -0.3%)",
      "J. B1: prot_offensive Mantle real dungeon TRADE_OFF -> NOT_UPGRADE (got " .. fmt(r.token, r.reason) .. ")")
  end
  -- B2 — Cape pure-tank, dungeon, prot_offensive.
  do
    local r = res("prot_offensive", "L48 Cape pure-tank", "dungeon")
    check(r.before == "TRADE_OFF" and r.token == "NOT_UPGRADE"
        and r.reason == "net loss (survival -0.7% · threat +0.1%)",
      "J. B2: prot_offensive Cape pure-tank dungeon (got " .. fmt(r.token, r.reason) .. ")")
  end
  -- B3 — Ring L49, dungeon: the same line the S2 card pinned for prot.
  for _, key in ipairs({ "prot_defensive", "prot_offensive" }) do
    local r = res(key, "Ring L49", "dungeon")
    check(r.before == "TRADE_OFF" and r.token == "NOT_UPGRADE"
        and r.reason == "net loss (survival -0.9% · threat -0.3%)",
      "J. B3: " .. key .. " Ring L49 dungeon TRADE_OFF -> NOT_UPGRADE (got " .. fmt(r.token, r.reason) .. ")")
    check(r.detail and r.detail.arbitration == nil,
      "J. B3: " .. key .. " Ring L49: no arbitration table")
  end
  -- B4 — Sta15 vs SP20, dungeon, prot_offensive: balanced authority answer;
  -- survival-first upgrades it (the posture sweep runs at the decide level
  -- in section H).
  do
    local r = res("prot_offensive", "Sta15 vs SP20", "dungeon")
    check(r.before == "NOT_UPGRADE" and r.token == "NOT_UPGRADE"
        and r.reason == "better on survival (+7.4%), costs threat (-1.7%)",
      "J. B4: prot_offensive Sta15 vs SP20 balanced: NOT_UPGRADE | better on survival (got "
        .. fmt(r.token, r.reason) .. ")")
  end
  -- Per-context anchor rows for A1/A2/A3/A4/B1/B2/B3 across all three contexts.
  do
    local movedCtx = 0
    for _, key in ipairs({ "prot_defensive", "prot_offensive" }) do
      for _, label in ipairs({ "L48 Mantle real (Int)", "L48 Cape pure-tank", "Ring L49" }) do
        for _, ctx in ipairs(CTXS) do
          local r = res(key, label, ctx)
          movedCtx = movedCtx + 1
          check(r.before ~= r.token and r.token == "NOT_UPGRADE",
            "J. anchor " .. key .. " " .. label .. " [" .. ctx .. "]: moved to NOT_UPGRADE (got "
              .. tostring(r.before) .. " -> " .. tostring(r.token) .. ")")
          check(type(r.reason) == "string"
              and (r.reason:find("^about even %(survival ") or r.reason:find("^net loss %(survival ")),
            "J. anchor " .. key .. " " .. label .. " [" .. ctx .. "]: the gate clause (got "
              .. tostring(r.reason) .. ")")
        end
      end
    end
    check(movedCtx == 18, "J. the per-context anchors cover 2 keys x 3 fixtures x 3 contexts (got "
      .. movedCtx .. ")")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- K. THE FIVE NEW KEYS (card t_48df0c04) — WARRIOR prot / prot_defensive /
-- prot_offensive and DRUID feral_bear / feral_bear_offensive
-- ═══════════════════════════════════════════════════════════════════════════
do
  local NEW5 = {
    { "WARRIOR", "prot" },
    { "WARRIOR", "prot_defensive" },
    { "WARRIOR", "prot_offensive" },
    { "DRUID", "feral_bear" },
    { "DRUID", "feral_bear_offensive" },
  }
  local function newSpec(class, key, ctx, lv, posture)
    return { class = class, weightsKey = key, level = lv or 48, context = ctx or "dungeon",
      role = "melee", clientRole = "TANK", profileSource = "talents",
      order = V.classRoleOrder(class, "melee"), tankPosture = posture }
  end
  local WSTR = { "WStr", "Plate", "400 Armor", "+15 Strength" }
  local WSTA = { "WSta", "Plate", "400 Armor", "+15 Stamina" }
  local L_AGI_A = { "Bear A", "Leather", "200 Armor", "+10 Agility", "+10 Stamina" }
  local L_AGI_B = { "Bear B", "Leather", "200 Armor", "+8 Agility", "+12 Stamina" }
  local L_STR = { "Bear Str", "Leather", "200 Armor", "+15 Strength" }
  local L_STA = { "Bear Sta", "Leather", "200 Armor", "+15 Stamina" }

  -- K1. THE LIVE PIPELINE for one warrior key and one bear key: the survival
  -- axis is Tank.judge(..., TANK_MODE), the threat axis is Threat.judge with no
  -- mode, the verdict is Threat.postureVerdict(posture, s, t, ctx) — the same
  -- call shape section C pins for the paladin keys.
  for _, pair in ipairs({ { "WARRIOR", "prot_defensive", STA15, STA5, "Shoulder", "UPGRADE" },
    { "DRUID", "feral_bear", L_STR, L_STA, "Chest", "NOT_UPGRADE" } }) do
    local class, key, cand, eq, slot, wantTok = pair[1], pair[2], pair[3], pair[4], pair[5], pair[6]
    local seen = { tank = {}, threat = {}, gate = {} }
    local origTank, origThreat, origGate = T.judge, TH.judge, TH.postureVerdict
    T.judge = function(...)
      local args = { ... }
      seen.tank[#seen.tank + 1] = args
      return origTank(...)
    end
    TH.judge = function(...)
      local args = { ... }
      seen.threat[#seen.threat + 1] = args
      return origThreat(...)
    end
    TH.postureVerdict = function(...)
      local args = { ... }
      if type(args[2]) == "table" and type(args[3]) == "table" then
        seen.gate[#seen.gate + 1] = args
      end
      return origGate(...)
    end
    local tok, clause, det, fb = TA.decide(V.statTable(cand, "candidate"), V.statTable(eq, "worn"),
      newSpec(class, key, "dungeon", 48, "balanced"), classTotals(class, 48), slot)
    T.judge, TH.judge, TH.postureVerdict = origTank, origThreat, origGate
    check(tok == wantTok and type(fb) ~= "table",
      "K. " .. class .. "." .. key .. ": the authority answers the pair (" .. fmt(tok, clause) .. ")")
    check(#seen.tank == 1 and type(seen.tank[1][5]) == "table"
        and seen.tank[1][5].am1 == true and seen.tank[1][5].unmeasured == true,
      "K. " .. class .. "." .. key .. ": survival axis is Tank.judge(..., TANK_MODE {am1, unmeasured})")
    check(#seen.threat == 1 and seen.threat[1][5] == nil,
      "K. " .. class .. "." .. key .. ": threat axis is Threat.judge(cand, eq, spec, totals) — no mode argument")
    local g = seen.gate[1]
    local a = type(det) == "table" and det.tankAuthority
    check(#seen.gate == 1 and g ~= nil and g[1] == "balanced" and g[4] == "dungeon"
        and type(g[2]) == "table" and type(g[3]) == "table"
        and type(a) == "table" and near(g[2].margin, a.survival.margin, 1e-12)
        and near(g[3].margin, a.threat.margin, 1e-12),
      "K. " .. class .. "." .. key .. ": the gate receives posture, context and the same margins the detail records")
  end

  -- K2. THE GATE ROWS for the five keys (L48 dungeon, balanced, classTotals).
  -- Exact token + exact clause; two tokens only; detail carries the own key.
  local ROWS = {
    { "WARRIOR", "prot", STA15, STA5, "Shoulder", "UPGRADE", "survival +5.2% · threat +0.0% (about even)" },
    { "WARRIOR", "prot_defensive", STA15, STA5, "Shoulder", "UPGRADE", "survival +5.2% · threat +0.0% (about even)" },
    { "WARRIOR", "prot_offensive", STA15, STA5, "Shoulder", "UPGRADE", "survival +5.2% · threat +0.0% (about even)" },
    { "WARRIOR", "prot", WSTR, WSTA, "Chest", "NOT_UPGRADE", "net loss (survival -7.7% · threat +1.4%)" },
    { "WARRIOR", "prot_defensive", WSTR, WSTA, "Chest", "NOT_UPGRADE", "net loss (survival -7.7% · threat +1.4%)" },
    { "WARRIOR", "prot_offensive", WSTR, WSTA, "Chest", "NOT_UPGRADE", "net loss (survival -7.7% · threat +1.4%)" },
    -- ehWeight 0.50 / 0.55 / 0.45: the Def8 vs Sta10 survival loss differs by key.
    { "WARRIOR", "prot", DEF8, STA10, "Shoulder", "NOT_UPGRADE", "net loss (survival -4.1% · threat +0.0%)" },
    { "WARRIOR", "prot_defensive", DEF8, STA10, "Shoulder", "NOT_UPGRADE", "net loss (survival -4.2% · threat +0.0%)" },
    { "WARRIOR", "prot_offensive", DEF8, STA10, "Shoulder", "NOT_UPGRADE", "net loss (survival -4.1% · threat +0.0%)" },
    -- B3-29 re-pin: Bear HotW +20% Stam & Dire Bear 4.6x armor (pre-form Thick Hide).
    { "DRUID", "feral_bear", L_AGI_A, L_AGI_B, "Chest", "NOT_UPGRADE", "net loss (survival -1.1% · threat +0.1%)" },
    { "DRUID", "feral_bear_offensive", L_AGI_A, L_AGI_B, "Chest", "NOT_UPGRADE", "net loss (survival -1.1% · threat +0.1%)" },
    { "DRUID", "feral_bear", L_STR, L_STA, "Chest", "NOT_UPGRADE", "net loss (survival -9.3% · threat +1.9%)" },
    { "DRUID", "feral_bear_offensive", L_STR, L_STA, "Chest", "NOT_UPGRADE", "net loss (survival -9.3% · threat +1.9%)" },
    { "DRUID", "feral_bear", DEF8, STA10, "Shoulder", "NOT_UPGRADE", "net loss (survival -4.1% · threat +0.0%)" },
    { "DRUID", "feral_bear_offensive", DEF8, STA10, "Shoulder", "NOT_UPGRADE", "net loss (survival -4.0% · threat +0.0%)" },
  }
  for _, r in ipairs(ROWS) do
    local class, key, cand, eq, slot, wantTok, wantClause = r[1], r[2], r[3], r[4], r[5], r[6], r[7]
    local tok, clause, det = TA.decide(V.statTable(cand, "candidate"), V.statTable(eq, "worn"),
      newSpec(class, key, "dungeon", 48, "balanced"), classTotals(class, 48), slot)
    local label = class .. "." .. key .. " " .. cand[1] .. " vs " .. eq[1]
    check(tok == wantTok and clause == wantClause,
      "K. " .. label .. ": " .. wantTok .. " | " .. wantClause .. " (got " .. fmt(tok, clause) .. ")")
    check(tok == "UPGRADE" or tok == "NOT_UPGRADE", "K. " .. label .. ": two tokens only, never TRADE_OFF")
    local a = type(det) == "table" and det.tankAuthority
    check(type(a) == "table" and a.weightsKey == key and a.posture == "balanced"
        and a.context == "dungeon" and a.verdict == (wantTok == "UPGRADE" and "Upgrade" or "Not an upgrade"),
      "K. " .. label .. ": detail own key, posture, context, verdict")
  end

  -- K3. THE POSTURE KNOB for the new keys: the same pair through the three
  -- postures; a decisive survival loss is never promoted by threat-first, but
  -- the clause changes (net loss -> better on threat, costs survival).
  local POST_ROWS = {
    { "WARRIOR", "prot", WSTR, WSTA, "Chest", "net loss (survival -7.7% · threat +1.4%)",
      "net loss (survival -7.7% · threat +1.4%)", "better on threat (+1.4%), costs survival (-7.7%)" },
    { "WARRIOR", "prot_defensive", WSTR, WSTA, "Chest", "net loss (survival -7.7% · threat +1.4%)",
      "net loss (survival -7.7% · threat +1.4%)", "better on threat (+1.4%), costs survival (-7.7%)" },
    { "WARRIOR", "prot_offensive", WSTR, WSTA, "Chest", "net loss (survival -7.7% · threat +1.4%)",
      "net loss (survival -7.7% · threat +1.4%)", "better on threat (+1.4%), costs survival (-7.7%)" },
    -- B3-29 re-pin: Bear HotW +20% Stam (-7.7% -> -9.3%).
    { "DRUID", "feral_bear", L_STR, L_STA, "Chest", "net loss (survival -9.3% · threat +1.9%)",
      "net loss (survival -9.3% · threat +1.9%)", "better on threat (+1.9%), costs survival (-9.3%)" },
    { "DRUID", "feral_bear_offensive", L_STR, L_STA, "Chest", "net loss (survival -9.3% · threat +1.9%)",
      "net loss (survival -9.3% · threat +1.9%)", "better on threat (+1.9%), costs survival (-9.3%)" },
  }
  for _, r in ipairs(POST_ROWS) do
    local class, key, cand, eq, slot = r[1], r[2], r[3], r[4], r[5]
    local want = { ["survival-first"] = r[6], ["balanced"] = r[7], ["threat-first"] = r[8] }
    for _, posture in ipairs(POSTURES) do
      local tok, clause, det = TA.decide(V.statTable(cand, "candidate"), V.statTable(eq, "worn"),
        newSpec(class, key, "dungeon", 48, posture), classTotals(class, 48), slot)
      check(tok == "NOT_UPGRADE" and clause == want[posture],
        "K. " .. class .. "." .. key .. " / " .. posture .. ": NOT_UPGRADE | " .. want[posture]
          .. " (got " .. fmt(tok, clause) .. ")")
      local a = type(det) == "table" and det.tankAuthority
      check(type(a) == "table" and a.posture == posture and a.weightsKey == key,
        "K. " .. class .. "." .. key .. " / " .. posture .. ": detail records the posture and own key")
    end
  end
  -- An absent posture reads as balanced for the new keys too.
  do
    local tok, clause, det = TA.decide(V.statTable(STA15, "candidate"), V.statTable(STA5, "worn"),
      newSpec("WARRIOR", "prot", "dungeon", 48, nil), classTotals("WARRIOR", 48), "Shoulder")
    local a = type(det) == "table" and det.tankAuthority
    check(tok == "UPGRADE" and type(a) == "table" and a.posture == "balanced",
      "K. WARRIOR.prot with tankPosture nil reads as balanced (got " .. tostring(a and a.posture) .. ")")
  end

  -- K4. CLASS-FIRST COLLISION ROWS (the #365 B1 rule, proved on behaviour): the
  -- SAME weights key name and the SAME pair answers differently under PALADIN
  -- and WARRIOR — the class row selects a different profile (paladin: Seal of
  -- Fury prices spell power on the survival side and the paladin sheet prices
  -- it on the threat side; a warrior's spell power is a declared zero).
  local COLLIDE_ROWS = {
    { "prot", "better on survival (+7.4%), costs threat (-1.7%)", "UPGRADE",
      "survival +7.7% · threat +0.0% (about even)" },
    { "prot_defensive", "better on survival (+7.4%), costs threat (-1.7%)", "UPGRADE",
      "survival +7.7% · threat +0.0% (about even)" },
    { "prot_offensive", "better on survival (+7.4%), costs threat (-1.7%)", "UPGRADE",
      "survival +7.7% · threat +0.0% (about even)" },
  }
  for _, r in ipairs(COLLIDE_ROWS) do
    local key = r[1]
    local ptok, pclause, pdet = TA.decide(V.statTable(STA15, "candidate"), V.statTable(SP20, "worn"),
      specFor(key, "dungeon", 48, "balanced"), classTotals("PALADIN", 48), "Shoulder")
    local wtok, wclause, wdet = TA.decide(V.statTable(STA15, "candidate"), V.statTable(SP20, "worn"),
      newSpec("WARRIOR", key, "dungeon", 48, "balanced"), classTotals("WARRIOR", 48), "Shoulder")
    local pa = type(pdet) == "table" and pdet.tankAuthority
    local wa = type(wdet) == "table" and wdet.tankAuthority
    check(ptok == "NOT_UPGRADE" and pclause == r[2],
      "K. collision " .. key .. " PALADIN: NOT_UPGRADE | " .. r[2] .. " (got " .. fmt(ptok, pclause) .. ")")
    check(wtok == r[3] and wclause == r[4],
      "K. collision " .. key .. " WARRIOR: " .. r[3] .. " | " .. r[4] .. " (got " .. fmt(wtok, wclause) .. ")")
    check(type(pa) == "table" and type(wa) == "table" and pa.weightsKey == key and wa.weightsKey == key,
      "K. collision " .. key .. ": both details report the same weightsKey " .. key)
    check(pa.survival.margin ~= wa.survival.margin and pa.threat.margin ~= wa.threat.margin,
      "K. collision " .. key .. ": PALADIN and WARRIOR select different profiles (margins differ)")
  end
  -- The Intellect pair under the same key name: the paladin threat sheet prices
  -- Intellect (about +0.02% damage/threat), the warrior's is a declared zero.
  do
    local ptok, pclause, pdet = TA.decide(V.statTable(INT5, "candidate"), V.statTable(PLAIN, "worn"),
      specFor("prot_defensive", "leveling", 48, "balanced"), classTotals("PALADIN", 48), "Shoulder")
    local wtok, wclause, wdet = TA.decide(V.statTable(INT5, "candidate"), V.statTable(PLAIN, "worn"),
      newSpec("WARRIOR", "prot_defensive", "leveling", 48, "balanced"), classTotals("WARRIOR", 48), "Shoulder")
    local pa = type(pdet) == "table" and pdet.tankAuthority
    local wa = type(wdet) == "table" and wdet.tankAuthority
    check(ptok == "NOT_UPGRADE" and pclause == "about even (survival +0.0% · damage/threat +0.0%)",
      "K. collision prot_defensive PALADIN Intellect pair: about even, threat +0.0% (got " .. fmt(ptok, pclause) .. ")")
    check(wtok == "NOT_UPGRADE" and wclause == "about even (survival +0.0% · damage/threat +0.0%)",
      "K. collision prot_defensive WARRIOR Intellect pair: threat +0.0%, no tail (got " .. fmt(wtok, wclause) .. ")")
    check(type(pa) == "table" and type(wa) == "table"
        and near(pa.threat.margin * 100, 0.019759, 0.0001) and wa.threat.margin == 0,
      "K. collision prot_defensive: paladin threat margin 0.0198%, warrior 0.0000% (got "
        .. string.format("%.6f / %.6f", (pa and pa.threat.margin or -1) * 100, (wa and wa.threat.margin or -1) * 100) .. ")")
  end
  -- Cross-class key leak: PALADIN and WARRIOR never own the bear keys, and the
  -- bear row never owns a paladin key (owns/decide decline, no fallback record).
  for _, pair in ipairs({ { "PALADIN", "feral_bear" }, { "PALADIN", "feral_bear_offensive" },
    { "WARRIOR", "feral_bear" }, { "WARRIOR", "feral_bear_offensive" },
    { "DRUID", "prot" }, { "DRUID", "prot_defensive" }, { "DRUID", "prot_offensive" } }) do
    local sp = newSpec(pair[1], pair[2], "dungeon", 48, "balanced")
    check(TA.owns(sp, "Shoulder") == false, "K. collision: " .. pair[1] .. "." .. pair[2] .. " is not owned")
    local tok, clause, det, fb = TA.decide({ Stamina = 15 }, { Stamina = 5 }, sp, classTotals(pair[1], 48), "Shoulder")
    check(tok == nil and clause == nil and det == nil and fb == nil,
      "K. collision: decide declines " .. pair[1] .. "." .. pair[2] .. " (all nil)")
  end

  -- K5. WORDS, TAIL AND FALLBACK for the new keys.
  -- Bear: Intellect is unmeasured on the survival axis and not priced by the
  -- bear threat sheet -> ignored and NAMED in the tail. Warrior: Intellect is a
  -- declared zero (no mana pool, Tank.lua ZERO_WARRIOR) -> no tail.
  do
    local tok, clause, det = TA.decide(V.statTable(INT5, "candidate"), V.statTable(PLAIN, "worn"),
      newSpec("DRUID", "feral_bear", "leveling", 48, "balanced"), classTotals("DRUID", 48), "Shoulder")
    local a = type(det) == "table" and det.tankAuthority
    check(tok == "NOT_UPGRADE"
        and clause == "about even (survival +0.0% · damage/threat +0.0%) (Intellect not measured for tanks)",
      "K. DRUID.feral_bear Intellect pair: tail names Intellect (got " .. fmt(tok, clause) .. ")")
    check(type(a) == "table" and join(a.ignored) == "Intellect"
        and a.ignoredNote == "Intellect not measured for tanks",
      "K. DRUID.feral_bear Intellect: ignored {Intellect}, ignoredNote set")
    local wtok, wclause, wdet = TA.decide(V.statTable(INT5, "candidate"), V.statTable(PLAIN, "worn"),
      newSpec("WARRIOR", "prot", "leveling", 48, "balanced"), classTotals("WARRIOR", 48), "Shoulder")
    local wa = type(wdet) == "table" and wdet.tankAuthority
    check(wtok == "NOT_UPGRADE" and wclause == "about even (survival +0.0% · damage/threat +0.0%)",
      "K. WARRIOR.prot Intellect pair: declared zero, no tail (got " .. fmt(wtok, wclause) .. ")")
    check(type(wa) == "table" and #wa.ignored == 0 and wa.ignoredNote == nil,
      "K. WARRIOR.prot Intellect: ignored {}, ignoredNote nil")
  end
  -- A refused word on the new keys: ExpertiseRating and Haste fall to the ladder
  -- with d.tankFallback moves_unpriced naming the word (no authority record).
  for _, pair in ipairs(NEW5) do
    local class, key = pair[1], pair[2]
    for _, word in ipairs({ "ExpertiseRating", "Haste" }) do
      local tok, clause, det, fb = TA.decide({ [word] = 5 }, {},
        newSpec(class, key, "dungeon", 48, "balanced"), classTotals(class, 48), "Shoulder")
      check(tok == nil and clause == nil and det == nil and type(fb) == "table"
          and fb.axis == "threat" and fb.cause == "moves_unpriced" and fb.word == word
          and fb.suffix == true and fb.posture == "balanced",
        "K. " .. class .. "." .. key .. " " .. word .. ": fallback threat/moves_unpriced naming " .. word
          .. " (got " .. tostring(fb and fb.axis) .. "/" .. tostring(fb and fb.cause) .. "/"
          .. tostring(fb and fb.word) .. ")")
    end
  end
  -- At the evaluate level the A3 sentence rides the ladder's reason for the new
  -- keys, the ladder token stands, and d.tankFallback records the cause.
  for _, pair in ipairs({ { "WARRIOR", "prot", "Protection (talents)" },
    { "DRUID", "feral_bear", "Feral (Bear, Defensive) (talents)" } }) do
    local class, key, profile = pair[1], pair[2], pair[3]
    local v, r, d = V.evaluate(EXP5, PLAIN, newSpec(class, key, "dungeon", 48, "balanced"),
      nil, "Shoulder", classTotals(class, 48))
    check(v == "UPGRADE" and r == "decided by Expertise (cap status unknown) [" .. profile
        .. "] — judged by priority — expertise rating not measured for tanks",
      "K. " .. class .. "." .. key .. " ExpertiseRating evaluate: ladder + A3 sentence (got " .. fmt(v, r) .. ")")
    local f = type(d) == "table" and d.tankFallback
    check(type(d) == "table" and d.tankAuthority == nil and type(f) == "table"
        and f.axis == "threat" and f.cause == "moves_unpriced" and f.word == "ExpertiseRating"
        and f.suffix == true and f.posture == "balanced" and join(f.ignored) == "ExpertiseRating",
      "K. " .. class .. "." .. key .. " ExpertiseRating evaluate: d.tankFallback threat/moves_unpriced, word ExpertiseRating")
  end
  -- Structural refusal on the new keys: the paladin fixture totals carry no
  -- `threat` snapshot, so the threat sheet refuses incomplete_totals and the
  -- ladder answers with no A3 sentence.
  do
    local spec = newSpec("WARRIOR", "prot_defensive", "dungeon", 48, "balanced")
    local bv, br = control(STA15, STA5, spec, "Shoulder", totalsAt(48))
    local av, ar, ad = eval(STA15, STA5, spec, "Shoulder", totalsAt(48))
    check(av == bv and ar == br,
      "K. WARRIOR.prot_defensive without a threat snapshot: ladder control-equal (" .. fmt(av, ar) .. ")")
    local f = type(ad) == "table" and ad.tankFallback
    check(type(f) == "table" and f.axis == "threat" and f.cause == "incomplete_totals"
        and f.suffix == false and f.word == nil and type(ad) == "table" and ad.tankAuthority == nil,
      "K. WARRIOR.prot_defensive without a threat snapshot: structural fallback (threat/incomplete_totals, no sentence)")
  end

  -- K6. PURITY: weightsFor answers for all five keys with no judge call and no
  -- client read (same contract as section I for the paladin keys).
  do
    local reads, judges = 0, 0
    local origRead, origTJ, origHJ = T.ReadTotals, T.judge, TH.judge
    T.ReadTotals = function(...) reads = reads + 1; return origRead(...) end
    T.judge = function(...) judges = judges + 1; return origTJ(...) end
    TH.judge = function(...) judges = judges + 1; return origHJ(...) end
    for _, pair in ipairs(NEW5) do
      local w = TA.weightsFor(newSpec(pair[1], pair[2], "dungeon", 48, "balanced"))
      check(type(w) == "table" and w.weightsKey == pair[2],
        "K. weightsFor(" .. pair[1] .. "." .. pair[2] .. ") answers while counting reads/judges")
    end
    T.ReadTotals, T.judge, TH.judge = origRead, origTJ, origHJ
    check(reads == 0 and judges == 0,
      "K. weightsFor is pure for the five new keys (reads " .. reads .. ", judges " .. judges .. ")")
  end
end

if failed == 0 then
  print(string.format("touchstone_s3_tank_authority_rest_spec: %d check(s), 0 failed", checks))
  print("touchstone_s3_tank_authority_rest_spec: ok")
else
  print(string.format("touchstone_s3_tank_authority_rest_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
