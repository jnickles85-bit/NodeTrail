-- Host opt-out: a host that vendors these files sets TouchstoneSkip = true before
-- loading them, and every shipped file returns at this line. Unset -- the normal
-- case -- nothing changes. See README.md, "Embedding Touchstone in a host addon".
if TouchstoneSkip then return end
-- ChestAdvisor.lua — t_3c1256ec: a per-slot upgrade advisor.
--
-- Scope today: the armour slots (head, shoulders, chest, back, wrists, hands,
-- waist, legs, feet), the stat-stick slots (neck, finger ×2, trinket ×2) and —
-- Tier B, t_73e20edb — the OFF-HAND slot (shield / off-hand weapon /
-- held-in-off-hand), which is judged under the spec-aware policy in
-- docs/whisperstone/shield-offhand-spec-policy.md. Weapons in general (the
-- two-hand / ranged family and the positionally undetermined INVTYPE_WEAPON)
-- are Tier C and still out of scope.
--
-- What ships:
--   * A "UPGRADE" marker on chest items, in any bag slot — the §5b arrow
--     (a texture on the marked bag button; the §5a orange bar is retired),
--     the PRIMARY player-visible outcome. A GameTooltip hover — an OnEnter
--     hook on the button — explains both the role it was decided for and
--     the reason.
--   * A tri-state comparator — UPGRADE / NOT_UPGRADE / UNKNOWN — carried
--     in Verdict.lua. The hard eligibility gate (C_PlayerInfo.CanUseItem)
--     precedes the empty-slot shortcut, an unknown word on either side is
--     UNKNOWN rather than a fabricated 0, and EQUAL is NOT an upgrade.
--   * A per-character focus-role picker (slash command) for hybrid classes,
--     persisted in SavedVariables. Pure classes have no picker — their
--     documented conservative order is the only order.
--   * A `upgrade diag` command that writes a SavedVariables + addon-global
--     record of the APIs the addon used and what they returned, so a
--     broken decision is diagnosable without /run (which is gated on this
--     client, see PROJECT-NOTES.md:678-681).
--
-- The scan runs on PLAYER_LOGIN, PLAYER_ENTERING_WORLD, BAG_UPDATE_DELAYED
-- and PLAYER_EQUIPMENT_CHANGED. Nothing is drawn until the first scan fires —
-- a character that has never logged in has no marker, not a stale one.
--
-- R8 (t_dcb796b0): this client's equip-change event is
-- PLAYER_EQUIPMENT_CHANGED. PLAYER_EQUIPMENT_UPDATE occurs zero times in
-- the pinned client (Gethe/wow-ui-source @forever, verified by full-tree
-- grep) and was rejected by the client's own log on 2026-09-29:
-- _classic_beta_/Logs/General.log:153
--   [E][Lua] ChestAdvisor_Frame:RegisterEvent():
--   ... Attempt to register unknown event "PLAYER_EQUIPMENT_UPDATE".
-- The name is confirmed by the client's own API docs —
-- Blizzard_APIDocumentationGenerated/PaperDollInfoDocumentation.lua:386
-- (Type="Event", SynchronousEvent=true, payload equipmentSlot/hasCurrent).
-- Do not rename back without re-checking the client source.
--
-- No runtime dependency on WoWAI, StatForge, Node, the bridge, or Hermes.
-- Verdict.lua is pure data + comparator; this file is the UI + scan glue.

ChestAdvisor = {
	roleFor = function() return nil end,
	getVerdicts = function() return {} end,
	scan = function() end,
}

-- ONE LEDGER (audit C2): the verdict colours come from the host palette
-- (StatForge.VerdictColour, Constants.lua), which loads before this file in game.
-- The fallback below is only for a harness that loads the advisor without the host
-- core; it must equal Constants.lua's success / warning, and the PR 3 test leg
-- fails if it drifts. Fields on the module table, not new top-level locals: this
-- chunk sits near Lua 5.1's 200-local cap.
ChestAdvisor._VERDICT_FALLBACK = {
	upgrade  = { 0.133, 0.773, 0.369 }, -- #22C55E
	tradeoff = { 0.961, 0.620, 0.043 }, -- #F59E0B
}

function ChestAdvisor._verdictColour(kind)
	local sf = rawget(_G, "StatForge")
	if type(sf) == "table" and type(sf.VerdictColour) == "function" then
		local ok, c = pcall(sf.VerdictColour, kind)
		if ok and type(c) == "table" and type(c[1]) == "number"
			and type(c[2]) == "number" and type(c[3]) == "number" then
			return { c[1], c[2], c[3] }
		end
	end
	local f = ChestAdvisor._VERDICT_FALLBACK[kind]
	if type(f) ~= "table" then return nil end
	return { f[1], f[2], f[3] }
end

function ChestAdvisor._verdictCode(kind)
	local c = ChestAdvisor._verdictColour(kind)
	if type(c) ~= "table" then return nil end
	return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5),
		math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end
-- One version string. Constants.lua (loaded first by Touchstone.toc) owns
-- SF.VERSION; this field reads it. A literal here drifted to "0.1.0" while
-- the TOC and the host said 0.8.x. Isolated loads with no host report nil
-- rather than a second hardcoded copy.
setmetatable(ChestAdvisor, {
	__index = function(_, key)
		if key ~= "version" then return nil end
		local host = rawget(_G, "StatForge")
		if type(host) == "table" and type(host.VERSION) == "string" and host.VERSION ~= "" then
			return host.VERSION
		end
		return nil
	end,
})

-- The comparator module. In-game it is loaded from this addon's own folder
-- via a package loader installed earlier on the path; in the test VMs the
-- harness loads Verdict.lua directly and registers it on _G before running
-- this file, and the stub does the same.
local function locateVerdict()
	if _G.Verdict and type(_G.Verdict) == "table" then return _G.Verdict end
	if package and type(package) == "table" then
		local ok, mod = pcall(function() return require("Verdict") end)
		if ok and type(mod) == "table" then return mod end
	end
	return nil
end
local Verdict = locateVerdict()

-- Card t_89440dfa: the third verdict's literal, read from the comparator so the
-- two files can never drift on the word. Falls back to the bare string if the
-- comparator did not resolve at load (the same posture the rest of this file
-- takes toward `Verdict`).
local TRADE_OFF_VERDICT = (Verdict and Verdict.TRADE_OFF) or "TRADE_OFF"

-- The per-character focus role for hybrid classes. Per-class by design:
-- a Warrior's choice is a Warrior's choice, not a Hunter's choice.
--
-- This assignment runs while the file loads, and which client order it
-- meets depends on the client. On the author's client the
-- SavedVariablesPerCharacter restore lands on this global AFTER the addon's
-- files finish and before ADDON_LOADED, so the saved table replaces the
-- table below wholesale. On a standard-order client the restore lands
-- BEFORE this file loads, and a bare assignment here would wipe the saved
-- table — every setting the player has, gone on load. The `or` guard makes
-- the line safe under both orders: a table the client already restored
-- survives untouched, and the table below is installed only when no saved
-- table exists. It is only the first-run default, so it must not be
-- captured in an upvalue, and every key added after a player's first save
-- (tooltip, toast, markers, log) has to default at the read site. A
-- missing key is not "the default table was wiped".
ChestAdvisorDB = ChestAdvisorDB or {
	role = {},
}

-- The current scan's verdicts, keyed by the item's hyperlink. The marker
-- frames read from this; the slash `diag` snapshot reads from here too.
ChestAdvisor.diag = nil

-- ---- Slice 1 (card t_ee6dec52): ONE decision, ONE store, ONE clock ----------
--
-- THE RULE. Every surface in this slice — the bag arrows, the quest-reward
-- marks and the public GearAPI — reads the verdict that already exists. There
-- is no second scorer here and no weighted sum beside Verdict.evaluate. What
-- this block adds is a STORE of the engine's answers, two predicates over that
-- store, and the invalidation that decides when an answer may be reused.
--
-- `_judgements` is keyed by item link and holds the SAME row table the scan
-- already publishes in `__verdicts` (one table, two readers — not a copy, so
-- the arrow, /up diag and GearAPI cannot drift). `__epoch` on the row is the
-- judgement epoch it was decided in; `_invalidateJudgements` bumps the epoch,
-- and `_judgement` refuses a row from an older epoch. That refusal is what
-- makes "cache until the engine's own invalidation fires" safe: a stale row is
-- retained (the disagreement log and /up diag still read it) but is never
-- served as a current answer.
--
-- WHAT INVALIDATES (the card's list, and nothing else): equipment change,
-- level change, weapon-skill change, and a settings change. A bag refresh, a
-- bag open/close, a vendor opening or the quest frame re-rendering does NOT
-- invalidate — those are presentation and are served from the store.
ChestAdvisor._judgements = {}
ChestAdvisor._judgeEpoch = 0
ChestAdvisor._judged = false        -- has a scan judged anything yet (GearAPI's gate)
ChestAdvisor._verdictMemo = {}      -- engine answers, keyed by pair + context
ChestAdvisor._evidenceMemo = {}     -- hover-lazy VE.Evaluate results, keyed by _judgeKey
ChestAdvisor._rowJudgeKey = setmetatable({}, { __mode = "k" }) -- row -> winning _judgeKey (in-memory only)
ChestAdvisor._engineCalls = 0       -- Verdict.evaluate / compareWeapon calls, lifetime
ChestAdvisor._engineCallsThisScan = 0
ChestAdvisor._changeListeners = {}  -- GearAPI.OnChanged registrations
ChestAdvisor._bankOpen = false      -- BANKFRAME_OPENED / _CLOSED, and the frame read

--- The engine's own answer for a pair, computed at most once per epoch.
--- The memo is the card's per-item cache at its narrowest and most honest
--- point: the comparator call itself. Everything a row needs that is NOT the
--- engine's answer (the row's slot, its raw lines, its anchor diagnostic) is
--- still rebuilt per scan, so the diag record keeps describing this scan.
--- `fn` must be a closure returning the comparator's own return values.
---
--- THREE VALUES (card t_8e171c28). The comparator's third return is the
--- arbitration's detail table, present only when the model answered a
--- trade-off. It is cached beside the verdict and the reason so a memo hit and
--- a fresh call cannot disagree about WHAT was decided — the surface reads the
--- detail off the row, and a hit that dropped it would render a Sidegrade as a
--- plain trade-off one scan in three.
ChestAdvisor._memoVerdict = function(key, fn)
	local hit = ChestAdvisor._verdictMemo[key]
	if hit ~= nil then return hit[1], hit[2], hit[3] end
	ChestAdvisor._engineCalls = ChestAdvisor._engineCalls + 1
	ChestAdvisor._engineCallsThisScan = ChestAdvisor._engineCallsThisScan + 1
	local a, b, c = fn()
	ChestAdvisor._verdictMemo[key] = { a, b, c }
	return a, b, c
end

--- The cache key for one engine answer: the pair, the slot and the spec
--- identity. Built in ONE place so every call site spells it the same way — a
--- key that omitted the spec would survive a role or weapon-skill change that
--- did not bump the epoch, which is the one bug a cache like this invites.
ChestAdvisor._judgeKey = function(kind, a, b, slot, spec, candLines, wornLines, elig, ctx)
	local order = type(spec) == "table" and spec.order or nil
	-- The comparator's inputs are the two READINGS and the ELIGIBILITY answer,
	-- not just the two links: an item's lines can change under a stable link (a
	-- fixture swap, a client re-read after a hotfix) and the client's class
	-- check can change under a stable item (a class read that arrives later),
	-- and a key naming only the link would serve the previous answer.
	local function sig(lines)
		if type(lines) ~= "table" then return "-" end
		local n = #lines
		if n > 40 then n = 40 end
		local parts = {}
		for i = 1, n do parts[i] = tostring(lines[i]) end
		return table.concat(parts, "\2")
	end
	local key = table.concat({
		tostring(kind), tostring(a), tostring(b), tostring(slot),
		tostring(type(spec) == "table" and spec.class or nil),
		tostring(type(spec) == "table" and spec.role or nil),
		tostring(type(spec) == "table" and spec.level or nil),
		tostring(type(spec) == "table" and spec.clientRole or nil),
		-- Card t_12d78c44 (audit K3): the spec's WEIGHTS identity. `order`
		-- above is the CLASS+ROLE order, which two same-role specs share (Arms
		-- and Fury are both WARRIOR / melee / DAMAGER, and their orders are the
		-- same table), so without this line those two specs produced identical
		-- keys and a memo hit served the Arms answer to a Fury character.
		-- weightsKey is the profile identity the weights layer itself keys on
		-- (Verdict.WEIGHTS[class][weightsKey]), so the memo can never answer
		-- for a different profile than the one it was asked about.
		tostring(type(spec) == "table" and spec.weightsKey or nil),
		tostring(type(order) == "table" and #order or nil),
		-- Card t_8e171c28: the healing context is an INPUT to an arbitrated
		-- trade-off (the model prices three of them), so it belongs in the key
		-- by this function's own rule. A context change also bumps the epoch,
		-- which drops the whole memo; this line is the second lock, and it is
		-- free. A nil context appends nothing, so pre-card keys are unchanged.
		tostring(type(spec) == "table" and spec.context or nil),
		-- Card t_794d4051 (S2): the tank posture is an INPUT to the Tank
		-- authority's answer (the posture gate reads it), so it belongs in
		-- the key by this function's own rule. A posture change also bumps
		-- the epoch, which drops the whole memo; this line is the second
		-- lock, and it costs nothing.
		tostring(type(spec) == "table" and spec.tankPosture or nil),
	}, "\1") .. "\3" .. sig(candLines) .. "\3" .. sig(wornLines)
		.. "\4" .. tostring(elig)
	-- Card t_1677cd39 (through the t_2b9c5ad7 rebase): the weapon comparator
	-- now also takes the OFF-HAND CONTEXT — which slot the candidate is, and
	-- what the worn off hand holds — so the context is an INPUT to the answer
	-- and belongs in the key by this function's own rule above. A nil ctx (every
	-- caller that is not a weapon row) appends nothing, so those keys are
	-- byte-identical to the pre-card key.
	if type(ctx) == "table" then
		key = key .. "\5" .. tostring(ctx.offHand == true)
			.. "\6" .. tostring(ctx.offFilled) .. "\3" .. sig(ctx.offLines)
		if ctx.candLoc ~= nil or ctx.shieldSetAside ~= nil then
			key = key .. "\7" .. tostring(ctx.candLoc)
				.. "\8" .. tostring(ctx.shieldSetAside == true)
				.. "\3" .. sig(ctx.setAsideLines)
		end
	end
	return key
end

--- Invalidate every cached judgement. Called by the four triggers the card
--- names; the event handlers that call it also run a scan, so the store is
--- repopulated in the same beat. Returns the new epoch (the diag and the tests
--- read it).
ChestAdvisor._invalidateJudgements = function(why)
	ChestAdvisor._judgeEpoch = ChestAdvisor._judgeEpoch + 1
	ChestAdvisor._verdictMemo = {}
	ChestAdvisor._evidenceMemo = {}
	ChestAdvisor._rowJudgeKey = setmetatable({}, { __mode = "k" })
	ChestAdvisor._lastInvalidation = why
	return ChestAdvisor._judgeEpoch
end

-- ---- The totals triggers (card t_8e171c28) ----------------------------------
--
-- THE SAME RULE, A DIFFERENT BURST SHAPE. The seven events that move the
-- character's own numbers (doc §3) are as loud as the item-data pair: a raid
-- buff, a stance flip or a talent change fires UNIT_AURA / UNIT_STATS in bursts
-- of dozens, and a scan per event would walk every bag dozens of times. So the
-- epoch bump and the rescan are DEBOUNCED exactly as rescanForItemData is —
-- one `C_Timer.After` pass per burst (0.10 s), re-armed rather than stacked, and
-- a superseded pass bails out on its generation number.
--
-- WHAT IS *NOT* DEBOUNCED is the rule itself: the epoch really does move, so
-- every row judged against the old totals reads nil to every reader (arrow,
-- chip, GearAPI, tooltip) until the scan repopulates the store. A row that
-- cannot be proved about this character is not served — the same invariant
-- _invalidateJudgements has always had, and this card does not move it.
--
-- The totals cache is keyed on that same epoch (ChestAdvisor._totals), so a
-- bump drops the cached totals too: the next judgement re-reads them.
--
-- THE COMPARE (perf audit R1). The debounce merges a burst, but it cannot
-- tell a burst that MOVED a number from one that did not: mounting, eating
-- or a proc refresh fires UNIT_AURA for the player with every total the
-- model reads exactly as it was, and the old pass still dropped the whole
-- memo and re-judged every bag item. So the pass now PROVES the move first:
-- it re-reads the totals fresh and compares them, field by field, against
-- the totals the live memo was judged against. Equal — nothing is
-- invalidated and nothing is rescanned. Different, unreadable or secret —
-- the pass invalidates exactly as it always has. The invariant above is
-- untouched: a row is served only while it is PROVED about this character;
-- the compare is what does the proving for the no-change case.
--
-- The baseline is the epoch cache itself when it belongs to this epoch
-- (that IS the reading the live rows were judged against). When this epoch
-- never needed a totals read, no live row can depend on totals at all, and
-- the fallback is the last fingerprint this section proved. When this
-- epoch's rows were judged against a REFUSAL (the cache holds nil or the
-- secret sentinel), a fresh reading can never be "the same" as that — the
-- pass fails closed and invalidates.
--
-- The two TALENT events are never proven by this compare: the model's
-- talent inputs (coefficients, the mana break) are not totals, so a talent
-- change with identical totals would be a real change this fingerprint
-- cannot see. PLAYER_TALENT_UPDATE and ACTIVE_TALENT_GROUP_CHANGED
-- invalidate unconditionally, as before.
--
-- `totalsFreshRead` is the Step 3 C7 reader (readTotals, far below),
-- reached through this forward declaration: the W1 upvalue trap means a
-- direct reference from here would bind a global. It is bound immediately
-- after readTotals is defined; until then (and if it ever goes missing)
-- the compare reads nothing and fails closed.
local totalsFreshRead = nil

-- The comparable shape of one totals reading: every scalar the model can
-- be handed, copied out of the read table. A successful read has already
-- screened every value through its secret filter, so a non-number where a
-- number belongs means the shape is not one this compare understands —
-- nil, and the caller fails closed. The mitigation closure is not copied:
-- it is derived from the level (compared) and the client's own function,
-- so equal levels make it the same judge input.
local function safeIsSecret(v)
	if type(issecretvalue) ~= "function" then return false end
	local ok, r = pcall(issecretvalue, v)
	return ok and r == true
end

local TOTALS_SCALARS = { "pool", "regenCasting", "spiritSlopeCasting", "crit", "meleeCrit", "rangedCrit",
	"bonusHealing", "bonusDamage", "haste", "level", "hpPerStamina" }
local function totalsFingerprint(t)
	if type(t) ~= "table" or type(t.stats) ~= "table" then return nil end
	local fp = { stats = {} }
	for k, v in pairs(t.stats) do
		if safeIsSecret(v) or type(v) ~= "number" then return nil end
		fp.stats[k] = v
	end
	for _, k in ipairs(TOTALS_SCALARS) do
		local v = t[k]
		if v ~= nil and (safeIsSecret(v) or type(v) ~= "number") then return nil end
		fp[k] = v
	end
	fp.buffed = t.buffed and true or false
	fp.regenMeasured = t.regenMeasured and true or false
	if t.gearComplete ~= nil and (safeIsSecret(t.gearComplete) or type(t.gearComplete) ~= "boolean") then return nil end
	fp.gearComplete = t.gearComplete
	if t.auras ~= nil then
		if type(t.auras) ~= "table" then return nil end
		local set = {}
		for k, v in pairs(t.auras) do
			if type(k) ~= "number" or type(v) ~= "string" or safeIsSecret(v) then
				return nil
			end
			set[v] = true
		end
		fp.auras = set
	end
	if t.spell ~= nil then
		if type(t.spell) ~= "table" then return nil end
		for _, k in ipairs({ "id", "cost", "castTimeMs" }) do
			local v = t.spell[k]
			if v ~= nil and (safeIsSecret(v) or type(v) ~= "number") then return nil end
			fp["spell_" .. k] = v
		end
	end
	return fp
end

local function totalsFingerprintsEqual(a, b)
	for k, v in pairs(a.stats) do if b.stats[k] ~= v then return false end end
	for k, v in pairs(b.stats) do if a.stats[k] ~= v then return false end end
	for _, k in ipairs(TOTALS_SCALARS) do
		if a[k] ~= b[k] then return false end
	end
	if a.buffed ~= b.buffed or a.regenMeasured ~= b.regenMeasured then
		return false
	end
	if a.gearComplete ~= b.gearComplete then
		return false
	end
	if (a.auras == nil) ~= (b.auras == nil) then
		return false
	end
	if a.auras ~= nil then
		for k in pairs(a.auras) do if not b.auras[k] then return false end end
		for k in pairs(b.auras) do if not a.auras[k] then return false end end
	end
	for _, k in ipairs({ "spell_id", "spell_cost", "spell_castTimeMs" }) do
		if a[k] ~= b[k] then return false end
	end
	return true
end

-- The fingerprint of the totals the live memo was judged against, the last
-- time this section could prove what they were. nil = unproven.
local totalsProof = nil

-- True only when the pass can PROVE the totals did not move. Every doubt —
-- an unreadable or secret reading, a shape the fingerprint cannot take, an
-- epoch judged against a refusal — answers false, and the caller then
-- invalidates exactly as it did before this compare existed.
local function totalsProvablyUnchanged(why)
	if why == "PLAYER_TALENT_UPDATE" or why == "ACTIVE_TALENT_GROUP_CHANGED" then
		return false
	end
	if type(totalsFreshRead) ~= "function" then return false end
	local ok, t = pcall(totalsFreshRead)
	if not ok or safeIsSecret(t) or type(t) ~= "table" or t.secret then
		totalsProof = nil
		return false
	end
	if type(ChestAdvisor._freshTotalsDecorators) == "table" then
		for _, fn in ipairs(ChestAdvisor._freshTotalsDecorators) do
			if type(fn) == "function" then
				if not pcall(fn, t) then
					totalsProof = nil
					return false
				end
			end
		end
	end
	local fresh = totalsFingerprint(t)
	if fresh == nil then
		totalsProof = nil
		return false
	end
	local base = nil
	local c = ChestAdvisor._totalsCache
	if type(c) == "table" and c.epoch == ChestAdvisor._judgeEpoch then
		if type(c.value) == "table" and not c.value.secret then
			base = totalsFingerprint(c.value)
			if base == nil then
				totalsProof = nil
				return false
			end
		else
			-- Judged against a refusal: nothing fresh can equal that.
			totalsProof = nil
			return false
		end
	else
		base = totalsProof
	end
	if base ~= nil and totalsFingerprintsEqual(base, fresh) then
		totalsProof = fresh
		return true
	end
	totalsProof = fresh
	return false
end

-- Bruce-P2 (audit, Dec 11): the fail-closed combat read, duplicated at
-- this layer on purpose. The debounced totals pass below re-checks
-- combat itself before invalidating and scanning, instead of resting
-- entirely on scan()'s own deferral — a read that throws is combat,
-- exactly as scan() rules it.
local function totalsCombatNow()
	if type(InCombatLockdown) == "function" then
		local ok, v = pcall(InCombatLockdown)
		if not ok or v then return true end
	end
	if type(UnitAffectingCombat) == "function" then
		local ok, v = pcall(UnitAffectingCombat, "player")
		if not ok or v then return true end
	end
	return false
end

local totalsGen = 0
ChestAdvisor._invalidateTotals = function(why)
	totalsGen = totalsGen + 1
	local myGen = totalsGen
	local function pass()
		if myGen ~= totalsGen then return end
		-- Bruce-P2 (audit, Dec 11; shape corrected on Hark's review):
		-- combat re-check at THIS layer — but only the SCAN defers.
		-- The judgement invalidation runs on time, in combat too: the
		-- epoch invariant (the _invalidateJudgements header) is that a
		-- row judged against old totals is never SERVED, and deferring
		-- the invalidation would leave stale verdicts on the tooltip,
		-- the chips and GearAPI for the whole fight. The scan defers
		-- through scan()'s own _scanDeferred path, exactly as a direct
		-- call does — markers cleared, regen arm runs it — and the
		-- totals compare is skipped because readTotals refuses in
		-- combat, so it could only answer false anyway.
		if totalsCombatNow() then
			ChestAdvisor._invalidateJudgements(why)
			if type(ChestAdvisor.scan) == "function" then
				ChestAdvisor.scan()
			end
			return
		end
		if totalsProvablyUnchanged(why) then return end
		ChestAdvisor._invalidateJudgements(why)
		if type(ChestAdvisor.scan) == "function" then
			ChestAdvisor.scan()
		end
	end
	if C_Timer and type(C_Timer.After) == "function" then
		C_Timer.After(0.10, pass)
	else
		pass()
	end
end

--- The stored row for a link, or nil. A row judged in an older epoch is not
--- an answer about this character any more.
ChestAdvisor._judgement = function(link)
	if type(link) ~= "string" then return nil end
	local row = ChestAdvisor._judgements[link]
	if type(row) ~= "table" then return nil end
	if row.__epoch ~= ChestAdvisor._judgeEpoch then return nil end
	return row
end

--- May a surface serve this stored row as a current answer? The serving
--- readers (the item tooltip, the Ledger/window feed) hold rows from the
--- scan's published table, not from `_judgements`, so they make the epoch
--- check themselves — Wonder audit A-3: without it they kept printing a
--- superseded verdict while `_judgement` (and so GearAPI) already answered
--- nil for the same item, and the surfaces contradicted each other for the
--- whole invalidation window. A row carrying an epoch stamp from an older
--- epoch is refused. A row with NO stamp is not this gate's business:
--- quest-reward rows are built fresh per refresh and carry none, and their
--- freshness is the quest refresh's own contract.
local function servedRow(row)
	if type(row) ~= "table" then return nil end
	if type(row.__epoch) == "number" and row.__epoch ~= ChestAdvisor._judgeEpoch then
		return nil
	end
	return row
end

--- THE decision — TRI-STATE, never a binary with a lie in it.
---   true  — judged better
---   false — judged, and NOT better (an equal item, a downgrade). This is a
---           POSITIVE claim: the engine looked and answered.
---   nil   — no answer: never judged, judged in a superseded epoch, or judged
---           UNKNOWN. UNKNOWN is "we looked and could not tell"; `false` would
---           tell a caller "no" when the truth is "no opinion", and another
---           addon drawing its own arrow would suppress an item over our
---           refusal. So a can't-judge refuses here too — see GearAPI.GetGain,
---           which answers nil for the very same row (gate brief item 3, card
---           t_11035b9f: one row, one answer).
--- The bag arrow, the quest mark and GearAPI.IsUpgrade all ask THIS function;
--- none of them re-derives it.
ChestAdvisor._isUpgrade = function(link)
	local row = ChestAdvisor._judgement(link)
	if row == nil then return nil end
	if row.verdict == "UNKNOWN" then return nil end
	return row.verdict == "UPGRADE"
end

--- Which mark a cell carries this scan: "arrow" (UPGRADE), "chip"
--- (TRADE_OFF), or nil (nothing). One call site for the bag and the quest
--- surfaces, so the two can never disagree about what a row is.
ChestAdvisor._markKind = function(link)
	local row = ChestAdvisor._judgement(link)
	if row == nil then return nil end
	if row.verdict == "UPGRADE" then return "arrow" end
	return nil
end

--- Fire every GearAPI.OnChanged listener. The advisor owns the event (it is
--- the one that re-judges); GearAPI owns registration. One broken consumer
--- must not stop the scan or the other consumers, so each call is pcall'd.
ChestAdvisor._fireChanged = function()
	local list = ChestAdvisor._changeListeners
	if type(list) ~= "table" then return 0 end
	local fired = 0
	for i = 1, #list do
		local ok = pcall(list[i])
		if ok then fired = fired + 1 end
	end
	return fired
end

--- The bagMark toggle (card section A). Default ON: only an explicit `false`
--- turns the green arrows off, so a saved table written before this key
--- existed still shows them. Trade-off chips, hovers and tooltips are NOT
--- gated here — the toggle removes arrows and nothing else (AC7).
ChestAdvisor._bagMarkOn = function()
	local db = rawget(_G, "ChestAdvisorDB")
	if type(db) ~= "table" then return true end
	return db.bagMark ~= false
end

--- The mark module, resolved at CALL time. In game it is loaded from this
--- addon's own folder (Touchstone.toc); a harness that loads this file alone
--- gets nil, and the arrow is simply not drawn — there is no second renderer
--- behind this door.
local function marksModule()
	local m = rawget(_G, "TouchstoneMarks")
	if type(m) == "table" and type(m.Attach) == "function" then return m end
	return nil
end


local MARKER_MAX = 64        -- cap on concurrent markers

-- ---- The trade-off chip (card t_89440dfa) ------------------------------------
--
-- The third outcome needs its OWN mark: not the green arrow (a confident yes),
-- not nothing (a confident no). It is drawn with NO new art — the card forbids a
-- toc/`## Assets:` change and `marker.tga` is the arrow — so it is a small solid
-- colour chip via SetColorTexture.
--
-- ⚠ DELIBERATELY DIFFERENT IN SHAPE, COLOUR AND CORNER from the arrow, so it can
-- never be mistaken for an upgrade at a glance:
--   * the arrow  — marker.tga, 18x18, TOPRIGHT (+1,+1), green
--   * this chip  — a plain amber square, 12x12, BOTTOMRIGHT (-1,+1)
-- and it is QUIETER than the arrow (smaller, no icon). A later reader must NOT
-- "unify" the two: same silhouette means "upgrade" to the eye.
-- The chip's colour is the One Ledger trade-off colour (audit C2); its alpha is
-- the chip's own.

-- ---- E3 (t_1f22bc67): the scan is slot-driven across the nine armour slots --
--
-- Provenance (the card's "do not copy these") — the values below are the
-- pinned client's own constants (Blizzard_FrameXMLBase/Constants.lua:
-- 135-156, branch @forever), cross-checked against two repo sources that
-- already agree (WoWAI.lua:1082-1087 EQUIP_SLOT; StatForge's SLOT_NAMES).
--
-- INVTYPE_* (the *item*'s equip location — what C_Item.GetItemInfoInstant
-- returns as the 4th positional value) maps one-to-one onto INVSLOT_*
-- (the *worn-slot* index passed to GetInventoryItemLink("player", N)).
--
-- Chest is the one asymmetry: both INVTYPE_CHEST and INVTYPE_ROBE are worn
-- in slot 5 (INVSLOT_CHEST). There is no INVSLOT_ROBE — the token exists
-- only on the *item* side. (WoWAI.lua:1035 already maps INVTYPE_ROBE →
-- "Chest"; a genuinely better robe unmarked is the exact false negative
-- this card removes. AC-E2.)
--
-- The *worn* side is keyed INVSLOT_*, the *candidate* side INVTYPE_*.
-- A candidate is in scope iff its equipLocation() is in the union of these
-- keys; its worn slot is the mapped value.
--
-- OUT OF SCOPE (explicit): every weapon token that is NOT an off-hand one,
-- shirt, tabard, and every INVTYPE_NON_EQUIP_* token. Tier A (t_1c8e911b)
-- pulled the five stat-stick slots IN: neck, finger (×2), trinket (×2).
-- Tier B (t_73e20edb) pulls the OFF-HAND slot IN: shield, off-hand weapon and
-- held-in-off-hand (review §2's OFF_HAND class).
--
-- Tier C (t_b058b5df) pulls the WEAPON family IN, judged on tooltip-read DPS
-- (Verdict.weaponNumbers / compareDPS): the main-hand one-handers (INVTYPE_WEAPON,
-- INVTYPE_WEAPONMAINHAND), the two-handers (INVTYPE_2HWEAPON) and the ranged
-- family (INVTYPE_RANGED / RANGEDRIGHT / THROWN). The off-hand weapon token
-- (INVTYPE_WEAPONOFFHAND) stays on Tier B's OFF_HAND path (slot 17) — Tier B
-- already owns that slot and its like-for-like guarantee. The two families
-- share ONE worn-slot table because they share one client numbering: 16 main
-- hand, 17 off hand, 18 ranged (Blizzard_FrameXMLBase/Constants.lua:151-153).
--
-- The off-hand token maps to worn slot 17 (INVSLOT_OFFHAND, the client's own
-- constant — Blizzard_FrameXMLBase/Constants.lua:152). Slot 16
-- (INVSLOT_MAINHAND) is not judged as an ARMOUR row; it is read to detect a
-- two-hand commitment (G0, Tier B §5) that structurally closes slot 17, and —
-- Tier C — to compare a candidate weapon against the worn MAIN HAND.
local EQUIP_SLOTS = {
	["INVTYPE_HEAD"]     = 1,
	["INVTYPE_NECK"]     = 2,
	["INVTYPE_SHOULDER"] = 3,
	["INVTYPE_CHEST"]    = 5,
	["INVTYPE_ROBE"]     = 5,   -- robe → chest slot (AC-E2)
	["INVTYPE_WAIST"]    = 6,
	["INVTYPE_LEGS"]     = 7,
	["INVTYPE_FEET"]     = 8,
	["INVTYPE_WRIST"]    = 9,
	["INVTYPE_HAND"]     = 10,
	["INVTYPE_FINGER"]   = 11,  -- pair slots — PAIR_SLOTS below
	["INVTYPE_TRINKET"]  = 13,  -- pair slots — PAIR_SLOTS below
	["INVTYPE_CLOAK"]    = 15,
	["INVTYPE_SHIELD"]       = 17,  -- Tier B: the OFF_HAND class (review §2)
	["INVTYPE_WEAPONOFFHAND"] = 17,
	["INVTYPE_HOLDABLE"]      = 17,
	-- Tier C: the WEAPON family (main hand 16, ranged 18). Routed to the DPS
	-- comparator by the `isWeaponRow` test in the walk below, NOT to the armour
	-- comparator. INVTYPE_WEAPON is positional (review §2): the client resolves it
	-- to the slot it is WORN in, so as a candidate it is a main-hand weapon.
	["INVTYPE_WEAPON"]         = 16,
	["INVTYPE_2HWEAPON"]       = 16,
	["INVTYPE_WEAPONMAINHAND"] = 16,
	["INVTYPE_RANGED"]         = 18,
	["INVTYPE_RANGEDRIGHT"]    = 18,
	["INVTYPE_THROWN"]         = 18,
	["INVTYPE_RELIC"]          = 18,
}

-- Tier A (t_1c8e911b): the paired slot groups. Two rings and two trinkets
-- each occupy a PAIR of worn slots. The reference addon resolves them by
-- comparing the candidate against the WEAKEST pair member
-- (ForeverGear Score.lua `weakestOfSlots(slots, profileName, true)` — a
-- read-only local source; no weight numbers are imported — the practice the
-- stat-weights design doc recommends; the owner has not ruled on it).
--
-- Comparing against the single weakest pair member (or the EMPTY member)
-- satisfies the card's AC-B three cases exactly:
--   * a candidate beating only the weaker partner → UPGRADE
--     (the stronger member is untouched and cannot drag the row to
--     NOT_UPGRADE)
--   * a candidate beating neither partner         → NOT_UPGRADE
--     (the weaker is by definition <= the stronger, so it cannot beat
--     the row's opponent)
--   * a candidate beating both partners           → UPGRADE
-- An EMPTY member is a legitimate free upgrade (card AC-C), matching the
-- reference's `allowEmpty` (a nil-link entry returns immediately).
local PAIR_SLOTS = {
	["INVTYPE_FINGER"]  = { 11, 12 },
	["INVTYPE_TRINKET"] = { 13, 14 },
}

-- The slot word for each in-scope slot — used to generalise the
-- empty-slot reason (AC-E4) and to name the row's own slot in the diag
-- ledger. Keyed by the INVSLOT index (the shared worn side), so robe and
-- chest map to one word. The words are the player's verbatim list from the
-- card ("head, shoulders, chest, back, wrists, hands, waist, legs, feet"),
-- not invented phrasing.
local SLOT_WORD = {
	[1]  = "head",
	[2]  = "neck",
	[3]  = "shoulders",
	[5]  = "chest",
	[15] = "back",
	[9]  = "wrists",
	[10] = "hands",
	[6]  = "waist",
	[7]  = "legs",
	[8]  = "feet",
	[11] = "finger",
	[12] = "finger",    -- pair slots share one word (Tier A)
	[13] = "trinket",
	[14] = "trinket",   -- pair slots share one word (Tier A)
	[16] = "main hand", -- Tier C: the main-hand weapon slot
	[17] = "off hand",  -- Tier B (review §1: the sister project's own word for INVSLOT_OFFHAND)
	[18] = "ranged",    -- Tier C: the ranged weapon slot (INVSLOT_RANGED)
}

-- In scope? A candidate's equipLocation() is in scope iff it is a key of
-- the table. Returns the worn-slot index (INVSLOT_*) or nil.
local function wornSlotFor(loc)
	return EQUIP_SLOTS[loc]
end

-- The slot word for a worn-slot index (falling back to "slot").
local function slotWord(invSlot, loc)
	if loc == "INVTYPE_RELIC" then return "relic" end
	return SLOT_WORD[invSlot] or "slot"
end
-- The slot a verdict was JUDGED against (MightiePack card t_d580ef0c): the
-- worn slot holding the opponent the verdict named; when the opponent is
-- EMPTY (wornLink nil — the empty member of a finger/trinket pair, or a bare
-- empty slot) the first EMPTY candidate. An occupied slot 11 plus an empty
-- 12 therefore equips into 12 and never swaps the worn ring out, which is
-- the empty-pair trap. Candidates are the row's own invSlot first, then the
-- other member of a two-slot location: the second finger / trinket (11 to 12,
-- 13 to 14) and the off hand for a one-hander whose loc is the generic
-- INVTYPE_WEAPON (16 to 17). Read from the SAME worn snapshot the verdict was
-- decided on (wornLinks, wornLink), so the answer is the slot the judgement
-- was made against and never a fresh guess.
-- A field on the module rather than a local: this chunk has no local budget
-- left (Lua 5.1 caps a chunk at 200 locals).
ChestAdvisor._judgedEquipSlot = function(invSlot, wornLink, wornLinks)
	if type(invSlot) ~= "number" then return invSlot end
	if type(wornLinks) ~= "table" then return invSlot end
	local cand = { invSlot }
	local alt = nil
	if invSlot == 11 then alt = 12
	elseif invSlot == 13 then alt = 14
	elseif invSlot == 16 then alt = 17 end
	if alt then cand[2] = alt end
	local named = type(wornLink) == "string"
	for i = 1, #cand do
		local s = cand[i]
		if named then
			if wornLinks[s] == wornLink then return s end
		elseif wornLinks[s] == nil then
			return s
		end
	end
	return invSlot
end
local SCAN_TIP_MAX = 30      -- tooltip lines we read per item

local frame = nil            -- the event frame (also hosts the slash/diag)
local markerPool = {}        -- array of markers, index 1..n
local markerNext = 0         -- next index to allocate (so two scans don't collide)
local activeMarkers = {}     -- link -> frame (for deactivation, not creation)
local lastLinkForMarker = nil

-- ---- B11 (card t_e9a07624): the item-data rescan ---------------------------
--
-- THE DEFECT. `GET_ITEM_INFO_RECEIVED` and `ITEM_DATA_LOAD_RESULT` were
-- registered ZERO times, so nothing re-ran when the client finished caching an
-- item's data. On a cold cache the first scan reads empty tooltips and judges
-- every item UNKNOWN; the verdicts then sit stale until the next BAG_UPDATE /
-- equip event. Two live consequences:
--   * a warm-up scan leaves UNKNOWN on items the client simply had not loaded;
--   * the TOAST baseline (toastSeenFirstScan) can be taken on that all-UNKNOWN
--     pass, so the very next scan sees the now-readable item flip to UPGRADE —
--     which the toast layer cannot tell apart from a genuinely NEW drop, and
--     fires a false "Upgrade found!" for an item that was in the bags at login.
--
-- THE FIX, matching the reference that ships on this client
-- (ForeverGear/Bags.lua:499,506,527 and Stats.lua:913-914 — the same pair of
-- events): register BOTH events and, when one arrives, rescan. The rescan is
-- DEBOUNCED — the client fires one event per item, so a login can deliver
-- dozens; a single C_Timer-delayed pass collapses the burst into one scan
-- (0.10s, the reference's own ITEM_DATA_LOAD_RESULT delay), and a re-entry
-- inside the window merely re-arms the one timer. The toast baseline is not
-- invalidated: the first scan already recorded every link, UNKNOWN included.
--
-- The baseline is the first scan's link set, including UNKNOWN rows (a cold
-- cache). It is NOT reopened here. Reopening on every item-data event made
-- the next scan treat a mailbox attachment, a loot, a quest reward, a vendor
-- buy, or a trade as "already in the bags at login": the verdict row still
-- said UPGRADE (the tooltip printed it) and the toast never fired.
local itemDataGen = 0
local function rescanForItemData()
	itemDataGen = itemDataGen + 1
	local myGen = itemDataGen
	-- Late-bound on purpose: the toast baseline lives in a file-local far
	-- below this block, so a direct reference from here would bind a GLOBAL
	-- (nil) — the upvalue-order trap this file's W1 note warns about. The
	-- toast section publishes the hook. It does not reopen the baseline.
	if type(ChestAdvisor._armToastBaseline) == "function" then
		ChestAdvisor._armToastBaseline()
	end
	local function pass()
		if myGen ~= itemDataGen then return end
		ChestAdvisor.scan()
	end
	if C_Timer and type(C_Timer.After) == "function" then
		C_Timer.After(0.10, pass)
	else
		pass()
	end
end
ChestAdvisor._rescanForItemData = rescanForItemData

-- B11 (Wonder audit Part B): the bag/equip arm's scan joins the debounce.
--
-- THE BURST. The item-data pair above and the totals triggers are both
-- debounced (0.10 s, generation counter) because their events arrive in
-- bursts. The plain bag arm — PLAYER_LOGIN, PLAYER_ENTERING_WORLD,
-- BAG_UPDATE_DELAYED, PLAYER_EQUIPMENT_CHANGED — called scan() directly,
-- once per event, and its events burst too: a mass loot or a mailbox
-- opening stacks several full bag walks back-to-back, each reading up to
-- 30 tooltip lines per item. Same medicine, same shape: a burst inside
-- the window re-arms the one timer, a superseded pass bails on its
-- generation number, and a client with no C_Timer scans at once.
--
-- WHAT DOES NOT MOVE is everything the arm does before this call: the
-- talent re-read, the hook installs, the memo invalidation and — the
-- ordering the equip arm has always depended on — the disagreement
-- record all stay synchronous, in the same order, on the event itself.
-- Only the scan waits. A scan the timer delivers during combat defers
-- through scan()'s own _scanDeferred path, exactly as a direct call did.
local bagScanGen = 0
local function scheduleBagScan()
	bagScanGen = bagScanGen + 1
	local myGen = bagScanGen
	local function pass()
		if myGen ~= bagScanGen then return end
		ChestAdvisor.scan()
	end
	if C_Timer and type(C_Timer.After) == "function" then
		C_Timer.After(0.10, pass)
	else
		pass()
	end
end
ChestAdvisor._scheduleBagScan = scheduleBagScan

-- Test + inspection access to the event surface B11 added (read-only).
ChestAdvisor.itemDataEvents = function()
	return { "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT" }
end

-- U5 (card t_c01331a2): the vendor surface's event names, and where they are
-- registered. The register call below lives INSIDE getFrame()'s singleton guard, so
-- it runs exactly once no matter how many callers reach getFrame — the same reason
-- the item-data pair is registered there rather than at file scope. The names are the
-- merchant frame's own documented literals (MerchantFrameDocumentation.lua).
ChestAdvisor.vendorEvents = function()
	return { "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED" }
end

local function getFrame()
	if not frame then
		if UIParent then
			frame = CreateFrame("Frame", "ChestAdvisor_Frame")
		else
			frame = CreateFrame("Frame")
		end
		-- U5 (card t_c01331a2): the merchant lifecycle. Registered on THIS scan frame
		-- — no second event frame, no second handler — exactly as the item-data pair
		-- is (B11). The OnEvent arm above routes MERCHANT_SHOW/UPDATE to the vendor
		-- refresh and MERCHANT_CLOSED to the clear, and returns before any equip/scan
		-- bookkeeping.
		frame:RegisterEvent("MERCHANT_SHOW")
		frame:RegisterEvent("MERCHANT_UPDATE")
		frame:RegisterEvent("MERCHANT_CLOSED")
		-- The loot-roll tooltip surface (card t_c5218d74): the roll lifecycle
		-- even LootRoll listens to. Guarded like the talent block below, so a
		-- client that does not know the name keeps every other registration.
		pcall(frame.RegisterEvent, frame, "LOOT_ROLLS_COMPLETE")
		-- Card t_ee6dec52 (Slice 1): the invalidation events and the bank
		-- lifecycle. Each name is a long-standing documented event on every
		-- client this addon targets (classic era, the Forever beta, modern);
		-- the PLAYER_EQUIPMENT_UPDATE lesson above is why a name is checked
		-- before it is registered, and these four are the ones checked.
		frame:RegisterEvent("PLAYER_LEVEL_UP")      -- level change: verdicts move
		frame:RegisterEvent("SKILL_LINES_CHANGED")  -- weapon skill learned: ditto
		frame:RegisterEvent("BANKFRAME_OPENED")     -- the bank surface appears
		frame:RegisterEvent("BANKFRAME_CLOSED")     -- and goes away again
		-- Card t_8e171c28 (Step 3 C7): THE TOTALS TRIGGERS. The arbitration
		-- layer reads the character's own numbers, so those numbers are a new
		-- input to a verdict and belong in the invalidation set (scoping doc
		-- §3 — the same list Blizzard's own character sheet refreshes on).
		-- Each is registered on THIS frame, handled by the ONE arm below, and
		-- bumps the epoch exactly like a level change: a row judged against the
		-- old totals is not an answer about this character any more. Nothing
		-- else changes about the rule — a stale row still reads nil to every
		-- reader until the next scan repopulates the store.
		--
		-- Perf audit R2: the three UNIT_* names are registered FOR THE
		-- PLAYER ONLY (RegisterUnitEvent), so a party member's or a
		-- nameplate's aura change never enters this handler at all. The
		-- handler's own unit check stays as the second lock — it is also
		-- what keeps a non-player payload from falling through to the
		-- equip/scan arms if a registration ever changes shape.
		frame:RegisterUnitEvent("UNIT_STATS", "player")     -- a stat total moved
		frame:RegisterUnitEvent("UNIT_MAXHEALTH", "player") -- Stamina/HP per point moved
		frame:RegisterEvent("SPELL_POWER_CHANGED")        -- bonus healing/damage moved
		frame:RegisterEvent("COMBAT_RATING_UPDATE")       -- crit/haste rating moved
		frame:RegisterUnitEvent("UNIT_AURA", "player")      -- buffs on/off (posBuff)
		frame:RegisterEvent("PLAYER_TALENT_UPDATE")        -- talents (coef, mana break)
		frame:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED") -- the spec the model assumes
		-- (fk/talent-auto-role) talent points move the Auto role. Guarded: an
		-- event this client does not know must not cost the frame its others.
		for _, tev in ipairs({ "CHARACTER_POINTS_CHANGED", "TRAIT_CONFIG_UPDATED",
			"TRAIT_CONFIG_LIST_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED" }) do
			pcall(frame.RegisterEvent, frame, tev)
		end
		frame:SetScript("OnEvent", function(self, ev, ...)
			-- B11: the item-data pair. Handled FIRST and separately — these
			-- must NOT run the equip/scan bookkeeping below (there is no
			-- equip payload, and re-running the disagreement diff on a cache
			-- event would be wrong). The debounced rescan is the whole action.
			if ev == "GET_ITEM_INFO_RECEIVED" or ev == "ITEM_DATA_LOAD_RESULT" then
				rescanForItemData()
				return
			end
			-- U3/5 (card t_cf2ad83c) plus B17 (card t_6696b35a): combat has ended.
			-- A scan that arrived during the fight was flagged, not run; this
			-- is where it runs. Then release any toast a previous scan held.
			-- Late-bound through ChestAdvisor because the toast block is
			-- declared far below this closure (the same reason
			-- _armToastBaseline exists). The bag-update arm below is a
			-- different path and still the one that records an equip.
			if ev == "PLAYER_REGEN_ENABLED" then
				-- S4-02 (v0.4.9-beta code audit, Hark): a totals read refused
				-- in combat is cached for the epoch like any other result
				-- (_totals), under the very epoch the Bruce-P2 in-combat
				-- totals event bumped — so without this, the deferred scan
				-- below and every later judgement would read the stale
				-- "in combat" refusal until some unrelated event happened
				-- to bump the epoch, breaking the totals invariant (a
				-- reading never outlives the judgements it produced). When
				-- THIS epoch's cache holds a refusal — no value, or the
				-- secret sentinel — invalidate before the scan: the epoch
				-- bump retires the cached refusal (and the memo answers
				-- judged against it), and the scan re-reads the totals out
				-- of combat. A cache holding a real reading is left alone:
				-- combat ending is no evidence the numbers moved.
				local tc = ChestAdvisor._totalsCache
				if type(tc) == "table" and tc.epoch == ChestAdvisor._judgeEpoch
					and (tc.value == nil or tc.value.secret) then
					ChestAdvisor._invalidateJudgements("combat ended")
					-- H4 (Jeremy, Dec 14 2026): that bump retires every row stamped
					-- with the old epoch — _judgement and servedRow both refuse a stale
					-- __epoch — so bag arrows, tooltips, the Upgrades rows and GearAPI
					-- answers would all go blank until some unrelated event happened to
					-- scan. No bag or totals event need have fired during the fight, so
					-- _scanDeferred can still be nil here: request the scan explicitly.
					-- The block below runs it out of combat, and scan() clears the flag
					-- itself. A healthy cached reading never reaches this branch, so it
					-- still neither invalidates nor scans.
					ChestAdvisor._scanDeferred = true
				end
				-- B17 (card t_6696b35a): a scan requested during combat set
				-- _scanDeferred and returned. Run it now. Clearing the flag
				-- is the scan's job (it re-sets the flag if combat is somehow
				-- still on), so a deferred scan cannot be dropped on the floor.
				-- Scan before the toast release: the release shows what a
				-- previous scan held, and this scan is the one combat postponed.
				if ChestAdvisor._scanDeferred and type(ChestAdvisor.scan) == "function" then
					ChestAdvisor.scan()
				end
				if type(ChestAdvisor._releaseHeldToasts) == "function" then
					ChestAdvisor._releaseHeldToasts()
				end
				return
			end
			-- U5 (card t_c01331a2): the vendor surface's own lifecycle events. Both
			-- are documented literals of the merchant frame
			-- (MerchantFrameDocumentation.lua: MERCHANT_SHOW / MERCHANT_UPDATE /
			-- MERCHANT_CLOSED) and are registered by getFrame() below. Handled
			-- separately, like the pairs above: the refresh is presentation and must
			-- not run the bag scan.
			if ev == "MERCHANT_SHOW" or ev == "MERCHANT_UPDATE" then
				if type(ChestAdvisor._onMerchantEvent) == "function" then
					ChestAdvisor._onMerchantEvent()
				end
				return
			end
			if ev == "MERCHANT_CLOSED" then
				if type(ChestAdvisor._onMerchantClosed) == "function" then
					ChestAdvisor._onMerchantClosed()
				end
				return
			end
			-- The loot-roll tooltip surface (card t_c5218d74): the roll lifecycle
			-- the client already fires for LootRoll. Every row is keyed by the
			-- rolled link and re-checked against a shown roll frame on every
			-- hover, so this is memory hygiene only — a finished roll cannot
			-- leave a row behind. Late-bound through the module table (the
			-- surface is defined far below this closure).
			if ev == "LOOT_ROLLS_COMPLETE" then
				if type(ChestAdvisor._clearLootRollTooltipRows) == "function" then
					ChestAdvisor._clearLootRollTooltipRows()
				end
				return
			end
			-- Card t_ee6dec52: level and weapon-skill changes move verdicts
			-- (a higher level unlocks an item; a learned weapon skill changes
			-- how a weapon is judged), so they invalidate the judgement memo
			-- and re-scan. Presentation events do not. Perf audit R4: the
			-- invalidation is DEBOUNCED (about a second) and, for a skill
			-- change, PROVEN — a profession skill-up alone no longer
			-- re-judges anything. The one function below owns both rules;
			-- it is declared with the totals snapshot, far below this arm
			-- (the handler reaches it through the ChestAdvisor table, like
			-- every other late-bound surface here).
			if ev == "PLAYER_LEVEL_UP" or ev == "SKILL_LINES_CHANGED" then
				ChestAdvisor._invalidateSkillOrLevel(ev)
				return
			end
			-- Card t_8e171c28 (Step 3 C7): the totals triggers. Three of the
			-- seven carry a UNIT TOKEN, and the token may be somebody else's —
			-- a party member's buff is not a fact about this character, so a
			-- non-player token returns WITHOUT invalidating anything (it must
			-- still return, or it would fall through to the equip/scan arms
			-- below and scan the bags on every group aura). The other four are
			-- player-scoped by definition and carry no unit argument. The
			-- three are registered for the player only (perf audit R2), so in
			-- game this check should never see another unit at all — it stays
			-- as the second lock, not the first.
			if ev == "UNIT_STATS" or ev == "UNIT_MAXHEALTH" or ev == "UNIT_AURA" then
				local unit = ...
				if unit ~= "player" then return end
				ChestAdvisor._invalidateTotals(ev)
				return
			end
			if ev == "SPELL_POWER_CHANGED" or ev == "COMBAT_RATING_UPDATE"
				or ev == "PLAYER_TALENT_UPDATE" or ev == "ACTIVE_TALENT_GROUP_CHANGED" then
				if ev == "PLAYER_TALENT_UPDATE" or ev == "ACTIVE_TALENT_GROUP_CHANGED" then
					ChestAdvisor._onTalentsChanged(ev)
				end
				ChestAdvisor._invalidateTotals(ev)
				return
			end
			if ev == "CHARACTER_POINTS_CHANGED" or ev == "TRAIT_CONFIG_UPDATED"
				or ev == "TRAIT_CONFIG_LIST_UPDATED" or ev == "ACTIVE_COMBAT_CONFIG_CHANGED" then
				ChestAdvisor._onTalentsChanged(ev)
				return
			end
			-- Card t_ee6dec52: the bank surface. Opening it adds the bank's
			-- containers to the walk (the bank window is now up, so its item
			-- buttons exist); closing it re-walks WITHOUT them, which is what
			-- takes the bank's arrows off — a closed bank has no visible
			-- button to hide, so the scan's teardown is the mechanism.
			if ev == "BANKFRAME_OPENED" then
				ChestAdvisor._bankOpen = true
				ChestAdvisor.scan()
				return
			end
			if ev == "BANKFRAME_CLOSED" then
				ChestAdvisor._bankOpen = false
				ChestAdvisor.scan()
				return
			end
			if ev == "PLAYER_LOGIN"
				or ev == "PLAYER_ENTERING_WORLD"
				or ev == "BAG_UPDATE_DELAYED"
				or ev == "PLAYER_EQUIPMENT_CHANGED"
			then
				-- The pool floor's one-time purge (v0.3.60) runs at
				-- login, before the scan below can learn or judge
				-- against the pre-fix store — and ONLY here, never
				-- from a judgement's own reads (a judgement writes
				-- nothing).
				if ev == "PLAYER_LOGIN"
					and type(ChestAdvisor._purgePoolFloorsOnce) == "function" then
					pcall(ChestAdvisor._purgePoolFloorsOnce)
				end
				-- (fk/talent-auto-role, Review round 1) a read taken before the
				-- talent configs loaded (0 points at login) must not stay cached
				-- until the next talent event: re-read on entering the world.
				if ev == "PLAYER_ENTERING_WORLD" then
					ChestAdvisor._onTalentsChanged(ev)
				end
				-- Some bag frames are created after login, so re-discover
				-- any newly available frames here (the guards make every
				-- re-entry idempotent — no hook is stacked).
				if type(ChestAdvisor._installRefreshHooks) == "function" then
					ChestAdvisor._installRefreshHooks()
				end
				-- U4/U5 (card t_c01331a2): the character pane and the merchant frame are
				-- created lazily by the client, so a hook that missed them at load is
				-- re-attempted here. Both installers are guarded (one hook per frame),
				-- exactly like _installRefreshHooks above.
				if type(ChestAdvisor._installPaperDollHooks) == "function" then
					ChestAdvisor._installPaperDollHooks()
				end
				if type(ChestAdvisor._installMerchantHooks) == "function" then
					ChestAdvisor._installMerchantHooks()
				end
				-- The auction frame is created lazily too (opening the house
				-- the first time), so its OnHide installer is re-attempted
				-- here on the same terms.
				if type(ChestAdvisor._installAuctionHooks) == "function" then
					ChestAdvisor._installAuctionHooks()
				end
				-- #5 Disagreement log (t_bc9c69d3): this event is the ONE
				-- moment the player tells us he disagreed with the advisor —
				-- he is putting on an item the scan did not call UPGRADE.
				-- Recorded HERE, on the event path that already exists, and
				-- BEFORE the rescan below: the scan rebuilds
				-- ChestAdvisor.__verdicts, and an item that has just been
				-- equipped is no longer in the bag, so the very row being
				-- looked up would be gone. Record first, scan second. The
				-- payload's first value is the equipment slot
				-- (PaperDollInfoDocumentation.lua:386 — payload
				-- equipmentSlot/hasCurrent). No extra frame, no extra
				-- handler, no extra scan.
				-- Card t_ee6dec52: an equip is the first of the four triggers
				-- that invalidate the judgement memo (the card's own list:
				-- equipment, level, weapon skill, settings). It runs BEFORE
				-- the scan below and before the disagreement log, which reads
				-- the PREVIOUS verdicts to record what the player did.
				if ev == "PLAYER_EQUIPMENT_CHANGED" then
					ChestAdvisor._invalidateJudgements("PLAYER_EQUIPMENT_CHANGED")
				end
				if ev == "PLAYER_EQUIPMENT_CHANGED"
					and type(ChestAdvisor._logDisagreement) == "function"
				then
					local changedSlot = ...
					ChestAdvisor._logDisagreement(changedSlot)
				end
				-- The scan itself is debounced (B11): a burst of these
				-- events inside 0.10 s walks the bags once, not once per
				-- event. Everything above this line — the record included
				-- — has already run, synchronously and in order.
				scheduleBagScan()
			end
		end)
	end
	return frame
end

-- ---- Tooltip reading (house pattern, WoWAI.lua:1666) -------------------------
local scanTip
local function getScanTip()
	if not scanTip and GameTooltip and UIParent then
		scanTip = CreateFrame("GameTooltip", "ChestAdvisorTip", UIParent, "GameTooltipTemplate")
	end
	return scanTip
end
local function TooltipLines(payload)
	local tip = getScanTip()
	if not tip then return {} end
	-- Markerless read: owner stays UIParent (it has no marker to anchor
	-- to). This is NOT the hover path — that lives in anchorMarker's
	-- installOnEnter, where §5b pins the hover tip's owner to the BAG
	-- BUTTON (SetOwner(button, "ANCHOR_RIGHT"), shape 2).
	tip:SetOwner(UIParent, "ANCHOR_NONE")
	tip:ClearLines()
	local lines = {}
	if pcall(tip.SetHyperlink, tip, payload) then
		for i = 1, math.min(tip:NumLines() or 0, SCAN_TIP_MAX) do
			local left  = _G["ChestAdvisorTipTextLeft"  .. i]
			local right = _G["ChestAdvisorTipTextRight" .. i]
			local lt = left and left:GetText() or nil
			local rt = (right and right:IsShown() and right:GetText()) or nil
			if safeIsSecret(lt) then lt = nil end
			if safeIsSecret(rt) then rt = nil end
			local l = tostring(lt or "")
			local r = tostring(rt or "")
			if r ~= "" then l = l .. "  " .. r end
			l = l:gsub("^%s+", ""):gsub("%s+$", "")
			if l ~= "" then table.insert(lines, l) end
		end
	end
	tip:Hide()
	return lines
end

-- READ THE ITEM, NOT THE TOOLTIP (card t_119d120c). EVERY caller that needs an
-- item's lines comes here — weapons, armour, bags, quest rewards, the pair-pick
-- helpers and the toast. This function was born (Tier C, t_b058b5df) as
-- `weaponLines`, weapons-only; the card promotes it to the ONE reader for every
-- JUDGE path, renamed for what it actually does.
--
-- Deliberately NOT a caller: probe P1. P1's job is to capture what the VISIBLE
-- tooltip shows so a human can diff it against a screenshot (the C3 PASS rule),
-- and that surface IS the rendered one — see the note at probeP1. The judge and
-- the probe want opposite things, which is why they no longer share a reader.
--
-- WHY (the owner's live report): a third-party addon appends its own prose to
-- the RENDERED GameTooltip. RXPGuides\QuestLog.lua:385 does
--     tooltip:AddLine(L"Item used in guide:\n" .. entry.name)
-- so an item annotated by it read
--     Touchstone: UNKNOWN — cannot classify: Item used in guide: 39-40 Badlands
-- because the armour/bag scan read the rendered tooltip and the annotation
-- entered the parse. The cosmetic rule (t_b7a9e7a5) cannot cover it: the line
-- carries a number ("39-40" is a zone level range), so lineCarriesNumber is
-- true and it suppresses — correctly, by that rule, and uselessly in practice.
--
-- The fix is not "recognise foreign lines" (a prefix list is the quick fix the
-- owner rejected: it leaves the NEXT addon's lines silencing his gear). It is
-- "read from a source where foreign lines do not exist." The owner's own live
-- probe (2026-10-07) dumped BOTH readers for the annotated item:
--
--   | | structured C_TooltipInfo.GetHyperlink | rendered GameTooltip |
--   |---|---|---|
--   | lines | 9 | 14 |
--   | "Item used in guide: 39-40 Badlands" | ABSENT | present |
--   | "Press F6 to submit an issue for this Item" | ABSENT | present |
--   | our own already-added "Touchstone: ..." line | ABSENT | present |
--   | item's own data (name, type, Armor, +Str, +Sta, "Enchanted:",
--     "Requires Level", "<Made by ...>") | present | present |
--
-- ⇒ the structured read carries the item's own data and NOTHING another addon
-- appended. Blizzard's GameTooltip is a COMPOSITION surface: every addon's
-- AddLine lands in it, and its lines are therefore not evidence about the item.
-- C_TooltipInfo.GetHyperlink is the client's read of the ITEM.
--
-- The two readers' lines are otherwise the SAME flat list of joined strings;
-- every parser below reads that list POSITIONALLY (bag walk, pair pick, weapon
-- DPS, stat table), so one reader serves them all with no second parser (the
-- module's own warning: two parsers diverge, and a divergent parser is a silent
-- wrong answer).
--
-- The client's structured reader is C_TooltipInfo.GetHyperlink(itemLink, nil,
-- nil, true) — the reference's own call (ForeverGear Weapon.lua:125), returning
-- `data.lines` with `leftText`/`rightText` per row. We prefer it when it is
-- present and well-formed, and fall back to the rendered GameTooltip reader
-- (TooltipLines) when the API is absent, returns nothing, or errors — so a
-- client without the API behaves as it does today and behaviour is never worse
-- than the present. pcall-wrapped and secret-tolerant: this is an
-- untested-by-us client read, treated like CanUseItem.
--
-- Tier C (t_b058b5df) round 2 (the gate D2): a structured tooltip line's
-- leftText / rightText can be a SECRET value — the client marks the fields of
-- a structured read while the player is on an addon-restricted map. The value
-- is a STRING, so `type(v) == "string"` does NOT screen it, and both tostring()
-- and any downstream string:* call RAISE on a secret (an arithmetic or
-- comparison on a secret raises immediately — the card's own note). Mirror the
-- reference's guard discipline here: predicate under pcall, then coerce under
-- pcall.
--
-- Returns (ok, text):
--   ok == true,  text == nil   — the field is ABSENT (nil). Normal, not a hazard.
--   ok == true,  text == "...".— the field is a readable string.
--   ok == false, text == nil   — the field is WITHHELD: a secret value, or a
--                                value whose coercion raised. The caller skips
--                                the whole line (AC-C: missing reads as missing).
-- Absent and withheld are deliberately distinct: conflating them would drop
-- every legitimate line that carries no right-hand column.
local function coerceField(v)
	if v == nil then return true, nil end
	if type(v) == "string" then
		-- A secret string is still a string, so identity/type cannot screen
		-- it — the client's predicate is the only tell. Consult it first,
		-- under pcall because the predicate itself can raise.
		if type(issecretvalue) == "function" then
			local ok, sec = pcall(issecretvalue, v)
			if ok and sec then return false, nil end
		end
		return true, v
	end
	local ok, s = pcall(tostring, v)
	if not ok then return false, nil end
	return true, s
end

local function itemLines(link)
	if C_TooltipInfo and type(C_TooltipInfo.GetHyperlink) == "function" then
		-- pcall BOTH the call and the shape test: a structured read that
		-- RAISES must degrade to the rendered reader (AC-F "throwing"), and
		-- a hostile return whose `lines` is not a table must too. `data`
		-- itself is nil on the absent-item / currency case (the API is
		-- MayReturnNothing), which is also the fallback.
		local ok, data = pcall(C_TooltipInfo.GetHyperlink, link, nil, nil, true)
		if ok and type(data) == "table" and type(data.lines) == "table" then
			local out = {}
			for i = 1, math.min(#data.lines, SCAN_TIP_MAX) do
				local ln = data.lines[i]
				local l
				if type(ln) == "table" then
					local lok, lt = coerceField(ln.leftText)
					local rok, rt = coerceField(ln.rightText)
					if lok and rok then
						-- Join shape is UNCHANGED from the pre-fix reader:
						-- left, then two spaces + right when a right column
						-- exists. A line with only a left column stays a
						-- left-only line, exactly as before.
						l = lt or ""
						if rt ~= nil and rt ~= "" then l = l .. "  " .. rt end
					end
					-- else: a WITHHELD field makes the whole LINE withheld.
					-- It is skipped rather than half-read, because a line
					-- with a missing operand could parse as a different
					-- number than the client printed — the AC-C "missing
					-- reads as missing" answer, not an error.
				elseif type(ln) == "string" then
					local sok, s = coerceField(ln)
					if sok then l = s end
				end
				if l then
					l = l:gsub("^%s+", ""):gsub("%s+$", "")
					if l ~= "" then table.insert(out, l) end
				end
			end
			return out
		end
	end
	return TooltipLines(link)
end
-- Append one explanation line to the shared scan tooltip. The real client's
-- GameTooltip uses AddLine; the stub doesn't have it, so SetText is the
-- fallback there. pcall keeps the addon working if either client is missing
-- the API entirely rather than erroring on hover.
local function explainLine(tip, text)
	if not tip then return end
	local ok = pcall(tip.AddLine, tip, text)
	if not ok then pcall(tip.SetText, tip, text) end
end

-- ---- Item classification (via the client, not via invented fields) ----------
local function itemIDOf(link)
	if type(link) ~= "string" then return nil end
	return tonumber(link:match("item:(%d+)"))
end

local function equipLocation(id)
	if C_Item and C_Item.GetItemInfoInstant and type(id) == "number" then
		-- GetItemInfoInstant returns (id, itemText, subtext, equipLoc, duration, classID, subclassID).
		-- pcall prepends a success flag, so three values precede equipLoc.
		local ok, _, _, _, loc = pcall(C_Item.GetItemInfoInstant, id)
		if ok then return loc end
	end
	return nil
end

local function canUse(id)
	if C_PlayerInfo and C_PlayerInfo.CanUseItem and type(id) == "number" then
		local ok, v = pcall(C_PlayerInfo.CanUseItem, id)
		if ok then return v end
	end
	return nil
end

-- The class token, once per class.
local cachedClassToken
local function classToken()
	if not cachedClassToken then
		if UnitClass then
			local _, tok = UnitClass("player")
			if type(tok) == "string" then cachedClassToken = tok end
		end
	end
	return cachedClassToken
end

-- The class's LOCALIZED DISPLAY name (UnitClass's first return), once per class.
-- Card t_548f0341 (Defect 1): a character with no specialization yet gets its
-- own CLASS NAME back as the "spec name" (verbatim live probe: name=Paladin
-- ROLE=DAMAGER). Verdict.substantiated compares the two to tell a real spec from
-- that class-as-spec read, so this read exists to be that comparison's other
-- half — never to label anything on screen.
local cachedClassDisplay
local function classDisplayName()
	if not cachedClassDisplay then
		if UnitClass then
			local n = UnitClass("player")
			if type(n) == "string" then cachedClassDisplay = n end
		end
	end
	return cachedClassDisplay
end

-- The player's recorded role for this class's hybrid, if any.
local function playerRole(token)
	if type(token) ~= "string" then return nil end
	local db = ChestAdvisorDB and ChestAdvisorDB.role or nil
	if not db then return nil end
	local r = db[token]
	if type(r) ~= "string" and type(r) == "table" and type(r.role) == "string" then
		r = r.role
	end
	return r
end


-- ---- Gear-for-spec registry -------------------------------------------------
-- Per-class list of specs the player can ask Touchstone to score and gate
-- for. A registry entry always exists for the picker / slash / options /
-- shield and off-hand gates. Every Forever spec now has a sourced Wowhead
-- order-only profile (including Feral Cat). Missing weights would still
-- be silence ("no sourced weights for <spec> yet"), never a guessed pack.
-- Tank defaults are Wowhead's Balanced list (Protection) or Defensive
-- (Feral Bear). Offensive / Defensive variants are also in the picker.
--
-- Each entry: key (saved per talent spec in ChestAdvisorDB.gearForBySpec;
-- the legacy ChestAdvisorDB.gearFor word mirrors the latest pick), name (display),
-- role (TANK|HEALER|DAMAGER — the client literal the gates use),
-- weightsKey (Verdict.WEIGHTS[class][weightsKey]; nil table => unsourced),
-- orderWord (melee|spell — the documented stat-order word).
ChestAdvisor.GEAR_SPECS = {
	WARRIOR = {
		{ key = "arms", name = "Arms",        role = "DAMAGER", weightsKey = "arms", orderWord = "melee" },
		{ key = "fury", name = "Fury",        role = "DAMAGER", weightsKey = "fury", orderWord = "melee" },
		{ key = "prot", name = "Protection",  role = "TANK", weightsKey = "prot",
		  talentName = "Protection", orderWord = "melee" },
		{ key = "prot_defensive", name = "Protection (Defensive)", role = "TANK",
		  weightsKey = "prot_defensive", orderWord = "melee" },
		{ key = "prot_offensive", name = "Protection (Offensive)", role = "TANK",
		  weightsKey = "prot_offensive", orderWord = "melee" },
	},
	PALADIN = {
		{ key = "holy", name = "Holy",        role = "HEALER",  weightsKey = "holy", orderWord = "spell" },
		{ key = "prot", name = "Protection",  role = "TANK", weightsKey = "prot",
		  talentName = "Protection", orderWord = "spell" },
		{ key = "prot_defensive", name = "Protection (Defensive)", role = "TANK",
		  weightsKey = "prot_defensive", orderWord = "spell" },
		{ key = "prot_offensive", name = "Protection (Offensive)", role = "TANK",
		  weightsKey = "prot_offensive", orderWord = "spell" },
		{ key = "ret",  name = "Retribution", role = "DAMAGER", weightsKey = "ret",  orderWord = "melee" },
		-- Shockadin (card t_42499400): a Ret-tree damage build (Holy Shock + deep
		-- Retribution, 23/0/28) with its own order-only kit
		-- (Verdict.WEIGHTS.PALADIN.shockadin). An EXPLICIT pick only: Auto reads
		-- tree points and keeps resolving a Shockadin's Ret-heavy tree to
		-- Retribution. orderWord = melee: the build swings a seal-carrying
		-- weapon and its kit ranks Spell Damage above Strength itself.
		{ key = "shockadin", name = "Shockadin", role = "DAMAGER", weightsKey = "shockadin", orderWord = "melee" },
	},
	DRUID = {
		{ key = "balance",    name = "Balance",      role = "DAMAGER", weightsKey = "balance",    orderWord = "spell" },
		{ key = "feral_cat",  name = "Feral (Cat)",  role = "DAMAGER", weightsKey = "feral_cat",  orderWord = "melee" },
		{ key = "feral_bear", name = "Feral (Bear, Defensive)", role = "TANK", weightsKey = "feral_bear",
		  talentName = "Feral (Bear)", orderWord = "tank" },
		{ key = "feral_bear_offensive", name = "Feral (Bear, Offensive)", role = "TANK",
		  weightsKey = "feral_bear_offensive", orderWord = "tank" },
		{ key = "resto",      name = "Restoration",  role = "HEALER",  weightsKey = "resto",      orderWord = "healer" },
	},
	SHAMAN = {
		{ key = "elemental",   name = "Elemental",   role = "DAMAGER", weightsKey = "elemental",   orderWord = "spell" },
		{ key = "enhancement", name = "Enhancement", role = "DAMAGER", weightsKey = "enhancement", orderWord = "melee" },
		{ key = "resto",       name = "Restoration", role = "HEALER",  weightsKey = "resto",       orderWord = "spell" },
	},
	PRIEST = {
		{ key = "holy",   name = "Holy",        role = "HEALER",  weightsKey = "holy",   orderWord = "spell" },
		{ key = "disc",   name = "Discipline",  role = "HEALER",  weightsKey = "disc",   orderWord = "spell" },
		{ key = "shadow", name = "Shadow",      role = "DAMAGER", weightsKey = "shadow", orderWord = "spell" },
	},
	MAGE = {
		{ key = "arcane", name = "Arcane", role = "DAMAGER", weightsKey = "arcane", orderWord = "spell" },
		{ key = "fire",   name = "Fire",   role = "DAMAGER", weightsKey = "fire",   orderWord = "spell" },
		{ key = "frost",  name = "Frost",  role = "DAMAGER", weightsKey = "frost",  orderWord = "spell" },
	},
	WARLOCK = {
		{ key = "affliction",   name = "Affliction",   role = "DAMAGER", weightsKey = "affliction",   orderWord = "spell" },
		{ key = "demonology",   name = "Demonology",   role = "DAMAGER", weightsKey = "demonology",   orderWord = "spell" },
		{ key = "destruction",  name = "Destruction",  role = "DAMAGER", weightsKey = "destruction",  orderWord = "spell" },
	},
	ROGUE = {
		{ key = "assassination", name = "Assassination", role = "DAMAGER", weightsKey = "assassination", orderWord = "melee" },
		{ key = "combat",        name = "Combat",        role = "DAMAGER", weightsKey = "combat",        orderWord = "melee" },
		{ key = "subtlety",      name = "Subtlety",      role = "DAMAGER", weightsKey = "subtlety",      orderWord = "melee" },
	},
	HUNTER = {
		{ key = "beast_mastery", name = "Beast Mastery", role = "DAMAGER", weightsKey = "beast_mastery", orderWord = "melee" },
		{ key = "marksmanship",  name = "Marksmanship",  role = "DAMAGER", weightsKey = "marksmanship",  orderWord = "melee" },
		{ key = "survival",      name = "Survival",      role = "DAMAGER", weightsKey = "survival",      orderWord = "melee" },
	},
}

local GEAR_ALIASES = {
	prot           = { "protection", "tank", "protection balanced", "prot balanced", "balanced" },
	prot_defensive = { "protection defensive", "prot defensive", "defensive" },
	prot_offensive = { "protection offensive", "prot offensive", "offensive" },
	holy           = { "heal", "healer" },
	ret            = { "retribution" },
	shockadin      = { "shock", "shock paladin" },
	resto          = { "restoration", "heal", "healer" },
	feral_cat      = { "cat", "feral cat", "cat form", "kitty" },
	feral_bear     = { "bear", "feral bear", "bear form", "feral bear defensive", "bear defensive" },
	feral_bear_offensive = { "feral bear offensive", "bear offensive" },
	arms           = { "arms warrior" },
	fury           = { "fury warrior" },
	elemental      = { "ele" },
	enhancement    = { "enh", "enhance" },
	balance        = { "boomkin", "moonkin", "boomy" },
	shadow         = { "shadow priest" },
	disc           = { "discipline" },
	affliction     = { "aff" },
	demonology     = { "demo" },
	destruction    = { "destro" },
	assassination  = { "assa", "assassin" },
	subtlety       = { "sub", "subtle" },
	beast_mastery  = { "bm", "beast mastery", "beastmastery", "beast master" },
	marksmanship   = { "mm", "marksman", "marks" },
	survival       = { "surv" },
}

local function foldSpecArg(s)
	if type(s) ~= "string" then return "" end
	s = s:lower()
	s = s:gsub("[^%w%s]", " ")
	s = s:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
	return s
end

function ChestAdvisor.specsFor(class)
	if type(class) ~= "string" then return {} end
	local list = ChestAdvisor.GEAR_SPECS[class]
	if type(list) ~= "table" then return {} end
	return list
end

function ChestAdvisor.lookupSpec(class, key)
	if type(key) ~= "string" then return nil end
	for _, e in ipairs(ChestAdvisor.specsFor(class)) do
		if e.key == key then return e end
	end
	return nil
end

function ChestAdvisor.parseSpecArg(class, arg)
	local folded = foldSpecArg(arg)
	if folded == "" then return nil end
	if folded == "auto" or folded == "talents" or folded == "default"
		or folded == "clear" or folded == "none" then
		return "auto"
	end
	local list = ChestAdvisor.specsFor(class)
	local function aliases(e)
		local out = { foldSpecArg(e.key), foldSpecArg(e.key:gsub("_", " ")), foldSpecArg(e.name) }
		local extra = GEAR_ALIASES[e.key]
		if type(extra) == "table" then
			for _, a in ipairs(extra) do
				out[#out + 1] = foldSpecArg(a)
			end
		end
		return out
	end
	local hits, n = {}, 0
	for _, e in ipairs(list) do
		for _, a in ipairs(aliases(e)) do
			if a == folded then
				if not hits[e.key] then hits[e.key] = true; n = n + 1 end
			end
		end
	end
	if n == 1 then
		for k in pairs(hits) do return k end
	end
	if n > 1 then return nil end
	-- Unique prefix among keys, names, and aliases.
	hits, n = {}, 0
	for _, e in ipairs(list) do
		for _, a in ipairs(aliases(e)) do
			if #folded > 0 and a:sub(1, #folded) == folded then
				if not hits[e.key] then hits[e.key] = true; n = n + 1 end
			end
		end
	end
	if n == 1 then
		for k in pairs(hits) do return k end
	end
	return nil
end

-- Resolve a client talent-spec name (C_SpecializationInfo) onto a registry
-- entry. "Feral Combat" / "Feral" is the one ambiguous name: the client
-- role disambiguates Cat (DAMAGER) from Bear (TANK).
function ChestAdvisor.specFromTalents(class, name, role)
	local folded = foldSpecArg(name)
	if folded == "" then return nil end
	local list = ChestAdvisor.specsFor(class)
	local hits, n = {}, 0
	for _, e in ipairs(list) do
		if foldSpecArg(e.name) == folded
			or foldSpecArg(e.key) == folded
			or foldSpecArg(e.key:gsub("_", " ")) == folded
			or (type(e.talentName) == "string" and foldSpecArg(e.talentName) == folded) then
			if not hits[e.key] then hits[e.key] = e; n = n + 1 end
		end
	end
	if n == 1 then
		for _, e in pairs(hits) do return e end
	end
	if type(class) == "string" and folded:find("feral", 1, true) then
		if role == "TANK" then return ChestAdvisor.lookupSpec(class, "feral_bear") end
		if role == "DAMAGER" then return ChestAdvisor.lookupSpec(class, "feral_cat") end
	end
	-- Unique prefix of the talent name against keys and display names.
	hits, n = {}, 0
	for _, e in ipairs(list) do
		for _, a in ipairs({ foldSpecArg(e.name), foldSpecArg(e.key),
		                     foldSpecArg(e.key:gsub("_", " ")) }) do
			if #folded > 0 and (a:sub(1, #folded) == folded or folded:sub(1, #a) == a) then
				if not hits[e.key] then hits[e.key] = e; n = n + 1 end
			end
		end
	end
	if n == 1 then
		for _, e in pairs(hits) do return e end
	end
	return nil
end

-- (fk/gearfor-per-spec) The pick is remembered PER TALENT SPEC. The bucket
-- is the Auto talent pick's registry key for the tree the player is in
-- (holy / prot / ret / ...); ChestAdvisorDB.gearForBySpec[bucket] holds the
-- word chosen while in that tree, "auto" included. Before this, the DB held
-- one word per character, so a pick made in one spec silently judged every
-- other spec the character respecced into — the K3 stale-answer class by
-- calendar instead of by memo. The legacy ChestAdvisorDB.gearFor word is
-- still written on every set (a build rolled back reads the most recent
-- pick) and is still the read when no talent pick exists. An old save's
-- lone word is seeded under the tree the player is in at the session's
-- first talent observation (in _onTalentsChanged — an event handler, never
-- a judgement read: judgements write nothing). Once the table exists it is
-- authoritative — an unwritten bucket reads as Auto, never as a sibling
-- tree's pick. A save with no table at all reads exactly as it did before
-- this change, in every tree, until the player's first set on this build.
local function gearForBucket()
	if type(ChestAdvisor.autoTalentPick) ~= "function" then return nil end
	local ok, pick = pcall(ChestAdvisor.autoTalentPick, classToken())
	if not ok or type(pick) ~= "table" or type(pick.entry) ~= "table" then return nil end
	local key = pick.entry.key
	if type(key) ~= "string" or key == "" then return nil end
	return key
end

local function gearForStoredWord()
	local bucket = gearForBucket()
	if not bucket then
		return ChestAdvisorDB and ChestAdvisorDB.gearFor or nil
	end
	if type(ChestAdvisorDB) ~= "table" then return nil end
	local bySpec = ChestAdvisorDB.gearForBySpec
	if type(bySpec) == "table" then
		local word = bySpec[bucket]
		if type(word) == "string" and word ~= "" then return word end
		return nil
	end
	return nil
end

local function gearForWriteBucket(word)
	local bucket = gearForBucket()
	if not bucket then return end
	if type(ChestAdvisorDB) ~= "table" then ChestAdvisorDB = {} end
	local bySpec = ChestAdvisorDB.gearForBySpec
	if type(bySpec) ~= "table" then
		bySpec = {}
		ChestAdvisorDB.gearForBySpec = bySpec
	end
	bySpec[bucket] = word
end

-- gearFor is defaulted at the read site: SavedVariables replace the load-time
-- default table, so a key added later must not live only on that default.
function ChestAdvisor.gearForKey()
	local key = gearForStoredWord()
	if type(key) ~= "string" or key == "" or key == "auto" then return nil end
	if not ChestAdvisor.lookupSpec(classToken(), key) then return nil end
	return key
end

-- Card t_12d78c44 (audit K3): a Gear-for change is a RE-JUDGE, not a
-- presentation change. Bumping the judgement epoch drops the whole judgement
-- memo, so the rescan that follows recomputes every verdict for the NEW spec —
-- including a same-role switch (Arms <-> Fury) that a role-only memo key could
-- not see. Rows judged for the previous spec stop being served in the same
-- beat: _judgement refuses an older epoch and the scan immediately below
-- repopulates the store, exactly as the equipment / level / totals triggers do.
-- (If the scan is deferred in combat, the old rows stay unserved until
-- PLAYER_REGEN_ENABLED runs it — no answer is better than another spec's.)
local function rejudgeForGearFor()
	if type(ChestAdvisor._invalidateJudgements) == "function" then
		ChestAdvisor._invalidateJudgements("gear-for change")
	end
	if type(ChestAdvisor.scan) == "function" then pcall(ChestAdvisor.scan) end
end

function ChestAdvisor.setGearFor(key)
	if key == nil or key == "auto" then
		-- (fk/gearfor-auto-label) Auto is stored as the word "auto", never nil:
		-- the saved key is kept (SavedVariables are add-only). gearForKey()
		-- already reads "auto" as Auto.
		if type(ChestAdvisorDB) ~= "table" then ChestAdvisorDB = {} end
		ChestAdvisorDB.gearFor = "auto"
		gearForWriteBucket("auto")
		rejudgeForGearFor()
		return true
	end
	if type(key) ~= "string" or not ChestAdvisor.lookupSpec(classToken(), key) then
		return false, "not a spec for this class"
	end
	if type(ChestAdvisorDB) ~= "table" then ChestAdvisorDB = {} end
	ChestAdvisorDB.gearFor = key
	gearForWriteBucket(key)
	rejudgeForGearFor()
	return true
end

function ChestAdvisor._clearClassCache()
	cachedClassToken = nil
	cachedClassDisplay = nil
end

-- ---- Tier B (t_73e20edb): the client spec read -------------------------------
--
-- A shield is a spec commitment, so the off-hand gate needs the character's
-- spec. The readable pair on this client is C_SpecializationInfo
-- (GetSpecialization -> index, GetSpecializationInfo(index) -> ..., role, ...),
-- consumed by Blizzard's own camelot-only character sheet
-- (Camelot/PaperDollFrame.lua:2400-2404). `role` is the 5th return and its
-- values are the three literals TANK / HEALER / DAMAGER (review §3).
--
-- This read is UNTESTED BY US (review §11.2) — observed present and consumed by
-- the client's own UI, never observed returning TANK for a protection warrior
-- on a live character. So it is treated exactly like CanUseItem: pcall, and
-- anything other than a clean three-way role string is nil, which the gate
-- reads as G3 ("no specialization resolved") — silence, never a default bucket.
--
-- Nothing here is cached across a scan: a spec change (or a talent respec) must
-- be picked up by the next scan, and the read is two cheap client calls.
local function readSpecIdentity()
	if not (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization
		and C_SpecializationInfo.GetSpecializationInfo) then
		return nil
	end
	local ok, idx = pcall(C_SpecializationInfo.GetSpecialization)
	if not ok or type(idx) ~= "number" or idx == 0 then return nil end
	local ok2, _, name, _, _, role = pcall(C_SpecializationInfo.GetSpecializationInfo, idx)
	if not ok2 then return nil end
	if role ~= "TANK" and role ~= "HEALER" and role ~= "DAMAGER" then return nil end
	return { role = role, name = (type(name) == "string" and name or nil) }
end

-- Card t_548f0341 (Defect 1): the identity the off-hand gate is told about. The
-- role/name come from the (untrusted) spec read; the CLASS and the class's
-- localized DISPLAY name always come from UnitClass and survive a failed spec
-- read. classDisplay is what Verdict.substantiated compares the spec name
-- against, so a class-as-spec read ("name=Paladin" on a paladin) is recognisable
-- as unsubstantiated and does not resolve a spec-specific policy.
local function readOffHandSpec()
	-- A valid gearFor override wins here too: shield / off-hand gates must
	-- follow the chosen spec (Prot paladin => shield required) even when
	-- the client still reports a different talent spec.
	local token = classToken()
	local chosen = ChestAdvisor.gearForKey()
	local entry = chosen and ChestAdvisor.lookupSpec(token, chosen) or nil
	if entry then
		return { class = token, role = entry.role, name = entry.name,
		         classDisplay = classDisplayName() }
	end
	local si = readSpecIdentity()
	return { class = token, role = si and si.role or nil,
	         name = si and si.name or nil,
	         classDisplay = classDisplayName() }
end

-- ---- Verdict row assembly ---------------------------------------------------
local function isHybridWithoutRole(token)
	local t = Verdict and Verdict.ORDERS and Verdict.ORDERS[token]
	if type(t) ~= "table" then return false end
	local n = 0
	for _ in pairs(t) do n = n + 1 end
	return n > 1 and playerRole(token) == nil
end

-- Card t_0b4ddfa9 — resolve the role ONCE, for every caller.
--
-- Priority is manual-first: an explicit /up role always wins. Only when the
-- player has recorded nothing does the client spec read act as the fallback
-- (Option A — it needs no player input).
--
-- This is the SINGLE resolution point so BOTH marker surfaces inherit ONE
-- order: the bag walk (reads spec.order at scan()) and the quest walk
-- (refreshQuestMarkers()) each carried their OWN `spec.order == nil` gate and
-- their OWN "no role" return, so resolving in either walker would leave the
-- other dark — and quest rewards are the surface the owner actually picks gear
-- on while levelling.
--
-- The client speaks TANK/HEALER/DAMAGER (uppercase literal, readSpecIdentity);
-- the order tables speak melee|spell. Verdict.clientRoleWord maps one to the
-- other and returns nil when there is no mapping — a pure class, an unmapped
-- hybrid, or a malformed read — in which case the order stays nil and the
-- caller's existing UNKNOWN branch is unchanged. A read that cannot be mapped
-- is SILENCE, never a guessed order.
--
-- Returns: word (the table's own role word or nil), source ("recorded" |
-- "client" | nil). The source lets the diag say where the role came from.
--
-- `si` (card t_984bc8ac, OPTIONAL) is an already-read readSpecIdentity() result.
-- The weights layer needs the client's OWN literal (TANK/HEALER/DAMAGER) — the
-- alias above folds it into one of the two ORDER words, which is all the order
-- needs, but a WEIGHT table carries a third spec ("tank") the order vocabulary
-- cannot express. buildSpec therefore reads the identity ONCE and threads it in
-- here, so the spec build still costs one client read, not two. Callers that do
-- not pass it get exactly the old behaviour (one read, inside).
local function resolvedRole(token, si)
	local recorded = playerRole(token)
	if recorded ~= nil then return recorded, "recorded" end
	if type(token) ~= "string" then return nil, nil end
	si = si or readSpecIdentity()
	local alias = (si and Verdict and Verdict.clientRoleWord)
		and Verdict.clientRoleWord(token, si.role) or nil
	if alias then return alias, "client" end
	return nil, nil
end

-- ---- The player's context (card t_1c9d5a17) ----------------------------------
--
-- WHAT IT IS. The context is the situation the advice is for: leveling, a
-- dungeon run, or a raid. It is stored ONCE PER CHARACTER on the store this
-- file already owns — `ChestAdvisorDB`, the per-character variable the toc
-- declares — and it is read once per spec build, so every spec the comparator
-- is handed names the context it assumed. Step 3's arbitration (C5/C7) is what
-- will SPEND it; this card carries and displays it, and no verdict reads it.
--
-- The context is NOT the role. The role says which stat order the character is
-- judged by (which is why it is per-class); the context says what the character
-- is doing, which is per-character and changes with the evening's plan.
--
-- THE WORDS. The stored value is the lower-case word — "leveling", "dungeon",
-- "raid" — and it is the only spelling this file ever writes. The slash and the
-- settings tab take what the player typed or clicked and normalize it here, so
-- "/up context RAID" and a click on "Raid" cannot become two settings.
--
-- ABSENT IS NOT BROKEN. A character saved before this key existed has no
-- `context` at all, and that is the NORMAL first-run state: absent READS as
-- "leveling", and a read does not create the key (looking at a saved table must
-- not rewrite it). A value that IS present but is not one of the three is a
-- broken setting, not a fourth context: it reads as "leveling" at once, and the
-- read REPAIRS it in place. The repair has to live somewhere — a wrong value
-- nobody repairs stays wrong forever, and the window and the next spec build
-- would otherwise disagree about what this character's context is.
--
-- ADD-ONLY. Only `ChestAdvisorDB.context` is ever assigned. `role`, `tooltip`,
-- `toast`, `markers`, `log`, `probe` and the C3 measurement store are never
-- rewritten by any path here, and no SavedVariables declaration is added or
-- re-keyed: the key lands in an existing per-character table.
local CONTEXT_DEFAULT = "leveling"
-- ONE table: the command's options, the tab's three controls, the labels and the
-- one-line meanings all read this, so the three surfaces cannot drift. The order
-- is the order they are offered in.
local CONTEXTS = {
	{ word = "leveling", label = "Leveling",
	  meaning = "short fights, equal-level targets, you drink between pulls" },
	{ word = "dungeon", label = "Dungeon",
	  meaning = "pulls, no drinking mid-fight" },
	{ word = "raid", label = "Raid",
	  meaning = "a five-minute mana budget" },
}
local CONTEXT_BY_WORD = {}
for _, c in ipairs(CONTEXTS) do CONTEXT_BY_WORD[c.word] = c end

--- The canonical word for whatever the caller handed over, or nil. Case and
--- surrounding space are the caller's business: a player types words, not keys.
local function normalizeContext(word)
	if type(word) ~= "string" then return nil end
	local s = word:gsub("^%s+", ""):gsub("%s+$", ""):lower()
	if CONTEXT_BY_WORD[s] then return s end
	return nil
end

--- The context in force for this character. Never nil, never an error, for any
--- stored shape: a missing key, a nil store and an unreadable value all answer
--- the default. A present-but-invalid value is repaired here (see the block
--- note) so the next reader gets the same answer this one did.
local function contextWord()
	local db = rawget(_G, "ChestAdvisorDB")
	if type(db) ~= "table" then return CONTEXT_DEFAULT end
	local stored = db.context
	local word = normalizeContext(stored)
	if word ~= nil then return word end
	if stored ~= nil then db.context = CONTEXT_DEFAULT end
	return CONTEXT_DEFAULT
end

--- The ONE writer, and the only place `ChestAdvisorDB.context` is assigned
--- outside the repair above. Returns the stored word, or nil when the word is
--- not a context — REFUSED, never coerced: a mistaken `/up context heroic`
--- must not quietly leave the player in Dungeon.
---
--- A real change is a SETTINGS change (the context is part of the spec once the
--- arbitration reads it), so it drops the verdict memo and re-judges, exactly as
--- `/up role` does. Nothing spends the new value yet, so the recomputed rows are
--- the same verdicts from the same readings — the sweep's 0 moved rows is the
--- evidence, not the claim.
local function setContextWord(word)
	local s = normalizeContext(word)
	if s == nil then return nil end
	local db = rawget(_G, "ChestAdvisorDB")
	if type(db) ~= "table" then return nil end
	local changed = db.context ~= s
	db.context = s
	if changed then
		ChestAdvisor._invalidateJudgements("context " .. s)
		ChestAdvisor.scan()
	end
	return s
end

-- Read surface for the settings tab (it never writes the key itself: the slash
-- command is the writer, the house pattern every other option follows).
ChestAdvisor.context = function() return contextWord() end
ChestAdvisor.contextOptions = CONTEXTS

-- ---- The player's tank posture (card t_794d4051, verdict core S2) -----------
--
-- WHAT IT IS. How the two-axis Tank authority weighs a tank's survival against
-- their threat — every owned tank key (PALADIN / WARRIOR prot, prot_defensive,
-- prot_offensive; DRUID feral_bear, feral_bear_offensive; card t_48df0c04)
-- (design `2026-12-16-s2-tank-authority-design.md`
-- §5; spec A1): `survival-first`, `balanced` (the default) or `threat-first`.
-- The posture is READ by Models/TankAuthority.lua through the spec's
-- `tankPosture` field; nothing else reads it.
--
-- Same shape as the context setting above, deliberately: one per-character key
-- on `ChestAdvisorDB`, the three canonical words are the only spellings ever
-- written, absent reads as the default WITHOUT creating the key, and a present
-- but invalid value reads as the default and is repaired in place.
-- `/up posture` is the one writer; `/up reset` leaves it (a judgement setting,
-- like `context` and `role`). The read surface below is what S4's Settings
-- control reads (card t_1b6c4893): the Options tab draws its boxes from
-- `tankPostureOptions` and a click goes through `/up posture`, so the command
-- stays the one writer.
local POSTURE_DEFAULT = "balanced"
-- ONE table: the command's options, the meanings and (later) the settings
-- controls all read this, so the surfaces cannot drift. Order is the order the
-- words are offered in.
local POSTURES = {
	{ word = "survival-first", label = "Survival-first",
	  meaning = "survival decides; threat is shown but never vetoes or promotes" },
	{ word = "balanced", label = "Balanced",
	  meaning = "survival promotes; a decisive threat loss vetoes; threat never promotes" },
	{ word = "threat-first", label = "Threat-first",
	  meaning = "balanced's rule plus: a threat gain can promote when survival is not a decisive loss" },
}
local POSTURE_BY_WORD = {}
for _, p in ipairs(POSTURES) do POSTURE_BY_WORD[p.word] = p end

--- The canonical word for whatever the caller handed over, or nil. Case and
--- surrounding space are the caller's business: a player types words, not keys.
local function normalizePosture(word)
	if type(word) ~= "string" then return nil end
	local s = word:gsub("^%s+", ""):gsub("%s+$", ""):lower()
	if POSTURE_BY_WORD[s] then return s end
	return nil
end

--- The tank posture in force for this character. Never nil, never an error,
--- for any stored shape: a missing key, a nil store and an unreadable value
--- all answer the default. A present-but-invalid value is repaired in place
--- (and an absent key is NOT created by a read).
local function postureWord()
	local db = rawget(_G, "ChestAdvisorDB")
	if type(db) ~= "table" then return POSTURE_DEFAULT end
	local stored = db.tankPosture
	local word = normalizePosture(stored)
	if word ~= nil then return word end
	if stored ~= nil then db.tankPosture = POSTURE_DEFAULT end
	return POSTURE_DEFAULT
end

--- The ONE writer. Returns the stored word, or nil when the word is not a
--- posture — REFUSED, never coerced. A real change is a SETTINGS change (the
--- posture is an input to the authority's answer), so it drops the verdict memo
--- and re-judges, exactly as `/up context` does.
local function setPostureWord(word)
	local s = normalizePosture(word)
	if s == nil then return nil end
	local db = rawget(_G, "ChestAdvisorDB")
	if type(db) ~= "table" then return nil end
	local changed = db.tankPosture ~= s
	db.tankPosture = s
	if changed then
		ChestAdvisor._invalidateJudgements("posture " .. s)
		ChestAdvisor.scan()
	end
	return s
end

-- Read surface for the Settings control (card t_1b6c4893): the Options tab
-- reads these; the control itself never writes the key — the slash command
-- is the writer.
ChestAdvisor.tankPosture = function() return postureWord() end
ChestAdvisor.tankPostureOptions = POSTURES

local function playerLevel()
	if type(UnitLevel) == "function" then
		local ok, lv = pcall(UnitLevel, "player")
		if ok and type(lv) == "number" then return lv end
	end
	return nil
end

-- ---- AUTO ROLE FROM TALENT POINTS (fk/talent-auto-role) ---------------------
--
-- The owner's ask (Nov 26): "read talents to determine the actual role of the
-- player. Then the player wont have to go in and make sure its set correctly.
-- Unless he has to."
--
-- WHY NOT THE SPEC READ ABOVE. On the Forever client (game type "camelot") every
-- class has ONE specialization (spec IDs 1482-1491), so C_SpecializationInfo
-- answers the class's own name ("name=Paladin ROLE=DAMAGER", the live probe
-- Verdict.substantiated exists for) and specFromTalents never matches. The
-- classic talent-tab functions (GetTalentTabInfo / GetNumTalentTabs) are not
-- loaded on camelot either. The talents ARE readable the way the client's own
-- talent window reads them (Blizzard_PlayerSpells/Camelot/ClassTalents): one
-- trait tree whose three GROUPS are the three classic trees —
--   C_ClassTalents.GetActiveConfigID()                 -> configID
--   C_ClassTalents.GetTraitTreeForSpec(specID)         -> treeID
--     (or C_Traits.GetConfigInfo(configID).treeIDs[1])
--   C_Traits.GetGroupDisplayInfoByTreeID(treeID)       -> groupID, orderIndex, displayName
--   C_Traits.GetGroupCurrencyInfo(configID, groupIDs)  -> currencyInfos[1].spent
-- (the window's tree header prints exactly that `spent`).
--
-- THE PICK. The tree with the most points wins. Trees are mapped to the
-- registry by POSITION (sorted by orderIndex: the classic tab order below),
-- because displayName is localized; the name is a CROSS-CHECK only — a
-- recognised name sitting at a different position means the order is not
-- what this table assumes, and Auto picks nothing. No points, a tie, a tree
-- count that is not the class's, a missing or failing call, or an unreadable
-- value: Auto picks nothing and every reader behaves exactly as before.
--
-- PRECEDENCE (unchanged in shape): a chosen Gear-for spec, then a recorded
-- `/up role` (Melee or Spell), then the talents. "Clear" is Auto. A recorded
-- role that AGREES with the talent tree's order word (Spell on a Holy paladin)
-- takes the tree's spec and carries the recorded word; one that disagrees
-- (Melee on a Holy paladin) keeps the old path. Nothing is stored: the pick is
-- re-read when the talents change (PLAYER_TALENT_UPDATE, TRAIT_CONFIG_UPDATED,
-- TRAIT_CONFIG_LIST_UPDATED, CHARACTER_POINTS_CHANGED,
-- ACTIVE_COMBAT_CONFIG_CHANGED) and on PLAYER_ENTERING_WORLD, and kept in memory.
--
-- The spec built from the tree pick carries `talentTree` (the tree's name), and
-- so does a Gear-for or recorded-role spec that AGREES with the tree; no other
-- spec carries it. Verdict.specNamesHealer reads it, so only the real
-- tree pick decides a Leveling healer (not the client-role fallback, not a
-- Gear-for pick).
--
-- Druid Feral reads as Feral (Cat): talent points cannot tell Cat from Bear,
-- and Bear stays a Gear-for pick.
do
ChestAdvisor.TALENT_TREES = {
	WARRIOR = { { name = "Arms", key = "arms" }, { name = "Fury", key = "fury" },
	            { name = "Protection", key = "prot" } },
	PALADIN = { { name = "Holy", key = "holy" }, { name = "Protection", key = "prot" },
	            { name = "Retribution", key = "ret" } },
	HUNTER  = { { name = "Beast Mastery", key = "beast_mastery" }, { name = "Marksmanship", key = "marksmanship" },
	            { name = "Survival", key = "survival" } },
	ROGUE   = { { name = "Assassination", key = "assassination" }, { name = "Combat", key = "combat" },
	            { name = "Subtlety", key = "subtlety" } },
	PRIEST  = { { name = "Discipline", key = "disc" }, { name = "Holy", key = "holy" },
	            { name = "Shadow", key = "shadow" } },
	SHAMAN  = { { name = "Elemental", key = "elemental" }, { name = "Enhancement", key = "enhancement" },
	            { name = "Restoration", key = "resto" } },
	MAGE    = { { name = "Arcane", key = "arcane" }, { name = "Fire", key = "fire" },
	            { name = "Frost", key = "frost" } },
	WARLOCK = { { name = "Affliction", key = "affliction" }, { name = "Demonology", key = "demonology" },
	            { name = "Destruction", key = "destruction" } },
	DRUID   = { { name = "Balance", key = "balance" }, { name = "Feral Combat", alias = "Feral", key = "feral_cat" },
	            { name = "Restoration", key = "resto" } },
}

local function foldTree(s)
	if type(s) ~= "string" then return "" end
	return (s:lower():gsub("[^%a]", ""))
end

-- The raw read. Every call is guarded; the caller wraps the whole thing in a
-- pcall as well, so a client value that cannot be compared or converted (a
-- secret number, a changed shape) costs the pick, never a scan.
local function readTrees()
	local CT, TR = rawget(_G, "C_ClassTalents"), rawget(_G, "C_Traits")
	if type(CT) ~= "table" or type(TR) ~= "table"
		or type(CT.GetActiveConfigID) ~= "function"
		or type(TR.GetGroupDisplayInfoByTreeID) ~= "function"
		or type(TR.GetGroupCurrencyInfo) ~= "function" then
		return nil, "the talent API is not on this client"
	end
	local ok, configID = pcall(CT.GetActiveConfigID)
	if not ok or type(configID) ~= "number" then return nil, "no active talent loadout" end
	local treeID
	local SI = rawget(_G, "C_SpecializationInfo")
	if type(SI) == "table" and type(SI.GetSpecialization) == "function"
		and type(SI.GetSpecializationInfo) == "function"
		and type(CT.GetTraitTreeForSpec) == "function" then
		local ok1, idx = pcall(SI.GetSpecialization)
		if ok1 and type(idx) == "number" and idx > 0 then
			local ok2, specID = pcall(SI.GetSpecializationInfo, idx)
			if ok2 and type(specID) == "number" then
				local ok3, t = pcall(CT.GetTraitTreeForSpec, specID)
				if ok3 and type(t) == "number" then treeID = t end
			end
		end
	end
	if treeID == nil and type(TR.GetConfigInfo) == "function" then
		local ok4, info = pcall(TR.GetConfigInfo, configID)
		if ok4 and type(info) == "table" and type(info.treeIDs) == "table"
			and type(info.treeIDs[1]) == "number" then
			treeID = info.treeIDs[1]
		end
	end
	if treeID == nil then return nil, "no talent tree" end
	local ok5, displays = pcall(TR.GetGroupDisplayInfoByTreeID, treeID)
	if not ok5 or type(displays) ~= "table" or #displays == 0 then return nil, "no talent trees listed" end
	local ids, trees = {}, {}
	for _, d in ipairs(displays) do
		if type(d) ~= "table" or type(d.groupID) ~= "number" or type(d.orderIndex) ~= "number" then
			return nil, "a talent tree could not be read"
		end
		ids[#ids + 1] = d.groupID
		trees[#trees + 1] = { groupID = d.groupID, orderIndex = d.orderIndex,
			name = (type(d.displayName) == "string" and d.displayName) or "?" }
	end
	local ok6, groups = pcall(TR.GetGroupCurrencyInfo, configID, ids)
	if not ok6 or type(groups) ~= "table" or #groups == 0 then return nil, "no talent points read" end
	local spentBy = {}
	for _, g in ipairs(groups) do
		if type(g) == "table" and type(g.traitNodeGroupID) == "number" and type(g.currencyInfos) == "table" then
			local c = g.currencyInfos[1]
			if type(c) == "table" and type(c.spent) == "number" then spentBy[g.traitNodeGroupID] = c.spent end
		end
	end
	local any = false
	for _, t in ipairs(trees) do
		-- The client's own header prints 0 for a tree with no currency entry.
		t.spent = spentBy[t.groupID] or 0
		if spentBy[t.groupID] ~= nil then any = true end
	end
	if not any then return nil, "no talent points read" end
	table.sort(trees, function(a, b) return a.orderIndex < b.orderIndex end)
	return trees, nil
end

--- The talent trees as the client reports them, sorted by orderIndex, or nil
--- and why. Read-only; never errors.
function ChestAdvisor.readTalentTrees()
	local ok, trees, why = pcall(readTrees)
	if not ok then return nil, "the talent read failed" end
	return trees, why
end

--- Which registry spec the trees point at: { entry, index, tree, points } or
--- nil and why. Pure: it reads only its arguments and the two tables.
function ChestAdvisor.pickTalentTree(token, trees)
	local map = type(token) == "string" and ChestAdvisor.TALENT_TREES[token] or nil
	if type(map) ~= "table" then return nil, "no talent tree map for this class" end
	if type(trees) ~= "table" or #trees ~= #map then
		return nil, ("expected %d talent trees, read %d"):format(#map, type(trees) == "table" and #trees or 0)
	end
	local best, bestN, tie, total = nil, -1, false, 0
	for i, t in ipairs(trees) do
		local n = type(t) == "table" and t.spent or nil
		if type(n) ~= "number" or n < 0 then return nil, "unreadable talent points" end
		local f = foldTree(t.name)
		if f ~= "" then
			for j, m in ipairs(map) do
				if j ~= i and (f == foldTree(m.name) or f == foldTree(m.alias)) then
					return nil, ("tree %d is %s, expected %s there"):format(i, tostring(t.name), map[i].name)
				end
			end
		end
		total = total + n
		if n > bestN then
			best, bestN, tie = i, n, false
		elseif n == bestN then
			tie = true
		end
	end
	if total == 0 then return nil, "no talent points spent" end
	if tie then return nil, "a tie between talent trees" end
	local entry = ChestAdvisor.lookupSpec(token, map[best].key)
	if not entry then return nil, "no spec entry for " .. map[best].key end
	return { entry = entry, index = best, tree = trees[best].name ~= "?" and trees[best].name or map[best].name,
		points = bestN }, nil
end

local cache = { dirty = true }

--- The Auto pick for this character, kept in memory and re-read when the
--- talents change (or until a read first succeeds). nil and why when Auto picks
--- nothing.
function ChestAdvisor.autoTalentPick(token)
	if cache.dirty or cache.token ~= token then
		local trees, why = ChestAdvisor.readTalentTrees()
		local pick = nil
		if trees ~= nil then
			local ok, p, w = pcall(ChestAdvisor.pickTalentTree, token, trees)
			if ok then pick, why = p, w else why = "the talent pick failed" end
			cache.dirty = false
		end
		cache.pick, cache.why, cache.token = pick, why, token
	end
	return cache.pick, cache.why
end

--- A talent event: re-read, and re-judge only when the pick moved.
function ChestAdvisor._onTalentsChanged(ev)
	local before = cache.pick and cache.pick.entry.key or nil
	cache.dirty = true
	local pick = ChestAdvisor.autoTalentPick(classToken())
	local after = pick and pick.entry.key or nil
	if before == after then return false end
	ChestAdvisor._invalidateJudgements("talents " .. tostring(after or "none") .. " (" .. tostring(ev) .. ")")
	if type(ChestAdvisor.scan) == "function" then pcall(ChestAdvisor.scan) end
	return true
end

--- The role word the Settings row shows beside the tree name. Neutral on
--- purpose; the owner approves the wording.
function ChestAdvisor.autoRoleWord(entry)
	local r = type(entry) == "table" and entry.role or nil
	if r == "HEALER" then return "healer" end
	if r == "TANK" then return "tank" end
	return "damage"
end

--- "Auto (Holy: healer)" when Auto picked a tree, "Auto" otherwise.
function ChestAdvisor.autoRoleText(token)
	local pick = ChestAdvisor.autoTalentPick(token or classToken())
	if not pick then return "Auto" end
	return "Auto (" .. tostring(pick.tree) .. ": " .. ChestAdvisor.autoRoleWord(pick.entry) .. ")"
end

--- (fk/gearfor-auto-label) The Gear-for Auto label: "Auto (Holy)" when Auto
--- picked a talent tree, plain "Auto" otherwise. One wording for the Pack
--- Settings button and `/up spec`. The words are a placeholder; the owner
--- approves the wording.
function ChestAdvisor.autoGearForText(token)
	local pick = ChestAdvisor.autoTalentPick(token or classToken())
	if not pick then return "Auto" end
	return "Auto (" .. tostring(pick.tree) .. ")"
end

--- `/ts talents` (and the tail of `/up diag`): what the client reports and what
--- Auto made of it. A FRESH read, and read-only: nothing is stored or re-judged.
function ChestAdvisor.talentsReport()
	local token = classToken()
	local lines = { "Touchstone talents (read-only):" }
	local trees, why = ChestAdvisor.readTalentTrees()
	if trees then
		for i, t in ipairs(trees) do
			lines[#lines + 1] = ("  tree %d: %s, orderIndex %s, %s points spent"):format(
				i, tostring(t.name), tostring(t.orderIndex), tostring(t.spent))
		end
	else
		lines[#lines + 1] = "  no talent trees read (" .. tostring(why) .. ")"
	end
	local pick
	if trees then
		local ok, p, w = pcall(ChestAdvisor.pickTalentTree, token, trees)
		if ok then pick, why = p, w else why = "the talent pick failed" end
	end
	if pick then
		lines[#lines + 1] = ("  Auto picked: %s (%s), gear for %s"):format(
			tostring(pick.tree), ChestAdvisor.autoRoleWord(pick.entry), tostring(pick.entry.name))
	else
		lines[#lines + 1] = "  Auto picked: nothing (" .. tostring(why) .. "); Touchstone works as before"
	end
	local role = playerRole(token)
	if role == "melee" or role == "spell" then
		-- (fk/touchstone-data-refresh) the Settings Role row is gone; the
		-- recorded /up role is named under Gear for. Placeholder words.
		lines[#lines + 1] = "  Recorded /up role: " .. (role == "melee" and "Melee" or "Spell")
			.. " (overrides Auto; Settings names it under Gear for)"
	else
		lines[#lines + 1] = "  Recorded /up role: none (Gear for decides)"
	end
	local chosen = ChestAdvisor.gearForKey()
	local entry = chosen and ChestAdvisor.lookupSpec(token, chosen) or nil
	if entry then
		lines[#lines + 1] = "  Gear for: " .. tostring(entry.name) .. " (chosen; overrides Auto)"
	end
	return table.concat(lines, "\n")
end
end

local function orderWordAgreesWithRecorded(orderWord, recorded)
	if orderWord == recorded then return true end
	if recorded == "melee" and orderWord == "tank" then return true end
	if recorded == "spell" and orderWord == "healer" then return true end
	return false
end

local function buildSpec()
	local token = classToken()
	local si    = readSpecIdentity()
	local level = playerLevel()
	-- A valid per-character gearFor override wins over talents and over
	-- /up role: it sets the weight profile, the folded order word, and the
	-- client-role literal the gates use, consistently.
	local chosen = ChestAdvisor.gearForKey()
	local entry = chosen and ChestAdvisor.lookupSpec(token, chosen) or nil
	if entry then
		local order = (Verdict and Verdict.classRoleOrder)
			and Verdict.classRoleOrder(token, entry.orderWord) or nil
		-- (fk/talent-auto-role, owner test of 5e9ec81) a Gear-for pick that
		-- AGREES with the talent tree (Gear-for Holy on a Holy-talented paladin)
		-- is still the talents naming the spec: the tree counts. One that
		-- disagrees (Gear-for Holy on Retribution talents) does not.
		local agreeing = ChestAdvisor.autoTalentPick(token)
		local chosenTree = (agreeing and (agreeing.entry == entry
			or (agreeing.entry.name == entry.name and agreeing.entry.weightsKey == entry.weightsKey)))
			and agreeing.tree or nil
		return {
			order = order,
			role = entry.orderWord,
			class = token,
			level = level,
			clientRole = entry.role,
			name = entry.name,
			classDisplay = classDisplayName(),
			weightsKey = entry.weightsKey,
			profileSource = "chosen",
			profileLabel = entry.name,
			-- Card t_58762500: the SAME field the talent path below carries and
			-- the arbitration reads. `Arbitration.judge` treats an absent context
			-- as Leveling (its own default), so a chosen spec without it priced
			-- every pair for the wrong situation — a field lost at a seam, which
			-- is the defect upstream's A4 fixed one layer down (cmpSpec).
			context = contextWord(),
			-- Card t_794d4051 (S2): the tank posture the Tank authority reads
			-- (the posture gate's setting; Models/TankAuthority.lua).
			tankPosture = postureWord(),
			-- The player's recorded `/up role` word (Settings > Role), carried
			-- beside the chosen spec it does not override: the healer weapon
			-- seam (Verdict.healingContext) treats a recorded "melee" as a
			-- melee-leaning setup and keeps weapon DPS and procs in play.
			-- Read-only here; nothing new is stored.
			recordedRole = playerRole(token),
			-- set only when the talent tree names this same spec (see above)
			talentTree = chosenTree,
		}
	end
	-- Auto: when the player has not recorded `/up role`, match the
	-- talent name onto a registry entry so Arms vs Fury (and the
	-- other split specs) are not guessed from the client role alone.
	-- A recorded `/up role` still wins over the talent name, the way
	-- it did before the picker existed.
	local recorded = playerRole(token)
	-- (fk/talent-auto-role) the talent points, when the client's spec read has
	-- no real spec to offer (the Forever client never does). A recorded role
	-- that agrees with the tree takes the tree's spec too; see the block above.
	local auto = ChestAdvisor.autoTalentPick(token)
	local agrees = recorded ~= nil and auto ~= nil and orderWordAgreesWithRecorded(auto.entry.orderWord, recorded)
	if recorded == nil or agrees then
		local talent = (not agrees) and ChestAdvisor.specFromTalents(token, si and si.name, si and si.role) or nil
		local fromTree = nil
		if talent == nil and auto ~= nil then talent, fromTree = auto.entry, auto.tree end
		if talent then
			local torder = (Verdict and Verdict.classRoleOrder)
				and Verdict.classRoleOrder(token, talent.orderWord) or nil
			return {
				order = torder,
				role = talent.orderWord,
				class = token,
				level = level,
				clientRole = talent.role,
				name = talent.name,
				classDisplay = classDisplayName(),
				weightsKey = talent.weightsKey,
				profileSource = "talents",
				profileLabel = talent.name,
				-- (fk/healer-weapon-verdict, Review round 1) the situation this
				-- spec is for. The chosen path and the fallback below already
				-- carry it; without it the model read every talents-path pair
				-- as Leveling whatever the Context switch said.
				context = contextWord(),
				-- Card t_794d4051 (S2): the tank posture (Tank authority).
				tankPosture = postureWord(),
				-- No role is recorded on this path, or one that agrees with the tree.
				recordedRole = recorded,
				-- (fk/talent-auto-role) set ONLY when the talent tree pick named
				-- this spec; Verdict.specNamesHealer reads nothing else.
				talentTree = fromTree,
			}
		end
	end
	local role  = resolvedRole(token, si)
	local order = (Verdict and Verdict.classRoleOrder) and Verdict.classRoleOrder(token, role) or nil
	-- A hybrid without a resolved role is not "acting as its class token":
	-- the display label must say the role is missing, not invent one.
	local label = role
	if label == nil and token and not isHybridWithoutRole(token) then
		label = token
	end
	-- clientRole is the client's own literal, passed through for the WEIGHT
	-- lookup only (Verdict.profileFor): it is what lets a Protection paladin
	-- reach a Prot weight table at all, since `role` above is the FOLDED word
	-- ("spell") that the order needs. Nothing else reads this field, and it is
	-- nil wherever the client does not offer the read — which the weights layer
	-- treats as "no literal", never as a default.
	--
	-- profileSource is "talents" on the Auto path so the tooltip / Upgrades
	-- tab can say so; callers that build a spec table by hand leave it unset
	-- and keep the existing "[Retribution]" wording.
	--
	-- `name` and `classDisplay` (card t_1677cd39) are the spec identity the
	-- weapon path needs to ask a SPEC-specific question at all (a rogue's
	-- Assassination is a dagger spec; its Combat build is not, and the triple
	-- above cannot tell them apart). They are the SAME two fields
	-- readOffHandSpec has handed the off-hand gate since t_548f0341 — the spec
	-- name as the client localized it, and the class's own display name, which
	-- is what Verdict.substantiated compares it against so a class-as-spec read
	-- (a level-22 "name=Paladin") never resolves a spec policy. Additive: no
	-- existing reader looks at either key.
	--
	-- `context` (card t_1c9d5a17) is the situation this spec was built FOR —
	-- "leveling" | "dungeon" | "raid", never nil. It rides on the spec so a
	-- verdict can name the context it assumed instead of the arbitration layer
	-- having to remember one beside the spec. No comparator reads it yet (C5).
	return { order = order, role = label, class = token, level = level,
	         clientRole = (si and si.role) or nil,
	         name = (si and si.name) or nil,
	         classDisplay = classDisplayName(),
	         profileSource = "talents",
	         context = contextWord(),
	         -- Card t_794d4051 (S2): the tank posture (Tank authority).
	         tankPosture = postureWord(),
	         -- the recorded `/up role` word, read only (healer weapon seam)
	         recordedRole = playerRole(token) }
end

ChestAdvisor.buildSpec = buildSpec
ChestAdvisor.readOffHandSpec = readOffHandSpec

--- Card t_ee6dec52 (GearAPI.GetSpec): the spec identity the verdicts were
--- judged for, as a COPY. Defined here, after buildSpec, because it calls the
--- local function — a `_spec` declared above buildSpec would resolve the name
--- as a global and always answer nil.
---
--- `setup` is absent on purpose: this addon has no gear setups (custom setups
--- are Slice 3 and are parked), so GetSpec reports nil rather than inventing an
--- identity the engine never used.
ChestAdvisor._spec = function()
	local ok, spec = pcall(buildSpec)
	if not ok or type(spec) ~= "table" then return nil end
	return {
		class = spec.class,
		role = spec.role,
		level = spec.level,
		setup = nil,
		clientRole = spec.clientRole,
	}
end

--- S4 (card t_d7cf1998, D15): the weights line the Upgrades panel prints.
--- Defined after buildSpec for the same local-order reason as `_spec` above.
--- Always a string, never nil, never errors.
ChestAdvisor.weightsLine = function()
	local ctx = "leveling"
	do
		local okC, c = pcall(contextWord)
		if okC and type(c) == "string" and c ~= "" then ctx = c end
	end
	local DOT = "\194\183"
	local fallback = "Weights: priority ladder " .. DOT .. " " .. ctx
	local okS, spec = pcall(buildSpec)
	if not okS or type(spec) ~= "table" then return fallback end
	local V = Verdict
	local TA = type(V) == "table" and V.tankAuthority or nil
	local w = nil
	if type(TA) == "table" and type(TA.weightsFor) == "function" then
		local okW, res = pcall(TA.weightsFor, spec)
		if okW and type(res) == "table" then w = res end
	end
	if w == nil then
		-- S3 (card t_9698ee5d): a Holy paladin is measured by the Healer
		-- authority. Its weightsFor answers `posture = false` — a healer has
		-- no posture, so the line carries no posture clause.
		local HA = type(V) == "table" and V.healerAuthority or nil
		if type(HA) == "table" and type(HA.weightsFor) == "function" then
			local okW, res = pcall(HA.weightsFor, spec)
			if okW and type(res) == "table" then w = res end
		end
	end
	if w == nil then
		-- S3 caster (card t_57da37c2): a caster DPS profile is measured by the
		-- Caster authority. Its weightsFor answers `posture = false` — a caster
		-- has no posture, so the line carries no posture clause.
		local CA = type(V) == "table" and V.casterAuthority or nil
		if type(CA) == "table" and type(CA.weightsFor) == "function" then
			local okW, res = pcall(CA.weightsFor, spec)
			if okW and type(res) == "table" then w = res end
		end
	end
	if w == nil then
		-- S3 physical (card t_7e97b703): the 11 physical DPS profiles are
		-- measured by the Physical authority. Its weightsFor answers
		-- `posture = false` — a physical DPS has no posture, so the line
		-- carries no posture clause.
		local PY = type(V) == "table" and V.physicalAuthority or nil
		if type(PY) == "table" and type(PY.weightsFor) == "function" then
			local okW, res = pcall(PY.weightsFor, spec)
			if okW and type(res) == "table" then w = res end
		end
	end
	if w == nil or type(w.bracket) ~= "string" or w.bracket == "" then
		return fallback
	end
	local line = "Weights: level " .. w.bracket .. " " .. DOT .. " " .. ctx
	if w.posture == false then return line end
	local entry = POSTURE_BY_WORD[postureWord()]
	local label = type(entry) == "table" and entry.label or "Balanced"
	return line .. " " .. DOT .. " posture " .. label
end

-- ---- Tooltip surface (card t_ed71a583) ---------------------------------------
--
-- WHY THIS EXISTS. The addon computes a verdict and a reason for every in-scope
-- item, but before this card the reason reached the player only through `/up
-- diag` or through the addon's OWN scan tip — and the scan tip is suppressed
-- whenever the client's GameTooltip owns the hovered button, which is every bag
-- hover (anchorMarker's installOnEnter). So the player got an arrow with no
-- explanation, or silence. This block puts the verdict AND the read numbers on
-- the item tooltip the player is already looking at.
--
-- THE API PAIR, in the order the reference addon ships it on this client
-- (ForeverGear/Tooltip.lua:596-605 — the proof this pair exists here, rather
-- than a guess): the modern structured hook first, the OnTooltipSetItem
-- HookScript as the fallback for "unexpected API changes during beta". Same
-- order, same two calls.
--
-- APPEND ONLY (the card's explicit constraint, from ForeverGear 1.3.4's own
-- release note: "Removed forced tooltip Show() calls ... no longer forces a
-- tooltip refresh that could remove or overwrite data added by other addons").
-- Nothing below calls Show(), SetOwner(), ClearLines() or SetHyperlink() on the
-- client's tooltip: a second tooltip addon may own the frame, and forcing it
-- would break that addon. Our lines are AddLine'd onto whatever is there.
--
-- NO WEIGHT, NO ESTIMATE. Every number printed comes from the client's own
-- tooltip strings, parsed by Verdict's own parser and subtracted from the other
-- side's own number (Verdict.statTable / Verdict.statDeltas / Verdict.deltaText,
-- additive helpers in Verdict.lua — no second parser lives here). The reason
-- text is the row's own stored reason, inherited rather than re-derived.

-- Fold (MightiePack, t_c2e67619): the addon's own name is not
-- written into the player's tooltip. The verdict word leads the
-- line. Every rendered surface reads this one constant, so they all
-- lose the name together. The duplicate guard below needs a marker
-- of its own now — see ca.tooltip-duplicate-guard.
local TOOLTIP_PREFIX = ""
-- One Ledger (audit C2): the upgrade line is the palette's upgrade colour, the
-- same green the arrow's glow and the ledger draw (was a pure |cff00ff00).
local TOOLTIP_GREEN  = ChestAdvisor._verdictCode("upgrade")
local TOOLTIP_GREY   = "|cff9d9d9d"
-- Card t_89440dfa: the trade-off line's own colour — amber, matching the chip
-- the bag button draws (TRADEOFF_R/G/B above), so the tooltip's answer and the
-- mark's colour agree. NOT green: the arrow's green means "upgrade". One Ledger
-- (audit C2): the palette's trade-off colour (was |cffffa616).
local TOOLTIP_AMBER  = ChestAdvisor._verdictCode("tradeoff")
local TOOLTIP_RESET  = "|r"
local TOOLTIP_DELTA_MAX = 4

-- ---- U2/b + U2/d (card t_cf2ad83c): the tooltip's words and detail -----------
--
-- GROUPED INTO ONE TABLE ON PURPOSE. Lua 5.1 caps a chunk at 200 top-level locals
-- and this module sits right under it, so a new top-level local is a scarce
-- resource; a dozen of them is not available. Everything the tooltip's rendering
-- needs lives here.
--
-- PLAYER WORDS (U2/b). The internal verdict tokens are NOT player words: the
-- tooltip rendered "NOT_UPGRADE — …" and "UNKNOWN — …" verbatim, and the hover
-- rendered "Touchstone: NOT_UPGRADE (this chest)". The tokens THEMSELVES do not
-- change — they are the comparator's contract (Verdict.evaluate's return, the
-- row's own `verdict` field, the marker's switch) and every consumer keeps
-- reading them. Only the RENDERED word changes, and it changes in ONE place so
-- the item tooltip and the bag/quest hover can never drift apart.
--
-- The vocabulary is closed: the comparator emits exactly four tokens — UPGRADE,
-- NOT_UPGRADE, UNKNOWN and TRADE_OFF (= Verdict.TRADE_OFF). Each is mapped;
-- anything else (a future fifth token, a malformed row) falls through to the
-- token itself rather than being mislabelled as a friendly word it is not.
--
-- THE DETAIL SETTING (U2/d):
--   Full      — headline + the muted detail line (the read arithmetic).
--   Compact   — the headline always; the detail only while Shift is held. (The
--               headline is NEVER gated on Shift: a Compact mode that hides the
--               answer itself would be a different, worse feature.)
--   Upgrades  — no line at all for a not-upgrade or a can't-judge row. A
--               trade-off and a verified upgrade keep their line: the card's own
--               parenthetical names exactly two suppressed classes.
-- Default FULL, so nothing is lost by accident, and a missing key never reads as
-- Compact.
local TOOLTIP_UI = {
	words = {
		UPGRADE     = "Upgrade",
		NOT_UPGRADE = "Not an upgrade",
		UNKNOWN     = "Can't judge",
		-- Blocked is its own verdict kind (Jeremy, Dec 5, 2026): an
		-- off-hand item the equipped two-hander makes unusable is not
		-- a "can't judge" — nothing is missing, the slot is closed.
		-- The bag walk records the kind where the off-hand gate's G0
		-- decline lands (offHandGateVerdict below).
		BLOCKED     = "Blocked",
	},
	detailDefault = "full",
	details = { full = true, compact = true, upgrades = true },
}
TOOLTIP_UI.words[TRADE_OFF_VERDICT] = "Not an upgrade"

function TOOLTIP_UI.word(v)
	if type(v) ~= "string" then return "Can't judge" end
	return TOOLTIP_UI.words[v] or v
end

function TOOLTIP_UI.detail()
	local t = ChestAdvisorDB and ChestAdvisorDB.tooltip
	local d = type(t) == "table" and t.detail or nil
	if type(d) == "string" then d = d:lower() end
	if TOOLTIP_UI.details[d] then return d end
	return TOOLTIP_UI.detailDefault
end

-- Shift, probed — absent on a client that does not expose it, and a missing probe
-- reads as "not held" (the conservative answer: it only ever ADDS the detail line
-- back, never removes the headline).
function TOOLTIP_UI.shiftHeld()
	return type(IsShiftKeyDown) == "function" and IsShiftKeyDown() == true
end

-- ---- SHORT BY DEFAULT, FULL ON SHIFT (fk/tooltip-shift-details) ------------
--
-- The owner's ask (Nov 26, after testing ca8804f): a verdict's long DISCLOSURE —
-- the engine's "(judged, with …)" clause, the healer model's paragraph and its
-- confidence, an "output not judged" decline — reads as a wall under the
-- headline. (B7, Nov 30: the decline clause has since left this folded class —
-- it is the plain-language "why not" the tooltip exists to give, so it prints
-- by default outside Compact; what still folds is the disclosure proper.) His follow-up: "the less info for the tooltip the better". By
-- default the tooltip now shows the HEADLINE plus one small grey marker,
-- "(Shift: details)", and only when Shift would show more; the full current
-- text is shown, unchanged, while Shift is held. "low confidence" is part of
-- that full text (the paragraph's "(confidence low: …)" and the Details line),
-- so it moved behind Shift with the rest.
--
-- How this sits with the Tooltip detail setting (Full / Compact / Upgrades
-- only): that setting is about the READ ARITHMETIC (the "+34 Healing, -1 Int"
-- numbers line) and is untouched — Full still always shows the numbers,
-- Compact still shows them on Shift, Upgrades only still drops the two
-- non-answers. The disclosure is a different class of detail, like the healer
-- model's margin/band line, which was already behind Shift in EVERY mode; it
-- now follows the same rule. Nothing is stored; no setting is added.
--
-- The marker's wording is deliberately plain and is the owner's to approve:
-- SHIFT_HINT is the only new phrase.
TOOLTIP_UI.SHIFT_HINT = "Shift: details"

-- The marker as it is drawn: a space, then grey "(Shift: details)". It is the
-- last thing on its line; the renderer closes every line with the reset.
function TOOLTIP_UI.shiftHint()
	return " " .. TOOLTIP_GREY .. "(" .. TOOLTIP_UI.SHIFT_HINT .. ")"
end

-- A disclosure tail (" (judged, with …)", a decline clause, or both) as the
-- tooltip shows it: whole while Shift is held, folded to the marker otherwise.
-- "" stays "" — a row with nothing to disclose is byte-identical.
function TOOLTIP_UI.foldTail(tail)
	if type(tail) ~= "string" or tail == "" then return "" end
	if TOOLTIP_UI.shiftHeld() then return tail end
	return TOOLTIP_UI.shiftHint()
end

-- Shift pressed or released while one of OUR item tooltips is up: ask the
-- client to rebuild it on its next update, so the short and full forms swap
-- without moving the mouse. Bag and merchant buttons already re-set their
-- tooltip every TOOLTIP_UPDATE_TIME through the owner's UpdateTooltip
-- (GameTooltip_OnUpdate); this covers tooltips whose owner does not, through the
-- client's own RefreshDataNextUpdate (Blizzard_GameTooltip GameTooltip.lua:973 on
-- 1.60.1.70205). Returns true when a refresh was asked for. Any other key, a
-- hidden tooltip, a tooltip without our line, or a client without the method:
-- nothing happens.
function TOOLTIP_UI.onModifierChanged(key, tip)
	if key ~= "LSHIFT" and key ~= "RSHIFT" then return false end
	tip = tip or rawget(_G, "GameTooltip")
	if type(tip) ~= "table" then return false end
	local okShown, shown = pcall(function() return tip:IsShown() end)
	if not okShown or shown ~= true then return false end
	if type(tip.GetPrimaryTooltipData) ~= "function"
		or type(tip.RefreshDataNextUpdate) ~= "function" then
		return false
	end
	local okData, data = pcall(tip.GetPrimaryTooltipData, tip)
	if not okData or type(data) ~= "table" or type(data.lines) ~= "table" then return false end
	local ours = false
	for i = 1, #data.lines do
		local ld = data.lines[i]
		if type(ld) == "table" and ld[TOOLTIP_UI.LINE_MARK] then ours = true; break end
	end
	if not ours then return false end
	return (pcall(tip.RefreshDataNextUpdate, tip))
end

-- Does this row deserve a line under the "Upgrades" setting? Only the two
-- non-answers are suppressed (the card's "no line on not-upgrades / can't-judge").
function TOOLTIP_UI.worthALine(row)
	if type(row) ~= "table" then return false end
	return row.verdict == "UPGRADE"
end

-- ---- STEP 3 C7 (card t_8e171c28): THE ARBITRATED SURFACE ---------------------
--
-- WHAT CHANGES. A trade-off pair the model could judge is no longer worded as
-- "Trade-off"; it is answered. Three states, one vocabulary, all of it read off
-- the row's own `arbitration` table (Verdict.arbitrate's detail — the model's
-- answer, never a second decision):
--
--   UPGRADE      "Upgrade"        — the green line and the green arrow (the arrow
--                                   is the token's, not this renderer's)
--   NOT_UPGRADE  "Not an upgrade" — grey, no mark
--   SIDEGRADE    "Sidegrade"      — amber, the chip; the model's word for "inside
--                                   the band", which is NOT the ordinal
--                                   "Trade-off" (that word survives for the pairs
--                                   no model can judge, §7's last row)
--
-- WHAT EACH LINE IS. One verdict line (the word + the context + the single
-- driving term), one reason line (the model's own sentence, verbatim — it is
-- the engine's prose and no renderer may re-spell it), and, for a Sidegrade
-- only, a survival line. The numbers (margin, band, context, confidence) are
-- behind the modifier key in EVERY toolbar mode, including Full: the card asks
-- for them behind Shift, and a raw percentage is not a headline.
--
-- WHY SURVIVAL ONLY SPEAKS ON A SIDEGRADE (§4.4). Survival is a separate axis
-- and never overrides a decisive throughput answer — a pair the model already
-- decided is not re-decided by hit points. When throughput is a wash the
-- survival line MAY decide, and the ENGINE (Verdict.arbitrate) has already
-- applied that rule: `arb.survivalVerdict` is "candidate", "equipped" or nil,
-- and the reason line was rewritten to match before it reached this renderer.
-- This renderer only prints it.
--- The tie-break payload carried by a row (either top-level or under judgement).
function TOOLTIP_UI.tieBreakOf(row)
	if type(row) ~= "table" then return nil end
	if type(row.tieBreak) == "table" then return row.tieBreak end
	if type(row.judgement) == "table" and type(row.judgement.tieBreak) == "table" then
		return row.judgement.tieBreak
	end
	return nil
end

--- The player word for a ROW: the one words table (S4 retires the
--- arbitration override — a SIDEGRADE reads "Not an upgrade").
--- About-even tie-broken rows read "About even" while keeping verdict == "NOT_UPGRADE".
function TOOLTIP_UI.wordFor(row)
	if type(row) == "table" and row.verdict == "NOT_UPGRADE"
		and TOOLTIP_UI.tieBreakOf(row) ~= nil then
		return "About even"
	end
	return TOOLTIP_UI.word(type(row) == "table" and row.verdict or row)
end

--- The player word for a STORED disagreement-log entry (card t_baea7949). A log
--- entry keeps the verdict token and, since that card, the arbitration's own
--- state (`arbState`), so the word is asked of `wordFor` -- the one helper the
--- window row and the tooltip headline read -- rather than of the
--- pre-arbitration token map. An entry written before `arbState` existed has no
--- field and renders the token's word, which is what that entry recorded: the
--- log is never guessed back into a judgement it did not make.
function TOOLTIP_UI.entryWord(entry)
	if type(entry) ~= "table" then return TOOLTIP_UI.word(entry) end
	local row = { verdict = entry.verdict }
	if type(entry.arbState) == "string" then
		row.arbitration = { state = entry.arbState }
	end
	return TOOLTIP_UI.wordFor(row)
end

--- The situation, in player words, from the model's own context table. Never a
--- second label table: Arbitration.CONTEXTS is where a context is named, and a
--- copy here could name a context the model does not price.
function TOOLTIP_UI.contextLabel(key)
	local A = type(Arbitration) == "table" and Arbitration or nil
	local ctx = type(A) == "table" and type(A.CONTEXTS) == "table" and A.CONTEXTS[key] or nil
	local label = type(ctx) == "table" and ctx.label or nil
	if type(label) ~= "string" or label == "" then return tostring(key or "this situation") end
	-- The model's own phrasing ("Dungeon healing: ..."), so the headline and the
	-- reason line name the situation the same way.
	return label:lower() .. " healing"
end

--- The single driving term, in player words (§7's "decided by" discipline).
--- `driving` is the model's measurement (the largest of the three log terms), so
--- this table only translates — it never decides which term it was.
function TOOLTIP_UI.drivingPhrase(driving)
	if driving == "healing" then return "the healing per cast" end
	if driving == "crit" then return "the crit chance it carries" end
	if driving == "mana" then return "the mana pool" end
	if driving == "clock" then return "the cast count the clock allows" end
	return "its own margin"
end

--- One percentage, one decimal, signed where a sign is meaningful. No thousands
--- separator games: a band is a small number and a margin is smaller.
function TOOLTIP_UI.pct(v)
	local n = tonumber(v)
	if n == nil then return nil end
	if n ~= n then return nil end
	local text = ("%.1f"):format(n * 100)
	return text
end

--- The numbers, behind the modifier key: margin, band, context, confidence.
function TOOLTIP_UI.detailLine(arb)
	local margin = TOOLTIP_UI.pct(arb.margin)
	local band = TOOLTIP_UI.pct(arb.band)
	local parts = {}
	if margin ~= nil then parts[#parts + 1] = "margin " .. margin .. " %" end
	if band ~= nil then parts[#parts + 1] = "band ±" .. band .. " %" end
	parts[#parts + 1] = TOOLTIP_UI.contextLabel(arb.context)
	parts[#parts + 1] = "confidence " .. tostring(arb.confidence or "low")
	local line = "Details: " .. table.concat(parts, ", ")
	-- The confidence REASON rides with the word, because "low" alone tells the
	-- player nothing about which reading is thin (the model states it).
	if arb.confidence == "low" and type(arb.lowWhy) == "table" and #arb.lowWhy > 0 then
		line = line .. " (" .. table.concat(arb.lowWhy, "; ") .. ")"
	end
	return line
end

--- The survival line — its own line, SIDEGRADE only (§4.4). Numbers in player
--- units: hit points and the change in damage taken. A tie says so in the
--- model's own words rather than inventing a winner.
function TOOLTIP_UI.survivalLine(arb)
	if type(arb) ~= "table" or arb.state ~= "SIDEGRADE" then return nil end
	local s = type(arb.survival) == "table" and arb.survival or nil
	if s == nil then return nil end
	local hp = tonumber(s.dHP)
	local mit = tonumber(s.dMitigation)
	if hp == nil and mit == nil then return nil end
	local parts = {}
	if hp ~= nil and hp ~= 0 then
		local n = ("%.0f"):format(math.abs(hp))
		parts[#parts + 1] = (hp > 0 and "+" or "-") .. n .. " health"
	end
	if mit ~= nil and mit ~= 0 then
		local n = ("%.1f"):format(math.abs(mit) * 100)
		parts[#parts + 1] = n .. " % " .. (mit > 0 and "less" or "more") .. " damage taken"
	end
	local text = "Survival: "
	if #parts == 0 then
		-- S4 fix (card t_06d60235): equal health and mitigation reads one
		-- plain sentence — the retired phrase stays off every rendered
		-- surface (S4-AC2).
		if arb.survivalVerdict == "candidate" then
			return text .. "health and damage taken are equal — the hovered item keeps you standing."
		elseif arb.survivalVerdict == "equipped" then
			return text .. "health and damage taken are equal — the equipped item keeps you standing."
		end
		return text .. "health and damage taken are a wash either way."
	end
	text = text .. table.concat(parts, ", ")
	if arb.survivalVerdict == "candidate" then
		text = text .. " — the hovered item keeps you standing."
	elseif arb.survivalVerdict == "equipped" then
		text = text .. " — the equipped item keeps you standing."
	else
		text = text .. " — a wash either way."
	end
	return text
end

--- Every line an ARBITRATED row renders: verdict, reason, [survival], [numbers].
--- `note` is the partial-read disclosure, which rides the REASON line here (it is
--- a fact about the read, and the lines after it are numbers).
function TOOLTIP_UI.arbitratedLines(row, showDetail, note)
	local arb = type(row) == "table" and row.arbitration or nil
	-- A2 (card t_ce1c4a4f): the renderer REFUSES to speak without a real state.
	-- It used to default the word to SIDEGRADE before testing anything, so a
	-- table that was not an arbitration printed "Sidegrade — …" and the headline
	-- contradicted the window's own word for the same row. A row that is not
	-- arbitrated now falls through to the ordinal branches, and no code path can
	-- print "Sidegrade" that did not read a SIDEGRADE state.
	if type(arb) ~= "table" or type(arb.state) ~= "string" then return nil end
	local out = {}
	local word, esc, colour
	if arb.state == "UPGRADE" then
		word, esc, colour = TOOLTIP_UI.words.UPGRADE, TOOLTIP_GREEN, "green"
	elseif arb.state == "NOT_UPGRADE" then
		word, esc, colour = TOOLTIP_UI.words.NOT_UPGRADE, TOOLTIP_GREY, "grey"
	elseif arb.state == "SIDEGRADE" then
		word, esc, colour = TOOLTIP_UI.words.NOT_UPGRADE, TOOLTIP_GREY, "grey"
	else
		-- A state this renderer has no word for is not an arbitration it can
		-- speak: answer nil and let the caller fall through. Never invent one.
		return nil
	end
	local head = TOOLTIP_PREFIX .. word .. " — " .. TOOLTIP_UI.contextLabel(arb.context)
	if arb.state == "SIDEGRADE" then
		head = head .. ", too close to call on output"
	else
		head = head .. ", decided by " .. TOOLTIP_UI.drivingPhrase(arb.driving)
	end
	out[1] = { text = esc .. head, colour = colour }
	-- Shift up: the headline alone, with the marker (the model's paragraph is
	-- always there to show). The partial-read note, a fact about the read, rides
	-- the headline then, since it is the only line. Shift held: every line below,
	-- exactly as before this change.
	if not TOOLTIP_UI.shiftHeld() then
		out[1].text = out[1].text .. TOOLTIP_UI.shiftHint() .. (type(note) == "string" and note or "")
		return out
	end
	local reason = type(row.reason) == "string" and row.reason or "no reason recorded"
	out[2] = { text = TOOLTIP_GREY .. reason .. (type(note) == "string" and note or ""),
		colour = "grey" }
	local surv = TOOLTIP_UI.survivalLine(arb)
	if surv ~= nil then out[#out + 1] = { text = TOOLTIP_GREY .. surv, colour = "grey" } end
	if showDetail then
		out[#out + 1] = { text = TOOLTIP_GREY .. TOOLTIP_UI.detailLine(arb), colour = "grey" }
	end
	return out
end

-- ---- A8 (card t_eff0caec): the decline, in the player's words -----------------
--
-- A pair the model TURNED AWAY is not a silence, and must not read like one: from
-- the player's seat, "the model declined and said nothing" is indistinguishable
-- from "the wire is dead". The refusal ladder in Arbitration.lua says which
-- judgement could not happen and why, and it hands a stable CAUSE KEY up beside its
-- sentence (Arbitration.why). This is the ONE place a key becomes player words.
--
-- MAPPED BY KEY, NEVER BY SENTENCE. A refusal reworded upstream must keep its clause
-- on screen; a map keyed on English substrings would silently blank it, which is the
-- same defect class as a tooltip that defaults to a word it did not judge. A key this
-- table does not know falls back to the plain clause below, so a cause added upstream
-- costs a wording, not a hole.
--
-- WHAT IT NEVER SAYS: "unavailable", "error", "failed", "model". The player reads
-- what did not get judged, and — where it is actionable — what to do about it.
local DECLINE_MANA = "output not judged: the client did not give your mana numbers"
-- THE SAME FAMILY, ONE STATE APART (card t_d1685fd1). `no_totals` is not a refusal:
-- it is the numbers not being in hand YET. The client hands these readings over OUT
-- OF COMBAT only (the totals snapshot's rule 1 — on the restricted map every one of
-- them comes back secret in combat, and the scan itself is deferred until the fight
-- ends), so before that read has happened the ladder has nothing to price a pair
-- with, and the reading arrives by itself. "The client did not give your mana
-- numbers" reads as a broken addon for a state that clears — and it is the state a
-- first hover after logging in lands in most often. This clause says which state it
-- is and what produces the reading, in the same voice as the spell and spirit ones.
local DECLINE_MANA_YET = "output not judged: no mana reading yet — it is read out of combat"
local DECLINE_SPELL = "output not judged: no spell reading for this character"
local DECLINE_SPIRIT = "output not judged: no spirit reading for this character"
local DECLINE_ROLE = "output not judged: no role chosen — /up role <melee|spell>"
local DECLINE_NOTHING = "output moves nothing either way"
local DECLINE_DEFAULT = "output not judged: the numbers do not price this trade"
-- B4 (Wonder audit Part B): three causes used to fall through to the
-- DEFAULT above, which misdescribes at least two of them. Each is keyed
-- here with what the ladder actually said (Arbitration's own table):
-- moves_unpriced moves a word the model does not price; not_healer_pair
-- moves only survival words, so no healing changes; no_output resolved
-- and produced no positive output.
local DECLINE_UNPRICED = "output not judged: this pair moves a stat the numbers don't price"
local DECLINE_NOT_HEALER = "output not judged: nothing here changes your healing"
local DECLINE_NO_OUTPUT = "output not judged: the numbers came out at zero for this pair"
local DECLINE_CLAUSE = {
	-- not in hand yet: the read is taken out of combat, so this state clears by
	-- itself (card t_d1685fd1)
	no_totals = DECLINE_MANA_YET,
	-- ...and these three are the client's ANSWER about those numbers, not an
	-- absence of one: each is permanent until something changes
	secret_totals = DECLINE_MANA,
	incomplete_totals = DECLINE_MANA,
	pool_not_positive = DECLINE_MANA,
	-- no reading of the representative spell to price the pair with
	no_spell = DECLINE_SPELL,
	no_spell_cost = DECLINE_SPELL,
	no_spell_cast_time = DECLINE_SPELL,
	no_spell_measurement = DECLINE_SPELL,
	no_spell_base = DECLINE_SPELL,
	-- the Spirit this pair moves enters the model through a regen slope nobody measured
	spirit_slope_unmeasured = DECLINE_SPIRIT,
	-- a choice only the player can make
	no_role = DECLINE_ROLE,
	-- the trade itself is not one there is anything to say about
	moves_nothing = DECLINE_NOTHING,
	-- B4: the three the fallback used to misdescribe
	moves_unpriced = DECLINE_UNPRICED,
	not_healer_pair = DECLINE_NOT_HEALER,
	no_output = DECLINE_NO_OUTPUT,
}

--- The clause for a DECLINED row, in player words, or "" for every other row.
---
--- Empty is the default on purpose. Only a pair that REACHED the gate and was turned
--- away carries `arbitration.declined` (Verdict.lua's seam): a clear upgrade, a clear
--- downgrade, a pair the ordinary comparator settled, and a row with no arbitration at
--- all must stay byte-identical to what they showed before this card. The leading
--- space belongs to the clause, exactly like the engine's own disclosure clause, so an
--- empty answer leaves the line untouched.
function TOOLTIP_UI.declineClause(row)
	local arb = type(row) == "table" and row.arbitration or nil
	if type(arb) ~= "table" or arb.declined ~= true then return "" end
	local cause = arb.cause
	local clause = type(cause) == "string" and DECLINE_CLAUSE[cause] or nil
	return " (" .. (clause or DECLINE_DEFAULT) .. ")"
end

--- The surface's READ-ONLY handle (card t_8e171c28). The item tooltip, both
--- mark hovers and every harness answer from THIS table, so publishing it lets a
--- test drive the wording without a bag scan — and it is the table a diagnostic
--- would read to name an arbitrated word. Nothing writes through it.
ChestAdvisor._tooltipUI = TOOLTIP_UI

-- The tooltip-line toggle's persisted setting. It rides the EXISTING
-- per-character store (AC-F: no new store, exactly like the toast). Default ON,
-- and only an explicit `false` disables — the same missing-key semantics the
-- toast documents.
function TOOLTIP_UI.enabled()
	local t = ChestAdvisorDB and ChestAdvisorDB.tooltip
	if type(t) ~= "table" then return true end
	return t.enabled ~= false
end

-- Quest-reward rows, keyed by link. The bag rows live on ChestAdvisor.__verdicts
-- (the scan's own record); the quest surface stores its rows per BUTTON
-- (button.__chestAdvisorQuestData) because a reward button is reused across
-- quests. The tooltip surface is keyed by LINK, so the quest walk mirrors the
-- rows it anchors here and clearQuestMarkers drops them again when the panel
-- closes — a closed reward panel must not keep a line alive on some unrelated
-- hover later.
local questTooltipRows = {}
-- Drop every reward row when the reward panel closes (called from
-- clearQuestMarkers, which runs both at the top of each refresh and on close).
local function clearQuestTooltipRows()
	for link in pairs(questTooltipRows) do questTooltipRows[link] = nil end
end

-- Auction-house rows, keyed by link (owner ask, Dec 21, 2026: "judge items
-- from the AH before I buy them" — the verdict only; price is the player's
-- own call and no surface here reads one). The AH owns no buttons the pack
-- may draw on — the browse list is pooled and virtualised — so this surface
-- is rows only: a row is judged lazily by ChestAdvisor._ahRowFor (defined
-- with the vendor surface below, where the judge and its pre-reads live)
-- the first time a tooltip asks for a link no other surface has answered
-- while the house is open, and dropped when the house closes — the quest
-- surface's closed-panel rule, kept by the OnHide hook the installer below
-- hangs on the frame. Each row also carries the judge epoch stamp, so
-- servedRow refuses one the moment gear or spec moves on, exactly as it
-- refuses a superseded bag row.
local ahTooltipRows = {}
local function clearAHTooltipRows()
	for link in pairs(ahTooltipRows) do ahTooltipRows[link] = nil end
end

-- The client's own displayed-item read, in the order the reference uses
-- (ForeverGear/Tooltip.lua:55-75). A STRUCTURED hyperlink is preferred when the
-- client hands one over; otherwise TooltipUtil.GetDisplayedItem (the documented
-- "which item is this tooltip showing" API); otherwise GameTooltip:GetItem.
-- Every step is pcall'd and secret-checked: on a restricted map the client marks
-- these values secret, and any comparison or concatenation on a secret raises.
local function displayedLinkOf(tip, data)
	if type(data) == "table" and type(data.hyperlink) == "string"
		and not safeIsSecret(data.hyperlink) then
		return data.hyperlink
	end
	if type(TooltipUtil) == "table" and type(TooltipUtil.GetDisplayedItem) == "function" then
		local ok, idOrNil, link = pcall(TooltipUtil.GetDisplayedItem, tip)
		if ok and type(link) == "string" and link ~= "" and not safeIsSecret(link) then
			return link
		end
		-- A client that returns the link in the first position instead.
		if ok and type(idOrNil) == "string" and idOrNil ~= "" and not safeIsSecret(idOrNil) then
			return idOrNil
		end
	end
	if type(tip) == "table" and type(tip.GetItem) == "function" then
		local ok, idOrNil, link = pcall(tip.GetItem, tip)
		if not ok then return nil end
		if type(link) == "string" and link ~= "" and not safeIsSecret(link) then return link end
		if type(idOrNil) == "string" and idOrNil ~= "" and not safeIsSecret(idOrNil) then
			return idOrNil
		end
	end
	return nil
end

-- The item's name for the "vs <equipped>" clause (`name`, first return) and —
-- card t_8d653c12 — the item's VENDOR SELL PRICE (`sellPrice`, second return).
-- The client's own answer first, the hyperlink's bracket text as the fallback,
-- and a plain-language last resort — never an invented name.
--
-- THE SINGLE C_Item.GetItemInfo READ for the name/price pair. The card requires
-- the vendor coin to reuse THIS read rather than open its own: a second call
-- site is a second place for the two answers to disagree, and this pair of
-- returns is the coin's entire input. Callers that want only the name (the
-- "vs <equipped>" clause, :675) take the first return, exactly as before, so
-- extending the read costs them nothing.
--
-- The client's contract, verbatim:
--     C_Item.GetItemInfo(link) -> name, link, quality, iLevel, reqLevel,
--         class, subclass, maxStack, equipSlot, texture, sellPrice
-- pcall prepends its success flag, so `sellPrice` — the 11th return — is the
-- 12th value in the list below. A `nil` price is the client saying "not cached
-- yet": the coin reads that as "this row cannot earn the coin", NEVER as zero.
local function itemNameOf(link)
	if type(link) ~= "string" then return "your equipped item", nil end
	local name, sellPrice = nil, nil
	if C_Item and type(C_Item.GetItemInfo) == "function" then
		local ok, n, _lnk, _qual, _ilvl, _req, _cls, _sub, _stack, _equip, _tex, price =
			pcall(C_Item.GetItemInfo, link)
		if ok then
			if type(n) == "string" and n ~= "" then name = n end
			if type(price) == "number" then sellPrice = price end
		end
	end
	if name == nil then
		local bracket = link:match("%[(.-)%]")
		if bracket and bracket ~= "" then name = bracket end
	end
	if name == nil then name = "your equipped item" end
	return name, sellPrice
end

-- ---- Defect 2 (card t_548f0341): the client's own stat read -----------------
--
-- C_Item.GetItemStats(itemLink) returns the item's stats as a key -> value table
-- on this client. It is the IMPURE EDGE: Verdict.lua is a pure module and must
-- never call a client API (the harness drives every branch with an injected
-- table), so the read happens HERE and only the resulting word -> number table
-- crosses into the comparator.
--
-- ⚠ It is NOT a superset of the tooltip — the owner's worn shield reads Block 9
-- on the tooltip and NOTHING for Block from this API. So this read is used only
-- to EXPLAIN a line the text parser could not place (Verdict.parseSide); it never
-- replaces the text read.
--
-- The client documents this call as MayReturnNothing = true: for an item it
-- cannot read it returns NOTHING (nil), which is not an error. On nil, on an
-- absent API, or on a pcall failure this returns nil and every caller's
-- behaviour is byte-identical to the pre-card path — the fail-closed answer.
-- A secret/withheld value is the same: silence, never a guess at the number.
--
-- `idOrLink` is the item id (or the link; the client accepts both). Returns:
--   { words = <stat word -> number, verified keys only>,
--     unmapped = <sorted array of string keys this module could not verify,
--                 or nil> } — the card t_795eee9e wrapper — or nil. evaluate()
--   turns a non-empty `unmapped` into the UNKNOWN answer (AC-C: an unverified
--   stat is never a silent drop, never a zero); Verdict.statTable reads only
--   the words. The wrapper and the legacy plain-words shape both resolve
--   through Verdict's apiSideResolve (the same function in both), so the
--   display and the verdict never diverge on the read.
-- ── card t_8575389a: THE ARGUMENT FORM IS PART OF THE READ ──────────────
-- Measured on the owner's live client (Forever beta, 2026-10-20), same item:
--   C_Item.GetItemStats("item:18510")                         -> the full table
--   C_Item.GetItemStats("|Hitem:18510|h[Hide of the Wild]|h") -> EMPTY
-- An empty return is not "no stats" — it is a SILENTLY UNREAD item, the same
-- failure mode as a suppressed tooltip line: the reconciler stays silent, the
-- item loses its explanation, and nothing anywhere says why.
--
-- So the ONE funnel every call site goes through normalises the argument to the
-- form PROVEN to answer: "item:<id>". A number id, a client hyperlink and an
-- "item:<id>" string all collapse onto that one string.
--
-- Call sites audited on this card (it asks for the argument form of every one):
--   * apiBySideOf(row.id, ...) — the row/diag/vendor walks: a NUMBER id;
--   * apiBySideOf(id, wornLink and itemIDOf(wornLink) or nil) — numbers;
--   * pairBothUnreadable(...) -> apiStatsOf(link1) — a client LINK, i.e. exactly
--     the shape the owner measured returning nothing.
-- No site BUILDS a link by hand today. The one site that hands over a client
-- link is normalised here rather than at that caller — one place, so a future
-- caller cannot reintroduce the bare-link shape by passing what it already has.
--
-- A string carrying no item id is NOT normalised and NOT read: an unproven shape
-- is an empty answer pretending to be a read. nil, exactly like an absent API —
-- the fail-closed path (AC-B's byte-identical-to-today behaviour).
local function getItemStatsArg(idOrLink)
	if type(idOrLink) == "number" then
		return "item:" .. tostring(math.floor(idOrLink))
	end
	if type(idOrLink) ~= "string" then return nil end
	local id = idOrLink:match("item:(%d+)")
	if id == nil then return nil end
	return "item:" .. id
end
-- Published for the card's own harness: the argument form is the thing under
-- test, and a test that re-implemented the normaliser would prove nothing about
-- the shipped read.
ChestAdvisor._getItemStatsArg = getItemStatsArg

local function apiStatsOf(idOrLink)
	local arg = getItemStatsArg(idOrLink)
	if arg == nil then return nil end
	if not (C_Item and type(C_Item.GetItemStats) == "function") then return nil end
	local ok, raw = pcall(C_Item.GetItemStats, arg)
	if not ok then return nil end
	if type(raw) ~= "table" then return nil end
	if type(issecretvalue) == "function" then
		local sok, sec = pcall(issecretvalue, raw)
		if sok and sec then return nil end
	end
	if not (Verdict and type(Verdict.apiStats) == "function") then return nil end
	-- apiStats returns (words, named set, unverified keys): the wrapper's
	-- `unmapped` is the THIRD return, the unverified-key array the AC-C
	-- gates read. Before v0.3.61 this line captured the second return —
	-- the named-word set — so the gates were fed a set (whose length is
	-- always 0) and never fired; the scoped revival is Verdict's
	-- scopedUnmapped, and the capture is pinned by
	-- tests/touchstone_scoped_gate_spec.lua.
	local words, _, unmapped = Verdict.apiStats(raw)
	if type(words) ~= "table" then return nil end
	return { words = words, unmapped = unmapped }
end

-- Both sides' stat reads, ready to hand to Verdict.evaluate's fourth argument
-- (or Verdict.statTable per side). nil when the API could not read a side,
-- which parseSide reads as "explain nothing" — the unchanged suppression
-- behaviour.
local function apiBySideOf(candIdOrLink, wornIdOrLink)
	local cand = apiStatsOf(candIdOrLink)
	local worn = apiStatsOf(wornIdOrLink)
	if cand == nil and worn == nil then return nil end
	return { candidate = cand, worn = worn }
end

-- Test hook (the _poolFloorEntries pattern): the scoped-gate spec pins
-- the wrapper's shape — above all that `unmapped` is apiStats' third
-- return — without driving a whole scan.
ChestAdvisor._apiStatsOf = apiStatsOf

-- Was this row's UNKNOWN produced by the ELIGIBILITY gate — the client refusing
-- to confirm the character can use the item? AC-D wants that case to say so in
-- words ("can't judge — eligibility unconfirmed") rather than go silent, and
-- this predicate must not claim it for the other UNKNOWN causes (an unreadable
-- tooltip, an unclassifiable stat word, an unresolved role, a structural
-- off-hand/weapon decline).
--
-- The tell is the row's own reason string: the comparator emits the
-- "eligibility unconfirmed (fail-closed): ..." family (Verdict.lua gate 3), and
-- the weapon path emits its two remaining named strings. All three are ours, and
-- every string is a stable constant in our files — no client string is matched
-- here.
--
-- Card t_da461166: the weapon path's THIRD named string — "this character cannot
-- use this weapon" — is intentionally absent. It was never a refusal: the
-- client had answered `false`, a decision, and such a row now carries the
-- cannot-equip family below (Verdict.cannotEquipReason, the same phraser the
-- armour rows use), so it renders "Can't equip — <requirement>" instead of
-- telling the player we do not know something the game has already decided.
-- Only the two genuinely-unconfirmed weapon causes stay here, byte for byte.
local TOOLTIP_ELIGIBILITY_REASONS = {
	["the client returned the secret-value sentinel"] = true,
	["the client could not classify this weapon"] = true,
}
local function eligibilitySuppressed(row)
	if row == nil or row.verdict ~= "UNKNOWN" then return false end
	local r = row.reason
	if type(r) ~= "string" then return false end
	if r:find("eligibility unconfirmed", 1, true) then return true end
	return TOOLTIP_ELIGIBILITY_REASONS[r] == true
end

-- Card t_8d3af71d — the OTHER UNKNOWN: a definite no.
--
-- The eligibility gate reports two different facts and used to report them as
-- one. "We could not confirm eligibility" is the refusal above. "The client
-- says this character cannot use it" is a decision the game has already made,
-- and the player should read it as a cannot-EQUIP — the requirement, no gain,
-- no comparison — not as the addon admitting it does not know.
--
-- The family is identified by the reason's own lead (`Verdict.CANNOT_EQUIP`),
-- which the comparator writes and which is a stable constant in our file: no
-- client string is matched here, exactly like the refusal table above. The
-- comparison is byte-prefixed on purpose — the em dash is multi-byte UTF-8, so
-- a pattern match would have to escape it — and the tail is returned for
-- display. nil for every other row, including every other UNKNOWN.
--
-- WHERE IT IS RENDERED: the item tooltip (verdictLines), which is the surface
-- every hovered row reaches. The addon's own bag/quest scan tips are NOT a
-- second surface for this family and do not need to be: anchorMarker (and with
-- it the hover install) runs only for a row that carries a mark — UPGRADE or
-- TRADE_OFF — and a definite no carries none, so no such tip is ever built for
-- it. That is also why a refused row cannot quietly gain an arrow here.
local CANNOT_EQUIP_WORD = "Can't equip"
local CANNOT_EQUIP_LEAD = "cannot equip — "
local function cannotEquipTail(row)
	if row == nil or row.verdict ~= "UNKNOWN" then return nil end
	local r = row.reason
	if type(r) ~= "string" or #r <= #CANNOT_EQUIP_LEAD then return nil end
	if r:sub(1, #CANNOT_EQUIP_LEAD) ~= CANNOT_EQUIP_LEAD then return nil end
	return r:sub(#CANNOT_EQUIP_LEAD + 1)
end

-- B6 (Wonder audit Part B): the reason a WINDOW row shows. The tooltip has
-- always shortened and mapped what it prints; the Upgrades and Log tabs
-- printed the stored reason byte for byte — the fail-closed eligibility
-- string, and never the decline clause at all — so the Ledger, the surface
-- a player sits and reads, was the one surface still talking like a debug
-- console. This is the tooltip's own treatment, published as one function
-- so the tabs cannot drift from it: an eligibility UNKNOWN reads the short
-- form the tooltip uses, and a declined row gains its clause (above). The
-- STORED reason is never touched — diag and the store keep the raw text.
-- Defined here, below eligibilitySuppressed, because it reads it.
--
-- ONE EXCEPTION (Jeremy's ruling, Dec 4, 2026): the SPIRIT clause does not
-- ride a window row. A pair turned away over the unmeasured spirit slope
-- is a character-wide condition, not a per-pair fact — on a healer nearly
-- every judged pair moves Spirit, so the clause repeated at the end of
-- every row of the Ledger and taught nothing after the first. The fact
-- itself is not dropped: the Upgrades tab prints it ONCE above its list
-- whenever a judged row carries it (it asks spiritUnmeasured over its
-- rows and prints spiritNoteText), and the item tooltip — the full text
-- a player opens on ONE pair — keeps the clause exactly as before.
-- Every other decline still rides its row: those ARE per-pair facts.
function TOOLTIP_UI.spiritUnmeasured(row)
	local arb = type(row) == "table" and row.arbitration or nil
	return type(arb) == "table" and arb.declined == true
		and arb.cause == "spirit_slope_unmeasured"
end

--- The list-level note's words: the decline clause's own sentence, so the
--- note at the top of the list and the clause in the tooltip can never
--- spell the one fact two ways.
function TOOLTIP_UI.spiritNoteText()
	return DECLINE_SPIRIT
end

-- The Blocked row's sentence (Jeremy, Dec 5, 2026 — his words for the
-- kind): the pill says "Blocked", the reason says why, and neither
-- borrows the engine's gate string. The STORED reason keeps the
-- engine's named G0 string, so the diag ledger still names the rule
-- that fired; this is the display translation, in the one place every
-- window surface reads (the eligibility short form's own pattern).
-- The Blocked kind has TWO causes (Jeremy, Dec 5, 2026): the equipped
-- two-hander closing the off hand, and a level requirement the character
-- has not reached — the cannot-equip family's level member, promoted out
-- of Can't judge because a known bar is not missing data. The cause is
-- read off the STORED reason, which for the level member is the family's
-- own constant text (Verdict.cannotEquipReason's first branch, byte for
-- byte); no client string is matched here. Both window surfaces and the
-- tooltip compose from this one helper, so the cause can never be named
-- two ways.
local BLOCKED_LEVEL_LEAD = CANNOT_EQUIP_LEAD .. "requires level "
local function blockedLevel(row)
	local reason = type(row) == "table" and row.reason or nil
	if type(reason) == "string"
		and reason:sub(1, #BLOCKED_LEVEL_LEAD) == BLOCKED_LEVEL_LEAD then
		local digits = reason:sub(#BLOCKED_LEVEL_LEAD + 1)
		if digits ~= "" and digits:find("%D") == nil then
			return digits
		end
	end
	return nil
end
local function blockedCause(row)
	local lvl = blockedLevel(row)
	if lvl ~= nil then return "requires level " .. lvl .. "." end
	return "your two-handed weapon uses both hands."
end
TOOLTIP_UI.blockedCause = blockedCause

local BLOCKED_TEXT = "Blocked: your two-handed weapon uses both hands."
TOOLTIP_UI.BLOCKED_TEXT = BLOCKED_TEXT

-- The Blocked row's full sentence, as the window surfaces print it —
-- composed here so the level form stands in the source as the player
-- reads it, with the item's own level in it.
local function blockedText(row)
	local lvl = blockedLevel(row)
	if lvl ~= nil then return "Blocked: requires level " .. lvl .. "." end
	return BLOCKED_TEXT
end
TOOLTIP_UI.blockedText = blockedText

function TOOLTIP_UI.displayReason(row)
	if type(row) ~= "table" then return "" end
	if row.verdict == "BLOCKED" then return blockedText(row) end
	if eligibilitySuppressed(row) then return "eligibility unconfirmed" end
	local reason = type(row.reason) == "string" and row.reason or ""
	-- S4 D14: stored legacy bytes are kept; the display strips a retired
	-- lead-in (display only).
	reason = reason:gsub("^%s*upgrade:%s*", "")
		:gsub("^%s*[Tt]rade%-off:%s*", "")
		:gsub("^%s*[Tt]rade%-off —%s*", "")
	if TOOLTIP_UI.spiritUnmeasured(row) then return reason end
	return reason .. TOOLTIP_UI.declineClause(row)
end

-- ── THE ROW TEXT (Jeremy, Dec 5, 2026): the headline leads ─────────────
--
-- The Upgrades row no longer opens with the engine's whole sentence.
-- It leads with a HEADLINE — one sentence naming the deciding factor —
-- and follows with DETAIL segments (the sized stat trade, the fence /
-- veto mechanism, the profile caveat, the model's decline clause) that
-- the tab caps at three visible lines between them, the full text
-- staying in the item tooltip exactly as before.
--
-- COMPOSED FROM STRUCTURE ONLY. Every word below is built from the
-- row's structured fields — the judgement record the scan carried off
-- the comparator's detail (decidedBy, the fence/veto marks WITH their
-- data, the sized movement as terms), the arbitration's state/context/
-- driving term, or the weighted total. The stored reason prose is
-- NEVER read here: a headline scraped out of a sentence would break
-- the day the sentence is reworded, and would say nothing the fields
-- did not already know. A shape whose decider is not in the fields —
-- a weapon row the DPS fall-through decided inside compareWeapon,
-- which returns no detail — answers nil, and the tab keeps that row's
-- displayReason, unchanged, rather than inventing a headline.
local ROW_MINUS = "\226\136\146"  -- U+2212, the engine's own minus sign

local function rowAmt(n)
	return string.format("%g", tonumber(n) or 0)
end

-- A pool share as the fences print it: nearest whole percent, "<1" for
-- a share that rounds to zero (orderVerdict's poolPct, same rounding).
local function rowPct(part, whole)
	if type(part) ~= "number" or type(whole) ~= "number" or whole <= 0 then
		return nil
	end
	local pct = part * 100 / whole
	local rounded = math.floor(pct + 0.5)
	if rounded == 0 and pct > 0 then return "<1" end
	return string.format("%d", rounded)
end

local function rowLabel(word)
	if Verdict and type(Verdict.orderStatLabel) == "function" then
		return Verdict.orderStatLabel(word)
	end
	return tostring(word)
end

--- The row's headline and detail, or nil when this row's shape carries
--- no structured decider (the tab then shows displayReason, as before).
--- Returns headline, detail — detail nil when nothing follows.
function TOOLTIP_UI.rowText(row)
	if type(row) ~= "table" then return nil end
	local v = row.verdict
	if type(v) ~= "string" or v == "UNKNOWN" or v == "BLOCKED" then return nil end
	local j = type(row.judgement) == "table" and row.judgement or nil

	if v == "NOT_UPGRADE" then
		local tb = TOOLTIP_UI.tieBreakOf(row)
		local tbMod = (tb ~= nil and Verdict and type(Verdict.tieBreak) == "table"
			and type(Verdict.tieBreak.formatHeadline) == "function")
			and Verdict.tieBreak or nil
		if tbMod ~= nil then
			local head = tbMod.formatHeadline(tb, { omitPrefix = true })
			if type(head) == "string" and head ~= "" then
				local parts = {}
				if type(tbMod.formatDetailLine) == "function" then
					local dl = tbMod.formatDetailLine(tb)
					if type(dl) == "string" and dl ~= "" then parts[#parts + 1] = dl end
				end
				if type(tbMod.formatCaveat) == "function" then
					local cv = tbMod.formatCaveat(tb)
					if type(cv) == "string" and cv ~= "" then parts[#parts + 1] = cv end
				end
				return head, (#parts > 0 and table.concat(parts, " \194\183 ") or nil)
			end
		end
	end

	-- The sized trade, from the terms: "+33 Healing Power" /
	-- "−1 Spirit", gains vs losses.
	local gainsText, lossesText = nil, nil
	if j and type(j.sized) == "table" then
		local g, l = {}, {}
		for _, t in ipairs(type(j.sized.gains) == "table" and j.sized.gains or {}) do
			g[#g + 1] = "+" .. rowAmt(t.amount) .. " " .. tostring(t.label)
		end
		for _, t in ipairs(type(j.sized.losses) == "table" and j.sized.losses or {}) do
			l[#l + 1] = ROW_MINUS .. rowAmt(t.amount) .. " " .. tostring(t.label)
		end
		if #g > 0 then gainsText = table.concat(g, ", ") end
		if #l > 0 then lossesText = table.concat(l, ", ") end
	end
	local tradeText = (gainsText ~= nil and lossesText ~= nil)
		and (gainsText .. " vs " .. lossesText) or nil

	local headline, note = nil, nil
	local headlineHasTrade = false
	local arb = type(row.arbitration) == "table" and row.arbitration or nil
	if arb ~= nil and type(arb.state) == "string" then
		-- The model answered this pair: its state, its context and its
		-- driving term are the decider — the arbitrated tooltip line's
		-- own grammar, read off the same fields.
		if arb.state == "SIDEGRADE" then
			headline = TOOLTIP_UI.contextLabel(arb.context)
				.. ", too close to call on output."
		elseif arb.state == "UPGRADE" or arb.state == "NOT_UPGRADE" then
			headline = TOOLTIP_UI.contextLabel(arb.context)
				.. ", decided by " .. TOOLTIP_UI.drivingPhrase(arb.driving) .. "."
		end
		-- A state with no word falls through to the ordinal fields,
		-- exactly as arbitratedLines refuses it and falls through.
	end
	if headline == nil and j ~= nil and type(j.levelingVetoed) == "table" then
		-- The leveling veto (Jeremy's own example, Dec 5): the tripping
		-- arm, its share of its pool, the pool itself, and what the pair
		-- was bought for — every number from the veto's data.
		local d = j.levelingVetoed
		local pct = rowPct(d.loss, d.pool)
		if pct ~= nil then
			local arm = d.word == "WeaponDps" and "weapon DPS"
				or d.word == "SpellDamage" and "spell damage"
				or rowLabel(d.word)
			local gain = gainsText
			if gain == nil and d.gainWord ~= nil and type(d.gain) == "number" then
				gain = "+" .. rowAmt(d.gain) .. " " .. rowLabel(d.gainWord)
			end
			headline = "Not worth it: gives up " .. pct .. "% of your " .. arm
				.. " (" .. rowAmt(d.pool) .. " now)"
				.. (gain ~= nil and (" for " .. gain) or "") .. "."
			note = "While leveling, a loss this spec does not price is not "
				.. "forgiven past a tenth of its pool."
		end
	end
	if headline == nil and j ~= nil and type(j.gainFenced) == "table" then
		local d = j.gainFenced
		local pct = (d.word ~= nil) and rowPct(d.gain, d.pool) or nil
		if pct ~= nil then
			headline = "Not worth it: the +" .. rowAmt(d.gain) .. " "
				.. rowLabel(d.word) .. " you'd gain is only " .. pct
				.. "% of your " .. rowAmt(d.pool)
				.. ", and the losses add up past a tenth."
		end
	end
	if headline == nil and (v == TRADE_OFF_VERDICT or v == "TRADE_OFF")
		and j ~= nil and type(j.reverseTiered) == "table" then
		-- The reverse tier (Jeremy's own sentence, Dec 5): the top-stat
		-- gain, sized, and the single priced loss that beat it, named —
		-- "Trade-off: +4 Healing Power doesn't outweigh −8 Spirit."
		-- The deciding pair only; the full sized trade still prints
		-- beneath as the detail segment.
		local d = j.reverseTiered
		if type(d.gain) == "number" and type(d.loss) == "number" then
			local gl = type(d.gainLabel) == "string" and d.gainLabel
				or rowLabel(d.gainWord)
			local ll = type(d.lossLabel) == "string" and d.lossLabel
				or rowLabel(d.lossWord)
			headline = "+" .. rowAmt(d.gain) .. " " .. gl
				.. " doesn't outweigh " .. ROW_MINUS .. rowAmt(d.loss)
				.. " " .. ll .. "."
		end
	end
	if headline == nil and v == "UPGRADE" and j ~= nil
		and type(j.mirrorUpgraded) == "table" then
		local d = j.mirrorUpgraded
		local gp, lp = rowPct(d.gain, d.gainPool), rowPct(d.loss, d.pool)
		if gp ~= nil and lp ~= nil then
			headline = "+" .. rowAmt(d.gain) .. " "
				.. rowLabel(d.gainWord) .. " (" .. gp .. "% of your "
				.. rowAmt(d.gainPool) .. ") outweighs the " .. rowAmt(d.loss)
				.. " " .. rowLabel(d.word) .. " (" .. lp .. "% of "
				.. rowAmt(d.pool) .. ") you'd give up."
			if type(d.others) == "table" and #d.others > 0 then
				note = "The gain's share is also more than the other losses' "
					.. "shares added together."
			else
				note = "And nothing else priced is given up."
			end
			headlineHasTrade = tradeText ~= nil
		end
	end
	if headline == nil and v == "UPGRADE" and j ~= nil
		and type(j.weaponRelief) == "table" then
		-- The weapon relief (Jeremy's shape, Dec 5): the weapon's
		-- DPS gain as a percent, and every forgiven loss named with
		-- its pool share when measured — "Upgrade: weapon +64%
		-- outweighs −30 Spell Power, −11 Intellect (8% of pool)."
		local d = j.weaponRelief
		if type(d.dpsPct) == "number" and type(d.forgiven) == "table"
			and #d.forgiven > 0 then
			local bits = {}
			for _, f in ipairs(d.forgiven) do
				local bit = ROW_MINUS .. rowAmt(f.loss) .. " "
					.. rowLabel(f.word)
				local pct = (type(f.pool) == "number")
					and rowPct(f.loss, f.pool) or nil
				if pct ~= nil then
					bit = bit .. " (" .. pct .. "% of pool)"
				end
				bits[#bits + 1] = bit
			end
			headline = "weapon +" .. rowAmt(d.dpsPct)
				.. "% outweighs " .. table.concat(bits, ", ") .. "."
			headlineHasTrade = tradeText ~= nil
		end
	end
	if headline == nil and (v == TRADE_OFF_VERDICT or v == "TRADE_OFF")
		and j ~= nil and type(j.mirrorFenced) == "table" then
		local d = j.mirrorFenced
		local lp = rowPct(d.loss, d.pool)
		if lp ~= nil then
			headline = "+" .. rowAmt(d.gain) .. " "
				.. rowLabel(d.gainWord) .. " against " .. ROW_MINUS
				.. rowAmt(d.loss) .. " " .. rowLabel(d.word)
				.. " — too close for the top-stat rule to settle."
			note = "The deciding loss is only " .. lp .. "% of your "
				.. rowAmt(d.pool) .. " " .. rowLabel(d.word) .. "."
			headlineHasTrade = tradeText ~= nil
		end
	end
	if headline == nil and type(row.tiebreak) == "string" and row.tiebreak ~= "" then
		headline = "decided by the tiebreaker (" .. row.tiebreak .. ")."
	end
	if headline == nil and type(row.weighted) == "number" then
		local num = (Verdict and type(Verdict.numText) == "function")
			and Verdict.numText(row.weighted) or tostring(row.weighted)
		if v == "UPGRADE" then
			headline = "ahead on the weighted total (" .. num .. ")."
		elseif row.weighted < 0 then
			headline = "behind on the weighted total (" .. num .. ")."
		else
			headline = "the weighted total is level (" .. num .. ")."
		end
	end
	local decidedBy = (j ~= nil and j.decidedBy) or row.decidedBy
	if decidedBy == "tiebreak_stamina" or decidedBy == "tiebreak_incumbent" then
		decidedBy = nil
	end
	local orderOutcome = (j ~= nil and j.orderOutcome) or row.orderOutcome
	if headline == nil then
		if v == "UPGRADE" then
			if decidedBy ~= nil then
				headline = "decided by " .. rowLabel(decidedBy) .. "."
			elseif gainsText ~= nil then
				headline = gainsText .. "."
			end
		elseif v == "NOT_UPGRADE" then
			if orderOutcome == "no change" then
				headline = "nothing ranked moves either way."
			elseif decidedBy ~= nil then
				headline = "decided by " .. rowLabel(decidedBy) .. "."
			end
		elseif v == TRADE_OFF_VERDICT or v == "TRADE_OFF" then
			local sg = (j ~= nil and j.shieldGiveUp) or row.shieldGiveUp
			local tot = (j ~= nil and j.tradeOffText) or row.tradeOffText
			if type(sg) == "string" and sg ~= "" then
				headline = sg .. "."
			elseif sg == true and type(tot) == "string" and tot ~= "" then
				tot = tot:gsub("^%s*[Tt]rade%-off:%s*", ""):gsub("^%s*[Tt]rade%-off —%s*", "")
				headline = tot .. "."
			elseif tradeText ~= nil then
				headline = tradeText .. "."
				headlineHasTrade = true
			elseif type(tot) == "string" and tot ~= "" then
				tot = tot:gsub("^%s*[Tt]rade%-off:%s*", ""):gsub("^%s*[Tt]rade%-off —%s*", "")
				headline = tot .. "."
			end
		end
	end
	if headline == nil then return nil end

	-- The pool fence's name, on the downgrade it blocked (finish names
	-- it in the reason; the row names it here, from the same data).
	if note == nil and v == "NOT_UPGRADE" and j ~= nil
		and type(j.poolFenced) == "table" and #j.poolFenced > 0 then
		local f0 = nil
		for _, f in ipairs(j.poolFenced) do
			if type(f) == "table" and type(f.loss) == "number"
				and type(f.pool) == "number" and f.pool > 0 then
				if f0 == nil or f.loss * f0.pool > f0.loss * f.pool then f0 = f end
			end
		end
		if f0 ~= nil then
			local pct = rowPct(f0.loss, f0.pool)
			if pct ~= nil then
				note = "The " .. rowAmt(f0.loss) .. " " .. rowLabel(f0.word)
					.. " you'd give up is " .. pct .. "% of your "
					.. rowAmt(f0.pool)
					.. " — more than a tenth, so the top-stat rule does not forgive it."
			end
		end
	end

	-- The weapon relief's tank carve-out, on the Trade-off it held
	-- (orderVerdict names it in the reason; the row names it here,
	-- from the same data).
	if note == nil and (v == TRADE_OFF_VERDICT or v == "TRADE_OFF")
		and j ~= nil and type(j.weaponReliefHeld) == "table" then
		local f = j.weaponReliefHeld
		if type(f.loss) == "number" and type(f.word) == "string" then
			note = "The " .. rowAmt(f.loss) .. " " .. rowLabel(f.word)
				.. " you'd give up is never forgiven on a tank profile: "
				.. "the weapon rule does not forgive Stamina, Armor or Defense."
		end
	end

	-- ── The detail segments ──────────────────────────────────────────
	local segs = {}
	-- The sized trade, unless the headline already states both sides
	-- (the mirror pair and the plain trade-off name them there).
	if tradeText ~= nil and not headlineHasTrade then
		segs[#segs + 1] = tradeText
	end
	if note ~= nil then segs[#segs + 1] = note end
	local speedNote = j ~= nil and j.speedNote or nil
	if type(speedNote) == "string" and speedNote ~= "" then
		segs[#segs + 1] = speedNote
	end
	local caveat = (j ~= nil and j.caveat) or row.caveat
	if type(caveat) == "string" and caveat ~= "" then
		segs[#segs + 1] = caveat
	end
	-- The healer-model note: the role hint the seam marked on the
	-- detail (never read off the reason prose), in the engine's own
	-- published words.
	if j ~= nil and j.healerHint == true and Verdict
		and type(Verdict.HEALER_ROLE_HINT) == "string" then
		segs[#segs + 1] = Verdict.HEALER_ROLE_HINT
	end
	-- The healer-model note: the model's decline clause, as its own
	-- segment. The spirit clause stays off the row (Dec 4 ruling: it
	-- prints once above the list, and in the tooltip).
	if not TOOLTIP_UI.spiritUnmeasured(row) then
		local declineSeg = TOOLTIP_UI.declineClause(row)
		if declineSeg ~= "" then
			segs[#segs + 1] = (declineSeg:gsub("^%s+", ""))
		end
	end
	return headline, (#segs > 0 and table.concat(segs, " ") or nil)
end

-- ---- Step 3 C7 (card t_8e171c28): THE TOTALS SNAPSHOT ----------------------
--
-- WHAT THIS IS. The impure edge of the arbitration layer: the character's own
-- numbers, read ONCE, cached per judgement epoch, and handed down to
-- Verdict.evaluate/compareWeapon as the `totals` argument. The model itself
-- reads nothing (Arbitration.lua's own header), so every number in a judged
-- trade-off arrives here or not at all.
--
-- WHY IT IS NOT Calibration.read(). Calibration is a DEV surface and card
-- t_520b482e's P3 asserts in code that no verdict path names it. Reusing it
-- would have been less code and a worse contract: the day a calibration
-- reading is renamed, the verdict surface refuses every trade-off in the game.
-- So the readings the model consumes are taken here, narrowly, from the same
-- client APIs the census (docs §3) names — and only those.
--
-- THE RULES, in the order they matter:
--   1. OUT OF COMBAT ONLY. The client's restricted map hands back secrets for
--      every one of these inputs in combat; a reading taken there is worthless
--      and a retry loop there is worse. In combat this returns nil and the
--      judge refuses — the player sees today's trade-off bytes, unchanged.
--   2. SECRET IS REFUSAL, NOT ZERO. Every returned value is passed through
--      issecretvalue BEFORE it is compared, added or stored (the module already
--      has that helper: safeIsSecret). Any secret input returns the sentinel
--      `{ secret = true }` — a TOTALS SHAPE, not nil — so Arbitration's refusal
--      ladder answers "totals are secret: the client would not hand them over"
--      instead of "no totals". No arithmetic ever touches a secret here: the
--      value is dropped at the door.
--   3. ONE READ PER EPOCH. The cache is keyed by ChestAdvisor._judgeEpoch, the
--      same epoch `_judgement` refuses stale rows on, so a totals reading can
--      never outlive the judgements it produced. New inputs bump that epoch
--      (the event list in the frame's registration block below).
--   4. THE SPELL IS THE MODEL'S OWN, AND IT IS THIS CHARACTER'S. `Arbitration.
--      SPELL_RECORDS` is the measured record set (§5a); the edge reads the record
--      for THIS level AND THIS CLASS when there is one (else the first record of
--      that class, which the model treats as an extrapolation and flags
--      low-confidence) and asks the client only for the two numbers the record does
--      not carry: the mana cost and the base cast time. With no record for this
--      class, or no resolvable cost/cast time, `spell` is nil and the judge refuses
--      — it never invents a spell and never lends it another class's measurement.
--      (Card t_bf5c0d4f, audit K4: choosing by level alone priced a Restoration
--      Druid with the paladin's Holy Light. See SPELL_CLASS below.)
ChestAdvisor._totalsCache = nil
ChestAdvisor._totalsWhy = nil

-- ---- K4 (card t_bf5c0d4f): WHOSE MEASUREMENT IS THE RECORD? -----------------
--
-- A record is only exact for the character it was measured on, and the pin's
-- records do not carry the class: `Arbitration.SPELL_RECORDS` ships ONE measurement,
-- Holy Light rank 5 at level 34, taken on the owner's PALADIN. Those bytes are
-- vendored pristine, so the class lives HERE, beside the read that consumes it.
--
-- WHY IT IS NOT THE CLIENT'S JOB. `C_Spell.GetSpellPowerCost` describes a spell ID,
-- not the player's spellbook: it answers for a spell the character has never
-- learned, so a class-blind read prices a Druid with a paladin heal on a live client
-- as readily as in the audit's harness. The guard has to be the addon's.
--
-- FAIL CLOSED. A record with no entry here has no owner the pack can vouch for, and
-- a player whose class the client will not name has nothing to match against. Both
-- leave `spell` unset, so the ladder refuses with `no_spell` — the player's clause
-- reads "no spell reading for this character", which is exactly true — instead of
-- judging the pair on someone else's spell. A record the pin adds later needs an
-- entry here: tests/touchstone_class_spell_spec.lua reddens BY NAME if the pin grows
-- one this table does not claim, so a re-sync cannot silently re-open the hole.
local SPELL_CLASS = {
	[19939] = "PALADIN",   -- Holy Light rank 5, level 34 (Arbitration.SPELL_RECORDS)
}

--- The class a measured spell record belongs to, or nil when the pack has no claim.
local function recordClass(rec)
	if type(rec) ~= "table" then return nil end
	local owned = type(rec.spellID) == "number" and SPELL_CLASS[rec.spellID] or nil
	if type(owned) == "string" and owned ~= "" then return owned end
	return nil
end
-- Published for the K4 spec: which record belongs to whom is the fact under test,
-- and a spec that re-implemented this table would prove nothing about the read.
ChestAdvisor._spellRecordClass = recordClass

--- The player's class TOKEN ("PALADIN"), or nil when the client will not say.
--- UnitClass's SECOND return is the stable token; the first is localized and is
--- never compared against anything stored.
local function playerClass()
	if type(UnitClass) ~= "function" then return nil end
	local ok, _, token = pcall(UnitClass, "player")
	if not ok or safeIsSecret(token) then return nil end
	if type(token) ~= "string" or token == "" then return nil end
	return token
end

local function readTotals()
	local function inCombat()
		if type(InCombatLockdown) ~= "function" then return false end
		local ok, v = pcall(InCombatLockdown)
		if not ok then return true end
		return v == true
	end
	if inCombat() then
		return nil, "in combat: the totals are read out of combat only"
	end

	local secret = false
	local t = { stats = {} }
	local function numOf(v)
		if safeIsSecret(v) then secret = true; return nil end
		if type(v) == "number" and v == v then return v end
		return nil
	end

	-- UnitStat("player", i) -> current, effective, posBuff, negBuff. Index order
	-- is the client's LE_UNIT_STAT_*: 1 Str, 2 Agi, 3 Sta, 4 Int, 5 Spi.
	local statWord = { "Strength", "Agility", "Stamina", "Intellect", "Spirit" }
	-- (v0.3.57) The raw positive-buff columns, ALL five, kept on the
	-- snapshot as the pool floor learner's attribution surface: on
	-- this client the column carries the character's GEAR sums as
	-- well as temporary flat buffs (the owner's live read: Stamina
	-- +63 under camp benefits worth +9), so the learner subtracts
	-- the read's own gear attribution and the known flat auras (see
	-- the floor section) and judges the RESIDUE, per word. The
	-- buffed flag below keeps its exact old meaning — the verdict
	-- side's warning reads it, not the learner.
	local statColumns = {}
	if type(UnitStat) ~= "function" then return nil, "the client has no UnitStat" end
	for i = 1, 5 do
		local ok, cur, eff, pos, neg = pcall(UnitStat, "player", i)
		if not ok then return nil, "UnitStat raised while reading stat " .. tostring(i) end
		-- Every one of the four returns is screened, including the two this
		-- module does not use: a secret in the tuple means the client has
		-- restricted this stat, and the whole snapshot is then untrustworthy.
		numOf(cur)
		local effN = numOf(eff)
		local posN = numOf(pos)
		numOf(neg)
		if posN ~= nil then statColumns[statWord[i]] = posN end
		if effN ~= nil then
			t.stats[statWord[i]] = effN
			-- §3: any posBuff > 0 on a stat the model uses sets the warning.
			-- The model prices Int (pool + the mana-per-Int break) and Spirit
			-- (regen) and reports Stamina (the survival line); Strength and
			-- Agility are never read by it, so a Strength buff is not a warning.
			-- The tripping stats are NAMED on the snapshot (buffedStats) so
			-- the pool floor's Probe line can say which column refused the
			-- read — "stats modified" alone cannot be diagnosed from a
			-- screenshot (v0.3.56). The test itself is unchanged, and it is
			-- a STAT-COLUMN test: it never scans the buff list, so a
			-- paladin's aura or seal — neither moves a UnitStat column —
			-- cannot set it.
			if posN ~= nil and posN > 0 and (i == 3 or i == 4 or i == 5) then
				t.buffed = true
				t.buffedStats = t.buffedStats or {}
				t.buffedStats[#t.buffedStats + 1] =
					{ word = statWord[i], pos = posN }
			end
		end
	end
	t.statColumns = statColumns
	if secret then return { secret = true }, "totals are secret: the client would not hand them over" end

	local manaType = 0
	do
		local enum = rawget(_G, "Enum")
		local pt = type(enum) == "table" and enum.PowerType or nil
		if type(pt) == "table" and type(pt.Mana) == "number" then manaType = pt.Mana end
	end
	if type(UnitPowerMax) == "function" then
		local ok, pool = pcall(UnitPowerMax, "player", manaType, false)
		if ok then t.pool = numOf(pool) end
	end
	if type(GetManaRegen) == "function" then
		local ok, base, casting = pcall(GetManaRegen)
		if ok then
			numOf(base)
			t.regenCasting = numOf(casting)
		end
	end
	if type(GetSpellCritChance) == "function" then
		local ok, crit = pcall(GetSpellCritChance)
		if ok then t.crit = numOf(crit) end
	end
	-- Physical crit, MELEE and RANGED, kept apart. A warrior's, rogue's or
	-- retribution paladin's Crit on the order lists is the melee figure, not
	-- the spell one, and a hunter's is the ranged figure — reading only
	-- GetSpellCritChance left every physical spec's Crit pool unmeasurable
	-- (see Verdict.poolFromTotals). Both go through numOf, so a secret fails
	-- the whole snapshot closed exactly as every other read does.
	if type(GetCritChance) == "function" then
		local ok, mcrit = pcall(GetCritChance)
		if ok then t.meleeCrit = numOf(mcrit) end
	end
	if type(GetRangedCritChance) == "function" then
		local ok, rcrit = pcall(GetRangedCritChance)
		if ok then t.rangedCrit = numOf(rcrit) end
	end
	if type(GetSpellBonusHealing) == "function" then
		local ok, heal = pcall(GetSpellBonusHealing)
		if ok then t.bonusHealing = numOf(heal) end
	end
	-- +damage, read per school (2..7 — Holy..Arcane in Calibration's
	-- SCHOOL_NAMES; school 1 is Physical, not a spell school). The
	-- generic damage on gear applies to every school, while a
	-- school-specific bonus inflates only its own, so the MINIMUM
	-- across the schools is the damage every spell is guaranteed: the
	-- pool a spell-damage loss is measured against. Each value passes
	-- the same secret screen as every read above (numOf), so a secret
	-- in any school marks the snapshot secret at the check below and
	-- the whole reading is refused — never averaged away. A school
	-- that does not answer, or raises, is skipped; no school answering
	-- leaves the field absent, the healing read's nil shape. Nothing
	-- upstream consumes the field yet; it is carried for the pack's
	-- pool fold at the next re-pin.
	if type(GetSpellBonusDamage) == "function" then
		local best = nil
		for school = 2, 7 do
			local ok, dmg = pcall(GetSpellBonusDamage, school)
			if ok then
				local n = numOf(dmg)
				if n ~= nil and (best == nil or n < best) then best = n end
			end
		end
		if best ~= nil then t.bonusDamage = best end
	end
	if type(UnitSpellHaste) == "function" then
		local ok, haste = pcall(UnitSpellHaste, "player")
		if ok then t.haste = numOf(haste) end
	end
	if type(UnitLevel) == "function" then
		local ok, lvl = pcall(UnitLevel, "player")
		if ok then t.level = numOf(lvl) end
	end
	if type(UnitHPPerStamina) == "function" then
		local ok, hps = pcall(UnitHPPerStamina, "player")
		if ok then t.hpPerStamina = numOf(hps) end
	end
	-- Armour is a SURVIVAL input, not a throughput term: the model only reads it
	-- through the mitigation closure below, and only to report the survival line.
	if type(UnitArmor) == "function" then
		local ok, baseArmor, effArmor = pcall(UnitArmor, "player")
		if ok then
			local baseN = numOf(baseArmor)
			local effN = numOf(effArmor)
			if effN ~= nil then t.stats.Armor = effN end
			-- (v0.3.57) The armor column: everything the effective
			-- armor carries above the base read — gear and flat buffs
			-- together, the UnitStat columns' shape for the one pool
			-- word UnitStat does not cover. The learner's Armor gate
			-- subtracts the gear attribution and the known auras from
			-- it exactly as it does for the five stats.
			if effN ~= nil and baseN ~= nil then
				t.armorColumn = effN - baseN
			end
		end
	end
	do
		local pdi = rawget(_G, "C_PaperDollInfo")
		local fn = type(pdi) == "table" and pdi.GetArmorEffectiveness or nil
		if type(fn) == "function" and type(t.level) == "number" then
			t.mitigation = function(armor)
				local ok, v = pcall(fn, armor, t.level)
				if not ok or safeIsSecret(v) or type(v) ~= "number" then return nil end
				return v
			end
		end
	end
	if secret then return { secret = true }, "totals are secret: the client would not hand them over" end

	-- The representative spell: the model's own measured record for this level,
	-- else its first record (the extrapolation the model flags low-confidence).
	local A = rawget(_G, "Arbitration")
	-- §8.8: the Spirit -> regen slope is measured for ONE character at ONE level
	-- (the §5a record). `regenMeasured` may only say so AT that level; away from
	-- it a Spirit-moving pair is refused rather than guessed, and the refusal
	-- says which assumption is missing.
	if type(A) == "table" and type(A.MEASURED) == "table"
		and type(t.level) == "number" and t.level == A.MEASURED.level then
		t.regenMeasured = true
	end
	local recs = type(A) == "table" and A.SPELL_RECORDS or nil
	-- K4: the record must be THIS character's measurement (SPELL_CLASS, above). The
	-- class is read fresh on every totals read — it cannot move inside a session, but
	-- the read must never lean on a value cached by some earlier call.
	t.class = playerClass()
	local rec = nil
	if type(recs) == "table" then
		for i = 1, #recs do
			local r = recs[i]
			if type(r) == "table" and recordClass(r) == t.class then
				if rec == nil or (type(t.level) == "number" and r.level == t.level) then
					rec = r
					if type(t.level) == "number" and r.level == t.level then break end
				end
			end
		end
	end
	if rec == nil then
		-- No measured spell FOR THIS CHARACTER. The shape still leaves `spell` unset,
		-- so the ladder answers its own `no_spell`; this is the sharper reason, for a
		-- developer reading the totals (the K4 spec asserts it) and never a player line.
		t.spellWhy = t.class == nil
			and "no measured spell: the client did not name this character's class"
			or ("no measured spell for " .. t.class .. ": no record is claimed for that class")
	end
	if rec ~= nil and type(rec.spellID) == "number" then
		local spell = { id = rec.spellID, name = rec.name, rank = rec.rank }
		local cs = rawget(_G, "C_Spell")
		if type(cs) == "table" and type(cs.GetSpellPowerCost) == "function" then
			local ok, costs = pcall(cs.GetSpellPowerCost, rec.spellID)
			local c = ok and type(costs) == "table" and costs[1] or nil
			if type(c) == "table" then spell.cost = numOf(c.cost) end
		end
		if type(cs) == "table" and type(cs.GetSpellInfo) == "function" then
			local ok, info = pcall(cs.GetSpellInfo, rec.spellID)
			if ok and type(info) == "table" then spell.castTimeMs = numOf(info.castTime) end
		end
		if secret then return { secret = true }, "totals are secret: the client would not hand them over" end
		t.spell = spell
	end
	-- (v0.3.57) THE FLOOR'S ATTRIBUTION EVIDENCE: what this snapshot's
	-- gear explains, and which auras are up. The UnitStat columns on
	-- this client lump gear and temporary flat buffs into one number,
	-- so the learner can only judge what is LEFT after the gear is
	-- subtracted — and the gear sums must come from the read's own
	-- worn side, over the same worn-slot union readWornLinks walks.
	-- The aura NAMES ride along for the learner's known-flat table
	-- (the camp benefits); the list is evidence for that one
	-- subtraction, never a gate of its own — an aura the table does
	-- not know simply subtracts nothing, and whatever it adds shows
	-- up as residue.
	--
	-- (v0.3.59) THE READ THE ATTRIBUTION RIDES — the v0.3.57 defect,
	-- diagnosed from the owner's live session (Dec 5, 2026). The .57
	-- sums came from C_Item.GetItemStats alone, and that read does
	-- NOT describe the worn item: the argument funnel above
	-- (getItemStatsArg) hands the API the BARE item id, and the bare
	-- id names the item's BASE TEMPLATE. Every stat a random suffix
	-- carries ("of the Elder", "of the Bear", ...) is invisible to
	-- it, and so is every enchant — the read is a partial vocabulary
	-- BY DESIGN (the Defect-2 note at apiStatsOf: the owner's shield
	-- reads Block 9 on its tooltip and nothing for Block from the
	-- API), which is why the comparator only ever used it to EXPLAIN
	-- a line the text parse could not place. Measured live: on a
	-- clean Ret read the .57 learner's implied sums were Stamina 24,
	-- Intellect 42, Spirit 26 and 13 for the whole spell-power
	-- family — roughly HALF the attribution his worn tooltips carry
	-- (the Stone Hammer's suffix alone is +11 Intellect, +8 Spirit
	-- and the +30 spell-power sentence) — so every word's residue
	-- stayed positive and the floor starved on a clean character,
	-- while gearComplete reported TRUE: the old guard asked only
	-- whether a read ANSWERED for each filled slot, never whether
	-- its sums could explain the column (an EMPTY words table — a
	-- stat-less base template — counted as a read). His verdicts
	-- were right all along because the comparator prices a worn item
	-- from its TOOLTIP LINES (itemLines -> Verdict.statTable: the
	-- item as worn, suffix, worn-side enchant fold and sentence
	-- stats included), with the API in its explaining seat.
	--
	-- So the attribution now rides THE SAME READ, slot by slot: the
	-- words summed here are the words the comparator credits the
	-- worn item with, and the two can never diverge. COMPLETENESS is
	-- judged by COVERAGE, not presence. A filled slot makes the
	-- attribution INCOMPLETE when its lines cannot be read at all;
	-- when its parse leaves a stat line UNPLACED (statTable's note —
	-- the proc tokens excepted: a proc is classified, named and no
	-- stat by doctrine; and a weapon side is read through
	-- compareWeapon's own strips first, so its damage chrome and
	-- its named-not-priced proc and enchant lines never reach the
	-- parse, exactly as they never reach the weapon verdict).
	-- (Dec 25 2026, worn-completeness named families) Two further
	-- named-not-priced families do not fail this read either, via
	-- Verdict.wornNoteIsNamedNotPriced on the note just produced: a
	-- well-formed set block's header / piece names / "(k) Set:" tier
	-- lines, and an "Equip:" sentence carrying no priced-stat
	-- assignment (the Cursed Murloc Eye family). The helper is called
	-- ONLY here — parseSide and the pair verdicts are untouched, so a
	-- worn set piece still refuses a pair (Phase 2).
	-- (Dec 25 2026, Truth Layer card t_0a571ca5 — REOPENS the PR #414
	-- "tier stats stay out" point, for ACTIVE tiers only.) The
	-- character sheet includes an ACTIVE set tier's stats (the (k)
	-- lines the header's equipped count has reached), while
	-- apiStatsOf reads the bare item id — the base template, no
	-- bonus — so gearStats undercounted the real equipped baseline
	-- and learnPoolFloorsImpl's residue went positive on a missing
	-- active bonus (holding the floor back). Each worn set's ACTIVE
	-- tiers are now priced with the Phase 2B tier reader
	-- (Verdict.wornSetTierAttribution -> priceSetTier) and folded
	-- into gearStats ONCE PER SET (every piece carries the same
	-- block; summing per piece would double-count). An ACTIVE tier
	-- that does not price (a resistance / Haste word, a proc or an
	-- activated sentence) fails the completeness read by name instead
	-- of being silently omitted, and a malformed worn set block still
	-- fails closed. Inactive tiers stay chrome; the live totals, the
	-- pair verdicts (pairStatTables already prices a crossing tier)
	-- and the fail-closed posture for genuinely unknown lines are
	-- untouched. SpiritCal / TruthLayer still read gearStats.MP5 /
	-- Crit only behind gearComplete.
	-- Completeness is judged against the COMPARATOR's read, no
	-- wider: the client's API read rides along only as the parse's
	-- explainer input, exactly as it does for the verdicts, so a
	-- key that read cannot verify — invisible to the comparator
	-- too — is not this sum's gap to claim. (The wrapper's
	-- `unmapped` field carries the unverified-key array since
	-- v0.3.61 repaired apiStatsOf's capture — it took apiStats'
	-- SECOND return, the named-word set, before that — but this
	-- learner still does not read the field: completeness here is
	-- judged by coverage of the comparator's own read, and an
	-- unverified key is invisible to that read too.)
	-- gearIncompleteWhy names the slot and the cause, and the
	-- learner's attempt line reports the outcome as what it is —
	-- "attribution incomplete", never a false "stats modified". An
	-- unattributed column is not a clean one.
	do
		local gear, complete, incompleteWhy = {}, true, nil
		local setCounts = {}
		local function incomplete(why)
			complete = false
			if incompleteWhy == nil then incompleteWhy = why end
		end
		if type(GetInventoryItemLink) == "function" then
			local slots, seen = {}, {}
			for _, s in pairs(EQUIP_SLOTS) do
				if not seen[s] then slots[#slots + 1] = s; seen[s] = true end
			end
			for _, pair in pairs(PAIR_SLOTS) do
				for _, s in ipairs(pair) do
					if not seen[s] then slots[#slots + 1] = s; seen[s] = true end
				end
			end
			if not seen[16] then slots[#slots + 1] = 16; seen[16] = true end
			for _, s in ipairs(slots) do
				local okL, link = pcall(GetInventoryItemLink, "player", s)
				if okL and link ~= nil then
					local slotWord = SLOT_WORD[s]
						or ("slot " .. tostring(s))
					local a = apiStatsOf(link)
					local lines = itemLines(link)
					if #lines == 0 then
						incomplete("the item in the " .. slotWord
							.. " slot: its tooltip could not be read")
					elseif not (Verdict and type(Verdict.statTable) == "function") then
						incomplete("the comparator's stat read"
							.. " is not loaded")
					else
						-- The comparator's own view of the item: a
						-- WEAPON side is read through its strips
						-- (compareWeapon's parse: the damage chrome
						-- out, then the named-not-priced lines — the
						-- on-hit proc and the enchant — out), an
						-- armour side as it stands (its enchant fold
						-- is part of the read). The weapon tell is
						-- parseSide's own: a damage-per-second line.
						local wlines = lines
						local isWeapon = false
						for _, l in ipairs(lines) do
							if type(l) == "string"
								and l:lower():find("damage per second", 1, true) then
								isWeapon = true
								break
							end
						end
						if isWeapon
							and type(Verdict.weaponStatLines) == "function"
							and type(Verdict.weaponDisclosureLines) == "function" then
							wlines = Verdict.weaponDisclosureLines(
								Verdict.weaponStatLines(lines))
						end
						local stats, note =
							Verdict.statTable(wlines, "worn", a)
						if type(stats) ~= "table" then
							incomplete("the item in the " .. slotWord
								.. " slot: its stats could not be read")
						else
							if type(note) == "string"
								and not note:match("^Equip:%a+$")
								and not (Verdict and type(Verdict.wornNoteIsNamedNotPriced) == "function"
									and Verdict.wornNoteIsNamedNotPriced(wlines, note)) then
								incomplete("the item in the " .. slotWord
									.. " slot: a line on it could not"
									.. " be placed (" .. note .. ")")
							end
							for w, v in pairs(stats) do
								if type(v) == "number" then
									gear[w] = (gear[w] or 0) + v
								end
							end
							-- Active set-tier attribution (card t_0a571ca5):
							-- the tiers a worn set's header count has
							-- reached are stats the sheet includes.
							-- Attribute each set's priced active tiers ONCE
							-- PER SET (every piece carries the same block;
							-- per piece would double-count). An active tier
							-- that does not price fails the completeness
							-- read by name instead of being omitted.
							local setInfo = (Verdict
								and type(Verdict.wornSetTierAttribution) == "function")
								and Verdict.wornSetTierAttribution(wlines) or nil
							if type(setInfo) == "table" then
								if setInfo.malformed then
									incomplete("the item in the " .. slotWord
										.. " slot: its set block could not be read ("
										.. tostring(setInfo.reason) .. ")")
								elseif setCounts[setInfo.key] == nil then
									setCounts[setInfo.key] = setInfo.count
									for _, p in ipairs(setInfo.priced) do
										for w, v in pairs(p.stats) do
											if type(v) == "number" then
												gear[w] = (gear[w] or 0) + v
											end
										end
									end
									for _, u in ipairs(setInfo.unpriced) do
										incomplete("the item in the " .. slotWord
											.. " slot: the (" .. tostring(u.k)
											.. ") Set tier of " .. setInfo.displayName
											.. " could not be priced ("
											.. tostring(u.line) .. ")")
									end
								elseif setCounts[setInfo.key] ~= setInfo.count then
									incomplete("the item in the " .. slotWord
										.. " slot: the " .. setInfo.displayName
										.. " pieces disagree on the equipped count ("
										.. tostring(setCounts[setInfo.key]) .. " vs "
										.. tostring(setInfo.count) .. ")")
								end
							end
						end
					end
				end
			end
		end
		t.gearStats = gear
		t.gearComplete = complete
		t.gearIncompleteWhy = incompleteWhy
		local auras = {}
		local unitBuff = rawget(_G, "UnitBuff")
		if type(unitBuff) == "function" then
			for i = 1, 40 do
				local okB, name = pcall(unitBuff, "player", i)
				if not okB then break end
				if safeIsSecret(name) then
					return { secret = true }, "totals are secret: the client would not hand them over"
				end
				if type(name) ~= "string" then break end
				auras[#auras + 1] = name
			end
		end
		t.auras = auras
	end
	return t, nil
end

-- The totals-triggers section (far above) proves an aura burst moved
-- nothing by re-reading the totals through this reader; it reaches the
-- local through the forward declaration bound here, where the reader
-- exists (the W1 upvalue trap is why it is not referenced from up there).
totalsFreshRead = readTotals

--- The character's totals for THIS epoch, or (nil, why).
---
--- Cached per epoch on purpose: the read is ~15 client calls and a fight does
--- not move any of these numbers without an event that bumps the epoch. A
--- failed read is cached too (including the in-combat refusal) so a scan cannot
--- retry it once per bag row; the next epoch re-reads.
function ChestAdvisor._totals()
	local epoch = ChestAdvisor._judgeEpoch
	local c = ChestAdvisor._totalsCache
	if type(c) == "table" and c.epoch == epoch then
		return c.value, c.why
	end
	local ok, value, why = pcall(readTotals)
	if not ok then value, why = nil, "the totals read raised: " .. tostring(value) end
	ChestAdvisor._totalsCache = { epoch = epoch, value = value, why = why }
	ChestAdvisor._totalsWhy = why
	-- The pool floor learns from this read (the floor section below):
	-- a fresh unbuffed snapshot is the only teacher, and this cache-miss
	-- branch is the one place every judging read passes through once
	-- per epoch. Learning from the snapshot never changes that same
	-- snapshot's own floored pool — its live words are already in it.
	if type(value) == "table" and type(ChestAdvisor._learnPoolFloors) == "function" then
		pcall(ChestAdvisor._learnPoolFloors, value)
	elseif value == nil and type(ChestAdvisor._notePoolFloorSkip) == "function" then
		-- A refused read is a learn attempt too, and the Probe line
		-- records it with the read's own reason (in combat, a raised
		-- read, ...) — otherwise a session whose reads all failed
		-- would report "none yet" and hide the cause (v0.3.56).
		pcall(ChestAdvisor._notePoolFloorSkip,
			"no fresh totals to learn from — " .. tostring(why))
	end
	return value, why
end

-- ---- The pool floor (Jeremy, Dec 5, 2026) ----------------------------------
--
-- WHAT IT IS. Verdict.poolFromTotals floors every pool at the best pool
-- this character has been SEEN carrying for the spec in force, so a
-- gear swap that shrinks a pool (the owner's weapon swap took Healing
-- 62 -> 32) cannot flip verdicts on arithmetic alone. This section is
-- the memory behind that seam: the store, the learner, the provider
-- Verdict calls, and the Probe surface (the table + a per-spec reset,
-- wired into Core.lua's /sf probe arm, plus — v0.3.56 — the record of
-- the last learn attempt and its outcome, plus — v0.3.60 — the
-- one-time purge of everything learned before the attribution fix
-- and the Probe note its record renders).
--
-- THE RULES, as adopted (grid-verified before the build):
--   * SELF-OBSERVED. floor[word] is the largest live pool word seen in
--     an UNBUFFED totals snapshot — buffed reads would bake a buff
--     into every later verdict, and a secret read teaches nothing.
--     Nothing is sourced from a table of expected values; there is no
--     per-level chart, by doctrine (no unsourced numbers).
--     (v0.3.57: "unbuffed" is now judged PER WORD, on residue — the
--     snapshot's read for the word, minus the gear attribution, minus
--     the known flat auras (the camp benefits, treated like gear).
--     The old wholesale test could never pass on this client, whose
--     UnitStat buff columns carry the gear sums themselves. See THE
--     GATE in the learner.)
--   * PER SPEC. The store keys class:weightsKey -> level -> word,
--     because the same character plays more than one spec (the owner
--     plays Ret and Holy on one paladin): a Retribution best must
--     never floor a Holy judgement. This DB is per-character already
--     (SavedVariablesPerCharacter), so the character key is free.
--   * WARM-UP. A level with no table of its own inherits the nearest
--     lower level's table; a snapshot at the new level then replaces
--     entries per word only where it exceeds what is held — a weaker
--     read never lowers a floor.
--   * PRESENT WORDS ONLY. The provider hands Verdict entries; the
--     application (Verdict.applyPoolFloors) raises only words the live
--     pool carries. No floor is materialised for an absent word.
do
	local function fmtNum(n)
		if type(n) ~= "number" then return tostring(n) end
		if n == math.floor(n) then return string.format("%d", n) end
		return string.format("%.1f", n)
	end

	-- THE ONE-TIME PURGE (v0.3.60-beta, Jeremy's order, Dec 5, 2026).
	-- Floors learned under v0.3.57/.58 were learned through the broken
	-- gear attribution (the base-template read the .59 build replaced):
	-- its sums explained about half the columns they claimed to, so a
	-- word could sit in this store at a value the character never
	-- carried, and the store itself cannot tell a sound entry from a
	-- poisoned one. The only honest repair is to clear the WHOLE store
	-- once — anything already in it predates the fixed read, and
	-- anything sound is re-learned on the next clean snapshot. The
	-- purge runs from the PLAYER_LOGIN arm, and ONLY there: not at
	-- file scope (SavedVariables replace the load-time default
	-- table, so a file-scope purge could run against the default
	-- and be replaced along with it), and never from this store's
	-- readers — the provider below is consulted INSIDE judgements,
	-- and a judgement must write nothing (the healer-weapon seam's
	-- law, pinned by its spec's section F). Login precedes every
	-- scan, learn and judgement the client can make, so no path
	-- reaches the old floors first. The record it leaves
	-- (ChestAdvisorDB.poolFloorPurge — the version, the date, and
	-- how many profile tables / words were cleared) is what makes
	-- it one-time, and the Probe renders the record while it
	-- stands: a silent clear would be indistinguishable from the
	-- silent refusals this section exists to end.
	local purgeChecked = false
	local function purgeStamp()
		local d, t = rawget(_G, "date"), rawget(_G, "time")
		if type(d) == "function" and type(t) == "function" then
			local ok, s = pcall(d, "%Y-%m-%d %H:%M:%S", t())
			if ok and type(s) == "string" then return s end
		end
		return nil
	end
	local function purgePoolFloorsOnce()
		if purgeChecked then return end
		if type(ChestAdvisorDB) ~= "table" then return end
		purgeChecked = true
		if ChestAdvisorDB.poolFloorPurge ~= nil then return end
		local store = ChestAdvisorDB.poolFloors
		local profiles, words = 0, 0
		if type(store) == "table" then
			for _, prof in pairs(store) do
				if type(prof) == "table" then
					profiles = profiles + 1
					for _, tbl in pairs(prof) do
						if type(tbl) == "table" then
							for _ in pairs(tbl) do words = words + 1 end
						end
					end
				end
			end
		end
		ChestAdvisorDB.poolFloors = nil
		ChestAdvisorDB.poolFloorPurge = {
			by = "v0.3.60-beta",
			when = purgeStamp(),
			profiles = profiles,
			words = words,
		}
	end
	-- Published for the PLAYER_LOGIN arm and the specs.
	ChestAdvisor._purgePoolFloorsOnce = purgePoolFloorsOnce

	-- The Probe's purge note, rendered from the record: what was
	-- removed, when, and by which build. Silent when nothing was
	-- removed — a fresh install has nothing to explain — while the
	-- record itself stands in the DB either way, which is what keeps
	-- the purge one-time across relogs.
	local function poolFloorPurgeLine()
		if type(ChestAdvisorDB) ~= "table" then return nil end
		local rec = ChestAdvisorDB.poolFloorPurge
		if type(rec) ~= "table" then return nil end
		local words = tonumber(rec.words) or 0
		if words <= 0 then return nil end
		local profiles = tonumber(rec.profiles) or 0
		return string.format(
			"pool floors: cleared once by %s (floors learned before the attribution fix were unreliable)"
			.. " — %d entr%s in %d profile table%s removed%s",
			tostring(rec.by or "v0.3.60-beta"),
			words, (words == 1) and "y" or "ies",
			profiles, (profiles == 1) and "" or "s",
			(type(rec.when) == "string") and (" on " .. rec.when) or "")
	end

	local function floorStore(create)
		if type(ChestAdvisorDB) ~= "table" then return nil end
		local s = ChestAdvisorDB.poolFloors
		if type(s) ~= "table" then
			if not create then return nil end
			s = {}
			ChestAdvisorDB.poolFloors = s
		end
		return s
	end

	local function profileKey(classKey, weightsKey)
		if type(classKey) ~= "string" or type(weightsKey) ~= "string" then return nil end
		return classKey .. ":" .. weightsKey
	end

	-- THE LAST LEARN ATTEMPT (v0.3.56, the owner's ask). Every learn
	-- attempt — the learner's exits and _totals' refused reads alike —
	-- leaves one line here: when it happened, and what it did or why
	-- it was skipped, specifically enough to diagnose the next failure
	-- from a screenshot. Runtime only, never saved: a /reload starts
	-- it over, and the line then says "none yet this session" rather
	-- than letting a stale line pose as this session's evidence. The
	-- record exists because v0.3.55 shipped a learner that refused
	-- silently on every read of a live session (the key defect, in
	-- the learner's own note below) and nothing anywhere said so.
	local lastAttempt = nil
	local function attemptClock()
		local d, t = rawget(_G, "date"), rawget(_G, "time")
		if type(d) == "function" and type(t) == "function" then
			local ok, s = pcall(d, "%H:%M:%S", t())
			if ok and type(s) == "string" then return s end
		end
		if type(GetTime) == "function" then
			local ok, s = pcall(GetTime)
			if ok and type(s) == "number" then
				return string.format("%.0fs into the session", s)
			end
		end
		return "this session"
	end
	local function recordAttempt(text)
		lastAttempt = { when = attemptClock(), text = text }
	end
	-- _totals' refused reads land here (a nil snapshot never reaches
	-- the learner, but it is still an attempt with a reason).
	function ChestAdvisor._notePoolFloorSkip(why)
		recordAttempt("skipped — " .. tostring(why))
	end
	-- The Probe's diagnostic line; also the tail of _poolFloorLines.
	function ChestAdvisor._poolFloorDiag()
		if lastAttempt == nil then
			return "pool floor, last learn attempt: none yet this session"
				.. " — no fresh totals read has reached the learner"
		end
		return string.format("pool floor, last learn attempt (%s): %s",
			lastAttempt.when, lastAttempt.text)
	end

	-- The learner. Called from _totals on every fresh read (and by the
	-- specs with an explicit spec); learns from a non-secret snapshot
	-- into the table for the spec in force at the snapshot's own
	-- level — per word, through THE GATE below (v0.3.57: a word
	-- learns when nothing unexplained modifies it; the old
	-- whole-snapshot unbuffed test is the legacy fallback for a
	-- snapshot carrying no attribution surface). Every exit returns
	-- its outcome line for the attempt record above — a silent
	-- return is what let the v0.3.55 defect run for a whole live
	-- session.
	--
	-- THE KEY (the v0.3.55 defect, diagnosed Dec 5, 2026). The store
	-- key's spec half is Verdict.weightsKeyFor(spec) — the key
	-- profileFor itself prices by — NOT the raw spec.weightsKey. A
	-- spec built on buildSpec's fallback path carries no weightsKey
	-- at all (its profile resolves through the client-role / folded
	-- aliases), so the old derivation answered nil for exactly those
	-- characters: every snapshot of the owner's live .55 session was
	-- refused at the key while his verdicts, priced through the
	-- aliases, read correctly — and the Probe's reset, building its
	-- key from the word the player typed, reported the empty store
	-- as though the writer had ever been able to write there. Writer
	-- and reader now share the one derivation.
	local function learnPoolFloorsImpl(totals, spec)
		if type(totals) ~= "table" then
			return "skipped — no totals snapshot was handed over"
		end
		if totals.secret == true then
			return "skipped — the totals are secret:"
				.. " the client would not hand them over"
		end
		-- (v0.3.57) The buffed flag no longer refuses the snapshot
		-- wholesale: the gate is per word and sits below, where the
		-- live pool is in hand — see THE GATE. totals.buffed keeps
		-- its meaning for the verdict side's warning; the learner
		-- reads the attribution surface (statColumns / gearStats /
		-- auras) the read now carries, and only a snapshot WITHOUT
		-- that surface (a hand-built totals in a spec, never a live
		-- read) falls back to the flag's old all-or-nothing answer.
		if type(totals.stats) ~= "table" then
			return "skipped — the snapshot carried no stat table"
		end
		if not (Verdict and type(Verdict.poolFromTotals) == "function") then
			return "skipped — the comparator is not loaded"
		end
		if type(spec) ~= "table" then
			local ok, s = pcall(buildSpec)
			if ok and type(s) == "table" then spec = s end
		end
		if type(spec) ~= "table" then
			return "skipped — no spec could be built for this character"
		end
		local weightsKey = (type(Verdict.weightsKeyFor) == "function")
			and Verdict.weightsKeyFor(spec) or spec.weightsKey
		local key = profileKey(spec.class, weightsKey)
		if key == nil then
			return string.format(
				"skipped — no profile key for this spec (class %s, client role %s,"
				.. " order word %s): the floor has nowhere to file this character",
				tostring(spec.class), tostring(spec.clientRole), tostring(spec.role))
		end
		local level = tonumber(totals.level) or tonumber(spec.level)
		if type(level) ~= "number" or level <= 0 then
			return "skipped — the snapshot carried no usable level"
		end
		-- No spec argument: the LIVE pool. Learning must never read a
		-- floored pool back into the store as if it were observed.
		local pool = Verdict.poolFromTotals(totals)
		if type(pool) ~= "table" then
			return "skipped — the snapshot produced no pool"
		end
		-- ── THE GATE (v0.3.57, the owner's ruling, Dec 5) ───────────
		-- PER WORD, ON RESIDUE. The old gate refused the whole
		-- snapshot when any UnitStat positive-buff column was
		-- nonzero — and on this client the column carries the
		-- character's GEAR sums (his live read: Stamina column +63
		-- under camp benefits worth +9), so the gate could never
		-- pass on a geared character, in a town or out of one. The
		-- gate now asks, for each pool word separately, whether
		-- anything UNEXPLAINED modifies it:
		--   residue = (the read that carries the word)
		--             − (the gear attribution for the word)
		--             − (the known flat auras' contribution)
		-- A residue of zero (or less — an over-attributed column
		-- hides nothing) is clean. A positive residue — an unknown
		-- buff, a set bonus the item read cannot see, a percentage
		-- talent if this client ever puts one in the column — holds
		-- THAT word back and is named on the attempt line; the
		-- clean words still learn. The TALENT QUESTION, settled as
		-- far as this client lets code settle it: the owner's live
		-- columns decompose EXACTLY as gear + the camp flats on all
		-- three gated stats (Stamina 54+9, Intellect 77+9, Spirit
		-- 50+9+19) — no percentage component is measurable in them,
		-- and no per-talent rank read exists on this client to
		-- attribute one by. So no talent handling is built: a
		-- percentage contribution, if one ever lands in a column,
		-- is indistinguishable from an unknown buff and takes the
		-- same conservative answer — that word held back, the
		-- residue named. Fail-closed, and diagnosable.
		--
		-- THE WORDS AND THEIR READS. The five primaries read their
		-- UnitStat column; Healing reads GetSpellBonusHealing
		-- against the gear's Healing + SpellPower (spell power
		-- feeds healing; no attribute buff touches the bonus read,
		-- which is why the Holy Healing floor learns with camp up —
		-- the owner's own point); SpellDamage reads the +damage
		-- read against the gear's SpellDamage + SpellPower. Armor
		-- reads its column (effective − base) and RIDES the
		-- snapshot: its decomposition is the least proven of the
		-- set, so it learns only when every other word is clean
		-- too. A word this gate has no read for is held back — the
		-- gate does not guess.
		--
		-- KNOWN FLAT AURAS are treated like gear: subtracted by
		-- name when present, and the value LEARNED is the live pool
		-- with the aura's flat taken back off — attribution never
		-- bakes a buff into a floor. The table is the whole list;
		-- anything else leaves residue. The camp benefits are the
		-- owner's case: they cannot be cancelled and they refresh
		-- in towns, so a skip-only gate would rarely learn at all.
		-- The client may expose them as two auras or as the one
		-- combined "Camp Benefits" (the title on his buff tooltip);
		-- both shapes are keyed, to the same flat set, and the
		-- combined name covers the two singles if both ever show.
		local learnValues, heldParts, attributedText = nil, nil, nil
		if type(totals.statColumns) == "table" then
			local gear = (type(totals.gearStats) == "table")
				and totals.gearStats or {}
			if totals.gearComplete == false then
				-- (v0.3.59) A DISTINCT outcome from "stats modified":
				-- the snapshot may be perfectly clean — it is the
				-- ATTRIBUTION that failed, so the line says that,
				-- with the slot and cause the read recorded, instead
				-- of blaming the character's buffs. (The .57 wording
				-- also claimed a worn item "could not be read" for
				-- what was usually a read that answered too little.)
				return "skipped — attribution incomplete: "
					.. tostring(totals.gearIncompleteWhy
						or "a worn item's stats could not be read")
					.. " — this snapshot cannot be proven clean"
			end
			local LUTE = { Strength = 9, Agility = 9, Stamina = 9,
				Intellect = 9, Spirit = 9, Armor = 211 }
			local BANNER = { Spirit = 19 }
			local CAMP = { Strength = 9, Agility = 9, Stamina = 9,
				Intellect = 9, Spirit = 28, Armor = 211 }
			local present = {}
			if type(totals.auras) == "table" then
				for _, n in ipairs(totals.auras) do present[n] = true end
			end
			local auraFlat, shows = {}, {}
			local function attribute(flat, names)
				for w, v in pairs(flat) do
					auraFlat[w] = (auraFlat[w] or 0) + v
				end
				for _, n in ipairs(names) do shows[#shows + 1] = n end
			end
			if present["Camp Benefits"] then
				attribute(CAMP, { "Enchanted Lute", "Faction Banner" })
			else
				if present["Enchanted Lute"] then
					attribute(LUTE, { "Enchanted Lute" })
				end
				if present["Faction Banner"] then
					attribute(BANNER, { "Faction Banner" })
				end
			end
			if #shows > 0 then
				attributedText = "camp benefits attributed ("
					.. table.concat(shows, ", ") .. ")"
			end
			local function gearSum(...)
				local s = 0
				for _, w in ipairs({ ... }) do
					s = s + (tonumber(gear[w]) or 0)
				end
				return s
			end
			learnValues, heldParts = {}, {}
			local heldResidue = {}
			local function judge(word, read, attributed, flat)
				if type(read) ~= "number" then
					heldResidue[word] = "no read to attribute it against"
					return
				end
				local residue = read - attributed - (flat or 0)
				if residue > 0 then
					heldResidue[word] = string.format(
						"residue +%s after gear and known auras",
						fmtNum(residue))
				else
					learnValues[word] =
						(pool[word] or 0) - (flat or 0)
				end
			end
			local armorHeld = nil
			for word in pairs(pool) do
				if word == "Strength" or word == "Agility"
					or word == "Stamina" or word == "Intellect"
					or word == "Spirit" then
					judge(word, totals.statColumns[word],
						gearSum(word), auraFlat[word])
				elseif word == "Healing" then
					judge(word, tonumber(totals.bonusHealing),
						gearSum("Healing", "SpellPower"), nil)
				elseif word == "SpellDamage" then
					judge(word, tonumber(totals.bonusDamage),
						gearSum("SpellDamage", "SpellPower"), nil)
				elseif word == "Armor" then
					armorHeld = word -- decided after the other words
				else
					heldResidue[word] =
						"no governing check the gate can run"
				end
			end
			if armorHeld ~= nil then
				local othersHeld = false
				for _ in pairs(heldResidue) do othersHeld = true break end
				if othersHeld then
					heldResidue.Armor =
						"held back with the snapshot (another word"
						.. " carries an unexplained modification)"
				else
					judge("Armor", tonumber(totals.armorColumn),
						gearSum("Armor"), auraFlat.Armor)
				end
			end
			local heldWords = {}
			for w in pairs(heldResidue) do heldWords[#heldWords + 1] = w end
			table.sort(heldWords)
			for _, w in ipairs(heldWords) do
				heldParts[#heldParts + 1] =
					string.format("%s %s", w, heldResidue[w])
			end
			local anyClean = false
			for _ in pairs(learnValues) do anyClean = true break end
			if not anyClean and #heldParts > 0 then
				return "skipped — stats modified ("
					.. table.concat(heldParts, ", ") .. ")"
			end
		elseif totals.buffed == true then
			-- The legacy fallback (a snapshot with no attribution
			-- surface): the flag's old all-or-nothing answer, with
			-- the tripping stats named as v0.3.56 named them.
			local named = nil
			if type(totals.buffedStats) == "table" then
				local parts = {}
				for _, b in ipairs(totals.buffedStats) do
					if type(b) == "table" and type(b.word) == "string" then
						parts[#parts + 1] = string.format(
							"%s buff column +%s", b.word, fmtNum(tonumber(b.pos) or 0))
					end
				end
				if #parts > 0 then named = table.concat(parts, ", ") end
			end
			return "skipped — stats modified ("
				.. (named or "a priced stat carries a buff") .. ")"
		end
		local store = floorStore(true)
		if store == nil then
			return "skipped — the per-character store is not available"
		end
		local prof = store[key]
		if type(prof) ~= "table" then prof = {} store[key] = prof end
		local tbl = prof[level]
		if type(tbl) ~= "table" then
			-- A new level's table starts from what it would inherit
			-- (the warm-up rule): the snapshot then replaces entries
			-- per word only where it EXCEEDS the inherited value, so
			-- a weaker first read at the new level — the Wolfsbane
			-- state at 32 against an inherited 36 — never lowers a
			-- floor. Inherited entries keep their own learned-at
			-- level: the display names where the best was seen.
			tbl = {}
			prof[level] = tbl
			local best = nil
			for lv in pairs(prof) do
				if type(lv) == "number" and lv < level
					and (best == nil or lv > best) then
					best = lv
				end
			end
			if best ~= nil and type(prof[best]) == "table" then
				for w, e in pairs(prof[best]) do
					if type(e) == "table" and type(e.v) == "number" then
						tbl[w] = { v = e.v, at = tonumber(e.at) or best }
					end
				end
			end
		end
		-- The words that may learn, at the values they may learn:
		-- the gate's table on the attribution path (known auras
		-- already taken back off), the live pool itself on the
		-- legacy path.
		local learnSource = learnValues or pool
		local changed = {}
		for word, value in pairs(learnSource) do
			if type(value) == "number" then
				local e = tbl[word]
				if type(e) ~= "table" or type(e.v) ~= "number" or value > e.v then
					tbl[word] = { v = value, at = level }
					changed[#changed + 1] =
						string.format("%s %s", word, fmtNum(value))
				end
			end
		end
		table.sort(changed)
		local held = 0
		for _ in pairs(tbl) do held = held + 1 end
		-- An attempt that taught nothing AND had words refused is a
		-- skip, and headlines as one — the same "skipped — stats
		-- modified" shape as the gate's own all-words-held return,
		-- naming the residues. (A clean read that merely beats
		-- nothing is a learned attempt and says so below.)
		if #changed == 0 and type(heldParts) == "table" and #heldParts > 0 then
			return "skipped — stats modified ("
				.. table.concat(heldParts, ", ") .. ")"
		end
		local head = string.format("learned for %s @%s", key, fmtNum(level))
		if attributedText ~= nil then
			head = head .. " — " .. attributedText
		end
		local tail = ""
		if type(heldParts) == "table" and #heldParts > 0 then
			tail = "; held back: " .. table.concat(heldParts, ", ")
		end
		if #changed > 0 then
			return string.format(
				"%s — new best: %s (%d word%s held)%s",
				head, table.concat(changed, ", "),
				held, (held == 1) and "" or "s", tail)
		end
		return string.format(
			"%s — nothing beat the floors already held (%d word%s)%s",
			head, held, (held == 1) and "" or "s", tail)
	end

	-- The published learner: the impl above, with its outcome recorded
	-- on the attempt line — including the outcome "the learner itself
	-- failed", which the _totals pcall used to swallow whole.
	function ChestAdvisor._learnPoolFloors(totals, spec)
		local ok, text = pcall(learnPoolFloorsImpl, totals, spec)
		if ok and type(text) == "string" then
			recordAttempt(text)
		else
			recordAttempt("skipped — the learn attempt itself failed: "
				.. tostring(text))
		end
	end

	-- The provider Verdict.poolFromTotals consults: the entries for
	-- (class, weightsKey, level) — the level's own table, or the
	-- nearest lower level's under the warm-up rule — as
	-- { [word] = { value = <best>, level = <level learned at> } }.
	local function poolFloorEntries(classKey, weightsKey, level)
		local key = profileKey(classKey, weightsKey)
		level = tonumber(level)
		if key == nil or level == nil then return nil end
		local store = floorStore(false)
		local prof = (type(store) == "table") and store[key] or nil
		if type(prof) ~= "table" then return nil end
		local tbl = prof[level]
		if type(tbl) ~= "table" then
			local best = nil
			for lv in pairs(prof) do
				if type(lv) == "number" and lv < level
					and (best == nil or lv > best) then
					best = lv
				end
			end
			if best == nil then return nil end
			tbl = prof[best]
		end
		if type(tbl) ~= "table" then return nil end
		local out = nil
		for word, e in pairs(tbl) do
			if type(e) == "table" and type(e.v) == "number" then
				out = out or {}
				out[word] = { value = e.v, level = tonumber(e.at) }
			end
		end
		return out
	end
	if Verdict and type(Verdict) == "table" then
		Verdict.poolFloorProvider = poolFloorEntries
	end
	-- Published for the specs: the same resolution the provider runs.
	ChestAdvisor._poolFloorEntries = poolFloorEntries

	-- The Probe table: one line per profile and level, words sorted,
	-- each with the level it was learned at.
	function ChestAdvisor._poolFloorLines()
		local store = floorStore(false)
		local lines = {}
		if type(store) ~= "table" then
			lines[1] = "pool floors: none learned yet — verdicts use live pools"
			local purgeLine = poolFloorPurgeLine()
			if purgeLine ~= nil then lines[#lines + 1] = purgeLine end
			lines[#lines + 1] = ChestAdvisor._poolFloorDiag()
			return lines
		end
		local keys = {}
		for k in pairs(store) do keys[#keys + 1] = k end
		table.sort(keys)
		local any = false
		for _, key in ipairs(keys) do
			local prof = store[key]
			if type(prof) == "table" then
				local levels = {}
				for lv in pairs(prof) do
					if type(lv) == "number" then levels[#levels + 1] = lv end
				end
				table.sort(levels)
				for _, lv in ipairs(levels) do
					local tbl = prof[lv]
					if type(tbl) == "table" then
						local words = {}
						for w in pairs(tbl) do words[#words + 1] = w end
						table.sort(words)
						local parts = {}
						for _, w in ipairs(words) do
							local e = tbl[w]
							if type(e) == "table" and type(e.v) == "number" then
								parts[#parts + 1] = string.format("%s %s (at %s)",
									w, fmtNum(e.v), fmtNum(tonumber(e.at) or lv))
							end
						end
						if #parts > 0 then
							any = true
							lines[#lines + 1] = string.format("pool floors %s @%s: %s",
								key, fmtNum(lv), table.concat(parts, ", "))
						end
					end
				end
			end
		end
		if not any then
			lines[1] = "pool floors: none learned yet — verdicts use live pools"
		end
		-- The one-time purge's note (v0.3.60) rides above the attempt
		-- line, from its DB record — it survives relogs exactly as
		-- long as the record does.
		local purgeLine = poolFloorPurgeLine()
		if purgeLine ~= nil then lines[#lines + 1] = purgeLine end
		-- The last learn attempt rides the same surface (v0.3.56):
		-- when it happened, and what it did or why it was skipped.
		lines[#lines + 1] = ChestAdvisor._poolFloorDiag()
		return lines
	end

	-- The per-spec reset: clears ONLY the named profile's tables (all
	-- its levels) for this character. The word the player types is the
	-- spec's weights key (holy, ret, prot_defensive, ...); the class is
	-- the character's own, so a reset can never reach another class's
	-- floors. Returns the lines for the caller to print.
	function ChestAdvisor._resetPoolFloors(weightsKey)
		if type(weightsKey) ~= "string" or weightsKey == "" then
			return { "pool floors: name the spec to reset (e.g. probe reset holy)" }
		end
		local classKey = nil
		local ok, spec = pcall(buildSpec)
		if ok and type(spec) == "table" then classKey = spec.class end
		if type(classKey) ~= "string" and type(UnitClass) == "function" then
			local _, ck = UnitClass("player")
			classKey = ck
		end
		local key = profileKey(classKey, weightsKey)
		if key == nil then return { "pool floors: could not resolve this character's class" } end
		local store = floorStore(false)
		if type(store) ~= "table" or type(store[key]) ~= "table" then
			return { string.format("pool floors: nothing learned for %s — nothing to reset", key) }
		end
		local n = 0
		for _ in pairs(store[key]) do n = n + 1 end
		store[key] = nil
		return { string.format("pool floors: reset %s (%d level table%s cleared)",
			key, n, (n == 1) and "" or "s") }
	end
end

-- ---- Level and skill triggers (perf audit R4) -------------------------------
--
-- THE BURST THIS REMOVES. SKILL_LINES_CHANGED fires on EVERY skill point —
-- weapon and profession alike — and the old arm invalidated and rescanned
-- in the same beat: crafting twenty items was twenty full re-judges of
-- every bag item, though no profession rank moves any number the stat
-- model reads. PLAYER_LEVEL_UP rode the same arm and paid the same
-- instant cost.
--
-- THE RULE NOW. Both events schedule ONE debounced pass (about a second,
-- re-armed rather than stacked, generation-guarded like the totals pass;
-- a level event inside a skill burst still forces the pass, via
-- skillForced). A level change always invalidates in the pass — the level
-- feeds the model, the totals and the item gates, and there is nothing to
-- prove. A skill change invalidates only when the pass can see a rank move
-- on a skill line that is NOT one of the character's professions: weapon
-- lines are the verdict-relevant ones (card t_ee6dec52 names weapon skill
-- one of the four invalidation triggers), and this client exposes no
-- weapon-line flag the code can cite, so "not a profession" is the
-- provable form of the rule. Any other unattributable change — a new line,
-- a vanished line, a secret rank, an unreadable list, no baseline yet —
-- fails closed and invalidates, exactly as the old arm did.
--
-- THE PROFESSION STAND-DOWN, AND ITS ONE EXCEPTION. A pass whose only
-- deltas are profession ranks does not invalidate: no epoch bump, no memo
-- clear. But it DOES still scan. A profession rank is not an input to
-- the stat model, yet it IS an input to eligibility: canUse() asks
-- C_PlayerInfo.CanUseItem, and that answer checks an item's required
-- skill — engineering goggles that need Engineering 200 are refused at
-- 199 and usable at 200. The eligibility answer rides in the judge key
-- (_judgeKey), so a scan with the memo intact re-judges exactly the rows
-- whose eligibility flipped and serves every other row from the memo.
-- Standing down WITHOUT the scan would strand a just-crossed row on its
-- stored "can't use" answer until some unrelated event rescanned.
--
-- The skill surface is the client's own C_SkillInfo (the bare
-- GetNumSkillLines / GetSkillLineInfo globals do not exist on Forever),
-- and a profession is identified by the canonical skill-line ID
-- GetProfessionInfo returns seventh — never by a localised name. The
-- reader accepts the documented field spellings and treats any other
-- shape as unreadable: a shape it cannot parse is a proof it cannot make.
local skillGen = 0
local skillForced = false
local skillProof = nil -- { ranks = { [skillLineID] = rank }, profs = { [skillLineID] = true } }

local function readSkillRanks()
	local cs = rawget(_G, "C_SkillInfo")
	if type(cs) ~= "table" or type(cs.GetNumSkillLines) ~= "function"
		or type(cs.GetSkillLineInfo) ~= "function" then
		return nil
	end
	local okN, n = pcall(cs.GetNumSkillLines)
	if not okN or type(n) ~= "number" or n < 0 then return nil end
	local ranks = {}
	for i = 1, n do
		local ok, info = pcall(cs.GetSkillLineInfo, i)
		if not ok or type(info) ~= "table" then return nil end
		local id = info.skillLineID or info.skillLineId or info.id
		local rank = info.rank or info.skillRank
		if type(id) ~= "number" or type(rank) ~= "number" then return nil end
		if safeIsSecret(id) or safeIsSecret(rank) then return nil end
		ranks[id] = rank
	end
	if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then
		return nil
	end
	local res = { pcall(GetProfessions) }
	if not res[1] then return nil end
	local profs = {}
	-- GetProfessions returns a fixed handful of slots (two primaries, then
	-- the secondaries); walk a fixed range, because the returns carry nils
	-- and a length operator over a holed table is not a count.
	for i = 2, 8 do
		local idx = res[i]
		if type(idx) == "number" then
			local out = { pcall(GetProfessionInfo, idx) }
			if not out[1] then return nil end
			-- The pcall flag shifts the returns by one: out[8] is the
			-- seventh return, the canonical skill-line ID.
			local lineID = out[8]
			if type(lineID) ~= "number" or safeIsSecret(lineID) then
				return nil
			end
			profs[lineID] = true
		end
	end
	return { ranks = ranks, profs = profs }
end

local function skillChangeIsProfessionOnly(prev, now)
	for id, r in pairs(now.ranks) do
		if prev.ranks[id] ~= r and not (now.profs[id] or prev.profs[id]) then
			return false
		end
	end
	for id in pairs(prev.ranks) do
		if now.ranks[id] == nil and not (now.profs[id] or prev.profs[id]) then
			return false
		end
	end
	return true
end

ChestAdvisor._invalidateSkillOrLevel = function(why)
	skillGen = skillGen + 1
	local myGen = skillGen
	if why == "PLAYER_LEVEL_UP" then skillForced = true end
	local function pass()
		if myGen ~= skillGen then return end
		local forced = skillForced
		skillForced = false
		local now = readSkillRanks()
		if now ~= nil then
			if not forced and skillProof ~= nil
				and skillChangeIsProfessionOnly(skillProof, now) then
				skillProof = now
				-- No invalidation — the model's inputs provably did not
				-- move — but the scan still runs: eligibility may have
				-- (see the header). The memo keys carry the eligibility
				-- answer, so only a flipped row is re-judged.
				if type(ChestAdvisor.scan) == "function" then
					ChestAdvisor.scan()
				end
				return
			end
			skillProof = now
		end
		ChestAdvisor._invalidateJudgements(why)
		if type(ChestAdvisor.scan) == "function" then
			ChestAdvisor.scan()
		end
	end
	if C_Timer and type(C_Timer.After) == "function" then
		-- One second, on purpose: skill points arrive one per craft,
		-- seconds apart, and every event re-arms the window, so a whole
		-- crafting burst coalesces into a single pass. The pass reads
		-- only the state it finds when it fires, so the window's length
		-- costs nothing in correctness — it shapes the burst, it is not
		-- a timing guarantee.
		C_Timer.After(1.0, pass)
	else
		pass()
	end
end

-- ---- The engine's disclosure clause (card t_6f0c7eaf) ------------------------
--
-- Verdict.compareWeapon appends its "here is what I could not price" clause to
-- the REASON as ONE trailing parenthetical:
--
--     "upgrade: better on Healing — the weighted gain outweighs the Intellect
--      loss (judged, with an unpriced on-hit effect and an unpriced enchant on
--      the equipped weapon)"
--
-- It is the ENGINE's sentence, so no renderer may re-spell it and no renderer
-- may drop it. Two of the three renderers below build their own headline
-- instead of printing `reason` whole — the UPGRADE one (describeUpgradeParts)
-- and the TRADE_OFF one — and both used to lose the clause that way, while the
-- plain-reason branch kept it. That is exactly the owner's live report: the
-- same pair disclosed the fact in one hover direction and swallowed it in the
-- other.
--
-- So EVERY path asks this one helper and appends what it returns. The clause is
-- SPLIT OFF the reason — never rebuilt from row fields — so the two renderers
-- cannot disagree about the wording of one fact.
--
-- Returns `sentence` (the reason without the clause) and `clause` (the engine's
-- exact bytes, including the leading space; "" when the reason carries none, so
-- every line without a clause stays byte-identical to before).
local DISCLOSURE_LEAD = " (judged, with "
local function disclosureClause(reason)
	if type(reason) ~= "string" then return reason, "" end
	-- The LAST occurrence is the trailing one: the engine appends the clause
	-- after whatever the comparator already said.
	local start
	local pos = 1
	while true do
		local i = reason:find(DISCLOSURE_LEAD, pos, true)
		if i == nil then break end
		start = i
		pos = i + 1
	end
	if start == nil then return reason, "" end
	local clause = reason:sub(start)
	-- It is ONE parenthetical and it ends the sentence. A reason that merely
	-- mentions the lead inside a longer sentence is not a clause to split off.
	if clause:sub(-1) ~= ")" then return reason, "" end
	if clause:sub(1, -2):find(")", 1, true) then return reason, "" end
	return reason:sub(1, start - 1), clause
end
-- Published for the card's own harness: the SPLIT is the thing under test, and a
-- test that re-implemented it would prove nothing about the shipped display.
ChestAdvisor._disclosureClause = disclosureClause

-- The A3 sentence (card t_f60a908b): the tail Verdict.evaluate appends to a
-- ladder reason when the Tank authority refused a WORD (moves_unpriced), e.g.
--     " — judged by priority — intellect not measured for tanks"
-- Like the disclosure clause above, it is the ENGINE's sentence: split it OFF
-- the reason here so a renderer that rebuilds the headline (the weighted
-- branch, describeUpgradeParts, the TRADE_OFF ordinal tail) can append the
-- exact bytes, and the ordinal branches that print the reason whole keep it
-- once rather than twice.
-- Returns `sentence` (with its leading space; "" when the reason carries none)
-- and `base` (the reason without it).
local FALLBACK_LEAD = " — judged by priority — "
-- S3 (card t_9698ee5d): the Healer authority's A3 sentence ends the same
-- way with its own words (`... not measured for healers`), so it is split
-- off too — one line beside the tank pattern, one sentence on the line.
local FALLBACK_TAILS = {
	" not measured for tanks",
	" not measured for healers",
	-- S3 caster (card t_57da37c2): the Caster authority's A3 sentence ends
	-- the same way with its own words (`... not measured for casters`).
	" not measured for casters",
	-- S3 physical (card t_7e97b703): the Physical authority's A3 sentence
	-- ends the same way with its own family words (`... not measured for
	-- physical DPS`, director ruling F8).
	" not measured for physical DPS",
}
local function fallbackSentence(reason)
	if type(reason) ~= "string" then return "", reason end
	local start
	local pos = 1
	while true do
		local i = reason:find(FALLBACK_LEAD, pos, true)
		if i == nil then break end
		start = i
		pos = i + 1
	end
	if start == nil then return "", reason end
	local tail = reason:sub(start)
	local matched = nil
	for _, suffix in ipairs(FALLBACK_TAILS) do
		if tail:sub(-#suffix) == suffix then matched = suffix break end
	end
	if matched == nil then return "", reason end
	local label = tail:sub(#FALLBACK_LEAD + 1, -#matched - 1)
	if label == "" or label:find(FALLBACK_LEAD, 1, true) ~= nil then
		return "", reason
	end
	return tail, reason:sub(1, start - 1)
end
ChestAdvisor._fallbackSentence = fallbackSentence

-- Phase 2B: the pair's stat tables, the way the verdict read them — setBlockPlan
-- + parseSide + the crossing-tier fold in ONE call (Verdict.pairStatTables), so
-- a tooltip arithmetic line can never print numbers the verdict did not judge.
-- Falls back to the per-side statTable reads when the comparator predates
-- pairStatTables (a re-pin that moved it costs the set tag, not the tooltip).
local function pairTablesFor(candLines, wornLines, api)
	if type(Verdict.pairStatTables) == "function" then
		local cand, eq, plan = Verdict.pairStatTables(candLines, wornLines, api)
		return cand, eq, plan
	end
	local cand = Verdict.statTable(candLines, "candidate", api and api.candidate or nil)
	local eq   = Verdict.statTable(wornLines, "worn", api and api.worn or nil)
	return cand, eq, nil
end

-- The compact tag the detail arithmetic line carries whenever priced set stats
-- are present: " (incl. -10 Int from (3) Set)". "" on every other pair, so a
-- non-set or zero-delta tooltip line is byte-identical.
local function setBonusDetailTag(plan)
	if type(plan) ~= "table" then return "" end
	if not (Verdict and type(Verdict.setBonusTag) == "function") then return "" end
	return Verdict.setBonusTag(Verdict.setBonusRecord(plan)) or ""
end

-- The explanation for an UPGRADE row: the arithmetic the card asks for, e.g.
--     better on Strength (+2 Str, -1 Sta vs Barkeeper's Cloak)
-- The stat word is read out of the row's OWN reason (evaluate's two win shapes:
-- "upgrade: better on <Word>" and the armour tiebreak "upgrade: more <Word> (c
-- vs e)"), so the tooltip and the verdict cannot disagree about WHY. The numbers
-- are the two sides' parsed stat tables subtracted — read values, never weights.
local function describeUpgradeParts(row, order, profile)
	local reason = type(row.reason) == "string" and row.reason or "upgrade"
	-- (card t_f60a908b) The A3 sentence ends the reason, not the headline's
	-- "better on <Word>" sentence; split it off before the comparator
	-- patterns read the reason and carry it back at the end of every return.
	local fallback, reasonBase = fallbackSentence(reason)
	-- (card t_6f0c7eaf) The engine's disclosure clause is split OFF the reason
	-- first, and every head this function returns carries it back at the end.
	-- This path builds its own "better on <Word>" sentence, and before the
	-- helper existed that sentence WAS the headline — so the clause the
	-- comparator appended to `reason` was thrown away here.
	local sentence, clause = disclosureClause(reasonBase)
	-- The comparator's own reason carries an "upgrade: " lead-in that reads as a
	-- stutter once the headline already says "Upgrade — ". Strip it for DISPLAY
	-- only; the row's stored `reason` is untouched (the Upgrades tab, the
	-- disagreement log and the diag all read the stored string, not this).
	local shown = sentence:gsub("^%s*upgrade:%s*", "")
	-- Nothing worn on the other side (an empty slot, or the empty member of a
	-- finger/trinket pair): the row's own reason already says so, and there is
	-- no second table to subtract. Do not print a one-sided "delta".
	if type(row.chestWornLines) ~= "table" or #row.chestWornLines == 0 then
		return shown .. clause .. fallback, nil
	end
	-- The comparator module is the only writer of stat tables in this addon; if
	-- it did not resolve at load time (locateVerdict() nil) there is no delta to
	-- read, and the row's own reason is what the player gets.
	if not (Verdict and type(Verdict.statTable) == "function"
		and type(Verdict.statDeltas) == "function"
		and type(Verdict.deltaText) == "function") then
		return shown .. clause .. fallback, nil
	end
	-- Card t_b91b29f9 (item 7): the reason names the stat in PLAYER words, and
	-- one of those is TWO words long: "Feral AP", the only entry in Verdict's
	-- REASON_WORD map. Capture up to the reason's own em-dash clause (or the
	-- end) so a multi-word label survives whole; anchored on the "upgrade: "
	-- prefix so the trade-off sentence "better on some stats, worse on others"
	-- is never read as a stat word.
	-- (Card t_9d3273cb retired the other two two-word labels — "Spell Hit" and
	-- "Spell Crit" — with their words, so "Feral AP" is now the only multi-word
	-- one, and this capture is still the reason it works. The spell word does NOT
	-- need it: a reason prints "SpellPower", the API token, not the tooltip's
	-- "Spell Power" — STAT_LABEL is the tooltip spelling and REASON_WORD has no
	-- spell entry, so the token passes through verbatim.)
	-- (card t_6f0c7eaf) The patterns read `sentence` — the reason WITHOUT the
	-- engine's clause — so a "better on <Word>" reason that carried the clause
	-- cannot capture it into the stat word. Without a clause the two strings are
	-- the same bytes, so every existing head is unchanged.
	local word = sentence:match("^%s*upgrade:%s*better on (.-)%s*—")
		or sentence:match("^%s*upgrade:%s*better on (.-)%s*$")
		or sentence:match("more (%a+) %(")
	-- Card t_548f0341: the tooltip's arithmetic reads the SAME API-resolved
	-- tables the verdict was decided on, so a reconciled line cannot print one
	-- number while the verdict rested on another.
	local api = apiBySideOf(row.id, type(row.wornLink) == "string"
		and itemIDOf(row.wornLink) or nil)
	local cand, eq, sbPlan = pairTablesFor(row.lines, row.chestWornLines, api)
	local deltas = Verdict.statDeltas(cand, eq, order, profile)
	local dtext = Verdict.deltaText(deltas, TOOLTIP_DELTA_MAX)
	if dtext == "" then
		-- No readable arithmetic on this pair (a weapon row judged on DPS, a
		-- worn side whose words the parser could not place). The row's own
		-- reason, verbatim — never a fabricated number.
		return shown .. clause .. fallback, nil
	end
	local vs = ""
	if type(row.wornLink) == "string" then
		vs = " vs " .. itemNameOf(row.wornLink)
	end
	-- (card t_6f0c7eaf) …and the engine's clause rides the arithmetic headline
	-- exactly as it rides the reason-only one above.
	-- (Phase 2B) the set-bonus tag rides the DETAIL line: the delta above
	-- already includes the priced crossing tier, so the line says so.
	return (word and ("better on " .. word) or shown) .. clause .. fallback,
		(dtext .. vs .. setBonusDetailTag(sbPlan))
end

-- ---- The partial-read disclosure (card t_b7a9e7a5, AC-E) ---------------------
--
-- The owner's ruling makes a NUMBER-FREE tooltip line cosmetic: it can never
-- suppress a verdict. The verdict therefore now appears for items that used to
-- be refused — and the card's requirement 5 is explicit that the tooltip must
-- be able to say the reading was PARTIAL rather than implying the tooltip was
-- fully understood. This is that surface.
--
-- The fact itself is owned by Verdict.lua: `Verdict.statTable`'s third return
-- carries the lines that were SKIPPED, and `Verdict.partialNote` renders the
-- wording. This function only asks for them and wraps the result in the muted
-- colour, so there is one definition of what "skipped" means and one wording —
-- never a second list of cosmetic strings living in the UI file.
--
-- Deliberately NOT part of the headline verdict word: the arrow still means
-- exactly what it meant, and the word is unchanged. It is a suffix on the
-- detail, "" when nothing was skipped (so every existing line is byte-
-- identical when the tooltip was fully read).
local function partialReadSuffix(row)
	if not (Verdict and type(Verdict.statTable) == "function"
		and type(Verdict.partialNote) == "function"
		and type(Verdict.ignoredLines) == "function"
		and type(Verdict.foreignLines) == "function"
		and type(Verdict.splitForeign) == "function") then
		return ""
	end
	-- Card t_d8de0090: PREFER the cosmetic half the scan already recorded on
	-- the row. The disclosure describes the read the VERDICT was decided on,
	-- so the honest source is the parse that decided it — not a second parse
	-- made later, which can disagree the moment the item changes (an enchant,
	-- a buff, a reload) and would then contradict the answer it describes.
	-- The scan records `ignored` through the same helper this function falls
	-- back to, so both paths name the same lines.
	local ignored
	if type(row.ignored) == "table" then
		ignored = row.ignored
	else
		-- The client's own stat read, at the SAME precedence describeUpgrade
		-- uses: the read stored on the row when the verdict was decided (a
		-- quest reward row, which carries no id) and otherwise re-derived
		-- from the row's own item id (a bag row written before this card's
		-- field existed). Both branches feed the identical parse the verdict
		-- used.
		local api
		if type(row.api) == "table" then
			api = row.api
		else
			api = apiBySideOf(row.id, type(row.wornLink) == "string"
				and itemIDOf(row.wornLink) or nil)
		end
		-- Candidate AND worn: a cosmetic line on the EQUIPPED item is the same
		-- partial read, and that item's lines are the other half of the
		-- comparison that produced this verdict. Verdict.ignoredLines owns
		-- that combination so this surface and the raw record cannot differ.
		ignored = Verdict.ignoredLines(row.lines, row.chestWornLines, api)
	end
	-- Card t_4ff4ebef: the FOREIGN half comes from Verdict.foreignLines — the
	-- ONE combiner, which is also what /up diag's raw record prints, so the
	-- tooltip and the record cannot name different lines. (the reviewer's re-review
	-- note on PR #44: this function used to re-implement that combine here,
	-- which is one shape too many.) It is the pure text split of the recorded
	-- line strings, reading no client state at all, so the strings recorded on
	-- the row ARE the read the verdict was decided on and the split cannot
	-- drift from it. Both sides are combined: a foreign line on the EQUIPPED
	-- item is the same partial read — the other half of this comparison —
	-- exactly as the cosmetic half above.
	local foreign = Verdict.foreignLines(row.lines, row.chestWornLines)
	-- One partialNote call owns both halves — cosmetic NAMED (card t_d8de0090),
	-- foreign COUNTED (card t_4ff4ebef) — so the two clauses cannot drift
	-- apart and neither line can be reported as the other.
	local note = Verdict.partialNote(ignored, foreign)
	if note == "" then return "" end
	return " " .. TOOLTIP_GREY .. "(" .. note .. ")" .. TOOLTIP_RESET
end

-- Turn one of the tooltip's own colour escapes into the (r, g, b) triple the
-- client's AddLine takes. The escapes STAY in the text (the rendered colour is
-- byte-identical to what shipped — AC-C) and the triple is derived FROM those
-- same constants, so the two can never disagree. A constant that does not parse
-- degrades to white rather than throwing on a hover.
local function colorTriple(esc)
	local hex = type(esc) == "string" and esc:match("|cff(%x%x)(%x%x)(%x%x)")
	if not hex then return 1, 1, 1 end
	local r, g, b = esc:match("|cff(%x%x)(%x%x)(%x%x)")
	return tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255
end

-- The weighted line (card t_3a744b4a). One rule: a row that carries a
-- weighted total renders ITS number and ITS profile, so the verdict can be
-- checked against the arithmetic beside it:
--
--     Downgrade — weighted -16 vs Lambent Scale Cloak [Retribution]
--     -4 Str, +3 Sta, -3 Armor, -2 Spi
--
-- The word comes from the sign of the total (NOT_UPGRADE stays the token; a loss
-- is a "Downgrade" and a weighted zero is "No change"); the profile is quoted so
-- a wrong one is visible instead of silent. The detail line is the same
-- statDeltas arithmetic every other branch prints, and it lists EVERY differing
-- stat — a zero-weight stat like Stamina is supporting detail here, never the
-- reason for the verdict above it.
--
-- Returns nil for a row with no weighted total (a weapon row, a legacy persisted
-- row, an UNKNOWN), so every existing line renders byte-identically.
--
-- A row that carries `tiebreak` (card t_c4911603) was decided by the ranked
-- survivability tiebreakers because the damage total was tied. Its sentence is
-- "tiebreaker (+64 Armor, +2 Stamina)" — the signed deltas, candidate minus
-- equipped — and NOT a weighted number, because the gain is not damage. The
-- ordinary word for its token is used unchanged ("Upgrade" / "Not an
-- upgrade"), so the flag is the only difference from a damage verdict.
function TOOLTIP_UI.weighted(row, order, profile)
	if type(row) ~= "table" then return nil end
	local vs = nil
	if type(row.wornLink) == "string" then
		vs = " vs " .. itemNameOf(row.wornLink)
	end
	local profileLabel = nil
	if type(row.profile) == "string" then
		profileLabel = " [" .. row.profile .. "]"
	end
	local word, head
	-- Order-only profiles have no numeric total; the deciding tier is the
	-- sentence (e.g. "decided by Hit (below 9% cap)").
	-- Order-path tie-break provenance tokens ("tiebreak_stamina",
	-- "tiebreak_incumbent") are rendered by the tie-break display branch, not
	-- as raw "decided by tiebreak_*" strings.
	if type(row.decidedBy) == "string" and row.decidedBy ~= ""
		and row.decidedBy ~= "tiebreak_stamina"
		and row.decidedBy ~= "tiebreak_incumbent" then
		word = TOOLTIP_UI.word(row.verdict)
		-- S4 fix (card t_06d60235): the dead `orderOutcome == "no change"`
		-- head branch is gone. An order row with that outcome never carries a
		-- decidedBy (Verdict.orderVerdict's no-change finish passes nil), so
		-- no real row reached it and only a hand-built row could print the
		-- retired phrase on this surface (S4-AC2).
		-- v0.3.65-beta (Jeremy's ruling, Dec 5, 2026): the
		-- headline — THIS surface only — renders the row's
		-- DISPLAY label for the decider when Verdict supplied
		-- one ("Intellect (ranked for Champion of the Light)"
		-- on a Champion-of-the-Light list). row.decidedBy
		-- itself stays the bare word: the Upgrades row, the
		-- pair-fold line and every other consumer keep it.
		head = "decided by " .. (row.decidedByLabel or row.decidedBy)
			.. (vs or "") .. (profileLabel or "")
		-- Conservative Pareto Trade-offs name both sides in the word
		-- ("Trade-off: +Intellect vs −Strength, −Stamina") and keep the
		-- decided-by line in the head, so a screenshot stays diagnosable.
		if (row.verdict == TRADE_OFF_VERDICT or row.verdict == "TRADE_OFF")
			and type(row.tradeOffText) == "string" and row.tradeOffText ~= "" then
			local tot = row.tradeOffText:gsub("^%s*[Tt]rade%-off:%s*", "")
				:gsub("^%s*[Tt]rade%-off —%s*", "")
			head = tot .. " — " .. head
		end
		if type(row.caveat) == "string" and row.caveat ~= "" then
			head = head .. " — " .. row.caveat
		end
	elseif type(row.weighted) ~= "number" then
		return nil
	else
	local total = row.weighted
	if type(row.tiebreak) == "string" and row.tiebreak ~= "" then
		-- Card t_c4911603: the damage total was tied and the profile's RANKED
		-- tiebreaker decided. The line is deliberately a different sentence from
		-- an ordinary weighted upgrade — "tiebreaker (+64 Armor, +2 Stamina)"
		-- rather than a number — because the gain is survivability, not damage.
		-- The deltas are signed from the candidate's side, so the same text says
		-- which way the tie broke in both directions. A NOT_UPGRADE keeps the
		-- card's own word ("Not an upgrade"), never "Downgrade": no damage was
		-- lost here, the equipped piece simply won the tiebreak.
		head = "tiebreaker (" .. row.tiebreak .. ")" .. (vs or "") .. (profileLabel or "")
		word = (row.verdict == "UPGRADE") and TOOLTIP_UI.words.UPGRADE
			or TOOLTIP_UI.words.NOT_UPGRADE
	else
		local number = (Verdict and type(Verdict.numText) == "function")
			and Verdict.numText(total) or tostring(total)
		head = "weighted " .. number .. (vs or "") .. (profileLabel or "")
		word = TOOLTIP_UI.word(row.verdict)
	end
	end
	local detail = nil
	if type(row.chestWornLines) == "table" and #row.chestWornLines > 0
		and Verdict and type(Verdict.statTable) == "function"
		and type(Verdict.statDeltas) == "function"
		and type(Verdict.deltaText) == "function" then
		local api = apiBySideOf(row.id, type(row.wornLink) == "string"
			and itemIDOf(row.wornLink) or nil)
		local cand, eq, sbPlan = pairTablesFor(row.lines, row.chestWornLines, api)
		-- The row's own stat order when this caller did not pass one: the bag walk
		-- stores the character's class and role word, so the arithmetic reads in the
		-- order the player's profile ranks — "-4 Str, +3 Sta, -3 Armor, -2 Spi" —
		-- instead of alphabetically. classRoleOrder is the one resolver; there is no
		-- second copy of the order here.
		local deltaOrder = order
		if deltaOrder == nil and type(row.class) == "string"
			and Verdict and type(Verdict.classRoleOrder) == "function" then
			deltaOrder = Verdict.classRoleOrder(row.class, row.role)
		end
		local dtext = Verdict.deltaText(Verdict.statDeltas(cand, eq, deltaOrder, profile), TOOLTIP_DELTA_MAX)
		if dtext ~= "" then detail = dtext .. setBonusDetailTag(sbPlan) end
	end
	return { word = word, head = head, detail = detail }
end

-- The second judgement of a two-opponent fold (Jeremy, Dec 5, 2026), as
-- ONE muted line: the losing judgement's own word, the member it was
-- judged against, what decided it, and the read arithmetic against that
-- member — the same facts the winning judgement's headline and detail
-- line carry, in one line. Shown only where the detail line is shown
-- (Full always; Compact while Shift is held): the compact/default
-- tooltip stays the winning judgement only. nil when the row carries
-- no fold, so every pre-fold tooltip is byte-identical.
local function pairAltLine(row, order, profile)
	local alt = row.pairAlt
	if type(alt) ~= "table" or type(alt.wornLink) ~= "string" then return nil end
	local word = TOOLTIP_UI.word(alt.verdict)
	local bits = { word .. " vs " .. itemNameOf(alt.wornLink) }
	if alt.verdict == TRADE_OFF_VERDICT
		and type(alt.tradeOffText) == "string" and alt.tradeOffText ~= "" then
		bits[#bits + 1] = alt.tradeOffText
	end
	if type(alt.decidedBy) == "string" and alt.decidedBy ~= ""
		and alt.decidedBy ~= "tiebreak_stamina"
		and alt.decidedBy ~= "tiebreak_incumbent" then
		bits[#bits + 1] = "decided by " .. alt.decidedBy
	end
	if (type(alt.tankAuthority) == "table" or type(alt.healerAuthority) == "table"
		or type(alt.casterAuthority) == "table" or type(alt.physicalAuthority) == "table")
		and type(alt.reason) == "string" and alt.reason ~= "" then
		-- (card t_f60a908b) A priced Tank-authority alt carries the gate's
		-- clause in alt.reason ("net loss (survival ... · threat ...)").
		-- (card t_eafe4127) A priced Healer-authority alt does too: its reason
		-- is the clause plus the "(... not measured for healers)" tail. Both
		-- markers sit only on an authority answer, so a ladder alt renders
		-- exactly as before.
		bits[#bits + 1] = alt.reason
	end
	if alt.verdict == "UNKNOWN" and type(alt.reason) == "string" then
		-- A decline IS the judgement's content (the comparator could not
		-- read that member); the word alone would hide why.
		bits[#bits + 1] = alt.reason
	elseif type(alt.wornLines) == "table" and #alt.wornLines > 0
		and Verdict and type(Verdict.statTable) == "function"
		and type(Verdict.statDeltas) == "function"
		and type(Verdict.deltaText) == "function" then
		local api = apiBySideOf(row.id, type(alt.wornLink) == "string"
			and itemIDOf(alt.wornLink) or nil)
		local cand, eq, sbPlan = pairTablesFor(row.lines, alt.wornLines, api)
		local dtext = Verdict.deltaText(Verdict.statDeltas(cand, eq, order, profile), TOOLTIP_DELTA_MAX)
		if dtext ~= "" then bits[#bits + 1] = dtext .. setBonusDetailTag(sbPlan) end
	end
	return table.concat(bits, " — ")
end

-- One verdict, as the tooltip renders it: a coloured HEADLINE (the verdict in
-- the player's own words + the leading reason) and, when the setting allows, a
-- muted DETAIL line (the read arithmetic). Two lines rather than one wall —
-- card t_cf2ad83c, U2/3.
--
-- Returns an array of { text = <string>, colour = <"green"|"amber"|"grey"> } or
-- nil when the row carries nothing to say. Colour is the same grammar the marker
-- uses: green for the answer the arrow draws, amber for the trade-off, grey for
-- every other outcome.
local function verdictLines(row, order, profile, ev)
	if row == nil or type(row.verdict) ~= "string" then return nil end

	local setting = TOOLTIP_UI.detail()

	-- AC-D / "Upgrades only": no line at all for the two non-answers. Applied
	-- before anything is built, so a suppressed row costs nothing.
	if setting == "upgrades" and not TOOLTIP_UI.worthALine(row) then return nil end

	-- "Full" and "Upgrades only" both carry the detail; "Compact" carries it
	-- only while Shift is held. The HEADLINE is never gated on Shift.
	local showDetail = (setting ~= "compact") or TOOLTIP_UI.shiftHeld()

	-- The partial-read disclosure is a fact about the READ, not about the word,
	-- so it is computed once here and attached by whichever branch renders (the
	-- arbitrated branch attaches it to its reason line, because the lines after
	-- that one are numbers).
	local note = partialReadSuffix(row)

	local out = {}
	local weighted = TOOLTIP_UI.weighted(row, order, profile)
	-- A2 (card t_ce1c4a4f): the SAME question `arbitratedLines` asks, asked
	-- once. A table on `row.arbitration` that is not a real arbitration falls
	-- through to the ordinal branches below — the renderer answers for the row,
	-- and a row no model judged is worded by the comparator that did judge it.
	local arbitrated = nil
	if type(row.arbitration) == "table" and type(row.arbitration.state) == "string" then
		-- Card t_8e171c28: an ARBITRATED row — the model answered it, so the
		-- three branches below (which render the ordinal comparator's own
		-- sentences) must not speak for it. First, deliberately: an arbitrated
		-- UPGRADE is still row.verdict == "UPGRADE", and its headline names the
		-- context and the driving term instead of the ordinal "beats what you
		-- have" arithmetic.
		--
		-- The numbers stay behind Shift in EVERY mode — `showDetail` above is
		-- the read-arithmetic rule (Full shows it, Compact hides it), while the
		-- model's margin/band/confidence is a different class of detail and the
		-- card puts it behind the modifier key without exception.
		arbitrated = TOOLTIP_UI.arbitratedLines(row, showDetail and TOOLTIP_UI.shiftHeld(), note)
	end
	local tb = (row.verdict == "NOT_UPGRADE") and TOOLTIP_UI.tieBreakOf(row) or nil
	local tbMod = (tb ~= nil and Verdict and type(Verdict.tieBreak) == "table"
		and type(Verdict.tieBreak.formatHeadline) == "function")
		and Verdict.tieBreak or nil
	local tbHeadline = (tbMod ~= nil) and tbMod.formatHeadline(tb) or nil
	if type(tbHeadline) ~= "string" or tbHeadline == "" then tbHeadline = nil end
	if arbitrated ~= nil then
		out = arbitrated
	elseif tbHeadline ~= nil then
		out[#out + 1] = {
			text = TOOLTIP_AMBER .. TOOLTIP_PREFIX .. tbHeadline,
			colour = "amber",
		}
		if showDetail then
			if type(tbMod.formatDetailLine) == "function" then
				local detailLine = tbMod.formatDetailLine(tb)
				if type(detailLine) == "string" and detailLine ~= "" then
					out[#out + 1] = { text = TOOLTIP_GREY .. detailLine, colour = "grey" }
				end
			end
			if type(tbMod.formatCaveat) == "function" then
				local caveatLine = tbMod.formatCaveat(tb)
				if type(caveatLine) == "string" and caveatLine ~= "" then
					out[#out + 1] = { text = TOOLTIP_GREY .. caveatLine, colour = "grey" }
				end
			end
		end
	elseif weighted ~= nil then
		-- Card t_3a744b4a: a row whose outcome came from the weights quotes the
		-- number and the profile it came from. SECOND, deliberately, behind the
		-- arbitration: a trade-off the model answered carries both (the weighted
		-- detail rides the row with the model's table on it, card t_58762500),
		-- and the model's word is the one the window's ledger row prints. Two
		-- surfaces must not name one row two ways (card t_c8970547).
		local esc = TOOLTIP_GREY
		local colour = "grey"
		if row.verdict == "UPGRADE" then
			esc, colour = TOOLTIP_GREEN, "green"
		end
		-- Card t_6f0c7eaf: the engine's disclosure clause rides the WEIGHTED
		-- headline too. `disclosureClause` is StatForge's own splitter — it splits
		-- the clause off `reason` and never re-spells it from row fields — so this
		-- line and the ordinal paths upstream renders cannot carry different words
		-- for one fact. It is "" on every row that carries no clause, so those
		-- lines stay byte-identical. `type(...)` rather than a bare call: a re-pin
		-- that moved the helper would then cost a clause, not every tooltip.
		-- (card t_f60a908b) The A3 sentence (the ladder fallback's
		-- "judged by priority" tail) rides the WEIGHTED headline too. This
		-- branch rebuilds the headline from the row's fields, so a fallback
		-- row rendered here used to lose the engine's sentence. Split it off
		-- the reason first so the disclosure clause is read from the
		-- sentence-free base, then append the exact sentence bytes last.
		local fallback = ""
		local reasonBase = row.reason
		if type(fallbackSentence) == "function" then
			local sentenceBase
			fallback, sentenceBase = fallbackSentence(row.reason)
			reasonBase = sentenceBase
		end
		local clause = (type(disclosureClause) == "function")
			and select(2, disclosureClause(reasonBase)) or ""
		-- A8 (card t_eff0caec, carried into the client by card t_18eb91e6): the
		-- refusal clause. Upstream attaches it on the ORDINAL tail, but in THIS pack
		-- a declined trade-off still carries its weighted detail (`d.total` rides the
		-- row beside `d.arbitration`), so the row renders HERE — this is the branch
		-- it actually reaches, and a clause map the renderer never calls is the
		-- 0.3.10/0.3.11 shape this card exists to prevent.
		--
		-- B7 (Wonder audit Part B): the clause no longer rides the fold. It is
		-- the plain-language explanation of why this item is not an upgrade —
		-- the sentence the tooltip doctrine exists for — so it prints by
		-- default in the Full and Upgrades-only views, appended AFTER the
		-- folded disclosure tail. Compact, the truly minimal view, never
		-- carries it. The helper answers "" on every row that was not
		-- declined, so those lines stay byte-identical.
		local decline = (setting ~= "compact") and TOOLTIP_UI.declineClause(row) or ""
		out[#out + 1] = {
			text = esc .. TOOLTIP_PREFIX .. weighted.word .. " — " .. weighted.head
				.. TOOLTIP_UI.foldTail(clause) .. decline .. fallback,
			colour = colour,
		}
		if weighted.detail and showDetail then
			out[#out + 1] = { text = TOOLTIP_GREY .. weighted.detail, colour = "grey" }
		end
	elseif row.verdict == "UPGRADE" then
		local head, detail = describeUpgradeParts(row, order, profile)
		do
			local sentence, clause = disclosureClause(head)
			head = sentence .. TOOLTIP_UI.foldTail(clause)
		end
		out[#out + 1] = {
			text = TOOLTIP_GREEN .. TOOLTIP_PREFIX .. TOOLTIP_UI.word(row.verdict)
				.. " — " .. head,
			colour = "green",
		}
		if detail and showDetail then
			out[#out + 1] = { text = TOOLTIP_GREY .. detail, colour = "grey" }
		end
	elseif row.verdict == TRADE_OFF_VERDICT then
		-- Card t_89440dfa: the third outcome gets its own amber line with the
		-- read arithmetic — the card asks for "the exact deltas in the tooltip".
		-- The comparator's reason carries "trade-off: " as a lead-in and a
		-- "(Strength 12 vs 10)" parenthetical that restates in raw values what
		-- the detail line below states in deltas. Both are stripped for DISPLAY
		-- only (the stored reason is untouched); the headline is the one-line
		-- answer, the detail is the arithmetic.
		-- (card t_6f0c7eaf) The engine's disclosure clause is split OFF the
		-- reason FIRST and appended again after the trims below. It is also a
		-- trailing parenthetical, so before this a trade-off line lost it to the
		-- "%b()" strip — the clause is the engine's, the raw-values restatement
		-- is the one being dropped, and the two are told apart by the helper.
		local rawReason = type(row.reason) == "string" and row.reason
			or "better on some stats, worse on others"
		local fallback, rawBase = fallbackSentence(rawReason)
		local sentence, clause = disclosureClause(rawBase)
		local reason = sentence:gsub("^%s*[Tt]rade%-off:%s*", "")
			:gsub("^%s*[Tt]rade%-off —%s*", ""):gsub("%s*%b()%s*$", "")
		local detail = nil
		if type(row.chestWornLines) == "table" and #row.chestWornLines > 0
			and Verdict and type(Verdict.statTable) == "function"
			and type(Verdict.statDeltas) == "function"
			and type(Verdict.deltaText) == "function" then
			local api = apiBySideOf(row.id, type(row.wornLink) == "string"
				and itemIDOf(row.wornLink) or nil)
			local cand, eq, sbPlan = pairTablesFor(row.lines, row.chestWornLines, api)
			local dtext = Verdict.deltaText(Verdict.statDeltas(cand, eq, order, profile), TOOLTIP_DELTA_MAX)
			if dtext ~= "" then
				local vs = ""
				if type(row.wornLink) == "string" then
					vs = " vs " .. itemNameOf(row.wornLink)
				end
				detail = dtext .. vs .. setBonusDetailTag(sbPlan)
			end
		end
		-- A8 (card t_eff0caec): a pair the model was ASKED and turned away says so,
		-- on THIS line. B7 (Wonder audit Part B): outside the fold, on the same
		-- rule as the weighted branch — shown by default outside Compact, never
		-- in Compact — and a row the model never saw adds nothing here.
		local decline = (setting ~= "compact") and TOOLTIP_UI.declineClause(row) or ""
		out[#out + 1] = {
			text = TOOLTIP_GREY .. TOOLTIP_PREFIX .. TOOLTIP_UI.word(row.verdict)
				.. " — " .. reason .. TOOLTIP_UI.foldTail(clause) .. decline
				.. fallback,
			colour = "grey",
		}
		if detail and showDetail then
			out[#out + 1] = { text = TOOLTIP_GREY .. detail, colour = "grey" }
		end
	elseif row.verdict == "BLOCKED" then
		-- Blocked (Jeremy, Dec 5, 2026): the slot is closed by the
		-- equipped two-hander — a fact, not a missing reading, so the
		-- line names the kind and the cause and never "Can't judge".
		-- Grey, like every other non-answer.
		out[#out + 1] = {
			text = TOOLTIP_GREY .. TOOLTIP_PREFIX .. TOOLTIP_UI.words.BLOCKED
				.. " — " .. blockedCause(row),
			colour = "grey",
		}
	elseif cannotEquipTail(row) ~= nil then
		-- Card t_8d3af71d: the client has DECIDED against this character, so the
		-- line reads as a cannot-EQUIP — the item's requirement, no gain (there
		-- is none), no comparison. Grey, like every other non-answer: an item
		-- this character cannot wear must never carry the green or amber verdict
		-- the arrow draws. Ordered BEFORE the refusal branch below; the two
		-- families match different reason strings and can never both fire.
		out[#out + 1] = {
			text = TOOLTIP_GREY .. TOOLTIP_PREFIX .. CANNOT_EQUIP_WORD .. " — "
				.. cannotEquipTail(row),
			colour = "grey",
		}
	elseif eligibilitySuppressed(row) then
		-- AC-D (the previous card's): the eligibility gate's silence is
		-- explained in words, not left as an absence.
		out[#out + 1] = {
			text = TOOLTIP_GREY .. TOOLTIP_PREFIX .. TOOLTIP_UI.word(row.verdict)
				.. " — eligibility unconfirmed",
			colour = "grey",
		}
	else
		local reason = type(row.reason) == "string" and row.reason or "no reason recorded"
		out[#out + 1] = {
			text = TOOLTIP_GREY .. TOOLTIP_PREFIX .. TOOLTIP_UI.word(row.verdict)
				.. " — " .. reason,
			colour = "grey",
		}
	end

	-- The partial-read disclosure rides the LAST line we are about to emit (it
	-- is a fact about the read, not about the verdict word). It is "" when
	-- nothing was skipped, so a fully-read tooltip is byte-identical to before.
	-- (Card t_8e171c28: the arbitrated branch already attached it to its reason
	-- line, where the disclosure belongs — its later lines are numbers. Card
	-- t_eff0caec: the question is whether that branch RENDERED, not whether a table
	-- sits on the row — a DECLINED pair carries a table and is rendered by the
	-- ordinal branches above, so it still needs the note on its last line.)
	if note ~= "" and arbitrated == nil then
		out[#out].text = out[#out].text .. note
	end
	-- The two-opponent fold's second judgement (Jeremy, Dec 5, 2026):
	-- one muted line under the winning judgement's lines, shown where
	-- the detail line is shown — Full always, Compact only while Shift
	-- is held. The compact/default tooltip stays the winning judgement
	-- only, and a row the fold did not decide adds nothing here.
	if showDetail then
		local altLine = pairAltLine(row, order, profile)
		if altLine ~= nil then
			out[#out + 1] = { text = TOOLTIP_GREY .. altLine, colour = "grey" }
		end
	end
	-- The pool floor's disclosure (Jeremy's display amendment, Dec 5,
	-- 2026): when a floored pool DECIDED this verdict — the comparator's
	-- ablation test named the word on the detail — the detail line says
	-- which pool the shares were measured against, in his shape:
	-- "Healing pool: 62 (your best at 39), live 32." Shown where the
	-- detail line is shown (Full always, Compact only while Shift is
	-- held); a verdict no floor decided adds nothing.
	if showDetail then
		local pf = (type(row.judgement) == "table" and row.judgement.poolFloor)
			or row.poolFloor
		if type(pf) == "table" then
			for _, e in ipairs(pf) do
				if type(e) == "table" and type(e.word) == "string" then
					local function num(n)
						if type(n) ~= "number" then return tostring(n) end
						if n == math.floor(n) then return string.format("%d", n) end
						return string.format("%.1f", n)
					end
					local best = ""
					if type(e.level) == "number" then
						best = string.format(" (your best at %s)", num(e.level))
					end
					out[#out + 1] = {
						text = TOOLTIP_GREY .. string.format("%s pool: %s%s, live %s.",
							e.word, num(e.floor), best, num(e.live)),
						colour = "grey",
					}
				end
			end
		end
	end
	if type(ev) == "table" and ev.isRefusal ~= true and #out > 0 then
		local mp = rawget(_G, "MightiePack")
		local VE = (type(mp) == "table" and type(mp.Models) == "table")
			and mp.Models.VerdictEvidence or nil
		if type(VE) == "table" then
			if TOOLTIP_UI.shiftHeld() then
				if type(VE.FormatTooltipExpandedLines) == "function" then
					local expLines = VE.FormatTooltipExpandedLines(ev)
					if type(expLines) == "table" then
						for i = 1, #expLines do
							local line = expLines[i]
							if type(line) == "string" and line ~= "" then
								out[#out + 1] = { text = TOOLTIP_GREY .. line, colour = "grey" }
							end
						end
					end
				end
			elseif type(VE.FormatTooltipDefaultTag) == "function" then
				local tag = VE.FormatTooltipDefaultTag(ev)
				if type(tag) == "string" and tag ~= "" then
					local hint = TOOLTIP_UI.shiftHint()
					local hStart, hEnd = out[1].text:find(hint, 1, true)
					if hStart ~= nil then
						out[1].text = out[1].text:sub(1, hStart - 1) .. out[1].text:sub(hEnd + 1)
					end
					out[1].text = out[1].text .. TOOLTIP_GREY .. tag
				end
			end
		end
	end
	-- Close EVERY line with the reset. Each line opens with its own colour
	-- escape, and the tooltip is the CLIENT's shared surface: an unclosed
	-- escape would bleed that colour into whatever another addon appends next.
	for i = 1, #out do
		out[i].text = out[i].text .. TOOLTIP_RESET
	end
	return out
end

-- Has our line already landed on this tooltip? The post-call can run more than
-- once for one item (a refresh re-fires it), and a duplicated row would be a
-- visible defect. The check reads the client tooltip's own rendered lines — its
-- <name>TextLeft<i> globals — so it costs nothing and needs no state to go
-- stale. Never throws: an unreadable tip simply reads as "not appended".
local function tooltipHasOurLine(tip)
	local name = type(tip) == "table" and tip.GetName and select(2, pcall(tip.GetName, tip))
	if type(name) ~= "string" or name == "" then return false end
	local n = 0
	local ok, count = pcall(tip.NumLines, tip)
	if ok and type(count) == "number" then n = count end
	for i = n, math.max(1, n - 3), -1 do
		local fs = _G[name .. "TextLeft" .. i]
		local ok2, text = pcall(function() return fs and fs.GetText and fs:GetText() end)
		-- Fold (MightiePack, t_c2e67619): the rendered line carries no
		-- addon name any more, so this guard cannot look for one. It looks
		-- for what the line DOES lead with: a verdict word followed by the
		-- headline separator, read from the same vocabulary the renderer
		-- uses, so render and detection cannot drift. The colour escape the
		-- line opens with is stripped first (the client hands back the
		-- marked-up string), and the comparison is anchored at position 1 —
		-- a verdict word appearing inside some other line never matches.
		if ok2 and type(text) == "string" then
			local plain = text:gsub("^%|c%x%x%x%x%x%x%x%x", ""):gsub("^%|r", "")
			if plain:sub(1, #"About even — ") == "About even — " then
				return true
			end
			for _, word in pairs(TOOLTIP_UI.words) do
				local marker = word .. " — "
				if plain:sub(1, #marker) == marker then
					return true
				end
			end
		end
	end
	return false
end

-- Find the verdict row for the item this tooltip is showing, or nil. The bag
-- scan's record is the primary source (every in-scope bag cell lands there); the
-- quest surface's anchored rows are the second.
local function tooltipRowFor(tip, data)
	local link = displayedLinkOf(tip, data)
	if type(link) ~= "string" then
		-- The loot-roll surface's fail-closed leg (card t_c5218d74): a roll
		-- tooltip whose item link cannot be read still answers, with the
		-- renderer's own refusal ("Can't judge — …"), instead of silence.
		-- The helper is a field on the module table (the Lua 5.1 main-chunk
		-- local budget is spent) and answers nil for every non-roll tooltip.
		if type(ChestAdvisor._lootRollRefusalRow) == "function" then
			local ok, row = pcall(ChestAdvisor._lootRollRefusalRow, tip, link)
			if ok and row ~= nil then return row end
		end
		return nil
	end
	-- Wonder audit A-3: both sources pass the epoch gate (servedRow), so a
	-- superseded scan's row is never printed as a current answer.
	local bagRow = servedRow(ChestAdvisor.__verdicts and ChestAdvisor.__verdicts[link])
	if bagRow ~= nil then return bagRow end
	local questRow = servedRow(questTooltipRows[link])
	if questRow ~= nil then return questRow end
	-- The auction surface: a judged row from an earlier hover this visit, or
	-- a fresh judgement now. The builder is published on the module table
	-- because it lives with the vendor surface, far below this scope; it
	-- answers nil unless the auction house is open, and it never stores an
	-- UNKNOWN row (an unread is retried on the next hover, not remembered).
	local ahRow = servedRow(ahTooltipRows[link])
	if ahRow ~= nil then return ahRow end
	if type(ChestAdvisor._ahRowFor) == "function" then
		local ok, built = pcall(ChestAdvisor._ahRowFor, link)
		if ok and built ~= nil then return servedRow(built) end
	end
	-- The loot-roll surface (card t_c5218d74): a rolled item is not in the bags
	-- yet, so it has no bag, quest or AH row and this hover used to say
	-- nothing. While a shown GroupLootFrame owns the link the SAME quest judge
	-- answers on demand (the auction surface's pattern, gated on the roll);
	-- when the roll tooltip cannot be read at all the refusal answers instead
	-- of silence. Both helpers answer nil for a non-roll hover.
	if type(ChestAdvisor._lootRollRowFor) == "function" then
		local ok, built = pcall(ChestAdvisor._lootRollRowFor, link)
		if ok and built ~= nil then return servedRow(built) end
	end
	if type(ChestAdvisor._lootRollRefusalRow) == "function" then
		local ok, row = pcall(ChestAdvisor._lootRollRefusalRow, tip, link)
		if ok and row ~= nil then return row end
	end
	return nil
end

-- What the tooltip should say for the item it is showing, or nil. Shared by
-- both hook surfaces below, so the pre-call and the post-call fallback can never
-- disagree about which rows earn a line.
ChestAdvisor._tooltipEvidenceFor = function(row, spec)
	if type(row) ~= "table" or row.verdict == nil
		or row.verdict == "UNKNOWN" or row.verdict == "BLOCKED" then
		return nil
	end
	local mp = rawget(_G, "MightiePack")
	local VE = (type(mp) == "table" and type(mp.Models) == "table")
		and mp.Models.VerdictEvidence or nil
	if type(VE) ~= "table" or type(VE.Evaluate) ~= "function" then return nil end
	local jk = (type(ChestAdvisor._rowJudgeKey) == "table")
		and ChestAdvisor._rowJudgeKey[row] or nil
	if jk ~= nil and type(ChestAdvisor._evidenceMemo) == "table" then
		local hit = ChestAdvisor._evidenceMemo[jk]
		if hit ~= nil then return (hit ~= false) and hit or nil end
	end
	local ok, ev = pcall(function()
		local memoHit = (jk ~= nil and type(ChestAdvisor._verdictMemo) == "table")
			and ChestAdvisor._verdictMemo[jk] or nil
		local detail = (type(memoHit) == "table" and type(memoHit[3]) == "table")
			and memoHit[3] or nil
		if detail == nil then
			local j = type(row.judgement) == "table" and row.judgement or nil
			detail = {
				arbitration = row.arbitration,
				tieBreak = row.tieBreak,
				shieldGiveUp = (j and j.shieldGiveUp) or row.shieldGiveUp,
				total = row.weighted,
				orderOutcome = (j and j.orderOutcome) or row.orderOutcome,
				decidedBy = (j and j.decidedBy) or row.decidedBy,
				caveat = (j and j.caveat) or row.caveat,
			}
		end
		local totals = (ChestAdvisor._totals())
		local candStats, eqStats = nil, nil
		if type(row.lines) == "table" and Verdict ~= nil then
			local api = (type(row.api) == "table") and row.api
				or apiBySideOf(row.id, type(row.wornLink) == "string" and itemIDOf(row.wornLink) or nil)
			local cRaw, eRaw = pairTablesFor(row.lines, row.chestWornLines, api)
			candStats, eqStats = cRaw, eRaw
			local isWeapon = false
			if type(row.equipLoc) == "string" then
				if type(Verdict.WEAPON_TOKENS) == "table" and Verdict.WEAPON_TOKENS[row.equipLoc] == true then
					isWeapon = true
				elseif type(Verdict.OFF_HAND_WEAPON_TOKENS) == "table" and Verdict.OFF_HAND_WEAPON_TOKENS[row.equipLoc] == true then
					isWeapon = true
				end
			end
			if type(Verdict.weaponNumbers) == "function" then
				local cNums = Verdict.weaponNumbers(row.lines)
				if not isWeapon and type(cNums) == "table" and cNums.dps ~= nil then
					isWeapon = true
				end
				if isWeapon then
					local cCopy = {}
					if type(cRaw) == "table" then
						for k, v in pairs(cRaw) do cCopy[k] = v end
					end
					if type(cNums) == "table" then
						if cNums.dps ~= nil then cCopy.WeaponDps = cNums.dps end
						if cNums.speed ~= nil then cCopy.WeaponSpeed = cNums.speed end
					end
					candStats = cCopy
					if type(row.chestWornLines) == "table" then
						local eCopy = {}
						if type(eRaw) == "table" then
							for k, v in pairs(eRaw) do eCopy[k] = v end
						end
						local eNums = Verdict.weaponNumbers(row.chestWornLines)
						if type(eNums) == "table" then
							if eNums.dps ~= nil then eCopy.WeaponDps = eNums.dps end
							if eNums.speed ~= nil then eCopy.WeaponSpeed = eNums.speed end
						end
						eqStats = eCopy
					end
				end
			end
		end
		local isShieldSwap = (type(detail) == "table" and detail.shieldGiveUp ~= nil)
			or (type(row.judgement) == "table" and row.judgement.shieldGiveUp ~= nil)
			or (row.shieldGiveUp ~= nil)
		return VE.Evaluate({
			verdict = row.verdict,
			reason = row.reason,
			detail = detail,
			spec = spec,
			totals = totals,
			candStats = candStats,
			eqStats = eqStats,
			slotWord = row.slotWord,
			isShieldSwap = isShieldSwap,
		})
	end)
	local result = (ok and type(ev) == "table") and ev or nil
	if jk ~= nil then
		if type(ChestAdvisor._evidenceMemo) ~= "table" then
			ChestAdvisor._evidenceMemo = {}
		end
		ChestAdvisor._evidenceMemo[jk] = result or false
	end
	return result
end

local function tooltipVerdictFor(tip, data)
	local row = tooltipRowFor(tip, data)
	if row == nil then return nil end
	if TOOLTIP_UI.detail() == "upgrades" and not TOOLTIP_UI.worthALine(row) then return nil end
	local spec = buildSpec()
	local order = spec and spec.order or nil
	local profile
	-- The row's resolved profile rides along so the arithmetic line
	-- can speak the verdict's own NET on a list that folds Spell
	-- Power into Healing (Verdict.statDeltas' net line, Dec 5,
	-- 2026). A spec that resolves no profile leaves it nil, and
	-- the line keeps its pre-fix bytes.
	if spec and Verdict and type(Verdict.profileFor) == "function" then
		local ok, resolved = pcall(Verdict.profileFor, spec)
		if ok then profile = resolved end
	end
	local ev = ChestAdvisor._tooltipEvidenceFor(row, spec)
	return verdictLines(row, order, profile, ev)
end

-- ---------------------------------------------------------------------------
-- WHERE THE LINE LANDS (card t_92e703ac)
-- ---------------------------------------------------------------------------
-- The verdict is the ANSWER, so it belongs immediately under the item's own
-- stats and ABOVE every third-party block (TSM's General Info / Accounting /
-- AuctionDB). Measured on this client's own UI source, not guessed:
--
--   _client_reference/wow-ui-source-forever-1.60.1.70205/Interface/AddOns/
--     Blizzard_SharedXMLGame/Tooltip/TooltipDataHandler.lua
--       :195  TooltipDataProcessor.AddTooltipPreCall(tooltipType, func) exists
--       :245  InternalProcessInfo: ClearLines -> infoList[1] = info ->
--             ProcessTooltipPreCalls(tooltipType, self, tooltipData)  (:284)
--             -> self:ProcessLines()                                  (:292)
--             -> ProcessTooltipPostCalls(...)                         (:298)
--             -> self:Show()                                          (:300)
--       :309  ProcessLines iterates `info.tooltipData.lines` IN ORDER
--       :338  AddLineDataText renders one lineData (leftText/rightText/
--             leftColor/wrapText) through GameTooltip_AddColoredLine
--       :358  RebuildFromTooltipInfo re-processes each info on
--             TOOLTIP_DATA_UPDATE (re-fetching when the info has a getter)
--
-- So the tooltip's own lines ARE `tooltipData.lines`, and every other addon's
-- content is appended AFTER them (TSM: LibTSMWoW/.../TooltipWrapper.lua:98, a
-- post-call with embeddedTooltip on; RXPGuides: ItemUpgrades.lua:652 /
-- QuestLog.lua, an OnTooltipSetItem hook). A line inserted at the END of
-- `tooltipData.lines` in a PRE-call is therefore drawn with the item's own
-- block: after its last stat line, before anything a third-party addon adds,
-- and that is structural — it does not depend on which addon registered its
-- hook first, which is exactly the dependency the old append-at-the-end post-call
-- had (it landed under nine lines of TSM data on the owner's client).
--
-- The client gives no "insert a line at index N" API for the RENDERED tooltip
-- (GameTooltip_InsertFrame, SharedTooltipTemplates.lua:203, appends blank lines
-- and anchors a FRAME at the end), so the data list is the only supported
-- insertion point. Nothing here reads or patches another addon's files.
local TOOLTIP_LINE_MARK = "__touchstoneVerdict"
TOOLTIP_UI.LINE_MARK = TOOLTIP_LINE_MARK

-- A colour object for the client's line-data model: AddLineDataText does
-- `leftColor:GetRGB()` (AddLineDataText -> GameTooltip_AddColoredLine), so this
-- is the shape the client actually consumes. The visible colour still comes from
-- the escape the text already carries (TOOLTIP_GREEN / AMBER / GREY); the triple
-- is supplied so the rendered line is identical to the AddLine path, not a
-- different colour source.
local function dataLineColour(esc)
	local r, g, b = colorTriple(esc)
	if type(CreateColor) == "function" then
		local ok, colour = pcall(CreateColor, r, g, b)
		if ok and type(colour) == "table" then return colour end
	end
	-- A client without CreateColor: the one method the render path calls.
	return { GetRGB = function() return r, g, b end }
end

-- THE PRE-CALL — the shipping path. Inserts our lines at the end of the item's
-- own line list, before the client draws it.
local function tooltipPreCall(tip, data)
	if not TOOLTIP_UI.enabled() then return end
	if type(data) ~= "table" or type(data.lines) ~= "table" then return end
	-- The item's OWN block only. An appended info section (info.append: a second
	-- SetX stacked onto this tooltip) goes through the same pre-call, and a line
	-- there would be a second verdict on someone else's section.
	if type(tip) == "table" and type(tip.GetPrimaryTooltipData) == "function" then
		local ok, primary = pcall(tip.GetPrimaryTooltipData, tip)
		if ok and primary ~= nil and primary ~= data then return end
	end
	-- One line per build. A rebuild (TOOLTIP_DATA_UPDATE -> RebuildFromTooltipInfo)
	-- reuses a CACHED data table when the info carries no getter, so the guard has
	-- to live in the data itself; a re-fetch hands us a fresh table and the line
	-- is rebuilt from scratch. Either way: exactly one verdict line, always.
	--
	-- (fk/tooltip-shift-details) A cached table carries the lines built for the
	-- PREVIOUS Shift state, so they are taken off and rebuilt rather than kept:
	-- the Shift swap must reach a cached rebuild too. Ours are always the tail.
	local lines = data.lines
	while #lines > 0 and type(lines[#lines]) == "table" and lines[#lines][TOOLTIP_LINE_MARK] do
		lines[#lines] = nil
	end
	local at = #lines
	for i = 1, at do
		local ld = lines[i]
		if type(ld) == "table" and ld[TOOLTIP_LINE_MARK] then return end
	end
	local built = tooltipVerdictFor(tip, data)
	if built == nil then return end
	for i = 1, #built do
		local l = built[i]
		lines[at + i] = {
			leftText = l.text,
			leftColor = dataLineColour(l.colour == "green" and TOOLTIP_GREEN
				or l.colour == "amber" and TOOLTIP_AMBER or TOOLTIP_GREY),
			-- The client's WRAP flag (card t_cf2ad83c, U2/1): without it a long
			-- reason widens the whole tooltip to fit its longest line.
			wrapText = true,
			[TOOLTIP_LINE_MARK] = true,
		}
	end
	-- Never return true: a pre-call that returns true TERMINATES the tooltip.
end

-- The post-call. Signature matches both shapes the reference uses:
-- AddTooltipPostCall hands us (tooltip, data, ...); the HookScript fallback
-- hands us (tooltip) with no data, so `data` is optional and the displayed item
-- is then resolved from the tooltip itself.
--
-- FALLBACK ONLY. It appends, so its place depends on every other addon's hook
-- order — which is the defect this card fixes. Kept for a client whose
-- TooltipDataProcessor has post-calls but no pre-calls.
local function tooltipPostCall(tip, data)
	if not TOOLTIP_UI.enabled() then return end
	if type(tip) ~= "table" then return end
	if tooltipHasOurLine(tip) then return end
	local lines = tooltipVerdictFor(tip, data)
	if lines == nil then return end
	-- AddLine, and nothing else: no Show(), no SetOwner(). pcall keeps a client
	-- whose tooltip lacks AddLine from taking the whole hover down with it.
	--
	-- The 5th argument is the client's WRAP flag (card t_cf2ad83c, U2/1). Without
	-- it a long reason widens the whole tooltip to fit its longest line — the
	-- single most visible defect on the audit's list, because it is on every
	-- hover.
	for i = 1, #lines do
		local l = lines[i]
		local r, g, b = colorTriple(l.colour == "green" and TOOLTIP_GREEN
			or l.colour == "amber" and TOOLTIP_AMBER or TOOLTIP_GREY)
		local ok = pcall(tip.AddLine, tip, l.text, r, g, b, true)
		if not ok then pcall(tip.SetText, tip, l.text) end
	end
end

-- Install ONCE. The modern path first, the HookScript fallback second — the
-- reference's own pair, in the reference's own order, because that pair is the
-- evidence this API surface exists on this client build.
--
-- Card t_92e703ac: the PRE-call is preferred — it is the only surface that can
-- put the line above another addon's (see the block above). The post-call is
-- kept as the fallback for a client without AddTooltipPreCall, and it is
-- registered INSTEAD of the pre-call, never both, so the line can never print
-- twice.
-- (fk/tooltip-shift-details) The Shift swap for tooltips whose owner does not
-- re-set them on its own (see TOOLTIP_UI.onModifierChanged). Installed with the
-- pre-call only: the post-call fallback appends, and its tooltip is not rebuilt
-- in place.
local function installShiftSwap()
	if TOOLTIP_UI.modifierFrame ~= nil or type(CreateFrame) ~= "function" then return end
	local ok, f = pcall(CreateFrame, "Frame")
	if ok and type(f) == "table" and f.RegisterEvent and f.SetScript then
		pcall(f.RegisterEvent, f, "MODIFIER_STATE_CHANGED")
		pcall(f.SetScript, f, "OnEvent", function(_, _, key)
			TOOLTIP_UI.onModifierChanged(key)
		end)
		TOOLTIP_UI.modifierFrame = f
	end
end

local tooltipHooked = false
local function installTooltipHook()
	if tooltipHooked then return end
	tooltipHooked = true
	local processor = TooltipDataProcessor
	local dataType = type(Enum) == "table" and type(Enum.TooltipDataType) == "table"
		and Enum.TooltipDataType.Item or nil
	if type(processor) == "table" and dataType ~= nil then
		if type(processor.AddTooltipPreCall) == "function" then
			processor.AddTooltipPreCall(dataType, tooltipPreCall)
			installShiftSwap()
			return
		end
		if type(processor.AddTooltipPostCall) == "function" then
			processor.AddTooltipPostCall(dataType, tooltipPostCall)
			return
		end
	end
	-- Fallback for unexpected API changes during beta.
	if GameTooltip and type(GameTooltip.HookScript) == "function" then
		GameTooltip:HookScript("OnTooltipSetItem", function(self)
			tooltipPostCall(self, nil)
		end)
	end
end

-- The marker: the UPGRADE arrow -- a texture on the BAG BUTTON (the button
-- is the anchor; the frame is inert bookkeeping). Named
-- ChestAdvisorMarker_<n> as its pool bookkeeping frame so tests can find
-- and count it (f.__button and f.__arrow connect the frame to the button
-- render). A texture, not a fontstring: the fontstring label was the bug
-- F-NEW-1 corrects (clipped to nothing readable on this client), and the
-- client can render font glyph chars as missing-glyph squares
-- (ForeverGear/Bags.lua:77-78).
--
-- The §5a amendment of docs/whisperstone/phase-d-live-gate.md (2026-09-30,
-- the maintainer's ruling on the beta client: "All we need is the green arrow",
-- "Arrow only -- drop the bar") retires the old W1 orange bar
-- (f.__texture) and its "DO-NOT: keep it" obligation -- the player's own
-- verdict supersedes. The arrow is all that is left (§5b corrects where it
-- lives -- see below).
--
-- §5b (phase-d-live-gate 2026-09-30, the live-verified ruling that supersedes
-- the §5a sentence below it): the marker frame is INERT PAINT — a pool /
-- bookkeeping object only. It is NOT mouse-enabled (the cell's mouse belongs
-- to the bag button, and a mouse-enabled frame over the cell is exactly the
-- defect the player hit in install #5: "I can no longer pick up the chest or
-- interact with it"). The visible arrow is a texture whose anchor is the BAG
-- BUTTON (anchorMarker's render step: button:CreateTexture, marker.tga,
-- 18x18, TOPRIGHT+1,+1; button.ChestAdvisorUpgradeMarker is the (button,
-- marker) reference), and the hover contract is an OnEnter hook ON THE
-- BUTTON (button:HookScript — HookScript, never SetScript).
--
-- (§5a history, kept for the audit trail: "the arrow is all that is left,
-- and it is NOT a mouse target on its own (textures are not mouse targets) --
-- so the FRAME is the hover hit area (f:EnableMouse, below), and anchorMarker
-- sizes it to the marked bag cell (f:SetAllPoints(button)) so the visible
-- marker sits INSIDE the area that receives the mouse." §5b withdraws that
-- sentence: in this build the frame is not mouse-enabled, hover rides the
-- button, and SetAllPoints no longer sizes a visible marker.)
--
-- Colorblind-safe marks. ON unless ChestAdvisorDB.markers.glyphs is exactly
-- false (audit C2, "One Ledger": the shape carries the meaning consistently once
-- the hues are unified). A missing key (an older saved table, a fresh character)
-- now reads as on; a player who turned them off keeps them off.
-- No new art and no TOC change: a white ASCII glyph is drawn on the existing
-- arrow and on the trade-off chip. Exotic symbols become missing-glyph
-- squares in this client's font (the fontstring-marker bug), so the two
-- shapes are "+" and "^".
ChestAdvisor.markerGlyphs = { upgrade = "+" }

function ChestAdvisor._glyphsOn()
	local db = rawget(_G, "ChestAdvisorDB")
	local markers = type(db) == "table" and db.markers or nil
	return not (type(markers) == "table" and markers.glyphs == false)
end

function ChestAdvisor._paintGlyph(button, kind, anchor)
	if type(button) ~= "table" then return end
	local glyph = button.ChestAdvisorMarkerGlyph
	local words = ChestAdvisor.markerGlyphs
	local text = type(words) == "table" and words[kind] or nil
	local show = ChestAdvisor._glyphsOn() and type(text) == "string"
	if not show then
		if type(glyph) == "table" and type(glyph.SetShown) == "function" then
			pcall(glyph.SetShown, glyph, false)
		end
		return
	end
	if type(glyph) ~= "table" and type(button.CreateFontString) == "function" then
		local ok, fs = pcall(button.CreateFontString, button, nil, "OVERLAY", "GameFontHighlightSmall")
		if ok and type(fs) == "table" then
			glyph = fs
			button.ChestAdvisorMarkerGlyph = glyph
			if type(glyph.SetTextColor) == "function" then
				pcall(glyph.SetTextColor, glyph, 1, 1, 1, 1)
			end
		end
	end
	if type(glyph) ~= "table" then return end
	local rel = (type(anchor) == "table") and anchor or button
	if type(glyph.ClearAllPoints) == "function" then pcall(glyph.ClearAllPoints, glyph) end
	if type(glyph.SetPoint) == "function" then
		pcall(glyph.SetPoint, glyph, "CENTER", rel, "CENTER", 0, 0)
	end
	if type(glyph.SetText) == "function" then pcall(glyph.SetText, glyph, text) end
	if type(glyph.SetShown) == "function" then pcall(glyph.SetShown, glyph, true) end
end

-- Pre-anchor, the frame carries a W1 placeholder box (24x10, from
-- makeMarker). That box is the geometry of a SUPPRESSED marker -- a marker
-- whose slot button is absent/hidden never reaches the anchor/texture step
-- and is the state the B1 suppressed-marker test reads. It is not a size the
-- visible marker should ever wear in game (the visible arrow is the
-- 18x18 button texture).
--
-- Naming the pool frame ChestAdvisorMarker_<n> preserves the countable
-- convention the shipped tests already rely on (tests/upgrade_test.js:939,
-- tests/upgrade_test.js:1209, tests/upgrade_test.js:1361).
local function makeMarker(index, link, verdict, reason, roleLabel, slotWordText, arbitration)
	local f = markerPool[index]
	if not f then
		f = CreateFrame("Frame", "ChestAdvisorMarker_" .. index)
		-- §5b (phase-d-live-gate 2026-09-30): the frame is a POOL /
		-- bookkeeping object only. The visible arrow is a texture on the
		-- BAG BUTTON (see anchorMarker's render step) and the hover hook
		-- rides the button's own mouse — the frame carries neither in this
		-- round. The W1 orange bar (f.__texture, SetColorTexture) is
		-- retired (maintainer's ruling, §5a; carried into §5b).
		--
		-- NOT EnableMouse'd — the cell's mouse belongs to the button.
		-- The old §5a frame covered the cell with a mouse surface and
		-- intercepted every click at the marked slot — the player's live
		-- report on install #5, 2026-09-30 21:24:
		-- "Marker is on the chest but I can no longer pick up the chest or
		-- interact with it."
		--
		-- The 24x10 placeholder box (set below) is the geometry of a
		-- SUPPRESSED marker: the stub keeps it as-is so the B1
		-- suppressed-marker test can still read (width, height) from
		-- this state. §5b's "pool frame MAY remain so long as it is never
		-- mouse-enabled and never carries the visible arrow at cell size"
		-- is satisfied by this frame.
		f:SetSize(24, 10)
		f:EnableMouse(false)
		-- The arrow texture lives on the BUTTON (button:CreateTexture),
		-- created inside anchorMarker's render step (§5b geometry table,
		-- "marker" row). f.__arrow is retained as the addon-internal
		-- reference for R10 / AC10 marker-path assertions; it is set in
		-- anchorMarker alongside the actual CreateTexture call.
		-- Hover hooks (OnEnter / OnLeave) live on the BUTTON, installed
		-- in anchorMarker via button:HookScript — never on the frame.
		-- Do NOT SetShown(true) here: the anchor decision (anchorMarker)
		-- decides.
		markerPool[index] = f
	end
	-- Card t_89440dfa: the chip and the arrow share this pool and this frame
	-- shape; `__kind` is the honest label of which mark the frame is carrying
	-- this scan ("arrow" for UPGRADE, "chip" for TRADE_OFF). Set from the
	-- verdict, and clearMarkers drops it again so a reused frame can never keep
	-- a stale kind.
	f.__kind     = "arrow"
	f.__verdict  = verdict
	f.__reason   = reason
	f.__role     = roleLabel
	f.__link     = link
	-- Wonder audit A-1: the row's arbitration rides the frame, so anchorMarker
	-- can write it into the button's hover data. Without it the chip hover's
	-- data table has no `arbitration` key and wordFor can never say Sidegrade.
	f.__arbitration = arbitration
	-- Card t_e9a07624 (B4): the row's own slot WORD travels with the row. The
	-- hover used to recover it by parsing the link, which could never work (see
	-- installOnEnter). Stored here and copied onto the bag button at anchor time.
	f.__slotWord = slotWordText
	-- Do NOT SetShown(true) here and do NOT register in activeMarkers yet:
	-- the anchor decision (anchorMarker) is what makes the marker
	-- primary-visible. A marker whose slot button is absent/hidden stays
	-- created (suppressed-state box assertable; no arrow texture and no
	-- button hook were made) but is SUPPRESSED
	-- -- shown count is zero for that item. See anchorMarker and
	-- "B, t_b9c4291e".
	return f
end

-- Install the hover explanation ONCE per bag button (card t_89440dfa hoisted
-- this out of anchorMarker so the arrow and the trade-off chip share ONE hover
-- contract — the chip needs the same explanation, from the same data, and a
-- second copy would be a second thing to keep in step).
--
-- ⚠ Card t_e9a07624 (B2/B3) — TWO defects lived in the previous form of this
-- installer, and they are fixed by ONE change of shape:
--
--   B2 STACKED HOOKS. There was no once-per-button guard while anchorMarker
--   calls this on EVERY anchor, so each rescan appended another OnEnter and
--   another OnLeave hook to the same pooled Blizzard button — one pair per
--   scan, for the life of the session. A live bag-rescan loop is exactly the
--   churn that makes a button accumulate dozens.
--
--   B3 GHOST HOVER (the owner's live report: "shows the item in the bag after
--   I sell it"). The closure captured the POOL FRAME (`fr`) and read
--   `fr.__data`. clearMarkers hides the arrow and drops __verdict/__kind/
--   __arrow but the pool FRAME — and therefore the closure's captured
--   reference to it — survives the scan. So a sold/moved/vacated cell kept
--   explaining the item that used to be there whenever the client's GameTooltip
--   did not own the button at that moment (which is most likely on an EMPTY
--   cell — the exact case the player hit).
--
-- The fix is the shape the QUEST surface already uses (installQuestHover): the
-- guard table makes install idempotent per button, and the hook reads the
-- BUTTON's OWN live data table — `button.__chestAdvisorBagData` — which
-- anchorMarker writes on every anchor and clearMarkers drops with the arrow.
-- A button whose item is gone has no data, so the hover explains nothing; and
-- no second hook is ever added.
--
-- HookScript composes with the client's own handlers; SetScript would replace
-- them (a §5b rejected alternative — it clobbers the client's OnEnter on
-- Blizzard's item button; the reference uses HookScript throughout:
-- ForeverGear/Bags.lua, GroupLoot.lua:231-238, Quest.lua:214-222).
--
-- ⚠ Card t_e9a07624 (B4/B5) — the explanation is now ONE ruled line and the
-- internal tokens are gone:
--
--   * B5: the raw `role: / verdict: / reason:` lines are REMOVED. They were
--     debug output on the player's tooltip; the ruled verdict line below
--     already states the answer, and /up diag is where a reader asks for the
--     rest. (The wording restyle is the audit's U2, a different card — this
--     change only stops the leak.)
--
--   * B4: the slot word comes from the ROW (d.slotWord), which the scan wrote
--     from the item's own equipLocation — never from a hand-parse of the link.
--     The old derivation was
--         select(2, string.match(dlink, "^item:(%d+)"))
--     and it could NEVER yield a number: `^item:` cannot match a coloured
--     `|cff…|Hitem:…` link (itemIDOf's `item:(%d+)` does), and a pattern with a
--     SINGLE capture returns only ONE value, so `select(2, …)` is always nil.
--     `dinv` therefore always fell back to 5, and every item — the owner's
--     two-handed mace included — read "this chest".
--
-- ⚠ The verdict-aware branch: an UPGRADE keeps the ruled "UPGRADE (this <slot>
-- beats what you have)" line; the third outcome says "TRADE-OFF (better on some
-- stats, worse on others — your call)". Any other verdict keeps the generic
-- wording. The verdict is read from d.verdict, which the walk writes from the
-- SAME comparator return the marker's appearance uses.
local bagHookedButtons = {}         -- button -> true, hover installed ONCE (B2)
local function installOnEnter(btn)
	if type(btn) ~= "table" then return end
	if type(btn.HookScript) ~= "function" then return end
	if bagHookedButtons[btn] then return end
	bagHookedButtons[btn] = true
	btn:HookScript("OnEnter", function(self)
		-- The BUTTON's own data, not a captured pool frame (B3). Absent on a
		-- vacated/sold/reused cell -> nothing to explain.
		local d = self.__chestAdvisorBagData
		if type(d) ~= "table" then return end
		-- §5b tooltip, shape 2 (the implementer's choice, named in
		-- this commit): KEEP the addon's own getScanTip() tip, give
		-- it a position via SetOwner(button, "ANCHOR_RIGHT")
		-- (the house's live-proven positioned pattern —
		-- WoWAI.lua:2690 + five siblings, ForeverGear/UI.lua:149),
		-- and guard so it is never shown while the client's
		-- tooltip owns that button — the guard is not optional in
		-- either shape.
		local clientTip = GameTooltip
		local clientOwns = false
		if clientTip and type(clientTip.IsOwned) == "function" then
			local ok, owns = pcall(function() return clientTip:IsOwned(btn) end)
			clientOwns = ok and owns == true
		end
		if not clientOwns then
			local tip = getScanTip()
			if tip then
				-- B4: the slot word is the ROW's own, written by the scan from
				-- the item's equipLocation. "slot" only if a row carries none.
				local slotWordText = d.slotWord or "slot"
				local ok = pcall(function()
					tip:SetOwner(btn, "ANCHOR_RIGHT")
					tip:ClearLines()
					if type(d.link) == "string" then
						pcall(tip.SetHyperlink, tip, d.link)
					end
					-- U2/b (card t_cf2ad83c): the PLAYER WORDS, read through the
					-- one table the item tooltip also reads, so the two hover
					-- surfaces cannot drift. The tokens themselves (d.verdict)
					-- are the comparator's contract and are unchanged.
					-- Card t_8e171c28: the word is asked of the ROW (wordFor /
					-- tradeOffTail), so an arbitrated Sidegrade is not described
					-- on this surface as the ordinal trade-off it is not.
					if d.verdict == "UPGRADE" then
						explainLine(tip, TOOLTIP_PREFIX .. TOOLTIP_UI.wordFor(d)
							.. " (this " .. slotWordText .. " beats what you have)")
					else
						explainLine(tip, TOOLTIP_UI.wordFor(d)
							.. " (this " .. slotWordText .. ")")
					end
					tip:Show()
				end)
				if not ok then tip:SetShown(true) end
			end
		end
		self.__chestAdvisorBagHover = true
	end)
	btn:HookScript("OnLeave", function(self)
		self.__chestAdvisorBagHover = nil
		local tip = getScanTip()
		if tip then tip:SetShown(false) end
	end)
end

-- The visible item button for a (bag, slot) cell, or nil.
--
-- In the pinned client the bag item slots are dynamically created ItemButtons
-- from a frame pool, and the only stable (bag, slot) -> item-button lookup is
-- ContainerFrameUtil_GetItemButtonAndContainer(bag, slot); the legacy global
-- name is the fallback for a client that keeps the old frames. Extracted here
-- because BOTH anchor decisions (the UPGRADE arrow and the trade-off chip,
-- card t_89440dfa) must resolve the cell the same way — one lookup, one answer.
local function findBagButton(bag, slot)
	if type(ContainerFrameUtil_GetItemButtonAndContainer) == "function" then
		local ok, itemButton = pcall(ContainerFrameUtil_GetItemButtonAndContainer, bag, slot)
		if ok and type(itemButton) == "table" and itemButton:IsShown() then
			return itemButton
		end
	end
	if type(_G) == "table" then
		local legacy = _G["Bag" .. tostring(bag) .. "Slot" .. tostring(slot)]
		if type(legacy) == "table" and legacy:IsShown() then return legacy end
		-- Card t_ee6dec52: the BANK's fixed slots are their own globals on the
		-- classic clients (BankFrameItem<n> — bag -1, the fixed bank). The
		-- modern client pools bank item buttons like bag slots, which the util
		-- lookup above already covers; this arm is only reached when that
		-- lookup missed. A client that names nothing returns nil and the
		-- marker is suppressed rather than pinned to a guessed position.
		if bag == -1 then
			local bankBtn = _G["BankFrameItem" .. tostring(slot)]
			if type(bankBtn) == "table" and type(bankBtn.IsShown) == "function"
				and bankBtn:IsShown() then
				return bankBtn
			end
		end
	end
	return nil
end

-- ---- Card t_ee6dec52: which containers this scan walks ------------------------
-- The walk used to be `for bag = 0, 4`. The card's surface list adds the bank
-- and the reagent bank, so the walk asks for a LIST instead: the bag containers
-- always, and the bank's own containers only while the bank window is showing —
-- the same rule the bag windows already follow (a mark is pinned only to a
-- visible button, and a closed bank has no visible buttons).
--
-- The bank's container IDs are the client's own (Constants.lua, SF.BANK_BAGS:
-- fixed bank slots -1 plus bank bags 5..11). The reagent bank's id is READ from
-- the client instead of assumed: Classic Era has no reagent bank at all, so a
-- build that names none contributes no container rather than scanning a
-- phantom id. A reagent bank holds materials, which are never in scope, so its
-- contribution is usually zero rows — the surface is walked anyway, because
-- "in scope" is a property of the walk, not of today's contents.
ChestAdvisor._reagentBankBag = function()
	local c = rawget(_G, "Constants")
	local ic = type(c) == "table" and c.InventoryConstants or nil
	if type(ic) == "table" then
		local v = ic.REAGENTBANK_CONTAINER or rawget(ic, "ReagentbankContainer")
		if type(v) == "number" then return v end
	end
	local v = rawget(_G, "REAGENTBANK_CONTAINER")
	if type(v) == "number" then return v end
	return nil
end

ChestAdvisor._bankShown = function()
	local bf = rawget(_G, "BankFrame")
	if type(bf) == "table" and type(bf.IsShown) == "function" then
		local ok, shown = pcall(bf.IsShown, bf)
		if ok and shown == true then return true end
	end
	return ChestAdvisor._bankOpen == true
end

ChestAdvisor._bankBags = function()
	local host = rawget(_G, "StatForge")
	local list = type(host) == "table" and host.BANK_BAGS or nil
	if type(list) == "table" then return list end
	-- Harness shape (no host table loaded): the same list Constants.lua ships.
	return { -1, 5, 6, 7, 8, 9, 10, 11 }
end

ChestAdvisor._walkContainers = function()
	local out = { 0, 1, 2, 3, 4 }
	if not ChestAdvisor._bankShown() then return out end
	local bankBags = ChestAdvisor._bankBags()
	for i = 1, #bankBags do out[#out + 1] = bankBags[i] end
	local reagent = ChestAdvisor._reagentBankBag()
	if reagent ~= nil then
		local dup = false
		for i = 1, #out do
			if out[i] == reagent then dup = true break end
		end
		if not dup then out[#out + 1] = reagent end
	end
	return out
end

-- Anchor a marker to the bag slot it belongs to.
--
-- B (the gate round 3, t_b9c4291e): in the pinned client (Gethe/wow-ui-source@
-- forever), bag item slots are dynamically created ItemButtons drawn from a
-- frame pool, not global "Bag<X>Slot<Y>" frames
-- (Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua:777 — CreateFramePool;
-- line 2245 — the util API that pairs them;
-- Shared/MainMenuBarBagButtons.lua:153-158 — GetBagID / CharacterBag0Slot,
-- pool-scoped, none of them a global).
--
-- The only stable (bag, slot) -> item-button lookup the pinned client
-- exposes is ContainerFrameUtil_GetItemButtonAndContainer(bag, slot). When
-- the bag window is not showing right now — or the slot is hidden/ambiguous
-- behind a different bag — that lookup misses.
--
-- Task contract: "show marker ONLY when linked to its matching visible bag
-- slot. If button absent/hidden/ambiguous, suppress marker and expose
-- diagnostic reason; never invent a screen position." So:
--
--   * Real pin — the marker frame (inert paint, §5b) stays the pool /
--     bookkeeping object; the VISIBLE marker is the arrow texture on the
--     visible item button (button:CreateTexture, 18x18, TOPRIGHT +1,+1 —
--     the §5b corrected geometry, superseding the old "parent + anchor at
--     BOTTOMLEFT" sentence), and the hover contract (OnEnter) is a hook on
--     the button (button:HookScript), which already owns the cell's mouse.
--     SetShown(true) the frame and register in activeMarkers. The marker
--     draws where the slot is.
--   * Miss — do NOT fall back to UIParent (that is inventing a screen
--     position). Leave the created-but-hidden marker for geometry checks
--     (size + suppressed-state box still assertable; the arrow texture and
--     button hook simply were not created) and stash a diagnostic
--     string that a test (or /upgrade diag) can read from the
--     verdict. No activeMarkers registration, no SetShown, so the shown
--     count for this item is zero and the marker cannot be confused with
--     a "floating badge".
local function anchorMarker(f, bag, slot, link, slotWordText)
	local button = findBagButton(bag, slot)

	local diag = "bag-slot anchor (diagnostic)"
	if type(button) == "table" then
		-- §5b (phase-d-live-gate 2026-09-30): the marker path has NO mouse
		-- surface and the visible arrow is a texture whose relative is the
		-- BUTTON — the geometry pinned in §5b's corrected table:
		--   button:CreateTexture(nil, "OVERLAY", nil, 7)
		--   SetTexture("Interface\\AddOns\\Touchstone\\ChestAdvisor\\marker.tga")
		--   SetSize(18, 18)
		--   SetPoint("TOPRIGHT", button, "TOPRIGHT", 1, 1)
		-- The arrow is stored on the button under ChestAdvisor's own
		-- namespace (button.ChestAdvisorUpgradeMarker), so the
		-- reference addon's `button.ForeverGearUpgradeMarker` stays
		-- exclusively ForeverGear's and can never be read, hidden or
		-- re-pointed by ChestAdvisor's suppress/re-anchor paths. A
		-- ChestAdvisor-namespaced texture is still reused across
		-- scans (the marker guard below) so repeated scans do not
		-- leak a texture per scan on Blizzard's button.
		--
		-- Hover rides the button's own mouse: button:HookScript("OnEnter", …)
		-- / ("OnLeave", …) — HookScript, never SetScript (SetScript clobbers
		-- the client's own OnEnter on Blizzard's item button, a §5b
		-- rejected alternative).
		--
		-- The pool frame (f) is never mouse-enabled and never carries the
		-- visible arrow at cell size (§5b permits its continued existence
		-- for bookkeeping: marker name, f.__arrow reference, the B1/B3
		-- suppress + shown-count tests).
		-- Card t_ee6dec52: the green arrow is the mark module's FRAME (raised
		-- FrameLevel(button) + 2 so the cooldown swipe and the stack count
		-- cannot paint over it, with its own §10 geometry and the one shared
		-- clock), and the amber trade-off chip stays the quiet colour square
		-- this addon has always drawn. They cannot share a texture any more:
		-- a texture made on the button is drawn under the button's own
		-- children, which is exactly what the card forbids for the arrow.
		--
		-- The namespaced field `button.ChestAdvisorUpgradeMarker` still means
		-- "the mark on this button" — it holds the arrow frame for an UPGRADE
		-- row and the chip texture for a TRADE_OFF row, so every existing
		-- reader (teardown, hover, the flash, the tests) keeps ONE handle.
		-- The chip's texture is remembered separately (and only reused as a
		-- chip) so a cell that flips between the two marks can never show
		-- both at once.
		local chip = (type(button.ChestAdvisorChipTexture) == "table")
			and button.ChestAdvisorChipTexture or nil
		local marks = marksModule()
		local arrowFrame = nil
		-- S4 (card t_d7cf1998): only UPGRADE is marked. Hide any chip a
		-- previous scan left here (defensive teardown), then ask the mark
		-- module for the arrow. With the bagMark toggle OFF the arrow is
		-- simply not drawn.
		if chip and type(chip.SetShown) == "function" then
			pcall(chip.SetShown, chip, false)
		end
		if marks and ChestAdvisor._bagMarkOn() then
			arrowFrame = marks.Attach(button)
		elseif marks then
			marks.Detach(button)
		end
		f.__arrow = arrowFrame
		button.ChestAdvisorUpgradeMarker = arrowFrame or chip
		-- Bookkeeping (pool-frame side): which cell this frame's arrow lives
		-- on. §5b's frame carries no parent/anchor, so the (frame -> cell)
		-- pairing — the "each marker pins to its OWN slot" contract the B
		-- tests assert — is exposed here for test/inspection.
		f.__button = button
		-- Hover hooks: the frame's OnEnter/OnLeave (retired — §5b's
		-- geometry table, "hover" row) move to the BUTTON, which already
		-- owns the mouse and the whole cell. The shared installer is
		-- hoisted above anchorMarker (card t_89440dfa) so the trade-off
		-- chip's cell gets the same explanation from the same data.
		--
		-- Card t_e9a07624 (B2/B3): the installer is idempotent per button
		-- and its hook reads the BUTTON's own row — so the row must be
		-- written HERE, on every anchor, and (in clearMarkers) dropped with
		-- the arrow. A stale assignment would be the ghost hover; writing it
		-- fresh each anchor is what makes the vacated cell explain nothing.
		button.__chestAdvisorBagData = {
			link = link, verdict = f.__verdict, reason = f.__reason,
			role = f.__role, slotWord = slotWordText,
			arbitration = f.__arbitration,
		}
		installOnEnter(button)
		-- Re-show the arrow we are drawing on this button. This is the HAZARD
		-- the card calls out (variant B / "naive fix"): clearMarkers() runs at
		-- the top of EVERY scan and now hides the button's texture for every
		-- pooled frame (teardown of the live-bug-1 ghost). Without this
		-- re-show, the anchor branch that just (re- or new-)created the
		-- texture on this very button would be immediately re-hidden by that
		-- same scan, so the common "upgrade sitting in the bag, player
		-- rescans / a drag moved it to another cell" path would paint a
		-- marker that is never visible — the player loses the only hint the
		-- cell is an upgrade. The pcall matches the file's own suppress/
		-- re-anchor guard style (:466-468, :550-554): a client that already
		-- destroyed the texture cannot abort the anchor walk.
		if type(f.__arrow) == "table" and type(f.__arrow.SetShown) == "function" then
			pcall(f.__arrow.SetShown, f.__arrow, true)
		end
		ChestAdvisor._paintGlyph(button, "upgrade", f.__arrow)
		f:SetShown(true)
		diag = "anchored to: " .. tostring(button.name or button)
		-- Register in activeMarkers AFTER the anchor decision, so a marker
		-- that is created but suppressed does not count as live.
		activeMarkers[link] = f
	else
		-- The button was not visible (or no button was found). If we
		-- previously attached a marker onto it, hide it: this is the W1
		-- "close the bag → marker hides" path the reference's
		-- hideMarkersInFrame implements (Bags.lua:333-349, "when the bag
		-- window is closed, hide markers in the frame").
		if button and type(button.ChestAdvisorUpgradeMarker) == "table"
			and type(button.ChestAdvisorUpgradeMarker.SetShown) == "function" then
			pcall(button.ChestAdvisorUpgradeMarker.SetShown,
				button.ChestAdvisorUpgradeMarker, false)
		end
		f:SetShown(false)
		diag = "no visible bag-slot button for bag=" .. tostring(bag)
			.. " slot=" .. tostring(slot)
			.. " — marker suppressed (never invent a screen position)"
	end
	-- Expose the diagnostic on the marker so a test or a /upgrade diag can
	-- find WHICH path ran and why. f.__kind is already set by makeMarker from
	-- this frame's verdict ("arrow" | "chip"), so a reader can tell the two
	-- marks apart after the fact.
	f.__anchorDiag = diag
	return true
end

-- B3 (the gate round 2): markerNext used to grow monotonically, so every rescan
-- that produced at least one UPGRADE allocated a brand-new pool slot — in a
-- live session (constant bag churn) the pool of marker frames grew without
-- bound. clearMarkers is the natural reset point: a scan that re-runs after
-- a clear starts allocation back at index 1, reusing markerPool[1] and
-- friends instead of creating new frames. The pool therefore grows only to
-- the maximum simultaneous marker count, never past it.
-- B, t_b9c4291e: capacity is measured against markerNext (this scan's
-- allocation count — active AND suppressed markers alike), not the size of
-- activeMarkers. activeMarkers only ever holds SHOWN markers, so a scan
-- that suppressed everything would otherwise think it had infinite headroom
-- and hand out a fresh frame every time. clearMarkers resets markerNext to
-- 0 at the start of each scan, so the cap naturally re-applies per scan.
local function clearMarkers()
	-- Hide every allocated pool frame: both the active ones (registered in
	-- activeMarkers) and the suppressed ones (created here but not
	-- registered). We walk markerPool directly — that is the single
	-- authoritative list of frames this addon has allocated. Frames that are
	-- already hidden are left alone; the cost is one call per frame.
	for _, f in pairs(markerPool) do
		if type(f) == "table" then
			f:SetShown(false)
			f.shown = false
			-- Live-bug-1 teardown (2026-10-01, E5 install #9): the visible
			-- arrow is a texture parented to the BAG BUTTON, not to this pool
			-- frame (§5b geometry, anchorMarker's render step). Hiding the
			-- pool frame therefore leaves the button's arrow texture shown —
			-- which is why a now-empty, vacated or re-used cell keeps a
			-- "stale/ghost" arrow after its item is equipped, moved, or the
			-- bag re-scans. The client pools slot buttons, so the button (and
			-- its texture) outlives the item; only the addon can hide it.
			--
			-- A markerPool walk reaches the button because pool frames keep
			-- their f.__button until the next scan reassigns it, and
			-- clearMarkers() runs at the top of every scan — so at teardown
			-- f.__button still points at the PREVIOUS scan's button. That is
			-- what makes this single teardown point sufficient to clear both
			-- the equip case (item leaves the slot) and the move case 6b
			-- (item drag-re-anchored to a different cell, vacated cell must
			-- not keep the arrow).
			--
			-- Guard style matches the file's own suppress/re-anchor paths
			-- (:466-468 and :550-554): a SetShown(false) inside pcall, so a
			-- client that has already destroyed the texture cannot abort the
			-- teardown walk. Then drop the f.__button reference so a dead
			-- handle is not retained past teardown.
			local btn = f.__button
			-- Card t_ee6dec52: the green arrow is the mark module's frame, so
			-- teardown asks the module to take it off the button (hides it and
			-- unregisters it from the shared clock). The chip texture below is
			-- still the addon's own namespaced texture.
			local marks = marksModule()
			if marks and type(btn) == "table" then
				marks.Detach(btn)
			end
			if type(btn) == "table"
				and type(btn.ChestAdvisorUpgradeMarker) == "table"
				and type(btn.ChestAdvisorUpgradeMarker.SetShown) == "function" then
				pcall(btn.ChestAdvisorUpgradeMarker.SetShown,
					btn.ChestAdvisorUpgradeMarker, false)
			end
			-- Card t_e9a07624 (B3 — THE GHOST HOVER FIX). The arrow was
			-- hidden but the hover row survived on the pooled button, so a
			-- sold/equipped/moved item kept being explained on its now-empty
			-- cell (the owner's live report). The hover hook reads the
			-- BUTTON's data now (installOnEnter), so dropping it HERE — at
			-- the same teardown point that already hides the arrow — is what
			-- makes a vacated cell silent. This is the exact pairing the
			-- existing Live-bug-1 test never covered: it asserted the ARROW
			-- was hidden, which stayed true while the hover still lied.
			if type(btn) == "table" then
				btn.__chestAdvisorBagData = nil
				ChestAdvisor._paintGlyph(btn, nil)
			end
			f.__button = nil
			-- Card t_89440dfa: drop the mark's identity with its button, so a
			-- reused pool frame cannot be read as carrying the PREVIOUS scan's
			-- verdict/kind. The next makeMarker re-asserts all three.
			f.__verdict = nil
			f.__kind = nil
			f.__arrow = nil
			f.__slotWord = nil
			f.__arbitration = nil
		end
	end
	for link in pairs(activeMarkers) do
		activeMarkers[link] = nil
	end
	-- Reset the allocation pointer: next scan starts over at index 1 and
	-- reuses markerPool[1] and friends, not a new frame per scan.
	markerNext = 0
end

-- ---- W1 (t_f793ace7): refresh-on-bag-open, ported from ForeverGear ----
--
-- The bag UI on the pinned client (Gethe/wow-ui-source@forever) does NOT send
-- BAG_UPDATE / BAG_UPDATE_DELAYED in this flow — it is bag-FRAME driven: bag
-- windows are frame pools (ContainerFrameCombinedBags with EnumerateValidItems,
-- ContainerFrameContainer.ContainerFrames, classic ContainerFrame<i>), created
-- when the bag is opened, and refreshed on UpdateItems / the OpenBackpack & co.
-- entry points. The reference that ships in this client (ForeverGear/Bags.lua)
-- therefore never relies solely on the event path while bags are closed:
-- it hooks OnShow (Bags.lua:367-389), the bag-open functions (Bags.lua:391-412,
-- 457-462), and gates every refresh on AnyBagFrameShown (Bags.lua:236-257).
-- A prior ChestAdvisor revision registered BAG_UPDATE only and shipped a marker
-- that could not appear through the real open-and-lace flow (the bag window was
-- closed during the BAG_UPDATE event, so no slot button was visible and the
-- marker was suppressed). This block hooks the same surface the reference hooks
-- and re-scans only when a bag window is actually shown.
--
-- Design choice: the refresh is a *rescan* (ChestAdvisor.scan()), not a per-button
-- patch. ChestAdvisor's marker model anchors to the slot button and re-builds from
-- current state on each scan; that is the correct primitive here. We deliberately
-- do NOT import the reference's upgradeCache or the per-button EnsureMarker patch,
-- because ChestAdvisor's anchor path (the "never invent a screen position" rule)
-- is what makes the marker live on the button in the first place, and the reference's
-- own comment (Bags.lua:375-376) is just to refresh "when the bag actually becomes
-- visible."
--
-- This file is loaded as its own addon, so every local below must be defined
-- before any later use (tests/order_check.js enforces this). We only reference
-- locals defined ABOVE this point (clearMarkers, buildSpec, ChestAdvisor.scan
-- are all already in scope or assigned by the time the C_Timer callbacks fire).

local refreshGen = 0
local hookedOnShowFrames = {}
local hookedUpdateItemsFrames = {}
local hookedBagOpenFunctions = {}

-- True if any bag window on this client is currently shown. Mirrors
-- Bags:AnyBagFrameShown (Bags.lua:236-257). A nil window (the client did not
-- create it at this moment) is treated as "not visible," not as an error.
local function anyBagFrameShown()
	local cb = rawget(_G, "ContainerFrameCombinedBags")
	if type(cb) == "table" and cb:IsShown() then return true end
	-- Card t_ee6dec52: the bank is a mark surface now, so an open bank counts
	-- as "a container window is showing" for the same reason an open bag does.
	if ChestAdvisor._bankShown() then return true end
	local container = rawget(_G, "ContainerFrameContainer")
	if type(container) == "table" and container.ContainerFrames then
		for _, f in ipairs(container.ContainerFrames) do
			if type(f) == "table" and f:IsShown() then return true end
		end
	end
	local classic = tonumber(rawget(_G, "NUM_CONTAINER_FRAMES")) or 5
	for i = 1, classic do
		local f = rawget(_G, "ContainerFrame" .. i)
		if type(f) == "table" and type(f.IsShown) == "function" and f:IsShown() then
			return true
		end
	end
	return false
end

-- The scan entry every refresh path routes through. Performs a gated rescan;
-- the generation token dedupes overlapping callbacks (stale ones from a prior
-- open call drop out at the myGen ~= refreshGen check).
ChestAdvisor._onContentRefresh = function()
	-- Gate: never re-scan while the bag UI is closed. (Bags.lua:526-528:
	-- "Do not rescan every bag item while the bag UI is closed.")
	if anyBagFrameShown() then
		ChestAdvisor.scan()
		return true
	end
	return false
end

-- Schedule exactly one gated rescan (deduped by generation) for the next
-- C_Timer tick. A stale callback from an earlier open call bails out at the
-- generation check, so an open, close, open sequence produces exactly one
-- visible refresh (not three), matching the reference's pattern (Bags.lua:
-- 300-312, a generation token with the same purpose).
local function scheduleRefreshNow()
	refreshGen = refreshGen + 1
	local myGen = refreshGen
	if C_Timer and C_Timer.After then
		C_Timer.After(0, function()
			if myGen ~= refreshGen then return end
			ChestAdvisor._onContentRefresh()
		end)
	else
		ChestAdvisor._onContentRefresh()
	end
end

-- Hook every bag window's OnShow. The frame guard (hookedOnShowFrames) is
-- essential: double-wrapping would double-fire every open (the reference keeps
-- the same guard, Bags.lua:368-371). The reference implementation (Bags.lua:
-- 367-389) schedules a refresh one tick past the fire via C_Timer.After(0,...);
-- we do the same here, with a generation token preventing a stale callback
-- from a prior open call from double-rescanning.
local function hookFrameOnShow(frame)
	if type(frame) ~= "table" then return end
	if hookedOnShowFrames[frame] then return end
	if type(frame.HookScript) ~= "function" then return end
	frame:HookScript("OnShow", function()
		scheduleRefreshNow()
	end)
	hookedOnShowFrames[frame] = true
end

-- Hook a bag window's UpdateItems method (the client re-renders its buttons
-- here after loot/swap, reference Bags.lua:422-429 / 438-448). Guarded by the
-- per-frame table so a re-install does not double-wrap. We only refresh when
-- a bag window is actually shown, mirroring Bags:UpdateFrame's gate.
local function hookFrameUpdateItems(frame)
	if type(frame) ~= "table" then return end
	if hookedUpdateItemsFrames[frame] then return end
	if type(hooksecurefunc) ~= "function" then return end
	hooksecurefunc(frame, "UpdateItems", function()
		if anyBagFrameShown() then scheduleRefreshNow() end
	end)
	hookedUpdateItemsFrames[frame] = true
end

-- Hook the standard bag-open global functions. The reference hooks all four
-- (Bags.lua:459-462); we match that surface (OpenBackpack/ToggleBackpack
-- cover the window, OpenAllBags/ToggleAllBags reach the individual-bag
-- paths).
local function hookBagOpenFunction(functionName)
	if hookedBagOpenFunctions[functionName] then return end
	if type(_G[functionName]) ~= "function" then return end
	if type(hooksecurefunc) ~= "function" then return end
	hooksecurefunc(functionName, function()
		local frame = rawget(_G, "ContainerFrameCombinedBags")
		if type(frame) == "table" and frame:IsShown() then
			scheduleRefreshNow()
		end
	end)
	hookedBagOpenFunctions[functionName] = true
end

-- Install all the hooks. Called once at load and re-runnable on demand (the
-- guarded tables make every re-entry idempotent, so frames the client creates
-- lazily at open time still get exactly one hook each).
local function installRefreshHooks()
	-- Combined-bags frame pool.
	local combined = rawget(_G, "ContainerFrameCombinedBags")
	if type(combined) == "table" then
		hookFrameOnShow(combined)
		hookFrameUpdateItems(combined)
	end
	-- Individual modern bag frames.
	local container = rawget(_G, "ContainerFrameContainer")
	if type(container) == "table" and type(container.ContainerFrames) == "table" then
		for _, f in ipairs(container.ContainerFrames) do
			hookFrameOnShow(f)
			hookFrameUpdateItems(f)
		end
	end
	-- Classic container frames. Read the client's own pool count, with the
	-- same `or` fallback the reference uses (Bags.lua:252 / 276 / 452; default
	-- 13 there, 5 bag slots here).
	local classicCount = tonumber(rawget(_G, "NUM_CONTAINER_FRAMES")) or 5
	for i = 1, classicCount do
		hookFrameOnShow(rawget(_G, "ContainerFrame" .. i))
	end
	-- Card t_ee6dec52: the bank surface. The bank window itself (fixed slots,
	-- container -1) and the bank's bag windows (5..11) get the same OnShow
	-- hook, so opening the bank refreshes the marks exactly the way opening a
	-- bag does. The ids are the host's own list; the negative fixed-slot id is
	-- not a ContainerFrame and is skipped by the guard.
	hookFrameOnShow(rawget(_G, "BankFrame"))
	local bankBags = ChestAdvisor._bankBags()
	for i = 1, #bankBags do
		local id = bankBags[i]
		if type(id) == "number" and id > 0 then
			hookFrameOnShow(rawget(_G, "ContainerFrame" .. id))
		end
	end
	-- Open functions: the entry points that create-or-show bag windows.
	hookBagOpenFunction("OpenAllBags")
	hookBagOpenFunction("ToggleAllBags")
	hookBagOpenFunction("OpenBackpack")
	hookBagOpenFunction("ToggleBackpack")
end

-- Expose reinstall for the open-function hooks: the reference re-discovers
-- lazily created frames inside its open-function callback (Bags.lua:400-407);
-- the stub's OpenBackpack does the same so frames created at open time get
-- hooked. Also usable directly by tests.
local _installRefreshHooks = installRefreshHooks
ChestAdvisor._installRefreshHooks = installRefreshHooks

-- Expose the refresh so a later test or another addon can force a gated
-- rescan explicitly (the OnShow / open-function / UpdateItems hooks cover the
-- automatic paths).
ChestAdvisor.refreshOnBagOpen = function()
	_installRefreshHooks()
	return ChestAdvisor._onContentRefresh()
end

-- Fold (MightiePack Touchstone module): hook installation is deferred to
-- ChestAdvisor.Enable(). The function is already exposed as
-- ChestAdvisor._installRefreshHooks above.

-- ---- Quest reward arrows (t_c3fe7d1d) ---------------------------------------
--
-- The owner asked for the arrow on QUEST REWARD CHOICES ("Im not seeing the
-- upgrade arrow on quest rewards. That we would a great place for it. Will tell
-- the user what to pick reward wise."). This is a SECOND INPUT SURFACE for the
-- same comparator -- new verdict INPUT, not new verdict logic. Verdict.lua is
-- untouched and no bag-path line changes (AC-B, AC-G, constraint 1).
--
-- WHERE THE BUTTONS ARE (verified against the client's own source, NOT guessed;
-- AC-A step 1). This is a `vanilla`-family build (## Interface: 16001), so the
-- quest frame comes from the [Game] variant --
--   Blizzard_UIPanels_Game/Blizzard_UIPanels_Game.toc:
--     [Game]\QuestInfo.lua   [AllowLoadGameType vanilla, tbc]
--   => Blizzard_UIPanels_Game/Vanilla/QuestInfo.lua is the file that loads.
--   Mainline/QuestInfo.lua is the WRONG variant (different line numbers).
--   * The reward buttons are created LAZILY by QuestInfo_GetRewardButton
--     (Vanilla/QuestInfo.lua:380-388): the access path is
--     `rewardsFrame.RewardButtons[index]` -- a Lua table, not a fixed global
--     list, and the buttons do not exist until that function creates them.
--   * The rewards frame is SWAPPED at runtime: QuestInfoFrame.rewardsFrame is
--     set to QuestInfoRewardsFrame or MapQuestInfoRewardsFrame depending on
--     context (Vanilla/QuestInfo.lua:77-86). We read QuestInfoFrame.rewardsFrame
--     and never hardcode one frame (constraint 2).
--   * A reward button carries `.type` ("choice" | "reward"), `.objectType`
--     ("item" | "currency") and `.ID` (set by questItem:SetID(i),
--     Vanilla/QuestInfo.lua:560). The item LINK is GetQuestItemLink(type, id).
--     GetQuestItemInfo (also present) returns `name, texture, numItems,
--     quality, isUsable` -- with no itemID -- which is why the link API is the
--     read that yields a judgeable item here.
--
-- ELIGIBILITY (AC-C) fails CLOSED, exactly like the bag scan: only a definitive
-- `true` from C_PlayerInfo.CanUseItem may reach UPGRADE (Verdict.lua gate 3,
-- which armour/off-hand rows reach through Verdict.evaluate; the weapon rows
-- check it here the same way the bag walk does). An ineligible reward renders
-- NO mark -- a confident arrow on an item the player cannot use is worse than
-- none. "Binds when picked up" is NOT a blocker -- it is normal.
--
-- NAMESPACE ISOLATION (AC-D): every frame, texture and hook is OURS
-- (button.ChestAdvisorUpgradeMarker -- the addon's own namespace key) and every
-- Blizzard handler is COMPOSED with HookScript, never replaced with SetScript.
-- Blizzard's own OnShow/OnEnter/OnClick keep running.
--
-- LIFECYCLE (AC-E/F): the reward frame re-anchors on every open (an OnShow hook
-- and a hooksecurefunc on QuestInfo_ShowRewards/QuestInfo_Display schedule a
-- refresh), the markers are cleared on close (an OnHide hook plus the
-- QUEST_FINISHED event), and a re-render of the same quest clears then
-- re-anchors (the refresh begins with clearQuestMarkers). No marker is created
-- while the reward UI is hidden (the questRewardUIshown gate below).
--
-- The judgement glue MIRRORS the bag walk's per-row branch (the walk is inline
-- in ChestAdvisor.scan and this card forbids restructuring it). The COMPARATOR
-- itself is not duplicated: every verdict comes from Verdict.evaluate /
-- Verdict.weaponGate+compareDPS / Verdict.offHandGate -- the same frozen
-- Tier A/B/C functions the bag walk calls.
-- Shared by the quest surface (below) and the character-pane / vendor
-- walks. Kept at chunk scope so those later walks call them by name;
-- the quest block captures them as upvalues.
local QUEST_ARROW_SIZE = 18         -- bag-marker parity (§5b geometry)
--- The marker texture path, resolved at the point of use.
---
--- The host core publishes the base (SF.AssetPath) because a host that vendors
--- these files keeps the art under its own folder. This file reads it when it is
--- there and falls back to its own installed folder when it is not: in game
--- Constants.lua loads first, but the advisor suite loads Verdict + ChestAdvisor
--- alone, with no host core at all, and that case must not throw.
local function assetPath(name)
  local sf = rawget(_G, "StatForge")
  if type(sf) == "table" and type(sf.AssetPath) == "function" then
    return sf.AssetPath(name)
  end
  return "Interface\\AddOns\\Touchstone\\ChestAdvisor\\" .. tostring(name)
end
-- Resolved at each SetTexture call (SF.AssetPath), so a host that vendors these
-- files keeps the marker art under its own folder without editing this file.

-- Is this frame shown right now? nil / non-frame / a throwing IsShown all read
-- as "not shown" (a hidden panel must never draw).
local function frameIsShown(f)
	if type(f) ~= "table" or type(f.IsShown) ~= "function" then return false end
	local ok, shown = pcall(function() return f:IsShown() end)
	return ok and shown == true
end

-- Card t_379344b6 — the ONE word the pair pickers return instead of a pick.
-- Defined in the MAIN CHUNK, not inside the quest-scope block below: the bag
-- walk (ChestAdvisor.scan, defined later) and the quest walk both use it, and
-- a local declared inside the do-block below would be invisible to the bag
-- walk — it would compile to a global lookup (nil at runtime) and the fail
-- closed branch would die. Both pickers share this one word: no drift, and no
-- raw token or internal key name reaches the player.
-- The row's `reason` string is what both wear surfaces print verbatim (the
-- tooltip line and the /up log). The verdict stays UNKNOWN — the word map
-- already renders that token ("Can't judge", TOOLTIP_UI above), and the
-- comparator's four-token contract gains no fifth token (U2/b: the
-- vocabulary is closed).
local PAIR_UNREADABLE_REASON = "a fixed pick is not a verdict — the stats of neither item could be read"

-- Card t_379344b6: does NEITHER worn pair member yield a single stat through
-- the comparator's OWN read? `Verdict.statTable` IS the comparator's parser —
-- the text parse, or the client's own stat read explaining a line the text
-- parse cannot place — and it is the same read the row's final verdict decides
-- on. No second parser in this file: a second parser is the drift this
-- project keeps catching, and a divergent parser is a silent wrong answer.
--
-- A member the final comparison could actually read must NOT fail the pick
-- closed: the card's invariance is that whenever either side is readable the
-- pick keeps today's behaviour byte-for-byte (verdict and reason), and the
-- client's own stat read is a read the final comparison uses.
--
-- `false` is the only safe default when the helper does not exist (a
-- Verdict.lua that predates this card): the pick degrades to exactly today's
-- behaviour, the posture the gates beside take.
local function pairBothUnreadable(lines1, link1, lines2, link2)
	if not (Verdict and type(Verdict.statTable) == "function") then return false end
	-- Capture each read to its FIRST return (the stats table) before next():
	-- statTable returns (stats, note, ignored), and a bare call passed as
	-- next()'s argument hands the note through AS the key — "invalid key to
	-- 'next'" is how an unreadable member would otherwise raise instead of
	-- answering. Locals keep only the one value next() is owed.
	local t1 = Verdict.statTable(lines1, "worn", apiStatsOf(link1))
	if next(t1) ~= nil then return false end
	local t2 = Verdict.statTable(lines2, "worn", apiStatsOf(link2))
	return next(t2) == nil
end

-- The pair pickers' second probe: is this pair member's slot FILLED though
-- its link read answered nil? The worn tables hold only the slots the LINK
-- api answered for, so a missing link is ambiguous — the member is either
-- genuinely empty or filled while its read failed (a scan runs at zone-in,
-- before the inventory api can necessarily answer for every slot; the
-- Snake Hoop sighting, Dec 1 2026: both rings worn, one link missing, and
-- the pair read "no finger equipped"). GetInventoryItemID is the
-- disambiguator: an answering id means an item IS there and only its link
-- failed, so the picker must fail closed with the ONE word above, never
-- call the pair empty. A nil id — or a client without the probe — keeps
-- the pre-fix reading: the member is treated as empty and AC-C's free
-- upgrade stands. The probe is pcalled for the same reason the quest
-- reward read is: a client api must never be able to kill a walk.
local function pairSlotFilled(slot)
	if type(GetInventoryItemID) ~= "function" then return false end
	local ok, id = pcall(GetInventoryItemID, "player", slot)
	return ok and type(id) == "number"
end

-- Can THIS pair member be read — does it yield a single stat through the
-- comparator's own read (the same probe pairBothUnreadable makes, per
-- member)? The two-opponent fold below is entered only when BOTH members
-- read: a pair with exactly one readable member keeps the legacy
-- head-to-head pick byte-for-byte (the Dec 1 invariance pairBothUnreadable
-- states), and a pair with neither readable member has already failed
-- closed above. `false` is the only safe default when the reader does not
-- exist — the fold degrades to the legacy pick, the posture the gates
-- beside take.
local function pairMemberReadable(lines, link)
	if not (Verdict and type(Verdict.statTable) == "function") then return false end
	local t = Verdict.statTable(lines, "worn", apiStatsOf(link))
	return next(t) ~= nil
end

-- ════════════════════════════════════════════════════════════════════════
-- THE TWO-OPPONENT FOLD (Jeremy, Dec 5, 2026)
--
-- THE RULING. A candidate for a pair slot (a finger, a trinket) is judged
-- against BOTH worn members, not only against the member a head-to-head
-- between the two worn items names as "the weaker" — and the BETTER
-- verdict stands. The same fold judges a one-hander against the off-hand
-- weapon as well as the main hand, when the class can dual-wield and the
-- item can go in the off-hand. The head-to-head it replaces was decisive
-- in only 41.7% of pair scenarios on the shipped corpus; on every
-- indecisive one the pick silently defaulted to the FIRST member, so a
-- candidate could be refused against a ring it would have beaten the
-- other ring over (the friend's Topaz Ring, Dec 5: judged only against
-- the Bloodsport Band, never against the Archaeic Stone it trades
-- near-evenly with).
--
-- THE RANK. UPGRADE > TRADE_OFF > NOT_UPGRADE > UNKNOWN.
--
-- THE TIE-BREAK, in order (Jeremy's words: "the 'vs' line should answer
-- what I give up in the stat the verdict turns on"):
--   (1) the smaller loss in the DECIDING stat — the priced loss the
--       verdict names, carried on the detail as `decidingLoss` (see
--       Verdict.orderVerdict: a fence's own named loss where a fence
--       decided, else the first priced loss in the profile's tier
--       order). It applies only when BOTH judgements name the SAME
--       stat; a tie on different stats is not a tie this step can read.
--   (2) the smaller TOTAL pool-share loss — the summed (loss / pool)
--       over the pair as it arrived, carried as `lossShare`.
--   (3) the LOWER SLOT — Finger 1 before Finger 2, Trinket 1 before
--       Trinket 2, the main hand before the off hand. This fallback
--       exists so a perfect tie still has a named, stable answer; it
--       is also what the pre-fold pick did on every indecisive
--       head-to-head, so a true tie keeps today's opponent.
--
-- A judgement is a table { v, r, det, link, lines, slot }: the verdict,
-- its reason, its detail (nil where the comparator produced none — a
-- weapon answered on DPS alone), the worn member it was judged against,
-- that member's lines, and the member's slot (the third tie-break).
-- ════════════════════════════════════════════════════════════════════════
local PAIR_FOLD_RANK = { UPGRADE = 4, TRADE_OFF = 3, NOT_UPGRADE = 2, UNKNOWN = 1 }

-- The fold's second measure for one judgement: the detail's own
-- lossShare when the comparator carried one (every orderVerdict answer
-- does), else the same sum computed from the stat tables against the
-- verdicts' own pool derivation (Verdict.poolFromTotals over the
-- scan's totals) — the weapon channel's DPS answers carry no detail,
-- and their stat tables are the only loss read they have. 0 when
-- nothing can be read: two unreadable shares tie and fall through to
-- the lower slot, deterministically.
local function pairFoldLossShare(j, candLines, spec)
	if type(j.det) == "table" and type(j.det.lossShare) == "number" then
		return j.det.lossShare
	end
	if not (Verdict and type(Verdict.statTable) == "function"
		and type(Verdict.poolFromTotals) == "function") then
		return 0
	end
	-- The spec rides along so the fallback pool is the FLOORED pool —
	-- the same pool the verdicts themselves were measured against.
	local pool = Verdict.poolFromTotals(ChestAdvisor._totals(), spec)
	if type(pool) ~= "table" then return 0 end
	local cand = Verdict.statTable(candLines, "candidate", nil)
	local eq = Verdict.statTable(j.lines, "worn", nil)
	if type(cand) ~= "table" or type(eq) ~= "table" then return 0 end
	local sum = 0
	for w, ev in pairs(eq) do
		local e = tonumber(ev) or 0
		local c = tonumber(cand[w]) or 0
		local p = tonumber(pool[w])
		if e > c and p ~= nil and p > 0 then sum = sum + (e - c) / p end
	end
	return sum
end

-- Extract the authority margin(s) from one judgement's detail, when present.
-- Returns (primary, secondary) where larger margin = weaker worn opponent.
local function pairFoldAuthorityMargin(j)
	local det = type(j) == "table" and type(j.det) == "table" and j.det or nil
	if det == nil then return nil, nil end
	local ta = det.tankAuthority
	if type(ta) == "table" then
		local surv = type(ta.survival) == "table" and type(ta.survival.margin) == "number" and ta.survival.margin or nil
		local threat = type(ta.threat) == "table" and type(ta.threat.margin) == "number" and ta.threat.margin or nil
		if ta.posture == "threat-first" then
			return threat, surv
		end
		return surv, threat
	end
	for _, k in ipairs({ "healerAuthority", "casterAuthority", "physicalAuthority" }) do
		local auth = det[k]
		if type(auth) == "table" and type(auth.margin) == "number" then
			return auth.margin, nil
		end
	end
	return nil, nil
end

-- Keep the better of two judgements of ONE candidate against two worn
-- members. Returns (winner, loser). Pure: every input is an argument.
local function pairFoldJudgements(a, b, candLines, spec)
	local ra = PAIR_FOLD_RANK[a.v] or 0
	local rb = PAIR_FOLD_RANK[b.v] or 0
	if ra ~= rb then
		if ra > rb then return a, b end
		return b, a
	end
	-- (0) Authority margin tie-break (larger margin = weaker worn opponent).
	local ma, ma2 = pairFoldAuthorityMargin(a)
	local mb, mb2 = pairFoldAuthorityMargin(b)
	if type(ma) == "number" and type(mb) == "number" then
		if ma ~= mb then
			if ma > mb then return a, b end
			return b, a
		end
		if type(ma2) == "number" and type(mb2) == "number" and ma2 ~= mb2 then
			if ma2 > mb2 then return a, b end
			return b, a
		end
	end
	-- (1) The deciding-stat loss, when both judgements name the same one.
	local da = type(a.det) == "table" and a.det.decidingLoss or nil
	local db = type(b.det) == "table" and b.det.decidingLoss or nil
	if type(da) == "table" and type(db) == "table"
		and da.word ~= nil and da.word == db.word
		and type(da.loss) == "number" and type(db.loss) == "number"
		and da.loss ~= db.loss then
		if da.loss < db.loss then return a, b end
		return b, a
	end
	-- (2) The total pool-share loss.
	local sa = pairFoldLossShare(a, candLines, spec)
	local sb = pairFoldLossShare(b, candLines, spec)
	if sa ~= sb then
		if sa < sb then return a, b end
		return b, a
	end
	-- (3) The lower slot.
	if (a.slot or 0) <= (b.slot or 0) then return a, b end
	return b, a
end
ChestAdvisor._pairFoldJudgements = pairFoldJudgements

-- The losing judgement of a fold, as the row carries it: the fields the
-- Full tooltip detail renders the second judgement line from — its
-- verdict, the member it was judged against, and the same detail
-- scalars the winning judgement's own row fields carry. nil-safe: a
-- judgement with no detail (a DPS weapon answer) still records its
-- verdict, its reason and its opponent.
local function pairAltRecord(j)
	local det = type(j.det) == "table" and j.det or nil
	return {
		verdict = j.v,
		reason = j.r,
		wornLink = j.link,
		wornLines = j.lines,
		decidedBy = det and det.decidedBy or nil,
		-- (card t_f60a908b) The marker that tells the alt line this judgement
		-- was a PRICED Tank-authority answer: its reason is the authority
		-- clause, which the alt line must show beside the word. The healer
		-- marker (card t_eafe4127) is the same ride for a priced Healer-
		-- authority answer.
		tankAuthority = det and det.tankAuthority or nil,
		healerAuthority = det and det.healerAuthority or nil,
		-- (card t_57da37c2) The same ride for a priced Caster-authority answer:
		-- its reason is the caster clause plus the "(... not measured for
		-- casters)" tail, which the fold alt line must show beside the word.
		casterAuthority = det and det.casterAuthority or nil,
		-- (card t_7e97b703) The same ride for a priced Physical-authority
		-- answer: its reason is the physical clause plus the "(... not measured
		-- for physical DPS)" tail, which the fold alt line must show beside the
		-- word.
		physicalAuthority = det and det.physicalAuthority or nil,
		profile = det and det.profile or nil,
		tradeOffText = det and det.tradeOffText or nil,
		orderOutcome = det and det.orderOutcome or nil,
		caveat = det and det.caveat or nil,
		-- (Phase 2B) the losing judgement's own priced set-bonus crossing, if it
		-- judged one — nil otherwise.
		setBonus = det and det.setBonus or nil,
		-- About-even tie-break payload, if the losing judgement settled on a
		-- tie-broken about-even pair — nil otherwise.
		tieBreak = det and det.tieBreak or nil,
	}
end

-- The quest surface is its own scope. Lua 5.1 allows 200 locals in the
-- main chunk; this block used to spend dozens of them. What it defines
-- lives here and is published on ChestAdvisor for the walks that run
-- later (vendor, scan). Those walks receive the same function objects.
do
local function initQuestSurface()
local QUEST_MARKER_MAX = 8          -- a turn-in has a handful of rewards at most

-- ---- Vendor-value fallback: the gold coin (card t_8d653c12) -----------------
--
-- THE RULE (the card's rule, stated here so the code carries it too):
--
--     If and only if NO row in the current reward set is UPGRADE, place a coin
--     on the single highest sell-price CHOICE row.
--
-- WHY. The reward panel is the surface the player actually picks gear on, and on
-- the most common levelling case every reward is worse than what he wears — so
-- today the panel shows nothing and he hovers each option to compare by hand.
-- When nothing is an upgrade, the decision that remains is MONEY, and the answer
-- belongs where his eye already is.
--
-- ⚠ ELIGIBILITY DOES NOT MATTER FOR SELLING. An item this character CANNOT WEAR
-- can still be the most valuable thing on the panel, and it can still earn the
-- coin. This is deliberate and it is the rule a later reader is most likely to
-- "fix" wrongly: the coin is about GOLD, not about wearing the item. Do NOT
-- route the coin through the CanUseItem / Verdict gate — that would turn the
-- feature OFF for exactly the case it exists for (a panel of unusable, valuable
-- rewards). The arrow's fail-closed eligibility rule (AC-C above) applies to the
-- ARROW, not here.
--
-- VISUAL DISTINCTNESS (AC-A): a coin, never an arrow, never green. It is the
-- client's own money icon — a yellow disc — against the arrow's green marker.tga,
-- so the two cannot be confused at a glance. No new art (an explicit constraint).
--
-- NO AUTO-SELECT. It marks; the player clicks. Nothing here touches the button's
-- own scripts or the client's selection state.
--
-- TIES (the card asks which way): highest sell price wins; ties break by reward
-- index, LOWEST index first (the deterministic walk order below). A tie is
-- therefore resolved to the first-listed of the equally valuable choices.
local COIN_SIZE = 16                -- a touch smaller than the arrow, so the
                                    -- silhouette differs even at a glance
local COIN_TEXTURE = "Interface\\MoneyFrame\\UI-GoldIcon"
-- The coin texture, PROVEN present on this client by PRECEDENT, not assumption:
-- two installed addons draw it on this exact build —
--     AtlasLootClassic/Constants.lua   "Interface\\MoneyFrame\\UI-GoldIcon"
--     GearQuestForever/Data.lua        |TInterface\\MoneyFrame\\UI-GoldIcon:12:12:2:0|t
-- ⚠ Do NOT "verify" this path on the filesystem. Blizzard's stock textures live
-- inside MPQ archives, NOT in Interface/ on disk (only AddOns/ is enumerable),
-- so an os.path.exists()-style check here can only ever answer "missing" — a
-- green it cannot produce is not a check. The precedent above is the evidence.
-- (Our OWN textures are different: marker.tga sits under Interface/AddOns/... and
-- IS a real file, so filesystem checks are valid THERE. Know which side of the
-- MPQ boundary a path is on before choosing the check.)

local questMarkerPool = {}
local questMarkerNext = 0
local questActiveMarkers = {}       -- link -> true, this refresh's shown markers
local questHookedFrames = {}        -- frame -> true, OnShow/OnHide installed
local questHookedButtons = {}       -- button -> true, hover installed once
local questHookedShowRewards = false
local questHookedDisplay = false
local questRefreshGen = 0
local questRefreshed = 0            -- refreshes that ran with the UI shown (test/diag)
local questWalked = 0               -- reward buttons examined in the last refresh
local questUpgrades = 0             -- markers anchored in the last refresh
local questNoMark = 0               -- rows that produced no mark in the last refresh
local questCoinIndex = nil          -- reward index the coin was drawn on, or nil (test/diag)
local questCoinCandidates = 0       -- CHOICE rows that carried a numeric sellPrice (test/diag)


local function questRewardsFrame()
	-- Prefer the context-swapped field the client itself reads.
	local qif = rawget(_G, "QuestInfoFrame")
	if type(qif) == "table" and qif.rewardsFrame ~= nil then return qif.rewardsFrame end
	local a = rawget(_G, "QuestInfoRewardsFrame")
	if type(a) == "table" then return a end
	return nil
end

local function questRewardUIshown()
	if frameIsShown(questRewardsFrame()) then return true end
	if frameIsShown(rawget(_G, "MapQuestInfoRewardsFrame")) then return true end
	if frameIsShown(rawget(_G, "QuestFrameRewardPanel")) then return true end
	return false
end

-- Read every in-scope worn slot once, mirroring the bag walk's own pre-read.
local function readWornLinks()
	local wornLinks = {}
	if type(GetInventoryItemLink) ~= "function" then return wornLinks end
	local slots, seen = {}, {}
	for _, s in pairs(EQUIP_SLOTS) do
		if not seen[s] then slots[#slots + 1] = s; seen[s] = true end
	end
	for _, pair in pairs(PAIR_SLOTS) do
		for _, s in ipairs(pair) do
			if not seen[s] then slots[#slots + 1] = s; seen[s] = true end
		end
	end
	if not seen[16] then slots[#slots + 1] = 16; seen[16] = true end
	for _, s in ipairs(slots) do
		local link = GetInventoryItemLink("player", s)
		if link ~= nil then wornLinks[s] = link end
	end
	return wornLinks
end

-- The reward button's item link + equip token + id. nil if the cell carries no
-- item (a currency slot, an empty button, or a client that will not answer).
local function questRewardLink(button, index)
	if type(button) ~= "table" then return nil end
	local qtype = button.type
	if qtype ~= "choice" and qtype ~= "reward" then return nil end
	if button.objectType ~= nil and button.objectType ~= "item" then return nil end
	local idx = index
	if type(button.GetID) == "function" then
		local ok, v = pcall(button.GetID, button)
		if ok and type(v) == "number" and v > 0 then idx = v end
	end
	-- The CONTEXT BRANCH (card t_769aef9b, audit finding 5). Blizzard switches
	-- the link API on the frame's own context flag, not on which frame is up --
	--   Vanilla/QuestInfo.lua:1008-1011
	--     if ( QuestInfoFrame.questLog ) then GetQuestLogItemLink(self.type, self:GetID())
	--     else                               GetQuestItemLink(self.type, self:GetID())
	-- -- and every quest-log surface sets that flag:
	--     :933  QUEST_TEMPLATE_LOG          = { questLog = true, ... }
	--     :962  QUEST_TEMPLATE_MAP_DETAILS  = { questLog = true, ... }
	--     :980  QUEST_TEMPLATE_MAP_REWARDS  = { questLog = true, ... }
	-- The addon hooks the questLog=true frames (MapQuestInfoRewardsFrame) and
	-- used to read them with the dialog-context API -- the wrong family for the
	-- frame it was reading. This is the one read site; the branch picks the
	-- FUNCTION, it does not add a second read.
	--
	-- PROVENANCE of those line numbers: the reference extracts of 1.60.1.70009
	-- and 1.60.1.70205, which agree with each other exactly. The INSTALLED
	-- client is wowf / WoW: Forever 1.60.1.70245 (the Version row in .build.info;
	-- Wow.exe FileVersion agrees) -- one patch build NEWER than both extracts,
	-- and no extract of .70245 exists on this machine, so the LINE numbers are
	-- unverified against the build the maintainer plays while the
	-- BEHAVIOUR is not in question: four shipped addons on the installed build
	-- (ForeverGear/Quest.lua:60-79, GearQuestForever/Indicator.lua:1408-1413,
	-- AtlasBIStooltips' LibExtraTip, Auctionator) branch on exactly this flag
	-- and call exactly this API. /up diag's `reward context` field (AC-F) is
	-- what confirms the branch on the live client.
	--
	-- FAIL CLOSED, and this is the part that matters (AC-C). Whatever the
	-- selected API answers is the answer: nil / a throw / an empty string means
	-- the row gets NO mark. There is deliberately NO fallback to the other
	-- context's API. A link read from the wrong context can be a STALE link --
	-- an arrow on the wrong item -- which is the exact failure this fix exists
	-- to make impossible. A missing mark is acceptable; a wrong mark is not.
	--
	-- Each API is nil-guarded AND pcalled independently, so a client shipping
	-- only one of them resolves to that one or to nil, and never throws (AC-D).
	local qif = rawget(_G, "QuestInfoFrame")
	local inQuestLog = type(qif) == "table" and qif.questLog and true or false
	local readQuestRewardLink
	if inQuestLog then
		if type(GetQuestLogItemLink) ~= "function" then return nil end
		readQuestRewardLink = GetQuestLogItemLink
	else
		if type(GetQuestItemLink) ~= "function" then return nil end
		readQuestRewardLink = GetQuestItemLink
	end
	local ok, link = pcall(readQuestRewardLink, qtype, idx)
	if not ok or type(link) ~= "string" or link == "" then return nil end
	local id = itemIDOf(link)
	if type(id) ~= "number" then return nil end
	return link, equipLocation(id), id
end

-- The row's worn opponent, mirroring the bag walk's pick: for a pair slot, the
-- WEAKER worn member (via the same spec'd comparator); otherwise the row's own
-- worn slot. nil means an empty slot (a legitimate fill).
-- Card t_379344b6: a pair whose TWO members are both unreadable has no weaker
-- member to name — the second return says so, and the caller answers UNKNOWN
-- with the ONE word above instead of picking member 1 (a fixed pick is not
-- a verdict). A member whose LINK is missing but whose slot the ID probe
-- shows filled is the same failure one step earlier (the pair is not
-- empty, so "no <word> equipped" would be false): the second return
-- carries the ONE word for it too.
local function questWornLink(loc, invSlot, wornLinks, spec)
	local pair = PAIR_SLOTS[loc]
	if not pair then return wornLinks[invSlot] end
	local l1, l2 = wornLinks[pair[1]], wornLinks[pair[2]]
	if not l1 or not l2 then
		if (not l1 and pairSlotFilled(pair[1])) or (not l2 and pairSlotFilled(pair[2])) then
			return nil, PAIR_UNREADABLE_REASON
		end
		return nil
	end
	if pairBothUnreadable(itemLines(l1), l1, itemLines(l2), l2) then
		return nil, PAIR_UNREADABLE_REASON
	end
	if pairMemberReadable(itemLines(l1), l1)
		and pairMemberReadable(itemLines(l2), l2) then
		-- THE TWO-OPPONENT FOLD (Jeremy, Dec 5, 2026): both members can
		-- be read, so the reward is judged against EACH of them in the
		-- caller's armour branch and the better verdict stands — the
		-- head-to-head pick below would name only one opponent. The
		-- member-1 link returned here is provisional; the third return
		-- carries the pair the branch folds over. A pair with exactly
		-- one readable member never reaches here: it keeps the legacy
		-- pick below, byte-for-byte (the Dec 1 invariance).
		return l1, nil, { link1 = l1, link2 = l2, slot1 = pair[1], slot2 = pair[2] }
	end
	local v12 = Verdict.evaluate(
		{ canUse = true, line = itemLines(l1) },
		{ line = itemLines(l2) },
		spec,
		nil,
		nil,
		(ChestAdvisor._totals())
	)
	return (v12 == "UPGRADE") and l2 or l1
end

-- Card t_562a6e80 — the WORN side a two-hander is judged against when it
-- displaces the off-hand (the W0 shape): the COMBINED stat content of the
-- equipped main hand + off hand, not either alone.
--
-- The player is swapping the pair for one two-hander, so the opponent is what
-- the pair currently contributes together. `parseSide` already ACCUMULATES
-- repeated stat lines on one side (the t_ea70928d additive fold), so
-- concatenating the two line lists is exactly the combined weighted score of
-- main hand + off hand through the SAME entry point (compareWeapon), the SAME
-- weight tables, the SAME threshold and the SAME reason vocabulary the live
-- path otherwise uses.
--
-- FAIL-CLOSED (the card's AC-B, the same rule PR #31 case 5 pins): a FILLED
-- half whose lines could not be read is UNKNOWN with a reason -- never a
-- silent one-sided pass over the other half. An EMPTY half (not equipped) is
-- a legitimate absence and simply contributes nothing. A FILLED half that DID
-- read but carries a line the parser cannot place fails closed through the
-- comparator's own gate 8 ("cannot classify: <line>"), unchanged.
--
-- ROUND 2 (the gate's defect on the live surface): the DPS TERM of the pair.
-- Round 1 left the DPS number to the concatenated raw list and to the
-- comparator's first-line-per-side read. With TWO WEAPONS on the worn side
-- that read keeps the MAIN HAND's DPS and silently drops the off-hand
-- weapon's, so a two-hander that BEATS the main hand alone but LOSES to the
-- pair still read "more weapon damage per second (22.50 vs 11.00)" — the
-- one-sided pass AC-B exists to prevent, on the shape the card calls out by
-- name — and the reason printed a number the verdict did not use. The seam
-- now owns the DPS term, with the comparator's OWN readers (no second parser
-- — this file's standing rule):
--   * a FILLED main hand is a weapon slot, and a FILLED off hand whose token
--     is the off-hand weapon class is a weapon too;
--   * each such WEAPON half must carry a readable comparable DPS (the
--     client-printed parenthesised DPS, else (min+max)/2 per speed — the ONE
--     fallback weaponDPS already owns; no new vocabulary, no new constant);
--   * a FILLED off hand the client PROVES is not a weapon (its own off-hand
--     shield / holdable classes) contributes zero DPS — t_16448f75's pinned
--     sword + shield arm ("the combined side carries the sword's 7.5 dps")
--     is exactly this rule;
--   * an off-hand token the client does not classify is NOT cleared: the
--     safe direction is "I cannot prove it contributes nothing."
-- When every filled half is cleared and at least one weapon half read, the
-- combined side carries ONE parenthesised DPS line: the PAIR's comparable
-- DPS, the sum of the readable weapon halves. That one number is what
-- weaponNumbers' first-line read picks up (two raw DPS lines would never
-- pick up the sum — that was the defect) and what the reason prints
-- ("22.50 vs 26.00", not "22.50 vs 11.00"). When a filled weapon half did
-- not read, NO dps line is injected — never a partial sum — and the
-- comparison settles the way an unreadable weapon already settles: the
-- comparator's own fail-close ("cannot read the worn weapon's damage-per-
-- second") on a DPS-led row, and the stat-decided verdicts on a stat-led row
-- are untouched, because a missing DPS line only costs the tie-break, never
-- a stat that decided. The halves' damage-range / speed / DPS chrome is
-- dropped with the comparator's OWN chrome test (Verdict.weaponStatLines —
-- the only authoriser for dropping such lines before the stat parse, and
-- TOTAL on exactly these shapes) so a dropped half's lone numbers cannot
-- leak back in through the raw-list read; the STATS of both halves stay,
-- additive, exactly as round 1.
--
-- A Verdict.lua that predates the round-2 readers degrades to the round-1
-- seam (the plain concatenation for the comparator's own read), guarded
-- like the gates beside it.
--
-- SET-ASIDE (card t_2fc01686, item 1): the off hand the client PROVES is a
-- non-weapon (its own shield / holdable off-hand classes — never the off-
-- hand weapon class) carries armor and block. Those are SHIELD stats, never
-- weapon stats, and the era's weight tables price armor (the caster tables
-- bridge it at 0.2), so a 1200-Armor shield swamps a strictly better
-- staff's Intellect and the row reads "worse on Armor" — a shield's
-- protection deciding a weapon swap (the reviewer repro). The player IS
-- about to lose that armor, so exclusion without naming would hide a real
-- cost: the addon's own fail-close rule says a missing read is not a zero,
-- never the reverse — and silence about the cost the comparison made was
-- the reported failure. So the off hand's Armor and Block lines are set
-- aside BEFORE the combined side is built (dropped from the scored lines)
-- and the reason carries a note naming the exact set-aside lines (the
-- client's own text) and the fact the swap drops them — the cost stays on
-- the face of the verdict, and the tooltip's own comparison line shows the
-- delta alongside. Only lines whose ENTIRE read is Armor/Block are set
-- aside (one stat per tooltip line, the client's shape; a hypothetical
-- mixed line stays whole — dropping its other stats would be a bigger
-- fabrication than scoring the armor). The main-hand half is untouched
-- (its armor/block is not the shield identity this card rules on), and an
-- unclassified off-hand token is untouched (not proven a shield).
--
-- OFF-HAND FACTOR (card t_2fc01686, item 3): a DUAL-WIELD pair's comparable
-- DPS prices the off-hand weapon's damage at 50% — the era's off-hand
-- damage rule. Round 2 summed the readable weapon halves at FULL rate, and
-- the reason's bare pair number gave the player no way to know what the
-- off hand was counted as, so the factor is one named constant beside the
-- readers it feeds, and the reason carries the same fact in player words
-- (the note) — "Upgrade (30.00 vs 18.50)" is not a mystery number. A
-- proven non-weapon off half still contributes its zero exactly as round 2
-- ruled (t_16448f75's "15.00 vs 7.50" sword + shield arm is untouched).
--
-- SEAM (#34, t_795eee9e — the extended hybrid stat reader; NOT implemented
-- here, per the card's seam instruction: name it, document the application
-- site, do not build it). This function — `twoHandCombinedWorn`, published
-- as `ChestAdvisor._twoHandCombinedWorn` — hands the COMBINED side to the
-- comparator as a plain list of raw lines. #34's new vocabulary (HIT,
-- CRIT, and the rest of the 18-word reader) enters any comparison through
-- the comparator's OWN stat parse inside Verdict.compareWeapon / Verdict.
-- evaluate; #34's unverified-key fail-close (its gates 5a/8a) applies to
-- the combined side's lines there, candidate side included. The CALL
-- SITES are the application place, not this line list: the two shipped
-- calls of Verdict.compareWeapon in this file (the quest-reward judgement
-- just below, and the bag-walk scan further down) are where #34's
-- correction lands when it ships.
local OFFHAND_DPS_FACTOR = 0.5
local function twoHandCombinedWorn(mainFilled, mainLines, offFilled, offLines, offToken)
	local function readable(t)
		return type(t) == "table" and #t > 0
	end
	if mainFilled and not readable(mainLines) then
		return nil, "UNKNOWN",
			"not judged: the equipped main-hand item's stats could not be read"
	end
	if offFilled and not readable(offLines) then
		return nil, "UNKNOWN",
			"not judged: the equipped off-hand item's stats could not be read"
	end
	local function both()
		local out = {}
		for _, l in ipairs(mainLines or {}) do out[#out + 1] = l end
		for _, l in ipairs(offLines or {}) do out[#out + 1] = l end
		return out
	end
	if type(Verdict.weaponNumbers) == "function"
		and type(Verdict.weaponDPS) == "function"
		and type(Verdict.weaponStatLines) == "function"
		and type(Verdict.OFF_HAND_TOKENS) == "table" then
		-- The comparable DPS of one half, through the comparator's own read:
		-- the printed parenthesised DPS, or its (min+max)/2-per-speed
		-- fallback. nil = the half carries no readable DPS.
		local function halfDps(lines)
			local nums = Verdict.weaponNumbers(lines)
			if nums == nil then return nil end
			return Verdict.weaponDPS(nums)
		end
		-- A FILLED main hand sits in the weapon slot: a weapon half.
		local mainDps = mainFilled and halfDps(mainLines) or nil
		local mainClear = (not mainFilled) or type(mainDps) == "number"
		local offDps = nil
		local offClear
		if not offFilled then
			offClear = true
		elseif offToken == "INVTYPE_WEAPONOFFHAND" or offToken == "INVTYPE_WEAPON" then
			-- The off-hand classes that deal weapon damage. WEAPONOFFHAND
			-- is the client's own off-hand weapon class (Verdict.
			-- WEAPON_TOKENS deliberately excludes it: Tier B owns slot
			-- 17). INVTYPE_WEAPON is the generic one-hander token, and
			-- the item the caller hands us is BY CONSTRUCTION the one
			-- worn in slot 17 — the token is positional and the slot
			-- resolves it (offHandGate's G6 rules the same fact: a
			-- one-hander worn in the off hand is a WEAPON). Until this
			-- arm named it, a generic one-hander in the off hand was
			-- "not classified", the pair sum was never injected, and a
			-- 1.0-dps Fishing Pole read UPGRADE over a dual-wield pair
			-- (the friend's verdict, Dec 1 2026).
			offDps = halfDps(offLines)
			offClear = type(offDps) == "number"
		elseif type(offToken) == "string" and offToken ~= ""
			and Verdict.OFF_HAND_TOKENS[offToken] == true then
			-- Proven non-weapon off hand (the client's own shield / holdable
			-- classes): a legitimate zero, not a missing read.
			offClear = true
		else
			-- Not classified by the client's own off-hand classes: not
			-- cleared, so no sum may rest on "it contributes nothing."
			offClear = false
		end
		-- SET-ASIDE (item 1): the off half's Armor / Block, proven a
		-- non-weapon off hand — judged line by line with the comparator's
		-- OWN per-line read (Verdict.statTable; no second parser, this
		-- file's standing rule).
		local setAside = {}
		local offKept
		if offFilled and offToken ~= "INVTYPE_WEAPONOFFHAND"
			and type(Verdict.OFF_HAND_TOKENS) == "table"
			and Verdict.OFF_HAND_TOKENS[offToken] == true
			and type(Verdict.statTable) == "function" then
			local kept = {}
			local asideAny = false
			for _, l in ipairs(offLines or {}) do
				local aside = false
				if type(l) == "string" then
					local st = Verdict.statTable({ l }, "worn")
					if type(st) == "table" then
						-- ALL of the line's stat words are Armor / Block
						-- (an empty read is not one of them).
						local allArmorBlock = next(st) ~= nil
						for word in pairs(st) do
							if word ~= "Armor" and word ~= "Block" then
								allArmorBlock = false
								break
							end
						end
						aside = allArmorBlock
					end
				end
				if aside then
					asideAny = true
					setAside[#setAside + 1] = l
				else
					kept[#kept + 1] = l
				end
			end
			if asideAny then
				offKept = kept
			end
		end
		offKept = offKept or offLines
		local combined
		if type(Verdict.weaponStatLines) == "function" then
			local input = {}
			for _, l in ipairs(mainLines or {}) do input[#input + 1] = l end
			-- The off half's NAME line (its first) is dropped: the
			-- comparator reads a side's name from position 1 only, so a
			-- second name mid-list is not a name to it — the reader
			-- filed it as an ignored line and W0 rows disclosed
			-- "(partial read: '<off-hand name>' ignored)", which reads
			-- as if the off hand had been skipped when its stats were
			-- counted all along (the friend's row, Dec 1 2026). The
			-- row's opponent stays named by the main hand's link.
			for i, l in ipairs(offKept or {}) do
				if i > 1 then input[#input + 1] = l end
			end
			combined = Verdict.weaponStatLines(input)
		else
			combined = both()
		end
		local pairInjected = false
		if mainClear and offClear
			and (type(mainDps) == "number" or type(offDps) == "number") then
			-- The PARENS are the shape: parseWeaponLine takes the DPS
			-- from the client's own "(N damage per second)" line, so the
			-- injected one must wear them or the comparator reads nothing.
			-- The off-hand WEAPON half is priced at the era's 50% damage
			-- factor (item 3); a proven non-weapon half contributes its
			-- legitimate zero, unchanged from round 2.
			local pairDps = (mainDps or 0)
				+ (type(offDps) == "number" and offDps * OFFHAND_DPS_FACTOR or 0)
			combined[#combined + 1] = ("(%.2f damage per second)"):format(pairDps)
			pairInjected = true
		end
		-- The reason notes — factual, on the face of the verdict, so the
		-- numbers a player reads are never unexplained. The set-aside note
		-- names the exact lines (the client's own text) the comparison left
		-- out and the swap drops; the factor note names the 50% the pair's
		-- number assumed.
		local notes = {}
		if #setAside > 0 then
			local joined = setAside[1]
			for i = 2, #setAside do joined = joined .. " and " .. setAside[i] end
			if #setAside == 1 then
				notes[#notes + 1] = ("(the off-hand's %s is set aside from this comparison — you lose it on the swap)"):format(joined)
			else
				notes[#notes + 1] = ("(the off-hand's %s are set aside from this comparison — you lose them on the swap)"):format(joined)
			end
		end
		if pairInjected and (offToken == "INVTYPE_WEAPONOFFHAND"
			or offToken == "INVTYPE_WEAPON")
			and type(offDps) == "number" then
			notes[#notes + 1] = "(the off-hand weapon's damage is counted at 50%)"
		end
		-- Success shape: (side, nil, nil, notes, w0Meta). The CALLER reads the second
		-- return as the failure flag (`if failV ~= nil`) — a non-nil value
		-- THERE means failure, so the success path must carry nils in
		-- positions two and three, exactly as the failure shape's first
		-- return does. The notes list rides in the fourth slot; optional
		-- shield set-aside metadata rides in the fifth slot for INVTYPE_SHIELD only.
		local w0Meta = nil
		if offFilled and offToken == "INVTYPE_SHIELD" and #setAside > 0 then
			local asideCopy = {}
			for i = 1, #setAside do asideCopy[i] = setAside[i] end
			w0Meta = { shieldSetAside = true, setAsideLines = asideCopy }
		end
		return combined, nil, nil, notes, w0Meta
	end
	-- A Verdict.lua that predates the round-2 readers: the round-1 seam,
	-- byte-for-byte (plain concatenation for the comparator's own read).
	return both(), nil
end

-- Published on ChestAdvisor for the bag-walk scan (ChestAdvisor.scan), which
-- runs OUTSIDE this quest-scope `do` block. The block's own header comment
-- (above) is the standing rule: locals defined here are published on the
-- table for the walks that run later (vendor, scan). The quest-reward path,
-- inside this same scope, calls twoHandCombinedWorn directly as a local.
ChestAdvisor._twoHandCombinedWorn = twoHandCombinedWorn

-- The verdict kind for an off-hand gate decline (Jeremy, Dec 5, 2026).
-- G0 — the equipped two-hander closes the off-hand slot — is its own
-- kind, BLOCKED: nothing failed to read, the slot is simply closed,
-- and "Can't judge" must stay the word for a genuinely missing
-- reading. Every other decline (G1–G6) keeps UNKNOWN. The comparison
-- is against the engine's own published constant (Verdict.REASON.G0),
-- never a copied string, so a reworded gate cannot silently unmap it.
local function offHandGateVerdict(decline)
	if decline ~= nil and Verdict and type(Verdict.REASON) == "table"
		and decline == Verdict.REASON.G0 then
		return "BLOCKED"
	end
	return "UNKNOWN"
end
-- Published for the bag walk, which runs in a later scope (the standing
-- rule above: locals here are published on the table for the walks).
ChestAdvisor._offHandGateVerdict = offHandGateVerdict

-- The judgement: the SAME comparator the bag walk uses, on a reward candidate.
-- Returns verdict, reason, row. Branch order matches the bag walk exactly:
-- weapon -> off-hand decline -> unresolved role/order -> armour evaluate.
--
-- The third value (card t_ed71a583) is the TOOLTIP row for this reward, built
-- from the SAME reads the verdict was decided on — the candidate's own raw
-- lines, the worn opponent it lost/won against, and its link. The tooltip
-- surface prints read numbers only, so handing it the very tables the comparator
-- parsed is what keeps the printed arithmetic and the verdict from disagreeing.
local function judgeQuestReward(link, loc, id, spec, wornLinks, offHandSpec, mainHandLoc, wornOffLoc)
	local invSlot = wornSlotFor(loc)
	local row = { link = link }
	local function done(v, reason, weighted)
		row.verdict = v
		row.reason = reason
		-- Card t_3a744b4a: the number and the profile the verdict came from,
		-- so the reward-panel tooltip can quote both. nil when the outcome did
		-- not come from the weights (a decline, an unresolved profile).
		if type(weighted) == "table" then
			row.weighted = weighted.total
			row.profile = weighted.profile
			row.decidedBy = weighted.decidedBy
			-- The headline's display label (v0.3.65-beta): the same
			-- ride as the bag row's, so the reward tooltip's headline
			-- renders it too; decidedBy stays bare.
			row.decidedByLabel = weighted.decidedByLabel
			row.orderOutcome = weighted.orderOutcome
			row.caveat = weighted.caveat
			row.tradeOffText = weighted.tradeOffText
			row.shieldGiveUp = weighted.shieldGiveUp
			-- Card t_c4911603: nil on every ordinary outcome; the signed
			-- ranked deltas when the tiebreaker decided, so the line can say
			-- "tiebreaker (...)" instead of "weighted 0".
			row.tiebreak = weighted.tiebreak
			-- Card t_58762500: the same ride as the bag row's — a reward pair
			-- the model answered says the model's word on this surface too,
			-- instead of the weighted headline the bag row no longer prints.
			row.arbitration = weighted.arbitration
			-- The pool floor's attribution rides the same way, so the
			-- reward tooltip's detail line can name a deciding floor.
			row.poolFloor = weighted.poolFloor
			-- (Phase 2B) the priced set-bonus crossing (see the bag row's note).
			row.setBonus = weighted.setBonus
			-- About-even tie-break payload (computed once in Verdict, read-only in UI).
			row.tieBreak = (type(weighted.tieBreak) == "table") and weighted.tieBreak or nil
		end
		return v, reason, row
	end
	if not invSlot then
		return done("UNKNOWN", "out of scope: this reward is not a slot the advisor judges")
	end
	local wornLink, pairDecline, pairFold = questWornLink(loc, invSlot, wornLinks, spec)
	if pairDecline ~= nil then
		-- Card t_379344b6: neither worn member's stats could be read, so there
		-- is no opponent for this reward to beat — fail closed with the ONE
		-- word the bag picker shares. No fixed member is named (row.wornLink
		-- stays unset), because a fixed pick is not a verdict.
		return done("UNKNOWN", pairDecline)
	end
	row.wornLink = wornLink
	local isWeaponRow = Verdict
		and type(Verdict.WEAPON_TOKENS) == "table"
		and Verdict.WEAPON_TOKENS[loc] == true
	-- Card t_1677cd39, the quest surface: the SAME routing the bag walk makes, so
	-- one decision reaches both surfaces (Slice 1's rule). A rogue's off-hand
	-- weapon reward is judged on the weapon comparator against the worn off-hand
	-- weapon instead of being refused as "out of scope for this spec".
	local isOffHandWeaponRow = false
	if not isWeaponRow and type(loc) == "string"
		and type(Verdict.OFF_HAND_WEAPON_TOKENS) == "table"
		and Verdict.OFF_HAND_WEAPON_TOKENS[loc] == true
		and type(Verdict.offHandHoldsWeapon) == "function" then
		isOffHandWeaponRow = Verdict.offHandHoldsWeapon(offHandSpec)
	end
	if isOffHandWeaponRow then isWeaponRow = true end

	if isWeaponRow then
		-- The off-hand gate still owns the STRUCTURAL questions about slot 17
		-- (G0: a two-hander in the main hand closes it), and they outrank the
		-- judgement — same order as the bag walk.
		if isOffHandWeaponRow and type(Verdict.offHandGate) == "function" then
			local ohDecline = Verdict.offHandGate(loc, wornOffLoc, mainHandLoc, offHandSpec)
			if ohDecline ~= nil then return done(offHandGateVerdict(ohDecline), ohDecline) end
		end
		-- Tier C path. Card t_119d120c: the reader is the ONE item reader —
		-- weapons were simply its first callers.
		local candLines = itemLines(link)
		local wornLinesR = wornLink and itemLines(wornLink) or nil
		row.lines, row.chestWornLines = candLines, wornLinesR
		local wornSlotFilled = wornLink ~= nil
		local wdecline = nil
		-- t_2fc01686: any reason notes the combined side carries (the
		-- set-aside shield stats / the 50% pair factor) are appended to
		-- this row's verdict reason below, so the face of the verdict
		-- explains its own arithmetic. nil unless the W0 combined shape
		-- was this judgement.
		local w0Notes = nil
		local w0Meta = nil
		if type(Verdict.weaponGate) == "function" then
			wdecline = Verdict.weaponGate(loc, wornOffLoc, offHandSpec)
		end
		if wdecline ~= nil then
			if wdecline ~= Verdict.REASON.W0 then
				return done("UNKNOWN", wdecline)
			end
			-- Card t_562a6e80: the W0 shape (two-hander + occupied off-hand) is
			-- judged against the COMBINED main-hand + off-hand side -- the
			-- production shape PR #31 proved at the comparator -- instead of a
			-- flat UNKNOWN. An unreadable equipped half still fails closed
			-- (AC-B); W1 and every other decline are untouched.
			local ohLink = wornLinks[17]
			local ohLines = ohLink and itemLines(ohLink) or nil
			-- Round 2: `wornOffLoc` is the off hand's equip token (the same
			-- read weaponGate consumed for the W0/W1 decision above) — the
			-- seam classifies the off half by it, the only place a shield is
			-- proven a non-weapon and an off-hand weapon a DPS contributor.
			local side, failV, failR, notes, meta = twoHandCombinedWorn(
				wornLink ~= nil, wornLinesR, true, ohLines, wornOffLoc)
			if failV ~= nil then return done(failV, failR) end
			wornLinesR = side
			wornSlotFilled = true
			row.chestWornLines = side
			w0Notes = notes
			w0Meta = meta
		end
		local canUseV = canUse(id)
		if canUseV ~= true then
			if canUseV == false then
				-- Card t_da461166: `false` is the client's DECISION, not an
				-- absence of information, so this row carries the SHARED
				-- cannot-equip family — the requirement the item's own lines
				-- ground (level against the player's level, a Classes list that
				-- excludes this class, a material above the best this class can
				-- wear at this level), otherwise the generic sentence. Same
				-- phraser as the armour gate (Verdict.cannotEquipReason); this
				-- path owns no second wording. The two arms below are the
				-- refusals and keep their sentences byte for byte.
				local ceReason = Verdict.cannotEquipReason(candLines, spec)
				-- The level member of the family is Blocked, not Can't
				-- judge (Jeremy, Dec 5, 2026) — the same promotion the
				-- armour gate makes inside Verdict.evaluate. Guarded like
				-- the compareWeapon read below: a Verdict.lua that
				-- predates the helper keeps the UNKNOWN it always had.
				if type(Verdict.cannotEquipLevel) == "function"
					and Verdict.cannotEquipLevel(candLines, spec) ~= nil then
					return done("BLOCKED", ceReason)
				end
				return done("UNKNOWN", ceReason)
			elseif safeIsSecret(canUseV) then
				return done("UNKNOWN", "the client returned the secret-value sentinel")
			end
			return done("UNKNOWN", "the client could not classify this weapon")
		end
		-- Card t_16448f75: the verdict is ROLE-AWARE — a caster's weapon is
		-- judged on its STATS, a melee weapon on its DPS. ONE entry point,
		-- shared with the bag walk's weapon branch, so the two surfaces cannot
		-- drift. Guarded like the gates beside it: a Verdict.lua that predates
		-- this card has no compareWeapon and degrades to exactly today's DPS
		-- comparator.
		local v, reason, arbDet
		if type(Verdict.compareWeapon) == "function" then
			local api = apiBySideOf(id, wornLink and itemIDOf(wornLink) or nil)
			-- Card t_1677cd39: the same off-hand context the bag walk passes.
			local wctx = nil
			if isOffHandWeaponRow then
				wctx = { offHand = true }
			elseif w0Meta ~= nil and w0Meta.shieldSetAside == true then
				wctx = {
					candLoc = loc,
					shieldSetAside = true,
					setAsideLines = w0Meta.setAsideLines,
				}
			elseif w0Notes == nil
				and type(Verdict.offHandHoldsWeapon) == "function"
				and Verdict.offHandHoldsWeapon(offHandSpec) then
				local ohLink = wornLinks[17]
				wctx = { offFilled = ohLink ~= nil,
				         offLines = ohLink and itemLines(ohLink) or nil }
			end
			-- Card t_2b9c5ad7 (rebase of t_1677cd39 onto the fail-open merge):
			-- BOTH sides of this hunk are kept. t_195a0e07 wrapped this call in
			-- _memoVerdict; t_1677cd39 gave it the off-hand context. The wctx is
			-- computed OUTSIDE the closure and is passed both to the comparator
			-- and into the cache key, so a memo hit can never answer a different
			-- off-hand context with this one's verdict.
			local jk = ChestAdvisor._judgeKey("questweapon", link, wornLink, loc, spec, candLines, wornLinesR, canUseV, wctx)
			v, reason, arbDet = ChestAdvisor._memoVerdict(
				jk,
				function()
					return Verdict.compareWeapon(candLines, wornLinesR, wornSlotFilled,
						spec, canUseV, api, wctx, (ChestAdvisor._totals()))
				end)
			if type(ChestAdvisor._rowJudgeKey) == "table" then ChestAdvisor._rowJudgeKey[row] = jk end
		else
			local jk = ChestAdvisor._judgeKey("questweapondps", link, wornLink, loc, spec, candLines, wornLinesR, canUseV)
			v, reason = ChestAdvisor._memoVerdict(
				jk,
				function()
					return Verdict.compareDPS(Verdict.weaponNumbers(candLines),
							wornLink and Verdict.weaponNumbers(wornLinesR) or nil, wornSlotFilled,
							spec)
				end)
			if type(ChestAdvisor._rowJudgeKey) == "table" then ChestAdvisor._rowJudgeKey[row] = jk end
		end
		if type(reason) == "string" and w0Notes ~= nil
			and not (type(arbDet) == "table" and arbDet.shieldGiveUp ~= nil) then
			for _, n in ipairs(w0Notes) do
				reason = reason .. " " .. n
			end
		end
		return done(v, reason, arbDet)
	end

	local offHandDecline = nil
	if Verdict and type(Verdict.offHandGate) == "function" then
		offHandDecline = Verdict.offHandGate(loc, wornOffLoc, mainHandLoc, offHandSpec)
	end
	if offHandDecline ~= nil then return done(offHandGateVerdict(offHandDecline), offHandDecline) end

	local order = spec and spec.order
	if order == nil then
		local roleLabel = spec and spec.role
		if roleLabel == nil or roleLabel == "class" then
			return done("UNKNOWN", "no role resolved for this class (the client spec read gave no usable role); run /up role <melee|spell>")
		end
		return done("UNKNOWN", "no stat order resolved for this character")
	end

	local canUseV = canUse(id)
	-- Card t_119d120c: the ONE item reader. A quest reward is judged on the
	-- client's structured read of the ITEM, so the quest-giver's own wardrobe
	-- chrome (and any other addon's annotation on that surface) is not an input.
	local lines = itemLines(link)
	local wornLines = wornLink and itemLines(wornLink) or nil
	row.lines, row.chestWornLines = lines, wornLines
	-- Card t_548f0341 (Defect 2): the client's own stat read, for the two
	-- sides, so a line the text parser cannot place is explained instead of
	-- silencing the row. nil (API absent / returned nothing / raised) leaves
	-- the parse byte-identical.
	--
	-- Card t_b7a9e7a5: the SAME table is stored on the row. A quest reward row
	-- carries no item ID (unlike a bag row), so the tooltip surface cannot
	-- re-derive this read from the row — and without it the disclosure would
	-- re-parse the candidate with NO API, disagreeing with the verdict it is
	-- meant to describe. Storing the exact table the verdict was decided on is
	-- the same discipline describeUpgrade already follows for its arithmetic.
	--
	-- Deliberately NOT done for bag rows: those rows are persisted into
	-- SavedVariables (ChestAdvisorDB.diag.rows; diagHistory keeps headers
	-- only — card t_6696b35a stopped saving the row tables a second time),
	-- so adding a duplicate stat table to each one would grow the player's
	-- saved data for information the bag path can already re-derive from
	-- row.id. A bag row needs no such key; this one does.
	-- THE TWO-OPPONENT FOLD, quest surface (Jeremy, Dec 5, 2026): the
	-- picker reported a pair whose BOTH members read, so the reward is
	-- judged against EACH member — through the very memo keys this
	-- branch would use for either member alone, so the fold and a
	-- single-member scan can never disagree about a judgement — and the
	-- better verdict stands (pairFoldJudgements: rank, then the
	-- deciding-stat loss, then the total pool-share loss, then the
	-- lower slot). The losing judgement rides the row as pairAlt, so
	-- the Full tooltip detail can show both judgements, one line each.
	if pairFold ~= nil then
		local function judgeMember(mlink)
			local mlines = itemLines(mlink)
			local mapi = apiBySideOf(id, itemIDOf(mlink))
			local mjk = ChestAdvisor._judgeKey("quest", link, mlink, loc, spec, lines, mlines, canUseV)
			local mv, mr, mdet = ChestAdvisor._memoVerdict(
				mjk,
				function()
					return Verdict.evaluate(
						{ canUse = canUseV, line = lines },
						{ line = mlines },
						spec,
						mapi,
						slotWord(invSlot, loc),
						(ChestAdvisor._totals())
					)
				end)
			return mv, mr, mdet, mlines, mapi, mjk
		end
		local av, ar, adet, alines, aapi, ajk = judgeMember(pairFold.link1)
		local bv, br, bdet, blines, bapi, bjk = judgeMember(pairFold.link2)
		local win, lose = pairFoldJudgements(
			{ v = av, r = ar, det = adet, link = pairFold.link1, lines = alines, slot = pairFold.slot1, jk = ajk },
			{ v = bv, r = br, det = bdet, link = pairFold.link2, lines = blines, slot = pairFold.slot2, jk = bjk },
			lines, spec)
		wornLink, wornLines = win.link, win.lines
		row.wornLink, row.chestWornLines = wornLink, wornLines
		row.pairAlt = pairAltRecord(lose)
		row.api = (win.link == pairFold.link1) and aapi or bapi
		if win.jk ~= nil and type(ChestAdvisor._rowJudgeKey) == "table" then
			ChestAdvisor._rowJudgeKey[row] = win.jk
		end
		return done(win.v, win.r, win.det)
	end
	local api = apiBySideOf(id, wornLink and itemIDOf(wornLink) or nil)
	row.api = api
	-- The row's own slot word (card t_d88b7f28, item 3): the empty-slot reason
	-- names the slot it fills instead of saying "chest" for every row. Taken from
	-- the addon's ONE slot vocabulary (slotWord → SLOT_WORD), not a second one.
	local jk = ChestAdvisor._judgeKey("quest", link, wornLink, loc, spec, lines, wornLines, canUseV)
	local v, reason, weighted = ChestAdvisor._memoVerdict(
		jk,
		function()
			return Verdict.evaluate(
				{ canUse = canUseV, line = lines },
				{ line = wornLines },
				spec,
				api,
				slotWord(invSlot, loc),
				(ChestAdvisor._totals())
			)
		end)
	if type(ChestAdvisor._rowJudgeKey) == "table" then ChestAdvisor._rowJudgeKey[row] = jk end
	return done(v, reason, weighted)
end

-- Clear every quest marker and every arrow texture we drew on a reward button.
-- Called at the top of each refresh AND on close (AC-E), so a closed or
-- re-rendered panel can never keep a stale arrow.
--
-- Both marks this addon draws on a reward button come off here, in ONE place:
-- the UPGRADE arrow under `button.ChestAdvisorUpgradeMarker` and the vendor
-- COIN under `button.ChestAdvisorVendorCoin` (card t_8d653c12). The button is
-- pooled by the client and outlives the quest, so a texture this addon left
-- shown is exactly the stale-mark class the arrow's own teardown note
-- describes — the coin gets the same treatment, from the same walk.
local function clearQuestMarkers()
	for _, f in pairs(questMarkerPool) do
		if type(f) == "table" then
			f:SetShown(false)
			local btn = f.__button
			if type(btn) == "table" then
				-- Card t_ee6dec52: the quest arrow is the mark module's frame
				-- now, so the teardown asks the module to take it off the
				-- button before this walk lets go of the handle.
				local marks = marksModule()
				if marks then marks.Detach(btn) end
				local arrow = btn.ChestAdvisorUpgradeMarker
				if type(arrow) == "table" and type(arrow.SetShown) == "function" then
					pcall(arrow.SetShown, arrow, false)
				end
				local coin = btn.ChestAdvisorVendorCoin
				if type(coin) == "table" and type(coin.SetShown) == "function" then
					pcall(coin.SetShown, coin, false)
				end
				ChestAdvisor._paintGlyph(btn, nil)
				-- Wonder audit A-4: the hover data dies with its markers.
				-- anchorQuestMarker wrote `btn.__chestAdvisorQuestData` and
				-- the quest hover reads exactly that table; the bag teardown
				-- drops its twin (__chestAdvisorBagData in clearMarkers) but
				-- this one never did, so a reward button the client reused
				-- for a reward that earns no mark kept the PREVIOUS quest's
				-- record and hovering it explained the previous item.
				btn.__chestAdvisorQuestData = nil
			end
			-- The frame is reused: drop the previous pass's identity so a coin
			-- frame cannot be mistaken for an arrow frame (or vice versa) by a
			-- later reader.
			f.__kind = nil
			f.__button = nil
		end
	end
	for link in pairs(questActiveMarkers) do questActiveMarkers[link] = nil end
	questMarkerNext = 0
	questCoinIndex = nil
	-- Card t_ed71a583: the tooltip rows for this reward panel go with its arrows.
	-- clearQuestMarkers runs at the TOP of every refresh AND on close (AC-E), and
	-- the refresh re-registers the rows it re-walks — so this drop can never
	-- strand a stale line, and a closed panel cannot leave one alive for an
	-- unrelated hover later.
	clearQuestTooltipRows()
end

-- The one and only allocation site for a reward-panel mark frame. Both marks
-- live in the SAME pool, `questMarkerPool` (card t_8d653c12, AC-G: the coin
-- adds no second CreateFrame pool, no second refresh path). The index is the
-- caller's: arrows count up from 1 via questMarkerNext; the coin uses slot 1,
-- which is free by the RULE itself — the coin is drawn only when NOTHING is
-- UPGRADE, so questMarkerNext is still 0 at that moment.
local function questMarkFrame(index)
	local f = questMarkerPool[index]
	if not f then
		f = CreateFrame("Frame", "ChestAdvisorQuestMark_" .. index)
		f:SetSize(24, 10)
		f:EnableMouse(false)
		questMarkerPool[index] = f
	end
	return f
end

local function makeQuestMarker(index, link, verdict, reason, roleLabel, arbitration)
	local f = questMarkFrame(index)
	-- Card t_89440dfa: "arrow" for UPGRADE, "chip" for TRADE_OFF — the same two
	-- marks the bag surface draws, from the same verdict. Set from the verdict
	-- so a pooled/reused frame can never keep a stale kind.
	f.__kind = "arrow"
	f.__verdict = verdict
	f.__reason = reason
	f.__role = roleLabel
	f.__link = link
	-- Wonder audit A-1: same ride as the bag marker — the judged row's
	-- arbitration, so the quest hover data can say Sidegrade too.
	f.__arbitration = arbitration
	return f
end

-- The coin's bookkeeping frame — from questMarkFrame's pool, not a new one.
-- f.__kind = "coin" is what tells the two marks apart for a test or a diag
-- reader (the pool slot is reused across refreshes, so a frame can be an arrow
-- on one pass and the coin on the next; the kind field is the honest label).
--
-- ⚠ Card t_89440dfa — THE POOL-SLOT COLLISION FIX. The old index was 1, on the
-- assumption that "the coin is drawn only when NOTHING is UPGRADE, so
-- questMarkerNext is still 0". That assumption is FALSE once trade-off marks
-- exist: a TRADE_OFF row draws a mark from the same walk and consumes slot 1,
-- and the coin would then reuse index 1 and OVERWRITE it — two marks, one frame.
-- The coin gets its OWN reserved slot, ABOVE the arrow cap, which no arrow or
-- trade-off mark can ever reach (they allocate 1..QUEST_MARKER_MAX). One pool,
-- still no second CreateFrame pool, still no second walk — AC-G holds.
local COIN_POOL_INDEX = QUEST_MARKER_MAX + 1
local function makeQuestCoin(link, name, sellPrice)
	local f = questMarkFrame(COIN_POOL_INDEX)
	f.__kind = "coin"
	-- No verdict and no reason: the coin is not a judgement. `__verdict` is
	-- deliberately left nil rather than filled with a word the comparator never
	-- produced — a fabricated verdict is exactly the class this project forbids.
	f.__verdict = nil
	f.__reason = nil
	f.__role = nil
	f.__link = link
	f.__coinName = name
	f.__coinPrice = sellPrice
	return f
end

-- Install the hover explanation ONCE per button. The closure reads the button's
-- own live data table, so a reused button cannot show a stale record; the guard
-- stops HookScript from stacking on repeated refreshes.
local function installQuestHover(button)
	if type(button) ~= "table" or questHookedButtons[button] then return end
	if type(button.HookScript) ~= "function" then return end
	questHookedButtons[button] = true
	button:HookScript("OnEnter", function(self)
		local d = self.__chestAdvisorQuestData
		if type(d) ~= "table" then return end
		local clientTip = GameTooltip
		local clientOwns = false
		if clientTip and type(clientTip.IsOwned) == "function" then
			local ok, owns = pcall(function() return clientTip:IsOwned(self) end)
			clientOwns = ok and owns == true
		end
		if clientOwns then return end
		local tip = getScanTip()
		if not tip then return end
		pcall(function()
			tip:SetOwner(self, "ANCHOR_RIGHT")
			tip:ClearLines()
			if type(d.link) == "string" then pcall(tip.SetHyperlink, tip, d.link) end
			-- Card t_89440dfa: the shared installer is verdict-aware, same as the
			-- bag surface (installOnEnter). U2/b (t_cf2ad83c): it also reads the
			-- SAME player-word table, so the quest hover cannot drift either.
			-- Card t_8e171c28: arbitration-aware wording, the same two helpers
			-- the bag hover uses — one vocabulary across all three surfaces.
			if d.verdict == "UPGRADE" then
				explainLine(tip, TOOLTIP_PREFIX .. TOOLTIP_UI.wordFor(d) .. " (this "
					.. tostring(d.slotWord or "slot") .. " beats what you have)")
			else
				explainLine(tip, TOOLTIP_UI.wordFor(d)
					.. " (this " .. tostring(d.slotWord or "slot") .. ")")
			end
			-- Card t_e9a07624 (B5): the raw `role: / verdict: / reason:`
			-- debug lines are gone from the quest surface too — same leak,
			-- same removal. (The slotWord above already comes off the
			-- quest row, so B4 never reached this surface.)
			tip:Show()
		end)
	end)
	button:HookScript("OnLeave", function(self)
		self.__chestAdvisorQuestHover = nil
		local tip = getScanTip()
		if tip then tip:SetShown(false) end
	end)
end

-- Anchor the quest arrow onto the reward button, in the addon's own namespace.
local function anchorQuestMarker(f, button, link, slotWordText)
	if type(button) ~= "table" then
		f:SetShown(false)
		f.__anchorDiag = "no reward button for this cell — marker suppressed"
		return false
	end
	-- Our mark, under our own key (AC-D). Do not touch the button's own textures
	-- or scripts.
	--
	-- Card t_ee6dec52: the reward button carries the SAME two marks as a bag
	-- cell, drawn the same way — the green arrow is the mark module's frame
	-- (same §10 geometry, same shared clock, FrameLevel(button) + 2) and the
	-- amber chip stays the quiet colour square. `ChestAdvisorUpgradeMarker`
	-- keeps its meaning as "the mark on this button" for both shapes.
	local chip = (type(button.ChestAdvisorChipTexture) == "table")
		and button.ChestAdvisorChipTexture or nil
	local marks = marksModule()
	local arrowFrame = nil
	-- S4 (card t_d7cf1998): the quest reward carries the green-up arrow and
	-- nothing else. Hide any chip a previous scan left here.
	if chip and type(chip.SetShown) == "function" then
		pcall(chip.SetShown, chip, false)
	end
	if marks and ChestAdvisor._bagMarkOn() then
		arrowFrame = marks.Attach(button)
	elseif marks then
		marks.Detach(button)
	end
	f.__arrow = arrowFrame
	button.ChestAdvisorUpgradeMarker = arrowFrame or chip
	f.__button = button
	button.__chestAdvisorQuestData = {
		link = link, verdict = f.__verdict, reason = f.__reason, role = f.__role,
		slotWord = slotWordText, arbitration = f.__arbitration,
	}
	installQuestHover(button)
	if type(f.__arrow) == "table" and type(f.__arrow.SetShown) == "function" then
		pcall(f.__arrow.SetShown, f.__arrow, true)
	end
	ChestAdvisor._paintGlyph(button, "upgrade", f.__arrow)
	f:SetShown(true)
	questActiveMarkers[link] = true
	f.__anchorDiag = "anchored to reward button"
	return true
end

-- Anchor the vendor COIN onto the reward button (card t_8d653c12). Same
-- discipline as anchorQuestMarker — a texture under the addon's OWN namespace
-- key on the button, the client's handlers untouched — because the coin is the
-- arrow's sibling on the same surface and must obey the same rules. It differs
-- in exactly three ways, all deliberate:
--
--   * its own key, `button.ChestAdvisorVendorCoin`, so the arrow and the coin
--     can never read, hide or re-point each other's texture;
--   * its own texture and geometry — the built-in money icon, 16x16, at
--     BOTTOMRIGHT so it does not sit on the arrow's TOPRIGHT corner and the two
--     marks are distinguishable by POSITION as well as by image;
--   * it writes NO hover row and NO tooltip verdict. The coin is a value hint,
--     not a judgement — there is no reason to explain and nothing to explain.
--     (Silence is the honest answer here: the panel already tells the player the
--     item is not an upgrade by NOT showing an arrow.)
local function anchorQuestCoin(f, button, link)
	if type(button) ~= "table" then
		f:SetShown(false)
		f.__anchorDiag = "no reward button for this cell — coin suppressed"
		return false
	end
	local coin = (type(button.ChestAdvisorVendorCoin) == "table"
		and button.ChestAdvisorVendorCoin.kind == "Texture")
		and button.ChestAdvisorVendorCoin or nil
	if coin and coin ~= f.__coin then
		pcall(coin.SetShown, coin, false)
	end
	if not coin then
		coin = button:CreateTexture(nil, "OVERLAY", nil, 6)
		coin:SetTexture(COIN_TEXTURE)
		coin:SetSize(COIN_SIZE, COIN_SIZE)
		coin:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
	end
	button.ChestAdvisorVendorCoin = coin
	f.__coin = coin
	f.__button = button
	if type(coin.SetShown) == "function" then
		pcall(coin.SetShown, coin, true)
	end
	f:SetShown(true)
	-- NOT registered in questActiveMarkers: that map is the ARROW census
	-- ("markers shown" / "upgrades marked" in the diag), and a coin counted
	-- there would report one marker with zero upgrades — a contradiction a
	-- reader would trip on. The coin's own presence is questCoinIndex.
	f.__anchorDiag = "anchored to reward button"
	return true
end

-- One full pass. Clears, gates on visibility, reads the swapped rewards frame,
-- walks its RewardButtons, and draws an arrow for each UPGRADE — plus, when the
-- whole set has NO upgrade, the vendor-value coin (card t_8d653c12). One walk,
-- one pass: the coin is decided from the SAME rows the arrows were judged on.
local function refreshQuestMarkers()
	clearQuestMarkers()
	questWalked, questUpgrades, questNoMark = 0, 0, 0
	questCoinCandidates = 0
	-- AC-F: nothing is created while the reward UI is not showing.
	if not questRewardUIshown() then return false end
	local rewardsFrame = questRewardsFrame()
	if type(rewardsFrame) ~= "table" then return false end
	local buttons = rewardsFrame.RewardButtons
	if type(buttons) ~= "table" then return false end

	local spec = buildSpec()
	local wornLinks = readWornLinks()
	local offHandSpec, mainHandLoc, wornOffLoc = nil, nil, nil
	if Verdict and type(Verdict.offHandGate) == "function" then
		offHandSpec = readOffHandSpec()
		local ml = wornLinks[16]
		if ml then mainHandLoc = equipLocation(itemIDOf(ml)) end
		local ol = wornLinks[17]
		if ol then wornOffLoc = equipLocation(itemIDOf(ol)) end
	end

	-- Deterministic walk order (RewardButtons is a Lua table; pairs() is not
	-- ordered). The index is the button's own array key.
	local order = {}
	for i in pairs(buttons) do
		if type(i) == "number" then order[#order + 1] = i end
	end
	table.sort(order)

	-- The vendor-value fallback (card t_8d653c12). The rule needs the WHOLE set
	-- before it can act ("if and only if NO row is UPGRADE"), so this walk only
	-- COLLECTS the best-sell candidate; the coin is drawn once, after the walk,
	-- and only when questUpgrades is still 0. Accumulating here is what keeps
	-- this ONE walk — no second pass over the buttons.
	--
	-- Only a CHOICE row may earn the coin (the card's word). A fixed reward is
	-- not a decision the player makes, so marking one with "take this for the
	-- gold" would point at something he cannot choose.
	--
	-- The comparison is strictly greater (`>`): on a tie the FIRST row in this
	-- sorted order keeps the coin — the card's "break ties by reward index".
	local coinBest = nil      -- { index, button, link, name, price }

	for _, i in ipairs(order) do
		local button = buttons[i]
		if type(button) == "table" then
			questWalked = questWalked + 1
			local link, loc, id = questRewardLink(button, i)
			if link and id then
				local v, reason, qrow = judgeQuestReward(
					link, loc, id, spec, wornLinks, offHandSpec, mainHandLoc, wornOffLoc)
				-- Tooltip surface (card t_ed71a583): register the same row the
				-- verdict was decided on, so a hover on this reward shows the
				-- same answer and the same read numbers. The link is the key the
				-- tooltip looks up; clearQuestMarkers drops it again.
				if type(qrow) == "table" then questTooltipRows[link] = qrow end
				-- Store the row on the button for hover/diag (harmless on a
				-- non-upgrade row: the marker is only created on UPGRADE).
				button.__chestAdvisorQuestVerdict = v
				-- Card t_89440dfa: BOTH marks ride this ONE branch — the green
				-- arrow for UPGRADE and the amber chip for TRADE_OFF. The count
				-- that gates the coin stays the UPGRADE count only (ruling: the
				-- coin's rule is "no row is UPGRADE", a trade-off does not block
				-- it); trade-offs get their own counter for the diag.
				if v == "UPGRADE" then
					if questMarkerNext < QUEST_MARKER_MAX then
						questMarkerNext = questMarkerNext + 1
						local f = makeQuestMarker(questMarkerNext, link, v, reason,
							spec and spec.role or "class",
							type(qrow) == "table" and qrow.arbitration or nil)
						anchorQuestMarker(f, button, link, slotWord(wornSlotFor(loc)))
						questUpgrades = questUpgrades + 1
					end
				else
					questNoMark = questNoMark + 1
				end
				-- The coin candidate: a CHOICE row whose sell price the client
				-- actually returned. Read through itemNameOf — the SAME single
				-- C_Item.GetItemInfo call the name comes from, so the price and
				-- the name can never be two different items' answers.
				--
				-- ⚠ Note what is NOT checked here: eligibility. canUse() is
				-- deliberately absent — an item the character cannot wear can
				-- still be the most valuable thing on the panel, and selling it
				-- is a legitimate choice. Routing this through the arrow's
				-- eligibility gate would silently disable the coin for exactly
				-- the panel the feature exists for. (AC-C.)
				--
				-- ⚠ Card t_89440dfa, ruling point 3: a TRADE_OFF row is NOT a
				-- coin candidate. If a trade-off mark and the coin ever wanted
				-- the same row, the trade-off mark wins — the verdict outranks
				-- the money hint. Excluding it here is that rule, in one place.
				if button.type == "choice" and v ~= TRADE_OFF_VERDICT then
					local _name, price = itemNameOf(link)
					if type(price) == "number" then
						questCoinCandidates = questCoinCandidates + 1
						if coinBest == nil or price > coinBest.price then
							coinBest = { index = i, button = button, link = link,
							             name = _name, price = price }
						end
					end
				end
			else
				questNoMark = questNoMark + 1
			end
		end
	end

	-- The fallback, evaluated once for the whole set: no upgrade anywhere means
	-- the remaining decision is money, so mark the single best-selling choice.
	-- A nil coinBest (no row reported a price) means NO coin — the card's own
	-- rule; a panel whose prices the client has not cached gets silence, never a
	-- guess at which row is "probably" worth most.
	if questUpgrades == 0 and coinBest ~= nil then
		local f = makeQuestCoin(coinBest.link, coinBest.name, coinBest.price)
		anchorQuestCoin(f, coinBest.button, coinBest.link)
		questCoinIndex = coinBest.index
	end

	questRefreshed = questRefreshed + 1
	return true
end

local function scheduleQuestRefresh(delay)
	questRefreshGen = questRefreshGen + 1
	local myGen = questRefreshGen
	if C_Timer and C_Timer.After then
		C_Timer.After(delay or 0, function()
			if myGen ~= questRefreshGen then return end
			refreshQuestMarkers()
		end)
	else
		refreshQuestMarkers()
	end
end

-- Hook OUR behaviour onto Blizzard's frame with HookScript (never SetScript) and
-- onto its own renderer with hooksecurefunc, so the client's handlers still run.
local function hookQuestFrame(frame)
	if type(frame) ~= "table" then return end
	if questHookedFrames[frame] then return end
	if type(frame.HookScript) ~= "function" then return end
	questHookedFrames[frame] = true
	frame:HookScript("OnShow", function() scheduleQuestRefresh(0.05) end)
	frame:HookScript("OnHide", function() clearQuestMarkers() end)
end

local function installQuestHooks()
	hookQuestFrame(questRewardsFrame())
	hookQuestFrame(rawget(_G, "QuestInfoRewardsFrame"))
	hookQuestFrame(rawget(_G, "MapQuestInfoRewardsFrame"))
	hookQuestFrame(rawget(_G, "QuestFrameRewardPanel"))
	if not questHookedShowRewards and type(QuestInfo_ShowRewards) == "function" then
		hooksecurefunc("QuestInfo_ShowRewards", function()
			installQuestHooks()
			scheduleQuestRefresh(0.05)
		end)
		questHookedShowRewards = true
	end
	if not questHookedDisplay and type(QuestInfo_Display) == "function" then
		hooksecurefunc("QuestInfo_Display", function()
			installQuestHooks()
			scheduleQuestRefresh(0.05)
		end)
		questHookedDisplay = true
	end
end

-- A small event frame for the quest lifecycle. Registering an event the client
-- does not know raises client-side (see the PLAYER_EQUIPMENT_UPDATE note at the
-- top of this file), so only names verified in the client source are used:
-- QUEST_DETAIL/QUEST_COMPLETE/QUEST_ITEM_UPDATE/QUEST_FINISHED are exactly the
-- names ForeverGear's own shipped Quest.lua registers on this client
-- (_classic_beta_/Interface/AddOns/ForeverGear/Quest.lua:257-265).
local questEventFrame
local function getQuestEventFrame()
	if not questEventFrame then
		if UIParent then
			questEventFrame = CreateFrame("Frame", "ChestAdvisor_QuestFrame")
		else
			questEventFrame = CreateFrame("Frame")
		end
		questEventFrame:RegisterEvent("QUEST_DETAIL")
		questEventFrame:RegisterEvent("QUEST_COMPLETE")
		questEventFrame:RegisterEvent("QUEST_ITEM_UPDATE")
		questEventFrame:RegisterEvent("QUEST_FINISHED")
		questEventFrame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
		questEventFrame:SetScript("OnEvent", function(self, ev)
			if ev == "QUEST_FINISHED" then
				clearQuestMarkers()
				return
			end
			installQuestHooks()
			scheduleQuestRefresh(0.05)
		end)
	end
	return questEventFrame
end

-- Install at load time, then again on every quest event (the rewards frame is
-- created lazily, so a hook that missed it at load is re-attempted).
installQuestHooks()
getQuestEventFrame()

-- Test + diag access (read-only snapshot).
-- questRewardContext (card t_769aef9b, AC-F) reports WHICH context flag selected
-- the link API and WHICH API that flag resolves to on THIS client. It exists so
-- the next live login can answer STEP 1 of this card's own acceptance run
-- without a special build: open the quest-log/map reward panel, type /up diag,
-- and read these two fields. It is a type() read of two globals plus the frame
-- flag -- read-only, no writes, no protected calls (AC-F).
ChestAdvisor.questRewardContext = function()
	local qif = rawget(_G, "QuestInfoFrame")
	local inQuestLog = type(qif) == "table" and qif.questLog and true or false
	-- ⚠ The selection MUST mirror the read site exactly. Do NOT fold this into a
	-- single `cond and A or B` expression: when the flag is TRUE and the
	-- quest-log API is ABSENT, `true and nil or GetQuestItemLink` evaluates to
	-- GetQuestItemLink — so the diagnostic would report the presence of the
	-- function it did NOT select, i.e. a false "present" on the exact
	-- fail-closed case the reader is asking about.
	local selected, selectedName
	if inQuestLog then
		selected, selectedName = GetQuestLogItemLink, "GetQuestLogItemLink"
	else
		selected, selectedName = GetQuestItemLink, "GetQuestItemLink"
	end
	return {
		questLog = inQuestLog,               -- the flag Blizzard switches on
		api = selectedName,                  -- the API that flag selects here
		apiPresent = type(selected) == "function",
		-- Both halves, so a reader can see the pair rather than one side.
		-- (The one-letter neighbour GetQuestLogItemInfo is ABSENT on this
		-- client and is deliberately not read — audit brief.)
		dialogApiPresent = type(GetQuestItemLink) == "function",
		questLogApiPresent = type(GetQuestLogItemLink) == "function",
	}
end

ChestAdvisor.questState = function()
	local shown = 0
	for _ in pairs(questActiveMarkers) do shown = shown + 1 end
	return {
		shown = shown,
		refreshed = questRefreshed,
		walked = questWalked,
		upgrades = questUpgrades,
		noMark = questNoMark,
		visible = questRewardUIshown(),
		-- Card t_8d653c12: the vendor coin's own state, reported alongside the
		-- arrows it shares a surface with.
		coin = questCoinIndex,            -- the reward index the coin is on, or nil
		coinCandidates = questCoinCandidates,  -- priced CHOICE rows this refresh
	}
end
ChestAdvisor.refreshQuestMarkers = refreshQuestMarkers
ChestAdvisor.clearQuestMarkers = clearQuestMarkers
ChestAdvisor._installQuestHooks = installQuestHooks
ChestAdvisor._judgeQuestReward = judgeQuestReward
ChestAdvisor._readWornLinks = readWornLinks
end
-- Fold (MightiePack Touchstone module): the quest surface owns
-- ChestAdvisor_QuestFrame and the reward hooks; Enable() installs it.
ChestAdvisor._initQuestSurface = initQuestSurface
end


-- ---- U4 + U5 (card t_c01331a2): the verdict where the player is looking ------
--
-- TWO ADDITIONAL SURFACES, ONE RULE. The advisor already knows which bag items are
-- upgrades, but today that answer is only visible on a bag hover. U4 puts a small
-- arrow on the CHARACTER PANE slot that has an UPGRADE waiting in the bags ("which
-- slot is the upgrade for?", without opening a bag). That arrow does NOT mean the
-- equipped item is an upgrade — the equipped item's tooltip is left alone. It means
-- a bag item is a current upgrade for that slot, judged against what is worn now.
-- U5 puts the same arrow on a VENDOR line whose item is an UPGRADE ("is any of this vendor trash an upgrade?",
-- without hovering each line).
--
-- NEITHER SURFACE JUDGES. Both read the SAME verdict set the bag marker reads — U4
-- from the scan's own record (ChestAdvisor.__verdicts, keyed by link), U5 by
-- calling the SAME judge the quest-reward walk already calls (judgeQuestReward,
-- which is link-generic by construction). No second comparator, no stat order, no
-- token set, no second eligibility read: every verdict still comes from
-- Verdict.evaluate / weaponGate+compareDPS / offHandGate, exactly as the bag walk
-- obtains it.
--
-- NO NEW ART (the card's own constraint): both marks are the EXISTING marker.tga
-- arrow, at the existing 18x18 geometry, drawn as a texture under the addon's OWN
-- namespace key on a button the client already created — the shape anchorQuestMarker
-- established for the reward buttons.
--
-- ⚠ WHY THERE IS NO POOL, AND NO HOVER, ON EITHER SURFACE.
--
--   * No pool. These surfaces were added while this chunk sat on Lua 5.1's
--     200-local ceiling, so a third frame pool was not affordable — and it is
--     not needed. The mark lives ON THE BUTTON
--     (button.ChestAdvisorPaperDollHint / button.ChestAdvisorVendorMark), created
--     once per button and thereafter only shown/hidden: there is no frame to leak
--     and no pool index to collide with the bag or reward marks.
--
--   * No hover. U5 forbids adding a tooltip, and neither surface needs one to answer
--     its question. The merchant button keeps the client's own
--     GameTooltip:SetMerchantItem (MerchantFrame.lua:MerchantItemButton_OnEnter) and
--     the paper-doll slot keeps the client's own item tooltip; we write NO addon data
--     table and install NO hover hook on either button. That makes the ghost-hover
--     class (card t_e9a07624) unreachable BY CONSTRUCTION rather than by cleanup —
--     but the cleanup is still asserted on the bytes rather than assumed (see
--     ChestAdvisor/tests/t_c01331a2.js, AC-E).
--
-- ⚠ LIFECYCLE (AC-E) — the part a naive version gets wrong. The client POOLS both
-- surfaces' buttons, so a texture we showed OUTLIVES the item it was drawn for:
--
--   * U4: the hint is recomputed from the CURRENT verdict set on every scan and on
--     the pane's OnShow. A slot with no UPGRADE row is actively HIDDEN by the same
--     walk, so "the best item for this slot is NOT_UPGRADE / TRADE_OFF / UNKNOWN"
--     cannot keep an arrow standing (AC-B's three negatives).
--
--   * U5: the vendor refresh CLEARS every mark FIRST and only then re-anchors, so a
--     re-render (MERCHANT_UPDATE) can never leave a stale arrow; MerchantFrame's own
--     OnHide and the MERCHANT_CLOSED event both clear; and no addon field or hook is
--     left on any merchant button for a later hover to read.
--
-- THE BUTTON NAMES ARE CLIENT FACTS, NOT GUESSES. U4's map is the ONE the reference
-- addon ships on the INSTALLED client (ForeverGear/Character.lua:13-31, read from
-- _classic_beta_/Interface/AddOns/ForeverGear/Character.lua) and it agrees with the
-- client's own Camelot/PaperDollFrame.xml slot names (CharacterHeadSlot …
-- CharacterRangedSlot). U5's is the pattern the client itself uses to reach its item
-- buttons on BOTH merchant variants — Mainline/MerchantFrame.lua:280 and
-- Vanilla/MerchantFrame.lua:198 both read _G["MerchantItem"..i.."ItemButton"], and
-- both create that button as a CHILD of MerchantItem<i> (MerchantFrame.xml's
-- MerchantItemTemplate). Reading the same name the client reads is what makes this
-- correct on either variant without having to settle which one loads.
--
-- The INVSLOT indices here are the client's own (Blizzard_FrameXMLBase/Constants.lua:
-- 136-154, INVSLOT_HEAD=1 … INVSLOT_RANGED=18).
ChestAdvisor.paperDollButtons = {
	[1]  = "CharacterHeadSlot",
	[2]  = "CharacterNeckSlot",
	[3]  = "CharacterShoulderSlot",
	[4]  = "CharacterShirtSlot",
	[5]  = "CharacterChestSlot",
	[6]  = "CharacterWaistSlot",
	[7]  = "CharacterLegsSlot",
	[8]  = "CharacterFeetSlot",
	[9]  = "CharacterWristSlot",
	[10] = "CharacterHandsSlot",
	[11] = "CharacterFinger0Slot",
	[12] = "CharacterFinger1Slot",
	[13] = "CharacterTrinket0Slot",
	[14] = "CharacterTrinket1Slot",
	[15] = "CharacterBackSlot",
	[16] = "CharacterMainHandSlot",
	[17] = "CharacterSecondaryHandSlot",
	[18] = "CharacterRangedSlot",
}

-- The vendor item-button for page index i, read by the SAME name the client's own
-- MerchantFrame_UpdateMerchantInfo reads. One place, so the refresh and the clear
-- walk cannot drift apart.
ChestAdvisor.vendorButtonName = function(i)
	return "MerchantItem" .. tostring(i) .. "ItemButton"
end

-- ---- U4 — the character-pane hint -------------------------------------------
--
-- The hint for a worn slot is `_G[<slot button name>].ChestAdvisorPaperDollHint`,
-- our own namespace key. Created once, then shown/hidden only.
--
-- THE SET EQUALITY THIS MUST HOLD (AC-C): the set of SLOTTED arrows equals the set
-- of invSlots carrying at least one row whose verdict is UPGRADE. It holds by
-- construction — the walk below computes exactly that predicate and nothing else —
-- and the suite asserts it as a set, not as a count.
--
-- WHERE THE ARROW SITS ON A PAIR. A finger/trinket candidate's row carries the ONE
-- invSlot the scan mapped it to (EQUIP_SLOTS[loc] — 11 for a ring, 13 for a trinket;
-- the pair's first member). Marking only that member is deliberate: the verdict is
-- "beats the WEAKER of the pair", so it is a statement about the PAIR, and marking
-- both members would put two arrows on one verdict. Marking the recorded invSlot
-- keeps AC-C's set equality exact.
--
-- WHICH ITEM WHEN SEVERAL QUALIFY. Only one arrow can exist per slot, so "which" is
-- not visible — but the winning link IS recorded on the button
-- (button.__chestAdvisorPaperDollLink) for a test or a /up diag to read. The winner
-- is chosen deterministically: the qualifying links are sorted (pairs() order is
-- not an order), then folded with the FROZEN comparator answering "does B beat A?"
-- the same way the bag walk already asks it to pick the weaker of a finger/trinket
-- pair. A tie (or an incomparable pair) keeps the incumbent — the first in sorted
-- order. No numeric weight is invented and no verdict changes: both rows are
-- UPGRADE either way.
local function refreshPaperDollHints()
	local rows = ChestAdvisor.__verdicts or {}
	local buttons = ChestAdvisor.paperDollButtons
	local pane = rawget(_G, "PaperDollFrame")
	if not frameIsShown(pane) then pane = rawget(_G, "CharacterFrame") end
	local visible = frameIsShown(pane)

	-- What is worn RIGHT NOW. A verdict computed when GetInventoryItemLink was
	-- still nil (login, before the equipment cache) says "empty slot" and would
	-- keep an arrow on a slot that has since filled — including the item the
	-- player just equipped. Re-read here so the mark tracks the current gear.
	local wornNow = {}
	if visible and type(GetInventoryItemLink) == "function" then
		for slot = 1, 18 do
			local okL, w = pcall(GetInventoryItemLink, "player", slot)
			if okL and type(w) == "string" then wornNow[slot] = w end
		end
	end

	-- The qualifying links, sorted, so the fold below is deterministic.
	local links = {}
	if visible then
		for link, row in pairs(rows) do
			if type(row) == "table" and row.verdict == "UPGRADE"
				and type(row.invSlot) == "number" then
				local worn = wornNow[row.invSlot]
				-- The equipped item is not an upgrade for the slot it fills.
				-- A row judged against a different item (or against empty, once
				-- the slot is filled) is stale; the OnShow rescan replaces it.
				local stale = (link == worn)
					or (row.wornLink == nil and worn ~= nil)
					or (type(row.wornLink) == "string" and type(worn) == "string"
						and row.wornLink ~= worn)
				if not stale then
					links[#links + 1] = link
				end
			end
		end
		table.sort(links)
	end

	-- The strongest qualifying row per slot (see the note above). Each entry carries
	-- the LINK explicitly: the bag walk's verdict rows are keyed BY link and do not
	-- carry a `.link` field (unlike the quest surface's rows, which do), so the map
	-- key is the only place the link exists here.
	local spec = visible and buildSpec() or nil
	local best = {}
	for _, link in ipairs(links) do
		local row = rows[link]
		local slot = row.invSlot
		local cur = best[slot]
		if cur == nil then
			best[slot] = { link = link, row = row }
		else
			-- Strict dominance only; on a tie or an incomparable pair the incumbent
			-- (earlier in sorted order) is kept. `beats(x, y)` is the frozen
			-- comparator's own answer to "does x beat y?", never a new judgement.
			local function beats(x, y)
				if type(x.lines) ~= "table" then return false end
				local ok, v = pcall(Verdict.evaluate,
					{ canUse = true, line = x.lines }, { line = y.lines }, spec or {})
				return ok and v == "UPGRADE"
			end
			if beats(row, cur.row) and not beats(cur.row, row) then
				best[slot] = { link = link, row = row }
			end
		end
	end

	-- One arrow per worn slot, shown iff that slot has a qualifying row. A slot the
	-- client does not expose right now is skipped silently — never an invented
	-- screen position (the same rule anchorMarker follows for bag cells).
	--
	-- The texture is created ONLY for a slot that actually qualifies, so a slot with
	-- no upgrade carries no hint object at all (AC-B's negatives read `none`, not a
	-- hidden texture that merely happens to be invisible). Once created it is pooled
	-- on the button and thereafter only shown/hidden — the same lifecycle the bag
	-- marker's own texture has.
	local shown = 0
	for slot = 1, 18 do
		local name = buttons[slot]
		local btn = name and rawget(_G, name)
		if type(btn) == "table" and type(btn.CreateTexture) == "function" then
			local picked = best[slot]
			local hint = btn.ChestAdvisorPaperDollHint
			if picked ~= nil and type(hint) ~= "table" then
				-- pcall'd deliberately. The bag marker's CreateTexture is NOT guarded —
				-- the suite's AC20 render-path case relies on that raise aborting the
				-- walk. This surface is ADDITIVE, so a texture-subsystem failure here
				-- must not be able to take the bag scan down with it: on failure the
				-- slot is simply skipped, exactly as a client without the button would
				-- be.
				local ok, tex = pcall(btn.CreateTexture, btn, nil, "OVERLAY", nil, 7)
				if ok and type(tex) == "table" then
					if type(tex.SetTexture) == "function" then
						tex:SetTexture(assetPath("marker.tga"))
					end
					tex:SetSize(QUEST_ARROW_SIZE, QUEST_ARROW_SIZE)
					tex:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 1, 1)
					btn.ChestAdvisorPaperDollHint = tex
					hint = tex
				end
			end
			if type(hint) == "table" then
				if type(hint.SetShown) == "function" then
					pcall(hint.SetShown, hint, picked ~= nil)
				end
				if picked ~= nil then
					ChestAdvisor._paintGlyph(btn, "upgrade", hint)
				else
					ChestAdvisor._paintGlyph(btn, nil)
				end
				-- The winning link, or nil — the ONE addon DATA field written on a
				-- slot button, overwritten on every refresh and dropped when the slot
				-- stops qualifying. Nothing the client's own scripts read, and nothing
				-- a hover hook looks at (no hover hook is installed on this surface).
				btn.__chestAdvisorPaperDollLink = picked and picked.link or nil
				if picked ~= nil then shown = shown + 1 end
			end
		end
	end
	ChestAdvisor.paperDollShown = shown
	return visible
end
ChestAdvisor.refreshPaperDollHints = refreshPaperDollHints

-- Test + diag access (read-only): how many arrows are up, and against which links.
ChestAdvisor.paperDollState = function()
	local links = {}
	local buttons = ChestAdvisor.paperDollButtons
	for slot = 1, 18 do
		local name = buttons[slot]
		local btn = name and rawget(_G, name)
		local hint = type(btn) == "table" and btn.ChestAdvisorPaperDollHint or nil
		if type(hint) == "table" and hint.shown then
			links[#links + 1] = btn.__chestAdvisorPaperDollLink
		end
	end
	return {
		shown = #links,               -- arrows currently up
		links = links,                -- the link each one stands for
		slots = (function()
			local n = 0
			for _ in pairs(buttons) do n = n + 1 end
			return n
		end)(),
	}
end

-- Hook the character pane's own visibility. HookScript (never SetScript), one hook
-- per frame, and re-runnable — the pane can be created lazily, so a hook that missed
-- it at load is re-attempted on every scan event (the installQuestHooks shape).
ChestAdvisor.paperDollHooked = {}
ChestAdvisor._installPaperDollHooks = function()
	local function hook(frame)
		if type(frame) ~= "table" then return end
		if ChestAdvisor.paperDollHooked[frame] then return end
		if type(frame.HookScript) ~= "function" then return end
		ChestAdvisor.paperDollHooked[frame] = true
		frame:HookScript("OnShow", function()
			ChestAdvisor._schedulePaperDollRefresh(0.05)
		end)
		-- OnHide clears rather than merely hiding: a closed pane must not keep an
		-- arrow that the next open would show against a slot whose item has since
		-- left the bags. This is the AC-E "clear on close" half for U4.
		frame:HookScript("OnHide", function()
			for slot = 1, 18 do
				local name = ChestAdvisor.paperDollButtons[slot]
				local btn = name and rawget(_G, name)
				local hint = type(btn) == "table" and btn.ChestAdvisorPaperDollHint or nil
				if type(hint) == "table" and type(hint.SetShown) == "function" then
					pcall(hint.SetShown, hint, false)
				end
				-- Drop the recorded link with the arrow, so a reader cannot see a slot
				-- still claiming an item while its arrow is down. (There is no hover hook
				-- on this surface to disarm — none is ever installed.)
				if type(btn) == "table" then
					btn.__chestAdvisorPaperDollLink = nil
					ChestAdvisor._paintGlyph(btn, nil)
				end
			end
		end)
	end
	hook(rawget(_G, "PaperDollFrame"))
	hook(rawget(_G, "CharacterFrame"))
end

-- Defer one tick so the client has finished its own bookkeeping, with a generation
-- token so a burst of events collapses into the last one (the scheduleQuestRefresh
-- shape).
ChestAdvisor.paperDollGen = 0
ChestAdvisor._schedulePaperDollRefresh = function(delay)
	ChestAdvisor.paperDollGen = (ChestAdvisor.paperDollGen or 0) + 1
	local myGen = ChestAdvisor.paperDollGen
	local function pass()
		if myGen ~= ChestAdvisor.paperDollGen then return end
		-- Rescan, don't just repaint. Opening the character sheet is the moment
		-- the equipment links are readable; a login scan that saw empty slots
		-- would otherwise leave its arrows up after /reload.
		if type(ChestAdvisor.scan) == "function" then
			ChestAdvisor.scan()
		else
			ChestAdvisor.refreshPaperDollHints()
		end
	end
	if C_Timer and type(C_Timer.After) == "function" then
		C_Timer.After(delay or 0, pass)
	else
		pass()
	end
end

-- ---- U5 — the vendor mark ---------------------------------------------------
--
-- The mark for a merchant line is `_G["MerchantItem"..i.."ItemButton"]
-- .ChestAdvisorVendorMark`, our own namespace key, created once per button.
--
-- WHAT IS MARKED, AND WHAT IS NOT. Only a row the comparator returns `UPGRADE` for.
-- A TRADE_OFF is deliberately NOT marked (AC-F): a trade-off is the player's call,
-- and the audit's ruling keeps it out of an impulse buy at a vendor. Nothing else
-- is gated on: not affordability (AC: no affordability check), not the client's
-- `isUsable` flag, not eligibility as a *display* gate — the same discipline the
-- quest coin follows. `judgeQuestReward` still applies the comparator's own hard
-- eligibility gate, so an unusable item returns UNKNOWN and draws no mark.
--
-- The buyback tab (MerchantFrame.selectedTab == 2) reuses the SAME button names for
-- buyback lines (Vanilla/MerchantFrame.lua:MerchantFrame_UpdateBuybackInfo), so the
-- refresh steps aside entirely on that tab rather than marking an item the player
-- already sold.
ChestAdvisor.vendorTabIndex = 1
ChestAdvisor.vendorWalked = 0

-- Put every vendor mark away, on the buttons the client owns. The ONE teardown
-- point, called by the refresh (before it re-anchors), by the merchant close, and by
-- the frame's own OnHide — so all three of AC-E's cases share one implementation.
-- The pcall matches the file's own teardown guard style (clearMarkers,
-- clearQuestMarkers): a client that has already destroyed the texture cannot abort
-- the clear walk.
ChestAdvisor._clearVendorMarks = function()
	for i = 1, 12 do
		local btn = rawget(_G, ChestAdvisor.vendorButtonName(i))
		if type(btn) == "table" then
			local mark = btn.ChestAdvisorVendorMark
			if type(mark) == "table" and type(mark.SetShown) == "function" then
				pcall(mark.SetShown, mark, false)
			end
			ChestAdvisor._paintGlyph(btn, nil)
			-- Drop the addon's own record with the mark, so a later reader (or a
			-- later hover) cannot see a mark that is no longer drawn. There is no
			-- hover hook to disarm because none is ever installed.
			btn.__chestAdvisorVendorMarked = nil
		end
	end
end

-- Same function objects the quest surface just published. Bound once,
-- so the vendor walk calls the quest walk's judge rather than a copy.
-- Fold (load order): these are published by Enable(); capture them at
-- call time so a disabled-then-enabled module cannot leave nil behind.
local function readWornLinks(...)
	local f = ChestAdvisor._readWornLinks
	if type(f) == "function" then return f(...) end
end
local function judgeQuestReward(...)
	local f = ChestAdvisor._judgeQuestReward
	if type(f) == "function" then return f(...) end
end

local function refreshVendorMarkers()
	-- Clear FIRST: this refresh is the only author of a vendor mark, so clearing
	-- here is what makes MERCHANT_UPDATE's re-render — and a re-render onto a
	-- shorter item list — leave nothing stale behind (AC-E).
	ChestAdvisor._clearVendorMarks()
	ChestAdvisor.vendorWalked = 0

	local frame = rawget(_G, "MerchantFrame")
	-- AC-F: nothing is drawn while the merchant UI is not showing. A nil frame (the
	-- client did not create it) reads as "not showing", not as an error.
	if not frameIsShown(frame) then return false end
	-- The buyback tab reuses the same buttons for sold items; step aside. A frame
	-- that does not expose selectedTab (a variant that stores it elsewhere) is
	-- treated as the merchant tab, which is the tab the feature is for.
	if frame.selectedTab ~= nil and frame.selectedTab ~= ChestAdvisor.vendorTabIndex then
		return false
	end

	local getCount = rawget(_G, "GetMerchantNumItems")
	local getLink  = rawget(_G, "GetMerchantItemLink")
	if type(getCount) ~= "function" or type(getLink) ~= "function" then return false end
	local okCount, num = pcall(getCount)
	if not okCount or type(num) ~= "number" then
		ChestAdvisor.vendorWalked = 0
		return false
	end

	-- The judgement context, read ONCE per refresh and never cached across one — the
	-- same "a spec change must be picked up by the next refresh" rule the quest and
	-- bag surfaces follow, and the same reads they make.
	local spec = buildSpec()
	local wornLinks = readWornLinks()
	local offHandSpec, mainHandLoc, wornOffLoc = nil, nil, nil
	if Verdict and type(Verdict.offHandGate) == "function" then
		offHandSpec = readOffHandSpec()
		local ml = wornLinks[16]
		if ml then mainHandLoc = equipLocation(itemIDOf(ml)) end
		local ol = wornLinks[17]
		if ol then wornOffLoc = equipLocation(itemIDOf(ol)) end
	end

	local shown = 0
	for i = 1, math.min(num, 12) do
		local btn = rawget(_G, ChestAdvisor.vendorButtonName(i))
		-- Only a line that actually carries an item: the client sets `hasItem` on a
		-- filled row and clears it (with a Hide) on an empty one.
		if type(btn) == "table" and btn.hasItem and type(btn.CreateTexture) == "function" then
			-- The page index the client itself put on the button (SetID), with the
			-- loop index as the fallback for a variant that does not set it.
			local index = i
			if type(btn.GetID) == "function" then
				local okId, v = pcall(btn.GetID, btn)
				if okId and type(v) == "number" and v > 0 then index = v end
			end
			local okLink, link = pcall(getLink, index)
			if okLink and type(link) == "string" and link ~= "" then
				ChestAdvisor.vendorWalked = ChestAdvisor.vendorWalked + 1
				local id = itemIDOf(link)
				local loc = type(id) == "number" and equipLocation(id) or nil
				-- The SAME judge the quest-reward walk calls, on the SAME single item
				-- reader, with the SAME pre-reads. It fails closed on everything it
				-- cannot resolve (out of scope, no role, no order, unusable), so a row
				-- it cannot judge draws no mark.
				local v = nil
				if loc ~= nil and wornSlotFor(loc) ~= nil then
					local okJudge, verdict = pcall(judgeQuestReward,
						link, loc, id, spec, wornLinks, offHandSpec, mainHandLoc, wornOffLoc)
					if okJudge then v = verdict end
				end
				if v == "UPGRADE" then
					local mark = btn.ChestAdvisorVendorMark
					if type(mark) ~= "table" then
						-- pcall'd for the same reason as the paper-doll hint: this surface
						-- is additive and must not be able to abort a scan.
						local okTex, tex = pcall(btn.CreateTexture, btn, nil, "OVERLAY", nil, 7)
						if okTex and type(tex) == "table" then
							if type(tex.SetTexture) == "function" then
								tex:SetTexture(assetPath("marker.tga"))
							end
							tex:SetSize(QUEST_ARROW_SIZE, QUEST_ARROW_SIZE)
							tex:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 1, 1)
							btn.ChestAdvisorVendorMark = tex
							mark = tex
						else
							mark = nil
						end
					end
					if type(mark) == "table" and type(mark.SetShown) == "function" then
						pcall(mark.SetShown, mark, true)
						ChestAdvisor._paintGlyph(btn, "upgrade", mark)
						-- Test + diag record. The verdict word here is the comparator's
						-- own return, not a fabrication.
						btn.__chestAdvisorVendorMarked = {
							index = index, link = link, verdict = v,
						}
						shown = shown + 1
					end
				end
			end
		end
	end
	ChestAdvisor.vendorShown = shown
	return true
end
ChestAdvisor.refreshVendorMarkers = refreshVendorMarkers

-- Test + diag access (read-only).
ChestAdvisor.vendorState = function()
	local links = {}
	for i = 1, 12 do
		local btn = rawget(_G, ChestAdvisor.vendorButtonName(i))
		local mark = type(btn) == "table" and btn.ChestAdvisorVendorMark or nil
		if type(mark) == "table" and mark.shown then
			local rec = btn.__chestAdvisorVendorMarked
			links[#links + 1] = rec and rec.link or nil
		end
	end
	return {
		shown = #links,
		links = links,
		walked = ChestAdvisor.vendorWalked,
		visible = frameIsShown(rawget(_G, "MerchantFrame")),
	}
end

-- Defer one tick (the client is mid-render when the event fires), with a generation
-- token so a burst collapses into the last one — the scheduleQuestRefresh shape.
ChestAdvisor.vendorGen = 0
ChestAdvisor._scheduleVendorRefresh = function(delay)
	ChestAdvisor.vendorGen = (ChestAdvisor.vendorGen or 0) + 1
	local myGen = ChestAdvisor.vendorGen
	local function pass()
		if myGen ~= ChestAdvisor.vendorGen then return end
		ChestAdvisor.refreshVendorMarkers()
	end
	if C_Timer and type(C_Timer.After) == "function" then
		C_Timer.After(delay or 0, pass)
	else
		pass()
	end
end

-- The event entry points. MERCHANT_SHOW / MERCHANT_UPDATE are the documented
-- lifecycle events of the merchant frame (Blizzard_APIDocumentationGenerated/
-- MerchantFrameDocumentation.lua, LiteralNames MERCHANT_SHOW / MERCHANT_UPDATE /
-- MERCHANT_CLOSED) and are the two the client's own frame re-renders on, so they are
-- what the refresh is scheduled from. MERCHANT_CLOSED and the frame's OnHide both
-- clear.
ChestAdvisor._onMerchantEvent = function()
	ChestAdvisor._scheduleVendorRefresh(0.05)
end
ChestAdvisor._onMerchantClosed = function()
	ChestAdvisor._clearVendorMarks()
end

-- Hook the merchant frame's own visibility, once, re-runnably (the pane can be
-- created lazily). HookScript, never SetScript: the client's own MerchantFrame_OnShow
-- (which opens the bags) and MerchantFrame_OnHide (which closes them) keep running.
ChestAdvisor.merchantHooked = false
ChestAdvisor._installMerchantHooks = function()
	local frame = rawget(_G, "MerchantFrame")
	if type(frame) ~= "table" or ChestAdvisor.merchantHooked then return end
	if type(frame.HookScript) ~= "function" then return end
	ChestAdvisor.merchantHooked = true
	frame:HookScript("OnShow", function()
		ChestAdvisor._scheduleVendorRefresh(0.05)
	end)
	frame:HookScript("OnHide", function()
		ChestAdvisor._clearVendorMarks()
	end)
end

-- ---- The auction surface (owner ask, Dec 21, 2026) ---------------------------
--
-- The vendor surface above judges a shop's goods on a WALK, because a
-- merchant page is twelve fixed buttons a mark can be drawn on. The auction
-- house has no such buttons — its browse list is pooled and virtualised —
-- so this surface judges on the HOVER instead: the tooltip asks
-- tooltipRowFor for a row, and a link no surface has answered is judged
-- here, once, and kept in ahTooltipRows for the rest of the visit. The
-- player asked for the verdict only ("just like to know if its an upgrade
-- to what im wearing or not"), so nothing here reads a price, draws on a
-- row, or touches the buy path.
--
-- THE JUDGE IS THE QUEST JUDGE, UNCHANGED. judgeQuestReward is the one
-- comparator entry that takes a bare link and the worn set — the vendor
-- walk calls it for exactly this shape of question — and the row it builds
-- is the row the tooltip already renders for quest rewards, so the AH line
-- and the reward line can never disagree about the same pair. The pre-reads
-- (spec, worn links, the off-hand triple) are the vendor walk's own,
-- copied line for line.
--
-- GATES, all fail-closed:
--   * The house must be OPEN (AuctionHouseFrame shown). A link hovered
--     anywhere else earns no judgement from this surface.
--   * The item must resolve to a slot the advisor judges (the vendor
--     walk's own loc/wornSlotFor guard): a potion, a herb, a recipe on the
--     AH is not gear and is never judged.
--   * The judgement itself is pcall'd by the caller in tooltipRowFor, and
--     any internal decline lands as the comparator's own UNKNOWN.
--
-- CACHING. A decided row (UPGRADE / NOT_UPGRADE / TRADE_OFF / BLOCKED) is
-- stored under the current judge epoch; servedRow and the builder's own
-- epoch check refuse it the moment gear or spec moves on. An UNKNOWN row
-- is SERVED for this hover but never STORED: an UNKNOWN is often an
-- unread (the client had not cached the item's lines when the hover
-- began), and remembering it would pin a can't-judge answer to an item
-- the next hover could judge perfectly well. The house closing drops
-- every row regardless (the OnHide hook below).
local function auctionHouseShown()
	return frameIsShown(rawget(_G, "AuctionHouseFrame"))
end

ChestAdvisor._ahRowFor = function(link)
	if type(link) ~= "string" then return nil end
	local cached = ahTooltipRows[link]
	if type(cached) == "table" then
		if cached.__epoch == ChestAdvisor._judgeEpoch then return cached end
		ahTooltipRows[link] = nil
	end
	if not auctionHouseShown() then return nil end
	local id = itemIDOf(link)
	local loc = type(id) == "number" and equipLocation(id) or nil
	if loc == nil or wornSlotFor(loc) == nil then return nil end
	local spec = buildSpec()
	local wornLinks = readWornLinks()
	local offHandSpec, mainHandLoc, wornOffLoc = nil, nil, nil
	if Verdict and type(Verdict.offHandGate) == "function" then
		offHandSpec = readOffHandSpec()
		local ml = wornLinks[16]
		if ml then mainHandLoc = equipLocation(itemIDOf(ml)) end
		local ol = wornLinks[17]
		if ol then wornOffLoc = equipLocation(itemIDOf(ol)) end
	end
	local _v, _reason, row = judgeQuestReward(
		link, loc, id, spec, wornLinks, offHandSpec, mainHandLoc, wornOffLoc)
	if type(row) ~= "table" then return nil end
	row.__epoch = ChestAdvisor._judgeEpoch
	ChestAdvisor.ahJudged = (ChestAdvisor.ahJudged or 0) + 1
	if row.verdict ~= "UNKNOWN" then ahTooltipRows[link] = row end
	return row
end

-- Test + diag access (read-only), the vendorState shape.
ChestAdvisor.ahState = function()
	local rows = 0
	for _ in pairs(ahTooltipRows) do rows = rows + 1 end
	return {
		rows = rows,
		judged = ChestAdvisor.ahJudged or 0,
		visible = auctionHouseShown(),
	}
end

-- The house closing drops every judged row, so a stale verdict can never
-- outlive the visit that produced it. HookScript, never SetScript, once —
-- the merchant installer's own discipline.
ChestAdvisor.ahHooked = false
ChestAdvisor._installAuctionHooks = function()
	local frame = rawget(_G, "AuctionHouseFrame")
	if type(frame) ~= "table" or ChestAdvisor.ahHooked then return end
	if type(frame.HookScript) ~= "function" then return end
	ChestAdvisor.ahHooked = true
	frame:HookScript("OnHide", function()
		clearAHTooltipRows()
	end)
end

-- ---- The loot-roll tooltip surface (card t_c5218d74) -------------------------
--
-- The loot-roll window is where a snap verdict matters most: the timer is
-- running and the item is not in the bags yet, so it has no bag row, no quest
-- row and no AH row — tooltipRowFor answered nil and the tooltip said nothing
-- (not even a refusal). The hover seam itself is fine: SetLootRollItem
-- dispatches through TooltipDataProcessor as Enum.TooltipDataType.Item (live:
-- Mastercraft's and TSM's Item post-calls render on the owner's roll tooltip)
-- and tip:GetItem() returns the rolled link there (live: Zygor's ItemScore
-- reads it). What was missing was a row builder — this is the auction
-- surface's pattern, second instance: the SAME quest judge on an uncached
-- link, gated on "a shown GroupLootFrame owns this link" instead of "the house
-- is open".
--
-- GATES, all fail-closed:
--   * A shown GroupLootFrame1..N must own the link (frame.rollID ->
--     GetLootRollItemLink — the roll module's own walk, LootRoll/Core.lua).
--     The same link hovered anywhere else earns no judgement from this surface.
--   * The item must resolve to a slot the advisor judges (wornSlotFor): a
--     potion, a recipe or a shirt rolled for greed stays silent, exactly as on
--     the auction surface (leg D there).
--   * When the tooltip IS a roll tooltip (its owner is a shown roll frame or a
--     child of one) and the seam cannot be read — no link, no readable rollID,
--     an unreadable GetLootRollItemLink, or item data the client has not
--     cached — the tooltip answers with the renderer's own refusal
--     ("Can't judge — …") instead of silence. The refusal row is never stored,
--     so the next hover re-reads.
--
-- CACHING. The auction surface's rule: a decided row is stored under the judge
-- epoch and served only while a shown roll frame still owns the link; an
-- UNKNOWN row is served for that hover and never stored; the roll lifecycle
-- ending (LOOT_ROLLS_COMPLETE) drops every row.
--
-- No new top-level local: the Lua 5.1 main-chunk local budget is spent (see
-- the note above _ahRowFor), so the cache and the helpers hang off the module
-- table — the same shape as _ahRowFor / ahState.
ChestAdvisor._lootRollTooltipRows = {}

ChestAdvisor._clearLootRollTooltipRows = function()
	local cache = ChestAdvisor._lootRollTooltipRows
	if type(cache) == "table" then
		for link in pairs(cache) do cache[link] = nil end
	end
end

-- NUM_GROUP_LOOT_FRAMES on the client; the roll module's own fallback/cap
-- (LootRoll/Core.lua): default 4, never walk more than 8.
ChestAdvisor._lootRollMaxFrames = function()
	local n = rawget(_G, "NUM_GROUP_LOOT_FRAMES")
	if type(n) ~= "number" or safeIsSecret(n) or n < 1 then return 4 end
	n = math.floor(n)
	if n > 8 then n = 8 end
	return n
end

ChestAdvisor._lootRollAnyShown = function()
	local n = ChestAdvisor._lootRollMaxFrames()
	for i = 1, n do
		if frameIsShown(rawget(_G, "GroupLootFrame" .. i)) then return true end
	end
	return false
end

--- The shown roll frame that owns `link`, as rollID + rolled link — or nil.
--- Every client read is pcall'd and secret-screened (the roll module's own
--- walk, LootRoll/Core.lua:89-97, 486-492).
ChestAdvisor._lootRollRollFor = function(link)
	if type(link) ~= "string" or safeIsSecret(link) then return nil end
	local getLink = rawget(_G, "GetLootRollItemLink")
	if type(getLink) ~= "function" then return nil end
	local wantID = itemIDOf(link)
	local n = ChestAdvisor._lootRollMaxFrames()
	for i = 1, n do
		local rollFrame = rawget(_G, "GroupLootFrame" .. i)
		if frameIsShown(rollFrame) then
			local okId, rollID = pcall(function() return rollFrame.rollID end)
			if okId and type(rollID) == "number" and not safeIsSecret(rollID) and rollID > 0 then
				local okLink, rolled = pcall(getLink, rollID)
				if okLink and type(rolled) == "string" and rolled ~= ""
					and not safeIsSecret(rolled) then
					if rolled == link then return rollID, rolled end
					if wantID ~= nil and itemIDOf(rolled) == wantID then return rollID, rolled end
				end
			end
		end
	end
	return nil
end

--- Is this tooltip a loot-roll tooltip? The owner the client hands the
--- tooltip is a shown GroupLootFrame or one of its children (IconFrame …) —
--- the one positive identification available when the item link itself cannot
--- be read. pcall + secret screening on every client read.
ChestAdvisor._lootRollOwnsTip = function(tip)
	if type(tip) ~= "table" or type(tip.GetOwner) ~= "function" then return false end
	local ok, owner = pcall(tip.GetOwner, tip)
	if not ok or type(owner) ~= "table" then return false end
	local n = ChestAdvisor._lootRollMaxFrames()
	for i = 1, n do
		local rollFrame = rawget(_G, "GroupLootFrame" .. i)
		if frameIsShown(rollFrame) then
			local node, depth = owner, 0
			while type(node) == "table" and depth < 5 do
				if node == rollFrame then return true end
				local gp = node.GetParent
				if type(gp) ~= "function" then break end
				local okP, parent = pcall(gp, node)
				if not okP then break end
				node, depth = parent, depth + 1
			end
		end
	end
	return false
end

--- The on-demand loot-roll row for `link`: the auction surface's builder
--- (ChestAdvisor._ahRowFor), gated on a shown roll frame instead of the house.
--- Returns the judged row or nil; never stores an UNKNOWN row.
ChestAdvisor._lootRollRowFor = function(link)
	if type(link) ~= "string" then return nil end
	local cache = ChestAdvisor._lootRollTooltipRows
	if type(cache) ~= "table" then
		cache = {}
		ChestAdvisor._lootRollTooltipRows = cache
	end
	-- Recheck live ownership FIRST: a pooled roll frame's link outlives its
	-- roll, and a cached row must not answer after the window has gone.
	local rollID, rolledLink = ChestAdvisor._lootRollRollFor(link)
	if rollID == nil then
		cache[link] = nil
		return nil
	end
	local cached = cache[link]
	if type(cached) == "table" then
		if cached.__epoch == ChestAdvisor._judgeEpoch then return cached end
		cache[link] = nil
	end
	local id = itemIDOf(link) or itemIDOf(rolledLink)
	local loc = type(id) == "number" and equipLocation(id) or nil
	if loc == nil or safeIsSecret(loc) or wornSlotFor(loc) == nil then return nil end
	local spec = buildSpec()
	local wornLinks = readWornLinks()
	local offHandSpec, mainHandLoc, wornOffLoc = nil, nil, nil
	if Verdict and type(Verdict.offHandGate) == "function" then
		offHandSpec = readOffHandSpec()
		local ml = wornLinks[16]
		if ml then mainHandLoc = equipLocation(itemIDOf(ml)) end
		local ol = wornLinks[17]
		if ol then wornOffLoc = equipLocation(itemIDOf(ol)) end
	end
	local _v, _reason, row = judgeQuestReward(
		link, loc, id, spec, wornLinks, offHandSpec, mainHandLoc, wornOffLoc)
	if type(row) ~= "table" then return nil end
	row.__epoch = ChestAdvisor._judgeEpoch
	ChestAdvisor.lootRollJudged = (ChestAdvisor.lootRollJudged or 0) + 1
	if row.verdict ~= "UNKNOWN" then cache[link] = row end
	return row
end

--- The fail-closed row for a loot-roll tooltip whose item could not be read:
--- an UNSTORED { verdict = "UNKNOWN", reason = … } row — the renderer's own
--- "Can't judge — <reason>" line — or nil when the tooltip is not a roll
--- tooltip, or the rolled item is a deliberate out-of-scope kind (a potion, a
--- recipe, a shirt) which stays silent like the auction surface's leg D.
ChestAdvisor._lootRollRefusalRow = function(tip, link)
	local owned = ChestAdvisor._lootRollOwnsTip(tip)
	if type(link) ~= "string" or safeIsSecret(link) then
		if owned then
			return { verdict = "UNKNOWN", reason = "the loot roll item could not be read" }
		end
		return nil
	end
	local rollID, rolledLink = ChestAdvisor._lootRollRollFor(link)
	if rollID == nil then
		-- The tooltip belongs to a shown roll frame, but no roll frame could
		-- be read (rollID nil/secret, GetLootRollItemLink refused, or the
		-- links disagree): the roll owns the tooltip, so say so.
		if owned and ChestAdvisor._lootRollAnyShown() then
			return { verdict = "UNKNOWN", reason = "the loot roll could not be read" }
		end
		return nil
	end
	local id = itemIDOf(link) or itemIDOf(rolledLink)
	if type(id) ~= "number" then
		return { verdict = "UNKNOWN", reason = "the loot roll item could not be read" }
	end
	local loc = equipLocation(id)
	if loc == nil then
		-- The client has not cached this item's data yet: not silent — and the
		-- refusal is retried on the next hover (the row is never stored).
		return { verdict = "UNKNOWN", reason = "the loot roll item is not cached yet" }
	end
	if safeIsSecret(loc) then
		-- A secret equip location on a restricted map reads as unreadable.
		return { verdict = "UNKNOWN", reason = "the loot roll item could not be read" }
	end
	if wornSlotFor(loc) == nil then
		-- Out of scope (potion, recipe, shirt/tabard): stay silent.
		return nil
	end
	-- A slot the advisor judges whose row did not come back: fail closed.
	return { verdict = "UNKNOWN", reason = "the loot roll item could not be judged" }
end

-- Test + diag access (read-only), the ahState shape.
ChestAdvisor.lootRollState = function()
	local rows = 0
	local cache = ChestAdvisor._lootRollTooltipRows
	if type(cache) == "table" then
		for _ in pairs(cache) do rows = rows + 1 end
	end
	local rolls = 0
	local n = ChestAdvisor._lootRollMaxFrames()
	for i = 1, n do
		if frameIsShown(rawget(_G, "GroupLootFrame" .. i)) then rolls = rolls + 1 end
	end
	return {
		rows = rows,
		judged = ChestAdvisor.lootRollJudged or 0,
		rolls = rolls,
	}
end

-- ---- Proof Inspector (Stage 1, Seam A): frozen pair snapshot ---------------
-- Own `do ... end` scope: Lua 5.1 caps a chunk at 200 locals, so zero new
-- file-level locals are added here. Captures every client read out of combat
-- once and runs the exact same comparator path as judgeQuestReward / scan.
do
	local function readItemMeta(lnk)
		local id = itemIDOf(lnk)
		local name, icon, quality, loc = nil, nil, nil, nil
		if C_Item and type(C_Item.GetItemInfo) == "function" then
			local ok, n, _, q, _, _, _, _, _, eqLoc, tex = pcall(C_Item.GetItemInfo, lnk)
			if ok then
				if type(n) == "string" and n ~= "" and not safeIsSecret(n) then name = n end
				if type(q) == "number" and not safeIsSecret(q) then quality = q end
				if type(eqLoc) == "string" and eqLoc ~= "" and not safeIsSecret(eqLoc) then loc = eqLoc end
				if not safeIsSecret(tex) and (type(tex) == "number" or (type(tex) == "string" and tex ~= "")) then
					icon = tex
				end
			end
		end
		if C_Item and type(C_Item.GetItemInfoInstant) == "function" then
			local arg = (type(id) == "number") and id or lnk
			local ok, instId, _, _, eqLoc, instIcon = pcall(C_Item.GetItemInfoInstant, arg)
			if ok then
				if id == nil and type(instId) == "number" and not safeIsSecret(instId) then id = instId end
				if loc == nil and type(eqLoc) == "string" and eqLoc ~= "" and not safeIsSecret(eqLoc) then
					loc = eqLoc
				end
				if icon == nil and not safeIsSecret(instIcon)
					and (type(instIcon) == "number" or (type(instIcon) == "string" and instIcon ~= "")) then
					icon = instIcon
				end
			end
		end
		if icon == nil and type(id) == "number" and C_Item and type(C_Item.GetItemIconByID) == "function" then
			local ok, tex = pcall(C_Item.GetItemIconByID, id)
			if ok and not safeIsSecret(tex) and (type(tex) == "number" or (type(tex) == "string" and tex ~= "")) then
				icon = tex
			end
		end
		if name == nil then
			local bracket = lnk:match("%[(.-)%]")
			if bracket and bracket ~= "" then name = bracket end
		end
		return id, name, icon, quality, loc
	end

	local function buildSpecSnapshot(models)
		local rawSpec = buildSpec()
		local snap = {}
		if type(rawSpec) == "table" then
			for k, v in pairs(rawSpec) do snap[k] = v end
		end
		local hitKind = (snap.class == "HUNTER") and "ranged" or "melee"
		local physMod = type(models) == "table" and models.Physical or nil
		if type(physMod) == "table" and type(physMod.profileFor) == "function" then
			local okP, prof = pcall(physMod.profileFor, snap)
			if okP and type(prof) == "table" and prof.ranged ~= nil then
				hitKind = prof.ranged and "ranged" or "melee"
			end
		end
		if snap.level == nil and Verdict and type(Verdict.playerLevel) == "function" then
			local okL, lv = pcall(Verdict.playerLevel, snap)
			if okL and type(lv) == "number" then snap.level = lv end
		end
		if snap.playerHitPercent == nil and Verdict and type(Verdict.playerHitPercent) == "function" then
			local okH, hv = pcall(Verdict.playerHitPercent, hitKind)
			if okH and type(hv) == "number" then snap.playerHitPercent = hv end
		end
		if snap.playerSpellHitPercent == nil and Verdict and type(Verdict.playerHitPercent) == "function" then
			local okSH, shv = pcall(Verdict.playerHitPercent, "spell")
			if okSH and type(shv) == "number" then snap.playerSpellHitPercent = shv end
		end
		if snap.playerExpertisePercent == nil and Verdict and type(Verdict.playerExpertisePercent) == "function" then
			local okE, ev = pcall(Verdict.playerExpertisePercent)
			if okE and type(ev) == "number" then snap.playerExpertisePercent = ev end
		end
		if snap.playerDefense == nil and Verdict and type(Verdict.playerDefenseSkill) == "function" then
			local okD, dv = pcall(Verdict.playerDefenseSkill)
			if okD and type(dv) == "number" then snap.playerDefense = dv end
		end
		if snap.playerWeaponSkill == nil and Verdict and type(Verdict.playerWeaponSkill) == "function" then
			local okW, wv = pcall(Verdict.playerWeaponSkill)
			if okW and type(wv) == "number" then snap.playerWeaponSkill = wv end
		end
		local pt = type(models) == "table" and models.PlayerTraits or nil
		if type(pt) == "table" and type(pt.EnrichSpec) == "function" then
			local okEn, enriched = pcall(pt.EnrichSpec, snap)
			if okEn and type(enriched) == "table" then snap = enriched end
		end
		snap._traitsSnapshot = true
		return snap
	end

	local function buildTotalsSnapshot(models, specSnapshot)
		local rawTotals = ChestAdvisor._totals()
		if type(rawTotals) ~= "table" then return nil end
		local snap = {}
		for k, v in pairs(rawTotals) do snap[k] = v end
		if type(rawTotals.truth) == "table" then
			local truthCopy = {}
			for k, v in pairs(rawTotals.truth) do truthCopy[k] = v end
			snap.truth = truthCopy
		end
		if snap.secret ~= true and type(models) == "table" then
			if snap.physical == nil and type(models.Physical) == "table"
				and type(models.Physical.ReadTotals) == "function" then
				local okP, resP = pcall(models.Physical.ReadTotals, specSnapshot)
				if okP and type(resP) == "table" then snap.physical = resP end
			end
			if snap.caster == nil and type(models.Caster) == "table"
				and type(models.Caster.ReadTotals) == "function" then
				local okC, resC = pcall(models.Caster.ReadTotals, specSnapshot)
				if okC and type(resC) == "table" then snap.caster = resC end
			end
			if snap.tank == nil and type(models.Tank) == "table"
				and type(models.Tank.ReadTotals) == "function" then
				local okT, resT = pcall(models.Tank.ReadTotals, specSnapshot)
				if okT and type(resT) == "table" then snap.tank = resT end
			end
		end
		return snap
	end

	local function evalWeaponSlot(slotNum, isOffHandSlot, isOffHandWeapon, link, itemID, equipLoc,
		candLines, canUseV, wornLinks, offHandSpec, mainHandLoc, wornOffLoc, specSnapshot, totalsSnapshot)
		local wLink = wornLinks[slotNum]
		local wLines = wLink and itemLines(wLink) or nil
		local wFilled = (wLink ~= nil) or pairSlotFilled(slotNum)
		local wNotes = nil
		local ctx = nil
		if isOffHandSlot then
			if isOffHandWeapon and Verdict and type(Verdict.offHandGate) == "function" then
				local ohDecline = Verdict.offHandGate(equipLoc, wornOffLoc, mainHandLoc, offHandSpec)
				if ohDecline ~= nil then
					return ChestAdvisor._offHandGateVerdict(ohDecline), ohDecline, nil, wLink, wLines, wFilled, nil, nil, nil
				end
			end
			ctx = { offHand = true }
		else
			local wdecline = (Verdict and type(Verdict.weaponGate) == "function")
				and Verdict.weaponGate(equipLoc, wornOffLoc, offHandSpec) or nil
			if wdecline ~= nil then
				if wdecline ~= Verdict.REASON.W0 then
					return "UNKNOWN", wdecline, nil, wLink, wLines, wFilled, nil, nil, nil
				end
				local ohLink = wornLinks[17]
				local ohLines = ohLink and itemLines(ohLink) or nil
				local side, failV, failR, notes, meta = ChestAdvisor._twoHandCombinedWorn(
					wLink ~= nil, wLines, true, ohLines, wornOffLoc)
				if failV ~= nil then
					return failV, failR, nil, wLink, wLines, wFilled, nil, nil, nil
				end
				wLines = side
				wFilled = true
				wNotes = notes
				if meta ~= nil and meta.shieldSetAside == true then
					ctx = {
						candLoc = equipLoc,
						shieldSetAside = true,
						setAsideLines = meta.setAsideLines,
					}
				end
			end
			if ctx == nil and wNotes == nil and Verdict and type(Verdict.offHandHoldsWeapon) == "function"
				and (Verdict.offHandHoldsWeapon(offHandSpec) or Verdict.offHandHoldsWeapon(specSnapshot)) then
				local ohLink = wornLinks[17]
				ctx = {
					offFilled = (ohLink ~= nil) or pairSlotFilled(17),
					offLines = ohLink and itemLines(ohLink) or nil,
				}
			end
		end
		if canUseV ~= true then
			if canUseV == false then
				local ceReason = Verdict.cannotEquipReason(candLines, specSnapshot)
				if type(Verdict.cannotEquipLevel) == "function"
					and Verdict.cannotEquipLevel(candLines, specSnapshot) ~= nil then
					return "BLOCKED", ceReason, nil, wLink, wLines, wFilled, nil, ctx, wNotes
				end
				return "UNKNOWN", ceReason, nil, wLink, wLines, wFilled, nil, ctx, wNotes
			elseif safeIsSecret(canUseV) then
				return "UNKNOWN", "the client returned the secret-value sentinel", nil, wLink, wLines, wFilled, nil, ctx, wNotes
			end
			return "UNKNOWN", "the client could not classify this weapon", nil, wLink, wLines, wFilled, nil, ctx, wNotes
		end
		local api = apiBySideOf(itemID, wLink and itemIDOf(wLink) or nil)
		local v, r, d
		if Verdict and type(Verdict.compareWeapon) == "function" then
			v, r, d = Verdict.compareWeapon(
				candLines, wLines, wFilled, specSnapshot, canUseV, api, ctx, totalsSnapshot)
		else
			v, r = Verdict.compareDPS(
				Verdict.weaponNumbers(candLines),
				wLink and Verdict.weaponNumbers(wLines) or nil,
				wFilled,
				specSnapshot)
		end
		if type(d) == "table" and d.shieldGiveUp ~= nil then
			wNotes = nil
		elseif type(r) == "string" and wNotes ~= nil then
			for _, n in ipairs(wNotes) do
				r = r .. " " .. n
			end
		end
		return v, r, d, wLink, wLines, wFilled, api, ctx, wNotes
	end

	ChestAdvisor._inspectPair = function(link, slotOverride)
		if totalsCombatNow() then
			return nil, "in_combat", "Finish combat to inspect a new item."
		end
		if safeIsSecret(link) or type(link) ~= "string" or link == "" then
			return nil, "invalid_link", "No valid item link to inspect."
		end
		local itemID, name, icon, quality, equipLoc = readItemMeta(link)
		local invSlot = (type(equipLoc) == "string" and equipLoc ~= "") and wornSlotFor(equipLoc) or nil
		if invSlot == nil then
			return nil, "not_equippable", "This item is not equippable gear."
		end

		local mp = rawget(_G, "MightiePack")
		local models = type(mp) == "table" and mp.Models or nil
		local specSnapshot = buildSpecSnapshot(models)
		local totalsSnapshot = buildTotalsSnapshot(models, specSnapshot)
		local wornLinks = readWornLinks()

		local offHandSpec, mainHandLoc, wornOffLoc = nil, nil, nil
		if Verdict and type(Verdict.offHandGate) == "function" then
			offHandSpec = readOffHandSpec()
			local ml = wornLinks[16]
			if ml then
				local mid = itemIDOf(ml)
				if type(mid) == "number" then mainHandLoc = equipLocation(mid) end
			end
			local ol = wornLinks[17]
			if ol then
				local oid = itemIDOf(ol)
				if type(oid) == "number" then wornOffLoc = equipLocation(oid) end
			end
		end

		local isWeapon = Verdict
			and type(Verdict.WEAPON_TOKENS) == "table"
			and Verdict.WEAPON_TOKENS[equipLoc] == true
		local isOffHandWeapon = false
		if not isWeapon and type(equipLoc) == "string"
			and type(Verdict.OFF_HAND_WEAPON_TOKENS) == "table"
			and Verdict.OFF_HAND_WEAPON_TOKENS[equipLoc] == true
			and type(Verdict.offHandHoldsWeapon) == "function" then
			isOffHandWeapon = Verdict.offHandHoldsWeapon(offHandSpec)
				or Verdict.offHandHoldsWeapon(specSnapshot)
		end
		if isOffHandWeapon then isWeapon = true end

		local dualSlots = nil
		if equipLoc == "INVTYPE_FINGER" then
			dualSlots = {
				{ slot = 11, label = "Ring 1", wornLink = wornLinks[11] },
				{ slot = 12, label = "Ring 2", wornLink = wornLinks[12] },
			}
		elseif equipLoc == "INVTYPE_TRINKET" then
			dualSlots = {
				{ slot = 13, label = "Trinket 1", wornLink = wornLinks[13] },
				{ slot = 14, label = "Trinket 2", wornLink = wornLinks[14] },
			}
		elseif equipLoc == "INVTYPE_WEAPON"
			and Verdict and type(Verdict.offHandHoldsWeapon) == "function"
			and (Verdict.offHandHoldsWeapon(offHandSpec) or Verdict.offHandHoldsWeapon(specSnapshot)) then
			dualSlots = {
				{ slot = 16, label = "Main Hand", wornLink = wornLinks[16] },
				{ slot = 17, label = "Off Hand", wornLink = wornLinks[17] },
			}
		end

		local overrideSlot = nil
		if dualSlots ~= nil and type(slotOverride) == "number" then
			if slotOverride == dualSlots[1].slot or slotOverride == dualSlots[2].slot then
				overrideSlot = slotOverride
			end
		end

		local candLines = itemLines(link)
		local canUseV = canUse(itemID)
		local targetSlot = invSlot
		local wornLnk, wornLines, wornFilled, apiBySide, wctx, w0Notes = nil, nil, false, nil, nil, nil
		local verdict, reason, detail = nil, nil, nil

		if isWeapon then
			if isOffHandWeapon then
				targetSlot = 17
				verdict, reason, detail, wornLnk, wornLines, wornFilled, apiBySide, wctx, w0Notes =
					evalWeaponSlot(17, true, true, link, itemID, equipLoc, candLines, canUseV,
						wornLinks, offHandSpec, mainHandLoc, wornOffLoc, specSnapshot, totalsSnapshot)
			elseif overrideSlot ~= nil then
				targetSlot = overrideSlot
				verdict, reason, detail, wornLnk, wornLines, wornFilled, apiBySide, wctx, w0Notes =
					evalWeaponSlot(targetSlot, targetSlot == 17, false, link, itemID, equipLoc, candLines, canUseV,
						wornLinks, offHandSpec, mainHandLoc, wornOffLoc, specSnapshot, totalsSnapshot)
			else
				targetSlot = invSlot
				verdict, reason, detail, wornLnk, wornLines, wornFilled, apiBySide, wctx, w0Notes =
					evalWeaponSlot(invSlot, false, false, link, itemID, equipLoc, candLines, canUseV,
						wornLinks, offHandSpec, mainHandLoc, wornOffLoc, specSnapshot, totalsSnapshot)
				if equipLoc == "INVTYPE_WEAPON" and dualSlots ~= nil and w0Notes == nil and canUseV == true then
					local ohLink = wornLinks[17]
					if ohLink ~= nil and ohLink ~= wornLnk
						and (wornOffLoc == "INVTYPE_WEAPON" or wornOffLoc == "INVTYPE_WEAPONOFFHAND") then
						local ov, oreason, oarb, owLink, owLines, owFilled, oApi, oCtx =
							evalWeaponSlot(17, true, false, link, itemID, equipLoc, candLines, canUseV,
								wornLinks, offHandSpec, mainHandLoc, wornOffLoc, specSnapshot, totalsSnapshot)
						local win = pairFoldJudgements(
							{ v = verdict, r = reason, det = detail, link = wornLnk, lines = wornLines, slot = invSlot },
							{ v = ov, r = oreason, det = oarb, link = owLink, lines = owLines, slot = 17 },
							candLines, specSnapshot)
						if win.slot == 17 then
							targetSlot = 17
							verdict, reason, detail = ov, oreason, oarb
							wornLnk, wornLines, wornFilled, apiBySide, wctx = owLink, owLines, owFilled, oApi, oCtx
						end
					end
				end
			end
		else
			local offHandDecline = nil
			if Verdict and type(Verdict.offHandGate) == "function" then
				offHandDecline = Verdict.offHandGate(equipLoc, wornOffLoc, mainHandLoc, offHandSpec)
			end
			if offHandDecline ~= nil then
				verdict, reason = ChestAdvisor._offHandGateVerdict(offHandDecline), offHandDecline
			elseif specSnapshot.order == nil then
				local roleLabel = specSnapshot.role
				if roleLabel == nil or roleLabel == "class" then
					verdict, reason = "UNKNOWN",
						"No role resolved for this class — choose your role in Settings (Gear for)."
				else
					verdict, reason = "UNKNOWN", "no stat order resolved for this character"
				end
			elseif overrideSlot ~= nil then
				targetSlot = overrideSlot
				wornLnk = wornLinks[targetSlot]
				if not wornLnk and pairSlotFilled(targetSlot) then
					verdict, reason = "UNKNOWN", PAIR_UNREADABLE_REASON
				else
					wornLines = wornLnk and itemLines(wornLnk) or nil
					wornFilled = wornLnk ~= nil
					apiBySide = apiBySideOf(itemID, wornLnk and itemIDOf(wornLnk) or nil)
					verdict, reason, detail = Verdict.evaluate(
						{ canUse = canUseV, line = candLines },
						{ line = wornLines },
						specSnapshot,
						apiBySide,
						slotWord(targetSlot, equipLoc),
						totalsSnapshot
					)
				end
			elseif PAIR_SLOTS[equipLoc] ~= nil then
				local pair = PAIR_SLOTS[equipLoc]
				local s1, s2 = pair[1], pair[2]
				local l1, l2 = wornLinks[s1], wornLinks[s2]
				if not l1 or not l2 then
					if (not l1 and pairSlotFilled(s1)) or (not l2 and pairSlotFilled(s2)) then
						targetSlot = (not l1 and pairSlotFilled(s1)) and s1 or s2
						verdict, reason = "UNKNOWN", PAIR_UNREADABLE_REASON
					else
						targetSlot = (not l1) and s1 or s2
						wornLnk = nil
						wornLines = nil
						wornFilled = false
						apiBySide = apiBySideOf(itemID, nil)
						verdict, reason, detail = Verdict.evaluate(
							{ canUse = canUseV, line = candLines },
							{ line = nil },
							specSnapshot,
							apiBySide,
							slotWord(targetSlot, equipLoc),
							totalsSnapshot
						)
					end
				else
					local l1Lines = itemLines(l1)
					local l2Lines = itemLines(l2)
					if pairBothUnreadable(l1Lines, l1, l2Lines, l2) then
						targetSlot = s1
						verdict, reason = "UNKNOWN", PAIR_UNREADABLE_REASON
					elseif pairMemberReadable(l1Lines, l1) and pairMemberReadable(l2Lines, l2) then
						local aapi = apiBySideOf(itemID, itemIDOf(l1))
						local av, ar, adet = Verdict.evaluate(
							{ canUse = canUseV, line = candLines },
							{ line = l1Lines },
							specSnapshot,
							aapi,
							slotWord(s1, equipLoc),
							totalsSnapshot
						)
						local bapi = apiBySideOf(itemID, itemIDOf(l2))
						local bv, br, bdet = Verdict.evaluate(
							{ canUse = canUseV, line = candLines },
							{ line = l2Lines },
							specSnapshot,
							bapi,
							slotWord(s2, equipLoc),
							totalsSnapshot
						)
						local win = pairFoldJudgements(
							{ v = av, r = ar, det = adet, link = l1, lines = l1Lines, slot = s1 },
							{ v = bv, r = br, det = bdet, link = l2, lines = l2Lines, slot = s2 },
							candLines, specSnapshot)
						targetSlot = win.slot
						wornLnk = win.link
						wornLines = win.lines
						wornFilled = true
						apiBySide = (win.slot == s1) and aapi or bapi
						verdict, reason, detail = win.v, win.r, win.det
					else
						local v12 = Verdict.evaluate(
							{ canUse = true, line = l1Lines },
							{ line = l2Lines },
							specSnapshot,
							nil,
							nil,
							totalsSnapshot
						)
						if v12 == "UPGRADE" then
							targetSlot, wornLnk, wornLines = s2, l2, l2Lines
						else
							targetSlot, wornLnk, wornLines = s1, l1, l1Lines
						end
						wornFilled = true
						apiBySide = apiBySideOf(itemID, itemIDOf(wornLnk))
						verdict, reason, detail = Verdict.evaluate(
							{ canUse = canUseV, line = candLines },
							{ line = wornLines },
							specSnapshot,
							apiBySide,
							slotWord(targetSlot, equipLoc),
							totalsSnapshot
						)
					end
				end
			else
				targetSlot = invSlot
				wornLnk = wornLinks[targetSlot]
				wornLines = wornLnk and itemLines(wornLnk) or nil
				wornFilled = (wornLnk ~= nil) or pairSlotFilled(targetSlot)
				apiBySide = apiBySideOf(itemID, wornLnk and itemIDOf(wornLnk) or nil)
				verdict, reason, detail = Verdict.evaluate(
					{ canUse = canUseV, line = candLines },
					{ line = wornLines },
					specSnapshot,
					apiBySide,
					slotWord(targetSlot, equipLoc),
					totalsSnapshot
				)
			end
		end

		local wornName, wornIcon = nil, nil
		if type(wornLnk) == "string" and wornLnk ~= "" then
			local _, wn, wi = readItemMeta(wornLnk)
			wornName = wn or itemNameOf(wornLnk)
			wornIcon = wi
		end

		local parsed = nil
		if Verdict and type(Verdict.parsePairSnapshot) == "function" then
			parsed = Verdict.parsePairSnapshot(candLines, wornLines, apiBySide)
		end

		local weaponMeta = nil
		if isWeapon and Verdict and type(Verdict.weaponType) == "function" then
			local candSlot, candFamily = Verdict.weaponType(candLines)
			local _, wornFamily = Verdict.weaponType(wornLines)
			weaponMeta = {
				is2H = (candSlot == "two-hand"),
				eqIsDagger = (wornFamily == "dagger"),
				candIsDagger = (candFamily == "dagger"),
				isOffHand = (targetSlot == 17),
			}
		end

		local sw = slotWord(targetSlot, equipLoc)
		return {
			link = link,
			itemID = itemID,
			name = name,
			icon = icon,
			quality = quality,
			equipLoc = equipLoc,
			slot = targetSlot,
			slotWord = sw,
			dualSlots = dualSlots,
			wornLink = wornLnk,
			wornName = wornName,
			wornIcon = wornIcon,
			candLines = candLines,
			wornLines = wornLines,
			wornSlotFilled = wornFilled,
			apiBySide = apiBySide,
			candStats = parsed and parsed.candStats or nil,
			eqStats = parsed and parsed.eqStats or nil,
			wornEnchant = parsed and parsed.wornEnchant or nil,
			setPlan = parsed and parsed.plan or nil,
			candProc = parsed and parsed.candProc or nil,
			candUnknown = parsed and parsed.candUnknown or nil,
			weaponMeta = weaponMeta,
			wctx = wctx,
			w0Notes = w0Notes,
			isWeapon = isWeapon,
			spec = specSnapshot,
			totals = totalsSnapshot,
			verdict = verdict,
			reason = reason,
			detail = detail,
			capturedAt = (type(GetTime) == "function") and GetTime() or 0,
		}
	end
end

-- Fold (MightiePack Touchstone module): deferred to ChestAdvisor.Enable(),
-- then re-attempted on every scan event (the frames are created lazily).

-- ---- Toast (t_632f27e9): the "Upgrade found!" notification layer -------------
--
-- PRESENTATION ONLY. The toast consumes the SAME UPGRADE verdict set the marker
-- reads (verdicts[link].verdict == "UPGRADE", written by the scan below) and adds
-- NO evaluation of its own: no second comparator, no second eligibility read. The
-- scan's hard CanUseItem gate (the canUse() helper above, and Verdict's own gate
-- 3) therefore carries into the toast for free — an item the character cannot use
-- never reaches an UPGRADE verdict, so it never reaches the toast (AC-E2). The
-- toast must NOT be built on a raw item read: it is built on the verdict row.
--
-- THE TRAP this layer exists to defeat (the card's ⚠): ChestAdvisor.scan() runs
-- on PLAYER_LOGIN, PLAYER_ENTERING_WORLD, BAG_UPDATE_DELAYED and
-- PLAYER_EQUIPMENT_CHANGED, plus the bag-open refresh hooks — every inventory
-- touch re-scans. A toast fired on "is there an UPGRADE?" would pop forever. So:
--   * DEDUPE — one toast per item per session, keyed by the item's hyperlink (the
--     same identity the verdicts table is keyed by). A rescan yielding the same
--     verdict is silent.
--   * NO LOGIN WALL — the first scan of a session establishes the baseline: it
--     seeds the dedupe set with whatever is already UPGRADE and toasts nothing. A
--     player who logs in with upgrades already in the bags sees no toast; the
--     arrows are already there. (Stated choice, per the card.)
--   * COALESCE — several upgrades at once become a queued ROTATION of the mock's
--     single-item toast, TOAST_MAX deep. Chosen over a "3 upgrades found!"
--     aggregate because the mock shows ONE item with its icon: a rotation keeps
--     the icon+name and never silently hides which items they are. The tail past
--     TOAST_MAX is a stated drop, counted (toastDropped / toastState), not hidden.
--
-- No new art (AC-H): the panel is a plain BackdropTemplate wearing the
-- pack's flat WHITE8x8 kit (audit Bruce-V3 retired the client's
-- UI-Tooltip nine-slice it shipped with), the icon is the item's real
-- client icon (C_Item.GetItemIconByID), and the arrow overlay reuses
-- the existing marker.tga — the same visual grammar as the slot marker.
-- The toast is its own scope (Lua 5.1 main-chunk local cap is 200).
-- Scan and /up toast bind the two functions published at the bottom.
do
local function initToastSurface()
local TOAST_W, TOAST_H = 300, 78     -- the mock's "roughly 300x75"
local TOAST_Y = -140                 -- upper-middle, in the level-up banner family
local TOAST_ICON  = 34
local TOAST_ARROW = 16               -- marker.tga is a 16x16 texture
local TOAST_MAX   = 3                -- queued single-item toasts per batch
local TOAST_HEADER = "Upgrade found!"
local TOAST_FALLBACK_SUB = "Better item in your bags"
local TOAST_FALLBACK_ICON = "Interface\\Icons\\INV_Misc_Bag_08"
-- Resolved where the texture is set, like every other marker path here.
-- The item name is neutral text (white) and the sub line keeps the mock's ruled
-- green — neither is Touchstone's own chrome. The one ACCENT lives on the TOAST
-- table above; these two are what is left of the mock's own palette.
local TOAST_NEUTRAL = { 1, 1, 1 }
local TOAST_GOOD = { 0.33, 1.0, 0.33 }

-- ---- U3 (card t_cf2ad83c): the toast's own knobs ------------------------------
--
-- Grouped into ONE table rather than a dozen file-locals: Lua 5.1 caps a chunk at
-- 200 locals and this module is already close to it, so a new top-level local is
-- a scarce resource. Tune here.
--
--   accent      — U3/6, the ONE accent. The audit flagged THREE palettes in play
--                 (the tooltip's green-on-grey, the window's gold, chat's orange).
--                 The window's gold is the product's established identity, so
--                 the toast's border and its "Upgrade found!" header take it. The
--                 item NAME stays the client's white and the sub line keeps the
--                 ruled green, so the mock's layout is not repainted. The value
--                 is hard-coded rather than read from StatForge.Colors.accent
--                 because this module takes NO runtime dependency on the host
--                 core — it is the same #DAB05D triple Constants.lua publishes.
--   fadeIn/Out  — U3/1, the animation durations (seconds).
--   slide       — U3/1, px the panel travels while fading in.
--   tick        — U3/2, the lifetime countdown's resolution. Short, so it bounds
--                 how long a toast may outlive its stated lifetime.
local TOAST = {
	accent = { 0.855, 0.690, 0.365 },   -- #DAB05D, the window's own accent
	-- Fold: the toast's timing is the module's shipped contract (and what
	-- tests/toast_test_spec.lua + tests/toast_trace_spec.lua grade), so the
	-- vendored copy keeps its own fade-in/fade-out lengths.
	fadeIn = 0.18,
	fadeOut = 0.25,
	slide = 18,
	tick = 0.25,
}

-- The persisted setting lives on the EXISTING per-character SavedVariables store
-- (AC-E: do not add a new store). Default ON — a missing key reads as ON.
-- Fold: 3.5 s is the lifetime this module ships and the one its specs
-- measure. Upstream's own default (6 s) is a different panel; the
-- player-facing number stays the fold's.
local TOAST_DEFAULTS = { enabled = true, lifetime = 3.5 }
local function toastIsEnabled()
	local t = ChestAdvisorDB and ChestAdvisorDB.toast
	if type(t) ~= "table" then return TOAST_DEFAULTS.enabled end
	return t.enabled ~= false          -- only an explicit `false` disables
end

-- The toast's lifetime in seconds. TOAST_DEFAULTS.lifetime is the default; the
-- persisted `ChestAdvisorDB.toast.lifetime` overrides it, clamped to 1..30 so a
-- hand-edited SavedVariables file cannot park the panel on screen for a whole
-- session or flash it for one frame. THE ONLY CLAMP: `toastClampLifetime` below
-- is the one implementation, and both readers of the setting go through it —
-- `toastLifetime` (the display path) and the `/up toast lifetime` setter (card
-- t_d88b7f28, item 4). A typed value and a hand-edited one therefore cannot
-- disagree, and the setter cannot write an unclamped number. A non-number
-- (including NaN) falls back to the default.
local TOAST_LIFETIME_MIN, TOAST_LIFETIME_MAX = 1, 30
local function toastClampLifetime(v)
	if type(v) ~= "number" or v ~= v then return TOAST_DEFAULTS.lifetime end
	if v < TOAST_LIFETIME_MIN then return TOAST_LIFETIME_MIN end
	if v > TOAST_LIFETIME_MAX then return TOAST_LIFETIME_MAX end
	return v
end
local function toastLifetime()
	local t = ChestAdvisorDB and ChestAdvisorDB.toast
	local v = type(t) == "table" and rawget(t, "lifetime") or nil
	return toastClampLifetime(v)
end

local toastFrame = nil
local toastActive = false            -- a toast is displayed with its timer pending
local toastQueue = {}
local toastSeenFirstScan = false     -- the login-baseline gate
local toastDropped = 0               -- tail items past TOAST_MAX in the last batch
local toastedLinks = {}              -- link -> true, told this session
local toastBaselineLinks = {}        -- links present on the first scan, upgrade or not
local toastFired = 0                 -- count of toasts actually drawn (test/diag)

-- ---- U3 state (card t_cf2ad83c) ------------------------------------------------
-- Grouped into ONE table for the same reason TOAST is: Lua 5.1 caps a chunk at 200
-- locals and this module sits right under it. `toastRT` is the toast's live
-- runtime state; `toastFrame`/`toastActive`/`toastQueue` above are the pre-existing
-- ones and are left alone.
--
--   current      — the item ON SCREEN (dismiss/open need its link)
--   hovered      — the mouse is over the panel (U3/2)
--   lifetimeLeft — seconds remaining; frozen while hovered
--   held         — items deferred by combat lock (U3/5)
--   deferred     — at least one item is held for PLAYER_REGEN
--   fadeIn/Out   — the two animation groups, built once
--   ticker       — the lifetime countdown's ticker handle
--   afterId      — the lifetime countdown's After-chain generation (card
--                  t_d88b7f28, item 5): the client's NewTicker-less fallback,
--                  cancelled by bumping this number
local toastRT = {
	current = nil, hovered = false, lifetimeLeft = 0,
	held = {}, deferred = false,
	fadeIn = nil, fadeOut = nil, ticker = nil, afterId = 0,
	-- t_fe7a636a: the show's deadline in the client's own clock, and
	-- the counters for the repairs below. `deadline` is refreshed by the
	-- countdown every tick, so a finish step can require that the
	-- configured lifetime really elapsed instead of trusting whichever
	-- animation callback arrived.
	deadline = nil, fadeArmedAt = nil, lastTickPrinted = nil,
	revived = 0, alphaRestored = 0,
	-- t_4bae0617: the measurement. `shownAt` is GetTime() at the show;
	-- showMs and lastEnd are the measured on-screen time and the word
	-- for how that show ended (nil until one has).
	shownAt = nil, showMs = nil, lastEnd = nil,
}

-- Stop whichever countdown driver is running. ONE stop path, used by arming, by
-- expiry, by a finish and by the right-click dismissal, so a rotation (a new
-- showId while the old toast is up) cannot leave two drivers running.
-- Defined HERE, above the frame builder, because the click handler below calls it
-- at click time and a Lua local declared later in the chunk is not in scope for a
-- closure compiled earlier (it would silently be a global).
local function toastStopTimer()
	if type(toastRT.ticker) == "table" and type(toastRT.ticker.Cancel) == "function" then
		pcall(toastRT.ticker.Cancel, toastRT.ticker)
	end
	toastRT.ticker = nil
	-- An After callback cannot be un-scheduled, so the fallback chain below is
	-- cancelled by GENERATION: a pending step compares its own id with the live
	-- one and returns without rescheduling. Bumping the id is the cancel.
	toastRT.afterId = (toastRT.afterId or 0) + 1
end

-- ---- t_fe7a636a: the toast's own trace ---------------------------------
--
-- A toast can end from the countdown, the fade-out group's OnFinished,
-- that group's fallback timer, a right-click, or a scan that runs while
-- one is up. A tester who reports "it is a flash" leaves exactly one
-- question: WHICH transition ran early. This prints all of them with the
-- client's own clock (GetTime, three decimals). It is OFF until
-- /up toastdebug turns it on, and it writes nothing until then.
--
-- Vocabulary, one line per transition, `t=` always last:
--   show id=<n>                      showToastItem starts drawing
--   shown id=<n> alpha=<a>           after f:Show()
--   fadeIn play id=<n>               the fade-in group was played
--   animation finished: group=<fadeIn|fadeOut> id=<n> fadeFor=<nil|id>
--   tick id=<n> left=<seconds>       at most once per second
--   expire id=<n> reason=<timer|dismiss|rescan|other>
--   finish id=<n> reason=<fadeOnFinished|fadeTimer|dismiss|rescan>
--      lifeLeft=<seconds>
-- plus what the fix adds, so a flash is diagnosed from the text:
--   finish refused: id=<n> reason=<r> left=<seconds>
--   alpha restore id=<n> was=<a>     the fade-in left the panel at 0
--   revive id=<n> left=<seconds>     a hidden panel was shown again
local TRACE = { on = false, buf = {}, max = 80 }
function TRACE.now()
	if type(GetTime) == "function" then
		local ok, t = pcall(GetTime)
		if ok and type(t) == "number" then return t end
	end
	return 0
end
function TRACE.fmt(num)
	return string.format("%.3f", tonumber(num) or 0)
end
function TRACE.sec(num)
	return string.format("%.2f", tonumber(num) or 0)
end
function TRACE.line(msg, at)
	if not TRACE.on then return end
	local line = tostring(msg) .. " t=" .. TRACE.fmt(at or TRACE.now())
	TRACE.buf[#TRACE.buf + 1] = line
	while #TRACE.buf > TRACE.max do table.remove(TRACE.buf, 1) end
	-- Straight to the chat frame: this is a raw trace a tester copies
	-- back, not one of the addon's own messages, so it carries no
	-- "Touchstone:" wrapper and no colour on the payload.
	if DEFAULT_CHAT_FRAME and type(DEFAULT_CHAT_FRAME.AddMessage) == "function" then
		pcall(DEFAULT_CHAT_FRAME.AddMessage, DEFAULT_CHAT_FRAME,
			"|cff66fcf1toast debug|r " .. line)
	elseif type(print) == "function" then
		pcall(print, "toast debug " .. line)
	end
end
-- The switch behind /up toastdebug: `on|off|dump`, and a bare call
-- toggles. Turning it ON clears the buffer, so the lines a tester reads
-- back describe the toast they are about to raise and not an old one.
ChestAdvisor.toastDebug = function(mode)
	local m = type(mode) == "string" and mode:lower() or ""
	if m == "dump" then
		if #TRACE.buf == 0 then
			return true, "no trace lines yet — /up toastdebug on, then /up toasts"
		end
		return true, table.concat(TRACE.buf, "\n")
	end
	if m == "on" then
		TRACE.on = true
		TRACE.buf = {}
	elseif m == "off" then
		TRACE.on = false
	else
		TRACE.on = not TRACE.on
		if TRACE.on then TRACE.buf = {} end
	end
	return true, "toast debug is " .. (TRACE.on and "ON" or "off")
		.. " — /up toasts raises one; /up toastdebug dump prints the last "
		.. tostring(TRACE.max) .. " lines"
end

local drawToast, advanceToast, showToastItem, toastFinishShow, toastMeasure
toastMeasure = function()
	if type(toastRT.shownAt) ~= "number" or type(GetTime) ~= "function" then
		return nil
	end
	local ok, now = pcall(GetTime)
	if not ok or type(now) ~= "number" then return nil end
	return math.floor((now - toastRT.shownAt) * 1000 + 0.5)
end

-- ---- The toast emit point (host seam) -------------------------------------
--
-- The toast is the one surface a host cannot observe: it appears, plays and
-- leaves entirely inside this block, and a host that wants to trace it (a
-- pack logging why a toast ended early) has no way in. This is that way in,
-- and it is the whole of it: one callback, the two transitions the panel has,
-- and nothing else. Unclaimed — no host called OnToast — emitToast returns on
-- its first line and no branch below changes what the toast does.
--
-- `phase = "show"`  fires when an item is actually ON SCREEN (after Show, the
--                   same point toastFired counts), with link / id / name;
-- `phase = "end"`   fires when it leaves, with a `reason`:
--                   "lifetime" (the countdown expired — the normal end),
--                   "fade" (the fade-out finished first), "dismiss" (the
--                   right-click), "expired-unfinished" (a lifetime that had
--                   already run out when the next scan looked).
--
-- A host callback must never break the toast: it runs under pcall, and after
-- the first error this block stops calling it for the session (a trace hook
-- that throws on every toast would otherwise turn a cosmetic problem into a
-- scanner that errors once per item).
local toastHook = nil
local toastHookFailed = false

local function emitToast(phase, payload)
	if toastHook == nil or toastHookFailed then return end
	local ok = pcall(toastHook, payload)
	if not ok then toastHookFailed = true end
end

--- Observe the toast. `fn` is called with one table per transition (see
--- above); `nil` removes the observer. Returns true when the call is accepted.
--- One observer, not a list: this is the pack's trace, not an event bus.
function ChestAdvisor.OnToast(fn)
	if fn == nil then
		toastHook = nil
		toastHookFailed = false
		return true
	end
	if type(fn) ~= "function" then return false end
	toastHook = fn
	toastHookFailed = false
	return true
end

-- The persisted position (U3/4). Same discipline as the window's own
-- savePosition/restorePosition in UI.lua: store only NUMBERS, because the
-- client's own GetPoint returns a Frame as its 2nd value and SavedVariables
-- cannot serialize a frame. A missing key leaves the default anchor in place.
local TOAST_POS_DEFAULT = { point = "TOP", x = 0, y = TOAST_Y }
local function saveToastPosition()
	if not (toastFrame and ChestAdvisorDB) then return end
	-- Only ever save a REAL anchor. The slide animation is a Translation applied
	-- at draw time; it never rewrites the frame's own point, so the point read
	-- here is always the resting one. (An earlier version of this function also
	-- bailed while a toast was on screen — which made a drag DURING a toast
	-- unsaveable, i.e. exactly when the player is most likely to move it.)
	local p = toastFrame:GetPoint()
	if type(p) == "string" and type(toastFrame.x) == "number"
		and type(toastFrame.y) == "number" then
		ChestAdvisorDB.toast = ChestAdvisorDB.toast or {}
		ChestAdvisorDB.toast.pos = { point = toastFrame.point or p,
			x = toastFrame.x, y = toastFrame.y }
	end
end

local function applyToastPosition(f)
	local pos = ChestAdvisorDB and ChestAdvisorDB.toast
		and ChestAdvisorDB.toast.pos or nil
	local point = type(pos) == "table" and type(pos.point) == "string"
		and pos.point or TOAST_POS_DEFAULT.point
	local x = (type(pos) == "table" and type(pos.x) == "number")
		and pos.x or TOAST_POS_DEFAULT.x
	local y = (type(pos) == "table" and type(pos.y) == "number")
		and pos.y or TOAST_POS_DEFAULT.y
	f:ClearAllPoints()
	-- The saved point always names UIParent as the reference, exactly like the
	-- default. A saved point is one of the client's own point tokens; an
	-- unrecognised one would raise inside SetPoint, so it is validated by the
	-- same pcall the rest of this file uses for client-optional surfaces.
	local ok = pcall(f.SetPoint, f, point, UIParent, point, x, y)
	if not ok then pcall(f.SetPoint, f, "TOP", UIParent, "TOP", 0, TOAST_Y) end
	f.point, f.x, f.y = point, x, y
end

-- The item's name for the toast. C_Item.GetItemInfo first (the client's answer);
-- the hyperlink's own bracket text as the fallback — never a fabricated name.
local function toastName(link)
	if C_Item and type(C_Item.GetItemInfo) == "function" then
		local ok, name = pcall(C_Item.GetItemInfo, link)
		if ok and type(name) == "string" and name ~= "" then return name end
	end
	local n = type(link) == "string" and link:match("%[(.-)%]") or nil
	if n and n ~= "" then return n end
	return tostring(link)
end

-- AC-B: a real number when one is COMPUTABLE, the mock's wording otherwise.
-- A WEAPON row's delta is the compareDPS value the scan already judged on — the
-- number the client prints, read through Verdict.weaponDPS, never invented. An
-- ARMOUR row has no such scalar: the armour comparator is an ordered multi-stat
-- walk, not a single delta, so it takes the mock's fallback. This only ever runs
-- for an UPGRADE row, which is exactly the case the scan already proved c > w
-- (or an empty-slot fill), so the sign is known and no delta is fabricated.
--
-- Card t_16448f75 (the gate-visible integration): a UPGRADE row can now be won on a
-- caster's STATS, where the DPS delta is NOT the reason — the mace/staff pair
-- that motivated the card has a DPS GAIN and is now a NOT_UPGRADE, and the
-- converse exists too (a staff winning on Intellect with a lower DPS). Printing
-- "· -1.4 DPS vs equipped" on a green upgrade would be a number that explains
-- nothing and contradicts the verdict, so the DPS delta is used ONLY when it
-- AGREES with the verdict (c > w — the case the DPS comparator itself would call
-- an upgrade); otherwise the mock's wording stands, as it already does for a
-- weapon row with no readable DPS. `> 0` rather than `>= 0` because equal DPS is
-- not what made the row an upgrade either. Every DPS-decided row is unchanged:
-- there, an UPGRADE implies c > w, so the branch is entered exactly as before.
local function buildToastMessage(item)
	local fallback = { text = TOAST_FALLBACK_SUB, delta = nil }
	if not (Verdict and type(Verdict.WEAPON_TOKENS) == "table"
		and type(Verdict.weaponNumbers) == "function"
		and type(Verdict.weaponDPS) == "function") then
		return fallback
	end
	local loc = (item and item.id) and equipLocation(item.id) or nil
	if not (loc and Verdict.WEAPON_TOKENS[loc]) then return fallback end
	local invSlot = item.invSlot
	if type(invSlot) ~= "number" then return fallback end
	local wornLink = GetInventoryItemLink
		and GetInventoryItemLink("player", invSlot) or nil
	local cand = Verdict.weaponNumbers(itemLines(item.link))
	local worn = wornLink and Verdict.weaponNumbers(itemLines(wornLink)) or nil
	local c = Verdict.weaponDPS(cand)
	local w = Verdict.weaponDPS(worn)
	if c and w and c > w then
		local delta = c - w
		return {
			text = slotWord(invSlot) .. " · "
				.. (delta >= 0 and "+" or "") .. string.format("%.1f", delta)
				.. " DPS vs equipped",
			delta = delta,
		}
	end
	return fallback
end

-- Build the toast frame once, on first use. The panel is the client's own tooltip
-- backdrop (rounded, dark, subtle border — no new art); the icon is the item's
-- real client icon; the arrow overlay is the existing marker.tga on the icon's
-- top-right, the same grammar as the bag marker.
--
-- U3 (card t_cf2ad83c): the panel is now MOVABLE (drag) and remembers where it
-- was put, animates in/out, and takes left/right clicks. Everything here is
-- guarded: this frame is built on the client's own template and every optional
-- API is probed with type()/pcall, so an older client degrades to the previous
-- static behaviour rather than erroring on the first upgrade.
local function toastStopAnimations()
	if type(toastRT.fadeIn) == "table" and type(toastRT.fadeIn.Stop) == "function" then
		pcall(toastRT.fadeIn.Stop, toastRT.fadeIn)
	end
	if type(toastRT.fadeOut) == "table" and type(toastRT.fadeOut.Stop) == "function" then
		pcall(toastRT.fadeOut.Stop, toastRT.fadeOut)
	end
end

-- Fade+slide the panel in. Both animation groups live on the frame and are
-- re-used forever; only their offsets are rewritten per show, so a rotation
-- through TOAST_MAX toasts does not leak an animation object per toast.
local function toastPlayFadeIn(f, showId)
	toastStopAnimations()
	if type(f.SetAlpha) ~= "function" then return end
	pcall(f.SetAlpha, f, 0)
	if type(toastRT.fadeIn) == "table" and type(toastRT.fadeIn.Play) == "function" then
		local played = pcall(toastRT.fadeIn.Play, toastRT.fadeIn)
		if played then
			TRACE.line("fadeIn play id=" .. tostring(showId))
			-- t_fe7a636a: `Play` can succeed and the group still never
			-- start (this client drops a group that was Stopped and Played
			-- in one frame). The alpha this function set to 0 is then the
			-- panel's resting alpha, and the restore below is the only
			-- thing making the show visible — so name that repair, with the
			-- alpha it rescued, instead of leaving a flash unexplained.
			local running = true
			if type(toastRT.fadeIn.IsPlaying) == "function" then
				local okp, playing = pcall(toastRT.fadeIn.IsPlaying, toastRT.fadeIn)
				if okp then running = (playing == true) end
			end
			if not running then
				toastRT.alphaRestored = (toastRT.alphaRestored or 0) + 1
				TRACE.line("alpha restore id=" .. tostring(showId) .. " was=0.000")
			end
			-- THE RESTING ALPHA, set the moment the animation takes over. A
			-- finished Alpha animation restores the frame's OWN alpha — the one
			-- this function just set to 0 — and the classic client drops a
			-- group's OnFinished when it is Stopped and Played in one frame,
			-- which toastStopAnimations + this Play do on EVERY show. So the
			-- group's OnFinished cannot be the only thing that makes the panel
			-- visible: the animation still animates 0 -> 1 over its duration,
			-- and when it ends the panel is opaque instead of vanishing.
			-- SetToFinalAlpha(true) (set when the group is built) is the
			-- client-side half; this is the half that survives the quirk.
			pcall(f.SetAlpha, f, 1)
			f.alpha = 1
			return
		end
	end
	-- A client with no animation system (or a Play that failed) still gets a
	-- visible toast.
	pcall(f.SetAlpha, f, 1)
	f.alpha = 1
end

local function toastBuildAnimations(f)
	if type(f.CreateAnimationGroup) ~= "function" then return end
	do
		local ag = f:CreateAnimationGroup()
		-- A FINISHED Alpha animation does not hold its last value: the client
		-- restores the frame's own alpha, which toastPlayFadeIn set to 0. That is
		-- why the toast used to fade in and then vanish for the rest of its
		-- lifetime. SetToFinalAlpha keeps the animation's last alpha on the frame,
		-- and the OnFinished below sets it explicitly for a client whose group
		-- does not honour that flag — the same `f.alpha = 1` the degraded path in
		-- toastPlayFadeIn uses. Guarded exactly like the other optional client
		-- APIs: an older client without either call still ends up visible.
		if type(ag.SetToFinalAlpha) == "function" then
			pcall(ag.SetToFinalAlpha, ag, true)
		end
		if type(ag.CreateAnimation) == "function" then
			local a = ag:CreateAnimation("Alpha")
			if type(a.SetFromAlpha) == "function" then a:SetFromAlpha(0) end
			if type(a.SetToAlpha) == "function" then a:SetToAlpha(1) end
			if type(a.SetDuration) == "function" then a:SetDuration(TOAST.fadeIn) end
			local s = ag:CreateAnimation("Translation")
			if type(s.SetOffset) == "function" then
				s:SetOffset(0, -TOAST.slide)
			end
			if type(s.SetDuration) == "function" then s:SetDuration(TOAST.fadeIn) end
		end
		if type(ag.SetScript) == "function" then
			ag:SetScript("OnFinished", function()
				-- A dismissal can outlive the fade-in: toastExpire stops the
				-- fade-in before playing the fade-out, but a stale finish must
				-- never snap the panel back to opaque while it is fading out.
				local fo = toastRT.fadeOut
				local fadingOut = type(fo) == "table" and type(fo.IsPlaying) == "function"
					and fo:IsPlaying()
				if not fadingOut then
					if type(f.SetAlpha) == "function" then pcall(f.SetAlpha, f, 1) end
					f.alpha = 1
				end
			end)
		end
		-- t_fe7a636a: the fade-IN group reports its own OnFinished to the
		-- trace — and CHAINS to whatever the build above installed (the
		-- alpha restore this file needs when a finished Alpha animation
		-- would otherwise restore the frame's own alpha). Chaining, not
		-- replacing: the trace must not undo the upstream fix it explains.
		if type(ag.SetScript) == "function" then
			local prior = type(ag.GetScript) == "function"
				and ag:GetScript("OnFinished") or nil
			ag:SetScript("OnFinished", function()
				TRACE.line("animation finished: group=fadeIn id="
					.. tostring(toastRT.showId)
					.. " fadeFor=" .. tostring(toastRT.fadeFor))
				if type(prior) == "function" then pcall(prior) end
			end)
		end
		toastRT.fadeIn = ag
	end
	do
		local ag = f:CreateAnimationGroup()
		-- The fade-out ends at alpha 0; holding it keeps a stale frame alpha from
		-- undoing the hide the group itself performs.
		if type(ag.SetToFinalAlpha) == "function" then
			pcall(ag.SetToFinalAlpha, ag, true)
		end
		if type(ag.CreateAnimation) == "function" then
			local a = ag:CreateAnimation("Alpha")
			if type(a.SetFromAlpha) == "function" then a:SetFromAlpha(1) end
			if type(a.SetToAlpha) == "function" then a:SetToAlpha(0) end
			if type(a.SetDuration) == "function" then a:SetDuration(TOAST.fadeOut) end
		end
		-- When the fade-out finishes the panel is hidden for real, and the next
		-- queued toast takes the screen. Re-armed on every show. OnFinished is
		-- not the only hide: the classic client drops it when the same group
		-- was Stopped and Played in one frame, and a finish step that errors
		-- must not leave the panel up. toastExpire also arms a timer.
		if type(ag.SetScript) == "function" then
			ag:SetScript("OnFinished", function()
				TRACE.line("animation finished: group=fadeOut id="
					.. tostring(toastRT.showId)
					.. " fadeFor=" .. tostring(toastRT.fadeId))
				pcall(toastFinishShow, toastRT.fadeId, "fadeOnFinished")
			end)
		end
		toastRT.fadeOut = ag
	end
end

-- ---- the left click's combat guard (Dec 6 taint-audit insurance) -----------
-- The audit cleared every in-pack path it could read EXCEPT an addon calling
-- the bag openers from its own click handlers, and this toast's left click is
-- one of the two sites that do. No incident convicts the site (the one
-- captured block named Healium) — this is insurance, not a verdict: while
-- combat lockdown holds, the click calls NO bag opener. If the bags are
-- already on screen the flash still runs (it only pulses a marker texture
-- that is already drawn); if they are not, one quiet line tells the player
-- how to see the upgrade. Out of combat the handler is its old self, call
-- for call.
--
-- The lockdown read fails CLOSED, like the scan's own read: a call that
-- throws is treated as combat, because the cost of a wrong "not combat" is
-- exactly the call this guard exists to keep unmade.
local function toastClickInCombat()
	if type(InCombatLockdown) ~= "function" then return false end
	local ok, v = pcall(InCombatLockdown)
	if not ok then return true end
	return v == true
end

-- One line to the player from this block. chatOut is the file's chat choke
-- point but is declared far BELOW this block, and this file's locals are
-- define-before-use, so the toast carries its own copy of the same format —
-- the colour and the "Touchstone:" word are chatOut's, kept identical so
-- the two channels cannot be told apart on screen.
local TOAST_SAY_COLOR = "|cffd79b35"   -- chatOut's CHAT_PREFIX_COLOR
local function toastSay(text)
	if DEFAULT_CHAT_FRAME and type(DEFAULT_CHAT_FRAME.AddMessage) == "function" then
		DEFAULT_CHAT_FRAME:AddMessage(TOAST_SAY_COLOR .. "Touchstone:" .. "|r"
			.. " " .. tostring(text))
	elseif type(print) == "function" then
		print("Touchstone: " .. tostring(text))
	end
end

local function buildToastFrame()
	local f = CreateFrame("Button", "ChestAdvisorToast", UIParent,
		"BackdropTemplate")
	if type(f) ~= "table" then error("toast frame was not created") end
	-- Hidden until the build finishes. CreateFrame shows the frame, and a
	-- throw later (OnClick on a plain Frame, a missing font) used to leave
	-- that half-built frame on screen — an empty box and a green arrow,
	-- with toastFrame still nil so nothing could hide or fade it.
	if type(f.Hide) == "function" then f:Hide() end
	f:SetFrameStrata("HIGH")
	f:SetClampedToScreen(true)
	f:SetSize(TOAST_W, TOAST_H)
	-- U3/4: the anchor is the PERSISTED one when the player has moved the panel,
	-- and the shipped default otherwise.
	applyToastPosition(f)
	if type(f.SetBackdrop) == "function" then
		-- Audit Bruce-V3: the toast wears the pack's flat WHITE8x8 kit —
		-- the same backdrop shape UI.lua's applyBackdrop uses — not the
		-- legacy UI-Tooltip nine-slice, the last DialogBox-family art on
		-- a pack surface. The near-black fill and the accent border below
		-- are unchanged; only the sliced art is retired.
		f:SetBackdrop({
			bgFile = "Interface\\Buttons\\WHITE8x8",
			edgeFile = "Interface\\Buttons\\WHITE8x8",
			tile = false, tileSize = 0, edgeSize = 1,
			insets = { left = 1, right = 1, top = 1, bottom = 1 },
		})
		f:SetBackdropColor(0.05, 0.05, 0.05, 0.86)
	end
	-- U3/6: the ONE accent. Cyan, the window's own — on the toast's border and
	-- its header only (see the TOAST.accent note).
	if type(f.SetBackdropBorderColor) == "function" then
		f:SetBackdropBorderColor(TOAST.accent[1], TOAST.accent[2], TOAST.accent[3], 1)
	end
	local icon = f:CreateTexture("ChestAdvisorToastIcon", "ARTWORK")
	icon:SetSize(TOAST_ICON, TOAST_ICON)
	icon:SetPoint("LEFT", f, "LEFT", 14, 0)
	f.icon = icon
	local arrow = f:CreateTexture("ChestAdvisorToastArrow", "OVERLAY")
	arrow:SetSize(TOAST_ARROW, TOAST_ARROW)
	arrow:SetPoint("TOPRIGHT", icon, "TOPRIGHT", 5, 5)
	arrow:SetTexture(assetPath("marker.tga"))
	f.arrow = arrow
	local header = f:CreateFontString("ChestAdvisorToastHeader", "ARTWORK",
		"GameFontNormalLarge")
	header:SetPoint("TOPLEFT", icon, "TOPRIGHT", 12, 2)
	header:SetTextColor(TOAST.accent[1], TOAST.accent[2], TOAST.accent[3])
	f.header = header
	local name = f:CreateFontString("ChestAdvisorToastName", "ARTWORK",
		"GameFontNormal")
	name:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
	name:SetTextColor(TOAST_NEUTRAL[1], TOAST_NEUTRAL[2], TOAST_NEUTRAL[3])
	-- NOTE: the frame field is `itemName`, NOT `name` — `f.name` is the frame's
	-- own name string (GetName) and the harness's count helpers read it.
	f.itemName = name
	local sub = f:CreateFontString("ChestAdvisorToastSub", "ARTWORK",
		"GameFontNormalSmall")
	sub:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -2)
	-- The sub line is the ITEM's own data ("main hand · +1.5 DPS vs equipped"),
	-- so it keeps the mock's ruled green — it is not Touchstone's chrome, and the
	-- previous card's AC-A pins it. Only the header and the border take the accent.
	sub:SetTextColor(TOAST_GOOD[1], TOAST_GOOD[2], TOAST_GOOD[3])
	f.sub = sub

	toastBuildAnimations(f)

	-- ---- U3/2: pause while hovered -------------------------------------------
	-- The lifetime is a countdown (toastRT.lifetimeLeft) rather than a single
	-- C_Timer.After, so it can be FROZEN. The frame itself owns the mouse (a
	-- toast the player cannot click is not clickable at all), so it reports its
	-- own hover through OnEnter/OnLeave.
	if type(f.EnableMouse) == "function" then f:EnableMouse(true) end
	if type(f.SetScript) == "function" then
		f:SetScript("OnEnter", function()
			toastRT.hovered = true
		end)
		f:SetScript("OnLeave", function()
			toastRT.hovered = false
		end)
	end

	-- ---- U3/3: the two clicks -------------------------------------------------
	-- LEFT  — open the bags and flash the upgrade's own cell.
	-- RIGHT — dismiss the toast. It must NOT open the bags (the card is explicit).
	if type(f.RegisterForClicks) == "function" then
		pcall(f.RegisterForClicks, f, "LeftButtonUp", "RightButtonUp")
	end
	if type(f.SetScript) == "function" then
		f:SetScript("OnClick", function(self, button)
			local item = toastRT.current
			if button == "RightButton" then
				-- Dismiss. No bag window is touched on this path.
				toastStopAnimations()
				-- …and stop the countdown, or the driver would fire the fade-out
				-- a moment later on a toast that is already gone. THE SAME STOP
				-- PATH as expiry and finish (card t_d88b7f28, item 5): the
				-- NewTicker-less client's After chain is cancelled by generation
				-- here too, which an inline ticker-only cancel could not do.
				toastStopTimer()
				if type(self.Hide) == "function" then pcall(self.Hide, self) end
				self.shown = false
				toastActive = false
				toastRT.current = nil
				toastRT.hovered = false
				toastRT.lifetimeLeft = 0
				emitToast("end", {
					phase = "end", reason = "dismiss",
					link = type(item) == "table" and item.link or nil,
					id = type(item) == "table" and item.id or nil,
					name = type(item) == "table" and item.name or nil,
				})
				-- t_4bae0617: the measured time this show was up, and the word
				-- for how it ended, taken BEFORE the clock stamp is cleared.
				local dismissedMs = toastMeasure and toastMeasure() or nil
				if dismissedMs then toastRT.showMs = dismissedMs end
				toastRT.shownAt = nil
				toastRT.lastEnd = "dismissed"
				-- t_fe7a636a: a dismiss is the one end that may come before the
				-- deadline (the player asked for it). It is traced as both an
				-- expire and a finish so every end reads in the same vocabulary.
				TRACE.line("expire id=" .. tostring(toastRT.showId) .. " reason=dismiss")
				TRACE.line("finish id=" .. tostring(toastRT.showId)
					.. " reason=dismiss lifeLeft=" .. TRACE.sec(0))
				toastRT.deadline = nil
				toastRT.fadeArmedAt = nil
				toastRT.fadeFor = nil
				-- Dismiss THIS toast. Anything still queued is a DIFFERENT upgrade
				-- the player has not seen, and it is already marked "told" — so
				-- dropping the queue here would lose it silently. Continue the
				-- rotation instead.
				local nxt = table.remove(toastQueue, 1)
				if nxt then showToastItem(nxt) end
				return
			end
			-- Left: open the bags, then flash the cell the item is in.
			-- In combat the openers stay uncalled (see toastClickInCombat
			-- above): bags already up still get their flash, and bags down
			-- get the one quiet line instead of a call the client may refuse.
			if toastClickInCombat() then
				if anyBagFrameShown() then
					if item and type(item.link) == "string" then
						ChestAdvisor.flashUpgradeCell(item.link)
					end
				else
					toastSay("Open your bags after combat to see this upgrade.")
				end
				return
			end
			if type(OpenAllBags) == "function" then pcall(OpenAllBags) end
			if type(OpenBackpack) == "function" then pcall(OpenBackpack) end
			if item and type(item.link) == "string" then
				ChestAdvisor.flashUpgradeCell(item.link)
			end
		end)
	end

	-- ---- U3/4: movable, and remembered ---------------------------------------
	if type(f.SetMovable) == "function" then f:SetMovable(true) end
	if type(f.RegisterForDrag) == "function" then
		pcall(f.RegisterForDrag, f, "LeftButton")
	end
	if type(f.SetClampedToScreen) == "function" then f:SetClampedToScreen(true) end
	if type(f.SetScript) == "function" then
		f:SetScript("OnDragStart", function(self)
			-- A drag must not fight the fade animation's own Translation, so the
			-- animations are stopped first and the alpha pinned to fully visible.
			toastStopAnimations()
			if type(self.SetAlpha) == "function" then pcall(self.SetAlpha, self, 1) end
			self.alpha = 1
			self.dragging = true
			if type(self.StartMoving) == "function" then pcall(self.StartMoving, self) end
		end)
		f:SetScript("OnDragStop", function(self)
			self.dragging = false
			if type(self.StopMovingOrSizing) == "function" then
				pcall(self.StopMovingOrSizing, self)
			end
			-- Record where the player LEFT it. GetPoint returns the point token
			-- first; the offsets are read from the client's own values, so a
			-- resize/re-anchor is captured exactly. Only numbers are stored.
			local p, _, _, x, y = self:GetPoint()
			if type(p) == "string" then
				self.point, self.x, self.y = p, x or 0, y or 0
			end
			saveToastPosition()
		end)
	end

	f.__toastReady = true
	return f
end

local function discardToastFrame()
	local orphan = rawget(_G, "ChestAdvisorToast")
	if type(orphan) == "table" then
		if type(orphan.Hide) == "function" then pcall(orphan.Hide, orphan) end
		orphan.shown = false
	end
	toastFrame = nil
	toastActive = false
end

local function ensureToast()
	if toastFrame and toastFrame.__toastReady then return toastFrame end
	local ok, f = pcall(buildToastFrame)
	if not ok or type(f) ~= "table" or f.__toastReady ~= true then
		discardToastFrame()
		return nil
	end
	toastFrame = f
	return f
end

-- The lifetime countdown (U3/2). One ticker, created once, re-armed per show.
-- While the panel is hovered the remaining time is simply NOT decremented — that
-- is the whole pause, and it is why the expiry is a countdown rather than a
-- single C_Timer.After (a fired timer cannot be un-fired).
--
-- The tick interval is deliberately short (0.25s): it bounds how long a toast can
-- outlive its stated lifetime by, and it costs nothing at this cadence.
local toastExpire

-- THE NO-TICKER FALLBACK (card t_d88b7f28, item 5 — a defect that predates #89).
-- `toastStartTimer` used to RETURN when the client had no C_Timer.NewTicker, so
-- nothing decremented `lifetimeLeft` and the panel stayed on screen for the rest
-- of the session. This is the same countdown built from C_Timer.After: one step
-- every TOAST.tick, each step re-arming the next.
--
-- WHAT IT PRESERVES: the lifetime, the tick's granularity, the hover pause (a
-- paused step spends no time and re-arms itself — the same rule the ticker's
-- callback follows), the dragging pause, the showId guard, and cancellation on
-- the same paths as the ticker (toastStopTimer).
-- WHAT IT CANNOT DO: a fired After callback cannot be un-fired, so between a
-- cancel and its due time one no-op step still runs (it returns immediately).
-- Nothing player-visible depends on it: the check is `afterId`, not the timer's
-- existence. It is also not testable as "API absent" — see the note in
-- ChestAdvisor/tests/t_d88b7f28.js: this suite drives it by removing
-- C_Timer.NewTicker from the stub, which is the shape a client without it has.
local function toastStartAfterChain(showId)
	if type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then
		return false
	end
	toastStopTimer()
	local myId = toastRT.afterId
	local function step()
		if toastRT.afterId ~= myId then return end
		if not toastActive then return end
		if showId ~= nil and toastRT.showId ~= showId then return end
		if not (toastRT.hovered or (toastFrame and toastFrame.dragging)) then
			toastRT.lifetimeLeft = toastRT.lifetimeLeft - TOAST.tick
			if toastRT.lifetimeLeft <= 0 then
				toastExpire()
				return
			end
		end
		pcall(C_Timer.After, TOAST.tick, step)
	end
	pcall(C_Timer.After, TOAST.tick, step)
	return true
end

local function toastStartTimer(showId)
	if type(C_Timer) ~= "table" then
		return
	end
	if type(C_Timer.NewTicker) ~= "function" then
		toastStartAfterChain(showId)
		return
	end
	toastStopTimer()
	toastRT.ticker = C_Timer.NewTicker(TOAST.tick, function()
		if not toastActive then return end
		if showId ~= nil and toastRT.showId ~= showId then return end
		local now = TRACE.now()
		-- t_fe7a636a: the panel must be ON SCREEN while this show is live.
		-- If anything outside this block took it away (an animation quirk, a
		-- client-side hide, a path nobody has found yet) the show would run
		-- invisibly — which is exactly what "a flash, then nothing" looks
		-- like from the outside. Put it back, and say so.
		if toastRT.fadeFor == nil and (toastRT.lifetimeLeft or 0) > 0
			and type(toastFrame) == "table" then
			local tf = toastFrame
			local shownNow = true
			if type(tf.IsShown) == "function" then
				local okS, s = pcall(tf.IsShown, tf)
				if okS then shownNow = (s ~= false) end
			end
			if not shownNow then
				if type(tf.Show) == "function" then pcall(tf.Show, tf) end
				tf.shown = true
				if type(tf.SetAlpha) == "function" then pcall(tf.SetAlpha, tf, 1) end
				tf.alpha = 1
				toastRT.revived = (toastRT.revived or 0) + 1
				TRACE.line("revive id=" .. tostring(showId) .. " left="
					.. TRACE.sec(toastRT.lifetimeLeft), now)
			end
		end
		if toastRT.hovered or (toastFrame and toastFrame.dragging) then return end
		toastRT.lifetimeLeft = toastRT.lifetimeLeft - TOAST.tick
		-- The deadline the finish step obeys. Refreshed from the clock on
		-- every tick, so the countdown and the finish cannot disagree even
		-- when a tick is late (and a hover pause moves it with the pause).
		toastRT.deadline = now + toastRT.lifetimeLeft
		if (toastRT.lifetimeLeft or 0) > 0 and TRACE.on then
			local whole = math.floor(toastRT.lifetimeLeft)
			if toastRT.lastTickPrinted ~= whole then
				toastRT.lastTickPrinted = whole
				TRACE.line("tick id=" .. tostring(showId) .. " left="
					.. TRACE.sec(toastRT.lifetimeLeft), now)
			end
		end
		if toastRT.lifetimeLeft <= 0 then
			toastExpire("timer")
		end
	end)
end

-- Hide the panel and let the queue continue. Idempotent per show id: the
-- fade's OnFinished and the lifetime fallback both call it, and a second call
-- must not skip a toast the first call already put on screen.
toastFinishShow = function(showId, reason)
	if showId ~= nil and toastRT.showId ~= showId then return end
	if not toastActive then return end
	-- Captured before the state below is cleared: the end event names the item
	-- that left, and a rotation has already replaced toastRT.current by the
	-- time a host could read it back.
	local finished = toastRT.current
	reason = reason or "finish"
	-- t_fe7a636a: the configured lifetime is the authority. Only a
	-- right-click dismiss may end a show early; every callback-driven end
	-- (the fade-out's OnFinished, its fallback timer, a scan repair) waits
	-- for the deadline the countdown published. A client that reports
	-- OnFinished early — or delivers a stale Stop() after the fade-out was
	-- armed — therefore cannot eat a live toast, and the trace names the
	-- attempt instead of hiding it.
	local now = TRACE.now()
	reason = reason or "other"
	if reason ~= "dismiss" and type(toastRT.deadline) == "number"
		and now + 0.001 < toastRT.deadline then
		TRACE.line("finish refused: id=" .. tostring(showId)
			.. " reason=" .. reason .. " left="
			.. TRACE.sec(toastRT.deadline - now), now)
		return
	end
	local lifeLeft = tonumber(toastRT.lifetimeLeft) or 0
	if lifeLeft < 0 then lifeLeft = 0 end
	TRACE.line("finish id=" .. tostring(showId) .. " reason=" .. reason
		.. " lifeLeft=" .. TRACE.sec(lifeLeft), now)
	-- t_4bae0617: the measurement this end just made, kept for /up diag
	-- and the specs. `shownAt` is cleared so a later read cannot measure
	-- a show that is already gone.
	local ms = toastMeasure()
	if ms then toastRT.showMs = ms end
	toastRT.shownAt = nil
	toastRT.fadeFor = nil
	toastRT.deadline = nil
	toastRT.fadeArmedAt = nil
	toastRT.lastTickPrinted = nil
	toastRT.showId = (toastRT.showId or 0) + 1
	local f = toastFrame
	toastActive = false
	toastRT.current = nil
	toastRT.hovered = false
	toastRT.lifetimeLeft = 0
	toastStopTimer()
	toastStopAnimations()
	if type(f) == "table" then
		if type(f.Hide) == "function" then pcall(f.Hide, f) end
		f.shown = false
		if type(f.SetAlpha) == "function" then pcall(f.SetAlpha, f, 1) end
	end
	emitToast("end", {
		phase = "end", showId = showId, reason = reason,
		link = type(finished) == "table" and finished.link or nil,
		id = type(finished) == "table" and finished.id or nil,
		name = type(finished) == "table" and finished.name or nil,
	})
	local nxt = table.remove(toastQueue, 1)
	if nxt then
		local ok = pcall(showToastItem, nxt)
		if not ok then
			toastActive = false
			if type(toastFrame) == "table" then
				if type(toastFrame.Hide) == "function" then
					pcall(toastFrame.Hide, toastFrame)
				end
				toastFrame.shown = false
			end
		end
	end
end

-- The toast's time is up. The fade-out plays when it can, but Hide() does not
-- depend on OnFinished. Stop()+Play() on this same group in one frame drops
-- OnFinished on the classic client while the alpha still runs, which is the
-- stuck near-transparent "...und!" panel. A timer finishes the show anyway, and
-- so does a finish step that errors.
toastExpire = function(reason)
	toastStopTimer()
	if not toastActive then return end
	local showId = toastRT.showId
	toastRT.lastEnd = "expired"
	TRACE.line("expire id=" .. tostring(showId) .. " reason="
		.. tostring(reason or "timer"))
	toastRT.fadeId = showId
	-- t_fe7a636a: the fade-out is now in flight for THIS show. The
	-- guard is the fold's own marker (upstream's fadeId names the show
	-- the group was armed for, not whether a fade is still running), and
	-- toastFinishShow clears it, so a scan can tell "a show whose
	-- lifetime is spent but whose fade is still playing" from a dead one.
	toastRT.fadeFor = showId
	toastRT.fadeArmedAt = TRACE.now()
	local f = toastFrame
	local fade = toastRT.fadeOut
	local fadeFinishes = type(fade) == "table" and type(fade.Play) == "function"
		and type(fade.GetScript) == "function" and type(fade:GetScript("OnFinished")) == "function"
	if f and fadeFinishes then
		-- Stop the fade-in only. Stopping the fade-out here and then playing
		-- it is what swallows OnFinished.
		if type(toastRT.fadeIn) == "table" and type(toastRT.fadeIn.Stop) == "function" then
			pcall(toastRT.fadeIn.Stop, toastRT.fadeIn)
		end
		local played = pcall(fade.Play, fade)
		if played and type(C_Timer) == "table" and type(C_Timer.After) == "function" then
			local delay = (TOAST.fadeOut or 0.25) + 0.05
			C_Timer.After(delay, function()
				pcall(toastFinishShow, showId, "fadeTimer")
			end)
			return
		end
	end
	pcall(toastFinishShow, showId, "fadeTimer")
end

-- Put ONE item on screen. The single place a toast becomes visible, so the
-- combat hold and the queue rotation cannot disagree about what "showing" means.
showToastItem = function(item)
	toastRT.showId = (toastRT.showId or 0) + 1
	local showId = toastRT.showId
	TRACE.line("show id=" .. tostring(showId))
	local f = ensureToast()
	if type(f) ~= "table" then
		toastActive = false
		return
	end
	-- A missing child used to throw inside the scan (the toast is drawn from
	-- the scan tail). Fail closed: hide the frame, do not abort the scan.
	local ok = pcall(function()
		if type(f.header) ~= "table" or type(f.itemName) ~= "table"
			or type(f.sub) ~= "table" or type(f.icon) ~= "table" then
			error("incomplete toast")
		end
		f.header:SetText(TOAST_HEADER)
		f.itemName:SetText(item.name or toastName(item.link))
		f.sub:SetText(buildToastMessage(item).text)
		local tex
		if C_Item and type(C_Item.GetItemIconByID) == "function" then
			local okIcon, t = pcall(C_Item.GetItemIconByID, item.id)
			if okIcon and t then tex = t end
		end
		f.icon:SetTexture(tex or TOAST_FALLBACK_ICON)
		-- The toast arrow is the same upgrade mark. The glyph is created only
		-- when the setting is on, so a default session adds no extra text.
		if ChestAdvisor._glyphsOn() then
			if type(f.glyph) ~= "table" and type(f.CreateFontString) == "function" then
				local okg, fs = pcall(f.CreateFontString, f, nil, "OVERLAY", "GameFontHighlightSmall")
				if okg and type(fs) == "table" then
					local rel = f.arrow or f.icon
					if type(fs.SetPoint) == "function" then
						pcall(fs.SetPoint, fs, "CENTER", rel, "CENTER", 0, 0)
					end
					if type(fs.SetTextColor) == "function" then
						pcall(fs.SetTextColor, fs, 1, 1, 1, 1)
					end
					if type(fs.SetText) == "function" then
						pcall(fs.SetText, fs, ChestAdvisor.markerGlyphs.upgrade)
					end
					f.glyph = fs
				end
			end
			if type(f.glyph) == "table" and type(f.glyph.SetShown) == "function" then
				pcall(f.glyph.SetShown, f.glyph, true)
			end
		elseif type(f.glyph) == "table" and type(f.glyph.SetShown) == "function" then
			pcall(f.glyph.SetShown, f.glyph, false)
		end
		toastRT.current = item
		-- NOTE: `toastRT.hovered` is deliberately NOT reset here. The OnEnter/OnLeave
		-- scripts own that state, and on a ROTATION (a second queued upgrade taking
		-- the screen under a stationary mouse) the pointer never left the panel — so
		-- clearing it would silently un-pause the new toast.
		toastRT.lifetimeLeft = toastLifetime()
		-- t_4bae0617: the show's own clock stamp. The measured on-screen
		-- time is then the client's number, not the addon's opinion.
		toastRT.shownAt = TRACE.now()
		-- t_fe7a636a: the deadline this show must survive to, on the same
		-- clock the countdown ticks on. The finish step refuses to end a
		-- show before it.
		toastRT.deadline = toastRT.shownAt + toastRT.lifetimeLeft
		toastRT.fadeArmedAt = nil
		toastRT.fadeFor = nil
		toastRT.lastTickPrinted = nil
		-- Re-anchor from the persisted position on every show: the panel may have
		-- been dragged since it was built, and the resting point is what is saved.
		if type(f.dragging) ~= "boolean" or not f.dragging then
			applyToastPosition(f)
		end
		f:Show()
		toastActive = true
		toastFired = toastFired + 1
		emitToast("show", {
			phase = "show", showId = showId, link = item.link,
			id = item.id, name = item.name,
		})
		local alphaAtShow = 1
		if type(f.GetAlpha) == "function" then
			local okA, av = pcall(f.GetAlpha, f)
			if okA and type(av) == "number" then alphaAtShow = av end
		end
		TRACE.line("shown id=" .. tostring(showId) .. " alpha="
			.. TRACE.sec(alphaAtShow))
		toastPlayFadeIn(f, showId)
		toastStartTimer(showId)
		-- t_fe7a636a: the fade-in must not be the only thing that makes the
		-- panel visible. The alpha was just set to 0 and this client can drop
		-- a group that was Stopped and Played in one frame (the behaviour the
		-- fade-out's guard already exists for); the toast would then be an
		-- invisible show whose only visible frame is the one before the set.
		-- One timer puts the alpha back if the animation did not.
		if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
			C_Timer.After((TOAST.fadeIn or 0.18) + 0.05, function()
				if not toastActive or toastRT.showId ~= showId then return end
				if toastRT.fadeFor ~= nil then return end
				local tf = toastFrame
				if type(tf) ~= "table" or type(tf.SetAlpha) ~= "function" then return end
				local cur = 1
				if type(tf.GetAlpha) == "function" then
					local okA, av = pcall(tf.GetAlpha, tf)
					if okA and type(av) == "number" then cur = av end
				end
				if cur < 0.98 then
					pcall(tf.SetAlpha, tf, 1)
					tf.alpha = 1
					toastRT.alphaRestored = (toastRT.alphaRestored or 0) + 1
					TRACE.line("alpha restore id=" .. tostring(showId)
						.. " was=" .. TRACE.sec(cur))
				end
			end)
		end
	end)
	if not ok then
		if type(f.Hide) == "function" then pcall(f.Hide, f) end
		f.shown = false
		toastActive = false
		toastRT.current = nil
		toastRT.hovered = false
		toastFrame = nil
	end
end

-- Kept for the existing tests and the C_Timer.After-shaped callers: draw the next
-- queued item, or expire the current one. The queue rotation now lives in
-- showToastItem/toastExpire, so this is a thin shim over the same two paths.
advanceToast = function()
	if toastActive then
		-- t_fe7a636a: not the countdown and not a scan — `other` is the
		-- honest word for this path in the trace vocabulary.
		toastExpire("other")
		return
	end
	local item = table.remove(toastQueue, 1)
	if item then
		showToastItem(item)
	elseif toastFrame then
		if type(toastFrame.Hide) == "function" then pcall(toastFrame.Hide, toastFrame) end
		toastFrame.shown = false
		toastActive = false
		toastRT.current = nil
	end
end
drawToast = function(item)
	showToastItem(item)
end

-- Called from the scan tail with this scan's verdicts. Inherits the scan's
-- eligibility gate entirely: only rows already judged UPGRADE are considered.
local function maybeToastUpgrades(verdicts)
	if not toastIsEnabled() then
		toastQueue = {}
		-- t_fe7a636a: this path takes a live toast off screen because the
		-- SETTING says off. It is traced, because a bad SavedVariables value
		-- would look exactly like a flash from the outside.
		if toastActive then
			TRACE.line("expire id=" .. tostring(toastRT.showId) .. " reason=other")
		end
		if toastFrame then toastFrame:Hide() end
		toastActive = false
		return
	end
	if not toastSeenFirstScan then
		-- Baseline — whatever is already in the bags at the first scan is NOT
		-- news, including rows this pass can only call UNKNOWN. A cold cache
		-- judges those same links UPGRADE once their tooltips arrive; they
		-- were already here, so the warm-up rescan stays silent. The baseline
		-- is not reopened after this scan. A link that shows up later (mail,
		-- loot, quest reward, vendor, trade) was not in this set and still toasts.
		for link, vrow in pairs(verdicts or {}) do
			if type(link) == "string" and type(vrow) == "table" then
				toastBaselineLinks[link] = true
				if vrow.verdict == "UPGRADE" then toastedLinks[link] = true end
			end
		end
		toastSeenFirstScan = true
		return
	end
	local found, n = {}, 0
	for link, vrow in pairs(verdicts or {}) do
		if vrow and vrow.verdict == "UPGRADE" and not toastedLinks[link]
			and not toastBaselineLinks[link] then
			n = n + 1
			found[n] = { link = link, id = vrow.id, bag = vrow.bag,
				slot = vrow.slot, invSlot = vrow.invSlot, name = toastName(link) }
		end
	end
	if n == 0 then return end
	-- Deterministic rotation order (link-sorted) so the sequence is repeatable
	-- across runs and a test can read a specific item's line.
	table.sort(found, function(a, b)
		return tostring(a.link) < tostring(b.link)
	end)
	toastDropped = 0
	for i = 1, #found do
		local e = found[i]
		toastedLinks[e.link] = true     -- marked told even if past the cap
		if i <= TOAST_MAX then
			toastQueue[#toastQueue + 1] = e
		else
			toastDropped = toastDropped + 1
		end
	end
	-- ---- U3/5: hold a toast raised in combat ---------------------------------
	--
	-- A toast that fires mid-pull is noise. In combat the whole queue is HELD —
	-- deferred, not dropped — and released on PLAYER_REGEN_ENABLED. The items are
	-- still marked told, so the hold is a delay and not a loss: a rescan during
	-- the fight cannot re-queue them, and the release below shows exactly the set
	-- that was held.
	if totalsCombatNow() then
		for i = 1, #toastQueue do toastRT.held[#toastRT.held + 1] = toastQueue[i] end
		toastQueue = {}
		toastRT.deferred = true
		return
	end
	-- A toast whose lifetime already elapsed must not stay up. OnFinished is
	-- supposed to hide it; if that step never ran, toastActive would block
	-- every later upgrade behind a faded panel.
	--
	-- t_fe7a636a: but a scan must NEVER cut a live toast short. The old test
	-- (`lifetimeLeft <= 0`) is true for the whole fade-out window, so a scan
	-- landing there finished the show on the spot and cut the fade — and this
	-- is the path the card asked about, so it is traced. Only a show that is
	-- past its deadline AND has no fade-out in flight is repaired here; the
	-- fade's own OnFinished/fallback timer owns the normal end.
	if toastActive and toastRT.fadeFor == nil
		and (toastRT.lifetimeLeft or 0) <= -TOAST.tick then
		TRACE.line("expire id=" .. tostring(toastRT.showId) .. " reason=rescan")
		pcall(toastFinishShow, toastRT.showId, "rescan")
	end
	-- Draw now only if nothing is on screen; otherwise the queue drains as each
	-- toast's lifetime expires.
	if not toastActive and #toastQueue > 0 then
		showToastItem(table.remove(toastQueue, 1))
	end
end

-- ---- U3/5: the release ----------------------------------------------------------
-- PLAYER_REGEN_ENABLED — combat has ended. Show what was held. Registered on the
-- addon's EXISTING scan frame (getFrame), so this adds no second event frame and
-- no second handler; the arm is in the frame's own OnEvent below.
local function releaseHeldToasts()
	toastRT.deferred = false
	if not toastRT.held or #toastRT.held == 0 then return end
	for i = 1, #toastRT.held do
		local e = toastRT.held[i]
		if #toastQueue < TOAST_MAX then
			toastQueue[#toastQueue + 1] = e
		end
	end
	toastRT.held = {}
	if not toastActive and #toastQueue > 0 then
		showToastItem(table.remove(toastQueue, 1))
	end
end

-- ---- U3/3: the left-click flash -------------------------------------------------
-- Open the bags and FLASH the upgrade's own cell. Deliberately not a second
-- marker system: the arrow the scan already drew is pulsed by toggling its
-- shown state a few times with the client's own timer, so a player who clicked
-- the toast can see WHICH cell it meant. Bounded and self-cancelling: the
-- toggle stops after a fixed number of steps, and a rescan in the meantime
-- (which re-shows the arrow itself) only makes the pulse end early.

-- ChestAdvisor.flashUpgradeCell(link) — the flash, exposed for the toast's click.
ChestAdvisor.flashUpgradeCell = function(link)
	local f = activeMarkers and activeMarkers[link] or nil
	local tex = f and f.__arrow or nil
	if type(tex) ~= "table" or type(tex.SetShown) ~= "function" then
		-- The cell is not currently marked (out of range, bag closed, or the cap
		-- dropped it). Nothing to flash; that is not an error.
		return false
	end
	local steps = 6
	local function step()
		steps = steps - 1
		if steps <= 0 then
			pcall(tex.SetShown, tex, true)
			return
		end
		pcall(tex.SetShown, tex, (steps % 2) == 1)
		if C_Timer and type(C_Timer.After) == "function" then
			C_Timer.After(0.12, step)
		end
	end
	pcall(tex.SetShown, tex, false)
	if C_Timer and type(C_Timer.After) == "function" then
		C_Timer.After(0.12, step)
	end
	return true
end

-- B11 (card t_e9a07624): the one sanctioned way to re-arm the login baseline
-- from OUTSIDE this block. rescanForItemData (near the top of the file) calls
-- this late-bound rather than touching the file-local `toastSeenFirstScan`
-- directly, because that local is declared here — far below that call site — so
-- a direct reference there would bind a global nil (see that block's note).
ChestAdvisor._armToastBaseline = function()
	-- Do not set toastSeenFirstScan back to false. Item-data events fire for
	-- a newly looted mail item as well as for the login cache warm-up. The
	-- warm-up stays silent because those links were recorded above; reopening
	-- the gate marked the new item told and skipped its toast.
end

-- U3/5 (card t_cf2ad83c): the release half of the combat hold, late-bound for the
-- same reason as _armToastBaseline above — the event frame's OnEvent closure is
-- declared far ABOVE this block, so it cannot capture these file-locals.
ChestAdvisor._releaseHeldToasts = releaseHeldToasts

-- U2 (card t_cf2ad83c): the tooltip renderer's own surface — the player-word
-- table, the detail setting and the row filter. Exposed the same way the toast's
-- state is (read-only from the outside; tests and /up diag read it, nothing in
-- the addon reaches it through this name). The renderer itself is called only
-- through the client's own tooltip hook.
ChestAdvisor.tooltipUI = TOOLTIP_UI
ChestAdvisor.tooltipLines = function(row, ev) return verdictLines(row, nil, nil, ev) end

-- Test + slash diag access to the toast state (read-only snapshot).
ChestAdvisor.toastState = function()
	local told = 0
	for _ in pairs(toastedLinks) do told = told + 1 end
	return {
		enabled = toastIsEnabled(),
		queue = #toastQueue,
		shown = toastActive,
		dropped = toastDropped,
		told = told,
		fired = toastFired,
		-- U3 (card t_cf2ad83c): the behaviour the card added, read-only. These are
		-- for /up diag and the tests; the toast itself still carries no
		-- suppression/debug text on screen (AC-E2 of t_632f27e9).
		hovered = toastRT.hovered,
		lifetimeLeft = toastRT.lifetimeLeft,
		-- card t_d88b7f28, item 4: the CLAMPED setting the next toast will get,
		-- so /up diag and the tests can read what the player's value resolves to.
		lifetime = toastLifetime(),
		held = #toastRT.held,
		deferred = toastRT.deferred,
		-- t_4bae0617: the measurement, read by /up diag and the specs.
		-- showMs is nil until a show has ended; lastEnd is the word for
		-- how that end happened ("expired" / "dismissed").
		showMs = toastRT.showMs,
		lastEnd = toastRT.lastEnd,
		-- t_fe7a636a: the trace switch and the repairs the fix performed.
		-- Read by /up diag only; nothing on the panel ever shows them.
		debug = TRACE.on,
		deadlineLeft = (toastActive and type(toastRT.deadline) == "number")
			and math.max(0, toastRT.deadline - TRACE.now()) or nil,
		revived = toastRT.revived or 0,
		alphaRestored = toastRT.alphaRestored or 0,
	}
end
-- ---- t_4bae0617: the deterministic test toast ---------------------------
--
-- An upgrade toast otherwise needs a real bag item the scan happens to judge
-- an UPGRADE, which can take an hour of play — so nothing about its lifetime,
-- fade or dismiss behaviour could be checked on demand. `/up toasts` raises
-- one through the REAL path: the entry is queued exactly where a scan queues
-- one and drawn by showToastItem (no second renderer, no second queue), and
-- the message is built by buildToastMessage like any other show.
--
-- The synthetic entry carries NO link and NO item id, which is the point: the
-- icon falls back cleanly through the same `tex or TOAST_FALLBACK_ICON` the
-- real path uses, and buildToastMessage takes its documented fallback
-- wording. It touches NOTHING the scan owns — no toastedLinks (so the dedupe
-- set is not polluted), no ChestAdvisorDB.log (written only by a verdict), and
-- no baseline flag (toastSeenFirstScan is only ever set by
-- maybeToastUpgrades).
--
-- Returns { started, queued, dropped }: the first call draws immediately, the
-- second while one is up JOINS THE QUEUE (a rotation, never a second panel),
-- and the tail past TOAST_MAX is a stated drop like the scan's own.
local TOAST_TEST_NAME = "Test Upgrade"
ChestAdvisor.testToast = function(n)
	n = tonumber(n) or 1
	if n < 1 then n = 1 end
	local started, queued, dropped = 0, 0, 0
	for _ = 1, math.floor(n) do
		local entry = { name = TOAST_TEST_NAME, test = true }
		-- The cap is the same one a scan batch obeys, so a tester cannot use
		-- this to grow a queue the real path could never grow.
		if #toastQueue >= TOAST_MAX then
			toastDropped = toastDropped + 1
			dropped = dropped + 1
		else
			toastQueue[#toastQueue + 1] = entry
			queued = queued + 1
			if not toastActive then
				showToastItem(table.remove(toastQueue, 1))
				queued = queued - 1
				started = started + 1
			end
		end
	end
	return { started = started, queued = queued, dropped = dropped }
end
ChestAdvisor._maybeToastUpgrades = maybeToastUpgrades
ChestAdvisor._toastIsEnabled = toastIsEnabled
-- The lifetime as a SETTING (card t_d88b7f28, item 4). The slash handler lives
-- OUTSIDE this block (it cannot see these locals), so the setting is reached
-- through these entries — and `_toastSetLifetime` is the ONLY writer: it runs
-- the clamp above and returns what it STORED, so the caller's confirmation
-- quotes the clamped number and no second copy of the arithmetic exists. The two
-- bounds are published for the same reason: the usage message names the range
-- the clamp actually enforces.
ChestAdvisor._toastLifetime = toastLifetime
ChestAdvisor._toastSetLifetime = function(v)
	local stored = toastClampLifetime(v)
	ChestAdvisorDB.toast = ChestAdvisorDB.toast or {}
	ChestAdvisorDB.toast.lifetime = stored
	return stored
end
ChestAdvisor._toastLifetimeMin = TOAST_LIFETIME_MIN
ChestAdvisor._toastLifetimeMax = TOAST_LIFETIME_MAX
end
-- Fold (MightiePack Touchstone module): the toast panel/frame is created by
-- Enable() on first enabled load, not at file load.
ChestAdvisor._initToastSurface = initToastSurface
end


-- ChestAdvisor.scan() — the entry point every event routes through.
--
-- Order of operations:
--   1. Build the spec (class token + player's role + documented order).
--   2. If the class is unknown, or is hybrid without a recorded role →
--      UNKNOWN on every in-scope item, with a reason pointing at the
--      slash pick.
--   3. Walk bags 0..4 (the reagent bag on slot 5 is out of scope here;
--      equipment lives in the normal bags in game).
--   4. For each visible item whose equipLocation is one of the nine
--      armour locations, ask the client whether this character can use
--      it (nil or false → UNKNOWN). Out-of-scope items (weapons, off-
--      hand, neck, finger, trinket, shirt, tabard, trade goods) are
--      skipped and counted in the walk ledger, NOT judged.
--   5. Compare against whatever is in the row's own worn slot (if any);
--      the worn link is pre-read once per slot before the walk.
--   6. Draw the marker for UPGRADE; explain the reason for every row.
-- Captured once, here, under the names scan already calls. These are the
-- function objects the surfaces published above, not live lookups.
-- Fold (load order): same reason as above — Enable() publishes these.
local function maybeToastUpgrades(...)
	local f = ChestAdvisor._maybeToastUpgrades
	if type(f) == "function" then return f(...) end
end
local function refreshQuestMarkers(...)
	local f = ChestAdvisor.refreshQuestMarkers
	if type(f) == "function" then return f(...) end
end
ChestAdvisor.scan = function()
	-- B17 (card t_6696b35a): defer the scan while the client is in combat.
	-- type() == "function" (not a bare `and` call) so this guard cannot be
	-- the same text as the toast hold below — that hold is a different
	-- decision and its own test. InCombatLockdown is the original flag;
	-- UnitAffectingCombat is also checked because Forever may still
	-- return secret combat-stat numbers (GetHitModifier, GetCombatRatingBonus)
	-- while lockdown is missing or false — the live character-sheet scan
	-- raised at Verdict.playerHitPercent. The flag is the whole record of
	-- the request; PLAYER_REGEN_ENABLED (getFrame's OnEvent) is what runs it.
	-- VB-1 (Jia round-2 audit): both reads fail CLOSED, like the toast
	-- click's guard and readTotals' own inCombat above — a read that THROWS
	-- is treated as combat, because the cost of a wrong "not combat" is the
	-- scan reading the very secret combat numbers this deferral exists to
	-- keep it away from. (The shipped text this replaces read a throw as
	-- "not combat" and ran the scan mid-fight.)
	local inCombat = false
	if type(InCombatLockdown) == "function" then
		local ok, v = pcall(InCombatLockdown)
		if not ok or v then inCombat = true end
	end
	if not inCombat and type(UnitAffectingCombat) == "function" then
		local ok, v = pcall(UnitAffectingCombat, "player")
		if not ok or v then inCombat = true end
	end
	if inCombat then
		ChestAdvisor._scanDeferred = true
		-- Wonder audit A-3: the marks are a served answer too. A scan that
		-- completes clears them at its top; a deferred scan must not leave
		-- the previous scan's arrows (and their hover data) standing for the
		-- whole fight while the epoch gate already refuses the same rows to
		-- every other reader. The post-combat scan re-anchors them.
		clearMarkers()
		return ChestAdvisor.__verdicts or {}
	end
	ChestAdvisor._scanDeferred = nil
	ChestAdvisor._scanRuns = (ChestAdvisor._scanRuns or 0) + 1
	-- Card t_ee6dec52: the per-scan engine-call counter. A scan that finds every
	-- answer in the judgement memo leaves this at 0 — that is the AC4 observable
	-- ("a bag refresh does not re-run the engine").
	ChestAdvisor._engineCallsThisScan = 0

	-- Fold (card t_67fccbc5, audit K5): the verdict table the LAST scan left,
	-- captured before this scan replaces it (ChestAdvisor.__verdicts is assigned
	-- the new table above the bag walk). The tail compares the two key sets: a
	-- scan can change the ROWS without running the engine, and the open window
	-- has to hear about that too.
	local previousVerdicts = ChestAdvisor.__verdicts

	-- B17: one tooltip read per item link for THIS call. The same link is
	-- the candidate in several bag slots and the worn side of every row
	-- that compares against it. The lines are a function of the link, so a
	-- second read cannot change a verdict. The cache is a local: it dies
	-- with this call, including when the walk raises.
	local lineCache, lineReads, lineHits = {}, 0, 0
	local function cachedLines(link)
		if type(link) ~= "string" then
			lineReads = lineReads + 1
			return itemLines(link)
		end
		local hit = lineCache[link]
		if hit ~= nil then
			lineHits = lineHits + 1
			if hit == false then return nil end
			return hit
		end
		lineReads = lineReads + 1
		local lines = itemLines(link)
		if lines == nil then
			lineCache[link] = false
		else
			lineCache[link] = lines
		end
		return lines
	end

	local frame_ = getFrame()
	local verdicts = {}
	clearMarkers()

	local spec = buildSpec()
	local order = spec and spec.order
	local roleLabel = spec and spec.role or "class"

	-- (2) Class or hybrid-without-role: every in-scope item is UNKNOWN with a
	--     reason pointing at the slash pick.
	local classIsUnknown = (order == nil)

	-- E3 (AC-E1): pre-read *every* in-scope worn slot once, before the walk.
	-- The old code hard-wired slot 5 (chest) and the whole slot's tooltip read
	-- per item. This table is what the walk consults; nothing here touches a
	-- tooltip reader yet, so a nil for an empty slot is still nil — no
	-- fabricated zeros (AC-E4, gate 6).
	--
	-- Tier A (t_1c8e911b): the table is now KEYED BY THE WEAR SLOT INDEX
	-- (previously it was keyed by equip-location token). A token key cannot
	-- represent the TWO members of a finger/trinket pair — INVTYPE_FINGER
	-- appears twice (slots 11 and 12) and the second read would overwrite
	-- the first. Slot-index keys are the natural shared-side of both the
	-- single-scope and the pair-slot lookups; the walk below looks up by
	-- the row's own slot (for single scopes, EQUIP_SLOTS[loc]; for pairs,
	-- the weakest-of-pair pick). Nothing here is a rename — the table is
	-- internal to the scan.
	local wornLinks = {}
	if GetInventoryItemLink then
		-- The set of slots to read: every single-scope slot, plus BOTH pair
		-- members (11/12 and 13/14), deduplicated, plus slot 16 (main hand).
		--
		-- Slot 16 is NOT an in-scope slot and never becomes one: it is read
		-- here solely so the Tier B off-hand gate can see a two-hand
		-- commitment (G0 — a two-hander in the main hand means slot 17 reads
		-- nil, and a nil worn item is not an empty slot). Scope is decided by
		-- wornSlotFor(loc) below, which has no entry for slot 16, so the extra
		-- read adds no row and no skip count.
		local slots = {}
		local seen = {}
		for _, invSlot in pairs(EQUIP_SLOTS) do
			if not seen[invSlot] then slots[#slots+1] = invSlot; seen[invSlot] = true end
		end
		for _, pair in pairs(PAIR_SLOTS) do
			for _, invSlot in ipairs(pair) do
				if not seen[invSlot] then slots[#slots+1] = invSlot; seen[invSlot] = true end
			end
		end
		if not seen[16] then slots[#slots+1] = 16; seen[16] = true end
		for _, invSlot in ipairs(slots) do
			local link = GetInventoryItemLink("player", invSlot)
			if link ~= nil then
				wornLinks[invSlot] = link
			end
		end
	end

	-- Tier B (t_73e20edb): the off-hand gate's inputs, read ONCE per scan.
	--   offHandSpec  — the resolved spec (nil = unresolved -> G3 silence).
	--   mainHandLoc  — the WORN main-hand item's equip token (G0 detector).
	--   wornOffLoc   — the WORN slot-17 item's equip token (G4 comparator).
	-- All three are plain values by the time the walk starts, so the gate
	-- itself stays pure and the walk stays a single pass.
	local offHandSpec = nil
	local mainHandLoc = nil
	local wornOffLoc  = nil
	if Verdict and type(Verdict.offHandGate) == "function" then
		-- The CLASS is always available (UnitClass) and is always passed: even
		-- when the spec read fails, the gate must still be able to see that this
		-- is a Hunter and step aside, rather than report a G3 "no specialization
		-- resolved" for a character who cannot wear a shield in the first place.
		-- Only the ROLE comes from the (untrusted) spec read; the class and its
		-- display name come from UnitClass via readOffHandSpec, which also
		-- carries the class display name Verdict.substantiated compares the
		-- spec name against (card t_548f0341).
		offHandSpec = readOffHandSpec()
		local ml = wornLinks[16]
		if ml then mainHandLoc = equipLocation(itemIDOf(ml)) end
		local ol = wornLinks[17]
		if ol then wornOffLoc = equipLocation(itemIDOf(ol)) end
	end

	-- E3 (scope 3 / AC-E9): the walk ledger. AC-E9 requires reporting
	-- "items walked" and "items in scope" as two distinct numbers —
	-- itemsScanned is the total bag cells the walk inspected (in scope
	-- or not); itemsWalked is the in-scope subset that produced a
	-- verdict; perSkip maps an out-of-scope equip-location token to the
	-- count skipped at that token (the whole point of the maintainer's
	-- ruling: the token is what identifies WHY something was skipped —
	-- an INVTYPE_NECK skip and an INVTYPE_WEAPON skip are different
	-- skips and both must be named). capDropped counts UPGRADE items
	-- that hit the MARKER_MAX cap and were silently dropped (scope 5 —
	-- the cap stays at 64, the count is new). This ledger is the
	-- canonical record the AC-E9 diag print surfaces; a 0 itemsWalked
	-- with a non-zero bag is exactly how a regression to "everything is
	-- a chest" gets caught.
	local itemsScanned = 0
	local itemsWalked  = 0
	local perSkip      = {}
	local capDropped   = 0

	-- R10/AC20 (§7a part 3): publish the record BEFORE the render path.
	-- The bag walk calls makeMarker() (Render). Verdicts is a table reference;
	-- populating it by reference means any consumer reading
	-- ChestAdvisor.__verdicts (buildDiag, tests, slash diag) sees every row
	-- even if makeMarker raises on an individual item. Publishing after the
	-- walk (the pre-fix behaviour) means a raise inside makeMarker skips the
	-- assignment entirely (it's in the same scan body, not a separate
	-- function) — __verdicts keeps its previous value and buildDiag sees an
	-- empty table, which is exactly what session-1 captured (["verdicts"]={}
	-- ["rows"]={} sv-longhairs-1-reload.lua:16-20). A pcall around makeMarker
	-- alone stops the throw but does NOT fix this ordering.
	ChestAdvisor.__verdicts = verdicts

	-- (3) bag walk
	-- Card t_ee6dec52: the walk's container set is not `0..4` any more. The
	-- card's surface list names bags 1-4, the combined bag view, the bank and
	-- the reagent bank, so the list comes from the ONE builder
	-- (_walkContainers): the bag containers always, the bank's own containers
	-- while the bank window is up. The rest of the walk is unchanged — the
	-- same scope test, the same caps, the same one-judgement-per-row.
	for _, bag in ipairs(ChestAdvisor._walkContainers()) do
		local count = 0
		if C_Container and C_Container.GetContainerNumSlots then
			local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
			if ok and type(n) == "number" then count = n end
		end
		for slot = 1, count do
			local info
			if C_Container and C_Container.GetContainerItemInfo then
				local ok, i = pcall(C_Container.GetContainerItemInfo, bag, slot)
				if ok then info = i end
			end
			if info and type(info) == "table" then
				local link = info.hyperlink
				local id   = info.itemID or itemIDOf(link)
				local loc  = equipLocation(id)
				local equippedLink = false
				if type(link) == "string" then
					for _, wlink in pairs(wornLinks) do
						if wlink == link then equippedLink = true break end
					end
				end
				if link and id and type(id) == "number" then
					-- Every cell with a resolvable item id is "walked" in the
					-- AC-E9 sense — the total the walk inspected, before any
					-- scope split. The in-scope subset is itemsWalked, the
					-- out-of-scope split is perSkip.
					itemsScanned = itemsScanned + 1
				end
				-- E3 (AC-E1): in-scope iff the item's equipLocation is a key of
				-- EQUIP_SLOTS. Pre-Tier A that was the nine armour locations and
				-- everything else (weapons, off-hand, neck, finger, trinket,
				-- shirt, tabard, trade goods, reagents) was skipped, NOT judged.
				-- Tier A (t_1c8e911b) pulled neck (slot 2) and the finger / trinket
				-- pairs (slots 11/12, 13/14) in; the rest remains skipped: the old
				-- `loc == "INVTYPE_CHEST"` is exactly the chest-only false negative
				-- this card removes.
				local invSlot = wornSlotFor(loc)
				if not invSlot then
					-- Out of scope: count it so a regression to "everything is a
					-- chest/is a chest" is still visible (AC-E9 ledger). The token
					-- is what identifies the skip: an INVTYPE_NECK item is a neck
					-- skip, an INVTYPE_WEAPON is a main-hand weapon skip, etc.
					if link and id and type(id) == "number" and loc then
						perSkip[loc] = (perSkip[loc] or 0) + 1
					end
				end
				-- An item that is already worn is not a bag candidate. If the
				-- container API also returns it while the worn-link read is
				-- empty, judging it would call the equipped piece an upgrade
				-- for the slot it fills.
				if link and invSlot and id and type(id) == "number" and not equippedLink then
					itemsWalked = itemsWalked + 1
					local v, reason, arbDet
					local canUseV
					-- Fold: the diag row this fold builds below reads the weighted
					-- result, and the fold's own edit declares it inside the else
					-- branch that assigns it — out of the row's scope. Declared here.
					local w2
					local ulevel = (UnitLevel and UnitLevel("player")) or nil
					-- Card t_119d120c: every judged row's lines come from the
					-- ONE item reader. A third-party annotation on the rendered
					-- GameTooltip (RXPGuides' "Item used in guide: ...") is now
					-- neither read nor a suppression: the structured read is the
					-- client's own read of the ITEM, and carries none of it.
					local lines = cachedLines(link)
					-- E3 (AC-E1): read the worn link for THIS row's slot once here
					-- (not per branch, and not the hard-wired slot 5). The robe case:
					-- equipped slot is slot 5 for both INVTYPE_CHEST and INVTYPE_ROBE,
					-- but we look up by the row's own slot (single-scope) — slot 5 for
					-- both robe and chest. For pair scopes (Tier A, t_1c8e911b) the
					-- lookup asks for the WEAKEST pair member; see the pick below.
					local wornLink
					-- Card t_379344b6: set when the pair pick fails closed —
					-- both members unreadable — before the verdict chain runs.
					local pairDecline
					-- The two-opponent fold (Jeremy, Dec 5, 2026): pairFold
					-- is set when BOTH pair members are present and readable
					-- — the armour branch then judges the candidate against
					-- each member and keeps the better verdict, and pairAlt
					-- carries the losing judgement onto the row. The weapon
					-- branch sets pairAlt the same way when a one-hander is
					-- also judged against the off-hand weapon.
					local pairFold, pairAlt
					local rowJK = nil
					local pair = PAIR_SLOTS[loc]
					if pair then
						-- Tier A (AC-C): an EMPTY pair member is a legitimate free
						-- upgrade — the row's verdict compares the candidate against
						-- nil (an empty slot), which reads UPGRADE via Verdict gate 6.
						local s1, s2 = pair[1], pair[2]
						local l1, l2 = wornLinks[s1], wornLinks[s2]
						if not l1 or not l2 then
							-- A missing link is ambiguous — genuinely empty, or
							-- filled while the link read failed. Probe each
							-- missing member's slot by ID (pairSlotFilled): an
							-- answering ID fails the row closed with the ONE
							-- word, because gate 6's "no <word> equipped"
							-- would be a false claim about this pair.
							if (not l1 and pairSlotFilled(s1)) or (not l2 and pairSlotFilled(s2)) then
								pairDecline = PAIR_UNREADABLE_REASON
							else
								-- Empty member: the pick is nil and the row reads UPGRADE
								-- via the "no <word> equipped" reason, worded by
								-- evaluate's gate 6 from the slot word the row's own
								-- evaluate call below supplies (card t_d88b7f28).
								wornLink = nil
							end
						else
							local l1lines, l2lines = cachedLines(l1), cachedLines(l2)
							-- Card t_379344b6: a pair whose TWO members are both
							-- unreadable has no weaker member to name. Pre-card,
							-- the UNKNOWN the picker asked for fell through the
							-- v12 test and the member-1 pick below stayed — a fixed
							-- member, named as the opponent the row then compared
							-- against (or the reason blamed). That is not a
							-- verdict: the row fails closed with the ONE word the
							-- quest picker shares, and names no member.
							if pairBothUnreadable(l1lines, l1, l2lines, l2) then
								pairDecline = PAIR_UNREADABLE_REASON
							elseif pairMemberReadable(l1lines, l1)
								and pairMemberReadable(l2lines, l2) then
								-- THE TWO-OPPONENT FOLD (Jeremy, Dec 5,
								-- 2026): both members read, so neither is
								-- picked as "the weaker" — the armour
								-- branch below judges the candidate
								-- against EACH member and keeps the
								-- better verdict. The pick here is
								-- provisional (member 1, the pre-fold
								-- default); the branch replaces it with
								-- the fold's winner and records the
								-- losing judgement on the row. A pair
								-- with exactly one readable member
								-- keeps the head-to-head pick in the
								-- else arm, byte-for-byte (the Dec 1
								-- invariance).
								pairFold = { link1 = l1, link2 = l2, slot1 = s1, slot2 = s2 }
								wornLink = l1
							else
								-- Both members present: pick the WEAKER worn member to
								-- compare against. The candidate's verdict does NOT need
								-- to decide this — we ask the spec'd comparator "is
								-- member-1 strictly better than member-2?" (using the
								-- SAME role-aware spec the row's final verdict uses, so
								-- no numeric weight is invented, no class is assumed,
								-- and unknown words read UNKNOWN end-to-end).
								local v12, _ = ChestAdvisor._memoVerdict(
									ChestAdvisor._judgeKey("pair", l1, l2, nil, spec, l1lines, l2lines),
									function()
										return Verdict.evaluate(
											{ canUse = true, line = l1lines },
											{ line = l2lines },
											spec,
											nil,
											nil,
											(ChestAdvisor._totals())
										)
									end)
								-- v12 == "UPGRADE" means member-1 is strictly better than
								-- member-2 along the role's stat order (or wins the Armor
								-- tiebreak) → member-2 is the weaker. Otherwise member-1
								-- is the weaker (or indistinguishable — the row's final
								-- verdict against it will carry the UNKNOWN through).
								if v12 == "UPGRADE" then
									wornLink = l2
								else
									wornLink = l1
								end
							end
						end
					else
						-- Single scope: the row's own slot (EQUIP_SLOTS[loc]).
						wornLink = wornLinks[invSlot]
					end
					local wornLines = wornLink and cachedLines(wornLink) or nil
					-- Tier B (t_73e20edb), §5: the off-hand gate runs BEFORE the
					-- comparator and before the empty-slot shortcut. Its declines
					-- are structural — a two-hander closing the slot (G0), an
					-- unresolved spec (G3), a main-hand-only candidate (G5), a
					-- different off-hand class on the two sides (G4) — so they
					-- must not be reachable by the generic "slot is empty, so
					-- this fills it" UPGRADE. Every decline is a named reason with
					-- NO marker (the marker branch below is reached only when
					-- v == "UPGRADE", and a decline never returns UPGRADE).
					-- The gate returns nil for every non-off-hand row: scope is
					-- decided by EQUIP_SLOTS, not here.
					-- Tier C (t_b058b5df): the WEAPON family is judged on
					-- tooltip-read DPS, not on the armour stat order.
					-- INVTYPE_WEAPONOFFHAND is deliberately NOT a weapon row
					-- here — it stays on Tier B's off-hand path below (AC-D:
					-- "do not invent a second policy"). `loc` is a weapon
					-- token iff it is a key of Verdict.WEAPON_TOKENS.
					local isWeaponRow = Verdict
						and type(Verdict.WEAPON_TOKENS) == "table"
						and Verdict.WEAPON_TOKENS[loc] == true
					-- Card t_1677cd39: THE OTHER QUESTION about the same slot.
					-- An off-hand WEAPON is not a Tier C main-hand row (the token
					-- is deliberately absent from WEAPON_TOKENS), but for a
					-- character whose off hand HOLDS a weapon it is the item the
					-- slot exists for — the audit's I3b. It is judged by the SAME
					-- weapon comparator, against the worn OFF-HAND weapon, so both
					-- sides are read on their own numbers (its own stats, its own
					-- dps) instead of being refused as "out of scope".
					local isOffHandWeaponRow = false
					if not isWeaponRow and type(loc) == "string"
						and type(Verdict.OFF_HAND_WEAPON_TOKENS) == "table"
						and Verdict.OFF_HAND_WEAPON_TOKENS[loc] == true
						and type(Verdict.offHandHoldsWeapon) == "function" then
						isOffHandWeaponRow = Verdict.offHandHoldsWeapon(offHandSpec)
					end
					if isOffHandWeaponRow then isWeaponRow = true end
					local offHandDecline = nil
					-- The gate still runs for the off-hand WEAPON row: G0 (a
					-- two-hander in the main hand closes the slot) is structural
					-- and outranks the judgement, and G4 still refuses a worn item
					-- of another off-hand class. Only G2 has been amended, and only
					-- for the candidate this class's slot actually holds.
					if (not isWeaponRow or isOffHandWeaponRow) and Verdict
						and type(Verdict.offHandGate) == "function" then
						offHandDecline = Verdict.offHandGate(loc, wornOffLoc, mainHandLoc, offHandSpec)
					end
					-- Card t_379344b6: the pair's structural failure runs FIRST —
					-- a pair whose two members are both unreadable has no
					-- opponent to compare against, full stop. It is stated before
					-- the spec-degradation arms (classIsUnknown) because a ring or
					-- trinket row the character cannot READ of its worn pair is
					-- not fixed by resolving a role, and the reason the player
					-- gets must say what is actually true.
					if pairDecline ~= nil then
						v, reason = "UNKNOWN", pairDecline
					elseif isOffHandWeaponRow and offHandDecline ~= nil then
						-- A structural decline (G0: a two-hander in the main
						-- hand; G4: the worn slot holds another off-hand class)
						-- outranks the judgement — the slot is not available, so
						-- there is nothing to judge. Named reason, no marker.
						-- G0 alone carries the BLOCKED kind (the published
						-- offHandGateVerdict, defined with the quest path).
						v, reason = ChestAdvisor._offHandGateVerdict(offHandDecline), offHandDecline
					elseif isWeaponRow then
						-- The weapon read is the SAME reader every other
						-- path uses (card t_119d120c): C_TooltipInfo
						-- .GetHyperlink, positionally walked. The DPS
						-- comparator reads numbers the client prints; no
						-- stat weight is involved (AC-G).
						local wlines = cachedLines(link)
						lines = wlines
						wornLines = wornLink and cachedLines(wornLink) or nil
						-- D1 (the gate round 1): does this row's worn slot
						-- actually HOLD something? `wornLink` is the
						-- caller's fact -- non-nil means the slot is
						-- FILLED, so "no readable numbers" there is an
						-- unreadable item (UNKNOWN), not an empty slot
						-- (a legitimate fill). This is the distinction the
						-- pre-fix comparator tried to draw from
						-- `next(wornNumbers)`, which cannot work because
						-- wornNumbers is nil in BOTH cases.
						local wornSlotFilled = wornLink ~= nil
						-- W0/W1 — the §5.1 shape rules. A named decline, or
						-- nil to judge normally. The class token is always
						-- available (UnitClass); the off-hand token comes from
						-- the pre-read.
						local wdecline = nil
						-- t_2fc01686: any reason notes the combined side carries (the
						-- set-aside shield stats / the 50% pair factor) are appended to
						-- this row's verdict reason below, so the face of the verdict
						-- explains its own arithmetic. nil unless the W0 combined shape
						-- was this judgement.
						local w0Notes = nil
						local w0Meta = nil
						if type(Verdict.weaponGate) == "function" then
							wdecline = Verdict.weaponGate(loc, wornOffLoc, offHandSpec)
						end
						if wdecline ~= nil and wdecline == Verdict.REASON.W0 then
							-- Card t_562a6e80: the W0 shape (two-hander + occupied
							-- off-hand) is judged against the COMBINED main-hand +
							-- off-hand side -- the production shape PR #31 proved at
							-- the comparator -- not a flat UNKNOWN. An unreadable
							-- equipped half still fails closed (AC-B); every other
							-- decline passes through below untouched.
							local ohLink = wornLinks[17]
							local ohLines = ohLink and cachedLines(ohLink) or nil
							-- via ChestAdvisor._twoHandCombinedWorn: this walk runs
							-- OUTSIDE the quest-scope `do` block where the local
							-- lives, so it reaches the same function through the
							-- published table entry (the block's header comment is
							-- the rule). The quest-reward walk above calls the
							-- local directly, in scope.
							local side, failV, failR, notes, meta = ChestAdvisor._twoHandCombinedWorn(
								wornLink ~= nil, wornLines, true, ohLines,
								wornOffLoc)
							if failV ~= nil then
								wdecline = failR
							else
								wornLines = side
								wornSlotFilled = true
								wdecline = nil
								w0Notes = notes
								w0Meta = meta
							end
						end
						if wdecline ~= nil then
							v, reason = "UNKNOWN", wdecline
						else
							canUseV = canUse(id)
							if canUseV ~= true then
								-- Hard eligibility precedes the DPS compare,
								-- exactly as on the armour path. A false, nil
								-- or secret answer is silence — never a
								-- fabricated UPGRADE (AC-C).
								v = "UNKNOWN"
								if canUseV == false then
									-- Card t_da461166: the same DECISION family
									-- as the quest-reward walk above, through the
									-- same phraser — one wording for a refused
									-- weapon on every path. `lines` is this row's
									-- own candidate read; a nil read degrades to
									-- the generic sentence inside the phraser
									-- rather than guessing a requirement.
									reason = Verdict.cannotEquipReason(lines, spec)
									-- The level member of the family is
									-- Blocked, not Can't judge (Jeremy,
									-- Dec 5, 2026) — the same promotion the
									-- quest path above makes.
									if type(Verdict.cannotEquipLevel) == "function"
										and Verdict.cannotEquipLevel(lines, spec) ~= nil then
										v = "BLOCKED"
									end
								elseif safeIsSecret(canUseV) then
									reason = "the client returned the secret-value sentinel"
								else
									reason = "the client could not classify this weapon"
								end
							else
								-- Card t_16448f75: the ROLE-AWARE
								-- entry point — a caster's weapon is
								-- judged on its STATS, a melee weapon on
								-- its DPS, and DPS is the tie-break when
								-- the stats are level. ONE function, the
								-- same one the quest-reward judgement
								-- calls. Guarded like the gates above: a
								-- Verdict.lua that predates this card has
								-- no compareWeapon and degrades to
								-- exactly today's DPS comparator.
								if type(Verdict.compareWeapon) == "function" then
									local api = apiBySideOf(id, wornLink and itemIDOf(wornLink) or nil)
									-- Card t_1677cd39: the off-hand CONTEXT. The
									-- comparator is the one place the pair is
									-- decided, so that is where it is told what
									-- the off hand holds:
									--   * an off-hand row passes offHand = true:
									--     the candidate IS the off hand, compared
									--     against the worn off-hand weapon;
									--   * a main-hand row passes the WORN OFF
									--     HAND (slot 17) so a winning one-hander
									--     can promote the worn main hand into it
									--     and judge the pair as a set. Only for a
									--     character whose off hand holds a weapon:
									--     nobody else has a slot to promote into.
									-- nil for every other row, and nil ctx is the
									-- pre-card call byte-for-byte.
									local wctx = nil
									if isOffHandWeaponRow then
										wctx = { offHand = true }
									elseif w0Meta ~= nil and w0Meta.shieldSetAside == true then
										wctx = {
											candLoc = loc,
											shieldSetAside = true,
											setAsideLines = w0Meta.setAsideLines,
										}
									elseif w0Notes == nil
										and type(Verdict.offHandHoldsWeapon) == "function"
										and Verdict.offHandHoldsWeapon(offHandSpec) then
										local ohLink = wornLinks[17]
										wctx = { offFilled = ohLink ~= nil,
										         offLines = ohLink and cachedLines(ohLink) or nil }
									end
									-- Card t_2b9c5ad7 (rebase of t_1677cd39 onto the fail-open merge):
									-- BOTH sides of this hunk are kept. t_195a0e07 wrapped this call in
									-- _memoVerdict; t_1677cd39 gave it the off-hand context. The wctx is
									-- computed OUTSIDE the closure and is passed both to the comparator
									-- and into the cache key, so a memo hit can never answer a different
									-- off-hand context with this one's verdict.
									rowJK = ChestAdvisor._judgeKey("weapon", link, wornLink, invSlot, spec, wlines, wornLines, canUseV, wctx)
									v, reason, arbDet = ChestAdvisor._memoVerdict(
										rowJK,
										function()
											return Verdict.compareWeapon(wlines,
												wornLines, wornSlotFilled, spec, canUseV, api, wctx,
												(ChestAdvisor._totals()))
										end)
								else
									rowJK = ChestAdvisor._judgeKey("weapondps", link, wornLink, invSlot, spec, wlines, wornLines, canUseV)
									v, reason = ChestAdvisor._memoVerdict(
										rowJK,
										function()
											return Verdict.compareDPS(
												Verdict.weaponNumbers(wlines),
												wornLink and Verdict.weaponNumbers(wornLines) or nil,
												wornSlotFilled,
												spec)
										end)
								end
								if type(reason) == "string" and w0Notes ~= nil
									and not (type(arbDet) == "table" and arbDet.shieldGiveUp ~= nil) then
									for _, n in ipairs(w0Notes) do
										reason = reason .. " " .. n
									end
								end
								-- THE TWO-OPPONENT FOLD, weapon arm
								-- (Jeremy, Dec 5, 2026): a generic
								-- one-hander can go in EITHER hand, so on
								-- a character whose off hand holds a
								-- weapon it is ALSO judged against the
								-- worn off-hand weapon — through the
								-- comparator's off-hand channel, the very
								-- call an off-hand row makes — and the
								-- better verdict stands. The guards stand
								-- in for the off-hand gate, which by
								-- design routes an INVTYPE_WEAPON
								-- candidate to this channel (its G6)
								-- rather than judging it: the worn off
								-- hand must hold a weapon (like-for-like),
								-- and the slot must be filled. The losing
								-- judgement rides the row as pairAlt.
								if loc == "INVTYPE_WEAPON" and not isOffHandWeaponRow
									and w0Notes == nil
									and type(Verdict.compareWeapon) == "function"
									and type(Verdict.offHandHoldsWeapon) == "function"
									and Verdict.offHandHoldsWeapon(offHandSpec) then
									local ohLink = wornLinks[17]
									if ohLink ~= nil and ohLink ~= wornLink
										and (wornOffLoc == "INVTYPE_WEAPON"
											or wornOffLoc == "INVTYPE_WEAPONOFFHAND") then
										local ohLines = cachedLines(ohLink)
										local ohApi = apiBySideOf(id, itemIDOf(ohLink))
										local ohCtx = { offHand = true }
										local ohJK = ChestAdvisor._judgeKey("weapon", link, ohLink, 17, spec, wlines, ohLines, canUseV, ohCtx)
										local ov, oreason, oarb = ChestAdvisor._memoVerdict(
											ohJK,
											function()
												return Verdict.compareWeapon(wlines,
													ohLines, true, spec, canUseV, ohApi, ohCtx,
													(ChestAdvisor._totals()))
											end)
										local win, lose = pairFoldJudgements(
											{ v = v, r = reason, det = arbDet, link = wornLink, lines = wornLines, slot = invSlot, jk = rowJK },
											{ v = ov, r = oreason, det = oarb, link = ohLink, lines = ohLines, slot = 17, jk = ohJK },
											wlines, spec)
										rowJK = win.jk
										if win.link ~= wornLink then
											v, reason, arbDet = win.v, win.r, win.det
											wornLink, wornLines = win.link, win.lines
										end
										pairAlt = pairAltRecord(lose)
									end
								end
							end
						end
					elseif offHandDecline ~= nil then
						v, reason = ChestAdvisor._offHandGateVerdict(offHandDecline), offHandDecline
					elseif classIsUnknown then
						v = "UNKNOWN"
						if order == nil and (not type(roleLabel) or roleLabel == "class") then
							reason = "no role resolved for this class (the client spec read gave no usable role); run /up role <melee|spell>"
						else
							reason = "no stat order resolved for this character"
						end
					else
						canUseV = canUse(id)
						-- The row's own slot word (card t_d88b7f28, item 3) rides
						-- into evaluate, so an empty legs row reads "no legs
						-- equipped; …" at the SOURCE. The frozen gate-6 sentinel
						-- and its rewrite are gone: one vocabulary (SLOT_WORD),
						-- one place the sentence is built.
						local v2, r2
						if pairFold ~= nil then
							-- THE TWO-OPPONENT FOLD (Jeremy, Dec 5, 2026):
							-- the candidate is judged against EACH worn
							-- member of the pair — through the very memo
							-- keys this branch would use for either member
							-- alone, so the fold and a single-member scan
							-- can never disagree about a judgement — and
							-- the better verdict stands (pairFoldJudgements:
							-- rank, then the deciding-stat loss, then the
							-- total pool-share loss, then the lower slot).
							-- The winner becomes the row's opponent; the
							-- losing judgement rides the row as pairAlt, so
							-- the Full tooltip detail can show both.
							local function judgeMember(mlink)
								local mlines = cachedLines(mlink)
								local mjk = ChestAdvisor._judgeKey("armour", link, mlink, invSlot, spec, lines, mlines, canUseV)
								local mv, mr, mdet = ChestAdvisor._memoVerdict(
									mjk,
									function()
										return Verdict.evaluate(
											{ canUse = canUseV, line = lines },
											{ line = mlines },
											spec,
											apiBySideOf(id, itemIDOf(mlink)),
											slotWord(invSlot, loc),
											(ChestAdvisor._totals())
										)
									end)
								return mv, mr, mdet, mlines, mjk
							end
							local av, ar, adet, alines, ajk = judgeMember(pairFold.link1)
							local bv, br, bdet, blines, bjk = judgeMember(pairFold.link2)
							local win, lose = pairFoldJudgements(
								{ v = av, r = ar, det = adet, link = pairFold.link1, lines = alines, slot = pairFold.slot1, jk = ajk },
								{ v = bv, r = br, det = bdet, link = pairFold.link2, lines = blines, slot = pairFold.slot2, jk = bjk },
								lines, spec)
							v2, r2, w2 = win.v, win.r, win.det
							wornLink, wornLines = win.link, win.lines
							rowJK = win.jk
							pairAlt = pairAltRecord(lose)
						else
							rowJK = ChestAdvisor._judgeKey("armour", link, wornLink, invSlot, spec, lines, wornLines, canUseV)
							v2, r2, w2 = ChestAdvisor._memoVerdict(
								rowJK,
								function()
									return Verdict.evaluate(
										{ canUse = canUseV, line = lines },
										{ line = wornLines },
										spec,
										-- Card t_548f0341 (Defect 2): the client's own
										-- stat read for both sides; nil when the API
										-- cannot read them (fail-closed, unchanged).
										apiBySideOf(id, wornLink and itemIDOf(wornLink) or nil),
										slotWord(invSlot, loc),
										(ChestAdvisor._totals())
									)
								end)
						end
						v, reason, arbDet = v2, r2, w2
					end
					-- Card t_d8de0090: WHAT was set aside, recorded at the
					-- read the verdict was decided on. AC-D: the raw
					-- surface (/up diag) keeps the COUNT and the RAW LINES;
					-- the tooltip is the surface that NAMES them
					-- (Verdict.partialNote). Both sides are recorded — the
					-- equipped item's chrome is the other half of this
					-- comparison — through the ONE helper the tooltip also
					-- falls back to, with the same client stat read
					-- (`apiBySideOf` on this row's own ids), so the note and
					-- this record can never name different lines.
					local ignoredNow = (Verdict
						and type(Verdict.ignoredLines) == "function")
						and Verdict.ignoredLines(lines, wornLines,
							apiBySideOf(id, wornLink and itemIDOf(wornLink) or nil))
						or nil
					-- Card t_b8c890e6 (item 3): the FOREIGN half, recorded the
					-- same way — the lines set aside on BOTH sides, candidate
					-- first then worn, through the ONE helper Verdict owns. The
					-- tooltip's partialReadSuffix composes the same splitForeign
					-- over these same recorded strings, so the raw record and
					-- the player surface disclose the SAME lines — and /up diag
					-- now prints it beside ignored=N as foreign=N
					-- foreignLines=…, exactly what the tooltip counts.
					local foreignNow = (Verdict
						and type(Verdict.foreignLines) == "function")
						and Verdict.foreignLines(lines, wornLines)
						or nil
					if type(v) == "string" and type(reason) == "string" then
						verdicts[link] = {
							bag = bag, slot = slot, id = id,
							verdict = v,
							reason = reason,
							-- Card t_8e171c28: the arbitration's own answer for a
							-- trade-off the model could judge — state, driving
							-- term, margin, band, context, confidence, survival,
							-- flip and the buff flag. nil on every other row, so
							-- a pre-card row shape is unchanged and the tooltip's
							-- pre-card branches stay reachable. NOT persisted into
							-- SavedVariables (diagHistory keeps headers only —
							-- card t_6696b35a — so this table lives and dies with
							-- the scan, exactly like `lines`/`api` above).
							-- Card t_58762500: the engine's arbitration table rides
							-- the row's detail (`d.arbitration`, set by
							-- Verdict.evaluate's trade-off seam). The weighted
							-- numbers stay on `d` itself, so the row keeps both.
							arbitration = (type(arbDet) == "table"
								and type(arbDet.arbitration) == "table")
								and arbDet.arbitration or nil,
							-- The order detail's structured fields, carried
							-- flat for the window row's headline (Jeremy,
							-- Dec 5, 2026): the deciding stat, the fence /
							-- veto marks with their data, and the sized
							-- movement as terms. Read from arbDet — the
							-- detail BOTH paths produce (evaluate's w2 on
							-- the armour path, compareWeapon's detail on
							-- the weapon path, whose rows never carried
							-- decidedBy before) — and kept under its own
							-- key so no existing reader of the flat fields
							-- above changes what it sees. nil when the
							-- comparator produced no detail (the DPS-only
							-- fall-through): those rows keep the stored
							-- reason as their row text.
							judgement = (type(arbDet) == "table") and {
								decidedBy = arbDet.decidedBy,
								orderOutcome = arbDet.orderOutcome,
								speedNote = arbDet.speedNote,
								healerHint = arbDet.healerHint,
								caveat = arbDet.caveat,
								tradeOffText = arbDet.tradeOffText,
								shieldGiveUp = arbDet.shieldGiveUp,
								poolFenced = arbDet.poolFenced,
								gainFenced = arbDet.gainFenced,
								levelingVetoed = arbDet.levelingVetoed,
								mirrorFenced = arbDet.mirrorFenced,
								mirrorUpgraded = arbDet.mirrorUpgraded,
								reverseTiered = arbDet.reverseTiered,
								weaponRelief = arbDet.weaponRelief,
								weaponReliefHeld = arbDet.weaponReliefHeld,
								poolFloor = arbDet.poolFloor,
								sized = arbDet.sized,
								tieBreak = (type(arbDet.tieBreak) == "table") and arbDet.tieBreak or nil,
							} or nil,
							role = roleLabel,
							-- Card t_3a744b4a: the weighted total this row was decided on
							-- and the profile that supplied the weights. Two scalars, so a
							-- persisted diag row stays small; nil on every outcome that did
							-- not come from the weights (a weapon row, a decline).
							weighted = w2 and w2.total or nil,
							profile = w2 and w2.profile or nil,
							decidedBy = w2 and w2.decidedBy or nil,
							-- The headline's display label (v0.3.65-beta):
							-- rides beside the bare word, read by the
							-- tooltip headline alone.
							decidedByLabel = w2 and w2.decidedByLabel or nil,
							orderOutcome = w2 and w2.orderOutcome or nil,
							caveat = w2 and w2.caveat or nil,
							tradeOffText = w2 and w2.tradeOffText or nil,
							-- Card t_c4911603: the signed ranked deltas when a
							-- tiebreaker decided the row, nil otherwise (same
							-- two-scalar economy as `weighted`/`profile`: one
							-- short string, and only on tiebroken rows).
							tiebreak = w2 and w2.tiebreak or nil,
							-- (Phase 2B) the priced set-bonus crossing this row's
							-- verdict judged on, when one crossed — nil on every
							-- non-set and zero-delta pair, so those rows are
							-- byte-identical. The headline clause is already in
							-- `reason` (evaluate appends it); the tooltip's
							-- arithmetic tag is re-derived from the same plan.
							setBonus = (type(arbDet) == "table"
								and type(arbDet.setBonus) == "table")
								and arbDet.setBonus or nil,
							-- About-even tie-break payload (computed once in Verdict;
							-- UI reads this directly without re-deriving a winner).
							tieBreak = (type(arbDet) == "table"
								and type(arbDet.tieBreak) == "table")
								and arbDet.tieBreak or nil,
							-- The two-opponent fold (Jeremy, Dec 5, 2026): the
							-- LOSING judgement of a pair fold — a pair-slot
							-- candidate judged against both worn members, or
							-- a one-hander judged against both hands — so
							-- the Full tooltip detail can show both
							-- judgements, one line each. nil on every row
							-- the fold did not decide, so a pre-fold row
							-- shape is unchanged.
							pairAlt = pairAlt,
							-- The richer diag row (t_9ad3d462 part 3): everything plan s4
							-- PASS/FIX/KILL grades from, per item. Raw stat lines (<=30, already
							-- capped by TooltipLines), raw CanUseItem type+value, the player level
							-- and the character class token. UPGRADE rows gain anchorDiag from
							-- anchorMarker below; probes P1/P2/P5 read the same values, one site.
							canUse = canUseV,
							canUseType = type(canUseV),
							level = ulevel,
							class = classToken(),
							lines = lines,
							-- Tooltip surface (card t_ed71a583): the worn item's LINK
							-- for THIS row, so the tooltip's "vs <equipped>" clause can
							-- name the item the verdict was decided against. Nothing
							-- else reads it; nil on an empty slot (including the empty
							-- member of a finger/trinket pair), which is exactly the
							-- state the delta line must stay silent about.
							wornLink = wornLink,
							-- E3 (scope 7): the key name is legacy from the chest-only
							-- era of the scan. Its value is now "the raw worn-side
							-- lines for THIS row's own slot" — read from wornLinks[loc]
							-- (the row's own equip-location row, not slot 5). For a
							-- chest row the value is identical to the pre-E3 behaviour;
							-- for a legs row it is the legs slot's worn lines, etc.
							-- The key name is preserved verbatim (zero churn; no sibling
							-- keys added) per this card's scope item 7.
							chestWornLines = wornLines,
							-- E3 (scope 3): the row's own slot info, so the diag print
							-- and AC-E4 reason can name it. Not a rename — new fields
							-- on top of the preserved legacy key.
							equipLoc = loc,
							invSlot = invSlot,
							-- The slot this verdict was JUDGED against (card t_d580ef0c):
							-- the worn slot holding the opponent the row named — for
							-- a finger/trinket pair the fold's winning member, for
							-- an empty pair its EMPTY member (wornLink is nil
							-- there). The Upgrades tab's Equip button targets THIS
							-- slot and never the client's default-slot guess.
							equipSlot = ChestAdvisor._judgedEquipSlot(invSlot, wornLink, wornLinks),
							slotWord = slotWord(invSlot),
							-- Card t_d8de0090 (AC-D): the lines this row's
							-- read skipped, verbatim and in the order met.
							-- nil when nothing was skipped, so a fully-read
							-- row's record (and the SavedVariables dump) is
							-- byte-identical to before this card. The RAW
							-- surface keeps these lines; the player-facing
							-- tooltip renders the names instead
							-- (Verdict.partialNote), and /up diag prints both
							-- this list and its count.
							ignored = (type(ignoredNow) == "table" and #ignoredNow > 0)
								and ignoredNow or nil,
							-- Card t_b8c890e6 (item 3): the addon lines set aside on
							-- either side, verbatim and in the order met — nil when
							-- nothing was set aside, so a fully-read row's record
							-- (and the SavedVariables dump) stays byte-identical to
							-- before this card. The RAW surface keeps the COUNT and
							-- the RAW LINES, exactly as ignored above; the tooltip
							-- renders the same strings as its count clause
							-- ("N addon line(s) not read").
							foreign = (type(foreignNow) == "table" and #foreignNow > 0)
								and foreignNow or nil,
							-- Tier B (review §6): the spec bucket for this character
								-- ("required" / "allowed" / "irrelevant"). Recorded on
								-- OFF-HAND rows only — it is that slot's policy, and on
								-- every other row the field would be noise a reader
								-- would have to learn to ignore. nil means the policy
								-- could not be resolved, which is itself the G3 answer.
								-- Card t_548f0341 (Defect 1): recorded BESIDE whether
								-- the identity was substantiated, so a refusal stays
								-- auditable and the owner can see what a higher-level
								-- character (a real spec name) reports. NOTE: written
								-- as an explicit block, not `x and false or nil` —
								-- that idiom collapses a `false` answer to nil, which
								-- would erase the very distinction this field exists
								-- to record.
								shieldPolicy = (invSlot == 17
									and Verdict and type(Verdict.shieldPolicy) == "function")
									and (Verdict.shieldPolicy(offHandSpec) or "unresolved") or nil,
								specSubstantiated = (function()
									if invSlot ~= 17 then return nil end
									if not (Verdict and type(Verdict.substantiated) == "function") then
										return nil
									end
									return Verdict.substantiated(offHandSpec or {})
								end)(),
							}
						local diagRow = verdicts[link]
						if rowJK ~= nil and type(ChestAdvisor._rowJudgeKey) == "table" then
							ChestAdvisor._rowJudgeKey[diagRow] = rowJK
						end
						-- Card t_ee6dec52: the ROW IS THE ANSWER every surface
						-- reads. It is stamped with the epoch it was judged in
						-- and filed in the one judgement store; the arrow, the
						-- quest mark and GearAPI all read this same table
						-- (through _judgement / _isUpgrade / _markKind), so
						-- there is no way for the public answer to differ from
						-- the mark the player sees.
						diagRow.__epoch = ChestAdvisor._judgeEpoch
						ChestAdvisor._judgements[link] = diagRow
						ChestAdvisor._judged = true
						if canUseV ~= nil and canUseV ~= true and canUseV ~= false then
							diagRow.canUseString = tostring(canUseV)
						end
						-- The marker is the PRIMARY outcome — and only a marker
						-- that is actually pinned to its visible slot can BE the
						-- outcome. anchorMarker decides based on what the client
						-- exposes for this (bag, slot) pair: visible item button
						-- → pin + show; absent/hidden → suppress (the created-
						-- but-hidden frame carries the diagnostic).
						-- Pool-allocate as before: markerNext indexes into markerPool
						-- so two scans (or two slots) never collide on the same
						-- pool slot; #markerPool is the count of frames created so
						-- far and the pool can grow past the active count after
						-- a clear (frames are reused, not recreated, which is
						-- the point of a pool).
						-- E3 (scope 5): the cap stays 64; what changes is the silence.
						-- Previously a UPGRADE row past the cap got no marker and no
						-- reason — the player could not tell it apart from a bug.
						-- Now the row keeps its UPGRADE verdict, the marker is still
						-- not created (the cap is the cap), and capDropped increments
						-- so the walk ledger in the scan tail names the count. The
						-- reason text is unchanged; the diag record (via verdicts[link],
						-- the table reference) carries the count for /up diag.
						-- Card t_89440dfa: BOTH marks ride this ONE branch — the
						-- green arrow for UPGRADE and the amber chip for TRADE_OFF.
						-- anchorMarker draws whichever the frame's own __verdict
						-- names, so there is no second mark path and no second cap.
						-- Card t_ee6dec52: the mark's KIND comes from the store
						-- (_markKind), the same call GearAPI answers from, so a
						-- row the API calls an upgrade is the row that gets the
						-- arrow — one decision, three readers.
						local markKind = ChestAdvisor._markKind(link)
						if markKind then
							if markerNext < MARKER_MAX then
								markerNext = markerNext + 1
								-- Card t_e9a07624 (B4): pass the ROW's own slot
								-- word down, so the hover cannot invent "chest".
								-- verdicts[link].slotWord was written a few lines
								-- above from this row's own invSlot.
								local slotWordText = slotWord(invSlot)
								local markVerdict = "UPGRADE"
								local f = makeMarker(markerNext, link, markVerdict, reason, roleLabel, slotWordText, diagRow.arbitration)
								local anchored = anchorMarker(f, bag, slot, link, slotWordText)
								-- Attach the anchor diagnostic to the verdict so
								-- /upgrade diag and the tests can explain "why
								-- is this row's marker shown / suppressed."
								if anchored and type(f.__anchorDiag) == "string" then
									verdicts[link].anchorDiag = f.__anchorDiag
								end
							else
								-- Cap hit: the slot stays eligible (verdict is still
								-- UPGRADE); only the marker is not pinned. Count the
								-- drop so the ledger can state it.
								capDropped = capDropped + 1
								verdicts[link].capDropped = true
							end
						end
					end
				end
			end
		end
	end

	-- (6) expose the verdicts table so the slash diag and the tests can
	--     walk it by link.  Note: the same-reference assignment
	--     `ChestAdvisor.__verdicts = verdicts` already happened BEFORE the
	--     bag walk (the §7a part 3 ordering fix, see above) — the tail only
	--     re-sets the diag snapshot, which is genuinely post-walk (it depends
	--     on the final `verdicts` content and the walk's own GetTime stamp).
	if not ChestAdvisor.diag then
		ChestAdvisor.diag = {}
	end
	ChestAdvisor.diag.verdicts = verdicts
	ChestAdvisor.diag.lastScanTime = GetTime and GetTime() or (STUB and STUB.now)

	-- E3 (scope 3): the walk ledger is persisted here as the canonical
	-- record the AC-E9 diag print reads. A reader must be able to answer
	-- "why did this item produce no marker?" from this ledger alone —
	-- per-equip-location skip counts are the whole point of the maintainer's
	-- ruling (the token is what identifies WHY an item was skipped). The
	-- capDropped field is scope item 5: the cap stays (64), but how many
	-- UPGRADE items it silently dropped is now stated instead of hidden.
	ChestAdvisor.diag.ledger = {
		itemsScanned = itemsScanned,
		itemsWalked  = itemsWalked,
		perSkip      = perSkip,
		capDropped   = capDropped,
		classState   = classIsUnknown and "unknown" or "class",
		role         = roleLabel,
	}

	-- B15 (card t_6696b35a): do not rewrite probe.scanRaw.
	--
	-- The per-scan tooltip dump was the self-serving record for the tank
	-- vocabulary card (t_89440dfa). That card has landed; the lines it needed
	-- still live on the in-memory verdict row, and /up diag persists them
	-- once (see buildDiag). Copying them into ChestAdvisorDB.probe.scanRaw on
	-- every scan was the bulk of the per-character SavedVariables file.
	--
	-- An ordinary scan leaves the key unset, and clears one a previous build
	-- already loaded, so the next logout does not write the blob back. The
	-- rest of .probe (a /up probe record, the R9 takenAt) is not replaced.
	--
	-- This nils a KEY inside the live table. It does not delete any
	-- SavedVariables file, including an orphaned per-character ChestAdvisor.lua
	-- left from when the advisor was its own addon.
	if type(ChestAdvisorDB) == "table" and type(ChestAdvisorDB.probe) == "table" then
		ChestAdvisorDB.probe.scanRaw = nil
	end
	ChestAdvisor._scanCache = { reads = lineReads, hits = lineHits }

	-- Toast (t_632f27e9): consume the SAME verdict set the marker reads. This
	-- inherits the scan's hard eligibility gate in full — only rows already
	-- judged UPGRADE are considered, and an item the character cannot use never
	-- reaches UPGRADE (AC-E2). Pure presentation; no evaluation here.
	maybeToastUpgrades(verdicts)

	-- Quest reward arrows (t_c3fe7d1d): a SECOND input surface. Its own refresh
	-- walks the reward frame's buttons through the SAME comparator and draws the
	-- bag arrow on each UPGRADE. Refreshing here keeps the quest surface current
	-- on an ordinary rescan too; the quest events + frame hooks are what keep it
	-- current when only the reward panel re-renders.
	refreshQuestMarkers()

	-- U4 (card t_c01331a2): the character-pane hint. Pure PRESENTATION over the SAME
	-- verdict set the bag marker just rebuilt — it reads ChestAdvisor.__verdicts and
	-- adds no evaluation. Refreshed here so a rescan (bag churn, an equip, a login)
	-- also updates the pane while it is open; the pane's own OnShow hook and the
	-- scan-event path below cover the "only the pane changed" case.
	if type(ChestAdvisor.refreshPaperDollHints) == "function" then
		ChestAdvisor.refreshPaperDollHints()
	end

	-- U5 (card t_c01331a2): the vendor surface. Its own refresh, scheduled from the
	-- merchant events and the merchant frame's OnShow; re-run here so an ordinary
	-- rescan cannot leave a vendor mark pointing at a stale verdict.
	if type(ChestAdvisor.refreshVendorMarkers) == "function" then
		ChestAdvisor.refreshVendorMarkers()
	end

	-- Wonder audit A-2: the judgement store follows THIS scan. The walk above
	-- filed one row per judged link in `_judgements` and never removed any,
	-- while this scan's own verdict table is rebuilt from scratch — so the
	-- tooltip and the Ledger dropped an item the moment it left the bags, but
	-- GearAPI (which reads the store through `_judgement`) kept answering for
	-- it: sell an upgrade, rescan, and IsUpgrade still said true and GetGain
	-- still handed out the old verdict for an item the player no longer has.
	-- A bag change does NOT invalidate, by the store's own design, so the
	-- epoch gate cannot retire these rows; the scan that owns the store has
	-- to. Reconcile here, at the tail of a COMPLETED scan: a combat-deferred
	-- scan returns earlier with the previous verdicts and must not prune
	-- against a set it did not build. Rows from a superseded epoch are not
	-- this block's business — `_judgement` already refuses those, and the
	-- next invalidation's scan reconciles the store then.
	for link in pairs(ChestAdvisor._judgements) do
		if verdicts[link] == nil then
			ChestAdvisor._judgements[link] = nil
		end
	end

	-- Card t_ee6dec52: the arrows have been re-judged (the four triggers all
	-- invalidate and rescan), so the public OnChanged surface fires once, here,
	-- after every surface has read the same store. A scan that answered purely
	-- from the memo re-drew the same marks and is not a change: no fire.
	-- Fold (card t_67fccbc5, audit K5): "the engine did not run" is NOT the same
	-- thing as "nothing changed". Selling, mailing, banking or equipping an item
	-- takes it out of the bag walk while every link still in the bags answers
	-- from the memo — _engineCallsThisScan is 0, and a row that was on screen is
	-- gone. So the condition is the pair: the engine ran, OR the judged link set
	-- is not the one the last scan left. A scan whose answer set is identical
	-- still fires nothing, which is what this gate has always promised.
	local answersChanged = ChestAdvisor._engineCallsThisScan > 0
	if not answersChanged then
		if type(previousVerdicts) ~= "table" then
			answersChanged = next(verdicts) ~= nil
		else
			for link in pairs(verdicts) do
				if previousVerdicts[link] == nil then answersChanged = true; break end
			end
			if not answersChanged then
				for link in pairs(previousVerdicts) do
					if verdicts[link] == nil then answersChanged = true; break end
				end
			end
		end
	end
	if answersChanged then
		ChestAdvisor._fireChanged()
	end

	return verdicts
end

-- Test + slash diag access. Wonder audit A-3: the feed serves only
-- current-epoch rows (servedRow), so the Ledger and the pack window go
-- quiet in the invalidation window instead of listing superseded verdicts
-- GearAPI already refuses. A fresh table per call: the stored table itself
-- is NOT filtered — the disagreement log and the diagnostics read the
-- previous scan's rows on purpose — and no consumer can mutate the store
-- through the feed.
ChestAdvisor.getVerdicts = function()
	local out = {}
	for link, row in pairs(ChestAdvisor.__verdicts or {}) do
		if servedRow(row) ~= nil then out[link] = row end
	end
	return out
end

ChestAdvisor.roleFor = function(token)
	if type(token) ~= "string" then return nil end
	local r = ChestAdvisorDB and ChestAdvisorDB.role and ChestAdvisorDB.role[token]
	if type(r) == "string" then return r end
	if type(r) == "table" and type(r.role) == "string" then return r.role end
	return nil
end

-- The disagreement log and the slash handler are their own scope so
-- their locals do not sit in the main chunk (Lua 5.1 caps it at 200).
do
local function initLogAndSlash()
local toastIsEnabled = ChestAdvisor._toastIsEnabled
-- card t_d88b7f28, item 4: the toast lifetime SETTING, reached through the toast
-- scope's own clamp (one implementation, in that block; see _toastSetLifetime).
local toastLifetime = ChestAdvisor._toastLifetime
local toastSetLifetime = ChestAdvisor._toastSetLifetime
local toastLifetimeMin = ChestAdvisor._toastLifetimeMin
local toastLifetimeMax = ChestAdvisor._toastLifetimeMax
local maybeToastUpgrades = ChestAdvisor._maybeToastUpgrades
-- ---- #5 Disagreement log (t_bc9c69d3) ---------------------------------------
--
-- WHAT THIS IS. Touchstone judges every in-scope item and never learns whether
-- it was right. When the player PUTS ON an item the advisor did not call
-- UPGRADE, that is the strongest signal available: he disagreed with it. Those
-- cases are the concrete input the future "real Prot order" card needs — real
-- logged examples instead of a theorised weight table.
--
-- READ-ONLY BY CONSTRUCTION. This records; it does not judge. It reads the
-- scan's own in-memory verdict set (`ChestAdvisor.__verdicts`, rebuilt each
-- scan at :2534) and writes ONLY `ChestAdvisorDB.log`. It registers no frame,
-- triggers no scan, and mutates no verdict row (AC-G).
--
-- ORDERING (load-bearing). The lookup happens on the PLAYER_EQUIPMENT_CHANGED
-- EVENT, before the event's own `ChestAdvisor.scan()` runs (the OnEvent arm in
-- getFrame). That ordering is what makes the lookup see the PRE-equip verdict:
-- the item was in the bag, was judged, and — when the scan is a login scan —
-- __verdicts still holds the previous scan's row for it. If the record ran
-- after the rescan, the equipped item would already be out of the bag and its
-- row gone.
--
-- THE LOGIN CAVEAT, stated honestly. On the FIRST login of a session
-- __verdicts is empty (the scan has not run yet), so a player who logs in
-- wearing gear triggers no entry — there is nothing to compare against.
-- __verdicts then survives until the next scan. A scan runs on every login,
-- zone-in, bag update and equip change, so by the time the player equips
-- anything the previous scan's rows are in hand. The gap is narrow and, when
-- hit, the code logs NOTHING and says so in the comment — it never invents a
-- verdict, never logs UNKNOWN as if it were a judgement, and never forces a
-- scan just to fill the log (AC-B).
--
-- BOUNDED (AC-C): a ring buffer on COUNT, cap 50, oldest dropped first. This
-- is the codebase's own DIAG_HISTORY pattern (:2996/:3042) applied to a longer
-- list. The cap holds even when the SAME link is equipped repeatedly: the
-- "already the newest entry" check below suppresses a run of identical
-- consecutive entries (drag an item on and off, or swap a pair), so a burst of
-- one item cannot evict real disagreements — while two DIFFERENT disagreements
-- on the same link, separated by another, are both kept.

local LOG_CAP = 50                 -- ring buffer length; oldest dropped first

-- Card t_e9a07624 (B6): which verdicts are DISAGREEMENTS. "Agreement is not a
-- disagreement" is not the only exclusion — an UNKNOWN is not a CALL the player
-- overrode, it is "Touchstone could not judge this". The pre-fix predicate
-- skipped only UPGRADE, so the owner's own SavedVariables recorded a
-- `Bow of Plunder` row with verdict=UNKNOWN and reason "not judged: a two-handed
-- weapon takes your off-hand" — a refusal, filed as evidence that he disagreed.
-- That pollutes the exact corpus this log exists to collect. Only a NAMED
-- negative — NOT_UPGRADE or TRADE_OFF — is a disagreement; anything else
-- (UNKNOWN, or a verdict the comparator has not produced yet) is not logged.
local function isDisagreement(verdict)
	return verdict == "NOT_UPGRADE" or verdict == TRADE_OFF_VERDICT
end

-- Card t_e9a07624 (B6): the timestamp, made meaningful. The old entry carried
-- `time = GetTime()`, which is SECONDS SINCE THE CLIENT STARTED — it resets
-- every session, so the owner's live entry read `t=843551.62`, a number that
-- says nothing about when it happened. The log now stores BOTH: `time` keeps the
-- monotone session clock (ordering, and the field the existing tests read), and
-- `at` is the wall-clock epoch (`time()`), which is what a human reads. The
-- PRINTED form below renders `at` through `date()`, with a session-clock
-- fallback only when that GetTime value belongs to the client session that
-- is running now. A number left over from before the last reload is not an age.
local function wallClock()
	if type(time) == "function" then
		local ok, t = pcall(time)
		if ok and type(t) == "number" then return t end
	end
	-- Forever's classic client does not expose os.time (`time` is nil). The
	-- server clock is the WoW API that is present on Classic Era.
	local getServer = rawget(_G, "GetServerTime")
	if type(getServer) == "function" then
		local ok, t = pcall(getServer)
		if ok and type(t) == "number" then return t end
	end
	return nil
end

-- UTC civil date from a unix timestamp, for a client whose `date` is nil.
-- Howard Hinnant's civil_from_days. Month-day hour:minute, same shape as
-- date("%m-%d %H:%M").
local function formatUnix(ts)
	ts = math.floor(ts)
	local z = math.floor(ts / 86400) + 719468
	local era = math.floor(z / 146097)
	local doe = z - era * 146097
	local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524)
		- math.floor(doe / 146096)) / 365)
	local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
	local mp = math.floor((5 * doy + 2) / 153)
	local d = doy - math.floor((153 * mp + 2) / 5) + 1
	local m = mp + (mp < 10 and 3 or -9)
	local sod = ts % 86400
	if sod < 0 then sod = sod + 86400 end
	local hh = math.floor(sod / 3600)
	local mm = math.floor((sod % 3600) / 60)
	return string.format("%02d-%02d %02d:%02d", m, d, hh, mm)
end

local function formatSession(sec)
	sec = math.floor(sec)
	if sec < 0 then sec = 0 end
	local m = math.floor(sec / 60)
	local h = math.floor(m / 60)
	m = m % 60
	if h > 0 then return string.format("session %dh%02dm", h, m) end
	return string.format("session %dm%02ds", m, sec % 60)
end

-- Format a stored entry's wall clock for the player. `date`/`time` are the
-- os library and are nil on this Forever client, which is why every row used
-- to read "no wall clock". Prefer a real timestamp. The `time` field is
-- GetTime — seconds since this client process started, reset by /reload —
-- so it is only an age when it still falls inside the clock that is running
-- now. A value saved in an earlier process (the pre-0.8.1 rows whose stored
-- uptime is hundreds of hours) prints "earlier", not "session 230h23m".
local function formatEntryTime(when, session)
	if type(when) == "number" then
		if type(date) == "function" then
			local ok, s = pcall(date, "%m-%d %H:%M", when)
			if ok and type(s) == "string" and s ~= "" then return s end
		end
		local ok, s = pcall(formatUnix, when)
		if ok and type(s) == "string" and s ~= "" then return s end
	end
	if type(session) == "number" then
		local now = nil
		if type(GetTime) == "function" then
			local ok, t = pcall(GetTime)
			if ok and type(t) == "number" then now = t end
		end
		if type(now) == "number" and session >= 0 and session <= now + 1 then
			return formatSession(session)
		end
		return "earlier"
	end
	return "no wall clock"
end

-- The log store on the per-character DB. Same shape as ChestAdvisorDB.role /
-- .toast / .tooltip — no new store, no new declaration; ChestAdvisorDB is
-- already SavedVariablesPerCharacter (Touchstone.toc:7).
local function logStore()
	if type(ChestAdvisorDB) ~= "table" then return nil end
	local log = ChestAdvisorDB.log
	if type(log) ~= "table" then
		log = {}
		ChestAdvisorDB.log = log
	end
	return log
end

-- Is the newest entry already this exact disagreement? Used to collapse a run
-- of identical consecutive entries (same link, same slot, same verdict) into
-- one — see the BOUNDED note above for why that is the right dedupe and not a
-- blanket "seen this link" set.
local function logHasNewest(log, link, slot, verdict)
	local n = #log
	local last = n > 0 and log[n] or nil
	return type(last) == "table"
		and last.link == link and last.verdict == verdict and last.slot == slot
end

-- Record ONE disagreement, if this worn link has a NAMED negative row.
local function logOne(slot, link)
	if type(slot) ~= "number" or type(link) ~= "string" then return end

	-- The scan's own row for this exact link — the same key the scan writes
	-- with (verdicts[link] = {…} at :2736). Absent (login-before-first-scan,
	-- or an item picked up since the last scan) → log NOTHING.
	local row = ChestAdvisor.__verdicts and ChestAdvisor.__verdicts[link]
	if type(row) ~= "table" then return end
	local verdict = row.verdict
	if type(verdict) ~= "string" then return end
	-- B6: only a NAMED negative is a disagreement. UPGRADE is agreement;
	-- UNKNOWN is "could not judge" — neither is the player overriding a call.
	if not isDisagreement(verdict) then return end

	local log = logStore()
	if not log then return end
	if logHasNewest(log, link, slot, verdict) then return end

	-- The eight fields, every one from an existing source. `role` off the
	-- scan's own row (written at :2740 from roleLabel); `roleSource` from the
	-- SAME resolver the scan/diag use — resolvedRole — never recomputed,
	-- never defaulted. `time` from GetTime() is the codebase's monotone session
	-- clock (kept for ordering and for the existing readers); `at` (card
	-- t_e9a07624, B6) is the wall-clock epoch, which is the field a human reads.
	-- `slotName` (B6) is the SLOT WORD the player knows ("chest", "main hand"),
	-- read from the row's own equipment location — the same source the hover
	-- uses — so a listing says "main hand", not "18".
	--
	-- NOTE the two-name capture: resolvedRole returns (word, source), and
	-- wrapping the call in parentheses would silently take only the first
	-- return, putting the ROLE WORD in roleSource. It must be a multi-assign.
	local _, roleSource = resolvedRole(classToken())
	table.insert(log, {
		time       = (GetTime and GetTime()) or (STUB and STUB.now) or 0,
		at         = wallClock(),
		slot       = slot,
		slotName   = slotWord(wornSlotFor(equipLocation(itemIDOf(link)))),
		link       = link,
		verdict    = verdict,
		reason     = row.reason,
		role       = row.role,
		roleSource = roleSource,
		-- Card t_baea7949: the state this verdict was ARBITRATED to, when the
		-- engine answered the pair -- the same field the tooltip and the window
		-- read their word from, recorded here so the Log tab can read it too.
		-- One short string, nil on every other row; an entry written before the
		-- field existed has no key and renders the token's word, which is what
		-- that entry recorded. `reason` above is already the arbitrated
		-- sentence, so without this the Log's word and its own reason line
		-- could name one entry two ways.
		arbState   = (type(row.arbitration) == "table"
			and type(row.arbitration.state) == "string")
			and row.arbitration.state or nil,
		-- B6 (Wonder audit Part B): the decline CAUSE, recorded the same way
		-- and for the same reason — the Log tab shows the decline clause for
		-- an entry, and the clause is keyed by cause. One short string, nil
		-- on every row the model did not decline; an entry written before
		-- this field existed has no key and shows no clause, which is what
		-- that entry recorded.
		arbCause   = (type(row.arbitration) == "table"
			and row.arbitration.declined == true
			and type(row.arbitration.cause) == "string")
			and row.arbitration.cause or nil,
	})
	while #log > LOG_CAP do table.remove(log, 1) end
end

-- The previous equip event's worn set, used ONLY on the payload-less path
-- below. Session state, never persisted: it is a diff baseline, not a record.
local lastWorn = nil

-- Record the disagreement for a newly worn slot, if there is one.
--
-- PRIMARY PATH — `changedSlot` is the event's own equipmentSlot payload (the
-- INVSLOT_* the client says changed; PaperDollInfoDocumentation.lua:386,
-- payload equipmentSlot/hasCurrent). That is the authoritative answer to
-- "which slot", so we read the link straight from it.
--
-- FALLBACK PATH — if the event carries no payload (an older build, or any
-- caller that fires the event bare), we diff the whole worn set against the
-- previous event's snapshot and treat every changed slot as newly worn. This
-- exists so the feature cannot silently record nothing in game just because a
-- client omits the payload. When there is no baseline yet (the first equip
-- event of a session) the snapshot is taken WITHOUT logging — the same "no
-- login wall" choice the toast makes — so a login equip does not mis-record
-- everything already worn.
local function logDisagreement(changedSlot)
	if not GetInventoryItemLink then return end
	if type(changedSlot) == "number" then
		local ok, link = pcall(GetInventoryItemLink, "player", changedSlot)
		if ok then
			logOne(changedSlot, link)
			-- Keep the diff baseline coherent when one exists, so a later
			-- payload-less fire never diffs against a stale snapshot and
			-- reports a phantom "newly worn". O(1); nil when the slot was
			-- emptied (a removal is not an equip).
			if type(lastWorn) == "table" then
				lastWorn[changedSlot] = type(link) == "string" and link or nil
			end
		end
		return
	end
	-- 1..19: the client's INVSLOT_* range (NUM_INVSLOTS, see the stub's own
	-- note on the camelot character frame's 20 slot buttons).
	local now = {}
	for slot = 1, 19 do
		local ok, link = pcall(GetInventoryItemLink, "player", slot)
		if ok and type(link) == "string" then now[slot] = link end
	end
	if type(lastWorn) == "table" then
		for slot, link in pairs(now) do
			if lastWorn[slot] ~= link then logOne(slot, link) end
		end
	end
	lastWorn = now
end
ChestAdvisor._logDisagreement = logDisagreement

-- Read surface + test access.
ChestAdvisor.getLog = function()
	return ChestAdvisorDB and ChestAdvisorDB.log or nil
end

ChestAdvisor.formatLogStamp = function(entry)
	if type(entry) ~= "table" then return formatEntryTime(nil, nil) end
	return formatEntryTime(entry.at, entry.time)
end

-- ---- Slash commands ----------------------------------------------------------
-- F3 (the maintainer, carried on this card rather than grown): `/up rescan` routed and
-- echoed correctly but was never LISTED here, so the one surface a player learns
-- commands from stayed silent about it (pre-existing at 3862c2a, not a
-- regression). One line is added, in the same lowercase player-word idiom as its
-- neighbours. Nothing else in this listing changed.
local function helpText()
	return "Touchstone — item upgrade advisor (head, shoulders, chest, back, wrists, hands, waist, legs, feet, neck, finger, trinket, off hand; weapons judged on tooltip DPS)\n"
		.. "  /ts opens the window (aliases: /up = /upgrade = /chestadvice = /ts)\n"
		.. "  /ts help       this help\n"
		.. "  /ts scale <0.5-1.5>  window scale (also the Settings slider; saved across /reload)\n"
		.. "  A green arrow marks an upgrade. Nothing is marked when an item is not an upgrade. On the character sheet the arrow means a bag item is an upgrade for that slot.\n"
		.. "  /up role <r>   record the focus role for a hybrid class (melee||spell; when unset, Auto follows your talents)\n"
		.. "  /up role clear clear the recorded role for this class\n"
		.. "  /up spec [key||name||auto]  which spec Touchstone scores gear for (overrides talents and /up role; auto follows talents)\n"
		.. "  /up talents    show the talent trees Touchstone reads and what Auto picked (read-only)\n"
		.. "  /up context <leveling||dungeon||raid>  what the advice is judged for (persisted per character; default leveling)\n"
		.. "  /up posture <survival-first||balanced||threat-first>  how much a threat loss may veto or a threat gain may promote (tank specs; persisted per character; default balanced)\n"
		.. "  /up probe      run the Phase D probes P0/P1/P2/P5 (read-only)\n"
		.. "  /up toast <on||off>  turn the \"Upgrade found!\" toast on or off (persisted; default on)\n"
		.. "  /up toasts / /up testtoast  raise one \"Test Upgrade\" toast NOW — the real panel and the real path\n"
		.. "  /up toast lifetime <s>  seconds the toast stays up, 1-30 (persisted; default 3.5)\n"
		.. "  /up toastdebug [on||off||dump]  print every transition of one toast with GetTime stamps\n"
		.. "                 (off by default; /up toasts raises one, dump prints the last lines)\n"
		.. "  /up tooltip <on||off>  turn the item-tooltip verdict line on or off (persisted; default on)\n"
		.. "  /up detail <full||compact||upgrades>  how much the tooltip shows (persisted; default full)\n"
		.. "  /up glyphs <on||off>  colorblind-safe marker glyphs (persisted; default on)\n"
		.. "  /up bagmark <on||off>  green up-arrows on upgrades in your bags, the bank and quest rewards (persisted; default on)\n"
		.. "  /up reset      restore the display defaults (tooltip detail, tooltip line, toast, markers) and clear a chosen Gear-for spec (back to Auto); does not clear /up role or the log\n"
		.. "  /up log        list the disagreement log — items you equipped that Touchstone did not call an upgrade (persisted; last 50)\n"
		.. "  /up log clear  empty the disagreement log\n"
		.. "  /up rescan     re-scan your bags now — the marks are drawn from a fresh read (an upgrade, or no mark)\n"
		.. "  /up diag       write a SavedVariables + global diag record, print rows + walk ledger to chat"
end

-- Which roles the slash command will accept for this character? The
-- ORDERS table already encodes which classes are hybrid, so "melee" and
-- "spell" are both valid words for PALADIN/SHAMAN, and only "melee" is
-- valid for WARRIOR/ROGUE/HUNTER/DRUID, and only "spell" for MAGE/PRIEST/
-- WARLOCK. A valid word for any OTHER class is rejected here on the
-- grounds that a Warrior's role choice is a Warrior's, not a Hunter's.
local function acceptedRoleFor(token)
	if type(token) ~= "string" then return nil end
	local table_ = Verdict and Verdict.ORDERS and Verdict.ORDERS[token]
	if not table_ then return nil end
	for role in pairs(table_) do return role end
	return nil
end

local function cmdRole(msg)
	local word = msg:match("^role%s+(%a+)%s*$")
	if word == "clear" then
		local token = classToken()
		if token and type(ChestAdvisorDB.role) == "table" then
			ChestAdvisorDB.role[token] = nil
		end
		-- Card t_ee6dec52: a role choice is a JUDGEMENT setting, so it is one
		-- of the four invalidation triggers (equipment, level, weapon skill,
		-- settings). Clearing it re-judges rather than re-drawing.
		ChestAdvisor._invalidateJudgements("role clear")
		ChestAdvisor.scan()
		return true, "role cleared for this class"
	end
	if word then
		local w = word:lower()
		local token = classToken()
		if type(token) == "string" and Verdict and Verdict.ORDERS then
			local table_ = Verdict.ORDERS[token]
			if table_ and table_[w] then
				ChestAdvisorDB.role = ChestAdvisorDB.role or {}
				ChestAdvisorDB.role[token] = w
				-- Card t_ee6dec52: the role IS the judgement's spec, so recording
				-- one invalidates the memo before the rescan.
				ChestAdvisor._invalidateJudgements("role " .. w)
				ChestAdvisor.scan()
				return true, "recorded role for this class: " .. w
			end
		end
		return false, "rejected: '" .. w .. "' is not a recorded role for this class (melee | spell for a hybrid; "
			.. (token or "a pure class has a single documented order") .. ")"
	end
	return false, "usage: /up role <melee||spell||clear>"
end

local function cmdSpec(msg)
	local rest = msg:match("^spec%s*(.*)$") or ""
	rest = rest:gsub("^%s+", ""):gsub("%s+$", "")
	local token = classToken()
	local function listText()
		local parts = { "auto (follow talents)" }
		for _, e in ipairs(ChestAdvisor.specsFor(token)) do
			parts[#parts + 1] = e.key .. " (" .. e.name .. ")"
		end
		return table.concat(parts, ", ")
	end
	local function currentText()
		local key = ChestAdvisor.gearForKey()
		if key then
			local e = ChestAdvisor.lookupSpec(token, key)
			return (e and e.name or key) .. " (chosen)"
		end
		-- Precedence is chosen spec > /up role > talents. Auto names a
		-- recorded role when one is set, so the line is not read as
		-- "talents only". (fk/gearfor-auto-label) The tree is the talent
		-- pick (autoTalentPick), not the client spec read, which on Forever
		-- names the class.
		local auto = ChestAdvisor.autoGearForText(token)
		local role = playerRole(token)
		if type(role) == "string" and role ~= "" then
			return auto .. ", with /up role " .. role
		end
		return auto
	end
	if rest == "" then
		return true, "gearing for " .. currentText()
			.. " — options: " .. listText()
			.. " — usage: /up spec <key||name||auto>"
	end
	local parsed = ChestAdvisor.parseSpecArg(token, rest)
	if parsed == "auto" then
		ChestAdvisor.setGearFor(nil)
		return true, "gearing for " .. currentText()
	end
	if parsed then
		ChestAdvisor.setGearFor(parsed)
		local e = ChestAdvisor.lookupSpec(token, parsed)
		return true, "gearing for " .. ((e and e.name) or parsed) .. " (chosen)"
	end
	return false, "rejected: '" .. rest .. "' is not a spec for this class — options: " .. listText()
end

-- /up context — WHAT the advice is judged for (card t_1c9d5a17). Bare prints the
-- current context and its one-line meaning, because "is it still on leveling?"
-- is the question a player actually types; a word sets it, in any casing.
--
-- The unknown-word path REFUSES and changes nothing: a mistyped word must not
-- land the player in a different situation than the one they are in (the
-- rejected word is quoted back, and the three options are named).
local function cmdContext(msg)
	local lower = msg:lower()
	local word = lower:match("^context%s+(%S+)%s*$")
	if word == nil then
		if lower:match("^context%s*$") ~= nil then
			local cur = contextWord()
			return true, "context is " .. cur .. " — " .. CONTEXT_BY_WORD[cur].meaning
				.. "  (change with /up context leveling||dungeon||raid)"
		end
		return false, "usage: /up context <leveling||dungeon||raid>"
	end
	local stored = setContextWord(word)
	if stored == nil then
		return false, "context must be one of: leveling, dungeon, raid (got '" .. word
			.. "'); nothing changed"
	end
	return true, "context " .. stored .. " — " .. CONTEXT_BY_WORD[stored].meaning
end

-- /up posture — how the Tank authority weighs survival against threat for a
-- tank profile (card t_794d4051, S2, design §5; every owned tank key since
-- t_48df0c04). Bare prints the current
-- posture and its one-line meaning; a word sets it, in any casing; anything
-- else is REFUSED and nothing changes (the rejected word is quoted back and
-- the three options are named).
local function cmdPosture(msg)
	local lower = msg:lower()
	local word = lower:match("^posture%s+(%S+)%s*$")
	if word == nil then
		if lower:match("^posture%s*$") ~= nil then
			local cur = postureWord()
			return true, "tank posture is " .. cur .. " — " .. POSTURE_BY_WORD[cur].meaning
				.. "  (change with /up posture survival-first||balanced||threat-first)"
		end
		return false, "usage: /up posture <survival-first||balanced||threat-first>"
	end
	local stored = setPostureWord(word)
	if stored == nil then
		return false, "tank posture must be one of: survival-first, balanced, threat-first (got '"
			.. word .. "'); nothing changed"
	end
	return true, "tank posture " .. stored .. " — " .. POSTURE_BY_WORD[stored].meaning
end

-- /up toast <on|off> — persist the notification setting on the EXISTING
-- per-character store (AC-E). A missing key reads as ON (toastIsEnabled treats
-- anything but an explicit `false` as enabled), so an existing character with no
-- `toast` table gets the toast by default — a missing-key read is never OFF.
local function cmdToast(msg)
	-- /up toast lifetime <seconds> (card t_d88b7f28, item 4). Until this, the
	-- only way to change the toast's lifetime was to hand-edit SavedVariables:
	-- toastLifetime() read `ChestAdvisorDB.toast.lifetime` and NOTHING wrote it.
	-- The value goes through toastClampLifetime — the ONE clamp — so the setter
	-- stores exactly what the reader would have produced, and a typo'd 300 is
	-- stored as 30 rather than accepted and clamped later. A non-number is
	-- REJECTED (not coerced to the default) and the message names the range.
	local raw = msg:match("^toast%s+lifetime%s*(.*)$")
	if raw ~= nil then
		raw = raw:gsub("%s+$", "")
		if raw == "" then
			return true, "toast lifetime is " .. tostring(toastLifetime())
				.. "s — usage: /up toast lifetime <seconds, " .. toastLifetimeMin
				.. "-" .. toastLifetimeMax .. ">"
		end
		local n = tonumber(raw)
		if n == nil or n ~= n then
			return false, "toast lifetime must be a number of seconds, "
				.. toastLifetimeMin .. "-" .. toastLifetimeMax
				.. " (got '" .. raw .. "')"
		end
		local stored = toastSetLifetime(n)
		if stored ~= n then
			-- Say so: a silently corrected setting reads like a failed command.
			return true, "toast lifetime " .. tostring(stored) .. "s (clamped from "
				.. tostring(n) .. ", range " .. toastLifetimeMin .. "-"
				.. toastLifetimeMax .. ")"
		end
		return true, "toast lifetime " .. tostring(stored) .. "s"
	end
	local word = msg:match("^toast%s+(%a+)%s*$")
	if word == nil then
		local on = toastIsEnabled()
		return true, "toast is currently " .. (on and "on" or "off")
			.. ", lifetime " .. tostring(toastLifetime())
			.. "s — usage: /up toast <on||off> | /up toast lifetime <seconds>"
	end
	local w = word:lower()
	ChestAdvisorDB.toast = ChestAdvisorDB.toast or {}
	if w == "on" then
		ChestAdvisorDB.toast.enabled = true
	elseif w == "off" then
		ChestAdvisorDB.toast.enabled = false
		-- Retract whatever is on screen. This must NOT run through the scan
		-- path with an empty table while enabled, or it would consume the
		-- login baseline early and let the first real scan toast a pre-existing
		-- bag state. The disabled branch inside maybeToastUpgrades only clears.
		maybeToastUpgrades({})
	else
		return false, "usage: /up toast <on||off>"
	end
	return true, "toast " .. w
end

-- /up toasts (alias /up testtoast) — t_4bae0617: raise the upgrade toast on
-- demand, so its lifetime, fade and dismiss can be checked without waiting
-- for a real upgrade to drop. It goes through ChestAdvisor.testToast, which
-- queues and shows through the REAL path.
local function cmdTestToast()
	if type(ChestAdvisor.testToast) ~= "function" then
		return false, "the toast surface is not loaded (is the Touchstone module off?)"
	end
	if not toastIsEnabled() then
		return false, "the toast is off — /up toast on, then /up toasts"
	end
	ChestAdvisor.testToast(1)
	local st = type(ChestAdvisor.toastState) == "function"
		and ChestAdvisor.toastState() or {}
	return true, string.format(
		"test toast: %s | queued: %s | lifetime: %.1fs — /up diag reports fired and the measured time",
		st.shown and "showing" or "not showing", tostring(st.queue or 0),
		tonumber(st.lifetime) or 0)
end

-- /up toastdebug [on|off|dump] — t_fe7a636a: the toast's transition trace.
-- Off by default. Every line is the client's own GetTime at three decimals,
-- and `dump` prints the last lines back because a toast is on screen for
-- seconds: the point is to read the trace AFTER it is gone.
local function cmdToastDebug(msg)
	local word = (msg:match("^toastdebug%s+(%a+)%s*$") or ""):lower()
	if type(ChestAdvisor.toastDebug) ~= "function" then
		return false, "the toast surface is not loaded (is the Touchstone module off?)"
	end
	if word == "" then word = nil end
	local ok, out = ChestAdvisor.toastDebug(word)
	return ok ~= false, out
end

-- /up tooltip <on|off> — the sibling of /up toast, on the SAME per-character
-- store (AC-F: no new store). A missing key reads as ON (TOOLTIP_UI.enabled treats
-- anything but an explicit `false` as enabled), so a fresh character sees the
-- line without typing anything. Bare `/up tooltip` reports state and usage.
local function cmdTooltip(msg)
	local word = msg:match("^tooltip%s+(%a+)%s*$")
	if word == nil then
		local on = TOOLTIP_UI.enabled()
		return true, "tooltip is currently " .. (on and "on" or "off")
			.. " — usage: /up tooltip <on||off>"
	end
	local w = word:lower()
	ChestAdvisorDB.tooltip = ChestAdvisorDB.tooltip or {}
	if w == "on" then
		ChestAdvisorDB.tooltip.enabled = true
	elseif w == "off" then
		ChestAdvisorDB.tooltip.enabled = false
	else
		return false, "usage: /up tooltip <on||off>"
	end
	return true, "tooltip " .. w
end

-- /up detail <full|compact|upgrades> — the U2 detail setting (card t_cf2ad83c).
-- Its own subword rather than an arm of /up tooltip, so the tooltip toggle's
-- existing on|off contract (and its usage string) is untouched. Same store,
-- same missing-key discipline: absent reads as full.
local function cmdDetail(msg)
	local word = msg:match("^detail%s+(%a+)%s*$")
	if word == nil then
		return true, "tooltip detail is currently " .. TOOLTIP_UI.detail()
			.. " — usage: /up detail <full||compact||upgrades>"
	end
	local w = word:lower()
	if not TOOLTIP_UI.details[w] then
		return false, "usage: /up detail <full||compact||upgrades>"
	end
	ChestAdvisorDB.tooltip = ChestAdvisorDB.tooltip or {}
	ChestAdvisorDB.tooltip.detail = w
	return true, "tooltip detail " .. w
end

-- /up glyphs <on|off> — the colorblind-safe marker shapes. Same per-character
-- store as the tooltip and the toast. A missing key reads as ON (only an
-- explicit false hides the glyphs; audit C2 made them the default).
local function glyphsOn()
	return ChestAdvisor._glyphsOn()
end

local function cmdGlyphs(msg)
	local word = msg:match("^glyphs%s+(%a+)%s*$")
	if word == nil then
		local on = glyphsOn()
		return true, "marker glyphs are currently " .. (on and "on" or "off")
			.. " — usage: /up glyphs <on||off>"
	end
	local w = word:lower()
	if w ~= "on" and w ~= "off" then
		return false, "usage: /up glyphs <on||off>"
	end
	ChestAdvisorDB.markers = ChestAdvisorDB.markers or {}
	ChestAdvisorDB.markers.glyphs = (w == "on")
	if type(ChestAdvisor.scan) == "function" then ChestAdvisor.scan() end
	return true, "marker glyphs " .. w
end

-- /up bagmark <on|off> — the green arrows in the bags and on quest rewards.
-- Card t_ee6dec52, section A: ONE toggle, default ON. A missing key reads as ON
-- (only an explicit `false` turns the arrows off), so a character whose saved
-- table predates this key keeps the arrows it has always had.
--
-- WHAT IT DOES NOT TOUCH: the judgement (GearAPI.IsUpgrade answers exactly as
-- before), the amber trade-off chips, the hover explanations and the tooltip
-- lines. The card's AC7 is "removes every arrow and nothing else", so the only
-- thing this key gates is the arrow itself — the scan below re-draws every
-- surface from the same store, so a toggle moves marks and nothing else.
--
-- The rescan is a REDRAW, not a re-judge: no epoch bump, so the verdict memo
-- answers every row and the engine is not run again for a display setting.
local function cmdBagMark(msg)
	local word = msg:match("^bagmark%s+(%a+)%s*$")
	if word == nil then
		return true, "bag arrows are currently " .. (ChestAdvisor._bagMarkOn() and "on" or "off")
			.. " — usage: /up bagmark <on||off>"
	end
	local w = word:lower()
	if w ~= "on" and w ~= "off" then
		return false, "usage: /up bagmark <on||off>"
	end
	ChestAdvisorDB.bagMark = (w == "on")
	if type(ChestAdvisor.scan) == "function" then ChestAdvisor.scan() end
	return true, "bag arrows " .. w
end

-- /up reset — restore the four Settings defaults in ONE pass and say so in ONE
-- line. Card t_4ddeae90 (defect 2): the Settings button used to fire the four
-- subcommands above in sequence, and the slash wrapper echoes a success once per
-- call, so one click printed four lines where a hand-toggled setting prints one.
--
-- The fix is NOT an echo-suppression flag on the shared path. A quiet mode that
-- leaked into the normal path would silently kill the confirmation on the
-- individual toggles — the exact regression this card warns about — and it would
-- put a second owner on the echo decision. Instead the reset is ONE command that
-- writes through the SAME four writers above, so each ChestAdvisorDB key still
-- has exactly one place its values are spelled, and it returns one summary. The
-- four writers' own confirmations are discarded on purpose: their writes are the
-- point, the line below is what the player sees.
--
-- It also clears a chosen Gear-for spec (back to Auto). It does not clear
-- /up role or the disagreement log. Precedence stays chosen > /up role >
-- talents, so clearing the chosen spec lets a recorded role apply again.
local function cmdReset()
	cmdDetail("detail full")
	cmdTooltip("tooltip on")
	cmdToast("toast on")
	cmdGlyphs("glyphs on")
	ChestAdvisor.setGearFor(nil)
	return true, "settings reset to defaults: tooltip detail full, tooltip line on,"
		.. " toast on, marker glyphs on; chosen Gear-for spec cleared (back to Auto)"
end

-- /ts scale <0.5-1.5> — the window scale the Settings slider also writes.
-- The host already persists that number (U6); this is the command a player
-- can type. The host owns the clamp. Absent host: say so, do not error.
local function cmdScale(msg)
	local host = rawget(_G, "StatForge")
	if type(host) ~= "table" or type(host.SetWindowScale) ~= "function" then
		return false, "window scale is unavailable"
	end
	local lo, hi = 0.5, 1.5
	if type(host.WindowScaleBounds) == "function" then
		lo, hi = host.WindowScaleBounds()
	end
	local bounds = tostring(lo) .. "-" .. tostring(hi)
	local num = msg:match("^scale%s+([%d%.]+)%s*$")
	if num == nil then
		local cur = 1
		if type(host.GetWindowScale) == "function" then cur = host.GetWindowScale() end
		return true, "window scale is " .. tostring(cur)
			.. " — usage: /ts scale <" .. bounds .. ">"
	end
	local n = tonumber(num)
	if type(n) ~= "number" then
		return false, "usage: /ts scale <" .. bounds .. ">"
	end
	local applied = host.SetWindowScale(n)
	return true, "window scale " .. tostring(applied)
end

-- /up log — the disagreement log's read surface (t_bc9c69d3). Prints the
-- entries OLDEST-FIRST, one line each, and an explicit empty message when
-- there is nothing to print (never silence — an empty log must be
-- distinguishable from a broken command). /up log clear empties it with a
-- plain `= {}`: no file operation, no SavedVariables write beyond the table
-- itself, which the client persists on logout as always.
-- The item's name for a log line: the same derivation the Log tab uses
-- (LogTab.lua's itemName) — the client's own name for the link when it
-- answers, else the bracketed name the link itself carries, else the link.
local function logItemName(link)
	if type(link) ~= "string" then return tostring(link) end
	if C_Item and type(C_Item.GetItemInfo) == "function" then
		local ok, n = pcall(C_Item.GetItemInfo, link)
		if ok and type(n) == "string" and n ~= "" then return n end
	end
	return link:match("%[(.-)%]") or link
end

local function cmdLog(msg)
	local w = (msg:match("^log%s+(%a+)%s*$") or ""):lower()
	if w == "clear" then
		ChestAdvisorDB.log = {}
		return true, "disagreement log cleared"
	end
	if w ~= "" then
		-- A bare `/up log` lists; `clear` empties. Anything else is a miss
		-- (likely a typo of `clear`) and says so rather than printing the
		-- list under a word the player did not ask for.
		return false, "usage: /up log [clear]"
	end
	local log = ChestAdvisorDB and ChestAdvisorDB.log or nil
	if type(log) ~= "table" or #log == 0 then
		return true, "no disagreements logged yet (equip an item Touchstone did not call an upgrade and it is recorded here)"
	end
	local lines = { "disagreements logged: " .. tostring(#log) .. " (oldest first)" }
	for i = 1, #log do
		local e = log[i]
		if type(e) == "table" then
			-- Card t_e9a07624 (B6): a wall-clock stamp and a SLOT WORD, not a
			-- session-relative number and a raw slot index. An entry written
			-- before this card has no `at`/`slotName`. A previous session's
			-- GetTime is not an age, so that row prints "earlier".
			-- Card t_ab9a2e66 (R1): the verdict FIELD renders through the ONE
			-- word map the tooltip and the Log tab already share — same item,
			-- one vocabulary. `TOOLTIP_UI` is this chunk's own local, so the
			-- map cannot be absent here (unlike LogTab, a separate TOC entry
			-- that can paint before this file loads). No second table and no
			-- fallback branch: word() already owns both degenerate cases.
			-- Card t_baea7949: `entryWord` IS that map, asked with the entry's
			-- own recorded arbitration state -- the same helper the Log tab
			-- reads, so this list and the tab cannot name one entry two ways.
			-- The token map alone prints the pre-arbitration word.
			-- B9 (Wonder audit Part B): the line is the Log tab's shape —
			-- stamp, slot word, item NAME, player word, reason. It used to
			-- end `role=%s(%s) link=%s reason=%s`: a developer's fields
			-- (the role and its source, the raw link) in a player's chat.
			-- The role stays in the stored entry and in /up diag; the tab
			-- never showed it either, and this list now matches the tab.
			local stamp = formatEntryTime(e.at, e.time)
			local slotLabel = type(e.slotName) == "string" and e.slotName
				or ("slot " .. tostring(e.slot))
			-- B6 consistency: the reason is the DISPLAY reason — what the
			-- Log tab shows, decline clause included — asked with what the
			-- entry recorded, in the shape displayReason reads. The stored
			-- reason stays raw in the entry and in /up diag.
			lines[#lines + 1] = string.format(
				"%d) %s  %s  %s  %s — %s",
				i, stamp, slotLabel, logItemName(e.link), TOOLTIP_UI.entryWord(e),
				TOOLTIP_UI.displayReason({
					verdict = e.verdict, reason = e.reason,
					arbitration = (type(e.arbCause) == "string")
						and { declined = true, cause = e.arbCause } or nil,
				}))
		end
	end
	return true, table.concat(lines, "\n")
end

local DIAG_HISTORY = 6         -- keep the last N diag records, oldest first
-- (3d-life / phase-d-live-gate.md §5, part 3: "the last six").
-- ---- chat output: the one place a line reaches the player -------------------
--
-- LIVE BUG 3. Every print site below used to call a global `ChatFrameAddMessage`,
-- guarded by `if ChatFrameAddMessage and ChatFrame1 then`. That function does not
-- exist on this client: the name reads like a truncation of the real legacy
-- `ChatFrame_AddMessageEventFilter`, which *manages message-event filters* and
-- prints nothing at all. A grep across every addon in the client finds the bare
-- name only in this file; every other addon prints the documented way, with
-- `DEFAULT_CHAT_FRAME:AddMessage(msg)`.
--
-- So the guard was false, the branch was dead, and the `print()` fallback —
-- written as if it were a harness-only path ("the stub has no ChatFrame1") — was
-- in fact the path taken in game. `print` is not routed to the chat frame
-- either, so `/up diag`, `/up help`, `/up probe` and every success confirmation
-- were silent in the live client. Player report, verbatim:
--   "fyi rescan didnt print to chat"
--
-- The colour argument was wrong for the API too: `ChatFrame:AddMessage(text, r,
-- g, b)` takes numbers, and CHAT_COLOR_NAME was never defined anywhere in this
-- addon — the call passed nil where r belongs. Colour now rides inline in the
-- text as a colour escape, which is the idiom the rest of the client uses.
local CHAT_PREFIX_COLOR = "|cffd79b35"   -- same chat colour ForeverGear uses
local CHAT_RESET = "|r"

-- One line (or block) to the player. Single choke point so a future change to
-- the channel cannot silently strand one command the way this one was stranded.
local function chatOut(text)
	if DEFAULT_CHAT_FRAME and type(DEFAULT_CHAT_FRAME.AddMessage) == "function" then
		DEFAULT_CHAT_FRAME:AddMessage(CHAT_PREFIX_COLOR .. "Touchstone:" .. CHAT_RESET
			.. " " .. tostring(text))
	elseif print then
		-- Harness path (the stub has no DEFAULT_CHAT_FRAME), and any client
		-- where the chat frame is unavailable.
		print("Touchstone: " .. tostring(text))
	end
end

local function appendDiagHistory(entry)
	local h = ChestAdvisorDB.diagHistory
	if type(h) ~= "table" then
		h = {}
		ChestAdvisorDB.diagHistory = h
	end
	-- B15 (card t_6696b35a): keep the last six HEADERS, not a second copy of
	-- the row tables. `entry` is also ChestAdvisorDB.diag; inserting that
	-- same table made /up diag write every row twice (once under .diag, once
	-- under .diagHistory). A header still says when the diag ran and for
	-- which class. takenAt is the field the history cap test reads.
	table.insert(h, {
		takenAt = entry.takenAt,
		class = entry.class,
		level = entry.level,
		role = entry.role,
		roleSource = entry.roleSource,
		orderResolved = entry.orderResolved,
		hasRole = entry.hasRole,
		rowCount = type(entry.rows) == "table" and #entry.rows or 0,
	})
	while #h > DIAG_HISTORY do table.remove(h, 1) end
end

local function buildDiag()
	local token = classToken()
	-- Card t_0b4ddfa9 — resolve through the SAME path the scan uses, so the diag
	-- cannot report orderResolved=false while the marker is drawing (or the
	-- reverse). roleSource says which one won: the recorded /up role or the
	-- client spec read.
	local role, roleSource = resolvedRole(token)
	local order = Verdict and Verdict.classRoleOrder and Verdict.classRoleOrder(token, role) or nil
	local now   = GetTime and GetTime() or (STUB and STUB.now or 0)
	local diag = {
		takenAt = now,
		class = token,
		-- The character's level as the client reports it (the plan §4 lines
		-- grade item-vs-player level from these).
		level = (UnitLevel and UnitLevel("player")) or nil,
		role = role,
		roleSource = roleSource,
		orderResolved = order ~= nil,
		order = order,
		hasRole = role ~= nil,
		-- rows: the per-item capture from the CURRENT scan — the raw stat
		-- lines, the CanUseItem type+value, and (for UPGRADE rows) the
		-- anchor diagnostic. buildDiag does not re-read tooltips: the scan
		-- already did that once, and this is the same table the probes and
		-- the chat print read from.
		rows = {},
		-- B15 (card t_6696b35a): no `verdicts` key. It held the same row tables
		-- as `rows`, and the SavedVariables writer emits a table again at
		-- every reference, so /up diag saved every row twice. The chat print
		-- and the tests read `rows`. The live scan still publishes
		-- ChestAdvisor.diag.verdicts for the in-memory snapshot; this record
		-- is the one that hits disk.
	}
	if C_PlayerInfo and C_PlayerInfo.CanUseItem then
		diag.api = { canUse = "C_PlayerInfo.CanUseItem" }
	else
		diag.api = { canUse = nil }
	end
	-- One row per stored verdict, in a stable id order so the chat print
	-- is repeatable. The rows carry what plan §4 grades from (raw lines,
	-- CanUseItem type+value, level, class token); the anchor diagnostic
	-- is attached for the UPGRADE rows the scan anchored.
	for link, vrow in pairs(ChestAdvisor.__verdicts or {}) do
		table.insert(diag.rows, vrow)
	end
	table.sort(diag.rows, function(a, b) return (a.id or 0) < (b.id or 0) end)
	return diag
end

local function cmdDiag()
	-- Persist in SavedVariables (the addon's DB) so a broken verdict is
	-- diagnosable without /run. The stub reads ChestAdvisor.diag directly,
	-- but in game the addon DB is the long-lived record.
	-- E3 (AC-E9): the scan's walk ledger lives on
	-- ChestAdvisor.diag.ledger (written by the scan tail). buildDiag()
	-- does not re-walk the bag, so it cannot carry the ledger itself —
	-- capture it BEFORE the overwrite and carry it into the new record,
	-- or the assignment below would silently drop it.
	local priorLedger = ChestAdvisor.diag and ChestAdvisor.diag.ledger or nil
	local d = buildDiag()
	if type(priorLedger) == "table" then
		d.ledger = priorLedger
		d.classState = priorLedger.classState
		d.roleRecorded = priorLedger.role
	end
	ChestAdvisor.diag = d
	ChestAdvisorDB.diag = d
	appendDiagHistory(d)
	if STUB and STUB.advisorDiag == nil then
		STUB.advisorDiag = d
	end
	-- Plan §4 lines ("chat shows /up diag output"): one row per stored
	-- verdict with the fields the PASS/FIX/KILL rules grade from, through the
	-- single chat choke point above.
	local anchorLookupType = type(ContainerFrameUtil_GetItemButtonAndContainer)
	local summary = "diag recorded at " .. tostring(d.takenAt)
		.. " class=" .. tostring(d.class)
		.. " level=" .. tostring(d.level)
		.. " role=" .. tostring(d.role)
		.. " api.canUse=" .. tostring(d.api and d.api.canUse)
	-- t_ab9a2e66 (R4): this dump KEEPS the raw verdict tokens ON PURPOSE — here the token is the identifier a human greps for; field renders of an entry's verdict use the player word (TOOLTIP_UI.word), the diagnostic dump keeps the token. Do not re-open.
	if type(d.rows) == "table" and #d.rows > 0 then
		for _, r in ipairs(d.rows) do
			local line
			if r.verdict == "UPGRADE" then
				line = string.format(
					"row id=%s bag=%s slot=%s UPGRADE role=%s canUse=%s(%s) class=%s anchor=%s",
					tostring(r.id), tostring(r.bag), tostring(r.slot),
					tostring(r.role), tostring(r.canUse), tostring(r.canUseType),
					tostring(r.class), tostring(r.anchorDiag))
			else
				line = string.format(
					"row id=%s bag=%s slot=%s %s reason=%s canUse=%s(%s) class=%s",
					tostring(r.id), tostring(r.bag), tostring(r.slot),
					tostring(r.verdict), tostring(r.reason),
					tostring(r.canUse), tostring(r.canUseType),
					tostring(r.class))
				-- Card t_548f0341 (Defect 1): an OFF-HAND row's policy and
				-- whether the identity behind it was substantiated, so a
				-- refusal is auditable from the diag text alone.
				if r.shieldPolicy ~= nil then
					line = line .. " shieldPolicy=" .. tostring(r.shieldPolicy)
						.. " specSubstantiated=" .. tostring(r.specSubstantiated)
				end
			end
			-- Card t_d8de0090 (AC-D): the RAW surface keeps the count AND the
			-- untouched raw lines. The player-facing tooltip names the lines
			-- instead; here the token is the diagnostic — the same ruling as
			-- R4 above, where the raw verdict token is what a human greps for.
			-- Printed only for a row that skipped something, so a fully-read
			-- row's line is byte-identical to before this card.
			if type(r.ignored) == "table" and #r.ignored > 0 then
				line = line .. " ignored=" .. tostring(#r.ignored)
					.. " ignoredLines=" .. table.concat(r.ignored, " | ")
			end
			-- Card t_b8c890e6 (item 3): the FOREIGN half beside the cosmetic
			-- one — the same COUNT and the same RAW LINES the tooltip discloses
			-- ("N addon line(s) not read"), so the raw surface opens exactly
			-- what the player surface discloses. Same printed-per-skip rule:
			-- absent (and the line byte-identical) for a fully-read row.
			if type(r.foreign) == "table" and #r.foreign > 0 then
				line = line .. " foreign=" .. tostring(#r.foreign)
					.. " foreignLines=" .. table.concat(r.foreign, " | ")
			end
			summary = summary .. "\n" .. line
		end
	else
		summary = summary .. "\n(no verdict rows stored — /up rescan first)"
	end
	-- E3 (AC-E9): the walk ledger is part of the /up diag OUTPUT, not just
	-- the record. A reader must be able to answer "why did this item
	-- produce no marker?" from the diag text alone — no file open. The
	-- per-token skip lines are the whole point of the maintainer's ruling:
	-- the token is what identifies WHY something was skipped (a weapon
	-- skip is a different skip from a neck skip and both should read
	-- differently on this line).
	local ts = ChestAdvisor.toastState and ChestAdvisor.toastState() or nil
	if type(ts) == "table" then
		local measured = "not shown yet"
		if type(ts.showMs) == "number" then
			measured = string.format("%.2fs", ts.showMs / 1000)
				.. " (" .. tostring(ts.lastEnd or "?") .. ")"
		end
		summary = summary .. "\n--- toast ---"
				.. "\nenabled: " .. tostring(ts.enabled)
				.. " | shown: " .. tostring(ts.shown)
				.. " | fired: " .. tostring(ts.fired)
				.. " | queued: " .. tostring(ts.queue)
				.. " | told this session: " .. tostring(ts.told)
				.. " | cap-dropped: " .. tostring(ts.dropped)
				.. "\nhovered: " .. tostring(ts.hovered)
				.. " | lifetime left: " .. tostring(ts.lifetimeLeft)
				.. " | held for combat: " .. tostring(ts.held)
				.. " | deferred: " .. tostring(ts.deferred)
				.. "\nconfigured lifetime: "
				.. string.format("%.2fs", tonumber(ts.lifetime) or 0)
				.. " | last show on screen: " .. measured
				-- t_fe7a636a: the trace switch and the repairs, so a flash
				-- report comes with the numbers that explain it.
				.. " | trace: " .. (ts.debug and "ON" or "off")
				.. "\nrevived this session: " .. tostring(ts.revived)
				.. " | alpha restored: " .. tostring(ts.alphaRestored)
				.. " | deadline left: "
				.. (tonumber(ts.deadlineLeft)
					and string.format("%.2fs", ts.deadlineLeft) or "-")
		end
	if type(d.ledger) == "table" then
		local ld = d.ledger
		summary = summary
			.. "\n--- walk ledger ---"
			.. "\nitems walked (total bag cells): " .. tostring(ld.itemsScanned)
			.. "\nitems in scope (verdict produced): " .. tostring(ld.itemsWalked)
			.. "\ncap (MARKER_MAX): 64 — cap-dropped this scan: " .. tostring(ld.capDropped)
			.. "\nclass state: " .. tostring(ld.classState or "unknown")
			.. "\nrole: " .. tostring(ld.role or "none")
		-- t_632f27e9: the toast's own state — the notification layer's behaviour
		-- belongs in the DIAG path (a human explicitly asking), never in the
		-- toast itself, which carries no suppression/debug text (AC-E2).
		-- t_c3fe7d1d: the quest-reward surface's own state, same reasoning as the
		-- toast block above — the reward arrows' behaviour belongs in the diag
		-- path (a human asking), never as on-screen debug text.
		local qs = ChestAdvisor.questState and ChestAdvisor.questState() or nil
		if type(qs) == "table" then
			summary = summary .. "\n--- quest rewards ---"
				.. "\nreward UI shown: " .. tostring(qs.visible)
				.. " | markers shown: " .. tostring(qs.shown)
				.. " | last refresh walked: " .. tostring(qs.walked)
				.. " | upgrades marked: " .. tostring(qs.upgrades)
				.. " | no-mark rows: " .. tostring(qs.noMark)
				.. " | refreshes: " .. tostring(qs.refreshed)
				-- Card t_8d653c12: the vendor coin. `coin` is the reward index
				-- the coin is on (nil when none); `coin candidates` is how many
				-- priced CHOICE rows this refresh saw, which is what tells a
				-- reader whether "no coin" meant "no upgrades AND no prices".
				.. " | vendor coin on: " .. tostring(qs.coin)
				.. " | coin candidates: " .. tostring(qs.coinCandidates)
			-- t_769aef9b (AC-F): which context flag selected the reward link
			-- API, and which API that flag resolves to on THIS client. This
			-- is the field that answers this card's STEP 1 on the next live
			-- login: open the quest-log/map reward panel, /up diag, read
			-- `reward context` and `reward link api` here.
			local qc = ChestAdvisor.questRewardContext
				and ChestAdvisor.questRewardContext() or nil
			if type(qc) == "table" then
				summary = summary
					.. " | reward context: " .. (qc.questLog and "questLog" or "dialog")
					.. " | reward link api: " .. tostring(qc.api) .. "("
					.. tostring(qc.apiPresent and "present" or "ABSENT") .. ")"
					.. " | dialog api: " .. tostring(qc.dialogApiPresent)
					.. " | quest-log api: " .. tostring(qc.questLogApiPresent)
			end
		end
		local skips = {}
		for token, n in pairs(ld.perSkip or {}) do
			table.insert(skips, string.format("%s=%d", tostring(token), n))
		end
		if #skips > 0 then
			table.sort(skips)
			summary = summary .. "\nskips: " .. table.concat(skips, " ")
		else
			summary = summary .. "\nskips: (none)"
		end
		summary = summary .. "\n--- end walk ledger ---"
	end
	chatOut("AnchorLookupType(ContainerFrameUtil_GetItemButtonAndContainer)="
		.. tostring(anchorLookupType) .. "\n" .. summary)
	-- (fk/talent-auto-role) the talent read, printed with the diag (not stored).
	chatOut(ChestAdvisor.talentsReport())
	return true, summary
end

local function cmdHelp()
	local help = helpText()
	chatOut(help)
	return true, help
end

-- ---- /up probe — the Phase D live probes (t_9ad3d462 part 2, plan §4) -----
--
-- The manual-test probes used /run, which is DEBUG_COMMAND-gated on this
-- client (plan §2 R2). They live here instead, as a read-only slash
-- subcommand: every probe is pcall-wrapped and records WHAT the client
-- actually returned (types + values), so C3's PASS/FIX/KILL rules in plan
-- §4 can be graded from ChestAdvisorDB.probe after the session, with no
-- interactive /run. Nothing here writes to the DB except probe records,
-- never to a verdict, and no probe calls a combat or protected API.
--
-- Print channel: the single chat choke point (chatOut) above. One line per
-- probe, "P<n>: <key>=<value> ..." — the recorded values, verbatim types.

-- One chat line per probe row.
local function probeOut(line)
	chatOut(line)
end

-- P0 (plan §4): the [Game]→Camelot hook model (U1, U2). Records type() of
-- the tooltip-model globals the reader depends on, plus three separate
-- TooltipUtil / TooltipDataRules / TooltipComparisonManager observations —
-- kept apart so the mainline-gating in the toc files is OBSERVED in game,
-- not assumed (the gate names a game-type family, one this client is a
-- member of, so a [AllowLoadGameType mainline] line loads here; only
-- standard/classic exclude it — PROJECT-NOTES.md, §Gating). The recorded
-- state is non-nil: all three are tables on the live client
-- (phase-d-evidence/session-2.md, AC3), which the probe records because
-- the point is observation, not because absence is expected).
local function probeP0(rec)
	local tdp = rawget(_G, "TooltipDataProcessor")
	rec.tdp = type(tdp)
	rec.tooltipUtil = type(rawget(_G, "TooltipUtil"))
	rec.tooltipDataRules = type(rawget(_G, "TooltipDataRules"))
	rec.tooltipComparisonManager = type(rawget(_G, "TooltipComparisonManager"))
	-- The scan tip is this addon's own GameTooltip: SetBagItem and
	-- SetHyperlink are the two readers; GetItem is the write-back that
	-- must NOT exist on a read-only scan tip (pcalled, per §4).
	local tip = getScanTip()
	rec.setBagItem = type(tip and tip.SetBagItem)
	rec.setHyperlink = type(tip and tip.SetHyperlink)
	if type(tip and tip.GetItem) == "function" then
		local ok = pcall(tip.GetItem, tip)
		rec.getItem = ok and "function(no-error under pcall)" or "function(erroring under pcall)"
	else
		rec.getItem = type(tip and tip.GetItem) == "function" and "function" or "absent"
	end
end

-- P1 (plan §4): stat lines render for a bag item (K2 territory). For every
-- bag item, record the scan tip's line count and the lines verbatim (the
-- tooltip reader already caps at 30). The PASS rule needs the visible
-- hover tooltip (screenshot) — that comparison is C3's, this only captures.
-- E3 (scope 6): P1 is on the same in-scope table as the scan (EQUIP_SLOTS).
-- Previously it was filtered to chest only, so /up probe and /up diag
-- disagreed about scope when the bag held other equipment. Keeping the key
-- name `chest` here (not a rename) but its value is now the in-scope rows,
-- so the probe output matches what the scan walks. Zero churn, zero rename.
local function probeP1(rec)
	local chest = {}
	if C_Container and C_Container.GetContainerNumSlots then
		for bag = 0, 4 do
			local count = 0
			local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
			if ok and type(n) == "number" then count = n end
			for slot = 1, count do
				local info
				local iok, i = pcall(C_Container.GetContainerItemInfo, bag, slot)
				if iok then info = i end
				if info and type(info) == "table" then
					local link = info.hyperlink
					local id = info.itemID or itemIDOf(link)
					local loc = link and id and equipLocation(id) or nil
					if link and id and type(id) == "number" and loc and wornSlotFor(loc) then
						-- Card t_119d120c: this stays on the RENDERED reader, on
						-- purpose. P1 is a diagnostic whose documented job is to
						-- capture what the VISIBLE tooltip shows so a human can
						-- compare it against a screenshot (plan §4, the C3 PASS
						-- rule) — so it must read the surface the player sees,
						-- composed lines included. That is the opposite of what
						-- the JUDGE wants, which is exactly why the judge and the
						-- probe no longer share a reader. The judge's own lines
						-- are recorded on the verdict row (`lines`), which is what
						-- /up diag reports.
						local lines = TooltipLines(link)
						local entry = {
							id = id, bag = bag, slot = slot,
							lineCount = #lines, lines = lines,
							equipLoc = loc,        -- E3 (scope 6): the row's own slot
						}
						table.insert(chest, entry)
					end
				end
			end
		end
	end
	rec.chest = chest
end

-- P2 (plan §4): CanUseItem enforces armour proficiency (U3). Record the
-- RAW type() and value for each bag item — a nil for cached items is a
-- K4 ("the gate is void"), a boolean true on an item the client refuses
-- is too. The equip attempt itself is the player's (K4 is player-run);
-- this only records what the API answers.
-- E3 (scope 6): P2 is on the same in-scope table as the scan (EQUIP_SLOTS),
-- aligned with P1 and the walk so /up probe and /up diag never disagree
-- about what is in scope.
local function probeP2(rec)
	local rows = {}
	if C_Container and C_Container.GetContainerNumSlots then
		for bag = 0, 4 do
			local count = 0
			local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
			if ok and type(n) == "number" then count = n end
			for slot = 1, count do
				local info
				local iok, i = pcall(C_Container.GetContainerItemInfo, bag, slot)
				if iok then info = i end
				if info and type(info) == "table" then
					local id = info.itemID or itemIDOf(info.hyperlink)
					local loc = info.hyperlink and id and equipLocation(id) or nil
					if info.hyperlink and id and type(id) == "number"
						and loc and wornSlotFor(loc) then
						local cv = canUse(id)   -- nil = API absent or error
						local entry = { id = id, bag = bag, slot = slot,
							canUse = cv, canUseType = type(cv),
							equipLoc = loc }   -- E3 (scope 6)
						if cv ~= nil and tostring(cv) ~= "true" then
							-- Non-boolean truthy: record its tostring too,
							-- so a "SECRETVALUE"-style return is legible.
							entry.canUseString = tostring(cv)
						end
						table.insert(rows, entry)
					end
				end
			end
		end
	end
	rec.rows = rows
end

-- P5 (plan §4): the anchor lookup (U7, K6 — the most likely kill). Record
-- the type of ContainerFrameUtil_GetItemButtonAndContainer AND, for every
-- UPGRADE verdict from the last scan, what the lookup resolved to (button
-- name) plus the anchorDiag the marker already carries. Runs AFTER the
-- scan's verdicts exist so it has real (bag, slot) pairs to probe.
local function probeP5(rec)
	rec.lookupType = type(ContainerFrameUtil_GetItemButtonAndContainer)
	rec.mixins = {
		containerFrameCombinedBags = type(rawget(_G, "ContainerFrameCombinedBagsMixin")),
	}
	local ups = {}
	for link, vrow in pairs(ChestAdvisor.__verdicts or {}) do
		if vrow.verdict == "UPGRADE" then
			local resolved = nil
			local resolvedName = nil
			if type(ContainerFrameUtil_GetItemButtonAndContainer) == "function" then
				local ok, btn = pcall(ContainerFrameUtil_GetItemButtonAndContainer,
					vrow.bag, vrow.slot)
				if ok and type(btn) == "table" then
					resolved = "button"
					resolvedName = tostring(btn.name or btn)
					if not btn:IsShown() then resolved = "button(not shown)" end
				elseif ok then
					resolved = "nil"
				else
					resolved = "error"
				end
			end
			table.insert(ups, { id = vrow.id, bag = vrow.bag, slot = vrow.slot,
				resolved = resolved, resolvedName = resolvedName,
				anchorDiag = vrow.anchorDiag })
		end
	end
	rec.upgrades = ups
end

local function cmdProbe()
	local rec = {
		takenAt = GetTime and GetTime() or (STUB and STUB.now or 0),
		class = classToken(),
		role = playerRole(classToken()),
		level = (UnitLevel and UnitLevel("player")) or nil,
		p0 = {}, p1 = {}, p2 = {}, p5 = {},
	}
	-- Each probe is independent: one raising must not blank the others.
	local ok0, e0 = pcall(probeP0, rec.p0)
	if not ok0 then rec.p0 = { err = tostring(e0) } end
	local ok1, e1 = pcall(probeP1, rec.p1)
	if not ok1 then rec.p1 = { err = tostring(e1) } end
	local ok2, e2 = pcall(probeP2, rec.p2)
	if not ok2 then rec.p2 = { err = tostring(e2) } end
	local ok5, e5 = pcall(probeP5, rec.p5)
	if not ok5 then rec.p5 = { err = tostring(e5) } end

	-- One line per probe, the recorded values verbatim.
	local p0v = rec.p0
	if type(p0v) == "table" and p0v.err == nil then
		probeOut("P0: TooltipDataProcessor=" .. tostring(p0v.tdp)
			.. " SetBagItem=" .. tostring(p0v.setBagItem)
			.. " SetHyperlink=" .. tostring(p0v.setHyperlink)
			.. " GetItem=" .. tostring(p0v.getItem)
			.. " TooltipUtil=" .. tostring(p0v.tooltipUtil)
			.. " TooltipDataRules=" .. tostring(p0v.tooltipDataRules)
			.. " TooltipComparisonManager=" .. tostring(p0v.tooltipComparisonManager))
	else
		probeOut("P0: error — " .. tostring(type(rec.p0) == "table" and rec.p0.err))
	end
	if type(rec.p1) == "table" and type(rec.p1.chest) == "table" then
		if #rec.p1.chest == 0 then probeOut("P1: no in-scope items found in bags 0-4") end
		for _, c in ipairs(rec.p1.chest) do
		probeOut(string.format("P1: id=%s bag=%s slot=%s loc=%s lines=%s",
				tostring(c.id), tostring(c.bag), tostring(c.slot),
				tostring(c.equipLoc), tostring(c.lineCount)))
		end
	else
		probeOut("P1: error — " .. tostring(type(rec.p1) == "table" and rec.p1.err))
	end
	if type(rec.p2) == "table" and type(rec.p2.rows) == "table" then
		for _, r in ipairs(rec.p2.rows) do
			probeOut(string.format("P2: id=%s loc=%s CanUseItem=%s(%s)",
				tostring(r.id), tostring(r.equipLoc),
				tostring(r.canUse), tostring(r.canUseType)))
		end
		if #rec.p2.rows == 0 then probeOut("P2: no in-scope items found in bags 0-4") end
	else
		probeOut("P2: error — " .. tostring(type(rec.p2) == "table" and rec.p2.err))
	end
	if type(rec.p5) == "table" and rec.p5.err == nil then
		probeOut("P5: ContainerFrameUtil_GetItemButtonAndContainer=" .. tostring(rec.p5.lookupType)
			.. " ContainerFrameCombinedBagsMixin=" .. tostring(rec.p5.mixins and rec.p5.mixins.containerFrameCombinedBags)
			.. " upgrades=" .. tostring(#rec.p5.upgrades))
	else
		probeOut("P5: error — " .. tostring(type(rec.p5) == "table" and rec.p5.err))
	end

	-- Persist: per-character SavedVariables once the toc switches to
	-- SavedVariablesPerCharacter (part 4 of this card) — until then this
	-- lands in the account-level file, which is where R3 says the role
	-- already does.
	ChestAdvisorDB.probe = rec
	ChestAdvisor.probe = rec
	if STUB and STUB.advisorProbe == nil then
		STUB.advisorProbe = rec
	end
	return true, "probes recorded at " .. tostring(rec.takenAt)
		.. " (P0/P1/P2/P5 in ChestAdvisorDB.probe)"
end

local function dispatch(msg)
	if type(msg) ~= "string" then return false, "no message" end
	local trimmed = msg:gsub("^%s+", "")
	local first = trimmed:match("^(%S+)") or ""
	local firstL = first:lower()
	-- The client strips the slash word (/up, /upgrade, /u) before calling;
	-- a caller passing the full form keeps it. Normalize both shapes.
	if firstL == "up" or firstL == "upgrade" or firstL == "u" then
		trimmed = trimmed:sub(#first + 1):gsub("^%s+", "")
	end
	local subword = (trimmed:match("^(%S+)") or ""):lower()
	-- The resolved subword is returned as a THIRD value (additive; every
	-- existing caller takes two) so the slash wrapper can decide whether the
	-- success message still needs echoing without re-parsing the command line
	-- and risking a second, divergent copy of this normalization.
	local ok, out
	if subword == "role" then
		ok, out = cmdRole(trimmed)
	elseif subword == "context" then
		-- t_1c9d5a17: what the advice is judged for (leveling | dungeon | raid).
		ok, out = cmdContext(trimmed)
	elseif subword == "posture" then
		-- t_794d4051 (S2): the Tank authority's posture (survival-first |
		-- balanced | threat-first) for every owned tank key (t_48df0c04).
		ok, out = cmdPosture(trimmed)
	elseif subword == "spec" then
		ok, out = cmdSpec(trimmed)
	elseif subword == "probe" then
		ok, out = cmdProbe()
	elseif subword == "talents" then
		-- (fk/talent-auto-role) read-only: the trees and the Auto pick.
		ok, out = true, ChestAdvisor.talentsReport()
	elseif subword == "toast" then
		ok, out = cmdToast(trimmed)
	elseif subword == "toasts" or subword == "testtoast" then
		ok, out = cmdTestToast()
	elseif subword == "toastdebug" then
		ok, out = cmdToastDebug(trimmed)
	elseif subword == "tooltip" then
		ok, out = cmdTooltip(trimmed)
	elseif subword == "detail" then
		ok, out = cmdDetail(trimmed)
	elseif subword == "glyphs" then
		ok, out = cmdGlyphs(trimmed)
	elseif subword == "bagmark" then
		ok, out = cmdBagMark(trimmed)
	elseif subword == "reset" then
		-- t_4ddeae90: the one-line reset the Settings button calls. Its summary
		-- is echoed once by the slash wrapper below, like every other
		-- single-line confirmation.
		ok, out = cmdReset()
	elseif subword == "scale" then
		ok, out = cmdScale(trimmed)
	elseif subword == "log" then
		-- cmdLog prints its own block (a list, or the explicit empty
		-- message), so it is echoed by the slash wrapper's `out` path —
		-- exactly like every other listing command. A bare `/up log` is a
		-- list request, not usage: cmdLog's own match yields "" and it
		-- falls through to the list branch, which prints empty explicitly.
		ok, out = cmdLog(trimmed)
	elseif subword == "diag" then
		ok, out = cmdDiag()
	elseif subword == "help" then
		ok, out = cmdHelp()
	elseif subword == "rescan" then
		ChestAdvisor.scan()
		ok, out = true, "rescanned"
	elseif subword ~= "" then
		ok, out = false, "unknown command: " .. subword
	else
		ok, out = cmdHelp()
	end
	return ok, out, subword
end

-- Register the slash. The house pattern is SlashCmdList["NAME"] = function(msg)
-- Four strings, one handler (card t_83f9795c added /ts). Each string is its OWN
-- global; the client maps SLASH_<NAME><n> to SlashCmdList[<NAME>], so /ts
-- reaches this function through the SAME NAME as /up, /upgrade and
-- /chestadvice. One string, one owner: Core.lua does not register /ts.
SLASH_CHESTADVISOR1 = "/up"
SLASH_CHESTADVISOR2 = "/upgrade"
SLASH_CHESTADVISOR3 = "/chestadvice"
-- t_83f9795c, amended by t_6696b35a. The host (Core.lua) registers no /ts:
-- a second SLASH_* = "/ts" on a different SlashCmdList NAME would be one
-- string with two owners, and the client keeps one mapping per string, so
-- the loser is silently dead (commits 81d514e, 5656449). The client strips
-- the slash word before calling, so a bare /ts, /up, /upgrade or /chestadvice
-- all arrive as msg == "" and cannot be told apart. That empty string opens
-- the window. Help is the explicit subcommand (/ts help), not the default.
SLASH_CHESTADVISOR4 = "/ts"
SlashCmdList["CHESTADVISOR"] = function(msg)
	-- t_6696b35a bare-open. The client delivers msg == "" for a bare slash word.
	if msg == "" or msg == nil or (type(msg) == "string" and msg:find("%S") == nil) then
		local host = StatForge
		if type(host) == "table" and type(host.ShowMain) == "function" then
			host.ShowMain()
		end
		return true, "window"
	end
	local ok, out, subword = dispatch(" " .. tostring(msg or ""))
	if not ok then
		-- An unknown command prints help; it does not error, so a mistyped
		-- slash never breaks a character's session.
		chatOut(tostring(out) .. "\n" .. helpText())
	elseif out and subword ~= "help" and subword ~= "diag" and subword ~= "" then
		-- Success-path chat echo (live bug 3). Several subcommands return their
		-- confirmation as a MESSAGE and print nothing themselves: `/up rescan`
		-- returns "rescanned", `/up role` returns "recorded role for this
		-- class: <w>". The client DISCARDS a slash handler's return value, so
		-- those confirmations were never visible in game — the command worked
		-- and the player saw nothing, indistinguishable from a broken addon.
		-- (The run sheet's expectation of "one line `rescanned`" was right; the
		-- command was the part that did not do it.)
		--
		-- Echoed HERE, once, in the only place the return value is consumed.
		-- cmdHelp and cmdDiag already print for themselves, and `out` for them
		-- is the same text — echoing again would double the line. `/up probe`
		-- prints per-row via probeOut and its `out` is a different, single tail
		-- line, so it is echoed here and stays one line.
		chatOut(tostring(out))
	end
	return ok, out
end
end
-- Fold (MightiePack Touchstone module): initLogAndSlash() registers the
-- four slash strings, the /up,/upgrade,/chestadvice,/ts handler and the
-- disagreement log hooks. Its body below is unchanged; only the CALL is
-- deferred to ChestAdvisor.Enable().
ChestAdvisor._initLogAndSlash = function()
	if ChestAdvisor._slashAndLogEnabled then return end
	ChestAdvisor._slashAndLogEnabled = true
	initLogAndSlash()
end
end


-- ---- Load -------------------------------------------------------------------
-- NOTE (t_dcb796b0): onLogin is defined but has NO call site in this file —
-- it is dead code left over from the registration restructure. The "login
-- scan" its comment promises has therefore never run; the actual first scan
-- comes from the PLAYER_LOGIN OnEvent arm (line ~74), which DOES fire after
-- addons load in game, and from the two registration blocks below. Do not
-- add a call to onLogin "to fix" the login scan and re-register for the
-- events twice. If we clean this up, delete the function and its callers,
-- not the first scan.
local function onLogin()
	-- Build the event frame once and register for the scan events.
	local f = getFrame()
	if f then
		f:RegisterEvent("PLAYER_LOGIN")
		f:RegisterEvent("PLAYER_ENTERING_WORLD")
		f:RegisterEvent("BAG_UPDATE_DELAYED")
		f:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
		-- B11 (card t_e9a07624): the item-data pair belongs on the scan
		-- frame's own registration list too, for a hypothetical caller that
		-- reaches this path — the frame is getFrame()'s singleton, so this
		-- cannot create a second registration in game.
		f:RegisterEvent("GET_ITEM_INFO_RECEIVED")
		f:RegisterEvent("ITEM_DATA_LOAD_RESULT")
		-- U3/5 (card t_cf2ad83c): combat end releases a held toast. Registered on
		-- the SAME scan frame — no second event frame, no second handler.
		f:RegisterEvent("PLAYER_REGEN_ENABLED")
	end
	-- (Dead scan: this function is never called, see the NOTE above the
	-- definition. The actual first scan comes from the PLAYER_LOGIN arm.)
	ChestAdvisor.scan()
end

-- The stub fires on every frame that has registered, so we register here
-- rather than inside getFrame (which the tests may not reach before they
-- fire events).
if frame then
	frame:RegisterEvent("PLAYER_LOGIN")
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	frame:RegisterEvent("BAG_UPDATE_DELAYED")
	frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
	-- B11 (card t_e9a07624): the item-data pair, so a cold-cache scan is
	-- re-run once the client caches the items (the reference's own pair).
	frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
	frame:RegisterEvent("ITEM_DATA_LOAD_RESULT")
	-- U3/5 (card t_cf2ad83c): combat end releases a held toast.
	frame:RegisterEvent("PLAYER_REGEN_ENABLED")
	-- U5 (card t_c01331a2): the merchant lifecycle, on the SAME scan frame (the
	-- getFrame() singleton), so a test that fires events before getFrame() is
	-- reached still lands on the handler. Idempotent in game.
	frame:RegisterEvent("MERCHANT_SHOW")
	frame:RegisterEvent("MERCHANT_UPDATE")
	frame:RegisterEvent("MERCHANT_CLOSED")
	frame:RegisterEvent("LOOT_ROLLS_COMPLETE")
end
-- Fold (MightiePack Touchstone module): every load-time surface is installed
-- here, in the order the file used to install them at load, and only when the
-- module is enabled. The handlers above are unchanged.
function ChestAdvisor.Enable()
	if ChestAdvisor._enabled then return end
	ChestAdvisor._enabled = true
	ChestAdvisor._installRefreshHooks()
	ChestAdvisor._initQuestSurface()
	ChestAdvisor._installPaperDollHooks()
	ChestAdvisor._installMerchantHooks()
	ChestAdvisor._initToastSurface()
	ChestAdvisor._initLogAndSlash()
	-- Ensure the scan frame exists once the module is enabled.
	getFrame()
	local loginFrame = getFrame()
	loginFrame:RegisterEvent("PLAYER_LOGIN")
	loginFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
	loginFrame:RegisterEvent("BAG_UPDATE_DELAYED")
	loginFrame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
	-- B11 (card t_e9a07624): registered on the scan frame too — the same frame
	-- getFrame() returns, so this is idempotent in game and explicit for the tests.
	loginFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
	loginFrame:RegisterEvent("ITEM_DATA_LOAD_RESULT")
	-- U3/5 (card t_cf2ad83c): the combat-hold release. The same frame again.
	loginFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
	-- U5 (card t_c01331a2): the merchant lifecycle. The same frame again.
	loginFrame:RegisterEvent("MERCHANT_SHOW")
	loginFrame:RegisterEvent("MERCHANT_UPDATE")
	loginFrame:RegisterEvent("MERCHANT_CLOSED")
	-- The loot-roll tooltip surface (card t_c5218d74): drop the roll rows when
	-- the roll lifecycle ends, on the same scan frame (idempotent in game).
	pcall(loginFrame.RegisterEvent, loginFrame, "LOOT_ROLLS_COMPLETE")

	-- Card t_ed71a583: install the item-tooltip verdict line ONCE, on first enable. Nothing
	-- here reads the world — the hook is a passive post-call that resolves its row
	-- when a tooltip is built, so there is no ordering dependency on the first scan.
	installTooltipHook()
end
