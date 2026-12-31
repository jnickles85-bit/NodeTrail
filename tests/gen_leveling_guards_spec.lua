-- gen_leveling_guards_spec.lua: the leveling-list guards in
-- tools/gen_wowhead_priorities.py (FIN-11; Review's nits on #73).
--
-- Each leg copies the generator, the data files, the order doc and
-- Verdict.lua into a scratch tree, breaks one thing in the copy, and runs
-- the generator's --check there. The generator must exit nonzero with the
-- named message. The unmutated copy must pass, or the legs prove nothing.
--
--   newline     a newline in orderNote, orderSource or orderVerbatim
--   not-in-doc  an orderVerbatim that is not a line of the order doc
--   tiers       tiers that do not match orderVerbatim (two swapped, one
--               missing, two merged)
--   doc-sha     the order doc's bytes no longer match orderDoc.sha256
--   page        a page stat dropped without pageStatsNotOnDocLine saying so
--   page-len    verbatim and pageTiers out of step
--
-- Run from the repo root:  lua5.1 tests/gen_leveling_guards_spec.lua

local here = (arg and arg[0] or "tests/gen_leveling_guards_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end

local failed, count = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- IMP-04: cross-platform shell layer. File copies and scratch dirs are
-- pure Lua; the generator/mutation runs go through os.execute (real exit
-- codes on both shells) with output redirected to a log file. Python is
-- probed as `python` first, then `python3`.
local IS_WIN = package.config:sub(1, 1) == "\\"
local function normRc(rc)
  if type(rc) == "number" then
    if rc > 255 then rc = math.floor(rc / 256) end
    return rc
  end
  return rc == true and 0 or 1
end
local function qPath(s)
  if IS_WIN then return '"' .. s .. '"' end
  return ("%q"):format(s)
end
local function runCmd(cmd)
  -- Absolute log: the command's own `cd` would otherwise move the
  -- redirection target into the leg directory.
  local log = (IS_WIN and (os.getenv("TEMP") or ".") or "/tmp")
    .. "/mp-gen-guard-" .. tostring(os.time()) .. "-" .. tostring(math.floor(os.clock() * 100000)) .. ".log"
  local rc = normRc(os.execute(cmd .. " >" .. qPath(log) .. " 2>&1"))
  local f = io.open(log, "rb")
  local out = f and f:read("*a") or ""
  if f then f:close() end
  os.remove(log)
  return rc, out
end
local function cdCmd(dir) return IS_WIN and ("cd /d " .. qPath(dir)) or ("cd " .. qPath(dir)) end
local pyExe
local function pythonExe()
  if pyExe then return pyExe end
  for _, cand in ipairs({ "python", "python3" }) do
    if normRc(os.execute(cand .. " --version >" .. (IS_WIN and "NUL" or "/dev/null") .. " 2>&1")) == 0 then
      pyExe = cand; return pyExe
    end
  end
  pyExe = "python"; return pyExe
end
local function readBytes(path)
  local f = io.open(path, "rb"); if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end
local function writeBytes(path, data)
  local f = io.open(path, "wb"); if not f then return false end
  f:write(data); f:close(); return true
end
local function copyFile(from, to)
  local data = readBytes(from)
  return data ~= nil and writeBytes(to, data)
end
local function mkdirs(path)
  return normRc(os.execute((IS_WIN and "mkdir " or "mkdir -p ") .. qPath(path))) == 0
end

local tmp = (IS_WIN and (os.getenv("TEMP") or ".") or "/tmp")
  .. "/mp-gen-guards-" .. tostring(os.time()) .. "-" .. tostring(math.floor(os.clock() * 100000))
check(mkdirs(tmp), "a scratch directory")

local VERDICT = "MightiePack/Modules/Touchstone/ChestAdvisor/Verdict.lua"
local DOC = "docs/forever-l60-stat-priorities-2026-11-29.txt"

-- A fresh scratch tree, then `mutate` (python script in it), then --check.
local function leg(name, mutatePy)
  local dir = tmp .. "/" .. name
  for _, sub in ipairs({ "tools", "data", "docs", "MightiePack/Modules/Touchstone/ChestAdvisor" }) do
    if not mkdirs(dir .. "/" .. sub) then return nil, "mkdir failed" end
  end
  local _, listing = runCmd(cdCmd(root) .. " && " .. (IS_WIN and "dir /b data" or "ls data"))
  for fname in (listing or ""):gmatch("[^\r\n]+") do
    if fname:match("%.json$") then
      if not copyFile(root .. "/data/" .. fname, dir .. "/data/" .. fname) then
        return nil, "copy failed"
      end
    end
  end
  if not copyFile(root .. "/tools/gen_wowhead_priorities.py", dir .. "/tools/gen_wowhead_priorities.py")
    or not copyFile(root .. "/" .. DOC, dir .. "/" .. DOC)
    or not copyFile(root .. "/" .. VERDICT, dir .. "/" .. VERDICT) then
    return nil, "copy failed"
  end
  if mutatePy then
    if not writeBytes(dir .. "/_mutate.py", mutatePy) then return nil, "mutation failed" end
    local mrc, mout = runCmd(cdCmd(dir) .. " && " .. pythonExe() .. " _mutate.py")
    if mrc ~= 0 then return nil, "mutation failed: " .. mout end
  end
  return runCmd(cdCmd(dir) .. " && " .. pythonExe() .. " tools/gen_wowhead_priorities.py --check")
end

local LOAD = "import json\nP='data/leveling_stat_priorities.json'\nd=json.load(open(P))\n"
  .. "arms=[r for r in d['specs'] if r['spec']=='Arms'][0]\n"
local SYNTH_DOC = "import hashlib\n"
  .. "doc_lines=open('" .. DOC .. "','rb').read().replace(b'\\r\\n',b'\\n')\n"
  .. "d['orderDoc']={'path':'" .. DOC .. "','sha256':hashlib.sha256(doc_lines).hexdigest()}\n"
  .. "arms['orderVerbatim']=doc_lines.decode('utf-8').splitlines()[0].strip()\n"
local SAVE = "\nopen(P,'w').write(json.dumps(d,indent=2,ensure_ascii=False)+'\\n')\n"

local function expectFail(name, py, want)
  local rc, out = leg(name, LOAD .. py .. SAVE)
  print(("%-22s rc=%s  %s"):format(name, tostring(rc), (out or ""):match("([^\n]*)\n") or ""))
  check(rc ~= nil and rc ~= 0, name .. ": the generator exits nonzero (rc " .. tostring(rc) .. "): " .. tostring(out))
  check(type(out) == "string" and out:find(want, 1, true) ~= nil,
    name .. ": the message names the fault (" .. want .. "): " .. tostring(out))
end

-- Baseline: the unmutated copy passes.
do
  local rc, out = leg("baseline", nil)
  print(("%-22s rc=%s  %s"):format("baseline", tostring(rc), (out or ""):match("([^\n]*)\n") or ""))
  check(rc == 0 and out:find("already up to date", 1, true) ~= nil,
    "baseline: the unmutated copy passes --check, or the legs below prove nothing: " .. tostring(out))
end

for _, field in ipairs({ "orderNote", "orderSource", "orderVerbatim" }) do
  expectFail("newline-" .. field, "arms['" .. field .. "'] = arms['" .. field .. "'] + '\\nlocal x = 1'",
    "leveling " .. field .. " must be one non-empty line")
end
expectFail("newline-cr", "arms['orderNote'] = arms['orderNote'] + '\\rX'", "leveling orderNote must be one non-empty line")
expectFail("empty-note", "arms['orderNote'] = '  '", "leveling orderNote must be one non-empty line")
expectFail("missing-verbatim", "del arms['orderVerbatim']", "leveling orderVerbatim must be one non-empty line")
expectFail("not-in-doc", SYNTH_DOC .. "arms['orderVerbatim'] = 'Arms: Strength > Agility'",
  "leveling orderVerbatim is not a line of the order doc")
expectFail("tiers-swapped", "t=arms['tiers']; t[1], t[2] = t[2], t[1]", "leveling tiers do not match orderVerbatim")
expectFail("tiers-missing", "arms['tiers'].pop(); arms['verbatim']=[]; arms['pageTiers']=[]", "leveling tiers do not match orderVerbatim")
expectFail("tiers-merged", "t=arms['tiers']; t[1:3] = [t[1] + t[2]]", "leveling tiers do not match orderVerbatim")
expectFail("doc-sha", SYNTH_DOC .. "open('" .. DOC .. "','a').write('\\nextra line')", "leveling order doc sha256 mismatch")
expectFail("doc-sha-recorded", SYNTH_DOC .. "d['orderDoc']={'path':'" .. DOC .. "','sha256':'0'*64}", "leveling order doc sha256 mismatch")
expectFail("page-stat-undeclared",
  "w=[r for r in d['specs'] if r['spec']=='Protection' and r['class']=='Warrior'][0]; w['pageTiers']=[['Spirit']]; w['verbatim']=['Spirit']; w['pageStatsNotOnDocLine']=[]",
  "leveling page stats not on the doc line")
expectFail("page-len", "arms['verbatim']=['a','b','c']; arms['pageTiers']=[['a'],['b']]", "leveling verbatim/pageTiers length mismatch")

runCmd(IS_WIN and ("rmdir /s /q " .. qPath(tmp)) or ("rm -rf " .. qPath(tmp)))

if failed > 0 then
  io.stderr:write(("gen_leveling_guards_spec: %d of %d check(s) failed\n"):format(failed, count))
  os.exit(1)
end
print(("gen_leveling_guards_spec: ok (%d checks)"):format(count))
