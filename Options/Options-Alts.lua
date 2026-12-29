local _, ns = ...
local L = ns.L

local Kit = ns.OptionsKit

local function Help(text)
	return Kit.Color("HELP", text)
end

--------------------------------------------------------------------------------
-- My Alts Panel
--------------------------------------------------------------------------------

--[[
	Your own characters, nested under Recipients. childGroups = "tree" splits the panel in two,
	Magic Eraser's list layout: every character down the left, the one picked on the right with a
	tick to include it, the lowest and highest gear levels it is mailed, the specs it is mailed
	gear for, and a Delete. The choices live on the saved entries themselves
	(ns.db.global.characters), account-wide, because alts are.

	The Send to Alts switch sits above the tree: a tree group draws its own non-group args once,
	full width, between the title and the tree.

	REGISTERED AS A BUILDER FUNCTION, so the rows are read again each time the panel is drawn: a
	character logging in adds a row without a reload.
]]

local SPEC_WIDTH = 0.8

-- The words for each stop, counted from the alt's own level so they read the same whatever it is.
local function BelowValues()
	local out = {}
	for _, below in ipairs(ns.ALT_LEVELS_BELOW_ORDER) do
		out[below] = (below == 0) and L["OPTIONS_ALT_LEVEL_THEIRS"] or L["OPTIONS_ALT_LEVEL_BELOW"]:format(below)
	end
	return out
end

local function AboveValues()
	local out = {}
	for _, above in ipairs(ns.ALT_LEVELS_ABOVE_ORDER) do
		out[above] = (above == "ANY") and L["OPTIONS_ALT_LEVEL_ANY"] or L["OPTIONS_ALT_LEVEL_ABOVE"]:format(above)
	end
	return out
end

-- The two dropdowns turned into real levels for this alt, so the player sees what they set.
local function LevelSummary(alt)
	local low, high = ns.Alts:LevelRange(alt)
	if high == math.huge then
		return Help(L["OPTIONS_ALT_LEVELS_FROM"]:format(low))
	end
	return Help(L["OPTIONS_ALT_LEVELS_RANGE"]:format(low, high))
end

-- A change to who is offered what re-reads the bags, and redraws this panel.
local function Changed()
	ns.RefreshMailWindow()
	ns.RefreshSettings()
end

local AltsOff = ns.OptionsProfileOff("sendToAlts")

--[[
	A "First Last" name, as WoW Forever gives, is unique across the region and never wears a realm:
	Forever's realm is an internal code ("CAMWOWUS1Realm1PvE") nobody would recognize.
]]
local function HasSurname(alt)
	return (alt.name or ""):find(" ", 1, true) ~= nil
end

-- The left column: the character as Magic Eraser lists one, "Name - Realm" in its class color, or "First Last" alone.
local function TreeLabel(alt)
	if HasSurname(alt) then
		return ns.ColorName(alt.name, alt.class)
	end
	return ns.ColorName((alt.name or "?") .. " - " .. (alt.realm or "?"), alt.class)
end

-- The right column's title: icon, name, level, and where it is when that is not here.
local function PaneTitle(alt)
	local label = ns.OptionsClassIcon(alt.class)
		.. ns.ColorName(alt.name or "?", alt.class)
		.. " "
		.. Help("(" .. (alt.level or "?") .. ")")
	if alt.realm ~= ns.PlayerRealm() and not HasSurname(alt) then
		label = label .. " " .. Help(alt.realm or "")
	end
	return label
end

local function AltsOffLine()
	if AltsOff() then
		return L["OPTIONS_ALTS_OFF"]
	end
end

-- The pane is narrower than a panel, so the gear level rows use their own label and control widths.
local function LevelRow(order, hidden, caption, control)
	control.name = ""
	control.width = Kit.TREE_CONTROL_WIDTH
	return Kit.Row(order, hidden, { Kit.Label(caption, nil, Kit.TREE_LABEL_WIDTH, control.desc), control })
end

local function AltPane(key, alt)
	local function Off()
		return not ns.Alts:Included(alt)
	end
	local args = {
		altsOff = Kit.StatusLine(AltsOffLine, 0),
		title = { type = "description", name = PaneTitle(alt), fontSize = "large", order = 1 },
		spacerTitle = Kit.Spacer(2),
		include = {
			type = "toggle",
			name = L["OPTIONS_ALT_INCLUDE"],
			desc = L["OPTIONS_ALT_INCLUDE_DESCRIPTION"],
			width = "full",
			order = 3,
			get = function()
				return ns.Alts:Included(alt)
			end,
			set = function(_, value)
				-- Stored only off the default, so a character reaching the level cap unticks itself.
				if value == ns.Alts:IncludedByDefault(alt) then
					alt.include = nil
				else
					alt.include = value
				end
				Changed()
			end,
		},
		--[[
			Gear Levels: the lowest and highest gear this alt is mailed, each a label beside its
			dropdown, a spacer under the heading, between the rows and before the line turning both
			into real levels. Stored only off the default. These and the specs below are hidden, with
			their values kept, while the character is unticked: nothing here applies to it then.
		]]
		spacerLevels = Kit.Spacer(4, Off),
		levelsLabel = Kit.Header(L["OPTIONS_ALT_LEVELS"], 5, Off),
		spacerLevelsHeader = Kit.Spacer(6, Off),
		levelsBelow = LevelRow(7, Off, L["OPTIONS_ALT_LEVEL_LOWEST"], {
			type = "select",
			desc = L["OPTIONS_ALT_LEVEL_LOWEST_DESCRIPTION"],
			values = BelowValues,
			sorting = ns.ALT_LEVELS_BELOW_ORDER,
			get = function()
				return ns.Alts:LevelsBelow(alt)
			end,
			set = function(_, value)
				alt.levelsBelow = (value ~= ns.ALT_LEVELS_BELOW_ORDER[1]) and value or nil
				Changed()
			end,
		}),
		spacerLevelsBetween = Kit.Spacer(8, Off),
		levelsAbove = LevelRow(10, Off, L["OPTIONS_ALT_LEVEL_HIGHEST"], {
			type = "select",
			desc = L["OPTIONS_ALT_LEVEL_HIGHEST_DESCRIPTION"],
			values = AboveValues,
			sorting = ns.ALT_LEVELS_ABOVE_ORDER,
			get = function()
				return ns.Alts:LevelsAbove(alt)
			end,
			set = function(_, value)
				alt.levelsAbove = (value ~= "ANY") and value or nil
				Changed()
			end,
		}),
		spacerLevelsSummary = Kit.Spacer(11, Off),
		levelsSummary = {
			type = "description",
			name = function()
				return LevelSummary(alt)
			end,
			fontSize = "medium",
			order = 12,
			hidden = Off,
		},
		spacerSpecs = Kit.Spacer(13, Off),
		specsLabel = Kit.Header(L["OPTIONS_ALT_SPECS"], 14, Off),
		spacerSpecsHeader = Kit.Spacer(15, Off),
	}
	for index, spec in ipairs(ns.Data.SPECS[alt.class] or {}) do
		args["spec" .. index] = {
			type = "toggle",
			name = ns.SpecName(alt.class, index, spec),
			desc = L["OPTIONS_ALT_SPEC_TICK_DESCRIPTION"],
			width = SPEC_WIDTH,
			order = 20 + index,
			hidden = Off,
			get = function()
				return ns.Alts:SpecsFor(alt)[spec.key] == true
			end,
			set = function(_, value)
				-- The first change writes the whole set down, so the others keep what they showed.
				local specs = ns.Alts:SpecsFor(alt)
				specs[spec.key] = value or nil
				alt.specs = specs
				Changed()
			end,
		}
	end
	args.spacerDelete = Kit.Spacer(50)
	args.delete = {
		type = "execute",
		name = L["OPTIONS_DELETE"],
		desc = L["OPTIONS_ALT_DELETE_DESCRIPTION"],
		order = 51,
		confirm = true,
		confirmText = L["OPTIONS_ALT_DELETE_CONFIRM"]:format(alt.name or "?"),
		func = function()
			ns.db.global.characters[key] = nil
			Changed()
		end,
	}
	Kit.HideAllExcept(args, AltsOff, { "altsOff" })
	return args
end

local function SortedAlts()
	local out = {}
	for key, alt in pairs(ns.db.global.characters) do
		out[#out + 1] = { key = key, alt = alt }
	end
	table.sort(out, function(a, b)
		if (a.alt.name or "") ~= (b.alt.name or "") then
			return (a.alt.name or "") < (b.alt.name or "")
		end
		return (a.alt.realm or "") < (b.alt.realm or "")
	end)
	return out
end

--------------------------------------------------------------------------------
-- The Panel
--------------------------------------------------------------------------------

function ns.BuildAltsOptions()
	local args = {
		intro = Kit.Desc(L["OPTIONS_ALTS_INTRO"], 1),
		spacerIntro = Kit.Spacer(2),
		toggleSendToAlts = {
			type = "toggle",
			name = L["OPTIONS_SEND_TO_ALTS"],
			desc = L["OPTIONS_SEND_TO_ALTS_DESCRIPTION"],
			width = "full",
			order = 3,
			get = Kit.Get("profile", "sendToAlts"),
			set = Kit.Set("profile", "sendToAlts", ns.RefreshMailWindow),
		},
		spacerTree = Kit.Spacer(4),
	}
	local panel = {
		type = "group",
		name = Kit.SubPanelTitle(L["TAB_RECIPIENTS"], L["TAB_ALTS"]),
		childGroups = "tree",
		args = args,
	}
	if not ns.db then
		return panel
	end

	local alts = SortedAlts()
	if #alts == 0 then
		args.altsEmpty = Kit.Desc(L["OPTIONS_ALTS_EMPTY"], 5)
	end
	--[[
		Keyed by the character's saved key, not its position: the tree remembers the selected node
		by its arg key, so a key that moved when a character appeared would reselect another one.
		Kit.PrepareTree's home returns this key.
	]]
	for index, row in ipairs(alts) do
		args[row.key] = {
			type = "group",
			name = TreeLabel(row.alt),
			order = 20 + index,
			args = AltPane(row.key, row.alt),
		}
	end
	return panel
end
