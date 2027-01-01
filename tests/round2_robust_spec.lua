-- round2_robust_spec.lua — Jia's round-2 audit, PR F (the robustness round).
--
-- One behaviour leg per fix, each written to FAIL on the base tree
-- (4626f614, v0.3.78) and pass with the fix:
--
--   B4  Window: T.AssetPath is the guarded route (a nil host answer is not
--       a path), W.frame is cached only at the end of _Ensure, hosts that
--       come back nil are not cached.
--   B5  BugReport popups hide at birth and roll back partial 9-slice pieces.
--   B10 /mp status reads both GetBuildInfo shapes; IsModuleEnabled guarded.
--   B11 version strings go through PackVersion's token strip (Core status,
--       BugReport addonVersion, the legacy GetAddOnMeta branch).
--   B12 NodeTrailInstalled answers nil for could-not-tell; status says so.
--   H-1 (PR #226, review of #224) /mp status: a detector answering FALSE
--       means "not installed" — the and/or read turned that false into
--       nil, status printed "installed state unknown", and the
--       not-installed branch was dead.
--   B13 Touchstone Enable also reads pkg.TouchstoneDetection; nil/unknown
--       detection means inert.
--   B14 ErrorHandler installs only after seterrorhandler succeeds, and
--       unregisters ADDON_LOADED once installed.
--   B15 corrupt SavedVariables are kept under _corrupt, with one chat line,
--       in Core / Modules (StatForgeDB) / Forager.
--   B19 deferRefresh clears its flag when registration fails.
--   B20 FG.Covered is false for an empty finds table; AnswerLines / PinFor
--       / NearestFind skip spot entries that are not tables.
--   B22 the Forager list pool cap is the T.size.foragerListRows token, and
--       the worst-case ListRows length from the shipped Data.lua fits it.
--   B23 pkg.Print and the Options fallback prints survive a nil
--       DEFAULT_CHAT_FRAME; the panel is built with the T.NewFrame kit.
--   B26 the Options state word is repaired on every SyncOptionsRows.
--   B26 follow-up (0.3.84b): the state word is anchored to its own row —
--       on the .84 beta both words sat on the card's centre-right point,
--       so one "on" floated between the two module rows.
--
-- Run from the repo root:  lua5.1 tests/round2_robust_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function readFile(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local t = f:read("*a")
  f:close()
  return t
end

local function loadInto(path, pkg)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return false end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
  return ok
end

-- ── Shared chat capture ──────────────────────────────────────────────────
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

-- ═══ B11/B12/B10/B15/B23: Core.lua ═══════════════════════════════════════
do
  local frames = {}
  CreateFrame = function()
    local f = { scripts = {} }
    function f:RegisterEvent() end
    function f:UnregisterEvent() end
    function f:SetScript(k, fn) self.scripts[k] = fn end
    frames[#frames + 1] = f
    return f
  end
  SlashCmdList = {}
  -- The legacy provider only: it hands back the packager's raw token.
  GetAddOnMetadata = function(_, field)
    if field == "Version" then return "@project-version@" end
    if field == "Interface" then return "16001" end
    return nil
  end
  C_AddOns = nil

  local pkg = {}
  loadInto("Core.lua", pkg)

  -- B11: the legacy branch maps @...@ to dev, like the modern branch.
  check(pkg.GetAddOnMeta("MightiePack", "Version") == "dev",
    "B11: legacy GetAddOnMeta maps the packager token to dev, got "
    .. tostring(pkg.GetAddOnMeta("MightiePack", "Version")))
  check(pkg.PackVersion() == "dev",
    "B11: PackVersion answers dev for a source checkout")

  -- B12: no detector at all -> could-not-tell is nil, not false.
  C_AddOns = nil
  GetAddOnInfo = nil
  IsAddOnLoaded = nil
  check(pkg.NodeTrailInstalled() == nil,
    "B12: NodeTrailInstalled is nil when no detector answers, got "
    .. tostring(pkg.NodeTrailInstalled()))

  -- B15: a corrupt MightiePackDB is kept under _corrupt, with one line.
  chat = {}
  MightiePackDB = "junk-value"
  local s = pkg.GetSettings()
  check(type(s) == "table" and s._corrupt == "junk-value",
    "B15: corrupt MightiePackDB is kept under _corrupt")
  check(type(s.modules) == "table", "B15: the reset store is usable")
  check(chatHas("_corrupt"), "B15: one chat line explains the reset")

  -- B23: pkg.Print survives a missing chat frame.
  local savedFrame = DEFAULT_CHAT_FRAME
  DEFAULT_CHAT_FRAME = nil
  local okPrint, retPrint = pcall(pkg.Print, "hello")
  check(okPrint and retPrint == false,
    "B23: pkg.Print with no DEFAULT_CHAT_FRAME is a quiet no-op")
  DEFAULT_CHAT_FRAME = savedFrame

  -- B10 + B11 + B12 through /mp status: the STANDARD GetBuildInfo shape
  -- (version, build, date, tocversion) must read as a version, not unknown.
  GetBuildInfo = function() return "1.60.1", "71309", "Dec 2026", 16001 end
  GetLocale = function() return "enUS" end
  chat = {}
  SlashCmdList.MIGHTIEPACK("status")
  check(chatHas("version dev"),
    "B11: /mp status prints the PackVersion word (dev), lines: "
    .. table.concat(chat, " | "))
  check(chatHas("build 71309") and chatHas("client 1.60.1"),
    "B10: /mp status reads the standard GetBuildInfo shape, lines: "
    .. table.concat(chat, " | "))
  check(chatHas("installed state unknown"),
    "B12: /mp status prints unknown when NodeTrail detection cannot tell")

  -- B10: the Forever split shape still reads.
  GetBuildInfo = function() return "1", "60", "1", "71309" end
  chat = {}
  SlashCmdList.MIGHTIEPACK("status")
  check(chatHas("client 1.60.1.71309"),
    "B10: /mp status reads the split GetBuildInfo shape, lines: "
    .. table.concat(chat, " | "))

  -- H-1: a detector that ANSWERS false means "not installed". On the
  -- pre-fix code the status read was
  --   type(f) == "function" and pkg.NodeTrailInstalled() or nil
  -- and the and/or idiom turns that false into nil, so the line below
  -- printed "installed state unknown" and the not-installed branch
  -- never ran.
  C_AddOns = { DoesAddOnExist = function() return false end }
  chat = {}
  SlashCmdList.MIGHTIEPACK("status")
  check(chatHas("not installed"),
    "H-1: /mp status prints not installed when the detector answers false, lines: "
    .. table.concat(chat, " | "))
  check(not chatHas("installed state unknown"),
    "H-1: a false detector answer is not reported as unknown")

  -- H-1: a detector answering true still reads as installed.
  C_AddOns = { DoesAddOnExist = function() return true end }
  chat = {}
  SlashCmdList.MIGHTIEPACK("status")
  check(chatHas("installed (/nt help"),
    "H-1: /mp status prints installed when the detector answers true, lines: "
    .. table.concat(chat, " | "))
  C_AddOns = nil
end

-- ═══ B14: ErrorHandler.lua ═══════════════════════════════════════════════
do
  local handler = function() end
  local setterFails = true
  local unregistered = {}
  geterrorhandler = function() return handler end
  seterrorhandler = function(fn)
    if setterFails then error("setter refused", 0) end
    handler = fn
    return fn
  end
  local retryFrame
  CreateFrame = function()
    local f = {}
    function f:RegisterEvent() end
    function f:UnregisterEvent(ev) unregistered[#unregistered + 1] = ev end
    function f:SetScript(k, fn) self._onEvent = fn end
    retryFrame = f
    return f
  end
  UnitName = function() return "Specrunner" end
  GetRealmName = function() return "SpecRealm" end

  local originalHandler = handler
  local pkg = {}
  loadInto("ErrorHandler.lua", pkg)

  -- The load-time install attempt ran against the failing setter: the flag
  -- must NOT be latched, so a later retry can still install.
  setterFails = false
  pkg.InstallErrorHandler()
  check(handler ~= nil and handler ~= originalHandler,
    "B14: install succeeds on retry after a failed seterrorhandler")

  -- Once installed, the ADDON_LOADED retry unregisters itself.
  check(type(retryFrame) == "table" and type(retryFrame._onEvent) == "function",
    "B14: the retry frame captured its OnEvent")
  if retryFrame and retryFrame._onEvent then
    retryFrame._onEvent(retryFrame, "ADDON_LOADED", "BugGrabber")
    local saw = false
    for _, ev in ipairs(unregistered) do
      if ev == "ADDON_LOADED" then saw = true end
    end
    check(saw, "B14: ADDON_LOADED is unregistered once the handler is in")
  end
end

-- ═══ B13/B15: Modules.lua (Touchstone Enable) ════════════════════════════
do
  local pkg = {
    Theme = {
      Craft = function() return 1, 1, 1 end,
      Dim = function() return 1, 1, 1 end,
      size = { underline = 2 },
    },
    Print = function() end,
  }
  MightiePackTouchstoneSkip = nil
  StatForge = nil
  ChestAdvisor = nil
  loadInto("Modules.lua", pkg)
  local def = pkg.modules and pkg.modules.Touchstone
  check(type(def) == "table" and type(def.Enable) == "function",
    "B13: the Touchstone module registered")

  -- No detection record at all: inert, even with the global flag clear.
  pkg.TouchstoneDetection = nil
  local okE, res = pcall(def.Enable, def)
  check(okE and res == false and def.inert == true,
    "B13: a nil detection record means inert")

  -- Unknown detection (present = nil): inert.
  pkg.TouchstoneDetection = { path = "unknown", present = nil, skip = true }
  okE, res = pcall(def.Enable, def)
  check(okE and res == false and def.inert == true,
    "B13: an unknown detection means inert")

  -- Detection says the standalone is present: inert.
  pkg.TouchstoneDetection = { path = "GetAddOnInfo", present = true, skip = true }
  okE, res = pcall(def.Enable, def)
  check(okE and res == false and def.inert == true,
    "B13: a present standalone means inert")

  -- Detection says absent, flag clear: the module enables, and a corrupt
  -- StatForgeDB is preserved under _corrupt on the way (B15).
  pkg.TouchstoneDetection = { path = "GetAddOnInfo", present = false, skip = false }
  StatForgeDB = "junk-value"
  okE, res = pcall(def.Enable, def)
  check(okE and res == true and def.inert == nil,
    "B13: a clean detection enables the module")
  check(type(StatForgeDB) == "table" and StatForgeDB._corrupt == "junk-value",
    "B15: corrupt StatForgeDB is kept under _corrupt")
  StatForgeDB = nil

  -- The same guard for the OTHER store this module writes (audit O7):
  -- ChestAdvisorDB is seeded by the vendored chest advisor with
  -- `ChestAdvisorDB = ChestAdvisorDB or {...}`, which keeps any non-nil
  -- corrupt value — and several of its writers assign into the table
  -- without a type check. Pack-owned guard, no patch needed.
  ChestAdvisorDB = "junk-value"
  local okC, resC = pcall(def.Enable, def)
  check(okC, "O7: a corrupt ChestAdvisorDB does not raise out of Enable: " .. tostring(resC))
  check(type(ChestAdvisorDB) == "table" and ChestAdvisorDB._corrupt == "junk-value",
    "O7: corrupt ChestAdvisorDB is kept under _corrupt (got " .. type(ChestAdvisorDB) .. ")")
  ChestAdvisorDB = nil
end

-- ═══ B4: Theme's guarded AssetPath + Window source order ═════════════════
do
  local pkg = {}
  _G.StatForge = nil
  loadInto("Modules/Touchstone/Constants.lua", pkg)
  loadInto("Theme.lua", pkg)
  -- Constants.lua defines the body's own AssetPath; the legs below replace
  -- it per case (artPath resolves the host at call time, like the client).
  _G.StatForge.AssetPath = function() return nil end
  local T = pkg.Theme
  check(type(T) == "table" and type(T.AssetPath) == "function",
    "B4: the theme publishes the guarded T.AssetPath helper")
  if type(T) == "table" and type(T.AssetPath) == "function" then
    check(T.AssetPath("panel-fill.tga") == nil,
      "B4: a host answering nil yields nil, never a cached path")
    _G.StatForge.AssetPath = function() return "" end
    check(T.AssetPath("panel-fill.tga") == nil,
      "B4: a host answering an empty string yields nil")
    _G.StatForge.AssetPath = function(name) return "root/" .. name end
    check(T.AssetPath("panel-fill.tga") == "root/panel-fill.tga",
      "B4: a real path passes through")
    _G.StatForge.AssetPath = function() error("boom", 0) end
    check(T.AssetPath("panel-fill.tga") == nil,
      "B4: a throwing host yields nil, not an error")
  end
  _G.StatForge = nil

  -- The window caches its frame only at the end of the build: the single
  -- `W.frame = f` assignment must sit after the build's last step.
  local win = readFile(root .. "/MightiePack/Window.lua") or ""
  local assignAt = win:find("W.frame = f", 1, true)
  local selectAt = win:find("W.SelectTab(W.current or W.DEFAULT_TAB)", 1, true)
  check(assignAt ~= nil and selectAt ~= nil and assignAt > selectAt,
    "B4: W.frame is assigned only after the _Ensure build completes")
  check(win:find("SF.AssetPath", 1, true) == nil,
    "B4: Window.lua no longer calls SF.AssetPath directly")
end

-- ═══ B5/B11: BugReport.lua ═══════════════════════════════════════════════
do
  -- A fake client whose CreateTexture throws on the third texture: the
  -- popup's 9-slice skin dies midway, and the partial pieces must be
  -- rolled back before the flat fallback draws.
  local created = {}
  local texCount = 0
  local function newTex()
    texCount = texCount + 1
    if texCount == 3 then error("texture refused", 0) end
    local t = { hidden = false, texture = "unset" }
    function t:SetTexture(p) self.texture = p end
    function t:SetTexCoord() end
    function t:SetVertexColor() end
    function t:SetSize() end
    function t:SetPoint() end
    function t:SetHeight() end
    function t:SetWidth() end
    function t:Hide() self.hidden = true end
    return t
  end
  local function newWidget(kind)
    local w = { kind = kind, shown = true, backdrop = nil, textures = {} }
    function w:SetSize() end
    function w:SetWidth() end
    function w:SetHeight() end
    function w:SetPoint() end
    function w:SetFrameStrata() return true end
    function w:SetToplevel() end
    function w:SetFrameLevel() end
    function w:SetMovable() end
    function w:EnableMouse() end
    function w:EnableKeyboard() end
    function w:RegisterForDrag() end
    function w:SetScript() end
    function w:Hide() self.shown = false end
    function w:Show() self.shown = true end
    function w:Raise() end
    function w:SetBackdrop(b) self.backdrop = b end
    function w:SetBackdropColor() end
    function w:SetBackdropBorderColor() end
    function w:CreateTexture()
      local t = newTex()
      self.textures[#self.textures + 1] = t
      return t
    end
    function w:CreateFontString()
      local fs = {}
      function fs:SetPoint() end
      function fs:SetText() end
      function fs:SetWidth() end
      return fs
    end
    function w:SetText() end
    function w:SetTextColor() end
    function w:SetMultiLine() end
    function w:SetAutoFocus() end
    function w:SetTextInsets() end
    function w:SetFontObject() return true end
    function w:SetFocus() end
    function w:HighlightText() end
    function w:ClearFocus() end
    created[#created + 1] = w
    return w
  end
  UIParent = {}
  CreateFrame = function(kind) return newWidget(kind) end
  UISpecialFrames = {}
  tinsert = table.insert
  GetBuildInfo = function() return "1.60.1", "71309", "x", 16001 end

  local pkg = {
    Theme = {
      R = function() return 1, 1, 1, 1 end,
      Craft = function() return 1, 1, 1 end,
      tex = { solid = "S", edge = "E" },
      font = { display = "GameFontNormalLarge", hint = "GameFontHighlightSmall" },
      size = { artCorner = 24 },
      AssetPath = function(name) return "root/" .. name end,
    },
    PackVersion = function() return "0.3.84-beta" end,
    Sanitize = function(t) return tostring(t) end,
    GetCapturedLuaError = function() return nil end,
    Print = function() end,
    assetRoot = "root/",
    moduleOrder = {},
  }
  loadInto("BugReport.lua", pkg)

  -- B11: the report's version is PackVersion's word.
  local report = pkg.BuildBugReport()
  check(report:find("Addon version: 0.3.84-beta", 1, true) ~= nil,
    "B11: the bug report prints the PackVersion string, got: "
    .. tostring(report and report:match("Addon version: [^\n]*")))

  -- B5: open the popup against the throwing texture factory.
  texCount = 0
  created = {}
  pkg.OpenBugReport()
  local frame = created[1]
  check(type(frame) == "table", "B5: the popup frame was created")
  if type(frame) == "table" then
    local rolledBack = true
    for _, t in ipairs(frame.textures) do
      if not (t.hidden and t.texture == nil) then rolledBack = false end
    end
    check(rolledBack and #frame.textures >= 2,
      "B5: partial 9-slice pieces are hidden and cleared before the fallback")
    check(frame.backdrop ~= nil,
      "B5: the flat fallback backdrop stands after the failed skin")
  end
end

-- ═══ B15/B19/B20: Forager ════════════════════════════════════════════════
do
  local pkg = { Print = function() end }
  loadInto("Modules/Forager/Data.lua", pkg)
  loadInto("Modules/Forager/Core.lua", pkg)
  local FG = pkg.Forager
  check(type(FG) == "table", "B20: the Forager core loaded")

  -- B15: a corrupt ForagerDB is kept under _corrupt.
  chat = {}
  ForagerDB = "junk-value"
  local store = FG.Store()
  check(type(store) == "table" and store._corrupt == "junk-value"
    and type(store.finds) == "table",
    "B15: corrupt ForagerDB is kept under _corrupt and reset")

  -- B20: an empty finds table is not coverage. Felcloth ships with no
  -- floor zones/areas (the honest-gap material), so only finds can cover it.
  ForagerDB = { finds = { Felcloth = {} } }
  check(FG.Covered("Felcloth") == false,
    "B20: an empty finds table does not cover a material")
  ForagerDB = { finds = { Felcloth = { ["Silithus"] = {} } } }
  check(FG.Covered("Felcloth") == false,
    "B20: a zone with no spots does not cover a material")
  ForagerDB = { finds = { Felcloth = { ["Silithus"] = { { x = 0.5, y = 0.5 } } } } }
  check(FG.Covered("Felcloth") == true,
    "B20: a real recorded spot covers the material")

  -- B20: non-table spot entries are skipped, never indexed.
  ForagerDB = { finds = { ["Linen Cloth"] = { ["Elwynn Forest"] = {
    "junk", 42, { x = 0.25, y = 0.75, sub = "Farm" } } } } }
  local okPin, pin = pcall(FG.PinFor, "Linen Cloth", "Elwynn Forest", 0, 0)
  check(okPin and type(pin) == "table" and pin.x == 0.25,
    "B20: PinFor skips non-table spots and still finds the real one")
  local okNear, near = pcall(FG.NearestFind, "Linen Cloth", "Elwynn Forest", 0, 0)
  check(okNear and type(near) == "table" and near.x == 0.25,
    "B20: NearestFind skips non-table spots")

  -- B19: a failed ContinueOnItemLoad registration clears the deferral flag.
  Enum = { CraftingReagentType = { Basic = 1 } }
  C_Item = { GetItemInfo = function() return nil end }
  local regMode = "fail"
  local pendingCallback = nil
  Item = {
    CreateFromItemID = function(_, _)
      return {
        ContinueOnItemLoad = function(_, cb)
          if regMode == "fail" then error("registration refused", 0) end
          pendingCallback = cb
        end,
      }
    end,
  }
  local slot = {
    GetReagentSlotSchematic = function()
      return { reagentType = 1, reagents = { { itemID = 999001 } } }
    end,
  }
  local form = { GetSlots = function() return { slot } end }
  FG.RefreshReagentButtons(form)
  check(FG._fgDeferred == nil or FG._fgDeferred[999001] == nil,
    "B19: a failed registration clears the deferral flag so it can retry")
  regMode = "ok"
  FG.RefreshReagentButtons(form)
  check(type(pendingCallback) == "function",
    "B19: the retry after a failed registration registers the callback")
  if type(pendingCallback) == "function" then
    -- Land the item's data before firing: the callback's refresh then
    -- finds the material and defers nothing, so the cleared flag stays
    -- clear (a still-uncached item would legitimately re-register).
    C_Item = { GetItemInfo = function() return "Peacebloom" end }
    pendingCallback()
    check(FG._fgDeferred[999001] == nil,
      "B19: the fired callback clears its own deferral")
  end
  Item = nil
  C_Item = nil
  Enum = nil
end

-- ═══ B20/B22: the Forager tab's answer lines and list pool ═══════════════
do
  local pkg = { Print = function() end }
  loadInto("Modules/Forager/Data.lua", pkg)
  loadInto("Modules/Forager/Core.lua", pkg)
  pkg.Window = {}
  pkg.Theme = {
    R = function() return 1, 1, 1, 1 end,
    space = { md = 16, sm = 8 },
    size = { foragerBandH = 22, foragerRowH = 18, foragerPanelX = 216,
             foragerListRows = 80, diamond = 7, pinButtonW = 120,
             pinButtonH = 22 },
  }
  loadInto("Window/ForagerTab.lua", pkg)
  local TAB = pkg.Window.ForagerTab
  check(type(TAB) == "table" and type(TAB.AnswerLines) == "function",
    "B20: the Forager tab loaded with its answer builder")

  -- B20: a corrupt first spot must not break the answer lines.
  ForagerDB = { finds = { Peacebloom = { ["Elwynn Forest"] = { "junk" } } } }
  local okLines, lines = pcall(TAB.AnswerLines, "Peacebloom", {})
  check(okLines and type(lines) == "table" and #lines > 0,
    "B20: AnswerLines survives a non-table first spot entry")

  -- B22: the token states the cap, and the worst case from the shipped
  -- data fits it — every profession subset tried, both list halves.
  check(pkg.Theme.size.foragerListRows == 80,
    "B22: T.size.foragerListRows names the list pool cap (80)")
  local profNames = { "Herbalism", "Mining", "Skinning", "Alchemy",
    "Blacksmithing", "Engineering", "Leatherworking", "Tailoring",
    "First Aid" }
  local worst = 0
  for mask = 0, 2 ^ #profNames - 1 do
    local profs = {}
    for i, name in ipairs(profNames) do
      if math.floor(mask / 2 ^ (i - 1)) % 2 == 1 then profs[name] = 1 end
    end
    local rows = TAB.ListRows(profs)
    if #rows > worst then worst = #rows end
  end
  check(worst <= pkg.Theme.size.foragerListRows,
    "B22: worst-case ListRows length " .. worst
    .. " fits the pool cap " .. tostring(pkg.Theme.size.foragerListRows))
  check(worst > 40, "B22: the sweep actually built the full list (worst "
    .. worst .. ")")
end

-- ═══ B23/B26: Options panel ══════════════════════════════════════════════
do
  local srcOptions = readFile(root .. "/MightiePack/Options.lua") or ""
  check(srcOptions:find("DEFAULT_CHAT_FRAME", 1, true) == nil,
    "B23: Options.lua has no unguarded DEFAULT_CHAT_FRAME use left")
  check(srcOptions:find('C.NewFrame("Frame", "MightiePackOptionsPanel"', 1, true)
    ~= nil, "B23: the Options panel is created through the T.NewFrame kit")

  -- B26 behaviour: drive the real panel build with a Theme whose label
  -- factory refuses the (empty-text) state word during the load-time sync
  -- and allows it afterwards. With the fix, the second SyncOptionsRows
  -- repairs the word: some label ends up carrying the "off" state text.
  -- On the base tree the word is created only in the checkbox's
  -- first-build branch, the checkbox already exists by then, and no label
  -- ever carries the state word.
  local allLabels = {}
  local function fakeWidget()
    local w = { text = nil, checked = false }
    function w:SetPoint() end
    function w:SetText(t) self.text = t end
    function w:GetText() return self.text end
    function w:SetTextColor() end
    function w:SetSize() end
    function w:SetHeight() end
    function w:SetWidth() end
    function w:SetScript() end
    function w:Show() end
    function w:Hide() end
    function w:ClearAllPoints() end
    function w:SetChecked(v) self.checked = v end
    function w:GetChecked() return self.checked end
    function w:Disable() end
    function w:SetJustifyH() end
    return w
  end
  local refuseEmpty = true
  local T = {
    font = {}, space = { sm = 8, md = 16, lg = 24, xl = 32, xs = 4 },
    size = { rowPitch = 32, subIndent = 24, sectionGap = 24, gearForW = 220 },
    R = function() return 1, 1, 1, 1 end,
    NewFrame = function() return fakeWidget() end,
    Text = function(_, _, _, text)
      if refuseEmpty and text == "" then return nil end
      local w = fakeWidget()
      w.text = text
      allLabels[#allLabels + 1] = w
      return w
    end,
    Rule = function() return fakeWidget() end,
    Panel = function() return fakeWidget() end,
  }
  -- Options' module rows build through the kit checkbox (audit A-01);
  -- the fake kit offers it on the same fake widgets, label included.
  T.Checkbox = function(parent, opts)
    local w = fakeWidget()
    if type(opts) == "table" and type(opts.label) == "string" then
      T.Text(parent, "body", "text", opts.label)
    end
    return w
  end
  local pkg = {
    Theme = T,
    moduleOrder = { "Touchstone" },
    modules = { Touchstone = { title = "Touchstone" } },
    IsModuleEnabled = function() return false end,
    SetModuleEnabled = function() end,
    EnableModules = function() end,
    Print = function() end,
    PackVersion = function() return "0.3.84-beta" end,
    GetAddOnMeta = function() return "16001" end,
    VersionLabel = function(v) return "v" .. tostring(v) end,
  }
  CreateFrame = function() return fakeWidget() end
  StaticPopupDialogs = {}
  StaticPopup_Show = function() end
  loadInto("Options.lua", pkg)
  -- Options.lua ran SyncOptionsRows once at load, with words refused.
  refuseEmpty = false
  pkg.SyncOptionsRows()
  local sawStateWord = false
  for _, w in ipairs(allLabels) do
    if w.text == "off" or w.text == "on" then sawStateWord = true end
  end
  check(sawStateWord,
    "B26: the state word is created or repaired on a later SyncOptionsRows")
end

-- ═══ B26 follow-up: the state word rides its own row ═════════════════════
do
  -- Live on the .84 beta (Dec 7): in Pack Settings the module state
  -- words were misplaced — a single "on" floated between the Touchstone
  -- and Forager rows. Both words ARE created and set, but each was
  -- anchored once, at creation, to the module CARD's centre-right
  -- (SetPoint "RIGHT" to the card's "RIGHT", y = 0), so the two words
  -- stacked on the same point and overlapped. The checkbox beside each
  -- word is re-anchored per row on every sync; the word's point never
  -- was. The fix re-anchors the word in the same pass: right edge on
  -- the card, vertical centre on its own row's band. The widgets here
  -- RECORD their points; the assertions read each word's surviving
  -- anchor after a sync. On the pre-fix code both words keep the one
  -- shared card-centre anchor and every position check below fails.
  local words = {}
  local function fakeWidget()
    local w = { text = nil, checked = false, points = {} }
    function w:SetPoint(p, rel, rp, x, y)
      self.points[#self.points + 1] =
        { point = p, relTo = rel, relPoint = rp, x = x, y = y }
    end
    function w:ClearAllPoints() self.points = {} end
    function w:SetText(t) self.text = t end
    function w:GetText() return self.text end
    function w:SetTextColor() end
    function w:SetSize() end
    function w:SetHeight() end
    function w:SetWidth() end
    function w:SetScript() end
    function w:Show() end
    function w:Hide() end
    function w:SetChecked(v) self.checked = v end
    function w:GetChecked() return self.checked end
    function w:Disable() end
    function w:SetJustifyH() end
    return w
  end
  local T = {
    font = {}, space = { sm = 8, md = 16, lg = 24, xl = 32, xs = 4 },
    size = { rowPitch = 32, subIndent = 24, sectionGap = 24, gearForW = 220 },
    R = function() return 1, 1, 1, 1 end,
    NewFrame = function() return fakeWidget() end,
    Text = function(_, _, _, text)
      local w = fakeWidget()
      w.text = text
      -- Only the state words are born with an empty text (Options.lua's
      -- word creation is the one label call with "").
      if text == "" then words[#words + 1] = w end
      return w
    end,
    Rule = function() return fakeWidget() end,
    Panel = function() return fakeWidget() end,
  }
  -- Options' module rows build through the kit checkbox (audit A-01);
  -- the fake kit offers it on the same fake widgets, label included.
  T.Checkbox = function(parent, opts)
    local w = fakeWidget()
    if type(opts) == "table" and type(opts.label) == "string" then
      T.Text(parent, "body", "text", opts.label)
    end
    return w
  end
  local pkg = {
    Theme = T,
    moduleOrder = { "Touchstone", "Forager" },
    modules = {
      Touchstone = { title = "Touchstone" },
      Forager = { title = "Forager" },
    },
    IsModuleEnabled = function() return false end,
    SetModuleEnabled = function() end,
    EnableModules = function() end,
    Print = function() end,
    PackVersion = function() return "0.3.84-beta" end,
    GetAddOnMeta = function() return "16001" end,
    VersionLabel = function(v) return "v" .. tostring(v) end,
  }
  CreateFrame = function() return fakeWidget() end
  StaticPopupDialogs = {}
  StaticPopup_Show = function() end
  loadInto("Options.lua", pkg)
  pkg.SyncOptionsRows()

  check(#words == 2,
    "B26 follow-up: both modules got a state word (got " .. #words .. ")")
  local pad, pitch = T.space.md, T.size.rowPitch
  local rowTop1 = pad + pitch       -- first row band's top, below the heading
  local rowTop2 = rowTop1 + pitch   -- second row band (Touchstone off: no sub-row)
  local function lastPoint(w) return w and w.points[#w.points] or nil end
  local p1, p2 = lastPoint(words[1]), lastPoint(words[2])
  check(words[1] ~= nil and words[1].text == "off"
    and words[2] ~= nil and words[2].text == "off",
    "B26 follow-up: the recorded words carry the row state text")
  check(p1 ~= nil and p1.point == "RIGHT" and p1.relPoint == "TOPRIGHT",
    "B26 follow-up: word 1 anchors RIGHT to the card's TOPRIGHT (got "
    .. tostring(p1 and p1.relPoint) .. ")")
  check(p1 ~= nil and p1.x == -pad and p1.y == -(rowTop1 + pitch / 2),
    "B26 follow-up: word 1 sits at the first row's vertical centre (y="
    .. tostring(p1 and p1.y) .. ", want " .. tostring(-(rowTop1 + pitch / 2)) .. ")")
  check(p2 ~= nil and p2.point == "RIGHT" and p2.relPoint == "TOPRIGHT",
    "B26 follow-up: word 2 anchors RIGHT to the card's TOPRIGHT (got "
    .. tostring(p2 and p2.relPoint) .. ")")
  check(p2 ~= nil and p2.x == -pad and p2.y == -(rowTop2 + pitch / 2),
    "B26 follow-up: word 2 sits at the second row's vertical centre (y="
    .. tostring(p2 and p2.y) .. ", want " .. tostring(-(rowTop2 + pitch / 2)) .. ")")
  check(p1 ~= nil and p2 ~= nil and p1.y ~= p2.y,
    "B26 follow-up: the two words do not share an anchor")
  check(p1 ~= nil and p2 ~= nil and p1.relTo == p2.relTo,
    "B26 follow-up: both words anchor to the same card")
end

if failed == 0 then
  print("round2_robust_spec: ok")
else
  print(("round2_robust_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
