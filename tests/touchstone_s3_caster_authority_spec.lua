-- touchstone_s3_caster_authority_spec.lua — card t_57da37c2 (S3 caster): the caster
-- authority (the Caster model as the verdict for the 9 caster DPS profiles:
-- scope, band, 44-word unmeasured class, S4 clauses, fallback, panel line).
--
-- Design: C:/Users/Player/Jia/MightiePack/hermes-laptop/2026-12-17-s3-caster-
-- authority-design.md (lena, card t_aa2d29f8), §14 S3C-AC1 .. S3C-AC17, §15.1.
-- Director rulings on the design's flags (Mira, 2026-12-17): F1 no owner anchor
-- (corpus + declared L49 baseline), F2 A2 0.5% floor vs C.FLOOR (D4 stands),
-- F3 hit has no perturbation band (accepted, sharp edge recorded), F4 weapons
-- out (A7(d) open), F5 _totals() has no spell hit (one snapshot per epoch),
-- F6 off-school school power named, F7 WandDps label untouched, F8 SpellDamage
-- priced, F9 full suite on Lua 5.1.
--
-- What this spec pins (design §15.1 sections A-M + the N1 alt-line shape):
--   A. SCOPE (S3C-AC1) — owns matrix of §3 (9 profiles x 13 slot words in),
--      publication, nil control, out-of-scope byte-identical.
--   B. WORD TABLE (S3C-AC2) — the 44 words of §5.1 in order, labels, wordClass
--      matrix per profile, the tally over Verdict.KNOWN (54), precedence.
--   C. FLAG SCOPE (S3C-AC3) — 4-arg parity against the 4827cc4 base snapshot
--      (540-cell grid + 36 pinned cells), no `ignored` key, the flag alone is a
--      no-op, only CasterAuthority passes it (source scan over the TOC).
--   D. THE GATE (S3C-AC4) — A2 arithmetic at the boundary, FLOOR = 0.005,
--      judgeState recorded never read.
--   E. CORPUS ANCHORS (S3C-AC6) — the 4 rows of §12.1 at decide level + the
--      fire/shadow margins + the evaluate-level control.
--   F. WORDS IN THE MARGIN (S3C-AC7, S3C-AC9) — §12.2's rows.
--   G. PER-PROFILE PRICED SET (S3C-AC8) — the profile sweep of §13.
--   H. WEAPONS (S3C-AC10) — slot matrix, weapon words refused, the walk, the
--      Sword-Skill glove line, d.casterFallback, compareWeapon unchanged.
--   I. FALLBACK + A3 (S3C-AC11) — every cause, the sentence bytes, no tail on
--      a fallback, d.casterAuthority absent, the FALLBACK_TAILS split.
--   J. DATA HONESTY (S3C-AC14) — C.STAMP, the stamp on the detail, the
--      withCasterTotals read counts, the totals refusals, the model fallback.
--   K. HOOK AND LEGACY SEAMS (S3C-AC12) — suppressed for an owned spec, live
--      for a non-owned spec, allow(), withIgnored(), gate 5.
--   L. PANEL LINE (S3C-AC13) — all 9 profiles, the three forms, purity.
--   M. CLAUSE SHAPES (S3C-AC5) — the 15 literal lines of §7.
--   N. FOLD ALT LINE (card t_eafe4127 shape) — a losing caster-authority alt
--      carries its clause and the ignored tail on the fold's alt line.
--
-- Run from the repo root: lua5.1 tests/touchstone_s3_caster_authority_spec.lua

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
local function fmt(v, r)
  return tostring(v) .. " | " .. tostring(r):sub(1, 150)
end
local function join(list)
  return table.concat(list or {}, ",")
end
local function countKeys(t)
  local n = 0
  for _ in pairs(t or {}) do n = n + 1 end
  return n
end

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
local PLAYER_LEVEL = 49
local PCLASS, PCTOKEN, PCLSID = "Mage", "MAGE", 8
function UnitClass(unit)
  if unit == "player" then return PCLASS, PCTOKEN, PCLSID end
end
function UnitLevel(unit) if unit == "player" then return PLAYER_LEVEL end end
function UnitName(unit) if unit == "player" then return "Mightie Cast" end end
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
local function loadFile(path, label, pkg)
  local chunk, err = loadfile(path)
  check(chunk ~= nil, "loadfile " .. label .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. label .. ": " .. tostring(e))
end
local pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg
for _, name in ipairs(TOUCH_FILES) do loadFile(TOUCH .. name, name, pkg) end
loadFile(MODELS .. "Tank.lua", "Tank.lua", pkg)
loadFile(MODELS .. "Threat.lua", "Threat.lua", pkg)
loadFile(MODELS .. "TankAuthority.lua", "TankAuthority.lua", pkg)
loadFile(MODELS .. "Caster.lua", "Caster.lua", pkg)
loadFile(MODELS .. "CasterAuthority.lua", "CasterAuthority.lua", pkg)
loadFile(MODELS .. "Healer.lua", "Healer.lua", pkg)
loadFile(MODELS .. "HealerAuthority.lua", "HealerAuthority.lua", pkg)
local CA = _G.ChestAdvisor
local V = _G.Verdict
if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end
local Cst = pkg.Models and pkg.Models.Caster
local CAu = pkg.Models and pkg.Models.CasterAuthority
local H = pkg.Models and pkg.Models.Healer
local UI = CA and CA.tooltipUI
check(type(CA) == "table" and type(V) == "table" and type(UI) == "table", "the shipped stack loads")
check(type(Cst) == "table" and type(CAu) == "table" and type(H) == "table",
  "the caster model and the authority load")
check(V.casterAuthority == CAu, "the authority is published on Verdict.casterAuthority")
check(pkg.Models.CasterAuthority == CAu, "the authority is published on pkg.Models.CasterAuthority")
if type(CA) ~= "table" or type(V) ~= "table" or type(Cst) ~= "table" or type(CAu) ~= "table" then
  print(("touchstone_s3_caster_authority_spec: %d checks, %d failed (cannot continue)"):format(checks, failed))
  os.exit(1)
end

-- ── Helpers and fixtures ────────────────────────────────────────────────────
local MODE = { unmeasured = true }
local PROFILES = {
  { "SHAMAN", "elemental" }, { "DRUID", "balance" },
  { "MAGE", "arcane" }, { "MAGE", "fire" }, { "MAGE", "frost" },
  { "WARLOCK", "affliction" }, { "WARLOCK", "demonology" }, { "WARLOCK", "destruction" },
  { "PRIEST", "shadow" },
}
local IN_SLOTS = {
  "Head", "Neck", "Shoulders", "Chest", "Back", "Wrists", "Hands",
  "Waist", "Legs", "Feet", "Finger", "Trinket", "Off Hand",
}

local function specFor(class, key, ctx, lv, over)
  local s = { class = class, weightsKey = key, level = lv or 49, context = ctx or "leveling",
    role = "spell", clientRole = "DAMAGER", profileSource = "talents",
    order = V.classRoleOrder(class, "spell") }
  if type(over) == "table" then
    for k, v in pairs(over) do
      -- `false` REMOVES the field (a Lua table literal cannot carry a nil value).
      if v == false then s[k] = nil else s[k] = v end
    end
  end
  return s
end
local function otherSpec(class, key, ctx, over)
  local s = { class = class, weightsKey = key, level = 49, context = ctx or "dungeon",
    role = "spell", clientRole = "DAMAGER", profileSource = "talents",
    order = V.classRoleOrder(class, "spell") }
  if type(over) == "table" then
    for k, v in pairs(over) do if v == false then s[k] = nil else s[k] = v end end
  end
  return s
end

-- The declared L49 baseline (design §9): level 49, spellPower 180, crit 10.0,
-- hit 3.0, haste 4.0; Intellect 160, Stamina 210, Spirit 120, Armor 2400. The
-- real L48 items use level 48. These are inputs for the anchors, not a claim
-- about the owner's character (F1: no owner scan exists).
local function base49()
  return { level = 49, caster = { spellPower = 180, crit = 10.0, hit = 3.0, haste = 4.0, level = 49 },
    bonusDamage = 180, crit = 10.0, haste = 4.0,
    stats = { Intellect = 160, Stamina = 210, Spirit = 120, Armor = 2400 } }
end
local function base48()
  return { level = 48, caster = { spellPower = 180, crit = 10.0, hit = 3.0, haste = 4.0, level = 48 },
    bonusDamage = 180, crit = 10.0, haste = 4.0,
    stats = { Intellect = 160, Stamina = 210, Spirit = 120, Armor = 2400 } }
end

local function decide(cand, eq, spec, tot, slot)
  return CAu.decide(cand, eq, spec, tot or base49(), slot or "Shoulder")
end
local function evaluate(cand, eq, spec, api, slot, tot)
  return V.evaluate(cand, eq, spec, api, slot or "Shoulder", tot or base49())
end
local function control(cand, eq, spec, api, slot, tot)
  local saved = V.casterAuthority
  V.casterAuthority = nil
  local bv, br, bd = V.evaluate(cand, eq, spec, api, slot or "Shoulder", tot or base49())
  V.casterAuthority = saved
  return bv, br, bd
end
local function plain(text)
  return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The real repo items (the S0/S1/S2/S3 fixtures) and the constructed pairs.
local KHAN = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather", "194 Armor", "+12 Agility", "Durability 50 / 50" }
local PADS = { "Berylline Pads", "Soulbound", "Shoulder", "Cloth", "39 Armor", "+5 Stamina", "+10 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7.", "Durability 48 / 50" }
local CAPE = { "Darktide Cape", "Soulbound", "Back", "28 Armor", "+6 Agility", "+7 Stamina" }
local CLOAK = { "Wild Leather Cloak of the Physician", "Soulbound", "Back", "33 Armor", "+9 Stamina", "+5 Intellect",
  "Equip: Increases healing done by up to 8 and damage done by up to 3 for all magical spells and effects.",
  "Requires Level 45" }
local PLAIN = { "Test Shoulder B", "Plate", "400 Armor" }
local PADS_S = { Armor = 39, Stamina = 5, Intellect = 10, SpellDamage = 7, Healing = 7 }
local KHAN_S = { Armor = 194, Agility = 12 }
local CLOAK_S = { Armor = 33, Stamina = 9, Intellect = 5, Healing = 8, SpellDamage = 3 }
local CAPE_S = { Armor = 28, Agility = 6, Stamina = 7 }
local sFire = specFor("MAGE", "fire", "leveling")
local sFireDun = specFor("MAGE", "fire", "dungeon")
local sAffL48 = specFor("WARLOCK", "affliction", "leveling", 48)

-- The Verdict.KNOWN word list, read from the shipped source (it is a file-local
-- table there).
local function knownWords()
  local f = io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r")
  local text = f and f:read("*a") or ""
  if f then f:close() end
  local i = text:find("local KNOWN = {", 1, true)
  local j = i and text:find("\n}", i, true)
  if not i or not j then return {} end
  local out = {}
  for line in text:sub(i, j):gmatch("[^\r\n]+") do
    if not line:match("^%s*%-%–") then
      local w = line:match('%["([%w]+)"%s*%]%s*=%s*true')
      if w then out[#out + 1] = w end
    end
  end
  return out
end

-- ═══════════════════════════════════════════════════════════════════════════
-- A. SCOPE (S3C-AC1) — the owns matrix of §3, publication, nil control
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(CAu.AXIS == "casterDps", "A. CA.AXIS is casterDps (got " .. tostring(CAu.AXIS) .. ")")
  check(CAu.FLOOR == 0.005, "A. CA.FLOOR is the A2 0.5% floor (got " .. tostring(CAu.FLOOR) .. ")")

  -- 9 profiles x 13 armour slot words in (117 cells).
  local inCount, inOk = 0, 0
  for _, p in ipairs(PROFILES) do
    local spec = specFor(p[1], p[2], "dungeon")
    for _, slot in ipairs(IN_SLOTS) do
      inCount = inCount + 1
      if CAu.owns(spec, slot) == true then inOk = inOk + 1 end
    end
  end
  check(inCount == 117 and inOk == 117,
    "A. owns is true for all 9 profiles x 13 armour slots (got " .. inOk .. "/" .. inCount .. ")")
  check(CAu.owns(specFor("WARLOCK", "affliction", "dungeon"), "chest") == true,
    "A. owns compares the slot word case-insensitively (lowercase chest)")

  local outCases = {
    { "affliction, Ranged", specFor("WARLOCK", "affliction", "dungeon"), "Ranged" },
    { "affliction, ranged (lowercase)", specFor("WARLOCK", "affliction", "dungeon"), "ranged" },
    { "affliction, nil slot word", specFor("WARLOCK", "affliction", "dungeon"), nil },
    { "affliction, numeric slot word", specFor("WARLOCK", "affliction", "dungeon"), 7 },
    { "PRIEST shadow, Ranged", specFor("PRIEST", "shadow", "dungeon"), "Ranged" },
    { "PRIEST holy", otherSpec("PRIEST", "holy", "dungeon", { clientRole = "HEALER" }), "Chest" },
    { "PRIEST disc", otherSpec("PRIEST", "disc", "dungeon", { clientRole = "HEALER" }), "Chest" },
    { "SHAMAN enhancement", otherSpec("SHAMAN", "enhancement", "dungeon", { order = V.classRoleOrder("SHAMAN", "melee") }), "Chest" },
    { "SHAMAN resto", otherSpec("SHAMAN", "resto", "dungeon", { clientRole = "HEALER" }), "Chest" },
    { "DRUID feral_cat", otherSpec("DRUID", "feral_cat", "dungeon", { order = V.classRoleOrder("DRUID", "melee") }), "Chest" },
    { "DRUID resto", otherSpec("DRUID", "resto", "dungeon", { clientRole = "HEALER" }), "Chest" },
    { "PALADIN prot", otherSpec("PALADIN", "prot", "dungeon", { clientRole = "TANK" }), "Chest" },
    { "PALADIN holy", otherSpec("PALADIN", "holy", "dungeon", { clientRole = "HEALER" }), "Chest" },
    { "PALADIN ret", otherSpec("PALADIN", "ret", "dungeon", { order = V.classRoleOrder("PALADIN", "melee") }), "Chest" },
    { "WARRIOR arms", otherSpec("WARRIOR", "arms", "dungeon", { order = V.classRoleOrder("WARRIOR", "melee") }), "Chest" },
    { "MAGE, no weightsKey (clientRole DAMAGER)", specFor("MAGE", false, "dungeon"), "Chest" },
    { "MAGE, weightsKey = spell (not a profile key)", specFor("MAGE", "spell", "dungeon"), "Chest" },
    { "nil spec", nil, "Chest" },
    { "non-table spec", "MAGE", "Chest" },
  }
  for _, c in ipairs(outCases) do
    check(CAu.owns(c[2], c[3]) == false, "A. owns is false for " .. c[1]
      .. " (got " .. tostring(CAu.owns(c[2], c[3])) .. ")")
  end
  local savedLegacy = V.LEGACY_ORDER_DECIDES
  V.LEGACY_ORDER_DECIDES = true
  check(CAu.owns(specFor("MAGE", "fire", "dungeon"), "Chest") == false,
    "A. owns is false while Verdict.LEGACY_ORDER_DECIDES is true")
  V.LEGACY_ORDER_DECIDES = savedLegacy
  check(CAu.owns(specFor("MAGE", "fire", "dungeon"), "Chest") == true,
    "A. owns reads LEGACY_ORDER_DECIDES at call time (true again after restore)")

  -- decide declines a pair it does not own (Ranged / Wand stays out of scope): all four returns nil.
  local t, r, d, fb = decide({ SpellPower = 10 }, {}, sFire, base49(), "Ranged")
  check(t == nil and r == nil and d == nil and fb == nil,
    "A. decide declines a Ranged pair (all four returns nil)")
  local t2, r2, d2, fb2 = decide({ SpellPower = 10 }, {}, specFor("PRIEST", "holy", "dungeon"), base49(), "Chest")
  check(t2 == nil and r2 == nil and d2 == nil and fb2 == nil,
    "A. decide declines a PRIEST holy spec (all four returns nil)")

  -- The published hook is read at CALL time: `Verdict.casterAuthority = nil`
  -- is the control run (ladder + the legacy caster seams, as at 4827cc4).
  local sAffNoTal = specFor("WARLOCK", "affliction", "leveling", 48, { profileSource = false })
  local AFF_CAVEAT = " — Spell Penetration is named, not measured: it is not ranked for Affliction and no price is invented for it."
  local cv, cr = control(PADS, KHAN, sAffNoTal, "Shoulder", base48())
  check(cv == "UPGRADE" and cr == "decided by Spell Damage & Intellect & Spirit [Affliction]" .. AFF_CAVEAT,
    "A. control (authority nil): Pads vs Khan is today's ladder answer (got " .. fmt(cv, cr) .. ")")
  local av, ar = evaluate(PADS, KHAN, sAffNoTal, nil, "Shoulder", base48())
  check(av == "UPGRADE" and ar == "caster DPS +1.4% (Agility, Stamina, Armor not measured for casters)",
    "A. armed: the authority's clause replaces the ladder (got " .. fmt(av, ar) .. ")")
  local cv2, cr2 = control(PADS, KHAN, sAffL48, "Shoulder", base48())
  check(cv2 == "UPGRADE" and cr2 == "decided by Spell Damage & Intellect & Spirit [Affliction (talents)]" .. AFF_CAVEAT,
    "A. control with a talents spec: today's ladder answer (got " .. fmt(cv2, cr2) .. ")")

  -- Out of scope is byte-identical armed vs control, with no caster record.
  local SP10_L = { "Test Shoulder SP10", "Plate", "400 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 10." }
  local function identical(label, cand, eq, spec, slot, tot)
    local bv, br = control(cand, eq, spec, nil, slot, tot)
    local av2, ar2, ad = evaluate(cand, eq, spec, nil, slot, tot)
    check(bv == av2 and br == ar2,
      "A. " .. label .. ": byte-identical to the control (" .. fmt(bv, br) .. " vs " .. fmt(av2, ar2) .. ")")
    check(type(ad) ~= "table" or (ad.casterAuthority == nil and ad.casterFallback == nil),
      "A. " .. label .. ": no caster authority record on the detail")
    return av2, ar2
  end
  identical("PALADIN prot", SP10_L, PLAIN, otherSpec("PALADIN", "prot", "dungeon", { clientRole = "TANK" }))
  identical("PALADIN holy", SP10_L, PLAIN, otherSpec("PALADIN", "holy", "dungeon", { clientRole = "HEALER" }))
  identical("PALADIN ret", SP10_L, PLAIN, otherSpec("PALADIN", "ret", "dungeon"))
  identical("PRIEST holy", SP10_L, PLAIN, otherSpec("PRIEST", "holy", "dungeon", { clientRole = "HEALER" }))
  identical("SHAMAN enhancement", SP10_L, PLAIN, otherSpec("SHAMAN", "enhancement", "dungeon"))
  identical("SHAMAN resto", SP10_L, PLAIN, otherSpec("SHAMAN", "resto", "dungeon", { clientRole = "HEALER" }))
  identical("DRUID feral_cat", SP10_L, PLAIN, otherSpec("DRUID", "feral_cat", "dungeon"))
  identical("WARRIOR arms", SP10_L, PLAIN, otherSpec("WARRIOR", "arms", "dungeon"))
  identical("MAGE unresolved (no weightsKey)", SP10_L, PLAIN, specFor("MAGE", false, "dungeon"))
  identical("MAGE weightsKey spell (not a profile)", SP10_L, PLAIN, specFor("MAGE", "spell", "dungeon"))
  -- A7(d) Phase 0: Main Hand stat-stick slot is now owned by CasterAuthority; Ranged stays out.
  identical("MAGE fire, Ranged weapon slot", SP10_L, PLAIN, specFor("MAGE", "fire", "dungeon"), "Ranged")
  local sv = V.LEGACY_ORDER_DECIDES
  V.LEGACY_ORDER_DECIDES = true
  identical("MAGE fire, LEGACY_ORDER_DECIDES = true", SP10_L, PLAIN, specFor("MAGE", "fire", "dungeon"))
  V.LEGACY_ORDER_DECIDES = sv
end

-- ═══════════════════════════════════════════════════════════════════════════
-- B. THE WORD TABLE (S3C-AC2)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local ORDER = {
    "Strength", "Agility", "Stamina", "Spirit", "Armor",
    "Block", "BlockChance", "BonusArmor", "Defense", "Dodge", "Parry",
    "HP5", "MP5", "Expertise", "ExpertiseRating", "SpellPenetration",
    "Healing",
    "HolyPower", "FirePower", "FrostPower", "ShadowPower", "NaturePower", "ArcanePower",
    "AttackPower", "RangedAttackPower", "FeralAttackPower",
    "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance", "ShadowResistance", "ArcaneResistance",
    "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid", "Enchanting", "Alchemy", "Blacksmithing",
    "Leatherworking", "Tailoring", "Engineering",
  }
  local LABELS = {
    "Strength", "Agility", "Stamina", "Spirit", "Armor",
    "Block", "Block Chance", "Bonus Armor", "Defense", "Dodge", "Parry",
    "HP5", "MP5", "Expertise", "Expertise Rating", "Spell Penetration",
    "Healing",
    "Holy Power", "Fire Power", "Frost Power", "Shadow Power", "Nature Power", "Arcane Power",
    "Attack Power", "RangedAttackPower", "Feral AP",
    "Holy Resistance", "Fire Resistance", "Nature Resistance", "Frost Resistance",
    "Shadow Resistance", "Arcane Resistance",
    "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid", "Enchanting",
    "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring", "Engineering",
  }
  local GENERIC = { "SpellPower", "SpellDamage", "Hit", "Crit", "Haste", "Intellect" }
  local WEAPON = { "WeaponDps", "WeaponSpeed", "WeaponSkill", "WandDps" }

  check(#ORDER == 44, "B. the design §5.1 list has 44 words (got " .. #ORDER .. ")")
  local actual = type(Cst.UNMEASURED_ORDER) == "table" and Cst.UNMEASURED_ORDER or {}
  check(#actual == 44, "B. C.UNMEASURED_ORDER has 44 words (got " .. #actual .. ")")
  check(join(actual) == join(ORDER), "B. C.UNMEASURED_ORDER order is §5.1's canonical order")
  check(type(Cst.UNMEASURED) == "table" and countKeys(Cst.UNMEASURED) == 44,
    "B. C.UNMEASURED is a 44-key set (got " .. countKeys(Cst.UNMEASURED) .. ")")
  check(type(Cst.WEAPON_WORDS) == "table" and countKeys(Cst.WEAPON_WORDS) == 4,
    "B. C.WEAPON_WORDS is a 4-key set (got " .. countKeys(Cst.WEAPON_WORDS) .. ")")
  for _, w in ipairs(WEAPON) do
    check(Cst.WEAPON_WORDS[w] == true, "B. C.WEAPON_WORDS[" .. w .. "] is true")
    check(Cst.UNMEASURED[w] == nil, "B. the weapon word " .. w .. " is not on the unmeasured list")
  end
  for i, w in ipairs(ORDER) do
    check(Cst.UNMEASURED[w] == true, "B. C.UNMEASURED[" .. w .. "] is true")
    check(V.orderStatLabel(w) == LABELS[i], "B. tail label for " .. w .. " is " .. LABELS[i]
      .. " (got " .. tostring(V.orderStatLabel(w)) .. ")")
  end
  for _, w in ipairs(GENERIC) do
    check(Cst.UNMEASURED[w] == nil, "B. the generic priced word " .. w .. " is not on the unmeasured list")
  end

  -- The classifier matrix for the MAGE fire profile (schools = FirePower 0.82 / ArcanePower 0.18)
  -- and the SHAMAN elemental profile (NaturePower 0.80 / FirePower 0.20).
  local fireProf = Cst.profileFor(specFor("MAGE", "fire", "dungeon"))
  local elemProf = Cst.profileFor(specFor("SHAMAN", "elemental", "dungeon"))
  check(type(fireProf) == "table" and type(elemProf) == "table",
    "B. C.profileFor resolves the profile table")
  local _, fireKey = Cst.profileFor(specFor("MAGE", "fire", "dungeon"))
  check(fireKey == "fire", "B. C.profileFor publishes the weights key (got " .. tostring(fireKey) .. ")")
  check(Cst.profileFor(specFor("PRIEST", "holy", "dungeon")) == nil,
    "B. C.profileFor is nil for a non-caster spec")

  local FIRE_PRICED = { FirePower = true, ArcanePower = true }
  for _, w in ipairs(GENERIC) do
    local cls = Cst.wordClass(w, fireProf, MODE)
    check(cls == "priced", "B. PRECEDENCE: generic " .. w .. " is priced under the flag (got " .. tostring(cls) .. ")")
    check(Cst.wordClass(w, fireProf) == "priced", "B. generic " .. w .. " is priced without the flag")
  end
  for _, w in ipairs(ORDER) do
    local want = FIRE_PRICED[w] and "priced" or "unmeasured"
    local cls = Cst.wordClass(w, fireProf, MODE)
    check(cls == want, "B. fire profile: wordClass(" .. w .. ", mode) is " .. want .. " (got " .. tostring(cls) .. ")")
    if not FIRE_PRICED[w] then
      check(Cst.wordClass(w, fireProf) == "refused",
        "B. without the flag " .. w .. " is refused (got " .. tostring(Cst.wordClass(w, fireProf)) .. ")")
      check(Cst.wordClass(w, fireProf, {}) == "refused",
        "B. an empty mode table leaves " .. w .. " refused")
    end
  end
  -- The school words are priced only for the profile whose schools split names
  -- them: off-school they are unmeasured-named (F6).
  check(Cst.wordClass("NaturePower", elemProf, MODE) == "priced",
    "B. elemental prices NaturePower")
  check(Cst.wordClass("FirePower", elemProf, MODE) == "priced",
    "B. elemental prices FirePower")
  check(Cst.wordClass("ArcanePower", elemProf, MODE) == "unmeasured",
    "B. elemental names ArcanePower as unmeasured")
  check(Cst.wordClass("ShadowPower", fireProf, MODE) == "unmeasured",
    "B. fire names ShadowPower as unmeasured")
  check(Cst.wordClass("FrostPower", fireProf, MODE) == "unmeasured",
    "B. fire names FrostPower as unmeasured")
  for _, w in ipairs(WEAPON) do
    check(Cst.wordClass(w, fireProf) == "refused", "B. " .. w .. " is refused without the flag")
    check(Cst.wordClass(w, fireProf, MODE) == "refused", "B. " .. w .. " stays refused under the flag")
  end
  check(Cst.wordClass("Xyz", fireProf, MODE) == "refused", "B. an unknown word is refused under the flag")
  check(Cst.wordClass(nil, fireProf, MODE) == "refused", "B. nil is refused under the flag")
  check(Cst.wordClass(42, fireProf, MODE) == "refused", "B. a non-string is refused under the flag")

  -- The tally over Verdict.KNOWN (54 words at 4827cc4) for every profile.
  -- (The design note's AC2 says 7/41/4 or 8/40/4; 6 generic + 44 unmeasured + 4
  -- weapon words = 54, so a single-school profile is 7/43/4 and a two-school
  -- one 8/42/4 — the build pins the measured tally.)
  local known = knownWords()
  check(#known == 54, "B. Verdict.KNOWN is the 54-word list (got " .. #known .. ")")
  local function tallyFor(key, class, wantP, wantU)
    local prof = Cst.profileFor(specFor(class or "MAGE", key, "dungeon"))
    local tally = { priced = 0, unmeasured = 0, refused = 0 }
    for _, w in ipairs(known) do
      local c = Cst.wordClass(w, prof, MODE) or "refused"
      tally[c] = (tally[c] or 0) + 1
    end
    check(tally.priced == wantP and tally.unmeasured == wantU and tally.refused == 4,
      "B. " .. key .. " over KNOWN under the flag: " .. wantP .. " priced / " .. wantU
        .. " unmeasured / 4 refused (got " .. tally.priced .. "/" .. tally.unmeasured .. "/" .. tally.refused .. ")")
    check(tally.priced + tally.unmeasured + tally.refused == #known,
      "B. " .. key .. ": priced + unmeasured + refused = 54")
  end
  tallyFor("fire", "MAGE", 8, 42)
  tallyFor("affliction", "WARLOCK", 7, 43)
  tallyFor("shadow", "PRIEST", 7, 43)
  tallyFor("elemental", "SHAMAN", 8, 42)
  tallyFor("balance", "DRUID", 8, 42)
  tallyFor("demonology", "WARLOCK", 8, 42)
  tallyFor("destruction", "WARLOCK", 8, 42)
  tallyFor("frost", "MAGE", 7, 43)
  tallyFor("arcane", "MAGE", 8, 42)
end

-- ═══════════════════════════════════════════════════════════════════════════
-- C. FLAG SCOPE / SHIPPED PATH BYTE-IDENTICAL (S3C-AC3)
-- ═══════════════════════════════════════════════════════════════════════════
-- The 4-argument `C.judge` was run on the 4827cc4 base tree for the grid below
-- (20 pairs x 9 profiles x 3 contexts = 540 cells) and the whole blob has the
-- same hash as the shipped tree (hash 767080775, len 37977); 36 cells for
-- MAGE fire are pinned verbatim here. The cell format is what this spec
-- recomputes, so a single changed digit in the shipped 4-arg path fails here.
local PARITY = {
  ["SP10/leveling"] = "UPGRADE|1.5331|0.4254|spell base damage low|spell power|leveling",
  ["SP10/dungeon"] = "UPGRADE|1.5331|0.4254|spell base damage low|spell power|dungeon",
  ["SP10/raid"] = "UPGRADE|1.5331|0.4254|spell base damage low|spell power|raid",
  ["SP21-vs-20c2/leveling"] = "NOT_UPGRADE|-1.8317|0.2472|crit multiplier low|spell crit|leveling",
  ["SP21-vs-20c2/dungeon"] = "NOT_UPGRADE|-1.8317|0.2472|crit multiplier low|spell crit|dungeon",
  ["SP21-vs-20c2/raid"] = "NOT_UPGRADE|-1.8317|0.2472|crit multiplier low|spell crit|raid",
  ["SP20c2-vs-21/leveling"] = "UPGRADE|1.8256|0.2464|crit multiplier low|spell crit|leveling",
  ["SP20c2-vs-21/dungeon"] = "UPGRADE|1.8256|0.2464|crit multiplier low|spell crit|dungeon",
  ["SP20c2-vs-21/raid"] = "UPGRADE|1.8256|0.2464|crit multiplier low|spell crit|raid",
  ["Crit14/leveling"] = "SIDEGRADE|0.9910|0.1234|crit multiplier low|spell crit|leveling",
  ["Crit14/dungeon"] = "SIDEGRADE|0.9910|0.1234|crit multiplier low|spell crit|dungeon",
  ["Crit14/raid"] = "SIDEGRADE|0.9910|0.1234|crit multiplier low|spell crit|raid",
  ["Crit28/leveling"] = "UPGRADE|1.9820|0.2468|crit multiplier low|spell crit|leveling",
  ["Crit28/dungeon"] = "UPGRADE|1.9820|0.2468|crit multiplier low|spell crit|dungeon",
  ["Crit28/raid"] = "UPGRADE|1.9820|0.2468|crit multiplier low|spell crit|raid",
  ["Haste10/leveling"] = "SIDEGRADE|0.8267|0.1340|haste scaling low|spell haste|leveling",
  ["Haste10/dungeon"] = "SIDEGRADE|0.8267|0.1340|haste scaling low|spell haste|dungeon",
  ["Haste10/raid"] = "SIDEGRADE|0.8267|0.1340|haste scaling low|spell haste|raid",
  ["Hit10/leveling"] = "UPGRADE|1.0101|0.0000|spell base damage low|spell hit|leveling",
  ["Hit10/dungeon"] = "UPGRADE|1.0309|0.0000|spell base damage low|spell hit|dungeon",
  ["Hit10/raid"] = "UPGRADE|1.1628|0.0000|spell base damage low|spell hit|raid",
  ["Hit20-vs-SP12/leveling"] = "SIDEGRADE|-0.8482|0.5157|spell base damage low|spell power|leveling",
  ["Hit20-vs-SP12/dungeon"] = "SIDEGRADE|0.1842|0.5210|spell base damage low|spell hit|dungeon",
  ["Hit20-vs-SP12/raid"] = "SIDEGRADE|0.4431|0.5224|spell base damage low|spell hit|raid",
  ["Int10/leveling"] = "SIDEGRADE|0.3883|0.1843|Arcane Blast SP/Int low|spell crit|leveling",
  ["Int10/dungeon"] = "SIDEGRADE|0.3883|0.1843|Arcane Blast SP/Int low|spell crit|dungeon",
  ["Int10/raid"] = "SIDEGRADE|0.3883|0.1843|Arcane Blast SP/Int low|spell crit|raid",
  ["Int10-vs-SP6/leveling"] = "SIDEGRADE|-0.5335|0.2046|spell base damage low|spell power|leveling",
  ["Int10-vs-SP6/dungeon"] = "SIDEGRADE|-0.5335|0.2046|spell base damage low|spell power|dungeon",
  ["Int10-vs-SP6/raid"] = "SIDEGRADE|-0.5335|0.2046|spell base damage low|spell power|raid",
  ["Heal22/leveling"] = "nil|moves_unpriced|the pair moves Healing, which the caster DPS model does not price",
  ["Heal22/dungeon"] = "nil|moves_unpriced|the pair moves Healing, which the caster DPS model does not price",
  ["Heal22/raid"] = "nil|moves_unpriced|the pair moves Healing, which the caster DPS model does not price",
  ["Heal6-SD11/leveling"] = "UPGRADE|1.6864|0.4680|spell base damage low|spell power|leveling",
  ["Heal6-SD11/dungeon"] = "UPGRADE|1.6864|0.4680|spell base damage low|spell power|dungeon",
  ["Heal6-SD11/raid"] = "UPGRADE|1.6864|0.4680|spell base damage low|spell power|raid",
  ["Sta15/leveling"] = "nil|not_caster_pair|the pair moves no caster DPS stat",
  ["Sta15/dungeon"] = "nil|not_caster_pair|the pair moves no caster DPS stat",
  ["Sta15/raid"] = "nil|not_caster_pair|the pair moves no caster DPS stat",
  ["Spirit10/leveling"] = "nil|moves_unpriced|the pair moves Spirit, which the caster DPS model does not price",
  ["Spirit10/dungeon"] = "nil|moves_unpriced|the pair moves Spirit, which the caster DPS model does not price",
  ["Spirit10/raid"] = "nil|moves_unpriced|the pair moves Spirit, which the caster DPS model does not price",
  ["MP5-5/leveling"] = "nil|moves_unpriced|the pair moves MP5, which the caster DPS model does not price",
  ["MP5-5/dungeon"] = "nil|moves_unpriced|the pair moves MP5, which the caster DPS model does not price",
  ["MP5-5/raid"] = "nil|moves_unpriced|the pair moves MP5, which the caster DPS model does not price",
  ["Armor126/leveling"] = "nil|not_caster_pair|the pair moves no caster DPS stat",
  ["Armor126/dungeon"] = "nil|not_caster_pair|the pair moves no caster DPS stat",
  ["Armor126/raid"] = "nil|not_caster_pair|the pair moves no caster DPS stat",
  ["SpellPen5/leveling"] = "nil|moves_unpriced|the pair moves SpellPenetration, which the caster DPS model does not price",
  ["SpellPen5/dungeon"] = "nil|moves_unpriced|the pair moves SpellPenetration, which the caster DPS model does not price",
  ["SpellPen5/raid"] = "nil|moves_unpriced|the pair moves SpellPenetration, which the caster DPS model does not price",
  ["Frost20/leveling"] = "nil|moves_unpriced|the pair moves FrostPower, which the caster DPS model does not price",
  ["Frost20/dungeon"] = "nil|moves_unpriced|the pair moves FrostPower, which the caster DPS model does not price",
  ["Frost20/raid"] = "nil|moves_unpriced|the pair moves FrostPower, which the caster DPS model does not price",
  ["WeaponSkill5/leveling"] = "nil|moves_unpriced|the pair moves WeaponSkill, which the caster DPS model does not price",
  ["WeaponSkill5/dungeon"] = "nil|moves_unpriced|the pair moves WeaponSkill, which the caster DPS model does not price",
  ["WeaponSkill5/raid"] = "nil|moves_unpriced|the pair moves WeaponSkill, which the caster DPS model does not price",
  ["plain-vs-plain/leveling"] = "nil|moves_nothing|the pair moves nothing: there is no trade to arbitrate",
  ["plain-vs-plain/dungeon"] = "nil|moves_nothing|the pair moves nothing: there is no trade to arbitrate",
  ["plain-vs-plain/raid"] = "nil|moves_nothing|the pair moves nothing: there is no trade to arbitrate",
}
-- (20 pairs x 9 profiles x 3 contexts = 540 cells) updated for T-08
-- (DoT share perturbations moved from dCritPct/dInt to dHastePct, changing
-- Haste10 band/bandSource for DoT-bearing specs; 36 MAGE fire cells unchanged).
-- Re-pinned for Batch 3 PR 3 (B3-16..B3-20: Mage school splits, critMult 2.00/2.10,
-- Arcane Blast spPerInt 0.36/0.12, arcane intMult 1.10).
local GRID_HASH, GRID_LEN = 761097272, 37866
do
  local PAIRS = {
    { "SP10", { SpellPower = 10 }, {} },
    { "SP21-vs-20c2", { SpellPower = 21 }, { SpellPower = 20, Crit = 28 } },
    { "SP20c2-vs-21", { SpellPower = 20, Crit = 28 }, { SpellPower = 21 } },
    { "Crit14", { Crit = 14 }, {} },
    { "Crit28", { Crit = 28 }, {} },
    { "Haste10", { Haste = 10 }, {} },
    { "Hit10", { Hit = 10 }, {} },
    { "Hit20-vs-SP12", { Hit = 20 }, { SpellPower = 12 } },
    { "Int10", { Intellect = 10 }, {} },
    { "Int10-vs-SP6", { Intellect = 10 }, { SpellPower = 6 } },
    { "Heal22", { Healing = 22 }, {} },
    { "Heal6-SD11", { Healing = 6, SpellDamage = 11 }, {} },
    { "Sta15", { Stamina = 15 }, {} },
    { "Spirit10", { Spirit = 10 }, {} },
    { "MP5-5", { MP5 = 5 }, {} },
    { "Armor126", { Armor = 126 }, {} },
    { "SpellPen5", { SpellPenetration = 5 }, {} },
    { "Frost20", { FrostPower = 20 }, {} },
    { "WeaponSkill5", { WeaponSkill = 5 }, {} },
    { "plain-vs-plain", {}, {} },
  }
  local TOT = { level = 49, caster = { spellPower = 180, crit = 10.0, hit = 3.0, haste = 4.0, level = 49 },
    bonusDamage = 180, crit = 10.0, haste = 4.0, stats = { Intellect = 160 } }
  local function cell(prof, pair, ctx, mode)
    local spec = { class = prof[1], weightsKey = prof[2], level = 49, context = ctx }
    local j, why, cause = Cst.judge(pair[2], pair[3], spec, TOT, mode)
    if type(j) ~= "table" then return "nil|" .. tostring(cause) .. "|" .. tostring(why), nil end
    return string.format("%s|%.4f|%.4f|%s|%s|%s", tostring(j.state), j.margin * 100, j.band * 100,
      tostring(j.bandSource), tostring(j.driving), tostring(j.context)), j
  end
  local function hashOf(s)
    local h = 7
    for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483647 end
    return h
  end
  local all, noIgnored, flagNoop = {}, 0, 0
  for _, prof in ipairs(PROFILES) do
    for _, pair in ipairs(PAIRS) do
      for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
        local c4, j4 = cell(prof, pair, ctx)
        all[#all + 1] = c4
        if type(j4) == "table" and j4.ignored ~= nil then noIgnored = noIgnored + 1 end
        -- The fifth argument changes nothing unless it carries the flag:
        local cEmpty, jEmpty = cell(prof, pair, ctx, {})
        local cNo, jNo = cell(prof, pair, ctx, { unmeasured = false })
        if cEmpty == c4 and cNo == c4 then flagNoop = flagNoop + 1 end
        if type(jEmpty) == "table" and jEmpty.ignored ~= nil then noIgnored = noIgnored + 1 end
      end
    end
  end
  check(#all == 540, "C. the control grid is 20 pairs x 9 profiles x 3 contexts = 540 cells (got " .. #all .. ")")
  check(noIgnored == 0, "C. no 4-arg (or flagless 5-arg) result carries an `ignored` key (got " .. noIgnored .. ")")
  check(flagNoop == 540, "C. { } and { unmeasured = false } change nothing on the grid (got " .. flagNoop .. "/540)")
  local blob = table.concat(all, "\n")
  check(#blob == GRID_LEN and hashOf(blob) == GRID_HASH,
    "C. the 4-arg C.judge grid is the 4827cc4 snapshot (len " .. #blob .. " hash " .. hashOf(blob)
      .. " vs " .. GRID_LEN .. "/" .. GRID_HASH .. ")")
  local fireProf = { "MAGE", "fire" }
  local pinned = 0
  for _, pair in ipairs(PAIRS) do
    for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
      local key = pair[1] .. "/" .. ctx
      local c = cell(fireProf, pair, ctx)
      check(PARITY[key] == c, "C. 4-arg cell " .. key .. " matches the pinned snapshot (want "
        .. tostring(PARITY[key]) .. ", got " .. tostring(c) .. ")")
      pinned = pinned + 1
    end
  end
  check(pinned == 60, "C. all pinned fire cells were recomputed (got " .. pinned .. ")")

  -- Source scan over the TOC (the shipped set): ONE authority table per lane
  -- passes the flag and only the three models read `mode.unmeasured`.
  local tocF = io.open(root .. "/MightiePack/MightiePack.toc", "r")
  local toc = tocF and tocF:read("*a") or ""
  if tocF then tocF:close() end
  local flagAssign, modeRead, casterModeNames, files = {}, {}, {}, 0
  for line in toc:gmatch("[^\r\n]+") do
    local rel = line:match("^(.+%.lua)%s*$")
    if rel then
      files = files + 1
      local f = io.open(root .. "/MightiePack/" .. rel, "r")
      local text = f and f:read("*a") or ""
      if f then f:close() end
      for _ in text:gmatch("unmeasured%s*=%s*true") do flagAssign[#flagAssign + 1] = rel end
      if text:find("mode%.unmeasured") then modeRead[#modeRead + 1] = rel end
      if text:find("CASTER_MODE") then casterModeNames[#casterModeNames + 1] = rel end
    end
  end
  check(files >= 50, "C. the TOC scan read the shipped .lua files (got " .. files .. ")")
  check(join(flagAssign) == "Modules/Models/TankAuthority.lua,Modules/Models/CasterAuthority.lua,Modules/Models/HealerAuthority.lua,Modules/Models/PhysicalAuthority.lua,Modules/Models/BestSet.lua",
    "C. the ONLY shipped files passing unmeasured = true are the four authority lanes + BestSet (got "
      .. join(flagAssign) .. ")")
  check(join(modeRead) == "Modules/Models/Physical.lua,Modules/Models/Tank.lua,Modules/Models/Caster.lua,Modules/Models/Healer.lua",
    "C. only Physical.lua, Tank.lua, Caster.lua and Healer.lua read mode.unmeasured (got " .. join(modeRead) .. ")")
  check(#casterModeNames == 1 and casterModeNames[1] == "Modules/Models/CasterAuthority.lua",
    "C. only CasterAuthority.lua names CASTER_MODE (got " .. join(casterModeNames) .. ")")
  local caF = io.open(MODELS .. "CasterAuthority.lua", "r")
  local caSrc = caF and caF:read("*a") or ""
  if caF then caF:close() end
  check(caSrc:find("CASTER_MODE = { unmeasured = true }", 1, true) ~= nil,
    "C. CasterAuthority passes the flag through ONE table: CASTER_MODE = { unmeasured = true }")
  local casterF = io.open(MODELS .. "Caster.lua", "r")
  local casterSrc = casterF and casterF:read("*a") or ""
  if casterF then casterF:close() end
  check(casterSrc:find("CASTER_MODE", 1, true) == nil,
    "C. Caster.lua never names CASTER_MODE — it only reads mode.unmeasured")
  check(type(Cst.FLOOR) == "number" and Cst.FLOOR == 0.01,
    "C. C.FLOOR is still the judge's own 1% floor (got " .. tostring(Cst.FLOOR) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- D. THE GATE (S3C-AC4) — A2 arithmetic, FLOOR, judgeState never read
-- ═══════════════════════════════════════════════════════════════════════════
do
  local GATES = {
    { 0.0100, 0.0100, "NOT_UPGRADE", "neu", "margin == band is not above the band" },
    { 0.0101, 0.0100, "UPGRADE", "pos", "margin just above the band upgrades" },
    { 0.0050, 0.0020, "NOT_UPGRADE", "neu", "margin exactly at the 0.5% floor is not above it" },
    { 0.0051, 0.0020, "UPGRADE", "pos", "margin above max(band, 0.5%) upgrades" },
    { 0.0040, 0.0010, "NOT_UPGRADE", "neu", "the 0.5% floor outranks a narrow band" },
    { 0.0040, 0.0040, "NOT_UPGRADE", "neu", "margin == band (both below the floor)" },
    { 0.0000, 0.0000, "NOT_UPGRADE", "neu", "a zero margin is about even" },
    { 0.0060, 0.0100, "NOT_UPGRADE", "neu", "margin below the band is about even" },
    { -0.0040, 0.0040, "NOT_UPGRADE", "neu", "a loss inside the band is about even" },
    { -0.0041, 0.0040, "NOT_UPGRADE", "neg", "a loss just past -band is a net loss (no floor)" },
    { -0.0001, 0.0000, "NOT_UPGRADE", "neg", "a zero-band loss is decisive (A2 has no floor on losses)" },
    { 0.0004, 0.0000, "NOT_UPGRADE", "neu", "a zero-band gain under 0.5% is about even" },
  }
  for _, g in ipairs(GATES) do
    local token, state = CAu.gate(g[1], g[2])
    check(token == g[3] and state == g[4],
      "D. gate(" .. g[1] .. ", " .. g[2] .. "): " .. g[3] .. "/" .. g[4] .. " — " .. g[5]
        .. " (got " .. tostring(token) .. "/" .. tostring(state) .. ")")
  end
  local tn, sn = CAu.gate(nil, 0.01)
  check(tn == nil and sn == nil, "D. gate(nil, band) returns nil")
  local tb, sb = CAu.gate(0.02, nil)
  check(tb == nil and sb == nil, "D. gate(margin, nil) returns nil")
  check(CAu.FLOOR == 0.005, "D. CA.FLOOR is 0.005")
  check(Cst.FLOOR == 0.01, "D. C.FLOOR is still 0.01 (the judge's own symmetric floor)")

  -- judgeState is recorded and never read for the verdict (F2): fire Crit 1%
  -- is SIDEGRADE to the judge (under its 1% floor) and an Upgrade to A2;
  -- fire Int 10 vs SpellPower 6 is SIDEGRADE to the judge and a net loss to A2.
  local t, c, d = decide({ Crit = 14 }, {}, sFire)
  check(t == "UPGRADE" and c == "caster DPS +1.0%",
    "D. F2: fire Crit 1% upgrades under A2 (got " .. fmt(t, c) .. ")")
  check(type(d) == "table" and d.casterAuthority and d.casterAuthority.judgeState == "SIDEGRADE",
    "D. F2: the judge's own state is recorded as SIDEGRADE (got "
      .. tostring(d and d.casterAuthority and d.casterAuthority.judgeState) .. ")")
  local t2, c2, d2 = decide({ Intellect = 10 }, { SpellPower = 6 }, sFire)
  check(t2 == "NOT_UPGRADE" and c2 == "net loss (caster DPS -0.5%)",
    "D. F2: fire Int 10 vs SpellPower 6 is a net loss under A2 (got " .. fmt(t2, c2) .. ")")
  check(type(d2) == "table" and d2.casterAuthority and d2.casterAuthority.judgeState == "SIDEGRADE",
    "D. F2: judgeState is SIDEGRADE while the authority says net loss")
  check(d2.casterAuthority.state == "neg" and d2.casterAuthority.upgrade == false,
    "D. the authority records its own state (neg), never the judge's")
  -- The gate is the only reader of margin/band: CA.gate takes two numbers.
  local gf = io.open(MODELS .. "CasterAuthority.lua", "r")
  local gaSrc = gf and gf:read("*a") or ""
  if gf then gf:close() end
  check(gaSrc:find("function CA.gate(margin, band)", 1, true) ~= nil,
    "D. CA.gate is the A2 gate on (margin, band)")
  check(gaSrc:find("max(band, CA.FLOOR)", 1, true) ~= nil,
    "D. the gain floor is max(band, CA.FLOOR)")
  check(gaSrc:find("margin < -band", 1, true) ~= nil,
    "D. the loss rule is margin < -band")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- E. CORPUS ANCHORS (S3C-AC6) — §12.1 at the declared L48 totals
-- ═══════════════════════════════════════════════════════════════════════════
do
  local ROWS = {
    { "Pads vs Khan", PADS_S, KHAN_S, "UPGRADE",
      "caster DPS +1.4% (Agility, Stamina, Armor not measured for casters)",
      1.3634, 0.3116, "spell power", "Agility,Stamina,Armor", "UPGRADE" },
    { "Khan vs Pads", KHAN_S, PADS_S, "NOT_UPGRADE",
      "net loss (caster DPS -1.4%) (Agility, Stamina, Armor not measured for casters)",
      -1.3590, 0.3104, "spell power", "Agility,Stamina,Armor", "NOT_UPGRADE" },
    { "Cloak vs Cape", CLOAK_S, CAPE_S, "UPGRADE",
      "caster DPS +0.6% (Agility, Stamina, Armor, Healing not measured for casters)",
      0.5973, 0.1334, "spell power", "Agility,Stamina,Armor,Healing", "SIDEGRADE" },
    { "Cape vs Cloak", CAPE_S, CLOAK_S, "NOT_UPGRADE",
      "net loss (caster DPS -0.6%) (Agility, Stamina, Armor, Healing not measured for casters)",
      -0.5963, 0.1332, "spell power", "Agility,Stamina,Armor,Healing", "SIDEGRADE" },
  }
  for _, row in ipairs(ROWS) do
    for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
      local spec = specFor("WARLOCK", "affliction", ctx, 48)
      local t, c, d = CAu.decide(row[2], row[3], spec, base48(), "Shoulder")
      local a = type(d) == "table" and d.casterAuthority or nil
      check(t == row[4], "E. " .. row[1] .. " " .. ctx .. ": token " .. row[4] .. " (got " .. tostring(t) .. ")")
      check(c == row[5], "E. " .. row[1] .. " " .. ctx .. ": clause + tail exact (want " .. row[5]
        .. ", got " .. tostring(c) .. ")")
      check(a ~= nil and near(a.margin, row[6] / 100, 1e-6),
        "E. " .. row[1] .. " " .. ctx .. ": margin (want " .. row[6] .. "%, got "
          .. tostring(a and a.margin * 100) .. ")")
      check(a ~= nil and near(a.band, row[7] / 100, 1e-6),
        "E. " .. row[1] .. " " .. ctx .. ": band (want " .. row[7] .. "%, got "
          .. tostring(a and a.band * 100) .. ")")
      check(a ~= nil and a.driving == row[8] and join(a.ignored) == row[9] and a.judgeState == row[10],
        "E. " .. row[1] .. " " .. ctx .. ": driving/ignored/judgeState (got " .. tostring(a and a.driving)
          .. " / " .. tostring(a and join(a.ignored)) .. " / " .. tostring(a and a.judgeState) .. ")")
      check(a ~= nil and a.level == 48 and a.bracket == "45-49" and a.weightsKey == "affliction"
        and a.context == ctx,
        "E. " .. row[1] .. " " .. ctx .. ": level 48, bracket 45-49, weightsKey affliction, context " .. ctx)
    end
  end
  -- The same pairs on MAGE fire and PRIEST shadow (§12.1).
  local function side(prof, wantPads, wantCloak, padsM, cloakM)
    local spec = specFor(prof[1], prof[2], "dungeon", 48)
    local t1, c1, d1 = CAu.decide(PADS_S, KHAN_S, spec, base48(), "Shoulder")
    check(t1 == "UPGRADE" and c1:find("caster DPS " .. wantPads, 1, true) == 1,
      "E. " .. prof[2] .. " Pads vs Khan: " .. wantPads .. " clause (got " .. fmt(t1, c1) .. ")")
    check(d1 and d1.casterAuthority and near(d1.casterAuthority.margin, padsM / 100, 1e-6),
      "E. " .. prof[2] .. " Pads vs Khan margin " .. padsM .. "% (got "
        .. tostring(d1 and d1.casterAuthority and d1.casterAuthority.margin * 100) .. ")")
    local t2, c2, d2 = CAu.decide(CLOAK_S, CAPE_S, spec, base48(), "Shoulder")
    check(t2 == "UPGRADE" and c2:find("caster DPS " .. wantCloak, 1, true) == 1,
      "E. " .. prof[2] .. " Cloak vs Cape: " .. wantCloak .. " clause (got " .. fmt(t2, c2) .. ")")
    check(d2 and d2.casterAuthority and near(d2.casterAuthority.margin, cloakM / 100, 1e-6),
      "E. " .. prof[2] .. " Cloak vs Cape margin " .. cloakM .. "% (got "
        .. tostring(d2 and d2.casterAuthority and d2.casterAuthority.margin * 100) .. ")")
  end
  side({ "MAGE", "fire" }, "+1.5%", "+0.7%", 1.5020914103496, 0.67155927126304)
  side({ "PRIEST", "shadow" }, "+1.4%", "+0.6%", 1.3633, 0.5974)

  -- The evaluate-level control: armed vs `Verdict.casterAuthority = nil`.
  local ev, er, ed = evaluate(PADS, KHAN, sAffL48, nil, "Shoulder", base48())
  check(ev == "UPGRADE" and er == "caster DPS +1.4% (Agility, Stamina, Armor not measured for casters)",
    "E. evaluate (affliction, L48): the authority clause (got " .. fmt(ev, er) .. ")")
  check(type(ed) == "table" and type(ed.casterAuthority) == "table",
    "E. evaluate: d.casterAuthority rides the answer")
  local sAffNoTal = specFor("WARLOCK", "affliction", "leveling", 48, { profileSource = false })
  local AFF_CAVEAT = " — Spell Penetration is named, not measured: it is not ranked for Affliction and no price is invented for it."
  local cv, cr = control(PADS, KHAN, sAffNoTal, nil, "Shoulder", base48())
  check(cv == "UPGRADE" and cr == "decided by Spell Damage & Intellect & Spirit [Affliction]" .. AFF_CAVEAT,
    "E. evaluate control (authority nil): today's ladder answer (got " .. fmt(cv, cr) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- F. WORDS IN THE MARGIN (S3C-AC7, S3C-AC9) — §12.2's rows
-- ═══════════════════════════════════════════════════════════════════════════
do
  local function row(label, cand, eq, spec, tok, clause, margin, band, judgeState)
    local t, c, d = decide(cand, eq, spec, base49(), "Shoulder")
    local a = type(d) == "table" and d.casterAuthority or nil
    check(t == tok, "F. " .. label .. ": token " .. tok .. " (got " .. tostring(t) .. ")")
    check(c == clause, "F. " .. label .. ": clause exact (want " .. clause .. ", got " .. tostring(c) .. ")")
    if margin ~= nil then
      check(a ~= nil and near(a.margin, margin / 100, 1e-6),
        "F. " .. label .. ": margin " .. margin .. "% (got " .. tostring(a and a.margin * 100) .. ")")
    end
    if band ~= nil then
      check(a ~= nil and near(a.band, band / 100, 1e-6),
        "F. " .. label .. ": band " .. band .. "% (got " .. tostring(a and a.band * 100) .. ")")
    end
    if judgeState ~= nil then
      check(a ~= nil and a.judgeState == judgeState,
        "F. " .. label .. ": judgeState " .. judgeState .. " (got " .. tostring(a and a.judgeState) .. ")")
    end
  end
  row("SpellPower 10 vs plain (fire)", { SpellPower = 10 }, {}, sFire, "UPGRADE",
    "caster DPS +1.5%", 1.5331, 0.4254, "UPGRADE")
  row("Crit 1% vs plain (fire)", { Crit = 14 }, {}, sFire, "UPGRADE",
    "caster DPS +1.0%", 0.9909909910, 0.1234110823, "SIDEGRADE")
  row("Crit 2% vs plain (fire)", { Crit = 28 }, {}, sFire, "UPGRADE",
    "caster DPS +2.0%", 1.9819819820, 0.2468221646, "UPGRADE")
  row("Haste 10 vs plain (fire)", { Haste = 10 }, {}, sFire, "UPGRADE",
    "caster DPS +0.8%", 0.8267, 0.1340, "SIDEGRADE")
  row("Haste 10 vs plain (affliction)",
    { Haste = 10 }, {}, specFor("WARLOCK", "affliction", "leveling"), "UPGRADE",
    "caster DPS +0.5%", 0.4854, 0.1305, "SIDEGRADE")
  for _, cl in ipairs({
    { "leveling", 1.0101, 0.0000, "caster DPS +1.0%" },
    { "dungeon", 1.0309, 0.0000, "caster DPS +1.0%" },
    { "raid", 1.1628, 0.0000, "caster DPS +1.2%" },
  }) do
    row("Hit 10 vs plain (" .. cl[1] .. ")", { Hit = 10 }, {}, specFor("MAGE", "fire", cl[1]), "UPGRADE",
      cl[4], cl[2], cl[3], "UPGRADE")
  end
  row("Hit 20 vs SpellPower 12 (fire, leveling)", { Hit = 20 }, { SpellPower = 12 }, sFire,
    "NOT_UPGRADE", "net loss (caster DPS -0.8%)", -0.8482, 0.5157, "SIDEGRADE")
  row("Hit 20 vs SpellPower 12 (fire, dungeon)", { Hit = 20 }, { SpellPower = 12 }, sFireDun,
    "NOT_UPGRADE", "about even (caster DPS +0.2% · band ±0.5%)", 0.1842, 0.5210, "SIDEGRADE")
  row("Intellect 10 vs plain (fire)", { Intellect = 10 }, {}, sFire, "UPGRADE",
    "caster DPS +0.4%", 0.3882909060, 0.1843483251, "SIDEGRADE")
  row("Intellect 10 vs SpellPower 6 (fire)", { Intellect = 10 }, { SpellPower = 6 }, sFire,
    "NOT_UPGRADE", "net loss (caster DPS -0.5%)", -0.5334507194, 0.2046157601, "SIDEGRADE")
  row("Crit 1% vs Haste 1% (fire)", { Crit = 14 }, { Haste = 10 }, sFire, "NOT_UPGRADE",
    "about even (caster DPS +0.2% · band ±0.1%)", 0.1560722393, 0.1352, "SIDEGRADE")
  row("Spirit 5 + Intellect 5 vs plain (fire)", { Spirit = 5, Intellect = 5 }, {}, sFire,
    "UPGRADE", "caster DPS +0.2% (Spirit not measured for casters)",
    0.1940516531, 0.0920803626, "SIDEGRADE")
  -- S3C-AC9: Healing excess.
  row("Healing 6 + SpellDamage 11 (fire)", { Healing = 6, SpellDamage = 11 }, {}, sFire,
    "UPGRADE", "caster DPS +1.7%", 1.6864, 0.4680, "UPGRADE")
  row("Healing 6 + SpellDamage 6 (fire)", { Healing = 6, SpellDamage = 6 }, {}, sFire,
    "UPGRADE", "caster DPS +0.9%", 0.9199, 0.2552, "SIDEGRADE")
  row("Healing 22 (fire)", { Healing = 22 }, {}, sFire, "NOT_UPGRADE",
    "about even (caster DPS +0.0% · band ±0.0%) (Healing not measured for casters)",
    0.0000, 0.0000, "SIDEGRADE")
  row("Stamina 15 (fire)", { Stamina = 15 }, {}, sFire, "NOT_UPGRADE",
    "about even (caster DPS +0.0% · band ±0.0%) (Stamina not measured for casters)")
  row("Spirit 10 (fire)", { Spirit = 10 }, {}, sFire, "NOT_UPGRADE",
    "about even (caster DPS +0.0% · band ±0.0%) (Spirit not measured for casters)")
  row("MP5 5 (fire)", { MP5 = 5 }, {}, sFire, "NOT_UPGRADE",
    "about even (caster DPS +0.0% · band ±0.0%) (MP5 not measured for casters)")
  row("SpellPenetration 5 (fire)", { SpellPenetration = 5 }, {}, sFire, "NOT_UPGRADE",
    "about even (caster DPS +0.0% · band ±0.0%) (Spell Penetration not measured for casters)")
  row("FrostPower 20 (fire)", { FrostPower = 20 }, {}, sFire, "NOT_UPGRADE",
    "about even (caster DPS +0.0% · band ±0.0%) (Frost Power not measured for casters)")
  row("Armor 126 (affliction)", { Armor = 126 }, {}, specFor("WARLOCK", "affliction", "leveling"),
    "NOT_UPGRADE", "about even (caster DPS +0.0% · band ±0.0%) (Armor not measured for casters)")
  -- The 4-arg path of the Healing pair is unchanged (moves_unpriced, no flag).
  local j, why, cause = Cst.judge({ Healing = 22 }, {}, sFire, base49())
  check(j == nil and cause == "moves_unpriced" and why:find("Healing", 1, true) ~= nil,
    "F. 4-arg Healing 22 stays moves_unpriced naming Healing (got " .. tostring(cause) .. ": "
      .. tostring(why) .. ")")
  local j3, why3, cause3 = Cst.judge({ Healing = 6, SpellDamage = 11 }, {}, sFire, base49())
  check(type(j3) == "table" and cause3 == nil,
    "F. 4-arg Healing 6 + SpellDamage 11 answers (damage half priced) (got " .. tostring(cause3) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- G. PER-PROFILE PRICED SET (S3C-AC8) — the profile sweep of §13
-- ═══════════════════════════════════════════════════════════════════════════
do
  local SWEEP = {
    { "SHAMAN", "elemental", "NOT_UPGRADE",
      "net loss (caster DPS -0.2%) (Shadow Power not measured for casters)", -0.1880359023, 0.0564107707 },
    { "DRUID", "balance", "NOT_UPGRADE",
      "net loss (caster DPS -0.2%) (Shadow Power not measured for casters)", -0.1773527121, 0.0532058136 },
    { "MAGE", "arcane", "NOT_UPGRADE",
      "net loss (caster DPS -0.9%) (Shadow Power not measured for casters)", -0.8964430648, 0.2302154868 },
    { "MAGE", "fire", "NOT_UPGRADE",
      "net loss (caster DPS -0.4%) (Shadow Power not measured for casters)", -0.3875405069, 0.1835979260 },
    { "MAGE", "frost", "NOT_UPGRADE",
      "net loss (caster DPS -0.2%) (Shadow Power not measured for casters)", -0.1871, 0.0561 },
    { "WARLOCK", "affliction", "UPGRADE", "caster DPS +3.1%", 3.0775, 0.8763 },
    { "WARLOCK", "demonology", "UPGRADE", "caster DPS +2.1%", 2.0961577732, 0.6108948785 },
    { "WARLOCK", "destruction", "UPGRADE", "caster DPS +0.9%", 0.9187, 0.4724 },
    { "PRIEST", "shadow", "UPGRADE", "caster DPS +3.1%", 3.0638, 0.8749 },
  }
  for _, r in ipairs(SWEEP) do
    local spec = specFor(r[1], r[2], "dungeon")
    local t, c, d = decide({ ShadowPower = 20 }, { Intellect = 10 }, spec, base49(), "Shoulder")
    local a = type(d) == "table" and d.casterAuthority or nil
    check(t == r[3], "G. " .. r[2] .. ": token " .. r[3] .. " (got " .. tostring(t) .. ")")
    check(c == r[4], "G. " .. r[2] .. ": clause exact (want " .. r[4] .. ", got " .. tostring(c) .. ")")
    check(a ~= nil and near(a.margin, r[5] / 100, 1e-6) and near(a.band, r[6] / 100, 1e-6),
      "G. " .. r[2] .. ": margin/band (got " .. tostring(a and a.margin * 100) .. "/"
        .. tostring(a and a.band * 100) .. ")")
    check(a ~= nil and a.weightsKey == r[2],
      "G. " .. r[2] .. ": detail weightsKey is the profile (got " .. tostring(a and a.weightsKey) .. ")")
  end
  -- The same word priced for four profiles and named for five: the tail is
  -- the family-wide wording (F6), and the priced words are the profile's own.
  local named = 0
  for _, r in ipairs(SWEEP) do
    local _, c = decide({ ShadowPower = 20 }, { Intellect = 10 }, specFor(r[1], r[2], "dungeon"),
      base49(), "Shoulder")
    if c:find("(Shadow Power not measured for casters)", 1, true) then named = named + 1 end
  end
  check(named == 5, "G. Shadow Power is unmeasured-named for exactly the 5 non-shadow profiles (got "
    .. named .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- H. WEAPONS (S3C-AC10) — slot matrix, weapon words, glove line, record
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(CAu.owns(sFire, "Main Hand") == true, "H. owns(spec, Main Hand) == true (A7(d) Phase 0 stat stick)")
  check(CAu.owns(sFire, "Ranged") == false, "H. owns(spec, Ranged) == false")
  local fireProf = Cst.profileFor(sFire)
  for _, w in ipairs({ "WeaponDps", "WeaponSpeed", "WeaponSkill", "WandDps" }) do
    check(Cst.wordClass(w, fireProf, MODE) == "refused", "H. " .. w .. " is refused under the mode")
  end
  -- { WeaponSkill, Intellect }: the walk names the refused word, not Intellect.
  local t, c, d, fb = decide({ WeaponSkill = 5, Intellect = 5 }, {}, sFireDun, base49(), "Shoulder")
  check(t == nil and c == nil and d == nil and type(fb) == "table" and fb.word == "WeaponSkill"
    and fb.cause == "moves_unpriced" and fb.suffix == true and fb.axis == "casterDps"
    and type(fb.ignored) == "table" and #fb.ignored == 0,
    "H. { WeaponSkill, Intellect } names WeaponSkill (got " .. tostring(fb and fb.word) .. ")")
  -- A mixed pair records the ignored word beside the refused one.
  local _, _, _, fb2 = decide({ Armor = 126, WeaponDps = 5 }, {}, sFireDun, base49(), "Shoulder")
  check(type(fb2) == "table" and fb2.word == "WeaponDps" and join(fb2.ignored) == "Armor",
    "H. a mixed pair records ignored beside the refused word (got " .. tostring(fb2 and fb2.word)
      .. " / " .. tostring(fb2 and join(fb2.ignored)) .. ")")
  for w, want in pairs({ WeaponDps = "WeaponDps", WeaponSpeed = "WeaponSpeed", WandDps = "WandDps" }) do
    local _, _, _, f = decide({ [w] = 5 }, {}, sFireDun, base49(), "Shoulder")
    check(type(f) == "table" and f.word == want, "H. " .. w .. " refuses naming " .. want .. " (got "
      .. tostring(f and f.word) .. ")")
  end
  -- The +5 Sword Skill glove at evaluate level (§7 row 14).
  local GLOVE_SWORD = { "Glove of the Sword", "Soulbound", "Hands", "Plate", "300 Armor", "+5 Sword Skill" }
  local GLOVE_PLAIN = { "Plain Glove", "Soulbound", "Hands", "Plate", "300 Armor" }
  local av, ar, ad = evaluate(GLOVE_SWORD, GLOVE_PLAIN, sFireDun, nil, "Hands")
  local FIRE_CAVEAT = " — Spell Penetration is named, not measured: it is not ranked for Fire and no price is invented for it."
  check(av == "NOT_UPGRADE"
    and ar == "nothing ranked moves either way [Fire (talents)]" .. FIRE_CAVEAT .. " — judged by priority — weapon skill not measured for casters",
    "H. the Sword Skill glove line exact (got " .. fmt(av, ar) .. ")")
  local fbg = type(ad) == "table" and ad.casterFallback or nil
  check(type(fbg) == "table", "H. the glove carries d.casterFallback")
  if type(fbg) == "table" then
    check(fbg.axis == "casterDps", "H. fallback.axis = casterDps (got " .. tostring(fbg.axis) .. ")")
    check(fbg.word == "WeaponSkill", "H. fallback.word = WeaponSkill (got " .. tostring(fbg.word) .. ")")
    check(fbg.cause == "moves_unpriced", "H. fallback.cause = moves_unpriced (got " .. tostring(fbg.cause) .. ")")
    check(fbg.suffix == true, "H. fallback.suffix = true")
    check(fbg.context == "dungeon", "H. fallback.context = dungeon (got " .. tostring(fbg.context) .. ")")
    check(type(fbg.ignored) == "table" and #fbg.ignored == 0, "H. fallback.ignored = {} for a weapon word")
    check(type(fbg.why) == "string" and fbg.why ~= "", "H. fallback.why is the model's own sentence")
    check(fbg.posture == nil, "H. no posture on a caster fallback")
  end
  check(type(ad) == "table" and ad.casterAuthority == nil, "H. d.casterAuthority is absent on a fallback")
  -- A weapon pair is never owned: today's weapon path answers, unchanged.
  local STAFF = { "Test Staff", "Two-Hand", "Staff", "Speed 3.00", "(40.0 damage per second)",
    "+10 Intellect", "+12 Spell Power" }
  local DAGGER = { "Test Dagger", "One-Hand", "Dagger", "Speed 1.80", "(30.0 damage per second)",
    "+5 Intellect" }
  local WAND = { "Test Wand", "Ranged", "Wand", "Speed 1.50", "(20.0 damage per second)",
    "+3 Spell Power" }
  local function sameWeapon(label, cand, eq, slot)
    local bv, br = control(cand, eq, sFireDun, nil, slot)
    local wv, wr, wd = evaluate(cand, eq, sFireDun, nil, slot)
    check(bv == wv and br == wr, "H. " .. label .. ": byte-identical to the control (" .. fmt(wv, wr) .. ")")
    check(type(wd) ~= "table" or (wd.casterAuthority == nil and wd.casterFallback == nil),
      "H. " .. label .. ": no caster authority record")
    return wv, wr
  end
  local FIRE_CAVEAT = " — Spell Penetration is named, not measured: it is not ranked for Fire and no price is invented for it."
  local sv, sr = sameWeapon("staff vs dagger (Main Hand)", STAFF, DAGGER, "Main Hand")
  check(sv == "UPGRADE" and sr == "decided by Spell Damage & Fire Damage [Fire (talents)]" .. FIRE_CAVEAT,
    "H. staff vs dagger answers as at 4827cc4 (got " .. fmt(sv, sr) .. ")")
  local wv, wr = sameWeapon("wand vs staff (Ranged)", WAND, STAFF, "Ranged")
  check(wv == "NOT_UPGRADE" and wr == "decided by Spell Damage & Fire Damage [Fire (talents)]" .. FIRE_CAVEAT,
    "H. wand vs staff answers as at 4827cc4 (got " .. fmt(wv, wr) .. ")")
  -- compareWeapon and the legacy caster weapon seam are still there.
  local vf = io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r")
  local vsrc = vf and vf:read("*a") or ""
  if vf then vf:close() end
  check(vsrc:find("function Verdict.compareWeapon", 1, true) ~= nil, "H. compareWeapon is still defined")
  check(vsrc:find("arbitrateModel(tierCand, tierEq, spec, totals)", 1, true) ~= nil,
    "H. the legacy caster weapon seam is still wired")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- I. FALLBACK + A3 (S3C-AC11)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sDun = sFireDun
  local t, c, d, fb = decide({ WeaponSkill = 5 }, {}, sDun)
  check(t == nil and c == nil and d == nil and type(fb) == "table" and fb.cause == "moves_unpriced"
    and fb.word == "WeaponSkill" and fb.suffix == true and fb.axis == "casterDps"
    and fb.context == "dungeon" and type(fb.ignored) == "table",
    "I. moves_unpriced record shape")
  local _, _, _, fbu = decide({ Xyz = 5 }, {}, sDun)
  check(type(fbu) == "table" and fbu.cause == "moves_unpriced" and fbu.word == "Xyz" and fbu.suffix == true,
    "I. an unknown word is moves_unpriced naming Xyz (got " .. tostring(fbu and fbu.word) .. ")")

  local _, _, _, fbn = decide({}, {}, sDun)
  check(type(fbn) == "table" and fbn.cause == "moves_nothing" and fbn.word == nil and fbn.suffix == false,
    "I. moves_nothing: no word, suffix false (got " .. tostring(fbn and fbn.cause) .. ")")
  local _, _, _, fbnt = CAu.decide({ SpellPower = 10 }, {}, sDun, nil, "Shoulder")
  check(type(fbnt) == "table" and fbnt.cause == "no_totals" and fbnt.word == nil and fbnt.suffix == false,
    "I. no_totals (got " .. tostring(fbnt and fbnt.cause) .. ")")
  local _, _, _, fbs = CAu.decide({ SpellPower = 10 }, {}, sDun, { secret = true }, "Shoulder")
  check(type(fbs) == "table" and fbs.cause == "secret_totals" and fbs.word == nil and fbs.suffix == false,
    "I. secret_totals (got " .. tostring(fbs and fbs.cause) .. ")")
  local _, _, _, fbi = CAu.decide({ SpellPower = 10 }, {}, sDun, { level = 49 }, "Shoulder")
  check(type(fbi) == "table" and fbi.cause == "incomplete_totals" and fbi.word == nil and fbi.suffix == false,
    "I. incomplete_totals (got " .. tostring(fbi and fbi.cause) .. ")")

  -- raise / no_output / no_model, through a stubbed model.
  local origJudge = Cst.judge
  Cst.judge = function() error("boom") end
  local _, _, _, fbr = CAu.decide({ SpellPower = 10 }, {}, sDun, base49(), "Shoulder")
  check(type(fbr) == "table" and fbr.cause == "raise" and fbr.suffix == false and fbr.word == nil,
    "I. raise (got " .. tostring(fbr and fbr.cause) .. ")")
  Cst.judge = function() return { model = "caster", state = "SIDEGRADE", reason = "x" } end
  local _, _, _, fbo = CAu.decide({ SpellPower = 10 }, {}, sDun, base49(), "Shoulder")
  check(type(fbo) == "table" and fbo.cause == "no_output" and fbo.suffix == false,
    "I. no_output (got " .. tostring(fbo and fbo.cause) .. ")")
  Cst.judge = origJudge
  -- no_model: `CA.owns` itself asks `Caster.applies`, so the model cannot be
  -- absent through `pkg.Models` alone — stub `applies` true and drop `judge`
  -- (the authority's own `casterModel()` refuses a model without a judge).
  local savedApplies, savedJudge = Cst.applies, Cst.judge
  Cst.applies = function() return true end
  Cst.judge = nil
  local _, _, _, fbm = CAu.decide({ SpellPower = 10 }, {}, sDun, base49(), "Shoulder")
  Cst.applies, Cst.judge = savedApplies, savedJudge
  check(type(fbm) == "table" and fbm.cause == "no_model" and fbm.axis == nil and fbm.suffix == false,
    "I. no_model: axis nil, suffix false (got " .. tostring(fbm and fbm.cause) .. "/"
      .. tostring(fbm and fbm.axis) .. ")")
  check(CAu.decide({ SpellPower = 10 }, {}, sDun, base49(), "Shoulder") ~= nil,
    "I. the model is restored after the no_model leg")

  -- The A3 sentence bytes, through evaluate: a refused word appends the
  -- sentence; a structural refusal appends nothing; no tail on a fallback.
  local WSF = { "A", "Plate", "400 Armor", "+9 Intellect", "+5 Sword Skill" }
  local SPI5 = { "B", "Plate", "400 Armor", "+5 Spirit" }
  local av, ar, ad = evaluate(WSF, SPI5, sDun)
  check(av == "TRADE_OFF", "I. the WSkill/Int-vs-Spirit pair keeps the ladder's TRADE_OFF (got "
    .. fmt(av, ar) .. ")")
  local FIRE_CAVEAT = " — Spell Penetration is named, not measured: it is not ranked for Fire and no price is invented for it."
  check(ar == "decided by Intellect [Fire (talents)] — +Intellect vs −Spirit" .. FIRE_CAVEAT .. " — judged by priority — weapon skill not measured for casters",
    "I. the A3 sentence bytes exact (got " .. tostring(ar) .. ")")
  check(type(ad) == "table" and type(ad.casterFallback) == "table"
    and ad.casterFallback.cause == "moves_unpriced" and ad.casterFallback.word == "WeaponSkill"
    and ad.casterFallback.suffix == true and ad.casterAuthority == nil,
    "I. evaluate records d.casterFallback and no d.casterAuthority")
  check(tostring(ar):find(" not measured for casters)", 1, true) == nil
    and tostring(ar):find("judged by priority", 1, true) ~= nil,
    "I. no ignored tail rides a fallback line (the A3 sentence is not a tail)")

  local pv, pr, pd = evaluate({ "A", "Plate", "400 Armor" }, { "B", "Plate", "400 Armor" }, sDun)
  check(pv == "NOT_UPGRADE" and pv ~= nil, "I. a structural fallback still takes the ladder's answer (got "
    .. fmt(pv, pr) .. ")")
  check(type(pd) == "table" and type(pd.casterFallback) == "table"
    and pd.casterFallback.cause == "moves_nothing" and pd.casterFallback.suffix == false
    and pd.casterAuthority == nil,
    "I. plain vs plain: d.casterFallback cause moves_nothing, no suffix, no d.casterAuthority (got "
      .. tostring(type(pd) == "table" and pd.casterFallback and pd.casterFallback.cause) .. ")")
  check(tostring(pr):find("judged by priority", 1, true) == nil,
    "I. a structural fallback appends no A3 sentence (got " .. tostring(pr) .. ")")

  -- ChestAdvisor.FALLBACK_TAILS gained the caster tail: the rendered line splits
  -- the A3 sentence off once (one sentence on the line).
  local F = "Upgrade — decided by Spell Damage & Fire Damage [Fire (talents)] — judged by priority — weapon skill not measured for casters"
  local sent, base = CA._fallbackSentence(F)
  check(sent == " — judged by priority — weapon skill not measured for casters",
    "I. _fallbackSentence splits the caster A3 sentence off (got " .. tostring(sent) .. ")")
  check(base == "Upgrade — decided by Spell Damage & Fire Damage [Fire (talents)]",
    "I. _fallbackSentence leaves the ladder reason whole (got " .. tostring(base) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- J. DATA HONESTY (S3C-AC14)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sDun = sFireDun
  check(type(Cst.STAMP) == "table", "J. C.STAMP is a table")
  check(Cst.STAMP.state == "formula-derived from a declared sheet",
    "J. C.STAMP.state (got " .. tostring(Cst.STAMP.state) .. ")")
  check(Cst.STAMP.verified == false, "J. C.STAMP.verified == false")
  check(Cst.STAMP.unverified == true, "J. C.STAMP.unverified == true")
  check(type(Cst.STAMP.states) == "table" and #Cst.STAMP.states == 3
    and Cst.STAMP.states[1] == "measured on live characters"
    and Cst.STAMP.states[2] == "formula-derived from a declared sheet"
    and Cst.STAMP.states[3] == "unverified",
    "J. C.STAMP carries A5's three-state vocabulary")
  check(type(Cst.STAMP.measuredCells) == "table" and #Cst.STAMP.measuredCells == 0,
    "J. C.STAMP.measuredCells is empty — nothing is measured on live characters")
  check(type(Cst.STAMP.declaredCells) == "table" and #Cst.STAMP.declaredCells > 0,
    "J. C.STAMP.declaredCells names the declared sheet")

  local _, _, det = decide({ SpellPower = 10 }, {}, sDun, base49(), "Shoulder")
  check(type(det) == "table" and det.casterAuthority ~= nil
    and rawequal(det.casterAuthority.stamp, Cst.STAMP),
    "J. d.casterAuthority.stamp is C.STAMP")

  -- withCasterTotals: totals.caster present -> zero reads; else cache, else ONE
  -- ReadTotals per epoch (the snapshot serves the rest of the epoch).
  local origRT = Cst.ReadTotals
  local reads = 0
  Cst.ReadTotals = function(...) reads = reads + 1; return origRT(...) end
  local withCaster = { level = 49, caster = { spellPower = 180, crit = 10, hit = 3, haste = 4, level = 49 } }
  local t1, c1 = CAu.decide({ SpellPower = 10 }, {}, sDun, withCaster, "Chest")
  local t2, c2 = CAu.decide({ Crit = 14 }, {}, sDun, withCaster, "Chest")
  check(reads == 0, "J. totals.caster present: zero C.ReadTotals calls (got " .. reads .. ")")
  check(t1 == "UPGRADE" and c1 == "caster DPS +1.5%", "J. totals.caster answers (got " .. fmt(t1, c1) .. ")")
  check(t2 == "UPGRADE" and c2 == "caster DPS +1.0%", "J. totals.caster answers the next pair")

  -- Cache reuse: a pre-set _cachedCaster is used with zero reads.
  local savedCache = Cst._cachedCaster
  Cst._cachedCaster = { spellPower = 180, crit = 10.0, hit = 3.0, haste = 4.0, level = 49 }
  local live = { level = 49, bonusDamage = 180, crit = 10.0, haste = 4.0, stats = { Intellect = 160 } }
  local r1, rc1 = CAu.decide({ SpellPower = 10 }, {}, sDun, live, "Chest")
  check(reads == 0, "J. a cached snapshot: zero C.ReadTotals calls (got " .. reads .. ")")
  check(r1 == "UPGRADE" and rc1 == "caster DPS +1.5%", "J. the cached snapshot answers (got " .. fmt(r1, rc1) .. ")")

  -- No cache and no totals.caster: ONE ReadTotals for the first pair; the
  -- snapshot serves the rest of the epoch (4 more pairs -> still 1 read).
  Cst._cachedCaster = nil
  local spCalls = 0
  local savedSP = rawget(_G, "GetSpellBonusDamage")
  _G.GetSpellBonusDamage = function() spCalls = spCalls + 1; return 180 end
  local savedCrit = rawget(_G, "GetSpellCritChance")
  _G.GetSpellCritChance = function() return 10.0 end
  local savedHaste = rawget(_G, "UnitSpellHaste")
  _G.UnitSpellHaste = function() return 4.0 end
  reads = 0
  local pairs5 = {
    { SpellPower = 10 }, { Crit = 14 }, { Haste = 10 }, { SpellPower = 12 }, { Intellect = 10 },
  }
  local okAll = 0
  for _, cand in ipairs(pairs5) do
    local tt = CAu.decide(cand, {}, sDun, live, "Chest")
    if tt ~= nil then okAll = okAll + 1 end
  end
  check(reads == 1, "J. live-style totals: ONE C.ReadTotals per epoch for 5 pairs (got " .. reads .. ")")
  check(okAll == 5, "J. all 5 pairs answered off the one snapshot (got " .. okAll .. ")")
  check(spCalls >= 1, "J. the client spell-power read ran (got " .. spCalls .. ")")
  _G.GetSpellBonusDamage = savedSP
  _G.GetSpellCritChance = savedCrit
  _G.UnitSpellHaste = savedHaste
  Cst.ReadTotals = origRT
  Cst._cachedCaster = savedCache

  -- Nil / secret / incomplete totals are passed through untouched -> the
  -- model's own refusals -> the ladder (no authority record).
  local _, _, _, fbn = CAu.decide({ SpellPower = 10 }, {}, sDun, nil, "Chest")
  check(type(fbn) == "table" and fbn.cause == "no_totals",
    "J. nil totals -> no_totals with no read (got " .. tostring(fbn and fbn.cause) .. ")")

  -- The model's own bonusDamage + crit fallback still answers when no snapshot
  -- is available (no totals.caster, no ReadTotals result, no cache).
  Cst._cachedCaster = nil
  Cst.ReadTotals = function() return nil end
  local bd = { level = 49, bonusDamage = 180, crit = 10.0, haste = 4.0 }
  local bt, bc, bd2 = CAu.decide({ SpellPower = 10 }, {}, sDun, bd, "Chest")
  Cst.ReadTotals = origRT
  check(bt == "UPGRADE" and bc == "caster DPS +1.5%",
    "J. bonusDamage + crit fallback answers when no snapshot exists (got " .. fmt(bt, bc) .. ")")
  check(type(bd2) == "table" and bd2.casterAuthority ~= nil,
    "J. the fallback answer rides d.casterAuthority")

  -- The three totals refusals reach the ladder, no sentence, no authority.
  local SP10_L = { "Test Shoulder SP10", "Plate", "400 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 10." }
  local function refusal(label, tot)
    local bv, br = control(SP10_L, PLAIN, sDun, nil, "Shoulder", tot)
    local av, ar, ad = evaluate(SP10_L, PLAIN, sDun, nil, "Shoulder", tot)
    check(av == bv and ar == br, "J. " .. label .. ": the ladder answers unchanged (" .. fmt(av, ar) .. ")")
    check(type(ad) == "table" and ad.casterAuthority == nil and type(ad.casterFallback) == "table",
      "J. " .. label .. ": d.casterFallback recorded, d.casterAuthority absent")
    return ad and ad.casterFallback
  end
  local f1 = refusal("secret_totals", { secret = true })
  check(type(f1) == "table" and f1.cause == "secret_totals" and f1.suffix == false,
    "J. secret totals -> fallback secret_totals (got " .. tostring(f1 and f1.cause) .. ")")
  local f2 = refusal("incomplete_totals", { level = 49 })
  check(type(f2) == "table" and f2.cause == "incomplete_totals" and f2.suffix == false,
    "J. incomplete totals -> fallback incomplete_totals (got " .. tostring(f2 and f2.cause) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- K. THE HOOK AND THE LEGACY SEAMS (S3C-AC12)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sDun = sFireDun
  local WSF = { "A", "Plate", "400 Armor", "+9 Intellect", "+5 Sword Skill" }
  local SPI5 = { "B", "Plate", "400 Armor", "+5 Spirit" }

  local function countSeamCalls(cand, eq, spec, slot, tot)
    local counts = { arbitrate = 0, arbitrateModel = 0, modelVeto = 0 }
    local origA, origM, origV = V.arbitrate, V.arbitrateModel, V.modelVetoUpgrade
    V.arbitrate = function(...) counts.arbitrate = counts.arbitrate + 1; return origA(...) end
    V.arbitrateModel = function(...) counts.arbitrateModel = counts.arbitrateModel + 1; return origM(...) end
    V.modelVetoUpgrade = function(...) counts.modelVeto = counts.modelVeto + 1; return origV(...) end
    local v, r, d = V.evaluate(cand, eq, spec, nil, slot or "Shoulder", tot or base49())
    V.arbitrate, V.arbitrateModel, V.modelVetoUpgrade = origA, origM, origV
    return counts.arbitrate, counts.arbitrateModel, counts.modelVeto, v, r, d
  end

  -- Owned spec: the authority falls back (a refused word) and the THREE legacy
  -- caster seams are silent — the ladder answers with the A3 sentence.
  local aA, aM, aV, av, ar, ad = countSeamCalls(WSF, SPI5, sDun)
  check(aA == 0 and aM == 0 and aV == 0,
    "K. owned spec: no legacy caster seam runs on a fallback (got " .. aA .. "/" .. aM .. "/" .. aV .. ")")
  check(av == "TRADE_OFF" and tostring(ar):find("judged by priority — weapon skill not measured for casters", 1, true) ~= nil,
    "K. owned spec: the ladder answered and the A3 sentence was appended (got " .. fmt(av, ar) .. ")")
  -- Control (authority nil): the seam DOES run — this is what the guards stop.
  local saved = V.casterAuthority
  V.casterAuthority = nil
  local cA, cM, cV, cv, cr = countSeamCalls(WSF, SPI5, sDun)
  V.casterAuthority = saved
  check(cA + cM + cV >= 1, "K. control (authority nil): a legacy caster seam runs (got "
    .. cA .. "/" .. cM .. "/" .. cV .. ")")
  check(cv == "TRADE_OFF" and tostring(cr):find("not measured for casters", 1, true) == nil,
    "K. control: no A3 sentence (got " .. fmt(cv, cr) .. ")")

  -- A non-owned spec of the same class family keeps the legacy seams live
  -- (SHAMAN enhancement: a TRADE_OFF ladder pair hands the pair to the model).
  local enh = specFor("SHAMAN", "enhancement", "dungeon")
  check(CAu.owns(enh, "Shoulder") == false, "K. SHAMAN enhancement is not owned")
  local eA, eM, eV, ev, er = countSeamCalls(WSF, SPI5, enh)
  local savedC = V.casterAuthority
  V.casterAuthority = nil
  local ecA, ecM, ecV, ecv, ecr = countSeamCalls(WSF, SPI5, enh)
  V.casterAuthority = savedC
  check(ev == ecv and er == ecr, "K. enhancement: byte-identical armed vs control (" .. fmt(ev, er) .. ")")
  check(eM >= 1 and ecM >= 1, "K. enhancement: the legacy caster seam is still live (got "
    .. eM .. "/" .. ecM .. ")")

  -- allow() still runs on the authority's answer: wrapping lowerArmorReason
  -- proves the hook passes the answer through the house material rule. An
  -- UPGRADE is the leg that reaches the rule, so the authority's own UPGRADE
  -- (+10 SpellPower) is the fixture.
  local SP10 = { "Test Shoulder SP10", "Plate", "400 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 10." }
  local lowerCalls = 0
  local origLower = V.lowerArmorReason
  V.lowerArmorReason = function(...) lowerCalls = lowerCalls + 1; return origLower(...) end
  local hv, hr, hd = evaluate(SP10, PLAIN, sDun, nil, "Shoulder")
  V.lowerArmorReason = origLower
  check(hv == "UPGRADE", "K. allow() leg: the authority answered UPGRADE (got " .. fmt(hv, hr) .. ")")
  check(lowerCalls >= 1, "K. allow() still runs on the authority's answer (lowerArmorReason calls="
    .. lowerCalls .. ")")
  check(hr == "caster DPS +1.5%", "K. an UPGRADE is not softened: the authority clause is returned (got "
    .. tostring(hr) .. ")")
  check(type(hd) == "table" and type(hd.casterAuthority) == "table",
    "K. the authority detail rides the allow()/withIgnored() path")

  -- withIgnored() still attaches: an unmapped api key the profile does not
  -- price is disclosed on the authority's answer (suffix + d.unverifiedIgnored),
  -- AFTER the ignored tail.
  local function wrap(raw)
    local words, _, unmapped = V.apiStats(raw)
    return { words = words, unmapped = unmapped }
  end
  local api = { candidate = wrap({ ITEM_MOD_STAMINA_SHORT = 10, RESISTANCE2_NAME = 15 }),
    worn = wrap({ ITEM_MOD_STAMINA_SHORT = 5 }) }
  local wi, wiR, wiD = V.evaluate({ "T", "Plate", "400 Armor", "+10 Stamina", "+5 Spirit" },
    { "E", "Plate", "400 Armor", "+5 Stamina" }, sDun, api, "Shoulder", base49())
  check(wi == "NOT_UPGRADE" and type(wiR) == "string"
      and wiR:find("not measured for casters)", 1, true) ~= nil
      and wiR:find("(ignored: Fire Resistance, not verified)", 1, true) ~= nil,
    "K. withIgnored: the ignored-key suffix attaches after the tail (" .. fmt(wi, wiR) .. ")")
  check(type(wiR) == "string"
      and wiR:find("not measured for casters)", 1, true) < wiR:find("(ignored: Fire Resistance", 1, true),
    "K. withIgnored: the tail comes before the ignored suffix")
  check(type(wiD) == "table" and type(wiD.unverifiedIgnored) == "table"
      and wiD.unverifiedIgnored[1] == "Fire Resistance"
      and type(wiD.casterAuthority) == "table",
    "K. withIgnored: d.unverifiedIgnored carries the label and the authority detail rides along")

  -- Gate 5 still stops unknown tooltip words first: an unknown word on the
  -- item fails before the authority is asked.
  local UNK = { "Mystery Shoulder", "Plate", "400 Armor", "+7 Bananas" }
  local uv, ur, ud = evaluate(UNK, PLAIN, sDun)
  check(uv == "UNKNOWN", "K. gate 5 still stops an unknown tooltip word before the authority (got "
    .. fmt(uv, ur) .. ")")
  check(type(ud) ~= "table" or (ud.casterAuthority == nil and ud.casterFallback == nil),
    "K. the UNKNOWN answer carries no caster authority record")

  -- The hook sits after the Healer hook, before the weighted cascade; the
  -- three legacy caster seams carry the casterAuthorityOwns guard.
  local vf = io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r")
  local vsrc = vf and vf:read("*a") or ""
  if vf then vf:close() end
  local iTank = vsrc:find("local TA = Verdict.tankAuthority", 1, true)
  local iHealer = vsrc:find("local HA = Verdict.healerAuthority", 1, true)
  local iCaster = vsrc:find("local CA = Verdict.casterAuthority", 1, true)
  local iWeighted = vsrc:find("local v, r, d = Verdict.weightedVerdict(", 1, true)
  check(iTank ~= nil and iHealer ~= nil and iCaster ~= nil and iWeighted ~= nil
    and iTank < iHealer and iHealer < iCaster and iCaster < iWeighted,
    "K. the caster hook sits after the healer hook and before the weighted cascade")
  local _, nGuards = vsrc:gsub("and not casterAuthorityOwns", "")
  check(nGuards == 3, "K. exactly the three legacy caster seams are guarded (got " .. nGuards .. ")")
  local _, nFull = vsrc:gsub("and not healerAuthorityOwns and not casterAuthorityOwns and not physicalAuthorityOwns then", "")
  check(nFull == 2, "K. the arbitrate and arbitrateModel seams carry the full four-authority conjunction (got " .. nFull .. ")")
  check(vsrc:find("and not healerAuthorityOwns and not casterAuthorityOwns and not physicalAuthorityOwns then", 1, true) ~= nil,
    "K. the arbitrate (healer v1) seam carries the belt-and-braces caster and physical guard")
  check(vsrc:find("d.casterFallback = casterFallback", 1, true) ~= nil,
    "K. the caster fallback exit records d.casterFallback")
  check(vsrc:find("not measured for casters", 1, true) ~= nil,
    "K. the caster A3 sentence literal is in Verdict.lua")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- L. THE PANEL LINE (S3C-AC13)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local CLASSINFO = {
    SHAMAN = { "Shaman", "SHAMAN", 7 },
    DRUID = { "Druid", "DRUID", 11 },
    MAGE = { "Mage", "MAGE", 8 },
    WARLOCK = { "Warlock", "WARLOCK", 9 },
    PRIEST = { "Priest", "PRIEST", 5 },
    PALADIN = { "Paladin", "PALADIN", 2 },
  }
  local function line(gear, ctx, role, class)
    if class then
      local ci = CLASSINFO[class]
      PCLASS, PCTOKEN, PCLSID = ci[1], ci[2], ci[3]
    else
      PCLASS, PCTOKEN, PCLSID = "Mage", "MAGE", 8
    end
    if type(CA._clearClassCache) == "function" then CA._clearClassCache() end
    ChestAdvisorDB = freshDB()
    ChestAdvisorDB.gearFor = gear
    ChestAdvisorDB.context = ctx or "dungeon"
    ChestAdvisorDB.role = role or {}
    return CA.weightsLine()
  end
  for _, p in ipairs(PROFILES) do
    for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
      local got = line(p[2], ctx, {}, p[1])
      check(got == "Weights: level 45-49 · " .. ctx,
        "L. " .. p[1] .. " " .. p[2] .. ", " .. ctx .. ": no posture clause (got " .. tostring(got) .. ")")
    end
  end
  check(line("prot", "dungeon", {}, "PALADIN") == "Weights: level 45-49 · dungeon · posture Balanced",
    "L. prot unchanged (got " .. tostring(line("prot", "dungeon", {}, "PALADIN")) .. ")")
  check(line("holy", "dungeon", {}, "PALADIN") == "Weights: level 45-49 · dungeon",
    "L. holy healer form unchanged (got " .. tostring(line("holy", "dungeon", {}, "PALADIN")) .. ")")
  check(line("auto", "dungeon", {}, "MAGE") == "Weights: priority ladder · dungeon",
    "L. non-owned (MAGE auto, no talents): the ladder (got " .. tostring(line("auto", "dungeon", {}, "MAGE")) .. ")")
  check(line("enhancement", "dungeon", {}, "SHAMAN") == "Weights: priority ladder · dungeon",
    "L. non-owned (SHAMAN enhancement): the ladder (got "
      .. tostring(line("enhancement", "dungeon", {}, "SHAMAN")) .. ")")
  local saved = V.casterAuthority
  V.casterAuthority = nil
  local ctrlLine = line("fire", "dungeon", {}, "MAGE")
  V.casterAuthority = saved
  check(ctrlLine == "Weights: priority ladder · dungeon",
    "L. control (authority nil): the ladder line (got " .. tostring(ctrlLine) .. ")")
  check(line("fire", "dungeon", {}, "MAGE") == "Weights: level 45-49 · dungeon",
    "L. the authority is restored")

  -- weightsFor is pure: no totals, no judge, no client read.
  local wf = CAu.weightsFor(specFor("WARLOCK", "affliction", "dungeon"))
  check(type(wf) == "table" and wf.mode == "bracket" and wf.bracket == "45-49" and wf.level == 49
    and wf.weightsKey == "affliction" and wf.posture == false,
    "L. CasterAuthority.weightsFor answers the bracket form with posture = false")
  local reads, judges = 0, 0
  local origRT, origJ = Cst.ReadTotals, Cst.judge
  Cst.ReadTotals = function(...) reads = reads + 1; return origRT(...) end
  Cst.judge = function(...) judges = judges + 1; return origJ(...) end
  CAu.weightsFor(specFor("MAGE", "fire", "dungeon"))
  Cst.ReadTotals, Cst.judge = origRT, origJ
  check(reads == 0 and judges == 0, "L. weightsFor is pure (reads=" .. reads .. " judges=" .. judges .. ")")
  check(CAu.weightsFor(otherSpec("PALADIN", "prot", "dungeon")) == nil, "L. weightsFor is nil for a prot spec")
  check(CAu.weightsFor(otherSpec("PRIEST", "holy", "dungeon")) == nil,
    "L. weightsFor is nil for a priest holy spec")
  check(CAu.weightsFor(otherSpec("SHAMAN", "enhancement", "dungeon")) == nil,
    "L. weightsFor is nil for a shaman enhancement spec")

  -- No tooltip gains the line.
  local rowPlain = { verdict = "NOT_UPGRADE",
    reason = "about even (caster DPS +0.0% · band ±0.0%) (Spirit not measured for casters)" }
  local lines = CA.tooltipLines(rowPlain) or {}
  local joined = {}
  for _, l in ipairs(lines) do joined[#joined + 1] = plain(l.text) end
  local text = table.concat(joined, "\n")
  check(text ~= "", "L. the tooltip renders the caster row")
  check(text:find("Weights:", 1, true) == nil, "L. no tooltip line carries Weights:")
  check(text:find("45-49", 1, true) == nil, "L. no tooltip line carries the bracket key")
  check(text:find("about even (caster DPS +0.0% · band ±0.0%)", 1, true) ~= nil,
    "L. the tooltip carries the stored reason as-is (got " .. text:sub(1, 160) .. ")")
  PCLASS, PCTOKEN, PCLSID = "Mage", "MAGE", 8
end

-- ═══════════════════════════════════════════════════════════════════════════
-- M. CLAUSE SHAPES — the 15 literal lines of §7 (S3C-AC5)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local function lineOf(tok, clause)
    if tok == "UPGRADE" then return "Upgrade — " .. clause end
    return "Not an upgrade — " .. clause
  end
  local function exact(label, cand, eq, spec, tok, wantLine, tot, slot)
    local t, c = decide(cand, eq, spec, tot, slot)
    check(t == tok, "M. " .. label .. ": token " .. tok .. " (got " .. tostring(t) .. ")")
    check(t == "UPGRADE" or t == "NOT_UPGRADE", "M. " .. label .. ": one of the two spec words only (got "
      .. tostring(t) .. ")")
    check(t ~= "TRADE_OFF", "M. " .. label .. ": never TRADE_OFF")
    check(lineOf(t, c) == wantLine, "M. " .. label .. ": line exact (want " .. wantLine
      .. ", got " .. tostring(lineOf(t, c)) .. ")")
    return c, t
  end
  local function exactEval(label, cand, eq, spec, tok, wantLine, slot)
    local v, r = evaluate(cand, eq, spec, nil, slot)
    check(v == tok, "M. " .. label .. ": token " .. tok .. " (got " .. tostring(v) .. ")")
    check(lineOf(v, r) == wantLine, "M. " .. label .. ": line exact (want " .. wantLine
      .. ", got " .. tostring(lineOf(v, r)) .. ")")
  end
  exact("1 Pads vs Khan, affliction L48", PADS_S, KHAN_S, sAffL48, "UPGRADE",
    "Upgrade — caster DPS +1.4% (Agility, Stamina, Armor not measured for casters)", base48())
  exact("2 Cloak vs Cape, affliction L48", CLOAK_S, CAPE_S, sAffL48, "UPGRADE",
    "Upgrade — caster DPS +0.6% (Agility, Stamina, Armor, Healing not measured for casters)", base48())
  exact("3 Cape vs Cloak, affliction L48", CAPE_S, CLOAK_S, sAffL48, "NOT_UPGRADE",
    "Not an upgrade — net loss (caster DPS -0.6%) (Agility, Stamina, Armor, Healing not measured for casters)",
    base48())
  exact("4 SpellPower 21 vs 20 + Crit 2%, fire", { SpellPower = 21 }, { SpellPower = 20, Crit = 28 },
    sFire, "NOT_UPGRADE", "Not an upgrade — net loss (caster DPS -1.8%)")
  exact("5 Intellect 10 vs SpellPower 6, fire", { Intellect = 10 }, { SpellPower = 6 }, sFire,
    "NOT_UPGRADE", "Not an upgrade — net loss (caster DPS -0.5%)")
  exact("6 Hit 20 vs SpellPower 12, fire, leveling", { Hit = 20 }, { SpellPower = 12 }, sFire,
    "NOT_UPGRADE", "Not an upgrade — net loss (caster DPS -0.8%)")
  exact("7 Hit 20 vs SpellPower 12, fire, dungeon", { Hit = 20 }, { SpellPower = 12 }, sFireDun,
    "NOT_UPGRADE", "Not an upgrade — about even (caster DPS +0.2% · band ±0.5%)")
  exact("8 Intellect 10 vs plain, fire", { Intellect = 10 }, {}, sFire,
    "UPGRADE", "Upgrade — caster DPS +0.4%")
  exact("9 Spirit 10 vs plain, fire", { Spirit = 10 }, {}, sFire,
    "NOT_UPGRADE", "Not an upgrade — about even (caster DPS +0.0% · band ±0.0%) (Spirit not measured for casters)")
  exact("10 FrostPower 20 vs plain, fire", { FrostPower = 20 }, {}, sFire,
    "NOT_UPGRADE", "Not an upgrade — about even (caster DPS +0.0% · band ±0.0%) (Frost Power not measured for casters)")
  exact("11 SpellPower 10 vs plain, fire", { SpellPower = 10 }, {}, sFire,
    "UPGRADE", "Upgrade — caster DPS +1.5%")
  exact("12 Haste 10 vs plain, affliction", { Haste = 10 }, {}, specFor("WARLOCK", "affliction", "leveling"),
    "UPGRADE", "Upgrade — caster DPS +0.5%")
  exact("13 Haste 10 vs plain, fire", { Haste = 10 }, {}, sFire,
    "UPGRADE", "Upgrade — caster DPS +0.8%")
  local GLOVE_SWORD = { "Glove of the Sword", "Soulbound", "Hands", "Plate", "300 Armor", "+5 Sword Skill" }
  local GLOVE_PLAIN = { "Plain Glove", "Soulbound", "Hands", "Plate", "300 Armor" }
  local FIRE_CAVEAT = " — Spell Penetration is named, not measured: it is not ranked for Fire and no price is invented for it."
  exactEval("14 Sword Skill glove vs plain, fire", GLOVE_SWORD, GLOVE_PLAIN, sFireDun, "NOT_UPGRADE",
    "Not an upgrade — nothing ranked moves either way [Fire (talents)]" .. FIRE_CAVEAT .. " — judged by priority — weapon skill not measured for casters",
    "Hands")
  local ROBE_SWORD = { "Robe of the Sword", "Soulbound", "Chest", "Cloth", "100 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 12.", "+5 Sword Skill" }
  local ROBE_PLAIN = { "Plain Robe", "Soulbound", "Chest", "Cloth", "100 Armor" }
  exactEval("15 SpellPower 12 + Sword Skill vs plain, fire", ROBE_SWORD, ROBE_PLAIN, sFireDun, "UPGRADE",
    "Upgrade — decided by Spell Damage & Fire Damage [Fire (talents)]" .. FIRE_CAVEAT .. " — judged by priority — weapon skill not measured for casters",
    "Chest")

  -- Literals: the middle dot U+00B7, plus-minus U+00B1, em dash U+2014; the
  -- minus inside a negative percentage is ASCII hyphen; no TRADE_OFF token.
  local _, cAbout = decide({ Hit = 20 }, { SpellPower = 12 }, sFireDun)
  check(cAbout:find("\194\183", 1, true) ~= nil, "M. the about-even clause uses · U+00B7")
  check(cAbout:find("\194\177", 1, true) ~= nil, "M. the about-even clause uses ± U+00B1")
  local _, cNeg = decide({ Intellect = 10 }, { SpellPower = 6 }, sFire)
  check(cNeg:find("caster DPS -0.5%", 1, true) ~= nil, "M. a negative margin prints an ASCII hyphen")
  local t1, c1 = decide({ SpellPower = 10 }, {}, sFire)
  check(t1 ~= "TRADE_OFF" and not tostring(c1):find("trade", 1, true),
    "M. never TRADE_OFF and never a trade-off clause (got " .. tostring(c1) .. ")")
  -- Tail last: the about-even clause's own parenthetical comes first.
  local _, cTail = decide({ Spirit = 10 }, {}, sFire)
  check(cTail:find("about even (caster DPS +0.0% · band ±0.0%) (Spirit not measured for casters)", 1, true) ~= nil,
    "M. the ignored tail is last, after the clause's own parenthetical")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- N. THE FOLD ALT LINE — a losing CASTER-authority alt carries its clause and
-- the ignored tail on the second judgement line (the #362 healer shape).
-- ═══════════════════════════════════════════════════════════════════════════
do
  local function ringLink(id, name)
    return ("|cffffffff|Hitem:%d:0:0:0:0:0:0:0|h[%s]|h|r"):format(id, name)
  end
  local function countOf(haystack, needle)
    local n, pos = 0, 1
    while true do
      local i = haystack:find(needle, pos, true)
      if i == nil then break end
      n = n + 1
      pos = i + 1
    end
    return n
  end
  local CAND_L = ringLink(9501, "Prism Band of the Caster")
  local WIN_L = ringLink(9502, "Worn Band of the Plain")
  local ALT_L = ringLink(9503, "Worn Band of the Archmage")
  local N_LINES = {
    [CAND_L] = { "Prism Band of the Caster", "Binds when picked up", "Finger", "+10 Spell Power" },
    [WIN_L] = { "Worn Band of the Plain", "Finger", "+5 Stamina" },
    [ALT_L] = { "Worn Band of the Archmage", "Finger", "+30 Spell Power", "+10 Spirit" },
  }
  local savedC_Item, savedC_TooltipInfo, savedTotals = C_Item, C_TooltipInfo, CA._totals
  ChestAdvisorDB = freshDB()
  C_Item = {
    GetItemInfoInstant = function(id)
      return id, "Item " .. tostring(id), nil, "INVTYPE_FINGER", 0, 14, 4
    end,
    GetItemInfo = function(l)
      local lines = N_LINES[l]
      if not lines then return nil end
      return lines[1], l, 3, 48, 1, "Armor", "Misc", 1, "INVTYPE_FINGER", nil, 500
    end,
    GetItemStats = function() return {} end,
  }
  C_TooltipInfo = { GetHyperlink = function(l)
    local lines = N_LINES[l]
    if lines == nil then return nil end
    return { lines = lines }
  end }
  local TOT = base49()
  CA._totals = function()
    local copy = {}
    for k, v in pairs(TOT) do copy[k] = v end
    return copy
  end

  local spec = specFor("MAGE", "fire", "dungeon")
  local vq, rq, qrow = CA._judgeQuestReward(CAND_L, "INVTYPE_FINGER", 9501, spec,
    { [11] = WIN_L, [12] = ALT_L }, spec, nil, nil)
  check(vq == "UPGRADE", "N. fold verdict UPGRADE (got " .. fmt(vq, rq) .. ")")
  check(rq == "caster DPS +1.5% (Stamina not measured for casters)",
    "N. the winning caster-authority clause (got " .. tostring(rq) .. ")")
  check(type(qrow) == "table" and type(qrow.pairAlt) == "table"
      and qrow.pairAlt.verdict == "NOT_UPGRADE"
      and qrow.pairAlt.wornLink == ALT_L,
    "N. the losing Archmage judgement rides the row as pairAlt")
  check(type(qrow) == "table" and type(qrow.pairAlt) == "table"
      and type(qrow.pairAlt.casterAuthority) == "table"
      and qrow.pairAlt.tankAuthority == nil and qrow.pairAlt.healerAuthority == nil,
    "N. pairAltRecord carried the caster marker (and no tank/healer marker) from the detail")
  local altLine = nil
  for _, l in ipairs(CA.tooltipLines(qrow) or {}) do
    local t = plain(type(l) == "table" and l.text or l)
    if t:find(" vs Worn Band of the Archmage", 1, true) then altLine = t end
  end
  check(altLine ~= nil, "N. the Full tooltip carries the Archmage alt line")
  if altLine then
    local CLAUSE = "net loss (caster DPS -3.1%) (Spirit not measured for casters)"
    check(countOf(altLine, CLAUSE) == 1,
      "N. the alt line carries the clause with the tail exactly once (got " .. altLine .. ")")
    check(countOf(altLine, "not measured for casters") == 1,
      "N. the ignored tail appears exactly once (got " .. altLine .. ")")
    check(altLine:find("Not an upgrade vs Worn Band of the Archmage", 1, true) == 1
        and altLine:find(" — " .. CLAUSE .. " — ", 1, true) ~= nil,
      "N. alt line = word vs item — clause with tail — deltas (got " .. altLine .. ")")
  end
  C_Item, C_TooltipInfo, CA._totals = savedC_Item, savedC_TooltipInfo, savedTotals
end

print(("touchstone_s3_caster_authority_spec: %d check(s), %d failed%s"):format(
  checks, failed, failed == 0 and " — ok" or ""))
os.exit(failed == 0 and 0 or 1)
