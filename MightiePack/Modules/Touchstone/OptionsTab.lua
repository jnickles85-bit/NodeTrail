-- Host opt-out: a host that vendors these files sets TouchstoneSkip = true before
-- loading them, and every shipped file returns at this line. Unset -- the normal
-- case -- nothing changes. See README.md, "Embedding Touchstone in a host addon".
if TouchstoneSkip then return end
--- StatForge Options (Settings) tab.
---
--- Card t_adf556d6: the "Auto-export on logout" control is retired with the
--- logout auto-export itself. A checkbox that toggles a feature that no longer
--- exists is the same class of lie the card's AC-E is about, so it is removed
--- rather than left dangling. The minimap-button control stays -- it still does
--- something.
---
--- Card t_b7b5f60c (audit U1 §4 + B8). Two changes:
---   * Diagnostics gets a BUTTON here. The panel and the `/sf diag` / `/up diag`
---     chat commands are untouched — a tab is an ADDITIONAL surface, never the
---     removal of a working one;
---   * the tab BUILDS ONCE and re-binds. Previously every render made a fresh
---     title, checkbox, labels and About block; WoW never frees a frame, so the
---     Settings tab leaked its whole tree on every tab switch and bank
---     open/close (audit B8). The widgets now live on the persistent host and
---     the render only refreshes their state.

StatForge = StatForge or {}
local SF = StatForge
local C = SF.Colors

-- Hosted, the pack window owns the palette (card t_07f778ca). Every accent
-- heading below asks SF.UI_SetAccent, which paints the body's own teal when this
-- tab stands alone and the pack's ledger reading colour when MightiePack hosts
-- it. The literal SetTextColor(C.accent...) in a heading is exactly the "module
-- teal" the owner saw inside the window after the pack took the body over.

-- The host the tab last rendered into. Nothing reads it for behaviour; the layout
-- snapshot (SF.OptionsTabLayout) needs it because the regions live ON the host.
local currentHost

-- The slash handler is the writer. The checkboxes call it and then re-read,
-- so a click and `/up detail` cannot store two different shapes.
local function advisorSlash(msg)
  local list = rawget(_G, "SlashCmdList")
  local fn = type(list) == "table" and list.CHESTADVISOR or nil
  if type(fn) == "function" then fn(msg) end
end

local function classIdentity()
  local name, token = nil, nil
  if type(UnitClass) == "function" then
    name, token = UnitClass("player")
  end
  if type(name) ~= "string" or name == "" then name = "Unknown" end
  if type(token) ~= "string" then token = nil end
  local hybrid = false
  local verdict = rawget(_G, "Verdict")
  local orders = (type(verdict) == "table" and type(verdict.ORDERS) == "table" and token)
    and verdict.ORDERS[token] or nil
  if type(orders) == "table" then
    local n = 0
    for _ in pairs(orders) do n = n + 1 end
    hybrid = n > 1
  end
  return name, token, hybrid
end

local function recordedRole(token)
  local advisor = rawget(_G, "ChestAdvisor")
  if type(token) ~= "string" then return nil end
  if type(advisor) ~= "table" or type(advisor.roleFor) ~= "function" then return nil end
  local role = advisor.roleFor(token)
  if role == "melee" or role == "spell" then return role end
  return nil
end

-- (fk/gearfor-dropdown) The Gear-for choices, in the advisor's own words: Auto
-- first ("Auto (Holy)" or "Auto", from ChestAdvisor.autoGearForText), then the
-- class's specs from ChestAdvisor.specsFor. A missing advisor gives Auto alone.
local function gearForChoices(token)
  local advisor = rawget(_G, "ChestAdvisor")
  local autoLabel = "Auto"
  if type(advisor) == "table" and type(advisor.autoGearForText) == "function" then
    local ok, text = pcall(advisor.autoGearForText, token)
    if ok and type(text) == "string" and text ~= "" then autoLabel = text end
  end
  local out = { { key = "auto", label = autoLabel } }
  if type(advisor) == "table" and type(advisor.specsFor) == "function" and token then
    local ok, list = pcall(advisor.specsFor, token)
    if ok and type(list) == "table" then
      for _, e in ipairs(list) do
        if type(e) == "table" and type(e.key) == "string" then
          out[#out + 1] = { key = e.key, label = tostring(e.name or e.key) }
        end
      end
    end
  end
  return out
end

-- The chosen key ("auto" when no valid spec is chosen) and the text the
-- dropdown shows for it.
local function gearForState(token)
  local advisor = rawget(_G, "ChestAdvisor")
  local key
  if type(advisor) == "table" and type(advisor.gearForKey) == "function" then
    local ok, k = pcall(advisor.gearForKey)
    if ok and type(k) == "string" then key = k end
  end
  local choices = gearForChoices(token)
  for _, c in ipairs(choices) do
    if c.key == (key or "auto") then return key or "auto", c.label, choices end
  end
  return "auto", choices[1].label, choices
end

-- (fk/gearfor-dropdown, Role folded in) The words under the Gear-for heading
-- and in the dropdown's hover. The Role row is gone, so a recorded `/up role`
-- is named here whenever one is set: it still applies (the command and the
-- saved ChestAdvisorDB.role are untouched), and it must never be hidden.
local function roleWord(role)
  if role == "melee" then return "Melee" end
  if role == "spell" then return "Spell" end
  return nil
end

local function gearForNote(role)
  local w = roleWord(role)
  if w then
    return "Auto follows your talents. Your recorded /up role " .. w
      .. " is still in effect (/up role clear removes it). A chosen spec overrides both."
  end
  return "Auto follows your talents. A chosen spec overrides them."
end

local function gearForHint(role)
  local lines = {
    "Which spec Touchstone judges gear for. Auto follows your talents; a chosen spec wins over talents and /up role. Also /up spec.",
  }
  local w = roleWord(role)
  if w then
    lines[#lines + 1] = "Recorded /up role: " .. w
      .. ". It is still in effect while Gear for is Auto. /up role clear removes it."
  end
  return lines
end

-- A button's text, whichever way this button can take it.
local function setButtonText(btn, text)
  if type(btn) ~= "table" then return end
  if type(btn.SetLabel) == "function" then btn:SetLabel(text)
  elseif type(btn.label) == "table" and type(btn.label.SetText) == "function" then btn.label:SetText(text)
  elseif type(btn.SetText) == "function" then btn:SetText(text) end
end

local function setGearFor(key)
  local advisor = rawget(_G, "ChestAdvisor")
  if type(advisor) == "table" and type(advisor.setGearFor) == "function" then
    pcall(advisor.setGearFor, key)
  end
end

local function currentDetail()
  local advisor = rawget(_G, "ChestAdvisor")
  local ui = type(advisor) == "table" and advisor.tooltipUI or nil
  if type(ui) == "table" and type(ui.detail) == "function" then
    local d = ui.detail()
    if d == "full" or d == "compact" or d == "upgrades" then return d end
  end
  return "full"
end

local function tooltipLineOn()
  local advisor = rawget(_G, "ChestAdvisor")
  local ui = type(advisor) == "table" and advisor.tooltipUI or nil
  if type(ui) == "table" and type(ui.enabled) == "function" then
    return ui.enabled() ~= false
  end
  return true
end

local function toastOn()
  local advisor = rawget(_G, "ChestAdvisor")
  if type(advisor) == "table" and type(advisor.toastState) == "function" then
    local state = advisor.toastState()
    if type(state) == "table" then return state.enabled ~= false end
  end
  return true
end

-- B10 (Wonder audit Part B): the toast lifetime joins Settings. The reader
-- is the advisor's toastState — the CLAMPED setting the next toast will
-- get — so the slider can never show a number the setter would refuse.
local function toastLifetime()
  local advisor = rawget(_G, "ChestAdvisor")
  if type(advisor) == "table" and type(advisor.toastState) == "function" then
    local state = advisor.toastState()
    if type(state) == "table" and type(state.lifetime) == "number" then
      return state.lifetime
    end
  end
  return 3.5 -- the shipped default (TOAST_DEFAULTS.lifetime)
end

local function glyphsOn()
  local advisor = rawget(_G, "ChestAdvisor")
  if type(advisor) == "table" and type(advisor._glyphsOn) == "function" then
    return advisor._glyphsOn() == true
  end
  return true -- audit C2: glyphs default on
end

-- B1 (Wonder audit Part B): bag arrows join the Settings family. The reader
-- is the advisor's own, the same one `/up bagmark` reports with: a missing
-- key reads as ON, so a character whose saved table predates the key keeps
-- the arrows it has always had.
local function bagmarkOn()
  local advisor = rawget(_G, "ChestAdvisor")
  if type(advisor) == "table" and type(advisor._bagMarkOn) == "function" then
    return advisor._bagMarkOn() == true
  end
  return true -- bag arrows default on (card t_ee6dec52)
end

-- Card t_1c9d5a17: the CONTEXT, read from the advisor's own table so this tab
-- cannot hold a second copy of the three words or of what they mean. Returns
-- the option array, the word in force and its one-line meaning; an advisor
-- that did not resolve returns nothing and the section degrades to its header.
local function contextState()
  local advisor = rawget(_G, "ChestAdvisor")
  local options = type(advisor) == "table" and advisor.contextOptions or nil
  if type(options) ~= "table" then return nil, nil, nil end
  local word = "leveling"
  if type(advisor.context) == "function" then
    local ok, w = pcall(advisor.context)
    if ok and type(w) == "string" then word = w end
  end
  local meaning = nil
  for _, opt in ipairs(options) do
    if opt.word == word then meaning = opt.meaning break end
  end
  return options, word, meaning
end

-- Card t_1b6c4893 (owner: "it should just be a settings option"): the TANK
-- POSTURE, read from the advisor's own table so this tab cannot hold a second
-- copy of the three words or their meanings — the same contract as
-- contextState above. Returns the option array and the word in force; an
-- advisor that did not resolve returns nothing and the section degrades to
-- its header. The fallback word is the posture default itself (balanced).
local function postureState()
  local advisor = rawget(_G, "ChestAdvisor")
  local options = type(advisor) == "table" and advisor.tankPostureOptions or nil
  if type(options) ~= "table" then return nil, nil end
  local word = "balanced"
  if type(advisor.tankPosture) == "function" then
    local ok, w = pcall(advisor.tankPosture)
    if ok and type(w) == "string" then word = w end
  end
  return options, word
end

local function syncShown(host)
  if not host then return end
  local detail = currentDetail()
  if host.detailFull then host.detailFull:SetChecked(detail == "full") end
  if host.detailCompact then host.detailCompact:SetChecked(detail == "compact") end
  if host.detailUpgrades then host.detailUpgrades:SetChecked(detail == "upgrades") end
  if host.tooltipCheck then host.tooltipCheck:SetChecked(tooltipLineOn()) end
  if host.toastCheck then host.toastCheck:SetChecked(toastOn()) end
  if host.glyphCheck then host.glyphCheck:SetChecked(glyphsOn()) end
  if host.bagmarkCheck then host.bagmarkCheck:SetChecked(bagmarkOn()) end

  local name, token = classIdentity()
  if host.classLabel then
    host.classLabel:SetText("Class: " .. name)
  end
  -- (fk/gearfor-dropdown) Role is folded into Gear for: no Melee/Spell/Auto
  -- row. A recorded `/up role` is named in the note (and the hover) instead.
  local role = recordedRole(token)
  if host.roleNote then
    host.roleNote:SetText(gearForNote(role))
  end
  -- (fk/gearfor-dropdown) the Gear-for dropdown shows what is in force.
  if host.gearForButton then
    local _, label = gearForState(token)
    setButtonText(host.gearForButton, label .. "  v")
    if host.gearForMenu and host.gearForMenu:IsShown() and host.rebuildGearForMenu then
      host.rebuildGearForMenu()
    end
  end

  -- Card t_1c9d5a17: exactly one context box is checked, always. The stored word
  -- is the truth and a click only ASKS the slash handler to change it, so a
  -- refused word leaves the tab showing the setting the player actually has.
  local options, word = contextState()
  if host.contextChecks then
    for _, opt in ipairs(options or {}) do
      local cb = host.contextChecks[opt.word]
      if cb then cb:SetChecked(opt.word == word) end
    end
  end
  -- Card t_1b6c4893: exactly one posture box is checked, always — the same
  -- radio behaviour as Context above. The stored word is the truth and a
  -- click only ASKS the slash handler to change it, so a refused word leaves
  -- the tab showing the setting the player actually has.
  local pOptions, pWord = postureState()
  if host.postureChecks then
    for _, opt in ipairs(pOptions or {}) do
      local cb = host.postureChecks[opt.word]
      if cb then cb:SetChecked(opt.word == pWord) end
    end
  end

  local osp = type(SF.OffSpecProvider) == "table" and SF.OffSpecProvider or nil
  local hasOffSpec = osp ~= nil and type(osp.label) == "function"
    and type(osp.specs) == "function" and type(osp.set) == "function"
  if host.offSpecHeader then
    if hasOffSpec then host.offSpecHeader:Show() else host.offSpecHeader:Hide() end
  end
  if host.offSpecNote then
    if hasOffSpec then host.offSpecNote:Show() else host.offSpecNote:Hide() end
  end
  if host.offSpecRow then
    if hasOffSpec then host.offSpecRow:Show() else host.offSpecRow:Hide() end
  end
  if hasOffSpec and host.offSpecButton then
    local okL, lbl = pcall(osp.label)
    local text = (okL and type(lbl) == "string" and lbl ~= "") and lbl or "Off"
    setButtonText(host.offSpecButton, text .. "  v")
    if host.offSpecMenu and host.offSpecMenu:IsShown() and host.rebuildOffSpecMenu then
      host.rebuildOffSpecMenu()
    end
  elseif host.offSpecMenu then
    host.offSpecMenu:Hide()
  end
end

-- Re-assert popup strata/level on EVERY open: Window.AttachTouchstone calls
-- StatForgeMainFrame:SetFrameStrata("MEDIUM") after initial build() when
-- Settings was the last-opened tab, recursively resetting every descendant
-- frame's strata back to MEDIUM (dropping the popup behind viewport/content
-- so About paints over it and viewport eats clicks).
local function elevateDropdown(menu, catcher, items)
  if type(catcher) == "table" then
    if type(catcher.SetFrameStrata) == "function" then catcher:SetFrameStrata("FULLSCREEN") end
    if type(catcher.SetFrameLevel) == "function" then catcher:SetFrameLevel(90) end
  end
  if type(menu) == "table" then
    if type(menu.SetFrameStrata) == "function" then menu:SetFrameStrata("FULLSCREEN_DIALOG") end
    if type(menu.SetFrameLevel) == "function" then menu:SetFrameLevel(100) end
    if type(menu.Raise) == "function" then pcall(menu.Raise, menu) end
  end
  if type(items) == "table" then
    for _, item in ipairs(items) do
      if type(item) == "table" then
        if type(item.SetFrameStrata) == "function" then item:SetFrameStrata("FULLSCREEN_DIALOG") end
        if type(item.SetFrameLevel) == "function" then item:SetFrameLevel(102) end
      end
    end
  end
end

-- Place a dropdown list inside the window: below its button when the
-- whole list fits above the host's bottom edge, above the button when
-- it does not. The lists are parented to the host precisely so the
-- viewport cannot clip them (fk/gearfor-dropdown) — the other side of
-- that coin is that nothing else bounds them either, and a list opened
-- from a low button hung off the bottom of the window over the game
-- world (the owner's v0.4.8-beta test). The host's own edges are the
-- bound; any read that fails keeps the drop below the button.
local function placeDropdownMenu(menu, btn, host)
  if type(menu) ~= "table" or type(btn) ~= "table" then return end
  if type(menu.ClearAllPoints) == "function" then menu:ClearAllPoints() end
  local flip = false
  if type(host) == "table"
    and type(btn.GetBottom) == "function" and type(btn.GetTop) == "function"
    and type(menu.GetHeight) == "function"
    and type(host.GetBottom) == "function" and type(host.GetTop) == "function" then
    local okB, btnB = pcall(btn.GetBottom, btn)
    local okT, btnT = pcall(btn.GetTop, btn)
    local okH, menuH = pcall(menu.GetHeight, menu)
    local okHB, hostB = pcall(host.GetBottom, host)
    local okHT, hostT = pcall(host.GetTop, host)
    if okB and okT and okH and okHB and okHT
      and type(btnB) == "number" and type(btnT) == "number"
      and type(menuH) == "number" and type(hostB) == "number"
      and type(hostT) == "number" then
      -- Below the button the list's foot lands at btnB - 2 - menuH;
      -- above it, its head lands at btnT + 2 + menuH. Flip only when
      -- below overflows the host AND above fits inside it.
      if btnB - 2 - menuH < hostB and btnT + 2 + menuH <= hostT then
        flip = true
      end
    end
  end
  if flip then
    menu:SetPoint("BOTTOMLEFT", btn, "TOPLEFT", 0, 2)
  else
    menu:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -2)
  end
end

local function attachOpaqueMenuBg(menu)
  if type(menu) ~= "table" or type(menu.CreateTexture) ~= "function" then return end
  local bg = menu:CreateTexture(nil, "BACKGROUND")
  if type(bg) ~= "table" then return end
  if type(bg.SetAllPoints) == "function" then bg:SetAllPoints(menu) end
  if type(bg.SetColorTexture) == "function" then
    -- Audit Bruce-V2: the menu ground is the palette's bg, not the
    -- blue-grey literal this helper and the two menu backdrops below
    -- used to carry — the one off-palette colour in the UI layer.
    bg:SetColorTexture(C.bg[1], C.bg[2], C.bg[3], 0.98)
  end
  menu.__opaqueBg = bg
end

local function buildOffSpecSection(host, content)
  local offHeader = SF.UI_CreateLabel(content, "Off-spec", "GameFontNormal")
  SF.UI_SetAccent(offHeader)
  host.offSpecHeader = offHeader

  local offNote = SF.UI_CreateLabel(content,
    "Optional second spec for tooltips, dungeon loot rolls, and quest rewards.",
    "GameFontHighlight")
  offNote:SetWidth(840)
  offNote:SetTextColor(C.textMuted[1], C.textMuted[2], C.textMuted[3])
  host.offSpecNote = offNote

  local offRow = CreateFrame("Frame", "TouchstoneOptOffSpecRow", content)
  offRow:SetSize(640, 28)
  local offBtn = SF.UI_CreateButton(offRow, "Off  v", 240, 24)
  offBtn:SetPoint("LEFT", offRow, "LEFT", 4, 0)

  local offMenu = CreateFrame("Frame", "TouchstoneOptOffSpecMenu", host, "BackdropTemplate")
  offMenu:SetSize(240, 24)
  if type(offMenu.SetFrameStrata) == "function" then offMenu:SetFrameStrata("FULLSCREEN_DIALOG") end
  if type(offMenu.SetToplevel) == "function" then offMenu:SetToplevel(true) end
  if type(offMenu.SetBackdrop) == "function" then
    offMenu:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8",
      edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    if type(offMenu.SetBackdropColor) == "function" then offMenu:SetBackdropColor(C.bg[1], C.bg[2], C.bg[3], 0.97) end
    if type(offMenu.SetBackdropBorderColor) == "function" then
      offMenu:SetBackdropBorderColor(C.accent[1], C.accent[2], C.accent[3], 0.6)
    end
  end
  attachOpaqueMenuBg(offMenu)
  offMenu:Hide()

  local offCatcher = CreateFrame("Frame", "TouchstoneOptOffSpecCatcher", host)
  offCatcher:SetAllPoints(rawget(_G, "UIParent") or host)
  if type(offCatcher.SetFrameStrata) == "function" then offCatcher:SetFrameStrata("FULLSCREEN") end
  offCatcher:EnableMouse(true)
  offCatcher:SetScript("OnMouseDown", function() offMenu:Hide() end)
  offCatcher:Hide()
  local offItems = {}
  offMenu:SetScript("OnShow", function()
    elevateDropdown(offMenu, offCatcher, offItems)
    offCatcher:Show()
  end)
  offMenu:SetScript("OnHide", function() offCatcher:Hide() end)

  local function rebuildOffSpecMenu()
    local osp = type(SF.OffSpecProvider) == "table" and SF.OffSpecProvider or nil
    if not osp then
      offMenu:Hide()
      return
    end
    local curKey = type(osp.getKey) == "function" and osp.getKey() or nil
    local choices = { { key = nil, label = "Off" } }
    local list = type(osp.specs) == "function" and osp.specs() or {}
    for _, entry in ipairs(type(list) == "table" and list or {}) do
      if type(entry) == "table" and type(entry.key) == "string" then
        choices[#choices + 1] = { key = entry.key, label = entry.name or entry.key }
      end
    end
    for i, c in ipairs(choices) do
      local item = offItems[i]
      if not item then
        item = SF.UI_CreateButton(offMenu, "", 236, 22)
        offItems[i] = item
      end
      item:ClearAllPoints()
      item:SetPoint("TOPLEFT", offMenu, "TOPLEFT", 2, -2 - (i - 1) * 22)
      setButtonText(item, (c.key == curKey and "> " or "") .. c.label)
      item.offSpecKey = c.key
      item:SetScript("OnClick", function(self)
        local p = type(SF.OffSpecProvider) == "table" and SF.OffSpecProvider or nil
        if p and type(p.set) == "function" then
          pcall(p.set, self.offSpecKey)
        end
        offMenu:Hide()
        syncShown(host)
      end)
      item:Show()
    end
    for i = #choices + 1, #offItems do offItems[i]:Hide() end
    offMenu:SetHeight(4 + #choices * 22)
  end
  host.rebuildOffSpecMenu = rebuildOffSpecMenu

  offBtn:SetScript("OnClick", function()
    if offMenu:IsShown() then offMenu:Hide() return end
    if host.gearForMenu then host.gearForMenu:Hide() end
    rebuildOffSpecMenu()
    elevateDropdown(offMenu, offCatcher, offItems)
    placeDropdownMenu(offMenu, offBtn, host)
    offMenu:Show()
  end)
  offBtn:SetScript("OnHide", function() offMenu:Hide() end)
  if type(offBtn.HookScript) == "function" then
    offBtn:HookScript("OnEnter", function(self)
      if not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine("Off-spec", C.accent[1], C.accent[2], C.accent[3])
      GameTooltip:AddLine("Pick an optional secondary spec for this character (same setting as Pack Settings and /mp offspec). When an item is not a Main-spec upgrade, tooltips, dungeon loot rolls, and quest rewards call out Off-spec upgrades. Applies live.",
        0.85, 0.85, 0.85, true)
      GameTooltip:Show()
    end)
    offBtn:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  end

  host.offSpecRow = offRow
  host.offSpecButton = offBtn
  host.offSpecMenu = offMenu
  host.offSpecItems = offItems
  host.offSpecCatcher = offCatcher
  if type(SF.optionControls) == "table" then
    SF.optionControls.offSpecButton = offBtn
  end
end

local function labelledCheck(parent, name, text)
  -- Anchoring is the caller's: a checkbox in a FLOWED stack is placed by the
  -- block's position (card t_4e5ad8a4), and a checkbox beside another control is
  -- anchored to that control. A y baked in here is exactly the kind of fixed
  -- offset that put two controls on the same line.
  local cb = CreateFrame("CheckButton", name, parent, "UICheckButtonTemplate")
  local label = SF.UI_CreateLabel(parent, text, "GameFontHighlight")
  label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
  cb.label = label
  return cb
end

-- Assigned below build(); build() calls it at the end, so the widgets exist by
-- the time it runs. A forward local keeps the flow ONE function that both the
-- build and every render go through.
local relayout

local function build(host)
  -- ---------------------------------------------------------------------
  -- Card t_4e5ad8a4 (defect 2): THE STACK FLOWS, and it scrolls.
  --
  -- The offsets this replaces (-24/-60/-94/-135/-152/-203/-258/-293/-309) were
  -- tuned to a 515-unit content area while the About block hung off the BOTTOM
  -- edge. Inside the unified window the body is smaller (441 units, measured on
  -- the owner's 2026-11-14 screenshot at window scale 1.00: the panel's interior
  -- spans 661 px at 1.5 px per unit), so the bottom-anchored block climbed into
  -- the fixed stack and printed the About paragraph over Role/Class/roleNote.
  -- The body's height is the WINDOW's business and has already changed twice, so
  -- nothing below is a y position: every block is anchored under the block above
  -- it, at that block's measured height (relayout()).
  --
  -- The content is taller than the body at every size this window has had (the
  -- stack above alone ends at ~369 and About needs 132; 501 > 441). A flow that
  -- simply grew would then draw its tail outside the panel, and nothing clips a
  -- child to its parent, so the flow lives on a scrolled content frame. The wheel
  -- moves the whole stack; the tab still opens at the top.
  local viewport = CreateFrame("Frame", "TouchstoneOptionsViewport", host)
  viewport:SetAllPoints(host)
  -- Mouse AND wheel: the documented pair for receiving OnMouseWheel (the two
  -- list tabs' viewports do the same). The viewport is the content's PARENT, so
  -- every control inside it is a level above and keeps its own clicks; only the
  -- empty body area lands here, and it is absorbed rather than reaching the
  -- camera (the window's own fill is what catches that elsewhere).
  viewport:EnableMouse(true)
  viewport:EnableMouseWheel(true)
  -- The content is TALLER than the body, so it has to be CLIPPED to it: nothing
  -- in this window clips a child to its parent by default, and without this the
  -- stack's tail would paint over the panel's border and the window around it —
  -- the very defect this card is about, moved from "over the text" to "over the
  -- chrome". Guarded because the API is not in every client this pack targets;
  -- on a client without it the content still scrolls, and the tail is drawn
  -- outside the panel while the stack is at the top (recorded, not hidden).
  if type(viewport.SetClipsChildren) == "function" then
    viewport:SetClipsChildren(true)
  end
  local content = CreateFrame("Frame", nil, viewport)
  content:SetPoint("TOPLEFT", viewport, "TOPLEFT", 0, 0)
  content:SetPoint("TOPRIGHT", viewport, "TOPRIGHT", 0, 0)
  host.viewport = viewport
  host.content = content
  host.scroll = 0

  -- The body's width is DERIVED — but in relayout(), not here (Phase 3
  -- fix): at build time the client has not sized the host yet, and a
  -- build-time measure fell back to the pre-rail width, which pushed the
  -- Context column and the long labels off the right edge in game
  -- (v0.3.22-beta). Widths set below are initials only; relayout re-derives
  -- them from the content frame's real width on every pass.

  local title = SF.UI_CreateLabel(content, "Options", "GameFontNormalLarge")
  SF.UI_SetAccent(title)
  if type(SF.ApplyHeadingFont) == "function" then SF.ApplyHeadingFont(title) end
  host.title = title

  local hideMini = StatForgeDB and StatForgeDB.minimapHide
  local cb1 = CreateFrame("CheckButton", nil, content, "UICheckButtonTemplate")
  cb1:SetChecked(not hideMini)
  local l1 = SF.UI_CreateLabel(content, "Show minimap button", "GameFontHighlight")
  l1:SetPoint("LEFT", cb1, "RIGHT", 4, 0)
  cb1:SetScript("OnClick", function(self)
    if not StatForgeDB then return end
    StatForgeDB.minimapHide = not self:GetChecked()
    SF.UpdateMinimapButton()
  end)
  host.minimapCheck = cb1

  -- Card t_b7b5f60c (audit U1 §4): diagnostics behind a BUTTON. The panel and
  -- the `/sf diag` / `/up diag` chat commands are unchanged — this is an
  -- additional surface, not a replacement, so the command path keeps working.
  local diagBtn = SF.UI_CreateButton(content, "Diagnostics", 160, 28)
  diagBtn:SetScript("OnClick", function() SF.ShowDiagnosticsPanel() end)
  local l2 = SF.UI_CreateLabel(content, "Copy this client's API report when a verdict looks wrong",
    "GameFontHighlight")
  l2:SetPoint("LEFT", diagBtn, "RIGHT", 10, 0)
  l2:SetTextColor(C.textMuted[1], C.textMuted[2], C.textMuted[3])
  host.diagButton = diagBtn

  -- Window scale. This slider and `/ts scale <0.5-1.5>` are the two controls;
  -- the number lives in the same StatForgeDB.ui.scale the window position uses.
  -- Card t_75261b9a: the mouse wheel is NOT one of them any more. The wheel is
  -- this client's camera zoom, and a window-level handler took it away whenever
  -- the panel was open, storing each stray scroll in StatForgeDB.ui.scale.
  -- The slider steps by 0.05. Applying the scale while the mouse is still down
  -- rescales the window under the cursor, so a small drag runs the value to the
  -- end of the track. A drag updates the label only; the scale is applied on
  -- mouse-up. A SetValue that is not a drag still applies immediately.
  local scaleLabel = SF.UI_CreateLabel(content, "Window scale", "GameFontHighlight")
  host.scaleLabel = scaleLabel

  local lo, hi = 0.5, 1.5
  if type(SF.WindowScaleBounds) == "function" then
    lo, hi = SF.WindowScaleBounds()
  end
  local SLIDER_STEP = 0.05
  local slider = CreateFrame("Slider", nil, content)
  slider:SetOrientation("HORIZONTAL")
  slider:SetSize(360, 20)
  slider:SetPoint("TOPLEFT", scaleLabel, "BOTTOMLEFT", 0, -3)
  slider:SetMinMaxValues(lo, hi)
  slider:SetValueStep(SLIDER_STEP)
  if type(slider.SetObeyStepOnDrag) == "function" then
    slider:SetObeyStepOnDrag(true)
  end
  local track = slider:CreateTexture(nil, "BACKGROUND")
  if type(track.SetColorTexture) == "function" then
    track:SetColorTexture(C.accentDim[1], C.accentDim[2], C.accentDim[3], 0.95)
  end
  track:SetPoint("LEFT", slider, "LEFT", 0, 0)
  track:SetPoint("RIGHT", slider, "RIGHT", 0, 0)
  track:SetHeight(6)
  local thumb = slider:CreateTexture(nil, "OVERLAY")
  thumb:SetSize(20, 20)
  local painted = false
  if type(thumb.SetTexture) == "function" then
    painted = thumb:SetTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
  end
  if not painted and type(thumb.SetColorTexture) == "function" then
    thumb:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
  end
  if type(slider.SetThumbTexture) == "function" then
    slider:SetThumbTexture(thumb)
  end
  local scaleValue = SF.UI_CreateLabel(content, "", "GameFontHighlight")
  scaleValue:SetPoint("LEFT", slider, "RIGHT", 12, 0)
  host.scaleValue = scaleValue
  host.scaleSlider = slider

  local function showScale(n)
    scaleValue:SetText(string.format("%.2f", n))
  end
  -- Snap to the slider step in hundredths so 0.05 stays exact.
  local function snapScale(value)
    if type(value) ~= "number" then return nil end
    local hundredths = math.floor(value * 100 + 0.5)
    return math.floor(hundredths / 5 + 0.5) * 5 / 100
  end
  local function applyScale(value)
    local stepped = snapScale(value)
    if type(stepped) ~= "number" then return end
    local applied = SF.SetWindowScale(stepped)
    local shown = type(applied) == "number" and applied or stepped
    showScale(shown)
  end
  local function dragInProgress(self)
    if self._dragging then return true end
    local mouseDown = rawget(_G, "IsMouseButtonDown")
    if type(mouseDown) ~= "function" then return false end
    local ok, down = pcall(mouseDown, "LeftButton")
    return ok and down or false
  end

  slider:SetScript("OnMouseDown", function(self)
    self._dragging = true
  end)
  slider:SetScript("OnMouseUp", function(self)
    self._dragging = false
    if type(self._pending) == "number" then
      local pending = self._pending
      self._pending = nil
      applyScale(pending)
    end
  end)
  slider:SetScript("OnValueChanged", function(self, value)
    if self._silent then return end
    if dragInProgress(self) then
      self._pending = snapScale(value) or value
      showScale(self._pending)
      return
    end
    applyScale(value)
  end)

  -- "What Touchstone shows". Every control writes through the slash handler
  -- that already owns the ChestAdvisorDB key, then syncShown re-reads it.
  local shows = SF.UI_CreateLabel(content, "What Touchstone shows", "GameFontNormal")
  SF.UI_SetAccent(shows)
  host.showsHeader = shows

  local detailLabel = SF.UI_CreateLabel(content, "Tooltip detail", "GameFontHighlight")
  host.detailLabel = detailLabel

  local detailFull = labelledCheck(content, "TouchstoneOptDetailFull", "Full")
  local detailCompact = labelledCheck(content, "TouchstoneOptDetailCompact", "Compact")
  local detailUpgrades = labelledCheck(content, "TouchstoneOptDetailUpgrades", "Upgrades only")
  -- One line of three: the row's first control is the block the flow places, and
  -- its neighbours hang off it, so they cannot separate when the stack moves.
  detailCompact:SetPoint("TOPLEFT", detailFull, "TOPLEFT", 134, 0)
  detailUpgrades:SetPoint("TOPLEFT", detailFull, "TOPLEFT", 304, 0)
  detailFull:SetScript("OnClick", function()
    advisorSlash("detail full")
    syncShown(host)
  end)
  detailCompact:SetScript("OnClick", function()
    advisorSlash("detail compact")
    syncShown(host)
  end)
  detailUpgrades:SetScript("OnClick", function()
    advisorSlash("detail upgrades")
    syncShown(host)
  end)
  host.detailFull = detailFull
  host.detailCompact = detailCompact
  host.detailUpgrades = detailUpgrades

  local detailHint = SF.UI_CreateLabel(content,
    "Full always includes the numbers. Compact shows them while Shift is held. Upgrades only hides not-an-upgrade lines.",
    "GameFontHighlight")
  detailHint:SetWidth(840)
  detailHint:SetTextColor(C.textMuted[1], C.textMuted[2], C.textMuted[3])
  host.detailHint = detailHint

  local tooltipCheck = labelledCheck(content, "TouchstoneOptTooltip", "Tooltip line")
  tooltipCheck:SetScript("OnClick", function(self)
    advisorSlash(self:GetChecked() and "tooltip on" or "tooltip off")
    syncShown(host)
  end)
  host.tooltipCheck = tooltipCheck

  local toastCheck = labelledCheck(content, "TouchstoneOptToast", "Upgrade toast")
  toastCheck:SetPoint("TOPLEFT", tooltipCheck, "TOPLEFT", 204, 0)
  toastCheck:SetScript("OnClick", function(self)
    advisorSlash(self:GetChecked() and "toast on" or "toast off")
    syncShown(host)
  end)
  host.toastCheck = toastCheck

  -- The glyphs check gets its own row in the flow (Phase 3 fix): its label
  -- is the tab's longest, it hung off the shows row at a fixed +404, and
  -- the rail-narrowed body left that no room — it clipped at the window's
  -- edge in v0.3.22-beta. B1's reasoning, applied to the row itself.
  local glyphCheck = labelledCheck(content, "TouchstoneOptGlyphs",
    "Colorblind-safe markers (+ on upgrades)")
  glyphCheck:SetScript("OnClick", function(self)
    advisorSlash(self:GetChecked() and "glyphs on" or "glyphs off")
    syncShown(host)
  end)
  host.glyphCheck = glyphCheck

  -- B1: the fourth member of the shows family gets its own row — the row
  -- above is full, and a checkbox squeezed beside the glyphs label would
  -- collide with it. It writes through the same slash handler as the slash
  -- command itself, then syncShown re-reads.
  local bagmarkCheck = labelledCheck(content, "TouchstoneOptBagMark", "Bag arrows")
  bagmarkCheck:SetScript("OnClick", function(self)
    advisorSlash(self:GetChecked() and "bagmark on" or "bagmark off")
    syncShown(host)
  end)
  host.bagmarkCheck = bagmarkCheck

  -- B10: how long the upgrade toast stays, as a slider under the shows
  -- family — the toast checkbox's own neighbour in spirit, on its own
  -- flowed block because the shows row is full. The pattern is the window
  -- scale slider's, for the same reason: a drag updates the label only and
  -- the value applies on mouse-up, so the control never moves under the
  -- cursor mid-drag. Writing goes through the slash setter
  -- (`toast lifetime <s>`), the one owner of ChestAdvisorDB.toast.lifetime,
  -- and the label always reads back the clamped setting it reports.
  local toastLifeLabel = SF.UI_CreateLabel(content, "Upgrade toast stays", "GameFontHighlight")
  host.toastLifeLabel = toastLifeLabel

  local toastLifeSlider = CreateFrame("Slider", nil, content)
  toastLifeSlider:SetOrientation("HORIZONTAL")
  toastLifeSlider:SetSize(240, 20)
  toastLifeSlider:SetPoint("TOPLEFT", toastLifeLabel, "BOTTOMLEFT", 0, -3)
  toastLifeSlider:SetMinMaxValues(1, 30)
  toastLifeSlider:SetValueStep(0.5)
  if type(toastLifeSlider.SetObeyStepOnDrag) == "function" then
    toastLifeSlider:SetObeyStepOnDrag(true)
  end
  local lifeTrack = toastLifeSlider:CreateTexture(nil, "BACKGROUND")
  if type(lifeTrack.SetColorTexture) == "function" then
    lifeTrack:SetColorTexture(C.accentDim[1], C.accentDim[2], C.accentDim[3], 0.95)
  end
  lifeTrack:SetPoint("LEFT", toastLifeSlider, "LEFT", 0, 0)
  lifeTrack:SetPoint("RIGHT", toastLifeSlider, "RIGHT", 0, 0)
  lifeTrack:SetHeight(6)
  local lifeThumb = toastLifeSlider:CreateTexture(nil, "OVERLAY")
  lifeThumb:SetSize(20, 20)
  local lifePainted = false
  if type(lifeThumb.SetTexture) == "function" then
    lifePainted = lifeThumb:SetTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
  end
  if not lifePainted and type(lifeThumb.SetColorTexture) == "function" then
    lifeThumb:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
  end
  if type(toastLifeSlider.SetThumbTexture) == "function" then
    toastLifeSlider:SetThumbTexture(lifeThumb)
  end
  local toastLifeValue = SF.UI_CreateLabel(content, "", "GameFontHighlight")
  toastLifeValue:SetPoint("LEFT", toastLifeSlider, "RIGHT", 12, 0)
  host.toastLifeValue = toastLifeValue
  host.toastLifeSlider = toastLifeSlider

  local function showLife(n)
    toastLifeValue:SetText(string.format("%gs", n))
  end
  -- Tenths, so the 0.5 step (and the 3.5 default) stay exact.
  local function snapLife(value)
    if type(value) ~= "number" then return nil end
    return math.floor(value * 10 + 0.5) / 10
  end
  local function applyLife(value)
    local stepped = snapLife(value)
    if type(stepped) ~= "number" then return end
    advisorSlash("toast lifetime " .. tostring(stepped))
    local applied = toastLifetime()
    toastLifeSlider._silent = true
    toastLifeSlider:SetValue(applied)
    toastLifeSlider._silent = false
    showLife(applied)
  end
  toastLifeSlider:SetScript("OnMouseDown", function(self)
    self._dragging = true
  end)
  toastLifeSlider:SetScript("OnMouseUp", function(self)
    self._dragging = false
    if type(self._pending) == "number" then
      local pending = self._pending
      self._pending = nil
      applyLife(pending)
    end
  end)
  toastLifeSlider:SetScript("OnValueChanged", function(self, value)
    if self._silent then return end
    if dragInProgress(self) then
      self._pending = snapLife(value) or value
      showLife(self._pending)
      return
    end
    applyLife(value)
  end)
  toastLifeSlider._silent = true
  toastLifeSlider:SetValue(toastLifetime())
  toastLifeSlider._silent = false
  showLife(toastLifetime())

  local resetBtn = SF.UI_CreateButton(content, "Reset to defaults", 180, 28)
  -- Card t_4ddeae90 (defect 2): ONE command, ONE chat line. This used to fire
  -- the four settings subcommands in a row, and the success echo prints once
  -- per call, so a single click produced four lines ("tooltip detail full",
  -- "tooltip on", "toast on", "marker glyphs off") where a hand-toggled setting
  -- prints one. `/up reset` restores the same four defaults through the SAME
  -- four writers (so each key still has exactly one owner) and echoes a single
  -- summary. No echo-suppression flag on the shared path: a quiet mode that
  -- leaked would silently kill the confirmation on the individual toggles,
  -- which is the regression this fix most invites.
  resetBtn:SetScript("OnClick", function()
    advisorSlash("reset")
    syncShown(host)
  end)
  local resetHint = SF.UI_CreateLabel(content, "Tooltip, toast, and marker glyphs. Also clears a chosen Gear-for spec (back to Auto). Does not clear /up role or the log.",
    "GameFontHighlight")
  resetHint:SetPoint("LEFT", resetBtn, "RIGHT", 10, 0)
  resetHint:SetPoint("RIGHT", content, "RIGHT", -16, 0)
  resetHint:SetJustifyH("LEFT")
  if type(resetHint.SetJustifyV) == "function" then
    resetHint:SetJustifyV("MIDDLE")
  end
  if type(resetHint.SetWordWrap) == "function" then
    resetHint:SetWordWrap(true)
  end
  resetHint:SetTextColor(C.textMuted[1], C.textMuted[2], C.textMuted[3])
  host.resetButton = resetBtn

  -- (fk/gearfor-dropdown) The section is Gear for now (Role is folded into it);
  -- the region keeps its name because the Context column hangs off it.
  local roleHeader = SF.UI_CreateLabel(content, "Gear for", "GameFontNormal")
  SF.UI_SetAccent(roleHeader)
  host.roleHeader = roleHeader

  local classLabel = SF.UI_CreateLabel(content, "Class:", "GameFontHighlight")
  host.classLabel = classLabel
  -- The reset control and class label are unnamed, so tests reach them here.
  -- Named checkboxes and the role row register themselves in CreateFrame.
  SF.optionControls = {
    reset = resetBtn,
    classLabel = classLabel,
  }

  local roleNote = SF.UI_CreateLabel(content, "", "GameFontHighlight")
  roleNote:SetWidth(840)
  roleNote:SetTextColor(C.textMuted[1], C.textMuted[2], C.textMuted[3])
  host.roleNote = roleNote


  -- (fk/gearfor-dropdown) GEAR FOR, option A with Role folded in (Mightie,
  -- Nov 29): the single control for which spec Touchstone judges gear for.
  -- The Melee/Spell/Auto row is gone; `/up role` still works as a command and
  -- a recorded role is named in the note and the hover. The button opens a list:
  -- Auto first, labelled with what Auto follows ("Auto (Holy)"), then the
  -- class's specs. A pick calls ChestAdvisor.setGearFor, which stores the key
  -- per character (Auto stores "auto") and rescans. The wording is a
  -- placeholder; the owner approves it.
  local gearRow = CreateFrame("Frame", "TouchstoneOptGearForRow", content)
  gearRow:SetSize(640, 28)
  local gearBtn = SF.UI_CreateButton(gearRow, "Auto  v", 240, 24)
  gearBtn:SetPoint("LEFT", gearRow, "LEFT", 4, 0)
  -- The list is parented to the HOST, not to `content`: the viewport clips
  -- `content`, and a list near the bottom of the body must not be cut off.
  local gearMenu = CreateFrame("Frame", "TouchstoneOptGearForMenu", host, "BackdropTemplate")
  gearMenu:SetSize(240, 24)
  -- (fk/touchstone-data-refresh) one strata above the outside-click catcher
  -- below, which is one above the window (DIALOG). Strata only orders the
  -- frames; nothing about how the list looks changes.
  if type(gearMenu.SetFrameStrata) == "function" then gearMenu:SetFrameStrata("FULLSCREEN_DIALOG") end
  if type(gearMenu.SetToplevel) == "function" then gearMenu:SetToplevel(true) end
  if type(gearMenu.SetBackdrop) == "function" then
    gearMenu:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8",
      edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    if type(gearMenu.SetBackdropColor) == "function" then gearMenu:SetBackdropColor(C.bg[1], C.bg[2], C.bg[3], 0.97) end
    if type(gearMenu.SetBackdropBorderColor) == "function" then
      gearMenu:SetBackdropBorderColor(C.accent[1], C.accent[2], C.accent[3], 0.6)
    end
  end
  attachOpaqueMenuBg(gearMenu)
  gearMenu:Hide()
  -- (fk/touchstone-data-refresh) A click anywhere outside the open list closes
  -- it, the way a client dropdown does. An invisible, mouse-enabled catcher
  -- covers the screen in the strata between the window and the list, and is
  -- shown only while the list is: the outside click lands on it (and is used up
  -- closing the list), a click on an item still reaches the item, and a click on
  -- the button closes the list just as the button's own toggle would. The
  -- catcher draws nothing. It is parented to the host so it can never outlive
  -- the window, and anchored to the whole screen so a click beside the window
  -- closes the list too.
  local gearCatcher = CreateFrame("Frame", "TouchstoneOptGearForCatcher", host)
  gearCatcher:SetAllPoints(rawget(_G, "UIParent") or host)
  if type(gearCatcher.SetFrameStrata) == "function" then gearCatcher:SetFrameStrata("FULLSCREEN") end
  gearCatcher:EnableMouse(true)
  gearCatcher:SetScript("OnMouseDown", function() gearMenu:Hide() end)
  gearCatcher:Hide()
  local gearItems = {}
  gearMenu:SetScript("OnShow", function()
    elevateDropdown(gearMenu, gearCatcher, gearItems)
    gearCatcher:Show()
  end)
  gearMenu:SetScript("OnHide", function() gearCatcher:Hide() end)
  local function rebuildGearForMenu()
    local _, token = classIdentity()
    local key, _, choices = gearForState(token)
    for i, c in ipairs(choices) do
      local item = gearItems[i]
      if not item then
        item = SF.UI_CreateButton(gearMenu, "", 236, 22)
        gearItems[i] = item
      end
      item:ClearAllPoints()
      item:SetPoint("TOPLEFT", gearMenu, "TOPLEFT", 2, -2 - (i - 1) * 22)
      setButtonText(item, (c.key == key and "> " or "") .. c.label)
      item.gearKey = c.key
      item:SetScript("OnClick", function(self)
        setGearFor(self.gearKey)
        gearMenu:Hide()
        syncShown(host)
      end)
      item:Show()
    end
    for i = #choices + 1, #gearItems do gearItems[i]:Hide() end
    gearMenu:SetHeight(4 + #choices * 22)
  end
  host.rebuildGearForMenu = rebuildGearForMenu
  gearBtn:SetScript("OnClick", function()
    if gearMenu:IsShown() then gearMenu:Hide() return end
    if host.offSpecMenu then host.offSpecMenu:Hide() end
    rebuildGearForMenu()
    elevateDropdown(gearMenu, gearCatcher, gearItems)
    placeDropdownMenu(gearMenu, gearBtn, host)
    gearMenu:Show()
  end)
  -- Scrolling the stack away or leaving the tab hides the button; the list goes
  -- with it rather than floating over another tab.
  gearBtn:SetScript("OnHide", function() gearMenu:Hide() end)
  -- The plate's own hover paint stays: the hint is HOOKED on, where the client
  -- offers HookScript.
  if type(gearBtn.HookScript) == "function" then
    gearBtn:HookScript("OnEnter", function(self)
      if not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine("Gear for", C.accent[1], C.accent[2], C.accent[3])
      local _, tok = classIdentity()
      for _, line in ipairs(gearForHint(recordedRole(tok))) do
        GameTooltip:AddLine(line, 0.85, 0.85, 0.85, true)
      end
      GameTooltip:Show()
    end)
    gearBtn:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  end
  host.gearForRow = gearRow
  -- The hover's lines, for a test (the client tooltip is not readable back).
  host.gearForHint = function()
    local _, tok = classIdentity()
    return gearForHint(recordedRole(tok))
  end
  host.gearForButton = gearBtn
  host.gearForMenu = gearMenu
  host.gearForItems = gearItems
  host.gearForCatcher = gearCatcher

  -- Card t_1c9d5a17: the CONTEXT — what the advice is judged for. It is the
  -- other per-character judgement setting (the role picks WHICH stat order the
  -- character is judged by; the context picks what the character is doing), so
  -- it shares this section's rows instead of opening a section of its own: the
  -- tab's vertical budget was spent in full by t_4ddeae90 (432 of the 515 units
  -- are widget height), and a row of its own would push the About block off the
  -- panel. The right-hand column beside the role is empty, so the heading and
  -- the three boxes live there and no existing widget moves.
  --
  -- WHY x 560. The role note (an 820-wide label) is one short sentence on the
  -- same row as the heading; the context column has to start to the right of it
  -- without guessing at glyph widths. The bound is taken from this tab's own
  -- shipped layout: the tooltip-detail hint is 115 characters inside a declared
  -- 820 units on ONE line (its chain height is 12), i.e. at most 7.13 units per
  -- character. The role note's longest sentence is 60 characters — 428 by that
  -- measure — and even a 7.5/character face would put it at 450, so x 560 clears
  -- it by 110 units. The same arithmetic (110-unit slots, the last label ending
  -- by 843 in a 891-unit content frame) is asserted in
  -- tests/t_1c9d5a17-settings.js rather than left as a hope.
  --
  -- The three words, their labels and their meanings come from the advisor's
  -- table (ChestAdvisor.contextOptions): the command and this tab cannot drift.
  -- A host whose advisor did not resolve draws the heading and no boxes rather
  -- than a second, hand-copied list of words.
  --
  -- Audit A3 (pack defect): the heading was the one region of this stack still
  -- parented to `host` and pinned at the old fixed layout's (560, -293). The flow
  -- (card t_4e5ad8a4) moves every block by moving `content`, so when the wheel
  -- scrolled the stack the Role heading it sits beside moved and this one did not,
  -- and nothing clipped it. It now lives on `content` and hangs off the Role
  -- heading's own top, 540 units to its right: the same 560 column, the same row,
  -- and no y of its own, so it goes wherever relayout() puts Role. The boxes hang
  -- off this heading (below), so the whole column scrolls and clips as one.
  local contextHeader = SF.UI_CreateLabel(content, "Context", "GameFontNormal")
  contextHeader:SetPoint("TOPLEFT", roleHeader, "TOPLEFT", 540, 0)
  -- Fold (MightiePack host): the heading is painted with the accent IN FORCE and
  -- registered for the host's late repaint through the pin's own hook. In force
  -- means the host's claimed palette when one was claimed (SF.SetTheme), and the
  -- module's own teal otherwise — so standalone this paints exactly the colour the
  -- pin paints, and hosted it never leaves one teal heading inside a themed window.
  local function paintContextHeader()
    local ac = (type(SF.ThemeAccent) == "function" and SF.ThemeAccent()) or C.accent
    contextHeader:SetTextColor(ac[1], ac[2], ac[3])
  end
  paintContextHeader()
  if type(SF.OnAccentRepaint) == "function" then
    SF.OnAccentRepaint(paintContextHeader)
  end
  host.contextHeader = contextHeader

  host.contextChecks = {}
  local contextOptions = contextState()
  -- Card t_ce1c4a4f (pack defect): the row's anchor. The fixed offset is
  -- gone with the layout this loop outlived; the boxes flow off the heading
  -- and off each other instead.
  local contextRow
  for _, opt in ipairs(contextOptions or {}) do
    -- Audit A3: on `content`, like every other control in the stack, so the
    -- viewport clips them with the rest of it.
    local cb = labelledCheck(content, "TouchstoneOptContext" .. opt.label, opt.label)
    -- Card t_ce1c4a4f (pack defect): THIS LOOP IS THE CALLER THE SIGNATURE
    -- CHANGE FORGOT. labelledCheck no longer anchors — card t_4e5ad8a4 moved
    -- placement to the caller — and this call still passed the ghost of the old
    -- fixed layout, (contextX, -309), which Lua discarded. All three boxes
    -- landed on the parent's origin, on top of each other, because nothing in
    -- this loop anchored `cb` at all. The caller anchors them now: the first
    -- under the Context heading, each next one under the previous box.
    --
    -- They STACK; they no longer run in a row. The row stepped 110 units a
    -- box from a heading relayout parks 208 from the content's right edge,
    -- so the row needed ~300 units the column never had: in the owner's
    -- v0.3.26 check the Dungeon label clipped at the edge ('Dungeo') and
    -- Raid sat off the window entirely. A stack needs one box's width,
    -- which the column has at any window size; the flow below pays for its
    -- height (gearRowHeight), so it can never reach the About block either.
    if contextRow == nil then
      cb:SetPoint("TOPLEFT", contextHeader, "BOTTOMLEFT", 0, -4)
    else
      cb:SetPoint("TOPLEFT", contextRow, "BOTTOMLEFT", 0, -2)
    end
    contextRow = cb
    cb:SetScript("OnClick", function()
      advisorSlash("context " .. opt.word)
      syncShown(host)
    end)
    -- The one-line meaning, where a player looks for it: on the control. The
    -- checked box already says WHICH context is in force; the hover says what
    -- that situation means for the advice.
    cb:SetScript("OnEnter", function(self)
      if not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine("Context: " .. opt.label,
        C.accent[1], C.accent[2], C.accent[3])
      GameTooltip:AddLine(opt.meaning, 0.85, 0.85, 0.85, true)
      GameTooltip:AddLine("The situation your gear advice is judged for.",
        0.6, 0.6, 0.6, true)
      GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    host.contextChecks[opt.word] = cb
  end
  -- The heading is unnamed, so a test reaches it the way it reaches the reset
  -- button and the class label.
  if type(SF.optionControls) == "table" then
    SF.optionControls.contextHeader = contextHeader
    SF.optionControls.contextChecks = host.contextChecks
  end

  -- Card t_1b6c4893 (owner: the posture should be a settings option, not a
  -- command to type in chat): the TANK POSTURE control — the same shape as
  -- the Context column above: a heading, one check box per entry of
  -- ChestAdvisor.tankPostureOptions (Survival-first / Balanced / Threat-first),
  -- stacked, and `/up posture` staying the ONE writer. The words, labels and
  -- meanings come from the advisor's own table; a host whose advisor did not
  -- resolve draws the heading and no boxes rather than a second, hand-copied
  -- list.
  local postureHeader = SF.UI_CreateLabel(content, "Tank posture", "GameFontNormal")
  -- The column hangs off the Context stack: its top under the last Context
  -- box when the advisor offered contexts, else under the Context heading
  -- itself. Like every control in the stack it lives on `content`, so the
  -- viewport clips it with the rest, and it goes wherever relayout() puts the
  -- Context column (the boxes hang off the heading; the heading hangs off the
  -- Role heading's row — no y of its own).
  if contextRow ~= nil then
    postureHeader:SetPoint("TOPLEFT", contextRow, "BOTTOMLEFT", 0, -10)
  else
    postureHeader:SetPoint("TOPLEFT", contextHeader, "BOTTOMLEFT", 0, -10)
  end
  local function paintPostureHeader()
    local ac = (type(SF.ThemeAccent) == "function" and SF.ThemeAccent()) or C.accent
    postureHeader:SetTextColor(ac[1], ac[2], ac[3])
  end
  paintPostureHeader()
  if type(SF.OnAccentRepaint) == "function" then
    SF.OnAccentRepaint(paintPostureHeader)
  end
  host.postureHeader = postureHeader

  host.postureChecks = {}
  local postureOptions = postureState()
  -- The boxes STACK under their heading and under each other, exactly as the
  -- Context boxes do (the row layout clipped at the window edge — see the
  -- comment above); the gearRowHeight flow pays for the column's reach, so
  -- the About block starts under it and nothing lands on the parent's origin.
  local postureRow
  for _, opt in ipairs(postureOptions or {}) do
    local cb = labelledCheck(content, "TouchstoneOptPosture" .. opt.label, opt.label)
    if postureRow == nil then
      cb:SetPoint("TOPLEFT", postureHeader, "BOTTOMLEFT", 0, -4)
    else
      cb:SetPoint("TOPLEFT", postureRow, "BOTTOMLEFT", 0, -2)
    end
    postureRow = cb
    cb:SetScript("OnClick", function()
      advisorSlash("posture " .. opt.word)
      syncShown(host)
    end)
    -- The one-line meaning on the control, same as Context: the checked box
    -- says WHICH posture is in force; the hover says what it means.
    cb:SetScript("OnEnter", function(self)
      if not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine("Tank posture: " .. opt.label,
        C.accent[1], C.accent[2], C.accent[3])
      GameTooltip:AddLine(opt.meaning, 0.85, 0.85, 0.85, true)
      GameTooltip:AddLine("How much a threat loss may veto a threat gain for tank specs.",
        0.6, 0.6, 0.6, true)
      GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    host.postureChecks[opt.word] = cb
  end
  -- The heading is unnamed, so a spec reaches it the way it reaches the
  -- Context heading: through the registry.
  if type(SF.optionControls) == "table" then
    SF.optionControls.postureHeader = postureHeader
    SF.optionControls.postureChecks = host.postureChecks
  end

  buildOffSpecSection(host, content)

  -- The About block is the stack's LAST block, so it lives on `content` like
  -- every block above it: relayout() places it under the role row, and the
  -- viewport's clip is what keeps its tail inside the panel until the wheel
  -- brings it up.
  --
  -- History, because this is the second time its tail left the panel. Card
  -- t_4ddeae90 pinned the block to the BOTTOM of a fixed 515-unit stack so it
  -- could not fall outside at any line height. Card t_4e5ad8a4 then replaced
  -- the fixed stack with the flow and the clipped viewport, moved every block
  -- onto `content` -- and left this one parented to `host`. relayout() still
  -- re-anchored it under the role row, so it scrolled, but a region is clipped
  -- only by a clipping ANCESTOR and `host` is the viewport's parent, not its
  -- child: at the top of the scroll the About paragraph, the Commands line and
  -- the Tip line drew below the panel's bottom edge (owner, 2026-11-22, window
  -- scale 1.00). Same miss as the Context heading (audit A3).
  -- tests/touchstone_settings_clip_spec.lua pins it.
  local about = SF.UI_CreateLabel(content, "", "GameFontHighlight")
  about:SetWidth(840)
  about:SetJustifyH("LEFT")
  -- The heading carries the accent as a colour CODE inside the string, so no
  -- SetTextColor can repaint it. It is built through ONE function that a host's
  -- palette repaint (SF.RepaintAccent) re-runs, which is what makes a theme
  -- claimed after this tab was built reach the About block too.
  local function aboutText()
    return
      SF.Accent("About") .. "\n\n" ..
      "Touchstone v" .. SF.VERSION .. "  ·  Classic Era item advisor\n" ..
      "Hover a piece of gear in your bags. A green arrow marks an upgrade;\n" ..
      "nothing is marked when an item is not an upgrade.\n" ..
      "On the character sheet, the green arrow means a bag item is an upgrade for that slot.\n" ..
      "The Upgrades tab lists every item the advisor has judged; the Log tab\n" ..
      "shows the times you equipped an item it called not an upgrade.\n" ..
      -- B12 (card t_4412b04b): the command list named /sf and the retired
      -- /statforge but omitted the canonical /touchstone and the /ts the player
      -- types. Both command surfaces (here and the minimap tooltip) now agree.
      "Commands:  |cffffffff/touchstone|r  ·  |cffffffff/ts|r  ·  |cffffffff/sf|r" ..
      "  ·  |cffffffff/up|r  ·  |cffffffff/ts help|r  ·  |cffffffff/up role|r  ·  |cffffffff/up log|r  ·  |cffffffff/up diag|r\n\n" ..
      "Tip: run |cffffffff/sf diag|r when a verdict looks wrong; it reports this client's API surface."
  end
  about:SetText(aboutText())
  if type(SF.OnAccentRepaint) == "function" then
    SF.OnAccentRepaint(function() about:SetText(aboutText()) end)
  end
  about:SetTextColor(C.textMuted[1], C.textMuted[2], C.textMuted[3])
  host.about = about
  -- Card t_07f778ca, review 2: this block carries the accent as a COLOUR CODE
  -- inside the string, which no SetTextColor repaint can reach. Register a
  -- repaint so a body adopted after this tab was built does not keep the
  -- module's teal code in its first line.
  if type(SF.OnAccentRepaint) == "function" and type(SF.UI_AccentText) == "function" then
    local rest = tostring(about:GetText()):gsub("^|cff%x+About|r", "", 1)
    SF.OnAccentRepaint(function()
      about:SetText(SF.UI_AccentText("About") .. rest)
    end)
  end

  -- The stack, in draw order. Each entry is { region, x, gap, h }:
  --   region — the block's top-left owner (a composite block owns its first row);
  --   x      — the block's left edge, in content units (a COLUMN, not a layout);
  --   gap    — the space above it;
  --   h      — optional, the block's height when it is more than one region tall.
  -- There is no y anywhere: relayout() derives it as the sum of the gaps and the
  -- measured heights above. Adding a control means adding a line here.
  -- The Context stack hangs off the Role heading and reaches below the
  -- gear row's own bottom; the flow measures THIS block by the further of
  -- the two, so the About block starts under both columns, never inside
  -- the stack's last box.
  local function gearRowHeight()
    local gh = gearRow:GetHeight() or 0
    local checks = host.contextChecks
    local last = type(checks) == "table"
      and (checks.raid or checks.dungeon or checks.leveling) or nil
    -- Card t_1b6c4893: the Tank posture column hangs BELOW the Context
    -- column, so when the advisor offered postures its last box is the deeper
    -- reach of the two, and it is what the flow measures by. Same measurement
    -- either way: the further of the gear row's own bottom and the stack's.
    local pchecks = host.postureChecks
    if type(pchecks) == "table" then
      local plast = pchecks["threat-first"] or pchecks["balanced"]
        or pchecks["survival-first"]
      if type(plast) == "table" then last = plast end
    end
    if type(last) == "table" and type(last.GetBottom) == "function"
      and type(gearRow.GetTop) == "function" then
      local t, b = gearRow:GetTop(), last:GetBottom()
      if type(t) == "number" and type(b) == "number" and t - b > gh then
        return t - b
      end
    end
    return gh
  end

  host.blocks = {
    { region = title,       x = 20, gap = 4 },
    { region = cb1,         x = 16, gap = 8 },
    { region = diagBtn,     x = 16, gap = 10 },
    { region = scaleLabel,  x = 20, gap = 10,
      h = function() return (scaleLabel:GetHeight() or 0) + 3 + (slider:GetHeight() or 0) end },
    { region = shows,       x = 20, gap = 10 },
    { region = detailLabel, x = 20, gap = 6 },
    { region = detailFull,  x = 16, gap = 4 },
    { region = detailHint,  x = 20, gap = 4 },
    { region = tooltipCheck, x = 16, gap = 6 },
    { region = glyphCheck,   x = 16, gap = 4 },
    { region = bagmarkCheck, x = 16, gap = 4 },
    { region = toastLifeLabel, x = 20, gap = 8,
      h = function() return (toastLifeLabel:GetHeight() or 0) + 3 + (toastLifeSlider:GetHeight() or 0) end },
    { region = resetBtn,    x = 16, gap = 10,
      h = function() return math.max(resetBtn:GetHeight() or 0, resetHint:GetHeight() or 0) end },
    { region = roleHeader,  x = 20, gap = 10 },
    { region = classLabel,  x = 20, gap = 4 },
    { region = roleNote,    x = 20, gap = 4 },
    { region = gearRow,     x = 16, gap = 6, h = gearRowHeight },
    { region = host.offSpecHeader, x = 20, gap = 10 },
    { region = host.offSpecNote,   x = 20, gap = 4 },
    { region = host.offSpecRow,    x = 16, gap = 6 },
    { region = about,       x = 20, gap = 8 },
  }

  -- The wheel moves the stack. It reads nothing else and stores nothing: the
  -- scale slider and `/ts scale` remain the only scale controls (card
  -- t_75261b9a), and this handler exists because the content is taller than the
  -- body, not because the wheel has a new meaning.
  viewport:SetScript("OnMouseWheel", function(_, delta)
    -- Wheel down (the client's -1) moves the stack UP: same sign convention as
    -- the two list tabs' scrollBy(-(delta or 0)).
    -- VB-5 (Jia round-2 audit): clamp against the last known range FIRST
    -- and skip the relayout when the clamped value is the scroll already
    -- applied — at either end of the stack every further tick re-flowed
    -- the whole tab for a picture that cannot change. relayout still
    -- re-clamps against the live range when it does run.
    local step = (delta or 0) * 24
    if step == 0 then return end
    local cur = host.scroll or 0
    local target = cur - step
    local maxScroll = host.scrollMax or 0
    if target < 0 then target = 0 end
    if target > maxScroll then target = maxScroll end
    if target == cur then return end
    host.scroll = target
    -- An open list belongs to the spot it opened at: scrolling moves
    -- its button, and the list — parented to the host, outside the
    -- viewport's clip — would follow the button out of the window and
    -- hang over the game world. It closes instead, the same end the
    -- button's own OnHide gives it when the tab is left.
    if host.gearForMenu then host.gearForMenu:Hide() end
    if host.offSpecMenu then host.offSpecMenu:Hide() end
    relayout(host)
  end)

  host.__optionsBuilt = true
  syncShown(host)
  relayout(host)
end

-- Card t_4e5ad8a4: the flow. Every block is placed under the block above it, at
-- that block's MEASURED height, so:
--   * no absolute y offset exists to be wrong when the body changes size;
--   * a label that grows a line (a two-line class name, a wrapped hint) pushes
--     everything under it down instead of being overprinted;
--   * the About block starts where the role row ends, so it can never climb into
--     Role/Class -- the defect this card is about.
-- The content frame's height is the flow's own total; the wheel scrolls it.
relayout = function(host)
  local content = type(host) == "table" and host.content or nil
  if type(content) ~= "table" or type(host.blocks) ~= "table" then return end
  -- Widths, derived HERE (Phase 3 fix): the content frame's real width,
  -- read on every pass — build time is too early (the client has not sized
  -- the host), and the rail narrowed the body, so the pre-rail constants
  -- pushed the Context column and the long labels off the right edge in
  -- game. The paragraphs go first: the flow below measures their heights,
  -- and a height measured at the wrong width is the wrong height.
  local w = content:GetWidth() or 0
  if type(w) ~= "number" or w <= 0 then w = 868 end
  if host.detailHint then host.detailHint:SetWidth(w - 28) end
  if host.roleNote then host.roleNote:SetWidth(w - 28) end
  if host.about then host.about:SetWidth(w - 28) end
  if host.gearForRow then host.gearForRow:SetWidth(math.min(640, w - 24)) end
  if host.offSpecNote then host.offSpecNote:SetWidth(w - 28) end
  if host.offSpecRow then host.offSpecRow:SetWidth(math.min(640, w - 24)) end
  if host.contextHeader and host.roleHeader then
    host.contextHeader:ClearAllPoints()
    host.contextHeader:SetPoint("TOPLEFT", host.roleHeader, "TOPLEFT",
      math.max(340, w - 208), 0)
  end
  local y = 0
  for _, b in ipairs(host.blocks) do
    local r = b.region
    -- A hidden block takes no room at all: the role row is hidden for a class
    -- with one stat order, and a 28-unit hole where a control used to be is the
    -- same class of bug as a fixed offset.
    local shown = (type(r) ~= "table") or (type(r.IsShown) ~= "function") or r:IsShown()
    if type(r) == "table" and shown then
      y = y + (b.gap or 0)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", content, "TOPLEFT", b.x or 20, -y)
      local h
      if type(b.h) == "function" then h = b.h() else h = r:GetHeight() end
      if type(h) ~= "number" then h = 0 end
      y = y + h
    end
  end
  content:SetHeight(math.max(y, 1))

  -- Clamp the scroll to what the stack actually needs: a short body scrolls, a
  -- tall one does not, and neither can be scrolled into blank space.
  local viewport = host.viewport
  local overflow = 0
  if type(viewport) == "table" then
    overflow = math.max(0, (content:GetHeight() or 0) - (viewport:GetHeight() or 0))
  end
  local v = host.scroll or 0
  if v < 0 then v = 0 end
  if v > overflow then v = overflow end
  host.scroll = v
  host.scrollMax = overflow
  -- Re-anchor the content: it hangs off the viewport's top, moved UP by v.
  content:ClearAllPoints()
  content:SetPoint("TOPLEFT", viewport, "TOPLEFT", 0, v)
  content:SetPoint("TOPRIGHT", viewport, "TOPRIGHT", 0, v)
end

-- Read-only snapshot for the layout spec, the same convention the list tabs use
-- (SF.UpgradesTabState / SF.LogTabState): the tab reports the very regions it
-- placed, and re-derives nothing.
function SF.OptionsTabLayout()
  local host = currentHost
  if type(host) ~= "table" then return nil end
  return {
    host = host,
    content = host.content,
    viewport = host.viewport,
    blocks = host.blocks,
    scroll = host.scroll or 0,
    scrollMax = host.scrollMax or 0,
  }
end

-- Repopulate: refresh the one control whose state can change while the window
-- has been closed. Nothing is created here on a revisit (B8).
local function render(host)
  if not host.__optionsBuilt then build(host) end
  currentHost = host
  local hideMini = StatForgeDB and StatForgeDB.minimapHide
  if host.minimapCheck then host.minimapCheck:SetChecked(not hideMini) end
  if host.scaleSlider and type(SF.GetWindowScale) == "function" then
    host.scaleSlider._silent = true
    host.scaleSlider:SetValue(SF.GetWindowScale())
    host.scaleSlider._silent = false
    if host.scaleValue then
      host.scaleValue:SetText(string.format("%.2f", SF.GetWindowScale()))
    end
  end
  if host.toastLifeSlider then
    host.toastLifeSlider._silent = true
    host.toastLifeSlider:SetValue(toastLifetime())
    host.toastLifeSlider._silent = false
    if host.toastLifeValue then
      host.toastLifeValue:SetText(string.format("%gs", toastLifetime()))
    end
  end
  syncShown(host)
  -- syncShown rewrites the class line and the role note, and either can wrap to a
  -- different number of lines. Re-flow AFTER the text, every time (card
  -- t_4e5ad8a4): a stack laid out before the text is a stack laid out for the
  -- wrong text.
  relayout(host)
end

function SF.RefreshOffSpecSettings()
  if type(currentHost) == "table" and currentHost.__optionsBuilt then
    syncShown(currentHost)
    relayout(currentHost)
  end
end

local function release()
end

SF.RegisterTab("options", render, release)
