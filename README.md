# VividStasis Speed Multiplier

An unofficial mod for the rhythm game **vivid/stasis** that adds a **Song
Speed** setting to the song panel of Rhythm Play. Play a song at 35% to 175%
of its speed, in steps of 5%: slowly to practise a hard part, or faster as a
speed trial.

![The Song Speed row in the Rhythm Play song panel, set to 50%](docs/song-speed-panel.png)

## What it does

- The music and the whole chart play at the chosen speed: notes, scroll-speed
  changes, gimmicks and the scenes of boss songs stay in time with the music,
  like a "rate" in other rhythm games. The pitch of the music changes with its
  speed.
- The notes move as fast on screen as at 100%, so your Scroll Speed setting
  means the same at every song speed (at 50% the notes are further apart,
  because they come half as often).
- The timing windows, and your timing and visual offsets, stay the same in
  real time.
- A "SPEED 50%" label shows during the song and on the results screen.
- The setting starts at 100% every time the panel opens. Retry from the pause
  menu keeps the speed of the song you are playing.
- It is only in Rhythm Play: not in Soundscan, courses, story songs, Nexus
  boss-bar songs, multiplayer or the Betweenspace / Shatter modes.

## Fair play: scores, records and online

- **Only plays at 100% are recorded.** At any other speed a play leaves no
  record, clear lamp, max combo, rating, achievement, title, story progress or
  daily-boost clear, and nothing is uploaded to the leaderboards. While the
  cursor is on the Song Speed row and it is not at 100%, the panel says
  "Nothing is recorded at this speed."
- **Below 100%** the score, EX score, Points and Battery are multiplied by the
  speed (at 50%, half). **Above 100%** they are as at 100%, never more.
- Points and Battery are still earned at any speed. The reduction comes after
  every boost, so it is the same with any Boost Type or gauge.
- At 100% the game is unchanged: plays are recorded and uploaded as usual.

The details are in [mods/song-speed/README.md](mods/song-speed/README.md).

## Requirements

- vivid/stasis **6.2.2.2** from Steam, on Windows, or on Linux or a Steam Deck
  through Proton. (It also works with the 1.0.0 offline release.)
- About 6 GB of free space on the drive the game is on: the installer keeps
  the game's own data file (2.8 GB) as a backup.
- About 4 GB of free memory while the installer runs: UndertaleModTool reads
  the whole data file.
- An internet connection the first time: the installer downloads
  [UndertaleModTool](https://github.com/UnderminersTeam/UndertaleModTool)'s
  command-line tool, version 0.9.2.0 (about 65 MB), and checks its SHA-256
  before using it.

## Install on Windows

1. Download `VividStasis_Speed_Multiplier-v1.0.1.zip` from
   [Releases](https://github.com/RyanY2021/VividStasis_Speed_Multiplier/releases)
   and unzip it anywhere (not inside the game folder).
2. Close the game.
3. Double-click `install-windows.bat`. It finds the game in your Steam
   libraries (if it cannot, it asks for the game folder; you can also drag the
   game folder onto `install-windows.bat`), asks before it downloads
   UndertaleModTool's command-line tool, and applies the mod. This can take a
   minute or two.
4. Start the game. Song Speed is in the song panel of Rhythm Play, under
   Scroll Speed.

If Windows says "Windows protected your PC", choose **More info**, then
**Run anyway**. The installer is a plain-text PowerShell script
(`install-windows.ps1`), so you can read it first.

## Install on Linux or Steam Deck

On a Steam Deck, switch to Desktop Mode first.

1. Download and unzip the release, and close the game.
2. Open a terminal (Konsole on the Steam Deck) in the unzipped folder and run:

   ```bash
   bash install.sh
   ```

   If the game is not found in your Steam libraries, give its folder:
   `bash install.sh "/path/to/the game folder"`.

## With Break Skip or another mod

Each mod's installer builds the game's data file again from the game's own
file, with the mods in its own `mods` folder. So installing one mod on its own
replaces the other. This installer tells you when another mod is installed and
asks before it goes on.

To have Song Speed together with
[Break Skip](https://github.com/RyanY2021/VividStasis_Break_Skip):

1. Copy the folder `mods/break-skip` from the Break Skip download into the
   `mods` folder of this download, next to `song-speed`.
2. Run this installer. It installs both, and keeps both each time you run it
   again.

Installing Break Skip with its own installer afterwards would leave only Break
Skip: run this installer again to get both back.

## Remove the mod

- Windows: double-click `uninstall-windows.bat`.
- Linux and Steam Deck: `bash install.sh --uninstall`.
- Or in Steam: right-click vivid/stasis > Properties > Installed Files >
  **Verify integrity of game files**, which puts the game's own files back.

This puts the game's own data file back, so it removes every installed mod
(the uninstaller asks first if there is one it does not know).

## After a game update

Steam replaces the game's data file when the game updates, which removes the
mod. Run the installer again. If the update changed the parts of the game the
mod changes, the installer stops without changing anything; then wait for a
new release of the mod.

## Your save

Installing or removing the mod does not touch your save.

## Problems

- **"Close the game first"**: the game is still running. Close it and run the
  installer again.
- **Access denied** (Windows): if the game is in a protected folder,
  right-click `install-windows.bat` and choose **Run as administrator**.
- **"The mods could not be applied"**: nothing was changed. `install.log`,
  next to the installer, says why. If the game has just updated, the mod may
  need a new release: you can
  [open an issue](https://github.com/RyanY2021/VividStasis_Speed_Multiplier/issues)
  and attach the log.

## How it works

The game's code is in its data file, `data.win`. The installer keeps the
game's own file as `data.win.original` and runs the mod loader
(`tools/mods/apply_mods.csx`) with UndertaleModTool's command-line tool. The
loader compiles the GML in `mods/song-speed/` into the game's code, and the
result becomes the new `data.win`. Before it changes any of the game's code,
the loader checks that the code decompiles and compiles back to exactly the
same bytecode; if anything does not fit (for example after a game update), it
stops and nothing is changed.

This repository contains no game files. Other mods can be added the same way:
see [mods/README.md](mods/README.md).

## Credits and licence

- vivid/stasis belongs to its developers. This is an unofficial fan mod, not
  made, endorsed or supported by them. Changing the game's files is at your
  own risk: keep the backup.
- [UndertaleModTool](https://github.com/UnderminersTeam/UndertaleModTool), by
  the Underminers team (GPL-3.0), reads and writes the data file. The
  installers download it from its official release; it is not included here.
- The code in this repository is under the [MIT licence](LICENSE).
