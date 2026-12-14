local addonName, pkg = ...

-- Earliest TOC file: wrap the client error handler so load errors in later
-- files can be captured once ObserveLuaError is in place. WoW addons cannot
-- recover a missed error from before this file runs.

local lastError = nil
local installed = false

-- A secret value reports type(v) == "string" but throws on comparison and on
-- tostring, so the screen MUST come first (M7, Dec 14 2026). pkg.Sanitize
-- scrubs identity through this function: unscreened, a secret name or realm
-- threw inside patternEscape — dropping the error capture in ObserveLuaError
-- and, worse, failing BugReport's sanitize open on the RAW text.
local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function safeStr(v)
  if safeIsSecret(v) then return nil end
  if type(v) ~= "string" then return nil end
  if v == "" then return nil end
  return v
end

local function patternEscape(s)
  return (tostring(s):gsub("(%W)", "%%%1"))
end

local function mentionsPack(text)
  return tostring(text or ""):find("MightiePack", 1, true) ~= nil
end

-- Read identity only to scrub it; never written into the report.
local function identityTerms()
  local name, realm
  if type(UnitName) == "function" then
    local ok, n = pcall(UnitName, "player")
    if ok then name = safeStr(n) end
  end
  if type(GetRealmName) == "function" then
    local ok, r = pcall(GetRealmName)
    if ok then realm = safeStr(r) end
  end
  return name, realm
end

-- ── Path scrubbing ──────────────────────────────────────────────────
-- Two passes, both working per path TOKEN rather than per line (audit
-- S5-03 / S5-04; Tinker C18 is the same function). A path segment (one
-- folder or file name) is a run of characters that are not a separator,
-- a quote, a bracket or a newline. Spaces ARE segment characters:
-- "World of Warcraft" is one folder, and so is the user-profile folder
-- carrying the player's real name. Parentheses are segment characters
-- too: "Program Files (x86)" is one folder — stopping the token at
-- "(" split the stock Windows install path in two and glued the
-- AddOns tail onto the surviving half (Ara review round). The old
-- pattern rules stopped every path match at the first space, so the
-- tail of a spaced path — surname first — survived into the pasted
-- report (S5-04).

local function isPathSep(c)
  return c == "/" or c == "\\"
end

local function isSegmentChar(c)
  return c ~= "" and c ~= "\n" and c ~= "\r"
    and c ~= "/" and c ~= "\\"
    and c ~= '"' and c ~= "'" and c ~= "[" and c ~= "]"
    and c ~= "<" and c ~= ">"
    and c ~= "{" and c ~= "}"
end

-- The AddOns-relative tail of a path: separators allowed (it is several
-- segments), spaces and delimiters not.
local function isTailChar(c)
  return c ~= "" and c ~= "\n" and c ~= "\r" and c ~= " "
    and c ~= '"' and c ~= "'" and c ~= "[" and c ~= "]"
    and c ~= "(" and c ~= ")" and c ~= "<" and c ~= ">"
    and c ~= "{" and c ~= "}"
end

-- A ":" belongs to a path only as the drive colon or inside a name;
-- followed by a digit, a space or the end of the text it is the stack
-- format's ":line:" suffix or a message colon, and a segment stops
-- before it so line numbers stay in the report.
local function colonEndsSegment(s, i)
  local nx = s:sub(i + 1, i + 1)
  return nx == "" or nx == " " or nx:match("%d") ~= nil
end

-- First index of the segment that ENDS at index `last`. A multi-word
-- segment is collected word by word; the collected words are the
-- segment when their left edge lands on a separator, a delimiter or
-- the start of the line — if a space is reached whose left-hand word
-- is bounded by none of those, the space was prose spacing and the
-- segment is the last word alone.
local function segmentStart(s, last)
  local i = last
  while i >= 1 and isSegmentChar(s:sub(i, i)) and s:sub(i, i) ~= " " do
    i = i - 1
  end
  local start = i + 1
  while i >= 1 and s:sub(i, i) == " " do
    local wEnd = i - 1
    local w = wEnd
    while w >= 1 and isSegmentChar(s:sub(w, w)) and s:sub(w, w) ~= " " do
      w = w - 1
    end
    local wStart = w + 1
    if wStart > wEnd then break end
    local before = s:sub(wStart - 1, wStart - 1)
    start = wStart
    i = wStart - 1
    if before == "" or isPathSep(before) or not isSegmentChar(before) then
      break
    end
  end
  return start
end

-- Pass 1: a path through Interface\AddOns stays readable in its
-- AddOns-relative form; the install prefix before it is stripped. Per
-- token, not per line: the old rule's leading [^\n]* was greedy, so it
-- deleted the error text before a path (everything up to the LAST
-- AddOns path on the line, the first path's line number included), and
-- its replacement rewrote every "/" on the rest of the line, turning
-- "/mp" into "\mp" (audit S5-03).
local function keepAddOnsPaths(s)
  local out = {}
  local pos = 1
  while true do
    local a, b = s:find("[Ii]nterface[/\\][Aa]dd[Oo]ns[/\\]", pos)
    if not a then
      out[#out + 1] = s:sub(pos)
      break
    end
    -- Strip the install prefix: walk back over separator-joined
    -- segments (the drive, Users\<name>, Games\World of Warcraft, ...).
    local start = a
    while start > 1 and isPathSep(s:sub(start - 1, start - 1)) do
      local segEnd = start - 2
      if segEnd < 1 then break end
      local segStart = segmentStart(s, segEnd)
      if segStart > segEnd then break end
      start = segStart
    end
    -- The root separator of an absolute prefix ("/home/...") goes too.
    if start > 1 and isPathSep(s:sub(start - 1, start - 1))
      and not isSegmentChar(s:sub(start - 2, start - 2)) then
      start = start - 1
    end
    -- The tail is the AddOns-relative path itself, up to the first
    -- space or delimiter; the ":line:" suffix stays outside the token
    -- so it survives verbatim. Slashes are normalised inside the
    -- token only — the rest of the line is never rewritten.
    local tailEnd = b + 1
    while tailEnd <= #s do
      local c = s:sub(tailEnd, tailEnd)
      if not isTailChar(c) then break end
      if c == ":" and colonEndsSegment(s, tailEnd) then break end
      tailEnd = tailEnd + 1
    end
    out[#out + 1] = s:sub(pos, start - 1)
    out[#out + 1] = "Interface\\AddOns\\"
      .. s:sub(b + 1, tailEnd - 1):gsub("/", "\\")
    pos = tailEnd
  end
  return table.concat(out)
end

-- Consume one absolute path token starting at index i (a drive letter,
-- or the first separator of a UNC / POSIX path). Returns the index
-- just past the token, the segment count, the final segment's start,
-- whether the final segment is a user-profile segment (the one after
-- "Users" or "home"), whether the first segment contains a space, and
-- the character the final segment stopped at.
local function consumePath(s, i)
  local n = #s
  while i <= n and isPathSep(s:sub(i, i)) do i = i + 1 end
  local segments = 0
  local firstSegSpaced = false
  local lastSegStart, lastSegEnd = i, i
  local lastProtected = false
  local prevSeg = nil
  while i <= n do
    local segStart = i
    while i <= n do
      local c = s:sub(i, i)
      if not isSegmentChar(c) then break end
      if c == ":" and colonEndsSegment(s, i) then break end
      i = i + 1
    end
    if i == segStart then break end
    segments = segments + 1
    if segments == 1 and s:sub(segStart, i - 1):find(" ", 1, true) then
      firstSegSpaced = true
    end
    lastSegStart, lastSegEnd = segStart, i
    lastProtected = prevSeg ~= nil
      and (prevSeg:lower() == "users" or prevSeg:lower() == "home")
    prevSeg = s:sub(segStart, i - 1)
    if i <= n and isPathSep(s:sub(i, i)) then
      local j = i + 1
      if j <= n and isSegmentChar(s:sub(j, j)) then
        i = j
      else
        break
      end
    else
      break
    end
  end
  return lastSegEnd, segments, lastSegStart, lastProtected,
    firstSegSpaced, s:sub(lastSegEnd, lastSegEnd)
end

-- Where a path token really ends inside its final segment. The final
-- segment cannot stop at a space (a spaced folder name may be the
-- last segment), so its scan runs to the next delimiter — and prose
-- after the path ("x.lua and it broke") would be eaten with it. When
-- the segment ran into open text (it stopped at a colon, a newline or
-- the end of the text), trim it back: keep it up to the last word
-- that still looks like a file name (it contains a dot); if no word
-- does, keep the first word only. A segment that stopped at a quote
-- or bracket was quoted whole, and a user-profile segment is consumed
-- whole either way — trimming it is exactly how a surname survived
-- (audit S5-04). A final segment with NO dot anywhere is a folder
-- name, not a file name with prose after it — there is no prose
-- boundary inside it to trim back to, so it is consumed whole too:
-- trimming it shed its tail words ("…\Team Share\John Nickles" came
-- out as "<path> Nickles") whenever it ran to the end of the text
-- outside the Users/home position (Ara review round).
local function pathTokenEnd(segStart, segEnd, protected, stopChar, seg)
  if protected then return segEnd end
  if stopChar == '"' or stopChar == "'" or stopChar == "]"
    or stopChar == ")" or stopChar == ">" or stopChar == "}" then
    return segEnd
  end
  if not seg:find(".", 1, true) then return segEnd end
  -- How much of the segment the token keeps, with one refinement: a
  -- kept portion that ends in ")" but contains no "(" ends in a
  -- PROSE closing paren ("(see C:\a\b.lua)"), not a name character —
  -- parentheses are segment characters now, so without this the trim
  -- would eat the closer into the token. A balanced "(x86)" is a
  -- name and is kept whole.
  local function keptLen(k)
    if seg:sub(k, k) == ")" and not seg:sub(1, k):find("(", 1, true) then
      return k - 1
    end
    return k
  end
  local firstSpace = seg:find(" ", 1, true)
  if not firstSpace then return segStart + keptLen(#seg) end
  local cut = nil
  local pos = 1
  while true do
    local sp = seg:find(" ", pos, true)
    if not sp then break end
    local word = seg:sub(sp + 1):match("^[^ ]*")
    if word:find(".", 1, true) then cut = sp + #word end
    pos = sp + 1
  end
  if cut then return segStart + keptLen(cut) end
  return segStart + keptLen(firstSpace - 1)
end

-- Pass 2: every other absolute path — drive-letter, UNC and POSIX —
-- becomes "<path>", the whole token, spaced segments included.
local function scrubAbsolutePaths(s)
  local out = {}
  local pos = 1
  local n = #s
  while pos <= n do
    -- The earliest candidate of the three shapes.
    local candStart, candKind = nil, nil
    local d = s:find("[A-Za-z]:[/\\]", pos)
    if d then candStart, candKind = d, "drive" end
    local u = s:find("\\\\", pos, true)
    if u and (not candStart or u < candStart) then
      candStart, candKind = u, "unc"
    end
    local p = s:find("/", pos, true)
    if p and (not candStart or p < candStart) then
      candStart, candKind = p, "posix"
    end
    if not candStart then
      out[#out + 1] = s:sub(pos)
      break
    end
    local tokEnd, segments, lastSegStart, protected, firstSpaced,
      stopChar = consumePath(s, candStart)
    -- A unix path needs TWO segments ("/a/b"), not one: this rule used
    -- to be "/[%w%._%-/]+", which rewrote the first slash of every
    -- slash command — Sanitize("/mp") answered "<path>" and
    -- "/up talents" answered "<path> talents" (audit T-R15 / O12). A
    -- command word is what the player typed; only a real path is
    -- scrubbed. The first segment must also be space-free, so two
    -- commands with prose between them ("/mp status or /reload") are
    -- not one "path" either.
    local valid = segments >= 2
    if candKind == "posix" and firstSpaced then valid = false end
    if valid then
      tokEnd = pathTokenEnd(lastSegStart, tokEnd, protected, stopChar,
        s:sub(lastSegStart, tokEnd - 1))
      out[#out + 1] = s:sub(pos, candStart - 1)
      out[#out + 1] = "<path>"
      pos = tokEnd
    else
      out[#out + 1] = s:sub(pos, candStart)
      pos = candStart + 1
    end
  end
  return table.concat(out)
end

function pkg.Sanitize(text)
  local s = tostring(text or ""):gsub("\r\n", "\n")

  s = keepAddOnsPaths(s)
  s = scrubAbsolutePaths(s)

  s = s:gsub("Player%-%d+%-%x+", "<guid>")
  s = s:gsub("%f[%a]Creature%-[%x%-]+", "<guid>")
  s = s:gsub("%f[%a]Vehicle%-[%x%-]+", "<guid>")
  s = s:gsub("%f[%a]Pet%-[%x%-]+", "<guid>")
  s = s:gsub("%f[%a]GameObject%-[%x%-]+", "<guid>")
  s = s:gsub("%f[%a]Item%-[%x%-]+", "<guid>")
  s = s:gsub("%f[%a]Vignette%-[%x%-]+", "<guid>")

  s = s:gsub("%w+#%d%d%d%d+", "<battletag>")
  -- Name-Realm tokens: both sides start with a capital so version strings
  -- like 0.3.0-from-caddons are left alone.
  s = s:gsub("%f[%a]%u[%w']*%-%u[%w']+", "<name-realm>")

  local name, realm = identityTerms()
  if name then
    s = s:gsub(patternEscape(name), "<name>")
  end
  if realm then
    s = s:gsub(patternEscape(realm), "<realm>")
  end
  return s
end

local function firstLines(text, n)
  local out = {}
  for line in tostring(text or ""):gmatch("[^\r\n]+") do
    if not line:match("^stack traceback") then
      out[#out + 1] = line
      if #out >= n then break end
    end
  end
  return table.concat(out, "\n")
end

local function isOurFrame(line)
  return line:find("ErrorHandler.lua", 1, true) ~= nil
    or line:find("BugReport.lua", 1, true) ~= nil
end

local function stackSnippet()
  local raw = ""
  if type(debugstack) == "function" then
    local ok, s = pcall(debugstack, 3, 8)
    if ok and type(s) == "string" then raw = s end
  elseif type(debug) == "table" and type(debug.traceback) == "function" then
    local ok, s = pcall(debug.traceback, "", 3)
    if ok and type(s) == "string" then raw = s end
  end
  local kept = {}
  for line in raw:gmatch("[^\r\n]+") do
    if not isOurFrame(line) then
      kept[#kept + 1] = line
    end
  end
  return table.concat(kept, "\n")
end

function pkg.GetCapturedLuaError()
  return lastError
end

-- Store only the most recent MightiePack error (message + first ~6 stack lines).
function pkg.ObserveLuaError(msg)
  local raw = tostring(msg or "")
  local stack = stackSnippet()
  -- Filter on the live message or stack (own frames already stripped so a
  -- stack generated from this file does not count as a pack error).
  if not mentionsPack(raw) and not mentionsPack(stack) then
    return
  end
  local message = pkg.Sanitize(raw)
  local extra = pkg.Sanitize(stack)
  local body = firstLines(message, 8)
  local clipped = firstLines(extra, 6)
  if clipped ~= "" then
    body = body .. "\n" .. clipped
  end
  lastError = body
end

-- ── Caught errors in dev builds (Jeremy's ruling, Dec 5, 2026) ──────────
-- The pack's protected wrappers — the window attach, the tab refresh,
-- the page route — pcall the vendored entry points so a throw can never
-- crash the window. But a swallowed error is an invisible one: the
-- blank-window bug lived behind exactly such a wrapper and reached the
-- owner as silent empty pages, with nothing in chat and nothing in this
-- capture. So in a DEV build a caught error is surfaced: fed to the
-- capture above (the bug log the Report-a-bug flow reads) and printed
-- to chat, once per distinct error so a failing refresh cannot flood
-- the frame. In a release build the reporter is a no-op and the
-- wrappers behave exactly as they always have — protected, and silent.
local surfacedCaught = {}

--- Is this a dev build? The same source the window header's "dev" tag
--- reads: pkg.PackVersion() answers "dev" when the packager never
--- substituted a version (a source checkout). Resolved at call time,
--- like every provider in this pack — never cached at load.
function pkg.IsDevBuild()
  if type(pkg.PackVersion) ~= "function" then return false end
  local ok, v = pcall(pkg.PackVersion)
  return ok and v == "dev"
end

--- Surface an error a protected wrapper caught. `site` names the
--- wrapper; `err` is the pcall's error value. Dev builds only.
function pkg.ReportCaughtError(site, err)
  if not pkg.IsDevBuild() then return end
  local msg = tostring(err or "")
  if type(pkg.ObserveLuaError) == "function" then
    pcall(pkg.ObserveLuaError, msg)
  end
  if surfacedCaught[msg] then return end
  surfacedCaught[msg] = true
  if type(DEFAULT_CHAT_FRAME) == "table"
    and type(DEFAULT_CHAT_FRAME.AddMessage) == "function" then
    local prefix = "MightiePack dev: "
    local T = pkg.Theme
    if type(T) == "table" and type(T.chatPrefixDev) == "string" then
      prefix = T.chatPrefixDev
    end
    DEFAULT_CHAT_FRAME:AddMessage(
      prefix .. "a protected call failed at "
      .. tostring(site or "an unnamed site") .. " - " .. msg)
  end
end

function pkg.InstallErrorHandler()
  if installed then return end
  if type(seterrorhandler) ~= "function" then return end
  if type(geterrorhandler) ~= "function" then return end
  local ok, prev = pcall(geterrorhandler)
  if not ok or type(prev) ~= "function" then return end
  local busy = false
  -- `installed` is set only AFTER the handler is really in place (audit
  -- round 2, B14): a seterrorhandler that throws must leave the flag clear
  -- so the ADDON_LOADED retry below gets its second chance.
  local okSet = pcall(seterrorhandler, function(...)
    if not busy then
      busy = true
      if type(pkg.ObserveLuaError) == "function" then
        pcall(pkg.ObserveLuaError, ...)
      end
      busy = false
    end
    return prev(...)
  end)
  if okSet then installed = true end
end

pcall(pkg.InstallErrorHandler)

-- Retry after every addon load: handlers may be missing at file-eval time,
-- and OptionalDeps: BugGrabber should already be in place; if it was not,
-- this is a second chance without wrapping twice (installed flag).
pcall(function()
  if type(CreateFrame) ~= "function" then return end
  local okF, f = pcall(CreateFrame, "Frame")
  if not okF or type(f) ~= "table" then return end
  if type(f.RegisterEvent) == "function" then
    f:RegisterEvent("ADDON_LOADED")
  end
  if type(f.SetScript) == "function" then
    f:SetScript("OnEvent", function(_, _, name)
      if name == (addonName or "MightiePack") or name == "BugGrabber" then
        pcall(pkg.InstallErrorHandler)
        -- Once installed, the retry has done its work (audit round 2,
        -- B14): stop listening instead of re-checking on every addon load.
        if installed and type(f.UnregisterEvent) == "function" then
          pcall(f.UnregisterEvent, f, "ADDON_LOADED")
        end
      end
    end)
  end
end)
