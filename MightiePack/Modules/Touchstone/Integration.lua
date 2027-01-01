-- Host opt-out: a host that vendors these files sets TouchstoneSkip = true before
-- loading them, and every shipped file returns at this line. Unset -- the normal
-- case -- nothing changes. See README.md, "Embedding Touchstone in a host addon".
if TouchstoneSkip then return end
--- U6 (card t_6696b35a): the surfaces Blizzard draws for us.
---
--- Two of them, each a no-op when this client does not offer the API:
---   * the AddOns settings panel (Settings.RegisterCanvasLayoutCategory on
---     the clients that have the modern settings UI, otherwise the legacy
---     InterfaceOptions_AddCategory list);
---   * an AddonCompartmentFrame entry, when that frame exists.
---
--- A keybind is out of scope. This file does not create Bindings.xml and
--- does not call SetBinding.
---
--- Loaded after the window (UI.lua defines ShowMain / ToggleMain) and before
--- Core.lua. Registration runs at load. A missing API returns without
--- touching anything; a present API that errors is caught, so a signature
--- this client does not actually match cannot break login.

StatForge = StatForge or {}
local SF = StatForge

local function openWindow()
  if type(SF.ToggleMain) == "function" then
    SF.ToggleMain()
  end
end

-- B2 (Wonder audit Part B; also the Nov audit tail's C6): the panel's
-- content, shared by both registration paths so they cannot drift. It used
-- to be a title and one sentence — a dead end: no way to open the window
-- from the place a player naturally looks, and no pointer to where the
-- module is turned on and off (the MightiePack panel owns that). Now: the
-- sentence, a button that opens the window (the same SF.ToggleMain the
-- compartment entry calls), and a line naming where on/off lives. Every
-- step is guarded the way the rest of this file is: a client that cannot
-- build one piece still gets the rest.
local function fillPanel(panel)
  local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  if title and title.SetPoint then
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Touchstone")
  end
  local body = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  if body and body.SetPoint and title then
    body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    body:SetText("In-game item advisor. Open it with /ts.")
  end
  local btn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  if btn then
    if btn.SetSize then btn:SetSize(160, 24) end
    if btn.SetPoint and body then btn:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -12) end
    if btn.SetText then btn:SetText("Open Touchstone") end
    if btn.SetScript then btn:SetScript("OnClick", openWindow) end
    panel.openButton = btn
  end
  local note = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  if note and note.SetPoint and btn then
    note:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -10)
    note:SetText("Turn Touchstone on or off in the MightiePack settings panel.")
  end
end

-- Returns true when a panel was registered, false when this client has
-- neither API (or the call raised). Never errors.
function SF.RegisterBlizzardSettings()
  if SF._settingsRegistered then return true end
  if Settings and type(Settings.RegisterCanvasLayoutCategory) == "function"
      and type(Settings.RegisterAddOnCategory) == "function" then
    SF._settingsTried = "canvas"
    local ok = pcall(function()
      local panel = CreateFrame("Frame")
      panel.name = "Touchstone"
      pcall(function() fillPanel(panel) end)
      local category = Settings.RegisterCanvasLayoutCategory(panel, "Touchstone")
      if category ~= nil then
        Settings.RegisterAddOnCategory(category)
      end
    end)
    if ok then
      SF._settingsRegistered = "canvas"
      return true
    end
  end
  if type(InterfaceOptions_AddCategory) == "function" then
    SF._settingsTried = "legacy"
    local ok = pcall(function()
      local panel = CreateFrame("Frame")
      panel.name = "Touchstone"
      pcall(function() fillPanel(panel) end)
      InterfaceOptions_AddCategory(panel)
    end)
    if ok then
      SF._settingsRegistered = "legacy"
      return true
    end
  end
  SF._settingsRegistered = false
  return false
end

-- Returns true when an entry was added, false when the frame is absent.
-- Never errors.
function SF.RegisterCompartment()
  if SF._compartmentRegistered == true then return true end
  local frame = AddonCompartmentFrame
  if type(frame) ~= "table" or type(frame.RegisterAddon) ~= "function" then
    SF._compartmentRegistered = false
    return false
  end
  SF._compartmentTried = true
  local ok = pcall(function()
    frame:RegisterAddon({
      text = "Touchstone",
      icon = "Interface\\Icons\\INV_Misc_Gear_01",
      notCheckable = true,
      func = openWindow,
      funcOnEnter = function(btn)
        if not GameTooltip or type(GameTooltip.SetOwner) ~= "function" then return end
        GameTooltip:SetOwner(btn, "ANCHOR_LEFT")
        if GameTooltip.AddLine then
          GameTooltip:AddLine("Touchstone")
          GameTooltip:AddLine("/ts", 0.7, 0.7, 0.7)
        end
        if GameTooltip.Show then GameTooltip:Show() end
      end,
      funcOnLeave = function(btn)
        if not GameTooltip or type(GameTooltip.Hide) ~= "function" then return end
        -- VB-4 (Jia round-2 audit): GameTooltip is a shared surface. If
        -- another surface has taken it over since funcOnEnter parked it
        -- on this button, it is no longer ours to hide — only hide the
        -- tooltip this entry still owns. (A client whose tooltip cannot
        -- name its owner keeps the old unconditional hide.)
        if type(GameTooltip.GetOwner) == "function"
          and GameTooltip:GetOwner() ~= btn then return end
        GameTooltip:Hide()
      end,
    })
  end)
  SF._compartmentRegistered = ok and true or false
  return SF._compartmentRegistered
end

-- Fold (MightiePack Touchstone module): registration is deferred to
-- SF.Enable() in Core.lua, so a disabled module adds no Blizzard settings
-- category and no addon-compartment entry. Both functions above are
-- unchanged; only the two calls moved.
function SF.EnableIntegrations()
  SF.RegisterBlizzardSettings()
  SF.RegisterCompartment()
  -- Fold (card t_67fccbc5, audit K5): the open window follows the scan.
  SF.WatchAdvisorChanges()
end

-- Fold (card t_67fccbc5, audit K5): THE OPEN WINDOW FOLLOWS THE SCAN.
--
-- ChestAdvisor.scan() re-judges the bags and fires GearAPI.OnChanged once the
-- answers have changed; every other surface (the bag arrows, the quest arrows,
-- the vendor marks, the paper-doll hint) redraws inside that scan. Until this
-- fold nothing inside the addon LISTENED, so an already-open Upgrades or Log
-- tab kept the rows and the "N judged" head of the PREVIOUS scan until the
-- player switched tabs or reopened the window: the list disagreeing with the
-- arrows drawn on the same items a moment earlier.
--
-- The listener is one line of policy. It repaints the tab that is open through
-- the SAME entry point the tab toggle and the Log tab's own hooks use
-- (SF.RefreshActiveTab), which is a no-op while the window is closed — so a
-- scan during ordinary play costs one function call and nothing else, and
-- there is no second repaint path to keep in step with the first.
--
-- SF.RefreshActiveTab is read AT CALL TIME, never captured: a host is free to
-- replace it after this file loads (MightiePack's own window seam does exactly
-- that, so the unified window's status line and summary strip repaint too), and
-- a captured reference would keep repainting the surface nobody is looking at.
function SF.WatchAdvisorChanges()
  if SF._advisorWatch == true then return true end
  local api = rawget(_G, "GearAPI")
  if type(api) ~= "table" then api = SF.GearAPI end
  if type(api) ~= "table" or type(api.OnChanged) ~= "function" then
    -- No advisor surface to listen to. Record nothing, so the next enable tries
    -- again rather than leaving a listener that was never registered.
    return false
  end
  local function repaintOpenTab()
    if type(SF.RefreshActiveTab) == "function" then
      pcall(SF.RefreshActiveTab)
    end
  end
  SF._advisorWatch = api.OnChanged(repaintOpenTab) and true or false
  return SF._advisorWatch
end
