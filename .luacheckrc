std = "lua51"
max_line_length = false -- StyLua owns formatting
ignore = { "212/self", "611", "612", "613", "614", "621" } -- implicit self (house ns: methods) + whitespace — StyLua owns the latter
exclude_files = { "Includes/", ".claude/" } -- vendored or session-local, never linted

-- The WoW API surface this add-on reads and never writes.
read_globals = {
	-- Another add-on's table, read only to skin our controls with its Skins module.
	"ElvUI",
	-- TSM's public API, read only to ask whether its mail window is up.
	"TSM_API",
	"Ambiguate",
	"BackdropTemplateMixin",
	"C_AddOns",
	"C_Container",
	"C_CreatureInfo",
	"C_EventUtils",
	"C_FriendList",
	"C_GuildInfo",
	"C_Item",
	"C_Map",
	"C_PlayerInteractionManager",
	"C_QuestLog",
	"C_Seasons",
	"C_Spell",
	"C_SpecializationInfo",
	"C_Timer",
	"C_TooltipInfo",
	"ClearSendMail",
	"CreateFrame",
	"CLASS_ICON_TCOORDS",
	"CUSTOM_CLASS_COLORS",
	"Enum",
	"FriendsFrame",
	"GameTooltip",
	"GetAutoCompleteRealms",
	"GetBuildInfo",
	"GetCurrentRegion",
	"GetCVar",
	"GetGuildInfo",
	"GetGuildRosterInfo",
	"GetGuildRosterLastOnline",
	"GetInboxHeaderInfo",
	"GetInboxItemLink",
	"GetInboxNumItems",
	"GetNumTalentTabs",
	"GetInventoryItemLink",
	"GetItemStats",
	"GetClassInfo",
	"GetSpecialization",
	"GetSpecializationInfoForClassID",
	"GetTalentTabInfo",
	"GetLocale",
	"GetFramesRegisteredForEvent",
	"GetMaxPlayerLevel",
	"GetMoney",
	"GetNormalizedRealmName",
	"MAX_PLAYER_LEVEL",
	"GetNumGuildMembers",
	"GetPhysicalScreenSize",
	"GetRealmName",
	"GetSendMailItem",
	"GetTime",
	"GuildRoster",
	"HEALER",
	"HideUIPanel",
	"InCombatLockdown",
	"IsInGuild",
	"ITEM_MOD_AGILITY_SHORT",
	"ITEM_MOD_INTELLECT_SHORT",
	"ITEM_MOD_SPIRIT_SHORT",
	"ITEM_MOD_STAMINA_SHORT",
	"ITEM_MOD_STRENGTH_SHORT",
	"ITEM_QUALITY_COLORS",
	"ITEM_QUALITY2_DESC",
	"ITEM_QUALITY3_DESC",
	"ITEM_QUALITY4_DESC",
	"ITEM_REQ_REPUTATION",
	"ITEM_SET_BONUS",
	"ITEM_SPELL_TRIGGER_ONPROC",
	"ITEM_SPELL_TRIGGER_ONUSE",
	"LibStub",
	"LOCALIZED_CLASS_NAMES_FEMALE",
	"LOCALIZED_CLASS_NAMES_MALE",
	"MailEditBox",
	"MailFrame",
	"MailFrameTab_OnClick",
	"RAID_CLASS_COLORS",
	"SendMail",
	"SendMailBodyEditBox",
	"SendMailFrame",
	"SendMailNameEditBox",
	"SendMailSubjectEditBox",
	"RegionalUniqueNamesEnabled",
	"SetCVar",
	"Settings",
	"strtrim",
	"TANK",
	"tinsert",
	"TooltipUtil",
	"UIParent",
	"UISpecialFrames",
	"UnitClass",
	"UnitFactionGroup",
	"time",
	"UnitLevel",
	"UnitName",
	"UnitNameUnmodified",
	"WhoFrame",
	"wipe",
	"WorldFrame",
	-- AceDB owns the saved table; the add-on only reads it raw, for the Diagnostics dump.
	"PlayItForwardDB",
	--[[
		Blizzard's table, so it is read-only apart from the one key the add-on
		registers its slash command under. Declared as a field rather than by listing
		the table under globals, which would sanction writing over the whole thing.
	]]
	SlashCmdList = { fields = { PLAYITFORWARD = { read_only = false } } },
}

-- The one global the add-on defines: its slash command's name.
globals = {
	"SLASH_PLAYITFORWARD1",
}

--[[
	The offline suites stand in for the client: Stub-WoW-API.lua defines the WoW globals
	the config above treats as read-only, and the suites read them back. Defining,
	setting and reading those globals is the point there, so those warnings are off.
]]
files["Tests/"] = { ignore = { "111", "112", "113", "121", "122", "131", "143" } }
