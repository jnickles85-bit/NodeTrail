-- privacy_guard_spec.lua — the PUBLIC-REPO privacy guard over the WHOLE repo.
--
-- The repo is public. Every tracked text file in the repo tree — extensions
-- .lua, .md, .txt, .toc, .xml, .json, .yml, .yaml — is walked from the repo
-- root and checked against the matchers below, each stated here so the check
-- is auditable. The walk excludes ONLY `tests/privacy_guard_spec.lua` itself
-- and the `.git` directory (never descended into); no directory is exempt
-- (not docs/, evidence/, MightiePack/ or tests/fixtures/).
--
--  1. LIVE-SV DUMP HEADER. A WoW client SavedVariables write carries no Lua
--     comment banner: its FIRST non-blank line is the assignment itself, e.g.
--         MightiePackDB = {
--         MightiePackWhisperDB = {
--         ChestAdvisorDB = {
--     So a file whose first non-blank line is `<clientSVName> = {` (names:
--     MightiePackDB, MightiePackWhisperDB, MightiePackWhisperCharDB,
--     MightiePackCharDB, MightiePack_TownListDB, ChestAdvisorDB, NodeTrailDB,
--     StatForgeDB, OnTheGrindDB) FAILS — that is the exact live-dump shape the
--     old fixtures had. The committed synthetic fixtures open with a
--     `-- Synthetic ... FICTIONAL DATA ONLY` comment banner and are small, so
--     they never match.
--
--  2. OLD LIVE FIXTURE NAMES, in any scanned path or file content
--     (case-insensitive): the two fragments in OLD_FIXTURE_LITERALS below
--     (hex-encoded like the denylist, so they never appear literally).
--
--  3. THE REAL HANG EVIDENCE SV PATH token (the third
--     OLD_FIXTURE_LITERALS entry, hex-encoded).
--
--  4. THE NAME DENYLIST (case-insensitive): eleven real player /
--     character / owner names, stored HEX-ENCODED in DENY_PLAIN below
--     and decoded at load, so the literals never appear in this file;
--                                      plain substring, any case;
--       (Whitemane is deliberately NOT listed — it is a realm name.)
--       plus one surname token         WORD-BOUNDARY (DENY_WORD), so
--                                      `IsTankRole`, `specTank`, `totalsTank`
--                                      never match;
--       plus the OS username           plain substring, any case, EXCEPT
--                                      the public repo slug
--                                      `jnickles85-bit` (GitHub owner in
--                                      URLs/repo tables): the slug is
--                                      stripped before the search.
--
-- The spec skips ITSELF (tests/privacy_guard_spec.lua) because the denylist,
-- the old fixture patterns and the forbidden path string are its own data,
-- and never descends into `.git`. Nothing else is excluded.
--
-- It also pins the committed synthetic fixtures themselves: both must exist,
-- be small (< 4 KB each — the live dumps were 5.5 KB and 26 KB) and stay
-- fictional. On dd7f236 (before the scrub) this spec FAILS: the two live dumps
-- trip rules 1-3 and the real names trip rule 4. At the scrub head it passes.
--
-- Run from the repo root:  lua5.1 tests/privacy_guard_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. msg .. "\n")
  end
end

local SELF = "tests/privacy_guard_spec.lua"

-- ── The matchers ───────────────────────────────────────────────────────────

-- The denylist and fixture literals are stored hex-encoded so the real
-- names never appear as text in this public file; they are decoded once
-- at load and used exactly as before.
local function unhex(h)
  return (h:gsub("%x%x", function(cc)
    return string.char(tonumber(cc, 16))
  end))
end
local function unhexList(list)
  local out = {}
  for i, h in ipairs(list) do
    out[i] = unhex(h)
  end
  return out
end

-- Rule 1: client SavedVariables names that a real client dump starts with.
local SV_DUMP_VARS = {
  MightiePackDB = true,
  MightiePackWhisperDB = true,
  MightiePackWhisperCharDB = true,
  MightiePackCharDB = true,
  MightiePack_TownListDB = true,
  ChestAdvisorDB = true,
  NodeTrailDB = true,
  StatForgeDB = true,
  OnTheGrindDB = true,
}

-- Rule 2/3: literals (matched case-insensitively on the lowercased text).
local OLD_FIXTURE_LITERALS = unhexList({
  "77686973706572732d6c6976652d7376",
  "2d7374616e6b2d636861722d",
  "68616e672d65766964656e6365",
})

-- Rule 4: the name denylist (hex-encoded; see the header).
local DENY_PLAIN = unhexList({
  "67686f737420686f72646573",
  "6372757368696e207761766573",
  "68656c6c7377617264656e",
  "6769627a6f6d626965",
  "73636f726368656420657465726e697479",
  "6d696768746965207374616e6b",
  "6a6572656d79206e69636b6c6573",
  "6d61726b207761726c6f636b62657267",
  "6a6f686e6e79206a65726b696e73",
  "6d6572636966756c206d696768746965",
  "6d79746869632074726176656c657273",
  "6d6967687469652064726f6f64",
  "706f69736f6e7573206d6178696d7573",
  "706f69736f6e7573",
  "67696e676976697473207475736b726f74",
  "67696e676976697473",
  "6d7964756465207368616968756c7564",
  "627269736b65742062696477656c6c",
  "6d696768746965206d616769",
  "6d696768746965207069676779",
})
-- Whitemane is deliberately NOT on the denylist: it is a realm name.
local DENY_WORD = { unhex("7374616e6b") }   -- word-boundary: never IsTankRole / specTank
local DENY_OSUSER = unhex("6a6e69636b")      -- allowed only inside the slug jnickles85-bit
local ALLOWED_SLUG = "jnickles85-bit"

-- ── File walk: the WHOLE repo tree ─────────────────────────────────────────

-- The repo root as an absolute forward-slash path: the spec may be run from
-- the repo root as `lua tests/privacy_guard_spec.lua` (root "."), in which case
-- the directory listing's absolute output needs the real prefix to strip.
local function absRoot()
  local r = root:gsub("\\", "/")
  if r ~= "." and (r:match("^%a:/") or r:match("^/")) then
    return (r:gsub("/+$", ""))
  end
  local p = io.popen((package.config:sub(1, 1) == "\\") and "cd" or "pwd")
  local c = p and p:read("*a") or ""
  if p then
    p:close()
  end
  c = c:gsub("[\r\n]+$", ""):gsub("\\", "/"):gsub("/+$", "")
  -- Run from inside tests/ (source `privacy_guard_spec.lua`): the repo root is
  -- the parent of that directory.
  if c:match("/tests$") then
    c = c:gsub("/tests$", "")
  end
  if c == "" then
    return "."
  end
  return c
end
local PROOT = absRoot()

-- Only these extensions are scanned; nothing else is read.
local SCAN_EXT = {
  lua = true,
  md = true,
  txt = true,
  toc = true,
  xml = true,
  json = true,
  yml = true,
  yaml = true,
}

local function shellQuote(s)
  return "'" .. s:gsub("'", "'\\''") .. "'"
end

-- Recursively list every file under the repo root (POSIX paths, relative to
-- it). The `.git` directory is never descended into. Windows walks with `dir`
-- per directory; POSIX (CI) uses `find -name .git -prune`.
local function walkTree()
  local list = {}
  local sep = package.config:sub(1, 1)
  if sep == "\\" then
    local prefix = PROOT:lower() .. "/"
    local function walk(absDir)
      local function run(cmd)
        local p = io.popen(cmd .. " 2>nul")
        local out = p and p:read("*a") or ""
        if p then
          p:close()
        end
        return out
      end
      -- Subdirectories: skip `.git` entirely (never descend into it).
      for name in run('dir /b /ad "' .. absDir .. '"'):gmatch("[^\r\n]+") do
        if name ~= ".git" then
          walk(absDir .. sep .. name)
        end
      end
      -- Files.
      for name in run('dir /b /a-d "' .. absDir .. '"'):gmatch("[^\r\n]+") do
        local full = (absDir .. "/" .. name):gsub("\\", "/")
        local rel = full
        if full:sub(1, #prefix):lower() == prefix then
          rel = full:sub(#prefix + 1)
        end
        list[#list + 1] = rel
      end
    end
    walk((PROOT:gsub("/", "\\")))
  else
    local p = io.popen("find " .. shellQuote(PROOT)
      .. " -name .git -prune -o -type f -print 2>/dev/null")
    if p then
      local out = p:read("*a")
      p:close()
      local prefix = (PROOT == ".") and "./" or (PROOT .. "/")
      for line in (out or ""):gmatch("[^\r\n]+") do
        local rel = line
        if rel:sub(1, #prefix) == prefix then
          rel = rel:sub(#prefix + 1)
        end
        list[#list + 1] = rel
      end
    end
  end
  return list
end

local function scanRel(rel)
  local ext = rel:match("%.([%w_]+)$")
  if not ext or not SCAN_EXT[ext:lower()] then
    return false
  end
  -- Exclude ONLY the spec itself (its denylist is its own data) and `.git`.
  if rel == SELF then
    return false
  end
  if rel == ".git" or rel:sub(1, 5) == ".git/" then
    return false
  end
  return true
end

local files = {}
for _, rel in ipairs(walkTree()) do
  if scanRel(rel) then
    files[#files + 1] = rel
  end
end
table.sort(files)
check(#files > 100, "privacy guard: the walk found tracked text files in the repo tree (got "
  .. #files .. ") — a broken walk must not read as a pass")

-- ── Scanning helpers ───────────────────────────────────────────────────────

local function firstNonBlankLine(content)
  for line in content:gmatch("[^\r\n]+") do
    if line:match("%S") then
      return line
    end
  end
  return nil
end

local function countPlain(hay, needle)
  local n, i = 0, 1
  while true do
    local a, b = hay:find(needle, i, true)
    if not a then
      return n
    end
    n = n + 1
    i = b + 1
  end
end

local function countFrontier(hay, word)
  local n = 0
  for _ in hay:gmatch("%f[%w]" .. word .. "%f[%W]") do
    n = n + 1
  end
  return n
end

local function stripPlain(hay, needle)
  local out, i = {}, 1
  while true do
    local a, b = hay:find(needle, i, true)
    if not a then
      out[#out + 1] = hay:sub(i)
      return table.concat(out)
    end
    out[#out + 1] = hay:sub(i, a - 1)
    i = b + 1
  end
end

local function snippet(content, needle)
  local lower = content:lower()
  local pos = lower:find(needle, 1, true)
  if not pos then
    return nil
  end
  local a = math.max(1, pos - 30)
  local b = math.min(#content, pos + #needle + 30)
  return (content:sub(a, b):gsub("[\r\n]+", " "))
end

local function scan(rel)
  local path = PROOT .. "/" .. rel
  local f = io.open(path, "rb")
  if not f then
    return { { rule = "unreadable file", count = 1 } }
  end
  local content = f:read("*a") or ""
  f:close()

  local rules = {}
  local function note(rule, n, sample)
    if n > 0 then
      rules[#rules + 1] = { rule = rule, count = n, sample = sample }
    end
  end

  local lower = content:lower()
  local relLower = rel:lower()

  -- Rule 1: the first non-blank line is a client SV assignment.
  local first = firstNonBlankLine(content)
  local var = first and first:match("^%s*([%w_]+)%s*=%s*{%s*$")
  if var and SV_DUMP_VARS[var] then
    note("live-SV dump header", 1, first:gsub("%s+$", ""))
  end

  -- Rule 2 + 3: old fixture names and the real hang evidence path, in the
  -- relative path or the content.
  for _, lit in ipairs(OLD_FIXTURE_LITERALS) do
    local n = countPlain(lower, lit) + countPlain(relLower, lit)
    note("live fixture/evidence token '" .. lit .. "'", n,
      snippet(content, lit) or rel)
  end

  -- Rule 4: name denylist.
  for _, name in ipairs(DENY_PLAIN) do
    local n = countPlain(lower, name) + countPlain(relLower, name)
    note("denylist '" .. name .. "'", n, snippet(content, name) or rel)
  end
  for _, word in ipairs(DENY_WORD) do
    local n = countFrontier(lower, word) + countFrontier(relLower, word)
    note("denylist word '" .. word .. "'", n, snippet(content, word) or rel)
  end
  -- OS username: strip the allowed public repo slug first, then search.
  local osuserText = stripPlain(lower, ALLOWED_SLUG)
  local osuserRel = stripPlain(relLower, ALLOWED_SLUG)
  local ou = countPlain(osuserText, DENY_OSUSER) + countPlain(osuserRel, DENY_OSUSER)
  note("denylist '" .. DENY_OSUSER .. "' (outside " .. ALLOWED_SLUG .. ")", ou,
    snippet(osuserText, DENY_OSUSER) or rel)

  return rules
end

-- ── The scan ───────────────────────────────────────────────────────────────

local hitFiles, totalOccurrences, scanned = 0, 0, 0
for _, rel in ipairs(files) do
  if rel ~= SELF then
    scanned = scanned + 1
    local rules = scan(rel)
    if #rules > 0 then
      hitFiles = hitFiles + 1
      local parts = {}
      for _, r in ipairs(rules) do
        totalOccurrences = totalOccurrences + r.count
        parts[#parts + 1] = string.format("%s x%d%s", r.rule, r.count,
          r.sample and (" [e.g. " .. r.sample .. "]") or "")
      end
      check(false, "privacy guard: " .. rel .. " — " .. table.concat(parts, "; "))
    end
  end
end

check(hitFiles == 0, string.format(
  "privacy guard: %d occurrence(s) in %d file(s) in the repo tree (%d scanned)",
  totalOccurrences, hitFiles, scanned))

-- ── The committed synthetic fixtures stay synthetic and small ──────────────

local FIXTURES = {
  "tests/fixtures/whispers-sv-account-fixture.lua",
  "tests/fixtures/whispers-sv-char-fixture.lua",
}
for _, rel in ipairs(FIXTURES) do
  local f = io.open(PROOT .. "/" .. rel, "rb")
  check(f ~= nil, "privacy guard: synthetic fixture exists: " .. rel)
  if f then
    local body = f:read("*a") or ""
    f:close()
    check(#body < 4096, "privacy guard: " .. rel .. " stays small ("
      .. #body .. " bytes; the live dumps were 5.5 KB and 26 KB)")
    check(body:find("FICTIONAL DATA ONLY", 1, true) ~= nil,
      "privacy guard: " .. rel .. " declares FICTIONAL DATA ONLY")
  end
end

if failed > 0 then
  io.stderr:write(string.format(
    "privacy_guard_spec: %d check(s) failed — %d occurrence(s) in %d file(s) (%d files scanned)\n",
    failed, totalOccurrences, hitFiles, scanned))
  os.exit(1)
end
print(string.format("privacy_guard_spec: ok (%d files scanned, 0 hits)", scanned))
