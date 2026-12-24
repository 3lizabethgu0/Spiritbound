--!strict
-- Which guest wants what. Server-only source of truth for open orders.
--
-- An order is "this guest wants this request". A guest is served when a player
-- hands them the item the request wants. How the player gets that item is up to
-- the station buttons (StationActions) and what they carry (Carry); Orders only
-- checks the hand-over.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Requests = require(ReplicatedStorage.Shared.Requests)
local Carry = require(script.Parent.Carry)
local Notice = require(script.Parent.Notice)

export type Order = {
	request: Requests.Request,
	guestName: string,
}

local Orders = {}

-- Keyed by the guest object itself (typed any to avoid a require cycle with Guest)
local open: { [any]: Order } = {}
local night = 1

-- RunController calls this at the start of every night
function Orders.setNight(value: number)
	night = value
end

-- Give a waiting guest an order. Normally picked from the requests unlocked
-- tonight; the tutorial passes the request it is teaching.
function Orders.assign(guest: any, forced: Requests.Request?): Order
	local available = Requests.availableOn(night)
	assert(#available > 0, "no request is unlocked on night " .. night)
	local order: Order = {
		request = forced or available[math.random(#available)],
		guestName = guest.name,
	}
	open[guest] = order
	print(("[Orders] %s wants %s"):format(order.guestName, order.request.name))
	return order
end

function Orders.get(guest: any): Order?
	return open[guest]
end

-- A player held E at this guest. True only if they were carrying what the
-- guest wants; the item is used up. Otherwise the player is told what is missing.
function Orders.tryDeliver(guest: any, player: Player): boolean
	local order = open[guest]
	if not order then
		return false
	end
	local request = order.request
	if not Carry.take(player, request.wants) then
		Notice.send(player, ("%s wants %s. %s first."):format(order.guestName, request.name, request.steps[1].text))
		return false
	end
	open[guest] = nil
	return true
end

-- The guest left (served, angry or removed): forget the order
function Orders.clear(guest: any)
	open[guest] = nil
end

return Orders
