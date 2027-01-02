-- touchstone_s3_physical_authority_spec.lua — card t_7e97b703 (S3 physical): the
-- physical authority (the Physical model as the verdict for the 11 physical DPS
-- profiles: scope, band, 44-word unmeasured class, S4 clauses, fallback, panel
-- line, weapon guard rail).
--
-- Design: C:/Users/Player/Jia/MightiePack/hermes-laptop/2026-12-17-s3-physical-
-- authority-design.md (lena, card t_ea2b3162), §14 S3P-AC1 .. S3P-AC16, §15.1.
-- Director rulings on the design's flags (Mira, 2026-12-17): F1 no owner anchor
-- (corpus + declared L49 baseline), F2 A2 0.5% floor vs P.FLOOR (D4 stands),
-- F3 hit/expertise band 0 accepted, F4 weapons out (A7(d) open), F5
-- ExpertiseRating unmeasured-named, F6 profile-conditional zero words named,
-- F7 camel-case labels accepted (ORDER_STAT_LABEL untouched), F8 the tail
-- family word is `physical DPS`, F9 pure survivability swaps named, F10 one
-- snapshot per epoch, F11 full suite on Lua 5.1.5.
--
-- What this spec pins (design §15.1 sections A-M + the N1 alt-line shape):
--   A. SCOPE (S3P-AC1) — owns matrix of §3 (11 profiles x 13 slot words in),
--      publication, nil control, LEGACY_ORDER_DECIDES, out-of-scope identical.
--   B. WORD TABLE (S3P-AC2) — the 44 words of §5.1 in order, labels, wordClass
--      matrix per profile, the tally over Verdict.KNOWN (54), precedence.
--   C. FLAG SCOPE / BYTE-IDENTICAL (S3P-AC3) — 4-arg parity against the 4827cc4
--      base snapshot (660-cell judge grid + 1089-cell evaluate grid + 15 weapon
--      cells = 1764 lines), no `ignored` key, the flag alone is a no-op, only
--      PhysicalAuthority passes it (source scan over the TOC).
--   D. THE GATE (S3P-AC4) — A2 arithmetic at the boundary, FLOOR = 0.005,
--      judgeState recorded never read, P.FLOOR / P.PERTURB untouched.
--   E. CORPUS ANCHORS (S3P-AC6) — the §12.1 rows at the declared L48 totals +
--      the evaluate-level controls.
--   F. WORDS IN THE MARGIN (S3P-AC7) — §12.2's rows.
--   G. PER-PROFILE PRICED SET (S3P-AC8) — the profile sweeps of §13.
--   H. WEAPONS (S3P-AC9) — slot matrix, weapon words refused, the walk, the
--      Sword-Skill glove line, d.physicalFallback, compareWeapon W1-W5.
--   I. FALLBACK + A3 (S3P-AC10) — every cause, the sentence bytes, no tail on
--      a fallback, d.physicalAuthority absent, the FALLBACK_TAILS split.
--   J. DATA HONESTY (S3P-AC13) — P.STAMP, the stamp on the detail, the
--      withPhysicalTotals read counts, the totals refusals, combat legs.
--   K. HOOK AND LEGACY SEAMS (S3P-AC11) — suppressed for an owned spec, live
--      for a non-owned spec, allow(), withIgnored(), gate 5.
--   L. PANEL LINE (S3P-AC12) — all 11 profiles x 3 contexts, controls, purity.
--   M. CLAUSE SHAPES (S3P-AC5) — the 26 literal lines of §7 (F8-amended).
--   N. FOLD ALT LINE (card t_eafe4127 shape) — a losing physical-authority alt
--      carries its clause and the ignored tail on the fold's alt line.
--
-- Run from the repo root: lua5.1 tests/touchstone_s3_physical_authority_spec.lua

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
  return tostring(v) .. " | " .. tostring(r):sub(1, 170)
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
local IN_COMBAT = false
InCombatLockdown = function() return IN_COMBAT end
UnitAffectingCombat = function() return IN_COMBAT end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end
function GetInventoryItemID() return nil end
local PCLASS, PCTOKEN, PCLSID = "Warrior", "WARRIOR", 1
function UnitClass(unit)
  if unit == "player" then return PCLASS, PCTOKEN, PCLSID end
end
function UnitLevel(unit) if unit == "player" then return 49 end end
function UnitName(unit) if unit == "player" then return "Mightie Phys" end end
C_Item = {
  GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_CHEST", 0, 14, 4 end,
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
-- TOC order (MightiePack.toc): Physical.lua ... Tank, Threat, TankAuthority,
-- Healer, HealerAuthority, PhysicalAuthority.
loadFile(MODELS .. "Physical.lua", "Physical.lua", pkg)
loadFile(MODELS .. "Tank.lua", "Tank.lua", pkg)
loadFile(MODELS .. "Threat.lua", "Threat.lua", pkg)
loadFile(MODELS .. "TankAuthority.lua", "TankAuthority.lua", pkg)
loadFile(MODELS .. "Healer.lua", "Healer.lua", pkg)
loadFile(MODELS .. "HealerAuthority.lua", "HealerAuthority.lua", pkg)
loadFile(MODELS .. "PhysicalAuthority.lua", "PhysicalAuthority.lua", pkg)
local CA = _G.ChestAdvisor
local V = _G.Verdict
if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end
local P = pkg.Models and pkg.Models.Physical
local PA = pkg.Models and pkg.Models.PhysicalAuthority
local UI = CA and CA.tooltipUI
check(type(CA) == "table" and type(V) == "table" and type(UI) == "table", "the shipped stack loads")
check(type(P) == "table" and type(PA) == "table", "the Physical model and the authority load")
check(V.physicalAuthority == PA, "the authority is published on Verdict.physicalAuthority")
check(pkg.Models.PhysicalAuthority == PA, "the authority is published on pkg.Models.PhysicalAuthority")
if type(CA) ~= "table" or type(V) ~= "table" or type(P) ~= "table" or type(PA) ~= "table" then
  print(("touchstone_s3_physical_authority_spec: %d checks, %d failed (cannot continue)"):format(checks, failed))
  os.exit(1)
end

-- ── Helpers and fixtures ────────────────────────────────────────────────────
local MODE = { unmeasured = true }
local PROFILES = {
  { "WARRIOR", "arms" }, { "WARRIOR", "fury" }, { "PALADIN", "ret" },
  { "SHAMAN", "enhancement" }, { "DRUID", "feral_cat" },
  { "ROGUE", "assassination" }, { "ROGUE", "combat" }, { "ROGUE", "subtlety" },
  { "HUNTER", "beast_mastery" }, { "HUNTER", "marksmanship" }, { "HUNTER", "survival" },
}
local IN_SLOTS = {
  "Head", "Neck", "Shoulders", "Chest", "Back", "Wrists", "Hands",
  "Waist", "Legs", "Feet", "Finger", "Trinket", "Off Hand",
}
local CTX = { "leveling", "dungeon", "raid" }

local function specFor(class, key, ctx, lv, over)
  local s = { class = class, weightsKey = key, level = lv or 49, context = ctx or "leveling",
    role = "melee", clientRole = "DAMAGER" }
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
    role = "melee", clientRole = "DAMAGER" }
  if type(over) == "table" then
    for k, v in pairs(over) do if v == false then s[k] = nil else s[k] = v end end
  end
  return s
end

-- The declared L49 baseline (design §9.5): level 49, attackPower 380,
-- weaponDps 32.0, crit 10.0, hit 2.0, expertise 0, haste 0; Strength 130,
-- Agility 70, Stamina 160, Intellect 60, Spirit 80, Armor 2800. The real L48
-- items use level 48. These are inputs for the anchors, not a claim about any
-- character (F1: no owner scan exists).
local function base49()
  return { level = 49, pool = 0, regenCasting = 0, crit = 10.0, haste = 0,
    meleeCrit = 10.0, hpPerStamina = 15, bonusDamage = 0, bonusHealing = 0,
    stats = { Strength = 130, Agility = 70, Stamina = 160, Intellect = 60, Spirit = 80, Armor = 2800 },
    physical = { attackPower = 380, weaponDps = 32.0, crit = 10.0, hit = 2.0, expertise = 0.0,
      haste = 0.0, level = 49 } }
end
local function base48()
  local t = base49()
  t.level = 48
  t.physical.level = 48
  return t
end

local function decide(cand, eq, spec, tot, slot)
  return PA.decide(cand, eq, spec, tot or base49(), slot or "Shoulder")
end
local function evaluate(cand, eq, spec, api, slot, tot)
  return V.evaluate(cand, eq, spec, api, slot or "Shoulder", tot or base49())
end
local function control(cand, eq, spec, api, slot, tot)
  local saved = V.physicalAuthority
  V.physicalAuthority = nil
  local bv, br, bd = V.evaluate(cand, eq, spec, api, slot or "Shoulder", tot or base49())
  V.physicalAuthority = saved
  return bv, br, bd
end
local function plain(text)
  return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The real repo items (the S0/S1/S2/S3 fixtures).
local KHAN = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather", "194 Armor", "+12 Agility", "Durability 50 / 50" }
local PADS = { "Berylline Pads", "Soulbound", "Shoulder", "Cloth", "39 Armor", "+5 Stamina", "+10 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7.", "Durability 48 / 50" }
local LAMBENT = { "Lambent Scale Cloak", "Back", "19 Armor", "+4 Strength", "+2 Spirit" }
local DARKTIDE = { "Darktide Cape", "Soulbound", "Back", "28 Armor", "+6 Agility", "+7 Stamina" }
local RING = { "Iridium Circle of the Bandit", "Binds when equipped", "Finger", "+3 Agility", "+7 Stamina",
  "Equip: +8 Attack Power.", "Requires Level 38" }
local VANA = { "Vanadium Loop of the Knight", "Soulbound", "Finger", "+5 Strength", "+9 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 4.", "Requires Level 46" }
local SAFETY = { "Safety Boots", "Feet", "115 Armor", "+4 Strength", "+2 Stamina" }
local FERALSHOES = { "Feral Shoes of Strength", "Feet", "51 Armor", "+4 Strength" }
local PLATE_PLAIN = { "Test Shoulder B", "Plate", "400 Armor" }

-- Their parsed stat tables (what Verdict.statTable reads out of the tooltips).
local KHAN_S = { Armor = 194, Agility = 12 }
local PADS_S = { Armor = 39, Stamina = 5, Intellect = 10, SpellDamage = 7, Healing = 7 }
local LAMBENT_S = { Armor = 19, Strength = 4, Spirit = 2 }
local DARKTIDE_S = { Armor = 28, Agility = 6, Stamina = 7 }
local RING_S = { Agility = 3, Stamina = 7, AttackPower = 8 }
local VANA_S = { Strength = 5, Stamina = 9, SpellDamage = 4, Healing = 4 }
local SAFETY_S = { Armor = 115, Strength = 4, Stamina = 2 }
local FERALSHOES_S = { Armor = 51, Strength = 4 }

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
-- A. SCOPE (S3P-AC1) — the owns matrix of §3, publication, nil control
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(PA.AXIS == "physicalDps", "A. PA.AXIS is physicalDps (got " .. tostring(PA.AXIS) .. ")")
  check(PA.FLOOR == 0.005, "A. PA.FLOOR is the A2 0.5% floor (got " .. tostring(PA.FLOOR) .. ")")

  -- 11 profiles x 13 armour slot words in (143 cells).
  local inCount, inOk = 0, 0
  for _, p in ipairs(PROFILES) do
    local spec = specFor(p[1], p[2], "dungeon")
    for _, slot in ipairs(IN_SLOTS) do
      inCount = inCount + 1
      if PA.owns(spec, slot) == true then inOk = inOk + 1 end
    end
  end
  check(inCount == 143 and inOk == 143,
    "A. owns is true for all 11 profiles x 13 armour slots (got " .. inOk .. "/" .. inCount .. ")")
  check(PA.owns(specFor("WARRIOR", "arms", "dungeon"), "chest") == true,
    "A. owns compares the slot word case-insensitively (lowercase chest)")

  local outCases = {
    { "PALADIN ret, Off Hand Weapon", specFor("PALADIN", "ret", "dungeon"), "Off Hand Weapon" },
    { "PALADIN ret, Ranged", specFor("PALADIN", "ret", "dungeon"), "Ranged" },
    { "WARRIOR arms, Off Hand Weapon", specFor("WARRIOR", "arms", "dungeon"), "Off Hand Weapon" },
    { "DRUID feral_cat, Off Hand Weapon", specFor("DRUID", "feral_cat", "dungeon"), "Off Hand Weapon" },
    { "arms, Ranged", specFor("WARRIOR", "arms", "dungeon"), "Ranged" },
    { "arms, ranged (lowercase)", specFor("WARRIOR", "arms", "dungeon"), "ranged" },
    { "arms, nil slot word", specFor("WARRIOR", "arms", "dungeon"), nil },
    { "arms, numeric slot word", specFor("WARRIOR", "arms", "dungeon"), 7 },
    { "ROGUE combat, Ranged", specFor("ROGUE", "combat", "dungeon"), "Ranged" },
    -- non-physical specs of the physical classes
    { "PALADIN prot", otherSpec("PALADIN", "prot", "dungeon", { clientRole = "TANK" }), "Chest" },
    { "PALADIN holy", otherSpec("PALADIN", "holy", "dungeon", { clientRole = "HEALER" }), "Chest" },
    { "PALADIN prot_defensive", otherSpec("PALADIN", "prot_defensive", "dungeon", { clientRole = "TANK" }), "Chest" },
    { "PALADIN prot_offensive", otherSpec("PALADIN", "prot_offensive", "dungeon", { clientRole = "TANK" }), "Chest" },
    { "WARRIOR prot", otherSpec("WARRIOR", "prot", "dungeon", { clientRole = "TANK" }), "Chest" },
    { "WARRIOR prot_offensive", otherSpec("WARRIOR", "prot_offensive", "dungeon", { clientRole = "TANK" }), "Chest" },
    { "SHAMAN elemental", otherSpec("SHAMAN", "elemental", "dungeon", { role = "spell", clientRole = "DAMAGER" }), "Chest" },
    { "SHAMAN resto", otherSpec("SHAMAN", "resto", "dungeon", { clientRole = "HEALER" }), "Chest" },
    { "DRUID balance", otherSpec("DRUID", "balance", "dungeon", { role = "spell", clientRole = "DAMAGER" }), "Chest" },
    { "DRUID feral_bear", otherSpec("DRUID", "feral_bear", "dungeon", { clientRole = "TANK" }), "Chest" },
    { "DRUID feral_bear_offensive", otherSpec("DRUID", "feral_bear_offensive", "dungeon", { clientRole = "TANK" }), "Chest" },
    { "DRUID resto", otherSpec("DRUID", "resto", "dungeon", { clientRole = "HEALER" }), "Chest" },
    { "MAGE fire", otherSpec("MAGE", "fire", "dungeon", { role = "spell", clientRole = "DAMAGER" }), "Chest" },
    { "WARLOCK affliction", otherSpec("WARLOCK", "affliction", "dungeon", { role = "spell", clientRole = "DAMAGER" }), "Chest" },
    { "PRIEST shadow", otherSpec("PRIEST", "shadow", "dungeon", { role = "spell", clientRole = "DAMAGER" }), "Chest" },
    { "PRIEST holy", otherSpec("PRIEST", "holy", "dungeon", { clientRole = "HEALER" }), "Chest" },
    -- unresolved physical-class specs (no weightsKey, clientRole DAMAGER, role melee)
    { "WARRIOR, no weightsKey", specFor("WARRIOR", false, "dungeon"), "Chest" },
    { "ROGUE, no weightsKey", specFor("ROGUE", false, "dungeon"), "Chest" },
    { "HUNTER, no weightsKey", specFor("HUNTER", false, "dungeon"), "Chest" },
    { "DRUID, no weightsKey", specFor("DRUID", false, "dungeon"), "Chest" },
    { "WARRIOR, weightsKey = prot", specFor("WARRIOR", "prot", "dungeon"), "Chest" },
    { "nil spec", nil, "Chest" },
    { "non-table spec", "WARRIOR", "Chest" },
  }
  for _, c in ipairs(outCases) do
    check(PA.owns(c[2], c[3]) == false, "A. owns is false for " .. c[1]
      .. " (got " .. tostring(PA.owns(c[2], c[3])) .. ")")
  end
  check(PA.owns(specFor("WARRIOR", "arms", "dungeon"), "Main Hand") == true,
    "A. owns is true for WARRIOR arms, Main Hand (Phase 1A)")
  check(PA.owns(specFor("WARRIOR", "arms", "dungeon"), "main hand") == true,
    "A. owns is true for WARRIOR arms, main hand (lowercase)")
  check(PA.owns(specFor("PALADIN", "ret", "dungeon"), "Main Hand") == true,
    "A. owns is true for PALADIN ret, Main Hand (Phase 1B)")
  check(PA.owns(specFor("PALADIN", "ret", "dungeon"), "main hand") == true,
    "A. owns is true for PALADIN ret, main hand (lowercase, Phase 1B)")
  check(PA.owns(specFor("HUNTER", "survival", "dungeon"), "Ranged") == false,
    "A. owns is false for HUNTER survival, Ranged (C1-3 melee/DW default)")
  check(PA.owns(specFor("HUNTER", "survival", "dungeon"), "Off Hand Weapon") == true,
    "A. owns is true for HUNTER survival, Off Hand Weapon")
  check(PA.owns(specFor("ROGUE", "combat", "dungeon"), "Off Hand Weapon") == true,
    "A. owns is true for ROGUE combat, Off Hand Weapon (Phase 2)")
  check(PA.owns(specFor("WARRIOR", "fury", "dungeon"), "Off Hand Weapon") == true,
    "A. owns is true for WARRIOR fury, Off Hand Weapon (Phase 2)")
  check(PA.owns(specFor("SHAMAN", "enhancement", "dungeon"), "Off Hand Weapon") == false,
    "A. owns is false for SHAMAN enhancement, Off Hand Weapon (SHM-01)")
  -- PALADIN / SHAMAN auto-shape with role melee resolves through weightsKeyFor.
  check(PA.owns(specFor("PALADIN", false, "dungeon"), "Chest") == true,
    "A. owns resolves PALADIN role melee to ret")
  check(PA.owns(specFor("SHAMAN", false, "dungeon"), "Chest") == true,
    "A. owns resolves SHAMAN role melee to enhancement")
  local savedLegacy = V.LEGACY_ORDER_DECIDES
  V.LEGACY_ORDER_DECIDES = true
  check(PA.owns(specFor("WARRIOR", "arms", "dungeon"), "Chest") == false,
    "A. owns is false while Verdict.LEGACY_ORDER_DECIDES is true")
  V.LEGACY_ORDER_DECIDES = savedLegacy
  check(PA.owns(specFor("WARRIOR", "arms", "dungeon"), "Chest") == true,
    "A. owns reads LEGACY_ORDER_DECIDES at call time (true again after restore)")

  -- decide declines a pair it does not own: all four returns nil.
  local t, r, d, fb = decide({ Strength = 10 }, {}, specFor("PALADIN", "ret", "dungeon"), base49(), "Off Hand Weapon")
  check(t == nil and r == nil and d == nil and fb == nil,
    "A. decide declines a PALADIN ret Off Hand Weapon pair (all four returns nil)")
  local tArmsOh, rArmsOh, dArmsOh, fbArmsOh = decide({ Strength = 10 }, {}, specFor("WARRIOR", "arms", "dungeon"), base49(), "Off Hand Weapon")
  check(tArmsOh == nil and rArmsOh == nil and dArmsOh == nil and fbArmsOh == nil,
    "A. decide declines a WARRIOR arms Off Hand Weapon pair (all four returns nil)")
  local t1b, r1b, d1b, fb1b = decide({ Strength = 10 }, {}, specFor("WARRIOR", "arms", "dungeon"), base49(), "Ranged")
  check(t1b == nil and r1b == nil and d1b == nil and fb1b == nil,
    "A. decide declines a WARRIOR arms Ranged pair (all four returns nil)")
  local t2, r2, d2, fb2 = decide({ Strength = 10 }, {}, specFor("PALADIN", "prot", "dungeon"), base49(), "Chest")
  check(t2 == nil and r2 == nil and d2 == nil and fb2 == nil,
    "A. decide declines a PALADIN prot spec (all four returns nil)")
  local t3, r3, d3, fb3 = PA.decide({ Strength = 10 }, {}, specFor("WARRIOR", "arms", "dungeon"), base49(), nil)
  check(t3 == nil and r3 == nil and d3 == nil and fb3 == nil,
    "A. decide declines a nil slot word (all four returns nil)")

  -- The published hook is read at CALL time: `Verdict.physicalAuthority = nil`
  -- is the control run (ladder + the legacy physical seams, as at 4827cc4).
  -- Re-pinned Batch 2 (Maxroll Dec 2026 leveling): Arms leveling ties Strength
  -- & Attack Power & Stamina above Armor, so Khan vs Pads reads TRADE_OFF.
  local sArmsL48 = specFor("WARRIOR", "arms", "leveling", 48)
  local cv, cr = control(KHAN, PADS, sArmsL48, nil, "Shoulder", base48())
  check(cv == "TRADE_OFF" and cr:find("decided by Strength & Attack Power & Stamina [Arms]", 1, true) == 1,
    "A. control (authority nil): Khan vs Pads is today's ladder answer (got " .. fmt(cv, cr) .. ")")
  local av, ar = evaluate(KHAN, PADS, sArmsL48, nil, "Shoulder", base48())
  check(av == "UPGRADE"
    and ar == "physical DPS +0.8% (Intellect, Stamina, Armor, Healing, Spell Damage not measured for physical DPS)",
    "A. armed: the authority's clause replaces the ladder (got " .. fmt(av, ar) .. ")")

  -- Out of scope is byte-identical armed vs control, with no physical record.
  local SP10_L = { "Test Shoulder SP10", "Plate", "400 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 10." }
  local function identical(label, cand, eq, spec, slot, tot)
    local bv, br = control(cand, eq, spec, nil, slot, tot)
    local av2, ar2, ad = evaluate(cand, eq, spec, nil, slot, tot)
    check(bv == av2 and br == ar2,
      "A. " .. label .. ": byte-identical to the control (" .. fmt(bv, br) .. " vs " .. fmt(av2, ar2) .. ")")
    check(type(ad) ~= "table" or (ad.physicalAuthority == nil and ad.physicalFallback == nil),
      "A. " .. label .. ": no physical authority record on the detail")
  end
  identical("PALADIN prot", SP10_L, PLATE_PLAIN, otherSpec("PALADIN", "prot", "dungeon", { clientRole = "TANK" }))
  identical("PALADIN holy", SP10_L, PLATE_PLAIN, otherSpec("PALADIN", "holy", "dungeon", { clientRole = "HEALER" }))
  identical("SHAMAN elemental", SP10_L, PLATE_PLAIN, otherSpec("SHAMAN", "elemental", "dungeon", { role = "spell" }))
  identical("DRUID balance", SP10_L, PLATE_PLAIN, otherSpec("DRUID", "balance", "dungeon", { role = "spell" }))
  identical("MAGE fire", SP10_L, PLATE_PLAIN, otherSpec("MAGE", "fire", "dungeon", { role = "spell" }))
  identical("WARRIOR unresolved (no weightsKey)", SP10_L, PLATE_PLAIN, specFor("WARRIOR", false, "dungeon"))
  identical("WARRIOR weightsKey prot (not a profile)", SP10_L, PLATE_PLAIN, specFor("WARRIOR", "prot", "dungeon"))
  identical("PALADIN ret, Off Hand Weapon slot", SP10_L, PLATE_PLAIN, specFor("PALADIN", "ret", "dungeon"), "Off Hand Weapon")
  identical("WARRIOR arms, Off Hand Weapon slot", SP10_L, PLATE_PLAIN, specFor("WARRIOR", "arms", "dungeon"), "Off Hand Weapon")
  identical("WARRIOR arms, Ranged weapon slot", SP10_L, PLATE_PLAIN, specFor("WARRIOR", "arms", "dungeon"), "Ranged")
  local sv = V.LEGACY_ORDER_DECIDES
  V.LEGACY_ORDER_DECIDES = true
  identical("WARRIOR arms, LEGACY_ORDER_DECIDES = true", SP10_L, PLATE_PLAIN, specFor("WARRIOR", "arms", "dungeon"))
  V.LEGACY_ORDER_DECIDES = sv
end

-- ═══════════════════════════════════════════════════════════════════════════
-- B. THE WORD TABLE (S3P-AC2)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local ORDER = {
    "Intellect", "Spirit", "Stamina", "Armor",
    "Block", "BlockChance", "BonusArmor", "Defense", "Dodge", "Parry",
    "HP5", "MP5", "Expertise", "ExpertiseRating", "WeaponSkill", "SpellPenetration",
    "Healing", "SpellDamage", "SpellPower",
    "HolyPower", "FirePower", "FrostPower", "ShadowPower", "NaturePower", "ArcanePower",
    "RangedAttackPower", "FeralAttackPower",
    "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance", "ShadowResistance", "ArcaneResistance",
    "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid", "Enchanting", "Alchemy",
    "Blacksmithing", "Leatherworking", "Tailoring", "Engineering",
  }
  local LABELS = {
    "Intellect", "Spirit", "Stamina", "Armor",
    "Block", "Block Chance", "Bonus Armor", "Defense", "Dodge", "Parry",
    "HP5", "MP5", "Expertise", "Expertise Rating", "Weapon Skill", "Spell Penetration",
    "Healing", "Spell Damage", "Spell Power",
    "Holy Power", "Fire Power", "Frost Power", "Shadow Power", "Nature Power", "Arcane Power",
    "RangedAttackPower", "Feral AP",
    "Holy Resistance", "Fire Resistance", "Nature Resistance", "Frost Resistance",
    "Shadow Resistance", "Arcane Resistance",
    "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid", "Enchanting",
    "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring", "Engineering",
  }
  local GENERIC = { "Strength", "Agility", "AttackPower", "Crit", "Hit", "Haste" }
  local WEAPON = { "WeaponDps", "RangedDps", "WeaponSpeed", "WandDps" }

  check(#ORDER == 45, "B. the design §5.1+C1-12 list has 45 words (got " .. #ORDER .. ")")
  local actual = type(P.UNMEASURED_ORDER) == "table" and P.UNMEASURED_ORDER or {}
  check(#actual == 45, "B. P.UNMEASURED_ORDER has 45 words (got " .. #actual .. ")")
  check(join(actual) == join(ORDER), "B. P.UNMEASURED_ORDER order is §5.1+C1-12's canonical order")
  check(type(P.UNMEASURED) == "table" and countKeys(P.UNMEASURED) == 45,
    "B. P.UNMEASURED is a 45-key set (got " .. countKeys(P.UNMEASURED) .. ")")
  check(type(P.WEAPON_WORDS) == "table" and countKeys(P.WEAPON_WORDS) == 4,
    "B. P.WEAPON_WORDS is a 4-key set (got " .. countKeys(P.WEAPON_WORDS) .. ")")
  for _, w in ipairs(WEAPON) do
    check(P.WEAPON_WORDS[w] == true, "B. P.WEAPON_WORDS[" .. w .. "] is true")
    check(P.UNMEASURED[w] == nil, "B. the weapon word " .. w .. " is not on the unmeasured list")
  end
  for i, w in ipairs(ORDER) do
    check(P.UNMEASURED[w] == true, "B. P.UNMEASURED[" .. w .. "] is true")
    check(V.orderStatLabel(w) == LABELS[i], "B. tail label for " .. w .. " is " .. LABELS[i]
      .. " (got " .. tostring(V.orderStatLabel(w)) .. ")")
  end
  -- F7: the labels are the shipped table's (RangedAttackPower stays camel-case).
  check(V.orderStatLabel("RangedAttackPower") == "RangedAttackPower",
    "B. F7: RangedAttackPower prints camel-case (got " .. tostring(V.orderStatLabel("RangedAttackPower")) .. ")")
  check(V.orderStatLabel("WandDps") == "WandDps",
    "B. F7: WandDps prints camel-case (got " .. tostring(V.orderStatLabel("WandDps")) .. ")")
  for _, w in ipairs(GENERIC) do
    check(P.UNMEASURED[w] == nil, "B. the generic priced word " .. w .. " is not on the unmeasured list")
  end

  local armsProf = P.profileFor(specFor("WARRIOR", "arms", "dungeon"))
  local huntProf = P.profileFor(specFor("HUNTER", "beast_mastery", "dungeon"))
  local catProf = P.profileFor(specFor("DRUID", "feral_cat", "dungeon"))
  check(type(armsProf) == "table" and type(huntProf) == "table" and type(catProf) == "table",
    "B. P.profileFor resolves the profile table")
  local _, armsKey = P.profileFor(specFor("WARRIOR", "arms", "dungeon"))
  check(armsKey == "arms", "B. P.profileFor publishes the weights key (got " .. tostring(armsKey) .. ")")
  check(P.profileFor(specFor("PALADIN", "holy", "dungeon")) == nil,
    "B. P.profileFor is nil for a non-physical spec")
  check(P.profileFor(specFor("ROGUE", false, "dungeon")) == nil,
    "B. P.profileFor is nil for an unresolved physical spec")

  local function pricedSetOf(prof)
    local set = {}
    for _, w in ipairs(GENERIC) do set[w] = true end
    -- the profile-conditional words: Expertise melee, RangedAttackPower ranged, FeralAttackPower cat, Intellect Careful Aim
    if prof.ranged ~= true then set.Expertise = true end
    if prof.ranged == true then set.RangedAttackPower = true end
    if prof.feral == true then set.FeralAttackPower = true end
    if type(prof.apPerInt) == "number" then set.Intellect = true end
    return set
  end
  local function checkMatrix(label, prof)
    local priced = pricedSetOf(prof)
    for _, w in ipairs(GENERIC) do
      check(P.wordClass(w, prof, MODE) == "priced",
        "B. " .. label .. ": generic " .. w .. " is priced under the flag")
      check(P.wordClass(w, prof) == "priced",
        "B. " .. label .. ": generic " .. w .. " is priced without the flag")
      check(P.wordClass(w, prof, {}) == "priced",
        "B. " .. label .. ": generic " .. w .. " is priced with an empty mode")
    end
    for _, w in ipairs(ORDER) do
      local want = priced[w] and "priced" or "unmeasured"
      local cls = P.wordClass(w, prof, MODE)
      check(cls == want, "B. " .. label .. ": wordClass(" .. w .. ", mode) is " .. want
        .. " (got " .. tostring(cls) .. ")")
      local noMode = P.wordClass(w, prof)
      local wantNo = priced[w] and "priced" or "refused"
      check(noMode == wantNo, "B. " .. label .. ": without the flag " .. w .. " is " .. wantNo
        .. " (got " .. tostring(noMode) .. ")")
      if not priced[w] then
        check(P.wordClass(w, prof, {}) == "refused",
          "B. " .. label .. ": an empty mode table leaves " .. w .. " refused")
      end
    end
    for _, w in ipairs(WEAPON) do
      check(P.wordClass(w, prof, MODE) == "refused",
        "B. " .. label .. ": " .. w .. " is refused under the flag (got "
          .. tostring(P.wordClass(w, prof, MODE)) .. ")")
    end
    check(P.wordClass("Xyz", prof, MODE) == "refused", "B. " .. label .. ": an unknown word is refused under the flag")
    check(P.wordClass(nil, prof, MODE) == "refused", "B. " .. label .. ": nil is refused under the flag")
    check(P.wordClass(42, prof, MODE) == "refused", "B. " .. label .. ": a non-string is refused under the flag")
  end
  checkMatrix("arms", armsProf)
  checkMatrix("beast_mastery", huntProf)
  checkMatrix("feral_cat", catProf)

  -- The profile-conditional words: priced for the profile, named for the others.
  check(P.wordClass("Expertise", armsProf, MODE) == "priced", "B. Expertise is priced for a melee profile")
  check(P.wordClass("Expertise", huntProf, MODE) == "unmeasured", "B. Expertise is unmeasured-named for a hunter")
  check(P.wordClass("Expertise", huntProf) == "refused", "B. Expertise is refused for a hunter without the flag")
  check(P.wordClass("RangedAttackPower", huntProf, MODE) == "priced", "B. RangedAttackPower is priced for a hunter")
  check(P.wordClass("RangedAttackPower", armsProf, MODE) == "unmeasured",
    "B. RangedAttackPower is unmeasured-named for a melee profile")
  check(P.wordClass("RangedAttackPower", armsProf) == "refused",
    "B. RangedAttackPower is refused for a melee profile without the flag")
  check(P.wordClass("FeralAttackPower", catProf, MODE) == "priced", "B. FeralAttackPower is priced for feral_cat")
  check(P.wordClass("FeralAttackPower", armsProf, MODE) == "unmeasured",
    "B. FeralAttackPower is unmeasured-named off the cat")
  check(P.wordClass("FeralAttackPower", huntProf, MODE) == "unmeasured",
    "B. FeralAttackPower is unmeasured-named for a hunter")
  -- D7 / AC2: no-mode WeaponDps stays priced (the 4-arg path's word); RangedDps
  -- is the hunter's WeaponDps alias only for a ranged profile.
  check(P.wordClass("WeaponDps", armsProf) == "priced",
    "B. no-mode wordClass(WeaponDps) stays priced (got " .. tostring(P.wordClass("WeaponDps", armsProf)) .. ")")
  check(P.wordClass("WeaponDps", armsProf, MODE) == "refused", "B. WeaponDps is refused under the flag")
  check(P.wordClass("RangedDps", huntProf) == "priced", "B. no-mode RangedDps is priced for a hunter")
  check(P.wordClass("RangedDps", huntProf, MODE) == "refused", "B. RangedDps is refused under the flag")
  check(P.wordClass("RangedDps", armsProf) == "refused", "B. no-mode RangedDps is refused for a melee profile")

  -- The tally over Verdict.KNOWN (54 words) for every profile.
  local known = knownWords()
  check(#known == 54, "B. Verdict.KNOWN is the 54-word list (got " .. #known .. ")")
  local expect = {
    arms = { 7, 44 }, fury = { 7, 44 },
    -- ret carries the spell component (Dec 24, 2026) + HolyPower on armour (P-04):
    -- 7 generic + 4 spell (Intellect, SpellPower, SpellDamage, HolyPower) = 11 priced / 40 unmeasured / 3 refused.
    -- enhancement prices NaturePower + FirePower (Batch 3 PR 5a B3-25): 12 priced / 39 unmeasured / 3 refused.
    -- C1-12 moves WeaponSkill from refused to unmeasured (4 -> 3 refused, +1 unmeasured).
    -- B3-12 adds apPerInt on beast_mastery (7 -> 8 priced, 44 -> 43 unmeasured).
    ret = { 11, 40 }, enhancement = { 12, 39 },
    feral_cat = { 8, 43 },
    assassination = { 7, 44 }, combat = { 7, 44 }, subtlety = { 7, 44 },
    beast_mastery = { 8, 43 }, marksmanship = { 8, 43 }, survival = { 7, 44 },
  }
  for _, p in ipairs(PROFILES) do
    local prof = P.profileFor(specFor(p[1], p[2], "dungeon"))
    local tally = { priced = 0, unmeasured = 0, refused = 0 }
    for _, w in ipairs(known) do
      local c = P.wordClass(w, prof, MODE) or "refused"
      tally[c] = (tally[c] or 0) + 1
    end
    local wantP, wantU = expect[p[2]][1], expect[p[2]][2]
    check(tally.priced == wantP and tally.unmeasured == wantU and tally.refused == 3,
      "B. " .. p[2] .. " over KNOWN under the flag: " .. wantP .. " priced / " .. wantU
        .. " unmeasured / 3 refused (got " .. tally.priced .. "/" .. tally.unmeasured .. "/" .. tally.refused .. ")")
    check(tally.priced + tally.unmeasured + tally.refused == #known,
      "B. " .. p[2] .. ": priced + unmeasured + refused = 54")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- C. FLAG SCOPE / SHIPPED PATH BYTE-IDENTICAL (S3P-AC3)
-- ═══════════════════════════════════════════════════════════════════════════
-- The 4-argument `P.judge` (20 words x 11 profiles x 3 contexts = 660 cells),
-- the evaluate control lines (33 fixtures x 3 contexts x 11 profiles = 1089
-- cells, authority nil) and the 15 weapon compareWeapon cells were measured on
-- the unmodified 4827cc4 tree (scratch s3p/base_parity.txt: 1764 lines). The
-- blob hashes below are recomputed here from the shipped tree, so a single
-- changed digit on the legacy path fails by name. J4 re-measured Dec 20,
-- 2026 for the Careful Aim repricing: exactly 3 cells differ from the
-- 4827cc4 snapshot (marksmanship x { Intellect = 10 } x 3 contexts — refused
-- moves_unpriced there, judged UPGRADE on attack power now); the evaluate
-- and weapon snapshots are unchanged.
-- J4 + E re-measured Dec 22, 2026 for the Enhancement Intellect scaling
-- build (Mental Dexterity / Mental Quickness, owner's word): the diff
-- against the Dec 20 pins was dumped and read cell by cell — J4 differs
-- in 26 cells, ALL of them SHAMAN enhancement rows (Intellect and
-- SpellPower cells move from refused to judged; every other enhancement
-- margin rescales on the fuller denominator that now carries the spell
-- component's baseline); E differs in 12 cells, ALL in the enhancement
-- block (fixtures 11, 12, 16, 24 x 3 contexts). No other profile's cell
-- moved in either grid. The weapon snapshot is unchanged.
local GRID_WORDS = {
  { Strength = 20 }, { Agility = 20 }, { AttackPower = 20 }, { Crit = 14 }, { Hit = 10 }, { Haste = 10 },
  { Expertise = 1 }, { Stamina = 15 }, { Armor = 126 }, { Intellect = 10 }, { SpellPower = 10 },
  { ExpertiseRating = 10 }, { WeaponSkill = 5 }, { WeaponDps = 5 }, { WeaponSpeed = 2.4 }, { Xyz = 5 },
  { Strength = 20, Stamina = 5 }, { Strength = 20, Crit = 14 }, { Crit = 14, Hit = 10 }, { Armor = 246 },
}
-- J4 + E re-measured Dec 24, 2026 for the Retribution spell channel (the
-- armour-pair fix, owner's Dec 24 defect card): J4 differs in 52 cells, ALL of
-- them PALADIN ret rows (Strength/Agility/AP/Hit/Expertise/Intellect/SpellPower/
-- WeaponDps/Crit/Haste x 3 contexts: margins rescale on the fuller denominator
-- that now carries the ret spell component; the Intellect, SpellPower and
-- SpellDamage cells move from refused to judged); E differs in 12 cells, ALL
-- in the ret block (fixtures 11, 12, 16, 24 x 3 contexts — the denominator
-- rescale plus fixture 12 Crit-vs-Strength reading about even). No other
-- profile's cell moved in either grid; the weapon snapshot is unchanged.
-- Re-pin (Dec 24, 2026 — N-07, Physical drivingTerm spell-power split):
-- J4 differs in exactly 9 cells (PALADIN ret x {leveling, dungeon, raid} x
-- {Intellect, SpellPower} = 6 cells, SHAMAN enhancement x {leveling, dungeon,
-- raid} x {SpellPower} = 3 cells), each changing the driving label from
-- "attack power" (12 bytes) to "spell power" (11 bytes) = -9 bytes (63063 ->
-- 63054). Text only — zero margins, bands, states, E cells, or W cells moved.
-- Re-pinned Batch 3 PR 5a (multi-channel hybrid spell split, B3-25
-- NaturePower/FirePower, C1-2 Ret spell channel, C1-7 Warrior critMult=2.20 /
-- fury ohPenalty=0.625, profile-relative critMultDelta=0.15) + PR 6 (Addendum
-- #2 caveat widening to dungeon/leveling, B3-505-1 PALADIN.holy leveling
-- caveat omitted, B3-505-2 SHAMAN.enhancement off-raid drops 8% melee hit
-- clause): E shifted 135966/1135441599 -> 151430/523595351 (+15464 bytes);
-- J4 and W unchanged from d080c36.
local J4_LEN, J4_HASH = 63026, 196016064
-- Batch 4 PR 6 (B4-65..B4-75 ladder sweep): E shifted 151430/523595351 -> 163178/511127068.
-- Batch 5 PR 3 (B5-34 Enhancement caveat 'Spell Penetration' -> 'Spell Piercing', -3 bytes x 80 cells):
-- E shifted 163178/511127068 -> 162938/922704556 (-240 bytes).
local E_LEN, E_HASH = 162938, 922704556
local W_LEN, W_HASH = 1525, 10083964
local WEAPON_FIXTURES = {
  { label = "W1 2H dps swap (Slow vs Old)",
    cand = { "Slow 2H", "Two-Hand Sword", "100 - 150 Damage  Speed 3.60", "(34.7 damage per second)", "+20 Strength" },
    eq = { "Old 2H", "Two-Hand Sword", "70 - 110 Damage  Speed 3.50", "(25.7 damage per second)", "+10 Strength" },
    cls = "WARRIOR", key = "arms", lv = 49 },
  { label = "W2 2H equal dps Str vs Crit",
    cand = { "Slow 2H", "Two-Hand Sword", "100 - 150 Damage  Speed 3.60", "(34.7 damage per second)", "+20 Strength" },
    eq = { "Crit 2H", "Two-Hand Sword", "100 - 150 Damage  Speed 3.60", "(34.7 damage per second)",
      "Equip: Improves your chance to get a critical strike by 1%." },
    cls = "WARRIOR", key = "arms", lv = 49 },
  { label = "W3 dagger dps swap",
    cand = { "DaggerA", "One-Hand Dagger", "30 - 56 Damage  Speed 1.80", "(23.9 damage per second)", "+8 Agility" },
    eq = { "DaggerB", "One-Hand Dagger", "28 - 52 Damage  Speed 1.80", "(22.2 damage per second)", "+10 Agility" },
    cls = "ROGUE", key = "combat", lv = 49 },
  { label = "W4 bow equal dps Agi vs Crit",
    cand = { "BowA", "Ranged Bow", "40 - 78 Damage  Speed 2.60", "(22.7 damage per second)", "+6 Agility" },
    eq = { "BowC", "Ranged Bow", "40 - 78 Damage  Speed 2.60", "(22.7 damage per second)",
      "Equip: Improves your chance to get a critical strike by 1%." },
    cls = "HUNTER", key = "beast_mastery", lv = 49 },
  { label = "W5 2H skill vs Str",
    cand = { "Skill 2H", "Two-Hand Sword", "100 - 150 Damage  Speed 3.60", "(34.7 damage per second)", "+5 Sword Skill" },
    eq = { "Slow 2H", "Two-Hand Sword", "100 - 150 Damage  Speed 3.60", "(34.7 damage per second)", "+20 Strength" },
    cls = "WARRIOR", key = "arms", lv = 49 },
}

local function buildCorpus33()
  local CRIT = "Equip: Improves your chance to get a critical strike by %d%%."
  local HIT = "Equip: Improves your chance to hit by %d%%."
  local function Cc(name, lines, kind, armor)
    local out = { name, "Soulbound", "Chest", kind or "Plate", tostring(armor or 120) .. " Armor" }
    for _, l in ipairs(lines or {}) do out[#out + 1] = l end
    return out
  end
  local function Ch(name, lines, armor)
    local out = { name, "Soulbound", "Hands", "Plate", tostring(armor or 60) .. " Armor" }
    for _, l in ipairs(lines or {}) do out[#out + 1] = l end
    return out
  end
  local list = {}
  local function add(label, cand, eq, slot, lv)
    list[#list + 1] = { id = #list + 1, label = label, cand = cand, eq = eq, slot = slot, lv = lv }
  end
  add("real Khan vs Pads", KHAN, PADS, "Shoulder", 48)
  add("real Pads vs Khan", PADS, KHAN, "Shoulder", 48)
  add("real Safety vs FeralShoes", SAFETY, FERALSHOES, "Feet", 48)
  add("real FeralShoes vs Safety", FERALSHOES, SAFETY, "Feet", 48)
  add("real Ring vs Vana", RING, VANA, "Finger", 48)
  add("real Vana vs Ring", VANA, RING, "Finger", 48)
  add("real Lambent vs Darktide", LAMBENT, DARKTIDE, "Back", 48)
  add("real Darktide vs Lambent", DARKTIDE, LAMBENT, "Back", 48)
  add("Str20 vs plain", Cc("Str Chest", { "+20 Strength" }), Cc("Plain Chest"), "Chest", 49)
  add("Str10 vs plain", Cc("Str Chest", { "+10 Strength" }), Cc("Plain Chest"), "Chest", 49)
  add("Str20 vs Crit1%", Cc("Str Chest", { "+20 Strength" }), Cc("Crit Chest", { CRIT:format(1) }), "Chest", 49)
  add("Crit1% vs Str10", Cc("Crit Chest", { CRIT:format(1) }), Cc("Str Chest", { "+10 Strength" }), "Chest", 49)
  add("Crit1% vs plain", Cc("Crit Chest", { CRIT:format(1) }), Cc("Plain Chest"), "Chest", 49)
  add("Crit2% vs plain", Cc("Crit Chest", { CRIT:format(2) }), Cc("Plain Chest"), "Chest", 49)
  add("Hit1% vs plain", Cc("Hit Chest", { HIT:format(1) }), Cc("Plain Chest"), "Chest", 49)
  add("Hit2% vs Str20", Cc("Hit Chest", { HIT:format(2) }), Cc("Str Chest", { "+20 Strength" }), "Chest", 49)
  add("Haste10 vs plain", Cc("Haste Chest", { "+10 Haste Rating" }), Cc("Plain Chest"), "Chest", 49)
  add("Haste10 vs Crit1%", Cc("Haste Chest", { "+10 Haste Rating" }), Cc("Crit Chest", { CRIT:format(1) }), "Chest", 49)
  add("Agi20 vs plain", Cc("Agi Chest", { "+20 Agility" }, "Leather"), Cc("Plain Chest", nil, "Leather"), "Chest", 49)
  add("Agi20 vs Str20", Cc("Agi Chest", { "+20 Agility" }, "Leather"), Cc("Str Chest", { "+20 Strength" }, "Leather"), "Chest", 49)
  add("AP20 vs Str10", Cc("AP Chest", { "Equip: +20 Attack Power." }), Cc("Str Chest", { "+10 Strength" }), "Chest", 49)
  add("Exp1% vs plain", Cc("Exp Chest", { "Equip: Increases your expertise by 1%." }), Cc("Plain Chest"), "Chest", 49)
  add("Stamina15 vs plain", Cc("Sta Chest", { "+15 Stamina" }), Cc("Plain Chest"), "Chest", 49)
  add("Intellect10 vs Str10", Cc("Int Chest", { "+10 Intellect" }), Cc("Str Chest", { "+10 Strength" }), "Chest", 49)
  add("Spirit5+Int5 vs plain", Cc("Mix Chest", { "+5 Spirit", "+5 Intellect" }), Cc("Plain Chest"), "Chest", 49)
  add("Healing22 vs plain", Cc("Heal Chest", { "Equip: Increases healing done by spells and effects by up to 22." }), Cc("Plain Chest"), "Chest", 49)
  add("ExpertiseRating10 vs plain", Cc("ExpR Chest", { "+10 Expertise Rating" }), Cc("Plain Chest"), "Chest", 49)
  add("Armor246 vs 120", Cc("Armor Chest", nil, "Plate", 246), Cc("Plain Chest", nil, "Plate", 120), "Chest", 49)
  add("SwordSkill glove vs plain", Ch("Skill Glove", { "+5 Sword Skill" }), Ch("Plain Glove"), "Hands", 49)
  add("Str10+Sta5 vs plain", Cc("Str Sta Chest", { "+10 Strength", "+5 Stamina" }), Cc("Plain Chest"), "Chest", 49)
  add("plain vs Str10+Int5", Cc("Plain Chest"), Cc("Str Int Chest", { "+10 Strength", "+5 Intellect" }), "Chest", 49)
  add("plain vs plain", Cc("Plain A"), Cc("Plain B"), "Chest", 49)
  add("SpellPower10 vs plain", Cc("SP Chest", { "Equip: Increases damage and healing done by magical spells and effects by up to 10." }), Cc("Plain Chest"), "Chest", 49)
  return list
end
local CORPUS33 = buildCorpus33()

local function hashOf(s)
  local h = 7
  for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483647 end
  return h
end

-- The pinned 4-arg cells for WARRIOR arms, leveling (one per grid word).
local ARMS_J4 = {
  [1] = "J4\tWARRIOR\tarms\tleveling\t1\tUPGRADE\t0.048309179\t0.005755987\tattack power\tAP share -20%",
  [2] = "J4\tWARRIOR\tarms\tleveling\t2\tUPGRADE\t0.013119534\t0.003935860\tcrit\tAgi->Crit level extrapolation +30%",
  [3] = "J4\tWARRIOR\tarms\tleveling\t3\tUPGRADE\t0.024154589\t0.002877994\tattack power\tAP share -20%",
  [4] = "J4\tWARRIOR\tarms\tleveling\t4\tUPGRADE\t0.010714286\t0.001212023\tcrit\tcrit multiplier low",
  [5] = "J4\tWARRIOR\tarms\tleveling\t5\tUPGRADE\t0.010309278\t0.000000000\thit\twhite share -20%",
  [6] = "J4\tWARRIOR\tarms\tleveling\t6\tSIDEGRADE\t0.007500000\t0.001500000\thaste\thaste scaling -20%",
  [7] = "J4\tWARRIOR\tarms\tleveling\t7\tUPGRADE\t0.010526316\t0.000000000\texpertise\tcrit multiplier low",
  [8] = "J4\tWARRIOR\tarms\tleveling\t8\tnil\tnot_physical_pair\tthe pair moves no physical DPS stat",
  [9] = "J4\tWARRIOR\tarms\tleveling\t9\tnil\tnot_physical_pair\tthe pair moves no physical DPS stat",
  [10] = "J4\tWARRIOR\tarms\tleveling\t10\tnil\tmoves_unpriced\tthe pair moves Intellect, which the physical model does not price",
  [11] = "J4\tWARRIOR\tarms\tleveling\t11\tnil\tmoves_unpriced\tthe pair moves SpellPower, which the physical model does not price",
  [12] = "J4\tWARRIOR\tarms\tleveling\t12\tnil\tmoves_unpriced\tthe pair moves ExpertiseRating, which the physical model does not price",
  [13] = "J4\tWARRIOR\tarms\tleveling\t13\tnil\tmoves_unpriced\tthe pair moves WeaponSkill, which the physical model does not price",
  [14] = "J4\tWARRIOR\tarms\tleveling\t14\tUPGRADE\t0.084541063\t0.008544044\tattack power\tAP share -20%",
  [15] = "J4\tWARRIOR\tarms\tleveling\t15\tnil\tmoves_unpriced\tthe pair moves WeaponSpeed, which the physical model does not price",
  [16] = "J4\tWARRIOR\tarms\tleveling\t16\tnil\tmoves_unpriced\tthe pair moves Xyz, which the physical model does not price",
  [17] = "J4\tWARRIOR\tarms\tleveling\t17\tUPGRADE\t0.048309179\t0.005755987\tattack power\tAP share -20%",
  [18] = "J4\tWARRIOR\tarms\tleveling\t18\tUPGRADE\t0.059541063\t0.005817659\tattack power\tAP share -20%",
  [19] = "J4\tWARRIOR\tarms\tleveling\t19\tUPGRADE\t0.021134021\t0.001224518\tcrit\tcrit multiplier low",
  [20] = "J4\tWARRIOR\tarms\tleveling\t20\tnil\tnot_physical_pair\tthe pair moves no physical DPS stat",
}

do
  local j4 = {}
  local noIgnored, flagNoop, cells = 0, 0, 0
  local function j4line(p, ctx, i, w, mode)
    local s = specFor(p[1], p[2], ctx, 49)
    local r, why, cause = P.judge(w, {}, s, base49(), mode)
    if type(r) == "table" then
      if r.ignored ~= nil then noIgnored = noIgnored + 1 end
      return ("J4\t%s\t%s\t%s\t%d\t%s\t%.9f\t%.9f\t%s\t%s"):format(p[1], p[2], ctx, i,
        tostring(r.state), r.margin, r.band, tostring(r.driving), tostring(r.bandSource))
    end
    return ("J4\t%s\t%s\t%s\t%d\tnil\t%s\t%s"):format(p[1], p[2], ctx, i, tostring(cause), tostring(why))
  end
  for _, p in ipairs(PROFILES) do
    for _, ctx in ipairs(CTX) do
      for i, w in ipairs(GRID_WORDS) do
        cells = cells + 1
        local line = j4line(p, ctx, i, w)
        j4[#j4 + 1] = line
        -- The fifth argument changes nothing unless it carries the flag.
        local cEmpty = j4line(p, ctx, i, w, {})
        local cOff = j4line(p, ctx, i, w, { unmeasured = false })
        if cEmpty == line and cOff == line then flagNoop = flagNoop + 1 end
      end
    end
  end
  check(cells == 660, "C. the control grid is 20 words x 11 profiles x 3 contexts = 660 cells (got " .. cells .. ")")
  check(noIgnored == 0, "C. no 4-arg (or flagless 5-arg) P.judge result carries an `ignored` key (got " .. noIgnored .. ")")
  check(flagNoop == 660, "C. { } and { unmeasured = false } change nothing on the grid (got " .. flagNoop .. "/660)")
  local j4blob = table.concat(j4, "\n")
  check(#j4blob == J4_LEN and hashOf(j4blob) == J4_HASH,
    "C. the 4-arg P.judge grid is the 4827cc4 snapshot (len " .. #j4blob .. " hash " .. hashOf(j4blob)
      .. " vs " .. J4_LEN .. "/" .. J4_HASH .. ")")
  for i, want in ipairs(ARMS_J4) do
    local got = j4line({ "WARRIOR", "arms" }, "leveling", i, GRID_WORDS[i])
    check(got == want, "C. 4-arg arms cell " .. i .. " matches the pinned snapshot (want " .. want .. ", got " .. got .. ")")
  end

  -- The evaluate control grid (authority withheld) — 33 x 3 x 11 = 1089 cells.
  local eLines = {}
  local saved = V.physicalAuthority
  V.physicalAuthority = nil
  for _, prof in ipairs(PROFILES) do
    for _, e in ipairs(CORPUS33) do
      for _, ctx in ipairs(CTX) do
        local s = specFor(prof[1], prof[2], ctx, e.lv or 49)
        local bv, br, bd = V.evaluate(e.cand, e.eq, s, nil, e.slot, base49())
        local extra = ""
        if type(bd) == "table" then
          extra = "arb=" .. tostring(bd.arbitration and bd.arbitration.model) .. "/"
            .. tostring(bd.arbitration and bd.arbitration.state)
            .. " dec=" .. tostring(bd.decidedBy) .. " tot=" .. tostring(bd.tradeOffText)
        end
        eLines[#eLines + 1] = ("E\t%s\t%s\t%s\t%s\t%s"):format(tostring(e.id), ctx, tostring(bv), plain(br), extra)
      end
    end
  end
  -- The 15 weapon cells (compareWeapon W1-W5 x 3 contexts).
  local wLines = {}
  for _, w in ipairs(WEAPON_FIXTURES) do
    for _, ctx in ipairs(CTX) do
      local s = specFor(w.cls, w.key, ctx, w.lv)
      local v, r, d = V.compareWeapon(w.cand, w.eq, true, s, true, nil, nil, base49())
      local extra = type(d) == "table"
        and ("arb=" .. tostring(d.arbitration and d.arbitration.model) .. "/"
          .. tostring(d.arbitration and d.arbitration.state)) or ""
      wLines[#wLines + 1] = ("W\t%s\t%s\t%s\t%s\t%s"):format(w.label, ctx, tostring(v), plain(r), extra)
    end
  end
  V.physicalAuthority = saved
  local eBlob = table.concat(eLines, "\n")
  local wBlob = table.concat(wLines, "\n")
  local allLines = 660 + #eLines + #wLines
  check(#eLines == 1089, "C. the evaluate control grid is 33 x 3 x 11 = 1089 cells (got " .. #eLines .. ")")
  check(#eBlob == E_LEN and hashOf(eBlob) == E_HASH,
    "C. the evaluate control grid is the 4827cc4 snapshot (len " .. #eBlob .. " hash " .. hashOf(eBlob)
      .. " vs " .. E_LEN .. "/" .. E_HASH .. ")")
  check(#wBlob == W_LEN and hashOf(wBlob) == W_HASH,
    "C. the 15 weapon cells are the 4827cc4 snapshot (len " .. #wBlob .. " hash " .. hashOf(wBlob)
      .. " vs " .. W_LEN .. "/" .. W_HASH .. ")")
  check(allLines == 1764, "C. the whole control dump is 1764 lines (got " .. allLines .. ")")

  -- Source scan over the TOC (the shipped set): ONE authority table per lane
  -- passes the flag and only the four models read `mode.unmeasured`.
  local tocF = io.open(root .. "/MightiePack/MightiePack.toc", "r")
  local toc = tocF and tocF:read("*a") or ""
  if tocF then tocF:close() end
  local flagAssign, modeRead, physModeNames, files = {}, {}, {}, 0
  for line in toc:gmatch("[^\r\n]+") do
    local rel = line:match("^(.+%.lua)%s*$")
    if rel then
      files = files + 1
      local f = io.open(root .. "/MightiePack/" .. rel, "r")
      local text = f and f:read("*a") or ""
      if f then f:close() end
      for _ in text:gmatch("unmeasured%s*=%s*true") do flagAssign[#flagAssign + 1] = rel end
      if text:find("mode%.unmeasured") then modeRead[#modeRead + 1] = rel end
      if text:find("PHYSICAL_MODE") then physModeNames[#physModeNames + 1] = rel end
    end
  end
  check(files >= 50, "C. the TOC scan read the shipped .lua files (got " .. files .. ")")
  check(join(flagAssign) == "Modules/Models/TankAuthority.lua,Modules/Models/CasterAuthority.lua,Modules/Models/HealerAuthority.lua,Modules/Models/PhysicalAuthority.lua,Modules/Models/BestSet.lua",
    "C. the ONLY shipped files passing unmeasured = true are the four authority lanes + BestSet (got "
      .. join(flagAssign) .. ")")
  check(join(modeRead) == "Modules/Models/Physical.lua,Modules/Models/Tank.lua,Modules/Models/Caster.lua,Modules/Models/Healer.lua",
    "C. only Physical.lua, Tank.lua, Caster.lua and Healer.lua read mode.unmeasured (got " .. join(modeRead) .. ")")
  check(#physModeNames == 1 and physModeNames[1] == "Modules/Models/PhysicalAuthority.lua",
    "C. only PhysicalAuthority.lua names PHYSICAL_MODE (got " .. join(physModeNames) .. ")")
  local paF = io.open(MODELS .. "PhysicalAuthority.lua", "r")
  local paSrc = paF and paF:read("*a") or ""
  if paF then paF:close() end
  check(paSrc:find("PHYSICAL_MODE = { unmeasured = true }", 1, true) ~= nil,
    "C. PhysicalAuthority passes the flag through ONE table: PHYSICAL_MODE = { unmeasured = true }")
  local physF = io.open(MODELS .. "Physical.lua", "r")
  local physSrc = physF and physF:read("*a") or ""
  if physF then physF:close() end
  check(physSrc:find("PHYSICAL_MODE", 1, true) == nil,
    "C. Physical.lua never names PHYSICAL_MODE — it only reads mode.unmeasured")
  check(physSrc:find("VETO_UPGRADE", 1, true) == nil, "C. Physical.lua sets no VETO_UPGRADE")
  check(type(P.FLOOR) == "number" and P.FLOOR == 0.01,
    "C. P.FLOOR is still the judge's own 1% floor (got " .. tostring(P.FLOOR) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- D. THE GATE (S3P-AC4) — A2 arithmetic, FLOOR, judgeState never read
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
    local token, state = PA.gate(g[1], g[2])
    check(token == g[3] and state == g[4],
      "D. gate(" .. g[1] .. ", " .. g[2] .. "): " .. g[3] .. "/" .. g[4] .. " — " .. g[5]
        .. " (got " .. tostring(token) .. "/" .. tostring(state) .. ")")
  end
  local tn, sn = PA.gate(nil, 0.01)
  check(tn == nil and sn == nil, "D. gate(nil, band) returns nil")
  local tb, sb = PA.gate(0.02, nil)
  check(tb == nil and sb == nil, "D. gate(margin, nil) returns nil")
  check(PA.FLOOR == 0.005, "D. PA.FLOOR is 0.005")
  check(P.FLOOR == 0.01, "D. P.FLOOR is still 0.01 (the judge's own symmetric floor)")

  -- P.PERTURB uses profile-relative critMultDelta = 0.15 (Batch 3 PR 5a Trap 2 fix).
  check(P.PERTURB.apWeight == 0.20 and P.PERTURB.whiteShare == 0.20
    and P.PERTURB.hasteWeight == 0.20 and P.PERTURB.critMultDelta == 0.15
    and P.PERTURB.levelScale == 0.30,
    "D. P.PERTURB carries profile-relative critMultDelta = 0.15")

  -- judgeState is recorded and never read for the verdict (F2): arms Crit 1%
  -- (Impale 2/2 critMult=2.20) is UPGRADE at +1.1%; arms Haste 10 vs Crit 1%
  -- is SIDEGRADE to the judge and a net loss to A2.
  local sArms = specFor("WARRIOR", "arms", "leveling")
  local t, c, d = decide({ Crit = 14 }, {}, sArms)
  check(t == "UPGRADE" and c == "physical DPS +1.1%",
    "D. F2: arms Crit 1% upgrades under A2 (got " .. fmt(t, c) .. ")")
  check(type(d) == "table" and d.physicalAuthority and d.physicalAuthority.judgeState == "UPGRADE",
    "D. F2: the judge's own state is recorded as UPGRADE (got "
      .. tostring(d and d.physicalAuthority and d.physicalAuthority.judgeState) .. ")")
  local t2, c2, d2 = decide({ Haste = 10 }, { Crit = 14 }, sArms)
  check(t2 == "NOT_UPGRADE" and c2 == "net loss (physical DPS -0.3%)",
    "D. F2: arms Haste 10 vs Crit 1% is a net loss under A2 (got " .. fmt(t2, c2) .. ")")
  check(type(d2) == "table" and d2.physicalAuthority and d2.physicalAuthority.judgeState == "SIDEGRADE",
    "D. F2: judgeState is SIDEGRADE while the authority says net loss")
  check(d2.physicalAuthority.state == "neg" and d2.physicalAuthority.upgrade == false,
    "D. the authority records its own state (neg), never the judge's")
  -- The gate is the only reader of margin/band: PA.gate takes two numbers.
  local gf = io.open(MODELS .. "PhysicalAuthority.lua", "r")
  local gaSrc = gf and gf:read("*a") or ""
  if gf then gf:close() end
  check(gaSrc:find("function PA.gate(margin, band)", 1, true) ~= nil,
    "D. PA.gate is the A2 gate on (margin, band)")
  check(gaSrc:find("max(band, PA.FLOOR)", 1, true) ~= nil,
    "D. the gain floor is max(band, PA.FLOOR)")
  check(gaSrc:find("margin < -band", 1, true) ~= nil,
    "D. the loss rule is margin < -band")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- E. CORPUS ANCHORS (S3P-AC6) — §12.1 at the declared L48 totals
-- ═══════════════════════════════════════════════════════════════════════════
do
  local TAIL5 = "(Intellect, Stamina, Armor, Healing, Spell Damage not measured for physical DPS)"
  local ROWS = {
    { "Khan vs Pads", KHAN_S, PADS_S, "WARRIOR", "arms", "UPGRADE",
      "physical DPS +0.8% " .. TAIL5, 0.803571, 0.241071, "crit",
      "Intellect,Stamina,Armor,Healing,SpellDamage", "SIDEGRADE", "pos" },
    -- Batch 3 PR 5a C1-2: Ret spell channel split (exempt from Agi-crit);
    -- Khan vs Pads drops to +0.459% / +0.460% (about even, band ±0.1%).
    { "Khan vs Pads", KHAN_S, PADS_S, "PALADIN", "ret", "NOT_UPGRADE",
      "about even (physical DPS +0.5% · band ±0.1%) (Stamina, Armor, Healing not measured for physical DPS)",
      0.458917, 0.137675, "crit",
      "Stamina,Armor,Healing", "SIDEGRADE", "neu" },
    { "Khan vs Pads", KHAN_S, PADS_S, "HUNTER", "beast_mastery", "UPGRADE",
      "physical DPS +1.8% (Stamina, Armor, Healing, Spell Damage not measured for physical DPS)",
      1.806895, 0.190156, "attack power",
      "Stamina,Armor,Healing,SpellDamage", "UPGRADE", "pos" },
    { "Pads vs Khan", PADS_S, KHAN_S, "WARRIOR", "arms", "NOT_UPGRADE",
      "net loss (physical DPS -0.8%) " .. TAIL5, -0.803571, 0.241071, "crit",
      "Intellect,Stamina,Armor,Healing,SpellDamage", "SIDEGRADE", "neg" },
    { "Lambent vs Darktide", LAMBENT_S, DARKTIDE_S, "WARRIOR", "arms", "UPGRADE",
      "physical DPS +0.6% (Spirit, Stamina, Armor not measured for physical DPS)",
      0.560516, 0.121700, "attack power", "Spirit,Stamina,Armor", "SIDEGRADE", "pos" },
    { "Darktide vs Lambent", DARKTIDE_S, LAMBENT_S, "WARRIOR", "arms", "NOT_UPGRADE",
      "net loss (physical DPS -0.6%) (Spirit, Stamina, Armor not measured for physical DPS)",
      -0.568280, 0.119371, "attack power", "Spirit,Stamina,Armor", "SIDEGRADE", "neg" },
    { "Ring vs Vana", RING_S, VANA_S, "ROGUE", "combat", "UPGRADE",
      "physical DPS +0.8% (Stamina, Healing, Spell Damage not measured for physical DPS)",
      0.834175, 0.0864, "attack power", "Stamina,Healing,SpellDamage", "SIDEGRADE", "pos" },
    { "Ring vs Vana", RING_S, VANA_S, "WARRIOR", "arms", "NOT_UPGRADE",
      "about even (physical DPS -0.0% · band ±0.1%) (Stamina, Healing, Spell Damage not measured for physical DPS)",
      -0.041138, 0.060122, "attack power", "Stamina,Healing,SpellDamage", "SIDEGRADE", "neu" },
    { "Ring vs Vana", RING_S, VANA_S, "HUNTER", "beast_mastery", "UPGRADE",
      "physical DPS +1.6% (Stamina, Healing, Spell Damage not measured for physical DPS)",
      1.626852, 0.166296, "attack power", "Stamina,Healing,SpellDamage", "UPGRADE", "pos" },
    { "Vana vs Ring", VANA_S, RING_S, "ROGUE", "combat", "NOT_UPGRADE",
      "net loss (physical DPS -0.8%) (Stamina, Healing, Spell Damage not measured for physical DPS)",
      -0.832599, 0.0862, "attack power", "Stamina,Healing,SpellDamage", "SIDEGRADE", "neg" },
    { "Safety vs FeralShoes", SAFETY_S, FERALSHOES_S, "WARRIOR", "arms", "NOT_UPGRADE",
      "about even (physical DPS +0.0% · band ±0.0%) (Stamina, Armor not measured for physical DPS)",
      0.0000, 0.0000, "attack power", "Stamina,Armor", "SIDEGRADE", "neu" },
    { "FeralShoes vs Safety", FERALSHOES_S, SAFETY_S, "WARRIOR", "arms", "NOT_UPGRADE",
      "about even (physical DPS +0.0% · band ±0.0%) (Stamina, Armor not measured for physical DPS)",
      0.0000, 0.0000, "attack power", "Stamina,Armor", "SIDEGRADE", "neu" },
  }
  for _, row in ipairs(ROWS) do
    for _, ctx in ipairs({ "leveling", "dungeon" }) do
      local spec = specFor(row[4], row[5], ctx, 48)
      local t, c, d = PA.decide(row[2], row[3], spec, base48(), "Shoulder")
      local a = type(d) == "table" and d.physicalAuthority or nil
      check(t == row[6], "E. " .. row[1] .. " " .. row[5] .. " " .. ctx .. ": token " .. row[6]
        .. " (got " .. tostring(t) .. ")")
      check(c == row[7], "E. " .. row[1] .. " " .. row[5] .. " " .. ctx .. ": clause + tail exact (want "
        .. row[7] .. ", got " .. tostring(c) .. ")")
      check(a ~= nil and near(a.margin, row[8] / 100, 2e-5),
        "E. " .. row[1] .. " " .. row[5] .. " " .. ctx .. ": margin (want " .. row[8] .. "%, got "
          .. tostring(a and a.margin * 100) .. ")")
      check(a ~= nil and near(a.band, row[9] / 100, 2e-5),
        "E. " .. row[1] .. " " .. row[5] .. " " .. ctx .. ": band (want " .. row[9] .. "%, got "
          .. tostring(a and a.band * 100) .. ")")
      check(a ~= nil and a.driving == row[10] and join(a.ignored) == row[11] and a.judgeState == row[12],
        "E. " .. row[1] .. " " .. row[5] .. " " .. ctx .. ": driving/ignored/judgeState (got "
          .. tostring(a and a.driving) .. " / " .. tostring(a and join(a.ignored)) .. " / "
          .. tostring(a and a.judgeState) .. ")")
      check(a ~= nil and a.level == 48 and a.bracket == "45-49" and a.weightsKey == row[5]
        and a.context == ctx and a.state == row[13],
        "E. " .. row[1] .. " " .. row[5] .. " " .. ctx .. ": level 48, bracket 45-49, weightsKey "
          .. row[5] .. ", context " .. ctx .. ", state " .. row[13] .. " (got "
          .. tostring(a and a.state) .. ")")
    end
  end

  -- The evaluate-level control and armed lines for the §12.1 pairs.
  local EV = {
    { label = "Khan vs Pads arms", cand = KHAN, eq = PADS, spec = specFor("WARRIOR", "arms", "leveling", 48),
      ctrlV = "TRADE_OFF",
      ctrlR = "decided by Strength & Attack Power & Stamina [Arms] — +Armor vs −Stamina — the 5 Stamina you'd give up is only 3% of the 160 Stamina you have, and the 155 Armor you'd gain is 6% of the 2800 Armor you have, so the loss does not settle it",
      authV = "UPGRADE", authR = "physical DPS +0.8% " .. TAIL5 },
    { label = "Khan vs Pads ret leveling", cand = KHAN, eq = PADS, spec = specFor("PALADIN", "ret", "leveling", 48),
      ctrlV = "NOT_UPGRADE", ctrlR = "decided by Intellect (ranked for Champion of the Light) [Retribution] — Spell Penetration is named, not measured: it is not ranked for Retribution and no price is invented for it.",
      authV = "NOT_UPGRADE", authR = "about even (physical DPS +0.5% · band ±0.1%) (Stamina, Armor, Healing not measured for physical DPS)" },
    { label = "Khan vs Pads ret dungeon", cand = KHAN, eq = PADS, spec = specFor("PALADIN", "ret", "dungeon", 48),
      ctrlV = "NOT_UPGRADE", ctrlR = "decided by Spell Damage [Retribution] — Spell Penetration is named, not measured: it is not ranked for Retribution and no price is invented for it.",
      authV = "NOT_UPGRADE", authR = "about even (physical DPS +0.5% · band ±0.1%) (Stamina, Armor, Healing not measured for physical DPS)" },
    { label = "Khan vs Pads BM", cand = KHAN, eq = PADS, spec = specFor("HUNTER", "beast_mastery", "leveling", 48),
      ctrlV = "UPGRADE", ctrlR = "decided by Agility & Spirit [Beast Mastery]",
      authV = "UPGRADE", authR = "physical DPS +1.8% (Stamina, Armor, Healing, Spell Damage not measured for physical DPS)" },
    { label = "Pads vs Khan arms", cand = PADS, eq = KHAN, spec = specFor("WARRIOR", "arms", "leveling", 48),
      ctrlV = "TRADE_OFF", ctrlR = "decided by Strength & Attack Power & Stamina [Arms] — +Stamina vs −Armor",
      authV = "NOT_UPGRADE", authR = "net loss (physical DPS -0.8%) " .. TAIL5 },
    { label = "Safety vs FeralShoes arms", cand = SAFETY, eq = FERALSHOES, spec = specFor("WARRIOR", "arms", "leveling", 48),
      ctrlV = "UPGRADE", ctrlR = "decided by Strength & Attack Power & Stamina [Arms]",
      authV = "NOT_UPGRADE", authR = "about even (physical DPS +0.0% · band ±0.0%) (Stamina, Armor not measured for physical DPS)" },
    { label = "FeralShoes vs Safety arms", cand = FERALSHOES, eq = SAFETY, spec = specFor("WARRIOR", "arms", "leveling", 48),
      ctrlV = "NOT_UPGRADE", ctrlR = "decided by Strength & Attack Power & Stamina [Arms]",
      authV = "NOT_UPGRADE", authR = "about even (physical DPS +0.0% · band ±0.0%) (Stamina, Armor not measured for physical DPS)" },
    { label = "Ring vs Vana combat", cand = RING, eq = VANA, spec = specFor("ROGUE", "combat", "leveling", 48),
      ctrlV = "UPGRADE",
      ctrlR = "decided by Agility [Combat]",
      authV = "UPGRADE", authR = "physical DPS +0.8% (Stamina, Healing, Spell Damage not measured for physical DPS)" },
  }
  for _, e in ipairs(EV) do
    local bv, br = control(e.cand, e.eq, e.spec, nil, "Shoulder", base48())
    check(bv == e.ctrlV and br == e.ctrlR,
      "E. " .. e.label .. " control: " .. e.ctrlV .. " — " .. e.ctrlR:sub(1, 80)
        .. " (got " .. fmt(bv, br) .. ")")
    local av, ar, ad = evaluate(e.cand, e.eq, e.spec, nil, "Shoulder", base48())
    check(av == e.authV and ar == e.authR,
      "E. " .. e.label .. " armed: " .. e.authV .. " — " .. e.authR
        .. " (got " .. fmt(av, ar) .. ")")
    check(type(ad) == "table" and type(ad.physicalAuthority) == "table",
      "E. " .. e.label .. ": d.physicalAuthority rides the answer")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- F. WORDS IN THE MARGIN (S3P-AC7) — §12.2's rows (WARRIOR arms, L49)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local function row(label, cand, eq, spec, tok, clause, margin, band, judgeState)
    local t, c, d = decide(cand, eq, spec, base49(), "Chest")
    local a = type(d) == "table" and d.physicalAuthority or nil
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
  local sArms = specFor("WARRIOR", "arms", "leveling")
  row("Strength 20 vs plain", { Strength = 20 }, {}, sArms, "UPGRADE",
    "physical DPS +4.8%", 4.8309, 0.5756, "UPGRADE")
  row("Strength 20 vs Crit 1%", { Strength = 20 }, { Crit = 14 }, sArms, "UPGRADE",
    "physical DPS +3.7%", 3.707729, 0.569432, "UPGRADE")
  row("Crit 1% vs Strength 10", { Crit = 14 }, { Strength = 10 }, sArms, "NOT_UPGRADE",
    "net loss (physical DPS -1.4%)", -1.369910, 0.290883, "NOT_UPGRADE")
  row("Crit 1% vs plain", { Crit = 14 }, {}, sArms, "UPGRADE",
    "physical DPS +1.1%", 1.071429, 0.121202, "UPGRADE")
  row("Crit 2% vs plain", { Crit = 28 }, {}, sArms, "UPGRADE",
    "physical DPS +2.1%", 2.142857, 0.242405, "UPGRADE")
  row("Hit 1% vs plain (leveling)", { Hit = 10 }, {}, sArms, "UPGRADE",
    "physical DPS +1.0%", 1.0309, 0.0000, "UPGRADE")
  row("Hit 1% vs plain (dungeon)", { Hit = 10 }, {}, specFor("WARRIOR", "arms", "dungeon"), "UPGRADE",
    "physical DPS +1.0%", 1.0417, 0.0000, "UPGRADE")
  row("Hit 1% vs plain (raid)", { Hit = 10 }, {}, specFor("WARRIOR", "arms", "raid"), "UPGRADE",
    "physical DPS +1.1%", 1.0638, 0.0000, "UPGRADE")
  row("Hit 1% vs Crit 1%", { Hit = 10 }, { Crit = 14 }, sArms, "NOT_UPGRADE",
    "about even (physical DPS -0.1% · band ±0.1%)", -0.051546, 0.122452, "SIDEGRADE")
  row("Hit 40 (4%) vs plain (leveling)", { Hit = 40 }, {}, sArms, "UPGRADE",
    "physical DPS +3.1%", 3.0928, 0.0000, "UPGRADE")
  row("Hit 40 (4%) vs plain (dungeon)", { Hit = 40 }, {}, specFor("WARRIOR", "arms", "dungeon"), "UPGRADE",
    "physical DPS +4.2%", 4.1667, 0.0000, "UPGRADE")
  row("Hit 40 (4%) vs plain (raid)", { Hit = 40 }, {}, specFor("WARRIOR", "arms", "raid"), "UPGRADE",
    "physical DPS +4.3%", 4.2553, 0.0000, "UPGRADE")
  row("Hit 2% vs Strength 20 (leveling)", { Hit = 20 }, { Strength = 20 }, sArms, "NOT_UPGRADE",
    "net loss (physical DPS -2.9%)", -2.8687, 0.5875, "NOT_UPGRADE")
  row("Hit 2% vs Strength 20 (dungeon)", { Hit = 20 }, { Strength = 20 }, specFor("WARRIOR", "arms", "dungeon"),
    "NOT_UPGRADE", "net loss (physical DPS -2.8%)", -2.8482, 0.5876, "NOT_UPGRADE")
  row("Haste 10 (1%) vs plain", { Haste = 10 }, {}, sArms, "UPGRADE",
    "physical DPS +0.7%", 0.7500, 0.1500, "SIDEGRADE")
  row("Haste 10 vs Crit 1%", { Haste = 10 }, { Crit = 14 }, sArms, "NOT_UPGRADE",
    "net loss (physical DPS -0.3%)", -0.329464, 0.148393, "SIDEGRADE")
  row("Agility 20 vs plain", { Agility = 20 }, {}, sArms, "UPGRADE",
    "physical DPS +1.3%", 1.311953, 0.393586, "UPGRADE")
  row("Agility 20 vs Strength 20", { Agility = 20 }, { Strength = 20 }, sArms, "NOT_UPGRADE",
    "net loss (physical DPS -3.6%)", -3.582344, 0.583150, "NOT_UPGRADE")
  row("AttackPower 20 vs Strength 10", { AttackPower = 20 }, { Strength = 10 }, sArms, "NOT_UPGRADE",
    "about even (physical DPS +0.0% · band ±0.0%)", 0.0000, 0.0000, "SIDEGRADE")
  row("Expertise 1% vs plain (leveling)", { Expertise = 1 }, {}, sArms, "UPGRADE",
    "physical DPS +1.1%", 1.0526, 0.0000, "UPGRADE")
  row("Expertise 1% vs plain (dungeon)", { Expertise = 1 }, {}, specFor("WARRIOR", "arms", "dungeon"), "UPGRADE",
    "physical DPS +1.1%", 1.0582, 0.0000, "UPGRADE")
  row("Expertise 1% vs Strength 10", { Expertise = 1 }, { Strength = 10 }, sArms, "NOT_UPGRADE",
    "net loss (physical DPS -1.4%)", -1.3883, 0.2908, "NOT_UPGRADE")
  row("Stamina 15 vs plain", { Stamina = 15 }, {}, sArms, "NOT_UPGRADE",
    "about even (physical DPS +0.0% · band ±0.0%) (Stamina not measured for physical DPS)", 0.0000, 0.0000, "SIDEGRADE")
  row("Intellect 10 vs Strength 10", { Intellect = 10 }, { Strength = 10 }, sArms, "NOT_UPGRADE",
    "net loss (physical DPS -2.4%) (Intellect not measured for physical DPS)", -2.4155, 0.2878, "NOT_UPGRADE")
  row("Spirit 5 + Intellect 5 vs plain", { Spirit = 5, Intellect = 5 }, {}, sArms, "NOT_UPGRADE",
    "about even (physical DPS +0.0% · band ±0.0%) (Intellect, Spirit not measured for physical DPS)",
    0.0000, 0.0000, "SIDEGRADE")
  row("SpellPower 10 (combined) vs plain", { Healing = 10, SpellDamage = 10 }, {}, sArms, "NOT_UPGRADE",
    "about even (physical DPS +0.0% · band ±0.0%) (Healing, Spell Damage not measured for physical DPS)",
    0.0000, 0.0000, "SIDEGRADE")
  row("Healing 22 vs plain", { Healing = 22 }, {}, sArms, "NOT_UPGRADE",
    "about even (physical DPS +0.0% · band ±0.0%) (Healing not measured for physical DPS)", 0.0000, 0.0000, "SIDEGRADE")
  row("Expertise Rating 10 vs plain", { ExpertiseRating = 10 }, {}, sArms, "NOT_UPGRADE",
    "about even (physical DPS +0.0% · band ±0.0%) (Expertise Rating not measured for physical DPS)",
    0.0000, 0.0000, "SIDEGRADE")
  row("Armor 246 vs 120", { Armor = 246 }, { Armor = 120 }, sArms, "NOT_UPGRADE",
    "about even (physical DPS +0.0% · band ±0.0%) (Armor not measured for physical DPS)", 0.0000, 0.0000, "SIDEGRADE")
  row("Strength 10 + Stamina 5 vs plain", { Strength = 10, Stamina = 5 }, {}, sArms, "UPGRADE",
    "physical DPS +2.4% (Stamina not measured for physical DPS)", 2.4155, 0.2878, "UPGRADE")
  row("plain vs Strength 10 + Intellect 5", {}, { Strength = 10, Intellect = 5 }, sArms, "NOT_UPGRADE",
    "net loss (physical DPS -2.4%) (Intellect not measured for physical DPS)", -2.4155, 0.2878, "NOT_UPGRADE")
  -- The 4-arg path of the Stamina pair is unchanged: the survival words stay
  -- silent and the pair moves no priced stat (not_physical_pair).
  local j, why, cause = P.judge({ Stamina = 15 }, {}, sArms, base49())
  check(j == nil and cause == "not_physical_pair" and why:find("no physical DPS stat", 1, true) ~= nil,
    "F. 4-arg Stamina 15 stays not_physical_pair (got " .. tostring(cause) .. ": " .. tostring(why) .. ")")
  local j2, why2, cause2 = P.judge({ Intellect = 10 }, { Strength = 10 }, sArms, base49())
  check(j2 == nil and cause2 == "moves_unpriced" and why2:find("Intellect", 1, true) ~= nil,
    "F. 4-arg Intellect 10 vs Strength 10 stays moves_unpriced (got " .. tostring(cause2) .. ": "
      .. tostring(why2) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- G. PER-PROFILE PRICED SET (S3P-AC8) — the profile sweeps of §13
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- RangedAttackPower 20 vs Agility 10 (dungeon, L49) on all 11 profiles.
  local RAP_SWEEP = {
    { "WARRIOR", "arms", "net loss (physical DPS -0.7%) (RangedAttackPower not measured for physical DPS)" },
    { "WARRIOR", "fury", "net loss (physical DPS -0.7%) (RangedAttackPower not measured for physical DPS)" },
    { "PALADIN", "ret", "net loss (physical DPS -0.4%) (RangedAttackPower not measured for physical DPS)" },
    { "SHAMAN", "enhancement", "net loss (physical DPS -0.3%) (RangedAttackPower not measured for physical DPS)" },
    { "DRUID", "feral_cat", "net loss (physical DPS -1.8%) (RangedAttackPower not measured for physical DPS)" },
    { "ROGUE", "assassination", "net loss (physical DPS -1.6%) (RangedAttackPower not measured for physical DPS)" },
    { "ROGUE", "combat", "net loss (physical DPS -1.6%) (RangedAttackPower not measured for physical DPS)" },
    { "ROGUE", "subtlety", "net loss (physical DPS -1.6%) (RangedAttackPower not measured for physical DPS)" },
    { "HUNTER", "beast_mastery", "net loss (physical DPS -0.2%)" },
    { "HUNTER", "marksmanship", "net loss (physical DPS -0.3%)" },
    { "HUNTER", "survival", "net loss (physical DPS -1.5%) (RangedAttackPower not measured for physical DPS)" },
  }
  for _, r in ipairs(RAP_SWEEP) do
    local spec = specFor(r[1], r[2], "dungeon", 49)
    local t, c, d = PA.decide({ RangedAttackPower = 20 }, { Agility = 10 }, spec, base49(), "Chest")
    check(t == "NOT_UPGRADE" and c == r[3],
      "G. " .. r[2] .. " RAP 20 vs Agi 10: " .. r[3] .. " (got " .. fmt(t, c) .. ")")
    local a = type(d) == "table" and d.physicalAuthority or nil
    check(a ~= nil and a.weightsKey == r[2],
      "G. " .. r[2] .. ": detail weightsKey is the profile (got " .. tostring(a and a.weightsKey) .. ")")
  end
  -- Expertise 1% vs plain (leveling, L49) on all 11 profiles.
  local EXP_SWEEP = {
    { "WARRIOR", "arms", "UPGRADE", "physical DPS +1.1%" },
    { "WARRIOR", "fury", "UPGRADE", "physical DPS +1.1%" },
    { "PALADIN", "ret", "UPGRADE", "physical DPS +0.7%" },
    { "SHAMAN", "enhancement", "UPGRADE", "physical DPS +0.6%" },
    { "DRUID", "feral_cat", "UPGRADE", "physical DPS +1.1%" },
    { "ROGUE", "assassination", "UPGRADE", "physical DPS +0.8%" },
    { "ROGUE", "combat", "UPGRADE", "physical DPS +0.9%" },
    { "ROGUE", "subtlety", "UPGRADE", "physical DPS +0.9%" },
    { "HUNTER", "beast_mastery", "NOT_UPGRADE",
      "about even (physical DPS +0.0% · band ±0.0%) (Expertise not measured for physical DPS)" },
    { "HUNTER", "marksmanship", "NOT_UPGRADE",
      "about even (physical DPS +0.0% · band ±0.0%) (Expertise not measured for physical DPS)" },
    { "HUNTER", "survival", "UPGRADE", "physical DPS +1.1%" },
  }
  local expNamed = 0
  for _, r in ipairs(EXP_SWEEP) do
    local spec = specFor(r[1], r[2], "leveling", 49)
    local t, c = PA.decide({ Expertise = 1 }, {}, spec, base49(), "Chest")
    check(t == r[3] and c == r[4],
      "G. " .. r[2] .. " Expertise 1% vs plain: " .. r[3] .. " — " .. r[4] .. " (got " .. fmt(t, c) .. ")")
    if c:find("(Expertise not measured for physical DPS)", 1, true) then expNamed = expNamed + 1 end
  end
  check(expNamed == 2, "G. Expertise is unmeasured-named for the 2 ranged hunters (got " .. expNamed .. ")")

  -- FeralAttackPower 20 vs Strength 10 (leveling, L49): priced ONLY on the cat.
  local FERAL_SWEEP = {
    { "WARRIOR", "arms", "NOT_UPGRADE", "net loss (physical DPS -2.4%) (Feral AP not measured for physical DPS)" },
    { "WARRIOR", "fury", "NOT_UPGRADE", "net loss (physical DPS -2.4%) (Feral AP not measured for physical DPS)" },
    { "PALADIN", "ret", "NOT_UPGRADE", "net loss (physical DPS -1.6%) (Feral AP not measured for physical DPS)" },
    { "SHAMAN", "enhancement", "NOT_UPGRADE", "net loss (physical DPS -1.5%) (Feral AP not measured for physical DPS)" },
    { "DRUID", "feral_cat", "NOT_UPGRADE", "about even (physical DPS +0.0% · band ±0.0%)" },
    { "ROGUE", "assassination", "NOT_UPGRADE", "net loss (physical DPS -1.2%) (Feral AP not measured for physical DPS)" },
    { "ROGUE", "combat", "NOT_UPGRADE", "net loss (physical DPS -1.2%) (Feral AP not measured for physical DPS)" },
    { "ROGUE", "subtlety", "NOT_UPGRADE", "net loss (physical DPS -1.2%) (Feral AP not measured for physical DPS)" },
    { "HUNTER", "beast_mastery", "NOT_UPGRADE", "about even (physical DPS +0.0% · band ±0.0%) (Feral AP not measured for physical DPS)" },
    { "HUNTER", "marksmanship", "NOT_UPGRADE", "about even (physical DPS +0.0% · band ±0.0%) (Feral AP not measured for physical DPS)" },
    { "HUNTER", "survival", "NOT_UPGRADE", "net loss (physical DPS -1.2%) (Feral AP not measured for physical DPS)" },
  }
  for _, r in ipairs(FERAL_SWEEP) do
    local spec = specFor(r[1], r[2], "leveling", 49)
    local t, c = PA.decide({ FeralAttackPower = 20 }, { Strength = 10 }, spec, base49(), "Chest")
    check(t == r[3] and c == r[4],
      "G. " .. r[2] .. " FeralAP 20 vs Str 10: " .. r[3] .. " — " .. r[4] .. " (got " .. fmt(t, c) .. ")")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- H. WEAPONS (S3P-AC9) — slot matrix, weapon words, glove line, compareWeapon
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- A7(d) Phase 1B: Ranged is true for the 3 Hunter profiles (6) and false for
  -- the 8 non-Hunter profiles (16); Main Hand is true for all 11 Physical profiles:
  -- 16/44 false.
  local ownCount = 0
  for _, p in ipairs(PROFILES) do
    local spec = specFor(p[1], p[2], "dungeon")
    for _, slot in ipairs({ "Main Hand", "main hand", "Ranged", "ranged" }) do
      if PA.owns(spec, slot) == false then ownCount = ownCount + 1 end
    end
  end
  check(ownCount == 18, "H. owns is false on non-Hunter Ranged + melee/DW Survival (8+1 = 9 -> 18/44) (got " .. ownCount .. "/44)")
  local mhTrue, ohwFalse, ohwTrue, rngTrue = 0, 0, 0, 0
  for _, p in ipairs(PROFILES) do
    local spec = specFor(p[1], p[2], "dungeon")
    if PA.owns(spec, "Main Hand") == true then mhTrue = mhTrue + 1 end
    if PA.owns(spec, "Off Hand Weapon") == true then ohwTrue = ohwTrue + 1 end
    if p[1] ~= "HUNTER" and PA.owns(spec, "Off Hand Weapon") == false then ohwFalse = ohwFalse + 1 end
    if p[1] == "HUNTER" and PA.owns(spec, "Ranged") == true then rngTrue = rngTrue + 1 end
  end
  check(mhTrue == 11, "H. owns(spec, Main Hand) == true for all 11 physical profiles (got " .. mhTrue .. "/11)")
  check(ohwFalse == 4, "H. owns(spec, Off Hand Weapon) == false for the 4 non-DW non-Hunter profiles (got " .. ohwFalse .. "/8)")
  check(ohwTrue == 7, "H. owns(spec, Off Hand Weapon) == true for 4 DW melee + 3 Hunter profiles (got " .. ohwTrue .. "/11)")
  check(rngTrue == 2, "H. owns(spec, Ranged) == true for the 2 ranged Hunter profiles (got " .. rngTrue .. "/2)")
  check(PA.owns(specFor("WARRIOR", "arms", "dungeon"), "Main Hand") == true, "H. owns(WARRIOR arms, Main Hand) == true")
  check(PA.owns(specFor("PALADIN", "ret", "dungeon"), "Main Hand") == true, "H. owns(PALADIN ret, Main Hand) == true (Phase 1B)")
  check(PA.owns(specFor("WARRIOR", "arms", "dungeon"), "Ranged") == false, "H. owns(WARRIOR arms, Ranged) == false")
  check(PA.owns(specFor("WARRIOR", "arms", "dungeon"), "Off Hand") == true,
    "H. owns(spec, Off Hand) == true (an off-hand armour/shield pair is in scope)")
  check(PA.owns(specFor("PALADIN", "ret", "dungeon"), "Off Hand") == true,
    "H. owns(spec, Off Hand) == true for a Ret paladin's shield")
  local sArms = specFor("WARRIOR", "arms", "dungeon")
  local armsProf = P.profileFor(sArms)
  local huntProf = P.profileFor(specFor("HUNTER", "beast_mastery", "dungeon"))
  for _, w in ipairs({ "WeaponDps", "RangedDps", "WeaponSpeed", "WandDps" }) do
    check(P.wordClass(w, armsProf, MODE) == "refused", "H. " .. w .. " is refused under the mode (melee profile)")
    check(P.wordClass(w, huntProf, MODE) == "refused", "H. " .. w .. " is refused under the mode (hunter profile)")
  end
  check(P.wordClass("WeaponSkill", armsProf, MODE) == "unmeasured", "H. WeaponSkill is unmeasured under the mode (C1-12)")
  check(P.wordClass("WeaponSkill", huntProf, MODE) == "unmeasured", "H. WeaponSkill is unmeasured under the mode (C1-12)")
  -- { WandDps, Intellect }: the walk names the refused word, not Intellect.
  local t, c, d, fb = decide({ WandDps = 5, Intellect = 5 }, {}, sArms, base49(), "Shoulder")
  check(t == nil and c == nil and d == nil and type(fb) == "table" and fb.word == "WandDps"
    and fb.cause == "moves_unpriced" and fb.suffix == true and fb.axis == "physicalDps"
    and type(fb.ignored) == "table" and join(fb.ignored) == "Intellect",
    "H. { WandDps, Intellect } names WandDps and records Intellect ignored (got "
      .. tostring(fb and fb.word) .. " / " .. tostring(fb and join(fb.ignored)) .. ")")
  local _, _, _, fb2 = decide({ Armor = 126, WeaponDps = 5 }, {}, sArms, base49(), "Shoulder")
  check(type(fb2) == "table" and fb2.word == "WeaponDps" and join(fb2.ignored) == "Armor",
    "H. a mixed pair records ignored beside the refused word (got " .. tostring(fb2 and fb2.word)
      .. " / " .. tostring(fb2 and join(fb2.ignored)) .. ")")
  for w in pairs({ WeaponDps = 1, RangedDps = 1, WeaponSpeed = 1, WandDps = 1 }) do
    local _, _, _, f = decide({ [w] = 5 }, {}, sArms, base49(), "Shoulder")
    check(type(f) == "table" and f.word == w and f.cause == "moves_unpriced" and f.suffix == true,
      "H. " .. w .. " refuses naming " .. w .. " (got " .. tostring(f and f.word) .. ")")
  end

  -- The +5 Sword Skill glove at evaluate level (C1-12: now answered, Weapon Skill unmeasured).
  local GLOVE_SWORD = { "Glove of the Sword", "Soulbound", "Hands", "Plate", "300 Armor", "+5 Sword Skill" }
  local GLOVE_PLAIN = { "Plain Glove", "Soulbound", "Hands", "Plate", "300 Armor" }
  local av, ar, ad = evaluate(GLOVE_SWORD, GLOVE_PLAIN, sArms, nil, "Hands")
  check(av == "NOT_UPGRADE"
    and ar == "about even (physical DPS +0.0% · band ±0.0%) (Weapon Skill not measured for physical DPS)",
    "H. the Sword Skill glove line exact (got " .. fmt(av, ar) .. ")")
  check(type(ad) == "table" and type(ad.physicalAuthority) == "table"
    and ad.physicalAuthority.ignored[1] == "WeaponSkill",
    "H. the glove is answered by physicalAuthority with WeaponSkill ignored (C1-12)")

  -- W1-W5 through compareWeapon: Phase 1A modeled weapons (W1-W4) are judged
  -- by physicalAuthority; W5 (WeaponSkill) refuses and falls back to the ladder.
  -- Re-baselined (SS cast-cadence divisor): the constant cast cadence shrinks the
  -- instant channel, so W1 "Slow vs Old" reads physical DPS +20.8% (was +20.9%)
  -- and the Phase 1B Ret 2H pin below reads +13.5% (was +13.7%); verdicts unchanged.
  local WANT = {
    { label = "W1 2H dps swap (Slow vs Old)",
      hasAuth = true, v = "UPGRADE", r = "physical DPS +20.8%",
      ctrlV = "UPGRADE", ctrlR = "decided by Weapon DPS [Arms]", ctrlArb = nil },
    { label = "W2 2H equal dps Str vs Crit",
      hasAuth = true, v = "UPGRADE", r = "physical DPS +3.4%",
      ctrlV = "UPGRADE", ctrlR = "Leveling physical DPS: an upgrade (+3.7%, driven by attack power).",
      ctrlArb = "physical/UPGRADE" },
    { label = "W3 dagger dps swap",
      hasAuth = true, v = "UPGRADE", r = "physical DPS +2.5%",
      ctrlV = "UPGRADE", ctrlR = "decided by Weapon DPS [Combat]", ctrlArb = nil },
    { label = "W4 bow equal dps Agi vs Crit",
      hasAuth = true, v = "NOT_UPGRADE", r = "about even (physical DPS +0.2% · band ±0.1%)",
      ctrlV = "TRADE_OFF", ctrlR = "Leveling physical DPS: under the band either way — pick the one you like.",
      ctrlArb = "physical/SIDEGRADE" },
    { label = "W5 2H skill vs Str",
      hasAuth = true, v = "NOT_UPGRADE", r = "net loss (physical DPS -4.5%) (Weapon Skill not measured for physical DPS)",
      ctrlV = "NOT_UPGRADE", ctrlR = "decided by Strength [Arms]", ctrlArb = nil },
  }
  for wi, w in ipairs(WEAPON_FIXTURES) do
    local want = WANT[wi]
    for _, ctx in ipairs(CTX) do
      local spec = specFor(w.cls, w.key, ctx, w.lv)
      local function call()
        return V.compareWeapon(w.cand, w.eq, true, spec, true, nil, nil, base49())
      end
      local saved = V.physicalAuthority
      V.physicalAuthority = nil
      local bv, br, bd = call()
      V.physicalAuthority = saved
      local v, r, d = call()
      local ctrlArb = type(bd) == "table" and type(bd.arbitration) == "table"
        and (tostring(bd.arbitration.model) .. "/" .. tostring(bd.arbitration.state)) or nil
      local wantCtrlV, wantCtrlR, wantCtrlArb = want.ctrlV, want.ctrlR, want.ctrlArb
      local wantR = want.r
      if ctx == "leveling" and wi == 2 then
        wantCtrlV, wantCtrlR, wantCtrlArb = "UPGRADE", "decided by Strength & Attack Power & Stamina [Arms]", nil
      elseif ctx == "leveling" and wi == 4 then
        wantCtrlV, wantCtrlR, wantCtrlArb = "UPGRADE", "decided by Agility & Spirit [Beast Mastery]", nil
      elseif ctx == "leveling" and wi == 5 then
        wantCtrlR = "decided by Strength & Attack Power & Stamina [Arms]"
      end
      check(ctrlArb == wantCtrlArb, "H. " .. w.label .. " " .. ctx .. " control arbitration " .. tostring(wantCtrlArb)
        .. " (got " .. tostring(ctrlArb) .. ")")
      local gotArb = type(d) == "table" and type(d.arbitration) == "table"
        and (tostring(d.arbitration.model) .. "/" .. tostring(d.arbitration.state)) or nil
      if want.hasAuth then
        check(type(d) == "table" and type(d.physicalAuthority) == "table" and d.physicalFallback == nil,
          "H. " .. w.label .. " " .. ctx .. ": judged by physicalAuthority")
        check(gotArb == nil, "H. " .. w.label .. " " .. ctx .. ": arbitration seam bypassed (got " .. tostring(gotArb) .. ")")
        check(v == want.v and r == wantR, "H. " .. w.label .. " " .. ctx .. ": " .. want.v .. " — " .. wantR
          .. " (got " .. fmt(v, r) .. ")")
        local ctxLabel = (ctx == "dungeon") and "Dungeon" or ((ctx == "raid") and "Raid" or "Leveling")
        local wantCR = wantCtrlR:gsub("^Leveling", ctxLabel)
        if wi == 5 and ctx == "leveling" then
          wantCR = "decided by Strength & Attack Power & Stamina [Arms]"
        end
        check(bv == wantCtrlV and br == wantCR,
          "H. " .. w.label .. " " .. ctx .. " control intact: " .. wantCtrlV .. " — " .. wantCR
            .. " (got " .. fmt(bv, br) .. ")")
      else
        check(bv == v and br == r, "H. " .. w.label .. " " .. ctx
          .. ": byte-identical to the control (" .. fmt(v, r) .. ")")
        check(type(d) == "table" and d.physicalAuthority == nil and type(d.physicalFallback) == "table"
          and d.physicalFallback.cause == want.fbCause and d.physicalFallback.word == want.fbWord,
          "H. " .. w.label .. " " .. ctx .. ": physicalFallback " .. tostring(want.fbCause) .. "/" .. tostring(want.fbWord))
        check(gotArb == wantCtrlArb, "H. " .. w.label .. " " .. ctx .. ": arbitration seam " .. tostring(wantCtrlArb)
          .. " (got " .. tostring(gotArb) .. ")")
        check(v == want.v and r == wantR, "H. " .. w.label .. " " .. ctx .. ": " .. want.v .. " — " .. wantR
          .. " (got " .. fmt(v, r) .. ")")
      end
    end
  end
  -- Phase 1B: Ret Paladin 2H vs 2H is judged by physicalAuthority; refused / cross-config remain off.
  -- Re-pinned on the 94abbff rebase (ret spell component, b006c09): +13.5% (pre-rebase cadence
  -- build) / +12.6% (main alone) -> +12.4% with both landed.
  do
    local w1 = WEAPON_FIXTURES[1]
    local retSpec = specFor("PALADIN", "ret", "dungeon", 49)
    local vr, rr, dr = V.compareWeapon(w1.cand, w1.eq, true, retSpec, true, nil, nil, base49())
    check(vr == "UPGRADE" and type(dr) == "table" and type(dr.physicalAuthority) == "table"
        and dr.physicalFallback == nil and rr == "physical DPS +12.7%",
      "H. PALADIN ret 2H vs 2H judged by physicalAuthority -> UPGRADE (Phase 1B) (got " .. fmt(vr, rr) .. ")")

    local proc2H = { "Proc 2H", "Two-Hand Sword", "100 - 150 Damage  Speed 3.60", "(34.7 damage per second)",
      "+20 Strength", "Chance on hit: Blasts target for 40 fire damage." }
    local vp, rp, dp = V.compareWeapon(proc2H, w1.eq, true, specFor("WARRIOR", "arms", "dungeon", 49), true, nil, nil, base49())
    check(type(dp) ~= "table" or dp.physicalAuthority == nil,
      "H. WARRIOR arms proc 2H stays off physicalAuthority (got " .. fmt(vp, rp) .. ")")

    local oneH = { "Fast 1H", "One-Hand Sword", "40 - 70 Damage  Speed 2.20", "(25.0 damage per second)", "+10 Strength" }
    local vx, rx, dx = V.compareWeapon(w1.cand, oneH, true, specFor("WARRIOR", "arms", "dungeon", 49), true, nil, nil, base49())
    check(type(dx) ~= "table" or dx.physicalAuthority == nil,
      "H. WARRIOR arms 2H vs 1H cross-config stays off physicalAuthority (got " .. fmt(vx, rx) .. ")")
  end
  -- An off-hand weapon row goes through the weapon path, not evaluate: the
  -- bag walk's own predicates are unchanged and the authority declines it.
  local sRogue = specFor("ROGUE", "combat", "dungeon")
  check(V.offHandHoldsWeapon(sRogue) == true, "H. a rogue's off hand holds a weapon (bag walk routes it to compareWeapon)")
  check(V.offHandHoldsWeapon(specFor("WARRIOR", "fury", "dungeon")) == true,
    "H. a Fury warrior's off hand holds a weapon")
  check(V.offHandHoldsWeapon(specFor("WARRIOR", "arms", "dungeon")) == false,
    "H. an Arms warrior's off hand holds no weapon")
  -- Phase 2: An off-hand weapon pair through compareWeapon (ctx.offHand) is owned by
  -- physicalAuthority for DW-capable melee (Rogue/Fury/Enhancement), while non-DW
  -- melee (Arms/Ret/Feral Cat) remains unchanged and carries no authority record.
  local OFF_A = { "Off Dagger A", "One-Hand Dagger", "30 - 56 Damage  Speed 1.80", "(23.9 damage per second)", "+8 Agility" }
  local OFF_B = { "Off Dagger B", "One-Hand Dagger", "28 - 52 Damage  Speed 1.80", "(22.2 damage per second)", "+10 Agility" }
  local function offCall(specArg)
    return V.compareWeapon(OFF_A, OFF_B, true, specArg, true, nil, { offHand = true }, base49())
  end
  local ov, orr, od = offCall(sRogue)
  check(ov == "UPGRADE" and type(orr) == "string" and orr == "physical DPS +0.6%",
    "H. Rogue DW off-hand weapon pair: judged by physicalAuthority (" .. fmt(ov, orr) .. ")")
  check(type(od) == "table" and type(od.physicalAuthority) == "table",
    "H. Rogue DW off-hand weapon pair: carries physicalAuthority record")

  local sArmsOh = specFor("WARRIOR", "arms", "dungeon")
  local sv2 = V.physicalAuthority
  V.physicalAuthority = nil
  local obv, obr = offCall(sArmsOh)
  V.physicalAuthority = sv2
  local ovNonDw, orrNonDw, odNonDw = offCall(sArmsOh)
  check(obv == ovNonDw and obr == orrNonDw,
    "H. non-DW Arms off-hand weapon pair: byte-identical to control (" .. fmt(ovNonDw, orrNonDw) .. ")")
  check(type(odNonDw) ~= "table" or (odNonDw.physicalAuthority == nil and odNonDw.physicalFallback == nil),
    "H. non-DW Arms off-hand weapon pair: no physical authority record")
  -- rogue weaponFamilies unchanged.
  local fam = V.weaponFamilies({ class = "ROGUE", role = "melee", name = "Assassination", level = 49 })
  check(type(fam) == "table" and fam.dagger == true,
    "H. rogue weaponFamilies: Assassination is dagger-only (unchanged)")
  check(V.weaponFamilies({ class = "ROGUE", role = "melee", name = "Combat", level = 49 }) == nil,
    "H. rogue weaponFamilies: Combat has no family restriction (unchanged)")
  -- compareWeapon and the legacy physical weapon seam are still there.
  local vf = io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r")
  local vsrc = vf and vf:read("*a") or ""
  if vf then vf:close() end
  check(vsrc:find("function Verdict.compareWeapon", 1, true) ~= nil, "H. compareWeapon is still defined")
  check(vsrc:find("arbitrateModel(tierCand, tierEq, spec, totals)", 1, true) ~= nil,
    "H. the legacy physical weapon seam is still wired")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- I. FALLBACK + A3 (S3P-AC10)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sDun = specFor("WARRIOR", "arms", "dungeon")
  local t, c, d, fb = decide({ WandDps = 5 }, {}, sDun)
  check(t == nil and c == nil and d == nil and type(fb) == "table" and fb.cause == "moves_unpriced"
    and fb.word == "WandDps" and fb.suffix == true and fb.axis == "physicalDps"
    and fb.context == "dungeon" and type(fb.ignored) == "table",
    "I. moves_unpriced record shape")
  local _, _, _, fbu = decide({ Xyz = 5 }, {}, sDun)
  check(type(fbu) == "table" and fbu.cause == "moves_unpriced" and fbu.word == "Xyz" and fbu.suffix == true,
    "I. an unknown word is moves_unpriced naming Xyz (got " .. tostring(fbu and fbu.word) .. ")")

  local _, _, _, fbn = decide({}, {}, sDun)
  check(type(fbn) == "table" and fbn.cause == "moves_nothing" and fbn.word == nil and fbn.suffix == false,
    "I. moves_nothing: no word, suffix false (got " .. tostring(fbn and fbn.cause) .. ")")
  local _, _, _, fbnt = PA.decide({ Strength = 10 }, {}, sDun, nil, "Shoulder")
  check(type(fbnt) == "table" and fbnt.cause == "no_totals" and fbnt.word == nil and fbnt.suffix == false
    and fbnt.axis == "physicalDps",
    "I. no_totals (got " .. tostring(fbnt and fbnt.cause) .. ")")
  local _, _, _, fbs = PA.decide({ Strength = 10 }, {}, sDun, { secret = true }, "Shoulder")
  check(type(fbs) == "table" and fbs.cause == "secret_totals" and fbs.word == nil and fbs.suffix == false,
    "I. secret_totals (got " .. tostring(fbs and fbs.cause) .. ")")
  local _, _, _, fbi = PA.decide({ Strength = 10 }, {}, sDun, { level = 49 }, "Shoulder")
  check(type(fbi) == "table" and fbi.cause == "incomplete_totals" and fbi.word == nil and fbi.suffix == false,
    "I. incomplete_totals (got " .. tostring(fbi and fbi.cause) .. ")")

  -- raise / no_output / no_model / not_physical_spec, through a stubbed model.
  local origJudge = P.judge
  P.judge = function() error("boom") end
  local _, _, _, fbr = decide({ Strength = 10 }, {}, sDun)
  check(type(fbr) == "table" and fbr.cause == "raise" and fbr.suffix == false and fbr.word == nil
    and fbr.axis == "physicalDps",
    "I. raise (got " .. tostring(fbr and fbr.cause) .. ")")
  P.judge = function() return { model = "physical", state = "SIDEGRADE", reason = "x" } end
  local _, _, _, fbo = decide({ Strength = 10 }, {}, sDun)
  check(type(fbo) == "table" and fbo.cause == "no_output" and fbo.suffix == false,
    "I. no_output (got " .. tostring(fbo and fbo.cause) .. ")")
  P.judge = origJudge
  -- no_model: `owns` asks P.applies (no judge needed), decide wants a judge;
  -- stub applies true and drop judge.
  local savedApplies, savedJudge = P.applies, P.judge
  P.applies = function() return true end
  P.judge = nil
  local _, _, _, fbm = PA.decide({ Strength = 10 }, {}, sDun, base49(), "Shoulder")
  P.applies, P.judge = savedApplies, savedJudge
  check(type(fbm) == "table" and fbm.cause == "no_model" and fbm.axis == nil and fbm.suffix == false,
    "I. no_model: axis nil, suffix false (got " .. tostring(fbm and fbm.cause) .. "/"
      .. tostring(fbm and fbm.axis) .. ")")
  -- not_physical_spec: owns passes (stubbed applies) and profileFor is nil.
  local savedPF = P.profileFor
  P.applies = function() return true end
  P.profileFor = function() return nil, nil end
  local _, _, _, fbp = PA.decide({ Strength = 10 }, {}, sDun, base49(), "Shoulder")
  P.profileFor = savedPF
  P.applies = savedApplies
  check(type(fbp) == "table" and fbp.cause == "not_physical_spec" and fbp.axis == nil and fbp.suffix == false,
    "I. not_physical_spec (got " .. tostring(fbp and fbp.cause) .. ")")
  check(PA.decide({ Strength = 10 }, {}, sDun, base49(), "Shoulder") ~= nil,
    "I. the model is restored after the stubbed legs")

  -- The A3 sentence bytes, through evaluate: a refused word appends the
  -- sentence to the ladder's own reason; a structural refusal appends nothing;
  -- no tail on a fallback. The pair is an Arms trade-off (Strength 20 vs Crit
  -- 1%) carrying a refused WeaponSkill line.
  local WSF = { "A", "Plate", "400 Armor", "+20 Strength", "+5 Sword Skill" }
  local CRIT_L = { "B", "Plate", "400 Armor",
    "Equip: Improves your chance to get a critical strike by 1%." }
  local av, ar, ad = evaluate(WSF, CRIT_L, sDun)
  check(av == "UPGRADE", "I. the Strength+SwordSkill vs Crit pair is now answered (C1-12) (got "
    .. fmt(av, ar) .. ")")
  check(ar == "physical DPS +3.7% (Weapon Skill not measured for physical DPS)",
    "I. C1-12 Weapon Skill named unmeasured on Strength+SwordSkill vs Crit (got " .. tostring(ar) .. ")")
  check(type(ad) == "table" and type(ad.physicalAuthority) == "table"
    and ad.physicalAuthority.ignored[1] == "WeaponSkill" and ad.physicalFallback == nil,
    "I. evaluate records d.physicalAuthority with WeaponSkill ignored (C1-12)")

  local pv, pr, pd = evaluate({ "A", "Plate", "400 Armor" }, { "B", "Plate", "400 Armor" }, sDun)
  check(pv == "NOT_UPGRADE", "I. a structural fallback still takes the ladder's answer (got " .. fmt(pv, pr) .. ")")
  check(type(pd) == "table" and type(pd.physicalFallback) == "table"
    and pd.physicalFallback.cause == "moves_nothing" and pd.physicalFallback.suffix == false
    and pd.physicalAuthority == nil,
    "I. plain vs plain: d.physicalFallback cause moves_nothing, no suffix, no d.physicalAuthority (got "
      .. tostring(type(pd) == "table" and pd.physicalFallback and pd.physicalFallback.cause) .. ")")
  check(tostring(pr):find("judged by priority", 1, true) == nil,
    "I. a structural fallback appends no A3 sentence (got " .. tostring(pr) .. ")")

  -- ChestAdvisor.FALLBACK_TAILS gained the physical tail: the rendered line
  -- splits the A3 sentence off once (one sentence on the line).
  local F = "Upgrade — decided by Agility [Arms] — judged by priority — weapon skill not measured for physical DPS"
  local sent, base = CA._fallbackSentence(F)
  check(sent == " — judged by priority — weapon skill not measured for physical DPS",
    "I. _fallbackSentence splits the physical A3 sentence off (got " .. tostring(sent) .. ")")
  check(base == "Upgrade — decided by Agility [Arms]",
    "I. _fallbackSentence leaves the ladder reason whole (got " .. tostring(base) .. ")")
  local caf = io.open(TOUCH .. "ChestAdvisor/ChestAdvisor.lua", "r")
  local casrc = caf and caf:read("*a") or ""
  if caf then caf:close() end
  check(casrc:find("\" not measured for physical DPS\",", 1, true) ~= nil,
    "I. ChestAdvisor.FALLBACK_TAILS carries ' not measured for physical DPS'")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- J. DATA HONESTY (S3P-AC13)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sDun = specFor("WARRIOR", "arms", "dungeon")
  check(type(P.STAMP) == "table", "J. P.STAMP is a table")
  check(P.STAMP.state == "formula-derived from a declared sheet",
    "J. P.STAMP.state (got " .. tostring(P.STAMP.state) .. ")")
  check(P.STAMP.verified == false, "J. P.STAMP.verified == false")
  check(P.STAMP.unverified == true, "J. P.STAMP.unverified == true")
  check(type(P.STAMP.states) == "table" and #P.STAMP.states == 3
    and P.STAMP.states[1] == "measured on live characters"
    and P.STAMP.states[2] == "formula-derived from a declared sheet"
    and P.STAMP.states[3] == "unverified",
    "J. P.STAMP carries A5's three-state vocabulary")
  check(type(P.STAMP.measuredCells) == "table" and #P.STAMP.measuredCells == 0,
    "J. P.STAMP.measuredCells is empty — nothing is measured on live characters")
  check(type(P.STAMP.declaredCells) == "table" and #P.STAMP.declaredCells >= 4,
    "J. P.STAMP.declaredCells names the declared sheet")

  local _, _, det = decide({ Strength = 20 }, {}, sDun, base49(), "Chest")
  check(type(det) == "table" and det.physicalAuthority ~= nil
    and rawequal(det.physicalAuthority.stamp, P.STAMP),
    "J. d.physicalAuthority.stamp is P.STAMP")

  -- withPhysicalTotals: totals.physical present -> zero reads; else cache, else
  -- ONE ReadTotals per epoch (the snapshot serves the rest of the epoch).
  local origRT = P.ReadTotals
  local reads = 0
  P.ReadTotals = function(...) reads = reads + 1; return origRT(...) end
  local withPhys = base49()
  reads = 0
  local t1, c1 = PA.decide({ Strength = 20 }, {}, sDun, withPhys, "Chest")
  local t2, c2 = PA.decide({ Crit = 14 }, {}, sDun, withPhys, "Chest")
  check(reads == 0, "J. totals.physical present: zero P.ReadTotals calls (got " .. reads .. ")")
  check(t1 == "UPGRADE" and c1 == "physical DPS +4.8%", "J. totals.physical answers (got " .. fmt(t1, c1) .. ")")
  check(t2 == "UPGRADE" and c2 == "physical DPS +1.1%", "J. totals.physical answers the next pair")

  -- Cache reuse: a pre-set _cachedPhysical is used with zero reads.
  local savedCache = P._cachedPhysical
  P._cachedPhysical = { attackPower = 380, weaponDps = 32.0, crit = 10.0, hit = 2.0,
    expertise = 0.0, haste = 0.0, level = 49 }
  local live = { level = 49, stats = { Strength = 130 } }
  reads = 0
  local r1, rc1 = PA.decide({ Strength = 20 }, {}, sDun, live, "Chest")
  check(reads == 0, "J. a cached snapshot: zero P.ReadTotals calls (got " .. reads .. ")")
  check(r1 == "UPGRADE" and rc1 == "physical DPS +4.8%", "J. the cached snapshot answers (got " .. fmt(r1, rc1) .. ")")

  -- No cache and no totals.physical: ONE ReadTotals for the first pair; the
  -- snapshot serves the rest of the epoch (4 more pairs -> still 1 read).
  P._cachedPhysical = nil
  local apCalls = 0
  local savedAP = rawget(_G, "UnitAttackPower")
  _G.UnitAttackPower = function() apCalls = apCalls + 1; return 380, 0, 0 end
  local savedCrit = rawget(_G, "GetCritChance")
  _G.GetCritChance = function() return 10.0 end
  local savedDmg = rawget(_G, "UnitDamage")
  -- UnitDamage includes AP/14 (380/14 = 27.14); avg 156 / 3.0 = 52.0 -> base ~24.86 dps.
  _G.UnitDamage = function() return 141, 171 end
  local savedSpd = rawget(_G, "UnitAttackSpeed")
  _G.UnitAttackSpeed = function() return 3.0 end
  local savedLvl = rawget(_G, "UnitLevel")
  _G.UnitLevel = function() return 49 end
  local savedHit = V.playerHitPercent
  V.playerHitPercent = function() return 2.0 end
  local savedExp = V.playerExpertisePercent
  V.playerExpertisePercent = function() return 0.0 end
  reads = 0
  local okAll = 0
  local pairs5 = {
    { Strength = 20 }, { Crit = 14 }, { Haste = 10 }, { Strength = 12 }, { Agility = 10 },
  }
  for _, cand in ipairs(pairs5) do
    local tt = PA.decide(cand, {}, sDun, live, "Chest")
    if tt ~= nil then okAll = okAll + 1 end
  end
  check(reads == 1, "J. live-style totals: ONE P.ReadTotals per epoch for 5 pairs (got " .. reads .. ")")
  check(okAll == 5, "J. all 5 pairs answered off the one snapshot (got " .. okAll .. ")")
  check(apCalls >= 1, "J. the client attack-power read ran (got " .. apCalls .. ")")

  -- Nil totals pass through untouched -> the model's own no_totals (no read).
  reads = 0
  local _, _, _, fbn = PA.decide({ Strength = 10 }, {}, sDun, nil, "Chest")
  check(type(fbn) == "table" and fbn.cause == "no_totals" and reads == 0,
    "J. nil totals -> no_totals with no read (got " .. tostring(fbn and fbn.cause) .. " reads " .. reads .. ")")

  -- Combat: no client read, cached or not. Uncached -> incomplete_totals ->
  -- ladder; cached -> answers from the snapshot.
  IN_COMBAT = true
  P._cachedPhysical = nil
  reads = 0
  apCalls = 0
  local ct1, cc1, _, cfb1 = PA.decide({ Strength = 10 }, {}, sDun, live, "Chest")
  check(ct1 == nil and type(cfb1) == "table" and cfb1.cause == "incomplete_totals"
    and cfb1.suffix == false and apCalls == 0,
    "J. combat with no snapshot: incomplete_totals, no client read, no sentence (got "
      .. tostring(cfb1 and cfb1.cause) .. " ap=" .. apCalls .. ")")
  P._cachedPhysical = { attackPower = 380, weaponDps = 32.0, crit = 10.0, hit = 2.0,
    expertise = 0.0, haste = 0.0, level = 49 }
  apCalls = 0
  local ct2, cc2 = PA.decide({ Strength = 10 }, {}, sDun, live, "Chest")
  check(ct2 == "UPGRADE" and cc2 == "physical DPS +2.4%" and apCalls == 0,
    "J. combat with a cached snapshot: answers with zero client reads (got " .. fmt(ct2, cc2)
      .. " ap=" .. apCalls .. ")")
  IN_COMBAT = false
  P._cachedPhysical = nil
  P.ReadTotals = origRT
  P._cachedPhysical = savedCache
  _G.UnitAttackPower, _G.GetCritChance, _G.UnitDamage = savedAP, savedCrit, savedDmg
  _G.UnitAttackSpeed, _G.UnitLevel = savedSpd, savedLvl
  V.playerHitPercent, V.playerExpertisePercent = savedHit, savedExp

  -- The model's own refusals reach the ladder with no sentence, no authority.
  local SP10_L = { "Test Shoulder SP10", "Plate", "400 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 10." }
  local function refusal(label, tot)
    local bv, br = control(SP10_L, PLATE_PLAIN, sDun, nil, "Shoulder", tot)
    local av, ar, ad = evaluate(SP10_L, PLATE_PLAIN, sDun, nil, "Shoulder", tot)
    check(av == bv and ar == br, "J. " .. label .. ": the ladder answers unchanged (" .. fmt(av, ar) .. ")")
    check(type(ad) == "table" and ad.physicalAuthority == nil and type(ad.physicalFallback) == "table",
      "J. " .. label .. ": d.physicalFallback recorded, d.physicalAuthority absent")
    return ad and ad.physicalFallback
  end
  local f1 = refusal("secret_totals", { secret = true })
  check(type(f1) == "table" and f1.cause == "secret_totals" and f1.suffix == false,
    "J. secret totals -> fallback secret_totals (got " .. tostring(f1 and f1.cause) .. ")")
  local f2 = refusal("incomplete_totals", { level = 49 })
  check(type(f2) == "table" and f2.cause == "incomplete_totals" and f2.suffix == false,
    "J. incomplete totals -> fallback incomplete_totals (got " .. tostring(f2 and f2.cause) .. ")")
  -- physical without weaponDps / weaponDps = 0 -> incomplete_totals.
  local _, _, _, f3 = PA.decide({ Strength = 10 }, {}, sDun,
    { level = 49, physical = { attackPower = 380, crit = 10, level = 49 } }, "Chest")
  check(type(f3) == "table" and f3.cause == "incomplete_totals",
    "J. physical without weaponDps -> incomplete_totals (got " .. tostring(f3 and f3.cause) .. ")")
  local _, _, _, f4 = PA.decide({ Strength = 10 }, {}, sDun,
    { level = 49, physical = { attackPower = 380, weaponDps = 0, crit = 10, level = 49 } }, "Chest")
  check(type(f4) == "table" and f4.cause == "incomplete_totals",
    "J. physical with weaponDps = 0 -> incomplete_totals (got " .. tostring(f4 and f4.cause) .. ")")

  -- spec.playerHitPercent = 8 (raid): Hit 1% is capped -> about even +0.0%.
  local tHit, cHit, dHit = PA.decide({ Hit = 10 }, {}, specFor("WARRIOR", "arms", "raid", 49,
    { playerHitPercent = 8 }), base49(), "Chest")
  check(tHit == "NOT_UPGRADE" and cHit == "about even (physical DPS +0.0% · band ±0.0%)",
    "J. spec.playerHitPercent = 8 caps Hit 1% (got " .. fmt(tHit, cHit) .. ")")
  check(type(dHit) == "table" and dHit.physicalAuthority and near(dHit.physicalAuthority.margin, 0, 1e-9),
    "J. the capped Hit pair's margin is 0")
  -- spec.context nil or unknown -> leveling.
  local _, cNil, dNil = PA.decide({ Strength = 10 }, {}, specFor("WARRIOR", "arms", false, 49), base49(), "Chest")
  check(type(dNil) == "table" and dNil.physicalAuthority and dNil.physicalAuthority.context == "leveling",
    "J. nil context defaults to leveling (got " .. tostring(dNil and dNil.physicalAuthority and dNil.physicalAuthority.context) .. ")")
  local _, cUnk, dUnk = PA.decide({ Strength = 10 }, {}, specFor("WARRIOR", "arms", "pvp", 49), base49(), "Chest")
  check(type(dUnk) == "table" and dUnk.physicalAuthority and dUnk.physicalAuthority.context == "leveling",
    "J. unknown context defaults to leveling (got " .. tostring(dUnk and dUnk.physicalAuthority and dUnk.physicalAuthority.context) .. ")")
  check(cNil == "physical DPS +2.4%" and cUnk == "physical DPS +2.4%",
    "J. both context defaults answer +2.4%")
  -- The detail's confidence is "low" below 60 (the declared L49 anchors).
  check(type(dNil) == "table" and dNil.physicalAuthority.confidence == "low",
    "J. confidence is low at L49 (got " .. tostring(dNil and dNil.physicalAuthority and dNil.physicalAuthority.confidence) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- K. THE HOOK AND THE LEGACY SEAMS (S3P-AC11)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sDun = specFor("WARRIOR", "arms", "dungeon")
  -- An owned pair that at the control goes TRADE_OFF (so the legacy gate-9
  -- arbitrateModel seam would run) and under the authority refuses the weapon
  -- word: Strength 20 + Sword Skill vs Crit 1%.
  local WSF_INT = { "A", "Plate", "400 Armor", "+20 Strength", "+5 Sword Skill" }
  local SPI5 = { "B", "Plate", "400 Armor",
    "Equip: Improves your chance to get a critical strike by 1%." }
  local GLOVE_SWORD = { "Glove of the Sword", "Soulbound", "Hands", "Plate", "300 Armor", "+5 Sword Skill" }
  local GLOVE_PLAIN = { "Plain Glove", "Soulbound", "Hands", "Plate", "300 Armor" }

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

  -- Owned spec: WeaponSkill is now unmeasured (C1-12), so physicalAuthority answers directly.
  local aA, aM, aV, av, ar, ad = countSeamCalls(WSF_INT, SPI5, sDun, "Shoulder", base49())
  check(aA == 0 and aM == 0 and aV == 0,
    "K. owned spec: no legacy seam runs (got " .. aA .. "/" .. aM .. "/" .. aV .. ")")
  check(av == "UPGRADE"
    and ar == "physical DPS +3.7% (Weapon Skill not measured for physical DPS)"
    and type(ad) == "table" and type(ad.physicalAuthority) == "table",
    "K. owned spec: answered with Weapon Skill named unmeasured (C1-12) (got " .. fmt(av, ar) .. ")")
  -- An owned UPGRADE answer also keeps all three seams silent (the veto seam
  -- would otherwise run for every UPGRADE).
  local uA, uM, uV, uv, ur = countSeamCalls({ "S", "Plate", "400 Armor", "+10 Strength" },
    { "P", "Plate", "400 Armor" }, sDun, "Chest", base49())
  check(uA == 0 and uM == 0 and uV == 0, "K. owned UPGRADE: no legacy seam runs (got " .. uA .. "/" .. uM .. "/" .. uV .. ")")
  check(uv == "UPGRADE" and ur == "physical DPS +2.4%", "K. owned UPGRADE line (got " .. fmt(uv, ur) .. ")")

  -- Control (authority nil): the legacy seams DO run — this is what the guards
  -- stop.
  local saved = V.physicalAuthority
  V.physicalAuthority = nil
  local cA, cM, cV, cv, cr = countSeamCalls(WSF_INT, SPI5, sDun, "Shoulder", base49())
  local u2A, u2M, u2V = countSeamCalls({ "S", "Plate", "400 Armor", "+10 Strength" },
    { "P", "Plate", "400 Armor" }, sDun, "Chest", base49())
  V.physicalAuthority = saved
  check(cA + cM + cV >= 1, "K. control (authority nil): a legacy seam runs on the TRADE_OFF pair (got "
    .. cA .. "/" .. cM .. "/" .. cV .. ")")
  check(cv == "TRADE_OFF" and tostring(cr):find("not measured for physical DPS", 1, true) == nil,
    "K. control: no A3 sentence (got " .. fmt(cv, cr) .. ")")
  check(u2V >= 1, "K. control (authority nil): modelVetoUpgrade runs on an UPGRADE (got " .. u2V .. ")")

  -- Card t_48df0c04: WARRIOR prot is not a PHYSICAL profile, and the Tank
  -- authority now owns it — so the physical authority leaves it alone, the
  -- Tank authority owns the pair end to end, and the legacy physical seams
  -- stay silent. Every shipped spec is owned by one authority now, so the
  -- legacy arbitrateModel seam is reachable only with the owning authority
  -- switched off: the control leg (Verdict.tankAuthority = nil) proves the
  -- seam is still live on the WARRIOR prot pair.
  local protSpec = otherSpec("WARRIOR", "prot", "dungeon", { clientRole = "TANK" })
  check(PA.owns(protSpec, "Shoulder") == false, "K. WARRIOR prot is not a physical profile")
  local PROT_HIT = { "A", "Plate", "400 Armor", "+10 Hit Rating" }
  local PROT_CRIT = { "B", "Plate", "400 Armor",
    "Equip: Improves your chance to get a critical strike by 1%." }
  local eA, eM, eV, ev, er = countSeamCalls(PROT_HIT, PROT_CRIT, protSpec, "Chest", base49())
  check(eM == 0 and eV == 0,
    "K. WARRIOR prot (Tank-owned): the physical legacy seams stay silent (got "
      .. eM .. "/" .. eV .. ")")
  local savedPy, savedTk = V.physicalAuthority, V.tankAuthority
  V.tankAuthority = nil
  local ecA, ecM, ecV, ecv, ecr = countSeamCalls(PROT_HIT, PROT_CRIT, protSpec, "Chest", base49())
  V.physicalAuthority, V.tankAuthority = savedPy, savedTk
  check(ecM >= 1, "K. WARRIOR prot, owning authority off (control): the legacy arbitrateModel seam is still live (got "
    .. ecM .. ")")
  check(ecv == "TRADE_OFF", "K. WARRIOR prot, owning authority off: the ladder pair is a TRADE_OFF ("
    .. fmt(ecv, ecr) .. ")")

  -- allow() still runs on the authority's answer: wrapping lowerArmorReason
  -- proves the hook passes the answer through the house material rule.
  local lowerCalls = 0
  local origLower = V.lowerArmorReason
  V.lowerArmorReason = function(...) lowerCalls = lowerCalls + 1; return origLower(...) end
  local hv, hr, hd = evaluate({ "S", "Plate", "400 Armor", "+10 Strength" },
    { "P", "Plate", "400 Armor" }, sDun, nil, "Chest", base49())
  V.lowerArmorReason = origLower
  check(hv == "UPGRADE", "K. allow() leg: the authority answered UPGRADE (got " .. fmt(hv, hr) .. ")")
  check(lowerCalls >= 1, "K. allow() still runs on the authority's answer (lowerArmorReason calls="
    .. lowerCalls .. ")")
  check(hr == "physical DPS +2.4%", "K. an UPGRADE is not softened: the authority clause is returned (got "
    .. tostring(hr) .. ")")
  check(type(hd) == "table" and type(hd.physicalAuthority) == "table",
    "K. the authority detail rides the allow()/withIgnored() path")

  -- withIgnored() still attaches: an unmapped api key is disclosed on the
  -- authority's answer (suffix + d.unverifiedIgnored), AFTER the ignored tail.
  local function wrap(raw)
    local words, _, unmapped = V.apiStats(raw)
    return { words = words, unmapped = unmapped }
  end
  local api = { candidate = wrap({ ITEM_MOD_STAMINA_SHORT = 10, RESISTANCE2_NAME = 15 }),
    worn = wrap({ ITEM_MOD_STAMINA_SHORT = 5 }) }
  local wi, wiR, wiD = V.evaluate({ "T", "Plate", "400 Armor", "+10 Stamina", "+5 Spirit" },
    { "E", "Plate", "400 Armor", "+5 Stamina" }, sDun, api, "Shoulder", base49())
  check(wi == "NOT_UPGRADE" and type(wiR) == "string"
      and wiR:find("not measured for physical DPS)", 1, true) ~= nil
      and wiR:find("(ignored: Fire Resistance, not verified)", 1, true) ~= nil,
    "K. withIgnored: the ignored-key suffix attaches after the tail (" .. fmt(wi, wiR) .. ")")
  check(type(wiR) == "string"
      and wiR:find("not measured for physical DPS)", 1, true) < wiR:find("(ignored: Fire Resistance", 1, true),
    "K. withIgnored: the tail comes before the ignored suffix")
  check(type(wiD) == "table" and type(wiD.unverifiedIgnored) == "table"
      and wiD.unverifiedIgnored[1] == "Fire Resistance"
      and type(wiD.physicalAuthority) == "table",
    "K. withIgnored: d.unverifiedIgnored carries the label and the authority detail rides along")

  -- Gate 5 still stops unknown tooltip words first.
  local UNK = { "Mystery Shoulder", "Plate", "400 Armor", "+7 Bananas" }
  local uv2, ur2, ud2 = evaluate(UNK, PLATE_PLAIN, sDun)
  check(uv2 == "UNKNOWN", "K. gate 5 still stops an unknown tooltip word before the authority (got "
    .. fmt(uv2, ur2) .. ")")
  check(type(ud2) ~= "table" or (ud2.physicalAuthority == nil and ud2.physicalFallback == nil),
    "K. the UNKNOWN answer carries no physical authority record")

  -- The hook sits after the Healer hook, before the weighted cascade; the
  -- three legacy physical seams carry the physicalAuthorityOwns guard.
  local vf = io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r")
  local vsrc = vf and vf:read("*a") or ""
  if vf then vf:close() end
  local iTank = vsrc:find("local TA = Verdict.tankAuthority", 1, true)
  local iHealer = vsrc:find("local HA = Verdict.healerAuthority", 1, true)
  local iPhysical = vsrc:find("local PY = Verdict.physicalAuthority", 1, true)
  local iWeighted = vsrc:find("local v, r, d = Verdict.weightedVerdict(", 1, true)
  check(iTank ~= nil and iHealer ~= nil and iPhysical ~= nil and iWeighted ~= nil
    and iTank < iHealer and iHealer < iPhysical and iPhysical < iWeighted,
    "K. the physical hook sits after the healer hook and before the weighted cascade")
  local _, nGuards = vsrc:gsub("and not physicalAuthorityOwns", "")
  check(nGuards == 3, "K. exactly the three legacy physical seams are guarded (got " .. nGuards .. ")")
  local _, nFull = vsrc:gsub("and not healerAuthorityOwns and not casterAuthorityOwns and not physicalAuthorityOwns then", "")
  check(nFull == 2, "K. the arbitrate and arbitrateModel seams carry the full four-authority conjunction (got " .. nFull .. ")")
  check(vsrc:find("and not healerAuthorityOwns and not casterAuthorityOwns and not physicalAuthorityOwns then", 1, true) ~= nil,
    "K. the arbitrate / arbitrateModel seams carry the belt-and-braces physical guard after the caster guard")
  check(vsrc:find("d.physicalFallback = physicalFallback", 1, true) ~= nil,
    "K. the physical fallback exit records d.physicalFallback")
  check(vsrc:find("not measured for physical DPS", 1, true) ~= nil,
    "K. the physical A3 sentence literal is in Verdict.lua")
  -- The physical weapon path is untouched: the seam inside compareWeapon has
  -- no physicalAuthorityOwns guard.
  local iWeaponSeam = vsrc:find("arbitrateModel(tierCand, tierEq, spec, totals)", 1, true)
  check(iWeaponSeam ~= nil, "K. the weapon-path seam is still the legacy 4-arg call")
  local weaponSlice = vsrc:sub(iWeaponSeam - 200, iWeaponSeam + 40)
  check(not weaponSlice:find("physicalAuthorityOwns", 1, true),
    "K. the weapon-path seam carries NO physical authority guard (weapons stay on the weapon path)")
  -- GLOVE_SWORD leg (C1-12: now answered with WeaponSkill unmeasured-named).
  local _, _, gd = evaluate(GLOVE_SWORD, GLOVE_PLAIN, sDun, nil, "Hands", base49())
  check(type(gd) == "table" and type(gd.physicalAuthority) == "table"
      and gd.physicalAuthority.ignored[1] == "WeaponSkill" and gd.physicalFallback == nil,
    "K. the Sword Skill glove is answered with WeaponSkill named unmeasured (C1-12)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- L. THE PANEL LINE (S3P-AC12)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local CLASSINFO = {
    WARRIOR = { "Warrior", "WARRIOR", 1 },
    PALADIN = { "Paladin", "PALADIN", 2 },
    SHAMAN = { "Shaman", "SHAMAN", 7 },
    DRUID = { "Druid", "DRUID", 11 },
    ROGUE = { "Rogue", "ROGUE", 4 },
    HUNTER = { "Hunter", "HUNTER", 3 },
    MAGE = { "Mage", "MAGE", 8 },
    WARLOCK = { "Warlock", "WARLOCK", 9 },
    PRIEST = { "Priest", "PRIEST", 5 },
  }
  local function line(gear, ctx, role, class)
    if class then
      local ci = CLASSINFO[class]
      PCLASS, PCTOKEN, PCLSID = ci[1], ci[2], ci[3]
    else
      PCLASS, PCTOKEN, PCLSID = "Warrior", "WARRIOR", 1
    end
    if type(CA._clearClassCache) == "function" then CA._clearClassCache() end
    ChestAdvisorDB = freshDB()
    ChestAdvisorDB.gearFor = gear
    ChestAdvisorDB.context = ctx or "dungeon"
    ChestAdvisorDB.role = role or {}
    return CA.weightsLine()
  end
  for _, p in ipairs(PROFILES) do
    for _, ctx in ipairs(CTX) do
      local got = line(p[2], ctx, {}, p[1])
      check(got == "Weights: level 45-49 · " .. ctx,
        "L. " .. p[1] .. " " .. p[2] .. ", " .. ctx .. ": no posture clause (got " .. tostring(got) .. ")")
    end
  end
  check(line("prot", "dungeon", {}, "PALADIN") == "Weights: level 45-49 · dungeon · posture Balanced",
    "L. prot unchanged (got " .. tostring(line("prot", "dungeon", {}, "PALADIN")) .. ")")
  check(line("holy", "dungeon", {}, "PALADIN") == "Weights: level 45-49 · dungeon",
    "L. holy healer form unchanged (got " .. tostring(line("holy", "dungeon", {}, "PALADIN")) .. ")")
  check(line("elemental", "dungeon", {}, "SHAMAN") == "Weights: priority ladder · dungeon",
    "L. non-owned (SHAMAN elemental): the ladder (got "
      .. tostring(line("elemental", "dungeon", {}, "SHAMAN")) .. ")")
  check(line("prot", "dungeon", {}, "WARRIOR") == "Weights: level 45-49 · dungeon · posture Balanced",
    "L. WARRIOR prot: the Tank authority owns it now (t_48df0c04) — bracket line + posture (got "
      .. tostring(line("prot", "dungeon", {}, "WARRIOR")) .. ")")
  check(line("arms", "dungeon", {}, "WARRIOR") == "Weights: level 45-49 · dungeon",
    "L. WARRIOR arms: the Physical authority's bracket line, no posture (got "
      .. tostring(line("arms", "dungeon", {}, "WARRIOR")) .. ")")
  check(line("fire", "dungeon", {}, "MAGE") == "Weights: priority ladder · dungeon",
    "L. non-owned (MAGE fire): the ladder (got " .. tostring(line("fire", "dungeon", {}, "MAGE")) .. ")")
  check(line("auto", "dungeon", {}, "WARRIOR") == "Weights: priority ladder · dungeon",
    "L. non-owned (WARRIOR auto, no talents): the ladder (got "
      .. tostring(line("auto", "dungeon", {}, "WARRIOR")) .. ")")
  local saved = V.physicalAuthority
  V.physicalAuthority = nil
  local ctrlLine = line("arms", "dungeon", {}, "WARRIOR")
  V.physicalAuthority = saved
  check(ctrlLine == "Weights: priority ladder · dungeon",
    "L. control (authority nil): the ladder line (got " .. tostring(ctrlLine) .. ")")
  check(line("arms", "dungeon", {}, "WARRIOR") == "Weights: level 45-49 · dungeon",
    "L. the authority is restored")

  -- weightsFor is pure: no totals, no judge, no client read.
  local wf = PA.weightsFor(specFor("WARRIOR", "arms", "dungeon"))
  check(type(wf) == "table" and wf.mode == "bracket" and wf.bracket == "45-49" and wf.level == 49
    and wf.weightsKey == "arms" and wf.posture == false,
    "L. PhysicalAuthority.weightsFor answers the bracket form with posture = false")
  for _, p in ipairs(PROFILES) do
    local w = PA.weightsFor(specFor(p[1], p[2], "dungeon"))
    check(type(w) == "table" and w.weightsKey == p[2] and w.posture == false,
      "L. weightsFor " .. p[2] .. " carries its own weightsKey")
  end
  local reads, judges = 0, 0
  local origRT, origJ = P.ReadTotals, P.judge
  P.ReadTotals = function(...) reads = reads + 1; return origRT(...) end
  P.judge = function(...) judges = judges + 1; return origJ(...) end
  PA.weightsFor(specFor("PALADIN", "ret", "dungeon"))
  P.ReadTotals, P.judge = origRT, origJ
  check(reads == 0 and judges == 0, "L. weightsFor is pure (reads=" .. reads .. " judges=" .. judges .. ")")
  check(PA.weightsFor(otherSpec("PALADIN", "prot", "dungeon", { clientRole = "TANK" })) == nil,
    "L. weightsFor is nil for a prot spec")
  check(PA.weightsFor(otherSpec("PALADIN", "holy", "dungeon", { clientRole = "HEALER" })) == nil,
    "L. weightsFor is nil for a holy spec")
  check(PA.weightsFor(otherSpec("SHAMAN", "elemental", "dungeon", { role = "spell" })) == nil,
    "L. weightsFor is nil for a shaman elemental spec")
  check(PA.weightsFor(otherSpec("WARRIOR", false, "dungeon")) == nil,
    "L. weightsFor is nil for an unresolved physical spec")

  -- No tooltip gains the line.
  local rowPlain = { verdict = "NOT_UPGRADE",
    reason = "about even (physical DPS +0.0% · band ±0.0%) (Stamina not measured for physical DPS)" }
  local lines = CA.tooltipLines(rowPlain) or {}
  local joined = {}
  for _, l in ipairs(lines) do joined[#joined + 1] = plain(l.text) end
  local text = table.concat(joined, "\n")
  check(text ~= "", "L. the tooltip renders the physical row")
  check(text:find("Weights:", 1, true) == nil, "L. no tooltip line carries Weights:")
  check(text:find("45-49", 1, true) == nil, "L. no tooltip line carries the bracket key")
  check(text:find("about even (physical DPS +0.0% · band ±0.0%)", 1, true) ~= nil,
    "L. the tooltip carries the stored reason as-is (got " .. text:sub(1, 160) .. ")")
  PCLASS, PCTOKEN, PCLSID = "Warrior", "WARRIOR", 1
end

-- ═══════════════════════════════════════════════════════════════════════════
-- M. CLAUSE SHAPES — the 26 literal lines of §7 (S3P-AC5, F8-amended)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local function lineOf(tok, clause)
    if tok == "UPGRADE" then return "Upgrade — " .. clause end
    return "Not an upgrade — " .. clause
  end
  local function exact(label, cand, eq, spec, tok, wantLine, tot, slot)
    local t, c = decide(cand, eq, spec, tot, slot)
    check(t == tok, "M. " .. label .. ": token " .. tok .. " (got " .. tostring(t) .. ")")
    check(t == "UPGRADE" or t == "NOT_UPGRADE", "M. " .. label
      .. ": one of the two spec words only (got " .. tostring(t) .. ")")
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
  local TAIL5 = "(Intellect, Stamina, Armor, Healing, Spell Damage not measured for physical DPS)"
  local sArmsL48 = specFor("WARRIOR", "arms", "leveling", 48)
  local sRetL48 = specFor("PALADIN", "ret", "leveling", 48)
  local sBML48 = specFor("HUNTER", "beast_mastery", "leveling", 48)
  local sRogueL48 = specFor("ROGUE", "combat", "leveling", 48)
  local sArms = specFor("WARRIOR", "arms", "leveling")
  local sArmsDun = specFor("WARRIOR", "arms", "dungeon")

  exact("1 Khan vs Pads, Arms", KHAN_S, PADS_S, sArmsL48, "UPGRADE",
    "Upgrade — physical DPS +0.8% " .. TAIL5, base48(), "Shoulder")
  exact("2 Pads vs Khan, Arms", PADS_S, KHAN_S, sArmsL48, "NOT_UPGRADE",
    "Not an upgrade — net loss (physical DPS -0.8%) " .. TAIL5, base48(), "Shoulder")
  exact("3 Lambent vs Darktide, Arms", LAMBENT_S, DARKTIDE_S, sArmsL48, "UPGRADE",
    "Upgrade — physical DPS +0.6% (Spirit, Stamina, Armor not measured for physical DPS)",
    base48(), "Back")
  exact("4 Safety vs FeralShoes, Arms", SAFETY_S, FERALSHOES_S, sArmsL48, "NOT_UPGRADE",
    "Not an upgrade — about even (physical DPS +0.0% · band ±0.0%) (Stamina, Armor not measured for physical DPS)",
    base48(), "Feet")
  exact("5 Ring vs Vana, ROGUE combat", RING_S, VANA_S, sRogueL48, "UPGRADE",
    "Upgrade — physical DPS +0.8% (Stamina, Healing, Spell Damage not measured for physical DPS)",
    base48(), "Finger")
  exact("6 Khan vs Pads, PALADIN ret", KHAN_S, PADS_S, sRetL48, "NOT_UPGRADE",
    "Not an upgrade — about even (physical DPS +0.5% · band ±0.1%) (Stamina, Armor, Healing not measured for physical DPS)", base48(), "Shoulder")
  exact("7 Khan vs Pads, HUNTER BM", KHAN_S, PADS_S, sBML48, "UPGRADE",
    "Upgrade — physical DPS +1.8% (Stamina, Armor, Healing, Spell Damage not measured for physical DPS)", base48(), "Shoulder")
  exact("8 Strength 20 vs plain", { Strength = 20 }, {}, sArms, "UPGRADE",
    "Upgrade — physical DPS +4.8%")
  exact("9 Strength 20 vs Crit 1%", { Strength = 20 }, { Crit = 14 }, sArms, "UPGRADE",
    "Upgrade — physical DPS +3.7%")
  exact("10 Crit 1% vs plain", { Crit = 14 }, {}, sArms, "UPGRADE",
    "Upgrade — physical DPS +1.1%")
  exact("11 Hit 1% vs plain", { Hit = 10 }, {}, sArms, "UPGRADE",
    "Upgrade — physical DPS +1.0%")
  exact("12 Hit 40 (4%) vs plain, leveling", { Hit = 40 }, {}, sArms, "UPGRADE",
    "Upgrade — physical DPS +3.1%")
  exact("13 Hit 40 (4%) vs plain, dungeon", { Hit = 40 }, {}, sArmsDun, "UPGRADE",
    "Upgrade — physical DPS +4.2%")
  exact("14 Haste 10 vs plain", { Haste = 10 }, {}, sArms, "UPGRADE",
    "Upgrade — physical DPS +0.7%")
  exact("15 Haste 10 vs Crit 1%", { Haste = 10 }, { Crit = 14 }, sArms, "NOT_UPGRADE",
    "Not an upgrade — net loss (physical DPS -0.3%)")
  exact("16 Hit 2% vs Strength 20, leveling", { Hit = 20 }, { Strength = 20 }, sArms, "NOT_UPGRADE",
    "Not an upgrade — net loss (physical DPS -2.9%)")
  exact("16b Hit 2% vs Strength 20, dungeon", { Hit = 20 }, { Strength = 20 }, sArmsDun, "NOT_UPGRADE",
    "Not an upgrade — net loss (physical DPS -2.8%)")
  exact("17 Hit 1% vs Crit 1%", { Hit = 10 }, { Crit = 14 }, sArms, "NOT_UPGRADE",
    "Not an upgrade — about even (physical DPS -0.1% · band ±0.1%)")
  exact("18 AttackPower 20 vs Strength 10", { AttackPower = 20 }, { Strength = 10 }, sArms, "NOT_UPGRADE",
    "Not an upgrade — about even (physical DPS +0.0% · band ±0.0%)")
  exact("19 Stamina 15 vs plain", { Stamina = 15 }, {}, sArms, "NOT_UPGRADE",
    "Not an upgrade — about even (physical DPS +0.0% · band ±0.0%) (Stamina not measured for physical DPS)")
  exact("20 Spirit 5 + Intellect 5 vs plain", { Spirit = 5, Intellect = 5 }, {}, sArms, "NOT_UPGRADE",
    "Not an upgrade — about even (physical DPS +0.0% · band ±0.0%) (Intellect, Spirit not measured for physical DPS)")
  exact("21 Healing 22 vs plain", { Healing = 22 }, {}, sArms, "NOT_UPGRADE",
    "Not an upgrade — about even (physical DPS +0.0% · band ±0.0%) (Healing not measured for physical DPS)")
  exact("22 Expertise Rating 10 vs plain", { ExpertiseRating = 10 }, {}, sArms, "NOT_UPGRADE",
    "Not an upgrade — about even (physical DPS +0.0% · band ±0.0%) (Expertise Rating not measured for physical DPS)")
  exact("23 Strength 10 + Stamina 5 vs plain", { Strength = 10, Stamina = 5 }, {}, sArms, "UPGRADE",
    "Upgrade — physical DPS +2.4% (Stamina not measured for physical DPS)")
  exact("24 plain vs Strength 10 + Intellect 5", {}, { Strength = 10, Intellect = 5 }, sArms, "NOT_UPGRADE",
    "Not an upgrade — net loss (physical DPS -2.4%) (Intellect not measured for physical DPS)")
  local GLOVE_SWORD = { "Glove of the Sword", "Soulbound", "Hands", "Plate", "300 Armor", "+5 Sword Skill" }
  local GLOVE_PLAIN = { "Plain Glove", "Soulbound", "Hands", "Plate", "300 Armor" }
  exactEval("25 Sword Skill glove vs plain, arms", GLOVE_SWORD, GLOVE_PLAIN, sArmsDun, "NOT_UPGRADE",
    "Not an upgrade — about even (physical DPS +0.0% · band ±0.0%) (Weapon Skill not measured for physical DPS)",
    "Hands")
  exactEval("26 plain vs plain, arms", { "Plain Shoulder A", "Plate", "400 Armor" },
    { "Plain Shoulder B", "Plate", "400 Armor" }, sArmsDun, "NOT_UPGRADE",
    "Not an upgrade — nothing ranked moves either way [Arms]", "Shoulder")

  -- Literals: the middle dot U+00B7, plus-minus U+00B1, em dash U+2014; the
  -- minus inside a negative percentage is ASCII hyphen; no TRADE_OFF token.
  local _, cAbout = decide({ Stamina = 15 }, {}, sArms)
  check(cAbout:find("\194\183", 1, true) ~= nil, "M. the about-even clause uses · U+00B7")
  check(cAbout:find("\194\177", 1, true) ~= nil, "M. the about-even clause uses ± U+00B1")
  local _, cNeg = decide({ Hit = 20 }, { Strength = 20 }, sArms)
  check(cNeg:find("physical DPS -2.9%", 1, true) ~= nil, "M. a negative margin prints an ASCII hyphen")
  local t1, c1 = decide({ Strength = 20 }, {}, sArms)
  check(t1 ~= "TRADE_OFF" and not tostring(c1):find("trade", 1, true),
    "M. never TRADE_OFF and never a trade-off clause (got " .. tostring(c1) .. ")")
  -- Tail last: the about-even clause's own parenthetical comes first.
  local _, cTail = decide({ Spirit = 5, Intellect = 5 }, {}, sArms)
  check(cTail:find("about even (physical DPS +0.0% · band ±0.0%) (Intellect, Spirit not measured for physical DPS)", 1, true) ~= nil,
    "M. the ignored tail is last, after the clause's own parenthetical")
  -- Every clause ends with either the last ) of the about-even band, a pct, or the tail.
  local _, cUp = decide({ Strength = 10, Stamina = 5 }, {}, sArms)
  check(cUp == "physical DPS +2.4% (Stamina not measured for physical DPS)",
    "M. an upgrade clause carries no state word, only its tail (got " .. tostring(cUp) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- N. THE FOLD ALT LINE — a losing PHYSICAL-authority alt carries its clause
-- and the ignored tail on the second judgement line (the #362 healer shape).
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
  local CAND_L = ringLink(9601, "Prism Band of the Brawler")
  local WIN_L = ringLink(9602, "Worn Band of the Plain")
  local ALT_L = ringLink(9603, "Worn Band of the Archmage")
  local N_LINES = {
    [CAND_L] = { "Prism Band of the Brawler", "Binds when picked up", "Finger", "+10 Strength" },
    [WIN_L] = { "Worn Band of the Plain", "Finger", "+5 Stamina" },
    [ALT_L] = { "Worn Band of the Archmage", "Finger", "+20 Strength", "+10 Spirit" },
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
      return lines[1], l, 3, 49, 1, "Armor", "Misc", 1, "INVTYPE_FINGER", nil, 500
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

  local spec = specFor("WARRIOR", "arms", "dungeon")
  spec.order = V.classRoleOrder("WARRIOR", "melee")
  local vq, rq, qrow = CA._judgeQuestReward(CAND_L, "INVTYPE_FINGER", 9601, spec,
    { [11] = WIN_L, [12] = ALT_L }, spec, nil, nil)
  check(vq == "UPGRADE", "N. fold verdict UPGRADE (got " .. fmt(vq, rq) .. ")")
  check(rq == "physical DPS +2.4% (Stamina not measured for physical DPS)",
    "N. the winning physical-authority clause (got " .. tostring(rq) .. ")")
  check(type(qrow) == "table" and type(qrow.pairAlt) == "table"
      and qrow.pairAlt.verdict == "NOT_UPGRADE"
      and qrow.pairAlt.wornLink == ALT_L,
    "N. the losing Archmage judgement rides the row as pairAlt")
  check(type(qrow) == "table" and type(qrow.pairAlt) == "table"
      and type(qrow.pairAlt.physicalAuthority) == "table"
      and qrow.pairAlt.tankAuthority == nil and qrow.pairAlt.healerAuthority == nil,
    "N. pairAltRecord carried the physical marker (and no tank/healer marker) from the detail")
  local altLine = nil
  for _, l in ipairs(CA.tooltipLines(qrow) or {}) do
    local t = plain(type(l) == "table" and l.text or l)
    if t:find(" vs Worn Band of the Archmage", 1, true) then altLine = t end
  end
  check(altLine ~= nil, "N. the Full tooltip carries the Archmage alt line")
  if altLine then
    local CLAUSE = "net loss (physical DPS -2.4%) (Spirit not measured for physical DPS)"
    check(countOf(altLine, CLAUSE) == 1,
      "N. the alt line carries the clause with the tail exactly once (got " .. altLine .. ")")
    check(countOf(altLine, "not measured for physical DPS") == 1,
      "N. the ignored tail appears exactly once (got " .. altLine .. ")")
    check(altLine:find("Not an upgrade vs Worn Band of the Archmage", 1, true) == 1
        and altLine:find(" — " .. CLAUSE .. " — ", 1, true) ~= nil,
      "N. alt line = word vs item — clause with tail — deltas (got " .. altLine .. ")")
  end
  C_Item, C_TooltipInfo, CA._totals = savedC_Item, savedC_TooltipInfo, savedTotals
end

-- ═══════════════════════════════════════════════════════════════════════════
-- O. F-14: strict dominance requires at least one strictly greater non-ignored stat
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- With mocked Physical.judge returning a neutral-band positive margin (0.002,
  -- band 0.01), identical parsed stats must NOT trigger dominance upgrade!
  local savedJudge = P.judge
  P.judge = function()
    return {
      model = "physical", state = "SIDEGRADE", margin = 0.002, band = 0.01,
      context = "dungeon", driving = "attack power", ignored = {},
    }
  end
  local tokSame, _, detSame = PA.decide({ Strength = 10 }, { Strength = 10 },
    specFor("WARRIOR", "arms", "dungeon"), base49(), "Chest")
  local tokGain, _, detGain = PA.decide({ Strength = 11 }, { Strength = 10 },
    specFor("WARRIOR", "arms", "dungeon"), base49(), "Chest")
  P.judge = savedJudge
  check(tokSame == "NOT_UPGRADE" and type(detSame) == "table" and detSame.physicalAuthority.dominance == nil,
    "O/F-14. zero-gain tie does not trigger strict dominance upgrade")
  check(tokGain == "UPGRADE" and type(detGain) == "table" and detGain.physicalAuthority.dominance == "upgrade",
    "O/F-14. positive gain tie with zero loss triggers strict dominance upgrade")
end

print(("touchstone_s3_physical_authority_spec: %d check(s), %d failed%s"):format(
  checks, failed, failed == 0 and " — ok" or ""))
os.exit(failed == 0 and 0 or 1)
