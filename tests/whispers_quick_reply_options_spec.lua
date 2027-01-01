-- whispers_quick_reply_options_spec.lua — the Whispers quick-reply rows on
-- the Pack Settings page: the #473 loading-screen hang fix.
--
-- The defect (bisected in-client, fix-tips-473 logs): buildWhispersSection
-- ran at FILE LOAD (Options.lua's trailing pkg.SyncOptionsRows()), and the
-- quick-reply block called tip(up, …) / tip(down, …) right after each of the
-- 20 buttons was created. tip() -> T.Tooltip -> GameTooltip:SetOwner + Show:
-- an EAGER tooltip show, 20 times during load. That single change froze the
-- client. Every other tip() in Options.lua sits inside an OnEnter.
-- (M-01 later moved the whole build off file scope to the first open; Q1's
-- "loading the pack" leg still pins that a load shows no tooltip, and the
-- explicit pkg.SyncOptionsRows() leg pins the build itself.)
--
-- Pins (each must FAIL at a908011):
--   Q1  No tooltip at build time: loading the pack (fresh world) and calling
--       pkg.SyncOptionsRows() leaves the T.Tooltip call count at 0
--       (at a908011 it is 20 — ten slots x up + down).
--   Q2  Hover still tips: each up/down button carries HookScript OnEnter
--       (HookScript, never SetScript — T.Button owns OnEnter/OnLeave for its
--       hover paint) that calls tip(self, title, body) once with the right
--       title; its HookScript OnLeave calls hideTip.
--   Q3  Slot-1 anchor: quick row 1 anchors to whispersRetentionRow
--       (BOTTOMLEFT/BOTTOMRIGHT), not the leftover anchor from the choice
--       rows (at a908011 it is the last choice row). Choice: a STAR anchor on
--       whispersRetentionRow — slot 1 at offset 0 (directly under the
--       retention row), slot N at -(N - 1) * rowPitch, never -N * rowPitch —
--       so the block spans #whispersRows pitches, matching
--       computeContentHeight.
--   Q4  Nil EditBox: with T.EditBox returning nil the per-pass block runs
--       without error, and the HasFocus call sits only inside the
--       type(edit) == "table" guard (never on nil).
--   Q5  The existing quick-reply surface stays green: ten rows, "Quick reply
--       N" labels, the named up/down buttons and EditBoxes, and the commit
--       path through W.SetQuickReplies.
--   Q6  Source guard: no tip( call in Options.lua outside an OnEnter/onEnter
--       function body, a HookScript("OnEnter") callback, the local function
--       tip definition, or a named helper wired as an OnEnter handler (the
--       exact token matcher is stated in the Q6 block). FAILS on a908011
--       (the two eager tip(up, ...) / tip(down, ...) calls at ~1123/~1135)
--       and PASSES at the fixed head.
--
-- Run from the repo root:  lua5.1 tests/whispers_quick_reply_options_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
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

-- ── The client ─────────────────────────────────────────────────────────────
-- tests/support/wowclient.lua models the frame surface Options.lua uses, but
-- its frames have no HookScript — and HookScript is exactly what this fix
-- leans on (the real client has it on every frame). The wrapper adds the real
-- method and keeps each hook in frame.hooks[script]; nothing else is faked.
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "9.9.9" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

-- The client surfaces the Whispers Enable needs (its standalone guard reads the
-- installed-addon list; the engine needs the chat-filter api, the two sound
-- surfaces and one clock) — the same setup whispers_settings_surface uses.
_G.ChatFrameUtil = {
  AddMessageEventFilter = function() end,
  RemoveMessageEventFilter = function() end,
}
_G.GetNumAddOns = function() return 1 end
_G.GetAddOnName = function() return "MightiePack" end
_G.PlaySound = function() end
_G.FlashClientIcon = function() end

local baseCreateFrame = CreateFrame
CreateFrame = function(kind, name, parent, template)
  local f = baseCreateFrame(kind, name, parent, template)
  if type(f) == "table" and f.HookScript == nil then
    f.hooks = f.hooks or {}
    function f:HookScript(n, fn)
      if type(self.hooks) ~= "table" then self.hooks = {} end
      self.hooks[n] = self.hooks[n] or {}
      self.hooks[n][#self.hooks[n] + 1] = fn
    end
  end
  return f
end

-- ── A fresh world ──────────────────────────────────────────────────────────
-- Instrument T.Tooltip / T.HideTooltip right after Theme.lua loads (before
-- Options.lua), so the counters see the FILE-LOAD build itself — an install
-- after the load would miss the hang it is meant to catch.
local function newWorld(opts)
  opts = opts or {}
  MightiePackDB = { modules = {}, seen = { firstRun = true }, bugCount = 0 }
  StatForgeDB = { ui = { scale = 1 }, firstUse = false }
  local pkg = {}
  local counts = { tooltips = {}, hides = 0 }
  -- Named frames are published as globals; clear the quick-reply names so a
  -- second world cannot read the first world's frames (the nil-EditBox world
  -- creates none).
  for slot = 1, 10 do
    rawset(_G, "MightiePackWhispersQuick" .. slot, nil)
    rawset(_G, "MightiePackWhispersQuickUp" .. slot, nil)
    rawset(_G, "MightiePackWhispersQuickDown" .. slot, nil)
  end
  local function loadFile(path)
    if not path:match("%.lua$") then return end
    local chunk, err = loadfile(root .. "/MightiePack/" .. path)
    check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
    if not chunk then return end
    local ok, e = pcall(chunk, "MightiePack", pkg)
    check(ok, "load " .. path .. ": " .. tostring(e))
  end
  local function instrument()
    local T = pkg.Theme
    T.Tooltip = function(owner, title, body)
      counts.tooltips[#counts.tooltips + 1] =
        { owner = owner, title = title, body = body }
    end
    T.HideTooltip = function() counts.hides = counts.hides + 1 end
  end
  local function loadOptions()
    -- The build is lazy now (M-01): loading Options.lua creates no rows, so a
    -- nil-EditBox world must hold T.EditBox nil across the first
    -- pkg.SyncOptionsRows() (Q4 below does) — not merely across the load.
    if opts.editBoxNil then
      local keep = pkg.Theme.EditBox
      pkg.Theme.EditBox = function() return nil end
      loadFile("Options.lua")
      pkg.Theme.EditBox = keep
    else
      loadFile("Options.lua")
    end
  end
  if opts.light then
    -- Just enough of the pack for Options.lua (the nil-EditBox world): the
    -- Whispers engine is not needed to reach the per-pass block.
    for _, path in ipairs({ "Core.lua", "Modules.lua", "Theme.lua", "BugReport.lua" }) do
      loadFile(path)
    end
    instrument()
    loadOptions()
  else
    local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
    local tocText = toc:read("*a")
    toc:close()
    for line in tocText:gmatch("[^\r\n]+") do
      local t = line:gsub("^%s+", ""):gsub("%s+$", "")
      if t ~= "" and not t:match("^##") then
        if t == "Theme.lua" then
          loadFile(t)
          instrument()
        elseif t == "Options.lua" then
          loadOptions()
        else
          loadFile(t)
        end
      end
    end
  end
  check(pcall(pkg.EnableModules), "EnableModules runs")
  return pkg, counts
end

-- ── Q1: no tooltip at build time (the hang) ────────────────────────────────
local pkg, counts = newWorld()
do
  local firstTitle = counts.tooltips[1] and counts.tooltips[1].title or "none"
  check(#counts.tooltips == 0,
    ("Q1: loading the pack must not show a tooltip (T.Tooltip calls=%d, first title=%s)")
      :format(#counts.tooltips, tostring(firstTitle)))
  pkg.SyncOptionsRows()
  check(#counts.tooltips == 0,
    ("Q1: pkg.SyncOptionsRows() must not show a tooltip (T.Tooltip calls=%d)")
      :format(#counts.tooltips))
end

-- ── Q2: hover still tips (HookScript, OnEnter -> tip, OnLeave -> hideTip) ──
do
  local expected = {
    Up = { title = "Move up",
      body = "Move this quick reply one place earlier in the composer menu." },
    Down = { title = "Move down",
      body = "Move this quick reply one place later in the composer menu." },
  }
  for _, which in ipairs({ "Up", "Down" }) do
    for slot = 1, 10 do
      local name = "MightiePackWhispersQuick" .. which .. slot
      local btn = rawget(_G, name)
      check(type(btn) == "table", "Q2: the " .. name .. " button exists")
      if type(btn) == "table" then
        -- T.Button's own hover paint is still the frame's OnEnter/OnLeave
        -- script; the tip rides as a hook, never a SetScript replacement.
        local ownEnter = type(btn.GetScript) == "function" and btn:GetScript("OnEnter")
        local ownLeave = type(btn.GetScript) == "function" and btn:GetScript("OnLeave")
        check(type(ownEnter) == "function" and type(ownLeave) == "function",
          "Q2: " .. name .. " keeps T.Button's own OnEnter/OnLeave hover paint")
        local enterHooks = type(btn.hooks) == "table" and btn.hooks.OnEnter or nil
        local leaveHooks = type(btn.hooks) == "table" and btn.hooks.OnLeave or nil
        check(type(enterHooks) == "table" and #enterHooks >= 1,
          "Q2: " .. name .. " carries a HookScript OnEnter tip")
        check(type(leaveHooks) == "table" and #leaveHooks >= 1,
          "Q2: " .. name .. " carries a HookScript OnLeave hideTip")
        if type(enterHooks) == "table" then
          local before = #counts.tooltips
          for _, fn in ipairs(enterHooks) do fn(btn) end
          check(#counts.tooltips == before + 1,
            "Q2: hovering " .. name .. " calls tip exactly once (got "
              .. tostring(#counts.tooltips - before) .. ")")
          local got = counts.tooltips[#counts.tooltips]
          check(got ~= nil and got.title == expected[which].title
            and got.body == expected[which].body,
            "Q2: " .. name .. " tips '" .. expected[which].title .. "' with its body (got "
              .. tostring(got and got.title) .. ")")
        end
        if type(leaveHooks) == "table" then
          local before = counts.hides
          for _, fn in ipairs(leaveHooks) do fn(btn) end
          check(counts.hides == before + 1,
            "Q2: leaving " .. name .. " calls hideTip exactly once (got "
              .. tostring(counts.hides - before) .. ")")
        end
      end
    end
  end
end

-- ── Q3: slot-1 anchor is whispersRetentionRow (star anchor) ────────────────
do
  local retention = pkg.optionsBoxes and pkg.optionsBoxes.WhispersRetention
  local retBtn = type(retention) == "table" and retention.button or nil
  local retentionRow = type(retBtn) == "table" and retBtn:GetParent() or nil
  check(type(retentionRow) == "table",
    "Q3: precondition — the retention row is the retention dropdown's parent")
  local up1 = rawget(_G, "MightiePackWhispersQuickUp1")
  local row1 = type(up1) == "table" and up1:GetParent() or nil
  check(type(row1) == "table", "Q3: precondition — quick row 1 exists")
  if type(row1) == "table" then
    local point, rel, relPoint, _, y1 = row1:GetPoint(1)
    local point2, rel2, relPoint2 = row1:GetPoint(2)
    check(point == "TOPLEFT" and rel == retentionRow and relPoint == "BOTTOMLEFT",
      "Q3: quick row 1's TOPLEFT anchors to whispersRetentionRow BOTTOMLEFT "
        .. "(got " .. tostring(point) .. " -> " .. tostring(rel and (type(rel.GetName) == "function"
          and rel:GetName() or "unnamed")) .. " " .. tostring(relPoint) .. "; retention row="
        .. tostring(rel and (type(retentionRow.GetName) == "function" and retentionRow:GetName() or "unnamed")
          or "nil") .. ")")
    check(point2 == "TOPRIGHT" and rel2 == retentionRow and relPoint2 == "BOTTOMRIGHT",
      "Q3: quick row 1's TOPRIGHT anchors to whispersRetentionRow BOTTOMRIGHT")
    check(rel == retentionRow,
      "Q3: quick row 1 does not chain off the last choice row")
    -- Slot 1 sits DIRECTLY under the retention row: offset 0, not -rowPitch
    -- (which left an empty 32 px row above the block and made the page short).
    check(y1 == 0,
      "Q3: quick row 1's anchor offset is 0 — directly under the retention row "
        .. "(got y=" .. tostring(y1) .. ")")
  end
  -- Choice stated: a STAR anchor on whispersRetentionRow, slot N at
  -- -(N - 1) * rowPitch (slot 1 -> 0, slot 10 -> -(9 * rowPitch)).
  local pitch = pkg.Theme and pkg.Theme.size and pkg.Theme.size.rowPitch
  check(type(pitch) == "number" and pitch > 0,
    "Q3: precondition — Theme.size.rowPitch is a positive number")
  for slot = 1, 10 do
    local up = rawget(_G, "MightiePackWhispersQuickUp" .. slot)
    local row = type(up) == "table" and up:GetParent() or nil
    if type(row) == "table" then
      local _, rel, relPoint, _, y = row:GetPoint(1)
      local wantY = -((slot - 1) * pitch)
      check(rel == retentionRow and relPoint == "BOTTOMLEFT" and y == wantY,
        ("Q3: quick row %d is a star anchor on whispersRetentionRow at y=-(%d-1)*rowPitch "
          .. "(got y=%s, want %s)"):format(slot, slot, tostring(y), tostring(wantY)))
    else
      check(false, "Q3: quick row " .. slot .. " exists")
    end
  end
  -- Slot 10 (N = 10) must be -(N - 1) * rowPitch, never -N * rowPitch.
  do
    local upLast = rawget(_G, "MightiePackWhispersQuickUp10")
    local rowLast = type(upLast) == "table" and upLast:GetParent() or nil
    local yLast
    if type(rowLast) == "table" then
      local _, _, _, _, yy = rowLast:GetPoint(1)
      yLast = yy
    end
    local wantLast = -(10 - 1) * pitch
    check(type(rowLast) == "table" and yLast == wantLast,
      ("Q3: slot 10's anchor offset is -(N - 1) * rowPitch = %s (got %s)")
        :format(tostring(wantLast), tostring(yLast)))
  end
end

-- ── Q5: the existing quick-reply surface stays green ───────────────────────
do
  local T = pkg.Theme
  for slot = 1, 10 do
    local up = rawget(_G, "MightiePackWhispersQuickUp" .. slot)
    local down = rawget(_G, "MightiePackWhispersQuickDown" .. slot)
    local edit = rawget(_G, "MightiePackWhispersQuick" .. slot)
    check(type(up) == "table" and up:GetName() == "MightiePackWhispersQuickUp" .. slot,
      "Q5: the Move up button keeps its name for slot " .. slot)
    check(type(down) == "table" and down:GetName() == "MightiePackWhispersQuickDown" .. slot,
      "Q5: the Move down button keeps its name for slot " .. slot)
    check(type(edit) == "table" and edit:GetName() == "MightiePackWhispersQuick" .. slot,
      "Q5: slot " .. slot .. " keeps its EditBox")
    if type(up) == "table" and type(down) == "table" then
      local row = up:GetParent()
      check(type(row) == "table" and down:GetParent() == row,
        "Q5: slot " .. slot .. "'s up/down buttons sit on the same row")
      check(up:GetWidth() == 24 and down:GetWidth() == 24,
        "Q5: slot " .. slot .. "'s buttons keep their 24px width")
      if type(row) == "table" then
        local found = false
        for _, kid in ipairs(row.children or {}) do
          if type(kid) == "table" and type(kid.GetText) == "function" then
            local okT, text = pcall(kid.GetText, kid)
            if okT and text == "Quick reply " .. slot then found = true end
          end
        end
        check(found, "Q5: slot " .. slot .. " keeps its 'Quick reply " .. slot .. "' label")
      end
    end
  end
  -- Commit path: Enter in a slot writes through W.SetQuickReplies (trimmed).
  local W = pkg.Whispers
  local edit1 = rawget(_G, "MightiePackWhispersQuick1")
  check(type(W) == "table" and type(edit1) == "table",
    "Q5: precondition — the Whispers engine and slot 1's EditBox exist")
  if type(W) == "table" and type(edit1) == "table" then
    edit1:SetText("  On my way  ")
    local committed = type(edit1.scripts) == "table" and edit1.scripts.OnEnterPressed
    check(type(committed) == "function", "Q5: slot 1 commits on Enter")
    if type(committed) == "function" then committed(edit1) end
    local saved = W.QuickReplies()
    check(type(saved) == "table" and saved[1] == "On my way",
      "Q5: the commit path writes the trimmed line through W.SetQuickReplies (got "
        .. tostring(type(saved) == "table" and saved[1]) .. ")")
  end
end

-- ── Q7 (B4-31 / A10): recessed plate before EditBox + focus edge swap ──────
do
  local T = pkg.Theme
  local rr, rg, rb, ra = T.R("whisperRoseEdge")
  local cr, cg, cb = T.R("cardLine")
  local function sameRGB(c, r, g, b, a)
    if type(c) ~= "table" then return false end
    if a ~= nil and c[4] ~= a then return false end
    return c[1] == r and c[2] == g and c[3] == b
  end
  for slot = 1, 10 do
    local edit = rawget(_G, "MightiePackWhispersQuick" .. slot)
    local row = type(edit) == "table" and edit:GetParent() or nil
    check(type(edit) == "table" and type(row) == "table",
      "Q7: slot " .. slot .. " has edit and parent row")
    if type(edit) == "table" and type(row) == "table" then
      local plate = edit:GetAllPoints()
      local plateIdx, editIdx = nil, nil
      for idx, kid in ipairs(row.children or {}) do
        if kid == edit then editIdx = idx end
        if kid == plate then plateIdx = idx end
      end
      check(type(plate) == "table" and plate ~= row and plate.backdrop ~= nil,
        "Q7: slot " .. slot .. " carries a recessed plate (panelDeep/cardLine)")
      check(plateIdx ~= nil and editIdx ~= nil and plateIdx < editIdx,
        ("Q7: slot %d creates plate before EditBox so text/caret sit on top (plate=%s, edit=%s)")
          :format(slot, tostring(plateIdx), tostring(editIdx)))
      if type(plate) == "table" then
        check(plate ~= row,
          "Q7: slot " .. slot .. " anchors EditBox to its plate via SetAllPoints")
        local gained = type(edit.scripts) == "table" and edit.scripts.OnEditFocusGained
        local lost = type(edit.scripts) == "table" and edit.scripts.OnEditFocusLost
        check(type(gained) == "function" and type(lost) == "function",
          "Q7: slot " .. slot .. " hooks OnEditFocusGained and OnEditFocusLost")
        if type(gained) == "function" then gained(edit) end
        check(sameRGB(plate.backdropBorderColor, rr, rg, rb, ra),
          "Q7: slot " .. slot .. " paints plate edge whisperRoseEdge on focus")
        if type(lost) == "function" then lost(edit) end
        check(sameRGB(plate.backdropBorderColor, cr, cg, cb, 1),
          "Q7: slot " .. slot .. " restores plate edge cardLine on blur")
      end
    end
  end
end

-- ── Q4: nil EditBox is a clean no-op, HasFocus only on a table ─────────────
do
  local pkg2, counts2 = newWorld({ light = true, editBoxNil = true })
  -- The first build happens at the sync, not at load (M-01): keep T.EditBox
  -- nil across it, which is what the nil-EditBox case is about.
  local keepEditBox = pkg2.Theme.EditBox
  pkg2.Theme.EditBox = function() return nil end
  local okSync, errSync = pcall(pkg2.SyncOptionsRows)
  pkg2.Theme.EditBox = keepEditBox
  check(okSync, "Q4: pkg.SyncOptionsRows() with T.EditBox returning nil runs without error: "
    .. tostring(errSync))
  check(#counts2.tooltips == 0,
    "Q4: the nil-EditBox build tips nothing (got " .. #counts2.tooltips .. ")")
  check(not rawget(_G, "MightiePackWhispersQuick1"),
    "Q4: precondition — no slot EditBox was built in the nil-EditBox world")

  -- The per-pass block must READ HasFocus only inside the type(edit) guard:
  -- the old shape called it first and tested the edit second.
  local text = readFile(root .. "/MightiePack/Options.lua") or ""
  -- Anchor on the per-pass block (after the row placement), not the first
  -- `local edit = whispersQuickEdits[slot]`, which is commitQuickReplies.
  local rowAt = text:find("local row = whispersQuickRows[slot]", 1, true)
  local startAt = rowAt and text:find("local edit = whispersQuickEdits[slot]", rowAt, true)
  local stopAt = startAt and text:find('if type(whispersHeading) == "table" then', startAt, true)
  local block = (startAt and stopAt) and text:sub(startAt, stopAt - 1) or ""
  check(startAt ~= nil and stopAt ~= nil, "Q4: the per-pass block is locatable in Options.lua")
  local hasFocusAt = block:find('"HasFocus"', 1, true)
  local guardAt = block:find('type(edit) == "table"', 1, true)
  check(hasFocusAt ~= nil, "Q4: the per-pass block reads HasFocus")
  check(hasFocusAt ~= nil and guardAt ~= nil and guardAt < hasFocusAt,
    "Q4: HasFocus is read only after the type(edit) == \"table\" guard "
      .. "(guard@" .. tostring(guardAt) .. ", HasFocus@" .. tostring(hasFocusAt) .. ")")
end

-- ── Q6: source guard — no tip( outside an OnEnter handler ──────────────────
-- Reads MightiePack/Options.lua from disk (source text, never runtime) and
-- tokenizes it, then walks the token stream with a block stack. The exact
-- matcher, so the rule is auditable:
--
--   TOKENIZER: `--` to end of line is dropped; `'...'` / `"..."` become
--   string tokens (so a word inside a tooltip title is never read as code);
--   identifiers, numbers and single punctuation chars are tokens; whitespace
--   is skipped. Every token carries its 1-based line number.
--
--   BLOCK STACK: `function` / `then` / `do` push, `end` pops; `elseif` pops
--   its own `then` (so an if/elseif chain is one block); `repeat`/`until`
--   likewise. A keyword used after `.` or `:` is a field name, not a keyword.
--
--   EVERY `tip (` CALL: a word token `tip` followed by `(` and NOT preceded
--   by the word `function` (that is the `local function tip` definition).
--   `T.Tooltip(` / `T.HideTooltip(` can never match: those are word tokens
--   `Tooltip` / `HideTooltip`, not `tip`.
--
--   ENCLOSING CONTEXT: the innermost open `function` block. The call is
--   ALLOWED only when that function is one of:
--     (a) the `local function tip` definition itself;
--     (b) an anonymous `onEnter = function ... end` callback;
--     (c) an anonymous function passed to a HookScript call whose argument
--         list names both `HookScript` and the string `"OnEnter"`;
--     (d) a named `local function <name>` whose name is wired as an OnEnter
--         handler elsewhere in the file (`onEnter = <name>` or
--         `"OnEnter", <name>`) — the gearForTip / autoTip /
--         whispersRetentionTip / offSpecTip / proofTip pattern.
--   Anything else is a FAIL and prints the line and enclosing function.
--
-- On a908011 this finds 2 hits: the eager tip(up, ...) / tip(down, ...)
-- inside buildWhispersSection (~1123 / ~1135). At the fixed head it finds 0.
-- (Q1 above is the runtime twin: an eager tip that slips past this static
-- scan still trips the T.Tooltip call counter at file load.)
do
  local KEYWORDS = {
    ["and"] = true, ["break"] = true, ["do"] = true, ["else"] = true,
    ["elseif"] = true, ["end"] = true, ["false"] = true, ["for"] = true,
    ["function"] = true, ["if"] = true, ["in"] = true, ["local"] = true,
    ["nil"] = true, ["not"] = true, ["or"] = true, ["repeat"] = true,
    ["return"] = true, ["then"] = true, ["true"] = true, ["until"] = true,
    ["while"] = true,
  }

  local function tokenizeLua(text)
    local toks = {}
    local i, n, line = 1, #text, 1
    while i <= n do
      local c = text:sub(i, i)
      if c == "\n" then
        line = line + 1
        i = i + 1
      elseif c == " " or c == "\t" or c == "\r" then
        i = i + 1
      elseif c == "-" and text:sub(i, i + 1) == "--" then
        local nl = text:find("\n", i, true)
        i = nl or (n + 1)
      elseif c == '"' or c == "'" then
        local q = c
        local j = i + 1
        local buf = {}
        local sline = line
        while j <= n do
          local d = text:sub(j, j)
          if d == "\\" then
            buf[#buf + 1] = text:sub(j + 1, j + 1)
            j = j + 2
          elseif d == q then
            j = j + 1
            break
          else
            if d == "\n" then line = line + 1 end
            buf[#buf + 1] = d
            j = j + 1
          end
        end
        toks[#toks + 1] = { kind = "string", text = table.concat(buf), line = sline }
        i = j
      elseif c:match("[%a_]") then
        local s = text:match("^[%a_][%w_]*", i)
        toks[#toks + 1] = { kind = "word", text = s, line = line }
        i = i + #s
      elseif c:match("%d") then
        local s = text:match("^%d+%.?%d*", i)
        toks[#toks + 1] = { kind = "number", text = s, line = line }
        i = i + #s
      else
        toks[#toks + 1] = { kind = "sym", text = c, line = line }
        i = i + 1
      end
    end
    return toks
  end

  -- The enclosing function of the `function` token at toks[fi]: returns the
  -- allow-reason (nil if not an OnEnter handler) and a display name.
  local function classifyFunction(toks, fi, wired)
    local prev = toks[fi - 1]
    local nextTok = toks[fi + 1]
    if nextTok and nextTok.kind == "word" and nextTok.text ~= "function"
      and toks[fi + 2] and toks[fi + 2].kind == "sym" and toks[fi + 2].text == "(" then
      local name = nextTok.text
      if name == "tip" then return "tip-definition", name end
      if wired[name] then return "onEnter-handler:" .. name, name end
      return nil, name
    end
    if prev and prev.kind == "sym" and prev.text == "="
      and toks[fi - 2] and toks[fi - 2].kind == "word" and toks[fi - 2].text == "onEnter" then
      return "onEnter-callback", "<onEnter callback>"
    end
    -- Anonymous function passed to HookScript(..., "OnEnter", function ...):
    -- walk back to its call's opening `(` at paren depth 0 and read the
    -- argument list for HookScript + the string "OnEnter".
    local depth = 0
    local j = fi - 1
    local sawOnEnter, sawHookScript = false, false
    while j >= 1 do
      local tk = toks[j]
      if tk.kind == "sym" and tk.text == ")" then
        depth = depth + 1
      elseif tk.kind == "sym" and tk.text == "(" then
        if depth == 0 then
          local before = toks[j - 1]
          if before and before.kind == "word" and before.text == "HookScript" then
            sawHookScript = true
          end
          break
        end
        depth = depth - 1
      elseif depth == 0 then
        if tk.kind == "string" and tk.text == "OnEnter" then sawOnEnter = true end
        if (tk.kind == "string" or tk.kind == "word") and tk.text == "HookScript" then
          sawHookScript = true
        end
      end
      j = j - 1
    end
    if sawOnEnter and sawHookScript then return "HookScript-OnEnter", "<hook callback>" end
    return nil, "<anonymous>"
  end

  local text = readFile(root .. "/MightiePack/Options.lua") or ""
  check(text ~= "", "Q6: precondition — Options.lua is readable from disk")
  local toks = tokenizeLua(text)
  check(#toks > 0, "Q6: precondition — Options.lua tokenizes to a non-empty stream")

  -- Names wired as OnEnter handlers: `onEnter = <name>` or `"OnEnter", <name>`.
  local wired = {}
  for k = 1, #toks - 2 do
    local a, b = toks[k], toks[k + 2]
    if a.kind == "word" and a.text == "onEnter"
      and toks[k + 1].kind == "sym" and toks[k + 1].text == "="
      and b.kind == "word" and not KEYWORDS[b.text] then
      wired[b.text] = true
    elseif a.kind == "string" and a.text == "OnEnter"
      and toks[k + 1].kind == "sym" and toks[k + 1].text == ","
      and b.kind == "word" and not KEYWORDS[b.text] then
      wired[b.text] = true
    end
  end

  local stack = {}
  local function enclosingFunction()
    for k = #stack, 1, -1 do
      if stack[k].kind == "function" then return stack[k] end
    end
    return nil
  end

  local hits, total = {}, 0
  for k = 1, #toks do
    local tk = toks[k]
    local prev = toks[k - 1]
    if tk.kind == "word" then
      local field = prev and prev.kind == "sym" and (prev.text == "." or prev.text == ":")
      if not field then
        if tk.text == "function" then
          local reason, name = classifyFunction(toks, k, wired)
          stack[#stack + 1] = { kind = "function", reason = reason, name = name }
        elseif tk.text == "then" then
          stack[#stack + 1] = { kind = "then" }
        elseif tk.text == "elseif" then
          if #stack > 0 and stack[#stack].kind == "then" then stack[#stack] = nil end
        elseif tk.text == "do" then
          stack[#stack + 1] = { kind = "do" }
        elseif tk.text == "end" then
          if #stack > 0 then stack[#stack] = nil end
        elseif tk.text == "repeat" then
          stack[#stack + 1] = { kind = "repeat" }
        elseif tk.text == "until" then
          if #stack > 0 then stack[#stack] = nil end
        elseif tk.text == "tip" then
          local nxt = toks[k + 1]
          local isDef = prev and prev.kind == "word" and prev.text == "function"
          if not isDef and nxt and nxt.kind == "sym" and nxt.text == "(" then
            total = total + 1
            local fn = enclosingFunction()
            if not (fn and fn.reason ~= nil) then
              hits[#hits + 1] = { line = tk.line, where = fn and (fn.name or "<anonymous>") or "<file scope>" }
            end
          end
        end
      end
    end
  end

  local detail = ""
  if #hits > 0 then
    local parts = {}
    for _, h in ipairs(hits) do
      parts[#parts + 1] = ("line %d in %s"):format(h.line, tostring(h.where))
    end
    detail = " — " .. table.concat(parts, "; ")
  end
  check(#hits == 0,
    ("Q6: no tip( call outside an OnEnter handler in Options.lua (%d forbidden of %d tip( calls%s)")
      :format(#hits, total, detail))
  check(total >= 15,
    ("Q6: precondition — the scan saw the tip( surface (calls=%d, expected >= 15)"):format(total))
end

if failed == 0 then
  print(("whispers_quick_reply_options_spec: ok (%d checks)"):format(checks))
else
  print(("whispers_quick_reply_options_spec: %d failure(s) of %d checks"):format(failed, checks))
  os.exit(1)
end
