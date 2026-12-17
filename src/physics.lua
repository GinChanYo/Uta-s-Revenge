-- Shared physics helpers.
-- This file is not a class: it is a set of plain functions used by Uta, the
-- satyrs and the boss, so the movement code is written only once while each
-- class stays independent.
--
-- Any table passed in here is expected to have:
--   x, y      top left corner of the body
--   w, h      size of the body
--   vx, vy    velocity in pixels per second
--   onGround  set by this file every frame
--
-- A level is expected to have:
--   width      how far the level extends to the right
--   groundY    the y of the ground line
--   platforms  optional list of { x = , y = , w = , h = }, landed on from above only

local physics = {}

physics.GRAVITY = 600   -- pixels per second squared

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

-- Speed up the fall. Called every frame before moving.
function physics.applyGravity(obj, dt)
    obj.vy = obj.vy + physics.GRAVITY * dt
end

-- Move horizontally and stay inside the level
function physics.moveX(obj, dt, level)
    obj.x = obj.x + obj.vx * dt

    if level then
        if obj.x < 0 then
            obj.x = 0
        elseif obj.x + obj.w > level.width then
            obj.x = level.width - obj.w
        end
    end
end

-- Move vertically and land on the ground line or on top of a platform.
-- There are no walls and no ceilings: a body is only ever stopped from above.
function physics.moveY(obj, dt, level)
    local previousBottom = obj.y + obj.h

    obj.y = obj.y + obj.vy * dt
    obj.onGround = false

    if not level then
        return
    end

    -- The main ground line
    if obj.y + obj.h >= level.groundY then
        obj.y = level.groundY - obj.h
        obj.vy = 0
        obj.onGround = true
        return
    end

    -- Platforms: only land when falling onto the top edge
    if level.platforms then
        for _, p in ipairs(level.platforms) do
            local falling = obj.vy >= 0
            local wasAbove = previousBottom <= p.y
            local isInside = physics.boxesOverlap(obj.x, obj.y, obj.w, obj.h, p.x, p.y, p.w, p.h)

            if falling and wasAbove and isInside then
                obj.y = p.y - obj.h
                obj.vy = 0
                obj.onGround = true
                return
            end
        end
    end
end

-- Gravity plus both movement axes, the usual call for one entity per frame
function physics.update(obj, dt, level)
    physics.applyGravity(obj, dt)
    physics.moveX(obj, dt, level)
    physics.moveY(obj, dt, level)
end

return physics
