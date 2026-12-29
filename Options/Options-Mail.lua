local ADDON_NAME, ns = ...
local L = ns.L

local Kit = ns.OptionsKit
local GetColor = ns.GetColor
local Distributor = ns.Distributor
local AceGUI = LibStub("AceGUI-3.0")

--------------------------------------------------------------------------------
-- Mail Editor Widget
--------------------------------------------------------------------------------

--[[
	The player's subject and body on the left, the mail exactly as it will be sent on the right.

	ONE CUSTOM WIDGET, NOT TWO AceConfig INPUTS. An input saves through AceConfigDialog, which
	redraws the whole panel after every set, so saving on each keystroke would take the cursor out
	of the box mid-word. This widget writes the profile itself on every change and repaints only
	its own preview, and AceConfigDialog never hears about the typing. It is fed as a description
	row, the one control type whose only calls are SetText and SetFontObject. The row's name, a key of
	Distributor.LETTERS, says which letter it edits.

	No length limit while typing: Distributor:BuildSubject and BuildBody cut an overlong copy and
	end it with "...", and the preview shows that cut as it happens. The preview and the counts are
	written for one sample gift, with {name} and {item} filled in; the boxes keep them as typed.
]]
local WIDGET_TYPE, WIDGET_VERSION = ADDON_NAME .. "_MailEditor", 3

-- On the Spacing Scale, as every gap in the add-on's own layout is.
local HEADING_HEIGHT = 16
local COLUMN_GAP = 16
local BODY_LINES = 16
-- The subject EditBox's label sits above its input; the preview box lines up with the input.
local SUBJECT_LABEL_HEIGHT = 16
local PREVIEW_PADDING = 8
local BODY_GAP = 8
-- Two wrapped lines of the {name} and {item} hint under the body box.
local TOKENS_HEIGHT = 32

local PREVIEW_BACKDROP = {
	bgFile = [[Interface\Tooltips\UI-Tooltip-Background]],
	edgeFile = [[Interface\Tooltips\UI-Tooltip-Border]],
	edgeSize = 16,
	insets = { left = 4, right = 3, top = 4, bottom = 3 },
}

-- The gift the preview is written for. The ID stands in for the item's name until the client has it.
local function SampleGift(self)
	local itemID = Distributor.SAMPLE_ITEM
	return {
		name = Distributor.SAMPLE_NAME,
		item = (C_Item.GetItemInfo(itemID)) or L["LOADING_ITEM"]:format(itemID),
		guild = self.letter == "GUILD",
	}
end

-- The profile key this editor's "subject" or "body" box is saved under.
local function FieldKey(self, field)
	return Distributor.LETTERS[self.letter][field]
end

-- "16/31" for the filled text, red once it runs past the limit and will be cut.
local function Measure(self, field)
	local text = Distributor:FillTokens(Distributor:CleanText(self[field]:GetText()), SampleGift(self))
	local length, max = #text, Distributor.MAIL_FIELDS[FieldKey(self, field)].max
	local color = (length > max) and GetColor("OFF") or GetColor("HELP")
	return length, max, color
end

--[[
	The preview is as tall as the mail it shows, never shorter than the editor beside it. A custom
	body gets MAIL_POWERED_BY appended, so a box sized to the editor cut that off the moment the
	player wrote near the limit -- the one line the preview most needs to show. When the box
	grows the row grows with it, and the panel is laid out again so nothing below overlaps it.
]]
local function Fit(self)
	local text = self.previewSubject:GetStringHeight() + self.previewBody:GetStringHeight()
	local height = math.max(self.minPreviewHeight, text + PREVIEW_PADDING * 3)
	self.preview:SetHeight(height)

	local rowHeight = math.max(self.baseHeight, HEADING_HEIGHT + SUBJECT_LABEL_HEIGHT + height + 4)
	if rowHeight ~= self.rowHeight then
		self.rowHeight = rowHeight
		self:SetHeight(rowHeight)
		local parent = self.parent
		while parent and parent.DoLayout do
			parent:DoLayout()
			parent = parent.parent
		end
	end
end

--[[
	A FontString wraps its text, and sizes itself to it, only when the text is set. Text set before
	the panel settles the box's width (every redraw, a Reset included) kept the line count of the
	old width and drew the rest as "...". So the text is set again at each new width, and cleared
	first, since setting the same string again does not wrap it again.

	The width is set by hand, not left to anchors: inside the box's OnSizeChanged an anchored
	FontString still reports the old width, so the stock mail opened cut off at its last line.
]]
local function Wrap(self)
	local width = self.preview:GetWidth() - PREVIEW_PADDING * 2
	local gift = SampleGift(self)
	for fontString, text in pairs({
		[self.previewSubject] = Distributor:BuildSubject(gift),
		[self.previewBody] = Distributor:BuildBody(gift),
	}) do
		if width > 0 then
			fontString:SetWidth(width)
		end
		fontString:SetText("")
		fontString:SetText(text)
	end
	Fit(self)
end

local function Repaint(self)
	Wrap(self)

	local subjectLength, subjectMax, subjectColor = Measure(self, "subject")
	local bodyLength, bodyMax, bodyColor = Measure(self, "body")
	self.count:SetText(
		subjectColor
			.. L["OPTIONS_MAIL_COUNT_SUBJECT"]:format(subjectLength, subjectMax)
			.. "|r   "
			.. bodyColor
			.. L["OPTIONS_MAIL_COUNT_BODY"]:format(bodyLength, bodyMax)
			.. "|r"
	)
end

-- Every redraw of the panel, and a Reset or profile switch is one, re-reads the profile.
local function Load(self)
	self.subject:SetText(Distributor:EditableText(FieldKey(self, "subject")))
	self.body:SetText(Distributor:EditableText(FieldKey(self, "body")))
	if not C_Item.GetItemInfo(Distributor.SAMPLE_ITEM) then
		C_Item.RequestLoadItemDataByID(Distributor.SAMPLE_ITEM)
	end
	Repaint(self)
end

-- The editors on screen, for the sample item's name landing: only they repaint, or the page would take the cursor.
local shownEditors = {}

local function OnGetItemInfoReceived(itemID, success)
	if itemID ~= Distributor.SAMPLE_ITEM or success == false then
		return
	end
	for editor in pairs(shownEditors) do
		Repaint(editor)
	end
end
ns.On("GET_ITEM_INFO_RECEIVED", OnGetItemInfoReceived)

local function OnChanged(self, field)
	return function(_, _, text)
		Distributor:SaveCustomText(FieldKey(self, field), text)
		Repaint(self)
	end
end

-- AceGUI widgets placed by hand: owned by this one for life, so never released back to the pool.
local function Adopt(child, parent)
	child.frame:SetParent(parent)
	child.frame:ClearAllPoints()
	child.frame:Show()
	return child
end

local methods = {
	--[[
		rowHeight, NOT self.height: AceGUI's Release clears that field on every recycled widget, so a
		second visit to the panel would call SetHeight(nil), throw inside Create and leave the page
		blank. Every visit starts from the editor's own extent and wraps again at the width it is given.
	]]
	OnAcquire = function(self)
		self.rowHeight = self.baseHeight
		self.previewWidth = nil
		self:SetHeight(self.baseHeight)
		shownEditors[self] = true
	end,

	OnRelease = function(self)
		shownEditors[self] = nil
		-- AceGUI leaves the old container here, and Fit would lay out a page that is no longer shown.
		self.parent = nil
		self.subject:ClearFocus()
		self.body:ClearFocus()
	end,

	--[[
		AceConfigDialog hands a description row its name, here the letter to edit. Set before anything
		is loaded, every time: a recycled editor may last have held the other letter.
	]]
	SetText = function(self, letter)
		self.letter = Distributor.LETTERS[letter] and letter or "EVERYONE"
		Load(self)
	end,

	SetFontObject = function() end,
}

local function Constructor()
	local frame = CreateFrame("Frame", nil, UIParent)
	frame:Hide()

	local widget = { frame = frame, type = WIDGET_TYPE, letter = "EVERYONE" }

	local yours = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	yours:SetPoint("TOPLEFT")
	yours:SetText(GetColor("TITLE") .. L["OPTIONS_MAIL_YOURS"] .. "|r")

	local subject = Adopt(AceGUI:Create("EditBox"), frame)
	subject:SetLabel(L["OPTIONS_MAIL_SUBJECT"])
	subject:DisableButton(true)
	subject:SetMaxLetters(0)
	subject.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -HEADING_HEIGHT)
	subject.frame:SetPoint("RIGHT", frame, "CENTER", -COLUMN_GAP / 2, 0)
	subject:SetCallback("OnTextChanged", OnChanged(widget, "subject"))

	local body = Adopt(AceGUI:Create("MultiLineEditBox"), frame)
	body:SetLabel(L["OPTIONS_MAIL_BODY"])
	body:DisableButton(true)
	body:SetNumLines(BODY_LINES)
	body.frame:SetPoint("TOPLEFT", subject.frame, "BOTTOMLEFT", 0, -BODY_GAP)
	body.frame:SetPoint("RIGHT", frame, "CENTER", -COLUMN_GAP / 2, 0)
	body:SetCallback("OnTextChanged", OnChanged(widget, "body"))

	local tokens = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	tokens:SetPoint("TOPLEFT", body.frame, "BOTTOMLEFT", 0, -4)
	tokens:SetPoint("RIGHT", frame, "CENTER", -COLUMN_GAP / 2, 0)
	tokens:SetHeight(TOKENS_HEIGHT)
	tokens:SetJustifyH("LEFT")
	tokens:SetJustifyV("TOP")
	local help, info = GetColor("HELP"), GetColor("INFO")
	tokens:SetText(
		help .. L["OPTIONS_MAIL_TOKENS"]:format(info .. "{name}|r" .. help, info .. "{item}|r" .. help) .. "|r"
	)

	local count = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	count:SetPoint("TOPLEFT", tokens, "BOTTOMLEFT", 0, -4)
	count:SetJustifyH("LEFT")

	local heading = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	heading:SetPoint("TOPLEFT", frame, "TOP", COLUMN_GAP / 2, 0)
	heading:SetText(GetColor("TITLE") .. L["OPTIONS_MAIL_PREVIEW"] .. "|r")

	local preview = CreateFrame("Frame", nil, frame, BackdropTemplateMixin and "BackdropTemplate" or nil)
	preview:SetPoint("TOPLEFT", frame, "TOP", COLUMN_GAP / 2, -(HEADING_HEIGHT + SUBJECT_LABEL_HEIGHT))
	preview:SetPoint("RIGHT", frame, "RIGHT")
	if preview.SetBackdrop then
		preview:SetBackdrop(PREVIEW_BACKDROP)
		preview:SetBackdropColor(0, 0, 0, 0.5)
		preview:SetBackdropBorderColor(0.4, 0.4, 0.4)
	end

	local previewSubject = preview:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	previewSubject:SetPoint("TOPLEFT", PREVIEW_PADDING, -PREVIEW_PADDING)
	previewSubject:SetJustifyH("LEFT")
	previewSubject:SetNonSpaceWrap(true)

	--[[
		Open at the bottom: the box is sized to the text (Fit), never the text clipped to the box.
		A run with no spaces wraps mid-word, as in the editor beside it: left unwrapped, it ran past
		the edge, ended in "...", and took every line after it, the footer included.
	]]
	local previewBody = preview:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	previewBody:SetPoint("TOPLEFT", previewSubject, "BOTTOMLEFT", 0, -PREVIEW_PADDING)
	previewBody:SetJustifyH("LEFT")
	previewBody:SetJustifyV("TOP")
	previewBody:SetNonSpaceWrap(true)

	widget.subject, widget.body, widget.count = subject, body, count
	widget.preview, widget.previewSubject, widget.previewBody = preview, previewSubject, previewBody
	-- The editor's own extent: the shortest the row, and the box, are ever drawn.
	widget.baseHeight = HEADING_HEIGHT
		+ subject.frame:GetHeight()
		+ BODY_GAP
		+ body.frame:GetHeight()
		+ 4
		+ TOKENS_HEIGHT
		+ 24
	widget.minPreviewHeight = subject.frame:GetHeight() + BODY_GAP + body.frame:GetHeight() - SUBJECT_LABEL_HEIGHT - 4
	widget.rowHeight = widget.baseHeight

	--[[
		Wrapped height depends on width, which the panel sets only after the text is in. Fit's own
		height change lands here too, so only a new width wraps again.
	]]
	preview:SetScript("OnSizeChanged", function(_, width)
		if width and width > 0 and width ~= widget.previewWidth then
			widget.previewWidth = width
			Wrap(widget)
		end
	end)
	for name, method in pairs(methods) do
		widget[name] = method
	end

	return AceGUI:RegisterAsWidget(widget)
end

AceGUI:RegisterWidgetType(WIDGET_TYPE, Constructor, WIDGET_VERSION)

--------------------------------------------------------------------------------
-- Mail Message Panel
--------------------------------------------------------------------------------

local function GuildLetterValues()
	local out = {}
	for _, choice in ipairs(Distributor.GUILD_LETTER_ORDER) do
		out[choice] = L["OPTIONS_GUILD_LETTER_" .. choice]
	end
	return out
end

local function NoGuildLetter()
	return not (ns.db and ns.db.profile.guildLetter == "OWN")
end

function ns.BuildMailOptions()
	local args = {
		descIntro = Kit.Desc(L["OPTIONS_MAIL_DESCRIPTION"], 1),
		spacerIntro = Kit.Spacer(2),

		editor = {
			type = "description",
			name = "EVERYONE",
			dialogControl = WIDGET_TYPE,
			width = "full",
			order = 3,
		},
		spacerGuildLetter = Kit.Spacer(4),

		guildLetter = Kit.LabelRow(5, nil, L["OPTIONS_GUILD_LETTER"], {
			type = "select",
			desc = L["OPTIONS_GUILD_LETTER_DESCRIPTION"],
			values = GuildLetterValues,
			sorting = Distributor.GUILD_LETTER_ORDER,
			get = Kit.GetChoice("profile", "guildLetter", GuildLetterValues, "SAME"),
			set = Kit.Set("profile", "guildLetter"),
		}),
		spacerGuildEditor = Kit.Spacer(6, NoGuildLetter),
		guildEditor = {
			type = "description",
			name = "GUILD",
			dialogControl = WIDGET_TYPE,
			width = "full",
			order = 7,
			hidden = NoGuildLetter,
		},
		spacerReset = Kit.Spacer(8),

		--[[
			One Reset for both letters (README-Notes: One mail reset), so it asks. The Letter to
			Guildmates choice is not text and stays. Never disabled: the panel is not redrawn while the
			player types, so a gate would go stale.
		]]
		reset = Kit.ResetRow(
			9,
			nil,
			L["OPTIONS_MAIL_RESET_CAPTION"],
			L["OPTIONS_MAIL_RESET_DESCRIPTION"],
			nil,
			function()
				for key in pairs(Distributor.MAIL_FIELDS) do
					ns.db.profile[key] = ""
				end
			end,
			L["OPTIONS_MAIL_RESET_CONFIRM"]
		),
	}

	return {
		type = "group",
		name = L["TAB_MAIL_MESSAGE"],
		args = args,
	}
end
