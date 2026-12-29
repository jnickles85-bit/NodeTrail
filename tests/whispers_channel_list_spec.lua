-- whispers_channel_list_spec.lua — Whispers JoinedChannels: GetChannelList()
-- is read as (id, name, disabled) TRIPLES on WoW Forever 1.60.1 (card
-- t_322364ea; wiki API:GetChannelList rev 6808768, Forever-tagged).
--
-- Pins:
--   L1  triple varargs (1,"General",false, 2,"Trade",true, 3,"Layer",false,
--       4,"Guild",false) -> all FOUR names, in order. The old pair loop
--       returned General, Layer (dropped every second channel).
--   L2  disabled-channel rule: `disabled` is a usability flag, never a
--       filter — a disabled channel (Trade=true, or every channel disabled)
--       is still listed, because the checklist is "which JOINED channels to
--       track".
--   L3  legacy varargs PAIRS (id, name) still return every name.
--   L4  the table answer shape still works (entry {id, name}, entry with
--       disabled, id-only entry resolved through GetChannelName).
--   L5  single-channel and empty answers read no phantom entries.
--   L6  missing API / throwing GetChannelList -> {}.
--   L7  a name-missing / empty-name entry falls back to GetChannelName(id),
--       and is skipped when that cannot name it (or throws).
--   L8  BuildRuntime carries the getChannelList injectable, and the global
--       GetChannelList / GetChannelName fallback is used when rt has none.
--
-- Run from the repo root:  lua5.1 tests/whispers_channel_list_spec.lua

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
local function eq(a, b, msg)
  check(a == b, tostring(msg) .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")")
end

local H = dofile(root .. "/tests/support/whispers.lua")
local _, W = H.Load(root)
local Actions = W.Actions
local JoinedChannels = Actions.JoinedChannels

-- Names joined by "|" so one eq compares the whole list in order.
local function joined(names)
  if type(names) ~= "table" then
    return "<not a table>"
  end
  return table.concat(names, "|")
end

-- ── L1: 1.60.1 triple varargs ───────────────────────────────────────────────
local function tripleStub()
  return 1, "General", false, 2, "Trade", true, 3, "Layer", false, 4, "Guild", false
end
local triple = JoinedChannels({ getChannelList = tripleStub })
eq(#triple, 4, "L1. triple GetChannelList returns all four channels")
eq(joined(triple), "General|Trade|Layer|Guild", "L1. triple names in client order")
check(triple[2] == "Trade" and triple[4] == "Guild",
  "L1. the channels the pair loop dropped (Trade, Guild) are present")

-- ── L2: disabled is a usability flag, never a filter ────────────────────────
check(triple[2] == "Trade", "L2. disabled=true (Trade) is still listed")
local allDisabled = JoinedChannels({
  getChannelList = function() return 1, "General", true, 2, "Trade", true end,
})
eq(joined(allDisabled), "General|Trade", "L2. every channel disabled is still listed")
local noneDisabled = JoinedChannels({
  getChannelList = function() return 1, "General", false, 2, "Trade", false end,
})
eq(joined(noneDisabled), "General|Trade", "L2. disabled=false lists both")

-- ── L3: legacy varargs pairs still work ─────────────────────────────────────
local pairs3 = JoinedChannels({
  getChannelList = function() return 1, "General", 2, "Trade", 3, "Layer" end,
})
eq(joined(pairs3), "General|Trade|Layer", "L3. legacy (id, name) pairs return every name")
local pairs2 = JoinedChannels({
  getChannelList = function() return 1, "Trade - City", 2, "General" end,
})
eq(joined(pairs2), "Trade - City|General", "L3. two legacy pairs return both names")

-- ── L4: table answer shape ──────────────────────────────────────────────────
local tableNames = JoinedChannels({
  getChannelList = function()
    return {
      { id = 1, name = "General", disabled = false },
      { id = 2, name = "Trade", disabled = true },
    }
  end,
})
eq(joined(tableNames), "General|Trade", "L4. table of {id, name, disabled} entries reads every name")
local tableIds = JoinedChannels({
  getChannelList = function() return { 1, 2 } end,
  getChannelName = function(id)
    if id == 1 then return 1, "General" end
    return 2, "Trade"
  end,
})
eq(joined(tableIds), "General|Trade", "L4. id-only table entries resolve through GetChannelName")

-- ── L5: single / empty answers ──────────────────────────────────────────────
local oneTriple = JoinedChannels({
  getChannelList = function() return 1, "General", false end,
})
eq(joined(oneTriple), "General", "L5. a single triple returns one name")
local onePair = JoinedChannels({
  getChannelList = function() return 1, "General" end,
})
eq(joined(onePair), "General", "L5. a single pair returns one name")
local emptyAnswer = JoinedChannels({ getChannelList = function() return end })
eq(joined(emptyAnswer), "", "L5. an empty GetChannelList answer returns {}")

-- ── L6: missing / throwing API ──────────────────────────────────────────────
local noApi = JoinedChannels({})
eq(joined(noApi), "", "L6. missing GetChannelList returns {}")
local throwing = JoinedChannels({ getChannelList = function() error("boom") end })
eq(joined(throwing), "", "L6. a throwing GetChannelList returns {}")
local tableThrowName = JoinedChannels({
  getChannelList = function() return 1, "General", false end,
  getChannelName = function() error("nope") end,
})
eq(joined(tableThrowName), "General", "L6. a throwing GetChannelName does not break a named entry")

-- ── L7: name-missing / empty-name entries ───────────────────────────────────
local fallback = JoinedChannels({
  getChannelList = function() return 1, nil, false, 2, "Trade", false end,
  getChannelName = function(id) return id, "General" end,
})
eq(joined(fallback), "General|Trade", "L7. a name-missing triple falls back to GetChannelName(id)")
local unresolved = JoinedChannels({
  getChannelList = function() return 1, nil, false, 2, "Trade", false end,
  getChannelName = function() return 0, nil end,
})
eq(joined(unresolved), "Trade", "L7. an unresolvable name-missing entry is skipped, others kept")
local nameThrow = JoinedChannels({
  getChannelList = function() return 1, nil, false, 2, "Trade", false end,
  getChannelName = function() error("boom") end,
})
eq(joined(nameThrow), "Trade", "L7. a throwing GetChannelName skips the entry without error")
local blankName = JoinedChannels({
  getChannelList = function() return 1, "", false, 2, "Trade", false end,
})
eq(joined(blankName), "Trade", "L7. an empty name is skipped")
local nonNumberId = JoinedChannels({
  getChannelList = function() return "x", nil, false, 2, "Trade", false end,
})
eq(joined(nonNumberId), "Trade", "L7. a nameless entry with a non-number id is skipped")

-- ── L8: runtime wiring + global fallback ────────────────────────────────────
local rt = H.NewRuntime(W, {
  getChannelList = tripleStub,
  getChannelName = function(id) return id, "CH" .. tostring(id) end,
})
eq(joined(Actions.JoinedChannels(rt)), "General|Trade|Layer|Guild",
  "L8. BuildRuntime carries getChannelList into JoinedChannels")

local savedList, savedName = _G.GetChannelList, _G.GetChannelName
_G.GetChannelList = function() return 1, "General", true, 2, "Trade", false end
_G.GetChannelName = function(id) return id, "H" .. tostring(id) end
local okGlobal, viaGlobal = pcall(Actions.JoinedChannels, nil)
_G.GetChannelList, _G.GetChannelName = savedList, savedName
check(okGlobal, "L8. global fallback does not raise")
eq(joined(viaGlobal), "General|Trade", "L8. the global GetChannelList triple answer is read")
local okRtGlobal = JoinedChannels({ getChannelName = function(id) return id, "G" .. tostring(id) end })
eq(joined(okRtGlobal), "", "L8. rt without getChannelList and no global returns {}")

print(("-- whispers_channel_list_spec: %d checks, %d failed"):format(checks, failed))
io.stdout:flush()
if failed > 0 then
  os.exit(1)
end
