-- touchstone_unplaceable_lines_spec.lua — THE TWO PLAIN SENTENCES
-- THE .70 SCAN LEFT UNPLACEABLE (v0.3.71-beta; Jeremy's tasking,
-- Dec 6, 2026).
--
-- THE .70 SCAN'S REMAINDER: of the 33 complete "Equip:" lines quoted
-- in the repo, exactly three real lines were unplaceable after the
-- Defense fix, all one family — a plain sentence the text reader
-- could not place, which the client's own stat read USUALLY
-- reconciles:
--   "Equip: Increases attack power by 12."   (the Jailer's Chain
--                                             fixture spelling)
--   "Equip: Increases attack power by 20."   (quoted in Verdict.lua's
--                                             own gate comment)
--   "Equip: Increases healing done by up to 34."  (the short healing
--                                             sentence, neither DD-2
--                                             tail present)
-- USUALLY is the defect: an item whose client read comes back empty
-- (a suffix item) gets no reconciliation, and the line suppresses the
-- pair on every spec — "cannot classify: Equip: Increases attack
-- power by 12." on an item the addon can otherwise read whole.
--
-- THE FIX IS CLASSIFIER-ONLY, and NO WEIGHT MOVES. The two sentences
-- now read as AttackPower N and Healing N — Healing ONLY, no damage
-- word minted from a sentence that states none. AttackPower and
-- Healing price through the tiers they already sit in; a list that
-- does not price one reads the item exactly as if the line were
-- absent (the Defense-on-Holy behaviour the .70 cut pinned).
--
-- NO DOUBLE COUNT, by construction (the pre-build gate, measured):
-- a priced word reaches a side's stats from the client's read ONLY
-- through parseSide's `explain`, which runs solely for a line
-- parseLine_ FAILED to place (and itself refuses a word the text
-- parse already captured), plus the UNCONFIRMED_UNITS fold, whose
-- table is empty. A placed line is never explained, so a sentence
-- and a full client read together count the stat ONCE — §2 pins it,
-- including the disagreeing-read case (the text, the item's own
-- print, stays primary).
--
-- THE GUARDS (§3) keep today's reads byte-for-byte: the RANGED
-- sentence never matches the melee clause; both "when fighting
-- <type>" shapes and the feral forms sentence trail words past the
-- number, so the whole-sentence anchor never reaches them; the
-- "Use:" shape is not an Equip sentence and is untouched.
--
-- THE PAIRS (§4), expected verdicts derived from the shipped lists
-- BEFORE the build and confirmed against the built engine:
--   Ret prices AttackPower (leveling tier 7, dungeon tier 11) below
--   Intellect (tier 5 / 10) and does not price Healing; Holy prices
--   Healing at tier 1 on both lists and does not price AttackPower.
--   * Ret x AP (the Jailer pair, no client read): the fence
--     extension converts the Intellect-decided pair to TRADE_OFF —
--     byte-identical to the verdict the client's read produced for
--     this pair when it explained the line (the t_cotl specs' shape).
--   * Holy x AP (the same pair): the 12 Attack Power is simply
--     absent. Leveling converts to TRADE_OFF through the same
--     extension (the +7 Stamina is priced at Holy's tier 6 and every
--     priced loss is within a tenth of its pool); dungeon, which
--     prices no Stamina, reads NOT_UPGRADE, decided by Intellect.
--   * Holy x Healing: a clean UPGRADE, decided by Healing Power —
--     the +34 is 55% of the 62 pool against a 7% Intellect loss.
--   * Ret x Healing: the +34 Healing is absent; the pair turns on
--     the -9 Intellect alone — NOT_UPGRADE in both contexts.
--
-- Run from the repo root:  lua5.1 tests/touchstone_unplaceable_lines_spec.lua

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

local function classify(line, api)
  local stats, note = V.statTable(
    { "Probe Item", "Head  Plate", line }, "candidate", api)
  return stats, note
end

local AP12 = "Equip: Increases attack power by 12."
local AP20 = "Equip: Increases attack power by 20."
local HEAL34 = "Equip: Increases healing done by up to 34."

-- ── 1. The three sentences classify, values read ───────────────────
do
  local s, n = classify(AP12)
  check(n == nil and s.AttackPower == 12,
    "AP 12 sentence classifies as AttackPower 12 (note="
    .. tostring(n) .. ")")
  local s2, n2 = classify(AP20)
  check(n2 == nil and s2.AttackPower == 20,
    "AP 20 sentence classifies as AttackPower 20")
  local s3, n3 = classify("Equip: Increases attack power by 7.")
  check(n3 == nil and s3.AttackPower == 7,
    "the value is read, not fixed: 'by 7' reads AttackPower 7")
  local s4, n4 = classify(HEAL34)
  check(n4 == nil and s4.Healing == 34,
    "healing 34 sentence classifies as Healing 34 (note="
    .. tostring(n4) .. ")")
  check(s4.SpellDamage == nil and s4.SpellPower == nil,
    "the healing sentence mints NO damage word (SpellDamage="
    .. tostring(s4.SpellDamage) .. ", SpellPower="
    .. tostring(s4.SpellPower) .. ")")
  local s5, n5 = classify("Equip: Increases healing done by up to 10.")
  check(n5 == nil and s5.Healing == 10,
    "the healing value is read, not fixed: 'up to 10' reads Healing 10")
end

-- ── 2. Coexistence: sentence + client read counts ONCE ─────────────
do
  local s, n = classify(AP12, { AttackPower = 12 })
  check(n == nil and s.AttackPower == 12,
    "sentence + agreeing client read counts 12 ONCE, not 24 (got "
    .. tostring(s and s.AttackPower) .. ")")
  local s2, n2 = classify(AP12, { AttackPower = 20 })
  check(n2 == nil and s2.AttackPower == 12,
    "sentence + DISAGREEING client read: the text stays primary "
    .. "(12, not 20, not 32; got " .. tostring(s2 and s2.AttackPower)
    .. ")")
  local s3, n3 = classify(HEAL34, { SpellPower = 34 })
  check(n3 == nil and s3.Healing == 34 and s3.SpellPower == nil,
    "healing sentence + a spell-power read: Healing 34, no SpellPower "
    .. "folded (got Healing=" .. tostring(s3 and s3.Healing)
    .. ", SpellPower=" .. tostring(s3 and s3.SpellPower) .. ")")
end

-- ── 3. Guards: today's reads, byte-for-byte ────────────────────────
do
  local RAP = "Equip: Increases ranged attack power by 30."
  local s, n = classify(RAP)
  check(n == RAP and s.AttackPower == nil and s.RangedAttackPower == nil,
    "ranged sentence still unplaceable to the text parse (never the "
    .. "melee rule; note=" .. tostring(n) .. ")")
  local s2, n2 = classify(RAP, { RangedAttackPower = 30 })
  check(n2 == nil and s2.RangedAttackPower == 30
    and s2.AttackPower == nil,
    "ranged sentence + client read still explains as "
    .. "RangedAttackPower 30, never AttackPower")

  local CT_PLUS = "Equip: +54 Attack Power when fighting Undead."
  local s3, n3 = classify(CT_PLUS)
  check(n3 == "Equip:Attack" and s3.AttackPower == nil,
    "'+N Attack Power when fighting' stays the Equip:Attack proc "
    .. "disclosure (note=" .. tostring(n3) .. ")")
  local s4, n4 = classify(CT_PLUS, { AttackPower = 54 })
  check(n4 == nil and s4.AttackPower == 54,
    "'+N when fighting' + client read still explains to 54, as today")

  local CT_SENT = "Equip: Increases attack power by 54 when fighting Undead."
  local s5, n5 = classify(CT_SENT)
  check(n5 == CT_SENT and s5.AttackPower == nil,
    "the conditional SENTENCE still does not match the plain AP rule "
    .. "(note=" .. tostring(n5) .. ")")
  local s6, n6 = classify(CT_SENT, { AttackPower = 54 })
  check(n6 == nil and s6.AttackPower == 54,
    "the conditional sentence + client read still explains to 54")

  local FERAL = "Equip: Increases attack power by 20 in Cat, Bear, "
    .. "Dire Bear, and Moonkin forms."
  local s7, n7 = classify(FERAL)
  check(n7 == FERAL and s7.AttackPower == nil,
    "the feral forms sentence is untouched (note=" .. tostring(n7)
    .. ")")
  local USE = "Use: Increases attack power by 20 for 10 sec."
  local s8, n8 = classify(USE)
  check(n8 == USE and s8.AttackPower == nil,
    "the Use: shape is not an Equip sentence and is untouched")
end

-- ── 4. The pairs: sentence as the item's ONLY stat source ──────────
local POOL40 = { stats = { Strength = 83, Agility = 53, Stamina = 169,
  Intellect = 136, Spirit = 128, Armor = 765 }, bonusHealing = 62,
  bonusDamage = 55, level = 40 }
local JAILER = { "Jailer's Discarded Chain", "Waist  Mail", "136 Armor",
  "+7 Stamina", AP12 }
local LILAC = { "Lilac Sash", "Waist  Cloth", "43 Armor",
  "+9 Intellect", "+3 Spirit" }
local HEALCAND = { "Runed Waistcord", "Waist  Cloth", "43 Armor", HEAL34 }
local MINUS = "\226\136\146" -- U+2212, the trade-off text's minus
local COTL = "decided by Intellect (ranked for Champion of the Light)"
  .. " [Retribution (talents)]"

local function pair(cand, worn, wk, cx)
  local spec = { class = "PALADIN", weightsKey = wk, level = 40,
    context = cx, profileSource = "talents" }
  return V.evaluate({ canUse = true, line = cand }, { line = worn },
    spec, nil, nil, POOL40)
end

do
  -- Ret x AP: the Jailer pair with NO client read now reads exactly
  -- what the client's read used to explain it into.
  local RET_CAVEAT = " — Spell Penetration is named, not measured: it is not ranked for Retribution and no price is invented for it."
  local HOLY_CAVEAT = " — Maxroll (Dec 23, 2026) ranks Crit above Intellect and Healing Power; this ladder keeps Healing Power > Crit > Intellect."
  local wantRet = {
    leveling = COTL .. " — +Attack Power, +Stamina vs " .. MINUS
      .. "Intellect" .. RET_CAVEAT .. " — the 9 Intellect you'd give up is only 7% "
      .. "of the 136 Intellect you have, and the 7 Stamina you'd gain "
      .. "is 4% of the 169 Stamina you have, so the loss does not settle it",
    dungeon = COTL .. " — +Attack Power, +Stamina vs "
      .. MINUS .. "Intellect" .. RET_CAVEAT .. " — the 9 Intellect you'd give up is only "
      .. "7% of the 136 Intellect you have, and the 7 Stamina you'd "
      .. "gain is 4% of the 169 Stamina you have, so the loss does "
      .. "not settle it",
  }
  -- Maxroll Dec 2026 Ret leveling omits Attack Power & Stamina, so Ret x AP
  -- (leveling) is NOT_UPGRADE (decided by Intellect); dungeon keeps TRADE_OFF.
  do
    local vL, rL = pair(JAILER, LILAC, "ret", "leveling")
    check(vL == "NOT_UPGRADE",
      "Ret x AP (leveling) reads NOT_UPGRADE (Maxroll Ret leveling omits AP/Stamina; got " .. tostring(vL) .. ")")
    check(rL == COTL .. RET_CAVEAT,
      "Ret x AP (leveling) reason matches the bare CoTL line (got: " .. tostring(rL) .. ")")
    local vD, rD = pair(JAILER, LILAC, "ret", "dungeon")
    check(vD == "TRADE_OFF",
      "Ret x AP (dungeon) reads Trade-off (got " .. tostring(vD) .. ")")
    check(rD == wantRet.dungeon,
      "Ret x AP (dungeon) reason matches the client-read verdict byte-for-byte (got: " .. tostring(rD) .. ")")
  end

  -- Holy x AP: AttackPower is absent from Holy's lists; the pair is
  -- judged on the remaining stats and never refuses.
  -- Maxroll Dec 8, 2026 Holy Paladin leveling is Healing Power > Intellect >
  -- Crit > Spirit (omits Stamina), so leveling is NOT_UPGRADE (decided by
  -- Intellect); dungeon keeps the full endgame Holy list (TRADE_OFF).
  local vL, rL = pair(JAILER, LILAC, "holy", "leveling")
  check(vL == "NOT_UPGRADE",
    "Holy x AP (leveling) reads NOT_UPGRADE (Maxroll Holy leveling omits Stamina; got " .. tostring(vL) .. ")")
  check(rL == "decided by Intellect [Holy (talents)]",
    "Holy x AP (leveling) reason (got: " .. tostring(rL) .. ")")
  local vD, rD = pair(JAILER, LILAC, "holy", "dungeon")
  check(vD == "TRADE_OFF"
      and rD == "decided by Intellect [Holy (talents)] — "
        .. "+Stamina vs " .. MINUS .. "Intellect, " .. MINUS .. "Spirit" .. HOLY_CAVEAT .. " — "
        .. "the 9 Intellect you'd give up is only 7% of the 136 Intellect "
        .. "you have, and the 7 Stamina you'd gain is 4% of the 169 "
        .. "Stamina you have, so the loss does not settle it — every "
        .. "priced loss is within a tenth of its pool: Intellect 7%, "
        .. "Spirit 2%",
    "Holy x AP (dungeon) reads Trade-off on the Dungeon healer list "
    .. "(got " .. tostring(vD) .. " | " .. tostring(rD) .. ")")

  -- Holy x Healing: tier-1 gain, clean Upgrade in both contexts (leveling omits endgame caveat per B3-505-1).
  for _, cx in ipairs({ "leveling", "dungeon" }) do
    local wantCaveat = (cx == "leveling") and "" or HOLY_CAVEAT
    local v, r = pair(HEALCAND, LILAC, "holy", cx)
    check(v == "UPGRADE"
      and r == "decided by Healing Power [Holy (talents)]" .. wantCaveat,
      "Holy x Healing (" .. cx .. ") reads Upgrade, decided by "
      .. "Healing Power (got " .. tostring(v) .. " | " .. tostring(r)
      .. ")")
  end

  -- Ret x Healing: Healing is absent from Ret's lists; the pair turns
  -- on the -9 Intellect alone.
  for _, cx in ipairs({ "leveling", "dungeon" }) do
    local v, r = pair(HEALCAND, LILAC, "ret", cx)
    check(v == "NOT_UPGRADE" and r == COTL .. RET_CAVEAT,
      "Ret x Healing (" .. cx .. ") reads Downgrade, decided by "
      .. "Intellect (got " .. tostring(v) .. " | " .. tostring(r)
      .. ")")
  end
end

-- ── 5. The profession sentences (Jeremy's live report, Dec 11, 2026) ──
-- "Equip: Increased Herbalism +2." on the Apothecary Gloves suppressed
-- the whole item — "cannot classify" — though the same gloves carry a
-- plain spell line the engine prices. A profession skill is not a
-- combat stat and no profile prices one: the sentence classifies as
-- an unpriced profession word, and the item judges on its real lines
-- (the Defense-on-Holy behaviour). The allowlist is the whole guard:
-- an "Increased <word> +N" sentence naming anything else still
-- refuses, fail-closed.
do
  local s1, n1 = classify("Equip: Increased Herbalism +2.")
  check(n1 == nil and s1.Herbalism == 2,
    "the Herbalism sentence classifies as Herbalism 2 (note="
    .. tostring(n1) .. ")")
  local s2, n2 = classify("Equip: Increased Mining +5.")
  check(n2 == nil and s2.Mining == 5,
    "the Mining sentence classifies as Mining 5")
  local s3, n3 = classify("Equip: Increases skinning by 10.")
  check(n3 == nil and s3.Skinning == 10,
    "the by-shape classifies too: Skinning 10")
  local s4, n4 = classify("Equip: Increased First Aid +3.")
  check(n4 == nil and s4.FirstAid == 3,
    "a two-word profession classifies: FirstAid 3")
  -- The photographed item, whole: the spell line prices, the skill
  -- line reads, nothing refuses.
  local s5, n5 = classify("Equip: Increased Herbalism +2.")
  local full = V.statTable({ "Apothecary Gloves", "Hands  Cloth", "21 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by 4.",
    "Equip: Increased Herbalism +2." }, "candidate", nil)
  check(full ~= nil and full.Herbalism == 2,
    "the Apothecary Gloves read whole: Herbalism 2 alongside the priced lines")
  -- The guards: an unknown "Increased" sentence still refuses, and
  -- the Defense sentence keeps its own read.
  local s6, n6 = classify("Equip: Increased Frobnicate +3.")
  check(s6 == nil or s6.Frobnicate == nil,
    "an unknown Increased sentence mints no word (still refuses)")
  local s7, n7 = classify("Equip: Increased Defense +5.")
  check(n7 == nil and s7.Defense == 5,
    "the Defense sentence keeps its read: Defense 5")
end

io.write(("touchstone_unplaceable_lines_spec: %d checks, %d failed\n")
  :format(checks, failed))
os.exit(failed == 0 and 0 or 1)
