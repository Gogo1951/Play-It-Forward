--[[
	What a stranger actually receives.

	The stock copy lives in Locales/enUS.lua, and the player may replace either half on the
	Mail Message Text panel. So what is worth checking is that the mailer sends the stock text
	unchanged until they do, and sends their words once they have, with the one-line
	footer under them so the add-on is still named.

	LENGTH IS ENFORCED. 500 characters, confirmed against a live mailbox: past it the
	mail arrives cut short, and what goes missing is the end -- the sign-off first. This
	failing is the only thing standing between an edit to the copy and a stranger
	receiving three and a half paragraphs.
]]

local Harness = require("Harness")
local test, check, equal = Harness.test, Harness.check, Harness.equal

local function load()
	return Harness.LoadAddon(ADDON_ROOT)
end

local SUBJECT_MAX = 31
local BODY_MAX = 500

--------------------------------------------------------------------------------

test("an untouched profile sends the stock subject", function()
	local ns = load()

	equal(ns.Distributor:BuildSubject(), "Play It Forward!", "the shipped subject")
	equal(ns.db.profile.mailSubject, "", "and nothing custom saved behind it")
end)

test("an untouched profile sends the stock body", function()
	local ns = load()

	equal(ns.Distributor:BuildBody(), ns.L["MAIL_BODY"], "the shipped body")
	equal(ns.db.profile.mailBody, "", "nothing custom saved behind it")
	equal(ns.db.profile.appendMessage, nil, "no toggle for including it")
	equal(ns.db.profile.appendLeftoverNote, nil, "and no disenchant note")
end)

--[[
	A value left by the earlier editor must not come back. The panel saves under new
	keys, so what a player wrote years ago and forgot does not reach a stranger now.
]]
test("a subject and body left in an old profile are ignored", function()
	local ns = load()
	ns.db.profile.subject = "Something Else"
	ns.db.profile.message = "Some other body entirely."

	equal(ns.Distributor:BuildSubject(), "Play It Forward!", "the fixed subject still wins")
	equal(ns.Distributor:BuildBody(), ns.L["MAIL_BODY"], "and the fixed body")
end)

test("the subject fits the client's subject box", function()
	local ns = load()
	local subject = ns.Distributor:BuildSubject()

	check(#subject <= SUBJECT_MAX, ("%d chars, cap %d: %q"):format(#subject, SUBJECT_MAX, subject))
end)

test("the body fits what a mailbox will carry", function()
	local ns = load()
	local body = ns.Distributor:BuildBody()

	check(#body <= BODY_MAX, ("%d chars, cap %d -- the sign-off is what gets cut"):format(#body, BODY_MAX))
end)

--[[
	Headroom, not just a pass. Sitting four characters under the cap means the next
	wording change breaks it, and the person making that change is reading the copy
	rather than counting it.
]]
test("the body has room for an edit", function()
	local ns = load()
	local body = ns.Distributor:BuildBody()

	check(#body <= BODY_MAX - 50, ("%d chars leaves %d spare"):format(#body, BODY_MAX - #body))
end)

test("the body is four paragraphs separated by blank lines", function()
	local ns = load()
	local paragraphs = {}
	for part in (ns.Distributor:BuildBody() .. "\n\n"):gmatch("(.-)\n\n") do
		if part ~= "" then
			paragraphs[#paragraphs + 1] = part
		end
	end

	equal(#paragraphs, 4, "four paragraphs")
	check(paragraphs[1]:find("^Just a little something"), "opens by saying it is a gift")
	check(paragraphs[2]:find("No strings attached"), "then what to do with it")
	check(paragraphs[3]:find("CurseForge and Wago"), "then where the add-on lives")
	equal(paragraphs[4], "Happy adventuring!", "signs off")
end)

test("the text carries no display escapes", function()
	local ns = load()

	--[[
		Mail is plain text. A color escape or an item link arrives as literal pipe
		characters, and nothing in the send path strips them.
	]]
	check(not ns.Distributor:BuildSubject():find("|", 1, true), "subject carries no pipes")
	check(not ns.Distributor:BuildBody():find("|", 1, true), "body carries no pipes")
end)

test("apostrophes are the plain ASCII kind", function()
	local ns = load()
	local body = ns.Distributor:BuildBody()

	--[[
		Checked by character rather than by word. Pinning a specific contraction ties this
		case to the copy, and the copy is the thing most likely to change.
	]]
	check(not body:find("\226\128\153"), "no curly apostrophes")
	check(body:find("'", 1, true), "and the straight ones are there")
end)

--------------------------------------------------------------------------------
-- Custom copy
--------------------------------------------------------------------------------

test("a custom subject is sent as written", function()
	local ns = load()
	ns.db.profile.mailSubject = "A gift from Gogo"

	equal(ns.Distributor:BuildSubject(), "A gift from Gogo", "the player's subject")
	equal(ns.Distributor:BuildBody(), ns.L["MAIL_BODY"], "and the stock body, untouched")
end)

--[[
	THE BRANDING IS NOT OPTIONAL. The stock body explains the add-on itself; a rewritten one
	loses that paragraph, so the short footer goes under it.
]]
test("a custom body ends with the footer", function()
	local ns = load()
	ns.db.profile.mailBody = "Enjoy, friend!"

	equal(
		ns.Distributor:BuildBody(),
		"Enjoy, friend!\n\n" .. ns.L["MAIL_POWERED_BY"],
		"the player's words, then the footer"
	)
	check(ns.L["MAIL_POWERED_BY"]:find("Play It Forward", 1, true) ~= nil, "and the footer names the add-on")
end)

test("the footer goes under a custom body only", function()
	local ns = load()
	local footer = ns.L["MAIL_POWERED_BY"]
	check(not ns.Distributor:BuildBody():find(footer, 1, true), "the stock mail carries no footer")
	check(ns.L["MAIL_BODY"]:find("Play It Forward", 1, true) ~= nil, "since it names the add-on itself")
	ns.db.profile.mailBody = ns.L["MAIL_BODY"]:gsub("level", "grow")
	equal(ns.Distributor:BuildBody():sub(-#footer), footer, "and a one-word edit gets one")
end)

test("a box holding only whitespace sends the stock copy", function()
	local ns = load()
	ns.db.profile.mailSubject = "   "
	ns.db.profile.mailBody = "\n\n  \n"

	equal(ns.Distributor:BuildSubject(), "Play It Forward!", "stock subject")
	equal(ns.Distributor:BuildBody(), ns.L["MAIL_BODY"], "the stock body")
end)

-- A typed pipe comes back from an edit box as ||, and either is a broken escape in a mail.
test("custom copy is trimmed and loses its pipes", function()
	local ns = load()
	ns.db.profile.mailSubject = "  Hi || there  "
	ns.db.profile.mailBody = "Line one\r\nLine | two\n"

	equal(ns.Distributor:BuildSubject(), "Hi  there", "subject trimmed, pipes gone")
	check(not ns.Distributor:BuildBody():find("|", 1, true), "body carries no pipes")
	check(not ns.Distributor:BuildBody():find("\r", 1, true), "and no carriage returns")
end)

--[[
	NO LIMIT WHILE TYPING. The editor stores whatever the player writes, and the mailer cuts
	an overlong copy three bytes early and ends it with "...", so it still arrives whole.
]]
test("a custom body that fits is sent whole", function()
	local ns = load()
	ns.db.profile.mailBody = string.rep("x", ns.Distributor.CUSTOM_BODY_MAX)

	local body = ns.Distributor:BuildBody()
	equal(#body, BODY_MAX, "exactly at the cap")
	check(not body:find("...", 1, true), "and nothing cut")
end)

test("an overlong custom body is cut with ... and keeps its footer", function()
	local ns = load()
	local footer = "\n\n" .. ns.L["MAIL_POWERED_BY"]
	ns.db.profile.mailBody = string.rep("x", 700)

	local body = ns.Distributor:BuildBody()
	equal(#body, BODY_MAX, "cut to the cap")
	equal(body:sub(-#footer), footer, "the footer survives whole")
	equal(
		body:sub(1, -#footer - 1),
		string.rep("x", ns.Distributor.CUSTOM_BODY_MAX - 3) .. "...",
		"the note ends in ..."
	)
	equal(ns.db.profile.mailBody, string.rep("x", 700), "and the saved text is not cut")
end)

test("an overlong custom subject is cut with ...", function()
	local ns = load()
	ns.db.profile.mailSubject = "Some really long title that keeps going"

	local subject = ns.Distributor:BuildSubject()
	check(#subject <= SUBJECT_MAX, ("%d bytes, cap %d"):format(#subject, SUBJECT_MAX))
	-- Three bytes early lands on the space after "that", which is trimmed before the ... goes on.
	equal(subject, "Some really long title that...", "cut, then ...")
end)

-- A cut that lands inside a multi-byte character drops the character, never half of it.
test("a cut never splits a character", function()
	local ns = load()
	-- 27 ASCII bytes, then a three-byte character straddling the 28-byte budget.
	ns.db.profile.mailSubject = string.rep("a", 27) .. "\227\129\130" .. "tail"

	equal(ns.Distributor:BuildSubject(), string.rep("a", 27) .. "...", "the split character is dropped")
end)

--------------------------------------------------------------------------------
-- {name} and {item}
--------------------------------------------------------------------------------

local AXE = "|cff1eff00|Hitem:15268::::::::20:::::::|h[Twin-bladed Axe]|h|r"
local GIFT = { name = "Spek-Ashkandi", item = AXE }

-- The Chinese word for "you" ends in byte 160, a space to %s on some computers.
test("a letter ending in a Chinese word keeps its last byte", function()
	local ns = load()
	ns.db.profile.mailSubject = " 送给你 "
	ns.db.profile.mailBody = "送给你\n"

	equal(ns.Distributor:BuildSubject(), "送给你", "the subject, trimmed and whole")
	equal(ns.Distributor:BuildBody(), "送给你\n\n" .. ns.L["MAIL_POWERED_BY"], "and the body above its footer")
end)

test("{name} and {item} are filled in for each gift, as often as they are written", function()
	local ns = load()
	ns.db.profile.mailSubject = "For {name}: {item}"
	ns.db.profile.mailBody = "Hi {name}! Enjoy {item}, {name}."

	equal(ns.Distributor:BuildSubject(GIFT), "For Spek: Twin-bladed Axe", "the subject, without the realm")
	equal(
		ns.Distributor:BuildBody(GIFT),
		"Hi Spek! Enjoy Twin-bladed Axe, Spek.\n\n" .. ns.L["MAIL_POWERED_BY"],
		"the body, then the footer"
	)
	equal(ns.db.profile.mailBody, "Hi {name}! Enjoy {item}, {name}.", "and the saved text keeps them")
	equal(ns.Distributor:BuildSubject(), "For {name}: {item}", "with no gift they stand as typed")
end)

test("any other word in braces, and a %, go out as typed", function()
	local ns = load()
	ns.db.profile.mailBody = "100% {free} for {name}, %s %1 {Name}"
	local body = ns.Distributor:BuildBody(GIFT)
	equal(body:match("^[^\n]+"), "100% {free} for Spek, %s %1 {Name}", "only {name} is filled")
end)

test("an item's name goes in with no icon, color or pipe", function()
	local ns = load()
	ns.db.profile.mailBody = "{item}"
	local link = "|cnIQ2:|Hitem:1::::::::20:::::::|h[Fine Flask |A:Professions-Quality-Tier1:17:15::1|a]|h|r"
	local body = ns.Distributor:BuildBody({ name = "Spek", item = link })
	equal(body:match("^[^\n]+"), "Fine Flask", "the name alone")
end)

test("the text is filled before it is cut to length", function()
	local ns = load()
	ns.db.profile.mailSubject = "{item} for you, dear {name}"
	local subject = ns.Distributor:BuildSubject(GIFT)
	check(#subject <= SUBJECT_MAX, ("%d bytes, cap %d"):format(#subject, SUBJECT_MAX))
	equal(subject, "Twin-bladed Axe for you, dea...", "cut, then ...")

	local footer = "\n\n" .. ns.L["MAIL_POWERED_BY"]
	ns.db.profile.mailBody = string.rep("x", ns.Distributor.CUSTOM_BODY_MAX - 6) .. "{item}"
	local body = ns.Distributor:BuildBody(GIFT)
	check(#body <= BODY_MAX, ("%d bytes, cap %d"):format(#body, BODY_MAX))
	equal(body:sub(-#footer - 3), "..." .. footer, "cut with ..., the footer whole")
end)

test("a gift's subject is recognized for its own name and item, and the stock one always", function()
	local ns = load()
	ns.db.profile.mailSubject = "{name}, your {item}"
	check(ns.Distributor:IsGiftSubject("Spek, your Twin-bladed Axe", "Spek", AXE), "built again for that mail")
	check(ns.Distributor:IsGiftSubject(ns.L["MAIL_SUBJECT"], "Spek", AXE), "sent before the player wrote one")
	check(not ns.Distributor:IsGiftSubject("Robin, your Twin-bladed Axe", "Spek", AXE), "not another name's")
end)

--------------------------------------------------------------------------------
-- Letter to Guildmates
--------------------------------------------------------------------------------

local GUILD_GIFT = { name = "Spek", item = AXE, guild = true }

test("a guildmate gets everyone's letter until the player says otherwise", function()
	local ns = load()
	equal(ns.db.profile.guildLetter, "SAME", "the default")
	ns.db.profile.mailSubject = "For {name}"
	ns.db.profile.guildSubject = "Guild {name}"
	equal(ns.Distributor:BuildSubject(GUILD_GIFT), "For Spek", "the same letter")
end)

test("Their Own goes to guildmates and nobody else, with the same rules", function()
	local ns = load()
	local footer = "\n\n" .. ns.L["MAIL_POWERED_BY"]
	ns.db.profile.guildLetter = "OWN"
	equal(ns.Distributor:BuildBody(GUILD_GIFT), ns.L["MAIL_BODY"], "an empty one is the stock letter")

	ns.db.profile.guildSubject = "{name}, from the guild"
	ns.db.profile.guildBody = "{item} for you, {name}."
	equal(ns.Distributor:BuildSubject(GUILD_GIFT), "Spek, from the guild", "the guild subject")
	equal(ns.Distributor:BuildBody(GUILD_GIFT), "Twin-bladed Axe for you, Spek." .. footer, "and body, footer and all")
	equal(ns.Distributor:BuildSubject(GIFT), ns.L["MAIL_SUBJECT"], "a stranger gets the stock subject")
	equal(ns.Distributor:BuildBody(GIFT), ns.L["MAIL_BODY"], "and body")

	ns.db.profile.guildBody = string.rep("x", 700)
	equal(#ns.Distributor:BuildBody(GUILD_GIFT), BODY_MAX, "and it is cut to the same cap")
end)

test("None sends a guildmate no letter, and strangers theirs", function()
	local ns = load()
	ns.db.profile.guildLetter = "NONE"
	equal(ns.Distributor:BuildSubject(GUILD_GIFT), nil, "no subject")
	equal(ns.Distributor:BuildBody(GUILD_GIFT), nil, "no body")
	equal(ns.Distributor:BuildBody(GIFT), ns.L["MAIL_BODY"], "a stranger's is unchanged")
end)

test("a returned gift is known by either letter's subject", function()
	local ns = load()
	ns.db.profile.mailSubject = "For {name}"
	ns.db.profile.guildSubject = "Guild gift: {item}"
	check(ns.Distributor:IsGiftSubject("For Spek", "Spek", AXE), "everyone's")
	check(ns.Distributor:IsGiftSubject("Guild gift: Twin-bladed Axe", "Spek", AXE), "the guild's")
	check(not ns.Distributor:IsGiftSubject("Twin-bladed Axe", "Spek", AXE), "not the item's bare name")
end)

--------------------------------------------------------------------------------
-- Saving from the editor
--------------------------------------------------------------------------------

test("saving the stock copy back stores nothing custom", function()
	local ns = load()
	ns.Distributor:SaveCustomText("mailBody", ns.L["MAIL_BODY"] .. "\n")
	ns.Distributor:SaveCustomText("mailSubject", "  Play It Forward!  ")

	equal(ns.db.profile.mailBody, "", "body back to stock")
	equal(ns.db.profile.mailSubject, "", "subject back to stock")
end)

test("saving an edit stores it as typed, cleaned but never cut", function()
	local ns = load()
	ns.Distributor:SaveCustomText("mailBody", "Hi || there\r\n" .. string.rep("y", 600))

	equal(ns.db.profile.mailBody, "Hi  there\n" .. string.rep("y", 600), "pipes and carriage returns gone")
end)

test("the editor opens on the custom copy, else the stock copy", function()
	local ns = load()
	equal(ns.Distributor:EditableText("mailSubject"), "Play It Forward!", "stock to edit from")
	ns.db.profile.mailSubject = "Mine"
	equal(ns.Distributor:EditableText("mailSubject"), "Mine", "then the player's own")
end)

--[[
	Every locale file keeps its own copy of the stock mail, English in each (README-Notes), and a
	client sends whichever copy its locale loads. The checks above read enUS alone, so every copy
	is held under the caps here: a copy that drifts longer would otherwise reach a stranger cut short.
]]
local LOCALES = { "enUS", "deDE", "esES", "esMX", "frFR", "itIT", "koKR", "ptBR", "ruRU", "zhCN", "zhTW" }

local function LocaleStrings(code)
	local strings = {}
	local chunk = assert(loadfile(ADDON_ROOT .. "/Locales/" .. code .. ".lua"))
	setfenv(
		chunk,
		setmetatable({
			LibStub = function()
				return {
					NewLocale = function()
						return strings
					end,
				}
			end,
		}, { __index = _G })
	)
	chunk("Play-It-Forward", {})
	return strings
end

-- Every string counted through ns.CountText.
local COUNTED = {
	"STATUS_START",
	"STATUS_MORE",
	"STATUS_DONE",
	"STATUS_READY",
	"STATUS_AWAY",
	"MAIL_DISTRIBUTING",
	"TOOLTIP_RECIPIENT_CANDIDATES",
	"OPTIONS_GUILD_STATUS",
}

test("every locale words each count for one and for many, with the same placeholders", function()
	local function placeholders(text)
		local found = {}
		for token in (text or "missing"):gmatch("%%%a") do
			found[#found + 1] = token
		end
		return table.concat(found, " ")
	end
	local english = LocaleStrings("enUS")
	for _, code in ipairs(LOCALES) do
		local strings = LocaleStrings(code)
		for _, key in ipairs(COUNTED) do
			local expected = placeholders(english[key])
			equal(placeholders(strings[key]), expected, code .. " " .. key)
			equal(placeholders(strings[key .. "_ONE"]), expected, code .. " " .. key .. "_ONE")
		end
	end
end)

test("every locale's {name} and {item} line has room for both", function()
	for _, code in ipairs(LOCALES) do
		local _, count = (LocaleStrings(code).OPTIONS_MAIL_TOKENS or ""):gsub("%%s", "")
		equal(count, 2, code)
	end
end)

test("every locale's stock mail fits the caps", function()
	for _, code in ipairs(LOCALES) do
		local strings = LocaleStrings(code)
		local subject, body = strings.MAIL_SUBJECT or "", strings.MAIL_BODY or ""
		check(#subject <= SUBJECT_MAX, ("%s subject is %d chars, cap %d"):format(code, #subject, SUBJECT_MAX))
		check(#body <= BODY_MAX, ("%s body is %d chars, cap %d"):format(code, #body, BODY_MAX))
	end
end)
