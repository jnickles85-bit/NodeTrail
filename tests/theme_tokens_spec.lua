-- theme_tokens_spec.lua — card t_2d2c37b0 (the reshape + design pass).
--
-- The card's first "done when": *theme tokens exist as one source and are
-- consumed by every tab — prove it: grep for raw hex in the window files and
-- report the count, expected 0 outside the token file.*
--
-- This spec is that proof, made repeatable instead of a one-off grep. It has
-- two halves, and both must hold:
--
--   A. THE SOURCE. `MightiePack/Theme.lua` publishes one vocabulary — colour,
--      font objects, spacing, sizes, textures, insets and the item list's own
--      metrics — and the window's own files (Window.lua, Window/TouchstoneTab.lua,
--      Options.lua) contain NO colour or texture literals of their own. A literal
--      that comes back is a second palette, and a second palette is exactly the
--      "panel of panels" look this card exists to end.
--
--   B. THE IDENTITY. The palette the window draws with is the SAME TABLE the
--      vendored Touchstone body draws with (StatForge.Colors). Not a copy that
--      matches today: the same Lua table, so the chrome and the body cannot
--      drift apart when either side is tuned.
--
-- Not a screenshot: harness/source evidence. A true in-game capture needs the
-- live client (the card's OWNER-RUN / BLOCKED note).

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function readFile(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local text = f:read("*a")
  f:close()
  return text
end

local function lines(text)
  local out = {}
  if type(text) ~= "string" then return out end
  for line in (text .. "\n"):gmatch("(.-)\n") do
    out[#out + 1] = line
  end
  return out
end

-- ── A1. The token file loads and publishes one vocabulary ─────────────────
local pkg = {}
local function loadPack(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return nil end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
  return ok
end

-- The real vendored brand table, not a stub: the whole point is that the
-- window adopts the body's table, so the spec must build the real one.
loadPack("Modules/Touchstone/Constants.lua")
check(type(StatForge) == "table" and type(StatForge.Colors) == "table",
  "precondition: the vendored body publishes StatForge.Colors")

loadPack("Theme.lua")
local T = pkg.Theme
check(type(T) == "table", "MightiePack/Theme.lua publishes pkg.Theme")

-- B. THE IDENTITY: one table, shared.
if type(T) == "table" then
  check(type(T.Brand) == "function", "the theme can name the brand table (T.Brand)")
  if type(T.Brand) == "function" then
    check(T.Brand() == StatForge.Colors,
      "the window's palette IS the body's table (not a matching copy)")
  end

  -- The fallback exists for the one case that needs it: a spec that loads the
  -- window without the body. It must not become a second truth — every brand
  -- value it states must equal the body's.
  check(type(T.fallback) == "table", "the theme carries a fallback palette")
  local brands = { "accent", "accentDim", "bg", "surface", "surfaceHover", "border",
                   "text", "textMuted", "textDim", "success", "warning", "danger",
                   "white", "black" }
  for _, name in ipairs(brands) do
    local real = StatForge.Colors[name]
    local fall = type(T.fallback) == "table" and T.fallback[name] or nil
    check(type(real) == "table" and type(fall) == "table",
      "both tables state colour " .. name)
    if type(real) == "table" and type(fall) == "table" then
      local same = real[1] == fall[1] and real[2] == fall[2] and real[3] == fall[3]
      check(same, "the fallback's " .. name .. " equals the body's (no silent second palette)")
    end
  end

  -- Every group the window needs, named once.
  for _, group in ipairs({ "font", "space", "size", "tex", "inset", "pack", "list" }) do
    check(type(T[group]) == "table", "the theme publishes the " .. group .. " group")
  end

  -- Colour lookup answers with the brand's values, and an unknown name is a
  -- visible white rather than nil (a nil in SetTextColor raises in the client).
  if type(T.R) == "function" then
    local r, g, b = T.R("accent", 1)
    local a = StatForge.Colors.accent
    check(r == a[1] and g == a[2] and b == a[3], "T.R('accent') returns the brand accent")
    local wr, wg, wb, wa = T.R("no_such_token")
    check(wr == 1 and wg == 1 and wb == 1 and wa == 1,
      "an unknown colour token is white, never nil")
  else
    check(false, "the theme exposes T.R(name, alpha)")
  end
end

-- ── A2. The window files carry no literals of their own ───────────────────
local WINDOW_FILES = {
  "Window.lua",
  "Window/TouchstoneTab.lua",
  "Window/ForagerTab.lua",
  -- Extended (audit V1, Dec 11, 2026): the Phase 4/5 pages. The list had
  -- gone stale — the guard passed while the two newest pages carried
  -- literals of their own.
  "Window/HearthTab.lua",
  "Window/GearRadarTab.lua",
  "Options.lua",
  "BugReport.lua",
  -- Extended (audit round 2, V-B): the loader, the error handler, the XP
  -- overlay and the Forager core state colours in chat and tooltips too,
  -- so they answer to the same one-palette rule.
  "Core.lua",
  "ErrorHandler.lua",
  "Modules/XpOverlay/Core.lua",
  "Modules/Forager/Core.lua",
  -- On the Grind's floating window (Dec 15, 2026): same one-palette rule.
  "Modules/OnTheGrind/Window.lua",
  -- Best-in-Bags' panel (audit R-09): the file landed Dec 19, four days after
  -- this list was last edited, and it carried a local six-colour copy of
  -- T.fallback plus two inline triples. The list is hand-kept, which is the
  -- whole hole — see the tree-enumerating leg below, which no longer trusts
  -- a human to remember.
  "Modules/Window/BestSetView.lua",
  "Window/CalmUITab.lua",
  "Modules/CalmUI/Tooltips.lua",
  "Modules/CalmUI/Chat.lua",
  "Modules/CalmUI/TargetDots.lua",
  "Modules/CalmUI/Nameplates.lua",
  "Modules/CalmUI/BuffAlerts.lua",
  "Modules/AuctionUpgrades/Panel.lua",
  -- Extended (audit N-11): files whose frame/fontstring creation went through
  -- pcall(CreateFrame, ...) or pcall(f.CreateFontString, ...) and slipped past
  -- the literal "CreateFrame(" / "CreateFontString(" detector below.
  "Modules/CalmUI/ObjectiveTracker.lua",
  "Modules/LootRoll/Core.lua",
  "Modules/Models/SpiritCal.lua",
  "Modules/QuestRewards/Core.lua",
  "Modules/ProofInspector/Panel.lua",
  -- Whispers' floating window (P1b, Dec 27, 2026): same one-palette rule.
  "Modules/Whispers/Window.lua",
  -- Bundle A-2: the /who lookup + presence frame (Who.lua) creates its own
  -- event frame, so it answers to the same one-palette rule.
  "Modules/Whispers/Who.lua",
  -- TownList's floating window (Card 2, Dec 27, 2026): same one-palette rule.
  "Modules/TownList/TownList_Window.lua",
}

-- An INTEGER colour triple at a colour call site: `AddLine(text, 1, 1, 1,
-- true)` states white without naming the token. The fractional check below
-- cannot see it (no component carries a `.`), so colour calls are checked
-- for the all-ones triple explicitly (audit round 2, V-B).
local function hasIntegerColourTriple(line)
  if not (line:find("AddLine", 1, true) or line:find("SetTextColor", 1, true)
    or line:find("SetVertexColor", 1, true)) then
    return false
  end
  return line:find("[%(%s,]1%s*,%s*1%s*,%s*1[%s,%)]") ~= nil
end

-- `{ 0.12, 0.34, 0.56 }` — a colour triple/quad written inline anywhere.
local function hasColourLiteral(line)
  local body = line:gsub("^%s*%-%-.*$", "")
  for a, b, c in body:gmatch("(%d+%.?%d*)%s*,%s*(%d+%.?%d*)%s*,%s*(%d+%.?%d*)") do
    local n1, n2, n3 = tonumber(a), tonumber(b), tonumber(c)
    if n1 and n2 and n3 and n1 <= 1 and n2 <= 1 and n3 <= 1 then
      -- A grid of small integers (1, 2, 3) is not a colour; a colour is at
      -- least one fractional component or an explicit 0..1 triple of floats.
      local fractional = a:find("%.") or b:find("%.") or c:find("%.")
      if fractional then return true end
    end
  end
  return false
end

-- The one sanctioned exception: ErrorHandler.lua's sanitizer BUILDS an
-- AddOns-relative path string for display in a bug report (it rewrites a
-- player's absolute path into a shareable relative one). That is string
-- surgery on a report, not a texture the UI draws — the texture-path rule
-- does not apply to it, and it is exempted by name here rather than
-- rewritten to dodge the pattern.
local TEXTURE_PATH_EXEMPT = { ["ErrorHandler.lua"] = true }

local offenders = {}
for _, rel in ipairs(WINDOW_FILES) do
  local text = readFile(root .. "/MightiePack/" .. rel)
  check(text ~= nil, rel .. " exists")
  for i, line in ipairs(lines(text)) do
    local trimmed = line:gsub("^%s+", "")
    local inComment = trimmed:sub(1, 2) == "--"
    if not inComment then
      if line:find("0x%x%x") then
        offenders[#offenders + 1] = rel .. ":" .. i .. " raw hex byte literal"
      end
      if line:find("#%x%x%x%x%x%x") then
        offenders[#offenders + 1] = rel .. ":" .. i .. " raw #RRGGBB literal"
      end
      if hasColourLiteral(line) then
        offenders[#offenders + 1] = rel .. ":" .. i .. " inline colour triple"
      end
      if hasIntegerColourTriple(line) then
        offenders[#offenders + 1] = rel .. ":" .. i .. " integer colour triple"
      end
      if line:find("Interface\\\\", 1, true)
        and not TEXTURE_PATH_EXEMPT[rel] then
        offenders[#offenders + 1] = rel .. ":" .. i .. " hard-coded texture path"
      end
    end
  end
end

check(#offenders == 0, "no colour/texture literals in the window files (found "
  .. tostring(#offenders) .. "): " .. table.concat(offenders, "; "))

-- The token file itself is where literals are allowed. If it has none, the
-- palette came from somewhere else and this pass measured nothing.
local themeText = readFile(root .. "/MightiePack/Theme.lua") or ""
check(themeText:find("%d%.%d%d%d"), "Theme.lua is the one file that states colour values")

-- ── A2a. The guard's COVERAGE is enumerated, not remembered (audit R-09) ───
-- WINDOW_FILES above is a hand-kept list, and that is the whole hole the audit
-- found: BestSetView.lua landed Dec 19 while the list was last edited Dec 15,
-- so a file carrying a six-colour copy of T.fallback and two inline triples sat
-- outside the guard and the guard still passed. This leg stops trusting the
-- list: every pack-owned MightiePack/**\/*.lua that creates a frame or paints
-- text colour must be in WINDOW_FILES or named in one of the two exempt
-- entries below.
--
-- The enumeration is a checked-in file (tests/fixtures/theme_guard_files.txt,
-- written by tools/gen_theme_guard_files.py): this harness is io.open-only —
-- there is no lfs, and io.popen is POSIX-child noise on the Windows loop. The
-- TOC cross-check is what keeps a checked-in list honest — a shipping file the
-- list does not carry fails here, by name, until the generator is re-run.
do
  local GUARD_FILES = "tests/fixtures/theme_guard_files.txt"
  local GUARD_EXEMPT = {
    ["Theme.lua"] = "the one file that states the colour values themselves",
  }
  local GUARD_EXEMPT_PREFIX = {
    ["Modules/Touchstone/"] = "vendored upstream code, folded verbatim — "
      .. "its literals are upstream's, and a hand edit is undone by the next sync",
  }

  local listText = readFile(root .. "/" .. GUARD_FILES)
  check(listText ~= nil, "A2a. the guard's file list is checked in (" .. GUARD_FILES .. ")")

  local guardSet, listed = {}, {}
  for line in (listText or ""):gmatch("[^\r\n]+") do
    local rel = line:match("^%s*(.-)%s*$")
    if rel ~= "" and rel:sub(1, 2) ~= "--" and not guardSet[rel] then
      guardSet[rel] = true
      listed[#listed + 1] = rel
    end
  end
  table.sort(listed)
  check(#listed > 30,
    "A2a. the enumeration is non-empty (" .. tostring(#listed) .. " file(s) listed)")

  -- The TOC's own list of shipped .lua files is every file the client loads;
  -- anything it names that the enumeration lacks means the list is stale.
  local missingFromList, tocLua = {}, 0
  local tocText = readFile(root .. "/MightiePack/MightiePack.toc") or ""
  for line in tocText:gmatch("[^\r\n]+") do
    if not line:match("^%s*##") and line:match("%.lua%s*$") then
      local rel = line:match("^%s*(.-)%s*$")
      tocLua = tocLua + 1
      if not guardSet[rel] then missingFromList[#missingFromList + 1] = rel end
    end
  end
  check(tocLua > 30,
    "A2a. the TOC's .lua entries were read (non-vacuity) — got " .. tostring(tocLua))
  check(#missingFromList == 0,
    "A2a. every file the TOC ships is in the guard's enumeration — missing "
      .. table.concat(missingFromList, ", ")
      .. " (re-run tools/gen_theme_guard_files.py)")

  -- What "creates frames or sets text colour" means, stated once: a raw frame
  -- or fontstring, a colour call on text, or one of the kit's own builders
  -- (which can still be handed a literal).
  local FRAME_OR_COLOUR = {
    "CreateFrame(", "pcall(CreateFrame,", "CreateFontString(", "CreateFontString,",
    "SetTextColor(", "AddLine(",
    "T.NewFrame(", "T.Panel(", "T.Button(", "T.Text(", "T.Label(",
    "T.ScrollList(", "T.PageHeader(",
  }

  local guardWindow = {}
  for _, rel in ipairs(WINDOW_FILES) do guardWindow[rel] = true end

  local unguarded, goneOnDisk, judged = {}, {}, 0
  for _, rel in ipairs(listed) do
    local exempt = GUARD_EXEMPT[rel]
    if not exempt then
      for prefix in pairs(GUARD_EXEMPT_PREFIX) do
        if rel:sub(1, #prefix) == prefix then exempt = GUARD_EXEMPT_PREFIX[prefix] end
      end
    end
    if not exempt then
      local text = readFile(root .. "/MightiePack/" .. rel)
      if text == nil then
        goneOnDisk[#goneOnDisk + 1] = rel
      else
        local hit = nil
        for _, call in ipairs(FRAME_OR_COLOUR) do
          if text:find(call, 1, true) ~= nil then
            hit = call
            break
          end
        end
        if hit then
          judged = judged + 1
          if not guardWindow[rel] then
            unguarded[#unguarded + 1] = rel .. " (" .. hit .. ")"
          end
        end
      end
    end
  end
  check(#goneOnDisk == 0,
    "A2a. every file the enumeration names still exists — gone: "
      .. table.concat(goneOnDisk, ", ")
      .. " (re-run tools/gen_theme_guard_files.py)")
  check(judged >= 10,
    "A2a. the coverage leg judged real files (non-vacuity) — got " .. tostring(judged))
  check(#unguarded == 0,
    "A2a. every pack-owned file that creates frames or paints text colour is in "
      .. "WINDOW_FILES or the exempt map — unguarded: " .. table.concat(unguarded, ", "))
end

-- ── A2b. The Phase 4/5 pages answer to the same guard (audit V1) ──────────
-- HearthTab and GearRadarTab joined WINDOW_FILES above after the Dec 11
-- audit found the list had gone stale — the guard passed while the two
-- newest pages carried literals. Their former literals now live in T.tex:
-- the Home stat-tile icons and the icon bevel crop.
if type(T) == "table" and type(T.tex) == "table" then
  check(T.tex.tileGold == "Interface\\Icons\\INV_Misc_Coin_01",
    "T.tex.tileGold states the Home gold tile's icon")
  check(T.tex.tileRadar == "Interface\\Icons\\INV_Chest_Plate06",
    "T.tex.tileRadar states the Home radar tile's icon")
  check(T.tex.tileBags == "Interface\\Icons\\INV_Misc_Bag_08",
    "T.tex.tileBags states the Home bags tile's icon")
  check(T.tex.tileUpgrades == "Interface\\Icons\\INV_Misc_Book_09",
    "T.tex.tileUpgrades states the Home upgrades tile's icon")
  local crop = T.tex.iconCrop
  check(type(crop) == "table" and crop[1] == 0.08 and crop[2] == 0.92
    and crop[3] == 0.08 and crop[4] == 0.92,
    "T.tex.iconCrop states the icon bevel crop (0.08, 0.92, 0.08, 0.92)")
  -- And the theme's own icon frame crops from the token, not a second
  -- statement of the numbers (V1 review follow-up, Hark).
  check(themeText:find("T.tex.iconCrop", 1, true) ~= nil,
    "T.IconFrame crops from T.tex.iconCrop")
end

-- ── A2c. The bug label wears the same text shadow as its siblings ──────
-- "Report a bug" was the only sidebar label built without T.TextShadow
-- (audit Qwen-V4): nav labels, group labels, the title and the plaque
-- all take one. The label is a fontstring local named bfs in Window.lua.
do
  local winText = readFile(root .. "/MightiePack/Window.lua") or ""
  check(winText:find("T.TextShadow(bfs", 1, true) ~= nil,
    "Window.lua gives the Report-a-bug label its T.TextShadow (audit V4)")
end

-- The Forager answer panel's bottom clearance is the pin button's height,
-- read from its size token — not a bare 22 riding in a spacing sum
-- (audits A-12 / V2-pin).
local foragerText = readFile(root .. "/MightiePack/Window/ForagerTab.lua") or ""
check(foragerText:find("T.space.sm + 22", 1, true) == nil,
  "ForagerTab's answer clearance carries no bare 22")
local _, pinReads = foragerText:gsub('sizeToken%("pinButtonH", 22%)', "")
check(pinReads >= 3,
  "ForagerTab reads the pinButtonH token at the button and both clearance sites")

-- ── A3. The ITEM LIST reads the same token file ───────────────────────────
-- mira's note on the card: the row model's spacing belongs WITH the list's
-- theme tokens, not bolted on. The vendored UpgradesTab is a file we do not
-- own, so its values arrive through the theme's published global; this leg
-- checks the wiring rather than trusting the patch text.
local upg = readFile(root .. "/MightiePack/Modules/Touchstone/UpgradesTab.lua") or ""
check(upg ~= "", "UpgradesTab.lua is readable")
check(upg:find("MightiePackTheme", 1, true) ~= nil,
  "the item list reads the pack's theme (MightiePackTheme) for its metrics")
check(upg:find("local ROW_H   = 34", 1, true) == nil,
  "the item list no longer states ROW_H as a bare literal of its own")
-- The keys the CARD rows take from the theme (Concept A Phase 2, Nov 30 —
-- the ledger's gutter/mark/rule/nameGapX reads retired with the gutter; the
-- card's own metrics joined: cardMin, cardGap, cardPad, icon, pillH, pillSize).
-- An unused metric in the theme is the start of a second layout, so this list
-- is exactly what the item list reads.
local LEDGER_KEYS = {
  "inset", "nameGap",
  "change", "padTop", "padBottom",
  "nameSize", "reasonSize", "labelSize",
  "cardMin", "cardGap", "cardPad", "icon", "pillH", "pillSize",
}
for _, key in ipairs(LEDGER_KEYS) do
  check(upg:find("LIST%." .. key) ~= nil,
    "the item list takes " .. key .. " from the theme's T.list")
end
if type(T) == "table" and type(T.list) == "table" then
  for _, key in ipairs(LEDGER_KEYS) do
    check(type(T.list[key]) == "number", "the theme publishes T.list." .. key)
  end
end
-- And the global is the same table as pkg.Theme: one vocabulary, one name the
-- vendored file can reach without depending on the body's load order.
check(MightiePackTheme == T, "MightiePackTheme is the same table as pkg.Theme")

-- ── The outer tab's highlight belongs to the PACK's palette, not the body's ──
-- Owner retest of 647bedf (2026-11-14): the live window matched the approved
-- render everywhere except the current tab's underline, still the vendored
-- body's teal (#66fcf1) where the render draws it white. A token saying
-- `base = "accent"` resolves against the BODY's brand, so the window inherits
-- the module's colour with no hex literal anywhere — which is exactly why the
-- raw-hex scan could not catch it.
-- Concept A (2026-11-30) supersedes the white rule: the approved render now
-- draws the underline GOLD. The mechanism lesson stands — the underline is
-- still resolved from a PACK-owned palette (the craft tokens), never from
-- the body's brand, even though the migrated brand accent is now the same
-- gold by design. What is pinned here is the source, not the coincidence.
if type(T.R) == "function" and type(T.Craft) == "function" then
  local ur, ug, ub = T.R("tabUnder")
  local cr, cg, cb = T.Craft("gold")
  check(ur == cr and ug == cg and ub == cb,
    "the current tab's underline is the pack's craft gold (Concept A)")
  if type(T.pack) == "table" and type(T.pack.tabUnder) == "table" then
    check(T.pack.tabUnder.craft == "gold",
      "the underline token names the pack's craft palette, not the body's brand")
  end
end

-- ── The warm overhaul (Dec 2, 2026): the pack's surfaces are wood ────────
-- Jeremy's ruling: the blue-grey look reads "outer spacey / sci-fi" and
-- is out, pack-wide. What is pinned here is the DIRECTION, measurably:
-- a warm colour's red channel beats its blue; the old slate's did not.
-- The sidebar is the craft palette's wood, the window field its deep
-- wood, and the ledger sheet — the last blue-grey surface — is warm
-- too. The verdict pair (ledger upgrade/tradeoff) is NOT part of this:
-- it is the One Ledger parity line with the vendored body and stays.
if type(T) == "table" and type(T.R) == "function" and type(T.Craft) == "function" then
  local function warm(r, g, b) return r ~= nil and r > b end
  local wr, wg, wb = T.R("windowBg")
  check(warm(wr, wg, wb), "the window field is warm (deep wood, not slate)")
  local sr, sg, sb = T.R("sidebarBg")
  local cr2, cg2, cb2 = T.Craft("wood")
  check(sr == cr2 and sg == cg2 and sb == cb2,
    "the sidebar paints the craft palette's wood")
  check(warm(sr, sg, sb), "the sidebar's wood is warm")
  local hr, hg, hb = T.R("tabHover")
  local lr, lg, lb = T.Craft("leather")
  check(hr == lr and hg == lg and hb == lb,
    "a hovered nav entry tints with the craft palette's leather")
  if type(T.ledgerPalette) == "table" and type(T.ledgerPalette.bg) == "table" then
    local lbg = T.ledgerPalette.bg
    check(warm(lbg[1], lbg[2], lbg[3]), "the ledger sheet is warm (no slate left)")
    local lt = T.ledgerPalette.text
    check(type(lt) == "table" and warm(lt[1], lt[2], lt[3]),
      "the ledger's text is parchment-warm")
  end
  check(type(T.size) == "table" and type(T.size.sidebarW) == "number",
    "the theme sizes the sidebar's column")
  check(type(T.size) == "table" and T.size.titleBand == nil and T.size.tabStrip == nil,
    "the title band and tab strip are gone from the vocabulary")
end

-- ── A4. The SIZE vocabulary is guarded like the other groups ────────────
-- The tokenisation's second round (Jia's audit, Dec 2026): the Forager
-- list's width and the bug popup's sizes were still literals at their
-- call sites while every other metric had moved into T.size. The guard
-- has A3's shape: the keys exist with the audited values, the consumers
-- read them through the guarded accessor, and the old bare statements
-- are gone from the consumer files. (Five older size keys — statusDot,
-- contentPad, checkSize, summaryStrip, meter — were published but never
-- consumed; audit V8 retired them, and the legs below keep them out:
-- a published-but-unread token is a promise nothing keeps.)
if type(T) == "table" and type(T.size) == "table" then
  for key, v in pairs(T.size) do
    check(type(v) == "number", "every T.size value is a number (" .. tostring(key) .. ")")
  end
  local SIZED = {
    foragerListW = 192, popupW = 520, popupH = 460,
    popupEditW = 488, popupEditH = 320,
  }
  for key, want in pairs(SIZED) do
    check(T.size[key] == want,
      "the theme publishes T.size." .. key .. " = " .. want
        .. " (got " .. tostring(T.size[key]) .. ")")
  end
  for _, key in ipairs({ "statusDot", "contentPad", "checkSize", "summaryStrip", "meter" }) do
    check(T.size[key] == nil,
      "T.size." .. key .. " stays retired (audit V8: published but never consumed)")
  end
  local forager = readFile(root .. "/MightiePack/Window/ForagerTab.lua") or ""
  check(forager:find('sizeToken("foragerListW"', 1, true) ~= nil,
    "the Forager list takes its width from T.size.foragerListW")
  for _, bare in ipairs({ '"SetWidth", 192', '"SetSize", 192' }) do
    check(forager:find(bare, 1, true) == nil,
      "the Forager tab no longer states the list width as a literal (" .. bare .. ")")
  end
  local bug = readFile(root .. "/MightiePack/BugReport.lua") or ""
  for _, key in ipairs({ "popupW", "popupH", "popupEditW", "popupEditH" }) do
    check(bug:find('sizeToken("' .. key .. '"', 1, true) ~= nil,
      "the bug popup takes " .. key .. " from T.size")
  end
  for _, bare in ipairs({
    "frame, 520, 460", "frame, 520)", "frame, 460)",
    "edit, 488, 320", "edit, 488)", "edit, 320)",
  }) do
    check(bug:find(bare, 1, true) == nil,
      "the bug popup no longer states a size as a literal (" .. bare .. ")")
  end
  -- V3: the popup's font fallback goes through the theme's primitive —
  -- since A-05 it lives in the kit's edit box, at the token's size.
  -- Behaviour, not source text (review, batch 5): build a kit edit box
  -- in the no-font-objects shape and read the size it lands at. (That
  -- the popup builds through the kit is pinned behaviourally in
  -- bugreport_spec's kit-path leg.)
  do
    local savedCreate = CreateFrame
    local savedChat, savedHi, savedNorm = ChatFontNormal, GameFontHighlight, GameFontNormal
    ChatFontNormal, GameFontHighlight, GameFontNormal = nil, nil, nil
    local box = nil
    CreateFrame = function(kind)
      local o = { scripts = {} }
      function o:SetScript(k, f) self.scripts[k] = f end
      function o:SetTextColor() end
      function o:EnableMouse() end
      function o:EnableKeyboard() end
      function o:SetMultiLine() end
      function o:SetAutoFocus() end
      function o:SetTextInsets() end
      function o:GetFont() return "Fonts\\MORPHEUS.TTF", 12, "" end
      function o:SetFont(...)
        local a = { ... }
        self.font = { a[1], a[2], a[3] }
      end
      box = o
      return o
    end
    local parent = {}
    if type(T.EditBox) == "function" then T.EditBox(parent) end
    check(type(box) == "table" and type(box.font) == "table"
      and box.font[2] == T.size.editFont,
      "the kit edit box's font fallback lands at T.size.editFont (got "
      .. tostring(box and box.font and box.font[2]) .. ")")
    CreateFrame = savedCreate
    ChatFontNormal, GameFontHighlight, GameFontNormal = savedChat, savedHi, savedNorm
  end
end


-- ═══════════════════════════════════════════════════════════════════════════
-- A5. A-09: THE LAST LITERAL ALPHAS AND THE CLASS COLOUR
-- ═══════════════════════════════════════════════════════════════════════════
-- The remaining bare alphas (shadow, tiles, watermark) are T.alpha keys,
-- the shadow black comes from the ledger palette, and the character
-- name's class colour is read through T.ClassColor — the one sanctioned
-- RAID_CLASS_COLORS read.
check(T.alpha.shadow == 0.85 and T.alpha.shadowStrong == 1
  and T.alpha.tileLeather == 0.50 and T.alpha.tileWood == 0.55
  and T.alpha.watermark == 0.16,
  "A5. T.alpha names the shadow, tile and watermark alphas (audit A-09)")
do
  local saved = rawget(_G, "RAID_CLASS_COLORS")
  _G.RAID_CLASS_COLORS = { PALADIN = { r = 0.96, g = 0.55, b = 0.73 } }
  local r, g, b = T.ClassColor("PALADIN")
  check(r == 0.96 and g == 0.55 and b == 0.73,
    "A5. T.ClassColor resolves the client's class colour (audit A-09)")
  check(T.ClassColor("NPC") == nil,
    "A5. T.ClassColor answers nil for an unknown class (audit A-09)")
  _G.RAID_CLASS_COLORS = saved
end
do
  -- Behavioural, not a grep (Hark's review rule): a stub FontString
  -- records what TextShadow actually paints. The A-09 token read
  -- T.Ledger("black") before the ledger palette carried black, and the
  -- accessor's white fallback painted every label's shadow white —
  -- the source legs below all passed while it did.
  local painted = {}
  local fs = {
    SetShadowColor = function(_, r, g, b, a) painted = { r, g, b, a } end,
    SetShadowOffset = function() end,
  }
  T.TextShadow(fs, false)
  check(painted[1] == 0 and painted[2] == 0 and painted[3] == 0 and painted[4] == 0.85,
    "A5. TextShadow paints a BLACK shadow at the token alpha (audit A-09)")
  T.TextShadow(fs, true)
  check(painted[1] == 0 and painted[2] == 0 and painted[3] == 0 and painted[4] == 1,
    "A5. TextShadow strong paints black at full alpha (audit A-09)")
  check(T.alpha.sheen == 0.14,
    "A5. the button sheen's alpha is a token too (audit A-09)")
end
do
  local themeSrc = readFile(root .. "/MightiePack/Theme.lua") or ""
  check(themeSrc:find('SetShadowColor", r, g, b', 1, true) ~= nil,
    "A5. TextShadow paints the palette black, not a literal (audit A-09)")
  local winSrc = readFile(root .. "/MightiePack/Window.lua") or ""
  check(winSrc:find('SetBackdropColor", 0, 0, 0, 0', 1, true) == nil
    and winSrc:find("alpha = T.alpha.tileLeather", 1, true) ~= nil
    and winSrc:find("alpha = T.alpha.tileWood", 1, true) ~= nil,
    "A5. Window's clear and tile alphas read tokens (audit A-09)")
  local htSrc = readFile(root .. "/MightiePack/Window/HearthTab.lua") or ""
  check(htSrc:find("RAID_CLASS_COLORS", 1, true) == nil
    and htSrc:find("T.ClassColor", 1, true) ~= nil
    and htSrc:find('SetAlpha", 0.16', 1, true) == nil,
    "A5. HearthTab reads the class colour and watermark through the theme (audit A-09)")
end

-- ── A6. A-21: MEDIA NAMES ARE TOKENS, AND LIST SIZES ARE WHOLE (V9) ─────
-- The eight pack Media files are named once, in T.media; no window file
-- may pass a literal filename to T.MediaPath again. And T.list's font
-- sizes are whole pixels — a fractional size is the one-pixel shimmer
-- suspect (audit Bruce-V9).
do
  check(type(T.media) == "table"
    and T.media.barFill == "bar-fill.tga"
    and T.media.crest == "crest.tga"
    and T.media.filigreeCorner == "filigree-corner.tga"
    and T.media.hearthScene == "hearth-scene.tga"
    and T.media.leatherTile == "leather-tile.tga"
    and T.media.navSep == "nav-sep.tga"
    and T.media.plaqueBg == "plaque-bg.tga"
    and T.media.woodTile == "wood-tile.tga",
    "A6. T.media names the eight pack Media files (audit A-21)")
  for _, rel in ipairs(WINDOW_FILES) do
    local src = readFile(root .. "/MightiePack/" .. rel) or ""
    check(src:find('MediaPath("', 1, true) == nil,
      "A6. " .. rel .. " names no Media file literally (audit A-21)")
  end
  local themeSrc = readFile(root .. "/MightiePack/Theme.lua") or ""
  check(themeSrc:find('MediaPath("', 1, true) == nil,
    "A6. Theme itself resolves media through T.media (audit A-21)")
  -- Every named file exists on disk and resolves to its own path.
  for key, file in pairs(T.media) do
    local fh = io.open(root .. "/MightiePack/Media/" .. file, "rb")
    check(fh ~= nil, "A6. T.media." .. key .. " names a real file ("
      .. file .. ")")
    if fh then fh:close() end
    check(T.MediaPath(file) == "Interface\\AddOns\\MightiePack\\Media\\" .. file,
      "A6. T.media." .. key .. " resolves to its Media path")
  end
  -- Every T.media.<key> referenced anywhere in pack-owned code exists
  -- in the table — a typo'd key resolves nil and blanks a texture
  -- silently, which no literal grep can see.
  local mediaScanFiles = { "Theme.lua" }
  for _, rel in ipairs(WINDOW_FILES) do
    mediaScanFiles[#mediaScanFiles + 1] = rel
  end
  for _, rel in ipairs(mediaScanFiles) do
    local src = readFile(root .. "/MightiePack/" .. rel) or ""
    for key in src:gmatch("T%.media%.([A-Za-z]+)") do
      check(T.media[key] ~= nil,
        "A6. " .. rel .. " references T.media." .. key .. ", which exists")
    end
    -- And no .tga literal survives outside the vendored-asset calls
    -- (AssetPath / artPath name the body's art, a different system).
    -- Theme.lua is scanned with its T.media table removed — the table
    -- is the one place the literals belong.
    local scan = src
    if rel == "Theme.lua" then
      -- Both media tables are where the filenames belong: the pack's own
      -- eight, and Whispers' three module files (Card B).
      for _ = 1, 2 do
        local a = scan:find("T.media = {", 1, true) or scan:find("T.whispersMedia = {", 1, true)
        if not a then break end
        local b = scan:find("\n}\n", a)
        if not (a and b) then break end
        scan = scan:sub(1, a) .. scan:sub(b + 3)
      end
    end
    for _, line in ipairs(lines(scan)) do
      if line:find('%.tga"') and not line:find("AssetPath", 1, true)
        and not line:find("assetPath(", 1, true)
        and not line:find("artPath(", 1, true) then
        check(false, "A6. " .. rel
          .. " names no .tga literally outside T.media: "
          .. line:match("^%s*(.-)%s*$"):sub(1, 60))
      end
    end
  end
  -- The resolution path itself, driven: T.Tile with a token name paints
  -- the token's file.
  do
    local texStub = { path = nil }
    function texStub:SetTexture(p) self.path = p end
    function texStub:SetTexCoord() end
    function texStub:SetVertexColor() end
    function texStub:SetAlpha() end
    function texStub:SetAllPoints() end
    function texStub:SetSnapToPixelGrid() end
    function texStub:SetTexelSnappingBias() end
    local parentStub = {}
    function parentStub:CreateTexture() return texStub end
    function parentStub:GetWidth() return 256 end
    function parentStub:GetHeight() return 256 end
    function parentStub:SetScript() end
    local tex = T.Tile(parentStub, T.media.leatherTile, 128, 128, {})
    check(tex == texStub
      and texStub.path == T.MediaPath("leather-tile.tga"),
      "A6. T.Tile paints the file T.media.leatherTile names")
  end
  check(T.list.nameSize == math.floor(T.list.nameSize)
    and T.list.labelSize == math.floor(T.list.labelSize)
    and T.list.pillSize == math.floor(T.list.pillSize),
    "A6. the list font sizes are whole pixels (audit Bruce-V9)")
end

-- ── The deep sheet is a PACK TOKEN (card t_d9f5b030, Dec 27 2026) ──────────
-- `panelDeep` is a T.craft entry; handing the bare name to T.Fill / T.Panel
-- used to fall through T.pack → T.Dim (the brand has no such colour) → the
-- white fallback, and the Whispers surfaces painted solid white in the live
-- client while the mock suite stayed green. T.pack now carries the name,
-- reading the craft sheet, so T.R("panelDeep") is the deep sheet.
if type(T.pack) == "table" and type(T.craftPalette) == "table" then
  local spec = T.pack.panelDeep
  check(type(spec) == "table" and spec.craft == "panelDeep",
    "T.pack.panelDeep reads the craft palette's deep sheet")
  local r, g, b = T.R("panelDeep")
  local cr, cg, cb = T.Craft("panelDeep")
  check(r == cr and g == cg and b == cb,
    "T.R('panelDeep') resolves to the craft deep sheet, not the white fallback (got "
      .. tostring(r) .. ", " .. tostring(g) .. ", " .. tostring(b) .. ")")
  check(r < 0.2 and g < 0.2 and b < 0.2,
    "the deep sheet is dark (got " .. tostring(r) .. ", " .. tostring(g) .. ", " .. tostring(b) .. ")")
end

-- ── The Whispers polish palette is a set of PACK TOKENS (Card B, Dec 27 2026)
-- Bruce's amendment 1: every colour the restyled messenger uses is a T.pack
-- token, never a module-local constant — the `panelDeep` bypass (a craft name
-- with no pack token, painting white) is what that rule exists to stop. Each
-- value is Neon's hex as Bruce amended it: metadata grey #847D73 (amendment 2,
-- the 4.5:1 floor), and `panel` / `goldDim` — the two craft entries the spec
-- names directly — are tokens too (neither was, and both fell to the white
-- fallback; W16 in whispers_window_spec.lua caught them on the first run).
do
  local function hex(r, g, b)
    return string.format("#%02X%02X%02X", math.floor(r * 255 + 0.5),
      math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
  end
  local POLISH = {
    bubbleIn = "#1C1A18", bubbleOut = "#23171C", rowHover = "#1E1B1A",
    rowSelected = "#241D1B", toastCard = "#191716", textPrimary = "#EDE8E1",
    textSecondary = "#9E978E", textMeta = "#847D73", statusGreen = "#68B878",
    dangerMuted = "#C95858", sendIdle = "#181615",
    panel = "#161513", goldDim = "#7A6233",
  }
  for name, want in pairs(POLISH) do
    check(type(T.pack[name]) == "table",
      "Card B: T.pack." .. name .. " is a declared token")
    local r, g, b = T.R(name)
    local got = hex(r, g, b)
    check(got == want, "Card B: T.R('" .. name .. "') is " .. want .. " (got " .. got .. ")")
  end
  -- toastCard carries Bruce's stated 0.96 alpha on the token itself.
  local _, _, _, toastAlpha = T.R("toastCard")
  check(math.abs(toastAlpha - 0.96) < 0.001,
    "Card B: T.R('toastCard') states alpha 0.96 (got " .. tostring(toastAlpha) .. ")")
  -- Amendment 2: the metadata grey clears the 4.5:1 floor on panelDeep.
  local function lum(c)
    local function channel(v)
      if v <= 0.03928 then return v / 12.92 end
      return ((v + 0.055) / 1.055) ^ 2.4
    end
    return 0.2126 * channel(c[1]) + 0.7152 * channel(c[2]) + 0.0722 * channel(c[3])
  end
  local function contrast(a, b)
    local la, lb = lum(a), lum(b)
    if la < lb then la, lb = lb, la end
    return (la + 0.05) / (lb + 0.05)
  end
  local deep = { T.R("panelDeep") }
  local ratio = contrast({ T.R("textMeta") }, deep)
  check(ratio >= 4.5,
    ("Card B: textMeta clears 4.5:1 on panelDeep (got %.2f:1)"):format(ratio))
  check(contrast({ 0.431, 0.408, 0.380 }, deep) < 4.5,
    "precondition: the grey Bruce rejected (#6E6861) is under the 4.5:1 floor")
  -- `danger` itself must NOT have been registered: T.pack.danger would shadow
  -- StatForge.Colors.danger (#EF4444) for every T.R("danger") caller pack-wide.
  check(T.pack.danger == nil,
    "Card B: the Whispers red is dangerMuted — T.pack.danger stays the brand's")
  local dr, dg, db = T.R("danger")
  local brandDanger = StatForge.Colors.danger
  check(dr == brandDanger[1] and dg == brandDanger[2] and db == brandDanger[3],
    "the brand danger is untouched by Card B")
end

-- ── Whispers polish #2 (Dec 28 2026): class-tint wash tokens + accessors ────
do
  -- The wash tokens state the base fill AND the wash alpha; outgoing is deeper.
  check(type(T.pack.bubbleWashIn) == "table" and type(T.pack.bubbleWashOut) == "table"
    and type(T.pack.bubbleWashFailed) == "table" and type(T.pack.textTime) == "table",
    "polish #2: the wash and dim-time tokens are T.pack tokens")
  local inR, _, _, inA = T.R("bubbleWashIn")
  local outR, _, _, outA = T.R("bubbleWashOut")
  local baseIn = T.R("bubbleIn")
  local baseOut = T.R("bubbleOut")
  check(inR == baseIn and outR == baseOut,
    "polish #2: the wash tokens resolve to their base bubble fills")
  check(inA == 0.20 and outA == 0.32,
    ("polish #2: the wash alphas are 0.20 in / 0.32 out (got %s / %s)"):format(
      tostring(inA), tostring(outA)))
  check(outA > inA, "polish #2: the outgoing class wash is the deeper of the two")
  local _, _, _, failA = T.R("bubbleWashFailed")
  local dmR = T.R("dangerMuted")
  local _, _, _, dmA = T.R("dangerMuted")
  check(failA == 0.28 and dmA == 1,
    "polish #2: bubbleWashFailed is dangerMuted @0.28")
  check(dmR == T.R("bubbleWashFailed"), "polish #2: the failed wash is the dangerMuted colour")
  local metaR, _, _, metaA = T.R("textMeta")
  local timeR, _, _, timeA = T.R("textTime")
  check(metaR == timeR and metaA == 1 and timeA == 0.45,
    "polish #2: textTime is textMeta at 45% (the token itself stays alpha 1)")
  -- The wash accessors: class composed at the token's alpha, unknown untouched.
  _G.RAID_CLASS_COLORS = { MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
  local r1 = { T.ClassWash("bubbleWashIn", "MAGE") }
  local b1, b2, b3 = T.R("bubbleIn")
  check(math.abs(r1[1] - (b1 + (0.25 - b1) * 0.20)) < 0.001
    and math.abs(r1[2] - (b2 + (0.78 - b2) * 0.20)) < 0.001
    and math.abs(r1[3] - (b3 + (0.92 - b3) * 0.20)) < 0.001 and r1[4] == 1,
    "polish #2: T.ClassWash composes the class over the base at the token alpha")
  local r2 = { T.ClassWash("bubbleWashIn", "GARBAGE") }
  local r3 = { T.ClassWash("bubbleWashIn", nil) }
  check(r2[1] == b1 and r2[2] == b2 and r2[3] == b3 and r2[4] == 1
    and r3[1] == b1 and r3[2] == b2 and r3[3] == b3 and r3[4] == 1,
    "polish #2: T.ClassWash returns the neutral base for an unknown / missing class")
  _G.RAID_CLASS_COLORS = nil
end

-- ── Whispers' module media (Card B) ────────────────────────────────────────
do
  check(type(T.whispersMedia) == "table",
    "T.whispersMedia publishes the module's media names")
  local want = {
    glyphBack = "whisper-glyph-back.tga",
    glyphFront = "whisper-glyph-front.tga",
    disc = "whisper-disc.tga",
    bubble = "whisper-bubble.tga",
    grip = "whisper-grip.tga",
    pencil = "whisper-pencil.tga",
  }
  for key, file in pairs(want) do
    check(T.whispersMedia[key] == file, "T.whispersMedia." .. key .. " names " .. file)
    local fh = io.open(root .. "/MightiePack/Modules/Whispers/Media/" .. file, "rb")
    check(fh ~= nil, "T.whispersMedia." .. key .. " names a real file (" .. file .. ")")
    if fh then fh:close() end
    check(T.WhispersMediaPath(file) ==
      "Interface\\AddOns\\MightiePack\\Modules\\Whispers\\Media\\" .. file,
      "T.whispersMedia." .. key .. " resolves to its module media path")
  end
  -- The glyph art is the vendored WhisperMessenger pair (MIT) and the disc is
  -- ours: both are noticed in the module's own licence file.
  local licence = readFile(root .. "/MightiePack/Modules/Whispers/LICENSE_WHISPERS") or ""
  check(licence:find("whisper-glyph-back.tga", 1, true) ~= nil
    and licence:find("whisper-glyph-front.tga", 1, true) ~= nil,
    "the vendored glyph art is noticed in LICENSE_WHISPERS")
  check(licence:find("whisper-disc.tga", 1, true) ~= nil,
    "the authored disc mask is noticed in LICENSE_WHISPERS")
  check(licence:find("whisper-bubble.tga", 1, true) ~= nil,
    "the authored bubble mask is noticed in LICENSE_WHISPERS")
  check(licence:find("whisper-grip.tga", 1, true) ~= nil,
    "the authored grip glyph is noticed in LICENSE_WHISPERS")
  check(licence:find("whisper-pencil.tga", 1, true) ~= nil,
    "the authored pencil glyph is noticed in LICENSE_WHISPERS")
  -- The TOC's Assets line ships them (the packager reads that line).
  local tocText = readFile(root .. "/MightiePack/MightiePack.toc") or ""
  for key, file in pairs(want) do
    check(tocText:find("Modules/Whispers/Media/" .. file, 1, true) ~= nil,
      "MightiePack.toc ## Assets lists Modules/Whispers/Media/" .. file
        .. " (" .. key .. ")")
  end
end

-- N-02: the keyword EditBox's focused-border alpha lives on the
-- whisperRoseEdge token (0.65), not as a bare literal at the Options call.
if type(T.pack) == "table" and type(T.pack.whisperRoseEdge) == "table" then
  check(T.pack.whisperRoseEdge.craft == "whisperRose" and T.pack.whisperRoseEdge.alpha == 0.65,
    "N-02. whisperRoseEdge is whisperRose at alpha 0.65 (got craft="
      .. tostring(T.pack.whisperRoseEdge.craft) .. ", alpha=" .. tostring(T.pack.whisperRoseEdge.alpha) .. ")")
  local _, _, _, wa = T.R("whisperRoseEdge")
  check(wa == 0.65, "N-02. T.R('whisperRoseEdge') resolves alpha 0.65 (got " .. tostring(wa) .. ")")
else
  check(false, "N-02. T.pack carries the whisperRoseEdge token")
end

-- ── Standalone Whispers shell tokens & 10 monochrome icons ─────────────────
do
  local function hex(r, g, b)
    return string.format("#%02X%02X%02X", math.floor(r * 255 + 0.5),
      math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
  end
  local wr, wg, wb = T.R("whisperRose")
  check(hex(wr, wg, wb) == "#D96B8A",
    "Standalone Whispers: whisperRose is #D96B8A (got " .. hex(wr, wg, wb) .. ")")

  local STANDALONE = {
    bgCanvas = { "#16120F", 0.99 },
    bgSidebar = { "#1D1713", 0.99 },
    bgHeader = { "#221B16", 0.99 },
    tabActiveFill = { "#2E241A", 1 },
    bgBubbleIn = { "#28201B", 1 },
    bgBubbleOut = { "#3B242D", 1 },
    bgInput = { "#120E0C", 1 },
    bgToast = { "#161210", 0.94 },
    borderFrame = { "#A8844A", 1 },
    borderSubtle = { "#4E3E30", 1 },
    borderFocus = { "#C8A45D", 1 },
    borderBubbleOut = { "#8C586A", 1 },
    goldActive = { "#D4AF5A", 1 },
    goldEyebrow = { "#A88A52", 1 },
    whisperTextPrimary = { "#EDE4D5", 1 },
    whisperTextSecondary = { "#9E9080", 1 },
    whisperTextMuted = { "#857868", 1 },
    statusOnline = { "#4ADE80", 1 },
    statusSeen = { "#6BAF7B", 1 },
    rowSelectedGrad = { "#D4AF5A", 0.30 },
    orbBg = { "#161210", 1 },
  }
  for name, spec in pairs(STANDALONE) do
    check(type(T.pack[name]) == "table",
      "Standalone Whispers: T.pack." .. name .. " is a declared token")
    local r, g, b, a = T.R(name)
    local got = hex(r, g, b)
    check(got == spec[1],
      "Standalone Whispers: T.R('" .. name .. "') is " .. spec[1] .. " (got " .. got .. ")")
    check(math.abs(a - spec[2]) < 0.001,
      "Standalone Whispers: T.R('" .. name .. "') alpha is " .. tostring(spec[2])
        .. " (got " .. tostring(a) .. ")")
  end
  check(T.pack.textMuted == nil,
    "Standalone Whispers: T.pack.textMuted stays nil (brand StatForge.Colors.textMuted not shadowed)")
  check(T.pack.danger == nil,
    "Standalone Whispers: T.pack.danger stays nil (brand StatForge.Colors.danger not shadowed)")

  local newMedia = {
    compose = "whisper-compose.tga",
    roster = "whisper-roster.tga",
    trash = "whisper-trash.tga",
    gear = "whisper-gear.tga",
    search = "whisper-search.tga",
    link = "whisper-link.tga",
    emoji = "whisper-emoji.tga",
    send = "whisper-send.tga",
    orbSpeech = "whisper-orb-speech.tga",
    roundFill = "whisper-round-fill.tga",
    roundBorder = "whisper-round-border.tga",
    frameEdge = "whisper-frame-edge.tga",
    emojiAtlas = "whisper-emoji-atlas.tga",
  }
  check(T.tex.raidIcons == "Interface\\TargetingFrame\\UI-RaidTargetingIcons",
    "Standalone Whispers: T.tex.raidIcons names Blizzard's raid target icon sheet")
  local licence = readFile(root .. "/MightiePack/Modules/Whispers/LICENSE_WHISPERS") or ""
  local tocText = readFile(root .. "/MightiePack/MightiePack.toc") or ""
  for key, file in pairs(newMedia) do
    check(T.whispersMedia[key] == file,
      "Standalone Whispers: T.whispersMedia." .. key .. " names " .. file)
  end
  local whispersMediaCount = 0
  for key, file in pairs(T.whispersMedia) do
    whispersMediaCount = whispersMediaCount + 1
    local fh = io.open(root .. "/MightiePack/Modules/Whispers/Media/" .. file, "rb")
    check(fh ~= nil, "Standalone Whispers: " .. key .. " (" .. file .. ") exists on disk")
    if fh then fh:close() end
    check(tocText:find("Modules/Whispers/Media/" .. file, 1, true) ~= nil,
      "Standalone Whispers: MightiePack.toc lists Modules/Whispers/Media/" .. file)
    check(licence:find(file, 1, true) ~= nil,
      "Standalone Whispers: LICENSE_WHISPERS notices " .. file)
  end
  check(whispersMediaCount > 0, "Standalone Whispers: T.whispersMedia is non-empty")
end

if failed == 0 then
  print("theme_tokens_spec: ok")
else
  print(("theme_tokens_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
