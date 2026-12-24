--!strict
-- Arrows on the floor leading from the player to where the current tutorial
-- step happens, plus a marker floating over the destination.
--
-- Everything here exists only on this player's device (the parts are created
-- by a client script, so Roblox does not copy them to anyone else). That is
-- what makes the arrows personal: two players on different steps each see
-- their own trail.
--
-- The trail follows a walkable route worked out by PathfindingService, so it
-- goes through doorways instead of pointing through walls.

local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Types = require(ReplicatedStorage.Shared.Types)

type TutorialState = Types.TutorialState

local TutorialArrows = {}

local COLOR = Color3.fromRGB(255, 221, 120)
local SPACING = 5 -- studs between arrows
local MAX_ARROWS = 30
local SCROLL_SPEED = 6 -- studs per second the arrows slide toward the target
local START_AHEAD = 3 -- the first arrow is this far in front of the player
local STOP_SHORT = 3 -- the last arrow stops this far before the target
local REPATH_SECONDS = 0.5 -- never ask for a new route more often than this
local OFF_ROUTE = 6 -- studs away from the route before asking for a new one

local localPlayer = Players.LocalPlayer

local folder = Instance.new("Folder")
folder.Name = "TutorialArrows"
folder.Parent = workspace

-- One arrow: two glowing bars that meet at a point, built facing -Z ("forward")
local function bar(from: Vector3, to: Vector3, parent: Instance)
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = COLOR
	part.Size = Vector3.new(0.35, 0.12, (to - from).Magnitude)
	part.CFrame = CFrame.lookAt((from + to) / 2, to)
	part.Parent = parent
end

local function makeArrow(): Model
	local model = Instance.new("Model")
	model.Name = "Arrow"
	local tip = Vector3.new(0, 0, -0.7)
	bar(Vector3.new(-0.9, 0, 0.5), tip, model)
	bar(Vector3.new(0.9, 0, 0.5), tip, model)
	model.WorldPivot = CFrame.new() -- so PivotTo places it by its own origin
	return model
end

-- Arrows are made once and reused: moving a part is far cheaper than
-- creating and destroying thirty of them every frame. ("Object pooling".)
local arrows: { Model } = {}
for i = 1, MAX_ARROWS do
	arrows[i] = makeArrow()
end

-- The marker over the destination. AlwaysOnTop draws it through walls.
local markerPart = Instance.new("Part")
markerPart.Name = "Marker"
markerPart.Anchored = true
markerPart.CanCollide = false
markerPart.CanQuery = false
markerPart.CanTouch = false
markerPart.Transparency = 1
markerPart.Size = Vector3.new(1, 1, 1)
local markerGui = Instance.new("BillboardGui")
markerGui.Size = UDim2.new(0, 160, 0, 70)
markerGui.AlwaysOnTop = true
markerGui.Parent = markerPart
local markerText = Instance.new("TextLabel")
markerText.BackgroundTransparency = 1
markerText.Size = UDim2.new(1, 0, 0.45, 0)
markerText.Font = Enum.Font.GothamBold
markerText.TextSize = 18
markerText.TextColor3 = COLOR
markerText.TextStrokeTransparency = 0.3
markerText.Parent = markerGui
local markerArrow = Instance.new("TextLabel")
markerArrow.BackgroundTransparency = 1
markerArrow.Position = UDim2.new(0, 0, 0.4, 0)
markerArrow.Size = UDim2.new(1, 0, 0.6, 0)
markerArrow.Font = Enum.Font.GothamBold
markerArrow.TextSize = 34
markerArrow.TextColor3 = COLOR
markerArrow.TextStrokeTransparency = 0.3
markerArrow.Text = "▼"
markerArrow.Parent = markerGui

-- What we are pointing at. nil means "show nothing".
local target: (() -> Vector3?)? = nil

-- The route currently drawn, as a list of points
local route: { Vector3 } = {}
local routeTarget: Vector3? = nil
local lastPathTime = 0
local computing = false

local function hideAll()
	for _, arrow in arrows do
		arrow.Parent = nil
	end
	markerPart.Parent = nil
end

local function rootPosition(): Vector3?
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

-- The nearest button in Workspace.Stations whose "Thing" matches
local function nearestStation(thing: string, from: Vector3): Vector3?
	local stations = workspace:FindFirstChild("Stations")
	if not stations then
		return nil
	end
	local best: Vector3? = nil
	local bestDistance = math.huge
	for _, part in stations:GetChildren() do
		if part:IsA("BasePart") and part:GetAttribute("Thing") == thing then
			local point = part:FindFirstChildWhichIsA("Attachment")
			local position = if point then point.WorldPosition else part.Position
			local distance = (position - from).Magnitude
			if distance < bestDistance then
				best, bestDistance = position, distance
			end
		end
	end
	return best
end

-- Ask for a walkable route. This can take a moment, so it runs in its own
-- thread and the drawing keeps using the old route until the new one arrives.
local function computeRoute(from: Vector3, to: Vector3)
	if computing then
		return
	end
	computing = true
	lastPathTime = os.clock()
	task.spawn(function()
		local path = PathfindingService:CreatePath({ AgentRadius = 2, AgentHeight = 5, AgentCanJump = true })
		local ok = pcall(function()
			path:ComputeAsync(from, to)
		end)
		local points: { Vector3 } = {}
		if ok and path.Status == Enum.PathStatus.Success then
			for _, waypoint in path:GetWaypoints() do
				table.insert(points, waypoint.Position)
			end
		end
		if #points < 2 then
			points = { from, to } -- no route found: fall back to a straight line
		end
		route = points
		routeTarget = to
		computing = false
	end)
end

-- Closest point on the route to `position`: how far along the route it is,
-- and how far away from the route the position is.
local function project(position: Vector3): (number, number)
	local bestAlong, bestAway = 0, math.huge
	local walked = 0
	for i = 1, #route - 1 do
		local a, b = route[i], route[i + 1]
		local segment = b - a
		local length = segment.Magnitude
		if length > 0.01 then
			local t = math.clamp((position - a):Dot(segment) / (length * length), 0, 1)
			local away = (position - (a + segment * t)).Magnitude
			if away < bestAway then
				bestAway = away
				bestAlong = walked + length * t
			end
			walked += length
		end
	end
	return bestAlong, bestAway
end

-- The point and direction at `distance` studs along the route
local function pointAt(distance: number): (Vector3?, Vector3?)
	local walked = 0
	for i = 1, #route - 1 do
		local a, b = route[i], route[i + 1]
		local length = (b - a).Magnitude
		if length > 0.01 then
			if distance <= walked + length then
				local direction = (b - a).Unit
				return a + direction * (distance - walked), direction
			end
			walked += length
		end
	end
	return nil, nil
end

local function routeLength(): number
	local total = 0
	for i = 1, #route - 1 do
		total += (route[i + 1] - route[i]).Magnitude
	end
	return total
end

local function draw()
	local getTarget = target
	local from = rootPosition()
	local to = if getTarget then getTarget() else nil
	if not from or not to then
		hideAll()
		return
	end

	-- Marker: bob gently over the destination
	local bob = math.sin(os.clock() * 3) * 0.4
	markerPart.Position = to + Vector3.new(0, 5 + bob, 0)
	markerPart.Parent = folder

	-- A new route is needed when there is none, the target moved, or the
	-- player wandered off the one we have
	local along, away = project(from)
	local stale = routeTarget == nil or (routeTarget - to).Magnitude > 3 or away > OFF_ROUTE
	if stale and os.clock() - lastPathTime >= REPATH_SECONDS then
		computeRoute(from, to)
	end
	if #route < 2 then
		for _, arrow in arrows do
			arrow.Parent = nil
		end
		return
	end

	-- Place the arrows along the route. Sliding the starting offset forward
	-- over time makes the whole trail appear to flow toward the target.
	local finish = routeLength() - STOP_SHORT
	local offset = (os.clock() * SCROLL_SPEED) % SPACING
	for i, arrow in arrows do
		local distance = along + START_AHEAD + offset + (i - 1) * SPACING
		local position, direction = pointAt(distance)
		if position and direction and distance <= finish then
			local flat = Vector3.new(direction.X, 0, direction.Z)
			if flat.Magnitude < 0.01 then
				flat = Vector3.new(0, 0, -1)
			end
			-- Waypoints sit a little above the floor; lower the arrow onto it
			local onFloor = position + Vector3.new(0, 0.15, 0)
			arrow:PivotTo(CFrame.lookAt(onFloor, onFloor + flat))
			arrow.Parent = folder
		else
			arrow.Parent = nil
		end
	end
end

RunService.RenderStepped:Connect(draw)

-- Called with every TutorialState from the server: work out where this
-- player's current step happens.
function TutorialArrows.setState(state: TutorialState)
	local step = state.steps[state.myStep]
	-- endsAt is nil until the guest is ready to be served: no arrows before that
	if not state.active or not state.takingPart or not step or state.endsAt == nil then
		target = nil
		route = {}
		routeTarget = nil
		return
	end

	local station = step.station
	if station then
		markerText.Text = step.text
		target = function(): Vector3?
			local from = rootPosition()
			return if from then nearestStation(station, from) else nil
		end
	else
		-- The step happens at this player's own guest
		markerText.Text = step.text
		local guest = state.guest
		local fallback = state.guestPosition
		target = function(): Vector3?
			if guest and guest:IsA("Model") and guest.Parent then
				return guest:GetPivot().Position
			end
			return fallback
		end
	end
end

return TutorialArrows
