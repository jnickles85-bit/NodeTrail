local addonName, pkg = ...

pkg.modules = pkg.modules or {}
pkg.moduleOrder = pkg.moduleOrder or {}

function pkg.RegisterModule(name, def)
  if type(name) ~= "string" or name == "" then
    error("pkg.RegisterModule: name must be a non-empty string", 2)
  end
  if type(def) ~= "table" then
    error("pkg.RegisterModule: def must be a table", 2)
  end
  def.name = name
  local first = true
  for _, existing in ipairs(pkg.moduleOrder) do
    if existing == name then
      first = false
      break
    end
  end
  if first then
    table.insert(pkg.moduleOrder, name)
  end
  pkg.modules[name] = def
  return def
end

function pkg.IsModuleEnabled(name)
  local def = pkg.modules and pkg.modules[name]
  if not def then
    return false
  end
  if def.stub then
    return false
  end
  local settings = pkg.GetSettings()
  return settings.modules[name] == true
end

--- The RUNNING state, kept separate from the saved one above
--- (round-2 audit B3): a module whose Enable refused — Touchstone
--- while the standalone folder is installed sets def.inert — is on
--- in the settings and off in fact. IsModuleEnabled keeps answering
--- the saved question for every existing caller; rows that present
--- state read this check as well, so the panel never claims a
--- module is running when it refused to start.
function pkg.IsModuleInert(name)
  local def = pkg.modules and pkg.modules[name]
  return def ~= nil and def.inert == true
end

function pkg.SetModuleEnabled(name, on)
  local def = pkg.modules and pkg.modules[name]
  if not def or def.stub then
    return
  end
  local settings = pkg.GetSettings()
  settings.modules[name] = on and true or false
end

function pkg.EnableModules()
  for _, name in ipairs(pkg.moduleOrder or {}) do
    local def = pkg.modules and pkg.modules[name]
    if def and pkg.IsModuleEnabled(name) and type(def.Enable) == "function" and not def.loaded then
      -- M-03 (Dec 29 2026): a failed or refused Enable used to leave no
      -- trace on the module record — /mp status printed the saved state as
      -- "on" with no suffix, so a dead module read as loaded. Record WHY.
      def.loadError = nil
      def.refused = nil
      local ok, result = pcall(def.Enable, def)
      if ok and result ~= false then
        def.loaded = true
      elseif not ok then
        local title = tostring(def.title or name)
        def.loadError = tostring(result)
        pkg.Print("could not enable " .. title .. ": " .. tostring(result))
        if type(pkg.ReportCaughtError) == "function" then
          pkg.ReportCaughtError("enabling " .. title, result)
        end
      else
        -- Enable returned false without raising: the module refused to start
        -- (e.g. Touchstone's duplicate-load guard sets def.inert).
        def.refused = true
      end
    end
  end
end

-- ── The two presentation seams the host claims (cards t_37b8b58f) ─────────
-- The vendored body resolves its art and its accent through two host seams, so
-- a host stops editing the vendored files to make them look like the window:
--
--   SF.SetAssetRoot(root)  every texture path (bag arrow, slot marker, toast
--                          arrow, upgrade art) is resolved at USE time through
--                          SF.AssetPath, so one call here points them at
--                          Modules/Touchstone/ChestAdvisor/ — the folder these
--                          files actually live in — instead of the folder the
--                          standalone addon would have had.
--   SF.SetTheme{tokens}    the accent, the tab underline and its height. Inside
--                          this window the body is content, not chrome: its
--                          headings and its tab rule read in the ledger's white
--                          (Theme.tabUnder is `text`, not the body's teal).
--
-- BOTH CALLS ARE GUARDED ON THE SEAM EXISTING, and that is the point: this file
-- must load against a vendored body from before the seams existed (the current
-- SOURCE_REF does exactly that). There, SF.SetAssetRoot is nil, nothing is
-- called, and behaviour is byte-identical to before — the vendored copies still
-- carry their own asset constant and their own hosted palette. When the pin
-- moves to a body that HAS the seams, this becomes the only place the pack
-- states its presentation, and the vendored files stop carrying it.
local function claimPresentation()
  local sf = rawget(_G, "StatForge")
  if type(sf) ~= "table" then return false end
  local T = pkg.Theme
  local claimed = false

  if type(sf.SetAssetRoot) == "function" then
    -- Same shape the vendored files used to build for themselves: the addon's
    -- own folder, then the module's, then the asset folder.
    local root = "Interface\\AddOns\\" .. tostring(addonName or "MightiePack")
      .. "\\Modules\\Touchstone\\ChestAdvisor\\"
    if pcall(sf.SetAssetRoot, root) then
      claimed = true
      -- Record the claimed root on the package table: the window's fill
      -- gate (Window.lua, W.bg) trusts an SF.AssetPath answer only when it
      -- sits under THIS root. Without a claim — the module off, an old
      -- vendored body with no seam — AssetPath still answers, from the
      -- body's own default root (the standalone addon's folder, which is
      -- not installed), and a path that merely looks usable is how the
      -- window's fill came to be drawn from a folder that does not exist
      -- (.84c). This stays the one place the pack states its presentation.
      pkg.assetRoot = root
    end
  end

  if type(sf.SetTheme) == "function" and type(T) == "table"
    and type(T.Craft) == "function" and type(T.Dim) == "function" then
    -- Concept A (2026-11-30): the host claims the redesign's gold for the
    -- body's headings, selected tabs and primary buttons, from the pack's
    -- own craft tokens — the same gold the tab underline draws with.
    local r, g, b = T.Craft("gold")
    local ur, ug, ub = r, g, b
    local ok = pcall(sf.SetTheme, {
      accent = { r, g, b },
      underline = { ur, ug, ub },
      underlineHeight = (type(T.size) == "table" and T.size.underline) or 2,
    })
    if ok then claimed = true end
  end

  -- Painting does not happen in SetTheme: the caller asks, once, after the whole
  -- palette is set (a body adopted after the window opened keeps its old colours
  -- until this runs).
  if claimed and type(sf.RepaintAccent) == "function" then
    pcall(sf.RepaintAccent)
  end
  return claimed
end

-- t_0e48a3a2: the real Touchstone module. The vendored files live under
-- Modules/Touchstone/, are the pin's own blobs (plus one named patch each where
-- the pack adds something), and are generated by tools/sync_touchstone.py. Every
-- one of them returns early when `TouchstoneSkip` is set — upstream's own opt-out
-- (StatForge card t_4e61b67f), which Bootstrap.lua sets from the duplicate-load
-- guard. `MightiePackTouchstoneSkip` is the pack's copy of that answer, and it is
-- what the toggle below reads. Enable() is the module's single initialisation
-- point: Core.lua exposes SF.Enable(), which also registers the slashes and the
-- Integration surfaces; ChestAdvisor.Enable() builds the advisor's scan frame and
-- registers its own slashes.
pkg.RegisterModule("Touchstone", {
  title = "Touchstone",
  inertWord = "inactive, standalone Touchstone installed",
  notes = "Gear upgrade advice, vendored from Touchstone 0.8.3. On by default; refuses to run while the standalone Touchstone addon folder is installed (two copies must never write StatForgeDB).",
  Enable = function(def)
    local detection = pkg.TouchstoneDetection
    -- The detection record is the second witness (audit round 2, B13): the
    -- global skip flag is Bootstrap's copy of this same answer, and a copy
    -- can be lost (a harness, a reload order, another addon's global). A
    -- detection that is missing, or whose `present` is nil (could not
    -- tell), means INERT — the module never risks a double load on a guess.
    local detectionSaysSkip = type(detection) ~= "table"
      or detection.present ~= false
    if MightiePackTouchstoneSkip or detectionSaysSkip then
      def.inert = true
      local path = (type(detection) == "table" and detection.path) or "unknown"
      if path == "unknown" then
        pkg.Print("Touchstone stays inert: could not tell whether the standalone Touchstone addon is installed (detection: unknown). It will not risk a double load.")
      else
        pkg.Print("Touchstone stays inert: the standalone Touchstone addon is still installed (detected via " .. path .. "). Remove that folder from AddOns, then reload.")
      end
      return false
    end
    def.inert = nil
    if StatForgeDB ~= nil and type(StatForgeDB) ~= "table" then
      -- Corrupt SavedVariables (audit round 2, B15): keep the value under
      -- _corrupt, say so once, and only then reset the store.
      local bad = StatForgeDB
      StatForgeDB = { _corrupt = bad }
      pkg.Print("StatForgeDB was not a table; the old value was kept under "
        .. "StatForgeDB._corrupt and the store was reset.")
    end
    if type(StatForgeDB) ~= "table" then
      StatForgeDB = {}
    end
    -- The same guard for the chest advisor's store (audit O7). ChestAdvisorDB
    -- is seeded by the vendored body as `ChestAdvisorDB = ChestAdvisorDB or
    -- { role = {} }`, which keeps any non-nil corrupt value alive, and several
    -- of its writers (`ChestAdvisorDB.bagMark = ...`, `ChestAdvisorDB.log =
    -- {}`) assign into the table without a type check. Pack-owned: no patch,
    -- no vendored edit.
    --
    -- Two things this guard deliberately does NOT claim. `role = {}` is shape,
    -- not a requirement: every vendored role read guards itself and the role
    -- writer seeds the key, so a bare {} would work — it is carried because it
    -- is the shape the seed hands over.
    --
    -- And the nil branch is a load-order guard, not a game bug being fixed:
    -- the vendored file seeds the store at file load (ChestAdvisor.lua:140),
    -- and where the client restores SavedVariables before that file runs, the
    -- seed's `or` keeps the restored table instead of replacing it. Either
    -- order, in game Enable meets a table. touchstone_fold_spec pins the nil
    -- branch because the harness never loads that file, so a store created as
    -- {} there makes Enable run twice — the instrument that would catch a real
    -- load-order change.
    -- The other two pack-owned paths into this store (Modules/OffSpec and
    -- Modules/Models/SpiritCal) repair it the same way on their own, because
    -- both are reachable while Touchstone is inert and this guard cannot run.
    if ChestAdvisorDB ~= nil and type(ChestAdvisorDB) ~= "table" then
      local badChest = ChestAdvisorDB
      ChestAdvisorDB = { _corrupt = badChest, role = {} }
      pkg.Print("ChestAdvisorDB was not a table; the old value was kept under "
        .. "ChestAdvisorDB._corrupt and the store was reset.")
    end
    claimPresentation()
    if type(StatForge) == "table" and type(StatForge.Enable) == "function" then
      StatForge.Enable()
    end
    if type(ChestAdvisor) == "table" and type(ChestAdvisor.Enable) == "function" then
      ChestAdvisor.Enable()
    end
    return true
  end,
})

-- Forager: the pack's second module, a gathering companion ("Where do I
-- get this?"). Its logic lives in Modules/Forager/ (floor data, the
-- profession check, the account-wide memory, the tooltip, the reagent
-- buttons) and its page in Window/ForagerTab.lua. Enable is the single
-- initialisation point, as with Touchstone: the recorder's event frame
-- and the hooks exist only while the module is on.
pkg.RegisterModule("Forager", {
  title = "Forager",
  notes = "Where to find herbs, ore, cloth and leather: a sourced zone guide plus your own remembered finds, shared across your characters. On by default.",
  Enable = function()
    local FG = pkg.Forager
    if type(FG) == "table" and type(FG.EnableRuntime) == "function" then
      return FG.EnableRuntime()
    end
    return false
  end,
})

-- On the Grind: the session loot ledger (a Loot Appraiser Reloaded clone for
-- WoW Forever). Logic in Modules/OnTheGrind/; its floating window is its own
-- frame (not a pack-window tab), opened with /otg. On by default.
pkg.RegisterModule("OnTheGrind", {
  title = "On the Grind",
  notes = "Session loot valuation ledger: price every drop from Auctionator or TSM, watch gold/hour live, save sessions to history. On by default.",
  Enable = function()
    local O = pkg.OnTheGrind
    if type(O) == "table" and type(O.Enable) == "function" then
      return O.Enable()
    end
    return false
  end,
})

-- Whispers: every character and Battle.net whisper in one messenger window
-- (spec: Agent's Vault, Tech/Whispers Module — Design Spec). Logic in
-- Modules/Whispers/; the engine (Core/Store/Ingest/Send/Transport) and the
-- floating window with its icon, toast preview and /mpw commands are all in
-- this tree — the window binds its §6 callbacks in Core.Enable.
-- On by default; refuses to run while the standalone WhisperMessenger addon
-- folder is installed (two copies registering whisper filters would
-- double-record every line). Enable is the single init point, as with
-- Touchstone; it runs the standalone guard before anything else exists.
pkg.RegisterModule("Whispers", {
  title = "Whispers",
  inertWord = "inactive, standalone WhisperMessenger installed",
  notes = "Every character and Battle.net whisper in one window: account-wide history, unread badges, AFK/DND status, opt-in hiding from the default chat. On by default; refuses to run while the standalone WhisperMessenger addon folder is installed.",
  Enable = function(def)
    local wh = pkg.Whispers
    if type(wh) == "table" and type(wh.Enable) == "function" then
      return wh.Enable(def)
    end
    return false
  end,
})

-- TownList: the rested-zone shopping list (design brief settled Dec 27, 2026).
-- Logic in Modules/TownList/ (TownList_Parse / TownList_Engine from Card 1, the
-- Adapter, the Core runtime, the Window); its floating window is its own frame
-- (not a pack-window tab), opened with /shop or /mp shop. On by default —
-- plug-and-play: a fresh install sees the list when it walks into an inn with
-- something to buy. Enable is the single init point, as with Touchstone.
pkg.RegisterModule("TownList", {
  title = "Town List",
  notes = "A shopping list that pops when you enter a rested zone (an inn) and there is something actionable: one-off buys, restock targets, and notes. Silent when nothing is actionable. On by default. Add with /shop — type a name, shift-click a link, drop an item on the window, or shift-click an item in your bags.",
  Enable = function()
    local tl = pkg.TownList
    if type(tl) == "table" and type(tl.Enable) == "function" then
      return tl.Enable()
    end
    return false
  end,
})
