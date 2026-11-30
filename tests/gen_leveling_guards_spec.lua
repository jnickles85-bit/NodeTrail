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

local function sh(cmd)
  local p = io.popen(cmd .. " 2>&1; echo \"rc=$?\"")
  local out = p and p:read("*a") or ""
  if p then p:close() end
  local rc = tonumber(out:match("rc=(%d+)%s*$"))
  return rc, out
end

local function q(s) return "'" .. s:gsub("'", "'\\''") .. "'" end

local _, tmpOut = sh("mktemp -d")
local tmp = tmpOut:match("^(%S+)")
check(tmp ~= nil and tmp ~= "", "a scratch directory")

local VERDICT = "MightiePack/Modules/Touchstone/ChestAdvisor/Verdict.lua"
local DOC = "docs/forever-l60-stat-priorities-2026-11-29.txt"

-- A fresh scratch tree, then `mutate` (python run in it), then --check.
local function leg(name, mutatePy)
  local dir = tmp .. "/" .. name
  local rc = sh(table.concat({
    "mkdir -p " .. q(dir .. "/tools") .. " " .. q(dir .. "/data") .. " " .. q(dir .. "/docs") .. " "
      .. q(dir .. "/MightiePack/Modules/Touchstone/ChestAdvisor"),
    "cp " .. q(root .. "/tools/gen_wowhead_priorities.py") .. " " .. q(dir .. "/tools/"),
    "cp " .. q(root .. "/data/") .. "*.json " .. q(dir .. "/data/"),
    "cp " .. q(root .. "/" .. DOC) .. " " .. q(dir .. "/docs/"),
    "cp " .. q(root .. "/" .. VERDICT) .. " " .. q(dir .. "/" .. VERDICT),
  }, " && "))
  if rc ~= 0 then return nil, "copy failed" end
  if mutatePy then
    local mrc, mout = sh("cd " .. q(dir) .. " && python3 -c " .. q(mutatePy))
    if mrc ~= 0 then return nil, "mutation failed: " .. mout end
  end
  return sh("cd " .. q(dir) .. " && python3 tools/gen_wowhead_priorities.py --check")
end

local LOAD = "import json\nP='data/leveling_stat_priorities.json'\nd=json.load(open(P))\n"
  .. "arms=[r for r in d['specs'] if r['spec']=='Arms'][0]\n"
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
expectFail("not-in-doc", "arms['orderVerbatim'] = arms['orderVerbatim'].replace('Haste > Agility', 'Agility > Haste')",
  "leveling orderVerbatim is not a line of the order doc")
expectFail("tiers-swapped", "t=arms['tiers']; t[3], t[4] = t[4], t[3]", "leveling tiers do not match orderVerbatim")
expectFail("tiers-missing", "arms['tiers'].pop()", "leveling tiers do not match orderVerbatim")
expectFail("tiers-merged", "t=arms['tiers']; t[1:3] = [t[1] + t[2]]", "leveling tiers do not match orderVerbatim")
expectFail("doc-sha", "open('" .. DOC .. "','a').write('\\nextra line')", "leveling order doc sha256 mismatch")
expectFail("doc-sha-recorded", "d['orderDoc']['sha256'] = '0' * 64", "leveling order doc sha256 mismatch")
expectFail("page-stat-undeclared",
  "w=[r for r in d['specs'] if r['spec']=='Protection' and r['class']=='Warrior'][0]; w['pageStatsNotOnDocLine'].pop()",
  "leveling page stats not on the doc line")
expectFail("page-len", "arms['pageTiers'].pop()", "leveling verbatim/pageTiers length mismatch")

sh("rm -rf " .. q(tmp))

if failed > 0 then
  io.stderr:write(("gen_leveling_guards_spec: %d of %d check(s) failed\n"):format(failed, count))
  os.exit(1)
end
print(("gen_leveling_guards_spec: ok (%d checks)"):format(count))
