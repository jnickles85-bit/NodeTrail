-- priest_pr2_ladders_spec.lua — Priest PR 2: the ladder ruling
-- (owner's ruling, Dec 22, 2026; Priest reference dossier C-21/C-23/C-22;
-- docs/touchstone-divergences.md §11).
--
-- Pins:
--   A. Holy's compiled tiers stand Healing Power -> Intellect -> Spirit ->
--      MP5 -> Crit -> Haste -> Stamina in ALL THREE contexts (the Wowhead
--      order from the dossier, C-21; Spirit above MP5 by the owner's
--      ruling, against the page's own numbering; Stamina last, unchanged).
--   B. Shadow's compiled tiers rank NO Spell Penetration in any context:
--      raid/dungeon stand Hit -> Haste -> Spell Damage & Shadow Damage ->
--      Crit -> Intellect -> Spirit -> Stamina (7 tiers); leveling tier 4
--      is Intellect ALONE (Pen was bundled with it; Intellect is intact,
--      unmoved). The PRIEST.shadow profile caveat names Penetration as
--      named-not-measured.
--   C. The StatOrders register rows WH-holy-pr and WH-shadow carry the
--      same two orders in the register's vocabulary (Holy gains Haste);
--      WH-disc is byte-identical to its pin sequence (deliberately NOT
--      reconciled in this PR — a separate unruled question, pile 3).
--   D. Confinement: Discipline's compiled tiers are byte-identical to
--      base in all three contexts, and the Pen retirement is Priest-only
--      (Frost still ranks Spell Penetration).
--
-- Red-on-base contract: on unmodified main (81e74e2) this spec fails on
-- EXACTLY the A/B/C assertions (Holy sequences, Shadow Pen absence +
-- sequences + caveat, the two register rows). Every D pin passes on BOTH
-- base and head: they are the confinement proof, not filler.
--
-- Run from the repo root:  lua5.1 tests/priest_pr2_ladders_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

_G.UnitLevel = function() return 60 end
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
check(type(V) == "table", "Verdict loads")
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local SO = _G.StatOrders
check(type(SO) == "table" and type(SO.CLAIMS) == "table", "StatOrders loads")

local function prof(class, key, ctx, level)
  local s = { class = class, weightsKey = key, context = ctx, level = level or 60 }
  return V.profileFor(s), s
end

local function statSeq(p)
  local out = {}
  for _, t in ipairs(p and p.tiers or {}) do
    out[#out + 1] = table.concat(t.stats or {}, "+")
  end
  return table.concat(out, ",")
end

local function nameSeq(p)
  local out = {}
  for _, t in ipairs(p and p.tiers or {}) do out[#out + 1] = t.name end
  return table.concat(out, ",")
end

local function hasWord(p, word)
  for _, t in ipairs(p and p.tiers or {}) do
    for _, w in ipairs(t.stats or {}) do
      if w == word then return true end
    end
  end
  return false
end

local function seqEq(a, b)
  if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
  for i = 1, #a do if a[i] ~= b[i] then return false end end
  return true
end

-- ── A. Holy: the ruled order in all three contexts ─────────────────────
local HOLY_STATS = "Healing,Intellect,Spirit,MP5,Crit,Haste,Stamina"
local HOLY_NAMES = "Healing Power,Intellect,Spirit,MP5,Crit,Haste,Stamina"
for _, ctx in ipairs({ "raid", "dungeon" }) do
  local p = prof("PRIEST", "holy", ctx)
  check(type(p) == "table" and statSeq(p) == HOLY_STATS,
    "A. Holy " .. ctx .. " tiers are HP > Int > Spirit > MP5 > Crit > Haste > Sta (got "
      .. statSeq(p) .. ")")
  check(type(p) == "table" and nameSeq(p) == HOLY_NAMES,
    "A. Holy " .. ctx .. " tier names match the ruled order")
end
do
  local lv = prof("PRIEST", "holy", "leveling", 40)
  check(type(lv) == "table" and statSeq(lv) == HOLY_STATS,
    "A. Holy leveling tiers are HP > Int > Spirit > MP5 > Crit > Haste > Sta (got "
      .. statSeq(lv) .. ")")
  check(type(lv) == "table" and nameSeq(lv) == HOLY_NAMES,
    "A. Holy leveling tier names match the ruled order")
end

-- ── B. Shadow: Penetration unranked, named; Intellect intact ───────────
-- Batch 4 PR 6 (B4-71 / C2-7 / PRI-06, Wowhead 2026-12-08): Crit ranks #2,
-- Spell Damage/Shadow #3, Haste #4.
local SHADOW_STATS = "Hit,Crit,SpellDamage+SpellPower+ShadowPower,Haste,Intellect,Spirit,Stamina"
for _, ctx in ipairs({ "raid", "dungeon" }) do
  local p = prof("PRIEST", "shadow", ctx)
  check(type(p) == "table" and statSeq(p) == SHADOW_STATS,
    "B. Shadow " .. ctx .. " tiers are Hit > Crit > Damage > Haste > Int > Spirit > Sta (got "
      .. statSeq(p) .. ")")
  check(type(p) == "table" and #p.tiers == 7,
    "B. Shadow " .. ctx .. " carries 7 tiers (Pen tier deleted, none other)")
  check(type(p) == "table" and not hasWord(p, "SpellPenetration"),
    "B. Shadow " .. ctx .. " ranks no Spell Penetration")
end
do
  local lv = prof("PRIEST", "shadow", "leveling", 40)
  check(type(lv) == "table" and not hasWord(lv, "SpellPenetration"),
    "B. Shadow leveling ranks no Spell Penetration")
  check(type(lv) == "table" and #lv.tiers == 2,
    "B. Shadow leveling carries 2 Maxroll tiers (Spirit & Spell Damage > Intellect & Stamina)")
  local t2 = type(lv) == "table" and lv.tiers[2] or nil
  check(type(t2) == "table" and t2.name == "Intellect & Stamina" and #t2.stats == 2
      and t2.stats[1] == "Intellect" and t2.stats[2] == "Stamina",
    "B. Shadow leveling tier 2 carries Intellect & Stamina (Pen removed)")
  local raid = prof("PRIEST", "shadow", "raid")
  check(type(raid) == "table" and raid.caveat
      == "Spell Penetration is named, not measured: it is not ranked for Shadow and no price is invented for it.",
    "B. PRIEST.shadow caveat names Penetration as named-not-measured")
end

-- ── C. The register carries the same two orders; WH-disc untouched ─────
local holyOrder = SO.get("Raid", "PRIEST", "Holy")
check(seqEq(holyOrder, { "Healing Power", "Intellect", "Spirit",
    "Mana per 5 seconds", "Spell Critical Strike Chance", "Haste", "Stamina" }),
  "C. WH-holy-pr register row is the ruled Holy order (Haste added)")
local shadowOrder = SO.get("Raid", "PRIEST", "Shadow")
check(seqEq(shadowOrder, { "Hit Chance until 17%", "Haste",
    "Spell Damage (Shadow Damage)", "Spell Critical Strike Chance",
    "Intellect", "Spirit", "Stamina" }),
  "C. WH-shadow register row is the ruled Shadow order (Haste in, Pen never in)")
local discOrder = SO.get("Raid", "PRIEST", "Discipline")
check(seqEq(discOrder, { "Healing Power", "Intellect", "Spirit",
    "Critical Strike Chance", "Spell Damage", "Stamina" }),
  "C. WH-disc register row is byte-identical to its pin sequence (deliberately untouched)")

-- ── D. Confinement: Disc tiers unchanged; Pen retirement is Priest-only ─
local DISC_STATS = "Healing,Crit,MP5,Intellect,Haste,Spirit,Stamina"
for _, ctx in ipairs({ "raid", "dungeon" }) do
  local p = prof("PRIEST", "disc", ctx)
  check(type(p) == "table" and statSeq(p) == DISC_STATS,
    "D. Disc " .. ctx .. " tiers are unchanged (got " .. statSeq(p) .. ")")
end
do
  local lv = prof("PRIEST", "disc", "leveling", 40)
  check(type(lv) == "table" and statSeq(lv) == "Spirit+SpellPower+SpellDamage+Healing,Intellect+Stamina",
    "D. Disc leveling tiers are the Maxroll Dec 2026 order (got " .. statSeq(lv) .. ")")
  local frost = prof("MAGE", "frost", "raid")
  check(type(frost) == "table" and not hasWord(frost, "SpellPenetration"),
    "D. Frost ranks no Spell Penetration after Batch 2 Ruling 5")
  local enh = prof("SHAMAN", "enhancement", "raid")
  check(type(enh) == "table" and enh.caveat
      == "Hit past the listed 8% melee minimum is not scored. Spell Penetration is named, not measured: it is not ranked for Enhancement Shaman and no price is invented for it.",
    "D. The Enhancement caveat carries both the Hit note and the Spell Penetration note")
end

print(string.format("%d checks, %d failed", checks, failed))
os.exit(failed == 0 and 0 or 1)
