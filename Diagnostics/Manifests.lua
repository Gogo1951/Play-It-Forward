local _, ns = ...

local GetClientHeader = ns.GetDiagnosticClientHeader

--------------------------------------------------------------------------------
-- API Endpoints
--------------------------------------------------------------------------------

--[[
	Existence and shape checks only: read-only, no side effects, no protected calls. One row per
	API reached through a compatibility guard, plus the load-bearing calls the scan, search and
	mail loops depend on. Where the add-on picks between two, both halves are rows, and a FAIL on
	one half is the report saying which branch that client took.
]]
ns.DIAGNOSTIC_API_CHECKS = {
	-- { label, testFunction }
	{
		"C_AddOns.GetAddOnMetadata",
		function()
			return type(C_AddOns) == "table" and type(C_AddOns.GetAddOnMetadata) == "function"
		end,
	},
	{
		"C_Container.GetContainerNumSlots",
		function()
			return type(C_Container) == "table" and type(C_Container.GetContainerNumSlots) == "function"
		end,
	},
	{
		"C_Container.GetContainerItemLink",
		function()
			return type(C_Container) == "table" and type(C_Container.GetContainerItemLink) == "function"
		end,
	},
	{
		"C_Container.GetContainerItemInfo",
		function()
			return type(C_Container) == "table" and type(C_Container.GetContainerItemInfo) == "function"
		end,
	},
	{
		"C_Container.UseContainerItem",
		function()
			return type(C_Container) == "table" and type(C_Container.UseContainerItem) == "function"
		end,
	},
	-- No rows for the bare GetContainerNumSlots/GetContainerItemInfo globals: every target ships C_Container.
	{
		"C_Item.GetItemInfoInstant",
		function()
			return type(C_Item) == "table" and type(C_Item.GetItemInfoInstant) == "function"
		end,
	},
	{
		"C_Item.GetItemInfo",
		function()
			return type(C_Item) == "table" and type(C_Item.GetItemInfo) == "function"
		end,
	},
	-- Both halves of ns.GetItemStats: only WoW Forever ships C_Item.GetItemStats.
	{
		"C_Item.GetItemStats",
		function()
			return type(C_Item) == "table" and type(C_Item.GetItemStats) == "function"
		end,
	},
	{
		"GetItemStats (legacy)",
		function()
			return type(GetItemStats) == "function"
		end,
	},
	--[[
		Both halves of ns.ReadTooltip in Features/Utilities.lua. Classic Era has no
		C_TooltipInfo.GetHyperlink, so a FAIL there is the report saying which path that client takes;
		the hidden tooltip is the other path, not a leftover.
	]]
	{
		"C_TooltipInfo.GetHyperlink",
		function()
			return type(C_TooltipInfo) == "table" and type(C_TooltipInfo.GetHyperlink) == "function"
		end,
	},
	{
		"TooltipUtil.SurfaceArgs",
		function()
			return type(TooltipUtil) == "table" and type(TooltipUtil.SurfaceArgs) == "function"
		end,
	},
	{
		"Hidden scan tooltip",
		function()
			return type(CreateFrame) == "function"
				and type(GameTooltip) == "table"
				and type(GameTooltip.SetHyperlink) == "function"
				and type(GameTooltip.NumLines) == "function"
		end,
	},
	--[[
		The stat-name globals the locale-safe "+9 Intellect" path reads, probed one at a time:
		a missing one falls back to the English name and that stat silently never parses.
	]]
	{
		"ITEM_MOD_STRENGTH_SHORT",
		function()
			return type(ITEM_MOD_STRENGTH_SHORT) == "string"
		end,
	},
	{
		"ITEM_MOD_AGILITY_SHORT",
		function()
			return type(ITEM_MOD_AGILITY_SHORT) == "string"
		end,
	},
	{
		"ITEM_MOD_STAMINA_SHORT",
		function()
			return type(ITEM_MOD_STAMINA_SHORT) == "string"
		end,
	},
	{
		"ITEM_MOD_INTELLECT_SHORT",
		function()
			return type(ITEM_MOD_INTELLECT_SHORT) == "string"
		end,
	},
	{
		"ITEM_MOD_SPIRIT_SHORT",
		function()
			return type(ITEM_MOD_SPIRIT_SHORT) == "string"
		end,
	},
	--[[
		The client's own "Use:", "Chance on hit:" and "Set:" wording, which Features/Scan-Tooltip.lua
		skips so an on-use or set-bonus effect is never scored as a stat. One missing lets that
		effect's numbers count as the item's stats.
	]]
	{
		"Non-stat tooltip line prefixes",
		function()
			local missing = {}
			for _, name in ipairs({ "ITEM_SPELL_TRIGGER_ONUSE", "ITEM_SPELL_TRIGGER_ONPROC", "ITEM_SET_BONUS" }) do
				if type(_G[name]) ~= "string" or _G[name] == "" then
					missing[#missing + 1] = name
				end
			end
			return #missing == 0, #missing > 0 and ("missing: " .. table.concat(missing, ", ")) or nil
		end,
	},
	--[[
		The "Requires Argent Dawn - Friendly" format the reputation gate in Features/Scan-Tooltip.lua
		is built from. Without it no reputation requirement is seen, and those items are offered to
		strangers who cannot use them.
	]]
	{
		"ITEM_REQ_REPUTATION",
		function()
			return type(ITEM_REQ_REPUTATION) == "string" and ITEM_REQ_REPUTATION:find("%%%d*%$?s") ~= nil
		end,
	},
	--[[
		English-only by decision, so this row fails on any other locale on purpose: a known
		limitation, rather than items quietly scoring low for no visible reason.
	]]
	{
		"Equip-effect parsing available (English clients only)",
		function()
			return ns.Tooltip.equipPatternsUsable == true
		end,
	},
	--[[
		Both of Blizzard's line formats, fed literal strings so these rows need no item, no cache
		and no tooltip and cannot flake. The second is the regression guard: a random-suffix roll
		arrives color-wrapped rather than bare, and when that form stops parsing every rolled green
		reads as statless while fixed-stat items carry on working. The escapes are built from parts
		because this label is printed into a font string unescaped, where a literal color code would
		be swallowed as formatting.
	]]
	{
		"Tooltip stat parsing, plain line",
		function()
			local stats = ns.Tooltip:StatsFromLines({ "Item Name", "+4 Intellect" })
			return stats.INTELLECT == 4
		end,
	},
	{
		"Tooltip stat parsing, color-wrapped line (random suffix and enchants)",
		function()
			local wrapped = "|" .. "cffffffff+15 Intellect|" .. "r\n"
			local stats = ns.Tooltip:StatsFromLines({ "Item Name", wrapped })
			return stats.INTELLECT == 15
		end,
	},
	--[[
		The third line format, and the one with no GetItemStats key behind it: a per-school damage
		roll exists only as tooltip text, so nothing covers it when this stops parsing.
	]]
	{
		"Tooltip stat parsing, equip-effect line",
		function()
			if not ns.Tooltip.equipPatternsUsable then
				return false
			end
			local stats = ns.Tooltip:StatsFromLines({
				"Item Name",
				"Equip: Increases damage done by Nature spells and effects by up to 7.",
			})
			return stats.NATURE == 7
		end,
	},
	--[[
		End to end on a real item: the rows above prove the parser understands the formats, this
		proves the client still hands back lines at all. Reports which path the read took, observed
		rather than inferred from whether the API exists, and separates the two ways this fails --
		a naked character, and a client that stopped handing back lines.
	]]
	{
		"Tooltip readable for a real item (needs something equipped)",
		function()
			for slot = 1, 19 do
				local link = GetInventoryItemLink("player", slot)
				if link then
					local _, source = ns.Tooltip:Stats(link)
					return source ~= "none", "read via " .. source
				end
			end
			return false, "nothing equipped to read"
		end,
	},
	--[[
		Load-bearing for routing, not display: the eligible class list is built from the client
		flavor and this answer, so a nil faction silently widens every item's candidate list.
	]]
	{
		"UnitFactionGroup returns this player's faction",
		function()
			local faction = UnitFactionGroup("player")
			return faction == "Alliance" or faction == "Horde"
		end,
	},
	--[[
		Load-bearing for identity. ns.QualifyPlayerName is what tells two sightings of one player
		apart from two players -- /who answers bare where the guild roster qualifies the same
		character -- and pooling one person twice means two parcels in one mailbox. Reports which
		read answered, since the second is a retry on an unresolved realm rather than a fallback.
	]]
	{
		"Realm name for the identity key",
		function()
			local normalized = GetNormalizedRealmName and GetNormalizedRealmName()
			if normalized and normalized ~= "" then
				return true, "via GetNormalizedRealmName: " .. normalized
			end
			local plain = GetRealmName and GetRealmName()
			if plain and plain ~= "" then
				return true, "via GetRealmName: " .. plain
			end
			return false, "neither GetNormalizedRealmName nor GetRealmName answered"
		end,
	},
	--[[
		The other half of the identity key, and the name your own characters are told apart from
		strangers by: ns.PlayerName reads "First Last" where the client names characters that way
		(WoW Forever) and the bare name everywhere else. Reports which route answered.
	]]
	{
		"This character's name as mail addresses it",
		function()
			local name = ns.PlayerName()
			if not name or name == "" then
				return false, "no name answered"
			end
			if not ns.UsesSurnames() then
				return true, "via UnitName, no surnames on this client"
			end
			if not UnitNameUnmodified then
				return false, "surnames on, but no UnitNameUnmodified: the first name alone"
			end
			if not name:find(" ", 1, true) then
				return false, "surnames on, but UnitNameUnmodified gave no surname: the first name alone"
			end
			return true, "via UnitNameUnmodified, with surnames"
		end,
	},
	-- The Disenchant label on the window's tick, its section band and the picker; blank without it.
	{
		"C_Spell.GetSpellName",
		function()
			return type(C_Spell) == "table" and type(C_Spell.GetSpellName) == "function"
		end,
	},
	{
		"C_FriendList.SendWho",
		function()
			return type(C_FriendList) == "table" and type(C_FriendList.SendWho) == "function"
		end,
	},
	{
		"C_FriendList.SetWhoToUi",
		function()
			return type(C_FriendList) == "table" and type(C_FriendList.SetWhoToUi) == "function"
		end,
	},
	{
		"C_FriendList.GetWhoInfo",
		function()
			return type(C_FriendList) == "table" and type(C_FriendList.GetWhoInfo) == "function"
		end,
	},
	{
		"C_FriendList.GetNumWhoResults",
		function()
			return type(C_FriendList) == "table" and type(C_FriendList.GetNumWhoResults) == "function"
		end,
	},
	--[[
		The race-to-faction table Features/Recipients-Who.lua drops other-faction results by. Without
		either reader it drops nobody, so on Forever, which answers /who with both factions, every
		send to the other side is refused.
	]]
	{
		"C_CreatureInfo.GetRaceInfo",
		function()
			return type(C_CreatureInfo) == "table" and type(C_CreatureInfo.GetRaceInfo) == "function"
		end,
	},
	{
		"C_CreatureInfo.GetFactionInfo",
		function()
			return type(C_CreatureInfo) == "table" and type(C_CreatureInfo.GetFactionInfo) == "function"
		end,
	},
	--[[
		The class names /who filters on and results are read back by. A missing table drops every
		result the client sends without a class token as an unreadable class.
	]]
	{
		"LOCALIZED_CLASS_NAMES_MALE",
		function()
			return type(LOCALIZED_CLASS_NAMES_MALE) == "table"
		end,
	},
	{
		"LOCALIZED_CLASS_NAMES_FEMALE",
		function()
			return type(LOCALIZED_CLASS_NAMES_FEMALE) == "table"
		end,
	},
	--[[
		Where ns.SpecName finds the spec names the Recipients and My Alts panels show. Every source it
		lacks falls back to the add-on's own SPEC_* string (README-Notes), so a FAIL is a route, not a
		fault: the row says which names the game supplied.
	]]
	{
		"Spec names from the client",
		function()
			if GetSpecializationInfoForClassID then
				local reader = (type(C_CreatureInfo) == "table" and C_CreatureInfo.GetClassInfo)
						and "C_CreatureInfo.GetClassInfo"
					or (GetClassInfo and "GetClassInfo")
				if not reader then
					return false,
						"GetSpecializationInfoForClassID, but no class ID reader: every spec uses the add-on's names"
				end
				return true, "via GetSpecializationInfoForClassID for every class, class IDs via " .. reader
			end
			if GetTalentTabInfo then
				return true, "via GetTalentTabInfo for your own class; other classes use the add-on's names"
			end
			return false, "no client source: every spec uses the add-on's names"
		end,
	},
	--[[
		How Features/Recipients-Alts.lua reads the spec this character records for the My Alts panel:
		the chosen specialization from Mists on, the talent tree holding the most points before it.
		Mists keeps GetNumTalentTabs only as a stub that throws, which this row would show as a FAIL.
	]]
	{
		"This character's spec, recorded for My Alts",
		function()
			if ns.EXPANSION >= 5 then
				if type(C_SpecializationInfo) == "table" and C_SpecializationInfo.GetSpecialization then
					return true, "via C_SpecializationInfo.GetSpecialization"
				end
				if GetSpecialization then
					return true, "via GetSpecialization"
				end
				return false,
					"neither C_SpecializationInfo.GetSpecialization nor GetSpecialization: alts record no spec"
			end
			if not (GetNumTalentTabs and GetTalentTabInfo) then
				return false, "no GetNumTalentTabs and GetTalentTabInfo: alts record no spec"
			end
			local ok, count = pcall(GetNumTalentTabs)
			if not ok or type(count) ~= "number" then
				return false, "GetNumTalentTabs did not answer a number: alts record no spec"
			end
			return true, string.format("via the talent tree with the most points, of %d", count)
		end,
	},
	--[[
		How Features/Recipients-Who.lua finds the frames to quiet: every listener the client names, or
		the named FriendsFrame and WhoFrame where it cannot, which misses whatever else opens the panel.
	]]
	{
		"Frames that hear a /who answer",
		function()
			if GetFramesRegisteredForEvent then
				return true, "via GetFramesRegisteredForEvent"
			end
			return false, "falling back to the named FriendsFrame and WhoFrame"
		end,
	},
	--[[
		The Blizzard frames Features/Recipients-Who.lua quiets for the life of a query, so the Who
		panel never opens over the mailbox and closes it.
	]]
	{
		"Who panel frames quieted during a query",
		function()
			local found = {}
			for _, name in ipairs({ "FriendsFrame", "WhoFrame", "HideUIPanel" }) do
				if _G[name] ~= nil then
					found[#found + 1] = name
				end
			end
			local detail = #found > 0 and ("present: " .. table.concat(found, ", ")) or "none present"
			return type(FriendsFrame) == "table" and type(FriendsFrame.IsEventRegistered) == "function", detail
		end,
	},
	--[[
		GetGuildRosterLastOnline is the one to watch: the activity window in
		Features/Recipients-Guild.lua is built entirely on it, and without it every offline member
		reads as too stale to mail, leaving the guild to contribute only whoever is logged in.
	]]
	{
		"GetGuildRosterInfo",
		function()
			return type(GetGuildRosterInfo) == "function"
		end,
	},
	{
		"GetGuildRosterLastOnline",
		function()
			return type(GetGuildRosterLastOnline) == "function"
		end,
	},
	-- The only roster request Guild:Request makes; it has no fallback, so neither does this row.
	{
		"C_GuildInfo.GuildRoster",
		function()
			return type(C_GuildInfo) == "table" and type(C_GuildInfo.GuildRoster) == "function"
		end,
	},
	{
		"IsInGuild",
		function()
			return type(IsInGuild) == "function"
		end,
	},
	{
		"GetNumGuildMembers",
		function()
			return type(GetNumGuildMembers) == "function"
		end,
	},
	-- The guild's name, which keys its saved roster; without it the guild you are in is never saved or read live.
	{
		"GetGuildInfo",
		function()
			return type(GetGuildInfo) == "function"
		end,
	},
	--[[
		Picks the connected-realm clusters from the flavor folder's Recipients-Realms file on the
		clients that ship one per region. Without it no alt on a connected realm is offered.
	]]
	{
		"GetCurrentRegion",
		function()
			return type(GetCurrentRegion) == "function"
		end,
	},
	--[[
		The level cap Features/Recipients-Alts.lua unticks an alt at by default. With neither, every
		alt starts ticked, including the ones at the cap.
	]]
	{
		"Level cap for My Alts",
		function()
			local cap = GetMaxPlayerLevel and GetMaxPlayerLevel()
			if type(cap) == "number" and cap > 0 then
				return true, "via GetMaxPlayerLevel: " .. cap
			end
			if type(MAX_PLAYER_LEVEL) == "number" and MAX_PLAYER_LEVEL > 0 then
				return true, "via MAX_PLAYER_LEVEL: " .. MAX_PLAYER_LEVEL
			end
			return false, "neither GetMaxPlayerLevel nor MAX_PLAYER_LEVEL answered"
		end,
	},
	{
		"C_PlayerInteractionManager.IsInteractingWithNpcOfType",
		function()
			return type(C_PlayerInteractionManager) == "table"
				and type(C_PlayerInteractionManager.IsInteractingWithNpcOfType) == "function"
		end,
	},
	{
		"Enum.PlayerInteractionType.MailInfo",
		function()
			return type(Enum) == "table"
				and type(Enum.PlayerInteractionType) == "table"
				and Enum.PlayerInteractionType.MailInfo ~= nil
		end,
	},
	{
		"SendMail",
		function()
			return type(SendMail) == "function"
		end,
	},
	{
		"GetSendMailItem",
		function()
			return type(GetSendMailItem) == "function"
		end,
	},
	--[[
		The Blizzard mail frames the Distribute path touches, each guarded in
		Features/Mail-Sender.lua. A mail add-on that replaces them shows here: with SendMailFrame
		missing, every run ends as "the mail panel is closed" before an item is touched.
	]]
	{
		"MailFrame",
		function()
			return type(MailFrame) == "table"
		end,
	},
	{
		"SendMailFrame",
		function()
			return type(SendMailFrame) == "table"
		end,
	},
	{
		"SendMailNameEditBox",
		function()
			return type(SendMailNameEditBox) == "table"
		end,
	},
	{
		"SendMailSubjectEditBox",
		function()
			return type(SendMailSubjectEditBox) == "table"
		end,
	},
	--[[
		How the mailbox tab finds TradeSkillMaster's mail window, which has no name: TSM's API says
		whether it is up, and the client names the file a frame was made in. A client without
		GetSourceLocation leaves the tab off TSM's window; without TSM the first row is a pass.
	]]
	{
		"TSM_API.IsUIVisible (only with TradeSkillMaster)",
		function()
			if type(TSM_API) ~= "table" then
				return true, "TradeSkillMaster not loaded"
			end
			return type(TSM_API.IsUIVisible) == "function"
		end,
	},
	{
		"Frame:GetSourceLocation",
		function()
			return type(UIParent) == "table" and type(UIParent.GetSourceLocation) == "function"
		end,
	},
	{
		"MailFrameTab_OnClick",
		function()
			return type(MailFrameTab_OnClick) == "function"
		end,
	},
	{
		"ClearSendMail",
		function()
			return type(ClearSendMail) == "function"
		end,
	},
	--[[
		The body box Features/Mail-Sender.lua picks by availability: SendMailBodyEditBox is the retail
		name, and on Classic Era the body lives behind MailEditBox:GetEditBox(). With neither resolving,
		the To and Subject boxes still fill and SendMail posts a letter with an empty body and reports
		success, so a stranger receives a bare item with no note and nothing surfaces an error. One
		of the two answers on every target, and the row says which.
	]]
	{
		"Mail body edit box",
		function()
			if type(MailEditBox) == "table" and type(MailEditBox.GetEditBox) == "function" then
				return true, "via MailEditBox:GetEditBox()"
			end
			if SendMailBodyEditBox ~= nil then
				return true, "via SendMailBodyEditBox"
			end
			return false, "neither MailEditBox:GetEditBox() nor SendMailBodyEditBox"
		end,
	},
	-- The inbox headers the returned-gift chat line in Features/UI-Mailbox.lua reads; without them it never prints.
	{
		"GetInboxNumItems",
		function()
			return type(GetInboxNumItems) == "function"
		end,
	},
	{
		"GetInboxHeaderInfo",
		function()
			return type(GetInboxHeaderInfo) == "function"
		end,
	},
	{
		"GetInboxItemLink",
		function()
			return type(GetInboxItemLink) == "function"
		end,
	},
	--[[
		The refusals Features/Mail-Sender.lua stops a send on, collected from the client's own
		ERR_MAIL strings. With none recognized, every refused mail sits out the full result timeout
		and is blamed on a confirm nobody was shown. Asked through the live check, so the count is
		the one the mailer and the event log filter use.
	]]
	{
		"Mail refusals recognized from the client's ERR_MAIL strings",
		function()
			local total, recognized = 0, 0
			for name, value in pairs(_G) do
				if type(name) == "string" and type(value) == "string" and name:find("^ERR_MAIL") then
					if not value:find("%%") then
						total = total + 1
						if ns.Distributor:IsMailError(value) then
							recognized = recognized + 1
						end
					end
				end
			end
			return recognized > 0, string.format("%d of %d recognized", recognized, total)
		end,
	},
	--[[
		Where /pif actually lands. The failing case is silent by design -- the panel opens, just as
		a standalone window rather than the add-on's page in the Options interface.

		Reports the route rather than the APIs behind it: which of AddToBlizOptions' identifiers a
		client honors is not something the presence of Settings.OpenToCategory answers.
	]]
	{
		"Options panel opens inside the Blizzard interface",
		function()
			local _, inOptions, description = ns:OptionsPanelRoute()
			return inOptions, description
		end,
	},
	{
		"C_Item.RequestLoadItemDataByID",
		function()
			return type(C_Item) == "table" and type(C_Item.RequestLoadItemDataByID) == "function"
		end,
	},
	{
		"C_Item.DoesItemExistByID",
		function()
			return type(C_Item) == "table" and type(C_Item.DoesItemExistByID) == "function"
		end,
	},
	--[[
		The check the event log runs before writing an argument as text. A FAIL is a route: a client
		without it hands over no secret values.
	]]
	{
		"issecretvalue",
		function()
			return type(rawget(_G, "issecretvalue")) == "function"
		end,
	},
	-- The /who zone filter asks the client for each area's name.
	{
		"C_Map.GetAreaInfo",
		function()
			return type(C_Map) == "table" and type(C_Map.GetAreaInfo) == "function"
		end,
	},
	{
		"C_Seasons.GetActiveSeason",
		function()
			return type(C_Seasons) == "table" and type(C_Seasons.GetActiveSeason) == "function"
		end,
	},
	{
		"Enum.SeasonID.SeasonOfDiscovery",
		function()
			return type(Enum) == "table" and type(Enum.SeasonID) == "table" and Enum.SeasonID.SeasonOfDiscovery ~= nil
		end,
	},
	{
		"Settings.OpenToCategory",
		function()
			return type(Settings) == "table" and type(Settings.OpenToCategory) == "function"
		end,
	},
	--[[
		Decides what the category ID /pif opens by means: AceConfigDialog keeps a generated ID where
		this exists and swaps in the display name where it does not. A FAIL is a route, not a fault;
		Classic Era lacks it.
	]]
	{
		"C_SettingsUtil.OpenSettingsPanel",
		function()
			local settingsUtil = _G.C_SettingsUtil
			return type(settingsUtil) == "table" and type(settingsUtil.OpenSettingsPanel) == "function"
		end,
	},
	--[[
		The quality the Maximum Rarity default is set from. Data/Default-Settings.lua falls back to 2
		without it, which is the same number, so a FAIL here changes nothing a player sees.
	]]
	{
		"Enum.ItemQuality.Uncommon",
		function()
			return type(Enum) == "table" and type(Enum.ItemQuality) == "table" and Enum.ItemQuality.Uncommon ~= nil
		end,
	},
	--[[
		The colors names and qualities are drawn in, each picked by availability in
		Features/Utilities.lua: a class-color add-on's table first, then the client's, then the
		add-on's own palette in Data/Data.lua. A FAIL is cosmetic, and the row says which answered.
	]]
	{
		"Class colors for player names",
		function()
			if type(CUSTOM_CLASS_COLORS) == "table" then
				return true, "via CUSTOM_CLASS_COLORS"
			end
			if type(RAID_CLASS_COLORS) == "table" then
				return true, "via RAID_CLASS_COLORS"
			end
			return false, "falling back to the add-on's own class colors"
		end,
	},
	{
		"ITEM_QUALITY_COLORS",
		function()
			return type(ITEM_QUALITY_COLORS) == "table"
		end,
	},
	-- Cosmetic: the class icons beside names on the My Alts and My Guilds panels, left off without it.
	{
		"CLASS_ICON_TCOORDS",
		function()
			return type(CLASS_ICON_TCOORDS) == "table"
		end,
	},
	-- Cosmetic: the border on the Mail Message Text panel's preview box, through whichever this client takes.
	{
		"Mail preview border",
		function()
			if type(BackdropTemplateMixin) == "table" then
				return true, "via BackdropTemplate"
			end
			return false, "no BackdropTemplate; drawn only if the frame has its own SetBackdrop"
		end,
	},
	--[[
		Cosmetic, and only with ElvUI: its Skins module dresses the window's buttons, ticks and
		scrollbars to match (Features/Utilities.lua). Without the module they keep the default art.
	]]
	{
		"ElvUI Skins module (only with ElvUI)",
		function()
			local elv = type(ElvUI) == "table" and ElvUI[1]
			if not elv then
				return true, "ElvUI not loaded"
			end
			local ok, skins = pcall(elv.GetModule, elv, "Skins", true)
			return ok and skins ~= nil, (ok and skins) and "via ElvUI's Skins module" or "ElvUI loaded, no Skins module"
		end,
	},
	-- The list Escape closes the mail window and the recipient picker through.
	{
		"UISpecialFrames",
		function()
			return type(UISpecialFrames) == "table"
		end,
	},
	-- The combat gate /pif checks before opening the options panel.
	{
		"InCombatLockdown",
		function()
			return type(InCombatLockdown) == "function"
		end,
	},
	--[[
		Load-bearing for every wait the add-on makes: the /who timeout, the mail result timeout,
		the bag-scan debounce and the Find Recipients lock.
	]]
	{
		"C_Timer.After",
		function()
			return type(C_Timer) == "table" and type(C_Timer.After) == "function"
		end,
	},
	{
		"C_Timer.NewTimer",
		function()
			return type(C_Timer) == "table" and type(C_Timer.NewTimer) == "function"
		end,
	},
	-- The half-second recheck behind the count on the mailbox tab (Features/UI-Mailbox-Tab.lua).
	{
		"C_Timer.NewTicker",
		function()
			return type(C_Timer) == "table" and type(C_Timer.NewTicker) == "function"
		end,
	},
	-- The {name} in a letter, and the name in the returned-gift chat line.
	{
		"Ambiguate",
		function()
			return type(Ambiguate) == "function"
		end,
	},
}

--------------------------------------------------------------------------------
-- Play It Forward Context
--------------------------------------------------------------------------------

-- The add-on's own example reports, appended to the shared Event Log intro.
ns.DIAGNOSTIC_EVENT_EXAMPLES = "Best for 'the window never opened' or 'nothing was sent' reports."

--[[
	Where the next /who will look, composed by Features/Recipients-Who-Plan.lua for the roster report.
	The client's filter syntax is `21-22 z-"Redridge Mountains"`; these say the same thing in words.
]]
ns.DiagnosticsStrings.WHO_LABEL_IN_ZONE = "%s (%s)"
ns.DiagnosticsStrings.WHO_LABEL_ZONES = "%d zones (%s)"
ns.DiagnosticsStrings.WHO_LABEL_ANYWHERE = "anywhere (%s)"
ns.DiagnosticsStrings.WHO_LABEL_GUILD = "<%s> (%s)"
ns.DiagnosticsStrings.WHO_LABEL_FOR_CLASSES = "%s, for %s"

--[[
	Item links are display escapes: pasted raw they render as a colored swatch, hiding the link
	data the report exists to show. Doubling the pipes shows them verbatim.
]]
local function EscapePipes(text)
	return (tostring(text or "?"):gsub("|", "||"))
end

local function FormatStats(stats)
	local keys = {}
	for token in pairs(stats or {}) do
		keys[#keys + 1] = token
	end
	if #keys == 0 then
		return "(none)"
	end
	table.sort(keys)
	local parts = {}
	for _, token in ipairs(keys) do
		parts[#parts + 1] = string.format("%s %s", token, tostring(stats[token]))
	end
	return table.concat(parts, ", ")
end

-- The internal state tokens spelled out for someone reading why an item stayed put.
local VERDICT_TEXT = {
	gift = "gift",
	leftover = "kept, nobody to send it to",
	unreadable = "STATS UNREADABLE, held back rather than matched or kept",
}

-- Shared by the bag export and the single-item verdict, so the two cannot disagree.
local function AppendVerdict(lines, item, indent)
	-- The same verdict the window acts on, never a second opinion computed here.
	local verdict = ns.Matcher:VerdictFor(item)
	local eligible = verdict.eligible
	local bandLo, bandHi = ns.Matcher:LevelBand(item)

	-- What the item IS: equipLoc and subclass route it down the weapon matrix or the armor one.
	lines[#lines + 1] = string.format(
		"%skind: %s, equip %s, class %s/%s (%s), ilvl %s, requires %s, quality %s",
		indent,
		tostring(item.kind or "?"),
		tostring(item.equipLoc ~= "" and item.equipLoc or "none"),
		tostring(item.classID),
		tostring(item.subclassID),
		ns.Data.UsesWeaponMatrix(item) and ("weapon matrix: " .. tostring(ns.Data.WeaponKey(item) or "no key"))
			or ("armor: " .. tostring(ns.Data.ARMOR_SUBCLASS[item.subclassID] or "universal, stats alone decide")),
		tostring(item.itemLevel or "?"),
		tostring(item.reqLevel or "?"),
		tostring(item.quality or "?")
	)

	--[[
		All three lines matter separately: the merge takes the max per stat, so GetItemStats
		covering fixed-stat items while the tooltip returns nothing looks like both working.
	]]
	local read = item.statRead or {}
	lines[#lines + 1] = indent .. "stats: " .. FormatStats(item.stats)
	lines[#lines + 1] = indent .. "  GetItemStats: " .. FormatStats(read.api)
	lines[#lines + 1] = indent
		.. "  tooltip: "
		.. FormatStats(read.tooltip)
		.. " (via "
		.. tostring(read.source or "not recorded")
		.. ")"

	-- Without this, an item that reads three stats cleanly and drops a fourth shows nothing amiss.
	if read.unread and #read.unread > 0 then
		lines[#lines + 1] = indent .. "  NOT UNDERSTOOD, these look like stat lines and matched no rule:"
		for _, text in ipairs(read.unread) do
			lines[#lines + 1] = indent .. "    | " .. text
		end
	end

	-- A suffixed item with nothing parsed is a read failure, not a plain item. Say so outright.
	local suffix = ns.ItemSuffixID(item.link)
	if suffix then
		local parsed = next(item.stats or {}) ~= nil
		lines[#lines + 1] = string.format(
			"%srandom suffix %d: %s",
			indent,
			suffix,
			parsed and "stats read" or "NO STATS READ, this item is a parse failure and stays unmatched"
		)
		--[[
			What the client actually rendered, failure case only: an uncovered line and no stat
			line at all both print as an empty list, and only the raw lines tell them apart.
		]]
		if not parsed and read.lines then
			lines[#lines + 1] = indent .. "  tooltip as rendered, since nothing parsed:"
			for _, text in ipairs(read.lines) do
				if text ~= "" then
					lines[#lines + 1] = indent .. "    | " .. text
				end
			end
		end
	end

	if #eligible == 0 then
		lines[#lines + 1] = indent .. "eligible: none, no class can use this"
	else
		--[[
			"use" is the share of the item's scoreable stats this class ranks. Two classes can
			print an identical claim, and only this column says which one takes the item.
		]]
		local parts = {}
		for _, class in ipairs(eligible) do
			--[[
				Floored rather than handed to %d as a fraction: a remainder truncates silently on
				this client's Lua and errors on a stricter one.
			]]
			parts[#parts + 1] = string.format(
				"%s claim %.2f fit %.2f use %d%% g%d",
				class,
				ns.Matcher:SpecScore(item, class),
				ns.Matcher:Score(item, class),
				math.floor(ns.Matcher:Coverage(item, class) * 100),
				ns.Matcher:Priority(item, class)
			)
		end
		table.sort(parts)
		lines[#lines + 1] = indent .. "eligible: " .. table.concat(parts, " | ")
	end

	-- Eligible is who could wear it, admitted is who may receive it: the gap answers "why not sent".
	local admitted = (#verdict.admitted > 0) and table.concat(verdict.admitted, ", ")
		or "nobody, so this item has no possible recipient"
	lines[#lines + 1] = indent .. "admitted: " .. admitted

	lines[#lines + 1] = string.format(
		"%sbest fit: %s score %.2f threshold %.2f -> %s",
		indent,
		tostring(verdict.best or "nobody"),
		verdict.score or 0,
		ns.Data.LEFTOVER_THRESHOLD,
		VERDICT_TEXT[verdict.state] or verdict.state
	)

	--[[
		"best fit" is one class picked on score and group; the recipient is picked on level
		proximity across everyone in contention, and the two disagree constantly.
	]]
	local contenders = verdict.contenders or {}
	if #verdict.admitted > 1 then
		if #contenders == 1 then
			lines[#lines + 1] = string.format("%sin contention: %s alone", indent, contenders[1])
		else
			lines[#lines + 1] = string.format(
				"%sin contention: %s -- level proximity to %d decides between them",
				indent,
				table.concat(contenders, ", "),
				bandHi
			)
		end
	end

	--[[
		Admitted but not in contention, with the reason per class: "uses 50%" lost on breadth, a
		claim figure means it wanted the item less.
	]]
	local inContention = {}
	for _, class in ipairs(contenders) do
		inContention[class] = true
	end
	local demoted = {}
	for _, class in ipairs(verdict.admitted) do
		if not inContention[class] then
			local used = (verdict.coverage or {})[class] or 1
			demoted[#demoted + 1] = (used <= ns.Data.COVERAGE_MAJORITY)
					and string.format("%s (uses %d%% of it)", class, used * 100)
				or string.format("%s (claim %.2f)", class, verdict.claims[class] or 0)
		end
	end
	if #demoted > 0 then
		table.sort(demoted)
		lines[#lines + 1] = indent
			.. "fallback only: "
			.. table.concat(demoted, ", ")
			.. " -- offered when nobody above is in range"
	end

	--[[
		Printed with the two constants that produced it: without them "level band: 18 to 18"
		reads as a fact about the item when it is a fact about the gaps.
	]]
	local low, high = ns.Data.LEVEL_GAP_WIDEST, ns.Data.LEVEL_GAP_CLOSEST
	lines[#lines + 1] = string.format(
		"%slevel band: %d to %d, preferring %d (requires %d, minus gaps of %d and %d)",
		indent,
		bandLo,
		bandHi,
		bandHi,
		item.reqLevel or 1,
		low,
		high
	)
	--[[
		The classes searching somewhere else, and why. A hunter trains mail at 40, so a level 36
		mail belt looks for him at 38 and 39 while the paladin beside him is looked for at 34 and
		35 -- two searches under one band line, and invisible without this.
	]]
	local shifted = {}
	for _, class in ipairs(verdict.admitted) do
		local lo, hi = ns.Matcher:LevelBand(item, class)
		if lo ~= bandLo or hi ~= bandHi then
			shifted[#shifted + 1] = string.format("%s %d to %d", class, lo, hi)
		end
	end
	if #shifted > 0 then
		table.sort(shifted)
		lines[#lines + 1] = string.format(
			"%s  trains the armor later, so it is searched for higher up: %s (reach %d)",
			indent,
			table.concat(shifted, ", "),
			ns.Data.PROFICIENCY_REACH
		)
	end

	-- WIDEST at or below CLOSEST collapses the band to one level, which is drastic and invisible.
	if bandLo == bandHi then
		lines[#lines + 1] = string.format(
			"%s  ONE LEVEL ONLY. LEVEL_GAP_WIDEST (%d) is not above LEVEL_GAP_CLOSEST (%d) in Data/Data.lua, "
				.. "so the band collapsed: this item will only ever match somebody at exactly level %d.",
			indent,
			low,
			high,
			bandHi
		)
	end
end

--------------------------------------------------------------------------------
-- Mailbox
--------------------------------------------------------------------------------

-- Who a mail job is addressed to, or "none" for an empty slot on the Distributor.
local function JobRecipient(job)
	return job and tostring(job.recipient) or "none"
end

-- A window button's label and whether it takes a press.
local function ButtonState(button)
	return string.format(
		"%s, %s",
		ns.DiagnosticShownText(button:GetText()),
		button:IsEnabled() and "enabled" or "disabled"
	)
end

--[[
	Answers "the window never opened" and "Distribute did nothing": whether the add-on believes
	the mailbox is open, whether it believes there is anything to give, and where a mail run
	stands. Reads only. Nothing here scans, refreshes or touches the Distributor, so running it
	cannot change the answer it reports.
]]
function ns:BuildMailboxReport()
	local lines = { GetClientHeader(), "" }

	--[[
		ns.AtMailbox asks the interaction manager where the client has one and falls back to the
		flag the mailbox events keep; printing both, and which one answered, shows a stale flag.
	]]
	local manager = C_PlayerInteractionManager
	local managerAnswers = type(manager) == "table"
		and type(manager.IsInteractingWithNpcOfType) == "function"
		and type(Enum) == "table"
		and type(Enum.PlayerInteractionType) == "table"
		and Enum.PlayerInteractionType.MailInfo ~= nil
	lines[#lines + 1] = "mailbox open flag = " .. tostring(ns.mailboxOpen == true)
	lines[#lines + 1] = "at mailbox = " .. tostring(ns.AtMailbox())
	lines[#lines + 1] = "answered by = "
		.. (managerAnswers and "the interaction manager" or "the mailbox open flag (no interaction manager)")
	lines[#lines + 1] = "MailFrame exists = " .. tostring(MailFrame ~= nil)
	lines[#lines + 1] = "MailFrame hooks installed at login = " .. tostring((ns.UI and ns.UI.mailFrameHooked) == true)
	lines[#lines + 1] = "SendMailFrame exists = " .. tostring(SendMailFrame ~= nil)
	lines[#lines + 1] = "SendMailFrame shown = " .. tostring(SendMailFrame ~= nil and SendMailFrame:IsShown() == true)
	lines[#lines + 1] = ""

	local frame = ns.UI and ns.UI.frame
	lines[#lines + 1] = "window built = " .. tostring(frame ~= nil)
	lines[#lines + 1] = "window shown = " .. tostring(frame ~= nil and frame:IsShown() == true)
	--[[
		Nothing is matched until Find Recipients is pressed, so a full list with no names on it can be
		the window working. The two buttons and the status line print as the player sees them, since
		a grayed button reads as a broken one.
	]]
	lines[#lines + 1] = "Find Recipients pressed since the window opened = " .. tostring(ns.UI:IsMatching())
	lines[#lines + 1] = "a search has gone out since the window opened = " .. tostring(ns.UI:HasSearched())
	if frame then
		lines[#lines + 1] = "Find Recipients button = " .. ButtonState(frame.findButton)
		lines[#lines + 1] = "Distribute button = " .. ButtonState(frame.distributeButton)
	end
	lines[#lines + 1] = "status line = " .. ns.DiagnosticShownText(ns.UI:StatusLine())
	-- The tab on the mailbox's edge: up at every mailbox, lit while the window is.
	lines[#lines + 1] = "mailbox tab wanted = " .. tostring(ns.UI:WantsMailboxTab())
	-- Blizzard's mail window, or TSM's in its place, found by the file that made it.
	lines[#lines + 1] = "mailbox tab sits on = " .. ns.UI:MailboxTabHostName()
	-- 64 unless another add-on's tab was in the way.
	lines[#lines + 1] = "mailbox tab down from the top = " .. tostring(ns.UI:MailboxTabTop())
	lines[#lines + 1] = "TSM's public API loaded = " .. tostring(type(TSM_API) == "table")
	lines[#lines + 1] = "client names a frame's source file = " .. tostring(UIParent.GetSourceLocation ~= nil)
	lines[#lines + 1] = "mailbox tab shown = " .. tostring(ns.UI:MailboxTabShown())
	lines[#lines + 1] = "mailbox tab count = " .. tostring(ns.UI:MailboxTabCount())
	lines[#lines + 1] = "mailbox tab lit = " .. tostring(ns.UI:MailboxTabLit())
	lines[#lines + 1] = "mailbox tab menu shown = " .. tostring(ns.UI:MailboxTabMenuShown())
	lines[#lines + 1] = ""

	local byState, holding, ticked, unticked = {}, 0, 0, 0
	local items = ns.MatchList:Items()
	for _, item in ipairs(items) do
		local state = item.state or "unscored"
		byState[state] = (byState[state] or 0) + 1
		if item.recipient then
			holding = holding + 1
		end
		if item.send and item.recipient then
			ticked = ticked + 1
		end
		if not item.send then
			unticked = unticked + 1
		end
	end
	lines[#lines + 1] = string.format(
		"items listed = %d (gift %d, leftover %d, unreadable %d)",
		#items,
		byState[ns.Matcher.GIFT] or 0,
		byState[ns.Matcher.LEFTOVER] or 0,
		byState[ns.Matcher.UNREADABLE] or 0
	)
	lines[#lines + 1] = "items holding a recipient = " .. holding
	lines[#lines + 1] = "items ticked to send = " .. ticked
	-- Never searched for: an untick is the player's keep.
	lines[#lines + 1] = "items unticked = " .. unticked
	-- What the player's own rules kept off the list at the last scan, by Bag Scan's reason codes.
	local heldBack, reject = ns.MatchList:HeldBack(), ns.Scanner.REJECT
	lines[#lines + 1] = string.format(
		"kept off the list at the last scan = %s %d, %s %d, %s %d",
		reject.LEVEL_GAP,
		heldBack[reject.LEVEL_GAP] or 0,
		reject.KEEP_IN_BAGS,
		heldBack[reject.KEEP_IN_BAGS] or 0,
		reject.NEVER_GIVE,
		heldBack[reject.NEVER_GIVE] or 0
	)
	--[[
		Kept gear is mailed only while Disenchant Unmatched Gear has a character to mail it to, so
		whether a list of nothing but Kept rows sends anything turns on these two reads.
	]]
	local enchanter = ns.db and ns.db.profile.disenchantUnmatched and ns.Alts:Disenchanter()
	local disenchantable = 0
	for _, item in ipairs(items) do
		if item.send and ns.MatchList:Disenchantable(item) then
			disenchantable = disenchantable + 1
		end
	end
	lines[#lines + 1] = string.format(
		"disenchant unmatched gear = %s, to %s, kept gear ticked for it = %d",
		tostring((ns.db and ns.db.profile.disenchantUnmatched) == true),
		tostring(enchanter or "nobody"),
		disenchantable
	)
	lines[#lines + 1] = "list is stale, rescans when the window opens = " .. tostring(ns.MatchList:IsStale() == true)
	--[[
		False while a mail run is busy, or the window is shut: a loot or a late item load then waits
		for the window to open.
	]]
	lines[#lines + 1] = "bag changes rescan now = " .. tostring(ns.MatchList:WouldRescan())
	lines[#lines + 1] = ""

	local mailer = ns.Distributor
	lines[#lines + 1] = "mail run active = " .. tostring(mailer:IsRunning() == true)
	lines[#lines + 1] = "mail run busy = " .. tostring(mailer.busy == true)
	lines[#lines + 1] = "mail run queue = " .. #mailer.queue
	-- The last run's, until the next one starts. Skipped is items that moved in the bags.
	lines[#lines + 1] = string.format(
		"mail run sent = %d of %d, %d skipped",
		mailer._done or 0,
		mailer._total or 0,
		mailer._skipped or 0
	)
	lines[#lines + 1] = "mail run errors in a row = " .. tostring(mailer.errors)
	lines[#lines + 1] = "Stop pressed, waiting on the letter in hand = " .. tostring(mailer:StopRequested() == true)
	lines[#lines + 1] = "last run ended by Stop = " .. tostring(mailer:Stopped() ~= nil)
	lines[#lines + 1] = "sending to = " .. JobRecipient(mailer.busy and mailer._current or nil)
	-- While it holds, Distribute answers only with "still sending".
	lines[#lines + 1] = string.format(
		"awaiting a late result for = %s, holding Distribute back for %ds more",
		JobRecipient(mailer._awaiting),
		math.ceil(mailer:HoldLeft())
	)
	lines[#lines + 1] = "settling a refusal for = " .. JobRecipient(mailer._settling)
	lines[#lines + 1] = "item attached on the Send Mail panel = "
		.. ns.DiagnosticShownText(GetSendMailItem and GetSendMailItem(1) or "none")
	lines[#lines + 1] =
		string.format("money = %d copper, postage per mail = %d copper", GetMoney() or 0, mailer.MAIL_COST)
	--[[
		Answers "a gift came back and nothing said so": the returned-gift line in
		Features/UI-Mailbox.lua knows a gift by its subject (Distributor:IsGiftSubject), the current one
		built for that name and item or the stock one, so a subject changed since it was sent goes
		unnamed. Headers and links only, so nothing is marked read.
	]]
	if ns.AtMailbox() and GetInboxNumItems and GetInboxHeaderInfo then
		local count, returned, gifts = (GetInboxNumItems()) or 0, 0, 0
		for index = 1, count do
			local _, _, sender, subject, _, _, _, hasItem, _, wasReturned = GetInboxHeaderInfo(index)
			if wasReturned then
				returned = returned + 1
				local link = hasItem and GetInboxItemLink(index, 1)
				if link and sender and subject and mailer:IsGiftSubject(subject, sender, link) then
					gifts = gifts + 1
				end
			end
		end
		lines[#lines + 1] = string.format(
			"inbox = %d mail(s), %d returned, %d of them gifts with the item still attached",
			count,
			returned,
			gifts
		)
	else
		lines[#lines + 1] = "inbox = not read, away from the mailbox"
	end
	lines[#lines + 1] = ""

	--[[
		The settings Bag Scan's rejection codes are decided against, so a pasted Bag Scan reads
		with them beside it: GEAR_DISABLED, KIND_DISABLED, ABOVE_MAX_RARITY and LEVEL_GAP mean
		nothing alone.
	]]
	local profile = ns.db and ns.db.profile or {}
	local kindsOn = {}
	for _, kind in ipairs(ns.CONSUMABLE_KIND_ORDER) do
		if profile.consumableKinds and profile.consumableKinds[kind] then
			kindsOn[#kindsOn + 1] = kind
		end
	end
	lines[#lines + 1] = string.format(
		"settings: includeGear=%s includeConsumables=%s consumableKinds=%s maxRarity=%s (%s) consumableLevelGap=%s MIN_RARITY=%s playerLevel=%s",
		tostring(profile.includeGear),
		tostring(profile.includeConsumables),
		(#kindsOn > 0) and table.concat(kindsOn, ",") or "none",
		tostring(profile.maxRarity),
		profile.maxRarity and ns.QualityName(profile.maxRarity) or "?",
		tostring(profile.consumableLevelGap),
		tostring(ns.Data.MIN_RARITY),
		tostring(UnitLevel("player"))
	)
	-- What KEEP_IN_BAGS and NEVER_GIVE are decided against.
	local keeps = {}
	for _, kind in ipairs(ns.CONSUMABLE_KIND_ORDER) do
		keeps[#keeps + 1] = string.format("%s=%s", kind, tostring(profile.keepInBags and profile.keepInBags[kind]))
	end
	lines[#lines + 1] = string.format(
		"settings: keepInBags=%s neverGive=%d item(s)",
		table.concat(keeps, ","),
		ns.CountDiagnosticKeys(profile.neverGive)
	)
	-- The one switch on the login line in chat.
	lines[#lines + 1] = "settings: showWelcome=" .. tostring(profile.showWelcome)
	-- The one combat gate: ns:OpenOptionsPanel refuses /pif in a fight and says so in chat.
	lines[#lines + 1] = "in combat, /pif refuses to open = " .. tostring(InCombatLockdown() == true)
	return table.concat(lines, "\n")
end

--------------------------------------------------------------------------------
-- Bag Scan Export
--------------------------------------------------------------------------------

--[[
	The data row a scanned id comes from, searched across the item tables Validate Data checks, so
	a rejected potion can show the use level it was held to. Nil for an id no table lists.
]]
local function ListedRow(itemID)
	for _, entry in ipairs(ns.DIAGNOSTIC_DATA_SOURCES) do
		for _, source in ipairs(entry.sources) do
			if source.kind == "item" then
				for _, row in ipairs(ns.Data[source.table] or {}) do
					if row[1] == itemID then
						return source.table, row
					end
				end
			end
		end
	end
	return nil
end

local function FormatRow(row)
	local parts = {}
	for index, value in ipairs(row) do
		parts[index] = tostring(value)
	end
	return "{ " .. table.concat(parts, ", ") .. " }"
end

--[[
	Who a consumable can reach, from the same verdict the window acts on. Its fourth data field
	(what it restores, the stat it buffs, or who an oil or stone enhances for) picks the classes,
	so a wizard oil kept for nobody is a class list this client or faction left empty.
]]
local function AppendConsumable(lines, item, indent)
	local def = item.def or {}
	local verdict = ns.Matcher:VerdictFor(item)
	lines[#lines + 1] = string.format(
		"%sconsumable: form %s, use level %s, for %s, switches %s",
		indent,
		tostring(def.form),
		tostring(def.useLevel),
		tostring(def.restores or def.buffs or def.enhances),
		table.concat(def.kinds or {}, ",")
	)
	lines[#lines + 1] = indent
		.. "eligible: "
		.. ((#verdict.eligible > 0) and table.concat(verdict.eligible, ", ") or "none, so nobody can receive it")
	if #(verdict.contenders or {}) > 0 and #verdict.contenders < #verdict.eligible then
		lines[#lines + 1] = indent .. "in contention: " .. table.concat(verdict.contenders, ", ")
	end
	local lo, hi = ns.Matcher:LevelBand(item)
	lines[#lines + 1] = string.format("%srecipient levels %s to %s", indent, tostring(lo), tostring(hi))
end

--[[
	The rejected rows are the point: "why is this green not in the list" is answered here and
	nowhere else. Re-runs the same Scanner:Classify the window uses, so the two cannot disagree.
]]
function ns:BuildBagScanReport()
	local lines = { GetClientHeader(), "" }
	local rows = ns.Scanner:ScanAll()

	if #rows == 0 then
		lines[#lines + 1] = "(no items in bags)"
		return table.concat(lines, "\n")
	end

	--[[
		Accepted is not giftable: passing the hard filter only means the slot holds a tradeable
		green. Whether anyone wants it is the verdict, counted separately below.
	]]
	local accepted, byState, byReason = 0, {}, {}
	for _, row in ipairs(rows) do
		local name, _, quality, _, reqLevel, _, _, _, equipLoc, _, _, classID, subclassID, bindType =
			C_Item.GetItemInfo(row.link)
		lines[#lines + 1] = string.format(
			"bag %d slot %d | %s | id %s | quality %s | req %s | %s | class %s/%s | bind %s",
			row.bag,
			row.slot,
			tostring(name or "uncached"),
			tostring(ns.GetInfoInstant(row.link)),
			tostring(quality),
			tostring(reqLevel),
			tostring(equipLoc ~= "" and equipLoc or "(none)"),
			tostring(classID),
			tostring(subclassID),
			tostring(bindType)
		)
		lines[#lines + 1] = "    link: " .. EscapePipes(row.link)

		if row.item then
			accepted = accepted + 1
			local state = ns.Matcher:VerdictFor(row.item).state
			byState[state] = (byState[state] or 0) + 1
			lines[#lines + 1] = "    ACCEPTED as " .. tostring(row.item.kind)
			if row.item.kind == "gear" then
				AppendVerdict(lines, row.item, "    ")
			else
				AppendConsumable(lines, row.item, "    ")
			end
		else
			byReason[row.reason] = (byReason[row.reason] or 0) + 1
			lines[#lines + 1] = "    REJECTED: " .. tostring(row.reason)
			-- A consumable's rejection is decided against its data row, which the client's own req column does not show.
			local listedIn, listed = ListedRow(ns.GetInfoInstant(row.link))
			if listedIn then
				lines[#lines + 1] = string.format("    listed in ns.Data.%s as %s", listedIn, FormatRow(listed))
				if row.reason == ns.Scanner.REJECT.LEVEL_GAP then
					local level = UnitLevel("player") or 1
					lines[#lines + 1] = string.format(
						"    you are level %d, %d past its use level of %s; the Consumable Level Gap asks for %s",
						level,
						level - (listed[3] or 0),
						tostring(listed[3]),
						tostring(ns.db and ns.db.profile.consumableLevelGap)
					)
				end
			end
		end
		lines[#lines + 1] = ""
	end

	-- ScanAll leaves empty slots out, so this counts occupied slots, never bag size.
	lines[#lines + 1] =
		string.format("%d occupied slot(s), %d accepted, %d rejected.", #rows, accepted, #rows - accepted)
	lines[#lines + 1] = string.format(
		"Of the %d accepted: %d to gift, %d kept (nobody to send to), %d with unreadable stats.",
		accepted,
		byState[ns.Matcher.GIFT] or 0,
		byState[ns.Matcher.LEFTOVER] or 0,
		byState[ns.Matcher.UNREADABLE] or 0
	)
	local reasons = {}
	for reason, count in pairs(byReason) do
		reasons[#reasons + 1] = string.format("%s x%d", reason, count)
	end
	table.sort(reasons)
	if #reasons > 0 then
		lines[#lines + 1] = "Rejections: " .. table.concat(reasons, ", ")
	end
	return table.concat(lines, "\n")
end

--------------------------------------------------------------------------------
-- Recipient Roster Export
--------------------------------------------------------------------------------

--[[
	One line per recorded character, for "my alt is never offered anything": whether mail reaches it
	from here, its My Alts tick, and the specs and gear levels it is judged by. Read now, where the
	counts above it are the last search's.
]]
local function AppendAlts(lines)
	local characters = ns.db and ns.db.global.characters or {}
	local _, mailable = ns.Alts:DisenchantChoices()
	local current = ns.QualifyPlayerName(ns.PlayerName())
	local keys = {}
	for key in pairs(characters) do
		keys[#keys + 1] = key
	end
	table.sort(keys)
	for _, key in ipairs(keys) do
		local alt = characters[key]
		local standing = (key == current and "this character")
			or (not mailable[key] and "out of mail's reach from here")
			or (not ns.Alts:Included(alt) and "unticked on My Alts")
			or "offered"
		local specs = {}
		for spec in pairs(ns.Alts:SpecsFor(alt)) do
			specs[#specs + 1] = spec
		end
		table.sort(specs)
		local low, high = ns.Alts:LevelRange(alt)
		lines[#lines + 1] = string.format(
			"  %s: %s %s, %s; specs %s; gear levels %d to %s.",
			key,
			tostring(alt.class),
			tostring(alt.level),
			standing,
			#specs > 0 and table.concat(specs, ", ") or "NONE, offered no gear",
			low,
			high == math.huge and "any" or tostring(high)
		)
	end
end

-- A thin roster is usually unresolvable class tokens, not an empty realm.
function ns:BuildRosterReport()
	local lines = { GetClientHeader(), "" }
	local pools = (ns.UI and ns.UI.Pools and ns.UI:Pools()) or {}
	local items = (ns.UI and ns.UI.Items and ns.UI:Items()) or {}

	--[[
		Labeled by slot, not name alone: two copies of one green share a name, so "Ivycloth
		Robe, Ivycloth Robe" cannot say whether that is two items or a repeated line.
	]]
	local candidateFor = {}
	for _, item in ipairs(items) do
		if item.eligible then
			local label =
				string.format("%s (bag %s slot %s)", item.name or item.link, tostring(item.bag), tostring(item.slot))
			for _, person in ipairs(ns.Matcher:RankCandidates(item, pools)) do
				candidateFor[person.name] = candidateFor[person.name] or {}
				table.insert(candidateFor[person.name], label)
			end
		end
	end

	local classes, total = {}, 0
	for class, list in pairs(pools) do
		classes[#classes + 1] = class
		total = total + #list
	end
	table.sort(classes)

	lines[#lines + 1] = string.format("%d player(s) known across %d class(es).", total, #classes)
	for _, class in ipairs(classes) do
		lines[#lines + 1] = string.format("  %s: %d", class, #pools[class])
	end
	lines[#lines + 1] = ""

	local stats = ns.Who:ResultStats()
	lines[#lines + 1] = string.format(
		"Who results seen %d, %d of them from a connected realm. Kept %d, %d of those ranked as guildmates. Dropped %d for an unreadable class.",
		stats.seen,
		stats.connectedRealm,
		stats.seen - stats.unknownClass - stats.otherFaction - stats.ignoredGuild,
		stats.guildmates,
		stats.unknownClass
	)
	if stats.ignoredGuild > 0 then
		lines[#lines + 1] = string.format("Dropped %d you unticked on My Guilds.", stats.ignoredGuild)
	end
	-- Conditional like the cap row below: only Forever answers /who with the other faction.
	if stats.otherFaction > 0 then
		lines[#lines + 1] =
			string.format("Dropped %d from the other faction, who cannot be mailed.", stats.otherFaction)
	end
	-- Only once an answer has been truncated: a permanent "capped 0" row trains the eye to skip it.
	if stats.capped > 0 then
		lines[#lines + 1] = string.format(
			"%d quer(ies) came back full at the %d-result cap, so the server had more to send. "
				.. "Chased only by the class and zone queries already planned, never by splitting.",
			stats.capped,
			ns.Who.RESULT_CAP
		)
	end
	local searchLine = string.format(
		"Search: %d place(s) left to look of %d, next %s.",
		ns.Who:Remaining(),
		ns.Who:Planned(),
		tostring(ns.Who:Peek() or "none")
	)
	--[[
		Only once something has been pruned, for the same reason the cap row above is conditional.
		Without it the two numbers do not reconcile: places-left drops without a press whenever an
		assignment finishes off a band, which otherwise reads as queries going missing.
	]]
	if stats.pruned > 0 then
		searchLine = searchLine
			.. string.format(" %d dropped once nothing in their band was still searching.", stats.pruned)
	end
	if stats.exhausted > 0 then
		searchLine = searchLine
			.. string.format(" %d skipped, already answered by a query that came back under the cap.", stats.exhausted)
	end
	lines[#lines + 1] = searchLine
	-- The plan clears once no gift is searching; a Rescan for Better Match searches for its one row instead.
	lines[#lines + 1] = string.format(
		"  Gifts still searching: %d. Rescan for Better Match running: %s.",
		ns.MatchSearch.SearchingGifts(),
		tostring(ns.Who.targeted == true)
	)

	--[[
		Why a press of Find Recipients did nothing visible. A query still out, the throttle, a
		press the client refused and a query that never answered all look like "nobody found".
		Printed every time: here a zero is the answer, not noise.
	]]
	local label, canceled, age = ns.Who:InFlight()
	if label then
		lines[#lines + 1] = string.format(
			"  In flight: %s, sent %.1fs ago%s.",
			tostring(label),
			age,
			canceled and ", canceled, its answer will only be tidied up" or ""
		)
	else
		lines[#lines + 1] = "  In flight: none."
	end
	lines[#lines + 1] = string.format("  Throttle: %.1fs before the next query can go out.", ns.Who:ThrottleLeft())
	lines[#lines + 1] = string.format(
		"  Timed out: %d, put back on the plan. Blocked: %d, SendWho refused because the press did not count as a click.",
		stats.timedOut,
		stats.blocked
	)
	local quieted = ns.Who:QuietedFrames()
	lines[#lines + 1] = string.format(
		"  Who panel frames quieted: %d%s",
		quieted,
		(quieted > 0 and not label) and ", with nothing in flight: the player's own /who is broken until a reload."
			or "."
	)
	local listeners = ns.Who:ListenerNames()
	lines[#lines + 1] = string.format(
		"  Frames that hear a /who answer: %s.",
		#listeners > 0 and table.concat(listeners, ", ") or "none"
	)
	lines[#lines + 1] = string.format(
		"  Who panel opened during a query: %d%s",
		stats.panelOpened,
		stats.panelOpened > 0 and ", so something still raises it -- and closes the mailbox." or "."
	)
	if #ns.Who.plan > 0 then
		lines[#lines + 1] = "  Still planned, in order:"
		for index, attempt in ipairs(ns.Who.plan) do
			lines[#lines + 1] = string.format("    %d. %s", index, tostring(attempt.label))
		end
	end

	--[[
		"The guild added nobody" and "the guild has nobody active" look identical from the match
		list, and only one of them is a bug worth chasing. Not being in a guild, and a request the
		server never answered, are printed first for the same reason.
	]]
	local guild = ns.Guild:Stats()
	lines[#lines + 1] = string.format(
		"Guild: in a guild %s, roster request waiting %s, this login's roster still to be saved %s.",
		tostring(IsInGuild and IsInGuild() and true or false),
		tostring(ns.Guild:Pending()),
		tostring(ns.Guild:AwaitingLoginSave())
	)
	if guild.rows > 0 then
		-- Reads the window off ns.Guild rather than naming it here, which would drift the day it changes.
		lines[#lines + 1] = string.format("  %d of %d eligible, %d online.", guild.eligible, guild.rows, guild.online)
		lines[#lines + 1] = string.format(
			"  Dropped: %d offline past the %s limit, %d summoning alts, %d of your own characters, %d ignored, %d unreadable.",
			guild.stale,
			tostring(ns.db and ns.db.profile.guildOfflineLimit),
			guild.summonAlts,
			guild.ownAlts,
			guild.ignored,
			guild.unreadable
		)
	end

	-- The Recipients panel's switches. Send to Strangers and the warlock rule drop people; the rest only reorder.
	local recipientsProfile = ns.db and ns.db.profile or {}
	lines[#lines + 1] = string.format(
		"Recipients: send to strangers %s; prioritize alts %s, guilds %s, level-appropriate zones %s, outside instances %s; ignore summoner warlocks %s (%d instance names known).",
		tostring(ns.Matcher:SendsToStrangers()),
		tostring(recipientsProfile.prioritizeAlts ~= false),
		tostring(recipientsProfile.prioritizeGuilds ~= false),
		tostring(recipientsProfile.prioritizeLevelingZones ~= false),
		tostring(recipientsProfile.prioritizeOutsideInstances ~= false),
		tostring(recipientsProfile.ignoreSummonerWarlocks == true),
		ns.CountDiagnosticKeys(ns.Who.InstanceNames())
	)

	-- The counts from the last read, the one the window made at the mailbox.
	local alts = ns.Alts:Stats()
	local profile = ns.db and ns.db.profile or {}
	lines[#lines + 1] = string.format(
		"Alts: Send to Alts %s. %d recorded, %d offered (%d on a connected realm); left out %d this character, %d unconnected realm, %d other faction, %d unticked.",
		tostring(profile.sendToAlts == true),
		alts.known,
		alts.offered,
		alts.connected,
		alts.current,
		alts.otherRealm,
		alts.otherFaction,
		alts.excluded
	)
	AppendAlts(lines)
	-- Who Kept gear is mailed to, of the characters in reach here; nobody when none is picked.
	local enchanterKey = ns.Alts:Disenchanter()
	lines[#lines + 1] = string.format(
		"Disenchant Unmatched Gear %s, to %s (%d in reach).",
		tostring(profile.disenchantUnmatched == true),
		enchanterKey or "nobody",
		#ns.Alts:DisenchantChoices()
	)

	--[[
		The connected realms an alt can be mailed on, from the data file, beside the client's own
		list. ns.Data.LINKED_REALMS is copied from a population site and Blizzard reshuffles
		clusters, so the two disagreeing is how a stale table shows. GetAutoCompleteRealms answers a
		table on some clients and a list of returns on others, and nothing at all on a lone realm.
	]]
	local client = "not on client"
	if GetAutoCompleteRealms then
		local ok, answer = pcall(function()
			return { GetAutoCompleteRealms() }
		end)
		local list = ok and (type(answer[1]) == "table" and answer[1] or answer) or nil
		client = list and #list > 0 and table.concat(list, ", ") or "none"
	end
	local listed = ns.Alts:LinkedRealms()
	lines[#lines + 1] = string.format(
		"  Connected realms: data lists %s; client lists %s.",
		#listed > 0 and table.concat(listed, ", ") or "none",
		client
	)

	--[[
		Saved guilds, the third source: what each one is and whether this character can read it. A
		guild added by name on My Guilds has no roster until one of your characters joins it, and
		is searched by a g-"Name" /who query instead, so it says so rather than reading as empty.
	]]
	local saved = ns.db and ns.db.global.guilds or {}
	local savedCount = 0
	for key, entry in pairs(saved) do
		savedCount = savedCount + 1
		local usable, why = ns.Guild:Usable(entry)
		-- The guild this character is in goes through the same Usable test: unticked, it offers nobody.
		local standing = (key == ns.Guild:CurrentKey() and "current, " or "")
			.. (usable and "read" or ("skipped, " .. tostring(why)))
		if ns.Guild:ByNameOnly(entry) then
			lines[#lines + 1] = string.format(
				"  Saved guild %s: added by name, no roster; %s.",
				key,
				usable and "searched with /who" or ("skipped, " .. tostring(why))
			)
		else
			lines[#lines + 1] = string.format(
				"  Saved guild %s: %d members, %d active, saved %ds ago by %s; %s.",
				key,
				#(entry.members or {}),
				ns.Guild:ActiveCount(entry),
				time() - (entry.scanned or 0),
				tostring(entry.scannedBy),
				standing
			)
		end
	end
	lines[#lines + 1] = string.format(
		"Saved guilds: %d, %d searched by name, ignoring members offline longer than %s.",
		savedCount,
		#ns.Guild:SearchNames(),
		tostring(profile.guildOfflineLimit)
	)

	--[[
		Reported once for both sources because it is enforced once for both, and only when it has
		actually turned somebody away, on the same reasoning as the cap row above.
	]]
	local tooLow = ns.MatchList:TooLowCount()
	if tooLow > 0 then
		lines[#lines + 1] = string.format(
			"Level floor: %d candidate(s) turned away below level %d, from every source.",
			tooLow,
			ns.Data.MIN_RECIPIENT_LEVEL
		)
	end
	lines[#lines + 1] = ""

	if total == 0 then
		lines[#lines + 1] = "(no players found yet, press Find Recipients)"
		return table.concat(lines, "\n")
	end

	for _, class in ipairs(classes) do
		for _, person in ipairs(pools[class]) do
			local fresh = ns.Fairness:IsFresh(person.name, person.level)
			local wanted = candidateFor[person.name]
			--[[
				Unreachable outranks fresh: the server refused a mail to this name, so
				Fairness:PickFrom never picks them however fresh they are.
			]]
			local standing = (not ns.Fairness:IsReachable(person.name)) and "unreachable"
				or (fresh and "fresh" or "on cooldown")
			lines[#lines + 1] = string.format(
				"%s | level %s | %s | %s | %s | candidate for: %s",
				tostring(person.name),
				tostring(person.level),
				tostring(person.class),
				tostring(person.area or "?"),
				standing,
				wanted and EscapePipes(table.concat(wanted, ", ")) or "nothing"
			)
		end
	end

	return table.concat(lines, "\n")
end

--------------------------------------------------------------------------------
-- Item Verdict
--------------------------------------------------------------------------------

-- One pasted link, both stat sources side by side so a parse failure is visible as one.
function ns:BuildItemVerdictReport(link)
	local lines = { GetClientHeader(), "" }
	if not link or link == "" then
		lines[#lines + 1] = "Paste an item link into the box above first."
		return table.concat(lines, "\n")
	end

	--[[
		A bare item id is a common paste, and the APIs behind Describe want a link form:
		handed the digits, GetItemStats and SetHyperlink return nothing and the report reads
		as a broken scanner rather than a malformed input.
	]]
	local id = link:match("^%s*(%d+)%s*$")
	if id then
		link = "item:" .. id
	end

	local item = ns.Scanner:Describe(link)
	if not item then
		lines[#lines + 1] = "Could not read that item. Paste a real item link."
		return table.concat(lines, "\n")
	end

	lines[#lines + 1] = "item: " .. EscapePipes(item.link)

	if not ns.Tooltip.equipPatternsUsable then
		lines[#lines + 1] = string.format(
			'NOTE: equip-effect parsing is English-only and this client is %s, so any stat written as an "Equip: ..." line is not counted above.',
			GetLocale()
		)
	end
	AppendVerdict(lines, item, "")
	return table.concat(lines, "\n")
end

--------------------------------------------------------------------------------
-- Class Groups
--------------------------------------------------------------------------------

--[[
	Only classes that can exist for this player, the same list the matcher routes on: the full ten
	would make a phantom class look like a real routing decision.
]]
local function AvailableClasses()
	local set = {}
	for _, class in ipairs(ns.Matcher:Classes()) do
		set[class] = true
	end
	return set
end

-- Every tier the data produced, lowest first, so no group can fall outside a range written here.
local function GroupedByTier(byClass, available)
	local byTier, tiers = {}, {}
	for class, tier in pairs(byClass) do
		if not available or available[class] then
			if not byTier[tier] then
				byTier[tier] = {}
				tiers[#tiers + 1] = tier
			end
			table.insert(byTier[tier], class)
		end
	end
	table.sort(tiers)
	local parts = {}
	for _, tier in ipairs(tiers) do
		table.sort(byTier[tier])
		parts[#parts + 1] = table.concat(byTier[tier], ", ")
	end
	return #parts > 0 and table.concat(parts, " / ") or "(nobody)"
end

-- Names the resolved class list, so a wrong flavor or faction gate is visible at a glance.
local function AppendClassLine(lines)
	local classes = {}
	for _, class in ipairs(ns.Matcher:Classes()) do
		classes[#classes + 1] = class
	end
	table.sort(classes)
	lines[#lines + 1] = string.format(
		"Classes on this client and faction (%s): %s",
		tostring(UnitFactionGroup("player") or "unknown"),
		table.concat(classes, ", ")
	)

	--[[
		The specs each class counts, the player's Recipients panel choices over the flavor folder's
		defaults: a class with every spec off is offered no gear at all, which reads from outside
		as that class never being sent anything.
	]]
	lines[#lines + 1] = "Specs counted:"
	for _, class in ipairs(classes) do
		local on, off = {}, {}
		for _, spec in ipairs(ns.Data.SPECS[class] or {}) do
			table.insert(ns.Data.SpecEnabled(class, spec) and on or off, spec.key)
		end
		lines[#lines + 1] = string.format(
			"  %-11s %s%s",
			class,
			#on > 0 and table.concat(on, ", ") or "NONE, offered no gear",
			#off > 0 and (" (off: " .. table.concat(off, ", ") .. ")") or ""
		)
	end
	lines[#lines + 1] = ""
end

local function AppendArmorGroups(lines, level)
	local available = AvailableClasses()
	lines[#lines + 1] = string.format("Armor groups for an item requiring level %d:", level)
	for _, armorType in ipairs({ "CLOTH", "LEATHER", "MAIL", "PLATE" }) do
		lines[#lines + 1] = string.format(
			"  %-8s %s",
			armorType:lower(),
			GroupedByTier(ns.Data.ArmorPriorityFor(armorType, level) or {}, available)
		)
	end
end

-- The order the report prints in; a key this client's WEAPON_SPECS adds beyond it prints after, sorted.
local WEAPON_ORDER = {
	"1H_SWORD",
	"2H_SWORD",
	"1H_MACE",
	"2H_MACE",
	"1H_AXE",
	"2H_AXE",
	"DAGGER",
	"FIST",
	"POLEARM",
	"STAFF",
	"BOW",
	"GUN",
	"CROSSBOW",
	"THROWN",
	"WAND",
	"SHIELD",
	"HELD",
	"LIBRAM",
	"IDOL",
	"TOTEM",
}

local function WeaponKeys()
	local keys, listed = {}, {}
	for _, weaponKey in ipairs(WEAPON_ORDER) do
		listed[weaponKey] = true
		if ns.Data.WEAPON_SPECS[weaponKey] then
			keys[#keys + 1] = weaponKey
		end
	end
	local extra = {}
	for weaponKey in pairs(ns.Data.WEAPON_SPECS) do
		if not listed[weaponKey] then
			extra[#extra + 1] = weaponKey
		end
	end
	table.sort(extra)
	for _, weaponKey in ipairs(extra) do
		keys[#keys + 1] = weaponKey
	end
	return keys
end

-- Weapons are grouped by how many of a class's specs use them, whatever the item's level.
local function AppendWeaponGroups(lines)
	lines[#lines + 1] = "Weapon priority, at any level (group 1 = every spec wants it):"
	for _, weaponKey in ipairs(WeaponKeys()) do
		local byClass = {}
		for _, class in ipairs(ns.Matcher:Classes()) do
			local group = ns.Data.WeaponPriorityFor(weaponKey, class)
			if group then
				byClass[class] = group
			end
		end
		lines[#lines + 1] = string.format("  %-9s %s", weaponKey:lower(), GroupedByTier(byClass))
	end
end

-- The armor matrix for an item requiring this level, or the player's own when none was entered, then the weapon one.
function ns:BuildClassGroupsReport(level)
	level = tonumber(level) or UnitLevel("player") or 60
	local lines = { GetClientHeader(), "" }
	AppendClassLine(lines)
	AppendArmorGroups(lines, level)
	lines[#lines + 1] = ""
	AppendWeaponGroups(lines)
	return table.concat(lines, "\n")
end

--------------------------------------------------------------------------------
-- Message Length: Outgoing Mail
--------------------------------------------------------------------------------

-- One message against its byte ceiling: [OVER] past it, [SHORTENED] where the builder cut it to fit.
local function AppendMessage(lines, label, text, max, written)
	local tag = (#text > max and "OVER") or ((written and #written > #text) and "SHORTENED") or "OK"
	lines[#lines + 1] = string.format("[%s] %s (%d/%d bytes)", tag, label, #text, max)
	lines[#lines + 1] = ns.DiagnosticShownText(text)
end

--[[
	The longest player and item name on hand, for a letter's {name} and {item}: a letter that fits as
	typed can still be cut once they are filled in. The Mail Message Text preview's sample gift
	stands in for either while the roster or the list is empty.
]]
local function LongestGift()
	local mailer = ns.Distributor
	local name, item
	for _, people in pairs(ns.MatchList:Pools()) do
		for _, person in ipairs(people) do
			-- As the letter writes it, without a realm.
			local short = Ambiguate(person.name, "short")
			if #short > #(name or "") then
				name = short
			end
		end
	end
	for _, row in ipairs(ns.MatchList:Items()) do
		if #(row.name or "") > #(item or "") then
			item = row.name
		end
	end
	return {
		name = name or mailer.SAMPLE_NAME,
		item = item or (C_Item.GetItemInfo(mailer.SAMPLE_ITEM)) or tostring(mailer.SAMPLE_ITEM),
	}
end

-- One of the player's letters (Distributor.LETTERS), {name} and {item} filled in for gift.
local function AppendLetter(lines, whose, letter, gift)
	local mailer = ns.Distributor
	local subject = mailer:CustomText(letter.subject)
	local body = mailer:CustomText(letter.body)
	subject = subject and mailer:FillTokens(subject, gift)
	body = body and mailer:FillTokens(body, gift)
	if subject then
		AppendMessage(lines, whose .. " subject", mailer:BuildSubject(gift), mailer.SUBJECT_MAX, subject)
	else
		lines[#lines + 1] = whose .. " subject: none, the stock subject is sent"
	end
	-- A custom body is cut short of the cap to leave room for the footer that follows it.
	if body then
		AppendMessage(
			lines,
			whose .. " body, with the footer",
			mailer:BuildBody(gift),
			mailer.BODY_MAX,
			body .. "\n\n" .. ns.L["MAIL_POWERED_BY"]
		)
	else
		lines[#lines + 1] = whose .. " body: none, the stock body is sent"
	end
end

-- The stock copy in this locale, then what the player wrote on the Mail Message Text panel, as it is sent.
function ns:BuildMailPreviewReport()
	local lines = { GetClientHeader(), "" }
	local mailer = ns.Distributor
	AppendMessage(lines, "stock subject", ns.L["MAIL_SUBJECT"], mailer.SUBJECT_MAX)
	AppendMessage(lines, "stock body", ns.L["MAIL_BODY"], mailer.BODY_MAX)
	local gift = LongestGift()
	lines[#lines + 1] = string.format(
		"{name} and {item} filled in with the longest on hand: %s, %s",
		gift.name,
		ns.DiagnosticShownText(gift.item)
	)
	AppendLetter(lines, "your", mailer.LETTERS.EVERYONE, gift)

	local choice = ns.db and ns.db.profile.guildLetter
	lines[#lines + 1] = "letter to guildmates = " .. tostring(choice)
	if choice == "OWN" then
		gift.guild = true
		AppendLetter(lines, "guildmates'", mailer.LETTERS.GUILD, gift)
	end
	return table.concat(lines, "\n")
end

--------------------------------------------------------------------------------
-- Display Context
--------------------------------------------------------------------------------

-- The mail window is movable, so off-screen and wrong-scale are real failure modes. Read-only.
function ns:BuildDisplayContextReport()
	local lines = { GetClientHeader(), "" }

	local width, height = GetPhysicalScreenSize()
	lines[#lines + 1] = string.format("Physical screen size: %s x %s", tostring(width), tostring(height))
	lines[#lines + 1] = string.format("UIParent scale: %s", tostring(UIParent and UIParent:GetScale()))
	lines[#lines + 1] = string.format("uiScale CVar: %s", tostring(GetCVar("uiScale")))
	lines[#lines + 1] = string.format("useUiScale CVar: %s", tostring(GetCVar("useUiScale")))

	local saved = ns.db and ns.db.profile.windowPos
	if saved and saved.point then
		lines[#lines + 1] = string.format(
			"Saved window position: %s relative %s at %.1f, %.1f",
			tostring(saved.point),
			tostring(saved.relativePoint),
			saved.x or 0,
			saved.y or 0
		)
	else
		lines[#lines + 1] = "Saved window position: none, the window anchors to the mailbox"
	end

	local frame = ns.UI and ns.UI.frame
	if frame then
		lines[#lines + 1] = string.format(
			"Window: shown=%s size=%dx%d",
			tostring(frame:IsShown()),
			math.floor(frame:GetWidth() or 0),
			math.floor(frame:GetHeight() or 0)
		)
	else
		lines[#lines + 1] = "Window: not built yet this session"
	end

	return table.concat(lines, "\n")
end

--------------------------------------------------------------------------------
-- Name Lookups
--------------------------------------------------------------------------------

--[[
	Every game name Play It Forward shows or matches against what the client shows, for the
	Localization tab's Game Names report, each read through the same call its feature makes, so a
	NIL here is a name that feature cannot show or match on this client. The rows are built here
	from the add-on's own data, so a stat, class, spec or area added there gets its row without an edit
	here. Classes are every one either faction can roll on this client, since the faction gate is
	not known at load. The one spell named by ID, Disenchant, is read straight from the client's
	spell data. The one item named by ID, the Mail Message Text preview's sample gift, loads late, so
	its row carries a request.
]]
local function UiLabel(constant)
	return {
		constant = constant,
		kind = "uiLabel",
		id = constant,
		lookup = function()
			return _G[constant]
		end,
	}
end

local function SortedKeys(map)
	local keys = {}
	for key in pairs(map or {}) do
		keys[#keys + 1] = key
	end
	table.sort(keys)
	return keys
end

local function ClientClasses()
	local seen = {}
	for _, classes in pairs(ns.Data.FACTION_CLASSES or {}) do
		for _, class in ipairs(classes) do
			seen[class] = true
		end
	end
	return SortedKeys(seen)
end

ns.DIAGNOSTIC_NAME_LOOKUPS = {
	-- { constant, kind, id, lookup }
	-- The refusal Features/Mail-Sender.lua recognizes when a send crosses factions.
	UiLabel("ERR_PLAYER_WRONG_FACTION"),
	-- The quality names the Maximum Rarity dropdown shows, through ns.QualityName.
	UiLabel("ITEM_QUALITY2_DESC"),
	UiLabel("ITEM_QUALITY3_DESC"),
	UiLabel("ITEM_QUALITY4_DESC"),
	-- The role labels on the Recipients panel's Tank and Healer spec tooltips.
	UiLabel("TANK"),
	UiLabel("HEALER"),
	-- The Disenchant tick, section band and picker row, through ns.DisenchantName.
	{
		constant = "SPELL_IDS.DISENCHANT",
		kind = "spell",
		id = ns.Data.SPELL_IDS.DISENCHANT,
		lookup = function()
			local name = ns.DisenchantName()
			return name ~= "" and name or nil
		end,
	},
	-- What {item} reads as in the Mail Message Text preview.
	{
		constant = "Distributor.SAMPLE_ITEM",
		kind = "item",
		id = ns.Distributor.SAMPLE_ITEM,
		lookup = function()
			return (C_Item.GetItemInfo(ns.Distributor.SAMPLE_ITEM))
		end,
		request = function()
			C_Item.RequestLoadItemDataByID(ns.Distributor.SAMPLE_ITEM)
		end,
	},
}

-- The stat names Features/Scan-Tooltip.lua reads a "+9 Intellect" line by.
for _, constant in ipairs(SortedKeys(ns.Data.STAT_MAP)) do
	ns.DIAGNOSTIC_NAME_LOOKUPS[#ns.DIAGNOSTIC_NAME_LOOKUPS + 1] = UiLabel(constant)
end

for _, token in ipairs(ClientClasses()) do
	--[[
		The name a /who class filter goes out with. The planner falls back to the token itself,
		which /who cannot match, so a fallback counts as NIL here.
	]]
	ns.DIAGNOSTIC_NAME_LOOKUPS[#ns.DIAGNOSTIC_NAME_LOOKUPS + 1] = {
		constant = "LOCALIZED_CLASS_NAMES_MALE",
		kind = "class",
		id = token,
		lookup = function()
			local name = ns.Who.ClassName(token)
			return name ~= token and name or nil
		end,
	}
	-- The other half of reading a /who result's class back to its token.
	ns.DIAGNOSTIC_NAME_LOOKUPS[#ns.DIAGNOSTIC_NAME_LOOKUPS + 1] = {
		constant = "LOCALIZED_CLASS_NAMES_FEMALE",
		kind = "class",
		id = token,
		lookup = function()
			return LOCALIZED_CLASS_NAMES_FEMALE and LOCALIZED_CLASS_NAMES_FEMALE[token]
		end,
	}
end

--[[
	The spec names the Recipients and My Alts panels show, through ns.SpecName as they read them.
	Where the client cannot name a spec the accessor answers with the add-on's own SPEC_* string
	(README-Notes), so a row reads what the player sees; the API Endpoints row "Spec names from the
	client" says which source this client gave. The id is the class token and our key, so a row
	naming a different spec is an index the flavor folder's Match-Specs file holds out of the
	game's order. Discovery's rune roles have no name in the game and get no row.
]]
for _, token in ipairs(ClientClasses()) do
	for index, spec in ipairs(ns.Data.SPECS and ns.Data.SPECS[token] or {}) do
		if not spec.rune then
			ns.DIAGNOSTIC_NAME_LOOKUPS[#ns.DIAGNOSTIC_NAME_LOOKUPS + 1] = {
				constant = "ns.SpecName",
				kind = "spec",
				id = token .. "/" .. spec.key,
				lookup = function()
					return ns.SpecName(token, index, spec)
				end,
			}
		end
	end
end

-- The area names a /who answer is read against: the zones the search sends, and the instances it ranks last.
local function AreaRows(constant, rows, column)
	for _, row in ipairs(rows or {}) do
		local areaId = row[column]
		ns.DIAGNOSTIC_NAME_LOOKUPS[#ns.DIAGNOSTIC_NAME_LOOKUPS + 1] = {
			constant = constant,
			kind = "area",
			id = areaId,
			lookup = function()
				return ns.Who.AreaName(areaId)
			end,
		}
	end
end

AreaRows("ns.Data.ZONES", ns.Data.ZONES, ns.Data.ZONE_COLUMNS and ns.Data.ZONE_COLUMNS.AREA_ID or 1)
AreaRows("ns.Data.INSTANCE_AREAS", ns.Data.INSTANCE_AREAS, 1)

--------------------------------------------------------------------------------
-- Validate Data Sources
--------------------------------------------------------------------------------

--[[
	One entry per flavor-folder file, and one report row per entry on the Data tab. The label is
	the table-name part of the file name, so ns.DataSourceFileName names the file this client's
	folder built. Food, potions, scrolls and oils and stones are positional rows, { itemId,
	quality, useLevel, restores, buffs or enhances }, so the id is the first field.
	Recipients-Zones rows are { areaId, min level, max level, faction } and its instances
	{ areaId }, each checked by the name C_Map.GetAreaInfo gives it, since that name is what the
	/who zone filter sends and what a /who answer is read against; its column map is counted.

	Match-Rules, Match-Specs, Match-Stat-Budget, Match-Weapons, Match-Armor, Match-Classes,
	Scan-Stats and Recipients-Realms are keyed by tokens, stat globals, subclass numbers and realm
	names no client API looks up by ID, so they are "other" rows: each table's row count, and
	TABLE MISSING when this client's folder never built it.

	Game-IDs is { [constant] = spellId }, so each value is the id, checked as a spell.
]]
local function FirstField(_, row)
	return type(row) == "table" and row[1] or nil
end

-- For a map whose values are the IDs themselves: Game-IDs' { [constant] = spellId }.
local function RowValue(_, row)
	return type(row) == "number" and row or nil
end

local function RowField(position)
	return function(_, row)
		return type(row) == "table" and row[position] or nil
	end
end

local CONSUMABLE_COLUMNS = {
	{ "DATA_QUALITY", RowField(2) },
	{ "DATA_USE_LEVEL", RowField(3) },
	{ "DATA_RESTORES", RowField(4) },
}

local SCROLL_COLUMNS = {
	{ "DATA_QUALITY", RowField(2) },
	{ "DATA_USE_LEVEL", RowField(3) },
	{ "DATA_BUFFS", RowField(4) },
}

local OIL_STONE_COLUMNS = {
	{ "DATA_QUALITY", RowField(2) },
	{ "DATA_USE_LEVEL", RowField(3) },
	{ "DATA_ENHANCES", RowField(4) },
}

-- A zone with no faction is searched by both, so its cell says so rather than printing blank.
local ZONE_COLUMNS = {
	{ "DATA_MIN_LEVEL", RowField(2) },
	{ "DATA_MAX_LEVEL", RowField(3) },
	{
		"DATA_FACTION",
		function(_, row)
			return type(row) == "table" and (row[4] or "Both") or nil
		end,
	},
}

ns.DIAGNOSTIC_DATA_SOURCES = {
	-- { label, sources = { { table, kind, rowId or collect, dataColumns } } }
	{
		label = "Scan-Food",
		sources = {
			{ table = "FOOD_AND_WATER", kind = "item", rowId = FirstField, dataColumns = CONSUMABLE_COLUMNS },
		},
	},
	{
		label = "Scan-Potions",
		sources = {
			{ table = "POTIONS", kind = "item", rowId = FirstField, dataColumns = CONSUMABLE_COLUMNS },
		},
	},
	{
		label = "Scan-Scrolls",
		sources = {
			{ table = "SCROLLS", kind = "item", rowId = FirstField, dataColumns = SCROLL_COLUMNS },
		},
	},
	{
		label = "Scan-Oils-Stones",
		sources = {
			{ table = "OILS_AND_STONES", kind = "item", rowId = FirstField, dataColumns = OIL_STONE_COLUMNS },
		},
	},
	{
		label = "Scan-Stats",
		sources = {
			{ table = "STAT_MAP", kind = "other" },
		},
	},
	{
		label = "Recipients-Zones",
		sources = {
			{ table = "ZONES", kind = "area", rowId = FirstField, dataColumns = ZONE_COLUMNS },
			{ table = "INSTANCE_AREAS", kind = "area", rowId = FirstField },
			{ table = "ZONE_COLUMNS", kind = "other" },
		},
	},
	{
		label = "Recipients-Realms",
		sources = {
			-- No API names a realm off this cluster; the roster report checks this realm's against the client's.
			{ table = "LINKED_REALMS", kind = "other" },
		},
	},
	{
		label = "Match-Rules",
		sources = {
			{ table = "ITEM_RULES", kind = "other" },
		},
	},
	{
		label = "Match-Specs",
		sources = {
			{ table = "SPECS", kind = "other" },
		},
	},
	{
		label = "Match-Stat-Budget",
		sources = {
			{ table = "STAT_BUDGET", kind = "other" },
		},
	},
	{
		label = "Match-Weapons",
		sources = {
			{ table = "WEAPON_SUBCLASS", kind = "other" },
			{ table = "RELIC_SUBCLASS", kind = "other" },
			{ table = "WEAPON_CLASS_ORDER", kind = "other" },
			{ table = "WEAPON_SPECS", kind = "other" },
		},
	},
	{
		label = "Match-Armor",
		sources = {
			{ table = "ARMOR_SUBCLASS", kind = "other" },
			{ table = "NATIVE_ARMOR", kind = "other" },
			{ table = "ARMOR_WEIGHT", kind = "other" },
			{ table = "UNIVERSAL_EQUIP_LOC", kind = "other" },
		},
	},
	{
		label = "Match-Classes",
		sources = {
			{ table = "FACTION_CLASSES", kind = "other" },
			{ table = "CONSUMABLE_CLASSES", kind = "other" },
		},
	},
	{
		label = "Game-IDs",
		sources = {
			{ table = "SPELL_IDS", kind = "spell", rowId = RowValue },
		},
	},
}

--[[
	Validate Data reads each table off ns by name, and Play It Forward keeps its data on ns.Data,
	so each source's table is named on ns as well: the same reference, set once the data files have
	loaded. A table this client's folder never built stays nil and reports as TABLE MISSING.
]]
for _, entry in ipairs(ns.DIAGNOSTIC_DATA_SOURCES) do
	for _, source in ipairs(entry.sources) do
		ns[source.table] = ns.Data[source.table]
	end
end

--------------------------------------------------------------------------------
-- Reports
--------------------------------------------------------------------------------

ns.DIAGNOSTIC_REPORTS_OWN = {
	settings = {
		{
			id = "mailbox",
			title = "Mailbox",
			description = "Whether the mailbox is open, whether the window would open, and where a mail run stands.",
			build = function()
				return ns:BuildMailboxReport()
			end,
		},
		{
			id = "bags",
			title = "Bag Scan",
			description = "Every occupied bag slot with the reason code that kept it off the list, or the verdict it got.",
			build = function()
				return ns:BuildBagScanReport()
			end,
		},
		{
			id = "roster",
			title = "Recipient Roster",
			description = "Everyone Find Recipients has found, with their fairness state and the items they qualify for.",
			build = function()
				return ns:BuildRosterReport()
			end,
		},
		{
			id = "display",
			title = "Display Context",
			description = "Shows your screen size, UI scale and the mail window's saved position.",
			build = function()
				return ns:BuildDisplayContextReport()
			end,
		},
	},
	code = {
		{
			id = "itemVerdict",
			title = "Item Verdict",
			description = "Explains one item: its stats from both sources, who can use it, and who it goes to.",
			input = {
				field = "verdictLink",
				description = "Shift-click an item into the chat box, copy the link, and paste it here. A bare item id works too.",
			},
			build = function(value)
				return ns:BuildItemVerdictReport(value)
			end,
		},
		{
			id = "classGroups",
			title = "Class Groups",
			description = "The specs each class counts, the armor groups for an item requiring the level you enter or your own level, and the weapon groups.",
			input = {
				field = "groupLevel",
				description = "The item's required level. Leave it empty to use your own level.",
			},
			build = function(value)
				return ns:BuildClassGroupsReport(value)
			end,
		},
	},
	localization = {
		{
			id = "mailLength",
			title = "Message Length: Outgoing Mail",
			description = "Measures the subject and body a stranger receives, stock and yours, against the mail window's limits.",
			build = function()
				return ns:BuildMailPreviewReport()
			end,
			count = { "OVER", ns.DiagnosticsStrings.MESSAGES_ALL_FIT, ns.DiagnosticsStrings.MESSAGES_SOME_OVER },
		},
	},
}

--------------------------------------------------------------------------------
-- Event Log Filters
--------------------------------------------------------------------------------

--[[
	The firehoses the add-on registers that are sometimes signal, each classified per firing by the
	live handler's own test, called rather than restated, so the log never lies about what fired.
	UI_ERROR_MESSAGE (Features/Mail-Sender.lua) carries every red combat error, and a mail refusal
	among them; GET_ITEM_INFO_RECEIVED (Features/Match-List.lua) fires for every item the client
	loads, and rescans the open window for some, or repaints the letter preview for its one sample item
	(Options/Options-Mail.lua).
]]
ns.DIAGNOSTIC_MESSAGE_EVENTS = {
	UI_ERROR_MESSAGE = {
		id = 1, -- (messageType, message)
		correlates = function(_, message)
			return ns.Distributor:IsMailError(message)
		end,
	},
	GET_ITEM_INFO_RECEIVED = {
		id = 1, -- (itemID, success)
		correlates = function(itemID, success)
			return itemID == ns.Distributor.SAMPLE_ITEM or ns.MatchList:WouldRescanItem(itemID, success)
		end,
	},
}

--[[
	The firehoses with no numeric id. BAG_UPDATE (Features/Match-List.lua) is signal exactly when it
	arms a rescan of the open window; otherwise it only marks the bags stale. GUILD_ROSTER_UPDATE
	(Features/Recipients-Guild.lua) fires on every guild login, logout and note edit, and is signal
	only while a roster is waited on.
]]
ns.DIAGNOSTIC_GATED_EVENTS = {
	BAG_UPDATE = {
		reason = "bags marked stale, no rescan",
		acts = function()
			return ns.MatchList:WouldRescan()
		end,
	},
	GUILD_ROSTER_UPDATE = {
		reason = "no roster waited on",
		acts = function()
			return ns.Guild:Pending() or ns.Guild:AwaitingLoginSave()
		end,
	},
}

--------------------------------------------------------------------------------
-- Saved Variables Summaries
--------------------------------------------------------------------------------

--[[
	A saved guild's roster, which the add-on reads itself and which runs to a thousand rows. The
	player's own edits, the unticked guild and the ignored members, sit beside it and print in full.
]]
ns.DIAGNOSTIC_SAVED_SUMMARIES = { members = "roster members" }
