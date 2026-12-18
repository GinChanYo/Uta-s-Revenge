-- Uta's Revenge
-- Entry point. It opens the window, draws everything through a low resolution
-- canvas and passes the LOVE callbacks on to whichever state is current: the
-- main menu, the settings, the level select or the game.
--
-- A state is any table with update(dt), draw() and keypressed(key); the mouse
-- callbacks are optional. Mouse positions are converted to canvas pixels here,
-- so no state has to know about the window scale.
--
-- This file is also where the states are wired together: each state gets
-- plain functions to call ("go back", "start level 2"), so no state needs to
-- require another one.

local Level1 = require("src.levels.level1")
local Level2 = require("src.levels.level2")
local Level3 = require("src.levels.level3")
local UI = require("src.ui")
local Save = require("src.save")
local MenuScene = require("src.menuscene")
local sound = require("src.sound")
local Menu = require("src.states.menu")
local Settings = require("src.states.settings")
local LevelSelect = require("src.states.levelselect")
local Game = require("src.states.game")
local Credits = require("src.states.credits")

-- Everything is drawn at 320x180 and scaled up by a whole number, so pixel
-- art stays crisp. In the 1280x720 window that's x4 exactly; in fullscreen
-- the biggest whole scale that fits is used and the rest is letterboxed.
local CANVAS_WIDTH = 320
local CANVAS_HEIGHT = 180

local FADE_IN_TIME = 0.4        -- coming back to the menu from a level

local canvas
local scale = 4
local offsetX = 0
local offsetY = 0

local state                     -- the state that gets every callback
local fadeIn = 0                -- a black overlay that clears on its own

local save
local ui
local scene                     -- shared by the menu, settings and level select
local menu, settings, levelSelect

-- The three levels in story order. A level without create isn't built yet:
-- the level select shows it greyed out and the story stops in front of it.
local LEVELS = {
    {
        name = "I. Ambush",
        create = function(player, dialogue) return Level1.new(player, dialogue) end,
    },
    {
        name = "II. The Run",
        create = function(player, dialogue, attempt) return Level2.new(player, dialogue, attempt) end,
    },
    {
        name = "III. The Shogun",
        create = function(player, dialogue, attempt) return Level3.new(player, dialogue, attempt) end,
    },
}
for _, level in ipairs(LEVELS) do
    level.available = level.create ~= nil
end

-- Works out the scale and the letterbox for the current window size
local function updateScale()
    local windowWidth, windowHeight = love.graphics.getDimensions()
    scale = math.max(1, math.floor(math.min(windowWidth / CANVAS_WIDTH, windowHeight / CANVAS_HEIGHT)))
    offsetX = math.floor((windowWidth - CANVAS_WIDTH * scale) / 2)
    offsetY = math.floor((windowHeight - CANVAS_HEIGHT * scale) / 2)
end

-- "desktop" fullscreen keeps the monitor's own resolution; leaving it brings
-- the window back to the size set in conf.lua
local function setFullscreen(on)
    love.window.setFullscreen(on, "desktop")
    updateScale()
end

-- Window pixels to canvas pixels
local function toCanvas(x, y)
    return (x - offsetX) / scale, (y - offsetY) / scale
end

local openMenu, openSettings, openLevelSelect, startGame, openCredits

function openMenu(fromGame)
    state = menu
    -- The same theme runs over the menu, the settings and the level select;
    -- playMusic leaves a track that's already playing alone, so moving
    -- between those screens doesn't restart it
    sound:playMusic("main_menu", { fade = 0.8 })
    if fromGame then
        fadeIn = 1
    end

    -- The first visit after finishing the story shows the padlock opening
    if save.data.storyFinished and not save.data.unlockSeen then
        menu:unlock()
        save.data.unlockSeen = true
        save:write()
    end
end

-- The end of the story: the credits roll, then the menu, where the padlock
-- over Select Level plays its opening
function openCredits()
    state = Credits.new(ui, function() openMenu(true) end)
    -- The credits have their own track, faded up under the scroll
    sound:playMusic("credits", { fade = 1.5 })
    fadeIn = 1
end

function openSettings()
    state = settings
    sound:playMusic("main_menu", { fade = 0.8 })
end

function openLevelSelect(fromGame)
    state = levelSelect
    sound:playMusic("main_menu", { fade = 0.8 })
    if fromGame then
        fadeIn = 1
    end
end

-- mode is "story" for New Game, "single" for a level picked in the select
function startGame(index, mode)
    state = Game.new(ui, LEVELS, index, mode, {
        toMenu = function() openMenu(true) end,
        toLevelSelect = function() openLevelSelect(true) end,
        storyFinished = function()
            save.data.storyFinished = true
            save:write()
            openCredits()
        end,
    })
end

function love.load()
    -- Print debug lines immediately instead of buffering them
    io.stdout:setvbuf("no")

    -- Keep pixel art sharp instead of blurry when it's scaled up
    love.graphics.setDefaultFilter("nearest", "nearest")

    canvas = love.graphics.newCanvas(CANVAS_WIDTH, CANVAS_HEIGHT)

    save = Save.new()
    -- Every file plays through this one object; it holds nothing until now
    sound:load()
    sound:setVolumes(save.data.volume.music, save.data.volume.effects)
    love.audio.setVolume(save.data.volume.master)
    if save.data.fullscreen then
        setFullscreen(true)
    end
    updateScale()

    ui = UI.new()
    scene = MenuScene.new()

    -- Locked until the story is finished; when it has just been finished,
    -- openMenu plays the padlock opening instead
    menu = Menu.new(scene, {
        newGame = function() startGame(1, "story") end,
        selectLevel = function() openLevelSelect() end,
        settings = openSettings,
        quit = love.event.quit,
    }, { levelSelectLocked = not save.data.unlockSeen })

    settings = Settings.new(scene, save, {
        back = function() openMenu() end,
        setFullscreen = setFullscreen,
        resetProgress = function()
            save:resetProgress()
            menu:setLocked(true)
        end,
    })

    levelSelect = LevelSelect.new(scene, LEVELS, {
        play = function(index) startGame(index, "single") end,
        back = function() openMenu() end,
    })

    openMenu()
end

function love.update(dt)
    -- A long frame, for example after dragging the window, must not teleport
    -- anyone through the floor
    dt = math.min(dt, 1 / 30)

    -- The music fades run in every state, including while the game is paused
    sound:update(dt)

    if fadeIn > 0 then
        fadeIn = math.max(0, fadeIn - dt / FADE_IN_TIME)
    end

    state:update(dt)
end

function love.draw()
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0.07, 0.07, 0.10)

    state:draw()

    if fadeIn > 0 then
        love.graphics.setColor(0, 0, 0, fadeIn)
        love.graphics.rectangle("fill", 0, 0, CANVAS_WIDTH, CANVAS_HEIGHT)
    end

    love.graphics.setCanvas()

    love.graphics.clear(0, 0, 0)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(canvas, offsetX, offsetY, 0, scale, scale)
end

function love.keypressed(key)
    state:keypressed(key)
end

-- Every mouse callback does the same two things: skip it if the state does
-- not care, and hand on canvas pixels instead of window ones. Written out
-- three times that conversion is three places to forget it.
local function forwardMouse(name, x, y, button)
    local handler = state[name]
    if handler then
        local cx, cy = toCanvas(x, y)
        handler(state, cx, cy, button)
    end
end

function love.mousepressed(x, y, button)
    forwardMouse("mousepressed", x, y, button)
end

function love.mousereleased(x, y, button)
    forwardMouse("mousereleased", x, y, button)
end

function love.mousemoved(x, y)
    forwardMouse("mousemoved", x, y)
end

-- Closing the window keeps a volume change that wasn't saved yet
function love.quit()
    save:write()
end
