local _, ns = ...
local L = ns.L

-- The mail's subject and body, stock or the player's own. Features/Mail-Sender.lua sends what these build.

-- Captures Mail-Sender's Distributor and limits at load, so it follows Mail-Sender in the TOC.
local Distributor = ns.Distributor
local SUBJECT_MAX, BODY_MAX = Distributor.SUBJECT_MAX, Distributor.BODY_MAX

--[[
	The stock body explains the add-on in its own paragraph. A custom body replaces that, so it
	goes out with MAIL_POWERED_BY under it: one short line, enough that a stranger still knows
	where the gift came from. A custom subject needs nothing added, because the body under it
	carries the name either way.
]]
local FOOTER = "\n\n" .. L["MAIL_POWERED_BY"]
local ELLIPSIS = "..."

-- What a custom body can run to before it is cut: the cap less the footer that follows it.
Distributor.CUSTOM_BODY_MAX = BODY_MAX - #FOOTER

--[[
	Which profile key holds which half, the stock text it replaces, and how long it may run. Read
	by the Mail Message Text panel too, so the editor and the mailer cannot disagree on a limit.
]]
Distributor.MAIL_FIELDS = {
	mailSubject = { stock = "MAIL_SUBJECT", max = SUBJECT_MAX },
	mailBody = { stock = "MAIL_BODY", max = Distributor.CUSTOM_BODY_MAX },
	guildSubject = { stock = "MAIL_SUBJECT", max = SUBJECT_MAX },
	guildBody = { stock = "MAIL_BODY", max = Distributor.CUSTOM_BODY_MAX },
}

-- The two letters and the profile keys each is written under. The panel's editors name theirs by these.
Distributor.LETTERS = {
	EVERYONE = { subject = "mailSubject", body = "mailBody" },
	GUILD = { subject = "guildSubject", body = "guildBody" },
}

-- The Letter to Guildmates choices, in the order its dropdown lists them.
Distributor.GUILD_LETTER_ORDER = { "SAME", "OWN", "NONE" }

-- The gift the Mail Message Text panel's preview is written for: Twin-bladed Axe, in the client's own words.
Distributor.SAMPLE_NAME = "Spek"
Distributor.SAMPLE_ITEM = 15268

--[[
	Pipes stripped rather than refused: an edit box hands a typed | back escaped as ||, and either
	form in a mail is a broken escape code. Line endings to \n, and outer whitespace trimmed, so
	a box holding nothing but a stray newline reads as empty and sends the stock copy. Every trim
	here names its bytes: %s can match the last byte of a Chinese letter on some computers.
]]
function Distributor:CleanText(text)
	if type(text) ~= "string" then
		return ""
	end
	text = text:gsub("\r\n?", "\n"):gsub("|", "")
	return (text:match("^[ \t\r\n]*(.-)[ \t\r\n]*$"))
end

--[[
	Cut to max bytes, with ELLIPSIS inside that budget to show it was cut. Never mid-character: a
	multi-byte character the cut would split is dropped whole, or the mail ends in a broken byte.
]]
local function Shorten(text, max)
	if #text <= max then
		return text
	end
	text = text:sub(1, max - #ELLIPSIS)
	local lead = text:find("[\192-\255][\128-\191]*$")
	if lead then
		local byte = text:byte(lead)
		local size = (byte >= 240 and 4) or (byte >= 224 and 3) or 2
		if #text - lead + 1 < size then
			text = text:sub(1, lead - 1)
		end
	end
	return (text:gsub("[ \t\r\n]+$", "")) .. ELLIPSIS
end

-- The saved custom text under this profile key, or nil when the stock copy stands.
function Distributor:CustomText(key)
	local text = self:CleanText(ns.db and ns.db.profile[key])
	if text ~= "" then
		return text
	end
	return nil
end

-- What a Mail Message box opens on: the player's words, else the stock copy to edit from.
function Distributor:EditableText(key)
	return self:CustomText(key) or self:CleanText(L[self.MAIL_FIELDS[key].stock])
end

--[[
	Stored as typed, never cut: the length rule is applied when the mail is built, so trimming a
	paragraph later brings back what was past the limit. The stock text, or nothing, stores "".
]]
function Distributor:SaveCustomText(key, text)
	text = self:CleanText(text)
	if text == self:CleanText(L[self.MAIL_FIELDS[key].stock]) then
		text = ""
	end
	ns.db.profile[key] = text
end

-- A link's item name alone: a mail is plain text, and Retail puts a quality icon inside the brackets.
local function PlainItemName(link)
	local name = link:match("|h%[(.-)%]|h") or link
	name = name:gsub("|A.-|a", ""):gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|.", "")
	return (name:match("^[ \t\r\n]*(.-)[ \t\r\n]*$"))
end

--[[
	{name} and {item} replaced with who the gift goes to and what it is. gift is { name, item }, item
	being a link or a plain name; without one, or for any other word in braces, the text stands as
	typed. A lookup table, never format or a replacement string, either of which reads a typed %.
]]
function Distributor:FillTokens(text, gift)
	if not gift then
		return text
	end
	return (
		text:gsub("{(%a+)}", {
			name = gift.name and Ambiguate(gift.name, "short"),
			item = gift.item and PlainItemName(gift.item),
		})
	)
end

-- Which of LETTERS this gift goes out with, or nil for a guildmate's while Letter to Guildmates is None.
local function LetterFor(gift)
	local choice = gift and gift.guild and ns.db and ns.db.profile.guildLetter
	if choice == "NONE" then
		return nil
	end
	return choice == "OWN" and Distributor.LETTERS.GUILD or Distributor.LETTERS.EVERYONE
end

-- Filled first and cut after, here and in BuildBody, so a long name can't push a mail past what the client accepts.
local function SubjectFor(letter, gift)
	local custom = Distributor:CustomText(letter.subject)
	if custom then
		return Shorten(Distributor:FillTokens(custom, gift), SUBJECT_MAX)
	end
	return L["MAIL_SUBJECT"]
end

--[[
	gift is { name, item, guild }, guild being true for a guildmate who isn't one of the player's own
	characters. Both answer nil for a gift that goes out with no letter.
]]
function Distributor:BuildSubject(gift)
	local letter = LetterFor(gift)
	return letter and SubjectFor(letter, gift)
end

function Distributor:BuildBody(gift)
	local letter = LetterFor(gift)
	if not letter then
		return nil
	end
	local custom = self:CustomText(letter.body)
	if custom then
		return Shorten(self:FillTokens(custom, gift), self.CUSTOM_BODY_MAX) .. FOOTER
	end
	return L["MAIL_BODY"]
end

--[[
	Whether a mail's subject is one of our gifts: either letter's subject built again for that sender
	and item, or the stock one, for a gift sent before the player wrote their own. A returned gift's
	sender is who it was mailed to, and nothing says whether they are a guildmate, so both letters
	are tried. A gift sent with no letter carries only the item's name, as any mail might, so its
	return goes unnamed.
]]
function Distributor:IsGiftSubject(subject, sender, link)
	if subject == L["MAIL_SUBJECT"] then
		return true
	end
	local gift = { name = sender, item = link }
	for _, letter in pairs(self.LETTERS) do
		if subject == SubjectFor(letter, gift) then
			return true
		end
	end
	return false
end
