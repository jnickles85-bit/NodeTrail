-- touchstone_s3_caster_authority_corpus_spec.lua — card t_57da37c2 (S3 caster),
-- design §13 and §15.1: THE CORPUS COUNTS for the PR body on a fixed, named corpus.
--
-- The corpus is 26 fixtures x 3 contexts (leveling / dungeon / raid) = 78 runs
-- per profile, run for MAGE fire, WARLOCK affliction and PRIEST shadow
-- (3 x 78 = 234 runs): the four real L48 directions of the two repo items
-- (Berylline Pads / Khan's Mantle, Wild Leather Cloak of the Physician /
-- Darktide Cape), plus 22 constructed caster pairs at L49.
--
-- For each run the spec takes the CONTROL (Verdict.casterAuthority = nil:
-- today's ladder + the legacy caster seams) and the AUTHORITY (the shipped
-- answer) on the same parsed stat tables, and prints:
--   1. runs, answered / fallback per context, the fallback rate and cause;
--   2. moved = control token ~= authority token, by context and transition,
--      with the before/after line for every moved fixture;
--   3. the legacy-model-answered count (runs where the control answer came
--      from the caster model through the legacy gate-9 seam);
--   4. the real L48 pairs per profile.
--
-- Totals are the declared L49 baseline (design §9): level 49, spellPower 180,
-- crit 10.0, hit 3.0, haste 4.0; Intellect 160, Stamina 210, Spirit 120,
-- Armor 2400. The L48 rows use the same baseline at level 48. These are inputs
-- for the anchors, not a claim about the owner's character (F1: no owner scan).
--
-- Run from the repo root: lua5.1 tests/touchstone_s3_caster_authority_corpus_spec.lua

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
function UnitClass(unit) if unit == "player" then return "Mage", "MAGE", 8 end end
function UnitLevel(unit) if unit == "player" then return 49 end end
function UnitName(unit) if unit == "player" then return "Mightie Cast" end end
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
loadFile(MODELS .. "Caster.lua", "Caster.lua")
loadFile(MODELS .. "CasterAuthority.lua", "CasterAuthority.lua")
loadFile(MODELS .. "Healer.lua", "Healer.lua")
loadFile(MODELS .. "HealerAuthority.lua", "HealerAuthority.lua")
local CA = _G.ChestAdvisor
local V = _G.Verdict
if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end
local Cst = pkg.Models and pkg.Models.Caster
local CAu = pkg.Models and pkg.Models.CasterAuthority
check(type(CA) == "table" and type(V) == "table" and type(Cst) == "table" and type(CAu) == "table",
  "the shipped stack + the Caster authority load")
if type(V) ~= "table" or type(CAu) ~= "table" then
  print(("touchstone_s3_caster_authority_corpus_spec: %d checks, %d failed (cannot continue)"):format(checks, failed))
  os.exit(1)
end

-- ── Fixtures ────────────────────────────────────────────────────────────────
local function baseTotals(lv)
  lv = lv or 49
  return { level = lv, caster = { spellPower = 180, crit = 10.0, hit = 3.0, haste = 4.0, level = lv },
    bonusDamage = 180, crit = 10.0, haste = 4.0,
    stats = { Intellect = 160, Stamina = 210, Spirit = 120, Armor = 2400 } }
end
local function specFor(prof, ctx, lv)
  local s = { class = prof[1], weightsKey = prof[2], level = lv or 49, context = ctx,
    role = "spell", clientRole = "DAMAGER", profileSource = "talents",
    order = V.classRoleOrder(prof[1], "spell") }
  return s
end
local function wrap(raw)
  local words, _, unmapped = V.apiStats(raw)
  return { words = words, unmapped = unmapped }
end

-- The real repo items (the S0/S1/S2/S3 fixtures).
local KHAN = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather", "194 Armor", "+12 Agility", "Durability 50 / 50" }
local PADS = { "Berylline Pads", "Soulbound", "Shoulder", "Cloth", "39 Armor", "+5 Stamina", "+10 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7.", "Durability 48 / 50" }
local CAPE = { "Darktide Cape", "Soulbound", "Back", "28 Armor", "+6 Agility", "+7 Stamina" }
local CLOAK = { "Wild Leather Cloak of the Physician", "Soulbound", "Back", "33 Armor", "+9 Stamina", "+5 Intellect",
  "Equip: Increases healing done by up to 8 and damage done by up to 3 for all magical spells and effects.",
  "Requires Level 45" }
-- Constructed caster pairs.
local PLAIN = { "Test Shoulder Plain", "Plate", "400 Armor" }
local SP10 = { "Test Shoulder SP10", "Plate", "400 Armor",
  "Equip: Increases damage and healing done by magical spells and effects by up to 10." }
local SP12 = { "Test Shoulder SP12", "Plate", "400 Armor",
  "Equip: Increases damage and healing done by magical spells and effects by up to 12." }
local SP20 = { "Test Shoulder SP20", "Plate", "400 Armor",
  "Equip: Increases damage and healing done by magical spells and effects by up to 20." }
local SP21 = { "Test Shoulder SP21", "Plate", "400 Armor",
  "Equip: Increases damage and healing done by magical spells and effects by up to 21." }
local CRIT14 = { "Test Shoulder Crit1", "Plate", "400 Armor",
  "Equip: Improves your chance to get a critical strike by 1%." }
local CRIT28 = { "Test Shoulder Crit2", "Plate", "400 Armor",
  "Equip: Improves your chance to get a critical strike by 2%." }
local HASTE10 = { "Test Shoulder Haste", "Plate", "400 Armor", "+10 Haste Rating" }
local HIT10 = { "Test Shoulder Hit", "Plate", "400 Armor", "+10 Hit Rating" }
local HIT20 = { "Test Shoulder Hit20", "Plate", "400 Armor", "+20 Hit Rating" }
local INT10 = { "Test Shoulder Int10", "Plate", "400 Armor", "+10 Intellect" }
local INT5 = { "Test Shoulder Int5", "Plate", "400 Armor", "+5 Intellect" }
local SPI10 = { "Test Shoulder Spi10", "Plate", "400 Armor", "+10 Spirit" }
local SPI5 = { "Test Shoulder Spi5", "Plate", "400 Armor", "+5 Spirit" }
local STA15 = { "Test Shoulder Sta15", "Plate", "400 Armor", "+15 Stamina" }
local ARMOR126 = { "Test Shoulder Armor", "Plate", "526 Armor" }
local HEAL22 = { "Test Shoulder Heal22", "Plate", "400 Armor",
  "Equip: Increases healing done by spells and effects by up to 22." }
local HEAL6SD11 = { "Test Shoulder Heal6SD11", "Plate", "400 Armor",
  "Equip: Increases healing done by up to 6 and damage done by up to 11 for all magical spells and effects." }
local PEN5 = { "Test Shoulder Pen", "Plate", "400 Armor", "+5 Spell Penetration" }
local FROST20 = { "Test Shoulder Frost20", "Plate", "400 Armor",
  "Equip: Increases damage done by Frost spells and effects by up to 20." }
local GLOVE_SWORD = { "Glove of the Sword", "Soulbound", "Hands", "Plate", "300 Armor", "+5 Sword Skill" }
local GLOVE_PLAIN = { "Plain Glove", "Soulbound", "Hands", "Plate", "300 Armor" }
local INT10_SP20 = { "Test Shoulder SP20Crit2", "Plate", "400 Armor",
  "Equip: Increases damage and healing done by magical spells and effects by up to 20.",
  "Equip: Improves your chance to get a critical strike by 2%." }
local INT5_SPI5 = { "Test Shoulder Int5Spi5", "Plate", "400 Armor", "+5 Intellect", "+5 Spirit" }
local MP5 = { "MP5 item", "Plate", "400 Armor", "+5 Mana per 5 sec." }
local MP5_API = { candidate = wrap({ ITEM_MOD_MANA_REGENERATION = 5 }), worn = wrap({}) }

local CORPUS = {
  { label = "L48 Pads vs Khan", slot = "Shoulder", lv = 48, cand = PADS, eq = KHAN },
  { label = "L48 Khan vs Pads", slot = "Shoulder", lv = 48, cand = KHAN, eq = PADS },
  { label = "L48 Cloak vs Cape", slot = "Back", lv = 48, cand = CLOAK, eq = CAPE },
  { label = "L48 Cape vs Cloak", slot = "Back", lv = 48, cand = CAPE, eq = CLOAK },
  { label = "SP 21 vs SP 20 + Crit 2%", slot = "Shoulder", lv = 49, cand = SP21, eq = INT10_SP20 },
  { label = "SP 10 vs plain", slot = "Shoulder", lv = 49, cand = SP10, eq = PLAIN },
  { label = "Crit 1% vs plain", slot = "Shoulder", lv = 49, cand = CRIT14, eq = PLAIN },
  { label = "Crit 2% vs plain", slot = "Shoulder", lv = 49, cand = CRIT28, eq = PLAIN },
  { label = "Haste 10 vs plain", slot = "Shoulder", lv = 49, cand = HASTE10, eq = PLAIN },
  { label = "Hit 1% vs plain", slot = "Shoulder", lv = 49, cand = HIT10, eq = PLAIN },
  { label = "Hit 1% vs Crit 1%", slot = "Shoulder", lv = 49, cand = HIT10, eq = CRIT14 },
  { label = "Hit 2% vs SP 12", slot = "Shoulder", lv = 49, cand = HIT20, eq = SP12 },
  { label = "Intellect 10 vs plain", slot = "Shoulder", lv = 49, cand = INT10, eq = PLAIN },
  { label = "Int 10 vs SP 6", slot = "Shoulder", lv = 49, cand = INT10, eq = { "SP6", "Plate", "400 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 6." } },
  { label = "Spirit 10 vs plain", slot = "Shoulder", lv = 49, cand = SPI10, eq = PLAIN },
  { label = "Stamina 15 vs plain", slot = "Shoulder", lv = 49, cand = STA15, eq = PLAIN },
  { label = "MP5 5 vs plain", slot = "Shoulder", lv = 49, cand = MP5, eq = PLAIN, api = MP5_API },
  { label = "Armor 126 vs plain", slot = "Shoulder", lv = 49, cand = ARMOR126, eq = PLAIN },
  { label = "Healing 22 vs plain", slot = "Shoulder", lv = 49, cand = HEAL22, eq = PLAIN },
  { label = "Heal 6 + SD 11 vs plain", slot = "Shoulder", lv = 49, cand = HEAL6SD11, eq = PLAIN },
  { label = "SpellPen 5 vs plain", slot = "Shoulder", lv = 49, cand = PEN5, eq = PLAIN },
  { label = "Frost Power 20 vs plain", slot = "Shoulder", lv = 49, cand = FROST20, eq = PLAIN },
  { label = "Sword Skill 5 glove", slot = "Hands", lv = 49, cand = GLOVE_SWORD, eq = GLOVE_PLAIN },
  { label = "Spirit 5 + Int 5 vs plain", slot = "Shoulder", lv = 49, cand = INT5_SPI5, eq = PLAIN },
  { label = "Crit 1% vs Haste 1%", slot = "Shoulder", lv = 49, cand = CRIT14, eq = HASTE10 },
  { label = "plain vs plain", slot = "Shoulder", lv = 49, cand = PLAIN, eq = PLAIN },
}
check(#CORPUS == 26, "the corpus is 26 fixtures (got " .. #CORPUS .. ")")

local PROFILES = {
  { "MAGE", "fire" }, { "WARLOCK", "affliction" }, { "PRIEST", "shadow" },
}
local CONTEXTS = { "leveling", "dungeon", "raid" }

local function run(prof, entry, ctx)
  local spec = specFor(prof, ctx, entry.lv)
  local tot = baseTotals(entry.lv)
  local apiC = entry.api and entry.api.candidate or nil
  local apiW = entry.api and entry.api.worn or nil
  -- control: today's ladder + legacy caster seams
  local saved = V.casterAuthority
  V.casterAuthority = nil
  local bv, br, bd = V.evaluate(entry.cand, entry.eq, spec, entry.api, entry.slot, tot)
  V.casterAuthority = saved
  -- authority: the same parsed stat tables through CAu.decide
  local cstats = V.statTable(entry.cand, "candidate", apiC) or {}
  local estats = V.statTable(entry.eq, "worn", apiW) or {}
  local at, ac, ad, afb = CAu.decide(cstats, estats, spec, tot, entry.slot)
  local legacyModel = type(bd) == "table" and type(bd.arbitration) == "table"
    and bd.arbitration.model == "caster"
  return {
    before = bv, beforeReason = br,
    token = at, clause = ac,
    detail = type(ad) == "table" and ad.casterAuthority or nil,
    fallback = afb,
    answered = at ~= nil,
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
        beforeReason = tostring(r.beforeReason), reason = r.clause or "?",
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

print("== S3 caster corpus: 26 fixtures x 3 contexts x 3 profiles = 234 runs ==")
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
    for _, m in ipairs(t.movedList) do
      print(string.format("    moved %-28s %s -> %s | %s", m.label, m.before, m.after, m.reason))
    end
  end
end

-- Optional full table (S3_CORPUS_VERBOSE=1 ...): every fixture per profile/context.
if type(os.getenv) == "function" and os.getenv("S3_CORPUS_VERBOSE") ~= nil then
  for _, prof in ipairs(PROFILES) do
    for _, ctx in ipairs(CONTEXTS) do
      for i, entry in ipairs(CORPUS) do
        local r = results[prof[2]][ctx][i]
        print(string.format("    row %-13s %-8s %-28s before=%-12s after=%-12s %s", prof[2], ctx, entry.label,
          tostring(r.before), tostring(r.token or "FALLBACK"),
          tostring(r.clause or (type(r.fallback) == "table" and r.fallback.cause) or ""):sub(1, 90)))
      end
    end
  end
end

local function rowOf(profKey, ctx, label)
  for i, entry in ipairs(CORPUS) do
    if entry.label == label then return results[profKey][ctx][i], entry end
  end
  return nil
end

-- ── 2. Pinned counts (the PR body quotes these) ─────────────────────────────
-- Measured on this named corpus (26 fixtures x 3 contexts x 3 profiles = 234
-- runs): the design's §13 prototype corpus was a slightly different fixture
-- mix, so the moved/transition numbers differ with the mix (the answered /
-- fallback rate is identical: 24 / 2 per context per profile). The numbers
-- quoted in the PR body are the ones this spec prints and pins.
local PINNED = {
  ["fire"] = {
    leveling = { moved = 9, un = 5, tn = 4, tu = 0, legacy = 5 },
    dungeon = { moved = 8, un = 4, tn = 4, tu = 0, legacy = 5 },
    raid = { moved = 8, un = 4, tn = 4, tu = 0, legacy = 5 },
  },
  ["affliction"] = {
    leveling = { moved = 6, un = 2, tn = 4, tu = 0, legacy = 5 },
    dungeon = { moved = 8, un = 4, tn = 4, tu = 0, legacy = 5 },
    raid = { moved = 8, un = 4, tn = 4, tu = 0, legacy = 5 },
  },
  ["shadow"] = {
    -- Re-pinned Dec 22, 2026 (Priest PR 2): Spell Penetration's tier is
    -- retired to named-unmeasured, so one fewer corpus pair moves in each
    -- context (moved 8 -> 7: UPGRADE->NOT_UPGRADE 4 -> 3, plus a
    -- NOT_UPGRADE->UPGRADE the pin fields do not enumerate). Fire and
    -- Affliction rows above are byte-identical — the movement is the
    -- Pen-decided / tier-renumbering mechanism, Shadow only.
    leveling = { moved = 7, un = 3, tn = 3, tu = 0, legacy = 4 },
    dungeon = { moved = 7, un = 3, tn = 3, tu = 0, legacy = 4 },
    raid = { moved = 7, un = 3, tn = 3, tu = 0, legacy = 4 },
  },
}
local ALL = { total = 0, answered = 0, fallback = 0, moved = 0 }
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
    check(t.total == 26, "N. " .. key .. " " .. ctx .. ": 26 fixtures (got " .. t.total .. ")")
    check(t.answered == 24 and t.fallback == 2,
      "N. " .. key .. " " .. ctx .. ": 24 answered / 2 fallback (got " .. t.answered .. "/" .. t.fallback .. ")")
    check(t.fbCause.moves_nothing == 1 and t.fbCause.moves_unpriced == 1,
      "N. " .. key .. " " .. ctx .. ": the two fallbacks are plain-vs-plain (moves_nothing) and the sword-skill glove (moves_unpriced) (got "
        .. transText(t.fbCause) .. ")")
    check(p ~= nil and t.moved == p.moved, "N. " .. key .. " " .. ctx .. ": moved " .. tostring(p and p.moved)
      .. " (got " .. t.moved .. ")")
    check(p ~= nil and (t.transitions["UPGRADE->NOT_UPGRADE"] or 0) == p.un
      and (t.transitions["TRADE_OFF->NOT_UPGRADE"] or 0) == p.tn
      and (t.transitions["TRADE_OFF->UPGRADE"] or 0) == p.tu,
      "N. " .. key .. " " .. ctx .. ": transitions pinned (got " .. transText(t.transitions) .. ")")
    check(p ~= nil and t.legacy == p.legacy, "N. " .. key .. " " .. ctx .. ": legacy-model-answered "
      .. tostring(p and p.legacy) .. " (got " .. t.legacy .. ")")
  end
end
check(ALL.total == 234, "the corpus ran 26 x 3 x 3 = 234 runs (got " .. ALL.total .. ")")
check(ALL.answered == 216 and ALL.fallback == 18,
  "216 of 234 runs answered (92.3%), 18 fallback (7.7%) (got " .. ALL.answered .. "/" .. ALL.fallback .. ")")
print(string.format("  ALL      total %d  answered %d  fallback %d  moved %d", ALL.total, ALL.answered,
  ALL.fallback, ALL.moved))

-- ── 3. The real L48 pairs per profile ───────────────────────────────────────
local REAL = {
  ["fire"] = {
    pads = "caster DPS +1.3% (Agility, Stamina, Armor not measured for casters)",
    cloak = "caster DPS +0.6% (Agility, Stamina, Armor, Healing not measured for casters)",
  },
  ["affliction"] = {
    pads = "caster DPS +1.4% (Agility, Stamina, Armor not measured for casters)",
    cloak = "caster DPS +0.6% (Agility, Stamina, Armor, Healing not measured for casters)",
  },
  ["shadow"] = {
    pads = "caster DPS +1.4% (Agility, Stamina, Armor not measured for casters)",
    cloak = "caster DPS +0.6% (Agility, Stamina, Armor, Healing not measured for casters)",
  },
}
for _, prof in ipairs(PROFILES) do
  local key = prof[2]
  for _, ctx in ipairs(CONTEXTS) do
    local pads = rowOf(key, ctx, "L48 Pads vs Khan")
    local cloak = rowOf(key, ctx, "L48 Cloak vs Cape")
    local khan = rowOf(key, ctx, "L48 Khan vs Pads")
    local cape = rowOf(key, ctx, "L48 Cape vs Cloak")
    check(pads.before == "UPGRADE" and pads.token == "UPGRADE" and pads.clause == REAL[key].pads,
      "R. " .. key .. " " .. ctx .. " Pads vs Khan: " .. REAL[key].pads .. " (got " .. tostring(pads.token)
        .. " | " .. tostring(pads.clause) .. ", control " .. tostring(pads.before) .. ")")
    check(cloak.before == "UPGRADE" and cloak.token == "UPGRADE" and cloak.clause == REAL[key].cloak,
      "R. " .. key .. " " .. ctx .. " Cloak vs Cape: " .. REAL[key].cloak .. " (got " .. tostring(cloak.token)
        .. " | " .. tostring(cloak.clause) .. ", control " .. tostring(cloak.before) .. ")")
    check(khan.token == "NOT_UPGRADE" and khan.clause:find("^net loss %(caster DPS %-1%.[0-9]%%%)", 1) ~= nil,
      "R. " .. key .. " " .. ctx .. " Khan vs Pads: net loss (got " .. tostring(khan.token) .. " | "
        .. tostring(khan.clause) .. ")")
    check(cape.token == "NOT_UPGRADE" and cape.clause:find("^net loss %(caster DPS %-0%.[0-9]%%%)", 1) ~= nil,
      "R. " .. key .. " " .. ctx .. " Cape vs Cloak: net loss (got " .. tostring(cape.token) .. " | "
        .. tostring(cape.clause) .. ")")
  end
end

-- ── 4. The two fallback rows per profile/context ────────────────────────────
for _, prof in ipairs(PROFILES) do
  local key = prof[2]
  for _, ctx in ipairs(CONTEXTS) do
    local plain = rowOf(key, ctx, "plain vs plain")
    check(plain.answered == false and type(plain.fallback) == "table"
      and plain.fallback.cause == "moves_nothing" and plain.fallback.suffix == false
      and plain.fallback.word == nil,
      "F. " .. key .. " " .. ctx .. " plain vs plain: moves_nothing, no A3 sentence (got "
        .. tostring(plain.fallback and plain.fallback.cause) .. ")")
    local glove = rowOf(key, ctx, "Sword Skill 5 glove")
    check(glove.answered == false and type(glove.fallback) == "table"
      and glove.fallback.cause == "moves_unpriced" and glove.fallback.word == "WeaponSkill"
      and glove.fallback.suffix == true,
      "F. " .. key .. " " .. ctx .. " sword glove: moves_unpriced naming WeaponSkill with the A3 sentence (got "
        .. tostring(glove.fallback and glove.fallback.cause) .. "/" .. tostring(glove.fallback and glove.fallback.word) .. ")")
  end
end

print(("touchstone_s3_caster_authority_corpus_spec: %d check(s), %d failed%s"):format(
  checks, failed, failed == 0 and " — ok" or ""))
os.exit(failed == 0 and 0 or 1)
