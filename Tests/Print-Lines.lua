--[[
	How a chat line opens. The harness stands in for Features/Announcements.lua so other cases read
	plain text; this one loads the real file over it and reads what reaches print.
]]

local Harness = require("Harness")
local test, equal = Harness.test, Harness.equal

test("a chat line opens with the Short Name", function()
	local ns = Harness.LoadAddon(ADDON_ROOT)
	local chunk = assert(loadfile(ADDON_ROOT .. "/Features/Announcements.lua"))
	chunk("Play-It-Forward", ns)

	local lines = {}
	local realPrint = print
	print = function(line)
		lines[#lines + 1] = line
	end
	local ok, err = pcall(ns.PrintMessage, ns, "Hello")
	print = realPrint
	assert(ok, err)

	equal(#lines, 1, "one line printed")
	equal(
		lines[1],
		ns.GetColor("INFO") .. "PIF|r " .. ns.GetColor("SEPARATOR") .. "//|r " .. ns.GetColor("TEXT") .. "Hello|r",
		"name, separator, message"
	)
end)
