--[[
	Runs the cases required below; a new case file must be added to the list. Exits non-zero on
	any failure, so it can be wired to a hook or a build step.

		cd Play-It-Forward && lua5.1 Tests/Run.lua
]]

local here = arg[0]:match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path

ADDON_ROOT = here:match("^(.*)/[^/]*$") or "."

-- The game's upper and lower can change bytes over 127, which breaks a name outside English: so do these.
local upper, lower = string.upper, string.lower
function string.upper(text)
	return (upper(text):gsub("[\224-\246\248-\254]", function(byte)
		return string.char(byte:byte() - 32)
	end))
end
function string.lower(text)
	return (lower(text):gsub("[\192-\214\216-\222]", function(byte)
		return string.char(byte:byte() + 32)
	end))
end

local Harness = require("Harness")

require("Mailbox-Gate")
require("Delivery-Refresh")
require("Status-Line")
require("Print-Lines")
require("Distribution-Window")
require("Recipient-Tooltip")
require("Alts")
require("Disenchant")
require("Window-Skin")
require("Zone-Search")
require("Placement")
require("Recipient-Priority")
require("Stat-Scoring")
require("Talent-Trees")
require("Assignment")
require("Tooltip-Parsing")
require("Item-Identity")
require("Mail-Errors")
require("Mail-Returned")
require("Manual-Assignment")
require("Picker-Lists")
require("Query-Building")
require("Level-Band")
require("Options-Values")
require("Options-Open")
require("Mail-Contents")
require("Mail-Editor")
require("Item-Rules")
require("Consumable-Rules")
require("Consumable-Kinds")
require("Scroll-Rules")
require("Oil-Stone-Rules")
require("Guild-Roster")
require("Reassignment")
require("Fallback-Search")
require("Weapon-Rules")
require("Armor-Proficiency")
require("Event-Log-Noise")
require("Mists")
require("Spec-Choices")
require("Alts-And-Guilds")
require("Other-Client-Characters")
require("Outcomes")
require("Never-Give-Away")
require("Keep-In-Bags")

os.exit(Harness.run() == 0 and 0 or 1)
