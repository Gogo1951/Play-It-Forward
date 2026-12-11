local _, ns = ...
local L = ns.L

local GetColor = ns.GetColor

--------------------------------------------------------------------------------
-- Print Outs (Player Only)
--------------------------------------------------------------------------------

--[[
	ONE PRINT, ONE BODY COLOR, AND IT IS TEXT. There is no PrintWarning: the palette has no warning
	role, and a whole chat line of gold reads as shouting. Urgency is the copy's job -- a message
	that needs the player to do something says what to do in its first clause.
]]
function ns:BuildBrandedLine(message, nameKey)
	return GetColor("INFO")
		.. L[nameKey or "ADDON_TITLE"]
		.. "|r "
		.. GetColor("SEPARATOR")
		.. "//"
		.. "|r "
		.. GetColor("TEXT")
		.. tostring(message)
		.. "|r"
end

function ns:PrintMessage(message)
	print(ns:BuildBrandedLine(message))
end
