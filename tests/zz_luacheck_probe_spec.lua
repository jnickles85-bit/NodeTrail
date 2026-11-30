-- Throwaway diagnostic spec: dump luacheck's whole output as ONE
-- annotation message (newlines escaped), readable from outside the job.
os.execute("luacheck --no-color MightiePack > /tmp/luacheck_out.txt 2>&1")
local parts = {}
local f = io.open("/tmp/luacheck_out.txt", "r")
if f then
  for line in f:lines() do
    line = line:gsub("\27%[[0-9;]*m", ""):gsub("%%", "%%%%"):gsub("\r", "")
    parts[#parts + 1] = line
  end
  f:close()
end
print("::error file=tests/zz_luacheck_probe_spec.lua,line=1::"
  .. table.concat(parts, "%0A"))
print("zz_luacheck_probe_spec: done")
