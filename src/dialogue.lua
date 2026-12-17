-- Dialogue box.
--
-- Shows lines one at a time at the bottom of the screen, typed out letter by
-- letter. A line can pause the game or let it carry on: the intro and the
-- boss conversation stop everything, the shouts between waves do not.
--
-- The first key press finishes typing the current line instantly, the second
-- moves on to the next one. That way a player who reads quickly is never kept
-- waiting, and nobody skips a line by accident.
--
-- Usage:
--   dialogue:say("Some line", { pause = true })
--   dialogue:update(dt)
--   dialogue:draw(screenWidth, screenHeight)
--   dialogue:keypressed()   -- returns true when it used the key

local Dialogue = {}
Dialogue.__index = Dialogue

local LETTERS_PER_SECOND = 38
local MAX_LINES = 3            -- how many text lines fit in the box
local LINE_HEIGHT = 12         -- matches the 10 px font
local PADDING = 5
local SPEAKER_HEIGHT = 0       -- no portraits, the speaker is always Uta for now

function Dialogue.new(font)
    local self = setmetatable({}, Dialogue)

    self.font = font
    self.queue = {}            -- lines waiting to be shown
    self.current = nil         -- { text = , pause = , wrapped = { } }
    self.visibleLetters = 0
    self.boxWidth = 0

    return self
end

-- Add a line to the queue. options.pause stops the game while it is up.
function Dialogue:say(text, options)
    options = options or {}
    table.insert(self.queue, { text = text, pause = options.pause == true })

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
end

-- Move on to the next line, or close the box when there is nothing left
function Dialogue:advance()
    self.current = table.remove(self.queue, 1)
    self.visibleLetters = 0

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
-- Returns true when the press was used, so the game can ignore it.
function Dialogue:keypressed()
    if not self.current then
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
    if not self.current then
        return
    end

    if not self:isFullyTyped() then
        self.visibleLetters = math.min(
            self:totalLetters(),
            self.visibleLetters + LETTERS_PER_SECOND * dt
        )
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

function Dialogue:draw(screenWidth, screenHeight)
    if not self.current then
        return
    end

    local boxHeight = MAX_LINES * LINE_HEIGHT + PADDING * 2 + SPEAKER_HEIGHT
    local boxY = screenHeight - boxHeight - 4
    local boxX = 4
    local boxWidth = screenWidth - 8
    local textWidth = boxWidth - PADDING * 2

    -- Wrap once, the first time this line is drawn
    if not self.current.wrapped then
        self.current.wrapped = self:wrap(self.current.text, textWidth)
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

    -- A small marker when the line is done and waiting for the player
    if self:isFullyTyped() then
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
