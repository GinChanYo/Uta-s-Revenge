<p align="center">
  <img src="docs/hat.png" width="620" alt="Uta's Revenge">
</p>

<p align="center">
  A pixel-art action platformer about a swordswoman with one thing left to do.<br>
  Built in <a href="https://love2d.org/">LÖVE 11.5</a> with plain Lua and no external libraries.
</p>

<p align="center">
  <img src="docs/main_menu.png" width="820" alt="The main menu, over the level 1 scenery scrolling past">
</p>

---

## The game

Uta's family is gone, and her clan with it, on the orders of the shogun Shigeshige. The
game is the road to his door and what happens when she gets there.

It is three levels long and each one plays differently: a platformer with an ambush at the
end of it, a one-hit-kill run across a bridge, and a duel. Beat all three and the level
select opens so any of them can be replayed on its own.

<p align="center">
  <img src="docs/level1_start.png" width="820" alt="Uta outside her home at the start of level 1">
</p>

## Walkthrough

The whole game start to finish: the road home and the ambush at the top of it, the run
across the bridge, the duel, and the ending.

**[▶ Watch the walkthrough](docs/walkthrough.mp4)** — 5 min 25 s, 1280×720

## Built with

| | |
|---|---|
| **Engine** | LÖVE 11.5 |
| **Language** | Lua, no external libraries |
| **Resolution** | drawn at 320×180, scaled up by whole numbers so the pixels stay square |
| **Window** | 1280×720, or fullscreen with the rest letterboxed |
| **Saving** | progress and settings in LÖVE's own save directory |

Everything in `src/` is one class per file with its own metatable, so any file can be read
on its own. `physics.lua` is the one exception: a set of plain functions shared by Uta, the
satyrs and the shogun. `PLAN.md` tracks what is built and `DECISIONS.md` is the running log
of why things are the way they are.

## Controls

| Action | Keys |
|---|---|
| Move | `A` `D` / arrows |
| Jump | `Space` / `W` |
| Drop down | `S` / `Down` |
| Attack | `J` / left mouse |
| Combo | `K` / right mouse |
| Pause | `Esc` |

## The three levels

### I. Ambush

The road home: a plain jump over a gap, a ledge to catch, a pillar to push off, and a
shaft between two walls that has to be climbed. Then the arena at the top, three waves of
satyrs from both sides, and a big one that drops out of the sky when it's over.

<p align="center">
  <img src="docs/legde_grab.png" width="820" alt="Uta hanging from a ledge she just caught">
</p>

### II. The Run

Forty seconds across the bridge at 180 px/s. Uta runs on her own; the only buttons are jump
and swing. Everything dies in one hit, Uta included, and so does touching a satyr. A death
restarts the run at once and the attempt counter goes up.

<p align="center">
  <img src="docs/level_2_run.png" width="820" alt="Uta running the bridge with a satyr ahead of her">
</p>

### III. The Shogun

She walks in, they talk, and he turns and draws on her last line. His guard is the fight's
one rule: while it's up a normal swing is turned away and only the combo goes through, so
his recovery is the opening. Go down with half of him or less left standing and her family
picks her back up once, with a longer health bar than she has ever had.

<p align="center">
  <img src="docs/boss_fight.png" width="820" alt="The duel with Shigeshige under the moon">
</p>

## What is implemented

**Combat.** A normal swing and a three-hit combo gated by a meter, both as hitboxes that
live for a few frames. Invulnerability frames after a hit. Hit stop: the world holds still
for 40 to 180 ms on an impact, longest when a boss goes down, while the screen shake and
the sparks keep running.

**Parkour.** Uta catches a ledge or a wall on her own when she gets close enough, and
getting off one is the player's call: pull up over a ledge, push off a wall, or drop.

**Enemies that think.** A satyr re-decides a few times a second — patrol, chase, attack
with a long telegraph, or back off — instead of reacting frame by frame, so the player can
read what it's about to do. It asks the level before jumping, and the level only lets a
couple of them be in the air at once.

**A boss that duels.** The shogun has one attack, so his thinking is about when to use it:
each option gets a weight from the distance, how long he has waited and whether her sword
is live, and one is drawn at random. He raises his guard between frames rather than on his
thinking tick, because a duellist doesn't take a third of a second to see a blade coming.

**Animation.** Sprite-sheet playback shared by all three characters. Attacks drive their
own frames from the swing's timer, so the slash on screen always matches the live hitbox.

**Parallax scenery.** Layers that scroll at their own speed, with single objects — a house,
pagodas, Fuji — spawned at random gaps so the loop never shows. Level 1 places its own by
hand and lifts the whole scene to stand behind whichever floor Uta is on.

**Particles and kanji.** Sparks, blood, dust, smoke and drifting motes, all generated in
code. On top of that, two kanji flashes from the effects pack: 斬 when a combo lands, 滅
when a boss goes down.

**Dialogue.** Lines typed out letter by letter with a speaker tab in that speaker's colour.
A line either stops the game until it's read, or holds for a moment and goes on its own so
fighting never costs the player the line.

**Sound.** Seven music tracks and 28 effects. Each effect keeps a small pool of voices so a
fast exchange doesn't swallow its own hits, each has its own gain because the files are all
peak-levelled, and the music crossfades — the level 3 wind hands over to the fight theme on
the frame the shogun draws.

**Interface and saving.** Health bar, combo meter and boss bar, a main menu, settings, a
pause menu and a death screen, and credits at the end. Select Level stays locked behind a
padlock until the story is finished, and opens with an animation the first time you come
back to the menu.

<p align="center">
  <img src="docs/settings_screen.png" width="820" alt="The settings screen: volume sliders, fullscreen, and the controls list">
</p>

## Running it

```sh
love .
```

From the folder with `main.lua` in it. LÖVE 11.5: https://love2d.org/

---

## Credits

Every asset in the game, by what it was used for.

### Art

| Used for | Source |
|---|---|
| Uta | https://ibrahimart.itch.io/free-32x32-platformer-character |
| Satyrs | https://lucky-loops.itch.io/character-satyr |
| The shogun | https://xzany.itch.io/samurai-2d-pixel-art |
| Kanji slashes | https://joyfullfantasy.itch.io/japanese-kanji-slash |
| Level 1, the road home | https://lyniadesign.itch.io/tiny-pixel-japan-parallax-background |
| Level 2, the bridge | https://gemesyokudougmailcom.itch.io/free-sakura-palace-bridge-parallax-layer |
| Level 3, the snowbound temple | https://gemesyokudougmailcom.itch.io/free-snowbound-temple-ground-parallax-layer |
| Health bars | https://lone-ghost.itch.io/health-bars-and-ui |
| Padlock | https://karsiori.itch.io/pixel-art-padlock-pack-animated |
| Font | Pixelify Sans |

### Music

| Used for | Source |
|---|---|
| Menus and level select | https://pixabay.com/sound-effects/loop-menu-preview-109594/ |
| Level 1 | https://pixabay.com/music/main-title-kokoro-no-yume-2-min-edit-440922/ |
| Level 2 | https://pixabay.com/sound-effects/musical-video-game-music-loop-27629/ |
| The bridge run | https://pixabay.com/sound-effects/film-special-effects-run-fast-on-asphalt-393096/ |
| Level 3, before he draws | https://pixabay.com/music/instrumental-heavy-rain-wind-and-thunder-natural-sounds-583633/ |
| The duel | https://pixabay.com/music/video-games-aberrant-shogun-lvl-2-548104/ |
| Credits | https://pixabay.com/music/beats-golden-guild-arcade-610695/ |

### Sound effects

| Used for | Source |
|---|---|
| Her sword swinging | https://pixabay.com/sound-effects/film-special-effects-video-game-sword-swing-sfx-409364/ |
| Her sword landing | https://pixabay.com/sound-effects/film-special-effects-fantasy-game-sword-cut-sound-effect-get-more-on-my-patreon-339824/ |
| The combo | https://pixabay.com/sound-effects/heavy-greatsword-slash-in-the-air-3-450245/ |
| Jumping | https://www.youtube.com/watch?v=o52ncvfNiTo |
| Landing | https://pixabay.com/sound-effects/film-special-effects-jump-landing-30946/ |
| Footsteps on grass | https://pixabay.com/sound-effects/film-special-effects-walk-on-grass-1-291984/ |
| Running on the planks | https://www.youtube.com/watch?v=YiieDr0_5y4 |
| Uta being hit | https://pixabay.com/sound-effects/people-heavy-grunt-6969/ |
| Uta going down | https://pixabay.com/sound-effects/film-special-effects-rpg-female-attack-grunt-no-ai-481720/ |
| Falling into a pit | https://pixabay.com/sound-effects/film-special-effects-game-character-fall-131797/ |
| Getting back up | https://pixabay.com/sound-effects/film-special-effects-fantasy-healing-spell-soft-magic-chime-2-546564/ |
| A satyr swinging | https://pixabay.com/sound-effects/film-special-effects-attack-release-384909/ |
| A satyr dying | https://pixabay.com/sound-effects/film-special-effects-small-insect-death-7-580955/ |
| His quick draw | https://www.youtube.com/watch?v=zqujcCBgwkU |
| His slash | https://pixabay.com/sound-effects/film-special-effects-sword-slashing-game-sound-effect-2-379229/ |
| His guard turning a swing away | https://pixabay.com/sound-effects/film-special-effects-sword-block-the-ballad-of-blades-257226/ |
| Him feeling a hit | https://pixabay.com/sound-effects/people-male-fighter-voice-heavy-attack-grunt-544355/ |
| Him going down, and the 滅 flash | https://pixabay.com/sound-effects/film-special-effects-character-fall-impact-352287/ |
| Moving between menu items | https://pixabay.com/sound-effects/film-special-effects-button-394464/ |
| Choosing a menu item | https://pixabay.com/sound-effects/main-menu-click-453570/ |
| A level beginning | https://pixabay.com/sound-effects/film-special-effects-game-start-6104/ |
| LEVEL CLEARED | https://pixabay.com/sound-effects/film-special-effects-level-complete-394515/ |
| YOU DIED | https://pixabay.com/sound-effects/musical-game-over-417465/ |
| The padlock opening | https://www.youtube.com/watch?v=oh9aCj3V7cg |
| The babble under a line of dialogue | https://www.youtube.com/watch?v=qEXGaVjuqm8 |
