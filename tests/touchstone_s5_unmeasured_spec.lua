-- touchstone_s5_unmeasured_spec.lua — card t_01d1eaec (S5): unmeasured tank
-- words no longer block the Protection authority (ignore-and-name).
--
-- Design: C:/Users/Player/Jia/MightiePack/hermes-laptop/2026-12-16-s5-unmeasured-
-- tank-words-design.md (lena, card t_d058ea64), §8 S5-AC1 .. S5-AC12, §9.1.
-- Owner ruling (2026-12-16): (1) weapons stay refused; (2) every ignored word
-- prints on the verdict line — no silent judging.
--
-- A third Tank word class, "unmeasured" (Tank.UNMEASURED_ORDER, 16 closed
-- words), behind `mode.unmeasured == true` on Tank.judge / Tank.wordClass.
-- Precedence PRICED > ZERO > UNMEASURED > REFUSED. TankAuthority is the only
-- TANK caller that passes the flag (TANK_MODE = { am1 = true, unmeasured = true });
-- S3 (card t_9698ee5d) added the second lane (HealerAuthority.lua -> Healer.lua,
-- HEALER_MODE = { unmeasured = true }), and section C names both;
-- the ignored words are named at the END of the gate clause inside the stored
-- reason: " (Spirit, MP5 not measured for tanks)".
--
-- TAIL HONESTY (fix card t_34331b91, Bruce review): the ignored list is
-- filtered through Threat.wordClass(word, level) before it feeds the tail,
-- ignoredNote and the recorded `ignored` fields — a word the THREAT axis
-- prices (Intellect, Hit, Crit) is dropped, because its gain is the line's
-- own threat figure; a word Threat refuses or calls zero (Spirit, MP5, HP5,
-- Haste, resistances) stays named. Section M pins the rule.
--
-- What this spec pins (design §9.1 sections A-L):
--   A. WORD TABLE (S5-AC1) — the 16 words, labels, order, profile wiring,
--      the 14/21/16/3 split over Verdict.KNOWN at L49.
--   B. PRECEDENCE (S5-AC1) — PRICED > ZERO > UNMEASURED > REFUSED; SoF below
--      level 10 is zero; unmeasured only under am1 AND the flag.
--   C. FLAG SCOPE (S5-AC3) — 4-arg / { am1 = true } byte-identical; the flag
--      alone is a no-op; only TankAuthority passes it (source scan); no
--      `ignored` key without the flag; out-of-scope specs byte-identical.
--   D. OWNER'S PAIR (S5-AC4) — Wall of Water vs Prophet, both directions,
--      three contexts, three postures; §6 tokens, clauses, margins; the
--      reference-pool variant.
--   E. ONLY-UNMEASURED PAIRS (S5-AC5) — Spirit, MP5, Intellect, Hit, Crit,
--      HP5, two resistances: the authority answers; the tail names only the
--      words Threat does not price (Spirit, MP5, HP5, resistances).
--   F. MIXED PRICED + UNMEASURED (S5-AC6) — priced deltas unchanged.
--   G. WEAPONS STAY REFUSED (S5-AC2) — WeaponDps/Speed/Skill, unknown words,
--      a weapon pair through evaluate, WandDps still zero.
--   H. THREAT-REFUSED WORDS STILL FALL BACK (S5-AC7) — Haste, ExpertiseRating,
--      SpellPenetration, Spirit/MP5 below 20-24: axis threat + exact A3.
--   I. DATA CONTRACT (S5-AC8) — ignored / ignoredNote / fallback.ignored,
--      canonical order, field sets.
--   J. NO SILENT JUDGING (S5-AC9) — reason, tooltip headline, Upgrades row,
--      fold alt line; withIgnored suffix comes after the tail.
--   K. CLAUSE SHAPES (S5-AC10) — the 9 rows of design §4.2, exact strings.
--   L. SHIPPED-PATH CONTROL / NO UNINTENDED MOVES (S5-AC3, S5-AC12).
--   M. TAIL HONESTY (t_34331b91) — a Threat-priced word leaves the ignored
--      list: Hit-only / Crit-only / Intellect-only answer with NO tail; the
--      owner pair's tail is (Spirit, MP5); refused/zero words stay.
--
-- Run from the repo root: lua5.1 tests/touchstone_s5_unmeasured_spec.lua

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
local function fmt(v, r) return tostring(v) .. " | " .. tostring(r):sub(1, 130) end
local function endsWith(s, tail)
  return type(s) == "string" and #s >= #tail and s:sub(-#tail) == tail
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
local function join(list)
  return table.concat(list or {}, ",")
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
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 48 end end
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
local CA = _G.ChestAdvisor
local V = _G.Verdict
if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end
local T = pkg.Models and pkg.Models.Tank
local TH = pkg.Models and pkg.Models.Threat
local TA = pkg.Models and pkg.Models.TankAuthority
local UI = CA and CA.tooltipUI
check(type(CA) == "table" and type(V) == "table" and type(UI) == "table", "the shipped stack loads")
check(type(T) == "table" and type(TH) == "table" and type(TA) == "table",
  "the models and the authority load")
check(V.tankAuthority == TA, "the authority is published on Verdict.tankAuthority")
if type(CA) ~= "table" or type(V) ~= "table" or type(T) ~= "table" or type(TH) ~= "table"
  or type(TA) ~= "table" then
  print(("touchstone_s5_unmeasured_spec: %d checks, %d failed (cannot continue)"):format(checks, failed))
  os.exit(1)
end

-- ── Helpers and fixtures ────────────────────────────────────────────────────
local MODE = { am1 = true, unmeasured = true }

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
local function specFor(ctx, lv, posture, over)
  local s = { class = "PALADIN", weightsKey = "prot", level = lv or 48,
    context = ctx or "dungeon", role = "spell", clientRole = "TANK",
    profileSource = "talents", talentTree = "Protection",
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
-- The owner's L49 character (design §6, measurement record 20:45). The
-- reference-pool variant drops the tank snapshot's live spellPower /
-- bonusHealing so the Seal of Fury term falls back to the declared pool;
-- the totals' own bonusDamage / bonusHealing stay (the shape _totals() hands).
local function ownerTotals(refPool)
  return {
    level = 49, pool = 2735, regenCasting = 0, crit = 5, haste = 0,
    hpPerStamina = 15, bonusDamage = 187, bonusHealing = 205,
    stats = { Strength = 125, Agility = 63, Stamina = 195, Intellect = 119,
      Spirit = 95, Armor = 4479 },
    tank = { hpMax = 3867, armor = 4479, defense = 258, dodge = 5.1, parry = 10.5,
      blockChance = 6, blockValue = 27, hpPerStamina = 15, level = 49,
      spellPower = (not refPool) and 187 or nil,
      bonusHealing = (not refPool) and 205 or nil },
  }
end
local WALL = { Armor = 126, Block = 3, Healing = 6, SpellDamage = 11, MP5 = 3 }
local PROPHET = { Intellect = 9, Spirit = 5 }
local OWNER_TAIL = " (Spirit, MP5 not measured for tanks)"

local PLAIN = { "E", "Plate", "400 Armor" }
local PLAIN_15 = { "E", "Plate", "100 Armor" }
local STA15 = { "Test Shoulder A", "Plate", "400 Armor", "+15 Stamina" }
local STA5  = { "Test Shoulder B", "Plate", "400 Armor", "+5 Stamina" }
local STA_SP = { "Test Shoulder SP20", "Plate", "400 Armor",
  "Equip: Increases damage and healing done by magical spells and effects by up to 20." }
local STA15_INT = { "Test Shoulder StaInt", "Plate", "400 Armor", "+15 Stamina", "+5 Intellect" }
local STA15_SPI = { "Test Shoulder StaSpi", "Plate", "400 Armor", "+15 Stamina", "+5 Spirit" }
local INT5 = { "Test Shoulder Int", "Plate", "400 Armor", "+5 Intellect" }
local SPI5 = { "Test Shoulder Spi", "Plate", "400 Armor", "+5 Spirit" }
local SPI_INT = { "Test Shoulder SpiInt", "Plate", "400 Armor", "+5 Intellect", "+5 Spirit" }
local HIT10 = { "Test Shoulder Hit", "Plate", "400 Armor", "+10 Hit Rating" }
local CRIT1 = { "Test Shoulder Crit", "Plate", "400 Armor",
  "Equip: Improves your chance to get a critical strike by 1%." }
local HASTE5 = { "Test Shoulder Haste", "Plate", "400 Armor", "+5 Haste Rating" }
local EXP5 = { "Test Shoulder Exp", "Plate", "400 Armor", "+5 Expertise Rating" }
local PEN5 = { "Test Shoulder Pen", "Plate", "400 Armor", "+5 Spell Penetration" }
local SPI5_15 = { "Test Shoulder SPI15", "Plate", "100 Armor", "+5 Spirit" }
local KHAN = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather", "194 Armor", "+12 Agility", "Durability 50 / 50" }
local PADS = { "Berylline Pads", "Soulbound", "Shoulder", "Cloth", "39 Armor", "+5 Stamina", "+10 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7.", "Durability 48 / 50" }
local CAPE = { "Darktide Cape", "Soulbound", "Back", "28 Armor", "+6 Agility", "+7 Stamina" }
local CLOAK = { "Wild Leather Cloak of the Physician", "Soulbound", "Back", "33 Armor", "+9 Stamina", "+5 Intellect",
  "Equip: Increases healing done by up to 8 and damage done by up to 3 for all magical spells and effects.",
  "Requires Level 45" }
local RING = { "Iridium Circle of the Bandit", "Binds when equipped", "Finger", "+3 Agility", "+7 Stamina",
  "Equip: +8 Attack Power.", "Requires Level 38" }
local VANA = { "Vanadium Loop of the Knight", "Soulbound", "Finger", "+5 Strength", "+9 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 4.", "Requires Level 46" }
local SWORD_A = { "Blade A", "One-Hand", "Sword", "Speed 2.60", "(13.8 damage per second)" }
local SWORD_INT = { "Blade C", "One-Hand", "Sword", "Speed 2.60", "(13.8 damage per second)", "+5 Intellect" }

local function evalPair(cand, eq, spec, slot, tot, api)
  return V.evaluate(cand, eq, spec, api, slot or "Shoulder", tot or totalsAt(48))
end
local function decidePair(cand, eq, spec, tot)
  return TA.decide(cand, eq, spec, tot or totalsAt(48), "Shoulder")
end
local function control(cand, eq, spec, slot, tot, api)
  local saved = V.tankAuthority
  V.tankAuthority = nil
  local bv, br, bd = V.evaluate(cand, eq, spec, api, slot or "Shoulder", tot or totalsAt(48))
  V.tankAuthority = saved
  return bv, br, bd
end
local function plain(text)
  return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
local function tooltipHead(v, r)
  local lines = CA.tooltipLines({ verdict = v, reason = r })
  local first = type(lines) == "table" and lines[1] and lines[1].text or ""
  return plain(first), lines
end

-- The Verdict.KNOWN word list, read from the shipped source (it is a file-local
-- table there; the spec needs the closed vocabulary to count the classes).
local function knownWords()
  local f = io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r")
  local text = f and f:read("*a") or ""
  if f then f:close() end
  local i = text:find("local KNOWN = {", 1, true)
  local j = i and text:find("\n}", i, true)
  if not i or not j then return {} end
  local block = text:sub(i, j)
  local out = {}
  for line in block:gmatch("[^\r\n]+") do
    if not line:match("^%s*%-%-") then
      local w = line:match('%["([%w]+)"%s*%]%s*=%s*true')
      if w then out[#out + 1] = w end
    end
  end
  table.sort(out)
  return out
end
local function classTally(mode)
  local tally, words = {}, knownWords()
  for _, w in ipairs(words) do
    local c = T.wordClass(w, specFor("dungeon", 49), 49, mode) or "refused"
    tally[c] = (tally[c] or 0) + 1
  end
  return tally, #words
end

-- ═══════════════════════════════════════════════════════════════════════════
-- A. WORD TABLE (S5-AC1)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local ORDER = {
    "Intellect", "Spirit", "MP5", "Hit", "Crit", "Haste", "Expertise",
    "ExpertiseRating", "SpellPenetration",
    "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance",
    "ShadowResistance", "ArcaneResistance",
  }
  local LABELS = {
    "Intellect", "Spirit", "MP5", "Hit", "Crit", "Haste", "Expertise",
    "Expertise Rating", "Spell Penetration",
    "Holy Resistance", "Fire Resistance", "Nature Resistance", "Frost Resistance",
    "Shadow Resistance", "Arcane Resistance",
  }
  local ORDER_ACTUAL = type(T.UNMEASURED_ORDER) == "table" and T.UNMEASURED_ORDER or {}
  local SHIELD = type(T.UNMEASURED_SHIELD) == "table" and T.UNMEASURED_SHIELD or {}
  check(type(T.UNMEASURED_ORDER) == "table" and #ORDER_ACTUAL == 15,
    "A. Tank.UNMEASURED_ORDER is the 15-word list (got " .. tostring(type(T.UNMEASURED_ORDER) == "table" and #T.UNMEASURED_ORDER) .. ")")
  check(join(ORDER_ACTUAL) == join(ORDER),
    "A. Tank.UNMEASURED_ORDER order is the design §3 canonical order (got " .. join(ORDER_ACTUAL) .. ")")
  local n = 0
  for _ in pairs(SHIELD) do n = n + 1 end
  check(type(T.UNMEASURED_SHIELD) == "table" and n == 15,
    "A. Tank.UNMEASURED_SHIELD has exactly 15 keys (got " .. n .. ")")
  local spec49 = specFor("dungeon", 49)
  for i, w in ipairs(ORDER) do
    check(SHIELD[w] == true, "A. UNMEASURED_SHIELD[" .. w .. "] is true")
    check(T.wordClass(w, spec49, 49, MODE) == "unmeasured",
      "A. wordClass(" .. w .. ") == unmeasured under { am1 = true, unmeasured = true } at L49 (got "
        .. tostring(T.wordClass(w, spec49, 49, MODE)) .. ")")
    local label = V.orderStatLabel(w)
    check(label == LABELS[i], "A. tail label for " .. w .. " is " .. LABELS[i] .. " (got " .. tostring(label) .. ")")
  end
  -- Weapons and unknown words stay refused; WandDps stays a declared zero.
  for _, w in ipairs({ "WeaponDps", "WeaponSpeed", "WeaponSkill", "Xyz" }) do
    check(T.wordClass(w, spec49, 49, MODE) == nil,
      "A. " .. w .. " is still refused under the flag (got " .. tostring(T.wordClass(w, spec49, 49, MODE)) .. ")")
    check(SHIELD[w] == nil, "A. " .. w .. " is not on the unmeasured list")
  end
  check(T.wordClass("WandDps", spec49, 49, MODE) == "zero", "A. WandDps stays zero")
  check(T.wordClass("Stamina", spec49, 49, MODE) == "priced", "A. Stamina stays priced")
  -- Batch A (T-01): Healing -> ZERO_SHIELD; Jan 2, 2027: HP5 -> PRICED_SHIELD -> 14 / 22 / 15 / 3.
  local tally, total = classTally(MODE)
  check(total == 54, "A. Verdict.KNOWN has 54 words (got " .. total .. ")")
  check(tally.priced == 14 and tally.zero == 22 and tally.unmeasured == 15 and tally.refused == 3,
    ("A. L49 classes under the flag: priced 14 / zero 22 / unmeasured 15 / refused 3 (got %s/%s/%s/%s)")
      :format(tostring(tally.priced), tostring(tally.zero), tostring(tally.unmeasured), tostring(tally.refused)))
  -- Profile wiring: the three PALADIN shield profiles; P1 (card t_37ba809b)
  -- wired the three WARRIOR shield keys and the two DRUID bear keys to the
  -- same UNMEASURED_SHIELD list (with their own zero table and no `sof`).
  for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
    local prof = T.SPEC_PROFILES.PALADIN and T.SPEC_PROFILES.PALADIN[key]
    check(type(prof) == "table" and type(prof.unmeasured) == "table"
        and prof.unmeasured == T.UNMEASURED_SHIELD,
      "A. PALADIN." .. key .. ".unmeasured is wired to UNMEASURED_SHIELD")
  end
  for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
    local prof = T.SPEC_PROFILES.WARRIOR and T.SPEC_PROFILES.WARRIOR[key]
    check(type(prof) == "table" and prof.unmeasured == T.UNMEASURED_SHIELD,
      "A. WARRIOR." .. key .. ".unmeasured is wired to UNMEASURED_SHIELD (P1)")
    check(type(prof) == "table" and prof.zero == T.ZERO_WARRIOR and prof.sof == nil,
      "A. WARRIOR." .. key .. ".zero is ZERO_WARRIOR and prof.sof is nil (P1)")
  end
  for _, key in ipairs({ "feral_bear", "feral_bear_offensive" }) do
    local prof = T.SPEC_PROFILES.DRUID and T.SPEC_PROFILES.DRUID[key]
    check(type(prof) == "table" and prof.unmeasured == T.UNMEASURED_SHIELD,
      "A. DRUID." .. key .. ".unmeasured is wired to UNMEASURED_SHIELD (P1)")
    check(type(prof) == "table" and prof.zero == T.ZERO_BEAR and prof.sof == nil,
      "A. DRUID." .. key .. ".zero is ZERO_BEAR and prof.sof is nil (P1)")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- B. PRECEDENCE: PRICED > ZERO > UNMEASURED > REFUSED (S5-AC1)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spec49 = specFor("dungeon", 49)
  local words = knownWords()
  local un = {}
  for _, w in ipairs(type(T.UNMEASURED_ORDER) == "table" and T.UNMEASURED_ORDER or {}) do un[w] = true end
  -- A word on a priced / zero set never comes back unmeasured under the flag.
  local priced, zero = {}, {}
  for _, w in ipairs(words) do
    local c = T.wordClass(w, spec49, 49, MODE)
    if c == "priced" then priced[#priced + 1] = w end
    if c == "zero" then zero[#zero + 1] = w end
    if c == "unmeasured" then
      check(un[w] == true, "B. only the 15 listed words return unmeasured (got " .. w .. ")")
    end
  end
  check(#priced == 14 and #zero == 22,
    "B. the priced (14) and zero (22) sets are disjoint from unmeasured (got " .. #priced .. "/" .. #zero .. ")")
  for _, w in ipairs({ "Stamina", "Armor", "BonusArmor", "SpellPower" }) do
    check(T.wordClass(w, spec49, 49, MODE) == "priced", "B. " .. w .. " is priced, never unmeasured")
  end
  for _, w in ipairs({ "AttackPower", "WandDps", "FirePower", "Herbalism", "Healing" }) do
    check(T.wordClass(w, spec49, 49, MODE) == "zero", "B. " .. w .. " is zero, never unmeasured")
  end
  -- SoF words below level 10 are declared zeros, not unmeasured.
  for _, w in ipairs({ "SpellPower", "HolyPower", "SpellDamage" }) do
    check(T.wordClass(w, specFor("dungeon", 5), 5, MODE) == "zero",
      "B. " .. w .. " at L5 is zero (below the seal's training level)")
    check(T.wordClass(w, specFor("dungeon", 10), 10, MODE) == "priced",
      "B. " .. w .. " at L10 is priced")
  end
  check(T.wordClass("Healing", specFor("dungeon", 10), 10, MODE) == "zero",
    "B. Healing at L10 is declared zero (T-01)")
  -- unmeasured needs BOTH am1 and the flag.
  for _, w in ipairs(type(T.UNMEASURED_ORDER) == "table" and T.UNMEASURED_ORDER or {}) do
    check(T.wordClass(w, spec49, 49, { am1 = true }) == nil,
      "B. " .. w .. " under { am1 = true } alone stays refused")
    check(T.wordClass(w, spec49, 49, { unmeasured = true }) == nil,
      "B. " .. w .. " under { unmeasured = true } without am1 changes nothing")
    check(T.wordClass(w, spec49, 49, nil) == nil, "B. " .. w .. " with no mode is refused")
    check(T.wordClass(w, spec49, 49) == nil, "B. " .. w .. " with a 4-arg call is refused")
  end
  -- The two other wired profiles classify the same with the flag; the other
  -- classes have no column.
  check(T.wordClass("Intellect", specFor("dungeon", 49, nil, { weightsKey = "prot_defensive" }), 49, MODE) == "unmeasured",
    "B. prot_defensive is wired (the flag is never passed for it by the authority)")
  check(T.wordClass("Intellect", specFor("dungeon", 49, nil, { weightsKey = "prot_offensive" }), 49, MODE) == "unmeasured",
    "B. prot_offensive is wired")
  -- P1 (card t_37ba809b): WARRIOR Intellect is a declared zero (no mana pool —
  -- the warrior's resource is rage), which wins over the S5 list; a bear's
  -- Intellect is unmeasured (the S5 list). Under { am1 = true } alone the
  -- warrior's Intellect is still zero and the bear's stays refused.
  check(T.wordClass("Intellect", otherSpec("WARRIOR", "prot", 49, "melee", "TANK"), 49, MODE) == "zero",
    "B. WARRIOR prot: Intellect is a declared zero (P1)")
  check(T.wordClass("Intellect", otherSpec("WARRIOR", "prot", 49, "melee", "TANK"), 49, { am1 = true }) == "zero",
    "B. WARRIOR prot: Intellect is zero under { am1 } alone too (P1)")
  check(T.wordClass("Intellect", otherSpec("WARRIOR", "prot", 49, "melee", "TANK"), 49, nil) == nil,
    "B. WARRIOR prot: Intellect stays refused on the 4-arg path")
  check(T.wordClass("Intellect", otherSpec("DRUID", "feral_bear", 49, "melee", "TANK"), 49, MODE) == "unmeasured",
    "B. DRUID bear: Intellect is unmeasured under the flag (P1)")
  check(T.wordClass("Intellect", otherSpec("DRUID", "feral_bear", 49, "melee", "TANK"), 49, { am1 = true }) == nil,
    "B. DRUID bear: Intellect stays refused under { am1 } alone (P1)")
  check(T.wordClass("Intellect", nil, 49, MODE) == nil, "B. nil spec -> nil")
  -- 4-arg class counts after HP5 pricing: priced 11, refused 43.
  local off = classTally(nil)
  check(off.priced == 11 and off.refused == 43,
    "B. 4-arg classes over KNOWN: priced 11 / refused 43 (got " .. tostring(off.priced) .. "/" .. tostring(off.refused) .. ")")
  local am1only = classTally({ am1 = true })
  check(am1only.priced == 14 and am1only.zero == 22 and am1only.refused == 18 and am1only.unmeasured == nil,
    "B. { am1 = true } classes over KNOWN: 14 / 22 / 18 refused (got "
      .. tostring(am1only.priced) .. "/" .. tostring(am1only.zero) .. "/" .. tostring(am1only.refused) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- C. FLAG SCOPE / SHIPPED PATH BYTE-IDENTICAL (S5-AC3)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spec49 = specFor("dungeon", 49)
  local T49 = totalsAt(49)
  local REFUSE = "the pair moves Intellect, which the tank survivability model does not price"

  -- 1. Tank.judge: 4-arg, { am1 = true } and { unmeasured = true } alone are
  -- today's refusal, word for word.
  local r4, w4, c4 = T.judge({ Intellect = 5 }, {}, spec49, T49)
  check(r4 == nil and w4 == REFUSE and c4 == "moves_unpriced",
    "C. Tank.judge 4-arg on Intellect: the same moves_unpriced refusal (" .. tostring(w4) .. "/" .. tostring(c4) .. ")")
  local ra, wa, ca = T.judge({ Intellect = 5 }, {}, spec49, T49, { am1 = true })
  check(ra == nil and wa == REFUSE and ca == "moves_unpriced",
    "C. Tank.judge { am1 = true } on Intellect: the same refusal (" .. tostring(wa) .. ")")
  local ru, wu, cu = T.judge({ Intellect = 5 }, {}, spec49, T49, { unmeasured = true })
  check(ru == nil and wu == REFUSE and cu == "moves_unpriced",
    "C. Tank.judge { unmeasured = true } without am1 changes nothing (" .. tostring(wu) .. ")")

  -- 2. No `ignored` key on any result without the flag.
  local p4 = T.judge({ Stamina = 15 }, { Stamina = 5 }, spec49, T49)
  local pa = T.judge({ Stamina = 15 }, { Stamina = 5 }, spec49, T49, { am1 = true })
  check(type(p4) == "table" and p4.ignored == nil, "C. a 4-arg priced result has NO ignored key")
  check(type(pa) == "table" and pa.ignored == nil, "C. a { am1 = true } priced result has NO ignored key")
  local pm = T.judge({ Stamina = 15 }, { Stamina = 5 }, spec49, T49, MODE)
  check(type(pm) == "table" and type(pm.ignored) == "table" and #pm.ignored == 0,
    "C. with the flag a priced pair's ignored is {} (got " .. tostring(pm and type(pm.ignored)) .. ")")
  local um = T.judge({ Intellect = 5, Spirit = 3 }, {}, spec49, T49, MODE)
  check(type(um) == "table" and join(um.ignored) == "Intellect,Spirit",
    "C. with the flag an unmeasured pair answers with ignored in canonical order (got "
      .. tostring(type(um) == "table" and join(um.ignored)) .. ")")

  -- 3. Source scan: the ONLY shipped code that PASSES the flag is
  -- TankAuthority.lua. Walk the TOC (the client's load list = the shipped
  -- set): `unmeasured = true` appears once, in TankAuthority's TANK_MODE; the
  -- reads `mode.unmeasured` appear only in Tank.lua. (The English word
  -- "unmeasured" is an existing term in other models' comments — the scan
  -- looks for the MODE FLAG, not the word.)
  local tocF = io.open(root .. "/MightiePack/MightiePack.toc", "r")
  local toc = tocF and tocF:read("*a") or ""
  if tocF then tocF:close() end
  local flagAssign, modeRead, files = {}, {}, 0
  for line in toc:gmatch("[^\r\n]+") do
    local rel = line:match("^(.+%.lua)%s*$")
    if rel then
      files = files + 1
      local f = io.open(root .. "/MightiePack/" .. rel, "r")
      local text = f and f:read("*a") or ""
      if f then f:close() end
      for _ in text:gmatch("unmeasured%s*=%s*true") do flagAssign[#flagAssign + 1] = rel end
      if text:find("mode%.unmeasured") then modeRead[#modeRead + 1] = rel end
    end
  end
  check(files >= 45, "C. the TOC scan read the shipped .lua files (got " .. files .. ")")
  -- S3 re-pin (card t_9698ee5d): the flag has TWO lanes now — the Tank pair
  -- (TankAuthority.lua -> Tank.lua) and the Healer pair (HealerAuthority.lua ->
  -- Healer.lua). Both are named; the check that keeps the flag out of every
  -- other shipped file stays.
  -- S3 caster re-pin (card t_57da37c2) + S3 physical re-pin (card t_7e97b703):
  -- the flag has FOUR lanes now — TankAuthority.lua -> Tank.lua,
  -- CasterAuthority.lua -> Caster.lua, HealerAuthority.lua -> Healer.lua and
  -- PhysicalAuthority.lua -> Physical.lua. All four are named in TOC order;
  -- the check that keeps the flag out of every other shipped file stays.
  -- Best in Bags (v2): Modules/Models/BestSet.lua also invokes the models
  -- under the authority unmeasured mode via one canonical BEST_SET_MODE table.
  check(join(flagAssign) == "Modules/Models/TankAuthority.lua,Modules/Models/CasterAuthority.lua,Modules/Models/HealerAuthority.lua,Modules/Models/PhysicalAuthority.lua,Modules/Models/BestSet.lua",
    "C. the ONLY shipped files passing unmeasured = true are the four authority lanes + BestSet (got "
      .. join(flagAssign) .. ")")
  check(join(modeRead) == "Modules/Models/Physical.lua,Modules/Models/Tank.lua,Modules/Models/Caster.lua,Modules/Models/Healer.lua",
    "C. only Physical.lua, Tank.lua, Caster.lua and Healer.lua read mode.unmeasured (got " .. join(modeRead) .. ")")
  local taF = io.open(MODELS .. "TankAuthority.lua", "r")
  local taSrc = taF and taF:read("*a") or ""
  if taF then taF:close() end
  check(taSrc:find("TANK_MODE = { am1 = true, unmeasured = true }", 1, true) ~= nil,
    "C. TankAuthority passes the flag through ONE table: TANK_MODE = { am1 = true, unmeasured = true }")
  local tankF = io.open(MODELS .. "Tank.lua", "r")
  local tankSrc = tankF and tankF:read("*a") or ""
  if tankF then tankF:close() end
  check(tankSrc:find("TANK_MODE", 1, true) == nil,
    "C. Tank.lua never names TANK_MODE — it only reads mode.unmeasured")
  local haF = io.open(MODELS .. "HealerAuthority.lua", "r")
  local haSrc = haF and haF:read("*a") or ""
  if haF then haF:close() end
  check(haSrc:find("HEALER_MODE = { unmeasured = true }", 1, true) ~= nil,
    "C. HealerAuthority passes the flag through ONE table: HEALER_MODE = { unmeasured = true }")
  local healerF = io.open(MODELS .. "Healer.lua", "r")
  local healerSrc = healerF and healerF:read("*a") or ""
  if healerF then healerF:close() end
  check(healerSrc:find("HEALER_MODE", 1, true) == nil,
    "C. Healer.lua never names HEALER_MODE — it only reads mode.unmeasured")
  -- S3 caster re-pin (card t_57da37c2): the third flag lane.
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
  -- S3 physical re-pin (card t_7e97b703): the fourth flag lane.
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

  -- 4. Out-of-scope specs are byte-identical armed vs control.
  local function identical(label, cand, eq, spec, slot, tot)
    local bv, br = control(cand, eq, spec, slot, tot)
    local av, ar, ad = evalPair(cand, eq, spec, slot, tot)
    check(bv == av and br == ar,
      "C. " .. label .. ": byte-identical to the ladder control (" .. fmt(bv, br) .. " vs " .. fmt(av, ar) .. ")")
    check(type(ad) ~= "table" or (ad.tankAuthority == nil and ad.tankFallback == nil),
      "C. " .. label .. ": no authority record on the detail")
    return av, ar
  end
  -- S3 tank-rest re-pin (card t_548679f5): PALADIN prot_defensive and
  -- prot_offensive are owned by the Tank authority now (design t_6468ba77),
  -- so they ANSWER these pairs instead of staying byte-identical to the
  -- ladder. Pin the authority's answer here; the S3 tank-rest spec covers the
  -- keys in full. holy / ret stay out of scope.
  for _, key in ipairs({ "holy", "ret" }) do
    local s = specFor("dungeon", 49, nil, { weightsKey = key })
    local v, r = identical("PALADIN " .. key .. " (Intellect pair)", INT5, PLAIN, s, "Shoulder", totalsAt(48))
    check(v == "UPGRADE", "C. PALADIN " .. key .. " on the Intellect pair still answers the ladder's UPGRADE (got "
      .. fmt(v, r) .. ")")
    identical("PALADIN " .. key .. " (priced pair)", STA15, STA5, s, "Shoulder", totalsAt(48))
  end
  for _, key in ipairs({ "prot_defensive", "prot_offensive" }) do
    local s = specFor("dungeon", 49, nil, { weightsKey = key })
    local v, r, d = evalPair(INT5, PLAIN, s, "Shoulder", totalsAt(48))
    check(v == "NOT_UPGRADE" and r == "about even (survival +0.0% · threat +0.0%)",
      "C. PALADIN " .. key .. " (Intellect pair): the authority answers about even (got " .. fmt(v, r) .. ")")
    check(type(d) == "table" and type(d.tankAuthority) == "table"
        and d.tankAuthority.weightsKey == key and d.tankFallback == nil,
      "C. PALADIN " .. key .. " (Intellect pair): authority record, weightsKey " .. key
        .. " (got " .. tostring(type(d) == "table" and d.tankAuthority and d.tankAuthority.weightsKey) .. ")")
    local v2, r2, d2 = evalPair(STA15, STA5, s, "Shoulder", totalsAt(48))
    check(v2 == "UPGRADE" and r2 == "survival +5.2% · threat +0.0% (about even)",
      "C. PALADIN " .. key .. " (priced pair): the authority answers UPGRADE (got " .. fmt(v2, r2) .. ")")
    check(type(d2) == "table" and type(d2.tankAuthority) == "table"
        and d2.tankAuthority.weightsKey == key,
      "C. PALADIN " .. key .. " (priced pair): authority record, weightsKey " .. key)
  end
  -- Card t_48df0c04: WARRIOR prot and DRUID bear are owned by the Tank
  -- authority now. This fixture (totalsAt(48)) carries a `tank` block but no
  -- `threat` snapshot, and the harness has no client for Threat.ReadTotals, so
  -- the threat sheet refuses structurally: the ladder answers byte-identically
  -- to the control and d.tankFallback records the cause (no A3 sentence). The
  -- authority's own answers for the Intellect pair on these keys are pinned in
  -- touchstone_s3_tank_authority_rest_spec section K5.
  for _, row in ipairs({ { "WARRIOR prot", "WARRIOR", "prot" },
    { "DRUID bear", "DRUID", "feral_bear" } }) do
    local label, cls, key = row[1], row[2], row[3]
    local s = otherSpec(cls, key, 48, "melee", "TANK")
    local bv, br = control(INT5, PLAIN, s, "Shoulder", totalsAt(48))
    local av, ar, ad = evalPair(INT5, PLAIN, s, "Shoulder", totalsAt(48))
    check(bv == av and br == ar,
      "C. " .. label .. " (Intellect pair): ladder control-equal ("
        .. fmt(bv, br) .. " vs " .. fmt(av, ar) .. ")")
    local f = type(ad) == "table" and ad.tankFallback
    check(type(ad) == "table" and ad.tankAuthority == nil and type(f) == "table"
        and f.axis == "threat" and f.cause == "incomplete_totals" and f.suffix == false,
      "C. " .. label .. " (Intellect pair): owned — d.tankFallback threat/incomplete_totals (got "
        .. tostring(f and f.axis) .. "/" .. tostring(f and f.cause) .. ")")
  end
  identical("WARRIOR arms (Intellect pair)", INT5, PLAIN, otherSpec("WARRIOR", "arms", 48, "melee", "DAMAGER"), "Shoulder", totalsAt(48))
  identical("DRUID feral_cat (Intellect pair)", INT5, PLAIN, otherSpec("DRUID", "feral_cat", 48, "melee", "DAMAGER"), "Shoulder", totalsAt(48))
  identical("PALADIN prot weapon slot", INT5, PLAIN, specFor("dungeon", 48), "Two-Hand", totalsAt(48))
end

-- ═══════════════════════════════════════════════════════════════════════════
-- D. THE OWNER'S PAIR — both directions, three contexts, three postures (S5-AC4)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- Phase 1B re-pin: Hammer removed + Holy Strike normalized x2.4 rank curve + holy = true.
  -- t_0acffaae re-pin: the paladin target-avoidance channel moved the threat
  -- column (leveling 1.061/0.075 -> 1.063/0.071, dungeon 1.056/0.076 ->
  -- 1.059/0.069, raid 1.050/0.077 -> 1.053/0.067; raid clause +1.0% -> +1.1%).
  -- B3-08 + C1-9 re-pin (RF 1.80x all threat + Shieldsworn 6s HS + free HS proc):
  -- threat column 1.063/0.071 -> 0.902/0.061, 1.059/0.069 -> 0.900/0.059, 1.053/0.067 -> 0.896/0.057.
  local EXPECT = {
    leveling = {
      fwd = "survival +2.0% · damage/threat +0.9%" .. OWNER_TAIL,
      rev = "net loss (survival -2.0% · damage/threat -0.9%)" .. OWNER_TAIL,
      s = 2.040, sb = 0.367, t = 0.902, tb = 0.061,
      rs = -2.011, rsb = 0.340, rt = -0.904, rtb = 0.061,
    },
    dungeon = {
      fwd = "survival +1.6% · threat +0.9%" .. OWNER_TAIL,
      rev = "net loss (survival -1.6% · threat -0.9%)" .. OWNER_TAIL,
      s = 1.570, sb = 0.088, t = 0.900, tb = 0.059,
      rs = -1.564, rsb = 0.084, rt = -0.901, rtb = 0.059,
    },
    raid = {
      fwd = "survival +1.4% · threat +0.9%" .. OWNER_TAIL,
      rev = "net loss (survival -1.4% · threat -0.9%)" .. OWNER_TAIL,
      s = 1.414, sb = 0.026, t = 0.896, tb = 0.057,
      rs = -1.413, rsb = 0.025, rt = -0.897, rtb = 0.057,
    },
  }
  local POSTURES = { "survival-first", "balanced", "threat-first" }
  local cells = 0
  for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
    local e = EXPECT[ctx]
    for _, posture in ipairs(POSTURES) do
      local spec = specFor(ctx, 49, posture)
      -- Wall of Water vs Shield of the Prophet -> UPGRADE
      local tok, clause, det, fb = TA.decide(WALL, PROPHET, spec, ownerTotals(false), "off hand")
      cells = cells + 1
      check(tok == "UPGRADE" and clause == e.fwd and fb == nil,
        ("D. Wall vs Prophet [%s/%s]: UPGRADE | %s (got %s)")
          :format(ctx, posture, e.fwd, fmt(tok, clause)))
      check(clause:find(OWNER_TAIL, 1, true) ~= nil and countOf(clause, "not measured for tanks") == 1,
        "D. Wall vs Prophet [" .. ctx .. "/" .. posture .. "]: the tail appears exactly once")
      local a = type(det) == "table" and det.tankAuthority
      check(type(a) == "table" and join(a.ignored) == "Spirit,MP5"
          and a.ignoredNote == "Spirit, MP5 not measured for tanks",
        "D. Wall vs Prophet [" .. ctx .. "/" .. posture .. "]: d.tankAuthority.ignored / ignoredNote")
      check(type(a) == "table" and near(a.survival.margin * 100, e.s, 0.002)
          and near(a.survival.band * 100, e.sb, 0.002)
          and near(a.threat.margin * 100, e.t, 0.002) and near(a.threat.band * 100, e.tb, 0.002),
        ("D. Wall vs Prophet [%s/%s]: margins/bands %+.3f/%+.3f, %+.3f/%+.3f (got %.3f/%.3f, %.3f/%.3f)")
          :format(ctx, posture, e.s, e.sb, e.t, e.tb,
            (a and a.survival.margin * 100) or 0, (a and a.survival.band * 100) or 0,
            (a and a.threat.margin * 100) or 0, (a and a.threat.band * 100) or 0))
      -- Prophet vs Wall -> NOT_UPGRADE
      local rt, rc, rd, rfb = TA.decide(PROPHET, WALL, spec, ownerTotals(false), "off hand")
      cells = cells + 1
      check(rt == "NOT_UPGRADE" and rc == e.rev and rfb == nil,
        ("D. Prophet vs Wall [%s/%s]: NOT_UPGRADE | %s (got %s)")
          :format(ctx, posture, e.rev, fmt(rt, rc)))
      local ra = type(rd) == "table" and rd.tankAuthority
      check(type(ra) == "table" and near(ra.survival.margin * 100, e.rs, 0.002)
          and near(ra.survival.band * 100, e.rsb, 0.002)
          and near(ra.threat.margin * 100, e.rt, 0.002) and near(ra.threat.band * 100, e.rtb, 0.002),
        ("D. Prophet vs Wall [%s/%s]: reverse margins/bands (got %.3f/%.3f, %.3f/%.3f)")
          :format(ctx, posture,
            (ra and ra.survival.margin * 100) or 0, (ra and ra.survival.band * 100) or 0,
            (ra and ra.threat.margin * 100) or 0, (ra and ra.threat.band * 100) or 0))
      -- the tail on every one
      check(endsWith(rc, OWNER_TAIL) and countOf(rc, "not measured for tanks") == 1,
        "D. Prophet vs Wall [" .. ctx .. "/" .. posture .. "]: the tail appears exactly once")
    end
  end
  check(cells == 18, "D. the owner matrix covered 3 contexts x 3 postures x 2 directions (got " .. cells .. ")")

  -- The full tooltip line, leveling, Wall vs Prophet.
  local tok, clause = TA.decide(WALL, PROPHET, specFor("leveling", 49, "balanced"), ownerTotals(false), "off hand")
  local line = tooltipHead(tok, clause)
  check(line == "Upgrade — survival +2.0% · damage/threat +0.9% (Spirit, MP5 not measured for tanks)",
    "D. the owner's leveling line: " .. tostring(line))
  check(endsWith(line, OWNER_TAIL), "D. the tooltip line ends with the tail")

  -- Reference-pool variant: the tank snapshot without live spellPower /
  -- bonusHealing (SoF uses the declared reference pool).
  for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
    local e = EXPECT[ctx]
    local spec = specFor(ctx, 49, "balanced")
    local t2, c2, d2 = TA.decide(WALL, PROPHET, spec, ownerTotals(true), "off hand")
    check(t2 == "UPGRADE" and c2 == e.fwd, "D. reference-pool Wall vs Prophet [" .. ctx .. "]: same clause (got " .. fmt(t2, c2) .. ")")
    local p2, pc2 = TA.decide(PROPHET, WALL, spec, ownerTotals(true), "off hand")
    check(p2 == "NOT_UPGRADE" and pc2 == e.rev, "D. reference-pool Prophet vs Wall [" .. ctx .. "]: same clause (got " .. fmt(p2, pc2) .. ")")
    if ctx == "leveling" then
      local a = d2 and d2.tankAuthority
      check(type(a) == "table" and near(a.survival.margin * 100, 2.027, 0.002)
          and near(a.survival.band * 100, 0.348, 0.002),
        "D. reference-pool leveling survival margin 2.027 / band 0.348")
      local pdet = select(3, TA.decide(PROPHET, WALL, spec, ownerTotals(true), "off hand"))
      local pa = pdet and pdet.tankAuthority
      check(type(pa) == "table" and near(pa.survival.margin * 100, -1.998, 0.002)
          and near(pa.survival.band * 100, 0.323, 0.002),
        "D. reference-pool leveling reverse survival margin -1.998 / band 0.323")
    end
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- E. ONLY-UNMEASURED PAIRS ANSWER (S5-AC5)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local T48 = totalsAt(48)
  local spec = specFor("dungeon", 48, "balanced")
  -- Tail honesty (t_34331b91): Intellect / Hit / Crit are threat-priced, so
  -- the tail drops them and these pairs carry NO tail; Spirit / MP5 / HP5 /
  -- the resistances are refused-or-zero to Threat and keep theirs.
  local cases = {
    { "Spirit", { Spirit = 5 }, "balanced", "NOT_UPGRADE",
      "about even (survival +0.0% · threat +0.0%) (Spirit not measured for tanks)", "Spirit" },
    { "Intellect", { Intellect = 5 }, "balanced", "NOT_UPGRADE",
      "about even (survival +0.0% · threat +0.0%)", "" },
    { "Intellect (threat-first)", { Intellect = 5 }, "threat-first", "UPGRADE",
      "threat +0.0% · survival about even (+0.0%)", "" },
    { "Intellect (survival-first)", { Intellect = 5 }, "survival-first", "NOT_UPGRADE",
      "about even (survival +0.0% · threat +0.0%)", "" },
    -- t_0acffaae re-pin: Hit +0.9% (was +0.8% pre-avoidance-channel).
    { "Hit (balanced)", { Hit = 10 }, "balanced", "NOT_UPGRADE",
      "about even (survival +0.0% · threat +0.9%)", "" },
    { "Hit (survival-first)", { Hit = 10 }, "survival-first", "NOT_UPGRADE",
      "about even (survival +0.0% · threat +0.9%)", "" },
    { "Hit (threat-first)", { Hit = 10 }, "threat-first", "UPGRADE",
      "threat +0.9% · survival about even (+0.0%)", "" },
    { "Crit (balanced)", { Crit = 10 }, "balanced", "NOT_UPGRADE",
      "about even (survival +0.0% · threat +0.5%)", "" },
    { "Crit (threat-first)", { Crit = 10 }, "threat-first", "UPGRADE",
      "threat +0.5% · survival about even (+0.0%)", "" },
    { "MP5", { MP5 = 5 }, "balanced", "NOT_UPGRADE",
      "about even (survival +0.0% · threat +0.0%) (MP5 not measured for tanks)", "MP5" },
    -- B24-01 (Jan 2, 2027): HP5 is priced on the survival axis since #548
    -- (sustained term only) — a pure HP5 pair answers with a positive
    -- survival margin and NO tail, unlike its unmeasured neighbours above.
    { "HP5 (priced, sustained only)", { HP5 = 5 }, "balanced", "UPGRADE",
      "survival +0.7% · threat +0.0% (about even)", "" },
    { "Fire Resistance", { FireResistance = 5 }, "balanced", "NOT_UPGRADE",
      "about even (survival +0.0% · threat +0.0%) (Fire Resistance not measured for tanks)", "FireResistance" },
    { "Shadow Resistance", { ShadowResistance = 10 }, "balanced", "NOT_UPGRADE",
      "about even (survival +0.0% · threat +0.0%) (Shadow Resistance not measured for tanks)", "ShadowResistance" },
    { "Spirit + MP5 (canonical order)", { Spirit = 5, MP5 = 5 }, "balanced", "NOT_UPGRADE",
      "about even (survival +0.0% · threat +0.0%) (Spirit, MP5 not measured for tanks)", "Spirit,MP5" },
  }
  for _, c in ipairs(cases) do
    local s = specFor("dungeon", 48, c[3])
    local tok, clause, det, fb = TA.decide(c[2], {}, s, T48, "Shoulder")
    check(tok == c[4] and clause == c[5] and fb == nil,
      "E. " .. c[1] .. ": " .. c[4] .. " | " .. c[5] .. " (got " .. fmt(tok, clause) .. ")")
    local a = type(det) == "table" and det.tankAuthority
    check(type(a) == "table" and join(a.ignored) == c[6],
      "E. " .. c[1] .. ": ignored = {" .. c[6] .. "} (got " .. tostring(a and join(a.ignored)) .. ")")
  end
  -- Evaluate level: the Hit item fixture is an authority answer now, no fallback.
  for _, posture in ipairs({ "balanced", "threat-first" }) do
    local s = specFor("dungeon", 48, posture)
    local v, r, d = evalPair(HIT10, PLAIN, s, "Shoulder", T48)
    local wantTok = posture == "threat-first" and "UPGRADE" or "NOT_UPGRADE"
    local wantReason = posture == "threat-first"
      and "threat +0.9% · survival about even (+0.0%)"
      or "about even (survival +0.0% · threat +0.9%)"
    check(v == wantTok and r == wantReason,
      "E. evaluate Hit [" .. posture .. "]: " .. wantTok .. " | " .. wantReason .. " (got " .. fmt(v, r) .. ")")
    check(type(d) == "table" and type(d.tankAuthority) == "table" and d.tankFallback == nil,
      "E. evaluate Hit [" .. posture .. "]: an authority answer, no tankFallback")
  end
  local vi, ri, di = evalPair(INT5, PLAIN, specFor("dungeon", 48, "balanced"), "Shoulder", T48)
  check(vi == "NOT_UPGRADE" and ri == "about even (survival +0.0% · threat +0.0%)"
      and ri:find("not measured for tanks", 1, true) == nil,
    "E. evaluate Intellect: about even, NO tail (Intellect is threat-priced) (" .. fmt(vi, ri) .. ")")
  check(type(di) == "table" and type(di.tankAuthority) == "table" and di.tankFallback == nil,
    "E. evaluate Intellect: an authority answer, no tankFallback")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- F. MIXED PRICED + UNMEASURED (S5-AC6)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- +15 Sta +5 Spi vs +5 Sta -> UPGRADE / survival +5.2% · threat +0.0%
  -- (about even) (Spirit not measured for tanks).
  local v, r, d = evalPair(STA15_SPI, STA5, specFor("dungeon", 48, "balanced"), "Shoulder", totalsAt(48))
  check(v == "UPGRADE" and r == "survival +5.2% · threat +0.0% (about even) (Spirit not measured for tanks)",
    "F. +15 Sta +5 Spi vs +5 Sta: UPGRADE | the about-even clause + tail (got " .. fmt(v, r) .. ")")
  local a = type(d) == "table" and d.tankAuthority
  check(type(a) == "table" and join(a.ignored) == "Spirit" and a.ignoredNote == "Spirit not measured for tanks",
    "F. ignored = {Spirit}, note exact")
  -- The priced deltas are the ones the model computed on the priced words alone.
  local _, _, d0 = evalPair(STA15, STA5, specFor("dungeon", 48, "balanced"), "Shoulder", totalsAt(48))
  local a0 = d0 and d0.tankAuthority
  check(type(a0) == "table" and near(a.survival.margin, a0.survival.margin, 1e-12)
      and near(a.threat.margin, a0.threat.margin, 1e-12)
      and near(a.survival.band, a0.survival.band, 1e-12) and near(a.threat.band, a0.threat.band, 1e-12),
    "F. the priced deltas equal the priced-only pair (+15 Sta vs +5 Sta) exactly")
  -- +5 Spi +5 Int +10 Sta: Intellect is threat-priced and drops out of the
  -- tail; Spirit stays and is named alone.
  local tok, clause = TA.decide({ Spirit = 5, Intellect = 5, Stamina = 10 }, {},
    specFor("dungeon", 48, "balanced"), totalsAt(48), "Shoulder")
  check(tok == "UPGRADE" and clause == "survival +5.2% · threat +0.0% (about even) (Spirit not measured for tanks)",
    "F. +5 Spi +5 Int +10 Sta: only Spirit named in the tail (got " .. fmt(tok, clause) .. ")")
  -- +10 Sta +5 Int vs +5 Sta (P3) via evaluate: the authority's mixed answer,
  -- no tail (Intellect is threat-priced).
  local p3v, p3r = evalPair({ "P3 A", "Plate", "400 Armor", "+10 Stamina", "+5 Intellect" },
    { "P3 B", "Plate", "400 Armor", "+5 Stamina" }, specFor("dungeon", 48, "balanced"), "Shoulder", totalsAt(48))
  check(p3v == "UPGRADE" and p3r == "survival +2.6% · threat +0.0% (about even)",
    "F. P3 (+10 Sta +5 Int vs +5 Sta): UPGRADE | clause, no tail (got " .. fmt(p3v, p3r) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- G. WEAPONS STAY REFUSED (S5-AC2)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local T48 = totalsAt(48)
  local spec = specFor("dungeon", 48, "balanced")
  -- decide: a weapon word answers nothing; the fallback names the weapon word
  -- on the survival axis and carries an EMPTY ignored list.
  local function weaponFallback(label, cand, wantWord)
    local tok, clause, det, fb = TA.decide(cand, {}, spec, T48, "Shoulder")
    check(tok == nil and clause == nil and det == nil and type(fb) == "table",
      "G. " .. label .. ": decide answers nothing (" .. fmt(tok, clause) .. ")")
    check(type(fb) == "table" and fb.axis == "survival" and fb.word == wantWord
        and fb.cause == "moves_unpriced" and fb.suffix == true
        and type(fb.ignored) == "table" and #fb.ignored == 0,
      "G. " .. label .. ": fallback { axis survival, word " .. wantWord .. ", moves_unpriced, suffix true, ignored {} } (got "
        .. tostring(fb and fb.axis) .. "/" .. tostring(fb and fb.word) .. "/" .. tostring(fb and fb.cause)
        .. "/" .. tostring(fb and fb.suffix) .. "/ignored={" .. join(fb and fb.ignored) .. "})")
  end
  weaponFallback("WeaponDps", { WeaponDps = 5 }, "WeaponDps")
  weaponFallback("WeaponSpeed", { WeaponSpeed = 5 }, "WeaponSpeed")
  weaponFallback("WeaponSkill", { WeaponSkill = 5 }, "WeaponSkill")
  weaponFallback("unknown word Xyz", { Xyz = 5 }, "Xyz")
  -- The walk uses TANK_MODE: a weapon word wins over Intellect (Intellect sorts
  -- before WeaponDps and is ignored, never named as the refuser).
  weaponFallback("WeaponDps + Intellect", { WeaponDps = 5, Intellect = 5 }, "WeaponDps")

  -- evaluate: a weapon pair falls back to the ladder + the A3 sentence naming
  -- the weapon word; d.tankFallback = { axis="survival", word="WeaponDps",
  -- cause="moves_unpriced", suffix=true, ignored={} }.
  local bv, br = control(SWORD_A, PLAIN, spec, "Shoulder", T48)
  local v, r, d = evalPair(SWORD_A, PLAIN, spec, "Shoulder", T48)
  check(v == bv and v == "NOT_UPGRADE", "G. weapon pair: the ladder token stands (" .. fmt(v, r) .. ")")
  check(r == br .. " — judged by priority — weapon dps not measured for tanks",
    "G. weapon pair: the ladder reason + the A3 sentence naming weapon dps (got " .. tostring(r):sub(-90) .. ")")
  local f = type(d) == "table" and d.tankFallback
  check(type(f) == "table" and f.axis == "survival" and f.word == "WeaponDps"
      and f.cause == "moves_unpriced" and f.suffix == true
      and type(f.ignored) == "table" and #f.ignored == 0,
    "G. weapon pair: d.tankFallback = { axis survival, word WeaponDps, moves_unpriced, suffix true, ignored {} } (got "
      .. tostring(f and f.axis) .. "/" .. tostring(f and f.word) .. "/" .. tostring(f and f.cause)
      .. "/" .. tostring(f and f.suffix) .. "/ignored={" .. join(f and f.ignored) .. "})")
  check(type(d) == "table" and d.tankAuthority == nil, "G. weapon pair: no tankAuthority detail")
  -- ... even when Intellect also moves.
  local _, r2, d2 = evalPair(SWORD_INT, PLAIN, spec, "Shoulder", T48)
  local f2 = type(d2) == "table" and d2.tankFallback
  check(type(f2) == "table" and f2.word == "WeaponDps" and f2.axis == "survival"
      and type(f2.ignored) == "table" and #f2.ignored == 0,
    "G. weapon + Intellect pair: d.tankFallback.word == WeaponDps (got " .. tostring(f2 and f2.word) .. ")")
  check(endsWith(r2, " — judged by priority — weapon dps not measured for tanks"),
    "G. weapon + Intellect pair: the A3 sentence names weapon dps")
  -- WandDps stays a declared zero: the authority answers about even, no tail.
  local wt, wc, wd = TA.decide({ WandDps = 5 }, {}, spec, T48, "Shoulder")
  check(wt == "NOT_UPGRADE" and wc == "about even (survival +0.0% · threat +0.0%)",
    "G. WandDps stays zero: about even with no tail (got " .. fmt(wt, wc) .. ")")
  check(type(wd) == "table" and type(wd.tankAuthority) == "table" and #wd.tankAuthority.ignored == 0
      and wd.tankAuthority.ignoredNote == nil,
    "G. WandDps: ignored {} and ignoredNote nil")
  -- A weapon-range token must never be on the list (A7(d) guard).
  for _, w in ipairs({ "WeaponDps", "WeaponSpeed", "WeaponSkill", "WeaponRange", "DamageRange" }) do
    check((T.UNMEASURED_SHIELD or {})[w] == nil, "G. " .. w .. " is not in T.UNMEASURED_SHIELD")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- H. THREAT-REFUSED WORDS STILL FALL BACK (S5-AC7)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local T48 = totalsAt(48)
  local spec = specFor("dungeon", 48, "balanced")
  -- decide level: Haste, ExpertiseRating, SpellPenetration, and Spirit/MP5
  -- below the 20-24 bracket fall back on the THREAT axis, with the ignored
  -- word carried on the fallback record. Expertise LEFT this list in card
  -- t_0acffaae: the paladin kit prices it, so the authority answers (and
  -- dropThreatPriced removes it from the survival tail — pinned below).
  for _, c in ipairs({
    { "Haste", { Haste = 5 }, 48, "Haste" },
    { "ExpertiseRating", { ExpertiseRating = 5 }, 48, "ExpertiseRating" },
    { "SpellPenetration", { SpellPenetration = 5 }, 48, "SpellPenetration" },
    { "Spirit L15", { Spirit = 5 }, 15, "Spirit" },
    { "Spirit L19", { Spirit = 5 }, 19, "Spirit" },
    { "MP5 L15", { MP5 = 5 }, 15, "MP5" },
    { "MP5 L19", { MP5 = 5 }, 19, "MP5" },
  }) do
    local tok, clause, det, fb = TA.decide(c[2], {}, specFor("dungeon", c[3], "balanced"), totalsAt(c[3]), "Shoulder")
    check(tok == nil and det == nil and type(fb) == "table",
      "H. " .. c[1] .. " (decide L" .. c[3] .. "): a fallback, no answer")
    check(type(fb) == "table" and fb.axis == "threat" and fb.word == c[4]
        and fb.cause == "moves_unpriced" and fb.suffix == true
        and join(fb.ignored) == c[4],
      "H. " .. c[1] .. " (decide L" .. c[3] .. "): axis threat, word " .. c[4]
        .. ", ignored {" .. c[4] .. "} (got " .. tostring(fb and fb.axis) .. "/" .. tostring(fb and fb.word)
        .. "/ignored={" .. join(fb and fb.ignored) .. "})")
  end
  -- At 20-24 the two become Threat zeros: the authority answers with the tail.
  -- t_0acffaae: Expertise now ANSWERS too — it is priced on the threat axis,
  -- and dropThreatPriced removes it from the survival tail (Tank.lua's
  -- UNMEASURED_ORDER still names it for the survival axis; the tail
  -- auto-corrects), so ignored = {} and there is NO tail.
  do
    local tok, clause, det, fb = TA.decide({ Expertise = 5 }, {}, specFor("dungeon", 48, "balanced"), totalsAt(48), "Shoulder")
    check(tok == "NOT_UPGRADE" and clause == "about even (survival +0.0% · threat +6.5%)" and fb == nil,
      "H. Expertise L48: the authority answers (priced), no fallback (got " .. fmt(tok, clause) .. ")")
    local a = type(det) == "table" and det.tankAuthority
    check(type(a) == "table" and type(a.ignored) == "table" and #a.ignored == 0
        and a.ignoredNote == nil and a.threat.pricedMove == true,
      "H. Expertise L48: dropThreatPriced removes it from the tail (ignored {}, no note) and the threat axis moved")
    check(type(clause) == "string" and clause:find("not measured for tanks", 1, true) == nil,
      "H. Expertise L48: no 'expertise not measured for tanks' tail once priced")
  end
  for _, c in ipairs({
    { "Spirit L20", { Spirit = 5 }, 20, "about even (survival +0.0% · threat +0.0%) (Spirit not measured for tanks)" },
    { "MP5 L20", { MP5 = 5 }, 20, "about even (survival +0.0% · threat +0.0%) (MP5 not measured for tanks)" },
  }) do
    local tok, clause, det, fb = TA.decide(c[2], {}, specFor("dungeon", c[3], "balanced"), totalsAt(c[3]), "Shoulder")
    check(tok == "NOT_UPGRADE" and clause == c[4] and fb == nil,
      "H. " .. c[1] .. ": the authority answers (got " .. fmt(tok, clause) .. ")")
  end
  -- evaluate level: the ladder reason + the exact A3 sentence.
  local function fallbackEval(label, cand, eq, lv, wantWord, wantLabel, wantReason)
    local s = specFor("dungeon", lv, "balanced")
    local tot = totalsAt(lv)
    local bv, br = control(cand, eq, s, "Shoulder", tot)
    local v, r, d = evalPair(cand, eq, s, "Shoulder", tot)
    check(v == bv, "H. " .. label .. ": the ladder token is unchanged (" .. fmt(v, r) .. " vs " .. fmt(bv, br) .. ")")
    local want = wantReason or (br .. " — judged by priority — " .. wantLabel .. " not measured for tanks")
    check(r == want, "H. " .. label .. ": exact line + A3 sentence (got " .. tostring(r) .. ")")
    local f = type(d) == "table" and d.tankFallback
    check(type(f) == "table" and f.axis == "threat" and f.word == wantWord
        and f.cause == "moves_unpriced" and f.suffix == true and join(f.ignored) == wantWord,
      "H. " .. label .. ": d.tankFallback axis threat, word " .. wantWord .. ", ignored {" .. wantWord .. "} (got "
        .. tostring(f and f.axis) .. "/" .. tostring(f and f.word) .. "/" .. join(f and f.ignored) .. ")")
    check(type(d) == "table" and d.tankAuthority == nil, "H. " .. label .. ": no authority answer")
  end
  local PROT_CAVEAT = " — Maxroll (Dec 23, 2026) collapses Protection into a single priority list; this pack keeps three posture ladders (Defensive, Balanced, Offensive)."
  fallbackEval("Haste", HASTE5, PLAIN, 48, "Haste", "haste",
    "decided by Haste [Protection (talents)]" .. PROT_CAVEAT .. " — judged by priority — haste not measured for tanks")
  fallbackEval("ExpertiseRating", EXP5, PLAIN, 48, "ExpertiseRating", "expertise rating",
    "decided by Expertise (cap status unknown) [Protection (talents)]" .. PROT_CAVEAT .. " — judged by priority — expertise rating not measured for tanks")
  fallbackEval("SpellPenetration", PEN5, PLAIN, 48, "SpellPenetration", "spell penetration",
    "nothing ranked moves either way [Protection (talents)]" .. PROT_CAVEAT .. " — judged by priority — spell penetration not measured for tanks")
  fallbackEval("Spirit L15", SPI5_15, PLAIN_15, 15, "Spirit", "spirit",
    "nothing ranked moves either way [Protection (talents)]" .. PROT_CAVEAT .. " — judged by priority — spirit not measured for tanks")
  -- No tail on a fallback line (the model did not judge; the ladder did).
  for _, candEq in ipairs({ { HASTE5, PLAIN }, { EXP5, PLAIN }, { PEN5, PLAIN } }) do
    local _, r = evalPair(candEq[1], candEq[2], spec, "Shoulder", T48)
    check(r:find("not measured for tanks)", 1, true) == nil,
      "H. no parenthesised tail on a fallback line (got " .. tostring(r):sub(-80) .. ")")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- I. DATA CONTRACT (S5-AC8)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local T48 = totalsAt(48)
  local spec = specFor("dungeon", 48, "balanced")
  -- ignored present iff mode.unmeasured (proved in C); here the shapes.
  local _, _, d = evalPair(INT5, PLAIN, spec, "Shoulder", T48)
  local a = d and d.tankAuthority
  check(type(a) == "table" and type(a.ignored) == "table" and #a.ignored == 0
      and a.ignoredNote == nil,
    "I. Intellect (threat-priced): ignored = {}, ignoredNote nil")
  local _, _, dsp = evalPair(SPI5, PLAIN, spec, "Shoulder", T48)
  local asp = dsp and dsp.tankAuthority
  check(type(asp) == "table" and type(asp.ignored) == "table" and asp.ignored[1] == "Spirit"
      and #asp.ignored == 1 and asp.ignoredNote == "Spirit not measured for tanks",
    "I. d.tankAuthority.ignored = {Spirit}, ignoredNote exact")
  local _, _, d0 = evalPair(STA15, STA5, spec, "Shoulder", T48)
  local a0 = d0 and d0.tankAuthority
  check(type(a0) == "table" and type(a0.ignored) == "table" and #a0.ignored == 0 and a0.ignoredNote == nil,
    "I. no ignored words: ignored = {} and ignoredNote = nil")
  check(d0.tankFallback == nil and d.tankFallback == nil, "I. d.tankFallback absent on a pair that answers")
  -- canonical order over the KEPT words: Spirit before MP5 (not alphabetical
  -- MP5, Spirit); Intellect and Hit are threat-priced and never in the list.
  local _, _, di = TA.decide({ MP5 = 5, Spirit = 5 }, {}, spec, T48, "Shoulder")
  local ai = di and di.tankAuthority
  check(type(ai) == "table" and join(ai.ignored) == "Spirit,MP5"
      and ai.ignoredNote == "Spirit, MP5 not measured for tanks",
    "I. canonical order Spirit, MP5 (got " .. tostring(ai and join(ai.ignored)) .. ")")
  local _, _, dhi = TA.decide({ Hit = 5, Intellect = 5 }, {}, spec, T48, "Shoulder")
  local ahi = dhi and dhi.tankAuthority
  check(type(ahi) == "table" and type(ahi.ignored) == "table" and #ahi.ignored == 0
      and ahi.ignoredNote == nil,
    "I. Intellect + Hit (both threat-priced): ignored {} and ignoredNote nil (got "
      .. tostring(ahi and join(ahi.ignored)) .. ")")
  -- fallback record: ignored present on a Threat-refused fallback, a weapon
  -- fallback and a structural fallback.
  local _, _, _, fth = TA.decide({ Haste = 5 }, {}, spec, T48, "Shoulder")
  check(type(fth) == "table" and join(fth.ignored) == "Haste", "I. fallback.ignored = {Haste}")
  local _, _, _, fwp = TA.decide({ WeaponDps = 5 }, {}, spec, T48, "Shoulder")
  check(type(fwp) == "table" and type(fwp.ignored) == "table" and #fwp.ignored == 0,
    "I. weapon fallback.ignored = {}")
  local _, _, _, fnm = TA.decide({ Stamina = 5 }, { Stamina = 5 }, spec, T48, "Shoulder")
  check(type(fnm) == "table" and fnm.cause == "moves_nothing" and type(fnm.ignored) == "table" and #fnm.ignored == 0,
    "I. moves_nothing fallback.ignored = {}")
  -- field sets: no other field added or removed on d.tankAuthority / d.tankFallback.
  local function keySet(t)
    local ks = {}
    for k in pairs(t or {}) do ks[#ks + 1] = k end
    table.sort(ks)
    return table.concat(ks, ",")
  end
  check(keySet(asp) == "bracket,context,ignored,ignoredNote,level,posture,source,survival,threat,upgrade,verdict,weightsKey",
    "I. d.tankAuthority field set = S2 §3.6 + ignored + ignoredNote (got " .. keySet(asp) .. ")")
  check(keySet(fth) == "axis,cause,ignored,posture,suffix,why,word",
    "I. d.tankFallback field set = S2 + ignored (got " .. keySet(fth) .. ")")
  -- out-of-scope specs never carry the records (also proved armed-vs-control in C).
  local _, _, wo = evalPair(INT5, PLAIN, otherSpec("WARRIOR", "arms", 48, "melee", "DAMAGER"), "Shoulder", T48)
  check(type(wo) ~= "table" or (wo.tankAuthority == nil and wo.tankFallback == nil),
    "I. WARRIOR arms detail carries no tankAuthority / tankFallback")
  -- Card t_48df0c04: WARRIOR prot is owned now — the same fixture (totals.tank,
  -- no threat snapshot) records the structural fallback on the detail.
  local _, _, wprot = evalPair(INT5, PLAIN, otherSpec("WARRIOR", "prot", 48, "melee", "TANK"), "Shoulder", T48)
  check(type(wprot) == "table" and wprot.tankAuthority == nil and type(wprot.tankFallback) == "table"
      and wprot.tankFallback.cause == "incomplete_totals",
    "I. WARRIOR prot detail carries d.tankFallback incomplete_totals (owned, no threat snapshot)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- J. NO SILENT JUDGING (S5-AC9)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local T48 = totalsAt(48)
  local spec = specFor("dungeon", 48, "balanced")
  -- Every authority answer with #ignored > 0, across decide and evaluate, must
  -- end its stored reason, its tooltip headline and the Upgrades row text with
  -- the tail EXACTLY ONCE.
  local answered = 0
  local function sweep(label, tok, clause, note, ignoredList)
    if tok == nil or type(clause) ~= "string" or type(note) ~= "string" or #ignoredList == 0 then return end
    answered = answered + 1
    local tail = " (" .. note .. ")"
    check(endsWith(clause, tail), "J. " .. label .. ": the stored reason ends with the tail (got " .. clause .. ")")
    check(countOf(clause, "not measured for tanks") == 1,
      "J. " .. label .. ": the tail appears exactly once in the reason (got " .. countOf(clause, "not measured for tanks") .. ")")
    local word = tok == "UPGRADE" and "Upgrade" or "Not an upgrade"
    local row = { verdict = tok, reason = clause }
    local head, lines = tooltipHead(tok, clause)
    check(head == word .. " — " .. clause, "J. " .. label .. ": the tooltip headline is <word> — <reason> (got " .. head .. ")")
    check(endsWith(head, tail) and countOf(head, "not measured for tanks") == 1,
      "J. " .. label .. ": the tooltip headline ends with the tail, once")
    local all = {}
    for _, l in ipairs(lines or {}) do all[#all + 1] = plain(type(l) == "table" and l.text or l) end
    check(countOf(table.concat(all, "\n"), "not measured for tanks") == 1,
      "J. " .. label .. ": the tooltip carries the tail exactly once")
    check(UI.wordFor(row) == word, "J. " .. label .. ": the pill word is " .. word)
    local dr = UI.displayReason(row)
    check(endsWith(dr, tail) and countOf(dr, "not measured for tanks") == 1,
      "J. " .. label .. ": the Upgrades row text (displayReason) ends with the tail, once (got " .. tostring(dr) .. ")")
    local rt, rt2 = UI.rowText(row)
    check(rt == nil and rt2 == nil, "J. " .. label .. ": TOOLTIP_UI.rowText(row) is nil, nil (the tab falls back to displayReason)")
  end
  -- decide-level sweep
  local decides = {
    { "owner pair leveling", WALL, PROPHET, specFor("leveling", 49, "balanced"), ownerTotals(false) },
    { "owner pair dungeon", WALL, PROPHET, specFor("dungeon", 49, "balanced"), ownerTotals(false) },
    { "Intellect (no tail)", { Intellect = 5 }, {}, spec, T48 },
    { "Spirit", { Spirit = 5 }, {}, spec, T48 },
    { "MP5", { MP5 = 5 }, {}, spec, T48 },
    { "Hit (no tail)", { Hit = 10 }, {}, spec, T48 },
    { "Hit threat-first (no tail)", { Hit = 10 }, {}, specFor("dungeon", 48, "threat-first"), T48 },
    { "Crit (no tail)", { Crit = 10 }, {}, spec, T48 },
    { "HP5 (priced, no tail)", { HP5 = 5 }, {}, spec, T48 },
    { "FireResistance", { FireResistance = 5 }, {}, spec, T48 },
    { "Intellect + Hit (no tail)", { Intellect = 5, Hit = 5 }, {}, spec, T48 },
    { "Spirit + MP5", { Spirit = 5, MP5 = 5 }, {}, spec, T48 },
    { "Intellect + Spirit", { Intellect = 5, Spirit = 5 }, {}, spec, T48 },
    { "Hit + HP5 (no tail)", { Hit = 10, HP5 = 5 }, {}, spec, T48 },
    { "Crit + MP5", { Crit = 10, MP5 = 5 }, {}, spec, T48 },
  }
  for _, c in ipairs(decides) do
    local tok, clause, det = TA.decide(c[2], c[3], c[4], c[5], "Shoulder")
    local a = type(det) == "table" and det.tankAuthority
    sweep(c[1], tok, clause, a and a.ignoredNote, a and a.ignored or {})
  end
  -- evaluate-level sweep: the real tooltip fixtures with ignored words.
  local evals = {
    { "evaluate Intellect (no tail)", INT5, PLAIN, spec, "Shoulder", T48 },
    { "evaluate Hit (no tail)", HIT10, PLAIN, spec, "Shoulder", T48 },
    { "evaluate Crit (no tail)", CRIT1, PLAIN, spec, "Shoulder", T48 },
    { "evaluate Spirit", SPI5, PLAIN, spec, "Shoulder", T48 },
    { "evaluate +5 Int +5 Spi", SPI_INT, PLAIN, spec, "Shoulder", T48 },
    { "evaluate +15 Sta +5 Spi", STA15_SPI, STA5, spec, "Shoulder", T48 },
    { "evaluate P3", { "P3 A", "Plate", "400 Armor", "+10 Stamina", "+5 Intellect" },
      { "P3 B", "Plate", "400 Armor", "+5 Stamina" }, spec, "Shoulder", T48 },
    { "evaluate Mantle dungeon", KHAN, PADS, spec, "Shoulder", T48 },
    { "evaluate Cape dungeon", CAPE, CLOAK, spec, "Back", T48 },
  }
  for _, c in ipairs(evals) do
    local tok, clause, d = evalPair(c[2], c[3], c[4], c[5], c[6])
    local a = type(d) == "table" and d.tankAuthority
    sweep(c[1], tok, clause, a and a.ignoredNote, a and a.ignored or {})
  end
  check(answered >= 11, "J. the sweep covered at least 11 ignored answers after HP5 pricing (got " .. answered .. ")")

  -- The pair fold alt line carries it (through the real quest-fold path).
  local function link(id, name) return ("|cffffffff|Hitem:%d:0:0:0:0:0:0:0|h[%s]|h|r"):format(id, name) end
  local REW_L = link(9501, "Questing Band of Spirit")
  local W1_L = link(9502, "Worn Band of Stamina")
  local W2_L = link(9503, "Worn Band of Strength")
  local LINES = {
    [REW_L] = { "Questing Band of Spirit", "Soulbound", "Finger", "+5 Spirit" },
    [W1_L] = { "Worn Band of Stamina", "Soulbound", "Finger", "+6 Stamina" },
    [W2_L] = { "Worn Band of Strength", "Soulbound", "Finger", "+6 Strength" },
  }
  local savedInstant, savedInfo, savedTip = C_Item.GetItemInfoInstant, C_Item.GetItemInfo, C_TooltipInfo
  C_Item.GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_FINGER", 0, 14, 4 end
  C_Item.GetItemInfo = function(l)
    local lines = LINES[l]
    if not lines then return nil end
    return lines[1], l, 3, 48, 1, "Armor", "Misc", 1, "INVTYPE_FINGER", nil, 500
  end
  C_TooltipInfo = { GetHyperlink = function(l)
    local lines = LINES[l]
    if lines == nil then return nil end
    return { lines = lines }
  end }
  local savedTotals = CA._totals
  CA._totals = function()
    local copy = {}
    for k, v in pairs(T48) do copy[k] = v end
    return copy
  end
  local vq, rq, qrow = CA._judgeQuestReward(REW_L, "INVTYPE_FINGER", 9501, spec,
    { [11] = W2_L, [12] = W1_L }, spec, nil, nil)
  CA._totals = savedTotals
  C_Item.GetItemInfoInstant, C_Item.GetItemInfo, C_TooltipInfo = savedInstant, savedInfo, savedTip
  check(vq == "NOT_UPGRADE" and endsWith(rq, " (Spirit not measured for tanks)"),
    "J. fold: the quest judgement carries the tail (got " .. fmt(vq, rq) .. ")")
  check(type(qrow) == "table" and type(qrow.pairAlt) == "table"
      and endsWith(qrow.pairAlt.reason, " (Spirit not measured for tanks)"),
    "J. fold: the alt record's reason carries the tail")
  -- T-05 (pairFoldJudgements Authority-margin tie-break): W2_L (+6 Strength,
  -- 0.0% survival loss) strictly beats W1_L (+6 Stamina, -3.1% survival loss)
  -- on TankAuthority margin, so W1_L (Worn Band of Stamina) is now the pairAlt.
  local altLine = nil
  for _, l in ipairs(CA.tooltipLines(qrow) or {}) do
    local text = plain(type(l) == "table" and l.text or l)
    if text:find(" vs Worn Band of Stamina", 1, true) then altLine = text end
  end
  check(altLine ~= nil
      and altLine == "Not an upgrade vs Worn Band of Stamina — net loss (survival -3.1% · threat +0.0%)"
        .. " (Spirit not measured for tanks) — +5 Spi, -6 Sta",
    "J. fold: the alt line carries the clause + tail (got " .. tostring(altLine) .. ")")
  check(altLine ~= nil and countOf(altLine, "not measured for tanks") == 1,
    "J. fold: the alt line carries the tail exactly once")

  -- withIgnored: the client-key suffix comes AFTER the tail.
  local function wrap(raw)
    local words, _, unmapped = V.apiStats(raw)
    return { words = words, unmapped = unmapped }
  end
  local apiM = { candidate = wrap({ ITEM_MOD_STAMINA_SHORT = 10, RESISTANCE2_NAME = 15 }),
    worn = wrap({ ITEM_MOD_STAMINA_SHORT = 5 }) }
  local vif, rif, dif = evalPair({ "T", "Plate", "400 Armor", "+10 Stamina", "+5 Spirit" },
    { "E", "Plate", "400 Armor", "+5 Stamina" }, spec, "Shoulder", T48, apiM)
  check(vif == "UPGRADE"
      and rif == "survival +2.6% · threat +0.0% (about even) (Spirit not measured for tanks)"
        .. " (ignored: Fire Resistance, not verified)",
    "J. withIgnored: the tail comes BEFORE the client-key suffix (got " .. tostring(rif) .. ")")
  check(type(dif) == "table" and type(dif.tankAuthority) == "table" and dif.tankAuthority.ignoredNote
      == "Spirit not measured for tanks" and type(dif.unverifiedIgnored) == "table"
      and dif.unverifiedIgnored[1] == "Fire Resistance",
    "J. withIgnored: detail carries both the ignoredNote and unverifiedIgnored")
  local headW = tooltipHead(vif, rif)
  check(endsWith(rif, " (ignored: Fire Resistance, not verified)") and countOf(rif, "not measured for tanks") == 1,
    "J. withIgnored: the tail appears exactly once on the line")
  local _ = headW
end

-- ═══════════════════════════════════════════════════════════════════════════
-- K. EVERY CLAUSE SHAPE CARRIES THE TAIL (S5-AC10, design §4.2)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local T48 = totalsAt(48)
  local spec = specFor("dungeon", 48, "balanced")
  local function lineOf(tok, clause) return tooltipHead(tok, clause) end

  -- Tail honesty (t_34331b91): the clause grammar is unchanged; the tail is
  -- appended only when a kept (non-threat-priced) ignored word remains. The
  -- nine design §4.2 rows keep their exact fixtures and clauses; the
  -- Intellect/Hit rows now carry NO tail, and the companion rows below put a
  -- kept word (Spirit / MP5) on the same shapes so the tail still pins every
  -- clause arm.
  local withTailRows, noTailRows = {}, {}

  -- 1. upgrade, survival positive, threat positive (the owner's pair, leveling)
  local t1, c1 = TA.decide(WALL, PROPHET, specFor("leveling", 49, "balanced"), ownerTotals(false), "off hand")
  check(lineOf(t1, c1) == "Upgrade — survival +2.0% · damage/threat +0.9% (Spirit, MP5 not measured for tanks)",
    "K. row 1 (upgrade, survival+, threat+): " .. tostring(lineOf(t1, c1)))
  withTailRows[#withTailRows + 1] = c1

  -- 2. upgrade, survival positive, threat neutral (about even) — Intellect is
  -- threat-priced: dropped from the tail.
  local t2, c2 = TA.decide({ Stamina = 10, Intellect = 5 }, { Stamina = 5 }, spec, T48, "Shoulder")
  check(lineOf(t2, c2) == "Upgrade — survival +2.6% · threat +0.0% (about even)",
    "K. row 2 (upgrade, threat neutral): " .. tostring(lineOf(t2, c2)))
  noTailRows[#noTailRows + 1] = c2

  -- 3. upgrade, survival-first with a decisive threat loss (costs)
  local t3, c3 = TA.decide({ Stamina = 15, Intellect = 5 }, { SpellDamage = 20 },
    specFor("dungeon", 48, "survival-first"), T48, "Shoulder")
  check(lineOf(t3, c3) == "Upgrade — survival +7.4% · costs threat (-1.7%)",
    "K. row 3 (upgrade, survival-first costs threat): " .. tostring(lineOf(t3, c3)))
  noTailRows[#noTailRows + 1] = c3

  -- 4. upgrade, threat-first promotion, survival neutral — Hit-only: no tail.
  -- t_0acffaae re-pin: Hit threat +0.9% (was +0.8%).
  local t4, c4 = TA.decide({ Hit = 10 }, {}, specFor("dungeon", 48, "threat-first"), T48, "Shoulder")
  check(lineOf(t4, c4) == "Upgrade — threat +0.9% · survival about even (+0.0%)",
    "K. row 4 (threat-first promotion, survival neutral): " .. tostring(lineOf(t4, c4)))
  noTailRows[#noTailRows + 1] = c4

  -- 5. upgrade, threat-first promotion, survival positive: the gate has no
  -- separate arm (it emits row 1's clause); the tail still lands at the end.
  local g5 = TH.postureVerdict("threat-first", { margin = 0.073, band = 0.0005 },
    { margin = 0.010, band = 0.0005 }, "dungeon")
  check(g5.upgrade == true and g5.reason == "Upgrade — survival +7.3% · threat +1.0%",
    "K. row 5: the gate's threat-first sPos arm emits row 1's clause (got " .. tostring(g5.reason) .. ")")
  local t5, c5 = TA.decide(WALL, PROPHET, specFor("leveling", 49, "threat-first"), ownerTotals(false), "off hand")
  check(lineOf(t5, c5) == "Upgrade — survival +2.0% · damage/threat +0.9% (Spirit, MP5 not measured for tanks)",
    "K. row 5 (owner pair under threat-first): row 1 clause + tail")
  withTailRows[#withTailRows + 1] = c5

  -- 6. not upgrade, better on survival, costs threat
  local t6, c6 = TA.decide({ Stamina = 15, Intellect = 5 }, { SpellDamage = 20 }, spec, T48, "Shoulder")
  check(lineOf(t6, c6) == "Not an upgrade — better on survival (+7.4%), costs threat (-1.7%)",
    "K. row 6 (not upgrade, better on survival, costs threat): " .. tostring(lineOf(t6, c6)))
  noTailRows[#noTailRows + 1] = c6

  -- 7. not upgrade, better on threat, costs survival (threat-first)
  local t7, c7 = TA.decide({ Hit = 10 }, { Stamina = 10 }, specFor("dungeon", 48, "threat-first"), T48, "Shoulder")
  check(lineOf(t7, c7) == "Not an upgrade — better on threat (+0.9%), costs survival (-5.2%)",
    "K. row 7 (not upgrade, better on threat, costs survival): " .. tostring(lineOf(t7, c7)))
  noTailRows[#noTailRows + 1] = c7

  -- 8. not upgrade, net loss (the owner's pair, reverse)
  local t8, c8 = TA.decide(PROPHET, WALL, specFor("leveling", 49, "balanced"), ownerTotals(false), "off hand")
  check(lineOf(t8, c8) == "Not an upgrade — net loss (survival -2.0% · damage/threat -0.9%) (Spirit, MP5 not measured for tanks)",
    "K. row 8 (not upgrade, net loss): " .. tostring(lineOf(t8, c8)))
  withTailRows[#withTailRows + 1] = c8

  -- 9. not upgrade, about even
  local t9, c9 = TA.decide({ Spirit = 5 }, {}, spec, T48, "Shoulder")
  check(lineOf(t9, c9) == "Not an upgrade — about even (survival +0.0% · threat +0.0%) (Spirit not measured for tanks)",
    "K. row 9 (not upgrade, about even): " .. tostring(lineOf(t9, c9)))
  withTailRows[#withTailRows + 1] = c9

  -- Two threat-priced words on one line: neither is named — no tail.
  -- t_0acffaae re-pin: Intellect + Hit = threat +0.5% (was +0.4%).
  local t10, c10 = TA.decide({ Intellect = 5, Hit = 5 }, {}, spec, T48, "Shoulder")
  check(lineOf(t10, c10) == "Not an upgrade — about even (survival +0.0% · threat +0.5%)",
    "K. row 10 (Intellect + Hit, both threat-priced): no tail (got " .. tostring(lineOf(t10, c10)) .. ")")
  noTailRows[#noTailRows + 1] = c10

  -- Companion rows: the same clause shapes with a kept word (Spirit) in the
  -- pair — the tail attaches after the clause on every arm.
  local t2s, c2s = TA.decide({ Stamina = 10, Spirit = 5 }, { Stamina = 5 }, spec, T48, "Shoulder")
  check(lineOf(t2s, c2s) == "Upgrade — survival +2.6% · threat +0.0% (about even) (Spirit not measured for tanks)",
    "K. row 2t (upgrade, threat neutral, tail): " .. tostring(lineOf(t2s, c2s)))
  withTailRows[#withTailRows + 1] = c2s
  local t3s, c3s = TA.decide({ Stamina = 15, Spirit = 5 }, { SpellDamage = 20 },
    specFor("dungeon", 48, "survival-first"), T48, "Shoulder")
  check(lineOf(t3s, c3s) == "Upgrade — survival +7.4% · costs threat (-1.7%) (Spirit not measured for tanks)",
    "K. row 3t (upgrade, survival-first costs threat, tail): " .. tostring(lineOf(t3s, c3s)))
  withTailRows[#withTailRows + 1] = c3s
  local t4s, c4s = TA.decide({ Hit = 10, Spirit = 5 }, {}, specFor("dungeon", 48, "threat-first"), T48, "Shoulder")
  check(lineOf(t4s, c4s) == "Upgrade — threat +0.9% · survival about even (+0.0%) (Spirit not measured for tanks)",
    "K. row 4t (threat-first promotion, tail): " .. tostring(lineOf(t4s, c4s)))
  withTailRows[#withTailRows + 1] = c4s
  local t6s, c6s = TA.decide({ Stamina = 15, Spirit = 5 }, { SpellDamage = 20 }, spec, T48, "Shoulder")
  check(lineOf(t6s, c6s) == "Not an upgrade — better on survival (+7.4%), costs threat (-1.7%) (Spirit not measured for tanks)",
    "K. row 6t (not upgrade, better on survival, costs threat, tail): " .. tostring(lineOf(t6s, c6s)))
  withTailRows[#withTailRows + 1] = c6s
  local t7s, c7s = TA.decide({ Hit = 10, Spirit = 5 }, { Stamina = 10 }, specFor("dungeon", 48, "threat-first"), T48, "Shoulder")
  check(lineOf(t7s, c7s) == "Not an upgrade — better on threat (+0.9%), costs survival (-5.2%) (Spirit not measured for tanks)",
    "K. row 7t (not upgrade, better on threat, costs survival, tail): " .. tostring(lineOf(t7s, c7s)))
  withTailRows[#withTailRows + 1] = c7s
  local t10s, c10s = TA.decide({ MP5 = 5, Spirit = 5 }, {}, spec, T48, "Shoulder")
  check(lineOf(t10s, c10s) == "Not an upgrade — about even (survival +0.0% · threat +0.0%) (Spirit, MP5 not measured for tanks)",
    "K. row 10t (two kept words, canonical order Spirit, MP5): " .. tostring(lineOf(t10s, c10s)))
  withTailRows[#withTailRows + 1] = c10s
  -- Every tail-bearing row ends with its tail exactly once; every tail-less
  -- row names no ignored word at all.
  for i, c in ipairs(withTailRows) do
    check(endsWith(c, " not measured for tanks)") and countOf(c, "not measured for tanks") == 1,
      "K. tail row " .. i .. " ends with the tail exactly once")
  end
  for i, c in ipairs(noTailRows) do
    check(countOf(c, "not measured for tanks") == 0,
      "K. no-tail row " .. i .. " names no ignored word (got " .. tostring(c) .. ")")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- L. SHIPPED-PATH CONTROL AND NO UNINTENDED MOVES (S5-AC3, S5-AC12)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local T48 = totalsAt(48)
  -- Fallback pairs keep the ladder token and reason (control == armed minus
  -- the A3 sentence); priced pairs are the authority's two words.
  local fixtures = {
    { KHAN, PADS, specFor("dungeon", 48), "Shoulder", "authority" },
    { KHAN, PADS, specFor("raid", 48), "Shoulder", "authority" },
    { CAPE, CLOAK, specFor("dungeon", 48), "Back", "authority" },
    { RING, VANA, specFor("dungeon", 49), "Finger", "authority" },
    { STA15, STA5, specFor("dungeon", 48), "Shoulder", "authority" },
    { INT5, PLAIN, specFor("dungeon", 48), "Shoulder", "authority" },
    { HIT10, PLAIN, specFor("dungeon", 48), "Shoulder", "authority" },
    { CRIT1, PLAIN, specFor("dungeon", 48), "Shoulder", "authority" },
    { HASTE5, PLAIN, specFor("dungeon", 48), "Shoulder", "fallback" },
    { EXP5, PLAIN, specFor("dungeon", 48), "Shoulder", "fallback" },
    { PEN5, PLAIN, specFor("dungeon", 48), "Shoulder", "fallback" },
    { SPI5_15, PLAIN_15, specFor("dungeon", 15), "Shoulder", "fallback" },
  }
  for i, f in ipairs(fixtures) do
    local tot = totalsAt(f[3].level or 48)
    local bv, br = control(f[1], f[2], f[3], f[4], tot)
    local v, r, d = evalPair(f[1], f[2], f[3], f[4], tot)
    if f[5] == "authority" then
      check(type(d) == "table" and type(d.tankAuthority) == "table" and d.tankFallback == nil,
        "L. fixture " .. i .. ": the authority answered (" .. fmt(v, r) .. ")")
      check(v == "UPGRADE" or v == "NOT_UPGRADE", "L. fixture " .. i .. ": one of the two words (got " .. tostring(v) .. ")")
    else
      check(v == bv, "L. fixture " .. i .. ": the ladder token stands (" .. fmt(v, r) .. " vs " .. fmt(bv, br) .. ")")
      local sentence = type(r) == "string" and r:match("( — judged by priority — [%w ]+ not measured for tanks)$") or nil
      check(sentence ~= nil and r == br .. sentence,
        "L. fixture " .. i .. ": the ladder reason + the A3 sentence (got " .. tostring(r):sub(-80) .. ")")
      check(type(d) == "table" and type(d.tankFallback) == "table" and d.tankAuthority == nil,
        "L. fixture " .. i .. ": the fallback record, no authority answer")
    end
  end
  -- Verdict.tankAuthority = nil is the untouched ladder: the control run of a
  -- priced pair equals the ladder's own answer (not the authority's).
  local bv, br = control(RING, VANA, specFor("dungeon", 49), "Finger", totalsAt(49))
  check(bv == "TRADE_OFF", "L. control (tankAuthority = nil) on the ring pair is the ladder's TRADE_OFF (got " .. fmt(bv, br) .. ")")

  -- S5-AC12: the S2/S4 surfaces this card must not move.
  local n = 0
  for _ in pairs(V.WEIGHT_SCHEMA_ONLY) do n = n + 1 end
  check(V.WEIGHT_SCHEMA_ONLY.BonusArmor == true and V.WEIGHT_SCHEMA_ONLY.BlockChance == true and n == 2,
    "L. WEIGHT_SCHEMA_ONLY is still exactly BonusArmor + BlockChance")
  local tw = V.tankWeaponOrder("PALADIN", "spell", "TANK")
  check(type(tw) == "table"
      and table.concat(tw, ",") == "Strength,Agility,Stamina,Intellect,Hit,Defense,Dodge,Parry,HolyPower,SpellPower",
    "L. tankWeaponOrder is the pinned list")
  local pt, wt = V.weightsFor("PALADIN", "tank", "TANK"), V.weightsFor("WARRIOR", "tank", "TANK")
  check(type(pt) == "table" and pt.BLC == 0.5, "L. PALADIN.tank BLC is still 0.5")
  check(type(wt) == "table" and wt.BLC == 0.5, "L. WARRIOR.tank BLC is still 0.5")
  -- The gate's frozen clause grammar (Threat.lua bytes): the eight posture
  -- sentences are unchanged — sample the three the design pins verbatim.
  local function g(posture, s, sb, t, tb, ctx)
    return TH.postureVerdict(posture, { margin = s, band = sb }, { margin = t, band = tb }, ctx)
  end
  check(g("survival-first", 0.073, 0.0005, -0.018, 0.0005, "dungeon").reason
      == "Upgrade — survival +7.3% · costs threat (-1.8%)",
    "L. Threat.postureVerdict survival-first costs clause is byte-identical")
  check(g("balanced", 0.073, 0.010, -0.018, 0.010, "raid").reason
      == "Not an upgrade — better on survival (+7.3%), costs threat (-1.8%)",
    "L. Threat.postureVerdict balanced better-on-survival clause is byte-identical")
  check(g("threat-first", 0.005, 0.0005, 0.009, 0.0005, "dungeon").reason
      == "Upgrade — threat +0.9% · survival about even (+0.5%)",
    "L. Threat.postureVerdict threat-first promotion clause is byte-identical")
  -- Threat.lua and Weights.lua carry none of the S5 tail grammar.
  local tf = io.open(MODELS .. "Threat.lua", "r")
  local thSrc = tf and tf:read("*a") or ""
  if tf then tf:close() end
  check(thSrc:find("not measured for tanks", 1, true) == nil,
    "L. Threat.lua has no S5 tail grammar (zero diff)")
  -- Weights.lua untouched by S5 grammar.
  local wf = io.open(TOUCH .. "Weights.lua", "r")
  local wSrc = wf and wf:read("*a") or ""
  if wf then wf:close() end
  check(wSrc:find("not measured for tanks", 1, true) == nil,
    "L. Weights.lua has no S5 tail grammar (zero diff)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- M. TAIL HONESTY (fix card t_34331b91; Bruce review)
-- A word the THREAT axis prices leaves the ignored list: the Hit-only and
-- Crit-only (and Intellect-only) pairs answer on the threat axis with NO
-- tail; the owner pair's tail is (Spirit, MP5); words Threat refuses or
-- calls zero stay named; every recorded field agrees with the tail.
-- ═══════════════════════════════════════════════════════════════════════════
do
  local T48 = totalsAt(48)
  local spec = specFor("dungeon", 48, "balanced")
  local function noTail(clause, label)
    check(type(clause) == "string" and clause:find("not measured for tanks", 1, true) == nil,
      "M. " .. label .. ": no 'not measured for tanks' on the line (got " .. tostring(clause) .. ")")
  end
  local function hasTail(clause, tail, label)
    check(endsWith(clause, tail) and countOf(clause, "not measured for tanks") == 1,
      "M. " .. label .. ": ends with " .. tail .. " exactly once (got " .. tostring(clause) .. ")")
  end

  -- 1. Hit-only: the authority answers, the threat axis MOVES, no tail.
  -- t_0acffaae re-pin: Hit threat +0.9% (margin 0.9055%, was 0.826%).
  local tokH, clauseH, detH, fbH = TA.decide({ Hit = 10 }, {}, spec, T48, "Shoulder")
  check(tokH == "NOT_UPGRADE" and clauseH == "about even (survival +0.0% · threat +0.9%)" and fbH == nil,
    "M. Hit-only: NOT_UPGRADE | about even (survival +0.0% · threat +0.9%), no fallback (got " .. fmt(tokH, clauseH) .. ")")
  noTail(clauseH, "Hit-only")
  local aH = type(detH) == "table" and detH.tankAuthority
  check(type(aH) == "table" and near(aH.threat.margin * 100, 0.9055, 0.05)
      and near(aH.survival.margin, 0, 1e-9) and aH.threat.pricedMove == true,
    "M. Hit-only: the threat axis moves (+0.9%), survival does not (got t="
      .. tostring(aH and aH.threat.margin and aH.threat.margin * 100) .. ")")
  check(type(aH) == "table" and type(aH.ignored) == "table" and #aH.ignored == 0
      and aH.ignoredNote == nil,
    "M. Hit-only: ignored = {} and ignoredNote = nil (got {" .. join(aH and aH.ignored) .. "})")

  -- 2. Crit-only companion: threat moves, no tail.
  local tokC, clauseC, detC, fbC = TA.decide({ Crit = 10 }, {}, spec, T48, "Shoulder")
  check(tokC == "NOT_UPGRADE" and clauseC == "about even (survival +0.0% · threat +0.5%)" and fbC == nil,
    "M. Crit-only: NOT_UPGRADE | about even (survival +0.0% · threat +0.5%) (got " .. fmt(tokC, clauseC) .. ")")
  noTail(clauseC, "Crit-only")
  local aC = type(detC) == "table" and detC.tankAuthority
  check(type(aC) == "table" and near(aC.threat.margin * 100, 0.4914, 0.05)
      and aC.threat.pricedMove == true and #aC.ignored == 0 and aC.ignoredNote == nil,
    "M. Crit-only: threat moves, ignored {}, ignoredNote nil")

  -- 3. Intellect-only (the old owner tail word): dropped, no tail.
  local tokI, clauseI, detI = TA.decide({ Intellect = 5 }, {}, spec, T48, "Shoulder")
  check(tokI == "NOT_UPGRADE" and clauseI == "about even (survival +0.0% · threat +0.0%)",
    "M. Intellect-only: NOT_UPGRADE | about even (survival +0.0% · threat +0.0%), no tail (got " .. fmt(tokI, clauseI) .. ")")
  noTail(clauseI, "Intellect-only")
  local aI = type(detI) == "table" and detI.tankAuthority
  check(type(aI) == "table" and #aI.ignored == 0 and aI.ignoredNote == nil and near(aI.threat.margin * 100, 0.02, 0.05),
    "M. Intellect-only: ignored {}, ignoredNote nil, threat moved (+0.02%)")

  -- 4. The owner pair's tail: Intellect dropped, Spirit and MP5 remain.
  local tokO, clauseO, detO = TA.decide(WALL, PROPHET, specFor("leveling", 49, "balanced"), ownerTotals(false), "off hand")
  check(tokO == "UPGRADE"
      and clauseO == "survival +2.0% · damage/threat +0.9% (Spirit, MP5 not measured for tanks)",
    "M. owner pair: the shield anchor tail is (Spirit, MP5 not measured for tanks) (got " .. fmt(tokO, clauseO) .. ")")
  hasTail(clauseO, " (Spirit, MP5 not measured for tanks)", "owner pair")
  local aO = type(detO) == "table" and detO.tankAuthority
  check(type(aO) == "table" and join(aO.ignored) == "Spirit,MP5"
      and aO.ignoredNote == "Spirit, MP5 not measured for tanks",
    "M. owner pair: recorded ignored = {Spirit, MP5}, ignoredNote agrees")

  -- 5. A word Threat refuses or calls zero STAYS in the list and the tail.
  local kept = {
    { "Spirit", { Spirit = 5 }, "Spirit", 48 },
    { "MP5", { MP5 = 5 }, "MP5", 48 },
    { "FireResistance", { FireResistance = 5 }, "FireResistance", 48, "Fire Resistance" },
    { "Spirit L15 (fallback)", { Spirit = 5 }, "Spirit", 15 },
    { "MP5 L15 (fallback)", { MP5 = 5 }, "MP5", 15 },
  }
  for _, c in ipairs(kept) do
    local s2 = specFor("dungeon", c[4], "balanced")
    local tok, clause, det, fb = TA.decide(c[2], {}, s2, totalsAt(c[4]), "Shoulder")
    if c[4] >= 20 then
      check(tok ~= nil and type(det) == "table" and type(det.tankAuthority) == "table",
        "M. kept " .. c[1] .. ": the authority answers")
      local a = det.tankAuthority
      check(join(a.ignored) == c[3], "M. kept " .. c[1] .. ": still in ignored (got {" .. join(a.ignored) .. "})")
      hasTail(clause, " (" .. (c[5] or c[3]) .. " not measured for tanks)", "kept " .. c[1])
    else
      check(type(fb) == "table" and fb.cause == "moves_unpriced" and fb.word == c[3]
          and join(fb.ignored) == c[3],
        "M. kept " .. c[1] .. ": fallback.ignored still {" .. c[3] .. "} (got {" .. join(fb and fb.ignored) .. "})")
    end
  end
  -- The other Threat-refused words on a fallback record: unchanged.
  for _, c in ipairs({
    { "Haste", { Haste = 5 }, "Haste" },
    { "ExpertiseRating", { ExpertiseRating = 5 }, "ExpertiseRating" },
    { "SpellPenetration", { SpellPenetration = 5 }, "SpellPenetration" },
  }) do
    local _, _, _, fb = TA.decide(c[2], {}, spec, T48, "Shoulder")
    check(type(fb) == "table" and fb.axis == "threat" and fb.word == c[3]
        and join(fb.ignored) == c[3],
      "M. fallback " .. c[1] .. ": fallback.ignored stays {" .. c[3] .. "} (got {" .. join(fb and fb.ignored) .. "})")
  end

  -- 6. Filtered tail and recorded fields agree on a mixed pair.
  local tokM, clauseM, detM = TA.decide({ Intellect = 5, Hit = 5, Spirit = 5 }, {}, spec, T48, "Shoulder")
  local aM = type(detM) == "table" and detM.tankAuthority
  check(tokM == "NOT_UPGRADE" and clauseM == "about even (survival +0.0% · threat +0.5%) (Spirit not measured for tanks)",
    "M. Intellect + Hit + Spirit: only Spirit named (got " .. fmt(tokM, clauseM) .. ")")
  check(type(aM) == "table" and join(aM.ignored) == "Spirit"
      and aM.ignoredNote == "Spirit not measured for tanks",
    "M. Intellect + Hit + Spirit: recorded ignored = {Spirit}, ignoredNote agrees")

  -- 7. The tooltip fixture the card names: Hit at evaluate level, no tail on
  -- the full tooltip line and no fallback on the detail.
  local vH, rH, dH = evalPair(HIT10, PLAIN, spec, "Shoulder", T48)
  check(vH == "NOT_UPGRADE" and rH == "about even (survival +0.0% · threat +0.9%)",
    "M. evaluate Hit-only: the corrected line, no tail (got " .. fmt(vH, rH) .. ")")
  check(type(dH) == "table" and type(dH.tankAuthority) == "table" and dH.tankFallback == nil,
    "M. evaluate Hit-only: authority answer, no tankFallback")
  local headH = tooltipHead(vH, rH)
  check(headH == "Not an upgrade — about even (survival +0.0% · threat +0.9%)",
    "M. evaluate Hit-only: tooltip headline carries no tail (got " .. tostring(headH) .. ")")
  local vCr, rCr, dCr = evalPair(CRIT1, PLAIN, spec, "Shoulder", T48)
  check(vCr == "NOT_UPGRADE" and rCr == "about even (survival +0.0% · threat +0.7%)",
    "M. evaluate Crit-only: no tail (got " .. fmt(vCr, rCr) .. ")")
  check(type(dCr) == "table" and type(dCr.tankAuthority) == "table" and dCr.tankFallback == nil,
    "M. evaluate Crit-only: authority answer, no tankFallback")
end

print("")
if failed == 0 then
  print(("touchstone_s5_unmeasured_spec: %d check(s), 0 failed — ok"):format(checks))
else
  print(("touchstone_s5_unmeasured_spec: %d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
