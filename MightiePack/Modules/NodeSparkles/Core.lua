-- MightiePack Node Sparkles — sparkles at the herb or ore node in reach
-- (Interface 16001).
--
-- Addons cannot list game objects or draw in the 3D world. What the client
-- DOES give us is soft interact targeting: the herb or vein your Interact key
-- would pick becomes the "softinteract" unit, and with the nameplate CVar on
-- it gets a nameplate. This module draws its sparkles on that nameplate, so:
--
--   * one node at a time — the one in front of you, within the interact
--     range (asked for at 15 yards; the client clamps it to what it allows);
--   * herbs and ore only — the soft target must be a GameObject whose name is
--     a known herb, or a mining node (… Vein / … Deposit);
--   * and only nodes this character can actually harvest (owner ruling,
--     Dec 26, 2026): the gathering profession must be known and its rank
--     must meet the node's requirement. Anything unknown — a node's
--     requirement, or the character's professions themselves — fails
--     OPEN, so new content never goes dark by accident;
--   * nothing in the world is revealed that the client was not already
--     offering to the Interact key.
--
-- CVars: on Enable the player's own values are saved under
-- MightiePackDB.nodeSparkles.savedCVars BEFORE anything is written. Turning
-- the module off reloads the UI (Options' disable popup); on that load the
-- module is off, finds the saved values and puts them back. Nothing else in
-- the pack writes these CVars.
--
-- Zero-taint rules (same as Calm UI): never write fields onto Blizzard's plate
-- frames, never reparent them, skip forbidden plates, do no frame work in
-- combat. Our sparkle frame is our own, parented to UIParent and only
-- ANCHORED to the plate.

local _, pkg = ...

local NS = {}
pkg.NodeSparkles = NS

NS.UNIT = "softinteract"

-- Blizzard's own gathering-node sparkle art
-- (world/skillactivated/tradeskillnodes/sparkle.blp), with a stock star as
-- the fallback when the client refuses the file ID.
NS.TEXTURE_ID = 984391
NS.TEXTURE_FALLBACK = "Interface\\Cooldown\\star4"

-- The CVars this module writes, and the value it wants for each. A CVar the
-- client does not have is skipped (GetCVar answers nil), never invented.
NS.CVARS = {
  { name = "SoftTargetInteract",          want = "3" },  -- always on (keyboard + mouse)
  { name = "SoftTargetInteractRange",     want = "15" }, -- yards; the client clamps
  { name = "SoftTargetInteractArc",       want = "2" },  -- widest pick arc
  { name = "SoftTargetNameplateInteract", want = "1" },  -- the plate we draw on
}

NS.DEFAULTS = {
  herbs = true,
  ore = true,
  herbColor = { 0.35, 1.00, 0.45 },
  oreColor = { 1.00, 0.62, 0.20 },
  count = 10,         -- sparkles per node
  size = 1.0,         -- scale
  height = 0,         -- pixels from the plate's base
  hideInCombat = true,
  hideInInstances = true,
}

-- Mining nodes by name ending. Covers every Classic node (Copper Vein …
-- Rich Thorium Vein, Iron/Mithril/Truesilver/Dark Iron Deposit, Incendicite
-- Mineral Vein, Lesser Bloodstone Deposit, Ooze Covered … Vein).
NS.ORE_SUFFIXES = { " Vein", " Deposit" }

-- Herb nodes share the herb's name. Forager's floor data carries the full
-- Classic herb ladder; this list is only the fallback when it is missing.
NS.HERB_FALLBACK = {
  "Peacebloom", "Silverleaf", "Earthroot", "Mageroyal", "Briarthorn",
  "Stranglekelp", "Bruiseweed", "Wild Steelbloom", "Grave Moss", "Kingsblood",
  "Liferoot", "Fadeleaf", "Goldthorn", "Khadgar's Whisker", "Wintersbite",
  "Firebloom", "Purple Lotus", "Arthas' Tears", "Sungrass", "Blindweed",
  "Ghost Mushroom", "Gromsblood", "Golden Sansam", "Dreamfoil",
  "Mountain Silversage", "Plaguebloom", "Icecap", "Black Lotus",
}

-- The gathering profession each kind asks for — the same mapping as
-- Forager's FG.GATHER_PROF (herb/ore are the kinds this module draws).
NS.PROF_FOR_KIND = { herb = "Herbalism", ore = "Mining" }

-- Ore nodes Forager's floor carries no material row for, keyed by the
-- node's core name (see oreCore), with their Classic requirements:
-- Dark Iron Deposit asks 230, Incendicite Mineral Vein 65, Lesser
-- Bloodstone Deposit 75. Anything not listed here or in Forager's data
-- is an unknown requirement and fails open.
NS.ORE_REQ_EXTRA = {
  ["Dark Iron"] = 230,
  ["Incendicite"] = 65,
  ["Lesser Bloodstone"] = 75,
}

NS._enabled = false
NS._frame = nil
NS._eventFrame = nil
NS._kind = nil
NS._herbSet = nil
NS._reqMaps = nil

-- ── helpers ──────────────────────────────────────────────────────────────

local function isSecret(v)
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function safeCall(globalName, ...)
  local fn = rawget(_G, globalName)
  if type(fn) ~= "function" then return false, nil end
  return pcall(fn, ...)
end

local function inCombat()
  if type(pkg.InCombat) == "function" then
    return pkg.InCombat() == true
  end
  return false
end

local function readCVar(name)
  local cv = rawget(_G, "C_CVar")
  if type(cv) == "table" and type(cv.GetCVar) == "function" then
    local ok, v = pcall(cv.GetCVar, name)
    if ok then return v end
  end
  local ok, v = safeCall("GetCVar", name)
  if ok then return v end
  return nil
end

local function writeCVar(name, value)
  local cv = rawget(_G, "C_CVar")
  if type(cv) == "table" and type(cv.SetCVar) == "function" then
    local ok = pcall(cv.SetCVar, name, value)
    if ok then return true end
  end
  local ok = safeCall("SetCVar", name, value)
  return ok
end

-- ── settings ─────────────────────────────────────────────────────────────

function NS.GetConfig()
  local db = type(pkg.GetSettings) == "function" and pkg.GetSettings() or nil
  if type(db) ~= "table" then return nil end
  if db.nodeSparkles ~= nil and type(db.nodeSparkles) ~= "table" then
    -- Same discipline as the other stores: keep the bad value, say so, reset.
    local bad = db.nodeSparkles
    db.nodeSparkles = {}
    if type(db._corrupt) == "table" then
      db._corrupt.nodeSparkles = bad
    elseif db._corrupt == nil then
      db._corrupt = { nodeSparkles = bad }
    else
      db._corrupt = { kept = db._corrupt, nodeSparkles = bad }
    end
    if type(pkg.Print) == "function" then
      pkg.Print("MightiePackDB.nodeSparkles was not a table; kept under "
        .. "MightiePackDB._corrupt.nodeSparkles and reset.")
    end
  end
  if type(db.nodeSparkles) ~= "table" then db.nodeSparkles = {} end
  local cfg = db.nodeSparkles
  for k, v in pairs(NS.DEFAULTS) do
    if cfg[k] == nil or type(cfg[k]) ~= type(v) then
      if type(v) == "table" then
        cfg[k] = { v[1], v[2], v[3] }
      else
        cfg[k] = v
      end
    end
  end
  return cfg
end

-- ── CVars: save once, set, restore ───────────────────────────────────────

function NS.ApplyCVars()
  local cfg = NS.GetConfig()
  if type(cfg) ~= "table" then return false end
  -- Save the player's own values only if nothing is saved yet: a second
  -- Enable (or a crash between Enable and restore) must not save OUR values
  -- as theirs.
  if type(cfg.savedCVars) ~= "table" then
    local saved = {}
    for _, c in ipairs(NS.CVARS) do
      local v = readCVar(c.name)
      if v ~= nil and not isSecret(v) then saved[c.name] = tostring(v) end
    end
    cfg.savedCVars = saved
  end
  local wrote = 0
  for _, c in ipairs(NS.CVARS) do
    if cfg.savedCVars[c.name] ~= nil then
      if writeCVar(c.name, c.want) then wrote = wrote + 1 end
    end
  end
  return wrote > 0
end

function NS.RestoreCVars()
  local cfg = NS.GetConfig()
  if type(cfg) ~= "table" or type(cfg.savedCVars) ~= "table" then return false end
  for name, v in pairs(cfg.savedCVars) do
    writeCVar(name, v)
  end
  cfg.savedCVars = nil
  return true
end

-- ── what is the soft target? ─────────────────────────────────────────────

local function herbSet()
  if NS._herbSet then return NS._herbSet end
  local set = {}
  local D = pkg.ForagerData
  if type(D) == "table" and type(D.Materials) == "table" then
    for _, m in ipairs(D.Materials) do
      if type(m) == "table" and m.kind == "herb" and type(m.name) == "string" then
        set[m.name] = true
      end
    end
  end
  for _, n in ipairs(NS.HERB_FALLBACK) do set[n] = true end
  NS._herbSet = set
  return set
end

--- "herb", "ore" or nil for a node name.
function NS.KindForName(name)
  if type(name) ~= "string" or name == "" or isSecret(name) then return nil end
  if herbSet()[name] then return "herb" end
  for _, suffix in ipairs(NS.ORE_SUFFIXES) do
    if #name > #suffix and name:sub(-#suffix) == suffix then return "ore" end
  end
  return nil
end

-- ── can this character harvest it? ───────────────────────────────────────

-- A vein's core name: "Ooze Covered Rich Thorium Vein" -> "Thorium",
-- "Incendicite Mineral Vein" -> "Incendicite", "Dark Iron Deposit" ->
-- "Dark Iron". Forager's ore materials are keyed by item ("Thorium
-- Ore"); the core is the shared stem.
local function oreCore(name)
  local core = name:gsub(" Vein$", ""):gsub(" Deposit$", "")
  local prev
  repeat
    prev = core
    core = core:gsub("^Rich ", ""):gsub("^Small ", ""):gsub("^Ooze Covered ", "")
  until core == prev
  core = core:gsub(" Mineral$", "")
  return core
end

-- Requirement maps from Forager's floor data, which carries the
-- gathering skill per material (`skill` in Modules/Forager/Data.lua):
-- herbs keyed by node name (a herb node's name IS the herb), ore keyed
-- by core name. Built once; the data is static for the session.
local function requirementMaps()
  if NS._reqMaps then return NS._reqMaps end
  local herb, ore = {}, {}
  local D = pkg.ForagerData
  if type(D) == "table" and type(D.Materials) == "table" then
    for _, m in ipairs(D.Materials) do
      if type(m) == "table" and type(m.name) == "string"
        and type(m.skill) == "number" then
        if m.kind == "herb" then
          herb[m.name] = m.skill
        elseif m.kind == "ore" then
          ore[(m.name:gsub(" Ore$", ""))] = m.skill
        end
      end
    end
  end
  for core, req in pairs(NS.ORE_REQ_EXTRA) do
    if ore[core] == nil then ore[core] = req end
  end
  NS._reqMaps = { herb = herb, ore = ore }
  return NS._reqMaps
end

--- The gathering skill a node asks for, or nil when unknown.
function NS.RequirementFor(kind, name)
  if type(name) ~= "string" then return nil end
  local maps = requirementMaps()
  if kind == "herb" then return maps.herb[name] end
  if kind == "ore" then return maps.ore[oreCore(name)] end
  return nil
end

-- A profession read is only possible when one of the two API surfaces
-- Forager's read is built on exists (the modern GetProfessions pair, or
-- the legacy skill-line pair it falls back to). With neither, there is
-- no read to trust — the caller fails open.
local function professionsReadable()
  if type(rawget(_G, "GetProfessions")) == "function"
    and type(rawget(_G, "GetProfessionInfo")) == "function" then
    return true
  end
  if type(rawget(_G, "GetNumSkillLines")) == "function"
    and type(rawget(_G, "GetSkillLineInfo")) == "function" then
    return true
  end
  return false
end

--- The character's professions { [name] = rank } through Forager's read
--- — the pack's one profession surface (FG.Professions, cached there
--- and refreshed on SKILL_LINES_CHANGED). Returns nil when no read is
--- possible at all; the caller fails open on nil.
function NS.PlayerProfessions()
  local FG = pkg.Forager
  if type(FG) ~= "table" or type(FG.Professions) ~= "function" then
    return nil
  end
  if not professionsReadable() then return nil end
  local ok, profs = pcall(FG.Professions)
  if not ok or type(profs) ~= "table" then return nil end
  return profs
end

--- Ask Forager to re-read the character's professions (its cache is
--- the one truth; this module keeps no second copy).
function NS.RefreshProfessions()
  local FG = pkg.Forager
  if type(FG) == "table" and type(FG.RefreshProfessions) == "function" then
    pcall(FG.RefreshProfessions)
  end
end

--- Owner ruling (Dec 26, 2026): sparkles only on nodes this character
--- can harvest. Known-unharvestable hides — no gathering profession, or
--- a rank below the node's requirement. Anything unknown fails OPEN:
--- an unlisted node's requirement, an unreadable profession read, a
--- rank the client will not show. New content never goes dark.
function NS.CanHarvest(kind, name)
  local req = NS.RequirementFor(kind, name)
  if req == nil then return true end
  local profName = NS.PROF_FOR_KIND[kind]
  if profName == nil then return true end
  local profs = NS.PlayerProfessions()
  if profs == nil then return true end
  local rank = profs[profName]
  if rank == nil then return false end -- read worked; profession absent
  if isSecret(rank) then return true end
  rank = tonumber(rank)
  if rank == nil then return true end
  return rank >= req
end

--- The kind of the current soft interact target, or nil. NPCs, players and
--- corpses are not nodes: only a GameObject GUID passes. Second return
--- is the node's name (nil when there is no kind).
function NS.CurrentKind()
  local okE, exists = safeCall("UnitExists", NS.UNIT)
  if not okE or isSecret(exists) or not exists then return nil end
  local okG, guid = safeCall("UnitGUID", NS.UNIT)
  if not okG or type(guid) ~= "string" or isSecret(guid) then return nil end
  if guid:sub(1, 10) ~= "GameObject" then return nil end
  local okN, name = safeCall("UnitName", NS.UNIT)
  if not okN then return nil end
  local kind = NS.KindForName(name)
  if not kind then return nil end
  return kind, name
end

local function inInstance()
  local ok, inside = safeCall("IsInInstance")
  return ok and not isSecret(inside) and inside == true
end

-- ── the sparkle frame ────────────────────────────────────────────────────

local function animate(frame, elapsed)
  frame._t = (frame._t or 0) + (elapsed or 0)
  local t = frame._t
  local sprites = frame._sprites or {}
  local n = frame._count or #sprites
  local scale = frame._scale or 1
  for i, tex in ipairs(sprites) do
    if i <= n then
      local phase = (i - 1) / n * 2 * math.pi
      local a = phase + t * 0.9
      -- A flat ring around the base (wider than tall reads as ground level),
      -- each sparkle bobbing up and twinkling on its own beat.
      local x = math.cos(a) * 22 * scale
      local y = math.sin(a) * 7 * scale + (math.sin(t * 2.3 + phase * 3) + 1) * 5 * scale
      local tw = 0.35 + 0.65 * math.abs(math.sin(t * 3.1 + phase * 2))
      local sz = (9 + 5 * math.abs(math.sin(t * 1.7 + phase))) * scale
      tex:ClearAllPoints()
      tex:SetPoint("CENTER", frame, "CENTER", x, y)
      tex:SetSize(sz, sz)
      tex:SetAlpha(tw)
      tex:Show()
    else
      tex:Hide()
    end
  end
end

local function ensureFrame()
  if NS._frame then return NS._frame end
  local cf = rawget(_G, "CreateFrame")
  if type(cf) ~= "function" then return nil end
  local ok, f = pcall(cf, "Frame", nil, rawget(_G, "UIParent"))
  if not ok or type(f) ~= "table" then return nil end
  pcall(f.SetSize, f, 60, 30)
  pcall(f.SetFrameStrata, f, "BACKGROUND")
  f._sprites = {}
  for i = 1, 16 do
    local okT, tex = pcall(f.CreateTexture, f, nil, "OVERLAY")
    if okT and type(tex) == "table" then
      if type(tex.SetTexture) == "function" then
        local okS, res = pcall(tex.SetTexture, tex, NS.TEXTURE_ID)
        if not okS or res == false then pcall(tex.SetTexture, tex, NS.TEXTURE_FALLBACK) end
      end
      if type(tex.SetBlendMode) == "function" then pcall(tex.SetBlendMode, tex, "ADD") end
      pcall(tex.Hide, tex)
      f._sprites[i] = tex
    end
  end
  pcall(f.Hide, f)
  if type(f.SetScript) == "function" then
    -- OnUpdate only runs while the frame is shown, i.e. only while a node is
    -- the soft target. No node, no per-frame work.
    pcall(f.SetScript, f, "OnUpdate", animate)
  end
  NS._frame = f
  return f
end

function NS.Hide()
  NS._kind = nil
  local f = NS._frame
  if f then
    pcall(f.Hide, f)
    pcall(f.ClearAllPoints, f)
  end
end

--- Re-read the soft target and show or hide the sparkles. Returns what it
--- did, for the spec: "off", "combat", "instance", "none", "noplate",
--- "skip" (that kind is turned off), "cant" (this character cannot
--- harvest it) or "herb"/"ore".
function NS.Refresh()
  if not NS._enabled then NS.Hide(); return "off" end
  local cfg = NS.GetConfig()
  if type(cfg) ~= "table" then NS.Hide(); return "off" end
  if cfg.hideInCombat and inCombat() then NS.Hide(); return "combat" end
  if cfg.hideInInstances and inInstance() then NS.Hide(); return "instance" end

  local kind, name = NS.CurrentKind()
  if not kind then NS.Hide(); return "none" end
  if (kind == "herb" and not cfg.herbs) or (kind == "ore" and not cfg.ore) then
    NS.Hide(); return "skip"
  end
  if not NS.CanHarvest(kind, name) then NS.Hide(); return "cant" end

  local cnp = rawget(_G, "C_NamePlate")
  if type(cnp) ~= "table" or type(cnp.GetNamePlateForUnit) ~= "function" then
    NS.Hide(); return "noplate"
  end
  local okP, plate = pcall(cnp.GetNamePlateForUnit, NS.UNIT)
  if not okP or type(plate) ~= "table" then NS.Hide(); return "noplate" end
  if type(plate.IsForbidden) == "function" then
    local okF, forbidden = pcall(plate.IsForbidden, plate)
    if not okF or forbidden then NS.Hide(); return "noplate" end
  end

  local f = ensureFrame()
  if not f then return "noplate" end
  local col = kind == "herb" and cfg.herbColor or cfg.oreColor
  local count = math.max(1, math.min(16, math.floor(tonumber(cfg.count) or 10)))
  f._count = count
  f._scale = math.max(0.3, math.min(3, tonumber(cfg.size) or 1))
  for _, tex in ipairs(f._sprites) do
    if type(tex.SetVertexColor) == "function" then
      pcall(tex.SetVertexColor, tex, col[1] or 1, col[2] or 1, col[3] or 1)
    end
  end
  pcall(f.ClearAllPoints, f)
  pcall(f.SetPoint, f, "CENTER", plate, "BOTTOM", 0, tonumber(cfg.height) or 0)
  pcall(f.Show, f)
  NS._kind = kind
  return kind
end

-- ── lifecycle ────────────────────────────────────────────────────────────

local EVENTS = {
  "PLAYER_SOFT_INTERACT_CHANGED",
  "NAME_PLATE_UNIT_ADDED",
  "NAME_PLATE_UNIT_REMOVED",
  "PLAYER_REGEN_DISABLED",
  "PLAYER_REGEN_ENABLED",
  "PLAYER_ENTERING_WORLD",
  "SKILL_LINES_CHANGED",
}

local function onEvent(_, event)
  if not NS._enabled then return end
  if event == "SKILL_LINES_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
    -- A skill-up can make the node in front of you harvestable; keep
    -- Forager's profession cache (the read CanHarvest consults) fresh.
    NS.RefreshProfessions()
  end
  if event == "PLAYER_REGEN_DISABLED" then
    local cfg = NS.GetConfig()
    if type(cfg) == "table" and cfg.hideInCombat then NS.Hide() end
    return
  end
  local ok, err = pcall(NS.Refresh)
  if not ok and type(pkg.ReportCaughtError) == "function" then
    pkg.ReportCaughtError("Node Sparkles (" .. tostring(event) .. ")", err)
  end
end

function NS.Enable()
  if NS._enabled then return true end
  NS.GetConfig()
  NS.ApplyCVars()
  if not NS._eventFrame then
    local cf = rawget(_G, "CreateFrame")
    if type(cf) ~= "function" then return false end
    local ok, ef = pcall(cf, "Frame")
    if not ok or type(ef) ~= "table" then return false end
    for _, ev in ipairs(EVENTS) do
      -- An event this client does not have is skipped, not fatal.
      pcall(ef.RegisterEvent, ef, ev)
    end
    pcall(ef.SetScript, ef, "OnEvent", onEvent)
    NS._eventFrame = ef
  end
  NS._enabled = true
  pcall(NS.Refresh)
  return true
end

function NS.Disable()
  NS._enabled = false
  NS.Hide()
  NS.RestoreCVars()
end

-- Turning the module off reloads the UI without calling Disable. On that
-- load the module is off, so give the player's CVars back here.
function NS.RestoreIfOff()
  if type(pkg.IsModuleEnabled) == "function" and pkg.IsModuleEnabled("NodeSparkles") then
    return false
  end
  return NS.RestoreCVars()
end

if type(pkg.WatchEvents) == "function" then
  pkg.WatchEvents({
    events = {},
    onLoaded = function() pcall(NS.RestoreIfOff) end,
    onEvent = function() end,
  })
end

if type(pkg.RegisterModule) == "function" then
  pkg.RegisterModule("NodeSparkles", {
    title = "Node Sparkles",
    notes = "Sparkles at the herb or ore node in front of you that you can harvest, up to 15 yards: green for herbs, orange for ore. Uses the game's soft interact targeting; your own settings come back when you turn it off.",
    Enable = function() return NS.Enable() end,
    Disable = function() NS.Disable() end,
  })
end
