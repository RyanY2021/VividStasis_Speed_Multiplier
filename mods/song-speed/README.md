# Song Speed

Adds a **Song Speed** row to the song panel of Rhythm Play (the panel with
Scroll Speed, Mirror Mode, Boost Type and Gauge Type that opens when a song is
picked). It goes from 35% to 175% in steps of 5%, for practising a song slowly
or for a speed trial.

Fits vivid/stasis 1.0.0 (offline build) and 6.2.2.2 (Steam). One mod folder
serves both: `mod.json` picks the right edits for each.

## How it plays

- The music and the whole chart play at the chosen speed: notes, scroll-speed
  changes (SV), gimmicks and the scenes of boss songs follow the music, as with
  a "rate" in other rhythm games. The music's pitch changes with its speed (the
  game's own speed challenges do the same).
- The notes move at the same speed on screen as at 100%: your Scroll Speed
  setting means the same thing at every song speed (at 50% the notes are twice
  as far apart, because they come half as often). Scroll-speed changes in a
  chart stay relative to it.
- The timing windows stay the same in real time, and your timing and visual
  offsets stay the same in real milliseconds.
- During the song a small "SPEED 50%" label sits above the level badge; on
  the results screen the same label runs along the bottom of the jacket
  (cyan below 100%, orange above).
- While the panel's cursor is on the Song Speed row and the row is not at
  100%, a box beside the row (where the game shows its Scroll Speed preview)
  says "Nothing is recorded at this speed."
- The row starts at **100%** every time the panel opens: the choice is never
  saved. Retry from the pause menu and the quick-restart key keep the speed of
  the song being played; any other start of a song plays at 100%.
- The row is only in Rhythm Play. It is not offered in Soundscan, courses,
  story songs, Nexus boss-bar songs, multiplayer, or the Betweenspace / Shatter
  modes, which have their own rules.

## Scores and rewards

Only a play at 100% is recorded. At any other speed the play leaves nothing
behind except the Points and Battery it earns:

| | below 100% (practice) | 100% | above 100% (speed trial) |
|---|---|---|---|
| Score and EX score on the results screen | × speed (50% → half) | normal | normal (never more than at 100%) |
| Local record (best score, EX, clear lamp, max combo) | not saved | saved | not saved |
| Player rating | unchanged | worked out again | unchanged |
| Achievements and titles | not given | given | not given |
| Story, secret and gate progress (Neutron Hexima gates, unlocks set by a clear) | not recorded | recorded | not recorded |
| Daily boost of the song | not used up, so no ×2 either | ×2, then used up | not used up, so no ×2 either |
| Points and Battery | × speed, after every other boost (Boost Type, gauge type, accessibility multiplier) | normal | normal |
| Online (Steam leaderboard and rating) | not uploaded | uploaded as usual | not uploaded |

"Not given" also covers what the game hands out during a song: achievements
and titles for a failed hold or a failed challenge gauge, or for playing with
the music volume at 0, and the one-time story or secret flags a few songs set
while they play or just before they start. The game still saves what it saves
after any play: the settings changed in the panel (Scroll Speed, Boost Type,
Gauge Type, …) and where the song list was.

The Battery and Points penalty is applied last, so it is the same whatever Boost
Type or gauge (HARMONY, ULTIMATE, …) is chosen. The daily boost is left for a
play at 100%: if a slower or faster play used it up, the ×2 would be gone; if it
paid ×2 without using it up, it could be collected again and again. The
hit-offset statistics on the results screen (mean and deviation) are shown in
real milliseconds.

The player rating is worked out from the saved records, so a play at another
speed cannot change it.

## Files

| File | |
|---|---|
| `mod.json` | the patches; flags `offsets_scaled_by_game` / `gml_note_mods` tell the two game versions apart |
| `song_speed.gml` | all the logic (the global script `vsmod_song_speed`) |
| `panel_begin_step.gml` | adds the row when the panel opens |
| `panel_draw_gui_begin.gml` | the "Nothing is recorded" note beside the row |
| `conductor_draw_end.gml` | the label during the song (the results label is an edit of the jacket drawing in `mod.json`) |
| `conductor_room_end.gml` | puts back offsets the offline version needs scaled during the song |
