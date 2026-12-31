-- touchstone_s3_holy_healer_authority_spec.lua — card t_9698ee5d (S3): the Holy
-- paladin healer authority (the Healer model as the verdict: band, 7/43/4 word
-- classes, S4 clauses, fallback, panel line).
--
-- Design: C:/Users/Player/Jia/MightiePack/hermes-laptop/2026-12-16-s3-holy-healer-
-- authority-design.md (lena, card t_80bb9ac9), §14 S3-AC1 .. S3-AC16, §15.1.
-- Director rulings on the design's flags (Mira, 2026-12-16): F1 adopted (the
-- about-even clause carries the band), F3 kept (no band_too_wide refusal), F4
-- weapons stay out, F5 haste read as percent, F6 SpellDamage + the 12 profession
-- words in the unmeasured class, F7 WandDps stays refused.
--
-- What this spec pins (design §15.1 sections A-M):
--   A. SCOPE (S3-AC1) — the owns matrix of §3, publication, nil control,
--      out-of-scope byte-identical.
--   B. WORD TABLE (S3-AC2) — the 43 words of §5.1 in order, labels, wordClass
--      matrix, the 7/43/4 tally over Verdict.KNOWN at L49, precedence.
--   C. FLAG SCOPE (S3-AC3) — 4-arg parity against the 33baa24 base snapshot
--      (14 pairs x 3 contexts = 42 cells), no `ignored` key, the flag alone is
--      a no-op, only HealerAuthority passes it (source scan over the TOC).
--   D. THE GATE (S3-AC4) — A2 arithmetic at the boundary, FLOOR = 0.005,
--      judgeState recorded never read.
--   E. OWNER ANCHORS (S3-AC6) — the 6 rows of §12.1 at decide level + the
--      evaluate-level control (today's TRADE_OFF / UPGRADE).
--   F. WORDS IN THE MARGIN (S3-AC7, S3-AC8) — §12.2's rows.
--   G. SPELLDAMAGE EXCESS (S3-AC9).
--   H. WEAPONS (S3-AC10) — slot matrix, weapon words refused, the walk, the
--      Sword-Skill glove line, d.healerFallback, the weapon seam unchanged.
--   I. FALLBACK + A3 (S3-AC11) — every cause, the sentence bytes, no tail on a
--      fallback, d.healerAuthority absent.
--   J. DATA HONESTY (S3-AC14) — H.STAMP, no client read, the totals refusals.
--   K. HOOK AND LEGACY SEAMS (S3-AC12) — suppressed for an owned spec, live for
--      a leveling no-role Holy spec.
--   L. PANEL LINE (S3-AC13) — the three forms; no tooltip gains the line.
--   M. CLAUSE SHAPES (S3-AC5) — the 9 literal lines of §7.
--   N. FOLD ALT LINE (card t_eafe4127, Vera N1) — a losing healer-authority
--      alt carries its clause and the ignored tail on the fold's alt line.
--
-- Run from the repo root: lua5.1 tests/touchstone_s3_holy_healer_authority_spec.lua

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
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return PLAYER_LEVEL end end
function UnitName(unit) if unit == "player" then return "Mightie Heal" end end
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
loadFile(MODELS .. "Healer.lua", "Healer.lua", pkg)
loadFile(MODELS .. "HealerAuthority.lua", "HealerAuthority.lua", pkg)
local CA = _G.ChestAdvisor
local V = _G.Verdict
if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end
local T = pkg.Models and pkg.Models.Tank
local TA = pkg.Models and pkg.Models.TankAuthority
local H = pkg.Models and pkg.Models.Healer
local HA = pkg.Models and pkg.Models.HealerAuthority
local UI = CA and CA.tooltipUI
check(type(CA) == "table" and type(V) == "table" and type(UI) == "table", "the shipped stack loads")
check(type(H) == "table" and type(HA) == "table" and type(TA) == "table" and type(T) == "table",
  "the models and both authorities load")
check(V.healerAuthority == HA, "the authority is published on Verdict.healerAuthority")
check(pkg.Models.HealerAuthority == HA, "the authority is published on pkg.Models.HealerAuthority")
if type(CA) ~= "table" or type(V) ~= "table" or type(H) ~= "table" or type(HA) ~= "table" then
  print(("touchstone_s3_holy_healer_authority_spec: %d checks, %d failed (cannot continue)"):format(checks, failed))
  os.exit(1)
end

-- ── Helpers and fixtures ────────────────────────────────────────────────────
local MODE = { unmeasured = true }

local function specFor(ctx, lv, over)
  local s = { class = "PALADIN", weightsKey = "holy", level = lv or 49,
    context = ctx or "dungeon", role = "spell", clientRole = "HEALER",
    profileSource = "talents", talentTree = "Holy",
    order = V.classRoleOrder("PALADIN", "spell") }
  if type(over) == "table" then
    for k, v in pairs(over) do
      -- `false` REMOVES the field (a Lua table literal cannot carry a nil
      -- value, so `{ talentTree = nil }` would silently keep the default).
      if v == false then s[k] = nil else s[k] = v end
    end
  end
  return s
end
local function otherSpec(class, key, ctx, over)
  local s = { class = class, weightsKey = key, level = 49, context = ctx or "dungeon",
    role = "spell", clientRole = "HEALER", profileSource = "talents",
    order = V.classRoleOrder(class, "spell") }
  if type(over) == "table" then
    for k, v in pairs(over) do
      if v == false then s[k] = nil else s[k] = v end
    end
  end
  return s
end
-- The owner's L49 totals (design §9): level 49, pool 2735, bonusHealing 205,
-- crit 21.9, haste 15.0 (UnitSpellHaste percent — F5), regenCasting 0,
-- Intellect 119, Spirit 95. No Spirit slope unless a leg passes one.
local function ownerTotals(over)
  local t = { level = 49, pool = 2735, bonusHealing = 205, crit = 21.9, haste = 15.0,
    regenCasting = 0, stats = { Intellect = 119, Spirit = 95 } }
  if type(over) == "table" then for k, v in pairs(over) do t[k] = v end end
  return t
end
-- The S5-canonical stat tables (§12.1).
local WALL = { Armor = 126, Block = 3, Healing = 6, SpellDamage = 11, MP5 = 3 }
local PROPHET = { Intellect = 9, Spirit = 5 }

local function decide(cand, eq, spec, tot, slot)
  return HA.decide(cand, eq, spec, tot or ownerTotals(), slot or "Off Hand")
end
local function evaluate(cand, eq, spec, slot, tot)
  return V.evaluate(cand, eq, spec, nil, slot or "Shoulder", tot or ownerTotals())
end
local function control(cand, eq, spec, slot, tot)
  local saved = V.healerAuthority
  V.healerAuthority = nil
  local bv, br, bd = V.evaluate(cand, eq, spec, nil, slot or "Shoulder", tot or ownerTotals())
  V.healerAuthority = saved
  return bv, br, bd
end
local function plain(text)
  return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- ═══════════════════════════════════════════════════════════════════════════
-- A. SCOPE (S3-AC1) — the owns matrix of §3, publication, nil control
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- S3 re-pin (card t_d3f4dc3c, design §15.2): the two paladin scalars became
  -- the five-profile ownership table; this spec pins the paladin row and the
  -- removal of the old constants (the four other healer profiles have their
  -- own spec: touchstone_s3_healer_rest_authority_spec.lua).
  check(type(HA.OWNED_KEYS) == "table" and type(HA.OWNED_KEYS.PALADIN) == "table"
    and HA.OWNED_KEYS.PALADIN.holy == true, "A. HA.OWNED_KEYS.PALADIN.holy is true")
  check(HA.SPEC_CLASS == nil and HA.SPEC_KEY == nil,
    "A. the single-class constants HA.SPEC_CLASS / HA.SPEC_KEY are removed")
  check(HA.FLOOR == 0.005, "A. HA.FLOOR is the A2 0.5% floor (got " .. tostring(HA.FLOOR) .. ")")

  local trueCases = {
    { "holy, Shoulder, dungeon", specFor("dungeon"), "Shoulder" },
    { "holy, Off Hand (the shield), dungeon", specFor("dungeon"), "Off Hand" },
    { "holy, Shoulder, raid", specFor("raid"), "Shoulder" },
    { "holy, lowercase slot word", specFor("dungeon"), "shoulder" },
    { "leveling + talentTree Holy", specFor("leveling"), "Shoulder" },
    { "leveling, no tree, /up role spell", specFor("leveling", 49, { talentTree = false, recordedRole = "spell" }), "Shoulder" },
    { "dungeon, no tree, no role", specFor("dungeon", 49, { talentTree = false }), "Shoulder" },
    { "weightsKey resolved by Verdict.weightsKeyFor", specFor("dungeon", 49, { weightsKey = false }), "Shoulder" },
  }
  for _, c in ipairs(trueCases) do
    check(HA.owns(c[2], c[3]) == true, "A. owns is true for " .. c[1]
      .. " (got " .. tostring(HA.owns(c[2], c[3])) .. ")")
  end
  local falseCases = {
    { "holy, Ranged", specFor("dungeon"), "Ranged" },
    { "holy, nil slot word", specFor("dungeon"), nil },
    { "holy, numeric slot word", specFor("dungeon"), 7 },
    { "PALADIN prot", { class = "PALADIN", weightsKey = "prot", level = 49, context = "dungeon", role = "spell", clientRole = "TANK", talentTree = "Protection" }, "Shoulder" },
    { "PALADIN ret", specFor("dungeon", 49, { weightsKey = "ret", talentTree = "Retribution" }), "Shoulder" },
    { "PALADIN holy_offensive (no such key)", specFor("dungeon", 49, { weightsKey = "holy_offensive" }), "Shoulder" },
    { "PRIEST shadow", otherSpec("PRIEST", "shadow", "dungeon", { talentTree = "Shadow" }), "Shoulder" },
    { "SHAMAN elemental", otherSpec("SHAMAN", "elemental", "dungeon", { talentTree = "Elemental" }), "Shoulder" },
    { "DRUID balance", otherSpec("DRUID", "balance", "dungeon", { talentTree = "Balance" }), "Shoulder" },
    { "WARRIOR arms", otherSpec("WARRIOR", "arms", "dungeon", { talentTree = "Arms" }), "Shoulder" },
    { "leveling, no tree, no role", specFor("leveling", 49, { talentTree = false }), "Shoulder" },
    { "leveling, no tree, /up role melee", specFor("leveling", 49, { talentTree = false, recordedRole = "melee" }), "Shoulder" },
    { "nil spec", nil, "Shoulder" },
    { "non-table spec", "PALADIN", "Shoulder" },
  }
  for _, c in ipairs(falseCases) do
    check(HA.owns(c[2], c[3]) == false, "A. owns is false for " .. c[1]
      .. " (got " .. tostring(HA.owns(c[2], c[3])) .. ")")
  end
  local savedLegacy = V.LEGACY_ORDER_DECIDES
  V.LEGACY_ORDER_DECIDES = true
  check(HA.owns(specFor("dungeon"), "Shoulder") == false,
    "A. owns is false while Verdict.LEGACY_ORDER_DECIDES is true")
  V.LEGACY_ORDER_DECIDES = savedLegacy
  check(HA.owns(specFor("dungeon"), "Shoulder") == true,
    "A. owns reads LEGACY_ORDER_DECIDES at call time (true again after restore)")

  -- decide declines a slot it does not own (Ranged stays out of scope): all four returns nil.
  local t, r, d, fb = decide(WALL, PROPHET, specFor("dungeon"), ownerTotals(), "Ranged")
  check(t == nil and r == nil and d == nil and fb == nil,
    "A. decide declines a Ranged pair (all four returns nil)")

  -- The published hook is read at CALL time: `Verdict.healerAuthority = nil`
  -- is the control run (ladder + the legacy healer seams, as at 33baa24).
  local WALL_L = { "Wall of Water", "Binds when picked up", "Off Hand", "Shield", "126 Armor",
    "+3 Block", "Equip: Increases healing done by up to 6 and damage done by up to 11 for all magical spells and effects." }
  local PROPHET_L = { "British Shield of the Prophet", "Binds when picked up", "Off Hand", "Shield",
    "196 Armor", "+9 Intellect", "+5 Spirit" }
  local sDun = specFor("dungeon")
  local cv, cr = control(WALL_L, PROPHET_L, sDun, "Off Hand")
  check(cv == "TRADE_OFF", "A. control (authority nil): Wall vs Prophet is today's TRADE_OFF (got " .. fmt(cv, cr) .. ")")
  local cv2, cr2 = control(PROPHET_L, WALL_L, sDun, "Off Hand")
  check(cv2 == "UPGRADE", "A. control (authority nil): Prophet vs Wall is today's UPGRADE (got " .. fmt(cv2, cr2) .. ")")

  -- Out of scope is byte-identical armed vs control, with no authority record.
  local function identical(label, cand, eq, spec, slot, tot)
    local bv, br, bd = control(cand, eq, spec, slot, tot)
    local av, ar, ad = evaluate(cand, eq, spec, slot, tot)
    check(bv == av and br == ar,
      "A. " .. label .. ": byte-identical to the control (" .. fmt(bv, br) .. " vs " .. fmt(av, ar) .. ")")
    check(type(ad) ~= "table" or (ad.healerAuthority == nil and ad.healerFallback == nil),
      "A. " .. label .. ": no healer authority record on the detail")
    return av, ar
  end
  local HEAL10 = { "Test Shoulder", "Plate", "400 Armor", "Equip: Increases healing done by up to 10 and damage done by up to 5 for all magical spells and effects." }
  local PLAIN = { "Test Shoulder B", "Plate", "400 Armor" }
  identical("PALADIN prot", HEAL10, PLAIN,
    specFor("dungeon", 49, { weightsKey = "prot", clientRole = "TANK", talentTree = "Protection" }))
  identical("PALADIN ret", HEAL10, PLAIN, specFor("dungeon", 49, { weightsKey = "ret", talentTree = "Retribution" }))
  -- S3 re-pin (card t_d3f4dc3c, design §15.2): PRIEST holy and SHAMAN resto
  -- are owned profiles now (their rows live in the healer-rest spec); the
  -- out-of-scope list here is the off-spec keys of the healer classes.
  identical("PRIEST shadow", HEAL10, PLAIN, otherSpec("PRIEST", "shadow", "dungeon", { talentTree = "Shadow" }))
  identical("SHAMAN elemental", HEAL10, PLAIN, otherSpec("SHAMAN", "elemental", "dungeon", { talentTree = "Elemental" }))
  identical("DRUID balance", HEAL10, PLAIN, otherSpec("DRUID", "balance", "dungeon", { talentTree = "Balance" }))
  identical("leveling no-role Holy paladin", HEAL10, PLAIN, specFor("leveling", 49, { talentTree = false }))
  identical("PALADIN holy Ranged", HEAL10, PLAIN, specFor("dungeon"), "Ranged")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- B. THE WORD TABLE (S3-AC2)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local ORDER = {
    "Armor", "Stamina", "Strength", "Agility",
    "Block", "BlockChance", "BonusArmor", "Defense", "Dodge", "Parry",
    "Hit", "HP5", "Expertise", "ExpertiseRating", "SpellPenetration",
    "SpellDamage",
    "HolyPower", "FirePower", "FrostPower", "ShadowPower", "NaturePower", "ArcanePower",
    "AttackPower", "RangedAttackPower", "FeralAttackPower",
    "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance",
    "ShadowResistance", "ArcaneResistance",
    "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid", "Enchanting",
    "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring", "Engineering",
  }
  local LABELS = {
    "Armor", "Stamina", "Strength", "Agility",
    "Block", "Block Chance", "Bonus Armor", "Defense", "Dodge", "Parry",
    "Hit", "HP5", "Expertise", "Expertise Rating", "Spell Penetration",
    "Spell Damage",
    "Holy Power", "Fire Power", "Frost Power", "Shadow Power", "Nature Power", "Arcane Power",
    "Attack Power", "RangedAttackPower", "Feral AP",
    "Holy Resistance", "Fire Resistance", "Nature Resistance", "Frost Resistance",
    "Shadow Resistance", "Arcane Resistance",
    "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid", "Enchanting",
    "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring", "Engineering",
  }
  local PRICED = { "Healing", "SpellPower", "Intellect", "Crit", "Haste", "MP5", "Spirit" }
  local WEAPON = { "WeaponDps", "WeaponSpeed", "WeaponSkill", "WandDps" }

  check(#ORDER == 43, "B. the design §5.1 list has 43 words (got " .. #ORDER .. ")")
  local actual = type(H.UNMEASURED_ORDER) == "table" and H.UNMEASURED_ORDER or {}
  check(#actual == 43, "B. H.UNMEASURED_ORDER has 43 words (got " .. #actual .. ")")
  check(join(actual) == join(ORDER), "B. H.UNMEASURED_ORDER order is §5.1's canonical order")
  check(type(H.UNMEASURED) == "table" and countKeys(H.UNMEASURED) == 43,
    "B. H.UNMEASURED is a 43-key set (got " .. countKeys(H.UNMEASURED) .. ")")
  for i, w in ipairs(ORDER) do
    check(H.UNMEASURED[w] == true, "B. H.UNMEASURED[" .. w .. "] is true")
    check(H.wordClass(w) == "refused", "B. wordClass(" .. w .. ") without the flag is refused (got "
      .. tostring(H.wordClass(w)) .. ")")
    check(H.wordClass(w, MODE) == "unmeasured", "B. wordClass(" .. w .. ", mode) is unmeasured (got "
      .. tostring(H.wordClass(w, MODE)) .. ")")
    check(H.wordClass(w, {}) == "refused", "B. wordClass(" .. w .. ", {}) is refused")
    check(V.orderStatLabel(w) == LABELS[i], "B. tail label for " .. w .. " is " .. LABELS[i]
      .. " (got " .. tostring(V.orderStatLabel(w)) .. ")")
  end
  for _, w in ipairs(PRICED) do
    check(H.wordClass(w) == "priced", "B. wordClass(" .. w .. ") is priced (got " .. tostring(H.wordClass(w)) .. ")")
    check(H.wordClass(w, MODE) == "priced", "B. PRECEDENCE: " .. w .. " stays priced under the flag (got "
      .. tostring(H.wordClass(w, MODE)) .. ")")
    check(H.UNMEASURED[w] == nil, "B. " .. w .. " is not on the unmeasured list")
  end
  for _, w in ipairs(WEAPON) do
    check(H.wordClass(w) == "refused", "B. " .. w .. " is refused (got " .. tostring(H.wordClass(w)) .. ")")
    check(H.wordClass(w, MODE) == "refused", "B. " .. w .. " stays refused under the flag (got "
      .. tostring(H.wordClass(w, MODE)) .. ")")
    check(H.UNMEASURED[w] == nil, "B. " .. w .. " is not on the unmeasured list")
  end
  check(H.wordClass("Xyz", MODE) == "refused", "B. an unknown word is refused under the flag")
  check(H.wordClass(nil, MODE) == "refused", "B. nil is refused under the flag")
  check(H.wordClass(42, MODE) == "refused", "B. a non-string is refused under the flag")

  -- The tally over Verdict.KNOWN at L49 (read from the shipped source: it is a
  -- file-local table there): priced 7 / unmeasured 43 / refused 4 / none left.
  local function knownWords()
    local f = io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r")
    local text = f and f:read("*a") or ""
    if f then f:close() end
    local i = text:find("local KNOWN = {", 1, true)
    local j = i and text:find("\n}", i, true)
    if not i or not j then return {} end
    local out = {}
    for line in text:sub(i, j):gmatch("[^\r\n]+") do
      if not line:match("^%s*%-%-") then
        local w = line:match('%["([%w]+)"%s*%]%s*=%s*true')
        if w then out[#out + 1] = w end
      end
    end
    return out
  end
  local known = knownWords()
  check(#known == 54, "B. Verdict.KNOWN is the 54-word list (got " .. #known .. ")")
  local tally = { priced = 0, unmeasured = 0, refused = 0 }
  local tallyNoFlag = { priced = 0, unmeasured = 0, refused = 0 }
  for _, w in ipairs(known) do
    local c = H.wordClass(w, MODE)
    tally[c or "refused"] = (tally[c or "refused"] or 0) + 1
    local c2 = H.wordClass(w) or "refused"
    tallyNoFlag[c2] = (tallyNoFlag[c2] or 0) + 1
  end
  check(tally.priced == 7 and tally.unmeasured == 43 and tally.refused == 4,
    "B. over KNOWN under the flag: 7 priced / 43 unmeasured / 4 refused (got "
      .. tally.priced .. "/" .. tally.unmeasured .. "/" .. tally.refused .. ")")
  check(tallyNoFlag.priced == 7 and tallyNoFlag.unmeasured == 0 and tallyNoFlag.refused == 47,
    "B. over KNOWN without the flag: 7 priced / 0 unmeasured / 47 refused (got "
      .. tallyNoFlag.priced .. "/" .. tallyNoFlag.unmeasured .. "/" .. tallyNoFlag.refused .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- C. FLAG SCOPE / SHIPPED PATH BYTE-IDENTICAL (S3-AC3)
-- ═══════════════════════════════════════════════════════════════════════════
-- The 4-argument `H.judge` was run on the 33baa24 base tree for the 14 control
-- pairs x 3 contexts = 42 cells and recorded here verbatim: state | margin% |
-- band% | bandSource | driving | context, or `nil | cause | why` for a refusal.
-- The cell format is what this spec recomputes, so a single changed digit in
-- the shipped 4-arg path fails here by name.
local PARITY = {
  ["Heal10/plain/leveling"] = "SIDEGRADE|0.6416|0.2261|base heal low|healing|leveling",
  ["Heal10/plain/dungeon"] = "SIDEGRADE|0.6416|0.2261|base heal low|healing|dungeon",
  ["Heal10/plain/raid"] = "SIDEGRADE|0.6416|0.2261|base heal low|healing|raid",
  ["Heal20/plain/leveling"] = "UPGRADE|1.2832|0.4521|base heal low|healing|leveling",
  ["Heal20/plain/dungeon"] = "UPGRADE|1.2832|0.4521|base heal low|healing|dungeon",
  ["Heal20/plain/raid"] = "UPGRADE|1.2832|0.4521|base heal low|healing|raid",
  ["Crit14/plain/leveling"] = "SIDEGRADE|0.4507|0.1183|crit multiplier high|spell crit|leveling",
  ["Crit14/plain/dungeon"] = "UPGRADE|1.2880|0.8374|fight length short|mana|dungeon",
  ["Crit14/plain/raid"] = "UPGRADE|1.2880|0.2228|crit mana refund high|mana|raid",
  ["Haste10/plain/leveling"] = "SIDEGRADE|0.7930|0.0787|haste scaling low|haste|leveling",
  ["Haste10/plain/dungeon"] = "SIDEGRADE|0.0000|0.7930|Paladin cast-mix fast (FoL/Holy Shock)|healing|dungeon",
  ["Haste10/plain/raid"] = "SIDEGRADE|0.0000|0.0000|nil|healing|raid",
  ["MP5-10/plain/leveling"] = "SIDEGRADE|0.0000|0.0000|nil|healing|leveling",
  ["MP5-10/plain/dungeon"] = "SIDEGRADE|2.1938|2.1938|fight length short|mana|dungeon",
  ["MP5-10/plain/raid"] = "UPGRADE|21.9378|5.4845|fight length short|mana|raid",
  ["Int9/plain/leveling"] = "SIDEGRADE|0.0829|0.0249|Int->Crit level extrapolation +30%|spell crit|leveling",
  ["Int9/plain/dungeon"] = "UPGRADE|5.1830|5.1001|fight length short|mana|dungeon",
  ["Int9/plain/raid"] = "UPGRADE|5.1830|0.0742|Int->Crit level extrapolation +30%|mana|raid",
  ["SP40/plain/leveling"] = "UPGRADE|2.5663|0.9042|base heal low|healing|leveling",
  ["SP40/plain/dungeon"] = "UPGRADE|2.5663|0.9042|base heal low|healing|dungeon",
  ["SP40/plain/raid"] = "UPGRADE|2.5663|0.9042|base heal low|healing|raid",
  ["Heal6+SD6/plain/leveling"] = "SIDEGRADE|0.3849|0.1356|base heal low|healing|leveling",
  ["Heal6+SD6/plain/dungeon"] = "SIDEGRADE|0.3849|0.1356|base heal low|healing|dungeon",
  ["Heal6+SD6/plain/raid"] = "SIDEGRADE|0.3849|0.1356|base heal low|healing|raid",
  ["Heal6+SD11/plain/leveling"] = "nil|moves_unpriced|the pair moves SpellDamage, which the healer v2 model does not price",
  ["Heal6+SD11/plain/dungeon"] = "nil|moves_unpriced|the pair moves SpellDamage, which the healer v2 model does not price",
  ["Heal6+SD11/plain/raid"] = "nil|moves_unpriced|the pair moves SpellDamage, which the healer v2 model does not price",
  ["Spi5/plain/leveling"] = "nil|spirit_slope_unmeasured|Spirit moves and the regen slope is unmeasured",
  ["Spi5/plain/dungeon"] = "nil|spirit_slope_unmeasured|Spirit moves and the regen slope is unmeasured",
  ["Spi5/plain/raid"] = "nil|spirit_slope_unmeasured|Spirit moves and the regen slope is unmeasured",
  ["Armor126/plain/leveling"] = "nil|not_healer_pair|the pair moves no healing stat",
  ["Armor126/plain/dungeon"] = "nil|not_healer_pair|the pair moves no healing stat",
  ["Armor126/plain/raid"] = "nil|not_healer_pair|the pair moves no healing stat",
  ["Sta15/plain/leveling"] = "nil|not_healer_pair|the pair moves no healing stat",
  ["Sta15/plain/dungeon"] = "nil|not_healer_pair|the pair moves no healing stat",
  ["Sta15/plain/raid"] = "nil|not_healer_pair|the pair moves no healing stat",
  ["Heal10/Int9/leveling"] = "SIDEGRADE|0.5581|0.2259|base heal low|healing|leveling",
  ["Heal10/Int9/dungeon"] = "SIDEGRADE|-4.5506|5.1087|fight length short|mana|dungeon",
  ["Heal10/Int9/raid"] = "NOT_UPGRADE|-4.5506|0.2144|base heal low|mana|raid",
  ["plain/plain/leveling"] = "nil|moves_nothing|the pair moves nothing: there is no trade to arbitrate",
  ["plain/plain/dungeon"] = "nil|moves_nothing|the pair moves nothing: there is no trade to arbitrate",
  ["plain/plain/raid"] = "nil|moves_nothing|the pair moves nothing: there is no trade to arbitrate",
}
do
  local PAIRS = {
    { "Heal10/plain", { Healing = 10 }, {} },
    { "Heal20/plain", { Healing = 20 }, {} },
    { "Crit14/plain", { Crit = 14 }, {} },
    { "Haste10/plain", { Haste = 10 }, {} },
    { "MP5-10/plain", { MP5 = 10 }, {} },
    { "Int9/plain", { Intellect = 9 }, {} },
    { "SP40/plain", { SpellPower = 40 }, {} },
    { "Heal6+SD6/plain", { Healing = 6, SpellDamage = 6 }, {} },
    { "Heal6+SD11/plain", { Healing = 6, SpellDamage = 11 }, {} },
    { "Spi5/plain", { Spirit = 5 }, {} },
    { "Armor126/plain", { Armor = 126 }, {} },
    { "Sta15/plain", { Stamina = 15 }, {} },
    { "Heal10/Int9", { Healing = 10 }, { Intellect = 9 } },
    { "plain/plain", {}, {} },
  }
  local function cell(res, why, cause)
    if type(res) ~= "table" then
      return string.format("nil|%s|%s", tostring(cause), tostring(why))
    end
    return string.format("%s|%.4f|%.4f|%s|%s|%s", tostring(res.state), res.margin * 100,
      res.band * 100, tostring(res.bandSource), tostring(res.driving), tostring(res.context))
  end
  local cells = 0
  for _, p in ipairs(PAIRS) do
    for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
      local key = p[1] .. "/" .. ctx
      local s = specFor(ctx)
      local r1, w1, c1 = H.judge(p[2], p[3], s, ownerTotals())
      local got = cell(r1, w1, c1)
      cells = cells + 1
      check(got == PARITY[key], "C. 4-arg parity vs 33baa24 for " .. key
        .. " (got " .. got .. " ; want " .. tostring(PARITY[key]) .. ")")
      if type(r1) == "table" then
        check(r1.ignored == nil, "C. no `ignored` key on the 4-arg result (" .. key .. ")")
      end
      -- the 5th argument changes nothing unless it carries `unmeasured = true`:
      -- nil mode, an empty table and an unrelated flag all equal the 4-arg call.
      for _, m in ipairs({ {}, { am1 = true }, { unmeasured = false } }) do
        local r2, w2, c2 = H.judge(p[2], p[3], s, ownerTotals(), m)
        check(cell(r2, w2, c2) == got, "C. a non-unmeasured mode changes nothing (" .. key .. ")")
        if type(r2) == "table" then
          check(r2.ignored == nil, "C. no `ignored` key without the flag (" .. key .. ")")
          check(r2.reason == r1.reason, "C. the diagnostic reason is unchanged (" .. key .. ")")
        end
      end
    end
  end
  check(cells == 42, "C. the parity sweep ran 42 cells (got " .. cells .. ")")

  -- With the flag the judge answers where it refused, carrying `ignored` in the
  -- canonical order, and ignores unmeasured words in the margin.
  local sDun = specFor("dungeon")
  local jm = H.judge({ Armor = 126, Block = 3, Healing = 6 }, {}, sDun, ownerTotals(), MODE)
  check(type(jm) == "table" and join(jm.ignored) == "Armor,Block",
    "C. under the flag a mixed pair answers with ignored in canonical order (got "
      .. tostring(type(jm) == "table" and join(jm.ignored)) .. ")")
  local jp = H.judge({ Healing = 10 }, {}, sDun, ownerTotals(), MODE)
  check(type(jp) == "table" and type(jp.ignored) == "table" and #jp.ignored == 0,
    "C. under the flag a priced-only pair carries ignored = {}")
  local jo = H.judge({ WeaponDps = 5 }, {}, sDun, ownerTotals(), MODE)
  check(jo == nil, "C. under the flag a weapon word still refuses")

  -- Source scan over the TOC (the shipped set): ONE authority table per lane
  -- passes the flag and only the two models read `mode.unmeasured`.
  -- S3 caster re-pin (card t_57da37c2): the third lane joins — CasterAuthority.lua
  -- passes the flag and Caster.lua reads `mode.unmeasured`.
  local tocF = io.open(root .. "/MightiePack/MightiePack.toc", "r")
  local toc = tocF and tocF:read("*a") or ""
  if tocF then tocF:close() end
  local flagAssign, modeRead, modeNames, files = {}, {}, {}, 0
  for line in toc:gmatch("[^\r\n]+") do
    local rel = line:match("^(.+%.lua)%s*$")
    if rel then
      files = files + 1
      local f = io.open(root .. "/MightiePack/" .. rel, "r")
      local text = f and f:read("*a") or ""
      if f then f:close() end
      for _ in text:gmatch("unmeasured%s*=%s*true") do flagAssign[#flagAssign + 1] = rel end
      if text:find("mode%.unmeasured") then modeRead[#modeRead + 1] = rel end
      if text:find("HEALER_MODE") then modeNames[#modeNames + 1] = rel end
    end
  end
  check(files >= 50, "C. the TOC scan read the shipped .lua files (got " .. files .. ")")
  check(#flagAssign == 5
    and flagAssign[1] == "Modules/Models/TankAuthority.lua"
    and flagAssign[2] == "Modules/Models/CasterAuthority.lua"
    and flagAssign[3] == "Modules/Models/HealerAuthority.lua"
    and flagAssign[4] == "Modules/Models/PhysicalAuthority.lua"
    and flagAssign[5] == "Modules/Models/BestSet.lua",
    "C. the ONLY shipped files passing unmeasured = true are the four authority lanes + BestSet (got "
      .. join(flagAssign) .. ")")
  -- S3 physical re-pin (card t_7e97b703): Physical.lua loads first in the TOC
  -- and reads mode.unmeasured too.
  check(#modeRead == 4 and modeRead[1] == "Modules/Models/Physical.lua"
    and modeRead[2] == "Modules/Models/Tank.lua"
    and modeRead[3] == "Modules/Models/Caster.lua"
    and modeRead[4] == "Modules/Models/Healer.lua",
    "C. only Physical.lua, Tank.lua, Caster.lua and Healer.lua read mode.unmeasured (got " .. join(modeRead) .. ")")
  check(#modeNames == 1 and modeNames[1] == "Modules/Models/HealerAuthority.lua",
    "C. only HealerAuthority.lua names HEALER_MODE (got " .. join(modeNames) .. ")")
  local haF = io.open(MODELS .. "HealerAuthority.lua", "r")
  local haSrc = haF and haF:read("*a") or ""
  if haF then haF:close() end
  check(haSrc:find("HEALER_MODE = { unmeasured = true }", 1, true) ~= nil,
    "C. HealerAuthority passes the flag through ONE table: HEALER_MODE = { unmeasured = true }")
  check(haSrc:find("ReadTotals%(") == nil,
    "C. HealerAuthority.lua calls no totals reader (no client read of its own)")
  local healerF = io.open(MODELS .. "Healer.lua", "r")
  local healerSrc = healerF and healerF:read("*a") or ""
  if healerF then healerF:close() end
  check(healerSrc:find("HEALER_MODE", 1, true) == nil,
    "C. Healer.lua never names HEALER_MODE — it only reads mode.unmeasured")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- D. THE GATE (S3-AC4) — A2 arithmetic, FLOOR, judgeState never read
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
    { -0.0020, 0.0020, "NOT_UPGRADE", "neu", "margin == -band is not a net loss" },
    { -0.0021, 0.0020, "NOT_UPGRADE", "neg", "margin below -band is a net loss" },
    { -0.0004, 0.0001, "NOT_UPGRADE", "neg", "there is no floor on losses" },
    { -0.0100, 0.0100, "NOT_UPGRADE", "neu", "a loss inside the band is about even" },
  }
  for _, g in ipairs(GATES) do
    local tok, state = HA.gate(g[1], g[2])
    check(tok == g[3] and state == g[4], "D. gate(" .. g[1] .. ", " .. g[2] .. ") -> "
      .. g[3] .. "/" .. g[4] .. " [" .. g[5] .. "] (got " .. tostring(tok) .. "/" .. tostring(state) .. ")")
  end
  local t0, s0 = HA.gate(nil, 0.01)
  check(t0 == nil and s0 == nil, "D. gate refuses a non-numeric margin")
  local t1, s1 = HA.gate(0.02, nil)
  check(t1 == nil and s1 == nil, "D. gate refuses a non-numeric band")

  -- judgeState is recorded and never read: a stubbed judge whose own state
  -- contradicts its numbers cannot move the verdict.
  local origJudge = H.judge
  local function stub(margin, band, judgeState)
    H.judge = function()
      return { model = "healer", state = judgeState, reason = "stub", driving = "healing",
        margin = margin, band = band, bandSource = "stub", context = "dungeon",
        confidence = "low", byContext = {}, ignored = {} }
    end
  end
  local sDun = specFor("dungeon")
  stub(0.0010, 0.0005, "UPGRADE")
  local tokA, clauseA, detA = HA.decide({ Healing = 10 }, { Intellect = 5 }, sDun, ownerTotals(), "Shoulder")
  check(tokA == "NOT_UPGRADE" and detA.healerAuthority.state == "neu" and detA.healerAuthority.judgeState == "UPGRADE",
    "D. a judge state of UPGRADE does not upgrade a 0.10% margin (got " .. tostring(tokA) .. " " .. tostring(clauseA) .. ")")
  stub(0.0500, 0.0010, "SIDEGRADE")
  local tokB, clauseB, detB = HA.decide({ Healing = 10 }, { Intellect = 5 }, sDun, ownerTotals(), "Shoulder")
  check(tokB == "UPGRADE" and detB.healerAuthority.state == "pos" and detB.healerAuthority.judgeState == "SIDEGRADE",
    "D. a judge state of SIDEGRADE does not hold back a +5% margin (got " .. tostring(tokB) .. " " .. tostring(clauseB) .. ")")
  stub(-0.0021, 0.0020, "SIDEGRADE")
  local tokC, clauseC, detC = HA.decide({ Healing = 10 }, { Intellect = 5 }, sDun, ownerTotals(), "Shoulder")
  check(tokC == "NOT_UPGRADE" and detC.healerAuthority.state == "neg" and clauseC == "net loss (healing -0.2%)",
    "D. below -band the clause is net loss (got " .. tostring(clauseC) .. ")")
  stub(0.0040, 0.0040, "UPGRADE")
  local tokD, clauseD = HA.decide({ Healing = 10 }, { Intellect = 5 }, sDun, ownerTotals(), "Shoulder")
  check(tokD == "NOT_UPGRADE" and clauseD == "about even (healing +0.4% · band ±0.4%)",
    "D. the about-even clause carries the band (F1) (got " .. tostring(clauseD) .. ")")
  H.judge = origJudge
end

-- ═══════════════════════════════════════════════════════════════════════════
-- E. THE OWNER'S PAIR — 6 decide-level rows + the evaluate-level control (S3-AC6)
-- ═══════════════════════════════════════════════════════════════════════════
local OWNER_TAIL = " (Armor, Block, Spell Damage, Spirit not measured for healers)"
local OWNER_IGNORED = "Armor,Block,SpellDamage,Spirit"
do
  -- direction, context, token, clause (without the tail), margin, band, bandSource, driving, judgeState
  local ROWS = {
    { "Wall vs Prophet", "leveling", "NOT_UPGRADE",
      "about even (healing +0.3% · band ±0.1%)", 0.3017, 0.1355, "base heal low", "healing", "SIDEGRADE", "neu" },
    { "Wall vs Prophet", "dungeon", "NOT_UPGRADE",
      "about even (healing -4.1% · band ±4.4%)", -4.1349, 4.4366, "fight length short", "mana", "SIDEGRADE", "neu" },
    { "Wall vs Prophet", "raid", "UPGRADE",
      "healing +1.8%", 1.7972, 1.6478, "fight length long", "mana", "UPGRADE", "pos" },
    { "Prophet vs Wall", "leveling", "NOT_UPGRADE",
      "net loss (healing -0.3%)", -0.3024, 0.1357, "base heal low", "healing", "SIDEGRADE", "neg" },
    { "Prophet vs Wall", "dungeon", "NOT_UPGRADE",
      "about even (healing +4.8% · band ±5.1%)", 4.7781, 5.0805, "fight length short", "mana", "SIDEGRADE", "neu" },
    { "Prophet vs Wall", "raid", "UPGRADE",
      "healing +4.8%", 4.7781, 0.1427, "base heal low", "mana", "UPGRADE", "pos" },
  }
  for _, row in ipairs(ROWS) do
    local dir, ctx, tok, clause, margin, band, src, driving, judgeState, state = unpack(row)
    local cand, eq = WALL, PROPHET
    if dir == "Prophet vs Wall" then cand, eq = PROPHET, WALL end
    local t, c, det = decide(cand, eq, specFor(ctx), ownerTotals(), "Off Hand")
    local label = dir .. " " .. ctx
    check(t == tok, "E. " .. label .. ": token " .. tok .. " (got " .. tostring(t) .. ")")
    check(c == clause .. OWNER_TAIL, "E. " .. label .. ": line exact (got " .. tostring(c) .. ")")
    local d = type(det) == "table" and det.healerAuthority or nil
    check(type(d) == "table", "E. " .. label .. ": d.healerAuthority present")
    if type(d) == "table" then
      check(near(d.margin * 100, margin, 5e-4), "E. " .. label .. ": margin " .. margin .. "% (got "
        .. string.format("%.4f", d.margin * 100) .. ")")
      check(near(d.band * 100, band, 5e-4), "E. " .. label .. ": band " .. band .. "% (got "
        .. string.format("%.4f", d.band * 100) .. ")")
      check(d.bandSource == src, "E. " .. label .. ": bandSource " .. src .. " (got " .. tostring(d.bandSource) .. ")")
      check(d.driving == driving, "E. " .. label .. ": driving " .. driving .. " (got " .. tostring(d.driving) .. ")")
      check(d.judgeState == judgeState, "E. " .. label .. ": judgeState " .. judgeState .. " (got " .. tostring(d.judgeState) .. ")")
      check(d.state == state, "E. " .. label .. ": state " .. state .. " (got " .. tostring(d.state) .. ")")
      check(join(d.ignored) == OWNER_IGNORED, "E. " .. label .. ": ignored " .. OWNER_IGNORED
        .. " (got " .. join(d.ignored) .. ")")
      check(d.ignoredNote == "Armor, Block, Spell Damage, Spirit not measured for healers",
        "E. " .. label .. ": ignoredNote (got " .. tostring(d.ignoredNote) .. ")")
      check(d.context == ctx, "E. " .. label .. ": context " .. ctx)
      check(d.weightsKey == "holy", "E. " .. label .. ": weightsKey holy")
      check(d.level == 49, "E. " .. label .. ": level 49 (got " .. tostring(d.level) .. ")")
      check(d.bracket == "45-49", "E. " .. label .. ": bracket 45-49 (got " .. tostring(d.bracket) .. ")")
      check(d.axis == "healing" and d.source == "healerAuthority", "E. " .. label .. ": axis/source")
      check(d.upgrade == (tok == "UPGRADE"), "E. " .. label .. ": upgrade flag")
      check(d.verdict == (tok == "UPGRADE" and "Upgrade" or "Not an upgrade"), "E. " .. label .. ": verdict word")
      check(d.stamp == H.STAMP and d.stamp.state == "formula-derived from a declared sheet"
        and d.stamp.verified == false, "E. " .. label .. ": stamp is H.STAMP")
    end
  end

  -- Evaluate-level: today's answer under the control, the authority's with it on.
  local WALL_L = { "Wall of Water", "Binds when picked up", "Off Hand", "Shield", "126 Armor",
    "+3 Block", "Equip: Increases healing done by up to 6 and damage done by up to 11 for all magical spells and effects." }
  local PROPHET_L = { "British Shield of the Prophet", "Binds when picked up", "Off Hand", "Shield",
    "196 Armor", "+9 Intellect", "+5 Spirit" }
  local sDun, sLev = specFor("dungeon"), specFor("leveling")

  local bv, br = control(WALL_L, PROPHET_L, sDun, "Off Hand")
  check(bv == "TRADE_OFF" and tostring(br):find("decided by Healing Power [Holy (talents)]", 1, true) ~= nil,
    "E. control Wall vs Prophet (dungeon) is today's TRADE_OFF (got " .. fmt(bv, br) .. ")")
  local bv2, br2 = control(PROPHET_L, WALL_L, sDun, "Off Hand")
  check(bv2 == "UPGRADE" and tostring(br2):find("decided by Intellect [Holy (talents)]", 1, true) ~= nil,
    "E. control Prophet vs Wall (dungeon) is today's UPGRADE (got " .. fmt(bv2, br2) .. ")")

  local av, ar, ad = evaluate(WALL_L, PROPHET_L, sDun, "Off Hand")
  check(av == "NOT_UPGRADE", "E. evaluate Wall vs Prophet (dungeon): NOT_UPGRADE (got " .. fmt(av, ar) .. ")")
  check(ar == "about even (healing -4.8% · band ±5.1%)" .. OWNER_TAIL,
    "E. evaluate Wall vs Prophet (dungeon): clause with the un-parsed MP5 delta (got " .. tostring(ar) .. ")")
  check(type(ad) == "table" and type(ad.healerAuthority) == "table"
    and near(ad.healerAuthority.margin * 100, -4.7940, 5e-4)
    and near(ad.healerAuthority.band * 100, 5.0957, 5e-4),
    "E. evaluate Wall vs Prophet (dungeon): margin -4.7940% / band 5.0957% with the api read silent")
  check(type(ad) == "table" and ad.healerFallback == nil, "E. an answered pair carries no healerFallback")

  local av2, ar2, ad2 = evaluate(PROPHET_L, WALL_L, sDun, "Off Hand")
  check(av2 == "NOT_UPGRADE" and ar2 == "about even (healing +4.8% · band ±5.1%)" .. OWNER_TAIL,
    "E. evaluate Prophet vs Wall (dungeon): about even +4.8% (got " .. fmt(av2, ar2) .. ")")
  check(type(ad2) == "table" and type(ad2.healerAuthority) == "table"
    and near(ad2.healerAuthority.margin * 100, 4.7781, 5e-4),
    "E. evaluate Prophet vs Wall (dungeon): margin +4.7781%")

  local av3, ar3 = evaluate(WALL_L, PROPHET_L, sLev, "Off Hand")
  check(av3 == "NOT_UPGRADE" and ar3 == "about even (healing +0.3% · band ±0.1%)" .. OWNER_TAIL,
    "E. evaluate Wall vs Prophet (leveling): about even +0.3% (got " .. fmt(av3, ar3) .. ")")
  local av4, ar4 = evaluate(PROPHET_L, WALL_L, sLev, "Off Hand")
  check(av4 == "NOT_UPGRADE" and ar4 == "net loss (healing -0.3%)" .. OWNER_TAIL,
    "E. evaluate Prophet vs Wall (leveling): net loss -0.3% (got " .. fmt(av4, ar4) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- F. WORDS IN THE MARGIN (S3-AC7, S3-AC8)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sLev, sDun = specFor("leveling"), specFor("dungeon")
  local function row(label, cand, eq, spec, tok, clause, tot, extra)
    local t, c = decide(cand, eq, spec, tot)
    check(t == tok, "F. " .. label .. ": token " .. tok .. " (got " .. fmt(t, c) .. ")")
    check(c == clause, "F. " .. label .. ": line exact (want " .. clause .. ", got " .. tostring(c) .. ")")
    if extra then extra(t, c) end
  end
  row("Crit 14 vs plain, leveling", { Crit = 14 }, {}, sLev, "UPGRADE",
    "healing +0.5%")
  row("Crit 14 vs plain, dungeon", { Crit = 14 }, {}, sDun, "UPGRADE", "healing +1.3%")
  row("Crit 14 vs Heal 6, leveling", { Crit = 14 }, { Healing = 6 }, sLev, "NOT_UPGRADE",
    "about even (healing +0.1% · band ±0.1%)")
  row("Crit 14 vs Heal 6, dungeon", { Crit = 14 }, { Healing = 6 }, sDun, "UPGRADE", "healing +0.9%")
  row("Haste 10 vs plain, leveling", { Haste = 10 }, {}, sLev, "UPGRADE", "healing +0.8%")
  row("Haste 10 vs plain, dungeon", { Haste = 10 }, {}, sDun, "NOT_UPGRADE",
    "about even (healing +0.0% · band ±0.8%)")
  row("Haste 10 vs Heal 10, leveling", { Haste = 10 }, { Healing = 10 }, sLev, "NOT_UPGRADE",
    "about even (healing +0.1% · band ±0.2%)")
  row("Haste 10 vs Heal 10, dungeon", { Haste = 10 }, { Healing = 10 }, sDun, "NOT_UPGRADE",
    "about even (healing -0.6% · band ±0.8%)")
  row("MP5 10 vs Heal 6, leveling", { MP5 = 10 }, { Healing = 6 }, sLev, "NOT_UPGRADE",
    "net loss (healing -0.4%)")
  row("MP5 10 vs Heal 6, dungeon", { MP5 = 10 }, { Healing = 6 }, sDun, "NOT_UPGRADE",
    "about even (healing +1.8% · band ±2.2%)")
  row("MP5 5 vs plain L48, dungeon", { MP5 = 5 }, {}, specFor("dungeon", 48), "UPGRADE",
    "healing +1.1%", ownerTotals({ level = 48 }))
  row("Heal 10 vs plain, leveling", { Healing = 10 }, {}, sLev, "UPGRADE", "healing +0.6%")
  row("Heal 20 vs plain, dungeon", { Healing = 20 }, {}, sDun, "UPGRADE", "healing +1.3%")
  row("Heal 10 vs Int 9, leveling", { Healing = 10 }, { Intellect = 9 }, sLev, "UPGRADE", "healing +0.6%")
  row("Heal 20 vs Int 9 + Spirit 5, leveling", { Healing = 20 }, { Intellect = 9, Spirit = 5 }, sLev,
    "UPGRADE", "healing +1.2% (Spirit not measured for healers)")
  row("Int 5 vs plain, dungeon", { Intellect = 5 }, {}, sDun, "UPGRADE", "healing +2.9%")
  row("SpellPower 40 vs plain, dungeon", { SpellPower = 40 }, {}, sDun, "UPGRADE", "healing +2.6%")
  row("Stamina 15 vs plain, dungeon", { Stamina = 15 }, {}, sDun, "NOT_UPGRADE",
    "about even (healing +0.0% · band ±0.0%) (Stamina not measured for healers)")
  row("Armor 126 vs plain, dungeon", { Armor = 126 }, {}, sDun, "NOT_UPGRADE",
    "about even (healing +0.0% · band ±0.0%) (Armor not measured for healers)")

  -- S3-AC8: Spirit without a measured slope is unmeasured-named, dSpirit zeroed
  -- (the margin is 0.0000% even though Spirit moves), and no refusal.
  local tS, cS, dS = decide({ Spirit = 5 }, {}, sDun)
  check(tS == "NOT_UPGRADE" and cS == "about even (healing +0.0% · band ±0.0%) (Spirit not measured for healers)",
    "F. Spirit 5 vs plain, no slope (dungeon): about even + tail (got " .. fmt(tS, cS) .. ")")
  check(type(dS) == "table" and near(dS.healerAuthority.margin, 0, 1e-12)
    and near(dS.healerAuthority.band, 0, 1e-12) and join(dS.healerAuthority.ignored) == "Spirit",
    "F. Spirit no slope: dSpirit zeroed -> margin 0, band 0, ignored {Spirit}")
  local tSl, cSl = decide({ Spirit = 5 }, {}, sLev)
  check(tSl == "NOT_UPGRADE" and cSl == "about even (healing +0.0% · band ±0.0%) (Spirit not measured for healers)",
    "F. Spirit 5 vs plain, no slope (leveling) (got " .. fmt(tSl, cSl) .. ")")

  -- With a measured slope Spirit is priced and there is no tail.
  local slope10 = ownerTotals({ spiritSlopeCasting = 0.10 })
  row("Spirit 10 vs plain, slope 0.10, leveling", { Spirit = 10 }, {}, sLev, "NOT_UPGRADE",
    "about even (healing +0.0% · band ±0.0%)", slope10, function(_, c)
      check(c:find("not measured for healers", 1, true) == nil, "F. slope 0.10 leveling: no tail (got " .. tostring(c) .. ")")
    end)
  row("Spirit 10 vs plain, slope 0.10, dungeon", { Spirit = 10 }, {}, sDun, "UPGRADE",
    "healing +1.1%", slope10, function(_, c)
      check(c:find("not measured for healers", 1, true) == nil, "F. slope 0.10 dungeon: no tail (got " .. tostring(c) .. ")")
    end)
  row("Spirit 10 vs plain, slope 0.00, dungeon", { Spirit = 10 }, {}, sDun, "NOT_UPGRADE",
    "about even (healing +0.0% · band ±0.0%)", ownerTotals({ spiritSlopeCasting = 0.0 }),
    function(_, c)
      check(c:find("not measured for healers", 1, true) == nil, "F. slope 0.00: no tail (got " .. tostring(c) .. ")")
    end)
  -- Int + Spirit: the Spirit half is named, the Intellect half is priced.
  row("Int 9 + Spirit 5 vs Heal 10, leveling", { Intellect = 9, Spirit = 5 }, { Healing = 10 }, sLev,
    "NOT_UPGRADE", "net loss (healing -0.6%) (Spirit not measured for healers)")
  row("Int 9 + Spirit 5 vs Heal 10, dungeon", { Intellect = 9, Spirit = 5 }, { Healing = 10 }, sDun,
    "NOT_UPGRADE", "about even (healing +4.5% · band ±5.1%) (Spirit not measured for healers)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- G. SPELLDAMAGE EXCESS vs THE COMBINED LINE (S3-AC9)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sDun = specFor("dungeon")
  local t1, c1, d1 = decide({ Healing = 6, SpellDamage = 11 }, {}, sDun)
  check(t1 == "UPGRADE" and c1 == "healing +0.4% (Spell Damage not measured for healers)",
    "G. Healing 6 + SpellDamage 11 vs plain: the 5-point excess is named (got " .. fmt(t1, c1) .. ")")
  check(type(d1) == "table" and join(d1.healerAuthority.ignored) == "SpellDamage",
    "G. the excess is the only ignored word")
  local t2, c2, d2 = decide({ Healing = 6, SpellDamage = 6 }, {}, sDun)
  check(t2 == "UPGRADE" and c2 == "healing +0.4%",
    "G. Healing 6 + SpellDamage 6 (combined line) vs plain: no tail (got " .. fmt(t2, c2) .. ")")
  check(type(d2) == "table" and #d2.healerAuthority.ignored == 0,
    "G. a combined line ignores nothing")
  local t3, c3, d3 = decide({ SpellDamage = 14 }, {}, sDun)
  check(t3 == "NOT_UPGRADE" and c3 == "about even (healing +0.0% · band ±0.0%) (Spell Damage not measured for healers)",
    "G. pure SpellDamage 14: about even + tail (got " .. fmt(t3, c3) .. ")")
  check(type(d3) == "table" and join(d3.healerAuthority.ignored) == "SpellDamage",
    "G. pure SpellDamage is ignored-and-named")
  -- The 4-arg judge still refuses the same excess, byte-identical (S3-AC8/AC3).
  local r, w, c = H.judge({ Healing = 6, SpellDamage = 11 }, {}, sDun, ownerTotals())
  check(r == nil and c == "moves_unpriced" and w == "the pair moves SpellDamage, which the healer v2 model does not price",
    "G. 4-arg judge still refuses the excess (got " .. tostring(c) .. ": " .. tostring(w) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- H. THE WEAPON STORY (S3-AC10)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sDun = specFor("dungeon")
  check(HA.owns(sDun, "Main Hand") == true, "H. owns(spec, \"Main Hand\") == true (A7(d) Phase 0 stat stick)")
  check(HA.owns(sDun, "Ranged") == false, "H. owns(spec, \"Ranged\") == false")
  check(HA.owns(sDun, "Off Hand") == true, "H. owns(spec, \"Off Hand\") == true (the shield)")

  for _, w in ipairs({ "WeaponDps", "WeaponSpeed", "WeaponSkill", "WandDps" }) do
    local t, c, d, fb = decide({ [w] = 5 }, {}, sDun)
    check(t == nil and c == nil and d == nil, "H. " .. w .. " is refused by the authority")
    check(type(fb) == "table" and fb.cause == "moves_unpriced" and fb.word == w and fb.suffix == true,
      "H. " .. w .. ": fallback names the word with suffix=true (got " .. tostring(fb and fb.cause)
        .. "/" .. tostring(fb and fb.word) .. ")")
  end
  -- The walk goes through the classifier, never through the unmeasured list:
  -- `{ WeaponDps = 5, Intellect = 5 }` names WeaponDps, not Intellect.
  local _, _, _, fb2 = decide({ WeaponDps = 5, Intellect = 5 }, {}, sDun)
  check(type(fb2) == "table" and fb2.word == "WeaponDps" and fb2.cause == "moves_unpriced"
    and fb2.suffix == true and #fb2.ignored == 0,
    "H. { WeaponDps, Intellect } names WeaponDps (got " .. tostring(fb2 and fb2.word) .. ")")
  local _, _, _, fb3 = decide({ Armor = 126, WeaponDps = 5 }, {}, sDun)
  check(type(fb3) == "table" and fb3.word == "WeaponDps" and join(fb3.ignored) == "Armor",
    "H. a mixed pair records the ignored word beside the refused one (got " .. tostring(fb3 and fb3.word)
      .. " ignored=" .. join(fb3 and fb3.ignored) .. ")")

  -- The +5 Sword Skill glove: the evaluate-level line and the fallback record.
  local GLOVE_SWORD = { "Glove of the Sword", "Soulbound", "Hands", "Plate", "300 Armor", "+5 Sword Skill" }
  local GLOVE_PLAIN = { "Plain Glove", "Soulbound", "Hands", "Plate", "300 Armor" }
  local av, ar, ad = evaluate(GLOVE_SWORD, GLOVE_PLAIN, sDun, "Hands")
  local HOLY_CAVEAT = " — Maxroll (Dec 23, 2026) ranks Crit above Intellect and Healing Power; this ladder keeps Healing Power > Crit > Intellect."
  check(av == "NOT_UPGRADE"
    and ar == "nothing ranked moves either way [Holy (talents)]" .. HOLY_CAVEAT .. " — judged by priority — weapon skill not measured for healers",
    "H. the Sword Skill glove line exact (got " .. fmt(av, ar) .. ")")
  local fb = type(ad) == "table" and ad.healerFallback or nil
  check(type(fb) == "table", "H. the glove carries d.healerFallback")
  if type(fb) == "table" then
    check(fb.axis == "healing", "H. fallback.axis = healing (got " .. tostring(fb.axis) .. ")")
    check(fb.word == "WeaponSkill", "H. fallback.word = WeaponSkill (got " .. tostring(fb.word) .. ")")
    check(fb.cause == "moves_unpriced", "H. fallback.cause = moves_unpriced (got " .. tostring(fb.cause) .. ")")
    check(fb.suffix == true, "H. fallback.suffix = true")
    check(fb.context == "dungeon", "H. fallback.context = dungeon (got " .. tostring(fb.context) .. ")")
    check(type(fb.ignored) == "table" and #fb.ignored == 0, "H. fallback.ignored = {} for a weapon word")
    check(type(fb.why) == "string" and fb.why ~= "", "H. fallback.why is the model's own sentence")
    check(fb.posture == nil, "H. no posture on a healer fallback")
  end
  check(type(ad) == "table" and ad.healerAuthority == nil, "H. d.healerAuthority is absent on a fallback")

  -- A7(d) Phase 0: same-config 1H Main Hand stat-stick weapon pair is owned by HealerAuthority.
  local SWORD_A = { "Blade A", "One-Hand", "Sword", "Speed 2.60", "(13.8 damage per second)" }
  local SWORD_B = { "Blade B", "One-Hand", "Sword", "Speed 2.60", "(13.8 damage per second)", "+5 Intellect" }
  local wv, wr, wd = evaluate(SWORD_B, SWORD_A, sDun, "Main Hand")
  check(wv == "UPGRADE" and wr == "healing +2.9%",
    "H. A7(d) Phase 0: same-config 1H weapon pair judged by healerAuthority (" .. fmt(wv, wr) .. ")")
  check(type(wd) == "table" and type(wd.healerAuthority) == "table" and wd.healerFallback == nil,
    "H. A7(d) Phase 0: same-config 1H weapon pair carries healerAuthority record")
  local vf = io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r")
  local vsrc = vf and vf:read("*a") or ""
  if vf then vf:close() end
  check(vsrc:find("function Verdict.compareWeapon", 1, true) ~= nil, "H. compareWeapon is still defined")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- I. FALLBACK + A3 (S3-AC11)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sDun = specFor("dungeon")

  -- moves_unpriced: the word and the suffix.
  local t, c, d, fb = decide({ WeaponSkill = 5 }, {}, sDun)
  check(t == nil and d == nil and type(fb) == "table" and fb.cause == "moves_unpriced"
    and fb.word == "WeaponSkill" and fb.suffix == true and fb.axis == "healing"
    and fb.context == "dungeon" and type(fb.ignored) == "table",
    "I. moves_unpriced record shape")
  local _, _, _, fbu = decide({ Xyz = 5 }, {}, sDun)
  check(type(fbu) == "table" and fbu.cause == "moves_unpriced" and fbu.word == "Xyz" and fbu.suffix == true,
    "I. an unknown word is moves_unpriced naming Xyz (got " .. tostring(fbu and fbu.word) .. ")")

  -- Structural causes: no word, no suffix.
  local _, _, _, fbn = decide({}, {}, sDun)
  check(type(fbn) == "table" and fbn.cause == "moves_nothing" and fbn.word == nil and fbn.suffix == false,
    "I. moves_nothing: no word, suffix false (got " .. tostring(fbn and fbn.cause) .. ")")
  local _, _, _, fbnt = HA.decide({ Healing = 10 }, {}, sDun, nil, "Shoulder")
  check(type(fbnt) == "table" and fbnt.cause == "no_totals" and fbnt.word == nil and fbnt.suffix == false,
    "I. no_totals (got " .. tostring(fbnt and fbnt.cause) .. ")")
  local _, _, _, fbs = HA.decide({ Healing = 10 }, {}, sDun, { secret = true }, "Shoulder")
  check(type(fbs) == "table" and fbs.cause == "secret_totals" and fbs.word == nil and fbs.suffix == false,
    "I. secret_totals (got " .. tostring(fbs and fbs.cause) .. ")")
  local _, _, _, fbi = HA.decide({ Healing = 10 }, {}, sDun, { level = 49 }, "Shoulder")
  check(type(fbi) == "table" and fbi.cause == "incomplete_totals" and fbi.word == nil and fbi.suffix == false,
    "I. incomplete_totals (got " .. tostring(fbi and fbi.cause) .. ")")

  -- raise / no_output / no_model, through a stubbed model.
  local origJudge = H.judge
  H.judge = function() error("boom") end
  local _, _, _, fbr = HA.decide({ Healing = 10 }, {}, sDun, ownerTotals(), "Shoulder")
  check(type(fbr) == "table" and fbr.cause == "raise" and fbr.suffix == false and fbr.word == nil,
    "I. raise (got " .. tostring(fbr and fbr.cause) .. ")")
  H.judge = function() return { model = "healer", state = "SIDEGRADE", reason = "x" } end
  local _, _, _, fbo = HA.decide({ Healing = 10 }, {}, sDun, ownerTotals(), "Shoulder")
  check(type(fbo) == "table" and fbo.cause == "no_output" and fbo.suffix == false,
    "I. no_output (got " .. tostring(fbo and fbo.cause) .. ")")
  H.judge = origJudge
  local savedModel = pkg.Models.Healer
  pkg.Models.Healer = nil
  local _, _, _, fbm = HA.decide({ Healing = 10 }, {}, sDun, ownerTotals(), "Shoulder")
  pkg.Models.Healer = savedModel
  check(type(fbm) == "table" and fbm.cause == "no_model" and fbm.axis == nil and fbm.suffix == false,
    "I. no_model: axis nil, suffix false (got " .. tostring(fbm and fbm.cause) .. "/" .. tostring(fbm and fbm.axis) .. ")")
  check(HA.decide({ Healing = 10 }, {}, sDun, ownerTotals(), "Shoulder") ~= nil,
    "I. the model is restored after the no_model leg")

  -- The A3 sentence bytes, through evaluate: a refused word appends the
  -- sentence; a structural refusal appends nothing; no tail rides a fallback.
  local WSF = { "A", "Plate", "400 Armor", "+9 Intellect", "+5 Sword Skill" }
  local SPI5 = { "B", "Plate", "400 Armor", "+5 Spirit" }
  local av, ar, ad = evaluate(WSF, SPI5, sDun)
  check(av == "TRADE_OFF", "I. the WSkill/Int-vs-Spirit pair keeps the ladder's TRADE_OFF (got " .. fmt(av, ar) .. ")")
  local HOLY_CAVEAT = " — Maxroll (Dec 23, 2026) ranks Crit above Intellect and Healing Power; this ladder keeps Healing Power > Crit > Intellect."
  check(ar == "decided by Intellect [Holy (talents)] — +Intellect vs −Spirit" .. HOLY_CAVEAT .. " — judged by priority — weapon skill not measured for healers",
    "I. the A3 sentence bytes exact (got " .. tostring(ar) .. ")")
  check(type(ad) == "table" and type(ad.healerFallback) == "table"
    and ad.healerFallback.cause == "moves_unpriced" and ad.healerFallback.word == "WeaponSkill"
    and ad.healerFallback.suffix == true and ad.healerAuthority == nil,
    "I. evaluate records d.healerFallback and no d.healerAuthority")
  check(tostring(ar):find(" not measured for healers%)") == nil
    and tostring(ar):find("judged by priority", 1, true) ~= nil,
    "I. no ignored tail rides a fallback line (the A3 sentence is not a tail)")

  local pv, pr, pd = evaluate({ "A", "Plate", "400 Armor" }, { "B", "Plate", "400 Armor" }, sDun)
  check(pv == "NOT_UPGRADE" and pv ~= nil, "I. a structural fallback still takes the ladder's answer (got "
    .. fmt(pv, pr) .. ")")
  check(type(pd) == "table" and type(pd.healerFallback) == "table" and pd.healerFallback.cause == "moves_nothing"
    and pd.healerFallback.suffix == false and pd.healerAuthority == nil,
    "I. plain vs plain: d.healerFallback cause moves_nothing, no suffix, no d.healerAuthority (got "
      .. tostring(type(pd) == "table" and pd.healerFallback and pd.healerFallback.cause) .. ")")
  check(tostring(pr):find("judged by priority", 1, true) == nil,
    "I. a structural fallback appends no A3 sentence (got " .. tostring(pr) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- J. DATA HONESTY (S3-AC14)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sDun = specFor("dungeon")
  check(type(H.STAMP) == "table", "J. H.STAMP is a table")
  check(H.STAMP.state == "formula-derived from a declared sheet",
    "J. H.STAMP.state (got " .. tostring(H.STAMP.state) .. ")")
  check(H.STAMP.verified == false, "J. H.STAMP.verified == false")
  check(H.STAMP.unverified == true, "J. H.STAMP.unverified == true")
  check(type(H.STAMP.states) == "table" and #H.STAMP.states == 3
    and H.STAMP.states[1] == "measured on live characters"
    and H.STAMP.states[2] == "formula-derived from a declared sheet"
    and H.STAMP.states[3] == "unverified",
    "J. H.STAMP carries A5's three-state vocabulary")
  check(type(H.STAMP.measuredCells) == "table" and #H.STAMP.measuredCells == 0,
    "J. H.STAMP.measuredCells is empty — nothing is measured on live characters")
  check(type(H.STAMP.declaredCells) == "table" and #H.STAMP.declaredCells > 0,
    "J. H.STAMP.declaredCells names the declared sheet")

  local _, _, det = decide(WALL, PROPHET, sDun, ownerTotals(), "Off Hand")
  check(type(det) == "table" and det.healerAuthority ~= nil and rawequal(det.healerAuthority.stamp, H.STAMP),
    "J. d.healerAuthority.stamp is H.STAMP")

  -- No client read: H.ReadTotals is never reached on a pair with a totals table.
  local origRT = H.ReadTotals
  local reads = 0
  H.ReadTotals = function(...) reads = reads + 1; return origRT(...) end
  local _, _, d2 = decide(WALL, PROPHET, sDun, ownerTotals(), "Off Hand")
  local _, _, d3 = decide({ Healing = 10 }, {}, sDun, ownerTotals(), "Shoulder")
  local _, _, _, fbn = HA.decide({ Healing = 10 }, {}, sDun, nil, "Shoulder")
  H.ReadTotals = origRT
  check(reads == 0, "J. the authority performs zero H.ReadTotals calls on a totals table (got " .. reads .. ")")
  check(type(fbn) == "table" and fbn.cause == "no_totals",
    "J. a nil totals table is passed through untouched (no_totals, no read)")

  -- The three totals refusals reach the ladder, no sentence, no authority record.
  local WALL_L = { "Wall of Water", "Binds when picked up", "Off Hand", "Shield", "126 Armor", "+3 Block",
    "Equip: Increases healing done by up to 6 and damage done by up to 11 for all magical spells and effects." }
  local PROPHET_L = { "British Shield of the Prophet", "Binds when picked up", "Off Hand", "Shield",
    "196 Armor", "+9 Intellect", "+5 Spirit" }
  local function refusal(label, tot)
    local bv, br = control(WALL_L, PROPHET_L, sDun, "Off Hand", tot)
    local av, ar, ad = evaluate(WALL_L, PROPHET_L, sDun, "Off Hand", tot)
    check(av == bv and ar == br, "J. " .. label .. ": the ladder answers unchanged (" .. fmt(av, ar) .. ")")
    check(type(ad) == "table" and ad.healerAuthority == nil and type(ad.healerFallback) == "table",
      "J. " .. label .. ": d.healerFallback recorded, d.healerAuthority absent")
    return ad and ad.healerFallback
  end
  local f1 = refusal("secret_totals", { secret = true })
  check(type(f1) == "table" and f1.cause == "secret_totals" and f1.suffix == false,
    "J. secret totals -> fallback secret_totals (got " .. tostring(f1 and f1.cause) .. ")")
  local f2 = refusal("incomplete_totals", { level = 49 })
  check(type(f2) == "table" and f2.cause == "incomplete_totals" and f2.suffix == false,
    "J. incomplete totals -> fallback incomplete_totals (got " .. tostring(f2 and f2.cause) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- K. THE HOOK AND THE LEGACY SEAMS (S3-AC12)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sDun = specFor("dungeon")
  local WSF = { "A", "Plate", "400 Armor", "+9 Intellect", "+5 Sword Skill" }
  local SPI5 = { "B", "Plate", "400 Armor", "+5 Spirit" }

  local function countSeamCalls(cand, eq, spec, slot, tot)
    local counts = { arbitrate = 0, arbitrateModel = 0 }
    local origA, origM = V.arbitrate, V.arbitrateModel
    V.arbitrate = function(...) counts.arbitrate = counts.arbitrate + 1; return origA(...) end
    V.arbitrateModel = function(...) counts.arbitrateModel = counts.arbitrateModel + 1; return origM(...) end
    local v, r, d = V.evaluate(cand, eq, spec, nil, slot or "Shoulder", tot or ownerTotals())
    V.arbitrate, V.arbitrateModel = origA, origM
    return counts.arbitrate, counts.arbitrateModel, v, r, d
  end

  -- Owned spec: the authority falls back (a refused word) and the TWO legacy
  -- healer seams are silent — the ladder answers with the A3 sentence.
  local aA, aM, av, ar, ad = countSeamCalls(WSF, SPI5, sDun)
  check(aA == 0 and aM == 0, "K. owned spec: neither legacy healer seam runs on a fallback (got "
    .. aA .. "/" .. aM .. ")")
  check(av == "TRADE_OFF" and tostring(ar):find("judged by priority — weapon skill not measured for healers", 1, true) ~= nil,
    "K. owned spec: the ladder answered and the A3 sentence was appended (got " .. fmt(av, ar) .. ")")
  -- Control (authority nil): the seams DO run — this is what the guards stop.
  local saved = V.healerAuthority
  V.healerAuthority = nil
  local cA, cM = countSeamCalls(WSF, SPI5, sDun)
  local cv, cr = evaluate(WSF, SPI5, sDun)
  V.healerAuthority = saved
  check(cA + cM >= 1, "K. control (authority nil): the legacy healer seam runs (got " .. cA .. "/" .. cM .. ")")
  check(cv == "TRADE_OFF" and tostring(cr):find("not measured for healers", 1, true) == nil,
    "K. control: no A3 sentence (got " .. fmt(cv, cr) .. ")")

  -- A leveling Holy spec with no role and no talent tree is NOT owned: the
  -- legacy seams stay live and the answer is byte-identical to the control.
  -- Use +20 Spirit (non-minor loss): on Maxroll Dec 8, 2026 Holy Paladin
  -- leveling (Healing Power > Intellect > Crit > Spirit), Spirit is the bottom
  -- tier, so +5 would be forgiven by MINOR_LOSS_BOTTOM_TIERS = 1.
  local sLevNoRole = specFor("leveling", 49, { talentTree = false })
  check(HA.owns(sLevNoRole, "Shoulder") == false, "K. a leveling no-role Holy spec is not owned")
  local SPI20 = { "B", "Plate", "400 Armor", "+20 Spirit" }
  local av2, ar2 = evaluate(WSF, SPI20, sLevNoRole)
  local bv2, br2 = control(WSF, SPI20, sLevNoRole)
  check(av2 == bv2 and ar2 == br2, "K. leveling no-role Holy spec: byte-identical armed vs control (" .. fmt(av2, ar2) .. ")")
  local lA, lM = countSeamCalls(WSF, SPI20, sLevNoRole)
  check(lA + lM >= 1, "K. leveling no-role Holy spec: a legacy seam is still live (got " .. lA .. "/" .. lM .. ")")

  -- allow() still runs on the authority's answer: wrapping lowerArmorReason
  -- proves the hook passes the answer through the house material rule. An
  -- UPGRADE is the leg that reaches the rule (allow() short-circuits every
  -- other word by design), so a +20 Healing shoulder against a plain one —
  -- the authority's own UPGRADE — is the fixture.
  local HEAL20 = { "Test Shoulder Heal20", "Plate", "400 Armor",
    "Equip: Increases healing done by up to 20 and damage done by up to 10 for all magical spells and effects." }
  local PLAIN = { "Test Shoulder B", "Plate", "400 Armor" }
  local lowerCalls = 0
  local origLower = V.lowerArmorReason
  V.lowerArmorReason = function(...) lowerCalls = lowerCalls + 1; return origLower(...) end
  local hv, hr, hd = evaluate(HEAL20, PLAIN, sDun, "Shoulder")
  V.lowerArmorReason = origLower
  check(hv == "UPGRADE", "K. allow() leg: the authority answered UPGRADE (got " .. fmt(hv, hr) .. ")")
  check(lowerCalls >= 1, "K. allow() still runs on the authority's answer (lowerArmorReason calls=" .. lowerCalls .. ")")
  check(hr == "healing +1.3%", "K. an UPGRADE is not softened: the authority clause is returned (got "
    .. tostring(hr) .. ")")
  check(type(hd) == "table" and type(hd.healerAuthority) == "table",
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
    { "E", "Plate", "400 Armor", "+5 Stamina" }, sDun, api, "Shoulder", ownerTotals())
  check(wi == "NOT_UPGRADE" and type(wiR) == "string"
      and wiR:find("not measured for healers)", 1, true) ~= nil
      and wiR:find("(ignored: Fire Resistance, not verified)", 1, true) ~= nil,
    "K. withIgnored: the ignored-key suffix attaches after the tail (" .. fmt(wi, wiR) .. ")")
  check(type(wiR) == "string"
      and wiR:find("not measured for healers)", 1, true) < wiR:find("(ignored: Fire Resistance", 1, true),
    "K. withIgnored: the tail comes before the ignored suffix")
  check(type(wiD) == "table" and type(wiD.unverifiedIgnored) == "table"
      and wiD.unverifiedIgnored[1] == "Fire Resistance"
      and type(wiD.healerAuthority) == "table",
    "K. withIgnored: d.unverifiedIgnored carries the label and the authority detail rides along")

  -- Gate 5 still stops unknown tooltip words first: an unknown word on the
  -- item fails before the authority is asked.
  local UNK = { "Mystery Shoulder", "Plate", "400 Armor", "+7 Bananas" }
  local PLAIN = { "Plain Shoulder", "Plate", "400 Armor" }
  local uv, ur, ud = evaluate(UNK, PLAIN, sDun)
  check(uv == "UNKNOWN", "K. gate 5 still stops an unknown tooltip word before the authority (got "
    .. fmt(uv, ur) .. ")")
  check(type(ud) ~= "table" or (ud.healerAuthority == nil and ud.healerFallback == nil),
    "K. the UNKNOWN answer carries no healer authority record")

  -- The hook sits after the Tank hook, before the weighted cascade (source
  -- order in the shipped Verdict.lua).
  local vf = io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r")
  local vsrc = vf and vf:read("*a") or ""
  if vf then vf:close() end
  local iTank = vsrc:find("local TA = Verdict.tankAuthority", 1, true)
  local iHealer = vsrc:find("local HA = Verdict.healerAuthority", 1, true)
  local iWeighted = vsrc:find("local v, r, d = Verdict.weightedVerdict(", 1, true)
  check(iTank ~= nil and iHealer ~= nil and iWeighted ~= nil
    and iTank < iHealer and iHealer < iWeighted,
    "K. the healer hook sits after the tank hook and before the weighted cascade")
  -- S3 caster re-pin (card t_57da37c2): the caster hook's belt-and-braces
  -- S3 physical re-pin (card t_7e97b703): the physical hook's belt-and-braces
  -- guard now rides the same gate expressions after the healer guard, so the
  -- check looks for the guard token rather than its line ending.
  local iGuard1 = vsrc:find("and not healerAuthorityOwns", 1, true)
  check(iGuard1 ~= nil, "K. the legacy healer seams carry the healerAuthorityOwns guard")
  local _, nGuards = vsrc:gsub("and not healerAuthorityOwns", "")
  check(nGuards == 2, "K. exactly the two legacy healer seams are guarded (got " .. nGuards .. ")")
  local _, nFull = vsrc:gsub("and not healerAuthorityOwns and not casterAuthorityOwns and not physicalAuthorityOwns then", "")
  check(nFull == 2, "K. both legacy healer seams carry the full four-authority conjunction (got " .. nFull .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- L. THE PANEL LINE (S3-AC13)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local function line(gear, ctx, role)
    ChestAdvisorDB = freshDB()
    ChestAdvisorDB.gearFor = gear
    ChestAdvisorDB.context = ctx or "dungeon"
    ChestAdvisorDB.role = role or {}
    return CA.weightsLine()
  end
  check(line("holy", "dungeon") == "Weights: level 45-49 · dungeon",
    "L. holy paladin, dungeon: no posture clause (got " .. tostring(line("holy", "dungeon")) .. ")")
  check(line("holy", "raid") == "Weights: level 45-49 · raid",
    "L. holy paladin, raid (got " .. tostring(line("holy", "raid")) .. ")")
  check(line("holy", "leveling") == "Weights: priority ladder · leveling",
    "L. holy paladin, leveling, no recorded role: the ladder (the model's own gate) (got "
      .. tostring(line("holy", "leveling")) .. ")")
  check(line("holy", "leveling", { PALADIN = "spell" }) == "Weights: level 45-49 · leveling",
    "L. holy paladin, leveling with /up role spell (got "
      .. tostring(line("holy", "leveling", { PALADIN = "spell" })) .. ")")
  check(line("prot", "dungeon") == "Weights: level 45-49 · dungeon · posture Balanced",
    "L. prot unchanged (got " .. tostring(line("prot", "dungeon")) .. ")")
  check(line("auto", "dungeon") == "Weights: priority ladder · dungeon",
    "L. non-owned (auto, no talents): the ladder (got " .. tostring(line("auto", "dungeon")) .. ")")
  check(line("holy_offensive", "dungeon") == "Weights: priority ladder · dungeon",
    "L. non-owned (holy_offensive): the ladder (got " .. tostring(line("holy_offensive", "dungeon")) .. ")")
  local saved = V.healerAuthority
  V.healerAuthority = nil
  local ctrlLine = line("holy", "dungeon")
  V.healerAuthority = saved
  check(ctrlLine == "Weights: priority ladder · dungeon",
    "L. control (authority nil): the ladder line (got " .. tostring(ctrlLine) .. ")")
  check(line("holy", "dungeon") == "Weights: level 45-49 · dungeon", "L. the authority is restored")

  -- weightsFor is pure: no totals, no judge, no client read.
  local wf = HA.weightsFor(specFor("dungeon"))
  check(type(wf) == "table" and wf.mode == "bracket" and wf.bracket == "45-49" and wf.level == 49
    and wf.weightsKey == "holy" and wf.posture == false,
    "L. HealerAuthority.weightsFor answers the bracket form with posture = false")
  local reads, judges = 0, 0
  local origRT, origHJ = H.ReadTotals, H.judge
  H.ReadTotals = function(...) reads = reads + 1; return origRT(...) end
  H.judge = function(...) judges = judges + 1; return origHJ(...) end
  HA.weightsFor(specFor("dungeon"))
  H.ReadTotals, H.judge = origRT, origHJ
  check(reads == 0 and judges == 0, "L. weightsFor is pure (reads=" .. reads .. " judges=" .. judges .. ")")
  check(HA.weightsFor({ class = "PALADIN", weightsKey = "prot", level = 49, context = "dungeon",
    role = "spell", clientRole = "TANK" }) == nil, "L. weightsFor is nil for a prot spec")
  -- S3 re-pin (card t_d3f4dc3c): PRIEST holy is owned now; the non-owned row
  -- on the same class is an off-spec key (shadow).
  check(HA.weightsFor({ class = "PRIEST", weightsKey = "shadow", level = 49, context = "dungeon",
    role = "spell", clientRole = "HEALER", talentTree = "Shadow" }) == nil,
    "L. weightsFor is nil for a shadow priest")

  -- No tooltip gains the line.
  local rowPlain = { verdict = "NOT_UPGRADE",
    reason = "about even (healing -4.2% · band ±4.5%)" .. OWNER_TAIL }
  local lines = CA.tooltipLines(rowPlain) or {}
  local joined = {}
  for _, l in ipairs(lines) do joined[#joined + 1] = plain(l.text) end
  local text = table.concat(joined, "\n")
  check(text ~= "", "L. the tooltip renders the healer row")
  check(text:find("Weights:", 1, true) == nil, "L. no tooltip line carries Weights:")
  check(text:find("45-49", 1, true) == nil, "L. no tooltip line carries the bracket key")
  check(text:find("about even (healing -4.2% · band ±4.5%)", 1, true) ~= nil,
    "L. the tooltip carries the stored reason as-is (got " .. text:sub(1, 160) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- M. CLAUSE SHAPES — the 9 literal lines of §7 (S3-AC5)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sLev, sDun = specFor("leveling"), specFor("dungeon")
  local function lineOf(tok, clause)
    if tok == "UPGRADE" then return "Upgrade — " .. clause end
    return "Not an upgrade — " .. clause
  end
  local function exact(label, cand, eq, spec, tok, wantLine, tot)
    local t, c = decide(cand, eq, spec, tot)
    check(t == tok, "M. " .. label .. ": token " .. tok .. " (got " .. tostring(t) .. ")")
    check(t == "UPGRADE" or t == "NOT_UPGRADE", "M. " .. label .. ": one of the two spec words only (got "
      .. tostring(t) .. ")")
    check(t ~= "TRADE_OFF", "M. " .. label .. ": never TRADE_OFF")
    check(lineOf(t, c) == wantLine, "M. " .. label .. ": line exact (want " .. wantLine
      .. ", got " .. tostring(lineOf(t, c)) .. ")")
  end
  exact("1 Wall vs Prophet leveling", WALL, PROPHET, sLev, "NOT_UPGRADE",
    "Not an upgrade — about even (healing +0.3% · band ±0.1%)" .. OWNER_TAIL)
  exact("2 Prophet vs Wall leveling", PROPHET, WALL, sLev, "NOT_UPGRADE",
    "Not an upgrade — net loss (healing -0.3%)" .. OWNER_TAIL)
  exact("3 Wall vs Prophet dungeon", WALL, PROPHET, sDun, "NOT_UPGRADE",
    "Not an upgrade — about even (healing -4.1% · band ±4.4%)" .. OWNER_TAIL)
  exact("4 Heal 10 vs plain leveling", { Healing = 10 }, {}, sLev, "UPGRADE", "Upgrade — healing +0.6%")
  exact("5 Crit 14 vs Heal 6 dungeon", { Crit = 14 }, { Healing = 6 }, sDun, "UPGRADE", "Upgrade — healing +0.9%")
  exact("6 MP5 10 vs Heal 6 leveling", { MP5 = 10 }, { Healing = 6 }, sLev, "NOT_UPGRADE",
    "Not an upgrade — net loss (healing -0.4%)")
  exact("7 Int 9 + Spirit 5 vs Heal 10 leveling", { Intellect = 9, Spirit = 5 }, { Healing = 10 }, sLev,
    "NOT_UPGRADE", "Not an upgrade — net loss (healing -0.6%) (Spirit not measured for healers)")
  exact("8 Spirit 5 vs plain dungeon", { Spirit = 5 }, {}, sDun, "NOT_UPGRADE",
    "Not an upgrade — about even (healing +0.0% · band ±0.0%) (Spirit not measured for healers)")
  -- 9 is the evaluate-level weapon-word line (S3-AC10, section H):
  local GLOVE_SWORD = { "Glove of the Sword", "Soulbound", "Hands", "Plate", "300 Armor", "+5 Sword Skill" }
  local GLOVE_PLAIN = { "Plain Glove", "Soulbound", "Hands", "Plate", "300 Armor" }
  local av, ar = evaluate(GLOVE_SWORD, GLOVE_PLAIN, sDun, "Hands")
  local HOLY_CAVEAT = " — Maxroll (Dec 23, 2026) ranks Crit above Intellect and Healing Power; this ladder keeps Healing Power > Crit > Intellect."
  check("Not an upgrade — " .. tostring(ar)
    == "Not an upgrade — nothing ranked moves either way [Holy (talents)]" .. HOLY_CAVEAT .. " — judged by priority — weapon skill not measured for healers",
    "M. 9 the Sword Skill glove line exact (got Not an upgrade — " .. tostring(ar) .. ")")
  check(av == "NOT_UPGRADE", "M. 9 the glove is NOT_UPGRADE")

  -- The literals: U+00B7 middle dot, U+00B1 plus-minus, U+2014 em dash, and an
  -- ASCII hyphen-minus inside the signed percentage.
  local _, c1 = decide(WALL, PROPHET, sLev)
  check(c1:find("\194\183", 1, true) ~= nil, "M. the clause separator is U+00B7")
  check(c1:find("\194\177", 1, true) ~= nil, "M. the band sign is U+00B1")
  check(c1:find("\226\128\148", 1, true) == nil, "M. the clause itself carries no em dash (it lives in the lead)")
  local _, c2 = decide(PROPHET, WALL, sLev)
  check(c2:find("healing -0.3%", 1, true) ~= nil, "M. the minus inside the percentage is ASCII hyphen-minus")
  check(c2:find("\226\136\146", 1, true) == nil, "M. never the U+2212 trade-off minus")
  -- Tail last: the tail is the final parenthetical of the reason, and a
  -- clause's own parenthetical comes before it.
  check(c1:sub(-#OWNER_TAIL) == OWNER_TAIL, "M. the ignored tail is last")
  check(c1:find("%) %(Armor") ~= nil, "M. the clause's band parenthetical closes before the tail")
  -- Two tokens only: the reason never names Trade-off / Sidegrade / Downgrade.
  for _, w in ipairs({ "Trade-off", "trade-off", "Sidegrade", "Downgrade", "no change" }) do
    check(c1:lower():find(w:lower(), 1, true) == nil, "M. the clause never says " .. w)
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- N. THE FOLD ALT LINE (card t_eafe4127, Vera N1) — a losing HEALER-authority
-- alt carries its clause and the ignored tail on the second judgement line,
-- through the real quest fold (pairAltRecord -> pairAltLine). The tank and
-- ladder alt lines stay pinned byte-for-byte in
-- tests/touchstone_s2_tooltip_followup_spec.lua section C.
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
  local CAND_L = ringLink(9501, "Prism Band of the Healer")
  local WIN_L = ringLink(9502, "Worn Band of the Disciple")
  local ALT_L = ringLink(9503, "Worn Band of the Archmage")
  local N_LINES = {
    [CAND_L] = { "Prism Band of the Healer", "Binds when picked up", "Finger",
      "+12 Intellect", "+8 Stamina" },
    [WIN_L] = { "Worn Band of the Disciple", "Finger", "+10 Intellect" },
    [ALT_L] = { "Worn Band of the Archmage", "Finger", "+40 Intellect" },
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
  local TOT = ownerTotals()
  CA._totals = function()
    local copy = {}
    for k, v in pairs(TOT) do copy[k] = v end
    return copy
  end

  local spec = specFor("dungeon", 49)
  local vq, rq, qrow = CA._judgeQuestReward(CAND_L, "INVTYPE_FINGER", 9501, spec,
    { [11] = WIN_L, [12] = ALT_L }, spec, nil, nil)
  check(vq == "UPGRADE", "N. fold verdict UPGRADE (got " .. fmt(vq, rq) .. ")")
  check(rq == "healing +1.1% (Stamina not measured for healers)",
    "N. the winning healer-authority clause (got " .. tostring(rq) .. ")")
  check(type(qrow) == "table" and type(qrow.pairAlt) == "table"
      and qrow.pairAlt.verdict == "NOT_UPGRADE"
      and qrow.pairAlt.wornLink == ALT_L,
    "N. the losing Archmage judgement rides the row as pairAlt")
  check(type(qrow) == "table" and type(qrow.pairAlt) == "table"
      and type(qrow.pairAlt.healerAuthority) == "table"
      and qrow.pairAlt.tankAuthority == nil,
    "N. pairAltRecord carried the healer marker (and no tank marker) from the detail")
  local altLine = nil
  for _, l in ipairs(CA.tooltipLines(qrow) or {}) do
    local t = plain(type(l) == "table" and l.text or l)
    if t:find(" vs Worn Band of the Archmage", 1, true) then altLine = t end
  end
  check(altLine ~= nil, "N. the Full tooltip carries the Archmage alt line")
  if altLine then
    local CLAUSE = "net loss (healing -16.0%) (Stamina not measured for healers)"
    check(countOf(altLine, CLAUSE) == 1,
      "N. the alt line carries the clause with the tail exactly once (got " .. altLine .. ")")
    check(countOf(altLine, "not measured for healers") == 1,
      "N. the ignored tail appears exactly once (got " .. altLine .. ")")
    check(altLine == "Not an upgrade vs Worn Band of the Archmage"
        .. " — " .. CLAUSE
        .. " — -28 Int, +8 Sta",
      "N. exact alt line = word vs item — clause with tail — deltas (got " .. altLine .. ")")
  end
  C_Item, C_TooltipInfo, CA._totals = savedC_Item, savedC_TooltipInfo, savedTotals
end

print(("touchstone_s3_holy_healer_authority_spec: %d check(s), %d failed%s"):format(
  checks, failed, failed == 0 and " — ok" or ""))
os.exit(failed == 0 and 0 or 1)
