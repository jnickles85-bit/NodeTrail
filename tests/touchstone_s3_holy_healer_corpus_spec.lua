-- touchstone_s3_holy_healer_corpus_spec.lua — card t_9698ee5d (S3), design §13
-- and §15.1: THE CORPUS COUNTS for the PR body on a fixed, named corpus.
--
-- The corpus is 22 fixtures x 3 contexts (leveling / dungeon / raid) = 66 runs:
-- the owner's shield pair in both directions (Wall of Water vs British Shield
-- of the Prophet, L49), the three S0/S1 real L48/L47 pairs (Khan's Mantle,
-- Darktide Cape, Iridium Circle), and 17 constructed Holy pairs at L49
-- (Heal 10/20, Crit 1%/2%, Haste 10, MP5 10, Spirit 5, Stamina 15, Armor 126,
-- SpellPower 40 combined, Expertise, SpellPenetration, Intellect 5, Block
-- Chance, plain vs plain, and the two ladder TRADE_OFF pairs Heal 10 vs Int 9
-- and Heal 20 vs Int 9 + Spirit 5).
--
-- For each run the spec takes the CONTROL (Verdict.healerAuthority = nil:
-- today's ladder + legacy healer seams) and the AUTHORITY (the shipped answer)
-- on the same parsed stat tables, and prints:
--   1. runs, answered / fallback per context, the fallback rate and cause;
--   2. moved = control token ~= authority token, by context and transition,
--      with the before/after line for every moved fixture;
--   3. the owner's shield pair, decide level and evaluate level.
--
-- Totals are the owner's L49 character (design §9): level 49, pool 2735,
-- bonusHealing 205, crit 21.9, haste 15.0, regenCasting 0, Intellect 119,
-- Spirit 95, no measured Spirit slope; the L48/L47 rows use the same totals
-- at that level (MP5 and crit unchanged).
--
-- Measured on this tree: 22 x 3 = 66 runs, 21 answered / 1 fallback per
-- context (4.5%, the plain-vs-plain no-move pair: 63/66 = 95.5%); moved
-- 10 / 9 / 7 across leveling / dungeon / raid. The design's §13 prototype
-- corpus was a different 17 constructed fixtures and moved 11 / 9 / 9; the
-- answered/fallback rate is identical, the move counts differ with the
-- fixture mix (this corpus's two real L48 pairs and the L47 ring are
-- NOT_UPGRADE both ways, and one of the design's constructed rows is not
-- named). The numbers quoted in the PR body are the ones this spec prints.
--
-- Run from the repo root: lua5.1 tests/touchstone_s3_holy_healer_corpus_spec.lua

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
  print(("touchstone_s3_holy_healer_corpus_spec: %d checks, %d failed (cannot continue)"):format(checks, failed))
  os.exit(1)
end

-- ── Fixtures ────────────────────────────────────────────────────────────────
local function ownerTotals(lv)
  lv = lv or 49
  return { level = lv, pool = 2735, bonusHealing = 205, crit = 21.9, haste = 15.0,
    regenCasting = 0, stats = { Intellect = 119, Spirit = 95 } }
end
local function specFor(ctx, lv)
  return { class = "PALADIN", weightsKey = "holy", level = lv or 49, context = ctx,
    role = "spell", clientRole = "HEALER", profileSource = "talents", talentTree = "Holy",
    order = V.classRoleOrder("PALADIN", "spell") }
end
local function wrap(raw)
  local words, _, unmapped = V.apiStats(raw)
  return { words = words, unmapped = unmapped }
end

-- The owner's shields. The Wall's "+3 Mana per 5 sec." is not a spelling this
-- parser reads, so its MP5 = 3 enters through the client's own item-mod read
-- (ITEM_MOD_MANA_REGENERATION = "MP5"), which makes the parsed stat table the
-- S5-canonical one: { Armor = 126, Block = 3, Healing = 6, SpellDamage = 11,
-- MP5 = 3 }. Without it the dungeon/raid cells read "api read silent" (dungeon
-- -4.8% / band 5.1%, raid net loss) instead of the §12.1 table's numbers.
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
-- Constructed Holy pairs.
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
-- MP5 has no tooltip line this parser reads (gate 5 refuses "+10 MP5" as a
-- proc), so its fixture enters through the client's own item-mod read, the
-- same path `_totals` / item api takes: ITEM_MOD_MANA_REGENERATION = "MP5".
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

-- ── Run every fixture in every context ──────────────────────────────────────
local CONTEXTS = { "leveling", "dungeon", "raid" }
local function run(entry, ctx)
  local spec = specFor(ctx, entry.lv)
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
for _, ctx in ipairs(CONTEXTS) do
  results[ctx] = {}
  for i, entry in ipairs(CORPUS) do
    results[ctx][i] = run(entry, ctx)
  end
end

-- ── 1. Counts per context ───────────────────────────────────────────────────
local function tally(ctx)
  local t = { total = 0, answered = 0, fallback = 0, moved = 0, transitions = {},
    movedList = {}, fbCause = {} }
  for i, entry in ipairs(CORPUS) do
    local r = results[ctx][i]
    t.total = t.total + 1
    if r.answered then t.answered = t.answered + 1 else
      t.fallback = t.fallback + 1
      local cause = (type(r.fallback) == "table" and r.fallback.cause) or "?"
      t.fbCause[cause] = (t.fbCause[cause] or 0) + 1
    end
    local after = r.token or "FALLBACK"
    -- moved = the authority ANSWERED with a token the ladder did not give; a
    -- fallback is counted in the fallback column, not as a move.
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
for _, ctx in ipairs(CONTEXTS) do T[ctx] = tally(ctx) end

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

print("== S3 corpus: 22 fixtures x 3 contexts = 66 runs ==")
for _, ctx in ipairs(CONTEXTS) do
  local t = T[ctx]
  print(string.format("  %-8s total %d  answered %d  fallback %d (%.1f%%)  moved %d  [%s]",
    ctx, t.total, t.answered, t.fallback, t.fallback * 100 / t.total, t.moved, transText(t.transitions)))
  local causes = {}
  for _, k in ipairs(keysOf(t.fbCause)) do causes[#causes + 1] = k .. " " .. t.fbCause[k] end
  if #causes > 0 then print("           fallback causes: " .. table.concat(causes, ", ")) end
  for _, m in ipairs(t.movedList) do
    print(string.format("    moved %-28s %s -> %s | %s", m.label, m.before, m.after, m.reason))
  end
end

-- Optional full table (S3_CORPUS_VERBOSE=1 ./lua5.1 tests/touchstone_s3_holy_healer_corpus_spec.lua):
-- every fixture's control token and authority answer per context.
if type(os.getenv) == "function" and os.getenv("S3_CORPUS_VERBOSE") ~= nil then
  for _, ctx in ipairs(CONTEXTS) do
    for i, entry in ipairs(CORPUS) do
      local r = results[ctx][i]
      print(string.format("    row %-8s %-28s before=%-12s after=%-12s %s", ctx, entry.label,
        tostring(r.before), tostring(r.token or "FALLBACK"),
        tostring(r.clause or (type(r.fallback) == "table" and r.fallback.cause) or ""):sub(1, 90)))
    end
  end
end

-- ── 2. Pinned counts (the PR body quotes these) ─────────────────────────────
local ALL = { total = 0, answered = 0, fallback = 0, moved = 0 }
for _, ctx in ipairs(CONTEXTS) do
  ALL.total = ALL.total + T[ctx].total
  ALL.answered = ALL.answered + T[ctx].answered
  ALL.fallback = ALL.fallback + T[ctx].fallback
  ALL.moved = ALL.moved + T[ctx].moved
end
check(ALL.total == 66, "the corpus ran 22 x 3 = 66 runs (got " .. ALL.total .. ")")
check(T.leveling.answered + T.leveling.fallback == 22
  and T.dungeon.answered + T.dungeon.fallback == 22
  and T.raid.answered + T.raid.fallback == 22,
  "every context covers all 22 fixtures exactly once")
check(T.leveling.fallback == 1 and T.dungeon.fallback == 1 and T.raid.fallback == 1,
  "one fallback per context (the plain vs plain no-move pair) (got "
    .. T.leveling.fallback .. "/" .. T.dungeon.fallback .. "/" .. T.raid.fallback .. ")")
check(T.leveling.fbCause.moves_nothing == 1 and T.dungeon.fbCause.moves_nothing == 1
  and T.raid.fbCause.moves_nothing == 1,
  "the one fallback per context is moves_nothing")
check(ALL.answered == 63, "63 of 66 runs answered (95.5%) (got " .. ALL.answered .. ")")
-- The measured counts on THIS named corpus (the PR body quotes them): the
-- transition mix per context is pinned, not only the total, so a fixture or a
-- clause change that re-orders a move is visible.
-- Re-pinned Batch 2 audit B2 (Maxroll Dec 8, 2026 Holy Paladin leveling:
-- Healing Power > Intellect > Crit > Spirit).
check(T.leveling.moved == 7 and T.leveling.transitions["NOT_UPGRADE->UPGRADE"] == 1
  and T.leveling.transitions["UPGRADE->NOT_UPGRADE"] == 3
  and T.leveling.transitions["TRADE_OFF->UPGRADE"] == 2
  and T.leveling.transitions["TRADE_OFF->NOT_UPGRADE"] == 1,
  "leveling: 7 moved = NOT_UPGRADE->UPGRADE 1, TRADE_OFF->NOT_UPGRADE 1, TRADE_OFF->UPGRADE 2, UPGRADE->NOT_UPGRADE 3 (got "
    .. T.leveling.moved .. ": " .. transText(T.leveling.transitions) .. ")")
check(T.dungeon.moved == 8 and T.dungeon.transitions["UPGRADE->NOT_UPGRADE"] == 5
  and T.dungeon.transitions["TRADE_OFF->NOT_UPGRADE"] == 3,
  "dungeon: 8 moved = UPGRADE->NOT_UPGRADE 5, TRADE_OFF->NOT_UPGRADE 3 (got "
    .. T.dungeon.moved .. ": " .. transText(T.dungeon.transitions) .. ")")
check(T.raid.moved == 7 and T.raid.transitions["UPGRADE->NOT_UPGRADE"] == 4
  and T.raid.transitions["TRADE_OFF->UPGRADE"] == 2
  and T.raid.transitions["TRADE_OFF->NOT_UPGRADE"] == 1,
  "raid: 7 moved = UPGRADE->NOT_UPGRADE 4, TRADE_OFF->UPGRADE 2, TRADE_OFF->NOT_UPGRADE 1 (got "
    .. T.raid.moved .. ": " .. transText(T.raid.transitions) .. ")")

print(string.format("  ALL      total %d  answered %d  fallback %d  moved %d", ALL.total, ALL.answered,
  ALL.fallback, ALL.moved))

-- The owner's pair, both levels (design §12.1): decide level from the fixture
-- rows, evaluate level from the control/authority runs.
local function rowOf(ctx, label)
  for i, entry in ipairs(CORPUS) do
    if entry.label == label then return results[ctx][i], entry end
  end
  return nil
end
do
  local OWNER_TAIL = " (Armor, Block, Spell Damage, Spirit not measured for healers)"
  local EXPECT = {
    { ctx = "leveling", label = "shield Wall vs Prophet", before = "TRADE_OFF", token = "NOT_UPGRADE",
      clause = "about even (healing +0.3% · band ±0.1%)" .. OWNER_TAIL },
    { ctx = "dungeon", label = "shield Wall vs Prophet", before = "TRADE_OFF", token = "NOT_UPGRADE",
      clause = "about even (healing -4.2% · band ±4.5%)" .. OWNER_TAIL },
    { ctx = "raid", label = "shield Wall vs Prophet", before = "TRADE_OFF", token = "UPGRADE",
      clause = "healing +1.8%" .. OWNER_TAIL },
    { ctx = "leveling", label = "shield Prophet vs Wall", before = "UPGRADE", token = "NOT_UPGRADE",
      clause = "net loss (healing -0.3%)" .. OWNER_TAIL },
    { ctx = "dungeon", label = "shield Prophet vs Wall", before = "UPGRADE", token = "NOT_UPGRADE",
      clause = "about even (healing +4.8% · band ±5.1%)" .. OWNER_TAIL },
    { ctx = "raid", label = "shield Prophet vs Wall", before = "TRADE_OFF", token = "UPGRADE",
      clause = "healing +4.8%" .. OWNER_TAIL },
  }
  for _, e in ipairs(EXPECT) do
    local r = rowOf(e.ctx, e.label)
    check(type(r) == "table", "owner row present: " .. e.label .. " " .. e.ctx)
    if type(r) == "table" then
      check(r.before == e.before, "owner " .. e.label .. " " .. e.ctx .. ": control " .. e.before
        .. " (got " .. tostring(r.before) .. " " .. tostring(r.beforeReason):sub(1, 80) .. ")")
      check(r.token == e.token, "owner " .. e.label .. " " .. e.ctx .. ": token " .. e.token
        .. " (got " .. tostring(r.token) .. ")")
      check(r.clause == e.clause, "owner " .. e.label .. " " .. e.ctx .. ": clause exact (got "
        .. tostring(r.clause) .. ")")
    end
  end
  check(rowOf("leveling", "shield Wall vs Prophet").token == rowOf("leveling", "shield Wall vs Prophet").token,
    "the owner's pair is stable in one process")
end

-- The plain vs plain row is the one fallback: no token, cause moves_nothing.
do
  local r = rowOf("dungeon", "plain vs plain")
  check(type(r) == "table" and r.answered == false and type(r.fallback) == "table"
    and r.fallback.cause == "moves_nothing" and r.fallback.suffix == false,
    "plain vs plain: the one fallback per context is moves_nothing with no A3 sentence")
end

print(("touchstone_s3_holy_healer_corpus_spec: %d check(s), %d failed%s"):format(
  checks, failed, failed == 0 and " — ok" or ""))
os.exit(failed == 0 and 0 or 1)
