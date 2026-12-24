--!strict
-- Shared type definitions. Both server and client import these.

export type RunPhase = "Night" | "Dawn" | "Ended"

-- Snapshot of the run that the server broadcasts to every client.
-- Timers are absolute server times (workspace:GetServerTimeNow()), so the
-- client computes "time left" itself and the server never has to tick.
export type RunState = {
	phase: RunPhase,
	night: number,        -- 1-based; the night in progress, or the night just finished when Ended
	stars: number,        -- current seal stars
	maxStars: number,
	phaseStartedAt: number,
	phaseEndsAt: number,
	guestsServed: number, -- this night so far
	guestsTotal: number,  -- guests that have arrived this night
}

-- What one player is told about the tutorial stage. Unlike RunState, each
-- player gets their own copy: myStep, myVote and the personal counts differ.
export type TutorialStep = {
	text: string,
	station: string?, -- the "Thing" to walk to; nil means the step is at the guest
}

export type TutorialState = {
	active: boolean,       -- the tutorial stage is running
	takingPart: boolean,   -- this player has a personal guest
	requestName: string,
	steps: { TutorialStep },
	myStep: number,        -- the step this player is on; #steps + 1 when finished
	playersDone: number,   -- players who have finished the whole tutorial
	players: number,       -- players taking part
	votes: number,         -- skip votes so far
	votesNeeded: number,
	myVote: boolean,
	endsAt: number?,       -- server time the stage is cut off; nil until the guests are ready.
	                       -- The client shows nothing of the tutorial while this is nil.
	guest: Instance?,      -- this player's personal guest (may not have loaded on the client yet)
	guestPosition: Vector3?,
	personalTotal: number, -- 1 once this player's personal guest has arrived and is ready
	personalServed: number, -- 1 once it was served (or skipped)
}

return nil
