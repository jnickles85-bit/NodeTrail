-- touchstone_s3_physical_authority_corpus_spec.lua — card t_7e97b703 (S3
-- physical), design §13 and §15.1: THE CORPUS COUNTS for the PR body on a
-- fixed, named corpus.
--
-- The corpus is 33 armour fixtures x 3 contexts (leveling / dungeon / raid) =
-- 99 runs per profile, run for all 11 physical DPS profiles (11 x 99 = 1089
-- runs): the 8 directions of the four real L48 repo pairs (Khan's Mantle /
-- Berylline Pads, Safety Boots / Feral Shoes of Strength, Iridium Circle /
-- Vanadium Loop of the Knight, Lambent Scale Cloak / Darktide Cape) plus 25
-- constructed physical pairs at L49. Plus the 5 weapon fixtures x 3 contexts
-- = 15 compareWeapon runs (the weapon path is untouched).
--
-- For each run the spec takes the CONTROL (Verdict.physicalAuthority = nil:
-- today's ladder + the legacy physical seams) and the AUTHORITY (the shipped
-- answer) on the same parsed stat tables, and prints / pins:
--   1. runs, answered / fallback per profile and context, the fallback rate
--      and cause (31 / 2 per profile per context: 93.9% / 6.1%);
--   2. moved = control token ~= authority token, by context and transition,
--      with the before/after line for every moved fixture of the four detail
--      profiles the design names (arms, ret, combat, beast_mastery);
--   3. the legacy-model-answered count (runs where the control answer came
--      from the physical model through the legacy gate-9 seam);
--   4. the real L48 pairs per detail profile;
--   5. the 5 weapon fixtures (compareWeapon) unchanged in every context.
--
-- Totals are the declared L49 baseline (design §9.5): level 49, attackPower
-- 380, weaponDps 32.0, crit 10.0, hit 2.0, expertise 0.0, haste 0.0; Strength
-- 130, Agility 70, Stamina 160, Intellect 60, Spirit 80, Armor 2800. The L48
-- rows use the same baseline at level 48. These are inputs for the anchors,
-- not a claim about the owner's character (F1: no owner scan exists).
--
-- Run from the repo root: lua5.1 tests/touchstone_s3_physical_authority_corpus_spec.lua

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

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
ChestAdvisorDB = { gearFor = "auto", context = "dungeon", role = {}, tooltip = { detail = "full" } }
InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b) return { GetRGB = function() return r, g, b end } end
function GetInventoryItemID() return nil end
function UnitClass(unit) if unit == "player" then return "Warrior", "WARRIOR", 1 end end
function UnitLevel(unit) if unit == "player" then return 49 end end
function UnitName(unit) if unit == "player" then return "Mightie Phys" end end
C_Item = { GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_CHEST", 0, 14, 4 end,
  GetItemInfo = function() return nil end, GetItemStats = function() return {} end }
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function() return nil end }

local pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg
local function loadFile(path, label)
  local chunk, err = loadfile(path)
  check(chunk ~= nil, "loadfile " .. label .. ": " .. tostring(err))
  if chunk then
    local ok, e = pcall(chunk, "MightiePack", pkg)
    check(ok, "load " .. label .. ": " .. tostring(e))
  end
end
for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua", "ChestAdvisor/Arbitration.lua",
  "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua",
}) do loadFile(TOUCH .. name, name) end
loadFile(MODELS .. "Physical.lua", "Physical.lua")
loadFile(MODELS .. "Tank.lua", "Tank.lua")
loadFile(MODELS .. "Threat.lua", "Threat.lua")
loadFile(MODELS .. "TankAuthority.lua", "TankAuthority.lua")
loadFile(MODELS .. "Healer.lua", "Healer.lua")
loadFile(MODELS .. "HealerAuthority.lua", "HealerAuthority.lua")
loadFile(MODELS .. "PhysicalAuthority.lua", "PhysicalAuthority.lua")
local CA = _G.ChestAdvisor
local V = _G.Verdict
if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end
local P = pkg.Models and pkg.Models.Physical
local PA = pkg.Models and pkg.Models.PhysicalAuthority
check(type(CA) == "table" and type(V) == "table" and type(P) == "table" and type(PA) == "table",
  "the shipped stack + the Physical authority load")
if type(V) ~= "table" or type(PA) ~= "table" then
  print(("touchstone_s3_physical_authority_corpus_spec: %d checks, %d failed (cannot continue)"):format(checks, failed))
  os.exit(1)
end

-- ── Fixtures ────────────────────────────────────────────────────────────────
local function baseTotals(lv)
  lv = lv or 49
  return { level = lv, pool = 0, regenCasting = 0, crit = 10.0, haste = 0,
    meleeCrit = 10.0, hpPerStamina = 15, bonusDamage = 0, bonusHealing = 0,
    stats = { Strength = 130, Agility = 70, Stamina = 160, Intellect = 60, Spirit = 80, Armor = 2800 },
    physical = { attackPower = 380, weaponDps = 32.0, crit = 10.0, hit = 2.0, expertise = 0.0,
      haste = 0.0, level = lv } }
end
local function specFor(prof, ctx, lv)
  return { class = prof[1], weightsKey = prof[2], level = lv or 49, context = ctx,
    role = "melee", clientRole = "DAMAGER" }
end
local function plain(s)
  return (tostring(s):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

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
local KHAN = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather", "194 Armor", "+12 Agility", "Durability 50 / 50" }
local PADS = { "Berylline Pads", "Soulbound", "Shoulder", "Cloth", "39 Armor", "+5 Stamina", "+10 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7.", "Durability 48 / 50" }
local SAFETY = { "Safety Boots", "Feet", "115 Armor", "+4 Strength", "+2 Stamina" }
local FERALSHOES = { "Feral Shoes of Strength", "Feet", "51 Armor", "+4 Strength" }
local RING = { "Iridium Circle of the Bandit", "Binds when equipped", "Finger", "+3 Agility", "+7 Stamina",
  "Equip: +8 Attack Power.", "Requires Level 38" }
local VANA = { "Vanadium Loop of the Knight", "Soulbound", "Finger", "+5 Strength", "+9 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 4.", "Requires Level 46" }
local LAMBENT = { "Lambent Scale Cloak", "Back", "19 Armor", "+4 Strength", "+2 Spirit" }
local DARKTIDE = { "Darktide Cape", "Soulbound", "Back", "28 Armor", "+6 Agility", "+7 Stamina" }

local CORPUS = {}
local function add(label, cand, eq, slot, lv)
  CORPUS[#CORPUS + 1] = { label = label, cand = cand, eq = eq, slot = slot, lv = lv, id = #CORPUS + 1 }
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
check(#CORPUS == 33, "the corpus is 33 armour fixtures (got " .. #CORPUS .. ")")

local WEAPONS = {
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
check(#WEAPONS == 5, "the weapon corpus is 5 fixtures (got " .. #WEAPONS .. ")")

local PROFILES = {
  { "WARRIOR", "arms" }, { "WARRIOR", "fury" }, { "PALADIN", "ret" },
  { "SHAMAN", "enhancement" }, { "DRUID", "feral_cat" },
  { "ROGUE", "assassination" }, { "ROGUE", "combat" }, { "ROGUE", "subtlety" },
  { "HUNTER", "beast_mastery" }, { "HUNTER", "marksmanship" }, { "HUNTER", "survival" },
}
local CONTEXTS = { "leveling", "dungeon", "raid" }
local DETAIL_PROFILES = { arms = true, ret = true, combat = true, beast_mastery = true }

local function run(prof, entry, ctx)
  local spec = specFor(prof, ctx, entry.lv)
  local tot = baseTotals(entry.lv)
  local saved = V.physicalAuthority
  V.physicalAuthority = nil
  local bv, br, bd = V.evaluate(entry.cand, entry.eq, spec, nil, entry.slot, tot)
  V.physicalAuthority = saved
  local av, ar, ad = V.evaluate(entry.cand, entry.eq, spec, nil, entry.slot, tot)
  local legacyModel = type(bd) == "table" and type(bd.arbitration) == "table"
    and bd.arbitration.model == "physical"
  return {
    before = bv, beforeReason = br,
    token = av, clause = ar,
    detail = type(ad) == "table" and ad.physicalAuthority or nil,
    fallback = type(ad) == "table" and ad.physicalFallback or nil,
    answered = type(ad) == "table" and ad.physicalAuthority ~= nil,
    legacyModel = legacyModel == true,
    ctx = ctx,
  }
end

local results = {}
for _, prof in ipairs(PROFILES) do
  local key = prof[2]
  results[key] = {}
  for _, ctx in ipairs(CONTEXTS) do
    results[key][ctx] = {}
    for i, entry in ipairs(CORPUS) do
      results[key][ctx][i] = run(prof, entry, ctx)
    end
  end
end

local function tally(rows)
  local t = { total = 0, answered = 0, fallback = 0, moved = 0, legacy = 0,
    transitions = {}, movedList = {}, fbCause = {} }
  for i, entry in ipairs(CORPUS) do
    local r = rows[i]
    t.total = t.total + 1
    if r.answered then t.answered = t.answered + 1 else
      t.fallback = t.fallback + 1
      local cause = (type(r.fallback) == "table" and r.fallback.cause) or "?"
      t.fbCause[cause] = (t.fbCause[cause] or 0) + 1
    end
    if r.legacyModel then t.legacy = t.legacy + 1 end
    local after = r.token or "FALLBACK"
    if r.answered and r.before ~= after then
      t.moved = t.moved + 1
      local key = tostring(r.before) .. "->" .. after
      t.transitions[key] = (t.transitions[key] or 0) + 1
      t.movedList[#t.movedList + 1] = {
        label = entry.label, before = tostring(r.before), after = after,
        beforeReason = plain(r.beforeReason), reason = plain(r.clause),
      }
    end
  end
  return t
end

local function keysOf(map)
  local out = {}
  for k in pairs(map) do out[#out + 1] = k end
  table.sort(out)
  return out
end
local function transText(map)
  local bits = {}
  for _, k in ipairs(keysOf(map)) do bits[#bits + 1] = k .. " " .. map[k] end
  return table.concat(bits, ", ")
end

print("== S3 physical corpus: 33 fixtures x 3 contexts x 11 profiles = 1089 runs ==")
for _, prof in ipairs(PROFILES) do
  print(("-- %s %s"):format(prof[1], prof[2]))
  for _, ctx in ipairs(CONTEXTS) do
    local t = tally(results[prof[2]][ctx])
    print(string.format("  %-8s total %d  answered %d  fallback %d (%.1f%%)  moved %d  legacy-model %d  [%s]",
      ctx, t.total, t.answered, t.fallback, t.fallback * 100 / t.total, t.moved, t.legacy,
      transText(t.transitions)))
    local causes = {}
    for _, k in ipairs(keysOf(t.fbCause)) do causes[#causes + 1] = k .. " " .. t.fbCause[k] end
    if #causes > 0 then print("           fallback causes: " .. table.concat(causes, ", ")) end
    if DETAIL_PROFILES[prof[2]] then
      for _, m in ipairs(t.movedList) do
        print(string.format("    moved %-28s %s -> %s | %s", m.label, m.before, m.after, m.reason:sub(1, 150)))
      end
    end
  end
end

-- ── 2. Pinned counts (the PR body quotes these) ─────────────────────────────
-- Measured on this named corpus (33 fixtures x 3 contexts x 11 profiles = 1089
-- runs): 31 answered / 2 fallback in every one of the 66 cells (93.9% / 6.1%)
-- and the moved / legacy counts below, which match the design §13 prototype
-- corpus row for row (arms 10/10/10, ret 14, enhancement 14, feral_cat 13,
-- rogue 11, BM 8 leveling & 10 dungeon/raid, survival 17; marksmanship
-- re-pinned Dec 20, 2026 for the Careful Aim repricing (Intellect priced for
-- MM): 6 leveling & 8 dungeon/raid, total moved 389 -> 383).
-- Re-pinned Batch 3 PR 5b (C1-12 WeaponSkill unmeasured: 32 answered / 1 fallback
-- per profile/context; B3-12 BM apPerInt=1.0; C1-1 Rogue 3-spec split + poison;
-- C1-3 Survival melee/DW + BM pet band).
local PINNED = {
  arms = {
    leveling = { moved = 16, legacy = 1, tu = 2, un = 3, tn = 5, nu = 6 },
    dungeon  = { moved = 10, legacy = 5, tu = 1, un = 4, tn = 5 },
    raid     = { moved = 10, legacy = 5, tu = 1, un = 4, tn = 5 },
  },
  fury = {
    leveling = { moved = 16, legacy = 1, tu = 2, un = 3, tn = 5, nu = 6 },
    dungeon  = { moved = 10, legacy = 5, tu = 1, un = 4, tn = 5 },
    raid     = { moved = 10, legacy = 5, tu = 1, un = 4, tn = 5 },
  },
  ret = {
    leveling = { moved = 12, legacy = 2, tu = 1, un = 3, tn = 3, nu = 5 },
    dungeon  = { moved = 12, legacy = 6, tu = 1, un = 5, tn = 6, nu = 0 },
    raid     = { moved = 12, legacy = 6, tu = 1, un = 5, tn = 6, nu = 0 },
  },
  enhancement = {
    leveling = { moved = 12, legacy = 2, tu = 0, un = 4, tn = 4, nu = 4 },
    dungeon  = { moved = 12, legacy = 6, tu = 1, un = 4, tn = 7, nu = 0 },
    raid     = { moved = 13, legacy = 6, tu = 1, un = 4, tn = 8, nu = 0 },
  },
  feral_cat = {
    leveling = { moved = 16, legacy = 2, tu = 1, un = 4, tn = 6, nu = 5 },
    dungeon  = { moved = 13, legacy = 6, tu = 1, un = 5, tn = 7 },
    raid     = { moved = 13, legacy = 6, tu = 1, un = 5, tn = 7 },
  },
  assassination = {
    leveling = { moved = 11, legacy = 0, tu = 0, un = 6, tn = 0, nu = 5 },
    dungeon  = { moved = 12, legacy = 6, tu = 2, un = 5, tn = 5 },
    raid     = { moved = 12, legacy = 6, tu = 2, un = 5, tn = 5 },
  },
  combat = {
    leveling = { moved = 11, legacy = 0, tu = 0, un = 6, tn = 0, nu = 5 },
    dungeon  = { moved = 11, legacy = 6, tu = 2, un = 4, tn = 5 },
    raid     = { moved = 11, legacy = 6, tu = 2, un = 4, tn = 5 },
  },
  subtlety = {
    leveling = { moved = 11, legacy = 0, tu = 0, un = 6, tn = 0, nu = 5 },
    dungeon  = { moved = 11, legacy = 6, tu = 2, un = 4, tn = 5 },
    raid     = { moved = 11, legacy = 6, tu = 3, un = 4, tn = 4 },
  },
  beast_mastery = {
    leveling = { moved = 12, legacy = 0, tu = 1, un = 2, tn = 1, nu = 8 },
    dungeon  = { moved = 8, legacy = 1, tu = 2, un = 4, tn = 2 },
    raid     = { moved = 8, legacy = 1, tu = 2, un = 4, tn = 2 },
  },
  marksmanship = {
    leveling = { moved = 12, legacy = 0, tu = 1, un = 2, tn = 1, nu = 8 },
    dungeon  = { moved = 8, legacy = 1, tu = 2, un = 4, tn = 2 },
    raid     = { moved = 8, legacy = 1, tu = 2, un = 4, tn = 2 },
  },
  -- Batch 4 PR 6 (B4-66 / Ruling 4): Survival dropped Expertise; transition mix shifted.
  survival = {
    leveling = { moved = 14, legacy = 1, tu = 2, un = 3, tn = 3, nu = 6 },
    dungeon  = { moved = 14, legacy = 6, tu = 3, un = 4, tn = 6, nu = 1 },
    raid     = { moved = 14, legacy = 6, tu = 3, un = 4, tn = 6, nu = 1 },
  },
}
local ALL = { total = 0, answered = 0, fallback = 0, moved = 0, legacy = 0 }
for _, prof in ipairs(PROFILES) do
  local key = prof[2]
  local pin = PINNED[key]
  check(type(pin) == "table", "a pinned row exists for " .. key)
  for _, ctx in ipairs(CONTEXTS) do
    local t = tally(results[key][ctx])
    local p = pin and pin[ctx]
    ALL.total = ALL.total + t.total
    ALL.answered = ALL.answered + t.answered
    ALL.fallback = ALL.fallback + t.fallback
    ALL.moved = ALL.moved + t.moved
    ALL.legacy = ALL.legacy + t.legacy
    check(t.total == 33, "N. " .. key .. " " .. ctx .. ": 33 fixtures (got " .. t.total .. ")")
    check(t.answered == 32 and t.fallback == 1,
      "N. " .. key .. " " .. ctx .. ": 32 answered / 1 fallback (got " .. t.answered .. "/" .. t.fallback .. ")")
    check(t.fbCause.moves_nothing == 1 and (t.fbCause.moves_unpriced or 0) == 0,
      "N. " .. key .. " " .. ctx .. ": the single fallback is plain-vs-plain (moves_nothing) (got "
        .. transText(t.fbCause) .. ")")
    check(p ~= nil and t.moved == p.moved, "N. " .. key .. " " .. ctx .. ": moved " .. tostring(p and p.moved)
      .. " (got " .. t.moved .. ")")
    check(p ~= nil and t.legacy == p.legacy, "N. " .. key .. " " .. ctx .. ": legacy-model-answered "
      .. tostring(p and p.legacy) .. " (got " .. t.legacy .. ")")
    check(p ~= nil and (t.transitions["TRADE_OFF->UPGRADE"] or 0) == p.tu
      and (t.transitions["UPGRADE->NOT_UPGRADE"] or 0) == p.un
      and (t.transitions["TRADE_OFF->NOT_UPGRADE"] or 0) == p.tn
      and (t.transitions["NOT_UPGRADE->UPGRADE"] or 0) == (p.nu or 0),
      "N. " .. key .. " " .. ctx .. ": transitions pinned (got " .. transText(t.transitions) .. ")")
  end
end
check(ALL.total == 1089, "the corpus ran 33 x 3 x 11 = 1089 runs (got " .. ALL.total .. ")")
check(ALL.answered == 1056 and ALL.fallback == 33,
  "1056 of 1089 runs answered (97.0%), 33 fallback (3.0%) (got " .. ALL.answered .. "/" .. ALL.fallback .. ")")
check(ALL.moved == 386 and ALL.legacy == 117,
  "386 token moves and 117 legacy-model-answered control runs (got " .. ALL.moved .. "/" .. ALL.legacy .. ")")
print(string.format("  ALL      total %d  answered %d  fallback %d  moved %d  legacy %d", ALL.total,
  ALL.answered, ALL.fallback, ALL.moved, ALL.legacy))

-- ── 3. The real L48 pairs per detail profile ────────────────────────────────
local function rowOf(profKey, ctx, label)
  for i, entry in ipairs(CORPUS) do
    if entry.label == label then return results[profKey][ctx][i], entry end
  end
  return nil
end

local REAL = {
  arms = {
    khan = { ctrl = "UPGRADE", auth = "UPGRADE",
      reason = "physical DPS +0.8% (Intellect, Stamina, Armor, Healing, Spell Damage not measured for physical DPS)" },
    pads = { ctrl = "NOT_UPGRADE", auth = "NOT_UPGRADE",
      reason = "net loss (physical DPS -0.8%) (Intellect, Stamina, Armor, Healing, Spell Damage not measured for physical DPS)" },
    lambent = { ctrl = "TRADE_OFF", auth = "UPGRADE",
      reason = "physical DPS +0.6% (Spirit, Stamina, Armor not measured for physical DPS)" },
    darktide = { ctrl = "TRADE_OFF", auth = "NOT_UPGRADE",
      reason = "net loss (physical DPS -0.6%) (Spirit, Stamina, Armor not measured for physical DPS)" },
    safety = { ctrl = "UPGRADE", auth = "NOT_UPGRADE",
      reason = "about even (physical DPS +0.0% · band ±0.0%) (Stamina, Armor not measured for physical DPS)" },
    feral = { ctrl = "NOT_UPGRADE", auth = "NOT_UPGRADE",
      reason = "about even (physical DPS +0.0% · band ±0.0%) (Stamina, Armor not measured for physical DPS)" },
  },
  -- Batch 3 PR 5a C1-2 (split Ret spell channel + Int->spell crit):
  -- Khan vs Pads reads about even (+0.5%, band ±0.1%); Pads vs Khan upgrades
  -- (+0.8%, band ±0.6%).
  ret = {
    khan = { ctrl = "NOT_UPGRADE", auth = "NOT_UPGRADE",
      reason = "about even (physical DPS +0.5% · band ±0.1%) (Stamina, Armor, Healing not measured for physical DPS)" },
    pads = { ctrl = "TRADE_OFF", auth = "UPGRADE",
      reason = "physical DPS +0.8% (Stamina, Armor, Healing not measured for physical DPS)" },
  },
  combat = {
    ring = { ctrl = "TRADE_OFF", auth = "UPGRADE",
      reason = "physical DPS +0.8% (Stamina, Healing, Spell Damage not measured for physical DPS)" },
    vana = { ctrl = "NOT_UPGRADE", auth = "NOT_UPGRADE",
      reason = "net loss (physical DPS -0.8%) (Stamina, Healing, Spell Damage not measured for physical DPS)" },
  },
  beast_mastery = {
    khan = { ctrl = "TRADE_OFF", auth = "UPGRADE",
      reason = "physical DPS +1.8% (Stamina, Armor, Healing, Spell Damage not measured for physical DPS)" },
    ring = { ctrl = "UPGRADE", auth = "UPGRADE",
      reason = "physical DPS +1.6% (Stamina, Healing, Spell Damage not measured for physical DPS)" },
  },
}
local REAL_LABELS = {
  { "arms", "khan", "real Khan vs Pads" },
  { "arms", "pads", "real Pads vs Khan" },
  { "arms", "lambent", "real Lambent vs Darktide" },
  { "arms", "darktide", "real Darktide vs Lambent" },
  { "arms", "safety", "real Safety vs FeralShoes" },
  { "arms", "feral", "real FeralShoes vs Safety" },
  { "ret", "khan", "real Khan vs Pads" },
  { "ret", "pads", "real Pads vs Khan" },
  { "combat", "ring", "real Ring vs Vana" },
  { "combat", "vana", "real Vana vs Ring" },
  { "beast_mastery", "khan", "real Khan vs Pads" },
  { "beast_mastery", "ring", "real Ring vs Vana" },
}
for _, r in ipairs(REAL_LABELS) do
  local key, slotKey, label = r[1], r[2], r[3]
  local want = REAL[key][slotKey]
  for _, ctx in ipairs({ "leveling", "dungeon" }) do
    local row = rowOf(key, ctx, label)
    check(row ~= nil, "R. " .. key .. " " .. ctx .. " " .. label .. ": row present")
    if row then
      local wantCtrl = want.ctrl
      -- Maxroll Dec 2026 leveling shifts 4 control tokens (arms khan/pads, combat ring, BM khan).
      if ctx == "leveling" then
        if key == "arms" and (slotKey == "khan" or slotKey == "pads") then wantCtrl = "TRADE_OFF" end
        if key == "combat" and slotKey == "ring" then wantCtrl = "UPGRADE" end
        if key == "beast_mastery" and slotKey == "khan" then wantCtrl = "UPGRADE" end
      end
      check(row.before == wantCtrl and row.token == want.auth and row.clause == want.reason,
        "R. " .. key .. " " .. ctx .. " " .. label .. ": " .. want.auth .. " — " .. want.reason
          .. " (got ctrl " .. tostring(row.before) .. ", auth " .. tostring(row.token) .. " — "
          .. tostring(row.clause) .. ")")
      check(row.detail ~= nil and row.detail.level == 48 and row.detail.bracket == "45-49",
        "R. " .. key .. " " .. ctx .. " " .. label .. ": detail level 48, bracket 45-49")
    end
  end
end

-- ── 4. The two fallback rows per profile/context ────────────────────────────
for _, prof in ipairs(PROFILES) do
  local key = prof[2]
  for _, ctx in ipairs(CONTEXTS) do
    local plainRow = rowOf(key, ctx, "plain vs plain")
    check(plainRow.answered == false and type(plainRow.fallback) == "table"
      and plainRow.fallback.cause == "moves_nothing" and plainRow.fallback.suffix == false
      and plainRow.fallback.word == nil,
      "F. " .. key .. " " .. ctx .. " plain vs plain: moves_nothing, no A3 sentence (got "
        .. tostring(plainRow.fallback and plainRow.fallback.cause) .. ")")
    local glove = rowOf(key, ctx, "SwordSkill glove vs plain")
    check(glove.answered == true and type(glove.detail) == "table"
      and type(glove.detail.ignored) == "table" and glove.detail.ignored[1] == "WeaponSkill",
      "F. " .. key .. " " .. ctx .. " sword glove: answered with WeaponSkill named unmeasured (C1-12)")
  end
end

-- ── 5. The 15 weapon runs (compareWeapon) under A7(d) Phase 1A ─────────────────
-- Re-baselined (SS cast-cadence divisor): the constant cast cadence shrinks the
-- instant channel, so W1 "Slow vs Old" reads physical DPS +20.8% (was +20.9%);
-- verdict UPGRADE unchanged.
local WANT_W = {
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
local weaponRuns = 0
for wi, w in ipairs(WEAPONS) do
  local want = WANT_W[wi]
  for _, ctx in ipairs(CONTEXTS) do
    weaponRuns = weaponRuns + 1
    local spec = { class = w.cls, weightsKey = w.key, level = w.lv, context = ctx,
      role = "melee", clientRole = "DAMAGER" }
    local saved = V.physicalAuthority
    V.physicalAuthority = nil
    local wantCtrlV, wantCtrlR, wantCtrlArb = want.ctrlV, want.ctrlR, want.ctrlArb
    local wantR = want.r
    if ctx == "leveling" and wi == 2 then
      wantCtrlV, wantCtrlR, wantCtrlArb = "UPGRADE", "decided by Strength & Attack Power & Stamina [Arms]", nil
    elseif ctx == "leveling" and wi == 4 then
      wantCtrlV, wantCtrlR, wantCtrlArb = "UPGRADE", "decided by Agility & Spirit [Beast Mastery]", nil
    elseif ctx == "leveling" and wi == 5 then
      wantCtrlR = "decided by Strength & Attack Power & Stamina [Arms]"
    end
    local bv, br, bd = V.compareWeapon(w.cand, w.eq, true, spec, true, nil, nil, baseTotals(w.lv))
    V.physicalAuthority = saved
    local v, r, d = V.compareWeapon(w.cand, w.eq, true, spec, true, nil, nil, baseTotals(w.lv))
    -- A7(d) Phase 1A: all 10 Phase 1A profiles own main hand (only PALADIN ret stays false);
    -- only Hunter owns ranged.
    local wantMh = (w.cls ~= "PALADIN")
    local wantRng = (w.cls == "HUNTER")
    check(PA.owns(spec, "main hand") == wantMh and PA.owns(spec, "ranged") == wantRng,
      "W. " .. w.label .. " " .. ctx .. ": PA.owns matches Phase 1A (ranged=" .. tostring(wantRng) .. ", mh=" .. tostring(wantMh) .. ")")
    local ctrlArb = type(bd) == "table" and type(bd.arbitration) == "table"
      and (tostring(bd.arbitration.model) .. "/" .. tostring(bd.arbitration.state)) or nil
    check(ctrlArb == wantCtrlArb, "W. " .. w.label .. " " .. ctx .. ": control arbitration " .. tostring(wantCtrlArb)
      .. " (got " .. tostring(ctrlArb) .. ")")
    local gotArb = type(d) == "table" and type(d.arbitration) == "table"
      and (tostring(d.arbitration.model) .. "/" .. tostring(d.arbitration.state)) or nil
    if want.hasAuth then
      check(type(d) == "table" and type(d.physicalAuthority) == "table" and d.physicalFallback == nil,
        "W. " .. w.label .. " " .. ctx .. ": judged by physicalAuthority")
      check(gotArb == nil, "W. " .. w.label .. " " .. ctx .. ": arbitration bypassed (got " .. tostring(gotArb) .. ")")
      check(v == want.v and r == wantR, "W. " .. w.label .. " " .. ctx .. ": " .. want.v .. " — " .. wantR
        .. " (got " .. tostring(v) .. " | " .. tostring(r) .. ")")
      local ctxLabel = (ctx == "dungeon") and "Dungeon" or ((ctx == "raid") and "Raid" or "Leveling")
      local wantCR = wantCtrlR:gsub("^Leveling", ctxLabel)
      if wi == 5 and ctx == "leveling" then
        wantCR = "decided by Strength & Attack Power & Stamina [Arms]"
      end
      check(bv == wantCtrlV and br == wantCR,
        "W. " .. w.label .. " " .. ctx .. ": control intact (" .. tostring(bv) .. " | " .. tostring(br) .. ")")
    else
      check(bv == v and br == r, "W. " .. w.label .. " " .. ctx .. ": byte-identical to the control ("
        .. tostring(v) .. " | " .. plain(r):sub(1, 90) .. ")")
      check(type(d) == "table" and d.physicalAuthority == nil and type(d.physicalFallback) == "table"
        and d.physicalFallback.cause == want.fbCause and d.physicalFallback.word == want.fbWord,
        "W. " .. w.label .. " " .. ctx .. ": physicalFallback " .. tostring(want.fbCause) .. "/" .. tostring(want.fbWord))
      check(gotArb == wantCtrlArb, "W. " .. w.label .. " " .. ctx .. ": arbitration " .. tostring(wantCtrlArb)
        .. " (got " .. tostring(gotArb) .. ")")
      check(v == want.v and r == wantR, "W. " .. w.label .. " " .. ctx .. ": " .. want.v .. " — " .. wantR
        .. " (got " .. tostring(v) .. " | " .. tostring(r) .. ")")
    end
  end
end
-- Cross-config / proc / Wand stay pinned as off-authority; Ret Paladin 2H is judged in Phase 1B.
do
  local w1 = WEAPONS[1]
  local armsSpec = { class = "WARRIOR", weightsKey = "arms", level = 49, context = "dungeon",
    role = "melee", clientRole = "DAMAGER" }
  local retSpec = { class = "PALADIN", weightsKey = "ret", level = 49, context = "dungeon",
    role = "melee", clientRole = "DAMAGER" }
  local oneH = { "Fast 1H", "One-Hand Sword", "40 - 70 Damage  Speed 2.20", "(25.0 damage per second)", "+10 Strength" }
  local _, _, dCross = V.compareWeapon(w1.cand, oneH, true, armsSpec, true, nil, nil, baseTotals(49))
  check(type(dCross) ~= "table" or dCross.physicalAuthority == nil,
    "W. cross-config 2H vs 1H stays off physicalAuthority")
  local proc2H = { "Proc 2H", "Two-Hand Sword", "100 - 150 Damage  Speed 3.60", "(34.7 damage per second)",
    "+20 Strength", "Chance on hit: Blasts target for 40 fire damage." }
  local _, _, dProc = V.compareWeapon(proc2H, w1.eq, true, armsSpec, true, nil, nil, baseTotals(49))
  check(type(dProc) ~= "table" or dProc.physicalAuthority == nil,
    "W. proc 2H stays off physicalAuthority")
  local vRet, _, dRet = V.compareWeapon(w1.cand, w1.eq, true, retSpec, true, nil, nil, baseTotals(49))
  check(PA.owns(retSpec, "main hand") == true and vRet == "UPGRADE"
      and type(dRet) == "table" and type(dRet.physicalAuthority) == "table",
    "W. Ret Paladin 2H judged by physicalAuthority (Phase 1B)")
  local wandA = { "Lesser Wand", "Ranged", "Wand", "10 - 20 Arcane Damage", "Speed 1.50", "(10.0 damage per second)", "+2 Spirit" }
  local wandB = { "Greater Wand", "Ranged", "Wand", "40 - 60 Arcane Damage", "Speed 1.50", "(33.3 damage per second)" }
  local mageSpec = { class = "MAGE", weightsKey = "fire", level = 49, context = "dungeon",
    role = "spell", clientRole = "DAMAGER" }
  local _, _, dWand = V.compareWeapon(wandA, wandB, true, mageSpec, true, nil, nil, baseTotals(49))
  check(PA.owns(mageSpec, "ranged") == false and (type(dWand) ~= "table" or dWand.physicalAuthority == nil),
    "W. Caster Wand vs Wand stays off physicalAuthority (Phase 2)")
end
check(weaponRuns == 15, "the weapon corpus ran 5 x 3 = 15 compareWeapon runs (got " .. weaponRuns .. ")")
print("  WEAPONS  total 15  15 physicalAuthority-judged (W1-W5; W5 WeaponSkill unmeasured-named)")

print(("touchstone_s3_physical_authority_corpus_spec: %d check(s), %d failed%s"):format(
  checks, failed, failed == 0 and " — ok" or ""))
os.exit(failed == 0 and 0 or 1)
