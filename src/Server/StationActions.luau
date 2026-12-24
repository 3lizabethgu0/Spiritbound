--!strict
-- The room buttons in Workspace.Stations (towel shelves, tubs, stove, ...).
-- Each is a part with a "Thing" attribute and a ProximityPrompt somewhere
-- inside it. What a button does comes from Requests.stationAction(Thing);
-- a button with no row there is left exactly as the map made it.
--
-- Not the same as Stations.luau, which is the check-in spots where guests wait.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Requests = require(ReplicatedStorage.Shared.Requests)
local Carry = require(script.Parent.Carry)
local Notice = require(script.Parent.Notice)

local StationActions = {}

local FOLDER_NAME = "Stations"

-- Thing -> its prompts, for buttons that are switched on and off at runtime
local promptsByThing: { [string]: { ProximityPrompt } } = {}

-- A player finished holding E here. Check everything on the server, then act.
local function use(player: Player, action: Requests.StationAction)
	local carrying = Carry.get(player)

	if action.needs and carrying ~= action.needs then
		Notice.send(player, ("You need %s for this."):format(Requests.itemName(action.needs)))
		return
	end
	-- Hands must be free for what this gives, unless the needed item is used up here
	if action.gives and carrying and carrying ~= action.needs then
		Notice.send(player, ("Your hands are full: you are carrying %s."):format(Requests.itemName(carrying)))
		return
	end

	if action.needs then
		Carry.take(player, action.needs)
	end
	if action.gives then
		Carry.give(player, action.gives)
		print(("[Stations] %s took %s"):format(player.Name, action.gives))
	end
end

local function register(part: Instance): boolean
	local thing = part:GetAttribute("Thing")
	if typeof(thing) ~= "string" then
		return false
	end
	local action = Requests.stationAction(thing)
	if not action then
		return false
	end
	local prompt = part:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not prompt then
		warn(("[Stations] %s has no ProximityPrompt"):format(part:GetFullName()))
		return false
	end
	prompt.ActionText = action.actionText
	prompt.HoldDuration = action.holdSeconds
	prompt.Triggered:Connect(function(player: Player)
		use(player, action)
	end)
	return true
end

-- Show or hide the Hold E prompt on every button with this Thing.
-- Something that makes a hidden button useful calls this with true: for
-- example the lantern incident, when the lanterns blow out.
function StationActions.setEnabled(thing: string, enabled: boolean)
	for _, prompt in promptsByThing[thing] or {} do
		prompt.Enabled = enabled
	end
end

function StationActions.init()
	local folder = workspace:FindFirstChild(FOLDER_NAME)
	if not folder then
		warn("[Stations] no Workspace.Stations folder; the room buttons do nothing")
		return
	end
	local count = 0
	for _, part in folder:GetChildren() do
		if register(part) then
			count += 1
		end
	end
	print(("[Stations] %d room button(s) have an action"):format(count))

	-- Remember every button's prompt by Thing, and hide every button that has
	-- no action yet (repair bench, tubs, lanterns...). A button only shows its
	-- Hold E prompt once a row for it exists in Requests' station actions, so a
	-- task appears in the world when it is introduced, not before.
	-- This happens while the game runs; the saved map is not changed.
	local hidden = 0
	for _, part in folder:GetChildren() do
		local thing = part:GetAttribute("Thing")
		local prompt = part:FindFirstChildWhichIsA("ProximityPrompt", true)
		if typeof(thing) == "string" and prompt then
			promptsByThing[thing] = promptsByThing[thing] or {}
			table.insert(promptsByThing[thing], prompt)
			if not Requests.stationAction(thing) then
				prompt.Enabled = false
				hidden += 1
			end
		end
	end
	print(("[Stations] %d room button(s) hidden until their task is introduced"):format(hidden))
end

return StationActions
