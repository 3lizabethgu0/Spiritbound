--!strict
-- Short messages from the server to one player ("Your hands are full").
-- The server decides what happened; this only tells the player about it.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Notice = {}

-- Created by Main.server.luau before any module is required
local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Notice") :: RemoteEvent

function Notice.send(player: Player, text: string)
	remote:FireClient(player, text)
end

return Notice
