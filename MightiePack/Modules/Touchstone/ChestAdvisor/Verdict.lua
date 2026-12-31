-- Host opt-out: a host that vendors these files sets TouchstoneSkip = true before
-- loading them, and every shipped file returns at this line. Unset -- the normal
-- case -- nothing changes. See README.md, "Embedding Touchstone in a host addon".
if TouchstoneSkip then return end
-- Verdict.lua — the t_3c1256ec upgrade verdict.
--
-- Two pure pieces of knowledge, with no UI, no client dependency, and no
-- mutable state: `classRoleOrder` (the documented per-class stat priorities)
-- and `evaluate` (the deterministic comparator). Everything a scanner needs
-- to call them flows in as arguments, so a unit test can drive every branch on
-- a clean VM without fixtures.
--
-- ⚠ ONE exception to "nothing is read from the environment", added by card
-- t_984bc8ac: the optional per-class/spec WEIGHT table (Weights.lua,
-- StatForge.Weights), read at CALL time by the weighted resolution layer and
-- by Verdict.weightsFor. It is probed for and degrades to the ordinal path
-- when it is absent, exactly the posture gate 3 already takes toward the
-- client's `issecretvalue`. Nothing else here reads a global.
--
-- Invariants (from the task body and the director's corrections on
-- t_97a8ea03):
--   * EQUAL is NOT an upgrade. A strict improvement along the role's stat
--     order is required — "not worse" is not "better".
--   * A stat word neither side can classify is UNKNOWN, never a fabricated 0.
--   * Hard eligibility (C_PlayerInfo.CanUseItem) is the caller's
--     responsibility, but here it is a hard gate: canUse == false is never
--     UPGRADE, and canUse == nil is never UPGRADE either.
--   * Hybrid classes (Paladin, Shaman, and — C1b, t_03a1196c — Druid) carry
--     MORE THAN ONE role and return nil unless a role is explicitly passed.
--     There is no silent default. Until card t_6c3f414a (DD-3) the Druid
--     `melee` role was a documented role WITH no order (the NO_ORDER sentinel
--     below); DD-3 gives it the feral order the corpus documents, so no
--     shipped ORDERS entry carries NO_ORDER any more — the sentinel and the
--     branch that reads it are kept as the mechanism that expresses "a
--     documented role, no order", and the tests that exercise it construct
--     their own entry.

local Verdict = {}

-- Tank path (card t_89440dfa): the differential switch used by the AC-C/AC-D
-- harness ONLY. `true` restores the pre-card "the order decides" comparator
-- (orderedCompare + the Armor/Block tiebreak), which is exactly HEAD's
-- behaviour; `false` (the default, and the only value any shipped path sees)
-- uses the three-outcome dominance test over the relevance set. It exists so
-- every fixture can be run through BOTH comparators in one VM and the outcomes
-- diffed — the card's AC-C proof — without a second copy of the file.
-- ⚠ Nothing in ChestAdvisor.lua reads this; no UI path can select the legacy
-- behaviour. It is test instrumentation, declared here so both comparators live
-- in the one frozen module.
Verdict.LEGACY_ORDER_DECIDES = false

-- C1b (t_03a1196c), §9: a documented role with NO recorded stat order.
-- Distinct from a missing entry: `nil` at the ORDERS level means "the class
-- is unknown", and a nil *inside* the role table was already ambiguous with
-- "no entry for this role". NO_ORDER says "the role exists, is a valid
-- picker option, and the player may pick it — but the corpus documents no
-- stat order for it, so it resolves to nil and the rows stay UNKNOWN."
local NO_ORDER = {}

-- The documented order, as shipped in the agent primer block
-- (docs/whisperstone/stat-weights-for-upgrade-advice.md §8.1):
--
--   Warlock/Mage/Priest  int>spi>sta
--   Druid  int>agi>sta
--   Rogue  agi>str>sta
--   Hunter agi>sta>int
--   Paladin  str>int>sta
--   Shaman   str>int>sta
--   Warrior  str>sta>agi
--
-- The hybrids carry one order PER role, and there is no default across them.
-- Paladin and Shaman each have a distinct documented order for their two
-- roles. Druid's `melee` role had no recorded corpus order until card
-- t_6c3f414a (DD-3), which gives it the one the feral PLAYER's pack documents
-- (strength > agility > stamina — the shape of druid-feral.dps, whose own
-- first three terms are strength 1.0, agility 0.8, stamina 0.4); the card's
-- brief states the same three words. NO_ORDER remains the way to say "a
-- documented role, no order" and no shipped entry uses it now.
Verdict.ORDERS = {
	-- Pure classes: role argument is accepted but ignored.
	WARRIOR  = { melee = { "Strength", "Stamina", "Agility" } },
	ROGUE    = { melee = { "Agility", "Strength", "Stamina" } },
	HUNTER   = { melee = { "Agility", "Stamina", "Intellect" } },
	MAGE     = { spell = { "Intellect", "Spirit", "Stamina" } },
	PRIEST   = { spell = { "Intellect", "Spirit", "Stamina" } },
	WARLOCK  = { spell = { "Intellect", "Spirit", "Stamina" } },
	-- Hybrids: two orders, no default.
	DRUID    = {
		-- C1b (t_03a1196c), §9: Druid is a hybrid. Its `spell` role carries
		-- the documented int>agi>sta (stat-weights §8.1).
		--
		-- Its `melee` role (feral) carried NO_ORDER until card t_6c3f414a
		-- (DD-3), which gives it the feral order: strength > agility >
		-- stamina. WHY THESE WORDS, and what they are NOT:
		--   * The order is drawn from the feral PLAYER's own pack
		--     (statforge-app presets['druid-feral'].dps: strength 1.0,
		--     agility 0.8, stamina 0.4 — armory AP and crit follow), and the
		--     card's brief names the same three words. It is the CAT's
		--     priority; the BEAR reads the same ORDER (one role word serves
		--     both physical specs) but its own WEIGHT table (DRUID.tank),
		--     which is where stamina-first lives.
		--   * The order is not used to choose the weight table and cannot be
		--     (Druid weights resolve through weightsFor's role/literal
		--     lookup). It words the reason and supplies the dominance terms;
		--     Armor and the shield stat join the relevance set unconditionally.
		--   * Strength first is a FERAL-specific claim (a cat's attack power
		--     comes from strength in this era's feral model), not a
		--     class-wide one: a Balance druid never sees this order, because
		--     its role resolves to `spell`.
		melee = { "Strength", "Agility", "Stamina" },
		spell = { "Intellect", "Agility", "Stamina" },
	},
	PALADIN  = {
		-- Both docs (stat-weights §8.1 and the t_97a8ea03 scoping card, §5.3)
		-- state Paladin melee as str>int>sta — same shape as Shaman melee,
		-- with the second-order reversal on the primary axis.
		melee = { "Strength", "Intellect", "Stamina" },
		spell = { "Intellect", "Stamina", "Strength" },
	},
	SHAMAN   = {
		melee = { "Strength", "Intellect", "Stamina" },
		spell = { "Intellect", "Strength", "Stamina" },
	},
}

-- A class is HYBRID if it carries more than one order. Pure classes ignore
-- the role argument; hybrid classes REQUIRE it.
local isHybrid = function(token)
	local table_ = Verdict.ORDERS[token]
	if not table_ then return false end
	local n = 0
	for _ in pairs(table_) do n = n + 1 end
	return n > 1
end

-- The stat order for `token` and `role` (role is "melee" | "spell" | nil).
-- Returns nil when the class is unknown or is a hybrid without an explicit
-- role. A pure class returns its documented order regardless of role.
function Verdict.classRoleOrder(token, role)
	if type(token) ~= "string" then return nil end
	local table_ = Verdict.ORDERS[token]
	if not table_ then return nil end
	if isHybrid(token) then
		if type(role) ~= "string" then return nil end
		local order = table_[role]
		-- C1b (t_03a1196c): a documented role whose corpus has no order
		-- (Druid `melee`) resolves to nil — not an empty list, not a guess —
		-- so the caller's `order == nil` branch fires and the rows stay
		-- UNKNOWN with the "no stat order resolved" reason.
		if order == NO_ORDER then return nil end
		return order
	end
	-- A pure class: a single documented order, role argument accepted and ignored.
	for _, v in pairs(table_) do return v end
	return nil
end

-- ---- Role vocabulary aliasing (card t_0b4ddfa9) -----------------------------
-- The order tables above are keyed on the addon's OWN two role words
-- (melee | spell). The CLIENT speaks a different three-word vocabulary: its
-- C_SpecializationInfo spec role is the uppercase literal TANK / HEALER /
-- DAMAGER (ChestAdvisor.lua readSpecIdentity; review §3). Until this card the two
-- vocabularies never met — readSpecIdentity() was read and then consumed ONLY by
-- the off-hand/shield gate, so a Protection character, whose spec is TANK, could
-- not reach a stat order at all and every row read UNKNOWN with a reason telling
-- the player to type a word the picker rejects.
--
-- This table is the mapping. It is an ADDITIVE interpretation of the order the
-- corpus ALREADY documents — not a new order, and not a weight table:
--   TANK    -> spell  (Intellect>Stamina>Strength). A CONSERVATIVE PROXY for a
--                      Protection character, not a true Prot weighting. A real
--                      Prot model (stamina/defense/block-first) is a separate
--                      design question that needs corpus sourcing; it is NOT
--                      settled here (the maintainer's ruling on t_0b4ddfa9).
--   HEALER  -> spell  (the Holy order — the only healing order documented).
--   DAMAGER -> melee  (Retribution's str>int>sta, the physical-damage order).
--
-- ONLY hybrid classes may alias. A PURE class has no entry here on purpose: it
-- ignores the role argument and carries a single documented default that a
-- client-derived guess must never replace — and a second key would make
-- isHybrid() true and start demanding a role it never needed
-- (guarded by upgrade_test.js 'a pure class (WARRIOR) needs no explicit role').
local ROLE_ALIAS = {
	PALADIN = { TANK = "spell", HEALER = "spell", DAMAGER = "melee" },
	-- Tank path (card t_89440dfa), RULING (c): a Warrior's TANK role reaches the
	-- tank relevance set too. WARRIOR stays a PURE class (its ORDERS entry keeps
	-- its single `melee` key, so isHybrid stays false and a Warrior with no role
	-- picked still resolves Strength>Stamina>Agility — the landmine the ruling
	-- names). Only TANK is mapped: `melee` is already the Warrior's own word, so
	-- the alias is the identity for the stat order and a no-op for every existing
	-- assertion. HEALER / DAMAGER are deliberately absent — they stay nil and
	-- unchanged (the maintainer: "Adding DAMAGER is NOT needed and would change nothing").
	-- ⚠ The honest limitation: TANK -> "melee" means a Prot Warrior's ORDER is the
	-- same as a Fury Warrior's. That is intended: the order only WORDS the reason
	-- (point 3), the arrow comes from the dominance/trade-off test.
	WARRIOR = { TANK = "melee" },
	-- Feral bear (card t_6c3f414a, DD-3). TANK is mapped so that IF the
	-- client's spec read ever says TANK for a druid, it folds onto the `melee`
	-- order word (both feral shapes are physical) and the weight lookup reaches
	-- Weights.DRUID.tank through the literal. The literal comes from the
	-- talent-spec read (ChestAdvisor.lua: readSpecIdentity ->
	-- C_SpecializationInfo.GetSpecializationInfo's 5th return, consumed in
	-- buildSpec as clientRole = si.role), NOT from the shapeshift form —
	-- nothing reads the form. No spec read on today's client has been observed
	-- returning TANK for a feral druid, so the bear path cannot be reached in
	-- real play yet; it is reachable only through a spec whose role literal is
	-- TANK (tests drive it by passing clientRole = "TANK" directly). This
	-- follows the PALADIN.tank pattern exactly: the ORDER is resolved through
	-- the fold (`melee`), while the WEIGHT table is resolved through the
	-- client's own literal (`tank` -> Weights.DRUID.tank), so the bear reads
	-- the feral order with the bear pack.
	--
	-- ⚠ DAMAGER is deliberately ABSENT, and the reason is the opposite of
	-- Paladin's. A Protection paladin's TANK is a third spec the ORDER
	-- vocabulary has no word for; a druid's DAMAGER is the CLIENT's word for
	-- TWO different specs — Balance (the caster, which the app's own
	-- tabSpecs.DRUID calls "Balance -> caster weights") and Feral cat. Mapping
	-- DAMAGER to `melee` would hand every Balance druid the feral order and
	-- the cat pack. Balance reaches DRUID.damager through the literal instead
	-- (weightsFor's first step), and the cat reaches `melee` through the
	-- addon's own recorded role, which is the only vocabulary that can tell
	-- the two DAMAGER specs apart. HEALER is absent for the same reason Resto
	-- needs no alias: its literal already names DRUID.healer.
	DRUID = { TANK = "melee" },
}

-- ---- The literal's SPECIFIC-ROLE constraint (card t_6c3f414a, DD-3) ----------
-- A client literal normally BEATS the folded role word when both name a table
-- (weightsFor's steps 1 and 2): TANK is a more specific fact about a Protection
-- paladin than the folded "spell" is. ONE literal in the vocabulary is not more
-- specific, and this table names it: the client uses DAMAGER for two different
-- druid specs — Balance and Feral cat — and DRUID.damager is the Balance bridge
-- (a CROSS-CLASS borrow of priest-shadow.dps, card t_0e5381e1). A feral cat is
-- DAMAGER too, so without this constraint a cat whose addon role is `melee`
-- would be judged by the BALANCE pack: Intellect 0.8, Spirit 0.6, Strength 0 —
-- a caster shape served to a physical spec, which is the R5 defect in a new
-- costume.
--
-- So a literal listed here may name a weight table ONLY when the character's
-- resolved role is the one given. The cat keeps its own `melee` table (its
-- DAMAGER literal is consumed by the ROLE step, not the literal step), Balance
-- keeps `damager`, and the bear keeps `tank` (TANK is listed for the melee
-- role). Review round 2 closes three wrong-pack cases: melee+HEALER would get
-- the Resto pack, spell+TANK would get the bear pack, and melee+an unknown
-- word would get the cat pack guessed.
--
-- ⚠ DELIBERATELY NOT PART OF ROLE_ALIAS. clientRoleWord feeds resolvedRole
-- (ChestAdvisor.lua), i.e. the ORDER lookup, and there DAMAGER must stay
-- unmapped for a druid: mapping it would resolve a cat that has picked no role
-- to the CASTER order, and t_03a1196c (C1b, R5) ruled exactly that out. This
-- table is read in ONE place — weightsFor's literal step — and nowhere else.
local LITERAL_NEEDS_ROLE = {
	DRUID = { DAMAGER = "spell", HEALER = "spell", TANK = "melee" },
}

-- ---- The role's SPECIFIC-LITERAL constraint (card t_6c3f414a, DD-3) ----------
-- The mirror of the constraint above. A druid's `melee` role word is shared by
-- TWO packs, the cat (DRUID.melee) and the bear (DRUID.tank), and the only
-- thing that tells them apart is the client literal (DAMAGER -> cat via the
-- role step, TANK -> bear via the literal step). A druid whose role is `melee`
-- but whose client literal is missing or unreadable is therefore UNIDENTIFIED,
-- and guessing the cat pack for it would be a guessed weighting; so a role
-- listed here may name a weight table through the ROLE step only when the
-- client supplied one of the literals listed for that role. With no literal,
-- weightsFor returns nil and the row falls back to the ordinal path (the order
-- still words the reason; only the pack is withheld) — the same fail-closed
-- shape as a missing table everywhere else in this file. Read in ONE place:
-- weightsFor's role step.
local ROLE_NEEDS_LITERAL = {
	DRUID = { melee = { DAMAGER = true, TANK = true } },
}

-- ---- The client's literal vocabulary (card t_41697d02, gate t_35b75690 F2) ---
-- The set of role words the CLIENT can say is DERIVED from ROLE_ALIAS above —
-- never spelled a second time — so the words the weight resolver knows and the
-- words the order alias knows cannot drift apart. Today it is exactly the
-- client's three: TANK, HEALER, DAMAGER, held in the uppercase form the client
-- and ROLE_ALIAS speak (a weight table's KEYS are the lowercased form, so the
-- lookups below lowercase them).
local CLIENT_ROLE_LITERALS = {}
for _, map in pairs(ROLE_ALIAS) do
	for literal in pairs(map) do CLIENT_ROLE_LITERALS[literal] = true end
end

-- Which client word(s) a pack IS. A pack that is also a literal key publishes
-- the client spec it serves: PRIEST.spell and PRIEST.damager are the SAME table
-- object, so `spell` is the DAMAGER pack, and PRIEST.healer is the HEALER pack.
-- Returns {} for a pack no literal key points at — a role-word table's pack
-- (WARRIOR.melee, HUNTER.melee, PALADIN.spell) publishes no client spec, and
-- that is what keeps the fail-closed below off those classes.
local function literalWordsFor(byClass, table_)
	local words = {}
	for literal in pairs(CLIENT_ROLE_LITERALS) do
		if rawget(byClass, literal:lower()) == table_ then words[#words + 1] = literal end
	end
	return words
end

-- True when the pack a FALL-THROUGH would resolve to is published for a
-- DIFFERENT client word than the one the client named — the one case where a
-- sibling pack must not answer: a Holy priest (HEALER) with no `healer` key
-- would otherwise be judged by `spell`, which is the DAMAGER (Shadow) pack.
local function servesAnotherLiteral(byClass, table_, named)
	for _, word in ipairs(literalWordsFor(byClass, table_)) do
		if word ~= named then return true end
	end
	return false
end

-- ---- Tank path (card t_89440dfa): the stat RELEVANCE set ---------------------
--
-- Points 1 and 3 of the owner's order: the arrow comes from a three-outcome
-- dominance test over a SET of stats, and the existing order's SEQUENCE stops
-- deciding. The set is not invented — it is exactly the terms already present in
-- that class/role's documented order (so a Warrior's never mentions Spirit), plus
-- Armor and Block, which RULING (b) makes unconditional (they are real stats for
-- every class, not tank-only knowledge).
--
-- The order survives ONLY to word the reason (reasonWord below).
--
-- Returns an array of the order's words with duplicates removed, Armor and Block
-- appended when absent. The order's own array is never mutated.
function Verdict.relevanceSet(order)
	local set, seen = {}, {}
	local function add(word)
		if type(word) ~= "string" or seen[word] then return end
		seen[word] = true
		set[#set + 1] = word
	end
	if type(order) == "table" then
		for _, word in ipairs(order) do add(word) end
	end
	-- Armor and Block join UNCONDITIONALLY (RULING (b)) — after the order's own
	-- words, matching their tiebreak position (Armor then Block).
	add("Armor")
	add("Block")
	return set
end

-- ---- Armor type (install-17 playtest; re-ruled by the owner 2026-11-03) ------
--
-- Armor value only breaks a tie. It does not notice that a cloth belt is the
-- wrong material for a mail-wearing paladin, so a cloth quest reward used to
-- read TRADE_OFF against equipped mail. The install-17 rule compared the
-- CANDIDATE against the best type this class can wear at this level, which
-- blocked a leather drop for a paladin wearing CLOTH: the worn item is what the
-- candidate replaces, so the worn item is what it must be measured against.
-- For the slots that HAVE an armor type, and only when the worn material is
-- readable:
--   * worn material ranked ABOVE the candidate is a real cost on a TRADE,
--     never a veto of a win — a TRADE_OFF becomes NOT_UPGRADE; an UPGRADE
--     stays an Upgrade (armor type, like armor value, does not block a
--     ranked role-stat gain; Mightie 2026-11-29, Featherbead Bracers);
--   * worn material equal to or below the candidate changes nothing;
--   * an empty slot, or a worn material the tooltip did not yield, falls
--     through UNCHANGED (an unreadable worn item is not a downgrade).
--
-- ASSUMPTION (WoW: Forever classic beta). This client is Classic-era (1.12
-- rules, no GetTalentInfo). Nothing in this repo or in the Forever UI extracts
-- it vendors shows a different armor-proficiency breakpoint, so the table is
-- the vanilla one: warriors and paladins wear mail until 40 and plate after;
-- hunters and shamans wear leather until 40 and mail after; rogues and druids
-- stay leather; mages, priests and warlocks stay cloth. If Forever trains the
-- next armor type at a different level, only this table changes.
--
-- Fail safe: an unknown class or a non-number level returns nil and the caller
-- does not apply the rule. Cloaks, jewelry, shields, off-hands and weapons
-- have no armor-type rank here and are never downgraded by this rule.
Verdict.ARMOR_RANK = { cloth = 1, leather = 2, mail = 3, plate = 4 }

-- Highest threshold whose level is <= the character's level wins.
Verdict.ARMOR_BEST = {
	WARRIOR = { { level = 40, armor = "plate" }, { level = 1, armor = "mail" } },
	PALADIN = { { level = 40, armor = "plate" }, { level = 1, armor = "mail" } },
	HUNTER  = { { level = 40, armor = "mail" }, { level = 1, armor = "leather" } },
	SHAMAN  = { { level = 40, armor = "mail" }, { level = 1, armor = "leather" } },
	ROGUE   = { { level = 1, armor = "leather" } },
	DRUID   = { { level = 1, armor = "leather" } },
	MAGE    = { { level = 1, armor = "cloth" } },
	PRIEST  = { { level = 1, armor = "cloth" } },
	WARLOCK = { { level = 1, armor = "cloth" } },
}

local ARMOR_TYPE_SLOTS = {
	head = true, shoulders = true, shoulder = true, chest = true, robe = true,
	wrists = true, wrist = true, hands = true, hand = true,
	waist = true, legs = true, feet = true, foot = true,
}

function Verdict.bestArmor(classToken, level)
	if type(classToken) ~= "string" or type(level) ~= "number" then return nil end
	local rows = Verdict.ARMOR_BEST[classToken]
	if type(rows) ~= "table" then return nil end
	local best, bestLevel = nil, -1
	for _, row in ipairs(rows) do
		if type(row) == "table" and type(row.level) == "number"
			and type(row.armor) == "string"
			and level >= row.level and row.level >= bestLevel then
			best = row.armor
			bestLevel = row.level
		end
	end
	return best
end

-- The material word on a typed armor slot line ("Waist  Cloth", "Legs Leather").
-- Nil when the lines do not name one of those slots — a cloak's "Back", a ring's
-- "Finger", a weapon — so the caller leaves the verdict alone.
function Verdict.tooltipArmorMaterial(lines)
	if type(lines) ~= "table" then return nil end
	local materials = { "cloth", "leather", "mail", "plate" }
	for _, line in ipairs(lines) do
		if type(line) == "string" then
			local low = line:lower():gsub("^%s+", ""):gsub("%s+$", "")
			for _, mat in ipairs(materials) do
				local slot = low:match("^([%a]+)%s+" .. mat .. "$")
				if slot and ARMOR_TYPE_SLOTS[slot] then return mat end
			end
		end
	end
	return nil
end

-- A reason string when the WORN item's armor type is ABOVE the candidate's —
-- i.e. the player is wearing better material than the item being judged. nil
-- when the rule does not apply (no typed slot on either side, or a worn side
-- that was not read).
--
-- RULED BY THE OWNER 2026-11-03: the comparison is WORN vs CANDIDATE, not
-- candidate vs class-best. `wornLines` is the equipped item's own tooltip lines,
-- which the caller already holds in `eqLines`; when it is absent or carries no
-- armour material the rule falls through UNCHANGED, never as a block.
--
-- THE NOTE NAMES WHAT IS WORN (card t_d88b7f28, items 1 and 2). It used to read
-- "leather: you can wear mail" — the best material the CLASS could wear, which
-- never mentions the item being replaced and so never explains the soft cost it
-- is attached to. It now reads "leather: you're wearing mail": the actual trade.
--
-- That change removed this function's only use of the class and the level, and
-- with them the `bestArmor` gate that sat in front of the whole rule. That gate
-- was a fail-OPEN hole (item 2): with an unknown class or a level the table
-- could not place, `Verdict.bestArmor` returned nil, the function returned nil,
-- and a plate item judged against worn cloth stayed a clean UPGRADE — the one
-- case the rule exists for. The worn-vs-candidate comparison needs neither fact,
-- so it now runs whether or not a class-best is known, and `spec` is no longer
-- a parameter (it had no other reader here). One definition, one call site.
function Verdict.lowerArmorReason(lines, wornLines)
	local mat = Verdict.tooltipArmorMaterial(lines)
	if type(mat) ~= "string" then return nil end
	local worn = Verdict.tooltipArmorMaterial(wornLines)
	if type(worn) ~= "string" then return nil end
	local rank = Verdict.ARMOR_RANK
	if type(rank[mat]) ~= "number" or type(rank[worn]) ~= "number" then return nil end
	if rank[worn] > rank[mat] then
		return mat .. ": you're wearing " .. worn
	end
	return nil
end

-- ── ONE DIRECTION RULE, ONE COPY (card t_da23ec75) ─────────────────────────
-- The direction of ONE term: 1 = the candidate is ahead, -1 = behind, 0 = level.
--
-- Absence is a DIRECTION here, not a zero (the absent-stat rule below states the
-- same thing for the proof): a term present on one side only is that side being
-- ahead, and a term absent on BOTH sides is no information at all. Values are
-- compared directly when both sides carry the word.
--
-- THE TOOLTIP'S RESOLUTION IS HONOURED HERE (card t_645c7ae6, addendum (c)). A
-- Hit or Crit difference smaller than one tooltip step is the tooltip's
-- QUANTISATION, not a stat the player has, so it is LEVEL — `Verdict.
-- levelWithinResolution`, the SAME helper `Verdict.weightedScore` uses, called
-- at this one site rather than a second epsilon invented for the proof. It is a
-- no-op for every word with no factor (the helper returns false when the word
-- has no resolution), so only the two converted words move.
--
-- WHY IT HAS TO BE HERE AND NOT ONLY IN weightedScore. Once Hit and Crit are
-- proof terms this function is a second place that subtracts two of their
-- values, and the two values can arrive from DIFFERENT SURFACES: one side's line
-- placed by the text parser (a tooltip percent, lifted by its factor — 12 rating
-- renders "0.9%" and lifts back to 12.6), the other's explained by the client's
-- own read (the exact integer count). Left unforgiven, that pair is decided by
-- 0.6 of rounding — the exact defect card t_43f8cd6f closed one site away.
--
-- The proof (`Verdict.dominance`, next) and the two naming loops that word its
-- answer (gate 9 of `Verdict.evaluate`) read THIS function. That is the card's
-- point in one line: a pair must never be DECIDED by one rule and WORDED by
-- another, so a dominance outcome can always name the term that produced it.
local function termSign(word, c, e)
	if Verdict.levelWithinResolution(word, c, e) then return 0 end
	if c ~= nil and e ~= nil then
		if c > e then return 1 end
		if c < e then return -1 end
		return 0
	end
	if c ~= nil then return 1 end
	if e ~= nil then return -1 end
	return 0
end

-- The three-outcome dominance test over a list of TERMS.
--
--   dominant  — C >= W on every term, and C > W on at least one  -> UPGRADE
--   dominated — C <= W on every term, and C < W on at least one  -> NOT_UPGRADE
--   trade-off — better on some, worse on others                  -> trade-off
--   equal     — nothing differs                                 -> nil (the
--               caller's existing "equal" tiebreak fall-through)
--
-- ⚠ WHAT `terms` IS (card t_da23ec75 — the supersede of "the role's own order
-- terms"). It is the PROOF's term list, built by `Verdict.proofTerms`: the
-- class/role's documented ORDER first (so every reason is worded in the order's
-- own grammar, exactly as before) and then every word the pair's resolved pack
-- PRICES at a non-zero weight. "Order = wording, priced set = proof."
--
-- WHY. The order is a prose ranking of five core stats; the packs price ten
-- more words — Hit, Crit, AP, MP5, Defense, the survival
-- words. While the proof read only the order, those prices were multiplied into
-- a term the proof could not see: a pair that LOST crit still read a clean
-- "upgrade: better on Agility" at every weight, because nothing in the proof
-- knew crit existed. A price that cannot make a pair a trade-off is not being
-- weighed; it is being asserted. This function is the one place that is fixed,
-- and the order is still what WORDS the answer.
--
-- ⚠ Armor, Block and WeaponDps are NEVER terms of this proof, whatever their
-- price — the reason for each is stated once, on `Verdict.PROOF_EXEMPT`.
--
-- ⚠ THE ABSENT-STAT RULE (AC-F), and the reading chosen.
--
-- A stat present on ONE side only is NOT "unknown" by the time we are here.
-- Gates 5 and 8 (above) return UNKNOWN the moment a non-blank line on EITHER
-- side cannot be classified — so a pair reaches a verdict ONLY when every
-- line on both sides parsed cleanly. A stat with no line on a side therefore
-- means the item genuinely HAS none of it: it is a KNOWN absence, i.e. 0 of
-- that stat — not a fabricated value standing in for a read we could not make.
--
-- The convention below is therefore the card's option (a) read strictly, with
-- the one-sided term handled as its own DIRECTION rather than dropped:
--   * present on the CANDIDATE only -> the candidate is strictly GREATER there
--     (a gain);
--   * present on the WORN only      -> strictly LESSER (a loss);
--   * absent on BOTH sides          -> no information, ignored.
-- A pair is trade-off only when it has BOTH a gain and a loss — which is the
-- card's own definition ("better on SOME, worse on OTHERS"); a gain with no
-- loss is dominance, a loss with no gain is dominated. This is what keeps
-- AC-B (the Barkeeper pair: gain Stamina, gain Armor, lose Strength -> both)
-- and the live capture (gain Agility and Armor, lose nothing -> dominance)
-- correct at the same time. The one-sided term is NEVER printed as a 0: the
-- reason says "absent" (tradeOffReason below).
--
-- ⚠ Armor and Block are deliberately NOT terms of this proof — they are the
-- tiebreak (see gate 9 below). The exemption is a LIST, not a paragraph
-- repeated at each call site: `Verdict.PROOF_EXEMPT` carries Armor, Block and
-- WeaponDps with one reason each, and `Verdict.proofTerms` is its only reader.
-- The ruling behind the first two is E2 (t_8bc7d7f2, §4.1a) — "armour is never a
-- win, only a tiebreak", graded AC-E13(b) "armour never overturns a class-order
-- loss": inside the proof a higher-armour/lower-primary pair would read
-- TRADE_OFF and overturn the very loss that gate exists to keep.
--
-- Returns "dominant" | "dominated" | "trade-off" | nil, firstDiff
--   firstDiff — the first term (in term order) where the two sides differ, or
--               nil. Callers use it ONLY to word a reason; it never decides.
function Verdict.dominance(candStats, eqStats, terms)
	local cand = type(candStats) == "table" and candStats or {}
	local eq   = type(eqStats)   == "table" and eqStats   or {}
	local anyGreater, anyLesser = false, false
	local firstDiff = nil
	for _, word in ipairs(terms or {}) do
		local sign = termSign(word, rawget(cand, word), rawget(eq, word))
		if sign > 0 then
			anyGreater = true
		elseif sign < 0 then
			anyLesser = true
		end
		if sign ~= 0 and firstDiff == nil then firstDiff = word end
	end
	if anyGreater and anyLesser then return "trade-off", firstDiff end
	if anyGreater then return "dominant", firstDiff end
	if anyLesser then return "dominated", firstDiff end
	return nil, nil
end

-- Map the CLIENT's role literal onto this table's own role word, or nil when
-- there is no mapping (a pure class, an unmapped hybrid, a malformed value).
-- nil is the honest "no role resolved" — the caller's `order == nil` branch
-- stays UNKNOWN rather than guessing an order.
function Verdict.clientRoleWord(token, clientRole)
	if type(token) ~= "string" or type(clientRole) ~= "string" then return nil end
	local map = ROLE_ALIAS[token]
	if not map then return nil end
	return map[clientRole:upper()]
end

-- The documented, conservative vocabulary of Classic Era low-level items
-- (five words plus Armor). A word outside this list is UNKNOWN — never a
-- fabricated 0, and never dropped silently.
local KNOWN = {
	["Strength"]   = true,
	["Agility"]    = true,
	["Stamina"]    = true,
	["Intellect"]  = true,
	["Spirit"]     = true,
	["Armor"]      = true,
	-- Tier B (t_73e20edb), §8.2: `Block` is a real shield stat the client
	-- prints ("6 Block"), and it was suppressing because it was absent from
	-- this table — a shield failing closed on its own most shield-shaped
	-- line. Adding it here is necessary but not sufficient: an unconsumed
	-- word is ignored by orderedCompare, so `Block` ALSO joins the tiebreak
	-- as a second term after `Armor` (see gate 9). Not a weight, not a
	-- coefficient — a tiebreak term, the same shape E2 ruled for Armor.
	["Block"]      = true,
	-- Defect 2 (card t_548f0341): the client's own `ITEM_MOD_SPELL_POWER` key.
	-- The tooltip spells this stat as the sentence "Equip: Increases damage and
	-- healing done by magical spells and effects by up to 11."; no content
	-- pattern in this parser can read a number out of that sentence, so the line
	-- suppresses. It is KNOWN here so that the ONE value the client's own stat
	-- read hands us (11) can be folded in when it resolves that line — and so
	-- that nothing else has to change for it to be a real word.
	["SpellPower"] = true,
	-- Card t_3cdbb70a (DD-1): the four sentences parseLine_ now reads — the
	-- hit and crit phrasings, melee and spell. All four read ONE hit word and
	-- ONE crit word: the two spellings print the same stat, and the client's
	-- own recap says so verbatim ("Spell, melee, and ranged hit chance are
	-- combined, as are spell, melee, and ranged critical chance." — the ruling
	-- lives in the retirement note under WEIGHT_KEYS). Whether a word PRICES
	-- for a given class is the weight table's answer, never this table's.
	["Hit"]            = true,
	["Crit"]           = true,
	["FeralAttackPower"] = true,
	-- The extended reader's vocabulary: the client prints these words on a
	-- tooltip line of their own ("+12 Defense", "20 Attack Power", "10 MP5",
	-- "12 Weapon Skill"), and every one of them suppressed the item while it
	-- was absent from this table. They are KNOWN so a line naming them is
	-- ACCUMULATED rather than suppressed. Whether a profile PRICES a word is
	-- still the weight/tier table's answer: an unpriced known word is a zero,
	-- never a guess.
	--
	-- ⚠ The healing / spell-damage / school keys are NOT here any more: card
	-- t_4e1e1b1d (DD-2) declares Healing, SpellDamage and the six school
	-- powers itself, and this pack's older spellings (HealingPower,
	-- HolyDamage, …) were dropped with the parse that produced them, so that
	-- one stat has one name in the reader and in the packs. See
	-- ChestAdvisor__Verdict.lua.patch's header for the full list.
	["Defense"]          = true,
	["Dodge"]            = true,
	["Parry"]            = true,
	["AttackPower"]      = true,
	["RangedAttackPower"] = true,
	["WeaponDps"]        = true,
	["MP5"]              = true,
	["HP5"]              = true,
	["Haste"]            = true,
	["Expertise"]        = true,
	["ExpertiseRating"]  = true,
	["BlockChance"]      = true,
	["BonusArmor"]       = true,
	["SpellPenetration"] = true,
	["WandDps"]          = true,
	["WeaponSkill"]      = true,
	["WeaponSpeed"]      = true,
	-- The profession words (owner's live report, Dec 11, 2026): a
	-- profession skill line ("Equip: Increased Herbalism +2.") is not a
	-- combat stat and no profile prices one, but the words are KNOWN so
	-- the line is ACCUMULATED rather than suppressing the item whole.
	-- Pricing stays the tier tables' answer: unpriced, a profession
	-- word is a zero in every comparison, and the item judges on its
	-- real lines. The sentence clauses that produce these words sit
	-- beside the Defense pair below and are allowlist-gated.
	["Herbalism"]        = true,
	["Mining"]           = true,
	["Skinning"]         = true,
	["Fishing"]          = true,
	["Cooking"]          = true,
	["FirstAid"]         = true,
	["Enchanting"]       = true,
	["Alchemy"]          = true,
	["Blacksmithing"]    = true,
	["Leatherworking"]   = true,
	["Tailoring"]        = true,
	["Engineering"]      = true,
	-- The six resistance words (audit S2-03, Dec 12, 2026): a real
	-- resistance line ("+15 Fire Resistance") is not a combat stat
	-- and no shipped profile prices one, but the words are KNOWN so
	-- the line is ACCUMULATED rather than suppressing the item whole
	-- — the profession words' shape, for the same reason. Until this
	-- clause a resistance item refused on its own text line before
	-- the scoped gate's "ignored: Fire Resistance, not verified"
	-- disclosure could ever apply, the opposite of the owner's
	-- Dec 5, 2026 ruling (judge the pair, disclose the key). The
	-- allowlisted clause that produces these words sits in
	-- ratingWordOf below; the words stay unpriced, so a resistance
	-- line contributes a zero to every comparison and the item
	-- judges on its real lines.
	["HolyResistance"]   = true,
	["FireResistance"]   = true,
	["NatureResistance"] = true,
	["FrostResistance"]  = true,
	["ShadowResistance"] = true,
	["ArcaneResistance"] = true,
	-- Card t_4e1e1b1d (DD-2): healing-only and SCHOOL-specific spell damage.
	-- Until this card every one of these sentences suppressed the item
	-- ("cannot classify: Equip: Increases healing done by spells and effects by
	-- up to 22."), which is why a healer and a school-focused caster could get
	-- no verdict at all. They are separate words on purpose: +22 healing is not
	-- +22 spell power (it does nothing for a Warlock's Shadow Bolt), and Fire
	-- damage is not Frost damage (a Frost mage's Frostbolt gets nothing from
	-- Fire power). Which of them are worth anything to a given class is the
	-- weight table's answer, never this table's — see the SCHOOL POWER note in
	-- Weights.lua and, for the one class rule the packs imply, the MAGE
	-- max(Fire, Frost) note above weightedScore.
	["Healing"]        = true,
	-- Card t_8575389a: the DAMAGE half of the combined healing+damage sentence
	-- ("…and damage done by up to 14 for all magical spells and effects."), and
	-- the school-less damage-only sentence. It is NOT SpellPower: the sentence
	-- states damage alone, and this client gives it its own key
	-- (ITEM_MOD_SPELL_DAMAGE_DONE_SHORT). KNOWN here so the line classifies; it
	-- has no weight key at all (no 29th key, the owner's ruling), so no table
	-- prices it and it can only ever contribute 0 — the same shape as
	-- FeralAttackPower, and see the exemption note in wordUnpriced.
	["SpellDamage"]    = true,
	["HolyPower"]      = true,
	["FirePower"]      = true,
	["FrostPower"]     = true,
	["ShadowPower"]    = true,
	["NaturePower"]    = true,
	["ArcanePower"]    = true,
}

-- ---- Defect 2 (card t_548f0341): the client's own stat read -----------------
--
-- `C_Item.GetItemStats(itemLink)` returns the item's stats as a key -> value
-- table on this client. It is NOT a superset of the tooltip: the owner's worn
-- shield reads Armor 478 / Block 9 / Sta 4 / Spi 2 on the tooltip and
-- Armor 478 / Sta 4 / Spi 2 from the API — **Block is absent from it**. So the
-- API never REPLACES the text parse (replacing it would drop the very stat the
-- Tier-B shield card added on purpose). It only RESOLVES a line the text parser
-- could not place, in parseSide's reconciliation below.
--
-- This table is the ONLY place a client key becomes a stat word. It lists the
-- keys VERIFIED on this client, and nothing else — a key that is not verified
-- is ABSENT, so it resolves to nil and its line stays suppressive: the same
-- fail-closed answer as an absent API (AC-C of card t_795eee9e, executed in
-- ChestAdvisor/tests/t_795eee9e.js). Two verifications stand behind it:
--
--   * the owner's own live read (harvested 2026-10-07 from a level-22 character
--     paladin's helm and worn shield): STAMINA / STRENGTH / AGILITY / SPIRIT
--     in the `_SHORT` spelling, RESISTANCE0_NAME (the client's own name for
--     Armor), ITEM_MOD_SPELL_POWER_SHORT;
--   * the client's full key vocabulary (card t_795eee9e), the captured ground-truth
--     inventory "StatForge - ITEM_MOD Key Inventory (client ground truth) -
--     2026-10-04.md" — 133 keys extracted from the client binary (Wow.exe).
--     Every mapping below is spelled out of that inventory, not invented; the
--     inventory's own caveat still stands — the keys were extracted, not
--     measured against this addon, so a key the client names but never returns
--     for a real item stays harmless: it maps to a word the pair does not
--     carry, and the sum is untouched.
--
-- Both the `_SHORT` and the bare form are tolerated, because the client spells
-- the same key with and without the suffix depending on the stat (Stamina ships
-- as `ITEM_MOD_STAMINA_SHORT`; Armor ships as the bare-ish `RESISTANCE0_NAME`).
-- The matcher takes the LONGEST verified key the incoming key begins with, so
-- a specific key wins, and a suffix the client appends can never be mistaken
-- for a different stat: ITEM_MOD_HIT_RANGED_RATING reads from
-- ITEM_MOD_HIT_RANGED_RATING (not from any sibling), and
-- ITEM_MOD_RANGED_ATTACK_POWER reads RangedAttackPower, never the plain
-- AttackPower key (the prefixes differ before the suffix, so that read is not
-- possible). The vs-faction spellings (ITEM_MOD_*_VS_DEMON and the like) do
-- fold onto the base stat with the longest match — they ARE that stat for the
-- fight they name, and the addon prices one term for it.
Verdict.ITEM_STAT_KEYS = {
	ITEM_MOD_STAMINA     = "Stamina",
	ITEM_MOD_STRENGTH    = "Strength",
	ITEM_MOD_AGILITY     = "Agility",
	ITEM_MOD_SPIRIT      = "Spirit",
	-- RESISTANCE0 is the client's own name for the Armor stat. Verified against
	-- the owner's worn shield: 478 Armor on the tooltip == RESISTANCE0_NAME 478.
	RESISTANCE0          = "Armor",
	ITEM_MOD_SPELL_POWER = "SpellPower",
	-- Card t_8575389a: INTELLECT had no verified key until the owner's Hide of
	-- the Wild read (2026-10-20) returned `ITEM_MOD_INTELLECT_SHORT = 10` for the
	-- item's own "+10 Intellect" line. It was the LAST unmapped key on that read
	-- — apiStats reported it through `unmapped` and the pair failed closed as
	-- "cannot classify: ITEM_MOD_INTELLECT_SHORT (a client stat key this addon
	-- has not verified)" — on a caster's primary stat, which is the worst place
	-- in this table to have a hole. Spelled here from the same live read.
	ITEM_MOD_INTELLECT = "Intellect",
	-- ── card t_8575389a: the two halves of the combined sentence ──────────
	-- VERIFIED on the owner's live client (Forever beta, 2026-10-20) against Hide
	-- of the Wild, item:18510 — keys and values verbatim:
	--     ITEM_MOD_SPELL_HEALING_DONE_SHORT = 42
	--     ITEM_MOD_SPELL_DAMAGE_DONE_SHORT  = 14
	-- ONE number each, carried by the CLIENT: nothing is derived from the healing
	-- half (the card's superseded /3 fallback is not implemented anywhere). Before
	-- these two entries both keys were UNVERIFIED, which apiStats reports through
	-- `unmapped` — so an item the client had read perfectly still failed closed as
	-- "cannot classify: ITEM_MOD_SPELL_DAMAGE_DONE_SHORT (a client stat key this
	-- addon has not verified)". That was the last suppression on this path.
	--
	-- The key inventory this table used to cite (2026-10-04, extracted from the
	-- binary) listed no healing or damage key, and the DD-2 note above says so.
	-- The inventory was EXTRACTED, not measured; the owner's live read is the
	-- measurement, and it supersedes that silence for these two keys only.
	ITEM_MOD_SPELL_HEALING_DONE = "Healing",
	ITEM_MOD_SPELL_DAMAGE_DONE  = "SpellDamage",
	-- ── card t_795eee9e: the rest of the vocabulary the cited packs price ────
	-- ── card t_3cdbb70a (DD-1): HIT and CRIT are SPLIT ─────────────────────
	-- t_795eee9e folded melee, ranged and spell hit onto ONE word (and the
	-- same for crit), on the reasoning that the packs price a single
	-- hitRating / critRating. That reasoning was right about the PACK and
	-- wrong about the CLASS: a caster priced a melee-hit item at its spell-hit
	-- value, and a hybrid that uses both read the two halves as one number.
	-- Card t_9d3273cb UNIFIES them, and this time the fold is the CLIENT's own
	-- fact rather than an inference from the packs: on this client spell, melee
	-- and ranged hit are ONE stat, and so are the three crits (the recap
	-- sentence is quoted verbatim under WEIGHT_KEYS). DD-1's split therefore
	-- separated two spellings of one stat, and the cost fell on the caster: his
	-- spell-crit item priced 0.6 x 14 through the spell key while the SAME item
	-- read through the crit key priced 0.
	--
	-- So all eight client keys read the one word each — the generic
	-- `ITEM_MOD_HIT_RATING`, the MELEE and RANGED spellings, and the SPELL
	-- spelling alike. Which class actually pays for the stat is the weight
	-- table's answer: every table carries the pack's hitRating on HIT and its
	-- critRating on CRIT, caster and melee alike (Weights.lua).
	ITEM_MOD_HIT_RATING         = "Hit",
	ITEM_MOD_HIT_MELEE_RATING   = "Hit",
	ITEM_MOD_HIT_RANGED_RATING  = "Hit",
	ITEM_MOD_HIT_SPELL_RATING   = "Hit",
	ITEM_MOD_CRIT_RATING        = "Crit",
	ITEM_MOD_CRIT_MELEE_RATING  = "Crit",
	ITEM_MOD_CRIT_RANGED_RATING = "Crit",
	ITEM_MOD_CRIT_SPELL_RATING  = "Crit",
	-- Attack power: the pack's one attackPower term. The client's melee
	-- spelling folds onto it; its ranged spelling keeps a SEPARATE word,
	-- because the client treats it as a separate stat and one cited pack
	-- (hunter-marksman) prices it under that name.
	--
	-- FERAL is its own word (card t_3cdbb70a, DD-1 item 1). The Classic line
	-- reads "Increases attack power by N in Cat, Bear, Dire Bear, and Moonkin
	-- forms only" — worth ZERO to a Warrior, Paladin, Shaman, Hunter or Rogue,
	-- and t_795eee9e priced it at their AP weight (0.45 / 0.4 / 0.4 / 0.3 /
	-- 0.4). One word, one term: the feral spelling must not fold onto
	-- AttackPower. No pack in the quote prices a feral term, so FAP is 0 on
	-- every table until DD-3 gives Feral a table of its own (out of scope
	-- here), and the gate never closes a pair on it (wordUnpriced).
	ITEM_MOD_ATTACK_POWER        = "AttackPower",
	ITEM_MOD_MELEE_ATTACK_POWER  = "AttackPower",
	ITEM_MOD_FERAL_ATTACK_POWER  = "FeralAttackPower",
	ITEM_MOD_RANGED_ATTACK_POWER = "RangedAttackPower",
	-- Per-5-second regeneration: the client's two separate keys.
	ITEM_MOD_MANA_REGENERATION   = "MP5",
	ITEM_MOD_HEALTH_REGEN        = "HP5",
	-- The survival terms of the tank packs (defense / dodge / parry ratings).
	ITEM_MOD_DEFENSE_SKILL_RATING = "Defense",
	ITEM_MOD_DODGE_RATING         = "Dodge",
	ITEM_MOD_PARRY_RATING         = "Parry",
	-- Block VALUE is the Tier-B "N Block" stat, which the client's API names
	-- ITEM_MOD_BLOCK_VALUE_SHORT. The owner's worn shield shows the API can
	-- also OMIT it (Block 9 on the tooltip, no key in the read) — the text
	-- path stays the reader there (AC-F), and this mapping only adds the API's
	-- shape of the same line when the client does return it.
	ITEM_MOD_BLOCK_VALUE         = "Block",
	-- Weapon DPS, when the client names it (the inventory spells it
	-- ITEM_MOD_DAMAGE_PER_SECOND_SHORT): the packs price it as weaponDps, and
	-- where they do, the table prices it as WDN.
	ITEM_MOD_DAMAGE_PER_SECOND   = "WeaponDps",
	ITEM_MOD_HASTE_RATING        = "Haste",
	ITEM_MOD_HASTE_MELEE_RATING  = "Haste",
	ITEM_MOD_HASTE_RANGED_RATING = "Haste",
	ITEM_MOD_HASTE_SPELL_RATING  = "Haste",
	ITEM_MOD_EXPERTISE_RATING    = "ExpertiseRating",
	ITEM_MOD_BLOCK_RATING        = "BlockChance",
	ITEM_MOD_SPELL_PENETRATION   = "SpellPenetration",
	-- DD-2 maps the healing and the damage half of the combined sentence
	-- itself (…_SPELL_HEALING_DONE -> Healing, …_SPELL_DAMAGE_DONE ->
	-- SpellDamage, both behind the owner's live read), so this pack does not
	-- map them a second time: a duplicate key here would silently win over
	-- DD-2's and split one stat into two words. The SCHOOL keys are still this
	-- pack's, spelled with DD-2's words so the client read and the text parse
	-- land on the same key.
	ITEM_MOD_HOLY_POWER          = "HolyPower",
	ITEM_MOD_FIRE_POWER          = "FirePower",
	ITEM_MOD_FROST_POWER         = "FrostPower",
	ITEM_MOD_SHADOW_POWER        = "ShadowPower",
	ITEM_MOD_NATURE_POWER        = "NaturePower",
	ITEM_MOD_ARCANE_POWER        = "ArcanePower",
	ITEM_MOD_BONUS_ARMOR         = "BonusArmor",
	ITEM_MOD_EXTRA_ARMOR         = "BonusArmor",
	-- ITEM_MOD_ARMOR_SHORT is deliberately NOT entered here. It was
	-- mapped to BonusArmor in v0.3.61 on inference, probe-pending; the
	-- owner's live probe (Dec 5, 2026) read a worn item carrying two
	-- armor numbers and the key was ABSENT — C_Item.GetItemStats on
	-- this client returns template stats only, enchants excluded, so
	-- the enchant's +24 armor never reaches this table, and no template
	-- read has ever produced the key. An unproven mapping is not a
	-- verified one: Jeremy's ruling (Dec 5, 2026; v0.3.63) pulls it,
	-- and the key returns to unverified. The scoped AC-C gate below
	-- names the word it would price (Armor) and treats it like every
	-- other unverified key.
}

-- May the client's own stat read EXPLAIN this tooltip line?
--
-- Card t_548f0341 (Defect 2) widens what is readable, so it must not overturn a
-- line that is suppressive BY DESIGN. The design (t_97a8ea03 scoping / E1 AC-E8)
-- keeps exactly ONE shape suppressive with no exception, including when
-- color-coded: "Set: <name>" — a set bonus, and this client has no set API.
--
-- The guard is not cosmetic. A set NAME is free text a player picks from, and it
-- can contain a stat word: "Set: Spirit of the Bear" while the client's read also
-- names Spirit would otherwise be claimed by the reconciler, the line would stop
-- suppressing, and the item would become UPGRADE-reachable — precisely the
-- outcome AC-E8 forbids. Measured before the guard existed: with an injected
-- { Spirit = 5 } the pair read UPGRADE / "better on Agility".
--
-- ---- The module's ONE de-colour normaliser (card t_02877bb4) ----------------
--
-- Every consumer of "the surviving content after the colour escapes" goes
-- through this function: parseLine_, Verdict.reconciliationSafe and
-- Verdict.lineCarriesNumber. Before this card each of the three carried its OWN
-- copy of the strip, so the module's claim to "one shared test" was false in the
-- one way that mattered — the three could (and did) drift.
--
-- WHAT IT REMOVES, and in the order it must:
--   1. the colour code — `|c` + EIGHT hex digits (AARRGGBB). Eight is the
--      client's fixed width and is what parseLine_ already keyed on; a
--      greedy `%x+` would EAT THE FIRST DIGIT OF THE CONTENT of a coloured
--      line ("|cffffffff2 Sturdy Tunic"), turning a number-bearing line into a
--      number-free one and silently changing a verdict. Width 8 is the safe
--      and correct form.
--   2. the `|r` reset. This must run BEFORE step 3, or step 3 strips the
--      introducer and leaves a bare `r` glued to the content ("Soulbound|r"
--      -> "soulboundr", which matches no clause).
--      ⚠ It removes a reset only where the `r` is NOT the first letter of the
--      following word (`%A`), plus the end-of-string form. A bare `gsub("%|r",
--      "")` also eats the leading "r" of a following WORD, and that is a real
--      defect, measured: de-colouring "|cff1eff00|Requires Level 21" gave
--      "equires level 21", the requires-level clause stopped matching, and a
--      STRUCTURAL line began suppressing — a verdict changed purely by adding a
--      colour prefix. The guard is only reachable when a colour code is
--      immediately followed by another escape (`…|cff1eff00|…`), which is the
--      same shape family as this card's own defect; both are pinned by
--      AC-B-invariant in the tests.
--   3. any surviving `|` — the RESIDUAL INTRODUCER. This is the defect this
--      card exists for. A colour code that is immediately followed by another
--      escape keeps its introducer after steps 1-2:
--          "|cff1eff00|Set: Defias Leather|r"  ->  "|set: defias leather"
--      and the carve-out's `^set%s*:` anchor — which keys on the SURVIVING
--      content rather than on a shape prefix — never fires, so the line stops
--      suppressing and the item becomes UPGRADE-reachable. Measured at the
--      pre-card base: UNKNOWN; measured before this fix: UPGRADE.
--
-- Why a lone `|` can be removed unconditionally: in this client's tooltip text
-- a single `|` ALWAYS opens an escape sequence — a literal pipe ships doubled
-- ("||"). So a `|` still standing after steps 1-2 is escape residue by
-- construction, never content.
--
-- HONEST SCOPE, unchanged from the pre-card note: steps 1-3 do not model every
-- escape. The `|H…|h` hyperlink wrapper and the `|A:…|a` texture markup lose
-- only their introducers, so their payloads survive verbatim; a payload that
-- carries digits therefore still reads as number-carrying and still suppresses
-- — i.e. it fails CLOSED, which is the safe direction.
local function deColour_(s)
	return s:gsub("%|c%x%x%x%x%x%x%x%x", "")  -- 1. colour open: |c + AARRGGBB
		:gsub("%|r(%A)", "%1")                 -- 2. reset, only when NOT followed by a letter
		:gsub("%|r$", "")                      -- 2b. and the same at end-of-string
		:gsub("%|", "")                        -- 3. any orphaned introducer
end

-- Keys on the SURVIVING content after the de-colour normaliser (`deColour_`,
-- the SAME one parseLine_ and lineCarriesNumber use), never on the shape prefix.
function Verdict.reconciliationSafe(line)
	if type(line) ~= "string" then return false end
	local low = line:gsub("^%s+", ""):gsub("%s+$", "")
	local plain = deColour_(low:lower())
	if plain:match("^set%s*:") then return false end
	return true
end

-- ---- Card t_b7a9e7a5: cosmetics never change a verdict, only stats do -------
--
-- The owner's ruling, quoted: "lets make it to where it doesnt matter the
-- cosmetics, just stats." The rule this card implements:
--
--   A tooltip line carrying NO number can NEVER suppress a verdict.
--   A line that carries a number and cannot be read STILL suppresses.
--
-- The caution belongs on unreadable NUMBERS — that is a stat we may have
-- mis-read — never on PROSE we did not recognise. The defect this fixes is
-- visible and self-contradictory: the client appends wardrobe chrome to the
-- QUEST-GIVER tooltip ("You haven't collected this appearance") and not to the
-- BAG tooltip, so ONE item with IDENTICAL stats (61 Armor / +5 Str / +5 Sta)
-- read UNKNOWN on the quest reward and UPGRADE in the bags. Enumerating English
-- chrome can never deliver that invariant — the client will add the next string
-- — so the rule is keyed on the line's own SHAPE, not on a vocabulary.
--
-- ⚠ The test runs on the DE-COLOURED form, for a load-bearing reason: a colour
-- escape ("|cff00ff00") is itself EIGHT HEX DIGITS. Testing the raw text would
-- read every colour-coded cosmetic line as number-carrying, the rule would
-- never fire on the very screenshots this card exists for, and it would look
-- correct while doing nothing. The strip is `deColour_` — the module's ONE
-- normaliser, the SAME one parseLine_ and `reconciliationSafe` use (card
-- t_02877bb4 made that literal: three call sites shared one definition).
--
-- HONEST SCOPE: `deColour_` removes the `|c…`/`|r` escapes and the residual
-- introducer, but it does not model every escape. Another escape form whose
-- payload carries digits (the client's `|A:coin-silver:14:14:2:0|a` texture
-- markup) keeps its digits, so such a line still reads as number-carrying and
-- still suppresses — i.e. it fails CLOSED, which is the safe direction.
--
-- ⚠ WHAT THIS TEST IS NOT (card t_195a0e07). This is ONE gate, and the
-- paragraph above used to be read as more than it says. parseLine_ does place
-- digit-bearing chrome structurally — but a tooltip's lines reach parseLine_
-- only through `Verdict.splitForeign`, which runs FIRST and decides WHICH lines
-- the classifier is ever asked about. While that split set lines aside by
-- POSITION (anything numbered after a "Sell Price" line), a "+5 Frost
-- Resistance" the reader could not place was taken out of the set before any
-- classifier saw it, and the pair JUDGED. So "every digit-bearing chrome line
-- is structural-classified before it ever reaches this test" was true and was
-- still not the property that mattered: whether an UNPLACEABLE line reached
-- the judge is splitForeign's property, and since t_195a0e07 it is a property
-- of the LINE (another addon's marker), never of where the line sits.
-- the line sits.
function Verdict.lineCarriesNumber(line)
	if type(line) ~= "string" then return false end
	local low = line:gsub("^%s+", ""):gsub("%s+$", "")
	local plain = deColour_(low:lower())
	return plain:find("%d") ~= nil
end

-- ---- Card t_d8de0090: name the lines, do not only count them ----------------
--
-- The pre-card message was "partial read: 2 cosmetic lines ignored" — a COUNT.
-- A player reading it cannot tell WHICH lines were set aside from his own
-- comparison, so the disclosure satisfied the letter of the honesty rule (say
-- something was skipped) and failed the point (say WHAT). Card t_d8de0090
-- replaces the count with the lines themselves:
--
--   partial read: "You haven't collected this appearance" ignored
--   partial read: "Collected appearance" and "Warbound until equipped" ignored
--
-- The words are the PLAYER'S words: the tooltip line as he reads it, with the
-- client's colour escapes removed by `deColour_` — this module's ONE
-- normaliser, the same one parseLine_, reconciliationSafe and
-- lineCarriesNumber already share (card t_02877bb4 made that literal). Nothing
-- is TRANSLATED here, and that is deliberate:
--
--   * A new table of "cosmetic strings" is exactly what card t_b7a9e7a5
--     forbids. The client appends the next sentence whenever it likes, so a
--     vocabulary that has to grow is a vocabulary that will be wrong.
--   * The verdict-word map (ChestAdvisor's `TOOLTIP_UI.words`) names
--     OUTCOMES, not tooltip prose: quoting the line keeps one map per job
--     rather than overloading the outcome map with an English dictionary.
--
-- Truncation is VISIBLE (an ellipsis), never silent: a line longer than
-- PARTIAL_LINE_MAX is cut and marked, and when more lines were skipped than
-- PARTIAL_NAMES_MAX can be named the sentence states the remainder as a count
-- ("and 2 more") instead of pretending to be complete. THE COUNT IS NOT LOST —
-- the raw surface (`/up diag`) records the count and the untouched raw lines
-- (ChestAdvisor.lua, card t_d8de0090 AC-D); this surface is the player-facing
-- one and its job is to NAME them.
local PARTIAL_LINE_MAX  = 40   -- own text of ONE line, before the ellipsis
local PARTIAL_NAMES_MAX = 2    -- lines named before the rest become "and N more"
local PARTIAL_ELLIPSIS  = "…"

-- The player words of ONE tooltip line: de-coloured, whitespace-collapsed and
-- trimmed, then visibly truncated. Pure; never throws; "" for a non-line (so a
-- caller can skip it rather than print a stray pair of quotes).
function Verdict.lineWords(line)
	if type(line) ~= "string" then return "" end
	local plain = deColour_(line)
	plain = plain:gsub("%s+", " ")
	plain = plain:gsub("^ ", ""):gsub(" $", "")
	if plain == "" then return "" end
	if #plain <= PARTIAL_LINE_MAX then return plain end
	-- Cut on a WORD boundary inside the cap, so the text reads rather than
	-- chops: take the last space of the capped prefix when there is a usable
	-- one (a very short prefix would keep a single stray word and no context).
	local cut = plain:sub(1, PARTIAL_LINE_MAX)
	local spaceAt = cut:match("^.*() ")
	if spaceAt ~= nil and spaceAt >= 12 then cut = plain:sub(1, spaceAt - 1) end
	-- Never split a multi-byte character: bytes 0x80..0xBF are UTF-8
	-- continuation bytes, and half a character renders as a replacement glyph
	-- in the client's font. Back off to the character boundary.
	while #cut > 0 do
		local b = cut:byte(#cut)
		if b < 0x80 or b > 0xBF then break end
		cut = cut:sub(1, #cut - 1)
	end
	return cut .. PARTIAL_ELLIPSIS
end

-- The disclosure (card t_b7a9e7a5, requirement 5; REWORDED by card t_d8de0090).
-- When a cosmetic line was IGNORED rather than suppressing, the verdict still
-- appears — and the fact that something was skipped must be AVAILABLE to a
-- caller, never silently implied away. This renders that fact as a short,
-- deterministic suffix, or "" when nothing was skipped, so a caller can append
-- it (or test it) without owning the wording. It is deliberately NOT part of
-- the headline verdict word: the arrow still means exactly what it meant.
--
-- `ignored` is the array parseSide/statTable/evaluate hand back (raw lines, in
-- the order they were met).
--
-- `foreign` (card t_4ff4ebef, OPTIONAL) is the array of composed-but-not-the-item
-- lines the parse set aside. It is a SEPARATE clause — "1 addon line not read" —
-- because a foreign line is not the item's cosmetic prose and must never be
-- added to the cosmetic count. Omitted (nil) by every caller that has no such
-- list, which keeps the cosmetic-only wording byte-identical to what card
-- t_d8de0090 shipped.
--
-- ⚠ The foreign count applies the SAME honesty rule as the cosmetic remainder
-- (the reviewer's re-review of PR #44, item B, 2026-10-18): an entry that DE-COLOURS
-- TO NOTHING is not a line the player could have read, so it never inflates
-- "N addon lines not read". The commit message of 033a743 claimed such an
-- entry "cannot carry a blank" — that claim was wrong: the foreign array is the
-- raw set-aside list, and a colour-only line ("|cffffffff|r") inside a foreign
-- block is recorded there verbatim. The predicate is Verdict.lineWords, the
-- same normaliser that decides whether a cosmetic entry is real, so a line that
-- de-colours to nothing counts in neither clause.
--
-- Shape of the sentence, and why each arm is what it is:
--   ""                                              nothing was set aside at all
--   partial read: "X" ignored                       one cosmetic line, quoted in full
--   partial read: "X" and "Y" ignored               two, both named (t_d8de0090 AC-A)
--   partial read: "X", "Y" and 2 more ignored       more unnamed REAL lines than
--                                                   can be shown. Blank entries
--                                                   in the array are NOT lines
--                                                   and never inflate this
--                                                   remainder (the owner's n1
--                                                   ruling on PR #44: count
--                                                   what was actually set
--                                                   aside, not empty slots).
--   partial read: 3 cosmetic lines ignored          DEGENERATE input only:
--                                                   nothing can be quoted, so
--                                                   there is no remainder to
--                                                   inflate — the count is the
--                                                   honest fallback (card
--                                                   t_d8de0090 AC-C: a skip
--                                                   that cannot be NAMED still
--                                                   reports; "" would claim a
--                                                   full read).
--   partial read: 1 addon line not read             foreign only, counted (t_4ff4ebef)
--   partial read: "X" ignored, 2 addon lines not read
--                                                   both sides set aside — the
--                                                   cosmetic half NAMES the lines
--                                                   (t_d8de0090), the foreign half
--                                                   keeps its COUNT clause
--                                                   (t_4ff4ebef); a line is
--                                                   never reported as both, and
--                                                   the two clauses stay one
--                                                   sentence so they cannot drift.
function Verdict.partialNote(ignored, foreign)
	local ni = 0        -- REAL lines: entries with player words (the n1 count)
	local slots = 0     -- entries the parse set aside, blank or not
	if type(ignored) == "table" then
		for _, line in ipairs(ignored) do
			slots = slots + 1
			if Verdict.lineWords(line) ~= "" then ni = ni + 1 end
		end
	end
	local nf = 0        -- REAL foreign lines: entries with player words (item B)
	if type(foreign) == "table" then
		for _, line in ipairs(foreign) do
			-- The foreign clause's own n1: an entry that de-colours to nothing
			-- is not a line the player could have read, so it never inflates
			-- the count. A foreign list of NOTHING BUT such entries therefore
			-- says nothing at all (falls through to the "" below).
			if Verdict.lineWords(line) ~= "" then nf = nf + 1 end
		end
	end
	-- `slots > 0` is the cosmetic half's own test: every REAL line is also a
	-- slot, so the separate `ni > 0` it used to carry could never change the
	-- answer (the reviewer's re-review note, PR #44).
	if slots == 0 and nf == 0 then return "" end
	-- The cosmetic half NAMES the lines it set aside, in the player's own words
	-- (card t_d8de0090): up to PARTIAL_NAMES_MAX are quoted, the remainder is
	-- stated as a count, and a list that cannot be named at all falls back to
	-- the count rather than claiming a full read. Two counts, by the ruling:
	-- the remainder ("and N more") counts only unnamed REAL lines — a blank
	-- entry is not a line and never inflates it (the owner's n1 ruling on PR
	-- #44) — while the un-namable fallback counts every entry the parse set
	-- aside, because a skip that cannot be named must still report (card
	-- t_d8de0090 AC-C).
	--
	-- ⚠ A blank slot is NOT unreachable from the rendered path (the reviewer's
	-- re-review of PR #44, item A, 2026-10-18). The readers trim WHITESPACE,
	-- and a colour-only line ("|cffffffff|r") is not whitespace: it survives
	-- the trim, de-colours to nothing, is tagged cosmetic by parseLine_, and
	-- lands in `ignored` like any other entry — measured, 3 real cosmetic
	-- lines + one colour-only blank render `..., "B" and 1 more ignored` on
	-- this module and `and 2 more` on the pre-ruling one. That is why the
	-- ruling is pinned TWICE (a rendered-path fixture in upgrade_test.js and
	-- the module-level one), not once: the module pin alone would leave the
	-- reachability of the shape a claim instead of a measurement.
	--
	-- Card t_4ff4ebef: a foreign line is NOT a cosmetic line, so it gets its own
	-- COUNT clause rather than being added to the cosmetic total or named as the
	-- item's prose. With `foreign` nil there is no foreign clause at all, and
	-- the sentence is byte-identical to what card t_d8de0090 shipped. One call
	-- owns both clauses, so the two can never drift apart.
	local parts = {}
	if slots > 0 then
		local named = {}
		for _, line in ipairs(ignored) do
			if #named < PARTIAL_NAMES_MAX then
				local words = Verdict.lineWords(line)
				if words ~= "" then named[#named + 1] = '"' .. words .. '"' end
			end
		end
		if #named == 0 then
			-- Nothing quotable in ANY entry (card t_d8de0090 AC-C): a skip that
			-- cannot be NAMED still reports. This arm counts the ENTRIES the
			-- parse set aside — blank entries are exactly the input it exists
			-- for — while the n1 rule governs the NAMED remainder below, which
			-- cannot fire here (rest would count the same thing twice).
			parts[#parts + 1] = slots .. " cosmetic line"
				.. ((slots == 1) and "" or "s") .. " ignored"
		else
			local rest = ni - #named
			local list
			if rest > 0 then
				-- Commas, not a second "and": "A" and "B" and 2 more reads as a mistake.
				list = table.concat(named, ", ") .. " and " .. rest .. " more"
			elseif #named == 1 then
				list = named[1]
			else
				list = named[1] .. " and " .. named[2]
			end
			parts[#parts + 1] = list .. " ignored"
		end
	end
	if nf == 1 then
		parts[#parts + 1] = "1 addon line not read"
	elseif nf > 1 then
		parts[#parts + 1] = nf .. " addon lines not read"
	end
	return "partial read: " .. table.concat(parts, ", ")
end

-- ==== PERCENT -> RATING: THE ONE CONVERSION POINT (card t_ea404bae) ========
--
-- THE MEASUREMENT. The owner's in-game read on 2026-10-18, on the live
-- WoW: Forever client, via `/dump C_Item.GetItemStats(link)`:
--
--   Reliquary Mantle (ilvl 33)  ITEM_MOD_HIT_RATING_SHORT  = 4
--                               tooltip "+0.4% hit"        => 10 rating = 1% hit
--   Illusionary Rod  (ilvl 39)  ITEM_MOD_CRIT_RATING_SHORT = 14
--                               tooltip "+1.0% crit"       => 14 rating = 1% crit
--
-- Both match the TBC level-60 rating conversions exactly. Two client facts are
-- part of the read and are not to be re-litigated: plain `GetItemStats` prints
-- NOTHING on this client (`C_Item.GetItemStats` works), and there is no
-- `/touchstone stats` command — do not cite one anywhere.
--
-- WHICH UNIT WINS, AND WHY IT IS THE RATING (the reviewer's ruling on this card,
-- 2026-10-19 — it REVERSES the direction the earlier commits on this branch
-- took, and the reversal is deliberate: normalise to RATING, not to percent).
-- The API key is ALWAYS a rating (`ITEM_MOD_*_RATING_SHORT`); there is no
-- percent-valued key. A rating count is the client's own number for the stat,
-- the one that grows as items get better and the one the game actually adds
-- up. The tooltip's percent is that number RENDERED at a scale of ten or
-- fourteen. So the RATING is the unit of record everywhere in this module, and
-- the only number that ever needs arithmetic is the one the tooltip states: a
-- percent, multiplied UP by its word's rating-per-percent constant.
--
-- SO apiStats DOES NO ARITHMETIC AT ALL (the earlier divisor is GONE). Every
-- number the client's stat read contributes to a comparison crosses
-- Verdict.apiStatWord/apiStats below — the module's single raw-key ->
-- stat-word boundary, which runs BEFORE pricing (parseSide, the gates, the
-- weighted layer, all downstream) — and it crosses UNCHANGED: it is already in
-- the unit of record.
--
-- THE ONE CONVERSION SITE is Verdict.ratingFromPercent, called from exactly
-- one place: the four hit/crit sentences in parseLine_. Nothing else in the
-- addon multiplies or divides a stat value by ten or fourteen. The client path
-- is pass-through and the tooltip path is lifted once, which is the whole
-- discipline: a stat table converted twice is as wrong as one never converted,
-- and a weight table that has been quietly rescaled is indistinguishable from
-- a wrong one. Weights.lua is NOT touched by this card (AC-4/AC-7: the weights
-- stay what the packs say; the numbers arriving at them change unit).
--
-- THE ARITHMETIC CONSEQUENCE IS STATED, NOT HIDDEN. A pack's price is now
-- multiplied against a rating count instead of a percent, so a hit or crit
-- term counts ten or fourteen times what the same pair counted before this
-- card. That is what the ruling asks for and what the changed-verdict sweep
-- measures row by row (docs/t_ea404bae-changed-verdicts.txt names every row
-- that moved and why).
--
-- THE SPELL WORDS GET THE SAME FACTOR BECAUSE THEY ARE THE SAME WORDS (card
-- t_9d3273cb). No separate spell constant exists here and none is invented: all
-- four tooltip sentences — melee hit, spell hit, melee crit, spell crit — lift
-- through this one function, and the two client keys that used to answer to a
-- spell word now answer to HIT and CRIT alike. THE FACT is the client's own
-- recap, read verbatim:
--
--   "Spell, melee, and ranged hit chance are combined, as are spell, melee,
--    and ranged critical chance."
--
-- Card t_ea404bae's withdrawn addendum gave those two words no factor and left
-- them on the unconfirmed lists; this card ends that. With one word and one
-- factor a pair whose SAME true value arrives as a client read (rating) on one
-- side and a tooltip (percent) on the other reads EQUAL — which is what the
-- melee halves already did — instead of failing closed on a difference the
-- units invented. Pinned by the mixed-unit case in
-- ChestAdvisor/tests/t_9d3273cb.js.
--
-- DODGE and PARRY are deliberately NOT in this table: nobody has measured their
-- scale, and inventing a factor for them would be an unmeasured claim wearing
-- the same clothes as a measured one. They stay unconfirmed and their guard
-- still fires (AC-5).
Verdict.HIT_RATING_PER_PERCENT  = 10
Verdict.CRIT_RATING_PER_PERCENT = 14
-- Forever 1.60.1 build 70862 combatratings.txt (same scale ForeverDB uses):
Verdict.HASTE_RATING_PER_PERCENT      = 10
-- Expertise has no sourced rating-per-percent on Forever (combatratings.txt
-- has no expertise entry). Percent tooltip text is stored as a percent and
-- compared directly to Wowhead's 6.5% / 14% caps. A rating-only line is
-- accumulated as ExpertiseRating and cannot be clamped.
Verdict.DODGE_RATING_PER_PERCENT      = 12
Verdict.PARRY_RATING_PER_PERCENT      = 15
Verdict.BLOCK_CHANCE_RATING_PER_PERCENT = 5

-- WORD -> rating points per 1% of that word. A tooltip PERCENT times its entry
-- is the RATING count the client's own read returns for the same stat. The
-- whole table: a word absent from it carries no factor. Hit, crit, haste,
-- dodge, parry and block chance all lift here so a "by 1%" sentence and a
-- "+N Rating" line land on the same raw-rating unit the packs price.
-- Expertise is absent: there is no sourced factor, so a percent sentence
-- stays a percent. Read by ratingFromPercent ONLY.
Verdict.PERCENT_TO_RATING = {
	Hit         = Verdict.HIT_RATING_PER_PERCENT,
	Crit        = Verdict.CRIT_RATING_PER_PERCENT,
	Haste       = Verdict.HASTE_RATING_PER_PERCENT,
	Dodge       = Verdict.DODGE_RATING_PER_PERCENT,
	Parry       = Verdict.PARRY_RATING_PER_PERCENT,
	BlockChance = Verdict.BLOCK_CHANCE_RATING_PER_PERCENT,
}

-- ── CARD t_9d718a77: THE SPELLINGS THE CLIENT PRINTS FOR THOSE WORDS ──────
-- The equal-damage-per-second gate reads Hit and Crit through
-- Verdict.beyondResolution, which compares the keys of PERCENT_TO_RATING. That
-- gate was STARVED: the parser placed exactly ONE spelling of each word — the
-- bare "+12 Crit" / "+10 Hit" the generic clause already read — and every other
-- shape the client prints fell into the unknown bucket, where the weapon path
-- DROPPED it instead of refusing. Measured at c7b7997 on a Retribution paladin,
-- both weapons at 10.00 dps with only the candidate's stat line changing:
--
--     +12 Crit Rating   -> NOT_UPGRADE — equal weapon damage per second (10.00)
--     +1% Crit          -> NOT_UPGRADE — equal weapon damage per second (10.00)
--     +1% Hit           -> NOT_UPGRADE — equal weapon damage per second (10.00)
--     +12 Crit          -> UNKNOWN — cannot judge: Crit (the two weapons tie ...)
--
-- So a confident "the same" went out over lines the parse never understood.
--
-- WHAT IS ACCEPTED, AND WHY EACH ONE. The two WORDS are the scale's own, so the
-- only question this table answers is which tooltip text names them:
--
--   "crit", "hit"                     — already read by the generic "+N Word"
--                                      clause; listed so this table is the WHOLE
--                                      vocabulary of the two words rather than a
--                                      patch beside one spelling.
--   "crit rating", "hit rating"       — the client's own key names (the verified
--                                      ITEM_MOD_HIT_RATING / ITEM_MOD_CRIT_RATING
--                                      and their MELEE/RANGED/SPELL siblings), and
--                                      the rendered lines this repo has captured:
--                                      "4 Hit Rating" / "6 Crit Rating" on the
--                                      owner's Reliquary Mantle read.
--   "critical strike", "critical
--    strike rating"                  — the client's own word for the stat, taken
--                                      from its own sentence ("...get a critical
--                                      strike...") which this file already reads,
--                                      plus the same rating suffix.
--   the melee/ranged/spell prefixes  — the remaining verified key stems
--                                      (ITEM_MOD_HIT_MELEE_RATING, …_RANGED_…,
--                                      …_SPELL_…, and CRIT likewise). They are the
--                                      same stat by the client's own recap, quoted
--                                      verbatim under WEIGHT_KEYS ("Spell, melee,
--                                      and ranged hit chance are combined, as are
--                                      spell, melee, and ranged critical chance"),
--                                      which is also why ITEM_STAT_KEYS folds all
--                                      eight keys onto the two words.
--
-- A PERCENT sign on the line ("+1% Crit") is the same stat in the unit the
-- tooltip prints, and the rating-tip clause lifts it through the ONE
-- conversion (ratingFromPercent) exactly as the four sentences do.
--
-- WHAT IS NOT ACCEPTED, DELIBERATELY: every other spelling — the spell/melee
-- prefixes, "chance to", a school-scoped variant, and "Weapon Skill" above all.
-- The first group has no measured rendering on this tree, and Weapon Skill is a
-- WORD THE SCALE DOES NOT CARRY: pricing it is a vocabulary decision for the
-- owner (card t_9d718a77's question, not its step). An unlisted spelling does
-- not go quiet any more — the rating-tip clause below places nothing, the line
-- stays digit-bearing and unplaceable, and the equal claim REFUSES on it (see
-- the unread-line rule in compareWeapon). Widening this table is therefore
-- always safe; narrowing it can only produce an honest UNKNOWN.
Verdict.STAT_TIP_SPELLINGS = {
	["crit"]                         = "Crit",
	["crit rating"]                  = "Crit",
	["critical strike"]              = "Crit",
	["critical strike rating"]       = "Crit",
	["melee crit rating"]            = "Crit",
	["ranged crit rating"]           = "Crit",
	["spell crit rating"]            = "Crit",
	["spell critical strike rating"] = "Crit",
	["hit"]                          = "Hit",
	["hit rating"]                   = "Hit",
	["melee hit rating"]             = "Hit",
	["ranged hit rating"]            = "Hit",
	["spell hit rating"]             = "Hit",
}

-- THE conversion: a tooltip's percent -> the rating unit of record. ONE
-- definition, ONE multiply, and TWO call sites, both inside parseLine_ (the four
-- sentence clauses and the rating-tip clause card t_9d718a77 added). A
-- word with no entry passes through untouched, which is why this is not a
-- second branch a future reader has to keep in sync with a table.
--
-- Public on purpose: the battery drives the table directly, and the
-- non-vacuity leg can clear PERCENT_TO_RATING or the function and watch the
-- numbers go back to the percent the tooltip printed. rawget, so a cleared
-- table is a real absence rather than a stale copy.
function Verdict.ratingFromPercent(word, pct)
	local scale = rawget(Verdict, "PERCENT_TO_RATING")
	local factor = type(scale) == "table" and rawget(scale, word) or nil
	if type(factor) == "number" then return pct * factor end
	return pct
end

-- ── CARD t_43f8cd6f (item 2): THE TOOLTIP'S RESOLUTION ──────────────────────
-- The client prints these percentages to ONE decimal, so a tooltip percent is
-- the item's rating count rendered at 0.1% resolution — and the inverse above
-- (percent x factor) can therefore land up to HALF A STEP away from the count
-- the client reports for the SAME item. Measured on the owner's scale:
--
--   12 crit rating renders "0.9%" and lifts back to 12.6   (0.6 out)
--   10 crit rating renders "0.7%" and lifts back to  9.8   (0.2 out)
--   14 crit rating renders "1.0%" and lifts back to 14.0   (exact)
--
-- Only multiples of 14 round-trip exactly, which is why the mixed-unit case at
-- 14 (N12) was green while the defect was live: it was the one value where the
-- error was zero. Once HIT and CRIT retired from the unconfirmed lists that
-- error is PRICED, and 0.6 rating x the pack's 0.9 turned a weighted margin of
-- 0.4546 into 0.5033 — TRADE_OFF flipped to UPGRADE for two readings of the
-- SAME item. Two readings of one item must not disagree.
--
-- THE RULE (the reviewer's, card t_43f8cd6f): a HIT or CRIT difference SMALLER than
-- one tooltip step counts as LEVEL. The tolerance swallows the QUANTISATION,
-- never a real gap: a full step or more is still a difference, and the two
-- client-read counts are integers, so a real 12-vs-13 is 1.0 and still counts.
--
-- WHERE IT IS HONOURED — and where it is NOT (card t_645c7ae6 rewrote this
-- paragraph: it named ONE site and claimed Hit and Crit are in no order. BOTH
-- claims were false, and the second one was already false when it was written).
--
--   * Verdict.weightedScore — the weighted layer's own subtraction. It levels
--     the term before multiplying, so a sub-step difference contributes 0.
--   * Verdict.termSign — the proof's single direction rule, read by
--     Verdict.dominance AND by the two gate-9 loops that word its answer. Since
--     card t_da23ec75 the proof decides on the pack's PRICED words, so Hit and
--     Crit are proof terms whenever the pair's own pack prices them; the
--     tolerance has to apply there too, or the proof decides a pair on 0.6 of
--     rounding that the weighted layer forgives one call later.
-- BOTH sites read Verdict.levelWithinResolution. One epsilon, one helper — a
-- second copy is how the two would drift apart.
--
--   * Hit and Crit DO sit in an order, on the WEAPON path. The terms
--     Verdict.tankWeaponOrder builds are the tank pack's priced words, so a
--     Shaman tank weapon pair is compared on [Strength, Agility, Stamina, Hit,
--     Crit, AttackPower, WeaponDps] — measured on this tree, not inferred from
--     Verdict.ORDERS, which is what the old paragraph read. That path reaches
--     Verdict.dominance directly (compareWeapon), and it is the second reason
--     the tolerance lives in termSign rather than at one caller.
--
--   * Dodge and Parry carry no factor, so they introduce no rounding: a word
--     with no resolution is never "levelled" by this helper (it returns false),
--     which leaves their exact comparison — and the fail-closed guard behind
--     them — exactly as it was. Hit and Crit DO carry factors (10 and 14 rating
--     per 1%), so a hit or crit difference is levelled here, on both the melee
--     and the spell sentence, which is the whole point of the tolerance.
--
-- The rule is declared HERE, beside the conversion that creates the
-- uncertainty, and honoured at the two comparisons above through the one
-- helper.
Verdict.TOOLTIP_HALF_STEP_PERCENT = 0.05 -- one decimal place: half of 0.1%

-- word -> the +/- uncertainty, in rating points, of a tooltip-derived value of
-- that word; nil for a word with no factor (a percent that passed through
-- unchanged was never rounded, so there is nothing to forgive).
function Verdict.ratingResolution(word)
	local scale = rawget(Verdict, "PERCENT_TO_RATING")
	local factor = type(scale) == "table" and rawget(scale, word) or nil
	local half = rawget(Verdict, "TOOLTIP_HALF_STEP_PERCENT")
	if type(factor) ~= "number" or type(half) ~= "number" then return nil end
	return factor * half
end

-- Are two values of `word` LEVEL as far as the tooltip's resolution can tell?
-- Absent reads as 0 — the same convention Verdict.unconfirmedDifference and
-- weightedScore already use. A word with no resolution is never "levelled"
-- here: its caller's own exact comparison stands.
function Verdict.levelWithinResolution(word, c, e)
	local eps = Verdict.ratingResolution(word)
	if type(eps) ~= "number" then return false end
	local cn = type(c) == "number" and c or 0
	local en = type(e) == "number" and e or 0
	local d = cn - en
	if d < 0 then d = -d end
	return d < eps
end

-- A client stat key -> this module's stat word, or nil for a key we have not
-- verified. Pure: the table above is the whole vocabulary, no client call.
--
-- The longest verified key wins, so a shorter key can never shadow a longer one
-- that shares its prefix.
function Verdict.apiStatWord(key)
	if type(key) ~= "string" then return nil end
	local bestKey, bestWord = nil, nil
	for k, word in pairs(Verdict.ITEM_STAT_KEYS) do
		if key == k or key:sub(1, #k + 1) == k .. "_" then
			if bestKey == nil or #k > #bestKey then bestKey, bestWord = k, word end
		end
	end
	return bestWord
end

-- The client's raw stat table, mapped into this module's stat words. `raw` is
-- whatever `C_Item.GetItemStats` returned — READ AT THE IMPURE EDGE, in
-- ChestAdvisor.lua. This module never calls a client API, so the JS harness can
-- drive every branch below with an injected table.
--
-- Returns: words — stat word -> number, for the keys we have verified; number
--                  values only (a verified key with a non-number value names
--                  nothing — the client's silence, never a guess)
--          named — the set of words it named (so a caller can ask "does the API
--                  name a stat the text parse did not capture?")
--          unmapped — (card t_795eee9e, AC-C) the string keys we could NOT
--                  verify, sorted for a repeatable reason, or nil when the
--                  read carries none. House doctrine (module line 20): a stat
--                  word neither side can classify is UNKNOWN, never a
--                  fabricated 0 — this list is how evaluate() refuses to
--                  judge on the stats it does know while the client names a
--                  stat it does not (never a silent drop, never a zero).
-- A non-table (nil, a string, a secret sentinel) returns nil, nil, nil: the
-- caller's byte-identical-to-today path (AC-B).
function Verdict.apiStats(raw)
	if type(raw) ~= "table" then return nil, nil, nil end
	local out, named = {}, {}
	local unmapped = {}
	for key, value in pairs(raw) do
		local word = Verdict.apiStatWord(key)
		if word ~= nil then
			if type(value) == "number" then
				-- Card t_ea404bae (the reviewer's ruling, 2026-10-19): the client's
				-- number for these words is a RATING COUNT, and a rating is the
				-- unit of record — it is passed through UNCHANGED. The one
				-- conversion in this module runs the OTHER way, on the tooltip's
				-- percent (ratingFromPercent above), so there is deliberately no
				-- arithmetic here: a stat converted twice is as wrong as one
				-- never converted.
				out[word] = value
				named[word] = true
			end
		elseif type(key) == "string" then
			-- Card t_795eee9e, AC-C: a key the client returned that this
			-- module has not verified is an UNVERIFIED STAT. It is recorded,
			-- not dropped: the impure edge ships it with the words and
			-- evaluate() turns it into the UNKNOWN answer for the pair.
			unmapped[#unmapped + 1] = key
		end
	end
	table.sort(unmapped)
	if #unmapped == 0 then unmapped = nil end
	return out, named, unmapped
end

-- The three role words the CLIENT speaks (readSpecIdentity). Used to tell a
-- real role word from a malformed one: an unrecognised word is not a role the
-- class-level fallback below may answer for.
local CLIENT_ROLES = { TANK = true, HEALER = true, DAMAGER = true }

-- Classify a single tooltip line. Buckets:
--   stat       num + word   — a single-word stat line ("+12 Agility",
--                            "12 Armor", "Adds 12 Haste"); KNOWN[word]
--                            decides stat vs. proc below.
--   proc       "Equip:X"    — a proc line ("Equip: +5 Crit").
--   structural (nil, nil, "structural") — a known NON-stat line of a real
--                            item tooltip: "Durability 45 / 45",
--                            "Requires Level 10", "Sell Price: 2s 10c",
--                            "Chest <material>". Ignored — never a
--                            suppression (gate C1: the B2 gate must not
--                            swallow real tooltip chrome).
--   unknown    (nil, "Unknown", "unknown") — a non-blank line we could NOT
--                            place ("+15 Frost Resist", a spelling the
--                            resistance allowlist does not carry): not a
--                            fabricated zero, not silently dropped.
--   blank      (nil, nil)   — nothing here, nothing to judge.
--
-- Structural vocabulary: the shapes verified by this repo's in-game-proven
-- tooltip fixture (tests/addon_test.js:886 — item name, type line,
-- "Requires Level 14") and the scoping card's P1 probe. Anything NOT in
-- this list and NOT stat-shaped still suppresses: unconfirmed lines
-- default to unknown (gate C1, "suppress anything unconfirmed"). The
-- item NAME line (free text — no content pattern can enumerate item
-- names) is handled positionally by parseSide, where the scan path's
-- line list starts at the name on a real client.
-- Card t_4e1e1b1d (DD-2): the six schools the packs price a damage term for.
-- A FIXED list, not `(%a+)` acceptance: the sentence's school slot is read into
-- a word only when it is one of these, so "Increases damage done by Undead
-- spells…" (or any future spelling) stays unplaceable and suppresses instead of
-- being guessed at — the card's AC-A near-miss rule.
local SCHOOL_POWER_WORD = {
	holy   = "HolyPower",
	fire   = "FirePower",
	frost  = "FrostPower",
	shadow = "ShadowPower",
	nature = "NaturePower",
	arcane = "ArcanePower",
}

-- ---- The weapon TYPE LINE's grammar (card t_1677cd39) -----------------------
--
-- ONE grammar, spent by TWO readers, because the second one decides a verdict:
--
--   1. `parseLine_` below classifies a weapon's type line as STRUCTURAL CHROME
--      (it is the item's own chrome, not a stat) — the shipped behaviour;
--   2. `Verdict.weaponTypeLine` / `Verdict.weaponFamily` read the SUBTYPE out of
--      the same line, because a spec's weapon policy (added by this card) has to
--      know WHAT KIND of weapon a candidate is before the comparator prices it.
--
-- A second copy of this list is the failure the repo already paid for once (two
-- strip copies drifting, card t_02877bb4): a classifier that stopped recognising
-- a subtype would silently stop the family reader too, and the two would answer
-- different questions about the same line. So the vocabulary lives HERE, once,
-- and both readers spend it. The list is the client's own subtype vocabulary as
-- this repo has proven it (the seven schools aside, the words are the ones the
-- client prints on a weapon type line: "Main Hand  Dagger", "Two-Hand  Sword").
local WEAPON_TYPE_SLOTS = {
	{ plain = "ranged",    pat = "ranged" },
	{ plain = "main hand", pat = "main hand" },
	{ plain = "two-hand",  pat = "two%-hand" },
	{ plain = "one-hand",  pat = "one%-hand" },
	-- The off-hand weapon's own type line ("Off Hand  Dagger"). It is NOT a
	-- Tier C main-hand row (Verdict.WEAPON_TOKENS deliberately excludes the
	-- token), but its line is the same shape and the family reader must be able
	-- to place it: a rogue's off-hand weapon is judged by this card, and its
	-- subtype is the same fact about the same item.
	{ plain = "off hand",  pat = "off hand" },
}

local WEAPON_TYPE_SUBTYPES = {
	"wand", "bow", "gun", "crossbow", "dagger", "sword", "mace",
	"staff", "polearm", "axe", "thrown", "miscellaneous",
	"fist weapon",
	-- (card t_d5c915f2) "Fishing Pole" is the subtype the client prints on a
	-- two-hand fishing pole ("Two-Hand  Fishing Pole"). It was the one weapon
	-- subtype in the owner's vocabulary that this list did not carry, so the
	-- TYPE LINE fell to the cosmetic path and every pole hover disclosed a
	-- "partial read: \"Two-Hand Fishing Pole\" ignored" that was the item's own
	-- chrome. Same clause as the rest, same narrowness: the subtype word plus
	-- the slot word, nothing wider.
	"fishing pole",
}

-- The grammar's ONE matcher. Input is the line as `parseLine_` normalises it
-- (trimmed, lower-cased, NOT de-coloured — the classifier has always matched
-- the raw lower-cased line, and a second input here would let the two readers
-- disagree about the same line).
--   -> slot word ("main hand" | "one-hand" | "two-hand" | "ranged" | "off hand"), subtype word | nil
--   -> nil, nil when the line is not a weapon type line at all
-- A BARE slot word ("Main Hand", the owner's live mace line) returns the slot
-- and a nil subtype: the item is a weapon, its family is genuinely unreadable
-- on this tooltip. The caller must not invent a family for it.
local function weaponTypeLine(low)
	if type(low) ~= "string" then return nil, nil end
	if low == "thrown" or low:match("^thrown%s+thrown$") then
		return "ranged", "thrown"
	end
	for _, slot in ipairs(WEAPON_TYPE_SLOTS) do
		if low == slot.plain then return slot.plain, nil end
		for _, sub in ipairs(WEAPON_TYPE_SUBTYPES) do
			if low:match("^" .. slot.pat .. "%s+" .. sub .. "$") then
				return slot.plain, sub
			end
		end
	end
	return nil, nil
end
Verdict.weaponTypeLine = weaponTypeLine

-- Relic type line (A7(d) Phase 3): matches "Relic", "Relic  Libram/Idol/Totem",
-- or bare "Libram"/"Idol"/"Totem" on de-coloured, trimmed, lowercased text.
-- Returns (isRelic, subtype) where subtype is "libram" | "idol" | "totem" | nil.
local function relicTypeLine(plain)
	if type(plain) ~= "string" then return false, nil end
	if plain == "relic" then return true, nil end
	if plain == "libram" or plain:match("^relic%s+libram$") then return true, "libram" end
	if plain == "idol" or plain:match("^relic%s+idol$") then return true, "idol" end
	if plain == "totem" or plain:match("^relic%s+totem$") then return true, "totem" end
	return false, nil
end
-- The subtype vocabulary, exposed the same way weaponDamageSchools is: a test
-- enumerates the SHIPPED list rather than a copy of it (card t_1677cd39).
Verdict.weaponSubtypes = WEAPON_TYPE_SUBTYPES

-- WHAT KIND of weapon is this? Read off the item's own type line, through the
-- SAME grammar the classifier above spends (card t_1677cd39).
--   -> the subtype word ("dagger", "sword", "mace", "fist weapon", …), or
--   -> nil: no weapon type line on this tooltip, OR the line is the BARE slot
--      word ("Main Hand") the client also prints (the owner's live mace line,
--      pinned in this file). Both mean "this tooltip does not tell us the
--      family", and the caller must not guess one.
function Verdict.weaponFamily(lines)
	return select(2, Verdict.weaponType(lines))
end

-- The type line as (slot word, subtype), read off an item's own lines through
-- the SAME grammar (card t_1677cd39). nil, nil when the tooltip carries no
-- weapon type line; a bare slot word returns slot, nil (family unreadable).
function Verdict.weaponType(lines)
	if type(lines) ~= "table" then return nil, nil end
	for _, line in ipairs(lines) do
		if type(line) == "string" then
			local low = line:gsub("^%s+", ""):gsub("%s+$", ""):lower()
			local slot, subtype = weaponTypeLine(low)
			if slot ~= nil then return slot, subtype end
		end
	end
	return nil, nil
end

local function parseLine_(line)
	if type(line) ~= "string" then return nil, nil end
	local trimmed = line:gsub("^%s+", ""):gsub("%s+$", "")
	if trimmed == "" then return nil, nil end
	local low = trimmed:lower()
	-- `plain` is `low` with the colour escapes, the `|r` reset and any residual
	-- escape introducer removed, so structural pattern matching keys on
	-- CONTENT rather than shape. It is produced by `deColour_` — the module's
	-- ONE normaliser (card t_02877bb4), the SAME one `reconciliationSafe` and
	-- `lineCarriesNumber` call. Before that card each of the three carried its
	-- own copy of the strip; the copies drifted, and parseLine_'s copy left a
	-- stray `|` behind on "|cff1eff00|Set: …|r" — the defect the card fixes.
	--
	-- The capture's crafter line ships as "|cff00ff00<Made by …>|r"; the strip
	-- leaves "<made by …>" which matches a narrow clause below (patch 3).
	-- Without this, a broad shape rule ("^%|c") accepts a colored "Set: …" as
	-- structural when the card rule says Set: must suppress (AC-E8, the gate
	-- run-63).
	local plain = deColour_(low)
	-- ── NAMED-NOT-PRICED: CREATURE-CONDITIONAL DAMAGE SENTENCES (2026-12-26) ──
	-- The Forever pool prints three "Equip:" sentence families that carry a
	-- real number but are conditional on the TARGET's creature type. The
	-- pack has no target-type context — a pair verdict cannot know what the
	-- player is about to hit — so none of these can be honestly priced:
	--   "Equip: Increases damage done to Humanoids by magical spells and
	--    effects by up to 10."            (Courier's Clasp, owner report
	--                                       Dec 26, 2026 — "cannot classify")
	--   "Equip: Increases your damage against Undead by 1%."
	--                                       (Tenets of the Silver Hand)
	--   "Equip: +33 Attack Power against Beasts."  (Beastslayer's Trident)
	-- The pool names several types (Humanoids, Undead, Beasts, Elementals,
	-- Demons) and a two-type list reads "<Type> and <Type>" (Mark of the
	-- Champion, caster: "to Undead and Demons ... by up to 85"), so the
	-- type span is letters and spaces. The Classic "when fighting <type>"
	-- and the beta "Attack power against <type> increased by N" wordings do
	-- NOT occur on this client and are deliberately not matched.
	-- They are CLASSIFIED, NAMED, NOT PRICED — the doctrine seat the
	-- status-resist and stealth-detection sentences sit in — and set aside
	-- into the ignored channel (disclosed on the partial-read note, never a
	-- suppression). The AP-against clause is placed HERE, ahead of the
	-- "Equip: +N Word" proc clause below, which otherwise files the line as
	-- the bare "Equip:Attack" proc token and the pair still refused.
	-- Shape is the whole sentence; a near miss (a percent on the spell
	-- sentence, a trailing clause, an unobserved wording) still falls
	-- through to the unplaceable tail and fails closed, unchanged.
	local namedCond = plain:match(
		"^equip:%s*increases damage done to [%a][%a%s]* by magical spells and effects by up to %d+%.?$")
		or plain:match(
		"^equip:%s*increases your damage against [%a][%a%s]* by %d+%.?%d*%%%.?$")
		or plain:match(
		"^equip:%s*%+%s*%d+%s+attack power against [%a][%a%s]*%.?$")
	if namedCond then return nil, "Unknown", "named" end
	-- "+12 Agility" -> num + word. The prefix class is only signs and
	-- whitespace (never digits) so the captured number is the whole value.
	-- A chest's bare armor line ("12 Armor") lands here too and reads as
	-- the known stat Armor — inert in practice, since no order in ORDERS
	-- consumes Armor, and never a suppression trigger.
	local function skillNoun(w)
		if type(w) ~= "string" then return nil end
		local r = w:lower():gsub("%s+$", ""):gsub("%.$", "")
		if r == "swords" or r == "axes" or r == "maces" or r == "daggers"
			or r == "polearms" or r == "staves" or r == "bows" or r == "guns"
			or r == "crossbows" or r == "thrown" or r == "wands" or r == "unarmed"
			or r == "skill" then
			return "WeaponSkill"
		end
		return nil
	end
	local function parseGroupedInt(raw)
		if type(raw) ~= "string" then return nil end
		if raw:match("^%d+$") then return tonumber(raw) end
		if raw:match("^%d%d?%d?,%d%d%d$") or raw:match("^%d%d?%d?,%d%d%d,%d%d%d$") then
			return tonumber((raw:gsub(",", "")))
		end
		return nil
	end
	local rawNum, word = trimmed:match("^%s*[%+%-%s]*(%d[%d,]*)%s+(%a+)$")
	local num = parseGroupedInt(rawNum)
	if num and word then
		-- "+N Expertise" is a short rating line (same family as
		-- "+N Hit"), not a percent. ratingWordOf below also maps
		-- the multi-word form; this single-word matcher would
		-- otherwise keep the raw word "Expertise".
		local mapped = skillNoun(word)
		if not mapped and word:lower() == "expertise" then
			mapped = "ExpertiseRating"
		end
		return num, (mapped or word)
	end
	-- Multi-word rating and weapon-DPS lines the single-word "+N Word"
	-- matcher cannot see. A number already printed in RATING units is
	-- returned as-is — ratingFromPercent is only for the percent
	-- sentences below (14 crit rating = 1%, 10 hit rating = 1%).
	local function ratingWordOf(rest)
		if type(rest) ~= "string" then return nil end
		rest = rest:lower():gsub("%s+$", ""):gsub("%.$", "")
		if rest == "hit rating" or rest == "hit" then return "Hit" end
		if rest == "crit rating" or rest == "critical strike rating"
			or rest == "critical rating" or rest == "crit" then
			return "Crit"
		end
		if rest == "defense rating" or rest == "defence rating"
			or rest == "defense" or rest == "defence" then
			return "Defense"
		end
		if rest == "dodge rating" or rest == "dodge" then return "Dodge" end
		if rest == "parry rating" or rest == "parry" then return "Parry" end
		if rest == "attack power" then return "AttackPower" end
		if rest == "ranged attack power" then return "RangedAttackPower" end
		if rest == "haste rating" or rest == "haste" then return "Haste" end
		if rest == "expertise rating" then return "ExpertiseRating" end
		if rest == "expertise" then return "ExpertiseRating" end
		if rest == "block rating" or rest == "block chance rating"
			or rest == "block chance" then
			return "BlockChance"
		end
		if rest == "bonus armor" then return "BonusArmor" end
		if rest == "spell power" or rest == "spellpower" then return "SpellPower" end
		if rest == "spell damage" or rest == "spell dmg" then return "SpellDamage" end
		-- DD-2's words, not this pack's older spellings: a "+34 Healing" line
		-- and DD-2's "…healing done by up to 34" sentence must land on ONE key,
		-- or the tier that prices it sees only half the item.
		if rest == "healing power" or rest == "healing" then return "Healing" end
		if rest == "spell penetration" then return "SpellPenetration" end
		if rest == "holy spell damage" or rest == "holy damage" then return "HolyPower" end
		if rest == "fire spell damage" or rest == "fire damage" then return "FirePower" end
		if rest == "frost spell damage" or rest == "frost damage" then return "FrostPower" end
		if rest == "shadow spell damage" or rest == "shadow damage" then return "ShadowPower" end
		if rest == "nature spell damage" or rest == "nature damage" then return "NaturePower" end
		if rest == "arcane spell damage" or rest == "arcane damage" then return "ArcanePower" end
		if rest == "weapon skill" or rest == "weapon skill rating" then
			return "WeaponSkill"
		end
		if rest:match("%f[%a]skill%f[%A]") or rest == "swords" or rest == "axes"
			or rest == "maces" or rest == "daggers" or rest == "polearms"
			or rest == "staves" or rest == "fist weapons" or rest == "bows"
			or rest == "guns" or rest == "crossbows" or rest == "thrown"
			or rest == "wands" or rest == "unarmed"
			or rest:match("^two[%-%s]handed%s+%a+") then
			return "WeaponSkill"
		end
		-- The resistance lines (audit S2-03): "+15 Fire Resistance"
		-- and "+5 All Resistances". The school table is the whole
		-- guard, the profession clause's discipline: a resistance
		-- spelling it does not carry falls through to the
		-- unplaceable tail and still refuses, fail-closed. The words
		-- are KNOWN and unpriced (see the KNOWN note), so the line
		-- accumulates and the item judges on its real lines, with
		-- the scoped gate disclosing the unverified client key as
		-- the owner's Dec 5 ruling requires. "All resistances" is
		-- one line naming six words: it returns the first plus the
		-- other five as extras, and the callers hand them back in
		-- `also` at the same value — the combined healing+damage
		-- sentence's mechanism (card t_8575389a).
		local RESISTANCE_WORDS = {
			["holy resistance"] = "HolyResistance",
			["fire resistance"] = "FireResistance",
			["nature resistance"] = "NatureResistance",
			["frost resistance"] = "FrostResistance",
			["shadow resistance"] = "ShadowResistance",
			["arcane resistance"] = "ArcaneResistance",
		}
		local resw = RESISTANCE_WORDS[rest]
		if resw then return resw end
		if rest == "all resistances" then
			return "HolyResistance", {
				"FireResistance", "NatureResistance", "FrostResistance",
				"ShadowResistance", "ArcaneResistance",
			}
		end
		return nil
	end
	local rraw, rrest = trimmed:match("^%s*[%+%-%s]*(%d[%d,]*%.?%d*)%s+(.+)$")
	if rraw and rrest then
		local rval = rraw:find(",", 1, true) and parseGroupedInt(rraw) or tonumber(rraw)
		if rval then
			local rw, ralso = ratingWordOf(rrest)
			if rw then
				if ralso then
					local also = {}
					for _, w in ipairs(ralso) do also[w] = rval end
					return rval, rw, nil, also
				end
				return rval, rw
			end
		end
	end
	-- ── card t_9d718a77: THE RATING-TIP SPELLINGS OF THE TWO SCALE WORDS ────
	-- The generic clause above reads "+12 Crit" / "+10 Hit" and nothing else,
	-- so every OTHER spelling the client prints for the same two words —
	-- "+12 Crit Rating", "+1% Crit", "+10 Hit Rating" — parsed as nothing. On
	-- the armour path that refused the item (the line was digit-bearing and
	-- unplaceable); on the weapon path's equal-DPS branch it did NOT, and the
	-- pair was called "the same" over a number that had never been read (the
	-- measurement is quoted under Verdict.STAT_TIP_SPELLINGS above).
	--
	-- Two shapes, one table. A line that carries a PERCENT is the tooltip's own
	-- unit and lifts through Verdict.ratingFromPercent; a line that carries a
	-- bare count is already the rating the client's read returns. Which words
	-- each shape may name is the table's business, never this clause's — so
	-- the vocabulary is data a card can enumerate, and a spelling the table does
	-- not carry falls through to the unplaceable tail below (fail-closed, and
	-- since this card no longer silent on the weapon path). rawget so a cleared
	-- table is a real absence, the same reason PERCENT_TO_RATING uses it.
	--
	-- READ AGAINST `plain`, NOT `stat_sentence`, AND DELIBERATELY: the "Equip:"
	-- prefix belongs to the PROC channel — "Equip: +3 Crit" is an on-equip effect
	-- the client prints, not a stat line, and the clause below the proc reader is
	-- where this one belongs (t_02877bb4 AC-C and t_ed71a583 AC-C both pin that
	-- reading, and the first cut of this clause broke them by lifting it). A stat
	-- line prints as "+12 Crit Rating", unprefixed.
	local tipSpellings = rawget(Verdict, "STAT_TIP_SPELLINGS")
	if type(tipSpellings) == "table" then
		local tipPct, tipPctTail = plain:match("^%+?%s*(%d+%.?%d*)%%%s+(.+)$")
		if tipPct then
			local tipWord = rawget(tipSpellings, tipPctTail)
			if tipWord ~= nil then
				return Verdict.ratingFromPercent(tipWord, tonumber(tipPct)), tipWord
			end
		end
		local tipNum, tipNumTail = plain:match("^%+?%s*(%d+)%s+(.+)$")
		if tipNum then
			local tipWord = rawget(tipSpellings, tipNumTail)
			if tipWord ~= nil then return tonumber(tipNum), tipWord end
		end
	end
	-- proc line:  "Equip: +X Foo"
	-- Multi-word "Equip: +N Hit Rating" first (a trailing word would
	-- otherwise be captured as the proc form "Equip:Hit").
	local epnum, eprest = trimmed:match("^%s*Equip:%s*%+%s*(%d+%.?%d*)%s+(.+)$")
	if epnum and eprest then
		local ew, ealso = ratingWordOf(eprest)
		if ew then
			if ealso then
				local also = {}
				for _, w in ipairs(ealso) do also[w] = tonumber(epnum) end
				return tonumber(epnum), ew, nil, also
			end
			return tonumber(epnum), ew
		end
	end
	-- trailing period is still a Strength/etc. proc, not a suppression).
	local pnum, pword = trimmed:match("^%s*Equip:%s*%+%s*(%d+)%s+(%a+)")
	if pnum and pword then
		return nil, "Equip:" .. pword
	end
	-- "Adds X" style lines, if the client ever uses them here.
	local an, aw = trimmed:match("^%s*Adds%s*(%d+)%s+(%a+)")
	if an and aw then return tonumber(an), aw end
	-- Weapon DPS: "(12.5 damage per second)" or "12.5 Damage Per Second".
	local dps = plain:match("%((%d+%.?%d*)%s+damage per second%)")
		or plain:match("^(%d+%.?%d*)%s+damage per second%.?$")
	if dps then return tonumber(dps), "WeaponDps" end
	local spd = plain:match("^speed%s*:?%s*(%d+%.?%d*)$")
		or plain:match("^(%d+%.?%d*)%s+speed$")
	if spd then
		local v = tonumber(spd)
		-- Parse disambiguator, not a scoring weight: Classic weapon
		-- tooltips print speeds in about 1.00–4.00. Values outside
		-- 0.5–10 are not weapon speeds (a level, a sell price, etc.).
		if v and v >= 0.5 and v <= 10 then return v, "WeaponSpeed" end
	end
	local skillPlain = plain:gsub("^equip:%s*", ""):gsub("%s*%.$", "")
	local skn = skillPlain:match("^increases your skill with [%a%-%s]+ by (%d+)$")
	if skn then return tonumber(skn), "WeaponSkill" end
	-- ── card t_3cdbb70a (DD-1): the HIT and CRIT sentences ────────────────
	-- The client prints these four phrasings, and until this card NOT ONE of
	-- them was placeable: they carry a number, so they suppressed the item
	-- ("cannot classify: Improves your chance to hit with spells by 1%.") and
	-- every caster that read one got no verdict at all until the client's own
	-- stat read happened to name the key — which is exactly the state DD-2
	-- describes for the healing/school lines it owns.
	--
	-- ALL FOUR sentences are ONE stat each, as of card t_9d3273cb: the two
	-- spell spellings and the two bare (melee/ranged) spellings read the SAME
	-- two words, so each of the four states the PERCENT and each is lifted UP
	-- to the rating unit of record by Verdict.ratingFromPercent — THE one
	-- conversion site in this module (card t_ea404bae, the reviewer's ruling of
	-- 2026-10-19). "Improves your chance to hit by 0.4%." is 4 hit rating, the
	-- number the client's own C_Item read returns for the same item, so the two
	-- paths agree and the comparator never has to know which one a value came
	-- from.
	--
	-- THE TWO SPELL SENTENCES USED NOT TO BE CONVERTED (card t_43f8cd6f, item 3
	-- pinned them to MAIN'S OWN SHAPE — `(%d+)`, no decimal, the number returned
	-- as read). That is HISTORY as of card t_9d3273cb: the same two words now
	-- stand behind all four sentences, so the same one conversion lifts all four
	-- (see the block above). The reverted widening that card 43f8cd6f refused
	-- was the split's own unit leaking into the spell half; with the split gone
	-- there is no second unit to leak.
	-- CARD t_9d3273cb NOW WIDENS THEM, deliberately and in the open: the four
	-- sentences read ONE hit word and ONE crit word, so they must share ONE
	-- shape. Leaving the spell halves at `%d+` would let "+0.4% hit" through
	-- while refusing "+0.4% hit with spells" — the same stat, the same number,
	-- refused for the spelling of the sentence it arrived in. Both halves read
	-- `%d+%.?%d*` and both lift through the one conversion above.
	--
	-- SHAPES ARE EXACT AND NARROW (the card's OUT OF SCOPE: "any text-line
	-- shape beyond the hit and crit wordings above"). An unrecognised spelling
	-- — "improves your chance to critically hit with spells", a school-scoped
	-- variant, "chance to hit with your spells" — falls through to the unknown
	-- bucket and still suppresses, which is the fail-closed direction. The
	-- optional "equip:" prefix and the trailing period are the only latitude:
	-- both spellings appear on real tooltips and neither changes the meaning.
	-- CARD t_ea404bae, THE DECIMAL PERCENT. the mixed-unit criterion the reviewer set
	-- on the gate for this head is still load-bearing: the client renders
	-- these sentences with a
	-- DECIMAL percent where the reading is not a whole number — the owner's own
	-- Mantle is "+0.4% hit" — while the client's stat read
	-- for the same item is a RATING. A parser that only accepted `%d+` could not
	-- read the tooltip half at all, so the same true value came out as a
	-- difference — or worse, as unplaceable text that suppressed the pair. The
	-- number is read as `%d+%.?%d*`: a whole number still reads exactly as
	-- before ("by 1%" is 1), and the client's decimal spelling reads as the
	-- number it prints ("by 1.0%" is 1, "by 0.4%" is 0.4) BEFORE the factor
	-- lifts it to 14 or 4. The SHAPE is unchanged — same anchor, same
	-- wordings, same optional "equip:" prefix and trailing period — so every
	-- spelling this clause used to refuse is still refused.
	--
	-- THE DECIMAL IS A QUANTISED READING, and the quantisation is handled ONCE
	-- (card t_43f8cd6f, item 2 — see TOOLTIP_HALF_STEP_PERCENT beside the
	-- conversion above): a one-decimal percent cannot recover the client's
	-- exact rating count, so the comparison treats a difference smaller than
	-- one tooltip step as LEVEL instead of pricing the tooltip's rounding.
	-- (card t_9d718a77: the rating-tip clause above reads `plain`, not this view,
	-- because the "Equip:" prefix belongs to the proc channel — so nothing
	-- outside these four sentences needs the sentence normalisation.)
	local stat_sentence = plain:gsub("^equip:%s*", ""):gsub("%s*%.$", "")
	-- ALL FOUR clauses read `%d+%.?%d*` and all four lift through
	-- Verdict.ratingFromPercent — the ONE conversion site. Card t_9d3273cb: the
	-- two SPELL sentences read the SAME two words as the two melee sentences.
	-- They were never a different stat (the client's recap, quoted under
	-- WEIGHT_KEYS), so they were never a different word; holding them on a
	-- separate key is what let a caster's spell-crit item price against a key
	-- that carried a number while the crit key carried 0.
	--
	-- THE SHAPE IS ONE SHAPE, decimal included (card t_43f8cd6f had deliberately
	-- kept these two clauses at origin/main's `%d+` because their retirement was
	-- out of its scope). Unifying the WORDS without unifying the SHAPE would
	-- leave "+0.4% hit" readable and "+0.4% hit with spells" unplaceable — the
	-- same stat, refused on one spelling. Pinned by W6 of
	-- ChestAdvisor/tests/t_9d3273cb.js.
	local hitp = stat_sentence:match("^improves your chance to hit with spells by (%d+%.?%d*)%%$")
	if hitp then return Verdict.ratingFromPercent("Hit", tonumber(hitp)), "Hit" end
	local critp = stat_sentence:match("^improves your chance to get a critical strike with spells by (%d+%.?%d*)%%$")
	if critp then return Verdict.ratingFromPercent("Crit", tonumber(critp)), "Crit" end
	local meleehitp = stat_sentence:match("^improves your chance to hit by (%d+%.?%d*)%%$")
	if meleehitp then return Verdict.ratingFromPercent("Hit", tonumber(meleehitp)), "Hit" end
	local meleecritp = stat_sentence:match("^improves your chance to get a critical strike by (%d+%.?%d*)%%$")
	if meleecritp then return Verdict.ratingFromPercent("Crit", tonumber(meleecritp)), "Crit" end
	-- Rating-unit sentences (already a rating, not a percent — do not lift).
	local defn = stat_sentence:match("^increases your defense rating by (%d+%.?%d*)$")
		or stat_sentence:match("^increases defense rating by (%d+%.?%d*)$")
	if defn then return tonumber(defn), "Defense" end
	-- The two DEFENSE spellings the rating clause above does not read
	-- (owner's live report, Dec 6, 2026: a Gothic Plate Helmet of the
	-- Defender whose "Equip: Increased Defense +5." carried a number,
	-- matched nothing, and suppressed the pair on every spec —
	-- "cannot classify: Equip: Increased Defense +5."). The client
	-- prints defense skill in this older sentence shape as well as the
	-- rating shape: "Increased Defense +N" and "Increases defense by N"
	-- (the "your" form spelled out too, as the clauses around this one
	-- spell theirs). Both state the raw count, the same unit the
	-- defense-rating sentence above returns and the same unit
	-- currentCapValue compares against the player's defense skill —
	-- no conversion. The bare "+N Defense" line needs no clause here:
	-- the "+N Word" matcher at the head of this function already reads
	-- it as Defense, and "Equip: +N Defense" rides the proc clause.
	local defp = stat_sentence:match("^increased defense %+(%d+%.?%d*)$")
	if defp then return tonumber(defp), "Defense" end
	local defb = stat_sentence:match("^increases defense by (%d+%.?%d*)$")
		or stat_sentence:match("^increases your defense by (%d+%.?%d*)$")
	if defb then return tonumber(defb), "Defense" end
	-- The PROFESSION sentences (owner's live report, Dec 11, 2026: the
	-- Apothecary Gloves' "Equip: Increased Herbalism +2." suppressed the
	-- whole item — "cannot classify" — though the same gloves carry a
	-- spell line the engine prices). A profession skill is not a combat
	-- stat and no profile prices one, so the sentence classifies as an
	-- unpriced profession word and the item judges on its real lines —
	-- the Defense-on-Holy behaviour: a list that does not price the word
	-- reads the item exactly as if the line were absent. The ALLOWLIST
	-- is the whole guard: the two shapes below are the Defense pair's
	-- shapes, and a sentence naming anything not in the table falls
	-- through to the unplaceable tail and still refuses, fail-closed —
	-- an "Increased <combat word> +N" spelling this function has not
	-- been taught keeps refusing until it is. Pinned by
	-- tests/touchstone_unplaceable_lines_spec.lua §5.
	local PROFESSION_WORDS = {
		herbalism = "Herbalism", mining = "Mining", skinning = "Skinning",
		fishing = "Fishing", cooking = "Cooking", ["first aid"] = "FirstAid",
		enchanting = "Enchanting", alchemy = "Alchemy",
		blacksmithing = "Blacksmithing", leatherworking = "Leatherworking",
		tailoring = "Tailoring", engineering = "Engineering",
	}
	local profw, profn = stat_sentence:match("^increased ([%a ]+) %+(%d+%.?%d*)$")
	if profw and PROFESSION_WORDS[profw] then
		return tonumber(profn), PROFESSION_WORDS[profw]
	end
	local profbw, profbn = stat_sentence:match("^increases ([%a ]+) by (%d+%.?%d*)$")
	if profbw and PROFESSION_WORDS[profbw] then
		return tonumber(profbn), PROFESSION_WORDS[profbw]
	end
	-- ── v0.3.71-beta (Dec 6, 2026, the owner's ruling): THE TWO PLAIN
	-- SENTENCES THE .70 SCAN LEFT UNPLACEABLE ───────────────────────────
	-- The v0.3.70 cannot-classify scan closed with exactly three real
	-- lines unplaceable, all one family — a plain sentence the text
	-- reader could not place, which the client's own stat read USUALLY
	-- reconciles: "Equip: Increases attack power by 12." (the Jailer's
	-- Chain fixture spelling; "by 20" is quoted in this file's own gate
	-- comment below) and "Equip: Increases healing done by up to 34."
	-- (the short healing sentence, carrying neither of its DD-2
	-- siblings' tails — not "by spells and effects", not "for all
	-- magical spells and effects"). USUALLY is the defect: an item whose
	-- client read comes back empty (a suffix item) gets no reconciliation
	-- and the line suppresses the pair on every spec.
	--
	-- Both clauses anchor to the WHOLE sentence, in the shape of every
	-- clause around them, and the anchor is the guards' whole mechanism:
	--   * "Increases RANGED attack power by N." never matches the melee
	--     clause — "ranged" is part of the sentence — so it keeps
	--     today's read exactly: unplaceable to the text parse, and
	--     explained as RangedAttackPower when the client's read names it.
	--   * "Increases attack power by N when fighting <type>." and
	--     "+N Attack Power when fighting <type>" both carry words after
	--     the number, so neither reaches the number's end anchor; both
	--     keep today's read (the sentence suppresses without a client
	--     read and is explained by it with one; the "+N" form stays the
	--     "Equip:Attack" proc disclosure).
	--   * The feral sentence ("…by N in Cat, Bear, Dire Bear, and
	--     Moonkin forms") trails words the same way and is untouched.
	--
	-- NO DOUBLE COUNT, by construction: a priced word reaches a side's
	-- stats from the client's read ONLY through parseSide's `explain`,
	-- which runs solely for a line this function FAILED to place, in
	-- parseSide's SECOND pass — against the finished text stats, so its
	-- refusal of a word the text parse already captured covers a placed
	-- line wherever it sat in the tooltip (when `explain` ran inline,
	-- an unplaced line ahead of the placed line claimed the read and
	-- the placed line added on top: audit S2-01) — plus the
	-- UNCONFIRMED_UNITS fold, whose table is empty. A line these clauses
	-- place is never explained, so an item carrying both the sentence
	-- and a full client read counts the stat ONCE — the text's number,
	-- the item's own print. Measured before this cut: the AP sentence
	-- with the client's read present folded the read's 12; after it, the
	-- text reads 12 and the read is not folded. The same 12, once.
	--
	-- The healing clause returns Healing ONLY: the sentence states no
	-- damage, so no damage word is minted from it (the t_8575389a
	-- caution — a derivation here would invent a number the tooltip
	-- never printed). Pricing is untouched: AttackPower and Healing
	-- price through the tiers they already sit in, and a list that does
	-- not price one reads the item exactly as if the line were absent
	-- (the Defense-on-Holy behaviour). Pinned by
	-- tests/touchstone_unplaceable_lines_spec.lua.
	local apn = stat_sentence:match("^increases attack power by (%d+)$")
	if apn then return tonumber(apn), "AttackPower" end
	local hshort = stat_sentence:match("^increases healing done by up to (%d+)$")
	if hshort then return tonumber(hshort), "Healing" end
	local hitr = stat_sentence:match("^increases your hit rating by (%d+%.?%d*)$")
		or stat_sentence:match("^improves your hit rating by (%d+%.?%d*)$")
	if hitr then return tonumber(hitr), "Hit" end
	-- Lua 5.1 has no alternation groups of unequal length; spell both forms out.
	local critr = stat_sentence:match("^increases your critical strike rating by (%d+%.?%d*)$")
		or stat_sentence:match("^increases your crit rating by (%d+%.?%d*)$")
	if critr then return tonumber(critr), "Crit" end
	local haster = stat_sentence:match("^increases your haste rating by (%d+%.?%d*)$")
		or stat_sentence:match("^improves your haste rating by (%d+%.?%d*)$")
	if haster then return tonumber(haster), "Haste" end
	local expr = stat_sentence:match("^increases your expertise rating by (%d+%.?%d*)$")
		or stat_sentence:match("^improves your expertise rating by (%d+%.?%d*)$")
	if expr then return tonumber(expr), "ExpertiseRating" end
	-- Forever Expertise tooltip text, observed on real items (e.g.
	-- Warden's Signet of Vigilance): "Equip: Reduces the chance for
	-- your attacks to be dodged or parried by 1.0%." The same idea
	-- appears as "Reduces chance to be Dodged or Parried by 1.0%" and
	-- on tank set bonuses as "Reduces the chance for your melee
	-- attacks to be Dodged or Parried by 1.2%." Store the percent
	-- directly (no invented rating factor) so it can be compared to
	-- Wowhead's 6.5% / 14% caps. The short "+N Expertise" line is a
	-- rating (like "+N Hit") and is handled above as ExpertiseRating.
	local expp = stat_sentence:match("^reduces the chance for your attacks to be dodged or parried by (%d+%.?%d*)%%$")
		or stat_sentence:match("^reduces the chance for your melee attacks to be dodged or parried by (%d+%.?%d*)%%$")
		or stat_sentence:match("^reduces chance to be dodged or parried by (%d+%.?%d*)%%$")
		or stat_sentence:match("^increases your expertise by (%d+%.?%d*)%%$")
		or stat_sentence:match("^improves your expertise by (%d+%.?%d*)%%$")
		or stat_sentence:match("^increases expertise by (%d+%.?%d*)%%$")
	if expp then return tonumber(expp), "Expertise" end
	local dodger = stat_sentence:match("^increases your dodge rating by (%d+%.?%d*)$")
	if dodger then return tonumber(dodger), "Dodge" end
	local parryr = stat_sentence:match("^increases your parry rating by (%d+%.?%d*)$")
	if parryr then return tonumber(parryr), "Parry" end
	local blockr = stat_sentence:match("^increases your shield block rating by (%d+%.?%d*)$")
		or stat_sentence:match("^increases your block rating by (%d+%.?%d*)$")
	if blockr then return tonumber(blockr), "BlockChance" end
	-- Percent sentences for the remaining combat ratings, lifted through
	-- ratingFromPercent (dodge 12, parry 15, block chance 5, haste 10).
	-- Expertise percent is handled above and is NOT lifted.
	local dodgep = stat_sentence:match("^increases your chance to dodge by (%d+%.?%d*)%%$")
		or stat_sentence:match("^improves your chance to dodge by (%d+%.?%d*)%%$")
	if dodgep then return Verdict.ratingFromPercent("Dodge", tonumber(dodgep)), "Dodge" end
	local parryp = stat_sentence:match("^increases your chance to parry by (%d+%.?%d*)%%$")
		or stat_sentence:match("^improves your chance to parry an attack by (%d+%.?%d*)%%$")
		or stat_sentence:match("^increases your chance to parry an attack by (%d+%.?%d*)%%$")
	if parryp then return Verdict.ratingFromPercent("Parry", tonumber(parryp)), "Parry" end
	local blockp = stat_sentence:match("^increases your chance to block attacks with a shield by (%d+%.?%d*)%%$")
		or stat_sentence:match("^increases your chance to block by (%d+%.?%d*)%%$")
	if blockp then return Verdict.ratingFromPercent("BlockChance", tonumber(blockp)), "BlockChance" end
	local hastep = stat_sentence:match("^increases your haste by (%d+%.?%d*)%%$")
		or stat_sentence:match("^improves your haste by (%d+%.?%d*)%%$")
	if hastep then return Verdict.ratingFromPercent("Haste", tonumber(hastep)), "Haste" end
	-- Structural tooltip chrome (gate C1). Case-insensitive, anchored.
	-- Matched against `plain` (color/|r stripped) so a colored stat line
	-- (e.g. "|cff9d9d9d+12 agility|r") still classifies as a stat below,
	-- never as chrome.
	if plain:match("^durability%s+%d") then return nil, nil, "structural" end
	if plain:match("^requires level%s+%d") then return nil, nil, "structural" end
	if plain:match("^reqs%.%s*level%s+%d") then return nil, nil, "structural" end
	if plain:match("^sell%s*price%s*:") then return nil, nil, "structural" end
	if plain:match("^sells for%s*$") then return nil, nil, "structural" end
	-- The type line: "<slot word> <material>" for every in-scope armour
	-- slot. Phase D (chest-only) enumerated only "Chest <material>"; Phase E
	-- (E1, t_7b8f504a) generalises to all nine armour slots so that widening
	-- the scan (E3) does not suppress every item's own type line.
	--
	-- Slot words: the client's tooltip type line spells these as they appear
	-- in-scoring:
	--   Head Shoulders Chest Back Wrists Hands Waist Legs Feet
	-- The AC-E6 spec (scoping §6, t_970229ce doc) uses the plural forms for
	-- Shoulder(s) and Wrist(s). The repo's own in-game-proven vocabulary
	-- (WoWAI.lua:1034-1036, :1083-084) spells them singular. AC-E8 point 1
	-- of the maintainer's amendment (comment 58, t_7b8f504a): "the AC-E6 plural
	-- spellings are NOT evidence." We accept both forms — the vocabulary is
	-- a spelling-acceptance list and an unrecognised form degrades to
	-- unknown (suppress), never to a wrong classification.
	--
	-- Materials: Cloth Leather Mail Plate (the four armour material words the
	-- client uses on type lines; verified by captures, scoping §4.2).
	--
	-- Lua 5.1 note: no alternation group with unequal-length alternatives
	-- (fengari enforces this), so each material is its own `or` clause.
	local SLOT_WORDS = { "head", "shoulders", "shoulder", "chest", "back",
	                     "wrists", "wrist", "hands", "waist", "legs", "feet" }
	local MATERIALS  = { "cloth", "leather", "mail", "plate" }
	local is_type_line = false
	for _, slot in ipairs(SLOT_WORDS) do
		if low:match("^" .. slot .. "%s+") then
			for _, mat in ipairs(MATERIALS) do
				if low:match("^" .. slot .. "%s+" .. mat .. "$") then
					is_type_line = true
					break
				end
			end
			break
		end
	end
	if is_type_line then return nil, nil, "structural" end
	-- Back is the ONE in-scope armour slot whose client type line carries no
	-- material word: the client emits a bare "Back". The composite matcher
	-- above requires `%s+<material>`, so a bare "Back" never matched, fell
	-- through to the unplaceable tail below, and suppressed the whole item —
	-- every cloak, every class, unconditionally (live bug 2, t_daa20c6f).
	-- Proven from the client's own SavedVariables: a Feral Cloak candidate
	-- and a Feral Cloak worn item both carrying the type line "Back" read
	-- UNKNOWN / "cannot classify: Back" on install #9's deployed bytes.
	--
	-- Exact equality, deliberately: this accepts the bare slot word and
	-- nothing else, so "Backpack" and "Back  of the Bear" still suppress via
	-- the unplaceable tail. Note the composite matcher's `%s+` already
	-- prevented "Backpack" from matching earlier, and that is preserved.
	-- The evidence covers Back only — no other slot is known to emit a bare
	-- type line, so this is not generalised to a bare slot word for all
	-- nine (that would be a behaviour change beyond the measurement).
	if low == "back" then return nil, nil, "structural" end
	-- Rings, necks and trinkets print a BARE slot word (no material column).
	-- A Horn Ring's type line is exactly "Finger"; that used to fall through
	-- to the unplaceable tail and the whole ring read "cannot classify: Finger".
	-- Same exact-equality rule as "Back": "Fingerprint" still suppresses.
	-- Shirt and tabard are the same shape on this client and are chrome.
	if low == "finger" or low == "neck" or low == "trinket"
		or low == "shirt" or low == "tabard" then
		return nil, nil, "structural"
	end
	-- Tier B (t_73e20edb), §8.1 — the off-hand type line. A shield's type
	-- line reads left column "Off Hand" with the subtype in the right column,
	-- so the reader joins it to "Off Hand  Shield"; a held-in-off-hand item
	-- reads "Held In Off-hand"; an off-hand weapon reads "Off Hand  <subtype>".
	-- None matched the composite `<slot>%s+<material>` matcher above (there is
	-- no "off hand" slot word and no "shield" material word), so every one of
	-- them fell to the unplaceable tail and suppressed the whole item — the
	-- same shape as the cloak/`Back` defect (Live-bug-2, t_daa20c6f).
	--
	-- Accepted EXACTLY: the bare token, or the token plus ONE subtype word.
	-- Deliberately narrow, for the same reason the `Back` rule is exact:
	-- "Off Handed" and free text beginning "Off Hand ..." must still suppress
	-- via the unplaceable tail rather than ride in on a loose prefix. The
	-- subtype word is unconstrained because the client's subtype vocabulary
	-- ("Shield", "Dagger", "Held In Off-hand", …) is not enumerated in this
	-- repo's proven corpus; an unenumerated subtype must classify the LINE as
	-- chrome, not decide anything — the §2 token/class buckets do the deciding,
	-- and they are taken from the candidate's equip location, never from this
	-- line.
	--
	-- NOTE (honest scope): the exact live spelling of the holdable line is
	-- NOT captured in this repo (review §11.4 says the same of `Block`). The
	-- accepted set below covers the two forms the two local sources name —
	-- the card's "Off Hand" and the review's "held-in-off-hand" prose — and anything
	-- else falls through to suppression, i.e. it fails closed.
	if low == "off hand" or low:match("^off hand%s+[%a%-']+$") then
		return nil, nil, "structural"
	end
	if low:match("^held in off%-hand$") or low == "held in off hand"
		or low:match("^held in off%-hand%s+[%a%-']+$")
		or low:match("^held in off hand%s+[%a%-']+$") then
		return nil, nil, "structural"
	end
	-- ---- Card t_b91136cb: the WEAPON type line is structural chrome --------
	--
	-- A weapon's type line is the left-column slot word with the right-column
	-- subtype — "Ranged  Wand", "Main Hand  Dagger", "Two-Hand  Sword" — and
	-- on this client a weapon may print the BARE slot word alone: "Main Hand"
	-- is the owner's live mace line and "Ranged" the wand fixture (both
	-- quoted line-for-line from the client's own output in the t_16448f75
	-- fixtures; "Two-Hand" bare is the same shape in the t_a25a6ad6 live
	-- capture). None of these slot words is among the armour slot words
	-- above, and "Off Hand …"/"Held In Off-hand …" (the ONLY off-hand type
	-- lines this module accepts) do not cover a main-hand or two-hand
	-- weapon, so before this card a weapon type line fell through to the
	-- unplaceable tail, read cosmetic (no digit), and EVERY weapon hover
	-- disclosed a "cosmetic line" that was the item's own chrome.
	--
	-- NARROW on purpose, per the card's rule: the bare slot word, or the
	-- slot word plus ONE of the subtype words this client prints. A
	-- stat-shaped or number-bearing line that begins the same words matches
	-- none of these clauses and keeps failing closed — a subtype outside the
	-- list degrades to the cosmetic path (disclosed, never chrome), never to
	-- a wider acceptance. The slot word is matched LITERALLY (the
	-- hyphen is a plain character) for the bare form, and as a pattern
	-- whose `%-` is an escaped hyphen for the composite form, so
	-- "Two-Hand  Sword" and "TwoHand  Sword" do not mix.
	-- ONE grammar, spent twice (card t_1677cd39): this classifier and the
	-- weapon-family reader below. The reader is what a spec's weapon policy
	-- asks, so the two must never be two lists — see WEAPON_TYPE_SLOTS.
	local typeSlot = weaponTypeLine(low)
	local is_weapon_type = typeSlot ~= nil
	if is_weapon_type then return nil, nil, "structural" end
	local is_relic_type = relicTypeLine(plain:gsub("^%s+", ""):gsub("%s+$", ""))
	if is_relic_type then return nil, nil, "structural" end
	-- Structural chrome (gate C1, E1, t_7b8f504a). Each of these ships on
	-- real items in this era (captured in the repo; see the card's WHY
	-- section and probe output at t_970229ce). Classifying as structural
	-- rather than unknown is the right choice: they carry no stat delta
	-- the comparator can use, and treating them as unknown (suppression)
	-- was the live defect the player reported.
	--
	-- Line-by-line decision:
	--   "Soulbound"            — binding, no stat content  -> structural
	--   "Binds when equipped"  — binding, no stat content  -> structural
	--   "Binds when picked up" — binding, no stat content  -> structural
	--   "Binds when used"      — binding, no stat content  -> structural
	--   "Unique"               — uniqueness, no stat content -> structural
	--   "Unique-Equipped"      — uniqueness, no stat content -> structural
	--   "Item Level N"         — item level, no stat content  -> structural
	--   "Classes: …"           — class restriction, no stat content  -> structural
	--   "Enchanted: …"         — enchant bonus, applied at RUNTIME (players
	--                           re-apply enchants); a budget-derived base
	--                           cannot already contain the bonus. parseSide
	--                           folds BOTH halves additively into the WORN
	--                           side's stats (so 55 + enchant-8 = 63 worn
	--                           armor, not 55). The CANDIDATE side still
	--                           drops the line: counting it would only
	--                           understate the candidate (weaker than the
	--                           player is wearing), and the shape is n=1 —
	--                           fail-closed.
	--   "<Made by …>" (stripped from "|cff…<Made by …>|r") / "Made by …" —
	--                           crafter name; pure chrome -> structural
	--
	-- Lines KEPT SUPPRESSIVE (could carry meaning we cannot verify):
	--   "Set: …" — set bonus; no set API on this client. Suppressive by
	--              the design's own rule (t_97a8ea03 scoping, in-set ->
	--              UNKNOWN). NOT made structural in E1. The card's AC-E8
	--              explicitly forbids this line becoming UPGRADE-reachable,
	--              including when color-coded ("|cff…Set: …|r"), so we key
	--              the structural clause on the SURVIVING content after the
	--              color strip, never on the shape prefix.
	--   The item name line — free text no content pattern can enumerate.
	--              Handled positionally by parseSide (i == 1, letter-first
	--              shape), where the scan path's line list starts at the
	--              name on a real client. The capture proves position 1 is
	--              the plain name ("Handstitched Leather Vest" —
	--              sv-longhairs-2-reload.lua:27,53,166,192); the
	--              "|cnIQ2:…|h[…]…|h|r" hyperlink that appears in the same
	--              file is the VERDICTS MAP KEY, not a parsed line, and so
	--              never reaches parseLine_ via the scan path.
	if plain:match("^soulbound$") then return nil, nil, "structural" end
	if plain:match("^binds when%s+equipped$")
		or plain:match("^binds when%s+picked up$")
		or plain:match("^binds when%s+used$") then
		return nil, nil, "structural"
	end
	if plain:match("^unique$") then return nil, nil, "structural" end
	-- `%-` is the escaped (literal) hyphen. A bare "-" following a character
	-- is a Lua pattern *quantifier* (the lazy/zero-or-one modifier), NOT a
	-- literal hyphen — so "^unique-equipped$" matches "uniqueequipped" /
	-- "uniqueeequipped" but never "unique-equipped". This clause was the
	-- shipped bug (gate run 63, Blocking 1): it was dead code and
	-- "Unique-Equipped" still suppressed. The `%-` escape is the fix.
	if plain:match("^unique%-equipped$") then return nil, nil, "structural" end
	if plain:match("^item level%s+%d") then return nil, nil, "structural" end
	if plain:match("^classes:%s*") then return nil, nil, "structural" end
	if plain:match("^enchanted%s*:") then return nil, "Enchanted", "enchant" end
	-- Crafter line: the capture ships it as "|cff00ff00<Made by …>|r"
	-- (sv-longhairs-2-reload.lua:34,58,:173,:199) — the color strip above
	-- leaves "<made by …>", which this content clause matches. The
	-- un-colored "Made by …" form is included for completeness (the
	-- client's shape is not fixed across versions). No shape-prefix
	-- catch-all: a "|c…" line whose surviving content is NOT one of the
	-- structural clauses above falls through to unknown and suppresses
	-- — which is exactly AC-E8's "colored Set: → suppress".
	if plain:match("^%s*<made by") then return nil, nil, "structural" end
	if plain:match("^made by%s+") then return nil, nil, "structural" end
	-- Classic generic spell power. The tooltip spells it as a sentence, not
	-- "Equip: +N Word", and C_Item.GetItemStats is often empty until the item
	-- is cached — so the API reconciler never sees it and the line used to
	-- suppress the whole item ("cannot classify: Equip: Increases damage and
	-- healing..."). The number is read from the sentence itself.
	--
	-- The old note here said these stayed unparsed "on purpose: there is no
	-- Healing or FireSpellPower word to put them in". Card t_4e1e1b1d (DD-2)
	-- gave them words (Healing, and one per school), so they are read now —
	-- see the DD-2 clauses below the generic match.
	-- The sentence states ONE number for TWO stats — N healing AND N
	-- damage (the doctrine at the fold note below) — so it lands exactly
	-- where its two-number sibling clause below lands: Healing, with the
	-- same number riding to SpellDamage in the `also` slot. It used to
	-- land whole on the SpellPower word instead, and every consumer
	-- subtracts word by word, so a mixed pair (this sentence against a
	-- two-number item) never netted: the worn item's damage half stood
	-- as a full loss beside a "Spell Power" gain, and the pool fence
	-- refused to forgive a loss the swap never made (Jeremy's
	-- Skullcrusher read, Dec 12, 2026). Split, both shapes of the same
	-- fact net in every consumer with no verdict-walk change. The
	-- weighted layer prices the halves separately — Healing by the HEAL
	-- key, SpellDamage by the SPOW key (WEIGHT_KEY_FOR_WORD reads
	-- SpellDamage through SPOW) — so a pack that priced the lump still
	-- prices the damage half at the same key, and gains the healing
	-- half the sentence always promised.
	local spn = plain:match(
		"^equip:%s*increases damage and healing done by magical spells and effects by up to (%d+)%.?$")
		or stat_sentence:match(
		"^increases damage and healing done by magical spells and effects by up to (%d+)$")
	if spn then return tonumber(spn), "Healing", nil, { SpellDamage = tonumber(spn) } end
	-- The two sentences this pack reads and DD-2 does not (measured against
	-- 30f3d32: neither shape exists upstream, and neither word is in DD-2's
	-- map), kept verbatim so the words stay priced instead of suppressive:
	--   * spell penetration — "Equip: Increases your spell penetration by 10."
	--   * shield block VALUE — a raw number, distinct from the Block stat.
	-- The healing-only, damage-only and school sentences that used to sit here
	-- are DELETED, not re-worded: DD-2 reads all three, into Healing /
	-- SpellDamage / the six school powers, and a second clause claiming the
	-- same sentence under another name is how the two vocabularies drifted.
	local spenn = stat_sentence:match("^increases your spell penetration by (%d+)$")
		or stat_sentence:match("^increases spell penetration by (%d+)$")
	if spenn then return tonumber(spenn), "SpellPenetration" end
	local bval = stat_sentence:match("^increases the block value of your shield by (%d+)$")
	if bval then return tonumber(bval), "Block" end
	-- ── card t_4e1e1b1d (DD-2): healing-only and school-specific damage ────
	-- The two shapes the note above used to send to the suppression bucket.
	-- They are exact matches, in the same style as the generic clause above:
	-- a lower-cased, de-coloured sentence, an integer N, an optional trailing
	-- period, and NOTHING else. A near miss is still unplaceable and still
	-- suppresses the item, which is the card's AC-A ("…by up to 12 against
	-- Undead" still blocks): the clauses do not widen to a prefix match, and
	-- the school is a FIXED list rather than any word, so no invented school
	-- can be read as damage power.
	--
	-- The number is the magnitude the sentence states, with no conversion.
	-- Whether it is worth anything to the class holding the item — and at what
	-- price — is the weight table's answer (HEAL / SP<SCHOOL> below), and a
	-- class whose pack prices 0 reads the item exactly as if the line were
	-- absent (AC-E; see the SCHOOL POWER exemption in wordUnpriced).
	local hpn = plain:match(
		"^equip:%s*increases healing done by spells and effects by up to (%d+)%.?$")
	if hpn then return tonumber(hpn), "Healing" end
	local school, snum = plain:match(
		"^equip:%s*increases damage done by (%a+) spells and effects by up to (%d+)%.?$")
	if snum then
		local schoolWord = SCHOOL_POWER_WORD[school]
		if schoolWord then return tonumber(snum), schoolWord end
	end
	-- ── card t_8575389a: healing WITH its 1/3 damage, on ONE line ─────────
	-- The owner's live client print, verbatim (C_TooltipInfo.GetItemByID(18510),
	-- a single line, type 0; Forever beta, 2026-10-20):
	--
	--   "Equip: Increases healing done by up to 42 and damage done by up to 14
	--    for all magical spells and effects."
	--
	-- TWO stats on ONE line, so this is the only clause that returns a FOURTH
	-- value: `also`, the second half. The healing half is the ordinary
	-- (num, word) return and the damage half rides beside it, so every caller
	-- that takes three returns is untouched, and an unreadable line still comes
	-- back as a nil with no `also` at all.
	--
	-- NOT A DERIVATION, and this is the card's superseded clause. The client
	-- carries the damage half as its OWN key for this item
	-- (ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 14), so the second number is READ.
	-- The card's "derive damage = healing / 3" fallback is therefore inactive on
	-- this item and is implemented NOWHERE in this module: a /3 folded in here
	-- would double-count the 14 on every item that states both halves (AC-3).
	--
	-- THE CAUTIONARY EXAMPLE, and why that sentence is worth a comment: ForeverGear
	-- — a third-party addon running on this same client — derives
	-- `HealingPower / 3` in TWO places, Stats.lua:803-808 (its normalization pass)
	-- and Stats.lua:1022-1024 (its cache write), the second carrying the note "a
	-- separate derived channel so a healing profile does not automatically
	-- double-count offensive value". Two sites, one derived number, and no reader
	-- can tell which is authoritative. That is the anti-pattern AC-5 names: if a
	-- derivation is ever needed here it gets ONE site, ONE named constant and ONE
	-- comment (Mira's §4 ruling on this card asks for the citation; the owner's own
	-- read means the derivation is not needed at all).
	--
	-- The shape is EXACT, in the same style as the clauses above: the
	-- "for all magical spells and effects" tail is part of the match and the
	-- sentence must be the WHOLE line, so a near miss ("…and damage done by up
	-- to 14 against Undead", a missing tail, a percentage) still suppresses —
	-- the card's AC-A near-miss rule, unchanged.
	local hpn2, spn2 = plain:match(
		"^equip:%s*increases healing done by up to (%d+) and damage done by up to (%d+)"
		.. " for all magical spells and effects%.?$")
	if spn2 then
		-- SpellDamage, not SpellPower: the sentence states a damage bonus, and
		-- folding it onto the spell-power word would price a healer's item on a
		-- term the tooltip never printed (AC-3's "the 14 is not counted as spell
		-- power"). Whether any table PRICES the word is a weights question this
		-- card does not touch — no 29th weight key exists, by the owner's ruling.
		return tonumber(hpn2), "Healing", nil, { SpellDamage = tonumber(spn2) }
	end
	-- ── card t_33dd248c: the SAME phrasing, ONE number ────────────────────────
	-- The two-stat clause above owns the sentence "…by up to 34 and damage done
	-- by up to 11 for all magical spells and effects". Its SINGLE-number siblings
	-- — the same tail, one stat — were still suppressive, so the same item family
	-- read two ways depending on whether the client printed one number or two: a
	-- "+34 Healing" weapon failed closed as an unplaceable line while its
	-- "+34 Healing / +11 damage" twin judged. That inconsistency is what this
	-- card's acceptance names, and these two clauses close it.
	--
	-- Same exactness rules as every clause above: the whole line, integer
	-- magnitudes, an optional trailing period, the "for all magical spells and
	-- effects" tail part of the match. A near miss ("…for all magical spells",
	-- "…by up to eleven", a percentage) still matches nothing and still
	-- suppresses. SpellDamage again, never SpellPower, for the reason stated on
	-- the damage-only clause below.
	local hpnTail = plain:match(
		"^equip:%s*increases healing done by up to (%d+) for all magical spells and effects%.?$")
	if hpnTail then return tonumber(hpnTail), "Healing" end
	local spnTail = plain:match(
		"^equip:%s*increases damage done by up to (%d+) for all magical spells and effects%.?$")
	if spnTail then return tonumber(spnTail), "SpellDamage" end
	-- The DAMAGE-ONLY mirror of DD-2's healing-only clause — a school-less
	-- damage sentence. SECONDARY evidence, and named as such: the owner's Hide
	-- of the Wild does NOT print this wording, and no capture in this repo does.
	-- It is read for three reasons, none of them a guess about this item:
	--   * it is the exact mirror of the healing-only clause DD-2 already ships;
	--   * ForeverGear's parser carves the same sentence out by name (Stats.lua,
	--     "Generic spell-damage wording. Require magical/spell context so normal
	--     weapon damage such as '34 - 51 Damage' can never become Spell Power"),
	--     which is what a damage-only line on a real tooltip looks like;
	--   * leaving it suppressive is precisely the defect this card exists to
	--     kill (one unreadable line turning a decidable item into "cannot
	--     classify"), and it was measured as suppressive before this card.
	-- It maps to SpellDamage, never SpellPower — same reason as above.
	local spnOnly = plain:match(
		"^equip:%s*increases damage done by spells and effects by up to (%d+)%.?$")
	if spnOnly then return tonumber(spnOnly), "SpellDamage" end
	-- ── NAMED-NOT-PRICED: THE STATUS-RESIST SENTENCES (2026-12-24) ──────
	-- The Forever client prints a family of "Equip:" sentences that name a
	-- crowd-control resistance effect and carry a percent with no stat
	-- behind it. Measured live on the owner's priest (L29 Disc), a worn
	-- neck:
	--   "Equip: Reduces the hit chance of Silence effects against you by 4%."
	-- Siblings on this client's corpus use the duration wording and the
	-- "on you" / "inflicted on you" tails: "Equip: Reduces the duration
	-- of Stun and Charm effects on you by 10%." No client stat API carries
	-- such a value and no profile
	-- prices one, so the number can never be folded into a stat. The line
	-- is CLASSIFIED, NAMED, NOT PRICED — the doctrine seat procs and
	-- resistances already sit in — and set aside into the ignored channel
	-- (disclosed on the partial-read note, never a suppression). Before
	-- this clause one such line made the whole worn read gearComplete =
	-- false ("a line on it could not be placed"), which refused every
	-- SpiritCal snapshot for the character, and turned every pair carrying
	-- the item UNKNOWN ("cannot classify: Equip: Reduces …").
	--
	-- The SHAPE is the whole sentence (stat_sentence strips an optional
	-- "equip:" prefix and the trailing period), the effect list is
	-- letters/commas/spaces/hyphens, and the number is a percent — a near
	-- miss (trailing clause, no percent, a different verb) still falls
	-- through to the unplaceable tail and fails closed, unchanged.
	-- "against you" and "on you" are both spelled out (Lua 5.1 patterns
	-- have no unequal-length alternation groups).
	local namedResist = stat_sentence:match(
		"^reduces the hit chance of [%a][%a,%-%s]* effects against you by %d+%.?%d*%%$")
		or stat_sentence:match(
		"^reduces the hit chance of [%a][%a,%-%s]* effects on you by %d+%.?%d*%%$")
		or stat_sentence:match(
		"^reduces the duration of [%a][%a,%-%s]* effects against you by %d+%.?%d*%%$")
		or stat_sentence:match(
		"^reduces the duration of [%a][%a,%-%s]* effects on you by %d+%.?%d*%%$")
		or stat_sentence:match(
		"^reduces the duration of [%a][%a,%-%s]* effects inflicted on you by %d+%.?%d*%%$")
	if namedResist then return nil, "Unknown", "named" end
	-- ── NAMED-NOT-PRICED: THE STEALTH-DETECTION SENTENCE (2026-12-26) ────
	-- The same family, measured live on the owner's L26 druid (Dec 26, 2026):
	-- the hovered Girdle of the Blindwatcher prints
	--   "Equip: Increases your effective stealth detection level by 1."
	-- and the pair read UNKNOWN ("cannot classify: Equip: Increases your
	-- effective stealth detection level by 1. (on the hovered item)") over
	-- it, refusing a real healer trade (+7 spell damage/healing vs +5 Int
	-- and +5 Spi). Forever's item pool prints this sentence with the
	-- integer levels 1, 2 and 3 (Girdle of the Blindwatcher, Premier
	-- Beasthide Gloves, Catseye Ultra Goggles); the old Classic wording
	-- ("Slightly increases your stealth detection.") is gone on this
	-- client. No client stat API carries a stealth-detection level and no
	-- profile prices one, so the number can never be folded into a stat:
	-- the line is CLASSIFIED, NAMED, NOT PRICED and set aside into the
	-- ignored channel (disclosed on the partial-read note, never a
	-- suppression), exactly like the status-resist family above.
	--
	-- The SHAPE is the whole sentence (stat_sentence already stripped an
	-- optional "equip:" prefix and the trailing period), the number is a
	-- bare integer, and the words are the client's own. A near miss
	-- (a trailing "for 10 sec", a percent, a different verb, a missing
	-- "effective" or "level") still falls through to the unplaceable tail
	-- and fails closed, unchanged. The "Use:" line the pool prints on
	-- trinkets ("Use: Increases your effective stealth detection level by
	-- 4 for 10 sec.") never reaches this clause: it carries the Use:
	-- prefix and a trailing duration, and the Use: channel treats it as
	-- activated prose exactly as before.
	local namedStealth = stat_sentence:match(
		"^increases your effective stealth detection level by %d+$")
	if namedStealth then return nil, "Unknown", "named" end
	-- A non-blank line we cannot place. Returning "Unknown" (a word) rather
	-- than nil keeps it in the same channel as procs, so parseSide routes
	-- it to the suppression bucket exactly like any other unknown word.
	--
	-- Card t_b7a9e7a5: the THIRD return tells the caller which of the two
	-- unplaceable shapes this is, because parseSide treats them differently
	-- now — "unknown" suppresses (a number we may have mis-read), "cosmetic"
	-- is ignored and DISCLOSED. The discriminator is the de-coloured text,
	-- via the module's one shared test (Verdict.lineCarriesNumber).
	--
	-- ⚠ THE CARVE-OUT, and it is load-bearing (the card makes it mandatory):
	-- a line that is suppressive BY DESIGN is never re-labelled cosmetic,
	-- digits or not. `Verdict.reconciliationSafe` is that predicate, and it
	-- answers false for exactly one shape — "Set: <name>" (plain OR colour-
	-- coded), a real effect this client has no API to measure. A set NAME is
	-- free text a player picks from and usually carries no digits, so a naive
	-- "no number -> ignore" would silently lift it — the outcome AC-E8
	-- forbids and the t_548f0341 test pins. Asking the SAME predicate the
	-- reconciliation already asks keeps one definition of "by design".
	if not Verdict.lineCarriesNumber(line) and Verdict.reconciliationSafe(line) then
		return nil, "Unknown", "cosmetic"
	end
	return nil, "Unknown", "unknown"
end

-- Parse an enchant payload line into a (partial) stats table, using only the
-- verbatim shape observed in the capture (t_ea70928d ruling — the implementer
-- amendment, the maintainer signed off): "word +num" or "word +num and word +num"
-- (1-2 pairs, case-insensitive, word-then-number, "+" attached to the number).
-- The evidence base is n=1 (the Handstitched Leather Vest is the only
-- enchanted fixture in phase-d-evidence/), so anything outside that shape
-- declines to nil — parseSide folds that nil into the UNKNOWN bucket with
-- the raw payload in the reason string (AC-J).
--
-- Returns statsTable, nil  on success.
-- Returns nil, rawLine     on failure (for the fail-closed reason).
local function parseEnchantPayload(rawLine)
    local low = rawLine:lower()
        :gsub("^[ \t]+", "")
        :gsub("[ \t]+$", "")
    local payload = low:match("^enchanted%s*:%s*(.+)$")
    if not payload then return nil, rawLine end
    payload = payload:gsub("[ \t]+$", ""):gsub("^[ \t]+", "")
    if payload == "" then return nil, rawLine end
    local function cap(w) return w:sub(1, 1):upper() .. w:sub(2) end
    -- Two pairs: "word +num and word +num"
    local w1, n1, w2, n2 = payload:match(
        "^(%a+)%s+%+%s*(%d+)%s+and%s+(%a+)%s+%+%s*(%d+)$")
    if w1 and w2 then
        local k1, k2 = cap(w1), cap(w2)
        if KNOWN[k1] == true and KNOWN[k2] == true then
            return { [k1] = tonumber(n1), [k2] = tonumber(n2) }, nil
        end
        return nil, rawLine
    end
    -- One pair: "word +num"
    local w, n = payload:match("^(%a+)%s+%+%s*(%d+)$")
    if w then
        local k = cap(w)
        if KNOWN[k] == true then
            return { [k] = tonumber(n) }, nil
        end
        return nil, rawLine
    end
    return nil, rawLine
end

-- ---- Defect 2 (card t_548f0341): how an API stat word reads in tooltip text --
--
-- The API names a stat in ITS vocabulary ("SpellPower"); the tooltip spells the
-- same stat in ITS own words. To decide "is this unplaceable line ABOUT this
-- API-named stat?", each word is matched against the phrasings the client is
-- observed to print. This is a RECOGNISER, not a parser: it reads no number. The
-- number folded in is always the API's own, and it is folded in only for a line
-- the text parser could NOT place, so the text parse stays primary for every
-- line it can read.
--
-- Evidence is the owner's own helm line, verbatim:
--   "Equip: Increases damage and healing done by magical spells and effects by
--    up to 11."  with the client's own ITEM_MOD_SPELL_POWER_SHORT = 11.
-- The other entries are the plain English names of stats the tooltip already
-- prints as "+N <Word>" (a stat the text parse handles anyway — these exist so
-- that a WORN-side unplaceable phrasing of the same stat reconciles too).
local API_WORD_TEXT = {
	Stamina    = { "stamina" },
	Strength   = { "strength" },
	Agility    = { "agility" },
	Intellect  = { "intellect" },
	Spirit     = { "spirit" },
	Armor      = { "armor" },
	-- DD-2 (below) carries the healing, damage-half and school entries with
	-- SCOPED needles of its own, and narrows nothing else; this pack adds only
	-- the words DD-2 has no entry for, so a sentence cannot be claimed by two
	-- words in the sorted walk.
	SpellPenetration = { "spell penetration" },
	Haste = { "haste" },
	ExpertiseRating = { "expertise rating", "expertise" },
	BlockChance = { "block rating", "chance to block", "block chance" },
	BonusArmor = { "bonus armor" },
	WandDps = { "wand dps" },
	-- card t_795eee9e: the extended reader's own phrasings. The plain one-word
	-- lines (a "N Hit"-style spelling) fall back to the word's lowercased name
	-- in lineNamesWord, so the entries below exist for the shapes the fallback
	-- cannot see — the two-word and sentence spellings — and to say, in the
	-- source, which lines claim which word.
	Hit   = { "hit" },
	-- (S2-01 review round, Dec 12, 2026) Crit's rating phrases are spelled
	-- out in full. Since the claim walk matched on token boundaries, the
	-- bare "crit" needle no longer reaches inside "critical" — and
	-- "Improves your critical strike rating by N", standard live wording
	-- the sentence regex never places (it knows the "Increases" phrasing),
	-- lost its fold entirely: the stat vanished from the pair. The needles
	-- carry "rating" on purpose: a "chance to get a critical strike" line
	-- names no rating and must NOT fold Crit — on the old containment walk
	-- it did, by substring accident.
	Crit  = { "crit", "critical strike rating",
	          "spell critical strike rating" },
	-- card t_9d3273cb: there is no separate spell needle set any more, because
	-- there is no separate spell word. The "hit" needle above and Crit's own
	-- spell needle cover the spell phrasings too, and that is not a loss of
	-- precision — a "hit with spells" line IS the Hit stat. (Before this card
	-- the claim loop had to put the longer spell needles first, since sorted
	-- order would otherwise let the shorter "hit" win; with one word there is
	-- nothing to disambiguate.)
	FeralAttackPower = { "in cat, bear", "feral attack power",
	                     "dire bear", "moonkin" },
	-- card t_4e1e1b1d (DD-2): healing-only and the six schools. The parser now
	-- reads all seven sentences, so a line of these shapes never reaches the
	-- reconciler — these needles exist so that a WORN-side odd spelling of the
	-- same stat still reconciles to its own word, and so that the sentence's
	-- phrasing is written down where the claim loop can find it. They also keep
	-- the claim loop HONEST: SpellPower's needles include "spells and effects",
	-- which every one of these sentences contains, so without an entry of its
	-- own a school line could be claimed by SpellPower (the loop walks the
	-- words in sorted order) and priced as the wrong stat.
	--
	-- The client's own ITEM_MOD vocabulary has no verified key for any of
	-- these seven (the key inventory this file cites lists no healing or
	-- school damage key), and the map is not reachable from the client read
	-- anyway: `explain` only considers stats carried by the CLIENT'S OWN stat
	-- read, and no client key maps to any of these seven, so no client value
	-- can name one of them today. The entries are the recogniser's vocabulary
	-- for a rendered line, not a claim that a read exists.
	--
	-- ⚠ LATENT FALSE POSITIVE, named here rather than left for a review. The
	-- needles are matched by CONTAINMENT against the whole de-coloured line,
	-- so IF a client key were ever mapped to one of these words, the bare
	-- "fire damage" needle would also claim a PROC line — "Chance on hit: 30
	-- Fire damage" — and price a weapon proc as spell damage. A future mapping
	-- must bring a scoped match (the "damage done by <school>" phrasing, or the
	-- Equip: prefix) with it, never the bare school needle.
	Healing     = { "healing done by spells", "healing done", "healing power" },
	-- card t_8575389a: the DAMAGE half. SCOPED needles on purpose — the latent
	-- false positive named above is exactly this word's risk: a bare "damage" or
	-- a bare school word would claim a weapon proc ("Chance on hit: 30 Fire
	-- damage") as spell damage. These two phrases only ever occur inside a
	-- sentence that states the stat, so a proc line cannot carry one.
	--
	-- They matter only for a line the text parser could NOT place: both shapes
	-- this word reads (the combined sentence and the damage-only sentence) now
	-- arrive as stats and never reach the reconciler.
	SpellDamage = { "damage done by spells and effects", "damage done by up to" },
	HolyPower   = { "damage done by holy", "holy spells", "holy damage" },
	FirePower   = { "damage done by fire", "fire spells", "fire damage" },
	FrostPower  = { "damage done by frost", "frost spells", "frost damage" },
	ShadowPower = { "damage done by shadow", "shadow spells", "shadow damage" },
	NaturePower = { "damage done by nature", "nature spells", "nature damage" },
	ArcanePower = { "damage done by arcane", "arcane spells", "arcane damage" },
	Defense = { "defense" },
	Dodge   = { "dodge" },
	Parry   = { "parry" },
	Block   = { "block value", "block" },
	AttackPower       = { "attack power", "attackpower" },
	RangedAttackPower = { "ranged attack power" },
	MP5 = { "mana per 5", "mana regen", "mp5" },
	HP5 = { "health per 5", "health regen", "hp5" },
	WeaponDps = { "weapon dps", "damage per second" },
}

-- Is `needle` present in the line as a PHRASE — on token boundaries, so
-- the characters either side of the match are not letters or digits?
-- "crit" no longer matches inside "critical" — the rating phrases are
-- needles of their own — and a needle that occurs only mid-word ("hit"
-- inside "Chitin") claims nothing; "attack power" must still match
-- inside a longer sentence. Pure string work.
local function needleInLine(lowerLine, needle)
	local init = 1
	while true do
		local s, e = lowerLine:find(needle, init, true)
		if not s then return false end
		local before = s > 1 and lowerLine:sub(s - 1, s - 1) or nil
		local after = e < #lowerLine and lowerLine:sub(e + 1, e + 1) or nil
		if (before == nil or not before:match("[%a%d]"))
			and (after == nil or not after:match("[%a%d]")) then
			return true
		end
		init = s + 1
	end
end

-- Does this tooltip line talk about `word`? Pure string work; no number is read
-- from the line. Returns the LENGTH of the word's longest spelling the line
-- carries, or nil when the line does not name the word: the claim loop in
-- parseSide's `explain` compares lengths, because a line can name two words
-- at once and the MORE SPECIFIC spelling must win — "ranged attack power"
-- (19) names RangedAttackPower, not AttackPower ("attack power", 12), and
-- a containment walk in sorted order claimed the ranged sentence FOR
-- AttackPower and lost the ranged value (audit S2-01). An unlisted word
-- falls back to its own lowercased spelling, so a future key degrades to
-- a plain name match rather than to a silent yes.
local function lineNamesWord(lowerLine, word)
	local needles = API_WORD_TEXT[word]
	if type(needles) ~= "table" then
		local own = word:lower()
		return needleInLine(lowerLine, own) and #own or nil
	end
	local best = nil
	for _, needle in ipairs(needles) do
		if needleInLine(lowerLine, needle)
			and (best == nil or #needle > best) then
			best = #needle
		end
	end
	return best
end

-- ── (v0.3.64) "Use:" LINES: ACTIVATED PROSE IS NOT A WORN STAT ────────────
--
-- The live defect (the owner's session, Dec 5, 2026): his trinket —
--   "Use: Raise the severed head of Roogug, Horrifying and Silencing all
--    Swine within 15 yds for 5 sec. (5 |4Min:Min; Cooldown)"
-- carries NO stat, yet the pool floor refused to learn from his whole
-- snapshot over it, twice: "attribution incomplete: the item in the
-- trinket slot: a line on it could not be placed (Use: Raise the severed
-- head of Roogug, …)". The mechanism is the classifier's own tail:
-- parseLine_ has no "Use:" clause at all, so the line falls through
-- every stat and chrome clause to the cosmetic test, and that test is
-- `Verdict.lineCarriesNumber` — the line's flavour digits (15 yds,
-- 5 sec, the |4 escape's own 4 once deColour_ strips the pipe) make it
-- "number-carrying", so it lands in the unknown bucket and suppresses
-- like a mis-read stat. The caution of card t_b7a9e7a5 belongs on
-- unreadable STAT numbers, never on prose that merely contains digits —
-- but a "Use:" line CAN state a stat ("Use: Increases attack power by
-- 20 for 10 sec."), and that line must keep suppressing. So the
-- boundary is the shipped vocabulary itself, asked two ways:
--
--   1. THE GRAMMAR. Strip the "Use:" prefix and hand the remainder to
--      parseLine_: if the classifier can place it — a stat word, a
--      proc word, an enchant payload — the line carries a payload.
--   2. THE SPELLINGS. If the remainder still does not parse, does the
--      line NAME a word of the shipped vocabulary beside its numbers —
--      a KNOWN word under one of its tooltip spellings (API_WORD_TEXT,
--      the recogniser's map), matched as WHOLE tokens, never as
--      substrings ("within" contains "hit" and names nothing)?
--
-- Either answer makes the line a payload: it stays in the unknown
-- bucket, unplaceable and suppressive, exactly as before — the clean-
-- snapshot proof is NOT loosened for a line that carries a stat.
-- Neither answer — the Roogug shape: flavour digits and no stat named —
-- the line is the item's activated effect described in prose: no worn
-- stat, nothing to attribute, and parseSide files it with the cosmetic
-- lines (set aside and disclosed, never a suppression) — the same
-- treatment a proc has always had here: classified, named, not priced.
-- A bare "damage" names NO word of the vocabulary — SpellDamage's
-- spellings are its "damage done by …" phrases, scoped on purpose (the
-- DD-2 note at API_WORD_TEXT) — so "Use: Increases damage by 5." is
-- prose by this boundary; the payload begins where the vocabulary's own
-- words begin.
local function useLineTokens(text)
	local tokens = {}
	for tok in text:gmatch("[%a%d]+") do tokens[#tokens + 1] = tok end
	return tokens
end
local function tokensContainPhrase(tokens, phrase)
	local want = useLineTokens(phrase)
	if #want == 0 or #want > #tokens then return false end
	for i = 1, #tokens - #want + 1 do
		local hit = true
		for j = 1, #want do
			if tokens[i + j - 1] ~= want[j] then
				hit = false
				break
			end
		end
		if hit then return true end
	end
	return false
end
-- The tooltip spellings of one KNOWN word: the recogniser's needles
-- where it has them, plus the word's own name — camel-split into its
-- words ("AttackPower" -> "attack power") and whole, lower-cased
-- ("attackpower", a spelling API_WORD_TEXT itself lists).
local function statSpellings(word)
	local out = {}
	local needles = API_WORD_TEXT[word]
	if type(needles) == "table" then
		for _, n in ipairs(needles) do out[#out + 1] = n end
	end
	out[#out + 1] = word:gsub("(%l)(%u)", "%1 %2"):lower()
	out[#out + 1] = word:lower()
	return out
end
local function useLineIsFlavour(line)
	if type(line) ~= "string" then return false end
	local rest = line:match("^%s*[Uu][Ss][Ee]%s*:%s*(.-)%s*$")
	if rest == nil then return false end
	local _, word = parseLine_(rest)
	if word ~= nil and word ~= "Unknown" then return false end
	local tokens = useLineTokens(deColour_(line:lower()))
	for w in pairs(KNOWN) do
		for _, spelling in ipairs(statSpellings(w)) do
			if tokensContainPhrase(tokens, spelling) then
				return false
			end
		end
	end
	return true
end

-- Lines another addon appends to the RENDERED tooltip are not the item.
-- RestedXP adds "Item used in guide:" and a comparison block
-- "If you replace this item, the following stat changes will occur:" whose
-- "-N Stat" rows would parse as real stats. A bug-reporter line ("Press F6…")
-- and our own "Touchstone:" line land on the same composed tooltip. On this
-- classic client C_TooltipInfo is often absent, so the rendered tooltip is
-- the reader, and those lines used to suppress the item
-- ("cannot classify: Item used in guide: …").
--
-- ⚠ THIS IS THE FALLBACK, NOT THE RULE (card t_4ff4ebef). The ruling is the
-- structured read: `itemLines` (ChestAdvisor.lua) asks
-- `C_TooltipInfo.GetHyperlink` first, and that read carries the item's own data
-- and nothing another addon appended — measured on the owner's live client by
-- card t_119d120c (9 lines structured vs 14 rendered; the annotation and the F6
-- prompt are ABSENT from the structured side). On a client with the API there is
-- nothing here to do, and a foreign line cannot reach the judge at all.
--
-- What is left here is the client WITHOUT the API, and on that path a line can
-- only be recognised by its own text. Card t_4ff4ebef fixed two defects in how
-- this fallback does that:
--
--   1. THE MARKER WAS A PREFIX. `plain:sub(1, #header) == header` matched a
--      header only at the very START of a line. RestedXP spells its own line
--      "Item used in guide: …", but a wrapper ("RestedXP: Item used in guide:
--      …") put the same annotation out of reach — and the line then fell into
--      the ordinary classifier: the number-free form was counted as a
--      "cosmetic line ignored" (false — it is not the item's prose) and the
--      number-carrying form SUPPRESSED the item ("cannot classify: RestedXP:
--      Item used in guide: 12-14 Silverpine Forest"). The marker is now sought
--      ANYWHERE in the de-coloured line, which is what "this line contains
--      another addon's annotation" actually means.
--   2. THE SET-ASIDE WAS INVISIBLE. Everything from the header onward was thrown
--      away and `parseSide` never heard of it, so the tooltip could report a
--      COMPLETE read of an item whose tooltip it had silently truncated. The
--      split now hands the set-aside lines back (`Verdict.splitForeign`), and
--      they are disclosed as FOREIGN — never as cosmetic, because they are not
--      the item's own prose (the card's requirement 3: what the message reports
--      must match what was actually set aside).
--
-- A header still starts a skip-to-end: the block that follows a header belongs
-- to the addon ("If you replace this item…", "-8 Armor"), and those rows would
-- otherwise parse as real stats. Dropping the tail is the safe direction — it is
-- now a REPORTED drop rather than a silent one.
--
-- ⚠ CARD t_195a0e07 — THE SELL-PRICE TERMINATOR DECIDED BY POSITION, AND THAT
-- FAILED OPEN ON THE ITEM ITSELF. Until this card the rule was: once a
-- "Sell Price" line had been KEPT, every later line carrying a digit was an
-- addon delta and was set aside — and the set-aside opened the DROP, so every
-- line after it went with it. On a real client the sell price IS the item's
-- last line, so the rule looked harmless; its failure mode was silent, and it
-- JUDGED rather than refused. With "Sell Price: 7459" printed BEFORE the
-- item's body, the body's own stat lines were set aside as "addon lines", the
-- parse saw an item with no stats, and the pair was COMPARED. A "+5 Frost
-- Resistance" the reader could not place went with them, on the strength of
-- its POSITION alone, so the pair that must refuse answered NOT_UPGRADE
-- instead. The same line list, with the same chrome last, refused correctly.
-- That is the one thing #93/#96 exist to prevent: a verdict claimed over a
-- line the reader never read.
--
-- THE RULE NOW IS A PROPERTY OF THE LINE, NOT OF ITS POSITION. A line is set
-- aside only when the LINE ITSELF says it is not the item's: another addon's
-- MARKER (FOREIGN_LINE_HEADERS above), which opens the drop block that follows
-- it — an annotation, positively identified by its own text, and the one shape
-- in this corpus that no item tooltip can produce.
--
-- ⚠ THERE IS NO SECOND SHAPE, AND THE TEMPTING ONE WAS CHECKED AND REFUSED.
-- The obvious replacement — "a signed-negative line is another addon's delta
-- (-8 Armor), not a stat" — is FALSE for this repo's own pinned corpus: case 1
-- of ChestAdvisor/tests/verdict_cases.lua is an item whose stat line is
-- "-3 Stamina", and verdict_cases.lua's own sign note records that the parse
-- reads the MAGNITUDE of a "+N Word" / "-N Word" line. A sign is therefore NOT
-- a discriminator between another addon's arithmetic and the item's own stat,
-- and a rule keyed on it would silently set aside a real stat (it did, on this
-- branch, and the pinned case caught it by name). Position was the only
-- discriminator available, and position is the thing that failed open. So:
--   * a MARKER is set aside, and opens the block that follows it;
--   * EVERYTHING ELSE reaches the classifier, wherever it sits — a numbered
--     line the classifier cannot place SUPPRESSES, and one it can place is the
--     item's own, including a "Sell Price:" line (parseLine_ places it as
--     structural chrome) and including a sign-carrying stat line.
-- Fail-closed is a property of the LINE SET, not of encounter order.
--
-- WHAT THIS COSTS, STATED RATHER THAN IMPLIED: on the no-API fallback, a
-- THIRD-PARTY line appended after the sell price is now treated like any other
-- line. If the classifier cannot place it, the pair REFUSES and the reason
-- NAMES it — the fail-closed direction the owner ruled for ("the answer to 'a
-- line was skipped' is to refuse, never to judge more confidently"). If the
-- classifier CAN place it, it is read as the item's own, which is the
-- pre-existing treatment of a sign-led line everywhere else on the tooltip (see
-- the sign note above) and is exactly what the old positional rule was written
-- to prevent; no rule can prevent it without also setting aside the item's own
-- "-3 Stamina". On the structured read none of this arises at all: another
-- addon's lines never reach the judge (t_4ff4ebef: the ruling is
-- C_TooltipInfo; this is the fallback).
-- ⚠ A healing-only Equip line USED to be the second example here and is not one
-- any more: card t_4e1e1b1d (DD-2) reads it as the word Healing, so it is a
-- classified stat now, not an unparsed line. What suppresses a pair carrying it
-- is the priced off-order guard (card t_e2ebb44e), not this list.
local FOREIGN_LINE_HEADERS = {
	"item used in guide",
	"if you replace this item",
	"press f6 to submit",
	"touchstone:",
}

-- Does this de-coloured, lower-cased, trimmed line carry one of the markers?
-- CONTAINMENT, not prefix — see item 1 above. `find(..., true)` is a plain
-- substring search, so a header can never be read as a Lua pattern.
local function foreignMarker(plain)
	for i = 1, #FOREIGN_LINE_HEADERS do
		if plain:find(FOREIGN_LINE_HEADERS[i], 1, true) then return true end
	end
	return false
end



-- Split one side's raw lines into the ITEM's own lines and the lines set aside
-- as foreign. Returns (kept, foreign): two arrays of the raw strings, in the
-- order they were met. A non-table input passes straight through as
-- (input, empty), so "no read" stays "no read".
--
-- This is the ONE definition of "not the item" on the rendered path. No other
-- file keeps a list of foreign strings: ChestAdvisor.lua's disclosure renders
-- what THIS returns rather than naming shapes of its own.
--
-- CARD t_195a0e07: the decision is a property of the LINE — another addon's
-- marker, and nothing else — never of where the line sits relative to the sell
-- price. Everything else stays in the item's own list and is classified, so an
-- unplaceable line suppresses the pair whatever precedes it, whatever follows
-- it, and however many structural or cosmetic lines are interleaved.
function Verdict.splitForeign(lines)
	if type(lines) ~= "table" then return lines, {} end
	local kept, foreign = {}, {}
	local drop = false
	for _, line in ipairs(lines) do
		if type(line) == "string" then
			local plain = deColour_(line:lower())
			plain = plain:gsub("^%s+", ""):gsub("%s+$", "")
			local marker = foreignMarker(plain)
			if drop or marker then
				foreign[#foreign + 1] = line
			else
				kept[#kept + 1] = line
			end
			-- The marker opens the block that follows it; there is no other
			-- set-aside, because any other rule would be a POSITION rule and a
			-- position rule is what let one line decide the line set (t_195a0e07).
			if marker then drop = true end
		end
	end
	return kept, foreign
end

-- The item's own lines, for callers that do not need to disclose the split.
-- The SAME kept table `splitForeign` returns, so there is one rule, not two.
function Verdict.nativeLines(lines)
	local kept = Verdict.splitForeign(lines)
	return kept
end

-- Parse a whole side (a list of raw tooltip lines) into:
--   stats    — a table  statWord -> number       (only KNOWN words)
--   procWord — the first proc word ("Equip:..."), if any
--   unknown  — the first non-blank line that is neither structural,
--              an Equip: proc, nor a KNOWN stat, if any (B2 + C1: lines
--              the parser cannot place suppress instead of vanishing)
--
-- `ignored` (card t_b7a9e7a5) is the FOURTH return: an array of the raw lines
-- that were IGNORED under this card's rule — unplaceable lines carrying NO
-- number (wardrobe chrome such as "You haven't collected this appearance").
-- They are not stat content and cannot make the comparison wrong, so they no
-- longer suppress — but the fact that they were skipped is handed back rather
-- than dropped, which is what lets the tooltip disclose a partial read
-- (requirement 5). Empty when nothing was skipped.
--
-- A line carrying a NUMBER that cannot be read still lands in `unknown` and
-- still suppresses, unchanged (requirement 2 — the guard's whole point).
--
-- `foreign` (card t_4ff4ebef) is the FIFTH return: the raw lines the side's
-- reader composed and this parse SET ASIDE as not-the-item (another addon's
-- annotation and the block it opens). They are deliberately NOT in `ignored`:
-- `ignored` means "the item's own prose that carried no number", and a foreign
-- line is neither the item's nor cosmetic. Handing them back separately is what
-- keeps the disclosure countable and honest — a reader that truncated the
-- tooltip can say so, in its own words, instead of adding to a cosmetic total it
-- has no business being in. Empty when nothing was set aside (always empty on a
-- client whose structured read is present, because nothing foreign is in it).
--
-- `apiWords` (card t_548f0341, OPTIONAL) is the client's own stat read, already
-- mapped to this module's stat words by Verdict.apiStats at the impure edge.
-- It is used for ONE thing: a line the text parser cannot place is EXPLAINED
-- (and therefore no longer suppresses) when the API names a stat this parse has
-- not captured AND the line's own text talks about that stat. Nothing else about
-- the parse changes, and with `apiWords` nil every branch below is byte-identical
-- to the pre-card behaviour — the fail-closed answer for an absent API.
-- (fk/verdict-enchant-only-loss) The WORN side's enchant bonus, kept apart
-- from the item's own stats. parseSide still folds it in (t_ea70928d is
-- unchanged); this weak-keyed side table only remembers WHICH part of the worn
-- stats came from the enchant, keyed by the stats table parseSide returns, so
-- Verdict.orderVerdict can ask "is the worn item ahead only by its enchant?".
-- Nothing is added to the stats table itself, so every pairs() walk is
-- byte-identical.
local wornEnchantBonus = setmetatable({}, { __mode = "k" })

-- ── Inactive-set carve-out (Jeremy, Dec 24 2026, 22:24 ET) ───────────────────
-- Phase 2A (Dec 25 2026): generalised into the set-block planner below
-- (`Verdict.extractSetBlock` / `Verdict.setBlockPlan`). The Phase 1 (0/M)
-- candidate case is preserved unchanged; Phase 2A additionally admits
-- zero-delta pairs — a worn (1/M) piece against a non-set candidate, and
-- same-set swaps whose pre- and post-swap counts are equal — and still
-- refuses every pair that crosses a bonus tier. See the planner note.
-- A set item's tooltip carries its own set summary: a header line
-- "<Set name> (<n>/<m>)" where n is the number of pieces of that set the
-- character has EQUIPPED (confirmed in game: an equipped Rotmender's Sash
-- reads "(1/5)" with its own row highlighted; the Sandals in the bags read
-- "(0/5)") and m is the set's size, the piece list under it, and the
-- "(k) Set: …" tier lines. There is no set API on this client, so the
-- tooltip lines are the ONLY source. The header carries digits and matches no
-- structural or stat clause, and the tier lines are suppressive BY DESIGN
-- (AC-E8: a "Set:" line is never explained away) — so any set item used to
-- refuse the pair.
--
-- THE RULING (v1, deliberately narrow): a set block on the CANDIDATE side is
-- inert chrome — its header line, piece names and "(k) Set:" lines are
-- recorded as ignored (disclosed through the partial-read note, never
-- classified and never a suppression) — ONLY when BOTH hold:
--   (1) the candidate's own set block is provably inactive: its header reads
--       (0/M) — zero pieces of that set equipped, so wearing this one piece
--       reaches at most 1/M and no bonus (bonuses start at 2) can activate —
--       AND the worn item being replaced provably is not a piece of that set
--       (its name is not one of the block's piece names); and
--   (2) the WORN side is readable and carries NO set header at all.
-- Everything else stays exactly as today: a candidate at (1/M) or more
-- refuses; any set block on the worn side refuses; a "Set:" line outside a
-- qualified block suppresses (the AC-E8 invariant is untouched); a missing or
-- malformed header refuses; an unreadable worn side refuses. Bonus lines are
-- ignored only AS PART OF a qualified block — there is no global
-- "(k) Set:" structural clause.
-- Out of scope v1 (stay refused): worn-side set items, same-set swaps,
-- candidate at (1/M) or higher. (Phase 2 — one tier flip, completion or
-- break — is its own card.)

-- The set header, exactly: "<name> (<n>/<m>)" at the end of the line.
local function setHeaderInfo(line)
	if type(line) ~= "string" then return nil end
	local low = deColour_(line):lower()
	low = low:gsub("^%s+", ""):gsub("%s+$", "")
	local name, n, m = low:match("^(.-)%s*%((%d+)%s*/%s*(%d+)%)$")
	if name == nil then return nil end
	name = name:gsub("%s+$", "")
	if name == "" then return nil end
	n, m = tonumber(n), tonumber(m)
	if not n or not m or m < 1 or n > m then return nil end
	return { name = name, count = n, size = m }
end

-- A set-bonus tier line: "(2) Set: …", or a bare "Set: …".
local function setTierLine(line)
	if type(line) ~= "string" then return false end
	local low = deColour_(line):lower()
	return low:match("^%s*%(%-?%d+%)%s*set%s*:") ~= nil
		or low:match("^%s*set%s*:") ~= nil
end

local function setLineName(line)
	if type(line) ~= "string" then return "" end
	return deColour_(line):lower():gsub("^%s+", ""):gsub("%s+$", "")
end

-- The header's own spelling of the set name, for the player-facing clause
-- ("— breaks (3) Rotmender's Raiment"). setHeaderInfo lower-cases because its
-- matching is case-insensitive; the disclosure must print the name the tooltip
-- printed, so this reads the de-coloured line without folding case.
local function setHeaderDisplayName(line)
	if type(line) ~= "string" then return nil end
	local plain = deColour_(line):gsub("^%s+", ""):gsub("%s+$", "")
	local name = plain:match("^(.-)%s*%(%s*%d+%s*/%s*%d+%s*%)$")
	if name == nil then return nil end
	name = name:gsub("%s+$", "")
	if name == "" then return nil end
	return name
end

-- One tier line's identity, normalised exactly the way parseSide's carve-out
-- reads a block line: de-coloured, lower-cased, trimmed. The priced-tier
-- exclusion (Phase 2B) keys on THIS string, so the carve that discloses the
-- block and the fold that prices a tier can never disagree about one line.
local function tierLineKey(line)
	if type(line) ~= "string" then return nil end
	return (deColour_(line):lower():gsub("^%s+", ""):gsub("%s+$", ""))
end

-- ── Set-block planner (Phase 2A, Dec 25 2026) ───────────────────────────────
-- `extractSetBlock` parses ONE side. `setBlockPlan` decides the PAIR.
--
-- HEADER SEMANTICS (the whole transition rests on this): a header's
-- (n/m) counts the set pieces EQUIPPED when the tooltip was read. A
-- candidate in the bags is not equipped, so its header counts the worn
-- pieces only; a worn item IS equipped, so its header counts itself.
-- Hence, for a same-set pair, both headers describe the SAME pre-swap
-- count (n_c == n_w) and swapping one piece for another leaves the
-- count unchanged. A candidate-only pair moves 0 -> n_c + 1; a
-- worn-only pair moves n_w -> n_w - 1. A bonus tier k (2 <= k <= m)
-- is CROSSED when the count moves across it. Phase 2A admits a pair
-- only when #crossingTiers == 0 — the pair then judges on its own
-- stats and both blocks are inert chrome. Any crossing tier stays
-- REFUSED (that is Phase 2B's pricing + disclosure). A worn header
-- reading (0/m) is impossible — the worn piece itself counts — and
-- refuses. Different sets, malformed blocks and unreadable sides
-- refuse, as before.
function Verdict.extractSetBlock(lines)
	if type(lines) ~= "table" or #lines == 0 then
		return { malformed = true, reason = "unreadable" }
	end
	local kept = Verdict.splitForeign(lines)
	if type(kept) ~= "table" or #kept == 0 then
		return { malformed = true, reason = "unreadable" }
	end
	local headerIdx, info, headerCount = nil, nil, 0
	for i, line in ipairs(kept) do
		local h = setHeaderInfo(line)
		if h ~= nil then
			headerCount = headerCount + 1
			if headerCount == 1 then headerIdx, info = i, h end
		end
	end
	if headerCount > 1 then
		return { malformed = true, reason = "multiple headers" }
	end
	if headerCount == 0 then
		for _, line in ipairs(kept) do
			if setTierLine(line) then
				return { malformed = true, reason = "stray tier line" }
			end
		end
		return nil
	end
	for i = 1, headerIdx - 1 do
		if setTierLine(kept[i]) then
			return { malformed = true, reason = "tier line before header" }
		end
	end
	local firstTier, lastTier = nil, nil
	local tiers, seenK = {}, {}
	for i = headerIdx + 1, #kept do
		local line = kept[i]
		if setTierLine(line) then
			if firstTier == nil then firstTier = i end
			lastTier = i
			local low = deColour_(line):lower()
			local k = tonumber(low:match("^%s*%(%s*(%d+)%s*%)%s*set%s*:"))
			if k == nil or k < 2 or k > info.size then
				return { malformed = true, reason = "un-numbered or out-of-range tier" }
			end
			if seenK[k] then
				return { malformed = true, reason = "duplicate tier" }
			end
			seenK[k] = true
			tiers[#tiers + 1] = { k = k, line = line }
		end
	end
	if firstTier == nil or #tiers == 0 then
		return { malformed = true, reason = "no numbered tier" }
	end
	local pieces = {}
	for i = headerIdx + 1, firstTier - 1 do
		local name = setLineName(kept[i])
		if name ~= "" then pieces[#pieces + 1] = name end
	end
	return {
		name = info.name, count = info.count, size = info.size,
		displayName = setHeaderDisplayName(kept[headerIdx]) or info.name,
		headerIdx = headerIdx, firstTier = firstTier, lastTier = lastTier,
		span = { first = headerIdx, last = lastTier },
		pieces = pieces, tiers = tiers,
	}
end

local function crossedTiers(lo, hi, size)
	local out = {}
	local a, b = math.min(lo, hi), math.max(lo, hi)
	for k = 2, size do
		if k > a and k <= b then out[#out + 1] = k end
	end
	return out
end

-- `plan` (OPTIONAL, Phase 2B) is the pair-level plan this descriptor was cut
-- from. Its pricedTiers list names the crossing tier lines that were FOLDED
-- into a side's stats: parseSide must not also disclose them as ignored (a
-- line that was priced is not a line that was skipped). Nil keeps the Phase 1
-- / 2A shape byte-for-byte.
local function sideDescriptor(block, side, plan)
	if block == nil then return nil end
	local priced = nil
	if type(plan) == "table" and type(plan.pricedTiers) == "table" then
		for _, p in ipairs(plan.pricedTiers) do
			if p.side == side then
				local key = tierLineKey(p.line)
				if key ~= nil then
					priced = priced or {}
					priced[key] = true
				end
			end
		end
	end
	return { name = block.name, size = block.size, count = block.count,
		side = side, priced = priced }
end

-- ── Phase 2B: crossing-tier pricing (Dec 25 2026) ───────────────────────────
-- `priceSetTier` is defined below, AFTER WEIGHT_KEY_FOR_WORD — the schema map
-- that decides whether a named stat word can be priced by any table at all.
local priceSetTier

-- Price every crossing tier `ks` of one set block. The three buckets are the
-- owner-ruled Option A:
--   priced — the tier body reads as a stat word a weight table prices
--            (WEIGHT_KEY_FOR_WORD has a key for it). Its stats fold into the
--            side the tier lands on (gained -> candStats, lost -> eqStats) and
--            the tier is disclosed by d.setBonus, never as an ignored line.
--   named  — the tier NAMES a stat the engine cannot price (a resistance, a
--            profession, a status-resist sentence: a KNOWN word with no weight
--            key, or parseLine_'s "named" kind). The pair is judged on the
--            item's own stats and the tier stays in the ignored / partial-read
--            channel, exactly as Phase 2A disclosed a block.
--   effect — anything else: a proc, an activated sentence, an unplaceable
--            body. Fails the pair closed and names THIS line.
-- Returns (pricedList, namedList, blockingTier).
local function buildCrossing(block, side, direction, ks)
	local priced, named, blocking = {}, {}, nil
	for _, k in ipairs(ks) do
		local tierLine = nil
		for _, t in ipairs(block.tiers or {}) do
			if t.k == k then tierLine = t.line; break end
		end
		local p = (tierLine ~= nil) and priceSetTier(tierLine) or { kind = "effect" }
		if p.kind == "priced" then
			priced[#priced + 1] = {
				k = k, line = tierLine, side = side, direction = direction,
				stats = p.stats, word = p.word,
			}
		elseif p.kind == "named" then
			named[#named + 1] = { k = k, line = tierLine, word = p.word }
		elseif blocking == nil then
			blocking = {
				k = k, side = side, direction = direction,
				line = tierLine or ("(" .. tostring(k) .. ") Set:"),
			}
		end
	end
	return priced, named, blocking
end

local function namesInPieces(kept, block)
	local pieceSet = {}
	for _, p in ipairs(block.pieces) do pieceSet[p] = true end
	for _, line in ipairs(kept) do
		local name = setLineName(line)
		if name ~= "" and pieceSet[name] then return true end
	end
	return false
end

-- The pair-level transition. Pure: reads the two line lists only, no
-- client state. Returns nil only for an unreadable side (non-table or
-- empty); otherwise a plan table { allowed, reason, cand, worn,
-- crossingTiers, pricedTiers, namedTiers, blockingTier, pre, post, name,
-- size } where cand/worn are the `extractSetBlock` blocks (nil for a
-- non-set side, a malformed table for a malformed one).
--
-- Phase 2A admitted a pair only when #crossingTiers == 0. Phase 2B fills the
-- crossing branch: every crossed tier is PRICED (see buildCrossing) and the
-- plan allows the pair when none of them is an effect the parser cannot read.
-- `pricedTiers` is the fold list (stats add into the side the tier lands on),
-- `namedTiers` is the disclose-only list (the tier stays in the ignored /
-- partial-read channel), and `blockingTier` names the first crossing tier
-- that fails the pair closed — the refusal quotes exactly that line.
function Verdict.setBlockPlan(candLines, wornLines)
	if type(candLines) ~= "table" or #candLines == 0 then return nil end
	if type(wornLines) ~= "table" or #wornLines == 0 then return nil end
	local cand = Verdict.extractSetBlock(candLines)
	local worn = Verdict.extractSetBlock(wornLines)
	if type(cand) == "table" and cand.malformed then
		return { allowed = false, reason = "malformed candidate set block: " .. tostring(cand.reason),
			cand = cand, worn = worn, crossingTiers = {}, pricedTiers = {}, namedTiers = {} }
	end
	if type(worn) == "table" and worn.malformed then
		return { allowed = false, reason = "malformed worn set block: " .. tostring(worn.reason),
			cand = cand, worn = worn, crossingTiers = {}, pricedTiers = {}, namedTiers = {} }
	end
	if cand == nil and worn == nil then
		return { allowed = true, cand = nil, worn = nil, crossingTiers = {},
			pricedTiers = {}, namedTiers = {} }
	end
	if cand ~= nil and worn ~= nil then
		if cand.name ~= worn.name or cand.size ~= worn.size then
			return { allowed = false, reason = "different sets on the two sides",
				cand = cand, worn = worn, crossingTiers = {}, pricedTiers = {}, namedTiers = {} }
		end
		if worn.count == 0 then
			return { allowed = false, reason = "worn set header reads (0/M)",
				cand = cand, worn = worn, crossingTiers = {}, pricedTiers = {}, namedTiers = {} }
		end
		if cand.count ~= worn.count then
			return { allowed = false, reason = "same-set counts differ between headers",
				cand = cand, worn = worn, crossingTiers = {}, pricedTiers = {}, namedTiers = {} }
		end
		-- Both headers describe the same pre-swap count; swapping one
		-- piece for another leaves it unchanged — no tier can cross.
		return { allowed = true, cand = cand, worn = worn, crossingTiers = {},
			pricedTiers = {}, namedTiers = {},
			pre = cand.count, post = cand.count, name = cand.name, size = cand.size }
	end
	if cand ~= nil then
		-- Candidate-only: the worn side must provably not be a piece of
		-- this set (Phase 1's rule), else the (0/M) header contradicts
		-- the worn item being equipped.
		local kept = Verdict.splitForeign(wornLines)
		if namesInPieces(kept, cand) then
			return { allowed = false, reason = "worn item is a piece of the candidate set",
				cand = cand, worn = worn, crossingTiers = {}, pricedTiers = {}, namedTiers = {} }
		end
		local crossing = crossedTiers(0, cand.count + 1, cand.size)
		local priced, named, blocking = {}, {}, nil
		if #crossing > 0 then
			-- Gained tiers: the count rises to cand.count + 1, so every
			-- crossed tier ACTIVATES on the candidate side.
			priced, named, blocking = buildCrossing(cand, "candidate", "gained", crossing)
		end
		return { allowed = (blocking == nil),
			reason = (blocking ~= nil)
				and ("set bonus tier cannot be priced: " .. tostring(blocking.line)) or nil,
			cand = cand, worn = worn, crossingTiers = crossing,
			pricedTiers = priced, namedTiers = named, blockingTier = blocking,
			pre = 0, post = cand.count + 1, name = cand.name, size = cand.size,
			displayName = cand.displayName }
	end
	-- Worn-only: symmetric — the candidate must not be a piece of the
	-- worn set, and the worn piece itself must count (n_w >= 1).
	if worn.count == 0 then
		return { allowed = false, reason = "worn set header reads (0/M)",
			cand = cand, worn = worn, crossingTiers = {}, pricedTiers = {}, namedTiers = {} }
	end
	local kept = Verdict.splitForeign(candLines)
	if namesInPieces(kept, worn) then
		return { allowed = false, reason = "candidate item is a piece of the worn set",
			cand = cand, worn = worn, crossingTiers = {}, pricedTiers = {}, namedTiers = {} }
	end
	local crossing = crossedTiers(worn.count - 1, worn.count, worn.size)
	local priced, named, blocking = {}, {}, nil
	if #crossing > 0 then
		-- Lost tiers: the count falls to worn.count - 1, so every crossed
		-- tier DEACTIVATES. Its stats add into eqStats (never subtracted
		-- from candStats) — the worn item brings its own stats PLUS the
		-- bonus it loses, which is the physical truth and keeps every
		-- stat non-negative for dominance / weightedTotal / poolFloor.
		priced, named, blocking = buildCrossing(worn, "worn", "lost", crossing)
	end
	return { allowed = (blocking == nil),
		reason = (blocking ~= nil)
			and ("set bonus tier cannot be priced: " .. tostring(blocking.line)) or nil,
		cand = cand, worn = worn, crossingTiers = crossing,
		pricedTiers = priced, namedTiers = named, blockingTier = blocking,
		pre = worn.count, post = worn.count - 1, name = worn.name, size = worn.size,
		displayName = worn.displayName }
end

-- Backwards-compatible shim over the planner: the CANDIDATE-side view
-- Phase 1 pinned. Returns the candidate block's descriptor
-- ({ name, size, count, side = "candidate" }) when the plan allows
-- and a candidate block exists, else nil. Worn-only pairs are
-- unlocked through Verdict.setBlockPlan directly (see evaluate /
-- ignoredLines), which carve each side with its own descriptor.
function Verdict.setBlockCarveOut(candLines, wornLines)
	local plan = Verdict.setBlockPlan(candLines, wornLines)
	if plan == nil or not plan.allowed or plan.cand == nil then return nil end
	return sideDescriptor(plan.cand, "candidate", plan)
end

-- ── Worn-side completeness: named-not-priced families (Dec 25 2026) ─────
-- ChestAdvisor._totals judges a worn slot complete by statTable's note:
-- any note other than a single-word "Equip:X" proc token makes the read
-- gearComplete=false. That gate is right for a genuinely unplaced stat
-- line, but it also fails two families the parser has already classified
-- as named-not-priced in substance (see the ruling at the gate in
-- ChestAdvisor.lua):
--   (1) set-block chrome — the "<name> (n/m)" header and "(k) Set:"
--       tier lines behind it. A worn set piece's header carries digits
--       and matches no clause, and tier lines are suppressive BY DESIGN
--       (AC-E8) in pair verdicts — but for the worn read the block is
--       chrome around the item's own stats, which read fine.
--   (2) proc/effect "Equip:" sentences — "Equip: Spells and attacks
--       deal 2 Shadow damage. Deals 4 times as much damage to Murlocs."
--       The parser prices every "Equip:" sentence it understands; one
--       that reaches the gate unplaced carries no priced-stat
--       assignment.
-- This helper answers ONLY the completeness question for the note a
-- worn read already produced. It is called from _totals alone, so it
-- does not itself move pair verdicts: the set-block planner
-- (Phase 2A) admits only zero-delta pairs, and a worn piece whose
-- swap crosses a bonus tier still refuses a pair.
-- Fail-closed throughout: a note that is not one of the item's own lines, a
-- malformed or ambiguous set block, a tier line with no header, or an
-- "Equip:" sentence that prices a stat ("by N", "up to N", "+N ...",
-- "Restores N ...") all answer false.
function Verdict.wornNoteIsNamedNotPriced(lines, note)
	if type(lines) ~= "table" or type(note) ~= "string" then return false end
	local noteKey = deColour_(note):lower():gsub("^%s+", ""):gsub("%s+$", "")
	if noteKey == "" then return false end
	-- The note must be one of the item's own lines (statTable's unknown
	-- channel hands back the raw line; the proc channel hands back the
	-- "Equip:<word>" token, handled first).
	if note:match("^Equip:%a+$") then return true end
	local noteIdx = nil
	for i, line in ipairs(lines) do
		if type(line) == "string"
			and deColour_(line):lower():gsub("^%s+", ""):gsub("%s+$", "") == noteKey then
			noteIdx = i
			break
		end
	end
	if noteIdx == nil then return false end
	-- Family (2): an "Equip:" sentence with no priced-stat assignment.
	if noteKey:match("^equip%s*:") then
		local body = noteKey:match("^equip%s*:%s*(.-)%s*%.?$") or ""
		if body == "" or not body:match("[%a]") then return false end
		if body:match("^%+%s*%d") then return false end
		if body:match("^%d+%.?%d*%s+%a") and not body:match("^%d+%%") then
			return false end
		if body:match("^restores%s+%d") then return false end
		if body:match("^increased%s+%a") then return false end
		if body:match("%sby%s+%d") then return false end
		if body:match("%sup%s+to%s+%d") then return false end
		return true
	end
	-- Family (1): set-block chrome. Exactly one well-formed header in
	-- the whole line list; the note must be the header itself, a tier
	-- line behind it, or a piece-name line between the header and the
	-- first tier line.
	local headerIdx, headerCount = nil, 0
	for i, line in ipairs(lines) do
		if setHeaderInfo(line) ~= nil then
			headerCount = headerCount + 1
			headerIdx = headerIdx or i
		end
	end
	if headerCount ~= 1 or headerIdx == nil then return false end
	if noteIdx == headerIdx then return true end
	if noteIdx < headerIdx then return false end
	local firstTier = nil
	for i = headerIdx + 1, #lines do
		if setTierLine(lines[i]) then firstTier = i; break end
	end
	if firstTier ~= nil and noteIdx < firstTier then return true end
	return setTierLine(lines[noteIdx]) == true
end

local parseSide = function(lines, side, apiWords, carveOut)
	local stats, procWord, unknown, ignored, foreign = {}, nil, nil, {}, {}
	if type(lines) ~= "table" then return stats, procWord, unknown, ignored, foreign end
	-- Card t_4ff4ebef: the foreign split happens HERE, at the parse boundary, and
	-- not as a caller's option. Anything set aside below never reaches the
	-- classifier, so a line another addon composed can never be counted as this
	-- item's "cosmetic" prose (nor suppress it) — while `foreign` is handed back
	-- so the disclosure can say what was set aside instead of implying a
	-- complete read.
	local kept, setAside = Verdict.splitForeign(lines)
	lines = kept or lines
	foreign = type(setAside) == "table" and setAside or {}
	local nonblank = function(l)
		return type(l) == "string" and l:gsub("^%s+", ""):gsub("%s+$", "") ~= ""
	end
	-- Set-block carve-out (Phase 1 / Phase 2A): when the pair-level
	-- plan allowed the swap, this side's set block is inert chrome.
	-- Locate it in the KEPT lines: the qualified header and everything
	-- through its last "(k) Set:" tier line — header, piece names and
	-- tiers together. A descriptor applies only to its own side (a
	-- candidate descriptor never carves the worn side — Phase 1 D10),
	-- and, when it carries a count, only to a header reading that
	-- count (Phase 1's (0/M) case is the count-less legacy form).
	local carveLo, carveHi = nil, nil
	local carveApplies = type(carveOut) == "table"
		and type(carveOut.name) == "string"
		and ((carveOut.side == nil and side == "candidate")
			or (carveOut.side ~= nil and carveOut.side == side))
	if carveApplies then
		local headerIdx, lastTier = nil, nil
		for i, l in ipairs(lines) do
			local h = setHeaderInfo(l)
			if h ~= nil and h.name == carveOut.name
				and (carveOut.size == nil or h.size == carveOut.size)
				and ((carveOut.count == nil and h.count == 0)
					or (carveOut.count ~= nil and h.count == carveOut.count)) then
				headerIdx = headerIdx or i
			end
			if headerIdx ~= nil and setTierLine(l) then lastTier = i end
		end
		if headerIdx ~= nil then
			carveLo = headerIdx
			carveHi = lastTier or headerIdx
		end
	end
	-- The API words, in a stable order so which word claims a line cannot vary
	-- between runs (pairs() is unordered).
	local api = type(apiWords) == "table" and apiWords or nil
	local apiOrder = {}
	if api then
		for word in pairs(api) do apiOrder[#apiOrder + 1] = word end
		table.sort(apiOrder)
	end
	local apiUsed = {}
	-- Reconciliation (card t_548f0341, Defect 2): may the client's own stat read
	-- EXPLAIN this line — i.e. name a stat this parse has not captured that the
	-- line's own text talks about? Returns the claimed stat word, or nil (the
	-- line keeps suppressing, exactly as before this card).
	--
	-- Both suppression channels below call it, because the owner's own helm line
	-- arrives through the SECOND one: "Equip: Increases damage and healing … 11."
	-- does not match parseLine_'s `Equip: +N <Word>` shape, so it comes back as
	-- the "Unknown" sentinel, not as a proc word. Handling only the proc channel
	-- would have left the defect in place.
	--
	-- `rawget(stats, w) == nil` is what stops a stat the text parse ALREADY read
	-- from being claimed a second time: the text parse stays primary for every
	-- line it can read, and the API only fills what is missing. That promise
	-- only holds because `explain` now runs in the SECOND pass (see the
	-- deferred walk below): when this ran inline, an unplaced line AHEAD of
	-- the placed line for the same word claimed the read's value and the
	-- placed line added its own number on top — the stat counted twice, and
	-- which answer the pair got depended on the tooltip's line order
	-- (audit S2-01). Against the FINISHED text stats the check means what
	-- it says, in either order.
	--
	-- WHICH word claims the line: the one whose longest matching spelling
	-- is longest (lineNamesWord returns the length), so the more specific
	-- name wins — the ranged sentence is RangedAttackPower's, never
	-- AttackPower's. Ties keep the sorted `apiOrder` walk, so the choice
	-- cannot vary between runs.
	local function explain(line)
		if not api then return nil end
		-- A line that is suppressive BY DESIGN is never explained away.
		if type(Verdict.reconciliationSafe) == "function"
			and not Verdict.reconciliationSafe(line) then
			return nil
		end
		local low = line:lower()
		local bestWord, bestLen = nil, nil
		for _, w in ipairs(apiOrder) do
			if not apiUsed[w] and rawget(stats, w) == nil then
				local len = lineNamesWord(low, w)
				if len ~= nil and (bestLen == nil or len > bestLen) then
					bestWord, bestLen = w, len
				end
			end
		end
		return bestWord
	end
	local function fold(word)
		apiUsed[word] = true
		stats[word] = api[word]
	end
	-- THE SECOND PASS (audit S2-01). The main loop below CLASSIFIES every
	-- line and accumulates the text-placed stats, but it does not run
	-- `explain` inline: a line the text parse could not place is recorded
	-- here, in tooltip order, together with the fallback its channel owes
	-- it if no word claims it (a proc disclosure, a cosmetic set-aside, a
	-- suppression). The two Enchanted side-effects that name a line
	-- without placing it (the weapon-side suppression, the unparseable-
	-- payload set-aside) are recorded the same way, so every `unknown`
	-- and `ignored` effect still lands in the original line order. Only
	-- after the loop — against the FINISHED text stats — does the walk
	-- under the loop run `explain` over the recorded lines and fold the
	-- claims. An entry is { explain = line, fallback = fn } for a line
	-- the read may claim, or { act = fn } for an effect that is owed
	-- unconditionally. With `api` nil every claim fails and the
	-- fallbacks reproduce the pre-card parse exactly.
	local deferred = {}
	-- Is this side a WEAPON side? A weapon's tooltip always carries its
	-- parenthesised damage-per-second line; no armour side does. The
	-- Enchanted branch below needs the answer: the weapon comparator
	-- strips enchant lines before this parse ever sees them
	-- (weaponDisclosureLines) and discloses them itself, so an enchant
	-- line reaches that branch on a weapon side only when a caller
	-- re-parses the raw lines for display (statTable / ignoredLines) —
	-- where the branch's armour behaviour must not double-disclose what
	-- the weapon path already names.
	local sideIsWeapon = false
	for _, l in ipairs(lines) do
		if type(l) == "string"
			and deColour_(l:lower()):find("damage per second", 1, true) then
			sideIsWeapon = true
			break
		end
	end
	-- Name-line rule (gate C1): a real item tooltip's position 1 is the item
	-- NAME — free text no content pattern can enumerate, and a chest's name
	-- may itself start with "Chest "+material. A name-shape is a letter-first
	-- line ("Trailblazer Vest", "Chest of Frost Mail"); a stat-shape always
	-- leads with a sign or digit, so it still classifies normally even at
	-- position 1 (bare-list comparator tests keep their first stat). The
	-- "Unknown" sentinel is ours, never a real line.
	for i, line in ipairs(lines) do
		local isNameShape = nonblank(line) and i == 1
			and line:match("^%s*[%a]") ~= nil
			and line ~= "Unknown"
		if carveLo ~= nil and i >= carveLo and i <= carveHi then
			-- Inactive-set carve-out (see the ruling above): the lines of a
			-- qualified set block are inert chrome — disclosed as ignored,
			-- never classified and never a suppression.
			-- Phase 2B: EXCEPT a crossing tier the plan PRICED. Its stats
			-- were folded into this side's table by pairStatTables, so it is
			-- not a skipped line — disclosing it as ignored would contradict
			-- the arithmetic the same line now appears in. (A named-not-priced
			-- crossing tier is NOT in `priced` and stays disclosed here.)
			local isPricedTier = type(carveOut) == "table"
				and type(carveOut.priced) == "table"
				and carveOut.priced[tierLineKey(line) or ""] == true
			if nonblank(line) and not isPricedTier then ignored[#ignored + 1] = line end
		elseif isNameShape then
			-- The name line: exempt, never a suppression.
		else
			local num, word, kind, also = parseLine_(line)
			if word == "Enchanted" then
				-- Anchant line on the WORN side (t_ea70928d): fold BOTH halves
				-- of the enchant payload into this side's stats — the bonus is
				-- additive to base (an enchant budget is not part of the item
				-- budget). The CANDIDATE side still drops the line (unchanged,
				-- non-suppressive): counting the candidate's own enchant would
				-- only understate it, and the evidence base is n=1 (AC-C).
				if side == "worn" then
					local encStats = parseEnchantPayload(line)
					if encStats == nil and sideIsWeapon then
						-- A WEAPON side (see sideIsWeapon above): the
						-- weapon path strips and discloses this line
						-- itself, so this branch keeps the pre-fix
						-- behaviour byte-for-byte — the suppression the
						-- statTable note reports and the comparator
						-- never sees (its parse had the line stripped).
						-- Case-insensitive: the capture ships "Enchanted:"
						-- (cap E); parseLine_ already matched it via a
						-- lower-cased form, so this must too, or the
						-- payload match returns nil and the reason string
						-- concatenates against it below (AC-J crash).
						local payload = line:match("^%s*[eE]nchanted%s*:%s*(.+)$")
						local dLine, dPayload = line, payload
						deferred[#deferred + 1] = { act = function()
							unknown = unknown
								or ("Enchanted: " .. (dPayload or dLine))
						end }
					elseif encStats == nil then
						-- A payload outside the fold grammar (Dec 1,
						-- 2026 — the owner's own gloves: "Enchanted:
						-- Attack Power +4 and Armor +16", an armor kit
						-- whose stat name is two words; also number-first
						-- kit wordings, 3+-part payloads and no-number
						-- enchants). The owner's ruling (Nov 15, 2026):
						-- an enchant is NEVER a blocker and is never
						-- priced — it is disclosed, naming its side, the
						-- treatment the weapon path gives every
						-- Enchanted: line. So the line is set aside into
						-- `ignored`, the disclosure this parse hands
						-- back, and the pair is judged on base stats.
						-- AC-J's honesty is preserved: NO part of the
						-- payload folds (no partial parse) — a kit the
						-- grammar cannot read contributes nothing; it
						-- does not refuse. A genuinely unreadable
						-- NON-enchant line still suppresses, unchanged.
						local dLine = line
						deferred[#deferred + 1] = { act = function()
							ignored[#ignored + 1] = dLine
						end }
					else
						local bonus = wornEnchantBonus[stats] or {}
						for w, v in pairs(encStats) do
							stats[w] = (stats[w] or 0) + v
							bonus[w] = (bonus[w] or 0) + v
						end
						wornEnchantBonus[stats] = bonus
					end
				end
				-- side ~= "worn": the enchant line is dropped (not counted,
				-- not suppressed) — the AC-C candidate behaviour.
			elseif type(word) == "string" then
				if word:match("^Equip:") then
					-- Reconciliation: a proc line the client's own stat read can
					-- name is not a proc — it is a stat we could not phrase.
					-- Deferred to the second pass (see `deferred` above): the
					-- claim is judged against the finished text stats, so a
					-- placed line later in the tooltip wins over this line's
					-- claim in either line order.
					local dWord = word
					deferred[#deferred + 1] = { explain = line,
						fallback = function()
							procWord = procWord or dWord
						end }
				elseif KNOWN[word] then
					-- Accumulate (t_ea70928d): the worn side merges a folded enchant
					-- bonus into the same stat word (armor: 55 base + 8 enchant).
					stats[word] = (stats[word] or 0) + num
					-- Card t_8575389a: ONE line, TWO stats. The combined
					-- healing+damage sentence hands its second half back in
					-- `also`; fold it through this same accumulator so the
					-- second number is read exactly like the first — no second
					-- parser, no second code path. The clause that produces
					-- `also` is fixed (Healing + SpellDamage) and KNOWN gates
					-- both halves, so an unknown word could not be smuggled in
					-- even if a future clause returned one.
					if type(also) == "table" then
						for w, v in pairs(also) do
							if KNOWN[w] and type(v) == "number" then
								stats[w] = (stats[w] or 0) + v
							end
						end
					end
				else
					-- An Unknown word (or the "Unknown" sentinel for an
					-- unplaceable line): keep the raw line for the reason
					-- string where we have one — UNLESS the client's own stat
					-- read explains it (the owner's helm line arrives HERE, not
					-- through the proc channel: "Equip: Increases damage and
					-- healing … 11." matches no `Equip: +N <Word>` shape).
					-- Deferred to the second pass (see `deferred` above);
					-- the fallback below is the channel's own behaviour,
					-- unchanged, when no word claims the line.
					local dLine, dWord, dKind = line, word, kind
					if dKind == "named" then
						-- NAMED-NOT-PRICED (the status-resist sentence
						-- family): the parser's own grammar understood
						-- the sentence and it carries no priced stat, so
						-- it is set aside with the cosmetic lines and
						-- DISCLOSED — never a suppression. It skips
						-- `explain` on purpose: the sentence contains
						-- "hit", and the client's read must never claim
						-- the line as the Hit stat.
						deferred[#deferred + 1] = { act = function()
							ignored[#ignored + 1] = dLine
						end }
					else
						deferred[#deferred + 1] = { explain = dLine,
							fallback = function()
							if dKind == "cosmetic" then
							-- Card t_b7a9e7a5: THE LIVE PATH for an unplaceable
							-- line. parseLine_ returns its sentinel as a WORD
							-- ("Unknown"), so an unplaceable line arrives HERE
							-- (the `type(word) == "string"` channel) rather
							-- than at the tail below — verified by instrumenting
							-- the tail to throw and finding no fixture reaches
							-- it. Without this arm the cosmetic line would still
							-- suppress through `unknown` and the rule would be
							-- dead for exactly the lines it exists for.
							ignored[#ignored + 1] = dLine
						elseif dWord == "Unknown"
							and useLineIsFlavour(dLine) then
							-- (v0.3.64) A "Use:" line with NO stat payload —
							-- the Roogug trinket; see useLineIsFlavour above.
							-- It reached the unknown bucket only because its
							-- flavour text carries digits; it is set aside
							-- with the cosmetic lines instead: disclosed in
							-- the partial-read note, nothing folded, and —
							-- the point of the card — the pool floor's
							-- attribution coverage no longer refuses a
							-- snapshot over activated prose. A "Use:" line
							-- that DOES carry a payload never reaches this
							-- arm: the predicate is false for it and it
							-- suppresses below, unchanged.
							ignored[#ignored + 1] = dLine
						else
							unknown = unknown
								or (dWord == "Unknown" and dLine or dWord)
						end
					end }
					end
				end
			elseif kind == "structural" then
				-- Legitimate tooltip chrome (durability, requires-level,
				-- sell price, type line): ignorable, NOT a suppression
				-- (gate C1).
			elseif nonblank(line) then
				-- A non-blank line we could not place. Card t_b7a9e7a5
				-- splits this tail in two, and ORDER MATTERS:
				--
				--   1. The client's own stat read may EXPLAIN it (card
				--      t_548f0341, AC-C). This is the ONE place the API
				--      widens what is readable, and it is reachable only
				--      for a line the text parser already failed. It runs
				--      FIRST so a number-bearing line the API can name
				--      (the owner's own helm sentence) is FOLDED rather
				--      than disclosed as skipped — an explained line is
				--      understood, not ignored.
				--   2. Otherwise: a line with NO number is cosmetic —
				--      ignored, and recorded so the caller can disclose a
				--      partial read. A line WITH a number still suppresses
				--      (a stat we may have mis-read), unchanged.
				--
				-- REACHABILITY, measured rather than assumed: today this
				-- tail is NOT reached for an unplaceable line, because
				-- parseLine_ returns the sentinel as its WORD ("Unknown"),
				-- so control goes to the `type(word) == "string"` channel
				-- above. Instrumenting this branch to throw and running the
				-- whole suite leaves every test green — i.e. zero fixtures
				-- reach it. It is kept correct anyway: it is the branch that
				-- the day parseLine_ starts returning a bare `nil, nil` for
				-- an unplaceable line, and leaving the old suppress-everything
				-- body there would silently re-introduce this card's defect.
				local dLine, dKind = line, kind
				deferred[#deferred + 1] = { explain = dLine,
					fallback = function()
						if dKind == "cosmetic" or dKind == "named" then
							ignored[#ignored + 1] = dLine
						else
							unknown = unknown or dLine
						end
					end }
			end
		end
	end
	-- ── THE SECOND PASS: EXPLAIN THE UNPLACED LINES (audit S2-01) ──────────
	-- The text stats are FINISHED now, so `explain`'s "not already
	-- captured" test covers every placed line in the tooltip, wherever it
	-- sat: a word the text parse read cannot be claimed a second time,
	-- and a word it did not read is claimed exactly as before. The
	-- recorded order is the tooltip's own, so competing unplaced lines
	-- claim in line order and the first-wins `unknown`/`procWord`
	-- effects land on the same line they land on today. An unclaimed
	-- line runs its channel's fallback, byte-for-byte the behaviour the
	-- inline shape had.
	for _, d in ipairs(deferred) do
		if d.act then
			d.act()
		else
			local claimed = explain(d.explain)
			if claimed ~= nil then
				fold(claimed)
			else
				d.fallback()
			end
		end
	end
	-- ── FOLD THE UNCONFIRMED WORDS NO LINE NAMED (card t_e894c90f) ───────────
	-- THE DEFECT, measured: everything above folds an apiStats word into a side
	-- only when a LINE names it (`explain` -> `fold`). A word the client's read
	-- carries and no tooltip line mentions was therefore never folded, never
	-- suppressed, never reported — it was ABSENT from the pair, and the pair
	-- decided on the words that survived. On the card's own shape (both sides
	-- "+5 Stamina", candidate's client read Dodge 6, worn's Dodge 12, no naming
	-- line) that read NOT_UPGRADE "equal": two measurably different unmeasured
	-- ratings silently excluded. With a priced word in the same position the
	-- pair could read UPGRADE over a stat the item does not have.
	--
	-- THE RULING (the reviewer, owner-delegated, 2026-10-20): OPTION A — fold ONLY the
	-- words in UNCONFIRMED_UNITS that no line named, HERE at the parse boundary.
	-- Final. Option B (fold every verified apiStats word) was rejected — it moved
	-- 30 of 120 sweep rows for nothing this does not buy; C and as-is were
	-- rejected because they leave a confident wrong answer in place.
	--
	-- WHY THE FOLD IS THE WHOLE FIX, and why it is at the BOTTOM of the parse and
	-- not in the comparator: a folded word lands in `stats` exactly where a
	-- naming line's word lands, so the EXISTING gates see it with no second copy
	-- of the rule anywhere — gate 5b/8b (Verdict.unpricedWord) closes a pair on
	-- an UNCONFIRMED_UNITS word by PRESENCE, naming it in the module's own
	-- vocabulary. Dodge and Parry are presence-rule words (the difference-only
	-- set is empty since t_9d3273cb), so this closes on their presence on either
	-- side, equal values included. That bluntness is the ruling's, and it is
	-- disclosed rather than discovered: moving them to UNCONFIRMED_DIFFERENCE_ONLY
	-- would change TEXT behaviour too and is a separate ruling, not this card.
	--
	-- WHAT IT MUST NOT DO (the ruling's explicit bound): do not widen it to
	-- priced words, do not touch Weights.lua, do not change a weight, and do not
	-- fold a word a line DID name — a priced word's naming line is read by the
	-- loop above and stays the primary path, and an unconfirmed word's naming
	-- line is already claimed by `explain` (API_WORD_TEXT carries "dodge" and
	-- "parry"), so `apiUsed[w]`/`rawget(stats, w)` are already set for it.
	--
	-- `type(rawget(api, w)) == "number"` is the same fail-closed bar as everywhere
	-- else in this module: a non-number is not a value and is not folded. The
	-- sorted order is for a repeatable choice when more than one unconfirmed
	-- word is unnamed (pairs() is unordered), the same discipline as `apiOrder`.
	if api then
		local unconfirmed = rawget(Verdict, "UNCONFIRMED_UNITS")
		if type(unconfirmed) == "table" then
			local pending = {}
			for w, flagged in pairs(unconfirmed) do
				if flagged == true and not apiUsed[w] and rawget(stats, w) == nil
					and type(rawget(api, w)) == "number" then
					pending[#pending + 1] = w
				end
			end
			table.sort(pending)
			for i = 1, #pending do fold(pending[i]) end
		end
	end
	-- A wand's parenthesised "damage per second" line parses as WeaponDps.
	-- Caster packs price WandDps, and a melee WeaponDps weight must not
	-- score a wand, so remap after the type line has been seen.
	local isWand = false
	for _, line in ipairs(lines) do
		if type(line) == "string" then
			local low = deColour_(line:lower()):gsub("^%s+", ""):gsub("%s+$", "")
			if low == "wand" or low:match("^ranged%s+wand$") then
				isWand = true
				break
			end
		end
	end
	if isWand and type(stats.WeaponDps) == "number" then
		stats.WandDps = (stats.WandDps or 0) + stats.WeaponDps
		stats.WeaponDps = nil
	end
	-- A percent Expertise reading is the sourced unit. When the same item
	-- also carries ITEM_MOD_EXPERTISE_RATING (or a short "+N Expertise"
	-- rating line), keep the percent only so the two units are not mixed
	-- on one side.
	if type(stats.Expertise) == "number" then
		stats.ExpertiseRating = nil
	end
	return stats, procWord, unknown, ignored, foreign
end

-- ── Phase 2B: the pair's stat tables, once, for every consumer ───────────────
-- Runs setBlockPlan + parseSide per side + the crossing-tier fold in ONE place
-- so the verdict, the disclosure and the tooltip arithmetic cannot disagree
-- about what a set item's stats are. Phase 2A did not need this (nothing was
-- folded); Phase 2B does, or the tooltip numbers contradict the verdict.
--
-- The fold is the owner-ruled shape: a GAINED tier adds into candStats, a LOST
-- tier adds into eqStats — never a subtraction from candStats. Every stat stays
-- non-negative for dominance / weightedTotal / poolFloor; the lost bonus is
-- added AFTER parseSide, so it stays out of wornEnchantBonus and the
-- enchant-forgiveness rule can never wave a lost set tier off.
--
-- `noSetFold` (OPTIONAL, internal): the set-bonus ablation's "without the
-- delta" arm. The plan is still returned (and the carved block still excludes
-- the priced tier line from `ignored`), but no stat is folded.
--
-- Returns: candStats, eqStats, plan, candProc, candUnknown, eqProc, eqUnknown.
-- `apiSideResolve` is declared below (the refusal-wording section); forward
-- declared here so the pair reader can resolve the api read the same way.
local apiSideResolve
function Verdict.pairStatTables(candLines, wornLines, apiBySide, noSetFold)
	local api = type(apiBySide) == "table" and apiBySide or nil
	local plan = Verdict.setBlockPlan(candLines, wornLines)
	local candCarve, wornCarve = nil, nil
	if plan ~= nil and plan.allowed then
		candCarve = sideDescriptor(plan.cand, "candidate", plan)
		wornCarve = sideDescriptor(plan.worn, "worn", plan)
	end
	local candWords = apiSideResolve(api and rawget(api, "candidate"))
	local wornWords = apiSideResolve(api and rawget(api, "worn"))
	local candStats, candProc, candUnknown =
		parseSide(candLines, "candidate", candWords, candCarve)
	local eqStats, eqProc, eqUnknown =
		parseSide(wornLines, "worn", wornWords, wornCarve)
	if plan ~= nil and plan.allowed and noSetFold ~= true
		and type(plan.pricedTiers) == "table" then
		for _, p in ipairs(plan.pricedTiers) do
			local target = (p.direction == "gained") and candStats or eqStats
			if type(target) == "table" and type(p.stats) == "table" then
				for w, v in pairs(p.stats) do
					if type(v) == "number" then
						target[w] = (target[w] or 0) + v
					end
				end
			end
		end
	end
	return candStats, eqStats, plan, candProc, candUnknown, eqProc, eqUnknown
end

-- Proof Inspector (Stage 1, Seam A): parse-and-snapshot helper that captures
-- the same pair stat tables + set plan without altering verdict math, and
-- exposes a fresh shallow copy of `wornEnchantBonus[eqStats]` so callers can
-- never mutate the internal weak table.
function Verdict.parsePairSnapshot(candLines, wornLines, apiBySide)
	local candStats, eqStats, plan, candProc, candUnknown, eqProc, eqUnknown =
		Verdict.pairStatTables(candLines, wornLines, apiBySide, false)
	local rawWornEnchant = type(eqStats) == "table" and rawget(wornEnchantBonus, eqStats) or nil
	local wornEnchant = nil
	if type(rawWornEnchant) == "table" and next(rawWornEnchant) ~= nil then
		wornEnchant = {}
		for k, v in pairs(rawWornEnchant) do
			wornEnchant[k] = v
		end
	end
	return {
		candStats = candStats,
		eqStats = eqStats,
		plan = plan,
		wornEnchant = wornEnchant,
		candProc = candProc,
		candUnknown = candUnknown,
		eqProc = eqProc,
		eqUnknown = eqUnknown,
	}
end

-- ── Phase 2B: the set-bonus disclosure record ───────────────────────────────
-- One record for the priced crossing tiers of a pair (nil when none priced —
-- a zero-delta pair, a named-not-priced-only crossing, or a refused plan, so
-- every non-set and every zero-delta output is byte-identical).
--
--   setName    — the header's own spelling ("Rotmender's Raiment")
--   direction  — "gained" | "lost" (uniform: a pair is candidate-only or
--                worn-only, and both kinds of crossing move the same way)
--   tier       — the HIGHEST priced crossing tier k (the tier the headline
--                clause names; `tiers` carries every one of them)
--   fromCount, toCount — the equipped-piece transition (1 -> 2, 2 -> 1 …)
--   stats      — the signed delta, candidate's side: +10 = gained,
--                -10 = lost. THIS is what the arithmetic tag prints.
--   statText   — that delta in player words ("-10 Int")
--   tiers      — array of { tier, line, stats, statText }, one per priced tier
--   tipped     — set by Verdict.evaluate: did the ablation change the verdict?
--   baseVerdict — the verdict without the delta (nil when the ablation failed)
function Verdict.setBonusRecord(plan)
	if type(plan) ~= "table" or plan.allowed ~= true then return nil end
	local priced = plan.pricedTiers
	if type(priced) ~= "table" or #priced == 0 then return nil end
	local direction = priced[1].direction
	if direction ~= "lost" and direction ~= "gained" then return nil end
	local sign = (direction == "lost") and -1 or 1
	local function textOf(stats)
		local words = {}
		for w in pairs(stats) do words[#words + 1] = w end
		table.sort(words)
		local bits = {}
		for _, w in ipairs(words) do
			bits[#bits + 1] = Verdict.numText(stats[w]) .. " " .. Verdict.statLabel(w)
		end
		return table.concat(bits, ", ")
	end
	local stats, tiers, topTier = {}, {}, nil
	for _, p in ipairs(priced) do
		local tierStats = {}
		for w, v in pairs(p.stats or {}) do
			if type(v) == "number" then
				tierStats[w] = sign * v
				stats[w] = (stats[w] or 0) + sign * v
			end
		end
		tiers[#tiers + 1] = {
			tier = p.k, line = p.line, stats = tierStats, statText = textOf(tierStats),
		}
		if topTier == nil or p.k > topTier then topTier = p.k end
		-- A tier whose body priced to no number at all cannot be disclosed as a
		-- priced delta; the record would claim a stat the tooltip never printed.
		if next(tierStats) == nil then return nil end
	end
	if topTier == nil or next(stats) == nil then return nil end
	return {
		setName = plan.displayName or plan.name,
		direction = direction,
		tier = topTier,
		fromCount = plan.pre,
		toCount = plan.post,
		stats = stats,
		statText = textOf(stats),
		tiers = tiers,
	}
end

-- "(3)" for one priced tier, "(2), (3)" for several — the same list the tag
-- and the clause name.
local function setBonusTierText(record)
	local out = {}
	for _, t in ipairs(record.tiers or {}) do
		out[#out + 1] = "(" .. tostring(t.tier) .. ")"
	end
	if #out == 0 then return "(" .. tostring(record.tier) .. ")" end
	return table.concat(out, ", ")
end

-- The compact tag the detail arithmetic line carries whenever priced set stats
-- are present: " (incl. -10 Int from (3) Set)". "" on every other pair, so a
-- non-set or zero-delta tooltip is byte-identical. Accepts a plan OR a record.
function Verdict.setBonusTag(recordOrPlan)
	local record = recordOrPlan
	if type(record) == "table" and type(record.pricedTiers) == "table" then
		record = Verdict.setBonusRecord(record)
	end
	if type(record) ~= "table" or type(record.statText) ~= "string"
		or record.statText == "" then
		return ""
	end
	return " (incl. " .. record.statText .. " from "
		.. setBonusTierText(record) .. " Set)"
end

-- The headline clause a tipped set bonus adds to the verdict reason:
-- " — breaks (3) Rotmender's Raiment (-10 Int)" (the worn item loses a tier)
-- " — completes (3) Violet Sorcerer's Vestments (+10 Int)" (the candidate
-- activates one). "" unless the record is tipped.
function Verdict.setBonusClause(record)
	if type(record) ~= "table" or record.tipped ~= true then return "" end
	local verb = (record.direction == "lost") and "breaks" or "completes"
	return " — " .. verb .. " " .. setBonusTierText(record) .. " "
		.. tostring(record.setName) .. " (" .. tostring(record.statText) .. ")"
end

-- True while the set-bonus ablation's "without the delta" re-run of evaluate is
-- in flight: the re-run prices the pair's own lines only, and cannot recurse.
local setBonusAblating = false

-- Compare two sides along an ordered list of stat names.
--   "wins"     — the candidate is strictly better at the first differing stat
--   "loses"    — the candidate is strictly worse  at the first differing stat
--   "equal"    — every shared stat is exactly equal
-- A missing stat (word not in the table) is treated as 0 for purposes of the
-- ordering — the item simply doesn't have that stat.
local orderedCompare = function(candidate, equipped, order)
	for _, word in ipairs(order) do
		local c = candidate[word] or 0
		local e = equipped[word]  or 0
		if c > e then return "wins"  end
		if c < e then return "loses" end
	end
	return "equal"
end

-- PLAYER WORDS, NEVER THE INTERNAL TOKEN (card t_b91b29f9, item 7). A reason
-- is read on screen, so the stat it names must be spelled the way the player
-- reads it on the item. Most words already are (Strength, Armor, SpellPower);
-- the one below is a token DD-1 introduced and is NOT a player's spelling, so
-- a feral trade-off read "better on FeralAttackPower".
-- Only those are mapped: routing every word through STAT_LABEL would print
-- "better on Str" and change wording nobody asked to change. ONE map, read by
-- both the ordinal reasons and the weighted layer's gain/loss clause.
-- (Card t_9d3273cb retires the two spell entries with the two spell words;
-- "Hit" and "Crit" are already a player's spelling.)
local REASON_WORD = {
	FeralAttackPower = "Feral AP",
	-- card t_4e1e1b1d (DD-2): the six school tokens are not a player's
	-- spelling either ("better on FirePower"). Two words, the way a player
	-- says it. Healing is already a word a player reads on the item, so it is
	-- deliberately NOT mapped here (the DD-1 note above: map only the tokens
	-- that are not a player's spelling).
	HolyPower   = "Holy Power",
	FirePower   = "Fire Power",
	FrostPower  = "Frost Power",
	ShadowPower = "Shadow Power",
	NaturePower = "Nature Power",
	ArcanePower = "Arcane Power",
	-- The resistance tokens are not a player's spelling either, and the
	-- scoped AC-C gate's disclosure (v0.3.61) names the stat it ignored
	-- in the player's words: "ignored: Fire Resistance, not verified".
	HolyResistance   = "Holy Resistance",
	FireResistance   = "Fire Resistance",
	NatureResistance = "Nature Resistance",
	FrostResistance  = "Frost Resistance",
	ShadowResistance = "Shadow Resistance",
	ArcaneResistance = "Arcane Resistance",
	-- card t_8575389a: the damage half's token is not a player's spelling
	-- either — the item says "damage done by … for all magical spells and
	-- effects", and a player says "spell damage".
	SpellDamage = "Spell Damage",
}

local function playerWord(statWord)
	if type(statWord) ~= "string" then return statWord end
	return REASON_WORD[statWord] or statWord
end

-- The vocabulary, published. The reason builders above are its only shipped
-- consumers; it is exposed so a test can pin what a PLAYER will read (card
-- t_b91b29f9, item 7) without grepping source — the alternative was a test that
-- re-implements the map and therefore proves nothing about the shipped path.
Verdict.playerWord = playerWord

local function winReason(statWord)
	return "upgrade: better on " .. (playerWord(statWord) or "a role stat")
end

-- The MIRROR of winReason, for the DOWNWARD call (card t_4590ab7e, item 1).
-- One vocabulary, not two: the ordinal NOT_UPGRADE reason already words a loss
-- as "worse on <stat> than what's equipped", so the weighted loss is worded with
-- exactly that string rather than with a new one. `nil` statWord keeps the same
-- "a role stat" fallback winReason uses, so neither direction can print a nil.
local function loseReason(statWord)
	return "worse on " .. (playerWord(statWord) or "a role stat") .. " than what's equipped"
end

-- Tank path (card t_89440dfa): the third verdict. A pair that is better on some
-- stats and worse on others gets its own verdict and its own non-green mark —
-- neither the arrow (a confident yes) nor silence (a confident no).
--
-- ⚠ THE LITERAL. The card, the marker plumbing and the tooltip all reference one
-- word. Spell it ONCE here and read it everywhere through Verdict.TRADE_OFF, so
-- the comparator's return value cannot drift from the string the UI tests.
local TRADE_OFF = "TRADE_OFF"
Verdict.TRADE_OFF = TRADE_OFF

-- The trade-off reason lives with the ORDERED VERDICT below (card t_0bf5c207),
-- because it needs the pack's priced words as well as the order: the sentence
-- names BOTH SIDES of the trade in the order's own ranking, and the priced words
-- are declared further down this file. The old first-diff-only sentence is gone
-- with the dominance read it served: it named the loss and never the stat that
-- paid for it (the Ret belt read "(Strength absent vs 10)" with the crit that
-- bought the trade nowhere in the sentence).

-- ═══════════════════════════════════════════════════════════════════════════
-- (card t_984bc8ac) THE WEIGHTED RESOLUTION LAYER — the owner's supersede.
--
-- RULED 2026-10-04 (the Tier C note below, and the old gate-9 comment): "Read
-- the numbers. Order by prose. No stat weight anywhere." SUPERSEDED
-- 2026-10-13 by the owner: "Supersede. Ship card 2 to your spec." The history
-- is kept, not deleted — the ruled text is still quoted below.
--
-- WHAT IT IS, and the three properties that make it safe:
--   1. ADDITIVE. It runs ONLY where the ordinal dominance test returned
--      "trade-off" (gate 9). A dominant candidate is UPGRADE and a dominated
--      one NOT_UPGRADE with or without a weight; the Armor/Block tiebreak, the
--      lower-armor material rule (allow()) and every suppression gate (5, 8)
--      keep firing exactly as before, and BEFORE this layer.
--   2. FAIL-SAFE. No table, no table for this class/spec, a table that does
--      not validate, a non-number threshold, or a weighted total that is not
--      clearly positive -> nil, and the caller returns TODAY'S EXACT
--      TRADE_OFF. Weights never widen a verdict on absent data.
--   3. DISCLOSED. A resolved verdict still names the deciding stat in the same
--      player words the ordinal path used ("upgrade: better on Armor") and
--      ALSO names the loss the weights accepted. No bare number, no internal
--      token, no silent trade-off.
--
-- THE ONE ENVIRONMENT READ IN THIS MODULE (see the file header): the table is
-- Weights.lua's StatForge.Weights. It is probed at CALL time and never cached,
-- so a test VM can install, replace or delete it between two calls — which is
-- how the fail-safes above are proven rather than argued.

-- The weighted vocabulary: the stat words this addon can read off a tooltip,
-- in a FIXED order. The order is load-bearing: it is the deterministic tie-break
-- for which stat is named as the decider when two contribute equally.
--
-- SPOW (card t_b7cd07e1 — the owner's ruling "Spell power gets a weight from the
-- packs"). The word is "SpellPower", the SAME word parseLine_ already produces
-- for the classic sentence (Verdict KNOWN, the ITEM_MOD_SPELL_POWER mapping) —
-- the schema reads the parsed table by that word, so the parser does not change.
-- Appending last keeps every existing tie-break naming byte-identical: SPOW loses
-- a naming tie to every word before it, and no pair in the suite names a tie
-- between SPOW and another word, so the ordinal wording is unchanged everywhere.
--
-- The ten words card t_795eee9e added — HIT, CRIT, AP, RAP, MP5, HP5, DEF,
-- DODGE, PARRY, WDN — the rest of the vocabulary the cited packs price
-- (hitRating, critRating, attackPower, rangedAttackPower, mp5, hp5,
-- defenseRating, dodgeRating, parryRating, weaponDps). They sit BEFORE SPOW,
-- for the same non-vacuity reason as SPOW's own position: the companion
-- weights_scoring-nonvacuity.js anchors its break on the SPOW line landing
-- directly above a table's `source` line, so a new row must not come between
-- them. And they sit AFTER Block: every pre-card tie-break names one of the
-- seven words Strength, Agility, Stamina, Intellect, Spirit, Armor, Block,
-- so inserting new words after those cannot change which word a pre-card
-- pair names — the ordinal wording of every old pair is untouched, and the
-- new words only ever name a pair that carries them. (A7(c) inserts BARM
-- immediately after ARMOR and BLC immediately after BLOCK: both new keys are
-- held out of every tie-break and decision channel by WEIGHT_SCHEMA_ONLY,
-- and no pre-existing key changes its position relative to another, so the
-- named words above keep the tie-breaks they had.)
-- The word card t_3cdbb70a (DD-1) adds — FAP — also sits BEFORE SPOW and
-- AFTER WDN, for the same two reasons: the non-vacuity anchor on the SPOW
-- line, and "a pre-card pair's naming tie is untouched" (the new row comes
-- after every word a pre-card pair could carry).
--
-- ── CARD t_9d3273cb: THE SPELL HALVES RETIRE — ONE HIT, ONE CRIT ─────────────
-- DD-1 added two further keys here, the spell spellings of the same two pack
-- numbers, and this card removes them. THE FACT is the client's own recap,
-- read verbatim:
--
--   "Spell, melee, and ranged hit chance are combined, as are spell, melee,
--    and ranged critical chance."
--
-- A spell-hit item and a melee-hit item therefore carry ONE stat, and one stat
-- has one price. Two keys meant one item could be priced twice over: a caster's
-- +14 crit rating item priced 0.6 x 14 = 8.4 through the spell key and 0 through
-- the crit key, purely because the client printed the spell spelling of the
-- stat's key. That is not a judgement the weights are entitled to make — the
-- packs price hitRating and critRating once per spec, and every table now
-- carries that one number on HIT and CRIT.
--
-- WHAT THIS MOVES, named rather than left to be discovered: on every CASTER
-- table (spell / healer / damager) HIT and CRIT take the numbers the two spell
-- keys used to carry; on every MELEE / TANK table nothing changes, because the
-- numbers were already there. Two consequences follow, and both are pinned by
-- ChestAdvisor/tests/t_9d3273cb.js: a caster's MELEE-hit item now PRICES at his
-- own hit weight instead of being refused by a zero at HIT, and a warrior's
-- SPELL-hit item prices at his hit weight instead of being refused. Those
-- refusals were the split's whole purpose, and the recap is why they were never
-- the right answer.
--
-- THE ORDER WHERE IT MATTERS IS UNCHANGED: "Hit" and "Crit" keep the exact
-- positions they already held, so every pre-card tie-break names the word it
-- named before and no ordinal verdict moves for a NAMING reason. A pair that
-- moves moves because a number now prices where a zero used to, which is what
-- docs/t_9d3273cb-changed-verdicts.txt measures row by row.
local WEIGHT_KEYS = { "STR", "AGI", "STA", "INT", "SPI", "ARMOR", "BARM",
                      "BLOCK", "BLC",
                      "HIT", "CRIT", "AP", "RAP", "MP5", "HP5",
                      "DEF", "DODGE", "PARRY", "WDN", "FAP",
                      -- card t_4e1e1b1d (DD-2): healing power, and one key per
                      -- school of spell damage. They sit BEFORE SPOW so the
                      -- key that has anchored the non-vacuity breaks since
                      -- card t_b7cd07e1 (SPOW last) keeps that position.
                      "HEAL", "SPHOLY", "SPFIRE", "SPFROST",
                      "SPSHADOW", "SPNATURE", "SPARCANE",
                      "SPOW" }
-- The same set, as a lookup, for the two validators that must answer "is this
-- one of the words above?" — derived from the list so the two cannot disagree.
local WEIGHT_KEY_SET = {}
for _, k in ipairs(WEIGHT_KEYS) do WEIGHT_KEY_SET[k] = true end
-- Card t_ee6dec52: the word list is PUBLIC (GearAPI.GetStatKeys hands out
-- copies of it for a settings / other-addon display). The live table stays this
-- file's own — the alias is the same table, so nothing here changes what a
-- verdict sees; GetStatKeys never returns the alias itself, only a copy.
Verdict.WEIGHT_KEYS = WEIGHT_KEYS
local WEIGHT_WORD = {
	STR = "Strength", AGI = "Agility", STA = "Stamina", INT = "Intellect",
	SPI = "Spirit", ARMOR = "Armor", BARM = "BonusArmor",
	BLOCK = "Block", BLC = "BlockChance",
	HIT = "Hit", CRIT = "Crit", AP = "AttackPower", RAP = "RangedAttackPower",
	MP5 = "MP5", HP5 = "HP5", DEF = "Defense", DODGE = "Dodge",
	PARRY = "Parry", WDN = "WeaponDps",
	-- card t_3cdbb70a (DD-1): feral-only attack power (see ITEM_STAT_KEYS for
	-- why it is its own word). The two spell words are gone with their two keys
	-- — card t_9d3273cb, see the retirement note above.
	FAP = "FeralAttackPower",
	-- card t_4e1e1b1d (DD-2): healing power and the six schools. One word each,
	-- never folded into SpellPower: a healer's Healing and a mage's FirePower
	-- are different claims about different items, and folding them would price
	-- a Fire item off a Holy priest's pack.
	HEAL = "Healing",
	SPHOLY = "HolyPower", SPFIRE = "FirePower", SPFROST = "FrostPower",
	SPSHADOW = "ShadowPower", SPNATURE = "NaturePower", SPARCANE = "ArcanePower",
	SPOW = "SpellPower",
}
-- The reverse of WEIGHT_WORD, derived from it so the two cannot disagree,
-- plus the ONE word the weights schema still spells differently: SpellDamage
-- is priced by the SPOW key (the combined spell-line fold — deliberate, and
-- kept by A7(c) as the one word left folded). A7(c) retired the two M11a
-- overrides: BlockChance -> BLOCK and BonusArmor -> ARMOR. Those two words
-- have their own keys now (BLC, BARM), so the derived loop above yields
-- BlockChance -> BLC and BonusArmor -> BARM with no entry here.
-- A word with no entry here has no key in the schema — Haste, Expertise,
-- Spell Penetration, Weapon Skill — and is priced 0 by every table; the two
-- words A7(c) covers are no longer in that class (a table that omits BARM or
-- BLC is refused whole by weightsFor, never priced 0). The reverse tier's
-- floored sum (see orderVerdict) reads weights through this map and through
-- Verdict.weightsFor, the one place the numeric table is resolved, so the
-- tier can never price by a second ladder.
local WEIGHT_KEY_FOR_WORD = {}
for key, word in pairs(WEIGHT_WORD) do WEIGHT_KEY_FOR_WORD[word] = key end
WEIGHT_KEY_FOR_WORD.SpellDamage = "SPOW"

-- ── Phase 2B: pricing ONE set-bonus tier line ───────────────────────────────
-- The tier line is "(k) Set: <body>" (or a bare "Set: <body>"). <body> is the
-- tooltip's own sentence, lower-cased, without the tier prefix.
--
-- WHY THE RETRY: several stat grammars anchor on "^equip:" while a set bonus
-- prints its body without the prefix ("+10 Intellect", "Increases healing done
-- by up to 30."), so a body that reads as nothing on its own is re-read once as
-- "Equip: <body>". The retry is deliberately narrow — only when the body has
-- no equip:/use:/set: prefix of its own, so a proc or activated sentence is
-- never re-framed into something it is not.
--
-- Returns { kind = "priced"|"named"|"effect", line, body, stats, word }:
--   priced — the body reads as a KNOWN stat word that WEIGHT_KEY_FOR_WORD can
--            key (so some table prices it); `stats` is the word->number map
--            the read produced, `also` halves included.
--   named  — the body names something the engine recognises and cannot price:
--            a KNOWN word with no weight key (a resistance, a profession,
--            Haste, Expertise …) or parseLine_'s "named" sentence kind.
--   effect — a proc token ("Equip:X"), an activated sentence, structural
--            chrome or an unplaceable body: nothing priceable was named.
priceSetTier = function(line)
	-- The body keeps the tooltip's own casing: parseLine_ returns the stat
	-- word as the line spelled it ("Intellect"), and KNOWN is case-sensitive.
	local plain = deColour_(line or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local low = plain:lower()
	local bodyStart = low:match("^%(%s*%d+%s*%)%s*set%s*:%s*()")
	if bodyStart == nil then bodyStart = low:match("^set%s*:%s*()") end
	local tierBody = (bodyStart ~= nil) and plain:sub(bodyStart) or ""
	tierBody = tierBody:gsub("%s+$", "")
	if tierBody == "" then return { kind = "effect", line = line, body = tierBody } end
	local function attempt(text)
		local num, word, kind, also = parseLine_(text)
		if type(num) == "number" and type(word) == "string" and KNOWN[word] then
			local stats = { [word] = num }
			if type(also) == "table" then
				for w, v in pairs(also) do
					if KNOWN[w] and type(v) == "number" then stats[w] = v end
				end
			end
			return "stat", word, stats
		end
		if word == "Unknown" and kind == "named" then return "named" end
		return nil
	end
	local outcome, word, stats = attempt(tierBody)
	if outcome == nil
		and not tierBody:match("^equip%s*:")
		and not tierBody:match("^use%s*:")
		and not tierBody:match("^set%s*:") then
		outcome, word, stats = attempt("Equip: " .. tierBody)
	end
	if outcome == "stat" then
		local kind = (WEIGHT_KEY_FOR_WORD[word] ~= nil) and "priced" or "named"
		return { kind = kind, line = line, body = tierBody, stats = stats, word = word }
	end
	if outcome == "named" then
		return { kind = "named", line = line, body = tierBody }
	end
	return { kind = "effect", line = line, body = tierBody }
end

-- ── Truth Layer: active worn set-tier attribution (Dec 25 2026, card t_0a571ca5) ──
-- ChestAdvisor._totals builds gearStats from the worn items' own tooltip lines.
-- A worn set piece's tooltip also carries its set block, whose ACTIVE tiers
-- (k <= the header's equipped count) are stats the character sheet includes.
-- This helper reads ONE worn item's lines and reports that item's set block:
-- its identity (so the caller can attribute each set ONCE — every piece of a
-- set carries the same block), its active PRICED tiers (the stats to fold in),
-- and its active tiers that do NOT price (the completeness read must flag those
-- by name, never silently omit them). Inactive tiers (k > count) are inert
-- chrome and stay out of both lists.
--
-- Reuses Phase 2A/2B unchanged: Verdict.extractSetBlock for the block and
-- priceSetTier (parseLine_ with the narrow "Equip: " retry) for each active
-- tier, so "priced" means exactly what a crossing tier means in a pair verdict.
-- Fail-closed: a malformed block is reported, never attributed.
--
-- Returns nil when the lines carry no set block; else
--   { malformed = true, reason } or
--   { key, name, displayName, count, size,
--     priced   = { { k, line, stats, word }, ... },
--     unpriced = { { k, line, kind }, ... } }
function Verdict.wornSetTierAttribution(lines)
	local block = Verdict.extractSetBlock(lines)
	if block == nil then return nil end
	if type(block) == "table" and block.malformed then
		return { malformed = true, reason = block.reason }
	end
	local out = {
		key = tostring(block.name) .. "\0" .. tostring(block.size),
		name = block.name, displayName = block.displayName or block.name,
		count = block.count, size = block.size,
		priced = {}, unpriced = {},
	}
	for _, t in ipairs(block.tiers or {}) do
		if type(t.k) == "number" and t.k <= block.count then
			local p = priceSetTier(t.line)
			if p.kind == "priced" and type(p.stats) == "table"
				and next(p.stats) ~= nil then
				out.priced[#out.priced + 1] = {
					k = t.k, line = t.line, stats = p.stats, word = p.word,
				}
			else
				out.unpriced[#out.unpriced + 1] = {
					k = t.k, line = t.line, kind = p.kind,
				}
			end
		end
	end
	return out
end

-- ── THE PROOF'S PRICED TERMS (card t_da23ec75) ──────────────────────────────
--
-- "Order = wording, priced set = proof." This is the second half of that
-- sentence, as DATA and one pure function: `Verdict.proofTerms` builds the term
-- list `Verdict.dominance` decides on, and gate 9 of `Verdict.evaluate` hands it
-- the pair's own resolved pack.
--
-- WHAT GOES IN, in this order:
--   1. the class/role's documented ORDER, verbatim, first. That is what keeps
--      every pre-card reason byte-identical: the first differing order term is
--      still the first term the proof meets, so a pair the old proof decided is
--      worded exactly as it was.
--   2. every word this pack prices at a non-zero weight, in WEIGHT_KEYS order
--      (the same order `weightedScore` walks, so a naming tie between two priced
--      words resolves the way the weighted layer resolves it).
-- A word priced at 0 is NOT a term: gate 8b already refuses such a pair rather
-- than pretending the word weighs nothing, so the proof never has to guess.
--
-- WHAT DOES NOT GO IN — `Verdict.PROOF_EXEMPT`, one reason each:
--   * Armor, Block — they are the TIEBREAK, and only that. E2 (t_8bc7d7f2,
--     §4.1a) ruled "armour is never a win, only a tiebreak" and graded
--     AC-E13(b) "armour never overturns a class-order loss": inside the proof a
--     higher-armour/lower-primary pair would read TRADE_OFF and overturn the
--     loss, which is the ruling that gate 9's tiebreak exists to prevent.
--   * WeaponDps — priced on the WEAPON path's own channel (compareDPS and
--     option (b)'s "DPS as a minor term"), never by this proof. A weapon pair
--     consults DPS exactly when its stats are level; making WeaponDps a stat
--     term here would let a pack price outvote that ruled tie-break and would
--     count the same number twice.
--
-- AND THE WEIGHTED LAYER DOES NOT SPEND THEM (card t_ea260b42). "Out of the
-- proof" was only HALF a rule: `Verdict.weightedScore` priced every key, Armor
-- and Block included, so a price for one of these three could still decide the
-- moment dominance returned TRADE_OFF. That is how the same 40 Block decided a
-- trade-off pair ("better on Block — the weighted gain outweighs the Stamina
-- loss", audit fixture W4f) and was invisible on a one-sided one (W4e) — one
-- number, two answers. The rule is now ONE shape: these three words decide a
-- pair ONLY at gate 9's tiebreak — where nothing else moved and BOTH sides carry
-- the stat — and nowhere else. A tiebreak is still a decision ("+20 Block vs
-- +10 Block" is an upgrade, W4c); it just cannot be bought by a price, and a
-- price for one of them can never outweigh a ranked word.
Verdict.PROOF_EXEMPT = {
	Armor = true,
	Block = true,
	WeaponDps = true,
}

-- A7(c): words the schema carries and validates but no decision channel reads yet.
-- The split gives BonusArmor and BlockChance their own keys; it does NOT make them
-- decision terms. proofTerms / priorityWords / rankedCore's OFF walk / weightedScore
-- and tankWeaponOrder skip these words so the split alone moves no shipped verdict.
-- S2 (or the pricing card beside it) removes an entry when a measured number is ready.
-- Word-keyed like PROOF_EXEMPT because the word, not the key, is the identity the
-- loops test — and a SEPARATE set from PROOF_EXEMPT: BonusArmor and BlockChance are
-- not tiebreak words and are not added to it.
Verdict.WEIGHT_SCHEMA_ONLY = { BonusArmor = true, BlockChance = true }

-- Returns the proof's term list: the order's words (deduplicated, order kept)
-- followed by this pack's priced words that the order does not already name.
-- Neither input is mutated; a no-table weights argument returns just the order
-- half (an unpriceable pair keeps the ordinal proof it had).
--
-- ⚠ AN ORDER WITH NO WORDS RETURNS NO TERMS AT ALL — not even the priced half.
-- `Verdict.evaluate` normalises a nil spec.order to an empty table before gate
-- 9, so the empty case, not the nil one, is what a shipping call actually hands
-- over. Without an order there is no WORDING for a pair, and a class/role the
-- corpus documents no order for must not be judged by a table either: that is
-- C1b's rule ("stay UNKNOWN instead of reading a guessed arrow"). This is a
-- guard for any FUTURE order-less class/role; since card t_6c3f414a no shipped
-- ORDERS entry is order-less, so no shipping row reaches it today.
function Verdict.proofTerms(order, weights)
	if type(order) ~= "table" or #order == 0 then return {} end
	local terms, seen = {}, {}
	local function add(word)
		if type(word) ~= "string" or seen[word] then return end
		seen[word] = true
		terms[#terms + 1] = word
	end
	for _, word in ipairs(order) do add(word) end
	if type(weights) == "table" then
		for _, key in ipairs(WEIGHT_KEYS) do
			local w = rawget(weights, key)
			if type(w) == "number" and w > 0 then
				local word = WEIGHT_WORD[key]
				if word ~= nil and not rawget(Verdict.PROOF_EXEMPT, word)
					and not rawget(Verdict.WEIGHT_SCHEMA_ONLY, word) then
					add(word)
				end
				if key == "SPOW" then
					-- SpellDamage is a term beside SpellPower: the one
					-- key prices both words (WEIGHT_KEY_FOR_WORD reads
					-- SpellDamage through SPOW, the fold's spelling),
					-- and since the combined spell-line fix the parser
					-- lands the combined sentence's damage half on
					-- SpellDamage itself. Without the term, the proof
					-- could not see that half move at all -- a combined
					-- item against a Defense item read as a clean loss
					-- here, and the weighted resolution below (whose
					-- SPOW term folds the same two words) never ran.
					add("SpellDamage")
				end
			end
		end
	end
	return terms
end

-- ═══════════════════════════════════════════════════════════════════════════
-- (card t_0bf5c207, Touchstone Step 1) THE ORDERED VERDICT
--
-- ONE cascade, in ONE place, and THE ORDER IS AN INPUT. Nothing below reads
-- Verdict.ORDERS: the caller hands over `spec.order`, so the same pair judged
-- against a leveling order and against an endgame order gets different answers
-- from the same code. That is a requirement of the product, not a nicety: Step 2
-- swaps the list per character, and any code that assumes WHICH list is in force
-- would have to be rewritten for it.
--
-- WHY THE OLD READING HAD TO GO. Gate 9 asked `Verdict.dominance` over
-- `proofTerms` — the order's words, then every word the pack prices. That makes
-- a priced stat the ORDER DOES NOT RANK (Crit on a Retribution paladin) a term of
-- equal standing with the order's first word, so a belt that loses Strength and
-- gains crit came out green whenever the price liked the trade. The owner ruled
-- (2026-11-12, reaffirmed 2026-11-13) that this is a trade-off, not an upgrade:
-- a green arrow must mean "equal or better on every stat this spec ranks".
--
-- THE CASCADE — top to bottom, first match wins:
--
--   0. no order for this class/role            -> UNKNOWN, refuse (never guess)
--   1. nothing moves anywhere                  -> "equal" (the caller then lets
--                                                 the Armor/Block tiebreak speak,
--                                                 and only then)
--   2. MIXED movement — something favourable and something unfavourable, over
--      the order's words (IN) and the pack's priced words the order does not
--      rank (OFF)                              -> TRADE_OFF, both sides named
--   3. uniformly unfavourable (nothing moves for) -> DOWNGRADE, naming the
--                                                 highest ranked IN word that
--                                                 differs, else the OFF word
--   4. uniformly favourable                    -> UPGRADE (the only green)
--
-- GREEN IS PARETO. Rule 4 needs NO priced stat unfavourable and at least one
-- favourable, over both channels. A weight is a SUPPORT SET here (does this spec
-- care about the word at all), never an amount: no margin, no threshold and no
-- weighted total can turn rule 2 into a green arrow. That is the loophole this
-- card closes — +40 crit against -10 Strength used to clear the 0.5 threshold and
-- read green, and the owner ruled it must not (ruling 2026-11-13, clause A).
--
-- MIXED BEFORE DOWNGRADE, and that order is load-bearing: if "worse on the top
-- ranked word" outranked "mixed", the same pair under the same order would read
-- DOWNGRADE or TRADE_OFF depending only on whether the pack prices the word it
-- gains — a price shaping a Step 1 verdict, which clause B forbids in both
-- directions. DOWNGRADE therefore means "uniformly worse", never "mixed".
--
-- STATE, not just verdict. The three player-facing marks are UPGRADE, TRADE_OFF
-- and no-mark; DOWNGRADE and "equal" are both no-mark today, and they are NOT the
-- same answer ("worse than what you wear" and "the same as what you wear" are
-- different things to say). This returns both: the verdict string the rest of the
-- module and the UI already speak, and a `state` word that the tests and any
-- later surface can tell apart. `state` is one of
--   "upgrade" | "downgrade" | "trade_off" | "equal" | "unresolved"
-- and `verdict` is "UNKNOWN" for "unresolved" (the caller refuses).
--
-- DOWNGRADE IS ORDER-RELATIVE. Which words move at all is decided by the list in
-- force, so the same pair flips DOWNGRADE <-> UPGRADE on a different list with
-- no code change — that is what makes the order a parameter (Step 2).
--
-- EPSILON. "level" is `termSign` — `Verdict.levelWithinResolution`, the module's
-- ONE epsilon rule, no second threshold anywhere in this cascade.
--
-- PROOF_EXEMPT words (Armor, Block, WeaponDps) are not IN and not OFF: each has
-- its own two-sided ruler and they form the tiebreak channel, consulted only when
-- nothing else moves. E2's "armour is never a win, only a tiebreak" is what stops
-- armour ever buying or blocking a verdict here.
Verdict.RANKED_STATES = {
	upgrade = true, downgrade = true, trade_off = true, equal = true,
	unresolved = true,
}

-- The order's words as a set. The order is data the caller owns; this never
-- caches it across calls, so a caller that changes list between rows is heard.
local function orderWordSet(order)
	local set = {}
	for _, word in ipairs(type(order) == "table" and order or {}) do
		if type(word) == "string" then set[word] = true end
	end
	return set
end

-- The words a trade-off may name, in PRIORITY order: the order's own words
-- first (a leveling list ranks Crit above Strength if it says so), then the
-- pack's priced words the order does not name, in WEIGHT_KEYS order. Used only
-- to WORD a reason — it never decides anything.
local function priorityWords(order, weights)
	local words, seen = {}, {}
	local function add(word)
		if type(word) ~= "string" or seen[word] then return end
		seen[word] = true
		words[#words + 1] = word
	end
	for _, word in ipairs(type(order) == "table" and order or {}) do add(word) end
	if type(weights) == "table" then
		for _, key in ipairs(WEIGHT_KEYS) do
			local w = rawget(weights, key)
			local word = WEIGHT_WORD[key]
			if type(w) == "number" and w > 0 and word ~= nil
				and not rawget(Verdict.PROOF_EXEMPT, word)
				and not rawget(Verdict.WEIGHT_SCHEMA_ONLY, word) then
				add(word)
			end
		end
	end
	return words
end

-- The trade-off reason (card t_0bf5c207). The card asks for BOTH SIDES, in
-- priority order: the stat given up and the stat gained, with the pair's own
-- numbers. Before this card the sentence named only the FIRST differing term,
-- which on the Ret belt read "(Strength absent vs 10)" — the loss, with the crit
-- that paid for it nowhere in the sentence.
--
-- A one-sided term (present on exactly one side) is reported as "absent", never
-- as 0 — the AC-F rule, made visible in the words rather than hidden.
local function tradeOffReason(candStats, eqStats, order, weights)
	local cand = type(candStats) == "table" and candStats or {}
	local eq   = type(eqStats)   == "table" and eqStats   or {}
	local head = "better on some stats, worse on others"
	local better, worse = nil, nil
	local betterAt, worseAt = nil, nil
	local words = priorityWords(order, weights)
	for i, word in ipairs(words) do
		local sign = termSign(word, rawget(cand, word), rawget(eq, word))
		if sign > 0 and better == nil then better, betterAt = word, i end
		if sign < 0 and worse == nil then worse, worseAt = word, i end
	end
	local function clause(word, direction)
		local c, e = rawget(cand, word), rawget(eq, word)
		local cs = (c ~= nil) and tostring(c) or "absent"
		local es = (e ~= nil) and tostring(e) or "absent"
		return direction .. " on " .. playerWord(word)
			.. " (" .. cs .. " vs " .. es .. ")"
	end
	local parts = {}
	if better ~= nil then parts[#parts + 1] = { at = betterAt, text = clause(better, "better") } end
	if worse ~= nil then parts[#parts + 1] = { at = worseAt, text = clause(worse, "worse") } end
	if #parts == 2 and parts[2].at < parts[1].at then
		parts[1], parts[2] = parts[2], parts[1]
	end
	local said = {}
	for _, part in ipairs(parts) do said[#said + 1] = part.text end
	if #said > 0 then head = head .. " (" .. table.concat(said, ", ") .. ")" end
	return head
end

-- THE RANKED HALF of the cascade (rules 2-5): the order's own words, walked
-- once. Pure, order-in, no pack consulted TO DECIDE. `weights` is optional and
-- is read for WORDING only (the trade-off sentence may name a priced word the
-- order does not rank), never to change an answer.
--
-- Public because the off-order rule in gate 9 has to ask it "what does the
-- RANKED comparison say about this pair?" before it lets a price speak — that is
-- how a green arrow stays impossible on a pair that gives up a ranked stat.
--
-- Returns verdict, reason, state: "upgrade" | "downgrade" | "trade_off";
-- "equal" (which the caller then resolves through the Armor/Block tiebreak).
function Verdict.rankedCore(candStats, eqStats, order, weights)
	local cand = type(candStats) == "table" and candStats or {}
	local eq   = type(eqStats)   == "table" and eqStats   or {}

	if type(order) ~= "table" or #order == 0 then
		return "UNKNOWN", "not judged: no stat order resolved for this class and role",
			"unresolved"
	end

	-- THE MOVEMENT, in two channels:
	--   IN  — the order's own words, in the order's priority;
	--   OFF — every word the pack PRICES at a non-zero weight that the order does
	--         not rank, EXCEPT the tiebreak channel (PROOF_EXEMPT: Armor, Block,
	--         WeaponDps keep their own two-sided rules, and E2's "armour is never
	--         a win, only a tiebreak" is what stops armour ever buying or blocking
	--         a verdict here).
	-- "Priced" is the pack's SUPPORT SET, not a number: a pack that prices a word
	-- at 0 is saying this spec does not care about it, so that word cannot make a
	-- pair non-green. No margin, no threshold, and no weighted total takes part in
	-- any answer below — that is card t_0bf5c207 clause B, and it is why
	-- `weightedResolution` no longer appears in this path (it stays, public, as the
	-- Step 3 engine).
	local inOrder = orderWordSet(order)
	local offFor, offAgainst = {}, {}
	if type(weights) == "table" then
		for _, key in ipairs(WEIGHT_KEYS) do
			local w = rawget(weights, key)
			local word = WEIGHT_WORD[key]
			if type(w) == "number" and w > 0 and word ~= nil
				and not inOrder[word]
				and not rawget(Verdict.PROOF_EXEMPT, word)
				and not rawget(Verdict.WEIGHT_SCHEMA_ONLY, word) then
				local sign = termSign(word, rawget(cand, word), rawget(eq, word))
				if sign > 0 then
					offFor[#offFor + 1] = word
				elseif sign < 0 then
					offAgainst[#offAgainst + 1] = word
				end
			end
		end
	end

	-- `firstDiff` is the HIGHEST-RANKED order word that differs; `gained`/`lost`
	-- are the highest-ranked order word each way.
	local firstDiff = nil
	local gained, lost = nil, nil
	for _, word in ipairs(order) do
		local sign = termSign(word, rawget(cand, word), rawget(eq, word))
		if sign ~= 0 then
			if firstDiff == nil then firstDiff = word end
			if sign > 0 and gained == nil then gained = word end
			if sign < 0 and lost == nil then lost = word end
		end
	end

	local offMoved = (#offFor + #offAgainst) > 0
	local anyFor = (gained ~= nil) or offMoved and #offFor > 0
	local anyAgainst = (lost ~= nil) or offMoved and #offAgainst > 0

	if firstDiff == nil and not offMoved then
		-- Rule 1 — nothing moved at all. The Armor/Block tiebreak is the caller's
		-- (E2: it breaks a remaining tie, and only that).
		return "NOT_UPGRADE", "equal to what's equipped — not a strict improvement",
			"equal"
	end

	-- The two movement rules are read over BOTH channels at once, and the ORDER
	-- OF THESE TWO BRANCHES IS THE CONTRACT:
	--
	--   mixed movement  -> TRADE_OFF     (something for, something against)
	--   uniformly worse -> DOWNGRADE     (nothing for, something against)
	--
	-- Why mixed comes first, in one sentence: if "worse on the top ranked word"
	-- outranked "mixed", then the SAME pair, under the SAME order, would read
	-- DOWNGRADE or TRADE_OFF depending only on whether the pack happens to price
	-- the word it gains — a price shaping a Step 1 verdict, which clause B
	-- forbids in BOTH directions. With mixed first, that pair is a trade-off
	-- either way, and the price cannot move the label. It is also what keeps the
	-- owner's cloak (loses Stamina, gains Strength) an amber chip instead of
	-- silently unmarked. DOWNGRADE is therefore reserved for uniformly-worse
	-- pairs, and it stays order-relative: which words move at all is decided by
	-- the list in force, so the same pair flips DOWNGRADE <-> UPGRADE on a
	-- different list with no code change (AC-8).
	if anyFor and anyAgainst then
		return TRADE_OFF, tradeOffReason(cand, eq, order, weights), "trade_off"
	end

	if anyAgainst then
		-- Uniformly worse. Rule 4's naming rule: the HIGHEST-RANKED word of the
		-- order that differs if one does, otherwise the priced off-order word
		-- that moved against.
		return "NOT_UPGRADE",
			loseReason(firstDiff or offAgainst[1]), "downgrade"
	end

	-- Uniformly favourable — rule 5. The only path to a green arrow, and it names
	-- the word that decided it (the owner's permanent "decided by <stat>" line):
	-- the highest-ranked order word that moved, else the priced off-order word.
	return "UPGRADE", winReason(gained or offFor[1]), "upgrade"
end

-- THE CASCADE ITSELF. Pure: two parsed stat tables, an order, a weights table.
-- Returns verdict, reason, state (see the block comment for the state words).
-- Public because the card's tests drive THIS function, and because Step 2 must be
-- able to hand it a different order without touching this file.
function Verdict.rankedVerdict(candStats, eqStats, order, weights)
	local cand = type(candStats) == "table" and candStats or {}
	local eq   = type(eqStats)   == "table" and eqStats   or {}

	-- Rule 0 — an order that cannot be resolved is not a guess (C1b's rule:
	-- "stay UNKNOWN instead of reading a guessed arrow").
	if type(order) ~= "table" or #order == 0 then
		return "UNKNOWN", "not judged: no stat order resolved for this class and role",
			"unresolved"
	end

	-- NO HAND-OFF. The Oct 19 off-order rule used to stop the ordinal read here
	-- and hand the pair to the weight pack. The owner's ruling of 2026-11-13
	-- supersedes that ON THE VERDICT PATH (declared on the card, not slipped in):
	-- a priced stat off the order is now READ BY THE CASCADE ITSELF — it counts as
	-- movement, so a pair that gains crit and loses Strength is MIXED and reads
	-- TRADE_OFF however the price adds up. The direction of that supersede is
	-- strictly fewer greens, never more, which is the Oct 19 ruling's own intent.
	-- weightedResolution stays reachable and tested (it is the Step 3 engine); it
	-- just cannot decide a Step 1 verdict.
	return Verdict.rankedCore(cand, eq, order, weights)
end

-- ── THE NAMED THRESHOLD ────────────────────────────────────────────────────
-- The smallest weighted MARGIN that may overturn a TRADE_OFF — into an UPGRADE
-- when the candidate is ahead, and into a NOT_UPGRADE when it is behind (card
-- t_4590ab7e, item 1: ONE threshold, both directions).
--
-- THE FORMULA, read out of the code rather than asserted. `weightedScore`
-- returns two numbers:
--   delta    = sum of  w[k] * (cand[k] - eq[k])   — the weighted NET
--   disagree = sum of |w[k] * (cand[k] - eq[k])|  — the TOTAL disagreement, i.e.
--              the weighted gain PLUS the weighted loss
-- so `delta / disagree` is exactly the SIGNED form
--   (gain − loss) / (gain + loss)
-- because `gain` is the sum of the positive terms and `loss` the magnitude of the
-- negative ones, so `delta = gain − loss` and `disagree = gain + loss`. The margin
-- the threshold is actually compared against is that quantity's MAGNITUDE,
--   margin = |delta| / disagree = |gain − loss| / (gain + loss),
-- so a lead and a deficit of the same size are the same distance from the bar and
-- ONE constant governs both.
--
-- The equivalence to the "three times" claim is then algebra, not assertion, and
-- it reads the same in both directions:
--   a GAIN resolves  <=>  (g − l)/(g + l) >= 0.5  <=>  2g − 2l >= g + l  <=>  g >= 3l
--   a LOSS resolves  <=>  (l − g)/(g + l) >= 0.5  <=>  2l − 2g >= g + l  <=>  l >= 3g
-- i.e. the side that wins must outweigh the side that loses by at least three to
-- one, whichever side that is.
--
-- WORKED ON REAL CASES, both directions of the same one-parameter family
-- (WARRIOR.melee = STR 1.0 / STA 0.3, equal Armor, so with a +s Strength candidate
-- against a +w Stamina worn item: gain = s, loss = 0.3w).
--   the near-tie in the case set (`weights_scoring.js`, PAIR_NEARTIE: +3 Strength
--   vs +4 Stamina): g = 3.0, l = 1.2 → margin = (3.0 − 1.2)/(3.0 + 1.2) = 1.8/4.2
--   = 0.4286 < 0.5 and 3.0 >= 3 × 1.2 = 3.6 is FALSE — it stays TRADE_OFF.
--   the clear win (PAIR_CLEARWIN: −1 Strength, +4 Stamina, +70 Armor): delta =
--   −1.0 + 1.2 + 3.5 = 3.7, disagree = 5.7 → margin 0.649 >= 0.5 → UPGRADE, and
--   g = 4.7 >= 3 × 1.0 = 3.0.
--   the DOWNWARD boundary (candidate +3 Strength vs worn +30 Stamina): g = 3.0,
--   l = 9.0 → margin = 6.0/12.0 = 0.5 exactly, and l = 9.0 = 3 × g — the first
--   item that resolves downward, which is what `t_4590ab7e`'s test pins.
--
-- 0.5 is a POLICY choice, not a measurement, and it is the one number this
-- layer adds to the repo. The card requires a threshold that is REAL, so the
-- near-tie case in the case set sits just under it (margin 0.43) and the
-- non-vacuity leg sets this to 0 and requires that case to redden.
--
-- A NON-NUMBER (nil, a string, a boolean) disables the layer entirely: no
-- threshold, no verdict widening in EITHER direction. Public so a test can move
-- it; no shipped path writes it.
Verdict.WEIGHT_THRESHOLD = 0.5

-- The weights table for a class/spec, VALIDATED — or nil. Public: it is the
-- one place the resolution order and the validation can be driven directly.
--
-- The resolution order (the addon's own role vocabulary first, then the
-- client's literal):
--   1. `clientRole` — the client's uppercase literal, lowercased. This is how
--      a class's THIRD spec is reachable: a Protection paladin's client role
--      is TANK, which ROLE_ALIAS folds to "spell" for the ORDER (a
--      conservative proxy — RULING (c) on t_0b4ddfa9), while a weight table
--      can carry the real Prot pack. A "tank" key that could never be
--      consulted would be dead data, so the literal wins over the folded word.
--   2. `role` — the addon's own word ("melee" | "spell"), accepted only when
--      it is a role this class actually documents. ChestAdvisor.lua's
--      buildSpec passes the class TOKEN as `role` for a pure class with no
--      role picked; that label must never be mistaken for a spec key.
--   3. A PURE class falls back to its single documented order's key: a Warrior
--      with no role picked has exactly one spec, and it is "melee". Step 3 is
--      SKIPPED when the pack it resolves to is published for a DIFFERENT client
--      role word than the one the client named — the F2 NOTE below.
-- Anything else returns nil, and the ordinal path owns the row: an unknown
-- class, a class with no table, a hybrid with no resolved role, a client word
-- whose pack belongs to another client word (the F2 fail-closed), or a table
-- that fails validation (below).
--
-- NOTE on step 3 (card t_6fda2ec5 — gate t_9362815f, F3; corrected by card
-- t_41697d02 — gate t_35b75690, F2): that fallback is unconditional for a pure
-- class whose pack is not published for a client role word. It fires whatever
-- `role` was passed, so weightsFor("WARRIOR", "spell") and
-- weightsFor("WARRIOR", nil, "HEALER") both resolve WARRIOR.melee instead of
-- returning nil. That is deliberate — it mirrors classRoleOrder, which ignores
-- `role` for a pure class too — and it is still what the shipped caller needs:
-- a Warrior's only picker word is "melee", the client's DAMAGER literal folds
-- to nil -> the class token -> this step, and no literal key points at
-- WARRIOR.melee (WARRIOR.tank is a different table), so the fail-closed below
-- does not reach it.
--
-- The correction. This NOTE used to say "no shipped caller reaches it". For
-- PRIEST that is false, and has been since card t_f823566a made it a two-key
-- class: a Holy priest's client role IS the literal HEALER, a shipped caller of
-- step 1 — and with its key absent or unreadable, the class token falls through
-- step 2 to step 3 and answers with `spell`, the SHADOW pack (the same table
-- object as `damager`, so the table publishes `spell` as the DAMAGER pack), thus
-- judging a Holy row by Shadow numbers and widening it instead of declining.
-- A client word the table does not carry therefore REFUSES a fall-through pack
-- that is published for another client word: the row reads its ordinal verdict
-- and the reason says why. Executed in ChestAdvisor/tests/weights_scoring.js.
--
-- The table is refused WHOLE unless EVERY one of the schema's keys (WEIGHT_KEYS
-- above — originally seven plus SPOW, extended to eighteen by card t_795eee9e
-- and to nineteen by card t_3cdbb70a's FAP; card t_9d3273cb retired the two
-- spell keys that once made it twenty-one, and card t_4e1e1b1d (DD-2) added
-- HEAL plus one key per school of spell damage on top of that. The count is
-- deliberately NOT spelled out: the set IS WEIGHT_KEYS, and a number written
-- here goes stale the next time a card adds a key (card t_d53877b1 §3).
-- is a finite, non-negative number, `source` is a non-empty string, AND `source`
-- CARRIES
-- the provenance marker the weight file publishes (SF.WEIGHTS_MARKER). A
-- partial table is not a table: a missing key is not a 0, and a stat the table
-- does not price must not be silently dropped out of the sum. The marker check
-- is what makes Weights.lua's honest label load-bearing rather than
-- decorative — an unlabelled table is never used, and neither is one in an
-- environment that cannot say what the marker is (fail-closed).
--
-- The OPTIONAL `directional` field (card DD-0) is ACCEPTED here — it is how a
-- table declares the keys that deliberately override the pack its `source`
-- names, and refusing it would force every honest non-pack value to be hidden
-- as "sourced". Accepting it loosens NOTHING above: every key in WEIGHT_KEYS
-- is still required and `source` still carries the marker. (This comment used
-- to say "eight keys" — the count was true when DD-0 was written and is not
-- any more: the set IS WEIGHT_KEYS, which card t_9d3273cb shortened by retiring
-- DD-1's two spell keys. Naming the list instead of counting it is the only
-- wording that cannot go stale; card t_d53877b1 §3 reports the same drift in
-- the two places it was still written out — Weights.lua's header, which this
-- card DID touch, and the citation diff's refusal message, which derives the
-- number from the key list it prints.) What IS enforced is that the field is a list of
-- KEYS — a table whose every entry names a key in WEIGHT_KEYS and is exactly
-- `true`. An entry naming a key the table does not carry
-- (or carrying a VALUE instead of `true`) refuses the table whole, because a
-- DIRECTIONAL marker pointing at nothing is a claim no test can check, and this
-- file's posture is to decline rather than to ignore. Absent is the normal
-- case and means "no key in this table overrides its citation".
function Verdict.weightsFor(class, role, clientRole)
	if type(class) ~= "string" then return nil end
	local store = (type(_G) == "table") and rawget(_G, "StatForge") or nil
	local all = (type(store) == "table") and rawget(store, "Weights") or nil
	if type(all) ~= "table" then return nil end
	local byClass = rawget(all, class)
	if type(byClass) ~= "table" then return nil end

	local orders = rawget(Verdict.ORDERS, class)
	if type(orders) ~= "table" then return nil end

	-- The client's own word (when it has one) and whether this table carries it.
	local named, carried = nil, false

	local key = nil
	if type(clientRole) == "string" then
		local literal = clientRole:lower()
		named = clientRole:upper()
		-- card t_6c3f414a (DD-3): a literal that names a spec ONLY for one role
		-- (LITERAL_NEEDS_ROLE) claims its table only when that role is this
		-- character's. Everything else — every literal not listed there — is
		-- untouched, so the Protection paladin's TANK still beats its folded
		-- "spell" exactly as before.
		local needs = rawget(LITERAL_NEEDS_ROLE, class)
		local neededRole = (type(needs) == "table")
			and rawget(needs, named) or nil
		if neededRole ~= nil and role ~= neededRole then
			-- The client's word belongs to ANOTHER role's spec for this class:
			-- ignore it and let the role steps answer.
		elseif type(rawget(byClass, literal)) == "table" then
			key = literal
			carried = true
		end
	end
	-- an unidentified druid melee (no literal, or a literal that does not name one of its packs,
	-- e.g. HEALER or a word the client does not have) gets no pack and keeps the ordinal path (review item 11, round 2).
	if type(role) == "string" then
		local needsLiteral = rawget(ROLE_NEEDS_LITERAL, class)
		local allowed = (type(needsLiteral) == "table") and rawget(needsLiteral, role) or nil
		if type(allowed) == "table" and (named == nil or rawget(allowed, named) ~= true) then
			return nil
		end
	end
	if key == nil and type(role) == "string"
		and type(rawget(orders, role)) == "table"
		and Verdict.classRoleOrder(class, role) ~= nil then
		key = role
	end
	if key == nil and not isHybrid(class) then
		for k in pairs(orders) do
			key = k
			break
		end
	end
	if key == nil then return nil end

	local table_ = rawget(byClass, key)
	if type(table_) ~= "table" then return nil end

	-- FAIL-CLOSED (card t_41697d02 — gate t_35b75690, F2). The client named one
	-- of its own role words and this table does not carry it: if the pack the
	-- fall-through resolved to is PUBLISHED for a different client word (see
	-- servesAnotherLiteral), it must not answer this one. A Holy priest is the
	-- case: with `healer` absent or unreadable, steps 2 and 3 used to land on
	-- `spell` — the DAMAGER/Shadow pack, the same table object as `damager` —
	-- and widen a Holy row to UPGRADE instead of declining to the ordinal
	-- trade-off. Refusing hands the row back to the ordinal path, which is what
	-- a missing table means everywhere else in this file. A pack no literal key
	-- publishes (WARRIOR.melee) never trips this: a Fury warrior's DAMAGER
	-- finds no key either, and there the fall-through is the shipped, correct
	-- answer.
	if named ~= nil and not carried and CLIENT_ROLE_LITERALS[named]
		and servesAnotherLiteral(byClass, table_, named) then return nil end

	local source = rawget(table_, "source")
	if type(source) ~= "string" or source == "" then return nil end
	-- The provenance gate. The marker is read OUT of the environment (Weights.lua
	-- publishes it as StatForge.WEIGHTS_MARKER), never spelled here, so the label
	-- the tables carry and the label the validator looks for cannot drift — and
	-- `find` is plain (4th arg true): the marker is text, not a pattern.
	local marker = rawget(store, "WEIGHTS_MARKER")
	if type(marker) ~= "string" or marker == "" then return nil end
	if not string.find(source, marker, 1, true) then return nil end
	for _, k in ipairs(WEIGHT_KEYS) do
		local w = rawget(table_, k)
		-- NaN fails `w ~= w`; +inf fails the equality; -inf fails `w < 0`.
		if type(w) ~= "number" or w ~= w or w < 0 or w == math.huge then
			return nil
		end
	end
	-- DIRECTIONAL (card DD-0): the OPTIONAL list of keys that override the pack
	-- this table cites. This accepts the field and validates its SHAPE only — it
	-- reads no number, moves no weight, and relaxes none of the checks above.
	local directional = rawget(table_, "directional")
	if directional ~= nil then
		if type(directional) ~= "table" then return nil end
		for k, v in pairs(directional) do
			-- Exactly `true`, and a key this table actually carries: `source`
			-- and any other name is not a weight, and a value is not a marker.
			if v ~= true or WEIGHT_KEY_SET[k] ~= true then return nil end
		end
	end
	return table_
end

-- ============================================================================
-- Card t_e2603a9c (PR #34 item 1 — the owner's OPTION 3 ruling; it supersedes
-- the HOLD card's option 2, under which this gate read the class ORDER):
-- the unpriced-stat gate. One section, one word map, one reason shape.
--
-- THE RULING, as implemented: a compared stat closes the pair (UNKNOWN)
-- ONLY if its word is in UNCONFIRMED_UNITS (and not in
-- UNCONFIRMED_DIFFERENCE_ONLY).  A zero or missing weight means the stat is
-- worth 0 to this spec; the weighted layer already yields 0 * delta = 0, so
-- it contributes nothing and does NOT close the pair.  Card C1 (Vibe Check
-- audit), option (a), supersedes the t_e2603a9c OPTION 3 zero-weight half.
--
-- Consequences, each pinned or cited:
--  * SPOW IS PRICED wherever its pack prices it (non-zero: MAGE 1.2,
--    PRIEST 1.2 / 0.8, PALADIN.melee 0.3 ... — and it is not listed): it
--    flows into the weighted layer and this gate does not intercept it —
--    the ruling names it explicitly. The t_b7cd07e1 AC-A pair (a MAGE
--    trade-off whose only weighted gain is SpellPower) still answers its
--    weighted UPGRADE (this card's AC-3 keeps that pin green), and the
--    break-8 mutation — MAGE.spell.SPOW zeroed — re-gates the very pair by
--    name (this card's requirement 3a).
--  * A LISTED word answers UNKNOWN on EVERY row that carries it, in EVERY
--    weight state — present table, zeroed weight, or no table at all. The
--    unit being unconfirmed is a property of the stat, not of any class's
--    weight, and the ruling's "otherwise the verdict is UNKNOWN" holds even
--    where nothing resolves a pack.
--  * A word whose RESOLVED weight is zero is worth 0 to this spec: the
--    weighted layer already yields 0 * delta = 0, so it contributes nothing
--    and does NOT close the pair.  Card C1 (Vibe Check audit), option (a),
--    supersedes the t_e2603a9c OPTION 3 zero-weight half.
--  * the RULING (b) tiebreak terms and WeaponDps are never reported by this gate because they
--    are not on UNCONFIRMED_UNITS; since card C1 no weight state closes a
--    pair, so no per-word exemption exists any more (the X guards in
--    t_acc9fd97 pin that they come back nil). A pair with no resolved weight
--    table is judged the same way — only the list can close it, and the
--    ordinal path owns the rest of the row.
--
-- WHY THE SECTION SITS HERE: it needs WEIGHT_WORD (the single word map)
-- above; every gate call site (gates 5b/8b of evaluate, the two decision
-- points of compareWeapon) sits below and goes through Verdict.unpricedWord
-- — the ONE pricing predicate, so no second copy of the rule can exist.
--
-- UNCONFIRMED_UNITS — the explicit part of the ruling, as DATA (AC-7).
-- SHRINK-ONLY (requirement 1): an entry may leave this list only by a ruling
-- event carrying BOTH (a) the owner's measured in-game read that replaces
-- the entry with a unit statement, and (b) the owner's instruction. An entry
-- that leaves without both is a finding to flag. WHY THIS IS NOT the
-- t_b7a9e7a5 PERMANENT BAN: that ruling's rationale was that the banned stat
-- has no price anywhere. THIS list is DESIGNED TO SHRINK TO EMPTY — empty is
-- the goal: every entry is a unit the owner measures in-game (the item-2
-- probe is that read), and each confirmed unit removes one entry.
--
-- ── CARD t_3cdbb70a (DD-1) TOOK HIT AND CRIT OFF THIS LIST; CARD t_d53877b1
--    (THE OWNER'S OPTION C) PUTS THEM BACK, AS DIFFERENCE-ONLY ENTRIES ──────
-- The two entries DD-1 removed read
--     Hit  = true, -- hit rating vs percent: unconfirmed
--     Crit = true, -- crit rating vs percent: unconfirmed
-- and they are below again. This is NOT a revert of DD-1's split, and not a
-- silent tidy-up in either direction; the sequence matters, so it is recorded.
--
-- WHY DD-1 REMOVED THEM: AC-B/AC-C required a caster's spell-hit item and a
-- warrior's melee-hit item to resolve UPGRADE through their own half's weight.
-- A PRESENCE-based list closes every row carrying the word in every weight
-- state, so while Hit and Crit sat here neither AC could be satisfied and the
-- split would have been inert. DD-1's answer was a per-class 0: the caster
-- pack carried a 0 on the melee word, the melee pack a 0 on the spell word, so
-- the wrong half closed by the zero-weight rule and the right half was priced.
-- (Card t_9d3273cb retired the split, and both zeros with it: one word, one
-- price. See the retirement note under WEIGHT_KEYS.)
--
-- WHY THEY ARE BACK (measured, not argued — card t_5074d195's probe, and the
-- ruling recorded on t_d53877b1 §2): with the words off the list, the pack's
-- number became a price the comparator multiplies into a DECISION, and the
-- unit that number is expressed in has never been measured. The director's
-- probe set the ROGUE's crit price from 0.9 to 1,000,000 on the card's own
-- repro (+5 Agility against a worn +3 Agility, +1% crit): every one of the eight
-- weights answered UPGRADE. That is the failure this guard is for — the tool
-- asserted a win over the crit without reading what the crit was worth, in a
-- unit nobody had measured. A priced word whose unit is unknown is not a price.
--
-- WHY "DIFFERENCE-ONLY" RATHER THAN PRESENCE (the ruling verbatim: "one
-- predicate on the difference, not on the word's presence"). A presence rule
-- would re-close every hit/crit row and make DD-1's split inert again — that
-- is the option the owner did NOT choose. The difference rule is the narrow
-- one: when the two sides carry the SAME value of the word, the unit cancels
-- out of the comparison (0.9 per rating point times an equal number on both
-- sides shifts both sides by the same unknown factor, so it cannot flip the
-- verdict), and the pair is decided normally on the terms that do differ. When
-- the values DIFFER, the unit is load-bearing and unmeasured, so the pair
-- fails closed. The set below is what makes an entry difference-only; a word
-- in this list but NOT in this set keeps the original presence rule (Dodge and
-- Parry, which the ruling HOLDS unchanged).
--
-- ── CARD t_b91b29f9: THE SPLIT'S OWN HALVES JOIN THE SAME DISCIPLINE ────────
-- DD-1 (t_3cdbb70a) added the two spell words and priced them on every caster
-- pack, and put neither on these lists — so the caster's half of the split was
-- priced in a per-rating unit nobody had measured while the melee half was
-- guarded. Measured at the #34 head (docs on card t_b91b29f9): a MAGE pair whose
-- only difference is "+2% spell crit" answered UPGRADE on the retired spell
-- key's 0.6, and an otherwise-equal pair carrying "+1% spell crit"
-- answered NOT_UPGRADE "equal" — the same fail-open the melee ruling closed,
-- still open on the spell side. Same word shape, same ruling, so the same two
-- lists and the same predicate: NOT a third mechanism.
-- Card t_9d3273cb ends the episode: the two words are retired, so the two
-- entries below are gone and their failure mode with them.
--
-- WHAT IS MEASURED, AND WHAT STILL BLOCKS THE DECISION (card t_b91b29f9).
-- DD-1 did not settle the unit and this guard does not settle it either, but the
-- owner's in-game read recorded on card t_b91b29f9 DOES measure the SCALE:
-- these stats arrive as RATINGS at 10 (hit) and 14 (crit) rating points per 1%.
-- A rating count is not a percent, and the weighted layer consumes whatever
-- number the parse hands it — so the conversion is what makes the two units
-- one unit, and card t_ea404bae lands it (as a RATING, on the tooltip path:
-- see PERCENT_TO_RATING above).
--
-- ── CARD t_ea404bae: HIT AND CRIT RETIRE (THE UNIT IS SETTLED AS A RATING) ──
-- The measurement below still stands, and so does the owner's word; what
-- changed on 2026-10-19 is WHICH unit this module records. The reviewer's ruling
-- reverses the direction an earlier commit on this branch took — normalise to
-- RATING, not to percent (see the PERCENT_TO_RATING block above for the
-- argument and for the one conversion site) — and the client's own C_Item
-- number is that rating. The unit question for HIT and CRIT is therefore
-- ANSWERED: the shrink-only rule's two conditions are both satisfied, and both
-- words leave BOTH lists.
--   (a) THE MEASUREMENT — the owner's in-game read, 2026-10-18, live client,
--       `/dump C_Item.GetItemStats(link)`: Reliquary Mantle reports
--       ITEM_MOD_HIT_RATING_SHORT = 4 against a "+0.4% hit" tooltip (10 rating
--       per 1%), Illusionary Rod reports ITEM_MOD_CRIT_RATING_SHORT = 14
--       against a "+1.0% crit" tooltip (14 per 1%). The constants above cite
--       the same read.
--   (b) THE OWNER'S WORD — recorded on card t_ea404bae: "HIT and CRIT come off
--       the unconfirmed-unit list".
-- This is the ONE ruling event the previous note anticipated, and it is NOT a
-- loosening of the ruling: the guard existed because a priced word whose unit
-- is unknown is not a price. The unit is no longer unknown — the client hands
-- over ten and fourteen rating per percent, measured — so the price is a price
-- the tool can spend. A differing pair these two entries used to close now
-- reaches the weighted layer and is decided on the pack's own numbers.
--
-- ── CARD t_9d3273cb: THE LAST TWO ENTRIES RETIRE ───────────────────────────
-- The two spell words leave with their two weight keys (see the retirement note
-- under WEIGHT_KEYS). They were never a different stat from Hit and Crit — the
-- client's own recap, read verbatim:
--
--   "Spell, melee, and ranged hit chance are combined, as are spell, melee,
--    and ranged critical chance."
--
-- — and a word that does not exist needs no entry, no factor and no guard.
-- Dodge and Parry used to remain here (unmeasured scale, presence rule).
-- Forever 1.60.1 build 70862 combatratings.txt measures them (dodge 12,
-- parry 15, block chance 5 per 1%), the same factors the leveling packs
-- price against, so they have left this list. The presence-rule mechanism
-- stays for any future unconfirmed word.
Verdict.UNCONFIRMED_UNITS = {
	-- Empty: every combat rating the packs price now has a measured factor.
	-- Card t_9d3273cb: THE TWO SPELL ENTRIES ARE GONE. They joined this list on
	-- card t_b91b29f9 only because the split gave them a per-rating price with no
	-- factor; with the split retired there is no such word to guard — a spell
	-- crit item is a Crit item and prices at the crit weight, measured at 14
	-- rating per 1%. Nothing else about this list changed.
	--
	-- Dodge and Parry are its remaining members, both by PRESENCE. The
	-- difference-only set below is therefore EMPTY, which is the designed end
	-- state its own note has described since t_d53877b1 — not an accident. The
	-- predicate and its two call sites stay, so a future ruling can populate the
	-- set without re-inventing the mechanism.
}

-- The difference-only half of the list above (card t_d53877b1). A word here is
-- UNCONFIRMED (the unit question above is open) but does NOT close a pair by
-- being PRESENT on one side; it closes it only when the two sides DIFFER. See
-- Verdict.unconfirmedDifference, the one predicate that reads it, and the
-- section note above for why the narrow rule is the ruling.
--
-- Card t_ea404bae removed Hit and Crit from this set together with the list
-- above — one ruling event, both halves, so the two tables never disagree about
-- a word. Card t_9d3273cb removed the two spell halves with their two words,
-- and the set is now EMPTY: every word still guarded is guarded by PRESENCE.
-- The mechanism stays (one predicate, two call sites) for the next ruling that
-- needs it; ChestAdvisor/tests/t_ea404bae.js N8 pins the emptiness (with
-- t_d53877b1.js G9 and t_b91b29f9.js M7 reading the same lists from the other
-- side) so a stray entry cannot reappear unremarked.
Verdict.UNCONFIRMED_DIFFERENCE_ONLY = {
}

-- wordUnpriced(word, _weights): the gate's pricing test for ONE word.
--   _weights — retained for signature compatibility; unused since card C1
--             (Vibe Check audit), option (a), made zero/missing weight a
--             non-event (the weighted layer already yields 0 * delta = 0).
--             Supersedes the t_e2603a9c OPTION 3 zero-weight half.
--
-- The ONLY word that closes the pair is one listed in UNCONFIRMED_UNITS
-- (and not in UNCONFIRMED_DIFFERENCE_ONLY).  A zero or missing weight means
-- the stat is worth 0 to this spec; it contributes nothing and does NOT
-- close the pair.  The former per-word zero-weight exemptions (armour,
-- weapon DPS, feral AP and the like) are now subsumed: a 0 weight is simply 0.
--
-- Card t_d53877b1 (option C): a difference-only entry is NOT closed by its
-- absence-presence alone — Verdict.unconfirmedDifference closes it on the
-- pair.  Falling through here lets the pair-level predicate own the
-- difference.
local function wordUnpriced(word, _weights)
--
-- Card t_4e1e1b1d (DD-2) added seven more priced words (Healing and one per
-- spell-damage school) and needs no entry here for the same reason the other
-- former exemptions are gone: a spec that prices the word lets it decide the
-- pair, and a spec that prices it 0 gets a genuine 0 rather than a closed
-- pair. The exempt-list this file carried for it before card C1 no longer
-- has a job.
	local list = rawget(Verdict, "UNCONFIRMED_UNITS")
	local only = rawget(Verdict, "UNCONFIRMED_DIFFERENCE_ONLY")
	if type(list) == "table" and list[word] == true
		and not (type(only) == "table" and only[word] == true) then
		return true
	end
	return false
end

-- Public: Verdict.unpricedWord(stats, weights) — the first (sorted) word of
-- `stats` on the unconfirmed-unit list (UNCONFIRMED_UNITS), or nil when no
-- word qualifies. `weights` is accepted for compatibility and ignored since
-- card C1. An empty stats table carries no word and answers nil. Every gate
-- call site — the candidate side (evaluate gate 5b) and the equipped side
-- (evaluate gate 8b; the same two decision points in compareWeapon) — asks
-- through this one predicate.
function Verdict.unpricedWord(stats, weights)
	if type(stats) ~= "table" then return nil end
	local words, seen = {}, {}
	for w in pairs(stats) do
		if type(w) == "string" and not seen[w] then
			seen[w] = true
			words[#words + 1] = w
		end
	end
	table.sort(words)
	for _, w in ipairs(words) do
		if wordUnpriced(w, weights) then return w end
	end
	return nil
end

-- Public: Verdict.unpricedWordReason(word) — the gate's ONE reason shape: the
-- word in the module's own vocabulary (never the client key the read came
-- from), in player-facing wording.  Since card C1 (Vibe Check audit),
-- option (a), the gate closes a pair only for a listed word whose unit is
-- unconfirmed; a zero or missing weight is worth 0 and does not close the
-- pair.  The phrase "no confirmed value for this stat for this class" is
-- true of the one remaining cause.
function Verdict.unpricedWordReason(word)
	return "cannot judge: " .. word
		.. " (no confirmed value for this stat for this class)"
end

-- ── SUPERSEDED: THE PRICED OFF-ORDER GUARD (card t_e2ebb44e) ────────────────
-- This file used to carry `Verdict.offOrderPricedWord` and
-- `Verdict.offOrderReason`, and `evaluate` called them above the dominance call:
-- a word the resolved pack PRICED but the class ORDER did not rank closed the
-- pair as UNKNOWN, naming that word ("cannot judge: Spirit ...").
--
-- WHY IT WAS RIGHT WHEN IT WAS WRITTEN. At the tree the card was cut from
-- (`2ff0926`, PR #55's base) the ordinal proof read the ORDER's terms alone, so
-- a priced word outside the order was genuinely unweighable: a Holy priest's
-- "+22 Healing" counted for nothing and the pair answered "equal" — or, mirror-
-- wise, told a healer to drop 22 Healing for 2 Intellect. Closing the pair was
-- the honest interim answer, and the card said so: "the interim answer: fail
-- closed; widening dominance is a separate owner decision".
--
-- WHY IT IS GONE (owner ruling 2026-11-05; RECORDED, not deleted quietly). Card
-- t_da23ec75 — "order = wording, priced set = proof" — landed on main as PR #69
-- and gave the dominance proof `Verdict.proofTerms(order, weights)`: the order's
-- words PLUS every word this pair's pack prices. The proof now weighs exactly
-- the words the guard claimed it could not, and it words the win or loss with
-- the term that decided it — "upgrade: better on SpellPower — the weighted gain
-- outweighs the Spirit loss".
--
-- Measured on this tree before removal: the guard turned the owner's own AC-1
-- fixture (a priest mace against the equipped staff) from NOT_UPGRADE into
-- "cannot judge: SpellPower", and closed every caster pair carrying SpellPower —
-- the commonest caster weapon stat — while the proof underneath was already
-- deciding those pairs correctly. A cost with no remaining protection.
--
-- WHAT THIS MEANS FOR THE LEDGERS. Any sweep that owned rows by "the guard
-- closed it" owns nothing by that rule now; its rows are re-derived from the
-- proof's own reasons. OPTION 2 (card t_468dd94a) asked the weighted layer to
-- decide these pairs instead of closing them — which is what the weighted layer
-- does now, so that card is superseded rather than waiting.


-- Public: Verdict.unconfirmedDifference(candStats, eqStats) — THE PAIR-LEVEL
-- PREDICATE the owner's option C rules for (card t_d53877b1 §2):
--
--   "Differing crit or hit => UNKNOWN while HIT/CRIT is on the unconfirmed
--    list. One predicate on the difference, not on the word's presence."
--
-- Returns the first difference-only word (see UNCONFIRMED_DIFFERENCE_ONLY, in
-- the unconfirmed list's own fixed order — `table.sort`ed, so the answer is
-- repeatable) whose value is not equal on the two sides, or nil when every such
-- word is level. That set has been EMPTY since card t_9d3273cb retired its last
-- two words, so on the shipped tree this answers nil on every pair.
--
-- CARD t_9d3273cb EMPTIED this set: its last two members were DD-1's spell
-- halves, retired together with the two weight keys they belonged to. So on the
-- shipped tree the loop below has nothing to walk and this function answers nil
-- on every pair — not because the comparison found a word LEVEL, but because
-- there is no word left in the set to read. Hit and Crit had already left it on
-- card t_ea404bae, with their unit measured at 10 and 14 rating per 1%.
--
-- THE EMPTINESS IS NOT ASSERTED HERE — it is pinned by execution, in the
-- batteries that own each half: ChestAdvisor/tests/t_ea404bae.js N8 asserts the
-- difference-only set is EMPTY (its designed end state since t_d53877b1),
-- t_d53877b1.js G9 asserts the same pair readings for the same lists, and
-- t_b91b29f9.js M7 asserts the spell words read nil on both. (An earlier
-- version of this note credited t_9d3273cb.js, which pins the WORDS and their
-- PRICES — not the set's emptiness — so a reader following it found nothing.)
-- The predicate itself stays, with its two call sites (evaluate's gate 8c and
-- compareWeapon's decision point), so a future ruling can populate the set
-- without re-inventing the mechanism.
--
-- ONE PREDICATE, ONE PLACE. Every pair call site asks here — evaluate's gate 8c
-- (armour rows) and compareWeapon's own decision point (weapon rows) — so no
-- second copy of the rule can exist, which is the same discipline the
-- unpriced-stat gate already holds.
--
-- EQUAL MEANS EQUAL AFTER THE ABSENCE RULE, and this is the whole point of the
-- difference form. The comparator treats a stat absent from one side as that
-- side carrying none of it (`weightedScore` subtracts `(c or 0) - (e or 0)`;
-- dominance reads a one-sided term as a gain or a loss). So "absent" and a
-- literal 0 are the SAME value to every consumer downstream, and a pair with
-- Hit 0 against no Hit cannot be moved by the unit either — treating them as a
-- difference would close a row on a distinction the verdict could not see.
-- Anything not a number is read as 0 for the same reason (the stats tables are
-- built by the parser and are numbers in every shipped path; this is the
-- fail-safe, not a second parser).
--
-- The REASON is the unpriced-stat gate's own shape, deliberately: from the
-- player's seat the cause is the same one sentence — the advisor has no value
-- it can trust for that stat for this class — and a second wording would be a
-- second thing to keep true. The WORD is the module's vocabulary (Dodge and
-- Parry on the shipped tree), never the client key the read came from.
function Verdict.unconfirmedDifference(candStats, eqStats)
	local list = rawget(Verdict, "UNCONFIRMED_UNITS")
	local only = rawget(Verdict, "UNCONFIRMED_DIFFERENCE_ONLY")
	if type(list) ~= "table" or type(only) ~= "table" then return nil end
	local words = {}
	for word, flagged in pairs(list) do
		if flagged == true and only[word] == true then words[#words + 1] = word end
	end
	table.sort(words)
	local cand = type(candStats) == "table" and candStats or {}
	local eq   = type(eqStats)   == "table" and eqStats   or {}
	for _, word in ipairs(words) do
		local c, e = rawget(cand, word), rawget(eq, word)
		if type(c) ~= "number" then c = 0 end
		if type(e) ~= "number" then e = 0 end
		if c ~= e then return word end
	end
	return nil
end

-- ───────────────────────────────────────────────────────────────────────────
-- (card t_ee04ad6d) THE EQUAL CLAIM ON THE WEAPON PATH, AND WHAT IT MUST NOT HIDE
--
-- THE DEFECT (the reviewer, on the owner's Shaman tank, 2026-10-20). Two main-hand
-- maces, +20 Crit against +12 Crit, the SAME printed weapon damage per second:
--
--     NOT_UPGRADE, reason "equal weapon damage per second (5.50)"
--
-- Both counts ARE parsed, and Verdict.weaponStatLed answers false for a melee
-- role and for a role that did not resolve, so Verdict.compareDPS decides alone
-- on that branch and nothing on it reads the pair's Hit or Crit. A real, priced,
-- tooltip-separable crit difference was hidden behind a confident "equal": not a
-- missing answer, a WRONG CONFIDENT one, which is the fail-open shape this file
-- keeps removing. Measured pre-state, both spellings, and the near-equal control
-- that must survive: ChestAdvisor/tests/t_ee04ad6d.js.
--
-- WHAT THIS IS NOT. Not a new order, not a new weight, not a re-basing of the
-- melee weapon onto its stats: the ruling that a melee weapon is judged on its
-- damage per second (card t_16448f75, option (b)) stands on every pair whose
-- stats are level. It closes exactly the one thing the DPS basis cannot say:
-- that two weapons are THE SAME when their Hit or Crit is not.
--
-- THE MEASUREMENT is the tooltip's own, through Verdict.levelWithinResolution
-- (strict `d < eps`, over the 10 and 14 rating-per-percent factors this file's
-- PERCENT_TO_RATING table carries, half a printed step each): ONE helper, ONE
-- epsilon, no second threshold anywhere. A difference the tooltip cannot resolve
-- a client count against a one-decimal percent, say 12 against a lifted 12.6,
-- is LEVEL and the "equal" claim stands. That is the control the card demands,
-- and it is what keeps this gate from turning every weapon comparison into a
-- non-answer.
-- ───────────────────────────────────────────────────────────────────────────

-- Public: Verdict.beyondResolution(candStats, eqStats): the first word, in a
-- fixed order, whose two values differ by MORE than the tooltip's own step can
-- resolve; nil when every such word is level (or when there is no scale to
-- honour).
--
-- The words are exactly the ones a resolution is MEASURED for, the keys of
-- PERCENT_TO_RATING (Hit and Crit on this tree), SORTED so the answer is
-- repeatable, so the vocabulary cannot drift from the scale it spends, and a
-- word with no factor (a percent that passed through unrounded) is never claimed
-- as a gap here.
--
-- absent == 0 and a non-number == that side's silence, exactly as
-- Verdict.unconfirmedDifference reads them: both are conventions every consumer
-- downstream already uses, and a pair whose difference is only representational
-- must not be closed by this predicate. It returns a WORD, never a verdict:
-- what the caller does with it is the caller's rule.
--
-- THE ABSENT-SCALE DIRECTION, stated because it is a choice and not an accident:
-- a tree with no scale table (or an empty one) gets nil, so the pre-card DPS
-- claim stands. Naming a gap requires a MEASUREMENT, and the scale IS the only
-- thing that can measure one; inventing a step for a tree that lost its scale
-- would be the second epsilon this card forbids. That state cannot exist on a
-- shipped tree (the scale is published above and its two values are pinned by
-- t_ea404bae's battery, whose non-vacuity leg clears it to prove the pin bites),
-- so the fail-open is bounded to a tree that is already red elsewhere.
function Verdict.beyondResolution(candStats, eqStats)
	local scale = rawget(Verdict, "PERCENT_TO_RATING")
	if type(scale) ~= "table" then return nil end
	local words = {}
	for word in pairs(scale) do words[#words + 1] = word end
	if #words == 0 then return nil end
	table.sort(words)
	local cand = type(candStats) == "table" and candStats or {}
	local eq   = type(eqStats)   == "table" and eqStats   or {}
	for _, word in ipairs(words) do
		local c, e = rawget(cand, word), rawget(eq, word)
		if type(c) ~= "number" then c = 0 end
		if type(e) ~= "number" then e = 0 end
		if c ~= e and not Verdict.levelWithinResolution(word, c, e) then
			return word
		end
	end
	return nil
end

-- The refusal's player words, in the unpriced-stat gate's own shape: name the
-- WORD, then say why the answer is not available. It states both halves of what
-- the tool actually knows: the tie on damage per second, and the gap it cannot
-- place, because "cannot judge" on its own reads as a failed read rather than
-- as a comparison this path declines to make.
function Verdict.equalClaimReason(word)
	return "cannot judge: " .. word
		.. " (the weapons tie on damage per second, but their " .. word
		.. " differs by more than the tooltip's step)"
end

-- Public: Verdict.gateCloses(words, class, role, clientRole) — the gate's
-- OWN decision for the COMPARED words of a row: the word it would name, or
-- nil when the pair is not gate-owned. The changed-verdicts sweep calls it
-- to separate the gate's legitimate closures from real ordinal drift (its
-- AC-F) — the SAME code path the verdict uses, not a second copy of the rule
-- in the harness. Only a word on the unconfirmed-unit list closes a row,
-- whatever the weight state (card C1); class/role/clientRole are kept for
-- the callers' signature and are unused.
function Verdict.gateCloses(words, _class, _role, _clientRole)
	if type(words) ~= "table" then return nil end
	local list, seen = {}, {}
	for i = 1, #words do
		local w = words[i]
		if type(w) == "string" and not seen[w] then
			seen[w] = true
			list[#list + 1] = w
		end
	end
	table.sort(list)
	for _, w in ipairs(list) do
		if wordUnpriced(w) then return w end
	end
	return nil
end

-- ── Card t_4e1e1b1d (DD-2): the MAGE higher-of rule ────────────────────────
-- Verbatim from the class article this card cites:
--   "Frostfire Bolt always uses the higher of the Mage's spell damage bonuses
--    to Fire or Frost damage."
-- So on a Mage an item's Fire power and its Frost power are NOT two bonuses
-- added together: the effective bonus is whichever is HIGHER. Scoring them as a
-- sum would double-count (+20 Fire / +20 Frost would read as 40 — AC-C's "scores
-- as 20, not 40"), and scoring them as two independent terms would price a
-- school that cast never uses (AC-C's "Fire +20 / Frost +0 versus Fire +0 /
-- Frost +20 scores LEVEL").
--
-- WHY A PRE-PASS RATHER THAN A TERM INSIDE THE LOOP. max() is not distributive
-- over the per-word sum: the pair's delta is max(c_f, c_fr) - max(e_f, e_fr),
-- which no per-word sum can recover. The pass rewrites BOTH sides onto ONE
-- canonical word — the school carrying the largest of the four numbers, Fire on
-- a tie — carrying that side's max, and nils the other. weightedScore then sums
-- exactly one term for the pair, and the reason names a school the item
-- actually has (a Frost-only item is never called "Fire Power").
--
-- THE PASS IS INERT UNLESS ALL THREE HOLD: the class is MAGE, the two school
-- weights are equal and positive, and at least one side carries a school value.
-- It therefore cannot move a non-Mage row, and a table whose Fire and Frost
-- prices differ is left alone rather than silently using one of the two
-- numbers. When inert it returns the ORIGINAL tables — no copy, no new object —
-- so nothing downstream can observe a different table.
local function mageSchoolCollapse(candStats, eqStats, weights, spec)
	if type(spec) ~= "table" or spec.class ~= "MAGE" then return candStats, eqStats end
	local wf, wfr = rawget(weights, "SPFIRE"), rawget(weights, "SPFROST")
	if type(wf) ~= "number" or type(wfr) ~= "number" then return candStats, eqStats end
	if wf <= 0 or wf ~= wfr then return candStats, eqStats end
	local cand = type(candStats) == "table" and candStats or nil
	local eq   = type(eqStats)   == "table" and eqStats   or nil
	local function num(side, word)
		local v = side and rawget(side, word)
		return type(v) == "number" and v or 0
	end
	local fire, frost = math.max(num(cand, "FirePower"), num(eq, "FirePower")),
		math.max(num(cand, "FrostPower"), num(eq, "FrostPower"))
	if fire == 0 and frost == 0 then return candStats, eqStats end
	local keep = (frost > fire) and "FrostPower" or "FirePower"
	local drop = (keep == "FirePower") and "FrostPower" or "FirePower"
	local function rewrite(side)
		if type(side) ~= "table" then return side end
		local out = {}
		for k, v in pairs(side) do out[k] = v end
		out[keep] = math.max(num(side, "FirePower"), num(side, "FrostPower"))
		out[drop] = nil
		return out
	end
	return rewrite(cand or {}), rewrite(eq or {})
end

-- Score one pair against a validated weights table.
--   returns delta (weighted gain minus weighted loss; > 0 = candidate ahead),
--           disagree (the sum of the ABSOLUTE weighted terms), and the player
--           WORD of the largest weighted gain and of the largest weighted loss
--           (nil when there is none).
-- A term level on both sides — or absent on both — contributes nothing and
-- cannot be named. nil when nothing in the vocabulary moved at all.
-- `spec` is OPTIONAL and read ONLY by the MAGE higher-of pass above (card
-- t_4e1e1b1d); with no spec the sum is exactly what it was before the card.
local function weightedScore(candStats, eqStats, weights, spec)
	local cs, es = mageSchoolCollapse(candStats, eqStats, weights, spec)
	local cand = type(cs) == "table" and cs or {}
	local eq   = type(es) == "table" and es or {}
	local delta, disagree = 0, 0
	local gainWord, lossWord, gainValue, lossValue = nil, nil, 0, 0
	for _, k in ipairs(WEIGHT_KEYS) do
		local word = WEIGHT_WORD[k]
		-- CARD t_ea260b42: A PROOF_EXEMPT WORD IS TIEBREAK-ONLY HERE TOO, so its
		-- price is NOT spent by this subtraction. Armor, Block and WeaponDps are
		-- exempt from the dominance proof (see `Verdict.PROOF_EXEMPT`), and until
		-- this card the weighted layer read their prices anyway — which is how the
		-- same 40 Block came to decide a TRADE-OFF pair ("better on Block — the
		-- weighted gain outweighs the Stamina loss", fixture W4f) while being
		-- invisible on a one-sided one (fixture W4e), and how a WeaponDps price
		-- could be counted twice on the weapon path. The tiebreak at gate 9 is the
		-- ONE place these words may decide a pair; every other decision, including
		-- this one, is made on the priced RANKED words only.
		-- A7(c): WEIGHT_SCHEMA_ONLY is a SEPARATE claim from PROOF_EXEMPT —
		-- BonusArmor and BlockChance are held out of the weighted sum too, so
		-- the schema split alone spends no new number here.
		if not rawget(Verdict.PROOF_EXEMPT, word)
			and not rawget(Verdict.WEIGHT_SCHEMA_ONLY, word) then
			local c, e = rawget(cand, word), rawget(eq, word)
			if k == "SPOW" then
				-- THE SPELL-DAMAGE FOLD (combined spell-line fix, Dec
				-- 2026): SpellDamage has no key of its own --
				-- WEIGHT_KEY_FOR_WORD reads it through SPOW, the mapping
				-- the reverse tier's floored sum already prices by -- so
				-- this term reads BOTH words per side before subtracting.
				-- Without it, the parser's split landing for the combined
				-- sentence (Healing with SpellDamage in the `also` slot)
				-- would price the damage half NOWHERE here: the lump
				-- SpellPower word no longer arrives from that sentence,
				-- and the packs that price SPOW with HEAL 0 (the tank and
				-- damage tables) would see a combined item's spell power
				-- as worth nothing at this seam.
				local cd, ed = rawget(cand, "SpellDamage"),
					rawget(eq, "SpellDamage")
				if cd ~= nil or ed ~= nil then
					c = (c or 0) + (cd or 0)
					e = (e or 0) + (ed or 0)
				end
			end
			if c ~= nil or e ~= nil then
				-- CARD t_43f8cd6f: a hit/crit difference under one tooltip step is
				-- the tooltip's own rounding, not a stat the player has — see
				-- Verdict.TOOLTIP_HALF_STEP_PERCENT. Level it here, at the one
				-- subtraction that prices those two words; every other word's
				-- comparison is untouched (its resolution is nil).
				local d = (c or 0) - (e or 0)
				if Verdict.levelWithinResolution(word, c, e) then d = 0 end
				local term = weights[k] * d
				delta  = delta + term
				disagree = disagree + (term < 0 and -term or term)
				if term > gainValue then gainValue, gainWord = term, word end
				if term < lossValue then lossValue, lossWord = term, word end
			end
		end
	end
	if disagree == 0 then return nil end
	return delta, disagree, gainWord, lossWord
end

-- The largest RAW loss on a relevance-set term, when the weights priced no
-- loss at all. Used for the reason ONLY (never for the verdict): a pair whose
-- weighted terms are all gains or level can still be an ordinal trade-off —
-- two stats down, one up, with the down ones priced at 0 for this spec — and
-- the player must not be told a clean win over an item that drops 8 Intellect.
--
-- A term the candidate does not carry AT ALL is still a loss when the worn item
-- carries it: that is the same absence the dominance test reads as "lesser",
-- and the reason names it as a word (the "absent, never 0" wording rule is
-- about the reason's own printed deltas, not about ranking a loss here).
local function largestRawLossWord(candStats, eqStats, order)
	local cand = type(candStats) == "table" and candStats or {}
	local eq   = type(eqStats)   == "table" and eqStats   or {}
	local worst, worstBy = nil, 0
	for _, word in ipairs(Verdict.relevanceSet(order)) do
		local c, e = rawget(cand, word), rawget(eq, word)
		local lost = nil
		if type(e) == "number" then
			if type(c) == "number" then
				if c < e then lost = e - c end
			else
				lost = e
			end
		end
		if lost ~= nil and lost > worstBy then worstBy, worst = lost, word end
	end
	return worst
end

-- The MIRROR of largestRawLossWord, for the DOWNWARD call (card t_4590ab7e,
-- item 1). The same asymmetry it exists to fix applies to the other side: a
-- weighted loss can be decided by a term the table prices while the OTHER,
-- outweighed term is priced at 0 — a tank losing Stamina on a +7 Strength swap
-- has a weighted loss AND a raw gain the weights never priced. Naming only the
-- loss would print a clean loss over an item that adds 7 Strength, exactly the
-- dishonest wording largestRawLossWord prevents in the other direction.
--
-- The same absence rule: a term the WORN item does not carry AT ALL is still a
-- gain when the candidate carries it. Used for the reason ONLY, never for the
-- verdict.
local function largestRawGainWord(candStats, eqStats, order)
	local cand = type(candStats) == "table" and candStats or {}
	local eq   = type(eqStats)   == "table" and eqStats   or {}
	local best, bestBy = nil, 0
	for _, word in ipairs(Verdict.relevanceSet(order)) do
		local c, e = rawget(cand, word), rawget(eq, word)
		local gained = nil
		if type(c) == "number" then
			if type(e) == "number" then
				if c > e then gained = c - e end
			else
				gained = c
			end
		end
		if gained ~= nil and gained > bestBy then bestBy, best = gained, word end
	end
	return best
end

-- The layer's whole answer, in BOTH directions (card t_4590ab7e, item 1):
--   * the weighted margin CLEARS the threshold in the candidate's favour ->
--     "UPGRADE" + reason;
--   * the weighted margin clears it AGAINST the candidate -> "NOT_UPGRADE" +
--     reason — the symmetric downward call. Before this, a net LOSS of the same
--     magnitude returned nil and the caller kept TRADE_OFF, so the same player
--     saw a clear win called "Upgrade" and an equally clear loss called
--     "Trade-off";
--   * anything else — no move, an exact tie, a margin under the threshold -> nil,
--     and the caller keeps today's TRADE_OFF.
-- ONE threshold constant governs both directions; nothing here adds a second.
local function weightedResolution(candStats, eqStats, spec)
	local threshold = Verdict.WEIGHT_THRESHOLD
	if type(threshold) ~= "number" or threshold ~= threshold then return nil end
	local weights = Verdict.weightsFor(spec and spec.class, spec and spec.role,
		spec and spec.clientRole)
	if weights == nil then return nil end
	local delta, disagree, gainWord, lossWord =
		weightedScore(candStats, eqStats, weights, spec)
	-- A tie (delta == 0), or no move at all (delta == nil), is NOT a widened
	-- verdict in EITHER direction: the two sides are weighted level, and the
	-- caller's TRADE_OFF is the honest reading.
	if delta == nil or delta == 0 then return nil end
	-- The margin is dimensionless (the net divided by the total disagreement), so
	-- the SAME threshold governs a gain and a loss: one number, both directions.
	local margin = (delta < 0 and -delta or delta) / disagree
	if margin < threshold then return nil end
	if delta > 0 then
		-- The why. The deciding GAIN is always named in the same player words the
		-- ordinal reason used. The loss is named too — the largest weighted one
		-- where the table prices one, and otherwise the largest RAW one (see
		-- largestRawLossWord), so a resolved trade-off is never worded as a clean
		-- win. Bare numbers and internal tokens never appear here.
		local reason = winReason(gainWord)
		local loss = lossWord or largestRawLossWord(candStats, eqStats, spec and spec.order)
		if loss ~= nil and loss ~= gainWord then
			reason = reason .. " — the weighted gain outweighs the " .. playerWord(loss) .. " loss"
		end
		return "UPGRADE", reason
	end
	-- The DOWNWARD call (card t_4590ab7e, item 1). The deciding LOSS is named in
	-- the ordinal NOT_UPGRADE vocabulary (loseReason), and the outweighed gain is
	-- named too — the largest weighted one where the table prices one, and
	-- otherwise the largest RAW one (largestRawGainWord) — so a resolved loss is
	-- never worded as a clean loss over an item that clearly adds something.
	local reason = loseReason(lossWord)
	local gain = gainWord or largestRawGainWord(candStats, eqStats, spec and spec.order)
	if gain ~= nil and gain ~= lossWord then
		reason = reason .. " — the weighted loss outweighs the " .. playerWord(gain) .. " gain"
	end
	return "NOT_UPGRADE", reason
end

-- ---- The stat weights (card t_3a744b4a): the ONE scoring path --------------
--
-- WHY THIS EXISTS. The verdict used to be decided by DIRECTION: the dominance
-- test over the relevance set answered "better on some, worse on others" for any
-- pair with one stat up and one stat down, however lopsided. The live case
-- (Retribution paladin, Mightie):
--
--     equipped  Lambent Scale Cloak   19 Armor  +4 Str  +2 Spi
--     hovered   Barkeeper's Cloak     16 Armor  +3 Sta
--     printed   "Trade-off — better on some stats, worse on others"
--
-- -4 Str and -3 Armor for +3 Sta is not a sidegrade on a damage profile. The
-- owner's ruling: a gain in any secondary stat must never, on its own, force a
-- trade-off; weigh the difference and show the secondary as supporting detail.
--
-- WHAT DECIDES NOW. One number:
--
--     weighted = sum over every stat that DIFFERS of (delta x weight(profile, stat))
--
-- and one named noise floor, Verdict.WEIGHT_EPSILON. In order:
--
--     weighted >= +epsilon                         -> UPGRADE
--     weighted <= -epsilon                         -> NOT_UPGRADE (a downgrade)
--     |weighted| < epsilon                          -> damage is TIED, so a
--                                                     profile with ranked
--                                                     tiebreakers answers next
--     ... tied, no tiebreaker decides, mixed signs  -> TRADE_OFF
--     ... tied, no tiebreaker decides, one-way      -> NOT_UPGRADE (no change)
--
-- The tiebreaker tier (card t_c4911603) is an ORDER, not another number: the
-- profile's `tiebreak` list is walked in rank order and the first stat whose two
-- sides differ decides, so no survivability delta can ever outweigh a damage
-- point. When it decides, the verdict keeps its ordinary token and gains the
-- word "tiebreaker" plus the signed deltas — a visibly different answer from a
-- damage upgrade because the gain is not damage.
--
-- "No change" and "downgrade" are the same TOKEN — NOT_UPGRADE, the closed token
-- vocabulary is untouched — and differ only in the player WORD the renderer
-- chooses from the sign of `weighted` (ChestAdvisor.lua, TOOLTIP_UI.weighted).
--
-- THIS IS THE ONLY SCORING PATH. There is no second table, no per-item score and
-- no separate "upgrade score" function anywhere in the addon: a number printed
-- beside a verdict is this number. The documented ORDERS above keep their two
-- jobs (they word a reason, and relevanceSet seeds the tiebreak set) and no
-- longer decide anything.
--
-- <wowhead-priorities-start>
-- THE WEIGHTS. One order-only profile per class AND talent spec, keyed
-- by the same short keys the Gear-for picker uses (ret, arms, fury, …).
-- Wowhead is the SOLE source for every shipped profile (Mightie,
-- 2026-11-11). ForeverDB numeric tables are not shipped.
--
-- Generated by tools/gen_wowhead_priorities.py from
-- data/wowhead_stat_priorities.json (28 Wowhead Forever pages, fetched
-- 2026-11-29), data/leveling_stat_priorities.json, data/dungeon_stat_priorities.json and optional data/wowhead_profile_caveats.json. Re-run
-- the generator after updating any of those files; do not hand-edit this
-- region. A profile.caveat is a one-line note appended to verdicts;
-- it does not change the published order. Remove the entry when the
-- Wowhead page catches up.
--
-- Each profile is kind = "order": walk the published tiers
-- lexicographically, first differing tier decides. Intra-tier bundles
-- use the source-free rule (same direction decides, a conflict is
-- TRADE_OFF, no unit conversion). Caps come from the page itself
-- (melee hit is 8% or 9% depending on the list; several specs have a
-- second cap on the same stat). Leveling-only tagged tiers apply only
-- when the player is below 60. Tanks default to Wowhead's Balanced
-- list (Protection) or Defensive (Feral Bear; that page has no
-- Balanced list). Variants are also in the picker.
--
-- LEVELING CONTEXT (Mightie, 2026-11-29). A pack may also carry a
-- nested `leveling` order from data/leveling_stat_priorities.json. Its
-- order is the spec's line in Mightie's WoW Forever stat priority doc
-- (docs/forever-l60-stat-priorities-2026-11-29.txt); the Icy Veins page,
-- or Mobalytics for Warlock, it first came from stays named as its
-- original source. It is in force when the Context setting is Leveling
-- and the player is below 60 (an unknown level counts as below);
-- Dungeon, Raid and level 60 keep the Wowhead list. Feral Bear's
-- Defensive list is the doc's Survival line and its Offensive list the
-- Threat line. Leveling Hit, Expertise and Defense carry the doc's caps
-- (Mightie, 2026-11-30): Hit at the doc's same-level 5% weapon or 4%
-- spell, Expertise and Defense at the line's number.
--
-- DUNGEON CONTEXT (Mightie, Dec 13, 2026). A pack may also carry a
-- nested `dungeon` order from data/dungeon_stat_priorities.json. It is
-- in force when the Context setting is Dungeon, at any level; Raid, a
-- nil context and level-60 Leveling keep the Wowhead list. A pack may
-- carry one for any spec today: no source publishes a dungeon-only
-- ordered list, so the record itself is the source of record — the
-- spec's Wowhead list adapted to level-62 dungeon bosses (Defense
-- cap 435, melee Hit cap 6% total, spell Hit to 11% total), except
-- the Druid Bear pair, whose dungeon orders are the Dec 13
-- owner-adopted blend. A capped stat may stand twice on such a list, once to
-- its cap and once after it; the walk clamps each swap by the window
-- between the two positions, so movement that crosses the cap is
-- judged at the pre-cap position and only movement wholly above the
-- cap is judged at the post-cap position.
Verdict.WEIGHTS = {
	WARRIOR = {
		arms = {
			name = "Arms",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/warrior/arms/stat-priority-pve-dps",
			updated = "2026-11-04",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
				{ name = "Weapon DPS", stats = { "WeaponDps" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Strength", stats = { "Strength" } },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Attack Power", stats = { "AttackPower" } },
				{ name = "Hit", stats = { "Hit" }, afterPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/warrior/arms/stat-priority-pve-dps (updated 2026-11-04, fetched 2026-11-29). Wowhead Arms Warrior Stat Priority in WoW Forever, by shoop. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Arms",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/arms-warrior-leveling",
				updated = "2026-11-16",
				fetched = "2026-11-29",
				-- order note: The tier order is the Arms Warrior line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Attack Power", stats = { "AttackPower" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/arms-warrior-leveling (updated 2026-11-16, fetched 2026-11-29). Icy Veins Arms Warrior leveling stat priority, by Abide. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Arms (2H): Weapon DPS > Hit 8% > Expertise 6.5% > Crit > Strength > Haste > Agility > Attack Power > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Arms",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Arms Warrior DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon caps move: melee Hit to 6% total, and the white-hit window opens where that cap puts its floor. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Attack Power", stats = { "AttackPower" } },
					{ name = "Hit", stats = { "Hit" }, afterPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Arms Warrior dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon caps applied — melee Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures and the order is the Raid list's.",
			},
		},
		fury = {
			name = "Fury",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/warrior/fury/stat-priority-pve-dps",
			updated = "2026-10-29",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
				{ name = "Weapon DPS", stats = { "WeaponDps" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Strength", stats = { "Strength" } },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Attack Power", stats = { "AttackPower" } },
				{ name = "Hit", stats = { "Hit" }, afterPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/warrior/fury/stat-priority-pve-dps (updated 2026-10-29, fetched 2026-11-29). Wowhead Fury Warrior Stat Priority in WoW Forever, by Babyhoof. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Fury",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/fury-warrior-leveling",
				updated = "2026-11-16",
				fetched = "2026-11-29",
				-- order note: The tier order is the Fury Warrior line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Haste & Agility & Attack Power", stats = { "Haste", "Agility", "AttackPower" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 27, afterPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's second Hit window, after the 5% leveling cap up to 27%
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/fury-warrior-leveling (updated 2026-11-16, fetched 2026-11-29). Icy Veins Fury Warrior leveling stat priority, by Abide. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Fury (dual wield): Weapon DPS (main hand first) > Hit 8% > Expertise 6.5% > Crit > Strength > Haste ≈ Agility ≈ AP ≈ extra Hit (toward 27%) > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Fury",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Fury Warrior DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon caps move: melee Hit to 6% total, and the white-hit window opens where that cap puts its floor. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Attack Power", stats = { "AttackPower" } },
					{ name = "Hit", stats = { "Hit" }, afterPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Fury Warrior dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon caps applied — melee Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures and the order is the Raid list's.",
			},
		},
		prot_defensive = {
			name = "Protection (Defensive)",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/warrior/protection/stat-priority-pve-tank",
			updated = "2026-11-21",
			fetched = "2026-11-29",
			variant = "Defensive",
			tiers = {
				{ name = "Stamina", stats = { "Stamina" } },
				{ name = "Defense", stats = { "Defense" }, capValue = 440, capUnit = "raw" },
				{ name = "Armor", stats = { "Armor" } },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Defense", stats = { "Defense" }, afterValue = 440, capUnit = "raw" },
				{ name = "Parry", stats = { "Parry" } },
				{ name = "Dodge", stats = { "Dodge" } },
				{ name = "Block Value", stats = { "Block" } },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
				{ name = "Block Chance", stats = { "BlockChance" } },
				{ name = "Strength & Attack Power", stats = { "AttackPower", "Strength" } },
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 14, afterPercent = 6.5, valueUnit = "percent" },
				{ name = "Haste", stats = { "Haste" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/warrior/protection/stat-priority-pve-tank (updated 2026-11-21, fetched 2026-11-29). Wowhead Protection Warrior Stat Priority in WoW Forever — Defensive Priority, by Riyani. Cross-check 2026-12-14: Maxroll's Warrior Endgame guide (updated 2026-12-11) prints its own Protection priority — Hit Chance (until 8%), Stamina, Armor, Defense (until 440), Agility, Strength — a six-item summary with no Expertise, Parry, Dodge or Block Value; read and not adopted, because this pack follows Wowhead's full Defensive/Balanced/Offensive variants. Order-only; no invented numeric weights.",
			leveling = {
				name = "Protection (Defensive)",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/protection-warrior-leveling",
				updated = "2026-11-16",
				fetched = "2026-11-29",
				-- order note: The tier order is the Protection Warrior line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Stamina", stats = { "Stamina" } },
					{ name = "Defense", stats = { "Defense" }, capValue = 440, capUnit = "raw" }, -- leveling: the doc's Defense cap
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap
					{ name = "Armor", stats = { "Armor" } },
					{ name = "Agility & Critical Strike Chance", stats = { "Agility", "Crit" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 14, afterPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's second Expertise window, 6.5% to 14%
					{ name = "Parry & Dodge & Block Value", stats = { "Parry", "Dodge", "Block" } },
				},
				source = "https://www.icy-veins.com/wow-forever/protection-warrior-leveling (updated 2026-11-16, fetched 2026-11-29). Icy Veins Protection Warrior leveling stat priority, by Abide. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Protection: Stamina ≈ Defense 440 ≈ Hit 8% ≈ Expertise 6.5% (these four are always at the top; sources order them differently) > Armor > Agility / Crit > Strength > Expertise to 14% > Parry / Dodge / Block Value. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Protection (Defensive)",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Mightie, Dec 13, 2026): the Protection Warrior Defensive DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid (Defensive) order and moves only what the level-62 dungeon caps move: Defense to 435 (level-62 crit immunity, standing twice — to the cap and after it — so a swap is judged pre-cap whenever either side is below it), melee Hit to 6% total. Expertise runs the soft cap at 6.5% then the hard cap at 14%. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Stamina", stats = { "Stamina" } },
					{ name = "Defense", stats = { "Defense" }, capValue = 435, capUnit = "raw" },
					{ name = "Armor", stats = { "Armor" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Defense", stats = { "Defense" }, afterValue = 435, capUnit = "raw" },
					{ name = "Parry", stats = { "Parry" } },
					{ name = "Dodge", stats = { "Dodge" } },
					{ name = "Block Value", stats = { "Block" } },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Block Chance", stats = { "BlockChance" } },
					{ name = "Strength & Attack Power", stats = { "AttackPower", "Strength" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 14, afterPercent = 6.5, valueUnit = "percent" },
					{ name = "Haste", stats = { "Haste" } },
				},
				source = "Protection Warrior Defensive dungeon order (Dec 13, 2026): the pack's own Raid (Defensive) list with the level-62 dungeon caps applied — Defense 435, melee Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures. Order-only; no invented numeric weights.",
			},
		},
		prot = {
			name = "Protection",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/warrior/protection/stat-priority-pve-tank",
			updated = "2026-11-21",
			fetched = "2026-11-29",
			variant = "Balanced",
			tiers = {
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
				{ name = "Stamina", stats = { "Stamina" } },
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 14, afterPercent = 6.5, valueUnit = "percent" },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Armor", stats = { "Armor" } },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Block Value", stats = { "Block" } },
				{ name = "Strength & Attack Power", stats = { "AttackPower", "Strength" } },
				{ name = "Defense", stats = { "Defense" }, capValue = 440, capUnit = "raw" },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Defense", stats = { "Defense" }, afterValue = 440, capUnit = "raw" },
				{ name = "Parry", stats = { "Parry" } },
				{ name = "Dodge", stats = { "Dodge" } },
				{ name = "Block Chance", stats = { "BlockChance" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/warrior/protection/stat-priority-pve-tank (updated 2026-11-21, fetched 2026-11-29). Wowhead Protection Warrior Stat Priority in WoW Forever — Balanced Priority, by Riyani. Cross-check 2026-12-14: Maxroll's Warrior Endgame guide (updated 2026-12-11) prints its own Protection priority — Hit Chance (until 8%), Stamina, Armor, Defense (until 440), Agility, Strength — a six-item summary with no Expertise, Parry, Dodge or Block Value; read and not adopted, because this pack follows Wowhead's full Defensive/Balanced/Offensive variants. Order-only; no invented numeric weights.",
			leveling = {
				name = "Protection",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/protection-warrior-leveling",
				updated = "2026-11-16",
				fetched = "2026-11-29",
				-- order note: The tier order is the Protection Warrior line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Stamina", stats = { "Stamina" } },
					{ name = "Defense", stats = { "Defense" }, capValue = 440, capUnit = "raw" }, -- leveling: the doc's Defense cap
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap
					{ name = "Armor", stats = { "Armor" } },
					{ name = "Agility & Critical Strike Chance", stats = { "Agility", "Crit" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 14, afterPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's second Expertise window, 6.5% to 14%
					{ name = "Parry & Dodge & Block Value", stats = { "Parry", "Dodge", "Block" } },
				},
				source = "https://www.icy-veins.com/wow-forever/protection-warrior-leveling (updated 2026-11-16, fetched 2026-11-29). Icy Veins Protection Warrior leveling stat priority, by Abide. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Protection: Stamina ≈ Defense 440 ≈ Hit 8% ≈ Expertise 6.5% (these four are always at the top; sources order them differently) > Armor > Agility / Crit > Strength > Expertise to 14% > Parry / Dodge / Block Value. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Protection",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Mightie, Dec 13, 2026): the Protection Warrior Balanced DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid (Balanced) order and moves only what the level-62 dungeon caps move: Defense to 435 (level-62 crit immunity, standing twice — to the cap and after it — so a swap is judged pre-cap whenever either side is below it), melee Hit to 6% total. Expertise runs the soft cap at 6.5% then the hard cap at 14%. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Stamina", stats = { "Stamina" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 14, afterPercent = 6.5, valueUnit = "percent" },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Armor", stats = { "Armor" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Block Value", stats = { "Block" } },
					{ name = "Strength & Attack Power", stats = { "AttackPower", "Strength" } },
					{ name = "Defense", stats = { "Defense" }, capValue = 435, capUnit = "raw" },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Defense", stats = { "Defense" }, afterValue = 435, capUnit = "raw" },
					{ name = "Parry", stats = { "Parry" } },
					{ name = "Dodge", stats = { "Dodge" } },
					{ name = "Block Chance", stats = { "BlockChance" } },
				},
				source = "Protection Warrior Balanced dungeon order (Dec 13, 2026): the pack's own Raid (Balanced) list with the level-62 dungeon caps applied — Defense 435, melee Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures. Order-only; no invented numeric weights.",
			},
		},
		prot_offensive = {
			name = "Protection (Offensive)",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/warrior/protection/stat-priority-pve-tank",
			updated = "2026-11-21",
			fetched = "2026-11-29",
			variant = "Offensive",
			tiers = {
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 14, afterPercent = 6.5, valueUnit = "percent" },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Strength & Attack Power", stats = { "AttackPower", "Strength" } },
				{ name = "Stamina", stats = { "Stamina" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Block Value", stats = { "Block" } },
				{ name = "Defense", stats = { "Defense" }, capValue = 440, capUnit = "raw" },
				{ name = "Armor", stats = { "Armor" } },
				{ name = "Defense", stats = { "Defense" }, afterValue = 440, capUnit = "raw" },
				{ name = "Parry", stats = { "Parry" } },
				{ name = "Dodge", stats = { "Dodge" } },
				{ name = "Block Chance", stats = { "BlockChance" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/warrior/protection/stat-priority-pve-tank (updated 2026-11-21, fetched 2026-11-29). Wowhead Protection Warrior Stat Priority in WoW Forever — Offensive Priority, by Riyani. Cross-check 2026-12-14: Maxroll's Warrior Endgame guide (updated 2026-12-11) prints its own Protection priority — Hit Chance (until 8%), Stamina, Armor, Defense (until 440), Agility, Strength — a six-item summary with no Expertise, Parry, Dodge or Block Value; read and not adopted, because this pack follows Wowhead's full Defensive/Balanced/Offensive variants. Order-only; no invented numeric weights.",
			leveling = {
				name = "Protection (Offensive)",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/protection-warrior-leveling",
				updated = "2026-11-16",
				fetched = "2026-11-29",
				-- order note: The tier order is the Protection Warrior line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Stamina", stats = { "Stamina" } },
					{ name = "Defense", stats = { "Defense" }, capValue = 440, capUnit = "raw" }, -- leveling: the doc's Defense cap
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap
					{ name = "Armor", stats = { "Armor" } },
					{ name = "Agility & Critical Strike Chance", stats = { "Agility", "Crit" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 14, afterPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's second Expertise window, 6.5% to 14%
					{ name = "Parry & Dodge & Block Value", stats = { "Parry", "Dodge", "Block" } },
				},
				source = "https://www.icy-veins.com/wow-forever/protection-warrior-leveling (updated 2026-11-16, fetched 2026-11-29). Icy Veins Protection Warrior leveling stat priority, by Abide. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Protection: Stamina ≈ Defense 440 ≈ Hit 8% ≈ Expertise 6.5% (these four are always at the top; sources order them differently) > Armor > Agility / Crit > Strength > Expertise to 14% > Parry / Dodge / Block Value. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Protection (Offensive)",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Mightie, Dec 13, 2026): the Protection Warrior Offensive DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid (Offensive) order and moves only what the level-62 dungeon caps move: Defense to 435 (level-62 crit immunity, standing twice — to the cap and after it — so a swap is judged pre-cap whenever either side is below it), melee Hit to 6% total. Expertise runs the soft cap at 6.5% then the hard cap at 14%. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 14, afterPercent = 6.5, valueUnit = "percent" },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Strength & Attack Power", stats = { "AttackPower", "Strength" } },
					{ name = "Stamina", stats = { "Stamina" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Block Value", stats = { "Block" } },
					{ name = "Defense", stats = { "Defense" }, capValue = 435, capUnit = "raw" },
					{ name = "Armor", stats = { "Armor" } },
					{ name = "Defense", stats = { "Defense" }, afterValue = 435, capUnit = "raw" },
					{ name = "Parry", stats = { "Parry" } },
					{ name = "Dodge", stats = { "Dodge" } },
					{ name = "Block Chance", stats = { "BlockChance" } },
				},
				source = "Protection Warrior Offensive dungeon order (Dec 13, 2026): the pack's own Raid (Offensive) list with the level-62 dungeon caps applied — Defense 435, melee Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures. Order-only; no invented numeric weights.",
			},
		},
	},
	PALADIN = {
		holy = {
			name = "Holy",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/paladin/holy/stat-priority-pve-healer",
			updated = "2026-10-29",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Healing Power", stats = { "Healing" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "MP5", stats = { "MP5" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Spirit", stats = { "Spirit" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/paladin/holy/stat-priority-pve-healer (updated 2026-10-29, fetched 2026-11-29). Wowhead Holy Paladin Stat Priority in WoW Forever, by Harreks. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Holy",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/holy-paladin-leveling",
				updated = "2026-11-16",
				fetched = "2026-11-29",
				-- order note: The tier order is the Holy Paladin line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Healing Power", stats = { "Healing" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "MP5", stats = { "MP5" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/holy-paladin-leveling (updated 2026-11-16, fetched 2026-11-29). Icy Veins Holy Paladin leveling stat priority, by Mytholxgy. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Holy: Healing Power > Crit > Intellect > MP5 > Haste > Spirit > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Holy",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Holy Paladin DUNGEON order. No source publishes a dungeon-only ordered list, so this is the pack's own Raid list verbatim: a healer list carries no Hit, Defense or Expertise cap, so the level-62 dungeon figures move nothing. The order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Healing Power", stats = { "Healing" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "MP5", stats = { "MP5" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Holy Paladin dungeon order (Dec 13, 2026): the pack's own Raid list, which this spec's Dungeon list shares — healer lists carry no caps, so nothing moves with the context. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the order is the Raid list's, unchanged.",
			},
		},
		prot_defensive = {
			name = "Protection (Defensive)",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/paladin/protection/stat-priority-pve-tank",
			updated = "2026-10-28",
			fetched = "2026-11-29",
			variant = "Defensive",
			tiers = {
				{ name = "Stamina", stats = { "Stamina" } },
				{ name = "Defense", stats = { "Defense" }, capValue = 440, capUnit = "raw" },
				{ name = "Armor", stats = { "Armor" } },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Block Chance", stats = { "BlockChance" } },
				{ name = "Defense", stats = { "Defense" }, afterValue = 440, capUnit = "raw" },
				{ name = "Spell Damage", stats = { "SpellPower", "SpellDamage", "HolyPower" } },
				{ name = "Parry", stats = { "Parry" } },
				{ name = "Dodge", stats = { "Dodge" } },
				{ name = "Strength", stats = { "Strength" } },
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Hit", stats = { "Hit" }, capPercent = 17, afterPercent = 8, hitKind = "spell", ratingPerPercent = 10 },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 14, afterPercent = 6.5, valueUnit = "percent" },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Intellect", stats = { "Intellect" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/paladin/protection/stat-priority-pve-tank (updated 2026-10-28, fetched 2026-11-29). Wowhead Protection Paladin Stat Priority in WoW Forever — Defensive Priority, by Riyani. Cross-check 2026-12-14: Maxroll's Paladin Endgame guide (updated 2026-12-11) prints its own Protection priority — Hit Chance (until 8%), Stamina, Defense (until 440), Spell Power, Agility, Intellect, Strength — which ranks Intellect above Strength; read and not adopted, because this pack keeps Wowhead's tail with Intellect dead last (Jeremy, Dec 13, 2026). Order-only; no invented numeric weights.",
			leveling = {
				name = "Protection (Defensive)",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/protection-paladin-leveling",
				updated = "2026-11-16",
				fetched = "2026-11-29",
				-- order note: DIRECTIONAL (Mightie, Dec 13, 2026): the tier order is the Protection Paladin LEVELING amendment line of Mightie's WoW Forever level 60 PvE stat priority doc (docs/forever-l60-stat-priorities-2026-11-29.txt, amended Dec 13, 2026), which supersedes the Dec 6, 2026 amendment line for leveling only. The order is the Dec 13, 2026 Prot priorities review: Stamina > Spell Power > Defense > Armor > Hit (the same-level 5% weapon cap) > Block Chance > Expertise (6.5%) > Intellect > Parry / Dodge (tied) > Agility > Crit > Haste > Strength / Weapon Damage (tied, bottom). Defense stands third and FLAT — one position, no cap chase while leveling; the 440 on its tier is the doc's standing Defense cap (Mightie, 2026-11-30), inert below 60, and the list hands back to the endgame list at 60 in any case. Armor is ranked now (Maxroll's defensive leveling list puts it third; the Dec 6 line did not name it, so it was unranked). Expertise holds its place across the whole 1-60 range: a no-op where no item carries it. Spirit is not on the line: for Protection it is dead (mana comes from Shield Specialization block procs), and Healing Power and HP5 are ranked by no source, so all three are unranked while leveling. As written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier; a capped stat tied with others takes its own tier (the generator's standing rule). The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from.
				tiers = {
					{ name = "Stamina", stats = { "Stamina" } },
					{ name = "Spell Damage", stats = { "SpellPower", "SpellDamage", "HolyPower" } },
					{ name = "Defense", stats = { "Defense" }, capValue = 440, capUnit = "raw" }, -- leveling: the doc's Defense cap
					{ name = "Armor", stats = { "Armor" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Block Chance", stats = { "BlockChance" } },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Avoidance", stats = { "Parry", "Dodge" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Strength & Weapon DPS", stats = { "Strength", "WeaponDps" } },
				},
				source = "https://www.icy-veins.com/wow-forever/protection-paladin-leveling (updated 2026-11-16, fetched 2026-11-29). Icy Veins Protection Paladin leveling stat priority, by Mytholxgy. Order from Mightie's WoW Forever level 60 PvE stat priority doc (compiled 2026-11-29; the Protection leveling amendment line of Dec 13, 2026 carries the Dec 2026 Prot priorities review — Wowhead and Maxroll Forever Protection guides lead, the published weight sets corroborate, Gemini Neon's rulings adopted by Mightie the same day — DIRECTIONAL): Protection (leveling — Dec 13, 2026 amendment): Stamina > Spell Power > Defense > Armor > Hit 5% > Block Chance > Expertise 6.5% > Intellect > Parry / Dodge > Agility > Crit > Haste > Strength / Weapon Damage. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Protection (Defensive)",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Mightie, Dec 13, 2026): the Protection Paladin Defensive DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid (Defensive) order and moves only what the level-62 dungeon caps move: Defense to 435 (level-62 crit immunity, standing twice — to the cap and after it — so a swap is judged pre-cap whenever either side is below it), melee Hit to 6% total. Block Chance stands ahead of Expertise, and Parry / Dodge tie. Intellect stands dead last, the Dec 13 baseline. Defense stands twice, as on the Balanced list. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Stamina", stats = { "Stamina" } },
					{ name = "Defense", stats = { "Defense" }, capValue = 435, capUnit = "raw" },
					{ name = "Armor", stats = { "Armor" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Block Chance", stats = { "BlockChance" } },
					{ name = "Defense", stats = { "Defense" }, afterValue = 435, capUnit = "raw" },
					{ name = "Spell Damage", stats = { "SpellDamage", "SpellPower", "HolyPower" } },
					{ name = "Avoidance", stats = { "Parry", "Dodge" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 11, afterPercent = 6, hitKind = "spell", ratingPerPercent = 10 },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Intellect", stats = { "Intellect" } },
				},
				source = "Protection Paladin Defensive dungeon order (Dec 13, 2026): the pack's own Raid (Defensive) list with the level-62 dungeon caps applied — Defense 435, melee Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures. Order-only; no invented numeric weights.",
			},
		},
		prot = {
			name = "Protection",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/paladin/protection/stat-priority-pve-tank",
			updated = "2026-10-28",
			fetched = "2026-11-29",
			variant = "Balanced",
			tiers = {
				{ name = "Stamina", stats = { "Stamina" } },
				{ name = "Spell Damage", stats = { "SpellPower", "SpellDamage", "HolyPower" } },
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Defense", stats = { "Defense" }, capValue = 440, capUnit = "raw" },
				{ name = "Armor", stats = { "Armor" } },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Block Chance", stats = { "BlockChance" } },
				{ name = "Defense", stats = { "Defense" }, afterValue = 440, capUnit = "raw" },
				{ name = "Parry", stats = { "Parry" } },
				{ name = "Dodge", stats = { "Dodge" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Hit", stats = { "Hit" }, capPercent = 17, afterPercent = 8, hitKind = "spell", ratingPerPercent = 10 },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 14, afterPercent = 6.5, valueUnit = "percent" },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Strength", stats = { "Strength" } },
				{ name = "Intellect", stats = { "Intellect" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/paladin/protection/stat-priority-pve-tank (updated 2026-10-28, fetched 2026-11-29). Wowhead Protection Paladin Stat Priority in WoW Forever — Balanced Priority, by Riyani. Cross-check 2026-12-14: Maxroll's Paladin Endgame guide (updated 2026-12-11) prints its own Protection priority — Hit Chance (until 8%), Stamina, Defense (until 440), Spell Power, Agility, Intellect, Strength — which ranks Intellect above Strength; read and not adopted, because this pack keeps Wowhead's tail with Intellect dead last (Jeremy, Dec 13, 2026). Order-only; no invented numeric weights.",
			leveling = {
				name = "Protection",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/protection-paladin-leveling",
				updated = "2026-11-16",
				fetched = "2026-11-29",
				-- order note: DIRECTIONAL (Mightie, Dec 13, 2026): the tier order is the Protection Paladin LEVELING amendment line of Mightie's WoW Forever level 60 PvE stat priority doc (docs/forever-l60-stat-priorities-2026-11-29.txt, amended Dec 13, 2026), which supersedes the Dec 6, 2026 amendment line for leveling only. The order is the Dec 13, 2026 Prot priorities review: Stamina > Spell Power > Defense > Armor > Hit (the same-level 5% weapon cap) > Block Chance > Expertise (6.5%) > Intellect > Parry / Dodge (tied) > Agility > Crit > Haste > Strength / Weapon Damage (tied, bottom). Defense stands third and FLAT — one position, no cap chase while leveling; the 440 on its tier is the doc's standing Defense cap (Mightie, 2026-11-30), inert below 60, and the list hands back to the endgame list at 60 in any case. Armor is ranked now (Maxroll's defensive leveling list puts it third; the Dec 6 line did not name it, so it was unranked). Expertise holds its place across the whole 1-60 range: a no-op where no item carries it. Spirit is not on the line: for Protection it is dead (mana comes from Shield Specialization block procs), and Healing Power and HP5 are ranked by no source, so all three are unranked while leveling. As written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier; a capped stat tied with others takes its own tier (the generator's standing rule). The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from.
				tiers = {
					{ name = "Stamina", stats = { "Stamina" } },
					{ name = "Spell Damage", stats = { "SpellPower", "SpellDamage", "HolyPower" } },
					{ name = "Defense", stats = { "Defense" }, capValue = 440, capUnit = "raw" }, -- leveling: the doc's Defense cap
					{ name = "Armor", stats = { "Armor" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Block Chance", stats = { "BlockChance" } },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Avoidance", stats = { "Parry", "Dodge" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Strength & Weapon DPS", stats = { "Strength", "WeaponDps" } },
				},
				source = "https://www.icy-veins.com/wow-forever/protection-paladin-leveling (updated 2026-11-16, fetched 2026-11-29). Icy Veins Protection Paladin leveling stat priority, by Mytholxgy. Order from Mightie's WoW Forever level 60 PvE stat priority doc (compiled 2026-11-29; the Protection leveling amendment line of Dec 13, 2026 carries the Dec 2026 Prot priorities review — Wowhead and Maxroll Forever Protection guides lead, the published weight sets corroborate, Gemini Neon's rulings adopted by Mightie the same day — DIRECTIONAL): Protection (leveling — Dec 13, 2026 amendment): Stamina > Spell Power > Defense > Armor > Hit 5% > Block Chance > Expertise 6.5% > Intellect > Parry / Dodge > Agility > Crit > Haste > Strength / Weapon Damage. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Protection",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Mightie, Dec 13, 2026): the Protection Paladin DUNGEON order — Wowhead's Forever Protection Balanced list (the pack's own endgame list) adapted to level-62 dungeon bosses, per the Dec 13, 2026 Prot priorities review with Gemini Neon's corrections, adopted by the owner the same day. No source publishes a dungeon-only ordered list; the adaptation moves only what the dungeon caps and the review's rulings move: melee Hit caps at 6% total (level-62), Defense at 435 (level-62 crit immunity), the spell Hit window runs to 11% total, Block Chance stands ahead of Expertise, and Parry / Dodge tie. Intellect stands dead last, below Strength — the exact tail of Wowhead's Balanced list and of the pack's own shipped Raid list, both of which end Strength above Intellect. Both lead sources bury Intellect for Protection (Maxroll ranks it below Agility; Wowhead ranks it last), and the review's first draft, which stood it eighth, was the reviewer's own deviation from both. The owner's first correction (Dec 13, 2026) stood it just above Strength, but that placement failed its acceptance drive: the walk's minor-loss relief forgives a loss only on a profile's LAST tier (Verdict.MINOR_LOSS_BOTTOM_TIERS = 1), so second-from-bottom Intellect still let a 9-point Intellect loss refuse the Jailer's Discarded Chain pair the owner ruled on Dec 8, 2026. The reviewer had assumed lower-tier stats shared softer fence handling rather than forgiveness being gated strictly to the bottom slot — the miss was the reviewer's, caught by the builder — and the owner's Option A ruling of Dec 13, 2026 stands Intellect dead last, restoring the Dec 8 reads through the identical mechanism that produced them, with the Dungeon tail in exact parity with Raid. (A bundled bottom tier tying Intellect with Strength was considered and parked: it stays a possible future follow-up for Dungeon and Raid together, not this list alone.) Defense stands twice, as on the Balanced list: to the cap at fourth, and after the cap behind Agility — a swap is judged at the pre-cap position whenever either side of it is below the cap, and at the post-cap position only when both sides stay capped, so a swap can never quietly drop the tank under crit immunity. Weapon DPS, Spirit, Healing Power and HP5 are unranked, as on the Balanced list.
				tiers = {
					{ name = "Stamina", stats = { "Stamina" } },
					{ name = "Spell Damage", stats = { "SpellPower", "SpellDamage", "HolyPower" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Defense", stats = { "Defense" }, capValue = 435, capUnit = "raw" },
					{ name = "Armor", stats = { "Armor" } },
					{ name = "Block Chance", stats = { "BlockChance" } },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Defense", stats = { "Defense" }, afterValue = 435, capUnit = "raw" },
					{ name = "Avoidance", stats = { "Parry", "Dodge" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 11, afterPercent = 6, hitKind = "spell", ratingPerPercent = 10 },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Intellect", stats = { "Intellect" } },
				},
				source = "Protection Paladin dungeon order (Dec 13, 2026): Wowhead's Forever Protection Paladin Balanced list (https://www.wowhead.com/forever/guide/classes/paladin/protection/stat-priority-pve-tank, updated 2026-10-28) adapted to level-62 dungeon bosses — Defense cap 435, melee Hit cap 6% total, spell Hit to 11% total — with Gemini Neon's corrections and the owner's adoption, Dec 13, 2026. DIRECTIONAL: no source publishes a dungeon-only ordered list; the caps are the level-62 figures in Wowhead's cap table. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights.",
			},
		},
		prot_offensive = {
			name = "Protection (Offensive)",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/paladin/protection/stat-priority-pve-tank",
			updated = "2026-10-28",
			fetched = "2026-11-29",
			variant = "Offensive",
			tiers = {
				{ name = "Spell Damage", stats = { "SpellPower", "SpellDamage", "HolyPower" } },
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Stamina", stats = { "Stamina" } },
				{ name = "Hit", stats = { "Hit" }, capPercent = 17, afterPercent = 8, hitKind = "spell", ratingPerPercent = 10 },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 14, afterPercent = 6.5, valueUnit = "percent" },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Strength", stats = { "Strength" } },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Defense", stats = { "Defense" }, capValue = 440, capUnit = "raw" },
				{ name = "Armor", stats = { "Armor" } },
				{ name = "Block Chance", stats = { "BlockChance" } },
				{ name = "Defense", stats = { "Defense" }, afterValue = 440, capUnit = "raw" },
				{ name = "Parry", stats = { "Parry" } },
				{ name = "Dodge", stats = { "Dodge" } },
				{ name = "Intellect", stats = { "Intellect" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/paladin/protection/stat-priority-pve-tank (updated 2026-10-28, fetched 2026-11-29). Wowhead Protection Paladin Stat Priority in WoW Forever — Offensive Priority, by Riyani. Cross-check 2026-12-14: Maxroll's Paladin Endgame guide (updated 2026-12-11) prints its own Protection priority — Hit Chance (until 8%), Stamina, Defense (until 440), Spell Power, Agility, Intellect, Strength — which ranks Intellect above Strength; read and not adopted, because this pack keeps Wowhead's tail with Intellect dead last (Jeremy, Dec 13, 2026). Order-only; no invented numeric weights.",
			leveling = {
				name = "Protection (Offensive)",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/protection-paladin-leveling",
				updated = "2026-11-16",
				fetched = "2026-11-29",
				-- order note: DIRECTIONAL (Mightie, Dec 13, 2026): the tier order is the Protection Paladin LEVELING amendment line of Mightie's WoW Forever level 60 PvE stat priority doc (docs/forever-l60-stat-priorities-2026-11-29.txt, amended Dec 13, 2026), which supersedes the Dec 6, 2026 amendment line for leveling only. The order is the Dec 13, 2026 Prot priorities review: Stamina > Spell Power > Defense > Armor > Hit (the same-level 5% weapon cap) > Block Chance > Expertise (6.5%) > Intellect > Parry / Dodge (tied) > Agility > Crit > Haste > Strength / Weapon Damage (tied, bottom). Defense stands third and FLAT — one position, no cap chase while leveling; the 440 on its tier is the doc's standing Defense cap (Mightie, 2026-11-30), inert below 60, and the list hands back to the endgame list at 60 in any case. Armor is ranked now (Maxroll's defensive leveling list puts it third; the Dec 6 line did not name it, so it was unranked). Expertise holds its place across the whole 1-60 range: a no-op where no item carries it. Spirit is not on the line: for Protection it is dead (mana comes from Shield Specialization block procs), and Healing Power and HP5 are ranked by no source, so all three are unranked while leveling. As written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier; a capped stat tied with others takes its own tier (the generator's standing rule). The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from.
				tiers = {
					{ name = "Stamina", stats = { "Stamina" } },
					{ name = "Spell Damage", stats = { "SpellPower", "SpellDamage", "HolyPower" } },
					{ name = "Defense", stats = { "Defense" }, capValue = 440, capUnit = "raw" }, -- leveling: the doc's Defense cap
					{ name = "Armor", stats = { "Armor" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Block Chance", stats = { "BlockChance" } },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Avoidance", stats = { "Parry", "Dodge" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Strength & Weapon DPS", stats = { "Strength", "WeaponDps" } },
				},
				source = "https://www.icy-veins.com/wow-forever/protection-paladin-leveling (updated 2026-11-16, fetched 2026-11-29). Icy Veins Protection Paladin leveling stat priority, by Mytholxgy. Order from Mightie's WoW Forever level 60 PvE stat priority doc (compiled 2026-11-29; the Protection leveling amendment line of Dec 13, 2026 carries the Dec 2026 Prot priorities review — Wowhead and Maxroll Forever Protection guides lead, the published weight sets corroborate, Gemini Neon's rulings adopted by Mightie the same day — DIRECTIONAL): Protection (leveling — Dec 13, 2026 amendment): Stamina > Spell Power > Defense > Armor > Hit 5% > Block Chance > Expertise 6.5% > Intellect > Parry / Dodge > Agility > Crit > Haste > Strength / Weapon Damage. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Protection (Offensive)",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Mightie, Dec 13, 2026): the Protection Paladin Offensive DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid (Offensive) order and moves only what the level-62 dungeon caps move: Defense to 435 (level-62 crit immunity, standing twice — to the cap and after it — so a swap is judged pre-cap whenever either side is below it), melee Hit to 6% total. Block Chance stands ahead of Expertise, and Parry / Dodge tie. Intellect stands dead last, the Dec 13 baseline. Defense stands twice, as on the Balanced list. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Spell Damage", stats = { "SpellDamage", "SpellPower", "HolyPower" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Stamina", stats = { "Stamina" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 11, afterPercent = 6, hitKind = "spell", ratingPerPercent = 10 },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Defense", stats = { "Defense" }, capValue = 435, capUnit = "raw" },
					{ name = "Armor", stats = { "Armor" } },
					{ name = "Block Chance", stats = { "BlockChance" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Defense", stats = { "Defense" }, afterValue = 435, capUnit = "raw" },
					{ name = "Avoidance", stats = { "Parry", "Dodge" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Intellect", stats = { "Intellect" } },
				},
				source = "Protection Paladin Offensive dungeon order (Dec 13, 2026): the pack's own Raid (Offensive) list with the level-62 dungeon caps applied — Defense 435, melee Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures. Order-only; no invented numeric weights.",
			},
		},
		ret = {
			name = "Retribution",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/paladin/retribution/stat-priority-pve-dps",
			updated = "2026-11-23",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 }, -- numbered list omits the cap wording; the same page states this cap (8%)
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
				{ name = "Weapon DPS", stats = { "WeaponDps" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Weapon Skill", stats = { "WeaponSkill" } },
				{ name = "Strength", stats = { "Strength" } },
				{ name = "Spell Damage", stats = { "SpellDamage", "SpellPower", "HolyPower" } },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Attack Power", stats = { "AttackPower" } },
				{ name = "Spell Penetration", stats = { "SpellPenetration" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			-- The source page's own notes name why Intellect is ranked:
			-- "Champion of the Light currently converts 60% of Intellect
			-- to Spell Power at 3/3" (data/wowhead_stat_priorities.md,
			-- the Retribution section of the page transcribed). Jeremy,
			-- Dec 5, 2026: where Intellect decides on this list, the
			-- reason line says so (Verdict.orderReason); the detail's
			-- decidedBy keeps the bare word.
			intellectCotl = true,
			source = "https://www.wowhead.com/forever/guide/classes/paladin/retribution/stat-priority-pve-dps (updated 2026-11-23, fetched 2026-11-29). Wowhead Retribution Paladin Stat Priority in WoW Forever, by Surveillant. The page is built from third-party simulator data and says to expect it to shift over time. Order-only; no invented numeric weights.",
			leveling = {
				name = "Retribution",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/retribution-paladin-leveling",
				updated = "2026-11-15",
				fetched = "2026-11-29",
				-- order note: The tier order is the Retribution Paladin line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap
					{ name = "Strength & Spell Damage & Holy Damage", stats = { "Strength", "SpellPower", "SpellDamage", "HolyPower" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Agility & Attack Power", stats = { "Agility", "AttackPower" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				-- The compiled priorities doc this order is transcribed
				-- from names why Intellect is ranked, in its Retribution
				-- notes: "Champion of the Light converts 60% of Intellect
				-- to Spell Power" (docs/forever-l60-stat-priorities-
				-- 2026-11-29.txt). Same ruling as the endgame list:
				-- Verdict.orderReason annotates a deciding Intellect;
				-- detail.decidedBy keeps the bare word.
				intellectCotl = true,
				source = "https://www.icy-veins.com/wow-forever/retribution-paladin-leveling (updated 2026-11-15, fetched 2026-11-29). Icy Veins Retribution Paladin leveling stat priority, by Meyra. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Retribution (2H): Weapon damage > Hit 8% > Expertise 6.5% > Strength ≈ Spell Power > Intellect > Crit > Agility / AP > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Retribution",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Retribution Paladin DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon caps move: melee Hit to 6% total, Expertise at its 6.5% soft cap. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Weapon Skill", stats = { "WeaponSkill" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Spell Damage", stats = { "SpellDamage", "SpellPower", "HolyPower" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Attack Power", stats = { "AttackPower" } },
					{ name = "Spell Penetration", stats = { "SpellPenetration" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				-- The same ruling reaches this list in Dungeon context: Champion of
				-- the Light converts 60% of Intellect to Spell Power at 3/3, which is
				-- why the spec's Raid list ranks Intellect, and the Dungeon block
				-- mirrors that list. Jeremy, Dec 5, 2026 (extended to the Dungeon block
				-- with the healer/physical family, Dec 13, 2026): where Intellect
				-- decides, Verdict.orderReason says it is ranked for Champion of the
				-- Light; detail.decidedBy keeps the bare word.
				intellectCotl = true,
				source = "Retribution Paladin dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon caps applied — melee Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures and the order is the Raid list's.",
			},
		},
	},
	DRUID = {
		balance = {
			name = "Balance",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/druid/balance/stat-priority-pve-dps",
			updated = "2026-10-30",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 17, hitKind = "spell", ratingPerPercent = 10 }, -- page states a from-gear hit target (talents cover the rest); clamp the player's total hit, which already includes talents, at the 17% cap stated on the page
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Spell Damage", stats = { "SpellDamage", "SpellPower" } },
				{ name = "Arcane Damage", stats = { "ArcanePower" } },
				{ name = "Nature Damage", stats = { "NaturePower" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Spell Penetration", stats = { "SpellPenetration" } },
				{ name = "Spirit", stats = { "Spirit" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/druid/balance/stat-priority-pve-dps (updated 2026-10-30, fetched 2026-11-29). Wowhead Balance Druid Stat Priority in WoW Forever, by DrWonder. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Balance",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/balance-druid-leveling",
				updated = "2026-11-04",
				fetched = "2026-11-29",
				-- order note: The tier order is the Balance Druid line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 4, hitKind = "spell", ratingPerPercent = 10 }, -- leveling: the doc's same-level spell hit cap (Mightie, 2026-11-30)
					{ name = "Spell Damage", stats = { "SpellPower", "SpellDamage" } },
					{ name = "Arcane Damage", stats = { "ArcanePower" } },
					{ name = "Nature Damage", stats = { "NaturePower" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Spell Penetration", stats = { "SpellPenetration" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spirit & MP5", stats = { "Spirit", "MP5" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/balance-druid-leveling (updated 2026-11-04, fetched 2026-11-29). Icy Veins Balance Druid leveling stat priority, by Voulk. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Balance: Hit 17% (Nature's Reach gives 4%) > Spell Power (generic > Arcane > Nature) > Crit > Haste > Spell Piercing > Intellect > Spirit / MP5 > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Balance",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Balance Druid DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon cap moves: spell Hit to 6% total. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "spell", ratingPerPercent = 10 },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Spell Damage", stats = { "SpellDamage", "SpellPower" } },
					{ name = "Arcane Damage", stats = { "ArcanePower" } },
					{ name = "Nature Damage", stats = { "NaturePower" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spell Penetration", stats = { "SpellPenetration" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Balance Druid dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon cap applied — spell Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the cap is the level-62 dungeon figure and the order is the Raid list's.",
			},
		},
		feral_cat = {
			name = "Feral (Cat)",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/druid/feral/stat-priority-pve-dps",
			updated = "2026-10-29",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
				{ name = "Weapon DPS", stats = { "WeaponDps" } },
				{ name = "Agility & Strength", stats = { "Agility", "Strength" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Attack Power & Feral AP", stats = { "AttackPower", "FeralAttackPower" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Spirit", stats = { "Spirit" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/druid/feral/stat-priority-pve-dps (updated 2026-10-29, fetched 2026-11-29). Wowhead Feral Druid Stat Priority in WoW Forever, by Lexolas. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Feral (Cat)",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/feral-druid-leveling",
				updated = "2026-11-15",
				fetched = "2026-11-29",
				-- order note: The tier order is the Feral (Cat) Druid line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Agility & Strength", stats = { "Agility", "Strength" } },
					{ name = "Attack Power & Feral AP", stats = { "AttackPower", "FeralAttackPower" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Intellect & Spirit", stats = { "Intellect", "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/feral-druid-leveling (updated 2026-11-15, fetched 2026-11-29). Icy Veins Feral (Cat) Druid leveling stat priority, by Meyra. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Feral Cat: Weapon DPS (speed doesn't matter) > Hit 8% (Nature's Reach gives 4%) > Expertise 6.5% > Crit > Agility ≈ Strength > Attack Power / Feral AP > Haste > Intellect / Spirit > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Feral (Cat)",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Feral (Cat) Druid DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon caps move: melee Hit to 6% total, Expertise at its 6.5% soft cap. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Agility & Strength", stats = { "Agility", "Strength" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Attack Power & Feral AP", stats = { "AttackPower", "FeralAttackPower" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Feral (Cat) Druid dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon caps applied — melee Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures and the order is the Raid list's.",
			},
		},
		feral_bear = {
			name = "Feral (Bear, Defensive)",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/druid/feral/stat-priority-pve-tank",
			updated = "2026-12-06",
			fetched = "2026-11-29",
			variant = "Defensive",
			-- The page body cites an Armor cap of 17265, but the numbered list is just 'Armor' with no 'until' wording, so no armor cap is applied.
			tiers = {
				{ name = "Stamina", stats = { "Stamina" } },
				{ name = "Defense", stats = { "Defense" }, capValue = 440, capUnit = "raw" },
				{ name = "Weapon DPS", stats = { "WeaponDps" } },
				{ name = "Armor", stats = { "Armor" } },
				{ name = "Defense", stats = { "Defense" }, afterValue = 440, capUnit = "raw" },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Dodge", stats = { "Dodge" } },
				{ name = "Defense", stats = { "Defense" }, afterValue = 440, capUnit = "raw" },
			},
			source = "https://www.wowhead.com/forever/guide/classes/druid/feral/stat-priority-pve-tank (updated 2026-12-06, fetched 2026-11-29). Wowhead Feral Druid Tank Stat Priority in WoW Forever — Defensive Priority, by L0uki. Order-only; no invented numeric weights.",
			leveling = {
				name = "Feral (Bear, Defensive)",
				kind = "order",
				context = "leveling",
				listSource = "Mightie's WoW Forever stat priority doc",
				url = "docs/forever-l60-stat-priorities-2026-11-29.txt",
				updated = "2026-11-29",
				fetched = "2026-11-29",
				-- order note: The tier order is the Feral Bear Survival line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. Feral Bear had no leveling page, so there is no original page. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Armor & Stamina", stats = { "Armor", "Stamina" } },
					{ name = "Defense", stats = { "Defense" }, capValue = 440, capUnit = "raw" }, -- leveling: the doc's Defense cap
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Dodge", stats = { "Dodge" } },
				},
				source = "docs/forever-l60-stat-priorities-2026-11-29.txt (updated 2026-11-29, fetched 2026-11-29). Mightie's WoW Forever stat priority doc Feral (Bear) Druid leveling stat priority, by Mightie (compiled from ConquestCapped, Icy Veins, Method, mmonster, MythicSim and Wowhead Forever guides). Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Survival: Armor ≈ Stamina > Defense 440 > Agility > Dodge (armor cap 17,265). Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Feral (Bear, Defensive)",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Mightie, Dec 13, 2026): the Feral Bear Defensive DUNGEON order — an owner-adopted BLEND, not a copy of the Raid list. No source publishes a dungeon-only ordered list, so the Dec 13 review's bear list was recorded here as the owner record (the same blend was declined for the Raid lane, which keeps the Wowhead 2026-12-06 capture). It ranks Stamina > Defense (to 435) > Armor / Bonus Armor > Agility > Dodge > Defense (after 435) > Hit (to 6% melee) > Expertise (to 6.5%) > Weapon DPS > Strength > Attack Power / Feral AP > Crit > Haste — adding Hit, Expertise, Weapon DPS, Strength, Attack Power / Feral AP, Crit and Haste that the Raid list does not carry, bundling Bonus Armor with Armor and Feral AP with Attack Power, and keeping one post-cap Defense tier. Caps are the level-62 dungeon figures: Defense 435 (standing twice — to the cap and after it), melee Hit 6% total. Parry is absent because a bear cannot parry. Haste stands alone at the bottom so Agility is never the forgiven slot. Order-only; no invented numeric weights.
				tiers = {
					{ name = "Stamina", stats = { "Stamina" } },
					{ name = "Defense", stats = { "Defense" }, capValue = 435, capUnit = "raw" },
					{ name = "Armor & Bonus Armor", stats = { "Armor", "BonusArmor" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Dodge", stats = { "Dodge" } },
					{ name = "Defense", stats = { "Defense" }, afterValue = 435, capUnit = "raw" },
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Attack Power & Feral AP", stats = { "AttackPower", "FeralAttackPower" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
				},
				source = "Feral Bear Defensive dungeon order (Dec 13, 2026): the owner-adopted bear blend recorded in data/dungeon_stat_priorities.json — not the Raid list — with the level-62 dungeon caps applied (Defense 435, melee Hit 6% total). Adopted by the owner the same day. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures.",
			},
		},
		feral_bear_offensive = {
			name = "Feral (Bear, Offensive)",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/druid/feral/stat-priority-pve-tank",
			updated = "2026-12-06",
			fetched = "2026-11-29",
			variant = "Offensive",
			tiers = {
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 }, -- numbered list omits the cap wording; the same page states this cap (8%)
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Weapon DPS", stats = { "WeaponDps" } },
				{ name = "Strength", stats = { "Strength" } },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Weapon Skill", stats = { "WeaponSkill" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/druid/feral/stat-priority-pve-tank (updated 2026-12-06, fetched 2026-11-29). Wowhead Feral Druid Tank Stat Priority in WoW Forever — Offensive Priority, by L0uki. Order-only; no invented numeric weights.",
			leveling = {
				name = "Feral (Bear, Offensive)",
				kind = "order",
				context = "leveling",
				listSource = "Mightie's WoW Forever stat priority doc",
				url = "docs/forever-l60-stat-priorities-2026-11-29.txt",
				updated = "2026-11-29",
				fetched = "2026-11-29",
				-- order note: The tier order is the Feral Bear Threat line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. Feral Bear had no leveling page, so there is no original page. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 14, afterPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's second Expertise window, 6.5% to 14%
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Agility & Critical Strike Chance", stats = { "Agility", "Crit" } },
				},
				source = "docs/forever-l60-stat-priorities-2026-11-29.txt (updated 2026-11-29, fetched 2026-11-29). Mightie's WoW Forever stat priority doc Feral (Bear) Druid leveling stat priority, by Mightie (compiled from ConquestCapped, Icy Veins, Method, mmonster, MythicSim and Wowhead Forever guides). Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Threat: Weapon DPS > Hit 8% > Expertise 6.5% (then to 14%) > Strength > Agility / Crit. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Feral (Bear, Offensive)",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Mightie, Dec 13, 2026): the Feral Bear Offensive DUNGEON order — an owner-adopted BLEND, not a copy of the Raid list. No source publishes a dungeon-only ordered list, so the Dec 13 review's bear list was recorded here as the owner record (the same blend was declined for the Raid lane, which keeps the Wowhead 2026-12-06 capture). It ranks Expertise (to 6.5%) > Hit (to 6% melee) > Weapon DPS > Crit > Strength > Agility > Attack Power / Feral AP > Weapon Skill > Haste — Weapon DPS stands ahead of Crit, Attack Power / Feral AP is added, and Haste stands alone at the bottom where the Raid list ranks it fourth, so Agility is never the forgiven slot. The only cap is melee Hit 6% total (level-62 dungeon figure); this list ranks no Defense. Order-only; no invented numeric weights.
				tiers = {
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Attack Power & Feral AP", stats = { "AttackPower", "FeralAttackPower" } },
					{ name = "Weapon Skill", stats = { "WeaponSkill" } },
					{ name = "Haste", stats = { "Haste" } },
				},
				source = "Feral Bear Offensive dungeon order (Dec 13, 2026): the owner-adopted bear blend recorded in data/dungeon_stat_priorities.json — not the Raid list — with the level-62 dungeon Hit cap applied (melee Hit 6% total). Adopted by the owner the same day. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the cap is the level-62 dungeon figure.",
			},
		},
		resto = {
			name = "Restoration",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/druid/restoration/stat-priority-pve-healer",
			updated = "2026-11-01",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Healing Power", stats = { "Healing" } },
				{ name = "Spirit", stats = { "Spirit" } },
				{ name = "MP5", stats = { "MP5" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/druid/restoration/stat-priority-pve-healer (updated 2026-11-01, fetched 2026-11-29). Wowhead Restoration Druid Stat Priority in WoW Forever, by Frankensteak. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Restoration",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/restoration-druid-leveling",
				updated = "2026-11-04",
				fetched = "2026-11-29",
				-- order note: The tier order is the Restoration Druid line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Healing Power", stats = { "Healing" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "MP5", stats = { "MP5" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/restoration-druid-leveling (updated 2026-11-04, fetched 2026-11-29). Icy Veins Restoration Druid leveling stat priority, by Voulk. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Restoration: Healing Power > Spirit > MP5 > Crit > Haste > Intellect > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Restoration",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Restoration Druid DUNGEON order. No source publishes a dungeon-only ordered list, so this is the pack's own Raid list verbatim: a healer list carries no Hit, Defense or Expertise cap, so the level-62 dungeon figures move nothing. The order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Healing Power", stats = { "Healing" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "MP5", stats = { "MP5" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Restoration Druid dungeon order (Dec 13, 2026): the pack's own Raid list, which this spec's Dungeon list shares — healer lists carry no caps, so nothing moves with the context. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the order is the Raid list's, unchanged.",
			},
		},
	},
	SHAMAN = {
		elemental = {
			name = "Elemental",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/shaman/elemental/stat-priority-pve-dps",
			updated = "2026-11-22",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 17, hitKind = "spell", ratingPerPercent = 10 },
				{ name = "Spell Damage", stats = { "SpellDamage", "SpellPower" } },
				{ name = "Nature Damage & Fire Damage", stats = { "NaturePower", "FirePower" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Spell Penetration", stats = { "SpellPenetration" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Spirit", stats = { "Spirit" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/shaman/elemental/stat-priority-pve-dps (updated 2026-11-22, fetched 2026-11-29). Wowhead Elemental Shaman Stat Priority in WoW Forever, by Lucenia. Order-only; no invented numeric weights.",
			leveling = {
				name = "Elemental",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/elemental-shaman-leveling",
				updated = "2026-11-20",
				fetched = "2026-11-29",
				-- order note: The tier order is the Elemental Shaman line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 4, hitKind = "spell", ratingPerPercent = 10 }, -- leveling: the doc's same-level spell hit cap (Mightie, 2026-11-30)
					{ name = "Spell Damage", stats = { "SpellPower", "SpellDamage" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Nature Damage", stats = { "NaturePower" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "MP5", stats = { "MP5" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/elemental-shaman-leveling (updated 2026-11-20, fetched 2026-11-29). Icy Veins Elemental Shaman leveling stat priority, by Seksixeny. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Elemental: Hit 17% (Tidal Focus gives 5%, so 12% from gear) > Spell Power > Crit > Nature damage > Intellect > MP5 > Spirit > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Elemental",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Elemental Shaman DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon cap moves: spell Hit to 6% total. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "spell", ratingPerPercent = 10 },
					{ name = "Spell Damage", stats = { "SpellDamage", "SpellPower" } },
					{ name = "Nature Damage & Fire Damage", stats = { "NaturePower", "FirePower" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Spell Penetration", stats = { "SpellPenetration" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Elemental Shaman dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon cap applied — spell Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the cap is the level-62 dungeon figure and the order is the Raid list's.",
			},
		},
		enhancement = {
			name = "Enhancement",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/shaman/enhancement/stat-priority-pve-dps",
			updated = "2026-11-16",
			fetched = "2026-11-29",
			caveat = "Hit past the listed 8% melee minimum is not scored.",
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
				{ name = "Weapon DPS", stats = { "WeaponDps" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Strength", stats = { "Strength" } },
				{ name = "Spell Damage & Nature Damage & Fire Damage", stats = { "SpellDamage", "SpellPower", "NaturePower", "FirePower" } },
				{ name = "Spell Penetration", stats = { "SpellPenetration" } },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Attack Power", stats = { "AttackPower" } },
				{ name = "Spirit", stats = { "Spirit" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/shaman/enhancement/stat-priority-pve-dps (updated 2026-11-16, fetched 2026-11-29). Wowhead Enhancement Shaman Stat Priority in WoW Forever, by Yebb. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Enhancement",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/enhancement-shaman-leveling",
				updated = "2026-11-21",
				fetched = "2026-11-29",
				-- order note: The tier order is the Enhancement Shaman line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap
					{ name = "Strength & Crit", stats = { "Strength", "Crit" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Attack Power", stats = { "AttackPower" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Spell Damage", stats = { "SpellPower", "SpellDamage" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/enhancement-shaman-leveling (updated 2026-11-21, fetched 2026-11-29). Icy Veins Enhancement Shaman leveling stat priority, by Wordup. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Enhancement (2H, no dual wield in Forever): Weapon DPS (slow 2H, 3.3-3.8 speed) > Hit 8% > Expertise 6.5% > Strength ≈ Crit > Intellect > Attack Power > Agility > Spell Power > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Enhancement",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Enhancement Shaman DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon caps move: melee Hit to 6% total, Expertise at its 6.5% soft cap. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Spell Damage & Nature Damage & Fire Damage", stats = { "SpellDamage", "SpellPower", "NaturePower", "FirePower" } },
					{ name = "Spell Penetration", stats = { "SpellPenetration" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Attack Power", stats = { "AttackPower" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Enhancement Shaman dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon caps applied — melee Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures and the order is the Raid list's.",
			},
		},
		resto = {
			name = "Restoration",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/shaman/restoration/stat-priority-pve-healer",
			updated = "2026-11-01",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Healing Power", stats = { "Healing" } },
				{ name = "MP5", stats = { "MP5" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Spirit", stats = { "Spirit" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/shaman/restoration/stat-priority-pve-healer (updated 2026-11-01, fetched 2026-11-29). Wowhead Restoration Shaman Stat Priority in WoW Forever, by Woah. Order-only; no invented numeric weights.",
			leveling = {
				name = "Restoration",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/restoration-shaman-leveling",
				updated = "2026-11-16",
				fetched = "2026-11-29",
				-- order note: The tier order is the Restoration Shaman line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Healing Power", stats = { "Healing" } },
					{ name = "MP5", stats = { "MP5" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/restoration-shaman-leveling (updated 2026-11-16, fetched 2026-11-29). Icy Veins Restoration Shaman leveling stat priority, by Seksixeny. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Restoration: Healing Power > MP5 > Crit > Haste > Intellect > Spirit > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Restoration",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Restoration Shaman DUNGEON order. No source publishes a dungeon-only ordered list, so this is the pack's own Raid list verbatim: a healer list carries no Hit, Defense or Expertise cap, so the level-62 dungeon figures move nothing. The order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Healing Power", stats = { "Healing" } },
					{ name = "MP5", stats = { "MP5" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Restoration Shaman dungeon order (Dec 13, 2026): the pack's own Raid list, which this spec's Dungeon list shares — healer lists carry no caps, so nothing moves with the context. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the order is the Raid list's, unchanged.",
			},
		},
	},
	PRIEST = {
		disc = {
			name = "Discipline",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/priest/discipline/stat-priority-pve-healer",
			updated = "2026-10-30",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Healing Power", stats = { "Healing" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "MP5", stats = { "MP5" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Spirit", stats = { "Spirit" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/priest/discipline/stat-priority-pve-healer (updated 2026-10-30, fetched 2026-11-29). Wowhead Discipline Priest Stat Priority in WoW Forever, by Voulk. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Discipline",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/discipline-priest-leveling",
				updated = "2026-11-16",
				fetched = "2026-11-29",
				-- order note: The tier order is the Discipline Priest line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Healing Power", stats = { "Healing" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "MP5", stats = { "MP5" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/discipline-priest-leveling (updated 2026-11-16, fetched 2026-11-29). Icy Veins Discipline Priest leveling stat priority, by Rainy. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Discipline: Healing Power > Crit > MP5 > Intellect > Haste > Spirit > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Discipline",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Discipline Priest DUNGEON order. No source publishes a dungeon-only ordered list, so this is the pack's own Raid list verbatim: a healer list carries no Hit, Defense or Expertise cap, so the level-62 dungeon figures move nothing. The order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Healing Power", stats = { "Healing" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "MP5", stats = { "MP5" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Discipline Priest dungeon order (Dec 13, 2026): the pack's own Raid list, which this spec's Dungeon list shares — healer lists carry no caps, so nothing moves with the context. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the order is the Raid list's, unchanged.",
			},
		},
		holy = {
			name = "Holy",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/priest/holy/stat-priority-pve-healer",
			updated = "2026-10-31",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Healing Power", stats = { "Healing" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Spirit", stats = { "Spirit" } },
				{ name = "MP5", stats = { "MP5" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/priest/holy/stat-priority-pve-healer (updated 2026-10-31, fetched 2026-11-29). Wowhead Holy Priest Stat Priority in WoW Forever, by Spanklord. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Holy",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/holy-priest-leveling",
				updated = "2026-11-16",
				fetched = "2026-11-29",
				-- order note: The tier order is the Holy Priest line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Healing Power", stats = { "Healing" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "MP5", stats = { "MP5" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/holy-priest-leveling (updated 2026-11-16, fetched 2026-11-29). Icy Veins Holy Priest leveling stat priority, by Rainy. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Holy: Healing Power > Intellect > Spirit > MP5 > Crit > Haste > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Holy",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Holy Priest DUNGEON order. No source publishes a dungeon-only ordered list, so this is the pack's own Raid list verbatim: a healer list carries no Hit, Defense or Expertise cap, so the level-62 dungeon figures move nothing. The order itself is inherited from the Raid list, not re-derived; no invented numeric weights. OWNER RULING (Jeremy, Dec 22, 2026): the shared Raid list now stands Healing Power > Intellect > Spirit > MP5 > Crit > Haste > Stamina (the Wowhead order in the Dec 22, 2026 Priest reference dossier, conflict C-21; Spirit above MP5 by the owner's ruling); this Dungeon list follows it, as before.
				tiers = {
					{ name = "Healing Power", stats = { "Healing" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "MP5", stats = { "MP5" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Holy Priest dungeon order (Dec 13, 2026): the pack's own Raid list, which this spec's Dungeon list shares — healer lists carry no caps, so nothing moves with the context. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the order is the Raid list's, unchanged.",
			},
		},
		shadow = {
			name = "Shadow",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/priest/shadow/stat-priority-pve-dps",
			updated = "2026-11-25",
			fetched = "2026-11-29",
			caveat = "Spell Penetration is named, not measured: it is not ranked for Shadow and no price is invented for it.",
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 17, hitKind = "spell", ratingPerPercent = 10 }, -- page states a from-gear hit target (talents cover the rest); clamp the player's total hit, which already includes talents, at the 17% cap stated on the page
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Spell Damage & Shadow Damage", stats = { "SpellDamage", "SpellPower", "ShadowPower" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Spirit", stats = { "Spirit" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/priest/shadow/stat-priority-pve-dps (updated 2026-11-25, fetched 2026-11-29). Wowhead Shadow Priest Stat Priority in WoW Forever, by Jereico. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Shadow",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/shadow-priest-leveling",
				updated = "2026-11-17",
				fetched = "2026-11-29",
				-- order note: The tier order is the Shadow Priest line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 4, hitKind = "spell", ratingPerPercent = 10 }, -- leveling: the doc's same-level spell hit cap (Mightie, 2026-11-30)
					{ name = "Spell Damage & Shadow Damage", stats = { "ShadowPower", "SpellPower", "SpellDamage" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/shadow-priest-leveling (updated 2026-11-17, fetched 2026-11-29). Icy Veins Shadow Priest leveling stat priority, by Anshlun. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Shadow: Hit 17% (Shadow Focus gives 5%, so 12% from gear) > Shadow damage / Spell Power > Crit > Intellect > Spirit > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Shadow",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Shadow Priest DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon cap moves: spell Hit to 6% total. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights. OWNER RULING (Jeremy, Dec 22, 2026): Spell Piercing comes off this list with the Raid list — Spell Penetration is named, not ranked, and priced nowhere in the pack; the 6% dungeon Hit cap is untouched.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "spell", ratingPerPercent = 10 },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Spell Damage & Shadow Damage", stats = { "SpellDamage", "SpellPower", "ShadowPower" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Shadow Priest dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon cap applied — spell Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the cap is the level-62 dungeon figure and the order is the Raid list's.",
			},
		},
	},
	MAGE = {
		arcane = {
			name = "Arcane",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/mage/arcane/stat-priority-pve-dps",
			updated = "2026-11-17",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 17, hitKind = "spell", ratingPerPercent = 10 },
				{ name = "Spell Damage & Arcane Damage", stats = { "SpellDamage", "SpellPower", "ArcanePower" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Spell Penetration", stats = { "SpellPenetration" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Spirit", stats = { "Spirit" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/mage/arcane/stat-priority-pve-dps (updated 2026-11-17, fetched 2026-11-29). Wowhead Arcane Mage Stat Priority in WoW Forever, by Foolipe. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Arcane",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/arcane-mage-leveling",
				updated = "2026-11-19",
				fetched = "2026-11-29",
				-- order note: The tier order is the Arcane Mage line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 4, hitKind = "spell", ratingPerPercent = 10 }, -- leveling: the doc's same-level spell hit cap (Mightie, 2026-11-30)
					{ name = "Spell Damage", stats = { "SpellPower", "SpellDamage" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Spell Penetration", stats = { "SpellPenetration" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "MP5 & Stamina", stats = { "MP5", "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/arcane-mage-leveling (updated 2026-11-19, fetched 2026-11-29). Icy Veins Arcane Mage leveling stat priority, by Farmerfarms. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Arcane: Hit 17% > Spell Power > Crit > Intellect > Haste > Spell Piercing > Spirit > MP5 / Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Arcane",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Arcane Mage DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon cap moves: spell Hit to 6% total. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "spell", ratingPerPercent = 10 },
					{ name = "Spell Damage & Arcane Damage", stats = { "SpellDamage", "SpellPower", "ArcanePower" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spell Penetration", stats = { "SpellPenetration" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Arcane Mage dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon cap applied — spell Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the cap is the level-62 dungeon figure and the order is the Raid list's.",
			},
		},
		fire = {
			name = "Fire",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/mage/fire/stat-priority-pve-dps",
			updated = "2026-11-03",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 17, hitKind = "spell", ratingPerPercent = 10 },
				{ name = "Spell Damage & Fire Damage", stats = { "SpellDamage", "SpellPower", "FirePower" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Spell Penetration", stats = { "SpellPenetration" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Spirit", stats = { "Spirit" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/mage/fire/stat-priority-pve-dps (updated 2026-11-03, fetched 2026-11-29). Wowhead Fire Mage Stat Priority in WoW Forever, by Foolipe. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Fire",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/fire-mage-leveling",
				updated = "2026-11-19",
				fetched = "2026-11-29",
				-- order note: The tier order is the Fire Mage line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 4, hitKind = "spell", ratingPerPercent = 10 }, -- leveling: the doc's same-level spell hit cap (Mightie, 2026-11-30)
					{ name = "Spell Damage & Fire Damage", stats = { "SpellPower", "SpellDamage", "FirePower" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Spell Penetration", stats = { "SpellPenetration" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "MP5 & Stamina", stats = { "MP5", "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/fire-mage-leveling (updated 2026-11-19, fetched 2026-11-29). Icy Veins Fire Mage leveling stat priority, by Farmerfarms. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Fire: Hit 17% > Spell Power ≈ Fire damage > Crit > Haste > Spell Piercing > Intellect > Spirit > MP5 / Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Fire",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Fire Mage DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon cap moves: spell Hit to 6% total. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "spell", ratingPerPercent = 10 },
					{ name = "Spell Damage & Fire Damage", stats = { "SpellDamage", "SpellPower", "FirePower" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spell Penetration", stats = { "SpellPenetration" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Fire Mage dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon cap applied — spell Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the cap is the level-62 dungeon figure and the order is the Raid list's.",
			},
		},
		frost = {
			name = "Frost",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/mage/frost/stat-priority-pve-dps",
			updated = "2026-10-29",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 17, hitKind = "spell", ratingPerPercent = 10 }, -- page states a from-gear hit target (talents cover the rest); clamp the player's total hit, which already includes talents, at the 17% cap stated on the page
				{ name = "Spell Damage, Frost Damage & Arcane Damage", stats = { "SpellDamage", "SpellPower", "FrostPower", "ArcanePower" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Spell Penetration", stats = { "SpellPenetration" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Spirit", stats = { "Spirit" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/mage/frost/stat-priority-pve-dps (updated 2026-10-29, fetched 2026-11-29). Wowhead Frost Mage Stat Priority in WoW Forever, by Porom. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Frost",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/frost-mage-leveling",
				updated = "2026-11-17",
				fetched = "2026-11-29",
				-- order note: The tier order is the Frost Mage line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 4, hitKind = "spell", ratingPerPercent = 10 }, -- leveling: the doc's same-level spell hit cap (Mightie, 2026-11-30)
					{ name = "Spell Damage & Frost Damage", stats = { "SpellPower", "SpellDamage", "FrostPower" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Spell Penetration", stats = { "SpellPenetration" } },
					{ name = "Spirit & MP5", stats = { "Spirit", "MP5" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/frost-mage-leveling (updated 2026-11-17, fetched 2026-11-29). Icy Veins Frost Mage leveling stat priority, by Teloril. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Frost: Hit 17% > Spell Power ≈ Frost damage > Crit > Intellect > Haste > Spell Piercing > Spirit / MP5 > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Frost",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Frost Mage DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon cap moves: spell Hit to 6% total. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "spell", ratingPerPercent = 10 },
					{ name = "Spell Damage, Frost Damage & Arcane Damage", stats = { "SpellDamage", "SpellPower", "FrostPower", "ArcanePower" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spell Penetration", stats = { "SpellPenetration" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Frost Mage dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon cap applied — spell Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the cap is the level-62 dungeon figure and the order is the Raid list's.",
			},
		},
	},
	WARLOCK = {
		affliction = {
			name = "Affliction",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/warlock/affliction/stat-priority-pve-dps",
			updated = "2026-11-11",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Spell Damage & Shadow Damage", stats = { "SpellPower", "SpellDamage", "ShadowPower" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Hit", stats = { "Hit" }, capPercent = 17, hitKind = "spell", ratingPerPercent = 10 }, -- page states a from-gear hit target (talents cover the rest); clamp the player's total hit, which already includes talents, at the 17% cap stated on the page
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Spell Penetration", stats = { "SpellPenetration" } },
				{ name = "Stamina", stats = { "Stamina" } },
				{ name = "Spirit", stats = { "Spirit" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/warlock/affliction/stat-priority-pve-dps (updated 2026-11-11, fetched 2026-11-29). Wowhead Affliction Warlock Stat Priority in WoW: Forever, by Zephan. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Affliction",
				kind = "order",
				context = "leveling",
				listSource = "Mobalytics",
				url = "https://mobalytics.gg/wow-forever/classes/warlock-leveling-guide",
				updated = "2026-11-23",
				fetched = "2026-11-29",
				-- order note: The tier order is the Affliction Warlock line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Mobalytics page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 4, hitKind = "spell", ratingPerPercent = 10 }, -- leveling: the doc's same-level spell hit cap (Mightie, 2026-11-30)
					{ name = "Spell Damage & Shadow Damage", stats = { "SpellPower", "SpellDamage", "ShadowPower" } },
					{ name = "Crit & Haste", stats = { "Crit", "Haste" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spirit", stats = { "Spirit" } },
				},
				source = "https://mobalytics.gg/wow-forever/classes/warlock-leveling-guide (updated 2026-11-23, fetched 2026-11-29). Mobalytics Affliction Warlock leveling stat priority, by Crix. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Affliction: Hit 17% (Suppression gives 5%, so 12% from gear) > Spell Power ≈ Shadow damage > Crit ≈ Haste > Intellect > Spirit. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Affliction",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Affliction Warlock DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon cap moves: spell Hit to 6% total. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Spell Damage & Shadow Damage", stats = { "SpellPower", "SpellDamage", "ShadowPower" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "spell", ratingPerPercent = 10 },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spell Penetration", stats = { "SpellPenetration" } },
					{ name = "Stamina", stats = { "Stamina" } },
					{ name = "Spirit", stats = { "Spirit" } },
				},
				source = "Affliction Warlock dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon cap applied — spell Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the cap is the level-62 dungeon figure and the order is the Raid list's.",
			},
		},
		demonology = {
			name = "Demonology",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/warlock/demonology/stat-priority-pve-dps",
			updated = "2026-11-03",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Spell Damage, Fire Damage & Shadow Damage", stats = { "SpellPower", "SpellDamage", "FirePower", "ShadowPower" } },
				{ name = "Hit", stats = { "Hit" }, capPercent = 17, hitKind = "spell", ratingPerPercent = 10 }, -- page states a from-gear hit target (talents cover the rest); clamp the player's total hit, which already includes talents, at the 17% cap stated on the page
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Spell Penetration", stats = { "SpellPenetration" } },
				{ name = "Stamina", stats = { "Stamina" } },
				{ name = "Spirit", stats = { "Spirit" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/warlock/demonology/stat-priority-pve-dps (updated 2026-11-03, fetched 2026-11-29). Wowhead Demonology Warlock Stat Priority in WoW: Forever, by Zephan. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Demonology",
				kind = "order",
				context = "leveling",
				listSource = "Mobalytics",
				url = "https://mobalytics.gg/wow-forever/classes/warlock-leveling-guide",
				updated = "2026-11-23",
				fetched = "2026-11-29",
				-- order note: The tier order is the Demonology Warlock line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Mobalytics page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 4, hitKind = "spell", ratingPerPercent = 10 }, -- leveling: the doc's same-level spell hit cap (Mightie, 2026-11-30)
					{ name = "Spell Damage, Fire Damage & Shadow Damage", stats = { "SpellPower", "SpellDamage", "ShadowPower", "FirePower" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Spell Penetration", stats = { "SpellPenetration" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://mobalytics.gg/wow-forever/classes/warlock-leveling-guide (updated 2026-11-23, fetched 2026-11-29). Mobalytics Demonology Warlock leveling stat priority, by Crix. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Demonology: Hit 17% (one point of Suppression, so 16% from gear) > Spell Power ≈ Shadow / Fire damage > Crit > Haste > Spell Piercing > Intellect > Spirit > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Demonology",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Demonology Warlock DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon cap moves: spell Hit to 6% total. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Spell Damage, Fire Damage & Shadow Damage", stats = { "SpellPower", "SpellDamage", "FirePower", "ShadowPower" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "spell", ratingPerPercent = 10 },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spell Penetration", stats = { "SpellPenetration" } },
					{ name = "Stamina", stats = { "Stamina" } },
					{ name = "Spirit", stats = { "Spirit" } },
				},
				source = "Demonology Warlock dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon cap applied — spell Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the cap is the level-62 dungeon figure and the order is the Raid list's.",
			},
		},
		destruction = {
			name = "Destruction",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/warlock/destruction/stat-priority-pve-dps",
			updated = "2026-11-03",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Spell Damage & Fire Damage", stats = { "SpellPower", "SpellDamage", "FirePower" } },
				{ name = "Shadow Damage", stats = { "ShadowPower" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Hit", stats = { "Hit" }, capPercent = 17, hitKind = "spell", ratingPerPercent = 10 }, -- page states a from-gear hit target (talents cover the rest); clamp the player's total hit, which already includes talents, at the 17% cap stated on the page
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Spell Penetration", stats = { "SpellPenetration" } },
				{ name = "Stamina", stats = { "Stamina" } },
				{ name = "Spirit", stats = { "Spirit" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/warlock/destruction/stat-priority-pve-dps (updated 2026-11-03, fetched 2026-11-29). Wowhead Destruction Warlock Stat Priority in WoW: Forever, by Zephan. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Destruction",
				kind = "order",
				context = "leveling",
				listSource = "Mobalytics",
				url = "https://mobalytics.gg/wow-forever/classes/warlock-leveling-guide",
				updated = "2026-11-23",
				fetched = "2026-11-29",
				-- order note: The tier order is the Destruction Warlock line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Mobalytics page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 4, hitKind = "spell", ratingPerPercent = 10 }, -- leveling: the doc's same-level spell hit cap (Mightie, 2026-11-30)
					{ name = "Spell Damage & Fire Damage", stats = { "SpellPower", "SpellDamage", "FirePower" } },
					{ name = "Haste & Crit", stats = { "Haste", "Crit" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spell Penetration", stats = { "SpellPenetration" } },
					{ name = "Spirit", stats = { "Spirit" } },
				},
				source = "https://mobalytics.gg/wow-forever/classes/warlock-leveling-guide (updated 2026-11-23, fetched 2026-11-29). Mobalytics Destruction Warlock leveling stat priority, by Crix. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Destruction: Hit 17% > Spell Power ≈ Fire damage > Haste ≈ Crit > Intellect > Spell Piercing > Spirit. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Destruction",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Destruction Warlock DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon cap moves: spell Hit to 6% total. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Spell Damage & Fire Damage", stats = { "SpellPower", "SpellDamage", "FirePower" } },
					{ name = "Shadow Damage", stats = { "ShadowPower" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "spell", ratingPerPercent = 10 },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spell Penetration", stats = { "SpellPenetration" } },
					{ name = "Stamina", stats = { "Stamina" } },
					{ name = "Spirit", stats = { "Spirit" } },
				},
				source = "Destruction Warlock dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon cap applied — spell Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the cap is the level-62 dungeon figure and the order is the Raid list's.",
			},
		},
	},
	ROGUE = {
		assassination = {
			name = "Assassination",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/rogue/assassination/stat-priority-pve-dps",
			updated = "2026-11-09",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
				{ name = "Weapon Skill", stats = { "WeaponSkill" }, capValue = 308, capUnit = "raw" },
				{ name = "Hit", stats = { "Hit" }, capPercent = 17, afterPercent = 8, hitKind = "spell", ratingPerPercent = 10 },
				{ name = "Weapon DPS", stats = { "WeaponDps" } },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Strength", stats = { "Strength" } },
				{ name = "Attack Power", stats = { "AttackPower" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/rogue/assassination/stat-priority-pve-dps (updated 2026-11-09, fetched 2026-11-29). Wowhead Assassination Rogue Stat Priority in WoW Forever, by warstry. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Assassination",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/assassination-rogue-leveling",
				updated = "2026-11-18",
				fetched = "2026-11-29",
				-- order note: The tier order is the Assassination Rogue line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap
					{ name = "Hit", stats = { "Hit" }, capPercent = 17, afterPercent = 5, hitKind = "spell", ratingPerPercent = 10 }, -- leveling: the doc's second Hit window, after the 5% leveling cap up to 17%
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Strength & Attack Power", stats = { "Strength", "AttackPower" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/assassination-rogue-leveling (updated 2026-11-18, fetched 2026-11-29). Icy Veins Assassination Rogue leveling stat priority, by Sellin. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Assassination: Dagger damage (both) > Hit 8% (Precision gives 3%) > Expertise 6.5% > Hit up to 17% (poisons use spell hit) > Agility > Crit > Strength / AP > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Assassination",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Assassination Rogue DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon caps move: melee Hit to 6% total and the poison window to 11% total (the spell cap on the level-62 table); Assassination keeps its high poison Hit and its Weapon Skill tier. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Weapon Skill", stats = { "WeaponSkill" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 11, afterPercent = 6, hitKind = "spell", ratingPerPercent = 10 },
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Attack Power", stats = { "AttackPower" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Assassination Rogue dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon caps applied — melee Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures and the order is the Raid list's.",
			},
		},
		combat = {
			name = "Combat",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/rogue/combat/stat-priority-pve-dps",
			updated = "2026-10-30",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Weapon DPS", stats = { "WeaponDps" } },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
				{ name = "Strength", stats = { "Strength" } },
				{ name = "Attack Power", stats = { "AttackPower" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Hit", stats = { "Hit" }, afterPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/rogue/combat/stat-priority-pve-dps (updated 2026-10-30, fetched 2026-11-29). Wowhead Combat Rogue Stat Priority in WoW Forever, by warstry. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Combat",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/combat-rogue-leveling",
				updated = "2026-11-18",
				fetched = "2026-11-29",
				-- order note: The tier order is the Combat Rogue line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 27, afterPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's second Hit window, after the 5% leveling cap up to 27%
					{ name = "Strength & Attack Power", stats = { "Strength", "AttackPower" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/combat-rogue-leveling (updated 2026-11-18, fetched 2026-11-29). Icy Veins Combat Rogue leveling stat priority, by Sellin. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Combat: Main-hand weapon damage > Hit 8% > Expertise 6.5% (Weapon Expertise talent gives 2%) > Agility > Crit > Hit past 8% (white hits only, up to 27%) > Strength / AP > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Combat",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Combat Rogue DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon caps move: melee Hit to 6% total, and the white-hit window opens where that cap puts its floor. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Attack Power", stats = { "AttackPower" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Hit", stats = { "Hit" }, afterPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Combat Rogue dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon caps applied — melee Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures and the order is the Raid list's.",
			},
		},
		subtlety = {
			name = "Subtlety",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/rogue/subtlety/stat-priority-pve-dps",
			updated = "2026-10-30",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Weapon DPS", stats = { "WeaponDps" } },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
				{ name = "Strength", stats = { "Strength" } },
				{ name = "Attack Power", stats = { "AttackPower" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Hit", stats = { "Hit" }, afterPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/rogue/subtlety/stat-priority-pve-dps (updated 2026-10-30, fetched 2026-11-29). Wowhead Subtlety Rogue Stat Priority in WoW Forever, by warstry. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Subtlety",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/subtlety-rogue-leveling",
				updated = "2026-11-04",
				fetched = "2026-11-29",
				-- order note: The tier order is the Subtlety Rogue line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap (the line prints no number; the doc's 6.5%)
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Crit & Attack Power", stats = { "Crit", "AttackPower" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 27, afterPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's second Hit window, after the 5% leveling cap up to 27%
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/subtlety-rogue-leveling (updated 2026-11-04, fetched 2026-11-29). Icy Veins Subtlety Rogue leveling stat priority, by Seliathan. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Subtlety: Main-hand dagger damage > Hit 8% > Expertise (take any you find) > Agility > Crit ≈ Attack Power > Strength > Hit past 8% > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Subtlety",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Subtlety Rogue DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon caps move: melee Hit to 6% total, and the white-hit window opens where that cap puts its floor. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Attack Power", stats = { "AttackPower" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Hit", stats = { "Hit" }, afterPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Subtlety Rogue dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon caps applied — melee Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures and the order is the Raid list's.",
			},
		},
	},
	HUNTER = {
		beast_mastery = {
			name = "Beast Mastery",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/hunter/beast-mastery/stat-priority-pve-dps",
			updated = "2026-11-20",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Weapon DPS", stats = { "WeaponDps" } },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Ranged Attack Power", stats = { "AttackPower", "RangedAttackPower" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Spirit", stats = { "Spirit" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/hunter/beast-mastery/stat-priority-pve-dps (updated 2026-11-20, fetched 2026-11-29). Wowhead Beast Mastery Hunter Stat Priority in WoW Forever, by Docoda. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Beast Mastery",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/beast-mastery-hunter-leveling",
				updated = "2026-11-16",
				fetched = "2026-11-29",
				-- order note: The tier order is the Beast Mastery Hunter line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Ranged Attack Power", stats = { "AttackPower", "RangedAttackPower" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/beast-mastery-hunter-leveling (updated 2026-11-16, fetched 2026-11-29). Icy Veins Beast Mastery Hunter leveling stat priority, by Impakt. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Beast Mastery: Ranged weapon damage > Hit 8% (all from gear) > Agility > Crit > Intellect > Attack Power > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Beast Mastery",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Beast Mastery Hunter DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon caps move: the 8% ability cap to the level-62 6%; Weapon DPS is the ranged weapon's DPS. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Ranged Attack Power", stats = { "AttackPower", "RangedAttackPower" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Beast Mastery Hunter dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon caps applied — melee Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures and the order is the Raid list's.",
			},
		},
		marksmanship = {
			name = "Marksmanship",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/hunter/marksmanship/stat-priority-pve-dps",
			updated = "2026-11-20",
			fetched = "2026-11-29",
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Weapon DPS", stats = { "WeaponDps" } },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Ranged Attack Power", stats = { "AttackPower", "RangedAttackPower" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Spirit", stats = { "Spirit" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/hunter/marksmanship/stat-priority-pve-dps (updated 2026-11-20, fetched 2026-11-29). Wowhead Marksmanship Hunter Stat Priority in WoW Forever, by Docoda. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Marksmanship",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/marksmanship-hunter-leveling",
				updated = "2026-11-16",
				fetched = "2026-11-29",
				-- order note: The tier order is the Marksmanship Hunter line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Ranged Attack Power", stats = { "AttackPower", "RangedAttackPower" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/marksmanship-hunter-leveling (updated 2026-11-16, fetched 2026-11-29). Icy Veins Marksmanship Hunter leveling stat priority, by Impakt. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Marksmanship: Ranged weapon damage (slow is better) > Hit 8% > Agility > Crit > Intellect > Attack Power > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Marksmanship",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Marksmanship Hunter DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon caps move: the 8% ability cap to the level-62 6%; Weapon DPS is the ranged weapon's DPS. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Ranged Attack Power", stats = { "AttackPower", "RangedAttackPower" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Marksmanship Hunter dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon caps applied — melee Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures and the order is the Raid list's.",
			},
		},
		survival = {
			name = "Survival",
			kind = "order",
			url = "https://www.wowhead.com/forever/guide/classes/hunter/survival/stat-priority-pve-dps",
			updated = "2026-11-20",
			fetched = "2026-11-29",
			-- The numbered list is '% Hit Chance' with no 'until' cap; the same page states the 8% yellow-hit cap in the body (9% before 2026-11-20), and that cap is applied.
			tiers = {
				{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
				{ name = "Weapon DPS", stats = { "WeaponDps" } },
				{ name = "Agility", stats = { "Agility" } },
				{ name = "Ranged Attack Power", stats = { "AttackPower", "RangedAttackPower" } },
				{ name = "Crit", stats = { "Crit" } },
				{ name = "Haste", stats = { "Haste" } },
				{ name = "Strength", stats = { "Strength" } },
				{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
				{ name = "Intellect", stats = { "Intellect" } },
				{ name = "Spirit", stats = { "Spirit" } },
				{ name = "Stamina", stats = { "Stamina" } },
			},
			source = "https://www.wowhead.com/forever/guide/classes/hunter/survival/stat-priority-pve-dps (updated 2026-11-20, fetched 2026-11-29). Wowhead Survival Hunter Stat Priority in WoW Forever, by Docoda. The page is built from beta data and says the priority will shift once level 60 dungeon and raid gear is available. Order-only; no invented numeric weights.",
			leveling = {
				name = "Survival",
				kind = "order",
				context = "leveling",
				listSource = "Icy Veins",
				url = "https://www.icy-veins.com/wow-forever/survival-hunter-leveling",
				updated = "2026-11-20",
				fetched = "2026-11-29",
				-- order note: The tier order is the Survival Hunter line of Mightie's WoW Forever level 60 PvE stat priority doc (compiled Nov 29, 2026; docs/forever-l60-stat-priorities-2026-11-29.txt), as written: '>' separates tiers, and '≈', '/' and ',' are ties on one tier. Mightie, 2026-11-30: Hit, Expertise and Defense carry caps on leveling lists at the doc's numbers: Hit at the doc's same-level 5% weapon or 4% spell, Expertise and Defense at the number the line prints. The Icy Veins page above is the list's original leveling source and is kept as the record of where it came from. Mightie, 2026-11-30: the priority sheet is the source for leveling lists.
				tiers = {
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Ranged Attack Power", stats = { "AttackPower", "RangedAttackPower" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "https://www.icy-veins.com/wow-forever/survival-hunter-leveling (updated 2026-11-20, fetched 2026-11-29). Icy Veins Survival Hunter leveling stat priority, by Impakt. Order from Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (ConquestCapped, Icy Veins, Method, mmonster, MythicSim, Wowhead Forever guides): Survival (melee weave): Weapon damage (slow 2H plus ranged) > Hit 8% (Surefooted gives 3%) > Agility > Intellect > Crit > Attack Power > Strength > Expertise 6.5% > Stamina. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30). Order-only; no invented numeric weights.",
			},
			dungeon = {
				name = "Survival",
				kind = "order",
				context = "dungeon",
				-- order note: DIRECTIONAL (Jeremy, Dec 13, 2026): the Survival Hunter DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Raid order and moves only what the level-62 dungeon caps move: the 8% ability cap to the level-62 6%; Weapon DPS is the ranged weapon's DPS. The stat order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
				tiers = {
					{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
					{ name = "Weapon DPS", stats = { "WeaponDps" } },
					{ name = "Agility", stats = { "Agility" } },
					{ name = "Ranged Attack Power", stats = { "AttackPower", "RangedAttackPower" } },
					{ name = "Crit", stats = { "Crit" } },
					{ name = "Haste", stats = { "Haste" } },
					{ name = "Strength", stats = { "Strength" } },
					{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
					{ name = "Intellect", stats = { "Intellect" } },
					{ name = "Spirit", stats = { "Spirit" } },
					{ name = "Stamina", stats = { "Stamina" } },
				},
				source = "Survival Hunter dungeon order (Dec 13, 2026): the pack's own Raid list with the level-62 dungeon caps applied — melee Hit 6% total. Adopted by the owner the same day. Recorded in data/dungeon_stat_priorities.json. Order-only; no invented numeric weights. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures and the order is the Raid list's.",
			},
		},
	},
}
-- <wowhead-priorities-end>

-- ── Shockadin (card t_42499400, Dec 27 2026) ───────────────────────────────
-- Hand-written OUTSIDE the generated region on purpose: the 33 Wowhead packs
-- above come from tools/gen_wowhead_priorities.py and data/*.json, and no
-- approved site publishes a Shockadin page or a ranked Shockadin stat list.
-- The Shockadin is a Ret-tree damage build (Holy Shock + deep Retribution,
-- 23/0/28, W9) whose lines sit inside the Retribution corpus, so this kit is
-- the Retribution raid list (W3, updated 2026-11-23) with the two movements
-- the corpus supports for that build:
--   * Spell Damage LIFTED above Strength. W15 (Ret BiS, 2026-12-21):
--     "Shockadins will also tend to favor the spell power options" and
--     "Shockadin prefers Spell Power a bit more". W21 (Ret leveling,
--     2026-12-13), Shockadin: "Aim for spell power on gear"; Seal of
--     Righteousness "Scales better than Command with high spell power" and has
--     "No benefit from attack power".
--   * Spell Penetration DROPPED: W2 (Protection stat page) — "there is no Holy
--     resistance in the game, so Spell Penetration does nothing for the
--     Paladin" — and the Shockadin's damage is Holy spell damage.
-- Hit keeps W3's melee 8% cap: the seals only trigger on a landed melee swing
-- (W3), and a Shockadin build takes Precision 3% (melee and spell) with
-- Divine Precision 2/3 so the two do not overcap (W2). Crit is the ONE crit
-- stat — W3: "Critical Strike Chance is now a single stat that affects your
-- melee attacks and your spells at the same time" — so this tier prices spell
-- crit beside melee crit. Intellect is ranked for Champion of the Light
-- (60% of Intellect becomes Spell Power at 3/3, W3/W17; a strong damage stat
-- only from level 39 with the talent, M3), hence intellectCotl. W3's note that
-- "For Shockadin-based builds using Seal of Righteousness, faster two-handed
-- weapons tend to perform better" is weapon-speed guidance, not a stat tier:
-- this pack ranks no Weapon Speed word. Pack-measured ret channel (Physical.lua,
-- owner-measured Dec 19 2026): Seal of Righteousness 0.0765-0.12 SP per swing,
-- Judgement of Righteousness k 0.42, Holy Strike Holy part k 0.19.
-- DIRECTIONAL: the lift and the drop are the pack's reading of the Shockadin
-- lines, not a published ordering. Order-only; no invented numeric weights.
--
-- THE LEVELING LIST IS THE DOC'S OWN SHOCKADIN LINE, not this raid list.
-- Mightie's WoW Forever level 60 PvE stat priority doc (compiled 2026-11-29;
-- docs/forever-l60-stat-priorities-2026-11-29.txt, Retribution notes) prints
-- "Shockadin build: Weapon DPS > Hit 8% > Spell Power > Crit > Expertise
-- 6.5%." By the pack rule that the priority sheet is the source for leveling
-- lists (Mightie, 2026-11-30) the leveling sub-kit below is that line as
-- written; the raid list above stays the fetched Wowhead Retribution raid
-- list, as every endgame list in this table is (card t_078078f5).
Verdict.WEIGHTS.PALADIN.shockadin = {
	name = "Shockadin",
	kind = "order",
	url = "https://www.wowhead.com/forever/guide/classes/paladin/retribution/stat-priority-pve-dps",
	updated = "2026-11-23",
	fetched = "2026-12-22",
	tiers = {
		{ name = "Hit", stats = { "Hit" }, capPercent = 8, hitKind = "melee", ratingPerPercent = 10 },
		{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
		{ name = "Weapon DPS", stats = { "WeaponDps" } },
		{ name = "Crit", stats = { "Crit" } },
		{ name = "Haste", stats = { "Haste" } },
		{ name = "Weapon Skill", stats = { "WeaponSkill" } },
		{ name = "Spell Damage", stats = { "SpellPower", "SpellDamage", "HolyPower" } },
		{ name = "Strength", stats = { "Strength" } },
		{ name = "Agility", stats = { "Agility" } },
		{ name = "Intellect", stats = { "Intellect" } },
		{ name = "Attack Power", stats = { "AttackPower" } },
		{ name = "Stamina", stats = { "Stamina" } },
	},
	-- Champion of the Light (Ret tree, 5 ranks, 12/24/36/48/60% of Intellect to
	-- spell damage; W17, W3) is why Intellect is ranked here, same ruling as
	-- the Retribution lists: Verdict.orderReason annotates a deciding
	-- Intellect; detail.decidedBy keeps the bare word.
	intellectCotl = true,
	source = "https://www.wowhead.com/forever/guide/classes/paladin/retribution/stat-priority-pve-dps (updated 2026-11-23, dossier read 2026-12-22). Shockadin order (card t_42499400, Dec 27 2026): no approved source publishes a Shockadin page or a ranked Shockadin stat list, so this kit is the Retribution raid list of W3, Wowhead Retribution Paladin Stat Priority in WoW Forever by Surveillant, with the two movements the Retribution corpus supports for the 23/0/28 Shockadin build (W9): Spell Damage lifted above Strength (W15, Ret BiS, updated 2026-12-21: 'Shockadins will also tend to favor the spell power options'; 'Shockadin prefers Spell Power a bit more' — W21, Ret leveling guide, updated 2026-12-13, Shockadin: 'Aim for spell power on gear', and Seal of Righteousness has 'No benefit from attack power') and Spell Penetration dropped (W2, Protection stat page: 'there is no Holy resistance in the game, so Spell Penetration does nothing for the Paladin'). Hit keeps W3's melee 8% cap (seals trigger only on a landed melee swing, W3; Precision 3% plus Divine Precision 2/3 so the two do not overcap, W2); Crit is the single crit stat for melee and spells (W3); Intellect is ranked for Champion of the Light, 60% of Intellect to Spell Power at 3/3 (W3, W17; strong from level 39, M3). Pack-measured ret channel (Physical.lua, owner-measured Dec 19 2026): Seal of Righteousness 0.0765-0.12 SP per swing, Judgement of Righteousness k 0.42, Holy Strike Holy part k 0.19. DIRECTIONAL: the spell-power lift and the Spell Penetration drop are this pack's reading of the Shockadin lines, not a published ordering. Mightie's priorities doc (docs/forever-l60-stat-priorities-2026-11-29.txt, Retribution notes) prints the Shockadin line 'Shockadin build: Weapon DPS > Hit 8% > Spell Power > Crit > Expertise 6.5%.' — that line is this kit's LEVELING list (see leveling.source), by the pack rule that the priority sheet is the source for leveling lists (Mightie, 2026-11-30); the RAID list stays the fetched Wowhead Retribution raid list, the source every endgame list in this table comes from, and whether the doc's Shockadin line should also govern the raid list is the owner's call (flagged on PR #451, card t_078078f5). Order-only; no invented numeric weights. ORDER-OVERRIDE (Jeremy's word, Dec 28 2026, call (b), cards t_3086d661 / t_15d4929f): a Shockadin's Spell Damage gain (SpellPower, SpellDamage, HolyPower) decides before opposing Strength — BOUNDED: only while the spell side's total ranked loss is no more than 1.5x its total ranked gain in the pack's tier-weighted points (Verdict.STAT_DOMINANCE.PALADIN.shockadin, ratioCap 1.5, the pack's own lopsided bar); past the cap the pair is weighed as this order stands. Stamina is NOT dominated and stays priced by the order's own rules.",
	leveling = {
		name = "Shockadin",
		kind = "order",
		context = "leveling",
		listSource = "Mightie stat priority doc",
		url = "https://www.wowhead.com/forever/guide/classes/paladin/retribution/dps-leveling-tips",
		updated = "2026-12-13",
		fetched = "2026-12-22",
		-- order note (card t_42499400; HOLD fix card t_078078f5, Dec 27 2026):
		-- the tier order is the SHOCKADIN line of Mightie's WoW Forever level 60
		-- PvE stat priority doc (compiled 2026-11-29;
		-- docs/forever-l60-stat-priorities-2026-11-29.txt, Retribution notes),
		-- as written: 'Shockadin build: Weapon DPS > Hit 8% > Spell Power >
		-- Crit > Expertise 6.5%.' That line is this spec's own line, so the
		-- leveling list is the doc's line and not the Retribution one: '>'
		-- separates tiers and nothing is tied. Mightie, 2026-11-30: the
		-- priority sheet is the source for leveling lists, and Hit, Expertise
		-- and Defense carry caps on leveling lists at the doc's numbers — Hit
		-- at the doc's same-level 5% weapon cap (the 'Hit 8%' the line prints
		-- is the raid-boss cap every doc line prints; the same convention
		-- gives the Retribution leveling list Hit 5%), Expertise at the 6.5%
		-- the line prints. The doc's 'Spell Power' is this pack's Spell Damage
		-- tier (SpellPower, SpellDamage, HolyPower), as on the raid and dungeon
		-- lists; Crit is the ONE crit stat (W3), so its tier prices spell crit
		-- beside melee crit. The line names nothing past Expertise: Strength,
		-- Intellect, Agility, Attack Power, Stamina, Haste and Weapon Skill are
		-- unranked while leveling — no tier is invented for them, and
		-- Intellect's Champion of the Light note is the raid and dungeon
		-- lists' alone. Leveling context below 60 only (Mightie, 2026-11-29).
		tiers = {
			{ name = "Weapon DPS", stats = { "WeaponDps" } },
			{ name = "Hit", stats = { "Hit" }, capPercent = 5, hitKind = "melee", ratingPerPercent = 10 }, -- leveling: the doc's same-level weapon hit cap (Mightie, 2026-11-30)
			{ name = "Spell Damage", stats = { "SpellPower", "SpellDamage", "HolyPower" } }, -- the doc's 'Spell Power' (this pack's Spell Damage tier)
			{ name = "Crit", stats = { "Crit" } }, -- the single crit stat: prices spell crit beside melee crit (W3)
			{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" }, -- leveling: the doc's Expertise cap
		},
		source = "https://www.wowhead.com/forever/guide/classes/paladin/retribution/dps-leveling-tips (updated 2026-12-13, dossier read 2026-12-22). Shockadin leveling order (card t_42499400; HOLD fix card t_078078f5, Dec 27 2026): the Shockadin line of Mightie's WoW Forever level 60 PvE stat priority doc, compiled 2026-11-29 (docs/forever-l60-stat-priorities-2026-11-29.txt, Retribution notes) — 'Shockadin build: Weapon DPS > Hit 8% > Spell Power > Crit > Expertise 6.5%.' — as written: Weapon DPS, Hit, Spell Power (this pack's Spell Damage tier: SpellPower, SpellDamage, HolyPower), Crit, Expertise. Leveling context below 60 only (Mightie, 2026-11-29). Hit, Expertise and Defense carry the doc's caps (Mightie, 2026-11-30): Hit at the doc's same-level 5% weapon cap — the 8% the line prints is the raid-boss cap, and the pack's leveling convention is the same-level 5% melee figure, as on the Retribution leveling list — and Expertise at the 6.5% the line prints. Crit is the single crit stat for melee and spells (W3: 'Critical Strike Chance is now a single stat that affects your melee attacks and your spells at the same time'), so the Crit tier prices spell crit beside melee crit. The line ranks nothing past Expertise: Strength, Intellect, Agility, Attack Power, Stamina, Haste and Weapon Skill are unranked on it and no tier is invented for them (Intellect's Champion of the Light note is the raid and dungeon lists' alone). W21 (Ret leveling guide, updated 2026-12-13) stays the list's page record and prints the Shockadin gear direction — 'Aim for spell power on gear'; 'Use Seal of Righteousness as your primary seal, always. Aim for faster weapons, ideally with high spell power, a spell power-based proc, and/or high weapon DPS. This can sometimes include 1-handed weapons.' — which agrees with the doc line's Spell Power placement. Order-only; no invented numeric weights. ORDER-OVERRIDE: the Shockadin dominance row (Verdict.STAT_DOMINANCE.PALADIN.shockadin, ratioCap 1.5, spelled out in the Raid source) names Strength and Stamina, both UNRANKED on this leveling list, so it is inert while leveling.",
	},
	dungeon = {
		name = "Shockadin",
		kind = "order",
		context = "dungeon",
		-- order note: DIRECTIONAL (card t_42499400, Dec 27 2026): the Shockadin DUNGEON order. No source publishes a dungeon-only ordered list, so this mirrors the pack's own Shockadin Raid order and moves only what the level-62 dungeon caps move: melee Hit to 6% total, Expertise at its 6.5% soft cap. W15 (Ret BiS, updated 2026-12-21) notes spell damage options perform better in AoE or multi-target cleave; the tier order itself is inherited from the Raid list, not re-derived; no invented numeric weights.
		tiers = {
			{ name = "Hit", stats = { "Hit" }, capPercent = 6, hitKind = "melee", ratingPerPercent = 10 },
			{ name = "Expertise", stats = { "Expertise" }, capPercent = 6.5, valueUnit = "percent" },
			{ name = "Weapon DPS", stats = { "WeaponDps" } },
			{ name = "Crit", stats = { "Crit" } },
			{ name = "Haste", stats = { "Haste" } },
			{ name = "Weapon Skill", stats = { "WeaponSkill" } },
			{ name = "Spell Damage", stats = { "SpellPower", "SpellDamage", "HolyPower" } },
			{ name = "Strength", stats = { "Strength" } },
			{ name = "Agility", stats = { "Agility" } },
			{ name = "Intellect", stats = { "Intellect" } },
			{ name = "Attack Power", stats = { "AttackPower" } },
			{ name = "Stamina", stats = { "Stamina" } },
		},
		intellectCotl = true,
		source = "Shockadin dungeon order (card t_42499400, Dec 27 2026): the pack's own Shockadin Raid order with the level-62 dungeon caps applied — melee Hit 6% total, Expertise at its 6.5% soft cap. W15 (Ret BiS, updated 2026-12-21): 'Spell damage options perform better in AoE or multi-target cleave scenarios' and 'Shockadins will also tend to favor the spell power options'. Order-only; no invented numeric weights. ORDER-OVERRIDE (Jeremy's word, Dec 28 2026, call (b), cards t_3086d661 / t_15d4929f): a Shockadin's Spell Damage gain (SpellPower, SpellDamage, HolyPower) decides before opposing Strength — BOUNDED: only while the spell side's total ranked loss is no more than 1.5x its total ranked gain in the pack's tier-weighted points (Verdict.STAT_DOMINANCE.PALADIN.shockadin, ratioCap 1.5, the pack's own lopsided bar); past the cap the pair is weighed as this order stands. Stamina is NOT dominated and stays priced by the order's own rules. DIRECTIONAL: no source publishes a dungeon-only ordered list for this spec; the caps are the level-62 dungeon figures and the order is the Raid list's.",
	},
}

-- The noise floor for any leftover numeric fixture pack (shipped profiles
-- are order-only and do not use it). 0.005 sits well under a one-point
-- armor gain and well above ordinary floating-point dust.
Verdict.WEIGHT_EPSILON = 0.005

-- ONE epsilon rule for every "do these two numbers rank the same" question
-- (card t_a5de2f16). The ranked comparator, the capped-window check and
-- tiebreakTotal all ask this function. The two copies that existed before
-- this card spelled the comparison out twice, and a crumb smaller than the
-- floor could answer differently depending on which entry point a tooltip
-- reached.
--
-- It reads Verdict.WEIGHT_EPSILON on every call, never a captured copy, so a
-- fixture pack that changes the floor changes it everywhere.
function Verdict.ranksAsDifferent(delta)
	delta = tonumber(delta) or 0
	local eps = Verdict.WEIGHT_EPSILON or 0
	return delta > eps or delta < -eps
end

-- The client's three-word role vocabulary (TANK / HEALER / DAMAGER) to a
-- weights key, used only when that role maps to exactly one sourced pack.
-- A class/role with two packs (Warrior DAMAGER is Arms or Fury; Priest
-- HEALER is Holy or Discipline) is ABSENT: Auto must see a talent name or
-- a gearFor override, never guess.
Verdict.PROFILE_ROLE = {
	PALADIN = { TANK = "prot", HEALER = "holy", DAMAGER = "ret" },
	WARRIOR = { TANK = "prot" },
	DRUID   = { TANK = "feral_bear", HEALER = "resto" },
	SHAMAN  = { HEALER = "resto" },
	PRIEST  = { DAMAGER = "shadow" },
}

-- Folded order words (melee|spell) and the historical "tank" word, used by
-- tests and by `/up role`, onto a unique sourced pack when one exists.
Verdict.ROLE_WEIGHT_ALIAS = {
	PALADIN = { melee = "ret", spell = "holy", tank = "prot" },
	WARRIOR = { tank = "prot" },
	DRUID   = { spell = "balance", tank = "feral_bear" },
	SHAMAN  = { melee = "enhancement", spell = "elemental" },
}

-- The active profile for a spec, or nil.
--
--   spec — { class = <CLASS token>, role = <melee|spell|nil>,
--            clientRole = <TANK|HEALER|DAMAGER|nil> (optional),
--            weightsKey = <registry key> (optional) }
--
-- Resolution order: a named weightsKey (chosen / talent-matched) when a
-- table exists — a key with no table is silence, never a fallback into
-- another pack (Feral Cat must not score as Bear or Balance). Then the
-- CLIENT's role word when this class uniquely maps it, then a folded
-- melee/spell/tank alias when that alias is unique, then a direct key
-- match on spec.role. There is no "pure class, pick the only pack"
-- fallback: Mage/Rogue/Hunter/Warlock now have three packs each, and
-- guessing one would be a guessed weight.
-- (fk/touchstone-data-refresh, Mightie 2026-11-29) THE LEVELING LIST. A pack
-- may carry a `leveling` order (Icy Veins spec leveling pages, Mobalytics for
-- Warlock; see the WEIGHTS header). It is the list in force when the spec's
-- context is exactly "leveling" and the player is below 60. An unknown level
-- counts as below: the Context setting already says Leveling, and the level
-- read is only there to hand a level-60 character back to the Wowhead list.
-- Dungeon, Raid, a nil context (a caller that never set one) and a pack with
-- no leveling list all keep the pack itself, so nothing outside Leveling moves.
function Verdict.levelingListFor(pack, spec)
	if type(pack) ~= "table" or type(spec) ~= "table" then return nil end
	local lv = rawget(pack, "leveling")
	if type(lv) ~= "table" or spec.context ~= "leveling" then return nil end
	local level = Verdict.playerLevel(spec)
	if type(level) == "number" and level >= 60 then return nil end
	return lv
end

-- (Mightie, Dec 13, 2026) THE DUNGEON LIST. A pack may also carry a
-- nested `dungeon` order (data/dungeon_stat_priorities.json; every pack
-- carries one today — a Wowhead list adapted to level-62 dungeon bosses,
-- or the Dec 13 owner-adopted bear blend, because no source publishes a
-- dungeon-only ordered list). It is the list in force when the spec's
-- context is exactly "dungeon", at ANY level: unlike the leveling list
-- there is no level gate, because a level-60 character in a dungeon is
-- exactly who the list is for. Raid, Leveling, a nil context and a pack
-- with no dungeon list all fall through to the leveling rule or the
-- pack itself, so nothing outside Dungeon moves.
function Verdict.dungeonListFor(pack, spec)
	if type(pack) ~= "table" or type(spec) ~= "table" then return nil end
	local dg = rawget(pack, "dungeon")
	if type(dg) ~= "table" or spec.context ~= "dungeon" then return nil end
	return dg
end

local function packForContext(pack, spec)
	if type(pack) ~= "table" then return pack end
	return Verdict.dungeonListFor(pack, spec)
		or Verdict.levelingListFor(pack, spec) or pack
end

function Verdict.profileFor(spec)
	if type(spec) ~= "table" then return nil end
	local class = spec.class
	local byRole = (type(class) == "string") and Verdict.WEIGHTS[class] or nil
	if type(byRole) ~= "table" then return nil end
	if type(spec.weightsKey) == "string" then
		local pack = byRole[spec.weightsKey]
		if type(pack) == "table" then return packForContext(pack, spec) end
		return nil
	end
	local alias = (type(class) == "string") and Verdict.PROFILE_ROLE[class] or nil
	local client = type(spec.clientRole) == "string" and spec.clientRole or nil
	if client ~= nil and type(alias) == "table" then
		local word = alias[client]
		if type(word) == "string" and type(byRole[word]) == "table" then
			return packForContext(byRole[word], spec)
		end
	end
	local folded = (type(class) == "string") and Verdict.ROLE_WEIGHT_ALIAS[class] or nil
	if type(spec.role) == "string" and type(folded) == "table" then
		local word = folded[spec.role]
		if type(word) == "string" and type(byRole[word]) == "table" then
			return packForContext(byRole[word], spec)
		end
	end
	if type(spec.role) == "string" and type(byRole[spec.role]) == "table" then
		return packForContext(byRole[spec.role], spec)
	end
	return nil
end

-- The weights KEY profileFor would price this spec by, or nil when it
-- would price nothing. The pool floor files its memory under this key:
-- the learner (ChestAdvisor) writes by it and poolFromTotals reads by
-- it, so writer and reader can never part company. That parting is
-- the v0.3.55 defect this function exists to close: a spec built on
-- ChestAdvisor's fallback path carries NO weightsKey (its profile
-- resolves through the client-role / folded aliases below), so a
-- floor keyed on spec.weightsKey alone was nil for exactly the
-- characters whose verdicts still priced correctly — the learner
-- silently never wrote, and the Probe's reset, which builds its key
-- from the word the player types, confidently reported an empty
-- store. The ladder here is profileFor's own, step for step,
-- including its silence: a named weightsKey with no table is nil,
-- never a fall-through to an alias.
function Verdict.weightsKeyFor(spec)
	if type(spec) ~= "table" then return nil end
	local class = spec.class
	local byRole = (type(class) == "string") and Verdict.WEIGHTS[class] or nil
	if type(byRole) ~= "table" then return nil end
	if type(spec.weightsKey) == "string" then
		if type(byRole[spec.weightsKey]) == "table" then return spec.weightsKey end
		return nil
	end
	local alias = (type(class) == "string") and Verdict.PROFILE_ROLE[class] or nil
	local client = type(spec.clientRole) == "string" and spec.clientRole or nil
	if client ~= nil and type(alias) == "table" then
		local word = alias[client]
		if type(word) == "string" and type(byRole[word]) == "table" then
			return word
		end
	end
	local folded = (type(class) == "string") and Verdict.ROLE_WEIGHT_ALIAS[class] or nil
	if type(spec.role) == "string" and type(folded) == "table" then
		local word = folded[spec.role]
		if type(word) == "string" and type(byRole[word]) == "table" then
			return word
		end
	end
	if type(spec.role) == "string" and type(byRole[spec.role]) == "table" then
		return spec.role
	end
	return nil
end

-- A signed number as the tooltip and the reason print it: "+16", "-16", "0",
-- "1.5". Only the sign is added; the value is the arithmetic itself.
function Verdict.numText(n)
	if type(n) ~= "number" then return tostring(n) end
	local text
	if n == math.floor(n) then
		text = string.format("%d", n)
	else
		text = string.format("%.2f", n):gsub("0+$", ""):gsub("%.$", "")
	end
	if n > 0 and text:sub(1, 1) ~= "+" then text = "+" .. text end
	return text
end

-- The weighted total for one pair under one profile.
--
--   returns { total = <number>,        the verdict's number
--             parts = { { word, delta, weight, contribution }, ... },
--             scored = <n>,           differing stats with a NON-ZERO weight
--             up = <n>, down = <n> }  differing stats that rose / fell
--
-- A stat neither side carries is absent from both tables and contributes
-- nothing; a stat one side carries is a KNOWN absence (the parse zero-fills it,
-- gates 5 and 8 having already refused anything unclassifiable), so it weighs in
-- at its full delta.

-- ── ORDER-ONLY PROFILES ─────────────────────────────────────────────────────
--
-- A profile with `kind = "order"` (and a `tiers` list) has no invented
-- numeric weights. Every shipped Wowhead profile uses this path. The
-- comparator walks the published priority in order and the first tier
-- whose sides differ decides.
--
-- Intra-tier rule (source-free, no unit conversion): if every differing
-- stat in the tier moves the same way, that direction decides; if two
-- stats in the tier conflict, the verdict is TRADE_OFF and names them.
--
-- Caps come from each Wowhead page (Hit is 8% or 9% depending on the
-- list; several specs then have a later cap on the same stat, e.g.
-- Rogue Hit 8% then 17% poison). The player's current value is read
-- from the 1.60.1 client — GetCombatRatingBonus + GetHitModifier for
-- Hit, GetExpertise() (a percent on forever + 1.60.1) or
-- GetCombatRatingBonus(CR_EXPERTISE) for Expertise, UnitDefense for
-- Defense skill, and a pcall'd weapon-skill read — each call pcall'd.
-- Tests inject spec.playerHitPercent / playerExpertisePercent /
-- playerDefense / playerWeaponSkill; the value `false` forces
-- "cap status unknown". If the read fails, the raw delta still ranks
-- the tier. A stat already at/over cap counts only up to the cap:
-- gains past cap do not count, losses that drop below cap do. A
-- later "after X" / second-cap tier only counts the window between
-- the previous cap and the new cap (or with no upper bound).
-- Defense 440 and Weapon Skill 305/308 are raw totals, not percents.
--
-- Leveling-only tagged tiers (Elemental Strength, Resto Shaman Spell
-- Damage) apply only when the player level is below 60. If the level
-- is unknown, the tier is included (we do not invent a level).
--
-- Weapon DPS & Speed: compare DPS first (higher is better). Speed alone
-- is only considered when DPS is equal, and is REPORTED but not ranked
-- (the Ret source prefers slow weapons for Twist and fast for Shockadin,
-- and does not pick one).

function Verdict.isOrderProfile(profile)
	return type(profile) == "table"
		and (profile.kind == "order" or type(profile.tiers) == "table")
		and type(profile.tiers) == "table" and #profile.tiers > 0
end

-- Secret numbers still have type() == "number". Arithmetic or comparison
-- on one raises ("attempt to perform arithmetic on a secret number value
-- (execution tainted by 'MightiePack')") — the live crash at
-- Verdict.playerHitPercent (GetHitModifier / GetCombatRatingBonus) when
-- ChestAdvisor.scan ran from the character-sheet refresh. pcall of the
-- API does not help: the call succeeds and returns the secret. The
-- client's issecretvalue (and canaccessvalue, when present) is the only
-- safe test; a missing predicate is treated as "not secret" so older
-- clients still work.
local function isSecretNumber(v)
	if type(issecretvalue) == "function" then
		local ok, r = pcall(issecretvalue, v)
		if ok and r then return true end
	end
	if type(canaccessvalue) == "function" then
		local ok, r = pcall(canaccessvalue, v)
		if ok and r == false then return true end
	end
	return false
end

local function usableNumber(v)
	if type(v) ~= "number" or isSecretNumber(v) then return nil end
	return v
end

-- Second return is true when the client handed back a secret, so a
-- caller that would add this to another number can refuse the whole
-- sum instead of silently dropping the secret half.
local function pcallNumber(fn, ...)
	if type(fn) ~= "function" then return nil, false end
	local ok, a = pcall(fn, ...)
	if not ok then return nil, false end
	if isSecretNumber(a) then return nil, true end
	if type(a) ~= "number" then return nil, false end
	return a, false
end

-- Combat-rating bonus for a named CR_* global. The index is only used
-- when the client actually exposes it; we do not invent 6, 24, or any
-- other fallback index.
local function combatRatingBonus(crName)
	local idx = rawget(_G, crName)
	if idx == nil then return nil, false end
	return pcallNumber(GetCombatRatingBonus, idx)
end

-- First readable named combat-rating bonus. A secret result stops the
-- search: we must not substitute a different CR_* for one the client
-- hid, and we must not add a later readable modifier to a secret rating.
local function firstRatingBonus(...)
	for i = 1, select("#", ...) do
		local n, secret = combatRatingBonus((select(i, ...)))
		if secret then return nil, true end
		if n ~= nil then return n, false end
	end
	return nil, false
end

-- The player's current Hit chance, in percent, or nil when unreadable.
-- `kind` is "spell" for a spell (or poison) 17% cap, or "melee" (default)
-- for an 8% / 9% ability cap. Spell caps use GetSpellHitModifier, never
-- GetHitModifier. The rating half prefers CR_HIT_SPELL, then the unified
-- CR_HIT, then (on clients that only expose one hit rating) CR_HIT_MELEE,
-- and only when that global is present.
function Verdict.playerHitPercent(kind)
	if kind == "spell" then
		local bonus, bSec = firstRatingBonus("CR_HIT_SPELL", "CR_HIT", "CR_HIT_MELEE")
		local mod, mSec = pcallNumber(GetSpellHitModifier)
		if bSec or mSec then return nil end
		if bonus == nil and mod == nil then return nil end
		return (bonus or 0) + (mod or 0)
	end
	-- Ranged: a hunter's own hit rating, then the unified one. The client has
	-- no separate ranged-hit modifier on Forever, so GetHitModifier is the
	-- modifier term for every non-spell kind.
	if kind == "ranged" then
		local bonus, bSec = firstRatingBonus("CR_HIT_RANGED", "CR_HIT", "CR_HIT_MELEE")
		local mod, mSec = pcallNumber(GetHitModifier)
		if bSec or mSec then return nil end
		if bonus == nil and mod == nil then return nil end
		return (bonus or 0) + (mod or 0)
	end
	local bonus, bSec = firstRatingBonus("CR_HIT_MELEE", "CR_HIT")
	local mod, mSec = pcallNumber(GetHitModifier)
	if bSec or mSec then return nil end
	if bonus == nil and mod == nil then return nil end
	return (bonus or 0) + (mod or 0)
end

-- The player's current Expertise, in percent, or nil when unreadable.
-- Only APIs that are documented to return a percent are trusted:
-- GetExpertisePercent, then GetCombatRatingBonus(CR_EXPERTISE) (the
-- client's own percent bonus) when CR_EXPERTISE is present. GetExpertise
-- is not used: its unit is not verified on Forever, and assuming it is
-- a percent would invent a conversion.
function Verdict.playerExpertisePercent()
	if type(GetExpertisePercent) == "function" then
		local ok, mh = pcall(GetExpertisePercent)
		if ok then
			local n = usableNumber(mh)
			if n ~= nil then return n end
			if isSecretNumber(mh) then return nil end
		end
	end
	local idx = rawget(_G, "CR_EXPERTISE")
	if idx == nil then return nil end
	return pcallNumber(GetCombatRatingBonus, idx)
end

-- Defense skill total, or nil when unreadable. Classic UnitDefense
-- returns base, armorBonus; both are required (Wowhead's cap is 440
-- skill, not a rating). pcallNumber would keep only the first return.
function Verdict.playerDefenseSkill()
	if type(UnitDefense) == "function" then
		local ok, base, mod = pcall(UnitDefense, "player")
		if ok then
			if isSecretNumber(base) or isSecretNumber(mod) then return nil end
			if type(base) == "number" and base > 0 then
				return base + (usableNumber(mod) or 0)
			end
		end
	end
	local dsFn = rawget(_G, "UnitDefenseSkill")
	if type(dsFn) == "function" then
		local ok, base, mod = pcall(dsFn, "player")
		if ok then
			if isSecretNumber(base) or isSecretNumber(mod) then return nil end
			if type(base) == "number" and base > 0 then
				return base + (usableNumber(mod) or 0)
			end
		end
	end
	return nil
end

-- True when the player has an off-hand weapon equipped. Classic
-- UnitAttackBothHands returns the UNARMED skill in the off-hand slots
-- when the character is not dual-wielding (a 2H or a shield), so a
-- positive off-hand total is not enough to decide. Prefer
-- OffhandHasWeapon when the client exposes it; otherwise inspect slot
-- 17 with GetInventoryItemLink and C_Item.GetItemInfoInstant (or
-- GetItemInfoInstant) and accept only INVTYPE_WEAPON /
-- INVTYPE_WEAPONOFFHAND. A shield, held-in-off-hand, or empty slot is
-- not a weapon, and the main-hand total is used.
local function offhandWeaponEquipped()
	if type(OffhandHasWeapon) == "function" then
		local ok, has = pcall(OffhandHasWeapon)
		if ok then return has and true or false end
	end
	if type(GetInventoryItemLink) ~= "function" then return false end
	local okLink, link = pcall(GetInventoryItemLink, "player", 17)
	if not okLink or type(link) ~= "string" or link == "" then return false end
	local loc
	if type(C_Item) == "table" and type(C_Item.GetItemInfoInstant) == "function" then
		local ok, _, _, _, equipLoc = pcall(C_Item.GetItemInfoInstant, link)
		if ok then loc = equipLoc end
	end
	if loc == nil and type(GetItemInfoInstant) == "function" then
		local ok, _, _, _, equipLoc = pcall(GetItemInfoInstant, link)
		if ok then loc = equipLoc end
	end
	return loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONOFFHAND"
end

-- Weapon skill total, or nil when unreadable. UnitAttackBothHands
-- returns main-hand base, main-hand modifier, off-hand base, off-hand
-- modifier — skill totals, not a combat rating. GetCombatRating
-- (CR_WEAPON_SKILL) is a rating and must not be compared to the 305 /
-- 308 skill caps. When an off-hand weapon is equipped, the lower of
-- the two totals is used, because a cap of 305/308 is only met when
-- the weaker hand reaches it. The unarmed skill Classic reports in
-- the off-hand slots for a 2H or a shield is ignored. Tests inject
-- spec.playerWeaponSkill.
function Verdict.playerWeaponSkill()
	if type(UnitAttackBothHands) == "function" then
		local ok, mainBase, mainMod, offBase, offMod = pcall(UnitAttackBothHands, "player")
		if not ok then return nil end
		if isSecretNumber(mainBase) or isSecretNumber(mainMod)
			or isSecretNumber(offBase) or isSecretNumber(offMod) then
			return nil
		end
		if type(mainBase) == "number" then
			local main = mainBase + (usableNumber(mainMod) or 0)
			if offhandWeaponEquipped() and type(offBase) == "number" then
				local off = offBase + (usableNumber(offMod) or 0)
				if off < main then return off end
			end
			return main
		end
	end
	return nil
end

function Verdict.playerLevel(spec)
	if type(spec) == "table" and type(spec.level) == "number" then
		return spec.level
	end
	return pcallNumber(UnitLevel, "player")
end

-- Resolve the current percent for a capped stat. `spec.playerHitPercent`
-- / `spec.playerExpertisePercent` override the client read so a test can
-- inject a value; the value `false` forces "cap status unknown".
function Verdict.currentCapPercent(word, spec, hitKind)
	if type(spec) == "table" then
		if word == "Hit" then
			if hitKind == "spell" then
				if spec.playerSpellHitPercent == false then return nil end
				if type(spec.playerSpellHitPercent) == "number" then
					return spec.playerSpellHitPercent
				end
				-- Fall back to a generic injected hit percent when the
				-- test (or a unified-rating client) supplies only one.
				if spec.playerHitPercent == false then return nil end
				if type(spec.playerHitPercent) == "number" then return spec.playerHitPercent end
			elseif hitKind == "ranged" then
				if spec.playerRangedHitPercent == false then return nil end
				if type(spec.playerRangedHitPercent) == "number" then
					return spec.playerRangedHitPercent
				end
				if spec.playerHitPercent == false then return nil end
				if type(spec.playerHitPercent) == "number" then return spec.playerHitPercent end
			else
				if spec.playerHitPercent == false then return nil end
				if type(spec.playerHitPercent) == "number" then return spec.playerHitPercent end
			end
		elseif word == "Expertise" then
			if spec.playerExpertisePercent == false then return nil end
			if type(spec.playerExpertisePercent) == "number" then return spec.playerExpertisePercent end
		end
	end
	if word == "Hit" then return Verdict.playerHitPercent(hitKind) end
	if word == "Expertise" then return Verdict.playerExpertisePercent() end
	return nil
end

-- Current value in the cap's unit ("percent" or "raw").
function Verdict.currentCapValue(word, spec, unit)
	if unit == "raw" then
		if type(spec) == "table" then
			if word == "Defense" then
				if spec.playerDefense == false then return nil end
				if type(spec.playerDefense) == "number" then return spec.playerDefense end
			elseif word == "WeaponSkill" then
				if spec.playerWeaponSkill == false then return nil end
				if type(spec.playerWeaponSkill) == "number" then return spec.playerWeaponSkill end
			end
		end
		if word == "Defense" then return Verdict.playerDefenseSkill() end
		if word == "WeaponSkill" then return Verdict.playerWeaponSkill() end
		return nil
	end
	return Verdict.currentCapPercent(word, spec)
end

-- Clamp a contribution into the window [after, cap] (either bound
-- optional). `current` is the player's total INCLUDING the worn item,
-- in the same unit as cap/after (percent, or raw skill/rating).
-- When unit is "percent", cand/worn values are ratings and are divided
-- by ratingPerPercent. When ratingPerPercent is 1 (or valueUnit is
-- "percent"), the stored values are already percent and are used as-is.
-- When unit is "raw", cand/worn are used as-is. A missing or zero
-- ratingPerPercent is not invented: the raw values are ranked and cap
-- status is "unknown".
-- Returns (effective_delta, capStatus) where capStatus is "unknown",
-- "below", or "at".
function Verdict.clampedWindowDelta(candRating, wornRating, current, cap, after, ratingPerPercent, unit)
	local candVal, wornVal
	local scaleUnknown = false
	if unit == "raw" then
		candVal = tonumber(candRating) or 0
		wornVal = tonumber(wornRating) or 0
	else
		local scale = tonumber(ratingPerPercent)
		if type(scale) ~= "number" or scale == 0 then
			-- No sourced conversion. Rank the raw values and report
			-- cap status unknown; do not invent a factor.
			candVal = tonumber(candRating) or 0
			wornVal = tonumber(wornRating) or 0
			scaleUnknown = true
		else
			candVal = (tonumber(candRating) or 0) / scale
			wornVal = (tonumber(wornRating) or 0) / scale
		end
	end
	if scaleUnknown or type(current) ~= "number" then
		return candVal - wornVal, "unknown"
	end
	local wornTotal = current
	local candTotal = current - wornVal + candVal
	local lo = (type(after) == "number") and after or 0
	local hi = (type(cap) == "number") and cap or math.huge
	local function effective(x)
		if x > hi then x = hi end
		if x < lo then x = lo end
		return x
	end
	local status
	if type(cap) == "number" then
		status = (current >= cap and "at") or "below"
		if effective(candTotal) < cap or effective(wornTotal) < cap then
			status = "below"
		end
	else
		-- After-only window (e.g. Hit after 8% with no upper cap).
		status = "below"
	end
	return effective(candTotal) - effective(wornTotal), status
end

-- Back-compat wrapper used by existing Ret cap tests: one upper percent
-- cap, no floor, rating-to-percent conversion.
function Verdict.clampedPercentDelta(candRating, wornRating, current, cap, ratingPerPercent)
	return Verdict.clampedWindowDelta(candRating, wornRating, current, cap, 0, ratingPerPercent, "percent")
end

local function orderProfileLabel(profile, src)
	local pname = type(profile) == "table" and profile.name or "no profile"
	if src == "chosen" or src == "talents" then
		pname = tostring(pname) .. " (" .. src .. ")"
	end
	return pname
end

-- A one-line caveat from profile.caveat, or nil. Easy to drop when
-- the Wowhead page is updated: remove the data entry and regenerate.
function Verdict.profileCaveat(profile)
	if type(profile) == "table" and type(profile.caveat) == "string" and profile.caveat ~= "" then
		return profile.caveat
	end
	return nil
end

function Verdict.appendCaveat(profile, text)
	local c = Verdict.profileCaveat(profile)
	if c and type(text) == "string" then
		return text .. " — " .. c
	end
	return text
end

-- (Jeremy, Dec 5, 2026) LIST-ATTRIBUTED NAMING: on a list whose
-- source ranks Intellect for Champion of the Light — the profile
-- carries intellectCotl, set at the data from the source evidence
-- (the two Retribution lists; no other list is annotated without
-- its own evidence) — a deciding Intellect is DISPLAYED with the
-- reason it is ranked: "Intellect (ranked for Champion of the
-- Light)". ONE derivation, shared by the two surfaces that display
-- the decider: orderReason (the stored reason text) and the
-- detail's decidedByLabel (the tooltip headline's display label,
-- v0.3.65-beta — Jeremy ruled the headline carries it too). The
-- detail's decidedBy itself keeps the bare word on every surface,
-- because other consumers read the stat name itself.
local function decidedByDisplayName(profile, decidedBy)
	if decidedBy == "Intellect" and type(profile) == "table"
		and profile.intellectCotl == true then
		return "Intellect (ranked for Champion of the Light)"
	end
	return decidedBy
end

function Verdict.orderReason(profile, kind, decidedBy, profileSource, extra)
	local pname = orderProfileLabel(profile, profileSource)
	local decName = decidedByDisplayName(profile, decidedBy)
	local text
	if kind == "trade-off" then
		local named = type(decName) == "string" and decName or "stats in the same tier"
		text = "decided by " .. named .. " [" .. pname .. "] — " .. (extra or "those stats conflict")
	elseif kind == "no change" then
		local head = "nothing ranked moves either way [" .. pname .. "]"
		if type(extra) == "string" and extra ~= "" then
			text = head .. " — " .. extra
		else
			text = head
		end
	elseif type(decName) == "string" and decName ~= "" then
		text = "decided by " .. decName .. " [" .. pname .. "]"
	else
		text = "[" .. pname .. "]"
	end
	return Verdict.appendCaveat(profile, text)
end

local function formatBound(value, unit)
	if type(value) ~= "number" then return nil end
	local isPct = (unit ~= "raw")
	if value == math.floor(value) then
		if isPct then return string.format("%d%%", value) end
		return string.format("%d", value)
	end
	if isPct then return tostring(value) .. "%" end
	return tostring(value)
end

-- Display labels for order-only Trade-off clauses. Tokens that are already
-- player-facing (Strength, Hit, Crit, …) pass through playerWord unchanged.
local ORDER_STAT_LABEL = {
	WeaponDps = "Weapon DPS",
	WeaponSpeed = "Weapon Speed",
	WeaponSkill = "Weapon Skill",
	AttackPower = "Attack Power",
	BonusArmor = "Bonus Armor",
	SpellDamage = "Spell Damage",
	SpellPower = "Spell Power",
	SpellPenetration = "Spell Penetration",
	BlockChance = "Block Chance",
	ExpertiseRating = "Expertise Rating",
}

-- U+2212 MINUS SIGN, so a screenshot can tell a loss from a hyphenated name.
local TRADE_OFF_MINUS = "\226\136\146"

function Verdict.orderStatLabel(word)
	if type(word) ~= "string" then return word end
	return ORDER_STAT_LABEL[word] or playerWord(word) or word
end

-- "Trade-off: +Intellect vs −Strength, −Stamina". Gains and losses are
-- already in published-tier order.
function Verdict.tradeOffText(gains, losses)
	local function listed(words, sign)
		local bits = {}
		for _, word in ipairs(words or {}) do
			bits[#bits + 1] = sign .. tostring(Verdict.orderStatLabel(word))
		end
		return table.concat(bits, ", ")
	end
	return listed(gains, "+") .. " vs " .. listed(losses, TRADE_OFF_MINUS)
end

-- THE UNIVERSAL TIEBREAK — Armor, then Block; two-sided; absence NEUTRAL.
--
-- (card t_a4124aed) Upstream's gate-9 tail, lifted into ONE named function
-- because it has TWO callers now:
--
--   * the ordinal tail in `Verdict.evaluate` (upstream's own loop: same words,
--     same order, same sentences — it calls this instead of spelling the rule
--     out, so there is no second copy to drift);
--   * the pack's ORDER-ONLY layer, which every shipped profile uses. That layer
--     answers FIRST (Verdict.weightedVerdict is asked before the ordinal path)
--     and it answers definitively: no Wowhead order ranks block VALUE — the
--     Protection (Balanced) list ranks `BlockChance`, a different tooltip word —
--     and the damage lists do not rank Armor at all. So the order walk found no
--     ranked difference and returned "no change" for a pair it never looked at,
--     while upstream's ordinal path answered "upgrade: more Block (20 vs 10) on
--     an otherwise equal item" for the same +20/+10 Block tie. Two sources of
--     truth for one judgement, disagreeing: the same item read differently in
--     the two trees, and only the vendored build is what a player runs.
--
-- The rule is the one E2 (t_8bc7d7f2) and Tier B (t_73e20edb) already ruled:
-- Armor and Block break a REMAINING tie, and only that. A word one side carries
-- and the other does not is an ABSENCE, not a win (rawget keeps absence
-- distinguishable from a literal 0, which is a value), and a ranked loss still
-- makes the pair a trade-off — which is why this is consulted only where nothing
-- ranked differs, in either path.
--
-- `allow` is evaluate's armour-material veto, as in the tail it came from; a
-- caller that has already wrapped the answer (the order path finishes through
-- its own `allow`) passes nil and gets the raw tiebreak.
--
-- Returns the verdict, the reason, and the deciding word with both values, or
-- nothing when the pair has no two-sided Armor/Block difference.
function Verdict.universalTiebreak(candStats, eqStats, order, allow)
	local cand = (type(candStats) == "table") and candStats or {}
	local eq   = (type(eqStats)   == "table") and eqStats   or {}

	for _, word in ipairs(Verdict.relevanceSet(order)) do
		local c = rawget(cand, word)
		local e = rawget(eq, word)
		-- The SAME epsilon floor the ranked walk uses (Verdict.ranksAsDifferent,
		-- card t_a5de2f16): a difference that layer already called equal must
		-- not come back as a decision here, so float noise cannot mint an
		-- upgrade (tests/touchstone_tiebreak_single_rule_spec.lua).
		if c ~= nil and e ~= nil and Verdict.ranksAsDifferent(e - c) then
			if c > e then
				local reason = "upgrade: more " .. word .. " (" .. c .. " vs "
					.. e .. ") on an otherwise equal item"
				if type(allow) == "function" then
					local v, r = allow("UPGRADE", reason)
					if v ~= "UPGRADE" then return v, r, word, c, e end
				end
				return "UPGRADE", reason, word, c, e
			end
			return "NOT_UPGRADE", "less " .. word .. " (" .. c .. " vs "
				.. e .. ") on an otherwise equal item", word, c, e
		end
	end
	return nil
end

-- Walk one order-only profile. Returns the same (verdict, reason, detail)
-- contract as weightedVerdict.
--
-- Conservative Pareto (Mightie, 2026-11-12): an Upgrade requires the
-- candidate to be equal or better on every ranked stat and better on at
-- least one. A loss on the first differing ranked tier is a Downgrade,
-- even if later ranked stats improve (the Ret cloak ruling). A gain on
-- the first differing tier with a later ranked loss is a Trade-off.
-- Unranked stats never decide a gain or a loss, and they can never overturn
-- a ranked one — but a TWO-SIDED Armor/Block difference on an otherwise equal
-- pair is the universal tiebreak's job (Verdict.universalTiebreak, card
-- t_a4124aed), because no shipped order ranks block VALUE and the damage
-- orders do not rank Armor, and answering "no change" there would disagree
-- with upstream for the same pair.
-- Ranked equality is |signedDelta| <= WEIGHT_EPSILON, so float noise
-- cannot mint an Upgrade. Intra-tier bundles and cap clamps are
-- unchanged; only the early return that ignored later ranked losses
-- is gone.
-- (fk/verdict-enchant-only-loss, Mightie 2026-11-29: "one stam loss shouldnt
-- equal gaining more stats ... its an upgrade. Especially for a non hardcore
-- server.") This loosens the Nov 12 Conservative Pareto rule for the LOWEST
-- PRIORITY stats only. When the highest-ranked changed tier is a gain, a loss
-- on one of the profile's bottom MINOR_LOSS_BOTTOM_TIERS tiers is minor and no
-- longer blocks Upgrade. At 1 that is the profile's last tier: Stamina for most
-- DPS and healer lists (Resto druid, Ret, Balance, Hunters, Mages, Priests,
-- Rogues), Spirit for Warlocks and Holy paladin; a tank list's last tier is
-- an offensive stat. It is the bottom of the list on purpose, not "N tiers
-- below the gain": Ret ranks Strength 7th of 9, and a distance rule would wave
-- off a Strength loss. The loss must also be SMALL: no more stat points lost
-- on those tiers than gained on the ranked tiers above (+3 Spirit forgives -1
-- Stamina; +1 Agility does not forgive -10 Stamina). Raise the constant to
-- forgive more, 0 restores the Nov 12 rule. No invented weights: tier
-- positions and the item's own numbers only.
Verdict.MINOR_LOSS_BOTTOM_TIERS = 1

-- The ONE place the minor-loss size check turns a stat amount into points.
-- `units` is the usable amount in the parser's own unit for `word` (a rating
-- for Hit/Crit/Haste/Parry/Block, which the parser lifts from percent text at
-- Verdict.PERCENT_TO_RATING's rate; a plain number for primaries). Today a
-- point is a parser unit, so 1% crit (14 rating) weighs 14 Stamina. That is an
-- open question for Mightie; to count one point per percent instead, return
-- units / (Verdict.ratingFromPercent(word, 1) or 1) here.
function Verdict.minorLossPoints(word, units)
	local _ = word
	return tonumber(units) or 0
end

-- (fk/healer-spellpower-fold, Mightie Nov 29) SPELL POWER HEALS. A genuine
-- SpellPower word — a printed "+N Spell Power" line, or the client's own
-- ITEM_MOD_SPELL_POWER read — means N healing AND N damage. (The combined
-- "Increases damage and healing done by magical spells and effects by up to
-- N" sentence no longer arrives as one: the parser lands it split, Healing
-- with SpellDamage in the `also` slot, so the two shapes of the same fact
-- net against each other — the Skullcrusher fix, Dec 12, 2026.) The
-- Wowhead healer lists (Resto Druid, Holy Paladin, Holy Priest) rank
-- "Healing Power" and never name Spell Power, so before this the line
-- was unranked and silently dropped: a staff with
-- +18 Spell Power read as a Spirit Trade-off against a club with +2 Spirit. On a
-- list that ranks Healing and does NOT rank SpellPower, the SpellPower amount is
-- added to Healing (one point of each is one point of healing, so this is a sum,
-- not a conversion). A list that ranks SpellPower itself keeps it where the page
-- put it, untouched.
local function ranksWord(profile, word)
	if type(profile) ~= "table" or type(profile.tiers) ~= "table" then return false end
	for _, tier in ipairs(profile.tiers) do
		for _, w in ipairs(type(tier) == "table" and type(tier.stats) == "table" and tier.stats or {}) do
			if w == word then return true end
		end
	end
	return false
end

--- A copy of `stats` with SpellPower folded into Healing, or `stats` itself.
function Verdict.foldSpellPowerIntoHealing(stats)
	if type(stats) ~= "table" then return stats end
	local sp = tonumber(stats.SpellPower)
	if sp == nil or sp == 0 then return stats end
	local out = {}
	for k, x in pairs(stats) do out[k] = x end
	out.Healing = (tonumber(out.Healing) or 0) + sp
	out.SpellPower = nil
	return out
end

--- True when this order profile should read SpellPower as Healing.
function Verdict.healingAbsorbsSpellPower(profile)
	return ranksWord(profile, "Healing") and not ranksWord(profile, "SpellPower")
end

-- Whether this spec is a healer-model spec AT ALL: its profile ranks Healing
-- Power (a healer list), or the evaluation is a healing one. A caster, melee
-- or tank list is not (Review on 16cc41e). NOTE (Wonder audit A-6): this
-- broader predicate no longer GATES the armour seam — the seam asks
-- Verdict.healingContext, the same gate as weapons, so a healer the weapon
-- gate holds back for a role choice is held back here too. This function
-- remains the "is it a healer list" question its other readers ask.
function Verdict.healerModelFor(spec)
	if type(spec) ~= "table" then return false end
	local ok, profile = pcall(Verdict.profileFor, spec)
	if ok and ranksWord(profile, "Healing") then return true end
	return type(Verdict.healingContext) == "function" and Verdict.healingContext(spec) == true
end

-- Whether Spell Power counts as healing for this spec in the healer model:
-- its profile ranks Healing Power and not Spell Power, or the evaluation is a
-- healing one (Verdict.healingContext).
function Verdict.spellPowerHealsFor(spec)
	if type(spec) ~= "table" then return false end
	local ok, profile = pcall(Verdict.profileFor, spec)
	if ok and Verdict.healingAbsorbsSpellPower(profile) then return true end
	return type(Verdict.healingContext) == "function" and Verdict.healingContext(spec) == true
end

-- (fk/healer-spellpower-fold, Mightie Nov 29: "with any role something like
-- this shouldnt be considered. Way to many stat losses") A LOPSIDED TRADE IS A
-- DOWNGRADE. When the first changed ranked tier is a gain (not an intra-tier
-- conflict) but the ranked losses add up to at least this many times the ranked
-- gains (usable points, scored by Verdict.lopsidedPoints, by default the
-- minor-loss rule's Verdict.minorLossPoints), the answer is Downgrade instead
-- of Trade-off, for every profile, and for weapons while
-- Verdict.LOPSIDED_WEAPONS is true.
-- On Resto's 7-position Dungeon list, +2 Spirit (position 4, 4/7 each)
-- against -4 Intellect (position 5, 3/7 each) is 12/7 lost vs 8/7 gained,
-- exactly 1.5x: a Downgrade. +2 Spirit against -3 Intellect (1.125x) stays a
-- Trade-off. It runs after the minor-loss and enchant-only reliefs, so a loss
-- they forgive is never counted here. A pair the lower-armor material rule
-- already turned into Not an upgrade keeps that answer and its wording; the
-- lopsided wording appears only where this rule changed the verdict.
--
-- Only stats whose points sit on one scale are counted: the primaries and the
-- spell power family. A rating lifted from percent text (Hit, Crit, Haste,
-- Expertise, Defense), weapon DPS, weapon skill, Attack Power, MP5 and Armor are
-- on other scales, and nothing here converts them. So a gain on one of those
-- turns the rule off (it cannot say the gain is small), and a loss on one of
-- those is left out of the count (it can only make the rule fire less often).
--
-- The knobs pending Mightie's policy answers, each in one place:
--   Verdict.LOPSIDED_LOSS_RATIO   the ratio (1.5), compared exactly as a
--                                 fraction (Verdict.lopsidedRatioParts).
--   Verdict.LOPSIDED_WEAPONS      whether strict (weapon) comparisons use it.
--   Verdict.lopsidedUnits         how one word's points are scored: parser
--                                 points times the whole-number tier weight
--                                 (Verdict.lopsidedTierRank; LOPSIDED_TIER_WEIGHT
--                                 switches it off). Verdict.lopsidedPoints is
--                                 the same number divided by N, for display.
--   Verdict.LOPSIDED_HEALER_MATH_WINS
--                                 ordering against the healer model. The rule
--                                 runs in Verdict.orderVerdict (after the #69
--                                 reliefs, before the Trade-off return) and
--                                 carries the Trade-off it replaced on its
--                                 detail. While this is true, the two healer
--                                 seams (armor and weapon) still ask the model
--                                 about that Trade-off, and a model answer
--                                 wins; the Downgrade stands only where the
--                                 model is not asked or declines
--                                 (Verdict.lopsidedDeferred is the one test).
--
-- Mightie, Nov 29 1:38 PM: 1.5x; weapons too; "Healer math wins". 1:39 PM:
-- lower-ranked stats count for less (the tier weight below).
Verdict.LOPSIDED_LOSS_RATIO = 1.5
Verdict.LOPSIDED_WEAPONS = true
Verdict.LOPSIDED_HEALER_MATH_WINS = true

-- The Trade-off a lopsided Downgrade replaced, as (v, r, d), when the healer
-- model should still be asked about it; nil otherwise.
function Verdict.lopsidedDeferred(v, d)
	if Verdict.LOPSIDED_HEALER_MATH_WINS ~= true then return nil end
	if v ~= "NOT_UPGRADE" or type(d) ~= "table" or type(d.lopsided) ~= "table" then return nil end
	local t = d.lopsidedTradeOff
	if type(t) ~= "table" or t[1] ~= TRADE_OFF then return nil end
	return t[1], t[2], t[3]
end
-- TIER WEIGHT (Mightie, Nov 29 1:39 PM: "I think the damage gain would
-- outweigh the life loss for a dps class"). A stat's points count by where it
-- sits on the list: the top position counts in full, and each position down
-- counts one step less, down to 1/N on the last of N positions.
-- Weight = (N - position + 1) / N.
-- Positions count DISTINCT ranked stats: a tier is a position only when it
-- names a stat no tier above it named. A cap window's second row (Hit until
-- 8%, then Hit again lower down) or a repeated stat does not add a position,
-- so it does not dilute the weights; a repeated tier sits at the position of
-- the distinct tier above it. So on Frost's Dungeon list (6 positions), +10
-- Spell Power (position 3, 4/6) against -20 Stamina (position 6, 1/6) is 6.7
-- gained vs 3.3 lost: a Trade-off. Arms Dungeon lists Hit twice, so it has 6
-- positions, not 7: +10 Strength (position 4, 3/6) against -20 Agility
-- (position 5, 2/6) is 5 gained vs 6.7 lost, 1.33x: a Trade-off.
--
-- The rule compares whole numbers: each side is the sum of units times
-- (N - position + 1), and the ratio p/q, so the 1.5x line is
-- 2 * lost >= 3 * gained with no rounding.
Verdict.LOPSIDED_TIER_WEIGHT = true

-- Position of each tier (1..N) and N, counting distinct ranked stats only.
-- A `levelingOnly` tier that is INACTIVE at this level (level >= 60) is not a
-- position on the board the player is choosing from: counting it inflated N,
-- which shrank every other tier's weight and left the bottom-slot forgiveness
-- with nothing to forgive (the L60 SHAMAN.resto leveling-only tail).
local function distinctPositions(profile, level)
	local posOf, seen, pos = {}, {}, 0
	if type(profile) ~= "table" or type(profile.tiers) ~= "table" then return posOf, 0 end
	local outAt60 = type(level) == "number" and level >= 60
	for i, tier in ipairs(profile.tiers) do
		if outAt60 and type(tier) == "table" and tier.levelingOnly == true then
			posOf[i] = math.max(pos, 1)
		else
			local new = false
			for _, w in ipairs(type(tier) == "table" and type(tier.stats) == "table" and tier.stats or {}) do
				if not seen[w] then
					seen[w] = true
					new = true
				end
			end
			if new then pos = pos + 1 end
			posOf[i] = math.max(pos, 1)
		end
	end
	return posOf, pos
end

-- The first tier index that counts as a BOTTOM slot for the minor-loss
-- forgiveness at `level`; nil when the profile has no tiers, and n + 1 when no
-- slot qualifies (so no loss is ever inside it). `levelingOnly` tiers are not
-- on the board at 60, so they are skipped: at L60 the bottom slot is the last
-- ACTIVE tier, not the last entry in the array.
function Verdict.minorLossFloor(profile, bottom, level)
	if type(profile) ~= "table" or type(profile.tiers) ~= "table" then return nil end
	local n = #profile.tiers
	if n == 0 then return nil end
	local b = tonumber(bottom) or 0
	if b <= 0 then return n + 1 end
	local outAt60 = type(level) == "number" and level >= 60
	local active = {}
	for i = 1, n do
		local tier = profile.tiers[i]
		if not (outAt60 and type(tier) == "table" and tier.levelingOnly == true) then
			active[#active + 1] = i
		end
	end
	if #active == 0 then return n + 1 end
	local startAt = #active - b + 1
	if startAt < 1 then startAt = 1 end
	return active[startAt]
end

--- Whole-number weight (N - position + 1) and N for tier `tierIdx`; (1, 1)
--- when the weight is off or the tier is unknown. `level` decides whether a
--- levelingOnly tier is on the board (see distinctPositions).
function Verdict.lopsidedTierRank(tierIdx, profile, level)
	if Verdict.LOPSIDED_TIER_WEIGHT ~= true then return 1, 1 end
	local posOf, n = distinctPositions(profile, level)
	local t = posOf[tonumber(tierIdx) or -1]
	if n < 1 or t == nil then return 1, 1 end
	return n - t + 1, n
end
function Verdict.lopsidedTierWeight(tierIdx, profile, level)
	local w, n = Verdict.lopsidedTierRank(tierIdx, profile, level)
	return w / n
end
--- One word's points in whole-number weight units, and N (the divisor).
function Verdict.lopsidedUnits(word, units, tierIdx, profile, level)
	local w, n = Verdict.lopsidedTierRank(tierIdx, profile, level)
	return Verdict.minorLossPoints(word, units) * w, n
end
function Verdict.lopsidedPoints(word, units, tierIdx, profile, level)
	local u, n = Verdict.lopsidedUnits(word, units, tierIdx, profile, level)
	return u / n
end
--- LOPSIDED_LOSS_RATIO as a fraction p, q (1.5 is 3, 2), so the test is
--- q * lost >= p * gained in whole numbers.
function Verdict.lopsidedRatioParts(ratio)
	local r = tonumber(ratio)
	if r == nil or r <= 0 then return nil end
	for q = 1, 1000 do
		local p = math.floor(r * q + 0.5)
		if math.abs(p - r * q) < 1e-9 then return p, q end
	end
	return r, 1
end
Verdict.LOPSIDED_POINT_WORDS = {
	Strength = true, Agility = true, Stamina = true, Intellect = true, Spirit = true,
	Healing = true, SpellPower = true, SpellDamage = true, HolyPower = true,
	FirePower = true, FrostPower = true, ShadowPower = true, NaturePower = true,
	ArcanePower = true,
}

-- (fk/healer-spellpower-fold, Mightie Nov 29 2:14 PM: "For a dps warrior
-- gaining 10 str and losing agility is always an upgrade") STAT DOMINANCE.
-- For the specs listed here, the first stat decides before the stats it
-- dominates: when one item has more Strength and the other more Agility, the
-- Agility difference is set aside before the tier walk, however large. An
-- item ahead on both keeps both gains. So +10 Strength for -20
-- Agility is an Upgrade, and by the same token the reverse (+20 Agility for
-- -10 Strength) is a Downgrade. Every other stat on the item is judged by the
-- normal rules (minor losses, lopsided, Trade-off). Items with equal Strength
-- compare Agility as usual. Keyed by class and spec key, so it covers every
-- list the spec uses (Leveling, Dungeon, Raid). Only Arms and Fury Warriors,
-- as Mightie said; other specs need his word first — a spec enters this table
-- only on the owner's word, and its row records the ruling that armed it.
-- ARMED by Jeremy's word, Dec 28 2026 (call (b), cards t_3086d661 /
-- t_15d4929f): the Paladin SHOCKADIN row below. A row without a `ratioCap`
-- field keeps the amounts-blind rule above, byte for byte (the Warriors'
-- two rows); a row with one is BOUNDED (see the Shockadin row's comment).
-- Mightie's rule, in his words (Nov 29 2:14 PM): "For a dps warrior gaining
-- 10 str and losing agility is always an upgrade". As built and kept on
-- purpose: amounts do not matter (+1 Strength for -50 Agility is an Upgrade),
-- and it applies on every list, Leveling included. Fury Leveling ranks
-- Strength above Agility, and so does Arms Leveling, whose order comes from
-- Mightie's WoW Forever level 60 stat priority doc (see that list's order
-- note). The lists alone would still let amounts count (+1 Strength for -20
-- Agility is a lopsided Downgrade without this rule), so the rule stays.
-- Since the Agility difference is set aside, an Agility gain cannot help
-- forgive a Strength loss (#69). A worse armor material does not soften the
-- resulting Upgrade (#71). Mightie, 2:27 PM: Warriors only; no reason text
-- for it.
Verdict.STAT_DOMINANCE = {
	WARRIOR = {
		arms = { Strength = { "Agility" } },
		fury = { Strength = { "Agility" } },
	},
	-- SHOCKADIN — ARMED BY JEREMY'S WORD (Dec 28 2026, call (b), cards
	-- t_3086d661 / t_15d4929f): his live finding was three Shockadin (Dungeon)
	-- spell-power trades reading "Not an upgrade". A Shockadin's spell-damage
	-- gain decides before opposing Strength — BOUNDED, not amounts-blind. The
	-- kit itself ranks Spell Damage above Strength (W15 / W21); the row is
	-- what makes a proportionate trade an Upgrade instead of a Trade-off.
	--
	--   ratioCap = 1.5   the fence — ONE optional numeric field on the row.
	--                    Absent (the Warriors' rows) = unbounded, the old
	--                    amounts-blind rule byte for byte. Present = the
	--                    bound below, evaluated in BOTH directions.
	--
	-- The fence (Verdict.setAsideWithMap): the side ahead on a Spell Damage
	-- word (SpellPower / SpellDamage / HolyPower) decides before a dominated
	-- stat ONLY while that side's WHOLE ranked trade is not lopsided — its
	-- total ranked loss (the dominated difference included) no more than
	-- ratioCap x its total ranked gain, both in the pack's own tier-weighted
	-- points (Verdict.lopsidedTierRank: tier positions and the item's own
	-- numbers, no invented weights). ratioCap 1.5 is the pack's own lopsided
	-- bar (Verdict.LOPSIDED_LOSS_RATIO): the dominance holds exactly while
	-- the normal walk would NOT have called the trade lopsided. Past the
	-- cap the fence refuses: the pair is weighed as it stands and the Spell
	-- Damage difference is set aside, so the dominated stat's gain decides.
	-- Measured on the live pairs (Dungeon, 12 positions: Spell Damage 6/12,
	-- Strength 5/12, Agility 4/12, Intellect 3/12, Stamina 1/12):
	--   * Lead Surveyor's Mantle: +15 Spell Damage, +14 Intellect (132 pts
	--     gained) for -11 Strength, -11 Stamina (66 pts lost) — 0.50, inside
	--     the cap, Spell Damage decides, UPGRADE.
	--   * Courier's Clasp (48 gained vs 40 lost, 0.83) and Woodseed Hoop
	--     (42 vs 34, 0.81) — inside the cap, UPGRADE by Spell Damage.
	--   * +1 Spell Power against -50 Strength: 250 lost vs 6 gained — the
	--     fence refuses; the pair reads NOT an upgrade (decided by Strength).
	--   * the "sticky green" trap: a worn +1 Spell Power piece does NOT lock
	--     the slot against a +50 Strength / +50 Stamina piece with no spell
	--     power — 300 lost vs 6 gained, refused, and the Strength gain
	--     decides: UPGRADE for the Strength piece.
	--   * Supple Scorpid Leggings vs Warbear Woolies: +12 Spell Damage,
	--     +4 Stamina (76 pts gained) for -18 Strength, -18 Agility (162 pts
	--     lost, 2.13) — refused; Strength stays and the walk's lopsided rule
	--     answers NOT_UPGRADE. Strip the worn Agility line and the loss is
	--     90 pts (1.18) — inside the cap, UPGRADE: Agility is what holds it.
	--
	-- ONLY Strength is dominated, on purpose — STAMINA IS NOT:
	--   * Stamina is a survivability stat: trading it for damage at 55 is not
	--     the offense-for-offense swap Strength is, so a Stamina loss is
	--     never set aside by this row — it counts in the fence's loss side
	--     and then stays in the walk, judged by the kit's normal rules (the
	--     bottom-tier minor-loss relief forgives it only while the ranked
	--     gains above it cover the points lost; +1 Spell Power against -50
	--     Stamina reads NOT_UPGRADE).
	--   * Agility is NOT dominated: the negative control above is held by
	--     Agility (strip the worn Agility line and the same pair reads
	--     UPGRADE), so dominating it would flip the control.
	--   * Intellect is NOT dominated: the Champion-of-the-Light bridge
	--     (0.9 x Strength at 3/5, 1.08 at 5/5 per the Dec 24 sim research)
	--     keeps it priced, close enough to Spell Damage that a spell-power
	--     gain must not overrule any Intellect loss whatever its size.
	--   * Spirit is unranked on the Shockadin raid and dungeon lists, so it
	--     never decides either way; on the leveling list Strength and
	--     Stamina are unranked, so the row is inert there.
	-- All three words of the Spell Damage tier (SpellPower, SpellDamage,
	-- HolyPower) are keys, so a "+N Spell Power" line, a "damage and healing
	-- ... by up to N" sentence and a "+N Holy Damage" line each dominate
	-- Strength. Keyed by weightsKey "shockadin" alone, so Retribution, Holy
	-- and the three Protection kits are untouched (their weightsKeys are
	-- ret / holy / prot / prot_*).
	PALADIN = {
		shockadin = {
			ratioCap = 1.5,
			SpellPower  = { "Strength" },
			SpellDamage = { "Strength" },
			HolyPower   = { "Strength" },
		},
	},
}

--- The dominance map for `spec` ({ [word] = { dominatedWord, ... } }) or nil.
function Verdict.dominanceFor(spec)
	if type(spec) ~= "table" or type(Verdict.STAT_DOMINANCE) ~= "table" then return nil end
	local byClass = Verdict.STAT_DOMINANCE[spec.class]
	if type(byClass) ~= "table" then return nil end
	local m = byClass[spec.weightsKey]
	return type(m) == "table" and m or nil
end

--- The set-aside itself, over one dominance map ({ [word] = { dominated,
--- ... } }): `cand`, `eq` with each dominated difference set aside (copies,
--- or the tables themselves), and the list of { word, by, gained } it set
--- aside. Both dominance sources (the named map and the profile-derived
--- map below) run through this one loop, so the semantics can never drift
--- between them.
-- `fenceFn` (optional) is asked about each difference before it is set
-- aside: fenceFn(word, candVal, eqVal, dominantWord, domCand, domEq)
-- returns a blocked entry to KEEP the difference in the walk (the entry
-- rides out as the fourth return), or nil to set it aside as usual.
-- Only the profile-derived set-aside passes one (the pool fence); the
-- named map's call passes none.
--
-- THE RATIO CAP (card t_15d4929f — Jeremy's call (b), Dec 28 2026). A
-- named dominance row may carry ONE optional numeric field, `ratioCap`:
-- absent (the Warriors' rows) = unbounded, the amounts-blind rule above,
-- byte for byte; present = the fence below, evaluated in BOTH directions.
-- The fence: the side ahead on a dominant word decides before a dominated
-- stat only while the dominated difference, in the pack's own tier-weighted
-- whole points (Verdict.lopsidedTierRank: tier positions and the item's own
-- numbers — no invented weights), is no more than ratioCap x that side's
-- total ranked gain points (every stat the profile in force ranks, on the
-- same scale). Past the cap the fence refuses: the dominated stat decides
-- instead, and the dominant word's difference is set aside. With no tier
-- scale to measure on (an unresolvable profile) the cap stays unarmed.
local function setAsideWithMap(cand, eq, m, fenceFn, profile, level)
	if type(m) ~= "table" then return cand, eq, nil end
	local c2, e2, setAside, blocked = cand, eq, nil, nil
	local function copy(t)
		local out = {}
		for k, x in pairs(t) do out[k] = x end
		return out
	end
	local function blank(word)
		if c2 == cand then c2 = copy(cand) end
		if e2 == eq then e2 = copy(eq) end
		c2[word], e2[word] = nil, nil
	end
	local capP, capQ = nil, nil
	do
		local cap = tonumber(m.ratioCap)
		if cap ~= nil and cap > 0 then
			capP, capQ = Verdict.lopsidedRatioParts(cap)
		end
	end
	local firstTier = nil
	if capP ~= nil and type(profile) == "table" and type(profile.tiers) == "table" then
		firstTier = {}
		local outAt60 = type(level) == "number" and level >= 60
		for i, tier in ipairs(profile.tiers) do
			if type(tier) == "table" and tier.special == nil
				and not (outAt60 and tier.levelingOnly == true) then
				for _, w in ipairs(type(tier.stats) == "table" and tier.stats or {}) do
					if firstTier[w] == nil then firstTier[w] = i end
				end
			end
		end
	end
	if firstTier == nil then capP, capQ = nil, nil end
	local function rankedPoints(side, other)
		local gain, loss = 0, 0
		for w, idx in pairs(firstTier or {}) do
			local d = (tonumber(side[w]) or 0) - (tonumber(other[w]) or 0)
			if d ~= 0 then
				local pts = math.abs(d) * (Verdict.lopsidedTierRank(idx, profile, level))
				if d > 0 then gain = gain + pts else loss = loss + pts end
			end
		end
		return gain, loss
	end
	for word, dominated in pairs(m) do
		if word ~= "ratioCap" and type(dominated) == "table" then
			local cw, ew = tonumber(cand[word]) or 0, tonumber(eq[word]) or 0
			if cw ~= ew then
				-- The dominated words differing the other way, and their
				-- magnitudes: an item ahead on both keeps both gains.
				local diffs = {}
				for _, w in ipairs(dominated) do
					local cd, ed = tonumber(c2[w]) or 0, tonumber(e2[w]) or 0
					if cd ~= ed and (cd > ed) ~= (cw > ew) then
						diffs[#diffs + 1] = w
					end
				end
				if #diffs > 0 then
					local inCap = true
					if capP ~= nil then
						-- The dominant side's WHOLE ranked trade: every ranked
						-- loss it takes (the dominated difference included)
						-- against every ranked gain it makes. The dominance
						-- holds exactly while that trade is not lopsided by
						-- the row's own ratioCap.
						local A = (cw > ew) and cand or eq
						local B = (cw > ew) and eq or cand
						local gain, loss = rankedPoints(A, B)
						inCap = gain > 0 and capQ * loss <= capP * gain
					end
					if not inCap then
						-- THE FENCE REFUSED: the pair is weighed as it stands;
						-- the dominant word's own difference stands aside so
						-- the dominated stat's gain can decide.
						blank(word)
						setAside = setAside or {}
						setAside[#setAside + 1] = { word = word, by = diffs[1], gained = cw < ew }
					else
						for _, w in ipairs(diffs) do
							local cd, ed = tonumber(c2[w]) or 0, tonumber(e2[w]) or 0
							local entry = type(fenceFn) == "function"
								and fenceFn(w, cd, ed, word, cw, ew) or nil
							if entry ~= nil then
								blocked = blocked or {}
								blocked[#blocked + 1] = entry
							else
								blank(w)
								setAside = setAside or {}
								setAside[#setAside + 1] = { word = w, by = word, gained = cw > ew }
							end
						end
					end
				end
			end
		end
	end
	return c2, e2, setAside, blocked
end

--- `cand`, `eq` with each NAMED dominated difference set aside (the
--- Warrior pair above), and the list it set aside. A row carrying a
--- `ratioCap` is measured against the profile in force (the tier weights
--- the fence needs) at the spec's own level.
function Verdict.setAsideDominated(cand, eq, spec)
	local m = Verdict.dominanceFor(spec)
	if type(m) ~= "table" then return cand, eq, nil end
	local profile, level = nil, nil
	if tonumber(m.ratioCap) ~= nil then
		local ok, p = pcall(Verdict.profileFor, spec)
		if ok and type(p) == "table" then profile = p end
		if type(Verdict.playerLevel) == "function" then
			level = Verdict.playerLevel(spec)
		end
	end
	return setAsideWithMap(cand, eq, m, nil, profile, level)
end

-- STAT DOMINANCE, GENERALISED (the top-stat rollout; Mightie, Nov 30,
-- 2026: "All classes should prioritize their top stats" — the Warrior
-- rule above, extended to every spec, with the scope settled the same
-- day):
--
--   * The dominant stat is read off the profile IN FORCE — the very list
--     the verdict walks — so the rule follows the lists when they are
--     revised instead of drifting from a second table. (The named
--     Warrior pair is NOT derived: Strength sits mid-list on both
--     Warrior lists, so it stays the named entry it already was.)
--   * It dominates EVERY stat ranked below it, not just the next one:
--     a gain on the top stat with losses only below it is an Upgrade
--     regardless of the loss size, and a loss on it cannot be forgiven
--     by gains below it (the per-spec form of the #69/#71 notes).
--   * A CAPPED stat never dominates. Hit, Expertise and Defense lose
--     their value at the cap (the priority sheet's own use note), so
--     the dominant tier is the profile's highest UNCAPPED one, and a
--     capped stat's post-cap continuation tier does not make the stat
--     "lower" either: a stat is dominated only when its FIRST listing
--     in the profile is below the dominant tier.
--   * A leveling-only tier is out of the list at 60, for the dominant
--     pick and the dominated set alike — the tier walk's own rule.
--   * A tier with a comparator `special` (dps_then_speed) is not a
--     ranked stat tier at all: its words are handled by the special
--     path (weapon speed is reported, never ranked), so it can neither
--     dominate nor be set aside.
--
-- The map has the named map's shape ({ [word] = { dominated, ... } }),
-- one entry per stat in the dominant tier (a bundled tier dominates
-- with all of its stats). nil when the profile has no uncapped tier or
-- nothing ranks below it.

-- THE POOL FENCE (Mightie, Nov 30, 2026, amending the rollout above —
-- his Prot Warrior case: "+10 Stamina vs -20 Strength shouldn't be an
-- upgrade; that is way too much Strength loss"). A dominated loss is
-- forgiven only while it is small against the character's own pool: a
-- loss of more than a tenth of everything the character currently has
-- of that stat is NOT set aside, and the pair is walked on its merits.
-- The comparison is exact (loss * DEN > pool * NUM, no floats). Pools
-- are the snapshot's primary stats (totals.stats, read by the advisor
-- on every hover); a dominated stat with no pool read keeps the plain
-- rule — there is nothing to measure it against. The fence binds only
-- the forgiveness direction (the candidate gains the dominant stat):
-- a dominant loss was never forgivable and is not softened here. The
-- NAMED Warrior map above is Mightie's separate Nov 29 ruling and is
-- not fenced. The lopsided ratio rule below is its own mechanism and
-- still applies its own test to whatever the walk leaves it.
Verdict.POOL_FENCE_NUM = 1
Verdict.POOL_FENCE_DEN = 10

-- THE POOL FENCE'S FLOOR (Jeremy, Dec 13, 2026, on Gemini Neon's
-- design — "tiny losses should be ignored by the 10% safety check").
-- The fence above is purely proportional, and a pure percentage
-- breaks down whenever a stat lives on one or two items: losing the
-- only +5 Defense piece you own reads as a 100% wipeout of the pool,
-- though 5 Defense is 0.2% crit reduction and nowhere near worth
-- turning down +10 Stamina. So the fence now triggers only when the
-- loss clears BOTH tests: more than the fence fraction of the pool
-- AND more than the word's minimum loss below. A loss at or below
-- the minimum is treated as UNMEASURED — forgiven at the fence, and
-- the word rides out of the set-aside in a floored set so the two
-- mechanisms that re-weigh a forgiven loss against its pool (the
-- gain fence's sum and the reverse tier) measure it exactly as they
-- measure a loss with no pool read: not counted, and it does not
-- demote. The mirror fence, the leveling veto and the walk keep the
-- pool as it arrived; the floor reaches no further than the
-- measurements of the losses it forgave.
--
-- The minimums are per family, in the word's own pool unit, stated
-- at level 60 and scaled down for the road: minLoss(word, level) =
-- max(1, round(anchor * scaler / 10)) with scaler = max(3,
-- floor(level / 6)), capped at 10 — the full anchor at 60, three
-- tenths of it at 18 and below, because +5 is huge at level 15 and
-- trivial at 55. The anchors (midpoints of the ruled ranges):
-- Defense 9 (ignores incidental +5 greens, protects real tank
-- pieces at +10 to +20); the primaries 7; the spell family 11
-- (roughly one small green's worth against real +15 to +40 pieces);
-- Armor 100 (the total pool is so large the proportional arm
-- governs there anyway); Expertise 1 and WeaponDps 1, those words'
-- own ~1-unit grain (Expertise pools are percents, not ratings —
-- PERCENT_TO_RATING has no factor for it). The rating family has
-- no entry of its own: its anchor IS the parser's own multiplier
-- (Verdict.PERCENT_TO_RATING — Hit 10, Crit 14, Haste 10, Dodge 12,
-- Parry 15, BlockChance 5), so ~1% of the stat is the minimum and
-- the table cannot drift from the conversions the parser already
-- applies. WeaponSkill takes Defense's anchor (a raw skill-point
-- word like Defense). Any word no family names — AttackPower,
-- RangedAttackPower, Block (value), MP5, HP5, the resistances, and
-- any word a future list ranks — takes the primary anchor (7): no
-- word that can reach the fence falls through with no floor.
Verdict.POOL_FENCE_MIN_LOSS = {
	Defense = 9,
	Strength = 7, Agility = 7, Intellect = 7, Stamina = 7, Spirit = 7,
	SpellPower = 11, SpellDamage = 11, Healing = 11,
	HolyPower = 11, FirePower = 11, FrostPower = 11, ShadowPower = 11,
	ArcanePower = 11, NaturePower = 11, SpellPenetration = 11,
	Armor = 100,
	BonusArmor = 100,
	Expertise = 1,
	WeaponDps = 1,
	WeaponSkill = 9,
}
Verdict.POOL_FENCE_MIN_LOSS_DEFAULT = 7

--- The pool fence's minimum loss for `word` at `level`, in the
--- word's own pool unit: the level-60 anchor scaled by the level
--- scaler above. An unreadable level takes the smallest scaler —
--- the floor shrinks toward the pre-floor behaviour rather than
--- forgiving on a guess, the fences' fail-closed habit.
function Verdict.poolFenceMinLoss(word, level)
	local anchor = Verdict.POOL_FENCE_MIN_LOSS[word]
	if type(anchor) ~= "number" then
		anchor = tonumber(Verdict.PERCENT_TO_RATING[word])
			or Verdict.POOL_FENCE_MIN_LOSS_DEFAULT
	end
	local scaler = 3
	local lvl = tonumber(level)
	if type(lvl) == "number" and lvl >= 1 then
		scaler = math.floor(lvl / 6)
		if scaler < 3 then scaler = 3 end
		if scaler > 10 then scaler = 10 end
	end
	local v = math.floor(anchor * scaler / 10 + 0.5)
	if v < 1 then v = 1 end
	return v
end

-- THE GAIN FENCE (Mightie, Dec 3, 2026, on Bruce's recommendation —
-- his own pair: a +34 Healing Power sword against his equipped +30
-- hammer read Upgrade on a +4 gain while giving up Intellect, Spirit,
-- spell damage and weapon DPS). The pool fence above weighs a single
-- forgiven LOSS; it never weighs the GAIN that does the forgiving,
-- and it never adds the forgiven losses together. The gain fence
-- closes both gaps: when the top-stat gain that set a loss aside is
-- itself small — a tenth or less of the character's pool for that
-- stat — the forgiven losses are added up, each against its own
-- pool, and if the total comes to more than a tenth the pair is a
-- Trade-off, not an Upgrade. Same discipline as the pool fence: exact
-- compares, profile-derived dominance only (the named Warrior map is
-- not gain-fenced either), and the fence binds only where a loss was
-- actually forgiven. A dominant gain with no pool read is not
-- measured, and an unmeasured gain is never small — with nothing to
-- measure against, the plain rule stands, as with the pool fence.
-- In the Leveling context only, and only for a profile that prices
-- neither, spell damage and weapon DPS also count as losses in the
-- sum — a leveling healer kills things with them — though they still
-- never WIN a verdict, and Dungeon and Raid keep the pure role
-- pricing the pair was judged by today.
-- The converted verdict's line names the veto: the largest counted
-- loss, with its share of its pool (Jeremy, Dec 3, later the same
-- evening: "make the verdict line name what vetoed it (like
-- 'Trade-off, loses 34% weapon DPS') so you can audit it at a
-- glance"). The pool fence's line names its blocked loss with its
-- share the same way. Reason text only — no verdict changes.
Verdict.GAIN_FENCE_NUM = 1
Verdict.GAIN_FENCE_DEN = 10

-- THE MIRROR FENCE (Mightie, Dec 3, 2026, the same evening as the gain
-- fence: "when the top-stat loss is a tenth of its pool or less and a
-- priced stat below it gains more, in pool terms, than the top stat
-- lost, the pair reads Trade-off, not Downgrade" — his Pair B: the
-- Windchaser Cuffs, +9 Intellect, against his equipped Elder's
-- Bracers of the Channeler read Downgrade, decided by Healing Power,
-- over a −2 Healing loss). The pool fence weighs a single forgiven
-- loss and the gain fence weighs a small gain; neither gives the top
-- stat a sense of proportion in the LOSS direction, where a loss of
-- any size settled the pair outright. The mirror fence closes that
-- side: where a candidate would read Downgrade by profile dominance
-- because it loses the deciding stat, the pair reads Trade-off
-- instead when the deciding loss is a tenth or less of its pool AND
-- a priced stat below it gains, in pool terms, strictly more than
-- the deciding stat lost. Same discipline as the other fences: exact
-- compares, profile-derived dominance only (the named Warrior map is
-- not mirror-fenced), no context gate, and the fence binds only
-- where a dominated gain was actually set aside. A deciding loss
-- with no pool read cannot be called small, and a gaining stat with
-- no pool cannot qualify — there is nothing to measure either
-- against. There is no damage term: weapon DPS is not a priced stat
-- and never qualifies as the bigger gain (DPS belongs to weapon
-- swaps, judged on the weapon path). The verdict line names the
-- veto with its pool percentages, so the decisive numbers are on
-- the line itself.
Verdict.MIRROR_FENCE_NUM = 1
Verdict.MIRROR_FENCE_DEN = 10

-- THE MIRROR FENCE'S UPGRADE TIER (Mightie, Dec 3, 2026, later the
-- same evening: Pair B "is an upgrade, not a trade-off"). Where the
-- mirror fence has caught a pair, the conversion goes one step
-- further — Trade-off becomes Upgrade — when the qualifying gain
-- clears two tests: (i) its share of its pool is at least THREE
-- times the deciding loss's share of its pool (the 3-to-1 is held
-- only against the top stat: "hold the 3-to-1 only against the
-- healing loss"); and (ii) that same share strictly beats the
-- COMBINED share of the candidate's other priced losses, each
-- against its own pool ("Against Stamina and Spirit, the gain just
-- needs to beat their combined share... At 3-to-1 on Stamina too,
-- the cuffs would fail, and that's the wrong answer"). No multiple
-- is applied to the other losses, and no other gain is netted into
-- the second test. A loss with no pool read is not counted in the
-- combined share — nothing to measure it against, the fences' usual
-- doctrine. Either test failed, the pair stays the mirror fence's
-- Trade-off. The converted line names all three numbers: the loss's
-- share, the gain's share, and the other losses' combined share.
Verdict.MIRROR_UPGRADE_NUM = 3
Verdict.MIRROR_UPGRADE_DEN = 1

-- THE LEVELING MULTIPLE (Mightie, Dec 4, 2026, from live play on
-- the shipped build). The 3-to-1 was calibrated on a level-39 proof
-- pair whose gain happened to clear it; two more of his own pairs
-- showed it too steep for the road: Silkstream Cuffs (+5 Intellect,
-- a 4.07% share of his 123 pool, against −2 Healing, 3.23% of 62 —
-- a 1.26-to-1 ratio) and the Windchaser Cuffs (+9 Intellect, 7.32%,
-- against the same −2 Healing — 2.27-to-1) both stopped at
-- Trade-off, though each gain's share beat the deciding loss's
-- share and cleared the combined-other-losses test too. His
-- ruling: in the Leveling context, below 60, test (i) stands at
-- 1-to-1, STRICTLY greater — gain * pool > loss * gainPool, the
-- same strict compare the mirror fence's own qualifying test (b)
-- already makes, so in Leveling the tier's real gate is test (ii),
-- the combined other losses. Raid keeps the 3-to-1, >= as ruled
-- Dec 3, and level 60 keeps it everywhere. Test (ii) is
-- unchanged in every context. The converted line names the
-- multiple it used: at 1-to-1 it says the gain's share is "a bigger
-- share than the top stat loses", never "three times".
--
-- THE DUNGEON HEALER ARM (Mightie, Dec 5, 2026): the same 1-to-1
-- now also stands in the Dungeon context for a list that ranks
-- Healing — the healer arm at the tier site reads these same two
-- constants and makes the same strictly-greater compare. Dungeon
-- lists that do not rank Healing keep the 3-to-1, and Raid keeps
-- it for every list, healers included, until the totals-aware
-- model lands.
Verdict.MIRROR_UPGRADE_LEVELING_NUM = 1
Verdict.MIRROR_UPGRADE_LEVELING_DEN = 1

-- THE COMBINED-TEST MARGIN AND THE RANK GATE (Jeremy, Dec 13, 2026,
-- from live play on v0.4.12-beta: his Prot paladin's cape, shoulders
-- and a bag mantle all read "Upgrade — decided by Agility", Agility
-- being tenth of thirteen on that list, on gains that merely edged
-- past their combined losses). Two fences on the tier, both applied
-- at the tier site:
--
-- (1) THE MARGIN: test (ii) no longer passes on a bare beat. The
-- gain's share must beat the combined share of the other priced
-- losses by five quarters (this fraction), in the tier's own
-- exact-fraction discipline. Calibrated on his own pairs: the
-- Failed Flying Experiment's edge (gain 13.3% against combined
-- 12.1% — 1.10-to-1) fails it; the Windchaser Cuffs' 1.37-to-1 and
-- the Dec 3 proof pair's 1.26-to-1 stand. The margin applies to
-- test (ii) only; test (i) keeps its context bars (the 3-to-1, the
-- Leveling 1-to-1, the dungeon healer arm).
--
-- (2) THE RANK GATE: the gain that carries a conversion must rank
-- in the TOP HALF of the profile's own tier list — its first
-- (highest) tier at or above the list's middle, half the list
-- rounded up. A gain ranked below the half still catches with the
-- fence and names the Trade-off beside the small top-stat loss;
-- it can never name an Upgrade. The gate is on the tier, not the
-- fence: a bottom-half gain beside a small top-stat loss is still
-- a trade-off by shape — it just cannot settle the pair upward on
-- its own.
Verdict.MIRROR_UPGRADE_COMBINED_NUM = 5
Verdict.MIRROR_UPGRADE_COMBINED_DEN = 4

-- THE LEVELING VETO (Mightie, Dec 3, 2026, late evening — Bruce's
-- proposal from the Pair A ruling, built on his word: "lets finish
-- what we can"). The gain fence counts spell damage and weapon DPS
-- as losses in its sum, but only when the top-stat gain is small;
-- a big gain rode free, and no fence ever looked at an unpriced
-- loss once the gain was large. Hark named the shape first: a
-- profile that prices damage at zero is right for a dungeon role
-- and wrong for a leveling character who kills things with it.
-- The veto points the pool fence's own test at the two damage
-- words such a profile cannot see: in the Leveling context only,
-- below 60, where the candidate gained the profile's dominant
-- stat, a spell-damage or weapon-DPS loss of more than a tenth of
-- its pool converts the Upgrade to a Trade-off. It vetoes a
-- forgiveness and nothing else — it never wins a verdict, never
-- decides one, and never fires where the profile prices damage
-- itself (its own tiers weigh the loss there), in Dungeon or
-- Raid, or at 60. Same discipline as the other fences: exact
-- compares, profile-derived dominance only (the named Warrior map
-- is never consulted), and a loss with no pool read cannot trip
-- it — the spell-damage arm stays silent until the snapshot
-- carries a +damage read, exactly as the gain fence's spell-
-- damage term does today. The converted line names the veto: the
-- tripping loss with the larger share of its pool, with that
-- share.
--
-- THE VETO ON THE TIER'S UPGRADE (Jeremy, Dec 4, 2026, on the
-- 1-to-1 grid audit). The arming condition above was written for
-- the dominance path — the candidate gained the dominant stat —
-- and the mirror fence's upgrade tier, which converts a pair that
-- LOST the dominant stat, never met it: the audit counted 145
-- Leveling corpus pairs the tier had upgraded over an unpriced
-- damage loss over the line (51 of them new at the 1-to-1), none
-- vetoed, though the finish funnel's own comment claimed the
-- veto catches an Upgrade "whatever exit produced it". The claim
-- is now true: the same arms, thresholds and naming arm on the
-- tier's Upgrade as well, and the tier's converted line names the
-- veto the same way. The dominance path is unchanged, and a pair
-- the tier did not convert keeps the mirror fence's own line —
-- the veto names only its conversions.
Verdict.LEVELING_VETO_NUM = 1
Verdict.LEVELING_VETO_DEN = 10

-- THE FENCE EXTENSION (Jeremy, Dec 5, 2026 — his Jailer's Discarded
-- Chain against his equipped Lilac Sash, on the shipped build: +12
-- Attack Power, +7 Stamina and +93 Armor against −9 Intellect, 6.6%
-- of his 136 pool, and the pair read Downgrade, decided by Intellect.
-- The mirror fence never computed: its charter is a loss of the
-- DOMINANT word, and a waist swap loses none — though every other
-- catch condition would have passed). The mirror fence's sense of
-- proportion, pointed at the plain walk: where a Downgrade the
-- mirror fence did not convert turns on a deciding loss that is
-- measured and no more than a tenth of its pool, where EVERY priced
-- loss on the pair is measured and within a tenth of its own pool,
-- and where the candidate carries at least one priced gain, the pair
-- reads Trade-off, never higher. The all-losses condition is the H3
-- guard, from the same day's measurement: in the band just past the
-- tenth the dangerous shape is a second priced loss over the line
-- riding invisibly beside a small deciding one (1,416 corpus rows),
-- so a deciding-loss-only rule would forgive it unseen — here every
-- loss must be within the tenth, and an unmeasured priced loss
-- blocks outright, fail-closed: the fence family never forgives
-- what it cannot measure. Same discipline as the other fences:
-- exact compares, the pair as it arrived (folded, before any
-- set-aside), no context gate, and the mirror fence keeps priority —
-- this extension is evaluated only where the fence did not catch.
-- Measured before the build: the standard corpus cannot build the
-- shape (every in-shape pair there — 7,963 — is already the mirror
-- fence's, and the smallest deciding share left standing is 0.1035),
-- so the extension converts nothing on-grid; its territory is pairs
-- like his, whose deciding word is not the dominant one. The
-- converted line follows the mirror fence's grammar — it names the
-- deciding loss with its pool share — and the detail lists every
-- priced loss with its share, so the all-losses condition is
-- auditable from the tooltip.
Verdict.FENCE_EXTENSION_NUM = 1
Verdict.FENCE_EXTENSION_DEN = 10

function Verdict.profileDominance(profile, level)
	if not Verdict.isOrderProfile(profile) then return nil end
	local tiers = profile.tiers
	local function outAt60(tier)
		return type(tier) == "table" and tier.levelingOnly == true
			and type(level) == "number" and level >= 60
	end
	local function capped(tier)
		return tier.capPercent ~= nil or tier.capValue ~= nil
			or tier.afterPercent ~= nil or tier.afterValue ~= nil
	end
	for i = 1, #tiers do
		local tier = tiers[i]
		if type(tier) == "table" and not capped(tier) and not outAt60(tier)
			and tier.special == nil
			and type(tier.stats) == "table" and #tier.stats > 0 then
			-- Every stat listed at or above the dominant tier: none of
			-- these can be dominated, whatever a later tier repeats.
			local above = {}
			for j = 1, i do
				for _, w in ipairs(type(tiers[j]) == "table" and tiers[j].stats or {}) do
					above[w] = true
				end
			end
			local dominated, seen = {}, {}
			for j = i + 1, #tiers do
				local lt = tiers[j]
				if type(lt) == "table" and not outAt60(lt) and lt.special == nil then
					for _, w in ipairs(type(lt.stats) == "table" and lt.stats or {}) do
						if not above[w] and not seen[w] then
							seen[w] = true
							dominated[#dominated + 1] = w
						end
					end
				end
			end
			if #dominated == 0 then return nil end
			local m = {}
			for _, w in ipairs(tier.stats) do m[w] = dominated end
			return m
		end
	end
	return nil
end

--- The pool a word is measured against (audit S1-03, Dec 12, 2026).
--- poolFromTotals never sets a SpellPower key — the snapshot carries
--- one damage read (totals.bonusDamage), folded in as the SpellDamage
--- pool — so a fence that reads pool.SpellPower raw measures a
--- SpellPower gain or loss against NOTHING and silently skips it,
--- while the pool fence below has always fallen back to the
--- SpellDamage pool for the same word. One helper, spent by every
--- fence, so the word measures the same way wherever it is weighed:
--- SpellPower falls back to the SpellDamage pool when its own pool
--- is absent or empty; every other word reads its own pool, and a
--- word with no pool read stays unmeasured (nil), as before.
local function poolShare(pool, word)
	if type(pool) ~= "table" then return nil end
	local p = tonumber(pool[word])
	if (type(p) ~= "number" or p <= 0) and word == "SpellPower" then
		p = tonumber(pool.SpellDamage)
	end
	-- M11a: poolFromTotals never sets pool.BonusArmor (the client reports one
	-- armour total), so a Bonus Armor loss measured its own absent pool and
	-- came out unmeasured in every fence. Armor and Bonus Armor are the same
	-- pool, so it measures against pool.Armor.
	if (type(p) ~= "number" or p <= 0) and word == "BonusArmor" then
		p = tonumber(pool.Armor)
	end
	return p
end

--- `cand`, `eq` with each profile-derived dominated difference set aside,
--- and the list it set aside. With `pool` (the snapshot's primary stats,
--- keyed by stat word), the pool fence keeps any forgiveness-direction
--- loss larger than the fence fraction of its pool in the walk; the
--- blocked entries ride out as the fourth return. The fifth return is
--- the floored set ({ [word] = true }): the losses the fence's floor
--- forgave as unmeasured (see Verdict.POOL_FENCE_MIN_LOSS), named so
--- the caller can keep them unmeasured for the gain fence and the
--- reverse tier, the two mechanisms that re-weigh a forgiven loss
--- against its pool.
function Verdict.setAsideProfileDominance(cand, eq, profile, level, pool)
	local m = Verdict.profileDominance(profile, level)
	if type(m) ~= "table" or type(pool) ~= "table" then
		return setAsideWithMap(cand, eq, m)
	end
	local num = tonumber(Verdict.POOL_FENCE_NUM) or 1
	local den = tonumber(Verdict.POOL_FENCE_DEN) or 10
	local floored = nil
	local function fenceFn(w, cd, ed, byWord, cw, ew)
		if cw <= ew then return nil end -- forgiveness direction only
		if cd >= ed then return nil end -- a loss for the candidate
		local p = tonumber(pool[w])
		-- M11a: the same one-pool rule the shared poolShare states.
		if (type(p) ~= "number" or p <= 0) and w == "BonusArmor" then
			p = tonumber(pool.Armor)
		end
		if (type(p) ~= "number" or p <= 0) and w == "SpellPower"
			and byWord ~= "WeaponDps" and byWord ~= "WeaponDamage" then
			-- When a profile ranks SpellPower and SpellDamage on the same tier
			-- (e.g. Prot Paladin, casters) and the pair loses SpellPower while
			-- not losing SpellDamage, measure the SpellPower loss against the
			-- live SpellDamage pool (totals.bonusDamage) so a small top-stat
			-- gain cannot silently forgive a large SpellPower downgrade.
			local sharedTier = false
			if type(profile) == "table" and type(profile.tiers) == "table" then
				for _, tier in ipairs(profile.tiers) do
					local ts = type(tier) == "table" and type(tier.stats) == "table" and tier.stats or nil
					if ts then
						local hasSP, hasSD = false, false
						for _, tw in ipairs(ts) do
							if tw == "SpellPower" then hasSP = true
							elseif tw == "SpellDamage" then hasSD = true end
						end
						if hasSP and hasSD then sharedTier = true break end
					end
				end
			end
			local sdCand = tonumber(cand.SpellDamage) or 0
			local sdEq = tonumber(eq.SpellDamage) or 0
			if sharedTier and sdCand >= sdEq then
				p = poolShare(pool, w)
			end
		end
		if type(p) ~= "number" or p <= 0 then return nil end
		local loss = ed - cd
		-- THE FLOOR (see Verdict.POOL_FENCE_MIN_LOSS) is tested FIRST, in the
		-- small-pool regime only. Nested inside the proportional test it was
		-- non-monotonic: with pool.Hit = 80 and minLoss(Hit) = 10, a 1..8 Hit
		-- loss also failed `loss * den > p * num`, so it skipped `floored`
		-- entirely and the reverse tier re-weighed it (demoting a 0.1% loss),
		-- while a 9..10 loss cleared the proportional test and WAS floored.
		-- A loss at or below the word's minimum is one kind of thing, so all
		-- of them floor: monotonic, and it rides out unmeasured.
		--
		-- The gate (`minLoss * den > p * num`) confines the change to pools
		-- where the two tests can disagree. With a normal or large pool
		-- (p >= den * minLoss) the proportional test can only pass when
		-- loss > minLoss, so the floored branch was unreachable anyway and
		-- every existing reverse-tier / gain-fence case stays identical.
		local minLoss = Verdict.poolFenceMinLoss(w, level)
		if loss <= minLoss and minLoss * den > p * num then
			floored = floored or {}
			floored[w] = true
			return nil
		end
		if loss * den > p * num then
			return { word = w, by = byWord, loss = loss, pool = p }
		end
		return nil
	end
	local c2, e2, setAside, blocked = setAsideWithMap(cand, eq, m, fenceFn)
	return c2, e2, setAside, blocked, floored
end

--- The stat pools a totals snapshot carries, or nil when there is none
--- to measure against (the fences then do not bind). The snapshot's
--- +healing read (totals.bonusHealing) folds in as the Healing pool —
--- the gain fence's measure for a healer's top stat — and its
--- +damage read (totals.bonusDamage) folds in as the SpellDamage
--- pool the same way, on a COPY: the snapshot itself is fingerprinted
--- elsewhere (the totals compare) and is never mutated here. A
--- snapshot carrying neither read is returned as it stands.
---
--- THE POOL FLOOR (Jeremy, Dec 5, 2026, adopted with three amendments
--- after the grid work in mightiepack-notes): a pool share is only as
--- honest as the snapshot behind it — swapping one weapon moved the
--- owner's Healing pool 62 -> 32 and flipped verdicts on arithmetic
--- alone, though nothing about the items changed. So every pool this
--- seam hands out is floored per word at the best pool this character
--- has been SEEN carrying for the spec in force: pool = max(live,
--- floor), learned only from unbuffed snapshots (the learner lives in
--- ChestAdvisor.lua and registers Verdict.poolFloorProvider below).
--- Floors are keyed by spec because the same character plays more than
--- one — a Retribution best must never floor a Holy judgement. A word
--- with no live pool gets NO floor materialised (the aggressive
--- variant was measured and rejected: 13,334 corpus flips); the
--- snapshot is never mutated (a raised word forces a copy); and the
--- second return names every word the floor raised, so the deciding
--- call sites can attribute the verdict by ablation. WeaponDps
--- denominators and the healer model never pass through here — they
--- read the worn item and the totals as measurements, not shares.
local function poolFromTotals(totals, spec)
	local live = nil
	if type(totals) == "table" and type(totals.stats) == "table" then
		local bh = tonumber(totals.bonusHealing)
		local bd = tonumber(totals.bonusDamage)
		local critPool = nil
		local defPool = nil
		local hitPool = nil
		local expPool = nil
		if type(spec) == "table" then
			local prof = Verdict.profileFor(spec)
			if type(prof) == "table" and type(prof.tiers) == "table" then
				local hasSpell, hasPhys, hasDef = false, false, false
				local hasHit, hasExpertise = false, false
				for _, tier in ipairs(prof.tiers) do
					local ts = type(tier) == "table" and type(tier.stats) == "table" and tier.stats or nil
					if ts then
						for _, w in ipairs(ts) do
							if w == "Healing" or w == "SpellDamage" or w == "SpellPower"
								or w == "FirePower" or w == "FrostPower" or w == "ShadowPower"
								or w == "ArcanePower" or w == "NaturePower" then
								hasSpell = true
							elseif w == "WeaponDps" or w == "WeaponDamage"
								or w == "RangedDps" or w == "AttackPower" then
								hasPhys = true
							elseif w == "Defense" then
								hasDef = true
							elseif w == "Hit" then
								hasHit = true
							elseif w == "Expertise" then
								hasExpertise = true
							end
						end
					end
				end
				-- Spell Crit pool (rating units, matching Verdict.statTable):
				-- readTotals captures GetSpellCritChance() in totals.crit (percent).
				-- Fold only for caster/healer profiles (not physical/tank specs, whose
				-- Crit is melee/ranged) and only when stats.Crit is not already set.
				if hasSpell and not hasPhys and not hasDef and totals.stats.Crit == nil then
					local cp = tonumber(totals.crit)
					if type(cp) == "number" and cp > 0 then
						local cr = Verdict.ratingFromPercent("Crit", cp)
						if type(cr) == "number" and cr > 0 then
							critPool = cr
						end
					end
				elseif (hasPhys or not hasSpell) and not hasDef and totals.stats.Crit == nil then
					-- PHYSICAL / HYBRID-MELEE CRIT POOL. A Retribution paladin,
					-- an Enhancement shaman or a warrior ranks Crit, but its
					-- Crit is melee, not spell, so the spell-crit read above is
					-- the wrong number and the old `not hasSpell` test left the
					-- whole family with NO Crit pool at all (every Crit loss
					-- fenced to nothing). Read the physical crit first, then the
					-- client's own melee/ranged crit, which readTotals now keeps.
					local pcp = (type(totals.physical) == "table" and tonumber(totals.physical.crit))
						or (spec.class == "HUNTER" and tonumber(totals.rangedCrit))
						or tonumber(totals.meleeCrit)
					if type(pcp) == "number" and pcp > 0 then
						local pcr = Verdict.ratingFromPercent("Crit", pcp)
						if type(pcr) == "number" and pcr > 0 then
							critPool = pcr
						end
					end
				end
				-- Bonus Defense pool (above base 5 * level) for defensive tank profiles:
				-- total skill includes 300 naked base at 60, which dilutes a -15
				-- Defense loss to 3.7% and bypasses the 10% fence. Measuring against
				-- bonus Defense above base protects crit-immunity gear from small
				-- Stamina swaps while keeping over-cap small losses inside the fence.
				if hasDef and totals.stats.Defense == nil then
					local defSkill = tonumber(totals.defense)
					if defSkill == nil then
						defSkill = Verdict.currentCapValue("Defense", spec, "raw")
					end
					local lvl = tonumber(totals.level) or Verdict.playerLevel(spec)
					if type(defSkill) == "number" and type(lvl) == "number" and lvl > 0 then
						local bonusDef = defSkill - (5 * lvl)
						if bonusDef > 0 then
							defPool = bonusDef
						end
					end
				end
				-- HIT POOL (rating units). Hit sits under an uncapped #1 tier
				-- on most caster and melee lists (Warlock, Elemental, Prot),
				-- so a small below-cap Hit loss was measured against nothing
				-- and the pool fence could never forgive it. Populate the
				-- player's own hit, converted with the SAME rating step the
				-- stat table uses. Unreadable (nil) stays nil: a pool this
				-- module cannot measure is not invented.
				if hasHit and totals.stats.Hit == nil then
					local hitKind = "melee"
					if spec.class == "HUNTER" then
						hitKind = "ranged"
					elseif hasSpell and not hasPhys and not hasDef then
						hitKind = "spell"
					end
					local hp = Verdict.currentCapPercent("Hit", spec, hitKind)
					if type(hp) == "number" and hp > 0 then
						local hr = Verdict.ratingFromPercent("Hit", hp)
						if type(hr) == "number" and hr > 0 then hitPool = hr end
					end
				end
				-- EXPERTISE POOL (percent). Expertise is a percent stat, so its
				-- pool is the player's current percent as-is.
				if hasExpertise and totals.stats.Expertise == nil then
					local ep = Verdict.currentCapPercent("Expertise", spec)
					if type(ep) == "number" and ep > 0 then expPool = ep end
				end
			end
		end
		if bh == nil and bd == nil and critPool == nil and defPool == nil
			and hitPool == nil and expPool == nil then
			live = totals.stats
		else
			local out = {}
			for k, x in pairs(totals.stats) do out[k] = x end
			if bh ~= nil then out.Healing = bh end
			if bd ~= nil then out.SpellDamage = bd end
			if critPool ~= nil then out.Crit = critPool end
			if defPool ~= nil then out.Defense = defPool end
			if hitPool ~= nil then out.Hit = hitPool end
			if expPool ~= nil then out.Expertise = expPool end
			live = out
		end
	end
	if live == nil then return nil end
	local provider = Verdict.poolFloorProvider
	if type(provider) == "function" and type(spec) == "table" then
		local level = tonumber(totals.level) or tonumber(spec.level)
		-- The key is weightsKeyFor's, not the raw spec.weightsKey: the
		-- reader must derive the key exactly as the learner derived it
		-- when it wrote (see weightsKeyFor — the v0.3.55 defect).
		local ok, entries = pcall(provider, spec.class, Verdict.weightsKeyFor(spec), level)
		if ok and type(entries) == "table" then
			return Verdict.applyPoolFloors(live, entries)
		end
	end
	return live
end

-- The floor application itself, published so the grid harness and the
-- specs drive the shipped code rather than a copy: entries maps a word
-- to { value = <best seen>, level = <level learned at> }; the return is
-- the floored pool (the live table itself when nothing was raised —
-- callers never mutate a pool) and, when at least one word rose, the
-- applied map { [word] = { live, floor, level } }.
function Verdict.applyPoolFloors(pool, entries)
	if type(pool) ~= "table" or type(entries) ~= "table" then return pool end
	local out, applied = nil, nil
	for word, live in pairs(pool) do
		local e = entries[word]
		local fv = (type(e) == "table") and tonumber(e.value) or nil
		if fv ~= nil and type(live) == "number" and fv > live then
			if out == nil then
				out = {}
				for k, x in pairs(pool) do out[k] = x end
			end
			out[word] = fv
			applied = applied or {}
			applied[word] = { live = live, floor = fv, level = tonumber(e.level) }
		end
	end
	if out == nil then return pool end
	return out, applied
end

-- The floor provider, registered by ChestAdvisor.lua at load:
-- function(class, weightsKey, level) -> entries as above, or nil when
-- the character has no floor table for the spec (a level with no table
-- of its own inherits the previous level's — the warm-up rule). Nil
-- here (no advisor loaded, as in the specs' bare engine) means every
-- pool is the live pool, exactly the pre-floor behaviour.
Verdict.poolFloorProvider = Verdict.poolFloorProvider or nil

-- Published for the two-opponent fold in ChestAdvisor.lua (Jeremy, Dec 5,
-- 2026): a weapon judgement the comparator answered on DPS alone carries
-- no order detail, so the fold's pool-share tie-break recomputes the share
-- from the stat tables — against THIS pool, the very derivation the
-- verdicts themselves used, never a second copy of it.
Verdict.poolFromTotals = poolFromTotals

-- The ablation test (the grid work's operational definition of "the
-- floor decided this verdict"): a raised word decided iff restoring
-- its live value — every other word still floored — changes the
-- verdict kind. `rerun(pool)` re-judges the same pair against an
-- ablated pool and returns its verdict kind. Returns a sorted list of
-- { word, floor, live, level } for the deciding words, or nil.
local function poolFloorAttribution(verdict, flooredPool, applied, rerun)
	if type(applied) ~= "table" or type(flooredPool) ~= "table" then return nil end
	local decided = nil
	for word, info in pairs(applied) do
		local abl = {}
		for k, x in pairs(flooredPool) do abl[k] = x end
		abl[word] = info.live
		if rerun(abl) ~= verdict then
			decided = decided or {}
			decided[#decided + 1] = {
				word = word, floor = info.floor, live = info.live, level = info.level,
			}
		end
	end
	if decided ~= nil then
		table.sort(decided, function(a, b) return a.word < b.word end)
	end
	return decided
end

-- THE WEAPON RELIEF's tank carve-out (Jeremy, Dec 5, 2026 — the
-- ruling that tightened "Go B, with guardrails" the same afternoon):
-- on a tank profile, a Stamina, Armor or Defense loss on the weapon
-- path is NEVER forgiven — inside the fence or past it, by the
-- relief's fence arm (A) or by its big-gain override (B). The tank
-- set is keyed by class and profile key, the pool floor's own
-- derivation (Verdict.weightsKeyFor): the Prot variants of both
-- plate classes and the two Bear profiles. (No shipped tank profile
-- prices WeaponDps at all — Prot and Bear lists have no Weapon DPS
-- tier — so with today's lists the carve-out can only ever bind on a
-- future list that gives a tank a Weapon DPS tier; it is pinned by
-- constructed fixtures, and stated here so the guardrail is a rule
-- of the engine, not a property of the current lists.)
local WEAPON_RELIEF_TANK_KEYS = {
	PALADIN = { prot = true, prot_defensive = true, prot_offensive = true },
	WARRIOR = { prot = true, prot_defensive = true, prot_offensive = true },
	DRUID = { feral_bear = true, feral_bear_offensive = true },
}
-- M11a: Bonus Armor joins Armor in the tank carve-out — it is the same
-- armour total, and a tank weapon swap that costs it must be held
-- exactly as a raw Armor loss is.
local WEAPON_RELIEF_CARVE = { Stamina = true, Armor = true, BonusArmor = true,
	Defense = true }

local function weaponReliefTankProfile(spec)
	if type(spec) ~= "table" then return false end
	local keys = WEAPON_RELIEF_TANK_KEYS[spec.class]
	if type(keys) ~= "table" then return false end
	local key = Verdict.weightsKeyFor(spec)
	if key == nil and type(spec.weightsKey) == "string" then
		key = spec.weightsKey
	end
	return key ~= nil and keys[key] == true
end

-- `strict` (optional, sixth): true keeps the Nov 12 rule exactly, with no
-- minor-loss or enchant-only relief. compareWeapon passes it, so weapons are
-- judged as before.
function Verdict.orderVerdict(candStats, eqStats, spec, allow, profile, strict, pool)
	if type(allow) ~= "function" then
		allow = function(verdict, reason) return verdict, reason end
	end
	profile = profile or (type(spec) == "table" and Verdict.profileFor(spec) or nil)
	if not Verdict.isOrderProfile(profile) then
		return "UNKNOWN", "verdict unavailable: the profile is not an order-only pack"
	end
	local cand = (type(candStats) == "table") and candStats or {}
	local eq   = (type(eqStats)   == "table") and eqStats   or {}
	-- M12 (Dec 15 2026): a levelingOnly tier is INACTIVE at level 60. PR #314
	-- taught the main walk and distinctPositions to skip it; the secondary
	-- scans did not, so an inactive tier could shift `half`, count phantom
	-- losses in mirror test (ii), and answer the deciding loss. Kept INSIDE
	-- this function on purpose: the file sits near Lua 5.1's 200-local limit,
	-- and a file-scope local here would be a silent load failure.
	local walkLevel = (type(Verdict.playerLevel) == "function")
		and Verdict.playerLevel(spec) or nil
	local function tierInactive(tier)
		return type(tier) == "table" and tier.levelingOnly == true
			and type(walkLevel) == "number" and walkLevel >= 60
	end
	-- The tiers this walk may consult at this level. At level < 60, or on a
	-- profile with no levelingOnly tiers, this is the profile's own list and
	-- every number below is exactly what it was before.
	local scanTiers = {}
	if type(profile) == "table" and type(profile.tiers) == "table" then
		for _, t in ipairs(profile.tiers) do
			if not tierInactive(t) then scanTiers[#scanTiers + 1] = t end
		end
	end
	-- The order the universal tiebreak reads its words from. `evaluate` hands
	-- the same table to the ordinal tail (spec_.order), so the two paths consult
	-- one relevance set.
	local order = (type(spec) == "table" and type(spec.order) == "table") and spec.order or {}
	if Verdict.healingAbsorbsSpellPower(profile) then
		cand = Verdict.foldSpellPowerIntoHealing(cand)
		eq = Verdict.foldSpellPowerIntoHealing(eq)
	end
	-- The gain fence measures the pair as it arrived — folded, before
	-- any set-aside. The set-asides below rewrite cand/eq (copies; the
	-- originals are never mutated), and the fence needs the very
	-- differences they are about to remove.
	local candPre, eqPre = cand, eq
	-- The set-aside list rides the detail as data only; the reason keeps the
	-- normal verdict wording (Mightie, Nov 29 2:27 PM: no justification of
	-- one stat over another in the tooltip).
	local forgiven
	cand, eq, forgiven = Verdict.setAsideDominated(cand, eq, spec)
	-- The top-stat rollout: the profile-derived set-aside, through the same
	-- loop, its list merged into the same disclosure.
	local profileForgiven, profileFenced, profileFloored
	cand, eq, profileForgiven, profileFenced, profileFloored =
		Verdict.setAsideProfileDominance(
		cand, eq, profile, Verdict.playerLevel(spec), pool)
	-- The pool the gain fence and the reverse tier measure against:
	-- the snapshot's pools with every floor-forgiven word removed, so
	-- a loss the pool fence's floor treated as unmeasured stays
	-- unmeasured for the two mechanisms that would otherwise re-weigh
	-- it by its share of that pool (a 5-of-5 Defense loss is a 100%
	-- share to both, the artefact the floor ruling rejects). The
	-- mirror fence, the leveling veto, the fence extension and the
	-- walk keep the pool as it arrived — the floor is the pool
	-- fence's ruling, and it reaches no further than the
	-- measurements of the losses it forgave.
	local fencePool = pool
	if type(profileFloored) == "table" and type(pool) == "table" then
		fencePool = {}
		for k, x in pairs(pool) do fencePool[k] = x end
		for w in pairs(profileFloored) do fencePool[w] = nil end
	end
	if profileForgiven then
		if forgiven then
			for _, entry in ipairs(profileForgiven) do
				forgiven[#forgiven + 1] = entry
			end
		else
			forgiven = profileForgiven
		end
	end
	-- A share of a pool as a whole percentage, for the fence lines:
	-- rounded to the nearest, with "<1" for a share that rounds to
	-- zero (the mirror fence's rounding, shared with tradeOffAnswer).
	local function poolPct(part, whole)
		local pct = part * 100 / whole
		local rounded = math.floor(pct + 0.5)
		if rounded == 0 and pct > 0 then return "<1" end
		return string.format("%d", rounded)
	end
	-- THE GAIN FENCE (see Verdict.GAIN_FENCE_NUM): computed here, where
	-- the set-asides are known, and applied in the finish funnel below —
	-- every Upgrade this walk returns passes through that funnel.
	local gainFence = nil
	do
		local gnum = tonumber(Verdict.GAIN_FENCE_NUM) or 1
		local gden = tonumber(Verdict.GAIN_FENCE_DEN) or 10
		-- (a) A forgiveness-direction profile set-aside: the candidate
		-- gained the dominant stat and a loss below it was set aside.
		local domGain, forgivenLoss, anyForgiven = {}, {}, false
		if type(profileForgiven) == "table" and type(pool) == "table" then
			local seenGain, seenLoss = {}, {}
			for _, e in ipairs(profileForgiven) do
				if e.gained then
					anyForgiven = true
					if not seenGain[e.by] then
						seenGain[e.by] = true
						domGain[#domGain + 1] = e.by
					end
					if not seenLoss[e.word] then
						seenLoss[e.word] = true
						forgivenLoss[#forgivenLoss + 1] = e.word
					end
				end
			end
		end
		if anyForgiven then
			-- (b) Every MEASURED dominant gain is small: gain * DEN <=
			-- pool * NUM, the pool fence's exact compare. An unmeasured
			-- gain (no pool read) neither binds nor excuses. The gain
			-- the reason names is the one closest to not being small.
			local measured, small = 0, true
			local nameWord, nameGain, namePool = nil, nil, nil
			for _, w in ipairs(domGain) do
				local p = poolShare(fencePool, w)
				local g = (tonumber(candPre[w]) or 0) - (tonumber(eqPre[w]) or 0)
				if type(p) == "number" and p > 0 and g > 0 then
					measured = measured + 1
					if g * gden > p * gnum then small = false end
					if nameWord == nil or g * namePool > nameGain * p then
						nameWord, nameGain, namePool = w, g, p
					end
				end
			end
			if measured > 0 and small then
				-- (c) The counted losses, each against its own pool,
				-- summed: the forgiven losses first, then — Leveling
				-- only, for a profile that prices neither — spell
				-- damage and weapon DPS. A loss with no pool read
				-- cannot be weighed and is not counted. Pools are
				-- read through poolShare (S1-03): a SpellPower loss
				-- is weighed against the SpellDamage pool, the same
				-- fallback the pool fence has always applied, so
				-- the verdict no longer turns on which of the two
				-- words the item happens to print.
				local terms = {}
				for _, w in ipairs(forgivenLoss) do
					local loss = (tonumber(eqPre[w]) or 0) - (tonumber(candPre[w]) or 0)
					local p = poolShare(fencePool, w)
					if type(p) ~= "number" or p <= 0 then
						-- A FLOORED WORD MUST NOT TAKE ANOTHER WORD'S POOL WITH IT.
						-- fencePool is `pool` minus the floored words (see its build
						-- above), and poolShare resolves a SpellPower loss against the
						-- SpellDamage pool. So flooring a 1-2 point SpellDamage loss
						-- removed the very entry an 18-point SpellPower loss is
						-- measured by: above its own minimum of 11, it still found no
						-- pool, contributed no term, and the pair read UPGRADE — an
						-- above-floor loss riding unmeasured as a side effect of a
						-- floored sibling (Bruce's 12-pair finding on #314).
						--
						-- The restore is for the pool ANOTHER word needs, and only for
						-- a loss that must be measured at all: one ABOVE its own
						-- minimum. A loss at or below the minimum stays unmeasured
						-- whether or not it was formally floored (a SpellPower loss
						-- with no pool never reaches the floor at all), so it still
						-- contributes no term here and the reverse tier still receives
						-- the reduced pool.
						if loss > Verdict.poolFenceMinLoss(w, Verdict.playerLevel(spec)) then
							p = poolShare(pool, w)
						end
					end
					if loss > 0 and type(p) == "number" and p > 0 then
						terms[#terms + 1] = { word = w, loss = loss, pool = p }
					end
				end
				local lvl = Verdict.playerLevel(spec)
				if type(spec) == "table" and spec.context == "leveling"
					and not (type(lvl) == "number" and lvl >= 60)
					and not ranksWord(profile, "SpellDamage")
					and not ranksWord(profile, "SpellPower") then
					local sdDelta = ((tonumber(candStats.SpellDamage) or 0)
						+ (tonumber(candStats.SpellPower) or 0))
						- ((tonumber(eqStats.SpellDamage) or 0)
						+ (tonumber(eqStats.SpellPower) or 0))
					if sdDelta < 0 then
						local p = tonumber(pool.SpellDamage)
						if type(p) == "number" and p > 0 then
							terms[#terms + 1] = { word = "SpellDamage", loss = -sdDelta, pool = p }
						end
					end
					local cdps, edps = tonumber(candStats.WeaponDps), tonumber(eqStats.WeaponDps)
					if cdps ~= nil and edps ~= nil and cdps < edps then
						local p = tonumber(pool.WeaponDps) or edps
						if type(p) == "number" and p > 0 then
							terms[#terms + 1] = { word = "WeaponDps", loss = edps - cdps, pool = p }
						end
					end
				end
				-- The sum, against the fence fraction. Whole-number
				-- terms accumulate as an exact fraction, reduced as
				-- they go — a sum of exactly a tenth must not turn on
				-- a float crumb. Fractional terms (a DPS pool) add as
				-- they are.
				local function gcd(a, b)
					while b ~= 0 do a, b = b, a % b end
					return a
				end
				local sn, sd2, rest = 0, 1, 0
				for _, t in ipairs(terms) do
					if t.loss == math.floor(t.loss) and t.pool == math.floor(t.pool) then
						local g1 = gcd(t.loss, t.pool)
						local l, p = t.loss / g1, t.pool / g1
						sn, sd2 = sn * p + l * sd2, sd2 * p
						local g2 = gcd(sn, sd2)
						if g2 > 1 then sn, sd2 = sn / g2, sd2 / g2 end
					else
						rest = rest + t.loss / t.pool
					end
				end
				local exceeds
				if rest == 0 then
					exceeds = sn * gden > gnum * sd2
				else
					exceeds = sn / sd2 + rest > gnum / gden
				end
				if exceeds then
					local lossWords, lossNames = {}, {}
					for _, t in ipairs(terms) do
						lossWords[#lossWords + 1] = t.word
						lossNames[#lossNames + 1] = Verdict.orderStatLabel(t.word)
					end
					-- The veto, named: the counted loss with the
					-- largest share of its own pool (ties named
					-- together), picked by cross-multiplication so
					-- the choice is exact, like the fence itself.
					local veto, vetoNames = nil, {}
					for _, t in ipairs(terms) do
						if veto == nil
							or t.loss * veto.pool > veto.loss * t.pool then
							veto = t
							vetoNames = { Verdict.orderStatLabel(t.word) }
						elseif t.loss * veto.pool == veto.loss * t.pool then
							vetoNames[#vetoNames + 1] = Verdict.orderStatLabel(t.word)
						end
					end
					gainFence = {
						text = Verdict.tradeOffText(domGain, lossWords),
						clause = (" — the %s %s you'd gain is only a small part "
							.. "of the %s %s you have, and the %s you'd give up adds up "
							.. "to more than a tenth of what you have — the biggest "
							.. "loss is the %s, %s%% of what you have — so the "
							.. "top-stat rule does not forgive it")
							:format(string.format("%g", nameGain), playerWord(nameWord),
								string.format("%g", namePool), playerWord(nameWord),
								table.concat(lossNames, ", "),
								table.concat(vetoNames, " and "),
								poolPct(veto.loss, veto.pool)),
						data = { word = nameWord, gain = nameGain, pool = namePool,
							losses = terms },
					}
				end
			end
		end
	end
	-- THE LEVELING VETO (see Verdict.LEVELING_VETO_NUM): computed
	-- here, beside the gain fence it extends, and applied in the
	-- finish funnel below — an Upgrade it catches is a Trade-off,
	-- whatever exit produced it, provided the gain fence did not
	-- already convert the pair. The mirror fence's tier produces
	-- its Upgrade inside that funnel, after the funnel's veto
	-- step, so the arms are picked here for the tier as well:
	-- mirrorVetoPick carries the same pick, and the mirror block
	-- below builds the tier's own veto text from it (Jeremy,
	-- Dec 4, 2026 — the audit's 145).
	local levelingVeto = nil
	local mirrorVetoPick = nil
	do
		local vnum = tonumber(Verdict.LEVELING_VETO_NUM) or 1
		local vden = tonumber(Verdict.LEVELING_VETO_DEN) or 10
		local lvl = Verdict.playerLevel(spec)
		if type(spec) == "table" and spec.context == "leveling"
			and not (type(lvl) == "number" and lvl >= 60)
			and type(pool) == "table"
			and not ranksWord(profile, "SpellDamage")
			and not ranksWord(profile, "SpellPower") then
			-- The candidate gained the dominant stat: a word the
			-- profile's own dominance map keys, measured on the pair
			-- as it arrived (folded, before any set-aside — the gain
			-- fence's candPre/eqPre). Profile-derived only; the named
			-- Warrior map is never consulted here.
			local domMap = Verdict.profileDominance(profile, lvl)
			local domGain = {}
			if type(domMap) == "table" then
				for w in pairs(domMap) do
					if (tonumber(candPre[w]) or 0) > (tonumber(eqPre[w]) or 0) then
						domGain[#domGain + 1] = w
					end
				end
			end
			-- The two arms. Each is the pool fence's exact compare
			-- against its own pool; a loss with no pool read cannot
			-- trip its arm. They are computed whether or not the
			-- candidate gained a dominant word: the dominance path
			-- below is the only one that ever armed on them, but
			-- the mirror tier's Upgrade needs the same pick, and
			-- the pick must be one computation, not two.
			local arms = {}
			local sdDelta = ((tonumber(candStats.SpellDamage) or 0)
				+ (tonumber(candStats.SpellPower) or 0))
				- ((tonumber(eqStats.SpellDamage) or 0)
				+ (tonumber(eqStats.SpellPower) or 0))
			if sdDelta < 0 then
				local p = tonumber(pool.SpellDamage)
				if type(p) == "number" and p > 0
					and (-sdDelta) * vden > p * vnum then
					arms[#arms + 1] = { word = "SpellDamage", loss = -sdDelta, pool = p }
				end
			end
			local cdps, edps = tonumber(candStats.WeaponDps), tonumber(eqStats.WeaponDps)
			if cdps ~= nil and edps ~= nil and cdps < edps then
				local p = tonumber(pool.WeaponDps) or edps
				if type(p) == "number" and p > 0
					and (edps - cdps) * vden > p * vnum then
					arms[#arms + 1] = { word = "WeaponDps", loss = edps - cdps, pool = p }
				end
			end
			if #arms > 0 then
				-- The veto, named: the tripping loss with the
				-- largest share of its own pool (ties named
				-- together), picked by cross-multiplication so
				-- the choice is exact, like the fence itself.
				local veto, vetoNames = nil, {}
				for _, t in ipairs(arms) do
					if veto == nil
						or t.loss * veto.pool > veto.loss * t.pool then
						veto = t
						vetoNames = { Verdict.orderStatLabel(t.word) }
					elseif t.loss * veto.pool == veto.loss * t.pool then
						vetoNames[#vetoNames + 1] = Verdict.orderStatLabel(t.word)
					end
				end
				local lossWords = {}
				for _, t in ipairs(arms) do
					lossWords[#lossWords + 1] = t.word
				end
				-- The same pick, carried to the mirror fence: if
				-- its tier converts this pair, the funnel applies
				-- the veto there, with the tier's gain standing
				-- where the dominance text names the dominant gain.
				mirrorVetoPick = { veto = veto, vetoNames = vetoNames,
					lossWords = lossWords, arms = arms }
				if #domGain > 0 then
					table.sort(domGain)
					-- The gain the veto refused to forgive, named for
					-- the window row's headline: the largest dominant
					-- gain on the pair as it arrived (candPre/eqPre,
					-- the veto's own measuring tables). Data only —
					-- the clause above keeps its own words.
					local gainWord, gainAmt = nil, nil
					for _, w in ipairs(domGain) do
						local g = (tonumber(candPre[w]) or 0)
							- (tonumber(eqPre[w]) or 0)
						if g > 0 and (gainAmt == nil or g > gainAmt) then
							gainWord, gainAmt = w, g
						end
					end
					levelingVeto = {
						text = Verdict.tradeOffText(domGain, lossWords),
						clause = (" — the %s you'd give up is %s%% "
							.. "of the %s %s you have, more than a tenth, "
							.. "and this spec does not price it — while "
							.. "leveling, that loss is not forgiven")
							:format(table.concat(vetoNames, " and "),
								poolPct(veto.loss, veto.pool),
								string.format("%g", veto.pool),
								Verdict.orderStatLabel(veto.word)),
						data = { word = veto.word, loss = veto.loss,
							pool = veto.pool, losses = arms,
							gainWord = gainWord, gain = gainAmt },
					}
				end
			end
		end
	end
	-- THE MIRROR FENCE (see Verdict.MIRROR_FENCE_NUM): computed here,
	-- from the same set-asides, and applied in the finish funnel below —
	-- every Downgrade this walk returns passes through that funnel.
	local mirrorFence = nil
	do
		local mnum = tonumber(Verdict.MIRROR_FENCE_NUM) or 1
		local mden = tonumber(Verdict.MIRROR_FENCE_DEN) or 10
		-- The profile set-asides where the candidate LOST the dominant
		-- stat (gained == false): each names a dominated gain that was
		-- set aside under that loss, grouped by the dominant word.
		local lostBy, gainWords, seenGain = {}, {}, {}
		if type(profileForgiven) == "table" and type(pool) == "table" then
			for _, e in ipairs(profileForgiven) do
				if not e.gained then
					if lostBy[e.by] == nil then lostBy[e.by] = {} end
					local bucket = lostBy[e.by]
					bucket[#bucket + 1] = e.word
					if not seenGain[e.word] then
						seenGain[e.word] = true
						gainWords[#gainWords + 1] = e.word
					end
				end
			end
		end
		local domWords = {}
		for w in pairs(lostBy) do domWords[#domWords + 1] = w end
		table.sort(domWords)
		if #domWords > 0 then
			-- (a) Every deciding loss is measured and small: loss * DEN
			-- <= pool * NUM, the pool fence's exact compare. An
			-- unmeasured or over-the-line loss keeps the plain rule.
			local allSmall, best = true, nil
			for _, dw in ipairs(domWords) do
				local p = poolShare(pool, dw)
				local loss = (tonumber(eqPre[dw]) or 0) - (tonumber(candPre[dw]) or 0)
				if type(p) ~= "number" or p <= 0 or loss <= 0
					or loss * mden > p * mnum then
					allSmall = false
					break
				end
				-- (b) A priced stat below it gains more, in pool terms,
				-- than the deciding stat lost: gain * lossPool > loss *
				-- gainPool, strictly. The pair the reason names is the
				-- loss closest to not being small, with its largest
				-- qualifying gain. Since the narrow catch below
				-- (Dec 5), this compare no longer gates the catch —
				-- it selects the named pair when a gain qualifies,
				-- and the upgrade tier still runs on it.
				for _, w in ipairs(lostBy[dw]) do
					local gp = poolShare(pool, w)
					local g = (tonumber(candPre[w]) or 0) - (tonumber(eqPre[w]) or 0)
					if g > 0 and type(gp) == "number" and gp > 0
						and g * p > loss * gp then
						if best == nil
							or loss * best.pool > best.loss * p
							or (loss * best.pool == best.loss * p
								and g * best.gainPool > best.gain * gp) then
							best = { word = dw, loss = loss, pool = p,
								gainWord = w, gain = g, gainPool = gp }
						end
					end
				end
			end
			-- THE NARROW CATCH (Jeremy, Dec 5, 2026): the share
			-- compare in (b) no longer gates the catch. It failed
			-- two live shapes it had no business failing: a gain
			-- whose share merely loses to the loss's share on a
			-- shrunken pool (his Silkstream Cuffs on Wolfsbane —
			-- the Healing pool halved, so the −2 loss's share
			-- doubled past the +5 Intellect's, and the pair read
			-- Downgrade beside a priced gain), and a gain in a
			-- word the pool carries no number for at all
			-- (SpellPower on a Prot list, ArcanePower on
			-- Balance), where the compare could not even be
			-- attempted. His principle: a priced gain beside a
			-- priced loss is a trade-off by shape. The fence now
			-- catches on (a) plus any set-aside gain, measured
			-- or not. The pair the reason names is picked by the
			-- old discipline — the loss closest to not being
			-- small; at the same loss share, a measured gain
			-- over an unmeasured one (so the line can print
			-- both shares), then the larger gain share, then
			-- the larger gain. The upgrade tier below cannot
			-- convert what this catch names: its test (i) is
			-- the (b) compare against the named pair — or the
			-- harder 3-to-1 multiple of it — and every gain
			-- here has already failed that compare against the
			-- loss it was set aside under; an unmeasured gain
			-- gives the tier no share to run on at all. A
			-- narrow catch stops at Trade-off, always.
			if allSmall and best == nil then
				for _, dw in ipairs(domWords) do
					local p = poolShare(pool, dw)
					local loss = (tonumber(eqPre[dw]) or 0)
						- (tonumber(candPre[dw]) or 0)
					for _, w in ipairs(lostBy[dw]) do
						local gp = poolShare(pool, w)
						local g = (tonumber(candPre[w]) or 0)
							- (tonumber(eqPre[w]) or 0)
						if g > 0 then
							local wins = best == nil
								or loss * best.pool > best.loss * p
							if not wins and best ~= nil
								and loss * best.pool == best.loss * p then
								local bMeas = type(best.gainPool) == "number"
									and best.gainPool > 0
								local cMeas = type(gp) == "number" and gp > 0
								if cMeas and not bMeas then
									wins = true
								elseif cMeas and bMeas then
									wins = g * best.gainPool > best.gain * gp
								elseif not cMeas and not bMeas then
									wins = g > best.gain
								end
							end
							if wins then
								best = { word = dw, loss = loss, pool = p,
									gainWord = w, gain = g, gainPool = gp,
									narrowCatch = true }
							end
						end
					end
				end
			end
			if allSmall and best ~= nil then
				local function poolPct(part, whole)
					local pct = part * 100 / whole
					local rounded = math.floor(pct + 0.5)
					if rounded == 0 and pct > 0 then return "<1" end
					return string.format("%d", rounded)
				end
				-- The clause prints both shares when the named
				-- gain has a pool read — and claims neither is
				-- bigger, which stays true on a narrow catch,
				-- where the gain's share is the smaller one.
				-- A named gain with no pool read (the narrow
				-- catch's second shape) gets the same sentence
				-- with the gain's share honestly absent.
				local fenceClause
				if type(best.gainPool) == "number" then
					fenceClause = (" — the %s %s you'd give up is only %s%% "
						.. "of the %s %s you have, and the %s %s you'd gain "
						.. "is %s%% of the %s %s you have, so the top-stat "
						.. "loss does not settle it")
						:format(string.format("%g", best.loss), playerWord(best.word),
							poolPct(best.loss, best.pool),
							string.format("%g", best.pool), playerWord(best.word),
							string.format("%g", best.gain), playerWord(best.gainWord),
							poolPct(best.gain, best.gainPool),
							string.format("%g", best.gainPool), playerWord(best.gainWord))
				else
					fenceClause = (" — the %s %s you'd give up is only %s%% "
						.. "of the %s %s you have, and the %s %s you'd gain "
						.. "has no pool read to weigh it against, so the "
						.. "top-stat loss does not settle it")
						:format(string.format("%g", best.loss), playerWord(best.word),
							poolPct(best.loss, best.pool),
							string.format("%g", best.pool), playerWord(best.word),
							string.format("%g", best.gain), playerWord(best.gainWord))
				end
				mirrorFence = {
					text = Verdict.tradeOffText(gainWords, domWords),
					clause = fenceClause,
					data = best,
				}
				-- THE RANK GATE (Jeremy, Dec 13, 2026 — see
				-- Verdict.MIRROR_UPGRADE_COMBINED_NUM): the named
				-- gain's highest tier in this profile, against the
				-- list's half (half the tiers, rounded up). A gain
				-- ranked below the half is recorded here and
				-- applied where the tier would convert, so the
				-- pair keeps the fence's Trade-off and the line
				-- can say why. An unranked gain (never expected —
				-- the named gain comes out of the profile's own
				-- set-asides) gates too: fail-closed.
				-- THE TIER OF A WORD (H3): the first tier index whose stats
				-- name the word, or nil. One definition, asked by the rank gate
				-- below and by the top-half fallback in the upgrade tier, so the
				-- two can never disagree about a word's rank.
				-- THE DISTINCT LADDER (audit 2026-12-15): the rank gate's half counts
				-- tier ENTRIES, and a list repeats a stat it ranks twice (Hit
				-- under-cap then after-cap, Defense the same), so the list's LENGTH
				-- is padded and the boundary moves with the padding. Prot (Balanced)
				-- Dungeon: 15 entries, 13 distinct stats -- Agility is tier 8 of 15
				-- and ceil(15/2) = 8 kept it "top half" where it is 8 of 13, bottom
				-- half, on the real ladder. The gate and the H3 top-half fallback
				-- both measure a word's rank against this half, so both read the
				-- ladder: a tier is kept only when it names a word no earlier tier
				-- named (a cap re-entry adds nothing). Leveling lists carry no
				-- repeat, so every leveling number is unchanged.
				local rankLadder = {}
				do
					local seenWord = {}
					for _, t in ipairs(scanTiers) do
						local stats = type(t) == "table" and type(t.stats) == "table"
							and t.stats or nil
						if stats then
							local fresh = false
							for _, w in ipairs(stats) do
								if not seenWord[w] then fresh = true break end
							end
							if fresh then
								rankLadder[#rankLadder + 1] = t
								for _, w in ipairs(stats) do seenWord[w] = true end
							end
						end
					end
				end
				local function tierOf(word)
					for i, t in ipairs(rankLadder) do
						for _, w in ipairs(type(t) == "table"
							and type(t.stats) == "table" and t.stats or {}) do
							if w == word then return i end
						end
					end
					return nil
				end
				local half = math.ceil(#rankLadder / 2)
				local rankGate = nil
				do
					local gainTier = tierOf(best.gainWord)
					if gainTier == nil or gainTier > half then
						rankGate = { gainWord = best.gainWord,
							tier = gainTier, tiers = #rankLadder,
							half = half }
					end
				end
				-- THE UPGRADE TIER (see Verdict.MIRROR_UPGRADE_NUM):
				-- the mirror fence has caught this pair; whether the
				-- conversion stops at Trade-off or goes on to Upgrade
				-- is decided here, on the same pair the fence named.
				-- The multiple is context-keyed (Mightie, Dec 4, 2026):
				-- in the Leveling context below 60 it stands at 1-to-1
				-- (see Verdict.MIRROR_UPGRADE_LEVELING_NUM); Raid keeps
				-- the 3-to-1 of the Dec 3 ruling for every list, and
				-- Dungeon keeps it for every list but a healer's (the
				-- arm below, Dec 5).
				local unum = tonumber(Verdict.MIRROR_UPGRADE_NUM) or 3
				local uden = tonumber(Verdict.MIRROR_UPGRADE_DEN) or 1
				local cnum = tonumber(Verdict.MIRROR_UPGRADE_COMBINED_NUM) or 5
				local cden = tonumber(Verdict.MIRROR_UPGRADE_COMBINED_DEN) or 4
				local levelingTier = false
				local tierLevel = Verdict.playerLevel(spec)
				if type(spec) == "table" and spec.context == "leveling"
					and not (type(tierLevel) == "number" and tierLevel >= 60) then
					unum = tonumber(Verdict.MIRROR_UPGRADE_LEVELING_NUM) or 1
					uden = tonumber(Verdict.MIRROR_UPGRADE_LEVELING_DEN) or 1
					levelingTier = true
				end
				-- THE DUNGEON HEALER ARM (Mightie, Dec 5, 2026, from
				-- live play on the shipped build): in the Dungeon
				-- context a HEALER list — one that ranks Healing, the
				-- profile arm of Verdict.healerModelFor — takes the
				-- same 1-to-1 strictly-greater tier as Leveling.
				-- Intellect is worth more to a healer in a dungeon
				-- than on the road (mana for long pulls, no drinking
				-- between packs), so the 3-to-1 stopped exactly the
				-- conversions a dungeon healer makes: his Windchaser
				-- and Silkstream Cuffs both read Trade-off in Dungeon
				-- on numbers that convert in Leveling. Raid keeps the
				-- 3-to-1 for healers too, until the totals-aware model
				-- lands; a Dungeon list that does not rank Healing is
				-- untouched. The flag is the Leveling one on purpose:
				-- test (i) below then makes the same strictly-greater
				-- compare, so the two 1-to-1 contexts can never drift
				-- into different tiers.
				if not levelingTier and type(spec) == "table"
					and spec.context == "dungeon"
					and ranksWord(profile, "Healing") then
					unum = tonumber(Verdict.MIRROR_UPGRADE_LEVELING_NUM) or 1
					uden = tonumber(Verdict.MIRROR_UPGRADE_LEVELING_DEN) or 1
					levelingTier = true
				end
				-- (i) The gain's share clears the multiple against the
				-- deciding loss's share: gain * pool * UDEN against
				-- UNUM * loss * gainPool, exact. At 3-to-1 the compare
				-- is >= (exactly 3-to-1 converts, Dec 3); at the
				-- Leveling 1-to-1 it is strictly greater — the mirror
				-- fence's own qualifying compare, so an exactly equal
				-- share never reaches here as a tier clear.
				-- A narrow catch whose named gain has no pool
				-- read gives the tier no share to run on: the
				-- tier does not arm (the catch stops at
				-- Trade-off, per the narrow-catch note above).
				-- (i) as a predicate on ANY gain entry, so the tier can be
				-- asked of the fence's named gain and, when that gain ranks in
				-- the bottom half, of the best top-half gain below. The compare
				-- inside is the (i) test, unchanged.
				local function clearsMultiple(entry)
					if type(entry.gainPool) ~= "number" then return false end
					if levelingTier then
						return entry.gain * entry.pool * uden
							> unum * entry.loss * entry.gainPool
					end
					return entry.gain * entry.pool * uden
						>= unum * entry.loss * entry.gainPool
				end
				-- THE TOP-HALF FALLBACK (H3, Jeremy, Dec 14, 2026): the fence
				-- names ONE gain per pair, chosen by largest pool share, so a
				-- bottom-half gain with a wide pool can outscore a narrower
				-- TOP-half gain that would clear both tier tests on its own —
				-- and bolting that bottom-half gain onto an item that already
				-- qualifies DEMOTES it from Upgrade to Trade-off. Non-monotonic,
				-- and wrong: making the item strictly better must not make the
				-- verdict worse. When the named gain ranks in the bottom half,
				-- find the qualifying top-half gain with the largest gain share,
				-- anchored on the same deciding loss, and let it carry the
				-- conversion. Where no top-half gain qualifies, the gate below
				-- stands exactly as it did.
				local bestTop = nil
				if rankGate ~= nil then
					for _, w in ipairs(gainWords) do
						local ti = tierOf(w)
						if ti ~= nil and ti <= half then
							local gp = poolShare(pool, w)
							local g = (tonumber(candPre[w]) or 0)
								- (tonumber(eqPre[w]) or 0)
							if g > 0 and type(gp) == "number" and gp > 0
								and g * best.pool > best.loss * gp then
								if bestTop == nil
									or g * bestTop.gainPool > bestTop.gain * gp then
									bestTop = { word = best.word,
										loss = best.loss, pool = best.pool,
										gainWord = w, gain = g, gainPool = gp }
								end
							end
						end
					end
				end
				local tierClears = clearsMultiple(best)
				if tierClears
					or (bestTop ~= nil and clearsMultiple(bestTop)) then
					-- (ii) The candidate's OTHER priced losses, each
					-- against its own pool, summed: the gain's share
					-- must beat their combined share by the margin
					-- (five quarters — see
					-- Verdict.MIRROR_UPGRADE_COMBINED_NUM, Jeremy,
					-- Dec 13, 2026), not merely edge past it. The
					-- deciding words are out (test (i) already
					-- priced them); a loss with no pool read is not
					-- counted. Whole-number terms accumulate as an
					-- exact fraction, the gain fence's discipline.
					local domSet = {}
					for _, dw in ipairs(domWords) do domSet[dw] = true end
					local terms, seenTerm = {}, {}
					for _, tier in ipairs(scanTiers) do
						for _, w in ipairs(type(tier) == "table"
							and type(tier.stats) == "table" and tier.stats or {}) do
							if not seenTerm[w] then
								seenTerm[w] = true
								if not domSet[w] then
									local l2 = (tonumber(eqPre[w]) or 0)
										- (tonumber(candPre[w]) or 0)
									local p2 = poolShare(pool, w)
									if l2 > 0 and type(p2) == "number" and p2 > 0 then
										terms[#terms + 1] = { word = w, loss = l2, pool = p2 }
									end
								end
							end
						end
					end
					local function gcd(a, b)
						while b ~= 0 do a, b = b, a % b end
						return a
					end
					local sn, sd2, rest = 0, 1, 0
					for _, t in ipairs(terms) do
						if t.loss == math.floor(t.loss) and t.pool == math.floor(t.pool) then
							local g1 = gcd(t.loss, t.pool)
							local l, p = t.loss / g1, t.pool / g1
							sn, sd2 = sn * p + l * sd2, sd2 * p
							local g2 = gcd(sn, sd2)
							if g2 > 1 then sn, sd2 = sn / g2, sd2 / g2 end
						else
							rest = rest + t.loss / t.pool
						end
					end
					-- (ii) as a predicate on any gain entry, same body. An entry
					-- with no readable gain share cannot pass it: both arms below
					-- need the share, and the no-terms arm multiplies by it. This
					-- also keeps the predicate safe to ask of the named gain when
					-- that gain failed test (i) for want of a pool read.
					local function beatsCombined(entry)
						if type(entry.gainPool) ~= "number" or entry.gainPool <= 0 then
							return false
						end
						if rest == 0 then
							return entry.gain * sd2 * cden
								> sn * entry.gainPool * cnum
						end
						return entry.gain / entry.gainPool
							> (sn / sd2 + rest) * cnum / cden
					end
					-- (ii) is asked of the named gain only when that gain cleared
					-- (i). A gain that failed (i) has no conversion for (ii) to
					-- gate, and asking anyway is what put a shareless entry into the
					-- multiply below.
					local beats = tierClears and beatsCombined(best)
					local topCarries = bestTop ~= nil
						and clearsMultiple(bestTop)
						and beatsCombined(bestTop)
					local carrier = topCarries and bestTop or best
					if topCarries or (beats and rankGate == nil) then
						local otherNames = {}
						for _, t in ipairs(terms) do
							otherNames[#otherNames + 1] = Verdict.orderStatLabel(t.word)
						end
						local share = sn / sd2 + rest
						local sharePct = math.floor(share * 100 + 0.5)
						local shareText = (sharePct == 0 and share > 0)
							and "<1" or string.format("%d", sharePct)
						local versus = #terms > 0
							and ("more than the " .. shareText .. "% the "
								.. table.concat(otherNames, ", ")
								.. " you'd give up adds up to")
							or "with nothing else priced given up"
						-- The clause names the multiple it used: at the
						-- Leveling 1-to-1 the gain's share is only "a
						-- bigger share", and the line must not claim
						-- three times it does not have (Mightie, Dec 4).
						local multiplePhrase = levelingTier
							and "a bigger share than the top stat loses"
							or "three times the share the top stat loses"
						mirrorFence.upgradeClause = (" — the %s %s you'd give up "
							.. "is only %s%% of the %s %s you have, and the %s %s "
							.. "you'd gain is %s%% of the %s %s you have — %s, "
							.. "and %s — so the "
							.. "top-stat loss does not settle it: the pair is an "
							.. "upgrade")
							:format(string.format("%g", carrier.loss), playerWord(carrier.word),
								poolPct(carrier.loss, carrier.pool),
								string.format("%g", carrier.pool), playerWord(carrier.word),
								string.format("%g", carrier.gain), playerWord(carrier.gainWord),
								poolPct(carrier.gain, carrier.gainPool),
								string.format("%g", carrier.gainPool), playerWord(carrier.gainWord),
								multiplePhrase, versus)
						mirrorFence.upgradeData = { word = carrier.word, loss = carrier.loss,
							pool = carrier.pool, gainWord = carrier.gainWord,
							gain = carrier.gain, gainPool = carrier.gainPool,
							others = terms }
						-- THE LEVELING VETO ON THE TIER'S UPGRADE
						-- (Jeremy, Dec 4, 2026): the veto block's
						-- pick, named on the pair the tier just
						-- converted — the veto's own clause verbatim,
						-- with the tier's qualifying gain standing
						-- where the dominance veto's text names the
						-- dominant gain. The funnel applies it where
						-- the Upgrade is produced; a pair the tier
						-- did not convert never sees it.
						if mirrorVetoPick ~= nil then
							local pick = mirrorVetoPick
							mirrorFence.veto = {
								text = Verdict.tradeOffText({ carrier.gainWord },
									pick.lossWords),
								clause = (" — the %s you'd give up is %s%% "
									.. "of the %s %s you have, more than a tenth, "
									.. "and this spec does not price it — while "
									.. "leveling, that loss is not forgiven")
									:format(table.concat(pick.vetoNames, " and "),
										poolPct(pick.veto.loss, pick.veto.pool),
										string.format("%g", pick.veto.pool),
										Verdict.orderStatLabel(pick.veto.word)),
								data = { word = pick.veto.word, loss = pick.veto.loss,
									pool = pick.veto.pool, losses = pick.arms,
									gainWord = carrier.gainWord, gain = carrier.gain },
							}
						end
					elseif beats and rankGate ~= nil then
						-- THE RANK GATE APPLIED (Jeremy, Dec 13,
						-- 2026): both tier tests cleared, but the
						-- gain that would carry the conversion
						-- ranks in the bottom half of this list,
						-- so it cannot name an Upgrade. The pair
						-- stays the fence's Trade-off; the gate is
						-- recorded on the fence and named on the
						-- line, the (ii)-failure clause's
						-- discipline — reason text and a detail
						-- mark only, the verdict is the fence's.
						mirrorFence.rankGate = rankGate
						best.rankGate = rankGate
						mirrorFence.tierClause = (" — but the %s "
							.. "you'd gain ranks in the bottom half "
							.. "of this list, so it cannot carry the "
							.. "pair to an upgrade on its own")
							:format(playerWord(best.gainWord))
					elseif tierClears then
						-- The tier failed on (ii) alone: test (i)
						-- passed, but the gain's share did not beat the
						-- combined share of the other losses. Name what
						-- failed it on the Trade-off line (Jeremy,
						-- Dec 4, on the #7/#8/#10 sample lines: "but
						-- you'd give up 67% of your Spell Damage, so it
						-- stays a Trade-off"). A failure on (i) never
						-- reaches here and keeps the plain mirror line.
						-- Reason text only — the verdict and every
						-- detail mark are the mirror fence's own.
						if #terms == 1 then
							local t = terms[1]
							mirrorFence.tierClause = (" — but you'd give up "
								.. "%s%% of your %s, so the pair is not an upgrade")
								:format(poolPct(t.loss, t.pool),
									Verdict.orderStatLabel(t.word))
						elseif #terms > 1 then
							local otherNames = {}
							for _, t in ipairs(terms) do
								otherNames[#otherNames + 1] = Verdict.orderStatLabel(t.word)
							end
							local share = sn / sd2 + rest
							local sharePct = math.floor(share * 100 + 0.5)
							local shareText = (sharePct == 0 and share > 0)
								and "<1" or string.format("%d", sharePct)
							mirrorFence.tierClause = (" — but the %s you'd "
								.. "give up adds up to %s%%, so the pair is "
								.. "not an upgrade")
								:format(table.concat(otherNames, ", "), shareText)
						end
					end
				end
			end
		end
	end
	-- THE REVERSE TIER (Jeremy, Dec 5, 2026): the mirror image of the
	-- mirror fence's upgrade tier, pointed the other way. The forward
	-- tier exists to stop a lesser stat outvoting a top-stat LOSS
	-- unless the gain clears a bar; here the top stat is the GAIN, so
	-- it clears no multiple at all — a flat 1-to-1 in every context.
	-- (The breakdown that settled this: at the context bars the tier
	-- demoted pairs whose gain share was LARGER than the loss share —
	-- the bar, not the trade, was doing the demoting.) An Upgrade the
	-- dominance path produced stands only if the top-stat gain's
	-- share of its pool strictly beats the largest single priced
	-- loss's share of its own pool. There is NO combined-losses test
	-- (his ruling; at 1-to-1 it added zero demotions on the grid).
	-- Computed here, on the pair as it arrived (candPre/eqPre —
	-- folded, before any set-aside: the fences' own measuring
	-- tables), and applied in the finish funnel below, after every
	-- other conversion, to any Upgrade that survives them — except
	-- one the mirror tier itself produced (the funnel's
	-- upgradedTier): the tier already weighed that pair by its own
	-- bar. "Priced" is the tier/fence maths' own set: a word the
	-- profile's tiers name, that the pair loses, and that the pool
	-- carries. An unmeasured gain (no pool read on the dominant
	-- word) or a pair with no priced loss leaves the Upgrade
	-- standing — the unmeasured neither binds nor excuses, the
	-- fences' doctrine. The grid (Dec 5, both pool modes): 1,364
	-- flips with the SpellDamage pool, 1,421 without, every one
	-- Upgrade → Trade-off and nothing else.
	--
	-- THE B-FLOOR (Jeremy, Dec 7, 2026 — the doctrine grid and the
	-- off-grid sweep, scratch/doctrine-grid-211-20261207): the pair
	-- that bought it is the Jailer's Discarded Chain (Prot, Dungeon:
	-- +7 Stamina, +93 Armor vs −9 Intellect), whose deciding gain
	-- alone — Stamina at 5.00% of its pool — loses to the Intellect
	-- loss's 10.11%, while the pair's priced gains together plainly
	-- beat it. When the single-gain test above fails, the tier asks
	-- once more with the gains summed: the pool shares of every
	-- priced gain whose stat weight is at least
	-- min(the lost stat's weight, 0.5), against the same biggest
	-- loss share. "Priced" means weight > 0 — a zero-weight gain
	-- never enters the sum, even when the floor itself computes to
	-- 0, so a word a table leaves at 0 (Haste, Expertise and the
	-- rest of the schema's unpriced-by-omission words) cannot carry
	-- a verdict before it has been ruled a price. If the floored
	-- sum strictly beats the loss share, the demotion is not built;
	-- the lift is recorded instead, and the finish funnel names
	-- every counted gain as the decider (the engine's " & "
	-- convention), because the sum, not any one gain, decided.
	-- Weights resolve through Verdict.weightsFor — the weighted
	-- layer's own one-place resolution — so a spec with no resolved
	-- table gets no lift and the tier demotes exactly as before:
	-- the fail-safe is the Dec 5 behaviour, never a guess. The
	-- sweep on the built rule: 3,866 of its 4,872 exposed cases
	-- restored, every one Trade-off → Upgrade; the corpus grid
	-- does not move (its pairs carry at most one priced gain, so
	-- the sum is the single gain the old test already weighed).
	-- The tier's computation, as a function of the pair's two sides:
	-- the mirror fence's yield (below, in the finish funnel) needs
	-- the same test run on the NEGATED pair — the candidate and the
	-- worn item swapped — and a second copy of this block is exactly
	-- how the two would drift. The forward call is the tier as it
	-- has always run, on the pair as it arrived.
	-- THE FLOORED-SIBLING FALLBACK (audit H2). `poolT` here is fencePool —
	-- `pool` minus the words the pool fence floored — so a floored 1-2
	-- point SpellDamage loss deleted the very entry an 18-point SpellPower
	-- loss is measured by (poolShare resolves a SpellPower loss against
	-- the SpellDamage pool). The gain fence got this fallback in #315;
	-- this tier did not, so the same pair rode through it to UPGRADE.
	-- `rawPoolT` is `pool` as it arrived. The loss scan falls back under
	-- exactly the gain fence's rule — a floored loss at or below its own
	-- minimum stays unmeasured, an above-minimum sibling recovers its
	-- pool — and the two gain scans fall back whenever the reduced pool
	-- has no reading at all, because a gain is never floored.
	local function computeReverseTier(candT, eqT, poolT, rawPoolT)
		local reverseTier, reverseTierLift = nil, nil
		if type(poolT) == "table" and type(profile) == "table"
			and type(profile.tiers) == "table" then
			local dom = Verdict.profileDominance(profile,
				Verdict.playerLevel(spec))
			if type(dom) == "table" then
				-- The gain: the largest pool share among the
				-- dominant words the candidate gained.
				local gainWord, gainAmt, gainPool, gainShare
				for w in pairs(dom) do
					local g = (tonumber(candT[w]) or 0)
						- (tonumber(eqT[w]) or 0)
					local p = poolShare(poolT, w)
					if (type(p) ~= "number" or p <= 0)
						and type(rawPoolT) == "table" then
						p = poolShare(rawPoolT, w)
					end
					if g > 0 and type(p) == "number" and p > 0 then
						local s = g / p
						if gainShare == nil or s > gainShare then
							gainWord, gainAmt, gainPool, gainShare = w, g, p, s
						end
					end
				end
				if gainWord ~= nil then
					-- The deciding loss: the largest pool share
					-- among the priced losses, in the profile's
					-- own tier order (first on a tie).
					local lossWord, lossAmt, lossPool, lossShare
					local seenLoss = {}
					for _, tier in ipairs(scanTiers) do
						for _, w in ipairs(type(tier) == "table"
							and type(tier.stats) == "table" and tier.stats or {}) do
							if not seenLoss[w] then
								seenLoss[w] = true
								local l = (tonumber(eqT[w]) or 0)
									- (tonumber(candT[w]) or 0)
								local p = poolShare(poolT, w)
								if (type(p) ~= "number" or p <= 0)
									and type(rawPoolT) == "table"
									and l > Verdict.poolFenceMinLoss(w, Verdict.playerLevel(spec)) then
									p = poolShare(rawPoolT, w)
								end
								if l > 0 and type(p) == "number" and p > 0 then
									local s = l / p
									if lossShare == nil or s > lossShare then
										lossWord, lossAmt, lossPool, lossShare
											= w, l, p, s
									end
								end
							end
						end
					end
					if lossWord ~= nil and gainShare <= lossShare then
						-- The labels sizedTerms would print for
						-- these words (a lone-stat tier's own name,
						-- else the order label), so the reason and
						-- the sized segment can never spell the
						-- same stat two ways.
						local function tierLabel(word)
							for _, tier in ipairs(scanTiers) do
								local stats = type(tier) == "table"
									and type(tier.stats) == "table"
									and tier.stats or {}
								for _, w in ipairs(stats) do
									if w == word then
										if #stats == 1
											and type(tier.name) == "string" then
											return tier.name
										end
										return Verdict.orderStatLabel(word)
									end
								end
							end
							return Verdict.orderStatLabel(word)
						end
						-- THE B-FLOOR'S SUM (see the note at the
						-- tier's head): every priced gain on the
						-- pair, each word once at its first tier
						-- — the loss scan's own discipline, over
						-- the same tables it scans.
						local weights = Verdict.weightsFor(spec.class,
							spec.role, spec.clientRole)
						if type(weights) == "table" then
							local lossKey = WEIGHT_KEY_FOR_WORD[lossWord]
							local lossWeight = (lossKey
								and tonumber(weights[lossKey])) or 0
							local floor = math.min(lossWeight, 0.5)
							local sum, counted, seenGain = 0, {}, {}
							for _, tier in ipairs(scanTiers) do
								for _, w in ipairs(type(tier) == "table"
									and type(tier.stats) == "table" and tier.stats or {}) do
									if not seenGain[w] then
										seenGain[w] = true
										local g = (tonumber(candT[w]) or 0)
											- (tonumber(eqT[w]) or 0)
										local p = poolShare(poolT, w)
										if (type(p) ~= "number" or p <= 0)
											and type(rawPoolT) == "table" then
											-- A gain is never floored, so the
											-- reduced pool simply has no entry
											-- here whenever the floored sibling
											-- carried this word's pool.
											p = poolShare(rawPoolT, w)
										end
										if g > 0 and type(p) == "number" and p > 0 then
											local key = WEIGHT_KEY_FOR_WORD[w]
											local wgt = (key
												and tonumber(weights[key])) or 0
											if wgt > 0 and wgt + 1e-9 >= floor then
												sum = sum + g / p
												counted[#counted + 1] = w
											end
										end
									end
								end
							end
							if #counted > 0 and sum > lossShare then
								local labels = {}
								for _, w in ipairs(counted) do
									labels[#labels + 1] = tierLabel(w)
								end
								reverseTierLift = {
									name = table.concat(labels, " & "),
									data = { gains = counted, sumShare = sum,
										lossWord = lossWord, lossShare = lossShare,
										floor = floor },
								}
							end
						end
						if reverseTierLift == nil then
							local gainLabel = tierLabel(gainWord)
							local lossLabel = tierLabel(lossWord)
							reverseTier = {
								text = Verdict.tradeOffText({ gainWord }, { lossWord }),
								clause = (" — the +%s %s you'd gain doesn't "
									.. "outweigh the %s%s %s you'd give up")
									:format(string.format("%g", gainAmt), gainLabel,
										TRADE_OFF_MINUS, string.format("%g", lossAmt),
										lossLabel),
								data = { gainWord = gainWord, gain = gainAmt,
									gainPool = gainPool, gainLabel = gainLabel,
									lossWord = lossWord, loss = lossAmt,
									lossPool = lossPool, lossLabel = lossLabel },
							}
						end
					end
				end
			end
		end
		return reverseTier, reverseTierLift
	end
	local reverseTier, reverseTierLift =
		computeReverseTier(candPre, eqPre, fencePool, pool)
	-- THE NEGATED PAIR'S LIFT, probed lazily and once per pair: the
	-- mirror fence's upgrade tier asks (in the finish funnel) whether
	-- the pair with its sides swapped is demoted by this tier and
	-- lifted by the B-floor sum. The probe runs the tier's test on
	-- the negated pair AS IT WOULD BE JUDGED: sides swapped, and at
	-- its OWN totals — the pool shifted by the swap itself (each
	-- word the pool carries moves by the pair's delta on it), which
	-- is the totals table the negated direction is judged against
	-- in its own right. A word the pool does not carry stays
	-- unmeasured there too: the shift invents no read. The probe is
	-- THIS TEST ONLY — the negated pair is never evaluated: its
	-- walk, its fences and its own mirror conversion are not
	-- consulted, so the yield cannot recurse.
	local negLiftDone, negLiftArms = false, false
	local function negatedPairLifts()
		if not negLiftDone then
			negLiftDone = true
			-- The shift is the same rule for both tables — the pool the tier
			-- measures against here and the pool as it arrived — stated once
			-- so the two cannot disagree about what the swap does.
			local function shifted(src)
				local out = {}
				for w, v in pairs(src) do
					out[w] = v + ((tonumber(candPre[w]) or 0)
						- (tonumber(eqPre[w]) or 0))
				end
				return out
			end
			local negPool, rawNegPool = nil, nil
			if type(fencePool) == "table" then negPool = shifted(fencePool) end
			if type(pool) == "table" then rawNegPool = shifted(pool) end
			local _, negLift = computeReverseTier(eqPre, candPre, negPool, rawNegPool)
			negLiftArms = negLift ~= nil
		end
		return negLiftArms
	end
	-- THE FENCE EXTENSION (see Verdict.FENCE_EXTENSION_NUM): computed
	-- here, on the pair as it arrived (candPre/eqPre — folded, before
	-- any set-aside: the fences' own measuring tables), and applied in
	-- the finish funnel below, after the mirror fence — a plain-walk
	-- Downgrade the mirror fence did not convert. The deciding loss
	-- is the detail's own fallback definition (the first priced loss
	-- in the profile's tier order), so the loss this block names is
	-- the loss the verdict names.
	local fenceExtension = nil
	do
		local xnum = tonumber(Verdict.FENCE_EXTENSION_NUM) or 1
		local xden = tonumber(Verdict.FENCE_EXTENSION_DEN) or 10
		if type(pool) == "table" and type(profile) == "table"
			and type(profile.tiers) == "table" then
			-- Every priced gain and loss on the pair, each word
			-- once, at its first tier — the reverse tier's scan
			-- discipline, over the same tables it scans.
			local losses, gains, seen = {}, {}, {}
			for _, tier in ipairs(scanTiers) do
				for _, w in ipairs(type(tier) == "table"
					and type(tier.stats) == "table" and tier.stats or {}) do
					if not seen[w] then
						seen[w] = true
						local d = (tonumber(candPre[w]) or 0)
							- (tonumber(eqPre[w]) or 0)
						if Verdict.ranksAsDifferent(d) then
							if d > 0 then
								gains[#gains + 1] = { word = w, gain = d }
							else
								losses[#losses + 1] = { word = w, loss = -d }
							end
						end
					end
				end
			end
			if #losses > 0 and #gains > 0 then
				-- THE H3 GUARD: every priced loss measured and
				-- within the tenth of its own pool — the
				-- deciding loss (losses[1]) included. An
				-- unmeasured loss blocks, fail-closed.
				local terms, allSmall = {}, true
				for _, t in ipairs(losses) do
					local p = poolShare(pool, t.word)
					if type(p) ~= "number" or p <= 0
						or t.loss * xden > p * xnum then
						allSmall = false
						break
					end
					terms[#terms + 1] = { word = t.word, loss = t.loss, pool = p }
				end
				if allSmall then
					for _, g in ipairs(gains) do
						local gp = poolShare(pool, g.word)
						if type(gp) == "number" and gp > 0 then
							g.pool = gp
						end
					end
					-- The named gain: the largest pool share
					-- among the measured priced gains, picked
					-- by cross-multiplication (first on a
					-- tie). An unmeasured gain qualifies the
					-- pair but cannot be named with a share —
					-- the narrow catch's honest absence — so
					-- when no gain is measured, the first
					-- priced gain is named without one.
					local namedWord, namedGain, namedPool = nil, nil, nil
					for _, g in ipairs(gains) do
						if g.pool ~= nil
							and (namedWord == nil
								or g.gain * namedPool > namedGain * g.pool) then
							namedWord, namedGain, namedPool
								= g.word, g.gain, g.pool
						end
					end
					if namedWord == nil then
						namedWord, namedGain = gains[1].word, gains[1].gain
					end
					-- The labels sizedTerms would print for
					-- these words (a lone-stat tier's own name,
					-- else the order label), so the clause and
					-- the sized segment can never spell the
					-- same stat two ways — the reverse tier's
					-- own discipline, kept as its own copy for
					-- the same reason the weapon relief keeps
					-- one.
					local function extLabel(word)
						for _, tier in ipairs(scanTiers) do
							local stats = type(tier) == "table"
								and type(tier.stats) == "table"
								and tier.stats or {}
							for _, w in ipairs(stats) do
								if w == word then
									if #stats == 1
										and type(tier.name) == "string" then
										return tier.name
									end
									return Verdict.orderStatLabel(word)
								end
							end
						end
						return Verdict.orderStatLabel(word)
					end
					local dec = terms[1]
					local gainWords, lossWords = {}, {}
					for _, g in ipairs(gains) do
						gainWords[#gainWords + 1] = g.word
					end
					for _, t in ipairs(terms) do
						lossWords[#lossWords + 1] = t.word
					end
					local clause
					if namedPool ~= nil then
						clause = (" — the %s %s you'd give up is only %s%% "
							.. "of the %s %s you have, and the %s %s you'd gain "
							.. "is %s%% of the %s %s you have, so the loss "
							.. "does not settle it")
							:format(string.format("%g", dec.loss), extLabel(dec.word),
								poolPct(dec.loss, dec.pool),
								string.format("%g", dec.pool), extLabel(dec.word),
								string.format("%g", namedGain), extLabel(namedWord),
								poolPct(namedGain, namedPool),
								string.format("%g", namedPool), extLabel(namedWord))
					else
						clause = (" — the %s %s you'd give up is only %s%% "
							.. "of the %s %s you have, and the %s %s you'd gain "
							.. "has no pool read to weigh it against, so the "
							.. "loss does not settle it")
							:format(string.format("%g", dec.loss), extLabel(dec.word),
								poolPct(dec.loss, dec.pool),
								string.format("%g", dec.pool), extLabel(dec.word),
								string.format("%g", namedGain), extLabel(namedWord))
					end
					-- With more than one priced loss, the line
					-- lists them all with their shares: the
					-- all-losses condition is the guard, and
					-- the guard is auditable on the line.
					if #terms > 1 then
						local bits = {}
						for _, t in ipairs(terms) do
							bits[#bits + 1] = ("%s %s%%"):format(
								extLabel(t.word),
								poolPct(t.loss, t.pool))
						end
						clause = clause .. (" — every priced loss is within "
							.. "a tenth of its pool: ")
							.. table.concat(bits, ", ")
					end
					fenceExtension = {
						text = Verdict.tradeOffText(gainWords, lossWords),
						clause = clause,
						data = { word = dec.word, loss = dec.loss, pool = dec.pool,
							losses = terms, gains = gains,
							gainWord = namedWord, gain = namedGain,
							gainPool = namedPool },
					}
				end
			end
		end
	end
	local src  = type(spec) == "table" and spec.profileSource or nil
	local pname = orderProfileLabel(profile, src)
	local speedNote = nil
	local level = Verdict.playerLevel(spec)

	-- The lopsided rule's Downgrade is its own Nov 29 ruling, not a
	-- profile-dominance Downgrade: its one finish call raises this flag
	-- so the mirror fence below never reaches it.
	local mirrorSuppress = false
	local function finish(verdict, reason, decidedBy, kind, tradeOffText)
		-- The gain fence: an Upgrade it catches is a Trade-off, whatever
		-- exit produced it. The converted verdict goes through allow()
		-- below like any other Trade-off, so the armour veto still
		-- applies to it.
		local fenced = nil
		if verdict == "UPGRADE" and gainFence ~= nil then
			verdict = TRADE_OFF
			kind = "trade-off"
			tradeOffText = gainFence.text
			reason = Verdict.orderReason(profile, "trade-off", decidedBy, src,
				gainFence.text) .. gainFence.clause
			fenced = gainFence.data
		end
		-- The leveling veto: an Upgrade it catches is a Trade-off.
		-- It stands behind the gain fence — a pair the fence already
		-- converted is no longer an Upgrade here, and keeps the
		-- fence's name on the detail.
		local vetoed = nil
		if verdict == "UPGRADE" and levelingVeto ~= nil then
			verdict = TRADE_OFF
			kind = "trade-off"
			tradeOffText = levelingVeto.text
			reason = Verdict.orderReason(profile, "trade-off", decidedBy, src,
				levelingVeto.text) .. levelingVeto.clause
			vetoed = levelingVeto.data
		end
		-- The mirror fence: a profile-dominance Downgrade it catches is
		-- a Trade-off — or, where its upgrade tier fired, an Upgrade.
		-- The converted verdict goes through allow() below like any
		-- other verdict of its kind, so the armour veto still applies.
		local mirrored, upgradedTier, mirrorYielded = nil, nil, nil
		if verdict == "NOT_UPGRADE" and kind == "downgrade"
			and mirrorFence ~= nil and not mirrorSuppress then
			mirrored = mirrorFence.data
			-- THE MIRROR YIELD (Jeremy, Dec 7, 2026 — Option 1, ruled
			-- on the both-directions-Upgrade bug): where the pair's
			-- NEGATED direction is demoted by the reverse tier and
			-- lifted by the B-floor sum, that direction stands as an
			-- Upgrade through the reverse tier's own exit — and a
			-- mirror-tier Upgrade here would put BOTH directions of
			-- one pair at Upgrade (the Sash reading Upgrade against
			-- the equipped Chain that itself reads Upgrade against
			-- the Sash). Both exits are his rulings; where they
			-- collide on one pair, the mirror conversion yields and
			-- the pair stays the fence's plain Trade-off. Mirror
			-- side only: the lifted direction is never re-examined,
			-- and the probe is the negated pair's reverse-tier test
			-- alone (negatedPairLifts) — no second evaluation, so
			-- the yield cannot recurse.
			local mirrorYields = mirrorFence.upgradeData ~= nil
				and negatedPairLifts()
			if mirrorFence.upgradeData ~= nil and not mirrorYields then
				verdict = "UPGRADE"
				kind = "upgrade"
				tradeOffText = nil
				-- THE TIER'S OWN NAME (Jeremy, Dec 7, 2026 —
				-- Option 3): a mirror-tier Upgrade is decided by
				-- the gain that qualified it, never by the loss
				-- it overruled. The walk's word names that loss;
				-- leaving it on the verdict put "decided by
				-- Stamina" on an item that LOSES Stamina. The
				-- tier's test runs on one qualifying gain and
				-- records it (upgradeData.gainWord), so that
				-- word is the decider, spelled as the walk
				-- spells its own — the bare word, which the
				-- headline's label and the CoTL annotation read
				-- as they read any decider. (A verdict a SUM
				-- decides names every counted gain with " & " —
				-- the reverse tier's lift below; the tier here
				-- names one gain, so there is no second name
				-- to join.)
				local mirrorDecider = mirrorFence.upgradeData.gainWord
				reason = Verdict.orderReason(profile, "upgrade", mirrorDecider, src)
					.. mirrorFence.upgradeClause
				upgradedTier = mirrorFence.upgradeData
				-- The leveling veto on the tier's Upgrade: the
				-- funnel's veto step above ran before this
				-- conversion existed, so the veto is applied
				-- here, where the Upgrade is produced —
				-- "whatever exit produced it" (Jeremy, Dec 4,
				-- 2026). A pair that also gained a dominant word
				-- keeps the dominance veto's own text; the
				-- tier's pick names the tier's gain. The
				-- converted pair is a Trade-off like any other
				-- vetoed pair, and the detail credits the veto,
				-- not the tier.
				local tierVeto = levelingVeto or mirrorFence.veto
				if tierVeto ~= nil then
					verdict = TRADE_OFF
					kind = "trade-off"
					tradeOffText = tierVeto.text
					reason = Verdict.orderReason(profile, "trade-off", decidedBy, src,
						tierVeto.text) .. tierVeto.clause
					vetoed = tierVeto.data
					upgradedTier = nil
				else
					decidedBy = mirrorDecider
				end
			else
				if mirrorYields then
					mirrorYielded = mirrorFence.upgradeData
				end
				verdict = TRADE_OFF
				kind = "trade-off"
				tradeOffText = mirrorFence.text
				reason = Verdict.orderReason(profile, "trade-off", decidedBy, src,
					mirrorFence.text) .. mirrorFence.clause
					.. (mirrorFence.tierClause or "")
			end
		end
		-- The fence extension: a plain-walk Downgrade the mirror
		-- fence did not convert, whose deciding loss is measured
		-- and within a tenth of its pool with EVERY priced loss
		-- within a tenth of its own and at least one priced gain
		-- beside them, is a Trade-off (Jeremy, Dec 5, 2026 — the
		-- Jailer pair; see the computation above). It stands
		-- behind the mirror fence: a pair the fence caught keeps
		-- the fence's name (mirrored), and the lopsided rule's
		-- Downgrade is its own ruling, never this one's
		-- (mirrorSuppress). The converted verdict goes through
		-- allow() below like any other Trade-off, so the armour
		-- veto still applies to it.
		local extended = nil
		if verdict == "NOT_UPGRADE" and kind == "downgrade"
			and mirrored == nil and not mirrorSuppress
			and fenceExtension ~= nil then
			verdict = TRADE_OFF
			kind = "trade-off"
			tradeOffText = fenceExtension.text
			reason = Verdict.orderReason(profile, "trade-off", decidedBy, src,
				fenceExtension.text) .. fenceExtension.clause
			extended = fenceExtension.data
		end
		-- The pool fence's name on a merits loss (Jeremy, Dec 4, on
		-- the #2 sample line): the fence blocked a loss, the walk
		-- then decided the pair on its merits, and the answer stayed
		-- Not an upgrade — the line names the blocked veto anyway,
		-- in the pool fence's own idiom, so the block is auditable
		-- wherever the pair lands. Trade-off outcomes keep the lines
		-- the fences already give them; this names the veto only on
		-- the pair that stayed a Downgrade. The veto named is the
		-- blocked loss with the largest share of its pool, ties
		-- named together — the gain fence's cross-multiplication
		-- discipline. Reason text only: no verdict, no detail mark.
		if verdict == "NOT_UPGRADE" and kind == "downgrade"
			and type(profileFenced) == "table" and #profileFenced > 0 then
			local veto, vetoList = nil, {}
			for _, f in ipairs(profileFenced) do
				local fl, fp = tonumber(f.loss) or 0, tonumber(f.pool) or 0
				if veto == nil
					or fl * (tonumber(veto.pool) or 0)
						> (tonumber(veto.loss) or 0) * fp then
					veto, vetoList = f, { f }
				elseif fl * (tonumber(veto.pool) or 0)
					== (tonumber(veto.loss) or 0) * fp then
					vetoList[#vetoList + 1] = f
				end
			end
			local phrases = {}
			for _, f in ipairs(vetoList) do
				phrases[#phrases + 1] = ("the %s %s you'd give up is %s%% "
					.. "of the %s %s you have")
					:format(string.format("%g", tonumber(f.loss) or 0),
						playerWord(f.word),
						poolPct(tonumber(f.loss) or 0, tonumber(f.pool) or 0),
						string.format("%g", tonumber(f.pool) or 0),
						playerWord(f.word))
			end
			reason = reason .. " — " .. table.concat(phrases, ", and ")
				.. ", more than a tenth, so the top-stat rule does not forgive it"
		end
		-- The reverse tier: an Upgrade that survived every conversion
		-- above — but did not come from the mirror tier's own
		-- conversion (upgradedTier) — is demoted when its top-stat
		-- gain's pool share does not strictly beat the largest single
		-- priced loss's share (flat 1-to-1, every context; see the
		-- computation above). The converted verdict goes through
		-- allow() below like any other Trade-off, so the armour veto
		-- still applies to it.
		local reversed = nil
		if verdict == "UPGRADE" and upgradedTier == nil
			and reverseTier ~= nil then
			verdict = TRADE_OFF
			kind = "trade-off"
			tradeOffText = reverseTier.text
			reason = Verdict.orderReason(profile, "trade-off", decidedBy, src,
				reverseTier.text) .. reverseTier.clause
			reversed = reverseTier.data
		end
		-- The B-floor lift (Jeremy, Dec 7, 2026): the tier's
		-- computation declined to build a demotion because the
		-- floored sum of the priced gains beat the loss — the
		-- Upgrade stands, and the sum, not the single dominant
		-- gain the walk picked, is its decider, so the verdict
		-- names every counted gain. Only the decided-by segment
		-- of the reason is rebuilt; a clause an exit appended to
		-- it (the minor-loss note is the live one) rides
		-- unchanged, and a reason that does not open with the
		-- plain upgrade segment is left exactly as it arrived.
		local lifted = nil
		if verdict == "UPGRADE" and upgradedTier == nil
			and reverseTier == nil and reverseTierLift ~= nil then
			local plain = Verdict.orderReason(profile, "upgrade",
				decidedBy, src)
			if type(reason) == "string"
				and reason:sub(1, #plain) == plain then
				reason = Verdict.orderReason(profile, "upgrade",
					reverseTierLift.name, src) .. reason:sub(#plain + 1)
			end
			decidedBy = reverseTierLift.name
			lifted = reverseTierLift.data
		end
		-- The tooltip headline's DISPLAY label for the decider
		-- (v0.3.65-beta, Jeremy's ruling, Dec 5, 2026): the annotated
		-- name where decidedByDisplayName annotates, nil everywhere
		-- else, so the headline composes (label or the bare word)
		-- while decidedBy itself stays bare for every other consumer
		-- — the Upgrades row and the pair-fold line included.
		local decLabel = decidedByDisplayName(profile, decidedBy)
		if decLabel == decidedBy then decLabel = nil end
		local detail = {
			profile = pname,
			decidedBy = decidedBy,
			decidedByLabel = decLabel,
			orderOutcome = kind,
			speedNote = speedNote,
			caveat = Verdict.profileCaveat(profile),
			tradeOffText = tradeOffText,
			dominated = forgiven,
			poolFenced = profileFenced,
			gainFenced = fenced,
			levelingVetoed = vetoed,
			mirrorFenced = mirrored,
			mirrorUpgraded = upgradedTier,
			mirrorYielded = mirrorYielded,
			fenceExtended = extended,
			reverseTiered = reversed,
			reverseTierLifted = lifted,
			-- The sized movement as structured terms (gains/losses with
			-- amounts), computed on the pair as it arrived — the same
			-- tables and fold sizedTradeOffText formats for the tooltip.
			-- The window row's headline composes from THIS, never from
			-- the reason prose. Data only: no verdict reads it.
			sized = Verdict.sizedTerms(candStats, eqStats, profile),
		}
		-- THE TWO-OPPONENT FOLD'S MEASURES (Jeremy, Dec 5, 2026: a
		-- pair-slot candidate is judged against BOTH worn members and the
		-- better verdict stands). When two judgements tie on the verdict
		-- kind, the fold needs the loss each one turns on — and
		-- `decidedBy` cannot supply it: it names the GAIN side
		-- ("Strength & Crit"). Two measures ride the detail for the fold
		-- in ChestAdvisor.lua, computed here, where the pair the verdict
		-- judged is in scope. Neither feeds back into any verdict: the
		-- grid's byte-identity is the proof.
		--
		--   decidingLoss — { word, loss } or nil: the priced loss the
		--   verdict names. A fence that decided the outcome names its
		--   own loss: the leveling veto's pick, the mirror fence's
		--   largest-share loss (or its upgrade tier's), the gain fence's
		--   largest-share term, and — on a Downgrade the pool fence
		--   vetoed — the same blocked loss its reason clause names (the
		--   largest, first on a tie, exactly the pick the naming code
		--   above makes). Where no fence fired it is the FIRST priced
		--   loss in the profile's own tier order on the pair as it
		--   arrived (folded, before any set-aside): the first loss the
		--   verdict's trade-off text names — the loss-side mirror of
		--   `decidedBy`, and the engine's ordinal doctrine applied to
		--   the loss side (priority first, size second).
		--
		--   lossShare — the total pool-share loss: every word the worn
		--   side holds more of, summed as (loss / that word's pool) over
		--   the pair as it arrived. Words the pool does not carry
		--   contribute nothing. The fold's second tie-break.
		local decidingLoss = nil
		if vetoed ~= nil and vetoed.word ~= nil then
			decidingLoss = { word = vetoed.word, loss = vetoed.loss }
		elseif mirrored ~= nil then
			local md = upgradedTier or mirrored
			if md ~= nil and md.word ~= nil then
				decidingLoss = { word = md.word, loss = md.loss }
			end
		elseif extended ~= nil and extended.word ~= nil then
			-- The fence extension decided this pair: the loss it
			-- names is the deciding loss it converted on.
			decidingLoss = { word = extended.word, loss = extended.loss }
		elseif fenced ~= nil and type(fenced.losses) == "table" then
			local bestTerm = nil
			for _, t in ipairs(fenced.losses) do
				if type(t.loss) == "number" and type(t.pool) == "number"
					and (bestTerm == nil
						or t.loss * bestTerm.pool > bestTerm.loss * t.pool) then
					bestTerm = t
				end
			end
			if bestTerm ~= nil then
				decidingLoss = { word = bestTerm.word, loss = bestTerm.loss }
			end
		elseif reversed ~= nil and reversed.lossWord ~= nil then
			-- The reverse tier decided this pair: the loss that beat
			-- the gain is the loss the verdict names — the same loss
			-- its reason clause and the row's headline name.
			decidingLoss = { word = reversed.lossWord, loss = reversed.loss }
		elseif verdict == "NOT_UPGRADE" and profileFenced ~= nil
			and #profileFenced > 0 then
			local f = profileFenced[1]
			for i = 2, #profileFenced do
				if (profileFenced[i].loss or 0) > (f.loss or 0) then
					f = profileFenced[i]
				end
			end
			if f ~= nil and f.word ~= nil then
				decidingLoss = { word = f.word, loss = f.loss }
			end
		end
		if decidingLoss == nil and type(profile) == "table"
			and type(profile.tiers) == "table" then
			for _, tier in ipairs(scanTiers) do
				for _, w in ipairs(tier.stats or {}) do
					local d = (tonumber(eqPre[w]) or 0)
						- (tonumber(candPre[w]) or 0)
					if d > 0 and Verdict.ranksAsDifferent(d) then
						decidingLoss = { word = w, loss = d }
						break
					end
				end
				if decidingLoss ~= nil then break end
			end
		end
		detail.decidingLoss = decidingLoss
		local lossShare = 0
		if type(pool) == "table" then
			for w, ev in pairs(eqPre) do
				local e = tonumber(ev) or 0
				local c = tonumber(candPre[w]) or 0
				local p = tonumber(pool[w])
				if e > c and p ~= nil and p > 0 then
					lossShare = lossShare + (e - c) / p
				end
			end
		end
		detail.lossShare = lossShare
		if verdict == "UPGRADE" then
			local v, r = allow(verdict, reason)
			if v ~= "UPGRADE" then return v, r end
			return v, r, detail
		end
		if verdict == "TRADE_OFF" or verdict == TRADE_OFF then
			local v, r = allow(TRADE_OFF, reason)
			if v ~= TRADE_OFF then return v, r end
			return v, r, detail
		end
		return verdict, reason, detail
	end

	local function capLabel(tier, status)
		if status == "unknown" then
			return tier.name .. " (cap status unknown)"
		end
		local unit = tier.capUnit
		local cap = tier.capPercent or tier.capValue
		local after = tier.afterPercent or tier.afterValue
		local capText = formatBound(cap, unit)
		if capText == nil then
			local afterText = formatBound(after, unit)
			if afterText then
				return tier.name .. " (after " .. afterText .. ")"
			end
			return tier.name
		end
		if status == "at" then
			return tier.name .. " (at " .. capText .. " cap)"
		end
		return tier.name .. " (below " .. capText .. " cap)"
	end

	local function signedDelta(word)
		return (tonumber(cand[word]) or 0) - (tonumber(eq[word]) or 0)
	end

	-- A ranked pair is equal when the difference is inside the same
	-- named noise floor the weighted path uses. Exact ~= 0 would
	-- treat float crumbs as a first-tier gain and print Upgrade.
-- The comparison itself lives in Verdict.ranksAsDifferent since card
-- t_a5de2f16: this is a call-through, not a second copy of the rule.
	local function ranksAsDifferent(delta)
		return Verdict.ranksAsDifferent(delta)
	end

	local function isCapped(tier)
		return type(tier.capPercent) == "number"
			or type(tier.afterPercent) == "number"
			or type(tier.capValue) == "number"
			or type(tier.afterValue) == "number"
	end

	local firstKind, firstLabel = nil, nil
	local gains, losses = {}, {}
	-- Tier positions for the minor-loss rule: the tier being walked, the first
	-- differing tier, and each loss's tier (parallel to `losses`).
	local curTier, firstTier, lossTier, gainTier = nil, nil, {}, {}
	-- Usable signed amount per ranked word, in the parser's unit. A capped
	-- tier records only its clamped (in-window) part, so over-cap points never
	-- count as a gain in the minor-loss size check.
	local usable = {}
	local function addUsable(word, amount)
		usable[word] = (usable[word] or 0) + (tonumber(amount) or 0)
	end
	local unitConflictExtra = nil

	local function note(kind, label, upWords, downWords)
		for _, word in ipairs(upWords or {}) do
			gains[#gains + 1] = word
			gainTier[#gainTier + 1] = curTier
		end
		for _, word in ipairs(downWords or {}) do
			losses[#losses + 1] = word
			lossTier[#lossTier + 1] = curTier
		end
		if firstKind == nil then
			firstKind = kind
			firstLabel = label
			firstTier = curTier
		end
	end

	for tierIdx, tier in ipairs(profile.tiers) do
		curTier = tierIdx
		if type(tier) == "table" and type(tier.stats) == "table" then
			-- Leveling-only tags apply below 60 only. Unknown level
			-- includes the tier; we do not invent a level.
			if tier.levelingOnly and type(level) == "number" and level >= 60 then
				-- skip
			elseif tier.special == "dps_then_speed" then
				local dpsDelta = signedDelta("WeaponDps")
				if ranksAsDifferent(dpsDelta) then
					if dpsDelta > 0 then
						note("upgrade", "Weapon DPS", { "WeaponDps" }, nil)
					else
						note("downgrade", "Weapon DPS", nil, { "WeaponDps" })
					end
				end
				local spdDelta = signedDelta("WeaponSpeed")
				if ranksAsDifferent(spdDelta) then
					-- DPS is equal (or already noted); speed differs. The
					-- source does not say whether fast or slow is better,
					-- so do not rank it. Remember the note and continue.
					speedNote = "weapon speed differs (not ranked; the source does not prefer fast or slow)"
				end
			elseif isCapped(tier) then
				-- One capped rating or raw total. Use the first stat.
				-- A second occurrence of the same stat (Hit 8% then 17%)
				-- only counts the window after the previous cap.
				local word = tier.stats[1]
				local unit = (tier.capUnit == "raw") and "raw" or "percent"
				local cap = (unit == "raw") and tier.capValue or tier.capPercent
				local after = (unit == "raw") and tier.afterValue or tier.afterPercent
				local candStat, wornStat = cand[word], eq[word]
				local scale = tonumber(tier.ratingPerPercent)
				if type(scale) ~= "number" or scale == 0 then
					if tier.valueUnit == "percent" then
						scale = 1
					else
						scale = nil
					end
				end
				-- Expertise percent text is stored on Expertise and
				-- compared directly (scale 1). A rating-only line lives
				-- on ExpertiseRating and cannot be converted, so cap
				-- status is unknown and the raw rating is ranked.
				-- Mixed units (percent on one side, rating-only on the
				-- other) cannot be compared: record a Trade-off conflict.
				local mixedUnits = false
				if word == "Expertise" then
					local candUnit, wornUnit
					if cand.Expertise ~= nil then
						candUnit = "percent"
					elseif cand.ExpertiseRating ~= nil then
						candUnit = "rating"
					end
					if eq.Expertise ~= nil then
						wornUnit = "percent"
					elseif eq.ExpertiseRating ~= nil then
						wornUnit = "rating"
					end
					if candUnit and wornUnit and candUnit ~= wornUnit then
						mixedUnits = true
						local label = "Expertise (cap status unknown)"
						if unitConflictExtra == nil then
							unitConflictExtra = "percent and rating cannot be compared"
						end
						note("trade-off", label, nil, nil)
					elseif candUnit == "rating" or wornUnit == "rating" then
						candStat = cand.ExpertiseRating
						wornStat = eq.ExpertiseRating
						scale = nil
					else
						if type(scale) ~= "number" or scale == 0 then
							scale = 1
						end
					end
				end
				if not mixedUnits then
					local current
					if word == "Hit" and unit ~= "raw" then
						current = Verdict.currentCapPercent("Hit", spec, tier.hitKind)
					else
						current = Verdict.currentCapValue(word, spec, unit)
					end
					local delta, status = Verdict.clampedWindowDelta(
						candStat, wornStat, current, cap, after,
						scale, unit)
					if ranksAsDifferent(delta) then
						local label = capLabel(tier, status)
						-- Back to the parser's unit: a percent-unit clamp with a
						-- known scale is percent; otherwise it is already raw.
						local back = (unit ~= "raw" and type(scale) == "number" and scale ~= 0) and scale or 1
						addUsable(word, delta * back)
						if delta > 0 then
							note("upgrade", label, { word }, nil)
						else
							note("downgrade", label, nil, { word })
						end
					end
				end
			else
				-- Ordinary or bundled tier. Collect signed deltas; do not
				-- convert units or invent a combined score.
				local up, down = {}, {}
				for _, word in ipairs(tier.stats) do
					local delta = signedDelta(word)
					if ranksAsDifferent(delta) then
						addUsable(word, delta)
						if delta > 0 then
							up[#up + 1] = word
						else
							down[#down + 1] = word
						end
					end
				end
				if #up > 0 and #down > 0 then
					note("trade-off", tier.name, up, down)
				elseif #up > 0 then
					note("upgrade", tier.name, up, nil)
				elseif #down > 0 then
					note("downgrade", tier.name, nil, down)
				end
			end
		end
	end

	if firstKind == nil then
		-- No ranked tier decided. A two-sided TIEBREAK-ONLY difference still
		-- decides (card t_a4124aed): Armor and Block break a REMAINING tie and
		-- only that, which is why this runs here — where nothing ranked differs —
		-- and nowhere else. It is the SAME named rule the ordinal tail calls, so a
		-- +20/+10 Block tie answers one way in this tree and in upstream's, instead
		-- of "no change" from an order that never ranked the word.
		local tv, tr, tword, tc, te = Verdict.universalTiebreak(cand, eq, order)
		if tv ~= nil then
			local decidedBy = (type(tword) == "string")
				and (tword .. " (" .. tc .. " vs " .. te .. ")") or nil
			return finish(tv, tr, decidedBy, (tv == "UPGRADE") and "upgrade" or "downgrade")
		end
		-- An unranked speed difference is reported
		-- but does not become an upgrade or a downgrade.
		if type(Verdict.tieBreak) == "table"
			and type(Verdict.tieBreak.resolveOrderTie) == "function" then
			local otbKind, otb = Verdict.tieBreak.resolveOrderTie(cand, eq)
			local fv, fr, fd = finish("NOT_UPGRADE",
				Verdict.orderReason(profile, "no change", nil, src, speedNote),
				otbKind, "no change")
			if type(fd) == "table" then fd.tieBreak = otb end
			return fv, fr, fd
		end
		return finish("NOT_UPGRADE",
			Verdict.orderReason(profile, "no change", nil, src, speedNote),
			nil, "no change")
	end

	-- A loss on the first differing ranked tier is a Downgrade, even if
	-- later ranked stats improve.
	if firstKind == "downgrade" then
		return finish("NOT_UPGRADE",
			Verdict.orderReason(profile, "downgrade", firstLabel, src),
			firstLabel, "downgrade")
	end

	-- A first-tier gain with no later ranked loss, and no intra-tier
	-- conflict, is a Pareto Upgrade.
	if firstKind == "upgrade" and #losses == 0 then
		return finish("UPGRADE",
			Verdict.orderReason(profile, "upgrade", firstLabel, src),
			firstLabel, "upgrade")
	end

	-- (fk/verdict-enchant-only-loss, Mightie 2026-11-29) MINOR LOSSES DO NOT
	-- MAKE A TRADE-OFF. The first differing tier is a clean gain; if every
	-- ranked loss sits on the profile's bottom Verdict.MINOR_LOSS_BOTTOM_TIERS
	-- tiers and those losses total no more points than the ranked gains, the
	-- answer is Upgrade and the reason names the forgiven stats. A first-tier
	-- conflict, an Expertise unit conflict, or any loss closer to the top still
	-- falls through to the checks below.
	-- Ranked points gained and lost for the lopsided rule (each word once, at
	-- its first tier, usable part only). `only`: count just the words it names.
	local function rankedPoints(only)
		-- Sums are in whole-number weight units; `n` is the common divisor.
		local up, down, seen, n = 0, 0, {}, 1
		for i, word in ipairs(gains) do
			if not seen[word] then
				seen[word] = true
				local pts, k = Verdict.lopsidedUnits(word,
					math.max(0, math.min(usable[word] or 0, signedDelta(word))), gainTier[i], profile, level)
				up = up + pts
				n = k or n
			end
		end
		seen = {}
		local biggest, biggestPts = nil, -1
		for i, word in ipairs(losses) do
			if not seen[word] and (only == nil or only[word]) then
				seen[word] = true
				local pts, k = Verdict.lopsidedUnits(word,
					math.max(0, math.min(-(usable[word] or 0), -signedDelta(word))), lossTier[i], profile, level)
				down = down + pts
				n = k or n
				if pts > biggestPts then biggest, biggestPts = word, pts end
			end
		end
		return up, down, biggest, n
	end

	local bottom = tonumber(Verdict.MINOR_LOSS_BOTTOM_TIERS) or 0
	if not strict and firstKind == "upgrade" and #losses > 0 and bottom > 0
		and unitConflictExtra == nil and type(firstTier) == "number" then
		-- The bottom slots are the last ACTIVE tiers at this level: a
		-- levelingOnly tier that is inactive at 60 is not one of them, or the
		-- L60 board would keep no bottom slot at all (SHAMAN.resto).
		local minorFrom = Verdict.minorLossFloor(profile, bottom, level)
		if type(minorFrom) ~= "number" then minorFrom = #profile.tiers - bottom + 1 end
		local allMinor = true
		for i = 1, #losses do
			local at = lossTier[i]
			if type(at) ~= "number" or at < minorFrom or at <= firstTier then
				allMinor = false
				break
			end
		end
		if allMinor then
			-- Small: usable points lost on the bottom tiers <= usable points
			-- gained above (capped tiers count only their in-window part).
			-- Per stat, the usable amount never exceeds the item's raw
			-- difference: a stat listed in two cap windows with an unreadable
			-- current value gets the full delta from each window, and must
			-- still count once (Review round 2).
			local function usableGain(word)
				return math.max(0, math.min(usable[word] or 0, signedDelta(word)))
			end
			local function usableLoss(word)
				return math.max(0, math.min(-(usable[word] or 0), -signedDelta(word)))
			end
			local up, down, seen = 0, 0, {}
			for _, word in ipairs(gains) do
				if not seen[word] then
					seen[word] = true
					up = up + Verdict.minorLossPoints(word, usableGain(word))
				end
			end
			seen = {}
			for _, word in ipairs(losses) do
				if not seen[word] then
					seen[word] = true
					down = down + Verdict.minorLossPoints(word, usableLoss(word))
				end
			end
			if down > up then allMinor = false end
		end
		if allMinor then
			local named = {}
			for _, word in ipairs(losses) do named[#named + 1] = playerWord(word) end
			local note = "small loss on low-priority stat (" .. table.concat(named, ", ") .. ")"
			local v, r, d = finish("UPGRADE",
				Verdict.orderReason(profile, "upgrade", firstLabel, src) .. " — " .. note,
				firstLabel, "upgrade")
			if v == "UPGRADE" and type(d) == "table" then
				d.minorLosses = losses
				d.minorNote = note
			end
			return v, r, d
		end
	end

	-- (fk/verdict-enchant-only-loss, Mightie's Resto druid boots and gloves,
	-- 2026-11-29) A LOSS THAT IS ONLY THE OLD ITEM'S ENCHANT does not make a
	-- trade-off. The top changed ranked tier is already a gain here (a first-tier
	-- loss returned Downgrade above, enchant or not). If the worn item's ranked
	-- losses all vanish once its enchant bonus is taken off — i.e. the candidate
	-- item is equal or better on every ranked stat, item for item (the Nov 12
	-- Conservative Pareto rule, applied to the items) — the answer is Upgrade,
	-- and the reason says the old item was ahead only by its enchant (an enchant
	-- can be re-applied; the item's own stats cannot). Same order, same tiers,
	-- unvalued stats still count as 0: the walk below is this function again on
	-- the worn stats minus the enchant.
	local bonus = (not strict and #losses > 0 and type(eqStats) == "table")
		and rawget(wornEnchantBonus, eqStats) or nil
	if bonus ~= nil and unitConflictExtra == nil then
		local base = {}
		for w, v in pairs(eq) do base[w] = v end
		for w, v in pairs(bonus) do
			local left = (tonumber(base[w]) or 0) - v
			if Verdict.ranksAsDifferent(left) then base[w] = left else base[w] = nil end
		end
		local bv, _, bd = Verdict.orderVerdict(cand, base, spec, nil, profile, nil, pool)
		if bv == "UPGRADE" and type(bd) == "table" and type(bd.decidedBy) == "string" then
			local named = {}
			for _, word in ipairs(losses) do named[#named + 1] = playerWord(word) end
			local note = "the old item is ahead only by its enchant ("
				.. table.concat(named, ", ") .. ")"
			local v, r, d = finish("UPGRADE",
				Verdict.orderReason(profile, "upgrade", bd.decidedBy, src) .. " — " .. note,
				bd.decidedBy, "upgrade")
			if v == "UPGRADE" and type(d) == "table" then
				d.enchantOnly = losses
				d.enchantNote = note
			end
			return v, r, d
		end
	end

	-- THE WEAPON RELIEF (Jeremy, Dec 5, 2026 — "Go B, with guardrails";
	-- the Ret report that bought it: in the endgame lists the plain
	-- walk blocked EVERY minor loss under a Weapon DPS decision —
	-- 108 of 108 Ret dungeon/raid cells, a −5 Intellect loss stopping
	-- a +100% weapon — because the minor-loss relief above is gated
	-- `not strict` and the weapon path passes strict). The rule, only
	-- here, only on the weapon path (strict), only when Weapon DPS
	-- itself decides the pair (the first differing tier's sole gain):
	--   (A) a priced loss in a tier STRICTLY BELOW the deciding tier
	--       is forgiven when it is unmeasured (no pool entry) or
	--       within a tenth of its pool — the pool fence's own compare;
	--   (B) when the Weapon DPS gain is 25% or more, a lower-tier
	--       loss past the fence is forgiven too.
	-- Guardrails, as ruled: a loss tied with the deciding tier (same
	-- tier — the walk reads that as an intra-tier conflict, so this
	-- block never even sees it as a clean gain) or above it is never
	-- forgiven; when any other stat decides, this rule does not
	-- exist; and on a tank profile a Stamina, Armor or Defense loss
	-- is never forgiven by either arm (see WEAPON_RELIEF_CARVE above)
	-- — such a loss keeps the pair a Trade-off, and tradeOffAnswer
	-- below names it. Forgiven losses are named in the reason, with
	-- their pool share when measured, in Jeremy's shape: "weapon
	-- +50% outweighs −10 Spell Damage (20% of pool)".
	local reliefForgiven, reliefHeldCarve, reliefPct = nil, nil, nil
	if strict and firstKind == "upgrade" and unitConflictExtra == nil
		and #losses > 0 then
		-- WeaponDps must be the deciding gain: the only word gained
		-- at the first differing tier. Every shipped profile lists
		-- WeaponDps alone in its tier (the dps_then_speed tier notes
		-- it alone too); a bundled deciding gain fails closed.
		local soleDps = true
		for i, w in ipairs(gains) do
			if gainTier[i] == firstTier and w ~= "WeaponDps" then
				soleDps = false
				break
			end
		end
		local wornDps = tonumber(eqPre.WeaponDps) or 0
		local candDps = tonumber(candPre.WeaponDps) or 0
		if soleDps and wornDps > 0 and candDps > wornDps then
			local bigGain = (candDps - wornDps) * 4 >= wornDps
			local tank = weaponReliefTankProfile(spec)
			local forgiven, allForgiven = {}, true
			for i, w in ipairs(losses) do
				local amt = (tonumber(eq[w]) or 0) - (tonumber(cand[w]) or 0)
				local p = (type(pool) == "table") and tonumber(pool[w]) or nil
				local measured = type(p) == "number" and p > 0
				local by = nil
				if lossTier[i] > firstTier then
					if not measured or amt * 10 <= p then
						by = "A"
					elseif bigGain then by = "B" end
				end
				local preCarve = by
				if tank and WEAPON_RELIEF_CARVE[w] and by ~= nil then by = nil end
				if by ~= nil then
					forgiven[#forgiven + 1] = {
						word = w, loss = amt,
						pool = measured and p or nil, by = by,
					}
				else
					allForgiven = false
					-- The carve-out loss that held the pair: the
					-- one the carve-out took back from forgiveness
					-- (a loss neither arm would forgive anyway is
					-- not the carve-out's doing and is not named
					-- for it). Largest share named, first on a
					-- tie — the veto-naming discipline; an
					-- unmeasured loss ranks below any measured one.
					if tank and WEAPON_RELIEF_CARVE[w] and preCarve ~= nil
						and lossTier[i] > firstTier then
						local share = measured and amt / p or -1
						if reliefHeldCarve == nil
							or share > reliefHeldCarve.share then
							reliefHeldCarve = {
								word = w, loss = amt,
								pool = measured and p or nil, share = share,
							}
						end
					end
				end
			end
			if allForgiven then
				reliefForgiven = forgiven
				reliefPct = math.floor((candDps - wornDps) * 100 / wornDps + 0.5)
			end
		end
	end
	if reliefForgiven ~= nil then
		-- The labels sizedTerms would print for these words (a
		-- lone-stat tier's own name, else the order label), so the
		-- reason and the sized segment can never spell the same
		-- stat two ways — the reverse tier's own discipline.
		local function tierLabel(word)
			for _, tier in ipairs(profile.tiers) do
				local stats = type(tier) == "table"
					and type(tier.stats) == "table"
					and tier.stats or {}
				for _, w in ipairs(stats) do
					if w == word then
						if #stats == 1 and type(tier.name) == "string" then
							return tier.name
						end
						return Verdict.orderStatLabel(word)
					end
				end
			end
			return Verdict.orderStatLabel(word)
		end
		local bits = {}
		for _, f in ipairs(reliefForgiven) do
			local bit = TRADE_OFF_MINUS .. string.format("%g", f.loss)
				.. " " .. tierLabel(f.word)
			if f.pool ~= nil then
				bit = bit .. " (" .. poolPct(f.loss, f.pool) .. "% of pool)"
			end
			bits[#bits + 1] = bit
		end
		local note = "weapon +" .. string.format("%d", reliefPct)
			.. "% outweighs " .. table.concat(bits, ", ")
		local v, r, d = finish("UPGRADE",
			Verdict.orderReason(profile, "upgrade", firstLabel, src)
				.. " — " .. note,
			firstLabel, "upgrade")
		if v == "UPGRADE" and type(d) == "table" then
			d.weaponRelief = { dpsPct = reliefPct, forgiven = reliefForgiven }
		end
		return v, r, d
	end

	-- (Mightie, Nov 29: "Still list the lost Agility in the tooltip, it just
	-- doesn't count") The stats STAT_DOMINANCE set aside are left out of every
	-- count above, but the Trade-off text still lists them where they sit on
	-- the list, the same way any other gain or loss shows. No reason text.
	local function shownGainsLosses()
		if forgiven == nil then return gains, losses end
		local firstTierOf = {}
		for i, tier in ipairs(profile.tiers) do
			for _, w in ipairs(type(tier) == "table" and type(tier.stats) == "table" and tier.stats or {}) do
				if firstTierOf[w] == nil then firstTierOf[w] = i end
			end
		end
		local function withWord(words, word)
			local out, placed = {}, false
			local at = firstTierOf[word] or math.huge
			for _, w in ipairs(words) do
				if w == word then placed = true end
				if not placed and (firstTierOf[w] or math.huge) > at then
					out[#out + 1] = word
					placed = true
				end
				out[#out + 1] = w
			end
			if not placed then out[#out + 1] = word end
			return out
		end
		local g, l = gains, losses
		for _, f in ipairs(forgiven) do
			if f.gained then l = withWord(l, f.word) else g = withWord(g, f.word) end
		end
		return g, l
	end

	-- First differing tier is a gain (or an intra-tier conflict) and a
	-- ranked loss exists, or mixed Expertise units could not be compared.
	local function tradeOffAnswer()
		local extra
		if #gains > 0 and #losses > 0 then
			extra = Verdict.tradeOffText(shownGainsLosses())
		else
			extra = unitConflictExtra or "those stats conflict"
		end
		local reason = Verdict.orderReason(profile, "trade-off", firstLabel, src, extra)
		-- The pool fence kept a loss in this walk: say so, naming the
		-- largest blocked loss with its share of its pool (Mightie's
		-- doctrine: the tooltip explains why an item is not an upgrade,
		-- in plain terms — and the veto-naming pass, Dec 3, so the line
		-- can be audited at a glance like the gain fence's).
		if profileFenced ~= nil and #profileFenced > 0 then
			local f = profileFenced[1]
			for i = 2, #profileFenced do
				if (profileFenced[i].loss or 0) > (f.loss or 0) then f = profileFenced[i] end
			end
			reason = reason .. (" — the %s %s you'd give up is %s%% "
				.. "of the %s %s you have, more than a tenth, so the top-stat "
				.. "rule does not forgive it")
				:format(string.format("%g", f.loss or 0), playerWord(f.word),
					poolPct(f.loss or 0, f.pool or 0),
					string.format("%g", f.pool or 0), playerWord(f.word))
		end
		-- The weapon relief's tank carve-out held this pair (see the
		-- relief block above): the loss it took back from forgiveness
		-- is named, with its share when measured, so the line says
		-- why a tank's Stamina, Armor or Defense loss stays a loss
		-- even under a weapon that outgains it (Jeremy, Dec 5, 2026).
		if reliefHeldCarve ~= nil then
			local f = reliefHeldCarve
			local shareText = ""
			if f.pool ~= nil then
				shareText = (" (%s%% of the %s %s you have)")
					:format(poolPct(f.loss, f.pool),
						string.format("%g", f.pool), playerWord(f.word))
			end
			reason = reason .. (" — the %s %s you'd give up%s is never "
				.. "forgiven on a tank profile: the weapon rule does not "
				.. "forgive Stamina, Armor or Defense")
				:format(string.format("%g", f.loss), playerWord(f.word),
					shareText)
		end
		local v, r, d = finish(TRADE_OFF, reason, firstLabel, "trade-off", extra)
		if type(d) == "table" and reliefHeldCarve ~= nil then
			d.weaponReliefHeld = {
				word = reliefHeldCarve.word, loss = reliefHeldCarve.loss,
				pool = reliefHeldCarve.pool,
			}
		end
		return v, r, d
	end

	-- The lopsided-trade rule (see Verdict.LOPSIDED_LOSS_RATIO). This block is
	-- its one place in the walk; Verdict.lopsidedDeferred orders it against
	-- the healer model.
	local ratioP, ratioQ = Verdict.lopsidedRatioParts(Verdict.LOPSIDED_LOSS_RATIO)
	local pointWords = type(Verdict.LOPSIDED_POINT_WORDS) == "table" and Verdict.LOPSIDED_POINT_WORDS or {}
	local gainsComparable = #gains > 0
	for _, word in ipairs(gains) do
		if not pointWords[word] then gainsComparable = false end
	end
	if ratioP ~= nil and firstKind == "upgrade" and gainsComparable and #losses > 0
		and unitConflictExtra == nil and (not strict or Verdict.LOPSIDED_WEAPONS == true) then
		local up, down, biggest, n = rankedPoints(pointWords)
		-- The Trade-off this pair would read. When the lower-armor material
		-- rule already made it Not an upgrade, that answer and its wording
		-- stand: this rule did not change the verdict.
		local tv, tr, td = tradeOffAnswer()
		if tv ~= TRADE_OFF then return tv, tr, td end
		if up > 0 and ratioQ * down >= ratioP * up then
			-- Named after the tier of the biggest loss: that is what sinks it.
			local label = firstLabel
			for _, tier in ipairs(profile.tiers) do
				local hit = false
				for _, w in ipairs(type(tier) == "table" and type(tier.stats) == "table" and tier.stats or {}) do
					if w == biggest then hit = true end
				end
				if hit then
					label = tier.name
					break
				end
			end
			-- Only the stats that were counted: a set-aside stat listed here
			-- would read as part of the "much more". The Trade-off text above
			-- is the one place that lists it.
			local both = Verdict.tradeOffText(gains, losses):gsub("^Trade%-off: ", "")
			local note = "loses much more than it gains (" .. both .. ")"
			mirrorSuppress = true
			local v, r, d = finish("NOT_UPGRADE",
				Verdict.orderReason(profile, "downgrade", label, src) .. " — " .. note,
				label, "downgrade")
			mirrorSuppress = false
			if type(d) == "table" then
				d.lopsided = { gained = up / n, lost = down / n }
				d.lopsidedNote = note
				d.lopsidedTradeOff = { tv, tr, td }
			end
			return v, r, d
		end
	end

	return tradeOffAnswer()
end

function Verdict.weightedTotal(candStats, eqStats, profile)
	local weights = (type(profile) == "table") and profile.w or nil
	if type(weights) ~= "table" then return nil end
	local cand = (type(candStats) == "table") and candStats or {}
	local eq = (type(eqStats) == "table") and eqStats or {}
	local words, seen = {}, {}
	for word in pairs(cand) do
		if not seen[word] then seen[word] = true; words[#words + 1] = word end
	end
	for word in pairs(eq) do
		if not seen[word] then seen[word] = true; words[#words + 1] = word end
	end
	table.sort(words)
	local total, parts, scored, up, down = 0, {}, 0, 0, 0
	for _, word in ipairs(words) do
		local delta = (tonumber(cand[word]) or 0) - (tonumber(eq[word]) or 0)
		if delta ~= 0 then
			local weight = tonumber(weights[word]) or 0
			local contribution = delta * weight
			total = total + contribution
			parts[#parts + 1] = {
				word = word, delta = delta, weight = weight, contribution = contribution,
			}
			if weight ~= 0 then scored = scored + 1 end
			if delta > 0 then up = up + 1 else down = down + 1 end
		end
	end
	return { total = total, parts = parts, scored = scored, up = up, down = down }
end

-- The ranked tiebreakers a profile declares, or nil.
--
-- The list is ORDER, not arithmetic: entries are consulted in the order the
-- profile wrote them, and the first one whose two sides differ decides. This is
-- why a big Armor number cannot outvote a higher-ranked stat, and why the
-- profile is the only place the ranking lives (the research card ranks Armor
-- above Stamina for Ret; swapping them is a one-line change here, not a new
-- weight table).
function Verdict.tiebreakStats(profile)
	local ranked = (type(profile) == "table") and profile.tiebreak or nil
	if type(ranked) ~= "table" or #ranked == 0 then return nil end
	return ranked
end

-- The tiebreaker comparison for one pair under one profile.
--
--   returns nil when the profile declares no tiebreakers, when the parse is not
--   two tables, or when every ranked stat is equal on both sides (nothing to
--   break — the caller keeps the ordinary words);
--   otherwise { stat = <deciding word>, dir = 1|-1,
--               parts = { { word, delta }, ... },   -- NON-ZERO deltas, ranked
--               text = "+64 Armor, +2 Stamina" }    -- candidate - equipped
--
-- A stat absent on one side is a KNOWN absence and weighs in at its full delta,
-- exactly as weightedTotal treats it. The deltas are signed from the candidate's
-- side, so the printed text says which way the tie broke without a second word.
function Verdict.tiebreakTotal(candStats, eqStats, profile)
	local ranked = Verdict.tiebreakStats(profile)
	if ranked == nil then return nil end
	local cand = (type(candStats) == "table") and candStats or {}
	local eq   = (type(eqStats)   == "table") and eqStats   or {}
	local parts, deciding, dir = {}, nil, nil
	for _, word in ipairs(ranked) do
		local delta = (tonumber(cand[word]) or 0) - (tonumber(eq[word]) or 0)
		-- One rule, not a second copy of the comparison (card t_a5de2f16):
		-- the ranked comparator and this tiebreaker must agree about a crumb
		-- smaller than WEIGHT_EPSILON.
		if Verdict.ranksAsDifferent(delta) then
			parts[#parts + 1] = { word = word, delta = delta }
			if deciding == nil then
				deciding = word
				dir = (delta > 0) and 1 or -1
			end
		end
	end
	if deciding == nil then return nil end
	local bits = {}
	for _, p in ipairs(parts) do
		bits[#bits + 1] = Verdict.numText(p.delta) .. " " .. p.word
	end
	return { stat = deciding, dir = dir, parts = parts, text = table.concat(bits, ", ") }
end

-- The stored reason: the number the verdict came from, and the profile it came
-- from, so a wrong profile is visible in the Upgrades tab and in /up diag
-- instead of silent. `kind` adds the words for the two non-obvious outcomes.
function Verdict.weightedReason(w, profile, kind, tiebreakText, profileSource)
	local pname = type(profile) == "table" and profile.name or "no profile"
	-- Existing "[Retribution]" tests stay byte-identical when the source
	-- is absent. "(chosen)" / "(talents)" are appended only when set.
	if profileSource == "chosen" or profileSource == "talents" then
		pname = tostring(pname) .. " (" .. profileSource .. ")"
	end
	local head = "weighted " .. Verdict.numText(w.total)
		.. " [" .. tostring(pname) .. "]"
	if kind == "trade-off" then
		return head .. " — better on some stats, worse on others"
	elseif kind == "no change" then
		return head .. " — equal to what's equipped"
	elseif (kind == "tiebreaker upgrade" or kind == "tiebreaker downgrade")
		and type(tiebreakText) == "string" then
		-- Damage was tied; the flag and the ranked deltas ARE the reason. The
		-- sign of each delta says which side the tie broke for.
		return head .. " — tiebreaker (" .. tiebreakText .. ")"
	end
	return head
end

-- The verdict from the weights. Returns the same (verdict, reason) pair
-- Verdict.evaluate returns, plus a THIRD value — { total, profile } — for a row
-- that wants to render the number, or nil when the outcome did not come from
-- the weights (an unavailable profile, or the armour-material veto below, which
-- is a different reason entirely and must not be dressed as a weighted line).
-- When the ranked tiebreaker decided, that third value also carries
-- { tiebreak = "<signed deltas>", tiebreakDir = 1|-1 } so the renderer can flag
-- the answer without re-deriving it from the reason text.
--
-- `allow` is evaluate's own armour-material veto (a cloth item on a plate wearer
-- is never an upgrade, however the weights add up); a caller outside evaluate
-- passes nil and gets the raw weighted verdict.
function Verdict.weightedVerdict(candStats, eqStats, spec, allow, pool)
	if type(allow) ~= "function" then
		allow = function(verdict, reason) return verdict, reason end
	end
	local profile = Verdict.profileFor(spec)
	if profile == nil then
		-- A named spec with no sourced table must not be guessed as another
		-- pack. The verdict names the spec and stays silent (UNKNOWN).
		local label = type(spec) == "table" and (spec.profileLabel or spec.weightsKey) or nil
		if type(label) == "string" and label ~= "" then
			return "UNKNOWN", "no sourced weights for " .. label .. " yet"
		end
		-- Requirement 5: NO WEIGHTS IS NOT A TRADE-OFF. Fall through to direction
		-- counting and the player gets an amber "your call" for a pair nothing
		-- weighed — the exact silence-with-an-answer this card removes.
		local class = type(spec) == "table" and spec.class or nil
		local role = type(spec) == "table" and spec.role or nil
		return "UNKNOWN", "verdict unavailable: no stat weights for this character (class "
			.. tostring(class or "unknown") .. ", role " .. tostring(role or "unresolved") .. ")"
	end
	-- Order-only packs (Retribution today; other specs later) never invent
	-- a numeric total. They share this entry point so evaluate(), the
	-- tooltip, and the tests stay on one call.
	if Verdict.isOrderProfile(profile) then
		return Verdict.orderVerdict(candStats, eqStats, spec, allow, profile, nil, pool)
	end
	local w = Verdict.weightedTotal(candStats, eqStats, profile)
	if w == nil then
		return "UNKNOWN", "verdict unavailable: the " .. tostring(profile.name)
			.. " profile carries no weights"
	end
	local src = type(spec) == "table" and spec.profileSource or nil
	local pname = profile.name
	if src == "chosen" or src == "talents" then
		pname = tostring(pname) .. " (" .. src .. ")"
	end
	local detail = { total = w.total, profile = pname }
	local eps = Verdict.WEIGHT_EPSILON
	if w.total >= eps then
		local verdict, reason = allow("UPGRADE", Verdict.weightedReason(w, profile, "upgrade", nil, src))
		if verdict ~= "UPGRADE" then return verdict, reason end
		return verdict, reason, detail
	end
	if w.total <= -eps then
		return "NOT_UPGRADE", Verdict.weightedReason(w, profile, "downgrade", nil, src), detail
	end
	-- DAMAGE IS TIED. Only now may the profile's ranked tiebreakers speak (card
	-- t_c4911603): a profile without a `tiebreak` list — every profile but Ret —
	-- falls straight through to the words below, byte-identically to before.
	-- The tier is a flag on the answer, not a second number: the verdict is the
	-- ordinary UPGRADE / NOT_UPGRADE token and the reason says "tiebreaker", so
	-- a survivability gain can never be mistaken for damage.
	local tb = Verdict.tiebreakTotal(candStats, eqStats, profile)
	if tb ~= nil then
		local kind = (tb.dir > 0) and "tiebreaker upgrade" or "tiebreaker downgrade"
		local reason = Verdict.weightedReason(w, profile, kind, tb.text, src)
		detail.tiebreak = tb.text
		detail.tiebreakDir = tb.dir
		if tb.dir > 0 then
			-- The armour-material veto still applies to a tiebreaker upgrade: a
			-- cloth piece on a mail wearer is never an upgrade, however the tie
			-- broke (the same call the damage tier makes).
			local verdict, why = allow("UPGRADE", reason)
			if verdict ~= "UPGRADE" then return verdict, why end
			return verdict, why, detail
		end
		return "NOT_UPGRADE", reason, detail
	end
	if w.up > 0 and w.down > 0 then
		local verdict, reason = allow(TRADE_OFF, Verdict.weightedReason(w, profile, "trade-off", nil, src))
		if verdict ~= TRADE_OFF then return verdict, reason end
		return verdict, reason, detail
	end
	return "NOT_UPGRADE", Verdict.weightedReason(w, profile, "no change", nil, src), detail
end

-- ⚠ TEST INSTRUMENTATION ONLY, exactly like Verdict.LEGACY_ORDER_DECIDES above.
-- `true` restores the pre-card direction count so a fixture can be run through
-- both comparators in one VM and diffed. No shipped path sets it.
Verdict.LEGACY_DOMINANCE_DECIDES = false

-- The tri-state comparator.
--   candidate  — table { canUse = [nil|true|false], line = [raw lines or nil] }
--                (a bag item; an empty slot is the caller's choice to send)
--   equipped   — table { line = [raw lines or nil] }  or nil (empty slot)
--   spec       — table { order = [stat words in priority order], role = [string for display] }
--   returns    — "UPGRADE" | "NOT_UPGRADE" | "UNKNOWN", reason (string)
--
-- Hard gates, in priority order:
--   1. both sides unreadable                          -> UNKNOWN  (nothing to compare)
--   2. candidate unreadable                            -> UNKNOWN  (unreadable candidate)
--   3. client gate false  (canUse == false, explicit)  -> UNKNOWN  (armour/proficiency gate;
--                                                           PRECEDES the empty-slot shortcut)
--   4. client gate absent (canUse == nil, explicit)    -> UNKNOWN  (client could not classify)
--   5. a suppressing line (proc / unknown word / unplaceable) on the CANDIDATE
--                                                          -> UNKNOWN  (preceding BOTH the
--                                                           empty-slot shortcut and the
--                                                           armour tiebreak — AC-E13(a):
--                                                           "in both slot states")
--   6. genuinely empty slot (equipped == nil)          -> UPGRADE  (filling the slot beats
--                                                           having nothing)
--   7. equipped side present but not readable          -> UNKNOWN  (a filled slot whose
--                                                           stats we could not read is NOT an
--                                                           empty slot; no fabricated zeros)
--   8. a suppressing line on the EQUIPPED side         -> UNKNOWN  (suppression, not fabrication)
--   9. dominance over the relevance SET (t_89440dfa): dominant -> UPGRADE |
--                                                  dominated -> NOT_UPGRADE |
--                                                  trade-off -> TRADE_OFF |
--                                                  all-equal -> NOT_UPGRADE.
--      ⚠ SUPERSEDED IN PART (card t_984bc8ac, owner's ruling 2026-10-13): the
--      trade-off arm now FIRST offers the pair to the weighted layer
--      (weightedResolution above), which may resolve it to UPGRADE when the
--      weights clearly favour the candidate. Every other arm is unchanged, and
--      with no weights table the trade-off arm returns exactly what it always
--      did. (The 2026-10-04 "no stat weight anywhere" text that used to sit
--      here is quoted, dated, in the layer's own section.)
--      The role's stat ORDER no longer decides; it words the reason only.
--      Armor/Block keep their ruled two-sided tiebreak wording when they are
--      the only term that moved, and a one-sided term is never a 0 (AC-F).
--
-- Bare line tables (a list of strings, no "line" key) are accepted so a unit
-- can drive the comparator directly. A bare side carries no client gate, so
--  * bare line-list candidate, no canUse (comparator tests) -- the nil-canUse
--    and canUse=false gates above do not apply to it; the real scan path
--    always passes the { canUse = ..., line = ... } form for the candidate.
--   apiBySide — (card t_548f0341, OPTIONAL) { candidate = <API words|nil>,
--               worn = <API words|nil> } as resolved by Verdict.apiStats at the
--               impure edge. Purely additive: read only by parseSide's
--               reconciliation, and nil leaves every branch byte-identical.
-- One side of `apiBySide`, resolved into (word table, unverified-key list).
-- Two shapes cross from the impure edge (card t_548f0341 introduced the read;
-- card t_795eee9e added the key list): the legacy plain words table — the
-- Defect-2 suites and direct test drivers still hand these in — and the
-- wrapper the live edge now ships: { words = <word table>,
-- unmapped = <sorted array of keys|nil> }. Both resolve the same way, so a
-- caller that prints the read (Verdict.statTable) and the verdict (evaluate)
-- never diverge on it. A non-table side is "no data", exactly like a nil side.
apiSideResolve = function(side)
	if type(side) ~= "table" then return nil, nil end
	local words = rawget(side, "words")
	if type(words) == "table" then
		local unmapped = rawget(side, "unmapped")
		return words, (type(unmapped) == "table" and unmapped or nil)
	end
	return side, nil
end

-- ---- Refusal wording (card t_fc11dd1c) --------------------------------------
-- "cannot classify: <line>" is the reason this module gives when a suppression
-- gate stops a pair, and that gate always fires for ONE side. Until this card
-- the string threw that knowledge away, and the owner read the consequence off
-- his first live hover: a Fishing Pole (no enchant of its own) compared against
-- a permanently-enchanted Wolfsbane refused
--
--     cannot classify: Enchanted: Weapon Damage +5
--
-- which points at the item in the player's bag when the unreadable line is on
-- the weapon being WORN. That is not cosmetic: "try another item" and "take the
-- enchant off what you are wearing" are different instructions.
--
-- ONE spelling, ONE place. Every suppression gate that names a line calls this
-- helper — gates 5 and 5a (candidate) and 8 and 8a (equipped) on the armour
-- path, and the two unmapped-key gates on the weapon path — so the two sides
-- cannot drift apart, and a gate added later inherits the wording instead of
-- inventing a sixth dialect.
--
-- The vocabulary is the PLAYER's, not this module's: `candidate`/`worn` are
-- parseSide's internal labels; what the player is looking at is the HOVERED item
-- and the EQUIPPED one. "item" rather than "weapon" because this helper serves
-- both comparators, and a weapon is an item.
local REFUSAL_SIDE_WORD = { candidate = "hovered", worn = "equipped" }
local function cannotClassify(side, line, qualifier)
	local which = REFUSAL_SIDE_WORD[side] or tostring(side)
	local reason = "cannot classify: " .. tostring(line)
	if qualifier ~= nil then
		return "UNKNOWN", reason .. " (" .. qualifier .. "; on the " .. which .. " item)"
	end
	return "UNKNOWN", reason .. " (on the " .. which .. " item)"
end

-- ── THE SCOPED AC-C GATE (Jeremy's ruling, Dec 5, 2026; v0.3.61) ──────
--
-- The unverified-key gates (5a/8a on the armour path, the pair on the
-- weapon path) refused a pair for ANY key in the client's read this
-- module has not verified — and in the shipped build they never fired
-- at all, because ChestAdvisor.apiStatsOf captured apiStats' SECOND
-- return (the named-word set) into the wrapper's `unmapped` field
-- instead of the THIRD (the unverified-key array). The capture is
-- repaired, and the gate is SCOPED, as measured on the item-shaped
-- corpus (2,574 cases, Dec 5, 2026): a key refuses only when the
-- profile in force PRICES the stat the key names — the pair then turns
-- on a number this module cannot verify, and fail-closed is the
-- doctrine. A key naming a stat the profile does not price cannot move
-- the verdict, so the pair is judged on the verified stats and the key
-- is DISCLOSED on the answer instead: "ignored: Fire Resistance, not
-- verified" — the player's spelling, never the raw key.
--
-- The unverified keys the client is attested to return (the Dec 5
-- measurement) and the word each names. ITEM_MOD_ARMOR_SHORT names
-- Armor: mapped to BonusArmor in v0.3.61, UNMAPPED in v0.3.63
-- (Jeremy's ruling, Dec 5, 2026) after the owner's live probe read
-- no such key on a worn two-armor-line item — the mapping was
-- unproven, so the key stands unverified here, refusing only where
-- a profile prices Armor and disclosed as "Armor" everywhere else.
-- A key absent here names no word, prices on no profile, and is
-- disclosed by its raw key — the honest fallback for a key nobody
-- has attested.
local UNVERIFIED_KEY_WORD = {
	ITEM_MOD_ARMOR_SHORT = "Armor",
	RESISTANCE1_NAME = "HolyResistance",
	RESISTANCE2_NAME = "FireResistance",
	RESISTANCE3_NAME = "NatureResistance",
	RESISTANCE4_NAME = "FrostResistance",
	RESISTANCE5_NAME = "ShadowResistance",
	RESISTANCE6_NAME = "ArcaneResistance",
}

-- Partition both sides' unverified keys against the profile in force.
-- Returns: the first PRICED key on the candidate side (or nil), the
-- first priced key on the worn side (or nil), the disclosure suffix
-- for the ignored keys ("" when there are none — candidate side first,
-- each key once, in the player's spelling), and the ignored labels as
-- data for the detail. One definition, spent by evaluate's gates
-- 5a/8a and by both weapon branches, so the gates cannot drift.
local function scopedUnmapped(candUnmapped, wornUnmapped, profile)
	local pricedCand, pricedWorn = nil, nil
	local notes, labels, seen = nil, nil, {}
	local function scan(list, sideIdx)
		if type(list) ~= "table" then return end
		for _, key in ipairs(list) do
			local word = UNVERIFIED_KEY_WORD[key]
			if word ~= nil and ranksWord(profile, word) then
				if sideIdx == 1 and pricedCand == nil then pricedCand = key end
				if sideIdx == 2 and pricedWorn == nil then pricedWorn = key end
			elseif not seen[key] then
				seen[key] = true
				local label = (word ~= nil) and playerWord(word) or tostring(key)
				notes = notes or {}
				labels = labels or {}
				notes[#notes + 1] = "ignored: " .. label .. ", not verified"
				labels[#labels + 1] = label
			end
		end
	end
	scan(candUnmapped, 1)
	scan(wornUnmapped, 2)
	local suffix = ""
	if notes ~= nil then suffix = " (" .. table.concat(notes, "; ") .. ")" end
	return pricedCand, pricedWorn, suffix, labels
end

-- ── CARD t_9d718a77: SILENCE IS NOT "NOTHING THERE" ───────────────────────
-- The equal-damage-per-second claim is a claim ABOUT THE READ: "these two
-- weapons are the same" is only sayable over two tooltips that were both
-- understood. A digit-bearing line the parser could not place is not a line
-- with nothing in it — it is a line nobody read — and a confident "equal" over
-- one of those is the same fail-open shape the Sell Price rule closed (a claim
-- may never rest on a line you did not read).
--
-- This card first shipped that refusal inside the equal branch, in a sentence
-- of its own — cannotClassify carrying a tie qualifier, spelled by a
-- Verdict.unreadEqualReason helper. That helper is GONE (card t_f304a91c, the
-- owner's ruling of 2026-12-01: ONE refusal — honour the client read). The
-- refusal now lives in compareWeapon's non-stat-led branch, where it fires on
-- EVERY melee pair and not only on the tie, reads the client's own stat read
-- exactly as the stat-led branch does, and speaks through cannotClassify
-- itself, side clause and all — the one refusal grammar in this file. What
-- survives of this card here is its gate: Verdict.beyondResolution over the
-- placed words, which the equal branch still asks on the shared parse.

-- ---- A DEFINITE NO is not a CANNOT-JUDGE (card t_8d3af71d) ------------------
-- The client's eligibility answer has two failure shapes, and until this card
-- they were reported as one:
--
--   * `false` — a DECISION the game has already made. This character cannot use
--     the item. That is a cannot-EQUIP: the requirement the item states, no
--     gain (there is none to give), no pretence of a comparison.
--   * nil / the secret sentinel / any non-boolean — an ABSENCE of information.
--     That stays exactly what it was: "eligibility unconfirmed (fail-closed)",
--     naming what was unconfirmed. The doctrine does not move.
--
-- The audit measured the defect on origin/main (ec947b3, fixture S6b): a Rogue
-- 20 holding a "Requires Level 40" item read
--     UNKNOWN — eligibility unconfirmed (fail-closed): client returned false …
-- where the spec's §15 case 6 asks for the requirement with no gain. The player
-- was told the addon did not know something the client had in fact settled.
--
-- WHAT MAY BE NAMED. Only a requirement the ITEM'S OWN LINES state and that the
-- character is demonstrably on the wrong side of — the level line against the
-- player's level, a class list that does not contain the player's class, an
-- armour material above the best this class can wear at this level. Anything
-- else is the generic sentence below: the client said no and we will not invent
-- a reason for it. An ambiguous answer never reaches this function at all —
-- gate 3 only calls it for `false`.
--
-- WHY THE TOKEN STAYS UNKNOWN. The four-token vocabulary is the comparator's
-- contract (the row's `verdict`, the arrow, GearAPI.IsUpgrade/GetGain). A
-- definite no offers no gain and no comparison, so it must answer exactly like
-- every other non-answer to those consumers — nil from GetGain, nil from
-- IsUpgrade, no arrow. Only the WORDS change, which is what the card asks for,
-- and it is why a fifth token would be a wider change for a worse contract.
Verdict.CANNOT_EQUIP = "cannot equip"
local CANNOT_EQUIP_LEAD = Verdict.CANNOT_EQUIP .. " — "

-- The four armour materials, worst to best — the module's ONE ranking
-- (Verdict.ARMOR_RANK, above). This section adds no second table: it compares an
-- item's own material against the best its class can wear (Verdict.bestArmor)
-- and never prices anything.

-- One line, de-coloured (an unmet requirement ships red on this client),
-- trimmed and lower-cased. The ONE normaliser every reader here uses.
local function requirementLine(line)
	if type(line) ~= "string" then return nil end
	local plain = deColour_(line):gsub("^%s+", ""):gsub("%s+$", "")
	if plain == "" then return nil end
	return plain
end

-- "Requires Level 40" -> 40. Anchored to the whole line: a requirement quoted
-- inside a longer sentence is not the item's requirement line.
local function requiredLevelOf(lines)
	if type(lines) ~= "table" then return nil end
	for i = 1, #lines do
		local plain = requirementLine(lines[i])
		if plain then
			local n = plain:lower():match("^requires%s+level%s+(%d+)$")
			if n then
				local level = tonumber(n)
				if level and level > 0 then return level end
			end
		end
	end
	return nil
end

-- "Classes: Priest, Mage" -> <display list>, <lower-cased set>. Both nil when
-- the item states no class restriction. The list is the CLIENT's own words, so
-- the named requirement is the item's, not ours.
local function classListOf(lines)
	if type(lines) ~= "table" then return nil, nil end
	for i = 1, #lines do
		local plain = requirementLine(lines[i])
		if plain then
			local rest = plain:match("^[Cc]lasses%s*:%s*(.+)$")
			if rest then
				local shown, seen, any = {}, {}, false
				for name in rest:gmatch("[^,]+") do
					local w = name:gsub("^%s+", ""):gsub("%s+$", "")
					if w ~= "" then
						any = true
						seen[w:lower()] = true
						shown[#shown + 1] = w
					end
				end
				if any then return table.concat(shown, ", "), seen end
				return nil, nil
			end
		end
	end
	return nil, nil
end

--- The reason for a DEFINITE ineligibility: the requirement the item states,
--- with no gain. Always prefixed with Verdict.CANNOT_EQUIP, which is the family
--- marker the tooltip surface keys on (ChestAdvisor.lua's cannotEquipTail).
---
--- Grounded facts first (level, then the class list the item carries, then the
--- material the class cannot wear); the generic sentence when the item states no
--- requirement we can check. It never returns a refusal word — "unconfirmed" is
--- the other family's word and the two must not merge. A race restriction is NOT
--- named: this module is handed no race read, and a race line we cannot check
--- against the character would be a guess wearing the item's words.
function Verdict.cannotEquipReason(lines, spec)
	local s = type(spec) == "table" and spec or {}
	local playerLevel = type(s.level) == "number" and s.level or nil

	local level = requiredLevelOf(lines)
	if level ~= nil and playerLevel ~= nil and playerLevel < level then
		return CANNOT_EQUIP_LEAD .. "requires level " .. tostring(level)
	end

	local classText, classSet = classListOf(lines)
	if classText ~= nil and type(s.classDisplay) == "string" then
		local mine = s.classDisplay:gsub("^%s+", ""):gsub("%s+$", ""):lower()
		if mine ~= "" and classSet[mine] ~= true then
			return CANNOT_EQUIP_LEAD .. classText .. " only"
		end
	end

	local material = Verdict.tooltipArmorMaterial(lines)
	if material ~= nil and type(s.class) == "string" and playerLevel ~= nil then
		local best = Verdict.bestArmor(s.class, playerLevel)
		local rank = Verdict.ARMOR_RANK or {}
		if type(best) == "string"
			and (rank[material] or 0) > (rank[best] or 0) then
			return CANNOT_EQUIP_LEAD .. "requires " .. material
		end
	end

	return CANNOT_EQUIP_LEAD .. "this character cannot use it"
end

--- The LEVEL member of the cannot-equip family, as a number: the required
--- level when that is the requirement cannotEquipReason names for this
--- pair, else nil. The level branch is checked FIRST in the phraser, so
--- the two can never disagree about which member fired. The Blocked kind
--- (Jeremy, Dec 5, 2026) keys on this: a level the character has not
--- reached is a KNOWN bar, not missing data, so the row is Blocked rather
--- than Can't judge. The class and material members stay Can't judge —
--- only the level member is named here.
function Verdict.cannotEquipLevel(lines, spec)
	local s = type(spec) == "table" and spec or {}
	local playerLevel = type(s.level) == "number" and s.level or nil
	local level = requiredLevelOf(lines)
	if level ~= nil and playerLevel ~= nil and playerLevel < level then
		return level
	end
	return nil
end

-- `slotWord` (card t_d88b7f28, item 3) is OPTIONAL and is the display word for
-- the worn slot this pair is judged in ("chest", "legs", "finger"). It is used by
-- ONE branch — the empty-slot shortcut, gate 6 — so that the reason names the
-- slot the player is actually looking at. It is a plain word and not a slot
-- table on purpose: ChestAdvisor's SLOT_WORD (which agrees with WoWAI's
-- EQUIP_SLOT and StatForge's SLOT_NAMES) stays the ONLY slot vocabulary, and a
-- caller that cannot name its slot passes nothing rather than inventing one.
-- ---- Step 3 C7 (card t_8e171c28): THE SEAM ----------------------------------
--
-- WHAT THIS IS. The one place the arbitration layer may speak: it narrows
-- exactly one of the comparator's outcomes — TRADE_OFF — and only when the
-- caller supplied the character's own totals.
--
-- WHERE IT SITS, and how that moved. The scoping doc (§2.1) cut this seam at
-- `weightedResolution`'s decline, in an `outcome == "trade-off"` arm that no
-- longer exists: card t_3319dc9d (C1) replaced that layer with
-- `Verdict.rankedVerdict`, and the shipped path reaches the trade-off wording
-- through `state == "trade_off"`. The INTENT is identical and is what this hook
-- preserves — the cascade has its say first, the arbitration is consulted
-- second, the trade-off wording is the fall-through — so the seam lives at that
-- one point in `Verdict.evaluate` (search TRADE_OFF_SEAM).
--
-- THE CONTRACT, in three parts:
--   1. `totals` is an ARGUMENT, never a read. This module stays pure (see the
--      module header): the impure edge is ChestAdvisor.lua's snapshot, handed
--      down the path `apiBySide` already travels.
--   2. A nil from the judge changes NOTHING — absent module, no judge, a raise,
--      or a refusal all return nil here and the caller falls through to the
--      bytes the player sees today. Asserted against a pre-card tree by
--      t_8e171c28-nonvacuity.js, not claimed.
--   3. The ARMOUR-MATERIAL trade-off is not served (§1.3). Those pairs reach
--      TRADE_OFF through the `allow()` softening, which runs AFTER this hook —
--      so a material pair cannot be overturned by the model, and if the model
--      DID answer, `allow` would soften its answer by the same rule.
--
-- THE TOKENS. The judge's SIDEGRADE ("inside the band") maps to this module's
-- TRADE_OFF token, not to a fifth token: every consumer of the four-token
-- vocabulary (the arrow, the chip, GearAPI.IsUpgrade/GetGain, the row's own
-- `verdict`) then agrees without a second switch. The player-facing word
-- "Sidegrade" is a RENDERED word (ChestAdvisor.lua's TOOLTIP_UI), exactly as
-- UPGRADE renders as "Upgrade".
local ARBITRATION_STATE_TOKEN = {
	UPGRADE     = "UPGRADE",
	NOT_UPGRADE = "NOT_UPGRADE",
	SIDEGRADE   = "TRADE_OFF",
}
Verdict.ARBITRATION_STATE_TOKEN = ARBITRATION_STATE_TOKEN

-- The buff warning the doc's §3 names, verbatim. Appended by `Verdict.arbitrate`
-- (one place) so every surface that reads the reason carries it. No number: it
-- is a statement about the reading, not a finding about the pair.
Verdict.BUFF_WARNING = "judged with buffs on — a buff can fake a cap and inflate a pool"

--- The arbitration's answer for a trade-off pair, or nil.
---
--- Returns (token, reason, detail): token is UPGRADE / NOT_UPGRADE / TRADE_OFF,
--- nil when the layer has no opinion. `detail` is the judge's own table
--- (state, driving, margin, band, context, confidence, bandSource, binding,
--- survival, flip, buffed, lowWhy, byContext) — data for the surface, never a
--- second decision.
---
--- A DECLINE is (nil, why, { declined = true, why = <the refusal>, cause = <key> })
--- (card t_eff0caec). The model was ASKED and turned the pair away; its sentence and
--- its stable cause key are returned instead of deleted, so the surface can say which
--- judgement did not happen. `cause` is a machine key, never prose the renderer
--- matches on. Silent nil stays for the absences that are not answers: no totals, an
--- absent module, a raise, a state this table cannot map.
---
--- `Arbitration` is resolved at CALL time through the global (the toc loads
--- Verdict.lua before it, and the fengari VMs load the two separately). A
--- module that is absent, has no judge, or raises is SILENCE: this function
--- must never be able to change a row by failing.
--
--- SURVIVAL (§4.4) is applied HERE, not in the renderer, because it is a
--- decision: survival is its own axis, it may decide ONLY when the throughput
--- model lands inside the band, and when it does the reason line says so. The
--- model itself never sets `decides` — its survival block is data — so the gate
--- has exactly one owner and a decisive throughput answer can never be
--- overridden by hit points. A pair that ties on survival as well keeps the
--- model's own sentence ("under the band either way — pick the one you like"),
--- which is the tie the doc asks for.
local TIE_SENTENCE = "under the band either way — pick the one you like."
local SURVIVAL_SENTENCE = {
	candidate = "under the band on throughput — survival decides for the hovered item,"
		.. " which keeps you standing.",
	equipped = "under the band on throughput — survival decides for the equipped item,"
		.. " which keeps you standing.",
}

--- "candidate" | "equipped" | nil, from the model's survival block.
---
--- A survival call needs BOTH axes pointing the same way. More health with worse
--- mitigation (the crossing case) is a genuine tie, and a tie is never invented
--- into a winner: the player gets the model's "pick the one you like" instead.
local function survivalVerdict(s)
	if type(s) ~= "table" then return nil end
	local hp, mit = tonumber(s.dHP), tonumber(s.dMitigation)
	if hp == nil or mit == nil then return nil end
	if hp >= 0 and mit >= 0 and (hp > 0 or mit > 0) then return "candidate" end
	if hp <= 0 and mit <= 0 and (hp < 0 or mit < 0) then return "equipped" end
	return nil
end

-- HEALER v1 COMBINED-LINE STRIP. The parser lands "damage and healing ... by
-- up to N" as Healing N AND SpellDamage N, and a 1/3 split as Healing 3N +
-- SpellDamage N. Arbitration.judge reads a moving SpellDamage as a stat it does
-- not price and declines the pair — so every combined-spell-line healer item
-- went unjudged. The SpellDamage half of a combined line is the same budget as
-- the Healing half, so strip it where it does not EXCEED the side's own Healing.
-- Arbitration.lua stays pristine in the COPY lane; a pure or excess-SpellDamage
-- line keeps moving and keeps declining, which is the honest answer for a stat
-- the healer model genuinely does not price.
function Verdict.stripCombinedSpellDamage(stats)
	if type(stats) ~= "table" then return stats end
	local sd = tonumber(stats.SpellDamage)
	if sd == nil then return stats end
	local heal = tonumber(stats.Healing) or 0
	if sd > heal then return stats end
	local out = {}
	for k, v in pairs(stats) do out[k] = v end
	out.SpellDamage = nil
	return out
end

function Verdict.arbitrate(candStats, eqStats, spec, totals)
	if type(totals) ~= "table" then return nil end
	local A = rawget(_G, "Arbitration")
	if type(A) ~= "table" or type(A.judge) ~= "function" then return nil end
	-- (fk/healer-spellpower-fold) The model prices Healing (its BonusHealing
	-- term). For a healer, a Spell Power line heals by the same amount, so the
	-- model sees it as Healing instead of refusing the pair as "moves
	-- SpellPower". Only for a healer: a caster's Spell Power is damage, and the
	-- model keeps refusing it there (Review on 16cc41e).
	if Verdict.spellPowerHealsFor(spec) then
		candStats = Verdict.foldSpellPowerIntoHealing(candStats)
		eqStats = Verdict.foldSpellPowerIntoHealing(eqStats)
		-- ... and the same reasoning one step further: a combined spell line's
		-- SpellDamage half is that same budget, not an unpriced extra.
		candStats = Verdict.stripCombinedSpellDamage(candStats)
		eqStats = Verdict.stripCombinedSpellDamage(eqStats)
	end
	local ok, v, why, cause = pcall(A.judge, candStats, eqStats, spec, totals)
	if not ok then return nil end
	if type(v) ~= "table" then
		-- THE DECLINE, DISCLOSED (card t_eff0caec). The judge answers `nil, why, cause`
		-- when the model has no opinion; before this card the why was dropped on the
		-- floor here and the player could not tell "no opinion" from "never called".
		-- The refusal rides out in the detail slot the callers already pass through,
		-- marked `declined = true` so nothing can read it as a judgement. THE VERDICT
		-- WORD DOES NOT MOVE: this is a disclosure, and the caller keeps its own token.
		-- A raise, an absent module or an unmappable state stay plain silence — those are
		-- failures of the layer, not answers of the model, and a sentence about them
		-- would be this module guessing.
		if type(why) ~= "string" or why == "" then return nil end
		return nil, why, { declined = true, why = why, cause = cause }
	end
	local token = ARBITRATION_STATE_TOKEN[v.state]
	if token == nil then return nil end
	local reason = type(v.reason) == "string" and v.reason or ""
	-- §4.4, in ONE place: the survival axis may only speak inside the band.
	if v.state == "SIDEGRADE" then
		local sv = survivalVerdict(v.survival)
		if sv ~= nil then
			local pos = reason:find(TIE_SENTENCE, 1, true)
			if pos ~= nil then
				-- Wonder audit A-9: the field is assigned ONLY here, with
				-- the anchor found. It used to be assigned before the
				-- search, so a reworded tie sentence left the detail
				-- claiming a survival winner the reason never made — and
				-- the tooltip's survival line reads the field on its own.
				v.survivalVerdict = sv
				reason = reason:sub(1, pos - 1) .. SURVIVAL_SENTENCE[sv]
					.. reason:sub(pos + #TIE_SENTENCE)
			end
			-- No anchor found means the model reworded its tie sentence. Then
			-- NO survival claim is made at all (the reason and the survival
			-- line would otherwise contradict each other) — the battery pins
			-- the anchor so the reword is caught in CI, not in a hover.
		end
	end
	if v.buffed == true then
		reason = reason .. " " .. Verdict.BUFF_WARNING .. "."
	end
	return token, reason, v
end

Verdict.models = Verdict.models or {}
function Verdict.registerModel(model)
	if type(model) ~= "table" or type(model.judge) ~= "function" then return false end
	for i, existing in ipairs(Verdict.models) do
		if existing == model or (type(model.name) == "string" and existing.name == model.name) then
			Verdict.models[i] = model
			return true
		end
	end
	Verdict.models[#Verdict.models + 1] = model
	return true
end

local HEALER_V2_FALLBACK_CAUSE = {
	moves_unpriced = true,
	no_spell = true,
	no_spell_cost = true,
	no_spell_cast_time = true,
	no_spell_measurement = true,
	no_spell_base = true,
}

function Verdict.arbitrateModel(candStats, eqStats, spec, totals)
	if type(totals) ~= "table" or type(Verdict.models) ~= "table" then return nil end
	for _, model in ipairs(Verdict.models) do
		if type(model) == "table" and model.ENABLED == true
			and type(model.applies) == "function" and type(model.judge) == "function" then
			local okA, applies = pcall(model.applies, spec)
			if okA and applies == true then
				local okJ, res = pcall(model.judge, candStats, eqStats, spec, totals)
				if not okJ or type(res) ~= "table" then return nil end
				local token = ARBITRATION_STATE_TOKEN[res.state]
				if token == nil then return nil end
				local reason = type(res.reason) == "string" and res.reason or ""
				if res.buffed == true then
					reason = reason .. " " .. Verdict.BUFF_WARNING .. "."
				end
				return token, reason, res
			end
		end
	end
	return nil
end

-- THE UPGRADE VETO (audit 2026-12-15, Fix 2). A model opts in with
-- model.VETO_UPGRADE = true (Tank first). VETO ONLY: it may DEMOTE an
-- order-walk Upgrade to Trade-off; it can never promote. It answers only
-- when it priced EVERY word the pair moves — judge declines on an unpriced
-- word (moves_unpriced) and then there is no vote — and only with a
-- decisive result (judge's NOT_UPGRADE already means |margin| > band and
-- > FLOOR; SIDEGRADE and UPGRADE return nothing here).
-- SCOPE: this veto runs only in Verdict.evaluate's armour path. The weapon
-- seam (the healer weapon rule further down this file) is NOT covered —
-- weapons are out of scope for Fix 2 and still read as the weapon seam
-- decides.
function Verdict.modelVetoUpgrade(candStats, eqStats, spec, totals)
	if type(totals) ~= "table" or type(Verdict.models) ~= "table" then return nil end
	for _, model in ipairs(Verdict.models) do
		if type(model) == "table" and model.ENABLED == true
			and model.VETO_UPGRADE == true
			and type(model.applies) == "function" and type(model.judge) == "function" then
			local okA, applies = pcall(model.applies, spec)
			if okA and applies == true then
				local okJ, res = pcall(model.judge, candStats, eqStats, spec, totals)
				if okJ and type(res) == "table" and res.state == "NOT_UPGRADE" then
					return "NOT_UPGRADE", res.reason, res
				end
			end
		end
	end
	return nil
end

function Verdict.evaluate(candidate, equipped, spec, apiBySide, slotWord, totals)
	local function norm(side)
		-- Returns: explicit (bool), canUse (nil|true|false), lines (nil|table)
		-- Three distinct shapes:
		--   nil                       -> no side at all
		--   { "+8 Agility", ... }      -> bare line list (comparator tests)
		--   { canUse = ..., line = L } -> wrapper; L may be nil (slot empty or
		--                                a failed tooltip read), a table, or a
		--                                string. Distinguishing the second from
		--                                the first: the first entry of a bare
		--                                list is a string, a wrapper has no
		--                                string key in it (a table or nothing).
		if side == nil or type(side) ~= "table" then return false, nil, nil end
		local line = rawget(side, "line")
		if type(line) == "table" then
			return true, rawget(side, "canUse"), line
		end
		local _, first = next(side)
		if type(first) == "string" then
			-- A real line list.
			return false, nil, side
		end
		-- A wrapper with a non-table line. nil line == "nothing to read here"
		-- (slot empty, or the tooltip read failed) -- the caller knows which;
		-- the verdict logic does not, and it must not invent zeros.
		return true, rawget(side, "canUse"), nil
	end
	local candExplicit, candCanUse, candLines = norm(candidate)
	local _, _, eqLines = norm(equipped)
	local spec_ = spec or { order = {} }
	local order = spec_.order or {}

	local function isReadable(lines)
		-- A line list is usable only if it is a NON-EMPTY table. nil, {},
		-- and "" all read as "no data" — and no-data must not be a zero.
		return type(lines) == "table" and #lines > 0
	end

	-- Parse both sides up-front. Unknown words and unplaceable lines are
	-- captured, not dropped (B2). The `side` argument (t_ea70928d): the
	-- enchant bonus folds additively into the WORN side's stats; the
	-- CANDIDATE side still drops it (unchanged AC-C behaviour). Without
	-- these labels the worn fold is unreachable dead code — the defect
	-- this card exists for.
	local api = type(apiBySide) == "table" and apiBySide or nil
	local _, candUnmapped = apiSideResolve(api and rawget(api, "candidate"))
	local _, wornUnmapped = apiSideResolve(api and rawget(api, "worn"))
	-- The scoped AC-C partition (see scopedUnmapped): a priced key
	-- refuses at gates 5a/8a below; an unpriced key is disclosed on the
	-- judged answer through withIgnored. The profile is the one in
	-- force for this spec — the same resolution the comparator itself
	-- prices by.
	local pricedCandKey, pricedWornKey, ignoredSuffix, ignoredLabels =
		scopedUnmapped(candUnmapped, wornUnmapped, Verdict.profileFor(spec_))
	-- Phase 2B: the pair's plan, assigned below once pairStatTables has run.
	-- withIgnored reads it as an upvalue so EVERY judged return path attaches
	-- the set-bonus disclosure and the tipped clause, not just the tail.
	local setPlan = nil
	local function withIgnored(v, r, d)
		if ignoredSuffix ~= "" and v ~= "UNKNOWN" then
			r = tostring(r or "") .. ignoredSuffix
			if type(d) == "table" then d.unverifiedIgnored = ignoredLabels end
		end
		if type(d) == "table" and type(d.tieBreak) == "table"
			and type(d.tieBreak.basis) == "table" and d.tieBreak.basis.axisLabel == "order"
			and not setBonusAblating then
			local function enrName(lines, fallback)
				if type(lines) == "table" and type(lines[1]) == "string" then
					local n = deColour_(lines[1]):gsub("^%s+", ""):gsub("%s+$", "")
					if n ~= "" then return n end
				end
				return fallback
			end
			local cn = enrName(candLines, "candidate")
			local wn = enrName(eqLines, "equipped item")
			local tb = d.tieBreak
			if tb.winner == "candidate" then
				if tb.winnerItem == "candidate" then tb.winnerItem = cn end
				if tb.loserItem == "equipped item" then tb.loserItem = wn end
			else
				if tb.winnerItem == "equipped item" then tb.winnerItem = wn end
				if tb.loserItem == "candidate" then tb.loserItem = cn end
			end
		end
		if setPlan ~= nil and not setBonusAblating
			and v ~= "UNKNOWN" and v ~= "BLOCKED" then
			local record = Verdict.setBonusRecord(setPlan)
			if record ~= nil then
				-- Tipped check: the same ablation shape poolFloorAttribution
				-- uses — the verdict WITH the delta against the verdict
				-- WITHOUT it (pairStatTables' noSetFold arm). One extra
				-- evaluate, only when a priced tier actually crossed; the
				-- guard above keeps the re-run from recursing.
				local baseVerdict = nil
				setBonusAblating = true
				local ok, bv = pcall(Verdict.evaluate, candidate, equipped, spec,
					apiBySide, slotWord, totals)
				setBonusAblating = false
				if ok then baseVerdict = bv end
				record.tipped = (baseVerdict ~= nil and baseVerdict ~= v)
				record.baseVerdict = baseVerdict
				if type(d) ~= "table" then d = {} end
				d.setBonus = record
				local clause = Verdict.setBonusClause(record)
				if clause ~= "" then r = tostring(r or "") .. clause end
			end
		end
		return v, r, d
	end
	local candStats, eqStats, plan, candProc, candUnknown, eqProc, eqUnknown =
		Verdict.pairStatTables(candLines, eqLines, apiBySide, setBonusAblating)
	setPlan = plan

	-- Gate (1) — nothing on either side to compare.
	if not isReadable(candLines) and not isReadable(eqLines) then
		return "UNKNOWN", "no stats on either side to compare"
	end

	-- Gate (2) — the candidate's tooltip could not be read. We cannot claim
	--     an upgrade for an item we have not read, and a nil candidate side
	--     through the comparator would fabricate zeros. Either way: UNKNOWN.
	if not isReadable(candLines) then
		return "UNKNOWN", "the candidate's stats could not be read; cannot judge"
	end

	-- Gate (3) — hard eligibility, FAIL CLOSED (blocker A, t_b9c4291e).
	--     Only a definitive `true` from C_PlayerInfo.CanUseItem may proceed
	--     to the stat comparison. A nil, false, secret-sentinel, or any
	--     other non-boolean return returns UNKNOWN whether the chest slot is
	--     empty or filled.
	--     This single gate precedes the empty-slot shortcut and the
	--     occupied-slot comparator alike: a strictly-better candidate must
	--     not read UPGRADE on uncertain eligibility. The previous gate
	--     fired only on `== false`; the "nil does not block" note let a
	--     nil fall through to the comparator, which could read UPGRADE on
	--     an occupied slot. issecretvalue (where the client provides it)
	--     tells us whether a specific value is the client's sentinel form,
	--     so the reason can be honest rather than a guess; the `~= true`
	--     check covers nil / false / secret / non-boolean uniformly.
	--     If issecretvalue is missing (older client), we skip it and let
	--     the `~= true` branch describe the reason with the value's type
	--     — normal boolean behavior, no false secret claim.
	--
	--     CARD t_8d3af71d: the gate answers UNKNOWN either way, but the TWO
	--     KINDS of "not true" are no longer reported as one. A plain `false`
	--     is the client's DECISION — this character cannot use the item — and
	--     reads the requirement with no gain (Verdict.cannotEquipReason). Every
	--     other shape is an ABSENCE of information and keeps the fail-closed
	--     "eligibility unconfirmed" wording, byte for byte. The secret check
	--     comes FIRST: a secret value that compares equal to `false` is not a
	--     decision we are allowed to read, so it stays unconfirmed.
	--     (Dec 5, 2026: one member of the DECISION family is promoted out of
	--     UNKNOWN below — a level requirement the character has not reached
	--     answers BLOCKED, a known bar rather than a refusal to judge. The
	--     absence shapes are untouched.)
	if candExplicit and candCanUse ~= true then
		if type(issecretvalue) == "function" and issecretvalue(candCanUse) then
			return "UNKNOWN", "eligibility unconfirmed (fail-closed): client returned the secret-value sentinel"
				.. " — the client did not affirmatively confirm this character can use this item"
		elseif candCanUse == false then
			-- A definite no: not a cannot-judge. The LEVEL member of the
			-- family is stronger still (Jeremy, Dec 5, 2026): a known bar
			-- the character simply has not reached is Blocked, the same
			-- kind the two-hander gate answers — judged, with the cause
			-- named. The stored reason stays the family's own sentence;
			-- the display surface translates it.
			if Verdict.cannotEquipLevel(candLines, spec_) ~= nil then
				return "BLOCKED", Verdict.cannotEquipReason(candLines, spec_)
			end
			return "UNKNOWN", Verdict.cannotEquipReason(candLines, spec_)
		end
		local detail
		if candCanUse == nil then
			detail = "client returned nil (Could Not Classify)"
		else
			detail = "client returned a non-boolean value of type " .. type(candCanUse)
		end
		return "UNKNOWN", "eligibility unconfirmed (fail-closed): " .. detail
		.. " — the client did not affirmatively confirm this character can use this item"
	end

	-- Gate (4) — a set-bonus tier this swap CROSSES that cannot be priced
	--     (Phase 2B, the owner-ruled Option A). setBlockPlan prices every
	--     crossing tier; a proc / activated sentence / unplaceable body is
	--     the "effect" bucket and fails the pair closed HERE, naming the
	--     exact crossing tier line (not the header, and not whichever line
	--     happened to sit first in the tooltip). A priced tier is folded into
	--     the side it lands on and a named-not-priced one is disclosed in the
	--     partial-read note — neither reaches this gate. Placement is gate
	--     3's own: after eligibility, before the suppression gates, so it is
	--     the same answer in both slot states.
	if plan ~= nil and plan.blockingTier ~= nil then
		local bt = plan.blockingTier
		return cannotClassify(bt.side or "candidate", bt.line,
			"a set bonus tier this addon cannot price")
	end

	-- Gate (5a) — the client's own stat read for the CANDIDATE returns a key
	--     this module has not verified (card t_795eee9e, AC-C): the item
	--     carries a stat the comparison cannot classify. House doctrine
	--     (module line 20) — never a fabricated 0, never a silent drop — so
	--     the answer is UNKNOWN, naming the key the client itself returned,
	--     not a decision on the subset of stats it does know. Runs before
	--     the empty-slot shortcut (gate 6) and the gate-5 text suppress
	--     alike: an unclassified stat on the candidate wins in both slot
	--     states, the same AC-E13(a) placement gate 5 itself has.
	--     SCOPED (v0.3.61): the refusal fires only for a key naming a
	--     stat the profile in force prices (see scopedUnmapped); a key
	--     the profile does not price is disclosed on the answer instead.
	if pricedCandKey ~= nil then
		return cannotClassify("candidate", pricedCandKey,
			"a client stat key this addon has not verified")
	end

	-- Gate (5) — a suppressing line on the CANDIDATE: a proc line
	--     ("Equip: +5 Crit"), an out-of-vocabulary word ("Haste"), or a
	--     line the parser could not place at all ("+15 Frost Resist").
	--     Runs BEFORE the empty-slot shortcut (gate 6) — AC-E13(a): the
	--     suppress must win "in both slot states" — and before the armour
	--     tiebreak (gate 9), so a strictly-higher-armour item carrying an
	--     unclassifiable line can never read UPGRADE off the armour term.
	--     (The §4.1a placement ruling: armour is reachable only on the
	--     comparator's `equal` fall-through, after every suppression gate.)
	if candProc ~= nil or candUnknown ~= nil then
		local which = candProc or candUnknown
		return cannotClassify("candidate", which)
	end

	-- Gate (5b) — a mapped word whose unit is UNCONFIRMED, on the
	--     CANDIDATE (card t_e2603a9c, item 1 — the owner's OPTION 3 ruling):
	--     the word closes the pair only when its unit is on the ruled
	--     UNCONFIRMED_UNITS list (Dodge and Parry by PRESENCE, the rule still
	--     live); a zero or missing weight is worth 0 since card C1 and does
	--     not close it. The difference-only set that gate 8c reads is EMPTY
	--     since card t_9d3273cb retired its last two words, so every word
	--     reaching this gate now either prices or closes right here. Hit and
	--     Crit left the list on card t_ea404bae and are priced like any other
	--     word. Without this gate the pair would be decided on the priced
	--     words alone, the unpriced stat silently dropped.
	--     (The card's repro: +5 Agility against a worn +3 Agility, +1% crit,
	--     answered UPGRADE on the Agility half. That is what it answers again
	--     since card t_ea404bae retired Crit from the list with its unit
	--     measured — and the reason it is acceptable is written on that card's
	--     HONESTY REQUIREMENT: on this pair the crit is a PASSENGER on the
	--     dominance walk, not a deciding term, until card t_da23ec75 makes
	--     hit/crit terms of the dominance proof. "It decides" and "the crit
	--     decided it" are different claims and only the first one is true
	--     here.) The answer is UNKNOWN, the word in the module's
	--     own vocabulary, never the client key the read came from. Runs after
	--     the gate-5 suppress (a line the pair cannot even classify wins that
	--     reason) and before the empty-slot shortcut (gate 6) — the same
	--     AC-E13(a) placement as gates 5a/5: a stat the spec does not price
	--     cannot be waved in to fill a slot.
	-- specWeights is not read by the gate (card C1); it is resolved here
	-- because the dominance proof below takes its terms from it (proofTerms).
	local specWeights =
		Verdict.weightsFor(spec_.class, spec_.role, spec_.clientRole)
	local candUnpriced = Verdict.unpricedWord(candStats)
	if candUnpriced ~= nil then
		return "UNKNOWN", Verdict.unpricedWordReason(candUnpriced)
	end

	-- Gate (6) — genuinely empty slot (the caller sent nil).
	--     Only reachable when candCanUse == true (gate 3 above already
	--     failed every other case) and the candidate carries no suppress
	--     (gate 5 above).
	-- Lower armor is a SOFT cost against the WORN item, never a veto (owner
	-- ruling 2026-11-03 — card t_c1b7f815; the rule used to compare the
	-- candidate against the class's best and hard-blocked upgrades the player
	-- could actually wear). A worn material ranked above the candidate still
	-- turns a TRADE_OFF into NOT_UPGRADE. An UPGRADE is no longer softened
	-- (Mightie 2026-11-29, Featherbead Bracers): armor type, like armor value,
	-- does not block a ranked role-stat gain. Softening that Upgrade to
	-- Trade-off used to hand the pair to the healer model, which then printed
	-- Sidegrade because a small Intellect gain sits under the 1% floor in a
	-- 12-second leveling fight. `emptySlot` short-circuits the rule where
	-- nothing is worn.
	-- Unknown lines have already returned, so this does not hide a stat we
	-- failed to read, and an unreadable WORN material falls through unchanged.
	-- The slot the reason names (card t_d88b7f28, item 3): the word the caller
	-- supplied, or — for a caller that has no slot identity to give — a phrase
	-- true of every slot. The reason used to be the constant "no chest equipped;
	-- this item would fill the slot" for every row, head to ring, and each
	-- display caller had to string-match that sentence and rewrite it. One such
	-- rewrite still exists in the git history of ChestAdvisor.lua; this is the
	-- contract that replaces it.
	local slotName = nil
	if type(slotWord) == "string" and slotWord:match("%S") ~= nil then
		slotName = slotWord
	end
	local function allow(verdict, reason, emptySlot)
		if verdict ~= "UPGRADE" and verdict ~= TRADE_OFF then
			return verdict, reason
		end
		if emptySlot then return verdict, reason end
		local why = Verdict.lowerArmorReason(candLines, eqLines)
		if why ~= nil then
			-- (fk/verdict-material-upgrade, Mightie 2026-11-29, Featherbead
			-- Bracers) A ranked-stat Upgrade is not softened by a worse armor
			-- material. Armor type, like armor value, only breaks a tie: it
			-- must not turn a clean Intellect win into a Trade-off that the
			-- healer model then reads as a Sidegrade (a 12-second leveling
			-- fight leaves +3 Int under the 1% floor). A genuine Trade-off
			-- on a worse material still becomes Not-an-upgrade.
			if verdict == "UPGRADE" then
				return verdict, reason
			end
			return "NOT_UPGRADE", why
		end
		return verdict, reason
	end

	if eqLines == nil and candExplicit and candCanUse == true then
		if slotName ~= nil then
			return withIgnored(allow("UPGRADE",
				"no " .. slotName .. " equipped; this item would fill the slot", true))
		end
		return withIgnored(allow("UPGRADE",
			"nothing equipped in that slot; this item would fill it", true))
	end

	-- Gate (7) — a slot FILLED by an item whose stats we could not read.
	--     Not an empty slot: the shortcut above is long past, and a strictly
	--     weaker candidate must not read as UPGRADE against the fabricated
	--     zeros a failed read would give. (gate defect 4: a missing read is
	--     not a zero.) A line list that is empty, or that yielded no stat
	--     word and no unrecognised word either, is the "un-readable" state —
	--     and so is one whose non-blank lines could not be classified at all
	--     (B2: they suppress rather than silently reading as zero).
	if next(eqStats) == nil and eqProc == nil and eqUnknown == nil then
		return "UNKNOWN", "the equipped item's stats could not be read; cannot judge"
	end

	-- Gate (8a) — the same shape on the EQUIPPED side (card t_795eee9e, AC-C):
	--     an unverified key in the client's read of the worn item suppresses
	--     too — the player is not compared against a half-read item, and the
	--     unknown stat is never priced as the zero it is not.
	--     SCOPED (v0.3.61), exactly as gate 5a: only a key naming a stat
	--     the profile in force prices refuses; the rest is disclosed.
	if pricedWornKey ~= nil then
		return cannotClassify("worn", pricedWornKey,
			"a client stat key this addon has not verified")
	end

	-- Gate (8) — a suppressing line on the EQUIPPED side: the same proc /
	--     unknown-word / unplaceable shapes as gate 5, on the worn item.
	--     Suppression, not fabrication — an unknown line on either side is
	--     UNKNOWN (unchanged from the old combined Gate 7).
	if eqProc ~= nil or eqUnknown ~= nil then
		local which = eqProc or eqUnknown
		return cannotClassify("worn", which)
	end

	-- Gate (8b) — THE SAME gate on the EQUIPPED side (card t_e2603a9c, item
	--     1): the card's repro carries the unpriced word here — a +5 Agility
	--     candidate against a worn +3 Agility, +1% crit, which only this gate
	--     sees. One side of the pair is enough to fail it closed; the word
	--     and the reason grammar are the candidate side's (one map, one shape).
	--     Both sides are asked through the same predicate.
	local wornUnpriced = Verdict.unpricedWord(eqStats)
	if wornUnpriced ~= nil then
		return "UNKNOWN", Verdict.unpricedWordReason(wornUnpriced)
	end

	-- Gate (8c) — THE DIFFERENCE-BASED UNCONFIRMED-UNIT GUARD (card t_d53877b1,
	-- the owner's OPTION C; the rule and its reasoning sit on
	-- Verdict.unconfirmedDifference above, ONE predicate, no second copy).
	-- The set this gate reads is EMPTY as of card t_9d3273cb: its last two
	-- members were the two spell words, retired with their two weight keys (the
	-- client's recap is quoted verbatim under WEIGHT_KEYS — spell, melee and
	-- ranged hit are one stat, and so are the three crits). Hit and Crit left
	-- earlier, on card t_ea404bae, with their unit measured at 10 and 14 rating
	-- per 1%. So no pair fails closed here today, and every hit/crit pair
	-- reaches gate 9 and the weighted layer with the rating the unit of record
	-- on both paths. THE GATE ITSELF STAYS, with its one predicate and its two
	-- call sites: it is the mechanism a future unmeasured word re-enters
	-- through, and deleting it would only mean inventing it again later.
	-- While the two sides carry the SAME value the unit cancels and the pair is
	-- decided normally; the moment they DIFFER the price
	-- is load-bearing and unmeasured, and the pair fails closed instead of
	-- asserting a win (or a loss) over a number the tool cannot read.
	-- PLACEMENT: after gates 8/8b — both stats tables are known here, and the
	-- unreadable/suppressed shapes have already answered with their own reasons
	-- — and BEFORE gate 9, so no dominance outcome is ever computed on a pair
	-- this guard owns. It sits BELOW the empty-slot shortcut (gate 6) on
	-- purpose: filling an empty slot carries no comparison, so there is no
	-- difference for the unit to contaminate.
	local unconfirmedDiff = Verdict.unconfirmedDifference(candStats, eqStats)
	if unconfirmedDiff ~= nil then
		return "UNKNOWN", Verdict.unpricedWordReason(unconfirmedDiff)
	end

	-- Gate (9) — the verdict.
	--
	-- The answer comes from ONE ordered cascade, Verdict.rankedVerdict above:
	-- the class/role's order in force, then the words the pair's own pack prices
	-- and the order does not rank. A weight is a SUPPORT SET there — "does this
	-- spec care about the word at all" — never an amount: no threshold, no
	-- margin, no weighted total can turn a mixed pair green. `dominance` /
	-- `proofTerms` are no longer consulted on this path (they still describe the
	-- weapon path and the Step 3 engine; card t_0bf5c207 clauses A/B).
	--
	--   UPGRADE   (green arrow)  nothing priced moves against, something moves for
	--   TRADE_OFF (amber chip)   movement both ways, both sides named
	--   downgrade (no mark)      uniformly worse; the highest ranked word names it
	--   equal     (no mark)      nothing moves; the Armor/Block tiebreak may speak
	--
	-- ⚠ THE LEGACY SWITCH (Verdict.LEGACY_ORDER_DECIDES): `true` restores HEAD's
	-- exact behaviour, byte-for-byte, so the AC-C/AC-D harness can run every
	-- fixture through both comparators in ONE VM and diff the outcomes. It is
	-- read here and nowhere else; no shipped path sets it.
	if Verdict.LEGACY_ORDER_DECIDES then
		local result = orderedCompare(candStats, eqStats, order)
		if result == "wins" then
			for _, word in ipairs(order) do
				if (candStats[word] or 0) > (eqStats[word] or 0) then
					return "UPGRADE", winReason(word)
				end
			end
			return "UPGRADE", winReason()
		end
		if result == "loses" then
			for _, word in ipairs(order) do
				if (candStats[word] or 0) < (eqStats[word] or 0) then
					return "NOT_UPGRADE", loseReason(word)
				end
			end
			return "NOT_UPGRADE", "not better than what's equipped"
		end
		-- The E2 armour tiebreak (legacy path).
		local cArmor = rawget(candStats, "Armor")
		local eArmor = rawget(eqStats, "Armor")
		if cArmor ~= nil and eArmor ~= nil and cArmor ~= eArmor then
			if cArmor > eArmor then
				return "UPGRADE", "upgrade: more Armor (" .. cArmor .. " vs "
					.. eArmor .. ") on an otherwise equal item"
			end
			return "NOT_UPGRADE", "less Armor (" .. cArmor .. " vs "
				.. eArmor .. ") on an otherwise equal item"
		end
		local cBlock = rawget(candStats, "Block")
		local eBlock = rawget(eqStats, "Block")
		if cBlock ~= nil and eBlock ~= nil and cBlock ~= eBlock then
			if cBlock > eBlock then
				return "UPGRADE", "upgrade: more Block (" .. cBlock .. " vs "
					.. eBlock .. ") on an otherwise equal item"
			end
			return "NOT_UPGRADE", "less Block (" .. cBlock .. " vs "
				.. eBlock .. ") on an otherwise equal item"
		end
		return "NOT_UPGRADE", "equal to what's equipped — not a strict improvement"
	end

	-- (card t_da23ec75) THE PROOF'S TERM LIST — order first (wording), then
	-- every word this pair's own pack prices (proof). One list, built by one
	-- function, read by the proof AND by the two loops that word its answer
	-- below, so the term that decided a pair is always the term the reason
	-- names. `specWeights` is gate 5b's resolution: the same table both sides
	-- of this comparison were already priced against.
	local terms = Verdict.proofTerms(order, specWeights)
-- ⚠ THE WEIGHTED VERDICT (card t_3a744b4a). This is the shipped decision:
-- the profile's weighted total, in the threshold order the card spells out. The
-- number (and the profile's own name) travel back to the caller as the third
-- return value so a rendered line can quote them.
--
-- The direction count below is reachable ONLY through LEGACY_DOMINANCE_DECIDES,
-- which is test instrumentation (it exists so a fixture can be run through both
-- comparators in one VM and diffed). It is read here, so the switch really does
-- switch: with it set, the weighted path is skipped and the old block runs.
if not Verdict.LEGACY_DOMINANCE_DECIDES then
	-- ⚠ THE TANK AUTHORITY (card t_794d4051, verdict core S2, design
	-- 2026-12-16-s2-tank-authority-design.md §3.4). For a pair the Tank
	-- authority owns (the eight tank keys — PALADIN and WARRIOR prot,
	-- prot_defensive, prot_offensive and DRUID feral_bear,
	-- feral_bear_offensive; class first — plus a string non-weapon slot
	-- word; Models/TankAuthority.lua owns the predicate; widened to the
	-- five WARRIOR / DRUID keys by card t_48df0c04) the verdict is the
	-- two-axis model's answer, not the ladder: the posture gate over the
	-- survival axis (Tank.judge under AM1) and the threat axis
	-- (Threat.judge), priced with A2. The hook sits at the TOP of the
	-- non-legacy gate-9 block — after gates 1..8c, before the weighted
	-- cascade — so the unusable / unreadable / lower-material gates keep
	-- their refusals and the authority replaces the judge, not the gates.
	-- Its answer still passes through allow() (the house material rule runs
	-- on the model's answer exactly as it does on the weighted path) and
	-- withIgnored() (the ignored-key suffix / d.unverifiedIgnored attach).
	-- Read at CALL time: `Verdict.tankAuthority = nil` is the control run.
	-- On fallback (either axis refused) `authorityFallback` carries the
	-- cause to the ladder exit below, which appends the A3 sentence for a
	-- refused WORD and records `d.tankFallback`; the two legacy model seams
	-- below are suppressed for this scope (design D5) so a fallback pair is
	-- never re-judged by the 4-arg Tank judge.
	-- A7(d) Phase 0 / 1A same-configuration weapon guard on evaluate(): when a
	-- caller passes a weapon slot word ("Main Hand", "Two-Hand", "Ranged", ...)
	-- directly to Verdict.evaluate, an authority may judge only a
	-- same-configuration non-wand/non-thrown pair (melee vs melee of matching
	-- 1H/2H; ranged bow/gun/crossbow vs bow/gun/crossbow).
	local evalWeaponConfigBlocked = false
	local evalWeaponMeta = nil
	local effSlotWord = slotWord
	if type(slotWord) == "string" then
		local swLow = slotWord:lower()
		local function hasBareWeaponType(lines, target)
			if type(lines) ~= "table" then return false end
			for _, ln in ipairs(lines) do
				if type(ln) == "string" then
					local plain = deColour_(ln:lower()):gsub("^%s+", ""):gsub("%s+$", "")
					if plain == target then return true end
				end
			end
			return false
		end
		local function relicInfo(lines)
			if type(lines) ~= "table" then return false, nil end
			if Verdict.weaponType(lines) ~= nil then return false, nil end
			local found = false
			local sub = nil
			for _, ln in ipairs(lines) do
				if type(ln) == "string" then
					local plain = deColour_(ln:lower()):gsub("^%s+", ""):gsub("%s+$", "")
					local isRel, rSub = relicTypeLine(plain)
					if isRel then
						found = true
						if rSub ~= nil and sub == nil then sub = rSub end
					end
				end
			end
			return found, sub
		end
		if swLow == "main hand" or swLow == "one-hand" or swLow == "two-hand" then
			local eCandSlot, eCandFam = Verdict.weaponType(candLines)
			local eEqSlot, eEqFam = Verdict.weaponType(eqLines)
			if relicInfo(candLines) or relicInfo(eqLines)
				or eCandSlot == "ranged" or eEqSlot == "ranged"
				or eCandFam == "wand" or eEqFam == "wand"
				or eCandFam == "thrown" or eEqFam == "thrown"
				or hasBareWeaponType(candLines, "wand") or hasBareWeaponType(eqLines, "wand")
				or hasBareWeaponType(candLines, "thrown") or hasBareWeaponType(eqLines, "thrown")
				or candStats.WandDps ~= nil or eqStats.WandDps ~= nil then
				evalWeaponConfigBlocked = true
			elseif eCandSlot ~= nil and eEqSlot ~= nil
				and ((eCandSlot == "two-hand") ~= (eEqSlot == "two-hand")) then
				evalWeaponConfigBlocked = true
			else
				evalWeaponMeta = {
					is2H = (eCandSlot == "two-hand") or (eEqSlot == "two-hand") or (swLow == "two-hand"),
					eqIsDagger = (eEqFam == "dagger"),
					candIsDagger = (eCandFam == "dagger"),
				}
			end
		elseif swLow == "relic" then
			local eCandSlot = Verdict.weaponType(candLines)
			local eEqSlot = Verdict.weaponType(eqLines)
			local _, cRelSub = relicInfo(candLines)
			local _, eRelSub = relicInfo(eqLines)
			if eCandSlot ~= nil or eEqSlot ~= nil
				or hasBareWeaponType(candLines, "wand") or hasBareWeaponType(eqLines, "wand")
				or hasBareWeaponType(candLines, "thrown") or hasBareWeaponType(eqLines, "thrown")
				or candStats.WandDps ~= nil or eqStats.WandDps ~= nil
				or candStats.WeaponDps ~= nil or eqStats.WeaponDps ~= nil
				or (cRelSub ~= nil and eRelSub ~= nil and cRelSub ~= eRelSub) then
				evalWeaponConfigBlocked = true
			end
		elseif swLow == "thrown" then
			local eCandSlot, eCandFam = Verdict.weaponType(candLines)
			local eEqSlot, eEqFam = Verdict.weaponType(eqLines)
			if relicInfo(candLines) or relicInfo(eqLines)
				or (eCandSlot ~= nil and eCandSlot ~= "ranged")
				or (eEqSlot ~= nil and eEqSlot ~= "ranged")
				or (eCandFam ~= nil and eCandFam ~= "thrown")
				or (eEqFam ~= nil and eEqFam ~= "thrown")
				or hasBareWeaponType(candLines, "wand") or hasBareWeaponType(eqLines, "wand")
				or candStats.WandDps ~= nil or eqStats.WandDps ~= nil then
				evalWeaponConfigBlocked = true
			end
		elseif swLow == "bow" or swLow == "gun" or swLow == "crossbow" then
			local eCandSlot, eCandFam = Verdict.weaponType(candLines)
			local eEqSlot, eEqFam = Verdict.weaponType(eqLines)
			if relicInfo(candLines) or relicInfo(eqLines)
				or (eCandSlot ~= nil and eCandSlot ~= "ranged")
				or (eEqSlot ~= nil and eEqSlot ~= "ranged")
				or (eCandFam ~= nil and eCandFam ~= swLow)
				or (eEqFam ~= nil and eEqFam ~= swLow)
				or hasBareWeaponType(candLines, "wand") or hasBareWeaponType(eqLines, "wand")
				or hasBareWeaponType(candLines, "thrown") or hasBareWeaponType(eqLines, "thrown")
				or candStats.WandDps ~= nil or eqStats.WandDps ~= nil then
				evalWeaponConfigBlocked = true
			end
		elseif swLow == "ranged" then
			local eCandSlot, eCandFam = Verdict.weaponType(candLines)
			local eEqSlot, eEqFam = Verdict.weaponType(eqLines)
			local cIsRelic, cRelSub = relicInfo(candLines)
			local eIsRelic, eRelSub = relicInfo(eqLines)
			if cIsRelic and eIsRelic then
				if (cRelSub ~= nil and eRelSub ~= nil and cRelSub ~= eRelSub)
					or candStats.WandDps ~= nil or eqStats.WandDps ~= nil
					or candStats.WeaponDps ~= nil or eqStats.WeaponDps ~= nil then
					evalWeaponConfigBlocked = true
				else
					effSlotWord = "relic"
				end
			elseif cIsRelic or eIsRelic then
				evalWeaponConfigBlocked = true
			elseif eCandFam == "thrown" and eEqFam == "thrown" then
				if hasBareWeaponType(candLines, "wand") or hasBareWeaponType(eqLines, "wand")
					or candStats.WandDps ~= nil or eqStats.WandDps ~= nil then
					evalWeaponConfigBlocked = true
				else
					effSlotWord = "thrown"
				end
			elseif eCandFam == "wand" or eEqFam == "wand"
				or eCandFam == "thrown" or eEqFam == "thrown"
				or hasBareWeaponType(candLines, "wand") or hasBareWeaponType(eqLines, "wand")
				or hasBareWeaponType(candLines, "thrown") or hasBareWeaponType(eqLines, "thrown")
				or candStats.WandDps ~= nil or eqStats.WandDps ~= nil
				or (eCandSlot ~= nil and eCandSlot ~= "ranged")
				or (eEqSlot ~= nil and eEqSlot ~= "ranged") then
				evalWeaponConfigBlocked = true
			elseif eCandFam ~= nil and eCandFam == eEqFam
				and (eCandFam == "bow" or eCandFam == "gun" or eCandFam == "crossbow") then
				effSlotWord = eCandFam
			end
		elseif swLow == "wand" then
			local eCandSlot, eCandFam = Verdict.weaponType(candLines)
			local eEqSlot, eEqFam = Verdict.weaponType(eqLines)
			if relicInfo(candLines) or relicInfo(eqLines)
				or eCandFam == "thrown" or eEqFam == "thrown"
				or hasBareWeaponType(candLines, "thrown") or hasBareWeaponType(eqLines, "thrown")
				or (eCandFam ~= nil and eCandFam ~= "wand")
				or (eEqFam ~= nil and eEqFam ~= "wand")
				or (eCandSlot ~= nil and eCandSlot ~= "ranged")
				or (eEqSlot ~= nil and eEqSlot ~= "ranged") then
				evalWeaponConfigBlocked = true
			end
		elseif swLow == "off hand weapon" then
			local eCandSlot, eCandFam = Verdict.weaponType(candLines)
			local eEqSlot, eEqFam = Verdict.weaponType(eqLines)
			if relicInfo(candLines) or relicInfo(eqLines)
				or eCandSlot == "two-hand" or eEqSlot == "two-hand"
				or eCandSlot == "ranged" or eEqSlot == "ranged"
				or eCandFam == "wand" or eEqFam == "wand"
				or eCandFam == "thrown" or eEqFam == "thrown"
				or hasBareWeaponType(candLines, "wand") or hasBareWeaponType(eqLines, "wand")
				or hasBareWeaponType(candLines, "thrown") or hasBareWeaponType(eqLines, "thrown")
				or candStats.WandDps ~= nil or eqStats.WandDps ~= nil then
				evalWeaponConfigBlocked = true
			else
				evalWeaponMeta = {
					is2H = false,
					eqIsDagger = (eEqFam == "dagger"),
					candIsDagger = (eCandFam == "dagger"),
				}
			end
		end
	end
	local evalTieCtx
	if setBonusAblating then
		evalTieCtx = { skip = true }
	else
		local function lineItemName(lines, fallback)
			if type(lines) == "table" and type(lines[1]) == "string" then
				local n = deColour_(lines[1]):gsub("^%s+", ""):gsub("%s+$", "")
				if n ~= "" then return n end
			end
			return fallback
		end
		local hasCrossing = type(setPlan) == "table"
			and type(setPlan.crossingTiers) == "table" and #setPlan.crossingTiers > 0
		local hasEffectSet = hasCrossing
			and type(setPlan.namedTiers) == "table" and #setPlan.namedTiers > 0
		local swl = type(effSlotWord) == "string" and effSlotWord:lower() or ""
		local isWepSlot = (swl == "main hand" or swl == "one-hand" or swl == "two-hand"
			or swl == "off hand weapon" or swl == "ranged" or swl == "bow"
			or swl == "gun" or swl == "crossbow" or swl == "wand")
		local wepNums = nil
		if isWepSlot and type(Verdict.weaponNumbers) == "function" then
			wepNums = { cand = Verdict.weaponNumbers(candLines), worn = Verdict.weaponNumbers(eqLines) }
		end
		evalTieCtx = {
			candName = lineItemName(candLines, "candidate"),
			wornName = lineItemName(eqLines, "worn"),
			setPlan = hasCrossing and setPlan or nil,
			hasEffectSetBonus = hasEffectSet,
			weaponNumbers = wepNums,
			isWeapon = isWepSlot,
			candProc = candProc,
			eqProc = eqProc,
			slotWord = effSlotWord,
			weaponMeta = evalWeaponMeta,
		}
	end
	local TA = Verdict.tankAuthority
	local authorityOwns = (not evalWeaponConfigBlocked)
		and type(TA) == "table" and type(TA.owns) == "function"
		and TA.owns(spec_, effSlotWord) == true
	local authorityFallback = nil
	if authorityOwns and type(TA.decide) == "function" then
		local at, ar, ad, afb = TA.decide(candStats, eqStats, spec_, totals, effSlotWord, evalTieCtx)
		if at ~= nil then
			local fv, fr = allow(at, ar)
			return withIgnored(fv, fr, ad)
		end
		authorityFallback = afb
	end
	-- ⚠ THE HEALER AUTHORITY (card t_9698ee5d, verdict core S3, design
	-- 2026-12-16-s3-holy-healer-authority-design.md §11.1). For a pair the
	-- Healer authority owns (PALADIN / weightsKey "holy" + the healing role
	-- gate + a string non-weapon slot word — Models/HealerAuthority.lua owns
	-- the predicate) the verdict is the healer model's own throughput margin,
	-- priced with A2 (a gain needs more than max(band, 0.5%), a loss is
	-- decisive below -band, else about even). The band is H.judge's own and
	-- every word the model does not measure is NAMED at the end of the clause.
	-- The hook sits beside the Tank hook — after gates 1..8c, before the
	-- weighted cascade — and the two scopes are mutually exclusive (prot vs
	-- holy weights key), so the Tank path above is untouched. Its answer still
	-- passes through allow() (the house material rule) and withIgnored() (the
	-- ignored-key suffix / d.unverifiedIgnored attach). Read at CALL time:
	-- `Verdict.healerAuthority = nil` is the control run. On fallback (the
	-- model refused) `healerFallback` carries the cause to the ladder exit
	-- below, which appends the A3 sentence for a refused WORD and records
	-- `d.healerFallback`; the two legacy healer seams below are suppressed for
	-- this scope (design §11.2) so a fallback pair is never re-judged by
	-- the 4-arg Healer v2 call.
	local HA = Verdict.healerAuthority
	local healerAuthorityOwns = (not evalWeaponConfigBlocked)
		and type(HA) == "table" and type(HA.owns) == "function"
		and HA.owns(spec_, effSlotWord) == true
	local healerFallback = nil
	if healerAuthorityOwns and type(HA.decide) == "function" then
		local ht, hr, hd, hfb = HA.decide(candStats, eqStats, spec_, totals, effSlotWord, evalTieCtx)
		if ht ~= nil then
			local fv, fr = allow(ht, hr)
			return withIgnored(fv, fr, hd)
		end
		healerFallback = hfb
	end
	-- ⚠ THE CASTER AUTHORITY (card t_57da37c2, verdict core S3, design
	-- 2026-12-17-s3-caster-authority-design.md D1-D15, director rulings F1-F9).
	-- For a pair the Caster authority owns (a string non-weapon slot word +
	-- LEGACY_ORDER_DECIDES off + Caster.applies(spec) true — the 9 caster DPS
	-- profiles: SHAMAN elemental, DRUID balance, MAGE arcane/fire/frost,
	-- WARLOCK affliction/demonology/destruction, PRIEST shadow —
	-- Models/CasterAuthority.lua owns the predicate) the verdict is the caster
	-- model's own throughput margin (`C.judge` under the authority's unmeasured
	-- mode), priced with
	-- A2 (a gain needs more than max(band, 0.5%), a loss is decisive below
	-- -band, else about even). The band is C.judge's own and every word the
	-- model cannot price is NAMED at the end of the clause. The hook sits after
	-- the Tank and Healer hooks — after gates 1..8c, before the weighted
	-- cascade — and the three scopes are mutually exclusive by weights key, so
	-- the two paths above are untouched. Its answer still passes through allow()
	-- (the house material rule) and withIgnored() (the ignored-key suffix /
	-- d.unverifiedIgnored attach). Read at CALL time: `Verdict.casterAuthority =
	-- nil` is the control run. On fallback (the model refused) `casterFallback`
	-- carries the cause to the ladder exit below, which appends the A3 sentence
	-- for a refused WORD and records `d.casterFallback`; the legacy caster seams
	-- below are suppressed for this scope (design §11.2) so a fallback pair is
	-- never re-judged by the 4-arg Caster judge.
	local CA = Verdict.casterAuthority
	local casterAuthorityOwns = (not evalWeaponConfigBlocked)
		and type(CA) == "table" and type(CA.owns) == "function"
		and CA.owns(spec_, effSlotWord) == true
	local casterFallback = nil
	if casterAuthorityOwns and type(CA.decide) == "function" then
		local ct, cr, cd, cfb = CA.decide(candStats, eqStats, spec_, totals, effSlotWord, evalTieCtx)
		if ct ~= nil then
			local fv, fr = allow(ct, cr)
			return withIgnored(fv, fr, cd)
		end
		casterFallback = cfb
	end
	-- ⚠ THE PHYSICAL AUTHORITY (card t_7e97b703, verdict core S3, design
	-- 2026-12-17-s3-physical-authority-design.md D1-D15, director rulings
	-- F1-F11). For a pair the Physical authority owns (a string non-weapon
	-- slot word + LEGACY_ORDER_DECIDES off + Physical.applies(spec) true —
	-- the 11 physical DPS profiles: WARRIOR arms/fury, PALADIN ret, SHAMAN
	-- enhancement, DRUID feral_cat, ROGUE assassination/combat/subtlety,
	-- HUNTER beast_mastery/marksmanship/survival — Models/PhysicalAuthority.lua
	-- owns the predicate) the verdict is the physical model's own throughput
	-- margin (`P.judge` under the authority's unmeasured mode), priced with A2 (a gain needs
	-- more than max(band, 0.5%), a loss is decisive below -band, else about
	-- even). The band is P.judge's own and every word the model cannot price
	-- is NAMED at the end of the clause. The hook sits after the Tank,
	-- Healer and Caster hooks — after gates 1..8c, before the weighted cascade — and the
	-- scopes are mutually exclusive by weights key, so the paths above are
	-- untouched. Its answer still passes through allow() (the house material
	-- rule) and withIgnored() (the ignored-key suffix /
	-- d.unverifiedIgnored attach). Read at CALL time: `Verdict.physicalAuthority
	-- = nil` is the control run. On fallback (the model refused)
	-- `physicalFallback` carries the cause to the ladder exit below, which
	-- appends the A3 sentence for a refused WORD and records
	-- `d.physicalFallback`; the legacy physical seams below are suppressed for
	-- this scope (design §11.2) so a fallback pair is never re-judged by the
	-- 4-arg Physical judge. The weapon path (compareWeapon and its legacy
	-- physical seam) is untouched — weapons stay out (A7(d) open).
	local PY = Verdict.physicalAuthority
	local physicalAuthorityOwns = (not evalWeaponConfigBlocked)
		and type(PY) == "table" and type(PY.owns) == "function"
		and PY.owns(spec_, effSlotWord) == true
	local physicalFallback = nil
	if physicalAuthorityOwns and type(PY.decide) == "function" then
		local pt, pr, pd, pfb = PY.decide(candStats, eqStats, spec_, totals, effSlotWord, evalWeaponMeta, evalTieCtx)
		if pt ~= nil then
			local fv, fr = allow(pt, pr)
			return withIgnored(fv, fr, pd)
		end
		physicalFallback = pfb
	end
	-- The pool floor rides this seam (see poolFromTotals): floorPool is
	-- the pool every share below is measured against, and floorApplied
	-- names the words the floor raised, for the attribution at the
	-- fall-through return.
	local floorPool, floorApplied = poolFromTotals(totals, spec_)
	local v, r, d = Verdict.weightedVerdict(candStats, eqStats, spec_, allow, floorPool)
	-- ⚠ THE TRADE-OFF SEAM (upstream cards t_8e171c28 / t_ce1c4a4f; this cut,
	-- card t_58762500). The arbitration call belongs in THIS region: a trade-off
	-- pair is the only thing this engine ever offers the model, and this is the
	-- only place the shipped path hands one back.
	--
	-- WHY IT WAS MISSING, named so the next re-cut can look for it: the region
	-- was replaced WHOLE by the weighted layer (card t_3a744b4a), and the
	-- replacement did not carry the call across with it. The old side of that
	-- hunk ended `return allowedV, allowedR`; the new side ended without it. It
	-- was an OMISSION IN THE REPLACEMENT REGION, not anchor drift — so nothing
	-- complained: the patch applied cleanly, the digest matched, the suite ran,
	-- and the definition of `Verdict.arbitrate` stayed in the file with no
	-- caller. A later re-pin then brought `Arbitration.ENABLED = true` in a
	-- pristine file, which is the shape that looks wired and answers nothing.
	-- The gate below is upstream's, reproduced: only a TRADE_OFF, only when the
	-- caller passed totals, only while the flag is on — read through the global
	-- at CALL time, exactly as `Verdict.arbitrate` resolves the module.
	-- `allow` runs on the model's answer for the same reason it runs above: the
	-- lower-material rule outranks both answers, and a pair it softened was
	-- already answered before `weightedVerdict` returned a TRADE_OFF here.
	-- (fk/healer-spellpower-fold) "Healer math wins": a lopsided Downgrade
	-- still sends its Trade-off to the model, and only a model answer
	-- replaces it (Verdict.lopsidedDeferred).
	local lopV, _, lopD = Verdict.lopsidedDeferred(v, d)
	-- Wonder audit A-6: the gate is Verdict.healingContext — the SAME gate
	-- the weapon seam uses. This seam used to gate on the broader
	-- Verdict.healerModelFor (any profile ranking Healing), so a healer in
	-- Leveling with no recorded role had ARMOUR trade-offs silently decided
	-- by the model while WEAPON trade-offs were held back pending a role
	-- choice. The gate is per-pair-shape, not per-slot: a questing healer
	-- who has not chosen a role is not a healing evaluation on either path.
	if (v == TRADE_OFF or lopV ~= nil) and type(totals) == "table" and Verdict.healingContext(spec_)
		and not healerAuthorityOwns and not casterAuthorityOwns and not physicalAuthorityOwns then
		local Arb = rawget(_G, "Arbitration")
		if type(Arb) == "table" and Arb.ENABLED == true then
			local av, aReason, aDetail = Verdict.arbitrate(candStats, eqStats, spec_, totals)
			if av ~= nil then
				if lopV ~= nil then d = lopD end
				local fv, fr = allow(av, aReason)
				-- The model's table RIDES the row's detail, never in place of it:
				-- the weighted total and the profile name are this path's own
				-- answer and the window quotes them off the row. `d.arbitration`
				-- is what ChestAdvisor's row builder publishes as `row.arbitration`.
				d = (type(d) == "table") and d or {}
				d.arbitration = aDetail
				return withIgnored(fv, fr, d)
			end
			-- THE DECLINE, THROUGH THE GATE (card t_eff0caec, carried into the
			-- client by card t_18eb91e6). The model was ASKED and turned the pair
			-- away: arbitrate answers (nil, why, { declined = true, why, cause }).
			-- Upstream returns it through this gate so the surface can name the
			-- judgement that did not happen, and this region is a REPLACEMENT — a
			-- re-pin that moved the pin without carrying these lines would ship a
			-- clause map nothing hands a cause to, with --verify-shipped still green
			-- (it compares the vendored copy to the pin and never asks whether the
			-- overlay took). THE WORD DOES NOT MOVE: the row keeps its own TRADE_OFF
			-- answer (`v, r`), and only the detail rides out, set exactly as the
			-- answered case above sets it, so ChestAdvisor publishes it as
			-- `row.arbitration` and `TOOLTIP_UI.declineClause` can read `cause`.
			if type(aDetail) == "table" and aDetail.declined == true then
				if HEALER_V2_FALLBACK_CAUSE[aDetail.cause] then
					local mv, mReason, mDetail = Verdict.arbitrateModel(candStats, eqStats, spec_, totals)
					if mv ~= nil then
						if lopV ~= nil then d = lopD end
						local fv, fr = allow(mv, mReason)
						d = (type(d) == "table") and d or {}
						d.arbitration = mDetail
						return withIgnored(fv, fr, d)
					end
				end
				d = (type(d) == "table") and d or {}
				d.arbitration = aDetail
				return withIgnored(v, r, d)
			end
		end
	end
	if (v == TRADE_OFF or lopV ~= nil) and type(totals) == "table"
		and not Verdict.healingContext(spec_) and not authorityOwns
		and not healerAuthorityOwns and not casterAuthorityOwns and not physicalAuthorityOwns then
		local mv, mReason, mDetail = Verdict.arbitrateModel(candStats, eqStats, spec_, totals)
		if mv ~= nil then
			if lopV ~= nil then d = lopD end
			local fv, fr = allow(mv, mReason)
			d = (type(d) == "table") and d or {}
			d.arbitration = mDetail
			return withIgnored(fv, fr, d)
		end
	end
	-- Wonder audit A-6, the other half: when the gate withheld the model
	-- for the ONE reason the player can act on — a healer in Leveling with
	-- no recorded role — the row says so, with the same words the weapon
	-- seam appends (Verdict.HEALER_ROLE_HINT). A lopsided Downgrade is
	-- annotated too: the weapon path's restore carries its hint the same
	-- way since A-8, and the two slots do not split on this either.
	if (v == TRADE_OFF or lopV ~= nil) and type(totals) == "table"
		and Verdict.healerRoleHint(spec_) then
		r = tostring(r or "") .. ". " .. Verdict.HEALER_ROLE_HINT
		-- The mark, beside the sentence: the window row's detail names
		-- the same note from the detail, not from the prose.
		if type(d) == "table" then d.healerHint = true end
	end
	-- THE MODEL VETO ON AN ORDER-WALK UPGRADE (audit 2026-12-15, Fix 2).
	-- VETO ONLY: a model that sets VETO_UPGRADE (Tank first) may DEMOTE an
	-- Upgrade to Trade-off when it priced every word the pair moves and its
	-- answer is decisive. It can never promote, and a pair that moves a word
	-- the model does not price gets no vote (judge declines).
	if v == "UPGRADE" and type(totals) == "table"
		and not Verdict.healingContext(spec_) and not authorityOwns
		and not casterAuthorityOwns and not physicalAuthorityOwns then
		local vv, vReason, vDetail = Verdict.modelVetoUpgrade(
			candStats, eqStats, spec_, totals)
		if vv == "NOT_UPGRADE" then
			v = TRADE_OFF
			-- The Trade-off line leads with the model's own reason
			-- ("Trade-off — the tank model prices this swap as a survivability
			-- loss (health, -6.05%)"), not the order walk's decided-by clause.
			-- The model's driving term and margin ride in the parenthetical
			-- when it gave them.
			local why = "the tank model prices this swap as a survivability loss"
			if type(vDetail) == "table" and type(vDetail.driving) == "string" then
				local m = tonumber(vDetail.margin)
				why = why .. " (" .. vDetail.driving
					.. (m and (", " .. string.format("%+.2f%%", m * 100)) or "") .. ")"
			end
			r = why
			d = (type(d) == "table") and d or {}
			-- NOT d.arbitration: a table there with a string state flips the
			-- renderer into the ARBITRATED branch (verdictLines) and words the
			-- row as a model-decided Not an upgrade. The veto detail rides
			-- under its own key so the Trade-off line renders as written.
			d.veto = vDetail
			d.upgradeVetoed = true
			d.tradeOffText = r
		end
	end
	-- The pool floor's attribution (Jeremy's display amendment, Dec 5,
	-- 2026): when a floored pool DECIDED this verdict — ablating the
	-- word's floor flips the kind — the detail names the word, so the
	-- tooltip's detail line can say which pool was the character's best
	-- rather than the live read. Arbitration-answered verdicts returned
	-- above and never reach here: the model read the totals as
	-- measurements, not shares, so no floor decided them.
	if floorApplied ~= nil and type(d) == "table" then
		local decided = poolFloorAttribution(v, floorPool, floorApplied, function(p)
			local av = Verdict.weightedVerdict(candStats, eqStats, spec_, allow, p)
			return av
		end)
		if decided ~= nil then d.poolFloor = decided end
	end
	if v ~= nil then
		if authorityFallback ~= nil then
			-- The Tank authority refused and the ladder answered (design D4 /
			-- A3). The ladder's own token, reason and detail are untouched
			-- except for: (a) the cause recorded on the detail, and (b) the
			-- A3 sentence appended to the reason when the refusal named a
			-- word (`moves_unpriced`) — never for a structural refusal.
			d = (type(d) == "table") and d or {}
			d.tankFallback = authorityFallback
			if authorityFallback.suffix == true
				and type(authorityFallback.word) == "string" then
				local label = string.lower(
					tostring(Verdict.orderStatLabel(authorityFallback.word)))
				if label ~= "" then
					r = tostring(r or "") .. " — judged by priority — " .. label
						.. " not measured for tanks"
				end
			end
		end
		if healerFallback ~= nil then
			-- The Healer authority refused and the ladder answered (design §8).
			-- Same shape as the Tank record above and no shared helper, so the
			-- tank bytes cannot drift: the cause on the detail, and the A3
			-- sentence appended to the reason ONLY when the refusal named a word
			-- (`moves_unpriced`) — never for a structural refusal. No ignored
			-- tail rides a fallback line; `d.healerAuthority` is absent.
			d = (type(d) == "table") and d or {}
			d.healerFallback = healerFallback
			if healerFallback.suffix == true
				and type(healerFallback.word) == "string" then
				local label = string.lower(
					tostring(Verdict.orderStatLabel(healerFallback.word)))
				if label ~= "" then
					r = tostring(r or "") .. " — judged by priority — " .. label
						.. " not measured for healers"
				end
			end
		end
		if casterFallback ~= nil then
			-- The Caster authority refused and the ladder answered (design §8).
			-- Same shape as the Tank and Healer records above and no shared
			-- helper, so their bytes cannot drift: the cause on the detail, and
			-- the A3 sentence appended to the reason ONLY when the refusal named
			-- a word (`moves_unpriced`) — never for a structural refusal. No
			-- ignored tail rides a fallback line; `d.casterAuthority` is absent.
			d = (type(d) == "table") and d or {}
			d.casterFallback = casterFallback
			if casterFallback.suffix == true
				and type(casterFallback.word) == "string" then
				local label = string.lower(
					tostring(Verdict.orderStatLabel(casterFallback.word)))
				if label ~= "" then
					r = tostring(r or "") .. " — judged by priority — " .. label
						.. " not measured for casters"
				end
			end
		end
		if physicalFallback ~= nil then
			-- The Physical authority refused and the ladder answered (design §8).
			-- Same shape as the Tank and Healer records above and no shared
			-- helper, so their bytes cannot drift: the cause on the detail, and
			-- the A3 sentence appended to the reason ONLY when the refusal named
			-- a word (`moves_unpriced`) — never for a structural refusal. No
			-- ignored tail rides a fallback line; `d.physicalAuthority` is absent.
			-- Family word `physical DPS` (director ruling F8).
			d = (type(d) == "table") and d or {}
			d.physicalFallback = physicalFallback
			if physicalFallback.suffix == true
				and type(physicalFallback.word) == "string" then
				local label = string.lower(
					tostring(Verdict.orderStatLabel(physicalFallback.word)))
				if label ~= "" then
					r = tostring(r or "") .. " — judged by priority — " .. label
						.. " not measured for physical DPS"
				end
			end
		end
		return withIgnored(v, r, d)
	end
end

if Verdict.LEGACY_DOMINANCE_DECIDES then
	local outcome, firstDiff = Verdict.dominance(candStats, eqStats, terms)

	-- Gate 8d (card t_e2ebb44e) is deliberately ABSENT here — see the SUPERSEDED
	-- record above: card t_da23ec75's proofTerms already weighs every priced
	-- word, so closing these pairs was a cost with no remaining protection.

	if outcome == "dominant" then
		-- Word the win with the SAME grammar the legacy path used: the first
		-- term of the proof on which the candidate is strictly better. Order
		-- words come first, so every pre-card win names the order term it named
		-- before; a win that only a PRICED word establishes (nothing in the
		-- order differs) now names that word instead of the bare fallback.
		for _, word in ipairs(terms) do
			if termSign(word, rawget(candStats, word), rawget(eqStats, word)) > 0 then
				return allow("UPGRADE", winReason(word))
			end
		end
		return allow("UPGRADE", winReason())
	end

	if outcome == "dominated" then
		-- The mirror: the first term the candidate is strictly worse on.
		for _, word in ipairs(terms) do
			if termSign(word, rawget(candStats, word), rawget(eqStats, word)) < 0 then
				return "NOT_UPGRADE", loseReason(word)
			end
		end
		return "NOT_UPGRADE", "not better than what's equipped"
	end

	if outcome == "trade-off" then
		-- (card t_984bc8ac) The weighted layer gets the FIRST word here and the
		-- ordinal answer the last: it returns nil unless a weights table for
		-- this class/spec validates AND the weighted margin clears
		-- Verdict.WEIGHT_THRESHOLD. With no table it is a pure pass-through, so
		-- the line below is byte-for-byte today's behaviour. `allow` still
		-- wraps both answers, so the lower-armor material rule outranks them.
		local wv, wReason = weightedResolution(candStats, eqStats, spec_)
		if wv ~= nil then return allow(wv, wReason) end
		return allow(TRADE_OFF, tradeOffReason(candStats, eqStats, firstDiff))
	end

	-- outcome == nil: the role's own terms are all EQUAL (or absent on both
	-- sides). Only now are the two UNIVERSAL terms consulted — in their set
	-- order, Armor first then Block — exactly as E2 (t_8bc7d7f2, §4.1a) and
	-- Tier B (t_73e20edb) ruled: "Armor and Block break a remaining tie, and
	-- only that" (the Tier B/AC-E comment, verbatim).
	--
	-- ⚠ WHY Armor/Block are members of the relevance SET (relevanceSet, above:
	-- unconditional per RULING (b)) but NOT terms of the dominance proof:
	--   * E2 ruled "armour is never a win, only a tiebreak" and graded
	--     AC-E13(b) "armour never overturns a class-order loss — worse primary
	--     + higher armor is NOT_UPGRADE". If Armor sat inside the proof, that
	--     pair would read TRADE_OFF and overturn the loss. The maintainer: "E2 … stands".
	--   * Their semantics are a two-sided value comparison, absence NEUTRAL
	--     (never a fabricated 0), a literal 0 a VALUE. rawget keeps absence
	--     distinguishable from zero (AC-E13(c)/(d)).
	--   * Card t_ea260b42 makes this the ONLY place their prices can decide:
	--     `weightedScore` no longer spends a PROOF_EXEMPT word, so the same 40
	--     Block is silent on a trade-off pair (W4f) exactly as it is on a
	--     one-sided one (W4e) — and still decides an otherwise-equal two-sided
	--     pair (W4c), which is the tiebreak doing its one job.
	-- The universal terms are read from the SAME relevanceSet the set is built
	-- from, so the tiebreak order (Armor, Block) has one definition. Iterating
	-- it after the order's own words have already been proven equal (outcome
	-- == nil) reaches exactly the Armor/Block tail.
	-- (card t_a4124aed) The loop ITSELF is Verdict.universalTiebreak now: the
	-- pack's ORDER-ONLY layer consults that same rule where no ranked tier
	-- decides, and one item pair must not read "no change" in that layer and
	-- "upgrade: more Block" here. One definition, two callers — this tail and
	-- the order path — so the sentence and the deciding words cannot drift.
	local uv, ur = Verdict.universalTiebreak(candStats, eqStats, order, allow)
	if uv ~= nil then return uv, ur end
	return "NOT_UPGRADE", "equal to what's equipped — not a strict improvement"
	end
end


-- ---- Tier B (t_73e20edb): the off-hand slot ----------------------------------
--
-- The off-hand slot is special: a shield, a held-in-off-hand item and an
-- off-hand weapon are three different things that share one wear slot. The
-- client itself groups them (review §2: `isEquippedInOffhand` = SHIELD |
-- WEAPONOFFHAND | HOLDABLE), so the ONLY comparison this addon ever allows in
-- slot 17 is LIKE-FOR-LIKE — candidate and worn item in the same off-hand
-- class. Every other case declines with a named reason. The failure mode of
-- this policy is SILENCE, and silence is a correct answer: a protection
-- warrior must never see an arrow in front of a non-shield.
--
-- This whole section is data + one pure function: no client call, no order
-- lookup, no UI. The caller supplies the tokens it read from
-- C_Item.GetItemInfoInstant and the spec it resolved; a nil (unresolved) spec
-- is itself a decline (§3 fail-closed). That keeps every branch drivable from
-- a unit test on a clean VM.

-- §2 OFF_HAND class — the only tokens Tier B may judge, and the only worn
-- items it may compare against.
Verdict.OFF_HAND_TOKENS = {
	["INVTYPE_SHIELD"]       = true,
	["INVTYPE_WEAPONOFFHAND"] = true,
	["INVTYPE_HOLDABLE"]      = true,
}

-- §2, narrowed (card t_1677cd39): the ONE token that IS the dual-wielder's off
-- hand. A shield and a held-in-off-hand frill are not weapons; an off-hand weapon
-- is the item the rogue's slot exists for, and the audit's I3b showed the gate
-- refusing it ("the off hand is out of scope for ROGUE"). This set is what the
-- gate consults so a slot whose real content is a weapon is JUDGED rather than
-- declined — still like-for-like (G4 untouched), still closed by a two-hander in
-- the main hand (G0 untouched), still a class fact rather than a spec policy
-- (Verdict.offHandHoldsWeapon).
Verdict.OFF_HAND_WEAPON_TOKENS = {
	["INVTYPE_WEAPONOFFHAND"] = true,
}

-- §2 TWO_HAND class — never an off-hand candidate; a worn MAIN HAND item in
-- this class closes slot 17 (G0), because a two-hander means slot 17 reads nil
-- and a nil worn item is NOT an empty slot.
Verdict.TWO_HAND_TOKENS = {
	["INVTYPE_2HWEAPON"]    = true,
	["INVTYPE_RANGED"]      = true,
	["INVTYPE_RANGEDRIGHT"] = true,
	["INVTYPE_THROWN"]      = true,
}

-- §2 OFF-HAND CLOSING class (card t_e6103123, defect B1) — the tokens that
-- close slot 17 *when worn in the MAIN HAND*, and ONLY those.
--
-- WHY THIS SET EXISTS AS WELL AS THE ONE ABOVE. `TWO_HAND_TOKENS` answers a
-- DIFFERENT question from the one Tier C's `weaponGate` asked it: "does a worn
-- main-hand item in this class leave slot 17 structurally closed?" — the G0
-- test at `offHandGate`. On this client a bow, gun, crossbow or thrown weapon
-- worn in the MAIN HAND genuinely does preclude a normal off-hand (G0's ruling,
-- unchanged), which is why the four-token set above is right for G0.
--
-- But a ranged weapon as a CANDIDATE lands in slot 18, and slot 18 never
-- displaces slot 17. `weaponGate` had reused `TWO_HAND_TOKENS` for that
-- candidate test, so every bow/gun/crossbow/thrown candidate against a
-- character with anything in the off-hand was refused with W0 — "a two-handed
-- weapon takes your off-hand" — a reason that is not true of the item. The live
-- capture `SavedVariables/Touchstone.lua` is exactly that row:
-- item:3742 [Bow of Plunder], slot 18, W0.
--
-- The two sets therefore differ by design and must not be collapsed:
--   * `TWO_HAND_TOKENS`      — G0's worn-main-hand question. FOUR tokens.
--   * `OFFHAND_CLOSING_TOKENS` — Tier C's candidate question. ONE token.
-- Narrowing `TWO_HAND_TOKENS` in place would silently reopen G0 for a bow/gun/
-- thrown worn in the main hand — a ruled behaviour. Both directions are pinned
-- by permanent tests (card t_e6103123 AC-B and AC-D).
Verdict.OFFHAND_CLOSING_TOKENS = {
	["INVTYPE_2HWEAPON"] = true,
}

-- Tier C (t_b058b5df, RULED 2026-10-04) — the WEAPON family the scan now judges
-- on tooltip-read DPS. The DPS path handles the MAIN-HAND and RANGED weapons:
-- the one-handers worn in the main hand, the two-handers, and the ranged family.
--
-- The reference's own `weaponEquipLocations` (ForeverGear Weapon.lua:7-10) lists
-- seven tokens and includes INVTYPE_WEAPONOFFHAND. That one is deliberately NOT
-- here: Tier B already owns worn slot 17 and its like-for-like guarantee, and the
-- card's AC-D is explicit that off-hand interactions follow the Tier B policy
-- "rather than inventing a second policy". An off-hand weapon is therefore still
-- judged on Tier B's path (and Tier B's own G6 already says the off hand holds a
-- WEAPON — Tier C's slot). The six tokens below are the ones that leave perSkip.
--
-- The `worn` slot each one answers to is the client's own constants
-- (Blizzard_FrameXMLBase/Constants.lua:151-153): main hand 16, ranged 18
-- (INVSLOT_RANGED). INVTYPE_WEAPON is positional (review §2) — the client resolves
-- it by the slot it is WORN in; as a bag candidate the reference's `forceMainhand`
-- (ProfileRules.lua:313-316) is the shape we follow: a generic one-hander is
-- evaluated as a MAIN-HAND item, never as a shield/frill replacement.
Verdict.WEAPON_TOKENS = {
	["INVTYPE_WEAPON"]         = true,  -- positional; evaluated as main-hand
	["INVTYPE_2HWEAPON"]       = true,
	["INVTYPE_WEAPONMAINHAND"] = true,
	["INVTYPE_RANGED"]         = true,
	["INVTYPE_RANGEDRIGHT"]    = true,
	["INVTYPE_THROWN"]         = true,
}
-- (The token -> worn-slot mapping (16 main hand / 18 ranged) lives in exactly
-- one place: ChestAdvisor.lua's EQUIP_SLOTS, which the walk already consults to
-- compute the row's invSlot. A second copy here would be a second source of
-- truth for the same client constants, so there is deliberately none.)

-- Shield-capable classes, as our own statement of the era ruleset (review §3:
-- there is NO proficiency API on this client — `canUseShields` / `UseShields` /
-- `shieldProficiency` are 0 hits in the pinned tree, re-confirmed independently).
-- This table, not a client call, is what G1 reads: a shield candidate on a
-- class absent from it is declined with the §5 G1 reason, by name, before the
-- eligibility gate is ever consulted. Classes absent from it (Hunter, Rogue,
-- Mage, Priest, Warlock, Druid) cannot wear a shield in this era.
--
-- NOTE the separation of concerns (§2/§4): this table answers "can this class
-- wear a shield". It does NOT answer "is a shield this spec's business" — that
-- is OFF_HAND_BUCKETS below, and the two are deliberately independent so the
-- class gate can never silently stand in for the policy.
Verdict.SHIELD_CLASSES = {
	WARRIOR = true,
	PALADIN = true,
	SHAMAN  = true,
}

-- The reason strings of §5. Ours, newly written — not translations of the
-- reference addon's localised ones (review §9). Every decline the gate can return
-- is named here: if a decline has no string, it cannot be audited.
local REASON = {
	G0 = "not judged: a two-handed weapon occupies both hands",
	G1 = "not judged: this character cannot use shields",
	G2 = "not judged: the off hand is out of scope for this spec",
	G3 = "not judged: no specialization resolved",
	G4 = "not judged: shield, off-hand weapon and held-in-off-hand are not comparable",
	G5 = "not judged: not an off-hand item",
	G6 = "not judged: the off hand holds a weapon",
	-- Tier C (t_b058b5df): the weapon family's own declines. The scoping doc's
	-- slice-1 table (t_97a8ea03 §5.1) rules a two-hander against an occupied
	-- off-hand UNKNOWN; the shield-mandated shape is the reference's own
	-- `profileRequiresShield` block (ForeverGear ProfileRules.lua:313-316).
	-- Both are named here so the ledger can say which rule fired.
	W0 = "not judged: a two-handed weapon takes your off-hand",
	W1 = "not judged: this spec is built around a shield; a two-hander cannot be worn",
}
Verdict.REASON = REASON

-- §4 per-spec shield classification, keyed CLASS token + role. Values:
--   "required"    — the spec is built around 1H + shield; a shield is mandated.
--                   A holdable / off-hand weapon into this spec's slot is
--                   declined by the class rule (G4).
--   "allowed"     — a shield is viable but not mandated. Same off-hand class on
--                   both sides -> judged normally.
--   "irrelevant"  — the spec has no business in this slot at all (the rogue's
--                   off hand holds an off-hand *weapon*; the hunter has no
--                   off-hand item in this era). All three off-hand tokens are
--                   declined with the §5 G2 reason.
--
-- `role` is the client's own TANK/HEALER/DAMAGER word (review §3). Where a class
-- had two specs of the SAME role (review §4 note about Warrior and Paladin) the
-- disambiguation would need the spec NAME; on this client's three role words
-- that collision is only Warrior Arms-vs-Fury, and BOTH of those land in the
-- same `allowed` bucket, so no name is needed for either. `contested` is a
-- MARKER (the corpus is uncertain about that row) and is deliberately NOT a
-- decline: it is recorded in the diag record so a reader can see which rows
-- rest on our own ruleset statement rather than on a source.
--
-- ROLES. A class with a single row for every role is spelled `roles = { ... }`
-- and answers for any of the three role words; this is what makes the table
-- class-independent, so G2 has an answer for a resolved rogue/hunter and §4's
-- `allowed` rows exist for mage/priest/warlock/druid. An entry that requires a
-- specific role (WARRIOR/PALADIN) is keyed by role directly and answers only
-- that word — the same class at another role has no bucket and is G3.
--
-- SAME-ROLE COLLISION (§3). One class has two specs sharing a role word: a
-- warrior's Arms (irrelevant — a two-hand commitment) and Fury (allowed —
-- shield + one-hander is legal) are both `DAMAGER`, and the role word alone
-- cannot tell them apart. §3 rules that the spec NAME is the disambiguator, and
-- that when it is unavailable the slot is OUT OF SCOPE (fail-closed), never a
-- default bucket. That is `byName` below; an unresolvable name returns nil,
-- which the caller turns into G3's silence.
Verdict.OFF_HAND_BUCKETS = {
	WARRIOR = {
		-- Protection is the era's only warrior TANK spec, so the role word
		-- alone identifies it: no name lookup, no guess.
		TANK    = { shield = "required" },
		-- §4: Arms = irrelevant (two-hand commitment; the off hand is not a
		-- free slot), Fury = allowed (legal, never required). Keyed by the
		-- spec name because the role word is identical for both.
		DAMAGER = { byName = { arms = "irrelevant", fury = "allowed" } },
	},
	PALADIN = {
		TANK    = { shield = "required" },  -- Protection
		HEALER  = { shield = "allowed", contested = true },  -- Holy (contested in corpus; settled to allowed, §4.2)
		-- §4: retribution is a two-hand commitment, exactly like warrior Arms.
		-- The client's role word is unambiguous here: the only paladin
		-- DAMAGER the client names is Retribution (the pack's Shockadin
		-- pick, card t_42499400, is an explicit Gear-for selection on the
		-- Ret tree and never a client spec name), so no name lookup is
		-- needed. A Shockadin's own off-hand policy — W21: Shockadin weapons
		-- "can sometimes include 1-handed weapons" — is a flagged follow-up,
		-- not settled by this row.
		DAMAGER = { shield = "irrelevant" },
	},
	SHAMAN = {
		-- review §4: the shaman row is CONTESTED in our corpus. Marked, not
		-- hidden. A shield is a legitimate off-hand for every shaman role,
		-- so this is `allowed` for all three and the marker never changes a
		-- verdict; `roles` covers all three words at once.
		roles = { shield = "allowed", contested = true },
	},
	-- §4 rows 134-137, the classes with NO shield story of their own. These are
	-- NOT absences: §4 assigns them a bucket, and G2 is what expresses it.
	-- `allowed — holdables only` means an off-hand frill is legal and judged
	-- like-for-like (a shield is refused separately by G1).
	MAGE    = { roles = { shield = "allowed" } },   -- off-hand frills legal; shields refused by G1
	PRIEST  = { roles = { shield = "allowed" } },
	WARLOCK = { roles = { shield = "allowed" } },
	DRUID   = { roles = { shield = "allowed" } },   -- cannot wear a shield at all (G1)
	-- `irrelevant` — the off hand is out of scope for these two specs entirely.
	-- ROGUE's row carries ANOTHER fact beside the shield policy (card
	-- t_1677cd39): `offHandWeapon = true` says the slot the rogue's off hand
	-- actually holds is a WEAPON. That is what made the shipped G2 wrong for an
	-- off-hand weapon candidate — the audit's I3b: "a rogue off-hand is refused:
	-- the off hand is out of scope for ROGUE" — and it is the fact the gate now
	-- reads instead of declining the one item the slot exists for. A SHIELD is
	-- still out of scope for a rogue (G1 fires: the class cannot wear one).
	ROGUE   = { roles = { shield = "irrelevant", offHandWeapon = true } },
	HUNTER  = { roles = { shield = "irrelevant", offHandWeapon = true } },  -- dual-wields; shield remains out of scope
	-- Everything else (a class token we do not know) is genuinely absent ->
	-- no bucket -> G3, which is the correct reason for an unresolved identity.
}

-- ---- Defect 1 (card t_548f0341): is this spec read a REAL specialization? ----
--
-- The client's C_SpecializationInfo returns, for a character with no
-- specialization yet (a live level-22 character, verbatim probe):
--     idx=1  name=Paladin  ROLE=DAMAGER
-- i.e. the spec NAME is the CLASS's own display name and the role is the
-- class's default. That is not a specialization, and treating it as one is the
-- defect: it resolved `PALADIN/DAMAGER = irrelevant` and refused the owner's
-- shield. This predicate is what tells the two apart.
--
-- UNSUBSTANTIATED when the returned name equals the player's own class display
-- name (case-insensitive, trimmed), or when the name is absent or empty.
-- SUBSTANTIATED otherwise — the client returned a real spec name.
--
-- The comparison is against UnitClass("player")'s LOCALIZED first return, passed
-- in by the caller (`classDisplay`), because the name the client hands back is
-- localized too. No English spec name is hardcoded here: a spec named
-- "Retribution" does not equal "Paladin" and is substantiated on every locale.
--
-- A spec whose name is a DIFFERENT real name ("Protection", "Arms", "Fury",
-- "Holy") is substantiated everywhere, including where those words are
-- untranslated from English.
function Verdict.substantiated(spec)
	if type(spec) ~= "table" then return false end
	local name = spec.name
	if type(name) ~= "string" then return false end
	name = name:gsub("^%s+", ""):gsub("%s+$", ""):lower()
	if name == "" then return false end
	local cls = spec.classDisplay
	if type(cls) ~= "string" then
		-- With no class display name to compare against we cannot tell a
		-- class-as-spec read from a real one. Fail closed: treat it as a real
		-- spec name, which keeps today's behaviour (the safe direction — it
		-- cannot newly widen what is judged).
		return true
	end
	cls = cls:gsub("^%s+", ""):gsub("%s+$", ""):lower()
	if cls == "" then return true end
	return name ~= cls
end

-- The spec's shield classification, as one lookup shared by the gate and the
-- diag record (review §6: the bucket survives as (a) the reason string and (b) the
-- diag record). Returns "required" | "allowed" | "irrelevant" | nil, where nil
-- means "the policy could not be resolved for this character" (an unknown
-- class, a role word we do not cover, no readable role, or a same-role collision
-- whose name we could not disambiguate) — the caller turns that into G3.
--
-- The classification is CLASS-INDEPENDENT on purpose (the implementer's build note #2,
-- policy §7): it consults the table and nothing else — no SHIELD_CLASSES, no
-- client API — so a wrong or missing class table cannot change what G4 and G2
-- do. `shield` is a class capability, `bucket` is a spec policy; they are
-- deliberately independent answers.
function Verdict.shieldPolicy(spec)
	if type(spec) ~= "table" then return nil end
	local token, role = spec.class, spec.role
	if type(token) ~= "string" or type(role) ~= "string" then return nil end
	local entry = Verdict.OFF_HAND_BUCKETS[token]
	if type(entry) ~= "table" then return nil end
	local bucket = entry[role] or entry.roles

	-- ---- Defect 1 (card t_548f0341): a CLASS-AS-SPEC read is not authoritative
	--
	-- At level 22 a character has no specialization, so the client
	-- returns the CLASS as the spec name and the class's default role:
	--     idx=1  name=Paladin  ROLE=DAMAGER
	-- Read literally that DAMAGER resolves the PALADIN/DAMAGER bucket
	-- (`shield = "irrelevant"`), and a levelling paladin can then never get a
	-- shield judged — the live defect. An unsubstantiated identity is not a
	-- specialization, so its spec-specific row is not authoritative: the policy
	-- falls back to the CLASS level, where a shield-capable class is `allowed`
	-- (Verdict.shieldCapable — the same class answer G1 uses; no second table).
	--
	-- A SUBSTANTIATED read keeps today's behaviour exactly, including §4's
	-- `DAMAGER = irrelevant` ruling for a real Retribution paladin and the §3
	-- Arms/Fury byName collision (which needs a real name to disambiguate).
	local unsubstantiated = not Verdict.substantiated(spec)
	if unsubstantiated then
		-- A malformed role word is still no role at all -> nil -> G3. The
		-- fallback answers for the three words the CLIENT speaks, nothing else.
		if not CLIENT_ROLES[role] then return nil end
		-- The CLASS-level row when the table carries one (§4 gives MAGE /
		-- PRIEST / WARLOCK / DRUID / SHAMAN / ROGUE / HUNTER a `roles` row that
		-- answers for all three role words). Those rows are class-level already,
		-- so they ARE the fallback — consulting them first is what keeps a
		-- mage's holdable `allowed` and a rogue's off hand `irrelevant` exactly
		-- as before.
		local classRow = entry.roles
		if type(classRow) == "table" then return classRow.shield end
		-- WARRIOR / PALADIN key their rows by role and have no class-level row.
		-- Their spec-specific rows are the ones this card rules not authoritative
		-- for an unsubstantiated read, so the answer comes from the CLASS
		-- CAPABILITY: a class that can wear a shield is `allowed`.
		if Verdict.shieldCapable(spec) then return "allowed" end
		-- The class cannot wear a shield at all; a shield candidate is already
		-- G1 and every other off-hand class is out of scope for a class with no
		-- spec (the rogue's held weapon, the hunter's absent off-hand item).
		return "irrelevant"
	end

	if type(bucket) ~= "table" then return nil end
	-- The one same-role collision (§3): a warrior DAMAGER is either Arms or
	-- Fury, and only the spec name separates them. The name is the client's
	-- own localized string, so it is matched case-insensitively as a substring
	-- ("Arms" inside "Arms Warrior", etc.) — never translated or guessed at.
	-- No name -> nil -> G3 silence, the §3 fail-closed rule.
	if bucket.byName then
		local name = type(spec.name) == "string" and spec.name:lower() or nil
		if name == nil then return nil end
		for needle, cls in pairs(bucket.byName) do
			if name:find(needle, 1, true) then return cls end
		end
		return nil
	end
	return bucket.shield
end

-- Can this class equip a shield at all? A CLASS capability, not a spec policy.
-- Absent from SHIELD_CLASSES -> false -> G1. This is a separate question from
-- shieldPolicy (which answers what the SPEC should be told), and the gate below
-- asks both, in the §5 order.
function Verdict.shieldCapable(spec)
	if type(spec) ~= "table" or type(spec.class) ~= "string" then return false end
	return Verdict.SHIELD_CLASSES[spec.class] == true
end

-- ---- A weapon the SPEC cannot use (card t_1677cd39) -------------------------
--
-- THE MEASUREMENT THIS TABLE ANSWERS. Slice 2's audit (fixtures S3a/S3b) asked
-- whether the dagger lock is per-CLASS or per-SPEC. The answer was measured, not
-- chosen:
--
--   * the spec/role/clientRole triple cannot say it. All three rogue specs read
--     class = ROGUE, role = "melee", clientRole = "DAMAGER": nothing in that
--     triple separates Assassination from Combat.
--   * Verdict.ORDERS agrees — ROGUE is a PURE class there (ONE `melee` order,
--     the role argument ignored, so the order cannot carry a spec either).
--   * Weights.lua agrees twice: ROGUE carries ONE key (`melee`) and the
--     corpus's only rogue pack is rogue-combat.dps, with tabSpecs.ROGUE mapping
--     all three tabs to it. So a per-CLASS "rogues use daggers" rule would
--     contradict the very pack the weights layer is built on — and the card's
--     own premise, that a Combat rogue genuinely uses swords.
--   * the ONE vocabulary in this module that can speak about a spec BY NAME is
--     `Verdict.substantiated` + `bucket.byName` in OFF_HAND_BUCKETS (§3, the
--     warrior Arms/Fury same-role collision). This table uses EXACTLY that —
--     same class-token + role-word key, same `byName` disambiguator, same
--     classDisplay guard, same fail-closed rule. No second taxonomy.
--
-- So the rule is PER-SPEC, and only where the corpus has RULED it:
--
--   Assassination  ROGUE  daggers. Sources: docs/research/deep-dive-weights-
--                  review-2026-10-17.md ("Mutilate needs two daggers";
--                  "Daggers in both hands are required for Mutilate. A
--                  non-dagger off-hand 'upgrade' is a loss for Mutilate
--                  builds"), and the audit's own fixture S3a, which IS a Rogue
--                  Assassination.
--   Combat         NO ROW. The class's only pack (rogue-combat.dps) is the
--                  sword-and-dagger build and this card has no ruling that
--                  narrows it: a dagger that loses to a sword on DPS still
--                  loses for a Combat rogue. That absence is what makes the rule
--                  per-spec rather than per-class, and the battery pins it as a
--                  contrast case.
--   Subtlety       NO ROW. The corpus carries no ruling for it and inventing one
--                  would be the same second-taxonomy defect wearing a different
--                  hat — a claim no source makes. Called out as a known
--                  limitation in the card's report rather than guessed at.
--
-- FAIL-CLOSED, exactly like shieldPolicy: an unsubstantiated read (a levelling
-- rogue whose client returns the class name, or no name at all) resolves NO
-- policy, so no wieldability claim is made and the row keeps the basis it
-- already had.
Verdict.WEAPON_FAMILY_POLICY = {
	ROGUE = {
		-- THE KEY IS THE FOLDED ROLE WORD, not the client literal: on the WEAPON
		-- path `spec.role` is the word the ORDERS table and the WEIGHTS layer both
		-- key this class on ("melee" — Weights.lua's ROGUE.melee is the class's
		-- only pack), and `spec.clientRole` is the separate client literal
		-- ("DAMAGER"). Using the same word the weight pack uses keeps ONE
		-- vocabulary for "which rogue build is this" instead of a third one.
		-- (OFF_HAND_BUCKETS is keyed on the client literal because its caller,
		-- readOffHandSpec, hands over `si.role`; the two tables answer different
		-- questions and each is keyed by the word its own caller carries.)
		melee = { byName = {
			-- The client's own localized spec name, matched as a substring,
			-- case-insensitively — the §3 rule, borrowed whole.
			assassination = { dagger = true },
		} },
	},
}

-- The family set a resolved spec uses, or nil when no policy applies.
-- nil is the ORDINARY answer for every class except the ruled rogue spec, so
-- every unruled row keeps its shipped basis byte-for-byte.
function Verdict.weaponFamilies(spec)
	if type(spec) ~= "table" then return nil end
	local token, role = spec.class, spec.role
	if type(token) ~= "string" or type(role) ~= "string" then return nil end
	local entry = Verdict.WEAPON_FAMILY_POLICY[token]
	local bucket = type(entry) == "table" and entry[role] or nil
	if type(bucket) ~= "table" then return nil end
	-- A spec-specific row is authoritative only when the read IS a real spec
	-- (defect 1, t_548f0341: at level 22 the client returns the class name).
	if not Verdict.substantiated(spec) then return nil end
	if bucket.byName then
		local name = type(spec.name) == "string" and spec.name:lower() or nil
		if name == nil then return nil end
		for needle, set in pairs(bucket.byName) do
			if name:find(needle, 1, true) then return set end
		end
		return nil
	end
	return bucket
end

-- Is this weapon family one the resolved spec uses?
--   true  — yes.
--   false — no: the fact that decides the pair BEFORE the comparator.
--   nil   — no policy resolved, or no family readable: the caller makes NO
--           claim either way (an absent policy must never widen or narrow a row
--           it does not govern).
function Verdict.weaponUsableBySpec(family, spec)
	local set = Verdict.weaponFamilies(spec)
	if set == nil then return nil end
	if type(family) ~= "string" then return nil end
	return set[family] == true
end

-- The two rulings in the PLAYER's words. ONE place, so the ledger and the tests
-- read the same sentence the tip shows. `spec.name` is the client's own
-- localized string, never a hardcoded English spec name.
function Verdict.weaponWieldReason(kind, family, wornFamily, spec)
	local name = "this spec"
	if type(spec) == "table" and type(spec.name) == "string" and spec.name ~= "" then
		name = spec.name
	end
	if kind == "refuse" then
		return "not judged: a " .. tostring(family) .. " is not a weapon " .. name .. " uses"
	end
	return "upgrade: " .. name .. " uses a " .. tostring(family)
		.. ", and your " .. tostring(wornFamily) .. " cannot serve this spec"
end

-- Does this character's OFF HAND hold a WEAPON (a dual-wielder's slot)?
--
-- A CLASS capability, like shieldCapable, not a spec policy — and deliberately
-- WITHOUT a substantiated guard: a level-22 rogue with no spec still dual-wields,
-- and the sentence this answers ("the off hand holds an off-hand weapon", the
-- rogue's own comment in OFF_HAND_BUCKETS since Tier B) was always a class fact.
function Verdict.offHandHoldsWeapon(spec)
	if type(spec) ~= "table" or type(spec.class) ~= "string" then return false end
	-- A Fury warrior dual-wields the same way a rogue does, so its off hand
	-- holds a weapon. The class bucket says otherwise for WARRIOR (a Protection
	-- warrior's off hand holds a shield), and that bucket is the right answer
	-- for every other warrior spec — so the spec decides it, not the class.
	if spec.class == "WARRIOR" then
		if spec.weightsKey == "fury" then return true end
		if type(spec.name) == "string" and Verdict.substantiated(spec)
			and spec.name:lower():find("fury", 1, true) then
			return true
		end
	end
	local entry = Verdict.OFF_HAND_BUCKETS[spec.class]
	if type(entry) ~= "table" or type(entry.roles) ~= "table" then return false end
	return entry.roles.offHandWeapon == true
end

-- The off-hand gate. Pure: every input is an argument, nothing is read from
-- the environment. Returns nil (judge this row normally) or a decline reason
-- string (the row is UNKNOWN with that reason, no marker, no tip).
--
--   candLoc  — the CANDIDATE's equip-location token (INVTYPE_*, or nil)
--   wornLoc  — the WORN slot-17 item's equip-location token (or nil: empty)
--   mainLoc  — the WORN main-hand (slot 16) item's token (or nil)
--   spec     — { class = token, role = "TANK"|"HEALER"|"DAMAGER"|nil,
--                name = the spec name or nil } — nil means "not resolved"
--
-- Order is the §5 table's, top to bottom: G0 (structural, the slot is closed)
-- -> G5/G6 (not an off-hand candidate — token rules, no spec needed) -> G1 (the
-- class cannot wear a shield) -> G3 (no spec could be resolved) -> G4 (the two
-- sides are different off-hand classes) -> G2 (the spec says the slot is out of
-- scope) -> the required-shield declines -> nil.
--
-- Two properties are load-bearing and must survive any future edit:
--   * G4 (§7) fires on TOKEN INEQUALITY ALONE. It consults neither the spec
--     bucket nor any client API, and it is deliberately NOT gated behind the
--     class-capability check: the guarantee "the off-hand slot never receives
--     UPGRADE against a worn item of a different off-hand class" holds for the
--     mage and the rogue exactly as it holds for the warrior (the implementer's build
--     note #2). A wrong bucket or a missing class table cannot weaken it.
--   * Every decline returns a NAMED string from REASON, so the diag ledger can
--     say which rule fired. A decline with no name is not auditable.
function Verdict.offHandGate(candLoc, wornLoc, mainLoc, spec)
	if type(candLoc) ~= "string" then return nil end
	if not Verdict.OFF_HAND_TOKENS[candLoc] then
		-- Not an off-hand candidate at all (a two-hander, a ranged weapon,
		-- armour, trade goods): not this function's business. The caller's own
		-- scope split decides. The two exceptions are the weapon-shaped tokens
		-- the §5 table DOES name:
		--   G5 — statically main-hand-only.
		--   G6 — positionally undetermined: a one-hander worn in the off hand
		--        is a WEAPON, which is Tier C's slot, not a shield replacement.
		if candLoc == "INVTYPE_WEAPONMAINHAND" then return REASON.G5 end
		if candLoc == "INVTYPE_WEAPON" then return REASON.G6 end
		return nil
	end

	-- G0 — the worn MAIN HAND holds a two-hander: slot 17 is structurally
	-- closed. Checked before the spec gate so the reason is structural.
	if type(mainLoc) == "string" and Verdict.TWO_HAND_TOKENS[mainLoc] then
		return REASON.G0
	end

	-- G1 — the candidate is a shield and this class cannot equip one in this
	-- era (review §3: there is no proficiency API to ask, so the class table IS
	-- the answer). Named here rather than left to the eligibility gate, so the
	-- ledger records WHY the shield was declined instead of relying on an
	-- untested CanUseItem to suppress it silently.
	--
	-- The guard on a readable class token matters: G1 asserts something about
	-- the CLASS, so with no class to read we know nothing and must fall through
	-- to G3's silence (§3 fail-closed), not name a reason we cannot justify.
	-- In production `class` always comes from UnitClass and survives a failed
	-- spec read, so this only excludes the wholly-unresolved shape.
	if candLoc == "INVTYPE_SHIELD" and type(spec) == "table"
		and type(spec.class) == "string"
		and not Verdict.shieldCapable(spec) then
		return REASON.G1
	end

	-- G3 — the spec gate. The bucket key is class token + role word, and BOTH
	-- must be present: a nil spec (the client read failed — review §3 fail-closed)
	-- or a missing role word declines. Never a default bucket.
	local bucket = Verdict.shieldPolicy(spec)
	if bucket == nil then return REASON.G3 end

	-- G2 — the spec says the off hand is out of scope for it (the rogue's off
	-- hand holds an off-hand *weapon*; the hunter has no off-hand item in this
	-- era). Design §5 puts G2 ahead of G4, and that ordering is the honest one:
	-- for a rogue the slot is a weapon slot, so "out of scope for this spec" is
	-- a more accurate answer than "these two off-hand classes are incomparable",
	-- even when the worn slot happens to be filled. The §7 no-UPGRADE guarantee
	-- is satisfied either way — G2 declines unconditionally.
	--
	-- CARD t_1677cd39 AMENDS THAT REASON for the one candidate the sentence
	-- contradicts. "The off hand is out of scope for ROGUE" is right about a
	-- SHIELD and wrong about an OFF-HAND WEAPON: the rogue's slot is a weapon
	-- slot, and refusing the item the slot exists for is the audit's I3b. So G2
	-- keeps its meaning for every candidate except the class's actual off-hand
	-- content, which is then judged on the weapon comparator like-for-like. The
	-- §7 guarantee is untouched: G0 (a two-hander in the main hand) still closes
	-- the slot first, G1 still refuses a shield the class cannot wear, G4 still
	-- refuses a worn item of a different off-hand class, and no path here can
	-- emit UPGRADE on its own — it only declines to decline.
	if bucket == "irrelevant" then
		local slotWeapon = Verdict.OFF_HAND_WEAPON_TOKENS[candLoc] == true
			and Verdict.offHandHoldsWeapon(spec)
		if not slotWeapon then return REASON.G2 end
	end

	-- G4 — worn slot 17 is FILLED with an item of a different off-hand class
	-- than the candidate. THE GUARANTEE (§7). Token inequality alone; no
	-- bucket, no API, no class table. Note the order: this runs BEFORE the
	-- bucket-specific required-shield rule below and is NOT gated behind the
	-- class-capability check, so it fires for every class — a mage's worn
	-- off-hand weapon against a bag holdable is declined the same way a
	-- warrior's worn shield against a bag holdable is.
	if type(wornLoc) == "string" and Verdict.OFF_HAND_TOKENS[wornLoc]
		and wornLoc ~= candLoc then
		return REASON.G4
	end

	-- G6 (second half) — the worn slot 17 holds a positional one-hander: the
	-- client resolved it as an off-hand weapon, which is Tier C's slot, not a
	-- shield replacement.
	if type(wornLoc) == "string" and wornLoc == "INVTYPE_WEAPON" then
		return REASON.G6
	end

	-- The required-shield declines. Only meaningful when a shield is MANDATED:
	-- then a candidate that is not a shield — the holdable or the off-hand
	-- weapon (a two-hander is already G0/G5 above) — is declined with the same
	-- §5 G4 string, because the player's own words for it are the three-way
	-- incomparability, not a fourth invented sentence. This is what stops a
	-- protection warrior being told to drop his shield for a +Strength frill
	-- into an EMPTY off-hand slot (the generic "slot is empty, so this fills it"
	-- UPGRADE would otherwise fire).
	if bucket == "required" then
		if candLoc == "INVTYPE_HOLDABLE" or candLoc == "INVTYPE_WEAPONOFFHAND" then
			return REASON.G4
		end
	end

	return nil
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Tier C (t_b058b5df) — WEAPONS, judged on tooltip-read DPS.
--
-- ⚠ THE RULING BELOW WAS SUPERSEDED ON 2026-10-13 (card t_984bc8ac). Kept,
-- not deleted, so the history stays legible:
--
--   RULED (2026-10-04), the owner: "Read the numbers. Order by prose. No stat
--   weight anywhere. … No per-stat multiplier is used, invented, hard-coded or
--   imported (AC-G)." He SUPERSEDED it on 2026-10-13: "Supersede. Ship card 2
--   to your spec." Per-class/spec weights now ship (Weights.lua), and the
--   ARMOUR/stat comparator consults them in its trade-off arm — see the
--   weighted resolution layer above.
--
-- WHAT THE SUPERSEDE DOES NOT CHANGE, which is why the ruling is quoted here
-- inside the WEAPON block: a weapon is still judged on the DPS the CLIENT
-- PRINTS. The damage range, the speed and the DPS are values the CLIENT
-- PRINTS on the item's own tooltip — read them, do the arithmetic the client
-- already shows, and compare. The weighted layer is reached from
-- Verdict.evaluate's STAT arm only: no weapon verdict passes through it, and
-- no per-stat weight is applied to a weapon (AC-G). The one place a
-- class-specific rule appears is W1, and it is a boolean MANDATE (this spec is
-- built around a shield), not a weight.
--
-- Why a weapon needs its own reader (AC-B): the armour/stat comparator reads
-- lines shaped `+12 Agility`. A weapon's tooltip carries three shapes the
-- existing parser cannot see, all confirmed on the sister project
-- (statforge-app/src/lib/itemParser.ts:388) and the reference's own reader
-- (ForeverGear Weapon.lua:125-206):
--     "1 - 3 Damage"            the damage RANGE
--     "Speed 1.90"              the decimal SPEED
--     "(1.05 damage per second)" the parenthesised DPS
-- and the dashes come in three characters (- – —). `Verdict.lua:174`'s
-- integers-only pattern (`^%s*[%+%-%s]*(%d+)%s+(%a+)$`) matches none of them.
-- ═══════════════════════════════════════════════════════════════════════════

-- A secret value must never be read, compared, or arithmetic'd on (the
-- addon-disarmament regime; Forever inherits secrets and an operation on one
-- RAISES). This is the exact guard the card asks to be named (evidence item 6)
-- and the shape the project already uses (Verdict.lua:617, and the reference's
-- `safeIsSecret`, ForeverGear Weapon.lua:11-18): pcall the client predicate,
-- and treat "it raised" or "no predicate" as NOT secret so an older client
-- still works. Kept local to the weapon reader — it is the only place here
-- that touches a freshly-parsed number.
local function isSecretValue(v)
	if type(issecretvalue) == "function" then
		local ok, r = pcall(issecretvalue, v)
		if ok and r then return true end
	end
	return false
end

-- ═══════════════════════════════════════════════════════════════════════════
-- THE DAMAGE-RANGE GRAMMAR — one definition, two spellings (card t_d5c915f2)
--
-- A weapon's printed damage line is
--     <min> - <max> [<school>] Damage
-- ("12 - 22 Arcane Damage", "19 - 36 Damage") and the school word is OPTIONAL:
-- a physical weapon prints none, a wand or a staff prints the school of its
-- damage. The owner's own hover (a Lesser Magic Wand over a Novice's Practice
-- Wand) showed why the two halves of this reader have to agree: parseWeaponLine
-- read the range and the speed out of "12 - 22 Arcane Damage  Speed 1.50"
-- correctly, but isWeaponChrome — the ONE test that may drop a line — knew only
-- the school-LESS spelling, so the line stayed in the stat list, nothing could
-- classify it, and the pair read UNKNOWN with the numbers already in hand.
--
-- So the grammar is declared HERE, once, in the two spellings the Lua pattern
-- engine needs: `read` captures the two numbers, `bare` is the same shape
-- without captures for stripping. The SCHOOLS are DATA: a new school is one
-- line in the table below, never a second pattern somewhere else.
-- parseWeaponLine READS through `read`; stripWeaponChrome STRIPS through `bare`
-- and WEAPON_DAMAGE_SCHOOLS. The reader and the stripper cannot drift apart
-- again, because there is one grammar and one school list between them.
-- ═══════════════════════════════════════════════════════════════════════════
local WEAPON_RANGE = {
	read = "(%d+)%s*%-%s*(%d+)",   -- low, high
	bare = "%d+%s*%-%s*%d+",       -- the same shape, no captures
}

-- The schools a damage range — or the parenthesised damage-per-second line — can
-- name, lower-case because every strip runs on a lower-cased line. "physical"
-- is in the list for the spelling that names the physical school explicitly
-- instead of printing none. An UNKNOWN school word is deliberately NOT chrome:
-- the line then stays in the stat list and the pair fails closed, which is the
-- honest answer for a school this reader has never been shown.
local WEAPON_DAMAGE_SCHOOLS = {
	"arcane", "fire", "frost", "shadow", "nature", "holy", "physical",
}

-- The parenthesised damage-per-second shape ,  the school-less spelling every
-- client prints ("(11.3 damage per second)") and the school-named variant some
-- clients print ("(11.3 Arcane damage per second)"). `capture` selects the
-- READER's spelling (the number in a capture) or the STRIPPER's (no capture), so
-- ONE builder produces both halves and they cannot disagree about which DPS lines
-- exist. `school == ""` is the school-less spelling, with the looser `%s*` the
-- older pattern used before the word "damage".
local function weaponDpsPattern(school, capture)
	local num = capture and "([%d]+[%.%,]?%d*)" or "[%d]+[%.%,]?%d*"
	local mid = school == "" and "%s*damage" or "%s+" .. school .. "%s+damage"
	return "%(" .. num .. mid .. "%s+per%s+second%)"
end

-- ═══════════════════════════════════════════════════════════════════════════
-- ON-HIT PROCS — a shape that is neither chrome nor a stat (card t_d5c915f2,
-- from the operator's own live test of a Fishing Pole)
--
--     Chance on hit: Sear the target with a vortex of blazing wind, dealing
--     39 to 59 Holystorm damage.
--
-- Three separate questions, and the answers are deliberately different:
--
--   1. Is it CHROME? No. It is not the weapon's own damage arithmetic, so the
--      total strip must keep it — dropping it would hide the very fact the
--      answer has to disclose.
--   2. Is it the weapon's DAMAGE? No, and this is a real defect the exclusion
--      below closes: a proc's damage range is a second range on the same
--      tooltip, and the reader used to take whichever range it saw first. The
--      dash spelling ("dealing 5 - 10 Fire damage") was read as the weapon's own
--      5-10 range, and with a "Speed" line present weaponDPS invented a 3.75 dps
--      the client never printed. The "to" spelling ("39 to 59") is invisible to
--      the reader for the same reason it is invisible to the strip: the range
--      grammar is a dash, and a proc range must never become the weapon's dps,
--      whichever way it is spelled. So a proc line is REFUSED by parseWeaponLine
--      outright, in both spellings — the fix is the refusal, not a second range
--      pattern.
--   3. Does it SUPPRESS the pair? That is the verdict-philosophy call, and it is
--      made on the weapon path only (compareWeapon): an on-hit effect carries no
--      comparable stat and no comparable arithmetic, so it cannot be priced, and
--      refusing the whole weapon for it makes the advisor silent on every proc
--      weapon in the game. The pair is therefore judged on what IS comparable —
--      the printed damage arithmetic and the stat lines — and the proc is NAMED
--      as unpriced on the answer, which is the honest form of "we read it and
--      cannot price it". Armour rows keep today's doctrine untouched: this card
--      is the weapon pass.
--
-- The recogniser is the PREFIX, not the sentence: the wording after "Chance on
-- hit:" varies per item ("Sear the target ...", "to heal you", "to gain 20 attack
-- power") and no list of effect sentences survives contact with real data. An
-- optional "Equip:" lead-in is accepted because some clients print it that way.
local function weaponOnHitLine(line)
	if type(line) ~= "string" then return false end
	-- Colour escapes first: the tooltip's own read can carry them, and a
	-- coloured prefix must classify the same as a plain one.
	local low = line:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	low = low:gsub("^%s+", "")
	local rest = low:match("^equip:%s*(.*)$")
	if rest ~= nil then low = rest end
	return low:match("^chance on hit") ~= nil
end

-- ENCHANTS — named, never a blocker, never priced (card t_c65cc350)
--
--     Enchanted: Weapon Damage +5
--
-- The owner's weapon carries this line, and card t_fc11dd1c measured what it is
-- worth in the printed arithmetic: NOTHING. The live tooltip of that Wolfsbane
-- prints 69-105 / 25.6 with the enchant and the template's own 69-105 / 25.6
-- without it, and 25.6 is exactly (69+105)/2/3.40 — so the printed range EXCLUDES
-- the enchant, and the +5 is not stated by the client as a comparable number.
--
-- t_fc11dd1c therefore refused the pair and named the side. That measurement
-- STANDS; what the owner overturned on 2026-11-15 is its consequence:
--
--   "an enchant line is never a classification blocker and never priced. Judge
--    the items; name the enchant as present-but-unpriced, with the side that
--    carries it — the proc doctrine, applied to enchants. It comes out of the
--    stat list like chrome and into the disclosure like a proc."
--
-- The enchant sat on the owner's EQUIPPED weapon, so failing closed meant every
-- main-hand comparison on that character refused and the advisor went silent on
-- its primary slot. So, exactly as for an on-hit proc:
--
--   1. Is it CHROME? No — `isWeaponChrome` is NOT widened, and its totality rule
--      is untouched. This is its OWN recogniser; the enchant is removed from the
--      stat side by weaponDisclosureLines below, beside the proc, not by the
--      chrome strip.
--   2. Is it the weapon's ARITHMETIC? No. `+5 / speed` is computable, and that is
--      precisely why it is refused: the ruling is that an enchant is never
--      priced, because the printed range excludes it and adding a contribution
--      the client did not print would invent a comparable number. parseWeaponLine
--      refuses the line outright, so a payload spelled like a range
--      ("Enchanted: 5 - 10 Damage") can never become the weapon's range or dps.
--   3. Is it a STAT? No. The worn side's additive enchant fold (t_ea70928d) is
--      the ARMOUR rule and stays where it is; on the weapon path the line is out
--      of the side the parse judges, so it can neither be folded into the score
--      nor reach the suppression channel.
--   4. Does it SUPPRESS the pair? No. It is NAMED on the answer, with the side
--      that carries it — "present but unpriced", the honest form of "we read it
--      and cannot price it", and the same shape as the on-hit clause. (One
--      later exception, still not a suppression: on the healer weapon seam an
--      enchant that may change healing keeps the pair away from the healer
--      model, and the verdict stays the stat-priority one with the cause
--      printed — see Verdict.healingEnchant.)
--
-- The recogniser is the PREFIX, like the proc's: what follows "Enchanted:" varies
-- per enchant (a stat, a weapon damage, a spell power) and no list of payloads
-- survives contact with real data. Only the prefix is contractual. The payload
-- is never turned into a number — that is what "never priced" means — but since
-- the healer weapon seam (Review round 2 on #63) it IS read for one yes/no
-- question: could it change healing (Verdict.enchantMayHeal)? Anything that
-- question cannot place counts as "could", so an unknown payload can only keep
-- a pair amber, never turn it green.
local function weaponEnchantLine(line)
	if type(line) ~= "string" then return false end
	-- Colour escapes and case are transparent, exactly as in the proc recogniser:
	-- the tooltip's own read can carry "|cff00ff00Enchanted: ...|r".
	local low = line:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	low = low:gsub("^%s+", "")
	return low:match("^enchanted%s*:") ~= nil
end

-- Parse one tooltip line for weapon numbers. Returns a table of whichever of
-- {minDamage, maxDamage, speed, dps} the line carries, or nil if it carries
-- none. `line` may be a plain string; a `nil`/secret/non-string reads as no
-- values (never a fabricated 0 — AC-C).
--
-- The dashes: the range match accepts hyphen-minus, en-dash and em-dash
-- explicitly (-, –, —). `%s*%-%s*` covers the ASCII hyphen; the en/em dash are
-- matched by literal too. One pattern, three characters — the fixture proves
-- all three (AC-B).
local function parseWeaponLine(line)
	if type(line) ~= "string" or isSecretValue(line) then return nil end
	-- An ON-HIT PROC line is never the weapon's own damage arithmetic, in either
	-- range spelling (see the block above): refusing it here is what stops a
	-- proc's "dealing 5 - 10 Fire damage" from becoming the weapon's dps.
	if weaponOnHitLine(line) then return nil end
	-- An ENCHANT line never is either (card t_c65cc350): "+5 / speed" would be
	-- computable, and that is exactly why the ruling forbids it — the printed
	-- range excludes the enchant, so a contribution added here would be a number
	-- the client never stated. Refusing the line also means a payload spelled
	-- like a range ("Enchanted: 5 - 10 Damage") cannot arm a weapon with a range
	-- and a dps it does not have.
	if weaponEnchantLine(line) then return nil end
	-- Normalise the dash characters to the ASCII hyphen BEFORE matching.
	-- patterns match BYTES, so a character class cannot hold the multi-byte
	-- UTF-8 en-dash (E2 80 93) / em-dash (E2 80 94) as a single element — the
	-- class would match one byte at a time and the range match would fail.
	-- Rewriting the two sequences explicitly is what makes AC-B's "three dash
	-- characters" fixture pass on all three.
	local trimmed = line:gsub("\226\128\147", "-"):gsub("\226\128\148", "-")
		:gsub("^%s+", ""):gsub("%s+$", "")
	if trimmed == "" then return nil end
	local out = nil

	-- Damage RANGE: "1 - 3 Damage", "12 - 22 Arcane Damage" (dashes now
	-- normalised to '-'). Read through the ONE grammar declared above: the
	-- pattern anchors on the two numbers and a dash, so the optional school
	-- word between them and the word "damage" changes nothing here — and it is
	-- the same shape stripWeaponChrome removes from the stat side, which is what
	-- keeps the reader and the stripper from drifting apart (card t_d5c915f2).
	local lo, hi = trimmed:match(WEAPON_RANGE.read)
	if lo and hi then
		local a, b = tonumber(lo), tonumber(hi)
		if a and b then
			if a > b then a, b = b, a end   -- low<->high, tolerate reversed input
			out = out or {}
			out.minDamage, out.maxDamage = a, b
		end
	end

	-- SPEED: "Speed 1.90". The 0.5–10 window is a parse disambiguator,
	-- not a scoring weight: Classic weapon tooltips print 1.00–4.00, and
	-- a number outside that window is not a weapon speed. Read the number
	-- after the word "speed"; if the line is the "Speed" word on the left
	-- column with the value on the right (the reader joins columns), the
	-- search still finds it.
	local sp = trimmed:lower():match("speed%s*:?%s*([%d]+[%.%,]?%d*)")
	if sp then
		local v = tonumber((sp:gsub(",", ".")))
		if v and v >= 0.5 and v <= 10 then
			out = out or {}
			out.speed = v
		end
	end

	-- Parenthesised DPS: "(1.05 damage per second)", and the school-named
	-- spelling through the same builder the strip uses (card t_d5c915f2).
	local lowTrim = trimmed:lower()
	local dps = lowTrim:match(weaponDpsPattern("", true))
	if not dps then
		for _, school in ipairs(WEAPON_DAMAGE_SCHOOLS) do
			dps = lowTrim:match(weaponDpsPattern(school, true))
			if dps then break end
		end
	end
	if dps then
		local v = tonumber((dps:gsub(",", ".")))
		if v then
			out = out or {}
			out.dps = v
		end
	end

	return out
end

-- Read a whole weapon side (a list of raw lines) into a single numbers table.
--   { minDamage, maxDamage, speed, dps }  — only the fields the tooltip carried
-- Any secret/unreadable line contributes nothing; missing stays missing.
local function weaponNumbers(lines)
	if type(lines) ~= "table" then return nil end
	local acc = {}
	for _, line in ipairs(lines) do
		local one = parseWeaponLine(line)
		if one then
			if one.minDamage and acc.minDamage == nil then
				acc.minDamage, acc.maxDamage = one.minDamage, one.maxDamage
			end
			if one.speed and acc.speed == nil then acc.speed = one.speed end
			if one.dps   and acc.dps   == nil then acc.dps   = one.dps   end
		end
	end
	if next(acc) == nil then return nil end
	return acc
end

-- Compute a comparable DPS from a numbers table. Prefer the value the CLIENT
-- PRINTS (the parenthesised "damage per second"); fall back to (min+max)/2 /
-- speed — arithmetic on what the client prints, not a weight. Returns nil when
-- the inputs are not all known (never a fabricated 0 — AC-C).
local function weaponDPS(numbers)
	if type(numbers) ~= "table" then return nil end
	if numbers.dps ~= nil then return numbers.dps end
	if numbers.minDamage ~= nil and numbers.maxDamage ~= nil and numbers.speed ~= nil
		and numbers.speed > 0 then
		return ((numbers.minDamage + numbers.maxDamage) / 2) / numbers.speed
	end
	return nil
end

-- The DPS comparator. Strictly-greater on the candidate side is UPGRADE;
-- strictly-less is NOT_UPGRADE; equal is NOT_UPGRADE (the armour comparator's
-- rule, EQUAL is never an upgrade). Returns verdict, reason, tie, where `tie`
-- is the branch it took ("more" | "less" | "equal" | "fills" |
-- "unknown-candidate" | "unknown-worn"). `tie` exists so a caller can react to
-- WHICH claim was made without matching on the player-facing sentence: the
-- weapon path's equal-claim gate (card t_ee04ad6d) is the one caller that does,
-- and a reason string is for the player, not a control-flow token.
--
-- `wornSlotFilled` (the gate round 1, defect D1) disambiguates the two causes of
-- "no readable numbers on the worn side":
--   * false/nil — the row's slot holds NOTHING, an EMPTY slot: a legitimate
--     free fill.
--   * true — the slot HOLDS something whose tooltip yielded no parseable
--     numbers (a secret value, an unparseable shape, an API that returned
--     nothing). That is a comparison we cannot make: UNKNOWN, never a
--     fabricated UPGRADE (AC-C: "a missing value must read as missing").
-- The pre-fix code inferred this from `next(wornNumbers)`, but `wornNumbers`
-- is nil in BOTH cases, so the guard could never fire and an unreadable WORN
-- item read "UPGRADE — fills the weapon slot". The caller owns `wornLink` and
-- therefore owns this fact; the comparator takes it as an argument rather than
-- re-deriving it (no client read here — this module stays pure).
-- `_spec` (card t_ce1c4a4f, A4) is the row's spec, and it is NOT read here: this
-- comparator decides on two sets of printed numbers, and a situation cannot
-- change what 25.6 vs 24.1 dps means. It rides along so the weapon-dps path does
-- not LOSE the spec at its last seam — the same rule that keeps `cmpSpec` whole
-- above — and so a future arbitration on this path receives a spec that already
-- carries the context instead of one that silently defaults. The leading
-- underscore is the luacheck-visible statement that it is deliberately unread.
local function compareDPS(candNumbers, wornNumbers, wornSlotFilled, _spec)
	local c = weaponDPS(candNumbers)
	local w = weaponDPS(wornNumbers)
	if c == nil then
		return "UNKNOWN", "cannot read the weapon's damage-per-second", "unknown-candidate"
	end
	if w == nil then
		if wornSlotFilled or (type(wornNumbers) == "table" and next(wornNumbers) ~= nil) then
			return "UNKNOWN", "cannot read the worn weapon's damage-per-second", "unknown-worn"
		end
		return "UPGRADE", "upgrade: fills the weapon slot", "fills"
	end
	if c > w then
		return "UPGRADE", ("upgrade: more weapon damage per second (%.2f vs %.2f)"):format(c, w), "more"
	elseif c < w then
		return "NOT_UPGRADE", ("less weapon damage per second (%.2f vs %.2f)"):format(c, w), "less"
	end
	return "NOT_UPGRADE", ("equal weapon damage per second (%.2f)"):format(c), "equal"
end

-- (card t_d5c915f2) THE EQUAL CLAIM ON THE SPELL-LED FALL-THROUGHS.
--
-- The melee branch of compareWeapon has refused to claim "equal weapon damage per
-- second" across a measurable Hit or Crit gap since card t_ee04ad6d, through
-- Verdict.beyondResolution. The two SPELL-led fall-throughs did not: when the
-- stats are level on the role's own order (or the worn weapon carries no stat at
-- all) and the candidate's only remaining difference is a word that order does
-- not carry, compareDPS answered alone — and its "equal" branch is a confident
-- claim about two weapons, one of which can be measurably better on Hit or Crit.
-- Card t_7ddbb60a found it on PR #75; it is absorbed here because it is the same
-- question the wand defect asked: what does a weapon's tooltip actually let you
-- compare?
--
-- SAME ONE EPSILON, NO SECOND THRESHOLD: this spends Verdict.beyondResolution and
-- Verdict.equalClaimReason — the predicate and the sentence the melee branch
-- already uses — so the step is still levelWithinResolution's 0.7 / 0.5 rating
-- and a sub-step difference still reads equal. It takes the parsed stat tables
-- the caller already has (they are parsed on every stat-led row), so it adds no
-- parse to the hover path.
--
-- The melee branch keeps its own inline block: card t_ee04ad6d's mutation leg
-- pins that block's exact source, and it spends the same two public functions,
-- so the rule has one definition and two call sites rather than two rules.
local function equalClaimOnStats(verdict, reason, tie, candStats, eqStats, spec)
	if tie ~= "equal" then return verdict, reason end
	local hidden = Verdict.beyondResolution(candStats, eqStats)
	if hidden ~= nil then return "UNKNOWN", Verdict.equalClaimReason(hidden) end
	-- ── AND THEN THE PRICED WORDS (card t_33dd248c, the DD-2 re-cut) ──────────
	-- The refusal above is card t_d5c915f2's, and it keeps PRIORITY exactly as
	-- merged: a gap the tooltip can measure but the basis in force cannot PLACE
	-- (Hit, Crit) still declines and names the word. It is not widened here.
	--
	-- What it does not cover is a word the pair's OWN PACK PRICES. DD-2
	-- (card t_4e1e1b1d) gave Healing and the six school powers words, and
	-- t_8575389a gave the damage half of the combined sentence its own word, so
	-- an "of Healing" weapon now parses to Healing 34 + SpellDamage 11 instead of
	-- suppressing the item. Those words are outside every class ORDER, so the
	-- dominance walk above could not see them and the row fell through to the
	-- DPS tie-break — where two weapons that tie on damage per second were
	-- called "equal weapon damage per second" while one of them carried +34
	-- Healing. That equality is FALSE, and it is the same defect class
	-- t_d5c915f2 closed for Hit/Crit, one word family further along.
	--
	-- So the pair goes to the ONE weighted layer `Verdict.evaluate` already
	-- spends (weightedResolution): the pack decides, or nothing does. No second
	-- threshold, no second price table, no new word list — a word no table
	-- prices (SpellDamage has no weight key by the owner's ruling) contributes 0
	-- and leaves the equal claim standing, which is what AC-E of t_8575389a
	-- already requires of a pack that prices a word at 0.
	local pv, pr = weightedResolution(candStats, eqStats, spec)
	if pv ~= nil then return pv, pr end
	return verdict, reason
end

-- The weapon gate (§5.1 shape rules) — the ONLY class-specific rule in Tier C,
-- and it is a boolean mandate, not a weight. Returns a named REASON for a
-- decline, or nil to judge normally.
--   candLoc — the candidate's equip token (must be a WEAPON_TOKEN)
--   offLoc  — the WORN off-hand (slot 17) item's equip token, if any
--   spec    — { class = <token> } (class always available; role may be nil)
--
-- W0 — the candidate is a two-hander and slot 17 is OCCUPIED. Wearing it
--      displaces the off-hand item too, so the true delta is not cand vs main;
--      the scoping doc (t_97a8ea03 §5.1) rules that case UNKNOWN: "UPGRADE is
--      wrong. The 2H displaces the off-hand too ... For slice 1: UNKNOWN."
-- W1 — the spec is built around a shield (the shared §4 `required` bucket) and
--      the candidate is a two-hander: the reference's own `profileRequiresShield`
--      block (ForeverGear ProfileRules.lua:313-316), mirrored — this is the
--      "forceMainhand" shape the card's AC-D points at, applied to the weapon
--      family rather than a second off-hand policy.
function Verdict.weaponGate(candLoc, offLoc, spec)
	if type(candLoc) ~= "string" or not Verdict.WEAPON_TOKENS[candLoc] then
		return nil
	end
	-- The CANDIDATE question: does wearing THIS item close the off-hand?
	-- `OFFHAND_CLOSING_TOKENS` — one token, INVTYPE_2HWEAPON (card t_e6103123).
	-- NOT `TWO_HAND_TOKENS`: that four-token set answers G0's WORN-MAIN-HAND
	-- question (a bow/gun/thrown in the main hand really does close slot 17)
	-- and reusing it here is exactly defect B1 — a ranged candidate in slot 18
	-- was refused with W0 for displacing an off-hand it never touches.
	local isTwoHand = Verdict.OFFHAND_CLOSING_TOKENS[candLoc] == true
	if not isTwoHand then return nil end

	-- W0 — the off-hand is occupied (by any off-hand item: a shield, a holdable
	-- or an off-hand weapon), so a two-hander takes it too. Checked FIRST: the
	-- displacement is a structural fact about the item, independent of the
	-- class, and it is the case §5.1's table rules explicitly.
	if type(offLoc) == "string" and offLoc ~= "" then
		return REASON.W0
	end

	-- W1 — the off-hand is FREE, but the spec is built around a shield, so a
	-- two-hander has no business here. The test is the SHARED spec policy
	-- (Verdict.shieldPolicy == "required", the same bucket Tier B's gate reads),
	-- NOT the bare class: a Fury warrior is `allowed`, not `required`, so a 2H
	-- into his empty off-hand is judged normally — only a protection warrior /
	-- paladin (TANK) declines here. A missing/unresolvable spec is NOT a
	-- mandate: fall through and judge (the DPS comparator still runs), which is
	-- the fail-open side of "silence is not harmful" for a two-hander.
	if Verdict.shieldPolicy(spec) == "required" then
		return REASON.W1
	end

	return nil
end

-- Read a weapon side end-to-end from raw tooltip lines and produce the verdict
-- the scan stores. `wornNumbers` nil (or an empty table) is an EMPTY slot.
-- Exposed so the scan AND the tests drive the same comparison logic.
Verdict.weaponNumbers = weaponNumbers
Verdict.weaponDPS = weaponDPS
Verdict.compareDPS = compareDPS
-- (The role-aware side of Tier C — Verdict.weaponStatLed / compareWeapon and the
-- stat-side view Verdict.weaponStatLines — is defined below, beside the rule it
-- implements. Those two are set as function FIELDS on the table at their own
-- definition site; nothing here reads a local declared later in this chunk.)
-- ───────────────────────────────────────────────────────────────────────────
--
-- THE DEFECT (found by the owner on his live priest, 2026-10-13). His hover:
--
--   Touchstone: UPGRADE — more weapon damage per second (5.90 vs 5.80)
--   -2 Int, -4 Spell Power, +1 Str vs Makeshift Stormcaller
--
-- A main-hand mace carrying no caster stat was called an UPGRADE over a staff
-- with +2 Intellect and +4 spell damage, on 0.10 weapon DPS. `compareDPS` above
-- takes no role and no stats and cannot: it reads two DPS numbers and nothing
-- else. The stats were PARSED (they are in the delta line) and did not
-- participate in the verdict. For a caster the weapon is a STAT STICK and
-- tooltip DPS is close to irrelevant, so the verdict was simply decided on the
-- wrong basis.
--
-- THE RULE (the card's, and why it is not a weighted sum):
--   * a MELEE role keeps DPS as the basis — what a warrior is told does not
--     change, byte-for-byte, reason string included (AC-B);
--   * a SPELL role is judged on the CASTER STATS by the SAME stat comparison
--     the armour path already uses (dominance over the relevance set, then the
--     weighted layer), so "DPS must not outvote a real caster-stat difference"
--     holds absolutely — DPS is not an input at all;
--   * DPS is kept ONLY as the TIE-BREAK: when the two weapons' stats are level
--     on every term (or neither weapon carries one), the stats cannot decide and
--     today's DPS comparator answers, with today's exact reason string.
--
-- Option (b) of the card — "DPS kept as a minor term that cannot overturn a
-- caster-stat advantage" — is what this is, implemented as an exact
-- fall-through rather than a weighted sum. Why not a weighted sum: it would
-- need a DPS<->stat EXCHANGE RATE and a second threshold constant, and there is
-- no sourced rate between one point of weapon DPS and one point of Intellect on
-- this build. AC-H forbids adding a second threshold constant without reporting
-- first; a fall-through adds none, invents no rate, and leaves every DPS-worded
-- reason a melee row (or a stats-level spell row) sees exactly as it is today.
--
-- SPELL POWER WAS NOT A TERM when this card shipped — deliberately. The card
-- names "Intellect / Spirit / spell power" as the caster's stats and then
-- requires "the same stat comparison the armour path already uses (and
-- therefore the weights)". That vocabulary was then the seven words
-- Weights.lua prices (WEIGHT_KEYS: STR, AGI, STA, INT, SPI, ARMOR, BLOCK);
-- spell power was NOT one of them, and parseLine_'s own ruling above said it
-- in terms: "Spell power does not decide." A pair whose only difference is
-- spell power therefore had no stat term to decide on and fell through to the
-- DPS tie-break. Making spell power a NEW deciding term would have changed the
-- shared stat comparator, which that card may not do (AC-G).
-- REPORTED rather than hidden: the card's changed-verdict doc carries it.
--
-- ⚠ SUPERSEDED LATER by the owner's ruling card t_b7cd07e1 ("Spell power gets
-- a weight from the packs"): SPOW then became the eighth word of WEIGHT_KEYS
-- (the card t_795eee9e extension that moved it to last — behind the ten words
-- that card added — does not change what this paragraph reports: on THIS
-- weapon path spell power is STILL in no class order, so it still never names
-- the ordinal terms, and the fall-through to the DPS tie-break is intact).
-- What that does, and does not change, on THIS weapon path: a pair whose only
-- difference is spell power is STILL level on the role's order words (spell
-- power is in no class order) and still falls through to the DPS tie-break;
-- a pair that is an ordinal trade-off now carries the SPOW term in the
-- weighted layer, because this branch ends in Verdict.evaluate. The
-- t_b7cd07e1 sweep (shape 17 of weights_changed_verdicts.js) measures that
-- movement, and its owner's pinned pair above is a DOMINATED row — worse on
-- Intellect, never better on any relevance word — so it stays NOT_UPGRADE
-- regardless of the new word.
--
-- WHERE THE ROLE COMES FROM. `spec.role` is the ONE role resolution point
-- (ChestAdvisor.lua `resolvedRole` -> `buildSpec`): the folded order word
-- ("melee" | "spell") for a hybrid that resolved, the CLASS TOKEN for a pure
-- class (a pure class ignores the role argument), and nil for a hybrid that
-- resolved nothing. `Verdict.weaponStatLed` reads the ORDERS table by the same
-- rule `classRoleOrder` applies, so a pure caster class (MAGE / PRIEST /
-- WARLOCK, whose single order is keyed `spell`) is stat-led with no player
-- input, and a hybrid is stat-led only when its role RESOLVED to `spell`. An
-- unresolved role is today's behaviour (AC-E): a missing role never widens a
-- verdict, it only leaves the row on the basis it already had.
--
-- THE W0 MIRROR (reported in the doc, NOT ruled here). The owner's candidate is
-- 1H against a worn 2H, so wearing it FREES slot 17 — the mirror of W0
-- (candidate 2H, off-hand occupied -> UNKNOWN). NOTHING in this file or in
-- ChestAdvisor.lua accounts for the freed slot in either role: the comparison is
-- candidate versus worn main hand, and the off-hand's contribution is not an
-- input. The scoping doc this file cites (t_97a8ea03 §5.1) is NOT present in
-- docs/ and no other doc rules this direction. So the mirror stays as it is,
-- unchanged by this card, and is written down rather than invented.

-- Remove every damage-chrome shape from an already lower-cased and
-- dash-normalised line, leaving whatever else the line carried. This is the ONLY
-- stripper: isWeaponChrome decides on its answer, and it strips through the same
-- WEAPON_RANGE / WEAPON_DAMAGE_SCHOOLS grammar parseWeaponLine reads through.
--
-- The school loop is the card's fix (t_d5c915f2). One gsub per school entry is
-- deliberate: Lua's `|` alternates WHOLE patterns, not sub-expressions, so a
-- single pattern cannot ask "one of these seven words" — and spelling the seven
-- schools inline would be a second, silent copy of the list above. The loop
-- spends the list itself, so adding a school is still one line, in one place.
local function stripWeaponChrome(low)
	local rest = low:gsub(WEAPON_RANGE.bare .. "%s+damage", " ")
	for _, school in ipairs(WEAPON_DAMAGE_SCHOOLS) do
		rest = rest:gsub(WEAPON_RANGE.bare .. "%s+" .. school .. "%s+damage", " ")
		-- The parenthesised DPS line can print the school too:
		-- "(11.3 Arcane damage per second)". Same builder as the reader's.
		rest = rest:gsub(weaponDpsPattern(school, false), " ")
	end
	rest = rest:gsub(weaponDpsPattern("", false), " ")
	rest = rest:gsub("speed%s*:?%s*[%d]+[%.%,]?%d*", " ")
	return rest:gsub("^%s+", ""):gsub("%s+$", "")
end

-- Is this ONE tooltip line nothing but the weapon's own damage arithmetic
-- ("19 - 36 Damage", "19 - 36 Damage  Speed 2.50", "12 - 22 Arcane Damage
-- Speed 1.50", "(11.0 damage per second)", "Speed 2.50")? This is the ONLY test
-- that authorises dropping a line before the stat parse, and it is TOTAL: the
-- damage / speed / DPS shapes are removed from the whole line and the line is
-- chrome only when nothing but whitespace is left. A line that also carries a
-- stat (the hypothetical column join "19 - 36 Damage  Speed 2.50  +5 Intellect")
-- leaves "+5 intellect" behind, so it is NOT chrome — it stays in the list and
-- suppresses exactly as it does today. The strip therefore cannot hide a stat:
-- an unplaceable line that is not chrome still reads as UNKNOWN (fail-closed,
-- unchanged).
--
-- A SCHOOL word is chrome, not a stat (card t_d5c915f2): "12 - 22 Arcane Damage"
-- is the same arithmetic as "12 - 22 Damage" with the school named, so it is
-- stripped — it is added to the STRIP, never to a blocklist of whole lines. A
-- school this module has not been shown is left in place on purpose, which keeps
-- the line unclassifiable and the pair fail-closed.
local function isWeaponChrome(line)
	if type(line) ~= "string" then return false end
	-- The dashes are normalised exactly as parseWeaponLine above does: Lua
	-- patterns match BYTES, so the multi-byte UTF-8 en/em dash cannot sit in a
	-- character class as a single element.
	local low = line:gsub("\226\128\147", "-"):gsub("\226\128\148", "-")
	low = low:lower():gsub("^%s+", ""):gsub("%s+$", "")
	if low == "" then return false end
	return stripWeaponChrome(low) == ""
end

-- The stat-side view of a weapon's line list: the same list minus its own
-- damage chrome. A COPY — the caller's table is the tooltip's own read and is
-- never mutated (the row stores it, and the tooltip's delta line parses it
-- again). A non-table (nil, a string, a failed read) passes straight through, so
-- "no read" stays "no read".
local function weaponStatLines(lines)
	if type(lines) ~= "table" then return lines end
	local kept = {}
	for _, line in ipairs(lines) do
		if not isWeaponChrome(line) then kept[#kept + 1] = line end
	end
	return kept
end
-- Exposed for the same reason weaponNumbers/weaponDPS above are: the tests drive
-- the shipped strip rather than a re-implementation of it (and can therefore pin
-- that a line carrying a stat is never dropped).
Verdict.weaponStatLines = weaponStatLines
-- The school list the strip spends is DATA; a test that enumerates it enumerates
-- the SHIPPED table rather than a copy of it, so a new school cannot pass a
-- fixture that never asked the module about it (card t_d5c915f2).
Verdict.weaponDamageSchools = WEAPON_DAMAGE_SCHOOLS
-- The on-hit recogniser, exposed so the fixture table drives the shipped
-- predicate rather than a copy of the prefix (card t_d5c915f2).
Verdict.weaponOnHit = weaponOnHitLine
-- The enchant recogniser, exposed for the same reason (card t_c65cc350).
Verdict.weaponEnchant = weaponEnchantLine

-- The stat-side view with the NAMED-NOT-PRICED lines removed — the on-hit proc
-- (card t_d5c915f2) and the enchant (card t_c65cc350). The weapon path judges on
-- what is comparable and NAMES what it cannot price, so neither line may reach the
-- parse's suppression channel; on the WORN side an enchant would otherwise be
-- FOLDED INTO THE SCORE by the armour rule below, which is the one thing the
-- owner's ruling forbids outright. A COPY, like weaponStatLines above, and the
-- same non-table passthrough.
--
-- One function, two recognisers: the two shapes share the one property that
-- matters here (named on the answer, never spent on it), and a second parallel
-- strip would be a second place for a caller to forget one of them. Which
-- recogniser matched is decided by the clause builder in compareWeapon, not here.
local function weaponDisclosureLines(lines)
	if type(lines) ~= "table" then return lines end
	local kept = {}
	for _, line in ipairs(lines) do
		if not weaponOnHitLine(line) and not weaponEnchantLine(line) then
			kept[#kept + 1] = line
		end
	end
	return kept
end
Verdict.weaponDisclosureLines = weaponDisclosureLines

-- Is this character's weapon judged as a STAT item, or on its DPS?
--
-- Answered from the ORDERS table by the same rule classRoleOrder applies (a pure
-- class ignores the role argument; a hybrid requires a resolved one), and from
-- the resolved role word alone:
--   * CLASS unknown, or not in ORDERS -> false (today's DPS basis);
--   * a HYBRID (more than one order)  -> stat-led iff role == "spell", so
--     PALADIN / SHAMAN / DRUID only when the folded role resolved to `spell`,
--     and their melee rows — and their role-less rows — keep DPS;
--   * a HYBRID whose client literal is TANK and which HAS a tank weight pack
--     (card t_6c3f414a, DD-3) -> ALSO stat-led, because that row is judged on
--     the TANK role's terms (tankWeaponOrder below) instead of on DPS. This is
--     the feral BEAR: a druid's TANK folds to `melee` for the ORDER (so
--     Druid can reach DRUID.tank at all), and without this clause the bear's
--     weapon would be compared on DPS alone while its own pack prices
--     Strength, Agility, Stamina, Defense, Dodge and health-regen. Every other
--     class is unchanged: a PURE class never reaches this clause (its role
--     argument is ignored), a PALADIN tank is already stat-led through
--     `spell`, and a class with no TANK alias and no tank pack (SHAMAN) stays
--     on DPS — the clause is `tankWeaponOrder(...) ~= nil`, not `TANK == role`.
--     The third argument is OPTIONAL: called with two arguments the function
--     answers exactly what it answered before DD-3, which is what keeps every
--     existing caller and assertion byte-identical.
--   * a PURE class (exactly one order) -> stat-led iff its own order is the
--     `spell` one: MAGE, PRIEST, WARLOCK. A recorded role cannot override it,
--     exactly as it cannot change a pure class's order.
-- No class token is spelled here and no second table is introduced: this reads
-- the SAME Verdict.ORDERS the orders come from, so a class added there can never
-- be silently missing from this rule.
function Verdict.weaponStatLed(class, role, clientRole)
	if type(class) ~= "string" then return false end
	local orders = Verdict.ORDERS[class]
	if type(orders) ~= "table" then return false end
	local count, only = 0, nil
	for key in pairs(orders) do
		count = count + 1
		only = key
	end
	if count == 0 then return false end
	if count > 1 then
		if role == "spell" then return true end
		-- card t_6c3f414a: the TANK literal, and only where the class has
		-- DECLARED a tank path (a TANK alias folding to this very role) and a
		-- tank pack resolves for it. Both conditions matter: without the alias
		-- test a SHAMAN — hybrid, no ROLE_ALIAS entry, no tank pack — would go
		-- stat-led the moment the client said TANK, and tankWeaponOrder would
		-- hand it its own MELEE pack's words. Without the pack test the alias
		-- would be a promise no table keeps.
		if type(clientRole) ~= "string" or clientRole:upper() ~= "TANK" then
			return false
		end
		if Verdict.clientRoleWord(class, "TANK") ~= role then return false end
		return Verdict.tankWeaponOrder(class, role, clientRole) ~= nil
	end
	return only == "spell"
end

-- ---- The TANK role's terms on the WEAPON path (card t_4590ab7e, item 2) -----
-- WHY THIS EXISTS. `ROLE_ALIAS` folds the client's TANK word onto the caster word
-- `"spell"` so the ORDER lookup has a word to resolve: PALADIN has no `tank` key in
-- ORDERS, and retargeting the alias to "tank" would send that lookup to a key that
-- does not exist — a nil order, i.e. UNKNOWN for every Prot row. That fold is
-- correct for the ORDER and it is left EXACTLY as it is.
--
-- It is wrong for the WEAPON path. `compareWeapon`'s stat-led branch compares the
-- weapon on the ORDER's terms, so a Prot paladin's weapon was compared on the
-- CASTER order (Intellect > Stamina > Strength): a main hand carrying nothing but
-- +2 Intellect read "UPGRADE — upgrade: better on Intellect" for a Protection
-- paladin and NOT_UPGRADE for a Protection warrior. That is a caster's stat stick,
-- not a tank's weapon.
--
-- So the weapon path asks a different question and this function answers it: what
-- are the TERMS of the tank role? They are not invented — they are the stats the
-- character's OWN tank weight pack prices above zero, in the fixed WEIGHT_KEYS
-- order, with Armor and Block left OUT because those two are the tiebreak
-- everywhere and are never a term of the dominance proof (E2 / §4.1a), and with
-- BARM and BLC left out beside them since A7(c): those two keys are schema-only
-- words held out of every decision channel by Verdict.WEIGHT_SCHEMA_ONLY, so a
-- table that mirrors ARMOR into BARM does not mint a second name for the same
-- armour price here. For the shipped PALADIN.tank pack (repriced Dec 2026: STR
-- 0.15, STA 1.0, ARMOR 0.35, BLOCK 0.5 — paladin-prot.survival with the Prot
-- overrides) the priced words this function reports are the ones that table
-- prices above zero, and the shipped pinned list is
-- "Strength,Agility,Stamina,Intellect,Hit,Defense,Dodge,Parry,HolyPower,SpellPower".
-- The pack is DATA: if Intellect should ever count for a Prot paladin, the pack
-- is edited and this follows it. No second order table is spelled here.
--
-- After card t_795eee9e the tank vocabulary can also carry DEFENSE, DODGE and
-- PARRY (client keys ITEM_MOD_DEFENSE_SKILL_RATING, ITEM_MOD_DODGE_RATING and
-- ITEM_MOD_PARRY_RATING, all verified in the client inventory), and a pack that
-- prices them prices them BEHIND Block and AHEAD of SPOW in the WEIGHT_KEYS
-- order — so a prot warrior pack edited to price defenseRating would read
-- "Strength, Stamina, Defense", and this function already reports that term in
-- the right place with no further change.
--
-- nil — the caller keeps today's order, byte for byte — when the client named no
-- role, named one that is not TANK, the class is not a hybrid (a PURE class ignores
-- the role argument, exactly as classRoleOrder and weaponStatLed do, so a Warrior
-- tank is untouched), no tank pack resolves, or the pack prices no term at all.
-- Every one of those is a "the weights cannot speak" answer, and the ordinal path
-- keeps the row — the same fail-closed shape as a missing weights table (AC-E).
function Verdict.tankWeaponOrder(class, role, clientRole)
	if type(class) ~= "string" then return nil end
	if type(clientRole) ~= "string" or clientRole:upper() ~= "TANK" then return nil end
	if not isHybrid(class) then return nil end
	local weights = Verdict.weightsFor(class, role, clientRole)
	if weights == nil then return nil end
	local words = {}
	for _, k in ipairs(WEIGHT_KEYS) do
		-- A7(c): BARM and BLC are excluded beside the tiebreak pair — they are
		-- schema-only words, held out of the weapon vocabulary so the returned
		-- word list is byte-identical to the pre-split one.
		if k ~= "ARMOR" and k ~= "BLOCK" and k ~= "BARM" and k ~= "BLC" then
			local w = rawget(weights, k)
			if type(w) == "number" and w > 0 then words[#words + 1] = WEIGHT_WORD[k] end
		end
	end
	if #words == 0 then return nil end
	return words
end

-- THE TIER C ENTRY POINT — one function for BOTH callers (the bag walk and the
-- quest-reward judgement), so the role-aware rule cannot exist on one surface
-- and not the other.
--
--   candLines / wornLines — the raw lines the caller already read (nil worn on
--                           an EMPTY slot);
--   wornSlotFilled        — the caller's own fact about the worn slot (D1);
--   spec                  — the character's resolved spec (class/role/order);
--   canUse                — the caller's eligibility answer. `true` by the time
--                           the shipped paths call this (they return first on
--                           anything else), and passed through rather than
--                           assumed: the eligibility gate is a HARD gate
--                           everywhere else in this file.
--   apiBySide             — OPTIONAL. The same { candidate = ..., worn = ... }
--                           client-read table Verdict.evaluate takes. nil leaves
--                           every branch byte-identical; when present, the
--                           stat-led branch reads the client's own stat words
--                           through apiSideResolve exactly as evaluate does,
--                           which is the only way a Dodge/Parry read (words the
--                           text reader cannot place on a weapon line) reaches
--                           the weapon path's two gates. Since card t_f304a91c
--                           the NON-stat-led branch reads it too, for the one
--                           question it asks before returning a dps claim: is
--                           every line on these tooltips read (see the refusal
--                           below). Both shipped callers pass it.
-- Returns verdict, reason — the same contract as compareDPS.
--
-- WEAPON_JUDGED (card t_fc11dd1c) — the verdict words this path emits as a
-- DECISION. Spelled ONCE, here, and read by `answer` below: an UNKNOWN is the one
-- word this path emits as a REFUSAL, and a refusal must not inherit a clause that
-- says "and here is what I judged it on". A new verdict word has to be added here
-- deliberately rather than getting the clause by default. TRADE_OFF is keyed by
-- its own value (spelled ONCE, at its definition above) so a re-spelling of that
-- literal cannot silently drop it from the set.
local WEAPON_JUDGED = { UPGRADE = true, NOT_UPGRADE = true, [TRADE_OFF] = true }

-- ---- THE HEALER WEAPON SEAM (NodeTrail fk/healer-weapon-verdict) -----------
--
-- WHY. The order-only weapon path below returned straight out of
-- Verdict.orderVerdict, so a healer's weapon trade-off never reached the healer
-- model the armour path already asks (the TRADE_OFF seam in Verdict.evaluate).
-- The owner's live pair, Polished ZweiHander of Healing (+34 Healing, +9 Int)
-- against an enchanted proc Wolfsbane (+10 Int, +9 Sta), read amber on
-- Conservative Pareto's -1 Intellect alone. Advisor ruling, Mightie's go
-- 2026-11-22: (e) the model judges healer weapon trade-offs under the armour
-- rule (strict layer first, model only on the Trade-off bucket), and (a) an
-- extra that touches no ranked stat does not block the word, ONLY in a healing
-- evaluation, and is always disclosed as not counted, never as worthless.
--
-- The healing evaluation: the client role is HEALER, the folded order word is
-- "spell", the player has not recorded `/up role melee`, and the situation is
-- not Leveling-with-no-role (see CONTEXT below). A Melee role keeps the pre-seam
-- behaviour byte for byte; Leveling with Role clear keeps the pre-seam verdict
-- and gains only a one-line role hint. Nothing here prices an enchant or
-- a proc, and no ratio between stats is introduced: the model either decides
-- from the character's own totals or declines with its own cause.
--
-- CONTEXT (Review round 1, Mightie's go): a questing healer often melees, so
-- Leveling with NO recorded role is not a healing evaluation — the pre-seam
-- Trade-off stands, and the reason gains a one-line hint that `/up role spell`
-- judges it as a healer (Verdict.healerRoleHint). Dungeon and Raid with no
-- recorded role, and an explicit `/up role spell` in any context, are healing.
-- A spec with no context word reads as Leveling, the store's own default.
--
-- TALENTS DECIDE (fk/talent-auto-role, the owner's call Nov 26: "read talents
-- to determine the actual role of the player ... the player wont have to go in
-- and make sure its set correctly. Unless he has to."). This REVERSES the
-- round-1 Leveling rule above for a spec named by the talent tree Touchstone
-- read (the spec carries `talentTree`: Auto's pick, or a Gear-for / recorded
-- role that AGREES with that pick). Such a spec is a healing evaluation in
-- Leveling too, and gets no hint. A recorded Melee role still overrides it —
-- that is the questing healer who melees, now the player's one switch. A
-- Gear-for pick the talents do not back (Gear-for Holy on Retribution points)
-- and the client-role fallback (profileSource "talents" with no tree) do NOT
-- count: they keep the round-1 rule and its hint (Review round 1).
local function levelingContext(spec)
	local c = spec.context
	return c == nil or c == "leveling"
end

local function healerSpellSpec(spec)
	return type(spec) == "table" and spec.clientRole == "HEALER" and spec.role == "spell"
end

-- The spec was named by Auto's talent tree pick (and only that).
function Verdict.specNamesHealer(spec)
	return type(spec) == "table" and type(spec.talentTree) == "string" and spec.talentTree ~= ""
end

function Verdict.healingContext(spec)
	if not healerSpellSpec(spec) then return false end
	if spec.recordedRole == "melee" then return false end
	if Verdict.specNamesHealer(spec) then return true end
	if spec.recordedRole ~= "spell" and levelingContext(spec) then return false end
	return true
end

-- True exactly when the missing role is the ONE thing that kept a healer's
-- weapon pair out of the healing evaluation (Leveling, Role clear).
function Verdict.healerRoleHint(spec)
	if not healerSpellSpec(spec) then return false end
	return spec.recordedRole == nil and levelingContext(spec) and not Verdict.specNamesHealer(spec)
end
-- (fk/touchstone-data-refresh) The Settings Role row is gone (folded into Gear
-- for), so the hint names the command and where Settings shows it. Picking a
-- healer spec in Gear for is not offered here: a pick the talents do not back
-- keeps this hint (Verdict.healingContext), so it would not be a fix. The words
-- are a placeholder for Mightie.
Verdict.HEALER_ROLE_HINT = "Type /up role spell to judge this as a healer (Settings shows it under Gear for)"

-- The pair as a healing evaluation sees it: every word a ranked tier of the
-- profile names, plus the model's survival words (data, never deciding). The
-- rest is EXCLUDED from this evaluation and returned, sorted, so the answer can
-- name it. Returns candView, eqView, excluded.
function Verdict.healerView(cand, eq, profile)
	local keep = {}
	if type(profile) == "table" and type(profile.tiers) == "table" then
		for _, tier in ipairs(profile.tiers) do
			for _, w in ipairs(type(tier.stats) == "table" and tier.stats or {}) do keep[w] = true end
		end
	end
	local A = rawget(_G, "Arbitration")
	if type(A) == "table" and type(A.SURVIVAL_WORDS) == "table" then
		for _, w in ipairs(A.SURVIVAL_WORDS) do keep[w] = true end
	end
	-- Spell Power ("Increases damage and healing done by magical spells") HEALS.
	-- It is never left out of a healing view, so no answer can call it "not
	-- counted for healing". Verdict.arbitrate adds it to Healing before the
	-- model prices the pair (fk/healer-spellpower-fold).
	keep.SpellPower = true
	local cv, ev, excluded, seen = {}, {}, {}, {}
	for _, pair in ipairs({ { cand, cv }, { eq, ev } }) do
		local src, dst = pair[1], pair[2]
		if type(src) == "table" then
			for w, x in pairs(src) do
				if keep[w] then
					dst[w] = x
				elseif not seen[w] then
					seen[w] = true
					excluded[#excluded + 1] = w
				end
			end
		end
	end
	table.sort(excluded)
	return cv, ev, excluded
end

-- The ranked movement as STRUCTURED TERMS: gains and losses, each
-- { word, label, amount } with amount a positive magnitude, in tier
-- order, read off the two stat tables (no weights). nil when either
-- side is empty — the same condition sizedTradeOffText has always
-- answered nil on, because a one-sided movement is not a trade.
-- The sizes are NET swap deltas, in the same folded maths the verdict
-- itself used: on a list that reads Spell Power as Healing (the fold
-- orderVerdict applies before it judges), the worn side's Spell Power
-- is part of its Healing, so a candidate's +34 Healing against a worn
-- +30 Spell Power is a +4 gain. This segment once read the UNFOLDED
-- healer view and printed the gross +34 in a line whose fence clause
-- had already netted the same gain to 4 — two numbers for one fact,
-- the owner's Dec 4 report. The fold copies; the tables the model
-- ranked on are untouched, and a list that ranks Spell Power itself
-- never folds, here or there.
function Verdict.sizedTerms(cand, eq, profile)
	if type(profile) ~= "table" or type(profile.tiers) ~= "table" then return nil end
	local sizeCand, sizeEq = cand, eq
	if Verdict.healingAbsorbsSpellPower(profile) then
		sizeCand = Verdict.foldSpellPowerIntoHealing(cand)
		sizeEq = Verdict.foldSpellPowerIntoHealing(eq)
	end
	local gains, losses = {}, {}
	for _, tier in ipairs(profile.tiers) do
		local stats = type(tier.stats) == "table" and tier.stats or {}
		for _, w in ipairs(stats) do
			local d = (tonumber(sizeCand and sizeCand[w]) or 0) - (tonumber(sizeEq and sizeEq[w]) or 0)
			if Verdict.ranksAsDifferent(d) then
				local label = (#stats == 1 and type(tier.name) == "string") and tier.name
					or tostring(Verdict.orderStatLabel(w))
				if d > 0 then
					gains[#gains + 1] = { word = w, label = label, amount = d }
				else
					losses[#losses + 1] = { word = w, label = label, amount = -d }
				end
			end
		end
	end
	if #gains == 0 or #losses == 0 then return nil end
	return { gains = gains, losses = losses }
end

-- "Trade-off: +34 Healing Power vs −1 Intellect": the sized terms
-- above, formatted. The one formatter, so the tooltip's segment and
-- the window row's headline/detail can never spell the same movement
-- two ways.
function Verdict.sizedTradeOffText(cand, eq, profile)
	local terms = Verdict.sizedTerms(cand, eq, profile)
	if terms == nil then return nil end
	local function amount(n)
		if n == math.floor(n) then return string.format("%d", n) end
		return (string.format("%.2f", n):gsub("0+$", ""):gsub("%.$", ""))
	end
	local gains, losses = {}, {}
	for _, t in ipairs(terms.gains) do
		gains[#gains + 1] = "+" .. amount(t.amount) .. " " .. t.label
	end
	for _, t in ipairs(terms.losses) do
		losses[#losses + 1] = TRADE_OFF_MINUS .. amount(t.amount) .. " " .. t.label
	end
	return table.concat(gains, ", ") .. " vs " .. table.concat(losses, ", ")
end

-- (Review round 2) AN ENCHANT THAT MAY CHANGE HEALING KEEPS THE PAIR OUT OF THE
-- MODEL. The enchant is still never priced (the Nov 15 ruling): this only reads
-- whether its payload could touch healing, and if it could, the model is not
-- asked — it would judge a pair while blind to part of its healing. The read is
-- conservative: a payload that names healing, spells, mana, Intellect or Spirit
-- is healing-relevant; so is anything this list cannot place. Only a payload it
-- positively recognises as melee-only (weapon damage, a melee stat, a slaying
-- or elemental-damage enchant) keeps the earlier behaviour, excluded and
-- disclosed.
-- Examples pinned by tests/touchstone_healer_weapon_spec.lua: "Healing Power +30",
-- "Spell Power +30", "Spell Damage +40" and "Spell Damage and Healing +12" are
-- healing-relevant ("Spell Damage" is the generic caster enchant's own wording,
-- and on this client the damage-only and damage-and-healing forms cannot be told
-- apart from the payload alone, so it takes the cautious side); "Weapon Damage +5"
-- and "+15 Strength" are melee-only.
local ENCHANT_HEALS = { "heal", "spell", "mana", "intellect", "spirit", "mp5", "per 5" }
local ENCHANT_MELEE_ONLY = { "damage", "strength", "agility", "stamina", "attack power",
	"slay", "fiery", "icy" }

local function enchantPayload(line)
	local payload = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		:match("^%s*[Ee][Nn][Cc][Hh][Aa][Nn][Tt][Ee][Dd]%s*:%s*(.-)%s*$")
	return ((payload or ""):gsub("[()]", ""))
end

-- true when the payload may change healing (or cannot be placed).
function Verdict.enchantMayHeal(payload)
	local low = tostring(payload or ""):lower()
	for _, w in ipairs(ENCHANT_HEALS) do
		if low:find(w, 1, true) then return true end
	end
	for _, w in ipairs(ENCHANT_MELEE_ONLY) do
		if low:find(w, 1, true) then return false end
	end
	return true
end

-- The first enchant on either side that may change healing: side ("worn" or
-- "candidate") and its payload, or nil when every enchant is melee-only.
function Verdict.healingEnchant(candLines, wornLines)
	for _, side in ipairs({ { wornLines, "worn" }, { candLines, "candidate" } }) do
		if type(side[1]) == "table" then
			for _, line in ipairs(side[1]) do
				if weaponEnchantLine(line) then
					local payload = enchantPayload(line)
					if Verdict.enchantMayHeal(payload) then return side[2], payload end
				end
			end
		end
	end
	return nil
end

-- A tooltip's first line as an item NAME, or nil when it does not look like one.
local function weaponNameOf(lines)
	if type(lines) ~= "table" or type(lines[1]) ~= "string" then return nil end
	local s = lines[1]:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	s = s:gsub("^%s+", ""):gsub("%s+$", "")
	if s == "" or s:find("%d") or s:find("[:()]") then return nil end
	return s
end

-- The disclosure of a pair the HEALER MODEL judged: what this evaluation did not
-- count, and what the swap would give up. It keeps the engine's clause lead, so
-- ChestAdvisor's disclosureClause splits it exactly like the unpriced clause.
local function healerDisclosure(candLines, wornLines, excluded)
	local notCounted, hasDps = {}, false
	for _, w in ipairs(excluded or {}) do
		if w == "WeaponDps" then hasDps = true end
	end
	for _, w in ipairs(excluded or {}) do
		if not (w == "WeaponSpeed" and hasDps) then
			notCounted[#notCounted + 1] = tostring(Verdict.orderStatLabel(w))
		end
	end
	local onHit, enchant = { candidate = false, worn = false }, {}
	for _, side in ipairs({ { candLines, "candidate" }, { wornLines, "worn" } }) do
		if type(side[1]) == "table" then
			for _, line in ipairs(side[1]) do
				if weaponOnHitLine(line) then onHit[side[2]] = true end
				if weaponEnchantLine(line) then
					enchant[side[2]] = enchantPayload(line)
				end
			end
		end
	end
	if onHit.candidate or onHit.worn then notCounted[#notCounted + 1] = "an on-hit effect" end
	if enchant.candidate or enchant.worn then notCounted[#notCounted + 1] = "an enchant" end
	if #notCounted == 0 then return "" end
	local list = notCounted[1]
	if #notCounted > 1 then
		list = table.concat(notCounted, ", ", 1, #notCounted - 1) .. " and " .. notCounted[#notCounted]
	end
	local out = " (judged, with " .. list .. " not counted for healing"
	-- What the swap gives up, as one possessive: the first thing takes the
	-- weapon's name, any second one takes "its" ("Wolfsbane's on-hit effect and
	-- its Weapon Damage +5 enchant"; "Worn Mace's Weapon Damage +5 enchant").
	local lose = {}
	if onHit.worn then lose[#lose + 1] = "on-hit effect" end
	if enchant.worn then
		lose[#lose + 1] = (enchant.worn ~= "") and (enchant.worn .. " enchant") or "enchant"
	end
	if #lose > 0 then
		local name = weaponNameOf(wornLines)
		out = out .. "; you'd lose " .. (name and (name .. "'s ") or "the equipped weapon's ") .. lose[1]
		if lose[2] then out = out .. " and its " .. lose[2] end
	end
	return out .. ")"
end

function Verdict.compareWeapon(candLines, wornLines, wornSlotFilled, spec, canUse, apiBySide, ctx, totals)
	local candNumbers = weaponNumbers(candLines)
	local wornNumbers = weaponNumbers(wornLines)

	-- (card t_d5c915f2, the operator's Fishing Pole) AN ON-HIT PROC IS NAMED, NOT
	-- REFUSED. A "Chance on hit:" effect is not comparable arithmetic and not a
	-- stat, so nothing on this path can price it — but refusing the weapon for it
	-- would make the advisor silent on every proc weapon in the game. The pair is
	-- judged on what IS comparable and the answer carries this clause, so the
	-- player is told the effect exists and was not priced. `answer` is the ONE
	-- place the clause is added: with no proc on either side it returns the
	-- verdict and reason untouched, which is why every existing weapon reason is
	-- byte-identical.
	--
	-- (card t_c65cc350) AN ENCHANT IS NAMED THE SAME WAY, and with its SIDE. The
	-- owner's ruling of 2026-11-15 supersedes t_fc11dd1c's fail-closed treatment
	-- for exactly this shape: an enchant is never a classification blocker and
	-- never priced, so it comes out of the stat side (weaponDisclosureLines) and
	-- into the disclosure like a proc — "present but unpriced, on the weapon that
	-- carries it". The SIDE is the one thing the enchant adds to the proc's
	-- clause, because an enchant belongs to one item and the player's next move
	-- depends on which: the weapon they are wearing, or the one under the cursor.
	--
	-- ONE CLAUSE, NEVER TWO. Both facts arrive in the same parenthetical, proc
	-- first and then the enchant, because the two are always about the same
	-- answer ("here is what I could not price") and two parentheticals on one
	-- sentence read as two separate remarks. Wording decided once, here, and
	-- pinned as an exact string in ChestAdvisor/tests/t_c65cc350.js.
	local seen = { onHit = false, enchant = { candidate = false, worn = false } }
	for _, side in ipairs({ { candLines, "candidate" }, { wornLines, "worn" } }) do
		local lines, which = side[1], side[2]
		if type(lines) == "table" then
			for _, line in ipairs(lines) do
				if weaponOnHitLine(line) then seen.onHit = true end
				if weaponEnchantLine(line) then seen.enchant[which] = true end
			end
		end
	end
	local disclosure = ""
	do
		local parts = {}
		if seen.onHit then parts[#parts + 1] = "an unpriced on-hit effect" end
		local e = seen.enchant
		if e.candidate and e.worn then
			parts[#parts + 1] = "an unpriced enchant on both items"
		elseif e.worn then
			parts[#parts + 1] = "an unpriced enchant on the equipped weapon"
		elseif e.candidate then
			parts[#parts + 1] = "an unpriced enchant on the hovered item"
		end
		if #parts > 0 then
			disclosure = " (judged, with " .. table.concat(parts, " and ") .. ")"
		end
	end
	-- ── THE SCOPED AC-C GATE (Jeremy's ruling, Dec 5, 2026; v0.3.61) ──
	-- The unverified keys in the client's read, partitioned against the
	-- profile in force (see scopedUnmapped): a priced key refuses at the
	-- branch gates below; an unpriced key is disclosed on the judged
	-- answer, appended by `answer` — the ONE place a weapon reason is
	-- finalised — after the proc/enchant clause, in the same
	-- parenthetical shape the armour path uses. Declared here, beside
	-- the promotion note, because `answer` closes over them.
	local gateCandPriced, gateWornPriced, ignoredSuffix, ignoredLabels = nil, nil, "", nil
	do
		local apiTop = type(apiBySide) == "table" and apiBySide or nil
		local _, candUnmappedTop = apiSideResolve(apiTop and rawget(apiTop, "candidate"))
		local _, wornUnmappedTop = apiSideResolve(apiTop and rawget(apiTop, "worn"))
		local gateProfile = type(spec) == "table" and Verdict.profileFor(spec) or nil
		gateCandPriced, gateWornPriced, ignoredSuffix, ignoredLabels =
			scopedUnmapped(candUnmappedTop, wornUnmappedTop, gateProfile)
	end

	-- (card t_1677cd39) The off-hand promotion note, filled in below (before any
	-- comparison is made) and spent by `answer` — declared HERE because `answer`
	-- is the ONE place a reason is finalised and Lua closures see only locals
	-- declared above them.
	local promotionNote = ""

	local function answer(v, r, d)
		-- (card t_fc11dd1c) ONLY A JUDGED VERDICT CARRIES THE CLAUSE. The note means
		-- "and here is what I judged it on", which is true of a decision and false
		-- of a refusal: the owner's first live hover printed
		--   cannot classify: Enchanted: Weapon Damage +5 (judged, with an unpriced
		--   on-hit effect)
		-- , a sentence that says "I could not judge this" and "here is what I
		-- judged it on" at once. The proc came from the worn weapon's own line and
		-- the refusal from the next unreadable one; the note must not survive the
		-- refusal. A judged pair is byte-identical to before this card.
		--
		-- (card t_1677cd39) The SAME rule governs the off-hand pair note, and it
		-- rides ahead of the proc clause because it is the more consequential
		-- fact: only a judged UPGRADE can carry it, and with no promotion in play
		-- the string is "" — the two lines below are then byte-for-byte the
		-- pre-card ones, which is what card t_fc11dd1c's mutation leg anchors on.
		--
		-- (card t_c65cc350) BOTH CLAUSES READ THE ONE VARIABLE. The proc-only
		-- note became `disclosure` (proc and/or enchant, ONE parenthetical), so
		-- the promotion line concatenates that instead of the removed local; with
		-- neither fact present it is "" and the bytes are the pre-card ones.
		if promotionNote ~= "" and tostring(v) == "UPGRADE" then
			r = tostring(r or "") .. promotionNote .. disclosure
		-- (card t_c65cc350) UNCHANGED RULE, ONE MORE CLAUSE IN IT: a refusal that
		-- carries an enchant — or both facts — still gets no clause at all.
		elseif disclosure ~= "" and WEAPON_JUDGED[tostring(v)] then
			r = tostring(r or "") .. disclosure
		end
		-- The ignored-key disclosure (the scoped AC-C gate above): a
		-- JUDGED verdict only, never a refusal — the same rule the proc
		-- clause keeps. The stat-led branch's answer arrives already
		-- carrying the note from evaluate's own gates (its detail
		-- carries the labels), so it is not appended a second time.
		if ignoredSuffix ~= "" and WEAPON_JUDGED[tostring(v)]
			and not (type(d) == "table" and d.unverifiedIgnored ~= nil)
			and not (type(r) == "string" and r:sub(-#ignoredSuffix) == ignoredSuffix) then
			r = tostring(r or "") .. ignoredSuffix
			if type(d) == "table" then d.unverifiedIgnored = ignoredLabels end
		end
		return v, r, d
	end

	-- ---- CARD t_1677cd39: A WEAPON THE SPEC CANNOT USE ----------------------
	--
	-- THE DECISION IS WIELDABILITY, AND IT COMES BEFORE THE COMPARATOR. The
	-- audit's S3a is the reason: a worn SWORD at 13.0 dps against a DAGGER at 7.2
	-- on a Rogue Assassination. No stat weighting can ever reach that verdict —
	-- the sword wins the DPS channel and the dagger is the weapon the spec
	-- actually uses — so the fact has to be settled before any number is
	-- compared, exactly as the card's §1 says.
	--
	-- Three answers, and no fourth:
	--   * no policy resolved (the ordinary case for every class but the ruled
	--     rogue spec) -> nothing here fires and the pair takes the basis it
	--     already had, byte-for-byte;
	--   * the candidate is not a weapon this spec uses -> REFUSE, naming the
	--     fact. Never "silently equal": the doctrine is that this addon does not
	--     claim a verdict over a comparison it did not make;
	--   * the candidate IS the spec's weapon and the WORN one is not -> the
	--     candidate wins AS THE SPEC'S WEAPON, and the reason says so in the
	--     player's own words (the spec name is the client's own localized
	--     string). Comparing the dagger's 7.2 dps to a sword the spec cannot use
	--     is not a comparison — it is the audit's defect.
	--
	-- An unreadable candidate family inside a resolved policy fails CLOSED: the
	-- spec's requirement is a claim about WHAT KIND of weapon this is, and a
	-- tooltip that does not say cannot support it. The worn side's family is
	-- only ever read to make the "your sword cannot serve this spec" claim, so an
	-- unreadable WORN family simply drops that claim and leaves the comparator's
	-- own answer in place.
	local candSlot, candFamily = Verdict.weaponType(candLines)
	local wornSlot, wornFamily = Verdict.weaponType(wornLines)
	local familySet = Verdict.weaponFamilies(spec)
	if familySet ~= nil and not (candSlot == "ranged" and (wornSlot == "ranged" or wornLines == nil)) then
		if candFamily == nil then
			return answer("UNKNOWN",
				"not judged: cannot tell what kind of weapon this is (its tooltip names no weapon type)")
		end
		if familySet[candFamily] ~= true then
			return answer("UNKNOWN",
				Verdict.weaponWieldReason("refuse", candFamily, wornFamily, spec))
		end
		if wornFamily ~= nil and familySet[wornFamily] ~= true then
			return answer("UPGRADE",
				Verdict.weaponWieldReason("serve", candFamily, wornFamily, spec))
		end
	end

	-- ---- CARD t_1677cd39: THE OFF-HAND PROMOTION ----------------------------
	--
	-- WHAT WAS WRONG. A one-hander candidate was compared to the worn MAIN HAND
	-- and nothing else, so the pair the player would actually end up wearing was
	-- never judged: equipping the candidate displaces the worn main hand into the
	-- off hand, which is a SECOND hand changing (audit fixture S3c).
	--
	-- WHAT IS JUDGED NOW. `ctx` (the caller's off-hand context) says whether slot
	-- 17 is filled and what it holds. When the candidate is a one-hander this spec
	-- can wear in either hand, the worn main hand is promoted into the off hand —
	-- and the pair is judged as a SET, on two channels that are never mixed:
	--   * the main channel is the comparison this function already makes;
	--   * the off channel is the PROMOTED WEAPON'S OWN numbers against the worn
	--     off-hand's own numbers (compareDPS on each weapon's own parse — never
	--     the main hand's dps borrowed for the off hand, which is the audit's I3b
	--     defect in its other form).
	-- The note is only added to a judged UPGRADE (the candidate has to win the
	-- main hand for anything to move), and the promotion is only claimed when the
	-- off channel does not LOSE: if the worn off hand is better than the worn main
	-- hand, nothing is displaced — the player keeps that off-hand weapon and the
	-- candidate is a plain main-hand swap, which is what the comparator already
	-- says. The engine must not name a pair it did not judge.
	--
	-- No `ctx` (every caller before this card) -> no promotion, no note, no
	-- change of any kind.
	local offHandRow = type(ctx) == "table" and ctx.offHand == true
	promotionNote = ""
	if type(ctx) == "table" and not offHandRow
		and (candSlot == "main hand" or candSlot == "one-hand")
		and Verdict.offHandHoldsWeapon(spec)
		and type(wornLines) == "table" then
		-- The weapon that would be promoted has to be one this spec uses: a dagger
		-- spec does not move a sword into its off hand.
		local promotedOk = (familySet == nil) or (wornFamily ~= nil and familySet[wornFamily] == true)
		-- AN EMPTY OFF HAND IS NOT A PROMOTION, and the note says nothing about it:
		-- nothing is displaced, the worn weapon simply stays equipped one slot
		-- over, and the comparator's own answer already covers it. The note's
		-- whole content is "a SECOND hand changes" — which is only true when the
		-- off hand is filled and the promoted weapon outranks what is in it. That
		-- is also what keeps every pre-card weapon row byte-identical (AC-B of
		-- card t_16448f75 pins exactly that class of row).
		if promotedOk and ctx.offFilled == true then
			local offNumbers = weaponNumbers(ctx.offLines)
			local offDpsRead = weaponDPS(offNumbers)
			local _, _, tie = compareDPS(wornNumbers, offNumbers, true, spec)
			if offDpsRead ~= nil and (tie == "more" or tie == "equal") then
				promotionNote = (" (judged as a pair: your equipped weapon moves to your "
					.. "off hand, ahead of the %.2f dps there)"):format(offDpsRead)
			end
		end
	end

	-- ── AN ORDER-ONLY PACK JUDGES A WEAPON ON ITS PUBLISHED TIERS ───────────
	-- (card t_24a4c8ea; re-cut twice, last for the 740f7d5 pin, where the anchor
	-- moved from `answer`'s tail — `onHitNote` became `disclosure` — to
	-- `local statLed`, so the branch still runs after the wieldability refusal.) A
	-- profile with `kind = "order"` and a `tiers` list — Retribution today —
	-- has no invented numeric weights: the published priority IS the source.
	-- It walks Weapon Skill, then Weapon DPS & Speed, then the rest, and the
	-- first tier whose sides differ decides. The DPS comparator below cannot
	-- see that: two weapons that tie on damage per second while one carries
	-- +12 Weapon Skill are called "equal weapon damage per second (10.00)",
	-- and Weapon Skill is the FIRST tier Wowhead publishes for the spec.
	--
	-- WHY THE GATES ARE REPEATED HERE. A non-stat-led class never reaches the
	-- stat-led branch below, so this branch must fail closed on its own terms.
	-- It spends the SAME predicates that branch spends, in the same order: the
	-- parse's unknown/proc words refuse BY NAME, an unpriced word refuses
	-- through Verdict.unpricedWord, and a difference on an unconfirmed unit
	-- refuses through Verdict.unconfirmedDifference. Nothing here is a second
	-- rule — this is the one place a weapon pair for an order-only pack is
	-- decided, so it carries the same refusals instead of skipping them.
	--
	-- The parse is upstream's own (chrome stripped by weaponStatLines, on-hit
	-- lines set aside by weaponDisclosureLines), and every answer travels through
	-- `answer` above, so a proc weapon keeps its clause here too. The DPS and
	-- speed the tooltip PRINTS are folded back in, because the tiers rank them
	-- (the printed number is the arithmetic; the parse keeps only stats).
	local orderProfile = type(spec) == "table" and Verdict.profileFor(spec) or nil
	if Verdict.isOrderProfile(orderProfile) then
		local api = type(apiBySide) == "table" and apiBySide or nil
		local candWords = api and select(1, apiSideResolve(rawget(api, "candidate"))) or nil
		local wornWords = api and select(1, apiSideResolve(rawget(api, "worn"))) or nil
		-- The scoped AC-C gate (see the partition above `answer`): this
		-- branch never consulted the unmapped list at all before
		-- v0.3.61, so a priced unverified key on a weapon pair was
		-- silently dropped here. Candidate first, then worn — the order
		-- gates 5a/8a speak in — and ahead of the fill check below, as
		-- gate 5a stands ahead of gate 6.
		if gateCandPriced ~= nil then
			return answer(cannotClassify("candidate", gateCandPriced,
				"a client stat key this addon has not verified"))
		end
		if gateWornPriced ~= nil then
			return answer(cannotClassify("worn", gateWornPriced,
				"a client stat key this addon has not verified"))
		end
		if wornLines == nil then
			-- The slot is empty: filling it is an upgrade, and a candidate the
			-- parse cannot place must not be waved in.
			local fillStats, fillProc, fillUnknown =
				parseSide(weaponDisclosureLines(weaponStatLines(candLines)), "candidate", candWords)
			local bad = fillUnknown or fillProc
			if bad ~= nil then
				return answer(cannotClassify("candidate", tostring(bad)))
			end
			local unpricedFill = Verdict.unpricedWord(fillStats)
			if unpricedFill ~= nil then
				return answer("UNKNOWN", Verdict.unpricedWordReason(unpricedFill))
			end
			return answer("UPGRADE", "upgrade: fills the weapon slot")
		end
		local tierCand, tierProc, tierUnknown =
			parseSide(weaponDisclosureLines(weaponStatLines(candLines)), "candidate", candWords)
		local tierEq, tierEqProc, tierEqUnknown =
			parseSide(weaponDisclosureLines(weaponStatLines(wornLines)), "worn", wornWords)
		local badCand = tierUnknown or tierProc
		local badEq = tierEqUnknown or tierEqProc
		if badCand ~= nil then
			return answer(cannotClassify("candidate", tostring(badCand)))
		end
		if badEq ~= nil then
			return answer(cannotClassify("worn", tostring(badEq)))
		end
		local unpriced = Verdict.unpricedWord(tierCand) or Verdict.unpricedWord(tierEq)
		if unpriced ~= nil then
			return answer("UNKNOWN", Verdict.unpricedWordReason(unpriced))
		end
		local unconfirmed = Verdict.unconfirmedDifference(tierCand, tierEq)
		if unconfirmed ~= nil then
			return answer("UNKNOWN", Verdict.unpricedWordReason(unconfirmed))
		end
		-- A FILLED worn slot whose side yielded no DPS, against a
		-- candidate that carries one, fails closed HERE rather than at
		-- the walk: the fold below would enter the candidate's WeaponDps
		-- against an ABSENT worn entry, and orderVerdict reads an absent
		-- word as 0 — the two-hand combined-worn shape (an off half the
		-- seam could not clear leaves the combined side with no DPS
		-- line) turned a 1.0-dps Fishing Pole's 1 - 0 into a first-tier
		-- gain over a dual-wield pair (the friend's verdict, Dec 1
		-- 2026). compareDPS fails this exact shape closed on its own
		-- path; the order branch spends the same sentence rather than be
		-- the weaker of the two. A candidate with no readable DPS folds
		-- nothing either way and is untouched, as today.
		if wornSlotFilled and weaponDPS(candNumbers) ~= nil
			and weaponDPS(wornNumbers) == nil then
			return answer("UNKNOWN", "cannot read the worn weapon's damage-per-second")
		end
		if type(candNumbers) == "table" then
			if candNumbers.dps then tierCand.WeaponDps = candNumbers.dps end
			if candNumbers.speed then tierCand.WeaponSpeed = candNumbers.speed end
		end
		if type(wornNumbers) == "table" then
			if wornNumbers.dps then tierEq.WeaponDps = wornNumbers.dps end
			if wornNumbers.speed then tierEq.WeaponSpeed = wornNumbers.speed end
		end
		-- A7(d) Phase 0 / 1A / 2 / 3: weapon authority hook for Tank, Healer, Caster,
		-- and Physical (modeled weapons + Hunter stat sticks + wands + thrown). Guarded at
		-- slot level: non-proc, and same-configuration (melee 2H vs 2H or 1H vs 1H,
		-- ranged vs ranged, wand vs wand, or thrown vs thrown).
		local wandSameConfig = (not Verdict.LEGACY_DOMINANCE_DECIDES)
			and (not seen.onHit)
			and candFamily == "wand" and wornFamily == "wand"
		local thrownSameConfig = (not Verdict.LEGACY_DOMINANCE_DECIDES)
			and (not seen.onHit)
			and candFamily == "thrown" and wornFamily == "thrown"
			and tierCand.WandDps == nil and tierEq.WandDps == nil
		local weaponAuthoritySameConfig = (not Verdict.LEGACY_DOMINANCE_DECIDES)
			and (not seen.onHit)
			and candSlot ~= nil and wornSlot ~= nil
			and candFamily ~= "wand" and wornFamily ~= "wand"
			and candFamily ~= "thrown" and wornFamily ~= "thrown"
			and tierCand.WandDps == nil and tierEq.WandDps == nil
			and (
				(candSlot ~= "ranged" and wornSlot ~= "ranged"
					and ((candSlot == "two-hand") == (wornSlot == "two-hand")))
				or (candSlot == "ranged" and wornSlot == "ranged")
			)
		local wSlotWord
		if candSlot == "ranged" then
			if candFamily ~= nil and candFamily == wornFamily
				and (candFamily == "bow" or candFamily == "gun" or candFamily == "crossbow") then
				wSlotWord = candFamily
			else
				wSlotWord = "ranged"
			end
		elseif offHandRow then
			wSlotWord = "off hand weapon"
		elseif candSlot == "two-hand" then
			wSlotWord = "two-hand"
		else
			wSlotWord = "main hand"
		end
		local weaponMeta = {
			is2H = (candSlot == "two-hand"),
			eqIsDagger = (wornFamily == "dagger"),
			candIsDagger = (candFamily == "dagger"),
		}
		if (type(ctx) == "table" and (ctx.isBundle == true or ctx.combinedWorn == true or ctx.crossConfig == true))
			or (candSlot ~= nil and wornSlot ~= nil and (candSlot == "two-hand") ~= (wornSlot == "two-hand")) then
			weaponMeta.isBundle = true
		end
		local wTieCtx
		do
			local function wLineName(lines, override, fallback)
				if type(override) == "string" then
					local n = deColour_(override):gsub("^%s+", ""):gsub("%s+$", "")
					if n ~= "" then return n end
				end
				if type(lines) == "table" and type(lines[1]) == "string" then
					local n = deColour_(lines[1]):gsub("^%s+", ""):gsub("%s+$", "")
					if n ~= "" then return n end
				end
				return fallback
			end
			wTieCtx = {
				candName = wLineName(candLines, type(ctx) == "table" and ctx.candName or nil, "candidate"),
				wornName = wLineName(wornLines, type(ctx) == "table" and ctx.wornName or nil, "worn"),
				weaponNumbers = { cand = candNumbers, worn = wornNumbers },
				isWeapon = not thrownSameConfig,
				isBundle = weaponMeta.isBundle == true,
				slotWord = wandSameConfig and "wand" or (thrownSameConfig and "thrown" or wSlotWord),
				weaponMeta = weaponMeta,
			}
		end
		local wAuthorityOwned = false
		local wAuthorityFallback = nil
		local wAuthorityKey = nil
		if wandSameConfig then
			local wandCand, wandEq = {}, {}
			for k, v in pairs(tierCand) do wandCand[k] = v end
			for k, v in pairs(tierEq) do wandEq[k] = v end
			wandCand.WandDps = wandCand.WandDps or wandCand.WeaponDps
			wandCand.WeaponDps = nil
			wandEq.WandDps = wandEq.WandDps or wandEq.WeaponDps
			wandEq.WeaponDps = nil
			local HA = Verdict.healerAuthority
			if type(HA) == "table" and type(HA.owns) == "function"
				and HA.owns(spec, "wand") == true and type(HA.decide) == "function" then
				wAuthorityOwned = true
				local ht, hr, hd, hfb = HA.decide(wandCand, wandEq, spec, totals, "wand", wTieCtx)
				if ht ~= nil then
					local av, ar = answer(ht, hr, hd)
					return av, ar, hd
				end
				wAuthorityFallback, wAuthorityKey = hfb, "healerFallback"
			else
				local CA = Verdict.casterAuthority
				if type(CA) == "table" and type(CA.owns) == "function"
					and CA.owns(spec, "wand") == true and type(CA.decide) == "function" then
					wAuthorityOwned = true
					local ct, cr, cd, cfb = CA.decide(wandCand, wandEq, spec, totals, "wand", wTieCtx)
					if ct ~= nil then
						local av, ar = answer(ct, cr, cd)
						return av, ar, cd
					end
					wAuthorityFallback, wAuthorityKey = cfb, "casterFallback"
				end
			end
		elseif thrownSameConfig then
			local TA = Verdict.tankAuthority
			if type(TA) == "table" and type(TA.owns) == "function"
				and TA.owns(spec, "thrown") == true and type(TA.decide) == "function" then
				wAuthorityOwned = true
				local at, ar, ad, afb = TA.decide(tierCand, tierEq, spec, totals, "thrown", wTieCtx)
				if at ~= nil then
					local av, ar2 = answer(at, ar, ad)
					return av, ar2, ad
				end
				wAuthorityFallback, wAuthorityKey = afb, "tankFallback"
			else
				local PY = Verdict.physicalAuthority
				if type(PY) == "table" and type(PY.owns) == "function"
					and PY.owns(spec, "thrown") == true and type(PY.decide) == "function" then
					wAuthorityOwned = true
					local pt, pr, pd, pfb = PY.decide(tierCand, tierEq, spec, totals, "thrown", nil, wTieCtx)
					if pt ~= nil then
						local av, ar = answer(pt, pr, pd)
						return av, ar, pd
					end
					wAuthorityFallback, wAuthorityKey = pfb, "physicalFallback"
				end
			end
		elseif weaponAuthoritySameConfig then
			local TA = Verdict.tankAuthority
			if type(TA) == "table" and type(TA.owns) == "function"
				and TA.owns(spec, wSlotWord) == true and type(TA.decide) == "function" then
				wAuthorityOwned = true
				local at, ar, ad, afb = TA.decide(tierCand, tierEq, spec, totals, wSlotWord, wTieCtx)
				if at ~= nil then
					local av, ar2 = answer(at, ar, ad)
					return av, ar2, ad
				end
				wAuthorityFallback, wAuthorityKey = afb, "tankFallback"
			else
				local HA = Verdict.healerAuthority
				if type(HA) == "table" and type(HA.owns) == "function"
					and HA.owns(spec, wSlotWord) == true and type(HA.decide) == "function" then
					wAuthorityOwned = true
					local ht, hr, hd, hfb = HA.decide(tierCand, tierEq, spec, totals, wSlotWord, wTieCtx)
					if ht ~= nil then
						local av, ar = answer(ht, hr, hd)
						return av, ar, hd
					end
					wAuthorityFallback, wAuthorityKey = hfb, "healerFallback"
				else
					local CA = Verdict.casterAuthority
					if type(CA) == "table" and type(CA.owns) == "function"
						and CA.owns(spec, wSlotWord) == true and type(CA.decide) == "function" then
						wAuthorityOwned = true
						local ct, cr, cd, cfb = CA.decide(tierCand, tierEq, spec, totals, wSlotWord, wTieCtx)
						if ct ~= nil then
							local av, ar = answer(ct, cr, cd)
							return av, ar, cd
						end
						wAuthorityFallback, wAuthorityKey = cfb, "casterFallback"
					else
						local PY = Verdict.physicalAuthority
						if type(PY) == "table" and type(PY.owns) == "function"
							and PY.owns(spec, wSlotWord) == true and type(PY.decide) == "function" then
							wAuthorityOwned = true
							local pt, pr, pd, pfb = PY.decide(tierCand, tierEq, spec, totals, wSlotWord, weaponMeta, wTieCtx)
							if pt ~= nil then
								local av, ar = answer(pt, pr, pd)
								return av, ar, pd
							end
							wAuthorityFallback, wAuthorityKey = pfb, "physicalFallback"
						end
					end
				end
			end
		end
		-- The pool floor rides this seam too (see poolFromTotals): the
		-- stat-led weapon judgement measures its shares against the
		-- floored pool; the WeaponDps denominators inside orderVerdict
		-- read the compared items' own DPS, never the pool.
		local floorPool, floorApplied = poolFromTotals(totals, spec)
		local tv, tr, td = Verdict.orderVerdict(tierCand, tierEq, spec, nil, orderProfile, true, floorPool)
		-- (fk/healer-spellpower-fold) "Healer math wins": a lopsided Downgrade
		-- goes through the seam as the Trade-off it replaced; if the model does
		-- not answer, the Downgrade is put back below (Verdict.lopsidedDeferred).
		local lopV, lopR, lopD
		if type(totals) == "table" then
			local dv, dr, dd = Verdict.lopsidedDeferred(tv, td)
			if dv ~= nil then
				lopV, lopR, lopD = tv, tr, td
				tv, tr, td = dv, dr, dd
			end
		end
		-- THE HEALER WEAPON SEAM (see Verdict.healingContext). The armour rule:
		-- the strict layer has answered, and ONLY its Trade-off bucket goes to
		-- the model, only with totals, only while the flag is on, and only in a
		-- healing evaluation. The model sees the healing view of the pair; what
		-- that view leaves out is disclosed on the answer, never dropped.
		-- Wonder audit A-8: the disclosure this seam appends to the trade-off
		-- reason (the cause sentence, the role hint), kept so the lopsided
		-- restore below can carry it onto the Downgrade it restores.
		local seamSuffix = nil
		if tv == TRADE_OFF and type(totals) == "table" and not wAuthorityOwned and wAuthorityFallback == nil then
			local Arb = rawget(_G, "Arbitration")
			if type(Arb) == "table" and Arb.ENABLED == true then
				td = (type(td) == "table") and td or {}
				-- A decline or a skip keeps the word and says why: the ranked
				-- movement with its sizes, and the cause sentence.
				local function keepWithCause(hc, he, why)
					local sized = Verdict.sizedTradeOffText(hc, he, orderProfile)
					local plain = type(td.tradeOffText) == "string" and td.tradeOffText or nil
					if sized ~= nil and plain ~= nil and type(tr) == "string" then
						local i, j = tr:find(plain, 1, true)
						if i ~= nil then tr = tr:sub(1, i - 1) .. sized .. tr:sub(j + 1) end
					end
					tr = tostring(tr or "") .. ". Healer model: " .. tostring(why)
					seamSuffix = ". Healer model: " .. tostring(why)
				end
				-- The model is asked only about a pair it can see whole. An
				-- enchant on either side that may change healing (never priced)
				-- keeps the pair out, and is named. (fk/healer-spellpower-fold)
				-- A Spell Power difference no longer does: Verdict.arbitrate
				-- hands it to the model as the Healing it is.
				local blind
				local eSide, ePayload = Verdict.healingEnchant(candLines, wornLines)
				if eSide ~= nil then
					local whose = (eSide == "worn") and "the equipped weapon's" or "the hovered weapon's"
					blind = "not asked — " .. whose .. " enchant"
						.. ((ePayload ~= "") and (", " .. ePayload .. ",") or "")
						.. " may change healing, and enchants are never priced"
				end
				if Verdict.healingContext(spec) then
					local hc, he, excluded = Verdict.healerView(tierCand, tierEq, orderProfile)
					if blind ~= nil then
						-- NOT asked, so such a pair can never turn green on a
						-- model that cannot see part of its healing.
						keepWithCause(hc, he, blind)
					else
						local hv, hr, hd = Verdict.arbitrate(hc, he, spec, totals)
						if hv ~= nil then
							td.arbitration = hd
							-- This answer bypasses `answer`, so the ignored-key
							-- disclosure is appended here, under the same rule
							-- (a judged verdict only).
							local hrOut = tostring(hr or "") .. healerDisclosure(candLines, wornLines, excluded)
							if ignoredSuffix ~= "" and WEAPON_JUDGED[tostring(hv)] then
								hrOut = hrOut .. ignoredSuffix
								td.unverifiedIgnored = ignoredLabels
							end
							return hv, hrOut, td
						end
						if type(hd) == "table" and hd.declined == true then
							if HEALER_V2_FALLBACK_CAUSE[hd.cause] then
								local mv, mReason, mDetail = Verdict.arbitrateModel(hc, he, spec, totals)
								if mv ~= nil then
									td.arbitration = mDetail
									local hrOut = tostring(mReason or "") .. healerDisclosure(candLines, wornLines, excluded)
									if ignoredSuffix ~= "" and WEAPON_JUDGED[tostring(mv)] then
										hrOut = hrOut .. ignoredSuffix
										td.unverifiedIgnored = ignoredLabels
									end
									return mv, hrOut, td
								end
							end
							td.arbitration = hd
							keepWithCause(hc, he, hd.why)
						end
					end
				elseif blind == nil and Verdict.healerRoleHint(spec) then
					-- The hint promises a judgement, so it appears only where
					-- `/up role spell` really would send the pair to the model.
					tr = tostring(tr or "") .. ". " .. Verdict.HEALER_ROLE_HINT
					seamSuffix = ". " .. Verdict.HEALER_ROLE_HINT
					-- The mark, beside the sentence (the armour seam's
					-- own discipline): the window row's detail names the
					-- note from the detail, not from the prose.
					if type(td) == "table" then td.healerHint = true end
				end
			end
		end
		if (tv == TRADE_OFF or lopV ~= nil) and type(totals) == "table"
			and not Verdict.healingContext(spec)
			and not wAuthorityOwned and wAuthorityFallback == nil then
			local mv, mReason, mDetail = Verdict.arbitrateModel(tierCand, tierEq, spec, totals)
			if mv ~= nil then
				if lopV ~= nil then td = lopD end
				td = (type(td) == "table") and td or {}
				td.arbitration = mDetail
				local av, ar = answer(mv, mReason, td)
				return av, ar, td
			end
		end
		if lopV ~= nil then
			-- Not answered by the model: the lopsided Downgrade stands.
			if type(td) == "table" and td.arbitration ~= nil and type(lopD) == "table" then
				lopD.arbitration = td.arbitration
			end
			-- Wonder audit A-8: when no arbitration detail carries the
			-- seam's disclosure (the blind case sets none), the suffix the
			-- seam appended to the trade-off reason rides onto the restored
			-- Downgrade — the identical non-lopsided pair keeps its cause
			-- text, and so does this one.
			if not (type(td) == "table" and td.arbitration ~= nil)
				and seamSuffix ~= nil and type(lopR) == "string" then
				lopR = lopR .. seamSuffix
			end
			tv, tr, td = lopV, lopR, lopD
		end
		-- The pool floor's attribution, as at the armour seam: a word
		-- whose floor decided the final verdict is named on the detail.
		-- (An arbitration answer inside the seam returned earlier; the
		-- restored lopsided Downgrade is attributed against the verdict
		-- that actually ships.)
		if floorApplied ~= nil and type(td) == "table" then
			local decided = poolFloorAttribution(tv, floorPool, floorApplied, function(p)
				local av2 = Verdict.orderVerdict(tierCand, tierEq, spec, nil, orderProfile, true, p)
				return av2
			end)
			if decided ~= nil then td.poolFloor = decided end
		end
		if wAuthorityFallback ~= nil and wAuthorityKey ~= nil then
			td = (type(td) == "table") and td or {}
			td[wAuthorityKey] = wAuthorityFallback
		end
		if type(td) == "table" and type(td.tieBreak) == "table"
			and type(td.tieBreak.basis) == "table" and td.tieBreak.basis.axisLabel == "order" then
			local tb = td.tieBreak
			local cn = (type(wTieCtx) == "table" and wTieCtx.candName ~= "candidate") and wTieCtx.candName or nil
			local wn = (type(wTieCtx) == "table" and wTieCtx.wornName ~= "worn") and wTieCtx.wornName or nil
			if tb.winner == "candidate" then
				if cn and tb.winnerItem == "candidate" then tb.winnerItem = cn end
				if wn and tb.loserItem == "equipped item" then tb.loserItem = wn end
			else
				if wn and tb.winnerItem == "equipped item" then tb.winnerItem = wn end
				if cn and tb.loserItem == "candidate" then tb.loserItem = cn end
			end
		end
		local av, ar = answer(tv, tr, td)
		return av, ar, td
	end
	local statLed = type(spec) == "table"
		and Verdict.weaponStatLed(spec.class, spec.role, spec.clientRole)
		and type(spec.order) == "table"
	if not statLed then
		-- EVERY other case — a melee role, a hybrid with no resolved role, an
		-- unknown class, a stat-led class whose order did not resolve, no spec at
		-- all — is today's comparator, byte-for-byte, reason string included, for
		-- every pair it can actually READ. The one exception to "byte-for-byte"
		-- is the refusal immediately below: a pair carrying a line nobody read.
		local verdict, reason, tie = compareDPS(candNumbers, wornNumbers, wornSlotFilled, spec)
		-- (card t_f304a91c) A CLAIM MAY NOT BE MADE OVER A LINE NOBODY READ.
		--
		-- The pair above IS judged on damage per second — that ruling does not
		-- move — but this path used to return that answer over a tooltip whose
		-- stat lines it had never parsed, so a melee weapon carrying "+15 Frost
		-- Resistance" answered "equal weapon damage per second (5.90)": a
		-- confident claim over text nobody read. Card t_d5c915f2 (#93) set the
		-- caster side's answer for exactly that state — fail closed, name the
		-- line — and this is the SAME refusal, not a second one: the same
		-- cannotClassify wording (side clause included, as card t_fc11dd1c left
		-- it), the same suppression channel (parseSide's proc/unknown returns),
		-- the same CANDIDATE-then-WORN order evaluate's gates 5 and 8 use, and
		-- the same line list the stat-led branch judges on — chrome stripped,
		-- and the named-not-priced lines (an on-hit proc, an enchant) set aside
		-- by weaponDisclosureLines, because both are NAMED by `answer` below
		-- and refusing for either would silence every proc or enchanted weapon
		-- in the game (the #93 doctrine, and card t_c65cc350's).
		--
		-- It fires on every pair carrying such a line, not only on the equal
		-- claim: the ruling's own words are "an unreadable line on a melee pair
		-- fails closed and names the line", and a more/less answer is as much a
		-- verdict over text nobody read as an equality is. What it never does is
		-- judge a READABLE pair differently — the dps answer is returned
		-- untouched below, which is the ruling's other half.
		--
		-- The client's own stat read is passed exactly as the stat-led branch
		-- passes it, so a line the CLIENT can name is read rather than refused —
		-- the live "Equip: Increases attack power by 20." is a sentence the text
		-- reader cannot place and the client's ITEM_MOD_ATTACK_POWER explains.
		-- It is the same channel that keeps the caster side off that wall, and
		-- an absent read (nil apiBySide) fails closed exactly as it does there.
		--
		-- (the unification, owner's ruling 2026-12-01) Card t_9d718a77 had
		-- already refused the EQUAL claim over an unplaced line, from inside
		-- the tie branch, parsing BLIND (no client read) and in a tie-qualified
		-- sentence of its own. That refusal is superseded by this one: one
		-- refusal, the client read honoured, so a line the client can place is
		-- placed and the dps answer stands, and only a genuinely unplaceable
		-- line refuses. The card's GATE — Verdict.beyondResolution over the
		-- placed words — is kept, and runs on this same parse below.
		--
		-- COST: the parse now runs on EVERY melee row (before card t_f304a91c
		-- it ran only on the equal branch). It is the same parse, over the same
		-- handful of lines, that the stat-led branch has always run on every
		-- caster row; a melee row is not more frequent than a caster row in the
		-- bag walk, and nothing here allocates per frame.
		local api = type(apiBySide) == "table" and apiBySide or nil
		local candWords = apiSideResolve(api and rawget(api, "candidate"))
		local wornWords = apiSideResolve(api and rawget(api, "worn"))
		local candSide = weaponDisclosureLines(weaponStatLines(candLines))
		local eqSide   = weaponDisclosureLines(weaponStatLines(wornLines))
		local candStats, candProc, candUnknown = parseSide(candSide, "candidate", candWords)
		local eqStats,   eqProc,   eqUnknown   = parseSide(eqSide,   "worn",      wornWords)
		-- CANDIDATE first, then WORN — the order evaluate's gates 5 and 8 speak
		-- in. One refusal: the pair is refused by the FIRST line nobody read,
		-- and the reason names that line and its side, through the one helper
		-- every suppression gate in this file speaks through.
		local unread, unreadSide = candProc or candUnknown, "candidate"
		if unread == nil then unread, unreadSide = eqProc or eqUnknown, "worn" end
		if unread ~= nil then
			return cannotClassify(unreadSide, unread)
		end
		-- (card t_ee04ad6d) THE ONE EXCEPTION, and it is the claim this path
		-- cannot support: an "equal" on damage per second while the two sides
		-- differ MORE than the tooltip's own step on a word it can measure (Hit,
		-- Crit). The DPS numbers are level; the pair is not the same, and the
		-- basis in force cannot place the difference, so the row declines and
		-- NAMES the word instead of asserting sameness. The more/less branches
		-- are deliberately NOT gated: they claim an ordering on the DPS channel,
		-- which stays true, and widening this into "a melee weapon is judged on
		-- its stats" is the re-basing card t_16448f75 ruled out.
		--
		-- (card t_f304a91c) The stats this gate reads are the ones parsed above,
		-- so the gate and the refusal cannot disagree about what the pair says.
		if tie == "equal" then
			local hidden = Verdict.beyondResolution(candStats, eqStats)
			if hidden ~= nil then
				return "UNKNOWN", Verdict.equalClaimReason(hidden)
			end
		end
		return answer(verdict, reason)
	end

	-- (card t_4590ab7e, item 2) WHICH ROLE REACHES THE WEAPON PATH. Where the
	-- client named TANK, the terms are the TANK role's own (tankWeaponOrder): the
	-- stats its tank weight pack prices. Everywhere else `order` IS spec.order, so
	-- the melee/spell rows — and every row on a class with no tank pack — are
	-- byte-identical to today. The ORDER itself is untouched: spec.order still
	-- resolved through the ROLE_ALIAS fold (`spell`), which is what keeps a Prot
	-- paladin's rows out of the UNKNOWN branch.
	local order = Verdict.tankWeaponOrder(spec.class, spec.role, spec.clientRole)
		or spec.order
	-- A4 (card t_ce1c4a4f): COPY the spec, then replace ONLY the order. The
	-- hand-built table this replaces dropped `context` (and every other field a
	-- later spec grows), so a TANK weapon reached Verdict.evaluate — and with it
	-- the arbitration — with no situation at all: the model would price the pair
	-- for the default context while the player had set another. A spec that
	-- loses a field at a seam is a wrong answer waiting for someone to build it.
	local cmpSpec = spec
	if order ~= spec.order then
		cmpSpec = {}
		for k, v in pairs(spec) do cmpSpec[k] = v end
		cmpSpec.order = order
	end

	local api = type(apiBySide) == "table" and apiBySide or nil
	local candWords = apiSideResolve(api and rawget(api, "candidate"))
	local wornWords = apiSideResolve(api and rawget(api, "worn"))
	-- The scoped AC-C gates (v0.3.61), the same partition the order
	-- branch spends: only a key naming a stat the profile in force
	-- prices refuses; an unpriced key is disclosed on the judged answer
	-- (evaluate's own gates, reached at the tail of this branch, apply
	-- the same partition to the same read, so the two cannot disagree).
	if gateCandPriced ~= nil then
		return cannotClassify("candidate", gateCandPriced,
			"a client stat key this addon has not verified")
	end
	if gateWornPriced ~= nil then
		return cannotClassify("worn", gateWornPriced,
			"a client stat key this addon has not verified")
	end

	-- An EMPTY slot keeps today's exact answer AND reason: filling the main hand
	-- with a caster weapon is still an upgrade. Deliberately NOT routed through
	-- evaluate(): its gate 6 words this with the chest sentinel its callers
	-- rewrite per slot, and there is no such rewrite on the weapon branch.
	if wornLines == nil then
		-- (card t_e2603a9c, item 1 — the R6 placement rule on the weapon
		-- path: a candidate carrying a word whose unit is unconfirmed (the
		-- UNCONFIRMED_UNITS list) cannot be waved in to fill the slot,
		-- whatever its DPS; since card C1 only a ruled unconfirmed unit
		-- closes the pair, and on the weapon path it can arrive only through
		-- apiBySide.) The parse must succeed for the gate to speak; a
		-- side that does not parse keeps the pre-card shortcut, so a
		-- suppression never changes answer or reason (the byte-identical rule
		-- holds for such rows).
		-- (card t_c65cc350) ... and by the same rule the enchant is out of it, so
		-- an enchant can never wave a weapon into an empty slot either.
		local fillSide = weaponDisclosureLines(weaponStatLines(candLines))
		local fillStats, fillProc, fillUnknown = parseSide(fillSide, "candidate", candWords)
		if fillProc == nil and fillUnknown == nil then
			local unpricedFill = Verdict.unpricedWord(fillStats)
			if unpricedFill ~= nil then
				return "UNKNOWN", Verdict.unpricedWordReason(unpricedFill)
			end
		end
		return answer("UPGRADE", "upgrade: fills the weapon slot")
	end

	local candSide, eqSide = weaponStatLines(candLines), weaponStatLines(wornLines)
	-- (card t_d5c915f2) The on-hit proc is set aside from the STAT parse — it is
	-- named on the answer instead (the `answer` clause above) — so it cannot
	-- suppress a weapon the way an unplaceable line must. Nothing else about the
	-- parse changes, and a pair with no proc is byte-identical.
	-- (card t_c65cc350) The enchant goes with it, from BOTH sides: that is what
	-- keeps it out of the score as well as out of the suppression channel (the
	-- worn side would otherwise FOLD a placeable payload into its stats, the
	-- armour rule), and it is what makes the owner's own pair judge instead of
	-- refusing.
	candSide, eqSide = weaponDisclosureLines(candSide), weaponDisclosureLines(eqSide)
	-- WHY THIS PARSES THE SIDES *AND* evaluate() PARSES THEM AGAIN. Gate 7 of
	-- evaluate() reads "a filled slot whose stats yielded nothing" as
	-- UNREADABLE. For ARMOUR that is right — every armour piece prints Armor, so
	-- nothing readable means the read failed. For a WEAPON it is wrong: a
	-- stat-less weapon is a real, common item and its tooltip was read
	-- completely. So the no-stat-content WORN side is decided HERE, where the
	-- parse can tell "carries no stats" from "could not be read", and evaluate()
	-- keeps doing what it has always done for every pair with stats on the worn
	-- side. The cost is one extra parse of ~10 short lines on the hover path;
	-- there is no client call and no state.
	local candStats, candProc, candUnknown = parseSide(candSide, "candidate", candWords)
	local eqStats,   eqProc,   eqUnknown   = parseSide(eqSide,   "worn",      wornWords)
	local suppressed = candProc ~= nil or candUnknown ~= nil
		or eqProc ~= nil or eqUnknown ~= nil
	-- (card t_e2603a9c, item 1 — the unpriced-stat gate, applied at the
	-- WEAPON's decision points per the #39 seam: ChestAdvisor.
	-- _twoHandCombinedWorn hands the COMBINED side to THIS function as
	-- plain lines, and the seam names the compareWeapon calls as the
	-- application place. So ONE correction — the Verdict.unpricedWord
	-- vocabulary, one word map, no second parser — reaches the two-hander
	-- judgement exactly as it reaches the stat-led armour pair.) Either side
	-- carrying a word whose unit is unconfirmed (the UNCONFIRMED_UNITS list)
	-- fails the pair closed BEFORE the weapon's early decisions — the
	-- statless-worn UPGRADE and the level-stats DPS call — none of which
	-- reaches the matching gate inside Verdict.evaluate. Since card C1 only
	-- a ruled unconfirmed unit closes the pair, and on the weapon path it
	-- can arrive only through apiBySide. The `statLed == nil` guard ABOVE
	-- owns the scope: a class without a resolved order stays on the plain
	-- DPS call, and the DPS-only answer otherwise stands, untouched.
	if not suppressed then
		local unpriced = Verdict.unpricedWord(candStats)
			or Verdict.unpricedWord(eqStats)
		if unpriced ~= nil then
			return "UNKNOWN", Verdict.unpricedWordReason(unpriced)
		end
		-- Gate 8c on the WEAPON path (card t_d53877b1, option C): the same
		-- difference-based unconfirmed-unit guard through the same ONE predicate
		-- — a weapon can carry a hit/crit line as readily as a chest piece, and
		-- a pair left unguarded here would answer on the DPS channel a question
		-- the armour path refuses. Same reason shape, same words.
		local unconfirmedDiff = Verdict.unconfirmedDifference(candStats, eqStats)
		if unconfirmedDiff ~= nil then
			return "UNKNOWN", Verdict.unpricedWordReason(unconfirmedDiff)
		end
	end
	local outcome = nil
	if not suppressed then
		outcome = Verdict.dominance(candStats, eqStats, order)
	end


	if not suppressed and next(eqStats) == nil then
		-- The worn weapon carries NO stat at all: a KNOWN absence (every line on
		-- it parsed cleanly, so nothing suppressed and no stat is hidden), not a
		-- failed read.
		if outcome == "dominant" then
			-- The candidate carries something the worn item does not. Dominance's
			-- own one-sided rule counts that as a gain, and the reason is worded
			-- with the same winReason() grammar evaluate() uses, so the tooltip's
			-- reason-word parsing cannot tell the two apart.
			-- (No `allow` wrapper is needed here: a weapon tooltip names no typed
			-- armour slot, so lowerArmorReason is nil for every weapon pair.)
			for _, word in ipairs(order) do
				if (candStats[word] or 0) > 0 then return answer("UPGRADE", winReason(word)) end
			end
			return answer("UPGRADE", winReason())
		end
		-- Nothing the stats can decide on: both weapons carry no stat, or the
		-- candidate's only stat is outside the role's order (spell power — see
		-- this section's note). The DPS tie-break is today's answer — but its
		-- EQUAL claim is checked against what the pair's stats can measure first
		-- (card t_d5c915f2): a candidate that is measurably ahead on Hit or Crit
		-- must not be called "the same" just because the order does not carry
		-- the word. The gate is the melee branch's own rule, one helper away.
		local dv, dr, tie = compareDPS(candNumbers, wornNumbers, wornSlotFilled, cmpSpec)
		local v, r = equalClaimOnStats(dv, dr, tie, candStats, eqStats, cmpSpec)
		return answer(v, r)
	end

	if not suppressed and outcome == nil then
		-- The stats are LEVEL on every term of the role's own order (or absent on
		-- both sides): there is no caster-stat difference for DPS to outvote, so
		-- DPS decides — today's comparator, today's strings. This is the whole of
		-- option (b)'s "DPS as a minor term": level stats are the only case in
		-- which DPS is consulted at all. The equal claim is gated exactly as it
		-- is on the melee branch and on the worn-side-empty branch above (card
		-- t_d5c915f2): level on the ORDER is not the same fact as level on the
		-- pair.
		local dv2, dr2, tie2 = compareDPS(candNumbers, wornNumbers, wornSlotFilled, cmpSpec)
		local v2, r2 = equalClaimOnStats(dv2, dr2, tie2, candStats, eqStats, cmpSpec)
		return answer(v2, r2)
	end

	-- The stats decide — or a line suppressed somewhere, which is fail-closed
	-- exactly as on the armour path. This IS the armour comparator, called with
	-- the same spec the armour rows are judged by: one dominance walk, one
	-- weighted layer, one set of reason strings. `cmpSpec` differs from `spec`
	-- ONLY in its `order` — and only where the client named TANK (card
	-- t_4590ab7e, item 2); the weights the layer consults are reached through
	-- class/role/clientRole, which are carried across unchanged.
	--
	-- `totals` deliberately does NOT ride through (Wonder audit A-7). A
	-- former comment claimed this call reaches the same TRADE_OFF_SEAM the
	-- armour path uses; with shipped profiles it cannot — every shipped
	-- profile is order-kind, the order branch above has already returned
	-- for any spec whose profile resolves, and where no profile resolves
	-- `Verdict.evaluate` answers UNKNOWN before a trade-off exists for the
	-- seam to act on. Weapon arbitration has exactly one live route: the
	-- order branch's healer seam, with its healingContext gate, healerView
	-- and enchant blind guard. If a numeric weights pack ever makes this
	-- call arbitrable, it must be routed through that same contract first,
	-- not silently through this one. The third return is the judge's
	-- detail; `answer` passes it out without reading it.
	local ev, er, ed = Verdict.evaluate({ canUse = canUse, line = candSide },
		{ line = eqSide }, cmpSpec, api, nil, nil)
	return answer(ev, er, ed)
end

-- Tank path (card t_89440dfa): the relevance-set and dominance helpers are
-- exposed beside the additive tooltip helpers above, for the same reason — the
-- tooltip surface and the tests read through THESE functions rather than
-- re-implementing the vocabulary, so a second, divergent copy of the
-- dominance rule cannot exist.
-- (Verdict.relevanceSet and Verdict.dominance are defined above; these
-- assignments are the explicit export list the module's own tests read.)

-- ---- Additive tooltip helpers (card t_ed71a583) -----------------------------
--
-- The card asks the player to SEE the verdict and the read numbers on the item
-- tooltip. That needs two pieces of knowledge this module already owns, and
-- NOTHING else:
--
--   1. what the two items' stat tables are  -> parseSide/parseLine_ (above);
--   2. what the per-stat difference is      -> arithmetic on those tables.
--
-- Both are exposed here as ADDITIVE, READ-ONLY helpers beside `evaluate`, the
-- same precedent `classRoleOrder` and `clientRoleWord` set. `evaluate` itself is
-- byte-unchanged: the card forbids a second parser in the UI file (two parsers
-- diverge, and a divergent parser is a silent wrong answer), so the tooltip
-- surface reads through THESE functions and never re-implements the vocabulary.
--
-- No weight, no coefficient, no estimate appears below. Every number a caller
-- prints comes from the client's own tooltip text, parsed by the comparator's
-- own parser and subtracted from the other side's own number.

-- The stat words of one item's raw tooltip lines, through the comparator's own
-- parser. `side` is "candidate" | "worn" (default "candidate") and selects the
-- exact parseSide behaviour the comparator applies to that side — including the
-- worn side's additive enchant fold (t_ea70928d), so the numbers a caller prints
-- for the equipped item are the numbers the verdict was decided on.
--
-- Returns: stats — word -> number (KNOWN words only)
--          note  — the first unplaceable line / proc word, or nil. The
--                  comparator's suppression channel, returned so a caller can
--                  say WHY an item cannot be judged instead of guessing.
--          ignored — (card t_b7a9e7a5) an array of the cosmetic lines this
--                  parse SKIPPED: unplaceable, carrying no number. Optional
--                  third return, so every existing `local s, note = ...` call
--                  site is untouched. The comparator ignores them by design;
--                  a caller that wants to disclose a partial read renders
--                  Verdict.partialNote(ignored) — the verdict is unaffected
--                  either way, which is the whole point of the rule.
--          foreign — (card t_4ff4ebef) an array of the lines the reader composed
--                  but the item did not: another addon's annotation and the
--                  block it opens. Optional FOURTH return, kept out of
--                  `ignored` on purpose — a foreign line is not the item's
--                  cosmetic prose. Render Verdict.partialNote(ignored, foreign)
--                  to disclose both truthfully.
-- `lines` is never mutated; the input table is only read.
-- `apiWords` (card t_548f0341, OPTIONAL) is the client's own stat read for this
-- side, mapped by Verdict.apiStats at the impure edge. Since card t_795eee9e
-- the live edge ships the wrapper shape { words = ..., unmapped = ... }; the
-- resolution is apiSideResolve, the SAME function evaluate() uses, so the
-- numbers a caller prints are the numbers the verdict was decided on. It
-- resolves an unplaceable line exactly as the comparator's own parse does.
function Verdict.statTable(lines, side, apiWords, carveOut)
	-- Both sides keep their own half of this call (merge of origin/main into
	-- card t_795eee9e): the api read still crosses apiSideResolve — the live
	-- edge ships { words = ..., unmapped = ... }, so handing the wrapper to
	-- parseSide would feed it a table with no words — while main's foreign
	-- channel is handed straight back to the caller, which is what the
	-- disclosure reads as the FOURTH return.
	-- `carveOut` (OPTIONAL, inactive-set Phase 1 / Phase 2A): a side-tagged
	-- block descriptor from Verdict.setBlockPlan (or the candidate-side
	-- shim, Verdict.setBlockCarveOut), honoured only on the side it names
	-- — the same decision Verdict.evaluate makes, so the disclosure and
	-- the tooltip arithmetic read the block the verdict read.
	local words = apiSideResolve(apiWords)
	local stats, proc, unknown, ignored, foreign =
		parseSide(lines, side == "worn" and "worn" or "candidate", words, carveOut)
	return stats, (proc or unknown), ignored, foreign
end

-- Both sides' skipped lines as ONE list (card t_d8de0090). The disclosure has
-- to name the lines set aside on EITHER side — the EQUIPPED item's cosmetic
-- chrome is the other half of the comparison the verdict describes — and the
-- tooltip and the scan's raw record must agree about WHICH lines those are.
--
-- Before this card that combination lived in the UI file (partialReadSuffix in
-- ChestAdvisor.lua), which meant the player-facing surface and any raw record
-- would each have needed their own copy of it: exactly the second definition
-- two surfaces drift apart on. One function, called by both.
--
-- `apiBySide` is the SAME { candidate = ..., worn = ... } table Verdict.evaluate
-- took, so a line the client's own stat read EXPLAINS is not reported as
-- skipped (card t_548f0341's agreement rule). nil leaves both sides on the
-- unexplained path — the fail-closed answer.
--
-- Returns a new array (candidate lines first, then worn); inputs are never
-- mutated.
function Verdict.ignoredLines(candLines, wornLines, apiBySide)
	local api = type(apiBySide) == "table" and apiBySide or nil
	local out = {}
	local plan = Verdict.setBlockPlan(candLines, wornLines)
	local candCarve, wornCarve = nil, nil
	if plan ~= nil and plan.allowed then
		candCarve = sideDescriptor(plan.cand, "candidate", plan)
		wornCarve = sideDescriptor(plan.worn, "worn", plan)
	end
	local _, _, candIgnored =
		Verdict.statTable(candLines, "candidate", api and api.candidate or nil, candCarve)
	for _, line in ipairs(candIgnored or {}) do out[#out + 1] = line end
	if type(wornLines) == "table" then
		local _, _, wornIgnored =
			Verdict.statTable(wornLines, "worn", api and api.worn or nil, wornCarve)
		for _, line in ipairs(wornIgnored or {}) do out[#out + 1] = line end
	end
	return out
end

-- Both sides' FOREIGN lines as ONE list (card t_b8c890e6). The disclosure has
-- to count the lines set aside on EITHER side — the EQUIPPED item's addon
-- annotation is the other half of the comparison the verdict describes — and
-- the player-facing tooltip and /up diag's raw record must agree about WHICH
-- lines those are. This mirrors Verdict.ignoredLines for the foreign half:
-- ONE function the raw record calls, so the two surfaces name the same lines
-- (the tooltip's partialReadSuffix composes the same splitForeign over both
-- sides and is byte-identical to this on the same strings).
--
-- splitForeign reads no client state, so this takes no apiBySide — the
-- strings the caller passes ARE the read the verdict was decided on, and a
-- non-table side contributes nothing. Candidate first, then worn, the same
-- order ignoredLines uses. Returns a new array; inputs are never mutated.
function Verdict.foreignLines(candLines, wornLines)
	local out = {}
	local _, foreign = Verdict.splitForeign(candLines)
	for _, line in ipairs(foreign or {}) do out[#out + 1] = line end
	if type(wornLines) == "table" then
		local _, wornForeign = Verdict.splitForeign(wornLines)
		for _, line in ipairs(wornForeign or {}) do out[#out + 1] = line end
	end
	return out
end

-- Display labels for the stat words. A LABEL, not a weight: it only shortens a
-- word for a tooltip row ("+2 Str"). An unknown word falls through verbatim, so
-- a future stat is never mislabelled.
local STAT_LABEL = {
	Strength  = "Str",
	Agility   = "Agi",
	Stamina   = "Sta",
	Intellect = "Int",
	Spirit    = "Spi",
	Armor     = "Armor",
	Block     = "Block",
	SpellPower = "Spell Power",
	-- card t_3cdbb70a (DD-1): the feral word needs a player-facing label or a
	-- delta reads "FeralAttackPower" on screen. (Card t_9d3273cb retired the two
	-- spell labels with their two words; "Hit" and "Crit" already read as
	-- themselves.)
	FeralAttackPower = "Feral AP",
	-- card t_4e1e1b1d (DD-2): a delta reads "+22 Healing", "+20 Fire". The
	-- school labels drop the "Power" the token carries — a player says "Fire
	-- damage", never "FirePower" — and stay one word so a tooltip row keeps
	-- its width.
	Healing   = "Healing",
	HolyPower = "Holy",
	FirePower = "Fire",
	FrostPower = "Frost",
	ShadowPower = "Shadow",
	NaturePower = "Nature",
	ArcanePower = "Arcane",
	-- card t_8575389a: the damage half. Two words because "SpellDmg" is not a
	-- thing a player reads; the tooltip row stays inside its width ("+14 Spell
	-- Damage").
	SpellDamage = "Spell Damage",
}

function Verdict.statLabel(word)
	if type(word) ~= "string" then return tostring(word) end
	return STAT_LABEL[word] or word
end

-- The read delta between two stat tables along the caller's own stat order
-- (candidate - equipped; a word absent on a side is 0 there — the same
-- convention orderedCompare uses). Words the order does not name still appear,
-- after the ordered ones, in a stable word-sorted tail so a printed line is
-- repeatable. Only a NON-ZERO difference is reported: a list of zeroes is
-- noise, not information.
--
-- Returns an array of { word = <stat word>, delta = <candidate - equipped> }.
-- Neither input table is mutated.
--
-- THE NET LINE (Mightie, Dec 5, 2026). The optional fourth argument is
-- the row's resolved profile, and on a list that reads Spell Power as
-- Healing (Verdict.healingAbsorbsSpellPower) the line speaks the same
-- NET the verdict judged, in the engine's two spell conventions:
-- Spell Power folds into Healing (the sizedTerms seam — a +34 Healing
-- candidate against a worn +30 Spell Power is a +4 gain, never the
-- gross +34 beside a separate −30), and the damage family collapses
-- PER SIDE — (SpellDamage + SpellPower) summed on each side before
-- the difference, the gain fence's and the veto's own sum — so that
-- pair reads −19 Spell Damage, the number the client's own
-- "if you replace this item" box prints. The damage sum is taken on
-- the pair AS IT ARRIVED, before the fold moves Spell Power into
-- Healing, exactly as the fence takes it; Spell Power itself is
-- never printed on a folded line, because both conventions have
-- already spent it. No profile, or a list that ranks Spell Power
-- itself, and every byte is the line this function has always
-- printed: a list that ranks the word keeps it where the page put
-- it, here as there. Text only — nothing here feeds a verdict — and
-- the fold copies, so neither input table is mutated.
function Verdict.statDeltas(candStats, eqStats, order, profile)
	local out, seen = {}, {}
	local cand = (type(candStats) == "table") and candStats or nil
	local eq   = (type(eqStats)   == "table") and eqStats   or nil

	local folding = type(profile) == "table"
		and Verdict.healingAbsorbsSpellPower(profile)
	local damageDelta = nil
	if folding then
		damageDelta = ((tonumber(cand and cand.SpellDamage) or 0)
				+ (tonumber(cand and cand.SpellPower) or 0))
			- ((tonumber(eq and eq.SpellDamage) or 0)
				+ (tonumber(eq and eq.SpellPower) or 0))
		local foldedCand = Verdict.foldSpellPowerIntoHealing(cand)
		local foldedEq = Verdict.foldSpellPowerIntoHealing(eq)
		cand, eq = foldedCand, foldedEq
	end

	local function consider(word)
		if type(word) ~= "string" or seen[word] then return end
		seen[word] = true
		if folding and word == "SpellPower" then return end
		if folding and word == "SpellDamage" then
			if damageDelta ~= 0 then
				out[#out + 1] = { word = word, delta = damageDelta }
			end
			return
		end
		local c = (cand and cand[word]) or 0
		local e = (eq   and eq[word])   or 0
		if c ~= e then out[#out + 1] = { word = word, delta = c - e } end
	end

	if type(order) == "table" then
		for _, word in ipairs(order) do consider(word) end
	end
	-- Every other word either side carries (a secondary stat the role's order
	-- does not name). Collected first, then sorted, so the tail is stable.
	local rest = {}
	for word in pairs(cand or {}) do
		if not seen[word] then rest[#rest + 1] = word end
	end
	for word in pairs(eq or {}) do
		if not seen[word] then rest[#rest + 1] = word end
	end
	-- A folded pair can carry its whole damage movement in Spell Power
	-- alone, a word the fold removes from both tables: the collapsed
	-- Spell Damage term must still be offered to the tail.
	if folding and not seen["SpellDamage"] then
		rest[#rest + 1] = "SpellDamage"
	end
	table.sort(rest)
	for _, word in ipairs(rest) do consider(word) end

	return out
end

-- Render a statDeltas() list as the tooltip's arithmetic: "+2 Str, -1 Sta",
-- capped at `limit` entries (the tail is marked with an ellipsis, never silently
-- dropped). Returns "" for no deltas so a caller can skip the parenthesis.
function Verdict.deltaText(deltas, limit)
	if type(deltas) ~= "table" or #deltas == 0 then return "" end
	local cap = tonumber(limit) or 4
	local parts = {}
	for i = 1, math.min(#deltas, cap) do
		local d = deltas[i]
		parts[#parts + 1] = ((d.delta > 0) and "+" or "") .. tostring(d.delta)
			.. " " .. Verdict.statLabel(d.word)
	end
	local text = table.concat(parts, ", ")
	if #deltas > cap then text = text .. ", …" end
	return text
end

-- Make the module globally visible to any consumer in this file's scope.
-- In game, WoW addons share the global namespace, so this is the standard
-- pattern for addon-to-addon exposure. The test harness, which drives the
-- file with loadstring, gets the same visibility.
_G.Verdict = Verdict

return Verdict
