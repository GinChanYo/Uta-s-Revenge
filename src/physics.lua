-- Shared physics helpers.
-- This file isn't a class: it's a set of plain functions used by Uta, the
-- satyrs and the boss, so the movement code is written only once while each
-- class stays independent.
--
-- Any table passed in here needs:
--   x, y      top left corner of the body
--   w, h      size of the body
--   vx, vy    velocity in pixels per second
--   onGround  set by this file every frame
--
-- A level needs:
--   floors        list of { x = , y = , w = }, the solid ground pieces.
--                 A hole in the floor is simply a stretch with no piece, which
--                 is how the pit in level 1 and the gaps in the bridge work.
--   walls         optional list of { x = , y = , w = , h = }, vertical surfaces
--                 Uta can hold on to and jump off. They don't block movement,
--                 they're only something to grab, which keeps the collision
--                 code simple while still allowing the wall climb section.
--   leftLimit     how far left a body may walk
--   rightLimit    how far right a body may walk
--                 (levels narrow these to lock an arena during a fight)
--   pitY          optional, the depth at which a body counts as fallen

local physics = {}

physics.GRAVITY = 600      -- pixels per second squared
physics.LEDGE_REACH = 6    -- how far above and in front a ledge can be grabbed

-- Do two axis aligned boxes overlap?
function physics.boxesOverlap(ax, ay, aw, ah, bx, by, bw, bh)
    return ax < bx + bw
        and bx < ax + aw
        and ay < by + bh
        and by < ay + ah
end

-- Center of a body, handy for distance checks and effect spawning
function physics.centerX(obj)
    return obj.x + obj.w / 2
end

function physics.centerY(obj)
    return obj.y + obj.h / 2
end

-- Horizontal distance between the centers of two bodies
function physics.distanceX(a, b)
    return math.abs(physics.centerX(a) - physics.centerX(b))
end

-- The box an attack puts in front of a body. reach is how far it sticks out,
-- height how tall it is, and offsetY how far below the body's own top it
-- starts. Uta, the satyr and the shogun all want a different shape of box --
-- hers is at chest height, the satyr's arc runs along the ground and his
-- draw reaches twice as far as anyone -- but the mirroring is the same line
-- in all three, and it's the line that's easy to get backwards.
function physics.attackBox(obj, reach, height, offsetY)
    local x = obj.facing > 0 and (obj.x + obj.w) or (obj.x - reach)
    return x, obj.y + offsetY, reach, height
end

-- Speed up the fall. Called every frame before moving.
function physics.applyGravity(obj, dt)
    obj.vy = obj.vy + physics.GRAVITY * dt
end

-- Move horizontally and stay inside the part of the level that's open
function physics.moveX(obj, dt, level)
    obj.x = obj.x + obj.vx * dt

    if level then
        local left = level.leftLimit or 0
        local right = level.rightLimit or level.width or math.huge

        if obj.x < left then
            obj.x = left
            obj.vx = 0
        elseif obj.x + obj.w > right then
            obj.x = right - obj.w
            obj.vx = 0
        end
    end
end

-- The floor piece directly under a body, or nil when it's over a hole.
-- Only pieces at or below the given y are considered, so a body never snaps
-- up onto a floor it has already fallen past.
function physics.floorUnder(level, x, w, y)
    if not level or not level.floors then
        return nil
    end

    local found = nil
    for _, floor in ipairs(level.floors) do
        local horizontallyOver = x + w > floor.x and x < floor.x + floor.w
        if horizontallyOver and floor.y >= y then
            -- The highest floor below the body wins
            if not found or floor.y < found.y then
                found = floor
            end
        end
    end
    return found
end

-- Move vertically and land on top of a floor piece.
-- There are no walls and no ceilings: a body is only ever stopped from above.
function physics.moveY(obj, dt, level)
    local previousBottom = obj.y + obj.h

    obj.y = obj.y + obj.vy * dt
    obj.onGround = false

    if not level or obj.vy < 0 then
        return   -- rising bodies pass through everything
    end

    local floor = physics.floorUnder(level, obj.x, obj.w, previousBottom - 1)
    if floor and obj.y + obj.h >= floor.y and previousBottom <= floor.y + 4 then
        obj.y = floor.y - obj.h
        obj.vy = 0
        obj.onGround = true
    end
end

-- Has the body fallen into a hole and below the level?
function physics.hasFallen(obj, level)
    local pitY = level and level.pitY
    if not pitY then
        return false
    end
    return obj.y > pitY
end

-- Is there a wall to hold on to in front of the body?
--
-- Walls aren't solid: they're surfaces to grab. The body has to be in the
-- air, moving into the wall, and overlapping it vertically. Returns the x of
-- the surface she would press against and the side of the wall she is on
-- (1 when the wall is to her right, -1 when it's to her left), or nil.
function physics.findWall(obj, level, facing)
    if not level or not level.walls or obj.onGround then
        return nil
    end

    local reach = 3

    for _, wall in ipairs(level.walls) do
        local verticallyOverlapping = obj.y + obj.h > wall.y and obj.y < wall.y + wall.h
        if verticallyOverlapping then
            -- Her right side against the wall's left face
            local gapToLeftFace = wall.x - (obj.x + obj.w)
            if facing > 0 and gapToLeftFace <= reach and gapToLeftFace >= -reach then
                return wall.x - obj.w, 1, wall
            end

            -- Her left side against the wall's right face
            local gapToRightFace = obj.x - (wall.x + wall.w)
            if facing < 0 and gapToRightFace <= reach and gapToRightFace >= -reach then
                return wall.x + wall.w, -1, wall
            end
        end
    end
    return nil
end

-- Is there a ledge to grab?
--
-- A ledge is the upper corner of a floor piece that the body is falling past,
-- just in front of it and roughly at the height of its hands. Returns the edge
-- x and the floor y, or nil. Uta uses this for the parkour section; the
-- decision to actually grab lives in the player class.
function physics.findLedge(obj, level, facing)
    if not level or not level.floors or obj.vy < 0 then
        return nil
    end

    local handY = obj.y + 4                -- roughly where her hands are
    local reach = physics.LEDGE_REACH

    for _, floor in ipairs(level.floors) do
        -- The corner she would grab, depending on which way she faces
        local edgeX, gap
        if facing > 0 then
            edgeX = floor.x
            gap = edgeX - (obj.x + obj.w)     -- her front is her right side
        else
            edgeX = floor.x + floor.w
            gap = obj.x - edgeX               -- her front is her left side
        end

        local closeHorizontally = gap <= reach and gap >= -2
        local closeVertically = math.abs(floor.y - handY) <= reach

        if closeHorizontally and closeVertically then
            return edgeX, floor.y
        end
    end
    return nil
end

-- Gravity plus both movement axes, the usual call for one entity per frame
function physics.update(obj, dt, level)
    physics.applyGravity(obj, dt)
    physics.moveX(obj, dt, level)
    physics.moveY(obj, dt, level)
end

return physics
