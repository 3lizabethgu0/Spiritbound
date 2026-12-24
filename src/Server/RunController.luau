--!strict
-- Drives a run: Night -> Dawn -> Night ... until the seal cracks (Ended),
-- then starts a fresh run after a short pause (the lobby will replace that later).
--
-- The server owns the clock. Each phase change broadcasts a RunState with
-- absolute end times; clients count down locally from those.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local Economy = require(script.Parent.Economy)
local GuestManager = require(script.Parent.GuestManager)
local Orders = require(script.Parent.Orders)
local Seal = require(script.Parent.Seal)
local Tutorial = require(script.Parent.Tutorial)

type RunState = Types.RunState
type RunPhase = Types.RunPhase

local RunController = {}

local runStateRemote = ReplicatedStorage.Remotes:WaitForChild("RunState") :: RemoteEvent

local state: RunState = {
	phase = "Ended",
	night = 0,
	stars = Seal.Stars,
	maxStars = Config.SEAL_MAX_STARS,
	phaseStartedAt = 0,
	phaseEndsAt = 0,
	guestsServed = 0,
	guestsTotal = 0,
}

-- Bumped every time a run starts so an old loop notices it has been replaced.
local runId = 0
local clockTween: Tween? = nil

local function broadcast()
	runStateRemote:FireAllClients(state)
end

local function setPhase(phase: RunPhase, duration: number)
	local now = workspace:GetServerTimeNow()
	state.phase = phase
	state.stars = Seal.Stars
	state.phaseStartedAt = now
	state.phaseEndsAt = now + duration
	print(("[Run] %s | night %d | stars %.2f/%d | %.0fs"):format(phase, state.night, state.stars, state.maxStars, duration))
	broadcast()
end

local function tweenClock(target: number, duration: number)
	if clockTween then
		clockTween:Cancel()
	end
	clockTween = TweenService:Create(
		Lighting,
		TweenInfo.new(duration, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
		{ ClockTime = target }
	)
	clockTween:Play()
end

local function runLoop(id: number)
	state.night = 0
	Seal.reset()

	while id == runId do
		-- Night
		state.night += 1
		state.guestsServed, state.guestsTotal = 0, 0
		local nightLength = Config.scaled(Config.NIGHT_LENGTH_SECONDS)
		tweenClock(Config.CLOCK_NIGHT, Config.scaled(2))
		setPhase("Night", nightLength)
		Orders.setNight(state.night) -- decides which requests guests may ask for

		-- Listen BEFORE the guests start, so the signal cannot be missed
		local cleared = false
		local clearedConnection = GuestManager.NightCleared:Connect(function()
			cleared = true
		end)

		if Config.TUTORIAL_NIGHT_ENABLED and state.night == 1 then
			-- Night 1 is the tutorial round: a personal guest for each player
			-- first, then a couple of shared guests once that stage is over.
			GuestManager.beginNight()
			Tutorial.start(Players:GetPlayers(), function()
				GuestManager.spawnOverTime(
					Config.TUTORIAL_SHARED_GUESTS,
					Config.scaled(Config.TUTORIAL_SHARED_GUEST_GAP_SECONDS)
				)
			end)
		else
			Tutorial.reset()
			GuestManager.startNight(nightLength, #Players:GetPlayers())
		end
		-- The night lasts until its time is up, or until every guest has come
		-- and been dealt with, whichever is first. Checking a few times a second
		-- (instead of one long wait) is what lets it end early.
		local deadline = os.clock() + nightLength
		while os.clock() < deadline and not cleared and id == runId do
			task.wait(0.25)
		end
		clearedConnection:Disconnect()
		if cleared and id == runId then
			print(("[Run] night %d: every guest dealt with, ending early"):format(state.night))
			task.wait(Config.scaled(Config.NIGHT_EARLY_END_DELAY_SECONDS)) -- a beat to see the last guest served
		end
		Tutorial.stop() -- does nothing unless the stage is somehow still running
		if id ~= runId then
			return
		end

		-- Night over: send remaining guests home (each unserved one has already cost the seal)
		local served, total = GuestManager.endNight()
		print(("[Run] night %d over: %d of %d guests served, seal at %.2f"):format(state.night, served, total, Seal.Stars))

		if Seal.isCracked() then
			Economy.resetRun()
			local pause = Config.scaled(Config.RUN_RESTART_SECONDS)
			setPhase("Ended", pause)
			task.wait(pause)
			if id ~= runId then
				return
			end
			state.night = 0
			Seal.reset()
		else
			-- Dawn
			local dawnLength = Config.scaled(Config.DAWN_LENGTH_SECONDS)
			tweenClock(Config.CLOCK_DAWN, dawnLength)
			setPhase("Dawn", dawnLength)
			task.wait(dawnLength)
		end
	end
end

function RunController.getState(): RunState
	return state
end

function RunController.start()
	runId += 1
	task.spawn(runLoop, runId)
end

function RunController.stop()
	runId += 1
end

-- Keep the broadcast state in sync between phase changes
Seal.Changed:Connect(function(stars)
	state.stars = stars
	broadcast()
end)

GuestManager.Changed:Connect(function(served, total)
	state.guestsServed = served
	state.guestsTotal = total
	broadcast()
end)

-- The seal rule: serving is expected, not rewarded. Every guest who leaves
-- unserved chips a fraction off the seal, right when it happens.
GuestManager.GuestAngry:Connect(function(guestName)
	Seal.add(-Config.SEAL_LOSS_PER_UNSERVED_GUEST)
	print(("[Seal] %s left unserved: -%.2f, now %.2f"):format(guestName, Config.SEAL_LOSS_PER_UNSERVED_GUEST, Seal.Stars))
end)

-- Late joiners get the current state immediately
Players.PlayerAdded:Connect(function(player)
	runStateRemote:FireClient(player, state)
end)

return RunController
