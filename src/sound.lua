-- Sound.
--
-- One object owns every sound in the game: the seven music tracks and the 28
-- effects in assets/Sound. Nothing else in the game touches love.audio,
-- apart from the master volume, which main.lua hands straight to LOVE.
--
-- The game needs exactly one of these and nearly every file wants to reach
-- it, so this file returns the instance rather than the class:
--
--   local sound = require("src.sound")
--   sound:play("sword_cut")
--
-- It is built empty and loads nothing until load() is called from love.load,
-- so requiring it costs nothing and the order the files are required in does
-- not matter. Anything called before load() is ignored instead of being an
-- error, which also keeps the headless bot runs silent.
--
-- Three things in here are worth knowing about.
--
-- Voices. LOVE ignores play() on a Source that is already playing, so one
-- Source per effect would swallow the second hit of a fast exchange: in the
-- duel her swing, his block and her next swing land inside half a second.
-- Each effect therefore keeps a small pool of clones, which share one decoded
-- sample and so cost almost nothing, and a play takes one that is free. Past
-- MAX_VOICES the oldest is taken over, which is what should happen anyway:
-- nobody can hear five overlapping copies of the same sound.
--
-- Gains. Every effect was peaked at -3 dBFS when it was converted (see
-- DECISIONS.md), which makes a footstep exactly as loud as a sword landing.
-- The table below puts each one back in its place and is the only place to
-- change how loud anything is.
--
-- Fades. Music is crossfaded rather than cut, and playMusic ignores a track
-- that is already playing. That is what lets the menu, the settings and the
-- level select share one theme that never restarts as the player moves
-- between them, lets a quick restart of the runner keep its music running,
-- and lets the level 3 wind hand over to the fight theme on the frame the
-- shogun draws.

local Sound = {}
Sound.__index = Sound

local MUSIC_FOLDER = "assets/Sound/music/"
local SFX_FOLDER = "assets/Sound/sfx/"

-- Copies of one effect that may sound at the same time
local MAX_VOICES = 4

-- Every music track, with the gain it is played at. They were all normalised
-- to -16 LUFS, so these are close to each other on purpose: bridge_run is
-- lower because it is ambience, not a tune.
local MUSIC = {
    main_menu = 0.85,
    level_1_music = 0.80,
    level_2_background_music = 0.80,
    bridge_run = 0.55,
    wind_before_shogun_bossfight = 0.70,
    boss_fight = 0.85,
    credits = 0.85,
}

-- Every effect, with the gain it is played at. 1 is the file as it is; the
-- quiet end of the table is the sounds that happen constantly (a footstep
-- several times a second, a menu tick on every key) and would wear the player
-- out at full strength. These are first guesses to be listened to and turned.
local EFFECTS = {
    -- Interface
    menu_select = 0.30,
    menu_click = 0.45,
    padlock_unlock = 0.70,
    game_start = 0.55,
    level_complete = 0.70,
    game_over = 0.70,
    dialogue_loop = 0.22,

    -- Uta
    walk_on_grass = 0.22,
    run_on_wood = 0.35,
    jump_1 = 0.45,
    jump_2 = 0.45,
    land_1 = 0.50,
    land_2 = 0.50,
    land_3 = 0.50,
    sword_swing = 0.45,
    sword_cut = 0.65,
    sword_combo = 0.80,
    uta_hurt = 0.65,
    uta_death = 0.75,
    character_fall = 0.65,
    resurrection = 0.80,

    -- The satyrs
    mobs_attack = 0.45,
    mob_death = 0.45,

    -- The shogun
    shogun_unsheathe = 0.75,
    shogun_slash = 0.75,
    shogun_hurt = 0.60,
    sword_block = 0.65,
    shogun_death = 0.90,
}

-- The effects that are played as a loop rather than as one shot. They are
-- started and stopped by whatever is making the noise: the runner's footsteps
-- while she is on the bridge, the babble under a line while it types.
local LOOPS = {
    run_on_wood = true,
    dialogue_loop = true,
}

function Sound.new()
    local self = setmetatable({}, Sound)

    self.loaded = false
    self.effects = {}            -- name -> { gain = , voices = { Source, ... } }
    self.music = {}              -- name -> Source
    self.loops = {}              -- name -> the one looping Source

    -- Set from the save data by setVolumes; the master volume is LOVE's own
    self.musicVolume = 1
    self.effectsVolume = 1

    self.musicName = nil         -- the track that is meant to be playing
    self.musicSource = nil
    self.musicGain = 1
    self.fadeInLeft = 0          -- what is left of the new track's fade in
    self.fadeInTime = 0
    self.fadingOut = {}          -- tracks on their way out
    self.lastRandom = {}         -- the last pick of each playRandom group
    self.pausedSources = nil     -- what pauseAll() stopped, for resumeAll()

    return self
end

-- Loads every file. Called once from love.load, so a missing or unreadable
-- file is found at start up rather than in the middle of a fight.
--
-- The effects are static sources: they are held decoded (4.7 MB for all of
-- them) and start the instant the key is pressed. The music is streamed, so a
-- two and a half minute track costs almost nothing in memory; the sources are
-- made here anyway, since creating one only reads its first chunk, and the
-- fight theme must not hitch on the frame the shogun draws.
function Sound:load()
    if self.loaded then
        return
    end

    for name, gain in pairs(EFFECTS) do
        local source = love.audio.newSource(SFX_FOLDER .. name .. ".wav", "static")
        self.effects[name] = { gain = gain, voices = { source } }
    end

    for name in pairs(MUSIC) do
        local source = love.audio.newSource(MUSIC_FOLDER .. name .. ".ogg", "stream")
        source:setLooping(true)
        self.music[name] = source
    end

    self.loaded = true
end

-- The music and effects volumes from the settings. The master one is LOVE's
-- own and is set in main.lua. Anything already sounding is brought to the new
-- level at once, so dragging a slider is heard while it is dragged.
function Sound:setVolumes(music, effects)
    self.musicVolume = music or self.musicVolume
    self.effectsVolume = effects or self.effectsVolume

    -- A track in the middle of fading in is left to the fade, which will
    -- reach the new level on its own
    if self.musicSource and self.fadeInLeft <= 0 then
        self.musicSource:setVolume(self:musicLevel())
    end
    for name, source in pairs(self.loops) do
        source:setVolume(self.effects[name].gain * self.effectsVolume)
    end
end

function Sound:musicLevel()
    return self.musicGain * self.musicVolume
end

-- A free copy of an effect, cloning one if they are all busy
function Sound:voice(entry)
    for _, source in ipairs(entry.voices) do
        if not source:isPlaying() then
            return source
        end
    end

    if #entry.voices < MAX_VOICES then
        local clone = entry.voices[1]:clone()
        table.insert(entry.voices, clone)
        return clone
    end

    -- All of them are sounding: the one that started first gives way and goes
    -- to the back of the queue
    local source = table.remove(entry.voices, 1)
    source:stop()
    table.insert(entry.voices, source)
    return source
end

-- One shot. options, both optional:
--   volume  multiplied on top of the sound's own gain, for a quieter instance
--   pitch   1 is the file's own pitch; used to keep repeats from sounding
--           machine made
-- Returns the Source it used, or nil when there is no such sound.
function Sound:play(name, options)
    if not self.loaded then
        return nil
    end

    local entry = self.effects[name]
    if not entry then
        print("sound: no effect named " .. tostring(name))
        return nil
    end

    options = options or {}
    local source = self:voice(entry)
    source:setLooping(false)
    source:setVolume(entry.gain * self.effectsVolume * (options.volume or 1))
    source:setPitch(options.pitch or 1)
    source:seek(0)               -- a voice that was taken over starts again
    source:play()
    return source
end

-- One of several takes of the same sound, never the same one twice in a row,
-- so a run of landings does not repeat identically. The group is remembered
-- by its first name, so the jumps and the landings do not interfere.
function Sound:playRandom(names, options)
    if #names == 0 then
        return nil
    end

    local index = math.random(#names)
    if #names > 1 and names[index] == self.lastRandom[names[1]] then
        index = index % #names + 1
    end
    self.lastRandom[names[1]] = names[index]
    return self:play(names[index], options)
end

-- Starts a looping effect, or leaves it alone if it is already running.
-- Called every frame by whatever is making the noise, which is why starting
-- an already running loop has to be free.
function Sound:startLoop(name)
    if not self.loaded or not LOOPS[name] then
        return
    end

    local entry = self.effects[name]
    local source = self.loops[name]
    if not source then
        -- Its own copy, so a one shot of the same sound cannot take the
        -- voice the loop is using
        source = entry.voices[1]:clone()
        source:setLooping(true)
        self.loops[name] = source
    end

    source:setVolume(entry.gain * self.effectsVolume)
    if not source:isPlaying() then
        source:play()
    end
end

function Sound:stopLoop(name)
    local source = self.loops[name]
    if source then
        source:stop()
    end
end

-- Holds a loop where it is instead of rewinding it. The runner's planks stop
-- while she is in the air and carry on from the same point when she lands:
-- stopping them would restart the same third of a second of the take on every
-- landing, which is the one thing a four second loop is there to avoid.
function Sound:pauseLoop(name)
    local source = self.loops[name]
    if source and source:isPlaying() then
        source:pause()
    end
end

-- Every loop at once, for the moments a level stops being updated: leaving
-- for the menu, a retry, the end of a level. Nothing else would stop them.
function Sound:stopLoops()
    for name in pairs(self.loops) do
        self:stopLoop(name)
    end
end

-- Switches the music. A track that is already playing is left alone, which
-- is what keeps one theme running across the menu screens and across a quick
-- restart. options.fade is the crossfade in seconds; without it the change
-- is immediate.
function Sound:playMusic(name, options)
    if not self.loaded or self.musicName == name then
        return
    end

    local source = self.music[name]
    if not source then
        print("sound: no music named " .. tostring(name))
        return
    end

    options = options or {}
    local fade = options.fade or 0
    self:retireMusic(fade)

    self.musicName = name
    self.musicSource = source
    self.musicGain = MUSIC[name]
    self.fadeInTime = fade
    self.fadeInLeft = fade

    source:setLooping(true)
    source:seek(0)
    source:setVolume(fade > 0 and 0 or self:musicLevel())
    source:play()
end

-- Fades the music out and forgets it, so the next playMusic starts its track
-- from the top even if it is the same one
function Sound:stopMusic(fade)
    self:retireMusic(fade or 0)
    self.musicName = nil
    self.musicSource = nil
    self.fadeInLeft = 0
end

-- The track that is playing now steps aside, either at once or over a fade
function Sound:retireMusic(fade)
    local source = self.musicSource
    if not source then
        return
    end

    if fade > 0 then
        table.insert(self.fadingOut, {
            source = source,
            from = source:getVolume(),
            left = fade,
            time = fade,
        })
    else
        source:stop()
    end
end

-- Pauses everything that is sounding and remembers it, for the pause menu.
-- Sounds started while the game is paused, such as the menu's own ticks,
-- are not in the list and are not touched by resumeAll.
function Sound:pauseAll()
    if not self.loaded or self.pausedSources then
        return
    end
    self.pausedSources = love.audio.pause()
end

function Sound:resumeAll()
    if not self.pausedSources then
        return
    end
    love.audio.play(self.pausedSources)
    self.pausedSources = nil
end

-- Only the music fades need a frame by frame hand. Called from love.update
-- for every state, including while the game is paused, so a fade that was
-- started by leaving a level always finishes.
function Sound:update(dt)
    for index = #self.fadingOut, 1, -1 do
        local fade = self.fadingOut[index]
        fade.left = fade.left - dt
        if fade.left <= 0 then
            fade.source:stop()
            table.remove(self.fadingOut, index)
        else
            fade.source:setVolume(fade.from * (fade.left / fade.time))
        end
    end

    if self.fadeInLeft > 0 and self.musicSource then
        self.fadeInLeft = self.fadeInLeft - dt
        local progress = 1 - math.max(0, self.fadeInLeft) / self.fadeInTime
        self.musicSource:setVolume(self:musicLevel() * math.min(1, progress))
        if self.fadeInLeft <= 0 then
            self.fadeInLeft = 0
        end
    end
end

return Sound.new()
