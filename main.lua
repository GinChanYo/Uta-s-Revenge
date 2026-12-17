-- Uta's Revenge
-- Entry point. It opens the window, draws everything through a low resolution
-- canvas and passes the LOVE callbacks on to whichever state is current: the
-- main menu or the game.
--
-- A state is any table with update(dt), draw() and keypressed(key); the mouse
-- callbacks are optional. Mouse positions are converted to canvas pixels here,
-- so no state has to know about the window scale.
--
-- The game itself is still a temporary state in this file that runs level 1
-- directly; src/states/game.lua replaces it in a later step.

local Player = require("src.player")
local Level1 = require("src.levels.level1")
local UI = require("src.ui")
local Dialogue = require("src.dialogue")
local Menu = require("src.states.menu")

-- 320x180 scaled by 4 fills the 1280x720 window exactly, and it is the
-- resolution the level 1 parallax layers are drawn at (they are 353x180).
local CANVAS_WIDTH = 320
local CANVAS_HEIGHT = 180
local SCALE = 4

local canvas
local offsetX = 0
local offsetY = 0

local state           -- the state that gets every callback
local ui              -- shared, it owns the font the dialogue box uses too

-- Window pixels to canvas pixels
local function toCanvas(x, y)
    return (x - offsetX) / SCALE, (y - offsetY) / SCALE
end

local openMenu, startGame

-- Temporary game state: level 1 with the HUD and the dialogue box, and the
-- keys routed to Uta. Escape goes back to the menu, R restarts.
local function newPlayState()
    local play = {}

    local function start()
        play.dialogue = Dialogue.new(ui.font)
        play.player = Player.new(0, 0)
        play.level = Level1.new(play.player, play.dialogue)
    end
    start()

    function play:update(dt)
        self.level:update(dt)
    end

    function play:draw()
        local level = self.level
        level:draw()
        ui:draw(level, CANVAS_WIDTH)
        self.dialogue:draw(CANVAS_WIDTH, CANVAS_HEIGHT)

        if level.state ~= "playing" then
            love.graphics.setFont(ui.font)
            local text = level.state == "won" and "LEVEL CLEARED" or "YOU DIED"
            love.graphics.setColor(1, 1, 1)
            love.graphics.printf(text, 0, 74, CANVAS_WIDTH, "center")
            love.graphics.printf("press R", 0, 86, CANVAS_WIDTH, "center")
        end
    end

    function play:keypressed(key)
        if key == "escape" then
            openMenu()
            return
        elseif key == "r" then
            start()
            return
        end

        -- The dialogue box gets first refusal on every key
        if self.dialogue:isActive() and self.dialogue:keypressed() then
            return
        end

        local player = self.player
        if self.level.controlLocked or not player.alive then
            return
        end

        if key == "space" or key == "up" or key == "w" then
            player:jump()
        elseif key == "down" or key == "s" then
            player:releaseGrip()
        elseif key == "j" then
            player:attack()
        elseif key == "k" then
            player:combo()
        end
    end

    function play:mousepressed(x, y, button)
        local player = self.player
        if self.level.controlLocked or not player.alive then
            return
        end

        if button == 1 then
            player:attack()
        elseif button == 2 then
            player:combo()
        end
    end

    return play
end

local menu            -- built once and kept, so returning to it loads nothing

function openMenu()
    if menu then
        state = menu
        return
    end

    menu = Menu.new({
        newGame = startGame,
        selectLevel = function() end,   -- the level select screen comes later
        settings = function() end,      -- so do the settings
        quit = love.event.quit,
    }, {
        -- Locked until saving exists and the story can be finished
        levelSelectLocked = true,
    })
    state = menu
end

function startGame()
    state = newPlayState()
end

function love.load()
    -- Print debug lines immediately instead of buffering them
    io.stdout:setvbuf("no")

    -- Keep pixel art sharp instead of blurry when it is scaled up
    love.graphics.setDefaultFilter("nearest", "nearest")

    canvas = love.graphics.newCanvas(CANVAS_WIDTH, CANVAS_HEIGHT)

    local windowWidth, windowHeight = love.graphics.getDimensions()
    offsetX = math.floor((windowWidth - CANVAS_WIDTH * SCALE) / 2)
    offsetY = math.floor((windowHeight - CANVAS_HEIGHT * SCALE) / 2)

    ui = UI.new()
    openMenu()
end

function love.update(dt)
    -- A long frame, for example after dragging the window, must not teleport
    -- anyone through the floor
    dt = math.min(dt, 1 / 30)

    state:update(dt)
end

function love.draw()
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0.07, 0.07, 0.10)

    state:draw()

    love.graphics.setCanvas()

    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(canvas, offsetX, offsetY, 0, SCALE, SCALE)
end

function love.keypressed(key)
    state:keypressed(key)
end

function love.mousepressed(x, y, button)
    if state.mousepressed then
        local cx, cy = toCanvas(x, y)
        state:mousepressed(cx, cy, button)
    end
end

function love.mousemoved(x, y)
    if state.mousemoved then
        local cx, cy = toCanvas(x, y)
        state:mousemoved(cx, cy)
    end
end
