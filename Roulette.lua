local _, ns = ...

-- Deterministic wheel geometry. Angles run clockwise from twelve o'clock.
-- A ticket may own multiple pockets, always the same number as its peers.
local Roulette = { MIN_SECONDS = 10, MAX_SECONDS = 20, TABLE_SIZE = 478 }
ns.Roulette = Roulette

local TAU = 2 * math.pi
local MIN_POCKETS = 20
local WHEEL_TURNS_PER_SECOND = 0.16
local TRACK_RADIUS, POCKET_RADIUS = 136, 104
local BOUNCE_SECONDS = 3
-- The same launch speed variation on every client, independent of who wins.
local SKIP_LENGTHS = { 0.83, 1, 1.22 }
-- Seconds since first impact, offset from the winning pocket, radius, height of the next hop.
-- The last divider kicks the ball backwards before it seats against the brass.
local CONTACTS = {
    { 0, -5.2, 123, 10 },
    { 0.78, -2.35, 101, 7 },
    { 1.48, -0.83, 113, 5 },
    { 2.05, 0.31, 99, 2.5 },
    { 2.53, -0.12, 106, 1 },
    { BOUNCE_SECONDS, 0, POCKET_RADIUS, 0 },
}

-- Forever names are two-part. Disambiguate on the rim while the list keeps
-- the full spelling. Take a complete UTF-8 initial, including accented letters.
function Roulette.RimNames(names)
    local counts, labels, used = {}, {}, {}
    for i, name in ipairs(names) do
        local first = name:match("^%S+") or name
        labels[i] = first
        counts[first] = (counts[first] or 0) + 1
    end
    for i, first in ipairs(labels) do
        if counts[first] > 1 then
            local initial = names[i]:match("%s+([^\128-\191][\128-\191]*)")
            if initial then labels[i] = first .. " " .. initial .. "." end
        end
        used[labels[i]] = (used[labels[i]] or 0) + 1
    end
    for i, label in ipairs(labels) do
        if used[label] > 1 then
            labels[i] = names[i]:match("^%S+") .. " #" .. i
        end
    end
    return labels
end

-- Returns the pocket layout and the zero-based landing position for a spin.
function Roulette.Layout(spin)
    local count = #spin.names
    local copies = math.ceil(MIN_POCKETS / count)
    local pockets = count * copies
    local target = (spin.serial % copies) * count + spin.ticket - 1
    return {
        pockets = pockets, step = TAU / pockets, target = target, count = count,
        duration = spin.duration, drop = spin.duration - BOUNCE_SECONDS,
        skip = SKIP_LENGTHS[(spin.serial + spin.duration) % #SKIP_LENGTHS + 1],
    }
end

local function orbit(layout, elapsed)
    local t = elapsed / layout.drop
    local finish = layout.target + CONTACTS[1][2] * layout.skip
    -- Add laps on longer draws so the ball still launches at full speed.
    local distance = layout.drop * layout.pockets + finish
    -- Match the speed at the first impact so the ball rolls off the rim.
    local speed = layout.skip * (CONTACTS[2][2] - CONTACTS[1][2]) / CONTACTS[2][1]
    local left = 1 - t
    local position = finish - distance * left * left - speed * layout.drop * t * left
    local fall = math.max(0, (elapsed - layout.drop + 1))
    local radius = TRACK_RADIUS + (CONTACTS[1][3] - TRACK_RADIUS) * fall * fall
    return position, radius, 0, 0
end

local function bounce(layout, elapsed)
    for i = 1, #CONTACTS - 1 do
        local a, b = CONTACTS[i], CONTACTS[i + 1]
        if elapsed < b[1] then
            local t = (elapsed - a[1]) / (b[1] - a[1])
            local height = 4 * a[4] * t * (1 - t) * layout.skip
            local position = layout.target + (a[2] + (b[2] - a[2]) * t) * layout.skip
            return position, a[3] + (b[3] - a[3]) * t, height, i
        end
    end
    return layout.target, POCKET_RADIUS, 0, #CONTACTS
end

-- Returns rotor angle, ball angle, radius, height, ticket under ball and impact index.
function Roulette.Sample(layout, elapsed)
    local remaining = math.max(0, 1 - elapsed / layout.duration)
    local wheel = WHEEL_TURNS_PER_SECOND * layout.duration * TAU * remaining * remaining
    local sample = orbit
    if elapsed >= layout.drop then
        sample = bounce
        elapsed = elapsed - layout.drop
    end
    local position, radius, height, impact = sample(layout, elapsed)
    local ticket = math.floor(position + 0.5) % layout.count + 1
    return wheel, wheel + position * layout.step, radius, height, ticket, impact
end
