-- tests/support/whispers.lua — the loader the Whispers specs share.
--
-- Loads the twelve engine files of MightiePack/Modules/Whispers/ in TOC order
-- into a fresh package table (exactly the contract the client gives them:
-- `local addonName, pkg = ...`), and builds a headless runtime over fresh
-- stores. No client emulator — each spec stubs only the globals its scenario
-- answers, and a missing global reads as nil on purpose.

local H = {}

H.FILES = {
  "Identity.lua",
  "TextLimits.lua",
  "MessageSplit.lua",
  "Retention.lua",
  "Store.lua",
  "Transport.lua",
  "Comm.lua",
  "Who.lua",
  "Pending.lua",
  "Ingest.lua",
  "Send.lua",
  "Filters.lua",
  "Core.lua",
}

-- Returns pkg, W (pkg.Whispers). pkg.Print collects into pkg.printed.
function H.Load(root)
  local pkg = { addonName = "MightiePack" }
  pkg.printed = {}
  pkg.Print = function(msg)
    pkg.printed[#pkg.printed + 1] = tostring(msg)
  end
  for _, name in ipairs(H.FILES) do
    local path = root .. "/MightiePack/Modules/Whispers/" .. name
    local chunk, err = loadfile(path)
    assert(chunk, "loadfile(" .. path .. "): " .. tostring(err))
    local ok, runErr = pcall(chunk, "MightiePack", pkg)
    assert(ok, "load " .. path .. ": " .. tostring(runErr))
  end
  return pkg, pkg.Whispers
end

-- A headless runtime over fresh stores (never SavedVariables).
-- opts: settings, accountState, characterState, localProfileId,
-- localPlayerName, localPlayerClassTag, now, chatApi, bnetApi,
-- playerInfoByGUID.
function H.NewRuntime(W, opts)
  opts = opts or {}
  local account = opts.accountState or { schemaVersion = 1, conversations = {}, settings = {} }
  account.conversations = account.conversations or {}
  account.settings = account.settings or {}
  local character = opts.characterState or { activeConversationKey = nil }
  W.FillCharacterDefaults(character)
  W.FillSettingsDefaults(account.settings)
  if opts.settings then
    for key, value in pairs(opts.settings) do
      account.settings[key] = value
    end
  end
  local clock = opts.clock or { now = 1000000 }
  local rt = W.BuildRuntime({
    accountState = account,
    characterState = character,
    localProfileId = opts.localProfileId or "tester-realm",
    localPlayerName = opts.localPlayerName or "Tester",
    localPlayerClassTag = opts.localPlayerClassTag or "MAGE",
    now = opts.now or function()
      return clock.now
    end,
    chatApi = opts.chatApi or {},
    bnetApi = opts.bnetApi or {},
    playerInfoByGUID = opts.playerInfoByGUID,
  })
  return rt, clock
end

return H
