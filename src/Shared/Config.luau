--!strict
-- Spiritbound tunables. Shared by server and client.
--
-- Status tags mirror the design doc:
--   DECIDED  = agreed, build against it
--   PROPOSED = needs a yes/no, change freely
--   OPEN     = placeholder so code runs; the real answer is still unknown

local Config = {}

----------------------------------------------------------------
-- Run structure
----------------------------------------------------------------
Config.NIGHT_LENGTH_SECONDS = 240          -- DECIDED  ~4 minutes per night
Config.NIGHT_EARLY_END_DELAY_SECONDS = 3   -- PROPOSED pause before dawn when every guest was dealt with early
Config.DAWN_LENGTH_SECONDS = 30            -- DECIDED  ~30 seconds of dawn
Config.LEGENDARY_NIGHT = 100               -- DECIDED  the 100-night goal
Config.TUTORIAL_NIGHT_ENABLED = true       -- DECIDED  night 1 is the tutorial round (no separate "Night 0")
Config.RUN_RESTART_SECONDS = 10            -- OPEN     pause after the seal cracks before a new run (until the lobby exists)

-- Testing only. 1 = real time. 10 = nights are 24 s, dawn 3 s. Keep at 1 when you commit.
Config.DEBUG_TIME_SCALE = 1

-- Every real-time wait in the game goes through this, so one number speeds up everything.
function Config.scaled(seconds: number): number
	return seconds / math.max(Config.DEBUG_TIME_SCALE, 0.01)
end

----------------------------------------------------------------
-- Tutorial (night 1)
----------------------------------------------------------------
-- Each player gets one personal guest that only they can see and serve.
-- The tutorial stage ends when everyone has served theirs, when more than
-- half the players vote to skip, or when the time limit runs out.
Config.TUTORIAL_SHARED_GUESTS = 2          -- DECIDED  guests anyone can serve, arriving after the tutorial stage
Config.TUTORIAL_TIME_LIMIT_SECONDS = 120   -- PROPOSED counted from when the personal guests are ready
Config.TUTORIAL_SHARED_GUEST_GAP_SECONDS = 15 -- OPEN  time between the shared guests
Config.TUTORIAL_SKIP_PAYS_COINS = false    -- PROPOSED a skipped guest leaves as if served, but pays nothing

----------------------------------------------------------------
-- Lighting (grey-box feel, art pass later)
----------------------------------------------------------------
Config.CLOCK_NIGHT = 0                     -- OPEN     Lighting.ClockTime during a night (midnight)
Config.CLOCK_DAWN = 7                      -- OPEN     where the sun ends up by the end of dawn

----------------------------------------------------------------
-- Seal
----------------------------------------------------------------
Config.SEAL_MAX_STARS = 5                  -- OPEN     star count not set in the doc
Config.SEAL_START_STARS = 5                -- OPEN
Config.SEAL_LOSS_PER_UNSERVED_GUEST = 0.25 -- DECIDED  serving never heals; each guest who leaves unserved costs this much (number is OPEN)
Config.SEAL_CRACK_THRESHOLD = 0            -- DECIDED  run ends when stars reach this

----------------------------------------------------------------
-- Players & servers
----------------------------------------------------------------
Config.MIN_PLAYERS = 1                     -- DECIDED  1–5 players per match server
Config.MAX_PLAYERS = 5                     -- DECIDED
Config.AFK_KICK_SECONDS = 300              -- OPEN     doc asks "kick after a few minutes idle?"

-- Guest scaling, PROPOSED formula: guests = base * (0.5 + 0.25 * players)
Config.GUESTS_BASE_PER_NIGHT = 4           -- OPEN
Config.GUEST_SCALE_OFFSET = 0.5            -- PROPOSED
Config.GUEST_SCALE_PER_PLAYER = 0.25       -- PROPOSED

function Config.guestsForPlayerCount(playerCount: number): number
	local scaled = Config.GUESTS_BASE_PER_NIGHT
		* (Config.GUEST_SCALE_OFFSET + Config.GUEST_SCALE_PER_PLAYER * playerCount)
	return math.max(1, math.floor(scaled + 0.5))
end

----------------------------------------------------------------
-- Economy
----------------------------------------------------------------
-- Spirit Coins: per run, reset when the run ends.      DECIDED
-- Soul Tokens:  permanent, banked every dawn.          DECIDED
-- Coins never become tokens; coins can't buy classes.  DECIDED
Config.COINS_PER_SERVED_GUEST = 10         -- OPEN     "prices and how fast coins come in"
Config.TOKENS_PER_DAWN = 5                 -- OPEN
Config.DEAL_REWARD_PAYOUT_DAWNS = 3        -- PROPOSED pay deal rewards over several dawns

----------------------------------------------------------------
-- Interaction
----------------------------------------------------------------
Config.STATION_SERVICE_SECONDS = 3         -- OPEN     how long "Hold E" takes to serve; a station's ServiceSeconds attribute overrides
Config.GUEST_HANDOVER_SECONDS = 2          -- OPEN     "Hold E" on a personal guest (matches the check-in spots)

----------------------------------------------------------------
-- Guests
----------------------------------------------------------------
Config.GUEST_PATIENCE_SECONDS = 45         -- OPEN     from arrival until the guest storms off
-- Guests hurry while they are far from the bathhouse and slow to a walk near
-- it, on the way in and on the way out. "Near" is measured from the lobby
-- queue point.
Config.GUEST_WALK_SPEED = 12               -- OPEN     studs per second near the bathhouse (player default is 16)
Config.GUEST_FAR_WALK_SPEED = 32           -- OPEN     studs per second while far away
Config.GUEST_SLOW_RADIUS = 60              -- OPEN     studs from the lobby inside which guests walk slowly
Config.GUEST_ARRIVAL_WINDOW = 0.7           -- OPEN     guests arrive spread over this share of the night
Config.CARRY_SLOTS_DEFAULT = 1             -- PROPOSED one item at a time
Config.CARRY_SLOTS_RUNNER = 2              -- PROPOSED Runner class carries two

-- Guests keep to the walkways. Pathfinding picks the cheapest route, and every
-- material costs 1 by default, so a straight line across the garden beats the
-- stone path. Charging extra for natural ground makes the stone path, decks and
-- planks the cheap option. Keys are Enum.Material names; math.huge = never.
-- Finite so a short stretch of grass between stepping stones is still allowed.
-- "Ground" is deliberately NOT in the list: the dirt paths (Bamboo Grove) are
-- painted with it, so it counts as a walkway.
Config.GUEST_OFF_PATH_COST = 5             -- PROPOSED
Config.GUEST_OFF_PATH_MATERIALS = {
	"Grass", "LeafyGrass", "Mud", "Sand", "Rock", "Snow",
	"Sandstone", "Basalt", "Limestone", "Salt", "Ice", "Glacier",
}
-- Guests never swim. Roblox pathfinding treats water as walkable by default,
-- so without this a route may wade the river instead of taking the bridge.
Config.GUEST_NO_GO_MATERIALS = { "Water", "CrackedLava" }

-- How long a walk may take before it is treated as stuck, as a multiple of the
-- time the route would take at walking speed, plus a fixed allowance.
-- Stairs, turns and the 4-stud waypoint spacing make real walks slower than
-- distance / speed, so the multiplier is generous.
Config.GUEST_WALK_TIMEOUT_FACTOR = 2.5     -- PROPOSED
Config.GUEST_WALK_TIMEOUT_MIN_SECONDS = 15 -- PROPOSED

function Config.guestPathCosts(): { [string]: number }
	local costs = {}
	for _, material in Config.GUEST_OFF_PATH_MATERIALS do
		costs[material] = Config.GUEST_OFF_PATH_COST
	end
	for _, material in Config.GUEST_NO_GO_MATERIALS do
		costs[material] = math.huge
	end
	return costs
end

return Config
