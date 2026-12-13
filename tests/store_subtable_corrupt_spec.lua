-- store_subtable_corrupt_spec.lua — audit F6 / Tinker C11 / Hark
-- S3-08: the sub-table _corrupt discipline.
--
-- THE DISCIPLINE (root stores, round 2): when a SavedVariables
-- value is not the table the code expects, the bad value is KEPT
-- under the store's _corrupt key, one chat line says where it went,
-- and only then is the field reset. Nothing vanishes silently.
--
-- THE DEFECT. That discipline covered the ROOTS (MightiePackDB
-- itself, ForagerDB itself) but not the sub-tables inside them:
-- MightiePackDB.modules, ForagerDB.finds, the Sources store's
-- wholesale table and its seen / observed sub-tables, and the
-- three feature-settings sub-tables (lootRoll, questRewards,
-- xpOverlay) were each replaced with a fresh table in silence —
-- the module toggles, the remembered finds, the recorded sources
-- and the feature toggles vanished without a trace or a word.
--
-- Each section below drives one site with a non-table sub-key and
-- requires all three parts of the discipline: the value kept under
-- _corrupt keyed by its field name, the chat line naming where it
-- was kept, and the field reset to a working table. On the base
-- code every section fails the first two parts (silent replace).
--
-- Run from the repo root:  lua5.1 tests/store_subtable_corrupt_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

-- Chat capture for Core.lua's own pkg.Print (it writes through
-- DEFAULT_CHAT_FRAME), and a recorder Print for module pkgs.
local chat = {}
DEFAULT_CHAT_FRAME = {
  AddMessage = function(_, m) chat[#chat + 1] = tostring(m) end,
}
local function chatHas(needle)
  for _, line in ipairs(chat) do
    if line:find(needle, 1, true) then return true end
  end
  return false
end

SlashCmdList = {}
GetAddOnMetadata = function(_, field)
  if field == "Version" then return "@project-version@" end
  if field == "Interface" then return "16001" end
  return nil
end
_G.time = function() return 1000000000 end
_G.date = function(fmt, t) return os.date(fmt, t) end

local function loadInto(path, pkg)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

local function recorder()
  local lines = {}
  return {
    lines = lines,
    Print = function(line) lines[#lines + 1] = tostring(line) end,
    has = function(needle)
      for _, line in ipairs(lines) do
        if line:find(needle, 1, true) then return true end
      end
      return false
    end,
  }
end

-- ── S1: MightiePackDB.modules (pkg.GetSettings) ──────────────────────
do
  local pkg = {}
  loadInto("Core.lua", pkg)
  check(type(pkg.GetSettings) == "function", "S1 premise: Core loads")

  chat = {}
  MightiePackDB = { modules = "junk-modules" }
  local s = pkg.GetSettings()
  check(type(s) == "table" and type(s._corrupt) == "table"
      and s._corrupt.modules == "junk-modules",
    "S1: a non-table modules sub-key is kept under _corrupt.modules")
  check(type(s.modules) == "table",
    "S1: the modules sub-table is reset to a working table")
  check(chatHas("_corrupt.modules"),
    "S1: one chat line names where the value was kept")

  -- Lossless when _corrupt already holds a scalar: the old kept
  -- value moves under .kept rather than being overwritten.
  chat = {}
  MightiePackDB = { _corrupt = "earlier-value", modules = "junk-again" }
  local s2 = pkg.GetSettings()
  check(type(s2._corrupt) == "table" and s2._corrupt.kept == "earlier-value"
      and s2._corrupt.modules == "junk-again",
    "S1: an existing scalar _corrupt is wrapped, not overwritten")
end

-- ── S2: ForagerDB.finds (FG.Store) ───────────────────────────────────
do
  local rec = recorder()
  local pkg = { Print = rec.Print }
  loadInto("Modules/Forager/Data.lua", pkg)
  loadInto("Modules/Forager/Core.lua", pkg)
  local FG = pkg.Forager
  check(type(FG) == "table" and type(FG.Store) == "function",
    "S2 premise: the Forager core loads")

  ForagerDB = { finds = "junk-finds" }
  local store = FG.Store()
  check(type(store._corrupt) == "table" and store._corrupt.finds == "junk-finds",
    "S2: a non-table finds sub-key is kept under _corrupt.finds")
  check(type(store.finds) == "table", "S2: finds is reset to a working table")
  check(rec.has("_corrupt.finds"),
    "S2: one chat line names where the value was kept")
end

-- ── S3: the Sources store (wholesale, seen, observed) ────────────────
do
  local rec = recorder()
  local pkg = { Print = rec.Print }
  loadInto("Modules/Sources/Data.lua", pkg)
  loadInto("Modules/Sources/Core.lua", pkg)
  local SRC = pkg.Sources
  check(type(SRC) == "table" and type(SRC.Stats) == "function",
    "S3 premise: the Sources core loads")

  MightiePackDB = { sources = "junk-sources" }
  SRC.Stats()
  check(type(MightiePackDB._corrupt) == "table"
      and MightiePackDB._corrupt.sources == "junk-sources",
    "S3: a non-table sources store is kept under _corrupt.sources")
  check(type(MightiePackDB.sources) == "table",
    "S3: the sources store is rebuilt as a table")
  check(rec.has("_corrupt.sources"),
    "S3: one chat line names where the value was kept")

  MightiePackDB = { sources = { seen = "junk-seen", observed = {} } }
  SRC.Stats()
  local s = MightiePackDB.sources
  check(type(s._corrupt) == "table" and s._corrupt.seen == "junk-seen",
    "S3: a non-table seen sub-key is kept under sources._corrupt.seen")
  check(type(s.seen) == "table", "S3: seen is reset to a working table")
  check(rec.has("_corrupt.seen"),
    "S3: one chat line names where the seen value was kept")

  MightiePackDB = { sources = { seen = {}, observed = "junk-observed" } }
  SRC.Stats()
  local s2 = MightiePackDB.sources
  check(type(s2._corrupt) == "table" and s2._corrupt.observed == "junk-observed",
    "S3: a non-table observed sub-key is kept under sources._corrupt.observed")
  check(type(s2.observed) == "table" and type(s2.observed.events) == "number",
    "S3: observed is reset and its counters are seeded")
  check(rec.has("_corrupt.observed"),
    "S3: one chat line names where the observed value was kept")
end

-- ── S4–S6: the feature-settings sub-tables ───────────────────────────
-- Each feature's settings reader runs through the real
-- pkg.GetSettings, so the sub-key under test is the one saved in
-- MightiePackDB itself.
local function featureSection(tag, path, attach, key)
  local pkg = {}
  loadInto("Core.lua", pkg)
  loadInto(path, pkg)
  local mod = pkg[attach]
  check(type(mod) == "table" and type(mod.Enabled) == "function",
    tag .. " premise: " .. path .. " loads and exposes Enabled")
  if type(mod) ~= "table" or type(mod.Enabled) ~= "function" then return end
  chat = {}
  MightiePackDB = { [key] = "junk-" .. key }
  local on = mod.Enabled()
  check(on == true, tag .. ": the feature still defaults on after the reset")
  check(type(MightiePackDB._corrupt) == "table"
      and MightiePackDB._corrupt[key] == "junk-" .. key,
    tag .. ": a non-table " .. key .. " sub-key is kept under _corrupt." .. key)
  check(type(MightiePackDB[key]) == "table"
      and MightiePackDB[key].enabled == true,
    tag .. ": the " .. key .. " sub-table is reset and seeded")
  check(chatHas("_corrupt." .. key),
    tag .. ": one chat line names where the value was kept")
end

featureSection("S4", "Modules/LootRoll/Core.lua", "LootRoll", "lootRoll")
featureSection("S5", "Modules/QuestRewards/Core.lua", "QuestRewards", "questRewards")
featureSection("S6", "Modules/XpOverlay/Core.lua", "XpOverlay", "xpOverlay")

if failed > 0 then
  io.stderr:write(("store_subtable_corrupt_spec: %d of %d failed\n"):format(failed, checks))
  os.exit(1)
end
print(("store_subtable_corrupt_spec: %d checks ok"):format(checks))
