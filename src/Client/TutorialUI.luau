--!strict
-- The tutorial's screen elements. Nothing is shown at the start of the night:
-- everything appears together once the player's guest is ready to be served.
--
--   top middle (under the night HUD):  the TUTORIAL label, and under it the
--                                      ONE step to do now. Each new step
--                                      replaces the last.
--   bottom left:                       how many players have finished the
--                                      tutorial, the countdown, and the
--                                      vote-to-skip button.
--
-- Pure display, like the HUD. Everything shown comes from the TutorialState
-- the server sends. The button does not skip anything: it tells the server
-- "I vote to skip", and the server decides whether the vote counts and
-- whether enough players have voted.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Types = require(ReplicatedStorage.Shared.Types)

type TutorialState = Types.TutorialState

local TutorialUI = {}

local FONT = Enum.Font.GothamBold
local COLOR_TEXT = Color3.fromRGB(240, 236, 228)
local COLOR_DIM = Color3.fromRGB(170, 165, 155)
local COLOR_TITLE = Color3.fromRGB(255, 221, 120)
local COLOR_DONE = Color3.fromRGB(120, 220, 140)
local COLOR_PANEL = Color3.fromRGB(12, 10, 14)
local COLOR_BUTTON = Color3.fromRGB(120, 70, 60)
local COLOR_BUTTON_VOTED = Color3.fromRGB(60, 58, 56)

-- The night HUD's block ends about 154 pixels down; the label sits just below it
local TOP_Y = 162

local state: TutorialState? = nil
local onVote: (() -> ())? = nil

local function text(parent: Instance, name: string, size: number, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Font = FONT
	l.TextSize = size
	l.TextColor3 = color
	l.TextStrokeTransparency = 0.5
	l.TextWrapped = true
	l.Text = ""
	l.Parent = parent
	return l
end

local function rounded(instance: Instance, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = instance
end

-- Build once, hidden until the server says the guest is ready
local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

local gui = Instance.new("ScreenGui")
gui.Name = "SpiritboundTutorial"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Enabled = false

-- Top middle: the label, then the current step
local titleLabel = text(gui, "Title", 24, COLOR_TITLE)
titleLabel.AnchorPoint = Vector2.new(0.5, 0)
titleLabel.Position = UDim2.new(0.5, 0, 0, TOP_Y)
titleLabel.Size = UDim2.new(0, 180, 0, 34)
titleLabel.BackgroundColor3 = COLOR_PANEL
titleLabel.BackgroundTransparency = 0.3
titleLabel.Text = "TUTORIAL"
rounded(titleLabel, 8)
local titleStroke = Instance.new("UIStroke")
titleStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border -- outline the box, not the letters
titleStroke.Color = COLOR_TITLE
titleStroke.Thickness = 2
titleStroke.Transparency = 0.3
titleStroke.Parent = titleLabel

local stepLabel = text(gui, "Step", 22, COLOR_TEXT)
stepLabel.AnchorPoint = Vector2.new(0.5, 0)
stepLabel.Position = UDim2.new(0.5, 0, 0, TOP_Y + 42)
stepLabel.Size = UDim2.new(0, 560, 0, 56)
stepLabel.TextYAlignment = Enum.TextYAlignment.Top

-- Bottom left: players done, countdown, skip button
local corner = Instance.new("Frame")
corner.Name = "Corner"
corner.AnchorPoint = Vector2.new(0, 1)
corner.Position = UDim2.new(0, 20, 1, -20)
corner.Size = UDim2.new(0, 260, 0, 104)
corner.BackgroundColor3 = COLOR_PANEL
corner.BackgroundTransparency = 0.3
corner.Parent = gui
rounded(corner, 10)

local doneLabel = text(corner, "Done", 17, COLOR_TEXT)
doneLabel.Position = UDim2.new(0, 12, 0, 8)
doneLabel.Size = UDim2.new(1, -24, 0, 22)
doneLabel.TextXAlignment = Enum.TextXAlignment.Left

local timerLabel = text(corner, "Timer", 14, COLOR_DIM)
timerLabel.Position = UDim2.new(0, 12, 0, 32)
timerLabel.Size = UDim2.new(1, -24, 0, 18)
timerLabel.TextXAlignment = Enum.TextXAlignment.Left

local skipButton = Instance.new("TextButton")
skipButton.Name = "Skip"
skipButton.Position = UDim2.new(0, 12, 0, 58)
skipButton.Size = UDim2.new(1, -24, 0, 36)
skipButton.BackgroundColor3 = COLOR_BUTTON
skipButton.Font = FONT
skipButton.TextSize = 15
skipButton.TextColor3 = COLOR_TEXT
skipButton.Text = "Vote to skip"
skipButton.Parent = corner
rounded(skipButton, 8)

gui.Parent = playerGui

local function formatTime(seconds: number): string
	local s = math.max(0, math.ceil(seconds))
	return ("%d:%02d"):format(s // 60, s % 60)
end

-- `voteCallback` runs when the player presses the skip button
function TutorialUI.init(voteCallback: () -> ())
	onVote = voteCallback
end

function TutorialUI.setState(newState: TutorialState)
	state = newState

	-- endsAt is nil until the guest is ready to be served, so the whole
	-- tutorial display stays off while the guest is still walking in.
	gui.Enabled = newState.active and newState.takingPart and newState.endsAt ~= nil
	if not gui.Enabled then
		return
	end

	-- Only the step to do now. When the server says the player moved on,
	-- this same label is given the next step's words.
	local step = newState.steps[newState.myStep]
	if step then
		stepLabel.Text = step.text
		stepLabel.TextColor3 = COLOR_TEXT
	else
		stepLabel.Text = "Done! Waiting for the other players."
		stepLabel.TextColor3 = COLOR_DONE
	end

	doneLabel.Text = ("%d/%d players done"):format(newState.playersDone, newState.players)

	if newState.myVote then
		skipButton.Text = ("Voted to skip (%d/%d)"):format(newState.votes, newState.votesNeeded)
		skipButton.BackgroundColor3 = COLOR_BUTTON_VOTED
		skipButton.AutoButtonColor = false
	else
		skipButton.Text = ("Vote to skip tutorial (%d/%d)"):format(newState.votes, newState.votesNeeded)
		skipButton.BackgroundColor3 = COLOR_BUTTON
		skipButton.AutoButtonColor = true
	end
end

skipButton.Activated:Connect(function()
	local s = state
	-- Don't bother the server with a vote it would ignore. This check is only
	-- for tidiness: the server makes the same check and does not rely on ours.
	if s and s.active and not s.myVote and onVote then
		onVote()
	end
end)

-- The countdown runs locally from the server's absolute end time, like the HUD's
RunService.RenderStepped:Connect(function()
	local s = state
	if s and s.endsAt and gui.Enabled then
		timerLabel.Text = ("Tutorial ends in %s"):format(formatTime(s.endsAt - workspace:GetServerTimeNow()))
	end
end)

return TutorialUI
