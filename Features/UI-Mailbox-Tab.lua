local ADDON_NAME, ns = ...
local L = ns.L

local UI = ns.UI
local Kit = ns.MenuKit

--------------------------------------------------------------------------------
-- Mailbox Tab
--------------------------------------------------------------------------------

--[[
	A square tab with the add-on's gift on the right edge of Blizzard's mail frame, or of TSM's mail
	window in its place, at every mailbox, the way Recipe Master hangs one off the profession
	window. The window never opens by itself: a click on the tab opens it beside the tab, a second
	click closes it, and the tab is lit while the window is up. With nothing to give, the tab is
	still there, and the window says so.

	PARENTED TO UIParent AND ANCHORED BESIDE the mail window, never parented to it and never
	writing to it: a frame parented to a Blizzard panel stays protected for good, and anything
	written to the panel taints it. Shown only while that window is, since it reads as part of it.
]]

-- Drawn by Menu-Kit (Style Guide → WINDOWS → Side Tabs). Features/UI-Window.lua opens the window clear of it.
UI.MAILBOX_TAB_SIZE = Kit.SIDE_TAB_SIZE

local GIFT_TEXTURE = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Includes\\Images\\Gift"

local tab

local function WindowShown()
	return UI.frame ~= nil and UI.frame:IsShown() == true
end

local function OpenWindow()
	-- UI:Open does not scan.
	ns.MatchList:EnsureScan()
	UI:Open()
end

local function CloseWindow()
	UI:Close()
	UI:SyncMailboxTab()
end

-- Back beside the mail frame at its first size. Features/UI-Window.lua owns the window's place.
local function ResetWindowPosition()
	if UI.ResetWindowPosition then
		UI:ResetWindowPosition()
	end
end

--------------------------------------------------------------------------------
-- Menu
--------------------------------------------------------------------------------

--[[
	The mouse over the tab opens a small Menu-Kit menu off its corner (Style Guide → MENUS), laid out
	as Good to Go's tab menu is: the window it opens as the header, gold, with the Short Name muted on
	the right; the row that opens the window and the one that puts it back in its first place; then
	the footer naming whose options open ("Play It Forward Options"). Read by Tests/ through
	UI:MailboxTabMenuEntries, so the rows can be checked without a frame.
]]
-- Built each time the menu opens, so the first row says Open or Close as the window is.
function UI:MailboxTabMenuEntries()
	local shown = WindowShown()
	local entries = {
		{ kind = "header", left = L["WINDOW_TITLE"], right = L["ADDON_SHORT_NAME"] },
		Kit.Spacer(),
		{
			kind = "action",
			left = shown and L["REOPEN_MENU_CLOSE"] or L["REOPEN_MENU_OPEN"],
			closes = true,
			onClick = shown and CloseWindow or OpenWindow,
		},
		{ kind = "action", left = L["REOPEN_MENU_RESET_POSITION"], closes = true, onClick = ResetWindowPosition },
	}
	Kit.OptionsRow(entries, L["REOPEN_MENU_OPTIONS"]:format(L["ADDON_SHORT_NAME"]))
	return entries
end

-- Whether the menu is open now. For the Mailbox diagnostics report and Tests/.
function UI:MailboxTabMenuShown()
	return tab ~= nil and tab.menu ~= nil and tab.menu:IsShown() == true
end

--------------------------------------------------------------------------------
-- Tab
--------------------------------------------------------------------------------

-- A click opens the window, or closes it when it is up. The kit hides the menu first: the window opens where it sits.
local function OnTabClick()
	if WindowShown() then
		UI:Close()
	else
		OpenWindow()
	end
	UI:SyncMailboxTab()
end

--------------------------------------------------------------------------------
-- Which mailbox window
--------------------------------------------------------------------------------

-- One function, so the kit hooks TSM's window once. TSM's window showing or hiding syncs the tab.
local function OnHostChange()
	UI:SyncMailboxTab()
end

-- Blizzard's mail window, or TSM's in its place (Kit.MailboxHost). Shared so UI:Open and PlaceAtFirst put the window beside the same host.
function UI:MailboxTabHost()
	if not ns.AtMailbox() then
		return nil
	end
	return Kit.MailboxHost(OnHostChange)
end

-- Which window the tab sits on, in words, for the Mailbox diagnostics report.
function UI:MailboxTabHostName()
	local host = self:MailboxTabHost()
	if host == nil then
		return "none"
	end
	return host == MailFrame and "Blizzard's mail window" or "TSM's mail window"
end

-- Whether the tab belongs on screen now: at a mailbox, whatever the window is doing. For the Mailbox diagnostics report.
function UI:WantsMailboxTab()
	return self:MailboxTabHost() ~= nil
end

local function Build()
	tab = Kit.CreateSideTab({
		name = "PlayItForwardMailboxTab",
		icon = GIFT_TEXTURE,
		host = function()
			return UI:MailboxTabHost()
		end,
		onClick = OnTabClick,
		menu = function()
			return UI:MailboxTabMenuEntries()
		end,
	})
end

--------------------------------------------------------------------------------
-- Ready count
--------------------------------------------------------------------------------

-- What the window would offer: gifts, plus leftover gear while Disenchant has an enchanter. Kept and unreadable rows don't count.
local function ReadyCount()
	local disenchanting = ns.db.profile.disenchantUnmatched and ns.Alts:Disenchanter() ~= nil
	local count = 0
	for _, item in ipairs(ns.MatchList:Items()) do
		if item.state == ns.Matcher.GIFT or (disenchanting and ns.MatchList:Disenchantable(item)) then
			count = count + 1
		end
	end
	return count
end

local shownCount = 0

--[[
	With the window shut, the tab reads the bags itself: EnsureScan rescans only after a bag change
	marked the scan stale, so a recheck with nothing new costs nothing. With the window open, the
	window's own scan keeps the list current. Never mid-run: sent slots stay full until confirmed.
]]
local function SyncCount()
	if not (WindowShown() or ns.Distributor:IsRunning()) then
		ns.MatchList:EnsureScan()
	end
	shownCount = ReadyCount()
	tab:SetCount(shownCount)
end

function UI:SyncMailboxTab()
	local host = self:MailboxTabHost()
	if not tab then
		if not host then
			return
		end
		Build()
	end
	if host then
		-- A failed count is reported, but never keeps the tab off the window.
		xpcall(SyncCount, geterrorhandler())
		tab:SetLit(WindowShown())
	else
		shownCount = 0
	end
	tab:Sync()
end

-- How far down from the mail window's top the tab sits, or nil when it isn't up. For the Mailbox diagnostics report.
function UI:MailboxTabTop()
	if not self:MailboxTabShown() then
		return nil
	end
	return tab.anchoredTop
end

--[[
	The kit rechecks where the tab sits; this rechecks its count while at the mailbox, since the
	bags can change with no event reaching the tab.
]]
local RECHECK = 0.5
local ticker

local function Recheck()
	UI:SyncMailboxTab()
	if not ns.AtMailbox() and ticker then
		ticker:Cancel()
		ticker = nil
	end
end

function UI:SyncMailboxTabSoon()
	self:SyncMailboxTab()
	if not ticker then
		ticker = C_Timer.NewTicker(RECHECK, Recheck)
	end
end

-- The number on the tab, 0 while it shows none. For the Mailbox diagnostics report and Tests/.
function UI:MailboxTabCount()
	if not self:MailboxTabShown() then
		return 0
	end
	return shownCount
end

function UI:MailboxTabShown()
	return tab ~= nil and tab.frame:IsShown() == true
end

-- Whether the tab is lit for an open window. For Tests/.
function UI:MailboxTabLit()
	return tab ~= nil and tab.frame:GetChecked() == true
end
