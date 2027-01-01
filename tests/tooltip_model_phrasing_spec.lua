------------------------------------------------------------------------
-- tests/tooltip_model_phrasing_spec.lua
--
-- Self-contained Lua 5.1 spec for MightiePack\Modules\Models\TooltipPhrasing.lua.
-- No external test framework, no WoW: run it directly with
--     lua tests/tooltip_model_phrasing_spec.lua
--
-- It pins three things:
--   1. the pure phrasing tables (TP.ContextLabel / TP.ResolveModel / TP.DrivingPhrase)
--   2. the overrides installed onto a live ChestAdvisor.tooltipUI mock that makes
--      exactly the calls ChestAdvisor.lua makes (one-arg contextLabel, one-arg
--      drivingPhrase, two-value rowText)
--   3. the real Modules/Models/Physical.lua judge, driven end to end
------------------------------------------------------------------------

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$")
if root == nil then
	-- Windows hands debug.getinfo back with backslashes; normalise before matching.
	root = (src:gsub("\\\\", "/")):match("^(.*)/tests/[^/]+$")
end
if root == nil or root == "" then root = "." end

local failures, checks = 0, 0

local function check(cond, msg)
	checks = checks + 1
	if not cond then
		failures = failures + 1
		print("  FAIL: " .. tostring(msg))
	end
end

local function has(haystack, needle)
	if type(haystack) ~= "string" then return false end
	return string.find(haystack, needle, 1, true) ~= nil
end

--- Load a MightiePack module the way the loader does: `local _, pkg = ...`.
local function loadModule(rel)
	local chunk, err = loadfile(root .. "/MightiePack/" .. rel)
	if chunk == nil then return nil, err end
	local pkg = {}
	local ok, res = pcall(chunk, nil, pkg)
	if not ok then return nil, res end
	if type(res) == "table" then return res end
	if type(pkg.Models) == "table" then
		local keys = {}
		for k in pairs(pkg.Models) do keys[#keys + 1] = k end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		for _, k in ipairs(keys) do
			if type(pkg.Models[k]) == "table" then return pkg.Models[k] end
		end
	end
	return pkg
end

------------------------------------------------------------------------
-- The world the models price in: Arbitration.CONTEXTS names the contexts.
------------------------------------------------------------------------

Arbitration = {
	CONTEXTS = {
		leveling = { label = "Leveling" },
		dungeon  = { label = "Dungeon" },
		raid     = { label = "Raid" },
	},
}

------------------------------------------------------------------------
-- A mock of ChestAdvisor's TOOLTIP_UI, written against the vendored calls:
--   TOOLTIP_UI.contextLabel(arb.context)      -- ONE argument
--   TOOLTIP_UI.drivingPhrase(arb.driving)    -- ONE argument
--   TOOLTIP_UI.word(arb.state)
--   TOOLTIP_UI.detailLine(arb)
--   TOOLTIP_UI.arbitratedLines(row, showDetail, note)
--   rowText(row) -> headline, detail
------------------------------------------------------------------------

local TOOLTIP_PREFIX = ""
local TOOLTIP_GREEN = "|cff20c020"
local TOOLTIP_GREY  = "|cff909090"
local TOOLTIP_AMBER = "|cffe0a000"

local function makeTooltipUI()
	local ui = {}
	ui.words = { UPGRADE = "Upgrade", NOT_UPGRADE = "Not an upgrade", SIDEGRADE = "Sidegrade" }
	ui._throw = false
	ui._shift = false

	function ui.word(state) return ui.words[state] end
	function ui.shiftHeld() return ui._shift end
	function ui.shiftHint() return "" end

	function ui.pct(v)
		local n = tonumber(v)
		if n == nil then return nil end
		if n ~= n then return nil end
		return ("%.1f"):format(n * 100)
	end

	-- Touchstone's built-in wording today: a hardcoded " healing" suffix.
	function ui.contextLabel(key)
		local A = type(Arbitration) == "table" and Arbitration or nil
		local ctx = type(A) == "table" and type(A.CONTEXTS) == "table" and A.CONTEXTS[key] or nil
		local label = type(ctx) == "table" and ctx.label or nil
		if type(label) ~= "string" or label == "" then return tostring(key or "this situation") end
		return label:lower() .. " healing"
	end

	function ui.drivingPhrase(driving)
		if driving == "healing" then return "the healing per cast" end
		if driving == "crit" then return "the crit chance it carries" end
		if driving == "mana" then return "the mana pool" end
		if driving == "clock" then return "the cast count the clock allows" end
		return "its own margin"
	end

	function ui.detailLine(arb)
		if type(arb) ~= "table" then return "Details: " end
		local margin = ui.pct(arb.margin)
		local band = ui.pct(arb.band)
		local parts = {}
		if margin ~= nil then parts[#parts + 1] = "margin " .. margin .. " %" end
		if band ~= nil then parts[#parts + 1] = "band ±" .. band .. " %" end
		parts[#parts + 1] = ui.contextLabel(arb.context)
		parts[#parts + 1] = "confidence " .. tostring(arb.confidence or "low")
		local line = "Details: " .. table.concat(parts, ", ")
		if arb.confidence == "low" and type(arb.lowWhy) == "table" and #arb.lowWhy > 0 then
			line = line .. " (" .. table.concat(arb.lowWhy, "; ") .. ")"
		end
		return line
	end

	function ui.arbitratedLines(row, showDetail, note)
		local arb = type(row) == "table" and row.arbitration or nil
		if type(arb) ~= "table" or type(arb.state) ~= "string" then return nil end
		local out = {}
		local word, esc, colour
		if arb.state == "UPGRADE" then
			word, esc, colour = ui.words.UPGRADE, TOOLTIP_GREEN, "green"
		elseif arb.state == "NOT_UPGRADE" then
			word, esc, colour = ui.words.NOT_UPGRADE, TOOLTIP_GREY, "grey"
		elseif arb.state == "SIDEGRADE" then
			word, esc, colour = ui.words.SIDEGRADE, TOOLTIP_AMBER, "amber"
		else
			return nil
		end
		local head = TOOLTIP_PREFIX .. word .. " — " .. ui.contextLabel(arb.context)
		if arb.state == "SIDEGRADE" then
			head = head .. ", too close to call on output"
		else
			head = head .. ", decided by " .. ui.drivingPhrase(arb.driving)
		end
		out[1] = { text = esc .. head, colour = colour }
		if not ui.shiftHeld() then
			out[1].text = out[1].text .. ui.shiftHint() .. (type(note) == "string" and note or "")
			return out
		end
		local reason = type(row.reason) == "string" and row.reason or "no reason recorded"
		out[2] = { text = TOOLTIP_GREY .. reason .. (type(note) == "string" and note or ""), colour = "grey" }
		if showDetail then
			out[#out + 1] = { text = TOOLTIP_GREY .. ui.detailLine(arb), colour = "grey" }
		end
		return out
	end

	function ui.rowText(row, showDetail, note)
		if ui._throw then error("mock rowText boom", 0) end
		local headline, detail = nil, nil
		local arb = type(row) == "table" and row.arbitration or nil
		if arb ~= nil and type(arb.state) == "string" then
			if arb.state == "SIDEGRADE" then
				headline = "Sidegrade — " .. ui.contextLabel(arb.context) .. ", too close to call on output."
			elseif arb.state == "UPGRADE" or arb.state == "NOT_UPGRADE" then
				headline = ui.word(arb.state) .. " — " .. ui.contextLabel(arb.context)
					.. ", decided by " .. ui.drivingPhrase(arb.driving) .. "."
			end
		end
		if type(arb) == "table" then detail = ui.detailLine(arb) end
		return headline, detail
	end

	return ui
end

------------------------------------------------------------------------
-- Load the module under test. It auto-installs onto the live UI table at
-- load time, so the mock is published as ChestAdvisor.tooltipUI first.
------------------------------------------------------------------------

local ui = makeTooltipUI()
_G.ChestAdvisor = { tooltipUI = ui }

local TP, tpErr = loadModule("Modules/Models/TooltipPhrasing.lua")
if type(TP) ~= "table" then
	print("tooltip_model_phrasing_spec: FAILED — cannot load Modules/Models/TooltipPhrasing.lua: "
		.. tostring(tpErr))
	os.exit(1)
end

------------------------------------------------------------------------
-- 1. Pure ContextLabel / ResolveModel
------------------------------------------------------------------------

check(TP.ResolveModel("physical") == "physical", "ResolveModel('physical')")
check(TP.ResolveModel("tank") == "tank", "ResolveModel('tank')")
check(TP.ResolveModel("caster") == "caster", "ResolveModel('caster')")
check(TP.ResolveModel("healer") == "healer", "ResolveModel('healer')")
check(TP.ResolveModel(nil) == "healer", "ResolveModel(nil) is the built-in healer model")
check(TP.ResolveModel({}) == "healer", "ResolveModel({}) is the built-in healer model")
check(TP.ResolveModel({ model = "physical" }) == "physical", "ResolveModel reads .model")
check(TP.ResolveModel({ reason = "Dungeon physical DPS: attack power decides it" }) == "physical",
	"ResolveModel falls back to the reason sentence (physical)")
check(TP.ResolveModel({ reason = "Raid tanking: defense decides it" }) == "tank",
	"ResolveModel falls back to the reason sentence (tank)")
check(TP.ResolveModel({ reason = "Leveling caster DPS: spell power decides it" }) == "caster",
	"ResolveModel falls back to the reason sentence (caster)")
check(TP.ResolveModel({ model = "tank", reason = "Dungeon physical DPS: x" }) == "tank",
	".model wins over the reason sentence")

check(TP.ContextLabel("dungeon", "physical") == "dungeon physical DPS",
	"physical/dungeon -> '" .. tostring(TP.ContextLabel("dungeon", "physical")) .. "'")
check(TP.ContextLabel("leveling", "physical") == "leveling physical DPS",
	"physical/leveling -> '" .. tostring(TP.ContextLabel("leveling", "physical")) .. "'")
check(TP.ContextLabel("raid", "physical") == "raid physical DPS",
	"physical/raid -> '" .. tostring(TP.ContextLabel("raid", "physical")) .. "'")

check(TP.ContextLabel("dungeon", "tank") == "dungeon tanking",
	"tank/dungeon -> '" .. tostring(TP.ContextLabel("dungeon", "tank")) .. "'")
check(TP.ContextLabel("raid", "tank") == "raid tanking",
	"tank/raid -> '" .. tostring(TP.ContextLabel("raid", "tank")) .. "'")

check(TP.ContextLabel("dungeon", "caster") == "dungeon caster DPS",
	"caster/dungeon -> '" .. tostring(TP.ContextLabel("dungeon", "caster")) .. "'")
check(TP.ContextLabel("raid", "caster") == "raid caster DPS",
	"caster/raid -> '" .. tostring(TP.ContextLabel("raid", "caster")) .. "'")

check(TP.ContextLabel("dungeon", "healer") == "dungeon healing",
	"healer/dungeon -> '" .. tostring(TP.ContextLabel("dungeon", "healer")) .. "'")
check(TP.ContextLabel("raid", "healer") == "raid healing",
	"healer/raid -> '" .. tostring(TP.ContextLabel("raid", "healer")) .. "'")
check(TP.ContextLabel("dungeon", nil) == "dungeon healing",
	"nil model is the built-in healer -> '" .. tostring(TP.ContextLabel("dungeon", nil)) .. "'")
check(TP.ContextLabel("raid", nil) == "raid healing",
	"nil model is the built-in healer -> '" .. tostring(TP.ContextLabel("raid", nil)) .. "'")

check(TP.ContextLabel("dungeon", { reason = "Dungeon physical DPS: x" }) == "dungeon physical DPS",
	"reason fallback names the physical model")
check(TP.ContextLabel("raid", { reason = "Raid tanking: x" }) == "raid tanking",
	"reason fallback names the tank model")
check(TP.ContextLabel("leveling", { reason = "Leveling caster DPS: x" }) == "leveling caster DPS",
	"reason fallback names the caster model")

-- The fallback label table still names a context when Arbitration.CONTEXTS is gone.
local savedArbitration = Arbitration
Arbitration = nil
check(TP.ContextLabel("dungeon", "physical") == "dungeon physical DPS",
	"FALLBACK_LABELS names 'dungeon' without Arbitration")
check(TP.ContextLabel("raid", "tank") == "raid tanking",
	"FALLBACK_LABELS names 'raid' without Arbitration")
check(TP.ContextLabel("leveling", "caster") == "leveling caster DPS",
	"FALLBACK_LABELS names 'leveling' without Arbitration")
Arbitration = savedArbitration

------------------------------------------------------------------------
-- 2. Pure DrivingPhrase
------------------------------------------------------------------------

-- Touchstone's own healer strings, unchanged.
check(TP.DrivingPhrase("healing") == "the healing per cast", "drivingPhrase(healing)")
check(TP.DrivingPhrase("crit") == "the crit chance it carries", "drivingPhrase(crit)")
check(TP.DrivingPhrase("mana") == "the mana pool", "drivingPhrase(mana)")
check(TP.DrivingPhrase("clock") == "the cast count the clock allows", "drivingPhrase(clock)")

-- Physical.
check(TP.DrivingPhrase("attack power") == "the attack power it adds", "drivingPhrase(attack power)")
check(TP.DrivingPhrase("hit") == "the hit chance it carries", "drivingPhrase(hit)")
check(TP.DrivingPhrase("expertise") == "the expertise it carries", "drivingPhrase(expertise)")
check(TP.DrivingPhrase("haste") == "the haste it adds", "drivingPhrase(haste)")

-- Tank.
check(TP.DrivingPhrase("health") == "the health pool it adds", "drivingPhrase(health)")
check(TP.DrivingPhrase("armor") == "the armor mitigation it adds", "drivingPhrase(armor)")
check(TP.DrivingPhrase("defense") == "the defense it adds", "drivingPhrase(defense)")
check(TP.DrivingPhrase("avoidance") == "the avoidance it adds", "drivingPhrase(avoidance)")
check(TP.DrivingPhrase("block") == "the block value it adds", "drivingPhrase(block)")

-- Caster.
check(TP.DrivingPhrase("spell power") == "the spell power it adds", "drivingPhrase(spell power)")
check(TP.DrivingPhrase("spell hit") == "the spell hit it carries", "drivingPhrase(spell hit)")
check(TP.DrivingPhrase("spell crit") == "the spell crit it carries", "drivingPhrase(spell crit)")
check(TP.DrivingPhrase("spell haste") == "the spell haste it adds", "drivingPhrase(spell haste)")

-- Unknown.
check(TP.DrivingPhrase(nil) == "its own margin", "drivingPhrase(nil)")
check(TP.DrivingPhrase("nonsense") == "its own margin", "drivingPhrase(unknown)")
check(TP.DrivingPhrase(42) == "its own margin", "drivingPhrase(non-string)")

------------------------------------------------------------------------
-- 3. End to end against the live tooltip UI mock
------------------------------------------------------------------------

check(ui._mpTooltipPhrasingInstalled == true, "TooltipPhrasing auto-installed onto ChestAdvisor.tooltipUI")

local warriorRow = {
	verdict = "TRADE_OFF",
	arbitration = {
		model = "physical",
		state = "SIDEGRADE",
		context = "dungeon",
		driving = "attack power",
		margin = 0.004,
		band = 0.012,
	},
}

local lines = ui.arbitratedLines(warriorRow)
check(type(lines) == "table" and type(lines[1]) == "table", "arbitratedLines returns a line table")
local head = (lines and lines[1] and lines[1].text) or ""
check(has(head, "dungeon physical DPS, too close to call on output"),
	"warrior SIDEGRADE headline names the physical model, got: " .. head)
check(not has(head, "healing"), "warrior SIDEGRADE headline never says 'healing', got: " .. head)

local h1, d1 = ui.rowText(warriorRow)
check(type(h1) == "string" and has(h1, "dungeon physical DPS, too close to call on output"),
	"rowText headline names the physical model, got: " .. tostring(h1))
check(select("#", ui.rowText(warriorRow)) == 2, "rowText preserves both return values")
check(type(d1) == "string" and has(d1, "dungeon physical DPS"),
	"rowText detail names the physical model, got: " .. tostring(d1))
check(not has(d1, "healing"), "rowText detail never says 'healing', got: " .. tostring(d1))

local det = ui.detailLine(warriorRow.arbitration)
check(has(det, "dungeon physical DPS"), "detailLine names the physical model, got: " .. tostring(det))
check(not has(det, "healing"), "detailLine never says 'healing', got: " .. tostring(det))

local function upgradeHeadline(row)
	local l = ui.arbitratedLines(row)
	if type(l) ~= "table" or type(l[1]) ~= "table" then return "<no line>" end
	return l[1].text
end

local physUp = upgradeHeadline({ arbitration = {
	model = "physical", state = "UPGRADE", context = "dungeon",
	driving = "attack power", margin = 0.02, band = 0.01 } })
check(has(physUp, "dungeon physical DPS, decided by the attack power it adds"),
	"physical UPGRADE headline, got: " .. physUp)

local tankUp = upgradeHeadline({ arbitration = {
	model = "tank", state = "UPGRADE", context = "raid",
	driving = "defense", margin = 0.02, band = 0.01 } })
check(has(tankUp, "raid tanking, decided by the defense it adds"),
	"tank UPGRADE headline, got: " .. tankUp)

local castUp = upgradeHeadline({ arbitration = {
	model = "caster", state = "UPGRADE", context = "raid",
	driving = "spell power", margin = 0.02, band = 0.01 } })
check(has(castUp, "raid caster DPS, decided by the spell power it adds"),
	"caster UPGRADE headline, got: " .. castUp)

-- Backwards compatibility: the built-in healer model still prints what it always did.
local healUp = upgradeHeadline({ arbitration = {
	model = nil, state = "UPGRADE", context = "dungeon",
	driving = "healing", margin = 0.02, band = 0.01 } })
check(has(healUp, "dungeon healing, decided by the healing per cast"),
	"built-in healer UPGRADE headline is unchanged, got: " .. healUp)

local healSide = ui.arbitratedLines({ arbitration = {
	model = nil, state = "SIDEGRADE", context = "raid", driving = "crit" } })
check(type(healSide) == "table" and has(healSide[1].text, "raid healing, too close to call on output"),
	"built-in healer SIDEGRADE headline is unchanged, got: "
		.. tostring(healSide and healSide[1] and healSide[1].text))

-- Error safety: an inner rowText that throws must still restore the previous model.
ui._throw = true
local threw = false
local okCall = pcall(ui.rowText, warriorRow)
threw = not okCall
ui._throw = false
check(threw, "an error inside rowText propagates to the caller")
check(ui.contextLabel("dungeon") == "dungeon healing",
	"activeArb is restored after an error, got: " .. tostring(ui.contextLabel("dungeon")))
check(ui.contextLabel("raid") == "raid healing",
	"activeArb is restored after an error (raid), got: " .. tostring(ui.contextLabel("raid")))
local afterError = ui.arbitratedLines({ arbitration = {
	model = nil, state = "UPGRADE", context = "dungeon", driving = "healing" } })
check(type(afterError) == "table" and has(afterError[1].text, "dungeon healing, decided by the healing per cast"),
	"the next built-in healer call after an error is unchanged, got: "
		.. tostring(afterError and afterError[1] and afterError[1].text))

-- Idempotency: installing again must not double-wrap.
local rowTextFn = ui.rowText
local contextLabelFn = ui.contextLabel
local drivingPhraseFn = ui.drivingPhrase
local detailLineFn = ui.detailLine
local arbitratedLinesFn = ui.arbitratedLines
check(TP.Install(ui) == true, "TP.Install(ui) reports success")
check(TP.Install(ui) == true, "TP.Install(ui) is idempotent")
check(ui.rowText == rowTextFn, "rowText is not double-wrapped")
check(ui.contextLabel == contextLabelFn, "contextLabel is not double-wrapped")
check(ui.drivingPhrase == drivingPhraseFn, "drivingPhrase is not double-wrapped")
check(ui.detailLine == detailLineFn, "detailLine is not double-wrapped")
check(ui.arbitratedLines == arbitratedLinesFn, "arbitratedLines is not double-wrapped")
check(has(upgradeHeadline({ arbitration = {
	model = "physical", state = "UPGRADE", context = "dungeon", driving = "attack power" } }),
	"dungeon physical DPS, decided by the attack power it adds"),
	"the override still reads the model after repeated installs")

------------------------------------------------------------------------
-- 4. The real Physical model, judged, rendered
------------------------------------------------------------------------

local Physical = loadModule("Modules/Models/Physical.lua")
check(type(Physical) == "table", "Modules/Models/Physical.lua loads")
check(type(Physical) == "table" and type(Physical.judge) == "function", "Physical.judge exists")

if type(Physical) == "table" and type(Physical.judge) == "function" then
	-- Exact live Warrior cloak trade-off: Grave Shroud vs Bristlebark Cape, level 18 Arms.
	local candStats = { Agility = 4, Armor = 17 }
	local eqStats   = { Strength = 3, Stamina = 3, Armor = 18 }
	local spec      = { class = "WARRIOR", weightsKey = "arms", level = 18, context = "dungeon" }
	local totals    = {
		level = 18,
		physical = { attackPower = 140, weaponDps = 14, crit = 7.5, hit = 0, expertise = 0, haste = 0, level = 18 },
	}
	local arb, why = Physical.judge(candStats, eqStats, spec, totals)
	check(type(arb) == "table", "Physical.judge produced an arbitration"
		.. (why ~= nil and (" (why: " .. tostring(why) .. ")") or ""))

	if arb ~= nil then
		check(TP.ResolveModel(arb) == "physical",
			"the real physical arbitration resolves to the physical model, got: "
				.. tostring(TP.ResolveModel(arb)))

		local label = TP.ContextLabel(arb.context, arb)
		check(has(label, "physical DPS"),
			"the real arbitration's context is named in physical words, got: " .. tostring(label))
		check(not has(label, "healing"),
			"the real arbitration's context never says 'healing', got: " .. tostring(label))
		if type(arb.context) == "string" and arb.context == "dungeon" then
			check(label == "dungeon physical DPS",
				"the real dungeon arbitration reads 'dungeon physical DPS', got: " .. tostring(label))
		end

		local realLines = ui.arbitratedLines({ arbitration = arb, reason = arb.reason })
		check(type(realLines) == "table" and type(realLines[1]) == "table",
			"the real arbitration renders a headline")
		local realHead = (realLines and realLines[1] and realLines[1].text) or ""
		check(has(realHead, "physical DPS"),
			"the real Warrior trade-off headline names the physical model, got: " .. realHead)
		check(not has(realHead, "healing"),
			"the real Warrior trade-off headline NEVER says 'healing', got: " .. realHead)

		local realDetail = ui.detailLine(arb)
		check(has(realDetail, "physical DPS"),
			"the real arbitration's detail line names the physical model, got: " .. tostring(realDetail))
		check(not has(realDetail, "healing"),
			"the real arbitration's detail line never says 'healing', got: " .. tostring(realDetail))

		local rh, rd = ui.rowText({ arbitration = arb, reason = arb.reason })
		check(type(rh) == "string" and has(rh, "physical DPS") and not has(rh, "healing"),
			"the real arbitration's rowText headline names the physical model, got: " .. tostring(rh))
		check(select("#", ui.rowText({ arbitration = arb })) == 2,
			"the real arbitration's rowText still returns both values")
		check(type(rd) == "string" and not has(rd, "healing"),
			"the real arbitration's rowText detail never says 'healing', got: " .. tostring(rd))
	end
end

-- Nothing leaked out of the render calls.
check(ui.contextLabel("dungeon") == "dungeon healing",
	"no arbitration is left in scope after the suite, got: " .. tostring(ui.contextLabel("dungeon")))

------------------------------------------------------------------------
-- 5. B4-06 completeness sweep: every model and driving literal
------------------------------------------------------------------------
do
	check(TP.MODEL_SUFFIX.threat == "tank threat", "MODEL_SUFFIX.threat")
	check(TP.MODEL_SUFFIX.posture == "tank posture", "MODEL_SUFFIX.posture")
	check(TP.ResolveModel({ reason = "Raid tank threat: more threat (+2.0%, driven by Revenge)." }) == "threat",
		"ResolveModel matches 'tank threat' reason")
	check(TP.ResolveModel({ reason = "Dungeon tank posture: Upgrade" }) == "posture",
		"ResolveModel matches 'tank posture' reason")

	local expectedDriving = {
		"healing", "crit", "mana", "clock",
		"attack power", "hit", "expertise", "haste",
		"health", "armor", "defense", "avoidance", "block", "absorb",
		"spell power", "spell hit", "spell crit", "spell haste", "wand DPS",
		"white swings",
		"Retribution Aura", "Holy Strike (weapon part)", "Holy Strike (Holy part)",
		"Seal of Fury", "Judgement (Seal of Fury unleash)", "Consecration",
		"Reckoning", "Holy Shield",
		"Heroic Strike (bonus)", "Thunder Clap", "Sunder Armor", "Revenge",
		"Demoralizing Shout", "Shield Slam", "Cleave (multi-target only)",
		"Shield Bash (interrupt)",
		"Maul (bonus)", "Demoralizing Roar", "Swipe (AoE only)", "Faerie Fire",
		"Lacerate (weapon damage)", "Lacerate (bleed, 15 s)", "Primal Bite",
	}
	for _, d in ipairs(expectedDriving) do
		local phr = TP.DrivingPhrase(d)
		check(type(phr) == "string" and phr ~= "its own margin",
			"DrivingPhrase maps '" .. d .. "' (got '" .. tostring(phr) .. "')")
	end
	-- "none" is explicitly the no-axis marker and NOT in DRIVING_PHRASES.
	check(TP.DrivingPhrase("none") == "its own margin",
		"'none' stays unmapped as the explicit no-axis marker")

	-- Sweep all Threat ability labels & Tank/Caster/Healer/Physical models directly.
	local ThreatMod = loadModule("Modules/Models/Threat.lua")
	if type(ThreatMod) == "table" then
		for _, sheetTbl in pairs({ ThreatMod.SHEETS, ThreatMod.WARRIOR_SHEETS, ThreatMod.BEAR_SHEETS }) do
			if type(sheetTbl) == "table" then
				for _, sh in pairs(sheetTbl) do
					for _, ab in ipairs(sh.abilities or {}) do
						if type(ab.label) == "string" then
							local phr = TP.DrivingPhrase(ab.label)
							check(type(phr) == "string" and phr ~= "its own margin",
								"Threat ability label mapped: " .. ab.label)
						end
					end
				end
			end
		end
	end

	-- Verify every model = "<m>" literal in Modules/Models/*.lua resolves cleanly.
	for _, fname in ipairs({ "Physical.lua", "Tank.lua", "Threat.lua", "Caster.lua", "Healer.lua" }) do
		local f = io.open(root .. "/MightiePack/Modules/Models/" .. fname, "r")
		if f then
			local srcText = f:read("*a")
			f:close()
			for m in srcText:gmatch('model%s*=%s*"([^"]+)"') do
				check(TP.MODEL_SUFFIX[m] ~= nil,
					fname .. " model literal '" .. m .. "' is in TP.MODEL_SUFFIX")
			end
		end
	end
end

------------------------------------------------------------------------

if failures > 0 then
	print("tooltip_model_phrasing_spec: FAILED (" .. failures .. " of " .. checks .. " checks)")
	os.exit(1)
end

print("tooltip_model_phrasing_spec: ok")
os.exit(0)
