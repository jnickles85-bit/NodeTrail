local addonName, pkg = ...

-- Earliest TOC file: wrap the client error handler so load errors in later
-- files can be captured once ObserveLuaError is in place. WoW addons cannot
-- recover a missed error from before this file runs.

local lastError = nil
local installed = false

local function safeStr(v)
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

function pkg.Sanitize(text)
  local s = tostring(text or ""):gsub("\r\n", "\n")

  -- Keep AddOns-relative paths readable; strip whatever precedes them.
  s = s:gsub("[^\n]*[Ii]nterface[/\\][Aa]dd[Oo]ns[/\\]([^\n]*)", function(rest)
    rest = rest:gsub("/", "\\")
    return "Interface\\AddOns\\" .. rest
  end)

  -- Lua 5.1 does not allow a quantifier on a captured group, so these are
  -- per-segment replacements rather than a repeated-group path matcher.
  s = s:gsub("\\\\[^%s\"']+", "<path>")
  s = s:gsub("[A-Za-z]:[/\\][^%s\"']*", "<path>")
  -- A unix path needs TWO segments ("/a/b"), not one: this rule used to be
  -- "/[%w%._%-/]+", which rewrote the first slash of every slash command —
  -- Sanitize("/mp") answered "<path>" and "/up talents" answered
  -- "<path> talents" (audit T-R15 / O12). A command word is what the player
  -- typed; only a real path is scrubbed.
  s = s:gsub("/[%w%._%-]+/[%w%._%-/]*", "<path>")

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
