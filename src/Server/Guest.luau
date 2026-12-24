--!strict
-- One guest, written as a class (a table plus a metatable, the Luau idiom for OOP).
-- Each guest runs its own coroutine through a small state machine:
--   Arriving -> Waiting -> (Served | Angry) -> Gone
-- While Waiting, the guest holds an order (see Orders.luau).
-- Served: a player handed over what the order wants, in time.
-- Angry:  patience ran out, or dawn came first.

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Collisions = require(script.Parent.Collisions)
local Economy = require(script.Parent.Economy)
local Orders = require(script.Parent.Orders)
local Stations = require(script.Parent.Stations)

export type GuestState = "Arriving" | "Waiting" | "Served" | "Angry" | "Gone"

export type Callbacks = {
	onServed: (guest: any, player: Player) -> (),
	onAngry: (guest: any) -> (), -- left unserved: patience ran out or dawn came
	onFinished: (guest: any) -> (),
}

local Guest = {}
Guest.__index = Guest

local NAMES = { "Hanako", "Kuro", "Mizu", "Sora", "Botan", "Tsuki", "Ren", "Yuki", "Kaede", "Haru" }

local COLOR_WAITING = Color3.fromRGB(120, 220, 140)
local COLOR_ANGRY = Color3.fromRGB(255, 96, 96)
local COLOR_SERVED = Color3.fromRGB(255, 221, 120)

local function buildRig(name: string): Model
	-- A plain grey R15 rig with no appearance. Real guest models replace this later.
	local description = Instance.new("HumanoidDescription")
	local grey = Color3.fromRGB(150, 160, 175)
	description.HeadColor = grey
	description.TorsoColor = grey
	description.LeftArmColor = grey
	description.RightArmColor = grey
	description.LeftLegColor = grey
	description.RightLegColor = grey
	local model = Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	model.Name = name
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.DisplayName = name
	humanoid.WalkSpeed = Config.GUEST_WALK_SPEED
	humanoid.NameDisplayDistance = 0 -- we draw our own tag
	humanoid.HealthDisplayDistance = 0
	Collisions.assign(model, Collisions.GUEST)
	return model
end

local function buildTag(model: Model, name: string): (TextLabel, Frame)
	local head = model:FindFirstChild("Head") :: BasePart
	local gui = Instance.new("BillboardGui")
	gui.Name = "GuestTag"
	gui.Size = UDim2.new(5, 0, 1.4, 0)
	gui.StudsOffset = Vector3.new(0, 2.2, 0)
	gui.AlwaysOnTop = true
	gui.Adornee = head

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 0.6, 0)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(240, 236, 228)
	label.TextStrokeTransparency = 0.5
	label.Text = name
	label.Parent = gui

	local back = Instance.new("Frame")
	back.Position = UDim2.new(0.1, 0, 0.7, 0)
	back.Size = UDim2.new(0.8, 0, 0.22, 0)
	back.BackgroundColor3 = Color3.fromRGB(20, 18, 22)
	back.BorderSizePixel = 0
	back.Parent = gui

	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(1, 0, 1, 0)
	bar.BackgroundColor3 = COLOR_WAITING
	bar.BorderSizePixel = 0
	bar.Parent = back

	gui.Parent = head
	return label, bar
end

function Guest.new(id: number, spawnPoint: Vector3, queuePoint: Vector3, parent: Instance, callbacks: Callbacks)
	local self = setmetatable({}, Guest)
	self.id = id
	self.name = NAMES[(id - 1) % #NAMES + 1]
	self.state = "Arriving" :: GuestState
	self.alive = true
	self.dismissed = false
	self.walking = false
	self.spawnPoint = spawnPoint
	self.queuePoint = queuePoint
	self.station = nil :: Stations.Station?
	self.servedBy = nil :: Player?
	self.order = nil :: Orders.Order?
	self.deadline = 0
	self.callbacks = callbacks

	self.model = buildRig(self.name)
	self.humanoid = self.model:FindFirstChildOfClass("Humanoid") :: Humanoid
	self.root = self.model:FindFirstChild("HumanoidRootPart") :: BasePart
	self.model:PivotTo(CFrame.new(spawnPoint))
	self.model.Parent = parent
	self.label, self.bar = buildTag(self.model, self.name)

	task.spawn(function()
		self:_run()
	end)
	return self
end

-- Walk along a computed path. Returns false if interrupted or stuck.
-- `abortIf` is checked between waypoints so a walk can be cancelled by a state change.
function Guest._walkTo(self: any, target: Vector3, timeout: number, abortIf: (() -> boolean)?): boolean
	local humanoid: Humanoid = self.humanoid
	local root: BasePart = self.root

	-- AgentCanJump = false: with jumps allowed the navmesh routes guests up onto the
	-- bridge railing from the riverbank, a hop a walking NPC cannot make, and they
	-- stall there. Without jumps every spawn reaches the lobby along the bridge deck.
	-- Costs: natural ground is expensive, so routes follow the stone paths (see Config).
	local path = PathfindingService:CreatePath({
		AgentRadius = 2,
		AgentHeight = 5,
		AgentCanJump = false,
		Costs = Config.guestPathCosts(),
	})
	local ok = false
	for attempt = 1, 2 do
		ok = pcall(function()
			path:ComputeAsync(root.Position, target)
		end)
		if ok and path.Status == Enum.PathStatus.Success then
			break
		end
		if attempt == 1 then
			task.wait(0.5) -- the navmesh may still be settling (e.g. right after a teleport)
		end
	end
	if not (ok and path.Status == Enum.PathStatus.Success) then
		-- No path (e.g. a wall with no door, or the target is in water). Stay put rather
		-- than walk straight at it: a straight line from the far bank is a swim across
		-- the river. Logged so the map can be fixed.
		warn(("[Guest] %s found no path to %s from %s (floor=%s, status=%s)"):format(
			self.name, tostring(target), tostring(root.Position), tostring(humanoid.FloorMaterial), tostring(path.Status)))
		return false
	end
	local waypoints = path:GetWaypoints()

	-- Allow at least `timeout`, or longer for a long route: a 400-stud walk with
	-- stairs and turns takes well over the 60 s the callers used to assume.
	local length = 0
	for i = 2, #waypoints do
		length += (waypoints[i].Position - waypoints[i - 1].Position).Magnitude
	end
	-- Not run through Config.scaled: the debug time scale speeds up waits, not walking.
	local expected = length / math.max(humanoid.WalkSpeed, 1)
	timeout = math.max(timeout, expected * Config.GUEST_WALK_TIMEOUT_FACTOR + Config.GUEST_WALK_TIMEOUT_MIN_SECONDS)

	local started = os.clock()
	for i = 2, #waypoints do -- waypoint 1 is where we already stand
		if not self.alive or (abortIf and abortIf()) then
			return false
		end
		local waypoint = waypoints[i]
		if waypoint.Action == Enum.PathWaypointAction.Jump then
			humanoid.Jump = true
		end
		humanoid:MoveTo(waypoint.Position)
		local reached = humanoid.MoveToFinished:Wait()
		if not reached or os.clock() - started > timeout then
			-- MoveTo gives up after 8 s if it cannot get to a waypoint (a ledge too tall,
			-- a prop in the way). Say where, so the map can be fixed.
			warn(("[Guest] %s stopped at waypoint %d/%d (%s) near %s: %s"):format(
				self.name, i, #waypoints, tostring(waypoint.Action), tostring(root.Position),
				if reached then "walk timed out" else "could not reach it"))
			return false
		end
	end
	return true
end

function Guest._setPatience(self: any, fraction: number)
	local f = math.clamp(fraction, 0, 1)
	self.bar.Size = UDim2.new(f, 0, 1, 0)
	self.bar.BackgroundColor3 = COLOR_WAITING:Lerp(COLOR_ANGRY, 1 - f)
end

function Guest._run(self: any)
	-- 1. Walk from the spawn point, through the real building, to the queue point in the lobby.
	--    Pathfinding finds the way in by itself; the doorway is just a gap in the walls.
	self:_walkTo(self.queuePoint, Config.scaled(60), function()
		return self.dismissed
	end)
	if not self.alive then
		return
	end

	-- 2. Wait. Patience starts now and keeps ticking while walking to a station.
	local patience = Config.scaled(Config.GUEST_PATIENCE_SECONDS)
	self.deadline = os.clock() + patience
	if self.dismissed then
		self.state = "Angry"
		self.callbacks.onAngry(self)
	else
		self.state = "Waiting"
		-- The order exists from now until the guest is served or gives up
		self.order = Orders.assign(self)
		self.label.Text = ("%s: %s"):format(self.name, self.order.request.name)
	end

	while self.alive and self.state == "Waiting" do
		if not self.station then
			local station = Stations.claim(self)
			if station then
				self.station = station
				-- Walk in a separate thread so this loop keeps the patience bar ticking.
				self.walking = true
				task.spawn(function()
					-- A walk can fail partway (see _walkTo). Try again from wherever we
					-- stopped rather than standing in a hallway with the prompt never lit.
					local arrived = false
					for attempt = 1, 3 do
						arrived = self:_walkTo(station.standSpot, Config.scaled(60), function()
							return self.state ~= "Waiting"
						end)
						if arrived or not self.alive or self.state ~= "Waiting" then
							break
						end
						task.wait(1)
					end
					if arrived and self.alive and self.state == "Waiting" then
						local request = self.order.request
						Stations.setReady(station, ("%s wants %s"):format(self.name, request.name), request.deliverText)
					elseif self.alive and self.state == "Waiting" then
						warn(("[Guest] %s never reached %s; waiting at %s with no prompt"):format(
							self.name, station.part.Name, tostring(self.root.Position)))
					end
					self.walking = false
				end)
			end
		end

		local remaining = self.deadline - os.clock()
		self:_setPatience(remaining / patience)
		if (self.dismissed or remaining <= 0) and self.state == "Waiting" then
			self.state = "Angry"
			print(("[Guest] %s left unserved"):format(self.name))
			self.callbacks.onAngry(self)
		end
		task.wait(0.25)
	end

	Orders.clear(self) -- served or not, the order is over

	-- Let any in-progress walk notice the state change and stop before we move again
	while self.walking do
		task.wait(0.1)
	end
	if self.station then
		Stations.release(self.station)
		self.station = nil
	end
	if not self.alive then
		return
	end

	-- 3. Leave the way they came
	if self.state == "Served" then
		self.label.TextColor3 = COLOR_SERVED
		self.bar.Size = UDim2.new(1, 0, 1, 0)
		self.bar.BackgroundColor3 = COLOR_SERVED
	else
		self.label.TextColor3 = COLOR_ANGRY
		self.bar.Size = UDim2.new(0, 0, 1, 0)
	end
	self:_walkTo(self.spawnPoint, Config.scaled(60))
	self:destroy()
end

-- Called from the station's ProximityPrompt on the server. Validates before paying:
-- the player must be carrying what this guest's order wants.
function Guest.serve(self: any, player: Player): boolean
	if self.state ~= "Waiting" or not self.station or self.dismissed then
		return false
	end
	if not Orders.tryDeliver(self, player) then
		return false
	end
	self.state = "Served"
	self.servedBy = player
	Economy.addCoins(player, Config.COINS_PER_SERVED_GUEST)
	print(("[Guest] %s served by %s (+%d coins)"):format(self.name, player.Name, Config.COINS_PER_SERVED_GUEST))
	self.callbacks.onServed(self, player)
	return true
end

-- Dawn came: anyone still here leaves unhappy.
function Guest.dismiss(self: any)
	self.dismissed = true
end

function Guest.destroy(self: any)
	if not self.alive then
		return
	end
	self.alive = false
	self.state = "Gone"
	Orders.clear(self)
	self.model:Destroy()
	self.callbacks.onFinished(self)
end

return Guest
