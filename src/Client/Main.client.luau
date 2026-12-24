--!strict
-- Client entry point. HUD, input, and local effects live under here.
-- The client only displays state and sends requests; it never owns game state.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HUD = require(script.Parent.HUD)
local PersonalGuests = require(script.Parent.PersonalGuests)
local TutorialArrows = require(script.Parent.TutorialArrows)
local TutorialUI = require(script.Parent.TutorialUI)

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local runStateRemote = remotes:WaitForChild("RunState") :: RemoteEvent

runStateRemote.OnClientEvent:Connect(function(state)
	HUD.setState(state)
end)

local noticeRemote = remotes:WaitForChild("Notice") :: RemoteEvent
noticeRemote.OnClientEvent:Connect(function(text)
	HUD.showNotice(text)
end)

PersonalGuests.init() -- hides other players' tutorial guests

local tutorialRemote = remotes:WaitForChild("Tutorial") :: RemoteEvent
local tutorialVoteRemote = remotes:WaitForChild("TutorialVote") :: RemoteEvent
TutorialUI.init(function()
	tutorialVoteRemote:FireServer() -- a request; the server decides if it counts
end)
tutorialRemote.OnClientEvent:Connect(function(state)
	TutorialUI.setState(state)
	TutorialArrows.setState(state)
	HUD.setPersonal(state.personalServed, state.personalTotal)
end)

print("[Spiritbound] Client ready.")
