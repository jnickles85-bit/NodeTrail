------------------------------------------------------------------------
-- MightiePack\Modules\Models\TooltipPhrasing.lua
--
-- Touchstone's tooltip renderer names the situation with a hardcoded
-- " healing" suffix (ChestAdvisor.lua, TOOLTIP_UI.contextLabel), which is
-- wrong for every arbitration model that is not a healer model: a physical
-- DPS model printed "Dungeon healing" and a tank model printed the same.
-- This module supplies the phrasing the model actually prices, and extends
-- the driving-term translation to all four models' terms.
--
-- ZERO vendored edits: everything here is an override installed onto the
-- live tooltip UI table at load time, and every override falls back to the
-- built-in healer wording when the model cannot be read, so the healer path
-- is byte-for-byte what Touchstone already printed.
------------------------------------------------------------------------

local _, pkg = ...

local TP = {}

if type(pkg) == "table" then
	pkg.Models = pkg.Models or {}
	pkg.Models.TooltipPhrasing = TP
end

-- The suffix each model prices, in player words. "healing" is the built-in
-- healer model's word and stays the default for anything unrecognised.
TP.MODEL_SUFFIX = {
	physical = "physical DPS",
	tank = "tanking",
	threat = "tank threat",
	posture = "tank posture",
	caster = "caster DPS",
	healer = "healing",
}

-- Only used when the model's own context table is not loaded; the model's
-- Arbitration.CONTEXTS is always the first choice.
local FALLBACK_LABELS = {
	leveling = "Leveling",
	dungeon = "Dungeon",
	raid = "Raid",
}

-- The model states its own model in its reason line; read it back off the
-- sentence rather than trusting a field the model may not have set. Ordered,
-- so the match is deterministic.
local REASON_MODELS = {
	{ "physical DPS", "physical" },
	-- Tank.lua states its model as "<ctx> tank survivability"; the older
	-- "tanking" wording is kept for any reason line still using it.
	{ "tank survivability", "tank" },
	{ "tank threat", "threat" },
	{ "tank posture", "posture" },
	{ "tanking", "tank" },
	{ "caster DPS", "caster" },
}

-- The driving term, in player words. The first four are Touchstone's own
-- healer strings, unchanged; the rest are the Phase 3 models' terms.
local DRIVING_PHRASES = {
	healing = "the healing per cast",
	crit = "the crit chance it carries",
	mana = "the mana pool",
	clock = "the cast count the clock allows",
	["attack power"] = "the attack power it adds",
	hit = "the hit chance it carries",
	expertise = "the expertise it carries",
	haste = "the haste it adds",
	health = "the health pool it adds",
	regeneration = "the health regeneration it adds",
	armor = "the armor mitigation it adds",
	defense = "the defense it adds",
	avoidance = "the avoidance it adds",
	block = "the block value it adds",
	["spell power"] = "the spell power it adds",
	["spell hit"] = "the spell hit it carries",
	["spell crit"] = "the spell crit it carries",
	["spell haste"] = "the spell haste it adds",
	absorb = "the absorb shield it adds",
	["wand DPS"] = "the wand DPS it adds",
	["white swings"] = "the white-swing threat it adds",
	["Retribution Aura"] = "the Retribution Aura threat it adds",
	["Holy Strike (weapon part)"] = "the Holy Strike weapon threat it adds",
	["Holy Strike (Holy part)"] = "the Holy Strike Holy threat it adds",
	["Seal of Fury"] = "the Seal of Fury threat it adds",
	["Judgement (Seal of Fury unleash)"] = "the Judgement (Seal of Fury) threat it adds",
	Consecration = "the Consecration threat it adds",
	Reckoning = "the Reckoning threat it adds",
	["Holy Shield"] = "the Holy Shield threat it adds",
	["Heroic Strike (bonus)"] = "the Heroic Strike bonus threat it adds",
	["Thunder Clap"] = "the Thunder Clap threat it adds",
	["Sunder Armor"] = "the Sunder Armor threat it adds",
	Revenge = "the Revenge threat it adds",
	["Demoralizing Shout"] = "the Demoralizing Shout threat it adds",
	["Shield Slam"] = "the Shield Slam threat it adds",
	["Cleave (multi-target only)"] = "the Cleave threat it adds",
	["Shield Bash (interrupt)"] = "the Shield Bash threat it adds",
	["Maul (bonus)"] = "the Maul bonus threat it adds",
	["Demoralizing Roar"] = "the Demoralizing Roar threat it adds",
	["Swipe (AoE only)"] = "the Swipe threat it adds",
	["Faerie Fire"] = "the Faerie Fire threat it adds",
	["Lacerate (weapon damage)"] = "the Lacerate hit threat it adds",
	["Lacerate (bleed, 15 s)"] = "the Lacerate bleed threat it adds",
	["Primal Bite"] = "the Primal Bite threat it adds",
}

-- The arbitration the renderer is currently speaking about. The vendored
-- renderer passes the context key but not the model, so the model rides here
-- for the duration of one render call and is restored afterwards.
local activeArb = nil

--- Which model is pricing this? A string model name, an arbitration table
--- with a `model` field, or the model's own reason sentence. Anything else
--- is the built-in healer model, which is what Touchstone assumes today.
function TP.ResolveModel(arbOrModel)
	if type(arbOrModel) == "string" then
		if TP.MODEL_SUFFIX[arbOrModel] ~= nil then return arbOrModel end
		return "healer"
	end
	if type(arbOrModel) == "table" then
		local m = arbOrModel.model
		if type(m) == "string" and TP.MODEL_SUFFIX[m] ~= nil then return m end
		local r = arbOrModel.reason
		if type(r) == "string" then
			for i = 1, #REASON_MODELS do
				local phrase = REASON_MODELS[i][1]
				if string.find(r, phrase, 1, true) ~= nil then
					return REASON_MODELS[i][2]
				end
			end
		end
	end
	return "healer"
end

--- The situation, in player words, named the way the pricing model names it:
--- the context's own label plus the suffix that model actually prices.
function TP.ContextLabel(key, arbOrModel)
	local A = rawget(_G, "Arbitration")
	local ctx = type(A) == "table" and type(A.CONTEXTS) == "table" and A.CONTEXTS[key] or nil
	local label = type(ctx) == "table" and ctx.label or nil
	if type(label) ~= "string" or label == "" then
		label = type(key) == "string" and FALLBACK_LABELS[key] or nil
	end
	if type(label) ~= "string" or label == "" then
		return tostring(key or "this situation")
	end
	local suffix = TP.MODEL_SUFFIX[TP.ResolveModel(arbOrModel)] or "healing"
	return label:lower() .. " " .. suffix
end

--- The single driving term, in player words. Translation only: this table
--- never decides which term was largest.
function TP.DrivingPhrase(driving)
	if type(driving) == "string" then
		local phrase = DRIVING_PHRASES[driving]
		if type(phrase) == "string" then return phrase end
	end
	return "its own margin"
end

--- Run one vendored renderer call with `arb` as the arbitration in scope,
--- ALWAYS restoring the previous one — including when the renderer errors.
--- Multiple return values survive (rowText returns headline AND detail).
local function capture(ok, ...)
	return ok, select("#", ...), { ... }
end

local function withArb(arb, fn, ...)
	local prev = activeArb
	activeArb = arb
	local ok, n, res = capture(pcall(fn, ...))
	activeArb = prev
	if not ok then error(res[1], 0) end
	if n == 0 then return end
	local unpackFn = rawget(_G, "unpack") or (type(table) == "table" and rawget(table, "unpack"))
	return unpackFn(res, 1, n)
end

--- Install the overrides onto a live tooltip UI table. Idempotent.
function TP.Install(ui)
	if ui == nil then
		local CA = type(rawget(_G, "ChestAdvisor")) == "table" and rawget(_G, "ChestAdvisor") or nil
		ui = CA ~= nil and CA.tooltipUI or nil
	end
	if type(ui) ~= "table" then return false end
	if ui._mpTooltipPhrasingInstalled then return true end

	ui.contextLabel = function(key, arbOrModel)
		return TP.ContextLabel(key, arbOrModel ~= nil and arbOrModel or activeArb)
	end

	ui.drivingPhrase = function(driving)
		return TP.DrivingPhrase(driving)
	end

	if type(ui.arbitratedLines) == "function" then
		local orig = ui.arbitratedLines
		ui.arbitratedLines = function(row, ...)
			local arb = type(row) == "table" and row.arbitration or nil
			return withArb(arb, orig, row, ...)
		end
	end

	if type(ui.detailLine) == "function" then
		local orig = ui.detailLine
		ui.detailLine = function(arb, ...)
			return withArb(type(arb) == "table" and arb or nil, orig, arb, ...)
		end
	end

	if type(ui.rowText) == "function" then
		local orig = ui.rowText
		ui.rowText = function(row, ...)
			local arb = type(row) == "table" and row.arbitration or nil
			return withArb(arb, orig, row, ...)
		end
	end

	ui._mpTooltipPhrasingInstalled = true
	return true
end

TP.Install()

return TP
