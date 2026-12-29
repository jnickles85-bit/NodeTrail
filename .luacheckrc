-- luacheck configuration for MightiePack.
--
-- The WoW client injects its API as globals; luacheck cannot see them, so every
-- CreateFrame/UIParent/C_Timer call reads as "undefined variable" (W113).
-- Unconfigured that is ~1.6k warnings and no signal. The list below is the client
-- globals this pack actually uses, generated from a full luacheck run rather than
-- typed by hand. They are declared writable because the client's globals are
-- tables we install fields into (SlashCmdList entries, StaticPopupDialogs, chat
-- frame methods), which luacheck otherwise reports as read-only writes.
--
-- What remains after this is real: unused locals, shadowed names, dead code,
-- accidental globals, empty branches. CI fails on those.
--
-- When a new API is adopted, add it here; do not reach for `ignore`.
std = "lua51"
max_line_length = false     -- long lines are formatting, not behaviour
unused_args = false         -- WoW callbacks and slash handlers get fixed signatures

globals = {
    AddonCompartmentFrame = { other_fields = true }, BINDING_HEADER_MIGHTIEPACK = { other_fields = true }, BINDING_NAME_MIGHTIEPACK_PROOF_INSPECT = { other_fields = true }, BINDING_NAME_MIGHTIEPACK_WHISPERS_TOGGLE = { other_fields = true }, BugGrabber = { other_fields = true }, CANCEL = { other_fields = true }, C_AddOns = { other_fields = true },
    C_Container = { other_fields = true }, C_Item = { other_fields = true }, C_Map = { other_fields = true },
    C_Minimap = { other_fields = true }, C_PlayerInfo = { other_fields = true }, C_QuestLog = { other_fields = true }, C_SpecializationInfo = { other_fields = true },
    C_Timer = { other_fields = true }, C_TooltipInfo = { other_fields = true }, C_TradeSkillUI = { other_fields = true },
    ChatEdit_InsertLink = { other_fields = true }, ChatFrame_OpenChat = { other_fields = true }, ChestAdvisor = { other_fields = true }, ChestAdvisorDB = { other_fields = true }, ContainerFrameUtil_GetItemButtonAndContainer = { other_fields = true },
    CopyTable = { other_fields = true }, CreateColor = { other_fields = true }, CreateFrame = { other_fields = true }, CreateFromMixins = { other_fields = true },
    DEFAULT_CHAT_FRAME = { other_fields = true }, Enum = { other_fields = true }, GameFontNormalSmall = { other_fields = true },
    GameTooltip = { other_fields = true }, GetAddOnMetadata = { other_fields = true }, GetBuildInfo = { other_fields = true },
    GetCVar = { other_fields = true }, GetCombatRatingBonus = { other_fields = true }, GetContainerItemInfo = { other_fields = true }, GetContainerItemLink = { other_fields = true }, GetCursorPosition = { other_fields = true }, GetExpertisePercent = { other_fields = true }, GetInventoryItemID = { other_fields = true }, GetInventoryItemLink = { other_fields = true }, GetItemIcon = { other_fields = true }, GetItemInfoInstant = { other_fields = true },
    GetItemInfo = { other_fields = true }, GetItemQualityColor = { other_fields = true }, GetHitModifier = { other_fields = true }, GetLocale = { other_fields = true },
    GetLootSlotInfo = { other_fields = true }, GetLootSlotLink = { other_fields = true }, GetLootSourceInfo = { other_fields = true },
    GetLootSourceName = { other_fields = true }, GetMinimapShape = { other_fields = true }, GetNumLootItems = { other_fields = true },
    GetNumSkillLines = { other_fields = true }, GetNumTradeSkills = { other_fields = true }, GetPlayerFacing = { other_fields = true },
    GetPlayerInfoByGUID = { other_fields = true }, GetPlayerMapPosition = { other_fields = true }, GetProfessionInfo = { other_fields = true },
    GetProfessions = { other_fields = true }, GetQuestItemLink = { other_fields = true }, GetQuestLogItemLink = { other_fields = true }, GetQuestLogRewardXP = { other_fields = true },
    GetRealmName = { other_fields = true }, GetRealZoneText = { other_fields = true }, GetSkillLineInfo = { other_fields = true }, GetSpellInfo = { other_fields = true }, GetSpellHitModifier = { other_fields = true },
    GetSubzone = { other_fields = true }, GetTime = { other_fields = true }, GetTradeSkillInfo = { other_fields = true },
    GetTradeSkillLine = { other_fields = true }, GetTradeSkillNumAvailable = { other_fields = true }, GetTradeSkillNumReagents = { other_fields = true },
    GetTradeSkillReagentInfo = { other_fields = true }, GetTradeSkillReagentItemLink = { other_fields = true }, GetTradeSkillSelectionIndex = { other_fields = true }, GetSubZoneText = { other_fields = true }, GetUnitGUID = { other_fields = true },
    -- Forager's account-wide memory store (declared in the TOC's
    -- SavedVariables; deliberately NOT per-character — see
    -- Modules/Forager/Core.lua).
    ForagerDB = { other_fields = true },
    -- On the Grind's own session history store (declared in the TOC's
    -- SavedVariables) and the /otg alias its module registers.
    OnTheGrindDB = { other_fields = true },
    SLASH_ONTHEGRIND1 = { other_fields = true },
    LOOT_ITEM_SELF = { other_fields = true },
    LOOT_ITEM_SELF_MULTIPLE = { other_fields = true },
    UnitRace = { other_fields = true },
    GetMapInfo = { other_fields = true },
    GetUnitName = { other_fields = true }, GetZone = { other_fields = true }, InCombatLockdown = { other_fields = true },
    InterfaceOptionsFrame_OpenToCategory = { other_fields = true }, InterfaceOptions_AddCategory = { other_fields = true }, IsAddOnLoaded = { other_fields = true },
    IsFishingLoot = { other_fields = true }, IsShiftKeyDown = { other_fields = true },
    MapCanvasDataProviderMixin = { other_fields = true }, MightiePack = { other_fields = true }, MightiePackCharDB = { other_fields = true }, MightiePackDB = { other_fields = true },
    MightiePackTheme = { other_fields = true },
    MightiePackTouchstoneSkip = { other_fields = true }, Minimap = { other_fields = true },
    NodeTrailDB = { other_fields = true }, OKAY = { other_fields = true }, OffhandHasWeapon = { other_fields = true }, OpenAllBags = { other_fields = true },
    OpenBackpack = { other_fields = true }, QuestInfo_Display = { other_fields = true }, QuestInfo_ShowRewards = { other_fields = true },
    ReloadUI = { other_fields = true }, SLASH_CHESTADVISOR1 = { other_fields = true }, SLASH_CHESTADVISOR2 = { other_fields = true },
    SLASH_CHESTADVISOR3 = { other_fields = true }, SLASH_CHESTADVISOR4 = { other_fields = true }, SLASH_MIGHTIEPACK1 = { other_fields = true },
    SLASH_MIGHTIEPACK2 = { other_fields = true }, SLASH_MIGHTIEPACK3 = { other_fields = true }, SLASH_NODETRAIL1 = { other_fields = true },
    SLASH_NODETRAIL2 = { other_fields = true }, SLASH_TOUCHSTONE1 = { other_fields = true }, SLASH_TOUCHSTONE2 = { other_fields = true },
    SLASH_TOUCHSTONE3 = { other_fields = true }, STUB = { other_fields = true }, Settings = { other_fields = true }, SlashCmdList = { other_fields = true }, StatForge = { other_fields = true },
    StatForgeDB = { other_fields = true }, StaticPopupDialogs = { other_fields = true }, StaticPopup_Show = { other_fields = true },
    TooltipDataProcessor = { other_fields = true }, TooltipUtil = { other_fields = true }, UIParent = { other_fields = true },
    -- Vendored Touchstone publishes these two handles on _G (card t_ee6dec52):
    -- the mark module every arrow ask resolves, and the public read surface.
    -- They are the addon's own globals, not client API — listed here because
    -- the vendored files cannot carry a `local` without changing upstream.
    TouchstoneGearAPI = { other_fields = true }, TouchstoneMarks = { other_fields = true },
    -- The pin's own host opt-out (StatForge card t_4e61b67f): every vendored file
    -- reads it on its first statement, and Bootstrap.lua is the one writer.
    TouchstoneSkip = { other_fields = true },
    -- Client reads the pin's chest advisor calls that this pack had not used before
    -- the move to eebfba4 (Arbitration from the arbitration module, the rest from
    -- the client's own stat/heal/mana surface). Same rule as the list above: an
    -- API the pack actually uses belongs here, not in an `ignore`.
    Arbitration = { other_fields = true },
    UnitStat = { other_fields = true }, UnitPowerMax = { other_fields = true },
    UnitXP = { other_fields = true }, UnitXPMax = { other_fields = true },
    GetManaRegen = { other_fields = true }, GetSpellCritChance = { other_fields = true }, GetCritChance = { other_fields = true }, GetRangedCritChance = { other_fields = true },
    GetSpellBonusHealing = { other_fields = true }, GetSpellBonusDamage = { other_fields = true },
    UnitSpellHaste = { other_fields = true },
    UnitHPPerStamina = { other_fields = true }, UnitArmor = { other_fields = true },
    UISpecialFrames = { other_fields = true }, UnitAffectingCombat = { other_fields = true }, UnitAttackBothHands = { other_fields = true }, UnitClass = { other_fields = true },
    UnitCreatureType = { other_fields = true }, UnitDefense = { other_fields = true }, UnitExists = { other_fields = true }, UnitGUID = { other_fields = true },
    UnitIsDead = { other_fields = true }, UnitLevel = { other_fields = true }, UnitName = { other_fields = true },
    UnitPosition = { other_fields = true }, WOW_PROJECT_ID = { other_fields = true }, WorldFrame = { other_fields = true },
    date = { other_fields = true }, debugstack = { other_fields = true }, geterrorhandler = { other_fields = true }, canaccessvalue = { other_fields = true }, hooksecurefunc = { other_fields = true }, issecretvalue = { other_fields = true }, seterrorhandler = { other_fields = true },
    time = { other_fields = true }, tinsert = { other_fields = true },
    -- The Equip button's client surface (card t_d580ef0c): the vendored Upgrades
    -- tab probes these at click time for the slot-targeted equip — the bag
    -- pickup (C_Container.PickupContainerItem, or the legacy global) and the
    -- equipment-slot click, plus the cursor reads that keep a refused equip
    -- from leaving the piece on the mouse.
    PickupContainerItem = { other_fields = true }, PickupInventoryItem = { other_fields = true },
    EquipCursorItem = { other_fields = true }, ClearCursor = { other_fields = true },
    CursorHasItem = { other_fields = true },
    GetShapeshiftForm = { other_fields = true }, GetShapeshiftFormID = { other_fields = true },
    GetShapeshiftFormInfo = { other_fields = true }, NUM_BAG_SLOTS = { other_fields = true },
    -- Whispers (Modules/Whispers): the two namespaced SavedVariables (A5), the
    -- /mpw alias, and the chat/Battle.net client surface the engine calls.
    MightiePackWhisperDB = { other_fields = true }, MightiePackWhisperCharDB = { other_fields = true },
    SLASH_MPW1 = { other_fields = true },
    -- TownList (Modules/TownList): its own SavedVariable (the TOC declares it)
    -- and the /shop alias its Enable registers (Adapter.RegisterSlash).
    MightiePack_TownListDB = { other_fields = true },
    SLASH_TOWNLIST1 = { other_fields = true },
    C_ChatInfo = { other_fields = true }, C_BattleNet = { other_fields = true },
    Ambiguate = { other_fields = true }, SendChatMessage = { other_fields = true },
    BNSendWhisper = { other_fields = true }, BNGetNumFriends = { other_fields = true },
    PlaySound = { other_fields = true }, FlashClientIcon = { other_fields = true },
    ChatFrame_AddMessageEventFilter = { other_fields = true },
    ChatFrame_RemoveMessageEventFilter = { other_fields = true },
    ChatFrameUtil = { other_fields = true }, securecall = { other_fields = true },
    ERR_CHAT_PLAYER_NOT_FOUND_S = { other_fields = true },
    GetAddOnInfo = { other_fields = true }, GetNumAddOns = { other_fields = true },
    GetAddOnName = { other_fields = true }, GetNormalizedRealmName = { other_fields = true },
    UnitFullName = { other_fields = true }, BNGetInfo = { other_fields = true },
}

-- Vendored Touchstone: the fold copies upstream files verbatim (see
-- tools/sync_touchstone.py), so its warnings cannot be fixed here without the next
-- sync overwriting them. They are upstream's to fix; our own files stay clean.
files["MightiePack/Modules/Touchstone"] = {
    ignore = { "211", "212", "311", "411", "421", "423", "431", "432", "512", "542" },
}
