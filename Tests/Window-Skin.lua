--[[
	The mail window under ElvUI, and how it is laid out.

	With ElvUI loaded, its Skins module dresses the window's buttons and ticks; without it nothing
	changes, and a Skins module that throws leaves the window working. The window has one size, its
	two buttons share theirs, and its rows are striped under each heading.
]]

local Harness = require("Harness")
local Stub = Harness.Stub
local test, check, equal = Harness.test, Harness.check, Harness.equal

local function load()
	return Harness.LoadAddon(ADDON_ROOT)
end

local function cloak()
	return Stub.Item({
		name = "Sentry Cloak",
		reqLevel = 19,
		equipLoc = "INVTYPE_CLOAK",
		classID = 4,
		subclassID = 1,
		stats = { ITEM_MOD_INTELLECT_SHORT = 5 },
	})
end

-- A stand-in for ElvUI's Skins module that counts what it was asked to dress.
local function fakeElvUI(throws)
	local calls = { Button = 0, CheckBox = 0, ScrollBar = 0 }
	local skins = {}
	for kind in pairs(calls) do
		skins["Handle" .. kind] = function()
			calls[kind] = calls[kind] + 1
			if throws then
				error("skin failed")
			end
		end
	end
	ElvUI = {
		{
			GetModule = function(_, name)
				return name == "Skins" and skins or nil
			end,
		},
	}
	return calls
end

--------------------------------------------------------------------------------

test("under ElvUI every kind of control is skinned", function()
	local calls = fakeElvUI()
	local ns = load()
	Stub.SetBackpack({ cloak() })
	ns.visitMailbox()
	ElvUI = nil

	check(ns.UI.frame ~= nil, "the window opened")
	--[[
		Find Recipients and Distribute. The value fields are bare text and an arrow with no box, and
		the list's scrollbar is the menus' own thin thumb, so neither is handed to the skin.
	]]
	check(calls.Button >= 2, ("buttons skinned, %d calls"):format(calls.Button))
	-- Gear, Consumables, five kinds, a heading's tick and one row's tick.
	check(calls.CheckBox >= 9, ("ticks skinned, %d calls"):format(calls.CheckBox))
end)

test("a Skins module that throws leaves the window working", function()
	fakeElvUI(true)
	local ns = load()
	Stub.SetBackpack({ cloak() })
	ns.visitMailbox()
	ElvUI = nil

	check(ns.UI.frame ~= nil and ns.UI.frame:IsShown(), "the window still opens")
	equal(#ns.UI:Items(), 1, "with its list")
end)

test("without ElvUI nothing is skinned and nothing breaks", function()
	ElvUI = nil
	local ns = load()
	Stub.SetBackpack({ cloak() })
	ns.visitMailbox()
	check(ns.UI.frame ~= nil and ns.UI.frame:IsShown(), "the window opens")
end)

--------------------------------------------------------------------------------
-- Layout
--------------------------------------------------------------------------------

-- Every size a frame is given, by frame, since the stub's frames keep none.
local function recordSizes()
	local sizes = {}
	local create = CreateFrame
	CreateFrame = function(...)
		local frame = create(...)
		rawset(frame, "SetSize", function(self, width, height)
			sizes[self] = { width = width, height = height }
		end)
		return frame
	end
	return sizes
end

test("the window has one size, and its buttons share theirs", function()
	local ns = load()
	local sizes = recordSizes()
	-- A size saved by a version whose window could be resized.
	ns.db.profile.windowSize = { width = 960, height = 640 }
	Stub.SetBackpack({ cloak() })
	ns.visitMailbox()

	local window = ns.UI.frame
	equal(sizes[window].width, 720, "720 wide")
	equal(sizes[window].height, 512, "512 tall")
	local find, distribute = sizes[window.findButton], sizes[window.distributeButton]
	equal(find.width, distribute.width, "one width for both buttons")
	equal(find.height, 24, "Find Recipients is 24 tall")
	equal(distribute.height, 24, "and so is Distribute")
end)

test("the level rule reads in the value color, as its open list does", function()
	local ns = load()
	Stub.SetBackpack({ cloak() })
	ns.visitMailbox()
	local text = ns.UI.frame.gapButton.text:GetText()
	equal(text:sub(1, 10), "|cffFFFF99", "light yellow")
end)

test("dragging saves the position per profile", function()
	local ns = load()
	Stub.SetBackpack({ cloak() })
	ns.visitMailbox()
	rawset(ns.UI.frame, "GetPoint", function()
		return "CENTER", nil, "CENTER", 300, 40
	end)
	ns.UI.frame.titleBar:GetScript("OnDragStop")(ns.UI.frame.titleBar)
	equal(ns.db.profile.windowPos.point, "CENTER", "its point")
	equal(ns.db.profile.windowPos.x, 300, "how far across")
	equal(ns.db.profile.windowPos.y, 40, "and how far up")
end)

test("every second row is striped, starting over under each heading", function()
	local ns = load()
	Stub.SetBackpack({ cloak(), cloak(), cloak(), cloak(), cloak() })
	ns.visitMailbox()
	-- Two matched, three still waiting for somebody.
	local items = ns.UI:Items()
	ns.UI:SetRecipient(items[1], { name = "Keefe", level = 18, class = "MAGE" })
	ns.UI:SetRecipient(items[2], { name = "Robin", level = 18, class = "PRIEST" })

	local drawn = {}
	for _, entry in ipairs(ns.UI:ListEntries()) do
		drawn[#drawn + 1] = entry.header and "heading" or (entry.striped and "striped" or "plain")
	end
	equal(table.concat(drawn, " "), "heading plain striped heading plain striped plain", "each section starts plain")
end)
