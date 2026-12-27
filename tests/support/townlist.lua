-- tests/support/townlist.lua — the loader the TownList specs share.
--
-- Loads MightiePack/Modules/TownList/TownList_Parse.lua and TownList_Engine.lua
-- into a fresh package table, exactly the contract the client gives them
-- (`local addonName, pkg = ...`). Nothing else is stubbed: the engine is pure
-- Lua and must never touch a client global, so a missing global reads as nil
-- on purpose.

local H = {}

H.FILES = {
  "TownList_Parse.lua",
  "TownList_Engine.lua",
}

-- A bare standard-library environment — no WoW globals at all. The zero-WoW
-- pin loads the two files with setfenv(chunk, H.SandboxEnv()) and exercises
-- them, proving the engine never reaches for a client global.
function H.SandboxEnv()
  return {
    assert = assert,
    error = error,
    ipairs = ipairs,
    math = math,
    next = next,
    os = os,
    pairs = pairs,
    pcall = pcall,
    select = select,
    string = string,
    table = table,
    tonumber = tonumber,
    tostring = tostring,
    type = type,
    unpack = unpack,
  }
end

-- Returns pkg, T (pkg.TownList). opts.sandbox loads under H.SandboxEnv().
function H.Load(root, opts)
  local pkg = { addonName = "MightiePack" }
  local env = opts and opts.sandbox and H.SandboxEnv() or nil
  for _, name in ipairs(H.FILES) do
    local path = root .. "/MightiePack/Modules/TownList/" .. name
    local chunk, err = loadfile(path)
    assert(chunk, "loadfile(" .. path .. "): " .. tostring(err))
    if env then
      setfenv(chunk, env)
    end
    local ok, runErr = pcall(chunk, "MightiePack", pkg)
    assert(ok, "load " .. path .. ": " .. tostring(runErr))
  end
  return pkg, pkg.TownList
end

-- The Card 2 files: the adapter (client reads), the runtime and the window.
-- H.Load above stays the Card 1 contract (Parse + Engine only, zero WoW
-- globals); these helpers load the rest for the adapter / core / window specs.
H.MODULE_FILES = {
  "TownList_Parse.lua",
  "TownList_Engine.lua",
  "TownList_Adapter.lua",
  "TownList_Core.lua",
}

--- Loads `files` (default H.MODULE_FILES — the window is loaded only by the
--- window spec, which installs the fake client and Theme.lua first) into a
--- fresh pkg whose Print collects into pkg.printed. No client emulator: the
--- adapter reads rawget(_G, ...) at call time, so a spec installs only the
--- globals its scenario answers.
function H.LoadModule(root, opts)
  opts = opts or {}
  local pkg = { addonName = "MightiePack", printed = {} }
  pkg.Print = function(msg)
    pkg.printed[#pkg.printed + 1] = tostring(msg)
  end
  for _, name in ipairs(opts.files or H.MODULE_FILES) do
    local path = root .. "/MightiePack/Modules/TownList/" .. name
    local chunk, err = loadfile(path)
    assert(chunk, "loadfile(" .. path .. "): " .. tostring(err))
    local ok, runErr = pcall(chunk, "MightiePack", pkg)
    assert(ok, "load " .. path .. ": " .. tostring(runErr))
  end
  return pkg, pkg.TownList
end

return H
