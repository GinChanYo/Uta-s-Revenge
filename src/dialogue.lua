-- Dialogue box.
--
-- Shows lines one at a time at the bottom of the screen, typed out letter by
-- letter. A line can pause the game or let it carry on: the intro and the
-- boss conversation stop everything, the shouts between waves do not.
--
-- A line that pauses the game waits for the player: the first key press
-- finishes typing it instantly, the second moves on, so a fast reader is never
-- kept waiting and nobody skips a line by accident.
--
-- A line that does not pause the game is on a timer instead and ignores the
-- keyboard completely. These are the lines said in the middle of a fight, and
-- while they took key presses they were unreadable: any jump or swing threw
-- them away, and in the shogun's duel his taunts vanished the instant they
-- appeared. Now they type out, hold for a moment and go on their own, and the
-- key goes to the game, so fighting does not cost the player the line.
--
-- A line can name who says it. The name is drawn as a small tab sitting on
-- the top edge of the box, in that speaker's colour, so the box itself keeps
-- the same height and place in every level. Without a speaker, nothing is
-- drawn: the first two levels are Uta alone and need no label.
--
-- Usage:
--   dialogue:say("Some line", { pause = true })
--   dialogue:say("Some line", { speaker = "Uta" })
--   dialogue:update(dt)
--   dialogue:draw(screenWidth, screenHeight)
--   dialogue:keypressed()   -- returns true when it used the key

local sound = require("src.sound")

local Dialogue = {}
Dialogue.__index = Dialogue

local LETTERS_PER_SECOND = 38
local HOLD_TIME = 2.5          -- how long a line that does not pause stays up
                               -- once it has finished typing
local MAX_LINES = 3            -- the most text lines a box can hold
local LINE_HEIGHT = 14         -- matches the 12 px font
local PADDING = 5
local TAB_HEIGHT = 12          -- the speaker's name tab above the box
local TAB_PADDING = 3

-- Who may speak, and in what colour. An unknown name falls back to white.
local SPEAKER_COLORS = {
    Uta = { 0.85, 0.8, 1 },
    Shigeshige = { 1, 0.45, 0.4 },
    -- Her family, heard once and never named, in the gold of the motes
    ["???"] = { 1, 0.93, 0.68 },
}
local DEFAULT_SPEAKER_COLOR = { 1, 1, 1 }

function Dialogue.new(font)
    local self = setmetatable({}, Dialogue)

    self.font = font
    self.queue = {}            -- lines waiting to be shown
    self.current = nil         -- { text = , pause = , wrapped = { } }
    self.visibleLetters = 0
    self.holdTimer = 0         -- counts down on a line that does not pause
    self.boxWidth = 0

    return self
end

-- Add a line to the queue. options.pause stops the game while it is up,
-- options.speaker puts a name tab above the box.
function Dialogue:say(text, options)
    options = options or {}
    table.insert(self.queue, {
        text = text,
        pause = options.pause == true,
        speaker = options.speaker,
    })

    if not self.current then
        self:advance()
    end
end

function Dialogue:isActive()
    return self.current ~= nil
end

-- True when the game should hold still
function Dialogue:isPausing()
    return self.current ~= nil and self.current.pause
end

function Dialogue:clear()
    self.queue = {}
    self.current = nil
    self.visibleLetters = 0
    sound:stopLoop("dialogue_loop")
end

-- Move on to the next line, or close the box when there is nothing left
function Dialogue:advance()
    self.current = table.remove(self.queue, 1)
    self.visibleLetters = 0
    self.holdTimer = HOLD_TIME

    if self.current then
        self.current.wrapped = nil   -- wrapped on the first draw, once the width is known
    end
end

function Dialogue:totalLetters()
    return self.current and #self.current.text or 0
end

function Dialogue:isFullyTyped()
    return self.visibleLetters >= self:totalLetters()
end

-- A key press finishes the line, or moves to the next one when it is finished.
-- Returns true when the press was used, so the game can ignore it. A line that
-- does not pause the game is not the player's to dismiss: it ignores the press
-- and lets it through to the game.
function Dialogue:keypressed()
    if not self.current or not self.current.pause then
        return false
    end

    if self:isFullyTyped() then
        self:advance()
    else
        self.visibleLetters = self:totalLetters()
    end
    return true
end

function Dialogue:update(dt)
    -- The babble under a line while it is typing, the way old games talk.
    -- It is stopped the moment the line is finished, whether it finished by
    -- itself or because the player pressed a key to finish it.
    if self.current and not self:isFullyTyped() then
        sound:startLoop("dialogue_loop")
    else
        sound:stopLoop("dialogue_loop")
    end

    if not self.current then
        return
    end

    if not self:isFullyTyped() then
        self.visibleLetters = math.min(
            self:totalLetters(),
            self.visibleLetters + LETTERS_PER_SECOND * dt
        )
        return
    end

    -- Typed out. A pausing line now waits for the player; any other one holds
    -- for a moment so it can be read, and then goes by itself.
    if not self.current.pause then
        self.holdTimer = self.holdTimer - dt
        if self.holdTimer <= 0 then
            self:advance()
        end
    end
end

-- Break the text into lines that fit the box, on word boundaries
function Dialogue:wrap(text, width)
    local lines = {}
    local line = ""

    for word in text:gmatch("%S+") do
        local candidate = line == "" and word or (line .. " " .. word)
        if self.font:getWidth(candidate) <= width then
            line = candidate
        else
            table.insert(lines, line)
            line = word
        end
    end

    if line ~= "" then
        table.insert(lines, line)
    end
    return lines
end

-- The name tab, sitting on the top edge of the box
function Dialogue:drawSpeakerTab(speaker, boxX, boxY)
    local previousFont = love.graphics.getFont()
    love.graphics.setFont(self.font)

    local width = self.font:getWidth(speaker) + TAB_PADDING * 2
    local y = boxY - TAB_HEIGHT

    love.graphics.setColor(0.05, 0.05, 0.09, 0.85)
    love.graphics.rectangle("fill", boxX, y, width, TAB_HEIGHT + 1)
    love.graphics.setColor(0.75, 0.7, 0.85)
    love.graphics.rectangle("line", boxX + 0.5, y + 0.5, width - 1, TAB_HEIGHT)

    local color = SPEAKER_COLORS[speaker] or DEFAULT_SPEAKER_COLOR
    love.graphics.setColor(color)
    love.graphics.print(speaker, boxX + TAB_PADDING, y - 1)

    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(previousFont)
end

function Dialogue:draw(screenWidth, screenHeight)
    if not self.current then
        return
    end

    local boxX = 4
    local boxWidth = screenWidth - 8
    local textWidth = boxWidth - PADDING * 2

    -- Wrap once, the first time this line is drawn
    if not self.current.wrapped then
        self.current.wrapped = self:wrap(self.current.text, textWidth)
    end

    -- The box is only as tall as the line needs, and grows upward from a
    -- fixed bottom edge. A three line box painted over the scene for a one
    -- line taunt covered the two of them in the shogun's duel for no reason.
    local rows = math.max(1, math.min(MAX_LINES, #self.current.wrapped))
    local boxHeight = rows * LINE_HEIGHT + PADDING * 2
    local boxY = screenHeight - boxHeight - 4

    -- The speaker's name first, so the box's own edge is drawn over the
    -- bottom of the tab and the two read as one shape
    if self.current.speaker then
        self:drawSpeakerTab(self.current.speaker, boxX, boxY)
    end

    -- The box itself: a dark panel with a light edge
    love.graphics.setColor(0.05, 0.05, 0.09, 0.85)
    love.graphics.rectangle("fill", boxX, boxY, boxWidth, boxHeight)
    love.graphics.setColor(0.75, 0.7, 0.85)
    love.graphics.rectangle("line", boxX + 0.5, boxY + 0.5, boxWidth - 1, boxHeight - 1)

    -- The text, cut off at however many letters have been typed so far
    local previousFont = love.graphics.getFont()
    love.graphics.setFont(self.font)
    love.graphics.setColor(1, 1, 1)

    local lettersLeft = math.floor(self.visibleLetters)
    local y = boxY + PADDING
    for _, line in ipairs(self.current.wrapped) do
        if lettersLeft <= 0 then
            break
        end

        local shown = line
        if lettersLeft < #line then
            shown = line:sub(1, lettersLeft)
        end
        -- The space between two lines counts as a letter too
        lettersLeft = lettersLeft - #line - 1

        love.graphics.print(shown, boxX + PADDING, y)
        y = y + LINE_HEIGHT
    end

    -- A small marker when the line is done and waiting for the player. A line
    -- that goes on its own is not waiting for anything, so it has no marker.
    if self:isFullyTyped() and self.current.pause then
        local blink = math.floor(love.timer.getTime() * 2) % 2 == 0
        if blink then
            love.graphics.setColor(1, 1, 1)
            love.graphics.print("*", boxX + boxWidth - 9, boxY + boxHeight - LINE_HEIGHT)
        end
    end

    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(previousFont)
end

return Dialogue
