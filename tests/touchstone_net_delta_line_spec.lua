-- touchstone_net_delta_line_spec.lua — the item-tooltip stat-delta
-- line speaks NET (Jeremy, Dec 5, 2026).
--
-- THE DEFECT. The Dec 4 net fix (touchstone_net_sized_text_spec)
-- netted the sized trade-off segment and the window headline, but
-- the grey arithmetic line on the item tooltip is built by a
-- different pair of functions — Verdict.statDeltas + deltaText —
-- and it never folded at all. The owner's Zweihander line therefore
-- read "+34 Healing, +11 Spell Damage, −30 Spell Power" in the same
-- tooltip whose verdict segment said +4: two differencing paths,
-- one folded, one not.
--
-- THE RULING. Give statDeltas the fold treatment, with BOTH spell
-- conventions the engine itself uses, on the row's resolved profile:
--   (a) where the profile's healingAbsorbsSpellPower holds, fold
--       Spell Power into Healing (the sizedTerms seam);
--   (b) collapse the damage family PER SIDE — (SpellDamage +
--       SpellPower) summed on each side, shown as the Spell Damage
--       delta — the gain fence's and the veto's own sum.
-- Jeremy's words for (b): it "matches the game's own 'if you
-- replace this item' box, which shows +4 Spell Healing and −19
-- Spell Damage" for this pair. The sizedTerms-only fold was the
-- other candidate and would have printed +11 Spell Damage (the
-- candidate's damage word standing as a gain); he picked the
-- per-side line.
--
-- SCOPE. Text only: statDeltas feeds no verdict, and the grid is
-- byte-identical apart from the Dungeon-healer tier's set. No
-- profile, or a profile that ranks Spell Power itself, and the
-- line is the pre-fix bytes — a list that ranks the word keeps it
-- where the page put it, here as there (the sized segment's B4
-- doctrine). The fold copies; neither input table is mutated. The
-- four ChestAdvisor call sites (describeUpgradeParts,
-- TOOLTIP_UI.weighted, pairAltLine, verdictLines' trade-off branch)
-- pass the row's resolved profile, resolved in tooltipVerdictFor
-- from the same buildSpec the tooltip already builds.
--
-- WHAT THIS PINS (Verdict.statDeltas + Verdict.deltaText):
--   A. THE OWNER'S LINE: the Zweihander pair under his Holy profile
--      reads "+4 Healing" and "−19 Spell Damage" — never "+34
--      Healing", never a Spell Power term — at the tooltip's own
--      cap of 4 and uncapped.
--   B. NO PROFILE: the pre-fix gross bytes, exactly (passes on both
--      engines — the default path is untouched).
--   C. A SPELL-POWER-RANKING PROFILE: the same gross bytes (passes
--      on both — no fold where the page ranks the word).
--   D. SPELL POWER ALONE ON BOTH SIDES: the movement survives the
--      fold on both conventions (+10 Healing, +10 Spell Damage) —
--      the collapsed term is offered even though the fold removed
--      the SpellDamage key from both tables.
--   E. THE CANDIDATE-SIDE FOLD: a +30 Spell Power candidate against
--      +20 Healing worn nets +10 Healing, and its Spell Power is
--      damage too, per side: +30 Spell Damage against a worn side
--      with none.
--   F. NO MUTATION.
--
-- Fails-first: on the shipped Verdict.lua, A, D and E fail in the
-- reported shape (the shipped statDeltas ignores the profile and
-- prints gross); B, C and F pass on both. TS_VERDICT_SRC points the
-- spec at another copy.
--
-- Run from the repo root:  lua5.1 tests/touchstone_net_delta_line_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local VERDICT_SRC = os.getenv("TS_VERDICT_SRC") or (TOUCH .. "ChestAdvisor/Verdict.lua")

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

_G.UnitLevel = function() return 60 end
local V = assert(loadfile(VERDICT_SRC))()
_G.Verdict = V
check(type(V) == "table" and type(V.statDeltas) == "function"
  and type(V.deltaText) == "function", "Verdict loads with the delta functions")

local HOLY = V.profileFor({ class = "PALADIN", weightsKey = "holy", level = 39, context = "dungeon" })
check(type(HOLY) == "table" and V.healingAbsorbsSpellPower(HOLY) == true,
  "the owner's Holy profile reads Spell Power as Healing (the fold's predicate)")

-- The owner's pair, as stat tables (the reader's own read of the two
-- tooltips): the Zweihander's +34 Healing / +11 Spell Damage against
-- the Stone Hammer's +30 Spell Power.
local CAND = { Intellect = 9, Healing = 34, SpellDamage = 11, WeaponDps = 13.1 }
local EQ   = { Intellect = 11, Spirit = 8, SpellPower = 30, WeaponDps = 19.8 }
local GROSS = "+34 Healing, -2 Int, +11 Spell Damage, -30 Spell Power, -8 Spi, -6.7 WeaponDps"

-- ════════════════════════════════════════════════════════════════════
-- A. THE OWNER'S LINE, NET
-- ════════════════════════════════════════════════════════════════════
local net = V.deltaText(V.statDeltas(CAND, EQ, nil, HOLY), 10)
print("A. owner's delta line: " .. net)
check(net == "+4 Healing, -2 Int, -19 Spell Damage, -8 Spi, -6.7 WeaponDps",
  "A: the line is the net line, byte for byte (got " .. net .. ")")
check(net:find("+4 Healing", 1, true) ~= nil and net:find("-19 Spell Damage", 1, true) ~= nil,
  "A: +4 Healing and -19 Spell Damage are the spell terms")
check(net:find("+34 Healing", 1, true) == nil,
  "A: no gross +34 Healing anywhere in the line")
check(net:find("Spell Power", 1, true) == nil,
  "A: no Spell Power term — both conventions have spent the word")
local capped = V.deltaText(V.statDeltas(CAND, EQ, nil, HOLY), 4)
check(capped:find("+4 Healing", 1, true) ~= nil
    and capped:find("-19 Spell Damage", 1, true) ~= nil
    and capped:find("Spell Power", 1, true) == nil,
  "A: at the tooltip's own cap of 4 the net spell terms survive (got " .. capped .. ")")

-- ════════════════════════════════════════════════════════════════════
-- B/C. THE CONTROLS: NO PROFILE, OR A PROFILE THAT RANKS SPELL POWER
-- ════════════════════════════════════════════════════════════════════
local plain = V.deltaText(V.statDeltas(CAND, EQ, nil), 10)
check(plain == GROSS,
  "B: no profile, the pre-fix bytes exactly (got " .. plain .. ")")
local SP_PROFILE = { tiers = {
  { name = "Healing Power", stats = { "Healing" } },
  { name = "Spell Power", stats = { "SpellPower" } },
  { name = "Intellect", stats = { "Intellect" } },
} }
check(V.healingAbsorbsSpellPower(SP_PROFILE) == false,
  "C: a list ranking Spell Power does not absorb it")
local ranked = V.deltaText(V.statDeltas(CAND, EQ, nil, SP_PROFILE), 10)
check(ranked == GROSS,
  "C: a Spell-Power-ranking profile keeps the gross line (got " .. ranked .. ")")

-- ════════════════════════════════════════════════════════════════════
-- D/E. THE FOLD'S EDGES
-- ════════════════════════════════════════════════════════════════════
local dLine = V.deltaText(V.statDeltas({ SpellPower = 40 }, { SpellPower = 30 }, nil, HOLY), 10)
check(dLine == "+10 Healing, +10 Spell Damage",
  "D: Spell Power alone on both sides still moves both folded terms (got " .. dLine .. ")")
local eLine = V.deltaText(V.statDeltas(
  { SpellPower = 30, Intellect = 12 },
  { Healing = 20, Spirit = 8, Intellect = 10 }, nil, HOLY), 10)
check(eLine == "+10 Healing, +2 Int, +30 Spell Damage, -8 Spi",
  "E: candidate Spell Power folds to a +10 Healing net and counts as "
    .. "damage per side (got " .. eLine .. ")")

-- ════════════════════════════════════════════════════════════════════
-- F. NO MUTATION — the fold copies
-- ════════════════════════════════════════════════════════════════════
local f1, f2 = { Healing = 34, SpellPower = 5 }, { SpellPower = 30, Intellect = 11 }
V.statDeltas(f1, f2, nil, HOLY)
check(f1.Healing == 34 and f1.SpellPower == 5 and f2.SpellPower == 30 and f2.Healing == nil,
  "F: the caller's tables keep their own numbers")

print(("touchstone_net_delta_line_spec: %d check(s), %d failed"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
