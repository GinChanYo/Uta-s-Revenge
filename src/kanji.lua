-- Kanji flashes.
--
-- The one piece of flourish in the game: a kanji slams onto the screen when
-- something worth marking happens. Two of them are used, both from the
-- assets/Effects pack:
--   zan   斬 "cut", red          -- a combo lands
--   metsu 滅 "annihilation", with a crossed slash behind it -- a boss dies
--
-- Each file in that pack is one 1440x720 sheet: eighteen 240x240 frames in a
-- grid six across and three down, read left to right. The slash flies in over
-- the first four frames, the character lands, and the last five fade it out,
-- so the whole thing is a complete effect and nothing here has to fade it.
--
-- These are drawn in screen coordinates, not world ones. A flash is a thing
-- the game says to the player rather than a thing in the scene, so it does not
-- scroll with the camera: it is placed once, over whatever caused it, and
-- stays put while it plays. The level converts the world point for it.
--
-- One of each kind at a time. A second combo flash while one is still on
-- screen replaces it rather than stacking, because two of these on top of
-- each other is unreadable, and the newer hit is the one worth showing.
--
-- Usage:
--   self.kanji = Kanji.new()
--   self.kanji:play("zan", screenX, screenY)
--   self.kanji:update(dt)
--   self.kanji:draw()

local Animation = require("src.animation")

local Kanji = {}
Kanji.__index = Kanji

local FOLDER = "assets/Effects/"
local FRAME_SIZE = 240
local FRAME_COUNT = 18
local FPS = 20                 -- 18 frames, so a flash lasts 0.9 s

-- The art is drawn for a much larger screen than this one: at full size one
-- frame is taller than the whole 320x180 canvas. At 0.3 the character stands
-- about 45 px tall, which reads clearly over a fight without covering it.
-- The runner is the reason it is not larger: a kanji that hid the next gap
-- would cost the player the run.
local SCALE = 0.3

local FILES = {
    zan = "01-zan.png",
    metsu = "03-metsu-impact.png",
}

-- Loaded once and shared by every level
local sheets = {}
local function sheet(name)
    if not sheets[name] then
        sheets[name] = love.graphics.newImage(FOLDER .. FILES[name])
    end
    return sheets[name]
end

function Kanji.new()
    local self = setmetatable({}, Kanji)

    self.animations = {}
    for name in pairs(FILES) do
        self.animations[name] = Animation.new(sheet(name), FRAME_SIZE, FRAME_SIZE,
            { count = FRAME_COUNT, fps = FPS, loop = false })
    end

    -- { name = , x = , y = } for the one flash on screen, or nil
    self.current = nil

    return self
end

-- x, y are screen coordinates: the middle of where the character should sit
function Kanji:play(name, x, y)
    if not FILES[name] then
        return
    end

    local animation = self.animations[name]
    animation:reset()
    self.current = { name = name, x = x, y = y }
end

function Kanji:isPlaying()
    return self.current ~= nil
end

function Kanji:clear()
    self.current = nil
end

function Kanji:update(dt)
    if not self.current then
        return
    end

    local animation = self.animations[self.current.name]
    animation:update(dt)
    if animation:isFinished() then
        self.current = nil
    end
end

function Kanji:draw()
    if not self.current then
        return
    end

    love.graphics.setColor(1, 1, 1)
    self.animations[self.current.name]:draw(
        self.current.x, self.current.y, 1,
        FRAME_SIZE / 2, FRAME_SIZE / 2, SCALE)
end

return Kanji
