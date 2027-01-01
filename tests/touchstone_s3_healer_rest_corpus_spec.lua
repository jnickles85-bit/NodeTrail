-- touchstone_s3_healer_rest_corpus_spec.lua — card t_d3f4dc3c (S3), design §13
-- and §15.1: THE CORPUS COUNTS for the PR body on a fixed, named corpus.
--
-- The corpus is 22 fixtures x 3 contexts (leveling / dungeon / raid) x 4
-- profiles (SHAMAN resto, DRUID resto, PRIEST holy, PRIEST disc) = 264 runs:
-- the same 22 fixtures as the Holy corpus spec (the owner's shield pair both
-- directions, the three S0/S1 real L48/L47 pairs, and 17 constructed pairs).
--
-- For each run the spec takes the CONTROL (Verdict.healerAuthority = nil:
-- today's ladder + legacy healer seams — on the 4827cc4 base tree the
-- authority is silent for the four profiles and answers 0 of 264) and the
-- AUTHORITY (the shipped answer) on the same parsed stat tables, and prints:
--   1. runs, answered / fallback per profile and context, the fallback rate
--      and cause;
--   2. moved = control token ~= authority token, by context and transition,
--      with the before/after line for every moved fixture;
--   3. the pinned counts this spec asserts.
--
-- Totals are the owner's L49 character (design §9, F5): level 49, pool 2735,
-- bonusHealing 205, crit 21.9, haste 15.0, regenCasting 0, Intellect 119,
-- Spirit 95, no measured Spirit slope; the L48/L47 rows use the same totals
-- at that level.
--
-- Run from the repo root: lua5.1 tests/touchstone_s3_healer_rest_corpus_spec.lua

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
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
ChestAdvisorDB = { gearFor = "auto", context = "dungeon", role = {}, tooltip = { detail = "full" } }
InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b) return { GetRGB = function() return r, g, b end } end
function GetInventoryItemID() return nil end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 49 end end
function UnitName(unit) if unit == "player" then return "Mightie Heal" end end
C_Item = { GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_SHOULDER", 0, 14, 4 end,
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
loadFile(MODELS .. "Tank.lua", "Tank.lua")
loadFile(MODELS .. "Threat.lua", "Threat.lua")
loadFile(MODELS .. "TankAuthority.lua", "TankAuthority.lua")
loadFile(MODELS .. "Healer.lua", "Healer.lua")
loadFile(MODELS .. "HealerAuthority.lua", "HealerAuthority.lua")
local CA = _G.ChestAdvisor
local V = _G.Verdict
if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end
local H = pkg.Models and pkg.Models.Healer
local HA = pkg.Models and pkg.Models.HealerAuthority
check(type(CA) == "table" and type(V) == "table" and type(H) == "table" and type(HA) == "table",
  "the shipped stack + the Healer authority load")
if type(V) ~= "table" or type(HA) ~= "table" then
  print(("touchstone_s3_healer_rest_corpus_spec: %d checks, %d failed (cannot continue)"):format(checks, failed))
  os.exit(1)
end

-- ── Fixtures ────────────────────────────────────────────────────────────────
local PROFILES = {
  { tag = "shaman", name = "SHAMAN resto", class = "SHAMAN", key = "resto", tree = "Restoration" },
  { tag = "druid", name = "DRUID resto", class = "DRUID", key = "resto", tree = "Restoration" },
  { tag = "holy", name = "PRIEST holy", class = "PRIEST", key = "holy", tree = "Holy" },
  { tag = "disc", name = "PRIEST disc", class = "PRIEST", key = "disc", tree = "Discipline" },
}
local function ownerTotals(lv)
  lv = lv or 49
  return { level = lv, pool = 2735, bonusHealing = 205, crit = 21.9, haste = 15.0,
    regenCasting = 0, stats = { Intellect = 119, Spirit = 95 } }
end
local function specFor(p, ctx, lv)
  return { class = p.class, weightsKey = p.key, level = lv or 49, context = ctx,
    role = "spell", clientRole = "HEALER", profileSource = "talents", talentTree = p.tree,
    order = V.classRoleOrder(p.class, "spell") }
end
local function wrap(raw)
  local words, _, unmapped = V.apiStats(raw)
  return { words = words, unmapped = unmapped }
end

-- The owner's shields. The Wall's "+3 Mana per 5 sec." is not a spelling this
-- parser reads, so its MP5 = 3 enters through the client's own item-mod read
-- (ITEM_MOD_MANA_REGENERATION = "MP5"), which makes the parsed stat table the
-- S5-canonical one: { Armor = 126, Block = 3, Healing = 6, SpellDamage = 11,
-- MP5 = 3 }.
local WALL = { "Wall of Water", "Binds when picked up", "Off Hand", "Shield", "126 Armor", "+3 Block",
  "+3 Mana per 5 sec.",
  "Equip: Increases healing done by up to 6 and damage done by up to 11 for all magical spells and effects." }
local WALL_API = { candidate = wrap({ ITEM_MOD_MANA_REGENERATION = 3 }), worn = wrap({}) }
local PROPHET = { "British Shield of the Prophet", "Binds when picked up", "Off Hand", "Shield",
  "196 Armor", "+9 Intellect", "+5 Spirit" }
-- The S0/S1 real pairs (the S5 corpus's own fixtures).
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
-- Constructed pairs.
local PLAIN = { "Test Shoulder Plain", "Plate", "400 Armor" }
local HEAL10 = { "Test Shoulder Heal10", "Plate", "400 Armor",
  "Equip: Increases healing done by up to 10 and damage done by up to 5 for all magical spells and effects." }
local HEAL20 = { "Test Shoulder Heal20", "Plate", "400 Armor",
  "Equip: Increases healing done by up to 20 and damage done by up to 10 for all magical spells and effects." }
local CRIT14 = { "Test Shoulder Crit1", "Plate", "400 Armor",
  "Equip: Improves your chance to get a critical strike by 1%." }
local CRIT28 = { "Test Shoulder Crit2", "Plate", "400 Armor",
  "Equip: Improves your chance to get a critical strike by 2%." }
local HASTE10 = { "Test Shoulder Haste", "Plate", "400 Armor", "+10 Haste Rating" }
local SPI5 = { "Test Shoulder Spi", "Plate", "400 Armor", "+5 Spirit" }
local STA15 = { "Test Shoulder Sta", "Plate", "400 Armor", "+15 Stamina" }
local ARMOR126 = { "Test Shoulder Armor", "Plate", "526 Armor" }
local SP40 = { "Test Shoulder SP40", "Plate", "400 Armor",
  "Equip: Increases damage and healing done by magical spells and effects by up to 40." }
local EXP5 = { "Test Shoulder Exp", "Plate", "400 Armor", "+5 Expertise Rating" }
local PEN5 = { "Test Shoulder Pen", "Plate", "400 Armor", "+5 Spell Penetration" }
local INT5 = { "Test Shoulder Int5", "Plate", "400 Armor", "+5 Intellect" }
local INT9 = { "Test Shoulder Int9", "Plate", "400 Armor", "+9 Intellect" }
local BCR25 = { "Test Shoulder BCR", "Plate", "400 Armor", "+25 Block Rating" }
local INT9_SPI5 = { "Test Shoulder Int9Spi5", "Plate", "400 Armor", "+9 Intellect", "+5 Spirit" }
local MP5_API = { candidate = wrap({ ITEM_MOD_MANA_REGENERATION = 10 }), worn = wrap({}) }

local CORPUS = {
  { label = "shield Wall vs Prophet", slot = "Off Hand", lv = 49, cand = WALL, eq = PROPHET, api = WALL_API },
  { label = "shield Prophet vs Wall", slot = "Off Hand", lv = 49, cand = PROPHET, eq = WALL,
    api = { candidate = wrap({}), worn = wrap({ ITEM_MOD_MANA_REGENERATION = 3 }) } },
  { label = "L48 Mantle real", slot = "Shoulder", lv = 48, cand = KHAN, eq = PADS },
  { label = "L48 Cape real", slot = "Back", lv = 48, cand = CAPE, eq = CLOAK },
  { label = "Ring L47", slot = "Finger", lv = 47, cand = RING, eq = VANA },
  { label = "Heal 10 vs plain", slot = "Shoulder", lv = 49, cand = HEAL10, eq = PLAIN },
  { label = "Heal 20 vs plain", slot = "Shoulder", lv = 49, cand = HEAL20, eq = PLAIN },
  { label = "Crit 1% vs plain", slot = "Shoulder", lv = 49, cand = CRIT14, eq = PLAIN },
  { label = "Crit 2% vs plain", slot = "Shoulder", lv = 49, cand = CRIT28, eq = PLAIN },
  { label = "Haste 10 vs plain", slot = "Shoulder", lv = 49, cand = HASTE10, eq = PLAIN },
  { label = "MP5 10 vs plain", slot = "Shoulder", lv = 49,
    cand = { "MP5 item", "Plate", "400 Armor", "+10 Mana per 5 sec." }, eq = PLAIN, api = MP5_API },
  { label = "Spirit 5 vs plain", slot = "Shoulder", lv = 49, cand = SPI5, eq = PLAIN },
  { label = "Stamina 15 vs plain", slot = "Shoulder", lv = 49, cand = STA15, eq = PLAIN },
  { label = "Armor 126 vs plain", slot = "Shoulder", lv = 49, cand = ARMOR126, eq = PLAIN },
  { label = "SpellPower 40 combined", slot = "Shoulder", lv = 49, cand = SP40, eq = PLAIN },
  { label = "Expertise 5 vs plain", slot = "Shoulder", lv = 49, cand = EXP5, eq = PLAIN },
  { label = "SpellPenetration 5 vs plain", slot = "Shoulder", lv = 49, cand = PEN5, eq = PLAIN },
  { label = "Intellect 5 vs plain", slot = "Shoulder", lv = 49, cand = INT5, eq = PLAIN },
  { label = "Block Chance 25 vs plain", slot = "Shoulder", lv = 49, cand = BCR25, eq = PLAIN },
  { label = "plain vs plain", slot = "Shoulder", lv = 49, cand = PLAIN, eq = PLAIN },
  { label = "Heal 10 vs Int 9", slot = "Shoulder", lv = 49, cand = HEAL10, eq = INT9 },
  { label = "Heal 20 vs Int 9 + Spirit 5", slot = "Shoulder", lv = 49, cand = HEAL20, eq = INT9_SPI5 },
}
check(#CORPUS == 22, "the corpus is 22 fixtures (got " .. #CORPUS .. ")")

-- ── Run every fixture in every context for every profile ────────────────────
local CONTEXTS = { "leveling", "dungeon", "raid" }
local function run(p, entry, ctx)
  local spec = specFor(p, ctx, entry.lv)
  local tot = ownerTotals(entry.lv)
  local apiC = entry.api and entry.api.candidate or nil
  local apiW = entry.api and entry.api.worn or nil
  -- control: today's ladder + legacy healer seams
  local saved = V.healerAuthority
  V.healerAuthority = nil
  local bv, br = V.evaluate(entry.cand, entry.eq, spec, entry.api, entry.slot, tot)
  V.healerAuthority = saved
  -- authority: the same parsed stat tables through HA.decide
  local cstats = V.statTable(entry.cand, "candidate", apiC) or {}
  local estats = V.statTable(entry.eq, "worn", apiW) or {}
  local at, ac, ad, afb = HA.decide(cstats, estats, spec, tot, entry.slot)
  return {
    before = bv, beforeReason = br,
    token = at, clause = ac,
    detail = type(ad) == "table" and ad.healerAuthority or nil,
    fallback = afb,
    answered = at ~= nil,
    ctx = ctx,
  }
end

local results = {}
for _, p in ipairs(PROFILES) do
  results[p.tag] = {}
  for _, ctx in ipairs(CONTEXTS) do
    results[p.tag][ctx] = {}
    for i, entry in ipairs(CORPUS) do
      results[p.tag][ctx][i] = run(p, entry, ctx)
    end
  end
end

local function tally(tag, ctx)
  local t = { total = 0, answered = 0, fallback = 0, moved = 0, transitions = {},
    movedList = {}, fbCause = {} }
  for i, entry in ipairs(CORPUS) do
    local r = results[tag][ctx][i]
    t.total = t.total + 1
    if r.answered then t.answered = t.answered + 1 else
      t.fallback = t.fallback + 1
      local cause = (type(r.fallback) == "table" and r.fallback.cause) or "?"
      t.fbCause[cause] = (t.fbCause[cause] or 0) + 1
    end
    local after = r.token or "FALLBACK"
    if r.answered and r.before ~= after then
      t.moved = t.moved + 1
      local key = tostring(r.before) .. "->" .. after
      t.transitions[key] = (t.transitions[key] or 0) + 1
      t.movedList[#t.movedList + 1] = {
        label = entry.label, before = tostring(r.before), after = after,
        beforeReason = tostring(r.beforeReason), reason = r.clause
          or (type(r.fallback) == "table" and (tostring(r.fallback.cause) .. ":" .. tostring(r.fallback.word)) or "?"),
      }
    end
  end
  return t
end

local T = {}
for _, p in ipairs(PROFILES) do
  T[p.tag] = {}
  for _, ctx in ipairs(CONTEXTS) do T[p.tag][ctx] = tally(p.tag, ctx) end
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

print("== S3 healer-rest corpus: 22 fixtures x 3 contexts x 4 profiles = 264 runs ==")
for _, p in ipairs(PROFILES) do
  for _, ctx in ipairs(CONTEXTS) do
    local t = T[p.tag][ctx]
    print(string.format("  %-14s %-8s total %d  answered %d  fallback %d (%.1f%%)  moved %d  [%s]",
      p.name, ctx, t.total, t.answered, t.fallback, t.fallback * 100 / t.total, t.moved, transText(t.transitions)))
    local causes = {}
    for _, k in ipairs(keysOf(t.fbCause)) do causes[#causes + 1] = k .. " " .. t.fbCause[k] end
    if #causes > 0 then print("           fallback causes: " .. table.concat(causes, ", ")) end
    if type(os.getenv) == "function" and os.getenv("S3_CORPUS_VERBOSE") ~= nil then
      for _, m in ipairs(t.movedList) do
        print(string.format("    moved %-28s %s -> %s | %s", m.label, m.before, m.after, m.reason))
      end
    end
  end
end

-- ── Pinned counts (the PR body quotes these) ────────────────────────────────
local ALL = { total = 0, answered = 0, fallback = 0, moved = 0 }
for _, p in ipairs(PROFILES) do
  for _, ctx in ipairs(CONTEXTS) do
    local t = T[p.tag][ctx]
    ALL.total = ALL.total + t.total
    ALL.answered = ALL.answered + t.answered
    ALL.fallback = ALL.fallback + t.fallback
    ALL.moved = ALL.moved + t.moved
  end
end
print(string.format("  ALL            total %d  answered %d  fallback %d  moved %d",
  ALL.total, ALL.answered, ALL.fallback, ALL.moved))

check(ALL.total == 264, "the corpus ran 22 x 3 x 4 = 264 runs (got " .. ALL.total .. ")")
for _, p in ipairs(PROFILES) do
  for _, ctx in ipairs(CONTEXTS) do
    local t = T[p.tag][ctx]
    check(t.answered + t.fallback == 22, p.name .. " " .. ctx .. ": covers all 22 fixtures exactly once")
    check(t.answered == 21 and t.fallback == 1,
      p.name .. " " .. ctx .. ": 21 answered / 1 fallback (got " .. t.answered .. "/" .. t.fallback .. ")")
    check(t.fbCause.moves_nothing == 1,
      p.name .. " " .. ctx .. ": the one fallback is moves_nothing (got " .. tostring(t.fbCause.moves_nothing) .. ")")
  end
end
check(ALL.answered == 252 and ALL.fallback == 12,
  "252 of 264 runs answered = 95.5% (12 fallbacks = 4.5%) (got " .. ALL.answered .. "/" .. ALL.fallback .. ")")
-- RE-PIN (Dec 22, 2026, Bloom pricing): the total drops 85 -> 79, all of
-- it on the druid rows — Bloom's constant in the fight total shrinks the
-- druid margins slightly, so six borderline druid runs no longer cross
-- the authority's gate. The other three profiles are untouched.
-- RE-PIN (Batch 2 audit B1, Maxroll Dec 30, 2026 Shaman Resto leveling): 79 -> 78 moved.
-- RE-PIN (Batch 3 PR 4, B3-26/B3-28/B3-31/C1-10): 78 -> 76 moved (Shaman dungeon 7->6, raid 7->6; Druid raid mix shifted).
-- RE-PIN (Batch 4 PR 6, B4-65 SHM-08 + B4-68 D-05): 76 -> 77 moved
-- (Druid dungeon 4->5; Shaman dungeon mix shifted).
check(ALL.moved == 77, "77 of 264 runs moved (got " .. ALL.moved .. ")")

-- Moved counts per profile and context (strict dominance keeps pure-gain
-- zero-loss upgrades as UPGRADE instead of demoting them to about even).
local MOVED = {
  shaman = { leveling = 9, dungeon = 6, raid = 6 },
  druid  = { leveling = 8, dungeon = 5, raid = 5 },
  holy   = { leveling = 6, dungeon = 4, raid = 5 },
  disc   = { leveling = 10, dungeon = 6, raid = 7 },
}
local TRANS = {
  shaman = {
    leveling = { ["NOT_UPGRADE->UPGRADE"] = 3, ["UPGRADE->NOT_UPGRADE"] = 2, ["TRADE_OFF->NOT_UPGRADE"] = 3, ["TRADE_OFF->UPGRADE"] = 1 },
    dungeon  = { ["UPGRADE->NOT_UPGRADE"] = 4, ["TRADE_OFF->NOT_UPGRADE"] = 2 },
    raid     = { ["UPGRADE->NOT_UPGRADE"] = 3, ["TRADE_OFF->UPGRADE"] = 1, ["TRADE_OFF->NOT_UPGRADE"] = 2 },
  },
  druid = {
    leveling = { ["NOT_UPGRADE->UPGRADE"] = 3, ["UPGRADE->NOT_UPGRADE"] = 2, ["TRADE_OFF->UPGRADE"] = 1, ["TRADE_OFF->NOT_UPGRADE"] = 2 },
    dungeon  = { ["NOT_UPGRADE->UPGRADE"] = 2, ["UPGRADE->NOT_UPGRADE"] = 2, ["TRADE_OFF->NOT_UPGRADE"] = 1 },
    raid     = { ["NOT_UPGRADE->UPGRADE"] = 2, ["UPGRADE->NOT_UPGRADE"] = 2, ["TRADE_OFF->NOT_UPGRADE"] = 1 },
  },
  holy = {
    leveling = { ["UPGRADE->NOT_UPGRADE"] = 4, ["TRADE_OFF->UPGRADE"] = 1, ["TRADE_OFF->NOT_UPGRADE"] = 1 },
    dungeon  = { ["UPGRADE->NOT_UPGRADE"] = 3, ["TRADE_OFF->NOT_UPGRADE"] = 1 },
    raid     = { ["UPGRADE->NOT_UPGRADE"] = 3, ["TRADE_OFF->UPGRADE"] = 2 },
  },
  disc = {
    leveling = { ["NOT_UPGRADE->UPGRADE"] = 3, ["UPGRADE->NOT_UPGRADE"] = 3, ["TRADE_OFF->UPGRADE"] = 2, ["TRADE_OFF->NOT_UPGRADE"] = 2 },
    dungeon  = { ["UPGRADE->NOT_UPGRADE"] = 4, ["TRADE_OFF->NOT_UPGRADE"] = 2 },
    raid     = { ["UPGRADE->NOT_UPGRADE"] = 4, ["TRADE_OFF->UPGRADE"] = 2, ["TRADE_OFF->NOT_UPGRADE"] = 1 },
  },
}
for _, p in ipairs(PROFILES) do
  for _, ctx in ipairs(CONTEXTS) do
    local t = T[p.tag][ctx]
    local want = MOVED[p.tag][ctx]
    check(t.moved == want, p.name .. " " .. ctx .. ": moved " .. want .. " (got " .. t.moved
      .. ": " .. transText(t.transitions) .. ")")
    local tr = TRANS[p.tag][ctx]
    local trOk = true
    for k, v in pairs(tr) do
      if (t.transitions[k] or 0) ~= v then trOk = false end
    end
    for k, v in pairs(t.transitions) do
      if tr[k] == nil then trOk = false end
    end
    check(trOk, p.name .. " " .. ctx .. ": transition mix " .. transText(tr) .. " (got " .. transText(t.transitions) .. ")")
  end
end

-- Every answered detail carries the spec's own weights key; every fallback is
-- the plain-vs-plain no-move pair with no A3 suffix and no authority record.
for _, p in ipairs(PROFILES) do
  for _, ctx in ipairs(CONTEXTS) do
    for i, entry in ipairs(CORPUS) do
      local r = results[p.tag][ctx][i]
      if r.answered then
        check(type(r.detail) == "table" and r.detail.weightsKey == p.key,
          p.name .. " " .. ctx .. " " .. entry.label .. ": detail weightsKey " .. p.key
            .. " (got " .. tostring(r.detail and r.detail.weightsKey) .. ")")
        check(r.detail.axis == "healing" and r.detail.source == "healerAuthority"
          and r.detail.context == ctx,
          p.name .. " " .. ctx .. " " .. entry.label .. ": axis/source/context on the detail")
      else
        check(entry.label == "plain vs plain" and type(r.fallback) == "table"
          and r.fallback.cause == "moves_nothing" and r.fallback.suffix == false,
          p.name .. " " .. ctx .. ": the one fallback is plain vs plain / moves_nothing (got "
            .. entry.label .. " / " .. tostring(r.fallback and r.fallback.cause) .. ")")
      end
    end
  end
end

-- The owner's shield pair per profile at evaluate level: the control token
-- (today's ladder) and the authority's token, on the tooltip fixtures.
do
  local WANT = {
    { tag = "shaman", leveling = "TRADE_OFF", dungeon = "TRADE_OFF", lvTok = "NOT_UPGRADE", dgTok = "NOT_UPGRADE" },
    { tag = "druid", leveling = "TRADE_OFF", dungeon = "TRADE_OFF", lvTok = "NOT_UPGRADE", dgTok = "NOT_UPGRADE" },
    { tag = "holy", leveling = "TRADE_OFF", dungeon = "TRADE_OFF", lvTok = "NOT_UPGRADE", dgTok = "NOT_UPGRADE" },
    { tag = "disc", leveling = "TRADE_OFF", dungeon = "TRADE_OFF", lvTok = "NOT_UPGRADE", dgTok = "NOT_UPGRADE" },
  }
  for _, w in ipairs(WANT) do
    local r = results[w.tag]["leveling"][1]  -- fixture 1 = shield Wall vs Prophet
    local d = results[w.tag]["dungeon"][1]
    check(r.before == w.leveling and d.before == w.dungeon,
      "owner pair " .. w.tag .. ": control TRADE_OFF both contexts (got "
        .. tostring(r.before) .. "/" .. tostring(d.before) .. ")")
    check(r.token == w.lvTok and d.token == w.dgTok,
      "owner pair " .. w.tag .. ": authority tokens (got " .. tostring(r.token) .. "/" .. tostring(d.token) .. ")")
  end
end

print(("touchstone_s3_healer_rest_corpus_spec: %d check(s), %d failed%s"):format(
  checks, failed, failed == 0 and " — ok" or ""))
os.exit(failed == 0 and 0 or 1)
