--!strict
-- The tutorial stage of night 1. Server-only source of truth for it.
--
-- Every player gets one PERSONAL guest (see Guest.luau) asking for the same
-- request. The stage ends in exactly one of three ways, whichever comes first:
--   1. every player has served their personal guest
--   2. more than half the players voted to skip
--   3. the time limit ran out (so one idle player cannot hold up the team)
-- All three go through finish(), so the clean-up is written once.
--
-- Each player is sent their own TutorialState (Shared/Types): the step they
-- are on differs per player. The client only draws it and sends skip votes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Requests = require(ReplicatedStorage.Shared.Requests)
local Types = require(ReplicatedStorage.Shared.Types)
local Carry = require(script.Parent.Carry)
local GuestManager = require(script.Parent.GuestManager)

type TutorialState = Types.TutorialState

local Tutorial = {}

-- Created by Main.server.luau before any module is required
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local stateRemote = remotes:WaitForChild("Tutorial") :: RemoteEvent -- server -> one client
local voteRemote = remotes:WaitForChild("TutorialVote") :: RemoteEvent -- client -> server

type Entry = {
	guest: any, -- the player's personal Guest
	served: boolean, -- served by the player, or released when the stage ended
}

local active = false
local request: Requests.Request? = nil
local entries: { [Player]: Entry } = {} -- the players taking part
local votes: { [Player]: boolean } = {}
local endsAt: number? = nil -- server time of the cut-off; nil until the guests are ready
local onEnd: (() -> ())? = nil
-- Bumped whenever a stage starts or ends, so an old time-limit timer can tell
-- that it belongs to a stage that is already over.
local generation = 0

local function playerCount(): number
	local count = 0
	for _ in entries do
		count += 1
	end
	return count
end

local function voteCount(): number
	local count = 0
	for _ in votes do
		count += 1
	end
	return count
end

-- "More than half": 1 of 1, 2 of 2, 2 of 3, 3 of 4, 3 of 5
local function votesNeeded(): number
	return playerCount() // 2 + 1
end

-- Which step a player is on. A step counts as done from what is true in the
-- world, not from a separate checklist: the last step is done when the guest
-- is served, and the steps before it are done once the player carries what
-- the guest wants. (A request with more than two steps will need more here.)
local function stepOf(player: Player): number
	local entry = entries[player]
	local steps = if request then #request.steps else 0
	if not entry or entry.served then
		return steps + 1
	end
	if request and Carry.get(player) == request.wants then
		return steps
	end
	return 1
end

local function stateFor(player: Player): TutorialState
	local entry = entries[player]
	local steps = if request then request.steps else {}
	local playersDone = 0
	for _, other in entries do
		if other.served then
			playersDone += 1
		end
	end
	local guest = if entry then entry.guest else nil
	local guestAlive = guest ~= nil and guest.alive
	return {
		active = active,
		takingPart = entry ~= nil,
		requestName = if request then request.name else "",
		steps = steps,
		myStep = stepOf(player),
		playersDone = playersDone,
		players = playerCount(),
		votes = voteCount(),
		votesNeeded = votesNeeded(),
		myVote = votes[player] == true,
		endsAt = endsAt,
		guest = if guestAlive then guest.model else nil,
		guestPosition = if guestAlive then guest.root.Position else nil,
		-- Counted once the guest has arrived and is ready (endsAt is set then),
		-- so the HUD's guests label stays hidden while it is still walking in
		personalTotal = if entry and endsAt ~= nil then 1 else 0,
		personalServed = if entry and entry.served then 1 else 0,
	}
end

local function broadcast()
	for _, player in Players:GetPlayers() do
		stateRemote:FireClient(player, stateFor(player))
	end
end

-- The single exit. Runs at most once per stage.
local function finish(reason: string)
	if not active then
		return
	end
	active = false
	generation += 1
	for _, entry in entries do
		if not entry.served then
			entry.guest:release() -- leaves as if served
			entry.served = true
		end
	end
	print(("[Tutorial] stage over: %s"):format(reason))
	broadcast()
	local callback = onEnd
	onEnd = nil
	if callback then
		callback()
	end
end

-- After anything changes: has one of the endings been reached?
local function check()
	if not active then
		return
	end
	local everyoneServed = true
	for _, entry in entries do
		if not entry.served then
			everyoneServed = false
		end
	end
	if playerCount() == 0 then
		finish("nobody left")
	elseif everyoneServed then
		finish("everyone served their guest")
	elseif voteCount() >= votesNeeded() then
		finish("skip vote passed")
	else
		broadcast()
	end
end

-- Start the stage for these players. `whenOver` runs once, however it ends.
function Tutorial.start(players: { Player }, whenOver: () -> ())
	generation += 1
	local myGeneration = generation
	active = true
	entries = {}
	votes = {}
	endsAt = nil
	onEnd = whenOver
	request = Requests.availableOn(1)[1] -- night 1 has only the simplest request

	-- One spawn point for all of them, so they walk in and arrive together
	local spawnPoint = GuestManager.pickSpawn()
	for _, player in players do
		local guest = GuestManager.spawnPersonal(player, spawnPoint, request, {
			onReady = function()
				-- The clock starts when the first guest is ready to be served, not
				-- at the start of the night: the walk in should not use up the time.
				if active and endsAt == nil then
					local limit = Config.scaled(Config.TUTORIAL_TIME_LIMIT_SECONDS)
					endsAt = workspace:GetServerTimeNow() + limit
					task.delay(limit, function()
						if generation == myGeneration then
							finish("time limit")
						end
					end)
				end
				broadcast()
			end,
			onServed = function()
				local entry = entries[player]
				if entry then
					entry.served = true
				end
				check()
			end,
		})
		entries[player] = { guest = guest, served = false }
	end
	print(("[Tutorial] stage started for %d player(s), teaching %s"):format(playerCount(), request.name))
	broadcast()
end

-- The night ended with the stage still going: stop without the shared guests.
-- Unserved personal guests are sent home by GuestManager.endNight (excused).
function Tutorial.stop()
	if not active then
		return
	end
	active = false
	generation += 1
	onEnd = nil
	print("[Tutorial] stage cut off by the end of the night")
	broadcast()
end

-- A night with no tutorial: forget the last one so HUD counts start clean
function Tutorial.reset()
	active = false
	generation += 1
	onEnd = nil
	entries = {}
	votes = {}
	endsAt = nil
	broadcast()
end

function Tutorial.isActive(): boolean
	return active
end

-- A vote arrived from a client. Never trust it: check everything here.
-- No arguments are read from the client at all; who sent it is the only input.
voteRemote.OnServerEvent:Connect(function(player: Player)
	if not active or not entries[player] or votes[player] then
		return
	end
	votes[player] = true
	print(("[Tutorial] %s voted to skip (%d/%d)"):format(player.Name, voteCount(), votesNeeded()))
	check()
end)

-- Carrying something changes which step a player is on
Carry.Changed:Connect(function()
	if active then
		broadcast()
	end
end)

-- A leaving player takes their guest and their vote with them. The count
-- needed to skip is worked out again from the players who remain.
Players.PlayerRemoving:Connect(function(player)
	local entry = entries[player]
	if not entry then
		return
	end
	entries[player] = nil
	votes[player] = nil
	entry.guest:destroy()
	check()
end)

-- Someone who joins mid-night gets the current picture (they are not taking part)
Players.PlayerAdded:Connect(function(player)
	stateRemote:FireClient(player, stateFor(player))
end)

return Tutorial
