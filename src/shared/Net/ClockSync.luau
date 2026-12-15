--!strict

-- Pure-Luau port of SGG's NetworkInterpolationPolicy.cs:
-- Filters server clock offset to eliminate sawtooth stepping, computes jitter-adaptive
-- remote back-time, and bounds extrapolation headroom cleanly.

local ClockSync = {}

ClockSync.ServerClockOffsetFilterAlpha = 0.05
ClockSync.ServerClockOffsetResetThresholdSeconds = 0.1
ClockSync.ServerClockMaxBehindAnchorSeconds = 0.05
ClockSync.ExtrapolationHeadroomSeconds = 0.05
ClockSync.MinBackTimeSeconds = 0.06
ClockSync.MaxBackTimeSeconds = 0.22

export type State = {
	hasOffset: boolean,
	filteredOffset: number,
	latestServerTime: number,
	lastArrivalLocal: number,
	smoothedInterval: number,
	smoothedJitter: number,
	remoteBackTime: number,
}

function ClockSync.new(): State
	return {
		hasOffset = false,
		filteredOffset = 0,
		latestServerTime = 0,
		lastArrivalLocal = 0,
		smoothedInterval = 0.05,
		smoothedJitter = 0,
		remoteBackTime = 0.1,
	}
end

function ClockSync.reset(state: State)
	state.hasOffset = false
	state.filteredOffset = 0
	state.latestServerTime = 0
	state.lastArrivalLocal = 0
	state.smoothedInterval = 0.05
	state.smoothedJitter = 0
	state.remoteBackTime = 0.1
end

function ClockSync.filterServerClockOffset(hasFiltered: boolean, filteredOffset: number, sampleOffset: number): number
	if sampleOffset ~= sampleOffset or sampleOffset == math.huge or sampleOffset == -math.huge then
		return filteredOffset
	end
	if not hasFiltered or math.abs(sampleOffset - filteredOffset) > ClockSync.ServerClockOffsetResetThresholdSeconds then
		return sampleOffset
	end
	return filteredOffset + (sampleOffset - filteredOffset) * ClockSync.ServerClockOffsetFilterAlpha
end

function ClockSync.observeSnapshot(state: State, localClock: number, serverTime: number)
	local sampleOffset = serverTime - localClock
	if not state.hasOffset then
		state.hasOffset = true
		state.filteredOffset = sampleOffset
		state.latestServerTime = serverTime
		state.lastArrivalLocal = localClock
		return
	end

	local arrivalDelta = math.max(0, localClock - state.lastArrivalLocal)
	local serverDelta = math.max(0, serverTime - state.latestServerTime)
	if serverDelta > 0 then
		local jitterSample = math.abs(arrivalDelta - serverDelta)
		state.smoothedInterval += (serverDelta - state.smoothedInterval) * 0.15
		state.smoothedJitter += (jitterSample - state.smoothedJitter) * 0.15
		local desired = math.max(
			ClockSync.MinBackTimeSeconds,
			state.smoothedInterval * 1.75 + state.smoothedJitter * 2.75
		)
		state.remoteBackTime = math.clamp(desired, ClockSync.MinBackTimeSeconds, ClockSync.MaxBackTimeSeconds)
	end

	state.filteredOffset = ClockSync.filterServerClockOffset(true, state.filteredOffset, sampleOffset)
	state.latestServerTime = math.max(state.latestServerTime, serverTime)
	state.lastArrivalLocal = localClock
end

function ClockSync.estimateServerTime(state: State, localClock: number): number
	if not state.hasOffset then
		return localClock
	end
	local filteredEstimate = localClock + state.filteredOffset
	local upperBound = state.latestServerTime + ClockSync.ExtrapolationHeadroomSeconds
	local anchoredEstimate = state.latestServerTime + math.max(0, localClock - state.lastArrivalLocal)
	local lowerBound = math.min(upperBound, anchoredEstimate - ClockSync.ServerClockMaxBehindAnchorSeconds)
	return math.clamp(filteredEstimate, lowerBound, upperBound)
end

function ClockSync.renderTime(state: State, localClock: number): number
	return ClockSync.estimateServerTime(state, localClock) - state.remoteBackTime
end

return ClockSync
