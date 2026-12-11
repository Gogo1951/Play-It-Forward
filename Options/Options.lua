local _, ns = ...
local L = ns.L

local Kit = ns.OptionsKit
local DiagnosticsStrings = ns.DiagnosticsStrings

--------------------------------------------------------------------------------
-- Registration
--------------------------------------------------------------------------------

--[[
	Called from the saved-variables init point in Core rather than at file scope, because the
	Profiles builder reads ns.db and registering at load would error. The tree:
	  Play It Forward (General, the root)
	    What to Give Away
	    Recipients
	      My Alts
	      My Guilds
	    Mail Message Text
	    Badge of Generosity
	    Profiles
	    Feedback & Support
	    Diagnostic Tools
	Registration order is tree order within each level.
]]

--[[
	For ns:OptionsPanelRoute; the kit keeps its own copy to open by. The ID is the only dependable
	way back to this panel: AceConfigDialog overrides the category ID to the display name only on
	clients lacking C_SettingsUtil.OpenSettingsPanel, so on a client that has it the ID is a
	generated one and a name lookup finds nothing.
]]
local rootCategoryID

function ns.RegisterOptionsPanels()
	local _, categoryID = Kit.RegisterPanel("General", ns.BuildGeneralOptions, L["ADDON_TITLE"])
	rootCategoryID = categoryID

	Kit.RegisterPanel("GiveAway", ns.BuildGiveAwayOptions, L["TAB_GIVE_AWAY"])
	Kit.RegisterPanel("Recipients", ns.BuildRecipientsOptions, L["TAB_RECIPIENTS"])
	Kit.RegisterPanel("Alts", ns.BuildAltsOptions, L["TAB_ALTS"], "Recipients")
	Kit.RegisterPanel("Guilds", ns.BuildGuildsOptions, L["TAB_GUILDS"], "Recipients")
	Kit.RegisterPanel("Mail", ns.BuildMailOptions, L["TAB_MAIL_MESSAGE"])
	Kit.RegisterPanel("Generosity", ns.BuildGenerosityOptions, L["BADGE_OF_GENEROSITY"])
	-- The stock table arrives with its own localized name.
	Kit.RegisterPanel("Profiles", ns.BuildProfilesOptions, ns.BuildProfilesOptions().name)
	Kit.RegisterPanel("FeedbackSupport", ns.BuildFeedbackSupportOptions, L["OPTIONS_FEEDBACK"])
	Kit.RegisterPanel("Diagnostics", ns.BuildDiagnosticsOptions, DiagnosticsStrings.TAB)

	-- My Alts opens on the character being played, My Guilds on the guild it is in, every visit.
	Kit.PrepareTree("Alts", function()
		return ns.QualifyPlayerName(ns.PlayerName())
	end)
	Kit.PrepareTree("Guilds", function()
		return ns.Guild:CurrentKey()
	end)
end

--------------------------------------------------------------------------------
-- Slash Commands
--------------------------------------------------------------------------------

--[[
	Mirrors the route the kit's ns:OpenOptionsPanel takes, for the diagnostics row: change them together.
	Routed by the category ID captured at registration, because the display name is not an
	identifier. The standalone window is a last resort a correctly registered panel never reaches.
]]
function ns:OptionsPanelRoute()
	if Settings and Settings.OpenToCategory and rootCategoryID then
		return "settings", true, "Settings.OpenToCategory, category ID " .. tostring(rootCategoryID)
	end
	return "standalone", false, "AceConfigDialog standalone window, outside the Options interface"
end

-- The one slash command, and it takes no arguments: everything else worth reaching is a button.
SLASH_PLAYITFORWARD1 = "/pif"
SlashCmdList.PLAYITFORWARD = function()
	ns:OpenOptionsPanel()
end
