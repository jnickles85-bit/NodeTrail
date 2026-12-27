-- window_blocked_summary_spec.lua — Blocked in the pack's counting.
--
-- The vendored advisor's scan-world spec (upgrades_view_fixes_spec)
-- pins the Blocked KIND at its source. This spec pins the other half of
-- Jeremy's Dec 5, 2026 ask, in the pack's own window: the single
-- counting source (W.Summary) carries Blocked as its own bucket (and adds
-- notUpgrade = tradeoff + refused, S4), the three stat tiles stay three
-- (Can't judge does NOT absorb Blocked; TRADE_OFF and NOT_UPGRADE share the
-- Not-an-upgrade tile), and a tile click drives the Upgrades filter the label
-- then names. It
-- also pins the row cap where the pack renders it: a long detail is
-- trimmed on the card to keep headline + detail within 3 lines, while
-- the row's stored detail keeps the full text.
--
-- Run from the repo root:  lua5.1 tests/window_blocked_summary_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
	if not cond then
		failed = failed + 1
		io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
	end
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

local pkg = {}
local function loadFile(path)
	if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
	local chunk, err = loadfile(root .. "/MightiePack/" .. path)
	check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
	if not chunk then return end
	local ok, e = pcall(chunk, "MightiePack", pkg)
	check(ok, "load " .. path .. ": " .. tostring(e))
end

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
	local t = line:gsub("^%s+", ""):gsub("%s+$", "")
	if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "the enabled modules start")

local W = pkg.Window
local SF = rawget(_G, "StatForge")
local CA = rawget(_G, "ChestAdvisor")
check(type(W) == "table" and type(SF) == "table" and type(CA) == "table",
	"the window, the vendored module and the advisor loaded")
if failed > 0 then os.exit(1) end

C_Item = {
	GetItemInfo = function() return nil end,
	GetItemIconByID = function(id) return "Interface\\Icons\\INV_Test_" .. tostring(id) end,
}
C_Container = {
	GetContainerItemInfo = function() return nil end,
}

local LONG_CAVEAT = "the comparison pool was read while a long-duration "
	.. "intellect buff from a friendly mage was still active on the "
	.. "character, so the pool shares printed here may read high"
local FIXTURE = {
	["[Boomstick]"] = { verdict = "UPGRADE", id = 2511, slotWord = "ranged",
		reason = "decided by Weapon DPS" },
	["[War Robe]"] = { verdict = "TRADE_OFF", id = 1003, slotWord = "chest",
		reason = "decided by Intellect",
		judgement = {
			decidedBy = "Intellect", orderOutcome = "trade-off",
			caveat = LONG_CAVEAT,
			sized = {
				gains = {
					{ word = "Intellect", label = "Intellect", amount = 12 },
					{ word = "Spirit", label = "Spirit", amount = 9 },
					{ word = "Stamina", label = "Stamina", amount = 7 },
				},
				losses = {
					{ word = "Strength", label = "Strength", amount = 11 },
					{ word = "Agility", label = "Agility", amount = 8 },
					{ word = "Healing", label = "Healing Power", amount = 21 },
				},
			},
		} },
	["[Ragged Gloves]"] = { verdict = "NOT_UPGRADE", id = 1004, slotWord = "hands",
		reason = "not an upgrade" },
	["[Heavy Axe]"] = { verdict = "UNKNOWN", id = 1006, slotWord = "two-hand",
		reason = "cannot equip — this character cannot use it" },
	["[Native Branch]"] = { verdict = "BLOCKED", id = 1007, slotWord = "off-hand",
		reason = "not judged: a two-handed weapon occupies both hands" },
}
CA.getVerdicts = function() return FIXTURE end
CA.getLog = function() return {} end

-- ── The counting source ────────────────────────────────────────────────
local s = W.Summary()
check(s ~= nil, "the summary exists")
if s then
	check(s.total == 5, "summary total counts the blocked row (got " .. tostring(s.total) .. ")")
	check(s.upgrade == 1 and s.tradeoff == 1, "summary upgrade/tradeoff counts")
	check(s.refused == 1, "summary refused excludes Blocked (got " .. tostring(s.refused) .. ")")
	check(s.unknown == 1, "summary can't-judge excludes Blocked (got " .. tostring(s.unknown) .. ")")
	check(s.blocked == 1, "summary carries Blocked as its own bucket (got " .. tostring(s.blocked) .. ")")
	check(s.notUpgrade == 2, "summary notUpgrade = tradeoff + refused (S4, got "
		.. tostring(s.notUpgrade) .. ")")
	check(s.upgrade + s.tradeoff + s.refused + s.unknown + s.blocked == s.total,
		"the five buckets add up to the total — nothing double-counted, nothing dropped")
end

-- ── The tiles: three, fed honestly (S4) ────────────────────────────────
check(W.Frame() ~= nil, "the window frame is created")
W.Open("touchstone")
local chrome = SF.Chrome()
check(type(chrome.tileList) == "table" and #chrome.tileList == 3,
	"exactly three stat tiles — no tile for Blocked")
if type(chrome.tileList) == "table" and #chrome.tileList == 3 then
	local tl = chrome.tileList
	check(tl[1].count:GetText() == "1" and tl[1].of:GetText() == "of 5",
		"upgrades tile reads 1 of 5 (got " .. tostring(tl[1].count:GetText())
			.. " " .. tostring(tl[1].of:GetText()) .. ")")
	check(tl[2].count:GetText() == "2",
		"Not an upgrade tile reads 2 — trade-off + refused (got "
			.. tostring(tl[2].count:GetText()) .. ")")
	check(tl[3].count:GetText() == "1",
		"can't judge tile reads 1 — the blocked row is not in it (got "
			.. tostring(tl[3].count:GetText()) .. ")")

	-- A tile click sets the filter, and the button label follows.
	local click = tl[3]:GetScript("OnClick")
	check(type(click) == "function", "the can't judge tile is clickable")
	if type(click) == "function" then
		click(tl[3])
		local st = SF.UpgradesTabState()
		check(st.filter == "UNKNOWN", "tile click sets the can't-judge filter")
		check(st.toggleLabel == "Showing: Can't judge",
			"the button label follows the tile (got " .. tostring(st.toggleLabel) .. ")")
		check(st.admitted == 1, "only the axe row is admitted under can't judge")
		SF.UpgradesTabSetFilter("all")
		-- The hosted window repaints the body through its page route
		-- (the vendored refresh is a no-op on a hidden frame — the
		-- bridge's own documented seam), so drive the same route the
		-- pack sidebar drives before reading the admitted set.
		W.SelectPage("upgrades")
		check(SF.UpgradesTabState().admitted == 5, "back to All admits all five, Blocked included")
	end
end

-- ── The 3-line cap, where the pack renders it ──────────────────────────
local st = SF.UpgradesTabState()
local robeState
for _, r in ipairs(st.rows) do
	if r.name == "War Robe" then robeState = r end
end
check(robeState ~= nil, "the robe row is in the tab state")
if robeState then
	check(robeState.detail == LONG_CAVEAT,
		"the stored detail keeps the FULL text (the cap trims the drawing, not the record)")
end
local robeRow
for i = 1, 12 do
	local row = rawget(_G, "TouchstoneUpgradeRow" .. i)
	if row ~= nil and row.itemName:GetText() == "War Robe" then robeRow = row end
end
check(robeRow ~= nil, "the robe pooled row rendered")
if robeRow then
	local function shownLines(fs)
		local _, size = fs:GetFont()
		local spacing = (fs.GetSpacing ~= nil) and fs:GetSpacing() or 0
		return math.floor((fs:GetHeight() + spacing) / (size * 1.35 + spacing) + 0.5)
	end
	local lines = shownLines(robeRow.reason)
		+ (robeRow.detail:IsShown() and shownLines(robeRow.detail) or 0)
	check(lines <= 3, "headline + detail on the card cap at 3 lines (got " .. lines .. ")")
	if robeRow.detail:IsShown() then
		check(#robeRow.detail:GetText() < #LONG_CAVEAT,
			"the drawn detail is the trimmed one — the overflow lives in the tooltip")
	end
	check(robeRow.reason:GetSpacing() == 2, "the pack-rendered reason carries +2px spacing")
end

if failed > 0 then
	io.stderr:write(("window_blocked_summary_spec: %d failure(s)\n"):format(failed))
	os.exit(1)
end
print("window_blocked_summary_spec: all checks passed")
