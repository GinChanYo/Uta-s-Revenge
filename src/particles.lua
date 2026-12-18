-- Particles.
--
-- A plain list of small moving dots rather than LOVE's particle system: it
-- needs no textures, every value is readable in one place and the whole thing
-- is about as much code either way.
--
-- A level owns one of these and draws it in world coordinates, so particles
-- scroll with everything else. The kanji flashes from the asset pack are a
-- different thing and are drawn in screen coordinates later.
--
-- Usage:
--   self.particles = Particles.new()
--   self.particles:sparks(x, y, direction)
--   self.particles:update(dt)
--   self.particles:draw()

local Particles = {}
Particles.__index = Particles

local GRAVITY = 220       -- lighter than the world gravity, dust should float

function Particles.new()
    local self = setmetatable({}, Particles)
    self.list = {}
    return self
end

-- One particle. Everything else in this file is a preset for this.
function Particles:add(options)
    table.insert(self.list, {
        x = options.x,
        y = options.y,
        vx = options.vx or 0,
        vy = options.vy or 0,
        life = options.life or 0.4,
        maxLife = options.life or 0.4,
        size = options.size or 1,
        color = options.color or { 1, 1, 1 },
        gravity = options.gravity or GRAVITY,
        drag = options.drag or 0,
        fade = options.fade ~= false,   -- shrink and fade out by default
    })
end

function Particles:clear()
    self.list = {}
end

function Particles:count()
    return #self.list
end

-- Random helper, kept short because the presets below use it constantly
local function between(low, high)
    return low + math.random() * (high - low)
end

-- A hit landed: a burst of bright sparks thrown away from the impact.
-- direction is 1 when the hit came from the left, -1 from the right.
function Particles:sparks(x, y, direction)
    for _ = 1, 10 do
        self:add({
            x = x, y = y,
            vx = between(20, 90) * direction,
            vy = between(-70, 30),
            life = between(0.15, 0.35),
            size = between(1, 2),
            color = { 1, between(0.8, 1), between(0.4, 0.7) },
        })
    end
end

-- Something died: heavy drops that fall and stick around a little longer
function Particles:blood(x, y, direction)
    for _ = 1, 14 do
        self:add({
            x = x, y = y,
            vx = between(10, 70) * direction * (math.random() < 0.3 and -0.5 or 1),
            vy = between(-90, -10),
            life = between(0.4, 0.8),
            size = between(1, 2),
            color = { between(0.5, 0.8), 0.05, 0.1 },
            gravity = 400,
        })
    end
end

-- Feet hitting the ground: a low, wide puff to both sides
function Particles:dust(x, y)
    for _ = 1, 8 do
        self:add({
            x = x + between(-4, 4), y = y,
            vx = between(-35, 35),
            vy = between(-25, -5),
            life = between(0.2, 0.45),
            size = between(1, 2),
            color = { 0.75, 0.72, 0.65 },
            gravity = 40,
            drag = 3,
        })
    end
end

-- Something otherworldly: motes that drift upward and hang in the air.
-- Gravity is reversed, so they rise instead of falling, and they live long
-- enough to still be there while a line of dialogue is read. Used around Uta
-- when her family's will picks her back up in the shogun's duel.
--
-- They are warm gold rather than white. White was the first try and it was
-- the wrong choice twice over: the ground there is moonlit snow and the level
-- already has white snowflakes drifting across it, so the motes read as more
-- weather. The gold is the colour her family's name is written in on the
-- dialogue box, which ties the two together.
function Particles:spirit(x, y, spread)
    spread = spread or 10
    for _ = 1, 7 do
        self:add({
            x = x + between(-spread, spread),
            y = y + between(-4, 6),
            vx = between(-6, 6),
            vy = between(-18, -6),
            life = between(0.8, 1.8),
            size = between(1, 2),
            color = { 1, between(0.88, 0.97), between(0.55, 0.75) },
            gravity = -14,
            drag = 1.2,
        })
    end
end

-- A sword hitting the ground, or anything that should smoulder: slow smoke
-- that drifts upward and thins out
function Particles:smoke(x, y)
    for _ = 1, 6 do
        self:add({
            x = x + between(-3, 3), y = y,
            vx = between(-12, 12),
            vy = between(-30, -12),
            life = between(0.5, 1.0),
            size = between(1, 3),
            color = { 0.6, 0.6, 0.62 },
            gravity = -10,      -- smoke rises
            drag = 1.5,
        })
    end
end

function Particles:update(dt)
    -- Walk backwards so particles can be removed while iterating
    for index = #self.list, 1, -1 do
        local p = self.list[index]

        p.life = p.life - dt
        if p.life <= 0 then
            table.remove(self.list, index)
        else
            p.vy = p.vy + p.gravity * dt
            if p.drag > 0 then
                local slowdown = math.max(0, 1 - p.drag * dt)
                p.vx = p.vx * slowdown
                p.vy = p.vy * slowdown
            end
            p.x = p.x + p.vx * dt
            p.y = p.y + p.vy * dt
        end
    end
end

function Particles:draw()
    for _, p in ipairs(self.list) do
        local amountLeft = p.life / p.maxLife
        local alpha = p.fade and amountLeft or 1
        local size = p.fade and math.max(1, p.size * amountLeft) or p.size

        love.graphics.setColor(p.color[1], p.color[2], p.color[3], alpha)
        -- Whole pixels, like everything else that is drawn in the world
        love.graphics.rectangle("fill", math.floor(p.x), math.floor(p.y), size, size)
    end
    love.graphics.setColor(1, 1, 1, 1)
end

return Particles
