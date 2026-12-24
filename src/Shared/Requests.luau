--!strict
-- What guests can ask for, and what the station buttons do, written as DATA.
-- The code in Server/Orders and Server/StationActions reads these tables; it
-- never mentions "towels" itself. Adding a request means adding rows here.
--
-- Item ids ("Towels") match the Tool names in ServerStorage.Item_Tools.CarryItems.
-- Station keys ("TowelShelf") match the "Thing" attribute on the parts in
-- Workspace.Stations, so both towel shelves share one row.

-- One instruction in a request. `station` is the "Thing" to go to;
-- leave it out when the step happens at the guest.
export type Step = {
	text: string,
	station: string?,
}

export type Request = {
	id: string,
	name: string, -- shown to players
	firstNight: number, -- earliest night a guest can ask for this
	wants: string, -- item id the guest must be handed to be served
	deliverText: string, -- the Hold E text at the guest
	steps: { Step }, -- instructions in order (the tutorial shows these)
}

export type StationAction = {
	actionText: string, -- the Hold E text at the station
	holdSeconds: number,
	needs: string?, -- item id the player must be carrying (it is used up)
	gives: string?, -- item id the player walks away with
}

local Requests = {}

-- How an item id reads inside a sentence
local ITEM_NAMES: { [string]: string } = {
	Towels = "towels",
}

local LIST: { Request } = {
	{
		id = "FreshTowels",
		name = "Fresh Towels",
		firstNight = 1,
		wants = "Towels",
		deliverText = "Give towels",
		steps = {
			{ text = "Take towels from a towel shelf", station = "TowelShelf" },
			{ text = "Bring the towels to the guest" },
		},
	},
}

local STATION_ACTIONS: { [string]: StationAction } = {
	TowelShelf = { actionText = "Take towels", holdSeconds = 1, gives = "Towels" },
}

-- Buttons whose Hold E prompt stays hidden until something makes them useful.
-- The lanterns only need fixing once the "lanterns blow out" incident exists.
local HIDDEN_UNTIL_NEEDED: { string } = { "Lantern1", "Lantern2" }

function Requests.hiddenStations(): { string }
	return HIDDEN_UNTIL_NEEDED
end

-- Every request a guest may ask for on this night. Requests unlock as the
-- nights go up: night 1 only has the simplest one.
function Requests.availableOn(night: number): { Request }
	local available = {}
	for _, request in LIST do
		if request.firstNight <= night then
			table.insert(available, request)
		end
	end
	return available
end

-- The action for a station "Thing", or nil if that button does nothing yet
function Requests.stationAction(thing: string): StationAction?
	return STATION_ACTIONS[thing]
end

function Requests.itemName(item: string): string
	return ITEM_NAMES[item] or item
end

return Requests
