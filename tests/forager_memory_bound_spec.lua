-- forager_memory_bound_spec.lua — design §6.2/§6.4 / R5: presence,
-- deduped and bounded.
--
-- Jeremy's concern was a database that grows until it lags. This pins
-- the three rules that make that impossible:
--
--   * a find inside the dedupe radius of a known spot is the same spot;
--   * spots per material per zone are hard-capped;
--   * a synthetic loot storm over every material and zone flattens:
--     re-running it adds nothing, and the total never exceeds
--     materials × zones × the cap.
--
-- Fails on unmodified main: Modules/Forager does not exist there.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local pkg = {}
local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

loadFile("Modules/Forager/Data.lua")
loadFile("Modules/Forager/Core.lua")
local FG = pkg.Forager
local D = pkg.ForagerData
check(type(FG) == "table", "pkg.Forager exists")
check(FG.DEDUPE_RADIUS == 0.04, "the dedupe radius is the ruled 0.04")
check(FG.MAX_SPOTS == 12, "the per-zone spot cap is the ruled 12")

ForagerDB = nil

local function spots(name, zone)
  local byZone = FG.FindsFor(name)
  if not byZone or not byZone[zone] then return 0 end
  return #byZone[zone]
end
local function total()
  local n = 0
  for _, byZone in pairs(FG.Store().finds) do
    for _, list in pairs(byZone) do n = n + #list end
  end
  return n
end

-- ── Dedupe: near is the same spot, apart is a new one ──────────────────
check(FG.RecordFind("Peacebloom", { zone = "Westfall", x = 0.50, y = 0.50 }) == true,
  "the first find in a zone records")
check(FG.RecordFind("Peacebloom", { zone = "Westfall", x = 0.51, y = 0.51 }) == false,
  "a find ~0.014 away is inside the radius: the same spot, not stored again")
check(spots("Peacebloom", "Westfall") == 1, "still one spot after the near find")
check(FG.RecordFind("Peacebloom", { zone = "Westfall", x = 0.56, y = 0.50 }) == true,
  "a find 0.06 away is a different spot")
check(spots("Peacebloom", "Westfall") == 2, "two spots now")

-- Without coordinates, the subzone carries the dedupe.
check(FG.RecordFind("Peacebloom", { zone = "Westfall", sub = "Moonbrook" }) == true,
  "a coordinateless find records by subzone")
check(FG.RecordFind("Peacebloom", { zone = "Westfall", sub = "Moonbrook" }) == false,
  "the same subzone again is the same spot")
check(FG.RecordFind("Peacebloom", { zone = "Westfall", sub = "Sentinel Hill" }) == true,
  "a different subzone is a different spot")

-- ── The cap: a zone's spots stop at 12 ─────────────────────────────────
for i = 1, 12 do
  local x = 0.02 + (i - 1) * 0.05
  FG.RecordFind("Linen Cloth", { zone = "Westfall", x = x, y = 0.90 })
end
check(spots("Linen Cloth", "Westfall") == 12,
  "twelve spread finds fill the zone to the cap (got " .. spots("Linen Cloth", "Westfall") .. ")")
check(FG.RecordFind("Linen Cloth", { zone = "Westfall", x = 0.95, y = 0.10 }) == false,
  "a thirteenth distinct spot is refused: the cap holds")
check(spots("Linen Cloth", "Westfall") == 12, "still twelve")

-- ── The storm flattens ─────────────────────────────────────────────────
local zones = {}
for _, mat in ipairs(D.Materials) do
  for _, z in ipairs(mat.zones or {}) do zones[z] = true end
end
zones["Nowhere Land"] = true
local zoneList = {}
for z in pairs(zones) do zoneList[#zoneList + 1] = z end

local function storm()
  local added = 0
  for _, mat in ipairs(D.Materials) do
    for _, zone in ipairs(zoneList) do
      for i = 1, 20 do
        if FG.RecordFind(mat.name, { zone = zone, x = (i * 0.049) % 1, y = (i * 0.031) % 1 }) then
          added = added + 1
        end
      end
    end
  end
  return added
end

storm()
local afterFirst = total()
local ceiling = #D.Materials * #zoneList * FG.MAX_SPOTS
check(afterFirst <= ceiling,
  "the storm's total is under the structural ceiling (" .. afterFirst .. " <= " .. ceiling .. ")")
check(storm() == 0, "a second identical storm adds nothing: growth has flattened")
check(total() == afterFirst, "the total is unchanged after the second storm")

if failed == 0 then
  print("forager_memory_bound_spec: ok")
else
  print(("forager_memory_bound_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
