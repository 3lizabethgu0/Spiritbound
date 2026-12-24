--!strict
-- What each player is carrying. Server-only source of truth: one item at a time.
--
-- The truth is the `held` table below. Two things are only a DISPLAY of it:
--   * the Tool in the player's hand (cloned from ServerStorage.Item_Tools.CarryItems)
--   * the player's "Carrying" attribute, which Roblox copies to clients for the HUD
-- If the Tool is missing or the player puts it away, they are still carrying the item.

local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")

local Carry = {}

local changed = Instance.new("BindableEvent")
Carry.Changed = changed.Event -- fires (player: Player, item: string?)

local held: { [Player]: string } = {}
local tools: { [Player]: Tool } = {}

local function removeTool(player: Player)
	local tool = tools[player]
	if tool then
		tool:Destroy()
		tools[player] = nil
	end
end

-- Put the item's model in the player's hand, if the map has one for it
local function showTool(player: Player, item: string)
	local itemTools = ServerStorage:FindFirstChild("Item_Tools")
	local folder = itemTools and itemTools:FindFirstChild("CarryItems")
	local template = folder and folder:FindFirstChild(item)
	if not (template and template:IsA("Tool")) then
		warn(("[Carry] no Tool named %s in ServerStorage.Item_Tools.CarryItems; carrying it without a model"):format(item))
		return
	end
	local tool = template:Clone()
	tool.CanBeDropped = false -- items are only handed over at stations and guests
	for _, descendant in tool:GetDescendants() do
		if descendant.Name == "ReviewLabel" then
			descendant:Destroy() -- the map's review label, not for players
		end
	end
	tools[player] = tool

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid:EquipTool(tool)
	else
		tool.Parent = player:FindFirstChildOfClass("Backpack")
	end
end

function Carry.get(player: Player): string?
	return held[player]
end

-- Hand the player an item. Returns false if their hands are already full.
function Carry.give(player: Player, item: string): boolean
	if held[player] then
		return false
	end
	held[player] = item
	player:SetAttribute("Carrying", item)
	showTool(player, item)
	changed:Fire(player, item)
	return true
end

-- Take a specific item away. Returns false if they are not carrying it.
function Carry.take(player: Player, item: string): boolean
	if held[player] ~= item then
		return false
	end
	Carry.clear(player)
	return true
end

function Carry.clear(player: Player)
	local had = held[player] ~= nil
	held[player] = nil
	player:SetAttribute("Carrying", nil)
	removeTool(player)
	if had then
		changed:Fire(player, nil)
	end
end

-- A respawn empties the hands: Roblox destroys the old character and its tools
local function watch(player: Player)
	player.CharacterAdded:Connect(function()
		Carry.clear(player)
	end)
end
Players.PlayerAdded:Connect(watch)
for _, player in Players:GetPlayers() do
	watch(player)
end

-- Forget players who leave, so the tables do not grow forever (a memory leak)
Players.PlayerRemoving:Connect(function(player)
	held[player] = nil
	tools[player] = nil
end)

return Carry
