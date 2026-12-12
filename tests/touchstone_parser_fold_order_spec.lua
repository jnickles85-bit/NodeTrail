-- touchstone_parser_fold_order_spec.lua — THE CLIENT-READ FOLD IS
-- ORDER-INDEPENDENT, AND THE RANGED SENTENCE IS RANGED (audit S2-01,
-- Hark, v0.4.9-beta code audit; fixed Dec 12, 2026).
--
-- THE DEFECT, as filed: parseSide ran the reconciliation (`explain`)
-- inline, line by line, so whether the client's read could claim a
-- word depended on WHERE the unplaced line sat in the tooltip:
--
--   * An unplaced line AHEAD of the text-placed line for the same word
--     claimed the read's value, and the placed line then ADDED its own
--     number on top — the stat counted TWICE (the audit's drive: the
--     "+54 when fighting" proc line ahead of the "by 30" sentence,
--     read {AttackPower=30}, read AttackPower=60; reversed, 30).
--   * The same order flip decided whether the pair was judged at all:
--     placed-first, the proc line stays a disclosure and the pair
--     suppresses; unplaced-first, it folded silently and judged.
--   * And because the recogniser matched needles by containment in
--     sorted word order, "Increases ranged attack power by 24." was
--     claimed as AttackPower ("attack power" is contained in it, and
--     AttackPower walks first) — RangedAttackPower was LOST, against
--     the parser guard's own "never AttackPower" wording.
--
-- THE FIX, two parts, both in parseSide's neighbourhood:
--   1. TWO PASSES. The text parse classifies EVERY line first; only
--      then does `explain` run over the unplaced lines, against the
--      FINISHED text stats. A word the text parse captured — anywhere
--      in the tooltip — can no longer be claimed, in either order.
--      The unplaced lines keep their original relative order, and an
--      unexplained line falls back to exactly the channel behaviour it
--      has today (proc disclosure, cosmetic set-aside, suppression),
--      so with no client read the parse is unchanged.
--   2. THE MOST SPECIFIC SPELLING WINS. `explain` compares the length
--      of each word's longest matching spelling and claims for the
--      longest; ties keep the sorted word order. Spellings match on
--      token boundaries, so "crit" no longer matches inside
--      "critical" — the rating phrases are needles of their own (§6),
--      and a needle that occurs only mid-word ("hit" inside "Chitin")
--      claims nothing. "ranged attack power" (19) out-claims
--      "attack power" (12), and with a read carrying both words the
--      ranged sentence resolves to RangedAttackPower.
--
-- §1–§3 pin the order-independence (each pair of legs drives the SAME
-- lines in BOTH orders and demands the SAME stats and the SAME note —
-- the placed-first outcome, which is today's correct read). §4 pins
-- the ranged claim. §5 re-pins the guards this fix must not move. §6
-- pins the token-boundary rule itself, in both directions, and the
-- Crit rating needles the boundary rule made necessary (the review
-- round's regression: the first cut of this fix let "Improves your
-- critical strike rating by N" lose its fold, because Crit's only
-- needle was "crit" and a bounded match never reaches inside
-- "critical").
--
-- Run from the repo root:  lua5.1 tests/touchstone_parser_fold_order_spec.lua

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

local function classify(lines, api)
  local full = { "Probe Item", "Head  Plate" }
  for _, l in ipairs(lines) do full[#full + 1] = l end
  return V.statTable(full, "candidate", api)
end

-- ── 1. The audit's own drive: proc line vs the AP sentence ─────────
-- "Equip: +54 Attack Power when fighting Undead." is unplaceable (it
-- arrives as the Equip:Attack proc disclosure); the sentence is
-- text-placed. The read names AttackPower once. Either order must
-- read the sentence's 30, ONCE, and keep the proc disclosure.
do
  local CT = "Equip: +54 Attack Power when fighting Undead."
  local SENT = "Equip: Increases attack power by 30."
  local s1, n1 = classify({ CT, SENT }, { AttackPower = 30 })
  check(s1.AttackPower == 30,
    "unplaced-first: AttackPower counted ONCE (30, got "
    .. tostring(s1.AttackPower) .. ")")
  check(n1 == "Equip:Attack",
    "unplaced-first: the proc line stays the Equip:Attack disclosure "
    .. "(note=" .. tostring(n1) .. ")")
  local s2, n2 = classify({ SENT, CT }, { AttackPower = 30 })
  check(s2.AttackPower == 30 and n2 == "Equip:Attack",
    "placed-first: the same read (30, Equip:Attack) — order cannot "
    .. "change the answer (got AP=" .. tostring(s2.AttackPower)
    .. ", note=" .. tostring(n2) .. ")")
end

-- ── 2. The Use: shape ahead of a plain placed line ─────────────────
-- "Use: Increases attack power by 200 for 20 sec." names AttackPower
-- but is an activated effect, never a worn stat: with the read
-- present it used to claim the read's 30 and the placed "+30" line
-- added its own — 60. Either order now reads 30 and the Use: line
-- suppresses, as it already did when it came second.
do
  local USE = "Use: Increases attack power by 200 for 20 sec."
  local s1, n1 = classify({ USE, "+30 Attack Power" },
    { AttackPower = 30 })
  check(s1.AttackPower == 30,
    "Use-first: AttackPower counted ONCE (30, got "
    .. tostring(s1.AttackPower) .. ")")
  check(n1 == USE,
    "Use-first: the Use: line still suppresses (note="
    .. tostring(n1) .. ")")
  local s2, n2 = classify({ "+30 Attack Power", USE },
    { AttackPower = 30 })
  check(s2.AttackPower == 30 and n2 == USE,
    "Use-last: the same read (30, the Use: line suppresses)")
end

-- ── 3. The substring needle: a Chance-on-hit line vs the hit sentence
-- The recogniser's "hit" needle is contained in the proc line's own
-- "on hit", so the proc line claimed the read's Hit and the sentence
-- added its 10 again — 20. Either order now reads 10, and the proc
-- line is the suppression it is when it comes second.
do
  local CH = "Chance on hit: Deals 10 damage."
  local HIT = "Equip: Increases your hit rating by 10."
  local s1, n1 = classify({ CH, HIT }, { Hit = 10 })
  check(s1.Hit == 10,
    "chance-first: Hit counted ONCE (10, got " .. tostring(s1.Hit)
    .. ")")
  check(n1 == CH,
    "chance-first: the proc line suppresses (note=" .. tostring(n1)
    .. ")")
  local s2, n2 = classify({ HIT, CH }, { Hit = 10 })
  check(s2.Hit == 10 and n2 == CH,
    "chance-last: the same read (10, the proc line suppresses)")
end

-- ── 4. The ranged sentence resolves to RangedAttackPower ──────────
-- With a read carrying BOTH words, the ranged sentence used to be
-- claimed as AttackPower (containment + sorted order) and the ranged
-- value was lost. The most specific spelling now wins.
do
  local RAP = "Equip: Increases ranged attack power by 24."
  local s, n = classify({ RAP },
    { AttackPower = 20, RangedAttackPower = 24 })
  check(s.RangedAttackPower == 24,
    "ranged sentence + a both-words read: RangedAttackPower 24 "
    .. "(got " .. tostring(s.RangedAttackPower) .. ")")
  check(s.AttackPower == nil,
    "ranged sentence with a both-words read is not claimed as "
    .. "AttackPower (got " .. tostring(s.AttackPower) .. ")")
  check(n == nil,
    "ranged sentence explained, nothing suppresses (note="
    .. tostring(n) .. ")")
  -- The guards the unplaceable-lines spec already pins, restated
  -- against the new claim walk:
  local s2, n2 = classify({ RAP }, { RangedAttackPower = 24 })
  check(n2 == nil and s2.RangedAttackPower == 24
    and s2.AttackPower == nil,
    "ranged sentence + ranged-only read still explains as "
    .. "RangedAttackPower 24")
  local s3, n3 = classify({ RAP })
  check(n3 == RAP and s3.AttackPower == nil
    and s3.RangedAttackPower == nil,
    "ranged sentence with no read still suppresses, unclaimed")
  -- PRE-EXISTING, deliberately unchanged by S2-01: with an AP-ONLY
  -- read the ranged sentence still folds AttackPower — the fold can
  -- only claim words the read carries, and "attack power" IS a
  -- bounded spelling inside the line. The same on the old code. The
  -- "never AttackPower" claim above is scoped to the both-words
  -- read, where the ranged word is there to be claimed and the
  -- specificity walk must prefer it.
  local s4, n4 = classify({ RAP }, { AttackPower = 20 })
  check(n4 == nil and s4.AttackPower == 20
    and s4.RangedAttackPower == nil,
    "ranged sentence + AP-only read still folds AttackPower 20 "
    .. "(pre-existing, unchanged)")
end

-- ── 5. Guards this fix must not move ───────────────────────────────
do
  local CT = "Equip: +54 Attack Power when fighting Undead."
  local s, n = classify({ CT })
  check(n == "Equip:Attack" and s.AttackPower == nil,
    "'+N when fighting' with no read stays the Equip:Attack proc "
    .. "disclosure")
  local s2, n2 = classify({ CT }, { AttackPower = 54 })
  check(n2 == nil and s2.AttackPower == 54,
    "'+N when fighting' ALONE with a read still explains to the "
    .. "read's 54 (no placed line captures the word)")
  local s3, n3 = classify(
    { "Equip: Increases healing done by up to 34." },
    { SpellPower = 34 })
  check(n3 == nil and s3.Healing == 34 and s3.SpellPower == nil
    and s3.SpellDamage == nil,
    "the healing sentence keeps its read: Healing only, no damage "
    .. "word minted, no SpellPower folded")
end

-- ── 6. The boundary rule, both directions + the Crit needles ───────
-- The token-boundary match is behavioural, not a hash: a bounded
-- spelling still CLAIMS, and a needle occurring only mid-word claims
-- NOTHING. Reverting needleInLine to plain containment must fail
-- here (the chance leg and the mid-word legs), not only at the pin
-- check.
do
  -- (a) A bounded spelling still claims. "Improves your critical
  -- strike rating by N" is standard live wording the sentence regex
  -- never places (it knows "Increases"), so the fold is its only
  -- route to the pair. Crit's needles spell the rating phrases out:
  -- a bounded "crit" can never reach inside "critical".
  local IMP = "Equip: Improves your critical strike rating by 10."
  local s, n = classify({ IMP }, { Crit = 10 })
  check(n == nil and s.Crit == 10,
    "'Improves … critical strike rating' folds the read's Crit 10 "
    .. "(got Crit=" .. tostring(s.Crit) .. ", note=" .. tostring(n)
    .. ")")
  local IMP_SPELL =
    "Equip: Improves your spell critical strike rating by 10."
  local s2, n2 = classify({ IMP_SPELL }, { Crit = 10 })
  check(n2 == nil and s2.Crit == 10,
    "'Improves … spell critical strike rating' folds Crit 10 "
    .. "(got Crit=" .. tostring(s2.Crit) .. ")")
  -- The folded number is the READ's, not the line's: same line
  -- shape printing 14, read still 10.
  local s3, n3 = classify(
    { "Improves your critical strike rating by 14." }, { Crit = 10 })
  check(n3 == nil and s3.Crit == 10,
    "bare 'Improves …' line folds the read's 10, not its own 14 "
    .. "(got Crit=" .. tostring(s3.Crit) .. ")")
  -- (a′) The other side of the needles carrying "rating": a chance
  -- line names a critical strike but no rating, so it must NOT fold
  -- Crit. On the containment walk it did — "crit" sits inside
  -- "critical" — which is exactly the substring accident the
  -- boundary rule exists to end.
  local CHANCE =
    "Equip: Increases your chance to get a critical strike by 1%."
  local s4, n4 = classify({ CHANCE }, { Crit = 10 })
  check(s4.Crit == nil and n4 == CHANCE,
    "'chance to get a critical strike' folds NO Crit (got Crit="
    .. tostring(s4.Crit) .. ")")
  -- (b) A needle that occurs only mid-word claims nothing: "hit"
  -- inside "Chitin" and inside "white" is not the Hit stat, however
  -- the line is shaped. Both lines are number-carrying and
  -- unplaceable, so both reach the fold and must come back
  -- unexplained.
  local CHITIN = "Equip: Chitin plates harden for 10 sec."
  local s5, n5 = classify({ CHITIN }, { Hit = 10 })
  check(s5.Hit == nil and n5 == CHITIN,
    "'hit' inside 'Chitin' claims no Hit (got Hit="
    .. tostring(s5.Hit) .. ")")
  local WHITE = "Equip: Strikes leave a white scar for 10 sec."
  local s6, n6 = classify({ WHITE }, { Hit = 10 })
  check(s6.Hit == nil and n6 == WHITE,
    "'hit' inside 'white' claims no Hit (got Hit="
    .. tostring(s6.Hit) .. ")")
end

io.write(("touchstone_parser_fold_order_spec: %d checks, %d failed\n")
  :format(checks, failed))
os.exit(failed == 0 and 0 or 1)
