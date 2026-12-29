--[[
	The Mail Message Text panel's editor (Options/Options-Mail.lua): the preview and the counts are
	written for a sample gift, while the boxes and the saved text keep {name} and {item} as typed.
]]

local Harness = require("Harness")
local Stub = Harness.Stub
local test, check, equal = Harness.test, Harness.check, Harness.equal

local SAMPLE_ID = 15268

--[[
	The panel's file on top of a loaded add-on, with an AceGUI that builds what the file registers.
	cached is whether the client already has the sample item's name.
]]
local function load(cached)
	local constructor, version
	local requested = {}
	local ns = Harness.LoadAddon(ADDON_ROOT, function()
		local stock = LibStub
		LibStub = function(name)
			local library = stock(name)
			if name == "AceGUI-3.0" then
				library.Create = function()
					local child = Stub.NewFrame()
					child.frame = Stub.NewFrame()
					child.callbacks = {}
					child.SetCallback = function(self, event, fn)
						self.callbacks[event] = fn
					end
					return child
				end
				library.RegisterAsWidget = function(_, widget)
					-- AceGUI's own base methods, which every registered widget gets.
					widget.SetHeight = function() end
					return widget
				end
				library.RegisterWidgetType = function(_, _, build, number)
					constructor, version = build, number
				end
			end
			return library
		end
		C_Item.RequestLoadItemDataByID = function(itemID)
			requested[#requested + 1] = itemID
		end
		Stub.itemsByLink[SAMPLE_ID] = { id = SAMPLE_ID, name = "Twin-bladed Axe", cached = cached }
	end)
	assert(loadfile(ADDON_ROOT .. "/Options/Options-Mail.lua"))("Play-It-Forward", ns)
	return ns, constructor, requested, version
end

local function editor(constructor, letter)
	local widget = constructor()
	widget:OnAcquire()
	widget:SetText(letter or "EVERYONE")
	return widget
end

test("the preview shows the sample gift, and the boxes keep the tokens", function()
	local ns, constructor = load(true)
	ns.db.profile.mailSubject = "For {name}"
	ns.db.profile.mailBody = "Enjoy {item}, {name}."
	local widget = editor(constructor)

	equal(widget.previewSubject.shownText, "For Spek", "the subject")
	equal(widget.previewBody.shownText:match("^[^\n]+"), "Enjoy Twin-bladed Axe, Spek.", "the body")
	equal(widget.subject.shownText, "For {name}", "the subject box as typed")
	equal(widget.body.shownText, "Enjoy {item}, {name}.", "the body box as typed")
end)

test("the counts measure the filled text", function()
	local ns, constructor = load(true)
	ns.db.profile.mailSubject = "{item}"
	local widget = editor(constructor)
	local expected = ns.L["OPTIONS_MAIL_COUNT_SUBJECT"]:format(#"Twin-bladed Axe", ns.Distributor.SUBJECT_MAX)
	check(widget.count.shownText:find(expected, 1, true), "got " .. widget.count.shownText)
end)

test("the guild letter has its own editor, shown only for Their Own", function()
	local ns, constructor = load(true)
	local args = ns.BuildMailOptions().args
	for _, choice in ipairs({ "SAME", "NONE" }) do
		ns.db.profile.guildLetter = choice
		equal(args.guildEditor.hidden(), true, "hidden for " .. choice)
		equal(args.spacerGuildEditor.hidden(), true, "with its spacer")
	end
	ns.db.profile.guildLetter = "OWN"
	equal(args.guildEditor.hidden(), false, "shown for Their Own")

	ns.db.profile.mailSubject = "For {name}"
	ns.db.profile.guildSubject = "Guild {name}"
	local widget = editor(constructor, args.guildEditor.name)
	equal(widget.subject.shownText, "Guild {name}", "it opens on the guild letter")
	equal(widget.previewSubject.shownText, "Guild Spek", "and previews it")

	-- Recycled for the other letter, as AceGUI does.
	widget:SetText(args.editor.name)
	equal(widget.subject.shownText, "For {name}", "the same editor on everyone's letter")
	equal(widget.previewSubject.shownText, "For Spek", "previewing that one")
end)

test("typing saves to the letter being edited", function()
	local ns, constructor = load(true)
	ns.db.profile.guildLetter = "OWN"
	local widget = editor(constructor, "GUILD")
	widget.subject.callbacks.OnTextChanged(widget.subject, "OnTextChanged", "Guild gift")
	equal(ns.db.profile.guildSubject, "Guild gift", "the guild's")
	equal(ns.db.profile.mailSubject, "", "and not everyone's")
end)

test("the one Reset clears both letters and leaves the choice", function()
	local ns = load(true)
	local profile = ns.db.profile
	profile.guildLetter = "OWN"
	profile.mailSubject, profile.mailBody, profile.guildSubject, profile.guildBody = "a", "b", "c", "d"
	ns.BuildMailOptions().args.reset.args.cell2.func()
	for _, key in ipairs({ "mailSubject", "mailBody", "guildSubject", "guildBody" }) do
		equal(profile[key], "", key)
	end
	equal(profile.guildLetter, "OWN", "the choice stays")
end)

test("an uncached sample item shows its ID, then its name once it loads", function()
	local ns, constructor, requested = load(false)
	ns.db.profile.mailSubject = "{item}"
	local widget = editor(constructor)
	equal(widget.previewSubject.shownText, ns.L["LOADING_ITEM"]:format(SAMPLE_ID), "loading")
	equal(requested[1], SAMPLE_ID, "and it is asked for")

	-- The player is mid-word when the name lands: the boxes are not touched.
	widget.subject:SetText("typing")
	Stub.itemsByLink[SAMPLE_ID].cached = true
	ns.fire("GET_ITEM_INFO_RECEIVED", SAMPLE_ID, true)
	equal(widget.previewSubject.shownText, "Twin-bladed Axe", "the preview has the name")
	equal(widget.subject.shownText, "typing", "the box is left alone")

	widget:OnRelease()
	widget.previewSubject:SetText("closed")
	ns.fire("GET_ITEM_INFO_RECEIVED", SAMPLE_ID, true)
	equal(widget.previewSubject.shownText, "closed", "a closed page is not repainted")
end)
