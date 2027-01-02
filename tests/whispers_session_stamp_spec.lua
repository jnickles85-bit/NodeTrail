-- whispers_session_stamp_spec.lua — P1: Whispers never enabled in the client.
--
-- Root cause (live, main 004f6cf): MightiePack.Whispers loads as a table and
-- W.Enable as a function, but EnableModules' pcall on it returned
--   false, "Modules/Whispers/Core.lua:1091: attempt to index a nil value"
-- because BuildRuntime built rt.sessionStamp with a bare os.time(), and the WoW
-- client has no `os` table. ApplyCaps carried the same reach at :396
-- (`rt.now() or os.time()`). Every Whispers spec injected opts.sessionStamp and
-- the headless harness has `os`, so nothing caught it.
--
-- Pins:
--   S1  W.Enable with _G.os = nil, NO opts.sessionStamp, and the small
--       synthetic SavedVariables fixtures
--       (tests/fixtures/whispers-sv-account-fixture.lua +
--       whispers-sv-char-fixture.lua — fictional data only) returns
--       true and publishes W.runtime. FAILS on 004f6cf with
--       "Core.lua:1091: attempt to index a nil value".
--   S2  opts.sessionStamp is still the test seam (wins verbatim).
--   S3  the stamp is minted from the runtime clock: with _G.time stubbed the
--       stamp's seconds are the time() value, with _G.os = nil throughout.
--   S4  W.ApplyCaps with _G.os = nil and rt.now() answering nil does not raise
--       (the old `rt.now() or os.time()` fallback at :396).
--   S5  pack-wide guard pin: no bare os.<field> reach in any Lua file the TOC
--       lists (MightiePack/**/*.lua — the TOC carries all 99 of them). The
--       matcher is stated in the S5 block. FAILS on 004f6cf (Core.lua:1091 and
--       :396 plus the five TownList_Engine `or os.time()` fallbacks); passes
--       at head.
--
-- Run from the repo root:  lua5.1 tests/whispers_session_stamp_spec.lua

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
  if not f then
    return nil
  end
  local content = f:read("*a")
  f:close()
  return content
end

local function loadChunk(path)
  local chunk, err = loadfile(path)
  if not chunk then
    return nil, err
  end
  local ok, runErr = pcall(chunk)
  if not ok then
    return nil, runErr
  end
  return true
end

local H = dofile(root .. "/tests/support/whispers.lua")

-- ── The stub client (the same minimum whispers_enable_spec starts Enable on) ─
local createdFrames = {}
_G.CreateFrame = function(kind)
  local frame = { kind = kind, events = {}, scripts = {} }
  function frame.RegisterEvent(self, eventName)
    self.events[eventName] = true
  end
  function frame.UnregisterEvent(self, eventName)
    self.events[eventName] = nil
  end
  function frame.SetScript(self, scriptName, fn)
    self.scripts[scriptName] = fn
  end
  createdFrames[#createdFrames + 1] = frame
  return frame
end
_G.InCombatLockdown = function() return false end
_G.GetRealmName = function() return "Testrealm" end
_G.UnitName = function() return "Mightie" end
_G.UnitClass = function() return "Paladin", "PALADIN" end
_G.UnitGUID = function() return "Player-1-1" end
_G.BNGetInfo = function() return 14 end
_G.time = function() return 1798570000 end
_G.SlashCmdList = {}
_G.SLASH_MPW1 = nil
_G.SLASH_WM1 = nil
_G.ChatFrameUtil = {
  AddMessageEventFilter = function() end,
  RemoveMessageEventFilter = function() end,
}

local function installAddons(names)
  _G.C_AddOns = {
    GetNumAddOns = function() return #names end,
    GetAddOnName = function(index) return names[index] end,
  }
end

-- ── S1: the real SavedVariables, no `os` table, no injected stamp ──────────
installAddons({ "MightiePack", "BugSack" })
_G.MightiePackDB = nil
_G.MightiePackWhisperDB = nil
_G.MightiePackWhisperCharDB = nil
local okAccount, accountErr = loadChunk(root .. "/tests/fixtures/whispers-sv-account-fixture.lua")
local okChar, charErr = loadChunk(root .. "/tests/fixtures/whispers-sv-char-fixture.lua")
check(okAccount, "S1: precondition — the synthetic account SV fixture loads: " .. tostring(accountErr))
check(okChar, "S1: precondition — the synthetic character SV fixture loads: " .. tostring(charErr))
check(type(_G.MightiePackWhisperDB) == "table"
  and type(_G.MightiePackWhisperDB.conversations) == "table"
  and type(_G.MightiePackWhisperDB.threads) == "table"
  and type(_G.MightiePackWhisperDB.settings) == "table",
  "S1: precondition — MightiePackWhisperDB is the synthetic account store")
check(type(_G.MightiePackWhisperCharDB) == "table"
  and type(_G.MightiePackWhisperCharDB.window) == "table",
  "S1: precondition — MightiePackWhisperCharDB is the synthetic character store")

local _, W = H.Load(root)
local def = {}
local savedOs = _G.os
_G.os = nil
local okEnable, enableResult = pcall(W.Enable, def)
_G.os = savedOs
check(okEnable and enableResult == true,
  "S1: W.Enable returns true with _G.os = nil, no opts.sessionStamp and the synthetic SV fixtures "
    .. "(got ok=" .. tostring(okEnable) .. ", result=" .. tostring(enableResult) .. ")")
local rt = W.runtime
check(rt ~= nil, "S1: W.runtime is published by Enable (it is nil after a failed Enable)")
check(rt ~= nil and def.inert == nil, "S1: def.inert is cleared on the successful Enable")
check(rt ~= nil and type(rt.sessionStamp) == "string" and rt.sessionStamp:match("^%d+%-%d+$") ~= nil,
  "S1: rt.sessionStamp is minted as '<seconds>-<random>' from the clock, got "
    .. tostring(rt and rt.sessionStamp))
check(rt ~= nil and type(rt.sessionStamp) == "string" and rt.sessionStamp:sub(1, 10) == "1798570000",
  "S1: the stamp's seconds come from _G.time() (the runtime clock), got "
    .. tostring(rt and rt.sessionStamp))
check(rt ~= nil and _G.SlashCmdList.MPW ~= nil and _G.SLASH_MPW1 == "/mpw",
  "S1: Enable ran to the end (/mpw registered)")

-- ── S2: opts.sessionStamp is still the test seam ────────────────────────────
do
  local _, WSeam = H.Load(root)
  local seamRT = WSeam.BuildRuntime({
    accountState = { schemaVersion = 1, conversations = {}, threads = {}, settings = {} },
    characterState = { window = {} },
    sessionStamp = "seam-stamp-1",
    now = function() return 1234 end,
  })
  check(seamRT ~= nil and seamRT.sessionStamp == "seam-stamp-1",
    "S2: opts.sessionStamp wins verbatim over the clock")
end

-- ── S3: BuildRuntime mints from the runtime clock with _G.os = nil ──────────
do
  local _, WClock = H.Load(root)
  local saved = _G.os
  _G.os = nil
  local okBuild, built = pcall(WClock.BuildRuntime, {
    accountState = { schemaVersion = 1, conversations = {}, threads = {}, settings = {} },
    characterState = { window = {} },
  })
  _G.os = saved
  check(okBuild and built ~= nil and type(built.sessionStamp) == "string"
    and built.sessionStamp:match("^1798570000%-%d+$") ~= nil,
    "S3: BuildRuntime with no os table mints the stamp from _G.time() (got "
      .. tostring(okBuild and built and built.sessionStamp or built) .. ")")
end

-- ── S4: ApplyCaps with no os table and a nil-answering rt.now ───────────────
do
  local _, WCaps = H.Load(root)
  local capsRT = {
    accountState = { schemaVersion = 1, conversations = {}, threads = {}, settings = {} },
    characterState = { window = {} },
    store = { config = {} },
    now = function() return nil end,
  }
  local saved = _G.os
  _G.os = nil
  local okCaps, capsResult = pcall(WCaps.ApplyCaps, capsRT)
  _G.os = saved
  check(okCaps and capsResult == true,
    "S4: ApplyCaps with _G.os = nil and rt.now() answering nil does not raise "
      .. "(got ok=" .. tostring(okCaps) .. ", result=" .. tostring(capsResult) .. ")")
end

-- ── S5: pack-wide guard pin — no bare os.<field> reach outside a guard ──────
-- Reads every Lua file the TOC lists (MightiePack/MightiePack.toc carries all
-- 99 MightiePack/**/*.lua files at this head — git ls-files agrees) from disk
-- and tokenizes it, then walks the token stream with a block stack. The exact
-- matcher, so the rule is auditable:
--
--   TOKENIZER: as the Q6 pin in whispers_quick_reply_options_spec.lua — `--`
--   to end of line is dropped (block comments `--[[` are dropped the same
--   way, line by line); `'...'` / `"..."` become string tokens; identifiers,
--   numbers and single punctuation chars are tokens; every token carries its
--   1-based line number. So a word inside a comment or a string is never read
--   as code (ChestAdvisor.lua's `os.path.exists()` comment, Adapter's
--   `os.time in` comment and the `defaults to os.time()` doc lines do not
--   count).
--
--   HIT: a word token `os` (NOT preceded by `.` or `:`, so a field named `os`
--   is never a hit) followed by `.` and a word field name (os.time,
--   os.BuildSpec). A lone `type(os)` has no `.` after `os`, so the guard
--   expression itself is never a hit. A function that declares `local os`
--   (AuctionUpgrades/Core.lua cloneEvalSpec binds `local os = pkg.OffSpec`, a
--   shadowing local — not the os library) is skipped: inside it `os` is that
--   local, not the global.
--
--   BLOCK STACK: `function` / `then` / `do` push, `end` pops; `elseif` pops
--   its own `then` and starts a fresh condition; `else` clears the enclosing
--   then-block's guard (the else branch is NOT guarded); `repeat`/`until`
--   likewise.
--
--   A HIT IS GUARDED when:
--     (a) it sits in an `if`/`elseif` condition that has already stated the
--         guard — the condition tokens `type ( os )` followed by `==` and
--         `"table"`, or `rawget ( _G , "os" )`;
--     (b) it sits inside a `then`/`elseif` block whose condition stated the
--         same guard (AuctionUpgrades: `if type(os) == "table" ... then
--         pcall(os.BuildSpec, ...)`); or
--     (c) it is the clock fallback of a function that tries the client clock
--         first — within the innermost enclosing `function`, BEFORE the hit,
--         the function (i) mentions the client clock (a word `time` or a
--         string `"time"`, as in `_G.time`, `type(time)`, `callApi("time")`)
--         and (ii) contains a `return` inside a `then` block of that same
--         function (an early return taken when the clock IS there). Then the
--         os reach is only ever reached when the client clock is absent
--         (headless Lua): OnTheGrind.now, TownList Adapter.Now, Whispers
--         Retention.resolveNow, Whispers Core.defaultNow, TownList_Engine
--         clockNow.
--   Anything else is a violation and FAILS, printing file:line and the code.
--
-- On 004f6cf this finds 7 violations: MightiePack/Modules/Whispers/Core.lua
-- :396 and :1091, plus five bare `or os.time()` fallbacks in
-- Modules/TownList/TownList_Engine.lua (:363, :567, :589, :653, :831). At the
-- fixed head it finds 0 across the same files.
do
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
        -- A line comment, and the line-by-line form of a block comment.
        local nl = text:find("\n", i, true)
        if text:sub(i, i + 3) == "--[[" then
          local close = text:find("]]", i + 4, true)
          if close then
            local seg = text:sub(i, close + 1)
            for _ in seg:gmatch("\n") do line = line + 1 end
            i = close + 2
          else
            i = n + 1
          end
        else
          i = nl or (n + 1)
        end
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

  local function tokIs(t, kind, text)
    return t ~= nil and t.kind == kind and t.text == text
  end

  -- A condition (tokens [from, to)) states an os guard when it holds
  -- `type ( os ) == "table"` or `rawget ( _G , "os" )`.
  local function conditionGuardsOs(toks, from, to)
    for k = from, to - 1 do
      local tk = toks[k]
      if tokIs(tk, "word", "type") and tokIs(toks[k + 1], "sym", "(")
        and tokIs(toks[k + 2], "word", "os") and tokIs(toks[k + 3], "sym", ")") then
        for j = k + 4, math.min(to - 1, k + 8) do
          if tokIs(toks[j], "sym", "==") then
            local v = toks[j + 1]
            if v ~= nil and (v.kind == "string" or v.kind == "word") and v.text == "table" then
              return true
            end
            break
          end
        end
      elseif tokIs(tk, "word", "rawget") and tokIs(toks[k + 1], "sym", "(")
        and tokIs(toks[k + 2], "word", "_G") and tokIs(toks[k + 3], "sym", ",")
        and tokIs(toks[k + 4], "string", "os") and tokIs(toks[k + 5], "sym", ")") then
        return true
      end
    end
    return false
  end

  local function scanFile(rel, text)
    local toks = tokenizeLua(text)
    local stack = {}
    local pendingCond = nil -- { start = k, guarded = bool } while reading an if/elseif condition
    local hits, violations = 0, 0
    local out = {}
    local function innermostFunction()
      for k = #stack, 1, -1 do
        if stack[k].kind == "function" then return stack[k] end
      end
      return nil
    end
    for k = 1, #toks do
      local tk = toks[k]
      local prev = toks[k - 1]
      local field = prev ~= nil and prev.kind == "sym" and (prev.text == "." or prev.text == ":")
      if tk.kind == "word" and tk.text == "if" then
        pendingCond = { start = k + 1, guarded = false }
      elseif tk.kind == "word" and tk.text == "elseif" and not field then
        if #stack > 0 and stack[#stack].kind == "then" then stack[#stack] = nil end
        pendingCond = { start = k + 1, guarded = false }
      elseif tk.kind == "word" and tk.text == "then" and not field then
        local guarded = pendingCond ~= nil
          and (pendingCond.guarded or conditionGuardsOs(toks, pendingCond.start, k))
        stack[#stack + 1] = { kind = "then", osGuard = guarded }
        pendingCond = nil
      elseif tk.kind == "word" and tk.text == "else" and not field then
        if #stack > 0 and stack[#stack].kind == "then" then stack[#stack].osGuard = false end
      elseif tk.kind == "word" and tk.text == "function" then
        stack[#stack + 1] = { kind = "function", sawClock = false, sawEarlyReturn = false, osShadowed = false }
      elseif tk.kind == "word" and tk.text == "local" and tokIs(toks[k + 1], "word", "os") then
        local fn = innermostFunction()
        if fn ~= nil then fn.osShadowed = true end
      elseif tk.kind == "word" and tk.text == "do" and not field then
        stack[#stack + 1] = { kind = "do" }
      elseif tk.kind == "word" and tk.text == "end" then
        if #stack > 0 then stack[#stack] = nil end
      elseif tk.kind == "word" and tk.text == "repeat" then
        stack[#stack + 1] = { kind = "repeat" }
      elseif tk.kind == "word" and tk.text == "until" then
        if #stack > 0 then stack[#stack] = nil end
      elseif tk.kind == "word" and tk.text == "return" then
        -- An early return from a `then` block of the innermost function.
        local fn = innermostFunction()
        local thenInside = false
        for j = #stack, 1, -1 do
          if stack[j].kind == "function" then break end
          if stack[j].kind == "then" then thenInside = true break end
        end
        if fn ~= nil and thenInside then fn.sawEarlyReturn = true end
      elseif tk.kind == "word" and tk.text == "time" then
        -- `time` as a bare word or as `_G.time` (a field — still the clock).
        local fn = innermostFunction()
        if fn ~= nil then fn.sawClock = true end
      elseif tk.kind == "string" and tk.text == "time" then
        local fn = innermostFunction()
        if fn ~= nil then fn.sawClock = true end
      end

      if tk.kind == "word" and tk.text == "os" and not field then
        local dot, fld = toks[k + 1], toks[k + 2]
        local fn = innermostFunction()
        if not (fn ~= nil and fn.osShadowed)
          and tokIs(dot, "sym", ".") and fld ~= nil and fld.kind == "word" then
          hits = hits + 1
          local inCondGuard = pendingCond ~= nil
            and (pendingCond.guarded or conditionGuardsOs(toks, pendingCond.start, k))
          local inThenGuard = false
          for j = #stack, 1, -1 do
            if stack[j].kind == "then" and stack[j].osGuard then inThenGuard = true break end
          end
          local clockFallback = fn ~= nil and fn.sawClock and fn.sawEarlyReturn
          if not (inCondGuard or inThenGuard or clockFallback) then
            violations = violations + 1
            out[#out + 1] = ("%s:%d os.%s"):format(rel, tk.line, fld.text)
          end
        end
      end
      -- A guard clause stated earlier in the same condition guards the rest of it.
      if pendingCond ~= nil and not pendingCond.guarded and pendingCond.start <= k then
        if conditionGuardsOs(toks, pendingCond.start, k + 1) then
          pendingCond.guarded = true
        end
      end
    end
    return hits, violations, out
  end

  local toc = readFile(root .. "/MightiePack/MightiePack.toc") or ""
  local files = {}
  for line in toc:gmatch("[^\r\n]+") do
    local trimmed = line:match("^%s*(.-)%s*$")
    if trimmed ~= "" and not trimmed:match("^#") and trimmed:match("%.lua$") then
      files[#files + 1] = "MightiePack/" .. trimmed
    end
  end
  check(#files >= 99,
    "S5: precondition — the TOC lists the whole pack (>= 99 Lua files, saw " .. #files .. ")")
  local totalHits, allViolations, filesRead = 0, {}, 0
  for _, rel in ipairs(files) do
    local text = readFile(root .. "/" .. rel)
    check(text ~= nil, "S5: precondition — TOC file is readable: " .. rel)
    if text ~= nil then
      filesRead = filesRead + 1
      local hits, violations, out = scanFile(rel, text)
      totalHits = totalHits + hits
      if violations > 0 then
        for _, entry in ipairs(out) do allViolations[#allViolations + 1] = entry end
      end
    end
  end
  check(totalHits >= 3,
    "S5: precondition — the scan saw the os. surface (hits=" .. totalHits
      .. ", expected >= 3 across " .. filesRead .. " files)")
  local detail = ""
  if #allViolations > 0 then
    detail = " — " .. table.concat(allViolations, "; ")
  end
  check(#allViolations == 0,
    ("S5: no bare os. reach in any MightiePack Lua file outside a guarded fallback "
      .. "(%d bare of %d os. reaches%s)"):format(#allViolations, totalHits, detail))
  -- IMP-01: the six duplicated clock helpers must delegate to the one
  -- pkg.ClockNow (defined in Core.lua) before any os.time reach of their own;
  -- a local os.time fallback is kept only behind that delegation.
  local function firstTokenPos(toks, first, second)
    for k, t in ipairs(toks) do
      if t.kind == "word" and t.text == first
        and tokIs(toks[k + 1], "sym", ".") and tokIs(toks[k + 2], "word", second) then
        return k
      end
    end
    return nil
  end
  local coreText = readFile(root .. "/MightiePack/Core.lua") or ""
  check(coreText:find("function pkg.ClockNow", 1, true) ~= nil,
    "S5 (IMP-01): MightiePack/Core.lua defines the one shared pkg.ClockNow")
  for _, rel in ipairs({
    "MightiePack/Modules/OnTheGrind/Core.lua",
    "MightiePack/Modules/TownList/TownList_Adapter.lua",
    "MightiePack/Modules/TownList/TownList_Engine.lua",
    "MightiePack/Modules/Whispers/Core.lua",
    "MightiePack/Modules/Whispers/Moderation.lua",
    "MightiePack/Modules/Whispers/Retention.lua",
  }) do
    local toks = tokenizeLua(readFile(root .. "/" .. rel) or "")
    local clockPos = firstTokenPos(toks, "pkg", "ClockNow")
    local osPos = firstTokenPos(toks, "os", "time")
    check(clockPos ~= nil and (osPos == nil or clockPos < osPos),
      "S5 (IMP-01): " .. rel
        .. " delegates to pkg.ClockNow before any os.time reach of its own")
  end
end

-- ── S6 (B4-30 / A9): pkg.ClockNow() never throws or returns nil without os ─
do
  local corePkg = {}
  local chunk, err = loadfile(root .. "/MightiePack/Core.lua")
  check(chunk ~= nil, "S6: load Core.lua: " .. tostring(err))
  if chunk then
    local okLoad, loadErr = pcall(chunk, "MightiePack", corePkg)
    check(okLoad, "S6: run Core.lua: " .. tostring(loadErr))
  end
  local savedTime, savedOs = rawget(_G, "time"), rawget(_G, "os")
  rawset(_G, "time", nil)
  rawset(_G, "os", nil)
  local okNil, valNil = pcall(corePkg.ClockNow)
  rawset(_G, "os", { time = function() error("clock boom") end })
  local okErr, valErr = pcall(corePkg.ClockNow)
  rawset(_G, "os", { time = function() return "not-a-number" end })
  local okStr, valStr = pcall(corePkg.ClockNow)
  rawset(_G, "time", savedTime)
  rawset(_G, "os", savedOs)
  check(okNil and valNil == 0,
    "S6: pkg.ClockNow() with nil time and nil os returns 0 (got " .. tostring(valNil) .. ")")
  check(okErr and valErr == 0,
    "S6: pkg.ClockNow() with throwing os.time returns 0 (got " .. tostring(valErr) .. ")")
  check(okStr and valStr == 0,
    "S6: pkg.ClockNow() with non-number os.time returns 0 (got " .. tostring(valStr) .. ")")
end

_G.ChatFrameUtil = nil

if failed == 0 then
  print(("whispers_session_stamp_spec: ok (%d checks)"):format(checks))
else
  print(("whispers_session_stamp_spec: %d failure(s) of %d checks"):format(failed, checks))
  os.exit(1)
end
