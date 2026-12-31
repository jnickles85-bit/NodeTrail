-- touchstone_cotl_naming_spec.lua — LIST-ATTRIBUTED NAMING FOR A
-- DECIDING INTELLECT (v0.3.61-beta; Jeremy's ruling, Dec 5, 2026).
--
-- The two Retribution lists rank Intellect BECAUSE of Champion of the
-- Light — the fork talent converting 60% of Intellect to spell damage
-- (Jeremy's own 5/5 read, in game, Dec 5). Both sources say so in
-- their own words: the Wowhead Retribution page's notes
-- (data/wowhead_stat_priorities.md: "Champion of the Light currently
-- converts 60% of Intellect to Spell Power at 3/3") and the compiled
-- priorities doc the leveling order is transcribed from
-- (docs/forever-l60-stat-priorities-2026-11-29.txt, Retribution
-- notes: "Champion of the Light converts 60% of Intellect to Spell
-- Power"). Jeremy ruled the reason line should say so, attributed to
-- the list: "Intellect (ranked for Champion of the Light)". The
-- runtime talent-rank read can come later; the wording is the list's,
-- not a claim about the character's talents.
--
-- WHAT THIS PINS:
--   1. THE JAILER PAIR (Jailer's Discarded Chain vs Lilac Sash, Ret,
--      Jeremy's L40 pools) on BOTH lists: decided by Intellect, with
--      the parenthetical — and detail.decidedBy still the bare word
--      "Intellect" (other surfaces consume the name). RE-PINNED at
--      v0.3.62-beta (Jeremy's ruling, Dec 5, 2026): the pair itself
--      now converts to Trade-off under the fence extension with the
--      H3 guard — the fixture he pinned as Trade-off landing with
--      its fix (tests/touchstone_fence_extension_spec.lua section
--      A). The naming assertions are unchanged in substance: the
--      parenthetical rides the converted line, decidedBy stays bare.
--   2. A Trade-off decided by Intellect carries it too (the
--      orderReason trade-off branch, via the pool fence's conversion).
--   3. Negative controls: an Intellect decider on a list with no such
--      source evidence (Balance) is NOT annotated; a Ret pair decided
--      by another stat is NOT annotated.
-- The flag is data (profile.intellectCotl), set only on the two Ret
-- tables, each with its source evidence in a comment at the table.
--
-- Run from the repo root:  lua5.1 tests/touchstone_cotl_naming_spec.lua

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

_G.UnitLevel = function() return 40 end
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()

local POOL40 = { Strength = 83, Agility = 53, Stamina = 169,
  Intellect = 136, Spirit = 128, Armor = 765, Healing = 62,
  SpellDamage = 55 }
local JAILER = { Armor = 136, Stamina = 7, AttackPower = 12 }
local LILAC = { Armor = 43, Intellect = 9, Spirit = 3 }
local WANT = "decided by Intellect (ranked for Champion of the Light)"
  .. " [Retribution (talents)]"
-- The Jailer pair's line since v0.3.62-beta: the fence extension's
-- conversion of the same verdict, the parenthetical riding it.
local MINUS = "\226\136\146" -- U+2212, the trade-off text's minus
local RET_CAVEAT = " — Spell Penetration is named, not measured: it is not ranked for Retribution and no price is invented for it."
local WANT62 = {
  raid = WANT .. " — +Attack Power, +Stamina vs " .. MINUS
    .. "Intellect" .. RET_CAVEAT .. " — the 9 Intellect you'd give up is only 7% "
    .. "of the 136 Intellect you have, and the 7 Stamina you'd gain "
    .. "is 4% of the 169 Stamina you have, so the loss does not settle it",
  dungeon = WANT .. " — +Attack Power, +Stamina vs " .. MINUS
    .. "Intellect" .. RET_CAVEAT .. " — the 9 Intellect you'd give up is only 7% "
    .. "of the 136 Intellect you have, and the 7 Stamina you'd gain "
    .. "is 4% of the 169 Stamina you have, so the loss does not settle it",
}

-- ── 1. The Jailer pair, raid & dungeon (Maxroll Ret leveling omits AP/Stamina) ──
for _, cx in ipairs({ "raid", "dungeon" }) do
  local spec = { class = "PALADIN", weightsKey = "ret", level = 40,
    context = cx, profileSource = "talents" }
  local v, r, d = V.orderVerdict(JAILER, LILAC, spec, nil,
    V.profileFor(spec), nil, POOL40)
  check(v == "TRADE_OFF",
    "Jailer (" .. cx .. ") converts to Trade-off under the fence "
    .. "extension (got " .. tostring(v) .. ")")
  check(r == WANT62[cx],
    "Jailer (" .. cx .. ") reason is list-attributed (got: " .. tostring(r) .. ")")
  check(type(d) == "table" and d.decidedBy == "Intellect",
    "Jailer (" .. cx .. ") detail.decidedBy keeps the bare word")
end

-- ── 1b. The same pair through evaluate, as the live hover reads it ──
-- The AP line is unplaceable by the text parse; the client's own read
-- explains it (the live shape that produced the traced verdict).
do
  local cand = { "Jailer's Discarded Chain", "Waist  Mail", "136 Armor",
    "+7 Stamina", "Equip: Increases attack power by 12." }
  local worn = { "Lilac Sash", "Waist  Cloth", "43 Armor",
    "+9 Intellect", "+3 Spirit" }
  local totals = { stats = { Strength = 83, Agility = 53, Stamina = 169,
    Intellect = 136, Spirit = 128, Armor = 765 }, bonusHealing = 62,
    bonusDamage = 55, level = 40 }
  local api = { candidate = { words = { AttackPower = 12 } } }
  for _, cx in ipairs({ "raid", "dungeon" }) do
    local spec = { class = "PALADIN", weightsKey = "ret", level = 40,
      context = cx, profileSource = "talents" }
    local v, r, d = V.evaluate({ canUse = true, line = cand },
      { line = worn }, spec, api, nil, totals)
    check(v == "TRADE_OFF" and r == WANT62[cx],
      "Jailer via evaluate (" .. cx .. ") is annotated (got: " .. tostring(r) .. ")")
    check(type(d) == "table" and d.decidedBy == "Intellect",
      "Jailer via evaluate (" .. cx .. ") decidedBy stays bare")
  end
end

-- ── 2. A Trade-off decided by Intellect ─────────────────────────────
do
  local spec = { class = "PALADIN", weightsKey = "ret", level = 60,
    context = "dungeon", profileSource = "talents" }
  local v, r, d = V.orderVerdict({ Intellect = 30, Stamina = 0 },
    { Intellect = 20, Stamina = 20 }, spec, nil, V.profileFor(spec), nil,
    { Stamina = 169, Intellect = 136 })
  check(v == "TRADE_OFF",
    "fence-converted pair is a Trade-off (got " .. tostring(v) .. ")")
  check(type(r) == "string" and r:sub(1, #WANT) == WANT,
    "trade-off reason opens with the attributed name (got: " .. tostring(r) .. ")")
  check(type(d) == "table" and d.decidedBy == "Intellect",
    "trade-off detail.decidedBy keeps the bare word")
end

-- ── 3. Negative controls ────────────────────────────────────────────
do
  _G.UnitLevel = function() return 60 end
  local specB = { class = "DRUID", weightsKey = "balance", level = 60,
    context = "dungeon" }
  local vb, rb, db = V.orderVerdict({ Intellect = 10 }, { Intellect = 20 },
    specB, nil, V.profileFor(specB), nil, nil)
  local BAL_CAVEAT = " — Spell Penetration is named, not measured: it is not ranked for Balance and no price is invented for it."
  check(vb == "NOT_UPGRADE" and rb == "decided by Intellect [Balance]" .. BAL_CAVEAT,
    "Balance Intellect decider is NOT annotated (got: " .. tostring(rb) .. ")")
  check(type(db) == "table" and db.decidedBy == "Intellect",
    "Balance decidedBy is the bare word")
  local specR = { class = "PALADIN", weightsKey = "ret", level = 40,
    context = "leveling", profileSource = "talents" }
  local vr, rr = V.orderVerdict({ Strength = 20 }, { Strength = 10 },
    specR, nil, V.profileFor(specR), nil, POOL40)
  check(vr == "UPGRADE" and type(rr) == "string"
    and rr:find("Champion of the Light", 1, true) == nil,
    "Ret pair decided by another stat is NOT annotated (got: " .. tostring(rr) .. ")")
end

io.stdout:write(string.format("cotl naming spec: %d checks, %d failed\n", checks, failed))
os.exit(failed == 0 and 0 or 1)
