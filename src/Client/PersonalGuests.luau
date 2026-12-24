--!strict
-- Hides other players' personal (tutorial) guests on this device.
--
-- The server marks a personal guest with the attribute "OwnerUserId". Every
-- client receives every guest, so each client hides the ones that are not
-- its own. Hiding is only a display choice: the server separately refuses to
-- let anyone but the owner serve a personal guest (see Guest.serve), so a
-- player who un-hid one with a cheat still could not use it.

local Players = game:GetService("Players")

local PersonalGuests = {}

local localPlayer = Players.LocalPlayer

local function hide(instance: Instance)
	if instance:IsA("BasePart") then
		instance.LocalTransparencyModifier = 1 -- invisible here, untouched for everyone else
	elseif instance:IsA("BillboardGui") then
		instance.Enabled = false -- name tag and patience bar
	elseif instance:IsA("ProximityPrompt") then
		instance.Enabled = false -- no "Hold E" on a guest that is not yours
	end
end

local function watch(model: Instance)
	local owner = model:GetAttribute("OwnerUserId")
	if typeof(owner) ~= "number" or owner == localPlayer.UserId then
		return -- a shared guest, or my own
	end
	for _, descendant in model:GetDescendants() do
		hide(descendant)
	end
	-- Parts arrive over the network one by one, and the prompt is added later
	model.DescendantAdded:Connect(hide)
end

function PersonalGuests.init()
	task.spawn(function()
		local folder = workspace:WaitForChild("Guests")
		for _, model in folder:GetChildren() do
			watch(model)
		end
		folder.ChildAdded:Connect(watch)
	end)
end

return PersonalGuests
