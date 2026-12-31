-- touchstone_healer_gate_parity_spec.lua — Wonder audit A-6 + A-7 (MEDIUM)
--
-- A-6: ONE HEALER GATE FOR BOTH SLOTS. The weapon seam withholds the healer
-- model in Leveling when no role is recorded — "a questing healer often
-- melees, so Leveling with NO recorded role is not a healing evaluation" —
-- and appends the `/up role spell` hint instead (Verdict.healingContext /
-- Verdict.healerRoleHint). The armour seam (PR #73) gated on the broader
-- Verdict.healerModelFor — true for ANY spec whose profile ranks Healing —
-- so the same player, in the same session, had armour trade-offs silently
-- decided by the healer model while weapon trade-offs were held back
-- pending a role choice. The gate is per-pair-shape, not per-slot: this
-- spec holds the armour path to the weapon path's gate, and to its hint.
--
-- A-7: THE STAT-LED WEAPON ROUTE MUST NOT CLAIM THE SEAM. compareWeapon's
-- stat-led tail called Verdict.evaluate WITH the caller's totals under a
-- comment claiming the pair reaches "the same TRADE_OFF_SEAM the armour
-- path uses". With shipped profiles it cannot: every shipped profile is
-- order-kind, the order branch returns first for any spec whose profile
-- resolves, and where none resolves, evaluate answers UNKNOWN before a
-- trade-off exists. The totals ride-through is removed and the comment
-- tells the truth; the pin here is the audit's own reproduce — the claim
-- text is gone from the source.
--
-- Run from the repo root:  lua5.1 tests/touchstone_healer_gate_parity_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

_G.UnitLevel = function() return 34 end
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
_G.Arbitration = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
check(type(V) == "table" and type(_G.Arbitration) == "table", "Verdict and Arbitration load")

-- The paladin's measured totals (the decline-clause harness set), so a pair
-- that reaches the model is answered, not starved.
local TOTALS = {
  pool = 2060, regenCasting = 5.5885, crit = 6.38, bonusHealing = 36, level = 34,
  regenMeasured = true,
  spell = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 },
  stats = { Intellect = 101, Spirit = 80 },
}

local arbCalls = 0
local realJudge = _G.Arbitration.judge
_G.Arbitration.judge = function(...) arbCalls = arbCalls + 1; return realJudge(...) end

-- The spec shape at issue: a healer resolved by Gear-for (role spell,
-- client role HEALER, Holy list) in the Leveling context, with NO recorded
-- role and NO talent tree naming it. 
local function holyLeveling(extra)
  local s = { class = "PALADIN", weightsKey = "holy", level = 34,
    context = "leveling", role = "spell", clientRole = "HEALER" }
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end

-- The armour pair: Healing EQUAL (a Healing gain is decided by the
-- top-stat rule at the strict layer since the rollout), Intellect up,
-- Spirit down — a strict Trade-off the model prices when it is asked.
-- Use Stamina (ranked on Maxroll Holy leveling: Healing Power > Intellect >
-- Stamina) so the pair remains a strict Trade-off in Leveling.
local CAND = { canUse = true, line = { "Parity Chest of the Trade", "Chest",
  "16 Armor", "+12 Intellect", "+8 Healing" } }
local WORN = { line = { "Worn Chest of the Parish", "Chest",
  "14 Armor", "+9 Intellect", "+8 Healing", "+5 Stamina" } }

-- The weapon pair: the healer-weapon spec's seam pair (Healing equal,
-- +30 Intellect vs −31 Spirit, proc and enchant on the worn side).
local PROC = "Chance on hit: Sear the target with a vortex of blazing wind,"
  .. " dealing 39 to 59 Holystorm damage. Deals 3 times as much damage to Wolves and Worgen."
local ZWEI = { "Polished ZweiHander of Healing", "Two-Hand  Sword",
  "37 - 57 Damage  Speed 3.60", "(13.1 damage per second)", "+40 Intellect",
  "Equip: Increases healing done by up to 20 and damage done by up to 7"
    .. " for all magical spells and effects" }
local WOLF = { "Wolfsbane", "Two-Hand  Sword", "69 - 105 Damage  Speed 3.40",
  "(25.6 damage per second)", "+9 Stamina", "+10 Intellect", "+31 Spirit",
  "Equip: Increases healing done by up to 20 for all magical spells and effects",
  PROC, "Enchanted: Weapon Damage +5" }

-- ═══════════════════════════════════════════════════════════════════════════════
-- THE SETUP: the two gates really do disagree on this spec (the audit trio)
-- ═══════════════════════════════════════════════════════════════════════════════
local spec = holyLeveling()
check(V.healerModelFor(spec) == true,
  "PRECONDITION: the broad gate says healer model (the Holy list ranks Healing)")
check(V.healingContext(spec) == false,
  "PRECONDITION: the weapon gate says NOT a healing evaluation (Leveling, no role)")
check(V.healerRoleHint(spec) == true,
  "PRECONDITION: the missing role is the one thing keeping this spec out")

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. ARMOUR, LEVELING, NO ROLE: the model must NOT be asked; the hint must show
-- ═══════════════════════════════════════════════════════════════════════════════
arbCalls = 0
local av, ar, ad = V.evaluate(CAND, WORN, spec, nil, nil, TOTALS)
print(("A. armour leveling no-role: verdict=%s  arbCalls=%d  arbitration=%s"):format(
  tostring(av), arbCalls, tostring(type(ad) == "table" and ad.arbitration or nil)))
check(av == "TRADE_OFF",
  "A. the pair still reads Trade-off (got " .. tostring(av) .. ": " .. tostring(ar) .. ")")
check(arbCalls == 0,
  "A-6: the healer model is NOT asked about an armour pair in Leveling with "
    .. "no recorded role — the same gate as weapons (asked " .. arbCalls .. ")")
check(not (type(ad) == "table" and ad.arbitration ~= nil),
  "A-6: no arbitration rides the armour row for this spec")
check(type(ar) == "string" and ar:find(V.HEALER_ROLE_HINT, 1, true) ~= nil,
  "A-6: the armour row carries the role hint, like a weapon row (got "
    .. tostring(ar) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. WEAPON, SAME SPEC: the reference behaviour (unchanged by the fix)
-- ═══════════════════════════════════════════════════════════════════════════════
arbCalls = 0
local wv, wr, wd = V.compareWeapon(ZWEI, WOLF, true, spec, true, nil, nil, TOTALS)
check(wv == "TRADE_OFF",
  "B. the weapon pair reads Trade-off under the same spec (got "
    .. tostring(wv) .. ": " .. tostring(wr) .. ")")
check(arbCalls == 0,
  "B. the weapon path does not ask the model either (asked " .. arbCalls .. ")")
check(type(wr) == "string" and wr:find(V.HEALER_ROLE_HINT, 1, true) ~= nil,
  "B. the weapon row carries the role hint (the behaviour A now matches)")

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. ARMOUR, DUNGEON, NO ROLE: a healing evaluation — the model IS asked
-- ═══════════════════════════════════════════════════════════════════════════════
arbCalls = 0
local cv, cr, cd = V.evaluate(CAND, WORN, holyLeveling({ context = "dungeon" }), nil, nil, TOTALS)
check(arbCalls > 0,
  "C. in Dungeon the model IS asked about the armour pair (asked " .. arbCalls .. ")")
check(type(cd) == "table" and cd.arbitration ~= nil,
  "C. the model's answer rides the row in Dungeon")
check(type(cr) == "string" and cr:find(V.HEALER_ROLE_HINT, 1, true) == nil,
  "C. no role hint where the model was asked")

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. ARMOUR, LEVELING, ROLE RECORDED "spell": the model IS asked
-- ═══════════════════════════════════════════════════════════════════════════════
arbCalls = 0
local dv, dr, dd = V.evaluate(CAND, WORN, holyLeveling({ recordedRole = "spell" }), nil, nil, TOTALS)
check(arbCalls > 0,
  "D. with a recorded spell role the model IS asked in Leveling too (asked "
    .. arbCalls .. ")")
check(type(dd) == "table" and dd.arbitration ~= nil,
  "D. the model's answer rides the row when the role is recorded")
check(type(dr) == "string" and dr:find(V.HEALER_ROLE_HINT, 1, true) == nil,
  "D. no role hint where a role is recorded")

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. A-7: the stat-led route no longer claims the seam (source pin)
-- ═══════════════════════════════════════════════════════════════════════════════
local f = io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "rb")
local srcText = f and f:read("*a") or ""
if f then f:close() end
check(srcText:find("rides through to the same TRADE_OFF_SEAM", 1, true) == nil,
  "A-7: the stat-led weapon comment no longer claims the armour seam")
check(srcText:find("arbitrated by the same model,\n\t-- in the same place", 1, true) == nil,
  "A-7: the 'same model, same place' claim is gone with it")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: one healer gate for both slots — Leveling with "
  .. "no recorded role asks the model about neither armour nor weapons, and "
  .. "both rows say why; Dungeon and recorded-role healers are unchanged")
  :format(checks))
