-- Heads up display.
--
-- Draws Uta's health bar, her combo meter, the enemy counter and, during the
-- boss fight, the boss bar across the bottom of the screen. Everything is drawn
-- in canvas pixels, the same grid as the game, so the HUD scales up with it.
--
-- Both bar images are 128x64 sheets holding two pieces: an empty frame on top
-- and the fill strip below it. The fill is drawn clipped to the current health,
-- so the strip shrinks from the right.
--
-- The boss frame in the asset is only 86 px wide, which is shorter than Uta's.
-- It is stretched across the top of the screen by drawing its two decorated
-- ends unchanged and stretching the plain middle, so the boss reads as the
-- bigger threat. The ends were measured from the image: the left skull is 12
-- px wide, the skull cluster on the right is 18, and everything between them
-- is a plain two line outline that stretches without showing a seam.

local UI = {}
UI.__index = UI

-- Where each piece sits inside its sheet: x, y, width, height
local UTA_FRAME = { 10, 7, 113, 29 }
local UTA_FILL = { 41, 41, 77, 15 }
local BOSS_FRAME = { 24, 9, 86, 19 }
local BOSS_FILL = { 32, 42, 67, 10 }

-- Where the fill sits inside the frame, measured from the frame's top left
local UTA_FILL_OFFSET = { 31, 7 }
local BOSS_FILL_OFFSET = { 8, 5 }

-- When Uta's maximum health goes above what she starts with, which only
-- happens when her family picks her up in the shogun's duel, her bar grows
-- with it: a bar that stayed the same length would say nothing about the
-- three extra points. It is stretched the way the boss bar is, by repeating
-- one plain band of it. Columns 58 to 65 of the frame are eight identical
-- columns of plain outline, measured from the image, so the seam does not
-- show; everything to the left of them (the medallion) and to the right (the
-- end cap) is drawn unchanged.
local UTA_SEAM_X = 58
local UTA_SEAM_W = 8

-- Uta's bar is drawn at three quarters of its size so it stays out of the way
-- in the corner. That is not a whole number scale, so a few of its pixels end
-- up uneven, but at half size the heart in the medallion falls apart, which
-- was checked by rendering all three sizes side by side.
local UTA_BAR_SCALE = 0.75

local BOSS_BAR_WIDTH = 240      -- how wide the stretched boss frame ends up
local BOSS_CAP_LEFT = 12        -- the single skull
local BOSS_CAP_RIGHT = 18       -- the skull cluster
-- The boss bar sits centred along the bottom of the screen, not over the
-- fight. Up at the top it hung in the sky above both fighters, which is where
-- the eye is during a duel and the worst place for something to read at a
-- glance. The dialogue box is lifted above it while one is on screen, which
-- BOSS_BAR_RESERVED is the room to leave for.
local BOSS_BAR_BOTTOM = 3       -- gap under the bar
local BOSS_BAR_RESERVED = BOSS_FRAME[4] + BOSS_BAR_BOTTOM + 1

function UI.new()
    local self = setmetatable({}, UI)

    self.utaSheet = love.graphics.newImage("assets/Health_Bars/Uta-Bar.png")
    self.bossSheet = love.graphics.newImage("assets/Health_Bars/Boss-Bar.png")

    local function quad(sheet, rect)
        return love.graphics.newQuad(rect[1], rect[2], rect[3], rect[4],
            sheet:getWidth(), sheet:getHeight())
    end

    self.utaFrame = quad(self.utaSheet, UTA_FRAME)
    self.utaFill = quad(self.utaSheet, UTA_FILL)
    self.bossFrame = quad(self.bossSheet, BOSS_FRAME)
    self.bossFill = quad(self.bossSheet, BOSS_FILL)

    -- A reusable quad for the parts that get clipped or repeated
    self.scratch = love.graphics.newQuad(0, 0, 1, 1, 128, 64)

    -- 12 px Regular. At 8 and 9 px this font runs out of pixels for its lower
    -- case letters and e, a and o all look alike. 10 px was the first answer
    -- to that and it was not enough: **the player came back saying the
    -- dialogue was still unreadable**, and rendering the same line at 10, 11,
    -- 12 and 16 px side by side showed why. At 10 px the strokes of c, l, a
    -- and n run together in a word like "clan"; at 12 they are separate. 12 px
    -- is the smallest size that holds together, and every line in the game
    -- still wraps into the box's three rows at it, which was checked over all
    -- of them. It only looks sharp with "mono" hinting and a nearest filter:
    -- with the default hinting the glyphs are anti aliased into mush, and that
    -- blur is what gets magnified four times when the canvas is scaled up.
    self.font = love.graphics.newFont("assets/Font/PixelifySans-Regular.ttf", 12, "mono")
    self.font:setFilter("nearest", "nearest")

    return self
end

-- Draw part of a sheet rectangle, clipped to a fraction of its width
function UI:drawClipped(sheet, rect, x, y, fraction)
    local width = math.max(0, math.floor(rect[3] * fraction))
    if width <= 0 then
        return
    end

    self.scratch:setViewport(rect[1], rect[2], width, rect[4], sheet:getWidth(), sheet:getHeight())
    love.graphics.draw(sheet, self.scratch, x, y)
end

-- Draw part of a sheet rectangle, horizontally scaled to a given width
function UI:drawStretched(sheet, rect, x, y, width)
    self.scratch:setViewport(rect[1], rect[2], rect[3], rect[4], sheet:getWidth(), sheet:getHeight())
    love.graphics.draw(sheet, self.scratch, x, y, 0, width / rect[3], 1)
end

function UI:drawPlayerBar(player, x, y)
    local scale = UTA_BAR_SCALE

    -- How much longer than usual the bar is, in sheet pixels
    local base = player.baseMaxHp or player.maxHp
    local extra = math.max(0, math.floor(UTA_FILL[3] * (player.maxHp / base - 1)))

    love.graphics.setColor(1, 1, 1)
    if extra == 0 then
        love.graphics.draw(self.utaSheet, self.utaFrame, x, y, 0, scale, scale)
    else
        -- Everything up to the seam, the seam stretched, then the rest
        local left = { UTA_FRAME[1], UTA_FRAME[2], UTA_SEAM_X, UTA_FRAME[4] }
        local seam = { UTA_FRAME[1] + UTA_SEAM_X, UTA_FRAME[2], UTA_SEAM_W, UTA_FRAME[4] }
        local rightX = UTA_SEAM_X + UTA_SEAM_W
        local right = { UTA_FRAME[1] + rightX, UTA_FRAME[2],
            UTA_FRAME[3] - rightX, UTA_FRAME[4] }

        self:drawPart(left, x, y, left[3] * scale, scale)
        self:drawPart(seam, x + UTA_SEAM_X * scale, y, (UTA_SEAM_W + extra) * scale, scale)
        self:drawPart(right, x + (rightX + extra) * scale, y, right[3] * scale, scale)
    end

    -- The fill, clipped to the health left and stretched over the new length
    local fraction = player.hp / player.maxHp
    local width = math.max(0, math.floor(UTA_FILL[3] * fraction))
    if width > 0 then
        local stretch = (UTA_FILL[3] + extra) / UTA_FILL[3]
        self.scratch:setViewport(UTA_FILL[1], UTA_FILL[2], width, UTA_FILL[4], 128, 64)
        love.graphics.draw(self.utaSheet, self.scratch,
            x + UTA_FILL_OFFSET[1] * scale,
            y + UTA_FILL_OFFSET[2] * scale,
            0, scale * stretch, scale)
    end
end

-- One rectangle of Uta's sheet, drawn at a given width and vertical scale
function UI:drawPart(rect, x, y, width, scale)
    self.scratch:setViewport(rect[1], rect[2], rect[3], rect[4],
        self.utaSheet:getWidth(), self.utaSheet:getHeight())
    love.graphics.draw(self.utaSheet, self.scratch, x, y, 0, width / rect[3], scale)
end

-- The combo meter, a thin bar under the health bar
function UI:drawComboMeter(player, x, y)
    local width = 44
    local height = 3

    love.graphics.setColor(0.1, 0.1, 0.15)
    love.graphics.rectangle("fill", x - 1, y - 1, width + 2, height + 2)

    if player:comboReady() then
        -- Full meter pulses, so it is obvious the combo is available
        local pulse = 0.75 + 0.25 * math.sin(love.timer.getTime() * 8)
        love.graphics.setColor(1 * pulse, 0.5 * pulse, 0.95 * pulse)
        love.graphics.rectangle("fill", x, y, width, height)
    else
        love.graphics.setColor(0.45, 0.3, 0.5)
        love.graphics.rectangle("fill", x, y, math.floor(width * player.comboCharge), height)
    end

    love.graphics.setColor(1, 1, 1)
end

-- The boss bar, stretched across the top of the screen
function UI:drawBossBar(boss, screenWidth, y)
    local x = math.floor((screenWidth - BOSS_BAR_WIDTH) / 2)

    -- Left end, stretched middle, right end
    local middleWidth = BOSS_BAR_WIDTH - BOSS_CAP_LEFT - BOSS_CAP_RIGHT
    local leftRect = { BOSS_FRAME[1], BOSS_FRAME[2], BOSS_CAP_LEFT, BOSS_FRAME[4] }
    local middleRect = { BOSS_FRAME[1] + BOSS_CAP_LEFT, BOSS_FRAME[2],
        BOSS_FRAME[3] - BOSS_CAP_LEFT - BOSS_CAP_RIGHT, BOSS_FRAME[4] }
    local rightRect = { BOSS_FRAME[1] + BOSS_FRAME[3] - BOSS_CAP_RIGHT, BOSS_FRAME[2],
        BOSS_CAP_RIGHT, BOSS_FRAME[4] }

    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(self.bossSheet,
        love.graphics.newQuad(leftRect[1], leftRect[2], leftRect[3], leftRect[4], 128, 64), x, y)
    self:drawStretched(self.bossSheet, middleRect, x + BOSS_CAP_LEFT, y, middleWidth)
    love.graphics.draw(self.bossSheet,
        love.graphics.newQuad(rightRect[1], rightRect[2], rightRect[3], rightRect[4], 128, 64),
        x + BOSS_CAP_LEFT + middleWidth, y)

    -- The fill, stretched to the same width and then clipped to the health left
    local fillWidth = BOSS_BAR_WIDTH - BOSS_FILL_OFFSET[1] - BOSS_CAP_RIGHT
    local fraction = boss.hp / boss.maxHp
    local visibleRect = {
        BOSS_FILL[1], BOSS_FILL[2],
        math.max(1, math.floor(BOSS_FILL[3] * fraction)), BOSS_FILL[4],
    }
    if fraction > 0 then
        self:drawStretched(self.bossSheet, visibleRect,
            x + BOSS_FILL_OFFSET[1], y + BOSS_FILL_OFFSET[2],
            math.floor(fillWidth * fraction))
    end
end

-- Which foe's bar the level wants shown, if any
function UI:bossBarTarget(level)
    if level.hideBossBar then
        return nil
    end
    local boss = level.bossBarTarget or level.boss
    return (boss and boss.alive) and boss or nil
end

-- How much of the bottom of the screen the boss bar is using, so the dialogue
-- box can be drawn above it instead of over it
function UI:bottomReserved(level)
    return self:bossBarTarget(level) and BOSS_BAR_RESERVED or 0
end

-- Everything the level wants on screen
function UI:draw(level, screenWidth, screenHeight)
    screenHeight = screenHeight or 180
    local previousFont = love.graphics.getFont()
    love.graphics.setFont(self.font)

    -- Uta's bar and her combo meter live in the top left corner. In the
    -- runner one hit kills her, so a full health bar would only mislead:
    -- the attempt number takes its place.
    local comboX = 4 + math.floor(UTA_FILL_OFFSET[1] * UTA_BAR_SCALE)
    if level.player.oneHitDeath then
        love.graphics.setColor(1, 1, 1)
        love.graphics.print("Attempt " .. (level.attempt or 1), 4, 3)
        self:drawComboMeter(level.player, 4, 17)
    else
        self:drawPlayerBar(level.player, 4, 3)
        self:drawComboMeter(level.player, comboX, 27)
    end

    -- The boss bar runs along the bottom, clear of her bar in the corner. A
    -- level can point it at another foe, such as the big satyr in level 1,
    -- and can hide it while a boss is on screen but not fighting yet, such as
    -- the shogun during the conversation before his duel.
    local boss = self:bossBarTarget(level)
    if boss then
        self:drawBossBar(boss, screenWidth,
            screenHeight - BOSS_FRAME[4] - BOSS_BAR_BOTTOM)
    end

    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(previousFont)
end

return UI
