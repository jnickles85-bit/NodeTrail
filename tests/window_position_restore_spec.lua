-- window_position_restore_spec.lua — the saved window position must restore
-- in the spot it was saved from (Jeremy's report, Dec 7, 2026; confirmed in
-- the code the same day).
--
-- W.SavePosition stores the frame's GetLeft()/GetTop() — screen coordinates
-- measured from the BOTTOM-left of the screen — under the add-only keys
-- { left, top }. The restore used to anchor with
-- SetPoint("TOPLEFT", parent, "TOPLEFT", left, top), which reads that top
-- value as an offset DOWN from the top edge: the window came back displaced
-- by (screen height - top) vertically. The restore now anchors the same
-- saved values against the parent's BOTTOMLEFT, which is the origin the
-- values were measured from.
--
-- window_tabs_spec pins the save half (the keys are written, and only those
-- keys). This spec pins the RESTORE half: a save that already carries a
-- position, a fresh window build, and the exact anchor the build lays down.
--
-- Fails on unmodified main: the restore's relative point is "TOPLEFT", not
-- "BOTTOMLEFT".

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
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

-- The client's load list, exactly as the client runs it (the same build
-- window_version_fit_spec drives).
local tocPath = root .. "/MightiePack/MightiePack.toc"
local toc = assert(io.open(tocPath, "r"), "cannot open " .. tocPath)
local tocText = toc:read("*a")
toc:close()
local files = {}
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then files[#files + 1] = t end
end
check(#files > 0, "the TOC lists files")

C_AddOns = {
  GetAddOnMetadata = function(_, field)
    if field == "Version" then return "v0.3.78" end
    return nil
  end,
}
GetAddOnMetadata = nil

-- A save that already carries a dragged position: left 120, top 900, in the
-- GetLeft()/GetTop screen coordinates SavePosition writes (origin at the
-- screen's bottom-left).
MightiePackDB = {
  modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0,
  windowPos = { left = 120, top = 900 },
}
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local pkg = {}
_G.MightiePack = pkg
for _, f in ipairs(files) do
  if f:match("%.lua$") then -- harness: skip non-.lua TOC entries (client loads .xml)
    local chunk, err = loadfile(root .. "/MightiePack/" .. f)
    check(chunk ~= nil, "loadfile " .. f .. ": " .. tostring(err))
    if chunk then
      local ok, e = pcall(chunk, "MightiePack", pkg)
      check(ok, "load " .. f .. ": " .. tostring(e))
    end
  end
end
local W = pkg.Window
check(type(W) == "table", "the window loaded")

if type(W) == "table" then
  -- The read half: the saved values come back exactly as stored, under the
  -- same keys (SavedVariables are add-only — no migration, no new keys).
  local left, top = W.SavedPosition()
  check(left == 120 and top == 900,
    "the saved position reads back as 120, 900 (got "
    .. tostring(left) .. ", " .. tostring(top) .. ")")

  local ok, frame = pcall(W.Frame)
  check(ok and type(frame) == "table", "the window frame is created")

  if type(frame) == "table" then
    -- The restore is the build's FIRST anchor on the window frame (the same
    -- slot window_tabs_spec finds the centred default in when no position
    -- is saved).
    local p = frame.points and frame.points[1]
    check(type(p) == "table", "the build anchored the window frame")
    if type(p) == "table" then
      check(p[1] == "TOPLEFT",
        "the restore anchors the frame's TOPLEFT (got " .. tostring(p[1]) .. ")")
      check(p[2] == UIParent,
        "the restore anchors against UIParent (the screen-origin parent)")
      check(p[3] == "BOTTOMLEFT",
        "the restore's relative point is BOTTOMLEFT — the origin GetLeft/GetTop "
        .. "measure from (got " .. tostring(p[3]) .. ")")
      check(p[4] == 120 and p[5] == 900,
        "the restore replays the saved offsets unchanged, 120 and 900 (got "
        .. tostring(p[4]) .. ", " .. tostring(p[5]) .. ")")
    end
  end

  -- The build read the save; it did not rewrite it.
  check(type(MightiePackDB.windowPos) == "table"
    and MightiePackDB.windowPos.left == 120 and MightiePackDB.windowPos.top == 900,
    "the saved position survives the build untouched")
  local posKeys = 0
  for _ in pairs(MightiePackDB.windowPos) do posKeys = posKeys + 1 end
  check(posKeys == 2, "the position row still holds exactly { left, top } (got "
    .. tostring(posKeys) .. " keys)")
end

if failed == 0 then
  print("window_position_restore_spec: ok")
else
  print(("window_position_restore_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
