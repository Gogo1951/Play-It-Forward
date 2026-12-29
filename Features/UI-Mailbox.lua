local _, ns = ...
local L = ns.L

local UI = ns.UI

local MatchList = ns.MatchList
local Picker = ns.Picker

--[[
	The mailbox lifecycle: finding recipients, handing the list to the mailer, and the open/close
	behavior around a mailbox. Features/UI-Window.lua owns the frame itself and
	Features/UI-Assignment.lua everything the player edits by hand; all three extend the one
	ns.UI table, so this file loads after them.
]]

--------------------------------------------------------------------------------
-- Recipient Finding
--------------------------------------------------------------------------------

--[[
	Free candidates next to a /who -- no button press, and none of the /who throttle -- so this runs
	on its own rather than being spent from the search plan. The client throttles GuildRoster
	itself: a request it drops is answered by the next GUILD_ROSTER_UPDATE instead. The answer
	lands on GUILD_ROSTER_UPDATE some frames later, which is why it re-assigns rather than
	returning anything.
]]
local function PullGuild()
	-- Your other characters' guilds, as saved: no server round trip, so they join at once.
	if MatchList:AddResults(ns.Guild:ReadSaved()) > 0 then
		UI:Assign()
	end
	ns.Guild:Request(function(members)
		if #members == 0 then
			return
		end
		if MatchList:AddResults(members) == 0 then
			return
		end
		if UI.frame and UI.frame:IsShown() then
			UI:Assign()
		end
	end)
end

--[[
	Your own characters, read from what each recorded at its last login: no server round trip, so
	this assigns at once rather than waiting on an answer the way the roster does.
]]
local function PullAlts()
	if MatchList:AddResults(ns.Alts:Read()) > 0 then
		UI:Assign()
	end
end

--[[
	Whether the search has started since the window opened, for the status line: before it has, the
	line says which button comes first. Set when a query goes out, or by a press with none to send
	(Send to Strangers off and no guild added by name). Cleared with the plan when the window closes.
]]
local searched = false

function UI:HasSearched()
	return searched
end

--[[
	Whether Find Recipients has been pressed since the window opened. Until it has, nothing is
	matched: the roster found earlier in the session is kept, but a list opened on yesterday's
	pairings reads as a search that already happened. Cleared when the window closes.
]]
local matching = false

-- For the Mailbox diagnostics report.
function UI:IsMatching()
	return matching
end

-- SendWho only fires from a real button press, so this is a stepper: one press, one query.
function UI:FindRecipients()
	Picker:Close()

	-- Mid-plan only once matching has started: a plan a rescan left standing is not a press.
	if matching and ns.Who:Remaining() > 0 then
		return self:Step()
	end
	matching = true

	--[[
		Only on a fresh plan, not on every press that steps one: the roster costs no press but does
		cost a walk of every member with a last-online call apiece, and cannot change much in five
		seconds.
	]]
	PullGuild()
	PullAlts()

	--[[
		Pools are deliberately not wiped: one query returns at most ~49 people, so pressing again
		adds to the roster. Nothing empties it inside a session; it dies with the session.

		The query goes out before anything is matched, so every press is a fresh search: matching
		first would prune the plan to whatever the saved names left uncovered, often nothing. Its
		answer matches against the whole roster, saved names included.
	]]
	local bands = MatchList:RescanBags()
	if #bands == 0 then
		self:Assign()
		return
	end

	if ns.Who:Plan(bands) == 0 then
		searched = true
	end
	self:Step()
end

function UI:Step()
	local sent = ns.Who:Step(function(results)
		--[[
			nil results: a query that never answered, back on the plan. Matched anyway, from the
			names already found, so a lost answer does not leave the press showing nothing.
		]]
		if results then
			MatchList:AddResults(results)
		end
		self:Assign()
	end)

	-- Locked the moment the query goes out: the throttle runs from the send, not the answer.
	if sent then
		searched = true
		self:LockFindButton()
	else
		-- Nothing went out, so no answer will match: match from the names already found.
		self:Assign()
	end
	self:SyncFindButton()
end

--[[
	Held for the full throttle rather than until the answer arrives: a reply often lands in under
	a second, and re-enabling then offers a press the server refuses for another four. Reads
	Who.THROTTLE rather than a five written here, so the lock cannot undercut the rule it reflects.
]]
local searchTimer

function UI:LockFindButton()
	if not (self.frame and self.frame.findButton) then
		return
	end
	self.frame.findButton:Disable()
	self.frame.findButton:SetText(L["BUTTON_SEARCHING"])

	if searchTimer then
		searchTimer:Cancel()
	end
	searchTimer = C_Timer.NewTimer(ns.Who.THROTTLE, function()
		searchTimer = nil
		if UI.frame and UI.frame.findButton then
			UI.frame.findButton:Enable()
			UI:SyncFindButton()
		end
	end)
end

--[[
	The first press of a targeted search for this item alone, from the bottom of its dropdown --
	for when the names on offer are not good enough. It asks who this item is actually for and
	goes looking for exactly them.

	It RETASKS the plan: whatever the previous plan still held is dropped for this item's
	attempts. Find Recipients steps the rest; every answer drops the attempts that could only turn
	up somebody who ties or loses to the row's holder, and the search ends when none is left
	(MatchList:Assign). The next fresh press rebuilds the full plan for every item. Runs off the
	picker click, which is the hardware event SendWho demands.
]]
function UI:FindRecipientsForItem(item)
	if not self:OffersRescan(item) then
		return
	end
	--[[
		Asked before retasking, never after: a press that cannot send now would drop the plan
		standing and cancel the query in flight, then sit silent until the next Find Recipients.
	]]
	local inFlight = ns.Who:InFlight()
	local wait = ns.Who:ThrottleLeft()
	if inFlight or wait > 0 then
		ns:PrintMessage(L["WHO_WAIT"]:format(math.max(1, math.ceil(wait))))
		return
	end
	matching = true
	MatchList:Target(item)
	ns.Who:Plan(ns.Matcher:TargetedBands(item), true)
	self:Step()
end

--[[
	Puts the button's one name back once the Searching lock is up. ONE NAME, whatever the plan
	holds: chat lines such as WHO_BLOCKED tell the player to press Find Recipients, so a second
	label for a mid-plan press would leave them looking for a button that is not on screen.

	Silent while the lock is up, or the callback would put a live-looking label on a dead button.
]]
function UI:SyncFindButton()
	-- Before the lock check: the line says how many searches are left even while the button waits.
	self:SyncStatus()
	if searchTimer then
		return
	end
	self.frame.findButton:SetText(L["BUTTON_FIND_RECIPIENTS"])
end

--[[
	The allocation is Features/Match-List.lua's; putting it on screen is what belongs here. Before
	Find Recipients this window only redraws: a hand pick or a rescan must not match the rest.
]]
function UI:Assign()
	if matching then
		MatchList:Assign()
	end
	self:Refresh()
	self:SyncFindButton()
end

--[[
	A rescan must re-plan: the level bands the plan was built from are exactly what a giftability
	setting changes. Pools are untouched, so nobody already found is lost.

	Plan before assigning. Assign clears the plan once no gift is left unmatched, so this order
	lets it drop a plan that turned out unnecessary; the other would leave a plan standing that
	nothing is searching for.

	With no frame built there is nothing to re-read into, so the scan is only marked stale for
	the next time the window opens.
]]
function UI:Rescan()
	if not self.frame then
		MatchList:MarkStale()
		return
	end
	local bands = MatchList:RescanBags()
	ns.Who:Plan(bands)
	self:Assign()
end

--------------------------------------------------------------------------------
-- Distribute checked rows
--------------------------------------------------------------------------------

function UI:Distribute()
	Picker:Close()
	local jobs = {}

	--[[
		One mail per person per run, enforced rather than merely intended: MatchList:Assign already
		holds to it, but two greens in one stranger's mailbox reads as spam and cannot be taken back.
		Your own alts are exempt, and so is a row the player set by hand: their choice always stands.
	]]
	local claimed = {}
	for _, item in ipairs(MatchList:Items()) do
		if item.send and item.recipient then
			local who = item.recipient.name
			local exempt = item.pinned or item.recipient.alt
			if claimed[who] and not exempt then
				ns:PrintMessage(L["MAIL_ALREADY_HAS_ONE"]:format(item.link, ns.ColorName(who, item.recipient.class)))
			else
				if not exempt then
					claimed[who] = true
				end
				--[[
					No copy to your own alts. A letter with text stays in the mailbox after its item is
					taken, so every item sent with a note leaves one more letter to delete by hand. With
					no body the letter clears itself once emptied, and the subject is left to the item
					name the client writes on attach. Anyone else's is built for them and their item, and
					a guildmate's is no copy either while Letter to Guildmates is None.
				]]
				local gift = not item.recipient.alt
						and { name = who, item = item.link, guild = item.recipient.guild and true or false }
					or nil
				table.insert(jobs, {
					bag = item.bag,
					slot = item.slot,
					uid = item.uid,
					link = item.link,
					recipient = who,
					level = item.recipient.level,
					class = item.recipient.class,
					-- Your own alt: forgotten if the server refuses mail for it.
					alt = item.recipient.alt,
					subject = gift and ns.Distributor:BuildSubject(gift) or nil,
					body = gift and ns.Distributor:BuildBody(gift) or nil,
				})
			end
		end
	end

	--[[
		Off the list on confirmation, never from a re-read of the bags: MAIL_SUCCESS lands before
		the client empties the slot, so a scan then finds the item still there and re-pairs it.
	]]
	ns.Distributor.onProgress = function(_, _, job, ok)
		if ok then
			UI:Delivered(job)
		else
			UI:ReleaseRecipient(job)
		end
	end
	ns.Distributor.onDone = function()
		UI:AfterDelivery()
	end
	ns.Distributor.onStateChange = function()
		UI:SyncDistributeButton()
	end
	ns.Distributor:Start(jobs)
end

--[[
	By the uid it was mailed under: two copies of one green share a name and a link, so matching
	on anything less removes whichever the loop reached first.
]]
function UI:Delivered(job)
	local item, index = MatchList:FindByKey(job.uid or "")
	if item then
		if item.recipient then
			MatchList:AssignedTo()[item.recipient.name] = nil
		end
		table.remove(MatchList:Items(), index)
	end
	self:Refresh()
end

--[[
	ONLY WHEN THE NAME ITSELF IS THE PROBLEM. A plain MAIL_FAILED can be a full mailbox or a bad
	moment on the server, and the pairing may have been set by hand: discarding that choice because
	one send bounced is a second failure. The item stays on the list either way.
]]
function UI:ReleaseRecipient(job)
	local item = MatchList:FindByKey(job.uid or "")
	if item and item.recipient and not ns.Fairness:IsReachable(item.recipient.name) then
		-- Still ticked and back to auto-assignment: the player never unticked it.
		MatchList:AssignedTo()[item.recipient.name] = nil
		item.recipient, item.send, item.pinned = nil, true, false
	end
	self:Refresh()
end

--[[
	Deliberately does not re-read the bags: the client is still emptying the slots, so a scan here
	could only put delivered items back. BAG_UPDATE marks the scan stale and the next mailbox picks
	them up. Re-assigning is worth it: every recipient just went on cooldown.
]]
function UI:AfterDelivery()
	if not self.frame then
		return
	end
	self:Assign()
end

--------------------------------------------------------------------------------
-- Opening and closing
--------------------------------------------------------------------------------

--[[
	Only the player opens the window, from the tab on the mailbox's edge or its menu. A mailbox
	opening never does (Features/UI-Mailbox-Tab.lua).

	It does not scan: every caller reads the bags first.
]]
function UI:Open()
	self:BuildFrame()
	--[[
		Just past the tab, on whichever mailbox window it sits on: Blizzard's, or TSM's in its
		place, the same placement as PlaceAtFirst (Features/UI-Window.lua). Not once the player has
		dragged the window: it opens where they left it.
	]]
	local host = self:MailboxTabHost()
	if host and not ns.db.profile.windowPos.point then
		self.frame:ClearAllPoints()
		self.frame:SetPoint("TOPLEFT", host, "TOPRIGHT", self.MAILBOX_TAB_SIZE + 32, 0)
	end
	self.frame:Show()

	--[[
		Not matched on open: closing let the automatic names go (UI:OnClosed), and they come back
		only on Find Recipients, matched from everyone found this session plus whoever that press
		finds. The status line asks for the press. Hand picks are pinned and show as they were.

		The guild and your alts are still read in, since they cost no press: the dropdown offers
		them for a hand pick, and UI:Assign leaves them unpaired until the press.
	]]
	PullGuild()
	PullAlts()
	self:Refresh()
	self:SyncMailboxTab()
end

--[[
	Closing is manual: the X, Escape, or a second click on the mailbox tab. Nothing else hides this
	window.

	Every route lands in UI:OnClosed rather than here, because Escape reaches the frame through
	UISpecialFrames and never touches this function -- see the registration in
	Features/UI-Window.lua. This is left as the name every caller already knows.
]]
function UI:Close()
	Picker:Close()
	if not self.frame then
		return
	end
	self.frame:Hide()
	-- Called here as well as from OnHide, for the window that was closed without ever being shown.
	self:OnClosed()
end

--[[
	Everything that has to stop when the window goes away, wherever the close came from. Every line
	is idempotent, which is what lets both paths call it: Escape arrives through OnHide, the X and
	the mailbox tab through UI:Close, and either of those runs both.
]]
function UI:OnClosed()
	if not self.frame then
		return
	end
	Picker:Close()
	ns.Distributor:Stop()
	ns.Who:Clear() -- a half-finished query plan is stale
	--[[
		The automatic names go too, and nothing is matched again until the next Find Recipients;
		the roster behind them is kept for the session, and so is every hand pick.
	]]
	MatchList:ReleaseAutomatic()
	matching = false
	searched = false
	self:SyncFindButton()
	self:SyncMailboxTab()
end

--[[
	NEVER HOOK MailFrame's OnHide TO CLOSE THIS WINDOW. TSM and other mail replacements hide
	MailFrame and show their own, killing this window the instant it opens -- and any UIPanel
	the client raises can swap MailFrame out from under it (the Who panel would, which is why
	Features/Recipients-Who.lua deafens it for the life of a query).

	So it never auto-closes. Match-List holds items, roster and pairings at file scope, so matches
	survive walking away.

	A mailbox opening only puts the tab up. A window left open from before is redrawn, so its
	Distribute button and status line read the mailbox now in reach. Not mid-run: the sender's own
	MailFrame:Show reports the mailbox again, and the run owns the window until it ends.
]]
local function MailboxOpened()
	ns.mailboxOpen = true
	if UI.frame and UI.frame:IsShown() and not ns.Distributor.busy then
		UI:Refresh()
	end
	UI:SyncMailboxTabSoon()
end

--[[
	The window outlives the mailbox, so the tab follows the mailbox, not the window.

	Deferred a frame rather than read inline: the mailbox closing and the interaction manager
	reporting it ended are not guaranteed to land in that order, and UI:SyncDistributeButton asks the
	manager. Reading it too early answers for the mailbox that is still closing and leaves the
	button live -- the exact state this exists to clear.
]]
local function RecheckDistribute()
	C_Timer.After(0, function()
		--[[
			A run cannot survive the mailbox closing: nothing else clears Distributor.busy before
			its full RESULT_TIMEOUT. Asked of the interaction manager, never of MailFrame, which
			hides spuriously under TSM and while the Who panel is up -- killing a live run on one of
			those is worse than the hang.
		]]
		if not ns.AtMailbox() and (ns.Distributor.busy or ns.Distributor.queue[1]) then
			ns.Distributor:Stop()
			ns:PrintMessage(L["MAIL_MAILBOX_CLOSED"])
		end
		-- Gone from the mailbox, whether or not MAIL_CLOSED said so: a send still awaiting its result is not one the next visit waits on.
		if not ns.AtMailbox() then
			ns.Distributor._awaiting = nil
		end
		if UI.frame and UI.frame:IsShown() then
			UI:SyncDistributeButton()
		end
		UI:SyncMailboxTab()
	end)
end

local function MailboxClosed()
	ns.mailboxOpen = false
	RecheckDistribute()
end

local function OnPlayerLogin()
	if MailFrame then
		MailFrame:HookScript("OnShow", MailboxOpened)
		--[[
			A prompt to re-check, NOT a claim the mailbox closed, and deliberately not
			MailboxClosed: this frame hides spuriously, and flipping ns.mailboxOpen on that would
			lie to the Distributor.

			Here because MAIL_CLOSED does not fire on every way out -- Escape and another add-on
			closing the frame both skip it, and on Era the interaction-manager events are not
			registered. A spurious hide costs one re-check that changes nothing.
		]]
		MailFrame:HookScript("OnHide", RecheckDistribute)
		-- For the Mailbox diagnostics report: no MailFrame at login means no hooks all session.
		UI.mailFrameHooked = true
	end
end
ns.On("PLAYER_LOGIN", OnPlayerLogin)

local function OnMailShow()
	MailboxOpened()
end
ns.On("MAIL_SHOW", OnMailShow)

local function OnMailClosed()
	MailboxClosed()
end
ns.On("MAIL_CLOSED", OnMailClosed)

--[[
	A gift nobody opened comes back to the inbox after 30 days with no word of why. One chat line
	names what came back and from whom, once a session per gift; once the item is taken out of
	the inbox it is in the bags and offered again like any other. Reads the inbox headers only:
	opening a mail's body would mark it read, and nothing is ever taken out of the inbox.
]]
local returnedSaid = {}

local function OnMailInboxUpdate()
	if not ns.AtMailbox() then
		return
	end
	for index = 1, (GetInboxNumItems()) do
		local _, _, sender, subject, _, _, _, hasItem, _, wasReturned = GetInboxHeaderInfo(index)
		if wasReturned and hasItem and sender and subject then
			-- Read before the subject is judged: the player's subject may name the item.
			local link = GetInboxItemLink(index, 1)
			local key = sender .. "\0" .. tostring(link)
			if link and not returnedSaid[key] and ns.Distributor:IsGiftSubject(subject, sender, link) then
				returnedSaid[key] = true
				ns:PrintMessage(L["MAIL_RETURNED"]:format(link, Ambiguate(sender, "short")))
			end
		end
	end
end
ns.On("MAIL_INBOX_UPDATE", OnMailInboxUpdate)

if ns.EXPANSION >= 2 or ns.FLAVOR == "Camelot" then
	-- TBC and later, and Forever's Retail client: the interaction manager reports the mailbox as well.
	local MAILBOX_INTERACTION = Enum.PlayerInteractionType.MailInfo
	local function OnPlayerInteractionManagerFrameShow(t)
		if t == MAILBOX_INTERACTION then
			MailboxOpened()
		end
	end
	ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", OnPlayerInteractionManagerFrameShow)
	local function OnPlayerInteractionManagerFrameHide(t)
		if t == MAILBOX_INTERACTION then
			MailboxClosed()
		end
	end
	ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", OnPlayerInteractionManagerFrameHide)
end
