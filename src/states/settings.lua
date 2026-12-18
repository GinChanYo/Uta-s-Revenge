-- Settings.
--
-- Three volume sliders, fullscreen, a progress reset and Back, on a panel on
-- the right, plus a list of the controls on the left. Both sit in front of the
-- shared menu scene, so Uta keeps running while the player changes things.
--
-- The values live in the save data and are written to disk when the player
-- leaves the screen, and they are applied while the slider is being dragged,
-- so a change is heard as it is made: the master volume goes to LOVE itself,
-- the other two to the sound module.
--
-- Reset Progress asks for a second press before it does anything, so a stray
-- Enter cannot lock the level select again.
--
-- Usage:
--   local settings = Settings.new(scene, save, {
--       back = function() ... end,
--       setFullscreen = function(on) ... end,
--       resetProgress = function() ... end,
--   })

local MenuList = require("src.menulist")
local sound = require("src.sound")

local Settings = {}
Settings.__index = Settings

local CONFIRM_TIME = 3.0     -- how long Reset Progress waits for the second press

-- The left column: what a key does, and which keys do it
local CONTROLS = {
    { "Move", "A D / Arrows" },
    { "Jump", "Space / W" },
    { "Drop down", "S / Down" },
    { "Attack", "J / LMB" },
    { "Combo", "K / RMB" },
    { "Pause", "Esc" },
}
-- Both panels start a clear gap below the title. The controls panel is kept
-- short enough to end above Uta's head, which is at about y 124.
local PANELS_Y = 46
local CONTROLS_X = 12
local CONTROLS_Y = PANELS_Y
local CONTROLS_WIDTH = 128
local CONTROLS_LINE = 11

function Settings.new(scene, save, actions)
    local self = setmetatable({}, Settings)

    self.scene = scene
    self.save = save
    self.actions = actions
    self.confirmTimer = 0

    local volume = save.data.volume

    -- One slider per volume, each applied as it moves. The menu's own tick
    -- is the effects volume being demonstrated, which is why the effects
    -- slider is the one that can be judged by ear while it is dragged.
    local function volumeSlider(label, key)
        return {
            label = label,
            slider = {
                get = function() return volume[key] end,
                set = function(value)
                    volume[key] = value
                    if key == "master" then
                        love.audio.setVolume(value)
                    else
                        sound:setVolumes(volume.music, volume.effects)
                    end
                end,
            },
        }
    end

    self.resetItem = {
        label = "Reset Progress",
        action = function() self:pressReset() end,
    }

    self.list = MenuList.new({
        volumeSlider("Master", "master"),
        volumeSlider("Music", "music"),
        volumeSlider("Effects", "effects"),
        {
            label = "Fullscreen",
            value = function() return save.data.fullscreen and "On" or "Off" end,
            action = function()
                save.data.fullscreen = not save.data.fullscreen
                actions.setFullscreen(save.data.fullscreen)
            end,
        },
        self.resetItem,
        { label = "Back", action = function() self:leave() end },
    }, { width = 140, y = PANELS_Y })

    return self
end

-- First press asks, the second one resets
function Settings:pressReset()
    if self.confirmTimer > 0 then
        self.confirmTimer = 0
        self.resetItem.label = "Reset Progress"
        self.actions.resetProgress()
        self.list:showHint("Progress reset")
    else
        self.confirmTimer = CONFIRM_TIME
        self.resetItem.label = "Press again to reset"
    end
end

-- Writes the settings and goes back to the main menu
function Settings:leave()
    self.confirmTimer = 0
    self.resetItem.label = "Reset Progress"
    self.save:write()
    self.actions.back()
end

function Settings:update(dt)
    self.scene:update(dt)
    self.list:update(dt)

    if self.confirmTimer > 0 then
        self.confirmTimer = self.confirmTimer - dt
        if self.confirmTimer <= 0 then
            self.resetItem.label = "Reset Progress"
        end
    end
end

function Settings:keypressed(key)
    if key == "escape" then
        self:leave()
    else
        self.list:keypressed(key)
    end
end

function Settings:mousemoved(x, y)
    self.list:mousemoved(x, y)
end

function Settings:mousepressed(x, y, button)
    self.list:mousepressed(x, y, button)
end

function Settings:mousereleased()
    self.list:mousereleased()
end

function Settings:drawControls()
    local font = self.list.font
    -- No heading: the list explains itself, and a heading would push the
    -- panel down onto Uta's head
    local height = #CONTROLS * CONTROLS_LINE + 7

    love.graphics.setColor(0.08, 0.04, 0.07, 0.85)
    love.graphics.rectangle("fill", CONTROLS_X, CONTROLS_Y, CONTROLS_WIDTH, height)
    local red = MenuList.RED
    love.graphics.setColor(red[1], red[2], red[3], 0.8)
    love.graphics.rectangle("line", CONTROLS_X + 0.5, CONTROLS_Y + 0.5,
        CONTROLS_WIDTH - 1, height - 1)

    love.graphics.setFont(font)

    for i, line in ipairs(CONTROLS) do
        local y = CONTROLS_Y + 3 + (i - 1) * CONTROLS_LINE
        love.graphics.setColor(0.85, 0.80, 0.78)
        love.graphics.print(line[1], CONTROLS_X + 6, y)
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf(line[2], CONTROLS_X, y, CONTROLS_WIDTH - 6, "right")
    end
end

function Settings:draw()
    self.scene:draw()
    self:drawControls()
    self.list:draw()
end

return Settings
