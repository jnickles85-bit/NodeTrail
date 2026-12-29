-- whispers_quick_reply_options_spec.lua — the Whispers quick-reply rows on
-- the Pack Settings page: the #473 loading-screen hang fix.
--
-- The defect (bisected in-client, fix-tips-473 logs): buildWhispersSection
-- runs at FILE LOAD (Options.lua's trailing pkg.SyncOptionsRows()), and the
-- quick-reply block called tip(up, …) / tip(down, …) right after each of the
-- 20 buttons was created. tip() -> T.Tooltip -> GameTooltip:SetOwner + Show:
-- an EAGER tooltip show, 20 times during load. That single change froze the
-- client. Every other tip() in Options.lua sits inside an OnEnter.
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
--       whispersRetentionRow, y = -(slot * rowPitch) per slot.
--   Q4  Nil EditBox: with T.EditBox returning nil the per-pass block runs
--       without error, and the HasFocus call sits only inside the
--       type(edit) == "table" guard (never on nil).
--   Q5  The existing quick-reply surface stays green: ten rows, "Quick reply
--       N" labels, the named up/down buttons and EditBoxes, and the commit
--       path through W.SetQuickReplies.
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
    local point, rel, relPoint = row1:GetPoint(1)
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
  end
  -- Choice stated: a STAR anchor on whispersRetentionRow, y = -(slot * rowPitch).
  local pitch = pkg.Theme and pkg.Theme.size and pkg.Theme.size.rowPitch
  for slot = 1, 10 do
    local up = rawget(_G, "MightiePackWhispersQuickUp" .. slot)
    local row = type(up) == "table" and up:GetParent() or nil
    if type(row) == "table" then
      local _, rel, relPoint, _, y = row:GetPoint(1)
      check(rel == retentionRow and relPoint == "BOTTOMLEFT"
        and y == -(slot * pitch),
        ("Q3: quick row %d is a star anchor on whispersRetentionRow at y=-(%d*rowPitch) "
          .. "(got y=%s)"):format(slot, slot, tostring(y)))
    else
      check(false, "Q3: quick row " .. slot .. " exists")
    end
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

-- ── Q4: nil EditBox is a clean no-op, HasFocus only on a table ─────────────
do
  local pkg2, counts2 = newWorld({ light = true, editBoxNil = true })
  local okSync, errSync = pcall(pkg2.SyncOptionsRows)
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

if failed == 0 then
  print(("whispers_quick_reply_options_spec: ok (%d checks)"):format(checks))
else
  print(("whispers_quick_reply_options_spec: %d failure(s) of %d checks"):format(failed, checks))
  os.exit(1)
end
