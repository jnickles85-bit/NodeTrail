-- touchstone_gen_postcap_parse_spec.lua — the generator's post-cap parse, driven
-- through tools/gen_wowhead_priorities.py::parse_cap directly (PR #336 third-party
-- review, R-1 + R-2).
--
-- WHAT IT PINS.
--   * A ">N" line ("4. Defense (>440, Thick Hide)") is an AFTER-FLOOR for a raw
--     word: afterValue 440, capUnit raw, no capPercent.
--   * An "(Otherwise)" line ("7. Defense (Otherwise)") is the Thick Hide TALENT
--     alternative, not a cap statement: it inherits the after-floor ONLY when
--     the same stat already has a ">N" tier earlier on the same list
--     (post_cap_words). With no earlier ">N" tier it is left UNMARKED and a
--     warning naming the record and the line is printed.
--   * A ">N" line whose word has no readable unit gets NO mark and a warning —
--     never a silent empty parse.
--
-- It calls the generator function in a python3 child process; it does not read
-- the generator's source text.
--
-- Run from the repo root:  lua5.1 tests/touchstone_gen_postcap_parse_spec.lua

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local PROBE = [[
import io, json, sys, contextlib
root = sys.argv[1]
sys.path.insert(0, root + "/tools")
import gen_wowhead_priorities as g

def run(name, line, words, post):
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf), contextlib.redirect_stderr(buf):
        info = g.parse_cap(line, {"Defense": "440"}, words, "TEST RECORD", post)
    warn = buf.getvalue().strip().replace("\n", " ")
    print(name + "\t" + json.dumps(info, sort_keys=True) + "\t" + warn)

run("gt_known", "4. Defense (>440, Thick Hide)", ["Defense"], set())
run("otherwise_with_prior", "7. Defense (Otherwise)", ["Defense"], {"Defense"})
run("otherwise_no_prior", "7. Defense (Otherwise)", ["Defense"], set())
run("gt_unknown_unit", "9. Attack Power (>50)", ["AttackPower"], set())
]]

local IS_WIN = package.config:sub(1, 1) == "\\"
local function qPath(s)
  if IS_WIN then return '"' .. s .. '"' end
  return ("%q"):format(s)
end
local tmpDir = os.getenv("TEMP") or os.getenv("TMP") or os.getenv("TMPDIR") or "/tmp"
tmpDir = tmpDir:gsub("([^:/\\])[/\\]+$", "%1")
local function sweepStaleTemp(dir, prefix, maxAgeSec)
  maxAgeSec = maxAgeSec or 1800
  local now = os.time()
  local pat = "^" .. prefix:gsub("(%W)", "%%%1") .. "(%d+)%-"
  local sep = IS_WIN and "\\" or "/"
  local cmd
  if IS_WIN then
    local winDir = dir:gsub("/", "\\"):gsub("\\+$", "")
    cmd = 'dir /b /a-d "' .. winDir .. "\\" .. prefix .. '*" 2>nul'
  else
    cmd = "ls -1 " .. qPath(dir) .. " 2>/dev/null"
  end
  local p = io.popen(cmd)
  if not p then return end
  for line in p:lines() do
    local name = line:gsub("\r$", "")
    local ts = tonumber(name:match(pat))
    if ts ~= nil and (now - ts) > maxAgeSec then
      os.remove(dir:gsub("[/\\]+$", "") .. sep .. name)
    end
  end
  p:close()
end
sweepStaleTemp(tmpDir, "mp-gen-postcap-", 1800)

local probe = tmpDir
  .. "/mp-gen-postcap-" .. tostring(os.time()) .. "-" .. tostring(math.floor(os.clock() * 100000)) .. ".py"
local fh, ferr = io.open(probe, "w")
assert(fh, "failed to write temp probe " .. probe .. ": " .. tostring(ferr))
fh:write(PROBE)
fh:close()

local okRun, out = pcall(function()
  local cmd = string.format('python3 "%s" "%s" 2>&1', probe, root)
  local p = io.popen(cmd)
  local res = p and p:read("*a") or ""
  if p then p:close() end
  return res
end)
os.remove(probe)
if not okRun then error(out, 0) end

local got = {}
for line in out:gmatch("[^\r\n]+") do
  local name, rest = line:match("^([^\t]+)\t(.*)$")
  if name then
    local json, warn = rest:match("^([^\t]*)\t?(.*)$")
    got[name] = { json = json or "", warn = warn or "" }
  end
end

check(got.gt_known ~= nil, "the python probe ran (got: " .. out:gsub("%s+", " "):sub(1, 200) .. ")")

if got.gt_known then
  local g = got.gt_known
  check(g.json:find('"afterValue": 440', 1, true) ~= nil,
    "R1a. >N on a raw word sets afterValue 440 (got " .. g.json .. ")")
  check(g.json:find('"capUnit": "raw"', 1, true) ~= nil,
    "R1a. >N on a raw word sets capUnit raw (got " .. g.json .. ")")
  check(g.json:find('"capPercent"', 1, true) == nil,
    "R1a. >N never sets capPercent (got " .. g.json .. ")")
  check(g.warn == "", "R1a. no warning for a readable >N line (got " .. g.warn .. ")")
end

if got.otherwise_with_prior then
  local g = got.otherwise_with_prior
  check(g.json:find('"afterValue": 440', 1, true) ~= nil,
    "R1b. (Otherwise) with an earlier >N tier inherits afterValue 440 (got " .. g.json .. ")")
  check(g.json:find('"capUnit": "raw"', 1, true) ~= nil,
    "R1b. (Otherwise) with an earlier >N tier inherits capUnit raw (got " .. g.json .. ")")
  check(g.warn == "", "R1b. no warning when the after-floor is inherited (got " .. g.warn .. ")")
end

if got.otherwise_no_prior then
  local g = got.otherwise_no_prior
  check(g.json == "{}",
    "R1c. (Otherwise) with NO earlier >N tier gets no after-floor (got " .. g.json .. ")")
  check(g.warn:find("TEST RECORD", 1, true) ~= nil,
    "R1c. the warning names the record (got " .. g.warn .. ")")
  check(g.warn:find("7. Defense (Otherwise)", 1, true) ~= nil,
    "R1c. the warning names the line (got " .. g.warn .. ")")
  check(g.warn:find("Otherwise", 1, true) ~= nil,
    "R1c. the warning says what kind of line it is (got " .. g.warn .. ")")
end

if got.gt_unknown_unit then
  local g = got.gt_unknown_unit
  check(g.json == "{}",
    "R2. >N on a word with no readable unit gets no mark (got " .. g.json .. ")")
  check(g.warn:find("no readable unit", 1, true) ~= nil,
    "R2. the warning says the unit could not be read (got " .. g.warn .. ")")
  check(g.warn:find("TEST RECORD", 1, true) ~= nil,
    "R2. the warning names the record (got " .. g.warn .. ")")
end

print(("touchstone_gen_postcap_parse_spec: %d check(s), %d failed")
  :format(checks, failed))
if failed == 0 then
  print("touchstone_gen_postcap_parse_spec: ok")
end
os.exit(failed == 0 and 0 or 1)
