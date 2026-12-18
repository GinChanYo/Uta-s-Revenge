-- Game.
--
-- Runs one level at a time with the HUD and the dialogue box, and owns
-- everything around the level itself:
--   - a fade from black when a level starts and to black when it ends
--   - the pause menu on Escape: Resume / Restart / Main Menu
--   - the death screen: YOU DIED, then Retry / Main Menu
--   - "LEVEL CLEARED" and moving on
--
-- Two modes:
--   story   New Game: the levels follow each other; beating the last one
--           finishes the story, which unlocks the level select
--   single  one level picked in the level select; clearing it goes back there
--
-- A level can ask for a quick restart (the runner): a death fades straight
-- into the same level again, no menu, and the attempt number goes up. The
-- level gets the attempt number, so it can skip its opening line on retries.
--
-- The level list comes from main.lua, so this file does not require any
-- level. Levels that are not built yet have no create function, and the story
-- stops in front of them and returns to the menu.
--
-- Usage:
--   local game = Game.new(ui, levels, 1, "story", {
--       toMenu = function() ... end,
--       toLevelSelect = function() ... end,
--       storyFinished = function() ... end,
--   })

local Player = require("src.player")
local Dialogue = require("src.dialogue")
local MenuList = require("src.menulist")
local sound = require("src.sound")

local Game = {}
Game.__index = Game

local SCREEN_WIDTH = 320
local SCREEN_HEIGHT = 180

local FADE_TIME = 0.5
local DEATH_DELAY = 1.0        -- the death plays out before the menu comes up
local CLEARED_TIME = 1.6       -- how long "LEVEL CLEARED" stays before the fade

-- ui       the HUD, shared with main.lua; its font is used for the dialogue box
-- levels   { { name =, available =, create = function(player, dialogue, attempt) }, ... }
-- index    the level to start with
-- mode     "story" or "single"
-- actions  toMenu, toLevelSelect, storyFinished
function Game.new(ui, levels, index, mode, actions)
    local self = setmetatable({}, Game)

    self.ui = ui
    self.levels = levels
    self.mode = mode
    self.actions = actions

    self.bigFont = love.graphics.newFont("assets/Font/PixelifySans-Bold.ttf", 24, "mono")
    self.bigFont:setFilter("nearest", "nearest")

    self.pauseList = MenuList.new({
        { label = "Resume", action = function() self:resume() end },
        { label = "Restart", action = function() self:fadeOut(function() self:retry() end) end },
        { label = "Main Menu", action = function() self:fadeOut(actions.toMenu) end },
    }, { center = true })

    self.deathList = MenuList.new({
        { label = "Retry", action = function() self:fadeOut(function() self:retry() end) end },
        { label = "Main Menu", action = function() self:fadeOut(actions.toMenu) end },
    }, { center = true, y = 92 })

    self:start(index)
    return self
end

-- Builds the level fresh, so Retry and Restart really start over.
-- attempt counts the tries at this level, starting at 1.
function Game:start(index, attempt)
    self.index = index
    self.attempt = attempt or 1

    -- Nothing from the level that just ended may be left sounding: the
    -- runner's footsteps and the babble under a line are driven frame by
    -- frame by a level that is about to be thrown away
    sound:stopLoops()
    self.dialogue = Dialogue.new(self.ui.font)
    self.player = Player.new(0, 0)
    self.level = self.levels[index].create(self.player, self.dialogue, self.attempt)
    self.level.attempt = self.attempt

    -- playing / paused / cleared / dying / dead
    self.phase = "playing"
    self.phaseTimer = 0

    -- The fade: 1 is fully black. It always runs from black on a new level.
    self.fade = 1
    self.fadeDirection = -1
    self.afterFade = nil

    self.pauseList.selected = 1
    self.deathList.selected = 1

    -- The sting that opens a level. Not on a retry: the runner is restarted
    -- every few seconds and a three second fanfare over each attempt would
    -- be the loudest thing in the game.
    if self.attempt == 1 then
        sound:play("game_start")
    end
end

-- The same level again, as the next attempt
function Game:retry()
    self:start(self.index, self.attempt + 1)
end

-- The pause menu, and the two ways out of it that do not resume the game.
-- Everything that was sounding is held exactly where it is, so a pause in the
-- middle of his draw does not cost the player the sound of it.
function Game:pause()
    self.phase = "paused"
    self.pauseList.selected = 1
    sound:pauseAll()
end

function Game:resume()
    self.phase = "playing"
    sound:resumeAll()
end

-- Fades to black, then runs the given function
function Game:fadeOut(after)
    if self.fadeDirection == 1 then
        return                  -- already leaving, a second press changes nothing
    end

    -- Leaving from the pause menu: whatever was held is let go first, so no
    -- Source is left paused for the next level to pick up mid sample
    sound:resumeAll()
    self.fadeDirection = 1
    self.afterFade = after
end

-- What happens after LEVEL CLEARED
function Game:levelCleared()
    if self.mode == "single" then
        self.actions.toLevelSelect()
        return
    end

    local nextLevel = self.levels[self.index + 1]
    if not nextLevel then
        -- That was the last one: the story is over
        self.actions.storyFinished()
    elseif nextLevel.available then
        self:start(self.index + 1)
    else
        -- The next level is not built yet
        self.actions.toMenu()
    end
end

function Game:update(dt)
    -- The fade runs in every phase, even while paused, so leaving from the
    -- pause menu still fades out
    if self.fadeDirection ~= 0 then
        self.fade = self.fade + self.fadeDirection * dt / FADE_TIME
        if self.fade <= 0 then
            self.fade = 0
            self.fadeDirection = 0
        elseif self.fade >= 1 then
            self.fade = 1
            self.fadeDirection = 0
            local after = self.afterFade
            self.afterFade = nil
            if after then
                after()
                return
            end
        end
    end

    if self.phase == "paused" then
        self.pauseList:update(dt)
        return
    end

    -- Behind the death and clear screens the world keeps moving
    self.level:update(dt)

    if self.phase == "playing" then
        if self.level.state == "won" then
            self.phase = "cleared"
            self.phaseTimer = CLEARED_TIME
            sound:stopLoops()
            sound:play("level_complete")
        elseif self.level.state == "lost" then
            self.phase = "dying"
            self.phaseTimer = DEATH_DELAY
        end
    elseif self.phase == "cleared" then
        self.phaseTimer = self.phaseTimer - dt
        if self.phaseTimer <= 0 then
            self:fadeOut(function() self:levelCleared() end)
        end
    elseif self.phase == "dying" then
        self.phaseTimer = self.phaseTimer - dt
        if self.phaseTimer <= 0 then
            if self.level.quickRestart then
                -- Straight back in: the phase stays "dying" until the fade
                -- has finished and retry() builds the level again
                self.phaseTimer = math.huge
                self:fadeOut(function() self:retry() end)
            else
                self.phase = "dead"
                -- The level's music gives way to the sting, so a retry
                -- starts its track again from the top
                sound:stopLoops()
                sound:stopMusic(0.5)
                sound:play("game_over")
            end
        end
    elseif self.phase == "dead" then
        self.deathList:update(dt)
    end
end

-- The keys Uta listens to while the level is running
function Game:playKey(key)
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

function Game:keypressed(key)
    -- Nothing reacts while the screen is fading
    if self.fadeDirection ~= 0 then
        return
    end

    if self.phase == "playing" or self.phase == "cleared" then
        if key == "escape" and self.phase == "playing" then
            self:pause()
        else
            self:playKey(key)
        end
    elseif self.phase == "paused" then
        if key == "escape" then
            self:resume()
        else
            self.pauseList:keypressed(key)
        end
    elseif self.phase == "dead" then
        self.deathList:keypressed(key)
    end
end

function Game:mousemoved(x, y)
    if self.phase == "paused" then
        self.pauseList:mousemoved(x, y)
    elseif self.phase == "dead" then
        self.deathList:mousemoved(x, y)
    end
end

function Game:mousepressed(x, y, button)
    if self.fadeDirection ~= 0 then
        return
    end

    if self.phase == "paused" then
        self.pauseList:mousepressed(x, y, button)
    elseif self.phase == "dead" then
        self.deathList:mousepressed(x, y, button)
    elseif self.phase == "playing" then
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
end

-- Darkens the game behind a menu
local function dim(alpha)
    love.graphics.setColor(0, 0, 0, alpha)
    love.graphics.rectangle("fill", 0, 0, SCREEN_WIDTH, SCREEN_HEIGHT)
end

function Game:draw()
    self.level:draw()
    self.ui:draw(self.level, SCREEN_WIDTH, SCREEN_HEIGHT)
    -- The dialogue box grows up from the bottom, so it is told about a
    -- shorter screen while the boss bar is using the bottom of the real one
    self.dialogue:draw(SCREEN_WIDTH,
        SCREEN_HEIGHT - self.ui:bottomReserved(self.level))

    love.graphics.setFont(self.bigFont)
    if self.phase == "paused" then
        dim(0.5)
        MenuList.printOutlined("Paused", 0, 34, SCREEN_WIDTH, { 1, 1, 1 })
        self.pauseList:draw()
    elseif self.phase == "dead" then
        dim(0.55)
        MenuList.printOutlined("YOU DIED", 0, 52, SCREEN_WIDTH, MenuList.RED)
        self.deathList:draw()
    elseif self.phase == "cleared" then
        MenuList.printOutlined("LEVEL CLEARED", 0, 70, SCREEN_WIDTH, { 1, 1, 1 })
    end

    if self.fade > 0 then
        dim(self.fade)
    end
    love.graphics.setColor(1, 1, 1)
end

return Game
